"""Deterministic content definitions for the First Continent (Embermoon March).

Pure data builders consumed by generate_first_continent.py and tests. Every map,
monster, item, asset spec, texture spec and runtime style is derived from the
tables below so the whole continent can be regenerated from parameters.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "production/art/evernight"))
import plan as sanctuary

import equipment_content
import inventory_content

REQUIRED_CREATURE_PALETTE = [
    "base", "base_dark", "base_light", "armor", "armor_dark", "armor_light",
    "trim", "cloth", "cloth_dark", "bone", "bone_light", "glow", "eye",
    "deep", "wood", "leather", "blade", "blade_light",
]
REQUIRED_WEAPON_PALETTE = [
    "blade", "blade_light", "trim", "wood", "leather", "glow", "deep", "armor", "armor_dark",
]

PALETTES = {
    "crypt": {
        "base": "8494a3", "base_dark": "485663", "base_light": "b7c6d4",
        "armor": "a5b4c4", "armor_dark": "56687c", "armor_light": "e3eef6",
        "trim": "7fd4b4", "cloth": "6a5b8e", "cloth_dark": "3e3559",
        "bone": "ece3ca", "bone_light": "fdf6e2", "glow": "67e0c2",
        "eye": "8ff5d8", "deep": "1b212b", "wood": "765846",
        "leather": "6e574e", "blade": "e0e8ee", "blade_light": "f7fcff",
    },
    "mire": {
        "base": "7ca965", "base_dark": "466940", "base_light": "aed889",
        "armor": "9b8c63", "armor_dark": "5c583a", "armor_light": "d5cfa1",
        "trim": "d6c06d", "cloth": "6d8a5c", "cloth_dark": "3f5439",
        "bone": "e6dfbd", "bone_light": "f9f1d4", "glow": "c2ea75",
        "eye": "e4ff95", "deep": "1b2620", "wood": "765338",
        "leather": "63573b", "blade": "bfd9a8", "blade_light": "e9f9d4",
    },
    "forge": {
        "base": "9a644a", "base_dark": "57382c", "base_light": "cc8f62",
        "armor": "8f93a5", "armor_dark": "4c505e", "armor_light": "d3d6e4",
        "trim": "e6ab55", "cloth": "885043", "cloth_dark": "4c2d27",
        "bone": "ecdcbb", "bone_light": "fcf1d3", "glow": "ff9145",
        "eye": "ffc46b", "deep": "241715", "wood": "80583a",
        "leather": "6a4f41", "blade": "dfe3e9", "blade_light": "fff6e0",
    },
    "frost": {
        "base": "77a1c3", "base_dark": "3e5c79", "base_light": "b5d6f1",
        "armor": "acc4dc", "armor_dark": "546e88", "armor_light": "f0f9ff",
        "trim": "cbe8fa", "cloth": "597b9f", "cloth_dark": "344d6c",
        "bone": "edf4f6", "bone_light": "feffff", "glow": "a6e9ff",
        "eye": "d0f8ff", "deep": "1a2839", "wood": "735d4e",
        "leather": "5d5452", "blade": "d3ebfa", "blade_light": "faffff",
    },
    "abyss": {
        "base": "7b68a9", "base_dark": "423567", "base_light": "b99de3",
        "armor": "8a80b7", "armor_dark": "4b436d", "armor_light": "e0d6f7",
        "trim": "e0be70", "cloth": "644b91", "cloth_dark": "392c59",
        "bone": "e8e0f6", "bone_light": "faf6ff", "glow": "ea72ff",
        "eye": "92f5ff", "deep": "1d1733", "wood": "5e4f75",
        "leather": "52466b", "blade": "dcd2f6", "blade_light": "fcf8ff",
    },
    "npc_sera": {
        "base": "d6c5aa", "base_dark": "8c7862", "base_light": "f4ebda",
        "armor": "e3d4b9", "armor_dark": "948269", "armor_light": "fdf7e9",
        "trim": "e3bf74", "cloth": "ebe3ce", "cloth_dark": "a0937c",
        "bone": "eedfbf", "bone_light": "fff6de", "glow": "8fe6cf",
        "eye": "8fe6cf", "deep": "1f1c1c", "wood": "66503a",
        "leather": "59463a", "blade": "e0ecec", "blade_light": "ffffff",
    },
    "npc_bran": {
        "base": "927152", "base_dark": "503b2b", "base_light": "c09a6e",
        "armor": "929ba6", "armor_dark": "505864", "armor_light": "d0d9e1",
        "trim": "d9a861", "cloth": "7a5341", "cloth_dark": "452f26",
        "bone": "ecdcbf", "bone_light": "fff2d8", "glow": "ffb45c",
        "eye": "ffd28a", "deep": "1c1819", "wood": "6c4b30",
        "leather": "574033", "blade": "d8e0e5", "blade_light": "f9feff",
    },
    "npc_ilya": {
        "base": "9570aa", "base_dark": "543866", "base_light": "c39ad8",
        "armor": "c09a6c", "armor_dark": "735333", "armor_light": "edd0a6",
        "trim": "edc374", "cloth": "855a98", "cloth_dark": "4a315f",
        "bone": "f0e4cf", "bone_light": "fff8e6", "glow": "7fe3e0",
        "eye": "7fe3e0", "deep": "1e1626", "wood": "6a4c36",
        "leather": "544034", "blade": "e3ebef", "blade_light": "fcffff",
    },
}

# slug, display name, archetype, height, bulk, seed, role, theme, materials, patterns, look, notes
CREATURE_ASSETS = [
    ("bone_guard", "蚀骸守卫", "humanoid", 1.95, 1.05, 301, "normal", "crypt",
     ["BoneGuardArmor", "BoneGuardCloth"], ("stone", "cloth"),
     {"armor": "bone", "head": "skull", "shoulders": "spikes", "weapon": "sword",
      "ribs": True, "chest_gem": False},
     "守夜军陵一层：锈骨甲与残破骨刃的墓穴守卫"),
    ("crypt_spider", "蚀网蛛", "arachnid", 1.15, 1.15, 302, "normal", "crypt",
     ["CryptSpiderChitin", "CryptSpiderVenom"], ("leather", "crystal"),
     {"spikes": False},
     "守夜军陵：青绿毒囊与骨白斑纹的墓网巨蛛"),
    ("bone_captain", "蚀骸队长", "humanoid", 2.2, 1.15, 303, "elite", "crypt",
     ["BoneCaptainPlate", "BoneCaptainCloth"], ("metal", "cloth"),
     {"armor": "plate", "head": "horned", "shoulders": "horns", "weapon": "greatsword",
      "cape": True, "chest_gem": True},
     "守夜军陵精英：双角铁盔、披风与重斩骨剑"),
    ("mire_toad", "泥沼巨蟾", "toad", 1.25, 1.3, 311, "normal", "mire",
     ["MireToadHide", "MireToadGlow"], ("leather", "crystal"),
     {"crown": False},
     "蚀骨深渊：湿地巨蟾，喉囊与背疣散发沼光"),
    ("mire_vine", "沼蔓妖", "humanoid", 1.7, 0.95, 312, "normal", "mire",
     ["MireVineBody", "MireVineBloom"], ("wood", "leather"),
     {"armor": "bone", "head": "hood", "shoulders": "none", "weapon": "sickle",
      "robe": True, "ribs": True, "chest_gem": False},
     "蚀骨深渊：藤蔓缠骨的水泽妖物，持镰状气根"),
    ("mire_priest", "沼泽祭司", "humanoid", 2.0, 0.95, 313, "elite", "mire",
     ["MirePriestRobe", "MirePriestTrim"], ("cloth", "crystal"),
     {"armor": "plate", "head": "hood", "shoulders": "round", "weapon": "scepter",
      "robe": True, "cape": True, "halo": True},
     "蚀骨深渊精英：兜帽长袍、苔金权杖与幽绿光环"),
    ("mire_matriarch", "沼泽母后", "toad", 2.35, 1.7, 314, "dungeon_boss", "mire",
     ["MireMatriarchHide", "MireMatriarchCrown"], ("leather", "metal"),
     {"crown": True},
     "蚀骨深渊首领：冠冕巨蟾，腹囊鼓胀、冠刺燃着沼光"),
    ("bog_colossus", "泥沼巨像", "golem", 3.3, 1.6, 315, "field_boss", "mire",
     ["BogColossusMoss", "BogColossusStone"], ("stone", "leather"),
     {"molten": False, "crown": False, "horns": False},
     "沉雾野外首领：覆满苔藓与藤根的古代泥沼傀儡"),
    ("magma_imp", "熔岩小鬼", "humanoid", 1.3, 0.85, 321, "normal", "forge",
     ["MagmaImpSkin", "MagmaImpEmber"], ("leather", "crystal"),
     {"armor": "plate", "head": "horned", "shoulders": "spikes", "weapon": "dagger"},
     "熔脊深坑：矮小狡捷的熔岩小鬼，双角与短匕"),
    ("iron_golem", "铁铸魔像", "golem", 2.6, 1.35, 322, "normal", "forge",
     ["IronGolemPlate", "IronGolemCore"], ("metal", "stone"),
     {"molten": False, "crown": False, "horns": False},
     "熔脊深坑：铆接铁板与核心炉芯的矿道魔像"),
    ("forge_overseer", "熔炉监工", "humanoid", 2.15, 1.3, 323, "elite", "forge",
     ["ForgeOverseerPlate", "ForgeOverseerLeather"], ("metal", "leather"),
     {"armor": "plate", "head": "helm", "shoulders": "horns", "weapon": "maul", "shield": True},
     "熔脊深坑精英：角盔重甲、熔铁巨锤与铁盾"),
    ("forge_tyrant", "卡戎·熔炉暴君", "golem", 3.4, 1.8, 324, "dungeon_boss", "forge",
     ["ForgeTyrantIron", "ForgeTyrantMagma"], ("metal", "crystal"),
     {"molten": True, "crown": True, "horns": True},
     "熔脊深坑首领：铁冠熔核的巨型熔炉暴君"),
    ("magma_colossus", "熔脉巨像", "golem", 3.2, 1.7, 325, "field_boss", "forge",
     ["MagmaColossusRock", "MagmaColossusCore"], ("stone", "crystal"),
     {"molten": True, "crown": False, "horns": True},
     "熔脊野外首领：岩壳裂隙中奔涌橙色熔脉的巨像"),
    ("frost_raven", "霜羽鸦", "bird", 1.15, 1.0, 331, "normal", "frost",
     ["FrostRavenFeather", "FrostRavenIce"], ("cloth", "metal"),
     {"boss_crest": False},
     "霜鸦冰堡：冰蓝羽翼的白霜渡鸦"),
    ("ice_guard", "霜甲卫士", "humanoid", 2.05, 1.1, 332, "normal", "frost",
     ["IceGuardPlate", "IceGuardCloak"], ("metal", "cloth"),
     {"armor": "plate", "head": "helm", "shoulders": "round", "weapon": "sword",
      "shield": True, "cape": True},
     "霜鸦冰堡：覆霜重甲、冰纹盾与披风的卫士"),
    ("frost_centurion", "霜鸦百夫长", "humanoid", 2.3, 1.2, 333, "elite", "frost",
     ["FrostCenturionPlate", "FrostCenturionFur"], ("metal", "leather"),
     {"armor": "plate", "head": "winged", "shoulders": "spikes", "weapon": "greatsword",
      "shield": True, "cape": True},
     "霜鸦冰堡精英：翼盔尖肩、重剑与冰纹大盾"),
    ("frost_roc", "霜鸦巨鹏", "bird", 2.9, 1.5, 335, "field_boss", "frost",
     ["FrostRocPlume", "FrostRocTalon"], ("cloth", "crystal"),
     {"boss_crest": True},
     "霜鸦野外首领：展开冰焰翼羽的巨鹏"),
    ("star_acolyte", "星蚀信徒", "humanoid", 1.85, 0.95, 341, "normal", "abyss",
     ["StarAcolyteRobe", "StarAcolyteMask"], ("cloth", "crystal"),
     {"armor": "plate", "head": "hood", "shoulders": "none", "weapon": "staff",
      "robe": True, "chest_gem": True},
     "月蚀圣陵：披星纹兜帽袍、持晶杖的信徒"),
    ("void_crawler", "虚空爬行者", "arachnid", 1.4, 1.2, 342, "normal", "abyss",
     ["VoidCrawlerShell", "VoidCrawlerGlow"], ("stone", "crystal"),
     {"spikes": True},
     "月蚀圣陵：背甲尖刺与紫晶复眼的虚空巨蛛"),
    ("moon_priest", "月井祭司", "humanoid", 2.15, 1.0, 343, "elite", "abyss",
     ["MoonPriestBone", "MoonPriestRobe"], ("stone", "cloth"),
     {"armor": "bone", "head": "skull", "helm": "crown", "shoulders": "spikes",
      "weapon": "scepter", "robe": True, "ribs": True, "halo": True},
     "月蚀圣陵精英：骨冠骷髅祭司、骨杖与紫色光轮"),
    ("eclipse_walker", "蚀月行者", "wraith", 2.4, 1.2, 345, "field_boss", "abyss",
     ["EclipseWalkerShroud", "EclipseWalkerVoid"], ("cloth", "crystal"),
     {"thorns": True, "crown": True, "halo": True},
     "深渊野外首领：悬浮破袍、荆棘冠与蚀月轮环的幽影"),
    ("healer_sera", "治愈者·塞拉", "humanoid", 1.68, 0.95, 351, "npc", "npc_sera",
     ["SeraRobe", "SeraTrim"], ("cloth", "metal"),
     {"armor": "plate", "head": "hood", "shoulders": "none", "weapon": "staff",
      "robe": True, "cape": True, "halo": True, "chest_gem": True},
     "余烬月城治疗牧师：白袍金饰、兜帽与治疗法杖"),
    ("quartermaster_bran", "军需官·布兰", "humanoid", 1.82, 1.15, 352, "npc", "npc_bran",
     ["BranPlate", "BranLeather"], ("metal", "leather"),
     {"armor": "plate", "head": "helm", "shoulders": "round", "weapon": "hammer", "shield": True},
     "余烬月城军需官：厚甲铁盔、战锤与补给盾"),
    ("merchant_ilya", "行商·伊莉亚", "humanoid", 1.62, 0.95, 353, "npc", "npc_ilya",
     ["IlyaRobe", "IlyaTrim"], ("cloth", "leather"),
     {"armor": "plate", "head": "hood", "shoulders": "none", "weapon": "none",
      "robe": True, "cape": True, "chest_gem": False},
     "余烬月城行商：紫金长袍、兜帽披风与货囊"),
]

# Dungeon bosses share the theme palette but with individual signatures.
CREATURE_ASSETS += [
    ("bishop_morgen", "莫尔根主教", "humanoid", 2.6, 1.05, 304, "dungeon_boss", "crypt",
     ["MorgenArmor", "MorgenCloth"], ("metal", "cloth"),
     {"armor": "plate", "head": "hood", "shoulders": "round", "weapon": "scepter",
      "robe": True, "cape": True, "halo": True, "chest_gem": True},
     "守夜军陵首领：幽绿光轮与教主权杖的墓穴主教"),
    ("frost_duchess", "伊瑟琳·霜鸦公爵", "humanoid", 2.55, 1.0, 334, "dungeon_boss", "frost",
     ["FrostDuchessRobe", "FrostDuchessPlate"], ("cloth", "metal"),
     {"armor": "plate", "head": "crowned", "shoulders": "spikes", "weapon": "scythe",
      "robe": True, "cape": True, "halo": True},
     "霜鸦冰堡首领：冠盔冰后、霜披与长柄冰镰"),
    ("abyss_moonlord", "厄里倪斯·深渊月主", "humanoid", 3.0, 1.2, 344, "dungeon_boss", "abyss",
     ["MoonlordPlate", "MoonlordVoid"], ("metal", "crystal"),
     {"armor": "plate", "head": "crowned", "shoulders": "horns", "weapon": "scythe",
      "robe": True, "cape": True, "halo": True},
     "月蚀圣陵首领：双角冰冠、星蚀重甲与月镰的深渊月主"),
]


# slug, display name, style, tier, attack_bonus, seed, region, materials, accent_pattern, curve, geom_scale
WEAPON_ROWS = [
    ("cryptbone_blade", "蚀骨长刃", "sabre", "rare", 12, 401, "crypt", ("CryptboneMetal", "CryptboneWrap"), "leather", 0.26, 1.0),
    ("gravewarden_axe", "守墓战斧", "waraxe", "rare", 18, 402, "crypt", ("GravewardenMetal", "GravewardenWrap"), "leather", 0.0, 1.0),
    ("kaz_fangblade", "卡兹噬牙刃", "glaive", "epic", 24, 403, "crypt", ("KazFangMetal", "KazFangWrap"), "leather", 0.22, 1.08),
    ("morgen_moonscythe", "莫尔根月镰", "scythe", "epic", 32, 404, "crypt", ("MorgenMetal", "MorgenWrap"), "leather", 0.0, 1.08),
    ("bogfang_cleaver", "沼牙劈刀", "waraxe", "rare", 28, 411, "mire", ("BogfangMetal", "BogfangWrap"), "leather", 0.0, 1.0),
    ("lily_reaper", "睡莲收割者", "scythe", "rare", 36, 412, "mire", ("LilyReaperMetal", "LilyReaperWrap"), "leather", 0.0, 1.0),
    ("bogmaw_greatclub", "沼喉巨棒", "maul", "epic", 42, 413, "mire", ("BogmawMetal", "BogmawWrap"), "wood", 0.0, 1.06),
    ("serla_tidescepter", "瑟拉潮汐权杖", "staff", "epic", 50, 414, "mire", ("SerlaMetal", "SerlaWrap"), "leather", 0.0, 1.08),
    ("cinderpick_maul", "熔镐重锤", "maul", "rare", 48, 421, "forge", ("CinderpickMetal", "CinderpickWrap"), "wood", 0.0, 1.0),
    ("emberbrand_sword", "余烬烙剑", "greatsword", "rare", 58, 422, "forge", ("EmberbrandMetal", "EmberbrandWrap"), "leather", 0.0, 1.0),
    ("magma_heart_axe", "熔心战斧", "waraxe", "epic", 66, 423, "forge", ("MagmaHeartMetal", "MagmaHeartWrap"), "leather", 0.0, 1.08),
    ("karon_forgehammer", "卡戎熔炉锤", "maul", "epic", 76, 424, "forge", ("KaronMetal", "KaronWrap"), "leather", 0.0, 1.12),
    ("frostfeather_saber", "霜羽弯刀", "sabre", "rare", 70, 431, "frost", ("FrostfeatherMetal", "FrostfeatherWrap"), "leather", 0.28, 1.0),
    ("glacier_greatsword", "冰川巨剑", "greatsword", "rare", 82, 432, "frost", ("GlacierMetal", "GlacierWrap"), "leather", 0.0, 1.0),
    ("frostroc_talon", "霜鹏利爪", "glaive", "epic", 94, 433, "frost", ("FrostrocMetal", "FrostrocWrap"), "leather", 0.18, 1.1),
    ("yselin_frostscythe", "伊瑟琳霜镰", "scythe", "epic", 106, 434, "frost", ("YselinMetal", "YselinWrap"), "leather", 0.0, 1.1),
    ("voidfang_glaive", "虚牙长戟", "glaive", "rare", 98, 441, "abyss", ("VoidfangMetal", "VoidfangWrap"), "leather", 0.2, 1.0),
    ("eclipse_warblade", "蚀月战刃", "sabre", "rare", 114, 442, "abyss", ("EclipseWarMetal", "EclipseWarWrap"), "leather", 0.3, 1.0),
    ("eclipse_shardblade", "蚀晶巨刃", "greatsword", "epic", 128, 443, "abyss", ("EclipseShardMetal", "EclipseShardWrap"), "crystal", 0.0, 1.08),
    ("erinys_moonblade", "厄里倪斯月刃", "greatsword", "epic", 144, 444, "abyss", ("ErinysMetal", "ErinysWrap"), "leather", 0.0, 1.14),
]

WEAPON_PALETTES = {
    "crypt": {"blade": "c8d2d6", "blade_light": "f2fbff", "trim": "7fd4b4", "wood": "3b2a24",
              "leather": "2a1e1a", "glow": "67e0c2", "deep": "10131a", "armor": "6d7b88", "armor_dark": "2f3945"},
    "mire": {"blade": "a9c28f", "blade_light": "e0f2c4", "trim": "baa55b", "wood": "3c2b1e",
             "leather": "2f2a1d", "glow": "b8e06a", "deep": "0c130f", "armor": "5b5234", "armor_dark": "2b2a1a"},
    "forge": {"blade": "c7cbd0", "blade_light": "fff2da", "trim": "d18b3f", "wood": "493021",
              "leather": "2c1c17", "glow": "ff7a2a", "deep": "130c0a", "armor": "46474d", "armor_dark": "1f2127"},
    "frost": {"blade": "bfdcef", "blade_light": "f5fdff", "trim": "b9d6ea", "wood": "44342c",
              "leather": "2a2524", "glow": "9fe6ff", "deep": "0b131d", "armor": "6c8399", "armor_dark": "2e3d4e"},
    "abyss": {"blade": "c9bdea", "blade_light": "f7f0ff", "trim": "c9a85d", "wood": "332b43",
              "leather": "241d2f", "glow": "e05cff", "deep": "0a0715", "armor": "4b4468", "armor_dark": "231f36"},
}

WEAPON_STYLE_DIMS = {
    "sabre": (0.62, 0.68, 0.026, 0.032, 1.02, 0.22),
    "greatsword": (0.68, 0.80, 0.032, 0.038, 1.42, 0.42),
    "waraxe": (0.62, 0.88, 0.030, 0.036, 0.78, 0.44),
    "scythe": (0.68, 1.08, 0.028, 0.034, 1.05, 0.34),
    "maul": (0.64, 0.92, 0.032, 0.038, 0.86, 0.36),
    "staff": (0.66, 0.96, 0.026, 0.032, 0.72, 0.34),
    "glaive": (0.68, 0.92, 0.026, 0.032, 1.12, 0.28),
}

ANIMATIONS = {
    "idle": {"frames": 30, "loop": True},
    "move": {"frames": 30, "loop": True},
    "attack": {"frames": 24, "loop": False},
    "hit": {"frames": 12, "loop": False},
    "death": {"frames": 30, "loop": False},
}

ORM_RANGES = {
    "metal": ([0.30, 0.48], [0.05, 0.16], [0.82, 1.0]),
    "leather": ([0.58, 0.82], [0.0, 0.04], [0.82, 1.0]),
    "cloth": ([0.76, 0.95], [0.0, 0.0], [0.84, 1.0]),
    "stone": ([0.64, 0.90], [0.0, 0.04], [0.80, 1.0]),
    "wood": ([0.58, 0.82], [0.0, 0.03], [0.82, 1.0]),
    "crystal": ([0.18, 0.40], [0.05, 0.18], [0.86, 1.0]),
}


def camel(slug):
    return "".join(part.capitalize() for part in slug.split("_"))


def texture_spec(asset_id, slug, materials, patterns, seed, size):
    entries = []
    for index, material in enumerate(materials):
        pattern = patterns[index]
        base_seed = seed + index * 7
        low, high = ORM_RANGES[pattern][0]
        metal_low, metal_high = ORM_RANGES[pattern][1]
        occ_low, occ_high = ORM_RANGES[pattern][2]
        entries.append({
            "name": f"{slug}_{material.lower()}_albedo.png", "material": material,
            "map": "albedo", "width": size, "height": size, "color_space": "srgb",
            "channels": "RGB", "pattern": {"type": pattern, "seed": base_seed, "strength": 1.0},
        })
        entries.append({
            "name": f"{slug}_{material.lower()}_orm.png", "material": material,
            "map": "orm", "width": size, "height": size, "color_space": "linear",
            "channels": "RGB",
            "pattern": {"type": "orm", "seed": base_seed + 3, "roughness": [low, high],
                        "metallic": [metal_low, metal_high], "occlusion": [occ_low, occ_high]},
        })
    return {"schema_version": 1, "asset": asset_id, "textures": entries}


def provenance():
    return {
        "author": "Mini Legend", "license": "internal-original",
        "usage": "Mini Legend runtime, previews and production review",
        "restrictions": "Generated from the checked-in specification; no external art, textures or third-party models",
        "external_sources": [],
    }


def preview_path(group):
    return f"docs/reports/phase-2/assets/{group}.png"


def creature_assets():
    specs, textures, registry = {}, {}, {}
    for (slug, name, archetype, height, bulk, seed, role, theme, materials, patterns, look, notes) in CREATURE_ASSETS:
        asset_id = f"asset.{slug}"
        if role == "normal":
            size, triangles, byte_budget = 128, 5200, 640000
        elif role == "elite":
            size, triangles, byte_budget = 256, 6400, 850000
        elif role == "npc":
            size, triangles, byte_budget = 256, 5400, 850000
        else:
            size, triangles, byte_budget = 256, 8000, 1300000
        group = "continent-npcs" if role == "npc" else (
            "continent-bosses" if role in ("field_boss", "dungeon_boss") else "continent-monsters")
        category = "character" if role == "npc" else "monster"
        spec = {
            "id": asset_id, "display_name": name, "category": category, "version": 1, "seed": seed,
            "purpose": f"first_continent_{role}", "generator": "continent_creature",
            "rights": "Internal original geometry generated from this specification",
            "units": "m", "origin": "feet_between", "archetype": archetype,
            "materials": materials, "palette": dict(PALETTES[theme]),
            "geometry": {"height_m": height, "bulk": bulk}, "look": look, "sockets": [],
            "animations": ANIMATIONS,
            "budget": {"triangles": triangles, "materials": 2, "bones": 48, "bytes": byte_budget,
                       "texture_max_px": 256, "lod1_max_ratio": 0.78},
            "lod": {"decimate_ratio": 0.65},
        }
        specs[slug] = spec
        textures[slug] = texture_spec(asset_id, slug, materials, patterns, seed, size)
        registry[slug] = {
            "schema_version": 1, "id": asset_id, "display_name": name, "category": category,
            "version": 1, "generator": "production/generators/continent_creature.py",
            "source": f"production/art/assets/{slug}.json",
            "texture_spec": f"production/art/textures/{slug}.json",
            "model": f"{slug}.glb", "manifest": f"{slug}.json",
            "origin": "feet_between", "units": "m", "provenance": provenance(),
            "review": {"status": "pending", "reviewer": None, "date": None,
                       "notes": f"第一大陆原创程序化资产（{archetype}）：{notes}；待美术评审"},
            "preview": preview_path(group),
            "import": {"format": "glb", "y_up": True, "fps": 30, "generate_lods": True},
        }
    return specs, textures, registry


def alpha_hound_asset():
    slug = "ash_hound_alpha"
    asset_id = "asset.ash_hound_alpha"
    spec = {
        "id": asset_id, "display_name": "烬牙首领", "category": "monster", "version": 1, "seed": 361,
        "purpose": "first_continent_field_boss", "generator": "monster",
        "rights": "Internal original geometry generated from this specification",
        "units": "m", "origin": "feet_between", "tier": "boss", "style": "crown_lord",
        "sockets": [], "materials": ["AshAlphaHide", "AshAlphaBone"],
        "palette": {"hide": "3a2224", "moss": "9b3a22", "bone": "ead7b5", "eye": "ffb23d",
                    "deep": "171217", "stone": "4b3a36"},
        "geometry": {"height_m": 2.05, "body_length_m": 2.1, "body_radius_m": 0.5,
                     "body_center_z_m": 1.25, "leg_spread_m": 0.48, "front_leg_y_m": 0.62,
                     "hind_leg_y_m": -0.5, "leg_radius_m": 0.15, "neck_length_m": 0.58,
                     "head_radius_m": 0.30, "horn_length_m": 0.66, "tail_length_m": 0.7},
        "features": {"side_antler_branches": 2, "back_plates": 3, "raised_foreclaw": False,
                     "hulking": True, "forelimb_scale": 1.35, "shoulder_hump": 0.3},
        "animations": ANIMATIONS,
        "budget": {"triangles": 5000, "materials": 2, "bones": 28, "bytes": 800000,
                   "texture_max_px": 256, "lod1_max_ratio": 0.7},
        "lod": {"decimate_ratio": 0.65},
    }
    textures = texture_spec(asset_id, slug, spec["materials"], ("leather", "stone"), 361, 256)
    entry = {
        "schema_version": 1, "id": asset_id, "display_name": spec["display_name"],
        "category": "monster", "version": 1, "generator": "production/generators/monster.py",
        "source": f"production/art/assets/{slug}.json",
        "texture_spec": f"production/art/textures/{slug}.json",
        "model": f"{slug}.glb", "manifest": f"{slug}.json", "origin": "feet_between", "units": "m",
        "provenance": provenance(),
        "review": {"status": "pending", "reviewer": None, "date": None,
                   "notes": "第一大陆野外首领：沿用相位 2 怪物骨架的双角烬牙巨犬；待美术评审"},
        "preview": preview_path("continent-bosses"),
        "import": {"format": "glb", "y_up": True, "fps": 30, "generate_lods": True},
    }
    return spec, textures, entry


TRADE_PEERS = {
    "cryptbone_blade": "gravewarden_axe", "gravewarden_axe": "cryptbone_blade",
    "bogfang_cleaver": "lily_reaper", "lily_reaper": "bogfang_cleaver",
    "cinderpick_maul": "emberbrand_sword", "emberbrand_sword": "cinderpick_maul",
    "frostfeather_saber": "glacier_greatsword", "glacier_greatsword": "frostfeather_saber",
    "voidfang_glaive": "eclipse_warblade", "eclipse_warblade": "voidfang_glaive",
}


def weapon_progression(rarity, attack_bonus):
    """Archive a legacy continent weapon into the tier curves and affix pools."""
    if attack_bonus < 20:
        item_tier = 1
    elif attack_bonus < 40:
        item_tier = 2
    elif attack_bonus < 60:
        item_tier = 3
    elif attack_bonus < 90:
        item_tier = 4
    else:
        item_tier = 5
    level_req = 2 if item_tier == 1 else item_tier * 4 - 2
    if rarity == "epic":
        pool = (["butcher", "keen", "precise", "deadly", "swift", "breaker"] if item_tier <= 2
                else ["butcher", "keen", "deadly", "authority", "moonwrath", "moondraw"])
    elif item_tier <= 1:
        pool = ["keen", "butcher", "precise", "swift", "deadly"]
    else:
        pool = ["keen", "butcher", "precise", "breaker", "ember", "moondraw"]
    return item_tier, level_req, pool


def weapon_assets():
    specs, textures, registry, items = {}, {}, {}, {}
    for (slug, name, style, tier, bonus, seed, region, materials, accent, curve, scale) in WEAPON_ROWS:
        asset_id = f"asset.{slug}"
        below, above, shaft_r, grip_r, blade_len, blade_w = WEAPON_STYLE_DIMS[style]
        geometry = {
            "shaft_below_grip_m": round(below * (1.0 + (scale - 1.0) * 0.4), 3),
            "shaft_above_grip_m": round(above, 3),
            "shaft_radius_m": shaft_r, "grip_radius_m": grip_r,
            "blade_length_m": round(blade_len * scale, 3),
            "blade_width_m": round(blade_w * scale, 3),
        }
        if curve:
            geometry["curve_m"] = curve
        spec = {
            "id": asset_id, "display_name": name, "category": "equipment", "version": 1, "seed": seed,
            "purpose": "first_continent_relic_weapon", "generator": "continent_weapon",
            "rights": "Internal original geometry generated from this specification",
            "units": "m", "origin": "grip", "attachment_socket": "weapon_r", "style": style,
            "tier": tier, "materials": list(materials), "palette": dict(WEAPON_PALETTES[region]),
            "geometry": geometry,
            "budget": {"triangles": 1600, "materials": 2, "bytes": 520000,
                       "texture_max_px": 256, "lod1_max_ratio": 0.78},
            "lod": {"decimate_ratio": 0.65},
        }
        specs[slug] = spec
        textures[slug] = texture_spec(asset_id, slug, materials, ("metal", accent), seed, 256)
        registry[slug] = {
            "schema_version": 1, "id": asset_id, "display_name": name, "category": "equipment",
            "version": 1, "generator": "production/generators/continent_weapon.py",
            "source": f"production/art/assets/{slug}.json",
            "texture_spec": f"production/art/textures/{slug}.json",
            "model": f"{slug}.glb", "manifest": f"{slug}.json", "origin": "grip", "units": "m",
            "provenance": provenance(),
            "review": {"status": "pending", "reviewer": None, "date": None,
                       "notes": f"第一大陆 {region} 主题原创武器（{style}/{tier}，+{bonus} 攻击）；待美术评审"},
            "preview": preview_path("continent-weapons"),
            "import": {"format": "glb", "y_up": True, "fps": 30, "generate_lods": True},
        }
        item_tier, level_req, pool = weapon_progression(tier, bonus)
        items[slug] = {
            "schema_version": 1, "id": f"item.{slug}", "display_name": name, "kind": "equipment",
            "asset": asset_id, "slot": "weapon", "rarity": tier, "attack_bonus": bonus,
            "tier": item_tier, "level_req": level_req,
            "starter": False,
            "affix_pool": [f"affix.{affix}" for affix in pool],
        }
        if slug in TRADE_PEERS:
            items[slug]["trade_peer"] = f"item.{TRADE_PEERS[slug]}"
    return specs, textures, registry, items


def stats(hp, attack, speed, aggro, leash, attack_range, attack_radius, half_angle, body, standoff, shape=None):
    data = {
        "max_hp": hp, "attack_damage": attack, "move_speed_mps": speed,
        "aggro_radius_m": aggro, "leash_radius_m": leash, "attack_range_m": attack_range,
        "attack_radius_m": attack_radius, "attack_half_angle_deg": half_angle,
        "body_radius_m": body, "standoff_radius_m": standoff,
    }
    if shape:
        data["shape"] = shape
    return data


def boss(enrage, speed_mult, damage_mult, coop, nova_every=None, nova_radius=None, nova_mult=None, nova_bonus=None):
    data = {"enrage_hp_percent": enrage, "enrage_move_speed_multiplier": speed_mult,
            "enrage_damage_multiplier": damage_mult, "coop_radius_m": coop}
    if nova_every is not None:
        data.update({"nova_every_attacks": nova_every, "nova_radius_m": nova_radius,
                     "nova_damage_multiplier": nova_mult, "nova_bonus_ticks": nova_bonus})
    return data


# slug, display, asset slug, region, stats, timings, boss dict or None, xp, drops
MONSTER_ROWS = [
    ("bone_guard", "蚀骸守卫", "bone_guard", "crypt",
     stats(170, 14, 1.9, 4.5, 7.5, 1.7, 2.0, 36, 0.45, 1.45),
     {"telegraph_ticks": 14, "recover_ticks": 16, "respawn_ticks": 180}, None, 30,
     [("cryptbone_blade", 22), ("gravewarden_axe", 14)]),
    ("crypt_spider", "蚀网蛛", "crypt_spider", "crypt",
     stats(140, 12, 2.5, 5.0, 7.5, 1.6, 1.85, 32, 0.5, 1.4),
     {"telegraph_ticks": 10, "recover_ticks": 12, "respawn_ticks": 160}, None, 26,
     [("cryptbone_blade", 18), ("gravewarden_axe", 20)]),
    ("bone_captain", "蚀骸队长", "bone_captain", "crypt",
     stats(620, 22, 1.8, 6.0, 9.0, 1.9, 2.4, 40, 0.55, 1.5),
     {"telegraph_ticks": 20, "recover_ticks": 22, "respawn_ticks": 420}, None, 110,
     [("gravewarden_axe", 50), ("cryptbone_blade", 30)]),
    ("ash_hound_alpha", "烬牙首领", "ash_hound_alpha", "crypt",
     stats(1900, 26, 2.15, 6.5, 12.0, 2.3, 2.8, 46, 0.95, 1.55),
     {"telegraph_ticks": 20, "recover_ticks": 22, "respawn_ticks": 840},
     boss(45, 1.35, 1.35, 14), 360, [("kaz_fangblade", 100)]),
    ("bishop_morgen", "莫尔根主教", "bishop_morgen", "crypt",
     stats(2400, 28, 1.55, 6.5, 11.0, 2.8, 3.2, 180, 1.0, 1.7, "ring"),
     {"telegraph_ticks": 26, "recover_ticks": 26, "respawn_ticks": 900},
     boss(45, 1.2, 1.3, 14, 2, 3.8, 1.35, 6), 420, [("morgen_moonscythe", 96), ("still_night_crown", 4)]),

    ("mire_toad", "泥沼巨蟾", "mire_toad", "mire",
     stats(420, 26, 1.7, 4.6, 8.0, 2.0, 2.3, 38, 0.6, 1.5),
     {"telegraph_ticks": 16, "recover_ticks": 18, "respawn_ticks": 200}, None, 85,
     [("bogfang_cleaver", 22), ("lily_reaper", 14)]),
    ("mire_vine", "沼蔓妖", "mire_vine", "mire",
     stats(360, 30, 1.85, 5.2, 8.5, 2.2, 2.5, 34, 0.55, 1.5),
     {"telegraph_ticks": 18, "recover_ticks": 20, "respawn_ticks": 220}, None, 95,
     [("bogfang_cleaver", 16), ("lily_reaper", 20)]),
    ("mire_priest", "沼泽祭司", "mire_priest", "mire",
     stats(1400, 40, 1.65, 6.0, 10.0, 2.4, 2.9, 42, 0.75, 1.6),
     {"telegraph_ticks": 22, "recover_ticks": 24, "respawn_ticks": 480}, None, 260,
     [("lily_reaper", 50), ("bogfang_cleaver", 30)]),
    ("bog_colossus", "泥沼巨像", "bog_colossus", "mire",
     stats(5200, 46, 1.35, 6.5, 12.0, 2.8, 3.4, 180, 1.15, 1.7, "ring"),
     {"telegraph_ticks": 30, "recover_ticks": 30, "respawn_ticks": 960},
     boss(50, 1.15, 1.35, 15, 3, 4.2, 1.4, 8), 780, [("bogmaw_greatclub", 100)]),
    ("mire_matriarch", "沼泽母后", "mire_matriarch", "mire",
     stats(5600, 44, 1.6, 6.5, 11.0, 2.6, 3.6, 70, 1.15, 1.6),
     {"telegraph_ticks": 26, "recover_ticks": 28, "respawn_ticks": 1020},
     boss(50, 1.2, 1.3, 15, 3, 4.4, 1.3, 6), 900, [("serla_tidescepter", 96), ("vigil_seal", 4)]),

    ("magma_imp", "熔岩小鬼", "magma_imp", "forge",
     stats(760, 42, 2.45, 5.0, 8.5, 1.8, 2.1, 36, 0.45, 1.4),
     {"telegraph_ticks": 12, "recover_ticks": 14, "respawn_ticks": 190}, None, 170,
     [("cinderpick_maul", 22), ("emberbrand_sword", 14)]),
    ("iron_golem", "铁铸魔像", "iron_golem", "forge",
     stats(1250, 52, 1.45, 4.8, 8.5, 2.1, 2.6, 46, 0.75, 1.55),
     {"telegraph_ticks": 22, "recover_ticks": 26, "respawn_ticks": 260}, None, 220,
     [("cinderpick_maul", 16), ("emberbrand_sword", 20)]),
    ("forge_overseer", "熔炉监工", "forge_overseer", "forge",
     stats(2700, 62, 1.7, 6.0, 10.0, 2.4, 3.0, 44, 0.85, 1.6),
     {"telegraph_ticks": 24, "recover_ticks": 26, "respawn_ticks": 520}, None, 520,
     [("emberbrand_sword", 50), ("cinderpick_maul", 30)]),
    ("magma_colossus", "熔脉巨像", "magma_colossus", "forge",
     stats(8800, 72, 1.4, 6.5, 12.0, 2.8, 3.5, 50, 1.2, 1.7),
     {"telegraph_ticks": 30, "recover_ticks": 28, "respawn_ticks": 1020},
     boss(50, 1.2, 1.4, 16, 3, 4.5, 1.45, 6), 1450, [("magma_heart_axe", 100)]),
    ("forge_tyrant", "卡戎·熔炉暴君", "forge_tyrant", "forge",
     stats(9800, 78, 1.45, 7.0, 12.0, 3.0, 3.8, 180, 1.25, 1.7, "ring"),
     {"telegraph_ticks": 32, "recover_ticks": 30, "respawn_ticks": 1080},
     boss(45, 1.25, 1.4, 16, 2, 4.8, 1.5, 8), 1700, [("karon_forgehammer", 96), ("dusk_moonblade", 4)]),

    ("frost_raven", "霜羽鸦", "frost_raven", "frost",
     stats(1180, 58, 2.7, 5.5, 9.0, 1.9, 2.2, 34, 0.5, 1.45),
     {"telegraph_ticks": 12, "recover_ticks": 14, "respawn_ticks": 190}, None, 300,
     [("frostfeather_saber", 22), ("glacier_greatsword", 14)]),
    ("ice_guard", "霜甲卫士", "ice_guard", "frost",
     stats(1950, 70, 1.75, 5.0, 9.0, 2.1, 2.5, 40, 0.62, 1.5),
     {"telegraph_ticks": 18, "recover_ticks": 22, "respawn_ticks": 240}, None, 380,
     [("frostfeather_saber", 16), ("glacier_greatsword", 20)]),
    ("frost_centurion", "霜鸦百夫长", "frost_centurion", "frost",
     stats(4100, 84, 1.85, 6.0, 10.5, 2.4, 3.0, 46, 0.85, 1.6),
     {"telegraph_ticks": 24, "recover_ticks": 26, "respawn_ticks": 540}, None, 850,
     [("glacier_greatsword", 50), ("frostfeather_saber", 30)]),
    ("frost_roc", "霜鸦巨鹏", "frost_roc", "frost",
     stats(12600, 96, 2.35, 7.0, 13.0, 2.7, 3.5, 52, 1.15, 1.65),
     {"telegraph_ticks": 26, "recover_ticks": 24, "respawn_ticks": 1080},
     boss(45, 1.35, 1.4, 16, 3, 4.6, 1.4, 5), 2200, [("frostroc_talon", 100)]),
    ("frost_duchess", "伊瑟琳·霜鸦公爵", "frost_duchess", "frost",
     stats(13800, 104, 1.8, 7.0, 12.0, 2.9, 3.7, 48, 1.05, 1.65),
     {"telegraph_ticks": 28, "recover_ticks": 26, "respawn_ticks": 1140},
     boss(50, 1.25, 1.45, 16, 3, 4.9, 1.5, 8), 2600, [("yselin_frostscythe", 96), ("frost_vow", 4)]),

    ("star_acolyte", "星蚀信徒", "star_acolyte", "abyss",
     stats(1950, 84, 1.9, 5.4, 9.0, 2.2, 2.6, 36, 0.55, 1.5),
     {"telegraph_ticks": 16, "recover_ticks": 18, "respawn_ticks": 220}, None, 560,
     [("voidfang_glaive", 22), ("eclipse_warblade", 14)]),
    ("void_crawler", "虚空爬行者", "void_crawler", "abyss",
     stats(1750, 80, 2.6, 5.6, 9.5, 1.9, 2.2, 34, 0.55, 1.45),
     {"telegraph_ticks": 12, "recover_ticks": 14, "respawn_ticks": 200}, None, 620,
     [("voidfang_glaive", 16), ("eclipse_warblade", 20)]),
    ("moon_priest", "月井祭司", "moon_priest", "abyss",
     stats(6000, 104, 1.75, 6.2, 11.0, 2.5, 3.1, 44, 0.85, 1.6),
     {"telegraph_ticks": 24, "recover_ticks": 26, "respawn_ticks": 560}, None, 1350,
     [("eclipse_warblade", 50), ("voidfang_glaive", 30)]),
    ("eclipse_walker", "蚀月行者", "eclipse_walker", "abyss",
     stats(19000, 120, 1.95, 7.0, 13.0, 2.8, 3.6, 46, 1.05, 1.65),
     {"telegraph_ticks": 26, "recover_ticks": 24, "respawn_ticks": 1140},
     boss(45, 1.3, 1.4, 17, 2, 4.7, 1.35, 5), 3800, [("eclipse_shardblade", 96), ("dawn_sigil", 4)]),
    ("abyss_moonlord", "厄里倪斯·深渊月主", "abyss_moonlord", "abyss",
     stats(24000, 132, 1.7, 7.0, 12.0, 3.1, 4.0, 180, 1.25, 1.7, "ring"),
     {"telegraph_ticks": 32, "recover_ticks": 28, "respawn_ticks": 1200},
     boss(40, 1.25, 1.5, 18, 2, 5.2, 1.55, 9), 5200, [("erinys_moonblade", 96), ("moonstride_boots", 4)]),
]


MONSTER_ELEMENTS = {
    "frost_raven": "frost",
    "magma_imp": "fire",
    "void_crawler": "shadow",
}

MONSTER_ON_HIT_BUFFS = {
    "frost_raven": "debuff.frostbite",
}


def monster_records():
    records = {}
    for (slug, name, asset_slug, region, stat_block, timings, boss_block, xp, drops) in MONSTER_ROWS:
        stats = dict(stat_block)
        if slug in MONSTER_ELEMENTS:
            stats["element"] = MONSTER_ELEMENTS[slug]
        record = {
            "schema_version": 1, "id": f"monster.{slug}", "display_name": name,
            "asset": f"asset.{asset_slug}", "stats": stats, "timings": timings,
        }
        if slug in MONSTER_ON_HIT_BUFFS:
            record["on_hit_buff"] = MONSTER_ON_HIT_BUFFS[slug]
        if boss_block:
            record["boss"] = boss_block
        records[slug] = record
    return records


def growth_rewards():
    rewards = {}
    for (slug, name, asset_slug, region, stat_block, timings, boss_block, xp, drops) in MONSTER_ROWS:
        rewards[f"monster.{slug}"] = {
            "xp": xp,
            "drops": [{"item": f"item.{item_slug}", "weight": weight} for item_slug, weight in drops],
        }
    return rewards


# ---------------------------------------------------------------------------
# Map layout helpers
# ---------------------------------------------------------------------------

def rect_poly(cx, cz, hx, hz, chamfer=0.0):
    if chamfer <= 0:
        return [[cx - hx, cz - hz], [cx + hx, cz - hz], [cx + hx, cz + hz], [cx - hx, cz + hz]]
    c = chamfer
    return [[cx - hx + c, cz - hz], [cx + hx - c, cz - hz], [cx + hx, cz - hz + c],
            [cx + hx, cz + hz - c], [cx + hx - c, cz + hz], [cx - hx + c, cz + hz],
            [cx - hx, cz + hz - c], [cx - hx, cz - hz + c]]


def octagon_poly(cx, cz, rx, rz):
    return [[round(cx + rx * math.cos(math.pi / 8 + i * math.pi / 4), 3),
             round(cz + rz * math.sin(math.pi / 8 + i * math.pi / 4), 3)] for i in range(8)]


def minimap_block(bx, bz, scale=0.125):
    width, height = int(bx / scale), int(bz / scale)
    ox, oy = width * 0.5, height * 0.5
    return {
        "width_px": width, "height_px": height, "meters_per_px": scale,
        "origin_px": [ox, oy], "north": "-z",
        "bearing_anchors": {
            "north": {"world_xz": [0.0, -bz * 0.5], "px": [ox, oy - bz * 0.5 / scale]},
            "south": {"world_xz": [0.0, bz * 0.5], "px": [ox, oy + bz * 0.5 / scale]},
            "west": {"world_xz": [-bx * 0.5, 0.0], "px": [ox - bx * 0.5 / scale, oy]},
            "east": {"world_xz": [bx * 0.5, 0.0], "px": [ox + bx * 0.5 / scale, oy]},
        },
    }


CAMERA_INTEREST_RADIUS_M = 20.0
CAMERA_BLOCK = {
    "azimuth_deg": 35.0,
    "pitch_deg": 56.0,
    "follow_span_m": 12.6,
    "crowded_span_m": 14.0,
    "zoom_min_span_m": 10.4,
    "zoom_max_span_m": 14.0,
    "zoom_step": 1.1,
    "review_span_m": 22.0,
    "follow_damping": 10.0,
    "dead_zone_m": 0.25,
    "look_ahead_m": 1.0,
    "target_bias": 0.10,
    "max_target_bias_m": 2.0,
    "bounds_margin_m": 0.0,
    "lod0_min_pixel_height": 40.0,
    "cutaway_radius_m": 1.8,
    "cutaway_cone": 0.14,
    "cutaway_reach_m": 12.0,
    "cutaway_strength": 1.0,
    "occlusion_policy_order": ["composition_placement", "camera_height", "local_cutaway"],
}


def camera_block():
    return dict(CAMERA_BLOCK)


def anchor(aid, role, pos, facing=None):
    entry = {"id": f"anchor.{aid}", "role": role, "position_xz": list(pos)}
    if facing is not None:
        entry["facing_xz"] = list(facing)
    return entry


def landmark(lid, name, kind, pos, approach, radius, height, tags, symbol, asset=None):
    entry = {"id": f"landmark.{lid}", "display_name": name, "kind": kind,
             "position_xz": list(pos), "approach_xz": list(approach),
             "radius_m": radius, "height_m": height, "occlusion_tags": list(tags),
             "minimap_symbol": symbol}
    if asset:
        entry["asset"] = asset
    return entry


def circle_blocker(bid, pos, radius, height, tag=None):
    entry = {"id": f"block.{bid}", "kind": "circle", "center_xz": list(pos),
             "radius_m": radius, "height_m": height}
    if tag:
        entry["occlusion_tag"] = tag
    return entry


def box_blocker(bid, pos, size, height, tag=None):
    entry = {"id": f"block.{bid}", "kind": "box", "center_xz": list(pos),
             "size_xz": list(size), "height_m": height}
    if tag:
        entry["occlusion_tag"] = tag
    return entry


def road(rid, kind, width, points):
    return {"id": f"road.{rid}", "kind": kind, "width_m": width,
            "points_xz": [list(p) for p in points]}


def route(rid, kind, points):
    return {"id": f"route.{rid}", "kind": kind, "points_xz": [list(p) for p in points]}


def slot(sid, kind, pos, radius, roster, first=False, roam=None):
    entry = {"id": f"slot.{sid}", "kind": kind, "position_xz": list(pos),
             "group_radius_m": radius,
             "roster": [{"asset": f"asset.{asset_slug}", "count": count} for asset_slug, count in roster]}
    if first:
        entry["first_encounter"] = True
    if roam:
        entry["roam_points_xz"] = [list(point) for point in roam]
    return entry


def occluder(oid, kind, pos, radius, height, tags, policy="reposition_first", count=None):
    entry = {"id": f"occ.{oid}", "kind": kind, "position_xz": list(pos),
             "radius_m": radius, "height_m": height, "tags": list(tags), "policy": policy}
    if count is not None:
        entry["count"] = count
    return entry


def layout_shell(bx, bz, kind):
    return {
        "kind": kind,
        "coordinate_system": {"up": "+y", "plane": "xz", "unit": "m"},
        "tile_origin_xz_m": [0.0, 0.0], "character_radius_m": 0.4,
        "minimap": minimap_block(bx, bz), "camera": camera_block(),
    }


def map_record(map_id, name, bounds, spawn, scene_slug, layout):
    return {
        "schema_version": 1, "id": map_id, "display_name": name,
        "bounds_m": list(bounds), "interest_radius_m": CAMERA_INTEREST_RADIUS_M,
        "spawn_xz_m": list(spawn),
        "preview_asset": "asset.waygate_arch",
        "scene_glb": f"maps/{scene_slug}.glb", "layout": layout,
    }


# ---------------------------------------------------------------------------
# Main city: 余烬月城
# ---------------------------------------------------------------------------

CITY_ID = "map.embermoon_city"


def city_layout():
    layout = layout_shell(sanctuary.SIZE, sanctuary.SIZE, "city")
    layout["minimap"] = minimap_block(sanctuary.SIZE, sanctuary.SIZE, .1)
    # The sanctuary circle matches the rune-bound plaza rim built by evernight.py.
    step = math.tau / 32
    layout["safe_zone"] = {"id": "safe.embermoon_city",
                           "polygon_xz": [sanctuary.polar(sanctuary.RADIUS, i * step) for i in range(32)]}
    # Collision follows what the player sees: the whole inner island and the
    # outer bank land are open; the sunken river and solid props are what stop
    # movement. Bridge decks are the only narrow corridors.
    areas = [{"id": "walk.island", "kind": "camp", "polygon_xz": sanctuary.island_polygon()}]
    gate_angles = sorted((degrees - 35) % 360 for _, degrees, _ in sanctuary.GATES)
    for index, start in enumerate(gate_angles):
        finish = gate_angles[(index + 1) % len(gate_angles)]
        if finish <= start:
            finish += 360
        areas.append({"id": f"walk.outer_{index}", "kind": "clearing",
                      "polygon_xz": sanctuary.outer_sector_polygon(start, finish)})
    blockers = [circle_blocker("altar", (0, 0), 2.3, 6, "structure")]
    for name in sanctuary.STATIONS:
        for part, entry in enumerate(sanctuary.stall_blockers(name)):
            blockers.append(circle_blocker(f"stall_{name}_{part}", entry["center_xz"], entry["radius_m"], 3, "low_cover"))
    for index, entry in enumerate(sanctuary.house_blockers()):
        blockers.append(circle_blocker(f"hall_{index:02d}", entry["center_xz"], entry["radius_m"], 9, "structure"))
    for index, entry in enumerate(sanctuary.landscape_blockers()):
        blockers.append(circle_blocker(f"land_{index:04d}", entry["center_xz"], entry["radius_m"], entry["height_m"]))
    fork = (-8, 6)
    roads = []
    for name, degrees, _ in sanctuary.GATES:
        points = sanctuary.path(degrees)
        roads.append(road(name, "main", 6.6, points))
        areas.append({"id": "walk." + name, "kind": "corridor", "points_xz": points, "width_m": 6.2})
    west = roads[0]["points_xz"]
    roads.extend([road("camp", "camp", 4, [sanctuary.SPAWN, fork]),
                  road("west", "main", 5, [fork, west[0]]),
                  road("south", "side", 5, [fork, roads[1]["points_xz"][0]])])
    layout.update(walkable_areas=areas, blockers=blockers, roads=roads, slots=[])
    layout["anchors"] = [
        anchor("spawn", "spawn", sanctuary.SPAWN, (-.574, -.819)),
        anchor("return", "return", sanctuary.RETURN, (0, -1)),
        anchor("junction", "junction", fork),
    ] + [anchor(name, "gate", sanctuary.path(deg)[-1]) for name, deg, _ in sanctuary.GATES]
    layout["landmarks"] = [
        landmark("west_gate", "蚀骸之门", "gate", west[-1], west[-3], 2.2, 6, ["gate_frame"], "gate"),
        landmark("altar", "永夜圣坛", "fountain", (0, 0), (0, 4), 2.3, 6, ["structure"], "circle"),
    ]
    layout["occluders"] = [
        occluder("gate", "gate", west[-1], 2.4, 6, ["gate_frame"], "fade_candidate"),
        occluder("altar", "altar", (0, 0), 2.3, 6, ["structure"]),
        occluder("market", "stall_cluster", sanctuary.station("merchant_ilya")["position_xz"], 3, 3, ["low_cover"], count=1),
    ]
    layout["routes"] = [
        route("city_exit", "exit", [sanctuary.SPAWN, fork, *west]),
        route("city_return", "return", [*reversed(west), fork, sanctuary.RETURN]),
        route("city_main", "loop_main", [fork, (8, 6), (8, -6), (-8, -6), fork]),
        route("city_side", "loop_side", [fork, (-15, 6), (-15, 14), (-8, 14), fork]),
    ]
    return layout


# ---------------------------------------------------------------------------
# Dungeon floor layouts (80 x 64 m); shared west landing and themed chambers
# ---------------------------------------------------------------------------

THEMES = {
    "crypt": {
        "normals": ("bone_guard", "crypt_spider"), "elite": "bone_captain",
        "boss": "bishop_morgen", "field_boss": "ash_hound_alpha",
        "landmark1": ("crypt", "蚀骨壁龛", 1.8, 3.0),
        "landmark2": ("bone_pile", "殉葬骨堆", 1.8, 2.2, ["low_cover"], "skull"),
        "biome_prop": "bone_cluster", "biome_tree": "tree_cluster",
    },
    "mire": {
        "normals": ("mire_toad", "mire_vine"), "elite": "mire_priest",
        "boss": "mire_matriarch", "field_boss": "bog_colossus",
        "landmark1": ("mausoleum", "沉没水陵", 2.0, 3.4),
        "landmark2": ("shrine", "水陵祭坛", 1.7, 2.8, ["low_cover"], "diamond"),
        "biome_prop": "reed_cluster", "biome_tree": "moor_tree",
    },
    "frost": {
        "normals": ("frost_raven", "ice_guard"), "elite": "frost_centurion",
        "boss": "frost_duchess", "field_boss": "frost_roc",
        "landmark1": ("mausoleum", "霜鸦墓窖", 2.0, 3.2),
        "landmark2": ("ice_spire", "冰封尖碑", 1.8, 5.5, ["tall_cover"], "spire"),
        "biome_prop": "ice_cluster", "biome_tree": "tree_cluster",
    },
    "abyss": {
        "normals": ("star_acolyte", "void_crawler"), "elite": "moon_priest",
        "boss": "abyss_moonlord", "field_boss": "eclipse_walker",
        "landmark1": ("obelisk", "星蚀方尖碑", 1.7, 4.4),
        "landmark2": ("crystal", "月蚀晶簇", 2.0, 4.0, ["tall_cover"], "crystal"),
        "biome_prop": "crystal_cluster", "biome_tree": "tree_cluster",
    },
}


def room_shape(theme, cx, cz, hx, hz):
    chamfer = {"crypt": 1.5, "mire": 2.5, "frost": 3.0, "abyss": 3.5}[theme]
    return rect_poly(cx, cz, hx, hz, min(chamfer, hx - 1.0, hz - 1.0))


def dungeon_landing(layout):
    layout["safe_zone"] = {"id": "safe.entry_landing", "polygon_xz": rect_poly(-33, 0, 5, 6)}
    layout["anchors"] = [
        anchor("spawn", "spawn", (-34, 0), (1, 0)),
        anchor("return", "return", (-36, 2), (1, 0)),
        anchor("gate_west", "gate", (-29, 0), (1, 0)),
        anchor("gate_east", "gate", (-24, 0), (1, 0)),
    ]
    layout["roads"] = [road("camp", "camp", 3.8, [(-34, 0), (-29, 0), (-27, 0)])]


def dungeon_landmarks(theme, layout, variant, side=1):
    info = THEMES[theme]
    kind1, name1, r1, h1 = info["landmark1"]
    kind2, name2, r2, h2, tags2, symbol2 = info["landmark2"]
    if variant in ("A", "B"):
        pos1, ap1 = (-22, 4 * side), (-18, 2 * side)
        pos2, ap2 = (28, 29 * side), (28, 21 * side)
    elif variant == "C":
        pos1, ap1, pos2, ap2 = (-25, 5), (-18, 2), (27, 27), (27, 19)
    else:  # final floor
        pos1, ap1 = (-25, 8 * side), (-19, 2 * side)
        if theme == "crypt":
            kind2, name2, r2, h2, tags2, symbol2 = ("crypt", "主教寝陵", 2.4, 4.2, ["structure", "tall_cover"], "altar")
        elif theme == "mire":
            kind2, name2, r2, h2, tags2, symbol2 = ("shrine", "水陵主祭坛", 2.2, 4.4, ["structure", "tall_cover"], "altar")
        elif theme == "frost":
            kind2, name2, r2, h2, tags2, symbol2 = ("ice_spire", "冰封王座", 2.2, 6.2, ["tall_cover"], "altar")
        else:
            kind2, name2, r2, h2, tags2, symbol2 = ("moongate", "深渊月门", 2.6, 5.2, ["structure", "tall_cover"], "altar")
        pos2, ap2 = (24, -16 * side), (24, -8 * side)
    layout["landmarks"] = [
        landmark("gate", "入口月门", "gate", (-27, 0), (-24, 0), 2.0, 3.4,
                 ["gate_frame"], "gate", "asset.waygate_arch"),
        landmark("theme_ornament", name1, kind1, pos1, ap1, r1, h1,
                 ["structure", "tall_cover"], "altar"),
        landmark("theme_focus", name2, kind2, pos2, ap2, r2, h2, tags2, symbol2),
    ]
    gate_pos = (-27, 0)
    occ = [
        occluder("gate_arch", "gate", gate_pos, 2.2, 3.5, ["gate_frame"], "fade_candidate"),
        occluder("theme_ornament", "wall", pos1, r1 + 0.4, h1, ["structure", "tall_cover"]),
        occluder("theme_focus", "wall", pos2, max(r2, 2.0), max(h2, 2.4), tags2 or ["low_cover", "tall_cover"]),
        occluder("cluster_ne", info["biome_prop"], (-35, -26), 3.5, 2.8, ["low_cover"], count=4),
        occluder("cluster_se", "ruin_cluster", (35, -26), 3.5, 2.7, ["tall_cover", "structure"], count=4),
        occluder("cluster_nw", info["biome_tree"], (-35, 26), 3.5, 3.6, ["canopy", "low_cover"], count=4),
        occluder("cluster_sw", "ruin_cluster", (35, 26), 3.5, 2.7, ["structure"], count=4),
    ]
    if "low_cover" not in tags2:
        occ[2]["tags"] = list(tags2) + ["low_cover"]
    layout["occluders"] = occ


def dungeon_slots(theme, variant, boss_slug=None):
    info = THEMES[theme]
    a, b = info["normals"]
    elite = info["elite"]
    if variant in ("A", "B"):
        side = -1 if variant == "A" else 1
        return [
            slot("chamber_1", "encounter", (-14, 0), 2.0, [(a, 2), (b, 2)], first=True),
            slot("chamber_2a", "encounter", (4, -3 * side), 2.0, [(a, 1), (b, 3)]),
            slot("chamber_2b", "encounter", (12, 3 * side), 2.0, [(a, 2), (b, 2)]),
            slot("chamber_3", "encounter", (28, 18 * side), 2.0,
                 [(a, 1), (b, 2), (elite, 1)]),
        ]
    if variant == "C":
        return [
            slot("chamber_1", "encounter", (-15, 0), 2.0, [(a, 2), (b, 2)], first=True),
            slot("chamber_2", "encounter", (2, 0), 2.0, [(a, 2), (b, 2)]),
            slot("chamber_3", "encounter", (27, 16), 2.0, [(a, 1), (b, 2), (elite, 1)]),
        ]
    return [
        slot("chamber_1", "encounter", (-18, 2), 2.0, [(a, 2), (b, 2)], first=True),
        slot("chamber_2", "encounter", (-2, 4), 2.0, [(a, 1), (b, 1), (elite, 1)]),
        slot("boss", "boss", (24, 0), 4.0, [(boss_slug, 1)]),
    ]


def dungeon_variant_ab(theme, variant):
    layout = layout_shell(80, 64, "dungeon")
    side = -1 if variant == "A" else 1
    landing_poly = rect_poly(-33, 0, 6, 7)
    r1 = room_shape(theme, -12, 0, 8, 8)
    r2 = room_shape(theme, 8, 0, 9, 9)
    r3 = room_shape(theme, 28, 18 * side, 9, 7)
    layout["walkable_areas"] = [
        {"id": "walk.entry_landing", "kind": "camp", "polygon_xz": landing_poly},
        {"id": "walk.chamber_1", "kind": "clearing", "polygon_xz": r1},
        {"id": "walk.chamber_2", "kind": "clearing", "polygon_xz": r2},
        {"id": "walk.chamber_3", "kind": "clearing", "polygon_xz": r3},
        {"id": "walk.link_landing", "kind": "corridor", "points_xz": [(-27, 0), (-18, 0)], "width_m": 4.4},
        {"id": "walk.link_12", "kind": "corridor", "points_xz": [(-6, 0), (1, 0)], "width_m": 4.4},
        {"id": "walk.link_23_main", "kind": "corridor",
         "points_xz": [(8, 7 * side), (8, 18 * side), (21, 18 * side)], "width_m": 4.2},
        {"id": "walk.link_13_side", "kind": "corridor",
         "points_xz": [(-12, 6 * side), (-12, 22 * side), (4, 28 * side), (20, 24 * side),
                       (27, 22 * side), (28, 18 * side)], "width_m": 4.0},
    ]
    dungeon_landing(layout)
    layout["anchors"].append(anchor("junction", "junction", (-12, 0)))
    layout["blockers"] = [
        circle_blocker("chamber_pillar_a", (14, -6 * side), 0.9, 2.4, "low_cover"),
        circle_blocker("chamber_pillar_b", (23, 13 * side), 0.8, 2.2, "low_cover"),
    ]
    layout["roads"] += [
        road("main", "main", 4.0, [(-27, 0), (-24, 0), (-18, 0), (-12, 0), (-5, 0),
                                   (1, 0), (6, 0), (8, 7 * side), (8, 18 * side),
                                   (21, 18 * side), (28, 18 * side)]),
        road("side", "side", 3.8, [(-12, 0), (-12, 6 * side), (-12, 22 * side),
                                   (4, 28 * side), (20, 24 * side), (27, 22 * side),
                                   (28, 18 * side)]),
    ]
    layout["slots"] = dungeon_slots(theme, variant)
    dungeon_landmarks(theme, layout, variant, side)
    layout["routes"] = [
        route("exit", "exit", [(-34, 0), (-29, 0), (-27, 0), (-24, 0), (-18, 0), (-14, 0)]),
        route("return", "return", [(-14, 0), (-18, 0), (-24, 0), (-27, 0), (-29, 0), (-36, 2)]),
        route("loop_main", "loop_main", [(-12, 0), (-5, 0), (1, 0), (6, 0), (8, 7 * side),
                                         (8, 18 * side), (21, 18 * side), (28, 18 * side)]),
        route("loop_side", "loop_side", [(-12, 0), (-12, 6 * side), (-12, 22 * side),
                                         (4, 28 * side), (20, 24 * side), (27, 22 * side),
                                         (28, 18 * side)]),
    ]
    return layout


def dungeon_variant_c(theme):
    layout = layout_shell(80, 64, "dungeon")
    layout["walkable_areas"] = [
        {"id": "walk.entry_landing", "kind": "camp", "polygon_xz": rect_poly(-33, 0, 6, 7)},
        {"id": "walk.chamber_1", "kind": "clearing", "polygon_xz": room_shape(theme, -13, 0, 7, 7)},
        {"id": "walk.chamber_2", "kind": "clearing", "polygon_xz": room_shape(theme, 2, 0, 10, 6)},
        {"id": "walk.chamber_3", "kind": "clearing", "polygon_xz": room_shape(theme, 27, 16, 8, 7)},
        {"id": "walk.link_landing", "kind": "corridor", "points_xz": [(-27, 0), (-17, 0)], "width_m": 4.4},
        {"id": "walk.link_23_main", "kind": "corridor",
         "points_xz": [(8, 3), (12, 8), (20, 12), (27, 16)], "width_m": 4.2},
        {"id": "walk.link_13_side", "kind": "corridor",
         "points_xz": [(-13, 5), (-13, 14), (0, 22), (10, 24), (19, 18),
                       (23, 17), (27, 16)], "width_m": 4.0},
    ]
    dungeon_landing(layout)
    layout["anchors"].append(anchor("junction", "junction", (-13, 0)))
    layout["blockers"] = [
        circle_blocker("chamber_pillar_a", (8, -4), 0.9, 2.4, "low_cover"),
        circle_blocker("chamber_pillar_b", (30, 12), 0.8, 2.2, "low_cover"),
    ]
    layout["roads"] += [
        road("main", "main", 4.0, [(-27, 0), (-24, 0), (-18, 0), (-13, 0), (-6, 0),
                                   (2, 0), (8, 3), (12, 8), (20, 12), (27, 16)]),
        road("side", "side", 3.8, [(-13, 0), (-13, 5), (-13, 14), (0, 22), (10, 24),
                                   (19, 18), (23, 17), (27, 16)]),
    ]
    layout["slots"] = dungeon_slots(theme, "C")
    dungeon_landmarks(theme, layout, "C")
    layout["routes"] = [
        route("exit", "exit", [(-34, 0), (-29, 0), (-27, 0), (-24, 0), (-18, 0), (-15, 0)]),
        route("return", "return", [(-15, 0), (-18, 0), (-24, 0), (-27, 0), (-29, 0), (-36, 2)]),
        route("loop_main", "loop_main", [(-13, 0), (-6, 0), (2, 0), (8, 3), (12, 8),
                                         (20, 12), (27, 16)]),
        route("loop_side", "loop_side", [(-13, 0), (-13, 5), (-13, 14), (0, 22), (10, 24),
                                         (19, 18), (23, 17), (27, 16)]),
    ]
    return layout


def dungeon_variant_f(theme, side=1, boss_slug=None):
    layout = layout_shell(80, 64, "dungeon")
    info = THEMES[theme]
    a, b = info["normals"]
    elite = info["elite"]
    layout["walkable_areas"] = [
        {"id": "walk.entry_landing", "kind": "camp", "polygon_xz": rect_poly(-33, 0, 6, 7)},
        {"id": "walk.chamber_1", "kind": "clearing", "polygon_xz": room_shape(theme, -14, 0, 8, 7)},
        {"id": "walk.chamber_2", "kind": "clearing", "polygon_xz": room_shape(theme, 0, 0, 8, 7)},
        {"id": "walk.boss_arena", "kind": "arena", "polygon_xz": rect_poly(24, 0, 13, 13, 2.5)},
        {"id": "walk.link_landing", "kind": "corridor", "points_xz": [(-27, 0), (-20, 0)], "width_m": 4.4},
        {"id": "walk.link_12", "kind": "corridor", "points_xz": [(-8, 0), (-6, 0)], "width_m": 4.2},
        {"id": "walk.link_arena_main", "kind": "corridor",
         "points_xz": [(6, 2 * side), (12, 4 * side)], "width_m": 4.4},
        {"id": "walk.link_arena_side", "kind": "corridor",
         "points_xz": [(-14, -5 * side), (-14, -20 * side), (-2, -24 * side),
                       (10, -24 * side), (12, -12 * side), (12, -4 * side)], "width_m": 4.0},
    ]
    dungeon_landing(layout)
    layout["anchors"] += [
        anchor("junction", "junction", (-14, 0)),
        anchor("arena_entry_main", "arena_entry", (12, 4 * side)),
        anchor("arena_entry_side", "arena_entry", (12, -4 * side)),
    ]
    layout["blockers"] = [
        circle_blocker("chamber_pillar_a", (-10, 4 * side), 0.8, 2.2, "low_cover"),
        circle_blocker("chamber_pillar_b", (4, -4 * side), 0.8, 2.2, "low_cover"),
    ]
    layout["roads"] += [
        road("main", "main", 4.0, [(-27, 0), (-24, 0), (-18, 0), (-14, 0), (-6, 0),
                                   (-1, 0), (4, 2 * side), (9, 3 * side), (12, 4 * side)]),
        road("side", "side", 3.8, [(-14, 0), (-14, -5 * side), (-14, -20 * side),
                                   (-2, -24 * side), (10, -24 * side), (12, -12 * side),
                                   (12, -4 * side)]),
    ]
    layout["slots"] = [
        slot("chamber_1", "encounter", (-18, 2 * side), 2.0, [(a, 2), (b, 2)], first=True),
        slot("chamber_2", "encounter", (-2, 4 * side), 2.0, [(a, 1), (b, 1), (elite, 1)]),
        slot("boss", "boss", (24, 0), 4.0, [(boss_slug, 1)]),
    ]
    layout["boss_arena"] = {
        "id": "arena.boss_sanctum", "center_xz": [24, 0], "size_m": [24, 24],
        "entry_anchor_ids": ["anchor.arena_entry_main", "anchor.arena_entry_side"],
    }
    dungeon_landmarks(theme, layout, "F", side)
    layout["routes"] = [
        route("exit", "exit", [(-34, 0), (-29, 0), (-27, 0), (-24, 0), (-18, 0), (-18, 2 * side)]),
        route("return", "return", [(-18, 2 * side), (-18, 0), (-24, 0), (-27, 0), (-29, 0), (-36, 2)]),
        route("loop_main", "loop_main", [(-14, 0), (-6, 0), (-1, 0), (4, 2 * side),
                                         (9, 3 * side), (12, 4 * side)]),
        route("loop_side", "loop_side", [(-14, 0), (-14, -5 * side), (-14, -20 * side),
                                         (-2, -24 * side), (10, -24 * side),
                                         (12, -12 * side), (12, -4 * side)]),
    ]
    return layout


ECLIPSE_CIRCLE_SIDES = 36


def eclipse_circle(rid, cx, cz, radius, kind="clearing"):
    """Circular platform rasterised as a convex polygon shared by navigation and rendering."""
    polygon = [[round(cx + radius * math.cos(math.tau * i / ECLIPSE_CIRCLE_SIDES), 3),
                round(cz + radius * math.sin(math.tau * i / ECLIPSE_CIRCLE_SIDES), 3)]
               for i in range(ECLIPSE_CIRCLE_SIDES)]
    return {"id": "walk." + rid, "kind": kind, "polygon_xz": polygon}


def eclipse_walk(rid, points, width):
    return {"id": "walk." + rid, "kind": "corridor",
            "points_xz": [list(point) for point in points], "width_m": width}


def eclipse_layout(floor, bounds):
    """Eclipse Mausoleum floors: lunar platforms linked by arcaded pavilions and star bridges.

    Circular platforms and bridge strips are the only walkable primitives. The
    floor renderer draws exactly these polygons and capsules, while every other
    cell is open void; monsters therefore only ever spawn on reachable paving.
    """
    layout = layout_shell(*bounds, "dungeon")
    dungeon_landing(layout)
    layout["walkable_areas"] = []
    layout["blockers"] = []
    layout["occluders"] = [occluder("gate_arch", "gate", (-27, 0), 2.2, 3.5, ["gate_frame"], "fade_candidate")]
    layout["landmarks"] = [landmark("gate", "月蚀圣门", "gate", (-27, 0), (-24, 0), 2.0, 3.4,
                                    ["gate_frame"], "gate", "asset.waygate_arch")]

    def walk(rid, points, width):
        layout["walkable_areas"].append(eclipse_walk(rid, points, width))

    def circle(rid, cx, cz, radius, kind="clearing"):
        layout["walkable_areas"].append(eclipse_circle(rid, cx, cz, radius, kind))

    def keep(key, cx, cz, radius, height, kind="wall"):
        layout["blockers"].append(circle_blocker(key, (cx, cz), radius, height, "structure"))
        layout["occluders"].append(occluder(key, kind, (cx, cz), radius + 0.35, height,
                                            ["structure", "tall_cover"]))

    def sight(key, name, kind, pos, approach, radius, height, symbol="altar"):
        layout["landmarks"].append(landmark(key, name, kind, pos, approach, radius, height,
                                            ["structure", "tall_cover"], symbol))

    circle("entry_landing", -34, 0, 9.5, "camp")
    exit_route = return_route = None

    if floor == 1:
        # Star-dial forecourt: landing -> processional avenue -> grand star dial,
        # then a bridge to the northern moon altar flanked by two crescent chapels.
        walk("avenue", [(-25, 0), (-12, 4)], 8.5)
        circle("grand_court", 12, 6, 25.5)
        walk("terrace_bridge", [(12, -16), (12, -25)], 9.0)
        circle("moon_terrace", 12, -32, 11.5)
        walk("chapel_w_bridge", [(3, -29), (-6, -28)], 5.0)
        circle("west_chapel", -9, -28, 7.0)
        walk("chapel_e_bridge", [(21, -29), (30, -28)], 5.0)
        circle("east_chapel", 33, -28, 7.0)
        walk("exit_bridge", [(33, 4), (61, 0)], 7.0)
        circle("exit_pad", 63, 0, 7.5)
        for index, (px, pz) in enumerate([(19.778, 17.778), (4.222, 17.778),
                                          (4.222, 2.222), (19.778, 2.222)]):
            keep(f"dial_column_{index}", px, pz, 0.95, 4.2)
        keep("moon_altar", 12, -32, 6.2, 6.4)
        keep("west_shrine", -9, -28, 2.2, 4.2)
        keep("east_shrine", 33, -28, 2.2, 4.2)
        sight("star_dial", "蚀月星盘", "moon_dial", (12, 10), (12, 20), 9.4, 0.4, "altar")
        sight("moon_altar", "辉月祭台", "moon_altar", (12, -32), (12, -24), 6.2, 6.4)
        sight("west_shrine", "朔月圣龛", "star_chapel", (-9, -28), (-9, -23), 2.2, 4.2, "crystal")
        sight("east_shrine", "望月圣龛", "star_chapel", (33, -28), (33, -23), 2.2, 4.2, "crystal")
        layout["slots"] = [
            slot("chamber_1", "encounter", (12, 21), 2.0, [("star_acolyte", 2), ("void_crawler", 2)], first=True),
            slot("chamber_2", "encounter", (27, 12), 2.0, [("star_acolyte", 1), ("void_crawler", 3)]),
            slot("chamber_3", "encounter", (-5, -27), 2.0, [("star_acolyte", 2), ("void_crawler", 1), ("moon_priest", 1)]),
            slot("chamber_4", "encounter", (35, -25), 2.0, [("star_acolyte", 1), ("void_crawler", 2), ("moon_priest", 1)]),
        ]
        junction = (12, 6)
        main = [(-27, 0), (-24, 0), (-12, 4), junction, (12, -20), (12, -25)]
        side = [junction, (28, 16), (32, 4), (46, 2), (61, 0)]
    elif floor == 2:
        # Twin ring cloisters joined like a figure eight, a lower-left arm to a
        # star chapel, and an eastern arcade leading to the next floor.
        walk("entry_arcade", [(-25, 0), (-14, 0), (-8, -12)], 8.0)
        circle("ring_a", 2, -20, 19.0)
        walk("link_ab", [(12, -7), (23, 2)], 7.5)
        circle("ring_b", 32, 14, 17.5)
        walk("terrace_arm", [(-22, 0), (-22, 10), (-24, 20)], 5.5)
        circle("terrace", -24, 26, 7.5)
        walk("exit_arcade", [(44, 8), (52, 4), (60, 0)], 7.0)
        circle("exit_pad", 63, 0, 7.5)
        keep("ring_a_altar", 2, -20, 5.0, 5.6)
        keep("ring_b_dial", 32, 14, 5.6, 4.4)
        keep("terrace_shrine", -24, 26, 2.0, 3.8)
        for index, angle in enumerate((15, 200, 250, 300)):
            rad = math.radians(angle)
            keep(f"ring_a_column_{index}", round(2 + 12.5 * math.cos(rad), 3),
                 round(-20 + 12.5 * math.sin(rad), 3), 0.95, 4.2)
        for index, angle in enumerate((10, 90, 150, 280)):
            rad = math.radians(angle)
            keep(f"ring_b_column_{index}", round(32 + 12.5 * math.cos(rad), 3),
                 round(14 + 12.5 * math.sin(rad), 3), 0.95, 4.2)
        sight("ring_a_altar", "双环新月祭台", "moon_altar", (2, -20), (2, -11.4), 5.0, 5.6)
        sight("ring_b_dial", "双环月晷", "moon_altar", (32, 14), (32, 23.8), 5.6, 4.4)
        sight("terrace_shrine", "返照祭龛", "star_chapel", (-24, 26), (-24, 21.2), 2.0, 3.8, "crystal")
        layout["slots"] = [
            slot("chamber_1", "encounter", (-8, -14), 2.0, [("star_acolyte", 2), ("void_crawler", 2)], first=True),
            slot("chamber_2", "encounter", (21, 5), 2.0, [("star_acolyte", 1), ("void_crawler", 3)]),
            slot("chamber_3", "encounter", (40, 24), 2.0, [("star_acolyte", 2), ("void_crawler", 1), ("moon_priest", 1)]),
            slot("chamber_4", "encounter", (-24, 31), 2.0, [("star_acolyte", 1), ("void_crawler", 2), ("moon_priest", 1)]),
        ]
        junction = (2, -11)
        main = [(-27, 0), (-24, 0), (-14, 0), (-8, -12), junction, (12, -7), (23, 2), (32, 5)]
        side = [junction, (12, -7), (23, 2), (22, 10), (26, 23), (40, 22), (44, 8),
                (52, 4), (60, 0), (63, 0)]
        exit_route = [(-34, 0), (-27, 0), (-24, 0), (-14, 0), (-8, -12), junction]
        return_route = [junction, (-8, -12), (-14, 0), (-24, 0), (-27, 0), (-36, 2)]
        layout["roads"].append(road("arm", "side", 4.0, [(-8, -12), (-14, 0), (-22, 0),
                                                         (-22, 10), (-24, 20)]))
    elif floor == 3:
        # Five-luminary star web: a central ring joined by straight spokes and
        # sweeping outer arcs to four satellite chapels around dark voids.
        walk("entry_arm", [(-25, 0), (4, 0)], 7.5)
        circle("hub", 16, 0, 13.0)
        walk("spoke_nw", [(8, -8), (-3, -28)], 5.8)
        circle("nw_chapel", -9, -33, 9.0)
        walk("spoke_ne", [(23, -7), (38, -23)], 5.8)
        circle("ne_chapel", 44, -30, 9.5)
        walk("spoke_se", [(25, 7), (42, 20)], 5.8)
        circle("se_chapel", 48, 26, 9.5)
        walk("spoke_sw", [(10, 9), (-3, 25)], 5.8)
        circle("sw_chapel", -9, 31, 9.0)
        walk("arc_north", [(-4, -40), (8, -40), (20, -41), (32, -39), (40, -36)], 5.2)
        walk("arc_east", [(52, -28), (58, -20), (60, -8), (58, 6), (54, 16), (52, 19)], 5.2)
        walk("arc_south", [(47, 35), (34, 38), (20, 39), (7, 39), (-3, 37)], 5.2)
        walk("arc_west", [(-17, 28), (-19, 18), (-19, 4), (-19, -8), (-16, -20), (-13, -29)], 5.2)
        circle("exit_pad", 63, 0, 7.5)
        keep("hub_altar", 16, 0, 4.6, 6.0)
        keep("nw_dais", -9, -33, 3.0, 4.4)
        keep("ne_dais", 44, -30, 3.4, 5.8)
        keep("se_dais", 48, 26, 3.2, 4.8)
        keep("sw_dais", -9, 31, 3.0, 4.8)
        for index, (px, pz) in enumerate([(25.1, 0.0), (16.0, 9.1), (16.0, -9.1)]):
            keep(f"hub_column_{index}", px, pz, 0.9, 4.2)
        sight("hub_altar", "五曜中枢", "moon_altar", (16, 0), (16, 11.5), 4.6, 6.0)
        sight("nw_dais", "星轨台", "star_dial", (-9, -33), (-9, -25.5), 3.0, 4.4, "crystal")
        sight("ne_dais", "天球仪", "armillary", (44, -30), (44, -21.5), 3.4, 5.8)
        sight("se_dais", "望月台", "moon_altar", (48, 26), (48, 33), 3.2, 4.8)
        sight("sw_dais", "新月台", "moon_altar", (-9, 31), (-9, 24), 3.0, 4.8)
        layout["slots"] = [
            slot("chamber_1", "encounter", (8, 5), 2.0, [("star_acolyte", 2), ("void_crawler", 2)], first=True),
            slot("chamber_2", "encounter", (-1, -34), 2.0, [("star_acolyte", 1), ("void_crawler", 3)]),
            slot("chamber_3", "encounter", (50, -31), 2.0, [("star_acolyte", 2), ("void_crawler", 1), ("moon_priest", 1)]),
            slot("chamber_4", "encounter", (52, 29), 2.0, [("star_acolyte", 1), ("void_crawler", 2), ("moon_priest", 1)]),
            slot("chamber_5", "encounter", (-13, 34), 2.0, [("star_acolyte", 1), ("void_crawler", 2), ("moon_priest", 1)]),
        ]
        junction = (-12, 0)
        main = [(-27, 0), (-24, 0), (-14, 0), junction, (-4, 0), (4, 0), (7, 0)]
        side = [junction, (-19, 0), (-19, -8), (-16, -20), (-13, -29), (-14.5, -33.5),
                (-11, -39), (-4, -40), (8, -40), (20, -41), (32, -39), (40, -36),
                (46, -37), (52, -33), (54, -29), (55, -26), (58, -20),
                (60, -8), (59, 0), (63, 0), (66, 0)]
    else:
        # Eclipse basilica: a circular nave with a moon-phase arena at its heart,
        # four cardinal arms, a northern eclipse throne, and two satellite shrines.
        walk("entry_arm", [(-25, 0), (-16, 0)], 8.5)
        circle("nave", 14, 2, 32.0)
        walk("throne_arm", [(14, -24), (14, -38)], 8.0)
        circle("throne_apse", 14, -43, 10.5)
        walk("south_arm", [(14, 26), (14, 40)], 8.0)
        circle("south_chapel", 14, 45, 8.5)
        walk("east_arm", [(40, 2), (56, 2)], 8.0)
        circle("east_chapel", 63, 2, 7.5)
        keep("throne_dais", 14, -43, 4.6, 8.6)
        keep("south_shrine", 14, 45, 2.6, 4.6)
        keep("east_shrine", 63, 2, 2.6, 4.6)
        for index, angle in enumerate((22.5, 67.5, 112.5, 157.5, 202.5, 247.5, 292.5, 337.5)):
            rad = math.radians(angle)
            keep(f"nave_column_{index}", round(14 + 27.5 * math.cos(rad), 3),
                 round(2 + 27.5 * math.sin(rad), 3), 0.9, 4.4)
        sight("moon_phases", "月相轮盘", "moon_phases", (14, 2), (14, 15.5), 12.0, 0.3, "altar")
        sight("eclipse_throne", "日蚀王座", "eclipse_throne", (14, -43), (14, -36), 4.6, 8.6)
        sight("south_shrine", "望月圣龛", "star_chapel", (14, 45), (14, 39.5), 2.6, 4.6, "crystal")
        sight("east_shrine", "启明星龛", "star_chapel", (63, 2), (57.5, 2), 2.6, 4.6, "crystal")
        layout["anchors"].extend([
            anchor("junction", "junction", (-8, 0)),
            anchor("arena_entry_west", "arena_entry", (2, 2)),
            anchor("arena_entry_south", "arena_entry", (14, 14)),
        ])
        layout["boss_arena"] = {"id": "arena.eclipse_sanctum", "center_xz": [14, 2], "size_m": [24, 24],
                                "entry_anchor_ids": ["anchor.arena_entry_west", "anchor.arena_entry_south"]}
        layout["slots"] = [
            slot("chamber_1", "encounter", (22, 26), 2.0, [("star_acolyte", 2), ("void_crawler", 2)], first=True),
            slot("chamber_2", "encounter", (66, 5.5), 2.0, [("star_acolyte", 1), ("void_crawler", 2), ("moon_priest", 1)]),
            slot("chamber_3", "encounter", (33, -16), 2.0, [("star_acolyte", 2), ("void_crawler", 1), ("moon_priest", 1)]),
            slot("boss", "boss", (14, 2), 4.0, [("abyss_moonlord", 1)]),
        ]
        junction = (-8, 0)
        main = [(-27, 0), (-24, 0), (-16, 0), junction, (2, 2)]
        side = [junction, (-8, 12), (-6, 20), (0, 24), (8, 24), (14, 20), (14, 14)]

    if floor != 4:
        layout["anchors"].append(anchor("junction", "junction", junction))
    layout["roads"].extend([road("main", "main", 6.0, main), road("side", "side", 5.0, side)])
    layout["routes"] = [
        route("exit", "exit", exit_route or [(-34, 0), (-27, 0), junction]),
        route("return", "return", return_route or [junction, (-27, 0), (-36, 2)]),
        route("loop_main", "loop_main", main),
        route("loop_side", "loop_side", side),
    ]
    return layout


FORGE_CIRCLE_SIDES = 36


def forge_circle(rid, cx, cz, radius, kind="clearing"):
    """Circular platform rasterised as a convex polygon shared by navigation and rendering."""
    polygon = [[round(cx + radius * math.cos(math.tau * i / FORGE_CIRCLE_SIDES), 3),
                round(cz + radius * math.sin(math.tau * i / FORGE_CIRCLE_SIDES), 3)]
               for i in range(FORGE_CIRCLE_SIDES)]
    return {"id": "walk." + rid, "kind": kind, "polygon_xz": polygon}


def forge_walk(rid, points, width):
    return {"id": "walk." + rid, "kind": "corridor",
            "points_xz": [list(point) for point in points], "width_m": width}


def forge_platform(rid, cx, cz, hx, hz, chamfer=1.1, angle_deg=0.0, kind="clearing"):
    """Chamfered rectangle, optionally rotated about its centre, as a convex polygon."""
    polygon = rect_poly(0.0, 0.0, hx, hz, chamfer)
    if angle_deg:
        rad = math.radians(angle_deg)
        c, s = math.cos(rad), math.sin(rad)
        polygon = [[lx * c - lz * s, lx * s + lz * c] for lx, lz in polygon]
    return {"id": "walk." + rid, "kind": kind,
            "polygon_xz": [[round(cx + lx, 3), round(cz + lz, 3)] for lx, lz in polygon]}


def forge_layout(floor, bounds):
    """Cinder Forge floors: rail-ring pit, lava-channel foundry, six-forge wheel, tyrant's hall.

    Platforms (convex polygons) and capsule bridges are the only walkable
    primitives. The floor renderer draws exactly these polygons and corridors,
    while every other cell is glowing lava or open drop; monsters therefore
    only spawn on reachable paving.
    """
    layout = layout_shell(*bounds, "dungeon")
    dungeon_landing(layout)
    layout["walkable_areas"] = []
    layout["blockers"] = []
    layout["occluders"] = [occluder("gate_arch", "gate", (-27, 0), 2.2, 3.5, ["gate_frame"], "fade_candidate")]
    layout["landmarks"] = [landmark("gate", "熔脊深门", "gate", (-27, 0), (-24, 0), 2.0, 3.4,
                                    ["gate_frame"], "gate", "asset.waygate_arch")]

    def walk(rid, points, width):
        layout["walkable_areas"].append(forge_walk(rid, points, width))

    def circle(rid, cx, cz, radius, kind="clearing"):
        layout["walkable_areas"].append(forge_circle(rid, cx, cz, radius, kind))

    def platform(rid, cx, cz, hx, hz, chamfer=1.1, angle_deg=0.0):
        layout["walkable_areas"].append(forge_platform(rid, cx, cz, hx, hz, chamfer, angle_deg))

    def keep(key, cx, cz, radius, height, tags=("structure", "tall_cover")):
        layout["blockers"].append(circle_blocker(
            key, (cx, cz), radius, height, "structure" if "structure" in tags else None))
        layout["occluders"].append(occluder(key, "wall", (cx, cz), radius + 0.35, height, list(tags)))

    def sight(key, name, kind, pos, approach, radius, height, symbol="altar",
              tags=("structure", "tall_cover")):
        layout["landmarks"].append(landmark(key, name, kind, pos, approach, radius, height,
                                            list(tags), symbol))

    circle("entry_landing", -34, 0, 9.5, "camp")
    exit_route = return_route = None

    if floor == 1:
        # Mining rail pit: a rail ring loops around the central winding island,
        # four spoke yards (two headframes, a furnace tower and a slag pit) sit
        # outside the ring, and the exit rail leaves the eastern side.
        walk("entry_causeway", [(-25, 0), (-6, 0)], 8.0)
        walk("ring_north", [(-6, -26), (42, -26)], 7.0)
        walk("ring_east", [(42, -26), (42, 26)], 7.0)
        walk("ring_south", [(42, 26), (-6, 26)], 7.0)
        walk("ring_west", [(-6, 26), (-6, -26)], 7.0)
        circle("hub", 18, 0, 10.6)
        walk("hub_west", [(-6, 0), (12, 0)], 6.0)
        walk("hub_east", [(24, 0), (42, 0)], 6.0)
        walk("hub_north", [(18, -26), (18, -7)], 6.0)
        walk("hub_south", [(18, 7), (18, 26)], 6.0)
        walk("nw_arm", [(-6, -26), (-19, -33)], 5.6)
        circle("nw_yard", -24, -37, 8.0)
        walk("se_arm", [(42, 26), (50, 31)], 5.6)
        circle("se_yard", 56, 34, 8.0)
        walk("ne_arm", [(42, -26), (50, -31)], 5.6)
        circle("ne_terrace", 56, -34, 7.5)
        walk("sw_arm", [(-6, 26), (-22, 32)], 6.4)
        circle("sw_terrace", -28, 34, 7.5)
        walk("exit_rail", [(42, 0), (58, 0)], 7.0)
        circle("exit_pad", 63, 0, 7.5)
        keep("hub_derrick", 18, 0, 3.4, 6.8)
        for index, (px, pz) in enumerate([(12.626, -5.374), (23.374, -5.374),
                                          (12.626, 5.374), (23.374, 5.374)]):
            layout["blockers"].append(circle_blocker(f"hub_pillar_{index}", (px, pz), 0.8, 4.2))
        keep("nw_derrick", -24, -37, 3.4, 6.8)
        keep("se_derrick", 56, 34, 3.2, 6.2)
        keep("ne_furnace", 56, -34, 2.7, 5.6)
        keep("sw_slag", -28, 34, 2.6, 0.9, tags=("low_cover",))
        sight("hub_derrick", "矿心绞台", "mine_derrick", (18, 0), (18, 8.0), 3.4, 6.8)
        sight("nw_derrick", "风轮井架", "mine_derrick", (-24, -37), (-24, -30), 3.4, 6.8)
        sight("se_derrick", "碎矿绞台", "mine_derrick", (56, 34), (56, 27.5), 3.2, 6.2)
        sight("ne_furnace", "熔渣炉塔", "furnace", (56, -34), (56, -27.5), 2.7, 5.6)
        sight("sw_slag", "坑底熔裂", "lava_vent", (-28, 34), (-28, 28.5), 2.6, 0.9,
              symbol="circle", tags=("low_cover",))
        layout["slots"] = [
            slot("chamber_1", "encounter", (18, 5.5), 2.0, [("magma_imp", 2), ("iron_golem", 2)], first=True),
            slot("chamber_2", "encounter", (-24, -31.5), 2.0, [("magma_imp", 3), ("iron_golem", 1)]),
            slot("chamber_3", "encounter", (56, 28.5), 2.0, [("magma_imp", 2), ("iron_golem", 1)]),
            slot("chamber_4", "encounter", (56, -28.5), 2.0, [("magma_imp", 1), ("iron_golem", 2)]),
            slot("chamber_5", "encounter", (-28, 28.5), 2.0, [("magma_imp", 2), ("iron_golem", 2)]),
        ]
        junction = (-8, 0)
        main = [(-27, 0), (-24, 0), (-10, 0), (-8, 0), (-3, 0), (4, 0), (8, 2.8), (11.5, 7.4),
                (16.5, 9.8), (18, 12), (18, 26), (42, 26), (42, 4), (46, 0), (55, 0), (62, 0)]
        side = [(-8, 0), (-6, 12), (-6, 26), (-12, 28.25), (-18, 30.5), (-22, 32), (-28, 28.5)]
    elif floor == 2:
        # Lava-channel foundry: twelve square casting decks on a four-by-three
        # grid over molten channels, joined by catwalk bridges; the arch furnace
        # crowns the north-west deck, cauldron cranes hang on the east decks.
        walk("entry_avenue", [(-25, 0), (-6, 0)], 8.0)
        cols = (-6, 10, 26, 42)
        rows = (-22, 0, 22)
        for col, cx in enumerate(cols):
            for row, cz in enumerate(rows):
                platform(f"plat_{col}_{row}", cx, cz, 6.5, 6.5, 1.1)
        for row, rz in enumerate(rows):
            for col in range(len(cols) - 1):
                walk(f"bridge_h_{row}_{col}", [(cols[col] + 5.2, rz), (cols[col] + 10.8, rz)], 5.0)
        for col, cx in enumerate(cols):
            walk(f"bridge_v_{col}_0", [(cx, -16.8), (cx, -5.2)], 5.0)
            walk(f"bridge_v_{col}_1", [(cx, 5.2), (cx, 16.8)], 5.0)
        walk("exit_causeway", [(42, 0), (58, 0)], 7.0)
        circle("exit_pad", 63, 0, 7.5)
        keep("arch_furnace", -6, -25.2, 2.9, 7.2)
        keep("crane_ne", 45.2, -22, 2.4, 7.2)
        keep("crane_se", 45.2, 22, 2.4, 6.8)
        layout["blockers"].append(circle_blocker("vent_stack", (26, -24.6), 1.3, 4.4))
        layout["blockers"].append(circle_blocker("ore_pile", (26, 24.6), 1.4, 1.2))
        sight("arch_furnace", "熔渠大炉", "furnace", (-6, -25.2), (-6, -17.5), 2.9, 7.2)
        sight("crane_ne", "悬炉吊架", "cauldron_crane", (45.2, -22), (40.8, -17.5), 2.4, 7.2)
        sight("crane_se", "双钩吊锅", "cauldron_crane", (45.2, 22), (40.8, 17.5), 2.4, 6.8)
        layout["slots"] = [
            slot("chamber_1", "encounter", (-4, 3), 2.0, [("magma_imp", 2), ("iron_golem", 2)], first=True),
            slot("chamber_2", "encounter", (10, 0), 2.0, [("magma_imp", 2), ("iron_golem", 1)]),
            slot("chamber_3", "encounter", (26, -22), 2.0, [("magma_imp", 1), ("iron_golem", 2)]),
            slot("chamber_4", "encounter", (26, 22), 2.0, [("magma_imp", 2), ("iron_golem", 2)]),
            slot("chamber_5", "encounter", (10, -22), 2.0, [("magma_imp", 3), ("iron_golem", 1)]),
        ]
        junction = (2, 0)
        main = [(-27, 0), (-24, 0), (-12, 0), (-6, 0), (2, 0), (10, 0), (18, 0), (26, 0),
                (34, 0), (42, 0), (50, 0), (58, 0), (63, 0)]
        side = [(2, 0), (-6, 0), (-6, -10), (-6, -18), (-2, -20.5), (2, -20.5), (10, -20.5),
                (10, -22), (18, -22), (26, -22), (34, -22), (42, -22), (42, -10), (42, 0),
                (42, 10), (42, 22), (34, 22), (26, 22), (18, 22), (10, 22), (2, 22),
                (-6, 22), (-6, 10), (-6, 0), (2, 0)]
    elif floor == 3:
        # Six-forge wheel: six rotated forge decks around a central wheel-hub,
        # linked by radial spoke bridges and closed by an outer ring walk.
        center_x, center_z = 18.0, 0.0
        ring_radius = 36.8
        walk("entry_causeway", [(-25, 0), (-14, 0)], 6.8)
        circle("hub", center_x, center_z, 11.5)
        station_names = ["赤铜锻台", "玄铁锻台", "黑金锻台", "月钢锻台", "沉锡锻台", "炎炉锻台"]
        station_points = []
        for index in range(6):
            angle = math.radians(60 * index)
            ax, az = math.cos(angle), math.sin(angle)
            px, pz = round(center_x + 30.0 * ax, 3), round(center_z + 30.0 * az, 3)
            station_points.append((px, pz, ax, az))
            platform(f"station_{index}", px, pz, 6.5, 6.5, 1.2, 60 * index)
            walk(f"spoke_{index}",
                 [(round(center_x + 9.5 * ax, 3), round(center_z + 9.5 * az, 3)),
                  (round(center_x + 24.5 * ax, 3), round(center_z + 24.5 * az, 3))], 5.2)
            keep(f"station_{index}", px, pz, 2.7, 4.4)
            sight(f"station_{index}", station_names[index], "forge_station", (px, pz),
                  (round(px - 4.6 * ax, 3), round(pz - 4.6 * az, 3)), 2.7, 4.4)
        ring_points = [(round(center_x + ring_radius * math.cos(math.radians(30 * step)), 3),
                        round(center_z + ring_radius * math.sin(math.radians(30 * step)), 3))
                       for step in range(13)]
        for index in range(12):
            a0 = math.radians(30 * index)
            a1 = math.radians(30 * (index + 1))
            am = (a0 + a1) * 0.5
            walk(f"outer_ring_{index:02d}",
                 [(round(center_x + ring_radius * math.cos(a), 3),
                   round(center_z + ring_radius * math.sin(a), 3)) for a in (a0, am, a1)], 5.5)
        walk("exit_causeway", [(48, 0), (59, 0)], 8.8)
        circle("exit_pad", 63, 0, 7.5)
        keep("wheel_core", 18, 0, 4.2, 6.6)
        sight("wheel_core", "轮心熔炉", "wheel_core", (18, 0), (18, 8.5), 4.2, 6.6)

        def station_slot(index, offset=4.0):
            px, pz, ax, az = station_points[index]
            return (round(px - az * offset, 3), round(pz + ax * offset, 3))

        layout["slots"] = [
            slot("chamber_1", "encounter", (18, 5.5), 2.0, [("magma_imp", 2), ("iron_golem", 2)], first=True),
            slot("chamber_2", "encounter", station_slot(1), 2.0, [("magma_imp", 2), ("iron_golem", 2)]),
            slot("chamber_3", "encounter", station_slot(2), 2.0,
                 [("magma_imp", 1), ("iron_golem", 2), ("forge_overseer", 1)]),
            slot("chamber_4", "encounter", station_slot(4), 2.0,
                 [("magma_imp", 2), ("iron_golem", 1), ("forge_overseer", 1)]),
            slot("chamber_5", "encounter", station_slot(5), 2.0, [("magma_imp", 2), ("iron_golem", 2)]),
        ]
        junction = ring_points[0]
        main = [(-27, 0), (-24, 0), (-21, 0), (-17.5, 2.6), (-14, 4.2), (-9, 4.4), (-5.0, 2.4),
                (0, 0), (8.0, 2.5), (12, 5.2), (18, 6.4), (24, 5.2), (28, 2.5), (33, 0),
                (38, 0), (42.5, 2.6), (46, 4.3), (48, 4.8), (50.5, 4.3), (53, 2), junction,
                (59, 0), (63, 0)]
        side = ring_points
        exit_route = [(-34, 0), (-27, 0), (-24, 0), (-21, 0)]
        return_route = [(-21, 0), (-24, 0), (-27, 0), (-36, 2)]
    else:
        # Tyrant's forge: a wide circular nave around the arena emblem, a
        # northern forge apse with the tyrant anvil, twin northern shrines,
        # a quench chapel to the south and a bellows shrine to the east.
        walk("entry_avenue", [(-25, 0), (-4, 0)], 9.0)
        circle("nave", 18, 2, 30.0)
        walk("forge_arm", [(18, -25), (18, -36)], 9.0)
        circle("forge_apse", 18, -43, 10.5)
        walk("nw_gallery", [(5.0, -19.0), (-4.0, -34.5)], 6.0)
        circle("nw_shrine", -6, -38, 6.8)
        walk("ne_gallery", [(31.0, -19.0), (40.0, -34.5)], 6.0)
        circle("ne_shrine", 42, -38, 6.8)
        walk("south_arm", [(18, 26), (18, 39)], 8.5)
        circle("south_chapel", 18, 45, 8.5)
        walk("east_arm", [(43, 2), (56, 2)], 8.0)
        circle("east_chapel", 63, 2, 7.5)
        keep("tyrant_anvil", 18, -43, 5.0, 9.8)
        keep("nw_shrine", -6, -38, 2.8, 5.2)
        keep("ne_shrine", 42, -38, 2.8, 5.6)
        keep("south_shrine", 18, 45, 2.6, 4.6)
        keep("east_shrine", 63, 2, 2.6, 4.8)
        for index, angle in enumerate((22.5, 67.5, 112.5, 157.5, 202.5, 247.5, 292.5, 337.5)):
            rad = math.radians(angle)
            layout["blockers"].append(circle_blocker(
                f"nave_column_{index}",
                (round(18 + 26 * math.cos(rad), 3), round(2 + 26 * math.sin(rad), 3)), 0.9, 4.6))
        sight("forge_emblem", "熔脊徽台", "forge_emblem", (18, 2), (18, 14), 12.0, 0.3)
        sight("tyrant_anvil", "暴君铁砧", "tyrant_anvil", (18, -43), (18, -34.5), 5.0, 9.8)
        sight("nw_shrine", "玄铁炉龛", "forge_shrine", (-6, -38), (-6, -32.5), 2.8, 5.2, symbol="crystal")
        sight("ne_shrine", "赤焰炉龛", "forge_shrine", (42, -38), (42, -32.5), 2.8, 5.6, symbol="crystal")
        sight("south_shrine", "淬火圣池", "forge_shrine", (18, 45), (18, 39.5), 2.6, 4.6)
        sight("east_shrine", "鼓风圣龛", "forge_shrine", (63, 2), (57.5, 2), 2.6, 4.8, symbol="crystal")
        layout["anchors"].extend([
            anchor("junction", "junction", (-8, 0)),
            anchor("arena_entry_west", "arena_entry", (6, 2)),
            anchor("arena_entry_south", "arena_entry", (18, 14)),
        ])
        layout["boss_arena"] = {"id": "arena.tyrant_forge", "center_xz": [18, 2], "size_m": [24, 24],
                                "entry_anchor_ids": ["anchor.arena_entry_west", "anchor.arena_entry_south"]}
        layout["slots"] = [
            slot("chamber_1", "encounter", (24, 24), 2.0, [("magma_imp", 2), ("iron_golem", 2)], first=True),
            slot("chamber_2", "encounter", (63, 8), 2.0,
                 [("magma_imp", 1), ("iron_golem", 2), ("forge_overseer", 1)]),
            slot("chamber_3", "encounter", (34, -16), 2.0,
                 [("magma_imp", 2), ("iron_golem", 1), ("forge_overseer", 1)]),
            slot("chamber_4", "encounter", (-2, -12), 2.0, [("magma_imp", 2), ("iron_golem", 2)]),
            slot("boss", "boss", (18, 2), 4.0, [("forge_tyrant", 1)]),
        ]
        junction = (-8, 0)
        main = [(-27, 0), (-24, 0), (-16, 0), (-8, 0), (-1, 1), (6, 2)]
        side = [(-8, 0), (-2, 8), (2, 16), (8, 22), (14, 18), (18, 14)]
        exit_route = [(-34, 0), (-27, 0), (-24, 0), (-16, 0), (-8, 0)]
        return_route = [(-8, 0), (-16, 0), (-24, 0), (-27, 0), (-36, 2)]

    if floor != 4:
        layout["anchors"].append(anchor("junction", "junction", junction))
    layout["roads"].extend([road("main", "main", 5.4 if floor == 2 else 6.0, main),
                            road("side", "side", 4.8 if floor == 2 else 5.0, side)])
    layout["routes"] = [
        route("exit", "exit", exit_route or [(-34, 0), (-27, 0), junction]),
        route("return", "return", return_route or [junction, (-27, 0), (-36, 2)]),
        route("loop_main", "loop_main", main),
        route("loop_side", "loop_side", side),
    ]
    return layout


DUNGEONS = {
    "crypt": {
        "slugs": [f"bonecrypt_{i}" for i in range(1, 5)],
        "names": ["守夜军陵 · 守陵回廊", "守夜军陵 · 亡者军营", "守夜军陵 · 骸骨校场", "守夜军陵 · 主教寝陵"],
        "start_level": 3,
    },
    "chasm": {
        "slugs": [f"drowned_mire_{i}" for i in range(1, 5)],
        "names": ["蚀骨深渊 · 碎骨环谷", "蚀骨深渊 · 断桥深壑", "蚀骨深渊 · 悬骸环桥", "蚀骨深渊 · 巨骸圣所"],
        "start_level": 6,
    },
    "forge": {
        "slugs": [f"cinder_forge_{i}" for i in range(1, 5)],
        "names": ["熔脊深坑 · 矿轨环坑", "熔脊深坑 · 熔渠铸坊",
                  "熔脊深坑 · 六炉轮台", "熔脊深坑 · 暴君熔炉"],
        "start_level": 10,
    },
    "frost": {
        "slugs": ["frostcrow_keep_1", "frostcrow_keep_2", "frostcrow_keep_3"],
        "names": ["霜鸦冰堡 · 一层", "霜鸦冰堡 · 二层", "霜鸦冰堡 · 公爵王座"],
        "variants": ["C", "B", "F"], "start_level": 13, "final_side": -1,
    },
    "eclipse": {
        "slugs": ["abyssal_moonwell_1", "abyssal_moonwell_2",
                  "abyssal_moonwell_3", "abyssal_moonwell_4"],
        "names": ["月蚀圣陵 · 星盘前庭", "月蚀圣陵 · 双环月廊",
                  "月蚀圣陵 · 五曜星台", "月蚀圣陵 · 日蚀圣殿"],
        "start_level": 16,
    },
}


WATCH_EXITS = [(56, -36), (52, 32), (60, 0)]
CHASM_EXITS = [(66, 0), (55, -34), (36, 0)]
FORGE_EXITS = [(66, 0), (66, 0), (66, 0)]
ECLIPSE_EXITS = [(66, 0), (66, 0), (66, 0)]


def watch_layout(floor, bounds):
    """Overlapping rectangular halls. Their union also drives the cutaway wall mesh."""
    layout = layout_shell(*bounds, "dungeon")
    dungeon_landing(layout)
    layout["walkable_areas"] = []
    layout["blockers"] = []
    layout["landmarks"] = [landmark("gate", "守夜月门", "gate", (-27, 0), (-24, 0), 2, 3.4,
                                    ["gate_frame"], "gate", "asset.waygate_arch")]
    layout["occluders"] = [occluder("gate_arch", "gate", (-27, 0), 2.2, 3.5, ["gate_frame"], "fade_candidate")]

    def hall(name, x, z, w, d, kind="clearing"):
        layout["walkable_areas"].append({"id": "walk." + name, "kind": kind,
                                         "polygon_xz": rect_poly(x, z, w / 2, d / 2)})

    def tomb(key, name, x, z, size, height):
        tags = ["structure", "tall_cover"]
        layout["blockers"].append(box_blocker(key, (x, z), (size, size), height, "structure"))
        layout["occluders"].append(occluder(key, "wall", (x, z), size * 0.7, height, tags))
        approach = (x, z - math.copysign(size / 2 + 2, z))
        layout["landmarks"].append(landmark(key, name, "crypt", (x, z), approach,
                                            size / 2, height, tags, "altar"))

    hall("landing", -33, 0, 14, 16, "camp")
    hall("nave", 18, 0, 96, 20)
    hall("muster", -12, 0, 36, 44)
    junction = (-12, 0)
    main = [junction, (56, 0)]
    side = [junction, (-12, -36), (56, -36), (56, 0)]
    if floor == 1:
        # Offset courtyards and two hollow cloisters.
        hall("north", 20, -36, 92, 20)
        hall("east", 56, -16, 20, 56)
        hall("north_arm", -12, -26, 28, 36)
        hall("south", -10, 36, 104, 20)
        hall("west", -54, 12, 20, 60)
        hall("west_arm", -40, -16, 48, 20)
        hall("south_arm", 32, 22, 20, 44)
        hall("east_yard", 52, -32, 28, 32)
        main.append(WATCH_EXITS[0])
        side = [junction, (-12, -36), WATCH_EXITS[0]]
        tomb("oath", "守誓碑", -12, 14, 5, 3)
        tomb("vigil", "长明墓灯", 46, -43, 6, 4)
    elif floor == 2:
        hall("barracks", 12, 0, 104, 84)
        hall("west_guard", -48, -24, 32, 32)
        hall("west_store", -48, 24, 32, 32)
        for i, (x, z, name) in enumerate([(-24, -22, "前锋冢"), (26, -18, "掌旗官冢"),
                                           (4, 22, "弓卫冢"), (44, 18, "铁骑冢")]):
            tomb(f"vault_{i}", name, x, z, 12, 5)
        main.append(WATCH_EXITS[1])
        side.append(WATCH_EXITS[1])
    elif floor == 3:
        hall("avenue", 0, 0, 132, 20)
        for sign, wing in [(-1, "north"), (1, "south")]:
            hall(wing, 0, sign * 36, 116, 12)
            for i, x in enumerate([-44, 0, 44]):
                hall(f"{wing}_{i}", x, sign * 26, 32, 40)
                tomb(f"standard_{wing}_{i}", "校场军旗" + str(i + 1 + (3 if sign > 0 else 0)),
                     x, sign * 43, 4, 4)
        main.append(WATCH_EXITS[2])
        side = [junction, (0, 0), (0, -36), (44, -36), (44, 0), WATCH_EXITS[2]]
    else:
        hall("transept", 24, 0, 24, 100)
        hall("sanctum", 24, 0, 44, 44, "arena")
        hall("west", -44, 0, 40, 28)
        for sign, wing in [(-1, "north"), (1, "south")]:
            hall(wing, 2, sign * 32, 116, 24)
            hall(wing + "_west", -48, sign * 18, 16, 36)
            hall(wing + "_arm", -12, sign * 18, 16, 36)
            hall(wing + "_east", 54, sign * 18, 20, 36)
            for x in (-26, 44):
                for dx in (-10, 10):
                    layout["blockers"].append(box_blocker(f"parapet_{wing}_{x+40}_{dx+10}",
                                                          (x + dx, sign * 29), (2, 12), 1.5, "structure"))
            tomb(wing, "殉誓者之棺" if sign > 0 else "主教月座", 24, sign * 42, 10, 6)
        main = [junction, (12, 0), (24, 0)]
        side = [junction, (-12, -36), (24, -36), (24, -12), (24, 0)]
        layout["anchors"].extend([anchor("west", "arena_entry", (12, 0)), anchor("north", "arena_entry", (24, -12))])
        layout["boss_arena"] = {"id": "arena.boss_sanctum", "center_xz": [24, 0], "size_m": [24, 24],
                                "entry_anchor_ids": ["anchor.west", "anchor.north"]}
    # Paired memorials frame the long sight lines without blocking either route.
    pillars = {
        1: [(-21, -9), (-21, 9), (9, -7), (9, 7), (-54, 27), (-54, -6), (38, -41), (38, 28)],
        2: [(x, z) for x in (-19, 4, 29, 49) for z in (-8, 8)],
        3: [(x, z) for x in (-56, -32, -12, 12, 32, 56) for z in (-12, 12)],
        4: [(x, z) for x in (-35, -4, 9, 39, 54) for z in (-12, 12)],
    }
    for i, pos in enumerate(pillars[floor]):
        layout["blockers"].append(circle_blocker(f"memorial_{i}", pos, 1.08, 3.6, "structure"))
        layout["occluders"].append(occluder(f"memorial_{i}", "wall", pos, 1.1, 3.6, ["structure"]))
    layout["anchors"].append(anchor("junction", "junction", junction))
    layout["roads"].extend([road("main", "main", 7, [(-27, 0)] + main), road("side", "side", 6, side)])
    layout["routes"] = [route("exit", "exit", [(-34, 0), (-27, 0), junction]),
                        route("return", "return", [junction, (-27, 0), (-36, 2)]),
                        route("loop_main", "loop_main", main), route("loop_side", "loop_side", side)]
    layout["slots"] = dungeon_slots("crypt", "F" if floor == 4 else "A", THEMES["crypt"]["boss"])
    if floor != 4:
        layout["slots"][-1]["position_xz"] = [36, 0]
    return layout


def chasm_rect(rid, x0, z0, x1, z1, kind="clearing"):
    """Even-metre rectangle shared by navigation and the Bone Chasm floor mesh."""
    assert all(isinstance(v, int) and v % 2 == 0 for v in (x0, z0, x1, z1)), (rid, x0, z0, x1, z1)
    assert x0 < x1 and z0 < z1, rid
    return {"id": "walk." + rid, "kind": kind,
            "polygon_xz": [[x0, z0], [x1, z0], [x1, z1], [x0, z1]]}


def chasm_layout(floor, bounds):
    """Bone Chasm floors: rock plateaus split by glowing rifts and linked by stone bridges.

    Every walkable primitive is an even-metre rectangle. Adjoining plateaus and
    bridge decks overlap by one 2 m cell so the character radius never meets a
    seam, while everything outside the union is open chasm.
    """
    layout = layout_shell(*bounds, "dungeon")
    dungeon_landing(layout)
    layout["walkable_areas"] = []
    layout["blockers"] = []
    layout["landmarks"] = [landmark("gate", "蚀骨渊门", "gate", (-27, 0), (-24, 0), 2, 3.4,
                                    ["gate_frame"], "gate", "asset.waygate_arch")]
    layout["occluders"] = [occluder("gate_arch", "gate", (-27, 0), 2.2, 3.5, ["gate_frame"], "fade_candidate")]

    def area(rid, x0, z0, x1, z1, kind="clearing"):
        layout["walkable_areas"].append(chasm_rect(rid, x0, z0, x1, z1, kind))

    def landmark_at(key, name, kind, pos, approach, radius, height, tags, symbol, blocker=None):
        layout["landmarks"].append(landmark(key, name, kind, pos, approach, radius, height, tags, symbol))
        if blocker is not None:
            layout["blockers"].append(blocker)
            reach = blocker.get("radius_m", max(blocker.get("size_xz", (0, 0))) * 0.5)
            layout["occluders"].append(occluder(key, "wall", pos, reach + 0.4, height, tags))

    def pillar(key, pos, radius=0.95, height=3.4):
        layout["blockers"].append(circle_blocker(key, pos, radius, height, "structure"))
        layout["occluders"].append(occluder(key, "wall", pos, radius + 0.1, height, ["structure"]))

    area("landing", -40, -8, -26, 8, "camp")
    if floor == 1:
        # Three rift pits carved into one broad plateau, with a short bridge from
        # the landing ledge and a long bridge out to the east exit shelf.
        area("bridge_west", -28, -4, -16, 4, "corridor")
        area("north", -18, -30, 54, -22)
        area("upper_west", -18, -24, -2, -4)
        area("upper_east", 18, -24, 54, -4)
        area("middle", -18, -6, 54, 6)
        area("lower_west", -18, 4, -12, 24)
        area("lower_mid", 6, 4, 26, 24)
        area("lower_east", 44, 4, 54, 24)
        area("south", -18, 22, 54, 30)
        area("bridge_east", 52, -4, 64, 4, "corridor")
        area("exit", 62, -8, 70, 8)
        junction = (10, 0)
        main = [(-27, 0), (-24, 0), (-18, 0), (-6, 0), junction, (30, 0), (50, 0), (58, 0), (66, 0)]
        side = [junction, (10, 14), (10, 26), (30, 26), (49, 26), (49, 14), (49, 4),
                (50, 0), (58, 0), (66, 0)]
        landmark_at("altar", "碎骨祭坛", "altar", (16, 14), (16, 8), 2.0, 3.2,
                    ["structure", "tall_cover"], "altar",
                    circle_blocker("chasm_altar", (16, 14), 2.0, 3.2, "structure"))
        layout["landmarks"].append(landmark("ribs", "巨骸龙骨", "giant_ribs", (8, -14), (8, -3), 3.0, 6.0,
                                            ["structure", "tall_cover"], "skull"))
        layout["landmarks"].append(landmark("chasm_west", "无底裂口", "chasm", (-3, 14), (-3, 3), 2.5, 4.0,
                                            ["structure", "tall_cover"], "crystal"))
        layout["landmarks"].append(landmark("chasm_east", "碎骨深坑", "chasm", (35, 14), (35, -3), 2.5, 4.0,
                                            ["structure", "tall_cover"], "diamond"))
        for i, pos in enumerate([(-10, 4.6), (-10, -4.6), (22, 4.6), (22, -4.6), (40, 4.6), (40, -4.6),
                                 (-4, -26), (42, -26), (-2, 26), (20, 28.2)]):
            pillar(f"rib_pillar_{i}", pos)
        layout["slots"] = [
            slot("chamber_1", "encounter", (36, -14), 2.0, [("mire_toad", 2), ("mire_vine", 2)], first=True),
            slot("chamber_2", "encounter", (12, 18), 2.0, [("mire_toad", 1), ("mire_vine", 3)]),
            slot("chamber_3", "encounter", (-10, 26), 2.0, [("mire_toad", 2), ("mire_vine", 2)]),
            slot("chamber_4", "encounter", (26, -26), 2.0, [("mire_toad", 1), ("mire_vine", 2), ("mire_priest", 1)]),
        ]
    elif floor == 2:
        # Long parallel rifts crossed by four stone bridges, with rift inlets
        # biting into the middle and south terraces.
        area("bridge_enter", -28, -4, -16, 4, "corridor")
        area("mid_left", -18, -14, 14, 10)
        area("mid_center", 12, -4, 26, 10)
        area("mid_right", 24, -14, 54, 10)
        area("bridge_1", -12, -28, -4, -12, "corridor")
        area("bridge_2", 28, -28, 38, -12, "corridor")
        area("north", -18, -40, 38, -26)
        area("alcove", -10, -48, 2, -38)
        area("bridge_exit", 36, -38, 52, -30, "corridor")
        area("exit", 50, -42, 60, -26)
        area("bridge_3", 2, 8, 10, 24, "corridor")
        area("south_left", -6, 22, 22, 38)
        area("south_mid", 20, 22, 34, 30)
        area("south_right", 32, 22, 54, 38)
        area("bridge_4", 38, 8, 46, 24, "corridor")
        junction = (-8, 0)
        main = [(-27, 0), (-24, 0), (-16, 0), junction, (8, 0), (34, 0), (34, -6),
                (34, -20), (34, -34), (44, -34), (55, -34)]
        side = [junction, (6, 4), (6, 10), (6, 16), (6, 26), (16, 26), (30, 26), (42, 26),
                (42, 16), (42, 4), (34, 0), (34, -20), (34, -34), (44, -34), (55, -34)]
        landmark_at("shrine_north", "北望古碑", "shrine", (-4, -43), (-4, -37), 1.6, 3.2,
                    ["structure", "tall_cover"], "spire",
                    circle_blocker("north_stele", (-4, -43), 1.6, 3.2, "structure"))
        layout["landmarks"].append(landmark("chasm_ruin", "断桥遗骸", "chasm_ruin", (19, -9), (19, 0), 3.0, 5.0,
                                            ["structure", "tall_cover"], "skull"))
        layout["landmarks"].append(landmark("chasm_south", "南裂深谷", "chasm", (27, 34), (27, 26), 3.0, 5.0,
                                            ["structure", "tall_cover"], "diamond"))
        for i, pos in enumerate([(-14, -6), (-14, 6), (10, -8), (28, 6), (46, 6), (46, -8),
                                 (6, -33), (26, -30), (16, 35), (36, 32), (55, -28)]):
            pillar(f"rib_pillar_{i}", pos)
        layout["slots"] = [
            slot("chamber_1", "encounter", (2, 0), 2.0, [("mire_toad", 2), ("mire_vine", 2)], first=True),
            slot("chamber_2", "encounter", (12, 30), 2.0, [("mire_toad", 1), ("mire_vine", 3)]),
            slot("chamber_3", "encounter", (-8, -34), 2.0, [("mire_toad", 2), ("mire_vine", 2)]),
            slot("chamber_4", "encounter", (48, 30), 2.0, [("mire_toad", 1), ("mire_vine", 2), ("mire_priest", 1)]),
        ]
    elif floor == 3:
        # Four cliff terraces linked by corner bridges around a deep central
        # rift, with a shrine island reached by two short bridges.
        area("west", -28, -14, -6, 14)
        area("north", -14, -42, 26, -22)
        area("east", 18, -14, 44, 14)
        area("south", -14, 22, 26, 40)
        area("bridge_nw", -14, -24, -6, -12, "corridor")
        area("bridge_ne", 18, -24, 26, -12, "corridor")
        area("bridge_se", 18, 12, 26, 24, "corridor")
        area("bridge_sw", -14, 12, -6, 24, "corridor")
        area("island", 0, -6, 12, 6)
        area("bridge_island_w", -8, -4, 2, 4, "corridor")
        area("bridge_island_e", 10, -4, 20, 4, "corridor")
        junction = (-16, 0)
        main = [(-27, 0), (-24, 0), junction, (-10, 0), (-10, -10), (-10, -18), (-10, -26),
                (2, -34), (22, -34), (22, -26), (22, -18), (22, -10), (30, 0), (36, 0)]
        side = [junction, (-10, 0), (-10, 10), (-10, 18), (-10, 26), (2, 32), (22, 32),
                (22, 26), (22, 18), (22, 10), (30, 0), (36, 0)]
        landmark_at("altar", "悬骸祭坛", "altar", (6, 0), (2, 0), 1.8, 3.4,
                    ["structure", "tall_cover"], "altar",
                    circle_blocker("chasm_altar", (6, 0), 1.8, 3.4, "structure"))
        landmark_at("shrine_north", "北望石灯", "shrine", (-4, -34), (2, -34), 1.4, 3.0,
                    ["structure", "tall_cover"], "spire",
                    circle_blocker("north_lamp", (-4, -34), 1.4, 3.0, "structure"))
        layout["landmarks"].append(landmark("chasm_south", "深渊巨口", "chasm", (6, 14), (6, 24), 3.0, 5.0,
                                            ["structure", "tall_cover"], "skull"))
        layout["landmarks"].append(landmark("chasm_north", "北裂深谷", "chasm", (6, -14), (6, -24), 3.0, 5.0,
                                            ["structure", "tall_cover"], "diamond"))
        for i, pos in enumerate([(-24, 10), (-24, -10), (-12, 6), (14, -26), (0, -26),
                                 (28, 8), (40, 8), (40, -8), (14, 26)]):
            pillar(f"rib_pillar_{i}", pos)
        layout["slots"] = [
            slot("chamber_1", "encounter", (-18, 8), 2.0, [("mire_toad", 2), ("mire_vine", 2)], first=True),
            slot("chamber_2", "encounter", (6, 32), 2.0, [("mire_toad", 1), ("mire_vine", 3)]),
            slot("chamber_3", "encounter", (8, -34), 2.0, [("mire_toad", 2), ("mire_vine", 2)]),
            slot("chamber_4", "encounter", (36, 8), 2.0, [("mire_toad", 1), ("mire_vine", 2), ("mire_priest", 1)]),
        ]
    else:
        # The great bone sanctum: an antecourt linked by three bridges across
        # the moat rift to the arena terrace and the rib-cage altar beyond it.
        area("bridge_enter", -28, -4, -16, 4, "corridor")
        area("court", -18, -20, 8, 20)
        area("bridge_main", 6, -6, 18, 6, "corridor")
        area("bridge_north", 6, -20, 18, -10, "corridor")
        area("bridge_south", 6, 10, 18, 20, "corridor")
        area("sanctum", 16, -24, 56, 24)
        junction = (0, 0)
        main = [(-27, 0), (-24, 0), (-16, 0), junction, (12, 0), (18, 0), (30, 0)]
        side = [junction, (0, -15), (12, -15), (18, -15), (24, -14), (30, -13), (30, -12), (30, 0)]
        layout["landmarks"].append(landmark("sanctum", "巨骸圣所", "sanctum", (30, -20), (30, -14.5),
                                            8.0, 8.0, ["structure", "tall_cover"], "altar"))
        layout["blockers"].append(box_blocker("bone_sanctum", (30, -20), (16, 6), 8.0, "structure"))
        layout["occluders"].append(occluder("sanctum", "wall", (30, -20), 8.4, 8.0, ["structure", "tall_cover"]))
        landmark_at("shrine_court", "圣所前庭碑", "shrine", (-8, -12), (-8, -6), 1.5, 3.2,
                    ["structure", "tall_cover"], "spire",
                    circle_blocker("court_stele", (-8, -12), 1.5, 3.2, "structure"))
        for i, pos in enumerate([(-12, 8), (-12, -8), (4, 12), (42, -20), (18, -21),
                                 (22, 18), (42, 18), (50, -6)]):
            pillar(f"rib_pillar_{i}", pos, 1.0, 3.6)
        layout["anchors"].extend([anchor("arena_entry_west", "arena_entry", (18, 0)),
                                  anchor("arena_entry_north", "arena_entry", (30, -12))])
        layout["boss_arena"] = {"id": "arena.bone_sanctum", "center_xz": [30, 0], "size_m": [24, 24],
                                "entry_anchor_ids": ["anchor.arena_entry_west", "anchor.arena_entry_north"]}
        layout["slots"] = [
            slot("chamber_1", "encounter", (-8, 11), 2.0,
                 [("mire_toad", 2), ("mire_vine", 2)], first=True),
            slot("chamber_2", "encounter", (48, 10), 2.0,
                 [("mire_toad", 1), ("mire_vine", 1), ("mire_priest", 1)]),
            slot("boss", "boss", (30, 0), 4.0, [("mire_matriarch", 1)]),
        ]
    layout["anchors"].append(anchor("junction", "junction", junction))
    layout["roads"].extend([road("main", "main", 6.5, main), road("side", "side", 5.5, side)])
    layout["routes"] = [route("exit", "exit", [(-34, 0), (-27, 0), junction]),
                        route("return", "return", [junction, (-27, 0), (-36, 2)]),
                        route("loop_main", "loop_main", main),
                        route("loop_side", "loop_side", side)]
    return layout


def dungeon_map_records():
    maps = {}
    layout_functions = {"crypt": watch_layout, "chasm": chasm_layout,
                        "forge": forge_layout, "eclipse": eclipse_layout}
    for theme, info in DUNGEONS.items():
        for index, slug in enumerate(info["slugs"]):
            if theme in layout_functions:
                mid, name, bounds, spawn, _, _ = MAP_INFO[slug]
                layout_fn = layout_functions[theme]
                maps[slug] = map_record(mid, name, bounds, spawn, slug, layout_fn(index + 1, bounds))
                continue
            variant = info["variants"][index]
            if variant == "A":
                layout = dungeon_variant_ab(theme, "A")
            elif variant == "B":
                layout = dungeon_variant_ab(theme, "B")
            elif variant == "C":
                layout = dungeon_variant_c(theme)
            else:
                layout = dungeon_variant_f(theme, info["final_side"], THEMES[theme]["boss"])
            map_id = f"map.{slug}"
            maps[slug] = map_record(map_id, info["names"][index], (80, 64), (-34, 0), slug, layout)
    return maps


# ---------------------------------------------------------------------------
# Open wilds: 余烬边关 · 灰烬野外 (144 x 104 m)
# ---------------------------------------------------------------------------

WILDS_ID = "map.embermoon_wilds"


def wild_layout():
    layout = layout_shell(144, 104, "wild")
    layout["safe_zone"] = {"id": "safe.wilds_camp", "polygon_xz": rect_poly(-56, 0, 9.5, 8.5, 2.0)}
    layout["walkable_areas"] = [
        {"id": "walk.wild_camp", "kind": "camp", "polygon_xz": rect_poly(-56, 0, 10.5, 9.5, 2.5)},
        {"id": "walk.ash_clearing", "kind": "clearing", "polygon_xz": rect_poly(-22, -16, 11, 10, 2.0)},
        {"id": "walk.mire_clearing", "kind": "clearing", "polygon_xz": rect_poly(-20, 20, 12, 10, 2.5)},
        {"id": "walk.forge_clearing", "kind": "clearing", "polygon_xz": rect_poly(10, 24, 12, 10, 3.0)},
        {"id": "walk.frost_clearing", "kind": "clearing", "polygon_xz": rect_poly(16, -22, 13, 11, 3.0)},
        {"id": "walk.abyss_clearing", "kind": "clearing", "polygon_xz": rect_poly(50, 2, 13, 12, 3.5)},
        {"id": "walk.hidden_clearing", "kind": "clearing", "polygon_xz": rect_poly(58, -34, 7, 6, 1.5)},
        {"id": "walk.camp_to_ash", "kind": "corridor",
         "points_xz": [(-46, 0), (-42, 0), (-38, -6), (-28, -12)], "width_m": 4.6},
        {"id": "walk.ash_to_mire", "kind": "corridor",
         "points_xz": [(-24, -8), (-24, 2), (-20, 10), (-20, 14)], "width_m": 4.4},
        {"id": "walk.ash_to_frost", "kind": "corridor",
         "points_xz": [(-18, -22), (-12, -34), (4, -34), (12, -24)], "width_m": 4.4},
        {"id": "walk.mire_to_forge", "kind": "corridor",
         "points_xz": [(-12, 20), (-4, 20), (0, 22)], "width_m": 4.0},
        {"id": "walk.frost_to_forge", "kind": "corridor",
         "points_xz": [(18, -12), (18, -2), (12, 8), (12, 16)], "width_m": 4.4},
        {"id": "walk.forge_to_abyss", "kind": "corridor",
         "points_xz": [(20, 22), (32, 18), (40, 10), (44, 4), (48, 2)], "width_m": 4.6},
        {"id": "walk.abyss_to_hidden", "kind": "corridor",
         "points_xz": [(54, -8), (58, -18), (58, -26), (58, -32)], "width_m": 5.0},
    ]
    layout["blockers"] = [
        circle_blocker("ash_boulder_a", (-30, -22), 1.3, 1.5, "low_cover"),
        circle_blocker("ash_stump_b", (-14, -14), 1.2, 1.6, "low_cover"),
        circle_blocker("mire_rock_a", (-28, 20), 1.4, 1.4, "low_cover"),
        circle_blocker("mire_root_b", (-12, 14), 1.1, 1.3, "low_cover"),
        circle_blocker("forge_boulder_a", (5, 27), 1.5, 1.8, "low_cover"),
        circle_blocker("forge_boulder_b", (17, 18), 1.2, 1.6, "low_cover"),
        circle_blocker("frost_rock_a", (8, -19), 1.6, 1.8, "low_cover"),
        circle_blocker("frost_rock_b", (24, -14), 1.2, 1.6, "low_cover"),
        circle_blocker("abyss_rock_a", (44, -4), 1.6, 1.8, "low_cover"),
        circle_blocker("abyss_rock_b", (54, 7), 1.3, 1.8, "low_cover"),
    ]
    layout["anchors"] = [
        anchor("spawn", "spawn", (-57, 0), (1, 0)),
        anchor("return", "return", (-60, 2), (1, 0)),
        anchor("gate_west", "gate", (-49, 0), (1, 0)),
        anchor("gate_east", "gate", (-42, 0), (1, 0)),
        anchor("junction", "junction", (-38, -6)),
    ]
    layout["landmarks"] = [
        landmark("moon_gate", "边关月门", "gate", (-46, 0), (-42, 0), 2.0, 3.4,
                 ["gate_frame"], "gate", "asset.waygate_arch"),
        landmark("ash_lamp", "古道守灯", "shrine", (-31, -28), (-28, -24), 1.5, 2.8,
                 ["low_cover"], "diamond"),
        landmark("great_tree", "枯冠古树", "tree_giant", (-27, -31), (-26, -24), 3.5, 8.0,
                 ["canopy", "tall_cover"], "tree"),
        landmark("wreck", "沉舟残骸", "shipwreck", (-30, 33), (-26, 27), 4.0, 4.5,
                 ["structure", "low_cover"], "square"),
        landmark("mire_eye", "沼眼石祠", "shrine", (-6, 32), (-10, 27), 1.5, 2.8,
                 ["low_cover"], "diamond"),
        landmark("old_furnace", "古矿熔炉", "furnace", (10, 37), (10, 30), 3.0, 5.0,
                 ["structure", "tall_cover"], "square"),
        landmark("lava_vent", "熔脉裂口", "lava_vent", (-5, 28), (0, 26), 2.0, 1.2,
                 ["low_cover"], "circle"),
        landmark("watchtower", "霜鸦哨塔", "watchtower", (32, -28), (26, -26), 2.5, 7.0,
                 ["structure", "tall_cover"], "gate"),
        landmark("ice_spire", "永冻冰柱", "ice_spire", (0, -22), (5, -22), 2.0, 6.0,
                 ["tall_cover"], "spire"),
        landmark("moongate", "星蚀月门", "moongate", (56, 18), (52, 11), 3.5, 6.0,
                 ["structure", "tall_cover"], "portal"),
        landmark("obelisk", "蚀月碑", "obelisk", (50, -14), (50, -7), 1.5, 4.0,
                 ["tall_cover"], "crystal"),
        landmark("hidden_crystal", "秘境星晶", "crystal", (67, -34), (62, -34), 2.5, 5.0,
                 ["tall_cover"], "crystal"),
        landmark("road_sign", "岔路古牌", "signpost", (-39.5, 3.0), (-42, 0), 0.7, 2.7,
                 ["signpost"], "diamond"),
    ]
    layout["roads"] = [
        road("camp", "camp", 4.2, [(-57, 0), (-49, 0), (-46, 0)]),
        road("main", "main", 4.2, [
            (-46, 0), (-42, 0), (-38, -6), (-28, -12), (-24, -8), (-24, 2), (-20, 10),
            (-20, 14), (-12, 20), (-4, 20), (0, 22), (10, 18), (20, 22), (32, 18),
            (40, 10), (44, 4), (48, 2)]),
        road("side", "side", 4.0, [
            (-38, -6), (-28, -12), (-18, -22), (-12, -34), (4, -34), (12, -24),
            (16, -18), (18, -12), (18, -2), (12, 8), (12, 16), (8, 20), (14, 24),
            (20, 22), (32, 18), (40, 10), (44, 4), (48, 2)]),
    ]
    layout["slots"] = [
        slot("ash_road", "encounter", (-24, -8), 2.4, [("ash_hound", 3)], first=True),
        slot("ash_ridge", "encounter", (-16, -12), 2.4, [("ash_hound", 2), ("barkkin", 1)]),
        slot("ash_hollow", "encounter", (-24, -24), 2.2, [("ash_hound", 2), ("barkkin", 1)]),
        slot("mire_edge", "encounter", (-22, 14), 2.0, [("mire_toad", 2), ("mire_vine", 1)]),
        slot("mire_heart", "encounter", (-8, 20), 2.0, [("mire_toad", 2), ("mire_vine", 2)]),
        slot("mire_deep", "encounter", (-28, 28), 2.0, [("mire_toad", 3)]),
        slot("forge_gate", "encounter", (8, 16), 2.0, [("magma_imp", 3)]),
        slot("forge_pit", "encounter", (18, 24), 2.0, [("iron_golem", 1), ("magma_imp", 2)]),
        slot("forge_rim", "encounter", (4, 32), 2.0, [("magma_imp", 3)]),
        slot("frost_road", "encounter", (12, -12), 2.0, [("frost_raven", 3)]),
        slot("frost_ridge", "encounter", (24, -20), 2.0, [("frost_raven", 2), ("ice_guard", 1)]),
        slot("frost_spire", "encounter", (5, -28), 2.0, [("ice_guard", 2), ("frost_raven", 1)]),
        slot("abyss_gate", "encounter", (42, 4), 2.0, [("star_acolyte", 3)]),
        slot("abyss_plain", "encounter", (58, 8), 2.0, [("star_acolyte", 2), ("void_crawler", 1)]),
        slot("abyss_fields", "encounter", (58, -20), 2.0, [("void_crawler", 3)]),
        slot("moon_hollow", "encounter", (58, -34), 2.0,
             [("star_acolyte", 1), ("moon_priest", 1), ("void_crawler", 2)]),
        slot("boss_ash_alpha", "boss", (-18, -24), 4.0, [("ash_hound_alpha", 1)],
             roam=[(-18, -24), (-13, -31), (-26, -18)]),
        slot("boss_bog_colossus", "boss", (-16, 28), 4.0, [("bog_colossus", 1)],
             roam=[(-16, 28), (-10, 22), (-24, 22)]),
        slot("boss_magma_colossus", "boss", (10, 26), 4.0, [("magma_colossus", 1)],
             roam=[(10, 26), (18, 30), (6, 18)]),
        slot("boss_frost_roc", "boss", (18, -28), 4.0, [("frost_roc", 1)],
             roam=[(18, -28), (26, -28), (8, -24)]),
        slot("boss_eclipse_walker", "boss", (54, 0), 4.0, [("eclipse_walker", 1)],
             roam=[(54, 0), (60, -4), (46, -7)]),
    ]
    layout["occluders"] = [
        occluder("gate_arch", "gate", (-46, 0), 2.2, 3.5, ["gate_frame"], "fade_candidate"),
        occluder("ash_shrine", "wall", (-31, -28), 1.8, 2.8, ["low_cover"]),
        occluder("great_tree", "tree_cluster", (-27, -31), 3.5, 5.0, ["canopy", "tall_cover"], count=4),
        occluder("wreck", "wall", (-30, 33), 4.0, 4.5, ["structure", "low_cover"]),
        occluder("mire_shrine", "wall", (-6, 32), 1.8, 2.8, ["low_cover"]),
        occluder("furnace_landmark", "wall", (10, 37), 3.0, 5.0, ["structure", "tall_cover"]),
        occluder("lava_vent", "wall", (-5, 28), 2.0, 1.2, ["low_cover"]),
        occluder("watchtower", "wall", (32, -28), 2.8, 7.0, ["structure", "tall_cover"]),
        occluder("ice_spire", "wall", (0, -22), 2.0, 6.0, ["tall_cover"]),
        occluder("moongate", "wall", (56, 18), 3.5, 6.0, ["structure", "tall_cover"]),
        occluder("obelisk", "wall", (50, -14), 1.7, 4.0, ["tall_cover"]),
        occluder("hidden_crystal", "wall", (67, -34), 2.5, 5.0, ["tall_cover"]),
        occluder("road_sign", "signpost", (-39.5, 3.0), 0.8, 2.7, ["signpost"]),
        occluder("trees_camp_n", "tree_cluster", (-58, -15), 4.0, 4.0, ["canopy"], count=5),
        occluder("trees_camp_s", "tree_cluster", (-58, 15), 4.0, 4.0, ["canopy"], count=5),
        occluder("rocks_ash_w", "rock_cluster", (-39, -18), 3.0, 1.5, ["low_cover"], count=4),
        occluder("trees_ash_n", "tree_cluster", (-24, -39), 4.0, 4.2, ["canopy"], count=5),
        occluder("moor_mire_w", "moor_tree", (-40, 24), 4.0, 3.5, ["canopy", "low_cover"], count=4),
        occluder("reeds_mire_s", "reed_cluster", (-22, 38), 4.0, 1.4, ["low_cover"], count=6),
        occluder("rocks_forge_n", "rock_cluster", (12, 42), 4.0, 1.8, ["low_cover"], count=4),
        occluder("lava_forge_e", "lava_rock", (29, 28), 3.0, 1.6, ["low_cover"], count=3),
        occluder("frost_pines_n", "tree_cluster", (14, -42), 4.0, 4.2, ["canopy"], count=5),
        occluder("ice_frost_w", "ice_cluster", (-5, -39), 3.0, 2.4, ["tall_cover"], count=3),
        occluder("crystals_abyss_s", "crystal_cluster", (44, 25), 4.0, 2.4, ["tall_cover"], count=4),
        occluder("crystals_hidden_e", "crystal_cluster", (69, -24), 2.5, 2.2, ["tall_cover"], count=3),
        occluder("stalls_camp_w", "stall_cluster", (-69, 4), 2.0, 2.4, ["structure"], count=2),
        occluder("ruin_abyss_e", "ruin_cluster", (67, 4), 3.0, 2.7, ["structure"], count=3),
    ]
    layout["routes"] = [
        route("exit", "exit", [(-57, 0), (-49, 0), (-42, 0), (-38, -6), (-28, -12), (-24, -8)]),
        route("return", "return", [(-24, -8), (-28, -12), (-38, -6), (-42, 0), (-49, 0),
                                   (-57, 0), (-60, 2)]),
        route("loop_main", "loop_main", [
            (-38, -6), (-28, -12), (-24, -8), (-24, 2), (-20, 10), (-20, 14), (-12, 20),
            (-4, 20), (0, 22), (10, 18), (20, 22), (32, 18), (40, 10), (44, 4), (48, 2)]),
        route("loop_side", "loop_side", [
            (-38, -6), (-28, -12), (-18, -22), (-12, -34), (4, -34), (12, -24),
            (16, -18), (18, -12), (18, -2), (12, 8), (12, 16), (8, 20), (14, 24),
            (20, 22), (32, 18), (40, 10), (44, 4), (48, 2)]),
    ]
    return layout


# ---------------------------------------------------------------------------
# Themes palettes for runtime map scenes and lighting
# ---------------------------------------------------------------------------

STYLE_PALETTES = {
    "crypt": {
        "earth": "343843", "verge": "232733", "road": "5b5b66", "paving": "565460",
        "stone": "6b6f7a", "stone_light": "949aa6", "rock": "2f3440", "rock_light": "4d5260",
        "deep_stone": "1d202b", "dark_stone": "252834", "wood": "3d2f2c", "root": "2a2224",
        "pine": "343c44", "pine_tip": "4f5a62", "orchard_leaf": "4a5458", "moss": "56645c",
        "cloth": "4a3d5e", "cloth_dark": "2c243c", "brass": "9aa58f", "flame": "7fe6c8",
        "ember": "4bb79a", "warn_ground": "9d6b57", "soil": "2a2d37", "rune": "67e0c2",
        "water": "2d4a52", "lava": "5c7f76", "ice": "9fc7c4", "ice_light": "d7f2ee",
        "snow": "c6d9d6", "crystal": "7fd4b4", "crystal_dark": "3f7e72", "star": "d9fff5",
        "bone": "e3d9bd", "bone_light": "f6efd9", "bone_dark": "9f9782",
        "mushroom": "6f9282", "reed": "6a7d6d", "roof": "3d4756", "bark": "33292a",
    },
    "mire": {
        "earth": "2d3a2c", "verge": "1c271d", "road": "54543c", "paving": "4b4c3a",
        "stone": "626049", "stone_light": "8b8867", "rock": "2e3529", "rock_light": "4d5640",
        "deep_stone": "1d251d", "dark_stone": "252d22", "wood": "3c2c1f", "root": "2a2318",
        "pine": "2c3c2a", "pine_tip": "465b38", "orchard_leaf": "4d6538", "moss": "56703c",
        "cloth": "40412c", "cloth_dark": "232417", "brass": "9a8a4f", "flame": "b8e06a",
        "ember": "7cb24a", "warn_ground": "92784a", "soil": "263022", "rune": "b8e06a",
        "water": "264a46", "lava": "3d5a48", "ice": "8fb6a0", "ice_light": "c6e3d0",
        "snow": "c3d6bf", "crystal": "a4d86c", "crystal_dark": "4d7a3c", "star": "e4ffb0",
        "bone": "d9d2ae", "bone_light": "f0e8c8", "bone_dark": "96917a",
        "mushroom": "a6c760", "reed": "7d9852", "roof": "333c27", "bark": "332a1d",
    },
    "chasm": {
        "earth": "2d3a4e", "verge": "18202e", "road": "647694", "paving": "505f7a",
        "stone": "687a96", "stone_light": "9aaec8", "rock": "3e4b65", "rock_light": "586780",
        "deep_stone": "2a3549", "dark_stone": "3d4b67", "wood": "3a2d2a", "root": "262026",
        "pine": "303c48", "pine_tip": "48586a", "orchard_leaf": "46566a", "moss": "4f6a68",
        "cloth": "2c4a5a", "cloth_dark": "182a36", "brass": "c99a56", "flame": "ffd894",
        "ember": "ff9a45", "warn_ground": "9d6b57", "soil": "252c3c", "rune": "4bc9ba",
        "mist": "1c5c66", "water": "070d16", "lava": "1d5560", "ice": "9fc7c8", "ice_light": "d7f0ee",
        "snow": "c6d9d6", "crystal": "5cc6b2", "crystal_dark": "2b6f6c", "star": "b4f0e2",
        "bone": "c4b696", "bone_light": "d9ccae", "bone_dark": "7f755f",
        "mushroom": "6f9282", "reed": "6a7d6d", "roof": "3a4658", "bark": "2f2a2e",
    },
    "forge": {
        "earth": "2a1f1c", "verge": "170f0e", "road": "4c3d38", "paving": "463b38",
        "stone": "6e6159", "stone_light": "a69684", "rock": "2e2625", "rock_light": "56473f",
        "deep_stone": "1a1312", "dark_stone": "2f2624", "wood": "4c3424", "root": "2c1f17",
        "pine": "352a26", "pine_tip": "503d33", "orchard_leaf": "5b4636", "moss": "544233",
        "cloth": "a82a1e", "cloth_dark": "591613", "brass": "e8a84c", "flame": "ffc66a",
        "ember": "ff6e24", "warn_ground": "a55a35", "soil": "241b18", "rune": "ff9c40",
        "water": "1a1311", "lava": "d84518", "ice": "ad8a72", "ice_light": "dab89c",
        "snow": "d2b6a2", "crystal": "ff9c40", "crystal_dark": "8a4a24", "star": "ffe8b6",
        "bone": "e2d2b6", "bone_light": "f8ecd2", "bone_dark": "9c8e78",
        "mushroom": "b07a45", "reed": "806a49", "roof": "382b27", "bark": "3a2a20",
    },
    "frost": {
        "earth": "384854", "verge": "24323d", "road": "6f7d8c", "paving": "5f6d7d",
        "stone": "728293", "stone_light": "a3b5c6", "rock": "303d4c", "rock_light": "56687a",
        "deep_stone": "1d2935", "dark_stone": "25323f", "wood": "3e3631", "root": "2b2725",
        "pine": "2f4859", "pine_tip": "537492", "orchard_leaf": "4c6a78", "moss": "5f7d86",
        "cloth": "334a66", "cloth_dark": "1e2e42", "brass": "b0c4d4", "flame": "9fe6ff",
        "ember": "5daad6", "warn_ground": "8c7a76", "soil": "28343f", "rune": "9fe6ff",
        "water": "2c5a78", "lava": "4a7c9a", "ice": "bfe8ff", "ice_light": "e6f7ff",
        "snow": "dbe7f2", "crystal": "9fe6ff", "crystal_dark": "4d86a8", "star": "f0fcff",
        "bone": "dfe8ea", "bone_light": "f6fbfc", "bone_dark": "9ba9b0",
        "mushroom": "8bb6c8", "reed": "7c98a4", "roof": "2c3e57", "bark": "352d2a",
    },
    "eclipse": {
        "earth": "1b2334", "verge": "101724", "road": "566886", "paving": "4d5c76",
        "stone": "73839e", "stone_light": "a9b8cf", "rock": "33405a", "rock_light": "51617e",
        "deep_stone": "273247", "dark_stone": "34425c", "wood": "3a3038", "root": "241f2a",
        "pine": "2c3a4c", "pine_tip": "465c74", "orchard_leaf": "40546a", "moss": "4d6270",
        "cloth": "273c6e", "cloth_dark": "14213e", "brass": "e2b866", "flame": "ffd58c",
        "ember": "ff9e48", "warn_ground": "9d7062", "soil": "1c2536", "rune": "5fd4de",
        "water": "0b1a2b", "lava": "1d4658", "ice": "a7c8dd", "ice_light": "dcf0fa",
        "snow": "cedde8", "crystal": "5fd4de", "crystal_dark": "2d6f7f", "star": "d4fbff",
        "bone": "d5d9df", "bone_light": "f1f4f8", "bone_dark": "8f97a5",
        "mushroom": "7aa6b4", "reed": "6c8994", "roof": "263650", "bark": "2b2a35",
    },
    "wild": {
        "earth": "414a44", "verge": "2c3631", "road": "6f6a5e", "paving": "5c5950",
        "stone": "686a64", "stone_light": "939489", "rock": "323836", "rock_light": "515950",
        "deep_stone": "242a28", "dark_stone": "2d3330", "wood": "3e3028", "root": "2e2520",
        "pine": "34433b", "pine_tip": "526550", "orchard_leaf": "5a6b4a", "moss": "5e6b4e",
        "cloth": "8a3b34", "cloth_dark": "4f201d", "brass": "b98d54", "flame": "ffc46a",
        "ember": "e06234", "warn_ground": "a86e4b", "soil": "302f2a", "rune": "7fd4b4",
        "water": "2e5257", "lava": "d9622a", "ice": "a9cdd0", "ice_light": "d9f0f0",
        "snow": "ccdddd", "crystal": "a07fe0", "crystal_dark": "5c4890", "star": "f2e6ff",
        "bone": "e0d6bc", "bone_light": "f5eedb", "bone_dark": "99907c",
        "mushroom": "9a8f5a", "reed": "7d8a55", "roof": "4a3a34", "bark": "352a23",
    },
    "city": {
        "earth": "3f3a3d", "verge": "2b272c", "road": "6f6460", "paving": "6b6060",
        "stone": "7a706c", "stone_light": "a59688", "rock": "363236", "rock_light": "5b5352",
        "deep_stone": "292629", "dark_stone": "312d30", "wood": "48352b", "root": "352922",
        "pine": "2e3e3f", "pine_tip": "4d6159", "orchard_leaf": "5a6c54", "moss": "5d6552",
        "cloth": "a1363c", "cloth_dark": "561e26", "brass": "c89653", "flame": "ffc46a",
        "ember": "e0703a", "warn_ground": "a86e4b", "soil": "332f2e", "rune": "7fd4b4",
        "water": "355a6a", "lava": "d9622a", "ice": "a9cdd0", "ice_light": "d9f0f0",
        "snow": "ccdddd", "crystal": "a07fe0", "crystal_dark": "5c4890", "star": "f7ecff",
        "bone": "e0d6bc", "bone_light": "f5eedb", "bone_dark": "99907c",
        "mushroom": "9a8f5a", "reed": "7d8a55", "roof": "4a3432", "bark": "3d2f27",
    },
}

STYLE_LIGHTING = {
    "crypt": {"background": "0e1419", "ambient_color": "b4ccd8", "ambient_energy": 0.44,
              "sun_color": "cfe1e8", "sun_energy": 0.58, "fill_color": "8fae9c", "fill_energy": 0.22},
    "mire": {"background": "0d1714", "ambient_color": "b0d8c2", "ambient_energy": 0.46,
             "sun_color": "d4e6b6", "sun_energy": 0.58, "fill_color": "86afa0", "fill_energy": 0.24},
    "chasm": {"background": "070c15", "ambient_color": "b4c9dc", "ambient_energy": 0.56,
              "sun_color": "d6e7f4", "sun_energy": 0.8, "fill_color": "6fa9a4", "fill_energy": 0.28},
    "forge": {"background": "120a08", "ambient_color": "d8b29a", "ambient_energy": 0.46,
              "sun_color": "ffd0a0", "sun_energy": 0.72, "fill_color": "c26a45", "fill_energy": 0.26},
    "frost": {"background": "101a26", "ambient_color": "c8e3f7", "ambient_energy": 0.48,
              "sun_color": "e6f4ff", "sun_energy": 0.66, "fill_color": "a3b9db", "fill_energy": 0.26},
    "eclipse": {"background": "050912", "ambient_color": "b3c6e2", "ambient_energy": 0.52,
                "sun_color": "e4edff", "sun_energy": 0.84, "fill_color": "6fa3b8", "fill_energy": 0.30},
    "wild": {"background": "0f1420", "ambient_color": "8fa8cc", "ambient_energy": 0.56,
             "sun_color": "ffd8ae", "sun_energy": 0.92, "fill_color": "7c9ac8", "fill_energy": 0.24,
             "env_saturation": 1.0, "env_contrast": 1.04},
    "city": {"background": "0f1420", "ambient_color": "8fa8cc", "ambient_energy": 0.56,
             "sun_color": "ffd8ae", "sun_energy": 0.92, "fill_color": "7c9ac8", "fill_energy": 0.24,
             "env_saturation": 1.0, "env_contrast": 1.04},
}

# 第一大陆地图套件：地表/结构 PBR 材质与地纹在 production/art/kits/embermoon/kit.json，
# 这里只记录每张地图用哪套套件和哪个分区主题。
CONTINENT_MAP_KIT = {"id": "embermoon", "texture_manifest": "res://generated/map_kits.json"}

MAP_INFO = {
    "embermoon_city": (CITY_ID, "余烬月城 · 永夜圣域", (176, 176), sanctuary.SPAWN, "wild", 416),
    "embermoon_wilds": (WILDS_ID, "余烬边关 · 灰烬野外", (144, 104), (-57, 0), "wild", 2102),
    **{slug: (f"map.{slug}", DUNGEONS["crypt"]["names"][i], (144, 112), (-34, 0), "crypt", 2111 + i)
       for i, slug in enumerate(DUNGEONS["crypt"]["slugs"])},
    **{slug: (f"map.{slug}", DUNGEONS["chasm"]["names"][i], (144, 112), (-34, 0), "chasm", 2121 + i)
       for i, slug in enumerate(DUNGEONS["chasm"]["slugs"])},
    **{slug: (f"map.{slug}", DUNGEONS["forge"]["names"][i], (144, 112), (-34, 0), "forge", 2131 + i)
       for i, slug in enumerate(DUNGEONS["forge"]["slugs"])},
    "frostcrow_keep_1": ("map.frostcrow_keep_1", "霜鸦冰堡 · 一层", (80, 64), (-34, 0), "frost", 2141),
    "frostcrow_keep_2": ("map.frostcrow_keep_2", "霜鸦冰堡 · 二层", (80, 64), (-34, 0), "frost", 2142),
    "frostcrow_keep_3": ("map.frostcrow_keep_3", "霜鸦冰堡 · 公爵王座", (80, 64), (-34, 0), "frost", 2143),
    **{slug: (f"map.{slug}", DUNGEONS["eclipse"]["names"][i], (144, 112), (-34, 0), "eclipse", 2151 + i)
       for i, slug in enumerate(DUNGEONS["eclipse"]["slugs"])},
}

SLUG_THEME = {
    **dict.fromkeys(DUNGEONS["crypt"]["slugs"], "crypt"),
    **dict.fromkeys(DUNGEONS["chasm"]["slugs"], "chasm"),
    **dict.fromkeys(DUNGEONS["forge"]["slugs"], "forge"),
    **dict.fromkeys(DUNGEONS["eclipse"]["slugs"], "eclipse"),
    "frostcrow_keep_1": "frost", "frostcrow_keep_2": "frost", "frostcrow_keep_3": "frost",
}

FIRST_DROP = {
    "embermoon_city": "item.lost_moonspine",
    "embermoon_wilds": "item.cryptbone_blade",
    "crypt": "item.cryptbone_blade", "mire": "item.bogfang_cleaver", "chasm": "item.bogfang_cleaver",
    "forge": "item.cinderpick_maul", "frost": "item.frostfeather_saber",
    "eclipse": "item.voidfang_glaive",
}

XP_TO_NEXT = [60, 100, 150, 210, 280, 360, 450, 560, 680, 820, 980, 1160, 1360, 1580,
              1820, 2080, 2360, 2660, 2980, 3320, 3680, 4060, 4460, 4880, 5320]

PLAYER_COMBAT = {
    "max_hp": 120, "attack_damage": 60, "attack_range_m": 1.8,
    "target_select_range_m": 7.5, "swing_ticks": 18, "impact_ticks": 4, "respawn_ticks": 60,
}

PLAYER_GROWTH = {
    "base_max_hp": 120, "max_hp_per_level": 20, "base_attack": 60, "attack_per_level": 8,
    "max_level": 26, "xp_to_next": XP_TO_NEXT, "pickup_range_m": 1.8, "bag_capacity": inventory_content.BAG_CAPACITY,
    "ownership_ticks": 1200, "drop_lifetime_ticks": 2400, "max_ground_drops": 24, "starter_item": "item.moss_iron_spear",
}

WILD_REWARD_OVERRIDES = {
    "monster.ash_hound": {"xp": 24, "drops": [
        {"item": "item.cryptbone_blade", "weight": 20},
        {"item": "item.gravewarden_axe", "weight": 12}]},
    "monster.barkkin": {"xp": 55, "drops": [
        {"item": "item.cryptbone_blade", "weight": 16},
        {"item": "item.gravewarden_axe", "weight": 24}]},
}


def all_map_records():
    records = {}
    records["embermoon_city"] = map_record(
        CITY_ID, MAP_INFO["embermoon_city"][1], MAP_INFO["embermoon_city"][2], sanctuary.SPAWN, "embermoon_city", city_layout())
    records["embermoon_wilds"] = map_record(
        WILDS_ID, MAP_INFO["embermoon_wilds"][1], (144, 104), (-57, 0), "embermoon_wilds", wild_layout())
    records.update(dungeon_map_records())
    return records


def make_map_style(slug):
    map_id, name, bounds, spawn, biome, seed = MAP_INFO[slug]
    style = {
        "schema_version": 1, "id": f"scene.{slug}", "display_name": name,
        "map_source": f"content/maps/{slug}.json",
        "generator": "production/generators/continent_map.py", "seed": seed,
        "origin": "map_center_xz", "units": "m", "biome": biome,
        "palette": dict(STYLE_PALETTES[biome]),
        "lighting": dict(STYLE_LIGHTING[biome]),
        "kit": {"id": CONTINENT_MAP_KIT["id"], "theme": biome},
        "ground": {"grid_m": 1.0 if biome != "city" else 1.25,
                   "road_falloff_m": 1.2, "paving_tile_m": 2.8 if biome == "city" else 1.8},
        "trees": {"trunk_radius_m": 0.18, "base_height_m": 3.6, "sides": 9},
        "rocks": {"sides": 8},
    }
    if biome == "crypt":
        style["palette"].update(cloth="982838", cloth_dark="54182a", brass="dba353",
                                flame="ffe9a1", ember="ff802a", rune="ffcb65")
        style["lighting"].update(background="080910", ambient_color="c7cdea", ambient_energy=0.6,
                                 sun_color="ffe4c9", sun_energy=0.86, fill_color="939acb")
    if slug == "embermoon_city":
        import json
        style.update(json.loads(Path(sanctuary.__file__).with_name("style.json").read_text(encoding="utf8")))
        style["generator"] = "production/generators/evernight.py"
    return style


def used_monsters(record):
    slugs = set()
    for slot_record in record["layout"]["slots"]:
        for entry in slot_record["roster"]:
            slugs.add(entry["asset"].removeprefix("asset."))
    return sorted(slugs)


def combat_and_growth(maps, rewards):
    combat, growth = {}, {}
    for slug, record in maps.items():
        map_id = record["id"]
        monsters = used_monsters(record)
        safe = record["layout"]["kind"] == "city"
        profile = {
            "schema_version": 1, "id": f"combat.{slug}", "map": map_id, "player": dict(PLAYER_COMBAT),
            "monster_assets": {f"asset.{m}": f"monster.{m}" for m in monsters},
        }
        if safe:
            profile["safe"] = True
        else:
            profile["skills"] = ["skill.flame_wheel"]
        if any(slug in DUNGEONS[theme]["slugs"] for theme in ("crypt", "chasm", "forge", "eclipse")):
            profile["random_spawn"] = True
        combat[slug] = profile
        monster_rewards = {}
        for monster_slug in monsters:
            key = f"monster.{monster_slug}"
            if key in rewards:
                monster_rewards[key] = rewards[key]
        theme = SLUG_THEME.get(slug, "embermoon_wilds" if slug == "embermoon_wilds" else "embermoon_city")
        first_key = FIRST_DROP.get(theme, FIRST_DROP.get(slug, "item.lost_moonspine"))
        player_growth = dict(PLAYER_GROWTH)
        if safe:
            player_growth["supply_kit"] = list(equipment_content.SUPPLY_KIT) + inventory_content.supply_kit()
        growth[slug] = {
            "schema_version": 1, "id": f"growth.{slug}", "map": map_id,
            "player": player_growth, "first_drop": first_key, "monsters": monster_rewards,
            **inventory_content.growth_rules(),
        }
    return combat, growth


def portal_record(pid, map_id, display_name, pos, target_map, target_spawn, min_level, radius=1.8):
    return {
        "schema_version": 1, "id": f"portal.{pid}", "map": map_id, "display_name": display_name,
        "position_xz": list(pos), "radius_m": radius, "target_map": target_map,
        "target_spawn_xz": list(target_spawn), "min_level": min_level,
    }


def all_portals():
    portals = {}
    city = CITY_ID
    wilds = WILDS_ID
    entrances = {name: sanctuary.path(deg)[-1] for name, deg, _ in sanctuary.GATES}
    for pid, name, pos, target, spawn, level in [
        ("city_to_wild", "灰烬野外 · 月烬边关", sanctuary.path(-150)[3], wilds, (-54, 0), 1),
        ("city_to_bonecrypt", "守夜军陵 · 入口", entrances["bonecrypt"], "map.bonecrypt_1", (-32, 1), 3),
        ("city_to_mire", "蚀骨深渊 · 入口", entrances["mire"], "map.drowned_mire_1", (-32, 1), 6),
        ("city_to_forge", "熔脊深坑 · 入口", entrances["forge"], "map.cinder_forge_1", (-32, 1), 10),
        ("city_to_frost", "霜鸦冰堡 · 入口", entrances["frost"], "map.frostcrow_keep_1", (-32, 1), 13),
        ("city_to_abyss", "月蚀圣陵 · 入口", entrances["abyss"], "map.abyssal_moonwell_1", (-32, 1), 16),
    ]:
        portals[pid] = portal_record(pid, city, name, pos, target, spawn, level, 1.7)
    for pid, name, pos, target, spawn, level in [
        ("wild_to_city", "返回余烬月城", (-63, -3), city, sanctuary.RETURN, 1),
        ("wild_to_bonecrypt", "守夜军陵 · 入口", (-29, -7), "map.bonecrypt_1", (-32, 1), 3),
        ("wild_to_mire", "蚀骨深渊 · 入口", (-28, 13), "map.drowned_mire_1", (-32, 1), 6),
        ("wild_to_forge", "熔脊深坑 · 入口", (3, 16), "map.cinder_forge_1", (-32, 1), 10),
        ("wild_to_frost", "霜鸦冰堡 · 入口", (12, -30), "map.frostcrow_keep_1", (-32, 1), 13),
        ("wild_to_abyss", "月蚀圣陵 · 入口", (46, 10), "map.abyssal_moonwell_1", (-32, 1), 16),
    ]:
        portals[pid] = portal_record(pid, wilds, name, pos, target, spawn, level, 1.8)
    for theme, info in DUNGEONS.items():
        slugs = info["slugs"]
        total = len(slugs)
        for index, slug in enumerate(slugs):
            map_id = f"map.{slug}"
            ret_id = f"{slug}_return"
            portals[ret_id] = portal_record(
                ret_id, map_id, "返回余烬月城", (-36, -3), city, sanctuary.RETURN, 1, 1.8)
            if index < total - 1:
                if theme == "crypt":
                    pos = WATCH_EXITS[index]
                elif theme == "chasm":
                    pos = CHASM_EXITS[index]
                elif theme == "forge":
                    pos = FORGE_EXITS[index]
                elif theme == "eclipse":
                    pos = ECLIPSE_EXITS[index]
                else:
                    variant = info["variants"][index]
                    pos = {"A": (33, -22), "B": (33, 22), "C": (32, 20)}[variant]
                next_slug = slugs[index + 1]
                next_id = f"{slug}_next"
                if theme == "crypt":
                    next_level = info["start_level"] + 1
                elif theme in ("chasm", "forge", "eclipse"):
                    next_level = info["start_level"] + 1 + index
                else:
                    next_level = info["start_level"] + index + 1
                portals[next_id] = portal_record(
                    next_id, map_id, info["names"][index + 1], pos,
                    f"map.{next_slug}", (-32, 1), next_level, 1.8)
    return portals


def all_npcs_and_quests():
    npcs = {
        "captain_elowen": {
            "schema_version": 1, "id": "npc.captain_elowen", "display_name": "埃尔文队长",
            "title": "余烬月城守备长", "map": CITY_ID, "asset": "asset.waywatcher",
            "interaction_radius_m": 2.8,
            "quests": [f"quest.embermoon_0{i}_{name}" for i, name in [
                (1, "ash_hunt"), (2, "crypt_captain"), (3, "mire_matron"),
                (4, "forge_tyrant"), (5, "frost_duchess"), (6, "moonlord")]],
        },
        "healer_sera": {
            "schema_version": 1, "id": "npc.healer_sera", "display_name": "治愈者·塞拉",
            "title": "月泉祭司", "map": CITY_ID, "asset": "asset.healer_sera",
            "interaction_radius_m": 2.8,
            "quests": [], "service": "heal",
        },
        "quartermaster_bran": {
            "schema_version": 1, "id": "npc.quartermaster_bran", "display_name": "军需官·布兰",
            "title": "月烬堡军需", "map": CITY_ID, "asset": "asset.quartermaster_bran",
            "interaction_radius_m": 2.8,
            "quests": [], "service": "supply",
        },
        "merchant_ilya": {
            "schema_version": 1, "id": "npc.merchant_ilya", "display_name": "行商·伊莉亚",
            "title": "月井集货商", "map": CITY_ID, "asset": "asset.merchant_ilya",
            "interaction_radius_m": 2.8,
            "quests": [], "service": "trade",
        },
    }
    for name, npc in npcs.items():
        npc.update(sanctuary.station(name))
    quest_specs = [
        ("embermoon_01_ash_hunt", "灰烬林道试炼",
         "灰烬林道的猎犬与树皮妖正逼近边关。清理它们，证明你有踏入余烬边关的资格。",
         [("monster.ash_hound", 5, "猎杀灰烬猎犬"), ("monster.barkkin", 2, "驱逐树皮妖")],
         180, "边关外的猎犬又聚起来了。先拿它们试试你的刀。",
         "林道还没清干净。猎犬五只，树皮妖两只，一只都不能少。",
         "风里有焦土味了。你已经有资格踏出月门。"),
        ("embermoon_02_crypt_captain", "守夜军陵的号令",
         "蚀骸队长在墓窟深处整编亡者。进入守夜军陵，击杀它并清理蚀网蛛。",
         [("monster.crypt_spider", 4, "清理蚀网蛛"), ("monster.bone_captain", 1, "击杀蚀骸队长")],
         420, "墓窟里的骨甲声整夜没停。去把领头的那个带回来。",
         "蚀网蛛还在结网，蚀骸队长也还站着。",
         "骨甲散架的声音真好听。墓窟暂时安静了。"),
        ("embermoon_03_mire_matron", "蚀骨深渊的低语",
         "蚀骨深渊的沼祭司以瘴雾唤醒古蟾。深入裂谷，击杀沼泽祭司与泥沼巨蟾。",
         [("monster.mire_toad", 4, "击杀泥沼巨蟾"), ("monster.mire_priest", 1, "击杀沼泽祭司")],
         1100, "裂谷里的雾又浓起来了，蚀骨深渊的东西醒了。",
         "巨蟾还在跳，沼泽祭司还在念咒。",
         "雾里终于透出微光。蚀骨深渊的祭歌停了。"),
        ("embermoon_04_forge_tyrant", "熔脊深坑的炉火",
         "熔炉监工驱使魔像重启深坑熔炉。进入熔脊深坑，击毁铁铸魔像并击杀监工。",
         [("monster.iron_golem", 4, "击毁铁铸魔像"), ("monster.forge_overseer", 1, "击杀熔炉监工")],
         2400, "地底的炉火又亮起来了。下去看看是谁在添柴。",
         "魔像还在走，监工的锤声还在响。",
         "炉火暗下去了。深坑里只剩铁锈味。"),
        ("embermoon_05_frost_duchess", "霜鸦冰堡的寒冠",
         "霜鸦百夫长封锁了冰堡回廊。突破霜甲卫士，击溃百夫长，为讨伐公爵开路。",
         [("monster.ice_guard", 4, "击败霜甲卫士"), ("monster.frost_centurion", 1, "击杀霜鸦百夫长")],
         4800, "冰堡的寒潮往边关压过来了。先折断霜鸦的军旗。",
         "卫士仍守着回廊，百夫长还没倒下。",
         "霜鸦的军旗落了。王座前的门已经打开。"),
        ("embermoon_06_moonlord", "圣陵尽头的厄里倪斯",
         "深渊月主在月蚀圣陵尽头撕开星蚀裂隙。终结它，让余烬月城重归长夜安宁。",
         [("monster.abyss_moonlord", 1, "讨伐深渊月主")],
         9000, "星蚀裂隙正在圣陵深处扩张。整个第一大陆都在等这一战。",
         "月主还站在祭坛中心。裂隙还没有合上。",
         "星蚀退去了，月泉重新发亮。余烬月城会记住你的名字。"),
    ]
    quests = {}
    for qid, title, summary, objectives, xp, accepted, progress, completed in quest_specs:
        quests[qid] = {
            "schema_version": 1, "id": f"quest.{qid}", "map": CITY_ID,
            "giver_npc": "npc.captain_elowen", "title": title, "summary": summary,
            "objectives": [{"kind": "kill", "monster": monster, "count": count, "label": label}
                           for monster, count, label in objectives],
            "reward": {"xp": xp},
            "dialogue": {"accepted": accepted, "progress": progress, "completed": completed},
        }
    return npcs, quests


def merge_equipment_drops(rewards):
    for monster_id, extras in equipment_content.EQUIPMENT_DROPS.items():
        reward = rewards.get(monster_id)
        if reward is None:
            continue
        existing = {entry["item"] for entry in reward["drops"]}
        total = sum(entry["weight"] for entry in reward["drops"])
        for item_id, weight in extras:
            if item_id in existing:
                continue
            if total + weight > 100:
                raise ValueError(f"{monster_id}: equipment drops exceed 100 total weight")
            reward["drops"].append({"item": item_id, "weight": weight})
            existing.add(item_id)
            total += weight


def build_all():
    creature_specs, creature_textures, creature_registry = creature_assets()
    weapon_specs, weapon_textures, weapon_registry, weapon_items = weapon_assets()
    alpha_spec, alpha_textures, alpha_entry = alpha_hound_asset()
    specs = {**creature_specs, "ash_hound_alpha": alpha_spec, **weapon_specs}
    textures = {**creature_textures, "ash_hound_alpha": alpha_textures, **weapon_textures}
    registry = {**creature_registry, "ash_hound_alpha": alpha_entry, **weapon_registry}
    items = {
        "moss_iron_spear": {"schema_version": 1, "id": "item.moss_iron_spear", "display_name": "苔铁叶矛",
                            "kind": "equipment", "asset": "asset.moss_iron_spear", "slot": "weapon",
                            "rarity": "common", "attack_bonus": 0, "tier": 1, "level_req": 1,
                            "starter": True},
        **weapon_items,
    }
    # Existing legacy items remain in content/items; only new items are emitted here.
    new_items = weapon_items
    monsters = monster_records()
    maps = all_map_records()
    rewards = growth_rewards()
    rewards.update(WILD_REWARD_OVERRIDES)
    merge_equipment_drops(rewards)
    combat, growth = combat_and_growth(maps, rewards)
    styles = {slug: make_map_style(slug) for slug in maps}
    portals = all_portals()
    npcs, quests = all_npcs_and_quests()
    return {
        "asset_specs": specs, "texture_specs": textures, "asset_registry": registry,
        "items": new_items, "monsters": monsters, "maps": maps, "styles": styles,
        "combat": combat, "growth": growth, "portals": portals,
        "npcs": npcs, "quests": quests,
    }
