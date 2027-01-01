import hashlib
import json
import struct
import tempfile
import unittest
from pathlib import Path

import atlas_art
import atlas_icons
import generate_atlas_content
from build_maps import compile_maps


class AtlasContentTests(unittest.TestCase):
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
        directories = ("monsters", "combat", "items", "growth", "affixes", "skills", "npcs",
                       "quests", "portals", "events", "character", "atlas")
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

    def compile(self, atlas=True):
        return compile_maps(
            self.schema, self.maps, self.manifests, self.assets,
            combat_dir=self.root / "combat", monster_dir=self.root / "monsters",
            skill_dir=self.root / "skills", item_dir=self.root / "items",
            growth_dir=self.root / "growth", npc_dir=self.root / "npcs",
            quest_dir=self.root / "quests", portal_dir=self.root / "portals",
            event_dir=self.root / "events", affix_dir=self.root / "affixes",
            character_dir=self.root / "character", atlas_dir=self.root / "atlas" if atlas else None,
        )

    def _atlas(self):
        return json.loads((self.root / "atlas/atlas.json").read_text(encoding="utf-8"))

    def _write_atlas(self, record):
        (self.root / "atlas/atlas.json").write_text(
            json.dumps(record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    def test_checked_in_atlas_matches_generator(self):
        generated = generate_atlas_content.build_atlas(self.repo)
        tracked = json.loads((self.repo / "content/atlas/atlas.json").read_text(encoding="utf-8"))
        self.assertEqual(generated, tracked)
        self.assertNotIn("waypoints", generated)
        self.assertEqual(tracked["travel"]["modes"]["direct"]["gold"], 20)
        self.assertEqual(tracked["travel"]["modes"]["direct"]["cross_continent_gold"], 45)
        self.assertEqual(tracked["world"]["continents"][2]["status"], "locked")

    def test_atlas_compiles_to_client_and_server_views(self):
        client, server = self.compile()
        self.assertEqual((client, server), self.compile())
        atlas = client["atlas"]
        server_atlas = server["atlas"]
        self.assertEqual(client["content_version"], server["content_version"])
        self.assertEqual(atlas["schema_version"], 1)
        self.assertEqual(atlas["world"]["id"], "world.moonfall")
        self.assertIn("map.frostfall_outpost", atlas["maps"])
        self.assertEqual(set(atlas["pois"]), set(client["maps"]) - {"map.phase0_fixture"})
        city_pois = {poi["id"]: poi for poi in atlas["pois"]["map.embermoon_city"]}
        self.assertEqual(city_pois["poi.npc.wayfinder"]["details"]["service"], "travel")
        self.assertEqual(city_pois["poi.portal.city_to_wild"]["details"]["target_map"], "map.embermoon_wilds")
        self.assertEqual(city_pois["poi.portal.city_to_wild"]["details"]["target_name"], "余烬边关")
        # Every POI carries a position inside its map and a stable prefixed ID.
        for map_id, pois in atlas["pois"].items():
            record = json.loads((self.maps / (map_id.split(".", 1)[1] + ".json")).read_text(encoding="utf-8"))
            for poi in pois:
                self.assertTrue(poi["id"].startswith("poi."))
                self.assertEqual(poi["map"], map_id)
                x, z = poi["position_xz"]
                self.assertLess(abs(x), record["bounds_m"][0])
                self.assertLess(abs(z), record["bounds_m"][1])
        wilds_pois = atlas["pois"]["map.embermoon_wilds"]
        bosses = [poi for poi in wilds_pois if poi["kind"] == "boss"]
        self.assertEqual(len(bosses), 5)
        self.assertTrue(all(poi["details"]["monster"].startswith("monster.") for poi in bosses))
        self.assertFalse(any(poi["kind"] == "waypoint" for pois in atlas["pois"].values() for poi in pois))
        self.assertNotIn("waypoints", atlas)
        self.assertEqual(server_atlas["maps"]["map.embermoon_city"]["category"], "city")
        self.assertEqual(server_atlas["maps"]["map.frostfall_outpost"]["category"], "outpost")
        self.assertEqual(server_atlas["maps"]["map.frostfall_outpost"]["recommended_level"], [5, 12])
        self.assertNotIn("short_name", server_atlas["maps"]["map.embermoon_city"])
        self.assertNotIn("pois", server_atlas)
        boss_arena = server_atlas["maps"]["map.crown_sanctum"]["regions"][0]
        self.assertEqual(sorted(boss_arena["forbid"]), ["direct", "random", "town"])
        # Legacy bundles without an atlas stay valid for isolated unit tests.
        legacy_client, legacy_server = self.compile(atlas=False)
        self.assertNotIn("atlas", legacy_client)
        self.assertNotIn("atlas", legacy_server)

    def test_atlas_changes_content_version(self):
        baseline, _ = self.compile()
        atlas = self._atlas()
        atlas["travel"]["modes"]["direct"]["display_name"] = "星界直达"
        self._write_atlas(atlas)
        changed, changed_server = self.compile()
        self.assertNotEqual(baseline["content_version"], changed["content_version"])
        self.assertEqual(changed["atlas"]["travel"]["modes"]["direct"]["display_name"], "星界直达")
        self.assertEqual(changed_server["atlas"]["travel"]["modes"]["direct"]["display_name"], "星界直达")

    def test_invalid_atlas_content_is_rejected(self):
        original = self._atlas()

        def mutate(caller):
            atlas = json.loads(json.dumps(original))
            caller(atlas)
            self._write_atlas(atlas)
            with self.assertRaises(ValueError):
                self.compile()

        cases = {
            "missing map": lambda a: a["maps"].pop("map.embermoon_wilds"),
            "unknown map": lambda a: a["maps"].__setitem__("map.ghost", a["maps"]["map.embermoon_city"]),
            "bad category": lambda a: a["maps"]["map.embermoon_wilds"].__setitem__("category", "city"),
            "unknown continent": lambda a: a["maps"]["map.embermoon_city"].__setitem__("continent", "continent.nowhere"),
            "reversed recommended level": lambda a: a["maps"]["map.embermoon_wilds"].__setitem__(
                "recommended_level", [10, 5]),
            "direct no cost": lambda a: a["travel"]["modes"]["direct"].__setitem__("gold", 0),
            "direct declares item count without item": lambda a: a["travel"]["modes"]["direct"].__setitem__(
                "item_count", 1),
            "unknown travel item": lambda a: a["travel"]["modes"]["town"].__setitem__("item", "item.missing_scroll"),
            "random no cost": lambda a: a["travel"]["modes"]["random"].__setitem__("gold", 0) or
                a["travel"]["modes"]["random"].__setitem__("item", ""),
            "duplicate region": lambda a: a["maps"]["map.embermoon_wilds"]["regions"].append(
                json.loads(json.dumps(a["maps"]["map.embermoon_city"]["regions"][0]))),
            "region outside bounds": lambda a: a["maps"]["map.embermoon_city"]["regions"][1]["polygon_xz"].__setitem__(
                0, [500, 500]),
            "unknown schema field": lambda a: a["world"].__setitem__("moon", True),
        }
        for label, caller in cases.items():
            with self.subTest(label=label):
                mutate(caller)
        # Cross-continent travel cannot be cheaper than local travel.
        atlas = json.loads(json.dumps(original))
        atlas["travel"]["modes"]["direct"]["cross_continent_gold"] = 5
        self._write_atlas(atlas)
        with self.assertRaises(ValueError):
            self.compile()

    def test_atlas_art_is_original_deterministic_and_sized(self):
        atlas, records = atlas_art.load_sources(self.repo)
        frostfall = next(c for c in atlas["world"]["continents"] if c["id"] == "continent.frostfall")
        first = atlas_art.render_continent(frostfall, atlas["maps"], records)
        second = atlas_art.render_continent(frostfall, atlas["maps"], records)
        self.assertEqual(first, second)
        self.assertEqual(first[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(struct.unpack(">II", first[16:24]), atlas_art.CONTINENT_SIZE)
        world = atlas_art.render_world(atlas["world"])
        self.assertEqual(world, atlas_art.render_world(atlas["world"]))
        self.assertEqual(struct.unpack(">II", world[16:24]), atlas_art.WORLD_SIZE)

    def test_checked_in_atlas_art_matches_generator(self):
        atlas, records = atlas_art.load_sources(self.repo)
        for continent in atlas["world"]["continents"]:
            if continent["status"] != "open":
                continue
            rendered = atlas_art.render_continent(continent, atlas["maps"], records)
            tracked = (self.repo / "apps/client/generated/atlas_art" / continent["art"]).read_bytes()
            self.assertEqual(rendered, tracked)

    def test_map_and_scroll_icons_are_complete_and_tracked(self):
        icons = atlas_icons.all_icons()
        self.assertEqual(icons, atlas_icons.all_icons())
        for name in ("npc", "boss", "portal", "quest", "travel_town", "travel_random",
                     "nav_route", "layer_world", "scroll_return"):
            self.assertIn(name + ".svg", icons)
            self.assertTrue(icons[name + ".svg"].startswith("<svg"))
            self.assertIn("</svg>", icons[name + ".svg"])
        self.assertNotIn("waypoint.svg", icons)
        self.assertNotIn("travel_waypoint.svg", icons)
        self.assertNotEqual(icons["scroll_return.svg"], icons["scroll_random.svg"])
        for name, content in icons.items():
            self.assertEqual((self.repo / "apps/client/combat/icons/map" / name).read_text(encoding="utf-8"), content)
        for slug in ("return_scroll", "random_scroll"):
            self.assertTrue((self.repo / f"apps/client/combat/icons/items/{slug}.svg").is_file())


if __name__ == "__main__":
    unittest.main()
