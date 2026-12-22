import ctypes
import sys
import unittest
from unittest.mock import Mock

import onpc_keys as keys


class ShortcutTests(unittest.TestCase):
    def setUp(self):
        self.desktop = Mock(spec=keys.Windows)
        self.desktop.foreground.return_value = (1, 2, 3)
        self.desktop.executable.return_value = "gma2onpc.exe"
        self.desktop.blocker.return_value = None
        self.desktop.batch.side_effect = lambda gesture: gesture
        self.desktop.send.return_value = True

    def test_only_complete_shortcuts_no_submit_or_click(self):
        assign = ((18, False), (65, False), (65, True), (18, True))
        expected = {"Store": ((83, False), (83, True)), "Esc": ((27, False), (27, True)),
                    "Label": assign * 2, "Appearance": assign * 3}
        self.assertEqual(keys.SHORTCUTS, expected)
        for action, gesture in expected.items():
            self.assertEqual(keys.dispatch(action, lambda: True, self.desktop), "sent")
            self.desktop.send.assert_called_once_with(gesture)
            self.desktop.send.reset_mock()

    def test_requires_consent_and_identical_foreground(self):
        for action in ["Assign", "Enter", "Store Cue 1", "S", "", "Click"]:
            self.assertEqual(keys.dispatch(action, lambda: True, self.desktop), "disabled")
        for consent in [Mock(return_value=False), Mock(side_effect=[True, False])]:
            self.assertEqual(keys.dispatch("Store", consent, self.desktop), "disabled")
        self.desktop.executable.return_value = "other-gma2onpc.exe"
        self.assertEqual(keys.dispatch("Store", lambda: True, self.desktop), "foreground")
        self.desktop.executable.return_value = "gma2onpc.exe"
        self.desktop.foreground.side_effect = [None, (1, 2, 3), (1, 2, 7)]
        for action in ("Esc", "Appearance"):
            self.assertEqual(keys.dispatch(action, lambda: True, self.desktop), "foreground")
        self.desktop.send.assert_not_called()

    def test_no_retry_after_block_or_error(self):
        for reason in ("pointerHeld", "modifierHeld", "shortcutHeld"):
            self.desktop.blocker.return_value = reason
            self.assertEqual(keys.dispatch("Store", lambda: True, self.desktop), reason)
        self.desktop.send.assert_not_called()
        self.desktop.blocker.return_value = None
        self.desktop.send.return_value = False
        self.assertEqual(keys.dispatch("Store", lambda: True, self.desktop), "failed")
        self.desktop.send.assert_called_once()

    def test_only_a_current_press_blocks_and_no_key_is_disclosed(self):
        desktop = keys.Windows.__new__(keys.Windows)
        desktop.ui = Mock()
        for key, reason in [(1, "pointerHeld"), (2, "pointerHeld"), (0x10, "modifierHeld"),
                            (keys.ALT, "modifierHeld"), (keys.S, "shortcutHeld"), (0, None)]:
            desktop.ui.GetAsyncKeyState.side_effect = lambda vk: -32768 if vk == key else 1
            self.assertEqual(desktop.blocker(), reason)

    @unittest.skipUnless(sys.platform == "win32", "Windows ABI")
    def test_windows_batch_layout_without_sending_input(self):
        desktop = keys.Windows()
        self.assertEqual(ctypes.sizeof(keys._Input), 40 if ctypes.sizeof(ctypes.c_void_p) == 8 else 28)
        batch = desktop.batch(keys.SHORTCUTS["Appearance"])
        self.assertEqual([(v.kind, v.payload.key.vk, v.payload.key.flags) for v in batch],
                         [(1, 18, 0), (1, 65, 0), (1, 65, 2), (1, 18, 2)] * 3)
