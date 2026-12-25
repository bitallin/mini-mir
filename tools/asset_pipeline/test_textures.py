import hashlib
import json
import shutil
import struct
import tempfile
import unittest
import zlib
from pathlib import Path

import textures

REPO = Path(__file__).resolve().parents[2]


def decode_png(payload):
    info = textures.png_info(payload)
    offset = 8
    idat = bytearray()
    while offset < len(payload):
        length, chunk_type = struct.unpack(">I4s", payload[offset:offset + 8])
        data = payload[offset + 8:offset + 8 + length]
        if chunk_type == b"IDAT":
            idat.extend(data)
        offset += 12 + length
    raw = zlib.decompress(bytes(idat))
    width, height = info["width"], info["height"]
    stride = width * 3 + 1
    if len(raw) != stride * height:
        raise AssertionError("unexpected decoded PNG size")
    pixels = bytearray()
    for y in range(height):
        start = y * stride
        if raw[start] != 0:
            raise AssertionError("unexpected PNG row filter")
        pixels.extend(raw[start + 1:start + stride])
    return info, bytes(pixels)


class TextureTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        shutil.copytree(REPO / "shared", self.root / "shared")
        shutil.copytree(REPO / "production/art/textures", self.root / "production/art/textures")

    def test_real_texture_specs_cover_all_assets(self):
        specs = textures.load_texture_specs(REPO)
        asset_ids = {json.loads(path.read_text(encoding="utf-8"))["id"]
                     for path in (REPO / "content/assets").glob("*.json")}
        self.assertEqual(set(specs), asset_ids)
        self.assertTrue({
            "asset.waywatcher", "asset.waywatcher_female", "asset.moss_iron_spear", "asset.lost_moonspine", "asset.crown_moonspine",
            "asset.waygate_arch", "asset.feedback_pickup", "asset.ash_hound",
            "asset.barkkin", "asset.crown_lord",
        }.issubset(set(specs)))
        for asset_id, record in specs.items():
            materials = {}
            for entry in record["spec"]["textures"]:
                self.assertIn(entry["width"], textures.POWER_OF_TWO)
                self.assertIn(entry["height"], textures.POWER_OF_TWO)
                self.assertEqual(entry["channels"], "RGB")
                materials.setdefault(entry["material"], set()).add(entry["map"])
            for material, maps in materials.items():
                self.assertEqual(maps, {"albedo", "orm"}, f"{asset_id}:{material}")

    def test_rendering_is_deterministic_and_png_is_valid(self):
        specs = textures.load_texture_specs(REPO)
        entry = specs["asset.waywatcher"]["spec"]["textures"][0]
        first = textures.render_texture(entry)
        second = textures.render_texture(entry)
        self.assertEqual(first, second)
        info, pixels = decode_png(first)
        self.assertEqual((info["width"], info["height"], info["channels"]),
                         (entry["width"], entry["height"], "RGB"))
        self.assertEqual(len(pixels), entry["width"] * entry["height"] * 3)
        self.assertGreater(len(set(pixels)), 16)
        self.assertLess(min(pixels), max(pixels))
        changed = json.loads(json.dumps(entry))
        changed["pattern"]["seed"] += 1
        self.assertNotEqual(first, textures.render_texture(changed))

    def test_orm_channels_stay_inside_authored_ranges(self):
        specs = textures.load_texture_specs(REPO)
        expected = sum(1 for record in specs.values() for entry in record["spec"]["textures"]
                       if entry["map"] == "orm")
        checked = 0
        for record in specs.values():
            for entry in record["spec"]["textures"]:
                if entry["map"] != "orm":
                    continue
                payload = textures.render_texture(entry)
                info, pixels = decode_png(payload)
                self.assertEqual(len(pixels), info["width"] * info["height"] * 3)
                pattern = entry["pattern"]
                ranges = [pattern["occlusion"], pattern["roughness"], pattern["metallic"]]
                for channel, (low, high) in enumerate(ranges):
                    values = pixels[channel::3]
                    minimum, maximum = min(values), max(values)
                    self.assertGreaterEqual(minimum, int(low * 255) - 1, f"{entry['name']} low")
                    self.assertLessEqual(maximum, int(high * 255) + 1, f"{entry['name']} high")
                checked += 1
        self.assertEqual(checked, expected)
        self.assertGreaterEqual(checked, 18)
        wood = next(entry for entry in specs["asset.moss_iron_spear"]["spec"]["textures"]
                    if entry["material"] == "SpearWood" and entry["map"] == "orm")
        _, pixels = decode_png(textures.render_texture(wood))
        self.assertEqual(max(pixels[2::3]), 0)

    def test_build_textures_is_reproducible_and_metadata_matches(self):
        first_dir = self.root / "first"
        second_dir = self.root / "second"
        first = textures.build_textures(self.root, first_dir)
        second = textures.build_textures(self.root, second_dir)
        self.assertEqual(first, second)
        names = set()
        for asset_id, records in first.items():
            self.assertEqual(len(records), 2 * len({r["material"] for r in records}))
            for record in records:
                path = first_dir / record["name"]
                payload = path.read_bytes()
                self.assertEqual(payload, (second_dir / record["name"]).read_bytes())
                self.assertEqual(record["sha256"], hashlib.sha256(payload).hexdigest())
                self.assertEqual(record["bytes"], len(payload))
                info = textures.png_info(payload)
                self.assertEqual((info["width"], info["height"]), (record["width"], record["height"]))
                self.assertEqual(record["color_space"], "srgb" if record["map"] == "albedo" else "linear")
                names.add(record["name"])
        specs = textures.load_texture_specs(REPO)
        self.assertEqual(len(names), sum(len(record["spec"]["textures"]) for record in specs.values()))

    def test_invalid_texture_specs_and_patterns_are_rejected(self):
        path = self.root / "production/art/textures/waywatcher.json"
        original = textures.read_json(path)

        data = json.loads(json.dumps(original))
        data["textures"][0]["width"] = 200
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "power-of-two"):
            textures.load_texture_specs(self.root)

        data = json.loads(json.dumps(original))
        data["textures"][1]["color_space"] = "srgb"
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "linear colour space"):
            textures.load_texture_specs(self.root)

        data = json.loads(json.dumps(original))
        data["textures"][0]["pattern"] = {"type": "orm", "seed": 5, "roughness": [0.5, 0.7],
                                          "metallic": [0.0, 0.1], "occlusion": [0.8, 1.0]}
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "invalid albedo pattern"):
            textures.load_texture_specs(self.root)

        data = json.loads(json.dumps(original))
        data["textures"].append(json.loads(json.dumps(data["textures"][0])))
        path.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "duplicate texture name"):
            textures.load_texture_specs(self.root)

        albedo = json.loads(json.dumps(original["textures"][0]))
        albedo["pattern"]["strength"] = 2.0
        with self.assertRaisesRegex(ValueError, "strength"):
            textures.render_texture(albedo)
        orm = json.loads(json.dumps(original["textures"][1]))
        orm["pattern"]["roughness"] = [0.8, 0.2]
        with self.assertRaisesRegex(ValueError, "invalid roughness range"):
            textures.render_texture(orm)
        with self.assertRaisesRegex(ValueError, "pixel buffer length"):
            textures.write_png(2, 2, b"\x00" * 5)


if __name__ == "__main__":
    unittest.main()
