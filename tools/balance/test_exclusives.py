import copy
import unittest

import exclusives
import mechanics
import run


class ExclusivesTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.spec = run.read(exclusives.HERE / "exclusives.json")
        cls.ctx = mechanics.load_base()

    def test_validation(self):
        exclusives.validate(self.spec, self.ctx["base"], self.ctx["world"])

        def relic(spec, key="umbra"):
            return next(r for r in spec["Relics"] if r["Key"] == key)

        def changed(mutate):
            bad = copy.deepcopy(self.spec)
            mutate(bad)
            return bad

        cases = {
            "extra key": lambda s: s.update(Debug=1),
            "zero trials": lambda s: s.update(Trials=0),
            "short cap": lambda s: s.update(Seconds=5),
            "unknown family": lambda s: s["Families"].append("set.none"),
            "duplicate family": lambda s: s["Families"].append("set.redwake"),
            "bad relic slot": lambda s: relic(s).update(Slot="shield"),
            "bad key": lambda s: relic(s).update(Key="Bad-Key"),
            "duplicate key": lambda s: relic(s, "marrow").update(Key="umbra"),
            "unknown boss": lambda s: relic(s).update(Boss="monster.none"),
            "bad asset": lambda s: relic(s).update(Asset="gear"),
            "attack over cap": lambda s: relic(s).update(Base=[201, 26, 280]),
            "negative hp": lambda s: relic(s).update(Base=[200, 26, -1]),
            "no affixes": lambda s: relic(s).update(Affixes=[]),
            "too many affixes": lambda s: relic(s).update(
                Affixes=["affix.deadly", "affix.authority", "affix.swift", "affix.precise"]),
            "affix wrong slot": lambda s: relic(s).update(Affixes=["affix.bulwark"]),
            "duplicate stat affix": lambda s: relic(s).update(Affixes=["affix.keen", "affix.butcher"]),
            "unknown affix": lambda s: relic(s).update(Affixes=["affix.none"]),
            "unknown effect": lambda s: relic(s).update(Effect="effect.none"),
            "four monsters": lambda s: s["Encounters"][0]["Monsters"].append(dict(s["Encounters"][0]["Monsters"][0])),
        }
        for name, mutate in cases.items():
            with self.subTest(name), self.assertRaises(ValueError):
                exclusives.validate(changed(mutate), self.ctx["base"], self.ctx["world"])

    def test_relic_items_and_affix_values(self):
        items = exclusives.relic_items(self.spec)
        self.assertEqual(len(items), 5)
        umbra = items["item.exclusive_umbra"]
        self.assertEqual((umbra["tier"], umbra["level_req"], umbra["slot"], umbra["attack_bonus"]), (10, 26, "weapon", 200))
        self.assertEqual(umbra["fixed_affixes"], ["affix.deadly", "affix.authority", "affix.swift"])
        self.assertEqual(umbra["unique_effect"]["id"], "effect.moon_haste")
        self.assertNotIn("set_id", umbra)
        owned = exclusives.owned_relics(self.spec, self.ctx["world"])
        values = {r["Key"]: [(a["id"], a["value"]) for a in owned[r["Key"]]["affixes"]] for r in self.spec["Relics"]}
        self.assertEqual(values["umbra"], [("affix.deadly", 21), ("affix.authority", 7), ("affix.swift", 4)])
        self.assertEqual(values["marrow"], [("affix.butcher", 48), ("affix.breaker", 11), ("affix.deadly", 21)])
        self.assertEqual(values["fen"], [("affix.moondraw", 21), ("affix.keen", 30), ("affix.deadly", 21)])
        self.assertEqual(values["crucible"], [("affix.butcher", 48), ("affix.deadly", 21), ("affix.breaker", 11)])
        self.assertEqual(values["rime"], [("affix.keen", 30), ("affix.leech", 7), ("affix.swift", 4)])

    def test_variants_and_state_swap(self):
        variants = exclusives.variants(self.spec)
        self.assertEqual([v["label"] for v in variants],
                         ["umbra:replace", "marrow:replace", "fen:replace", "crucible:replace", "crucible:second",
                          "rime:replace", "rime:second"])
        by_label = {v["label"]: v for v in variants}
        self.assertEqual((by_label["umbra:replace"]["slot"], by_label["umbra:replace"]["pieces"]), ("weapon", 8))
        self.assertEqual((by_label["crucible:replace"]["slot"], by_label["crucible:replace"]["pieces"]), ("ring_1", 8))
        self.assertEqual((by_label["crucible:second"]["slot"], by_label["crucible:second"]["pieces"]), ("ring_2", 9))
        self.assertEqual((by_label["rime:second"]["slot"], by_label["rime:second"]["pieces"]), ("bracelet_2", 9))

        state = dict(equipment=dict(weapon="set.w", ring_1="set.r1", ring_2="old.r2"), equipped="set.w", bag_capacity=5,
                     bag=[dict(id="set.w", item="i1"), dict(id="set.r1", item="i2"), dict(id="old.r2", item="i3")])
        owned = dict(id="mix.umbra", item="item.exclusive_umbra", affixes=[])
        out = exclusives.apply_variant(state, "weapon", owned)
        self.assertEqual((out["equipment"]["weapon"], out["equipped"]), ("mix.umbra", "mix.umbra"))
        self.assertNotIn("set.w", {item["id"] for item in out["bag"]})
        self.assertEqual(len(out["bag"]), 3)
        self.assertEqual(state["equipment"]["weapon"], "set.w")
        kept = exclusives.apply_variant(state, "ring_2", dict(owned, id="mix.crucible"))
        self.assertEqual(kept["equipment"]["ring_1"], "set.r1")
        self.assertEqual(kept["equipped"], "set.w")
        self.assertNotIn("old.r2", {item["id"] for item in kept["bag"]})
        with self.assertRaises(ValueError):
            exclusives.apply_variant(state, "helmet", owned)
        with self.assertRaises(ValueError):
            exclusives.apply_variant(state, "weapon", dict(owned, id="old.r2"))

    def test_analyze_pairs_variant_against_base(self):
        spec = copy.deepcopy(self.spec)
        spec["Families"] = ["set.redwake"]
        spec["Relics"] = [spec["Relics"][0]]
        spec["Encounters"] = [spec["Encounters"][0]]

        def row(profile, label, end, seconds, dps, hp):
            return dict(Profile=profile, Seed=1, Family="set.redwake", Encounter="强化怪群", Trial=0, Label=label,
                        Budget=1.0, End=end, Seconds=seconds, DPS=dps, HP=hp, Healed=0, Incoming=0, HitsTaken=1,
                        Triggers={}, TriggerDamage={}, Casts={}, Hits=1, Crits=0, Swings=0, Moonlights=0)

        raw = [
            row("auto", "base", "clear", 10.0, 100.0, 100.0),
            row("auto", "umbra:replace", "clear", 9.0, 111.0, 100.0),
            row("assisted", "base", "death", 5.0, 80.0, 0.0),
            row("assisted", "umbra:replace", "clear", 8.0, 90.0, 40.0),
            row("manual", "base", "clear", 10.0, 100.0, 100.0),
            row("manual", "umbra:replace", "clear", 10.0, 100.0, 100.0),
        ]
        result = exclusives.analyze(spec, raw)
        self.assertEqual(len(result), 1)
        overall = result[0]["overall"]
        self.assertEqual((overall["fights"], overall["both_win"], overall["rescued"], overall["lost"]), (3, 2, 1, 0))
        self.assertAlmostEqual(overall["hp_delta"]["mean"], 40.0 / 3)
        self.assertAlmostEqual(overall["dps_gain"]["p50"], 5.5)
        self.assertAlmostEqual(overall["time_saved"]["p50"], 5.0)
        self.assertEqual(result[0]["encounters"]["强化怪群"]["fights"], 3)
        self.assertEqual(result[0]["profiles"]["assisted"]["rescued"], 1)
        with self.assertRaises(ValueError):
            exclusives.analyze(spec, raw + raw[:1])
        with self.assertRaises(ValueError):
            exclusives.analyze(spec, [r for r in raw if r["Label"] == "base"])


if __name__ == "__main__":
    unittest.main()
