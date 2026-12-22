"""Verify that xtool sees the same iPad sources and metadata as Swift Playground."""
import json
import plistlib
from pathlib import Path
import re
import sys


def check(condition, message):
    if not condition:
        raise SystemExit(message)


raw = sys.stdin.read()
check(raw, "SwiftPM n’a renvoyé aucune description du projet.")
project = json.loads(raw)
target, = project["targets"]
product, = project["products"]
root = Path("Wing.swiftpm")
manifest = (root / "Package.swift").read_text(encoding="utf-8")
sources = {p.name for p in root.glob("*.swift")} - {"Package.swift"}
check(target["path"] == str(root) and set(target["sources"]) == sources,
      "Les sources SwiftPM et Playground diffèrent.")
check(product["type"] == {"library": ["automatic"]} and product["targets"] == [target["name"]],
      "Le produit xtool doit être une bibliothèque automatique.")
config = Path("xtool.yml").read_text(encoding="utf-8").splitlines()
check("product: " + product["name"] in config, "Produit xtool incohérent.")


def field(key):
    return re.search(rf'\b{key}:\s*"([^"]+)"', manifest).group(1)


check("bundleID: " + field("bundleIdentifier") in config, "Identifiant d’application incohérent.")
plist = plistlib.loads(Path("Support/Wing-Info.plist").read_bytes())
check(plist["CFBundleVersion"] == field("bundleVersion") and
      plist["CFBundleShortVersionString"] == field("displayVersion"), "Versions divergentes.")
check(plist["NSLocalNetworkUsageDescription"] == field("purposeString") and
      json.dumps(plist["NSBonjourServices"]) in manifest, "Paramètres Bonjour divergents.")
check(plist["UIDeviceFamily"] == [2] and
      set(plist["UISupportedInterfaceOrientations~ipad"]) ==
      {"UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"},
      "Cible iPad paysage incohérente.")
print(f"Wing · {len(sources)} sources communes et métadonnées validées.")
