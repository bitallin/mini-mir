import json
from pathlib import Path
import unittest

from jsonschema import ValidationError

import run


class BalanceTests(unittest.TestCase):
    def test_geometric_quantiles(self):
        for p, median, p90 in [(0, None, None), (1, 1, 1), (.04, 17, 57), (.01, 69, 230)]:
            self.assertEqual((run.attempts(p, .5), run.attempts(p, .9)), (median, p90))

    def test_weights_are_absolute_percentages(self):
        profile = {"items": {"a": {}, "b": {}}, "monsters": {
            "m": {"drops": [{"item": "a", "weight": 94}]}}}
        run.update_weights(profile, {"m": {"b": 4}})
        self.assertEqual(sum(d["weight"] for d in profile["monsters"]["m"]["drops"]), 98)
        with self.assertRaises(ValueError):
            run.update_weights(profile, {"m": {"b": 7}})
        with self.assertRaises(ValueError):
            run.update_weights(profile, {"m": {"typo": 1}})
        run.update_weights(profile, {"m": {"a": 0}})
        self.assertEqual(profile["monsters"]["m"]["drops"], [{"item": "b", "weight": 4}])

    def test_scenario_bounds(self):
        cfg = run.read(Path(__file__).with_name("embermoon.json"))
        for key, value in [("runs", 0), ("xp_multiplier", 0), ("boss_claim_probability", 1.1),
                           ("unrecognized", 1), ("item_stats", {"x": {"defence": 5}})]:
            with self.subTest(key=key), self.assertRaises(ValidationError):
                run.validate({**cfg, key: value})

    def test_live_content_paired_runs(self):
        cfg = run.read(Path(__file__).with_name("embermoon.json"))
        cfg["runs"] = 2
        data, maps = run.compile_input(cfg)
        payload = json.dumps(data).encode()
        result = run.simulate(payload, "go")
        self.assertEqual(result, run.simulate(payload, "go"))
        tables = run.summarize(cfg, data, maps, result)
        player = data["Stages"][0]["Growth"]["player"]
        self.assertEqual(len(tables["journey"]), 2 * player["max_level"])
        self.assertEqual(len(result["Points"]), 2 * len(tables["journey"]))
        self.assertEqual(len(tables["fights"]), sum(len(s["Monsters"]) for s in data["Stages"]))
        for policy in ("starter", "equip"):
            rows = [r for r in result["Points"] if r["Policy"] == policy and r["Run"] == 0]
            self.assertEqual(rows[0]["Seconds"], 0)
            self.assertEqual(rows[-1]["Level"], player["max_level"])
            self.assertTrue(all(a["Seconds"] <= b["Seconds"] for a, b in zip(rows, rows[1:])))
            self.assertEqual(rows[-1]["Changes"] > 0, policy == "equip")
