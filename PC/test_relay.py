import asyncio
import json
import unittest

from websockets.asyncio.server import serve

from console import Bank, Console
from relay import Relay, frame, receive


def playback(start, count, value=35):
    blocks = [dict(fader=dict(min=0, max=100, v=value), button1=dict(t="Flash", s=True))
              for _ in range(count)]
    section = dict(iExec=start, tt=dict(t="Éclairage"), executorBlocks=blocks, isRun=True)
    return dict(responseType="playbacks", itemGroups=[dict(itemsType=2, items=[[section]])])


class RelayTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.events = asyncio.Queue()
        self.value = 35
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
            if not kind:
                await ws.send('{"session":123,"forceLogin":true}')
            elif kind == "login":
                assert '"requestType":"login"' in message and data["session"] == 123
                await ws.send('{"responseType":"login","result":true}')
            elif kind == "playbacks":
                await ws.send(json.dumps(playback(data["startIndex"][0], data["itemsCount"][0], self.value)))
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

    async def event(self):
        return await asyncio.wait_for(self.events.get(), 1)

    async def test_real_tcp_feedback_and_controls(self):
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
        self.send("command", "Delete Show")
        self.send("command", "Fixture 1 At 30")
        self.assertEqual((await self.event())["command"], "Fixture 1 At 30")
        self.send("key", 0, 1, 0, 1)
        self.assertTrue((await self.event())["pressed"])
        self.writer.close()
        self.assertTrue((await self.event())["released"])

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

    def test_out_of_bank(self):
        with self.assertRaises(ValueError):
            Bank(0, 15, 15).decode(playback(0, 6))

    def test_osc_vector(self):
        self.assertEqual(frame("/wing/fader", 0, 2, 0.5),
                         bytes.fromhex("00000020 2f77696e 672f6661 64657200 2c696966 00000000 00000000 00000002 3f000000"))
