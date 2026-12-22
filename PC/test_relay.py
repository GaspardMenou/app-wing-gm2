import asyncio
import json
import unittest
from unittest.mock import patch

from websockets.asyncio.server import serve

from console import Bank, Console, TYPES, decode_encoders
from relay import Link, Relay, frame, receive
from wing import advertisement, SERVICE
from simulator import Simulator


def playback(start, count, value=35):
    blocks = [dict(fader=dict(min=0, max=100, v=value), button1=dict(t="Flash", s=True))
              for _ in range(count)]
    section = dict(iExec=start, tt=dict(t="Éclairage"), executorBlocks=blocks, isRun=True)
    return dict(responseType="playbacks", itemGroups=[dict(itemsType=2, items=[[section]])])


class RelayTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.events = asyncio.Queue()
        self.value = 35
        self.active_type = 2
        self.no_marker = False
        self.drop_types = 0
        self.requests = []
        self.keepalives = []
        self.ma = await serve(self.onpc, "127.0.0.1", 0)
        port = self.ma.sockets[0].getsockname()[1]
        self.relay = Relay("12345678", lambda: Console(f"127.0.0.1:{port}", "sim", "sim"), lambda s: None)
        self.server = await asyncio.start_server(self.relay.client, "127.0.0.1", 0)
        self.reader, self.writer = await asyncio.open_connection("127.0.0.1", self.server.sockets[0].getsockname()[1])

    async def asyncTearDown(self):
        self.writer.close()
        await self.writer.wait_closed()
        self.server.close()
        await self.server.wait_closed()
        await self.relay.stop()
        self.ma.close()
        await self.ma.wait_closed()

    async def onpc(self, ws):
        await ws.send('{"status":"server ready"}')
        async for message in ws:
            data = json.loads(message)
            kind = data.get("requestType")
            if not kind and data == {"session": 0}:
                await ws.send('{"session":123,"forceLogin":true}')
            elif not kind:
                self.keepalives.append(message)
                if len(self.keepalives) % 2:
                    await ws.send('{"session":123,"forceLogin":false}')
            elif kind == "login":
                assert '"requestType":"login"' in message and data["session"] == 123
                await ws.send('{"responseType":"login","result":true}')
            elif kind == "keyname":
                await self.events.put(data)
                if data["value"] == 0:
                    await ws.send(json.dumps(dict(text={"ASSIGN":"Assign ", "ESC":""}.get(data["keyname"], ""))))
            elif kind == "playbacks":
                self.requests.append(data)
                await ws.send(json.dumps(playback(data["startIndex"][0], data["itemsCount"][0], self.value)))
            elif kind == "presetTypes":
                if self.drop_types:
                    self.drop_types -= 1
                    continue
                name = TYPES[self.active_type]
                attrs = [dict(n="PAN", np="Pan", t="30°"), dict(n="TILT", np="Tilt", t="12°")]
                if self.active_type != 2:
                    attrs = [dict(n=name.upper(), np=name, t=0)]
                await ws.send(json.dumps(dict(responseType="presetTypes", type="full",
                    pre=[dict(np="Inactive", s="0"), dict(n=" " + name.lower(), s=not self.no_marker,
                                                          fea=[dict(att=attrs)])])))
            elif kind == "pool":
                await ws.send(json.dumps(dict(responseType="pool", pool="preset",
                                              itemsOffset=data["itemsOffset"], presetType=self.active_type,
                                              data=[dict(t=TYPES[self.active_type], selected=True)])))
            elif kind != "close":
                await self.events.put(data)

    def send(self, path, *args):
        self.writer.write(frame("/wing/" + path, *args))

    async def snapshot(self):
        name, args = await asyncio.wait_for(receive(self.reader), 2)
        self.assertEqual(name, "/wing/state", args)
        return json.loads(args[0])

    async def begin(self):
        self.send("hello", "12345678")
        self.send("bank", 0, 0, 6)
        return await self.snapshot()

    async def test_mouse_shortcut_requires_arm_ticket_and_opt_in_no_web_remote_echo(self):
        enabled = True
        console = self.relay.factory()
        console.mouse_enabled = lambda: enabled
        self.relay.factory = lambda: console

        async def receipt(i, result):
            for _ in range(10):
                state = await self.snapshot()
                if state["mouseReceipt"] == dict(id=i, result=result):
                    return state
            self.fail(f"Missing mouse receipt {i} {result}")

        with patch("onpc_keys.shortcut", return_value="sent") as shortcut:
            state = await self.begin()
            ticket = state["mouseTicket"]
            self.send("mouse", 1, ticket, "Store")  # read-only
            self.send("arm", 1, 0)
            self.send("mouse", 2, ticket, "Assign")
            self.send("mouse", 3, ticket, "Store", "Enter")
            self.send("mouse", 4, ticket + 200, "Store")
            state = await receipt(4, "stale")
            shortcut.assert_not_called()
            ticket = state["mouseTicket"]
            self.send("mouse", 5, ticket, "Store")
            self.send("mouse", 5, ticket, "Store")
            state = await receipt(5, "sent")
            self.send("mouse", 6, ticket, "Esc")
            state = await receipt(6, "stale")
            shortcut.assert_called_once_with("Store", console.mouse_enabled)
            self.send("mouse", 7, state["mouseTicket"], "Esc")
            state = await receipt(7, "sent")
            enabled = False
            self.send("mouse", 8, state["mouseTicket"], "Label")
            state = await receipt(8, "disabled")
            self.assertFalse(state["mouseKeys"])
            self.assertNotIn("mouseTicket", state)
            self.assertEqual(shortcut.call_count, 2)
            self.assertTrue(self.events.empty())

    async def test_store_pc_ignores_old_web_text_and_allows_explicit_cancel(self):
        console = self.relay.factory()
        console.mouse_enabled = lambda: True
        console.key_text = "Old text from a playback reply"
        link = Link(console)
        link.bank = Bank(0, 0, 6)
        link.strips = {0: {}}
        link.fresh_until = asyncio.get_running_loop().time() + .8
        await link.handle("/wing/arm", [1, 0])

        async def press(i, name, result):
            link.mouse_window.append((i, asyncio.get_running_loop().time() + .6))
            await link.handle("/wing/mouse", [i, i, name])
            self.assertEqual(link.mouse_receipt, dict(id=i, result=result))

        with patch("onpc_keys.shortcut", return_value="sent") as shortcut:
            await press(1, "Store", "sent")
            await press(2, "Store", "cooldown")
            await press(3, "Esc", "sent")
            await press(4, "Store", "sent")
            link.held.add((0, 0, 0))
            await press(5, "Esc", "executorHeld")
            link.held.clear()
            link.using_keys = True
            await press(6, "Store", "webLine")
            self.assertEqual([call.args[0] for call in shortcut.call_args_list], ["Store", "Esc", "Store"])
            self.assertEqual(console.key_text, "Old text from a playback reply")

    async def event(self):
        return await asyncio.wait_for(self.events.get(), 1)

    async def test_real_tcp_feedback_and_controls(self):
        readings = []
        self.relay.monitor = readings.append
        state = await self.begin()
        self.assertEqual(len(state["strips"]), 6)
        self.assertEqual(state["strips"][0]["level"], 0.35)
        self.assertEqual(state["strips"][0]["name"], "Éclairage")
        self.value = 71
        self.assertEqual((await self.snapshot())["strips"][3]["level"], 0.71)
        self.send("fader", 0, 2, 0.3)  # locked
        self.send("arm", 1)
        self.send("fader", 1, 2, 0.4)  # wrong page
        self.send("fader", 0, 2, 1.5)
        self.send("fader", 0, 2, 0.5)
        self.assertEqual((await self.event())["faderValue"], 50)
        self.value = 50
        for _ in range(5):
            report = await self.snapshot()
            if readings[-1]["requested"] and report["strips"][2]["level"] == .50:
                break
        self.assertEqual(readings[-1]["requested"], (2, .5))
        self.assertEqual(report["strips"][2]["level"], .50)
        self.assertNotIn("requested", report)
        self.value = 24
        self.assertEqual((await self.snapshot())["strips"][2]["level"], .24)
        self.assertEqual(readings[-1]["requested"], (2, .5))
        self.send("command", "Delete Show")
        self.send("command", "Fixture 1 At 30")
        self.assertEqual((await self.event())["command"], "Fixture 1 At 30")
        self.send("key", 0, 1, 0, 1)
        self.assertTrue((await self.event())["pressed"])
        self.writer.close()
        self.assertTrue((await self.event())["released"])

    async def test_wifi_gap_preserves_session_and_rejects_delayed_commands(self):
        state = await self.begin()
        self.assertEqual(state["controlEpoch"], 0)
        self.send("arm", 1, 0)
        self.send("key", 0, 0, 0, 1)
        self.assertTrue((await self.event())["pressed"])
        late = frame("/wing/fader", 0, 1, .9)
        self.writer.write(late[:7])
        release = await asyncio.wait_for(self.events.get(), 2.5)
        self.assertTrue(release["released"])
        await asyncio.sleep(.8)  # Long enough to have killed the old TCP session.
        self.writer.write(late[7:])
        self.send("arm", 1, 0)
        self.send("master", 0)
        self.send("arm", 1)
        self.send("press", "FULL")
        async with asyncio.timeout(2):
            while (await self.snapshot())["controlEpoch"] != 1:
                pass
        self.send("arm", 1, 1)
        self.send("fader", 0, 1, .5)
        self.assertEqual((await self.event())["faderValue"], 50)
        self.assertEqual(self.relay.sessions, 1)
        self.assertEqual(self.relay.gaps, 1)
        self.assertTrue(self.events.empty())

    async def test_skip_stale_page_without_renewing_session(self):
        from unittest.mock import AsyncMock
        console = Console("127.0.0.1", "test", "test")
        console.ws = AsyncMock()
        console.ws.recv.side_effect = [json.dumps(dict(playback(0, 6, 90), pageIndex=0)),
                                       json.dumps(dict(playback(0, 6, 35), pageIndex=1))]
        self.assertAlmostEqual((await console.read(Bank(1, 0, 6)))[0]["level"], .35)
        self.assertEqual(console.ws.send.await_count, 1)

    async def test_ma_session_renewed_during_continuous_playback(self):
        from unittest.mock import patch
        with patch("console.SESSION_INTERVAL", .16):
            await self.begin()
            async with asyncio.timeout(2):
                while len(self.keepalives) < 3:
                    state = await self.snapshot()
                    self.assertEqual(len(state["strips"]), 6)
            self.assertGreater(len(self.requests), len(self.keepalives))
            self.assertTrue(all(m == '{"session":123}' for m in self.keepalives))
            self.assertEqual(self.relay.sessions, 1)
            self.assertEqual(self.relay.keepalives, len(self.keepalives))
            self.assertNotIn("keepalives", state)
            self.assertTrue(self.events.empty())

    async def test_ma_renewal_never_accepts_another_session(self):
        from unittest.mock import AsyncMock
        console = Console("127.0.0.1", "test", "test")
        console.session = 123
        console.next_keepalive = 0
        console.ws = AsyncMock()
        console.ws.recv.return_value = '{"session":124,"forceLogin":true}'
        with self.assertRaisesRegex(ValueError, "Session MA interrompue"):
            await console.read(Bank(0, 0, 6))
        self.assertEqual(console.ws.send.await_args_list[0].args, ('{"session":123}',))

    async def test_bank_switch_releases_and_locks(self):
        await self.begin()
        self.send("arm", 1)
        self.send("key", 0, 1, 0, 1)
        await self.event()
        self.send("bank", 1, 15, 15)
        self.assertTrue((await self.event())["released"])
        state = await self.snapshot()
        self.assertEqual(state["first"], 15)
        self.assertEqual(len(state["strips"]), 15)
        self.send("fader", 1, 16, 0.5)
        await self.snapshot()
        self.assertTrue(self.events.empty())

    async def test_invalid_code(self):
        self.send("hello", "00000000")
        self.assertEqual((await receive(self.reader))[0], "/wing/error")
        self.assertFalse(self.relay.active)

    async def test_programming_requires_arm_and_specific_numbered_commands(self):
        await self.begin()
        self.send("program", "Store Cue 3")
        self.send("arm", 1)
        for line in ["Delete Show", "Delete Group 1 Thru 8", "Store", "Store Cue 1; Off",
                     "Macro 1 + 3", "Assign Fixture 1 At Exec 1", "Copy Group 1 At"]:
            self.send("program", line)
        self.send("command", "Store Cue 2")
        for action in ["Store Cue 4", "Store Preset 2.3", "Copy Group 3 At 5",
                       "Assign Sequence 2 At Exec 1.4", "Update", "Delete Cue 3.2"]:
            self.send("program", action)
            self.assertEqual((await self.event())["command"], action)
        for action in ["Fixture 1 Thru 7 At 30", "Previous", "GoBack Exec 1.3", "Goto Cue 3", "Highlight"]:
            self.send("command", action)
            self.assertEqual((await self.event())["command"], action)

    async def test_panel_text_inside_playback_reply(self):
        from unittest.mock import AsyncMock
        console = Console("127.0.0.1", "test", "test")
        console.ws = AsyncMock()
        console.ws.recv.return_value = json.dumps(dict(playback(0, 6), text="Appearance "))
        self.assertEqual(len(await console.read(Bank(0, 0, 6))), 6)
        self.assertEqual((console.key_text, console.text_revision), ("Appearance", 1))

    async def test_native_keys_and_command_line(self):
        state = await self.begin()
        self.assertEqual(state["panelVersion"], 1)
        self.send("press", "FULL")
        self.send("arm", 1)
        self.send("press", "not a key")
        self.send("press", "ASSIGN", 1)
        self.send("press", "ASSIGN")
        for value in (1, 0):
            event = await self.event()
            self.assertEqual((event["keyname"], event["value"]), ("ASSIGN", value))
        async with asyncio.timeout(1):
            while (await self.snapshot())["keyText"] != "Assign":
                pass
        self.send("arm", 0)
        for value in (1, 0):
            event = await self.event()
            self.assertEqual((event["keyname"], event["value"]), ("ESC", value))
        async with asyncio.timeout(1):
            while (await self.snapshot())["keyText"]:
                pass

    async def test_panel_edit_values(self):
        await self.begin()
        self.send("arm", 1)
        for line in ['Label Group 1 "A"; Off', 'Label Group 1 "A\nB"', 'Label Show 1 "X"',
                     "Appearance Group 1 /r=101 /g=0 /b=0", "Appearance Group 2 Thru 9"]:
            self.send("program", line)
        for line in ['Label Group 3 "Contre été"', "Appearance Preset 2.4 /r=100 /g=25 /b=0",
                     "Assign Sequence 2 At Executor 3.6"]:
            self.send("program", line)
            self.assertEqual((await self.event())["command"], line)

    async def test_reconnect_after_interruption(self):
        await self.begin()
        self.send("arm", 1)
        self.send("fader", 0, 0, 0.5)
        self.assertEqual((await self.event())["faderValue"], 50)
        port = self.server.sockets[0].getsockname()[1]
        for code, expected in [("00000000", "Code incorrect ou relais occupé"),
                               ("12345678", "Relais occupé")]:
            reader, writer = await asyncio.open_connection("127.0.0.1", port)
            writer.write(frame("/wing/hello", code))
            self.assertEqual(await receive(reader), ("/wing/error", [expected]))
            writer.close()
            await writer.wait_closed()
        self.writer.close()
        await self.writer.wait_closed()
        async with asyncio.timeout(2):
            while self.relay.active:
                await asyncio.sleep(.01)
        self.reader, self.writer = await asyncio.open_connection("127.0.0.1", port)
        self.value = 42
        self.assertEqual((await self.begin())["strips"][0]["level"], .42)
        self.send("fader", 0, 0, .9)
        await self.snapshot()
        self.assertTrue(self.events.empty())
        self.send("arm", 1)
        self.send("fader", 0, 0, .75)
        self.assertEqual((await self.event())["faderValue"], 75)

    def test_out_of_bank(self):
        with self.assertRaises(ValueError):
            Bank(0, 15, 15).decode(playback(0, 6))

    def test_speed_reads_tempo_not_fader_percentage(self):
        data = playback(0, 6, 50)
        item = data["itemGroups"][0]["items"][0][0]
        item["tt"]["t"] = "Speed 1"  # A user label alone is not evidence.
        blocks = item["executorBlocks"]
        blocks[0]["fader"].update(tt="Speed", vT="128,5 BPM")
        blocks[1]["fader"].update(tt="SpeedMaster 2", vT="2 Hz")
        blocks[2]["fader"].update(tt="Speed", vT="0.5s")
        blocks[3]["fader"].update(tt="Speed", vT="50%")
        blocks[4]["fader"].update(vT="80")
        for i, key in enumerate(("DS", "HS", "Learn"), 1):
            blocks[4][f"button{i}"] = {"t": key}
        blocks[5]["fader"].update(tt="Master", vT="50")
        strips = Bank(0, 0, 6).decode(data)
        self.assertEqual([strips[i].get("bpm") for i in range(6)], [128.5, 120, 120, None, 80, None])
        self.assertTrue(strips[3]["isSpeed"])
        self.assertNotIn("isSpeed", strips[5])
        self.assertTrue(all(s["level"] == .5 for s in strips.values()))

    async def test_relative_dimmer_resolution_and_guards(self):
        self.active_type = 1
        await self.begin()
        self.send("group", "Dimmer")
        async with asyncio.timeout(2):
            while not (state := await self.snapshot())["encoders"]:
                pass
        self.assertTrue(state["dimmerSteps"])
        self.send("dimStep", "DIMMER", 1, 0)  # locked
        self.send("arm", 1)
        for args in [("PAN", 1, 1), ("DIMMER", 33, 1), ("DIMMER", -4, 2)]:
            self.send("dimStep", *args)
        for steps, fine, text in [(3, 0, "At + 1.5"), (3, 1, "At + 0.3"), (-1, 1, "At - 0.1")]:
            self.send("dimStep", "DIMMER", steps, fine)
            self.assertEqual((await self.event())["command"], text)
        self.send("layer", "Fade")
        self.assertEqual((await self.event())["command"], "Layer Fade")
        async with asyncio.timeout(2):
            while (await self.snapshot())["layer"] != "Fade":
                pass
        self.send("dimStep", "DIMMER", 1, 1)
        await self.snapshot()
        self.assertTrue(self.events.empty())

    def test_ma2_page_and_zero(self):
        data = playback(0, 5)
        data.update(iPage=1, responseSubType=2)
        blocks = data["itemGroups"][0]["items"][0][0]["executorBlocks"]
        del blocks[0]["fader"]["v"]
        del blocks[1]["fader"]
        strips = Bank(0, 0, 6).decode(data)
        self.assertEqual(strips[0]["level"], 0)
        self.assertIsNone(strips[1]["level"])
        with self.assertRaises(ValueError):
            Bank(1, 0, 6).decode(data)

    async def test_ma2_blocks(self):
        await self.begin()
        self.send("bank", 0, 6, 6)
        state = await self.snapshot()
        self.assertEqual([x["id"] for x in state["strips"]], list(range(6, 12)))
        self.assertEqual(self.requests[-1]["startIndex"], [5])
        self.assertEqual(self.requests[-1]["itemsCount"], [10])

    async def test_encoder_scope_and_precision(self):
        await self.begin()
        self.send("group", "Position")
        for _ in range(4):
            state = await self.snapshot()
            if state["encoders"]:
                break
        self.assertEqual(state["encoders"][0]["value"], "30°")
        self.send("turn", "Position", "PAN", 8, 0)  # locked
        self.send("arm", 1)
        self.send("turn", "Color", "PAN", 7, 0)
        self.send("turn", "Position", "INVALID", 7, 0)
        self.send("turn", "Position", "PAN", -3, 1)
        message = await self.event()
        self.assertEqual(message, dict(requestType="encoder", name="PAN", value=-3,
                                       resolution=1, maxRequests=0, session=123))
        self.send("turn", "Position", "TILT", 15, 0)
        self.assertEqual((await self.event())["value"], 15)

    async def test_rotary_simulator(self):
        self.relay.factory = lambda: Simulator(lambda text: None)
        await self.begin()
        self.send("group", "Position")
        current = await self.snapshot()
        self.assertEqual(current["encoders"][0]["name"], "Pan")
        self.send("arm", 1)
        self.send("turn", "Position", "Pan", -10, 1)
        for _ in range(5):
            state = await self.snapshot()
            if state["encoders"][0]["value"] == "49.60%":
                break
        self.assertEqual(state["encoders"][0]["value"], "49.60%")
        self.assertEqual(state["encoders"][1]["value"], "50.00%")

    async def test_follow_no_echo_after_timeout_or_external_change(self):
        await self.begin()
        self.drop_types = 1
        self.send("group", "Position")
        self.send("follow", 0)
        self.send("selectPreset", 4)  # locked
        self.assertIsNone((await self.snapshot())["presetType"])
        for index in (2, 4, 5, 6):
            self.no_marker = index == 5
            self.active_type = index
            self.send("ping")
            async with asyncio.timeout(2):
                while True:
                    state = await self.snapshot()
                    if state["presetType"] == index and state["library"]:
                        break
            self.assertTrue(state["followPresets"])
            self.assertEqual(state["group"], TYPES[index])
            self.assertEqual(state["library"]["category"], index)
            self.assertEqual(state["library"]["items"][0]["number"], f"{index}.1")
            if index != 2:
                self.assertEqual(state["encoders"][0]["value"], "0")
            self.assertTrue(self.events.empty())
            self.send("arm", 1)
        self.assertEqual(self.relay.changes, 3)
        self.send("pick", "preset", 0, 4, 0)  # stale
        self.send("selectPreset", 10)
        self.send("selectPreset", 2)
        self.assertEqual((await self.event())["command"], "PT 2")
        self.assertEqual((await self.event())["command"], "Layer Value")

    async def test_master_values_assignments_and_locked_traffic(self):
        await self.begin()
        self.send("group", "Position")
        state = await self.snapshot()
        self.assertTrue(state["directValues"])
        self.send("master", 98)
        self.send("value", "Position", "PAN", "2")
        self.send("arm", 1)
        for value in (101, -1, "90", 0.5):
            self.send("master", value)
        self.send("master", 63)
        self.assertEqual((await self.event())["command"], "SpecialMaster 2.1 At 63")
        for value in ("30; Off", "NaN", "1e3", "65536", "1.1234", 5):
            self.send("value", "Position", "PAN", value)
        self.send("value", "Color", "PAN", "2")
        self.send("value", "Position", "BAD", "2")
        self.send("value", "Position", "PAN", "-30.125")
        self.assertEqual((await self.event())["command"], 'Attribute "PAN" At -30.125')
        for bad in ("Assign Go ExecButton4 1.1", "Assign Rate Fader 2.1", "Assign Go ExecButton1 1.7",
                    "Assign Off Fader 1.1", "Assign Go ExecButton1 1.1; Off"):
            self.send("program", bad)
        for valid in ("Assign Off ExecButton3 1.1", "Assign Master Fader 1.2", "Assign Sequence 9 At Executor 1.3"):
            self.send("program", valid)
            self.assertEqual((await self.event())["command"], valid)
        self.active_type = 1
        async with asyncio.timeout(1):
            while (await self.snapshot())["presetType"] != 1:
                pass
        self.send("value", "Dimmer", "DIMMER", "101")
        self.send("value", "Dimmer", "DIMMER", "-10")
        self.send("value", "Dimmer", "DIMMER", "35.5")
        self.assertEqual((await self.event())["command"], 'Attribute "DIMMER" At 35.5')

    async def test_library_selection_changes_wheels(self):
        self.relay.factory = lambda: Simulator(lambda text: None)
        await self.begin()
        self.send("group", "Position")
        self.send("browse", "fixture", 0, 2)
        state = await self.snapshot()
        self.assertEqual(len(state["library"]["items"]), 24)
        self.assertNotIn("action", state["library"]["items"][3])
        self.send("arm", 1)
        self.send("pick", "fixture", 0, 2, 3)  # fixed PAR in simulator
        state = await self.snapshot()
        self.assertTrue(state["library"]["items"][3]["selected"])
        self.assertFalse(state["encoders"])
        self.send("clearSelection")
        self.send("browse", "effect", 0, 2)
        self.send("number", "effect", 0, 2, 5)
        self.assertEqual((await self.snapshot())["layer"], "EffectSpeed")
        self.send("layer", "EffectPhase")
        self.assertEqual((await self.snapshot())["layer"], "EffectPhase")
        self.send("selectGroup", "Color")
        state = await self.snapshot()
        self.assertEqual(state["group"], "Color")
        self.assertEqual(state["encoders"][0]["name"], "Red")
        self.assertEqual(state["layer"], "Value")

    async def test_scoped_assignment_editor(self):
        state = await self.begin()
        self.assertEqual(state["assignVersion"], 1)
        self.send("assign", 1, "Assign SpecialMaster 3.1 At Executor 1.2")
        self.send("arm", 1)
        seq = 2
        for invalid in ("Assign SpecialMaster 3.17 At Executor 1.2", "Assign SpecialMaster 4.16 At Executor 1.2",
                        "Assign SpecialMaster 2.0 At Executor 1.2", "Assign Executor 1.1 /SpeedMaster=17",
                        "Assign Executor 1.1 /RateMaster=16", "Assign Executor 1.1 /PlaybackMaster=51",
                        "Assign Group 1 At Executor 2.1", "Assign Sequence 2 At Executor 1.7",
                        "Assign Timer 0 At Executor 1.1", "Assign Macro 1 At Executor 1.2; Off",
                        "Assign Go Thru 2", "Assign Off ExecButton4 1.3", "Delete Executor 1.3"):
            self.send("assign", seq, invalid)
            seq += 1
        async with asyncio.timeout(2):
            while (await self.snapshot())["assignmentReceipt"] != dict(id=seq - 1, sent=False):
                pass
        self.assertTrue(self.events.empty())
        for line in ("Assign Group 1 At Executor 1.2", "Assign SpecialMaster 3.15 At Executor 1.2",
                     "Assign SpecialMaster 5.50 At Executor 1.2", "Assign SpecialMaster 1.11 At Executor 1.3",
                     "Assign SpecialMaster 2.1 At Executor 1.3", "Assign SpecialMaster 4.15 At Executor 1.3",
                     "Assign Timer 2 At Executor 1.3", "Assign Executor 1.1 /RateMaster=0",
                     "Assign Executor 1.1 /SpeedMaster=16", "Assign Executor 1.1 /PlaybackMaster=50",
                     "Assign StepOutFade Fader 1.1", "Assign FlashGo ExecButton2 1.2"):
            self.send("assign", seq, line)
            self.send("assign", seq, line)
            self.assertEqual((await self.event())["command"], line)
            seq += 1
        async with asyncio.timeout(2):
            while (await self.snapshot())["assignmentReceipt"] != dict(id=seq - 1, sent=True):
                pass
        self.assertTrue(self.events.empty())

    async def test_invalid_or_locked_library_action_ignored(self):
        await self.begin()
        self.send("browse", "effect", 0, 2)
        self.send("number", "effect", 0, 2, 5)
        self.send("layer", "EffectSpeed")
        self.send("arm", 1)
        self.send("number", "fixture", 0, 2, 5)
        self.send("number", "effect", 0, 2, -1)
        self.send("layer", "Delete")
        self.send("clearSelection")
        self.assertEqual((await self.event())["command"], "ClearSelection")

    def test_bonjour_has_no_credentials(self):
        info = advertisement("192.168.10.8")
        self.assertEqual(info.type, SERVICE)
        self.assertEqual(info.parsed_addresses(), ["192.168.10.8"])
        self.assertEqual(info.port, 9072)
        self.assertEqual(info.properties, {})

    async def test_simulator_moves_and_echoes_without_onpc(self):
        readings = []
        self.relay.monitor = readings.append
        console = Simulator(lambda message: None)
        self.relay.factory = lambda: console
        first = await self.begin()
        self.assertEqual(first["strips"][0]["name"], "Auto PC")
        self.send("arm", 1)
        self.send("fader", 0, 1, 0.75)
        for _ in range(4):
            next_state = await self.snapshot()
            if next_state["strips"][1]["level"] == .75:
                break
        self.assertEqual(next_state["strips"][1]["level"], .75)
        self.assertNotEqual(first["strips"][0]["level"], next_state["strips"][0]["level"])
        self.assertFalse(readings[0]["armed"])
        self.assertTrue(readings[-1]["armed"])
        self.assertEqual(readings[-1]["strips"][1]["level"], .75)
        await self.relay.stop()
        self.assertIsNone(readings[-1])
        self.assertTrue(self.events.empty())

    def test_osc_vector(self):
        self.assertEqual(frame("/wing/fader", 0, 2, 0.5),
                         bytes.fromhex("00000020 2f77696e 672f6661 64657200 2c696966 00000000 00000000 00000002 3f000000"))
