"""Run the actual Swift networking code against the Python simulator on loopback only."""
import asyncio
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "PC"))
from relay import Relay
from simulator import Simulator


async def main():
    source = "\n".join((ROOT / path).read_text(encoding="utf-8") for path in
                       ("Wing.swiftpm/Link.swift", "Wing.swiftpm/Playback.swift", "Tests/Reconnect.swift"))
    relay = Relay("12345678", lambda: Simulator(lambda _: None), lambda _: None)
    async with await asyncio.start_server(relay.client, "127.0.0.1", 0) as server:
        port = server.sockets[0].getsockname()[1]
        process = await asyncio.create_subprocess_exec(
            "xcrun", "swift", "-module-cache-path", str(ROOT / ".build/ModuleCache"),
            "-D", "LOOPBACK", "-", str(port), stdin=asyncio.subprocess.PIPE)
        try:
            await asyncio.wait_for(process.communicate(source.encode()), 120)
            return process.returncode
        finally:
            if process.returncode is None:
                process.kill()
                await process.wait()
            await relay.stop()


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
