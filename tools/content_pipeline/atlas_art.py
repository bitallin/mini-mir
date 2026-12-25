"""Deterministically render original dark-fantasy continent and world map art.

Uses only the Python standard library so the art ships with the atlas content
and can be rebuilt byte-for-byte from content/atlas/atlas.json and the map
sources. Every pixel is procedural Mini Legend artwork (no external images).
Terrain fields are evaluated on a coarse grid, relief-shaded and smoothly
upsampled; map footprints and cartographic glyphs are drawn at full resolution.
"""

import argparse
import hashlib
import json
import math
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONTINENT_SIZE = (840, 630)
WORLD_SIZE = (1000, 620)
COARSE_STEP = 4

PALETTES = {
    "continent.embermoon": {
        "low": (50, 46, 40), "mid": (86, 74, 56), "high": (126, 106, 76), "ridge": (40, 36, 33),
        "forest": (40, 52, 40), "coast": (204, 174, 114), "tint": (200, 150, 83),
    },
    "continent.frostfall": {
        "low": (44, 56, 70), "mid": (88, 108, 124), "high": (166, 188, 200), "ridge": (32, 42, 54),
        "forest": (38, 54, 64), "coast": (184, 212, 228), "tint": (143, 182, 204),
    },
    "continent.drowned": {
        "low": (30, 44, 50), "mid": (50, 72, 78), "high": (82, 108, 112), "ridge": (20, 30, 36),
        "forest": (26, 44, 42), "coast": (124, 150, 154), "tint": (106, 138, 154),
    },
}


def _hash(x, y, seed):
    value = (x * 374761393 + y * 668265263 + seed * 2246822519) & 0xFFFFFFFF
    value = ((value ^ (value >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((value ^ (value >> 16)) & 0xFFFF) / 65535.0


def value_noise(x, y, seed):
    x0, y0 = math.floor(x), math.floor(y)
    fx, fy = x - x0, y - y0
    sx, sy = fx * fx * (3.0 - 2.0 * fx), fy * fy * (3.0 - 2.0 * fy)
    a = _hash(int(x0), int(y0), seed)
    b = _hash(int(x0) + 1, int(y0), seed)
    c = _hash(int(x0), int(y0) + 1, seed)
    d = _hash(int(x0) + 1, int(y0) + 1, seed)
    top = a + (b - a) * sx
    bottom = c + (d - c) * sx
    return top + (bottom - top) * sy


def fbm(x, y, seed, octaves=4):
    total, amplitude, frequency, norm = 0.0, 0.5, 1.0, 0.0
    for index in range(octaves):
        total += value_noise(x * frequency, y * frequency, seed + index * 17) * amplitude
        norm += amplitude
        amplitude *= 0.5
        frequency *= 2.03
    return total / norm


class Canvas:
    def __init__(self, width, height, background=(13, 20, 27)):
        self.width = width
        self.height = height
        self.pixels = bytearray(bytes(background) * (width * height))

    def blend(self, x, y, color, alpha):
        if x < 0 or y < 0 or x >= self.width or y >= self.height or alpha <= 0.0:
            return
        offset = (y * self.width + x) * 3
        inv = 1.0 - alpha
        self.pixels[offset] = int(self.pixels[offset] * inv + color[0] * alpha)
        self.pixels[offset + 1] = int(self.pixels[offset + 1] * inv + color[1] * alpha)
        self.pixels[offset + 2] = int(self.pixels[offset + 2] * inv + color[2] * alpha)

    def fill_polygon(self, points, color, alpha=1.0):
        if len(points) < 3:
            return
        ys = [point[1] for point in points]
        xs = [point[0] for point in points]
        min_y = max(0, int(math.floor(min(ys))))
        max_y = min(self.height - 1, int(math.ceil(max(ys))))
        min_x = max(0, int(math.floor(min(xs))))
        max_x = min(self.width - 1, int(math.ceil(max(xs))))
        for y in range(min_y, max_y + 1):
            py = y + 0.5
            for x in range(min_x, max_x + 1):
                if _point_in_polygon(x + 0.5, py, points):
                    self.blend(x, y, color, alpha)

    def stroke(self, points, width, color, alpha=1.0):
        radius = max(0.5, width * 0.5)
        for index in range(len(points) - 1):
            ax, ay = points[index]
            bx, by = points[index + 1]
            length = math.hypot(bx - ax, by - ay)
            steps = max(1, int(math.ceil(length * 1.4)))
            for step in range(steps + 1):
                t = step / steps
                cx, cy = ax + (bx - ax) * t, ay + (by - ay) * t
                r = int(math.ceil(radius))
                for dy in range(-r, r + 1):
                    for dx in range(-r, r + 1):
                        distance = math.hypot(dx, dy)
                        if distance <= radius:
                            self.blend(int(round(cx)) + dx, int(round(cy)) + dy, color,
                                       alpha * min(1.0, radius - distance + 0.5))

    def disc(self, cx, cy, radius, color, alpha=1.0):
        r = int(math.ceil(radius))
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                distance = math.hypot(dx, dy)
                if distance <= radius:
                    self.blend(int(round(cx)) + dx, int(round(cy)) + dy, color,
                               alpha * min(1.0, radius - distance + 0.5))

    def upload_coarse(self, cw, ch, rgb, step=COARSE_STEP):
        """Bilinear-upsample a coarse RGB grid to the full canvas."""
        width, height = self.width, self.height
        out = self.pixels
        for y in range(height):
            fy = (y + 0.5) / step - 0.5
            fy = 0.0 if fy < 0.0 else (ch - 1.001 if fy > ch - 1.001 else fy)
            y0 = int(fy)
            ty = fy - y0
            y1 = min(ch - 1, y0 + 1)
            row0 = y0 * cw * 3
            row1 = y1 * cw * 3
            base = y * width * 3
            for x in range(width):
                fx = (x + 0.5) / step - 0.5
                fx = 0.0 if fx < 0.0 else (cw - 1.001 if fx > cw - 1.001 else fx)
                x0 = int(fx)
                tx = fx - x0
                x1 = min(cw - 1, x0 + 1)
                i00 = row0 + x0 * 3
                i10 = row0 + x1 * 3
                i01 = row1 + x0 * 3
                i11 = row1 + x1 * 3
                w00 = (1.0 - tx) * (1.0 - ty)
                w10 = tx * (1.0 - ty)
                w01 = (1.0 - tx) * ty
                w11 = tx * ty
                out[base + x * 3] = int(rgb[i00] * w00 + rgb[i10] * w10 + rgb[i01] * w01 + rgb[i11] * w11)
                out[base + x * 3 + 1] = int(rgb[i00 + 1] * w00 + rgb[i10 + 1] * w10 + rgb[i01 + 1] * w01 + rgb[i11 + 1] * w11)
                out[base + x * 3 + 2] = int(rgb[i00 + 2] * w00 + rgb[i10 + 2] * w10 + rgb[i01 + 2] * w01 + rgb[i11 + 2] * w11)

    def png_bytes(self):
        raw = bytearray()
        stride = self.width * 3
        for y in range(self.height):
            raw.append(0)
            raw.extend(self.pixels[y * stride:(y + 1) * stride])

        def chunk(kind, payload):
            return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload) & 0xFFFFFFFF)

        header = struct.pack(">IIBBBBB", self.width, self.height, 8, 2, 0, 0, 0)
        return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + chunk(b"IEND", b"")


def _point_in_polygon(x, y, polygon):
    inside = False
    count = len(polygon)
    for index in range(count):
        x1, y1 = polygon[index]
        x2, y2 = polygon[(index + 1) % count]
        if (y1 > y) != (y2 > y):
            cross = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            if x < cross:
                inside = not inside
    return inside


def _blend_color(low, mid, high, value):
    if value < 0.5:
        t = max(0.0, value) / 0.5
        return tuple(low[i] + (mid[i] - low[i]) * t for i in range(3))
    t = min(1.0, (value - 0.5) / 0.5)
    return tuple(mid[i] + (high[i] - mid[i]) * t for i in range(3))


def _warp(x, y, seed, amount=96.0):
    wx = x + (fbm(x * 0.0042 + 3.1, y * 0.0042 + 1.7, seed + 31, 2) - 0.5) * amount
    wy = y + (fbm(x * 0.0042 + 8.3, y * 0.0042 + 4.9, seed + 37, 2) - 0.5) * amount
    return wx, wy


def _land_value(x, y, blobs, seed, roughness=0.56):
    wx, wy = _warp(x, y, seed)
    best = math.inf
    for bx, by, radius, weight in blobs:
        best = min(best, math.hypot(wx - bx, wy - by) / radius * weight)
    detail = fbm(wx * 0.009, wy * 0.009, seed + 5, 4)
    breakers = fbm(wx * 0.026, wy * 0.026, seed + 11, 2)
    return best + (0.54 - detail) * roughness + (0.5 - breakers) * 0.16


def _vignette_value(x, y, width, height):
    cx, cy = width * 0.5, height * 0.5
    distance = math.hypot(x - cx, y - cy) / math.hypot(cx, cy)
    if distance > 0.6:
        return min(0.74, (distance - 0.6) * 1.2)
    return 0.0


def _draw_sea_overlay(canvas, accent):
    """Full-resolution graticule, rhumb lines and an engraved compass rose."""
    width, height = canvas.width, canvas.height
    grid = (44, 60, 72)
    for x in range(36, width, 84):
        for y in range(0, height, 3):
            canvas.blend(x, y, grid, 0.13)
    for y in range(36, height, 84):
        for x in range(0, width, 3):
            canvas.blend(x, y, grid, 0.13)
    cx, cy, radius = width - 74.0, height - 70.0, 40.0
    gold = (156, 130, 86)
    for step in range(32):
        angle = math.tau * step / 32
        if step % 2 == 0:
            length = radius * (2.35 if step % 4 == 0 else 1.55)
            for t in range(24, int(length), 5):
                canvas.blend(int(cx + math.cos(angle) * t), int(cy + math.sin(angle) * t), gold, 0.16)
    for step in range(16):
        angle = math.tau * step / 16
        if step % 2 == 0:
            canvas.stroke([(cx, cy), (cx + math.cos(angle) * radius, cy + math.sin(angle) * radius)], 1.1, gold, 0.5)
    for ring in (radius, radius * 0.64, 13.0):
        previous = None
        for step in range(41):
            angle = math.tau * step / 40
            point = (cx + math.cos(angle) * ring, cy + math.sin(angle) * ring)
            if previous is not None:
                canvas.stroke([previous, point], 0.9, gold, 0.45)
            previous = point
    canvas.fill_polygon([(cx, cy - radius - 7), (cx + 5, cy), (cx, cy + 5), (cx - 5, cy)], (180, 152, 98), 0.85)
    # Double-rule inner border.
    inset = 10
    light = (88, 76, 54)
    canvas.stroke([(inset, inset), (width - inset, inset), (width - inset, height - inset),
                   (inset, height - inset), (inset, inset)], 1.2, light, 0.5)
    canvas.stroke([(inset + 4, inset + 4), (width - inset - 4, inset + 4), (width - inset - 4, height - inset - 4),
                   (inset + 4, height - inset - 4), (inset + 4, inset + 4)], 0.8, light, 0.3)


def _coarse_sea(cw, ch, step, seed, accent):
    base = (12, 19, 26)
    rgb = bytearray(cw * ch * 3)
    for cy in range(ch):
        y = cy * step
        wave_row = y * 0.05
        for cx in range(cw):
            x = cx * step
            wave = value_noise(x * 0.018 + 11.0, wave_row, seed) * 0.7 + value_noise(x * 0.036 + 5.0, wave_row * 2.0, seed + 1) * 0.3
            band = 0.5 + 0.5 * math.sin(y * 0.19 + wave * 5.0)
            r = base[0] + wave * 8.0 + band * 2.0 + accent[0] * 0.016
            g = base[1] + wave * 11.0 + band * 3.0 + accent[1] * 0.02
            b = base[2] + wave * 15.0 + band * 4.0 + accent[2] * 0.028
            offset = (cy * cw + cx) * 3
            rgb[offset] = int(min(255, max(0, r)))
            rgb[offset + 1] = int(min(255, max(0, g)))
            rgb[offset + 2] = int(min(255, max(0, b)))
    return rgb


def _terrain_pixel(x, y, value, palette, seed, moisture_threshold=0.58):
    wx, wy = _warp(x, y, seed)
    height_value = fbm(wx * 0.0068, wy * 0.0068, seed + 3, 4)
    shade = (fbm(wx * 0.0068 - 0.014, wy * 0.0068 - 0.014, seed + 3, 2) -
             fbm(wx * 0.0068 + 0.014, wy * 0.0068 + 0.014, seed + 3, 2))
    color = list(_blend_color(palette["low"], palette["mid"], palette["high"], height_value * 0.9 + 0.05))
    shade_strength = 130.0
    for index in range(3):
        color[index] += shade * shade_strength
    ridge = abs(fbm(wx * 0.013, wy * 0.013, seed + 9, 3) - 0.5) * 2.0
    if ridge > 0.62:
        mix = min(1.0, (ridge - 0.62) / 0.38) * 0.72
        color = [color[i] + (palette["ridge"][i] - color[i]) * mix for i in range(3)]
    moisture = fbm(wx * 0.021 + 4.4, wy * 0.021 + 1.3, seed + 15, 2)
    if moisture > moisture_threshold and height_value < 0.56:
        mix = min(1.0, (moisture - moisture_threshold) / 0.25) * 0.42
        color = [color[i] + (palette["forest"][i] - color[i]) * mix for i in range(3)]
    if value > 0.94:
        mix = min(1.0, (value - 0.94) / 0.06) * 0.84
        color = [color[i] * (1.0 - mix) + 10.0 * mix for i in range(3)]
    grain = (value_noise(x * 0.19, y * 0.19, seed + 21) - 0.5) * 12.0
    return (int(min(255, max(0, color[0] + grain))), int(min(255, max(0, color[1] + grain))),
            int(min(255, max(0, color[2] + grain))), height_value, ridge)


def _draw_glyphs(canvas, cw, ch, land_meta, step, palette, seed):
    """Etch small mountain chevrons and tussock ticks over the landmass."""
    ink = (16, 18, 20)
    highlight = (210, 194, 158)
    for cy in range(1, ch - 1):
        for cx in range(1, cw - 1):
            info = land_meta[cy * cw + cx]
            if info is None:
                continue
            height_value, ridge = info
            wx, wy = cx * step, cy * step
            jitter = _hash(cx, cy, seed + 71)
            if ridge > 0.58 and height_value > 0.5 and jitter > 0.42:
                gx = int(wx + (jitter - 0.75) * 22.0)
                gy = int(wy + (_hash(cx, cy, seed + 73) - 0.5) * 16.0)
                size = 4 + int(jitter * 4.0)
                canvas.stroke([(gx - size, gy + size * 0.6), (gx, gy - size * 0.7), (gx + size, gy + size * 0.6)],
                              1.2, ink, 0.55)
                canvas.stroke([(gx + 1, gy - size * 0.5), (gx + size - 1, gy + size * 0.5)], 0.9, highlight, 0.28)
            elif 0.5 < height_value < 0.66 and jitter < 0.16:
                for tick in range(3):
                    tx = int(wx + (tick - 1) * 5 + (jitter - 0.08) * 40.0)
                    ty = int(wy + (_hash(cx + tick, cy, seed + 79) - 0.5) * 8.0)
                    canvas.blend(tx, ty, palette["ridge"], 0.45)
                    canvas.blend(tx, ty - 1, palette["ridge"], 0.35)


def render_continent(continent, maps, records, size=CONTINENT_SIZE):
    width, height = size
    step = COARSE_STEP
    cw, ch = width // step + 1, height // step + 1
    palette = PALETTES.get(continent["id"], PALETTES["continent.embermoon"])
    seed = int(hashlib.sha256(continent["id"].encode()).hexdigest()[:6], 16) % 9973
    visible = [(map_id, meta) for map_id, meta in sorted(maps.items())
               if meta["continent"] == continent["id"] and not meta.get("hidden")]
    blobs = []
    for _, meta in visible:
        rx, ry, rw, rh = meta["rect"]
        cx, cy = (rx + rw * 0.5) * width, (ry + rh * 0.5) * height
        blobs.append((cx, cy, max(rw * width, rh * height) * 0.86, 1.0))
    decorative = not blobs
    if decorative:
        blobs = [(0.26 * width, 0.32 * height, 96.0, 1.0), (0.58 * width, 0.50 * height, 122.0, 1.0),
                 (0.76 * width, 0.26 * height, 70.0, 1.0), (0.40 * width, 0.72 * height, 80.0, 1.0),
                 (0.84 * width, 0.68 * height, 52.0, 1.0)]
    rgb = _coarse_sea(cw, ch, step, seed, palette["tint"])
    land_meta = [None] * (cw * ch)
    for cy in range(ch):
        y = cy * step + 0.5
        for cx in range(cw):
            x = cx * step + 0.5
            value = _land_value(x, y, blobs, seed, 0.5 if decorative else 0.56)
            offset = (cy * cw + cx) * 3
            if value >= 1.22:
                continue
            if value > 1.0:
                depth = (value - 1.0) / 0.22
                if depth < 0.32:
                    alpha = 0.36 * (1.0 - depth / 0.32)
                    color = palette["coast"]
                else:
                    alpha = 0.46 * (1.0 - (depth - 0.32) / 0.68)
                    color = (42, 70, 82)
                rgb[offset] = int(rgb[offset] * (1 - alpha) + color[0] * alpha)
                rgb[offset + 1] = int(rgb[offset + 1] * (1 - alpha) + color[1] * alpha)
                rgb[offset + 2] = int(rgb[offset + 2] * (1 - alpha) + color[2] * alpha)
                continue
            r, g, b, height_value, ridge = _terrain_pixel(x, y, value, palette, seed)
            rgb[offset], rgb[offset + 1], rgb[offset + 2] = r, g, b
            land_meta[cy * cw + cx] = (height_value, ridge)
    for cy in range(ch):
        for cx in range(cw):
            alpha = _vignette_value(cx * step, cy * step, width, height)
            if alpha > 0.0:
                offset = (cy * cw + cx) * 3
                inv = 1.0 - alpha
                rgb[offset] = int(rgb[offset] * inv + 4 * alpha)
                rgb[offset + 1] = int(rgb[offset + 1] * inv + 6 * alpha)
                rgb[offset + 2] = int(rgb[offset + 2] * inv + 9 * alpha)
    canvas = Canvas(width, height)
    canvas.upload_coarse(cw, ch, rgb, step=step)
    _draw_sea_overlay(canvas, palette["tint"])
    _draw_glyphs(canvas, cw, ch, land_meta, step, palette, seed)
    gold_light = (226, 204, 158)
    for map_id, meta in visible:
        record = records.get(map_id)
        if record is None or "layout" not in record:
            continue
        rx, ry, rw, rh = meta["rect"]
        box_x, box_y, box_w, box_h = rx * width, ry * height, rw * width, rh * height
        bounds_x, bounds_z = record["bounds_m"]
        scale = min((box_w - 18.0) / bounds_x, (box_h - 18.0) / bounds_z)
        origin_x = box_x + box_w * 0.5
        origin_y = box_y + box_h * 0.5

        def to_px(point):
            return [origin_x + point[0] * scale, origin_y + point[1] * scale]

        layout = record["layout"]
        for area in layout["walkable_areas"]:
            if "polygon_xz" in area:
                points = [to_px(point) for point in area["polygon_xz"]]
                canvas.fill_polygon(points, (18, 20, 22), 0.20)
                canvas.stroke(points + [points[0]], max(1.0, scale * 0.55), gold_light, 0.38)
            else:
                points = [to_px(point) for point in area["points_xz"]]
                canvas.stroke(points, max(2.0, area["width_m"] * scale * 0.8), (18, 20, 22), 0.28)
                canvas.stroke(points, max(0.9, scale * 0.4), gold_light, 0.30)
        if meta["layers"] > 1:
            for layer in range(meta["layers"]):
                inset = 4.0 + layer * 1.6
                x0, y0, x1, y1 = box_x + inset, box_y + inset, box_x + box_w - inset, box_y + box_h - inset
                canvas.stroke([(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)], 1.0, (214, 190, 140), 0.24)
        frame = (box_x, box_y, box_x + box_w, box_y + box_h)
        brackets = ((frame[0], frame[1], frame[0] + 12, frame[1]), (frame[0], frame[1], frame[0], frame[1] + 12),
                    (frame[2], frame[1], frame[2] - 12, frame[1]), (frame[2], frame[1], frame[2], frame[1] + 12),
                    (frame[0], frame[3], frame[0] + 12, frame[3]), (frame[0], frame[3], frame[0], frame[3] - 12),
                    (frame[2], frame[3], frame[2] - 12, frame[3]), (frame[2], frame[3], frame[2], frame[3] - 12))
        for ax, ay, bx, by in brackets:
            canvas.stroke([(ax, ay), (bx, by)], 1.8, (222, 194, 132), 0.62)
    return canvas.png_bytes()


def render_world(world, size=WORLD_SIZE):
    width, height = size
    step = COARSE_STEP
    cw, ch = width // step + 1, height // step + 1
    seed0 = 421
    rgb = _coarse_sea(cw, ch, step, seed0, (120, 110, 80))
    continents = []
    for continent in sorted(world["continents"], key=lambda c: c["order"]):
        seed = int(hashlib.sha256(continent["id"].encode()).hexdigest()[:6], 16) % 9973
        rx, ry, rw, rh = continent["rect"]
        cx, cy = (rx + rw * 0.5) * width, (ry + rh * 0.5) * height
        radius = min(rw * width, rh * height) * 0.52
        blobs = [(cx - radius * 0.55, cy - radius * 0.15, radius * 0.62, 1.0),
                 (cx + radius * 0.48, cy + radius * 0.10, radius * 0.66, 1.0),
                 (cx + radius * 0.02, cy - radius * 0.52, radius * 0.50, 1.0),
                 (cx - radius * 0.10, cy + radius * 0.50, radius * 0.50, 1.0),
                 (cx + radius * 0.02, cy + radius * 0.05, radius * 0.70, 0.8)]
        continents.append((continent, seed, blobs, PALETTES.get(continent["id"], PALETTES["continent.embermoon"]),
                           continent["status"] != "open"))
    for cy_i in range(ch):
        y = cy_i * step + 0.5
        for cx_i in range(cw):
            x = cx_i * step + 0.5
            for continent, seed, blobs, palette, locked in continents:
                rx, ry, rw, rh = continent["rect"]
                if not (rx - 0.04 <= x / width <= rx + rw + 0.04 and ry - 0.04 <= y / height <= ry + rh + 0.04):
                    continue
                value = _land_value(x, y, blobs, seed, 0.5)
                if value >= 1.16:
                    continue
                offset = (cy_i * cw + cx_i) * 3
                if value >= 1.0:
                    alpha = 0.30 * (1.0 - (value - 1.0) / 0.16)
                    rgb[offset] = int(rgb[offset] * (1 - alpha) + palette["coast"][0] * alpha)
                    rgb[offset + 1] = int(rgb[offset + 1] * (1 - alpha) + palette["coast"][1] * alpha)
                    rgb[offset + 2] = int(rgb[offset + 2] * (1 - alpha) + palette["coast"][2] * alpha)
                    continue
                r, g, b, _, _ = _terrain_pixel(x, y, value, palette, seed, 0.6)
                if locked:
                    luminance = (r + g + b) / 3.0
                    r = int(luminance * 0.58 + 12)
                    g = int(luminance * 0.60 + 15)
                    b = int(luminance * 0.64 + 20)
                rgb[offset], rgb[offset + 1], rgb[offset + 2] = r, g, b
    for cy_i in range(ch):
        for cx_i in range(cw):
            alpha = _vignette_value(cx_i * step, cy_i * step, width, height)
            if alpha > 0.0:
                offset = (cy_i * cw + cx_i) * 3
                inv = 1.0 - alpha
                rgb[offset] = int(rgb[offset] * inv + 4 * alpha)
                rgb[offset + 1] = int(rgb[offset + 1] * inv + 6 * alpha)
                rgb[offset + 2] = int(rgb[offset + 2] * inv + 9 * alpha)
    canvas = Canvas(width, height)
    canvas.upload_coarse(cw, ch, rgb, step=step)
    _draw_sea_overlay(canvas, (120, 110, 80))
    by_id = {continent["id"]: continent for continent in world["continents"]}
    for link in world["links"]:
        a, b = by_id.get(link["from"]), by_id.get(link["to"])
        if a is None or b is None:
            continue
        ax, ay = (a["rect"][0] + a["rect"][2] * 0.5) * width, (a["rect"][1] + a["rect"][3] * 0.5) * height
        bx, by = (b["rect"][0] + b["rect"][2] * 0.5) * width, (b["rect"][1] + b["rect"][3] * 0.5) * height
        for dot in range(2, 26, 2):
            t = dot / 26.0
            canvas.disc(ax + (bx - ax) * t, ay + (by - ay) * t - math.sin(t * math.pi) * 30.0, 1.8,
                        (196, 164, 104), 0.44)
    return canvas.png_bytes()


def load_sources(repo_root=ROOT):
    repo_root = Path(repo_root)
    atlas = json.loads((repo_root / "content/atlas/atlas.json").read_text(encoding="utf-8"))
    records = {}
    for path in sorted((repo_root / "content/maps").glob("*.json")):
        record = json.loads(path.read_text(encoding="utf-8"))
        records[record["id"]] = record
    return atlas, records


def render_all(repo_root=ROOT):
    atlas, records = load_sources(repo_root)
    files = {}
    for continent in atlas["world"]["continents"]:
        files[continent["art"]] = render_continent(continent, atlas["maps"], records)
    files[atlas["world"]["art"]] = render_world(atlas["world"])
    return files


def write_all(repo_root=ROOT, output=None):
    repo_root = Path(repo_root)
    target = Path(output) if output else repo_root / "apps/client/generated/atlas_art"
    target.mkdir(parents=True, exist_ok=True)
    files = render_all(repo_root)
    records = []
    for name, payload in sorted(files.items()):
        (target / name).write_bytes(payload)
        records.append({"file": name, "bytes": len(payload), "sha256": hashlib.sha256(payload).hexdigest()})
    return records


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=ROOT)
    parser.add_argument("--out", type=Path, default=None)
    args = parser.parse_args()
    records = write_all(args.repo_root, args.out)
    print(json.dumps(records, sort_keys=True))


if __name__ == "__main__":
    main()
