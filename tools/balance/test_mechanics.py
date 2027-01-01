import copy
import unittest

import mechanics
import run


def fight(end="clear", seconds=10.0, dps=100.0, hp=100.0, triggers=None, trigger_damage=None):
    return dict(End=end, Seconds=seconds, DPS=dps, HP=hp if end == "clear" else 0.0, Healed=0, Incoming=10,
                HitsTaken=2, Triggers=triggers or {}, TriggerDamage=trigger_damage or {}, Crits=1, Hits=4,
                Swings=1, Moonlights=0, Casts={"skill.a": 2})


class MechanicsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ctx = mechanics.load_base()
        cls.base_spec = run.read(mechanics.HERE / "mechanics.json")

    def test_config_validation(self):
        mechanics.validate(self.base_spec, self.ctx["base"], self.ctx["world"])

        def changed(mutate):
            bad = copy.deepcopy(self.base_spec)
            mutate(bad)
            return bad

        def experiment(spec, family):
            return next(e for e in spec["Experiments"] if e["Family"] == family)

        cases = {
            "extra key": lambda s: s.update(Debug=1),
            "zero trials": lambda s: s.update(Trials=0),
            "short fight cap": lambda s: s.update(Seconds=5),
            "unknown family": lambda s: experiment(s, "set.redwake").update(Family="set.none"),
            "duplicate family": lambda s: s["Experiments"][1].update(Family="set.redwake"),
            "duplicate name": lambda s: s["Experiments"][1].update(Name=s["Experiments"][0]["Name"]),
            "wrong effect": lambda s: experiment(s, "set.redwake")["Effect"].update(effect="ember_echo"),
            "crits too low": lambda s: experiment(s, "set.redwake")["Effect"]["effect_params"].update(crits=1),
            "window too short": lambda s: experiment(s, "set.redwake")["Effect"]["effect_params"].update(window_ticks=9),
            "percent too high": lambda s: experiment(s, "set.redwake")["Effect"]["effect_params"].update(percent=301),
            "non integer": lambda s: experiment(s, "set.redwake")["Effect"]["effect_params"].update(percent=120.5),
            "hits too low": lambda s: experiment(s, "set.nightguard")["Effect"]["effect_params"].update(hits=1),
            "heal too high": lambda s: experiment(s, "set.nightguard")["Effect"]["effect_params"].update(heal_percent=21),
            "haste too low": lambda s: experiment(s, "set.tidecall")["Effect"]["effect_params"].update(haste_percent=9),
            "refund zero": lambda s: experiment(s, "set.tidecall")["Effect"]["effect_params"].update(refund_percent=0),
            "missing param": lambda s: experiment(s, "set.tidecall")["Effect"]["effect_params"].pop("window_ticks"),
            "stray replaces": lambda s: experiment(s, "set.redwake")["Effect"].update(replaces="moon_resonance"),
            "missing replaces": lambda s: experiment(s, "set.tidecall")["Effect"].pop("replaces"),
            "wrong replaces": lambda s: experiment(s, "set.tidecall")["Effect"].update(replaces="ember_echo"),
            "unknown map": lambda s: s["Encounters"][0].update(Map="map.missing"),
            "duplicate encounter": lambda s: s["Encounters"][1].update(Name=s["Encounters"][0]["Name"]),
            "four monsters": lambda s: s["Encounters"][0]["Monsters"].append(dict(s["Encounters"][0]["Monsters"][0])),
            "zero hp": lambda s: s["Encounters"][0]["Monsters"][0].update(HP=0),
            "unknown monster": lambda s: s["Encounters"][0]["Monsters"][0].update(Monster="monster.none"),
        }
        for name, mutate in cases.items():
            with self.subTest(name), self.assertRaises(ValueError):
                mechanics.validate(changed(mutate), self.ctx["base"], self.ctx["world"])

    def test_toggle_changes_only_the_effect(self):
        families = {"set.redwake": "crit_pursuit", "set.nightguard": "night_retort", "set.tidecall": "tide_surge"}
        for experiment in self.base_spec["Experiments"]:
            with self.subTest(experiment["Family"]):
                effect = experiment["Effect"]
                maps, on, off = mechanics.build_worlds(self.ctx, experiment)
                self.assertEqual(len(maps), 20)
                self.assertNotEqual(on["content_version"], off["content_version"])
                home = run.read(mechanics.HERE / "players.json")["Home"]
                family, pieces = experiment["Family"], effect["pieces"]
                before = next(b for b in off["growth"][home]["sets"][family]["bonuses"] if b["pieces"] == pieces)
                after = next(b for b in on["growth"][home]["sets"][family]["bonuses"] if b["pieces"] == pieces)
                self.assertEqual(after["effect"], families[family])
                self.assertEqual(after["effect_params"], effect["effect_params"])
                if "replaces" in effect:
                    self.assertEqual(before["effect"], effect["replaces"])
                else:
                    self.assertNotIn("effect", before)
                    self.assertEqual(after["bonuses"], before["bonuses"])

    def test_paired_and_summary(self):
        keys = [("auto", 1, "set.redwake", "E", 0), ("manual", 2, "set.redwake", "E", 0)]

        def arm(on):
            rows = []
            for profile, seed, family, enc, trial in keys:
                if on:
                    f = (fight("clear", 8.0, 90.0, 40.0) if profile == "manual"
                         else fight("clear", 9.0, 111.0, 100.0, {"crit_pursuit": 1}, {"crit_pursuit": 50}))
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
        self.assertIsNone(summary["on"]["trigger_share"])
        explicit = mechanics.summarize(pairs, ["auto", "manual"], ["E"], "crit_pursuit")["E"]
        self.assertEqual(explicit["on"]["triggers"]["mean"], 0.5)
        self.assertEqual(explicit["on"]["trigger_rate"], 50.0)
        self.assertAlmostEqual(explicit["on"]["trigger_share"], 100 * 50 / (111 * 9 + 90 * 8))
        self.assertEqual(summary["profiles"]["auto"]["fights"], 1)
        self.assertIsNone(summary["profiles"]["manual"]["dps_gain"]["p50"])
        with self.assertRaises(ValueError):
            mechanics.index(on_raw + on_raw[:1])
        with self.assertRaises(ValueError):
            mechanics.paired(mechanics.index(on_raw), mechanics.index(off_raw[:1]))

    def test_effect_rules_text(self):
        text = mechanics.effect_text({"effect": "night_retort", "effect_params": {"hits": 3, "percent": 120, "heal_percent": 5}})
        self.assertIn("3 层", text)
        self.assertIn("120%", text)
        self.assertIn("5%", text)
        surge = mechanics.effect_text({"effect": "tide_surge", "effect_params": {"window_ticks": 80, "haste_percent": 60, "refund_percent": 30}})
        self.assertIn("4 秒", surge)
        self.assertIn("+60%", surge)


if __name__ == "__main__":
    unittest.main()
