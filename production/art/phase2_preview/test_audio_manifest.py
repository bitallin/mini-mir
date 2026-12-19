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
                self.assertEqual(results["outputs"][output_id]["loop"], kind in {"ambience", "music"})

    def test_loop_flag_is_validated(self):
        data = wav_bytes(samples=4410)
        self.output = self.root / "godot/ambience_gate.wav"
        self.output.write_bytes(data)
        base = {
            "duration_ms": round(4410 * 1000 / 22050),
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
            "budget": {"bytes": 16384},
            "loop": True,
        }
        spec = copy.deepcopy(self.spec)
        spec["outputs"] = {
            "ambience.gate": {"clip": "gate", "path": "godot/ambience_gate.wav", "kind": "ambience", **base},
            "music.theme": {"clip": "theme", "path": "godot/music_theme.wav", "kind": "music", **base},
        }
        self.output = self.root / "godot/music_theme.wav"
        self.output.write_bytes(data)
        results = self.validate(spec)["outputs"]
        self.assertTrue(results["ambience.gate"]["loop"])
        self.assertTrue(results["music.theme"]["loop"])
        for output_id in ("ambience.gate", "music.theme"):
            missing = copy.deepcopy(spec)
            del missing["outputs"][output_id]["loop"]
            with self.assertRaisesRegex(AudioError, "must declare loop"):
                self.validate(missing)
            invalid = copy.deepcopy(spec)
            invalid["outputs"][output_id]["loop"] = "yes"
            with self.assertRaisesRegex(AudioError, "invalid loop flag"):
                self.validate(invalid)
        nonloop = copy.deepcopy(self.spec)
        nonloop["outputs"]["sfx.tap"]["loop"] = True
        with self.assertRaisesRegex(AudioError, "cannot loop"):
            self.validate(nonloop)

    def test_loops_are_seamless(self):
        for kind, clip, frames in (("ambience", "gate", 88200), ("music", "nightfall", 176400)):
            data = build_sound.render(kind, clip)
            with wave.open(io.BytesIO(data), "rb") as stream:
                self.assertEqual(stream.getnframes(), frames)
                samples = struct.unpack(f"<{frames}h", stream.readframes(frames))
            interior = max(abs(b - a) for a, b in zip(samples, samples[1:]))
            self.assertLessEqual(abs(samples[0] - samples[-1]), interior, kind)
            self.assertLess(max(abs(value) for value in samples), 32767, kind)

    def test_footsteps_cover_three_surfaces_with_distinct_variants(self):
        results = validate_audio(HERE / "audio.json", REPO)["outputs"]
        for surface in ("grass", "stone", "wood"):
            outputs = [f"sfx.step_{surface}_{index}" for index in (1, 2)]
            digests = set()
            for output_id in outputs:
                info = results[output_id]
                self.assertEqual(info["kind"], "sfx")
                self.assertGreaterEqual(info["duration_ms"], 100)
                self.assertLessEqual(info["duration_ms"], 150)
                self.assertLessEqual(info["bytes"], 16384)
                digests.add(info["sha256"])
                data = build_sound.render("sfx", info["clip"])
                with wave.open(io.BytesIO(data), "rb") as stream:
                    frames = stream.getnframes()
                    samples = struct.unpack(f"<{frames}h", stream.readframes(frames))
                self.assertLess(max(abs(value) for value in samples), 32767, output_id)
            self.assertEqual(len(digests), 2, f"{surface} variants must differ")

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
        spec["outputs"]["sfx.tap"]["kind"] = "voice"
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
