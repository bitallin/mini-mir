import hashlib
import json
import os
import shutil
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

import textures

REPO = Path(__file__).resolve().parents[2]
BLENDER = os.environ.get("BLENDER_BIN", "blender")
PROTOTYPE_DIR = REPO / "production/art/prototypes/warrior"
SPEC = PROTOTYPE_DIR / "spec.json"
GENERATOR = REPO / "production/generators/warrior_prototype.py"
EXTERNAL_ROOT = PROTOTYPE_DIR / "external/quaternius"
SOURCE_MANIFEST = EXTERNAL_ROOT / "SOURCE.json"

EXPECTED_ACTIONS = {
    "idle": 2.5,
    "move": 28 / 30,
    "attack": 0.5,
    "hit": 10 / 30,
    "death": 2.4,
    "interact": 2.0,
}
REQUIRED_BONES = [
    "pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head",
    "upperarm_r", "lowerarm_r", "hand_r", "upperarm_l", "lowerarm_l", "hand_l",
    "thigh_r", "calf_r", "foot_r", "thigh_l", "calf_l", "foot_l",
    "weapon_r", "cape_01", "cape_02", "cape_03", "tabard_01", "tabard_02",
]
EXPECTED_MATERIALS = [
    "WarriorSkin", "WarriorHair", "WarriorEyes", "WarriorSteel", "WarriorBrass",
    "WarriorLeather", "WarriorCloth", "WarriorBlade", "WarriorEmber",
]
ARMOR_MATERIALS = {
    "WarriorSteel", "WarriorBrass", "WarriorLeather", "WarriorCloth",
    "WarriorBlade", "WarriorEmber",
}
REQUIRED_ATTRIBUTES = {"POSITION", "NORMAL", "TEXCOORD_0", "COLOR_0", "JOINTS_0", "WEIGHTS_0"}
ALLOWED_PROTOTYPE_SUFFIXES = {
    ".json", ".md", ".txt", ".gltf", ".bin", ".glb", ".png", ".jpg", ".gd",
    ".tscn", ".godot", ".sh", ".py",
}
FORBIDDEN_MIR2_SUFFIXES = {".wil", ".wix", ".wzl", ".wzx", ".bmp", ".spr", ".dat", ".pak", ".pas"}


def blender_available():
    return bool(shutil.which(BLENDER)) or Path(BLENDER).is_file()


def read_glb(path):
    payload = Path(path).read_bytes()
    if payload[:4] != b"glTF" or len(payload) < 20:
        raise AssertionError("not a binary GLB")
    version, total = struct.unpack_from("<II", payload, 4)
    if version != 2 or total != len(payload):
        raise AssertionError("unexpected GLB header")
    offset = 12
    document = None
    while offset < len(payload):
        length, chunk_type = struct.unpack_from("<II", payload, offset)
        chunk = payload[offset + 8:offset + 8 + length]
        if chunk_type == 0x4E4F534A:
            document = json.loads(chunk.decode("utf-8"))
        offset += 8 + length
    if offset != len(payload) or document is None:
        raise AssertionError("malformed GLB chunks")
    return payload, document


def glb_bounds(document, mesh_index):
    """Godot-axis bounds from glTF POSITION accessor min/max (glTF is Y-up, +Z forward)."""
    mins = [float("inf")] * 3
    maxs = [float("-inf")] * 3
    mesh = document["meshes"][mesh_index]
    for primitive in mesh["primitives"]:
        accessor = document["accessors"][primitive["attributes"]["POSITION"]]
        for axis in range(3):
            mins[axis] = min(mins[axis], accessor["min"][axis])
            maxs[axis] = max(maxs[axis], accessor["max"][axis])
    return {"min": mins, "max": maxs}


def glb_mesh_triangles(document, mesh_index):
    total = 0
    mesh = document["meshes"][mesh_index]
    for primitive in mesh["primitives"]:
        accessor = document["accessors"][primitive["indices"]]
        total += accessor["count"] // 3
    return total


class WarriorSourceTests(unittest.TestCase):
    def test_vendored_sources_match_manifest_and_are_cc0(self):
        snapshot = json.loads(SOURCE_MANIFEST.read_text(encoding="utf-8"))
        files = snapshot["files"]
        self.assertTrue(files)
        for asset in snapshot["assets"]:
            self.assertEqual(asset["license"], "CC0-1.0")
            self.assertEqual(asset["author"], "Quaternius")
            self.assertIn("quaternius.com", asset["original_url"])
        for rel, record in files.items():
            payload = (EXTERNAL_ROOT / rel).read_bytes()
            self.assertEqual(len(payload), record["bytes"], rel)
            self.assertEqual(hashlib.sha256(payload).hexdigest(), record["sha256"], rel)
        actual = {
            path.relative_to(EXTERNAL_ROOT).as_posix()
            for path in EXTERNAL_ROOT.rglob("*") if path.is_file()
        }
        self.assertEqual(actual - {"SOURCE.json"}, set(files))
        for license_name in ("LICENSE_UBC.txt", "LICENSE_UAL.txt"):
            text = (EXTERNAL_ROOT / license_name).read_text(encoding="utf-8")
            self.assertIn("CC0", text)

    def test_no_mir2_assets_are_bundled(self):
        for path in PROTOTYPE_DIR.rglob("*"):
            if not path.is_file():
                continue
            suffix = path.suffix.lower()
            self.assertNotIn(suffix, FORBIDDEN_MIR2_SUFFIXES, str(path))
            self.assertIn(suffix, ALLOWED_PROTOTYPE_SUFFIXES, str(path))
            self.assertNotIn("mir2", path.name.lower())
        snapshot = SOURCE_MANIFEST.read_text(encoding="utf-8")
        self.assertNotIn("mir2", snapshot.lower())
        spec = json.loads(SPEC.read_text(encoding="utf-8"))
        self.assertIn("CC0 1.0", spec["rights"])
        self.assertIn("Mini Legend original", spec["rights"])
        self.assertIn("Mir2", spec["animations"]["attack"]["source"])
        doc = GENERATOR.read_text(encoding="utf-8")
        self.assertIn("no Mir2 assets copied", doc)

    def test_spec_mir_attack_timing_contract(self):
        spec = json.loads(SPEC.read_text(encoding="utf-8"))
        self.assertEqual(spec["id"], "prototype.warrior")
        attack = spec["animations"]["attack"]
        self.assertFalse(attack["loop"])
        ref = attack["reference"]
        self.assertEqual(ref["directions"], 8)
        self.assertEqual(ref["frames"], 6)
        self.assertEqual(ref["frame_time_ms"], 85)
        self.assertEqual(ref["total_ms"], 510)
        self.assertEqual(ref["impact_frame"], 3)
        self.assertEqual(ref["impact_ms"], 255)
        self.assertEqual(ref["prototype_fps"], 30)
        self.assertEqual(attack["frames"], 15)
        self.assertEqual(ref["prototype_duration_ms"], 500)
        self.assertEqual(ref["prototype_impact_frame"], 8)
        self.assertAlmostEqual(ref["prototype_impact_ms"], 8 / 30 * 1000, delta=1.0)
        self.assertLessEqual(abs(ref["prototype_duration_ms"] - ref["total_ms"]), 30)
        self.assertLessEqual(abs(ref["prototype_impact_ms"] - ref["impact_ms"]), 20)
        self.assertEqual(ref["key_frames"], [0, 3, 5, 8, 10, 13, 15])
        for name, expected in [("idle", (75, True)), ("move", (28, True)),
                               ("hit", (10, False)), ("death", (72, False)),
                               ("interact", (60, False))]:
            self.assertEqual(spec["animations"][name]["frames"], expected[0])
            self.assertEqual(spec["animations"][name]["loop"], expected[1])

    def test_prototype_textures_are_deterministic_and_valid(self):
        spec = json.loads(SPEC.read_text(encoding="utf-8"))
        materials = {}
        for entry in spec["textures"]:
            first = textures.render_texture(entry)
            second = textures.render_texture(entry)
            self.assertEqual(first, second, entry["name"])
            info = textures.png_info(first)
            self.assertEqual((info["width"], info["height"], info["channels"]),
                             (entry["width"], entry["height"], "RGB"))
            self.assertLessEqual(max(entry["width"], entry["height"]), spec["budget"]["texture_max_px"])
            self.assertIn(entry["width"], textures.POWER_OF_TWO)
            materials.setdefault(entry["material"], set()).add(entry["map"])
        self.assertEqual(set(materials), ARMOR_MATERIALS)
        for material, maps in materials.items():
            self.assertEqual(maps, {"albedo", "orm"}, material)


@unittest.skipUnless(blender_available(), "Blender is required for warrior prototype builds")
class WarriorGeneratorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.work.cleanup)
        cls.out = Path(cls.work.name) / "build_a"
        result = cls.run_build(SPEC, cls.out)
        if result.returncode != 0:
            raise AssertionError(result.stdout + result.stderr)
        cls.glb = cls.out / "warrior_prototype.glb"
        cls.manifest_path = cls.out / "warrior_prototype.json"
        cls.textures_dir = cls.out / "textures"
        cls.payload = cls.glb.read_bytes()
        cls.manifest = json.loads(cls.manifest_path.read_text(encoding="utf-8"))

    @classmethod
    def run_build(cls, spec_path, out_dir, glb=None, manifest=None):
        out_dir = Path(out_dir)
        out_dir.mkdir(parents=True, exist_ok=True)
        glb = glb or out_dir / "warrior_prototype.glb"
        manifest = manifest or out_dir / "warrior_prototype.json"
        command = [
            BLENDER, "--background", "--factory-startup", "--python-exit-code", "1",
            "--python", str(GENERATOR), "--",
            str(spec_path), str(glb), str(manifest), str(out_dir / "textures"),
        ]
        return subprocess.run(command, cwd=REPO, capture_output=True, text=True, timeout=240)

    def run_negative_spec(self, mutate):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        spec_path = Path(temp.name) / "spec.json"
        original = json.loads(SPEC.read_text(encoding="utf-8"))
        mutate(original)
        spec_path.write_text(json.dumps(original, ensure_ascii=False, indent=2), encoding="utf-8")
        return self.run_build(spec_path, Path(temp.name) / "out")

    def test_repeated_builds_are_byte_identical(self):
        second = self.run_build(SPEC, Path(self.work.name) / "build_b")
        self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
        other_dir = Path(self.work.name) / "build_b"
        self.assertEqual(self.payload, (other_dir / "warrior_prototype.glb").read_bytes())
        self.assertEqual(self.manifest,
                         json.loads((other_dir / "warrior_prototype.json").read_text(encoding="utf-8")))

    def test_manifest_contract_budgets_and_sources(self):
        manifest = self.manifest
        self.assertEqual(manifest["id"], "prototype.warrior")
        self.assertEqual(manifest["file"], "warrior_prototype.glb")
        self.assertEqual(manifest["generator"], "production/generators/warrior_prototype.py")
        self.assertTrue(manifest["tool"].startswith("Blender "))
        self.assertEqual(manifest["source"]["path"], "production/art/prototypes/warrior/spec.json")
        self.assertEqual(manifest["source"]["sha256"], hashlib.sha256(SPEC.read_bytes()).hexdigest())
        self.assertEqual(manifest["sha256"], hashlib.sha256(self.payload).hexdigest())
        self.assertEqual(manifest["bytes"], len(self.payload))

        metrics = manifest["metrics"]
        budget = manifest["budget"]
        self.assertLessEqual(metrics["triangles"], budget["triangles"])
        self.assertLessEqual(metrics["materials"], budget["materials"])
        self.assertLessEqual(metrics["bones"], budget["bones"])
        self.assertLessEqual(metrics["bytes"], budget["bytes"])
        self.assertEqual(metrics["bytes"], len(self.payload))
        self.assertEqual(metrics["materials"], len(EXPECTED_MATERIALS))
        self.assertEqual(metrics["uv_layers"], 1)
        self.assertEqual(sorted(metrics["animations"]), sorted(EXPECTED_ACTIONS))
        self.assertEqual(metrics["loop_actions"], {
            "idle": True, "move": True, "attack": False,
            "hit": False, "death": False, "interact": False,
        })
        self.assertEqual(metrics["sockets"], ["weapon_r"])
        for bone in REQUIRED_BONES:
            self.assertIn(bone, metrics["bone_names"])
        for name, expected in EXPECTED_ACTIONS.items():
            self.assertAlmostEqual(metrics["action_lengths_s"][name], expected, delta=0.001)
        spec = json.loads(SPEC.read_text(encoding="utf-8"))
        self.assertEqual(metrics["attack_reference"],
                         spec["animations"]["attack"]["reference"])
        self.assertEqual(manifest["external_sources"]["manifest"],
                         "production/art/prototypes/warrior/external/quaternius/SOURCE.json")
        self.assertIn("CC0-1.0", manifest["external_sources"]["base"])
        self.assertIn("CC0-1.0", manifest["external_sources"]["animations"])
        self.assertIn("no Mir2 assets copied",
                      manifest["external_sources"]["attack_reference"])

        lods = manifest["lods"]
        self.assertEqual(len(lods), 2)
        self.assertEqual([lod["node"] for lod in lods], ["SM_Warrior", "SM_Warrior_LOD1"])
        self.assertEqual(lods[0]["triangles"], metrics["triangles"])
        self.assertLess(lods[1]["triangles"], lods[0]["triangles"])
        self.assertLessEqual(lods[1]["ratio"], budget["lod1_max_ratio"])
        self.assertAlmostEqual(lods[1]["triangles"] / lods[0]["triangles"], lods[1]["ratio"], delta=0.001)
        for lod in lods:
            mins, maxs = lod["bounds_m"]["min"], lod["bounds_m"]["max"]
            height = maxs[1] - mins[1]
            self.assertGreater(height, 1.75)
            self.assertLess(height, 2.15)
            self.assertLess(abs(mins[1]), 0.08)
        for axis in range(3):
            self.assertAlmostEqual(lods[0]["bounds_m"]["min"][axis], lods[1]["bounds_m"]["min"][axis], delta=0.15)
            self.assertAlmostEqual(lods[0]["bounds_m"]["max"][axis], lods[1]["bounds_m"]["max"][axis], delta=0.15)

        procedural = [t for t in manifest["textures"] if t["origin"] == "procedural-original"]
        base = [t for t in manifest["textures"] if t["origin"] == "quaternius-ubc-cc0"]
        self.assertEqual(len(procedural), 12)
        self.assertEqual(len(base), 4)
        for record in procedural:
            path = self.textures_dir / record["name"]
            data = path.read_bytes()
            self.assertEqual(hashlib.sha256(data).hexdigest(), record["sha256"])
            self.assertEqual(len(data), record["bytes"])
            self.assertLessEqual(max(record["width"], record["height"]), budget["texture_max_px"])
        self.assertEqual({t["material"] for t in procedural}, ARMOR_MATERIALS)

    def test_glb_contract_bones_meshes_materials_and_animations(self):
        payload, document = read_glb(self.glb)
        self.assertEqual(payload, self.payload)
        self.assertEqual(document["asset"]["version"], "2.0")
        nodes = document["nodes"]
        names = {node.get("name"): index for index, node in enumerate(nodes)}
        parents = {}
        for index, node in enumerate(nodes):
            for child in node.get("children", []):
                parents[child] = index
        for name in REQUIRED_BONES + ["SM_Warrior", "SM_Warrior_LOD1"]:
            self.assertIn(name, names)
        self.assertEqual(nodes[parents[names["weapon_r"]]]["name"], "hand_r")
        self.assertEqual(len(document["skins"]), 1)
        joints = document["skins"][0]["joints"]
        joint_names = {nodes[joint]["name"] for joint in joints}
        self.assertEqual(len(joints), self.manifest["metrics"]["bones"])
        self.assertEqual(joint_names, set(self.manifest["metrics"]["bone_names"]))

        self.assertEqual([m.get("name") for m in document["materials"]], EXPECTED_MATERIALS)
        textured = sum(1 for m in document["materials"]
                       if "baseColorTexture" in m.get("pbrMetallicRoughness", {}))
        self.assertGreaterEqual(textured, 8)
        self.assertGreaterEqual(len(document["images"]), 10)
        self.assertEqual(len(document["images"]), len(self.manifest["textures"]))
        self.assertTrue(all(image.get("mimeType") in {"image/png", "image/jpeg"}
                            for image in document["images"]))
        self.assertEqual(len(document["meshes"]), 2)
        for mesh_index, expected_triangles in [
            (document["meshes"].index(next(m for m in document["meshes"]
                                           if m.get("name") == "SM_Warrior")),
             self.manifest["lods"][0]["triangles"]),
            (document["meshes"].index(next(m for m in document["meshes"]
                                           if m.get("name") == "SM_Warrior_LOD1")),
             self.manifest["lods"][1]["triangles"]),
        ]:
            mesh = document["meshes"][mesh_index]
            self.assertEqual(len(mesh["primitives"]), len(EXPECTED_MATERIALS))
            for primitive in mesh["primitives"]:
                attributes = set(primitive["attributes"])
                self.assertTrue(REQUIRED_ATTRIBUTES.issubset(attributes), attributes)
                self.assertNotIn("TEXCOORD_1", attributes)
                self.assertNotIn("COLOR_1", attributes)
            self.assertEqual(glb_mesh_triangles(document, mesh_index), expected_triangles)

        lod0_mesh = document["meshes"].index(next(m for m in document["meshes"]
                                                  if m.get("name") == "SM_Warrior"))
        bounds = glb_bounds(document, lod0_mesh)
        for key in ("min", "max"):
            for axis in range(3):
                self.assertAlmostEqual(bounds[key][axis], self.manifest["bounds_m"][key][axis], delta=0.02)

        animations = {animation["name"]: animation for animation in document["animations"]}
        self.assertEqual(set(animations), set(EXPECTED_ACTIONS))
        for name, animation in animations.items():
            duration = max(document["accessors"][sampler["input"]]["max"][0]
                           for sampler in animation["samplers"])
            self.assertAlmostEqual(duration, EXPECTED_ACTIONS[name], delta=0.02, msg=name)
        attack = animations["attack"]
        self.assertGreaterEqual(len(attack["channels"]), 50)
        attack_targets = {nodes[channel["target"]["node"]].get("name") for channel in attack["channels"]}
        for bone in ["pelvis", "spine_03", "upperarm_r", "lowerarm_r", "hand_r",
                     "cape_03", "tabard_02"]:
            self.assertIn(bone, attack_targets)
        # Mir2 HA ActHit alignment: 6 x 85 ms = 510 ms, impact at frame 3 / 255 ms.
        attack_ms = max(document["accessors"][sampler["input"]]["max"][0]
                        for sampler in attack["samplers"]) * 1000.0
        self.assertLessEqual(abs(attack_ms - 510.0), 20.0)
        impact_ms = (8.0 / 30.0) * 1000.0
        self.assertLessEqual(abs(impact_ms - 255.0), 20.0)

    def test_invalid_specs_fail_fast(self):
        cases = [
            (lambda s: s.update(generator="beacon"), "generator"),
            (lambda s: s["animations"]["attack"]["reference"].update(total_ms=500),
             "Mir reference timing is inconsistent"),
            (lambda s: s["animations"]["attack"]["reference"].update(
                prototype_impact_frame=11, prototype_impact_ms=367),
             "deviates from Mir2 ActHit"),
            (lambda s: s["animations"]["attack"]["reference"].update(key_frames=[0, 3, 5, 8, 10, 13]),
             "key_frames"),
            (lambda s: s["animations"]["attack"].update(loop=True),
             "attack must be a non-looping clip"),
        ]
        for mutate, expected in cases:
            with self.subTest(expected=expected):
                result = self.run_negative_spec(mutate)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(expected, result.stdout + result.stderr)

    def test_late_budget_failure_preserves_previous_artifact(self):
        previous_glb = self.glb.read_bytes()
        previous_manifest = self.manifest_path.read_bytes()
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        spec_path = Path(temp.name) / "spec.json"
        data = json.loads(SPEC.read_text(encoding="utf-8"))
        data["budget"]["bytes"] = 1000
        spec_path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
        failure = self.run_build(spec_path, Path(temp.name) / "out",
                                 glb=self.glb, manifest=self.manifest_path)
        self.assertNotEqual(failure.returncode, 0)
        self.assertIn("exceeds budget", failure.stdout + failure.stderr)
        self.assertEqual(self.glb.read_bytes(), previous_glb)
        self.assertEqual(self.manifest_path.read_bytes(), previous_manifest)


if __name__ == "__main__":
    unittest.main()
