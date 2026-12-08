#!/usr/bin/env python3
"""Offline test for tools/inventur.py (no game, no lab). Run: python3 -I tests/lab/test_inventur.py"""
import importlib.util, io, os, tempfile, unittest
from contextlib import redirect_stderr
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("inventur", REPO / "tools" / "inventur.py")
inv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(inv)

GATE = '''function mp_scene_gate(sc) {
    if (array_contains(MP_LOCAL_SCENES, sc) || array_contains(MP_SOLO_SCENES, sc) || array_contains(MP_OWN_SCENES, sc)) return "";
    if (sc.when_sleeping) return "";
    if (sc.manually_activated && !mp_scene_quest_hit(sc)) return "";
    if (end_of_day_status() || loc == LocationId.Dungeon) return "";
    return seen ? "seen" : (both ? "go" : "wait");
}
'''
LISTS = '''#macro MP_LOCAL_SCENES ["a", "b"]
#macro MP_SOLO_SCENES ["c"]
#macro MP_OWN_SCENES []
#macro MP_DIRECT_SCENES ["d"]
'''


def mod_dir(gate=GATE, lists=LISTS):
    d = tempfile.TemporaryDirectory()
    Path(d.name, "x.gml").write_text(lists + gate, encoding="utf8")
    return d


class ParseMod(unittest.TestCase):
    def test_lists_and_gate(self):
        with mod_dir() as d:
            lists = inv.parse_mod(d)
        self.assertEqual(lists["MP_LOCAL_SCENES"], ["a", "b"])
        self.assertEqual(lists["MP_OWN_SCENES"], [])
        self.assertEqual(lists["MP_DIRECT_SCENES"], ["d"])

    def test_gate_changed_fails(self):  # the script must not silently keep a stale copy of the gate
        with mod_dir(gate=GATE.replace("when_sleeping", "sleeping")) as d, redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit):
                inv.parse_mod(d)

    def test_missing_list_fails(self):
        with mod_dir(lists=LISTS.replace("MP_SOLO_SCENES", "MP_OTHER")) as d, redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit):
                inv.parse_mod(d)

    def test_real_mod(self):
        lists = inv.parse_mod(REPO / "mod" / "gml")
        self.assertTrue(lists["MP_LOCAL_SCENES"])


class Helpers(unittest.TestCase):
    def test_turn_in_names(self):
        for n in ("x_turn_in", "x_pre_turn_in", "x_post_turn_in"):
            self.assertEqual(inv.TURN_IN_RE.sub("", n), "x")
        self.assertEqual(inv.TURN_IN_RE.sub("", "x_turn_in_extra"), "x_turn_in_extra")

    def test_as_list(self):
        self.assertEqual(inv.as_list("a"), ["a"])
        self.assertEqual(inv.as_list(["a", "<n/a>"]), ["a"])

    def test_every_unknown_scene_has_reason(self):
        self.assertTrue(all(v.strip() for v in inv.GRUND_UNBEKANNT.values()))


@unittest.skipUnless(os.environ.get("MISTRIA_REF"), "set MISTRIA_REF to the reference assets folder for the data run")
class DataRun(unittest.TestCase):
    def test_check_passes(self):
        with tempfile.TemporaryDirectory() as out, redirect_stderr(io.StringIO()):
            self.assertEqual(inv.main(["--check", "--out", out, os.environ["MISTRIA_REF"]]), 0)

    def test_class_shift_fails(self):  # a moved gate list must not pass --check silently
        old = inv.KLASSEN["szenen_48"]
        inv.KLASSEN["szenen_48"] = {inv.K_ALLEIN: 51, inv.K_GEMEINSAM: 138}
        try:
            with tempfile.TemporaryDirectory() as out, redirect_stderr(io.StringIO()):
                self.assertEqual(inv.main(["--check", "--out", out, os.environ["MISTRIA_REF"]]), 1)
        finally:
            inv.KLASSEN["szenen_48"] = old


if __name__ == "__main__":
    unittest.main()
