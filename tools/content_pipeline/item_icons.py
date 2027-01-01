"""Deterministic original SVG item icons for the inventory system.

Every icon is generated from vector primitives defined in this file. No external
art, fonts or traced assets are used. The same generator writes icons for the
equipment families, new consumables/materials, currencies and UI badges.
"""

from __future__ import annotations

PALETTES = {
    "ash": {"base": "6b5a48", "light": "a8916f", "dark": "3b3028", "mid": "544437",
            "trim": "c2a36b", "glow": "f0b264", "gem": "f0b264", "wood": "4a3426"},
    "ember": {"base": "6f737b", "light": "aeb4c0", "dark": "383b42", "mid": "51555d",
              "trim": "d39a4e", "glow": "ff8a3c", "gem": "ff8a3c", "wood": "493021"},
    "moon": {"base": "7b86a8", "light": "c7d1e8", "dark": "3d4560", "mid": "59627f",
             "trim": "d6c38a", "glow": "b48cff", "gem": "b48cff", "wood": "3a3558"},
    "steel": {"base": "8b929b", "light": "cdd4dc", "dark": "4a5058", "mid": "697078",
              "trim": "b79a66", "glow": "e9c27c", "gem": "7fd4ff", "wood": "4c3524"},
    "steel_blue": {"base": "7d8aa6", "light": "cbd6ee", "dark": "3d4659", "mid": "5b667f",
                   "trim": "c8b27a", "glow": "9fd8ff", "gem": "9fd8ff", "wood": "3d3a45"},
    "crypt": {"base": "aeb9be", "light": "edf7fa", "dark": "46525c", "mid": "75838c",
              "trim": "7fd4b4", "glow": "67e0c2", "gem": "67e0c2", "wood": "3b2a24"},
    "mire": {"base": "93aa7b", "light": "d8eabb", "dark": "3f4b2f", "mid": "667a52",
             "trim": "baa55b", "glow": "b8e06a", "gem": "b8e06a", "wood": "3c2b1e"},
    "forge": {"base": "9ba1a8", "light": "f0eadf", "dark": "40444a", "mid": "6a6f77",
              "trim": "d18b3f", "glow": "ff7a2a", "gem": "ff7a2a", "wood": "493021"},
    "frost": {"base": "93b5cb", "light": "e6f8ff", "dark": "3b5265", "mid": "62839a",
              "trim": "b9d6ea", "glow": "9fe6ff", "gem": "9fe6ff", "wood": "44342c"},
    "abyss": {"base": "a597c9", "light": "eee4ff", "dark": "453c62", "mid": "6d608f",
              "trim": "c9a85d", "glow": "e05cff", "gem": "e05cff", "wood": "332b43"},
    "potion_red": {"base": "a8323a", "light": "f27a63", "dark": "4d161c", "mid": "7c252c",
                   "trim": "d9b26a", "glow": "ff7a5c", "gem": "ff8f7a", "wood": "6b4a2f"},
    "potion_gold": {"base": "b8862f", "light": "ffe28a", "dark": "57401a", "mid": "8c6324",
                    "trim": "f3cd7c", "glow": "ffd36a", "gem": "fff0b0", "wood": "6f4c2e"},
}

SHAPES = {
    "moss_iron_spear": ("spine", "steel"),
    "lost_moonspine": ("spine", "steel_blue"),
    "crown_moonspine": ("spine", "moon"),
    "cryptbone_blade": ("sabre", "crypt"),
    "gravewarden_axe": ("waraxe", "crypt"),
    "kaz_fangblade": ("glaive", "crypt"),
    "morgen_moonscythe": ("scythe", "crypt"),
    "bogfang_cleaver": ("waraxe", "mire"),
    "lily_reaper": ("scythe", "mire"),
    "bogmaw_greatclub": ("maul", "mire"),
    "serla_tidescepter": ("staff", "mire"),
    "cinderpick_maul": ("maul", "forge"),
    "emberbrand_sword": ("greatsword", "forge"),
    "magma_heart_axe": ("waraxe", "forge"),
    "karon_forgehammer": ("maul", "forge"),
    "frostfeather_saber": ("sabre", "frost"),
    "glacier_greatsword": ("greatsword", "frost"),
    "frostroc_talon": ("glaive", "frost"),
    "yselin_frostscythe": ("scythe", "frost"),
    "voidfang_glaive": ("glaive", "abyss"),
    "eclipse_warblade": ("sabre", "abyss"),
    "eclipse_shardblade": ("greatsword", "abyss"),
    "erinys_moonblade": ("greatsword", "abyss"),
    "ashhide_vest": ("vest", "ash"),
    "emberforged_plate": ("plate", "ember"),
    "moonward_cuirass": ("cuirass", "moon"),
    "moonward_helm": ("helm_steel", "moon"),
    "moonward_boots": ("boots_steel", "moon"),
    "moonward_bracer": ("bracer_steel", "moon"),
    "ashhide_helm": ("helm_leather", "ash"),
    "emberforged_helm": ("helm_steel", "ember"),
    "ashhide_boots": ("boots_leather", "ash"),
    "emberforged_boots": ("boots_steel", "ember"),
    "ashhide_belt": ("belt", "ash"),
    "ashbead_amulet": ("amulet_round", "ash"),
    "embertear_pendant": ("amulet_tear", "ember"),
    "ashhide_bracer": ("bracer_leather", "ash"),
    "emberforged_bracer": ("bracer_steel", "ember"),
    "ashcopper_ring": ("ring_plain", "ash"),
    "embersignet_ring": ("ring_signet", "ember"),
    "moonoath_ring": ("ring_moon", "moon"),
    "emberforged_medal": ("medal_sun", "ember"),
    "moonward_medal": ("medal_moon", "moon"),
    "dusk_moonblade": ("greatsword", "moon"),
    "still_night_crown": ("helm_steel", "moon"),
    "frost_vow": ("amulet_tear", "frost"),
    "vigil_seal": ("ring_moon", "moon"),
    "dawn_sigil": ("medal_moon", "moon"),
    "moonstride_boots": ("boots_steel", "moon"),
    # First-continent boss exclusives live in continent growth data rather than
    # the legacy per-item directory. Their drop cards should show the actual
    # slot and realm palette instead of falling back to a generic sword glyph.
    "exclusive_marrow": ("medal_moon", "crypt"),
    "exclusive_fen": ("amulet_tear", "mire"),
    "exclusive_crucible": ("ring_moon", "forge"),
    "exclusive_rime": ("bracer_steel", "frost"),
    "exclusive_umbra": ("sabre", "abyss"),
    "ember_dust": ("dust", "ember"),
    "moon_shard": ("shard", "moon"),
    "health_potion": ("potion", "potion_red"),
    "greater_potion": ("potion", "potion_gold"),
    "night_tome": ("tome", "moon"),
}

OUTLINE = "140f12"
UI_ICONS = ("badge_lock", "badge_unlock", "badge_upgrade", "badge_salvage",
            "badge_sort", "badge_new", "badge_expand", "badge_filter", "coin_gold", "coin_moon")
EXTRA_ITEM_ICONS = ("exclusive_marrow", "exclusive_fen", "exclusive_crucible",
                    "exclusive_rime", "exclusive_umbra")


def _c(p):
    return "#" + p


def _attrs(fill="none", stroke=OUTLINE, width=5, extra=""):
    base = f'fill="{fill}" stroke="{stroke}" stroke-width="{width}" stroke-linejoin="round" stroke-linecap="round"'
    return base + (" " + extra if extra else "")


def _poly(points, fill, stroke=OUTLINE, width=5):
    pts = " ".join(f"{x:.1f},{y:.1f}" for x, y in points)
    return f'<polygon points="{pts}" {_attrs(fill, stroke, width)}/>'


def _path(d, fill="none", stroke=OUTLINE, width=5):
    return f'<path d="{d}" {_attrs(fill, stroke, width)}/>'


def _line(x1, y1, x2, y2, stroke, width=3, cap="round"):
    return f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="{stroke}" stroke-width="{width}" stroke-linecap="{cap}"/>'


def _circle(cx, cy, r, fill, stroke=OUTLINE, width=5):
    return f'<circle cx="{cx:.1f}" cy="{cy:.1f}" r="{r:.1f}" {_attrs(fill, stroke, width)}/>'


def _ellipse(cx, cy, rx, ry, fill, stroke=OUTLINE, width=5):
    return f'<ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="{rx:.1f}" ry="{ry:.1f}" {_attrs(fill, stroke, width)}/>'


def _defs(pal):
    return (
        "<defs>"
        f'<linearGradient id="m" x1="0" y1="0" x2="1" y2="1">'
        f'<stop offset="0" stop-color="{_c(pal["light"])}"/>'
        f'<stop offset="0.45" stop-color="{_c(pal["base"])}"/>'
        f'<stop offset="1" stop-color="{_c(pal["dark"])}"/></linearGradient>'
        f'<linearGradient id="l" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0" stop-color="{_c(pal["light"])}"/>'
        f'<stop offset="1" stop-color="{_c(pal["dark"])}"/></linearGradient>'
        f'<radialGradient id="g" cx="0.5" cy="0.5" r="0.5">'
        f'<stop offset="0" stop-color="{_c(pal["glow"])}" stop-opacity="0.85"/>'
        f'<stop offset="1" stop-color="{_c(pal["glow"])}" stop-opacity="0"/></radialGradient>'
        "</defs>"
    )


def _glow(cx, cy, r):
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="url(#g)"/>'


def _spine(pal, rare):
    """Moon-spine spear: jagged crescent blade on a dark shaft."""
    out = [_glow(84, 44, 38)]
    out.append(_line(24, 106, 74, 40, _c(pal["dark"]), 11))
    out.append(_line(24, 106, 74, 40, _c(pal["wood"]), 7))
    out.append(_poly([(18, 112), (30, 100), (36, 108), (26, 118)], _c(pal["trim"])))
    out.append(_line(64, 54, 82, 34, _c(pal["base"]), 10))
    out.append(_poly([(72, 44), (90, 12), (96, 28), (106, 34), (80, 58), (70, 60)], "url(#m)"))
    out.append(_poly([(80, 46), (90, 20), (92, 32), (100, 35), (82, 52)], _c(pal["light"]), "none", 0))
    out.append(_poly([(76, 50), (62, 62), (70, 66), (86, 55)], _c(pal["base"])))
    out.append(_line(80, 48, 94, 30, _c(pal["glow"]), 2.5))
    out.append(_poly([(54, 66), (68, 58), (72, 66), (60, 76)], _c(pal["trim"])))
    if rare:
        out.append(_circle(88, 34, 4, _c(pal["gem"]), OUTLINE, 2))
    return out


def _sabre(pal, rare):
    out = [_glow(88, 38, 36)]
    out.append(_poly([(16, 104), (24, 112), (38, 102), (30, 96)], _c(pal["trim"])))
    out.append(_line(22, 108, 46, 80, _c(pal["dark"]), 12))
    out.append(_line(22, 108, 46, 80, _c(pal["wood"]), 7))
    out.append(_path("M44,84 C58,44 82,22 112,14 C100,34 88,52 76,70 C68,82 58,90 50,90 Z",
                     "url(#m)"))
    out.append(_path("M54,76 C66,46 84,28 104,20 C94,36 82,52 72,66 Z", _c(pal["light"]), "none", 0))
    out.append(_line(56, 72, 98, 22, _c(pal["glow"]), 2.2))
    out.append(_poly([(36, 78), (54, 90), (60, 80), (44, 70)], _c(pal["trim"])))
    if rare:
        out.append(_circle(50, 80, 4, _c(pal["gem"]), OUTLINE, 2))
    return out


def _greatsword(pal, rare):
    out = [_glow(68, 52, 44)]
    out.append(_line(52, 100, 64, 86, _c(pal["dark"]), 13))
    out.append(_line(52, 100, 64, 86, _c(pal["wood"]), 8))
    out.append(_poly([(42, 96), (60, 110), (68, 102), (50, 88)], _c(pal["trim"])))
    out.append(_poly([(24, 98), (48, 74), (70, 52), (92, 22), (108, 12), (98, 30), (76, 62), (54, 86), (34, 108)],
                     "url(#m)"))
    out.append(_poly([(30, 96), (52, 74), (74, 50), (96, 22), (90, 32), (70, 58), (50, 82), (34, 102)],
                     _c(pal["light"]), "none", 0))
    out.append(_line(44, 88, 92, 26, _c(pal["dark"]), 2.2))
    out.append(_line(48, 90, 96, 28, _c(pal["glow"]), 2.0))
    out.append(_poly([(36, 78), (52, 94), (60, 86), (44, 70)], _c(pal["trim"])))
    if rare:
        out.append(_circle(48, 82, 4.5, _c(pal["gem"]), OUTLINE, 2))
    return out


def _waraxe(pal, rare):
    out = [_glow(82, 48, 38)]
    out.append(_line(32, 108, 82, 26, _c(pal["dark"]), 12))
    out.append(_line(32, 108, 82, 26, _c(pal["wood"]), 7))
    out.append(_path("M74,18 C98,22 110,44 104,68 C92,58 84,48 76,36 Z", "url(#m)"))
    out.append(_path("M82,30 C94,36 100,48 100,60 C92,52 86,44 80,36 Z", _c(pal["light"]), "none", 0))
    out.append(_path("M66,40 C50,44 42,58 44,74 C54,68 62,58 66,50 Z", _c(pal["base"])))
    out.append(_line(84, 22, 101, 62, _c(pal["glow"]), 2.2))
    out.append(_poly([(68, 34), (80, 28), (84, 42), (70, 46)], _c(pal["trim"])))
    if rare:
        out.append(_circle(76, 38, 4, _c(pal["gem"]), OUTLINE, 2))
    return out


def _scythe(pal, rare):
    out = [_glow(82, 42, 40)]
    out.append(_line(30, 110, 70, 22, _c(pal["dark"]), 12))
    out.append(_line(30, 110, 70, 22, _c(pal["wood"]), 7))
    out.append(_path("M68,20 C86,6 110,10 116,32 C104,22 90,20 78,28 Z", "url(#m)"))
    out.append(_path("M74,22 C90,13 104,16 112,27 C100,20 88,20 78,26 Z", _c(pal["light"]), "none", 0))
    out.append(_line(74, 22, 110, 28, _c(pal["glow"]), 2.4))
    out.append(_poly([(42, 84), (58, 80), (62, 92), (44, 94)], _c(pal["trim"])))
    out.append(_poly([(28, 106), (40, 104), (38, 118), (24, 116)], _c(pal["trim"])))
    if rare:
        out.append(_circle(66, 26, 4, _c(pal["gem"]), OUTLINE, 2))
    return out


def _glaive(pal, rare):
    out = [_glow(82, 42, 38)]
    out.append(_line(30, 112, 68, 28, _c(pal["dark"]), 11))
    out.append(_line(30, 112, 68, 28, _c(pal["wood"]), 7))
    out.append(_poly([(62, 34), (76, 12), (92, 8), (90, 30), (104, 42), (84, 46), (72, 58)], "url(#m)"))
    out.append(_poly([(72, 32), (82, 16), (88, 14), (86, 30), (96, 38), (82, 41), (74, 48)], _c(pal["light"]), "none", 0))
    out.append(_line(70, 40, 98, 38, _c(pal["glow"]), 2.2))
    out.append(_poly([(54, 56), (72, 44), (78, 54), (64, 68)], _c(pal["trim"])))
    out.append(_poly([(68, 24), (82, 26), (76, 36), (66, 34)], _c(pal["trim"])))
    if rare:
        out.append(_circle(72, 30, 4, _c(pal["gem"]), OUTLINE, 2))
    return out


def _maul(pal, rare):
    out = [_glow(76, 44, 38)]
    out.append(_line(28, 112, 72, 36, _c(pal["dark"]), 13))
    out.append(_line(28, 112, 72, 36, _c(pal["wood"]), 8))
    out.append(_poly([(54, 18), (88, 10), (104, 34), (90, 60), (58, 56), (44, 34)], "url(#m)"))
    out.append(_poly([(60, 24), (84, 18), (94, 34), (86, 52), (62, 48), (52, 34)], _c(pal["light"]), "none", 0))
    out.append(_path("M46,30 L36,24 L48,22 Z", _c(pal["trim"]), OUTLINE, 3))
    out.append(_path("M102,44 L114,44 L106,54 Z", _c(pal["trim"]), OUTLINE, 3))
    out.append(_line(60, 34, 92, 34, _c(pal["glow"]), 2.4))
    out.append(_poly([(66, 40), (84, 40), (80, 50), (70, 50)], _c(pal["trim"])))
    if rare:
        out.append(_circle(75, 45, 3.5, _c(pal["gem"]), OUTLINE, 2))
    return out


def _staff(pal, rare):
    out = [_glow(78, 34, 40)]
    out.append(_line(30, 114, 72, 28, _c(pal["dark"]), 12))
    out.append(_line(30, 114, 72, 28, _c(pal["wood"]), 7))
    out.append(_line(46, 88, 58, 82, _c(pal["trim"]), 5))
    out.append(_line(38, 72, 50, 66, _c(pal["trim"]), 4))
    out.append(_path("M58,26 C58,8 78,6 86,16 C92,24 88,36 78,42 C70,46 62,42 60,36 C70,38 78,34 80,26 C82,18 74,14 68,18 C64,22 64,28 62,32 Z",
                     _c(pal["trim"])))
    out.append(_circle(76, 26, 11, _c(pal["gem"])))
    out.append(_circle(72, 22, 3.5, _c(pal["light"]), "none", 0))
    out.append(_poly([(64, 38), (80, 40), (76, 52), (68, 50)], _c(pal["base"])))
    return out


def _vest(pal, rare):
    out = [_glow(64, 66, 48)]
    # shoulders and torso leather cuirass
    out.append(_path("M40,28 L56,22 L64,32 L72,22 L88,28 L98,52 L86,58 L84,98 L44,98 L42,58 L30,52 Z",
                     _c(pal["base"])))
    out.append(_path("M44,34 L58,28 L64,38 L70,28 L84,34 L90,50 L82,54 L80,90 L48,90 L46,54 L38,50 Z",
                     _c(pal["light"]), "none", 0))
    out.append(_path("M64,38 L64,94", "none", _c(pal["dark"]), 4))
    out.append(_line(50, 56, 78, 56, _c(pal["trim"]), 5))
    out.append(_line(50, 74, 78, 74, _c(pal["trim"]), 5))
    out.append(_poly([(36, 28), (52, 20), (58, 34), (42, 42)], _c(pal["mid"])))
    out.append(_poly([(92, 28), (76, 20), (70, 34), (86, 42)], _c(pal["mid"])))
    out.append(_poly([(54, 64), (74, 64), (74, 78), (54, 78)], _c(pal["trim"]), OUTLINE, 3))
    out.append(_circle(64, 71, 4, _c(pal["gem"]), OUTLINE, 2))
    # neckline
    out.append(_path("M56,22 C58,34 70,34 72,22", "none", _c(pal["dark"]), 5))
    return out


def _plate(pal, rare):
    out = [_glow(64, 64, 50)]
    out.append(_path("M38,26 L54,16 L64,28 L74,16 L90,26 L100,50 L88,58 L86,100 L42,100 L40,58 L28,50 Z",
                     "url(#m)"))
    out.append(_poly([(48, 34), (64, 28), (80, 34), (86, 52), (76, 60), (52, 60), (42, 52)], _c(pal["light"]), "none", 0))
    out.append(_poly([(46, 62), (82, 62), (80, 92), (48, 92)], _c(pal["mid"])))
    out.append(_line(64, 34, 64, 96, _c(pal["dark"]), 3.5))
    out.append(_poly([(46, 66), (60, 70), (60, 80), (46, 78)], _c(pal["base"]), OUTLINE, 2.5))
    out.append(_poly([(82, 66), (68, 70), (68, 80), (82, 78)], _c(pal["base"]), OUTLINE, 2.5))
    out.append(_poly([(56, 84), (72, 84), (68, 96), (60, 96)], _c(pal["trim"]), OUTLINE, 3))
    out.append(_circle(64, 90, 4.2, _c(pal["gem"]), OUTLINE, 2))
    out.append(_poly([(30, 42), (44, 28), (50, 42), (38, 52)], _c(pal["trim"])))
    out.append(_poly([(98, 42), (84, 28), (78, 42), (90, 52)], _c(pal["trim"])))
    out.append(_line(46, 54, 82, 54, _c(pal["glow"]), 2.4))
    return out


def _cuirass(pal, rare):
    out = [_glow(64, 62, 50)]
    out.append(_path("M36,28 L52,18 L64,30 L76,18 L92,28 L102,52 L88,60 L86,102 L42,102 L40,60 L26,52 Z",
                     "url(#m)"))
    out.append(_poly([(48, 34), (64, 26), (80, 34), (88, 54), (76, 64), (52, 64), (40, 54)], _c(pal["light"]), "none", 0))
    out.append(_poly([(48, 66), (80, 66), (78, 94), (50, 94)], _c(pal["dark"])))
    out.append(_path("M52,88 C54,74 60,68 64,64 C68,68 74,74 76,88 C70,82 58,82 52,88 Z", _c(pal["trim"]), OUTLINE, 2.5))
    out.append(_circle(64, 78, 5.5, _c(pal["gem"]), OUTLINE, 2))
    out.append(_poly([(28, 44), (42, 30), (48, 44), (36, 54)], _c(pal["trim"])))
    out.append(_poly([(100, 44), (86, 30), (80, 44), (92, 54)], _c(pal["trim"])))
    out.append(_line(46, 58, 82, 58, _c(pal["glow"]), 2.6))
    out.append(_line(46, 98, 82, 98, _c(pal["trim"]), 3))
    return out


def _helm_leather(pal, rare):
    out = [_glow(64, 58, 44)]
    out.append(_path("M32,74 C28,40 44,20 64,20 C84,20 100,40 96,74 C88,84 40,84 32,74 Z", _c(pal["base"])))
    out.append(_path("M40,62 C38,42 50,30 64,30 C74,30 82,36 86,48 C76,42 62,42 52,52 C48,58 46,62 40,62 Z",
                     _c(pal["light"]), "none", 0))
    out.append(_path("M36,70 C46,78 82,78 92,70 L90,84 C80,92 48,92 38,84 Z", _c(pal["mid"])))
    out.append(_line(36, 70, 92, 70, _c(pal["trim"]), 5))
    out.append(_path("M64,22 C66,14 72,12 78,14", "none", _c(pal["trim"]), 5))
    out.append(_poly([(58, 38), (70, 38), (70, 60), (58, 60)], _c(pal["dark"]), OUTLINE, 3))
    out.append(_circle(56, 58, 4, _c(pal["gem"]), OUTLINE, 2))
    out.append(_circle(72, 58, 4, _c(pal["gem"]), OUTLINE, 2))
    return out


def _helm_steel(pal, rare):
    out = [_glow(64, 56, 46)]
    out.append(_path("M32,78 C28,44 42,18 64,18 C86,18 100,44 96,78 L88,92 L40,92 Z", "url(#m)"))
    out.append(_path("M42,42 C46,28 56,24 64,24 C76,24 84,32 88,44 C76,36 52,36 42,42 Z", _c(pal["light"]), "none", 0))
    out.append(_poly([(40, 58), (88, 58), (86, 70), (42, 70)], _c(pal["dark"])))
    out.append(_line(48, 64, 80, 64, _c(pal["glow"]), 3.5))
    out.append(_poly([(62, 18), (66, 18), (69, 44), (59, 44)], _c(pal["trim"]), OUTLINE, 3))
    out.append(_line(64, 70, 64, 90, _c(pal["trim"]), 4))
    out.append(_line(44, 82, 84, 82, _c(pal["trim"]), 3.5))
    out.append(_poly([(34, 58), (42, 58), (42, 68), (34, 66)], _c(pal["trim"]), OUTLINE, 2.5))
    out.append(_poly([(94, 58), (86, 58), (86, 68), (94, 66)], _c(pal["trim"]), OUTLINE, 2.5))
    return out


def _boots_leather(pal, rare):
    out = [_glow(64, 76, 42)]
    out.append(_path("M40,22 L64,22 L64,64 C64,72 72,76 84,78 C96,80 102,86 100,96 L34,96 C30,78 36,52 40,22 Z",
                     _c(pal["base"])))
    out.append(_path("M46,26 L58,26 L58,62 C58,72 70,80 88,82 C90,86 88,88 84,88 L42,88 C40,72 44,46 46,26 Z",
                     _c(pal["light"]), "none", 0))
    out.append(_poly([(38, 22), (66, 22), (66, 34), (38, 34)], _c(pal["mid"])))
    out.append(_line(38, 34, 66, 34, _c(pal["trim"]), 4))
    out.append(_line(38, 44, 61, 44, _c(pal["trim"]), 3.5))
    out.append(_path("M32,92 L102,92 C102,98 98,100 92,100 L38,100 C34,100 32,96 32,92 Z", _c(pal["dark"])))
    out.append(_poly([(50, 56), (58, 54), (60, 66), (52, 68)], _c(pal["trim"]), OUTLINE, 2.5))
    return out


def _boots_steel(pal, rare):
    out = [_glow(64, 74, 44)]
    out.append(_path("M36,20 L62,20 L62,60 C62,70 72,76 86,78 C98,80 104,86 102,98 L32,98 C28,78 32,46 36,20 Z",
                     "url(#m)"))
    out.append(_path("M42,26 L56,26 L56,58 C56,72 70,82 90,84 L88,90 L40,90 C38,72 40,48 42,26 Z",
                     _c(pal["light"]), "none", 0))
    out.append(_poly([(36, 40), (62, 40), (62, 50), (36, 50)], _c(pal["trim"]), OUTLINE, 3))
    out.append(_poly([(34, 66), (62, 66), (62, 76), (34, 76)], _c(pal["mid"]), OUTLINE, 3))
    out.append(_line(64, 60, 64, 92, _c(pal["dark"]), 3))
    out.append(_path("M30,92 L104,92 C104,100 98,102 92,102 L38,102 C34,102 30,98 30,92 Z", _c(pal["dark"])))
    out.append(_circle(48, 80, 4, _c(pal["gem"]), OUTLINE, 2))
    return out


def _belt(pal, rare):
    out = [_glow(64, 64, 42)]
    out.append(_path("M18,52 C34,42 94,42 110,52 L108,78 C92,86 36,86 20,78 Z", _c(pal["base"])))
    out.append(_path("M24,56 C40,48 88,48 104,56 L102,64 C86,58 42,58 26,64 Z", _c(pal["light"]), "none", 0))
    out.append(_poly([(50, 46), (78, 46), (82, 84), (46, 84)], _c(pal["trim"]), OUTLINE, 4))
    out.append(_poly([(56, 54), (72, 54), (74, 76), (54, 76)], _c(pal["dark"]), OUTLINE, 3))
    out.append(_circle(64, 65, 5, _c(pal["gem"]), OUTLINE, 2))
    out.append(_line(30, 74, 46, 74, _c(pal["trim"]), 3))
    out.append(_line(82, 74, 98, 74, _c(pal["trim"]), 3))
    out.append(_poly([(96, 78), (106, 78), (104, 104), (92, 100)], _c(pal["mid"])))
    return out


def _amulet_round(pal, rare):
    out = [_glow(64, 74, 42)]
    out.append(_path("M30,20 C38,48 52,58 64,58 C76,58 90,48 98,20", "none", _c(pal["trim"]), 5))
    out.append(_path("M30,20 C38,48 52,58 64,58 C76,58 90,48 98,20", "none", _c(pal["light"]), 2))
    out.append(_poly([(56, 52), (72, 52), (70, 64), (58, 64)], _c(pal["trim"]), OUTLINE, 3))
    out.append(_circle(64, 78, 22, _c(pal["dark"])))
    out.append(_circle(64, 78, 22, _c(pal["base"]), OUTLINE, 5))
    out.append(_circle(64, 78, 16, _c(pal["gem"]), OUTLINE, 3))
    out.append(_circle(58, 71, 5, _c(pal["light"]), "none", 0))
    out.append(_circle(74, 84, 3, _c(pal["light"]), "none", 0))
    return out


def _amulet_tear(pal, rare):
    out = [_glow(64, 78, 44)]
    out.append(_path("M26,18 C36,46 50,54 64,54 C78,54 92,46 102,18", "none", _c(pal["trim"]), 5))
    out.append(_path("M26,18 C36,46 50,54 64,54 C78,54 92,46 102,18", "none", _c(pal["light"]), 2))
    out.append(_poly([(56, 50), (72, 50), (70, 62), (58, 62)], _c(pal["trim"]), OUTLINE, 3))
    out.append(_path("M64,58 C80,74 86,88 80,98 C74,108 54,108 48,98 C42,88 48,74 64,58 Z", "url(#m)"))
    out.append(_path("M64,68 C73,79 76,89 72,96 C68,101 60,101 56,96 C52,89 55,79 64,68 Z", _c(pal["gem"]), "none", 0))
    out.append(_path("M56,84 C58,78 62,74 64,72", "none", _c(pal["light"]), 2.5))
    out.append(_circle(64, 104, 4, _c(pal["trim"]), OUTLINE, 2.5))
    return out


def _bracer_leather(pal, rare):
    out = [_glow(64, 64, 42)]
    out.append(_poly([(38, 22), (82, 16), (94, 100), (46, 108)], _c(pal["base"])))
    out.append(_poly([(46, 28), (76, 24), (86, 92), (54, 98)], _c(pal["light"]), "none", 0))
    out.append(_poly([(36, 34), (86, 28), (88, 42), (38, 48)], _c(pal["mid"]), OUTLINE, 3))
    out.append(_poly([(44, 82), (90, 76), (92, 90), (46, 96)], _c(pal["mid"]), OUTLINE, 3))
    out.append(_line(42, 58, 84, 52, _c(pal["trim"]), 4))
    out.append(_line(46, 68, 88, 62, _c(pal["trim"]), 3))
    out.append(_poly([(56, 50), (72, 48), (74, 62), (58, 64)], _c(pal["trim"]), OUTLINE, 3))
    out.append(_circle(65, 56, 4, _c(pal["gem"]), OUTLINE, 2))
    return out


def _bracer_steel(pal, rare):
    out = [_glow(64, 64, 44)]
    out.append(_poly([(36, 20), (82, 14), (96, 102), (48, 110)], "url(#m)"))
    out.append(_poly([(44, 26), (76, 22), (86, 94), (54, 100)], _c(pal["light"]), "none", 0))
    out.append(_poly([(34, 30), (86, 24), (88, 40), (36, 46)], _c(pal["trim"]), OUTLINE, 3))
    out.append(_poly([(46, 86), (94, 80), (96, 96), (48, 102)], _c(pal["trim"]), OUTLINE, 3))
    out.append(_line(66, 24, 76, 96, _c(pal["dark"]), 3))
    out.append(_poly([(54, 54), (74, 51), (76, 68), (56, 70)], _c(pal["base"]), OUTLINE, 3))
    out.append(_line(58, 62, 72, 60, _c(pal["glow"]), 3))
    out.append(_circle(65, 61, 3.6, _c(pal["gem"]), OUTLINE, 2))
    return out


def _ring_plain(pal, rare):
    out = [_glow(64, 70, 42)]
    out.append(_circle(64, 72, 34, "none", OUTLINE, 14))
    out.append(_circle(64, 72, 34, "none", _c(pal["base"]), 8))
    out.append(_path("M36,62 C44,44 66,36 88,42", "none", _c(pal["light"]), 3.5))
    out.append(_poly([(52, 30), (76, 30), (82, 46), (64, 56), (46, 46)], _c(pal["trim"]), OUTLINE, 4))
    out.append(_poly([(58, 34), (70, 34), (74, 44), (64, 50), (54, 44)], _c(pal["gem"]), OUTLINE, 2.5))
    out.append(_circle(61, 38, 2.5, _c(pal["light"]), "none", 0))
    return out


def _ring_signet(pal, rare):
    out = [_glow(64, 70, 44)]
    out.append(_circle(64, 76, 32, "none", OUTLINE, 16))
    out.append(_circle(64, 76, 32, "none", _c(pal["base"]), 10))
    out.append(_path("M36,68 C42,50 62,42 88,44", "none", _c(pal["light"]), 3.5))
    out.append(_poly([(44, 24), (84, 24), (90, 44), (64, 58), (38, 44)], "url(#m)"))
    out.append(_poly([(52, 30), (76, 30), (80, 42), (64, 50), (48, 42)], _c(pal["dark"]), OUTLINE, 2.5))
    out.append(_path("M58,36 L66,30 L66,44 L74,38", "none", _c(pal["glow"]), 3.5))
    out.append(_circle(64, 40, 3, _c(pal["gem"]), OUTLINE, 2))
    return out


def _ring_moon(pal, rare):
    out = [_glow(64, 68, 48)]
    out.append(_circle(64, 76, 32, "none", OUTLINE, 15))
    out.append(_circle(64, 76, 32, "none", _c(pal["base"]), 9))
    out.append(_path("M36,68 C42,50 62,42 88,44", "none", _c(pal["light"]), 3.5))
    out.append(_poly([(46, 22), (82, 22), (90, 44), (64, 58), (38, 44)], _c(pal["trim"]), OUTLINE, 4))
    out.append(_path("M70,28 C58,30 52,38 54,46 C56,52 64,54 72,50 C64,50 60,46 60,40 C60,34 64,30 70,28 Z",
                     _c(pal["gem"]), OUTLINE, 2.5))
    out.append(_circle(76, 36, 3, _c(pal["light"]), "none", 0))
    return out


def _medal_sun(pal, rare):
    out = [_glow(64, 70, 46)]
    out.append(_poly([(38, 14), (54, 14), (64, 50), (74, 14), (90, 14), (76, 58), (52, 58)], _c(pal["base"])))
    out.append(_poly([(42, 16), (50, 16), (60, 50), (46, 56)], _c(pal["light"]), "none", 0))
    for i in range(8):
        import math
        angle = math.pi * i / 4.0
        x1, y1 = 64 + math.cos(angle) * 16, 72 + math.sin(angle) * 16
        x2, y2 = 64 + math.cos(angle) * 34, 72 + math.sin(angle) * 34
        out.append(_line(x1, y1, x2, y2, _c(pal["trim"]), 6))
    out.append(_circle(64, 72, 18, "url(#m)"))
    out.append(_circle(64, 72, 11, _c(pal["dark"]), OUTLINE, 3))
    out.append(_poly([(60, 62), (68, 62), (70, 74), (64, 82), (58, 74)], _c(pal["gem"]), OUTLINE, 2.5))
    out.append(_circle(61, 66, 2.5, _c(pal["light"]), "none", 0))
    return out


def _medal_moon(pal, rare):
    out = [_glow(64, 68, 48)]
    out.append(_poly([(36, 14), (50, 14), (64, 48), (78, 14), (92, 14), (80, 60), (48, 60)], _c(pal["dark"])))
    out.append(_poly([(40, 16), (48, 16), (62, 48), (46, 56)], _c(pal["base"]), "none", 0))
    out.append(_circle(64, 74, 30, _c(pal["trim"]), OUTLINE, 5))
    out.append(_circle(64, 74, 22, _c(pal["dark"]), OUTLINE, 3))
    out.append(_path("M74,58 C58,58 48,68 50,80 C52,90 64,94 76,88 C64,88 58,82 58,74 C58,66 64,62 74,58 Z",
                     _c(pal["gem"]), OUTLINE, 2.5))
    out.append(_circle(78, 66, 4, _c(pal["light"]), "none", 0))
    out.append(_circle(52, 94, 3, _c(pal["trim"]), OUTLINE, 2))
    return out


def _potion(pal, rare):
    out = [_glow(64, 76, 46)]
    out.append(_poly([(52, 16), (76, 16), (76, 34), (52, 34)], _c(pal["wood"])))
    out.append(_poly([(48, 32), (80, 32), (80, 44), (48, 44)], _c(pal["trim"]), OUTLINE, 4))
    out.append(_circle(64, 76, 34, _c(pal["dark"])))
    out.append(_circle(64, 76, 34, _c(pal["base"]), OUTLINE, 5))
    out.append(_ellipse(64, 82, 27, 24, _c(pal["base"]), "none", 0))
    out.append(_ellipse(64, 86, 25, 20, _c(pal["gem"]), "none", 0))
    out.append(_circle(64, 76, 34, "none", OUTLINE, 5))
    out.append(_path("M42,66 C46,54 56,48 68,48", "none", _c(pal["light"]), 4))
    out.append(_circle(54, 74, 5, _c(pal["light"]), "none", 0))
    out.append(_circle(76, 88, 4, _c(pal["light"]), "none", 0))
    out.append(_circle(64, 78, 12, "none", _c(pal["trim"]), 3))
    if rare:
        out.append(_path("M64,70 L68,77 L74,78 L69,82 L70,88 L64,85 L58,88 L59,82 L54,78 L60,77 Z",
                         _c(pal["trim"]), OUTLINE, 2))
    else:
        out.append(_path("M64,70 C58,78 58,84 62,86 C66,88 70,86 70,82 C70,78 66,74 64,70 Z",
                         _c(pal["light"]), "none", 0))
    return out


def _tome(pal, rare):
    out = [_glow(64, 66, 46)]
    out.append(_poly([(26, 22), (92, 14), (106, 30), (104, 102), (38, 110), (22, 94)], _c(pal["dark"])))
    out.append(_poly([(30, 26), (90, 18), (100, 32), (98, 96), (40, 104), (26, 92)], _c(pal["base"])))
    out.append(_poly([(40, 28), (88, 22), (94, 34), (92, 94), (44, 100), (34, 90)], _c(pal["mid"])))
    out.append(_line(76, 24, 82, 94, _c(pal["trim"]), 6))
    out.append(_poly([(22, 94), (38, 102), (38, 110), (22, 102)], _c(pal["trim"]), OUTLINE, 3))
    out.append(_poly([(44, 44), (68, 42), (70, 76), (46, 78)], _c(pal["dark"]), OUTLINE, 3))
    out.append(_path("M62,50 C52,50 46,58 48,66 C50,72 58,74 66,70 C58,70 54,66 54,60 C54,56 58,52 62,50 Z",
                     _c(pal["gem"]), OUTLINE, 2))
    out.append(_line(30, 34, 30, 86, _c(pal["light"]), 3))
    out.append(_circle(82, 76, 3.5, _c(pal["glow"]), OUTLINE, 2))
    return out


def _dust(pal, rare):
    out = [_glow(64, 74, 50)]
    # open leather pouch spilling glowing ember dust
    out.append(_path("M36,48 C34,32 54,26 64,38 C74,26 94,32 92,48 C98,64 92,84 76,90 L52,90 C36,84 30,64 36,48 Z",
                     _c(pal["base"])))
    out.append(_path("M42,50 C42,38 56,34 64,44 C72,34 86,38 86,50 C88,62 82,76 72,82 L56,82 C46,76 40,62 42,50 Z",
                     _c(pal["light"]), "none", 0))
    out.append(_line(40, 52, 88, 52, _c(pal["trim"]), 6))
    out.append(_circle(64, 52, 5, _c(pal["trim"]), OUTLINE, 3))
    out.append(_poly([(86, 70), (106, 62), (112, 84), (92, 96), (80, 88)], _c(pal["dark"])))
    out.append(_ellipse(96, 90, 20, 10, _c(pal["glow"]), OUTLINE, 3))
    for x, y, r in ((88, 84, 4), (102, 88, 5), (94, 98, 3), (110, 78, 2.5), (78, 66, 2.5)):
        out.append(_circle(x, y, r, _c(pal["glow"]), OUTLINE, 2))
    out.append(_circle(98, 86, 2, _c(pal["light"]), "none", 0))
    return out


def _shard(pal, rare):
    out = [_glow(64, 68, 50)]
    out.append(_poly([(64, 10), (92, 34), (104, 68), (86, 104), (58, 118), (36, 92), (30, 54), (44, 28)], "url(#m)"))
    out.append(_poly([(64, 18), (84, 38), (92, 66), (78, 96), (60, 108), (58, 72)], _c(pal["light"]), "none", 0))
    out.append(_line(64, 16, 58, 112, _c(pal["dark"]), 3))
    out.append(_line(44, 34, 58, 76, _c(pal["dark"]), 2.5))
    out.append(_line(88, 40, 74, 84, _c(pal["dark"]), 2.5))
    out.append(_path("M68,42 C74,52 76,62 72,72", "none", _c(pal["glow"]), 3))
    out.append(_circle(84, 26, 4, _c(pal["glow"])))
    out.append(_circle(28, 86, 3, _c(pal["glow"])))
    return out


SHAPE_FUNCS = {
    "spine": _spine, "sabre": _sabre, "greatsword": _greatsword, "waraxe": _waraxe,
    "scythe": _scythe, "glaive": _glaive, "maul": _maul, "staff": _staff,
    "vest": _vest, "plate": _plate, "cuirass": _cuirass,
    "helm_leather": _helm_leather, "helm_steel": _helm_steel,
    "boots_leather": _boots_leather, "boots_steel": _boots_steel, "belt": _belt,
    "amulet_round": _amulet_round, "amulet_tear": _amulet_tear,
    "bracer_leather": _bracer_leather, "bracer_steel": _bracer_steel,
    "ring_plain": _ring_plain, "ring_signet": _ring_signet, "ring_moon": _ring_moon,
    "medal_sun": _medal_sun, "medal_moon": _medal_moon,
    "potion": _potion, "tome": _tome, "dust": _dust, "shard": _shard,
}


def svg_wrap(body, defs=""):
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">\n'
        f"{defs}\n" + "\n".join(body) + "\n</svg>\n"
    )


def item_icon_svg(slug, rarity="common"):
    shape, palette = SHAPES[slug]
    pal = PALETTES[palette]
    body = SHAPE_FUNCS[shape](pal, rarity in ("rare", "epic"))
    # Rarity accent: epic items carry a faint golden arc, rare a cool rim glint.
    if rarity == "epic":
        body.insert(0, '<circle cx="64" cy="64" r="56" fill="none" stroke="#d7a1ff" stroke-width="3" opacity="0.45"/>')
        body.append(_circle(102, 24, 5, "#fff1d6", "#8b6a3a", 2))
    elif rarity == "rare":
        body.insert(0, '<circle cx="64" cy="64" r="55" fill="none" stroke="#82cdff" stroke-width="2" opacity="0.28"/>')
    return svg_wrap(body, _defs(pal))


def _coin_gold():
    pal = PALETTES["potion_gold"]
    out = [_glow(64, 64, 52), _circle(64, 64, 40, _c(pal["dark"]))]
    out.append(_circle(64, 64, 40, "url(#m)"))
    out.append(_circle(64, 64, 31, "none", _c(pal["trim"]), 4))
    out.append(_circle(64, 64, 31, "none", _c(pal["dark"]), 1.5))
    out.append(_path("M50,76 C50,62 54,54 64,44 C74,54 78,62 78,76 C72,82 56,82 50,76 Z", _c(pal["dark"]), OUTLINE, 3))
    out.append(_path("M64,50 C69,58 71,64 70,72 C68,76 60,76 58,72 C57,64 59,58 64,50 Z", _c(pal["gem"]), "none", 0))
    out.append(_path("M32,50 C38,34 52,26 68,26", "none", _c(pal["light"]), 4))
    out.append(_circle(44, 82, 4, _c(pal["light"]), "none", 0))
    return svg_wrap(out, _defs(pal))


def _coin_moon():
    pal = PALETTES["moon"]
    out = [_glow(64, 64, 54), _circle(64, 64, 40, _c(pal["dark"]))]
    out.append(_circle(64, 64, 40, "url(#m)"))
    out.append(_circle(64, 64, 31, "none", _c(pal["trim"]), 4))
    out.append(_path("M74,42 C56,42 46,54 50,68 C54,80 68,84 82,78 C68,78 60,70 60,60 C60,52 66,46 74,42 Z",
                     _c(pal["gem"]), OUTLINE, 3))
    out.append(_circle(80, 50, 4, _c(pal["light"]), "none", 0))
    out.append(_path("M32,52 C38,36 52,26 68,26", "none", _c(pal["light"]), 4))
    return svg_wrap(out, _defs(pal))


def ui_icon_svg(name):
    gold = PALETTES["potion_gold"]
    steel = PALETTES["steel"]
    if name == "badge_lock":
        body = [
            _path("M44,58 L44,44 C44,28 84,28 84,44 L84,58", "none", "#140f12", 12),
            _path("M44,58 L44,44 C44,28 84,28 84,44 L84,58", "none", _c(gold["trim"]), 6),
            _poly([(32, 54), (96, 54), (92, 108), (36, 108)], _c(gold["base"])),
            _poly([(40, 62), (88, 62), (86, 100), (42, 100)], _c(gold["light"]), "none", 0),
            _circle(64, 78, 8, "#140f12"),
            _poly([(60, 84), (68, 84), (70, 98), (58, 98), ], "#140f12"),
        ]
        return svg_wrap(body, _defs(gold))
    if name == "badge_unlock":
        body = [
            _path("M44,58 L44,40 C44,22 82,22 84,40", "none", "#140f12", 12),
            _path("M44,58 L44,40 C44,22 82,22 84,40", "none", _c(steel["trim"]), 6),
            _poly([(32, 54), (96, 54), (92, 108), (36, 108)], _c(steel["base"])),
            _poly([(40, 62), (88, 62), (86, 100), (42, 100)], _c(steel["light"]), "none", 0),
            _circle(64, 78, 8, "#140f12"),
            _poly([(60, 84), (68, 84), (70, 98), (58, 98)], "#140f12"),
        ]
        return svg_wrap(body, _defs(steel))
    if name == "badge_upgrade":
        out = [_glow(64, 64, 48),
               _poly([(64, 16), (108, 64), (82, 64), (82, 108), (46, 108), (46, 64), (20, 64)], "url(#m)"),
               _poly([(64, 30), (94, 62), (72, 62), (72, 100), (56, 100), (56, 62), (34, 62)], _c(gold["light"]), "none", 0)]
        return svg_wrap(out, _defs(gold))
    if name == "badge_salvage":
        out = [_glow(64, 68, 48),
               _poly([(22, 86), (106, 86), (96, 104), (32, 104)], _c(steel["dark"])),
               _poly([(30, 78), (98, 78), (98, 90), (30, 90)], _c(steel["base"])),
               _poly([(52, 28), (76, 28), (92, 62), (36, 62)], _c(steel["light"])),
               _poly([(58, 34), (70, 34), (80, 56), (48, 56)], _c(steel["base"]), "none", 0),
               _line(24, 72, 68, 28, _c(gold["base"]), 8),
               _poly([(60, 18), (88, 20), (84, 42), (60, 36)], _c(gold["trim"]))]
        return svg_wrap(out, _defs(gold))
    if name == "badge_sort":
        out = [_glow(64, 64, 44)]
        for y, x1, x2 in ((32, 26, 86), (56, 26, 102), (80, 26, 74)):
            out.append(_line(x1, y, x2, y, "#140f12", 16))
            out.append(_line(x1, y, x2, y, _c(gold["trim"]), 9))
        out.append(_poly([(88, 88), (112, 88), (100, 112)], _c(gold["light"])))
        return svg_wrap(out, _defs(gold))
    if name == "badge_new":
        out = [_glow(64, 64, 52)]
        pts = []
        import math
        for i in range(8):
            angle = -math.pi / 2 + i * math.pi / 4
            radius = 44 if i % 2 == 0 else 18
            pts.append((64 + math.cos(angle) * radius, 64 + math.sin(angle) * radius))
        out.append(_poly(pts, "url(#m)"))
        out.append(_poly([(64, 34), (74, 58), (96, 62), (80, 78), (84, 98), (64, 86), (44, 98), (48, 78), (32, 62), (54, 58)],
                         _c(gold["light"]), "none", 0))
        return svg_wrap(out, _defs(gold))
    if name == "badge_expand":
        out = [_glow(64, 64, 46),
               _path("M28,40 L44,28 L84,28 L100,40 L94,100 L34,100 Z", _c(steel["base"])),
               _path("M36,44 L48,34 L80,34 L92,44 L88,92 L40,92 Z", _c(steel["light"]), "none", 0),
               _path("M44,40 C52,52 76,52 84,40", "none", _c(steel["dark"]), 5),
               _line(64, 54, 64, 86, _c(gold["trim"]), 8),
               _line(48, 70, 80, 70, _c(gold["trim"]), 8)]
        return svg_wrap(out, _defs(steel))
    if name == "badge_filter":
        out = [_glow(64, 64, 42),
               _poly([(20, 26), (108, 26), (78, 62), (78, 100), (50, 90), (50, 62)], "url(#m)"),
               _line(30, 36, 98, 36, _c(gold["light"]), 4)]
        return svg_wrap(out, _defs(gold))
    raise KeyError(name)


def all_icons(items_by_slug):
    """Return {filename: svg_text} for every item icon, currency and badge."""
    files = {}
    for slug, record in sorted(items_by_slug.items()):
        if slug not in SHAPES:
            raise KeyError(f"missing icon shape for item {slug}")
        files[f"{slug}.svg"] = item_icon_svg(slug, record.get("rarity", "common"))
    for slug in EXTRA_ITEM_ICONS:
        files.setdefault(f"{slug}.svg", item_icon_svg(slug, "epic"))
    files["coin_gold.svg"] = _coin_gold()
    files["coin_moon.svg"] = _coin_moon()
    for name in UI_ICONS:
        if name in ("coin_gold", "coin_moon"):
            continue
        files[f"{name}.svg"] = ui_icon_svg(name)
    return files
