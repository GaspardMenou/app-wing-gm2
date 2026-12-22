"""Opt-in maintenance of the running Wing listener, restricted to one Tailscale peer."""
import asyncio
import ipaddress
import json
import os
from pathlib import Path
import subprocess

from console import Bank
from updates import TAG, VERSION, version

PORT = 9073
TAILNET = ipaddress.ip_network("100.64.0.0/10")


def tailscale(*args):
    exe = Path(os.environ["ProgramFiles"]) / "Tailscale" / "tailscale.exe"
    return json.loads(subprocess.check_output([str(exe), *args], timeout=4,
                      stderr=subprocess.DEVNULL, creationflags=subprocess.CREATE_NO_WINDOW))


def ipv4(node):
    return next(ip for ip in node["TailscaleIPs"] if ipaddress.ip_address(ip) in TAILNET)


def resolve_peer(state, pin):
    me = state["Self"]
    owner = me["UserID"]
    if state["BackendState"] != "Running" or not owner or me.get("Tags"):
        raise ValueError("Tailscale indisponible")
    peers = [p for p in state["Peer"].values() if p.get("UserID") == owner
             and p.get("OS") == "macOS" and not p.get("Tags") and p.get("ID")]
    if pin.exists():
        saved = pin.read_text(encoding="utf8").strip()
        peers = [p for p in peers if p["ID"] == saved]
    if len(peers) != 1:
        raise ValueError("Mac non identifié")
    peer = peers[0]
    bind, source = ipv4(me), ipv4(peer)
    if not pin.exists():
        pin.parent.mkdir(exist_ok=True, parents=True)
        with pin.open("x", encoding="utf8") as file:
            file.write(peer["ID"])
    return bind, source, owner, peer["ID"]


def configuration():
    return resolve_peer(tailscale("status", "--json"),
                        Path(os.environ["LOCALAPPDATA"]) / "WingRelay" / "mac-node.txt")


def authorized(source, owner, node_id):
    node = tailscale("whois", "--json", source)["Node"]
    return node.get("User") == owner and node.get("StableID") == node_id and not node.get("Tags")


async def diagnostics(relay):
    result = dict(wing=VERSION, ipad=relay.active)
    if relay.active:
        result["feedback"] = "live" if relay.last_feedback > asyncio.get_running_loop().time() - .8 else "waiting"
        if result["feedback"] == "live" and hasattr(relay, "current_type"):
            result.update(presetSync=relay.current_type is not None, presetChanges=relay.changes)
        if hasattr(relay, "sessions"):
            result.update(sessions=relay.sessions, delays=relay.gaps, keepalives=relay.keepalives,
                          lastFailure=relay.last_failure)
        # Only a fixed result code, no command, input, window title or show data.
        outcome = getattr(relay, "mouse_result", None)
        if outcome in ("sent", "foreground", "failed", "disabled", "stale", "executorHeld",
                       "webLine", "cooldown", "pointerHeld", "modifierHeld", "shortcutHeld"):
            result["mouseResult"] = outcome
        return result
    try:
        async with asyncio.timeout(5):
            async with relay.factory() as console:
                strips = await console.read(Bank(0, 0, 6))
                result["feedback"] = "simulation" if getattr(console, "simulated", False) else "onpc"
                result["executors"] = len(strips)
    except Exception:
        result["feedback"] = "unavailable"
    return result


async def listen(relay, restart, update=None):
    bind, source, owner, node_id = await asyncio.to_thread(configuration)
    lock = asyncio.Lock()

    async def client(reader, writer):
        try:
            if writer.get_extra_info("peername")[0] != source or lock.locked():
                return
            async with lock:
                request = await asyncio.wait_for(reader.readline(), 2)
                tag = None
                if request.startswith(b"WING1 update ") and request.endswith(b"\n"):
                    tag = request[len(b"WING1 update "):-1].decode("ascii")
                    if not TAG.fullmatch(tag):
                        return
                elif request not in (b"WING1 status\n", b"WING1 restart\n"):
                    return
                if not await asyncio.to_thread(authorized, source, owner, node_id):
                    return
                if request == b"WING1 status\n":
                    result = await diagnostics(relay)
                    result["updates"] = update is not None
                elif tag:
                    if not update:
                        result = {"update": "disabled"}
                    elif version(tag) <= version("v" + VERSION):
                        result = {"update": "current"}
                    elif relay.active or relay.clients:
                        result = {"update": "busy"}
                    else:
                        result = {"update": await update(tag)}
                elif relay.active or relay.clients:
                    result = {"restart": "busy"}
                else:
                    result = {"restart": "ok" if await restart() else "unavailable"}
                writer.write(json.dumps(result).encode() + b"\n")
                await writer.drain()
        except (OSError, ValueError, TimeoutError, KeyError, subprocess.SubprocessError):
            pass
        finally:
            writer.close()

    return await asyncio.start_server(client, bind, PORT, limit=64)
