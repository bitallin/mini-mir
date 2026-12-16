import copy
import hashlib
import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from asset_manifest import AssetError, build_manifest, load_spec, parse_glb, validate_manifest, write_manifest

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]


def glb_document(triangles=3, meshes=1, material_names=("paint",)):
    if triangles % meshes:
        raise ValueError("fixture triangles must split evenly across meshes")
    per_mesh = triangles // meshes
    doc = {
        "asset": {"version": "2.0"},
        "accessors": [{"count": per_mesh * 3} for _ in range(meshes)],
        "meshes": [{"primitives": [{"attributes": {"POSITION": index}}]} for index in range(meshes)],
        "materials": [{"name": name} for name in material_names],
        "nodes": [{"mesh": index} for index in range(meshes)],
    }
    return json.dumps(doc, separators=(",", ":")).encode("utf-8")


def glb_bytes(triangles=3, meshes=1, material_names=("paint",)):
    doc = glb_document(triangles=triangles, meshes=meshes, material_names=material_names)
    padded = doc + b" " * ((4 - len(doc) % 4) % 4)
    size = 12 + 8 + len(padded)
    return struct.pack("<4sII", b"glTF", 2, size) + struct.pack("<II", len(padded), 0x4E4F534A) + padded


class AssetManifestTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.repo = self.root / "repo"
        self.repo.mkdir()
        (self.repo / "generator.py").write_text("# generator\n", encoding="utf-8")
        self.spec = {
            "schema_version": 1,
            "generator": "generator.py",
            "status": "candidate",
            "rights": "internal test",
            "seeds": {"scene": 7},
            "sources": ["generator.py"],
            "components": {
                "asset.test.set": {
                    "kind": "environment_kit",
                    "group_prefixes": ["Set"],
                    "budget": {"triangles": 100, "materials": 2},
                },
                "asset.test.hero": {
                    "kind": "character",
                    "group_prefixes": ["Hero"],
                    "budget": {"triangles": 50, "materials": 2},
                },
            },
            "bundles": {
                "demo": {
                    "id": "preview.test",
                    "args": [],
                    "artifact": "scene.glb",
                    "components": ["asset.test.set", "asset.test.hero"],
                    "budget": {"triangles": 150, "materials": 4, "meshes": 4, "bytes": 65536},
                },
            },
        }
        self.glb = self.root / "scene.glb"
        self.glb.write_bytes(glb_bytes(triangles=12, meshes=3, material_names=("paint", "glow", "stone")))
        self.groups = {
            "Set": {"meshes": 1, "triangles": 8, "materials": ["stone"]},
            "Hero": {"meshes": 2, "triangles": 4, "materials": ["glow", "paint"]},
        }

    def build(self, spec=None, groups=None, args=()):
        return build_manifest(spec or self.spec, "demo", list(args), "Blender test",
                              self.repo, groups or self.groups, self.glb)

    def test_build_manifest_is_deterministic_and_valid(self):
        manifest = self.build()
        self.assertEqual(manifest, self.build())
        self.assertEqual(manifest["asset_id"], "preview.test")
        self.assertEqual(manifest["metrics"], {"triangles": 12, "meshes": 3, "materials": 3,
                                               "bytes": len(self.glb.read_bytes())})
        self.assertEqual(manifest["components"][1]["groups"], ["Hero"])
        self.assertEqual(manifest["artifact"]["gltf"]["version"], "2.0")
        manifest_path = self.root / "scene.asset.json"
        write_manifest(manifest_path, manifest)
        self.assertEqual(json.loads(manifest_path.read_text(encoding="utf-8")), manifest)
        validate_manifest(self.spec, manifest, base_dir=self.root, repo_root=self.repo)

    def test_unknown_group_is_rejected(self):
        groups = copy.deepcopy(self.groups)
        groups["Extra"] = {"meshes": 1, "triangles": 1, "materials": ["paint"]}
        with self.assertRaisesRegex(AssetError, "unexpected groups"):
            self.build(groups=groups)

    def test_missing_component_group_is_rejected(self):
        groups = {"Set": self.groups["Set"]}
        with self.assertRaisesRegex(AssetError, "matched no groups"):
            self.build(groups=groups)

    def test_component_and_bundle_budgets_are_enforced(self):
        groups = copy.deepcopy(self.groups)
        groups["Hero"]["triangles"] = 51
        with self.assertRaisesRegex(AssetError, "asset.test.hero triangles 51 exceeds budget 50"):
            self.build(groups=groups)
        spec = copy.deepcopy(self.spec)
        spec["components"]["asset.test.hero"]["budget"]["triangles"] = 100
        spec["bundles"]["demo"]["budget"]["triangles"] = 11
        with self.assertRaisesRegex(AssetError, "preview.test triangles 12 exceeds budget 11"):
            self.build(spec=spec)

    def test_glb_mismatch_and_bad_glb_are_rejected(self):
        self.glb.write_bytes(glb_bytes(triangles=9, meshes=3, material_names=("paint", "glow", "stone")))
        with self.assertRaisesRegex(AssetError, "exported GLB does not match"):
            self.build()
        self.glb.write_bytes(b"not a glb")
        with self.assertRaisesRegex(AssetError, "truncated GLB"):
            self.build()

    def test_tampered_manifest_and_artifact_are_rejected(self):
        manifest = self.build()
        broken = copy.deepcopy(manifest)
        broken["components"][0]["metrics"]["triangles"] += 1
        with self.assertRaisesRegex(AssetError, "components do not match"):
            validate_manifest(self.spec, broken, base_dir=self.root, repo_root=self.repo)
        broken = copy.deepcopy(manifest)
        broken["artifact"]["gltf"]["triangles"] += 1
        with self.assertRaisesRegex(AssetError, "glTF geometry does not match"):
            validate_manifest(self.spec, broken, base_dir=self.root, repo_root=self.repo)
        broken = copy.deepcopy(manifest)
        broken["sources"][0]["sha256"] = "0" * 64
        with self.assertRaisesRegex(AssetError, "source hash mismatch"):
            validate_manifest(self.spec, broken, base_dir=self.root, repo_root=self.repo)
        self.glb.write_bytes(glb_bytes(triangles=9, meshes=3, material_names=("paint", "glow", "stone")))
        with self.assertRaisesRegex(AssetError, "artifact bytes or checksum"):
            validate_manifest(self.spec, manifest, base_dir=self.root, repo_root=self.repo)

    def test_missing_source_and_wrong_args_are_rejected(self):
        (self.repo / "generator.py").unlink()
        with self.assertRaisesRegex(AssetError, "missing source"):
            self.build()
        (self.repo / "generator.py").write_text("# generator\n", encoding="utf-8")
        with self.assertRaisesRegex(AssetError, "generator args"):
            self.build(args=["--trial"])

    def test_duplicate_json_property_is_rejected_in_spec(self):
        spec_path = self.root / "spec.json"
        spec_path.write_text('{"schema_version": 1, "schema_version": 1}', encoding="utf-8")
        with self.assertRaisesRegex(AssetError, "duplicate JSON property"):
            load_spec(spec_path)

    def test_checked_in_spec_loads_with_expected_modes(self):
        spec = load_spec(HERE / "assets.json")
        self.assertEqual(set(spec["bundles"]), {"nightfall", "trial", "field"})
        self.assertEqual(spec["bundles"]["field"]["id"], "preview.field")
        self.assertIn("asset.nightfall.ash_hound", spec["bundles"]["field"]["components"])
        self.assertNotIn("asset.nightfall.ash_hound", spec["bundles"]["nightfall"]["components"])


if __name__ == "__main__":
    unittest.main()
