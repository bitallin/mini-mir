import hashlib
import json
import tempfile
import unittest
from pathlib import Path

import sync_runtime


class RuntimeAudioSyncTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        repo = Path(__file__).resolve().parents[2]
        self.source_dir = self.root / "production/art/phase2_preview/godot"
        self.source_dir.mkdir(parents=True)
        ledger = json.loads((repo / "production/art/phase2_preview/audio.json").read_text(encoding="utf-8"))
        self.clips = {}
        for clip_id in sync_runtime.RUNTIME_AUDIO:
            entry = ledger["outputs"][clip_id]
            name = Path(entry["path"]).name
            payload = f"runtime-{clip_id}".encode()
            # Keep the production hash so syncing the real ledger remains covered
            # in the real repository; this fixture verifies selection and failure paths.
            (self.source_dir / name).write_bytes(payload)
            self.clips[clip_id] = {
                "path": f"production/art/phase2_preview/godot/{name}",
                "kind": entry["kind"],
                "bytes": len(payload),
                "sha256": hashlib.sha256(payload).hexdigest(),
            }
        ledgers_dir = self.root / "production/art/phase2_preview"
        (ledgers_dir / "audio.json").write_text(json.dumps({"outputs": self.clips}), encoding="utf-8")
        self.target = self.root / "client/assets/combat/audio"
        self.manifest = self.root / "client/generated/combat_audio.json"

    def test_sync_copies_selected_clips_with_manifest(self):
        records = sync_runtime.sync_runtime(self.root, self.target, self.manifest)
        self.assertEqual(len(records), len(sync_runtime.RUNTIME_AUDIO))
        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(manifest["source_ledger"], "production/art/phase2_preview/audio.json")
        listed = {record["id"] for record in manifest["clips"]}
        self.assertEqual(listed, set(sync_runtime.RUNTIME_AUDIO))
        for record in manifest["clips"]:
            payload = (self.target / record["file"]).read_bytes()
            self.assertEqual(len(payload), record["bytes"])
            self.assertEqual(hashlib.sha256(payload).hexdigest(), record["sha256"])
        self.assertNotIn("sfx.fire", listed)
        # Re-running is deterministic and leaves no staging directory behind.
        self.assertEqual(sync_runtime.sync_runtime(self.root, self.target, self.manifest), records)
        self.assertEqual([p.name for p in self.target.iterdir() if p.is_dir()], [])

    def test_tampered_source_and_unknown_selection_fail(self):
        clip = sync_runtime.RUNTIME_AUDIO[0]
        path = self.source_dir / Path(self.clips[clip]["path"]).name
        path.write_bytes(b"tampered")
        with self.assertRaisesRegex(ValueError, "does not match its ledger"):
            sync_runtime.sync_runtime(self.root, self.target, self.manifest)
        path.write_bytes(f"runtime-{clip}".encode())

        ledger_path = self.root / "production/art/phase2_preview/audio.json"
        ledger = json.loads(ledger_path.read_text(encoding="utf-8"))
        del ledger["outputs"]["sfx.hit"]
        ledger_path.write_text(json.dumps(ledger), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "missing selected runtime clip sfx.hit"):
            sync_runtime.sync_runtime(self.root, self.target, self.manifest)


if __name__ == "__main__":
    unittest.main()
