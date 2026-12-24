"""Deterministic original SVG icons for the character panel.

Every icon is built from vector primitives in this file; no external art,
fonts or traced assets are used. The generator is deterministic so the icon
files can be rebuilt and verified byte-for-byte.
"""

from __future__ import annotations

OUTLINE = "#120f12"

PALETTES = {
    "ember": ("#2a1710", "#ffb056", "#ffe2b0", "#c65a24"),
    "moon": ("#161a2c", "#9fb8ff", "#e8eeff", "#5c6fc2"),
    "steel": ("#1b1d22", "#c9d2da", "#f4f8fb", "#6f7b8a"),
    "teal": ("#102022", "#8ee6d1", "#e2fff8", "#2f8f86"),
    "gold": ("#241c10", "#f3cd7c", "#fff1d6", "#a98550"),
    "blood": ("#2a1214", "#f06a55", "#ffd2c4", "#a8323a"),
    "violet": ("#1c1630", "#c9a8ff", "#f2e6ff", "#6d4bb0"),
    "rose": ("#2a1a26", "#ff9ecf", "#ffe6f3", "#a34b7f"),
}


def _svg(body: str, palette: tuple[str, str, str, str], extra_defs: str = "") -> str:
    bg, accent, light, deep = palette
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">'
        "<defs>"
        f'<radialGradient id="bg" cx="50%" cy="38%" r="72%">'
        f'<stop offset="0" stop-color="{deep}"/><stop offset="1" stop-color="{bg}"/></radialGradient>'
        f'<linearGradient id="ac" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0" stop-color="{light}"/><stop offset="0.55" stop-color="{accent}"/>'
        f'<stop offset="1" stop-color="{deep}"/></linearGradient>'
        f"{extra_defs}"
        "</defs>"
        '<rect x="2" y="2" width="60" height="60" rx="12" fill="url(#bg)" stroke="#8a6b3f" stroke-width="2"/>'
        '<rect x="5.5" y="5.5" width="53" height="53" rx="9" fill="none" stroke="#f3cd7c" stroke-opacity="0.22" stroke-width="1"/>'
        f"{body}"
        "</svg>\n"
    )


def _attrs(fill: str, stroke: str = OUTLINE, width: float = 2.6, extra: str = "") -> str:
    base = f'fill="{fill}" stroke="{stroke}" stroke-width="{width}" stroke-linejoin="round" stroke-linecap="round"'
    return base + (" " + extra if extra else "")


def _poly(points, fill, stroke=OUTLINE, width=2.6):
    pts = " ".join(f"{x:.1f},{y:.1f}" for x, y in points)
    return f'<polygon points="{pts}" {_attrs(fill, stroke, width)}/>'


def _path(d, fill="none", stroke=OUTLINE, width=2.6, extra=""):
    return f'<path d="{d}" {_attrs(fill, stroke, width, extra)}/>'


def _circle(cx, cy, r, fill, stroke=OUTLINE, width=2.6):
    return f'<circle cx="{cx:.1f}" cy="{cy:.1f}" r="{r:.1f}" {_attrs(fill, stroke, width)}/>'


def _flame(pal, cx=32.0, cy=33.0, scale=1.0):
    _, accent, light, _ = pal
    return (
        _path(
            f"M{cx:.1f},{cy-19*scale:.1f} C{cx+11*scale:.1f},{cy-8*scale:.1f} {cx+15*scale:.1f},{cy+2*scale:.1f} "
            f"{cx+8*scale:.1f},{cy+12*scale:.1f} C{cx+3*scale:.1f},{cy+18*scale:.1f} {cx-8*scale:.1f},{cy+18*scale:.1f} "
            f"{cx-12*scale:.1f},{cy+9*scale:.1f} C{cx-16*scale:.1f},{cy+1*scale:.1f} {cx-7*scale:.1f},{cy-6*scale:.1f} "
            f"{cx-2*scale:.1f},{cy-12*scale:.1f} C{cx:.1f},{cy-15*scale:.1f} {cx:.1f},{cy-17*scale:.1f} {cx:.1f},{cy-19*scale:.1f} Z",
            "url(#ac)", OUTLINE, 2.6,
        )
        + _path(
            f"M{cx:.1f},{cy-3*scale:.1f} C{cx+5*scale:.1f},{cy+3*scale:.1f} {cx+4*scale:.1f},{cy+10*scale:.1f} "
            f"{cx:.1f},{cy+13*scale:.1f} C{cx-5*scale:.1f},{cy+10*scale:.1f} {cx-5*scale:.1f},{cy+3*scale:.1f} {cx:.1f},{cy-3*scale:.1f} Z",
            light, OUTLINE, 1.6,
        )
    )


def _shield(pal, cx=32.0, cy=32.0, scale=1.0):
    _, accent, light, deep = pal
    return (
        _path(
            f"M{cx:.1f},{cy-20*scale:.1f} L{cx+16*scale:.1f},{cy-14*scale:.1f} L{cx+14*scale:.1f},{cy+3*scale:.1f} "
            f"C{cx+12*scale:.1f},{cy+14*scale:.1f} {cx+4*scale:.1f},{cy+20*scale:.1f} {cx:.1f},{cy+22*scale:.1f} "
            f"C{cx-4*scale:.1f},{cy+20*scale:.1f} {cx-12*scale:.1f},{cy+14*scale:.1f} {cx-14*scale:.1f},{cy+3*scale:.1f} "
            f"L{cx-16*scale:.1f},{cy-14*scale:.1f} Z",
            "url(#ac)", OUTLINE, 2.8,
        )
        + _path(
            f"M{cx:.1f},{cy-14*scale:.1f} L{cx+11*scale:.1f},{cy-10*scale:.1f} L{cx+9.5*scale:.1f},{cy+2*scale:.1f} "
            f"C{cx+8*scale:.1f},{cy+10*scale:.1f} {cx+3*scale:.1f},{cy+15*scale:.1f} {cx:.1f},{cy+16*scale:.1f} "
            f"C{cx-3*scale:.1f},{cy+15*scale:.1f} {cx-8*scale:.1f},{cy+10*scale:.1f} {cx-9.5*scale:.1f},{cy+2*scale:.1f} "
            f"L{cx-11*scale:.1f},{cy-10*scale:.1f} Z",
            deep, light, 1.4,
        )
    )


def _crescent(pal, cx=32.0, cy=32.0, scale=1.0):
    _, accent, light, _ = pal
    return (
        _path(
            f"M{cx+10*scale:.1f},{cy-17*scale:.1f} A{19*scale:.1f},{19*scale:.1f} 0 1 0 {cx+13*scale:.1f},{cy+14*scale:.1f} "
            f"A{14.5*scale:.1f},{14.5*scale:.1f} 0 1 1 {cx+10*scale:.1f},{cy-17*scale:.1f} Z",
            "url(#ac)", OUTLINE, 2.6,
        )
        + _circle(cx + 11 * scale, cy - 8 * scale, 2.6 * scale, light, OUTLINE, 1.4)
        + _circle(cx + 17 * scale, cy + 4 * scale, 1.7 * scale, light, OUTLINE, 1.2)
    )


def _blade(pal, x1, y1, x2, y2, width=5.0):
    _, accent, light, _ = pal
    return (
        _path(f"M{x1:.1f},{y1:.1f} L{x2:.1f},{y2:.1f}", "none", OUTLINE, width + 2.4)
        + _path(f"M{x1:.1f},{y1:.1f} L{x2:.1f},{y2:.1f}", "none", accent, width)
        + _path(f"M{x1:.1f},{y1:.1f} L{x2:.1f},{y2:.1f}", "none", light, max(1.2, width * 0.34))
    )


def _emblem(name: str) -> tuple[str, tuple[str, str, str, str]]:
    if name == "skill_flame_wheel":
        pal = PALETTES["ember"]
        ring = _circle(32, 32, 21, "none", OUTLINE, 6.4) + _circle(32, 32, 21, "none", pal[1], 3.2)
        for angle in (-60, 60, 180):
            import math
            a = math.radians(angle)
            x, y = 32 + math.cos(a) * 12, 32 + math.sin(a) * 12
            ring += _flame(pal, x, y, 0.42)
        return ring + _flame(pal, 32, 33, 0.82) + _circle(32, 32, 4.2, pal[2], OUTLINE, 1.6), pal
    if name == "skill_moon_cleave":
        pal = PALETTES["moon"]
        return (
            _crescent(pal, 35, 31, 0.9)
            + _path("M13,49 Q26,36 53,15", "none", OUTLINE, 8.4)
            + _path("M13,49 Q26,36 53,15", "none", pal[1], 4.8)
            + _path("M18,47 Q30,37 48,22", "none", pal[2], 1.8)
            + _circle(22, 44, 2.2, pal[2], OUTLINE, 1.2),
            pal,
        )
    if name == "skill_iron_vow":
        pal = PALETTES["steel"]
        return (
            _shield(pal, 32, 32, 0.95)
            + _path("M32,12 L32,46", "none", pal[2], 3.0)
            + _path("M21,21 L43,21", "none", pal[2], 3.0)
            + _circle(32, 32, 5.2, pal[3], OUTLINE, 1.8)
            + _circle(32, 32, 2.3, pal[1], OUTLINE, 1.0),
            pal,
        )
    if name == "skill_ember_heart":
        pal = PALETTES["ember"]
        return (
            _circle(32, 32, 22, "none", OUTLINE, 6.2)
            + _circle(32, 32, 22, "none", pal[3], 3.0)
            + _path(
                "M32,47 C18,37 15,28 20,22 C25,16 31,20 32,25 C33,20 39,16 44,22 C49,28 46,37 32,47 Z",
                "url(#ac)", OUTLINE, 2.8,
            )
            + _flame(pal, 32, 32, 0.34),
            pal,
        )
    if name == "skill_night_instinct":
        pal = PALETTES["teal"]
        return (
            _path("M7,32 Q32,10 57,32 Q32,54 7,32 Z", pal[0], OUTLINE, 2.8)
            + _path("M7,32 Q32,13 57,32 Q32,51 7,32 Z", "none", pal[1], 2.0)
            + _circle(32, 32, 10.5, pal[1], OUTLINE, 2.4)
            + _circle(32, 32, 6.4, pal[3], OUTLINE, 1.6)
            + _path("M32,24 Q37,32 32,40 Q27,32 32,24 Z", pal[2], OUTLINE, 1.4)
            + _path("M47,14 L50,20 L56,22 L50,25 L48,31", "none", pal[2], 1.8),
            pal,
        )
    if name == "ember_afterglow":
        pal = PALETTES["ember"]
        return (
            _circle(32, 34, 23, "none", pal[3], 2.0)
            + _flame(pal, 32, 33, 1.0)
            + _path("M14,48 Q32,56 50,48", "none", pal[1], 2.2),
            pal,
        )
    if name == "iron_vow":
        pal = PALETTES["steel"]
        return (
            _shield(pal, 32, 31, 0.82)
            + _path("M22,28 L42,28 M32,16 L32,42", "none", pal[1], 2.6)
            + _circle(32, 30, 4.0, pal[1], OUTLINE, 1.6),
            pal,
        )
    if name == "moon_blessing":
        pal = PALETTES["teal"]
        return (
            _crescent(pal, 35, 30, 0.92)
            + _path("M22,40 Q18,49 22,53 Q27,49 22,40 Z", pal[1], OUTLINE, 2.0)
            + _circle(43, 49, 2.2, pal[2], OUTLINE, 1.2)
            + _circle(17, 19, 1.8, pal[2], OUTLINE, 1.0)
            + _circle(49, 18, 2.4, pal[2], OUTLINE, 1.2),
            pal,
        )
    if name == "frostbite":
        pal = PALETTES["moon"]
        lines = ""
        for angle in (0, 60, 120, 180, 240, 300):
            import math
            a = math.radians(angle)
            x1, y1 = 32 + math.cos(a) * 7, 32 + math.sin(a) * 7
            x2, y2 = 32 + math.cos(a) * 22, 32 + math.sin(a) * 22
            lines += _path(f"M{x1:.1f},{y1:.1f} L{x2:.1f},{y2:.1f}", "none", OUTLINE, 5.2)
        for angle in (0, 60, 120, 180, 240, 300):
            import math
            a = math.radians(angle)
            x1, y1 = 32 + math.cos(a) * 7, 32 + math.sin(a) * 7
            x2, y2 = 32 + math.cos(a) * 21, 32 + math.sin(a) * 21
            mx, my = 32 + math.cos(a) * 15, 32 + math.sin(a) * 15
            lines += _path(f"M{x1:.1f},{y1:.1f} L{x2:.1f},{y2:.1f}", "none", pal[1], 2.6)
            for side in (-1, 1):
                b = math.radians(angle + side * 38)
                lines += _path(f"M{mx:.1f},{my:.1f} L{mx+math.cos(b)*6:.1f},{my+math.sin(b)*6:.1f}", "none", pal[2], 2.0)
        return lines + _circle(32, 32, 4.4, pal[1], OUTLINE, 2.0) + _circle(32, 32, 1.8, pal[2], "none"), pal
    if name == "branch_offense":
        pal = PALETTES["ember"]
        return (
            _blade(pal, 14, 48, 50, 14, 5.2)
            + _blade(pal, 50, 48, 14, 14, 5.2)
            + _circle(32, 31, 6.0, pal[0], OUTLINE, 2.4)
            + _circle(32, 31, 3.2, pal[1], OUTLINE, 1.2),
            pal,
        )
    if name == "branch_defense":
        pal = PALETTES["steel"]
        return (
            _shield(pal, 32, 32, 0.95)
            + _path("M20,24 L44,24 M20,32 L44,32 M20,40 L44,40", "none", pal[1], 2.0)
            + _circle(32, 20, 2.4, pal[2], OUTLINE, 1.0)
            + _circle(32, 44, 2.4, pal[2], OUTLINE, 1.0),
            pal,
        )
    if name == "branch_utility":
        pal = PALETTES["teal"]
        return (
            _path("M14,22 L27,22 L33,29 L27,36 L14,36", "none", OUTLINE, 5.6)
            + _path("M14,22 L27,22 L33,29 L27,36 L14,36", "none", pal[1], 3.0)
            + _path("M22,14 L38,32 L31,32 L39,50 L24,42 L29,36 L18,32 Z", pal[1], OUTLINE, 2.2)
            + _path("M40,18 L52,18 M42,26 L54,26 M40,44 L52,44", "none", pal[2], 2.0),
            pal,
        )
    if name == "talent_keen_edge":
        pal = PALETTES["gold"]
        return (
            _path("M16,48 L44,14 L52,12 L50,20 L22,54 Z", pal[1], OUTLINE, 2.4)
            + _path("M22,44 L44,20", "none", pal[2], 1.8)
            + _path("M14,50 L24,40", "none", pal[3], 4.2),
            pal,
        )
    if name == "talent_flame_mastery":
        pal = PALETTES["ember"]
        return (
            _circle(32, 32, 22, "none", pal[3], 2.4)
            + _flame(pal, 32, 32, 0.88)
            + _circle(32, 47, 2.6, pal[2], OUTLINE, 1.2),
            pal,
        )
    if name == "talent_duelist":
        pal = PALETTES["rose"]
        return (
            _blade(pal, 15, 48, 48, 15, 4.5)
            + _blade(pal, 49, 48, 16, 15, 4.5)
            + _circle(32, 33, 7.4, pal[0], OUTLINE, 2.2)
            + _path("M26,33 Q32,27 38,33 Q32,39 26,33 Z", pal[1], OUTLINE, 1.6)
            + _circle(32, 33, 2.2, pal[2], OUTLINE, 1.0),
            pal,
        )
    if name == "talent_iron_wall":
        pal = PALETTES["steel"]
        body = _poly([(12, 20), (30, 20), (30, 36), (12, 36)], pal[1], OUTLINE, 2.4)
        body += _poly([(34, 20), (52, 20), (52, 36), (34, 36)], pal[1], OUTLINE, 2.4)
        body += _poly([(22, 40), (42, 40), (42, 54), (22, 54)], pal[3], OUTLINE, 2.4)
        body += _path("M15,24 L27,24 M37,24 L49,24 M26,44 L38,44", "none", pal[2], 2.0)
        return body, pal
    if name == "talent_ember_aegis":
        pal = PALETTES["ember"]
        return (
            _shield(pal, 32, 32, 0.85)
            + _flame(pal, 32, 32, 0.38),
            pal,
        )
    if name == "talent_moon_bulwark":
        pal = PALETTES["moon"]
        return (
            _shield(pal, 32, 32, 0.85)
            + _crescent(pal, 33, 31, 0.4),
            pal,
        )
    if name == "talent_swift_step":
        pal = PALETTES["teal"]
        return (
            _path("M23,14 L34,14 L34,34 L46,40 Q50,43 49,49 L24,49 Q20,46 21,40 Z", pal[1], OUTLINE, 2.6)
            + _path("M23,40 L38,40", "none", pal[2], 2.2)
            + _path("M10,22 L20,22 M8,30 L18,30 M10,38 L19,38", "none", pal[2], 2.2),
            pal,
        )
    if name == "talent_focus":
        pal = PALETTES["teal"]
        return (
            _circle(32, 32, 21, "none", OUTLINE, 6.0)
            + _circle(32, 32, 21, "none", pal[1], 3.0)
            + _circle(32, 32, 12, "none", pal[1], 2.2)
            + _circle(32, 32, 4.6, pal[2], OUTLINE, 1.6)
            + _path("M32,5 L32,13 M32,51 L32,59 M5,32 L13,32 M51,32 L59,32", "none", pal[2], 2.4),
            pal,
        )
    if name == "talent_siphon":
        pal = PALETTES["violet"]
        return (
            _path("M32,10 C44,24 50,33 42,44 C36,52 24,51 20,42 C16,32 26,22 32,10 Z", "url(#ac)", OUTLINE, 2.6)
            + _path("M27,34 Q32,28 38,34 Q34,43 28,43 Q25,39 27,34 Z", pal[2], OUTLINE, 1.4)
            + _circle(46, 18, 2.4, pal[1], OUTLINE, 1.2),
            pal,
        )
    if name == "guild_nightwatch":
        pal = PALETTES["moon"]
        return (
            _poly([(22, 12), (42, 12), (46, 20), (32, 28), (18, 20)], pal[1], OUTLINE, 2.6)
            + _poly([(23, 24), (41, 24), (38, 50), (32, 55), (26, 50)], pal[3], OUTLINE, 2.6)
            + _flame(pal, 32, 38, 0.42)
            + _path("M22,12 L42,12", "none", pal[2], 2.0),
            pal,
        )
    if name == "guild_emberforge":
        pal = PALETTES["ember"]
        return (
            _poly([(14, 30), (50, 30), (44, 40), (38, 40), (38, 50), (26, 50), (26, 40), (20, 40)], pal[1], OUTLINE, 2.6)
            + _path("M18,24 Q32,8 46,24", "none", pal[2], 3.0)
            + _blade(pal, 40, 12, 52, 26, 4.2)
            + _circle(32, 34, 3.0, pal[2], OUTLINE, 1.2),
            pal,
        )
    if name == "artifact_moon_heart":
        pal = PALETTES["violet"]
        return (
            _poly([(32, 8), (53, 20), (53, 44), (32, 56), (11, 44), (11, 20)], pal[0], OUTLINE, 2.8)
            + _poly([(32, 12), (49, 22), (49, 42), (32, 51), (15, 42), (15, 22)], "none", pal[1], 1.8)
            + _crescent(pal, 33, 31, 0.62)
            + _path("M32,38 L37,32 L32,26 L27,32 Z", pal[2], OUTLINE, 1.4),
            pal,
        )
    if name == "tab_equipment":
        pal = PALETTES["gold"]
        return (
            _poly([(20, 24), (44, 24), (50, 34), (14, 34)], pal[1], OUTLINE, 2.4)
            + _path("M24,24 L24,18 Q32,12 40,18 L40,24", "none", OUTLINE, 5.2)
            + _path("M24,24 L24,18 Q32,12 40,18 L40,24", "none", pal[1], 2.8)
            + _path("M16,38 L48,38 M20,44 L44,44", "none", pal[1], 2.4),
            pal,
        )
    if name == "tab_status":
        pal = PALETTES["gold"]
        return (
            _circle(32, 22, 9, pal[1], OUTLINE, 2.4)
            + _path("M14,52 Q16,36 32,36 Q48,36 50,52 Z", pal[3], OUTLINE, 2.4)
            + _path("M32,38 L32,52 M24,44 L40,44", "none", pal[2], 2.0),
            pal,
        )
    if name == "tab_stats":
        pal = PALETTES["gold"]
        bars = ""
        for index, height in enumerate((14, 24, 34)):
            x = 14 + index * 14
            bars += _poly([(x, 50), (x + 9, 50), (x + 9, 50 - height), (x, 50 - height)], pal[1 if index != 2 else 2], OUTLINE, 2.2)
        return bars + _path("M10,54 L54,54", "none", pal[1], 2.6), pal
    if name == "tab_skills":
        pal = PALETTES["ember"]
        return (
            _flame(pal, 32, 33, 1.0)
            + _path("M12,50 Q32,58 52,50", "none", pal[2], 2.4),
            pal,
        )
    if name == "tab_growth":
        pal = PALETTES["teal"]
        return (
            _path("M32,50 L32,26", "none", OUTLINE, 6.0)
            + _path("M32,50 L32,26", "none", pal[1], 3.0)
            + _path("M32,28 L18,20 M32,36 L46,26 M32,42 L20,36", "none", OUTLINE, 5.0)
            + _path("M32,28 L18,20 M32,36 L46,26 M32,42 L20,36", "none", pal[1], 2.4)
            + _poly([(32, 7), (36, 15), (44, 16), (38, 21), (40, 29), (32, 25), (24, 29), (26, 21), (20, 16), (28, 15)], pal[2], OUTLINE, 2.0),
            pal,
        )
    if name == "skill_slaughter_sword":
        pal = PALETTES["blood"]
        return (
            _blade(pal, 13, 51, 50, 13, 5.4)
            + _blade(pal, 50, 51, 14, 15, 4.2)
            + _path("M20,34 L30,26 M34,30 L44,22", "none", pal[2], 2.2)
            + _circle(33, 32, 5.2, pal[0], OUTLINE, 2.2)
            + _path("M33,27 L35,31 L39,32 L35,34 L33,39 L31,34 L27,32 L31,31 Z", pal[2], OUTLINE, 1.2),
            pal,
        )
    if name == "skill_battle_trance":
        pal = PALETTES["gold"]
        return (
            _path("M32,54 L32,22", "none", OUTLINE, 7.0)
            + _path("M32,54 L32,22", "none", pal[1], 3.8)
            + _path("M18,40 L32,26 L46,40", "none", OUTLINE, 6.2)
            + _path("M18,40 L32,26 L46,40", "none", pal[2], 2.8)
            + _path("M22,28 L32,17 L42,28", "none", OUTLINE, 5.2)
            + _path("M22,28 L32,17 L42,28", "none", pal[1], 2.2)
            + _flame(pal, 32, 44, 0.30),
            pal,
        )
    if name == "skill_half_moon":
        pal = PALETTES["steel"]
        arc = ""
        for offset, width, tint in ((0, 5.4, pal[1]), (6, 2.6, pal[2]), (-6, 2.2, pal[3])):
            arc += _path(f"M11,{49+offset} C{6+offset},28 28,{7+offset} 54,14", "none", OUTLINE, width + 2.6)
            arc += _path(f"M11,{49+offset} C{6+offset},28 28,{7+offset} 54,14", "none", tint, width)
        arc += _blade(pal, 44, 22, 56, 12, 4.4)
        arc += _path("M14,52 L28,46", "none", pal[2], 2.0)
        return arc, pal
    if name == "skill_pierce_thrust":
        pal = PALETTES["teal"]
        return (
            _path("M8,50 L48,14", "none", OUTLINE, 7.0)
            + _path("M8,50 L48,14", "none", pal[1], 3.8)
            + _path("M48,14 L57,10 L53,20 Z", pal[2], OUTLINE, 1.8)
            + _path("M14,42 L22,42 M10,34 L20,34 M22,50 L30,50", "none", pal[3], 2.2)
            + _path("M28,28 L38,28 M34,21 L44,21", "none", pal[2], 1.8)
            + _circle(46, 17, 2.2, pal[2], OUTLINE, 1.0),
            pal,
        )
    if name == "skill_fire_sword":
        pal = PALETTES["ember"]
        return (
            _blade(pal, 18, 52, 48, 12, 5.6)
            + _path("M12,54 L24,42", "none", pal[2], 4.6)
            + _path("M14,40 Q10,48 14,54 Q19,48 14,40 Z", pal[1], OUTLINE, 2.0)
            + _flame(pal, 44, 20, 0.44)
            + _flame(pal, 26, 36, 0.30)
            + _path("M22,44 L38,22", "none", pal[2], 1.8),
            pal,
        )
    if name == "skill_wild_charge":
        pal = PALETTES["gold"]
        return (
            _poly([(12, 26), (30, 18), (46, 26), (50, 42), (38, 52), (22, 52), (10, 42)], pal[3], OUTLINE, 2.6)
            + _path("M18,24 Q14,12 24,15 M46,24 Q50,12 40,15", "none", OUTLINE, 5.2)
            + _path("M18,24 Q14,12 24,15 M46,24 Q50,12 40,15", "none", pal[1], 2.6)
            + _path("M22,34 L28,34 M36,34 L42,34", "none", pal[2], 2.6)
            + _path("M26,44 L38,44", "none", pal[2], 2.2)
            + _path("M6,32 L14,32 M48,28 L58,28", "none", pal[2], 2.0),
            pal,
        )
    if name == "skill_sky_cleave":
        pal = PALETTES["gold"]
        return (
            _path("M32,54 L32,10", "none", OUTLINE, 8.0)
            + _path("M32,54 L32,10", "none", pal[1], 4.4)
            + _path("M32,10 L38,6 L35,16 Z", pal[2], OUTLINE, 1.6)
            + _path("M10,24 L24,24 M40,24 L54,24 M16,34 L24,34 M40,34 L48,34", "none", pal[2], 2.2)
            + _path("M14,50 Q32,60 50,50", "none", pal[3], 2.6)
            + _blade(pal, 20, 44, 44, 20, 4.2),
            pal,
        )
    if name == "skill_sun_chase":
        pal = PALETTES["ember"]
        return (
            _circle(46, 18, 11, pal[1], OUTLINE, 2.4)
            + _circle(46, 18, 6.2, pal[2], OUTLINE, 1.4)
            + _path("M8,52 L42,26", "none", OUTLINE, 7.0)
            + _path("M8,52 L42,26", "none", pal[1], 3.8)
            + _flame(pal, 34, 32, 0.34)
            + _path("M18,30 L26,30 M12,40 L22,40 M30,48 L40,48", "none", pal[2], 2.0),
            pal,
        )
    if name == "fire_blade":
        pal = PALETTES["ember"]
        return (
            _circle(32, 32, 23, "none", pal[3], 2.0)
            + _blade(pal, 18, 48, 46, 14, 4.8)
            + _flame(pal, 38, 24, 0.62)
            + _path("M14,50 L24,40", "none", pal[2], 3.4),
            pal,
        )
    if name == "battle_trance":
        pal = PALETTES["gold"]
        return (
            _path("M16,52 L32,14 L48,52", "none", OUTLINE, 7.0)
            + _path("M16,52 L32,14 L48,52", "none", pal[1], 3.6)
            + _flame(pal, 32, 38, 0.40)
            + _path("M32,52 L32,58", "none", pal[2], 3.0),
            pal,
        )
    if name == "armor_break":
        pal = PALETTES["steel"]
        return (
            _shield(pal, 32, 32, 0.9)
            + _path("M32,12 L27,24 L36,32 L28,42 L33,52", "none", OUTLINE, 5.0)
            + _path("M32,12 L27,24 L36,32 L28,42 L33,52", "none", PALETTES["blood"][1], 2.6)
            + _path("M14,42 L22,38 M44,20 L50,26", "none", pal[2], 2.0),
            pal,
        )
    if name == "sun_scorch":
        pal = PALETTES["ember"]
        rays = ""
        import math
        for angle in range(0, 360, 45):
            a = math.radians(angle)
            x1, y1 = 32 + math.cos(a) * 17, 32 + math.sin(a) * 17
            x2, y2 = 32 + math.cos(a) * 25, 32 + math.sin(a) * 25
            rays += _path(f"M{x1:.1f},{y1:.1f} L{x2:.1f},{y2:.1f}", "none", pal[1], 3.0)
        return (
            rays
            + _circle(32, 32, 14, "url(#ac)", OUTLINE, 2.4)
            + _circle(32, 32, 7, pal[2], OUTLINE, 1.2)
            + _path("M14,54 Q32,48 50,54", "none", pal[3], 2.6),
            pal,
        )
    if name == "stunned":
        pal = PALETTES["violet"]
        spiral = ""
        import math
        points = []
        for index in range(28):
            t = index / 27.0
            angle = t * math.pi * 3.0
            radius = 4.0 + t * 18.0
            points.append((32 + math.cos(angle) * radius, 32 + math.sin(angle) * radius))
        path = "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in points)
        spiral += _path(path, "none", OUTLINE, 6.2) + _path(path, "none", pal[1], 3.0)
        for cx, cy in ((18, 18), (46, 17), (32, 50)):
            spiral += _circle(cx, cy, 2.6, pal[2], OUTLINE, 1.2)
        return spiral, pal
    raise KeyError(name)


ICON_NAMES = (
    "skill_flame_wheel", "skill_moon_cleave", "skill_iron_vow",
    "skill_ember_heart", "skill_night_instinct",
    "skill_slaughter_sword", "skill_battle_trance", "skill_half_moon",
    "skill_pierce_thrust", "skill_fire_sword", "skill_wild_charge",
    "skill_sky_cleave", "skill_sun_chase",
    "ember_afterglow", "iron_vow", "moon_blessing", "frostbite",
    "fire_blade", "battle_trance", "armor_break", "sun_scorch", "stunned",
    "branch_offense", "branch_defense", "branch_utility",
    "talent_keen_edge", "talent_flame_mastery", "talent_duelist",
    "talent_iron_wall", "talent_ember_aegis", "talent_moon_bulwark",
    "talent_swift_step", "talent_focus", "talent_siphon",
    "guild_nightwatch", "guild_emberforge", "artifact_moon_heart",
    "tab_equipment", "tab_status", "tab_stats", "tab_skills", "tab_growth",
)


def icon_svg(name: str) -> str:
    body, pal = _emblem(name)
    return _svg(body, pal)


def all_character_icons() -> dict[str, str]:
    return {f"{name}.svg": icon_svg(name) for name in ICON_NAMES}


def write_all(root) -> dict:
    from pathlib import Path

    root = Path(root)
    icon_dir = root / "apps/client/combat/icons/character"
    icon_dir.mkdir(parents=True, exist_ok=True)
    icons = all_character_icons()
    for existing in icon_dir.glob("*.svg"):
        if existing.name not in icons:
            existing.unlink()
    for name, content in sorted(icons.items()):
        path = icon_dir / name
        path.write_text(content, encoding="utf-8")
    return {"icon_files": len(icons)}
