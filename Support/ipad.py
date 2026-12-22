"""Choose only an unambiguous, paired, available physical iPad."""
import json
import sys


def select_device(data):
    matches = []
    for device in data["result"]["devices"]:
        hardware = device.get("hardwareProperties", {})
        connection = device.get("connectionProperties", {})
        if hardware.get("deviceType", "").lower() != "ipad":
            continue
        if connection.get("pairingState") != "paired":
            continue
        if connection.get("tunnelState") not in ("connected", "available"):
            continue
        if hardware.get("udid"):
            matches.append(hardware["udid"])
    if len(matches) != 1:
        sys.exit("Branche et déverrouille un seul iPad jumelé, ou précise son UDID après install.")
    return matches[0]


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf8") as file:
        print(select_device(json.load(file)))
