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
        self.assertEqual(server["maps"][key]["interest_radius_m"], self.record["interest_radius_m"])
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

    def test_non_positive_interest_radius_is_rejected(self):
        self.write_map(interest_radius_m=0)
        with self.assertRaisesRegex(ValueError, "fixture.json"):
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
