extends RefCounted

# Visual grammar for warrior skills. The server owns hit geometry and timing;
# this table only maps skill ids to palettes, arc/line styles, sound cues and
# impact weight so every ability reads distinctly without hardcoding play logic
# inside the renderer.

const MODE_ARC := 0
const MODE_LINE := 1
const MODE_BURST := 2
const MODE_AURA := 3

const ARC_SWEEP := 0
const ARC_FLAME := 1
const ARC_HALF_MOON := 2
const ARC_SHADOW := 3

const LINE_PIERCE := 0
const LINE_SKY := 1
const LINE_SUN := 2
const LINE_DASH := 3

const BURST_FIRE := 0
const BURST_WARD := 1

const AURA_FIRE := 0
const AURA_TRANCE := 1

# Every active skill owns a cast-timed clip in the formal character asset.
# Clip durations equal cast_ticks * 0.05 s (30 fps) so playback speed is 1.0.
const ANIMATIONS := {
    "skill.flame_wheel": "skill_flame_wheel",
    "skill.moon_cleave": "skill_moon_cleave",
    "skill.iron_vow": "skill_iron_vow",
    "skill.battle_trance": "skill_battle_trance",
    "skill.half_moon": "skill_half_moon",
    "skill.pierce_thrust": "skill_pierce_thrust",
    "skill.fire_sword": "skill_fire_sword",
    "skill.wild_charge": "skill_wild_charge",
    "skill.sky_cleave": "skill_sky_cleave",
    "skill.sun_chase": "skill_sun_chase",
}

const DEFAULT_VISUAL := {
    "style": ARC_SWEEP,
    "life": 0.32,
    "tint_a": Color("#ffb066"),
    "tint_b": Color("#fff0c8"),
    "accent": Color("#b8451c"),
    "shake": 0.06,
    "sparks": 4,
    "cast_sfx": "",
    "impact_sfx": "",
}

const SKILL_VISUALS := {
    "skill.flame_wheel": {
        "style": ARC_FLAME, "life": 0.46, "impact_sfx": "warrior_flame_wheel",
        "tint_a": Color("#ff8a2a"), "tint_b": Color("#fff0b0"), "accent": Color("#c9310d"),
        "shake": 0.10, "sparks": 6, "burst_radius": 1.15,
    },
    "skill.moon_cleave": {
        "style": ARC_SHADOW, "life": 0.30, "impact_sfx": "warrior_moon_cleave",
        "tint_a": Color("#8f7dff"), "tint_b": Color("#e6dcff"), "accent": Color("#3d2f8f"),
        "shake": 0.05, "sparks": 4, "impact_burst": "shadow",
    },
    "skill.half_moon": {
        "style": ARC_HALF_MOON, "life": 0.56, "impact_sfx": "warrior_half_moon",
        "tint_a": Color("#5cc4ff"), "tint_b": Color("#e8f8ff"), "accent": Color("#1b5c96"),
        "shake": 0.09, "sparks": 7, "burst_radius": 1.25,
    },
    "skill.pierce_thrust": {
        "style": LINE_PIERCE, "life": 0.52, "impact_sfx": "warrior_pierce",
        "tint_a": Color("#6fd0ff"), "tint_b": Color("#f4fcff"), "accent": Color("#1d6dab"),
        "shake": 0.07, "sparks": 5,
    },
    "skill.sky_cleave": {
        "style": LINE_SKY, "life": 0.72, "impact_sfx": "warrior_sky_cleave",
        "tint_a": Color("#ffcc66"), "tint_b": Color("#fffbe6"), "accent": Color("#a85d16"),
        "shake": 0.22, "sparks": 12, "burst_radius": 1.7,
    },
    "skill.sun_chase": {
        "style": LINE_SUN, "life": 0.86, "impact_sfx": "warrior_sun_chase",
        "tint_a": Color("#ff7f24"), "tint_b": Color("#ffe9a0"), "accent": Color("#9e2206"),
        "shake": 0.18, "sparks": 10, "burst_radius": 1.5,
    },
    "skill.wild_charge": {
        "style": LINE_DASH, "life": 0.78, "cast_sfx": "warrior_charge",
        "tint_a": Color("#ff9448"), "tint_b": Color("#fff0c4"), "accent": Color("#5e2812"),
        "shake": 0.16, "sparks": 8, "burst_radius": 1.5,
    },
    "skill.fire_sword": {
        "life": 0.42, "tint_a": Color("#ff7a1a"), "tint_b": Color("#ffe08a"), "accent": Color("#8e2008"),
        "sparks": 6, "burst_radius": 1.1,
    },
    "skill.battle_trance": {
        "life": 0.5, "tint_a": Color("#ff7a4a"), "tint_b": Color("#ffd98a"), "accent": Color("#7d2412"),
        "sparks": 8, "burst_radius": 1.45,
    },
    "skill.iron_vow": {
        "life": 0.5, "tint_a": Color("#ffd27a"), "tint_b": Color("#fff6dc"), "accent": Color("#8c6a2a"),
        "sparks": 6, "burst_radius": 1.35,
    },
    "skill.slaughter_sword": {
        "style": ARC_SWEEP, "life": 0.24, "proc_sfx": "warrior_slaughter",
        "tint_a": Color("#ffb066"), "tint_b": Color("#fff0c8"), "accent": Color("#b8451c"),
        "shake": 0.05, "sparks": 4,
    },
}


static func visual(skill_id: String) -> Dictionary:
    var merged := DEFAULT_VISUAL.duplicate()
    if SKILL_VISUALS.has(skill_id) and SKILL_VISUALS[skill_id] is Dictionary:
        for key: Variant in (SKILL_VISUALS[skill_id] as Dictionary).keys():
            merged[key] = (SKILL_VISUALS[skill_id] as Dictionary)[key]
    return merged


static func burst_params(visual_def: Dictionary, style: int, radius: float, life: float) -> Dictionary:
    return {
        "mode": MODE_BURST, "style": style, "life": life, "radius": radius,
        "tint_a": visual_def.get("tint_a", Color("#ffb066")),
        "tint_b": visual_def.get("tint_b", Color("#fff0c8")),
        "accent": visual_def.get("accent", Color("#b8451c")),
        "inner_ratio": 0.2,
    }


static func animation_for(skill_id: String) -> String:
    if ANIMATIONS.has(skill_id):
        return String(ANIMATIONS[skill_id])
    return "attack"
