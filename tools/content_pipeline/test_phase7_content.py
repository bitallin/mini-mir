import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from build_maps import compile_maps


class Phase7ContentTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        repo = Path(__file__).resolve().parents[2]
        self.repo = repo
        self.maps = self.root / "maps"
        self.maps.mkdir()
        self.assets = self.root / "assets"
        (self.assets / "maps").mkdir(parents=True)
        self.manifests = self.root / "manifests"
        self.manifests.mkdir()
        for directory in ("monsters", "combat", "items", "growth", "skills", "npcs", "quests", "portals"):
            (self.root / directory).mkdir()
        legacy_maps = {"nightfall_ashroad.json", "crown_sanctum.json", "phase0_fixture.json"}
        legacy_files = {
            "monsters": {"ash_hound.json", "barkkin.json", "crown_lord.json"},
            "combat": {"ashroad_slice.json", "crown_sanctum.json"},
            "items": None,
            "growth": {"ashroad_slice.json", "crown_sanctum.json"},
            "skills": {"flame_wheel.json"},
            "npcs": {"waywatcher.json"},
            "quests": {"ashroad_vigil.json"},
            "portals": {"ashroad_sanctum.json", "sanctum_ashroad.json"},
        }
        for path in sorted((repo / "content/maps").glob("*.json")):
            if path.name in legacy_maps:
                (self.maps / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")
        for directory in ("monsters", "combat", "items", "growth", "skills", "npcs", "quests", "portals"):
            for path in sorted((repo / "content" / directory).glob("*.json")):
                if legacy_files[directory] is None or path.name in legacy_files[directory]:
                    (self.root / directory / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")
        asset_ids = set()
        for path in sorted((repo / "content/assets").glob("*.json")):
            asset_ids.add(json.loads(path.read_text(encoding="utf-8"))["id"])
        for path in sorted(self.maps.glob("*.json")):
            record = json.loads(path.read_text(encoding="utf-8"))
            if "preview_asset" in record:
                asset_ids.add(record["preview_asset"])
            for slot in record.get("layout", {}).get("slots", []):
                asset_ids.update(entry["asset"] for entry in slot["roster"])
            for landmark in record.get("layout", {}).get("landmarks", []):
                if "asset" in landmark:
                    asset_ids.add(landmark["asset"])
        for directory in ("monsters", "items", "npcs"):
            for path in sorted((self.root / directory).glob("*.json")):
                record = json.loads(path.read_text(encoding="utf-8"))
                if "asset" in record:
                    asset_ids.add(record["asset"])
        for asset_id in sorted(asset_ids):
            suffix = asset_id.split(".")[1]
            model = suffix + ".glb"
            (self.assets / model).write_bytes(b"fixture-" + asset_id.encode())
            digest = hashlib.sha256((self.assets / model).read_bytes()).hexdigest()
            (self.manifests / (suffix + ".json")).write_text(
                json.dumps({"id": asset_id, "file": model, "sha256": digest}), encoding="utf-8"
            )
        for path in sorted(self.maps.glob("*.json")):
            record = json.loads(path.read_text(encoding="utf-8"))
            scene = record.get("scene_glb")
            if scene:
                target = self.assets / scene
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(b"fixture-map-scene-" + record["id"].encode())
        import shutil
        shutil.copytree(repo / "content/affixes", self.root / "affixes")
        self.schema = repo / "shared/schemas/map.schema.json"

    def compile(self):
        return compile_maps(
            self.schema, self.maps, self.manifests, self.assets,
            combat_dir=self.root / "combat", monster_dir=self.root / "monsters",
            skill_dir=self.root / "skills", item_dir=self.root / "items",
            growth_dir=self.root / "growth", npc_dir=self.root / "npcs",
            quest_dir=self.root / "quests", portal_dir=self.root / "portals",
            affix_dir=self.root / "affixes",
        )

    def test_crown_sanctum_boss_portals_epic_item_and_reserved_boss_slot(self):
        client, server = self.compile()
        self.assertEqual((client, server), self.compile())
        sanctum_spawns = server["combat"]["map.crown_sanctum"]["spawns"]
        boss_spawns = [spawn for spawn in sanctum_spawns if spawn["monster"] == "monster.crown_lord"]
        self.assertEqual(len(boss_spawns), 1)
        self.assertEqual(boss_spawns[0], {
            "id": "actor.sanctum_crown_lord.0", "monster": "monster.crown_lord",
            "slot": "slot.sanctum_crown_lord", "x": 18.0, "z": -10.0,
        })
        # Ashroad keeps its reserved boss arena until a combat profile maps its roster.
        ashroad_spawns = server["combat"]["map.nightfall_ashroad"]["spawns"]
        self.assertEqual(len(ashroad_spawns), 14)
        self.assertFalse(any(spawn["slot"] == "slot.boss_altar" for spawn in ashroad_spawns))

        boss_rules = server["combat"]["map.crown_sanctum"]["monsters"]["monster.crown_lord"]
        self.assertEqual(boss_rules["stats"]["max_hp"], 2400)
        self.assertEqual(boss_rules["boss"], {
            "enrage_hp_percent": 50, "enrage_move_speed_multiplier": 1.25,
            "enrage_damage_multiplier": 1.35, "coop_radius_m": 14.0,
        })

        self.assertEqual(server["portals"], {
            "map.crown_sanctum": [{
                "id": "portal.sanctum_ashroad", "map": "map.crown_sanctum",
                "position_xz": [-21.5, -4.8], "radius_m": 2.4,
                "target_map": "map.nightfall_ashroad", "target_spawn_xz": [-39.0, 24.0],
                "min_level": 1,
            }],
            "map.nightfall_ashroad": [{
                "id": "portal.ashroad_sanctum", "map": "map.nightfall_ashroad",
                "position_xz": [-39.0, 25.5], "radius_m": 2.4,
                "target_map": "map.crown_sanctum", "target_spawn_xz": [-21.5, -3.5],
                "min_level": 2,
            }],
        })
        self.assertEqual(client["portals"]["map.nightfall_ashroad"], [{
            "id": "portal.ashroad_sanctum", "display_name": "烬冠圣所",
            "position_xz": [-39.0, 25.5], "radius_m": 2.4,
        }])
        self.assertNotIn("min_level", json.dumps(client["portals"]))
        self.assertNotIn("target_map", json.dumps(client["portals"]))

        sanctum_growth = server["growth"]["map.crown_sanctum"]
        self.assertEqual(sanctum_growth["items"]["item.crown_moonspine"]["rarity"], "epic")
        self.assertEqual(sanctum_growth["items"]["item.crown_moonspine"]["attack_bonus"], 35)
        self.assertEqual(sanctum_growth["monsters"]["monster.crown_lord"], {
            "xp": 300, "drops": [{"item": "item.crown_moonspine", "weight": 100}],
        })
        public_growth = client["growth"]["map.crown_sanctum"]["items"]
        self.assertEqual(public_growth["item.crown_moonspine"]["rarity"], "epic")
        self.assertEqual(set(public_growth["item.crown_moonspine"]), {
            "display_name", "kind", "asset", "slot", "rarity", "attack_bonus", "defense_bonus",
            "max_hp_bonus", "tier", "level_req", "starter", "affix_pool",
        })

    def test_partial_boss_mapping_and_invalid_portals_are_rejected(self):
        combat_path = self.root / "combat/crown_sanctum.json"
        original_combat = combat_path.read_text(encoding="utf-8")
        growth_path = self.root / "growth/crown_sanctum.json"
        original_growth = growth_path.read_text(encoding="utf-8")
        partial = json.loads(original_combat)
        partial["monster_assets"].pop("asset.crown_lord")
        combat_path.write_text(json.dumps(partial), encoding="utf-8")
        # Dropping the boss mapping turns the slot into an empty reserved arena,
        # but the growth profile must still match the combat monsters.
        with self.assertRaisesRegex(ValueError, "must match combat monsters"):
            self.compile()
        partial_growth = json.loads(original_growth)
        partial_growth["monsters"].pop("monster.crown_lord")
        growth_path.write_text(json.dumps(partial_growth, ensure_ascii=False), encoding="utf-8")
        client, server = self.compile()
        self.assertFalse(any(spawn["slot"] == "slot.sanctum_crown_lord"
                             for spawn in server["combat"]["map.crown_sanctum"]["spawns"]))
        self.assertNotIn("monster.crown_lord", client["combat"]["map.crown_sanctum"]["monsters"])
        growth_path.write_text(original_growth, encoding="utf-8")
        combat_path.write_text(original_combat, encoding="utf-8")

        def expect(pattern, mutate):
            portal_path = self.root / "portals/ashroad_sanctum.json"
            original = portal_path.read_text(encoding="utf-8")
            record = copy.deepcopy(json.loads(original))
            mutate(record)
            portal_path.write_text(json.dumps(record, ensure_ascii=False), encoding="utf-8")
            try:
                with self.assertRaisesRegex(ValueError, pattern):
                    self.compile()
            finally:
                portal_path.write_text(original, encoding="utf-8")

        expect("unknown target map map.ghost", lambda r: r.__setitem__("target_map", "map.ghost"))
        expect("portal must sit inside the safe zone", lambda r: r.__setitem__("position_xz", [-15.0, 18.0]))
        expect("portal target spawn must sit inside map.crown_sanctum safe zone",
               lambda r: r.__setitem__("target_spawn_xz", [18.0, -10.0]))
        expect("portal overlaps", lambda r: r.__setitem__("position_xz", [-34.8, 22.5]))
        expect("less than the minimum of 1", lambda r: r.__setitem__("radius_m", 0.5))


if __name__ == "__main__":
    unittest.main()
