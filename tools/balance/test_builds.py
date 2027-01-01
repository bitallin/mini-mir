import unittest

import builds
import players
import run


class BuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        scenario = run.read(players.HERE / "embermoon.json")
        cls.world, maps = run.compile_input(scenario, world=True)
        cfg = run.read(players.HERE / "players.json")
        cls.cfg = dict(cfg, Maps=maps + [cfg["Home"]], Seed=scenario["seed"], Runs=1)
        cls.lab = run.read(players.HERE / "builds.json")

    def test_config(self):
        stages = builds.prepare(self.world, self.cfg.copy(), self.lab)
        self.assertEqual(len(stages), 6)
        sources = builds.sources(self.world, self.cfg["Home"])
        self.assertIn("map.crown_sanctum", sources["item.crown_moonspine"])
        for stage in stages:
            self.assertTrue(all(v["Level"] <= stage["Level"] for v in stage["Variants"]))
        self.assertEqual(len(next(v for v in stages[-1]["Variants"] if v["Name"] == "守月套装")["Missing"]), 3)
        for patch in ({"Allocations": {"a": {"attack": 1}, "b": {"attack": 2}}},
                      {"Builds": {"bad": {"helmet": "item.moonward_boots"}}},
                      {"Prices": {}}, {"Stages": self.lab["Stages"] * 2}):
            with self.assertRaises(ValueError):
                builds.prepare(self.world, self.cfg.copy(), {**self.lab, **patch})

    def test_deaths_are_not_faster_clears(self):
        win = dict(Name="test", End="clear", Seconds=10, HP=50, Healed=0, Incoming=50, EHP=100, DPS=100, Budget=1)
        dead = dict(win, End="death", Seconds=2)
        result = builds.compare([(win, dead), (win, dict(win, Seconds=7))])
        self.assertEqual((result["winDelta"], result["both"], result["ttk"]), (-50, 1, 3))
        self.assertIsNone(builds.compare([(dead, win)])["ttk"])

    def test_replay(self):
        cfg = self.cfg.copy()
        lab = dict(self.lab, Stages=self.lab["Stages"][:1], Rolls=8, Probes={"max_hp": 120})
        stages = builds.prepare(self.world, cfg, lab)
        saved = builds.checkpoint_data(self.world, cfg, players.execute(self.world, cfg))
        with self.assertRaises(ValueError):
            builds.simulate(self.world, cfg, lab, stages, dict(saved, content="stale"))
        raw = builds.simulate(self.world, cfg, lab, stages, saved)
        self.assertEqual(len(raw["pairs"]), 6)
        stages[0]["Variants"][1:] = reversed(stages[0]["Variants"][1:])
        replay = builds.simulate(self.world, cfg, lab, stages, saved, parallel=1)
        for row in replay["pairs"]:
            row["Results"][1:] = reversed(row["Results"][1:])
        self.assertEqual(raw, replay)
        for row in raw["pairs"]:
            base, hp = row["Results"][:2]
            self.assertEqual(hp["Applied"], {"max_hp": 120})
            self.assertGreater(hp["EHP"], base["EHP"])
            self.assertAlmostEqual(hp["Budget"] - base["Budget"], 12)
            self.assertGreater(base["DPS"], 0)
