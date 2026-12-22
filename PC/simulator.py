"""Network test surface with no connection to a show."""
import math
import time


class Simulator:
    simulated = True

    def __init__(self, status):
        self.status = status
        self.values = {}
        self.pressed = set()
        self.attributes = {}

    async def wheels(self, group):
        names = {"Position": ["Pan", "Tilt", "Pan Fine", "Tilt Fine"],
                 "Color": ["Red", "Green", "Blue", "White"], "Dimmer": ["Dimmer"],
                 "Focus": ["Focus", "Zoom"], "Beam": ["Iris", "Frost", "Prism", "Shutter"]}
        labels = names.get(group, [f"{group} {i + 1}" for i in range(4)])
        return [dict(id=i, name=label, token=label,
                     value=f"{self.attributes.get(label, 50.0):.2f}%") for i, label in enumerate(labels)]

    async def turn(self, token, steps, fine):
        value = self.attributes.get(token, 50.0) + steps * (0.04 if fine else 0.4)
        self.attributes[token] = min(100, max(0, value))
        self.status(f"Simulation · {token} · {self.attributes[token]:.2f}%")

    async def __aenter__(self):
        return self

    async def __aexit__(self, *_):
        pass

    async def read(self, bank):
        strips = {}
        for index in range(bank.start, bank.start + bank.count):
            position = (bank.page, index)
            level = self.values.get(position, .25)
            if index == 0:
                level = .5 + .45 * math.sin(time.monotonic() * 1.5)
            keys = [dict(title=name, active=(*position, i) in self.pressed)
                    for i, name in enumerate(["Test", "B", "A"])]
            strips[index] = dict(id=index, name="Auto PC" if not index else f"Test {index + 1}",
                                 running=any(k["active"] for k in keys), low=0, high=1,
                                 level=level, keys=keys)
        return strips

    async def key(self, page, index, button, down):
        token = (page, index, button)
        (self.pressed.add if down else self.pressed.discard)(token)
        self.status(f"Simulation · bouton {button + 1} de {index + 1} " + ("appuyé" if down else "relâché"))

    async def control(self, page, index, **fields):
        level = fields["faderValue"]
        self.values[page, index] = level
        self.status(f"Simulation · iPad → PC · fader {index + 1} à {level:.0%}")

    async def send(self, **fields):
        self.status("Simulation · commande reçue, non exécutée")
