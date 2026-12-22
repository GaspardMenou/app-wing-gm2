import asyncio
import ipaddress
import queue
import secrets
import socket
import sys
import threading
import tkinter as tk
from tkinter import ttk
from zeroconf import IPVersion, ServiceInfo
from zeroconf.asyncio import AsyncZeroconf

from console import Bank, Console
from simulator import Simulator
from relay import PORT, Relay
from settings import Profile, Vault, VaultUnavailable, interfaces


SERVICE = "_wing-gm2._tcp.local."


def advertisement(host):
    name = socket.gethostname().split(".")[0][:48]
    return ServiceInfo(SERVICE, f"Wing · {name}.{SERVICE}",
                       addresses=[socket.inet_aton(host)], port=PORT,
                       server=f"wing-{host.replace('.', '-')}.local.")


async def serve(host, code, factory, status, stop):
    relay = Relay(code, factory, status)
    server = await asyncio.start_server(relay.client, host, PORT)
    async with server:
        mdns = None
        try:
            try:
                mdns = AsyncZeroconf(interfaces=[host], ip_version=IPVersion.V4Only)
                await mdns.async_register_service(advertisement(host), allow_name_change=True)
                status(f"Bonjour actif · {host} · TCP {PORT}")
            except Exception:
                status(f"Bonjour indisponible · saisir {host} sur l’iPad")
            while not stop.is_set():
                await asyncio.sleep(.1)
        finally:
            server.close()
            await relay.stop()
            if mdns is not None:
                await mdns.async_close()


async def probe(factory, status):
    async with factory() as console:
        bank = Bank(0, 0, 6)
        levels = await console.read(bank)
        values = [f"{s['level']:.0%}" if s['level'] is not None else "—" for s in levels.values()]
        status("Lecture page 1   ·   " + "   ".join(values))


def main(smoke=False):
    root = tk.Tk()
    if smoke:
        root.withdraw()
    root.title("Wing 0.3   /   Relais grandMA2")
    root.configure(bg="#111519")
    panel = tk.Frame(root, bg="#111519", padx=28, pady=24)
    panel.pack(fill="both", expand=True)
    panel.columnconfigure(1, weight=1)

    def label(text, row, col=0, size=11, color="#d3dae0", span=1):
        field = tk.Label(panel, text=text, fg=color, bg="#111519", font=("Segoe UI", size),
                         anchor="w", justify="left", wraplength=480)
        field.grid(row=row, column=col, columnspan=span, sticky="ew", pady=6, padx=4)
        return field

    label("WING   /   grandMA2", 0, size=18, color="#ffb452", span=2)
    label("Interface de régie", 1)
    ips = interfaces()
    bind = ttk.Combobox(panel, values=ips, width=28)
    bind.current(0)
    bind.grid(row=1, column=1, sticky="ew", padx=4)
    entries = []
    fields = [tk.StringVar(value=v) for v in ("127.0.0.1", "WingPad", "")]
    for row, name in enumerate(["IP onPC", "Utilisateur du show", "Mot de passe"], 2):
        label(name, row)
        field = ttk.Entry(panel, textvariable=fields[row - 2], show="•" if row == 4 else "")
        field.grid(row=row, column=1, sticky="ew", padx=4, ipady=4)
        entries.append(field)
    label("Code iPad", 6)
    pin = label("—", 6, 1, 21, "#ffb452")
    status = label("Relais arrêté", 8, color="#82dfc4", span=2)
    label("OSC non chiffré · Réseau de régie privé uniquement", 9, size=10, span=2)
    vault = Vault()
    remember = tk.BooleanVar(value=False)
    saved = None
    available = vault.backend is not None
    if available and not smoke and "--simulate" not in sys.argv:
        try:
            saved = vault.load()
        except VaultUnavailable:
            status.config(text="Lecture du coffre Windows impossible. Saisie manuelle disponible.")
        if saved:
            if saved.host in ips:
                bind.set(saved.host)
            for var, value in zip(fields, (saved.target, saved.user, saved.password)):
                var.set(value)
            remember.set(True)

    def clear_saved_password(*_):
        if saved and fields[2].get() == saved.password:
            fields[2].set("")

    for var in fields[:2]:
        var.trace_add("write", clear_saved_password)

    def forget():
        nonlocal saved
        try:
            vault.forget()
        except VaultUnavailable:
            remember.set(True)
            status.config(text="Suppression impossible. Vérifier le Gestionnaire d’identifiants Windows.")
            return
        saved = None
        remember.set(False)
        fields[2].set("")
        status.config(text="Identifiants WingRelay supprimés de ce PC.")

    def toggle():
        if not remember.get() and saved:
            forget()

    consent = tk.Checkbutton(panel, text="Mémoriser sur ce PC", command=toggle, variable=remember,
                             fg="#d3dae0", bg="#111519", selectcolor="#111519", font=("Segoe UI", 10))
    erase = ttk.Button(panel, text="Oublier les identifiants", command=forget)
    if available:
        consent.grid(row=5, column=0, sticky="w", padx=4, pady=6)
        erase.grid(row=5, column=1, sticky="ew", padx=4, pady=6)
    else:
        label("Coffre Windows indisponible · aucune mémorisation", 5, size=10, span=2)
    events = queue.Queue()
    stop = threading.Event()
    closing = False
    busy = False

    def start(test, simulate=False):
        nonlocal busy, saved
        if busy:
            stop.set()
            return
        try:
            host = str(ipaddress.IPv4Address(bind.get()))
            target = None if simulate else str(ipaddress.IPv4Address(entries[0].get()))
            if host == "0.0.0.0" or not simulate and not entries[1].get().strip():
                raise ValueError()
        except ValueError:
            status.config(text="Vérifier les deux adresses IPv4 et le nom d’utilisateur.")
            return
        user, password = ("", "") if simulate else (entries[1].get().strip(), entries[2].get())
        if not simulate and remember.get():
            profile = Profile(host, target, user, password)
            if profile != saved:
                try:
                    vault.save(profile)
                except VaultUnavailable:
                    status.config(text="Enregistrement impossible. Décocher la mémorisation pour continuer.")
                    return
                saved = profile
        code = str(secrets.randbelow(90000000) + 10000000)
        pin.config(text="—" if test else code)
        root.title("Wing 0.3   /   TEST SANS SHOW" if simulate else "Wing 0.3   /   Relais grandMA2")
        busy = True
        stop.clear()
        for widget in [bind, *entries, check, demo, consent, erase]:
            widget.config(state="disabled")
        run.config(text="Arrêter", state="disabled" if test else "normal")
        status.config(text="Connexion…" if test else "Démarrage…")

        def worker():
            def factory():
                if simulate:
                    return Simulator(events.put)
                return Console(target, user, password)
            try:
                asyncio.run(probe(factory, events.put) if test else serve(host, code, factory, events.put, stop))
                if not test:
                    events.put("Relais arrêté")
            except ValueError as exc:
                events.put(str(exc))
            except Exception:
                events.put("Vérifier l’interface, le port et Web Remote dans Global Settings.")
            finally:
                events.put(None)
        threading.Thread(target=worker, daemon=True).start()

    check = ttk.Button(panel, text="Tester la lecture", command=lambda: start(True))
    run = ttk.Button(panel, text="Démarrer le relais", command=lambda: start(False))
    demo = ttk.Button(panel, text="Test iPad sans show", command=lambda: start(False, True))
    demo.grid(row=10, column=0, columnspan=2, sticky="ew", padx=4, pady=6, ipady=6)
    for col, button in enumerate([check, run]):
        button.grid(row=7, column=col, padx=4, pady=12, ipady=7, sticky="ew")

    def refresh():
        nonlocal busy
        while not events.empty():
            value = events.get()
            if value is not None:
                status.config(text=value)
            else:
                busy = False
                pin.config(text="—")
                for widget in [bind, *entries, check, run, demo, consent, erase]:
                    widget.config(state="normal")
                run.config(text="Démarrer le relais")
        if closing and not busy:
            root.destroy()
        else:
            root.after(100, refresh)

    def close():
        nonlocal closing
        closing = True
        stop.set()

    root.protocol("WM_DELETE_WINDOW", close)
    refresh()
    if smoke:
        root.after(100, close)
    elif "--simulate" in sys.argv:
        index = sys.argv.index("--simulate")
        if index + 1 < len(sys.argv):
            bind.set(sys.argv[index + 1])
        root.after(100, demo.invoke)
    root.mainloop()


if __name__ == "__main__":
    main("--smoke-test" in sys.argv)
