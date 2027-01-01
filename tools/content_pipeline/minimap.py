"""Deterministically render a minimap base image from compiled map layout data.

Uses only the Python standard library so the base ships with the map content
version and can be regenerated in tests or CI without image tooling.
"""

import argparse
import json
import math
import struct
import zlib
from pathlib import Path

WALKABLE = (92, 112, 74)
WALKABLE_CORRIDOR = (104, 122, 82)
SAFE_ZONE = (160, 137, 104)
ROAD = (190, 162, 112)
ROAD_EDGE = (139, 113, 76)
BLOCKED = (74, 82, 78)
TERRACE = (91, 99, 93)
TREE = (54, 86, 68)
WALL = (177, 161, 131)
ARENA_LINE = (214, 176, 108)
LANDMARK = (239, 206, 137)
LANDMARK_DARK = (66, 48, 28)
WATER = (66, 96, 110)
BACKGROUND = (28, 36, 32)

IMPORT_TEMPLATE = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=false
compress/normal_map=0
mipmaps/generate=true
mipmaps/limit=-1
process/size_limit=2048
detect_3d/compress_to=0
"""


def world_to_px(layout, xz):
    minimap = layout["minimap"]
    origin = minimap["origin_px"]
    scale = minimap["meters_per_px"]
    return [origin[0] + xz[0] / scale, origin[1] + xz[1] / scale]


def point_in_polygon(x, z, polygon):
    inside = False
    count = len(polygon)
    for index in range(count):
        x1, z1 = polygon[index]
        x2, z2 = polygon[(index + 1) % count]
        if (z1 > z) != (z2 > z):
            cross = x1 + (z - z1) * (x2 - x1) / (z2 - z1)
            if x < cross:
                inside = not inside
    return inside


def segment_distance(px, pz, ax, az, bx, bz):
    dx, dz = bx - ax, bz - az
    length_sq = dx * dx + dz * dz
    if length_sq <= 1e-12:
        return math.hypot(px - ax, pz - az)
    t = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / length_sq))
    return math.hypot(px - (ax + dx * t), pz - (az + dz * t))


class Canvas:
    def __init__(self, width, height, background):
        self.width = width
        self.height = height
        self.pixels = bytearray(bytes(background) * (width * height))

    def set_pixel(self, x, y, color):
        if 0 <= x < self.width and 0 <= y < self.height:
            offset = (y * self.width + x) * 3
            self.pixels[offset:offset + 3] = bytes(color)

    def fill_polygon(self, points, color):
        if len(points) < 3:
            return
        ys = [point[1] for point in points]
        min_y = max(0, int(math.floor(min(ys))))
        max_y = min(self.height - 1, int(math.ceil(max(ys))))
        xs = [point[0] for point in points]
        min_x = max(0, int(math.floor(min(xs))))
        max_x = min(self.width - 1, int(math.ceil(max(xs))))
        for y in range(min_y, max_y + 1):
            py = y + 0.5
            for x in range(min_x, max_x + 1):
                if point_in_polygon(x + 0.5, py, points):
                    self.set_pixel(x, y, color)

    def stroke(self, points, width, color):
        radius = max(1.0, width * 0.5)
        for index in range(len(points) - 1):
            ax, ay = points[index]
            bx, by = points[index + 1]
            length = math.hypot(bx - ax, by - ay)
            steps = max(1, int(math.ceil(length * 2.0)))
            for step in range(steps + 1):
                t = step / steps
                cx, cy = ax + (bx - ax) * t, ay + (by - ay) * t
                self.disc(cx, cy, radius, color)

    def disc(self, cx, cy, radius, color):
        r = int(math.ceil(radius))
        ix, iy = int(round(cx)), int(round(cy))
        limit = radius * radius
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                if dx * dx + dy * dy <= limit:
                    self.set_pixel(ix + dx, iy + dy, color)

    def ring(self, cx, cy, radius, width, color):
        steps = max(24, int(radius * 6))
        previous = None
        for step in range(steps + 1):
            angle = math.tau * step / steps
            point = (cx + math.cos(angle) * radius, cy + math.sin(angle) * radius)
            if previous is not None:
                self.stroke([previous, point], width, color)
            previous = point

    def rect_outline(self, x0, y0, x1, y1, width, color):
        self.stroke([(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)], width, color)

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


def draw_symbol(canvas, symbol, px, py):
    if symbol == "gate":
        canvas.stroke([(px - 8, py + 8), (px - 8, py - 7), (px, py - 12), (px + 8, py - 7), (px + 8, py + 8)],
                      3, LANDMARK_DARK)
        canvas.stroke([(px - 7, py + 7), (px - 7, py - 6), (px, py - 10), (px + 7, py - 6), (px + 7, py + 7)],
                      1.5, LANDMARK)
    elif symbol == "diamond":
        canvas.disc(px, py, 6.5, LANDMARK_DARK)
        canvas.fill_polygon([(px, py - 6), (px + 6, py), (px, py + 6), (px - 6, py)], LANDMARK)
    elif symbol == "square":
        canvas.disc(px, py, 6.5, LANDMARK_DARK)
        canvas.fill_polygon([(px - 5, py - 5), (px + 5, py - 5), (px + 5, py + 5), (px - 5, py + 5)], LANDMARK)
    elif symbol == "tree":
        canvas.disc(px, py, 8, LANDMARK_DARK)
        canvas.fill_polygon([(px, py - 7), (px + 6, py + 2), (px + 2, py + 2), (px + 2, py + 7),
                             (px - 2, py + 7), (px - 2, py + 2), (px - 6, py + 2)], LANDMARK)
    elif symbol == "altar":
        canvas.disc(px, py, 8, LANDMARK_DARK)
        canvas.ring(px, py, 6, 2, LANDMARK)
        canvas.fill_polygon([(px, py - 6), (px + 4, py), (px, py + 6), (px - 4, py)], LANDMARK)
    elif symbol == "keep":
        canvas.disc(px, py, 8.5, LANDMARK_DARK)
        canvas.fill_polygon([(px - 6, py + 6), (px - 6, py - 3), (px - 3, py - 3), (px - 3, py - 7),
                             (px + 3, py - 7), (px + 3, py - 3), (px + 6, py - 3), (px + 6, py + 6)], LANDMARK)
    elif symbol == "portal":
        canvas.disc(px, py, 8, LANDMARK_DARK)
        canvas.ring(px, py, 5.5, 2, LANDMARK)
        canvas.disc(px, py, 2.4, LANDMARK)
    elif symbol == "skull":
        canvas.disc(px, py, 8, LANDMARK_DARK)
        canvas.disc(px, py - 1, 4.8, LANDMARK)
        canvas.fill_polygon([(px - 3, py + 2), (px + 3, py + 2), (px + 2, py + 6), (px - 2, py + 6)], LANDMARK)
    elif symbol == "spire":
        canvas.disc(px, py, 8, LANDMARK_DARK)
        canvas.fill_polygon([(px, py - 8), (px + 5, py + 5), (px - 5, py + 5)], LANDMARK)
    elif symbol == "crystal":
        canvas.disc(px, py, 8, LANDMARK_DARK)
        canvas.fill_polygon([(px, py - 7), (px + 5, py), (px, py + 7), (px - 5, py)], LANDMARK)
    else:
        canvas.disc(px, py, 6.5, LANDMARK_DARK)
        canvas.disc(px, py, 4.2, LANDMARK)


def render_minimap_png(layout, bounds_m, *, crypt=False, chasm=False, forge=False, frost=False, eclipse=False):
    minimap = layout["minimap"]
    width, height = minimap["width_px"], minimap["height_px"]
    scale = minimap["meters_per_px"]
    if frost:
        canvas = Canvas(width, height, (7, 18, 31))
        paving, corridor, safe = (79, 111, 145), (107, 147, 175), (48, 147, 154)
        road_fill, road_edge, road_center = (112, 153, 185), (158, 214, 235), (244, 215, 157)
        blocked, terrace = (32, 60, 84), (90, 130, 162)
    elif forge:
        canvas = Canvas(width, height, (18, 10, 9))
        paving, corridor, safe = (104, 82, 70), (138, 106, 84), (176, 96, 46)
        road_fill, road_edge, road_center = (150, 112, 78), (226, 150, 62), (255, 208, 128)
        blocked, terrace = (58, 42, 38), (120, 86, 70)
    elif eclipse:
        canvas = Canvas(width, height, (6, 10, 19))
        paving, corridor, safe = (78, 94, 124), (116, 134, 164), (46, 118, 132)
        road_fill, road_edge, road_center = (128, 140, 166), (212, 170, 94), (242, 214, 152)
        blocked, terrace = (42, 54, 78), (92, 108, 138)
    elif chasm:
        canvas = Canvas(width, height, (10, 14, 22))
        paving, corridor, safe = (78, 92, 116), (112, 130, 158), (52, 128, 132)
        road_fill, road_edge, road_center = (118, 128, 152), (190, 162, 98), (214, 196, 156)
        blocked, terrace = (52, 60, 80), (96, 108, 130)
    elif crypt:
        canvas = Canvas(width, height, (11, 15, 25))
        paving, corridor, safe = (80, 92, 120), WALKABLE_CORRIDOR, (60, 136, 143)
        road_fill, road_edge, road_center = (122, 127, 145), (182, 150, 96), (214, 190, 142)
        blocked, terrace = BLOCKED, TERRACE
    else:
        canvas = Canvas(width, height, BACKGROUND)
        paving, corridor, safe = WALKABLE, WALKABLE_CORRIDOR, SAFE_ZONE
        road_fill, road_edge, road_center = ROAD, ROAD_EDGE, (214, 190, 142)
        blocked, terrace = BLOCKED, TERRACE

    def to_px(points):
        return [[minimap["origin_px"][0] + point[0] / scale, minimap["origin_px"][1] + point[1] / scale]
                for point in points]

    # Walkable outline is the base silhouette: camp yard, corridors and arena.
    for area in layout["walkable_areas"]:
        if "polygon_xz" in area:
            canvas.fill_polygon(to_px(area["polygon_xz"]), corridor if area["kind"] == "corridor" else paving)
        else:
            canvas.stroke(to_px(area["points_xz"]), area["width_m"] / scale, corridor)
    canvas.fill_polygon(to_px(layout["safe_zone"]["polygon_xz"]), safe)

    # Blockers and occluder clusters form the terrain and landmark silhouette.
    for occluder in layout["occluders"]:
        px, py = world_to_px(layout, occluder["position_xz"])
        radius = occluder["radius_m"] / scale
        if occluder["kind"] == "terrace":
            canvas.disc(px, py, radius, terrace)
        elif occluder["kind"] == "tree_cluster":
            count = occluder.get("count", 1)
            for index in range(count):
                angle = index * 2.399
                tx = px + math.cos(angle) * radius * 0.55
                ty = py + math.sin(angle) * radius * 0.55
                canvas.disc(tx, ty, max(3.0, 1.6 / scale), TREE)
        elif occluder["kind"] == "rock_cluster":
            canvas.disc(px, py, max(2.5, radius * 0.5), BLOCKED)
        elif occluder["kind"] in ("crystal_cluster", "ice_cluster", "lava_rock", "ruin_cluster", "bone_cluster"):
            canvas.disc(px, py, max(2.5, radius * 0.5), terrace)
        elif occluder["kind"] in ("tree_cluster", "moor_tree", "reed_cluster"):
            canvas.disc(px, py, max(2.5, radius * 0.5), TREE)
    for blocker in layout["blockers"]:
        if blocker["kind"] == "circle":
            px, py = world_to_px(layout, blocker["center_xz"])
            if blocker["id"] in ("block.rock_terrace", "block.root_crown_altar"):
                canvas.disc(px, py, blocker["radius_m"] / scale, blocked if blocker["id"] != "block.rock_terrace" else terrace)
            else:
                canvas.disc(px, py, max(2.0, blocker["radius_m"] / scale), blocked)
        else:
            cx, cz = blocker["center_xz"]
            sx, sz = blocker["size_xz"]
            corners = [[cx - sx * 0.5, cz - sz * 0.5], [cx + sx * 0.5, cz - sz * 0.5],
                       [cx + sx * 0.5, cz + sz * 0.5], [cx - sx * 0.5, cz + sz * 0.5]]
            color = WALL if blocker["id"].startswith("block.orchard_wall_") else blocked
            canvas.fill_polygon(to_px(corners), color)
    # Boss arena frame and orchard clearing accent.
    arena = layout.get("boss_arena")
    if arena is not None:
        half_x, half_z = arena["size_m"][0] * 0.5, arena["size_m"][1] * 0.5
        cx, cz = arena["center_xz"]
        corners = to_px([[cx - half_x, cz - half_z], [cx + half_x, cz - half_z],
                         [cx + half_x, cz + half_z], [cx - half_x, cz + half_z]])
        canvas.stroke(corners + [corners[0]], 2.0, ARENA_LINE)
    for landmark in layout["landmarks"]:
        if landmark["kind"] == "orchard":
            px, py = world_to_px(layout, landmark["position_xz"])
            canvas.ring(px, py, landmark["radius_m"] / scale, 1.4, (150, 151, 96))

    # Roads over the walkable silhouette, then their lighter center line.
    for road in layout["roads"]:
        points = to_px(road["points_xz"])
        canvas.stroke(points, road["width_m"] / scale, road_edge)
        canvas.stroke(points, max(1.5, road["width_m"] / scale - 2.0), road_fill)
        canvas.stroke(points, 1.2, road_center)

    for landmark in layout["landmarks"]:
        px, py = world_to_px(layout, landmark["position_xz"])
        draw_symbol(canvas, landmark["minimap_symbol"], px, py)

    # Four bearing anchors are marked at the frame edge so the base can be
    # checked against world coordinates after any content regeneration.
    for name, edge in (("north", "top"), ("south", "bottom"), ("west", "left"), ("east", "right")):
        anchor = minimap["bearing_anchors"][name]
        px, py = anchor["px"]
        if edge == "top":
            canvas.fill_polygon([(px, 0), (px - 7, 12), (px + 7, 12)], (244, 222, 160))
        elif edge == "bottom":
            canvas.fill_polygon([(px, height - 1), (px - 7, height - 13), (px + 7, height - 13)], (244, 222, 160))
        elif edge == "left":
            canvas.fill_polygon([(0, py), (12, py - 7), (12, py + 7)], (244, 222, 160))
        else:
            canvas.fill_polygon([(width - 1, py), (width - 13, py - 7), (width - 13, py + 7)], (244, 222, 160))
    return canvas.png_bytes()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("bundle", type=Path)
    parser.add_argument("map_id")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    bundle = json.loads(args.bundle.read_text(encoding="utf-8"))
    if args.map_id not in bundle["maps"]:
        parser.exit(1, f"Unknown map {args.map_id}\n")
    record = bundle["maps"][args.map_id]
    if "layout" not in record:
        parser.exit(1, f"Map {args.map_id} has no layout metadata\n")
    if args.map_id == "map.embermoon_city":
        output = (Path(__file__).resolve().parents[2] / "production/art/evernight/minimap.png").read_bytes()
    else:
        output = render_minimap_png(record["layout"], [96, 72],
                                   crypt=args.map_id.startswith("map.bonecrypt_"),
                                   chasm=args.map_id.startswith("map.drowned_mire_"),
                                   frost=args.map_id.startswith("map.frostcrow_keep_"),
                                   forge=args.map_id.startswith("map.cinder_forge_"),
                                   eclipse=args.map_id.startswith("map.abyssal_moonwell_"))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(output)
    if args.map_id == "map.embermoon_city":
        # The rendered city map is a detailed texture: import it with mipmaps
        # (VRAM compressed) so the radar and big map stay clean when minified.
        args.output.with_name(args.output.name + ".import").write_text(IMPORT_TEMPLATE, encoding="utf-8")
    print(f"Wrote minimap {args.map_id} ({len(output)} bytes) to {args.output}")


if __name__ == "__main__":
    main()
