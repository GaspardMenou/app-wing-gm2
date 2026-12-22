import asyncio

import library
from console import GROUPS

POOLS = ("fixture", "group", "preset", "effect")
LAYERS = ("Value", "Fade", "Delay", "EffectForm", "EffectSpeed", "EffectSpeedgroup",
          "EffectLow", "EffectHigh", "EffectPhase", "EffectWidth", "EffectFade",
          "EffectDelay", "EffectAttack", "EffectDecay", "EffectID")


class Surface:
    """Keep the live MA item IDs and actions on the relay."""
    def __init__(self, console):
        self.console = console
        self.view = None
        self.items = {}
        self.status = ""
        self.refresh_at = 0
        self.layer = None

    def browse(self, args):
        if not args:
            self.view = None
        elif (len(args) == 3 and args[0] in POOLS and type(args[1]) is int and 0 <= args[1] <= 415
              and type(args[2]) is int and 0 <= args[2] <= 9):
            self.view = tuple(args)
        else:
            return
        self.items.clear()
        self.status = "Chargement…"
        self.refresh_at = 0

    async def refresh(self):
        now = asyncio.get_running_loop().time()
        view = self.view
        if not view or now < self.refresh_at:
            return
        try:
            if getattr(self.console, "simulated", False):
                result = self.console.pool(*view)
            else:
                result = await asyncio.wait_for(library.fetch(self.console, *view), .25)
            if view == self.view:
                self.items = {item["slot"]: item for item in result}
                self.status = "" if result else "Page vide ou non exposée par MA2 · accès par numéro"
                self.refresh_at = now + .55
        except (TimeoutError, KeyError, TypeError, IndexError, AttributeError, ValueError):
            if view == self.view:
                self.items.clear()
                self.status = "Liste indisponible · accès par numéro"
                self.refresh_at = now + 4

    def snapshot(self):
        if not self.view:
            return None
        kind, page, category = self.view
        return dict(kind=kind, page=page, category=category, status=self.status,
                    items=[{k: row[k] for k in ("slot", "number", "name", "selected")}
                           for row in self.items.values()])

    async def command(self, value):
        await self.console.send(requestType="command", command=value, maxRequests=0)

    async def set_layer(self, layer):
        if layer in LAYERS:
            await self.command("Layer " + layer)
            self.layer = layer

    async def choose(self, address, args, *, following=False):
        if address == "/wing/clearSelection" and not args:
            await self.command("ClearSelection")
            self.refresh_at = 0
            return True
        if (not self.view or len(args) != 4 or tuple(args[:3]) != self.view
                or type(args[3]) is not int):
            return False
        kind, _, category = self.view
        value = args[3]
        if address == "/wing/pick" and value in self.items:
            item = self.items[value]
            await self.console.send(**item["action"])
        elif address == "/wing/number" and 1 <= value <= 9999:
            prefix = f"Preset {category}." if kind == "preset" else kind.title() + " "
            await self.command(prefix + str(value))
        else:
            return False
        if kind == "effect":
            await self.set_layer("EffectSpeed")
        elif kind == "preset":
            if category and not following:
                await self.command(f"PT {category}")
            await self.set_layer("Value")
        self.refresh_at = 0
        return True
