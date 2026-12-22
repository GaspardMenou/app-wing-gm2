"""Mac client for the opt-in Wing maintenance channel. Python 3 standard library."""
import argparse
import ipaddress
import json
from pathlib import Path
import shutil
import socket
import subprocess
import sys


def resolve(state, host=None):
    me = state["Self"]
    if state["BackendState"] != "Running" or not me["UserID"] or me.get("Tags"):
        raise ValueError("Connecter Tailscale au compte du PC.")
    peers = [p for p in state["Peer"].values() if p.get("UserID") == me["UserID"]
             and p.get("OS") == "windows" and not p.get("Tags") and p.get("Online")]
    if host:
        peers = [p for p in peers if p.get("HostName") == host]
    if len(peers) != 1:
        raise ValueError("Il faut un PC Windows en ligne sur le même compte. Si plusieurs, préciser --host NOM.")
    def address(node):
        return next(ip for ip in node["TailscaleIPs"] if ipaddress.ip_address(ip) in ipaddress.ip_network("100.64.0.0/10"))
    return address(me), address(peers[0])


def ask(local, pc, action, port=9073):
    with socket.create_connection((pc, port), timeout=12, source_address=(local, 0)) as link:
        link.sendall(("WING1 " + action + "\n").encode())
        with link.makefile("rb") as stream:
            return json.loads(stream.readline(512))


def main():
    parser = argparse.ArgumentParser(description="Wing Relay via Tailscale")
    parser.add_argument("action", choices=["status", "restart"], nargs="?", default="status")
    parser.add_argument("--host", help="Nom du PC Windows si plusieurs sont en ligne")
    args = parser.parse_args()
    cli = shutil.which("tailscale") or "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
    if not Path(cli).is_file():
        sys.exit("Ouvrir Tailscale sur le Mac et activer son outil en ligne de commande.")
    try:
        state = json.loads(subprocess.check_output([cli, "status", "--json"], timeout=8))
        local, pc = resolve(state, args.host)
        result = ask(local, pc, args.action)
        if args.action == "restart" and result.get("restart") == "ok":
            print("Relais redémarré. Code inchangé.")
            result = ask(local, pc, "status")
        if result.get("restart") == "busy":
            sys.exit("Redémarrage refusé. Un client est connecté au relais.")
        if result.get("feedback") not in ("live", "onpc", "simulation", "waiting", "unavailable"):
            sys.exit("Réponse inattendue. Vérifier la version du relais.")
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result["feedback"] in ("live", "onpc", "simulation") else 1
    except (OSError, KeyError, StopIteration, subprocess.SubprocessError, json.JSONDecodeError):
        sys.exit("PC inaccessible. Vérifier Tailscale, Wing Relay en marche et Accès Mac sur Windows.")
    except ValueError as error:
        sys.exit(str(error))


if __name__ == "__main__":
    sys.exit(main())
