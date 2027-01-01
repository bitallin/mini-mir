"""Watch Legion burial halls. XZ metres, cutaway walls outside the playable footprint."""
import math
from collections import defaultdict
from itertools import groupby

import embermoon_landmarks as kit
import map_scene as mesh

SCREEN_RIGHT = (math.cos(math.radians(35.0)), -math.sin(math.radians(35.0)))
SCREEN_UP = (-math.sin(math.radians(35.0)), -math.cos(math.radians(35.0)))


def floor_mesh(builder, layout):
    # Rasterise the union once, so overlapping rooms never create interior walls or z-fighting.
    cells = set()
    for area in layout["walkable_areas"]:
        xs, zs = zip(*area["polygon_xz"])
        assert len(set(xs)) == len(set(zs)) == 2 and all(v % 2 == 0 for v in (*xs, *zs))
        cells.update((x, z) for x in range(int(min(xs)), int(max(xs)), 2)
                     for z in range(int(min(zs)), int(max(zs)), 2))
    vertices, faces, edges = {}, [], defaultdict(list)
    for x, z in sorted(cells):
        faces.append(tuple(vertices.setdefault((x + dx, 0, z + dz), len(vertices))
                           for dx, dz in ((0, 0), (0, 2), (2, 2), (2, 0))))
        for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            if (x + 2 * dx, z + 2 * dz) not in cells:
                edges[dx, dz, x + 1 + dx if dx else z + 1 + dz].append(z if dx else x)
    builder.add("Ground", list(vertices), faces)
    lights = [(x, z) for block in layout["blockers"] if block["kind"] == "circle"
              for x, z in [block["center_xz"]]]
    for (dx, dz, axis), steps in edges.items():
        for _, group in groupby(enumerate(sorted(steps)), lambda item: item[1] - 2 * item[0]):
            run = [n for _, n in group]
            wall(builder, dx, dz, axis, run[0], run[-1] + 2, lights)
    return vertices, lights


def paint_floor(builder, layout, vertices, lights):
    # Bake lantern falloff rather than instantiating dozens of dynamic lights on phones.
    builder.ground_colors = []
    for x, _, z in vertices:
        warmth = max(
            strength * math.exp(-((x - u) ** 2 + (z - v) ** 2) / 9)
            for u, v, strength in ((light[0], light[1], light[2] if len(light) > 2 else 1.0)
                                   for light in lights)
        )
        warmth = min(1.25, warmth)
        road = min(mesh.polyline_distance(x, z, r["points_xz"]) for r in layout["roads"])
        paving = min(1, 0.59 + road * 0.082 + 0.09 * math.sin(x * 0.48 + z * 0.71))
        builder.ground_colors.append((1, warmth, paving, 1))


def wall(b, dx, dz, axis, start, end, lights):
    length = end - start
    mid = (start + end) / 2
    yaw = math.atan2(-dx, -dz)

    def point(t, offset):
        return (axis + dx * offset, t) if dx else (t, axis + dz * offset)

    def bar(mat, t, offset, y, width, height, depth):
        x, z = point(t, offset)
        mesh.add_box(b, mat, (x, y, z), (width, height, depth), yaw)

    bar("DeepStone", mid, 0.55, 0.33, length, 2.8, 0.9)
    bar("StoneLight", mid, 0.55, 1.79, length, 0.18, 1.04)
    bar("Stone", mid, 0.51, 0.23, length, 0.46, 1)
    bar("Brass", mid, 0.04, 1.6, length, 0.055, 0.14)
    bar("Brass", mid, -0.58, 0.012, length, 0.018, 0.08)
    count = max(1, round(length / 4))
    step = length / count
    for i in range(count):
        t = start + (i + 0.5) * step
        bar("Stone", t, 0.11, 1, step - 0.5, 1.1, 0.15)
        bar("DarkStone", t, 0.02, 1.02, step - 0.95, 0.78, 0.08)
        bar("Brass", t, -0.04, 1, 0.22, 0.45, 0.08)
        t = start + i * step
        bar("StoneLight", t, 0.47, 1.05, 0.56, 2.1, 1.12)
        bar("Brass", t, 0.47, 1.94, 0.65, 0.13, 1.2)
        x, z = point(t, 0.46)
        if i % 4 == 1:
            kit.add_lantern_head(b, x, 2.12, z, 1.4)
            lights.append(point(t, -0.8))
        elif i % 4 == 3:
            bar("DarkStone", t, 0.48, 2.55, 0.33, 1.5, 0.33)
            bar("Brass", t, 0.06, 3.16, 1.66, 0.095, 0.12)
            bx, bz = point(t, -0.14)
            kit.add_hanging_banner(b, bx, 3.13, bz, 1.35, 2.4, yaw)


def seal(b, x, z, radius, rays=False):
    for ratio, width in [(1, 0.095), (0.93, 0.05), (0.61, 0.12)]:
        r = radius * ratio
        kit.add_flat_ring(b, "Brass", x, z, r - width, r, 0.026, 64)
    # Shared edge vertices keep the crescent continuous, including at the tips.
    vertices = []
    for i in range(41):
        a = (i / 40 - 0.5) * 3.9
        for r in (0.43, 0.43 - 0.245 * math.cos(a * math.pi / 3.9)):
            vertices.append((x + r * radius * math.sin(a + 0.65), 0.035, z + r * radius * math.cos(a + 0.65)))
    b.add("Brass", vertices, [(i, i + 2, i + 3, i + 1) for i in range(0, 80, 2)])
    for i in range(16):
        a = i * math.pi / 8
        r = radius * 0.78
        size = radius * (0.27 if rays and i % 2 == 0 else 0.075)
        mesh.add_box(b, "Brass", (x + r * math.sin(a), 0.02, z + r * math.cos(a)),
                     (0.12, 0.018, size), a)


def arena_anchor(cx, cz, screen_right, screen_up):
    """Anchor set dressing in camera space so the fixed gameplay lens can read it."""
    return (cx + SCREEN_RIGHT[0] * screen_right + SCREEN_UP[0] * screen_up,
            cz + SCREEN_RIGHT[1] * screen_right + SCREEN_UP[1] * screen_up)


def reliquary_spire(b, x, z, lights, scale=1.0):
    """A gold-caged saint's reliquary with a floating ivory crescent."""
    yaw = math.radians(35.0)
    for y, r, h, mat in ((0.12, 1.42, 0.24, "DarkStone"), (0.34, 1.18, 0.20, "Stone"),
                         (0.55, 0.98, 0.22, "StoneLight")):
        mesh.add_loft(b, mat, [(x, (y - h * 0.5) * scale, z, r * scale, r * scale),
                               (x, (y + h * 0.5) * scale, z, r * scale, r * scale)], 8, math.pi / 8)
    kit.add_band(b, "Brass", x, z, 1.08 * scale, 0.31 * scale, 0.06 * scale, 0.11 * scale, 8, math.pi / 8)
    mesh.add_box(b, "DeepStone", (x, 1.75 * scale, z), (2.25 * scale, 2.2 * scale, 0.34 * scale), yaw=yaw)
    mesh.add_box(b, "Cloth", (x + 0.16 * scale, 1.72 * scale, z + 0.12 * scale),
                 (1.10 * scale, 1.52 * scale, 0.05 * scale), yaw=yaw)
    for side in (-1, 1):
        ox = SCREEN_RIGHT[0] * side * 1.08 * scale
        oz = SCREEN_RIGHT[1] * side * 1.08 * scale
        mesh.add_loft(b, "StoneLight", [(x + ox, 0.52 * scale, z + oz, 0.25 * scale, 0.25 * scale),
                                        (x + ox, 3.55 * scale, z + oz, 0.19 * scale, 0.19 * scale)],
                      8, 0.39)
        kit.add_band(b, "Brass", x + ox, z + oz, 0.24 * scale, 1.10 * scale, 0.045 * scale, 0.9 * scale, 8, 0.39)
        kit.add_band(b, "Brass", x + ox, z + oz, 0.23 * scale, 3.40 * scale, 0.055 * scale, 0.15 * scale, 8, 0.39)
        kit.add_flame_cluster(b, x + ox, 3.66 * scale, z + oz, 0.95 * scale)
    apex = kit.add_pointed_arch(b, "DarkStone", "Brass", x, 2.75 * scale, z + 0.14 * scale,
                                1.18 * scale, 1.38 * scale, 0.36 * scale, 0.68 * scale,
                                yaw=yaw, gem="Flame")
    kit.add_crescent(b, "Brass", (apex[0], apex[1] + 1.05 * scale, apex[2]),
                     1.15 * scale, yaw, thickness=0.11 * scale, depth=0.15 * scale,
                     span=3.35, segments=18, taper=0.86)
    mesh.add_octahedron(b, "BoneLight", (apex[0], apex[1] + 1.08 * scale, apex[2] + 0.03 * scale),
                        0.25 * scale, 0.45 * scale)
    mesh.add_octahedron(b, "Rune", (apex[0], apex[1] + 1.08 * scale, apex[2] + 0.3 * scale),
                        0.11 * scale, 0.2 * scale)
    lights.append((x, z, 1.25))


def ossuary_candelabra(b, x, z, lights, scale=1.0):
    """Low skeletal lamp bank that stays below the HUD's upper-left task panel."""
    mesh.add_loft(b, "Stone", [(x, 0.0, z, 0.72 * scale, 0.62 * scale),
                               (x, 0.23 * scale, z, 0.54 * scale, 0.46 * scale)], 8, math.pi / 8)
    mesh.add_loft(b, "DarkStone", [(x, 0.22 * scale, z, 0.22 * scale, 0.22 * scale),
                                   (x, 2.15 * scale, z, 0.13 * scale, 0.13 * scale)], 8, 0.39)
    kit.add_band(b, "Brass", x, z, 0.18 * scale, 0.38 * scale, 0.04 * scale, 1.45 * scale, 8, 0.39)
    for index, side in enumerate((-1, 0, 1)):
        reach = side * 0.84 * scale
        h = (2.58 if index != 1 else 2.86) * scale
        px = x + SCREEN_RIGHT[0] * reach
        pz = z + SCREEN_RIGHT[1] * reach
        if side:
            mesh.add_taper(b, "Bone", [(x, 1.78 * scale, z),
                                       (x + SCREEN_RIGHT[0] * reach * 0.55, 2.34 * scale, z + SCREEN_RIGHT[1] * reach * 0.55),
                                       (px, h - 0.25 * scale, pz)], [0.12 * scale, 0.095 * scale, 0.055 * scale], 6)
        mesh.add_loft(b, "Brass", [(px, h - 0.33 * scale, pz, 0.12 * scale, 0.12 * scale),
                                   (px, h - 0.20 * scale, pz, 0.25 * scale, 0.25 * scale),
                                   (px, h - 0.10 * scale, pz, 0.21 * scale, 0.21 * scale)], 8, 0.39)
        kit.add_flame_cluster(b, px, h - 0.10 * scale, pz, 1.05 * scale)
    for side in (-1, 1):
        a = side * 0.65
        mesh.add_taper(b, "Bone", [(x + math.cos(a) * 0.4 * scale, 0.1 * scale, z + math.sin(a) * 0.4 * scale),
                                   (x + math.cos(a) * 0.82 * scale, 0.8 * scale, z + math.sin(a) * 0.82 * scale),
                                   (x + math.cos(a) * 0.62 * scale, 1.42 * scale, z + math.sin(a) * 0.62 * scale)],
                       [0.13 * scale, 0.10 * scale, 0.035 * scale], 6)
    lights.append((x, z, 1.45))


def dress_boss_arena(b, cx, cz, lights):
    # A bespoke sanctuary dial replaces the empty sea of flagstones around Morgen.
    for radius, width, mat, y in ((10.45, 0.20, "Brass", 0.028), (9.78, 0.085, "Brass", 0.03),
                                  (7.65, 0.065, "Rune", 0.032)):
        kit.add_flat_ring(b, mat, cx, cz, radius - width, radius, y, 64)
    for index in range(12):
        angle = math.tau * index / 12 + math.pi / 12
        px = cx + math.cos(angle) * 9.12
        pz = cz + math.sin(angle) * 9.12
        mesh.add_box(b, "StoneLight", (px, 0.042, pz), (0.42, 0.045, 1.08), -angle)
        mesh.add_box(b, "Brass", (px, 0.056, pz), (0.13, 0.028, 0.74), -angle)
        mesh.add_octahedron(b, "Cloth", (px, 0.15, pz), 0.19, 0.12)
    # Right-hand hero prop and low left-hand candle bank remain outside every boss nova.
    rx, rz = arena_anchor(cx, cz, 7.15, -0.15)
    reliquary_spire(b, rx, rz, lights, scale=0.93)
    lx, lz = arena_anchor(cx, cz, -6.2, -2.15)
    ossuary_candelabra(b, lx, lz, lights, scale=0.86)
    # Low candle and bone caches articulate the rim without creating tall visual blockers.
    for right, up, kind in ((-5.4, 4.25, "candle"), (5.3, 4.05, "candle"),
                            (-8.6, 1.35, "bones"), (8.55, -1.45, "bones")):
        px, pz = arena_anchor(cx, cz, right, up)
        if kind == "candle":
            for index in range(4):
                ox = (index - 1.5) * 0.27
                h = 0.7 + (index % 2) * 0.35
                cxp = px + ox
                mesh.add_loft(b, "Bone", [(cxp, 0.02, pz, 0.075, 0.075),
                                          (cxp, h * 0.7, pz, 0.055, 0.055)], 6, index * 0.4)
                kit.add_flame_cluster(b, cxp, h, pz, 0.44)
            lights.append((px, pz, 0.7))
        else:
            for index in range(5):
                angle = index * 1.17
                mesh.add_taper(b, "Bone", [(px + math.cos(angle) * 0.28, 0.08, pz + math.sin(angle) * 0.28),
                                           (px + math.cos(angle) * 0.95, 0.22 + 0.1 * (index % 2),
                                            pz + math.sin(angle) * 0.95)],
                               [0.12, 0.035], 5)
            mesh.add_octahedron(b, "BoneLight", (px, 0.46, pz), 0.30, 0.48)
            mesh.add_box(b, "Brass", (px, 0.16, pz), (0.62, 0.16, 0.46), yaw=0.2)
    # Four subdued grave lamps mark the outer compass points and warm the rim in the shader.
    for angle in (0.2, 1.72, 3.34, 4.86):
        px, pz = cx + math.cos(angle) * 10.05, cz + math.sin(angle) * 10.05
        mesh.add_loft(b, "DarkStone", [(px, 0.0, pz, 0.28, 0.28), (px, 0.64, pz, 0.16, 0.16)], 8, 0.39)
        kit.add_flame_cluster(b, px, 0.70, pz, 0.72)
        lights.append((px, pz, 0.55))


def build(builder, layout, style, rng):
    floor_vertices, lights = floor_mesh(builder, layout)
    floor = int(style["id"].rsplit("_", 1)[1])
    seal(builder, -12, 0, 7)
    seal(builder, -33, 0, 4)
    # One to four bronze diamonds at the entrance indicate depth without text.
    for i in range(floor):
        mesh.add_box(builder, "Brass", (-28.6, 0.025, (i - (floor - 1) / 2) * 0.86),
                     (0.44, 0.025, 0.44), math.pi / 4)
    if floor == 4:
        seal(builder, 24, 0, 16, True)
        dress_boss_arena(builder, 24, 0, lights)
    if floor == 1:
        for x, z in [(32, 0), (-10, 36), (56, -36)]:
            seal(builder, x, z, 5)
    if floor in (2, 3):
        for sign in (-1, 1):
            for width, offset in [(0.13, 6), (0.055, 6.42)]:
                mesh.add_box(builder, "Brass", (27, 0.015, sign * offset), (76, 0.018, width))
        for x in (8, 32, 56):
            seal(builder, x, 0, 3.9)
    if floor == 3:
        for sign in (-1, 1):
            for x in (-44, 0, 44):
                kit.add_square_band(builder, "Brass", (x, sign * 25), 10, 0.02, 0.13, 0.022)
                kit.add_square_band(builder, "Brass", (x, sign * 25), 3, 0.02, 0.1, 0.022)
    for block in layout["blockers"]:
        x, z = block["center_xz"]
        if block["kind"] == "circle":
            for y, r, h, mat in [(0.16, 1, 0.32, "StoneLight"), (0.39, 0.86, 0.14, "Brass"),
                                  (1.28, 0.71, 1.64, "DarkStone"), (2.2, 0.84, 0.2, "StoneLight"),
                                  (2.37, 0.72, 0.14, "Brass")]:
                mesh.add_loft(builder, mat, [(x, y - h / 2, z, r, r), (x, y + h / 2, z, r, r)], 8, 0.39)
            kit.add_flame_cluster(builder, x, 2.42, z, 1.55)
            kit.add_hanging_banner(builder, x, 2.16, z + 0.71, 0.94, 1.51, 0)
            continue
        if block["id"].startswith("block.parapet_"):
            for y, w, h, mat in [(0.65, 1.8, 1.3, "DarkStone"), (1.33, 2, 0.13, "Brass"),
                                  (1.48, 1.96, 0.17, "StoneLight")]:
                mesh.add_box(builder, mat, (x, y, z), (w, h, 12))
            for sign in (-1, 1):
                kit.add_lantern_head(builder, x, 1.56, z + sign * 5, 1.6)
            continue
        size = block["size_xz"][0]
        if floor == 2:
            kit.add_mausoleum(builder, x, z, 5.55, 5, rng)
            for dz in (-5.4, -3, 0, 3, 5.4):
                kit.add_pointed_arch(builder, "Brass", "Brass", x, 3.59, z + dz, 4.95, 2.5, 0.14, 0.16)
            mesh.add_box(builder, "Brass", (x, 6.15, z), (0.42, 0.28, 11.4))
            kit.add_crescent(builder, "Brass", (x, 7.87, z), 1.55, 0, 0.33, 0.19, 3.9, 22, 0.94)
            for dx in (-4.8, 4.8):
                kit.add_hanging_banner(builder, x + dx, 3.55, z + 5.72, 1.32, 2.8, 0)
        else:
            for y, scale, height, mat in [(0.19, 1, 0.38, "Stone"), (0.45, 0.9, 0.18, "Brass"),
                                          (0.8, 0.84, 0.56, "DarkStone"), (1.15, 0.9, 0.16, "StoneLight")]:
                mesh.add_box(builder, mat, (x, y, z), (size * scale, height, size * scale))
            if floor == 3:
                mesh.add_box(builder, "Brass", (x, 3, z), (0.16, 5, 0.16))
                mesh.add_box(builder, "Brass", (x, 5.25, z), (3.2, 0.12, 0.16))
                kit.add_hanging_banner(builder, x, 5.2, z + 0.16, 2.9, 3.6, 0)
            else:
                if floor == 4 and z < 0:
                    for i in range(-4, 5):
                        px = x + i * 1.03
                        h = 8 - abs(i) * 0.78
                        mesh.add_box(builder, "DarkStone", (px, h / 2, z - 3), (0.98, h, 1.1))
                        mesh.add_box(builder, "Brass", (px, h, z - 3), (1.02, 0.18, 1.14))
                        mesh.add_box(builder, "Brass", (px, h / 2, z - 2.4), (0.11, h, 0.15))
                    for sx in (-3.2, 3.2):
                        kit.add_hanging_banner(builder, x + sx, 5.35, z - 2.13, 1.42, 3.8, 0)
                    kit.add_flame_cluster(builder, x, 1.3, z + 2, 3)
                kit.add_crescent(builder, "Brass", (x, 1.4 + size * 0.32, z), size * 0.32, 0,
                                 thickness=size * 0.085, depth=0.38, span=3.9, segments=22, taper=0.94)
                for sign in (-1, 1):
                    kit.add_lantern_pillar(builder, x + sign * size * 0.38, z, size * 0.54)
    paint_floor(builder, layout, floor_vertices, lights)
    return builder
