"""Bone Chasm (蚀骨深渊) scenes. XZ metres, cutaway cliffs outside the walkable cells.

Walkable primitives are even-metre rectangles. Plateau cells and bridge cells
are rasterised together so the rendered floor equals the navigation union; any
other cell is open rift with cliff faces, mist and giant bones below.
"""
import math
from collections import defaultdict, deque
from itertools import groupby

import embermoon_landmarks as kit
import map_scene as mesh

CELL = 2
ABYSS_Y = -7.6
SCREEN_RIGHT = (math.cos(math.radians(35.0)), -math.sin(math.radians(35.0)))
SCREEN_UP = (-math.sin(math.radians(35.0)), -math.cos(math.radians(35.0)))


def rect_bounds(area):
    xs = [point[0] for point in area["polygon_xz"]]
    zs = [point[1] for point in area["polygon_xz"]]
    assert len(set(xs)) == 2 and len(set(zs)) == 2 and all(v % 2 == 0 for v in (*xs, *zs))
    return int(min(xs)), int(min(zs)), int(max(xs)), int(max(zs))


def area_cells(area):
    x0, z0, x1, z1 = rect_bounds(area)
    return [(x, z) for x in range(x0, x1, CELL) for z in range(z0, z1, CELL)]


def split_cells(layout):
    plateau, bridge = set(), set()
    for area in layout["walkable_areas"]:
        (bridge if area["kind"] == "corridor" else plateau).update(area_cells(area))
    return plateau, bridge - plateau


# ---------------------------------------------------------------------------
# Floor, cliffs and stone bridges
# ---------------------------------------------------------------------------

def floor_mesh(builder, layout):
    plateau, bridge = split_cells(layout)
    cells = plateau | bridge
    depth = {}
    queue = deque()
    for cell in sorted(cells):
        x, z = cell
        if any((x + dx, z + dz) not in cells for dx, dz in ((CELL, 0), (-CELL, 0), (0, CELL), (0, -CELL))):
            depth[cell] = 0
            queue.append(cell)
    while queue:
        x, z = queue.popleft()
        for dx, dz in ((CELL, 0), (-CELL, 0), (0, CELL), (0, -CELL)):
            nxt = (x + dx, z + dz)
            if nxt in cells and nxt not in depth:
                depth[nxt] = depth[(x, z)] + 1
                queue.append(nxt)
    vertices, faces = {}, []
    for x, z in sorted(cells):
        faces.append(tuple(vertices.setdefault((x + dx, 0, z + dz), len(vertices))
                           for dx, dz in ((0, 0), (0, CELL), (CELL, CELL), (CELL, 0))))
    builder.add("Ground", list(vertices), faces)
    return {"plateau": plateau, "bridge": bridge, "cells": cells, "depth": depth,
            "order": list(vertices)}


def paint_ground(builder, layout, info, lights):
    """Bake paving/road/earth weights and warm lantern pools into vertex colours."""
    cells, bridge, depth = info["cells"], info["bridge"], info["depth"]
    roads = [(road["points_xz"], road["width_m"] * 0.5) for road in layout["roads"]]
    colors = []
    for (x, _y, z) in info["order"]:
        touching = [(x - dx, z - dz) for dx, dz in ((0, 0), (CELL, 0), (0, CELL), (CELL, CELL))
                    if (x - dx, z - dz) in cells]
        if len(touching) < 4:
            red, blue = 0.04, 0.10
        else:
            red_sum = blue_sum = 0.0
            for cell in touching:
                if cell in bridge:
                    red_c = 1.0
                    blue_c = 0.16 + 0.04 * math.sin(cell[0] * 0.9 + cell[1] * 0.7)
                else:
                    interior = min(1.0, (depth[cell] + 0.5) / 1.8)
                    road_in = 0.0
                    for points, half in roads:
                        d = mesh.polyline_distance(x, z, points)
                        road_in = max(road_in, max(0.0, 1.0 - max(0.0, d - half) / 1.5))
                    red_c = min(1.0, interior ** 1.4 * 1.25)
                    blue_c = interior * max(0.0, 0.97 - 0.86 * road_in + 0.04 * math.sin(x * 0.41 + z * 0.33))
                red_sum += red_c
                blue_sum += blue_c
            red, blue = red_sum / 4.0, blue_sum / 4.0
        warmth = 0.0
        for lx, lz, strength in lights:
            warmth += strength * math.exp(-((x - lx) ** 2 + (z - lz) ** 2) / 12.0)
        colors.append((red, min(1.0, warmth), min(1.0, blue), 1.0))
    builder.ground_colors = colors


def edge_box(b, mat, axis, line, sign, along, offset, y, length, height, thickness):
    if axis == "x":
        mesh.add_box(b, mat, (line + sign * offset, y, along), (thickness, height, length))
    else:
        mesh.add_box(b, mat, (along, y, line + sign * offset), (length, height, thickness))


def edge_xz(axis, line, sign, along, offset):
    return (line + sign * offset, along) if axis == "x" else (along, line + sign * offset)


def cliff_run(b, axis, line, sign, start, end, rng):
    length = end - start
    mid = (start + end) * 0.5
    edge_box(b, "DarkStone", axis, line, sign, mid, 0.34, -0.95, length, 1.1, 0.5)
    edge_box(b, "DeepStone", axis, line, sign, mid, 0.62, -2.9, length, 2.6, 0.7)
    edge_box(b, "DeepStone", axis, line, sign, mid, 0.95, -5.85, length, 3.3, 0.9)
    edge_box(b, "Rock", axis, line, sign, mid, 0.16, -0.2, length, 0.44, 0.42)
    count = max(1, round(length / 5.0))
    for i in range(count + 1):
        t = min(max(start + length * i / count, start + 0.45), end - 0.45)
        edge_box(b, "Rock", axis, line, sign, t, 0.55, -1.15, 0.85, 2.0, 0.6)
        edge_box(b, "DeepStone", axis, line, sign, t, 0.85, -4.4, 0.75, 2.4, 0.6)
    cursor = start + rng.uniform(0.4, 1.2)
    while cursor < end - 0.4:
        px, pz = edge_xz(axis, line, sign, cursor, rng.uniform(0.3, 0.72))
        h = rng.uniform(0.35, 1.15)
        if rng.random() < 0.3:
            mesh.add_taper(b, "Bone", [
                (px, 0.0, pz),
                (px + rng.uniform(-0.2, 0.2), h * 0.6, pz + rng.uniform(-0.2, 0.2)),
                (px + rng.uniform(-0.4, 0.4), h * 1.1, pz + rng.uniform(-0.4, 0.4)),
            ], [rng.uniform(0.1, 0.16), 0.07, 0.02], 5)
        else:
            mesh.add_loft(b, "Rock" if rng.random() < 0.6 else "DarkStone", [
                (px, -0.2, pz, rng.uniform(0.32, 0.5), rng.uniform(0.28, 0.44)),
                (px + rng.uniform(-0.15, 0.15), h * 0.55, pz + rng.uniform(-0.15, 0.15),
                 rng.uniform(0.2, 0.32), rng.uniform(0.18, 0.28)),
                (px + rng.uniform(-0.25, 0.25), h, pz + rng.uniform(-0.25, 0.25), 0.04, 0.04),
            ], 5, rng.uniform(0, 1), 0.15, rng)
        cursor += rng.uniform(1.6, 3.2)
    # Outer rim outcrops and bone spurs break the cell-grid silhouette.
    if axis == "x":
        yaw_out = 0.0 if sign > 0 else math.pi
    else:
        yaw_out = math.pi * 0.5 if sign > 0 else -math.pi * 0.5
    cursor = start + rng.uniform(0.2, 0.9)
    while cursor < end - 0.3:
        out = rng.uniform(0.75, 1.65)
        px, pz = edge_xz(axis, line, sign, cursor, out)
        h = rng.uniform(0.9, 2.4)
        lean = rng.uniform(0.25, 0.7)
        ox, oz = (sign * lean, 0.0) if axis == "x" else (0.0, sign * lean)
        mat = "Rock" if rng.random() < 0.55 else "DarkStone"
        mesh.add_loft(b, mat, [
            (px, -0.9, pz, rng.uniform(0.55, 0.95), rng.uniform(0.5, 0.85)),
            (px + ox * 0.5, -0.9 + h * 0.55, pz + oz * 0.5, rng.uniform(0.38, 0.66), rng.uniform(0.34, 0.6)),
            (px + ox, -0.9 + h, pz + oz, 0.08, 0.07),
        ], 5, rng.uniform(0, 1), 0.18, rng)
        if rng.random() < 0.32:
            bx, bz = edge_xz(axis, line, sign, cursor + rng.uniform(-0.6, 0.6), rng.uniform(0.35, 0.7))
            add_tusk(b, bx, bz, -1.2, yaw_out, rng.uniform(2.6, 4.4), rng.uniform(1.2, 2.2),
                     rng.uniform(0.16, 0.26), rng)
        cursor += rng.uniform(1.8, 3.4)


def parapet_run(b, axis, line, sign, start, end, rng, lights):
    length = end - start
    mid = (start + end) * 0.5
    edge_box(b, "StoneLight", axis, line, sign, mid, 0.16, 0.28, length, 0.56, 0.3)
    edge_box(b, "DarkStone", axis, line, sign, mid, 0.16, 0.6, length, 0.1, 0.4)
    edge_box(b, "Brass", axis, line, sign, mid, 0.33, 0.42, length, 0.09, 0.07)
    edge_box(b, "DarkStone", axis, line, sign, mid, 0.1, -0.42, length, 0.7, 0.42)
    edge_box(b, "Brass", axis, line, sign, mid, 0.2, -0.84, length, 0.1, 0.3)
    count = max(2, round(length / 3.2) + 1)
    for i in range(count):
        t = start + 0.22 + (length - 0.44) * i / (count - 1)
        edge_box(b, "Stone", axis, line, sign, t, 0.2, 0.44, 0.46, 0.88, 0.46)
        edge_box(b, "Brass", axis, line, sign, t, 0.2, 0.93, 0.54, 0.1, 0.54)
        if i % 2 == 0:
            px, pz = edge_xz(axis, line, sign, t, 0.2)
            edge_box(b, "Brass", axis, line, sign, t, 0.2, 1.06, 0.08, 0.2, 0.08)
            kit.add_lantern_head(b, px, 1.24, pz, 1.15)
            lights.append((px, pz, 0.9))


def boundary_edges(b, cells, bridge, rng, lights):
    runs = defaultdict(list)
    for x, z in cells:
        for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            if (x + CELL * dx, z + CELL * dz) in cells:
                continue
            if dx:
                runs[("x", x + CELL if dx > 0 else x, dx, (x, z) in bridge)].append(z)
            else:
                runs[("z", z + CELL if dz > 0 else z, dz, (x, z) in bridge)].append(x)
    for (axis, line, sign, is_bridge), steps in sorted(runs.items()):
        for _, group in groupby(enumerate(sorted(steps)), lambda item: item[1] - CELL * item[0]):
            run = [step for _, step in group]
            start, end = run[0], run[-1] + CELL
            if is_bridge:
                parapet_run(b, axis, line, sign, start, end, rng, lights)
            else:
                cliff_run(b, axis, line, sign, start, end, rng)


def bridge_understructure(b, layout, bridge):
    for area in layout["walkable_areas"]:
        if area["kind"] != "corridor":
            continue
        cells = [cell for cell in area_cells(area) if cell in bridge]
        if not cells:
            continue
        x0 = min(cell[0] for cell in cells)
        z0 = min(cell[1] for cell in cells)
        x1 = max(cell[0] for cell in cells) + CELL
        z1 = max(cell[1] for cell in cells) + CELL
        ax0, az0, ax1, az1 = rect_bounds(area)
        along_x = (ax1 - ax0) >= (az1 - az0)
        length = (x1 - x0) if along_x else (z1 - z0)
        width = (z1 - z0) if along_x else (x1 - x0)
        cx, cz = (x0 + x1) * 0.5, (z0 + z1) * 0.5

        def put(mat, u, v, y, along_len, height, across_len):
            if along_x:
                mesh.add_box(b, mat, (cx + u, y, cz + v), (along_len, height, across_len))
            else:
                mesh.add_box(b, mat, (cx + v, y, cz + u), (across_len, height, along_len))

        for side in (-1, 1):
            v = side * (width * 0.5 - 0.24)
            for index in range(5):
                q = (index - 2) / 2.0
                put("DarkStone", q * length * 0.4, v, -0.66 - 1.05 * q * q, length * 0.23, 0.44, 0.34)
            for index in range(3):
                q = (index - 1) * 0.72
                put("Brass", q * length * 0.3, side * (width * 0.5 - 0.06), -0.34, 0.14, 0.16, 0.06)
        for q in (-0.24, 0.24):
            put("DarkStone", q * length, 0.0, (ABYSS_Y - 0.55) * 0.5, 0.95, abs(ABYSS_Y) - 0.55, width - 0.5)
            put("DeepStone", q * length, 0.0, ABYSS_Y + 0.55, 1.4, 1.3, width + 0.2)
            put("StoneLight", q * length, 0.0, -0.5, 1.25, 0.2, width - 0.1)


# ---------------------------------------------------------------------------
# Giant bones
# ---------------------------------------------------------------------------

def add_vertebra(b, x, y, z, radius, rng, spike=True):
    mesh.add_loft(b, "Bone", [
        (x, y - radius * 0.75, z, radius * 0.82, radius * 0.82),
        (x, y, z, radius, radius),
        (x, y + radius * 0.7, z, radius * 0.72, radius * 0.72),
    ], 7, rng.uniform(0, 1))
    if spike:
        h = radius * 1.4
        mesh.add_taper(b, "BoneLight", [
            (x, y + radius * 0.4, z),
            (x + rng.uniform(-0.08, 0.08), y + radius * 0.5 + h * 0.6, z + rng.uniform(-0.08, 0.08)),
            (x + rng.uniform(-0.16, 0.16), y + radius * 0.5 + h, z + rng.uniform(-0.16, 0.16)),
        ], [radius * 0.36, radius * 0.22, 0.02], 5)


def add_ribcage(b, x, z, base_y, length, width, height, yaw, rng, ribs=6, scale=1.0):
    """A spine rising from the rift with paired ribs curling around an empty chest."""
    ax, az = math.cos(yaw), math.sin(yaw)
    sx, sz = -math.sin(yaw), math.cos(yaw)
    samples = 9
    spine = []
    for i in range(samples):
        t = i / (samples - 1)
        spine.append((t, x + ax * (t - 0.5) * length, base_y + height * (t ** 1.45), z + az * (t - 0.5) * length))
    for t, px, py, pz in spine:
        add_vertebra(b, px, py, pz, (0.5 - 0.24 * t) * scale, rng, spike=t > 0.2)
    for i in range(ribs):
        t = (i + 0.55) / (ribs + 0.1)
        idx = min(samples - 2, int(t * (samples - 1)))
        f = t * (samples - 1) - idx
        _, x0, y0, z0 = spine[idx]
        _, x1, y1, z1 = spine[idx + 1]
        bx, by, bz = x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, z0 + (z1 - z0) * f
        r0 = (0.32 - 0.11 * t) * scale
        for side in (-1, 1):
            pts = [
                (bx, by, bz),
                (bx + sx * side * width * 0.30, by + height * 0.10, bz + sz * side * width * 0.30),
                (bx + sx * side * width * 0.54, by + height * 0.09, bz + sz * side * width * 0.54),
                (bx + sx * side * width * 0.64, by - height * 0.06, bz + sz * side * width * 0.64),
                (bx + sx * side * width * 0.58, by - height * 0.20, bz + sz * side * width * 0.58),
                (bx + sx * side * width * 0.44, by - height * 0.29, bz + sz * side * width * 0.44),
            ]
            radii = [r0, r0 * 0.95, r0 * 0.82, r0 * 0.66, r0 * 0.46, r0 * 0.2]
            mesh.add_taper(b, "Bone", pts, radii, 6)
            mesh.add_octahedron(b, "BoneLight", pts[-1], r0 * 0.34, r0 * 0.5)


def add_tusk(b, x, z, base_y, yaw, height, reach, thickness, rng, material="Bone", sides=7):
    """A giant curved rib/tusk rising from the rift and curling toward yaw."""
    fx, fz = math.cos(yaw), math.sin(yaw)
    points = []
    for i in range(6):
        t = i / 5.0
        points.append((x + fx * reach * (t ** 1.7), base_y + height * (t ** 0.85), z + fz * reach * (t ** 1.7)))
    radii = [max(0.05, thickness * (1.0 - 0.92 * (i / 5.0) ** 1.25)) for i in range(6)]
    mesh.add_taper(b, material, points, radii, sides)
    mesh.add_loft(b, "BoneDark", [
        (x, base_y - 0.4, z, thickness * 1.28, thickness * 1.12),
        (x, base_y + 0.4, z, thickness * 1.06, thickness * 0.96),
    ], sides)


def add_bone_tree(b, x, y, z, height, rng):
    """A pale dead tree woven from bone behind the sanctum altar."""
    mesh.add_taper(b, "BoneDark", [
        (x, y, z),
        (x + rng.uniform(-0.25, 0.25), y + height * 0.36, z + rng.uniform(-0.2, 0.2)),
        (x + rng.uniform(-0.5, 0.5), y + height * 0.66, z + rng.uniform(-0.3, 0.3)),
    ], [0.62, 0.4, 0.2], 7)
    crown = (x, y + height * 0.66, z)
    for i in range(9):
        ang = i * math.tau / 9 + rng.uniform(-0.35, 0.35)
        tilt = rng.uniform(0.45, 0.95)
        length = height * rng.uniform(0.42, 0.68)
        mid = (crown[0] + math.cos(ang) * length * 0.42, crown[1] + length * 0.34,
               crown[2] + math.sin(ang) * length * 0.42)
        tip = (crown[0] + math.cos(ang) * length * (0.75 + tilt * 0.25),
               crown[1] + length * (0.55 + tilt * 0.45),
               crown[2] + math.sin(ang) * length * (0.75 + tilt * 0.25))
        mesh.add_taper(b, "Bone", [(crown[0], crown[1] - 0.2, crown[2]), mid, tip], [0.2, 0.12, 0.025], 5)
        fork = (mid[0] + math.cos(ang + 0.8) * length * 0.36, mid[1] + length * 0.38,
                mid[2] + math.sin(ang + 0.8) * length * 0.36)
        mesh.add_taper(b, "BoneLight", [mid, fork], [0.09, 0.02], 4)
    mesh.add_octahedron(b, "Star", (crown[0], crown[1] + 0.3, crown[2]), 0.22, 0.5)


def add_crystal_cluster(b, x, y, z, height, rng, material="Crystal", glowing="Star"):
    mesh.add_loft(b, "Rock", [
        (x, y, z, height * 0.42, height * 0.36),
        (x, y + height * 0.16, z, height * 0.3, height * 0.26),
        (x, y + height * 0.24, z, height * 0.08, height * 0.08),
    ], 7, rng.uniform(0, 1), 0.16, rng)
    for index in range(5):
        angle = index * math.tau / 5 + rng.uniform(-0.45, 0.45)
        ring = 0.0 if index == 0 else rng.uniform(0.26, 0.62) * max(height * 0.34, 0.55)
        px, pz = x + math.cos(angle) * ring, z + math.sin(angle) * ring
        shard_h = height * (1.0 if index == 0 else rng.uniform(0.42, 0.78))
        tilt = 0.0 if index == 0 else rng.uniform(0.14, 0.4)
        tx, tz = px + math.cos(angle) * tilt * shard_h, pz + math.sin(angle) * tilt * shard_h
        width = shard_h * (0.17 if index == 0 else 0.13)
        mesh.add_loft(b, material, [
            (px, y, pz, width, width),
            (px + (tx - px) * 0.5, y + shard_h * 0.62, pz + (tz - pz) * 0.5, width * 0.8, width * 0.74),
            (tx, y + shard_h, tz, 0.02, 0.02),
        ], 5, phase=angle)
    mesh.add_octahedron(b, glowing, (x, y + height * 0.66, z), max(height * 0.15, 0.13), height * 0.24)


def seal(b, x, z, radius, rays=False, y=0.028):
    width = max(0.7, radius / 7.0)
    for ratio, w in [(1, 0.095), (0.93, 0.05), (0.61, 0.12)]:
        r = radius * ratio
        kit.add_flat_ring(b, "Brass", x, z, r - w * width, r, y, 64)
    vertices = []
    for i in range(41):
        a = (i / 40 - 0.5) * 3.9
        for r in (0.43, 0.43 - 0.245 * math.cos(a * math.pi / 3.9)):
            vertices.append((x + r * radius * math.sin(a + 0.65), y + 0.008, z + r * radius * math.cos(a + 0.65)))
    b.add("Brass", vertices, [(i, i + 2, i + 3, i + 1) for i in range(0, 80, 2)])
    for i in range(16):
        a = i * math.pi / 8
        r = radius * 0.78
        size = radius * (0.27 if rays and i % 2 == 0 else 0.075)
        mesh.add_box(b, "Brass", (x + r * math.sin(a), y * 0.8, z + r * math.cos(a)),
                     (0.12 * width, 0.018, size), a)


# ---------------------------------------------------------------------------
# Landmarks and props
# ---------------------------------------------------------------------------

def rib_pillar(b, x, z, rng, lights, height=3.4):
    mesh.add_loft(b, "StoneLight", [(x, 0.0, z, 0.54, 0.54), (x, 0.3, z, 0.42, 0.42)], 8, 0.39)
    mesh.add_loft(b, "Stone", [(x, 0.3, z, 0.34, 0.34), (x, height * 0.56, z, 0.26, 0.26)], 8, 0.39)
    kit.add_band(b, "Brass", x, z, 0.3, height * 0.56, 0.05, 0.14, 8, 0.39)
    mesh.add_loft(b, "DarkStone", [(x, height * 0.56, z, 0.24, 0.24), (x, height * 0.76, z, 0.32, 0.32)], 8, 0.39)
    mesh.add_loft(b, "Brass", [(x, height * 0.76, z, 0.3, 0.3), (x, height * 0.82, z, 0.4, 0.4),
                               (x, height * 0.86, z, 0.24, 0.24)], 8, 0.39)
    kit.add_flame_cluster(b, x, height * 0.84, z, 1.05)
    for i in range(3):
        a = i * math.tau / 3 + 0.6
        pts = [
            (x + math.cos(a) * 0.4, 0.1, z + math.sin(a) * 0.4),
            (x + math.cos(a) * 0.62, height * 0.36, z + math.sin(a) * 0.62),
            (x + math.cos(a) * 0.46, height * 0.66, z + math.sin(a) * 0.46),
        ]
        mesh.add_taper(b, "Bone", pts, [0.1, 0.085, 0.03], 5)
    lights.append((x, z, 1.0))


def build_altar(b, x, z, radius, rng, lights):
    for y, h, k, mat in [(0.16, 0.32, 1.0, "Stone"), (0.44, 0.24, 0.88, "DarkStone"),
                         (0.68, 0.24, 0.72, "StoneLight"), (0.9, 0.2, 0.56, "DarkStone")]:
        mesh.add_loft(b, mat, [(x, y - h / 2, z, radius * k, radius * k),
                               (x, y + h / 2, z, radius * k, radius * k)], 8, 0.39)
    kit.add_band(b, "Brass", x, z, radius * 0.6, 0.98, 0.07, 0.14, 8, 0.39)
    for i in range(8):
        a = 0.39 + i * math.tau / 8
        px, pz = x + math.cos(a) * radius * 0.93, z + math.sin(a) * radius * 0.93
        if i % 2 == 0:
            mesh.add_taper(b, "Bone", [
                (px, 0.05, pz),
                (px + math.cos(a) * radius * 0.16, 1.15, pz + math.sin(a) * radius * 0.16),
                (px + math.cos(a) * radius * 0.3, 2.15, pz + math.sin(a) * radius * 0.3),
                (px - math.cos(a) * radius * 0.02, 3.2, pz - math.sin(a) * radius * 0.02),
            ], [0.16, 0.13, 0.09, 0.03], 6)
        else:
            mesh.add_octahedron(b, "BoneLight", (px, 0.62, pz), 0.14, 0.34)
    kit.add_brazier(b, x, z, height=0.98, scale=1.15, base_material="DeepStone")
    lights.append((x, z, 1.4))


def build_shrine(b, x, z, radius, height, rng, lights):
    r = radius
    for y, h, k, mat in [(0.16, 0.32, 1.0, "Stone"), (0.4, 0.2, 0.82, "StoneLight"),
                         (0.58, 0.16, 0.66, "DarkStone")]:
        mesh.add_loft(b, mat, [(x, y - h / 2, z, r * k, r * k), (x, y + h / 2, z, r * k, r * k)], 8, 0.39)
    top = max(height * 0.84, 2.3)
    mesh.add_loft(b, "DarkStone", [(x, 0.62, z, r * 0.34, r * 0.3), (x, top * 0.58, z, r * 0.26, r * 0.24),
                                   (x, top, z, r * 0.14, r * 0.14)], 4, 0.785)
    mesh.add_box(b, "Brass", (x, top * 0.56, z), (r * 0.62, 0.13, r * 0.62), yaw=0.785)
    kit.add_crescent(b, "Brass", (x, top + 0.46, z), 0.46 * (r / 1.5), 0.0, 0.06, 0.09, 2.6, 8, 0.55)
    for i in range(4):
        a = i * math.pi * 0.5 + 0.785
        mesh.add_box(b, "Rune", (x + math.cos(a) * r * 0.3, top * 0.5, z + math.sin(a) * r * 0.3), (0.09, 0.34, 0.09))
        mesh.add_octahedron(b, "Star", (x + math.cos(a) * r * 0.55, top + 0.12, z + math.sin(a) * r * 0.55), 0.09, 0.2)
    for side in (-1, 1):
        mesh.add_taper(b, "Bone", [(x + side * r * 0.78, 0.1, z + r * 0.48),
                                   (x + side * r * 0.88, 0.75, z + r * 0.62),
                                   (x + side * r * 0.6, 1.45, z + r * 0.72)], [0.12, 0.09, 0.03], 5)
    lights.append((x, z, 1.1))


def build_sanctum(b, x, z, rng, lights):
    """Colossal rib-cage cathedral on the last floor (footprint 16 x 6 m)."""
    for y, w, d, mat in [(0.25, 16.0, 6.0, "Stone"), (0.62, 14.0, 5.0, "DarkStone"),
                         (0.92, 12.2, 4.0, "StoneLight")]:
        mesh.add_box(b, mat, (x, y * 0.5, z), (w, y, d))
    mesh.add_box(b, "Brass", (x, 0.98, z), (8.6, 0.12, 2.8))
    wall_z = z - 2.1
    mesh.add_box(b, "DeepStone", (x, 2.6, wall_z), (5.6, 3.6, 0.8))
    mesh.add_box(b, "Flame", (x, 2.45, wall_z + 0.42), (2.3, 3.1, 0.06))
    mesh.add_box(b, "Ember", (x, 0.98, wall_z + 0.47), (2.7, 0.14, 0.08))
    for side in (-1, 1):
        mesh.add_box(b, "DarkStone", (x + side * 1.42, 2.6, wall_z + 0.5), (0.5, 3.6, 0.62))
        mesh.add_box(b, "Brass", (x + side * 1.62, 2.6, wall_z + 0.56), (0.1, 3.4, 0.08))
    apex = kit.add_pointed_arch(b, "DarkStone", "Brass", x, 4.35, wall_z + 0.35, 2.05, 1.9,
                                0.42, 0.7, yaw=0.0, gem="Star")
    kit.add_crescent(b, "Brass", (x, apex[1] + 1.0, wall_z + 0.3), 1.25, 0.0, 0.16, 0.2, 3.6, 18, 0.9)
    mesh.add_box(b, "DarkStone", (x, 1.3, z + 1.0), (3.2, 0.8, 1.3))
    mesh.add_box(b, "StoneLight", (x, 1.76, z + 1.0), (3.5, 0.16, 1.55))
    kit.add_flame_cluster(b, x, 1.84, z + 1.0, 3.0)
    for i, (rz, base_span, rise) in enumerate([(-22.4, 6.5, 8.6), (-21.1, 6.9, 7.6),
                                               (-19.8, 7.1, 6.6), (-18.5, 7.2, 5.5)]):
        for side in (-1, 1):
            bx = x + side * base_span
            pts = [
                (bx, 0.95, rz),
                (bx - side * 0.25, 0.95 + rise * 0.34, rz),
                (bx - side * 1.55, 0.95 + rise * 0.62, rz),
                (bx - side * 3.15, 0.95 + rise * 0.84, rz),
                (bx - side * 4.75, 0.95 + rise * 0.97, rz),
                (bx - side * 6.05, 0.95 + rise * 1.02, rz),
            ]
            radii = [0.62, 0.54, 0.44, 0.34, 0.22, 0.06]
            mesh.add_taper(b, "Bone", pts, radii, 7)
    add_bone_tree(b, x, 1.0, z - 2.35, 9.2, rng)
    for side in (-1, 1):
        px, pz = x + side * 5.4, z + 1.8
        mesh.add_loft(b, "DarkStone", [(px, 0.9, pz, 0.36, 0.36), (px, 2.5, pz, 0.24, 0.24)], 8, 0.39)
        mesh.add_loft(b, "Brass", [(px, 2.5, pz, 0.22, 0.22), (px, 2.72, pz, 0.44, 0.44),
                                   (px, 2.9, pz, 0.28, 0.28)], 8, 0.39)
        kit.add_flame_cluster(b, px, 2.86, pz, 1.5)
    lights.append((x, z + 0.6, 1.7))
    lights.append((x - 5.4, z + 1.8, 1.0))
    lights.append((x + 5.4, z + 1.8, 1.0))


def add_mist_patch(b, x, z, radius, rng, y):
    """A soft teal mist pool with a small luminous rune core."""
    for material, scale, lift in (("Mist", 1.0, 0.0), ("Rune", 0.46, 0.012)):
        points = []
        phase = rng.uniform(0, math.tau)
        ox = rng.uniform(-0.18, 0.18) * radius * (1.0 - scale)
        for i in range(10):
            a = i * math.tau / 10 + phase + rng.uniform(-0.15, 0.15)
            r = radius * scale * rng.uniform(0.72, 1.08)
            points.append((x + ox + math.cos(a) * r, z + math.sin(a) * r * 0.86))
        mesh.add_flat_polygon(b, material, points, y + lift)


def build_broken_bridge(b, x0, z0, yaw, length, width, rng):
    """A broken bridge deck jutting from (x0, z0) toward yaw, snapped off part way."""
    fx, fz = math.cos(yaw), math.sin(yaw)
    cx, cz = x0 + fx * length * 0.5, z0 + fz * length * 0.5
    mesh.add_box(b, "DarkStone", (cx, -0.28, cz), (length if abs(fx) > abs(fz) else width, 0.5,
                                                   width if abs(fx) > abs(fz) else length))
    mesh.add_box(b, "StoneLight", (cx, -0.02, cz), ((length - 0.3) if abs(fx) > abs(fz) else width - 0.3, 0.1,
                                                    width - 0.3 if abs(fx) > abs(fz) else length - 0.3))
    for side in (-1, 1):
        ox, oz = (0, side * (width * 0.5 - 0.2)) if abs(fx) > abs(fz) else (side * (width * 0.5 - 0.2), 0)
        if abs(fx) > abs(fz):
            mesh.add_box(b, "StoneLight", (cx, 0.28, cz + oz), (length, 0.56, 0.3))
        else:
            mesh.add_box(b, "StoneLight", (cx + ox, 0.28, cz), (0.3, 0.56, length))
    ex, ez = x0 + fx * length, z0 + fz * length
    for i in range(4):
        lat = (i - 1.5) * width * 0.24
        px = ex + fx * rng.uniform(-1.4, 0.4) + (-fz) * lat
        pz = ez + fz * rng.uniform(-1.4, 0.4) + fx * lat
        mesh.add_box(b, "DarkStone" if i % 2 else "Stone", (px, -0.4 - i * 0.24, pz),
                     (rng.uniform(0.7, 1.5), 0.46, rng.uniform(0.6, 1.2)), yaw + rng.uniform(-0.5, 0.5))
    pier_x, pier_z = x0 + fx * length * 0.55, z0 + fz * length * 0.55
    mesh.add_box(b, "DeepStone", (pier_x, (ABYSS_Y - 0.4) * 0.5, pier_z), (0.9, abs(ABYSS_Y) - 0.4, 1.2), yaw)


def build_chasm_landmark(b, landmark, rng, floor, lights):
    x, z = landmark["position_xz"]
    kind = landmark["kind"]
    if kind in ("chasm", "chasm_ruin"):
        if kind == "chasm_ruin":
            build_broken_bridge(b, 14.0, -9.0, 0.0, 4.4, 4.4, rng)
            build_broken_bridge(b, 24.0, -9.4, math.pi, 3.1, 4.0, rng)
            add_mist_patch(b, x, z + 2.0, 3.6, rng, ABYSS_Y + 0.14)
        elif floor == 2 and z > 30:
            build_broken_bridge(b, 27.0, 30.0, math.pi * 0.5, 3.6, 4.2, rng)
            add_mist_patch(b, x, z + 1.4, 3.4, rng, ABYSS_Y + 0.14)
        add_tusk(b, x - 3.4, z, ABYSS_Y + 0.2, 0.0, 8.8, 2.8, 0.66, rng)
        add_tusk(b, x + 3.4, z - 1.4, ABYSS_Y + 0.2, math.pi, 7.6, 2.6, 0.58, rng)
        add_tusk(b, x + 1.2, z + 2.6, ABYSS_Y + 0.2, -math.pi * 0.5, 6.4, 2.2, 0.5, rng)
        add_mist_patch(b, x, z, 4.4, rng, ABYSS_Y + 0.16)
        add_crystal_cluster(b, x + 2.6, ABYSS_Y + 0.1, z + 1.8, rng.uniform(3.8, 4.8), rng)
    elif kind == "giant_ribs":
        add_ribcage(b, x, z, ABYSS_Y + 0.25, 13.5, 11.0, 8.6, 0.0, rng, ribs=6, scale=1.15)
        add_mist_patch(b, x, z, 5.0, rng, ABYSS_Y + 0.16)
        add_crystal_cluster(b, x + 3.6, ABYSS_Y + 0.1, z + 2.2, rng.uniform(4.0, 5.0), rng)
        add_crystal_cluster(b, x - 4.2, ABYSS_Y + 0.1, z - 2.0, rng.uniform(3.2, 4.2), rng)
    elif kind == "sanctum":
        build_sanctum(b, x, z, rng, lights)


# ---------------------------------------------------------------------------
# Ambient rift dressing
# ---------------------------------------------------------------------------

def void_components(cells, bounds):
    half_x, half_z = bounds[0] * 0.5, bounds[1] * 0.5
    void = {(x, z) for x in range(int(-half_x), int(half_x), CELL)
            for z in range(int(-half_z), int(half_z), CELL) if (x, z) not in cells}
    components, seen = [], set()
    for start in sorted(void):
        if start in seen:
            continue
        comp, queue = [], deque([start])
        seen.add(start)
        while queue:
            cell = queue.popleft()
            comp.append(cell)
            for dx, dz in ((CELL, 0), (-CELL, 0), (0, CELL), (0, -CELL)):
                nxt = (cell[0] + dx, cell[1] + dz)
                if nxt in void and nxt not in seen:
                    seen.add(nxt)
                    queue.append(nxt)
        components.append(comp)
    return components


def dress_rifts(b, cells, bounds, rng, landmarks):
    """Mist pools, half-sunk ribcages and crystal spires in every rift component."""
    reserved = [(landmark["position_xz"][0], landmark["position_xz"][1]) for landmark in landmarks
                if landmark["kind"] in ("chasm", "chasm_ruin", "giant_ribs")]
    for comp in void_components(cells, bounds):
        if len(comp) < 8:
            continue
        comp_set = set(comp)
        inner = [c for c in comp if all((c[0] + dx, c[1] + dz) in comp_set
                                        for dx, dz in ((CELL, 0), (-CELL, 0), (0, CELL), (0, -CELL)))]
        pool = inner or comp
        def free(cell, gap=3):
            px, pz = cell[0] + 1, cell[1] + 1
            return all(math.hypot(px - rx, pz - rz) >= gap for rx, rz in reserved)
        candidates = [c for c in pool if free(c)]
        if not candidates:
            continue
        patches = max(1, min(5, round(len(comp) / 30)))
        for index in range(patches):
            cell = candidates[rng.randrange(len(candidates))]
            cx, cz = cell[0] + 1, cell[1] + 1
            add_mist_patch(b, cx, cz, rng.uniform(2.0, 3.8), rng, ABYSS_Y + 0.12 + index * 0.01)
            reserved.append((cx, cz))
        if len(comp) >= 70:
            features = min(5, round(len(comp) / 100))
            choices = [c for c in pool if free(c, 4.5)]
            rng.shuffle(choices)
            for index in range(min(features, len(choices))):
                cx, cz = choices[index][0] + 1, choices[index][1] + 1
                roll = rng.random()
                if roll < 0.4:
                    add_ribcage(b, cx, cz, ABYSS_Y + 0.2, rng.uniform(8.5, 11.5), rng.uniform(6.5, 8.5),
                                rng.uniform(5.4, 6.8), rng.uniform(0, math.pi), rng, ribs=5, scale=0.95)
                elif roll < 0.72:
                    for side in (-1, 1):
                        add_tusk(b, cx + side * rng.uniform(2.6, 3.4), cz + rng.uniform(-1.0, 1.0),
                                 ABYSS_Y + 0.2, (0.0 if side < 0 else math.pi) + rng.uniform(-0.4, 0.4),
                                 rng.uniform(6.6, 8.2), rng.uniform(2.0, 2.8), rng.uniform(0.48, 0.6), rng)
                else:
                    add_crystal_cluster(b, cx, ABYSS_Y + 0.1, cz, rng.uniform(3.6, 5.2), rng)
                reserved.append((cx, cz))


def arena_anchor(cx, cz, screen_right, screen_up):
    return (cx + SCREEN_RIGHT[0] * screen_right + SCREEN_UP[0] * screen_up,
            cz + SCREEN_RIGHT[1] * screen_right + SCREEN_UP[1] * screen_up)


def add_rib_arch(b, x, z, rng, lights, height=4.6, span=1.9, rib_count=4, crystal=True):
    """A rib-cage reliquary arch whose plane faces the fixed gameplay camera."""
    for rib in range(rib_count):
        depth = (rib - (rib_count - 1) * 0.5) * 0.46
        ox = math.sin(math.radians(35.0)) * depth
        oz = math.cos(math.radians(35.0)) * depth
        points = []
        radii = []
        segments = 11
        for index in range(segments + 1):
            angle = math.pi * index / segments
            px = x + ox + SCREEN_RIGHT[0] * math.cos(angle) * span * (1.0 + 0.035 * rib)
            pz = z + oz + SCREEN_RIGHT[1] * math.cos(angle) * span * (1.0 + 0.035 * rib)
            py = 0.18 + math.sin(angle) ** 0.82 * height * (1.0 - abs(rib - 1.5) * 0.045)
            points.append((px, py, pz))
            radii.append(0.13 + 0.12 * math.sin(angle) + 0.025 * (index % 2))
        mesh.add_taper(b, "BoneLight" if rib in (1, 2) else "Bone", points, radii, 6)
    for side in (-1, 1):
        px = x + SCREEN_RIGHT[0] * span * side
        pz = z + SCREEN_RIGHT[1] * span * side
        mesh.add_loft(b, "DarkStone", [(px, 0.0, pz, 0.62, 0.62), (px, 0.35, pz, 0.48, 0.48),
                                       (px, 0.78, pz, 0.30, 0.30)], 8, 0.39)
        kit.add_band(b, "Brass", px, pz, 0.43, 0.42, 0.055, 0.13, 8, 0.39)
    # Crown vertebra with a suspended teal heart; its radial glow is baked into the plateau.
    mesh.add_loft(b, "Bone", [(x, height - 0.14, z, 0.48, 0.44),
                              (x, height + 0.28, z, 0.34, 0.31),
                              (x, height + 0.64, z, 0.12, 0.12)], 7, 0.45)
    if crystal:
        add_crystal_cluster(b, x, 0.08, z, 2.3, rng, material="Crystal", glowing="Star")
        mesh.add_octahedron(b, "Rune", (x, height - 0.25, z + 0.25), 0.22, 0.46)
    lights.append((x, z, 1.35))


def add_ossuary_pillar(b, x, z, rng, lights, height=3.4):
    """A low fossil shrine that frames the left side without crowding the HUD."""
    mesh.add_loft(b, "Stone", [(x, 0.0, z, 0.88, 0.78), (x, 0.24, z, 0.68, 0.62),
                               (x, 0.48, z, 0.50, 0.46)], 8, 0.39)
    kit.add_band(b, "Brass", x, z, 0.66, 0.20, 0.065, 0.14, 8, 0.39)
    for side in (-1, 1):
        px = x + SCREEN_RIGHT[0] * side * 0.48
        pz = z + SCREEN_RIGHT[1] * side * 0.48
        mesh.add_taper(b, "Bone", [
            (px, 0.30, pz),
            (px + SCREEN_RIGHT[0] * side * 0.34, height * 0.52, pz + SCREEN_RIGHT[1] * side * 0.34),
            (px + SCREEN_RIGHT[0] * side * 0.18, height, pz + SCREEN_RIGHT[1] * side * 0.18),
        ], [0.21, 0.17, 0.045], 7)
    add_vertebra(b, x, 0.7, z, 0.46, rng)
    add_vertebra(b, x + 0.05, 1.32, z, 0.36, rng)
    mesh.add_loft(b, "BoneLight", [(x, 1.56, z, 0.25, 0.24), (x + 0.06, 2.01, z, 0.17, 0.17),
                                   (x + 0.10, 2.38, z, 0.08, 0.08)], 7, 0.45)
    mesh.add_octahedron(b, "Star", (x + 0.10, 2.48, z), 0.20, 0.42)
    add_crystal_cluster(b, x - 0.25, 0.06, z + 0.35, 1.55, rng, material="Crystal", glowing="Star")
    lights.append((x, z, 1.15))


def dress_sanctum_arena(b, cx, cz, rng, lights):
    # Teal rune tide outside the brass seal; the floor pattern stays quieter than boss telegraphs.
    for radius, width, mat, y in ((10.55, 0.17, "Brass", 0.028), (9.82, 0.075, "Star", 0.031),
                                  (7.42, 0.085, "Rune", 0.033)):
        kit.add_flat_ring(b, mat, cx, cz, radius - width, radius, y, 64)
    for index in range(12):
        angle = math.tau * index / 12 + math.pi / 12
        px = cx + math.cos(angle) * 8.84
        pz = cz + math.sin(angle) * 8.84
        tangent = (math.cos(angle + math.pi * 0.5), math.sin(angle + math.pi * 0.5))
        mesh.add_taper(b, "BoneDark", [
            (px - tangent[0] * 0.56, 0.044, pz - tangent[1] * 0.56),
            (px, 0.052, pz),
            (px + tangent[0] * 0.56, 0.044, pz + tangent[1] * 0.56),
        ], [0.035, 0.11, 0.035], 5)
        mesh.add_octahedron(b, "Rune", (px, 0.11, pz), 0.09, 0.15)
    # The right-hand rib reliquary is the arena's primary silhouette; the left fossil bank balances it.
    rx, rz = arena_anchor(cx, cz, 7.15, -0.2)
    add_rib_arch(b, rx, rz, rng, lights, height=4.45, span=1.82, rib_count=4)
    lx, lz = arena_anchor(cx, cz, -6.2, -2.15)
    add_ossuary_pillar(b, lx, lz, rng, lights, height=3.35)
    # Shallow tide pools and crystal growths sit on the plateau rim, never inside its combat disc.
    for right, up, pool_radius, with_crystal in (
            (-5.35, 4.15, 1.55, True), (5.25, 4.0, 1.4, True),
            (-8.55, 1.15, 1.25, False), (8.5, -1.35, 1.35, False)):
        px, pz = arena_anchor(cx, cz, right, up)
        add_mist_patch(b, px, pz, pool_radius, rng, 0.046)
        if with_crystal:
            add_crystal_cluster(b, px, 0.07, pz, 1.8, rng, material="Crystal", glowing="Star")
        lights.append((px, pz, 0.8))
    for angle in (0.16, 1.78, 3.35, 4.82):
        px, pz = cx + math.cos(angle) * 10.15, cz + math.sin(angle) * 10.15
        add_vertebra(b, px, 0.32, pz, 0.42, rng)
        mesh.add_taper(b, "Bone", [(px, 0.14, pz),
                                   (px + math.cos(angle) * 0.55, 0.82, pz + math.sin(angle) * 0.55),
                                   (px + math.cos(angle) * 0.36, 1.48, pz + math.sin(angle) * 0.36)],
                       [0.18, 0.13, 0.035], 6)
        lights.append((px, pz, 0.55))


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def build(builder, layout, style, rng):
    info = floor_mesh(builder, layout)
    lights = []
    landmarks = layout["landmarks"]
    floor = int(style["id"].rsplit("_", 1)[1])

    boundary_edges(builder, info["cells"], info["bridge"], rng, lights)
    bridge_understructure(builder, layout, info["bridge"])

    # Abyss floor and glowing mist below the plateaus.
    half_x, half_z = layout["bounds_m"]
    mesh.add_flat_polygon(builder, "Water", [
        (-half_x * 0.5 - 14, -half_z * 0.5 - 14), (half_x * 0.5 + 14, -half_z * 0.5 - 14),
        (half_x * 0.5 + 14, half_z * 0.5 + 14), (-half_x * 0.5 - 14, half_z * 0.5 + 14)], ABYSS_Y - 0.2)

    for i in range(floor):
        mesh.add_box(builder, "Brass", (-28.6, 0.03, (i - (floor - 1) / 2) * 0.86),
                     (0.44, 0.025, 0.44), math.pi / 4)
    if floor == 1:
        seal(builder, 10, 0, 4.6)
        seal(builder, 66, 0, 3.2)
    elif floor == 2:
        seal(builder, -8, 0, 4.0)
        seal(builder, 34, -34, 3.2)
        seal(builder, 55, -34, 3.0)
    elif floor == 3:
        seal(builder, -16, 0, 4.2)
        seal(builder, 36, 0, 3.4)
        seal(builder, 6, 32, 3.2)
    else:
        seal(builder, -33, 0, 4.2)
        seal(builder, 0, 0, 5.2)
        seal(builder, 30, 0, 10.2, rays=True)
        for side in (-1, 1):
            add_tusk(builder, 10 + side * 1.2, -25.5, ABYSS_Y + 0.2, math.pi * 0.5 * -side, 9.6, 2.8, 0.7, rng)
            add_tusk(builder, 10 + side * 1.2, 25.5, ABYSS_Y + 0.2, math.pi * 0.5 * side, 9.0, 2.6, 0.66, rng)
        add_tusk(builder, 60.5, -19.0, ABYSS_Y + 0.2, math.pi, 8.6, 2.4, 0.62, rng)
        add_tusk(builder, 60.5, 19.0, ABYSS_Y + 0.2, math.pi, 8.2, 2.4, 0.6, rng)
        dress_sanctum_arena(builder, 30, 0, rng, lights)

    for landmark in landmarks:
        kind = landmark["kind"]
        x, z = landmark["position_xz"]
        if kind == "gate":
            continue
        if kind == "altar":
            build_altar(builder, x, z, landmark["radius_m"], rng, lights)
            seal(builder, x, z, landmark["radius_m"] + 1.9, y=0.026)
            seal(builder, x, z, landmark["radius_m"] + 2.5, y=0.026)
        elif kind == "shrine":
            build_shrine(builder, x, z, landmark["radius_m"], landmark["height_m"], rng, lights)
        elif kind in ("chasm", "chasm_ruin", "giant_ribs", "sanctum"):
            build_chasm_landmark(builder, landmark, rng, floor, lights)

    for block in layout["blockers"]:
        if block["kind"] != "circle":
            continue
        x, z = block["center_xz"]
        if block["id"] in ("block.chasm_altar", "block.north_stele", "block.north_lamp", "block.court_stele"):
            continue
        rib_pillar(builder, x, z, rng, lights, height=max(block["height_m"], 3.2) + 0.2)

    kit.add_camp_props(builder, layout, style, rng)
    zone = layout["safe_zone"]["polygon_xz"]
    inset = 2.4
    for px, pz in ((min(p[0] for p in zone) + inset, min(p[1] for p in zone) + inset),
                   (max(p[0] for p in zone) - inset, min(p[1] for p in zone) + inset),
                   (min(p[0] for p in zone) + inset, max(p[1] for p in zone) - inset),
                   (max(p[0] for p in zone) - inset, max(p[1] for p in zone) - inset)):
        lights.append((px, pz, 0.9))

    dress_rifts(builder, info["cells"], layout["bounds_m"], rng, landmarks)
    paint_ground(builder, layout, info, lights)
    return builder
