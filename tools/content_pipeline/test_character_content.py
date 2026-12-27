import copy
import json
import unittest
from pathlib import Path

import build_maps
import character_icons

REPO = Path(__file__).resolve().parents[2]


def load_quests():
    return {
        record["id"]: record
        for path in sorted((REPO / "content/quests").glob("*.json"))
        for record in [json.loads(path.read_text(encoding="utf-8"))]
    }


class CharacterContentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.schema_dir = REPO / "shared/schemas"
        cls.skills = build_maps.load_skill_content(cls.schema_dir, REPO / "content/skills")
        cls.quests = load_quests()
        cls.client, cls.server = build_maps.load_character_content(
            cls.schema_dir, REPO / "content/character", cls.skills, cls.quests)

    def test_character_catalog_is_deterministic_and_complete(self):
        client_again, server_again = build_maps.load_character_content(
            self.schema_dir, REPO / "content/character", self.skills, self.quests)
        self.assertEqual(json.dumps(self.client, sort_keys=True, ensure_ascii=False),
                         json.dumps(client_again, sort_keys=True, ensure_ascii=False))
        self.assertEqual(json.dumps(self.server, sort_keys=True, ensure_ascii=False),
                         json.dumps(server_again, sort_keys=True, ensure_ascii=False))
        self.assertEqual(self.client["id"], "character.core")
        self.assertEqual([group["key"] for group in self.client["groups"]],
                         ["base", "offense", "defense", "tempo", "elements", "moonlight"])
        stats = {entry["key"]: entry for entry in self.client["stats"]}
        self.assertEqual(len(stats), 26)
        self.assertEqual(stats["defense_reduction"]["group"], "base")
        self.assertTrue(stats["defense_reduction"]["derived"])
        self.assertEqual(stats["effective_hp"]["group"], "defense")
        self.assertTrue(stats["effective_hp"]["derived"])
        self.assertFalse(stats["damage_reduction"].get("derived", False))
        self.assertEqual(stats["damage_reduction"]["group"], "defense")
        for key, entry in stats.items():
            self.assertIn(entry["group"], [g["key"] for g in self.client["groups"]], key)
            self.assertIn(entry["format"], ("int", "percent", "percent1"), key)
            self.assertTrue(entry["description"], key)
            self.assertTrue(entry["effective_hint"], key)
        rules = self.client["rules"]
        self.assertEqual(rules["quickbar_slots"], 4)
        self.assertEqual(rules["starting_skill"], "skill.flame_wheel")
        self.assertEqual(rules["starting_title"], "title.night_watch")
        self.assertEqual(rules["pvp_damage_coefficient"], 60)
        self.assertEqual(rules["base_moonlight_max"], 100)
        self.assertEqual(rules["moonlight_cost_min"], 50)
        self.assertEqual(rules["player_poise_max"], 100)
        additive = set(stats) - {"defense_reduction", "effective_hp"}
        self.assertNotIn("xp_bonus", stats)
        self.assertEqual(set(rules["caps"]),
                         (additive - {"max_hp", "max_mp", "attack", "defense"}) | {"xp_bonus"})

        self.assertEqual(set(self.client["skills"]), {
            "skill.flame_wheel", "skill.moon_cleave", "skill.iron_vow",
            "skill.ember_heart", "skill.night_instinct",
            "skill.slaughter_sword", "skill.battle_trance", "skill.half_moon",
            "skill.pierce_thrust", "skill.fire_sword", "skill.wild_charge",
            "skill.sky_cleave", "skill.sun_chase",
        })
        flame = self.client["skills"]["skill.flame_wheel"]
        self.assertEqual((flame["kind"], flame["effect"], flame["max_level"]), ("active", "damage", 5))
        self.assertEqual(flame["damage_percent"], 150)
        self.assertEqual(flame["damage_per_level"], 15)
        self.assertEqual(flame["self_buff"], "buff.ember_afterglow")
        self.assertNotIn("cast_ticks", flame)
        self.assertNotIn("impact_ticks", flame)
        self.assertIn("cast_ticks", self.client["skills"]["skill.wild_charge"])
        self.assertEqual(flame["learn_cost"], {"points": 1, "gold": 20})
        self.assertEqual(len(flame["upgrade_costs"]), 4)
        iron = self.client["skills"]["skill.iron_vow"]
        self.assertEqual((iron["kind"], iron["effect"], iron["max_level"]), ("active", "buff", 1))
        self.assertEqual(iron["self_buff"], "buff.iron_vow")
        self.assertEqual(iron["upgrade_costs"], [])
        for passive_id in ("skill.ember_heart", "skill.night_instinct"):
            passive = self.client["skills"][passive_id]
            self.assertEqual(passive["kind"], "passive")
            self.assertTrue(passive["passive_bonus"])
            self.assertNotIn("damage_percent", passive)
        slaughter = self.client["skills"]["skill.slaughter_sword"]
        self.assertEqual((slaughter["kind"], slaughter["proc"]["trigger"]), ("passive", "basic_attack"))
        self.assertEqual((slaughter["proc"]["chance_percent"], slaughter["proc"]["damage_percent"]), (20, 35))
        self.assertNotIn("passive_bonus", slaughter)
        trance = self.client["skills"]["skill.battle_trance"]
        self.assertEqual((trance["effect"], trance["self_buff"], trance["max_level"]), ("toggle", "buff.battle_trance", 1))
        half = self.client["skills"]["skill.half_moon"]
        self.assertEqual((half["shape"], half["half_angle_deg"], half["damage_percent"]), ("cone", 115.0, 110))
        pierce = self.client["skills"]["skill.pierce_thrust"]
        self.assertEqual((pierce["shape"], pierce["line_width_m"], pierce["armor_pen_percent"]), ("line", 0.9, 50))
        self.assertEqual((pierce["far_bonus_percent"], pierce["far_distance_m"]), (25, 1.8))
        fire = self.client["skills"]["skill.fire_sword"]
        self.assertEqual((fire["effect"], fire["self_buff"], fire["imbue_bonus_percent"]), ("imbue", "buff.fire_blade", 90))
        self.assertEqual((fire["imbue_radius_m"], fire["imbue_splash_percent"]), (1.8, 60))
        charge = self.client["skills"]["skill.wild_charge"]
        self.assertEqual((charge["effect"], charge["shape"], charge["target_buff"]), ("dash", "dash", "debuff.stunned"))
        self.assertEqual((charge["dash_distance_m"], charge["dash_hit_radius_m"]), (3.2, 1.3))
        sky = self.client["skills"]["skill.sky_cleave"]
        self.assertEqual((sky["shape"], sky["execute_threshold_percent"], sky["execute_bonus_percent"]), ("line", 35, 35))
        self.assertEqual(sky["target_buff"], "debuff.armor_break")
        sun = self.client["skills"]["skill.sun_chase"]
        self.assertEqual((sun["shape"], sun["range_m"], sun["element"]), ("line", 5.0, "fire"))
        self.assertEqual(sun["target_buff"], "debuff.sun_scorch")
        self.assertEqual(set(self.server["skills"]), set(self.client["skills"]))

        self.assertEqual(set(self.client["buffs"]), {
            "buff.ember_afterglow", "buff.iron_vow", "buff.moon_blessing",
            "buff.fire_blade", "buff.battle_trance", "buff.moon_haste", "buff.moon_stride",
            "debuff.armor_break", "debuff.sun_scorch", "debuff.stunned", "debuff.frostbite",
        })
        self.assertEqual(self.client["buffs"]["debuff.stunned"]["control"], "stun")
        self.assertEqual(self.server["buffs"]["debuff.stunned"]["control"], "stun")
        self.assertEqual(self.client["buffs"]["buff.battle_trance"]["effects"],
                         {"attack": 10, "attack_speed": 8, "move_speed": 4, "defense": -4, "damage_reduction": -5})
        frostbite = self.client["buffs"]["debuff.frostbite"]
        self.assertEqual(frostbite["kind"], "debuff")
        self.assertTrue(all(value < 0 for value in frostbite["effects"].values()))
        self.assertEqual(frostbite["duration_ticks"], 100)
        self.assertEqual(self.server["buffs"]["buff.iron_vow"]["effects"],
                         {"defense": 12, "damage_reduction": 10})
        self.assertEqual(self.client["skills"]["skill.ember_heart"]["passive_bonus"],
                         {"max_hp": 14, "damage_reduction": 1})
        self.assertEqual(self.client["skills"]["skill.wild_charge"]["break_value"], 40)
        self.assertEqual(self.client["skills"]["skill.sky_cleave"]["break_value"], 30)
        self.assertEqual(self.client["skills"]["skill.slaughter_sword"]["break_value"], 8)
        self.assertEqual(self.server["skills"]["skill.fire_sword"]["break_value"], 25)

        titles = {title["id"]: title for title in self.client["titles"]}
        self.assertEqual(set(titles), {
            "title.night_watch", "title.ash_road_walker", "title.vigil_keeper",
            "title.ember_vanguard", "title.crypt_warden", "title.moon_warden",
        })
        self.assertEqual(titles["title.night_watch"]["condition"], {"kind": "always"})
        self.assertEqual(titles["title.ash_road_walker"]["condition"], {"kind": "level", "level": 3})
        self.assertEqual(titles["title.moon_warden"]["condition"], {"kind": "level", "level": 10})
        for title in titles.values():
            cond = title["condition"]
            if cond["kind"] == "quest":
                self.assertIn(cond["quest"], self.quests)
            if cond["kind"] == "level":
                self.assertLessEqual(cond["level"], 26)
        self.assertEqual(set(self.server["titles"]), set(titles))

        talents = self.client["talents"]
        self.assertEqual([b["id"] for b in talents["branches"]],
                         ["branch.offense", "branch.defense", "branch.utility"])
        self.assertEqual(len(talents["nodes"]), 9)
        nodes = {node["id"]: node for node in talents["nodes"]}
        for node in talents["nodes"]:
            self.assertIn(node["branch"], [b["id"] for b in talents["branches"]])
            self.assertGreaterEqual(node["tier"], 1)
            self.assertLessEqual(node["level_req"], 3)
            self.assertGreaterEqual(node["max_rank"], 1)
            self.assertIn("id", node)
            for req in node["requires"]:
                self.assertIn(req, nodes)
                self.assertLess(nodes[req]["tier"], node["tier"])
        self.assertEqual(set(self.server["talents"]["nodes"]), set(nodes))
        self.assertEqual(set(self.server["talents"]["branches"]),
                         {"branch.offense", "branch.defense", "branch.utility"})

        self.assertEqual(set(self.client["guilds"]), {"guild.nightwatch", "guild.emberforge"})
        self.assertEqual(self.client["guilds"]["guild.nightwatch"]["bonuses"],
                         {"damage_reduction": 3, "frost_resist": 10, "shadow_resist": 10, "poise": 5})
        self.assertEqual(self.client["guilds"]["guild.emberforge"]["bonuses"],
                         {"damage_bonus": 5, "fire_damage": 5, "fire_resist": 10})
        self.assertEqual(set(self.client["artifacts"]), {"artifact.moon_heart"})
        artifact = self.client["artifacts"]["artifact.moon_heart"]
        self.assertEqual((artifact["effect"], artifact["unlock_level"], artifact["cooldown_ticks"]),
                         ("lethal_guard", 2, 1800))
        self.assertEqual(self.server["artifacts"]["artifact.moon_heart"]["effect"], "lethal_guard")

    def test_icons_are_generated_deterministically_and_cover_catalog(self):
        icons = character_icons.all_character_icons()
        self.assertEqual(len(icons), 42)
        self.assertEqual(icons, character_icons.all_character_icons())
        icon_dir = REPO / "apps/client/combat/icons/character"
        files = {path.name: path.read_text(encoding="utf-8") for path in sorted(icon_dir.glob("*.svg"))}
        self.assertEqual(files, icons)
        names = set(character_icons.ICON_NAMES)
        referenced = set()
        for skill in self.client["skills"].values():
            referenced.add(skill["icon"])
        for buff in self.client["buffs"].values():
            referenced.add(buff["icon"])
        for branch in self.client["talents"]["branches"]:
            referenced.add(branch["icon"])
        for node in self.client["talents"]["nodes"]:
            referenced.add(node["icon"])
        for guild in self.client["guilds"].values():
            referenced.add(guild["icon"])
        for artifact in self.client["artifacts"].values():
            referenced.add(artifact["icon"])
        referenced.update({"tab_equipment", "tab_status", "tab_stats", "tab_skills", "tab_growth"})
        self.assertTrue(referenced <= names, sorted(referenced - names))

    def test_monster_elements_and_on_hit_buffs_match_character_catalog(self):
        buffs = set(self.server["buffs"])
        expectations = {
            "frost_raven": ("frost", "debuff.frostbite"),
            "magma_imp": ("fire", None),
            "void_crawler": ("shadow", None),
        }
        for stem, (element, on_hit) in expectations.items():
            record = json.loads((REPO / f"content/monsters/{stem}.json").read_text(encoding="utf-8"))
            self.assertEqual(record["stats"].get("element"), element)
            self.assertEqual(record.get("on_hit_buff"), on_hit)
            if on_hit:
                self.assertIn(on_hit, buffs)

    def test_character_validation_rejects_invalid_skills_and_references(self):
        schema = build_maps.Draft202012Validator(
            json.loads((self.schema_dir / "character.schema.json").read_text(encoding="utf-8")))
        base = json.loads((REPO / "content/character/core.json").read_text(encoding="utf-8"))
        schema.validate(base)

        # Skill content failures.
        bad_skills = copy.deepcopy(self.skills)
        del bad_skills["skill.flame_wheel"]["damage_percent"]
        with self.assertRaisesRegex(ValueError, "damage skill needs damage_percent"):
            build_maps.load_character_content(self.schema_dir, REPO / "content/character",
                                              bad_skills, self.quests)
        bad_skills = copy.deepcopy(self.skills)
        del bad_skills["skill.iron_vow"]["self_buff"]
        with self.assertRaisesRegex(ValueError, "buff skill needs self_buff"):
            build_maps.load_character_content(self.schema_dir, REPO / "content/character",
                                              bad_skills, self.quests)
        bad_skills = copy.deepcopy(self.skills)
        bad_skills["skill.ember_heart"]["passive_bonus"] = {"effective_hp": 5}
        with self.assertRaisesRegex(ValueError, "unknown stat effective_hp"):
            build_maps.load_character_content(self.schema_dir, REPO / "content/character",
                                              bad_skills, self.quests)
        bad_skills = copy.deepcopy(self.skills)
        bad_skills["skill.flame_wheel"]["upgrade_costs"] = bad_skills["skill.flame_wheel"]["upgrade_costs"][:2]
        with self.assertRaisesRegex(ValueError, "upgrade_costs must contain 4 entries"):
            build_maps.load_character_content(self.schema_dir, REPO / "content/character",
                                              bad_skills, self.quests)
        bad_skills = copy.deepcopy(self.skills)
        del bad_skills["skill.pierce_thrust"]["line_width_m"]
        with self.assertRaisesRegex(ValueError, "line_width_m"):
            build_maps.load_character_content(self.schema_dir, REPO / "content/character",
                                              bad_skills, self.quests)
        bad_skills = copy.deepcopy(self.skills)
        bad_skills["skill.sky_cleave"]["target_buff"] = "buff.iron_vow"
        with self.assertRaisesRegex(ValueError, "must be a debuff"):
            build_maps.load_character_content(self.schema_dir, REPO / "content/character",
                                              bad_skills, self.quests)
        bad_skills = copy.deepcopy(self.skills)
        duplicate_imbue = copy.deepcopy(bad_skills["skill.fire_sword"])
        duplicate_imbue["id"] = "skill.imbue_dup"
        bad_skills["skill.imbue_dup"] = duplicate_imbue
        with self.assertRaisesRegex(ValueError, "imbue buff buff.fire_blade is already used"):
            build_maps.load_character_content(self.schema_dir, REPO / "content/character",
                                              bad_skills, self.quests)
        bad_skills = copy.deepcopy(self.skills)
        bad_skills["skill.slaughter_sword"]["proc"]["trigger"] = "on_hit"
        with self.assertRaisesRegex(ValueError, "basic_attack"):
            build_maps.load_character_content(self.schema_dir, REPO / "content/character",
                                              bad_skills, self.quests)

        # Character catalog failures use a temporary copy of core.json.
        def load_mutated(mutate):
            record = copy.deepcopy(base)
            mutate(record)
            with self.assertRaises(ValueError) as caught:
                self._load_record(record)
            return str(caught.exception)

        self.assertIn("starting_skill", load_mutated(
            lambda r: r["rules"].update({"starting_skill": "skill.missing"})))
        self.assertIn("references unknown quest", load_mutated(
            lambda r: r["titles"][3]["condition"].update({"quest": "quest.missing"})))
        self.assertIn("must be in an earlier tier", load_mutated(
            lambda r: r["talents"]["nodes"][1].update({"requires": ["talent.duelist"]})))
        self.assertIn("is not one of", load_mutated(
            lambda r: r["talents"]["nodes"][0]["bonuses"].update({"defense_reduction": 5})))
        self.assertIn("debuff debuff.bad must not grant positive",
                      self._mutated_buff_error())

    def _mutated_buff_error(self):
        record = json.loads((REPO / "content/character/core.json").read_text(encoding="utf-8"))
        record["buffs"]["debuff.bad"] = {
            "display_name": "坏减益", "description": "bad", "kind": "debuff", "duration_ticks": 10,
            "icon": "frostbite", "effects": {"defense": 5},
        }
        try:
            self._load_record(record)
        except ValueError as error:
            return str(error)
        return ""

    def _load_record(self, record):
        import tempfile
        with tempfile.TemporaryDirectory() as work:
            directory = Path(work)
            (directory / "core.json").write_text(json.dumps(record, ensure_ascii=False), encoding="utf-8")
            return build_maps.load_character_content(self.schema_dir, directory, self.skills, self.quests)


if __name__ == "__main__":
    unittest.main()
