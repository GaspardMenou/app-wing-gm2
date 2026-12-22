import asyncio
import ipaddress
import os
from pathlib import Path
import secrets
import shutil
import socket
import sys
import threading
import mac_access
import updates
from zeroconf import IPVersion, ServiceInfo
from zeroconf.asyncio import AsyncZeroconf

from console import Bank, Console
from simulator import Simulator
from relay import PORT, Relay
from settings import Profile, Vault, VaultUnavailable, interfaces
from PySide6.QtCore import Qt, QTimer, Signal
from PySide6.QtWidgets import (QApplication, QCheckBox, QComboBox, QFrame, QHBoxLayout,
                               QLabel, QLineEdit, QPushButton, QVBoxLayout, QWidget)
from monitor import GRAY, MINT, GOLD, MeterBank, logo


SERVICE = "_wing-gm2._tcp.local."


def advertisement(host):
    name = socket.gethostname().split(".")[0][:48]
    return ServiceInfo(SERVICE, f"Wing · {name}.{SERVICE}",
                       addresses=[socket.inet_aton(host)], port=PORT,
                       server=f"wing-{host.replace('.', '-')}.local.")


async def serve(host, code, factory, status, stop, monitor=None, ready=None, mac=False,
                update_args=None, receipt=None):
    relay = Relay(code, factory, status, monitor)
    switching = False
    accepting = receipt is None

    async def client(reader, writer):
        if not accepting or switching or stop.is_set():
            writer.close()
            return
        await relay.client(reader, writer)

    server = await asyncio.start_server(client, host, PORT)
    maintenance = None

    async def restart():
        nonlocal server
        if not accepting or switching or relay.active or relay.clients or stop.is_set():
            return False
        server.close()
        try:
            server = await asyncio.start_server(client, host, PORT)
        except OSError:
            stop.set()
            return False
        status("Relais redémarré depuis le Mac · code inchangé")
        return True

    async def update(tag):
        nonlocal switching
        if not accepting or switching or stop.is_set():
            return "busy"
        status(f"Vérification de Wing Relay {tag} sur GitHub…")
        try:
            folder, digest = await asyncio.to_thread(updates.prepare, tag, Path(sys.executable))
        except Exception:
            status("Mise à jour impossible. Vérifie la version GitHub et la connexion.")
            return "failed"
        # A client may have arrived during download or the smoke test.
        if relay.active or relay.clients or stop.is_set():
            shutil.rmtree(folder, ignore_errors=True)
            status("Mise à jour annulée. Réessaie hors connexion iPad.")
            return "busy"
        try:
            updates.launch(folder / updates.EXE, "--apply-update", digest, *update_args)
        except OSError:
            shutil.rmtree(folder, ignore_errors=True)
            status("Démarrage de la mise à jour impossible.")
            return "failed"
        switching = True
        server.close()
        stop.set()
        return "starting"

    async with server:
        mdns = None
        try:
            try:
                mdns = AsyncZeroconf(interfaces=[host], ip_version=IPVersion.V4Only)
                await mdns.async_register_service(advertisement(host), allow_name_change=True)
                status(f"Bonjour actif · {host} · TCP {PORT}")
            except Exception:
                status(f"Bonjour indisponible · saisir {host} sur l’iPad")
            if mac:
                try:
                    maintenance = await mac_access.listen(relay, restart, update if update_args else None)
                    status("Accès Mac actif · diagnostic et relance" + (" · mises à jour autorisées" if update_args else ""))
                except Exception:
                    status("Accès Mac indisponible · vérifier Tailscale et le Mac associé")
                    if receipt:
                        raise
            if receipt:
                await asyncio.to_thread(updates.confirm_startup, receipt)
                accepting = True
            if ready:
                ready()
            while not stop.is_set():
                await asyncio.sleep(.1)
        finally:
            if maintenance:
                maintenance.close()
                await maintenance.wait_closed()
            server.close()
            await relay.stop()
            await server.wait_closed()
            if mdns is not None:
                await mdns.async_close()
    return switching


async def probe(factory, status, monitor=None):
    async with factory() as console:
        bank = Bank(0, 0, 6)
        levels = await console.read(bank)
        if monitor:
            monitor(dict(page=0, first=0, count=6, strips=list(levels.values()), snapshot=True))
        values = [f"{s['level']:.0%}" if s['level'] is not None else "—" for s in levels.values()]
        status("Lecture page 1   ·   " + "   ".join(values))


STYLE = """
QWidget { font: 14px "Segoe UI"; color:#edf1f7; background:transparent }
QWidget#main { background:#101319 }
QFrame#card { background:#1b2029; border:1px solid #2b3340; border-radius:14px }
QLineEdit,QComboBox { background:#12161d; border:1px solid #394455; border-radius:7px;
                      padding:6px 10px; min-height:22px; selection-background-color:#336974 }
QComboBox QLineEdit { padding:0; border:none }
QComboBox QAbstractItemView { background:#222a36; selection-background-color:#3a4659 }
QLineEdit:focus,QComboBox:focus { border-color:#ffbc61 }
QPushButton { background:#2a3240; font-weight:600; padding:9px; border-radius:8px;
              border:1px solid #394453 }
QPushButton:hover { background:#384455 }
QPushButton:checked { color:#ffcb83; border-color:#ac804d; background:#392e22 }
QPushButton#start { font-size:15px; background:#ffbc61; color:#201b16; border:none; padding:13px }
QPushButton#start:hover { background:#ffd194 }
QPushButton#stop { background:#42242b; color:#ffb1b1; border-color:#84424b; padding:12px }
QPushButton:focus { border:1px solid #ffc981 }
QPushButton:disabled:!checked,QCheckBox:disabled,QLineEdit:disabled,QComboBox:disabled {color:#8090a4}
QCheckBox { font-size:13px; spacing:8px }
QCheckBox::indicator {width:15px; height:15px; border:1px solid #677387; border-radius:4px}
QCheckBox::indicator:checked { background:#ffbc61; border:2px solid #825c2d }
"""


def label(text, size=14, color=GRAY, weight=400):
    w = QLabel(text)
    w.setTextFormat(Qt.PlainText)
    w.setStyleSheet(f"font-size:{size}px; color:{color}; font-weight:{weight}")
    return w


def panel():
    card = QFrame()
    card.setObjectName("card")
    box = QVBoxLayout(card)
    box.setContentsMargins(21, 18, 21, 18)
    box.setSpacing(9)
    return card, box


def row(*items):
    layout = QHBoxLayout()
    layout.setSpacing(10)
    for item in items:
        if item is None:
            layout.addStretch()
        else:
            layout.addWidget(item)
    return layout


class Wing(QWidget):
    message = Signal(str)
    telemetry = Signal(object)
    ready = Signal(str)
    finished = Signal()

    def __init__(self, smoke=False, demo=False):
        super().__init__()
        self.setObjectName("main")
        self.setStyleSheet(STYLE)
        self.setWindowTitle("Wing Relay   ·   grandMA2 onPC")
        self.setWindowIcon(logo())
        self.resize(990, 688)
        self.stop = threading.Event()
        self.mouse_enabled = threading.Event()
        self.busy = self.closing = False
        self.receipt = None
        self.switching = False
        self.saved = None
        self.vault = Vault()
        self.stale = QTimer(self, singleShot=True, interval=800)
        self.stale.timeout.connect(lambda: self.show_state(None))
        layout = QVBoxLayout(self)
        layout.setContentsMargins(24, 16, 24, 15)
        layout.setSpacing(16)
        icon = QLabel()
        icon.setPixmap(self.windowIcon().pixmap(38, 38))
        self.badge = label("", 13, GRAY, 600)
        layout.addLayout(row(icon, label("Wing Relay", 23, "#ffffff", 650),
                             label(f"grandMA2 onPC    /    {updates.VERSION}", 13), None, self.badge))
        body = QHBoxLayout()
        body.setSpacing(16)
        layout.addLayout(body, 1)
        card, left = panel()
        card.setFixedWidth(310)
        body.addWidget(card)
        self.show_mode = QPushButton("onPC")
        self.test_mode = QPushButton("Simulation")
        for button in (self.show_mode, self.test_mode):
            button.setCheckable(True)
            button.setAutoExclusive(True)
        self.test_mode.setChecked(demo)
        self.show_mode.setChecked(not demo)
        left.addLayout(row(self.show_mode, self.test_mode))
        self.bind = QComboBox()
        self.bind.setEditable(True)
        self.bind.addItems(interfaces())
        self.target, self.user, self.password = QLineEdit("127.0.0.1"), QLineEdit("WingPad"), QLineEdit()
        self.password.setEchoMode(QLineEdit.Password)
        self.password.setPlaceholderText("Mot de passe du show")
        self.credentials = []
        for field, name in [(self.bind, "Adresse du PC côté iPad"), (self.target, "Adresse de grandMA2 onPC"),
                            (self.user, "Utilisateur Web Remote"), (self.password, "Mot de passe")]:
            caption = label(name, 13)
            field.setAccessibleName(name)
            left.addWidget(caption)
            left.addWidget(field)
            if field != self.bind:
                self.credentials.extend([caption, field])
        self.remember = QCheckBox("Mémoriser dans le coffre Windows")
        self.remember.setEnabled(self.vault.backend is not None)
        self.remember.setToolTip("Décocher pour effacer les identifiants enregistrés.")
        self.check = QPushButton("Tester la lecture")
        self.credentials.extend([self.remember, self.check])
        left.addWidget(self.remember)
        self.mouse = QCheckBox("Souris PC · Shortcut activé")
        self.mouse.setToolTip(
            "Sur ce PC, active Shortcut dans grandMA2 onPC et vérifie Store (S), Assign (Alt+A) et Esc. "
            "Coche ici pour autoriser Wing, puis remets onPC au premier plan avec la ligne vide. "
            "Décoche pour arrêter. Cette autorisation expire à l’arrêt du relais.")
        self.mouse.toggled.connect(lambda checked: self.mouse_enabled.set() if checked else self.mouse_enabled.clear())
        left.addWidget(self.mouse)
        self.guide = label("Test sans show", 19, GOLD, 600)
        self.help = label("1    Démarre la simulation.\n\n2    Sur l’iPad, ouvre Wing, choisis ce PC et saisis le code.\n\n3    Le fader 1 oscille tout seul. Active les commandes sur l’iPad et bouge le fader 2 pour vérifier le retour.", 14, "#c8d2df")
        self.help.setWordWrap(True)
        left.addSpacing(5)
        left.addWidget(self.guide)
        left.addWidget(self.help)
        self.mac = QCheckBox("Accès Mac via Tailscale")
        self.mac.setToolTip("Diagnostic et redémarrage hors connexion iPad. Un seul Mac du même compte.")
        left.addWidget(self.mac)
        self.updates = QCheckBox("Mises à jour Wing depuis le Mac")
        self.updates.setToolTip("Préversions GitHub incluses. Hors connexion iPad, avec profil mémorisé ou en simulation.")
        self.updates.setVisible(updates.supported())
        self.mac.toggled.connect(self.updates.setEnabled)
        self.updates.setEnabled(False)
        left.addWidget(self.updates)
        left.addStretch()
        left.addWidget(self.check)
        self.run = QPushButton()
        left.addWidget(self.run)
        right = QVBoxLayout()
        right.setSpacing(16)
        body.addLayout(right, 1)
        card, pairing = panel()
        right.addWidget(card)
        self.code = label("— — — —    — — — —", 34, "#ffffff", 600)
        self.code.setStyleSheet('font: bold 34px "Consolas"; color:#f6f7fb; letter-spacing:2px')
        self.device = label("iPad hors ligne", 14)
        self.address = label("", 13)
        pairing.addLayout(row(label("CODE DE JUMELAGE", 12, GOLD, 650), None, self.device))
        pairing.addWidget(self.code)
        pairing.addWidget(self.address)
        card, monitor = panel()
        right.addWidget(card, 1)
        self.page = label("")
        self.bank = MeterBank()
        self.wheels = label("", 13)
        self.wheels.setWordWrap(True)
        self.wheels.setMinimumHeight(36)
        monitor.addLayout(row(label("Faders", 19, "#ffffff", 600), None, self.page))
        monitor.addWidget(self.bank, 1)
        self.feedback = label("", 13, MINT, 600)
        self.feedback.hide()
        monitor.addWidget(self.feedback)
        monitor.addWidget(self.wheels)
        self.note = label("", 14, "#c8d2df")
        self.note.setWordWrap(True)
        self.note.setMinimumHeight(36)
        footer = row(self.note, label("OSC non chiffré  ·  Réseau privé uniquement", 12))
        footer.setStretch(0, 1)
        layout.addLayout(footer)
        self.message.connect(self.note.setText)
        self.telemetry.connect(self.show_state)
        self.finished.connect(self.idle)
        self.ready.connect(self.listening)
        self.run.clicked.connect(lambda: self.start(False))
        self.check.clicked.connect(lambda: self.start(True))
        self.test_mode.toggled.connect(self.mode)
        self.remember.clicked.connect(self.consent)
        self.bind.currentTextChanged.connect(self.network)
        self.idle()
        self.mode()
        if self.vault.backend and not smoke and not demo:
            try:
                self.saved = self.vault.load()
            except VaultUnavailable:
                self.note.setText("Lecture du coffre impossible. Saisie manuelle disponible.")
            if self.saved:
                if self.bind.findText(self.saved.host) >= 0:
                    self.bind.setCurrentText(self.saved.host)
                self.user.setText(self.saved.user)
                self.target.setText(self.saved.target)
                self.password.setText(self.saved.password)
                self.remember.setChecked(True)
        for field in [self.user, self.target]:
            field.textChanged.connect(self.clear_password)

    def clear_password(self):
        if self.saved and self.saved.password == self.password.text():
            self.password.clear()

    def consent(self, checked):
        if not checked and self.saved:
            try:
                self.vault.forget()
            except VaultUnavailable:
                self.remember.setChecked(True)
                self.note.setText("Échec de la suppression dans le coffre Windows.")
                return
            self.saved = None
            self.password.clear()
            self.note.setText("Identifiants Wing Relay effacés de ce PC.")

    def network(self):
        self.address.setText(f"{socket.gethostname()[:32]}    ·    {self.bind.currentText()}    ·    TCP {PORT}")

    def mode(self):
        demo = self.test_mode.isChecked()
        self.mouse.setVisible(not demo and sys.platform == "win32")
        for field in self.credentials:
            field.setVisible(not demo)
        self.guide.setVisible(demo)
        self.help.setVisible(demo)
        self.note.setText("Simulation locale, aucune connexion à onPC." if demo else
                          "Teste la lecture avant de démarrer le relais.")
        self.show_state(None)
        self.idle()

    def idle(self):
        self.busy = False
        self.mouse.setChecked(False)
        self.mouse.setEnabled(False)
        if self.switching or self.receipt:
            QApplication.instance().quit()
            return
        self.updates.setEnabled(self.mac.isChecked())
        for w in [*self.credentials, self.show_mode, self.test_mode, self.bind, self.run, self.mac]:
            w.setEnabled(True)
        self.remember.setEnabled(self.vault.backend is not None)
        if not self.bank.state.get("snapshot"):
            self.show_state(None)
        self.badge.setText("●   Relais arrêté")
        self.badge.setStyleSheet(f"color:{GRAY}")
        self.code.setText("---- ----")
        self.action("Démarrer la simulation" if self.test_mode.isChecked() else "Démarrer le relais")
        self.network()
        if self.closing:
            self.close()

    def action(self, title, active=False):
        self.run.setText(title)
        self.run.setObjectName("stop" if active else "start")
        self.run.style().unpolish(self.run)
        self.run.style().polish(self.run)

    def listening(self, code):
        if not self.stop.is_set():
            self.receipt = None
            self.code.setText(code[:4]+" "+code[4:])
            demo = self.test_mode.isChecked()
            self.mouse.setEnabled(not demo and sys.platform == "win32" and self.local_onpc)
            self.badge.setText("●   Simulation  ·  sans show" if demo else "●   Relais onPC actif")
            self.badge.setStyleSheet(f"font-weight:600; color:{GOLD if demo else MINT}")
            self.show_state(None)

    def show_state(self, data):
        self.stale.stop()
        self.bank.display(data)
        request = (data or {}).get("requested")
        self.feedback.setVisible(request is not None)
        if request is not None:
            index, wanted = request
            actual = next((s["level"] for s in data["strips"] if s["id"] == index), None)
            level = "—" if actual is None else f"{actual:.0%}"
            source = "Simulation" if data.get("simulated") else "onPC"
            self.feedback.setText(f"Fader {index+1}     ·     Dernier geste iPad  {wanted:.0%}     ·     {source}  {level}")
        if not data:
            self.page.setText("En attente de données")
            self.device.setText("En attente de l’iPad" if self.busy else "iPad hors ligne")
            self.wheels.setText("Les niveaux s’afficheront ici dès réception des données.")
            return
        if data.get("snapshot"):
            self.page.setText("Page 1   ·   Lecture ponctuelle")
            self.wheels.setText("Instantané de contrôle. Les niveaux ne sont pas actualisés.")
            return
        self.stale.start()
        self.device.setText("iPad connecté   ·   " + ("Commandes actives" if data["armed"] else "Lecture seule"))
        self.page.setText(f"Page {data['page']+1}   ·   {data['count']} exécuteurs")
        values = "     ".join(f"{e['name'][:16]}  {e['value'][:14]}" for e in data["encoders"])
        if values:
            self.wheels.setText(f"{data['group']}   /   {data['layer']}     ·     {values}")
        elif data["group"]:
            self.wheels.setText(f"{data['group']}    ·    Aucun attribut reçu pour cette sélection.")
        else:
            self.wheels.setText("Ouvre Command Wing sur l’iPad pour afficher les encodeurs.")

    def start(self, test):
        if self.busy:
            self.mouse.setChecked(False)
            self.mouse.setEnabled(False)
            self.stop.set()
            self.run.setEnabled(False)
            self.note.setText("Arrêt en cours…")
            return
        demo = self.test_mode.isChecked()
        try:
            host = str(ipaddress.IPv4Address(self.bind.currentText().strip()))
            target = None if demo else str(ipaddress.IPv4Address(self.target.text().strip()))
            if host == "0.0.0.0" or target == "0.0.0.0":
                raise ValueError
        except ValueError:
            self.note.setText("Vérifie les adresses IPv4 du PC et de grandMA2.")
            return
        user, password = ("", "") if demo else (self.user.text().strip(), self.password.text())
        updating = self.mac.isChecked() and self.updates.isChecked() and updates.supported()
        if updating and not demo and not self.remember.isChecked():
            self.note.setText("Mémorise le profil pour la relance ou décoche les mises à jour.")
            return
        if not demo and not (user and password):
            self.note.setText("Renseigne l’utilisateur dédié et son mot de passe.")
            return
        if not demo and self.remember.isChecked():
            profile = Profile(host, target, user, password)
            if profile != self.saved:
                try:
                    self.vault.save(profile)
                    if self.vault.load() != profile:
                        raise VaultUnavailable()
                except VaultUnavailable:
                    self.note.setText("Coffre indisponible. Décoche la mémorisation pour continuer.")
                    return
                self.saved = profile
        self.stop.clear()
        self.local_onpc = not demo and not test and target in interfaces()
        self.show_state(None)
        self.busy = True
        self.note.setText("Vérification en lecture seule…" if test else "Démarrage…")
        self.action("Lecture…" if test else "Arrêter", True)
        self.run.setEnabled(not test)
        mac = self.mac.isChecked()
        update_args = None
        if updating:
            update_args = ["--mac", "--updates"] + (["--simulate", host] if demo else ["--onpc"])
        for w in [*self.credentials, self.show_mode, self.test_mode, self.bind, self.mac, self.updates]:
            w.setEnabled(False)
        code = str(10000000 + secrets.randbelow(90000000))

        def worker():
            status = self.message.emit

            def factory():
                if demo:
                    return Simulator(status)
                return Console(target, user, password,
                               self.mouse_enabled.is_set if self.local_onpc else None)

            try:
                if test:
                    asyncio.run(probe(factory, status, self.telemetry.emit))
                else:
                    self.switching = asyncio.run(serve(
                        host, code, factory, status, self.stop, self.telemetry.emit,
                        lambda: self.ready.emit(code), mac, update_args, self.receipt))
                    status("Relais arrêté.")
            except ValueError as exc:
                status(str(exc))
            except OSError as exc:
                if getattr(exc, "winerror", None) == 10048 or exc.errno in (98, 10048):
                    status(f"Port {PORT} occupé. Ferme l’autre relais avant de démarrer.")
                else:
                    status("Connexion impossible. Vérifie onPC et Web Remote." if test else
                           "Impossible d’ouvrir le relais. Vérifie l’interface et le port.")
            except Exception:
                status("Vérifie l’adresse du PC et le réglage Remotes dans Global Settings.")
            finally:
                self.finished.emit()

        threading.Thread(target=worker, daemon=True).start()

    def closeEvent(self, event):
        if self.busy:
            self.mouse.setChecked(False)
            self.closing = True
            self.stop.set()
            self.setEnabled(False)
            event.ignore()
        else:
            event.accept()


def main():
    if sys.argv[1:2] == ["--apply-update"] and updates.supported():
        return updates.apply(Path(sys.executable), sys.argv[2], sys.argv[3:])
    if "--expect-version" in sys.argv and sys.argv[-1] != "v" + updates.VERSION:
        return 2
    app = QApplication(sys.argv[:1])
    app.setStyle("Fusion")
    smoke, demo = "--smoke-test" in sys.argv, "--simulate" in sys.argv
    window = Wing(smoke, demo)
    window.mac.setChecked("--mac" in sys.argv)
    window.updates.setChecked("--updates" in sys.argv and window.mac.isChecked())
    if path := os.environ.pop("WING_STARTUP", None):
        window.receipt = Path(path)
        if not window.updates.isChecked() or (not demo and (not window.saved or window.saved.host != window.bind.currentText())):
            return 2
        QTimer.singleShot(45000, lambda: app.quit() if window.receipt else None)
    if smoke:
        # Also exercise a frozen CredRead without displaying any credentials.
        if "--check-vault" in sys.argv and not window.vault.load():
            return 2
        window.grab()
        if window.receipt:
            updates.confirm_startup(window.receipt)
        QTimer.singleShot(100, app.quit)
    else:
        window.show()
        if "--rollback" in sys.argv:
            window.setWindowTitle("Wing Relay · Version précédente restaurée")
        if demo:
            index = sys.argv.index("--simulate")
            if index + 1 < len(sys.argv):
                window.bind.setCurrentText(sys.argv[index + 1])
            QTimer.singleShot(100, window.run.click)
        elif "--onpc" in sys.argv and window.saved and window.saved.host == window.bind.currentText():
            QTimer.singleShot(100, window.run.click)
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
