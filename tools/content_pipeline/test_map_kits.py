import copy
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import continent_content as cc
import sync_map_kits

REPO = Path(__file__).resolve().parents[2]


class MapKitTests(unittest.TestCase):
    def test_repository_kit_syncs_with_manifest_and_themes(self):
        with tempfile.TemporaryDirectory() as work:
            target = Path(work) / "map_kit"
            manifest_path = Path(work) / "map_kits.json"
            manifest = sync_map_kits.sync_map_kits(REPO, target, manifest_path)
            kit = manifest["kits"]["embermoon"]
            self.assertEqual(set(kit["themes"]), {"city", "wild", "crypt", "chasm", "mire", "forge", "frost", "eclipse"})
            files = sorted(p.name for p in target.iterdir() if p.name.endswith(".jpg"))
            self.assertEqual(len(files), 30)
            imports = sorted(p.name for p in target.iterdir() if p.name.endswith(".jpg.import"))
            self.assertEqual(len(imports), 30)
            normal_import = (target / "dark_rock_normal.jpg.import").read_text(encoding="utf-8")
            self.assertIn("compress/normal_map=0", normal_import)
            self.assertIn("process/size_limit=512", normal_import)
            self.assertIn("mipmaps/generate=true", normal_import)
            diffuse_import = (target / "dark_rock_diffuse.jpg.import").read_text(encoding="utf-8")
            self.assertIn("compress/normal_map=0", diffuse_import)
            for tex_id, entry in kit["textures"].items():
                self.assertEqual(set(entry), {"diffuse", "normal", "arm"})
                for path in entry.values():
                    self.assertTrue(path.startswith(sync_map_kits.RES_TEXTURE_DIR))
                    self.assertTrue((target / Path(path).name).is_file())
            city = kit["themes"]["city"]
            self.assertEqual(city["inlay"]["mode"], 1)
            self.assertEqual(city["surfaces"]["paving"]["tex"], "cobblestone_floor_06")
            self.assertEqual(city["surfaces"]["ground"]["earth"]["tex"], "burned_ground_01")
            self.assertEqual(kit["themes"]["crypt"]["surfaces"]["stone"]["projection"], 1)
            written = json.loads(manifest_path.read_text(encoding="utf-8"))
            self.assertEqual(written["source"], "production/art/kits")
            self.assertEqual(written, manifest)
            # Deterministic re-run and stale file cleanup.
            stale = target / "obsolete_diffuse.jpg"
            stale.write_bytes(b"old")
            sync_map_kits.sync_map_kits(REPO, target, manifest_path)
            self.assertFalse(stale.exists())
            self.assertEqual(sorted(p.name for p in target.iterdir() if p.name.endswith(".jpg")), files)

    def test_continent_styles_reference_known_kit_themes(self):
        data = cc.build_all()
        kit = json.loads((REPO / "production/art/kits/embermoon/kit.json").read_text(encoding="utf-8"))
        self.assertEqual(len(data["styles"]), 20)
        for slug, style in data["styles"].items():
            self.assertEqual(style["kit"], {"id": "embermoon", "theme": style["biome"]}, slug)
            self.assertIn(style["kit"]["theme"], kit["themes"], slug)
            if style["biome"] in ("city", "wild"):
                for key in ("env_saturation", "env_contrast"):
                    self.assertIn(key, style["lighting"], slug)

    def test_tampered_texture_and_invalid_kit_fail(self):
        source = REPO / "production/art/kits/embermoon"
        with tempfile.TemporaryDirectory() as work:
            root = Path(work) / "repo"
            kit_dir = root / "production/art/kits/embermoon"
            shutil.copytree(source, kit_dir)
            target = root / "client/map_kit"
            manifest = root / "client/map_kits.json"
            kit_path = kit_dir / "kit.json"
            original = json.loads(kit_path.read_text(encoding="utf-8"))

            def reject(mutate, pattern):
                bad = copy.deepcopy(original)
                mutate(bad)
                kit_path.write_text(json.dumps(bad), encoding="utf-8")
                with self.assertRaisesRegex(ValueError, pattern):
                    sync_map_kits.sync_map_kits(root, target, manifest)

            tex_file = kit_dir / original["textures"]["dark_rock"]["files"]["diffuse"]
            backup = tex_file.read_bytes()
            tex_file.write_bytes(backup + b"x")
            with self.assertRaisesRegex(ValueError, "does not match its SHA-256"):
                sync_map_kits.sync_map_kits(root, target, manifest)
            tex_file.write_bytes(backup)

            reject(lambda k: k["themes"]["city"]["surfaces"]["ground"]["earth"].update(tex="missing_tex"), "unknown texture")
            reject(lambda k: k["themes"]["city"]["surfaces"]["stone"].update(projection=0), "expected 1")
            reject(lambda k: k["textures"]["dark_rock"].update(license="CC-BY-4.0"), "CC0-1.0")
            reject(lambda k: k["themes"]["city"]["surfaces"]["paving"].update(tint="blue"), "6 hex digits")
            reject(lambda k: k["themes"]["wild"].pop("inlay"), "inlay")
            reject(lambda k: k["textures"]["dark_rock"]["files"].update(diffuse="../escape.jpg"), "outside the kit folder")


if __name__ == "__main__":
    unittest.main()
