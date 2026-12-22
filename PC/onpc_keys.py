"""Optional local shortcuts. No text, Enter, target selection or focus changes."""
import ctypes as ct
from ctypes import wintypes as wt
import ntpath
import sys


ALT, A, S, ESC = 0x12, 0x41, 0x53, 0x1B
# Each pair is a virtual key and its release flag. Assign cycles to Label
# and Appearance. The four gestures are the entire public vocabulary.
ASSIGN = ((ALT, False), (A, False), (A, True), (ALT, True))
SHORTCUTS = {
    "Store": ((S, False), (S, True)),
    "Label": ASSIGN * 2,
    "Appearance": ASSIGN * 3,
    "Esc": ((ESC, False), (ESC, True)),
}


class _Keyboard(ct.Structure):
    _fields_ = [("vk", wt.WORD), ("scan", wt.WORD), ("flags", wt.DWORD),
                ("time", wt.DWORD), ("extra", ct.c_size_t)]


class _Payload(ct.Union):
    # INPUT also accommodates MOUSEINPUT, which determines the ABI size.
    _fields_ = [("key", _Keyboard), ("padding", ct.c_byte * (32 if ct.sizeof(ct.c_void_p) == 8 else 24))]


class _Input(ct.Structure):
    _fields_ = [("kind", wt.DWORD), ("payload", _Payload)]


class _Focus(ct.Structure):
    _fields_ = [("size", wt.DWORD), ("flags", wt.DWORD),
                ("active", wt.HWND), ("focus", wt.HWND), ("capture", wt.HWND),
                ("menu", wt.HWND), ("move", wt.HWND), ("caret", wt.HWND), ("rect", wt.RECT)]


class Windows:
    def __init__(self):
        self.ui = ct.WinDLL("user32")
        self.kernel = ct.WinDLL("kernel32")
        self.ui.GetForegroundWindow.restype = wt.HWND
        self.ui.GetWindowThreadProcessId.argtypes = [wt.HWND, ct.POINTER(wt.DWORD)]
        self.ui.GetGUIThreadInfo.argtypes = [wt.DWORD, ct.POINTER(_Focus)]
        self.ui.GetClassNameW.argtypes = [wt.HWND, wt.LPWSTR, ct.c_int]
        self.ui.GetAsyncKeyState.restype = ct.c_short
        self.ui.SendInput.argtypes = [wt.UINT, ct.POINTER(_Input), ct.c_int]
        self.kernel.OpenProcess.restype = wt.HANDLE
        self.kernel.QueryFullProcessImageNameW.argtypes = [
            wt.HANDLE, wt.DWORD, wt.LPWSTR, ct.POINTER(wt.DWORD)]
        self.kernel.CloseHandle.argtypes = [wt.HANDLE]

    def foreground(self):
        window = self.ui.GetForegroundWindow()
        pid = wt.DWORD()
        thread = self.ui.GetWindowThreadProcessId(window, ct.byref(pid)) if window else 0
        focus = _Focus(ct.sizeof(_Focus))
        if (not thread or not self.ui.GetGUIThreadInfo(thread, ct.byref(focus))
                or focus.active != window or not focus.focus or focus.menu or focus.move
                or focus.capture or focus.caret):
            return None
        for handle in (window, focus.focus):
            name = ct.create_unicode_buffer(256)
            if (not self.ui.GetClassNameW(handle, name, len(name))
                    or name.value.lower().startswith(("#32770", "edit", "richedit", "combobox"))):
                return None
        owner = wt.DWORD()
        self.ui.GetWindowThreadProcessId(focus.focus, ct.byref(owner))
        return (window, pid.value, focus.focus) if owner.value == pid.value else None

    def executable(self, pid):
        handle = self.kernel.OpenProcess(0x1000, False, pid)  # QUERY_LIMITED_INFORMATION
        if not handle:
            return ""
        try:
            path = ct.create_unicode_buffer(32768)
            length = wt.DWORD(len(path))
            if self.kernel.QueryFullProcessImageNameW(handle, 0, path, ct.byref(length)):
                return ntpath.basename(path.value).lower()
            return ""
        finally:
            self.kernel.CloseHandle(handle)

    def blocker(self):
        # Report only the group of conflicting inputs, never the physical key.
        for reason, keys in (("pointerHeld", (1, 2, 4)),
                             ("modifierHeld", (0x10, 0x11, ALT, 0x5B, 0x5C)),
                             ("shortcutHeld", (A, S, ESC))):
            if any(self.ui.GetAsyncKeyState(key) & 0x8000 for key in keys):
                return reason
        return None

    def batch(self, gesture):
        inputs = (_Input * len(gesture))()
        for event, (vk, release) in zip(inputs, gesture):
            event.kind = 1  # INPUT_KEYBOARD
            event.payload.key = _Keyboard(vk, self.ui.MapVirtualKeyW(vk, 0), 2 if release else 0)
        return inputs

    def send(self, inputs):
        return self.ui.SendInput(len(inputs), inputs, ct.sizeof(_Input)) == len(inputs)


def dispatch(action, enabled, desktop):
    if action not in SHORTCUTS or not enabled():
        return "disabled"
    target = desktop.foreground()
    if not target or desktop.executable(target[1]) != "gma2onpc.exe":
        return "foreground"
    batch = desktop.batch(SHORTCUTS[action])
    if blocker := desktop.blocker():
        return blocker
    # No delayed taps or retries. Recheck user consent and focus immediately
    # before the one indivisible batch of down/up events.
    if not enabled():
        return "disabled"
    if target != desktop.foreground():
        return "foreground"
    return "sent" if desktop.send(batch) else "failed"


def shortcut(action, enabled):
    if sys.platform != "win32" or not enabled():
        return "disabled"
    try:
        return dispatch(action, enabled, Windows())
    except (OSError, AttributeError, ct.ArgumentError):
        return "failed"
