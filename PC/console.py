"""Adapter for the Web Remote delivered with grandMA2 onPC 3.9.63."""
import asyncio
import hashlib
import json
import re
from contextlib import suppress
from dataclasses import dataclass

from websockets.asyncio.client import connect

GROUPS = ("Dimmer", "Position", "Gobo", "Color", "Beam", "Focus", "Control", "Shapers", "Video")
TYPES = ("All", *GROUPS)
SESSION_INTERVAL = 5.0


def selected(value):
    return value is True or value == 1 or value == "1"


def preset_index(preset):
    names = {str(preset.get(field, "")).strip().casefold() for field in ("np", "n", "p")}
    return next((index for index, name in enumerate(TYPES) if name.casefold() in names), None)


def category(value):
    raw = str(value).strip()
    return int(raw) if len(raw) == 1 and raw in "0123456789" else None


def decode_encoders(packet, group):
    """Resolve the actual MA attribute name, never a user-supplied command."""
    for preset in packet.get("pre") or []:
        if not isinstance(preset, dict):
            continue
        index = preset_index(preset)
        if index is None or group.casefold() != TYPES[index].casefold():
            continue
        result = []
        features = [f for f in preset.get("fea") or [] if isinstance(f, dict)]
        for feature in sorted(features, key=lambda f: not selected(f.get("s"))):
            for attr in (feature or {}).get("att") or []:
                name = (attr or {}).get("n")
                if not isinstance(name, str) or not name or any(e["token"] == name for e in result):
                    continue
                value = attr.get("t")
                result.append(dict(id=len(result), token=name, name=str(attr.get("np") or name),
                                   value="—" if value in ("", None) else str(value)))
                if len(result) == 4:
                    return result
        return result
    return []


def speed_readout(fader, keys):
    """Keep the live formatted speed separate from the normalized fader travel."""
    title = fader.get("tt") or ""
    if isinstance(title, dict):
        title = title.get("t")
    title = str(title).strip().lower()
    text = str(fader.get("vT", "")).strip().replace(",", ".")
    buttons = {k["title"].strip().casefold() for k in keys}
    speed = bool(re.search(r"\b(?:speed(?:\s*master)?|bpm)\s*\d*\b", title)
                 or {"ds", "hs", "learn"} <= buttons
                 or {"doublespeed", "halfspeed", "learn"} <= buttons)
    match = re.fullmatch(r"(bpm\s*:?\s*)?(\d{1,6}(?:\.\d{1,6})?)\s*(bpm|hz|s|sec)?", text, re.I)
    if match:
        unit = (match[3] or "").lower()
        if match[1] or unit == "bpm" or speed:
            value = float(match[2])
            if unit == "hz":
                value *= 60
            elif unit in ("s", "sec"):
                value = 60 / value if value > 0 else None
            return dict(isSpeed=True, bpm=value)
    if speed:
        return dict(isSpeed=True, bpm=0 if text.casefold() in ("stop", "stopped") else None)
    return {}


@dataclass(frozen=True)
class Bank:
    page: int
    start: int
    count: int

    def valid(self):
        return (0 <= self.page < 999 and self.count in (6, 15)
                and 0 <= self.start <= 90 - self.count)

    def decode(self, packet):
        if (packet.get("pageIndex", self.page) != self.page
                or packet.get("iPage", self.page + 1) != self.page + 1
                or packet.get("responseSubType", 2) != 2):
            raise ValueError("Page inattendue")
        strips = {}
        for group in packet.get("itemGroups", []):
            if group.get("itemsType") != 2:
                continue
            for row in group.get("items", []):
                for item in row if isinstance(row, list) else [row]:
                    if not item or "iExec" not in item:
                        continue
                    for offset, block in enumerate(item.get("executorBlocks") or []):
                        index = item["iExec"] + offset
                        if not block or not self.start <= index < self.start + self.count:
                            continue
                        fader = block.get("fader") or {}
                        low, high = float(fader.get("min", 0)), float(fader.get("max", 1))
                        value = fader.get("v", 0 if "max" in fader else None)
                        level = None
                        if value is not None and high > low:
                            level = min(1, max(0, (float(value) - low) / (high - low)))
                        keys = []
                        for number in range(1, 4):
                            key = block.get(f"button{number}") or {}
                            keys.append(dict(title=str(key.get("t") or ""), active=selected(key.get("s"))))
                        strips[index] = dict(id=index, name=str((item.get("tt") or {}).get("t") or ""),
                                             running=selected(item.get("isRun")), level=level,
                                             low=low, high=high, keys=keys, **speed_readout(fader, keys))
        if not strips:
            raise ValueError("Aucun exécuteur lisible sur cette page")
        return strips


class Console:
    def __init__(self, host, user, password, mouse_enabled=None):
        self.mouse_enabled = mouse_enabled
        self.url = f"ws://{host}/?ma=1"
        self.user = user
        # Required by the MA2 login format. Never logged or sent to the iPad.
        self.digest = hashlib.md5(password.encode(), usedforsecurity=False).hexdigest()
        self.session = 0
        self.next_keepalive = None
        self.keepalives = 0
        self.key_text = ""
        self.text_revision = 0
        self.preset_type = None
        self.last_release = 0.0

    async def send(self, **fields):
        # MA2 3.9.63 ignores requestType with spaced JSON separators.
        await self.ws.send(json.dumps(dict(**fields, session=self.session), separators=(",", ":"), allow_nan=False))

    async def response(self, kind):
        async with asyncio.timeout(2):
            while True:
                data = json.loads(await self.ws.recv())
                if data.get("session") == -1:
                    raise ValueError("Web Remote désactivé · Remotes → Login Enabled")
                if "connections_limit_reached" in data:
                    raise ValueError("Limite de sessions Web Remote atteinte")
                if data.get("accessDenied"):
                    raise ValueError("Accès Web Remote refusé")
                if kind is None and data.get("session", 0) > 0:
                    return data
                if data.get("session", self.session) != self.session or data.get("forceLogin") and kind:
                    raise ValueError("Session MA interrompue")
                # MA2 may attach the command line to a playback or encoder reply.
                if isinstance(data.get("text"), str):
                    self.key_text = data["text"].strip()[:256]
                    self.text_revision += 1
                if kind and data.get("responseType") == kind:
                    return data

    async def press(self, name):
        # Match the down/up semantics of the MA2 Web Remote keypad.
        loop = asyncio.get_running_loop()
        remaining = self.last_release + .020 - loop.time()
        if remaining > 0:
            await asyncio.sleep(remaining)
        values = (0,) if name in ("NEXT", "PREV") else (1,) if name == "SET" else (1, 0)
        options = {"autoSubmit": True} if name in ("SET", "HIGH", "SOLO") else {}
        async def event(value):
            await self.send(requestType="keyname", keyname=name, value=value, maxRequests=0, **options)
        await event(values[0])
        if len(values) == 2:
            # MA2 can merge down and up in the same scan and lose the tap.
            try:
                await asyncio.sleep(.030)
            finally:
                await event(0)
                self.last_release = loop.time()

    async def __aenter__(self):
        if self.user.casefold() == "administrator":
            raise ValueError("Web Remote refuse Administrator. Utiliser un compte dédié.")
        # MA2's browser client relies on application traffic. Playback reads
        # already require a reply within two seconds, even without WS pongs.
        self.ws = await connect(self.url, open_timeout=4, close_timeout=1, proxy=None,
                                ping_interval=None)
        try:
            await asyncio.wait_for(self.ws.recv(), 3)  # server ready
            await self.send()
            self.session = (await self.response(None))["session"]
            await self.send(requestType="login", username=self.user, password=self.digest, maxRequests=10)
            if not (await self.response("login")).get("result"):
                raise ValueError("Identifiants MA refusés")
            self.next_keepalive = asyncio.get_running_loop().time() + SESSION_INTERVAL
            return self
        except BaseException:
            await self.__aexit__()
            raise

    async def __aexit__(self, *_):
        if self.session > 0:
            with suppress(Exception):
                await self.send(requestType="close", maxRequests=0)
        await self.ws.close()

    async def read(self, bank):
        # MA2's application keepalive is a session-only message. WebSocket
        # pings and playback reads do not replace it. Keep a single receiver:
        # response() handles an optional session reply before the playback.
        now = asyncio.get_running_loop().time()
        if self.next_keepalive is not None and now >= self.next_keepalive:
            await self.send()
            self.keepalives += 1
            self.next_keepalive = now + SESSION_INTERVAL
        start = bank.start // 5 * 5
        end = (bank.start + bank.count + 4) // 5 * 5
        await self.send(requestType="playbacks", startIndex=[start], itemsCount=[end - start],
                        pageIndex=bank.page, itemsType=[2], view=2, execButtonViewMode=2,
                        buttonsViewMode=0, maxRequests=1)
        async with asyncio.timeout(2):
            while True:
                try:
                    return bank.decode(await self.response("playbacks"))
                except ValueError as exc:
                    if str(exc) != "Page inattendue":
                        raise
                    # A late reply for the previous page must not end the session.

    async def wheels(self, group):
        self.preset_type = None
        await self.send(requestType="presetTypes", type="full", maxRequests=1)
        packet = await self.response("presetTypes")
        active = {preset_index(p) for p in packet.get("pre") or []
                  if isinstance(p, dict) and selected(p.get("s"))}
        index = active.pop() if len(active) == 1 else None
        if index is None:
            index = category(packet.get("presetType"))
        if index is None:
            # With no selected fixtures some versions only expose the current type on the pool.
            with suppress(TimeoutError):
                async with asyncio.timeout(.12):
                    await self.send(requestType="pool", pool="preset", itemsOffset=0,
                                    itemsCount=1, maxRequests=1)
                    pool = await self.response("pool")
                    if pool.get("pool") == "preset":
                        index = category(pool.get("presetType"))
        self.preset_type = index
        if index is not None:
            group = TYPES[index]
        return group, decode_encoders(packet, group)

    async def turn(self, token, steps, fine):
        await self.send(requestType="encoder", name=token, value=steps,
                        resolution=int(fine), maxRequests=0)

    async def control(self, page, index, **fields):
        await self.send(requestType="playbacks_userInput", pageIndex=page, execIndex=index,
                        maxRequests=0, **fields)

    async def key(self, page, index, button, down):
        await self.control(page, index, type=0, buttonId=button, pressed=down,
                           released=not down, cmdline="")
