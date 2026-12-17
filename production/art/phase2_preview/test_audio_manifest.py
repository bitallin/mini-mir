import copy
import hashlib
import io
import json
import struct
import sys
import tempfile
import unittest
import wave
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_sound
from audio_manifest import AudioError, validate_audio, wav_info

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]


def wav_bytes(samples=441, rate=22050, channels=1, width=2):
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as stream:
        stream.setnchannels(channels)
        stream.setsampwidth(width)
        stream.setframerate(rate)
        stream.writeframes(b"".join(struct.pack("<h", 0) * samples for _ in range(channels)))
    return buffer.getvalue()


class AudioManifestTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        (self.root / "godot").mkdir()
        (self.root / "build_sound.py").write_text("# generator\n", encoding="utf-8")
        self.output = self.root / "godot/sfx_tap.wav"
        data = wav_bytes()
        self.output.write_bytes(data)
        self.spec = {
            "schema_version": 1,
            "status": "candidate",
            "rights": "internal test",
            "generator": "build_sound.py",
            "format": {"sample_rate": 22050, "channels": 1, "sample_width": 2},
            "outputs": {
                "sfx.tap": {
                    "clip": "tap",
                    "path": "godot/sfx_tap.wav",
                    "kind": "sfx",
                    "duration_ms": round(441 * 1000 / 22050),
                    "bytes": len(data),
                    "sha256": hashlib.sha256(data).hexdigest(),
                    "budget": {"bytes": 4096},
                }
            },
        }

    def validate(self, spec=None):
        path = self.root / "audio.json"
        path.write_text(json.dumps(spec or self.spec), encoding="utf-8")
        return validate_audio(path, self.root)

    def test_valid_ledger_returns_wav_metadata(self):
        result = self.validate()
        info = result["outputs"]["sfx.tap"]
        self.assertEqual(info["duration_ms"], 20)
        self.assertEqual(info["bytes"], len(self.output.read_bytes()))

    def test_checked_in_ledger_and_generator_are_reproducible(self):
        results = validate_audio(HERE / "audio.json", REPO)
        expected = {f"{kind}.{clip}" for kind, clips in build_sound.CLIPS.items() for clip in clips}
        self.assertEqual(set(results["outputs"]), expected)
        for kind, clips in build_sound.CLIPS.items():
            for clip in sorted(clips):
                output_id = f"{kind}.{clip}"
                tracked = (HERE / "godot" / build_sound.filename(kind, clip)).read_bytes()
                self.assertEqual(build_sound.render(kind, clip), tracked, output_id)
                self.assertEqual(results["outputs"][output_id]["clip"], clip)
                self.assertEqual(results["outputs"][output_id]["kind"], kind)

    def test_metadata_budget_and_format_mismatches_are_rejected(self):
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["sfx.tap"]["duration_ms"] += 1
        with self.assertRaisesRegex(AudioError, "duration"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["sfx.tap"]["sha256"] = "0" * 64
        with self.assertRaisesRegex(AudioError, "sha256 mismatch"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["sfx.tap"]["bytes"] += 1
        with self.assertRaisesRegex(AudioError, "bytes .* do not match"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["sfx.tap"]["budget"]["bytes"] = 100
        with self.assertRaisesRegex(AudioError, "exceeds budget"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["format"]["sample_rate"] = 44100
        with self.assertRaisesRegex(AudioError, "does not match ledger format"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["sfx.tap"]["kind"] = "ui"
        with self.assertRaisesRegex(AudioError, "invalid kind or id"):
            self.validate(spec)

    def test_missing_files_references_and_bad_wav_are_rejected(self):
        spec = copy.deepcopy(self.spec)
        spec["generator"] = "missing.py"
        with self.assertRaisesRegex(AudioError, "missing sound generator"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["sfx.tap"]["path"] = "godot/other.wav"
        with self.assertRaisesRegex(AudioError, "invalid or duplicate path"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["outputs"]["sfx.tap"]["kind"] = "music"
        with self.assertRaisesRegex(AudioError, "invalid kind or id"):
            self.validate(spec)
        self.output.write_bytes(b"not wav data" * 10)
        with self.assertRaisesRegex(AudioError, "not a RIFF/WAVE"):
            self.validate()
        self.output.write_bytes(wav_bytes() + b"\0")
        with self.assertRaisesRegex(AudioError, "payload size"):
            self.validate()
        with self.assertRaisesRegex(AudioError, "mono 16-bit PCM"):
            wav_info(wav_bytes(channels=2))


if __name__ == "__main__":
    unittest.main()
