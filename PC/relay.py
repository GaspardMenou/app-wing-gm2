import asyncio
import hmac
import json
import math
import re
import struct
from contextlib import suppress

from pythonosc.osc_message import OscMessage
from pythonosc.osc_message_builder import OscMessageBuilder
from console import Bank, GROUPS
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
        self.encoder_support = True
        self.surface = Surface(console)
        self.armed = False
        self.using_keys = False

    async def cancel_line(self):
        if self.using_keys:
            await self.console.press("ESC")
            self.using_keys = False

    async def release(self):
        for key in list(self.held):
            await self.console.key(*key, False)
            self.held.remove(key)

    async def handle(self, address, args):
        if address == "/wing/ping" and not args:
            return
        if address == "/wing/browse":
            previous = self.surface.view
            self.surface.browse(args)
            view = self.surface.view
            if (view and view[0] == "preset" and view != previous and self.armed
                    and asyncio.get_running_loop().time() <= self.fresh_until):
                await self.surface.command(f"PT {view[2]}")
                self.next_read = 0
            return
        if address == "/wing/group" and len(args) == 1 and args[0] in GROUPS:
            self.group = args[0]
            self.encoders = []
            self.next_read = 0
            return
        if address == "/wing/arm" and args == [0]:
            self.armed = False
            await self.release()
            await self.cancel_line()
            return
        if (address == "/wing/key" and len(args) == 4 and all(type(x) is int for x in args)
                and args[3] == 0 and tuple(args[:3]) in self.held):
            key = tuple(args[:3])
            await self.console.key(*key, False)
            self.held.remove(key)
            return
        if address == "/wing/bank" and len(args) == 3 and all(type(x) is int for x in args):
            bank = Bank(*args)
            if bank.valid():
                self.armed = False
                await self.release()
                await self.cancel_line()
                self.bank = bank
                self.requested = None
                self.strips = {}
                return
        if not self.bank or asyncio.get_running_loop().time() > self.fresh_until or not self.strips:
            return
        if address == "/wing/arm" and args == [1]:
            self.armed = True
            return
        if not self.armed:
            return
        if address == "/wing/press":
            if (len(args) == 1 and isinstance(args[0], str) and args[0] in PANEL_KEYS
                    and hasattr(self.console, "press")):
                await self.console.press(args[0])
                self.using_keys = args[0] not in ("ESC", "ENTER")
                await asyncio.sleep(.020)
                self.next_read = 0
            return
        if address == "/wing/selectGroup" and len(args) == 1 and args[0] in GROUPS:
            await self.surface.command(f"PT {GROUPS.index(args[0]) + 1}")
            await self.surface.set_layer("Value")
            self.group, self.encoders, self.next_read = args[0], [], 0
            return
        if address == "/wing/layer" and len(args) == 1 and args[0] in LAYERS:
            await self.surface.set_layer(args[0])
            self.next_read = 0
            return
        if address in ("/wing/pick", "/wing/number", "/wing/clearSelection"):
            if await self.surface.choose(address, args):
                self.encoders, self.next_read = [], 0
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
            if isinstance(line, str) and len(line) <= 120 and syntax.fullmatch(line):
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
                self.held.remove(key)

    async def feedback(self, writer):
        while True:
            bank = self.bank
            if bank:
                # Associate only requests sent before this particular console read.
                requested = self.requested
                strips = await self.console.read(bank)
                group = self.group
                now = asyncio.get_running_loop().time()
                if group and now >= self.next_read and self.encoder_support:
                    try:
                        active, wheels = await asyncio.wait_for(self.console.wheels(group), .26)
                    except (TimeoutError, KeyError, TypeError, AttributeError):
                        # A missing optional response must not block playback.
                        self.encoder_support = False
                        active, wheels = group, []
                    if group == self.group:
                        self.group = active
                        self.encoders = wheels
                        self.next_read = now + .18
                await self.surface.refresh()
                if self.bank is bank:
                    self.strips = strips
                    self.fresh_until = asyncio.get_running_loop().time() + 0.8
                    state = dict(page=bank.page, first=bank.start, count=bank.count, strips=list(strips.values()))
                    state["panelVersion"] = 1
                    if hasattr(self.console, "press"):
                        state.update(keyText=self.console.key_text, textRevision=self.console.text_revision)
                    state.update(group=self.group, encoders=self.encoders,
                                 library=self.surface.snapshot(), layer=self.surface.layer,
                                 simulated=getattr(self.console, "simulated", False))
                    writer.write(frame("/wing/state", json.dumps(state, allow_nan=False)))
                    await asyncio.wait_for(writer.drain(), 1)
                    if self.monitor:
                        self.monitor(dict(state, armed=self.armed, requested=requested))
            await asyncio.sleep(0.06)

    async def run(self, reader, writer):
        async def commands():
            while True:
                await self.handle(*await asyncio.wait_for(receive(reader), 2))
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

    def observe(self, data):
        self.last_feedback = asyncio.get_running_loop().time()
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
            self.last_feedback = 0.0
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
