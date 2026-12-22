"""Read the current MA2 Web Remote library without changing the programmer.

The caller serializes requests on the MA2 socket and retains each action locally.
An explicit preset-type selection (PT n) belongs to the armed control path.
"""

import re

PAGE_SIZE = 24


def _cell(row, index):
    if not isinstance(row, list) or len(row) <= index:
        return ""
    cell = row[index]
    if not isinstance(cell, list) or not cell or not isinstance(cell[0], str):
        return ""
    return cell[0].strip()


def _fixtures(rows):
    results = []
    for slot, row in enumerate(rows[:PAGE_SIZE]):
        # FixtureSheetWindow takes the text before ':' from the first cell.
        number = _cell(row, 0).partition(":")[0].strip()
        if not re.fullmatch(r"[1-9][0-9]{0,8}(?:\.[0-9]{1,6})?", number):
            continue
        action = dict(requestType="command", command=f"Fixture {number}", maxRequests=0)
        # Cell colours are theme dependent, never infer selection from them.
        results.append(dict(slot=slot, number=number, name=_cell(row, 1),
                            selected=False, action=action))
    return results


def _pool(rows, kind, offset, category):
    results = []
    for slot, row in enumerate(rows[:PAGE_SIZE]):
        if not isinstance(row, dict):
            continue
        text = row.get("t")
        if not isinstance(text, str) or not text.strip():
            continue
        # The native pool uses positional indices, including blank cells.
        number = offset + slot + 1
        if str(row.get("i", number)) != str(number):
            continue
        action = dict(requestType="pool_itemSelected", pool=kind, id_1=number,
                      cmdlineText="", maxRequests=0)
        label = str(number)
        if kind == "preset":
            action["id_2"] = category
            label = f"{category}.{number}"
        results.append(dict(slot=slot, number=label, name=text.strip(),
                            selected=row.get("selected") is True, action=action))
    return results


async def fetch(console, kind: str, page: int, category: int) -> list[dict]:
    """Read up to 24 non-empty entries. Slots and pages are zero-based."""
    if type(page) is not int or not 0 <= page < 10_000:
        raise ValueError("Page de bibliothèque invalide")
    if kind == "effect":
        # No effect pool in the Web Remote delivered with MA2 3.9.63.6.
        return []
    if kind not in ("fixture", "group", "preset"):
        raise ValueError("Bibliothèque inconnue")
    if kind == "preset" and (type(category) is not int or not 0 <= category <= 9):
        raise ValueError("Type de preset invalide")

    offset = page * PAGE_SIZE
    if kind == "fixture":
        request = dict(requestType="fixtureSheet", cntRows=PAGE_SIZE, cntCols=3,
                       offRow=offset, offCol=0, layerMode="Value", sortFea="0",
                       sortFix="0", maxRequests=1)
    else:
        request = dict(requestType="pool", pool=kind, itemsCount=PAGE_SIZE,
                       itemsOffset=offset, maxRequests=3)

    await console.send(**request)
    packet = await console.response(request["requestType"])
    data = packet.get("data")
    if not isinstance(data, list):
        return []
    if kind == "fixture":
        if packet.get("offRow", offset) != offset:
            return []
        return _fixtures(data)

    if packet.get("pool") != kind or packet.get("itemsOffset", offset) != offset:
        return []
    if kind == "preset" and str(packet.get("presetType")) != str(category):
        return []
    return _pool(data, kind, offset, category)
