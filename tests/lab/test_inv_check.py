#!/usr/bin/env python3
"""Offline test for tests/lab/inv_check.py (the judging part of inv.sh; no game, no lab). Run: python3 -I tests/lab/test_inv_check.py"""
import importlib.util, subprocess, sys, tempfile, unittest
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

    def test_a_missing_file_is_a_finding_not_green(self):
        with tempfile.TemporaryDirectory() as d:
            got = ic.errors_in_file(Path(d) / "none.txt", 0)
            self.assertEqual(len(got), 1)
            self.assertIn("fehlt", got[0])

    def test_the_mods_own_failure_lines_and_crashes_count(self):
        for line in ["[MT] progress facts failed: boom", "[MT] npc sync failed: x", "thread 'main' panicked at src/x.rs:3", "FATAL: out of memory",
                     "Unhandled exception: System.NullReferenceException", "Traceback (most recent call last):", "[MT] relay error: bad frame"]:
            self.assertEqual(ic.new_errors([line], 0), [line], line)

    def test_ordinary_lines_with_failed_in_other_words_do_not_count(self):
        for line in ["[MT] join: nothing failed so far? no", "[MT] state ok, 0 failed jobs", "TRACE retry_failed_count=0"]:
            self.assertEqual(ic.new_errors([line], 0), [], line)

    def test_error_counters_of_the_mod_must_be_empty(self):
        self.assertEqual(ic.errs_violations({}), [])
        self.assertEqual(ic.errs_violations({"facts": 2}), ["facts=2"])
        self.assertEqual(ic.errs_violations(None), ["Fehlerzähler nicht lesbar (mp_lab_ver)"])


class Solo(unittest.TestCase):
    def test_only_the_jobs_before_the_role_check_may_run(self):
        ok = {"f_chests": [1, 2, 3, 1], "f_pre": [1, 2, 3, 1], "f_role": [1, 2, 3, 1], "frame_dt": [1, 2, 3, 1], "tick_hist": []}
        self.assertEqual(ic.solo_violations(ok), [])

    def test_a_tick_or_a_sync_job_in_solo_is_a_violation(self):
        bad = {"f_chests": [1, 2, 3, 1], "f_role": [1, 1, 1, 1], "tick": [5, 9, 3, 1], "t_world": [1, 1, 1, 1], "f_npc": [1, 1, 1, 1], "tick_hist": [5]}
        self.assertEqual(ic.solo_violations(bad), ["f_npc", "t_world", "tick"])

    def test_no_profile_is_a_violation_of_the_test_itself(self):
        self.assertEqual(ic.solo_violations("off"), ["kein Profil (mp_lab_prof aus)"])

    def test_a_profile_without_f_role_proves_nothing(self):
        # the frame loop did not run (or the agent did not answer): "no forbidden job" would be a false green
        self.assertEqual(ic.solo_violations({"frame_dt": [1, 2, 3, 1], "tick_hist": []}), ["f_role fehlt (die Schleife lief nicht, das Profil beweist nichts)"])

    def test_the_cli_fails_on_an_empty_or_broken_file(self):
        with tempfile.TemporaryDirectory() as d:
            for content in ("", "not json", "null"):
                f = Path(d) / "p.json"
                f.write_text(content)
                r = subprocess.run([sys.executable, "-I", str(HERE / "inv_check.py"), "solo", str(f)], capture_output=True, text=True)
                self.assertEqual(r.returncode, 1, content)
                self.assertTrue(r.stdout.strip(), content)   # says why, never silent


class LabGuard(unittest.TestCase):
    """tests/lab/labguard.sh: inv.sh --lab swaps assets.zip, so it must only ever touch a lab."""
    def run_guard(self, env):
        r = subprocess.run(["bash", "-c", f'source "{HERE}/labguard.sh"; lab_guard'], env={"PATH": "/usr/bin:/bin", "HOME": env.pop("HOME"), **env}, capture_output=True, text=True)
        return r.returncode, r.stderr

    def make_lab(self, root):
        lab = Path(root) / ".cache" / "mistria-lab7"
        game = lab / "home" / ".local" / "share" / "Steam" / "game"
        for p in (lab / "a", lab / "b", game):
            p.mkdir(parents=True)
        return lab, game

    def env(self, root, lab, game, **over):
        e = {"HOME": str(root), "MISTRIA_LAB": str(lab), "MISTRIA_LAB_HOME": str(lab / "home"), "MISTRIA_GAME": str(game), "MISTRIA_LAB_PORT": "7784", "MISTRIA_RELAY": "/bin/true"}
        e.update(over)
        return e

    def test_a_proper_lab_passes(self):
        with tempfile.TemporaryDirectory() as d:
            lab, game = self.make_lab(d)
            self.assertEqual(self.run_guard(self.env(d, lab, game))[0], 0)

    def test_every_variable_is_required(self):
        with tempfile.TemporaryDirectory() as d:
            lab, game = self.make_lab(d)
            for v in ("MISTRIA_LAB", "MISTRIA_LAB_HOME", "MISTRIA_GAME", "MISTRIA_LAB_PORT", "MISTRIA_RELAY"):
                e = self.env(d, lab, game)
                del e[v]
                rc, err = self.run_guard(e)
                self.assertEqual(rc, 1, v)
                self.assertIn(v, err)

    def test_the_game_folder_must_lie_inside_the_lab(self):
        with tempfile.TemporaryDirectory() as d:
            lab, _ = self.make_lab(d)
            real = Path(d) / "steam" / "Fields of Mistria"
            real.mkdir(parents=True)
            rc, err = self.run_guard(self.env(d, lab, real))
            self.assertEqual(rc, 1)
            self.assertIn("MISTRIA_GAME", err)

    def test_a_symlink_out_of_the_lab_is_refused(self):
        with tempfile.TemporaryDirectory() as d:
            lab, _ = self.make_lab(d)
            real = Path(d) / "steam" / "Fields of Mistria"
            real.mkdir(parents=True)
            link = lab / "home" / "linked"
            link.symlink_to(real)
            self.assertEqual(self.run_guard(self.env(d, lab, link))[0], 1)

    def test_the_live_relay_port_and_a_missing_lab_home_are_refused(self):
        with tempfile.TemporaryDirectory() as d:
            lab, game = self.make_lab(d)
            self.assertEqual(self.run_guard(self.env(d, lab, game, MISTRIA_LAB_PORT="7777"))[0], 1)
            self.assertEqual(self.run_guard(self.env(d, lab, game, MISTRIA_LAB_PORT="abc"))[0], 1)
            self.assertEqual(self.run_guard(self.env(d, lab, game, MISTRIA_LAB_HOME=str(Path(d) / "other")))[0], 1)

    def test_a_lab_outside_the_cache_folder_is_refused(self):
        with tempfile.TemporaryDirectory() as d:
            lab = Path(d) / "somewhere"
            game = lab / "home" / "game"
            for p in (lab / "a", lab / "b", game):
                p.mkdir(parents=True)
            self.assertEqual(self.run_guard(self.env(d, lab, game))[0], 1)


class Loaded(unittest.TestCase):
    def test_the_load_line_is_found(self):
        self.assertTrue(ic.loaded(["x", "[72] TRACE assets/gml/scripts/GameplaySystems/Cycle/LoadGame.gml:697 -- Finished load in 0.508853s."]))
        self.assertFalse(ic.loaded(["[0] TRACE title"]))


if __name__ == "__main__":
    unittest.main()
