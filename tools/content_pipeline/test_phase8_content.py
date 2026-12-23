import hashlib
import json
import shutil
import tempfile
import unittest
from pathlib import Path

from build_maps import compile_maps


class Phase8ContentTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        repo = Path(__file__).resolve().parents[2]
        self.repo = repo
        self.maps = self.root / "maps"
        self.maps.mkdir()
        self.assets = self.root / "assets"
        (self.assets / "maps").mkdir(parents=True)
        self.manifests = self.root / "manifests"
        self.manifests.mkdir()
        directories = ("monsters", "combat", "items", "growth", "affixes", "skills", "npcs", "quests", "portals", "events")
        for directory in directories:
            (self.root / directory).mkdir()
        for path in sorted((repo / "content/maps").glob("*.json")):
            (self.maps / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")
        for directory in directories:
            for path in sorted((repo / "content" / directory).glob("*.json")):
                (self.root / directory / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")
        asset_ids = set()
        for path in sorted((repo / "content/assets").glob("*.json")):
            asset_ids.add(json.loads(path.read_text(encoding="utf-8"))["id"])
        for path in sorted((repo / "content/maps").glob("*.json")):
            record = json.loads(path.read_text(encoding="utf-8"))
            if "preview_asset" in record:
                asset_ids.add(record["preview_asset"])
            for slot in record.get("layout", {}).get("slots", []):
                asset_ids.update(entry["asset"] for entry in slot["roster"])
            for landmark in record.get("layout", {}).get("landmarks", []):
                if "asset" in landmark:
                    asset_ids.add(landmark["asset"])
        for directory in ("monsters", "items", "npcs"):
            for path in sorted((repo / "content" / directory).glob("*.json")):
                record = json.loads(path.read_text(encoding="utf-8"))
                if "asset" in record:
                    asset_ids.add(record["asset"])
        for asset_id in sorted(asset_ids):
            suffix = asset_id.split(".")[1]
            model = suffix + ".glb"
            (self.assets / model).write_bytes(b"fixture-" + asset_id.encode())
            digest = hashlib.sha256((self.assets / model).read_bytes()).hexdigest()
            (self.manifests / (suffix + ".json")).write_text(
                json.dumps({"id": asset_id, "file": model, "sha256": digest}), encoding="utf-8"
            )
        for path in sorted((repo / "content/maps").glob("*.json")):
            record = json.loads(path.read_text(encoding="utf-8"))
            scene = record.get("scene_glb")
            if scene:
                target = self.assets / scene
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(b"fixture-map-scene-" + record["id"].encode())
        self.schema = repo / "shared/schemas/map.schema.json"

    def compile(self):
        return compile_maps(
            self.schema, self.maps, self.manifests, self.assets,
            combat_dir=self.root / "combat", monster_dir=self.root / "monsters",
            skill_dir=self.root / "skills", item_dir=self.root / "items",
            growth_dir=self.root / "growth", npc_dir=self.root / "npcs",
            quest_dir=self.root / "quests", portal_dir=self.root / "portals",
            event_dir=self.root / "events", affix_dir=self.root / "affixes",
        )

    def _write_event(self, name, record):
        (self.root / "events" / name).write_text(
            json.dumps(record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )

    def test_events_compile_to_client_and_server_views(self):
        client, server = self.compile()
        self.assertEqual((client, server), self.compile())
        self.assertEqual(client["events"], {
            "event.ash_tide": {
                "display_name": "灰烬潮汐",
                "summary": "余烬潮汐漫过古道，击杀怪物获得的经验提升 50%。",
                "xp_bonus_percent": 50,
            },
        })
        self.assertEqual(server["events"], {
            "event.ash_tide": {
                "id": "event.ash_tide",
                "display_name": "灰烬潮汐",
                "summary": "余烬潮汐漫过古道，击杀怪物获得的经验提升 50%。",
                "duration_seconds": 300,
                "xp_bonus_percent": 50,
            },
        })
        self.assertNotIn("duration_seconds", json.dumps(client["events"]))
        self.assertNotIn("id", client["events"]["event.ash_tide"])
        self.assertEqual(client["content_version"], server["content_version"])

    def test_event_changes_content_version(self):
        baseline, _ = self.compile()
        record = json.loads((self.root / "events/ash_tide.json").read_text(encoding="utf-8"))
        record["effect"]["percent"] = 75
        self._write_event("ash_tide.json", record)
        changed, changed_server = self.compile()
        self.assertNotEqual(baseline["content_version"], changed["content_version"])
        self.assertEqual(changed["events"]["event.ash_tide"]["xp_bonus_percent"], 75)
        self.assertEqual(changed_server["events"]["event.ash_tide"]["xp_bonus_percent"], 75)

    def test_invalid_event_content_is_rejected(self):
        original = json.loads((self.root / "events/ash_tide.json").read_text(encoding="utf-8"))
        cases = [
            ("unknown effect", {"effect": {"kind": "loot_rain", "percent": 50}}),
            ("percent zero", {"effect": {"kind": "xp_bonus", "percent": 0}}),
            ("percent above 200", {"effect": {"kind": "xp_bonus", "percent": 201}}),
            ("duration too short", {"duration_seconds": 29}),
            ("duration too long", {"duration_seconds": 3601}),
            ("empty summary", {"summary": ""}),
            ("id mismatch", {"id": "event.other"}),
            ("unknown field", {"map": "map.nightfall_ashroad"}),
        ]
        for label, patch in cases:
            record = json.loads(json.dumps(original))
            record.update(patch)
            self._write_event("ash_tide.json", record)
            with self.subTest(label=label):
                with self.assertRaises(ValueError):
                    self.compile()
        self._write_event("ash_tide.json", original)
        self._write_event("bad_name.json", original)
        with self.assertRaises(ValueError):
            self.compile()

    def test_events_directory_cannot_be_empty(self):
        (self.root / "events/ash_tide.json").unlink()
        with self.assertRaises(ValueError):
            self.compile()

    def test_events_are_absent_when_not_configured(self):
        client, server = compile_maps(
            self.schema, self.maps, self.manifests, self.assets,
            combat_dir=self.root / "combat", monster_dir=self.root / "monsters",
            skill_dir=self.root / "skills", item_dir=self.root / "items",
            growth_dir=self.root / "growth", npc_dir=self.root / "npcs",
            quest_dir=self.root / "quests", portal_dir=self.root / "portals",
            affix_dir=self.root / "affixes",
        )
        self.assertNotIn("events", client)
        self.assertNotIn("events", server)


if __name__ == "__main__":
    unittest.main()
