import asyncio
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import AsyncMock, patch

import mac_access
from relay import Relay
from simulator import Simulator
from wing import serve
from Support.pc import ask, resolve
from updates import VERSION
from relay import frame, receive
import socket
import threading


class AccessTests(unittest.IsolatedAsyncioTestCase):
    async def test_session_diagnostic_omits_web_remote_payload(self):
        relay = Relay("12345678", lambda: Simulator(lambda _: None), lambda _: None)
        relay.active = True
        relay.last_failure = "webremote-closed"
        relay.observe(dict(keepalives=6, strips=[{"name": "private name"}], keyText="private line"))
        status = await mac_access.diagnostics(relay)
        self.assertEqual(status["keepalives"], 6)
        self.assertEqual(status["lastFailure"], "webremote-closed")
        self.assertNotIn("private", json.dumps(status))
        relay.observe(dict(mouseReceipt=dict(id=1, result="webLine", action="private action")))
        status = await mac_access.diagnostics(relay)
        self.assertEqual(status["mouseResult"], "webLine")
        self.assertNotIn("private", json.dumps(status))
        relay.observe(dict(mouseReceipt=dict(id=2, result="private details")))
        self.assertNotIn("mouseResult", await mac_access.diagnostics(relay))
        relay.observe({})
        self.assertIsNone(relay.mouse_result)

    async def test_real_listener_restart_and_repair(self):
        local = "127.0.0.1"
        with socket.socket() as a, socket.socket() as b:
            a.bind((local, 0))
            b.bind((local, 0))
            osc, management = a.getsockname()[1], b.getsockname()[1]
        ready, stop = asyncio.Event(), threading.Event()
        with patch("wing.PORT", osc), patch("wing.AsyncZeroconf", side_effect=OSError), \
             patch("mac_access.PORT", management), patch("mac_access.authorized", return_value=True), \
             patch("mac_access.configuration", return_value=(local, local, 1, "mac")):
            task = asyncio.create_task(serve(local, "12345678", lambda: Simulator(lambda _: None),
                                            lambda _: None, stop, ready=ready.set, mac=True))
            try:
                await asyncio.wait_for(ready.wait(), 3)
                self.assertEqual(await asyncio.to_thread(ask, local, local, "restart", management), {"restart":"ok"})
                reader, writer = await asyncio.open_connection(local, osc)
                writer.write(frame("/wing/hello", "12345678") + frame("/wing/bank", 0, 0, 6))
                self.assertEqual((await asyncio.wait_for(receive(reader), 2))[0], "/wing/state")
                self.assertEqual(await asyncio.to_thread(ask, local, local, "restart", management), {"restart":"busy"})
                self.assertEqual((await asyncio.to_thread(ask, local, local, "status", management))["feedback"], "live")
                writer.close()
                await writer.wait_closed()
            finally:
                stop.set()
                await asyncio.wait_for(task, 3)

    def test_client_resolves_windows(self):
        state = dict(BackendState="Running", Self=dict(UserID=3, TailscaleIPs=["100.65.0.5"]),
                     Peer={"pc":dict(UserID=3, TailscaleIPs=["100.65.0.6"], OS="windows", Online=True)})
        self.assertEqual(resolve(state), ("100.65.0.5", "100.65.0.6"))

    def test_pin_one_mac_same_owner(self):
        state = dict(BackendState="Running", Self=dict(UserID=1, TailscaleIPs=["100.65.0.1"]),
                     Peer={"other": dict(UserID=2, OS="macOS", ID="wrong", TailscaleIPs=["100.65.0.3"])})
        with tempfile.TemporaryDirectory() as folder:
            pin = Path(folder) / "pin"
            with self.assertRaises(ValueError):
                mac_access.resolve_peer(state, pin)
            state["Peer"]["right"] = dict(UserID=1, OS="macOS", ID="right", TailscaleIPs=["100.65.0.2"])
            self.assertEqual(mac_access.resolve_peer(state, pin), ("100.65.0.1", "100.65.0.2", 1, "right"))
            state["Peer"]["right"]["ID"] = "different"
            with self.assertRaises(ValueError):
                mac_access.resolve_peer(state, pin)

    async def test_only_status_and_idle_restart(self):
        relay = Relay("12345678", lambda: Simulator(lambda _: None), lambda _: None)
        restart = AsyncMock(return_value=True)
        local = "127.0.0.1"
        with patch("mac_access.PORT", 0), patch("mac_access.configuration", return_value=(local, local, 1, "mac")), \
             patch("mac_access.authorized", return_value=True) as auth:
            async with await mac_access.listen(relay, restart) as server:
                async def ask(action):
                    r, w = await asyncio.open_connection(local, server.sockets[0].getsockname()[1])
                    w.write(b"WING1 " + action + b"\n")
                    answer = await asyncio.wait_for(r.readline(), 2)
                    w.close()
                    await w.wait_closed()
                    return json.loads(answer) if answer else None
                self.assertEqual(await ask(b"status"), dict(wing=VERSION, ipad=False, feedback="simulation", executors=6, updates=False))
                self.assertEqual(await ask(b"update v99.0.0"), {"update": "disabled"})
                self.assertIsNone(await ask(b"command"))
                relay.active = True
                self.assertEqual(await ask(b"restart"), {"restart":"busy"})
                restart.assert_not_awaited()
                relay.active = False
                auth.return_value = False
                self.assertIsNone(await ask(b"restart"))
                restart.assert_not_awaited()
                auth.return_value = True
                self.assertEqual(await ask(b"restart"), {"restart":"ok"})
                restart.assert_awaited_once()

    async def test_only_published_version_syntax_when_idle_and_paired(self):
        local = "127.0.0.1"
        relay = Relay("12345678", lambda: Simulator(lambda _: None), lambda _: None)
        update = AsyncMock(return_value="starting")
        with patch("mac_access.PORT", 0), patch("mac_access.authorized", return_value=True) as auth, \
                patch("mac_access.configuration", return_value=(local, local, 1, "mac")):
            async with await mac_access.listen(relay, AsyncMock(), update) as server:
                port = server.sockets[0].getsockname()[1]

                async def request(text):
                    return await asyncio.to_thread(ask, local, local, text, port)

                self.assertTrue((await request("status"))["updates"])
                for bad in ["update", "update https://example.org", "update v99.0.0 extra", "update ../WingRelay.exe"]:
                    with self.assertRaises(json.JSONDecodeError):
                        await request(bad)
                self.assertEqual(await request("update v" + VERSION), {"update": "current"})
                auth.return_value = False
                with self.assertRaises(json.JSONDecodeError):
                    await request("update v99.0.0")
                auth.return_value = True
                relay.clients.add(1)
                self.assertEqual(await request("update v99.0.0"), {"update": "busy"})
                relay.clients.clear()
                update.assert_not_awaited()
                self.assertEqual(await request("update v99.0.0"), {"update": "starting"})
                update.assert_awaited_once_with("v99.0.0")

    def test_peer_identity(self):
        with patch("mac_access.tailscale", return_value={"Node":{"User":1,"StableID":"mac"}}):
            self.assertTrue(mac_access.authorized("100.65.0.2", 1, "mac"))
            self.assertFalse(mac_access.authorized("100.65.0.2", 1, "other"))
            self.assertFalse(mac_access.authorized("100.65.0.2", 2, "mac"))
