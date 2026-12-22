"""Passive Qt display. The show can only be controlled from an armed tablet."""
from PySide6.QtCore import QRectF, Qt
from PySide6.QtGui import QColor, QFont, QIcon, QPainter, QPixmap
from PySide6.QtWidgets import QWidget

GOLD = "#ffbc61"
MINT = "#57dfbf"
TEXT = "#eef1f6"
GRAY = "#9caabd"


def logo():
    pix = QPixmap(128, 128)
    pix.fill(Qt.transparent)
    p = QPainter(pix)
    p.setRenderHint(QPainter.Antialiasing)
    p.setPen(Qt.NoPen)
    p.setBrush(QColor(GOLD))
    p.drawRoundedRect(QRectF(0, 0, 128, 128), 28, 28)
    p.setBrush(QColor("#16191f"))
    for x, y in ((32, 52), (64, 86), (96, 38)):
        p.drawRoundedRect(QRectF(x-4, 24, 8, 80), 4, 4)
        p.drawRoundedRect(QRectF(x-12, y-7, 24, 14), 4, 4)
    p.end()
    return QIcon(pix)


class MeterBank(QWidget):
    def __init__(self):
        super().__init__()
        self.state = {}
        self.setMinimumSize(420, 160)
        self.setAccessibleName("Niveaux des exécuteurs")

    def display(self, state):
        self.state = state or {}
        self.update()

    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        data = self.state
        count, start = data.get("count", 6), data.get("first", 0)
        strips = {s["id"]: s for s in data.get("strips", [])}
        pitch = self.width() / count
        h = self.height()
        wide = pitch >= 68

        def box(x, y, w, height, radius, color):
            p.setPen(Qt.NoPen)
            p.setBrush(QColor(color))
            p.drawRoundedRect(QRectF(x, y, w, height), radius, radius)

        def label(y, text, size, color, bold=False):
            font = QFont("Segoe UI")
            font.setPixelSize(size)
            font.setWeight(QFont.DemiBold if bold else QFont.Normal)
            p.setFont(font)
            p.setPen(QColor(color))
            clipped = p.fontMetrics().elidedText(text, Qt.ElideRight, int(pitch-4))
            p.drawText(QRectF(x-pitch/2, y, pitch, 22), Qt.AlignCenter, clipped)

        for i in range(count):
            x = pitch * (i + .5)
            strip = strips.get(start+i, {})
            value = strip.get("level")
            color = MINT if strip.get("running") else GOLD
            box(i*pitch+2, 0, pitch-4, h, 7, "#141820")
            label(6, f"{start+i+1:02d}", 12, color if strip.get("running") else GRAY, True)
            if wide:
                label(26, strip.get("name") or "—", 12, TEXT)
            top, bottom = (61 if wide else 42), h-47
            track = bottom-top
            box(x-3, top-3, 6, track+6, 3, "#303948")
            if wide:
                for tick in range(11):
                    width = 8 if tick % 5 == 0 else 4
                    for sign in (-1, 1):
                        box(x+sign*17-width/2, top+track*tick/10, width, 1, 0, "#475164")
            if value is not None:
                y = bottom-track*value
                box(x-2, y, 4, bottom-y+2, 2, color)
                width = min(pitch-10, 34)
                box(x-width/2, y-8, width, 16, 3, "#dce3eb")
                box(x-width/2, y-1, width, 2, 0, "#323c49")
            level = "—" if value is None else f"{value:.0%}" if wide else f"{value*100:.0f}"
            label(h-31, level, 15 if wide else 11, TEXT if value is not None else GRAY, True)
        p.end()
