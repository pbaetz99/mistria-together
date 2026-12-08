#!/usr/bin/env python3
"""Offline test for tests/lab/inv_check.py (the judging part of inv.sh; no game, no lab). Run: python3 -I tests/lab/test_inv_check.py"""
import importlib.util, tempfile, unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("inv_check", HERE / "inv_check.py")
ic = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ic)

LOG = """[0] TRACE start
ERROR mistria/src/steam.rs:46: Failed to initialize Steam: Some other failure
[72] TRACE fine
[72 | 6:00am] ERROR assets/gml/scripts/Foo.gml:12 -- something broke
[INFO ] mod line
[ERROR] mt_xf_herb failed
"""


class Errors(unittest.TestCase):
    def test_new_error_lines_after_the_baseline_are_found(self):
        self.assertEqual(len(ic.new_errors(LOG.splitlines(), 0)), 3)
        self.assertEqual(ic.new_errors(LOG.splitlines(), 4), ["[ERROR] mt_xf_herb failed"])

    def test_known_harmless_lines_are_left_out(self):
        got = ic.new_errors(LOG.splitlines(), 0, allow=[r"steam\.rs:46"])
        self.assertEqual(len(got), 2)
        self.assertTrue(all("steam.rs" not in g for g in got))

    def test_words_that_only_contain_error_do_not_count(self):
        self.assertEqual(ic.new_errors(["TRACE Errors=0 and no_error_here and ErrorHandler"], 0), [])

    def test_a_missing_file_is_no_errors(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(ic.errors_in_file(Path(d) / "none.txt", 0), [])


class Solo(unittest.TestCase):
    def test_only_the_jobs_before_the_role_check_may_run(self):
        ok = {"f_chests": [1, 2, 3, 1], "f_pre": [1, 2, 3, 1], "f_role": [1, 2, 3, 1], "frame_dt": [1, 2, 3, 1], "tick_hist": []}
        self.assertEqual(ic.solo_violations(ok), [])

    def test_a_tick_or_a_sync_job_in_solo_is_a_violation(self):
        bad = {"f_chests": [1, 2, 3, 1], "tick": [5, 9, 3, 1], "t_world": [1, 1, 1, 1], "f_npc": [1, 1, 1, 1], "tick_hist": [5]}
        self.assertEqual(ic.solo_violations(bad), ["f_npc", "t_world", "tick"])

    def test_no_profile_is_a_violation_of_the_test_itself(self):
        self.assertEqual(ic.solo_violations("off"), ["kein Profil (mp_lab_prof aus)"])


class Loaded(unittest.TestCase):
    def test_the_load_line_is_found(self):
        self.assertTrue(ic.loaded(["x", "[72] TRACE assets/gml/scripts/GameplaySystems/Cycle/LoadGame.gml:697 -- Finished load in 0.508853s."]))
        self.assertFalse(ic.loaded(["[0] TRACE title"]))


if __name__ == "__main__":
    unittest.main()
