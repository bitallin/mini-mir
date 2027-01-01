import unittest

import economy
import players
import run


class EconomyTests(unittest.TestCase):
    def test_valid_upgrade(self):
        options = run.read(players.HERE/"economy.json")
        win = dict(Name="", End="clear", Seconds=10, HP=40, EHP=100, Healed=0,
                   Incoming=60, DPS=50, Budget=10)
        dead = dict(win, End="death", Seconds=1, HP=0)
        fights = [dict(Encounter=mode, Before=win, After=win)
                  for mode in ("pack", "boss") for _ in range(3)]
        self.assertFalse(economy.judge(fights, options)["effective"])
        fights[0]["After"] = dict(win, Seconds=8)
        self.assertFalse(economy.judge(fights, options)["effective"])
        fights[1]["After"] = dict(win, Seconds=8)
        self.assertTrue(economy.judge(fights, options)["effective"])
        fights[3]["After"] = dead
        self.assertFalse(economy.judge(fights, options)["effective"])
        fights[3].update(Before=dead, After=win)
        self.assertTrue(economy.judge(fights, options)["effective"])

    def test_threshold_counts_exact_boundary(self):
        options = run.read(players.HERE/"economy.json")
        win = dict(Name="", End="clear", Seconds=23.0, HP=100, EHP=100, Healed=0,
                   Incoming=0, DPS=50, Budget=10)
        fights = [dict(Encounter=mode, Before=win, After=win)
                  for mode in ("pack", "boss") for _ in range(3)]
        # 23.00s -> 21.85s is exactly 5%, yet float division lands just below 5.
        self.assertLess(100*(1-21.85/23.0), 5)
        for i in (0, 1, 3, 4):
            fights[i]["After"] = dict(win, Seconds=21.85)
        result = economy.judge(fights, options)
        self.assertTrue(result["effective"])
        self.assertEqual(result["gains"], ["pack", "boss"])
        for i in range(6):
            fights[i]["After"] = dict(win, Seconds=21.9)
        self.assertFalse(economy.judge(fights, options)["effective"])

    def test_dry_spell_includes_censored_tail(self):
        self.assertEqual(economy.gaps(10, 100, [20, 40], 15),
                         dict(longest=60, start=40, finish=100, dry=50, first=10, tail=60))
        self.assertEqual(economy.gaps(0, 30, [], 10), dict(longest=30, start=0, finish=30, dry=20, first=None, tail=30))
        self.assertIsNone(economy.band([])["p90"])

    def test_distinct_sets_and_slot_requirements(self):
        defs = {"ring": {"set_id": "a"}, "boots": {"set_id": "a"}}
        goal = dict(family="a", pieces=2)
        self.assertFalse(economy.matches(goal, ["ring", "ring"], None, defs))
        self.assertTrue(economy.matches(goal, ["ring", "boots"], None, defs))
        goal = dict(gear={"ring_1": "ring", "ring_2": "ring"})
        self.assertFalse(economy.matches(goal, ["ring"], None, defs))
        self.assertFalse(economy.matches(goal, [], {"ring_1": "ring"}, defs))

    def test_server_ledger(self):
        scenario = run.read(players.HERE/"embermoon.json")
        world, maps = run.compile_input(scenario, world=True)
        cfg = run.read(players.HERE/"players.json")
        cfg.update(Maps=maps+[cfg["Home"]], Seed=scenario["seed"], Runs=1, Profiles=cfg["Profiles"][:1])
        lab = run.read(players.HERE/"builds.json")
        opts = dict(run.read(players.HERE/"economy.json"), Trials=1, ExtraMinutes=1)
        original = players.execute(world, cfg)[0]
        economy.prepare(world, cfg, lab, opts)
        samples = players.execute(world, cfg)
        self.assertEqual(samples[0]["Seconds"], original["Seconds"]+60)
        for key in ("StorySeconds", "LevelSeconds", "CoreSeconds"):
            self.assertEqual(samples[0][key], original[key])
        result = economy.report(world, cfg, lab, opts, samples)
        row = result["rows"][0]
        self.assertGreater(result["fights"], 0)
        self.assertEqual(result["fights"], len(row["swaps"])*4)
        self.assertEqual(sum("pickup" in d for d in row["drops"].values()),
                         sum(s["picked"] for s in row["stages"].values()))
        self.assertTrue(all(s["effective"] == 0 and s["gap"] == 0
                            for s in economy.paired(result, result)["all"]))
