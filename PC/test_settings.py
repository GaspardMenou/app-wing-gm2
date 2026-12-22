import unittest
import uuid
from types import SimpleNamespace
from unittest.mock import Mock, patch

from settings import Profile, Vault, VaultUnavailable, interfaces, win32cred


class SettingsTests(unittest.TestCase):
    def setUp(self):
        self.api = Mock(CRED_TYPE_GENERIC=1, CRED_PERSIST_LOCAL_MACHINE=2)
        self.vault = Vault(self.api)
        self.profile = Profile("10.2.0.4", "127.0.0.1", "WingPad", "fictif-é〇")

    def test_round_trip(self):
        self.assertNotIn(self.profile.password, repr(self.profile))
        self.vault.save(self.profile)
        record, flags = self.api.CredWrite.call_args.args
        self.assertEqual(flags, 0)
        self.assertEqual(record["Persist"], 2)
        self.assertEqual(record["Type"], 1)
        self.assertEqual(record["UserName"], "WingPad")
        self.assertIsInstance(record["CredentialBlob"], str)
        self.api.CredRead.return_value = dict(record, CredentialBlob=record["CredentialBlob"].encode("utf-16-le"))
        self.assertEqual(self.vault.load(), self.profile)
        self.vault.forget()
        self.api.CredDelete.assert_called_once_with(record["TargetName"], 1, 0)

    @unittest.skipIf(win32cred is None, "Windows Credential Manager required")
    def test_windows_vault_round_trip(self):
        # Never read or overwrite the user's real profile.
        with patch("settings.TARGET", "WingRelay/Test/" + uuid.uuid4().hex):
            vault = Vault()
            self.assertIsNone(vault.load())
            try:
                vault.save(self.profile)
                self.assertEqual(Vault().load(), self.profile)
            finally:
                vault.forget()
            self.assertIsNone(Vault().load())

    def test_missing_and_failed_storage(self):
        missing = OSError()
        missing.winerror = 1168
        self.api.CredRead.side_effect = self.api.CredDelete.side_effect = missing
        self.assertIsNone(self.vault.load())
        self.vault.forget()
        self.api.CredWrite.side_effect = OSError(self.profile.password)
        with self.assertRaises(VaultUnavailable) as caught:
            self.vault.save(self.profile)
        self.assertNotIn(self.profile.password, str(caught.exception))
        with self.assertRaises(VaultUnavailable):
            Vault(None).save(self.profile)

    def test_malformed_data(self):
        self.api.CredRead.return_value = {"CredentialBlob": b"invalid"}
        with self.assertRaises(VaultUnavailable):
            self.vault.load()

    @patch("settings.ifaddr.get_adapters")
    def test_lan_priority(self, adapters):
        def card(name, ip):
            return SimpleNamespace(nice_name=name, ips=[SimpleNamespace(ip=ip, is_IPv4=True)])
        adapters.return_value = [card("Tailscale Tunnel", "100.70.0.1"), card("VPN", "10.8.0.1"),
                                 card("Virtual Adapter", "172.20.1.1"), card("LAN", "169.254.1.1"),
                                 card("Ethernet", "10.0.0.10"), card("Wi-Fi", "192.168.1.10")]
        self.assertEqual(interfaces(), ["10.0.0.10", "192.168.1.10", "127.0.0.1", "172.20.1.1"])
        adapters.side_effect = OSError()
        self.assertEqual(interfaces(), ["127.0.0.1"])
