import hashlib
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import stage_project
from audio_manifest import AudioError

REPO_PREFIX = "production/art/phase2_preview/godot/"


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


class ProjectStagingTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.repo = Path(work.name) / "repo"
        self.spec = self.repo / "production/art/phase2_preview"
        self.godot = self.spec / "godot"
        self.godot.mkdir(parents=True)
        self.source = self.repo / "build/source"
        self.source.mkdir(parents=True)
        self.target = self.repo / "build/field/project"
        self.target.mkdir(parents=True)
        self.files = {
            "project.godot": b"config_version=5\n",
            "script.gd": b"extends Node\n",
            "fx.gdshader": b"shader_type canvas_item;\n",
            "sfx_tap.wav": b"RIFF-tap",
            "skill.webp": b"RIFF-webp",
        }
        for name, data in self.files.items():
            (self.godot / name).write_bytes(data)
        self.glb = self.source / "waygate.glb"
        self.glb.write_bytes(b"glTF-waygate")
        (self.source / "waygate.asset.json").write_text("{}", encoding="utf-8")

    def output(self, name):
        data = self.files[name]
        return {"path": f"{REPO_PREFIX}{name}", "sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}

    def ledger_mocks(self, audio_outputs=None, audio_error=None):
        audio = {"sfx.tap": self.output("sfx_tap.wav")} if audio_outputs is None else audio_outputs
        return {
            "validate_audio_ledger": mock.Mock(side_effect=audio_error) if audio_error else
            mock.Mock(return_value=audio),
            "validate_effect_ledger": mock.Mock(return_value={"fx.x": self.output("fx.gdshader")}),
            "validate_texture_ledger": mock.Mock(return_value={"preview.x": self.output("skill.webp")}),
            "validate_asset_ledger": mock.Mock(
                return_value=("waygate.glb", sha256(self.glb), self.glb.stat().st_size)),
        }

    def staging_dirs(self):
        return list(self.target.parent.glob(".project.staging-*"))

    def test_publish_replaces_project_set_and_preserves_unrelated(self):
        (self.target / "script.gd").write_bytes(b"old-script")
        (self.target / "script.gd.uid").write_bytes(b"uid")
        (self.target / "stale_hud.gd").write_bytes(b"stale")
        (self.target / "stale_hud.gd.uid").write_bytes(b"stale-uid")
        (self.target / "old.wav.import").write_bytes(b"stale-import")
        (self.target / "keep.txt").write_bytes(b"keep")
        (self.target / ".godot").mkdir()
        (self.target / ".godot/cache").write_bytes(b"cache")
        with mock.patch.multiple(stage_project, **self.ledger_mocks()):
            summary = stage_project.publish_project(
                self.godot, self.glb, self.target, spec_dir=self.spec, repo_root=self.repo)
        self.assertEqual(summary, {"files": 6,
                                   "bytes": sum(len(data) for data in self.files.values()) + self.glb.stat().st_size,
                                   "validated": 4, "pruned": 3})
        for name, data in self.files.items():
            self.assertEqual((self.target / name).read_bytes(), data)
        self.assertEqual((self.target / "waygate.glb").read_bytes(), b"glTF-waygate")
        self.assertEqual((self.target / "script.gd.uid").read_bytes(), b"uid")
        self.assertEqual((self.target / "keep.txt").read_bytes(), b"keep")
        self.assertEqual((self.target / ".godot/cache").read_bytes(), b"cache")
        self.assertFalse((self.target / "stale_hud.gd").exists())
        self.assertFalse((self.target / "stale_hud.gd.uid").exists())
        self.assertFalse((self.target / "old.wav.import").exists())
        self.assertEqual(self.staging_dirs(), [])

    def test_validation_and_hash_mismatch_leave_target_untouched(self):
        (self.target / "script.gd").write_bytes(b"old-script")
        with mock.patch.multiple(stage_project, **self.ledger_mocks(audio_error=AudioError("bad wav"))):
            with self.assertRaisesRegex(AudioError, "bad wav"):
                stage_project.publish_project(
                    self.godot, self.glb, self.target, spec_dir=self.spec, repo_root=self.repo)
        self.assertEqual((self.target / "script.gd").read_bytes(), b"old-script")
        self.assertFalse((self.target / "waygate.glb").exists())
        self.assertEqual(self.staging_dirs(), [])
        (self.godot / "sfx_tap.wav").write_bytes(b"tampered")
        with mock.patch.multiple(stage_project, **self.ledger_mocks()):
            with self.assertRaisesRegex(stage_project.ProjectStageError, "does not match"):
                stage_project.publish_project(
                    self.godot, self.glb, self.target, spec_dir=self.spec, repo_root=self.repo)
        self.assertEqual((self.target / "script.gd").read_bytes(), b"old-script")
        self.assertFalse((self.target / "waygate.glb").exists())
        self.assertEqual(self.staging_dirs(), [])

    def test_missing_manifest_output_and_unsafe_sources_are_rejected(self):
        missing = {"sfx.gone": {"path": f"{REPO_PREFIX}sfx_gone.wav", "sha256": "0" * 64, "bytes": 4}}
        with mock.patch.multiple(stage_project, **self.ledger_mocks(audio_outputs=missing)):
            with self.assertRaisesRegex(stage_project.ProjectStageError, "missing runtime artifact"):
                stage_project.publish_project(
                    self.godot, self.glb, self.target, spec_dir=self.spec, repo_root=self.repo)
        (self.godot / "nested").mkdir()
        with self.assertRaisesRegex(stage_project.ProjectStageError, "unexpected non-file"):
            stage_project.runtime_sources(self.godot, self.glb)
        (self.godot / "nested").rmdir()
        (self.godot / "project.godot").unlink()
        with self.assertRaisesRegex(stage_project.ProjectStageError, "missing project.godot"):
            stage_project.runtime_sources(self.godot, self.glb)

    def test_failed_copy_leaves_existing_project_untouched(self):
        (self.target / "script.gd").write_bytes(b"old-script")
        (self.target / "stale_hud.gd").write_bytes(b"stale")
        real_copy = shutil.copy2
        copied = []

        def flaky(source, destination):
            copied.append(Path(source).name)
            if len(copied) == 2:
                raise OSError("simulated copy failure")
            return real_copy(source, destination)

        with mock.patch.multiple(stage_project, **self.ledger_mocks()), \
                mock.patch("stage_project.shutil.copy2", side_effect=flaky):
            with self.assertRaisesRegex(OSError, "simulated copy failure"):
                stage_project.publish_project(
                    self.godot, self.glb, self.target, spec_dir=self.spec, repo_root=self.repo)
        self.assertEqual((self.target / "script.gd").read_bytes(), b"old-script")
        self.assertEqual((self.target / "stale_hud.gd").read_bytes(), b"stale")
        self.assertFalse((self.target / "waygate.glb").exists())
        self.assertEqual(self.staging_dirs(), [])


if __name__ == "__main__":
    unittest.main()
