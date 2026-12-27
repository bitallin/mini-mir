import copy
import math
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import continent_content as cc


class ContinentContentTests(unittest.TestCase):
    def setUp(self):
        self.data = cc.build_all()

    def test_continent_scope_and_cross_references(self):
        data = self.data
        self.assertEqual(len(data["maps"]), 17)
        self.assertEqual(len(data["styles"]), 17)
        self.assertEqual(len(data["portals"]), 37)
        self.assertEqual(len(data["monsters"]), 25)
        self.assertEqual(len(data["items"]), 20)
        self.assertEqual(len(data["asset_registry"]), 48)
        self.assertEqual(data["build_all"] if "build_all" in data else data, cc.build_all())
        map_ids = {record["id"] for record in data["maps"].values()}
        asset_ids = {record["id"] for record in data["asset_registry"].values()}
        item_ids = {record["id"] for record in data["items"].values()}
        monster_ids = {record["id"] for record in data["monsters"].values()}
        for slug, record in data["maps"].items():
            self.assertIn(slug, data["styles"])
            for slot in record["layout"]["slots"]:
                for entry in slot["roster"]:
                    self.assertIn(entry["asset"], asset_ids | {"asset.ash_hound", "asset.barkkin"}, slot["id"])
                    monster_id = "monster." + entry["asset"].removeprefix("asset.")
                    self.assertIn(monster_id, monster_ids | {"monster.ash_hound", "monster.barkkin"})
            for landmark in record["layout"]["landmarks"]:
                if "asset" in landmark:
                    self.assertIn(landmark["asset"], asset_ids | {"asset.waygate_arch"})
        for slug, record in data["monsters"].items():
            self.assertIn(record["asset"], asset_ids, slug)
        for slug, record in data["items"].items():
            self.assertIn(record["asset"], asset_ids, slug)
            if "trade_peer" in record:
                self.assertIn(record["trade_peer"], item_ids)
                peer = data["items"][record["trade_peer"].removeprefix("item.")]
                self.assertEqual(peer.get("trade_peer"), record["id"])
        for slug, record in data["portals"].items():
            self.assertIn(record["map"], map_ids, slug)
            self.assertIn(record["target_map"], map_ids, slug)
        for slug, record in data["combat"].items():
            self.assertEqual(record["map"], data["maps"][slug]["id"])
            for asset_id, monster_id in record["monster_assets"].items():
                self.assertIn(asset_id, asset_ids | {"asset.ash_hound", "asset.barkkin"})
                self.assertTrue(monster_id in monster_ids or monster_id in {"monster.ash_hound", "monster.barkkin"})
            if record.get("safe"):
                self.assertEqual(record["monster_assets"], {})
        for slug, record in data["growth"].items():
            combat_monsters = set(data["combat"][slug]["monster_assets"].values())
            self.assertEqual(set(record["monsters"]), combat_monsters, slug)
            self.assertTrue(record["first_drop"] in item_ids or record["first_drop"] == "item.lost_moonspine")
            for reward in record["monsters"].values():
                self.assertLessEqual(sum(drop["weight"] for drop in reward["drops"]), 100)
        for slug, record in data["npcs"].items():
            self.assertIn(record["map"], map_ids)
            self.assertIn(record["asset"], asset_ids | {"asset.waywatcher"})
            for quest_id in record["quests"]:
                self.assertIn(quest_id.removeprefix("quest."), data["quests"])
        for slug, quest in data["quests"].items():
            for objective in quest["objectives"]:
                monster = objective["monster"]
                self.assertTrue(monster in monster_ids or monster in {"monster.ash_hound", "monster.barkkin"})
                self.assertIn(monster, {m for combat in data["combat"].values()
                                        for m in combat["monster_assets"].values()})

    def test_five_dungeons_with_floors_and_ten_distinct_bosses(self):
        data = self.data
        wild = data["maps"]["embermoon_wilds"]["layout"]
        field_bosses = [slot for slot in wild["slots"] if slot["kind"] == "boss"]
        self.assertEqual({slot["roster"][0]["asset"] for slot in field_bosses}, {
            "asset.ash_hound_alpha", "asset.bog_colossus", "asset.magma_colossus",
            "asset.frost_roc", "asset.eclipse_walker"})
        for slot in field_bosses:
            self.assertGreaterEqual(len(slot.get("roam_points_xz", [])), 2, slot["id"])
        dungeon_bosses = set()
        for theme, info in cc.DUNGEONS.items():
            self.assertGreaterEqual(len(info["slugs"]), 2)
            self.assertLessEqual(len(info["slugs"]), 4)
            for index, slug in enumerate(info["slugs"]):
                record = data["maps"][slug]
                layout = record["layout"]
                self.assertEqual(layout["kind"], "dungeon")
                self.assertEqual(data["styles"][slug]["biome"], theme)
                final = index == len(info["slugs"]) - 1
                boss_slots = [slot for slot in layout["slots"] if slot["kind"] == "boss"]
                if final:
                    self.assertEqual(len(boss_slots), 1, slug)
                    self.assertIn("boss_arena", layout)
                    dungeon_bosses.add(boss_slots[0]["roster"][0]["asset"])
                else:
                    self.assertEqual(boss_slots, [], slug)
                    self.assertNotIn("boss_arena", layout)
        self.assertEqual(len(dungeon_bosses), 5)
        self.assertEqual(len(dungeon_bosses | {slot["roster"][0]["asset"] for slot in field_bosses}), 10)
        for monster in data["monsters"].values():
            if monster["asset"] in dungeon_bosses or monster["asset"] in {
                    slot["roster"][0]["asset"] for slot in field_bosses}:
                self.assertIn("boss", monster, monster["id"])
        # Boss mechanics vary by attack shape, nova cadence/radius and enrage.
        signatures = {
            (m["stats"].get("shape", "cone"), m.get("boss", {}).get("nova_every_attacks", 0),
             m.get("boss", {}).get("nova_radius_m", 0), m["timings"]["telegraph_ticks"],
             m.get("boss", {}).get("enrage_hp_percent", 0))
            for m in data["monsters"].values() if "boss" in m
        }
        self.assertGreaterEqual(len(signatures), 8)

    def test_sanctuary_layout(self):
        city = self.data["maps"]["embermoon_city"]
        layout = city["layout"]
        polygon = layout["safe_zone"]["polygon_xz"]
        area = sum(x*v - u*z for (x,z), (u,v) in zip(polygon, polygon[1:]+polygon[:1])) / 2
        self.assertAlmostEqual(area / math.prod(city["bounds_m"]), .20, places=5)
        wayfinder = Path(__file__).resolve().parents[2] / "content/npcs/wayfinder.json"
        for npc in [*self.data["npcs"].values(), json.loads(wayfinder.read_text(encoding="utf8"))]:
            self.assertTrue(38 < math.hypot(*npc["position_xz"]) < 43)
        gates = [p for p in self.data["portals"].values() if p["map"] == city["id"]]
        self.assertEqual(sorted(p["min_level"] for p in gates), [1, 3, 6, 10, 13, 16])
        for gate in gates:
            self.assertGreater(math.hypot(*gate["position_xz"]) - gate["radius_m"], 45)
            if gate["min_level"] > 1:
                self.assertIn(gate["position_xz"], [road["points_xz"][-1] for road in layout["roads"]])

    def test_city_services_and_six_step_campaign_quests(self):
        city = self.data["maps"]["embermoon_city"]
        self.assertEqual(city["layout"]["kind"], "city")
        self.assertEqual(city["layout"]["slots"], [])
        services = {record["service"] for record in self.data["npcs"].values() if "service" in record}
        self.assertEqual(services, {"heal", "supply", "trade"})
        captain = self.data["npcs"]["captain_elowen"]
        self.assertEqual(len(captain["quests"]), 6)
        quests = [self.data["quests"][quest_id.removeprefix("quest.")] for quest_id in captain["quests"]]
        self.assertIn("monster.abyss_moonlord", [o["monster"] for o in quests[-1]["objectives"]])
        rewards = [quest["reward"]["xp"] for quest in quests]
        self.assertEqual(rewards, sorted(rewards))
        self.assertEqual(len(set(rewards)), 6)

    def test_asset_specs_textures_and_runtime_styles_are_complete(self):
        data = self.data
        archetypes = set()
        materials_seen = set()
        for slug, spec in data["asset_specs"].items():
            registry = data["asset_registry"][slug]
            texture = data["texture_specs"][slug]
            self.assertEqual(spec["id"], registry["id"])
            self.assertEqual(spec["display_name"], registry["display_name"])
            self.assertEqual(spec["category"], registry["category"])
            self.assertEqual(texture["asset"], spec["id"])
            self.assertEqual({entry["material"] for entry in texture["textures"]}, set(spec["materials"]))
            for material in spec["materials"]:
                self.assertNotIn(material, materials_seen)
                materials_seen.add(material)
                maps = [entry["map"] for entry in texture["textures"] if entry["material"] == material]
                self.assertEqual(sorted(maps), ["albedo", "orm"])
            if spec["generator"] == "continent_creature":
                archetypes.add(spec["archetype"])
                self.assertEqual(set(spec["animations"]), {"idle", "move", "attack", "hit", "death"})
                self.assertTrue(set(cc.REQUIRED_CREATURE_PALETTE) <= set(spec["palette"]))
            elif spec["generator"] == "continent_weapon":
                self.assertTrue(set(cc.REQUIRED_WEAPON_PALETTE) <= set(spec["palette"]))
            else:
                self.assertEqual(spec["archetype"] if "archetype" in spec else spec["style"], "crown_lord")
                self.assertTrue(set(spec["animations"]) == {"idle", "move", "attack", "hit", "death"})
        self.assertEqual(archetypes, {"humanoid", "toad", "arachnid", "golem", "wraith", "bird"})
        for slug, style in data["styles"].items():
            generator = "evernight" if slug == "embermoon_city" else "continent_map"
            self.assertEqual(style["generator"], f"production/generators/{generator}.py")
            self.assertEqual(style["biome"], cc.MAP_INFO[slug][4])
            for key in ("background", "ambient_color", "sun_color", "fill_color"):
                self.assertIn(key, style["lighting"])
            for material in ("earth", "verge", "road", "paving", "stone", "stone_light",
                             "rock", "rock_light", "wood", "root", "pine", "pine_tip",
                             "orchard_leaf", "moss", "cloth", "cloth_dark", "brass",
                             "flame", "ember", "warn_ground", "soil"):
                self.assertIn(material, style["palette"], (slug, material))

    def test_generation_is_deterministic(self):
        self.assertEqual(json.dumps(cc.build_all(), sort_keys=True, ensure_ascii=False),
                         json.dumps(copy.deepcopy(self.data), sort_keys=True, ensure_ascii=False))


if __name__ == "__main__":
    unittest.main()
