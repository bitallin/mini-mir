import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import textures

REPO = Path(__file__).resolve().parents[2]
BLENDER = os.environ.get("BLENDER_BIN", "blender")


def blender_available():
    return bool(shutil.which(BLENDER)) or Path(BLENDER).is_file()


@unittest.skipUnless(blender_available(), "Blender is required for generator regression tests")
class GeneratorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        work = tempfile.TemporaryDirectory()
        cls.addClassCleanup(work.cleanup)
        cls.textures_dir = Path(work.name) / "textures"
        textures.build_textures(REPO, cls.textures_dir)

    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.specs = self.root / "production/art/assets"
        self.texture_specs = self.root / "production/art/textures"
        shutil.copytree(REPO / "production/art/assets", self.specs)
        shutil.copytree(REPO / "production/art/textures", self.texture_specs)

    def run_generator(self, generator, spec_name, output_name, subdir="out"):
        glb = self.root / subdir / f"{output_name}.glb"
        manifest = self.root / subdir / f"{output_name}.json"
        command = [
            BLENDER, "--background", "--factory-startup", "--python-exit-code", "1",
            "--python", str(REPO / "production/generators" / f"{generator}.py"), "--",
            f"production/art/assets/{spec_name}.json", str(glb), str(manifest),
            str(self.textures_dir),
        ]
        result = subprocess.run(command, cwd=self.root, capture_output=True, text=True, timeout=90)
        return result, glb, manifest

    def test_repeated_builds_are_byte_identical(self):
        for generator, name in [("equipment", "moss_iron_spear"), ("character", "waywatcher")]:
            first, glb_a, manifest_a = self.run_generator(generator, name, name, "rebuild_a")
            self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
            second, glb_b, manifest_b = self.run_generator(generator, name, name, "rebuild_b")
            self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
            self.assertEqual(glb_a.read_bytes(), glb_b.read_bytes())
            manifest = json.loads(manifest_a.read_text(encoding="utf-8"))
            other = json.loads(manifest_b.read_text(encoding="utf-8"))
            self.assertEqual(manifest, other)
            self.assertEqual(manifest["source"]["path"], f"production/art/assets/{name}.json")
            for key, limit in manifest["budget"].items():
                if key == "texture_max_px":
                    for texture in manifest["textures"]:
                        self.assertLessEqual(max(texture["width"], texture["height"]), limit)
                elif key == "lod1_max_ratio":
                    self.assertLessEqual(manifest["lods"][1]["ratio"], limit)
                else:
                    self.assertLessEqual(manifest["metrics"][key], limit)
            self.assertEqual(len(manifest["lods"]), 2)
            self.assertGreater(manifest["lods"][0]["triangles"], manifest["lods"][1]["triangles"])
            self.assertTrue(all("sha256" in texture for texture in manifest["textures"]))

    def test_budget_and_validation_failures_preserve_previous_artifact(self):
        result, glb, manifest = self.run_generator("equipment", "moss_iron_spear", "moss_iron_spear")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        previous_glb = glb.read_bytes()
        previous_manifest = manifest.read_bytes()
        spec_path = self.specs / "moss_iron_spear.json"
        original = json.loads(spec_path.read_text(encoding="utf-8"))

        over_budget = json.loads(json.dumps(original))
        over_budget["budget"]["triangles"] = 100
        spec_path.write_text(json.dumps(over_budget), encoding="utf-8")
        failure, _, _ = self.run_generator("equipment", "moss_iron_spear", "moss_iron_spear")
        self.assertNotEqual(failure.returncode, 0)
        self.assertIn("exceeds budget", failure.stdout + failure.stderr)
        self.assertEqual(glb.read_bytes(), previous_glb)
        self.assertEqual(manifest.read_bytes(), previous_manifest)

        too_wide = json.loads(json.dumps(original))
        too_wide["geometry"]["blade_width_m"] = 0.9
        spec_path.write_text(json.dumps(too_wide), encoding="utf-8")
        failure, _, _ = self.run_generator("equipment", "moss_iron_spear", "moss_iron_spear")
        self.assertNotEqual(failure.returncode, 0)
        self.assertIn("too wide", failure.stdout + failure.stderr)
        self.assertEqual(glb.read_bytes(), previous_glb)
        self.assertEqual(manifest.read_bytes(), previous_manifest)

        wrong_generator = json.loads(json.dumps(original))
        wrong_generator["generator"] = "beacon"
        spec_path.write_text(json.dumps(wrong_generator), encoding="utf-8")
        failure, _, _ = self.run_generator("equipment", "moss_iron_spear", "moss_iron_spear")
        self.assertNotEqual(failure.returncode, 0)
        self.assertIn("generator", failure.stdout + failure.stderr)
        self.assertEqual(glb.read_bytes(), previous_glb)

        tight_lod = json.loads(json.dumps(original))
        tight_lod["budget"]["lod1_max_ratio"] = 0.3
        spec_path.write_text(json.dumps(tight_lod), encoding="utf-8")
        failure, _, _ = self.run_generator("equipment", "moss_iron_spear", "moss_iron_spear")
        self.assertNotEqual(failure.returncode, 0)
        self.assertIn("LOD1 ratio", failure.stdout + failure.stderr)
        self.assertEqual(glb.read_bytes(), previous_glb)
        self.assertEqual(manifest.read_bytes(), previous_manifest)

        bad_lod = json.loads(json.dumps(original))
        bad_lod["lod"]["decimate_ratio"] = 0.99
        spec_path.write_text(json.dumps(bad_lod), encoding="utf-8")
        failure, _, _ = self.run_generator("equipment", "moss_iron_spear", "moss_iron_spear")
        self.assertNotEqual(failure.returncode, 0)
        self.assertIn("decimate_ratio", failure.stdout + failure.stderr)
        self.assertEqual(glb.read_bytes(), previous_glb)
        self.assertEqual(manifest.read_bytes(), previous_manifest)

        spec_path.write_text(spec_path.read_text(encoding="utf-8").replace(
            '"blade_length_m": 0.42,', '"blade_length_m": 0.42, "blade_length_m": 0.5,'), encoding="utf-8")
        failure, _, _ = self.run_generator("equipment", "moss_iron_spear", "moss_iron_spear")
        self.assertNotEqual(failure.returncode, 0)
        self.assertIn("duplicate JSON property", failure.stdout + failure.stderr)
        self.assertEqual(glb.read_bytes(), previous_glb)

    def test_moon_glaive_tiers_and_monsters_generate_valid_manifests(self):
        result, glb, manifest_path = self.run_generator("equipment", "lost_moonspine", "lost_moonspine")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertTrue(glb.is_file())
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        self.assertEqual(manifest["id"], "asset.lost_moonspine")
        self.assertTrue(manifest["metrics"]["grip_at_origin"])
        self.assertEqual(len(manifest["lods"]), 2)
        self.assertEqual(len(manifest["textures"]), 4)
        self.assertLessEqual(manifest["lods"][1]["ratio"], manifest["budget"]["lod1_max_ratio"])

        skeletons = {}
        for name, expected_materials in [("thornhorn_stalker", 1), ("thornhorn_elder", 2),
                                         ("mirebone_colossus", 2)]:
            result, glb, manifest_path = self.run_generator("monster", name, name)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            monster = json.loads(manifest_path.read_text(encoding="utf-8"))
            self.assertEqual(monster["category"], "monster")
            self.assertEqual(monster["metrics"]["materials"], expected_materials)
            self.assertEqual(monster["metrics"]["animations"],
                             ["attack", "death", "hit", "idle", "move"])
            self.assertEqual(set(monster["metrics"]["action_lengths_s"]),
                             {"attack", "death", "hit", "idle", "move"})
            self.assertLessEqual(monster["metrics"]["bones"], monster["budget"]["bones"])
            self.assertLessEqual(monster["lods"][1]["ratio"], monster["budget"]["lod1_max_ratio"])
            skeletons[name] = tuple(monster["metrics"]["bone_names"])
        self.assertEqual(len(set(skeletons.values())), 1)
        self.assertEqual(len(skeletons["thornhorn_stalker"]), 24)

    def test_character_requires_budget_and_actions(self):
        spec_path = self.specs / "waywatcher.json"
        data = json.loads(spec_path.read_text(encoding="utf-8"))
        data["budget"]["bones"] = 10
        spec_path.write_text(json.dumps(data), encoding="utf-8")
        failure, glb, manifest = self.run_generator("character", "waywatcher", "waywatcher")
        self.assertNotEqual(failure.returncode, 0)
        self.assertIn("bones", failure.stdout + failure.stderr)
        self.assertFalse(glb.exists())
        self.assertFalse(manifest.exists())


if __name__ == "__main__":
    unittest.main()
