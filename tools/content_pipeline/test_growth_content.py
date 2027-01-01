import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from build_maps import compile_maps


class GrowthContentTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.maps = self.root / "maps"
        self.maps.mkdir()
        self.assets = self.root / "assets"
        (self.assets / "maps").mkdir(parents=True)
        self.manifests = self.root / "manifests"
        self.manifests.mkdir()
        self.monsters = self.root / "monsters"
        self.monsters.mkdir()
        self.combat = self.root / "combat"
        self.combat.mkdir()
        self.items = self.root / "items"
        self.items.mkdir()
        self.growth = self.root / "growth"
        self.growth.mkdir()
        self.skills = self.root / "skills"
        self.skills.mkdir()
        repo = Path(__file__).resolve().parents[2]
        self.schema = repo / "shared/schemas/map.schema.json"
        self.affix_dir = repo / "content/affixes"
        self.detail = json.loads((repo / "content/maps/nightfall_ashroad.json").read_text(encoding="utf-8"))
        self.fixture = json.loads((repo / "content/maps/phase0_fixture.json").read_text(encoding="utf-8"))
        legacy_monsters = {"ash_hound", "barkkin", "crown_lord"}
        self.monster_records = {
            path.stem: json.loads(path.read_text(encoding="utf-8"))
            for path in sorted((repo / "content/monsters").glob("*.json"))
            if path.stem in legacy_monsters
        }
        self.combat_record = json.loads(
            (repo / "content/combat/ashroad_slice.json").read_text(encoding="utf-8"))
        self.item_records = {
            path.stem: json.loads(path.read_text(encoding="utf-8"))
            for path in sorted((repo / "content/items").glob("*.json"))
        }
        self.growth_record = json.loads(
            (repo / "content/growth/ashroad_slice.json").read_text(encoding="utf-8"))
        asset_ids = {self.detail["preview_asset"], self.fixture["preview_asset"]}
        for landmark in self.detail["layout"]["landmarks"]:
            if "asset" in landmark:
                asset_ids.add(landmark["asset"])
        for slot in self.detail["layout"]["slots"]:
            for entry in slot["roster"]:
                asset_ids.add(entry["asset"])
        for record in self.item_records.values():
            if "asset" in record:
                asset_ids.add(record["asset"])
        for asset_id in sorted(asset_ids):
            model = asset_id.split(".")[1] + ".glb"
            (self.assets / model).write_bytes(b"fixture-" + asset_id.encode())
            digest = hashlib.sha256((self.assets / model).read_bytes()).hexdigest()
            (self.manifests / (asset_id.split(".")[1] + ".json")).write_text(json.dumps({
                "id": asset_id, "file": model, "sha256": digest,
            }), encoding="utf-8")
        (self.assets / "maps/nightfall_ashroad.glb").write_bytes(b"fixture-map-scene")
        self.write_json(self.maps, self.fixture)
        self.write_json(self.maps, self.detail)
        self.write_records(self.monsters, self.monster_records)
        self.write_records(self.combat, {"ashroad_slice": self.combat_record})
        self.write_records(self.items, self.item_records)
        self.write_records(self.growth, {"ashroad_slice": self.growth_record})
        for path in sorted((repo / "content/skills").glob("*.json")):
            (self.skills / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")

    def write_json(self, directory, record):
        (directory / (record["id"].split(".")[1] + ".json")).write_text(
            json.dumps(record, ensure_ascii=False), encoding="utf-8")

    def write_records(self, directory, records):
        for old in directory.glob("*.json"):
            old.unlink()
        for stem, record in records.items():
            (directory / (stem + ".json")).write_text(
                json.dumps(record, ensure_ascii=False), encoding="utf-8")

    def compile(self, growth=True):
        kwargs = dict(combat_dir=self.combat, monster_dir=self.monsters, skill_dir=self.skills)
        if growth:
            kwargs.update(item_dir=self.items, growth_dir=self.growth, affix_dir=self.affix_dir)
        return compile_maps(self.schema, self.maps, self.manifests, self.assets, **kwargs)

    def write_growth(self, record):
        self.write_records(self.growth, {"ashroad_slice": record})

    def test_growth_views_are_public_safe_deterministic_and_versioned(self):
        client, server = self.compile()
        self.assertEqual((client, server), self.compile())
        self.assertEqual(client["content_version"], server["content_version"])
        self.assertEqual(set(client["growth"]), {"map.nightfall_ashroad"})
        public = client["growth"]["map.nightfall_ashroad"]
        self.assertEqual(set(public), {"id", "pickup_range_m", "bag_capacity", "slots", "affix_counts", "affixes", "items",
                                       "currencies", "bag_expand", "salvage", "enhance", "sets"})
        self.assertEqual(public["id"], "growth.ashroad_slice")
        self.assertEqual(public["pickup_range_m"], 1.8)
        self.assertEqual(public["bag_capacity"], 200)
        self.assertLessEqual({
            "item.moss_iron_spear", "item.lost_moonspine", "item.crown_moonspine",
            "item.ember_dust", "item.moon_shard", "item.health_potion",
            "item.greater_potion", "item.night_tome",
        }, set(public["items"]))
        self.assertEqual(len(public["items"]), len(self.item_records))
        self.assertEqual(public["items"]["item.lost_moonspine"], {
            "display_name": "失落月脊", "kind": "equipment", "asset": "asset.lost_moonspine", "slot": "weapon",
            "rarity": "rare", "attack_bonus": 20, "defense_bonus": 0, "max_hp_bonus": 0,
            "tier": 2, "level_req": 6, "starter": False,
            "affix_pool": ["affix.keen", "affix.butcher", "affix.precise", "affix.breaker",
                           "affix.ember", "affix.moondraw"],
        })
        public_text = json.dumps(client["growth"], ensure_ascii=False)
        for hidden in ("xp_to_next", "ownership_ticks", "drop_lifetime_ticks", "max_ground_drops", "weight", "monsters", "max_level"):
            self.assertNotIn(hidden, public_text)
        authority = server["growth"]["map.nightfall_ashroad"]
        self.assertEqual(set(authority), {"id", "map", "player", "first_drop", "slots", "affix_counts", "affixes", "items", "monsters",
                                          "currencies", "bag_expand", "salvage", "enhance", "affix_growth", "sets"})
        self.assertEqual(authority["affix_growth"], self.growth_record["affix_growth"])
        self.assertEqual(authority["first_drop"], "item.lost_moonspine")
        self.assertEqual(authority["monsters"]["monster.ash_hound"]["xp"], 25)
        self.assertEqual(authority["monsters"]["monster.ash_hound"]["drops"][0]["weight"], 12)
        self.assertEqual(authority["player"]["xp_to_next"], [100, 140, 180, 220, 260, 300, 340, 380, 420])
        # Clients receive only the ordered drop item IDs for the preview UI.
        self.assertEqual(
            client["combat"]["map.nightfall_ashroad"]["monsters"]["monster.ash_hound"]["drops"],
            ["item.lost_moonspine"])
        self.assertNotIn("weight", json.dumps(client["combat"]["map.nightfall_ashroad"]))

        # Without growth sources the legacy shape and content fingerprint stay intact.
        legacy_client, legacy_server = self.compile(growth=False)
        self.assertNotIn("growth", legacy_client)
        self.assertNotIn("growth", legacy_server)
        self.assertNotEqual(legacy_client["content_version"], client["content_version"])

        changed = copy.deepcopy(self.growth_record)
        changed["monsters"]["monster.barkkin"]["xp"] += 1
        self.write_growth(changed)
        updated, _ = self.compile()
        self.assertNotEqual(updated["content_version"], client["content_version"])
        self.assertNotIn("barkkin", json.dumps(client["growth"]))
        self.assertNotIn("xp_to_next", json.dumps(client["growth"]))

    def test_invalid_growth_references_and_relationships_are_rejected(self):
        def expect(pattern, mutate):
            record = copy.deepcopy(self.growth_record)
            mutate(record)
            self.write_growth(record)
            with self.assertRaisesRegex(ValueError, pattern):
                self.compile()

        expect("max_level - 1", lambda r: r["player"]["xp_to_next"].pop())
        expect("unknown starter item", lambda r: r["player"].__setitem__("starter_item", "item.ghost"))
        expect("not marked starter", lambda r: r["player"].__setitem__("starter_item", "item.lost_moonspine"))
        expect("unknown first_drop", lambda r: r.__setitem__("first_drop", "item.ghost"))
        expect("must not be the starter item", lambda r: r.__setitem__("first_drop", "item.moss_iron_spear"))
        expect("starter_consumables references unknown item", lambda r: r["player"]["starter_consumables"][0].__setitem__(
            "item", "item.ghost"))
        expect("starter_consumables item item.lost_moonspine must be a usable consumable",
               lambda r: r["player"]["starter_consumables"][0].__setitem__("item", "item.lost_moonspine"))
        expect("starter_consumables repeats item", lambda r: r["player"]["starter_consumables"].append(
            {"item": "item.return_scroll", "count": 1}))
        expect("less than the minimum of 1",
               lambda r: r["player"]["starter_consumables"][0].__setitem__("count", 0))
        expect("base_max_hp", lambda r: r["player"].__setitem__("base_max_hp", 121))
        expect("base_attack", lambda r: r["player"].__setitem__("base_attack", 61))
        expect("must match combat monsters", lambda r: r["monsters"].pop("monster.barkkin"))
        expect("must match combat monsters", lambda r: r["monsters"].__setitem__(
            "monster.crown_lord", {"xp": 1, "drops": []}))
        expect("drops unknown item", lambda r: r["monsters"]["monster.ash_hound"]["drops"][0].__setitem__(
            "item", "item.ghost"))
        expect("repeats drop item", lambda r: r["monsters"]["monster.ash_hound"]["drops"].append(
            {"item": "item.lost_moonspine", "weight": 1}))
        expect("above 100", lambda r: r["monsters"]["monster.ash_hound"].__setitem__(
            "drops", [{"item": "item.lost_moonspine", "weight": 60}, {"item": "item.moss_iron_spear", "weight": 41}]))

        record = copy.deepcopy(self.growth_record)
        record["player"]["unknown"] = 1
        self.write_growth(record)
        with self.assertRaisesRegex(ValueError, "Additional properties are not allowed"):
            self.compile()

        record = copy.deepcopy(self.growth_record)
        record["map"] = "map.ghost"
        self.write_growth(record)
        with self.assertRaisesRegex(ValueError, "unknown map map.ghost"):
            self.compile()

        # Item definitions are validated against Schema, filenames and asset manifests.
        items = copy.deepcopy(self.item_records)
        items["lost_moonspine"]["asset"] = "asset.ghost"
        self.write_records(self.items, items)
        self.write_growth(self.growth_record)
        with self.assertRaisesRegex(ValueError, "missing asset asset.ghost"):
            self.compile()
        items = copy.deepcopy(self.item_records)
        items["lost_moonspine"]["starter"] = True
        items["lost_moonspine"]["level_req"] = 1
        self.write_records(self.items, items)
        with self.assertRaisesRegex(ValueError, "exactly one starter item"):
            self.compile()
        items = copy.deepcopy(self.item_records)
        items["lost_moonspine"]["id"] = "item.other"
        self.write_records(self.items, items)
        with self.assertRaisesRegex(ValueError, "must match file name"):
            self.compile()

    def test_growth_requires_combat_and_paired_item_sources(self):
        with self.assertRaisesRegex(ValueError, "provided together"):
            compile_maps(self.schema, self.maps, self.manifests, self.assets,
                         combat_dir=self.combat, monster_dir=self.monsters, item_dir=self.items,
                         skill_dir=self.skills)
        with self.assertRaisesRegex(ValueError, "requires combat content"):
            compile_maps(self.schema, self.maps, self.manifests, self.assets,
                         item_dir=self.items, growth_dir=self.growth)


if __name__ == "__main__":
    unittest.main()
