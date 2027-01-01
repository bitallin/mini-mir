"""Cinder Forge (熔脊深坑) scenes. XZ metres, four forge floors over molten rock.

Every walkable primitive is either a convex platform polygon (regular circle,
chamfered square or rotated forge deck) or a capsule corridor. Ground fans,
skirting, parapets, railings and spawn pools are generated from the same
compiled layout primitives as server navigation, so the rendered floor and the
reachable playfield always share one boundary. Ornament follows the concept
art: charred basalt and riveted iron, ember-orange furnace niches, brass rails
and cogwheels, red forge banners, and the tyrant's anvil under a chain-hung
hammer in the northern apse.
"""
import math

import embermoon_landmarks as kit
import map_scene as mesh

CIRCLE_SIDES = 36
PASSAGE_MARGIN = 0.14
RAIL_OFFSET = 0.17

# Floor decks sit at y = 0; these are the molten depths beneath them.
FLOOR_LAVA_Y = {1: -6.4, 2: -1.35, 3: -5.8, 4: -4.8}
FLOOR_SKIRT_Y = {1: -6.2, 2: -2.0, 3: -5.4, 4: -4.65}
SCREEN_RIGHT = (math.cos(math.radians(35.0)), -math.sin(math.radians(35.0)))
SCREEN_UP = (-math.sin(math.radians(35.0)), -math.cos(math.radians(35.0)))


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
    """Returns (cx, cz, radius, apothem) when the polygon is a regular platform."""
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


def add_beam(builder, material, p0, p1, width, depth=None):
    dx, dy, dz = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
    length = math.sqrt(dx * dx + dy * dy + dz * dz)
    if length < 1e-5:
        return
    u = (dx / length, dy / length, dz / length)
    if abs(u[1]) > 0.98:
        v = (1.0, 0.0, 0.0)
    else:
        v = (-u[2], 0.0, u[0])
        vl = math.hypot(v[0], v[2]) or 1.0
        v = (v[0] / vl, 0.0, v[2] / vl)
    w = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
    wl = math.sqrt(w[0] ** 2 + w[1] ** 2 + w[2] ** 2) or 1.0
    w = (w[0] / wl, w[1] / wl, w[2] / wl)
    mid = ((p0[0] + p1[0]) * 0.5, (p0[1] + p1[1]) * 0.5, (p0[2] + p1[2]) * 0.5)
    kit.add_oriented_box(builder, material, mid, length * 0.5, width * 0.5,
                         (width if depth is None else depth) * 0.5, u, v, w)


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


def polygon_edges(polygon):
    return [(polygon[i], polygon[(i + 1) % len(polygon)]) for i in range(len(polygon))]


def outward_normal(a, b, polygon):
    dx, dz = b[0] - a[0], b[1] - a[1]
    length = math.hypot(dx, dz)
    if length < 1e-6:
        return 0.0, 0.0, 1.0, 0.0, 0.0
    ux, uz = dx / length, dz / length
    nx, nz = uz, -ux
    if point_in_polygon((a[0] + b[0]) * 0.5 + nx * 0.2, (a[1] + b[1]) * 0.5 + nz * 0.2, polygon):
        nx, nz = -nx, -nz
    return nx, nz, ux, uz, length


def corridor_y(index):
    return 0.008 + (index % 12) * 0.0012


# ---------------------------------------------------------------------------
# Ground surfaces (Ground) matching the compiled walkable primitives
# ---------------------------------------------------------------------------

def append_ground(builder, vertices, faces, info, kind):
    builder.add("Ground", vertices, faces)
    info["meta"].extend([kind] * len(vertices))


def add_ground_polygon(builder, polygon, info, y=0.0, kind="polygon"):
    cx, cz = polygon_center(polygon)
    count = len(polygon)
    vertices = [(point[0], y, point[1]) for point in polygon] + [(cx, y, cz)]
    faces = [(count, (index + 1) % count, index) for index in range(count)]
    append_ground(builder, vertices, faces, info, kind)


def add_ground_disc(builder, cx, cz, radius, y, sides, info, kind="corridor"):
    vertices = [(cx, y, cz)]
    for index in range(sides):
        angle = math.tau * index / sides
        vertices.append((cx + math.cos(angle) * radius, y, cz + math.sin(angle) * radius))
    faces = [(0, 1 + (index + 1) % sides, 1 + index) for index in range(sides)]
    append_ground(builder, vertices, faces, info, kind)


def add_ground_corridor(builder, points, width, y, info):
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
        append_ground(builder, quad, [(0, 1, 2, 3)], info, "corridor")
    for px, pz in points:
        add_ground_disc(builder, px, pz, half, y - 0.002, 16, info, "corridor")


def add_irregular_patch(builder, material, cx, cz, rx, rz, y, rng, sides=14):
    points = []
    for index in range(sides):
        angle = math.tau * index / sides + rng.uniform(-0.1, 0.1)
        scale = rng.uniform(0.8, 1.08)
        points.append((cx + math.cos(angle) * rx * scale, cz + math.sin(angle) * rz * scale))
    mesh.add_flat_polygon(builder, material, points, y)


# ---------------------------------------------------------------------------
# Perimeter walls, skirts, posts
# ---------------------------------------------------------------------------

def exposed_segments(layout, self_index, polygon, step=0.28):
    """Exposed edge runs of a platform polygon, skipping bridge mouths and overlaps."""
    segments = []
    for a, b in polygon_edges(polygon):
        nx, nz, ux, uz, length = outward_normal(a, b, polygon)
        if length < 1e-4:
            continue
        samples = max(1, int(math.ceil(length / step)))
        flags = []
        for k in range(samples):
            t = (k + 0.5) / samples
            ox = a[0] + (b[0] - a[0]) * t + nx * 0.34
            oz = a[1] + (b[1] - a[1]) * t + nz * 0.34
            flags.append(not other_covers(layout, self_index, ox, oz, margin=0.04))
        start = None
        for k, flag in enumerate(flags + [False]):
            if flag and start is None:
                start = k
            elif not flag and start is not None:
                t0, t1 = start / samples, k / samples
                segments.append((a[0] + (b[0] - a[0]) * t0, a[1] + (b[1] - a[1]) * t0,
                                 a[0] + (b[0] - a[0]) * t1, a[1] + (b[1] - a[1]) * t1, nx, nz))
                start = None
    return segments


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


RIM_STYLES = {
    1: dict(wall_h=0.60, wall_t=0.46, base_mat="DarkStone", cap_mat="StoneLight", trim_mat="Brass",
            post_spacing=5.4, post_h=0.96, post_mat="StoneLight", banners=True, flame_scale=1.0,
            light_strength=0.82, rail_light=0.62),
    2: dict(wall_h=0.54, wall_t=0.40, base_mat="DarkStone", cap_mat="StoneLight", trim_mat="Brass",
            post_spacing=5.0, post_h=0.90, post_mat="StoneLight", banners=True, flame_scale=0.9,
            light_strength=0.74, rail_light=0.56),
    3: dict(wall_h=0.64, wall_t=0.46, base_mat="DarkStone", cap_mat="StoneLight", trim_mat="Brass",
            post_spacing=5.0, post_h=1.02, post_mat="StoneLight", banners=True, flame_scale=1.05,
            light_strength=0.86, rail_light=0.66),
    4: dict(wall_h=0.62, wall_t=0.46, base_mat="DarkStone", cap_mat="StoneLight", trim_mat="Brass",
            post_spacing=4.4, post_h=0.98, post_mat="StoneLight", banners=True, flame_scale=1.0,
            light_strength=0.84, rail_light=0.64),
}


def build_rim_post(builder, px, pz, order, rng, lights, style):
    height = style["post_h"]
    mesh.add_loft(builder, style["post_mat"], [
        (px, 0.0, pz, 0.26, 0.26), (px, 0.30, pz, 0.18, 0.18),
        (px, height * 0.70, pz, 0.15, 0.15)], 6, 0.52)
    mesh.add_box(builder, "Brass", (px, height * 0.70 + 0.03, pz), (0.40, 0.09, 0.40))
    if order % 2 == 0:
        kit.add_flame_cluster(builder, px, height * 0.72, pz, style.get("flame_scale", 0.95))
        lights.append((px, pz, style.get("light_strength", 0.72)))
    else:
        kit.add_lantern_head(builder, px, height * 0.80, pz, 0.95)
        lights.append((px, pz, style.get("light_strength", 0.72) * 0.7))
    if style.get("banners") and order % 5 == 2:
        mesh.add_box(builder, "Brass", (px, height * 0.70 + 0.66, pz), (0.06, 1.24, 0.06))
        kit.add_hanging_banner(builder, px, height * 0.70 + 1.20, pz + 0.05, 0.56, 1.02, 0.0)


def build_rim_segments(builder, layout, index, polygon, rng, lights, style):
    segments = exposed_segments(layout, index, polygon, step=0.28)
    height = style["wall_h"]
    thickness = style["wall_t"]
    posts = []
    spacing = style["post_spacing"]
    for x0, z0, x1, z1, nx, nz in segments:
        length = math.hypot(x1 - x0, z1 - z0)
        if length < 0.12:
            continue
        ox, oz = nx * (thickness * 0.28), nz * (thickness * 0.28)
        ax, az, bx, bz = x0 + ox, z0 + oz, x1 + ox, z1 + oz
        add_segment_box(builder, style["base_mat"], ax, az, bx, bz, thickness, height * 0.5, height)
        add_segment_box(builder, style["cap_mat"], ax, az, bx, bz, thickness * 1.16, height + 0.05, 0.10)
        add_segment_box(builder, style["trim_mat"], ax - nx * 0.03, az - nz * 0.03,
                        bx - nx * 0.03, bz - nz * 0.03, thickness * 1.06, height * 0.52, 0.055)
        count = max(1, int(round(length / spacing)))
        for k in range(count + 1):
            tt = k / count
            px, pz = x0 + (x1 - x0) * tt + nx * (thickness * 0.28), z0 + (z1 - z0) * tt + nz * (thickness * 0.28)
            if all((px - qx) ** 2 + (pz - qz) ** 2 > (spacing * 0.42) ** 2 for qx, qz in posts):
                posts.append((px, pz))
    for order, (px, pz) in enumerate(posts):
        build_rim_post(builder, px, pz, order, rng, lights, style)


def build_polygon_skirt(builder, polygon, base_y, floor, buttresses=True):
    for a, b in polygon_edges(polygon):
        nx, nz, ux, uz, length = outward_normal(a, b, polygon)
        if length < 1e-4:
            continue
        ox, oz = nx * 0.06, nz * 0.06
        cx_m, cz_m = (a[0] + b[0]) * 0.5 + ox, (a[1] + b[1]) * 0.5 + oz
        yaw = -math.atan2(b[1] - a[1], b[0] - a[0])
        height = -base_y
        mesh.add_box(builder, "DeepStone", (cx_m, base_y + height * 0.5, cz_m),
                     (length + 0.08, height, 0.5), yaw)
        mesh.add_box(builder, "DarkStone", (cx_m, -0.35, cz_m), (length + 0.06, 0.7, 0.56), yaw)
        mesh.add_box(builder, "Brass", (cx_m, -0.62, cz_m), (length + 0.04, 0.1, 0.6), yaw)
        rib_top = -0.68
        rib_bottom = base_y + 0.35
        ribs = max(1, int(length // 4.5))
        for k in range(ribs):
            t = (k + 0.5) / ribs
            px = a[0] + (b[0] - a[0]) * t + nx * 0.2
            pz = a[1] + (b[1] - a[1]) * t + nz * 0.2
            mesh.add_box(builder, "DarkStone", (px, (rib_top + rib_bottom) * 0.5, pz),
                         (0.62, rib_top - rib_bottom, 0.36), yaw)
        if floor == 2 and int(round(a[1] * 3 + a[0] * 2)) % 5 == 0:
            # Molten spill over the deck edge into the channel.
            fx, fz = cx_m + nx * 0.30, cz_m + nz * 0.30
            mesh.add_box(builder, "Ember", (fx, -0.56, fz), (min(length * 0.45, 1.6), 0.08, 0.14), yaw)
            mesh.add_box(builder, "Flame", (fx, -0.50, fz), (min(length * 0.22, 0.8), 0.07, 0.07), yaw)
    if buttresses and len(polygon) <= 12:
        for vx, vz in polygon:
            height = -base_y
            mesh.add_box(builder, "DarkStone", (vx, base_y + height * 0.5, vz), (0.62, height, 0.62))


def build_circle_skirt(builder, cx, cz, edge, base_y):
    radius = edge - 0.03
    mesh.add_loft(builder, "DeepStone", [(cx, base_y, cz, radius, radius), (cx, -0.70, cz, radius, radius)],
                  CIRCLE_SIDES, 0.0)
    mesh.add_loft(builder, "DarkStone", [(cx, -0.72, cz, radius + 0.04, radius + 0.04),
                                         (cx, -0.02, cz, radius + 0.04, radius + 0.04)], CIRCLE_SIDES, 0.0)
    mesh.add_loft(builder, "Brass", [(cx, -0.68, cz, radius + 0.09, radius + 0.09),
                                     (cx, -0.55, cz, radius + 0.09, radius + 0.09)], CIRCLE_SIDES, 0.0)


def build_rim_platform(builder, index, area, layout, rng, lights, info, floor, base_y):
    polygon = area["polygon_xz"]
    add_ground_polygon(builder, polygon, info, 0.0)
    circle = circle_of(area)
    if circle is not None:
        cx, cz, _radius, edge = circle
        build_circle_skirt(builder, cx, cz, edge, base_y)
    else:
        build_polygon_skirt(builder, polygon, base_y, floor)
    build_rim_segments(builder, layout, index, polygon, rng, lights, RIM_STYLES[floor])


# ---------------------------------------------------------------------------
# Arcade colonnades around circular halls
# ---------------------------------------------------------------------------

def forge_colonnade_bay(builder, cx, cz, edge, angle, width, height, bay_index, big, rng, lights):
    """One forge arcade bay: dark basalt back wall, glowing furnace niche, brass bands."""
    wall_center = edge + 0.265
    add_tangent_box(builder, "DarkStone", cx, cz, wall_center, angle, width + 0.04, height, 0.55, height * 0.5)
    add_tangent_box(builder, "Stone", cx, cz, edge + 0.10, angle, width + 0.01, 1.0, 0.22, 0.5)
    add_tangent_box(builder, "Brass", cx, cz, edge + 0.03, angle, width + 0.02, 0.07, 0.10, 1.03)
    add_tangent_box(builder, "DeepStone", cx, cz, edge - 0.006, angle,
                    min(width * 0.60, 1.35 if big else 1.12), 1.75, 0.026, 2.04)
    niche = min(width * 0.36, 0.72 if big else 0.56)
    add_tangent_box(builder, "Ember", cx, cz, edge - 0.024, angle, niche, 1.42, 0.018, 2.0)
    add_tangent_box(builder, "Flame", cx, cz, edge - 0.032, angle, niche * 0.42, 1.12, 0.014, 1.94)
    add_tangent_box(builder, "Brass", cx, cz, edge - 0.028, angle, niche + 0.28, 0.075, 0.03, 2.76)
    add_tangent_box(builder, "Brass", cx, cz, edge - 0.028, angle, niche + 0.28, 0.085, 0.03, 1.24)
    add_tangent_box(builder, "StoneLight", cx, cz, edge + 0.22, angle, width + 0.10, 0.22, 0.66, height + 0.11)
    add_tangent_box(builder, "Brass", cx, cz, edge + 0.22, angle, width + 0.12, 0.10, 0.70, height + 0.28)
    add_tangent_box(builder, "DarkStone", cx, cz, edge + 0.13, angle, 0.46, 0.52, 0.36, 0.26)
    add_tangent_box(builder, "StoneLight", cx, cz, edge + 0.14, angle, 0.34, height + 0.30, 0.28,
                    (height + 0.30) * 0.5 + 0.22)
    add_tangent_box(builder, "Brass", cx, cz, edge + 0.13, angle, 0.46, 0.14, 0.38, height + 0.35)
    if bay_index % 2 == 0:
        px = cx + math.cos(angle) * (edge + 0.12)
        pz = cz + math.sin(angle) * (edge + 0.12)
        kit.add_flame_cluster(builder, px, height + 0.64, pz, 1.38 if big else 1.16)
        lights.append((px, pz, 0.95))
    if bay_index % 4 == 1 and width >= 1.9:
        px = cx + math.cos(angle) * (edge + 0.04)
        pz = cz + math.sin(angle) * (edge + 0.04)
        kit.add_hanging_banner(builder, px, height + 0.02, pz, min(0.95, width * 0.45),
                               1.72 if big else 1.48, tangent_yaw(angle))
    if bay_index % 6 == 3 and big:
        px = cx + math.cos(angle) * (edge + 0.22)
        pz = cz + math.sin(angle) * (edge + 0.22)
        mesh.add_octahedron(builder, "Star", (px, height + 0.24, pz), 0.15, 0.28)


def forge_colonnade_pier(builder, cx, cz, edge, angle, height, big):
    add_tangent_box(builder, "DarkStone", cx, cz, edge + 0.14, angle, 0.58, 0.62, 0.46, 0.31)
    add_tangent_box(builder, "StoneLight", cx, cz, edge + 0.14, angle, 0.44, height + 0.42, 0.38,
                    (height + 0.42) * 0.5 + 0.25)
    add_tangent_box(builder, "Brass", cx, cz, edge + 0.12, angle, 0.58, 0.16, 0.48, height + 0.44)
    add_tangent_box(builder, "Brass", cx, cz, edge + 0.12, angle, 0.34, 0.12, 0.42, height + 0.58)
    px = cx + math.cos(angle) * (edge + 0.12)
    pz = cz + math.sin(angle) * (edge + 0.12)
    mesh.add_octahedron(builder, "Flame", (px, height + 0.36, pz), 0.17 if big else 0.14, 0.34 if big else 0.28)


def build_colonnade_circle(builder, index, area, layout, rng, lights, info, base_y, height, big):
    circle = circle_of(area)
    if circle is None:
        add_ground_polygon(builder, area["polygon_xz"], info, 0.0)
        return
    cx, cz, radius, edge = circle
    add_ground_polygon(builder, area["polygon_xz"], info, 0.0)
    mesh.add_loft(builder, "DeepStone", [
        (cx, base_y, cz, edge - 0.06, edge - 0.06), (cx, -0.04, cz, edge - 0.06, edge - 0.06)], CIRCLE_SIDES)
    kit.add_band(builder, "DarkStone", cx, cz, edge - 0.02, -0.76, thickness=0.16, height=0.34, sides=CIRCLE_SIDES)
    kit.add_band(builder, "Brass", cx, cz, edge + 0.05, -0.48, thickness=0.08, height=0.10, sides=CIRCLE_SIDES)
    module_len = 4.5 if big else 3.7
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
            mid = a0 + step * 0.5
            width = 2.0 * (edge + 0.26) * math.sin(step * 0.5) + 0.05
            forge_colonnade_bay(builder, cx, cz, edge, mid, width, height, bay_counter, big, rng, lights)
            bay_counter += 1
        forge_colonnade_pier(builder, cx, cz, edge, math.radians(end_deg), height, big)


# ---------------------------------------------------------------------------
# Corridors: causeways, rail-sided bridges, piers
# ---------------------------------------------------------------------------

def corridor_piers(builder, layout, points, base_y):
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
                (px, base_y, pz, 0.92, 0.92), (px, -0.62, pz, 0.76, 0.76)], 8, 0.39)
            kit.add_band(builder, "Brass", px, pz, 0.76, -0.92, thickness=0.08, height=0.16, sides=8, phase=0.39)
            mesh.add_loft(builder, "DarkStone", [
                (px, -0.86, pz, 0.96, 0.96), (px, -0.62, pz, 1.04, 1.04), (px, -0.50, pz, 0.82, 0.82)], 8, 0.39)


def build_corridor(builder, index, area, layout, rng, lights, info, floor, base_y, rails=True, deck_y=-0.05):
    points = area["points_xz"]
    width = area["width_m"]
    half = width * 0.5
    y = corridor_y(index)
    add_ground_corridor(builder, points, width, y, info)
    for seg in range(len(points) - 1):
        x1, z1 = points[seg]
        x2, z2 = points[seg + 1]
        dx, dz = x2 - x1, z2 - z1
        length = math.hypot(dx, dz)
        if length < 1e-4:
            continue
        yaw = -math.atan2(dz, dx)
        mx, mz = (x1 + x2) * 0.5, (z1 + z2) * 0.5
        mesh.add_box(builder, "DeepStone", (mx, -0.35, mz), (length + 0.14, 0.64, width * 0.94), yaw)
        mesh.add_box(builder, "DarkStone", (mx, deck_y, mz), (length + 0.10, 0.14, width + 0.02), yaw)
        mesh.add_box(builder, "Brass", (mx, -0.44, mz), (length + 0.04, 0.10, width * 0.96), yaw)
    corridor_piers(builder, layout, points, base_y)
    if not rails:
        return
    style = RIM_STYLES[floor]
    for seg in range(len(points) - 1):
        ax, az = points[seg]
        bx, bz = points[seg + 1]
        dx, dz = bx - ax, bz - az
        length = math.hypot(dx, dz)
        if length < 1e-4:
            continue
        ux, uz = dx / length, dz / length
        nx, nz = -uz, ux
        pieces = max(1, round(length / 2.8))
        for side in (-1, 1):
            for piece in range(pieces):
                t0, t1 = piece / pieces, (piece + 1) / pieces
                tm = (t0 + t1) * 0.5
                off = half + RAIL_OFFSET
                mx = ax + dx * tm + nx * side * off
                mz = az + dz * tm + nz * side * off
                if other_covers(layout, index, mx, mz, margin=0.03, polygons=True, corridors=True):
                    continue
                sx, sz = ax + dx * t0 + nx * side * off, az + dz * t0 + nz * side * off
                ex, ez = ax + dx * t1 + nx * side * off, az + dz * t1 + nz * side * off
                add_segment_box(builder, "DarkStone", sx, sz, ex, ez, 0.38, 0.22, 0.44)
                add_segment_box(builder, "Brass", sx, sz, ex, ez, 0.12, 0.49, 0.07)
                if (piece % 2 != 0 and pieces > 2) or other_covers(layout, index, sx, sz, margin=0.03,
                                                                    polygons=True, corridors=True):
                    continue
                mesh.add_loft(builder, "StoneLight", [
                    (sx, 0.0, sz, 0.22, 0.22), (sx, 0.74, sz, 0.15, 0.15)], 6, 0.52)
                mesh.add_box(builder, "Brass", (sx, 0.82, sz), (0.38, 0.10, 0.38), tangent_yaw(math.atan2(uz, ux)))
                kit.add_flame_cluster(builder, sx, 0.88, sz, style.get("flame_scale", 0.95) * 0.82)
                lights.append((sx, sz, style.get("rail_light", 0.6)))
        for side in (-1, 1):
            for piece in range(pieces):
                t0, t1 = piece / pieces, (piece + 1) / pieces
                gx0, gz0 = ax + dx * t0 + nx * side * (half - 0.72), az + dz * t0 + nz * side * (half - 0.72)
                gx1, gz1 = ax + dx * t1 + nx * side * (half - 0.72), az + dz * t1 + nz * side * (half - 0.72)
                gm_x, gm_z = (gx0 + gx1) * 0.5, (gz0 + gz1) * 0.5
                if not any_polygon_covers(layout, gm_x, gm_z):
                    add_segment_box(builder, "Brass", gx0, gz0, gx1, gz1, 0.10, 0.034, 0.014)


# ---------------------------------------------------------------------------
# Flat inlays: gear dials, compass seals, chevrons
# ---------------------------------------------------------------------------

def add_ring_line(builder, cx, cz, radius, width=0.14, material="Brass", y=0.03):
    if radius <= width:
        return
    sides = max(24, min(96, int(radius * 4)))
    kit.add_flat_ring(builder, material, cx, cz, radius - width * 0.5, radius + width * 0.5, y, sides)


def add_disc_flat(builder, material, cx, cz, radius, y=0.03, sides=24):
    kit.add_flat_disc(builder, material, cx, cz, radius, y, sides)


def add_ray(builder, cx, cz, angle, start, end, width=0.12, material="Brass", y=0.03):
    if end <= start:
        return
    x1, z1 = cx + math.cos(angle) * start, cz + math.sin(angle) * start
    x2, z2 = cx + math.cos(angle) * end, cz + math.sin(angle) * end
    add_segment_box(builder, material, x1, z1, x2, z2, width, y, 0.018)


def add_tick_ring(builder, cx, cz, inner, outer, count, width=0.10, material="Brass", y=0.03, start=0.0):
    for index in range(count):
        add_ray(builder, cx, cz, start + math.tau * index / count, inner, outer, width, material, y)


def add_gear_teeth(builder, cx, cz, radius, count, tooth_len, tooth_w, material="Brass", y=0.032, start=0.0):
    for index in range(count):
        angle = start + math.tau * index / count
        px, pz = cx + math.cos(angle) * radius, cz + math.sin(angle) * radius
        mesh.add_box(builder, material, (px, y, pz), (tooth_len, 0.022, tooth_w), -angle)


def add_arc_line(builder, cx, cz, radius, start_deg, end_deg, width=0.16, material="Brass",
                 y=0.031, step_deg=2.0):
    prev = None
    angle = start_deg
    while angle <= end_deg + 1e-6:
        rad = math.radians(angle)
        cur = (cx + math.cos(rad) * radius, cz + math.sin(rad) * radius)
        if prev is not None:
            add_segment_box(builder, material, prev[0], prev[1], cur[0], cur[1], width, y, 0.018)
        prev = cur
        angle += step_deg


def add_chevron(builder, cx, cz, y, half_width, depth, width=0.24, material="Brass", point=-1.0):
    apex = (cx, cz)
    left = (cx - half_width, cz - point * depth)
    right = (cx + half_width, cz - point * depth)
    add_segment_box(builder, material, left[0], left[1], apex[0], apex[1], width, y, 0.02)
    add_segment_box(builder, material, apex[0], apex[1], right[0], right[1], width, y, 0.02)


def seal_gear_dial(builder, cx, cz, radius, y=0.03, teeth=16, spokes=8):
    add_ring_line(builder, cx, cz, radius * 0.99, max(0.16, radius * 0.03), y=y)
    add_ring_line(builder, cx, cz, radius * 0.86, 0.10, y=y + 0.003)
    add_ring_line(builder, cx, cz, radius * 0.62, 0.12, y=y + 0.002)
    add_ring_line(builder, cx, cz, radius * 0.30, 0.10, "Ember", y=y + 0.004)
    add_gear_teeth(builder, cx, cz, radius * 1.04, teeth, max(0.30, radius * 0.085),
                   max(0.22, radius * 0.055), y=y + 0.004)
    for index in range(spokes):
        angle = index * math.tau / spokes
        add_ray(builder, cx, cz, angle, radius * 0.31, radius * 0.60, max(0.10, radius * 0.028), y=y + 0.005)
        add_ray(builder, cx, cz, angle + math.tau / (spokes * 2), radius * 0.64, radius * 0.84, 0.07, y=y + 0.005)
    add_tick_ring(builder, cx, cz, radius * 0.88, radius * 0.97, teeth * 2, 0.055, y=y + 0.006)
    kit.add_crescent_flat(builder, "Brass", cx, y + 0.010, cz, radius * 0.40, 0.0,
                          max(0.15, radius * 0.045), 0.026, 3.4, 14, 0.75)
    add_disc_flat(builder, "Ember", cx, cz, radius * 0.065, y + 0.022, 12)


def seal_ring_compass(builder, cx, cz, radius, y=0.03, ticks=12):
    add_ring_line(builder, cx, cz, radius, 0.16, y=y)
    add_ring_line(builder, cx, cz, radius * 0.86, 0.08, y=y + 0.004)
    add_ring_line(builder, cx, cz, radius * 0.52, 0.07, y=y + 0.002)
    add_tick_ring(builder, cx, cz, radius * 0.86, radius * 0.96, ticks, 0.08, y=y + 0.005)
    add_gear_teeth(builder, cx, cz, radius * 0.56, ticks // 2, radius * 0.14, 0.11, y=y + 0.005)
    for index in range(ticks // 2):
        angle = index * math.tau / max(1, ticks // 2)
        add_ray(builder, cx, cz, angle, radius * 0.10, radius * 0.48, 0.07, y=y + 0.004)
    add_disc_flat(builder, "Brass", cx, cz, radius * 0.13, y + 0.010, 12)
    add_disc_flat(builder, "Ember", cx, cz, radius * 0.055, y + 0.020, 10)


def seal_wheel_dial(builder, cx, cz, radius, y=0.03, teeth=24):
    add_ring_line(builder, cx, cz, radius * 0.99, max(0.20, radius * 0.028), y=y)
    add_ring_line(builder, cx, cz, radius * 0.90, 0.10, y=y + 0.003)
    add_ring_line(builder, cx, cz, radius * 0.74, 0.10, y=y + 0.002)
    add_ring_line(builder, cx, cz, radius * 0.44, 0.12, y=y + 0.002)
    add_ring_line(builder, cx, cz, radius * 0.32, 0.10, "Ember", y=y + 0.004)
    add_gear_teeth(builder, cx, cz, radius * 1.035, teeth, max(0.32, radius * 0.075),
                   max(0.24, radius * 0.045), y=y + 0.004)
    for index in range(6):
        angle = index * math.tau / 6 + math.pi / 6
        add_ray(builder, cx, cz, angle, radius * 0.32, radius * 0.72, max(0.14, radius * 0.022), y=y + 0.005)
        add_ray(builder, cx, cz, angle + math.pi / 6, radius * 0.44, radius * 0.72, 0.08, y=y + 0.005)
    add_tick_ring(builder, cx, cz, radius * 0.91, radius * 0.98, teeth, 0.06, y=y + 0.006)
    kit.add_crescent_flat(builder, "Brass", cx, y + 0.010, cz, radius * 0.34, 0.0,
                          max(0.16, radius * 0.04), 0.026, 3.4, 14, 0.75)
    add_disc_flat(builder, "Ember", cx, cz, radius * 0.055, y + 0.022, 12)


# ---------------------------------------------------------------------------
# Standing forge pieces: wheels, chains, daises
# ---------------------------------------------------------------------------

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


def add_cogwheel(builder, center, u_axis, radius, thickness=0.24, teeth=14, rim="DarkStone",
                 tooth="Brass", spoke="StoneLight", spokes=8, segments=22, hub="Brass"):
    """Standing cogwheel whose plane is spanned by u_axis (horizontal) and world up."""
    cx, cy, cz = center
    ul = math.hypot(u_axis[0], u_axis[1]) or 1.0
    ux, uz = u_axis[0] / ul, u_axis[1] / ul
    w = (-uz, 0.0, ux)
    inner = radius * 0.80
    ring_mid = (radius + inner) * 0.5
    half_radial = (radius - inner) * 0.5
    step = math.tau / segments
    for index in range(segments):
        angle = (index + 0.5) * step
        c, s = math.cos(angle), math.sin(angle)
        radial = (ux * c, s, uz * c)
        tangent = (-ux * s, c, -uz * s)
        pos = (cx + radial[0] * ring_mid, cy + radial[1] * ring_mid, cz + radial[2] * ring_mid)
        kit.add_oriented_box(builder, rim, pos, ring_mid * step * 0.54, half_radial, thickness * 0.5,
                             tangent, radial, w)
    tooth_h = radius * 0.16
    for index in range(teeth):
        angle = math.tau * (index + 0.5) / teeth
        c, s = math.cos(angle), math.sin(angle)
        radial = (ux * c, s, uz * c)
        tangent = (-ux * s, c, -uz * s)
        r_t = radius + tooth_h * 0.5
        pos = (cx + radial[0] * r_t, cy + radial[1] * r_t, cz + radial[2] * r_t)
        kit.add_oriented_box(builder, tooth, pos, math.pi * radius / teeth * 0.34, tooth_h * 0.5,
                             thickness * 0.42, tangent, radial, w)
    hub_r = radius * 0.27
    hub_segments = 12
    for index in range(hub_segments):
        angle = (index + 0.5) * math.tau / hub_segments
        c, s = math.cos(angle), math.sin(angle)
        radial = (ux * c, s, uz * c)
        tangent = (-ux * s, c, -uz * s)
        pos = (cx + radial[0] * hub_r * 0.80, cy + radial[1] * hub_r * 0.80, cz + radial[2] * hub_r * 0.80)
        kit.add_oriented_box(builder, hub, pos, hub_r * 0.28, hub_r * 0.20, thickness * 0.62, tangent, radial, w)
    for index in range(spokes):
        angle = index * math.tau / spokes
        c, s = math.cos(angle), math.sin(angle)
        radial = (ux * c, s, uz * c)
        tangent = (-ux * s, c, -uz * s)
        r0, r1 = hub_r * 0.94, inner * 0.99
        mr = (r0 + r1) * 0.5
        pos = (cx + radial[0] * mr, cy + radial[1] * mr, cz + radial[2] * mr)
        kit.add_oriented_box(builder, spoke, pos, (r1 - r0) * 0.5, radius * 0.065, thickness * 0.34,
                             radial, tangent, w)
    mesh.add_octahedron(builder, hub, (cx - w[0] * (thickness * 0.5 + 0.08), cy, cz - w[2] * (thickness * 0.5 + 0.08)),
                        hub_r * 0.42, hub_r * 0.42)
    mesh.add_octahedron(builder, hub, (cx + w[0] * (thickness * 0.5 + 0.08), cy, cz + w[2] * (thickness * 0.5 + 0.08)),
                        hub_r * 0.42, hub_r * 0.42)


def add_chain(builder, x, y_top, z, y_bottom, material="Brass", link=0.26, width=0.07):
    y = y_top
    index = 0
    while y > y_bottom + 0.05:
        ny = max(y_bottom, y - link)
        mesh.add_box(builder, material, (x, (y + ny) * 0.5, z),
                     (width * 1.7 if index % 2 == 0 else width, y - ny + 0.03,
                      width if index % 2 == 0 else width * 1.7))
        y = ny
        index += 1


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


def add_dais_braziers(builder, x, z, ring_radius, top_y, count, rng, lights, scale=1.0, start=0.0):
    for index in range(count):
        angle = start + math.tau * index / count
        px, pz = x + math.cos(angle) * ring_radius, z + math.sin(angle) * ring_radius
        mesh.add_loft(builder, "Brass", [
            (px, top_y, pz, 0.16 * scale, 0.16 * scale),
            (px, top_y + 0.26 * scale, pz, 0.10 * scale, 0.10 * scale),
            (px, top_y + 0.52 * scale, pz, 0.30 * scale, 0.30 * scale),
            (px, top_y + 0.62 * scale, pz, 0.26 * scale, 0.26 * scale)], 8, 0.39)
        kit.add_flame_cluster(builder, px, top_y + 0.60 * scale, pz, 1.0 * scale)
        if index % 2 == 0:
            lights.append((px, pz, 0.6))


def add_flame_bowl(builder, px, py, pz, scale=1.0, post=0.52):
    mesh.add_loft(builder, "DarkStone", [
        (px, py, pz, 0.30 * scale, 0.30 * scale), (px, py + 0.12 * scale, pz, 0.24 * scale, 0.24 * scale),
        (px, py + 0.16 * scale, pz, 0.14 * scale, 0.14 * scale),
        (px, py + post * scale, pz, 0.11 * scale, 0.11 * scale),
        (px, py + (post + 0.06) * scale, pz, 0.22 * scale, 0.22 * scale)], 8, 0.4)
    kit.add_band(builder, "Brass", px, pz, 0.13 * scale, py + post * scale - 0.1 * scale, 0.045 * scale,
                 0.09 * scale, 8, 0.4)
    mesh.add_loft(builder, "Brass", [
        (px, py + (post + 0.04) * scale, pz, 0.20 * scale, 0.20 * scale),
        (px, py + (post + 0.24) * scale, pz, 0.34 * scale, 0.34 * scale),
        (px, py + (post + 0.32) * scale, pz, 0.30 * scale, 0.30 * scale)], 8, 0.4)
    mesh.add_loft(builder, "Ember", [
        (px, py + (post + 0.27) * scale, pz, 0.26 * scale, 0.26 * scale),
        (px, py + (post + 0.34) * scale, pz, 0.18 * scale, 0.18 * scale)], 8, 0.0)
    kit.add_flame_cluster(builder, px, py + (post + 0.30) * scale, pz, scale)


# ---------------------------------------------------------------------------
# Architectural and landmark structures
# ---------------------------------------------------------------------------

def build_forge_column(builder, block, rng, lights, grand=False):
    x, z = block["center_xz"]
    r = max(block["radius_m"], 0.55)
    height = max(block["height_m"], 3.4)
    mesh.add_loft(builder, "DarkStone", [
        (x, 0.0, z, r * 1.02, r * 1.02), (x, 0.34, z, r * 1.02, r * 1.02),
        (x, 0.42, z, r * 0.84, r * 0.84), (x, 0.66, z, r * 0.84, r * 0.84)], 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, r * 0.82, 0.62, 0.045, 0.11, 8, math.pi / 8)
    shaft_top = height * 0.78
    mesh.add_loft(builder, "Stone", [
        (x, 0.66, z, r * 0.64, r * 0.64), (x, shaft_top, z, r * 0.50, r * 0.50)], 8, math.pi / 8)
    for index in range(4):
        angle = math.pi * 0.25 + index * math.pi * 0.5
        px, pz = x + math.cos(angle) * r * 0.58, z + math.sin(angle) * r * 0.58
        mesh.add_box(builder, "Brass", (px, (0.78 + shaft_top) * 0.5, pz),
                     (0.07 * r + 0.04, shaft_top - 0.9, 0.05 * r + 0.03), -angle)
    kit.add_band(builder, "Ember", x, z, r * 0.50, height * 0.50, 0.03, 0.16, 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, r * 0.50, shaft_top - 0.07, 0.06, 0.14, 8, math.pi / 8)
    mesh.add_loft(builder, "DarkStone", [
        (x, shaft_top, z, r * 0.50, r * 0.50), (x, height * 0.87, z, r * 0.78, r * 0.78),
        (x, height * 0.94, z, r * 0.64, r * 0.64)], 8, math.pi / 8)
    add_gear_teeth(builder, x, z, r * 0.76, 8, r * 0.22, r * 0.2, "DarkStone", height * 0.87)
    mesh.add_loft(builder, "Brass", [
        (x, height * 0.92, z, r * 0.36, r * 0.36), (x, height * 0.98, z, r * 0.76, r * 0.76),
        (x, height * 1.03, z, r * 0.70, r * 0.70)], 10, 0.31)
    mesh.add_octahedron(builder, "Ember", (x, height * 1.02, z), r * 0.56, 0.16)
    kit.add_flame_cluster(builder, x, height * 1.02, z, 1.55 if grand else 1.3)
    lights.append((x, z, 1.0))


def build_mine_derrick(builder, x, z, radius, height, rng, lights, grand=False):
    base = 0.30
    mesh.add_loft(builder, "DarkStone", [
        (x, 0.0, z, radius, radius), (x, base, z, radius, radius)], 12, 0.26)
    mesh.add_loft(builder, "StoneLight", [
        (x, base, z, radius * 0.97, radius * 0.97), (x, base + 0.08, z, radius * 0.97, radius * 0.97)], 12, 0.26)
    kit.add_band(builder, "Brass", x, z, radius * 0.96, base + 0.05, 0.05, 0.1, 12, 0.26)
    # Shaft mouth: dark well ringed by a glowing ember seam.
    kit.add_flat_ring(builder, "Ember", x, z, radius * 0.46, radius * 0.58, base + 0.09, 20)
    kit.add_flat_disc(builder, "DeepStone", x, z, radius * 0.46, base + 0.085, 20)
    kit.add_flat_disc(builder, "Ember", x, z, radius * 0.27, base + 0.10, 16)
    kit.add_flat_disc(builder, "Lava", x, z, radius * 0.18, base + 0.105, 12)
    top_y = height * 0.84
    spread = radius * 0.62
    narrow = radius * 0.22
    for sx in (-1, 1):
        for sz in (-1, 1):
            p0 = (x + sx * spread, base, z + sz * spread)
            p1 = (x + sx * narrow, top_y, z + sz * narrow)
            add_beam(builder, "Wood", p0, p1, 0.50, 0.46)
            mesh.add_box(builder, "DarkStone", (x + sx * spread, base + 0.16, z + sz * spread), (0.76, 0.36, 0.76))
            mesh.add_box(builder, "Brass", (x + sx * spread, base + 0.37, z + sz * spread), (0.82, 0.07, 0.82))
    for frac in (0.36, 0.64):
        half = spread + (narrow - spread) * frac
        y = base + (top_y - base) * frac
        for sz in (-1, 1):
            add_beam(builder, "Wood", (x - half, y, z + sz * half), (x + half, y, z + sz * half), 0.34, 0.28)
            add_beam(builder, "Brass", (x - half, y + 0.19, z + sz * half), (x + half, y + 0.19, z + sz * half), 0.1, 0.08)
        for sx in (-1, 1):
            add_beam(builder, "Wood", (x + sx * half, y, z - half), (x + sx * half, y, z + half), 0.34, 0.28)
    for frac in (0.08, 0.40):
        half0 = spread + (narrow - spread) * frac
        y0 = base + (top_y - base) * frac
        frac1 = frac + 0.26
        half1 = spread + (narrow - spread) * frac1
        y1 = base + (top_y - base) * frac1
        add_beam(builder, "Wood", (x - half0, y0, z + half0), (x + half1, y1, z + half1), 0.22, 0.18)
        add_beam(builder, "Wood", (x + half0, y0, z + half0), (x - half1, y1, z + half1), 0.22, 0.18)
    mesh.add_loft(builder, "DarkStone", [
        (x, top_y, z, narrow + 0.44, narrow + 0.44), (x, top_y + 0.26, z, narrow + 0.50, narrow + 0.50),
        (x, top_y + 0.34, z, narrow + 0.30, narrow + 0.30)], 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, narrow + 0.45, top_y + 0.2, 0.05, 0.1, 8, math.pi / 8)
    roof_y = top_y + 0.34
    mesh.add_loft(builder, "Roof", [
        (x, roof_y, z, narrow + 0.64, narrow + 0.64), (x, roof_y + height * 0.13, z, 0.16, 0.16)], 4, math.pi / 4)
    mesh.add_octahedron(builder, "Brass", (x, roof_y + height * 0.13 + 0.16, z), 0.16, 0.34)
    gear_r = max(0.95, radius * 0.36)
    gear_y = top_y - 0.95
    gear_z = z + narrow + 0.44
    mesh.add_box(builder, "DarkStone", (x, gear_y, gear_z - 0.25), (0.42, gear_r * 1.9, 0.5))
    add_cogwheel(builder, (x, gear_y, gear_z), (1.0, 0.0), gear_r, thickness=0.26, teeth=12,
                 rim="DarkStone", tooth="Brass", spoke="StoneLight", spokes=6, segments=18)
    mesh.add_box(builder, "Brass", (x, gear_y, z + narrow + 0.05), (0.18, 0.18, 1.1))
    bucket_y = max(1.05, height * 0.24)
    add_chain(builder, x, gear_y - 0.15, z, bucket_y + 0.95, link=0.24)
    mesh.add_loft(builder, "DarkStone", [
        (x, bucket_y, z, 0.32, 0.32), (x, bucket_y + 0.34, z, 0.50, 0.50),
        (x, bucket_y + 0.82, z, 0.56, 0.56)], 10, 0.31)
    kit.add_band(builder, "Brass", x, z, 0.56, bucket_y + 0.74, 0.06, 0.12, 10, 0.31)
    kit.add_band(builder, "Brass", x, z, 0.43, bucket_y + 0.30, 0.05, 0.1, 10, 0.31)
    kit.add_flat_disc(builder, "Ember", x, z, 0.50, bucket_y + 0.86, 12)
    for k in range(4):
        a = k * math.tau / 4 + 0.4
        mesh.add_octahedron(builder, "Ember", (x + math.cos(a) * 0.26, bucket_y + 0.92, z + math.sin(a) * 0.26),
                            0.16, 0.2)
    kit.add_flame_cluster(builder, x, bucket_y + 0.86, z, 0.85)
    for lx in (-radius * 0.5, radius * 0.5):
        kit.add_hanging_banner(builder, x + lx, base + 1.95, z + radius * 0.60, 0.62, 1.32, 0.0)
    kit.add_lantern_head(builder, x - radius * 0.52, base + 2.0, z - radius * 0.50, 1.15)
    kit.add_lantern_head(builder, x + radius * 0.52, base + 2.0, z - radius * 0.50, 1.15)
    kit.add_crate(builder, x + radius * 0.80, z - radius * 0.22, 0.6, 0.5, y=base + 0.05, yaw=0.35)
    kit.add_barrel(builder, x - radius * 0.82, z - radius * 0.15, 0.28, 0.70)
    if grand:
        kit.add_pennant(builder, x + narrow + 0.12, roof_y + 0.2, z, 1.2, 0.0, "Cloth", 0.72)
    lights.append((x, z, 1.3 if grand else 1.05))


def build_furnace_tower(builder, x, z, radius, height, rng, lights, approach):
    base = 0.26
    yaw = math.atan2(approach[0] - x, approach[1] - z)
    mesh.add_loft(builder, "DarkStone", [(x, 0.0, z, radius, radius), (x, base, z, radius, radius)], 10, 0.1)
    kit.add_band(builder, "Brass", x, z, radius * 0.98, base - 0.09, 0.06, 0.1, 10, 0.1)
    body_h = height * 0.66
    mesh.add_loft(builder, "DarkStone", [
        (x, base, z, radius * 0.80, radius * 0.80), (x, base + body_h * 0.42, z, radius * 0.74, radius * 0.74),
        (x, base + body_h * 0.78, z, radius * 0.56, radius * 0.56),
        (x, base + body_h, z, radius * 0.40, radius * 0.40)], 10, 0.1)
    kit.add_band(builder, "Stone", x, z, radius * 0.70, base + body_h * 0.44, 0.08, 0.46, 10, 0.1)
    kit.add_band(builder, "Brass", x, z, radius * 0.755, base + body_h * 0.42, 0.05, 0.14, 10, 0.1)
    mouth_y = base + radius * 0.48
    mouth_r = radius * 0.69
    for index in range(4):
        angle = yaw + index * math.pi * 0.5
        if index == 0:
            add_tangent_box(builder, "DeepStone", x, z, mouth_r + 0.02, angle, radius * 0.56, 1.0, 0.06, mouth_y)
            add_tangent_box(builder, "Ember", x, z, mouth_r + 0.065, angle, radius * 0.40, 0.80, 0.04, mouth_y)
            add_tangent_box(builder, "Flame", x, z, mouth_r + 0.09, angle, radius * 0.18, 0.60, 0.035, mouth_y - 0.04)
            add_tangent_box(builder, "Brass", x, z, mouth_r + 0.075, angle, radius * 0.48, 0.08, 0.07, mouth_y + 0.48)
        else:
            add_tangent_box(builder, "Ember", x, z, mouth_r - 0.02, angle, radius * 0.20, 0.46, 0.04, mouth_y + 0.1)
    flue_top = height * 0.96
    for side, (ox, oz, sc) in enumerate(((radius * 0.24, radius * 0.12, 1.55), (-radius * 0.22, -radius * 0.14, 1.15))):
        fx, fz = x + ox, z + oz
        mesh.add_loft(builder, "Stone", [
            (fx, base + body_h * 0.86, fz, radius * 0.21, radius * 0.21),
            (fx, flue_top, fz, radius * 0.15, radius * 0.15)], 8, 0.39)
        kit.add_band(builder, "Brass", fx, fz, radius * 0.155, flue_top - 0.34, 0.04, 0.14, 8, 0.39)
        kit.add_band(builder, "DarkStone", fx, fz, radius * 0.155, flue_top - 0.07, 0.07, 0.2, 8, 0.39)
        kit.add_flame_cluster(builder, fx, flue_top + 0.12, fz, sc)
    # Iron feed pipes and slag chute on the approach side.
    fx, fz = kit.local_point(x, z, yaw, radius * 0.55, radius * 0.62)
    gx, gz = kit.local_point(x, z, yaw, radius * 0.95, radius * 0.12)
    add_beam(builder, "Brass", (x + radius * 0.35, base + 0.5, z + radius * 0.35), (fx, base + 0.5, fz), 0.22)
    mesh.add_box(builder, "DarkStone", (fx, base + 0.42, fz), (0.62, 0.84, 0.62), tangent_yaw(yaw))
    mesh.add_box(builder, "Ember", (fx, base + 0.86, fz), (0.36, 0.06, 0.36), tangent_yaw(yaw))
    mesh.add_box(builder, "DarkStone", (gx, base + 0.24, gz), (0.5, 0.48, 0.5), tangent_yaw(yaw))
    for side in (-1, 1):
        bx, bz = kit.local_point(x, z, yaw, side * radius * 0.56, radius * 0.82)
        add_flame_bowl(builder, bx, base + 0.04, bz, 0.82, 0.5)
    bx, bz = kit.local_point(x, z, yaw, -radius * 0.86, radius * 0.2)
    kit.add_crate(builder, bx, bz, 0.56, 0.46, y=base + 0.04, yaw=0.4)
    lights.append((x, z, 1.35))
    lx, lz = kit.local_point(x, z, yaw, 0.0, radius * 1.05)
    lights.append((lx, lz, 0.9))


def build_arch_furnace(builder, x, z, radius, height, rng, lights, approach):
    yaw = math.atan2(approach[0] - x, approach[1] - z)

    def loc(lx, ly, lz):
        px, pz = kit.local_point(x, z, yaw, lx, lz)
        return px, ly, pz

    # Stepped plinth.
    px, _, pz = loc(0.0, 0.0, 0.2)
    mesh.add_box(builder, "DarkStone", (px, 0.14, pz), (6.1, 0.28, 4.0), yaw)
    mesh.add_box(builder, "Stone", (px, 0.40, pz), (5.6, 0.24, 3.5), yaw)
    # Main furnace face and side piers.
    px, _, pz = loc(0.0, 0.0, -0.55)
    mesh.add_box(builder, "Stone", (px, 2.75, pz), (5.0, 4.5, 1.3), yaw)
    for side in (-1, 1):
        px, _, pz = loc(side * 2.15, 0.0, 0.12)
        mesh.add_box(builder, "DarkStone", (px, 2.95, pz), (0.74, 4.9, 0.62), yaw)
        mesh.add_box(builder, "Brass", (px, 5.32, pz), (0.84, 0.14, 0.72), yaw)
        px, _, pz = loc(side * 2.15, 0.0, 0.2)
        mesh.add_box(builder, "StoneLight", (px, 0.62, pz), (0.9, 0.4, 0.82), yaw)
    px, _, pz = loc(0.0, 0.0, -0.42)
    mesh.add_box(builder, "StoneLight", (px, 5.06, pz), (5.7, 0.34, 1.62), yaw)
    mesh.add_box(builder, "Brass", (px, 5.27, pz), (5.8, 0.12, 1.72), yaw)
    # Glowing furnace mouth: deep recess, ember wall, flame core, pointed arch lintel.
    px, _, pz = loc(0.0, 0.0, 0.14)
    mesh.add_box(builder, "DeepStone", (px, 2.18, pz), (2.5, 3.0, 0.1), yaw)
    px, _, pz = loc(0.0, 0.0, 0.20)
    mesh.add_box(builder, "Ember", (px, 2.02, pz), (1.9, 2.4, 0.07), yaw)
    px, _, pz = loc(0.0, 0.0, 0.25)
    mesh.add_box(builder, "Flame", (px, 1.55, pz), (1.0, 1.35, 0.06), yaw)
    ax, az = kit.local_point(x, z, yaw, 0.0, 0.36)
    kit.add_pointed_arch(builder, "StoneLight", "Brass", ax, 3.68, az, 1.34, 0.92, block=0.44, depth=0.56,
                         yaw=yaw, gem="Star")
    for side in (-1, 1):
        ax, az = kit.local_point(x, z, yaw, side * 1.32, 0.26)
        mesh.add_box(builder, "Brass", (ax, 1.55, az), (0.14, 2.2, 0.1), yaw)
    # Hood, twin stacks and central plume.
    px, _, pz = loc(0.0, 0.0, -0.45)
    mesh.add_loft(builder, "DarkStone", [
        (px, 4.9, pz, 2.55, 1.05), (px, 5.85, pz, 1.95, 0.78), (px, 6.25, pz, 1.15, 0.5)], 4, math.pi / 4)
    for side, sc in ((-1, 1.5), (1, 1.2)):
        px, _, pz = loc(side * 1.32, 0.0, -0.7)
        mesh.add_loft(builder, "Stone", [
            (px, 5.55, pz, 0.46, 0.46), (px, height * 0.94, pz, 0.34, 0.34)], 8, 0.39)
        kit.add_band(builder, "Brass", px, pz, 0.36, height * 0.94 - 0.34, 0.05, 0.14, 8, 0.39)
        kit.add_band(builder, "DarkStone", px, pz, 0.36, height * 0.94 - 0.08, 0.08, 0.22, 8, 0.39)
        kit.add_flame_cluster(builder, px, height * 0.94 + 0.14, pz, sc)
    px, _, pz = loc(0.0, 0.0, -0.45)
    kit.add_flame_cluster(builder, px, 6.22, pz, 1.15)
    # Lava spout: sloped chute pouring into a floor basin.
    px, _, pz = loc(0.0, 1.02, 0.86)
    mesh.add_box(builder, "DeepStone", (px, 1.0, pz), (1.2, 0.16, 1.15), yaw)
    mesh.add_box(builder, "Ember", (px, 1.09, pz), (0.86, 0.06, 1.1), yaw)
    px, _, pz = loc(0.0, 0.0, 1.05)
    mesh.add_box(builder, "Ember", (px, 0.04, pz), (0.9, 0.05, 1.3), yaw)
    mesh.add_box(builder, "Flame", (px, 0.075, pz), (0.38, 0.04, 1.2), yaw)
    for side in (-1, 1):
        px, _, pz = loc(side * 0.62, 0.0, 1.05)
        mesh.add_box(builder, "Brass", (px, 0.1, pz), (0.14, 0.18, 1.3), yaw)
    px, _, pz = loc(0.0, 0.0, 2.15)
    kit.add_ring_wall(builder, "DarkStone", px, pz, 0.98, 0.72, 0.0, 0.34, 16)
    kit.add_band(builder, "Brass", px, pz, 0.98, 0.28, 0.05, 0.1, 16)
    kit.add_flat_disc(builder, "Ember", px, pz, 0.74, 0.26, 16)
    kit.add_flat_disc(builder, "Flame", px, pz, 0.42, 0.30, 12)
    # Banners and flanking braziers.
    for side in (-1, 1):
        px, _, pz = loc(side * 2.15, 0.0, 0.5)
        kit.add_hanging_banner(builder, px, 4.82, pz, 0.66, 1.75, yaw)
        bx, bz = kit.local_point(x, z, yaw, side * 1.85, 1.42)
        add_flame_bowl(builder, bx, 0.40, bz, 0.95, 0.55)
    lx, lz = kit.local_point(x, z, yaw, 0.0, 1.2)
    lights.append((lx, lz, 1.6))
    lx, lz = kit.local_point(x, z, yaw, 0.0, 2.3)
    lights.append((lx, lz, 0.95))


def build_slag_pit(builder, x, z, radius, rng, lights):
    add_irregular_patch(builder, "Lava", x, z, radius * 0.86, radius * 0.74, 0.035, rng, 16)
    add_irregular_patch(builder, "Ember", x, z, radius * 0.52, radius * 0.42, 0.045, rng, 12)
    add_irregular_patch(builder, "Flame", x + radius * 0.1, z - radius * 0.08, radius * 0.2, radius * 0.16, 0.055, rng, 9)
    add_irregular_patch(builder, "Flame", x - radius * 0.28, z + radius * 0.18, radius * 0.13, radius * 0.1, 0.055, rng, 8)
    for index in range(10):
        angle = math.radians(150 + index * 24)
        rr = radius * rng.uniform(0.88, 1.02)
        rx, rz = x + math.cos(angle) * rr, z + math.sin(angle) * rr
        height = rng.uniform(0.45, 1.0) * (1.15 if index % 3 == 0 else 0.85)
        size = rng.uniform(0.38, 0.62)
        mesh.add_loft(builder, "Rock", [
            (rx, 0.0, rz, size, size * 0.86),
            (rx + rng.uniform(-0.1, 0.1), height * 0.62, rz + rng.uniform(-0.1, 0.1), size * 0.62, size * 0.55),
            (rx + rng.uniform(-0.16, 0.16), height, rz + rng.uniform(-0.16, 0.16), size * 0.16, size * 0.14)],
            6, rng.uniform(0.0, 1.0), 0.22, rng)
        if index % 2 == 0:
            mesh.add_box(builder, "Ember", (rx * 0.82 + x * 0.18, 0.12, rz * 0.82 + z * 0.18), (0.34, 0.2, 0.28),
                         angle)
    for angle_deg in (165, 195, 345, 15):
        angle = math.radians(angle_deg)
        px, pz = x + math.cos(angle) * radius * 0.7, z + math.sin(angle) * radius * 0.7
        mesh.add_loft(builder, "DarkStone", [(px, 0.0, pz, 0.2, 0.2), (px, 0.78, pz, 0.13, 0.13)], 6, 0.52)
        mesh.add_octahedron(builder, "Brass", (px, 0.86, pz), 0.13, 0.2)
        add_chain(builder, px, 0.76, pz, 0.28, link=0.18, width=0.045)
    lights.append((x, z, 1.3))


def add_upright_barrel(builder, x, z, radius, height, y=0.0):
    mesh.add_loft(builder, "Wood", [
        (x, y, z, radius * 0.84, radius * 0.84), (x, y + height * 0.3, z, radius, radius),
        (x, y + height * 0.7, z, radius, radius), (x, y + height, z, radius * 0.82, radius * 0.82)], 8, 0.39)
    for fraction in (0.2, 0.78):
        kit.add_band(builder, "Brass", x, z, radius * 0.94, y + height * fraction - 0.04, 0.035, 0.09, 8, 0.39)


def build_cauldron_crane(builder, x, z, radius, height, rng, lights):
    mx, mz = x - 0.85, z
    base = 0.34
    mesh.add_loft(builder, "DarkStone", [(mx, 0.0, mz, 1.55, 1.55), (mx, base, mz, 1.5, 1.5)], 12, 0.26)
    kit.add_band(builder, "Brass", mx, mz, 1.46, base - 0.09, 0.06, 0.1, 12, 0.26)
    mast_top = height * 0.88
    mesh.add_loft(builder, "Stone", [
        (mx, base, mz, 0.44, 0.44), (mx, base + 0.8, mz, 0.34, 0.34), (mx, mast_top, mz, 0.24, 0.24)], 8, 0.39)
    for frac in (0.24, 0.5, 0.74):
        kit.add_band(builder, "Brass", mx, mz, 0.36 - frac * 0.14, base + (mast_top - base) * frac, 0.05, 0.14, 8, 0.39)
    for angle in (0.6, 2.2, 3.8, 5.4):
        fx, fz = mx + math.cos(angle) * 1.12, mz + math.sin(angle) * 1.12
        add_beam(builder, "DarkStone", (fx, base, fz), (mx + math.cos(angle) * 0.34, base + 1.5, mz + math.sin(angle) * 0.34),
                 0.2, 0.16)
    boom_y = height * 0.76
    tip_x = x + radius + 1.7
    add_beam(builder, "Wood", (mx - 1.15, boom_y - 0.28, mz), (tip_x, boom_y, mz), 0.36, 0.34)
    add_beam(builder, "Brass", (mx - 1.1, boom_y - 0.06, mz), (tip_x, boom_y + 0.2, mz), 0.08, 0.07)
    add_beam(builder, "DarkStone", (mx, mast_top - 0.25, mz), (mx + (tip_x - mx) * 0.55, boom_y + 0.1, mz), 0.22, 0.2)
    mesh.add_box(builder, "DarkStone", (mx - 0.95, boom_y - 0.72, mz), (0.7, 0.62, 0.66))
    mesh.add_box(builder, "Brass", (mx - 0.95, boom_y - 0.38, mz), (0.76, 0.09, 0.72))
    add_cogwheel(builder, (tip_x - 0.1, boom_y + 0.25, mz), (1.0, 0.0), 0.56, thickness=0.30, teeth=10,
                 rim="DarkStone", tooth="Brass", spoke="Brass", spokes=5, segments=16, hub="Brass")
    px = tip_x - 0.1
    pot_y = 1.25
    add_chain(builder, px, boom_y - 0.05, mz, pot_y + 1.32, link=0.25)
    mesh.add_loft(builder, "DarkStone", [
        (px, pot_y, mz, 0.52, 0.52), (px, pot_y + 0.3, mz, 0.88, 0.88),
        (px, pot_y + 0.72, mz, 0.98, 0.98), (px, pot_y + 1.12, mz, 0.84, 0.84),
        (px, pot_y + 1.24, mz, 1.0, 1.0)], 12, 0.26)
    kit.add_band(builder, "Brass", px, mz, 0.95, pot_y + 0.62, 0.06, 0.14, 12, 0.26)
    kit.add_band(builder, "Brass", px, mz, 0.88, pot_y + 1.06, 0.07, 0.16, 12, 0.26)
    kit.add_flat_disc(builder, "Ember", px, mz, 0.86, pot_y + 1.26, 16)
    kit.add_flat_disc(builder, "Flame", px, mz, 0.5, pot_y + 1.30, 12)
    kit.add_flame_cluster(builder, px, pot_y + 1.28, mz, 1.15)
    for angle in (0.5, 2.6, 4.7):
        rx, rz = px + math.cos(angle) * 0.92, mz + math.sin(angle) * 0.92
        add_beam(builder, "Brass", (rx, pot_y + 1.22, rz), (px, pot_y + 1.56, mz), 0.06)
    mesh.add_box(builder, "Ember", (px + 0.9, pot_y + 1.2, mz), (0.3, 0.12, 0.34))
    kit.add_hanging_banner(builder, mx, base + 2.55, mz + 0.42, 0.58, 1.3, 0.0)
    kit.add_lantern_head(builder, mx, mast_top + 0.25, mz, 1.1)
    add_flame_bowl(builder, x - 0.85, base, z + 1.18, 0.85, 0.5)
    add_flame_bowl(builder, x - 0.85, base, z - 1.18, 0.85, 0.5)
    kit.add_crate(builder, x - 1.55, z + 0.62, 0.52, 0.44, y=base, yaw=0.3)
    add_upright_barrel(builder, x - 1.6, z - 0.55, 0.26, 0.64, y=base)
    lights.append((px, mz, 1.25))
    lights.append((mx, mz, 0.7))


def build_vent_stack(builder, x, z, radius, height, rng, lights):
    mesh.add_loft(builder, "DarkStone", [
        (x, 0.0, z, radius * 1.05, radius * 1.05), (x, 0.42, z, radius * 0.98, radius * 0.98)], 10, 0.1)
    mesh.add_loft(builder, "Stone", [
        (x, 0.42, z, radius * 0.78, radius * 0.78), (x, height * 0.62, z, radius * 0.66, radius * 0.66),
        (x, height * 0.94, z, radius * 0.58, radius * 0.58)], 10, 0.1)
    for frac, rr in ((0.40, 0.79), (0.58, 0.69)):
        kit.add_band(builder, "Brass", x, z, radius * rr - 0.02, height * frac, 0.05, 0.14, 10, 0.1)
    mesh.add_loft(builder, "DarkStone", [
        (x, height * 0.92, z, radius * 0.66, radius * 0.66), (x, height * 0.98, z, radius * 0.66, radius * 0.66)], 10, 0.1)
    kit.add_flat_disc(builder, "Ember", x, z, radius * 0.52, height * 0.985, 14)
    kit.add_flat_disc(builder, "Flame", x, z, radius * 0.3, height * 0.995, 12)
    kit.add_flame_cluster(builder, x, height * 0.98, z, 1.35)
    for angle in (0.5, 3.6):
        add_tangent_box(builder, "DeepStone", x, z, radius * 0.73, angle, 0.72, 0.92, 0.1, 1.15)
        add_tangent_box(builder, "Ember", x, z, radius * 0.79, angle, 0.44, 0.62, 0.06, 1.12)
        add_tangent_box(builder, "Brass", x, z, radius * 0.79, angle, 0.62, 0.08, 0.09, 1.64)
    mesh.add_box(builder, "Brass", (x - radius * 0.86, 0.62, z), (0.5, 0.2, 0.2))
    mesh.add_box(builder, "DarkStone", (x - radius * 0.9, 0.36, z), (0.34, 0.5, 0.34))
    lights.append((x, z, 0.95))


def build_ore_pile(builder, x, z, radius, rng, lights):
    rocks = [(-0.45, -0.25, 1.12, 0.62), (0.42, -0.30, 0.90, 0.55), (0.05, 0.42, 1.0, 0.58),
             (-0.50, 0.38, 0.70, 0.45), (0.58, 0.36, 0.62, 0.42)]
    for rx, rz, h, s in rocks:
        px, pz = x + rx * radius, z + rz * radius
        mesh.add_loft(builder, "Rock", [
            (px, 0.0, pz, s, s * 0.85),
            (px + rng.uniform(-0.08, 0.08), h * 0.6, pz + rng.uniform(-0.08, 0.08), s * 0.64, s * 0.56),
            (px + rng.uniform(-0.12, 0.12), h, pz + rng.uniform(-0.12, 0.12), s * 0.2, s * 0.18)],
            6, rng.uniform(0.0, 1.0), 0.24, rng)
    for k in range(5):
        a = k * 1.31 + 0.3
        rr = rng.uniform(0.25, 0.8) * radius
        mesh.add_octahedron(builder, "Ember", (x + math.cos(a) * rr, rng.uniform(0.25, 0.95), z + math.sin(a) * rr),
                            rng.uniform(0.1, 0.16), rng.uniform(0.16, 0.24))
    kit.add_crate(builder, x + radius * 0.82, z - radius * 0.48, 0.5, 0.44, yaw=0.4)
    add_upright_barrel(builder, x - radius * 0.72, z - radius * 0.62, 0.27, 0.66)
    kit.add_lantern_head(builder, x + radius * 0.2, 1.15, z - radius * 0.66, 0.95)
    mesh.add_box(builder, "DarkStone", (x + radius * 0.2, 0.55, z - radius * 0.66), (0.1, 1.1, 0.1))
    lights.append((x, z, 0.55))


def build_wheel_core(builder, x, z, radius, height, rng, lights):
    top_r, top = add_dais(builder, x, z, radius, steps=3, top_y=0.86)
    mesh.add_loft(builder, "DarkStone", [
        (x, top, z, 3.02, 3.02), (x, top + 0.5, z, 2.86, 2.86), (x, top + 1.25, z, 2.50, 2.50),
        (x, top + 2.05, z, 1.72, 1.72), (x, top + 2.42, z, 1.40, 1.40)], 12, 0.26)
    kit.add_band(builder, "StoneLight", x, z, 2.80, top + 0.50, 0.08, 0.46, 12, 0.26)
    kit.add_band(builder, "Brass", x, z, 2.88, top + 0.44, 0.05, 0.14, 12, 0.26)
    kit.add_band(builder, "Brass", x, z, 1.74, top + 2.0, 0.05, 0.13, 12, 0.26)
    mouth_y = top + 0.98
    mouth_r = 2.48
    for index in range(6):
        angle = math.radians(30 + index * 60)
        add_tangent_box(builder, "DeepStone", x, z, mouth_r - 0.05, angle, 1.38, 1.16, 0.08, mouth_y)
        add_tangent_box(builder, "Ember", x, z, mouth_r + 0.0, angle, 1.05, 0.86, 0.06, mouth_y)
        add_tangent_box(builder, "Flame", x, z, mouth_r + 0.035, angle, 0.5, 0.6, 0.05, mouth_y - 0.04)
        add_tangent_box(builder, "Brass", x, z, mouth_r - 0.01, angle, 1.3, 0.09, 0.1, mouth_y + 0.64)
        mx, mz = x + math.cos(angle) * (mouth_r + 0.9), z + math.sin(angle) * (mouth_r + 0.9)
        lights.append((mx, mz, 0.7))
    kit.add_flat_ring(builder, "Ember", x, z, 1.08, 1.40, top + 2.44, 20)
    kit.add_flat_disc(builder, "Flame", x, z, 1.12, top + 2.43, 18)
    kit.add_flat_disc(builder, "Star", x, z, 0.46, top + 2.46, 12)
    # Central shaft, winch gear and brass crescent.
    mesh.add_loft(builder, "StoneLight", [
        (x, top + 2.3, z, 0.54, 0.54), (x, top + 3.5, z, 0.44, 0.44), (x, top + 4.3, z, 0.36, 0.36)], 8, 0.39)
    kit.add_band(builder, "Brass", x, z, 0.40, top + 3.42, 0.05, 0.14, 8, 0.39)
    kit.add_band(builder, "Brass", x, z, 0.34, top + 4.12, 0.05, 0.14, 8, 0.39)
    gear_y = top + 4.72
    add_cogwheel(builder, (x, gear_y, z + 0.12), (1.0, 0.0), 0.98, thickness=0.3, teeth=14,
                 rim="DarkStone", tooth="Brass", spoke="StoneLight", spokes=8, segments=20)
    kit.add_crescent(builder, "Brass", (x, gear_y + 0.84, z - 0.18), 0.94, 0.0,
                     thickness=0.13, depth=0.16, span=3.3, segments=18, taper=0.86)
    mesh.add_octahedron(builder, "Flame", (x, gear_y, z + 0.32), 0.24, 0.4)
    # Radial exhaust pipes ending in short stacks on the dais top.
    for index in range(6):
        angle = math.radians(index * 60)
        ax, az = x + math.cos(angle) * 2.15, z + math.sin(angle) * 2.15
        ex, ez = x + math.cos(angle) * 3.2, z + math.sin(angle) * 3.2
        add_beam(builder, "DarkStone", (ax, top + 1.5, az), (ex, top + 1.9, ez), 0.26, 0.24)
        mesh.add_loft(builder, "Stone", [(ex, top, ez, 0.27, 0.27), (ex, top + 2.25, ez, 0.2, 0.2)], 8, 0.39)
        kit.add_band(builder, "Brass", ex, ez, 0.22, top + 1.9, 0.04, 0.12, 8, 0.39)
        kit.add_band(builder, "DarkStone", ex, ez, 0.22, top + 2.2, 0.06, 0.16, 8, 0.39)
        kit.add_flame_cluster(builder, ex, top + 2.36, ez, 0.85)
    step2_y = 0.573
    for index in range(6):
        angle = math.radians(30 + index * 60)
        bx, bz = x + math.cos(angle) * 3.64, z + math.sin(angle) * 3.64
        add_flame_bowl(builder, bx, step2_y, bz, 0.78, 0.5)
    for index, angle_deg in enumerate((30, 150, 210, 330)):
        angle = math.radians(angle_deg)
        px, pz = x + math.cos(angle) * 3.02, z + math.sin(angle) * 3.02
        mesh.add_box(builder, "Brass", (px, top + 1.2, pz), (0.09, 2.4, 0.09))
        mesh.add_octahedron(builder, "Brass", (px, top + 2.44, pz), 0.11, 0.2)
        kit.add_hanging_banner(builder, px, top + 2.32, pz + 0.03, 0.58, 1.42, 0.0)
    lights.append((x, z, 1.8))


def build_forge_station(builder, x, z, yaw, radius, height, rng, lights, index):
    def lp(lx, lz):
        return kit.local_point(x, z, yaw, lx, lz)

    def box(material, size, lx, ly, lz):
        px, pz = lp(lx, lz)
        mesh.add_box(builder, material, (px, ly, pz), size, yaw)

    base = 0.42
    mesh.add_loft(builder, "DarkStone", [
        (x, 0.0, z, 2.64, 2.64), (x, 0.22, z, 2.64, 2.64), (x, 0.24, z, 2.32, 2.32), (x, base, z, 2.32, 2.32)], 12, 0.26)
    kit.add_band(builder, "Brass", x, z, 2.32, base - 0.08, 0.05, 0.1, 12, 0.26)
    kit.add_band(builder, "StoneLight", x, z, 2.6, 0.16, 0.06, 0.08, 12, 0.26)
    add_ring_line(builder, x, z, 1.92, 0.09, "Brass", y=base + 0.022)
    box("DarkStone", (1.35, 0.66, 1.25), 0.0, base + 0.33, 0.25)
    box("Brass", (1.62, 0.09, 1.52), 0.0, base + 0.53, 0.25)
    box("StoneLight", (1.55, 0.14, 1.45), 0.0, base + 0.73, 0.25)
    ped_top = base + 0.80
    box("DarkStone", (0.62, 0.34, 0.95), 0.0, ped_top + 0.17, 0.25)
    box("StoneLight", (1.28, 0.26, 0.74), 0.0, ped_top + 0.47, 0.25)
    box("Brass", (1.32, 0.07, 0.78), 0.0, ped_top + 0.64, 0.25)
    hx, hz = lp(0.62, 0.25)
    tx, tz = lp(1.18, 0.25)
    add_beam(builder, "StoneLight", (hx, ped_top + 0.47, hz), (tx, ped_top + 0.52, tz), 0.34, 0.28)
    box("DarkStone", (0.42, 0.26, 0.62), -0.78, ped_top + 0.44, 0.25)
    box("Ember", (0.5, 0.08, 0.44), 0.0, ped_top + 0.72, 0.25)
    ix, iz = lp(0.05, 0.25)
    mesh.add_octahedron(builder, "Ember", (ix, ped_top + 0.82, iz), 0.3, 0.16)
    mesh.add_octahedron(builder, "Star", (ix, ped_top + 0.88, iz), 0.2, 0.26)
    # Back furnace screen with glowing niche and pointed arch.
    box("DarkStone", (2.5, 2.66, 0.46), 0.0, base + 1.33, -1.45)
    box("DeepStone", (1.46, 1.7, 0.06), 0.0, base + 1.42, -1.205)
    box("Ember", (1.12, 1.34, 0.05), 0.0, base + 1.38, -1.175)
    box("Flame", (0.56, 0.84, 0.05), 0.0, base + 1.2, -1.148)
    box("StoneLight", (2.72, 0.2, 0.62), 0.0, base + 2.76, -1.45)
    box("Brass", (2.78, 0.1, 0.68), 0.0, base + 2.92, -1.45)
    ax, az = lp(0.0, -1.14)
    kit.add_pointed_arch(builder, "StoneLight", "Brass", ax, base + 2.12, az, 0.82, 0.52, block=0.3, depth=0.46,
                         yaw=yaw, gem="Star")
    for side in (-1, 1):
        bx, bz = lp(side * 1.72, 0.62)
        add_flame_bowl(builder, bx, base, bz, 0.82, 0.5)
        bx, bz = lp(side * 1.9, -1.05)
        mesh.add_box(builder, "Brass", (bx, base + 1.55, bz), (0.08, 3.1, 0.08))
        mesh.add_octahedron(builder, "Brass", (bx, base + 3.14, bz), 0.11, 0.2)
        kit.add_hanging_banner(builder, bx, base + 3.04, bz + 0.03, 0.6, 1.46, yaw)
    cx, cz = lp(1.5, -0.3)
    kit.add_crate(builder, cx, cz, 0.56, 0.46, y=base, yaw=yaw + 0.3)
    bx, bz = lp(-1.5, -0.25)
    add_upright_barrel(builder, bx, bz, 0.27, 0.66, y=base)
    lights.append((x, z, 1.15))


def build_tyrant_anvil(builder, x, z, radius, height, rng, lights, approach):
    yaw = math.atan2(approach[0] - x, approach[1] - z)

    def loc(lx, lz):
        return kit.local_point(x, z, yaw, lx, lz)

    def box(material, size, lx, ly, lz):
        px, pz = loc(lx, lz)
        mesh.add_box(builder, material, (px, ly, pz), size, yaw)

    add_dais(builder, x, z, radius, steps=4, top_y=1.2)
    # Pedestal stack.
    box("DarkStone", (3.0, 0.62, 2.2), 0.0, 1.51, 0.15)
    box("Brass", (3.08, 0.1, 2.28), 0.0, 1.80, 0.15)
    box("Stone", (2.55, 0.42, 1.8), 0.0, 2.03, 0.15)
    box("DarkStone", (2.35, 0.2, 1.65), 0.0, 2.34, 0.15)
    # Giant anvil with horn, heel, ember seam and glowing ingot.
    box("DarkStone", (1.5, 0.8, 1.3), 0.0, 2.84, 0.15)
    box("Ember", (1.34, 0.12, 1.14), 0.0, 3.22, 0.15)
    box("StoneLight", (2.7, 0.34, 1.5), 0.0, 3.36, 0.15)
    box("DarkStone", (3.5, 0.5, 1.62), 0.0, 3.74, 0.15)
    box("StoneLight", (3.62, 0.14, 1.74), 0.0, 4.05, 0.15)
    box("Brass", (3.7, 0.07, 1.82), 0.0, 3.97, 0.15)
    hx, hz = loc(1.75, 0.15)
    mx, mz = loc(2.85, 0.15)
    tx, tz = loc(3.35, 0.15)
    add_beam(builder, "StoneLight", (hx, 3.74, hz), (mx, 3.84, mz), 0.74, 0.6)
    add_beam(builder, "StoneLight", (mx, 3.84, mz), (tx, 3.86, tz), 0.42, 0.36)
    box("DarkStone", (0.85, 0.56, 1.5), -1.95, 3.72, 0.15)
    box("Brass", (0.9, 0.1, 1.56), -1.95, 4.0, 0.15)
    ix, iz = loc(0.1, 0.15)
    mesh.add_octahedron(builder, "Ember", (ix, 4.24, iz), 0.62, 0.34)
    mesh.add_octahedron(builder, "Star", (ix, 4.32, iz), 0.34, 0.42)
    # Apse furnace wall behind the anvil, with glowing arch and twin stacks.
    box("DarkStone", (5.8, 5.6, 0.75), 0.0, 4.0, -2.25)
    box("DeepStone", (3.0, 3.4, 0.1), 0.0, 3.0, -1.84)
    box("Ember", (2.4, 2.8, 0.07), 0.0, 2.9, -1.80)
    box("Flame", (1.25, 2.0, 0.07), 0.0, 2.55, -1.76)
    ax, az = loc(0.0, -1.74)
    kit.add_pointed_arch(builder, "StoneLight", "Brass", ax, 4.42, az, 1.6, 1.15, block=0.54, depth=0.9,
                         yaw=yaw, gem="Flame")
    box("StoneLight", (4.4, 0.36, 1.15), 0.0, 5.95, -2.1)
    box("Brass", (4.5, 0.12, 1.2), 0.0, 6.18, -2.1)
    for side in (-1, 1):
        box("DarkStone", (0.95, 5.9, 1.0), side * 2.55, 4.15, -2.05)
        box("StoneLight", (1.15, 0.3, 1.15), side * 2.55, 7.2, -2.05)
        box("Brass", (1.06, 0.14, 1.1), side * 2.55, 7.0, -2.05)
        box("StoneLight", (1.15, 0.7, 1.2), side * 2.55, 1.55, -2.05)
        cx, cz = loc(side * 1.25, -2.3)
        mesh.add_loft(builder, "Stone", [(cx, 6.3, cz, 0.46, 0.46), (cx, 8.9, cz, 0.36, 0.36)], 8, 0.39)
        kit.add_band(builder, "Brass", cx, cz, 0.38, 7.25, 0.05, 0.14, 8, 0.39)
        kit.add_band(builder, "Brass", cx, cz, 0.35, 8.42, 0.05, 0.14, 8, 0.39)
        mesh.add_loft(builder, "DarkStone", [(cx, 8.86, cz, 0.44, 0.44), (cx, 9.08, cz, 0.52, 0.52)], 8, 0.39)
        kit.add_flame_cluster(builder, cx, 9.08, cz, 1.55 if side < 0 else 1.2)
        bx, bz = loc(side * 1.95, -1.78)
        kit.add_hanging_banner(builder, bx, 5.68, bz, 0.9, 2.5, yaw)
        bx, bz = loc(side * 2.55, -1.45)
        kit.add_lantern_head(builder, bx, 4.95, bz, 1.25)
    hx, hz = loc(0.0, -2.1)
    box("DarkStone", (3.4, 0.72, 1.25), 0.0, 6.42, -2.15)
    box("StoneLight", (2.8, 0.24, 1.05), 0.0, 6.86, -2.2)
    box("Brass", (2.9, 0.1, 1.1), 0.0, 6.72, -2.2)
    # Gantry posts, crossbeam, pulley and the chain-hung hammer.
    for side in (-1, 1):
        box("DarkStone", (0.5, 6.8, 0.5), side * 2.6, 4.6, 0.15)
        box("StoneLight", (0.82, 0.6, 0.82), side * 2.6, 1.5, 0.15)
        box("Brass", (0.6, 0.14, 0.6), side * 2.6, 3.5, 0.15)
        box("Brass", (0.6, 0.14, 0.6), side * 2.6, 5.7, 0.15)
        p0 = loc(side * 2.6, 0.15)
        p1 = loc(side * 1.5, 0.15)
        add_beam(builder, "DarkStone", (p0[0], 6.95, p0[1]), (p1[0], 7.95, p1[1]), 0.24, 0.22)
        bx, bz = loc(side * 2.6, 0.55)
        kit.add_hanging_banner(builder, bx, 7.78, bz, 0.86, 2.5, yaw)
        bx, bz = loc(side * 2.6, 0.15)
        mesh.add_octahedron(builder, "Brass", (bx, 8.48, bz), 0.16, 0.28)
    box("DarkStone", (6.4, 0.44, 0.56), 0.0, 8.05, 0.15)
    box("StoneLight", (6.5, 0.1, 0.64), 0.0, 8.30, 0.15)
    for side in (-1, 1):
        box("Brass", (0.3, 0.5, 0.62), side * 3.1, 8.05, 0.15)
    px, pz = loc(0.0, 0.15)
    add_cogwheel(builder, (px, 8.05, pz), (1.0, 0.0), 0.5, thickness=0.74, teeth=10,
                 rim="DarkStone", tooth="Brass", spoke="Brass", spokes=5, segments=16, hub="Brass")
    # Hammer head.
    hx, hz = loc(0.0, 0.15)
    box("DarkStone", (2.5, 1.1, 1.2), 0.0, 6.5, 0.15)
    box("StoneLight", (0.26, 1.22, 1.3), 1.36, 6.5, 0.15)
    box("StoneLight", (0.26, 1.22, 1.3), -1.36, 6.5, 0.15)
    box("Brass", (0.22, 1.16, 1.26), 0.72, 6.5, 0.15)
    box("Brass", (0.22, 1.16, 1.26), -0.72, 6.5, 0.15)
    box("Brass", (1.9, 0.14, 1.26), 0.0, 7.0, 0.15)
    mesh.add_octahedron(builder, "Star", (hx, 6.5, hz + 0.68), 0.26, 0.42)
    mesh.add_octahedron(builder, "Star", (hx, 6.5, hz - 0.68), 0.26, 0.42)
    for side in (-1, 1):
        cx, cz = loc(side * 0.78, 0.15)
        add_chain(builder, cx, 7.88, cz, 7.02, link=0.2, width=0.07)
    # Braziers on the dais and top tier.
    for angle_deg in (35, 145, 215, 325):
        angle = math.radians(angle_deg)
        bx, bz = x + math.cos(angle) * 4.3, z + math.sin(angle) * 4.3
        add_flame_bowl(builder, bx, 0.9, bz, 1.05, 0.62)
    for angle_deg in (60, 120):
        angle = math.radians(angle_deg)
        bx, bz = x + math.cos(angle) * 2.75, z + math.sin(angle) * 2.75
        add_flame_bowl(builder, bx, 1.2, bz, 0.95, 0.55)
    lx, lz = loc(0.0, 1.6)
    lights.append((lx, lz, 2.0))
    lx, lz = loc(0.0, -1.2)
    lights.append((lx, lz, 1.3))
    for side in (-1, 1):
        lx, lz = loc(side * 2.4, 1.4)
        lights.append((lx, lz, 0.75))


def build_forge_shrine(builder, landmark, rng, lights):
    x, z = landmark["position_xz"]
    approach = landmark["approach_xz"]
    radius = landmark["radius_m"]
    height = landmark["height_m"]
    key = landmark["id"].split(".")[-1]
    yaw = math.atan2(approach[0] - x, approach[1] - z)

    def lp(lx, lz):
        return kit.local_point(x, z, yaw, lx, lz)

    if key == "nw_shrine":
        top_r, top = add_dais(builder, x, z, radius, steps=3, top_y=0.78)
        mesh.add_loft(builder, "DarkStone", [
            (x, top, z, radius * 0.42, radius * 0.42), (x, top + 1.1, z, radius * 0.36, radius * 0.36),
            (x, top + 2.3, z, radius * 0.30, radius * 0.30)], 8, 0.39)
        for frac in (0.32, 0.64):
            kit.add_band(builder, "Brass", x, z, radius * (0.40 - frac * 0.12), top + 2.0 * frac, 0.05, 0.14, 8, 0.39)
        ax, az = lp(0.0, radius * 0.30)
        mesh.add_box(builder, "DeepStone", (ax, top + 1.38, az), (radius * 0.56, radius * 0.64, 0.07), yaw)
        mesh.add_box(builder, "Ember", (ax + math.sin(yaw) * 0.03, top + 1.38, az + math.cos(yaw) * 0.03),
                     (radius * 0.42, radius * 0.5, 0.07), yaw)
        mesh.add_box(builder, "Flame", (ax + math.sin(yaw) * 0.06, top + 1.3, az + math.cos(yaw) * 0.06),
                     (radius * 0.2, radius * 0.32, 0.06), yaw)
        attr = top + 2.62
        mesh.add_box(builder, "DarkStone", (x, attr - 0.18, z), (0.62, 0.3, 0.56), yaw)
        mesh.add_box(builder, "StoneLight", (x, attr + 0.08, z), (1.65, 0.36, 0.78), yaw)
        mesh.add_box(builder, "Brass", (x, attr + 0.28, z), (1.72, 0.07, 0.84), yaw)
        hx, hz = lp(0.8, 0.0)
        add_beam(builder, "StoneLight", (x + math.cos(yaw) * 0.7, attr + 0.08, z - math.sin(yaw) * 0.7),
                 (hx, attr + 0.16, hz), 0.32, 0.28)
        mesh.add_octahedron(builder, "Star", (x, attr + 0.55, z), 0.2, 0.3)
        for side in (-1, 1):
            bx, bz = lp(side * 1.55, 0.95)
            add_flame_bowl(builder, bx, top, bz, 0.82, 0.52)
        lights.append((x, z, 1.15))
    elif key == "ne_shrine":
        top_r, top = add_dais(builder, x, z, radius, steps=3, top_y=0.78)
        mesh.add_loft(builder, "DarkStone", [
            (x, top, z, radius * 0.42, radius * 0.42), (x, top + 1.0, z, radius * 0.38, radius * 0.38),
            (x, top + 2.2, z, radius * 0.31, radius * 0.31), (x, top + 2.5, z, radius * 0.23, radius * 0.23)], 10, 0.31)
        kit.add_band(builder, "Stone", x, z, radius * 0.38, top + 0.9, 0.07, 0.38, 10, 0.31)
        for frac in (0.18, 0.58):
            kit.add_band(builder, "Brass", x, z, radius * (0.42 - frac * 0.09), top + 2.3 * frac, 0.05, 0.14, 10, 0.31)
        for index in range(4):
            angle = yaw + index * math.pi * 0.5
            add_tangent_box(builder, "Ember", x, z, radius * 0.385, angle, radius * 0.2, 0.62, 0.05, top + 1.25)
            add_tangent_box(builder, "Flame", x, z, radius * 0.40, angle, radius * 0.09, 0.4, 0.04, top + 1.2)
        bowl_y = top + 2.45
        mesh.add_loft(builder, "Brass", [
            (x, bowl_y, z, radius * 0.24, radius * 0.24), (x, bowl_y + 0.3, z, radius * 0.4, radius * 0.4),
            (x, bowl_y + 0.44, z, radius * 0.36, radius * 0.36)], 10, 0.31)
        kit.add_flat_disc(builder, "Ember", x, z, radius * 0.33, bowl_y + 0.44, 14)
        kit.add_flame_cluster(builder, x, bowl_y + 0.42, z, 2.0)
        for side in (-1, 1):
            bx, bz = lp(side * 1.55, 0.95)
            add_flame_bowl(builder, bx, top, bz, 0.82, 0.52)
        lights.append((x, z, 1.45))
    elif key == "south_shrine":
        top_r, top = add_dais(builder, x, z, radius, steps=2, top_y=0.5)
        kit.add_ring_wall(builder, "DarkStone", x, z, 1.76, 1.34, 0.5, 1.16, 20)
        kit.add_band(builder, "Brass", x, z, 1.76, 1.10, 0.06, 0.12, 20)
        kit.add_band(builder, "StoneLight", x, z, 1.8, 0.62, 0.05, 0.16, 20)
        kit.add_flat_disc(builder, "Lava", x, z, 1.35, 0.88, 20)
        kit.add_flat_disc(builder, "Ember", x, z, 0.88, 0.92, 16)
        kit.add_flat_disc(builder, "Flame", x, z, 0.44, 0.96, 12)
        mesh.add_loft(builder, "Brass", [
            (x, 0.5, z, 0.28, 0.28), (x, 1.6, z, 0.16, 0.16), (x, 1.95, z, 0.1, 0.1),
            (x, 2.1, z, 0.42, 0.42), (x, 2.24, z, 0.36, 0.36)], 8, 0.39)
        mesh.add_octahedron(builder, "Star", (x, 2.52, z), 0.2, 0.34)
        for index in range(4):
            angle = yaw + math.pi * 0.25 + index * math.pi * 0.5
            sx, sz = x + math.cos(angle) * 1.5, z + math.sin(angle) * 1.5
            ey, ez = x + math.cos(angle) * 1.05, z + math.sin(angle) * 1.05
            add_beam(builder, "Brass", (sx, 1.22, sz), (ey, 1.02, ez), 0.12, 0.1)
            mesh.add_box(builder, "Ember", (ey, 0.98, ez), (0.14, 0.1, 0.14))
        for side in (-1, 1):
            bx, bz = lp(side * 1.9, 0.95)
            add_flame_bowl(builder, bx, top, bz, 0.8, 0.5)
        lights.append((x, z, 1.4))
    else:  # east_shrine: bellows shrine
        top_r, top = add_dais(builder, x, z, radius, steps=2, top_y=0.5)
        hx, hz = lp(0.45, -0.35)
        mesh.add_box(builder, "DarkStone", (hx, top + 0.72, hz), (1.5, 1.44, 1.15), yaw)
        mesh.add_box(builder, "Stone", (hx + math.sin(yaw) * 0.0, top + 1.5, hz), (1.64, 0.16, 1.3), yaw)
        gx, gz = lp(0.45, 0.25)
        mesh.add_box(builder, "Ember", (gx, top + 0.62, gz), (0.95, 0.58, 0.07), yaw)
        mesh.add_box(builder, "Flame", (gx + math.sin(yaw) * 0.035, top + 0.54, gz + math.cos(yaw) * 0.035),
                     (0.46, 0.4, 0.06), yaw)
        mesh.add_box(builder, "Brass", (gx, top + 0.98, gz), (1.08, 0.08, 0.09), yaw)
        mesh.add_loft(builder, "Stone", [
            (hx, top + 1.56, hz, 0.42, 0.42), (hx, top + 3.5, hz, 0.3, 0.3)], 8, 0.39)
        kit.add_band(builder, "Brass", hx, hz, 0.32, top + 3.0, 0.05, 0.14, 8, 0.39)
        kit.add_band(builder, "DarkStone", hx, hz, 0.32, top + 3.44, 0.07, 0.2, 8, 0.39)
        kit.add_flame_cluster(builder, hx, top + 3.6, hz, 1.4)
        # Twin-bellows air box feeding the hearth.
        bx, bz = lp(-0.95, 0.35)
        mesh.add_box(builder, "Wood", (bx, top + 0.42, bz), (1.25, 0.62, 0.86), yaw + 0.16)
        mesh.add_box(builder, "ClothDark", (bx, top + 0.78, bz), (1.05, 0.18, 0.7), yaw + 0.16)
        mesh.add_box(builder, "Brass", (bx, top + 0.16, bz), (1.32, 0.1, 0.92), yaw + 0.16)
        nx0, nz0 = lp(-0.35, 0.32)
        nx1, nz1 = lp(0.25, 0.28)
        add_beam(builder, "Brass", (nx0, top + 0.62, nz0), (nx1, top + 0.58, nz1), 0.14, 0.12)
        k0x, k0z = lp(-1.45, 0.3)
        k1x, k1z = lp(-0.62, 0.42)
        add_beam(builder, "Wood", (k0x, top + 0.95, k0z), (k1x, top + 1.28, k1z), 0.09, 0.08)
        mesh.add_octahedron(builder, "Brass", (k0x, top + 0.98, k0z), 0.1, 0.16)
        for side in (-1, 1):
            bx, bz = lp(side * 1.45, 0.95)
            add_flame_bowl(builder, bx, top, bz, 0.8, 0.5)
        lights.append((x, z, 1.2))


def build_forge_emblem(builder, x, z, radius):
    add_ring_line(builder, x, z, radius * 0.93, 0.26, y=0.03)
    add_ring_line(builder, x, z, radius * 0.86, 0.12, y=0.034)
    add_ring_line(builder, x, z, radius * 0.64, 0.14, y=0.032)
    add_ring_line(builder, x, z, radius * 0.30, 0.12, "Ember", y=0.036)
    add_gear_teeth(builder, x, z, radius * 0.955, 24, 0.46, 0.34, "Brass", y=0.032, start=math.pi / 24)
    for index in range(8):
        angle = index * math.tau / 8 + math.pi / 8
        add_ray(builder, x, z, angle, radius * 0.32, radius * 0.62, 0.16, y=0.035)
        add_ray(builder, x, z, angle, radius * 0.66, radius * 0.84, 0.10, y=0.035)
    add_tick_ring(builder, x, z, radius * 0.87, radius * 0.92, 48, 0.06, y=0.036)
    kit.add_crescent_flat(builder, "Brass", x, 0.042, z, radius * 0.24, math.pi, 0.24, 0.03, 3.4, 16, 0.78)
    kit.add_flat_ring(builder, "Ember", x, z, radius * 0.075, radius * 0.15, 0.038, 16)
    add_disc_flat(builder, "Brass", x, z, radius * 0.07, 0.044, 14)
    for cz_offset, half_w, depth in ((5.0, 2.0, 1.0), (6.2, 2.5, 1.25), (7.4, 3.0, 1.5)):
        add_chevron(builder, x, z + cz_offset, 0.034, half_w, depth, 0.26, "Brass", point=-1.0)


def dress_nave_inlays(builder, x, z, radius):
    for start_deg, end_deg in ((118.0, 242.0), (-62.0, 62.0)):
        add_arc_line(builder, x, z, 19.5, start_deg, end_deg, 0.24, "Brass", y=0.033, step_deg=2.5)
        add_arc_line(builder, x, z, 18.85, start_deg, end_deg, 0.08, "Brass", y=0.035, step_deg=3.0)
        degree = start_deg + 2.0
        while degree <= end_deg - 1.0:
            rad = math.radians(degree)
            add_ray(builder, x, z, rad, 19.85, 20.45, 0.08, "Brass", y=0.034)
            degree += 5.0
    add_ring_line(builder, x, z, 22.4, 0.10, y=0.03)
    add_ring_line(builder, x, z, 23.0, 0.06, y=0.032)


# ---------------------------------------------------------------------------
# Floor dressings
# ---------------------------------------------------------------------------

def add_abyss_below(builder, layout, water_y):
    half_x, half_z = layout["bounds_m"]
    span = 90.0
    corners = [(-half_x * 0.5 - span, -half_z * 0.5 - span), (half_x * 0.5 + span, -half_z * 0.5 - span),
               (half_x * 0.5 + span, half_z * 0.5 + span), (-half_x * 0.5 - span, half_z * 0.5 + span)]
    mesh.add_flat_polygon(builder, "Water", corners, water_y)


def add_molten_patch(builder, x, z, rx, rz, y, rng, sides=14, core=True):
    """Dark-crusted lava pool: a wide lava body with sparse glowing cores."""
    add_irregular_patch(builder, "DeepStone", x, z, rx, rz, y, rng, sides)
    if core:
        ox, oz = rng.uniform(-0.2, 0.2) * rx, rng.uniform(-0.2, 0.2) * rz
        add_irregular_patch(builder, "Lava", x + ox, z + oz, rx * 0.52, rz * 0.44, y + 0.012, rng,
                            max(8, sides - 2))
        add_irregular_patch(builder, "Ember", x + ox, z + oz, rx * 0.26, rz * 0.22, y + 0.024, rng,
                            max(7, sides - 4))
        if rng.random() < 0.55:
            add_irregular_patch(builder, "Flame", x + ox, z + oz, rx * 0.09, rz * 0.075, y + 0.036, rng, 7)
        if rng.random() < 0.5:
            add_irregular_patch(builder, "Lava", x - ox, z - oz, rx * 0.3, rz * 0.24, y + 0.012, rng, 8)
            add_irregular_patch(builder, "Ember", x - ox, z - oz, rx * 0.12, rz * 0.1, y + 0.024, rng, 7)


def add_dashed_line(builder, x1, z1, x2, z2, width, count, y, material, phase=0.0, duty=0.4):
    dx, dz = x2 - x1, z2 - z1
    for index in range(count):
        center = (index + 0.5 + phase) / count
        half = duty * 0.5 / count
        a, b = center - half, center + half
        add_segment_box(builder, material, x1 + dx * a, z1 + dz * a, x1 + dx * b, z1 + dz * b, width, y, 0.018)


def add_rail_track(builder, points, y0):
    for seg in range(len(points) - 1):
        x1, z1 = points[seg]
        x2, z2 = points[seg + 1]
        dx, dz = x2 - x1, z2 - z1
        length = math.hypot(dx, dz)
        if length < 1e-4:
            continue
        ux, uz = dx / length, dz / length
        nx, nz = -uz, ux
        yaw = -math.atan2(dz, dx)
        count = max(1, int(length / 1.9))
        for k in range(count):
            t = (k + 0.5) / count
            px, pz = x1 + dx * t, z1 + dz * t
            mesh.add_box(builder, "Wood", (px, y0 + 0.04, pz), (0.26, 0.065, 2.5), yaw)
        for side in (-1, 1):
            ax, az = x1 + nx * side * 0.95, z1 + nz * side * 0.95
            bx, bz = x2 + nx * side * 0.95, z2 + nz * side * 0.95
            add_segment_box(builder, "DarkStone", ax, az, bx, bz, 0.2, y0 + 0.045, 0.05)
            add_segment_box(builder, "Brass", ax, az, bx, bz, 0.12, y0 + 0.095, 0.07)


RAIL_CORRIDORS = {"walk.entry_causeway", "walk.ring_north", "walk.ring_east", "walk.ring_south", "walk.ring_west",
                  "walk.hub_west", "walk.hub_east", "walk.hub_north", "walk.hub_south", "walk.nw_arm",
                  "walk.se_arm", "walk.exit_rail"}


def add_rail_tracks(builder, layout):
    for index, area in enumerate(layout["walkable_areas"]):
        if "points_xz" in area and area["id"] in RAIL_CORRIDORS:
            add_rail_track(builder, area["points_xz"], corridor_y(index) + 0.006)


def add_lava_scaffold(builder, x, z, rng):
    base_y = -6.45
    top_y = -2.1
    half = 1.35
    for sx in (-1, 1):
        for sz in (-1, 1):
            px, pz = x + sx * half, z + sz * half
            mesh.add_box(builder, "Wood", (px, (base_y + top_y) * 0.5, pz),
                         (0.26, top_y - base_y, 0.26))
            mesh.add_box(builder, "DarkStone", (px, base_y + 0.3, pz), (0.52, 0.6, 0.52))
            mesh.add_box(builder, "Brass", (px, top_y - 0.12, pz), (0.32, 0.1, 0.32))
    for y in (top_y - 0.35, top_y - 2.05, base_y + 0.4):
        for sz in (-1, 1):
            mesh.add_box(builder, "Wood", (x, y, z + sz * half), (half * 2, 0.16, 0.14))
        for sx in (-1, 1):
            mesh.add_box(builder, "Wood", (x + sx * half, y, z), (0.14, 0.16, half * 2))
    add_beam(builder, "Wood", (x - half, top_y - 2.05, z + half), (x + half, top_y - 0.35, z + half), 0.14, 0.12)
    add_beam(builder, "Wood", (x + half, top_y - 2.05, z - half), (x - half, top_y - 0.35, z - half), 0.14, 0.12)
    mesh.add_box(builder, "Wood", (x, top_y, z), (half * 2 + 0.4, 0.2, half * 2 + 0.4))
    for sx in (-1, 1):
        mesh.add_box(builder, "Brass", (x + sx * (half + 0.2), top_y + 0.02, z), (0.12, 0.24, half * 2 + 0.44))
    kit.add_crate(builder, x - 0.4, z + 0.35, 0.7, 0.5, y=top_y + 0.1, yaw=0.3)
    add_upright_barrel(builder, x + 0.55, z - 0.4, 0.3, 0.75, y=top_y + 0.1)
    mesh.add_box(builder, "Wood", (x + half - 0.1, top_y + 1.2, z - half + 0.1), (0.22, 2.4, 0.22))
    add_beam(builder, "Wood", (x + half - 0.1, top_y + 2.2, z - half + 0.1), (x + 0.2, top_y + 2.35, z - half + 0.1),
             0.16, 0.14)
    add_chain(builder, x + 0.2, top_y + 2.28, z - half + 0.1, top_y + 1.25, link=0.2)
    kit.add_lantern_head(builder, x + 0.2, top_y + 1.15, z - half + 0.1, 1.1)
    add_flame_bowl(builder, x - 0.5, top_y + 0.1, z - 0.45, 0.6, 0.35)


# ---------------------------------------------------------------------------
# Floor builders
# ---------------------------------------------------------------------------

def build_floor1(builder, layout, areas, rng, lights, info):
    add_abyss_below(builder, layout, -6.5)
    for _ in range(30):
        x = rng.uniform(-48, 74)
        z = rng.uniform(-52, 48)
        if near_walkable(layout, x, z, 0.8):
            continue
        add_molten_patch(builder, x, z, rng.uniform(2.2, 4.4), rng.uniform(1.2, 2.4), -6.40, rng, 14)
    placed, attempts = 0, 0
    while placed < 16 and attempts < 240:
        attempts += 1
        x = rng.uniform(-44, 70)
        z = rng.uniform(-50, 46)
        if near_walkable(layout, x, z, 2.6):
            continue
        height = rng.uniform(1.4, 4.6)
        size = rng.uniform(0.9, 1.8)
        mesh.add_loft(builder, "Rock", [
            (x, -6.45, z, size, size * 0.9),
            (x + rng.uniform(-0.3, 0.3), -6.45 + height * 0.55, z + rng.uniform(-0.3, 0.3), size * 0.72, size * 0.64),
            (x + rng.uniform(-0.5, 0.5), -6.45 + height, z + rng.uniform(-0.5, 0.5), size * 0.22, size * 0.2)],
            6, rng.uniform(0.0, 1.0), 0.24, rng)
        kit.add_flat_ring(builder, "Ember", x, z, size * 1.0, size * 1.28, -6.37, 12)
        placed += 1
    for sx, sz in ((6, -15), (30, 15), (30, -15), (6, 15)):
        add_lava_scaffold(builder, sx, sz, rng)
    for index, area in enumerate(layout["walkable_areas"]):
        if "polygon_xz" in area:
            build_rim_platform(builder, index, area, layout, rng, lights, info, 1, FLOOR_SKIRT_Y[1])
        else:
            build_corridor(builder, index, area, layout, rng, lights, info, 1, FLOOR_SKIRT_Y[1], rails=True)
    add_rail_tracks(builder, layout)
    for block in layout["blockers"]:
        if "hub_pillar" in block["id"]:
            build_forge_column(builder, block, rng, lights, grand=False)
    for landmark in layout["landmarks"]:
        kind = landmark["kind"]
        lid = landmark["id"]
        x, z = landmark["position_xz"]
        approach = landmark["approach_xz"]
        if kind == "mine_derrick":
            build_mine_derrick(builder, x, z, landmark["radius_m"], landmark["height_m"], rng, lights,
                               grand=lid.endswith("hub_derrick"))
        elif kind == "furnace":
            build_furnace_tower(builder, x, z, landmark["radius_m"], landmark["height_m"], rng, lights, approach)
        elif kind == "lava_vent":
            build_slag_pit(builder, x, z, landmark["radius_m"], rng, lights)
    # Inlays.
    for aid, seal in (("walk.entry_landing", "gear"), ("walk.nw_yard", "compass"), ("walk.se_yard", "compass"),
                      ("walk.ne_terrace", "compass"), ("walk.sw_terrace", "compass"), ("walk.exit_pad", "compass")):
        area = areas.get(aid)
        circle = circle_of(area) if area else None
        if not circle:
            continue
        cx, cz, radius, _edge = circle
        if seal == "gear":
            seal_gear_dial(builder, cx, cz, radius * 0.56, 0.03, 16, 8)
        else:
            seal_ring_compass(builder, cx, cz, radius * 0.62, 0.03, 16 if aid == "walk.exit_pad" else 12)
    seal_gear_dial(builder, 18, 0, 6.55, 0.03, 20, 8)


def build_floor2(builder, layout, areas, rng, lights, info):
    add_abyss_below(builder, layout, -2.4)
    for cx in (2.0, 18.0, 34.0):
        add_segment_box(builder, "DeepStone", cx - 0.1, -42.0, cx - 0.1, 42.0, 2.5, -1.42, 0.03)
        add_segment_box(builder, "Lava", cx - 0.1, -42.0, cx - 0.1, 42.0, 0.8, -1.41, 0.02)
        add_dashed_line(builder, cx - 0.1, -41.0, cx - 0.1, 41.0, 0.22, 15, -1.39, "Ember")
        add_dashed_line(builder, cx + 0.18, -41.0, cx + 0.18, 41.0, 0.11, 9, -1.385, "Flame", phase=0.45)
        add_dashed_line(builder, cx - 0.62, -41.0, cx - 0.62, 41.0, 0.3, 11, -1.405, "Lava", phase=0.55)
    for cz in (-11.0, 11.0):
        add_segment_box(builder, "DeepStone", -22.0, cz, 58.0, cz, 3.2, -1.41, 0.03)
        add_segment_box(builder, "Lava", -22.0, cz + 0.2, 58.0, cz + 0.2, 1.1, -1.40, 0.02)
        add_dashed_line(builder, -21.0, cz + 0.2, 57.0, cz + 0.2, 0.24, 16, -1.385, "Ember")
        add_dashed_line(builder, -21.0, cz + 0.5, 57.0, cz + 0.5, 0.12, 10, -1.38, "Flame", phase=0.3)
        add_dashed_line(builder, -21.0, cz - 0.85, 57.0, cz - 0.85, 0.45, 12, -1.398, "Lava", phase=0.6)
        add_dashed_line(builder, -21.0, cz - 1.35, 57.0, cz - 1.35, 0.2, 9, -1.395, "Ember", phase=0.2)
    add_molten_patch(builder, -6, -33.5, 3.8, 2.6, -1.42, rng, 16)
    placed, attempts = 0, 0
    while placed < 12 and attempts < 200:
        attempts += 1
        x = rng.uniform(-20, 58)
        z = rng.uniform(-40, 40)
        if near_walkable(layout, x, z, 1.8):
            continue
        size = rng.uniform(0.45, 0.9)
        height = rng.uniform(0.45, 1.0)
        mesh.add_loft(builder, "Rock", [
            (x, -1.42, z, size, size * 0.86),
            (x + rng.uniform(-0.15, 0.15), -1.42 + height, z + rng.uniform(-0.15, 0.15), size * 0.3, size * 0.26)],
            6, rng.uniform(0.0, 1.0), 0.22, rng)
        placed += 1
    for index, area in enumerate(layout["walkable_areas"]):
        if "polygon_xz" in area:
            build_rim_platform(builder, index, area, layout, rng, lights, info, 2, FLOOR_SKIRT_Y[2])
        else:
            build_corridor(builder, index, area, layout, rng, lights, info, 2, FLOOR_SKIRT_Y[2], rails=True)
    # Feed pipes crossing the molten channels.
    for px, pz in ((2, -17.2), (2, 17.2), (18, -17.2), (18, 17.2), (34, -17.2), (34, 17.2)):
        add_beam(builder, "DarkStone", (px - 2.7, -0.42, pz), (px + 2.7, -0.42, pz), 0.44, 0.44)
        for ox in (-1.35, 0.0, 1.35):
            mesh.add_box(builder, "Brass", (px + ox, -0.42, pz), (0.16, 0.58, 0.58))
    for px, pz in ((18, -11), (18, 11), (34, -11), (34, 11)):
        add_beam(builder, "DarkStone", (px, -0.42, pz - 5.0), (px, -0.42, pz + 5.0), 0.44, 0.44)
        for oz in (-3.6, 0.0, 3.6):
            mesh.add_box(builder, "Brass", (px, -0.42, pz + oz), (0.58, 0.58, 0.16))
    for block in layout["blockers"]:
        bid = block["id"]
        x, z = block["center_xz"]
        if "vent_stack" in bid:
            build_vent_stack(builder, x, z, block["radius_m"], block["height_m"], rng, lights)
        elif "ore_pile" in bid:
            build_ore_pile(builder, x, z, block["radius_m"], rng, lights)
    for landmark in layout["landmarks"]:
        kind = landmark["kind"]
        x, z = landmark["position_xz"]
        approach = landmark["approach_xz"]
        if landmark["id"].endswith("arch_furnace"):
            build_arch_furnace(builder, x, z, landmark["radius_m"], landmark["height_m"], rng, lights, approach)
        elif kind == "cauldron_crane":
            build_cauldron_crane(builder, x, z, landmark["radius_m"], landmark["height_m"], rng, lights)
    # Inlays.
    for aid, seal in (("walk.entry_landing", "gear"), ("walk.exit_pad", "compass")):
        area = areas.get(aid)
        circle = circle_of(area) if area else None
        if not circle:
            continue
        cx, cz, radius, _edge = circle
        if seal == "gear":
            seal_gear_dial(builder, cx, cz, radius * 0.56, 0.03, 16, 8)
        else:
            seal_ring_compass(builder, cx, cz, radius * 0.62, 0.03, 16)
    for area in layout["walkable_areas"]:
        if "polygon_xz" not in area or not area["id"].startswith("walk.plat_"):
            continue
        cx, cz = polygon_center(area["polygon_xz"])
        if abs(cx - 10) < 0.5 and abs(cz) < 0.5:
            seal_gear_dial(builder, cx, cz, 4.9, 0.03, 16, 8)
        else:
            add_ring_line(builder, cx, cz, 5.45, 0.14, y=0.03)
            add_ring_line(builder, cx, cz, 4.9, 0.07, y=0.034)
            add_tick_ring(builder, cx, cz, 5.0, 5.32, 16, 0.07, y=0.036)
        for sx in (-1, 1):
            for sz in (-1, 1):
                add_disc_flat(builder, "Brass", cx + sx * 4.9, cz + sz * 4.9, 0.3, 0.035, 12)
    avenue = areas.get("walk.entry_avenue")
    if avenue:
        idx = layout["walkable_areas"].index(avenue)
        y = corridor_y(idx) + 0.024
        add_segment_box(builder, "Ember", -23.5, 0.0, -10.5, 0.0, 0.22, y, 0.014)
        for side in (-1, 1):
            add_segment_box(builder, "Brass", -23.5, side * 2.2, -10.5, side * 2.2, 0.16, y + 0.002, 0.014)


def build_floor3(builder, layout, areas, rng, lights, info):
    add_abyss_below(builder, layout, -6.5)
    center_x, center_z = 18.0, 0.0
    for k in range(6):
        angle = math.radians(30 + 60 * k)
        px, pz = center_x + 20 * math.cos(angle), center_z + 20 * math.sin(angle)
        add_molten_patch(builder, px, pz, 3.8, 3.4, -6.40, rng, 16)
        mx, mz = center_x + 32.5 * math.cos(angle), center_z + 32.5 * math.sin(angle)
        add_segment_box(builder, "DeepStone", px, pz, mx, mz, 1.8, -6.40, 0.02)
        add_dashed_line(builder, px, pz, mx, mz, 0.34, 5, -6.38, "Ember", phase=0.3)
        add_dashed_line(builder, px, pz, mx, mz, 0.14, 3, -6.36, "Flame", phase=0.1)
        wx, wz = center_x + 45.2 * math.cos(angle), center_z + 45.2 * math.sin(angle)
        add_cogwheel(builder, (wx, -0.9, wz), (-math.sin(angle), math.cos(angle)), 4.8, thickness=0.5, teeth=20,
                     rim="DarkStone", tooth="Brass", spoke="StoneLight", spokes=8, segments=28, hub="Brass")
        kit.add_flat_ring(builder, "DeepStone", wx, wz, 5.2, 7.4, -6.40, 20)
        kit.add_flat_ring(builder, "Ember", wx, wz, 5.5, 6.6, -6.38, 20)
        # Molten overflow pouring off three outer platforms into the pool below.
        if k % 2 == 0:
            fx, fz = center_x + 36.6 * math.cos(angle), center_z + 36.6 * math.sin(angle)
            for step in range(6):
                y = -0.5 - step * 0.92
                mesh.add_box(builder, "DeepStone", (fx, y, fz), (1.8, 0.9, 0.1), -angle + math.pi * 0.5)
                mesh.add_box(builder, "Ember", (fx, y, fz), (0.5 if step % 2 == 0 else 0.34, 0.86, 0.14), -angle + math.pi * 0.5)
                if step % 3 == 0:
                    mesh.add_box(builder, "Flame", (fx, y + 0.1, fz), (0.24, 0.7, 0.18), -angle + math.pi * 0.5)
            add_irregular_patch(builder, "DeepStone", fx, fz, 2.4, 2.0, -6.40, rng, 12)
            add_irregular_patch(builder, "Ember", fx, fz, 0.8, 0.66, -6.38, rng, 9)
            add_irregular_patch(builder, "Flame", fx, fz, 0.3, 0.24, -6.36, rng, 7)
    for index, area in enumerate(layout["walkable_areas"]):
        aid = area["id"]
        if "polygon_xz" in area:
            if aid == "walk.hub":
                build_colonnade_circle(builder, index, area, layout, rng, lights, info, FLOOR_SKIRT_Y[3], 4.3, True)
            elif aid == "walk.exit_pad":
                build_colonnade_circle(builder, index, area, layout, rng, lights, info, FLOOR_SKIRT_Y[3], 3.4, False)
            else:
                build_rim_platform(builder, index, area, layout, rng, lights, info, 3, FLOOR_SKIRT_Y[3])
        else:
            build_corridor(builder, index, area, layout, rng, lights, info, 3, FLOOR_SKIRT_Y[3], rails=True)
    # Radial and ring guide strips on the connectors.
    for index, area in enumerate(layout["walkable_areas"]):
        aid = area["id"]
        if "points_xz" not in area:
            continue
        if aid.startswith("walk.spoke_"):
            p0, p1 = area["points_xz"][0], area["points_xz"][-1]
            dx, dz = p1[0] - p0[0], p1[1] - p0[1]
            length = math.hypot(dx, dz)
            ux, uz = dx / length, dz / length
            nx, nz = -uz, ux
            sx, sz = p0[0] + ux * 2.45, p0[1] + uz * 2.45
            ex, ez = p1[0] - ux * 0.75, p1[1] - uz * 0.75
            y = corridor_y(index) + 0.026
            add_segment_box(builder, "Ember", sx, sz, ex, ez, 0.24, y, 0.014)
            for side in (-1, 1):
                add_segment_box(builder, "Brass", sx + nx * side * 0.95, sz + nz * side * 0.95,
                                ex + nx * side * 0.95, ez + nz * side * 0.95, 0.11, y + 0.003, 0.014)
        elif aid.startswith("walk.outer_ring_"):
            points = area["points_xz"]
            y = corridor_y(index) + 0.026
            for seg in range(len(points) - 1):
                ax, az = points[seg]
                bx, bz = points[seg + 1]
                add_segment_box(builder, "Brass", ax, az, bx, bz, 0.12, y, 0.014)
                dx, dz = bx - ax, bz - az
                length = math.hypot(dx, dz)
                if length > 2.0:
                    mx, mz = (ax + bx) * 0.5, (az + bz) * 0.5
                    ux, uz = dx / length * 0.8, dz / length * 0.8
                    add_segment_box(builder, "Ember", mx - ux, mz - uz, mx + ux, mz + uz, 0.24, y + 0.004, 0.014)
    for landmark in layout["landmarks"]:
        kind = landmark["kind"]
        lid = landmark["id"]
        x, z = landmark["position_xz"]
        if kind == "wheel_core":
            build_wheel_core(builder, x, z, landmark["radius_m"], landmark["height_m"], rng, lights)
        elif kind == "forge_station":
            approach = landmark["approach_xz"]
            yaw = math.atan2(approach[0] - x, approach[1] - z)
            index = int(lid.rsplit("_", 1)[1])
            build_forge_station(builder, x, z, yaw, landmark["radius_m"], landmark["height_m"], rng, lights, index)
    # Inlays.
    for aid, seal in (("walk.entry_landing", "gear"), ("walk.exit_pad", "compass")):
        area = areas.get(aid)
        circle = circle_of(area) if area else None
        if not circle:
            continue
        cx, cz, radius, _edge = circle
        if seal == "gear":
            seal_gear_dial(builder, cx, cz, radius * 0.56, 0.03, 16, 8)
        else:
            seal_ring_compass(builder, cx, cz, radius * 0.62, 0.03, 16)
    seal_wheel_dial(builder, center_x, center_z, 9.35, 0.03, 24)
    for area in layout["walkable_areas"]:
        if "polygon_xz" not in area or not area["id"].startswith("walk.station_"):
            continue
        polygon = area["polygon_xz"]
        cx, cz = polygon_center(polygon)
        add_ring_line(builder, cx, cz, 5.55, 0.14, y=0.03)
        add_ring_line(builder, cx, cz, 4.95, 0.07, y=0.034)
        add_tick_ring(builder, cx, cz, 5.05, 5.36, 16, 0.07, y=0.036)
        for vx, vz in polygon:
            add_disc_flat(builder, "Brass", cx + (vx - cx) * 0.84, cz + (vz - cz) * 0.84, 0.24, 0.035, 10)


def build_floor4(builder, layout, areas, rng, lights, info):
    add_abyss_below(builder, layout, -4.9)
    for _ in range(18):
        x = rng.uniform(-50, 80)
        z = rng.uniform(-56, 52)
        if near_walkable(layout, x, z, 1.2):
            continue
        add_molten_patch(builder, x, z, rng.uniform(1.8, 3.6), rng.uniform(1.2, 2.4), -4.82, rng, 14)
    placed, attempts = 0, 0
    while placed < 18 and attempts < 280:
        attempts += 1
        x = rng.uniform(-54, 84)
        z = rng.uniform(-58, 54)
        if near_walkable(layout, x, z, 2.6):
            continue
        height = rng.uniform(1.6, 5.0)
        size = rng.uniform(0.9, 1.7)
        mesh.add_loft(builder, "Rock", [
            (x, -4.86, z, size, size * 0.9),
            (x + rng.uniform(-0.3, 0.3), -4.86 + height * 0.6, z + rng.uniform(-0.3, 0.3), size * 0.62, size * 0.56),
            (x + rng.uniform(-0.5, 0.5), -4.86 + height, z + rng.uniform(-0.5, 0.5), size * 0.16, size * 0.14)],
            6, rng.uniform(0.0, 1.0), 0.24, rng)
        placed += 1
    heights = {"walk.entry_landing": (3.6, False), "walk.nave": (5.2, True), "walk.forge_apse": (5.8, True),
               "walk.nw_shrine": (3.6, False), "walk.ne_shrine": (3.6, False), "walk.south_chapel": (3.8, False),
               "walk.east_chapel": (3.6, False)}
    for index, area in enumerate(layout["walkable_areas"]):
        if "polygon_xz" in area:
            if area["id"] == "walk.exit_pad":
                continue
            h, big = heights.get(area["id"], (3.6, False))
            build_colonnade_circle(builder, index, area, layout, rng, lights, info, FLOOR_SKIRT_Y[4], h, big)
        else:
            build_corridor(builder, index, area, layout, rng, lights, info, 4, FLOOR_SKIRT_Y[4], rails=True)
    # Entry runner and arm guide strips.
    add_segment_box(builder, "Cloth", -23.6, 0.0, -11.8, 0.0, 2.6, 0.036, 0.014)
    for side in (-1, 1):
        add_segment_box(builder, "Brass", -23.6, side * 1.38, -11.8, side * 1.38, 0.12, 0.042, 0.016)
    for k in range(6):
        x = -22.4 + k * 1.9
        add_segment_box(builder, "Brass", x, -1.2, x, 1.2, 0.08, 0.044, 0.016)
    for aid, a, b in (("walk.forge_arm", (18, -26.5), (18, -34.5)),
                      ("walk.south_arm", (18, 27.5), (18, 37.5)),
                      ("walk.east_arm", (44.5, 2), (54.5, 2))):
        area = areas.get(aid)
        if not area:
            continue
        idx = layout["walkable_areas"].index(area)
        y = corridor_y(idx) + 0.026
        add_segment_box(builder, "Ember", a[0], a[1], b[0], b[1], 0.22, y, 0.014)
        dx, dz = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dz)
        nx, nz = -dz / length, dx / length
        for side in (-1, 1):
            add_segment_box(builder, "Brass", a[0] + nx * side * 1.3, a[1] + nz * side * 1.3,
                            b[0] + nx * side * 1.3, b[1] + nz * side * 1.3, 0.11, y + 0.003, 0.014)
    # Inlays.
    for aid, seal in (("walk.entry_landing", "gear"), ("walk.south_chapel", "compass"),
                      ("walk.east_chapel", "compass")):
        area = areas.get(aid)
        circle = circle_of(area) if area else None
        if not circle:
            continue
        cx, cz, radius, _edge = circle
        if seal == "gear":
            seal_gear_dial(builder, cx, cz, radius * 0.56, 0.03, 16, 8)
        else:
            seal_ring_compass(builder, cx, cz, radius * 0.6, 0.03, 12)
    for aid in ("walk.nw_shrine", "walk.ne_shrine"):
        area = areas.get(aid)
        circle = circle_of(area) if area else None
        if not circle:
            continue
        cx, cz, radius, _edge = circle
        add_ring_line(builder, cx, cz, 3.3, 0.12, y=0.03)
        add_ring_line(builder, cx, cz, 3.9, 0.07, y=0.034)
        add_tick_ring(builder, cx, cz, 3.95, 4.4, 16, 0.07, y=0.036)
    add_ring_line(builder, 18, -43, 7.6, 0.16, y=0.03)
    add_ring_line(builder, 18, -43, 8.4, 0.08, y=0.034)
    add_tick_ring(builder, 18, -43, 8.5, 9.1, 24, 0.08, y=0.036)
    build_forge_emblem(builder, 18, 2, 12.0)
    dress_nave_inlays(builder, 18, 2, 30.0)
    dress_forge_arena(builder, 18, 2, rng, lights)
    for block in layout["blockers"]:
        if "nave_column" in block["id"]:
            build_forge_column(builder, block, rng, lights, grand=True)
    for landmark in layout["landmarks"]:
        kind = landmark["kind"]
        x, z = landmark["position_xz"]
        approach = landmark["approach_xz"]
        if kind == "tyrant_anvil":
            build_tyrant_anvil(builder, x, z, landmark["radius_m"], landmark["height_m"], rng, lights, approach)
        elif kind == "forge_shrine":
            build_forge_shrine(builder, landmark, rng, lights)


def arena_anchor(cx, cz, screen_right, screen_up):
    return (cx + SCREEN_RIGHT[0] * screen_right + SCREEN_UP[0] * screen_up,
            cz + SCREEN_RIGHT[1] * screen_right + SCREEN_UP[1] * screen_up)


def build_piston_brazier(builder, x, z, rng, lights, height=3.25):
    """A compact furnace piston that reads in the left foreground below the task HUD."""
    mesh.add_loft(builder, "DarkStone", [(x, 0.0, z, 0.78, 0.72), (x, 0.24, z, 0.70, 0.66),
                                         (x, 0.46, z, 0.50, 0.46)], 8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, 0.56, 0.36, 0.065, 0.14, 8, math.pi / 8)
    mesh.add_loft(builder, "Stone", [(x, 0.42, z, 0.34, 0.34), (x, height * 0.72, z, 0.23, 0.23)], 8, math.pi / 8)
    for index in range(3):
        y = 0.86 + index * 0.52
        kit.add_band(builder, "Brass" if index != 1 else "Ember", x, z,
                     0.29 + 0.025 * index, y, 0.055, 0.13, 8, math.pi / 8)
    for side in (-1, 1):
        ox = SCREEN_RIGHT[0] * side * 0.52
        oz = SCREEN_RIGHT[1] * side * 0.52
        mesh.add_loft(builder, "DarkStone", [(x + ox, 0.2, z + oz, 0.17, 0.17),
                                             (x + ox, height * 0.72, z + oz, 0.13, 0.13)], 8, 0.39)
        mesh.add_taper(builder, "Brass", [(x + ox, height * 0.71, z + oz),
                                          (x + ox + SCREEN_RIGHT[0] * side * 0.16, height * 0.92,
                                           z + oz + SCREEN_RIGHT[1] * side * 0.16),
                                          (x + ox + SCREEN_RIGHT[0] * side * 0.36, height,
                                           z + oz + SCREEN_RIGHT[1] * side * 0.36)], [0.12, 0.09, 0.06], 6)
    mesh.add_loft(builder, "Brass", [(x, height * 0.70, z, 0.24, 0.24), (x, height * 0.82, z, 0.48, 0.48),
                                     (x, height * 0.91, z, 0.58, 0.58), (x, height * 0.96, z, 0.45, 0.45)],
                  8, math.pi / 8)
    mesh.add_loft(builder, "Ember", [(x, height * 0.92, z, 0.39, 0.39), (x, height * 0.98, z, 0.30, 0.30)],
                  8, 0.0)
    kit.add_flame_cluster(builder, x, height * 0.96, z, 1.38)
    lights.append((x, z, 1.35))


def build_rim_vent(builder, x, z, index):
    """Low slag grille around the arena rim; no tall obstruction over movement lanes."""
    angle = -0.55 + index * math.pi * 0.5
    mesh.add_loft(builder, "DarkStone", [(x, 0.0, z, 0.58, 0.52), (x, 0.20, z, 0.52, 0.46),
                                         (x, 0.34, z, 0.42, 0.36)], 8, 0.39)
    kit.add_band(builder, "Brass", x, z, 0.44, 0.23, 0.055, 0.12, 8, 0.39)
    for offset in (-0.22, 0.0, 0.22):
        ox = SCREEN_RIGHT[0] * offset
        oz = SCREEN_RIGHT[1] * offset
        mesh.add_box(builder, "Brass", (x + ox, 0.37, z + oz), (0.075, 0.055, 0.62), yaw=angle)
    mesh.add_box(builder, "Ember", (x, 0.35, z), (0.62, 0.03, 0.14), yaw=angle)
    kit.add_flame_cluster(builder, x, 0.38, z, 0.48)


def dress_forge_arena(builder, cx, cz, rng, lights):
    # The giant gear inlay is retained; two crisp outer rings turn it into a tyrant's engine dial.
    add_ring_line(builder, cx, cz, 10.72, 0.16, y=0.038)
    add_ring_line(builder, cx, cz, 10.12, 0.065, "Ember", y=0.041)
    add_tick_ring(builder, cx, cz, 10.80, 11.32, 24, 0.09, y=0.044)
    for index in range(16):
        angle = math.tau * index / 16 + math.pi / 16
        px, pz = cx + math.cos(angle) * 9.54, cz + math.sin(angle) * 9.54
        mesh.add_octahedron(builder, "Brass" if index % 4 else "Ember", (px, 0.10, pz), 0.10, 0.10)
        if index % 4 == 0:
            lights.append((px, pz, 0.42))
    # A colossal, partly buried cogwheel and chain form the right-hand furnace cathedral silhouette.
    gx, gz = arena_anchor(cx, cz, 6.48, -0.38)
    add_cogwheel(builder, (gx, 2.12, gz), SCREEN_RIGHT, 2.02, thickness=0.42, teeth=18,
                 rim="DarkStone", tooth="Brass", spoke="StoneLight", spokes=8, segments=26, hub="Brass")
    mesh.add_loft(builder, "DeepStone", [(gx, 0.0, gz, 1.28, 1.08), (gx, 0.28, gz, 1.08, 0.92),
                                         (gx, 0.52, gz, 0.70, 0.62)], 10, 0.31)
    kit.add_band(builder, "Brass", gx, gz, 0.82, 0.34, 0.075, 0.14, 10, 0.31)
    add_chain(builder, gx, 7.15, gz, 4.28, material="Brass", link=0.30, width=0.095)
    add_chain(builder, gx - 0.58 * SCREEN_RIGHT[0], 6.65, gz - 0.58 * SCREEN_RIGHT[1], 4.12,
              material="DarkStone", link=0.33, width=0.11)
    lights.append((gx - 0.4, gz, 0.95))
    # Left foreground piston warms the open half of the arena while respecting the HUD safe area.
    px, pz = arena_anchor(cx, cz, -5.72, -2.45)
    build_piston_brazier(builder, px, pz, rng, lights, height=3.12)
    for index in range(4):
        angle = math.tau * index / 4 + 0.62
        vx, vz = cx + math.cos(angle) * 10.04, cz + math.sin(angle) * 10.04
        build_rim_vent(builder, vx, vz, index)
        lights.append((vx, vz, 0.58))


# ---------------------------------------------------------------------------
# Ground vertex colours: road/paving mix plus baked warm lantern pools
# ---------------------------------------------------------------------------

def paint_ground(builder, layout, info, lights):
    vertices = builder.parts["Ground"]["vertices"]
    meta = info["meta"]
    roads = [(road["points_xz"], road["width_m"] * 0.5) for road in layout["roads"]]
    colors = []
    for index, (x, _y, z) in enumerate(vertices):
        corridor = index < len(meta) and meta[index] == "corridor"
        base_road = 0.94 if corridor else 0.0
        base_paving = 0.10 if corridor else 0.90
        noise = 0.90 + 0.07 * math.sin(x * 0.31 + z * 0.47) + 0.04 * math.cos(x * 0.63 - z * 0.39)
        road_w = 0.0
        for points, half in roads:
            distance = mesh.polyline_distance(x, z, points)
            if distance <= half:
                road_w = 1.0
                break
            road_w = max(road_w, max(0.0, 1.0 - (distance - half) / 1.1))
        road_strength = road_w * 0.95
        red = max(base_road, road_strength)
        blue = base_paving * noise * (1.0 - 0.9 * road_strength)
        warmth = 0.0
        for lx, lz, strength in lights:
            dx, dz = x - lx, z - lz
            warmth += strength * math.exp(-(dx * dx + dz * dz) / 46.0)
        colors.append((min(1.0, red), min(1.0, warmth * 0.95), max(0.0, min(1.0, blue)), 1.0))
    builder.ground_colors = colors


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def build(builder, layout, style, rng):
    floor = int(style["id"].rsplit("_", 1)[1])
    info = {"meta": []}
    lights = []
    areas = {area["id"]: area for area in layout["walkable_areas"]}
    if floor == 1:
        build_floor1(builder, layout, areas, rng, lights, info)
    elif floor == 2:
        build_floor2(builder, layout, areas, rng, lights, info)
    elif floor == 3:
        build_floor3(builder, layout, areas, rng, lights, info)
    else:
        build_floor4(builder, layout, areas, rng, lights, info)
    paint_ground(builder, layout, info, lights)
    return builder
