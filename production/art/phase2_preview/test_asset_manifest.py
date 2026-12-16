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


def glb_bytes(triangles=3, meshes=1, material_names=("paint",), *, degenerate=False,
              with_normal=True, with_color=True, nonfinite=False):
    if triangles % meshes:
        raise ValueError("fixture triangles must split evenly across meshes")
    per_mesh = triangles // meshes
    binary = bytearray()
    views = []
    accessors = []

    def add_accessor(payload, component_type, count, type_name):
        while len(binary) % 4:
            binary.append(0)
        offset = len(binary)
        binary.extend(payload)
        views.append({"buffer": 0, "byteOffset": offset, "byteLength": len(payload)})
        accessors.append({"bufferView": len(views) - 1, "componentType": component_type,
                          "count": count, "type": type_name})
        return len(accessors) - 1

    gltf_meshes = []
    for mesh_index in range(meshes):
        positions = []
        for tri in range(per_mesh):
            if degenerate and mesh_index == 0 and tri == 0:
                positions.extend([(float(tri), 0.0, 0.0), (float(tri + 1), 0.0, 0.0), (float(tri + 1), 0.0, 0.0)])
            else:
                positions.extend([(float(tri), 0.0, 0.0), (float(tri + 1), 0.0, 0.0), (float(tri), 0.0, 1.0)])
        if nonfinite and mesh_index == 0:
            x, y, z = positions[0]
            positions[0] = (x, float("nan"), z)
        position_accessor = add_accessor(
            b"".join(struct.pack("<3f", *point) for point in positions), 5126, len(positions), "VEC3")
        attributes = {"POSITION": position_accessor}
        if with_normal:
            normal_payload = b"".join(struct.pack("<3f", 0.0, 0.0, 1.0) for _ in positions)
            attributes["NORMAL"] = add_accessor(normal_payload, 5126, len(positions), "VEC3")
        if with_color:
            color_payload = b"".join(struct.pack("<4H", 65535, 65535, 65535, 65535) for _ in positions)
            attributes["COLOR_0"] = add_accessor(color_payload, 5123, len(positions), "VEC4")
        gltf_meshes.append({"primitives": [{
            "attributes": attributes,
            "material": mesh_index % len(material_names),
        }]})
    while len(binary) % 4:
        binary.append(0)
    document = {
        "asset": {"version": "2.0"},
        "buffers": [{"byteLength": len(binary)}],
        "bufferViews": views,
        "accessors": accessors,
        "meshes": gltf_meshes,
        "materials": [{"name": name} for name in material_names],
        "nodes": [{"mesh": index} for index in range(meshes)],
    }
    json_chunk = json.dumps(document, separators=(",", ":")).encode("utf-8")
    json_chunk += b" " * ((4 - len(json_chunk) % 4) % 4)
    binary_chunk = bytes(binary)
    size = 12 + 8 + len(json_chunk) + 8 + len(binary_chunk)
    return (struct.pack("<4sII", b"glTF", 2, size) + struct.pack("<II", len(json_chunk), 0x4E4F534A)
            + json_chunk + struct.pack("<II", len(binary_chunk), 0x004E4942) + binary_chunk)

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
        self.assertEqual(manifest["artifact"]["gltf"]["vertices"], 36)
        self.assertEqual(manifest["artifact"]["gltf"]["degenerate_triangles"], 0)
        self.assertEqual(manifest["artifact"]["gltf"]["bounds_m"]["max"], [4.0, 0.0, 1.0])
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

    def test_glb_geometry_integrity_is_enforced(self):
        self.glb.write_bytes(glb_bytes(triangles=12, meshes=3, material_names=("glow", "paint", "stone"),
                                       degenerate=True))
        with self.assertRaisesRegex(AssetError, "degenerate triangles"):
            self.build()
        path = self.root / "bad.glb"
        path.write_bytes(glb_bytes(with_normal=False))
        with self.assertRaisesRegex(AssetError, "missing NORMAL"):
            parse_glb(path)
        path.write_bytes(glb_bytes(material_names=("paint",), with_color=False))
        with self.assertRaisesRegex(AssetError, "requires COLOR_0"):
            parse_glb(path)
        path.write_bytes(glb_bytes(nonfinite=True))
        with self.assertRaisesRegex(AssetError, "non-finite vertex"):
            parse_glb(path)

    def test_checked_in_spec_loads_with_expected_modes(self):
        spec = load_spec(HERE / "assets.json")
        self.assertEqual(set(spec["bundles"]), {"nightfall", "trial", "field"})
        self.assertEqual(spec["bundles"]["field"]["id"], "preview.field")
        self.assertIn("asset.nightfall.ash_hound", spec["bundles"]["field"]["components"])
        self.assertNotIn("asset.nightfall.ash_hound", spec["bundles"]["nightfall"]["components"])


if __name__ == "__main__":
    unittest.main()
