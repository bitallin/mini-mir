import unittest

import players
import run


class VirtualPlayerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cfg = run.read(players.HERE / "players.json")
        scenario = run.read(players.HERE / "embermoon.json")
        cls.world, maps = run.compile_input(scenario, world=True)
        cls.cfg = dict(cfg, Maps=maps + [cfg["Home"]], Seed=scenario["seed"], Runs=1)

    def test_route_and_inputs(self):
        players.validate_world(self.cfg, self.world)
        for patch in ({"Profiles": []}, {"Quickbar": ["skill.night_instinct"]},
                      {"Destinations": []}, {"Runs": 0}, {"StallMinutes": 0}):
            with self.subTest(patch=patch), self.assertRaises(ValueError):
                players.validate_world({**self.cfg, **patch}, self.world)

    def test_fixed_seed_campaign(self):
        rows = players.execute(self.world, self.cfg)
        self.assertEqual(rows, players.execute(self.world, self.cfg, parallel=1))
        for row in rows:
            with self.subTest(profile=row["Profile"]):
                self.assertEqual(row["Stop"], "complete")
                self.assertEqual(row["Quests"], len(self.cfg["Destinations"]))
                self.assertEqual(row["Level"], self.world["growth"][self.cfg["Home"]]["player"]["max_level"])
                self.assertGreater(row["Bosses"], 0)
                self.assertGreater(row["Pickups"], 0)
                self.assertGreater(row["Salvaged"], 0)
                self.assertGreater(row["Changes"], 0)
                self.assertTrue(row["Casts"])
                self.assertGreater(row["Transfers"], 2 * row["Quests"])
                self.assertEqual(row["Deaths"], len(row["DeathLocations"] or []))
                self.assertEqual(row["Kills"], sum(row["Killed"].values()))
                self.assertEqual(row["Kills"], sum(v["Kills"] for v in row["Areas"].values()))
                self.assertAlmostEqual(row["Seconds"], sum(v["Ticks"] for v in row["Areas"].values())
                                       * row["TickSeconds"])
                self.assertEqual(row["Inputs"].get("auto", 0) == 0, row["Profile"] == "manual")
                defs = self.world["growth"][self.cfg["Home"]]["items"]
                worn = set(row["CoreEquipment"].values())
                self.assertGreaterEqual(defs[row["CoreEquipment"]["weapon"]]["tier"],
                                        self.cfg["Core"]["WeaponTier"])
                self.assertTrue(any(sum(defs[k].get("set_id") == family for k in worn)
                                    >= self.cfg["Core"]["SetPieces"]
                                    for family in self.world["growth"][self.cfg["Home"]]["sets"]))

    def test_short_horizon_is_not_a_fast_completion(self):
        rows = players.execute(self.world, dict(self.cfg, LimitMinutes=1))
        self.assertTrue(all(r["Stop"] == "limit" and r["Seconds"] == 60 for r in rows))
        stats = players.summarize(rows)
        self.assertEqual(stats["paired"]["LevelSeconds"]["n"], 0)
        self.assertIsNone(stats["profiles"]["manual"]["StorySeconds"]["median"])

    def test_pair_by_seed_ignore_incomplete(self):
        def sample(seed, policy, seconds):
            return dict(Profile=policy, Seed=seed, Stop="limit", LevelSeconds=seconds,
                        CoreSeconds=0, StorySeconds=0, FirstPickupSeconds=1, Kills=2, Changes=0,
                        Potions=0, Deaths=0)
        stats = players.summarize([sample(1, "manual", 10), sample(2, "auto", 12),
                                   sample(1, "auto", 18), sample(2, "manual", 0)])
        self.assertEqual(stats["paired"]["LevelSeconds"]["median"], 1.8)
        self.assertEqual(stats["paired"]["LevelSeconds"]["n"], 1)
