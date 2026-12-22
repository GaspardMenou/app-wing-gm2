"""Local settings for WingRelay. No file or environment fallback for secrets."""
import ipaddress
import json
from dataclasses import dataclass, field

import ifaddr

try:
    import win32cred
    import win32timezone  # CredRead loads it dynamically for LastWritten in a frozen app.
except ImportError:
    win32cred = None


TARGET = "WingRelay/grandMA2/onPC"
NOT_FOUND = 1168  # ERROR_NOT_FOUND
LAN = tuple(map(ipaddress.ip_network, ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")))


def interfaces():
    """Prefer physical LANs. Keep virtual LANs selectable, never auto-bind a VPN."""
    physical, virtual = [], []
    try:
        adapters = ifaddr.get_adapters()
    except OSError:
        adapters = []
    for adapter in adapters:
        name = adapter.nice_name.casefold()
        vpn = any(word in name for word in ("tailscale", "wireguard", "tunnel", "vpn", "zerotier"))
        if vpn:
            continue
        group = virtual if any(w in name for w in ("virtual", "hyper-v", "docker", "vmware")) else physical
        for address in adapter.ips:
            if address.is_IPv4 and any(ipaddress.IPv4Address(address.ip) in subnet for subnet in LAN):
                group.append(address.ip)
    return list(dict.fromkeys([*physical, "127.0.0.1", *virtual]))


@dataclass(frozen=True)
class Profile:
    host: str
    target: str
    user: str
    password: str = field(repr=False)


class VaultUnavailable(Exception):
    pass


class Vault:
    def __init__(self, backend=win32cred):
        self.backend = backend

    def _call(self, operation, *args):
        try:
            return getattr(self.backend, operation)(*args)
        except Exception as error:
            if operation in ("CredRead", "CredDelete") and getattr(error, "winerror", None) == NOT_FOUND:
                return None
            raise VaultUnavailable() from None

    def load(self):
        if self.backend is None:
            raise VaultUnavailable()
        record = self._call("CredRead", TARGET, self.backend.CRED_TYPE_GENERIC, 0)
        if record is None:
            return None
        try:
            host, target, password = json.loads(record["CredentialBlob"].decode("utf-16-le"))
            user = record["UserName"]
            if not all(isinstance(value, str) for value in (host, target, user, password)):
                raise ValueError()
            return Profile(str(ipaddress.IPv4Address(host)), str(ipaddress.IPv4Address(target)), user, password)
        except (ValueError, KeyError, TypeError, AttributeError):
            raise VaultUnavailable() from None

    def save(self, profile):
        if self.backend is None:
            raise VaultUnavailable()
        # pywin32 CredWrite takes a Unicode string. CredRead returns UTF-16LE bytes.
        payload = json.dumps([profile.host, profile.target, profile.password])
        self._call("CredWrite", {
            "TargetName": TARGET, "Type": self.backend.CRED_TYPE_GENERIC,
            "Persist": self.backend.CRED_PERSIST_LOCAL_MACHINE,
            "UserName": profile.user, "CredentialBlob": payload
        }, 0)

    def forget(self):
        if self.backend is None:
            raise VaultUnavailable()
        self._call("CredDelete", TARGET, self.backend.CRED_TYPE_GENERIC, 0)
