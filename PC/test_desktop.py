import os
import socket
import sys
import time
import unittest
from unittest.mock import patch

if sys.platform != "win32":
    os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

from PySide6.QtWidgets import QApplication
from relay import frame
from wing import Wing


class Desktop(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QApplication.instance() or QApplication([])

    def setUp(self):
        self.window = Wing(smoke=True)

    def wait(self, condition):
        until = time.monotonic() + 5
        while not condition():
            self.assertLess(time.monotonic(), until)
            self.app.processEvents()
            time.sleep(.01)

    def tearDown(self):
        self.window.close()
        self.wait(lambda: not self.window.busy)
        self.window.deleteLater()

    def test_validation(self):
        self.assertFalse(self.window.mouse_enabled.is_set())
        self.assertFalse(self.window.mouse.isEnabled())
        self.window.check.click()
        self.assertIn("mot de passe", self.window.note.text())
        self.window.test_mode.click()
        self.assertTrue(self.window.mouse.isHidden())
        self.window.bind.setCurrentText("0.0.0.0")
        self.window.run.click()
        self.assertFalse(self.window.busy)
        self.assertIn("IPv4", self.window.note.text())

    def test_shortcut_consent_only_during_local_windows_session(self):
        window = self.window
        with patch("wing.sys.platform", "win32"):
            window.local_onpc = False
            window.listening("12345678")
            self.assertFalse(window.mouse.isEnabled())
            window.local_onpc = True
            window.listening("12345678")
            window.mouse.click()
            self.assertTrue(window.mouse_enabled.is_set())
            window.idle()
            self.assertFalse(window.mouse_enabled.is_set())
            self.assertFalse(window.mouse.isEnabled())

    def test_demo_pair_disconnect_stop(self):
        window = self.window
        with socket.socket() as temp:
            temp.bind(("127.0.0.1", 0))
            port = temp.getsockname()[1]
        with patch("wing.PORT", port), patch("wing.AsyncZeroconf", side_effect=OSError):
            window.test_mode.click()
            window.bind.setCurrentText("127.0.0.1")
            window.run.click()
            self.wait(lambda: window.code.text().replace(" ", "").isdigit())
            self.assertIn("indisponible", window.note.text())
            with socket.create_connection(("127.0.0.1", port), timeout=3) as client:
                client.sendall(frame("/wing/hello", window.code.text().replace(" ", ""))
                               + frame("/wing/bank", 0, 0, 15) + frame("/wing/group", "Position"))
                self.wait(lambda: bool(window.bank.state))
                self.assertEqual(window.bank.state["count"], 15)
                self.assertIn("Pan", window.wheels.text())
                self.assertIn("Lecture seule", window.device.text())
                self.assertFalse(window.show_mode.isEnabled())
                client.sendall(frame("/wing/arm", 1) + frame("/wing/fader", 0, 2, .5))
                self.wait(lambda: window.bank.state["strips"][2]["level"] == .5)
                self.wait(lambda: "Fader 3" in window.feedback.text())
                self.assertEqual(window.feedback.text().count("50%"), 2)
                self.assertIn("actives", window.device.text())
                window.grab()
            self.wait(lambda: not window.bank.state)
            self.assertTrue(window.feedback.isHidden())
            window.run.click()
            self.wait(lambda: not window.busy)
            self.assertTrue(window.show_mode.isEnabled())
            self.assertEqual(window.code.text(), "---- ----")
