import copy
import hashlib
import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from texture_manifest import TextureError, validate_textures, webp_size

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]


def webp(width, height):
    frame = b"\x10\x00\x00" + b"\x9d\x01\x2a" + struct.pack("<HH", width, height) + b"\x00" * 4
    chunk = b"VP8 " + struct.pack("<I", len(frame)) + frame + (b"\x00" if len(frame) % 2 else b"")
    return b"RIFF" + struct.pack("<I", 4 + len(chunk)) + b"WEBP" + chunk


class TextureManifestTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        (self.root / "source").mkdir()
        (self.root / "out").mkdir()
        (self.root / "pack.sh").write_text("#!/bin/sh\n", encoding="utf-8")
        self.source = self.root / "source/grid.webp"
        self.source.write_bytes(webp(256, 256))
        self.output = self.root / "out/icon.webp"
        self.output.write_bytes(webp(128, 128))
        self.spec = {
            "schema_version": 1,
            "status": "candidate",
            "rights": "internal test",
            "pipeline": {"script": "pack.sh", "tool": "test tool"},
            "sources": {"grid": self.info(self.source, 256, 256) | {"path": "source/grid.webp"}},
            "outputs": {"preview.hud.icon": self.info(self.output, 128, 128) | {
                "path": "out/icon.webp", "source": "grid", "kind": "hud_skill_art",
                "budget": {"bytes": 1024},
            }},
        }

    def info(self, path, width, height):
        data = path.read_bytes()
        return {"width": width, "height": height, "bytes": len(data),
                "sha256": hashlib.sha256(data).hexdigest()}

    def validate(self, spec=None):
        path = self.root / "textures.json"
        path.write_text(json.dumps(spec or self.spec), encoding="utf-8")
        return validate_textures(path, self.root)

    def test_valid_ledger_returns_dimensions_and_hashes(self):
        result = self.validate()
        self.assertEqual(result["outputs"]["preview.hud.icon"]["width"], 128)
        self.assertEqual(result["sources"]["grid"]["height"], 256)
        self.assertEqual(webp_size(self.output.read_bytes()), (128, 128))

    def test_checked_in_texture_ledger_matches_repo_files(self):
        results = validate_textures(HERE / "textures.json", REPO)
        self.assertEqual(set(results["outputs"]), {
            "preview.hud.sword", "preview.hud.slash", "preview.hud.vortex",
            "preview.hud.ice", "preview.hud.flare",
        })
        self.assertEqual(results["outputs"]["preview.hud.sword"]["width"], 176)
        self.assertEqual(results["outputs"]["preview.hud.flare"]["width"], 128)

    def test_dimension_hash_bytes_and_budget_mismatches_are_rejected(self):
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["preview.hud.icon"]["width"] = 64
        with self.assertRaisesRegex(TextureError, "dimensions"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["sources"]["grid"]["sha256"] = "0" * 64
        with self.assertRaisesRegex(TextureError, "sha256 mismatch"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["preview.hud.icon"]["bytes"] += 1
        with self.assertRaisesRegex(TextureError, "bytes .* do not match"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["preview.hud.icon"]["budget"]["bytes"] = 10
        with self.assertRaisesRegex(TextureError, "exceeds budget"):
            self.validate(spec)

    def test_missing_files_and_bad_references_are_rejected(self):
        spec = copy.deepcopy(self.spec)
        spec["pipeline"]["script"] = "missing.sh"
        with self.assertRaisesRegex(TextureError, "missing pipeline script"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["preview.hud.icon"]["source"] = "unknown"
        with self.assertRaisesRegex(TextureError, "unknown source"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["preview.hud.icon"]["path"] = "../escape.webp"
        with self.assertRaisesRegex(TextureError, "output path"):
            self.validate(spec)
        self.source.unlink()
        with self.assertRaisesRegex(TextureError, "missing texture source"):
            self.validate()

    def test_invalid_webp_containers_are_rejected(self):
        with self.assertRaisesRegex(TextureError, "not a WebP"):
            webp_size(b"not webp data at all!!")
        data = webp(16, 16)
        with self.assertRaisesRegex(TextureError, "RIFF size"):
            webp_size(data + b"\x00")
        with self.assertRaisesRegex(TextureError, "RIFF size"):
            webp_size(data[:-4])
        bad_chunk = b"RIFF" + struct.pack("<I", 16) + b"WEBP" + b"VP8 " + struct.pack("<I", 100) + b"\0" * 4
        with self.assertRaisesRegex(TextureError, "truncated WebP chunk"):
            webp_size(bad_chunk)


if __name__ == "__main__":
    unittest.main()
