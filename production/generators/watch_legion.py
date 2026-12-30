"""Watch Legion burial halls. XZ metres, cutaway walls outside the playable footprint."""
import math
from collections import defaultdict
from itertools import groupby

import embermoon_landmarks as kit
import map_scene as mesh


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
    # Bake lantern falloff rather than instantiating dozens of dynamic lights on phones.
    builder.ground_colors = []
    for x, _, z in vertices:
        distance_sq = min((x - u) ** 2 + (z - v) ** 2 for u, v in lights)
        warmth = math.exp(-distance_sq / 9)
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


def build(builder, layout, style, rng):
    floor_mesh(builder, layout)
    floor = int(style["id"].rsplit("_", 1)[1])
    seal(builder, -12, 0, 7)
    seal(builder, -33, 0, 4)
    # One to four bronze diamonds at the entrance indicate depth without text.
    for i in range(floor):
        mesh.add_box(builder, "Brass", (-28.6, 0.025, (i - (floor - 1) / 2) * 0.86),
                     (0.44, 0.025, 0.44), math.pi / 4)
    if floor == 4:
        seal(builder, 24, 0, 16, True)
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
    return builder
