import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from build_maps import compile_maps


class Phase6ContentTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.maps = self.root / "maps"
        self.maps.mkdir()
        self.assets = self.root / "assets"
        (self.assets / "maps").mkdir(parents=True)
        self.manifests = self.root / "manifests"
        self.manifests.mkdir()
        self.monsters = self.root / "monsters"
        self.monsters.mkdir()
        self.combat = self.root / "combat"
        self.combat.mkdir()
        self.skills = self.root / "skills"
        self.skills.mkdir()
        self.npcs = self.root / "npcs"
        self.npcs.mkdir()
        self.quests = self.root / "quests"
        self.quests.mkdir()
        repo = Path(__file__).resolve().parents[2]
        self.schema = repo / "shared/schemas/map.schema.json"
        detail = json.loads((repo / "content/maps/nightfall_ashroad.json").read_text(encoding="utf-8"))
        fixture = json.loads((repo / "content/maps/phase0_fixture.json").read_text(encoding="utf-8"))
        legacy_monsters = {"ash_hound", "barkkin", "crown_lord"}
        monster_records = {
            path.stem: json.loads(path.read_text(encoding="utf-8"))
            for path in sorted((repo / "content/monsters").glob("*.json"))
            if path.stem in legacy_monsters
        }
        self.combat_record = json.loads(
            (repo / "content/combat/ashroad_slice.json").read_text(encoding="utf-8"))
        self.skill_records = {
            path.stem: json.loads(path.read_text(encoding="utf-8"))
            for path in sorted((repo / "content/skills").glob("*.json"))
        }
        self.npc_records = {
            path.stem: json.loads(path.read_text(encoding="utf-8"))
            for path in sorted((repo / "content/npcs").glob("*.json"))
            if path.stem == "waywatcher"
        }
        self.quest_records = {
            path.stem: json.loads(path.read_text(encoding="utf-8"))
            for path in sorted((repo / "content/quests").glob("*.json"))
            if path.stem == "ashroad_vigil"
        }
        asset_ids = {detail["preview_asset"], fixture["preview_asset"], "asset.waywatcher"}
        for landmark in detail["layout"]["landmarks"]:
            if "asset" in landmark:
                asset_ids.add(landmark["asset"])
        for slot in detail["layout"]["slots"]:
            for entry in slot["roster"]:
                asset_ids.add(entry["asset"])
        for asset_id in sorted(asset_ids):
            model = asset_id.split(".")[1] + ".glb"
            (self.assets / model).write_bytes(b"fixture-" + asset_id.encode())
            digest = hashlib.sha256((self.assets / model).read_bytes()).hexdigest()
            (self.manifests / (asset_id.split(".")[1] + ".json")).write_text(json.dumps({
                "id": asset_id, "file": model, "sha256": digest,
            }), encoding="utf-8")
        (self.assets / "maps/nightfall_ashroad.glb").write_bytes(b"fixture-map-scene")
        self.write_json(self.maps, fixture)
        self.write_json(self.maps, detail)
        self.write_records(self.monsters, monster_records)
        self.write_records(self.combat, {"ashroad_slice": self.combat_record})
        self.write_records(self.skills, self.skill_records)
        self.write_records(self.npcs, self.npc_records)
        self.write_records(self.quests, self.quest_records)

    def write_json(self, directory, record):
        (directory / (record["id"].split(".")[1] + ".json")).write_text(
            json.dumps(record, ensure_ascii=False), encoding="utf-8")

    def write_records(self, directory, records):
        for old in directory.glob("*.json"):
            old.unlink()
        for stem, record in records.items():
            (directory / (stem + ".json")).write_text(
                json.dumps(record, ensure_ascii=False), encoding="utf-8")

    def compile(self, **kwargs):
        options = dict(combat_dir=self.combat, monster_dir=self.monsters, skill_dir=self.skills,
                       npc_dir=self.npcs, quest_dir=self.quests)
        options.update(kwargs)
        return compile_maps(self.schema, self.maps, self.manifests, self.assets, **options)

    def test_compiled_bundles_are_split_deterministic_and_versioned(self):
        client, server = self.compile()
        self.assertEqual((client, server), self.compile())
        self.assertEqual(client["content_version"], server["content_version"])
        map_id = "map.nightfall_ashroad"
        client_npc = client["npcs"][map_id][0]
        server_npc = server["npcs"][map_id][0]
        self.assertEqual(client_npc["id"], "npc.waywatcher")
        self.assertEqual(client_npc["display_name"], "守夜人·赫克")
        self.assertEqual(client_npc["title"], "边境守望")
        self.assertEqual(client_npc["asset"], "asset.waywatcher")
        self.assertEqual(client_npc["quests"], ["quest.ashroad_vigil"])
        self.assertEqual(set(server_npc), {"id", "map", "position_xz", "facing_xz",
                                            "interaction_radius_m", "quests"})
        public_text = json.dumps(client["npcs"], ensure_ascii=False)
        self.assertNotIn("dialogue", public_text)

        client_quest = client["quests"][map_id][0]
        server_quest = server["quests"][map_id][0]
        self.assertEqual(client_quest["id"], "quest.ashroad_vigil")
        self.assertEqual(client_quest["title"], "守夜契约")
        self.assertEqual(client_quest["giver_npc"], "npc.waywatcher")
        self.assertEqual(client_quest["objectives"][0]["monster"], "monster.ash_hound")
        self.assertEqual(client_quest["objectives"][0]["count"], 3)
        self.assertEqual(client_quest["reward"], {"xp": 100})
        self.assertIn("accepted", client_quest["dialogue"])
        self.assertIn("progress", client_quest["dialogue"])
        self.assertIn("completed", client_quest["dialogue"])
        self.assertEqual(set(server_quest), {"id", "map", "giver_npc", "objectives", "reward"})
        self.assertNotIn("dialogue", json.dumps(server["quests"], ensure_ascii=False))
        self.assertNotIn("守夜人", json.dumps(server["quests"], ensure_ascii=False))

        # Skills are whitelisted per side and keep server-only timing off the client.
        self.assertEqual(set(client["combat"][map_id]["skills"]["skill.flame_wheel"]),
                         {"display_name", "description", "range_m", "half_angle_deg",
                          "cast_ticks", "cooldown_ticks"})
        self.assertEqual(set(server["combat"][map_id]["skills"]["skill.flame_wheel"]),
                         {"range_m", "half_angle_deg", "cast_ticks", "impact_ticks",
                          "cooldown_ticks", "damage_percent"})

        # Every authored definition contributes to the shared content version.
        changed = copy.deepcopy(self.quest_records)
        changed["ashroad_vigil"]["dialogue"]["accepted"] += "。"
        self.write_records(self.quests, changed)
        updated, _ = self.compile()
        self.assertNotEqual(updated["content_version"], client["content_version"])
        self.write_records(self.quests, self.quest_records)
        npcs = copy.deepcopy(self.npc_records)
        npcs["waywatcher"]["interaction_radius_m"] = 2.8
        self.write_records(self.npcs, npcs)
        updated, _ = self.compile()
        self.assertNotEqual(updated["content_version"], client["content_version"])
        self.write_records(self.npcs, self.npc_records)
        skills = copy.deepcopy(self.skill_records)
        skills["flame_wheel"]["cooldown_ticks"] = 120
        self.write_records(self.skills, skills)
        updated, _ = self.compile()
        self.assertNotEqual(updated["content_version"], client["content_version"])

    def test_invalid_npc_quest_and_skill_content_is_rejected(self):
        def expect_npc(pattern, mutate):
            records = copy.deepcopy(self.npc_records)
            mutate(records["waywatcher"])
            self.write_records(self.npcs, records)
            with self.assertRaisesRegex(ValueError, pattern.replace("/", r"[\\/]")):
                self.compile()
            self.write_records(self.npcs, self.npc_records)

        def expect_quest(pattern, mutate):
            records = copy.deepcopy(self.quest_records)
            mutate(records["ashroad_vigil"])
            self.write_records(self.quests, records)
            with self.assertRaisesRegex(ValueError, pattern.replace("/", r"[\\/]")):
                self.compile()
            self.write_records(self.quests, self.quest_records)

        def expect_skill(pattern, mutate, name="flame_wheel"):
            records = copy.deepcopy(self.skill_records)
            mutate(records[name])
            self.write_records(self.skills, records)
            with self.assertRaisesRegex(ValueError, pattern.replace("/", r"[\\/]")):
                self.compile()
            self.write_records(self.skills, self.skill_records)

        expect_npc("outside bounds", lambda r: r.update(position_xz=[80.0, 19.6]))
        expect_npc("clear walkable ground", lambda r: r.update(position_xz=[0.0, 0.0]))
        expect_npc("camp safe zone", lambda r: r.update(position_xz=[-8.5, 19.0]))
        expect_npc("facing vector", lambda r: r.update(facing_xz=[0.0, 0.0]))
        expect_npc("missing asset", lambda r: r.update(asset="asset.ghost"))
        expect_npc("unknown quest", lambda r: r.update(quests=["quest.ghost"]))
        expect_quest("unknown giver NPC", lambda r: r.update(giver_npc="npc.ghost"))
        expect_quest("unknown monster", lambda r: r["objectives"][0].update(monster="monster.ghost"))
        expect_quest("must match file name", lambda r: r.update(id="quest.other"))
        expect_quest("quests/ashroad_vigil.json", lambda r: r.update(extra=True))
        expect_quest("quests/ashroad_vigil.json", lambda r: r["objectives"][0].update(count=0))
        npcs = copy.deepcopy(self.npc_records)
        npcs["waywatcher"]["quests"] = []
        self.write_records(self.npcs, npcs)
        with self.assertRaisesRegex(ValueError, "does not list it in quests"):
            self.compile()
        self.write_records(self.npcs, self.npc_records)
        npcs = copy.deepcopy(self.npc_records)
        npcs["waywatcher"]["quests"] = ["quest.ashroad_vigil", "quest.ashroad_vigil"]
        self.write_records(self.npcs, npcs)
        with self.assertRaisesRegex(ValueError, "waywatcher.json"):
            self.compile()
        self.write_records(self.npcs, self.npc_records)

        expect_skill("must match file name", lambda r: r.update(id="skill.other"))
        expect_skill("impact_ticks must be less than cast_ticks",
                     lambda r: r.update(impact_ticks=r["cast_ticks"]), name="wild_charge")
        expect_skill("skills/flame_wheel.json", lambda r: r.update(cast_ticks=14))
        expect_skill("skills/flame_wheel.json", lambda r: r.update(damage_percent=10))
        expect_skill("skills/flame_wheel.json", lambda r: r.update(extra=True))

        combat = copy.deepcopy(self.combat_record)
        combat["skills"] = ["skill.ghost"]
        self.write_records(self.combat, {"ashroad_slice": combat})
        with self.assertRaisesRegex(ValueError, "references unknown skill skill.ghost"):
            self.compile()
        self.write_records(self.combat, {"ashroad_slice": self.combat_record})

        with self.assertRaisesRegex(ValueError, "provided together"):
            self.compile(quest_dir=None)
        with self.assertRaisesRegex(ValueError, "skill sources require combat and monster sources"):
            self.compile(combat_dir=None, monster_dir=None)

    def test_sources_are_optional_and_do_not_leak_into_legacy_shapes(self):
        client, server = self.compile()
        legacy_client, legacy_server = self.compile(npc_dir=None, quest_dir=None)
        self.assertNotIn("npcs", legacy_client)
        self.assertNotIn("quests", legacy_server)
        self.assertEqual(legacy_client["combat"]["map.nightfall_ashroad"],
                         client["combat"]["map.nightfall_ashroad"])
        self.assertNotEqual(legacy_client["content_version"], client["content_version"])
        combat = copy.deepcopy(self.combat_record)
        combat.pop("skills")
        self.write_records(self.combat, {"ashroad_slice": combat})
        try:
            no_skills = self.compile(skill_dir=None, npc_dir=None, quest_dir=None)
            self.assertNotIn("skills", json.dumps(no_skills[0]["combat"]))
            self.assertNotIn("skills", json.dumps(no_skills[1]["combat"]))
            self.assertNotIn("npcs", no_skills[0])
            self.assertNotIn("quests", no_skills[1])
        finally:
            self.write_records(self.combat, {"ashroad_slice": self.combat_record})


if __name__ == "__main__":
    unittest.main()
