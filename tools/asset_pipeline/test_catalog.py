import copy
import hashlib
import json
import shutil
import struct
import tempfile
import unittest
from pathlib import Path

import catalog
import textures

REPO = Path(__file__).resolve().parents[2]


def lod_names(stem):
    base = "SM_" + "".join(part.capitalize() for part in stem.split("_"))
    return base, base + "_LOD1"


def fake_glb(material_names, marker=b"", texture_count=None, lod_nodes=("SM_LOD0", "SM_LOD1"),
             with_textures=True, image_adjust=0):
    material_names = list(material_names)
    if texture_count is None:
        texture_count = len(material_names) * 2
    materials = []
    for index, name in enumerate(material_names):
        material = {"name": name}
        if with_textures:
            material["pbrMetallicRoughness"] = {
                "baseColorTexture": {"index": index * 2},
                "metallicRoughnessTexture": {"index": index * 2 + 1},
            }
        materials.append(material)
    document = {
        "asset": {"version": "2.0"},
        "materials": materials,
        "images": [{"mimeType": "image/png"} for _ in range(max(0, texture_count + image_adjust))],
        "meshes": [{"primitives": [{} for _ in material_names]} for _ in lod_nodes],
        "nodes": [{"name": name, "mesh": index} for index, name in enumerate(lod_nodes)],
    }
    document["extras"] = {"marker": marker.decode("ascii")} if marker else {}
    payload = json.dumps(document, separators=(",", ":")).encode("utf-8")
    payload += b" " * ((4 - len(payload) % 4) % 4)
    body = struct.pack("<II", len(payload), 0x4E4F534A) + payload
    total = 12 + len(body)
    return struct.pack("<4sII", b"glTF", 2, total) + body


class AssetCatalogTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        shutil.copytree(REPO / "shared", self.root / "shared")
        shutil.copytree(REPO / "content", self.root / "content")
        for registry in (self.root / "content/assets").glob("*.json"):
            preview = self.root / catalog.read_json(registry)["preview"]
            preview.parent.mkdir(parents=True, exist_ok=True)
            preview.write_bytes(b"")
        shutil.copytree(REPO / "production/art/assets", self.root / "production/art/assets")
        shutil.copytree(REPO / "production/art/textures", self.root / "production/art/textures")
        shutil.copytree(REPO / "production/generators", self.root / "production/generators")
        self.shrink_texture_specs()
        self.texture_metadata = textures.build_textures(self.root, self.root / "fixture_textures")
        self.entries = catalog.load_registry(self.root)
        self.build_valid_staging()

    def shrink_texture_specs(self):
        for path in (self.root / "production/art/textures").glob("*.json"):
            data = catalog.read_json(path)
            for entry in data["textures"]:
                entry["width"] = 64
                entry["height"] = 64
            path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")

    def spec(self, entry):
        return catalog.read_json(self.root / entry["source"])

    def write_staging(self, staging=None):
        staging = staging or self.root / "staging"
        (staging / "glb").mkdir(parents=True, exist_ok=True)
        (staging / "manifests").mkdir(parents=True, exist_ok=True)
        texture_dir = staging / "textures"
        if texture_dir.exists():
            shutil.rmtree(texture_dir)
        texture_dir.mkdir(parents=True)
        for source in (self.root / "fixture_textures").glob("*.png"):
            shutil.copy(source, texture_dir / source.name)
        for key, entry in self.entries.items():
            spec = self.spec(entry)
            spec_bytes = (self.root / entry["source"]).read_bytes()
            records = sorted(self.texture_metadata[entry["id"]],
                             key=lambda item: (item["material"], item["map"]))
            material_names = sorted({item["material"] for item in records})
            material_count = len(material_names)
            stem = Path(entry["model"]).stem
            nodes = lod_names(stem)
            glb = fake_glb(material_names, texture_count=len(records), lod_nodes=nodes)
            (staging / "glb" / entry["model"]).write_bytes(glb)
            manifest = self.make_manifest(entry, spec, spec_bytes, glb, material_count, records, nodes)
            (staging / "manifests" / entry["manifest"]).write_text(
                json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")

    def material_names(self, asset_id):
        return sorted({item["material"] for item in self.texture_metadata[asset_id]})

    def make_manifest(self, entry, spec, spec_bytes, glb, material_count, records, nodes):
        metrics = {"triangles": 120, "materials": material_count, "vertices": 300,
                   "uv_layers": 1, "bytes": len(glb)}
        bounds = {"min": [-0.5, 0.0, -0.3], "max": [0.5, 1.66, 0.3]}
        if entry["category"] in ("character", "monster"):
            bone_names = sorted(set(spec.get("sockets", [])) | {"root", "hips", "chest"})
            metrics.update({"bones": len(bone_names), "bone_names": bone_names,
                            "sockets": spec.get("sockets", []), "animations": sorted(spec["animations"]),
                            "action_lengths_s": {name: round(action["frames"] / 30.0, 4)
                                                 for name, action in spec["animations"].items()}})
            if entry["category"] == "character":
                height = float(spec.get("geometry", {}).get("height_m", 1.66))
                bounds = {"min": [-0.4, 0.0, -0.3], "max": [0.4, height, 0.35]}
            else:
                height = float(spec["geometry"]["height_m"])
                bounds = {"min": [-0.5, 0.0, -0.5], "max": [0.5, height, 0.5]}
        elif entry["category"] == "equipment":
            metrics["grip_at_origin"] = True
            bounds = {"min": [-0.09, -0.93, -0.05], "max": [0.09, 1.35, 0.05]}
        elif entry["category"] == "environment":
            metrics["collision"] = copy.deepcopy(spec["collision"])
            metrics["passage_clearance_m"] = 1.72
            bounds = {"min": [-1.68, 0.0, -0.58], "max": [1.68, 3.64, 0.55]}
        elif entry["category"] == "feedback":
            bounds = {"min": [-0.37, 0.0, -0.37], "max": [0.37, 1.35, 0.37]}
        budget = copy.deepcopy(spec["budget"])
        lods = [
            {"level": 0, "node": nodes[0], "triangles": 120, "vertices": 300,
             "materials": material_count, "ratio": 1.0, "bounds_m": copy.deepcopy(bounds)},
            {"level": 1, "node": nodes[1], "triangles": 60, "vertices": 150,
             "materials": material_count, "ratio": 0.5, "bounds_m": copy.deepcopy(bounds)},
        ]
        return {
            "schema_version": 1,
            "id": entry["id"],
            "display_name": entry["display_name"],
            "category": entry["category"],
            "version": entry["version"],
            "source": {"path": entry["source"], "sha256": hashlib.sha256(spec_bytes).hexdigest()},
            "generator": entry["generator"],
            "tool": "Blender 4.5.17 LTS",
            "seed": spec["seed"],
            "file": entry["model"],
            "sha256": hashlib.sha256(glb).hexdigest(),
            "bytes": len(glb),
            "units": "m",
            "origin": entry["origin"],
            "bounds_m": bounds,
            "budget": budget,
            "metrics": metrics,
            "textures": [copy.deepcopy(item) for item in records],
            "lods": lods,
        }

    def build_valid_staging(self):
        self.write_staging()

    def edit_manifest(self, asset_name, mutate):
        path = self.root / "staging/manifests" / f"{asset_name}.json"
        data = catalog.read_json(path)
        mutate(data)
        path.write_text(json.dumps(data, indent=2), encoding="utf-8")

    def test_real_registry_and_specs_are_consistent(self):
        registry_files = list((REPO / "content/assets").glob("*.json"))
        self.assertEqual(len(self.entries), len(registry_files))
        equipment = {key for key, entry in self.entries.items() if entry["category"] == "equipment"}
        self.assertGreaterEqual(len(equipment), 23)
        for key, entry in self.entries.items():
            spec, digest = catalog.load_spec(REPO, entry)
            self.assertEqual(spec["id"], key)
            self.assertEqual(entry["origin"], catalog.expected_origin(entry["category"]))
            self.assertEqual(len(digest), 64)
            self.assertTrue((REPO / entry["generator"]).is_file())
        character = self.entries["asset.waywatcher"]
        self.assertEqual(character["attachments"][0]["asset"], "asset.moss_iron_spear")
        self.assertTrue(character["attachments"][0]["default"])
        self.assertTrue({"asset.moss_iron_spear", "asset.lost_moonspine", "asset.crown_moonspine"}.issubset(
            {item["asset"] for item in character["attachments"]}))
        self.assertTrue(equipment.issubset({item["asset"] for item in character["attachments"]}))
        self.assertEqual(self.spec(self.entries["asset.moss_iron_spear"])["attachment_socket"], "weapon_r")
        self.assertEqual({self.entries[key]["category"] for key in
                          ("asset.ash_hound", "asset.barkkin", "asset.crown_lord")},
                         {"monster"})

    def test_compile_is_deterministic_and_separates_views(self):
        records = catalog.validate_staging(self.root, self.root / "staging")
        client, server = catalog.compile_catalog(records)
        again_client, again_server = catalog.compile_catalog(records)
        self.assertEqual((client, server), (again_client, again_server))
        self.assertEqual(client["content_version"], server["content_version"])
        self.assertNotIn("collision", client["assets"]["asset.waygate_arch"])
        self.assertIn("collision", server["assets"]["asset.waygate_arch"])
        self.assertIn("attachments", client["assets"]["asset.waywatcher"])
        self.assertNotIn("attachments", server["assets"]["asset.waywatcher"])
        self.assertEqual(len(client["assets"]["asset.waywatcher"]["lods"]), 2)
        self.assertEqual(len(client["assets"]["asset.waywatcher"]["textures"]), 6)
        male = self.entries["asset.waywatcher"]
        female = self.entries["asset.waywatcher_female"]
        self.assertEqual(female["category"], "character")
        self.assertEqual(female["model"], "waywatcher_female.glb")
        self.assertEqual({fit["socket"] for fit in female["attachments"]},
                         {fit["socket"] for fit in male["attachments"]})
        self.assertEqual(female["attachments"][0]["asset"], "asset.moss_iron_spear")
        self.assertEqual(len(client["assets"]["asset.waywatcher_female"]["lods"]), 2)
        self.assertEqual(len(client["assets"]["asset.waywatcher_female"]["textures"]), 6)
        self.assertTrue((self.root / "staging/glb/waywatcher_female.glb").is_file())
        self.assertEqual(set(client["assets"]["asset.waywatcher_female"]["animations"]),
                         set(client["assets"]["asset.waywatcher"]["animations"]))
        self.assertEqual(client["assets"]["asset.waywatcher_female"]["sockets"],
                         client["assets"]["asset.waywatcher"]["sockets"])
        self.assertNotIn("display_name", server["assets"]["asset.waywatcher"])
        self.assertNotIn("model", server["assets"]["asset.moss_iron_spear"])

    def test_publish_writes_client_catalog_assets_and_report(self):
        records = catalog.validate_staging(self.root, self.root / "staging")
        out = self.root / "out"
        client = self.root / "client"
        client_dir, server_dir, published = catalog.publish(
            self.root, self.root / "staging", out, client, records)
        self.assertEqual(len(published), len(self.entries))
        self.assertTrue((client / "assets/generated/waywatcher.glb").is_file())
        self.assertTrue((client / "generated/assets.json").is_file())
        self.assertTrue((out / "server-assets.json").is_file())
        self.assertTrue((out / "asset-report.json").is_file())
        self.assertEqual(client_dir["content_version"], server_dir["content_version"])
        report = catalog.read_json(out / "asset-report.json")
        self.assertEqual(report["content_version"], client_dir["content_version"])

    def test_duplicate_registry_id_is_rejected(self):
        duplicate = catalog.read_json(self.root / "content/assets/waywatcher.json")
        (self.root / "content/assets/waywatcher_copy.json").write_text(
            json.dumps(duplicate), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "duplicate asset ID"):
            catalog.load_registry(self.root)

    def test_invalid_id_and_missing_provenance_are_rejected(self):
        path = self.root / "content/assets/waywatcher.json"
        data = catalog.read_json(path)
        data["id"] = "asset.wrong"
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "id"):
            catalog.load_registry(self.root)
        data["id"] = "asset.waywatcher\n"
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "waywatcher.json"):
            catalog.load_registry(self.root)
        data["id"] = "asset.waywatcher"
        del data["provenance"]["usage"]
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "usage"):
            catalog.load_registry(self.root)

    def test_approved_asset_requires_reviewer_and_date(self):
        path = self.root / "content/assets/waywatcher.json"
        data = catalog.read_json(path)
        data["review"]["status"] = "approved"
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "reviewer and date"):
            catalog.load_registry(self.root)

    def test_character_attachments_must_be_equipment_with_matching_socket(self):
        path = self.root / "content/assets/waywatcher.json"
        data = catalog.read_json(path)
        data["attachments"][0]["asset"] = "asset.waygate_arch"
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "not equipment"):
            catalog.validate_staging(self.root, self.root / "staging")
        data["attachments"][0]["asset"] = "asset.missing"
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "missing attachment asset"):
            catalog.validate_staging(self.root, self.root / "staging")
        data["attachments"][0]["asset"] = "asset.moss_iron_spear"
        data["attachments"] = data["attachments"][:1]
        data["attachments"][0]["socket"] = "weapon_l"
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "does not accept socket"):
            catalog.validate_staging(self.root, self.root / "staging")

    def test_stale_or_missing_artifact_is_rejected(self):
        glb = self.root / "staging/glb/moss_iron_spear.glb"
        glb.write_bytes(fake_glb(self.material_names("asset.moss_iron_spear"), b"tampered"))
        with self.assertRaisesRegex(ValueError, "does not match its manifest"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        (self.root / "staging/glb/moss_iron_spear.glb").unlink()
        with self.assertRaisesRegex(ValueError, "GLB is missing"):
            catalog.validate_staging(self.root, self.root / "staging")

    def test_source_change_after_generation_is_rejected(self):
        spec_path = self.root / "production/art/assets/moss_iron_spear.json"
        spec_path.write_text(spec_path.read_text() + " ", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "source changed"):
            catalog.validate_staging(self.root, self.root / "staging")

    def test_budget_overflow_and_material_mismatch_are_rejected(self):
        budget = self.spec(self.entries["asset.waywatcher"])["budget"]
        self.edit_manifest("waywatcher", lambda data: data["metrics"].update({"triangles": budget["triangles"] + 1}))
        with self.assertRaisesRegex(ValueError, "exceeds budget"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        self.edit_manifest("waywatcher", lambda data: data["metrics"].update({"materials": budget["materials"] + 1}))
        with self.assertRaisesRegex(ValueError, "exceeds budget"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        (self.root / "staging/glb/waywatcher.glb").write_bytes(
            fake_glb(self.material_names("asset.waywatcher")[:1]))
        def replace_glb(data):
            payload = (self.root / "staging/glb/waywatcher.glb").read_bytes()
            data["sha256"] = hashlib.sha256(payload).hexdigest()
            data["bytes"] = len(payload)
            data["metrics"]["bytes"] = len(payload)
        self.edit_manifest("waywatcher", replace_glb)
        with self.assertRaisesRegex(ValueError, "GLB material count"):
            catalog.validate_staging(self.root, self.root / "staging")

    def test_origin_and_passage_contracts_are_enforced(self):
        def lift_waywatcher(data):
            data["bounds_m"]["min"] = [-0.4, 0.2, -0.3]
            data["lods"][0]["bounds_m"]["min"] = [-0.4, 0.2, -0.3]
        self.edit_manifest("waywatcher", lift_waywatcher)
        with self.assertRaisesRegex(ValueError, "feet must sit"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        self.edit_manifest("moss_iron_spear", lambda data: data["metrics"].update({"grip_at_origin": False}))
        with self.assertRaisesRegex(ValueError, "grip origin"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()

        def narrow_passage(data):
            for proxy in data["metrics"]["collision"]:
                if proxy["name"] == "post_l":
                    proxy["center_m"] = [-1.05, 0.97, 0.0]
            inner_left = -1.05 + 0.36
            inner_right = 1.22 - 0.36
            data["metrics"]["passage_clearance_m"] = inner_right - inner_left
        self.edit_manifest("waygate_arch", narrow_passage)
        with self.assertRaisesRegex(ValueError, "passage clearance"):
            catalog.validate_staging(self.root, self.root / "staging")

    def test_failed_validation_does_not_touch_published_artifacts(self):
        client = self.root / "client"
        catalog.publish(self.root, self.root / "staging", self.root / "out", client,
                        catalog.validate_staging(self.root, self.root / "staging"))
        before = (client / "generated/assets.json").read_bytes()
        model_before = (client / "assets/generated/waywatcher.glb").read_bytes()
        self.edit_manifest("waywatcher", lambda data: data["metrics"].update({"triangles": 99999}))
        with self.assertRaises(ValueError):
            catalog.validate_staging(self.root, self.root / "staging")
        self.assertEqual((client / "generated/assets.json").read_bytes(), before)
        self.assertEqual((client / "assets/generated/waywatcher.glb").read_bytes(), model_before)

    def test_texture_contract_is_validated(self):
        spec_path = self.root / "production/art/textures/moss_iron_spear.json"
        data = catalog.read_json(spec_path)
        data["textures"][1]["color_space"] = "srgb"
        spec_path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "must use linear colour space"):
            catalog.load_registry(self.root)

    def test_texture_artifacts_and_materials_are_validated(self):
        texture = self.root / "staging/textures/moss_iron_spear_wood_albedo.png"
        original = texture.read_bytes()
        texture.write_bytes(original[:-1] + bytes([original[-1] ^ 1]))
        with self.assertRaisesRegex(ValueError, "texture does not match its manifest record"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        (self.root / "staging/textures/moss_iron_spear_wood_albedo.png").unlink()
        with self.assertRaisesRegex(ValueError, "staged texture file is missing"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        self.edit_manifest("moss_iron_spear", lambda data: data["textures"].pop())
        with self.assertRaisesRegex(ValueError, "textures do not match the texture specification"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        names = self.material_names("asset.moss_iron_spear")
        glb_path = self.root / "staging/glb/moss_iron_spear.glb"
        glb_path.write_bytes(fake_glb(names, texture_count=1, lod_nodes=lod_names("moss_iron_spear")))
        def replace_glb(data):
            payload = glb_path.read_bytes()
            data["sha256"] = hashlib.sha256(payload).hexdigest()
            data["bytes"] = len(payload)
            data["metrics"]["bytes"] = len(payload)
        self.edit_manifest("moss_iron_spear", replace_glb)
        with self.assertRaisesRegex(ValueError, "embedded image count"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        glb_path.write_bytes(fake_glb(names, with_textures=False, lod_nodes=lod_names("moss_iron_spear")))
        self.edit_manifest("moss_iron_spear", replace_glb)
        with self.assertRaisesRegex(ValueError, "lacks textures"):
            catalog.validate_staging(self.root, self.root / "staging")

    def test_lod_contract_is_validated(self):
        def set_lod(index, **updates):
            def mutate(data):
                data["lods"][index].update(updates)
            return mutate
        self.edit_manifest("waywatcher", set_lod(1, triangles=96, ratio=0.8))
        lod_budget = self.spec(self.entries["asset.waywatcher"])["budget"]["lod1_max_ratio"]
        with self.assertRaisesRegex(ValueError, f"exceeds budget {lod_budget}"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        self.edit_manifest("waywatcher", set_lod(1, ratio=0.4))
        with self.assertRaisesRegex(ValueError, "ratio is inconsistent"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        self.edit_manifest("waywatcher", set_lod(1, node="SM_Missing_LOD1"))
        with self.assertRaisesRegex(ValueError, "LOD node SM_Missing_LOD1 is missing"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        def drift(data):
            data["lods"][1]["bounds_m"]["max"][1] += 0.4
        self.edit_manifest("waywatcher", drift)
        with self.assertRaisesRegex(ValueError, "bounds diverge"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        self.edit_manifest("waywatcher", set_lod(0, triangles=121))
        with self.assertRaisesRegex(ValueError, "LOD0 does not match manifest metrics"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        self.edit_manifest("waywatcher", set_lod(0, ratio=0.9))
        with self.assertRaisesRegex(ValueError, "LOD0 ratio or bounds"):
            catalog.validate_staging(self.root, self.root / "staging")

    def test_missing_or_mismatched_texture_spec_is_rejected(self):
        path = self.root / "content/assets/feedback_pickup.json"
        data = catalog.read_json(path)
        data["texture_spec"] = "production/art/textures/waygate_arch.json"
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "texture_spec must be production/art/textures/feedback_pickup.json"):
            catalog.load_registry(self.root)
        data["texture_spec"] = "production/art/textures/feedback_pickup.json"
        path.write_text(json.dumps(data), encoding="utf-8")
        (self.root / "production/art/textures/feedback_pickup.json").unlink()
        with self.assertRaisesRegex(ValueError, "texture_spec does not exist"):
            catalog.load_registry(self.root)

    def test_weapon_fits_require_one_default_per_socket(self):
        path = self.root / "content/assets/waywatcher.json"
        original = catalog.read_json(path)
        for item in original["attachments"]:
            item["default"] = False
        path.write_text(json.dumps(original), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "needs a default fit"):
            catalog.load_registry(self.root)
        data = json.loads(json.dumps(original))
        for item in data["attachments"]:
            item["default"] = True
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "duplicate default attachment"):
            catalog.load_registry(self.root)
        data = json.loads(json.dumps(original))
        data["attachments"][0]["default"] = True
        data["attachments"].append(dict(data["attachments"][1]))
        data["attachments"][-1]["asset"] = "asset.lost_moonspine"
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "duplicate attachment fit"):
            catalog.load_registry(self.root)

    def test_rigged_action_lengths_are_validated(self):
        self.edit_manifest("waywatcher", lambda data: data["metrics"]["action_lengths_s"].update({"idle": 0.5}))
        with self.assertRaisesRegex(ValueError, "action idle length does not match"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        self.edit_manifest("barkkin", lambda data: data["metrics"]["animations"].remove("death"))
        with self.assertRaisesRegex(ValueError, "exported animations do not match the spec"):
            catalog.validate_staging(self.root, self.root / "staging")
        self.write_staging()
        def drop_length(data):
            del data["metrics"]["action_lengths_s"]["move"]
        self.edit_manifest("crown_lord", drop_length)
        with self.assertRaisesRegex(ValueError, "action lengths must cover every exported animation"):
            catalog.validate_staging(self.root, self.root / "staging")

    def test_duplicate_json_property_is_rejected(self):
        path = self.root / "staging/manifests/waywatcher.json"
        text = path.read_text(encoding="utf-8")
        path.write_text(text[:-2] + ',\n  "version": 1\n}\n', encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "duplicate JSON property"):
            catalog.validate_staging(self.root, self.root / "staging")


if __name__ == "__main__":
    unittest.main()
