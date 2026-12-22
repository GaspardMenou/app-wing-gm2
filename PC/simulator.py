"""Network test surface with no connection to a show."""
import math
import re
import time
from console import TYPES


class Simulator:
    simulated = True

    def __init__(self, status):
        self.status = status
        self.values = {}
        self.pressed = set()
        self.attributes = {}
        self.selection = set()
        self.layer = "Value"
        self.group = None

    def pool(self, kind, page, category):
        labels = {"fixture": ["Spot", "Wash", "Beam", "PAR"], "group": ["Face", "Pont", "Sol", "Contre"],
                  "preset": ["Centre", "Jardin", "Cour", "Public"], "effect": ["Cercle", "Vague", "Chase", "Pulse"]}
        result = []
        for i in range(24):
            number = page * 24 + i + 1
            name = labels[kind][i % 4]
            command = (f"Preset {category}." if kind == "preset" else kind.title() + " ") + str(number)
            result.append(dict(slot=i, number=str(number), name=f"{name} {number}",
                               selected=command in self.selection,
                               action=dict(requestType="command", command=command)))
        return result

    async def wheels(self, group):
        group = self.group or group
        self.preset_type = TYPES.index(group)
        if not self.preset_type:
            return group, []
        names = {"Position": ["Pan", "Tilt", "Pan Fine", "Tilt Fine"],
                 "Color": ["Red", "Green", "Blue", "White"], "Dimmer": ["Dimmer"],
                 "Focus": ["Focus", "Zoom"], "Beam": ["Iris", "Frost", "Prism", "Shutter"]}
        labels = names.get(group, [f"{group} {i + 1}" for i in range(4)])
        if self.selection and any(x.startswith("Fixture ") for x in self.selection):
            if all(x.endswith((" 4", " 8", " 12", " 16", " 20", " 24")) for x in self.selection) and group == "Position":
                labels = []
        return group, [dict(id=i, name=label, token=label,
                     value=f"{self.attributes.get((self.layer, label), 50.0):.2f}%") for i, label in enumerate(labels)]

    async def turn(self, token, steps, fine):
        key = self.layer, token
        value = self.attributes.get(key, 50.0) + steps * (0.04 if fine else 0.4)
        self.attributes[key] = min(100, max(0, value))
        self.status(f"Simulation · {token} · {self.attributes[key]:.2f}%")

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
        value = fields.get("command", "")
        if value.startswith("PT ") and int(value[3:]) in range(10):
            self.group = TYPES[int(value[3:])]
        elif match := re.fullmatch(r'Attribute "([^"]+)" At (-?[0-9.]+)', value):
            self.attributes["Value", match[1]] = float(match[2])
        elif match := re.fullmatch(r'At ([+-]) (\d+\.\d)', value):
            key = "Value", "Dimmer"
            self.attributes[key] = min(100, max(0, self.attributes.get(key, 50.0) + float("".join(match.groups()))))
        elif value.startswith("Layer "):
            self.layer = value[6:]
        elif value in ("Clear", "ClearSelection"):
            self.selection.clear()
        elif value.startswith(("Fixture ", "Group ", "Effect ", "Preset ")):
            self.selection.symmetric_difference_update([value])
        self.status(f"Simulation · {value}")
