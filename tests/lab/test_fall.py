#!/usr/bin/env python3
"""Offline test for the check rules of tests/lab/fall.py and for tests/lab/matrix.py (no game, no lab).
Run: python3 -I tests/lab/test_fall.py"""
import csv, importlib.util, os, tempfile, unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent


def load(name):
    spec = importlib.util.spec_from_file_location(name, HERE / f"{name}.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


fall = load("fall")
matrix = load("matrix")


class Fehlerzeilen(unittest.TestCase):
    def test_new_error_lines_count_on_both_sides(self):
        self.assertEqual(fall.regel_fehler({"a": "TRACE ok\n", "b": "x ERROR y\n[MT] progress q failed: z\n"}),
                         ["b: neue Fehlerzeile: x ERROR y", "b: neue Fehlerzeile: [MT] progress q failed: z"])

    def test_same_game_line_in_both_logs_once_and_vanilla_ignored(self):
        neu = {"a": "ERROR [D0 | 1:27pm]  assets/gml/x.gml:5 -- boom\n[D0 | 1:27pm]  ERROR assets/gml/x.gml:5 -- boom\n"
                    "ERROR assets/gml/scripts/GameplaySystems/Fishing/Fish.gml:370 -- no fish\n"
                    "ERROR assets/gml/scripts/GameplaySystems/Fishing/Fish.gml:411 -- spawner wants a giant fish, no fish\n", "b": ""}
        self.assertEqual(fall.regel_fehler(neu), ["a: neue Fehlerzeile: ERROR [D0 | 1:27pm]  assets/gml/x.gml:5 -- boom"])

    def test_clean_logs_pass(self):
        self.assertEqual(fall.regel_fehler({"a": "INFO fine\n", "b": ""}), [])


class Szenenlaeufe(unittest.TestCase):
    def test_shared_scene_once_on_each_side(self):
        self.assertEqual(fall.regel_szene("gemeinsam_wartet", "a", {"a": 1, "b": 1}), [])
        self.assertEqual(fall.regel_szene("partnerin_sieht_zu", "b", {"a": 1, "b": 1}), [])

    def test_double_scene_of_the_joiner_is_red(self):
        self.assertEqual(fall.regel_szene("gemeinsam_wartet", "b", {"a": 1, "b": 2}),
                         ["b: Szene 2-mal gelaufen, erwartet 1"])

    def test_alone_scene_only_on_the_trigger_side(self):
        self.assertEqual(fall.regel_szene("allein_je_spieler", "a", {"a": 1, "b": 0}), [])
        self.assertEqual(fall.regel_szene("allein_je_spieler", "a", {"a": 1, "b": 1}),
                         ["b: Szene 1-mal gelaufen, erwartet 0"])

    def test_scene_that_never_ran_is_red(self):
        self.assertEqual(fall.regel_szene("gemeinsam_wartet", "a", {"a": 0, "b": 0}),
                         ["a: Szene 0-mal gelaufen, erwartet 1", "b: Szene 0-mal gelaufen, erwartet 1"])


class Warten(unittest.TestCase):
    def test_wait_with_a_way_out_inside_60_s_passes(self):
        self.assertEqual(fall.regel_warten([{"bis_ausweg": 21.0}]), [])

    def test_wait_without_way_out_is_red(self):
        self.assertEqual(fall.regel_warten([{"bis_ausweg": None, "dauer": 75.0}]),
                         ["Warten 75 s ohne Ausweg (Grenze 60 s)"])
        self.assertEqual(fall.regel_warten([{"bis_ausweg": 61.5}]), ["Ausweg erst nach 62 s (Grenze 60 s)"])


class Stand(unittest.TestCase):
    V = {"a": {"gold": 700, "renown": 52, "stage": "none", "done": False},
         "b": {"gold": 700, "renown": 52, "stage": "none", "done": False}}

    def test_shared_quest_gold_once(self):
        n = {"a": {"gold": 740, "renown": 52, "stage": "none", "done": True},
             "b": {"gold": 740, "renown": 52, "stage": "none", "done": True}}
        self.assertEqual(fall.regel_stand("gemeinsam", "a", self.V, n, gold=40), [])

    def test_gold_paid_twice_is_red(self):
        n = {"a": {"gold": 780, "renown": 52, "stage": "none", "done": True},
             "b": {"gold": 780, "renown": 52, "stage": "none", "done": True}}
        self.assertEqual(fall.regel_stand("gemeinsam", "a", self.V, n, gold=40),
                         ["a: Gold +80, erwartet +40", "b: Gold +80, erwartet +40"])

    def test_sides_disagree_on_stage(self):
        n = {"a": {"gold": 700, "renown": 52, "stage": 1, "done": False},
             "b": {"gold": 700, "renown": 52, "stage": 2, "done": False}}
        self.assertIn("Quest-Stand ungleich: a 1/False, b 2/False", fall.regel_stand("gemeinsam", "a", self.V, n, gold=0))

    def test_stage_skipped_is_red(self):
        n = {"a": {"gold": 700, "renown": 52, "stage": 2, "done": False},
             "b": {"gold": 700, "renown": 52, "stage": 2, "done": False}}
        self.assertEqual(fall.regel_stand("gemeinsam", "a", self.V, n, gold=0, etappe=1),
                         ["a: Etappe 2, erwartet 1", "b: Etappe 2, erwartet 1"])

    def test_renown_once_after_day_change(self):
        n = {s: dict(self.V[s], renown=72, done=True) for s in "ab"}
        self.assertEqual(fall.regel_stand("gemeinsam", "a", self.V, n, gold=0, ansehen=20), [])
        n2 = {s: dict(self.V[s], renown=92, done=True) for s in "ab"}
        self.assertEqual(fall.regel_stand("gemeinsam", "a", self.V, n2, gold=0, ansehen=20),
                         ["a: Ansehen +40, erwartet +20", "b: Ansehen +40, erwartet +20"])

    def test_every_renown_quest_ends_the_day(self):
        # renown is paid at the end of the day: without a day change "renown once" is never checked
        self.assertTrue(fall.braucht_tag("gemeinsam", 20))
        self.assertTrue(fall.braucht_tag("gemeinsam_zaehler", 0))
        self.assertFalse(fall.braucht_tag("gemeinsam", 0))
        self.assertFalse(fall.braucht_tag("persoenlich", 20))

    def test_day_change_presses_e_only_on_a_window(self):
        # e next to the bed with nothing open is "Sleep": a second night (probe 08.12.2026, cal +2 days)
        self.assertFalse(fall.taste_noetig({}, 0))
        self.assertTrue(fall.taste_noetig({"zz": True}, 0))
        self.assertTrue(fall.taste_noetig({"pw": "x"}, 0))
        self.assertTrue(fall.taste_noetig({}, 1))

    def test_personal_quest_only_for_the_actor(self):
        n = {"a": dict(self.V["a"], done=True), "b": dict(self.V["b"])}
        self.assertEqual(fall.regel_stand("persoenlich", "a", self.V, n, gold=0), [])
        n2 = {"a": dict(self.V["a"], done=True), "b": dict(self.V["b"], done=True)}
        self.assertEqual(fall.regel_stand("persoenlich", "a", self.V, n2, gold=0), ["b: persoenliche Quest auch hier erledigt"])


class Gegenstaende(unittest.TestCase):
    def test_bush_yields_once(self):
        self.assertEqual(fall.regel_ernte({"a": 3, "b": 0}, 3), [])
        self.assertEqual(fall.regel_ernte({"a": 3, "b": 3}, 3), ["Busch gab 6 Stueck, erwartet hoechstens 3"])

    def test_reward_items_for_both(self):
        self.assertEqual(fall.regel_belohnung({"a": 1, "b": 1}, 1, "gemeinsam", "a"), [])
        self.assertEqual(fall.regel_belohnung({"a": 1, "b": 2}, 1, "gemeinsam", "a"), ["b: Belohnung 2 Stueck, erwartet 1"])


class Absturz(unittest.TestCase):
    def test_new_crash_report_is_red(self):
        # march_two_hearts H (probe 08.12.2026): the host froze, the case only timed out as a lab failure
        self.assertEqual(fall.regel_absturz({"a": ["own-1.json", "own-1.log.txt"], "b": []}), ["a: Absturzbericht own-1.json"])
        self.assertEqual(fall.regel_absturz({"a": [], "b": []}), [])


class Beitritt(unittest.TestCase):
    def test_same_state_after_rejoin(self):
        s = {"gold": 740, "stage": "none", "done": True, "seen": True}
        self.assertEqual(fall.regel_beitritt({"a": s, "b": dict(s)}), [])
        self.assertEqual(fall.regel_beitritt({"a": s, "b": dict(s, done=False)}),
                         ["nach Wiederbeitritt ungleich: done a True, b False"])

    def test_personal_quest_may_differ_after_rejoin(self):
        # her own quest stays hers (probe 08.12.2026, F-probe-s37-2 was this false alarm); gold still has to match
        s = {"gold": 740, "stage": "none", "done": True}
        self.assertEqual(fall.regel_beitritt({"a": s, "b": dict(s, done=False)}, "persoenlich"), [])
        self.assertEqual(fall.regel_beitritt({"a": s, "b": dict(s, gold=0)}, "persoenlich"),
                         ["nach Wiederbeitritt ungleich: gold a 740, b 0"])


class Matrix(unittest.TestCase):
    def test_matrix_rows_and_packets(self):
        with tempfile.TemporaryDirectory() as d:
            inv = Path(d)
            (inv / "ergebnis").mkdir()
            with open(inv / "quests.csv", "w", newline="") as f:
                w = csv.writer(f)
                w.writerow(["id", "art", "klasse_e15"])
                w.writerows([["q1", "story", "gemeinsam"], ["f1", "fetch", "gemeinsam"], ["c1", "crown", "gemeinsam_zaehler"]])
            with open(inv / "szenen.csv", "w", newline="") as f:
                w = csv.writer(f)
                w.writerow(["id", "datei", "art", "ausloeser", "klasse_e15", "quest_bereich", "quest_start", "quest_fortschritt"])
                w.writerows([["s1", "story_events/s1.mist", "story", "gespraech", "gemeinsam_wartet", "", "", ""],
                             ["h1", "heart_events/h1.mist", "herz", "gespraech", "partnerin_sieht_zu", "", "", ""]])
            with open(inv / "ergebnis" / "paket-a1.csv", "w", newline="") as f:
                w = csv.writer(f)
                w.writerow(matrix.ERGEBNIS_KOPF)
                w.writerow(["s:s1", "H", "gruen", "", "2026-12-08T20:00"])
                w.writerow(["s:s1", "J", "rot", "F-paket-a1-1", "2026-12-08T20:05"])
            rows = matrix.zeilen(inv)
            self.assertEqual([r["key"] for r in rows], ["q:q1", "q:f1", "q:c1", "s:s1", "s:h1"])
            pk = {r["key"]: r["paket"] for r in rows}
            self.assertEqual(pk, {"q:q1": "paket-a1", "q:f1": "paket-b1", "q:c1": "paket-b3", "s:s1": "paket-a1", "s:h1": "paket-c1"})
            m = {r["key"]: r for r in matrix.mit_ergebnis(rows, inv)}
            self.assertEqual((m["s:s1"]["H"], m["s:s1"]["J"], m["s:s1"]["B"]), ("gruen", "rot:F-paket-a1-1", ""))
            self.assertEqual(matrix.leere_zellen(m.values()), 18)


class ReviewS37(unittest.TestCase):
    """Rules added after the two reviews of 09.12.2026 (test first: red before fall.py changed)."""

    def test_heart_scene_flag_only_for_the_trigger_side(self):
        # E15(b) and S27: values and flags of the 2, 4, 6 heart scenes and dates change only for the one who triggers
        self.assertEqual(fall.merker_soll("ryis_two_hearts", "partnerin_sieht_zu", "a"), {"a": True, "b": False})
        self.assertEqual(fall.merker_soll("inn_meal_date", "partnerin_sieht_zu", "b"), {"a": False, "b": True})
        self.assertEqual(fall.merker_soll("ryis_eight_hearts", "partnerin_sieht_zu", "a"), {"a": True, "b": True})
        self.assertEqual(fall.merker_soll("crafting_tutorial", "gemeinsam_wartet", "a"), {"a": True, "b": True})
        self.assertEqual(fall.merker_soll("x", "allein_je_spieler", "b"), {"a": False, "b": True})
        # S27: shooting_star_*, tutorials and harvest_festival_dance keep a shared flag although each plays alone; the
        # partner gets it with the day's sync (probe 09.12.2026, shooting_star_solo B): not checked on her side
        self.assertEqual(fall.merker_soll("shooting_star_solo", "allein_je_spieler", "a"), {"a": True, "b": None})
        self.assertEqual(fall.herz_npc("march_two_hearts"), "march")
        self.assertIsNone(fall.herz_npc("march_ten_hearts"))

    def test_watcher_hearts_stay(self):
        self.assertEqual(fall.regel_herzen("a", {"a": 100, "b": 50}, {"a": 150, "b": 50}), [])
        self.assertEqual(fall.regel_herzen("a", {"a": 100, "b": 50}, {"a": 150, "b": 80}), ["b: Herzpunkte 50 -> 80, Zuschauerin bleibt gleich"])

    def test_plan_traps_are_not_applicable(self):
        self.assertTrue(fall.sperre({"id": "farm_introduction", "art": "story", "ausloeser": "ausloeser_objekt"}))
        self.assertTrue(fall.sperre({"id": "prologue", "art": "story", "ausloeser": "code_run"}))
        self.assertTrue(fall.sperre({"id": "cutscene_basement", "art": "debug", "ausloeser": "code_objekt"}))
        self.assertFalse(fall.sperre({"id": "crafting_tutorial", "art": "spiel", "ausloeser": "gespraech"}))

    def test_room_from_game_data(self):
        self.assertEqual(fall.raum("destroy_vines_eastern_road", ""), "eastern_road")  # trigger object obj_eastern_road_*
        # drops and removed objects name where the scene's effect lands, not where it plays: goto water_seal crashed the
        # joiner (enter_dungeon.gml:25, probe 09.12.2026), the seal scene plays where it is requested
        self.assertEqual(fall.raum("break_water_seal", ""), "")
        self.assertEqual(fall.raum("x", "beach"), "beach")
        self.assertEqual(fall.raum("crafting_tutorial", ""), "")

    def test_stand_next_to_a_trigger_object(self):
        # probe 09.12.2026: from the room's entry Ari cannot pathfind to destroy_vines_ari (Std.gml:403), a player burns the vines
        # standing below the fire trigger (obj_eastern_road_thorny_steps: 1016, 160, scale 114 x 60)
        self.assertEqual(fall.ausloeser_platz("destroy_vines_eastern_road"), (1073, 236))
        self.assertIsNone(fall.ausloeser_platz("narrows_secret"))  # size from the sprite at run time: not known offline

    def test_throw_at_start_is_sorted(self):
        bt = "runtime error: Unexpected NpcId: destroy_vines_ari\\nVM backtrace:\\n 0: assets/gml/scripts/GameplaySystems/Mist/Std.gml:43\\n"
        run = " 5: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:580\\n 20: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:93\\n"
        self.assertEqual(fall.wurf(bt + run, {"destroy_vines_ari"})[0], "offen")  # waypoint of another room: the harness chose the room
        # the mod only started the scene (MpIntro.gml:93 passes run_scene through); the throw is in the scene's own steps
        self.assertEqual(fall.wurf((bt + run).replace("destroy_vines_ari", "ryis"), set())[0], "offen")
        hook = bt.replace("destroy_vines_ari", "ryis") + " 1: assets/gml/scripts/mistria_together_multiplayer/MpNpc.gml:12\\n" + run
        self.assertEqual(fall.wurf(hook, set())[0], "rot")  # a mod frame between the throw and the scene interpreter: a finding
        self.assertEqual(fall.wurf("runtime error: x\\n 0: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:40\\n", set())[0], "rot")

    def test_vanilla_line_with_a_mod_frame_counts(self):
        neu = {"a": "ERROR Std.gml:403 -- no path; 3: assets/gml/scripts/mistria_together_multiplayer/MpNpc.gml:12\n", "b": ""}
        self.assertEqual(len(fall.regel_fehler(neu)), 1)
        ok = {"a": "ERROR Std.gml:403 -- no path; 5: GameplaySystems/Mist/MistRuntime.gml:580; 9: mistria_together_multiplayer/MpIntro.gml:93\n", "b": ""}
        self.assertEqual(fall.regel_fehler(ok), [])

    def test_tick_report_of_the_mod_is_red(self):
        slow = "INFO [mistria_together] diag tick: frame avg 17.6 ms/5 s (usual 16.7), max 200.7 ms; tick avg 4002 us, max 195216 us; top f_all 9953/195932 us, t_tick 28280/195025 us"
        self.assertEqual(fall.regel_tick({"a": slow + "\n", "b": "diag hitch: x\n"}), ["a: Tick ueber der Grenze des Mods: " + slow[slow.index("diag"):]])

    def test_tick_report_without_a_slow_mod_job_passes(self):
        # MX1 (c) 09.12.2026: tick max 416 ms while every job of the mod stayed near 1 ms (a stall outside the mod's work)
        stall = "diag tick: frame avg 18.4 ms/5 s (usual 16.7), max 427.5 ms; tick avg 6352 us, max 416470 us; top f_all 294/1263 us, t_tick 350/1086 us"
        self.assertEqual(fall.regel_tick({"a": stall, "b": ""}), [])

    def test_personal_quest_done_and_paid_once(self):
        v = {"a": {"gold": 100, "renown": 0, "stage": "none", "done": False}, "b": {"gold": 100, "renown": 0, "stage": "none", "done": False}}
        n = {"a": dict(v["a"], gold=150), "b": dict(v["b"], gold=150)}
        self.assertEqual(fall.regel_stand("persoenlich", "a", v, n, gold=50), ["a: persoenliche Quest nicht erledigt"])
        n["a"]["done"] = True
        self.assertEqual(fall.regel_stand("persoenlich", "a", v, n, gold=50), [])
        n["a"]["gold"] = n["b"]["gold"] = 200
        self.assertEqual(len(fall.regel_stand("persoenlich", "a", v, n, gold=50)), 2)

    def test_gold_with_a_gold_requirement_once(self):
        v = {s: {"gold": 1000, "renown": 0, "stage": "none", "done": False} for s in "ab"}
        n = {s: dict(v[s], gold=1000 + 300 - 500, done=True) for s in "ab"}
        self.assertEqual(fall.regel_stand("gemeinsam", "a", v, n, gold=(300, 300 - 500)), [])
        n2 = {s: dict(v[s], gold=1000 + 600, done=True) for s in "ab"}
        self.assertEqual(len(fall.regel_stand("gemeinsam", "a", v, n2, gold=(300, 300 - 500))), 2)

    def test_newest_result_wins_in_the_matrix(self):
        with tempfile.TemporaryDirectory() as d:
            inv = Path(d)
            (inv / "ergebnis").mkdir()
            for name, e, z in (("paket-c1", "gruen", "2026-12-10T10:00"), ("probe-s37", "rot", "2026-12-09T03:00")):
                with open(inv / "ergebnis" / f"{name}.csv", "w", newline="") as f:
                    w = csv.writer(f)
                    w.writerow(matrix.ERGEBNIS_KOPF)
                    w.writerow(["s:h1", "H", e, "", z])
            m = matrix.mit_ergebnis([{"key": "s:h1"}], inv)
            self.assertEqual(m[0]["H"], "gruen")


if __name__ == "__main__":
    unittest.main(verbosity=1)
