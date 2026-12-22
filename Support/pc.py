"""Mac client for the opt-in Wing maintenance channel. Python 3 standard library."""
import argparse
import ipaddress
import json
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import time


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
        if action.startswith("update "):
            link.settimeout(260)
        link.sendall(("WING1 " + action + "\n").encode())
        with link.makefile("rb") as stream:
            return json.loads(stream.readline(512))


def upgrade(local, pc, tag):
    if not tag or not re.fullmatch(r"v[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}(?:-alpha\.[1-9][0-9]{0,3})?", tag):
        raise ValueError("Préciser --tag avec la version GitHub à installer.")
    before = ask(local, pc, "status")
    if before.get("ipad"):
        raise ValueError("Déconnecte l’iPad avant la mise à jour.")
    if "updates" not in before:
        raise ValueError("Installe une première fois Wing Relay 0.5.1 ou plus récent sur le PC.")
    if not before["updates"]:
        raise ValueError("Active les mises à jour depuis le Mac dans Wing Relay sur le PC.")
    result = ask(local, pc, "update " + tag).get("update")
    if result != "starting":
        raise ValueError({
            "busy": "Relais occupé. Déconnecte l’iPad et réessaie.",
            "current": "Version déjà installée ou antérieure.",
            "disabled": "Mises à jour désactivées sur ce PC.",
        }.get(result, "Mise à jour refusée ou échec de vérification sur Windows."))
    # Never replay an update request, even after losing its acknowledgement.
    for _ in range(45):
        time.sleep(2)
        try:
            status = ask(local, pc, "status")
        except (OSError, json.JSONDecodeError):
            continue
        if status.get("wing") == tag[1:] and status.get("updates"):
            print("Nouvelle version en écoute. Utilise le nouveau code affiché sur le PC.")
            return status
        if status.get("wing") == before.get("wing"):
            raise ValueError("Version précédente toujours active. Vérifie le relais sur Windows.")
    raise ValueError("Relance non confirmée. Vérifie Wing Relay sur Windows avant de réessayer.")


def main():
    parser = argparse.ArgumentParser(description="Wing Relay via Tailscale")
    parser.add_argument("action", choices=["status", "restart", "update"], nargs="?", default="status")
    parser.add_argument("--tag", help="Version publiée de Wing Relay, préversions incluses")
    parser.add_argument("--host", help="Nom du PC Windows si plusieurs sont en ligne")
    args = parser.parse_args()
    cli = shutil.which("tailscale") or "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
    if not Path(cli).is_file():
        sys.exit("Ouvrir Tailscale sur le Mac et activer son outil en ligne de commande.")
    try:
        state = json.loads(subprocess.check_output([cli, "status", "--json"], timeout=8))
        local, pc = resolve(state, args.host)
        result = upgrade(local, pc, args.tag) if args.action == "update" else ask(local, pc, args.action)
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
