import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from build_maps import compile_maps


class CombatContentTests(unittest.TestCase):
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
        self.skills = self.root / "skills"
        self.skills.mkdir()
        repo = Path(__file__).resolve().parents[2]
        self.schema = repo / "shared/schemas/map.schema.json"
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
        asset_ids = {self.detail["preview_asset"], self.fixture["preview_asset"]}
        for landmark in self.detail["layout"]["landmarks"]:
            if "asset" in landmark:
                asset_ids.add(landmark["asset"])
        for slot in self.detail["layout"]["slots"]:
            for entry in slot["roster"]:
                asset_ids.add(entry["asset"])
        for asset_id in sorted(asset_ids):
            model = asset_id.split(".")[1] + ".glb"
            (self.assets / model).write_bytes(b"fixture-" + asset_id.encode())
            digest = hashlib.sha256((self.assets / model).read_bytes()).hexdigest()
            (self.manifests / (asset_id.split(".")[1] + ".json")).write_text(json.dumps({
                "id": asset_id, "file": model, "sha256": digest,
            }), encoding="utf-8")
        (self.assets / "maps/nightfall_ashroad.glb").write_bytes(b"fixture-map-scene")
        self.write_map(self.fixture)
        self.write_map(self.detail)
        self.write_monsters(self.monster_records)
        self.write_combat(self.combat_record)
        for path in sorted((repo / "content/skills").glob("*.json")):
            (self.skills / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")

    def write_map(self, record):
        (self.maps / (record["id"].split(".")[1] + ".json")).write_text(
            json.dumps(record, ensure_ascii=False), encoding="utf-8")

    def write_monsters(self, records):
        for old in self.monsters.glob("*.json"):
            old.unlink()
        for stem, record in records.items():
            (self.monsters / (stem + ".json")).write_text(
                json.dumps(record, ensure_ascii=False), encoding="utf-8")

    def write_combat(self, record):
        for old in self.combat.glob("*.json"):
            old.unlink()
        (self.combat / (record["id"].split(".")[1] + ".json")).write_text(
            json.dumps(record, ensure_ascii=False), encoding="utf-8")

    def compile(self):
        return compile_maps(self.schema, self.maps, self.manifests, self.assets,
                            combat_dir=self.combat, monster_dir=self.monsters, skill_dir=self.skills)

    def test_combat_views_are_separate_deterministic_and_versioned(self):
        client, server = self.compile()
        self.assertEqual((client, server), self.compile())
        self.assertEqual(client["content_version"], server["content_version"])
        self.assertEqual(client["maps"]["map.nightfall_ashroad"], self.compile()[0]["maps"]["map.nightfall_ashroad"])
        self.assertEqual(set(server["maps"]["map.nightfall_ashroad"]),
                         {"bounds_m", "interest_radius_m", "spawn_xz_m"})
        client_combat = client["combat"]["map.nightfall_ashroad"]
        server_combat = server["combat"]["map.nightfall_ashroad"]
        self.assertEqual(client_combat["id"], "combat.ashroad_slice")
        self.assertEqual(set(client_combat), {"id", "player", "monsters", "skills"})
        self.assertEqual(client_combat["player"], {
            "max_hp": 120, "target_select_range_m": 7.5, "swing_ticks": 18, "respawn_ticks": 60,
        })
        self.assertNotIn("attack_damage", json.dumps(client_combat))
        self.assertEqual(set(client_combat["monsters"]["monster.ash_hound"]),
                         {"display_name", "asset", "telegraph"})
        self.assertNotIn("stats", json.dumps(client_combat))
        self.assertNotIn("spawns", json.dumps(client_combat))
        self.assertNotIn("navigation", json.dumps(client_combat))
        self.assertEqual(set(server_combat), {"id", "navigation", "player", "monsters", "spawns", "skills"})
        self.assertNotIn("asset", json.dumps(server_combat["monsters"]))
        self.assertEqual(server_combat["player"]["max_hp"], 120)
        self.assertEqual(server_combat["navigation"]["return_xz"], [-32.0, 20.5])
        self.assertEqual(set(client_combat["skills"]["skill.flame_wheel"]),
                         {"display_name", "description", "range_m", "half_angle_deg", "cast_ticks", "cooldown_ticks"})
        self.assertEqual(set(server_combat["skills"]["skill.flame_wheel"]),
                         {"range_m", "half_angle_deg", "cast_ticks", "impact_ticks", "cooldown_ticks", "damage_percent"})
        self.assertNotIn("impact_ticks", json.dumps(client_combat["skills"]))

        # Changing a monster's numbers must change the shared content version.
        records = copy.deepcopy(self.monster_records)
        records["ash_hound"]["stats"]["attack_damage"] += 1
        self.write_monsters(records)
        changed, _ = self.compile()
        self.assertNotEqual(changed["content_version"], client["content_version"])

    def test_spawns_cover_every_encounter_slot_on_clear_walkable_ground(self):
        _, server = self.compile()
        profile = server["combat"]["map.nightfall_ashroad"]
        spawns = profile["spawns"]
        slots = [slot for slot in self.detail["layout"]["slots"] if slot["kind"] == "encounter"]
        self.assertEqual(len(spawns), sum(entry["count"] for slot in slots for entry in slot["roster"]))
        self.assertEqual(len({spawn["id"] for spawn in spawns}), len(spawns))
        self.assertEqual({spawn["slot"] for spawn in spawns}, {slot["id"] for slot in slots})
        self.assertTrue(all(spawn["id"].startswith("actor.") for spawn in spawns))
        # First spawn positions are stable across compilations.
        self.assertEqual(spawns, self.compile()[1]["combat"]["map.nightfall_ashroad"]["spawns"])
        navigation = profile["navigation"]
        radius = navigation["character_radius_m"]

        def inside_walkable(x, z):
            from build_maps import point_in_polygon, polyline_distance, polygon_distance
            for area in navigation["walkable_areas"]:
                if area["kind"] == "polygon":
                    if point_in_polygon(x, z, area["points_xz"]) and polygon_distance(x, z, area["points_xz"]) >= radius:
                        return True
                elif polyline_distance(x, z, area["points_xz"]) <= area["width_m"] * 0.5 - radius:
                    return True
            return False

        for spawn in spawns:
            x, z = spawn["x"], spawn["z"]
            self.assertTrue(inside_walkable(x, z), spawn)
            self.assertNotIn(spawn["monster"], {""})
            slot = next(item for item in slots if item["id"] == spawn["slot"])
            distance = ((x - slot["position_xz"][0]) ** 2 + (z - slot["position_xz"][1]) ** 2) ** 0.5
            self.assertLessEqual(distance, slot["group_radius_m"] + 1e-6, spawn)

    def test_unknown_mapping_and_schema_errors_are_rejected(self):
        record = copy.deepcopy(self.combat_record)
        del record["monster_assets"]["asset.barkkin"]
        self.write_combat(record)
        with self.assertRaisesRegex(ValueError, "has no monster mapping"):
            self.compile()

        record = copy.deepcopy(self.combat_record)
        record["monster_assets"]["asset.ash_hound"] = "monster.ghost"
        self.write_combat(record)
        with self.assertRaisesRegex(ValueError, "unknown monster.ghost"):
            self.compile()

        record = copy.deepcopy(self.combat_record)
        record["monster_assets"]["asset.ghost"] = "monster.ash_hound"
        self.write_combat(record)
        with self.assertRaisesRegex(ValueError, "missing asset asset.ghost"):
            self.compile()

        record = copy.deepcopy(self.combat_record)
        record["monster_assets"]["asset.ash_hound"] = "monster.barkkin"
        self.write_combat(record)
        with self.assertRaisesRegex(ValueError, "points to monster.barkkin with asset asset.barkkin"):
            self.compile()

        record = copy.deepcopy(self.combat_record)
        record["map"] = "map.missing"
        self.write_combat(record)
        with self.assertRaisesRegex(ValueError, "unknown map map.missing"):
            self.compile()

        record = copy.deepcopy(self.combat_record)
        record["player"]["impact_ticks"] = record["player"]["swing_ticks"]
        self.write_combat(record)
        with self.assertRaisesRegex(ValueError, "impact_ticks must be less than swing_ticks"):
            self.compile()

        record = copy.deepcopy(self.combat_record)
        record["player"]["target_select_range_m"] = record["player"]["attack_range_m"] - 0.1
        self.write_combat(record)
        with self.assertRaisesRegex(ValueError, "target_select_range_m must reach attack_range_m"):
            self.compile()

        record = copy.deepcopy(self.combat_record)
        record["extra"] = True
        self.write_combat(record)
        with self.assertRaisesRegex(ValueError, r"combat[\\/]ashroad_slice\.json"):
            self.compile()

    def test_invalid_monsters_and_blocked_slot_are_rejected(self):
        records = copy.deepcopy(self.monster_records)
        records["ash_hound"]["stats"]["leash_radius_m"] = records["ash_hound"]["stats"]["aggro_radius_m"]
        self.write_monsters(records)
        with self.assertRaisesRegex(ValueError, "leash_radius_m must exceed aggro_radius_m"):
            self.compile()

        records = copy.deepcopy(self.monster_records)
        records["ash_hound"]["stats"]["attack_radius_m"] = 0.5
        self.write_monsters(records)
        with self.assertRaisesRegex(ValueError, "attack_radius_m must reach attack_range_m"):
            self.compile()

        records = copy.deepcopy(self.monster_records)
        records["ash_hound"]["asset"] = "asset.barkkin"
        self.write_monsters(records)
        with self.assertRaisesRegex(ValueError, "points to monster.ash_hound with asset asset.barkkin"):
            self.compile()

        records = copy.deepcopy(self.monster_records)
        records["ash_hound"]["extra"] = 1
        self.write_monsters(records)
        with self.assertRaisesRegex(ValueError, r"monsters[\\/]ash_hound\.json"):
            self.compile()

        records = copy.deepcopy(self.monster_records)
        records["ash_hound"]["stats"]["standoff_radius_m"] = records["ash_hound"]["stats"]["body_radius_m"] - 0.01
        self.write_monsters(records)
        with self.assertRaisesRegex(ValueError, "standoff_radius_m must reach body_radius_m"):
            self.compile()

        records = copy.deepcopy(self.monster_records)
        records["ash_hound"]["stats"]["standoff_radius_m"] = records["ash_hound"]["stats"]["attack_range_m"] + 0.01
        self.write_monsters(records)
        with self.assertRaisesRegex(ValueError, "standoff_radius_m must not exceed attack_range_m"):
            self.compile()

        records = copy.deepcopy(self.monster_records)
        records["barkkin"]["stats"]["standoff_radius_m"] = self.combat_record["player"]["attack_range_m"]
        self.write_monsters(records)
        with self.assertRaisesRegex(ValueError, "player.attack_range_m must exceed monster.barkkin standoff_radius_m"):
            self.compile()

        # A group radius too tight for three bodies cannot place all spawns.
        self.write_monsters(self.monster_records)
        map_record = copy.deepcopy(self.detail)
        map_record["layout"]["slots"][0]["group_radius_m"] = 0.5
        self.write_map(map_record)
        with self.assertRaisesRegex(ValueError, "cannot place monster.ash_hound on free walkable ground"):
            self.compile()

    def test_combat_is_optional_and_does_not_change_legacy_bundle_shape(self):
        client, server = compile_maps(self.schema, self.maps, self.manifests, self.assets)
        self.assertNotIn("combat", client)
        self.assertNotIn("combat", server)
        self.assertEqual(set(server["maps"]["map.nightfall_ashroad"]),
                         {"bounds_m", "interest_radius_m", "spawn_xz_m"})
        with_combat, _ = self.compile()
        self.assertNotEqual(with_combat["content_version"], client["content_version"])
        with self.assertRaisesRegex(ValueError, "provided together"):
            compile_maps(self.schema, self.maps, self.manifests, self.assets, combat_dir=self.combat)
        with self.assertRaisesRegex(ValueError, "no combat profiles"):
            empty = self.root / "empty-combat"
            empty.mkdir()
            compile_maps(self.schema, self.maps, self.manifests, self.assets,
                         combat_dir=empty, monster_dir=self.monsters)


if __name__ == "__main__":
    unittest.main()
