#!/usr/bin/env python3
"""Offline test for tests/lab/perf_lagen.py (no game, no lab). Run: python3 -I tests/lab/test_perf_lagen.py"""
import importlib.util, json, unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("perf_lagen", HERE / "perf_lagen.py")
pl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pl)


def hist(ticks, buckets=250):
    """What the mod counts: ticks per 100 us of cost, the last bucket takes everything above."""
    h = [0] * buckets
    for t in ticks:
        h[min(t // 100, buckets - 1)] += 1
    return h


def prof(avg, mx, ticks, frame_max_us=20000, jobs=None):
    """What mp_lab_prof take returns: job -> [avg us, max us, count, total ms], plus tick_hist."""
    p = {"tick": [avg, mx, len(ticks), round(avg * len(ticks) / 1000)], "tick_hist": hist(ticks),
         "frame_dt": [16700, frame_max_us, 600, 10000], "f_all": [300, 900, 600, 180]}
    p.update(jobs or {})
    return p


class Gate(unittest.TestCase):
    def test_clean_host_passes(self):
        self.assertEqual(pl.gate(0, 2)[0], True)

    def test_swap_aborts(self):
        ok, why = pl.gate(1, 0)
        self.assertFalse(ok)
        self.assertIn("Auslagerung", why)

    def test_three_other_labs_abort(self):
        ok, why = pl.gate(0, 3)
        self.assertFalse(ok)
        self.assertIn("Labore", why)

    def test_limits_can_be_tightened_for_a_function_test(self):
        self.assertFalse(pl.gate(0, 2, max_labs=1)[0])


class Raised(unittest.TestCase):
    def test_raised_limits_make_the_run_not_comparable(self):
        self.assertTrue(pl.limits_raised(1, 2))
        self.assertTrue(pl.limits_raised(0, 3))
        self.assertFalse(pl.limits_raised(0, 2))
        self.assertFalse(pl.limits_raised(0, 1))   # tightened is fine


class Numbers(unittest.TestCase):
    def test_percentile_from_buckets_is_the_upper_edge_of_the_bucket(self):
        h = hist([450] * 99 + [9000])
        self.assertEqual(pl.percentile_hist(h, 99), 500)   # 99 of 100 ticks are below 500
        self.assertEqual(pl.percentile_hist(h, 100), 9100)
        self.assertIsNone(pl.percentile_hist([0] * 250, 99))
        self.assertEqual(pl.percentile_hist(hist([40000]), 99), 24900)  # last bucket: only "at least", reported as its lower edge

    def test_row_takes_mean_max_and_p99(self):
        ticks = [450] * 99 + [9000]
        r = pl.row(prof(450, 9000, ticks, 41000, {"npc": [20, 100, 50, 900], "f_tags": [40, 90, 600, 800]}))
        self.assertEqual((r["mean"], r["max"], r["p99"], r["frame_max"]), (450, 9000, 500, 41000))
        self.assertEqual([j[0] for j in r["top"]], ["npc", "f_tags"])  # by total ms, aggregates left out

    def test_top_leaves_out_aggregates_and_keeps_three(self):
        jobs = {f"j{i}": [1, 1, 1, i] for i in range(1, 6)}
        r = pl.row(prof(100, 200, [100], jobs=jobs))
        self.assertEqual([j[0] for j in r["top"]], ["j5", "j4", "j3"])

    def test_containers_are_not_jobs_but_are_listed_on_their_own(self):
        jobs = {"t_tick": [900, 5000, 10, 9000], "read_state": [100, 200, 10, 7000], "f_npc": [50, 90, 10, 800], "f_tags": [40, 90, 10, 700]}
        r = pl.row(prof(100, 200, [100], jobs=jobs))
        self.assertEqual([j[0] for j in r["top"]], ["f_npc", "f_tags"])
        self.assertEqual([j[0] for j in r["boxes"]], ["t_tick", "read_state"])

    def test_empty_prof_is_no_data(self):
        self.assertIsNone(pl.row({}))
        self.assertIsNone(pl.row("off"))


class Verdict(unittest.TestCase):
    def test_k3_mean_is_the_hard_limit(self):
        self.assertEqual(pl.verdict({"mean": 1999, "p99": 3999, "max": 7999})["k3"], "gruen")
        self.assertEqual(pl.verdict({"mean": 2100, "p99": 1, "max": 1})["k3"], "rot")

    def test_missing_p99_is_not_green(self):
        self.assertEqual(pl.verdict({"mean": 700, "p99": None, "max": 1000})["e21"], "rot (p99 fehlt)")

    def test_e21_max_is_not_asked_of_laden_and_tageswechsel(self):
        v = pl.verdict({"mean": 700, "p99": 900, "max": 414000}, name="tageswechsel")
        self.assertEqual(v["e21"], "gruen (max ausgenommen)")
        self.assertEqual(pl.verdict({"mean": 700, "p99": 9000, "max": 414000}, name="tageswechsel")["e21"], "rot (p99)")
        self.assertEqual(pl.verdict({"mean": 700, "p99": 900, "max": 414000}, name="hof")["e21"], "rot (max)")

    def test_e21_is_reported_separately(self):
        v = pl.verdict({"mean": 700, "p99": 4500, "max": 30000})
        self.assertEqual(v["k3"], "gruen")
        self.assertEqual(v["e21"], "rot (p99, max)")
        self.assertEqual(pl.verdict({"mean": 700, "p99": 900, "max": 3000})["e21"], "gruen")


class Report(unittest.TestCase):
    def result(self, name, mean, status="ok", kind="exakt"):
        ticks = [mean] * 99 + [mean * 3]
        return {"name": name, "status": status, "kind": kind, "secs": 20, "host": {"load1": 5.0, "mem_avail_gb": 24.1, "swap_used_kb": 0, "swapout": 0},
                "insts": {"b": prof(mean, mean * 3, ticks), "a": prof(300, 500, [300] * 50)}}

    def test_report_marks_unvergleichbar_and_red_lage(self):
        md, red, bad = pl.report([self.result("hof", 400), self.result("werkzeug", 2600)], comparable=False, why="Abbruch übergangen", labor="Labor 9")
        self.assertIn("NICHT VERGLEICHBAR", md)
        self.assertIn("Abbruch übergangen", md)
        self.assertEqual(red, ["werkzeug"])
        self.assertIn("| werkzeug |", md)

    def test_report_marks_open_and_failed_lagen(self):
        md, red, bad = pl.report([{"name": "fest", "status": "offen", "kind": "offen", "note": "kein Festtag-Aufbau"},
                                  {"name": "wasser", "status": "aufbau", "kind": "naeherung", "note": "Ort nicht erreicht"}], True, "", "Labor 9")
        self.assertIn("offen", md)
        self.assertIn("Ort nicht erreicht", md)
        self.assertEqual(red, [])
        self.assertEqual(bad, ["wasser"])   # a Lage that did not measure is not "green"; an open one is only counted
        self.assertIn("UNGÜLTIG", md)

    def test_report_shows_the_note_of_an_approximation(self):
        r = self.result("wasser", 500, kind="näherung")
        r["note"] = "Strand statt Schwimmen"
        md, _, _ = pl.report([r], True, "", "Labor 9")
        self.assertIn("| wasser * |", md)
        self.assertIn("- * wasser: Strand statt Schwimmen", md)

    def test_report_survives_a_where_that_is_no_struct(self):
        r = self.result("hof", 400)
        r["where"] = "not ready"
        md, _, _ = pl.report([r], True, "", "Labor 9")
        self.assertIn("? (not ready)", md)

    def test_report_names_no_home_paths(self):
        md, _, _ = pl.report([self.result("hof", 400)], True, "", "Labor 9")
        self.assertNotIn("/home/", md)


class Checks(unittest.TestCase):
    """What the shell notes about each Lage (expect) is judged here: a Lage that was not where it says is no measurement."""
    def lage(self, name="stadt", **exp):
        r = Report.result(None, name, 400)
        r["expect"] = dict({"place": "town", "at_end": True, "pause": "zero", "pause_end": 0, "min_ok": 0, "ok": 0, "fail": 0}, **exp)
        return r

    def test_the_stadt_that_ended_on_the_farm_is_a_finding(self):
        md, red, bad = pl.report([self.lage(at_end=False)], True, "", "Labor 9")
        self.assertEqual(bad, ["stadt"])
        self.assertIn("Ort town am Ende nicht erreicht", md)
        self.assertIn("UNGÜLTIG", md)

    def test_open_dialog_in_a_running_lage_and_closed_menu_in_the_menu_lage_are_findings(self):
        self.assertEqual(pl.lage_issues(self.lage(pause_end=4)), ["Dialog oder Menü offen (pause=4), die Lage sollte laufen"])
        self.assertEqual(pl.lage_issues(self.lage("menue", pause="open", pause_end=0)), ["Menü nicht offen (pause=0)"])
        self.assertEqual(pl.lage_issues(self.lage("szene", pause="any", pause_end=4)), [])

    def test_actions_that_did_nothing_are_a_finding(self):
        self.assertEqual(len(pl.lage_issues(self.lage("werkzeug", min_ok=30, ok=0, fail=64))), 1)
        self.assertEqual(pl.lage_issues(self.lage("werkzeug", min_ok=30, ok=200, fail=40)), [])

    def test_a_lage_without_expect_is_a_finding_not_a_pass(self):
        r = Report.result(None, "hof", 400)
        self.assertEqual(pl.lage_issues(r), ["Lage ohne Sollwerte (expect fehlt)"])

    def test_clean_run_has_no_findings_and_is_comparable(self):
        md, red, bad = pl.report([self.lage()], True, "", "Labor 9")
        self.assertEqual((red, bad), ([], []))
        self.assertIn("vergleichbar", md)
        self.assertNotIn("UNGÜLTIG", md)

    def test_header_counts_kinds_and_says_open_lagen_leave_a_gap(self):
        a = self.lage()
        a["kind"] = "näherung"
        md, _, bad = pl.report([a, self.lage("hof", place="farm"), {"name": "fest", "status": "offen", "kind": "offen", "note": "x"}], True, "", "Labor 9")
        self.assertIn("1 exakt, 1 Näherung, 1 offen", md)
        self.assertIn("unvollständig", md)
        self.assertEqual(bad, [])

    def test_swapping_during_the_run_makes_it_not_comparable(self):
        r = self.lage()
        r["host"]["swapout"] = 40
        md, _, _ = pl.report([r], True, "", "Labor 9")
        self.assertIn("NICHT VERGLEICHBAR", md)
        self.assertIn("Auslagerung während", md)


if __name__ == "__main__":
    unittest.main()
