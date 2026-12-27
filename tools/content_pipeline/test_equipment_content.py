import copy
import json
import unittest

import continent_content as cc
import equipment_content as ec


class EquipmentContentTests(unittest.TestCase):
    def test_equipment_content_is_deterministic_and_cross_referenced(self):
        data = ec.build_all()
        self.assertEqual(json.dumps(data, sort_keys=True, ensure_ascii=False),
                         json.dumps(ec.build_all(), sort_keys=True, ensure_ascii=False))
        self.assertEqual(len(data["asset_specs"]), 18)
        self.assertEqual(len(data["asset_registry"]), 18)
        self.assertEqual(len(data["items"]), 26)
        self.assertEqual(len(data["affixes"]), 27)
        asset_ids = {record["id"] for record in data["asset_registry"].values()}
        affix_ids = {record["id"] for record in data["affixes"].values()}
        item_ids = {record["id"] for record in data["items"].values()}
        slots = {"armor", "helmet", "necklace", "bracelet", "ring", "belt", "boots", "medal"}
        for slug, spec in data["asset_specs"].items():
            self.assertEqual(spec["category"], "gear")
            self.assertEqual(spec["origin"], "character_space")
            self.assertEqual(spec["attachment_socket"], "character_space")
            self.assertIn(spec["slot"], slots)
            self.assertEqual(len(spec["materials"]), 2)
            self.assertIn(slug, data["texture_specs"])
            self.assertEqual(data["texture_specs"][slug]["asset"], spec["id"])
        for record in data["items"].values():
            unique = "unique_effect" in record
            if not unique:
                self.assertIn(record["asset"], asset_ids, record["id"])
                self.assertIn(record["slot"], slots)
            else:
                self.assertIn(record["slot"], slots | {"weapon"})
            self.assertIn(record["rarity"], ("common", "rare", "epic"))
            self.assertGreaterEqual(record["level_req"], 1)
            for affix in record.get("affix_pool", []):
                self.assertIn(affix, affix_ids)
                rule = data["affixes"][affix.removeprefix("affix.")]
                self.assertIn(record["slot"], rule["slots"])
                self.assertLessEqual(rule["min_tier"], record["tier"])
            fixed = record.get("fixed_affixes", [])
            if fixed:
                self.assertIn("unique_effect", record)
                self.assertNotIn("affix_pool", record)
                for affix in fixed:
                    self.assertIn(affix, affix_ids)
                    rule = data["affixes"][affix.removeprefix("affix.")]
                    self.assertIn(record["slot"], rule["slots"])
                    self.assertLessEqual(rule["min_tier"], record["tier"])
                stats = {data["affixes"][affix.removeprefix("affix.")]["stat"] for affix in fixed}
                self.assertEqual(len(stats), len(fixed))
            else:
                self.assertNotIn("unique_effect", record)
                if record["rarity"] != "common":
                    self.assertTrue(record.get("affix_pool"), record["id"])
        uniques = [record for record in data["items"].values() if "unique_effect" in record]
        self.assertEqual(len(uniques), 6)
        self.assertEqual(len({record["unique_effect"]["id"] for record in uniques}), 6)
        for rule in data["affixes"].values():
            self.assertIn(rule["growth"], ("flat", "percent", "rate"))
            self.assertGreaterEqual(rule["min_tier"], 1)
        for item_id in ec.SUPPLY_KIT:
            self.assertIn(item_id, item_ids)
        for monster_id, drops in ec.EQUIPMENT_DROPS.items():
            for item_id, weight in drops:
                self.assertIn(item_id, item_ids)
                self.assertGreater(weight, 0)
        # Every base slot is covered by the one-time supply kit.
        kit_slots = {data["items"][item_id.removeprefix("item.")]["slot"] for item_id in ec.SUPPLY_KIT}
        self.assertEqual(kit_slots, slots)

    def test_equipment_drops_merge_into_continent_rewards_within_weight_budget(self):
        rewards = cc.growth_rewards()
        rewards.update(cc.WILD_REWARD_OVERRIDES)
        cc.merge_equipment_drops(rewards)
        merged = {drop["item"] for reward in rewards.values() for drop in reward["drops"]}
        for monster_id, drops in ec.EQUIPMENT_DROPS.items():
            self.assertIn(monster_id, rewards)
            for item_id, _ in drops:
                self.assertIn(item_id, {drop["item"] for drop in rewards[monster_id]["drops"]})
        for monster_id, reward in rewards.items():
            self.assertLessEqual(sum(drop["weight"] for drop in reward["drops"]), 100, monster_id)
        # Rare and epic gear is obtainable from drops, not only from the supply kit.
        self.assertIn("item.emberforged_plate", merged)
        self.assertIn("item.moonward_cuirass", merged)
        self.assertIn("item.moonoath_ring", merged)
        # Every 传世 (unique) item has a boss drop source.
        unique_ids = {record["id"] for record in ec.build_all()["items"].values() if "unique_effect" in record}
        self.assertEqual(len(unique_ids), 6)
        self.assertTrue(unique_ids <= merged, sorted(unique_ids - merged))

    def test_gear_generator_spec_contract_is_complete(self):
        data = ec.build_all()
        for spec in data["asset_specs"].values():
            for key in ("base", "base_dark", "base_light", "trim", "glow", "leather", "deep"):
                self.assertIn(key, spec["palette"])
            self.assertIn("style", spec)
            self.assertTrue(spec["geometry"])
            self.assertGreater(spec["budget"]["triangles"], 0)
        # Mutating the source table changes the generated payload (not hardcoded files).
        original = copy.deepcopy(ec.AFFIXES["keen"])
        try:
            ec.AFFIXES["keen"]["max"] = 7
            changed = ec.build_all()
            self.assertEqual(changed["affixes"]["keen"]["max"], 7)
        finally:
            ec.AFFIXES["keen"].update(original)


if __name__ == "__main__":
    unittest.main()
