"""Eclipse Mausoleum (月蚀圣陵) scenes. XZ metres, floating lunar platforms over a dark void.

Every walkable primitive is either a circular platform polygon or a capsule
corridor. Ground fans and bridge strips are generated from the same compiled
layout primitives as server navigation, so the rendered floor, parapets, niches
and spawn pool always share one boundary. Ornament follows the concept art:
slate-blue paving, gold star-dial inlays, cyan lancet niches, crescent altars
and a northern eclipse throne above the moon-phase arena.
"""
import math

import embermoon_landmarks as kit
import map_scene as mesh

CIRCLE_SIDES = 36
VOID_Y = -7.4
PASSAGE_MARGIN = 0.14
RAIL_OFFSET = 0.17
SCREEN_RIGHT = (math.cos(math.radians(35.0)), -math.sin(math.radians(35.0)))
SCREEN_UP = (-math.sin(math.radians(35.0)), -math.cos(math.radians(35.0)))
CAMERA_TOWARD = (math.sin(math.radians(35.0)), 0.0, math.cos(math.radians(35.0)))


# ---------------------------------------------------------------------------
# Planar helpers
# ---------------------------------------------------------------------------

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


def polygon_center(polygon):
    return (sum(point[0] for point in polygon) / len(polygon),
            sum(point[1] for point in polygon) / len(polygon))


def circle_of(area):
    """Returns (cx, cz, radius, edge_radius) when the polygon is a regular platform."""
    polygon = area["polygon_xz"]
    cx, cz = polygon_center(polygon)
    distances = [math.hypot(point[0] - cx, point[1] - cz) for point in polygon]
    radius = sum(distances) / len(distances)
    if max(abs(value - radius) for value in distances) > max(0.03, radius * 0.004):
        return None
    edge = radius * math.cos(math.pi / len(polygon))
    return cx, cz, radius, edge


def tangent_yaw(angle):
    """Box yaw whose local X runs along the tangent and local +Z points inward."""
    return -(angle + math.pi * 0.5)


def add_tangent_box(builder, material, cx, cz, radius, angle, width, height, depth, y):
    x = cx + math.cos(angle) * radius
    z = cz + math.sin(angle) * radius
    mesh.add_box(builder, material, (x, y, z), (width, height, depth), tangent_yaw(angle))


def add_segment_box(builder, material, x1, z1, x2, z2, width, y, height, depth=None):
    dx, dz = x2 - x1, z2 - z1
    length = math.hypot(dx, dz)
    if length < 1e-4:
        return
    yaw = -math.atan2(dz, dx)
    mesh.add_box(builder, material, ((x1 + x2) * 0.5, y, (z1 + z2) * 0.5),
                 (length, height, width if depth is None else depth), yaw)


def offset_points(points, half_width, side):
    result = []
    for index, point in enumerate(points):
        if index == 0:
            dx, dz = points[1][0] - point[0], points[1][1] - point[1]
        elif index == len(points) - 1:
            dx, dz = point[0] - points[index - 1][0], point[1] - points[index - 1][1]
        else:
            ax, az = point[0] - points[index - 1][0], point[1] - points[index - 1][1]
            bx, bz = points[index + 1][0] - point[0], points[index + 1][1] - point[1]
            la, lb = math.hypot(ax, az) or 1.0, math.hypot(bx, bz) or 1.0
            dx, dz = ax / la + bx / lb, az / la + bz / lb
        length = math.hypot(dx, dz) or 1.0
        nx, nz = -dz / length, dx / length
        result.append((point[0] + nx * half_width * side, point[1] + nz * half_width * side))
    return result


def other_covers(layout, self_index, x, z, margin=0.0, polygons=True, corridors=True):
    for index, area in enumerate(layout["walkable_areas"]):
        if index == self_index:
            continue
        if "polygon_xz" in area:
            if polygons and point_in_polygon(x, z, area["polygon_xz"]):
                return True
        elif corridors:
            if mesh.polyline_distance(x, z, area["points_xz"]) <= area["width_m"] * 0.5 + margin:
                return True
    return False


def any_polygon_covers(layout, x, z):
    for area in layout["walkable_areas"]:
        if "polygon_xz" in area and point_in_polygon(x, z, area["polygon_xz"]):
            return True
    return False


def near_walkable(layout, x, z, clearance):
    for area in layout["walkable_areas"]:
        if "polygon_xz" in area:
            if point_in_polygon(x, z, area["polygon_xz"]):
                return True
            polygon = area["polygon_xz"]
            if min(mesh.point_segment_distance(x, z, *polygon[i], *polygon[(i + 1) % len(polygon)])
                   for i in range(len(polygon))) <= clearance:
                return True
        elif mesh.polyline_distance(x, z, area["points_xz"]) <= area["width_m"] * 0.5 + clearance:
            return True
    return False


# ---------------------------------------------------------------------------
# Floor surfaces (Ground) matching the compiled walkable primitives
# ---------------------------------------------------------------------------

def add_ground_fan(builder, polygon, y=0.0):
    cx, cz = polygon_center(polygon)
    vertices = [(point[0], y, point[1]) for point in polygon] + [(cx, y, cz)]
    center = len(vertices) - 1
    faces = []
    count = len(polygon)
    for index in range(count):
        faces.append((center, (index + 1) % count, index))
    builder.add("Ground", vertices, faces)


def add_ground_disc(builder, cx, cz, radius, y, sides=18):
    vertices = [(cx, y, cz)]
    for index in range(sides):
        angle = math.tau * index / sides
        vertices.append((cx + math.cos(angle) * radius, y, cz + math.sin(angle) * radius))
    faces = [(0, 1 + (index + 1) % sides, 1 + index) for index in range(sides)]
    builder.add("Ground", vertices, faces)


def add_ground_corridor(builder, points, width, y):
    half = width * 0.5
    for index in range(len(points) - 1):
        x1, z1 = points[index]
        x2, z2 = points[index + 1]
        dx, dz = x2 - x1, z2 - z1
        length = math.hypot(dx, dz)
        if length < 1e-4:
            continue
        nx, nz = -dz / length * half, dx / length * half
        quad = [(x1 + nx, y, z1 + nz), (x2 + nx, y, z2 + nz),
                (x2 - nx, y, z2 - nz), (x1 - nx, y, z1 - nz)]
        builder.add("Ground", quad, [(0, 1, 2, 3)])
    for index, (px, pz) in enumerate(points):
        add_ground_disc(builder, px, pz, half, y - 0.003, sides=16)


# ---------------------------------------------------------------------------
# Perimeter colonnades, bridge rails and supports
# ---------------------------------------------------------------------------

def exposed_runs(layout, self_index, cx, cz, radius, margin=PASSAGE_MARGIN):
    flags = []
    for degree in range(360):
        angle = math.radians(degree)
        px = cx + math.cos(angle) * (radius + 0.22)
        pz = cz + math.sin(angle) * (radius + 0.22)
        flags.append(not other_covers(layout, self_index, px, pz, margin=margin))
    if all(flags):
        return [(0.0, 360.0)]
    if not any(flags):
        return []
    first_closed = flags.index(False)
    runs, start = [], None
    for step in range(360):
        degree = first_closed + step
        if flags[degree % 360]:
            if start is None:
                start = float(degree)
        elif start is not None:
            runs.append((start, float(degree)))
            start = None
    if start is not None:
        runs.append((start, float(first_closed + 360)))
    return runs


def colonnade_bay(builder, cx, cz, edge, angle, width, height, bay_index, big, rng, lights):
    """One arcade bay: deep back wall, cyan lancet niche, brass trim and cornice."""
    wall_center = edge + 0.265
    add_tangent_box(builder, "DarkStone", cx, cz, wall_center, angle, width + 0.04, height, 0.55, height * 0.5)
    add_tangent_box(builder, "Stone", cx, cz, edge + 0.10, angle, width + 0.01, 1.0, 0.22, 0.5)
    add_tangent_box(builder, "Brass", cx, cz, edge + 0.03, angle, width + 0.02, 0.07, 0.10, 1.03)
    add_tangent_box(builder, "DeepStone", cx, cz, edge - 0.006, angle,
                    min(width * 0.60, 1.25 if big else 1.05), 1.66, 0.026, 2.02)
    niche = min(width * 0.34, 0.66 if big else 0.52)
    add_tangent_box(builder, "Rune", cx, cz, edge - 0.024, angle, niche, 1.32, 0.018, 1.98)
    add_tangent_box(builder, "Brass", cx, cz, edge - 0.028, angle, niche + 0.24, 0.075, 0.03, 2.70)
    add_tangent_box(builder, "Brass", cx, cz, edge - 0.028, angle, niche + 0.24, 0.085, 0.03, 1.28)
    add_tangent_box(builder, "StoneLight", cx, cz, edge + 0.22, angle, width + 0.10, 0.22, 0.66, height + 0.11)
    add_tangent_box(builder, "Brass", cx, cz, edge + 0.22, angle, width + 0.12, 0.10, 0.70, height + 0.28)
    # Pilaster at the start of every bay, with a lantern on alternating modules.
    add_tangent_box(builder, "DarkStone", cx, cz, edge + 0.13, angle, 0.46, 0.52, 0.36, 0.26)
    add_tangent_box(builder, "StoneLight", cx, cz, edge + 0.14, angle, 0.34, height + 0.30, 0.28, (height + 0.30) * 0.5 + 0.22)
    add_tangent_box(builder, "Brass", cx, cz, edge + 0.13, angle, 0.46, 0.14, 0.38, height + 0.35)
    if bay_index % 2 == 0:
        px = cx + math.cos(angle) * (edge + 0.12)
        pz = cz + math.sin(angle) * (edge + 0.12)
        kit.add_lantern_head(builder, px, height + 0.65, pz, 1.5 if big else 1.35)
        lights.append((px, pz, 0.85))
    if bay_index % 5 == 2 and width >= 2.2:
        px = cx + math.cos(angle) * (edge + 0.04)
        pz = cz + math.sin(angle) * (edge + 0.04)
        kit.add_hanging_banner(builder, px, height + 0.02, pz, min(0.95, width * 0.45),
                               1.55 if big else 1.35, tangent_yaw(angle))


def colonnade_end_pier(builder, cx, cz, edge, angle, height, big):
    add_tangent_box(builder, "DarkStone", cx, cz, edge + 0.14, angle, 0.58, 0.62, 0.46, 0.31)
    add_tangent_box(builder, "StoneLight", cx, cz, edge + 0.14, angle, 0.44, height + 0.42, 0.38, (height + 0.42) * 0.5 + 0.25)
    add_tangent_box(builder, "Brass", cx, cz, edge + 0.12, angle, 0.58, 0.16, 0.48, height + 0.44)
    add_tangent_box(builder, "Brass", cx, cz, edge + 0.12, angle, 0.34, 0.12, 0.42, height + 0.58)
    px = cx + math.cos(angle) * (edge + 0.12)
    pz = cz + math.sin(angle) * (edge + 0.12)
    mesh.add_octahedron(builder, "Star", (px, height + 0.34, pz), 0.18 if big else 0.15, 0.34 if big else 0.28)


def build_circular_platform(builder, index, area, layout, rng, lights):
    circle = circle_of(area)
    if circle is None:
        add_ground_fan(builder, area["polygon_xz"], 0.0)
        return
    cx, cz, radius, edge = circle
    add_ground_fan(builder, area["polygon_xz"], 0.0)
    # Thick drum below the paving, sinking toward the abyss.
    mesh.add_loft(builder, "DeepStone", [
        (cx, VOID_Y + 1.6, cz, edge - 0.06, edge - 0.06),
        (cx, -0.04, cz, edge - 0.06, edge - 0.06)], CIRCLE_SIDES, phase=0.0)
    kit.add_band(builder, "DeepStone", cx, cz, edge - 0.02, -0.78, thickness=0.16, height=0.34,
                 sides=CIRCLE_SIDES, phase=0.0)
    kit.add_band(builder, "Brass", cx, cz, edge + 0.04, -0.52, thickness=0.08, height=0.10,
                 sides=CIRCLE_SIDES, phase=0.0)
    big = radius >= 24.0
    module_len = 4.0 if big else (3.3 if radius >= 12.0 else 2.9)
    height = 4.3 if big else (3.65 if radius >= 12.0 else 3.15)
    bay_counter = 0
    for run_start, run_end in exposed_runs(layout, index, cx, cz, edge):
        margin = math.degrees(0.30 / max(radius, 1.0))
        start_deg, end_deg = run_start + margin, run_end - margin
        if end_deg - start_deg < 1.5:
            continue
        arc_length = math.radians(end_deg - start_deg) * (edge + 0.2)
        bays = max(1, round(arc_length / module_len))
        step = math.radians(end_deg - start_deg) / bays
        for bay in range(bays):
            a0 = math.radians(start_deg) + step * bay
            a1 = a0 + step
            mid = (a0 + a1) * 0.5
            width = 2.0 * (edge + 0.26) * math.sin(step * 0.5) + 0.05
            colonnade_bay(builder, cx, cz, edge, mid, width, height, bay_counter, big, rng, lights)
            bay_counter += 1
        colonnade_end_pier(builder, cx, cz, edge, math.radians(end_deg), height, big)


def corridor_piers(builder, layout, points, width):
    for index in range(len(points) - 1):
        x1, z1 = points[index]
        x2, z2 = points[index + 1]
        dx, dz = x2 - x1, z2 - z1
        length = math.hypot(dx, dz)
        if length < 1e-4:
            continue
        pieces = max(1, int(length // 9.0))
        for step in range(pieces + 1):
            t = (step + 0.5) / (pieces + 1) if step != pieces else 1.0
            px, pz = x1 + dx * t, z1 + dz * t
            if any_polygon_covers(layout, px, pz):
                continue
            mesh.add_loft(builder, "DeepStone", [
                (px, VOID_Y + 0.8, pz, 0.92, 0.92), (px, -0.62, pz, 0.76, 0.76)], 8, 0.39)
            kit.add_band(builder, "Brass", px, pz, 0.76, -0.92, thickness=0.08, height=0.16, sides=8, phase=0.39)
            mesh.add_loft(builder, "DarkStone", [
                (px, -0.86, pz, 0.96, 0.96), (px, -0.62, pz, 1.04, 1.04), (px, -0.50, pz, 0.82, 0.82)],
                8, 0.39)


def build_corridor(builder, index, area, layout, rng, lights):
    points = area["points_xz"]
    width = area["width_m"]
    half = width * 0.5
    y = 0.008 + (index % 12) * 0.0004
    add_ground_corridor(builder, points, width, y)
    for seg in range(len(points) - 1):
        x1, z1 = points[seg]
        x2, z2 = points[seg + 1]
        dx, dz = x2 - x1, z2 - z1
        length = math.hypot(dx, dz)
        if length < 1e-4:
            continue
        yaw = -math.atan2(dz, dx)
        mesh.add_box(builder, "DeepStone", ((x1 + x2) * 0.5, -0.35, (z1 + z2) * 0.5),
                     (length + 0.14, 0.64, width * 0.94), yaw)
        mesh.add_box(builder, "DarkStone", ((x1 + x2) * 0.5, -0.05, (z1 + z2) * 0.5),
                     (length + 0.10, 0.14, width + 0.02), yaw)
    corridor_piers(builder, layout, points, width)

    for seg in range(len(points) - 1):
        ax, az = points[seg]
        bx, bz = points[seg + 1]
        dx, dz = bx - ax, bz - az
        length = math.hypot(dx, dz)
        if length < 1e-4:
            continue
        ux, uz = dx / length, dz / length
        nx, nz = -uz, ux
        pieces = max(1, round(length / 2.5))
        for side in (-1, 1):
            for piece in range(pieces):
                t0, t1 = piece / pieces, (piece + 1) / pieces
                tm = (t0 + t1) * 0.5
                px, pz = ax + dx * tm + nx * side * (half + RAIL_OFFSET), az + dz * tm + nz * side * (half + RAIL_OFFSET)
                if other_covers(layout, index, px, pz, margin=0.02, polygons=True, corridors=True):
                    continue
                sx, sz = ax + dx * t0 + nx * side * (half + RAIL_OFFSET), az + dz * t0 + nz * side * (half + RAIL_OFFSET)
                ex, ez = ax + dx * t1 + nx * side * (half + RAIL_OFFSET), az + dz * t1 + nz * side * (half + RAIL_OFFSET)
                add_segment_box(builder, "DarkStone", sx, sz, ex, ez, 0.34, 0.20, 0.40)
                add_segment_box(builder, "StoneLight", sx, sz, ex, ez, 0.42, 0.45, 0.12)
                add_segment_box(builder, "Brass", sx, sz, ex, ez, 0.10, 0.53, 0.05)
                # Post and lantern at the leading node of each rail piece.
                if other_covers(layout, index, sx, sz, margin=0.02, polygons=True, corridors=True):
                    continue
                mesh.add_loft(builder, "StoneLight", [(sx, 0.0, sz, 0.19, 0.19), (sx, 0.72, sz, 0.16, 0.16)], 8, 0.39)
                mesh.add_box(builder, "Brass", (sx, 0.82, sz), (0.38, 0.10, 0.38), tangent_yaw(math.atan2(uz, ux)))
                if piece % 2 == 0:
                    kit.add_flame_cluster(builder, sx, 0.88, sz, 0.8)
                    lights.append((sx, sz, 0.55))
                # Brass guide strip on the paving beside the rail.
                gx0, gz0 = ax + dx * t0 + nx * side * (half - 0.72), az + dz * t0 + nz * side * (half - 0.72)
                gx1, gz1 = ax + dx * t1 + nx * side * (half - 0.72), az + dz * t1 + nz * side * (half - 0.72)
                gm_x, gm_z = (gx0 + gx1) * 0.5, (gz0 + gz1) * 0.5
                if not any_polygon_covers(layout, gm_x, gm_z):
                    add_segment_box(builder, "Brass", gx0, gz0, gx1, gz1, 0.10, 0.034, 0.014)


# ---------------------------------------------------------------------------
# Flat inlays: star dials, moon phases, crescents and brass guide rings
# ---------------------------------------------------------------------------

def add_ring_line(builder, cx, cz, radius, width=0.14, material="Brass", y=0.026):
    if radius <= width:
        return
    sides = max(24, min(96, int(radius * 4)))
    kit.add_flat_ring(builder, material, cx, cz, radius - width * 0.5, radius + width * 0.5, y, sides)


def add_disc_flat(builder, material, cx, cz, radius, y=0.03, sides=24):
    vertices = [(cx, y, cz)]
    for index in range(sides):
        angle = math.tau * index / sides
        vertices.append((cx + math.cos(angle) * radius, y, cz + math.sin(angle) * radius))
    faces = [(0, 1 + (index + 1) % sides, 1 + index) for index in range(sides)]
    builder.add(material, vertices, faces)


def add_ray(builder, cx, cz, angle, start, end, width=0.12, material="Brass", y=0.03):
    if end <= start:
        return
    x1, z1 = cx + math.cos(angle) * start, cz + math.sin(angle) * start
    x2, z2 = cx + math.cos(angle) * end, cz + math.sin(angle) * end
    add_segment_box(builder, material, x1, z1, x2, z2, width, y, 0.018)


def add_crescent_mark(builder, cx, cz, radius, yaw, material="Brass", thickness=0.22, y=0.034, span=3.3):
    kit.add_crescent_flat(builder, material, cx, y, cz, radius, yaw, thickness, 0.026, span, 14, 0.78)


def add_tick_ring(builder, cx, cz, inner, outer, count, width=0.10, material="Brass", y=0.03, start=0.0):
    for index in range(count):
        angle = start + math.tau * index / count
        add_ray(builder, cx, cz, angle, inner, outer, width, material, y)


def add_moon_phases_ring(builder, cx, cz, radius, count, y=0.034, start=0.0, scale=1.0):
    for index in range(count):
        angle = start + math.tau * index / count
        px, pz = cx + math.cos(angle) * radius, cz + math.sin(angle) * radius
        if index % 2 == 0:
            add_disc_flat(builder, "Brass", px, pz, 0.46 * scale, y, 18)
            add_disc_flat(builder, "Star", px, pz, 0.15 * scale, y + 0.008, 10)
        else:
            add_crescent_mark(builder, px, pz, 0.76 * scale, angle + math.pi * 0.5, "Brass",
                              0.20 * scale, y, 3.5)


def seal_star_dial(builder, cx, cz, radius, yaw=0.0, y=0.026):
    add_ring_line(builder, cx, cz, radius * 0.99, max(0.16, radius * 0.028), y=y)
    add_ring_line(builder, cx, cz, radius * 0.88, 0.10, y=y + 0.004)
    add_ring_line(builder, cx, cz, radius * 0.62, 0.13, y=y + 0.002)
    add_ring_line(builder, cx, cz, radius * 0.24, 0.11, y=y + 0.002)
    for index in range(8):
        angle = yaw + index * math.pi / 4
        long = index % 2 == 0
        add_ray(builder, cx, cz, angle, radius * 0.25, radius * (0.86 if long else 0.72),
                max(0.10, radius * 0.034), y=y + 0.006)
        if not long:
            add_disc_flat(builder, "Brass", cx + math.cos(angle) * radius * 0.80,
                          cz + math.sin(angle) * radius * 0.80, radius * 0.055, y + 0.006, 10)
    for index in range(16):
        angle = yaw + index * math.pi / 8
        add_ray(builder, cx, cz, angle, radius * 0.93, radius * 0.975, 0.07, y=y + 0.006)
    add_crescent_mark(builder, cx, cz, radius * 0.47, yaw, "Brass",
                      max(0.14, radius * 0.045), y + 0.010, 3.45)
    add_disc_flat(builder, "Star", cx, cz, radius * 0.075, y + 0.024, 12)


def seal_moon_phases(builder, cx, cz, radius, y=0.026):
    add_ring_line(builder, cx, cz, radius, radius * 0.026, y=y)
    add_ring_line(builder, cx, cz, radius * 0.965, 0.08, y=y + 0.004)
    add_ring_line(builder, cx, cz, radius * 0.77, 0.12, y=y + 0.002)
    add_ring_line(builder, cx, cz, radius * 0.36, 0.13, y=y + 0.002)
    add_ring_line(builder, cx, cz, radius * 0.18, 0.10, y=y + 0.002)
    for index in range(12):
        angle = index * math.tau / 12
        add_ray(builder, cx, cz, angle, radius * 0.18, radius * 0.36, 0.11, y=y + 0.005)
        add_ray(builder, cx, cz, angle + math.pi / 12, radius * 0.36, radius * 0.77,
                radius * 0.045, y=y + 0.005)
    add_moon_phases_ring(builder, cx, cz, radius * 0.87, 16, y + 0.008, 0.0, max(1.0, radius / 12.0))
    add_tick_ring(builder, cx, cz, radius * 0.925, radius * 0.955, 32, 0.06, y=y + 0.006)
    add_crescent_mark(builder, cx, cz, radius * 0.33, 0.0, "Brass",
                      max(0.13, radius * 0.028), y + 0.012, 3.45)
    add_disc_flat(builder, "Star", cx, cz, radius * 0.055, y + 0.028, 12)


def seal_ring_compass(builder, cx, cz, radius, y=0.026, ticks=12):
    add_ring_line(builder, cx, cz, radius, 0.14, y=y)
    add_ring_line(builder, cx, cz, radius * 0.86, 0.08, y=y + 0.004)
    add_tick_ring(builder, cx, cz, radius * 0.86, radius * 0.96, ticks, 0.08, y=y + 0.005)
    add_disc_flat(builder, "Star", cx, cz, radius * 0.08, y + 0.012, 10)


# ---------------------------------------------------------------------------
# Landmark primitives
# ---------------------------------------------------------------------------

def add_orbit_ring(builder, center, radius, u, v, material="Brass", thickness=0.06, segments=24):
    cx, cy, cz = center
    points, radii = [], []
    for index in range(segments + 1):
        angle = math.tau * index / segments
        points.append((cx + (math.cos(angle) * u[0] + math.sin(angle) * v[0]) * radius,
                       cy + (math.cos(angle) * u[1] + math.sin(angle) * v[1]) * radius,
                       cz + (math.cos(angle) * u[2] + math.sin(angle) * v[2]) * radius))
        radii.append(thickness)
    mesh.add_taper(builder, material, points, radii, 5)


def add_vertical_disc(builder, material, x, y, z, radius, depth, sides=24):
    half = depth * 0.5
    vertices, faces = [], []
    for zoff in (z - half, z + half):
        for index in range(sides):
            angle = math.tau * index / sides
            vertices.append((x + math.cos(angle) * radius, y + math.sin(angle) * radius, zoff))
    front_center = len(vertices)
    vertices.append((x, y, z + half))
    back_center = len(vertices)
    vertices.append((x, y, z - half))
    for index in range(sides):
        nxt = (index + 1) % sides
        faces.append((front_center, index, nxt))
        faces.append((back_center, sides + nxt, sides + index))
        faces.append((index, nxt, sides + nxt, sides + index))
    builder.add(material, vertices, faces)


def add_vertical_ring(builder, material, x, y, z, inner, outer, depth, sides=32):
    half = depth * 0.5
    vertices, faces = [], []
    for zoff in (z - half, z + half):
        for radius in (inner, outer):
            for index in range(sides):
                angle = math.tau * index / sides
                vertices.append((x + math.cos(angle) * radius, y + math.sin(angle) * radius, zoff))
    # faces: front (+z), back (-z), outer rim, inner rim
    for index in range(sides):
        nxt = (index + 1) % sides
        bi, bo = index, sides + index
        bni, bno = nxt, sides + nxt
        fi, fo = 2 * sides + index, 3 * sides + index
        fni, fno = 2 * sides + nxt, 3 * sides + nxt
        faces.append((fi, fo, fno, fni))
        faces.append((bi, bni, bno, bo))
        faces.append((bo, bno, fno, fo))
        faces.append((bi, fi, fni, bni))
    builder.add(material, vertices, faces)


def add_vertical_ray(builder, material, x, y, z, angle, start, end, width, depth):
    u = (math.cos(angle), math.sin(angle), 0.0)
    v = (-math.sin(angle), math.cos(angle), 0.0)
    w = (0.0, 0.0, 1.0)
    mid = (start + end) * 0.5
    center = (x + u[0] * mid, y + u[1] * mid, z)
    kit.add_oriented_box(builder, material, center, (end - start) * 0.5, width * 0.5, depth * 0.5, u, v, w)


def add_dais(builder, x, z, radius, steps=4, top_y=1.05):
    ratios = [0.99, 0.91, 0.82, 0.72, 0.62, 0.54]
    materials = ["DarkStone", "Stone", "StoneLight", "DarkStone", "Stone", "StoneLight"]
    step_h = top_y / steps
    for tier in range(steps):
        r = radius * ratios[min(tier, len(ratios) - 1)]
        y0, y1 = tier * step_h, (tier + 1) * step_h
        mesh.add_loft(builder, materials[tier % len(materials)],
                      [(x, y0, z, r, r), (x, y1, z, r, r)], 24, math.pi / 24)
        if tier < steps - 1:
            mesh.add_loft(builder, "Brass",
                          [(x, y1 - 0.035, z, r + 0.035, r + 0.035), (x, y1 + 0.025, z, r + 0.035, r + 0.035)],
                          24, math.pi / 24)
    top_r = radius * ratios[min(steps, len(ratios) - 1)]
    add_ring_line(builder, x, z, top_r * 0.86, max(0.08, radius * 0.026), y=top_y + 0.022)
    return top_r, top_y


def add_dais_candles(builder, x, z, ring_radius, top_y, count, rng, lights, scale=1.0):
    for index in range(count):
        angle = math.tau * index / count + 0.3
        px, pz = x + math.cos(angle) * ring_radius, z + math.sin(angle) * ring_radius
        h = 0.34 * scale
        mesh.add_loft(builder, "Brass", [(px, top_y, pz, 0.12 * scale, 0.12 * scale),
                                         (px, top_y + h * 0.7, pz, 0.07 * scale, 0.07 * scale),
                                         (px, top_y + h, pz, 0.20 * scale, 0.20 * scale)], 8, 0.39)
        kit.add_flame_cluster(builder, px, top_y + h, pz, 0.95 * scale)
        if index % 2 == 0:
            lights.append((px, pz, 0.55))


def build_moon_altar(builder, x, z, radius, approach, rng, lights, armillary=False):
    dx, dz = approach[0] - x, approach[1] - z
    yaw = math.atan2(dx, dz)
    top_r, top = add_dais(builder, x, z, radius, steps=4, top_y=1.05)
    add_dais_candles(builder, x, z, top_r * 0.84, top, 6, rng, lights, 1.0)
    pedestal_h = max(1.1, radius * 0.42)
    mesh.add_loft(builder, "StoneLight", [
        (x, top, z, radius * 0.24, radius * 0.24),
        (x, top + pedestal_h * 0.5, z, radius * 0.18, radius * 0.18),
        (x, top + pedestal_h, z, radius * 0.25, radius * 0.25)], 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, radius * 0.205, top + pedestal_h * 0.42, 0.045, 0.14, 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, radius * 0.25, top + pedestal_h - 0.05, 0.05, 0.14, 8, math.pi / 8)
    crescent_r = radius * 0.54
    crescent_y = top + pedestal_h + crescent_r
    kit.add_crescent(builder, "Brass", (x, crescent_y, z), crescent_r, yaw,
                     thickness=max(0.16, radius * 0.075), depth=max(0.18, radius * 0.085),
                     span=3.35, segments=24, taper=0.88)
    forward = (math.sin(yaw), math.cos(yaw))
    right = (math.cos(yaw), -math.sin(yaw))
    orb_r = crescent_r * 0.27
    orb = (x + forward[0] * 0.30, crescent_y + 0.12, z + forward[1] * 0.30)
    mesh.add_octahedron(builder, "Star", orb, orb_r, orb_r * 1.65)
    # A bright sliver inside the crescent and two interlocking orbit rings.
    add_vertical_ring(builder, "Flame", orb[0], orb[1], orb[2] + 0.02, orb_r * 1.25, orb_r * 1.42, 0.07, 20)
    add_orbit_ring(builder, orb, crescent_r * 0.46, (right[0], 0.0, right[1]), (0.0, 1.0, 0.0),
                   "Brass", 0.055, 22)
    tilted = 0.55
    add_orbit_ring(builder, orb, crescent_r * 0.40,
                   (right[0], 0.0, right[1]),
                   (forward[0] * tilted, math.sqrt(1.0 - tilted * tilted), forward[1] * tilted),
                   "Brass", 0.05, 22)
    if armillary:
        add_orbit_ring(builder, orb, crescent_r * 0.36, (forward[0], 0.0, forward[1]), (0.0, 1.0, 0.0),
                       "Brass", 0.05, 22)
    add_ring_line(builder, x, z, top_r * 0.70, 0.07, "Rune", y=top + 0.03)
    lights.append((x, z, 1.15))


def build_star_chapel(builder, x, z, radius, approach, rng, lights):
    dx, dz = approach[0] - x, approach[1] - z
    yaw = math.atan2(dx, dz)
    top_r, top = add_dais(builder, x, z, radius, steps=3, top_y=0.72)
    add_dais_candles(builder, x, z, top_r * 0.86, top, 4, rng, lights, 0.78)
    shaft_h = max(1.5, radius * 0.85)
    mesh.add_loft(builder, "StoneLight", [
        (x, top, z, radius * 0.34, radius * 0.34),
        (x, top + shaft_h * 0.55, z, radius * 0.26, radius * 0.26)], 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, radius * 0.26, top + shaft_h * 0.52, 0.04, 0.12, 8, math.pi / 8)
    mesh.add_loft(builder, "DarkStone", [
        (x, top + shaft_h * 0.55, z, radius * 0.27, radius * 0.27),
        (x, top + shaft_h * 0.80, z, radius * 0.22, radius * 0.22)], 4, math.pi / 4)
    obelisk_h = max(1.3, radius * 0.95)
    mesh.add_loft(builder, "Stone", [
        (x, top + shaft_h * 0.80, z, radius * 0.22, radius * 0.22),
        (x, top + shaft_h * 0.80 + obelisk_h, z, radius * 0.06, radius * 0.06)], 4, math.pi / 4)
    kit.add_band(builder, "Brass", x, z, radius * 0.24, top + shaft_h * 0.82, 0.04, 0.12, 4, math.pi / 4)
    cap_y = top + shaft_h * 0.80 + obelisk_h + 0.35
    kit.add_crescent(builder, "Brass", (x, cap_y + radius * 0.36, z), radius * 0.46, yaw,
                     thickness=radius * 0.075, depth=radius * 0.085, span=3.3, segments=16, taper=0.85)
    forward = (math.sin(yaw), math.cos(yaw))
    orb = (x + forward[0] * 0.2, cap_y + radius * 0.38, z + forward[1] * 0.2)
    mesh.add_octahedron(builder, "Star", orb, radius * 0.12, radius * 0.22)
    lights.append((x, z, 0.9))


def build_armillary(builder, x, z, radius, approach, rng, lights):
    top_r, top = add_dais(builder, x, z, radius, steps=4, top_y=1.05)
    add_dais_candles(builder, x, z, top_r * 0.84, top, 6, rng, lights, 1.05)
    shaft_h = max(1.6, radius * 0.62)
    mesh.add_loft(builder, "StoneLight", [
        (x, top, z, radius * 0.34, radius * 0.34),
        (x, top + shaft_h * 0.56, z, radius * 0.20, radius * 0.20)], 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, radius * 0.22, top + shaft_h * 0.54, 0.05, 0.16, 8, math.pi / 8)
    mesh.add_loft(builder, "DarkStone", [
        (x, top + shaft_h * 0.56, z, radius * 0.24, radius * 0.24),
        (x, top + shaft_h, z, radius * 0.32, radius * 0.32),
        (x, top + shaft_h * 1.12, z, radius * 0.20, radius * 0.20)], 8, math.pi / 8)
    cy = top + shaft_h * 1.12 + radius * 0.52
    orb_r = radius * 0.28
    orb = (x, cy, z)
    mesh.add_octahedron(builder, "Star", orb, orb_r, orb_r * 1.6)
    add_vertical_ring(builder, "Brass", x, cy, z, radius * 0.42, radius * 0.46, 0.07, 28)
    add_orbit_ring(builder, orb, radius * 0.54, (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), "Brass", 0.055, 26)
    add_orbit_ring(builder, orb, radius * 0.50, (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), "Brass", 0.055, 26)
    add_orbit_ring(builder, orb, radius * 0.62, (1.0, 0.0, 1.0), (0.0, 1.0, 0.0), "Brass", 0.05, 26)
    add_ring_line(builder, x, z, top_r * 0.70, 0.07, "Rune", y=top + 0.03)
    lights.append((x, z, 1.2))


def build_star_dial_shrine(builder, x, z, radius, approach, rng, lights):
    dx, dz = approach[0] - x, approach[1] - z
    yaw = math.atan2(dx, dz)
    top_r, top = add_dais(builder, x, z, radius, steps=3, top_y=0.82)
    add_dais_candles(builder, x, z, top_r * 0.86, top, 4, rng, lights, 0.72)
    shaft_h = max(1.8, radius * 1.15)
    mesh.add_loft(builder, "DarkStone", [
        (x, top, z, radius * 0.30, radius * 0.30),
        (x, top + shaft_h * 0.55, z, radius * 0.20, radius * 0.20)], 8, math.pi / 8)
    mesh.add_loft(builder, "StoneLight", [
        (x, top + shaft_h * 0.55, z, radius * 0.22, radius * 0.22),
        (x, top + shaft_h, z, radius * 0.14, radius * 0.14)], 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, radius * 0.22, top + shaft_h * 0.55, 0.045, 0.12, 8, math.pi / 8)
    cy = top + shaft_h + radius * 0.62
    # Eight-pointed brass star floating in a vertical halo.
    add_vertical_ring(builder, "Brass", x, cy, z, radius * 0.54, radius * 0.59, 0.09, 28)
    add_vertical_disc(builder, "Star", x, cy, z, radius * 0.20, 0.14, 16)
    for index in range(8):
        angle = index * math.pi / 4
        add_vertical_ray(builder, "Brass", x, cy, z, angle, radius * (0.22 if index % 2 == 0 else 0.18),
                         radius * (0.52 if index % 2 == 0 else 0.40), radius * 0.085, 0.10)
    add_orbit_ring(builder, (x, cy, z), radius * 0.58, (math.cos(yaw), 0.0, -math.sin(yaw)), (0.0, 1.0, 0.0),
                   "Brass", 0.045, 24)
    lights.append((x, z, 1.0))


def build_eclipse_throne(builder, x, z, radius, approach, rng, lights):
    top_r, top = add_dais(builder, x, z, radius, steps=4, top_y=1.25)
    add_dais_candles(builder, x, z, top_r * 0.88, top, 6, rng, lights, 1.05)
    add_ring_line(builder, x, z, top_r * 0.74, 0.09, "Rune", y=top + 0.035)
    # Throne facing +z (south), backrest toward the eclipse disc.
    seat_z = z + 0.95
    mesh.add_box(builder, "DarkStone", (x, top + 0.32, seat_z), (2.9, 0.64, 1.5))
    mesh.add_box(builder, "Brass", (x, top + 0.67, seat_z), (3.05, 0.10, 1.65))
    mesh.add_box(builder, "Cloth", (x, top + 0.73, seat_z + 0.05), (1.8, 0.12, 1.15))
    mesh.add_box(builder, "DarkStone", (x, top + 1.55, z + 0.02), (2.6, 2.1, 0.48))
    mesh.add_box(builder, "Brass", (x, top + 2.62, z + 0.02), (2.85, 0.14, 0.60))
    mesh.add_box(builder, "Cloth", (x, top + 1.72, z + 0.28), (1.55, 1.55, 0.10))
    add_vertical_ray(builder, "Brass", x, top + 1.72, z + 0.35, math.pi * 0.5, 0.25, 1.15, 0.22, 0.07)
    for side in (-1, 1):
        ax = x + side * 1.62
        mesh.add_box(builder, "StoneLight", (ax, top + 0.94, seat_z + 0.05), (0.42, 1.06, 1.55))
        mesh.add_box(builder, "Brass", (ax, top + 1.50, seat_z + 0.05), (0.52, 0.10, 1.65))
        mesh.add_octahedron(builder, "Star", (ax, top + 1.68, seat_z + 0.72), 0.16, 0.28)
        # Tall banner pole beside the throne.
        mx, mz = x + side * 3.32, z - 0.35
        mesh.add_box(builder, "Brass", (mx, top + 1.9, mz), (0.10, 3.8, 0.10))
        mesh.add_octahedron(builder, "Star", (mx, top + 3.88, mz), 0.16, 0.28)
        kit.add_hanging_banner(builder, mx - side * 0.05, top + 3.45, mz + 0.06, 0.82, 2.15, 0.0)
        lights.append((x + side * 2.6, z + 0.5, 0.8))
    # The eclipse: black orb cradled by a radiant gold corona.
    disc_y = top + 3.62
    disc_z = z - 1.18
    add_vertical_disc(builder, "Water", x, disc_y, disc_z + 0.06, 2.03, 0.18, 36)
    add_vertical_ring(builder, "Flame", x, disc_y, disc_z + 0.02, 2.04, 2.28, 0.16, 40)
    add_vertical_ring(builder, "Brass", x, disc_y, disc_z, 2.29, 2.48, 0.26, 40)
    add_vertical_ring(builder, "DeepStone", x, disc_y, disc_z - 0.04, 2.49, 2.62, 0.30, 40)
    for index in range(24):
        angle = math.tau * index / 24 + math.pi / 48
        long = index % 2 == 0
        add_vertical_ray(builder, "Brass" if index % 3 else "Flame", x, disc_y, disc_z,
                         angle, 2.64, 3.38 if long else 3.02, 0.13 if long else 0.085, 0.14)
    # Halo rings glowing behind the disc edge.
    add_vertical_ring(builder, "Rune", x, disc_y, disc_z - 0.10, 2.68, 2.74, 0.10, 40)
    lights.append((x, z - 0.6, 1.25))
    lights.append((x, z + 1.2, 0.9))


def arena_anchor(cx, cz, screen_right, screen_up):
    return (cx + SCREEN_RIGHT[0] * screen_right + SCREEN_UP[0] * screen_up,
            cz + SCREEN_RIGHT[1] * screen_right + SCREEN_UP[1] * screen_up)


def add_facing_disc(builder, material, center, radius, depth, sides=24):
    """Round slab in the camera-facing vertical plane."""
    cx, cy, cz = center
    half = depth * 0.5
    vertices = []
    for side in (-1, 1):
        ox, _, oz = CAMERA_TOWARD
        for index in range(sides):
            angle = math.tau * index / sides
            hx = math.cos(angle) * radius
            hy = math.sin(angle) * radius
            vertices.append((cx + SCREEN_RIGHT[0] * hx + ox * half * side,
                             cy + hy,
                             cz + SCREEN_RIGHT[1] * hx + oz * half * side))
    front = len(vertices)
    vertices.append((cx + CAMERA_TOWARD[0] * (half + 0.01), cy, cz + CAMERA_TOWARD[2] * (half + 0.01)))
    back = len(vertices)
    vertices.append((cx - CAMERA_TOWARD[0] * (half + 0.01), cy, cz - CAMERA_TOWARD[2] * (half + 0.01)))
    faces = []
    for index in range(sides):
        nxt = (index + 1) % sides
        faces.append((front, index, nxt))
        faces.append((back, sides + nxt, sides + index))
        faces.append((index, sides + index, sides + nxt, nxt))
    builder.add(material, vertices, faces)


def build_celestial_orrery(builder, x, z, rng, lights):
    """Camera-facing armillary with a black eclipse heart and a gold corona."""
    for y, r, h, mat in ((0.16, 1.18, 0.32, "DarkStone"), (0.42, 0.96, 0.22, "Stone"),
                         (0.67, 0.78, 0.24, "StoneLight")):
        mesh.add_loft(builder, mat, [(x, y - h * 0.5, z, r, r), (x, y + h * 0.5, z, r, r)],
                      10, math.pi / 10)
    kit.add_band(builder, "Brass", x, z, 0.92, 0.38, 0.055, 0.12, 10, math.pi / 10)
    kit.add_band(builder, "Rune", x, z, 0.72, 0.67, 0.035, 0.08, 10, math.pi / 10)
    mesh.add_loft(builder, "DarkStone", [(x, 0.64, z, 0.24, 0.24), (x, 1.35, z, 0.15, 0.15)], 8, 0.39)
    kit.add_band(builder, "Brass", x, z, 0.20, 0.86, 0.04, 0.56, 8, 0.39)
    cy = 2.72
    half = 1.42
    u = (SCREEN_RIGHT[0], 0.0, SCREEN_RIGHT[1])
    v = (0.0, 1.0, 0.0)
    add_facing_disc(builder, "Water", (x, cy, z), 1.06, 0.20, 30)
    add_orbit_ring(builder, (x, cy, z + 0.03), 1.08, u, v, "Flame", 0.095, 32)
    add_orbit_ring(builder, (x, cy, z + 0.01), 1.22, u, v, "Brass", 0.12, 32)
    add_orbit_ring(builder, (x, cy, z - 0.03), 1.36, u, v, "Rune", 0.055, 32)
    for index in range(16):
        angle = math.tau * index / 16 + math.pi / 32
        length = 0.42 if index % 2 == 0 else 0.25
        px = x + SCREEN_RIGHT[0] * math.cos(angle) * (1.44 + length * 0.5)
        pz = z + SCREEN_RIGHT[1] * math.cos(angle) * (1.44 + length * 0.5)
        py = cy + math.sin(angle) * (1.44 + length * 0.5)
        radial = (SCREEN_RIGHT[0] * math.cos(angle), math.sin(angle), SCREEN_RIGHT[1] * math.cos(angle))
        tangent = (-SCREEN_RIGHT[0] * math.sin(angle), math.cos(angle), -SCREEN_RIGHT[1] * math.sin(angle))
        kit.add_oriented_box(builder, "Brass" if index % 3 else "Flame", (px, py, pz),
                             length * 0.5, 0.055, 0.045, radial, tangent, CAMERA_TOWARD)
    # Two tilted meridian rings turn the flat eclipse into a navigational instrument.
    add_orbit_ring(builder, (x, cy, z), 1.54, (u[0] * 0.93, 0.36, u[2] * 0.93), v, "Brass", 0.065, 28)
    add_orbit_ring(builder, (x, cy, z), 1.50, u, (0.0, 0.92, 0.39), "Rune", 0.05, 28)
    mesh.add_octahedron(builder, "Star", (x, cy, z + 0.04), 0.33, 0.56)
    for side in (-1, 1):
        px = x + SCREEN_RIGHT[0] * side * 0.92
        pz = z + SCREEN_RIGHT[1] * side * 0.92
        mesh.add_octahedron(builder, "Star", (px, 1.22, pz), 0.16, 0.27)
        kit.add_flame_cluster(builder, px, 1.14, pz, 0.54)
    lights.append((x, z, 1.45))


def build_moon_obelisk(builder, x, z, rng, lights):
    """Low moon-dial pylon visible under the left HUD shelf."""
    for y, r, h, mat in ((0.14, 0.88, 0.28, "DarkStone"), (0.40, 0.66, 0.26, "StoneLight")):
        mesh.add_loft(builder, mat, [(x, y - h * 0.5, z, r, r), (x, y + h * 0.5, z, r, r)],
                      8, math.pi / 8)
    kit.add_band(builder, "Rune", x, z, 0.62, 0.46, 0.045, 0.10, 8, math.pi / 8)
    mesh.add_loft(builder, "DarkStone", [(x, 0.52, z, 0.28, 0.28), (x, 1.42, z, 0.22, 0.22),
                                         (x, 2.02, z, 0.12, 0.12)], 8, 0.39)
    kit.add_band(builder, "Brass", x, z, 0.24, 1.18, 0.045, 0.16, 8, 0.39)
    yaw = math.radians(35.0)
    kit.add_crescent(builder, "Brass", (x, 2.86, z), 0.74, yaw, thickness=0.10, depth=0.13,
                     span=3.15, segments=18, taper=0.82)
    mesh.add_octahedron(builder, "Star", (x, 2.78, z + 0.05), 0.25, 0.44)
    add_orbit_ring(builder, (x, 2.78, z), 0.93, (SCREEN_RIGHT[0], 0.0, SCREEN_RIGHT[1]),
                   (0.18, 0.98, -0.06), "Brass", 0.055, 26)
    add_orbit_ring(builder, (x, 2.78, z), 0.85, (SCREEN_RIGHT[0] * 0.72, 0.62, SCREEN_RIGHT[1] * 0.72),
                   (0.0, 1.0, 0.0), "Rune", 0.042, 24)
    lights.append((x, z, 1.1))


def dress_moonwell_arena(builder, cx, cz, rng, lights):
    # Keep the famous moon-phase dial, but add a teal inner orbit and star markers that hold at play zoom.
    kit.add_flat_ring(builder, "Rune", cx, cz, 7.10, 7.18, 0.034, 64)
    kit.add_flat_ring(builder, "Brass", cx, cz, 10.86, 11.06, 0.034, 64)
    for index in range(16):
        angle = math.tau * index / 16 + math.pi / 16
        px, pz = cx + math.cos(angle) * 9.48, cz + math.sin(angle) * 9.48
        mesh.add_octahedron(builder, "Star" if index % 2 else "Brass", (px, 0.11, pz), 0.10, 0.18)
    ox, oz = arena_anchor(cx, cz, 6.55, -0.10)
    build_celestial_orrery(builder, ox, oz, rng, lights)
    mx, mz = arena_anchor(cx, cz, -5.85, -2.35)
    build_moon_obelisk(builder, mx, mz, rng, lights)
    # Small floating reliquaries mark the outer orbit without reaching into the boss's 5.2 m nova.
    for index, right, up, height in ((-2, -5.4, 4.25, 2.55), (2, 5.35, 4.10, 2.7),
                                     (-3, -8.35, 0.75, 1.95), (3, 8.15, -1.35, 2.15)):
        px, pz = arena_anchor(cx, cz, right, up)
        mesh.add_loft(builder, "DarkStone", [(px, 0.0, pz, 0.42, 0.42), (px, 0.26, pz, 0.30, 0.30),
                                             (px, height * 0.55, pz, 0.16, 0.16)], 6, 0.39)
        kit.add_band(builder, "Brass", px, pz, 0.21, 0.76, 0.04, 0.58, 6, 0.39)
        mesh.add_octahedron(builder, "Star" if index > 0 else "Rune", (px, height, pz), 0.24, 0.48)
        add_orbit_ring(builder, (px, height, pz), 0.68, (SCREEN_RIGHT[0], 0.0, SCREEN_RIGHT[1]),
                       (0.0, 1.0, 0.0), "Brass", 0.045, 20)
        lights.append((px, pz, 0.72))


def build_blocker_column(builder, block, rng, lights, grand=False):
    x, z = block["center_xz"]
    r = block["radius_m"]
    height = max(block["height_m"], 3.6)
    mesh.add_loft(builder, "DarkStone", [
        (x, 0.0, z, r * 0.98, r * 0.98), (x, 0.30, z, r * 0.98, r * 0.98),
        (x, 0.36, z, r * 0.84, r * 0.84), (x, 0.60, z, r * 0.84, r * 0.84)], 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, r * 0.82, 0.58, 0.04, 0.10, 8, math.pi / 8)
    shaft_top = height * 0.80
    mesh.add_loft(builder, "StoneLight", [
        (x, 0.60, z, r * 0.62, r * 0.62), (x, shaft_top, z, r * 0.48, r * 0.48)], 8, math.pi / 8)
    for index in range(4):
        angle = math.pi * 0.25 + index * math.pi * 0.5
        px, pz = x + math.cos(angle) * r * 0.58, z + math.sin(angle) * r * 0.58
        mesh.add_box(builder, "Brass", (px, (0.75 + shaft_top) * 0.5, pz),
                     (0.07 * r + 0.04, shaft_top - 0.85, 0.05 * r + 0.03), -angle)
    kit.add_band(builder, "Brass", x, z, r * 0.49, shaft_top - 0.06, 0.05, 0.14, 8, math.pi / 8)
    mesh.add_loft(builder, "DarkStone", [
        (x, shaft_top, z, r * 0.48, r * 0.48), (x, height * 0.88, z, r * 0.72, r * 0.72),
        (x, height * 0.95, z, r * 0.60, r * 0.60)], 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, r * 0.60, height * 0.94, 0.06, 0.14, 8, math.pi / 8)
    kit.add_flame_cluster(builder, x, height * 0.98, z, 1.55 if grand else 1.35)
    if grand:
        kit.add_crescent(builder, "Brass", (x, height * 0.98 + r * 0.75, z), r * 0.62, 0.0,
                         thickness=0.07, depth=0.08, span=3.2, segments=14, taper=0.85)
    lights.append((x, z, 1.0))


def dress_void(builder, layout, rng):
    half_x, half_z = layout["bounds_m"]
    mesh.add_flat_polygon(builder, "Water", [
        (-half_x * 0.5 - 90, -half_z * 0.5 - 90), (half_x * 0.5 + 90, -half_z * 0.5 - 90),
        (half_x * 0.5 + 90, half_z * 0.5 + 90), (-half_x * 0.5 - 90, half_z * 0.5 + 90)], VOID_Y)
    placed = 0
    attempts = 0
    while placed < 30 and attempts < 500:
        attempts += 1
        x = rng.uniform(-38.0, 68.0)
        z = rng.uniform(-50.0, 48.0)
        if near_walkable(layout, x, z, 3.2):
            continue
        y = rng.uniform(VOID_Y + 1.0, -1.6)
        size = rng.uniform(0.06, 0.13)
        mesh.add_octahedron(builder, "Star", (x, y, z), size, size * 2.6)
        placed += 1


# ---------------------------------------------------------------------------
# Floor-specific paving inlays
# ---------------------------------------------------------------------------

def dress_inlays(builder, layout, floor):
    areas = {area["id"]: area for area in layout["walkable_areas"]}
    landings = [area for area in layout["walkable_areas"] if area.get("kind") == "camp"]
    for area in landings:
        circle = circle_of(area)
        if circle is not None:
            cx, cz, radius, _ = circle
            seal_star_dial(builder, cx, cz, radius * 0.57, 0.0, 0.03)
    if "walk.exit_pad" in areas:
        cx, cz, radius, _ = circle_of(areas["walk.exit_pad"])
        seal_ring_compass(builder, cx, cz, radius * 0.64, 0.03, 16)

    if floor == 1:
        seal_star_dial(builder, 12, 10, 9.4, 0.0, 0.03)
        add_ring_line(builder, 12, 6, 14.8, 0.09, y=0.03)
        add_ring_line(builder, 12, 6, 19.0, 0.17, y=0.03)
        add_ring_line(builder, 12, 6, 22.6, 0.10, y=0.03)
        add_tick_ring(builder, 12, 6, 19.2, 22.4, 36, 0.07, y=0.032)
        add_moon_phases_ring(builder, 12, 6, 16.9, 8, 0.036, math.pi / 8, 0.86)
        tx, tz = 12, -32
        add_ring_line(builder, tx, tz, 7.3, 0.08, "Rune", y=0.032)
        add_ring_line(builder, tx, tz, 8.5, 0.10, y=0.03)
        add_ring_line(builder, tx, tz, 10.1, 0.13, y=0.03)
        add_tick_ring(builder, tx, tz, 10.25, 10.55, 24, 0.08, y=0.032)
        for index in range(8):
            angle = index * math.tau / 8 + math.pi / 8
            add_disc_flat(builder, "Brass", tx + math.cos(angle) * 9.3, tz + math.sin(angle) * 9.3,
                          0.28, 0.034, 12)
        for cx, cz in ((-9, -28), (33, -28)):
            add_ring_line(builder, cx, cz, 3.3, 0.10, y=0.03)
            add_ring_line(builder, cx, cz, 4.8, 0.08, y=0.03)
            add_ring_line(builder, cx, cz, 5.85, 0.13, y=0.03)
            add_tick_ring(builder, cx, cz, 4.95, 5.6, 16, 0.07, y=0.032)
    elif floor == 2:
        ax, az = 2, -20
        add_ring_line(builder, ax, az, 6.5, 0.14, y=0.03)
        add_ring_line(builder, ax, az, 8.6, 0.08, y=0.03)
        add_ring_line(builder, ax, az, 11.8, 0.11, y=0.03)
        add_ring_line(builder, ax, az, 14.6, 0.11, y=0.03)
        add_ring_line(builder, ax, az, 17.0, 0.17, y=0.03)
        add_tick_ring(builder, ax, az, 8.7, 11.6, 24, 0.07, y=0.032)
        add_tick_ring(builder, ax, az, 14.8, 16.6, 36, 0.07, y=0.032)
        add_moon_phases_ring(builder, ax, az, 13.2, 12, 0.036, math.pi / 12, 1.0)
        bx, bz = 32, 14
        add_ring_line(builder, bx, bz, 7.1, 0.14, y=0.03)
        add_ring_line(builder, bx, bz, 9.3, 0.08, y=0.03)
        add_ring_line(builder, bx, bz, 11.4, 0.12, y=0.03)
        add_ring_line(builder, bx, bz, 14.2, 0.10, y=0.03)
        add_ring_line(builder, bx, bz, 16.1, 0.17, y=0.03)
        add_tick_ring(builder, bx, bz, 7.2, 9.2, 24, 0.08, y=0.033)
        add_tick_ring(builder, bx, bz, 14.35, 15.85, 36, 0.07, y=0.032)
        add_moon_phases_ring(builder, bx, bz, 12.8, 8, 0.036, 0.0, 0.95)
        tx, tz = -24, 26
        add_ring_line(builder, tx, tz, 3.4, 0.10, y=0.03)
        add_ring_line(builder, tx, tz, 4.7, 0.08, y=0.03)
        add_ring_line(builder, tx, tz, 6.25, 0.13, y=0.03)
        add_tick_ring(builder, tx, tz, 4.85, 6.05, 16, 0.07, y=0.032)
    elif floor == 3:
        hx, hz = 16, 0
        add_ring_line(builder, hx, hz, 6.3, 0.14, y=0.03)
        add_ring_line(builder, hx, hz, 7.7, 0.08, y=0.03)
        add_ring_line(builder, hx, hz, 11.9, 0.15, y=0.03)
        add_tick_ring(builder, hx, hz, 6.35, 7.65, 16, 0.08, y=0.032)
        add_tick_ring(builder, hx, hz, 11.95, 12.45, 36, 0.07, y=0.032)
        add_moon_phases_ring(builder, hx, hz, 10.3, 12, 0.036, math.pi / 12, 0.95)
        # North-west: spoked star dial.
        cx, cz = -9, -33
        add_ring_line(builder, cx, cz, 4.1, 0.12, y=0.03)
        add_ring_line(builder, cx, cz, 5.7, 0.08, y=0.03)
        add_ring_line(builder, cx, cz, 7.6, 0.13, y=0.03)
        add_tick_ring(builder, cx, cz, 4.25, 5.55, 16, 0.075, y=0.032)
        add_tick_ring(builder, cx, cz, 5.85, 7.45, 24, 0.07, y=0.032)
        # North-east: celestial sphere triangulation.
        cx, cz = 44, -30
        add_ring_line(builder, cx, cz, 4.5, 0.12, y=0.03)
        add_ring_line(builder, cx, cz, 5.9, 0.08, y=0.03)
        add_ring_line(builder, cx, cz, 7.5, 0.13, y=0.03)
        add_ring_line(builder, cx, cz, 8.4, 0.09, y=0.03)
        for index in range(8):
            angle = index * math.tau / 8
            add_disc_flat(builder, "Brass", cx + math.cos(angle) * 7.5, cz + math.sin(angle) * 7.5, 0.25, 0.036, 12)
        add_tick_ring(builder, cx, cz, 4.65, 5.75, 16, 0.07, y=0.032)
        # South-east and south-west: moon-phase rings.
        for cx, cz, outer in ((48, 26, 7.7), (-9, 31, 7.35)):
            add_ring_line(builder, cx, cz, 4.3, 0.12, y=0.03)
            add_ring_line(builder, cx, cz, 6.0, 0.08, y=0.03)
            add_ring_line(builder, cx, cz, outer, 0.14, y=0.03)
            add_tick_ring(builder, cx, cz, 4.45, 5.8, 16, 0.075, y=0.032)
            add_moon_phases_ring(builder, cx, cz, (outer + 4.3) * 0.5 + 0.1, 8, 0.036, 0.0, 0.82)
    else:
        cx, cz = 14, 2
        seal_moon_phases(builder, cx, cz, 12.3, 0.03)
        add_ring_line(builder, cx, cz, 14.9, 0.09, y=0.03)
        add_ring_line(builder, cx, cz, 18.0, 0.11, y=0.03)
        add_ring_line(builder, cx, cz, 20.6, 0.17, y=0.03)
        add_ring_line(builder, cx, cz, 24.8, 0.10, y=0.03)
        add_ring_line(builder, cx, cz, 29.0, 0.11, y=0.03)
        add_ring_line(builder, cx, cz, 31.0, 0.22, y=0.03)
        add_moon_phases_ring(builder, cx, cz, 22.5, 16, 0.036, math.pi / 16, 1.12)
        add_tick_ring(builder, cx, cz, 29.2, 30.5, 40, 0.075, y=0.032)
        add_tick_ring(builder, cx, cz, 13.1, 14.65, 36, 0.07, y=0.032)
        for index in range(8):
            angle = index * math.pi / 4 + math.pi / 8
            add_ray(builder, cx, cz, angle, 18.25, 20.4, 0.10, y=0.033)
            add_ray(builder, cx, cz, angle, 25.0, 28.75, 0.10, y=0.033)
        ax, az = 14, -43
        add_ring_line(builder, ax, az, 6.3, 0.10, y=0.03)
        add_ring_line(builder, ax, az, 7.7, 0.08, y=0.03)
        add_ring_line(builder, ax, az, 9.35, 0.14, y=0.03)
        add_tick_ring(builder, ax, az, 6.45, 7.55, 20, 0.07, y=0.032)
        add_tick_ring(builder, ax, az, 7.85, 9.15, 28, 0.07, y=0.032)
        for sx, sz, outer, inner in ((14, 45, 7.1, 3.9), (63, 2, 6.45, 3.9)):
            add_ring_line(builder, sx, sz, inner, 0.12, y=0.03)
            add_ring_line(builder, sx, sz, (inner + outer) * 0.5, 0.08, y=0.03)
            add_ring_line(builder, sx, sz, outer, 0.13, y=0.03)
            add_tick_ring(builder, sx, sz, inner + 0.15, (inner + outer) * 0.5 - 0.15, 16, 0.075, y=0.032)


# ---------------------------------------------------------------------------
# Ground vertex colours: paving/road mix plus baked warm lantern pools
# ---------------------------------------------------------------------------

def paint_ground(builder, layout, lights):
    vertices = builder.parts["Ground"]["vertices"]
    roads = [(road["points_xz"], road["width_m"] * 0.5) for road in layout["roads"]]
    colors = []
    for x, _y, z in vertices:
        road_w = 0.0
        for points, half in roads:
            distance = mesh.polyline_distance(x, z, points)
            if distance <= half:
                road_w = 1.0
                break
            road_w = max(road_w, max(0.0, 1.0 - (distance - half) / 1.35))
        paving = min(1.0, 0.88 + 0.07 * math.sin(x * 0.31 + z * 0.47) + 0.04 * math.cos(x * 0.63 - z * 0.39))
        warmth = 0.0
        for lx, lz, strength in lights:
            dx, dz = x - lx, z - lz
            warmth += strength * math.exp(-(dx * dx + dz * dz) / 52.0)
        colors.append((min(1.0, road_w * 0.95), min(1.0, warmth * 0.9), max(0.0, paving), 1.0))
    builder.ground_colors = colors


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def build(builder, layout, style, rng):
    floor = int(style["id"].rsplit("_", 1)[1])
    lights = []
    dress_void(builder, layout, rng)
    for index, area in enumerate(layout["walkable_areas"]):
        if "polygon_xz" in area:
            build_circular_platform(builder, index, area, layout, rng, lights)
        else:
            build_corridor(builder, index, area, layout, rng, lights)
    for block in layout["blockers"]:
        if block["kind"] != "circle" or "column" not in block["id"]:
            continue
        build_blocker_column(builder, block, rng, lights, grand="nave_column" in block["id"])
    for landmark in layout["landmarks"]:
        kind = landmark["kind"]
        x, z = landmark["position_xz"]
        approach = landmark["approach_xz"]
        radius = landmark["radius_m"]
        if kind == "moon_altar":
            build_moon_altar(builder, x, z, radius, approach, rng, lights, armillary=radius >= 4.5)
        elif kind == "star_chapel":
            build_star_chapel(builder, x, z, radius, approach, rng, lights)
        elif kind == "armillary":
            build_armillary(builder, x, z, radius, approach, rng, lights)
        elif kind == "star_dial":
            build_star_dial_shrine(builder, x, z, radius, approach, rng, lights)
        elif kind == "eclipse_throne":
            build_eclipse_throne(builder, x, z, radius, approach, rng, lights)
    dress_inlays(builder, layout, floor)
    if floor == 4:
        dress_moonwell_arena(builder, 14, 2, rng, lights)
    paint_ground(builder, layout, lights)
    return builder

