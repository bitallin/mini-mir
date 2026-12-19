import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from build_maps import compile_maps


class MapBuildTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.maps = self.root / "maps"
        self.maps.mkdir()
        repo = Path(__file__).resolve().parents[2]
        self.schema = repo / "shared/schemas/map.schema.json"
        self.record = json.loads((repo / "content/maps/phase0_fixture.json").read_text(encoding="utf-8"))
        self.asset = self.root / "phase0_beacon.glb"
        self.asset.write_bytes(b"fixture")
        self.manifest = self.root / "asset.json"
        self.manifest.write_text(json.dumps({
            "id": self.record["preview_asset"],
            "file": self.asset.name,
            "sha256": hashlib.sha256(self.asset.read_bytes()).hexdigest(),
        }), encoding="utf-8")
        self.write_map()

    def write_map(self, filename="fixture.json", **changes):
        (self.maps / filename).write_text(json.dumps(self.record | changes), encoding="utf-8")

    def compile(self):
        return compile_maps(self.schema, self.maps, self.manifest, self.root)

    def test_bundles_are_deterministic_and_separate(self):
        client, server = self.compile()
        self.assertEqual(self.compile(), (client, server))
        self.assertEqual(client["content_version"], server["content_version"])
        key = self.record["id"]
        self.assertEqual(set(client["maps"][key]), {"display_name", "preview_asset"})
        self.assertEqual(set(server["maps"][key]), {"bounds_m", "interest_radius_m", "spawn_xz_m"})
        self.write_map(spawn_xz_m=[0, 3])
        self.assertNotEqual(self.compile()[0]["content_version"], client["content_version"])

    def test_invalid_source_has_file_context(self):
        self.write_map(extra_field=True)
        with self.assertRaisesRegex(ValueError, "fixture.json"):
            self.compile()

    def test_duplicate_content_id_is_rejected(self):
        self.write_map("duplicate.json")
        with self.assertRaisesRegex(ValueError, "duplicate ContentID"):
            self.compile()

    def test_content_id_with_trailing_newline_is_rejected(self):
        self.write_map(id=self.record["id"] + "\n")
        with self.assertRaisesRegex(ValueError, "fixture.json"):
            self.compile()

    def test_duplicate_json_property_is_rejected(self):
        (self.maps / "fixture.json").write_text('{"id": "map.first", "id": "map.second"}', encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "duplicate JSON property"):
            self.compile()

    def test_missing_asset_is_rejected(self):
        self.write_map(preview_asset="asset.unknown")
        with self.assertRaisesRegex(ValueError, "missing asset"):
            self.compile()

    def test_out_of_bounds_spawn_is_rejected(self):
        self.write_map(spawn_xz_m=[0, 6])
        with self.assertRaisesRegex(ValueError, "spawn must be inside"):
            self.compile()

    def test_stale_manifest_is_rejected(self):
        self.asset.write_bytes(b"modified")
        with self.assertRaisesRegex(ValueError, "does not match"):
            self.compile()


if __name__ == "__main__":
    unittest.main()


class MapLayoutTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.maps = self.root / "maps"
        self.maps.mkdir()
        self.assets = self.root / "assets"
        self.assets.mkdir()
        self.manifests = self.root / "manifests"
        self.manifests.mkdir()
        repo = Path(__file__).resolve().parents[2]
        self.schema = repo / "shared/schemas/map.schema.json"
        self.detail = json.loads((repo / "content/maps/nightfall_ashroad.json").read_text(encoding="utf-8"))
        self.fixture = json.loads((repo / "content/maps/phase0_fixture.json").read_text(encoding="utf-8"))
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
        (self.assets / "maps").mkdir()
        self.scene_bytes = b"fixture-map-scene"
        (self.assets / "maps/nightfall_ashroad.glb").write_bytes(self.scene_bytes)
        (self.maps / "phase0_fixture.json").write_text(json.dumps(self.fixture), encoding="utf-8")
        self.write_detail()

    def write_detail(self, record=None):
        data = record if record is not None else self.detail
        (self.maps / "nightfall_ashroad.json").write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")

    def compile(self):
        return compile_maps(self.schema, self.maps, self.manifests, self.assets)

    def modify(self, mutate):
        record = json.loads(json.dumps(self.detail))
        mutate(record)
        self.write_detail(record)
        return record

    def test_layout_map_separates_client_and_server_views(self):
        client, server = self.compile()
        self.assertEqual(client["content_version"], server["content_version"])
        detail = client["maps"]["map.nightfall_ashroad"]
        self.assertEqual(detail["scene"], "res://assets/generated/maps/nightfall_ashroad.glb")
        self.assertEqual(detail["scene_sha256"], hashlib.sha256(self.scene_bytes).hexdigest())
        self.assertEqual(len(detail["layout"]["landmarks"]), 8)
        self.assertNotIn("bounds_m", detail)
        self.assertNotIn("spawn_xz_m", detail)
        self.assertEqual(set(server["maps"]["map.nightfall_ashroad"]), {"bounds_m", "interest_radius_m", "spawn_xz_m"})
        self.assertEqual(server["maps"]["map.nightfall_ashroad"]["bounds_m"], [96, 72])
        self.assertEqual(server["maps"]["map.nightfall_ashroad"]["spawn_xz_m"], [-31.5, 19.5])
        self.assertEqual(set(client["maps"]["map.phase0_fixture"]), {"display_name", "preview_asset"})
        self.assertEqual(set(server["maps"]["map.phase0_fixture"]), {"bounds_m", "interest_radius_m", "spawn_xz_m"})
        self.assertEqual(self.compile(), (client, server))

    def test_layout_change_updates_content_version(self):
        client, _ = self.compile()
        self.modify(lambda record: record["layout"]["routes"][0]["points_xz"].__setitem__(0, [-31.5, 19.6]))
        changed, _ = self.compile()
        self.assertNotEqual(changed["content_version"], client["content_version"])

    def test_missing_scene_is_rejected(self):
        self.modify(lambda record: record.__setitem__("scene_glb", "maps/missing.glb"))
        with self.assertRaisesRegex(ValueError, "missing scene"):
            self.compile()

    def test_route_through_blocker_is_rejected(self):
        self.modify(lambda record: record["layout"]["routes"][2]["points_xz"].append([30.0, -18.0]))
        with self.assertRaisesRegex(ValueError, "collides with block.root_crown_altar"):
            self.compile()

    def test_first_encounter_distance_is_rejected(self):
        self.modify(lambda record: record["layout"]["slots"][0].__setitem__("position_xz", [-12.0, 19.0]))
        with self.assertRaisesRegex(ValueError, "first encounter is .* expected 18-24 m"):
            self.compile()

    def test_encounter_group_size_is_rejected(self):
        self.modify(lambda record: record["layout"]["slots"][0].__setitem__(
            "roster", [{"asset": "asset.ash_hound", "count": 2}]))
        with self.assertRaisesRegex(ValueError, "3-5 monsters"):
            self.compile()

    def test_encounter_group_spacing_is_rejected(self):
        self.modify(lambda record: record["layout"]["slots"][3].__setitem__("position_xz", [2.0, 14.0]))
        with self.assertRaisesRegex(ValueError, "nearest encounter group .* expected 12-18 m"):
            self.compile()

    def test_boss_arena_size_is_rejected(self):
        self.modify(lambda record: record["layout"]["boss_arena"].__setitem__("size_m", [20.0, 24.0]))
        with self.assertRaisesRegex(ValueError, "near 24 x 24 m"):
            self.compile()

    def test_blocked_landmark_approach_is_rejected(self):
        def mutate(record):
            record["layout"]["landmarks"][0]["approach_xz"] = [-27.0, 19.0]
        self.modify(mutate)
        with self.assertRaisesRegex(ValueError, "approach is blocked by block.gate_post_north"):
            self.compile()

    def test_spawn_outside_safe_zone_is_rejected(self):
        def mutate(record):
            record["layout"]["safe_zone"]["polygon_xz"] = [[-43.5, 12.5], [-35.0, 12.5], [-35.0, 29.5], [-43.5, 29.5]]
        self.modify(mutate)
        with self.assertRaisesRegex(ValueError, "spawn must lie inside the camp safe zone"):
            self.compile()

    def test_minimap_bearing_anchor_drift_is_rejected(self):
        def mutate(record):
            record["layout"]["minimap"]["bearing_anchors"]["north"]["px"] = [380.0, 0.0]
        self.modify(mutate)
        with self.assertRaisesRegex(ValueError, "north bearing anchor pixel"):
            self.compile()

    def test_unknown_roster_asset_is_rejected(self):
        def mutate(record):
            record["layout"]["slots"][0]["roster"][0]["asset"] = "asset.ghost"
        self.modify(mutate)
        with self.assertRaisesRegex(ValueError, "missing asset asset.ghost"):
            self.compile()

    def test_duplicate_logical_id_is_rejected(self):
        def mutate(record):
            duplicate = json.loads(json.dumps(record["layout"]["landmarks"][0]))
            record["layout"]["landmarks"].append(duplicate)
        self.modify(mutate)
        with self.assertRaisesRegex(ValueError, "duplicate logical ID landmark.old_moon_gate"):
            self.compile()

    def test_unknown_arena_entry_anchor_is_rejected(self):
        def mutate(record):
            record["layout"]["boss_arena"]["entry_anchor_ids"].append("anchor.missing")
        self.modify(mutate)
        with self.assertRaisesRegex(ValueError, "unknown anchor.missing"):
            self.compile()

    def test_camera_policy_order_is_enforced(self):
        def mutate(record):
            record["layout"]["camera"]["occlusion_policy_order"] = [
                "camera_height", "composition_placement", "local_cutaway"]
        self.modify(mutate)
        with self.assertRaisesRegex(ValueError, "occlusion_policy_order"):
            self.compile()
