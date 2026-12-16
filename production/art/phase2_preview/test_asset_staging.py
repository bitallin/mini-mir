import os
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
from asset_staging import StagingError, staged_artifacts


class AssetStagingTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.target = self.root / "source"
        self.target.mkdir()
        self.names = ("waygate.blend", "waygate.glb", "meshes.json", "waygate.asset.json")

    def write_set(self, directory, prefix):
        for name in self.names:
            (directory / name).write_text(prefix + name, encoding="utf-8")

    def staging_dirs(self):
        return [path for path in self.root.iterdir() if ".staging-" in path.name]

    def test_publish_replaces_complete_set_and_cleans_staging(self):
        self.write_set(self.target, "old-")
        (self.target / "keep.txt").write_text("unrelated", encoding="utf-8")
        with staged_artifacts(self.target, self.names) as staging:
            self.write_set(staging, "new-")
        for name in self.names:
            self.assertEqual((self.target / name).read_text(encoding="utf-8"), "new-" + name)
        self.assertEqual((self.target / "keep.txt").read_text(encoding="utf-8"), "unrelated")
        self.assertEqual(self.staging_dirs(), [])

    def test_body_failure_leaves_existing_target_untouched(self):
        self.write_set(self.target, "old-")
        with self.assertRaisesRegex(RuntimeError, "boom"):
            with staged_artifacts(self.target, self.names) as staging:
                self.write_set(staging, "partial-")
                raise RuntimeError("boom")
        for name in self.names:
            self.assertEqual((self.target / name).read_text(encoding="utf-8"), "old-" + name)
        self.assertEqual(self.staging_dirs(), [])

    def test_missing_artifact_rejects_whole_set(self):
        self.write_set(self.target, "old-")
        with self.assertRaisesRegex(StagingError, "missing artifacts"):
            with staged_artifacts(self.target, self.names) as staging:
                for name in self.names[:-1]:
                    (staging / name).write_text("partial", encoding="utf-8")
        for name in self.names:
            self.assertEqual((self.target / name).read_text(encoding="utf-8"), "old-" + name)
        self.assertEqual(self.staging_dirs(), [])

    def test_invalid_artifact_names_are_rejected(self):
        with self.assertRaisesRegex(StagingError, "non-empty unique"):
            with staged_artifacts(self.target, ()):
                pass
        with self.assertRaisesRegex(StagingError, "non-empty unique"):
            with staged_artifacts(self.target, ("a", "a")):
                pass
        with self.assertRaisesRegex(StagingError, "invalid artifact name"):
            with staged_artifacts(self.target, ("../escape",)):
                pass

    def test_publish_failure_rolls_back_previous_files(self):
        self.write_set(self.target, "old-")
        staging_root = [None]
        real_replace = os.replace

        def flaky_replace(source, destination):
            if staging_root[0] is not None and Path(destination) == self.target / "waygate.glb" \
                    and Path(source).parent == staging_root[0]:
                raise OSError("simulated publish failure")
            return real_replace(source, destination)

        with mock.patch("asset_staging.os.replace", side_effect=flaky_replace):
            with self.assertRaisesRegex(OSError, "simulated publish failure"):
                with staged_artifacts(self.target, self.names) as staging:
                    staging_root[0] = staging
                    self.write_set(staging, "new-")
        for name in self.names:
            self.assertEqual((self.target / name).read_text(encoding="utf-8"), "old-" + name)
        self.assertEqual(self.staging_dirs(), [])

    def test_stale_publish_backup_is_recovered_before_next_build(self):
        for name in self.names:
            (self.target / name).write_text("partial-new-" + name, encoding="utf-8")
        stale = self.root / ".source.staging-crashed"
        backup = stale / ".backup-crashed"
        backup.mkdir(parents=True)
        (stale / "waygate.glb").write_text("orphan-new", encoding="utf-8")
        for name in self.names:
            (backup / name).write_text("old-" + name, encoding="utf-8")
        with self.assertRaisesRegex(RuntimeError, "stop"):
            with staged_artifacts(self.target, self.names) as staging:
                (staging / "waygate.glb").write_text("not-published", encoding="utf-8")
                raise RuntimeError("stop")
        for name in self.names:
            self.assertEqual((self.target / name).read_text(encoding="utf-8"), "old-" + name)
        self.assertFalse(stale.exists())
        self.assertEqual(self.staging_dirs(), [])

    def test_stale_recovery_keeps_untouched_old_files(self):
        for name in self.names:
            (self.target / name).write_text("old-" + name, encoding="utf-8")
        stale = self.root / ".source.staging-partial"
        backup = stale / ".backup-partial"
        backup.mkdir(parents=True)
        (backup / "waygate.blend").write_text("old-waygate.blend", encoding="utf-8")
        (self.target / "waygate.blend").write_text("new-waygate.blend", encoding="utf-8")
        for name in self.names[1:]:
            (stale / name).write_text("new-" + name, encoding="utf-8")
        with self.assertRaisesRegex(RuntimeError, "stop"):
            with staged_artifacts(self.target, self.names) as staging:
                raise RuntimeError("stop")
        for name in self.names:
            self.assertEqual((self.target / name).read_text(encoding="utf-8"), "old-" + name)
        self.assertFalse(stale.exists())

    def test_concurrent_staging_publishes_serially(self):
        events = []
        errors = []

        def worker(label):
            try:
                with staged_artifacts(self.target, ("a.txt", "b.txt")) as staging:
                    events.append(("enter", label))
                    (staging / "a.txt").write_text(label, encoding="utf-8")
                    time.sleep(0.05)
                    (staging / "b.txt").write_text(label, encoding="utf-8")
                    events.append(("exit", label))
            except Exception as exc:  # pragma: no cover - surfaced by assertion below
                errors.append(exc)

        threads = [threading.Thread(target=worker, args=(label,)) for label in ("one", "two")]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()
        self.assertEqual(errors, [])
        self.assertEqual([event[0] for event in events], ["enter", "exit", "enter", "exit"])
        self.assertEqual((self.target / "a.txt").read_text(encoding="utf-8"),
                         (self.target / "b.txt").read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
