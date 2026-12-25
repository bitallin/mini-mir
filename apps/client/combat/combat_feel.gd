extends RefCounted

# Pure tuning tables for warrior action feedback. The server remains the source
# of truth for range, timing and damage; these tables only choose how strongly
# the deterministic client staging (weapon trail, hit-stop, camera kick,
# afterimages, impact flash and audio panning) renders each confirmed action.

const WEAPON_HEAVY_KEYS := ["great", "cleaver", "maul", "club", "axe", "hammer", "reaper", "scythe", "warblade", "moonscythe"]
const WEAPON_LIGHT_KEYS := ["sword", "saber", "blade", "fang", "talon", "moonspine"]
const WEAPON_POLEARM_KEYS := ["spear", "glaive"]

const WEAPON_PROFILES := {
    "standard": {
        "label": "长剑", "trail_half_angle": 1.16, "trail_range": 1.95, "trail_life": 0.26,
        "trail_tilt": 0.22, "trail_width": 0.52, "trail_flip": 0.0,
        "tint_a": Color("#ffb066"), "tint_b": Color("#fff3d2"), "accent": Color("#b8451c"),
        "shake": 0.05, "hitstop": 0.036, "sparks": 1, "recoil": 1.0, "zoom": 0.03,
    },
    "light": {
        "label": "轻刃", "trail_half_angle": 0.98, "trail_range": 1.68, "trail_life": 0.20,
        "trail_tilt": -0.16, "trail_width": 0.44, "trail_flip": 1.0,
        "tint_a": Color("#b9dcff"), "tint_b": Color("#ffffff"), "accent": Color("#4d7fb5"),
        "shake": 0.036, "hitstop": 0.030, "sparks": 1, "recoil": 0.9, "zoom": 0.025,
    },
    "heavy": {
        "label": "重兵", "trail_half_angle": 1.34, "trail_range": 2.30, "trail_life": 0.33,
        "trail_tilt": 0.30, "trail_width": 0.64, "trail_flip": 0.0,
        "tint_a": Color("#ffd27a"), "tint_b": Color("#fff9e6"), "accent": Color("#a85d16"),
        "shake": 0.085, "hitstop": 0.050, "sparks": 3, "recoil": 1.2, "zoom": 0.045,
    },
    "polearm": {
        "label": "长兵", "trail_half_angle": 0.58, "trail_range": 2.36, "trail_life": 0.22,
        "trail_tilt": 0.10, "trail_width": 0.40, "trail_flip": 0.0,
        "tint_a": Color("#9fe3f5"), "tint_b": Color("#f2fdff"), "accent": Color("#277a9c"),
        "shake": 0.055, "hitstop": 0.038, "sparks": 2, "recoil": 1.05, "zoom": 0.035,
    },
}

const SKILL_FEEL := {
    "skill.flame_wheel": {"trail": "arc", "delay": 0.78, "hitstop": 0.048, "ghosts": 0, "flash": 1.0},
    "skill.moon_cleave": {"trail": "arc", "delay": 0.78, "hitstop": 0.036, "ghosts": 0, "flash": 0.9},
    "skill.half_moon": {"trail": "arc", "delay": 0.72, "hitstop": 0.060, "ghosts": 1, "flash": 1.1},
    "skill.pierce_thrust": {"trail": "line", "delay": 0.76, "hitstop": 0.044, "ghosts": 0, "flash": 1.0},
    "skill.fire_sword": {"trail": "arc", "delay": 0.70, "hitstop": 0.032, "ghosts": 0, "flash": 0.9},
    "skill.wild_charge": {"trail": "line", "delay": 0.10, "hitstop": 0.064, "ghosts": 2, "flash": 1.1},
    "skill.sky_cleave": {"trail": "line", "delay": 0.72, "hitstop": 0.078, "ghosts": 1, "flash": 1.25},
    "skill.sun_chase": {"trail": "line", "delay": 0.74, "hitstop": 0.070, "ghosts": 1, "flash": 1.15},
    "skill.iron_vow": {"trail": "", "delay": 0.0, "hitstop": 0.0, "ghosts": 0, "flash": 0.0},
    "skill.battle_trance": {"trail": "", "delay": 0.0, "hitstop": 0.0, "ghosts": 0, "flash": 0.0},
}
const DEFAULT_SKILL_FEEL := {"trail": "", "delay": 0.0, "hitstop": 0.0, "ghosts": 0, "flash": 0.0}

const SKILL_TRAIL_COLORS := {
    "skill.flame_wheel": [Color("#ff9a3c"), Color("#fff2c4"), Color("#b93b12")],
    "skill.moon_cleave": [Color("#b7a6ff"), Color("#f4efff"), Color("#4a3ba5")],
    "skill.half_moon": [Color("#6fd2ff"), Color("#f2fbff"), Color("#1f6c9f")],
    "skill.pierce_thrust": [Color("#8fe6ff"), Color("#ffffff"), Color("#247dab")],
    "skill.fire_sword": [Color("#ff7a24"), Color("#ffe6a4"), Color("#9c2c0c")],
    "skill.wild_charge": [Color("#ff9448"), Color("#fff0c8"), Color("#6a2c12")],
    "skill.sky_cleave": [Color("#ffd166"), Color("#fffbe8"), Color("#a85d16")],
    "skill.sun_chase": [Color("#ff7c26"), Color("#ffe9a8"), Color("#9e2508")],
}

const SKILL_TRAIL_GEOMETRY := {
    "skill.flame_wheel": {"range": 2.55, "half_angle": 1.34, "life": 0.40, "width": 0.58, "tilt": 0.26},
    "skill.moon_cleave": {"range": 2.15, "half_angle": 1.16, "life": 0.28, "width": 0.50, "tilt": -0.18},
    "skill.half_moon": {"range": 2.36, "half_angle": 2.02, "life": 0.48, "width": 0.62, "tilt": 0.20},
    "skill.pierce_thrust": {"range": 3.28, "half_angle": 0.18, "life": 0.42, "width": 0.42, "tilt": 0.0},
    "skill.fire_sword": {"range": 1.75, "half_angle": 0.92, "life": 0.34, "width": 0.48, "tilt": 0.30},
    "skill.wild_charge": {"range": 3.24, "half_angle": 0.16, "life": 0.46, "width": 0.50, "tilt": 0.0},
    "skill.sky_cleave": {"range": 3.30, "half_angle": 0.26, "life": 0.60, "width": 0.72, "tilt": 0.0},
    "skill.sun_chase": {"range": 5.05, "half_angle": 0.24, "life": 0.62, "width": 0.70, "tilt": 0.0},
}

const COMBO_ACTIONS := ["attack_combo_a", "attack_combo_b", "attack_combo_c"]


static func weapon_family(asset_id: String) -> String:
    var key := asset_id.to_lower()
    for token in WEAPON_POLEARM_KEYS:
        if key.contains(token):
            return "polearm"
    for token in WEAPON_HEAVY_KEYS:
        if key.contains(token):
            return "heavy"
    for token in WEAPON_LIGHT_KEYS:
        if key.contains(token):
            return "light"
    return "standard"


static func weapon_profile(asset_id: String) -> Dictionary:
    var family := weapon_family(asset_id)
    var profile: Dictionary = WEAPON_PROFILES.get(family, WEAPON_PROFILES["standard"]).duplicate()
    profile["family"] = family
    return profile


static func skill_feel(skill_id: String) -> Dictionary:
    var merged := DEFAULT_SKILL_FEEL.duplicate()
    if SKILL_FEEL.has(skill_id):
        for key: Variant in (SKILL_FEEL[skill_id] as Dictionary).keys():
            merged[key] = (SKILL_FEEL[skill_id] as Dictionary)[key]
    return merged


static func combo_action(step: int) -> String:
    return COMBO_ACTIONS[posmod(step, COMBO_ACTIONS.size())]


static func combo_is_finisher(step: int) -> bool:
    return posmod(step, COMBO_ACTIONS.size()) == COMBO_ACTIONS.size() - 1


# Hit feedback scale for a confirmed hit. `finisher` marks the third combo cut.
static func hit_feedback(skill_id: String, crit: bool, finisher: bool, weapon: Dictionary) -> Dictionary:
    var skill := skill_feel(skill_id)
    var stop := float(weapon.get("hitstop", 0.036))
    if not skill_id.is_empty():
        stop = float(skill.get("hitstop", stop))
    elif finisher:
        stop += 0.022
    if crit:
        stop += 0.018
    return {
        "hitstop": clampf(stop, 0.02, 0.11),
        "shake": float(weapon.get("shake", 0.05)) + (0.05 if crit else 0.0) + (0.04 if finisher else 0.0),
        "recoil": float(weapon.get("recoil", 1.0)) * (1.25 if crit else 1.0) * (1.15 if finisher else 1.0),
        "zoom": float(weapon.get("zoom", 0.03)) * (1.6 if crit else 1.0) * (1.25 if finisher else 1.0),
        "sparks": int(weapon.get("sparks", 1)) + (1 if crit else 0) + (1 if finisher else 0),
        "flash": float(skill.get("flash", 0.85)) * (1.35 if crit else 1.0) * (1.2 if finisher else 1.0),
    }
