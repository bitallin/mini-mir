import copy
import unittest

import reforge
import run


class ReforgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.scenario, cls.design, cls.cfg, cls.rules = [
            run.read(reforge.HERE/(key+".json")) for key in ("embermoon", "reforge", "players", "gates")]
        cls.world, cls.maps = run.compile_input(cls.scenario, world=True)

    def test_isolation_and_economy(self):
        original = copy.deepcopy(self.world)
        candidate = reforge.apply(self.world, self.scenario, self.design)
        self.assertEqual(original, self.world)
        self.assertNotEqual(candidate["content_version"], original["content_version"])
        for key in set(self.world["growth"]) - set(self.maps) - {self.cfg["Home"]}:
            self.assertEqual(candidate["growth"][key], self.world["growth"][key])
        for key in self.maps + [self.cfg["Home"]]:
            g = candidate["growth"][key]
            self.assertEqual(g["player"]["xp_to_next"], self.design["xp_to_next"])
            self.assertEqual(g["items"]["item.voidfang_glaive"]["defense_bonus"], 6)
            self.assertLessEqual(g["enhance"]["costs"][0]["gold"], 3*g["salvage"]["common"]["gold"])
            for mid, reward in g["monsters"].items():
                self.assertLessEqual(sum(d["weight"] for d in reward["drops"]), 100)
                if self.world["combat"][key]["monsters"][mid].get("boss"):
                    self.assertEqual(reward, original["growth"][key]["monsters"][mid])
        self.assertIn("item.moonward_bracer", reforge.builds.sources(candidate, self.cfg["Home"]))

    def test_reject_bad_design(self):
        for patch in ({"xp_to_next": [1]}, {"weapon_percent": [120]*5},
                      {"drop_weights": {"monster.ash_hound": {"item.cryptbone_blade": 100}}},
                      {"drop_weights": {"monster.typo": {"item.cryptbone_blade": 10}}}):
            with self.subTest(patch=patch), self.assertRaises(ValueError):
                reforge.apply(self.world, self.scenario, dict(self.design, **patch))

    def test_bounded_feedback(self):
        band = dict(n=1, median=3600)
        sample = dict(runs=2, profiles={"auto": {"LevelSeconds": band}})
        self.assertIsNone(reforge.calibrate(self.design, sample, self.cfg, self.rules))
        band["n"] = 2
        updated = reforge.calibrate(self.design, sample, self.cfg, self.rules)["xp_to_next"]
        self.assertEqual(updated[:2], self.design["xp_to_next"][:2])
        self.assertEqual(updated, sorted(set(updated)))
        self.assertLessEqual(max(updated), 1000000)
        self.assertLessEqual(updated[2], 1.2*self.design["xp_to_next"][2])
        band["median"] = 20*3600
        self.assertIsNone(reforge.calibrate(self.design, sample, self.cfg, self.rules))

    def test_release_requires_complete_pairs_and_inventory_space(self):
        metrics = dict(n=36, complete=36, runs=12, level=20, core=50, ratio=1.7, pairs=12,
                       profiles={"auto": {"LevelSeconds": {"n": 12}}}, goals=[{"worn": {"n": 36}}],
                       budgetError=10, missing=[], moon={"n": 36}, firstEnhance={"n": 36, "p90": 180},
                       noGain=10, dry=20, full=0, saturated=0)
        checks = reforge.evaluate(metrics, self.cfg, self.rules, 3)
        self.assertTrue(all(row["status"] == "通过" for row in checks))
        metrics.update(saturated=1, pairs=10)
        checks = reforge.evaluate(metrics, self.cfg, self.rules, 3)
        self.assertEqual(sum(row["status"] == "不足" for row in checks), 1)
        self.assertEqual(sum(row["status"] == "未达标" for row in checks), 1)
