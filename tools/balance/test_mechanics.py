import copy
import unittest

import mechanics
import run


def fight(end="clear", seconds=10.0, dps=100.0, hp=100.0, pursuits=0, pursuit_damage=0):
    return dict(End=end, Seconds=seconds, DPS=dps, HP=hp if end == "clear" else 0.0, Healed=0, Incoming=0,
                Pursuits=pursuits, PursuitDamage=pursuit_damage, Crits=1, Hits=4, Swings=1, Moonlights=0,
                Casts={"skill.a": 2})


class MechanicsTests(unittest.TestCase):
    def setUp(self):
        self.spec = run.read(mechanics.HERE/"mechanics.json")
        self.base = run.read(mechanics.HERE/"legacy.json")
        monsters = {}
        for enc in self.spec["Encounters"]:
            monsters.setdefault(enc["Map"], set()).update(m["Monster"] for m in enc["Monsters"])
        self.world = dict(atlas=dict(maps=set(monsters)),
                          combat={k: dict(monsters={m: {} for m in v}) for k, v in monsters.items()})

    def test_config_validation(self):
        mechanics.validate(self.spec, self.base, self.world)

        def changed(mutate):
            bad = copy.deepcopy(self.spec)
            mutate(bad)
            return bad

        cases = {
            "extra key": lambda s: s.update(Debug=1),
            "unknown family": lambda s: s.update(Family="set.none"),
            "wrong effect": lambda s: s["Effect"].update(effect="ember_echo"),
            "too few crits": lambda s: s["Effect"]["effect_params"].update(crits=1),
            "window too short": lambda s: s["Effect"]["effect_params"].update(window_ticks=9),
            "percent too high": lambda s: s["Effect"]["effect_params"].update(percent=301),
            "non integer percent": lambda s: s["Effect"]["effect_params"].update(percent=120.5),
            "missing param": lambda s: s["Effect"]["effect_params"].pop("window_ticks"),
            "piece threshold": lambda s: s["Effect"].update(pieces=0),
            "zero trials": lambda s: s.update(Trials=0),
            "short fight cap": lambda s: s.update(Seconds=5),
            "duplicate encounter": lambda s: s["Encounters"][1].update(Name=s["Encounters"][0]["Name"]),
            "unknown map": lambda s: s["Encounters"][0].update(Map="map.missing"),
            "four monsters": lambda s: s["Encounters"][0]["Monsters"].append(dict(s["Encounters"][0]["Monsters"][0])),
            "zero hp": lambda s: s["Encounters"][0]["Monsters"][0].update(HP=0),
            "unknown monster": lambda s: s["Encounters"][0]["Monsters"][0].update(Monster="monster.none"),
            "extra monster key": lambda s: s["Encounters"][0]["Monsters"][0].update(Level=1),
        }
        for name, mutate in cases.items():
            with self.subTest(name), self.assertRaises(ValueError):
                mechanics.validate(changed(mutate), self.base, self.world)

    def test_toggle_changes_only_the_effect(self):
        maps, on, off = mechanics.build_worlds(self.spec)
        self.assertEqual(len(maps), 20)
        self.assertNotEqual(on["content_version"], off["content_version"])
        home = run.read(mechanics.HERE/"players.json")["Home"]
        family = self.spec["Family"]
        pieces = self.spec["Effect"]["pieces"]
        before = next(b for b in off["growth"][home]["sets"][family]["bonuses"] if b["pieces"] == pieces)
        after = next(b for b in on["growth"][home]["sets"][family]["bonuses"] if b["pieces"] == pieces)
        self.assertNotIn("effect", before)
        self.assertEqual(after["effect"], "crit_pursuit")
        self.assertEqual(after["effect_params"], self.spec["Effect"]["effect_params"])
        self.assertEqual(after["bonuses"], before["bonuses"])

    def test_paired_and_summary(self):
        keys = [("auto", 1, "set.redwake", "E", 0), ("manual", 2, "set.redwake", "E", 0)]

        def arm(on):
            rows = []
            for profile, seed, family, enc, trial in keys:
                if on:
                    f = fight("clear", 8.0, 90.0, 40.0) if profile == "manual" else fight("clear", 9.0, 111.0, 100.0, 1, 50)
                else:
                    f = fight("death", 5.0, 80.0, 0.0) if profile == "manual" else fight("clear", 10.0, 100.0)
                rows.append(dict(Profile=profile, Seed=seed, Family=family, Encounter=enc, Trial=trial, Budget=10.0, **f))
            return rows

        off_raw, on_raw = arm(False), arm(True)
        pairs = mechanics.paired(mechanics.index(on_raw), mechanics.index(off_raw))
        summary = mechanics.summarize(pairs, ["auto", "manual"])["E"]
        self.assertEqual((summary["fights"], summary["both_win"], summary["rescued"], summary["lost"]), (2, 1, 1, 0))
        self.assertAlmostEqual(summary["time_saved"]["p50"], 10.0)
        self.assertAlmostEqual(summary["dps_gain"]["p50"], 11.0)
        self.assertAlmostEqual(summary["hp_delta"]["mean"], 20.0)
        self.assertEqual((summary["off"]["wins"], summary["on"]["wins"]), (1, 2))
        self.assertAlmostEqual(summary["on"]["hp"]["p50"], 70.0)
        self.assertAlmostEqual(summary["on"]["pursuit_share"], 100 * 50 / (111 * 9 + 90 * 8))
        self.assertEqual(summary["profiles"]["auto"]["fights"], 1)
        self.assertIsNone(summary["profiles"]["manual"]["dps_gain"]["p50"])
        with self.assertRaises(ValueError):
            mechanics.index(on_raw + on_raw[:1])
        with self.assertRaises(ValueError):
            mechanics.paired(mechanics.index(on_raw), mechanics.index(off_raw[:1]))


if __name__ == "__main__":
    unittest.main()
