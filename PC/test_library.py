import unittest
from unittest.mock import AsyncMock

from library import fetch


class LibraryTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.console = AsyncMock()

    async def test_fixture_sheet(self):
        self.console.response.return_value = dict(offRow=24, data=[
            [["12:", "#ff0"], ["Face"], ["50%"]],
            [], [["45.2:1"], ["Linteau"]], [["1; Off"], ["Inject"]],
            None, [["0:"]], [["11:"], None],
        ])
        result = await fetch(self.console, "fixture", 1, 0)
        self.console.send.assert_awaited_once_with(
            requestType="fixtureSheet", cntRows=24, cntCols=3, offRow=24,
            offCol=0, layerMode="Value", sortFea="0", sortFix="0", maxRequests=1)
        self.console.response.assert_awaited_once_with("fixtureSheet")
        self.assertEqual([(r["slot"], r["number"], r["name"]) for r in result],
                         [(0, "12", "Face"), (2, "45.2", "Linteau"), (6, "11", "")])
        self.assertFalse(result[0]["selected"])
        self.assertEqual(result[1]["action"],
                         dict(requestType="command", command="Fixture 45.2", maxRequests=0))

    async def test_group_preserves_empty_cells(self):
        self.console.response.return_value = dict(pool="group", data=[
            None, {}, dict(i=27, t="Contre", isRef=True), dict(t="Wash"),
            dict(i=9, t="Wrong page"), dict(i=30, t=" "), dict(t="Avant", selected=True)
        ])
        result = await fetch(self.console, "group", 1, 0)
        self.console.send.assert_awaited_once_with(
            requestType="pool", pool="group", itemsOffset=24, itemsCount=24, maxRequests=3)
        self.console.response.assert_awaited_once_with("pool")
        self.assertEqual([x["slot"] for x in result], [2, 3, 6])
        self.assertFalse(result[0]["selected"])
        self.assertTrue(result[-1]["selected"])
        self.assertEqual(result[0]["action"], dict(requestType="pool_itemSelected",
                         pool="group", id_1=27, cmdlineText="", maxRequests=0))

    async def test_preset_types_and_read_only(self):
        for category in (0, 4, 9):
            self.console.reset_mock()
            self.console.response.return_value = dict(
                pool="preset", presetType=category, data=[dict(i=1, t="Test")])
            result, = await fetch(self.console, "preset", 0, category)
            self.assertEqual(result["number"], f"{category}.1")
            self.assertEqual(result["action"], dict(requestType="pool_itemSelected",
                             pool="preset", id_1=1, id_2=category, cmdlineText="", maxRequests=0))
            self.console.send.assert_awaited_once_with(
                requestType="pool", pool="preset", itemsOffset=0, itemsCount=24, maxRequests=3)

    async def test_never_select_from_wrong_pool_or_page(self):
        for packet in [dict(pool="preset", presetType=1), dict(pool="group"),
                       dict(pool="preset"), dict(pool="preset", presetType=4, itemsOffset=24)]:
            self.console.response.return_value = dict(**packet, data=[dict(i=1, t="Test")])
            self.assertEqual(await fetch(self.console, "preset", 0, 4), [])
        self.console.response.return_value = dict(offRow=0, data=[[["1:"]]])
        self.assertEqual(await fetch(self.console, "fixture", 1, 0), [])

    async def test_unavailable_kind_and_invalid_requests(self):
        self.assertEqual(await fetch(self.console, "effect", 0, 0), [])
        for args in [("fixture", -1, 0), ("preset", 0, 10), ("macro", 0, 0)]:
            with self.assertRaises(ValueError):
                await fetch(self.console, *args)
        self.console.send.assert_not_awaited()

    async def test_no_values_beyond_current_page(self):
        self.console.response.return_value = dict(pool="group", data=[dict(t="Group")] * 30)
        result = await fetch(self.console, "group", 0, 0)
        self.assertEqual(len(result), 24)
        self.assertEqual(result[-1]["number"], "24")
