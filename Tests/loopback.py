"""Run the actual Swift networking code against the Python simulator on loopback only."""
import asyncio
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "PC"))
from relay import Relay
from simulator import Simulator


class ExternalChanges(Simulator):
    def __init__(self):
        super().__init__(lambda _: None)
        self.visited = []
        self.commands = []

    def pool(self, kind, page, category):
        if kind == "preset" and category in (2, 4, 5, 6) and category not in self.visited:
            self.visited.append(category)
            self.group = {2: "Color", 4: "Beam", 5: "Focus"}.get(category, "Focus")
        return super().pool(kind, page, category)

    async def send(self, **fields):
        self.commands.append(fields.get("command"))
        await super().send(**fields)


async def main():
    source = "\n".join((ROOT / path).read_text(encoding="utf-8") for path in
                       ("Wing.swiftpm/Link.swift", "Wing.swiftpm/Playback.swift", "Tests/Reconnect.swift"))
    console = ExternalChanges()
    relay = Relay("12345678", lambda: console, lambda _: None)
    async with await asyncio.start_server(relay.client, "127.0.0.1", 0) as server:
        port = server.sockets[0].getsockname()[1]
        process = await asyncio.create_subprocess_exec(
            "xcrun", "swift", "-module-cache-path", str(ROOT / ".build/ModuleCache"),
            "-D", "LOOPBACK", "-", str(port), stdin=asyncio.subprocess.PIPE)
        try:
            await asyncio.wait_for(process.communicate(source.encode()), 120)
            if process.returncode == 0:
                assert console.visited == [2, 4, 5, 6]
                assert [c for c in console.commands if c.startswith("PT ")] == ["PT 1"]
                assert "SpecialMaster 2.1 At 45" in console.commands
                assert "Assign Off ExecButton3 1.2" in console.commands
            return process.returncode
        finally:
            if process.returncode is None:
                process.kill()
                await process.wait()
            await relay.stop()


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
