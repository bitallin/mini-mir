import unittest
from collections import Counter

import builds
import economy
import legacy
import run


class LegacyTests(unittest.TestCase):
    def test_content_and_exclusivity(self):
        spec = run.read(legacy.HERE/"legacy.json")
        baseline, natural, exchange = legacy.scenarios(spec, 3, 1)
        self.assertIs(natural[1], exchange[1])
        _, world, _, cfg, lab, opts = exchange
        economy.prepare(world, cfg, lab, opts)
        builds.prepare(world, cfg, lab)
        items = world["growth"][cfg["Home"]]["items"]
        original = baseline[1]["growth"][cfg["Home"]]["items"]
        new = items.keys() - original.keys()
        self.assertEqual(len(new), 32)
        sources = Counter()
        for m in cfg["Maps"]:
            for mid, reward in world["growth"][m]["monsters"].items():
                prior = baseline[1]["growth"][m]["monsters"][mid]
                if world["combat"][m]["monsters"][mid].get("boss"):
                    self.assertEqual(sum(d["weight"] for d in reward["drops"]),
                                     sum(d["weight"] for d in prior["drops"]))
                sources.update(d["item"] for d in reward["drops"] if d["item"] in new)
        self.assertEqual(sources, Counter(new))
        for p in cfg["Legacy"]["Plans"]:
            gear = [items[part["Item"]] for part in p["Gear"]]
            self.assertEqual([g["level_req"] for g in gear], list(range(18, 27)))
            growth = world["growth"][cfg["Home"]]
            for g in gear:
                self.assertEqual(g["set_id"], p["Set"])
                stats = {growth["affixes"][i]["stat"] for i in g["affix_pool"]
                         if growth["affixes"][i]["min_tier"] <= g["tier"]}
                self.assertGreaterEqual(len(stats), growth["affix_counts"][g["rarity"]])
        for key in world["growth"].keys() - set(cfg["Maps"]):
            self.assertEqual(world["growth"][key], baseline[1]["growth"][key])

    def test_reject_invalid_exchange(self):
        spec = run.read(legacy.HERE/"legacy.json")
        spec["Exchange"]["Moon"] = -1
        with self.assertRaises(ValueError):
            legacy.expand({}, spec)

    def test_exchange_is_not_loot(self):
        event = dict(Kind="exchange", At=30, Level=1, Map="m", Instance="b", Item="x",
                     Drop="exchange/b", Gold=420, Moon=18)
        sample = dict(Economy=dict(Events=[event]), Equipment={"weapon": "w"}, Profile="auto",
                      Stop="complete", Seconds=90, Kills=0, Salvaged=0, CoreSeconds=0, Seed=1)
        growth = dict(items={"x": dict(level_req=1), "w": dict(level_req=1)}, player={"starter_item": "w"})
        goals = {"核心装备": dict(gear={"belt": "x"})}
        r = economy.journey(sample, growth, goals, [1], dict(DrySeconds=10))
        self.assertEqual(r["builds"]["核心装备"]["ready"], 30)
        self.assertEqual(r["stages"][1]["exchangeGold"], 420)
        self.assertEqual(r["stages"][1]["exchangeMoon"], 18)
        self.assertEqual(r["stages"][1]["picked"], 0)
        self.assertFalse(economy.describe([r], goals, [1], 10)["items"])

    def test_gap_boundaries(self):
        row = dict(stages={1: dict(seconds=100), 18: dict(seconds=600), 26: dict(seconds=60)},
                   swaps=[dict(stage=s, level=s, at=t, exchange=False, effective=True)
                          for s, t in [(1, 100), (18, 220), (26, 700)]],
                   end=760, drops={}, family=None, builds={}, profile="auto", seed=1, stop="complete")
        observed = legacy.observe(row, {}, 180)
        self.assertEqual((observed["gains"], observed["longest"], observed["capGains"]), (1, 8, 1))
        self.assertEqual(legacy.aggregate([observed])["rate"], 6)
        observed["stop"] = "stalled"
        self.assertIsNone(legacy.aggregate([observed])["rate"])

    def test_compare_pairs_by_identity(self):
        row = dict(profile="auto", seed=42, family="a", stop="complete", gains=2, longest=35, retained=False)
        arms = dict(exchange=dict(rows=[dict(row, gains=3, retained=True)]),
                    natural=dict(rows=[row]), anchor=dict(rows=[dict(row, family=None)]))
        pair, = legacy.compare(arms)
        self.assertTrue(pair["rescued"])
        self.assertEqual(pair["recipeDelta"], 1)
        arms["natural"]["rows"][0]["family"] = "b"
        with self.assertRaises(ValueError):
            legacy.compare(arms)

    def test_no_promotion_with_censored_player(self):
        spec = run.read(legacy.HERE/"legacy.json")
        a = dict(summary=legacy.aggregate([dict(stop="stalled")]), checks=[], supply=[])
        self.assertTrue(all(c["status"] == "不足" for c in legacy.assess({"exchange": a}, spec, [])))
