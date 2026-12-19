"""Generate the Phase 2.4 Nightfall Ashroad map scene from explicit map metadata.

The map content file is the single source of truth for landmark, road, blocker,
slot and occluder positions. This script adds only original procedural geometry
and joins each material into one mesh so the result is a single loading unit.
"""

import json
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy


def godot_to_blender(vertex):
    x, y, z = vertex
    return (x, -z, y)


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


def point_segment_distance(px, pz, ax, az, bx, bz):
    dx, dz = bx - ax, bz - az
    length_sq = dx * dx + dz * dz
    if length_sq <= 1e-12:
        return math.hypot(px - ax, pz - az)
    t = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / length_sq))
    return math.hypot(px - (ax + dx * t), pz - (az + dz * t))


def polyline_distance(px, pz, points):
    return min(point_segment_distance(px, pz, *points[i], *points[i + 1])
               for i in range(len(points) - 1))


def rect_distance(x, z, center, size):
    dx = max(abs(x - center[0]) - size[0] * 0.5, 0.0)
    dz = max(abs(z - center[1]) - size[1] * 0.5, 0.0)
    return math.hypot(dx, dz)


def blocker_distance(x, z, blocker):
    if blocker["kind"] == "circle":
        return math.hypot(x - blocker["center_xz"][0], z - blocker["center_xz"][1]) - blocker["radius_m"]
    return rect_distance(x, z, blocker["center_xz"], blocker["size_xz"])


def walkable_contains(layout, x, z, margin=0.0):
    for area in layout["walkable_areas"]:
        if "polygon_xz" in area:
            if point_in_polygon(x, z, area["polygon_xz"]):
                return True
        else:
            if polyline_distance(x, z, area["points_xz"]) <= area["width_m"] * 0.5 + margin:
                return True
    return False


class SceneBuilder:
    def __init__(self, palette):
        self.palette = palette
        self.parts = {}

    def add(self, material, vertices, faces):
        part = self.parts.setdefault(material, {"vertices": [], "faces": []})
        offset = len(part["vertices"])
        part["vertices"].extend(vertices)
        part["faces"].extend(tuple(index + offset for index in face) for face in faces)

    def bounds(self):
        xs, ys, zs = [], [], []
        for part in self.parts.values():
            for x, y, z in part["vertices"]:
                xs.append(x)
                ys.append(y)
                zs.append(z)
        return {"min": [min(xs), min(ys), min(zs)], "max": [max(xs), max(ys), max(zs)]}

    def triangles(self):
        return sum(len(face) - 2 for part in self.parts.values() for face in part["faces"])


BOX_FACES = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]


def box_geometry(center, size, yaw=0.0, direction=None):
    cx, cy, cz = center
    w, h, d = size
    if direction is not None:
        length = math.hypot(*direction)
        ux, uz = direction[0] / length, direction[1] / length
        vx, vz = -uz, ux
        local = [(-w * 0.5, -d * 0.5), (w * 0.5, -d * 0.5), (w * 0.5, d * 0.5), (-w * 0.5, d * 0.5)]
        corners = [(cx + px * ux + pz * vx, cy + py, cz + px * uz + pz * vz)
                   for py in (-h * 0.5, h * 0.5) for px, pz in local]
    else:
        c, s = math.cos(yaw), math.sin(yaw)
        local = [(-w * 0.5, -d * 0.5), (w * 0.5, -d * 0.5), (w * 0.5, d * 0.5), (-w * 0.5, d * 0.5)]
        corners = [(cx + px * c + pz * s, cy + py, cz - px * s + pz * c)
                   for py in (-h * 0.5, h * 0.5) for px, pz in local]
    return corners, BOX_FACES


def add_box(builder, material, center, size, yaw=0.0, direction=None):
    vertices, faces = box_geometry(center, size, yaw, direction)
    builder.add(material, vertices, faces)


def loft_geometry(rings, sides=8, phase=0.0, irregular=0.0, rng=None):
    vertices = []
    jitter = [1.0] * sides
    if irregular and rng is not None:
        jitter = [1.0 + rng.uniform(-irregular, irregular) for _ in range(sides)]
    for cx, cy, cz, rx, rz in rings:
        for index in range(sides):
            angle = phase + math.tau * index / sides
            wobble = 1.0 + (jitter[index] - 1.0) * (0.35 if rng is not None else 0.0)
            vertices.append((cx + rx * wobble * math.cos(angle), cy, cz + rz * wobble * math.sin(angle)))
    faces = []
    for row in range(len(rings) - 1):
        base = row * sides
        upper = base + sides
        for index in range(sides):
            nxt = (index + 1) % sides
            faces.append((base + index, upper + index, upper + nxt, base + nxt))
    faces.append(tuple(range(sides - 1, -1, -1)))
    top = (len(rings) - 1) * sides
    faces.append(tuple(top + index for index in range(sides)))
    return vertices, faces


def add_loft(builder, material, rings, sides=8, phase=0.0, irregular=0.0, rng=None):
    vertices, faces = loft_geometry(rings, sides, phase, irregular, rng)
    builder.add(material, vertices, faces)


def taper_geometry(points, radii, sides=6):
    vertices = []
    for index, point in enumerate(points):
        before = points[max(index - 1, 0)]
        after = points[min(index + 1, len(points) - 1)]
        tangent = (after[0] - before[0], after[1] - before[1], after[2] - before[2])
        length = math.sqrt(sum(component * component for component in tangent)) or 1.0
        t = tuple(component / length for component in tangent)
        ref = (0.0, 1.0, 0.0) if abs(t[1]) < 0.9 else (1.0, 0.0, 0.0)
        # a = normalize(t x ref); b = t x a
        ax = t[1] * ref[2] - t[2] * ref[1]
        ay = t[2] * ref[0] - t[0] * ref[2]
        az = t[0] * ref[1] - t[1] * ref[0]
        al = math.sqrt(ax * ax + ay * ay + az * az) or 1.0
        a = (ax / al, ay / al, az / al)
        b = (t[1] * a[2] - t[2] * a[1], t[2] * a[0] - t[0] * a[2], t[0] * a[1] - t[1] * a[0])
        radius = radii[index]
        for side in range(sides):
            angle = math.tau * side / sides
            ca, sa = math.cos(angle) * radius, math.sin(angle) * radius
            vertices.append((point[0] + a[0] * ca + b[0] * sa,
                             point[1] + a[1] * ca + b[1] * sa,
                             point[2] + a[2] * ca + b[2] * sa))
    faces = []
    for row in range(len(points) - 1):
        base = row * sides
        upper = base + sides
        for side in range(sides):
            nxt = (side + 1) % sides
            faces.append((base + side, base + nxt, upper + nxt, upper + side))
    faces.append(tuple(range(sides)))
    top = (len(points) - 1) * sides
    faces.append(tuple(top + side for side in range(sides - 1, -1, -1)))
    return vertices, faces


def add_taper(builder, material, points, radii, sides=6):
    vertices, faces = taper_geometry(points, radii, sides)
    builder.add(material, vertices, faces)


def add_octahedron(builder, material, center, radius, height):
    cx, cy, cz = center
    vertices = [(cx, cy + height, cz), (cx + radius, cy, cz), (cx, cy, cz + radius),
                (cx - radius, cy, cz), (cx, cy, cz - radius), (cx, cy - height * 0.5, cz)]
    faces = [(0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 1),
             (5, 2, 1), (5, 3, 2), (5, 4, 3), (5, 1, 4)]
    builder.add(material, vertices, faces)


def add_flat_polygon(builder, material, polygon, y):
    center_x = sum(point[0] for point in polygon) / len(polygon)
    center_z = sum(point[1] for point in polygon) / len(polygon)
    vertices = [(point[0], y, point[1]) for point in polygon] + [(center_x, y, center_z)]
    center_index = len(vertices) - 1
    faces = []
    for index in range(len(polygon)):
        faces.append((center_index, index, (index + 1) % len(polygon)))
    builder.add(material, vertices, faces)


def add_ground(builder, layout, style):
    bounds_x, bounds_z = layout["bounds_m"]
    grid = style["ground"]["grid_m"]
    falloff = style["ground"]["road_falloff_m"]
    columns = round(bounds_x / grid) + 1
    rows = round(bounds_z / grid) + 1
    safe_zone = layout["safe_zone"]["polygon_xz"]
    roads = layout["roads"]
    vertices, colors = [], []
    for row in range(rows):
        z = -bounds_z * 0.5 + row * grid
        for column in range(columns):
            x = -bounds_x * 0.5 + column * grid
            road_weight = 0.0
            for road in roads:
                distance = polyline_distance(x, z, road["points_xz"])
                half = road["width_m"] * 0.5
                weight = 1.0 if distance <= half else max(0.0, 1.0 - (distance - half) / falloff)
                road_weight = max(road_weight, weight)
            paving_weight = 1.0 if point_in_polygon(x, z, safe_zone) else 0.0
            variation = 0.92 + 0.08 * (0.5 + 0.5 * math.sin(x * 1.31 + z * 0.83) * math.cos(z * 1.17 - x * 0.61))
            vertices.append((x, 0.0, z))
            colors.append((road_weight, variation, paving_weight, 1.0))
    faces = []
    for row in range(rows - 1):
        for column in range(columns - 1):
            a = row * columns + column
            b = a + 1
            c = a + columns + 1
            d = a + columns
            faces.append((a, d, c, b))
    builder.add("Ground", vertices, faces)
    builder.ground_colors = colors


def add_camp_paving(builder, layout, style):
    polygon = layout["safe_zone"]["polygon_xz"]
    min_x = min(point[0] for point in polygon)
    max_x = max(point[0] for point in polygon)
    min_z = min(point[1] for point in polygon)
    max_z = max(point[1] for point in polygon)
    tile = style["ground"]["paving_tile_m"]
    gap = 0.06
    rows = int((max_z - min_z) / tile)
    columns = int((max_x - min_x) / tile)
    margin_x = (max_x - min_x - columns * tile) * 0.5
    margin_z = (max_z - min_z - rows * tile) * 0.5
    for row in range(rows):
        for column in range(columns):
            cx = min_x + margin_x + (column + 0.5) * tile
            cz = min_z + margin_z + (row + 0.5) * tile
            if not point_in_polygon(cx, cz, polygon):
                continue
            add_box(builder, "Paving", (cx, 0.015, cz), (tile - gap, 0.03, tile - gap))


def add_low_wall(builder, center, size, height, rng):
    cx, cz = center
    length, thickness = max(size[0], size[1]), min(size[0], size[1])
    along_x = size[0] >= size[1]
    direction = (1.0, 0.0) if along_x else (0.0, 1.0)
    count = max(1, round(length / 1.05))
    segment = length / count
    for index in range(count):
        offset = -length * 0.5 + segment * (index + 0.5)
        px = cx + (offset if along_x else 0.0)
        pz = cz + (0.0 if along_x else offset)
        base_height = height * (0.72 + rng.uniform(-0.04, 0.04))
        add_box(builder, "Stone", (px, base_height * 0.5, pz),
                (segment - 0.035 if along_x else thickness, base_height, thickness if along_x else segment - 0.035))
        cap_height = height - base_height
        add_box(builder, "StoneLight", (px, base_height + cap_height * 0.5, pz),
                (segment - 0.015 if along_x else thickness + 0.09, cap_height,
                 thickness + 0.09 if along_x else segment - 0.015))


def add_barricade(builder, x, z, yaw):
    c, s = math.cos(yaw), math.sin(yaw)
    for sign in (-1.0, 1.0):
        direction = (c + s * sign * 0.85, -s + c * sign * 0.85)
        vertices, faces = taper_geometry(
            [(x - direction[0] * 0.95, 0.12, z - direction[1] * 0.95),
             (x + direction[0] * 0.95, 1.05, z + direction[1] * 0.95)],
            [0.075, 0.06], 6)
        builder.add("Wood", vertices, faces)
    for offset in (-0.55, 0.0, 0.55):
        px, pz = x + c * offset, z - s * offset
        vertices, faces = taper_geometry([(px, 0.0, pz), (px, 1.15, pz), (px, 1.36, pz)],
                                         [0.065, 0.058, 0.008], 6)
        builder.add("Wood", vertices, faces)
        add_octahedron(builder, "Brass", (px, 1.17, pz), 0.05, 0.05)
    add_box(builder, "Wood", (x, 0.42, z), (1.85, 0.11, 0.11), yaw=yaw)


def add_lantern_post(builder, x, z, height=1.8):
    add_loft(builder, "StoneLight", [(x, 0.0, z, 0.28, 0.28), (x, 0.22, z, 0.22, 0.22)], 8)
    vertices, faces = taper_geometry([(x, 0.22, z), (x, height - 0.28, z)], [0.07, 0.055], 6)
    builder.add("Wood", vertices, faces)
    add_box(builder, "Brass", (x, height - 0.16, z), (0.28, 0.26, 0.28))
    add_octahedron(builder, "Flame", (x, height - 0.08, z), 0.12, 0.18)


def add_hearth(builder, x, z, rng):
    for index in range(8):
        angle = math.tau * index / 8 + 0.2
        px, pz = x + math.cos(angle) * 0.72, z + math.sin(angle) * 0.72
        size = rng.uniform(0.26, 0.36)
        add_loft(builder, "Stone" if index % 2 else "Rock",
                 [(px, 0.0, pz, size * 0.55, size * 0.5), (px, 0.18, pz, size * 0.5, size * 0.46)], 6,
                 index * 0.4, 0.12, rng)
    for index in range(3):
        angle = index * math.tau / 3 + 0.35
        dx, dz = math.cos(angle) * 0.56, math.sin(angle) * 0.56
        vertices, faces = taper_geometry([(x - dx, 0.12, z - dz), (x + dx, 0.28, z + dz)], [0.085, 0.075], 6)
        builder.add("Wood", vertices, faces)
    add_octahedron(builder, "StoneLight", (x, 0.14, z), 0.42, 0.12)
    for index, (radius, height, dy) in enumerate([(0.3, 0.62, 0.18), (0.22, 0.78, 0.22), (0.13, 0.55, 0.26)]):
        vertices, faces = taper_geometry(
            [(x + 0.05 * index, dy, z), (x, dy + height * 0.55, z), (x - 0.04 * index, dy + height, z)],
            [radius, radius * 0.52, 0.015], 6)
        builder.add("Flame" if index < 2 else "Ember", vertices, faces)
    add_loft(builder, "Ember", [(x, 0.02, z, 0.42, 0.42), (x, 0.05, z, 0.33, 0.33)], 8)


def add_forge(builder, x, z):
    add_box(builder, "Stone", (x, 0.42, z), (2.2, 0.84, 1.6))
    add_box(builder, "StoneLight", (x, 0.9, z), (2.28, 0.14, 1.68))
    add_box(builder, "Rock", (x - 0.42, 1.0, z + 0.28), (0.95, 0.22, 0.85))
    add_box(builder, "Stone", (x - 0.55, 1.35, z + 0.36), (0.72, 0.52, 0.62))
    add_box(builder, "StoneLight", (x - 0.55, 1.64, z + 0.36), (0.84, 0.1, 0.74))
    add_loft(builder, "Ember", [(x - 0.55, 1.05, z + 0.28, 0.3, 0.26), (x - 0.55, 1.11, z + 0.28, 0.22, 0.19)], 8,
             0.0, 0.1, None)
    # Anvil silhouette on the work side.
    ax, az = x + 0.45, z + 0.05
    add_box(builder, "Wood", (ax, 0.2, az), (0.48, 0.4, 0.48))
    add_box(builder, "Brass", (ax, 0.46, az), (0.62, 0.14, 0.38))
    add_box(builder, "Brass", (ax, 0.59, az), (0.34, 0.14, 0.26))
    add_box(builder, "Brass", (ax + 0.34, 0.59, az), (0.26, 0.1, 0.14), yaw=0.25)
    # Tool rack behind the anvil.
    vertices, faces = taper_geometry([(x + 0.88, 0.0, z - 0.55), (x + 0.88, 1.62, z - 0.55)], [0.055, 0.045], 6)
    builder.add("Wood", vertices, faces)
    add_box(builder, "Wood", (x + 0.88, 1.38, z - 0.48), (0.09, 0.3, 0.9))
    add_box(builder, "Brass", (x + 0.88, 1.38, z - 0.72), (0.12, 0.52, 0.09))


def add_banner(builder, x, z):
    add_loft(builder, "Stone", [(x, 0.0, z, 0.5, 0.5), (x, 0.2, z, 0.42, 0.42), (x, 0.36, z, 0.34, 0.34)], 8)
    add_loft(builder, "StoneLight", [(x, 0.36, z, 0.36, 0.36), (x, 0.46, z, 0.28, 0.28)], 8)
    vertices, faces = taper_geometry([(x, 0.42, z), (x, 2.6, z), (x, 5.0, z)], [0.1, 0.085, 0.05], 6)
    builder.add("Wood", vertices, faces)
    add_box(builder, "Wood", (x, 4.3, z), (1.32, 0.09, 0.09))
    add_octahedron(builder, "Brass", (x, 5.06, z), 0.1, 0.14)
    # Vertical banner plane with swallowtail, facing the camp road.
    plane = [(x - 0.56, 4.24, z), (x + 0.56, 4.24, z), (x + 0.48, 3.2, z),
             (x, 3.42, z), (x - 0.48, 3.2, z)]
    vertices = plane + [(px, py, pz + 0.025) for px, py, pz in plane]
    faces = [(0, 1, 2, 3, 4), (9, 8, 7, 6, 5)]
    builder.add("Cloth", vertices, faces)
    add_box(builder, "Cloth", (x, 4.12, z), (1.16, 0.09, 0.02))
    add_octahedron(builder, "Brass", (x, 3.82, z - 0.03), 0.15, 0.2)
    add_octahedron(builder, "Brass", (x, 3.82, z + 0.05), 0.15, 0.2)


def add_signpost(builder, x, z, rng):
    for index in range(3):
        px, pz = x + rng.uniform(-0.45, 0.45), z + rng.uniform(-0.35, 0.35)
        size = rng.uniform(0.28, 0.4)
        add_loft(builder, "Rock" if index % 2 else "Stone",
                 [(px, 0.0, pz, size * 0.6, size * 0.55), (px, 0.3, pz, size * 0.5, size * 0.45)], 6,
                 index, 0.15, rng)
    vertices, faces = taper_geometry([(x, 0.1, z), (x + 0.05, 1.4, z), (x - 0.04, 2.55, z)],
                                     [0.1, 0.085, 0.065], 6)
    builder.add("Wood", vertices, faces)
    add_box(builder, "Wood", (x + 0.42, 2.18, z - 0.22), (1.05, 0.28, 0.08), direction=(1.0, -1.0))
    add_box(builder, "Wood", (x + 0.48, 1.78, z + 0.34), (0.95, 0.26, 0.08), direction=(0.28, 1.0))
    add_octahedron(builder, "Brass", (x - 0.04, 2.68, z), 0.14, 0.2)
    for height, direction in [(2.18, (1.0, -1.0)), (1.78, (0.28, 1.0))]:
        length = math.hypot(*direction)
        ux, uz = direction[0] / length, direction[1] / length
        base_x = x + (0.42 if height > 2.0 else 0.48)
        base_z = z + (-0.22 if height > 2.0 else 0.34)
        tip = (base_x + ux * 0.62, height, base_z + uz * 0.62)
        add_octahedron(builder, "Brass", tip, 0.08, 0.1)


def add_terrace(builder, x, z, radius, height, rng):
    rings = [
        (x, 0.0, z, radius, radius * 0.96),
        (x + 0.1, height * 0.22, z - 0.1, radius * 0.92, radius * 0.88),
        (x - 0.15, height * 0.48, z + 0.05, radius * 0.82, radius * 0.8),
        (x + 0.05, height * 0.72, z - 0.12, radius * 0.68, radius * 0.66),
        (x - 0.05, height * 0.92, z + 0.05, radius * 0.46, radius * 0.45),
        (x, height, z, radius * 0.2, radius * 0.2),
    ]
    add_loft(builder, "Rock", rings, 12, 0.18, 0.16, rng)
    add_loft(builder, "Moss", [
        (x, height + 0.005, z, radius * 0.34, radius * 0.32),
        (x, height + 0.04, z, radius * 0.26, radius * 0.24),
        (x + 0.1, height + 0.07, z - 0.05, radius * 0.08, radius * 0.08),
    ], 10, 0.3, 0.25, rng)
    for index in range(5):
        angle = index * math.tau / 5 + 0.6
        px, pz = x + math.cos(angle) * radius * 0.76, z + math.sin(angle) * radius * 0.74
        ledge_y = height * (0.42 + 0.06 * (index % 2))
        add_loft(builder, "RockLight",
                 [(px, ledge_y, pz, 0.75, 0.6), (px, ledge_y + 0.22, pz, 0.55, 0.46)], 6, index * 0.7, 0.2, rng)
    for index in range(6):
        angle = index * math.tau / 6 + 0.2
        px, pz = x + math.cos(angle) * radius * 1.04, z + math.sin(angle) * radius * 1.02
        size = rng.uniform(0.35, 0.7)
        add_loft(builder, "Rock" if index % 2 else "RockLight",
                 [(px, 0.0, pz, size, size * 0.85), (px, size * 0.65, pz, size * 0.6, size * 0.55)], 6,
                 index, 0.2, rng)


def add_orchard_tree(builder, x, z, scale, angle, rng):
    base = 0.2 * scale
    lean_x, lean_z = math.cos(angle) * 0.22 * scale, math.sin(angle) * 0.22 * scale
    vertices, faces = taper_geometry(
        [(x, 0.0, z), (x + lean_x * 0.6, 0.65 * scale, z + lean_z * 0.6),
         (x + lean_x, 1.25 * scale, z + lean_z), (x + lean_x * 0.6, 1.75 * scale, z + lean_z * 0.7)],
        [base, base * 0.72, base * 0.55, base * 0.32], 6)
    builder.add("Wood", vertices, faces)
    for index, (height, spread, yaw, broken) in enumerate([(0.95, 1.05, angle + 0.5, False),
                                                           (1.25, 0.85, angle - 0.9, True),
                                                           (1.45, 0.7, angle + 2.2, False)]):
        dx, dz = math.cos(yaw) * spread * scale, math.sin(yaw) * spread * scale
        length = 0.42 if broken else 1.0
        end = (x + lean_x + dx * length, (height + (0.35 if not broken else 0.16)) * scale,
               z + lean_z + dz * length)
        mid = (x + lean_x + dx * length * 0.45, (height + 0.16) * scale,
               z + lean_z + dz * length * 0.45)
        vertices, faces = taper_geometry([(x + lean_x, height * scale, z + lean_z), mid, end],
                                         [0.085 * scale, 0.06 * scale, 0.02 * scale], 5)
        builder.add("Wood", vertices, faces)
    for index, (height, radius, offset) in enumerate([(1.95, 1.28, 0.0), (2.35, 1.05, 0.22), (2.68, 0.72, -0.12)]):
        ox = x + lean_x + math.cos(angle + offset) * 0.28 * scale
        oz = z + lean_z + math.sin(angle + offset) * 0.28 * scale
        r = radius * scale
        add_loft(builder, "OrchardLeaf", [
            (ox, height * scale - 0.34 * scale, oz, r * 0.55, r * 0.5),
            (ox, height * scale, oz, r, r * 0.92),
            (ox, height * scale + 0.34 * scale, oz, r * 0.62, r * 0.58),
            (ox, height * scale + 0.56 * scale, oz, r * 0.16, r * 0.15),
        ], 9, index * 0.51 + angle, 0.2, rng)
    for index in range(4):
        fx = x + lean_x + rng.uniform(-0.85, 0.85) * scale
        fz = z + lean_z + rng.uniform(-0.8, 0.8) * scale
        add_octahedron(builder, "StoneLight", (fx, (1.9 + index * 0.12) * scale, fz),
                       0.07 * scale, 0.09 * scale)


def add_orchard(builder, landmark, rng):
    x, z = landmark["position_xz"]
    radius = min(landmark["radius_m"], 2.9)
    polygon = [(x + math.cos(math.tau * i / 10) * radius, z + math.sin(math.tau * i / 10) * radius * 0.86)
               for i in range(10)]
    add_flat_polygon(builder, "Soil", polygon, 0.02)
    for index, (px, pz) in enumerate([(20.4, 19.2), (23.7, 19.0), (21.4, 21.3), (24.1, 20.9)]):
        add_orchard_tree(builder, px, pz, 0.94 + index * 0.04, index * 1.4 + 0.3, rng)
    for px, pz in [(19.5, 21.6), (23.0, 19.9), (20.9, 20.2)]:
        add_loft(builder, "Wood", [(px, 0.02, pz, 0.28, 0.24), (px, 0.16, pz, 0.2, 0.18)], 6, 0.2, 0.1, rng)


def add_altar(builder, x, z, radius, height, rng):
    add_loft(builder, "Stone", [(x, 0.0, z, radius, radius * 0.94), (x, 0.2, z, radius * 0.94, radius * 0.88)], 10,
             0.2, 0.08, rng)
    add_loft(builder, "StoneLight", [(x, 0.2, z, radius * 0.82, radius * 0.77), (x, 0.36, z, radius * 0.76, radius * 0.72)],
             10, 0.2, 0.08, rng)
    # Root crown: a twisted central stump with arching crown roots.
    add_taper(builder, "Root", [(x, 0.34, z), (x + 0.18, 1.5, z - 0.12), (x - 0.12, 2.7, z + 0.1),
                                (x + 0.06, 3.7, z - 0.05)], [1.0, 0.78, 0.58, 0.32], 8)
    add_loft(builder, "Brass", [(x, 1.12, z, 0.82, 0.82), (x, 1.26, z, 0.8, 0.8)], 10, 0.0, 0.0, None)
    for index in range(6):
        angle = index * math.tau / 6 + 0.25
        dx, dz = math.cos(angle), math.sin(angle)
        add_taper(builder, "Wood" if index % 2 else "Root", [
            (x + dx * 0.4, 0.36, z + dz * 0.4),
            (x + dx * radius * 0.72, 0.24, z + dz * radius * 0.7),
            (x + dx * radius * 0.98, 0.08, z + dz * radius * 0.95),
        ], [0.26, 0.18, 0.05], 5)
    crown_branches = 5
    for index in range(crown_branches):
        angle = index * math.tau / crown_branches + 0.4
        dx, dz = math.cos(angle), math.sin(angle)
        reach = radius * (0.72 + 0.08 * (index % 2))
        points = [
            (x + dx * 0.35, 2.55, z + dz * 0.35),
            (x + dx * reach * 0.7, 3.25, z + dz * reach * 0.7),
            (x + dx * reach, height - 0.55, z + dz * reach),
            (x + dx * reach * 0.88, height, z + dz * reach * 0.88),
            (x + dx * reach * 0.62, height - 0.12, z + dz * reach * 0.62),
        ]
        add_taper(builder, "Root" if index % 2 else "Wood", points,
                  [0.24, 0.17, 0.12, 0.07, 0.025], 6)
        add_octahedron(builder, "Ember", (x + dx * reach * 0.9, height - 0.12, z + dz * reach * 0.9), 0.09, 0.12)
    # Stone offering slab on the approach side and a small ember altar bowl.
    add_box(builder, "StoneLight", (x, 0.55, z + 2.05), (1.35, 0.34, 0.62))
    add_box(builder, "Stone", (x - 0.45, 0.22, z + 2.05), (0.32, 0.44, 0.46))
    add_box(builder, "Stone", (x + 0.45, 0.22, z + 2.05), (0.32, 0.44, 0.46))
    add_loft(builder, "Brass", [(x, 0.72, z + 2.05, 0.36, 0.28), (x, 0.82, z + 2.05, 0.28, 0.22)], 8)
    add_octahedron(builder, "Ember", (x, 0.96, z + 2.05), 0.13, 0.22)
    add_octahedron(builder, "Flame", (x + 0.32, 1.02, z + 2.0), 0.06, 0.12)


def add_arena_ring(builder, arena):
    cx, cz = arena["center_xz"]
    half_x, half_z = arena["size_m"][0] * 0.5, arena["size_m"][1] * 0.5
    inner, outer = 7.0, 8.15
    segments = 28
    skip_angles = []
    for angle_deg in (82.0, 116.0):
        skip_angles.append((math.radians(angle_deg - 12.0), math.radians(angle_deg + 12.0)))
    for index in range(segments):
        a0 = math.tau * index / segments
        a1 = math.tau * (index + 1) / segments - 0.018
        mid = (a0 + a1) * 0.5
        if any(start <= mid <= end for start, end in skip_angles):
            continue
        vertices = []
        for radius in (inner, outer):
            vertices.append((cx + math.cos(a0) * radius, 0.025, cz + math.sin(a0) * radius))
            vertices.append((cx + math.cos(a1) * radius, 0.025, cz + math.sin(a1) * radius))
        face = (0, 1, 3, 2)
        builder.add("WarnGround", vertices, [face])
    # Four boundary braziers sit outside the arena corners but inside the map.
    for sign_x, sign_z in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        px = cx + sign_x * (half_x + 0.65)
        pz = cz + sign_z * (half_z + 0.65)
        add_loft(builder, "Stone", [(px, 0.0, pz, 0.42, 0.42), (px, 0.5, pz, 0.32, 0.32),
                                     (px, 0.85, pz, 0.36, 0.36)], 8)
        add_box(builder, "Brass", (px, 0.95, pz), (0.62, 0.16, 0.62))
        add_octahedron(builder, "Flame", (px, 1.1, pz), 0.16, 0.26)
    # Low ruined boundary walls outside the arena on north, east and west edges.
    wall_specs = [
        ((cx - 9.5, cz - half_z - 0.75), (14.0, 0.5), 0.0),
        ((cx + 8.5, cz - half_z - 0.75), (11.0, 0.5), 0.0),
        ((cx + half_x + 0.75, cz - 2.0), (0.5, 18.0), 0.0),
        ((cx - half_x - 0.75, cz - 4.0), (0.5, 12.0), 0.0),
    ]
    return wall_specs


def add_tree(builder, x, z, height, style, rng):
    trunk_radius = style["trees"]["trunk_radius_m"] * (height / style["trees"]["base_height_m"])
    sides = style["trees"]["sides"]
    lean_x, lean_z = rng.uniform(-0.14, 0.14), rng.uniform(-0.14, 0.14)
    add_taper(builder, "Wood", [
        (x, 0.0, z), (x + lean_x * 0.5, height * 0.28, z + lean_z * 0.5),
        (x + lean_x, height * 0.58, z + lean_z),
    ], [trunk_radius, trunk_radius * 0.72, trunk_radius * 0.36], 6)
    tiers = [(height * 0.29, height * 0.34), (height * 0.44, height * 0.28), (height * 0.60, height * 0.21),
             (height * 0.74, height * 0.13)]
    for index, (base_y, radius) in enumerate(tiers):
        top = height if index == len(tiers) - 1 else base_y + height * 0.25
        material = "PineTip" if index >= 2 else "Pine"
        add_loft(builder, material, [
            (x + lean_x * 0.6, base_y, z + lean_z * 0.6, radius * 0.72, radius * 0.7),
            (x + lean_x * 0.6, base_y + (top - base_y) * 0.22, z + lean_z * 0.6, radius, radius * 0.93),
            (x + lean_x * 0.6, base_y + (top - base_y) * 0.62, z + lean_z * 0.6, radius * 0.62, radius * 0.6),
            (x + lean_x * 0.6, top, z + lean_z * 0.6, radius * 0.055, radius * 0.055),
        ], sides, index * 0.47 + rng.uniform(-0.2, 0.2), 0.16, rng)


def add_rock(builder, x, z, height, rng):
    width = rng.uniform(0.45, 0.95) * (height + 0.45)
    depth = width * rng.uniform(0.72, 0.95)
    add_loft(builder, "Rock" if rng.random() < 0.55 else "RockLight", [
        (x, 0.0, z, width * 0.68, depth * 0.68),
        (x + rng.uniform(-0.08, 0.08), height * 0.55, z + rng.uniform(-0.08, 0.08), width * 0.5, depth * 0.48),
        (x, height, z, width * 0.24, depth * 0.22),
    ], 7, rng.uniform(0, 1), 0.2, rng)


def valid_scatter_position(layout, x, z, clearance):
    bounds_x, bounds_z = layout["bounds_m"]
    if abs(x) > bounds_x * 0.5 - 1.2 or abs(z) > bounds_z * 0.5 - 1.2:
        return False
    if walkable_contains(layout, x, z, clearance):
        return False
    for blocker in layout["blockers"]:
        if blocker_distance(x, z, blocker) <= clearance:
            return False
    for landmark in layout["landmarks"]:
        if math.hypot(x - landmark["position_xz"][0], z - landmark["position_xz"][1]) <= landmark["radius_m"] + 0.5:
            return False
    return True


def scatter_cluster(layout, occluder, rng, clearance, placed):
    x, z = occluder["position_xz"]
    if occluder.get("count", 1) == 1:
        return [(x, z)]
    positions = []
    attempts = 0
    wanted = occluder.get("count", 1)
    radius = occluder["radius_m"]
    while len(positions) < wanted and attempts < wanted * 80:
        attempts += 1
        angle = rng.uniform(0, math.tau)
        distance = math.sqrt(rng.uniform(0, 1)) * radius
        px, pz = x + math.cos(angle) * distance, z + math.sin(angle) * distance
        if not valid_scatter_position(layout, px, pz, clearance):
            continue
        if any(math.hypot(px - ox, pz - oz) < 1.15 for ox, oz in placed):
            continue
        positions.append((px, pz))
        placed.append((px, pz))
    return positions


def build_scene(layout, style):
    rng = random.Random(style["seed"])
    builder = SceneBuilder(style["palette"])
    builder.ground_colors = None
    add_ground(builder, layout, style)
    add_camp_paving(builder, layout, style)
    landmarks = {landmark["kind"]: landmark for landmark in layout["landmarks"]}
    blockers = {blocker["id"]: blocker for blocker in layout["blockers"]}

    for index, (bx, bz, yaw) in enumerate([
        (-44.3, 14.0, math.pi * 0.5), (-44.3, 18.5, math.pi * 0.5), (-44.3, 23.5, math.pi * 0.5),
        (-44.3, 27.5, math.pi * 0.5), (-40.5, 11.5, 0.0), (-36.0, 11.5, 0.0), (-31.5, 11.5, 0.0),
        (-40.5, 30.4, 0.0), (-35.5, 30.4, 0.0), (-31.0, 30.4, 0.0),
        (-27.9, 14.2, math.pi * 0.5), (-27.9, 26.4, math.pi * 0.5),
    ]):
        add_barricade(builder, bx, bz, yaw + rng.uniform(-0.12, 0.12))
    for lx, lz in [(-43.65, 12.65), (-28.35, 12.65), (-43.65, 29.35), (-28.35, 29.35),
                   (-28.5, 22.65), (-27.55, 17.6)]:
        add_lantern_post(builder, lx, lz)

    if "hearth" in landmarks:
        add_hearth(builder, *landmarks["hearth"]["position_xz"], rng)
    if "anvil" in landmarks:
        add_forge(builder, *landmarks["anvil"]["position_xz"])
    if "banner" in landmarks:
        add_banner(builder, *landmarks["banner"]["position_xz"])
    if "signpost" in landmarks:
        add_signpost(builder, *landmarks["signpost"]["position_xz"], rng)
    if "terrace" in landmarks:
        landmark = landmarks["terrace"]
        add_terrace(builder, *landmark["position_xz"], landmark["radius_m"], landmark["height_m"], rng)
    if "orchard" in landmarks:
        add_orchard(builder, landmarks["orchard"], rng)
    if "altar" in landmarks:
        landmark = landmarks["altar"]
        add_altar(builder, *landmark["position_xz"], landmark["radius_m"], landmark["height_m"], rng)

    for blocker in layout["blockers"]:
        if blocker["id"].startswith("block.orchard_wall_"):
            add_low_wall(builder, blocker["center_xz"], blocker["size_xz"], blocker["height_m"], rng)

    arena_walls = add_arena_ring(builder, layout["boss_arena"])
    for center, size, _ in arena_walls:
        add_low_wall(builder, center, size, 0.65, rng)

    placed_trees, placed_rocks = [], []
    for occluder in sorted(layout["occluders"], key=lambda entry: entry["id"]):
        if occluder["kind"] == "tree_cluster":
            for px, pz in scatter_cluster(layout, occluder, rng, 0.9, placed_trees):
                add_tree(builder, px, pz, occluder["height_m"] * rng.uniform(0.92, 1.02), style, rng)
        elif occluder["kind"] == "rock_cluster":
            for px, pz in scatter_cluster(layout, occluder, rng, 0.7, placed_rocks):
                add_rock(builder, px, pz, occluder["height_m"] * rng.uniform(0.75, 1.0), rng)
    # Verge boulders outside every road shoulder break up the open ground.
    verge_rng = random.Random(style["seed"] + 17)
    added = 0
    attempts = 0
    while added < 22 and attempts < 1200:
        attempts += 1
        x = verge_rng.uniform(-46.0, 46.0)
        z = verge_rng.uniform(-34.0, 34.0)
        if not valid_scatter_position(layout, x, z, 1.4):
            continue
        add_rock(builder, x, z, verge_rng.uniform(0.35, 0.85), verge_rng)
        added += 1
    return builder


def make_material(name, palette):
    material = bpy.data.materials.new(name)
    hex_color = palette.get(name.lower(), "888888")
    r, g, b = (int(hex_color[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    material.diffuse_color = (r, g, b, 1.0)
    material.roughness = 0.82
    return material


def export_scene(builder, style, glb_path, report_path):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    report_meshes = {}
    for material_name in sorted(builder.parts):
        part = builder.parts[material_name]
        mesh = bpy.data.meshes.new("Map_" + material_name)
        vertices = [godot_to_blender(vertex) for vertex in part["vertices"]]
        mesh.from_pydata(vertices, [], part["faces"])
        mesh.update()
        if material_name not in ("Ground", "WarnGround", "Soil", "Cloth", "Flame", "Ember"):
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            bm.to_mesh(mesh)
            bm.free()
            mesh.update()
        if material_name == "Ground":
            color_attribute = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="POINT")
            for index, color in enumerate(builder.ground_colors):
                color_attribute.data[index].color = color
        obj = bpy.data.objects.new("Map_" + material_name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        material = make_material(material_name, style["palette"])
        obj.data.materials.append(material)
        report_meshes[material_name] = {
            "object": obj.name,
            "vertices": len(mesh.vertices),
            "triangles": sum(len(face) - 2 for face in part["faces"]),
        }
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="SELECT")
    result = bpy.ops.export_scene.gltf(
        filepath=str(glb_path), export_format="GLB", export_yup=True, use_selection=True,
        export_vertex_color="ACTIVE", export_cameras=False, export_lights=False,
        export_animations=False, export_skins=False, export_apply=False)
    if result != {"FINISHED"}:
        raise RuntimeError(f"GLB export did not finish: {result}")
    bounds = builder.bounds()
    report = {
        "id": style["id"],
        "map": style["map_source"],
        "generator": style["generator"],
        "seed": style["seed"],
        "glb": glb_path.name,
        "bytes": glb_path.stat().st_size,
        "triangles": builder.triangles(),
        "vertices": sum(len(part["vertices"]) for part in builder.parts.values()),
        "materials": sorted(builder.parts),
        "meshes": report_meshes,
        "bounds_m": {
            "min": [round(value, 3) for value in bounds["min"]],
            "max": [round(value, 3) for value in bounds["max"]],
        },
    }
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return report


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    if len(args) != 4:
        raise SystemExit("usage: map_scene.py -- <map.json> <style.json> <out.glb> <report.json>")
    map_path, style_path, glb_path, report_path = (Path(value).resolve() for value in args)
    layout = json.loads(map_path.read_text(encoding="utf-8"))
    style = json.loads(style_path.read_text(encoding="utf-8"))
    if "layout" not in layout:
        raise SystemExit("map source needs an explicit layout block")
    glb_path.parent.mkdir(parents=True, exist_ok=True)
    builder = build_scene(layout["layout"] | {"bounds_m": layout["bounds_m"]}, style)
    report = export_scene(builder, style, glb_path, report_path)
    print(f"PASS map scene {report['id']}: {report['triangles']} triangles, "
          f"{len(report['materials'])} materials, {report['bytes']} bytes")


if __name__ == "__main__":
    main()
