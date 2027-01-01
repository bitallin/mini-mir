import copy
import json
import sys
import unittest
from pathlib import Path

from jsonschema import Draft202012Validator

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_maps
import inventory_content
import item_icons

REPO = Path(__file__).resolve().parents[2]


class InventoryContentTests(unittest.TestCase):
    def setUp(self):
        self.items = {}
        for path in sorted((REPO / "content/items").glob("*.json")):
            record = json.loads(path.read_text(encoding="utf-8"))
            self.items[record["id"]] = record
        self.rules = inventory_content.growth_rules()

    def test_generated_items_and_icons_are_reproducible(self):
        for slug, record in inventory_content.NEW_ITEMS.items():
            path = REPO / "content/items" / f"{slug}.json"
            self.assertTrue(path.is_file(), f"missing generated item {slug}")
            self.assertEqual(json.loads(path.read_text(encoding="utf-8")), record)
        inventory = {
            item_id.removeprefix("item."): record
            for item_id, record in self.items.items()
            if "travel" not in record.get("use", {})
        }
        expected_icons = item_icons.all_icons(inventory)
        self.assertEqual(len(expected_icons), len(inventory) + len(item_icons.UI_ICONS)
                         + len(item_icons.EXTRA_ITEM_ICONS))
        icon_dir = REPO / "apps/client/combat/icons/items"
        for name, svg in expected_icons.items():
            path = icon_dir / name
            self.assertTrue(path.is_file(), f"missing icon {name}")
            self.assertEqual(path.read_text(encoding="utf-8"), svg, f"icon drift: {name}")
            self.assertTrue(svg.lstrip().startswith("<svg"), f"not an svg: {name}")
        for ui_name in item_icons.UI_ICONS:
            self.assertIn(f"{ui_name}.svg", expected_icons)

    def test_growth_rules_and_supply_kit_are_consistent(self):
        rules = self.rules
        currency_ids = [entry["id"] for entry in rules["currencies"]]
        self.assertEqual(currency_ids, ["gold", "moon_essence"])
        expand = rules["bag_expand"]
        self.assertEqual(expand["step"], 20)
        self.assertEqual(expand["max_capacity"], 300)
        self.assertEqual(len(expand["costs"]), (expand["max_capacity"] - inventory_content.BAG_CAPACITY) // expand["step"])
        costs = [cost["gold"] for cost in expand["costs"]]
        self.assertEqual(costs, sorted(costs))
        for rarity in ("common", "rare", "epic"):
            rule = rules["salvage"][rarity]
            self.assertGreater(rule["gold"], 0)
            for entry in rule["items"]:
                self.assertEqual(self.items[entry["item"]]["kind"], "material")
                self.assertGreater(entry["count"], 0)
            for currency in rule.get("currencies", {}):
                self.assertIn(currency, currency_ids)
        enhance = rules["enhance"]
        self.assertEqual(enhance["cap_by_tier"], sorted(enhance["cap_by_tier"]))
        self.assertEqual(len(enhance["costs"]), max(enhance["cap_by_tier"]))
        for index, cost in enumerate(enhance["costs"]):
            self.assertGreater(cost["gold"], 0)
            self.assertTrue(cost["items"], f"enhance level {index + 1} lacks materials")
            for entry in cost["items"]:
                self.assertEqual(self.items[entry["item"]]["kind"], "material")
        self.assertIn("moon_essence", enhance["costs"][-1].get("currencies", {}))
        assigned = {
            item_id: record.get("set_id")
            for item_id, record in self.items.items()
            if record.get("set_id")
        }
        expected_assignment = {
            f"item.{slug}": set_id
            for set_id, slugs in inventory_content.SET_ASSIGNMENTS.items()
            for slug in slugs
        }
        self.assertEqual(assigned, expected_assignment)
        for set_id, set_rule in rules["sets"].items():
            self.assertTrue(any(item_set == set_id for item_set in assigned.values()), set_id)
            pieces = [bonus["pieces"] for bonus in set_rule["bonuses"]]
            self.assertEqual(pieces, sorted(set(pieces)))
            self.assertLessEqual(max(pieces), sum(1 for item_set in assigned.values() if item_set == set_id))
        extras = inventory_content.supply_kit()
        self.assertEqual(len(extras), 7)
        for item_id in extras:
            record = self.items[item_id]
            self.assertNotEqual(record.get("kind", "equipment"), "equipment")
            self.assertGreaterEqual(record["stack_max"], 1)
        counts = {item_id: extras.count(item_id) for item_id in set(extras)}
        self.assertEqual(counts, {
            "item.health_potion": 3, "item.greater_potion": 1,
            "item.ember_dust": 2, "item.night_tome": 1,
        })
        for item_id, count in counts.items():
            self.assertLessEqual(count, self.items[item_id]["stack_max"])
        for path in sorted((REPO / "content/growth").glob("*.json")):
            record = json.loads(path.read_text(encoding="utf-8"))
            self.assertEqual(record["player"]["bag_capacity"], inventory_content.BAG_CAPACITY, path.name)
            for key in ("currencies", "bag_expand", "salvage", "enhance", "affix_growth", "sets"):
                self.assertEqual(record.get(key), rules[key], f"{path.name}: {key} drift")

    def test_item_schema_rejects_invalid_inventory_items(self):
        schema = json.loads((REPO / "shared/schemas/item.schema.json").read_text(encoding="utf-8"))
        validator = Draft202012Validator(schema)
        for record in inventory_content.NEW_ITEMS.values():
            validator.validate(record)
        base = copy.deepcopy(self.items["item.health_potion"])
        for mutate, field in [
            (lambda r: r.pop("stack_max"), "stack_max"),
            (lambda r: r.__setitem__("use", {}), "use"),
            (lambda r: r.__setitem__("use", {"heal_hp": 0}), "heal_hp"),
            (lambda r: r.__setitem__("kind", "relic"), "kind"),
        ]:
            bad = copy.deepcopy(base)
            mutate(bad)
            errors = list(validator.iter_errors(bad))
            self.assertTrue(errors, f"schema accepted invalid item ({field})")

    def test_invalid_inventory_rules_are_rejected(self):
        items = {
            "item.starter": {"id": "item.starter", "kind": "equipment", "starter": True},
            "item.ember_dust": {"id": "item.ember_dust", "kind": "material", "stack_max": 999},
            "item.moon_shard": {"id": "item.moon_shard", "kind": "material", "stack_max": 999},
            "item.health_potion": {"id": "item.health_potion", "kind": "consumable", "stack_max": 99},
        }
        for set_id, name in (("set.ashhide", "ashhide"), ("set.emberforge", "emberforge"), ("set.moonward", "moonward")):
            for index in range(6):
                piece_id = f"item.{name}_piece_{index}"
                items[piece_id] = {"id": piece_id, "kind": "equipment", "set_id": set_id}
        record = copy.deepcopy(self.rules)
        build_maps.validate_inventory_rules(Path("fixture.json"), record, items, 200)

        def expect(pattern, mutate, target_items=None):
            candidate = copy.deepcopy(record)
            mutate(candidate)
            with self.assertRaisesRegex(ValueError, pattern):
                build_maps.validate_inventory_rules(Path("fixture.json"), candidate,
                                                    target_items or items, 200)

        expect("references unknown item", lambda r: r["salvage"]["common"]["items"][0].__setitem__("item", "item.ghost"))
        expect("is not a material", lambda r: r["salvage"]["common"]["items"][0].__setitem__("item", "item.health_potion"))
        expect("references unknown currency", lambda r: r["enhance"]["costs"][0].__setitem__("currencies", {"jade": 1}))
        expect("must include gold", lambda r: r.__setitem__("currencies", [{"id": "moon_essence", "display_name": "月华", "icon": "coin_moon"}]))
        expect("must align", lambda r: r["bag_expand"].__setitem__("max_capacity", 310))
        expect("must match expansion steps", lambda r: r["bag_expand"]["costs"].pop())
        expect("references unknown item", lambda r: r["enhance"]["costs"][0]["items"][0].__setitem__("item", "item.ghost"))
        bad_items = copy.deepcopy(items)
        bad_items["item.loose_piece"] = {"id": "item.loose_piece", "kind": "equipment", "set_id": "set.ghost"}
        expect("references unknown set set.ghost", lambda r: None, bad_items)
        missing_sets = copy.deepcopy(items)
        for piece_id in [key for key in missing_sets if key.startswith("item.moonward_piece")]:
            missing_sets.pop(piece_id)
        expect("set set.moonward has no equipment", lambda r: None, missing_sets)
        short_set = copy.deepcopy(items)
        short_set.pop("item.ashhide_piece_0")
        expect("set set.ashhide needs 6 pieces", lambda r: None, short_set)
        expect("ember_echo needs moonlight_gain_percent",
               lambda r: r["sets"]["set.emberforge"]["bonuses"][2].__setitem__("effect_params", {"moonlight_gain_percent": 0}))
        expect("must be 10 strictly increasing",
               lambda r: r["affix_growth"].__setitem__("flat", [100, 100] + list(range(3, 11))))
        expect("must be 10 strictly increasing",
               lambda r: r["affix_growth"]["rate"].pop())
        expect("affix_growth must define flat, percent and rate",
               lambda r: r["affix_growth"].pop("rate"))


if __name__ == "__main__":
    unittest.main()
