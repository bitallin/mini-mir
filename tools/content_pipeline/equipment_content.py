"""Deterministic definitions for the base equipment system.

Produces original character-space gear asset specs, texture specs, registry
entries, item definitions, affix definitions and drop-table additions. All
runtime files are written by generate_equipment_content.py from these tables.
"""

import inventory_content

ORM_RANGES = {
    "metal": ([0.30, 0.48], [0.05, 0.16], [0.82, 1.0]),
    "leather": ([0.58, 0.82], [0.0, 0.04], [0.82, 1.0]),
    "cloth": ([0.76, 0.95], [0.0, 0.0], [0.84, 1.0]),
    "crystal": ([0.18, 0.40], [0.05, 0.18], [0.86, 1.0]),
}

PALETTES = {
    "ash": {
        "base": "6b5a48", "base_dark": "3b3028", "base_light": "9a8468",
        "trim": "b89a62", "glow": "e6a85c", "leather": "3a2a22", "deep": "171310",
    },
    "ember": {
        "base": "6f737b", "base_dark": "383b42", "base_light": "a8adb8",
        "trim": "d39a4e", "glow": "ff8a3c", "leather": "3a2922", "deep": "17120f",
    },
    "moon": {
        "base": "7b86a8", "base_dark": "3d4560", "base_light": "c3cde6",
        "trim": "d6c38a", "glow": "b48cff", "leather": "2d2a45", "deep": "121324",
    },
}

ARMOR_GEOMETRY = {
    "chest_half_width_m": 0.235, "chest_half_depth_m": 0.158,
    "waist_half_width_m": 0.185, "waist_half_depth_m": 0.132,
    "bottom_z_m": 0.92, "top_z_m": 1.40, "shoulder_pad_m": 0.072, "trim_width_m": 0.032,
}
HELM_GEOMETRY = {
    "head_radius_x_m": 0.148, "head_radius_y_m": 0.158,
    "bottom_z_m": 1.50, "top_z_m": 1.76, "crest_height_m": 0.105,
}
BOOTS_GEOMETRY = {"spread_m": 0.135, "boot_height_m": 0.18, "shaft_top_m": 0.34, "radius_m": 0.088}
BELT_GEOMETRY = {"waist_half_width_m": 0.20, "waist_half_depth_m": 0.152, "height_m": 0.07, "buckle_m": 0.055}
AMULET_GEOMETRY = {"neck_radius_m": 0.125, "pendant_z_m": 1.25, "pendant_size_m": 0.052}
BRACER_GEOMETRY = {"arm_x_m": 0.31, "arm_y_m": 0.055, "center_z_m": 1.00, "radius_m": 0.062, "height_m": 0.15}
RING_GEOMETRY = {"hand_x_m": -0.33, "hand_y_m": 0.06, "hand_z_m": 0.91, "radius_m": 0.048, "gem_m": 0.026}
MEDAL_GEOMETRY = {"center_y_m": 0.185, "center_z_m": 1.25, "size_m": 0.062}

GEAR_ASSETS = [
    # slug, display_name, slot, style, seed, region, materials, patterns, geometry, notes
    ("gear_ash_vest", "烬皮胸甲", "armor", "vest", 501, "ash",
     ["GearAshCloth", "GearAshTrim"], ("cloth", "leather"), ARMOR_GEOMETRY, "普通衣服样板"),
    ("gear_ember_plate", "余烬锻甲", "armor", "plate", 502, "ember",
     ["GearEmberMetal", "GearEmberCloth"], ("metal", "cloth"), ARMOR_GEOMETRY, "稀有衣服样板"),
    ("gear_moon_plate", "月卫胸甲", "armor", "cuirass", 503, "moon",
     ["GearMoonMetal", "GearMoonCloth"], ("metal", "cloth"), ARMOR_GEOMETRY, "史诗衣服样板"),
    ("gear_ash_helm", "烬皮盔", "helmet", "helm", 504, "ash",
     ["GearAshLeather", "GearAshTrim"], ("leather", "metal"), HELM_GEOMETRY, "普通头盔样板"),
    ("gear_ember_helm", "余烬锻盔", "helmet", "greathelm", 505, "ember",
     ["GearEmberMetal", "GearEmberTrim"], ("metal", "metal"), HELM_GEOMETRY, "稀有头盔样板"),
    ("gear_ash_boots", "烬皮靴", "boots", "boots", 506, "ash",
     ["GearAshLeather", "GearAshTrim"], ("leather", "metal"), BOOTS_GEOMETRY, "普通靴子样板"),
    ("gear_ember_boots", "余烬战靴", "boots", "greaves", 507, "ember",
     ["GearEmberMetal", "GearEmberCloth"], ("metal", "cloth"), BOOTS_GEOMETRY, "稀有靴子样板"),
    ("gear_ash_belt", "烬皮腰带", "belt", "belt", 508, "ash",
     ["GearAshLeather", "GearAshTrim"], ("leather", "metal"), BELT_GEOMETRY, "普通腰带样板"),
    ("gear_ash_amulet", "烬珠项链", "necklace", "amulet", 509, "ash",
     ["GearAshTrim", "GearAshGem"], ("metal", "crystal"), AMULET_GEOMETRY, "普通项链样板"),
    ("gear_ash_bracer", "烬皮护腕", "bracelet", "bracer", 510, "ash",
     ["GearAshLeather", "GearAshTrim"], ("leather", "metal"), BRACER_GEOMETRY, "普通手镯样板"),
    ("gear_ash_ring", "烬铜指环", "ring", "ring", 511, "ash",
     ["GearAshTrim", "GearAshGem"], ("metal", "crystal"), RING_GEOMETRY, "普通戒指样板"),
    ("gear_ember_ring", "余烬徽戒", "ring", "signet", 512, "ember",
     ["GearEmberMetal", "GearEmberGlow"], ("metal", "crystal"), RING_GEOMETRY, "稀有戒指样板"),
    ("gear_moon_ring", "月誓戒", "ring", "signet", 513, "moon",
     ["GearMoonMetal", "GearMoonGlow"], ("metal", "crystal"), RING_GEOMETRY, "史诗戒指样板"),
    ("gear_ember_medal", "余烬军功章", "medal", "medal", 514, "ember",
     ["GearEmberMetal", "GearEmberGlow"], ("metal", "crystal"), MEDAL_GEOMETRY, "稀有勋章样板"),
    ("gear_moon_medal", "月卫勋章", "medal", "medal", 515, "moon",
     ["GearMoonMetal", "GearMoonGlow"], ("metal", "crystal"), MEDAL_GEOMETRY, "史诗勋章样板"),
]

AFFIXES = {
    "keen": {"display_name": "锋锐", "stat": "attack", "min": 2, "max": 6,
             "slots": ["weapon", "ring", "necklace", "bracelet", "medal"], "weight": 30},
    "butcher": {"display_name": "屠戮", "stat": "attack", "min": 4, "max": 9,
                "slots": ["weapon", "ring", "medal"], "weight": 18},
    "stalwart": {"display_name": "坚固", "stat": "defense", "min": 2, "max": 6,
                 "slots": ["armor", "helmet", "belt", "boots", "bracelet", "ring"], "weight": 30},
    "bulwark": {"display_name": "壁垒", "stat": "defense", "min": 4, "max": 10,
                "slots": ["armor", "helmet", "belt", "boots"], "weight": 18},
    "vital": {"display_name": "活力", "stat": "max_hp", "min": 8, "max": 24,
              "slots": ["armor", "helmet", "belt", "boots", "necklace", "ring", "bracelet", "medal"], "weight": 30},
    "tempered": {"display_name": "淬体", "stat": "max_hp", "min": 16, "max": 40,
                 "slots": ["armor", "helmet", "belt"], "weight": 16},
    "precise": {"display_name": "精准", "stat": "attack", "min": 1, "max": 4,
                "slots": ["necklace", "bracelet", "ring", "medal"], "weight": 24},
    "guardian": {"display_name": "护佑", "stat": "defense", "min": 1, "max": 4,
                 "slots": ["necklace", "bracelet", "ring", "medal"], "weight": 24},
}

# slug, display_name, asset slug, slot, rarity, attack, defense, hp, tier, level_req, affix pool
ITEM_ROWS = [
    ("ashhide_vest", "烬皮胸甲", "gear_ash_vest", "armor", "common", 0, 4, 12, 1, 1, []),
    ("emberforged_plate", "余烬锻甲", "gear_ember_plate", "armor", "rare", 0, 9, 24, 2, 4,
     ["stalwart", "vital", "bulwark"]),
    ("moonward_cuirass", "月卫胸甲", "gear_moon_plate", "armor", "epic", 0, 16, 48, 3, 10,
     ["bulwark", "tempered", "stalwart", "vital"]),
    ("ashhide_helm", "烬皮盔", "gear_ash_helm", "helmet", "common", 0, 2, 8, 1, 1, []),
    ("emberforged_helm", "余烬锻盔", "gear_ember_helm", "helmet", "rare", 0, 6, 16, 2, 4,
     ["stalwart", "vital", "bulwark"]),
    ("ashhide_boots", "烬皮靴", "gear_ash_boots", "boots", "common", 0, 2, 4, 1, 1, []),
    ("emberforged_boots", "余烬战靴", "gear_ember_boots", "boots", "rare", 0, 5, 12, 2, 4,
     ["stalwart", "vital"]),
    ("ashhide_belt", "烬皮腰带", "gear_ash_belt", "belt", "common", 0, 2, 8, 1, 1, []),
    ("ashbead_amulet", "烬珠项链", "gear_ash_amulet", "necklace", "common", 2, 1, 0, 1, 1, []),
    ("embertear_pendant", "余烬泪坠", "gear_ash_amulet", "necklace", "rare", 4, 2, 8, 2, 4,
     ["keen", "precise", "guardian", "vital"]),
    ("ashhide_bracer", "烬皮护腕", "gear_ash_bracer", "bracelet", "common", 1, 1, 0, 1, 1, []),
    ("emberforged_bracer", "余烬护腕", "gear_ash_bracer", "bracelet", "rare", 3, 2, 0, 2, 1,
     ["keen", "stalwart", "precise", "guardian"]),
    ("ashcopper_ring", "烬铜指环", "gear_ash_ring", "ring", "common", 2, 0, 0, 1, 1, []),
    ("embersignet_ring", "余烬徽戒", "gear_ember_ring", "ring", "rare", 4, 1, 0, 2, 4,
     ["keen", "butcher", "stalwart", "vital"]),
    ("moonoath_ring", "月誓戒", "gear_moon_ring", "ring", "epic", 7, 3, 12, 3, 10,
     ["butcher", "keen", "vital", "guardian"]),
    ("emberforged_medal", "余烬军功章", "gear_ember_medal", "medal", "rare", 3, 3, 0, 1, 2,
     ["keen", "guardian", "precise"]),
    ("moonward_medal", "月卫勋章", "gear_moon_medal", "medal", "epic", 6, 6, 16, 3, 12,
     ["keen", "precise", "vital", "guardian"]),
]

SUPPLY_KIT = [
    "item.ashhide_vest", "item.ashhide_helm", "item.ashhide_boots", "item.ashhide_belt",
    "item.ashbead_amulet", "item.ashhide_bracer", "item.emberforged_bracer",
    "item.ashcopper_ring", "item.ashcopper_ring", "item.emberforged_medal",
]

# Extra drops merged into First Continent monster rewards (weights stay within 100).
EQUIPMENT_DROPS = {
    "monster.ash_hound": [("item.ashhide_vest", 6), ("item.ashhide_boots", 6)],
    "monster.barkkin": [("item.ashhide_helm", 8), ("item.ashhide_belt", 8)],
    "monster.bone_guard": [("item.ashbead_amulet", 8), ("item.ashhide_bracer", 8)],
    "monster.crypt_spider": [("item.ashhide_vest", 6), ("item.ashcopper_ring", 6)],
    "monster.bone_captain": [("item.emberforged_bracer", 10), ("item.moonward_medal", 10)],
    "monster.mire_toad": [("item.ashhide_belt", 8), ("item.ashhide_boots", 8)],
    "monster.mire_vine": [("item.ashhide_helm", 8), ("item.ashbead_amulet", 8)],
    "monster.mire_priest": [("item.emberforged_plate", 10), ("item.embertear_pendant", 6)],
    "monster.magma_imp": [("item.ashhide_vest", 6), ("item.ashcopper_ring", 6)],
    "monster.iron_golem": [("item.emberforged_boots", 8), ("item.embersignet_ring", 6)],
    "monster.forge_overseer": [("item.emberforged_helm", 10)],
    "monster.ice_guard": [("item.ashhide_belt", 8), ("item.emberforged_bracer", 8)],
    "monster.frost_centurion": [("item.emberforged_plate", 10), ("item.emberforged_helm", 8)],
    "monster.void_crawler": [("item.ashhide_vest", 6), ("item.emberforged_boots", 6)],
    "monster.star_acolyte": [("item.embertear_pendant", 8), ("item.embersignet_ring", 8)],
    "monster.moon_priest": [("item.moonward_cuirass", 8), ("item.moonoath_ring", 6)],
}


def provenance():
    return {
        "author": "Mini Legend", "license": "internal-original",
        "usage": "Mini Legend runtime, previews and production review",
        "restrictions": "Generated from the checked-in specification; no external art, textures or third-party models",
        "external_sources": [],
    }


def texture_spec(asset_id, slug, materials, patterns, seed, size=256):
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


def gear_assets():
    specs, textures, registry = {}, {}, {}
    for (slug, name, slot, style, seed, region, materials, patterns, geometry, note) in GEAR_ASSETS:
        asset_id = f"asset.{slug}"
        specs[slug] = {
            "id": asset_id, "display_name": name, "category": "gear", "version": 1, "seed": seed,
            "purpose": "equipment_base_gear", "generator": "gear",
            "rights": "Internal original geometry generated from this specification",
            "units": "m", "origin": "character_space", "attachment_socket": "character_space",
            "slot": slot, "style": style, "materials": list(materials),
            "palette": dict(PALETTES[region]), "geometry": dict(geometry),
            "budget": {"triangles": 1500, "materials": 2, "bytes": 460000,
                       "texture_max_px": 256, "lod1_max_ratio": 0.82},
            "lod": {"decimate_ratio": 0.65},
        }
        textures[slug] = texture_spec(asset_id, slug, materials, patterns, seed)
        registry[slug] = {
            "schema_version": 1, "id": asset_id, "display_name": name, "category": "gear",
            "version": 1, "generator": "production/generators/gear.py",
            "source": f"production/art/assets/{slug}.json",
            "texture_spec": f"production/art/textures/{slug}.json",
            "model": f"{slug}.glb", "manifest": f"{slug}.json",
            "origin": "character_space", "units": "m",
            "provenance": provenance(),
            "review": {"status": "pending", "reviewer": None, "date": None,
                       "notes": f"基础装备外显：{note}（{slot}/{style}）；待美术评审"},
            "preview": "docs/reports/phase-2/assets/equipment-gear.png",
            "import": {"format": "glb", "y_up": True, "fps": 30, "generate_lods": True},
        }
    return specs, textures, registry


def item_records():
    items = {}
    for (slug, name, asset_slug, slot, rarity, attack, defense, hp, tier, level_req, affixes) in ITEM_ROWS:
        record = {
            "schema_version": 1, "id": f"item.{slug}", "display_name": name,
            "kind": "equipment",
            "asset": f"asset.{asset_slug}", "slot": slot, "rarity": rarity,
            "attack_bonus": attack, "defense_bonus": defense, "max_hp_bonus": hp,
            "tier": tier, "level_req": level_req, "starter": False,
        }
        if affixes:
            record["affix_pool"] = [f"affix.{affix}" for affix in affixes]
        set_id = inventory_content.SET_BY_ITEM.get(record["id"])
        if set_id:
            record["set_id"] = set_id
        items[slug] = record
    return items


def affix_records():
    records = {}
    for slug, rule in AFFIXES.items():
        records[slug] = {"schema_version": 1, "id": f"affix.{slug}", **rule}
    return records


def build_all():
    specs, textures, registry = gear_assets()
    return {
        "asset_specs": specs, "texture_specs": textures, "asset_registry": registry,
        "items": item_records(), "affixes": affix_records(),
    }
