#!/usr/bin/env python3
"""Deterministic original SVG icons for the world map, minimap and travel UI.

All icons are vector primitives defined here (no external art, fonts or traced
assets). Writes apps/client/combat/icons/map/*.svg and the two travel scroll
item icons under apps/client/combat/icons/items/.
"""

import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
INK = "#140f12"
PLATE = "#1b1716"
GOLD = "#d8b26a"
GOLD_LIGHT = "#f3e3bd"
GOLD_DARK = "#9a7a3f"
TEAL = "#7fd4b4"
RED = "#ff6b5a"
VIOLET = "#b48cff"
BLUE = "#8fc6e8"
STEEL = "#9aa3ad"

ICON_NAMES = (
    "npc", "monster", "boss", "portal", "waypoint", "landmark", "quest", "player", "pin",
    "locate", "zoom_in", "zoom_out", "layer_map", "layer_continent", "layer_world",
    "travel_town", "travel_random", "travel_waypoint", "nav_route", "nav_stop",
    "close", "lock", "filter", "compass", "chest",
)


def _attrs(fill="none", stroke=INK, width=5, extra=""):
    base = f'fill="{fill}" stroke="{stroke}" stroke-width="{width}" stroke-linejoin="round" stroke-linecap="round"'
    return base + (" " + extra if extra else "")


def _path(d, fill="none", stroke=INK, width=5, opacity=1.0):
    extra = "" if opacity >= 1.0 else f'opacity="{opacity}"'
    return f'<path d="{d}" {_attrs(fill, stroke, width, extra)}/>'


def _circle(cx, cy, r, fill="none", stroke=INK, width=5, opacity=1.0):
    extra = "" if opacity >= 1.0 else f'opacity="{opacity}"'
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" {_attrs(fill, stroke, width, extra)}/>'


def _poly(points, fill, stroke=INK, width=4):
    pts = " ".join(f"{x:.1f},{y:.1f}" for x, y in points)
    return f'<polygon points="{pts}" {_attrs(fill, stroke, width)}/>'


def _line(x1, y1, x2, y2, stroke, width=4):
    return f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="{stroke}" stroke-width="{width}" stroke-linecap="round"/>'


def _wrap(body, defs=""):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">\n'
            f"{defs}\n" + "\n".join(body) + "\n</svg>\n")


def _defs(accent=GOLD):
    return ('<defs><linearGradient id="p" x1="0" y1="0" x2="0" y2="1">'
            f'<stop offset="0" stop-color="#2a2420"/><stop offset="1" stop-color="{PLATE}"/></linearGradient>'
            '<radialGradient id="g" cx="0.5" cy="0.42" r="0.62">'
            f'<stop offset="0" stop-color="{accent}" stop-opacity="0.30"/>'
            f'<stop offset="1" stop-color="{accent}" stop-opacity="0"/></radialGradient></defs>')


def _plate(accent=GOLD, shape="badge"):
    if shape == "pin":
        return [
            '<path d="M64,12 C44,12 30,26 30,44 C30,68 64,114 64,114 C64,114 98,68 98,44 C98,26 84,12 64,12 Z" '
            f'fill="url(#p)" stroke="{INK}" stroke-width="6" stroke-linejoin="round"/>',
            f'<path d="M64,18 C47,18 36,30 36,45 C36,65 64,102 64,102 C64,102 92,65 92,45 C92,30 81,18 64,18 Z" '
            f'fill="none" stroke="{accent}" stroke-width="3" opacity="0.9"/>',
        ]
    if shape == "round":
        return [
            _circle(64, 64, 50, "url(#p)", INK, 6),
            _circle(64, 64, 44, "none", accent, 3, 0.9),
            _circle(64, 64, 44, "url(#g)", "none", 0),
        ]
    return [
        f'<rect x="12" y="12" width="104" height="104" rx="22" fill="url(#p)" stroke="{INK}" stroke-width="6"/>',
        f'<rect x="18" y="18" width="92" height="92" rx="17" fill="url(#g)" stroke="{accent}" stroke-width="3" opacity="0.92"/>',
    ]


def icon_svg(name):
    accent = GOLD
    shape = "badge"
    body = []
    if name == "npc":
        body = [
            _circle(64, 44, 15, GOLD_LIGHT, INK, 4),
            _path("M34,104 C34,78 46,66 64,66 C82,66 94,78 94,104 Z", GOLD, INK, 4),
            _path("M52,72 L64,86 L76,72", "none", INK, 4),
        ]
    elif name == "monster":
        accent = RED
        body = [
            _path("M34,98 C30,70 42,48 64,44 C86,48 98,70 94,98 C84,88 78,92 72,100 C68,86 60,86 56,100 C50,92 44,88 34,98 Z", RED, INK, 4),
            _circle(50, 66, 5, GOLD_LIGHT, INK, 2),
            _circle(78, 66, 5, GOLD_LIGHT, INK, 2),
            _path("M56,80 L64,86 L72,80", "none", INK, 3),
        ]
    elif name == "boss":
        accent = RED
        body = [
            _path("M36,48 C30,34 34,24 42,20 C42,30 46,34 50,34 L50,26 L58,34 C62,32 66,32 70,34 L78,26 L78,34 C82,34 86,30 86,20 C94,24 98,34 92,48 C98,62 98,78 90,92 C84,84 76,84 72,92 C68,84 60,84 56,92 C52,84 44,84 38,92 C30,78 30,62 36,48 Z", GOLD_LIGHT, INK, 4),
            _poly([(50, 56), (60, 62), (50, 68)], RED, INK, 2),
            _poly([(78, 56), (68, 62), (78, 68)], RED, INK, 2),
            _path("M56,80 L60,76 L64,80 L68,76 L72,80", "none", INK, 3),
        ]
    elif name == "portal":
        accent = TEAL
        body = [
            _path("M32,104 L32,62 C32,38 46,24 64,24 C82,24 96,38 96,62 L96,104 Z", "none", GOLD, 7),
            _path("M44,104 L44,64 C44,48 52,38 64,38 C76,38 84,48 84,64 L84,104 Z", "none", TEAL, 5),
            _circle(64, 70, 10, TEAL, INK, 3),
            _line(28, 104, 100, 104, GOLD_LIGHT, 5),
        ]
    elif name == "waypoint":
        accent = TEAL
        shape = "round"
        body = [
            _circle(64, 64, 30, "none", TEAL, 5),
            _circle(64, 64, 17, "none", GOLD_LIGHT, 4),
            _path("M64,40 L78,64 L64,88 L50,64 Z", GOLD_LIGHT, INK, 3),
            _circle(64, 64, 6, TEAL, INK, 2),
            _line(64, 14, 64, 24, GOLD, 4),
            _line(64, 104, 64, 114, GOLD, 4),
            _line(14, 64, 24, 64, GOLD, 4),
            _line(104, 64, 114, 64, GOLD, 4),
        ]
    elif name == "landmark":
        body = [
            _poly([(64, 24), (86, 56), (78, 100), (50, 100), (42, 56)], STEEL, INK, 4),
            _line(64, 30, 64, 96, GOLD_LIGHT, 4),
            _line(48, 60, 80, 60, INK, 3),
        ]
    elif name == "quest":
        accent = GOLD
        body = [
            _poly([(64, 22), (100, 64), (64, 106), (28, 64)], GOLD, INK, 5),
            _line(64, 42, 64, 72, INK, 9),
            _circle(64, 86, 6, INK, INK, 2),
        ]
    elif name == "player":
        accent = TEAL
        shape = "round"
        body = [
            _poly([(64, 26), (92, 98), (64, 80), (36, 98)], GOLD_LIGHT, INK, 5),
            _poly([(64, 44), (78, 86), (64, 76), (50, 86)], TEAL, "none", 0),
        ]
    elif name == "pin":
        shape = "pin"
        body = [
            _circle(64, 46, 14, GOLD_LIGHT, INK, 4),
            _path("M44,98 L64,118 L84,98", "none", GOLD, 5),
        ]
    elif name == "locate":
        shape = "round"
        body = [
            _circle(64, 64, 22, "none", TEAL, 5),
            _circle(64, 64, 7, GOLD_LIGHT, INK, 3),
            _line(64, 24, 64, 38, GOLD_LIGHT, 5),
            _line(64, 90, 64, 104, GOLD_LIGHT, 5),
            _line(24, 64, 38, 64, GOLD_LIGHT, 5),
            _line(90, 64, 104, 64, GOLD_LIGHT, 5),
        ]
    elif name == "zoom_in":
        shape = "round"
        body = [
            _circle(56, 56, 24, "none", GOLD_LIGHT, 6),
            _line(74, 74, 98, 98, GOLD, 8),
            _line(44, 56, 68, 56, TEAL, 6),
            _line(56, 44, 56, 68, TEAL, 6),
        ]
    elif name == "zoom_out":
        shape = "round"
        body = [
            _circle(56, 56, 24, "none", GOLD_LIGHT, 6),
            _line(74, 74, 98, 98, GOLD, 8),
            _line(44, 56, 68, 56, TEAL, 6),
        ]
    elif name == "layer_map":
        body = [
            _poly([(24, 40), (64, 26), (104, 40), (64, 54)], GOLD_LIGHT, INK, 4),
            _path("M24,40 L24,74 L64,90 L104,74 L104,40", "none", GOLD, 5),
            _path("M24,74 L64,58 L104,74", "none", GOLD, 4),
            _line(64, 54, 64, 90, GOLD_DARK, 4),
            _path("M40,58 C48,52 56,60 64,56 C72,52 82,58 90,54", "none", TEAL, 3),
        ]
    elif name == "layer_continent":
        accent = TEAL
        body = [
            _path("M28,78 C22,58 36,38 58,34 C72,22 96,30 100,50 C108,68 96,88 78,92 C62,102 36,96 28,78 Z", "none", GOLD, 5),
            _path("M46,72 C42,58 54,46 68,48 C80,50 86,64 78,74 C70,84 52,84 46,72 Z", TEAL, INK, 3),
            _circle(88, 40, 4, GOLD_LIGHT, INK, 2),
        ]
    elif name == "layer_world":
        accent = BLUE
        body = [
            _circle(64, 64, 36, "none", GOLD_LIGHT, 5),
            _path("M28,64 C40,52 52,76 64,64 C76,52 88,76 100,64", "none", TEAL, 4),
            _path("M64,28 C50,42 50,86 64,100", "none", TEAL, 4),
            _path("M64,28 C78,42 78,86 64,100", "none", TEAL, 4),
            _circle(44, 48, 5, GOLD, INK, 2),
            _circle(80, 76, 5, GOLD, INK, 2),
        ]
    elif name == "travel_town":
        accent = GOLD
        body = [
            _path("M34,34 L86,26 L94,94 L42,102 Z", GOLD_LIGHT, INK, 5),
            _path("M46,42 L78,37 L84,88 L52,93 Z", "none", GOLD_DARK, 3),
            _path("M54,86 L54,66 C54,56 60,50 66,50 C72,50 76,56 76,66 L76,86", "none", TEAL, 5),
            _circle(65, 68, 5, TEAL, INK, 2),
        ]
    elif name == "travel_random":
        accent = VIOLET
        body = [
            _path("M30,52 C38,34 56,34 64,50 C72,66 90,66 98,48", "none", VIOLET, 6),
            _path("M30,76 C38,58 56,58 64,74 C72,90 90,90 98,72", "none", TEAL, 6),
            _poly([(92, 40), (104, 48), (90, 56)], GOLD_LIGHT, INK, 3),
            _poly([(36, 64), (24, 72), (38, 80)], GOLD_LIGHT, INK, 3),
            _circle(64, 64, 8, GOLD_LIGHT, INK, 3),
        ]
    elif name == "travel_waypoint":
        accent = TEAL
        body = [
            _circle(56, 64, 24, "none", TEAL, 5),
            _circle(56, 64, 12, "none", GOLD_LIGHT, 4),
            _path("M80,64 L104,64", "none", GOLD_LIGHT, 6),
            _poly([(98, 52), (114, 64), (98, 76)], GOLD_LIGHT, INK, 3),
            _circle(56, 64, 4, GOLD_LIGHT, INK, 2),
        ]
    elif name == "nav_route":
        accent = TEAL
        body = [
            _circle(34, 92, 8, GOLD_LIGHT, INK, 3),
            _circle(94, 38, 8, TEAL, INK, 3),
            _path("M42,88 C58,88 56,62 70,58 C82,54 82,44 86,42", "none", GOLD_LIGHT, 5, 0.9),
            _path("M50,78 C58,70 62,60 72,52", "none", TEAL, 4, 0.8),
            _poly([(86, 26), (104, 34), (90, 48)], TEAL, INK, 3),
        ]
    elif name == "nav_stop":
        accent = RED
        body = [
            _circle(64, 64, 34, "none", RED, 6),
            _line(48, 48, 80, 80, GOLD_LIGHT, 8),
            _line(80, 48, 48, 80, GOLD_LIGHT, 8),
        ]
    elif name == "close":
        body = [
            _line(40, 40, 88, 88, GOLD_LIGHT, 9),
            _line(88, 40, 40, 88, GOLD_LIGHT, 9),
        ]
    elif name == "lock":
        body = [
            _rect(38, 58, 52, 42, 8, GOLD, INK, 5),
            _path("M46,58 L46,46 C46,34 54,26 64,26 C74,26 82,34 82,46 L82,58", "none", GOLD_LIGHT, 6),
            _circle(64, 76, 6, INK, INK, 2),
            _line(64, 80, 64, 90, INK, 5),
        ]
    elif name == "filter":
        body = [
            _poly([(26, 34), (102, 34), (76, 66), (76, 98), (52, 88), (52, 66)], GOLD, INK, 5),
            _line(38, 44, 90, 44, GOLD_LIGHT, 4),
        ]
    elif name == "compass":
        shape = "round"
        body = [
            _poly([(64, 26), (74, 64), (64, 60), (54, 64)], GOLD_LIGHT, INK, 3),
            _poly([(64, 102), (54, 64), (64, 68), (74, 64)], TEAL, INK, 3),
            _circle(64, 64, 5, GOLD, INK, 2),
        ]
    elif name == "chest":
        body = [
            _rect(28, 54, 72, 46, 8, GOLD, INK, 5),
            _path("M28,54 C28,38 44,28 64,28 C84,28 100,38 100,54 Z", GOLD_LIGHT, INK, 5),
            _rect(56, 50, 16, 20, 4, TEAL, INK, 4),
        ]
    else:
        raise KeyError(name)
    return _wrap(_plate(accent, shape) + body, _defs(accent))


def _rect(x, y, w, h, r, fill, stroke=INK, width=5):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" {_attrs(fill, stroke, width)}/>'


def _scroll_svg(kind):
    """Original 128x128 item icons for the town and random travel scrolls."""
    if kind == "return":
        accent, seal, glyph = "#d8b26a", TEAL, "M64,52 C54,52 48,60 48,68 C48,78 56,84 64,84 C72,84 80,78 80,68 C80,60 74,52 64,52 Z"
    else:
        accent, seal, glyph = "#b48cff", VIOLET, "M48,70 C54,56 60,56 64,66 C68,76 76,76 80,64"
    body = [
        f'<circle cx="64" cy="64" r="54" fill="url(#g)"/>',
        f'<path d="M36,30 C50,26 78,26 92,30 C96,32 96,42 92,44 L90,44 L90,88 C94,90 94,98 90,100 C76,104 52,104 38,100 C34,98 34,90 38,88 L40,44 L36,44 C32,42 32,32 36,30 Z" fill="#e8d8b4" stroke="{INK}" stroke-width="5" stroke-linejoin="round"/>',
        f'<rect x="42" y="42" width="44" height="46" rx="4" fill="#2a221d" stroke="{accent}" stroke-width="3"/>',
        _path(glyph, "none", seal, 5),
        f'<circle cx="64" cy="96" r="7" fill="{accent}" stroke="{INK}" stroke-width="3"/>',
        f'<path d="M50,32 C58,29 70,29 78,32" fill="none" stroke="{accent}" stroke-width="3" opacity="0.8"/>',
    ]
    defs = ('<defs><radialGradient id="g" cx="0.5" cy="0.45" r="0.6">'
            f'<stop offset="0" stop-color="{accent}" stop-opacity="0.34"/>'
            f'<stop offset="1" stop-color="{accent}" stop-opacity="0"/></radialGradient></defs>')
    return _wrap(body, defs)


def all_icons():
    files = {f"{name}.svg": icon_svg(name) for name in ICON_NAMES}
    files["scroll_return.svg"] = _scroll_svg("return")
    files["scroll_random.svg"] = _scroll_svg("random")
    return files


def write_all(repo_root=ROOT):
    repo_root = Path(repo_root)
    target = repo_root / "apps/client/combat/icons/map"
    target.mkdir(parents=True, exist_ok=True)
    files = all_icons()
    for name, content in sorted(files.items()):
        (target / name).write_text(content, encoding="utf-8")
    # Item icons for the two travel scrolls use the same 128x128 convention.
    items_dir = repo_root / "apps/client/combat/icons/items"
    items_dir.mkdir(parents=True, exist_ok=True)
    (items_dir / "return_scroll.svg").write_text(files["scroll_return.svg"], encoding="utf-8")
    (items_dir / "random_scroll.svg").write_text(files["scroll_random.svg"], encoding="utf-8")
    return {"map_icons": len(ICON_NAMES), "item_icons": 2, "files": len(files)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=ROOT)
    args = parser.parse_args()
    print(json.dumps(write_all(args.repo_root), sort_keys=True))


if __name__ == "__main__":
    main()
