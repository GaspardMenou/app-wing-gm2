import asyncio
import hmac
import json
import math
import re
import struct
from collections import deque
from contextlib import suppress

from pythonosc.osc_message import OscMessage
from pythonosc.osc_message_builder import OscMessageBuilder
from websockets.exceptions import ConnectionClosed
from console import Bank, GROUPS
import onpc_keys
from surface import Surface, LAYERS

PORT = 9072
PANEL_KEYS = frozenset((
    "0 1 2 3 4 5 6 7 8 9 PUNKT PLUS MINUS THRU IF AT FULL HIGH ENTER ESC "
    "CLEAR PREV NEXT SET SOLO ON OFF ASSIGN COPY TIME PAGE MACRO DELETE GOTO "
    "GO_PLUS GO_MINUS PAUSE SELECT FIXTURE SEQU CUE PRESET EDIT UPDATE EXEC "
    "STORE GROUP CHANNEL EFFECT MOVE BLIND FREEZE ALIGN TEMP FIX TOP LEARN "
    "PREVIEW UP DOWN VIEW"
).split())
COMMAND = re.compile(
    r"(?:Fixture|Channel|Group|Preset|Executor|Exec|Select|GoBack|Goto|Go|Off|Clear|Thru|At|Full|Time|"
    r"Load|Selfix|SelFix|Toggle|Fade|Delay|Value|World|Filter|SpecialMaster|Part|Attribute|Gel|"
    r"Sequence|Cue|Page|Effect|Next|Previous|Pause|On|Top|Temp|Fix|Learn|Blind|Freeze|"
    r"Preview|Highlight|Solo|Align|If|Up|Down|Set|View|Edit|[0-9 .+−-]){1,120}")
# Only a single, explicitly numbered object is permitted for show edits.
NUMBER = r"[0-9]{1,5}(?:\.[0-9]{1,5}){0,2}"
OBJECT = r"(?:Group|Preset|Exec|Executor|Sequence|Cue|Effect|View)"
PERCENT = r"(?:100|[0-9]{1,2})"
ASSIGN_FUNCTION = re.compile(
    r"Assign (?:(?:Go|GoBack|Pause|Off|On|Flash|Toggle|Temp|Load|Goto|Top|Fix|Learn|Black|ToFull|ToZero|Empty) ExecButton[123]"
    r"|(?:Master|Rate|Speed|Crossfade|CrossfadeA|CrossfadeB|StepFade|MasterFade|TempFade|Empty) Fader"
    r"|Macro [1-9][0-9]{0,4} At Executor) ([1-9][0-9]{0,2})\.([1-9][0-9]?)")
# Explicit, bounded destinations for the iPad editor. A master on a fader and
# the master driving an existing sequence are different operations on MA2.
EXEC_ADDRESS = r"([1-9][0-9]{0,2})\.([1-9][0-9]?)"
MASTER_NUMBER = r"(?:1\.(?:[1-9]|1[01])|2\.[1-6]|3\.(?:[1-9]|1[0-6])|4\.(?:[1-9]|1[0-5])|5\.(?:[1-9]|[1-4][0-9]|50))"
ASSIGN_OBJECT = re.compile(
    rf"Assign (?:(?:Sequence|Group|Effect|Timer) [1-9][0-9]{{0,4}}|SpecialMaster {MASTER_NUMBER}) At Executor {EXEC_ADDRESS}")
ASSIGN_OPTION = re.compile(
    rf"Assign Executor {EXEC_ADDRESS} /(?:SpeedMaster=(?:[0-9]|1[0-6])|RateMaster=(?:[0-9]|1[0-5])"
    r"|PlaybackMaster=(?:[0-9]|[1-4][0-9]|50))")
ASSIGN_EXTRA = re.compile(
    r"Assign (?:(?:StepInFade|StepOutFade) Fader|(?:GoFastBack|GoFastForward|DoubleSpeed|DoubleRate|"
    r"FlashOn|FlashGo|HalfSpeed|HalfRate|Kill|LoadPrev|LoadNext|Park|Rate1|Select|SelFix|Swop|SwopOn|SwopGo|Unpark)"
    rf" ExecButton[123]) {EXEC_ADDRESS}")
PROGRAM = re.compile(
    rf"(?:(?:Store|Update|Delete) {OBJECT} {NUMBER}|Update|Macro {NUMBER}|"
    rf'Label (?:{OBJECT}|Fixture|Channel|Macro) {NUMBER} "[\w .()+’\'-]{{1,48}}"|'
    rf"Appearance (?:{OBJECT}|Macro) {NUMBER} /r={PERCENT} /g={PERCENT} /b={PERCENT}|"
    rf"Assign (?:Exec|Executor) {NUMBER}|"
    rf"(?:Assign|Copy|Move) {OBJECT} {NUMBER} At (?:{OBJECT} )?{NUMBER})")


def frame(address, *args):
    message = OscMessageBuilder(address=address)
    for arg in args:
        message.add_arg(arg)
    data = message.build().dgram
    return struct.pack(">I", len(data)) + data


async def receive(reader):
    size, = struct.unpack(">I", await reader.readexactly(4))
    if not 4 <= size <= 65536 or size % 4:
        raise ValueError("Trame OSC invalide")
    msg = OscMessage(await reader.readexactly(size))
    return msg.address, msg.params


class Link:
    def __init__(self, console, monitor=None):
        self.monitor = monitor
        self.console = console
        self.requested = None
        self.bank = None
        self.strips = {}
        self.held = set()
        self.fresh_until = 0
        self.group = None
        self.encoders = []
        self.next_read = 0
        self.preset_type = None
        self.follow_page = None
        self.revision = 0
        self.surface = Surface(console)
        self.armed = False
        self.using_keys = False
        self.assignment_receipt = None
        self.mouse_enabled = (None if getattr(console, "simulated", False)
                              else getattr(console, "mouse_enabled", None))
        self.mouse_receipt = None
        self.mouse_ticket = 0
        self.mouse_window = deque(maxlen=10)
        self.mouse_after = 0
        self.control_epoch = 0
        self.epoch_client = False

    async def cancel_line(self):
        if self.using_keys:
            await self.console.press("ESC")
            self.using_keys = False

    async def release(self):
        for key in list(self.held):
            await self.console.key(*key, False)
            self.held.discard(key)

    async def handle(self, address, args):
        if address == "/wing/ping" and not args:
            return
        if address == "/wing/follow":
            if len(args) == 1 and type(args[0]) is int and 0 <= args[0] <= 415:
                self.follow_page = args[0]
                self.surface.browse([])
                self.next_read = 0
            return
        if address == "/wing/browse":
            self.follow_page = None
            previous = self.surface.view
            self.surface.browse(args)
            view = self.surface.view
            if (view and view[0] == "preset" and view != previous and self.armed
                    and asyncio.get_running_loop().time() <= self.fresh_until):
                await self.surface.command(f"PT {view[2]}")
                self.next_read = 0
            return
        if address == "/wing/group" and len(args) == 1 and args[0] in GROUPS:
            self.revision += 1
            self.group = args[0]
            self.encoders = []
            self.next_read = 0
            return
        if address == "/wing/arm" and args == [0]:
            self.armed = False
            self.mouse_window.clear()
            await self.release()
            await self.cancel_line()
            return
        if (address == "/wing/key" and len(args) == 4 and all(type(x) is int for x in args)
                and args[3] == 0 and tuple(args[:3]) in self.held):
            key = tuple(args[:3])
            await self.console.key(*key, False)
            self.held.discard(key)
            return
        if address == "/wing/bank" and len(args) == 3 and all(type(x) is int for x in args):
            bank = Bank(*args)
            if bank.valid():
                self.armed = False
                self.mouse_window.clear()
                await self.release()
                await self.cancel_line()
                self.bank = bank
                self.requested = None
                self.strips = {}
                return
        if not self.bank or asyncio.get_running_loop().time() > self.fresh_until or not self.strips:
            return
        if address == "/wing/arm":
            if args == [1] and not self.epoch_client and self.control_epoch == 0:
                self.armed = True
            elif (len(args) == 2 and all(type(arg) is int for arg in args)
                  and args == [1, self.control_epoch]):
                self.epoch_client = True
                self.armed = True
            return
        if not self.armed:
            return
        if address == "/wing/mouse":
            # Only a recent state of this bank can authorize a local shortcut.
            if (not self.epoch_client or len(args) != 3 or type(args[0]) is not int
                    or args[0] <= 0 or type(args[1]) is not int or type(args[2]) is not str
                    or args[2] not in onpc_keys.SHORTCUTS):
                return
            request_id, ticket, action = args
            if self.mouse_receipt and request_id <= self.mouse_receipt["id"]:
                return
            now = asyncio.get_running_loop().time()
            if not self.mouse_enabled or not self.mouse_enabled():
                result = "disabled"
            elif not any(t == ticket and now < expiry for t, expiry in self.mouse_window):
                result = "stale"
            elif self.held:
                result = "executorHeld"
            # Playback replies can retain text from a previous Web Remote
            # command. It isn't the local onPC line. Protect only a live edit.
            elif self.using_keys and getattr(self.console, "key_text", ""):
                result = "webLine"
            elif action != "Esc" and now < self.mouse_after:
                result = "cooldown"
            else:
                self.mouse_window.clear()
                result = onpc_keys.shortcut(action, self.mouse_enabled)
                if result == "sent":
                    self.mouse_after = 0 if action == "Esc" else now + .35
            self.mouse_receipt = dict(id=request_id, result=result)
            return
        if address == "/wing/assign":
            if (len(args) != 2 or type(args[0]) is not int or args[0] <= 0
                    or not isinstance(args[1], str) or len(args[1]) > 120):
                return
            request_id, line = args
            if self.assignment_receipt and request_id <= self.assignment_receipt["id"]:
                return
            match = (ASSIGN_FUNCTION.fullmatch(line) or ASSIGN_OBJECT.fullmatch(line)
                     or ASSIGN_OPTION.fullmatch(line) or ASSIGN_EXTRA.fullmatch(line))
            if not match or int(match[1]) != self.bank.page + 1 or int(match[2]) - 1 not in self.strips:
                self.assignment_receipt = dict(id=request_id, sent=False)
                return
            await self.cancel_line()
            await self.surface.command(line)
            self.assignment_receipt = dict(id=request_id, sent=True)
            return
        if address == "/wing/master":
            if len(args) == 1 and type(args[0]) is int and 0 <= args[0] <= 100:
                await self.surface.command(f"SpecialMaster 2.1 At {args[0]}")
            return
        if address == "/wing/value" and len(args) == 3:
            group, token, number = args
            if (group == self.group and isinstance(token, str)
                    and re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_ .-]{0,62}", token)
                    and any(item["token"] == token for item in self.encoders)
                    and self.surface.layer in (None, "Value") and isinstance(number, str)
                    and re.fullmatch(r"-?[0-9]{1,5}(?:\.[0-9]{1,3})?", number)
                    and abs(float(number)) <= 65535
                    and (group != "Dimmer" or 0 <= float(number) <= 100)):
                await self.surface.command(f'Attribute "{token}" At {number}')
                self.next_read = 0
            return
        if address == "/wing/press":
            if (len(args) == 1 and isinstance(args[0], str) and args[0] in PANEL_KEYS
                    and hasattr(self.console, "press")):
                await self.console.press(args[0])
                self.using_keys = args[0] not in ("ESC", "ENTER")
                self.next_read = 0
            return
        if address == "/wing/selectPreset":
            if (self.follow_page is not None and len(args) == 1
                    and type(args[0]) is int and args[0] in range(10)):
                self.follow_page = 0
                self.surface.browse([])
                self.revision += 1
                self.encoders, self.preset_type, self.next_read = [], None, 0
                await self.surface.command(f"PT {args[0]}")
                await self.surface.set_layer("Value")
            return
        if address == "/wing/selectGroup" and len(args) == 1 and args[0] in GROUPS:
            self.revision += 1
            await self.surface.command(f"PT {GROUPS.index(args[0]) + 1}")
            await self.surface.set_layer("Value")
            self.group, self.encoders, self.next_read = args[0], [], 0
            return
        if address == "/wing/layer" and len(args) == 1 and args[0] in LAYERS:
            self.revision += 1
            await self.surface.set_layer(args[0])
            self.encoders, self.next_read = [], 0
            return
        if address in ("/wing/pick", "/wing/number", "/wing/clearSelection"):
            if await self.surface.choose(address, args, following=self.follow_page is not None):
                self.revision += 1
                self.encoders, self.next_read = [], 0
            return
        if address == "/wing/dimStep" and len(args) == 3:
            token, steps, fine = args
            if (self.group == "Dimmer" and self.preset_type == 1 and self.encoders
                    and token == self.encoders[0]["token"] and self.surface.layer in (None, "Value")
                    and type(steps) is int and 0 < abs(steps) <= 32
                    and type(fine) is int and fine in (0, 1)
                    and not (self.using_keys and getattr(self.console, "key_text", ""))):
                # Relative levels preserve differences across the selection.
                delta = abs(steps) * (1 if fine else 5)
                await self.surface.command(f"At {'+' if steps > 0 else '-'} {delta // 10}.{delta % 10}")
                self.next_read = 0
            return
        if address == "/wing/turn" and len(args) == 4:
            group, token, steps, fine = args
            if (self.group == group and type(steps) is int and 0 < abs(steps) <= 256
                    and type(fine) is int and fine in (0, 1)
                    and any(item["token"] == token for item in self.encoders)):
                await self.console.turn(token, steps, fine)
                self.next_read = 0
            return
        if address in ("/wing/command", "/wing/program") and len(args) == 1:
            line = args[0]
            syntax = PROGRAM if address == "/wing/program" else COMMAND
            if not isinstance(line, str) or len(line) > 120:
                return
            assignment = ASSIGN_FUNCTION.fullmatch(line) if address == "/wing/program" else None
            if assignment:
                if int(assignment[1]) != self.bank.page + 1 or int(assignment[2]) - 1 not in self.strips:
                    return
            if assignment or syntax.fullmatch(line):
                await self.cancel_line()
                await self.console.send(requestType="command", command=line.replace("−", "-"), maxRequests=0)
            return
        if len(args) < 3 or any(type(x) is not int for x in args[:2]):
            return
        page, index = args[:2]
        strip = self.strips.get(index)
        if page != self.bank.page or not strip:
            return
        if address == "/wing/fader" and len(args) == 3 and strip["level"] is not None:
            v = args[2]
            if type(v) is float and math.isfinite(v) and 0 <= v <= 1:
                value = strip["low"] + v * (strip["high"] - strip["low"])
                await self.console.control(page, index, type=1, faderValue=value)
                self.requested = (index, v)
        if address == "/wing/key" and len(args) == 4 and all(type(x) is int for x in args[2:]):
            button, down = args[2:]
            key = page, index, button
            if button not in range(3) or down not in (0, 1) or bool(down) == (key in self.held):
                return
            if down:
                if not strip["keys"][button]["title"]:
                    return
                self.held.add(key)
            await self.console.key(*key, bool(down))
            if not down:
                self.held.discard(key)

    async def feedback(self, writer):
        while True:
            bank = self.bank
            if bank:
                # Associate only requests sent before this particular console read.
                requested = self.requested
                try:
                    strips = await asyncio.wait_for(self.console.read(bank), 2.2)
                except TimeoutError:
                    # A dropped playback reply can recover without a new Web Remote login.
                    await self.release()
                    strips = await asyncio.wait_for(self.console.read(bank), 2.2)
                group = self.group
                revision = self.revision
                now = asyncio.get_running_loop().time()
                if group and now >= self.next_read:
                    retry = .18
                    try:
                        active, wheels = await asyncio.wait_for(self.console.wheels(group), .26)
                        preset = getattr(self.console, "preset_type", None)
                    except (TimeoutError, KeyError, TypeError, AttributeError):
                        active, wheels, preset, retry = group, [], None, .75
                    if revision == self.revision:
                        self.group = active
                        self.encoders = wheels
                        self.preset_type = preset
                        self.next_read = now + retry
                if self.follow_page is not None:
                    view = (("preset", self.follow_page, self.preset_type)
                            if self.preset_type is not None else None)
                    if self.surface.view != view:
                        self.surface.browse(view)
                await self.surface.refresh()
                if self.bank is bank:
                    self.strips = strips
                    self.fresh_until = asyncio.get_running_loop().time() + 0.8
                    state = dict(page=bank.page, first=bank.start, count=bank.count, strips=list(strips.values()))
                    state["panelVersion"] = 1
                    if hasattr(self.console, "press"):
                        state.update(keyText=self.console.key_text, textRevision=self.console.text_revision)
                    if self.mouse_enabled:
                        state.update(mouseKeys=self.mouse_enabled(), mouseReceipt=self.mouse_receipt)
                        if state["mouseKeys"]:
                            self.mouse_ticket += 1
                            self.mouse_window.append((self.mouse_ticket, asyncio.get_running_loop().time() + .6))
                            state["mouseTicket"] = self.mouse_ticket
                        else:
                            self.mouse_window.clear()
                    state.update(group=self.group, encoders=self.encoders, followPresets=True, dimmerSteps=True,
                                 controlEpoch=self.control_epoch,
                                 presetType=self.preset_type, directValues=True,
                                 assignVersion=1, assignmentReceipt=self.assignment_receipt,
                                 library=self.surface.snapshot(), layer=self.surface.layer,
                                 simulated=getattr(self.console, "simulated", False))
                    writer.write(frame("/wing/state", json.dumps(state, allow_nan=False)))
                    await asyncio.wait_for(writer.drain(), 5)
                    if self.monitor:
                        self.monitor(dict(state, armed=self.armed, requested=requested,
                                          keepalives=getattr(self.console, "keepalives", 0)))
            await asyncio.sleep(0.06)

    async def run(self, reader, writer):
        async def commands():
            while True:
                # Keep any partial OSC frame intact across a short Wi-Fi gap.
                message = asyncio.create_task(receive(reader))
                try:
                    done, _ = await asyncio.wait({message}, timeout=1.4)
                    if not done:
                        if self.epoch_client:
                            self.armed = False
                            self.mouse_window.clear()
                            self.control_epoch += 1
                            await self.release()
                            await self.cancel_line()
                        # Old clients cannot acknowledge a new epoch. Preserve
                        # their earlier timeout while armed.
                        wait = .6 if self.armed else 6.6
                        await asyncio.wait_for(message, wait)
                    await self.handle(*message.result())
                finally:
                    if not message.done():
                        message.cancel()
                    await asyncio.gather(message, return_exceptions=True)
        tasks = [asyncio.create_task(commands()), asyncio.create_task(self.feedback(writer))]
        try:
            done, _ = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            for task in done:
                task.result()
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
            await self.release()


class Relay:
    def __init__(self, code, factory, status, monitor=None):
        self.monitor = monitor
        self.code, self.factory, self.status = code, factory, status
        self.active = False
        self.clients = set()
        self.last_feedback = 0.0
        self.current_type = None
        self.changes = 0
        self.sessions = 0
        self.gaps = 0
        self.keepalives = 0
        self.last_failure = None
        self.mouse_result = None
        self._epoch = 0

    def observe(self, data):
        now = asyncio.get_running_loop().time()
        self.keepalives = data.get("keepalives", 0)
        self.mouse_result = (data.get("mouseReceipt") or {}).get("result")
        epoch = data.get("controlEpoch", 0)
        if (self.last_feedback and now - self.last_feedback > .8) or epoch != self._epoch:
            self.gaps += 1
        self._epoch = epoch
        self.last_feedback = now
        current = data.get("presetType")
        if current is not None and self.current_type not in (None, current):
            self.changes += 1
        self.current_type = current
        if self.monitor:
            self.monitor(data)

    async def client(self, reader, writer):
        task = asyncio.current_task()
        self.clients.add(task)
        accepted = False
        try:
            address, args = await asyncio.wait_for(receive(reader), 4)
            if (address != "/wing/hello" or len(args) != 1 or not isinstance(args[0], str)
                    or not hmac.compare_digest(args[0].encode(), self.code.encode())):
                writer.write(frame("/wing/error", "Code incorrect ou relais occupé"))
                await writer.drain()
                return
            if self.active:
                writer.write(frame("/wing/error", "Relais occupé"))
                await writer.drain()
                return
            self.active = accepted = True
            self.sessions += 1
            self.mouse_result = None
            self.keepalives = 0
            self._epoch = 0
            self.last_feedback = 0.0
            self.current_type, self.changes = None, 0
            self.status("iPad connecté · ouverture de session…")
            async with self.factory() as console:
                self.status("Simulation · iPad connecté" if getattr(console, "simulated", False)
                            else "iPad et onPC connectés")
                await Link(console, self.observe).run(reader, writer)
        except (asyncio.IncompleteReadError, ConnectionResetError):
            if accepted:
                self.status("iPad déconnecté · en attente")
        except Exception as error:
            if accepted:
                # Only expose a fixed category. Exception text may include private data.
                self.last_failure = ("webremote-closed" if isinstance(error, ConnectionClosed) else
                                     "timeout" if isinstance(error, TimeoutError) else
                                     "invalid-response" if isinstance(error, ValueError) else "other")
                message = str(error) if type(error) is ValueError else "Connexion interrompue · vérifier IP et Web Remote"
                self.status(message)
                with suppress(Exception):
                    writer.write(frame("/wing/error", message))
                    await writer.drain()
        finally:
            if accepted:
                self.active = False
                if self.monitor:
                    self.monitor(None)
            writer.close()
            self.clients.discard(task)

    async def stop(self):
        for task in list(self.clients):
            task.cancel()
        await asyncio.gather(*self.clients, return_exceptions=True)
