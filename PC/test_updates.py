import asyncio
import hashlib
import io
import json
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import Mock, patch

import updates
from relay import frame, receive
from Support.pc import ask, upgrade
from wing import serve
from simulator import Simulator


TAG = "v99.0.0-alpha.2"
DATA = b"simulated release"
SHA = hashlib.sha256(DATA).hexdigest()


class Updates(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.current = Path(temp.name) / updates.EXE
        self.current.write_bytes(b"old")
        self.url = f"https://github.com/{updates.REPO}/releases/download/{TAG}/WingRelay.exe"
        self.asset = dict(name=updates.EXE, state="uploaded", browser_download_url=self.url,
                          size=len(DATA), digest="sha256:" + SHA)
        self.release = dict(tag_name=TAG, published_at="2026-01-01", draft=False, assets=[self.asset])

    def fetch(self, url):
        if url == self.url:
            return io.BytesIO(DATA)
        self.assertEqual(url, f"https://api.github.com/repos/{updates.REPO}/releases/tags/{TAG}")
        return io.BytesIO(json.dumps(self.release).encode())

    def stage(self):
        with patch("updates.fetch", self.fetch), patch("updates.launch") as launch:
            launch.return_value.wait.return_value = 0
            folder, digest = updates.prepare(TAG, self.current)
            launch.assert_called_once_with(folder / "new.exe", "--smoke-test", "--expect-version", TAG)
            self.assertEqual(digest, SHA)
            self.assertEqual(self.current.read_bytes(), b"old")
            return folder / updates.EXE

    def test_strictly_newer_release(self):
        versions = ["v1.0.1-alpha.1", "v1.0.1-alpha.10", "v1.0.1", "v1.0.2-alpha.1", "v10.0.0"]
        self.assertEqual(sorted(reversed(versions), key=updates.version), versions)
        with patch("updates.fetch") as fetch:
            for tag in ["v0.0.0", "v" + updates.VERSION, "latest", "v12.0.0/other", "v12.0.0\n"]:
                with self.assertRaises(ValueError):
                    updates.download(tag, self.current)
            fetch.assert_not_called()

    def test_reject_invalid_release_before_execution(self):
        with patch("updates.fetch", self.fetch), patch("updates.launch") as launch:
            for target, override in [(self.release, dict(tag_name="v1.0.0")), (self.release, dict(draft=True)),
                                     (self.asset, dict(browser_download_url="https://example.org/WingRelay.exe")),
                                     (self.asset, dict(digest=None)), (self.asset, dict(digest="sha256:" + "0"*64)),
                                     (self.asset, dict(size=1)), (self.asset, dict(size=len(DATA)+1))]:
                with patch.dict(target, override), self.assertRaises(ValueError):
                    updates.prepare(TAG, self.current)
            launch.assert_not_called()
            self.assertEqual(list(self.current.parent.iterdir()), [self.current])

    def test_failed_smoke_test_keeps_current(self):
        with patch("updates.fetch", self.fetch), patch("updates.launch") as launch:
            launch.return_value.wait.return_value = 2
            with self.assertRaises(ValueError):
                updates.prepare(TAG, self.current)
            self.assertEqual(self.current.read_bytes(), b"old")

    def test_verified_swap(self):
        helper = self.stage()
        def start(exe, *args, receipt):
            self.assertEqual(exe.read_bytes(), DATA)
            self.assertEqual(args, ("--mac", "--updates", "--simulate", "127.0.0.1"))
            receipt.touch()
            return Mock(poll=lambda: None)

        with patch("updates.launch", start):
            result = updates.apply(helper, SHA, ["--mac", "--updates", "--simulate", "127.0.0.1"])
            self.assertEqual(result, 0)
            self.assertTrue((helper.parent / "accepted").is_file())
            self.assertEqual(self.current.read_bytes(), DATA)

    def test_modified_stage_and_failed_start_restore_previous(self):
        for changed in [True, False]:
            helper = self.stage()
            if changed:
                (helper.parent / "new.exe").write_bytes(b"changed")
            with patch("updates.launch") as launch:
                launch.return_value.poll.return_value = 1
                self.assertEqual(updates.apply(helper, SHA, ["--onpc"]), 1)
                self.assertEqual(launch.call_count, 1 if changed else 2)
                launch.assert_called_with(self.current, "--onpc", "--rollback")
                self.assertEqual(self.current.read_bytes(), b"old")

    @patch("Support.pc.time.sleep")
    @patch("Support.pc.ask")
    def test_mac_checks_running_version_and_never_replays(self, request, sleep):
        old = dict(wing=updates.VERSION, ipad=False, updates=True)
        for state in [dict(wing="0.5"), dict(old, ipad=True), dict(old, updates=False)]:
            request.return_value = state
            with self.assertRaises(ValueError):
                upgrade("local", "pc", TAG)
        self.assertEqual(request.call_count, 3)
        new = dict(old, wing=TAG[1:])
        request.side_effect = [old, {"update": "starting"}, OSError(), new]
        self.assertEqual(upgrade("local", "pc", TAG), new)
        self.assertEqual([x.args[2] for x in request.call_args_list].count("update " + TAG), 1)
        request.side_effect = [old, {"update": "starting"}, old]
        with self.assertRaisesRegex(ValueError, "précédente"):
            upgrade("local", "pc", TAG)


class Handoff(unittest.IsolatedAsyncioTestCase):
    async def test_ipad_connects_while_downloading(self):
        local = "127.0.0.1"
        import socket
        with socket.socket() as a, socket.socket() as b:
            a.bind((local, 0))
            b.bind((local, 0))
            osc, management = a.getsockname()[1], b.getsockname()[1]
        ready, stop = asyncio.Event(), threading.Event()
        loop = asyncio.get_running_loop()
        downloading, resume = asyncio.Event(), threading.Event()
        with tempfile.TemporaryDirectory() as tmp:
            def stage(*args):
                loop.call_soon_threadsafe(downloading.set)
                resume.wait(5)
                folder = Path(tmp) / "update"
                folder.mkdir()
                return folder, SHA

            with patch("wing.PORT", osc), patch("wing.AsyncZeroconf", side_effect=OSError), \
                    patch("mac_access.PORT", management), patch("mac_access.authorized", return_value=True), \
                    patch("mac_access.configuration", return_value=(local, local, 1, "mac")), \
                    patch("updates.prepare", stage), patch("updates.launch") as launch:
                task = asyncio.create_task(serve(local, "12345678", lambda: Simulator(lambda _: None),
                                                lambda _: None, stop, ready=ready.set, mac=True,
                                                update_args=["--mac", "--updates", "--simulate", local]))
                try:
                    await asyncio.wait_for(ready.wait(), 3)
                    request = asyncio.create_task(asyncio.to_thread(ask, local, local, "update " + TAG, management))
                    await asyncio.wait_for(downloading.wait(), 3)
                    reader, writer = await asyncio.open_connection(local, osc)
                    writer.write(frame("/wing/hello", "12345678") + frame("/wing/bank", 0, 0, 6))
                    self.assertEqual((await asyncio.wait_for(receive(reader), 2))[0], "/wing/state")
                    resume.set()
                    self.assertEqual(await request, {"update": "busy"})
                    launch.assert_not_called()
                    self.assertFalse(stop.is_set())
                    writer.close()
                    await writer.wait_closed()
                    for _ in range(20):
                        await asyncio.sleep(.05)
                        if not (await asyncio.to_thread(ask, local, local, "status", management))["ipad"]:
                            break
                    result = await asyncio.to_thread(ask, local, local, "update " + TAG, management)
                    self.assertEqual(result, {"update": "starting"})
                    self.assertTrue(await asyncio.wait_for(task, 3))
                    launch.assert_called_once_with(Path(tmp) / "update" / updates.EXE, "--apply-update",
                                                   SHA, "--mac", "--updates", "--simulate", local)
                finally:
                    resume.set()
                    stop.set()
                    await asyncio.wait_for(task, 3)
