"""Deterministic definitions for the inventory system.

Owns the non-equipment item catalogue (materials, consumables, special items),
currencies, bag expansion, salvage yields, enhancement costs and equipment set
bonuses. Runtime JSON and SVG icons are written by generate_inventory_content.py
and merged into growth profiles by continent_content.py / build_maps.py.
"""

KINDS = ("equipment", "consumable", "material", "special")

NEW_ITEMS = {
    "ember_dust": {
        "schema_version": 1, "id": "item.ember_dust", "display_name": "余烬尘",
        "kind": "material", "rarity": "common", "stack_max": 999,
    },
    "moon_shard": {
        "schema_version": 1, "id": "item.moon_shard", "display_name": "月银碎片",
        "kind": "material", "rarity": "rare", "stack_max": 999,
    },
    "health_potion": {
        "schema_version": 1, "id": "item.health_potion", "display_name": "烬月药剂",
        "kind": "consumable", "rarity": "common", "stack_max": 99,
        "use": {"heal_hp": 60},
    },
    "greater_potion": {
        "schema_version": 1, "id": "item.greater_potion", "display_name": "强效烬月药剂",
        "kind": "consumable", "rarity": "rare", "stack_max": 99,
        "use": {"heal_pct": 40},
    },
    "night_tome": {
        "schema_version": 1, "id": "item.night_tome", "display_name": "守夜札记",
        "kind": "special", "rarity": "rare", "stack_max": 20,
        "use": {"xp": 120},
    },
}

CURRENCIES = [
    {"id": "gold", "display_name": "金币", "icon": "coin_gold"},
    {"id": "moon_essence", "display_name": "月华", "icon": "coin_moon"},
]

BAG_CAPACITY = 200
BAG_EXPAND = {
    "step": 20,
    "max_capacity": 300,
    "costs": [
        {"gold": 40}, {"gold": 100}, {"gold": 220}, {"gold": 460}, {"gold": 900},
    ],
}

SALVAGE = {
    "common": {
        "gold": 12, "tier_gold": 4, "currencies": {},
        "items": [{"item": "item.ember_dust", "count": 1, "tier_count": 1}],
    },
    "rare": {
        "gold": 25, "tier_gold": 10, "currencies": {"moon_essence": 1},
        "items": [
            {"item": "item.ember_dust", "count": 3, "tier_count": 1},
            {"item": "item.moon_shard", "count": 1},
        ],
    },
    "epic": {
        "gold": 80, "tier_gold": 30, "currencies": {"moon_essence": 4},
        "items": [
            {"item": "item.ember_dust", "count": 6, "tier_count": 2},
            {"item": "item.moon_shard", "count": 3, "tier_count": 1},
        ],
    },
}

ENHANCE = {
    "cap_by_tier": [5, 6, 8, 9, 10, 11, 12, 13, 14, 15],
    "percent_per_level": 8,
    "min_gain": 1,
    "costs": [
        {"gold": 60, "items": [{"item": "item.ember_dust", "count": 2}]},
        {"gold": 110, "items": [{"item": "item.ember_dust", "count": 3}]},
        {"gold": 180, "items": [{"item": "item.ember_dust", "count": 4}, {"item": "item.moon_shard", "count": 1}]},
        {"gold": 280, "items": [{"item": "item.ember_dust", "count": 6}, {"item": "item.moon_shard", "count": 1}]},
        {"gold": 420, "items": [{"item": "item.ember_dust", "count": 8}, {"item": "item.moon_shard", "count": 2}],
         "currencies": {"moon_essence": 1}},
        {"gold": 600, "items": [{"item": "item.ember_dust", "count": 10}, {"item": "item.moon_shard", "count": 2}],
         "currencies": {"moon_essence": 1}},
        {"gold": 820, "items": [{"item": "item.ember_dust", "count": 12}, {"item": "item.moon_shard", "count": 3}],
         "currencies": {"moon_essence": 2}},
        {"gold": 1080, "items": [{"item": "item.ember_dust", "count": 15}, {"item": "item.moon_shard", "count": 3}],
         "currencies": {"moon_essence": 3}},
        {"gold": 1400, "items": [{"item": "item.ember_dust", "count": 18}, {"item": "item.moon_shard", "count": 4}],
         "currencies": {"moon_essence": 4}},
        {"gold": 1800, "items": [{"item": "item.ember_dust", "count": 22}, {"item": "item.moon_shard", "count": 5}],
         "currencies": {"moon_essence": 5}},
        {"gold": 2300, "items": [{"item": "item.ember_dust", "count": 26}, {"item": "item.moon_shard", "count": 6}],
         "currencies": {"moon_essence": 6}},
        {"gold": 2900, "items": [{"item": "item.ember_dust", "count": 30}, {"item": "item.moon_shard", "count": 8}],
         "currencies": {"moon_essence": 8}},
        {"gold": 3600, "items": [{"item": "item.ember_dust", "count": 36}, {"item": "item.moon_shard", "count": 10}],
         "currencies": {"moon_essence": 10}},
        {"gold": 4400, "items": [{"item": "item.ember_dust", "count": 42}, {"item": "item.moon_shard", "count": 12}],
         "currencies": {"moon_essence": 12}},
        {"gold": 5400, "items": [{"item": "item.ember_dust", "count": 50}, {"item": "item.moon_shard", "count": 15}],
         "currencies": {"moon_essence": 15}},
    ],
}

# Tier growth curves for equipment affixes: multiplier in percent per tier (T1..T10).
AFFIX_GROWTH = {
    "flat": [100, 122, 149, 182, 222, 271, 330, 402, 490, 598],
    "percent": [100, 115, 132, 152, 175, 201, 232, 267, 307, 350],
    "rate": [100, 108, 117, 126, 136, 147, 159, 171, 184, 200],
}

SETS = {
    "set.ashhide": {
        "display_name": "烬皮行者",
        "bonuses": [
            {"pieces": 2, "bonuses": {"max_hp": 15}},
            {"pieces": 4, "bonuses": {"damage_reduction": 2}},
            {"pieces": 6, "bonuses": {"poise": 5}},
        ],
    },
    "set.emberforge": {
        "display_name": "余烬锻军",
        "bonuses": [
            {"pieces": 2, "bonuses": {"fire_damage": 6}},
            {"pieces": 4, "bonuses": {"break_power": 6}},
            {"pieces": 6, "effect": "ember_echo", "effect_params": {"moonlight_gain_percent": 20}},
        ],
    },
    "set.moonward": {
        "display_name": "月卫誓约",
        "bonuses": [
            {"pieces": 2, "bonuses": {"moonlight_max": 15}},
            {"pieces": 4, "bonuses": {"poise": 8}},
            {"pieces": 6, "effect": "moon_resonance", "effect_params": {"refund_percent": 20}},
        ],
    },
}

SET_ASSIGNMENTS = {
    "set.ashhide": [
        "ashhide_vest", "ashhide_helm", "ashhide_boots", "ashhide_belt",
        "ashhide_bracer", "ashbead_amulet", "ashcopper_ring",
    ],
    "set.emberforge": [
        "emberforged_plate", "emberforged_helm", "emberforged_boots",
        "emberforged_bracer", "emberforged_medal", "embertear_pendant",
        "embersignet_ring",
    ],
    "set.moonward": [
        "moonward_cuirass", "moonward_helm", "moonward_boots",
        "moonward_bracer", "moonoath_ring", "moonward_medal",
    ],
}

# Appended to the Quartermaster Bran one-time supply kit (after the 10 gear pieces).
SUPPLY_EXTRAS = [
    "item.health_potion", "item.health_potion", "item.health_potion",
    "item.greater_potion",
    "item.ember_dust", "item.ember_dust",
    "item.night_tome",
]

SET_BY_ITEM = {
    f"item.{slug}": set_id for set_id, slugs in SET_ASSIGNMENTS.items() for slug in slugs
}


def growth_rules():
    """Rules merged into every growth profile (client and server views)."""
    return {
        "currencies": [dict(entry) for entry in CURRENCIES],
        "bag_expand": {**BAG_EXPAND, "costs": [dict(cost) for cost in BAG_EXPAND["costs"]]},
        "salvage": {
            rarity: {
                "gold": rule["gold"], "tier_gold": rule["tier_gold"],
                "currencies": dict(rule.get("currencies", {})),
                "items": [dict(item) for item in rule["items"]],
            }
            for rarity, rule in SALVAGE.items()
        },
        "enhance": {
            "cap_by_tier": list(ENHANCE["cap_by_tier"]),
            "percent_per_level": ENHANCE["percent_per_level"],
            "min_gain": ENHANCE["min_gain"],
            "costs": [
                {"gold": cost["gold"], "items": [dict(item) for item in cost["items"]],
                 **({"currencies": dict(cost["currencies"])} if cost.get("currencies") else {})}
                for cost in ENHANCE["costs"]
            ],
        },
        "affix_growth": {curve: list(values) for curve, values in AFFIX_GROWTH.items()},
        "sets": {
            set_id: {"display_name": rule["display_name"],
                     "bonuses": [
                         {key: (dict(value) if isinstance(value, dict) else value)
                          for key, value in bonus.items()}
                         for bonus in rule["bonuses"]
                     ]}
            for set_id, rule in SETS.items()
        },
    }


def supply_kit():
    return list(SUPPLY_EXTRAS)


def item_records():
    return {slug: dict(record) for slug, record in NEW_ITEMS.items()}


def build_all():
    return {
        "items": item_records(),
        "rules": growth_rules(),
        "supply_extras": supply_kit(),
    }
