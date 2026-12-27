"""余火巡夜 landmark kit for the First Continent (Embermoon) map scenes.

All geometry is original procedural work built on map_scene primitives and the
compiled layout (landmark / blocker / occluder positions). Materials are palette
keys: the map kit textures Stone/StoneLight/DarkStone/DeepStone/Rock/RockLight/
Wood/Roof/Bark/Root, while Cloth/Flame/Ember/Rune/Star/Water/Lava/Brass stay
flat or emissive. Shape language follows the Art Bible: broken-moon notches,
pointed arch lintels, forked crowns and worn brass trim.
"""

import math

import map_scene as base

add_box = base.add_box
add_loft = base.add_loft
add_taper = base.add_taper
add_octahedron = base.add_octahedron
add_flat_polygon = base.add_flat_polygon
taper_geometry = base.taper_geometry

UP = (0.0, 1.0, 0.0)


# ---------------------------------------------------------------------------
# Shared primitives
# ---------------------------------------------------------------------------

def axis_right(yaw):
    return (math.cos(yaw), 0.0, -math.sin(yaw))


def axis_forward(yaw):
    return (math.sin(yaw), 0.0, math.cos(yaw))


def local_point(x, z, yaw, lx, lz):
    c, s = math.cos(yaw), math.sin(yaw)
    return (x + lx * c + lz * s, z - lx * s + lz * c)


def add_oriented_box(builder, material, center, half_u, half_v, half_w, u, v, w):
    cx, cy, cz = center
    vertices = []
    for sv in (-1, 1):
        for su in (-1, 1):
            for sw in (-1, 1):
                vertices.append((
                    cx + u[0] * half_u * su + v[0] * half_v * sv + w[0] * half_w * sw,
                    cy + u[1] * half_u * su + v[1] * half_v * sv + w[1] * half_w * sw,
                    cz + u[2] * half_u * su + v[2] * half_v * sv + w[2] * half_w * sw,
                ))
    faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    builder.add(material, vertices, faces)


def add_flat_ring(builder, material, x, z, inner, outer, y, sides=16, phase=0.0):
    vertices = []
    for ring_radius in (inner, outer):
        for index in range(sides):
            angle = phase + math.tau * index / sides
            vertices.append((x + math.cos(angle) * ring_radius, y, z + math.sin(angle) * ring_radius))
    faces = []
    for index in range(sides):
        nxt = (index + 1) % sides
        faces.append((index, nxt, sides + nxt, sides + index))
    builder.add(material, vertices, faces)


def add_flat_disc(builder, material, x, z, radius, y, sides=12, phase=0.0):
    add_flat_polygon(builder, material, [
        (x + math.cos(phase + math.tau * i / sides) * radius,
         z + math.sin(phase + math.tau * i / sides) * radius) for i in range(sides)], y)


def add_ring_wall(builder, material, x, z, outer, inner, y0, y1, sides=16, phase=0.0):
    """Closed annular prism (open top rim) so basins and well heads stay hollow."""
    loops = ((outer, y0), (outer, y1), (inner, y1), (inner, y0))
    vertices = []
    for radius, y in loops:
        for index in range(sides):
            angle = phase + math.tau * index / sides
            vertices.append((x + math.cos(angle) * radius, y, z + math.sin(angle) * radius))
    faces = []
    for loop in range(4):
        lower = loop * sides
        upper = ((loop + 1) % 4) * sides
        for index in range(sides):
            nxt = (index + 1) % sides
            faces.append((lower + index, lower + nxt, upper + nxt, upper + index))
    builder.add(material, vertices, faces)


def add_band(builder, material, x, z, radius, y, thickness=0.12, height=0.16, sides=8, phase=0.0):
    add_loft(builder, material, [
        (x, y, z, radius, radius),
        (x, y + height * 0.5, z, radius + thickness, radius + thickness),
        (x, y + height, z, radius, radius),
    ], sides, phase)


def add_square_band(builder, material, center, half, y, thickness=0.12, height=0.16):
    cx, cz = center
    add_box(builder, material, (cx, y + height * 0.5, cz), (half * 2 + thickness * 2, height, half * 2 + thickness * 2))


def add_crescent(builder, material, center, radius, yaw, thickness=0.15, depth=0.14, span=2.3, segments=9, taper=0.5):
    """Vertical crescent in the plane facing yaw, horns rising (cradle shape)."""
    cx, cy, cz = center
    normal = (math.sin(yaw), 0.0, math.cos(yaw))
    horiz = (math.cos(yaw), 0.0, -math.sin(yaw))
    for index in range(segments):
        t0 = -span * 0.5 + span * index / segments
        t1 = -span * 0.5 + span * (index + 1) / segments
        tm = (t0 + t1) * 0.5
        k = 1.0 - taper * (abs(tm) / (span * 0.5)) ** 2
        px = cx + horiz[0] * radius * math.sin(tm)
        py = cy - radius * math.cos(tm)
        pz = cz + horiz[2] * radius * math.sin(tm)
        radial = (horiz[0] * math.sin(tm), -math.cos(tm), horiz[2] * math.sin(tm))
        tangent = (horiz[0] * math.cos(tm), math.sin(tm), horiz[2] * math.cos(tm))
        half = radius * math.sin((t1 - t0) * 0.5) * 1.1
        add_oriented_box(builder, material, (px, py, pz), half, thickness * k, depth, tangent, radial, normal)


def add_crescent_flat(builder, material, x, y, z, radius, yaw=0.0, thickness=0.14, depth=0.14, span=2.3, segments=11, taper=0.45):
    """Crescent lying flat (readable from the top-down camera), opening toward yaw."""
    right = axis_right(yaw)
    forward = axis_forward(yaw)
    for index in range(segments):
        t0 = -span * 0.5 + span * index / segments
        t1 = -span * 0.5 + span * (index + 1) / segments
        tm = (t0 + t1) * 0.5
        k = 1.0 - taper * (abs(tm) / (span * 0.5)) ** 2
        # t=0 at the front (opening side); horns curve back around the circle
        px = x + forward[0] * radius * math.cos(tm) + right[0] * radius * math.sin(tm)
        pz = z + forward[2] * radius * math.cos(tm) + right[2] * radius * math.sin(tm)
        radial = (forward[0] * math.cos(tm) + right[0] * math.sin(tm), 0.0,
                  forward[2] * math.cos(tm) + right[2] * math.sin(tm))
        tangent = (-forward[0] * math.sin(tm) + right[0] * math.cos(tm), 0.0,
                   -forward[2] * math.sin(tm) + right[2] * math.cos(tm))
        half = radius * math.sin((t1 - t0) * 0.5) * 1.12
        add_oriented_box(builder, material, (px, y, pz), half, thickness * k, depth, tangent, radial, UP)


def add_pointed_arch(builder, material, keystone_material, x, y, z, half_span, rise, block=0.38, depth=0.56,
                     yaw=0.0, gem=None):
    """Two sloped lintel blocks meeting at an apex over a doorway; returns apex point."""
    right = axis_right(yaw)
    forward = axis_forward(yaw)
    length = math.hypot(half_span, rise)
    for side in (-1, 1):
        start = (x + right[0] * half_span * side, y, z + right[2] * half_span * side)
        end = (x, y + rise, z)
        u = ((end[0] - start[0]) / length, (end[1] - start[1]) / length, (end[2] - start[2]) / length)
        # perpendicular inside the arch plane
        v = (-u[1] * right[0], u[0], -u[1] * right[2])
        vl = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]) or 1.0
        v = (v[0] / vl, v[1] / vl, v[2] / vl)
        center = ((start[0] + end[0]) * 0.5, (start[1] + end[1]) * 0.5, (start[2] + end[2]) * 0.5)
        add_oriented_box(builder, material, center, length * 0.5, block * 0.5, depth * 0.5,
                         u, v, forward if abs(u[0] * forward[0] + u[2] * forward[2]) < 0.99 else right)
    apex = (x + forward[0] * (depth * 0.5 + 0.06), y + rise + 0.02, z + forward[2] * (depth * 0.5 + 0.06))
    add_oriented_box(builder, keystone_material, (x, y + rise + block * 0.2, z),
                     block * 0.5, block * 0.72, depth * 0.56 + 0.05, right, UP, forward)
    if gem:
        add_octahedron(builder, gem, (x + forward[0] * (depth * 0.56 + 0.12), y + rise + block * 0.2,
                                      z + forward[2] * (depth * 0.56 + 0.12)), block * 0.42, block * 0.72)
        add_octahedron(builder, gem, (x - forward[0] * (depth * 0.56 + 0.12), y + rise + block * 0.2,
                                      z - forward[2] * (depth * 0.56 + 0.12)), block * 0.42, block * 0.72)
    return apex


def add_lantern_head(builder, x, y, z, scale=1.0, fire="Flame", cap=True):
    add_octahedron(builder, fire, (x, y, z), 0.13 * scale, 0.22 * scale)
    if cap:
        add_loft(builder, "Brass", [(x, y + 0.08 * scale, z, 0.2 * scale, 0.2 * scale),
                                    (x, y + 0.18 * scale, z, 0.06 * scale, 0.06 * scale)], 6)
        add_loft(builder, "Brass", [(x, y - 0.12 * scale, z, 0.15 * scale, 0.15 * scale),
                                    (x, y - 0.18 * scale, z, 0.03 * scale, 0.03 * scale)], 6)


def add_hanging_banner(builder, x, y, z, width, height, yaw, emblem=True):
    normal = axis_forward(yaw)
    right = axis_right(yaw)
    tail = height * 0.18
    for offset in (0.035, -0.035):
        ox, oz = normal[0] * offset, normal[2] * offset
        points = [
            (x - right[0] * width * 0.5 + ox, y, z - right[2] * width * 0.5 + oz),
            (x + right[0] * width * 0.5 + ox, y, z + right[2] * width * 0.5 + oz),
            (x + right[0] * width * 0.5 + ox, y - height + tail, z + right[2] * width * 0.5 + oz),
            (x + ox, y - height, z + oz),
            (x - right[0] * width * 0.5 + ox, y - height + tail, z - right[2] * width * 0.5 + oz),
        ]
        builder.add("Cloth", points, [(0, 1, 2, 3, 4)])
    add_oriented_box(builder, "Brass", (x, y + 0.04, z), width * 0.58, 0.05, 0.055, right, UP, normal)
    # darker vertical fold stripe down the middle
    for offset in (0.045, -0.045):
        ox, oz = normal[0] * offset, normal[2] * offset
        points = [
            (x - right[0] * width * 0.13 + ox, y - 0.04, z - right[2] * width * 0.13 + oz),
            (x + right[0] * width * 0.13 + ox, y - 0.04, z + right[2] * width * 0.13 + oz),
            (x + right[0] * width * 0.13 + ox, y - height * 0.74, z + right[2] * width * 0.13 + oz),
            (x - right[0] * width * 0.13 + ox, y - height * 0.74, z - right[2] * width * 0.13 + oz),
        ]
        builder.add("ClothDark", points, [(0, 1, 2, 3)])
    if emblem:
        for offset in (0.06, -0.06):
            add_octahedron(builder, "Brass", (x + normal[0] * offset, y - height * 0.42, z + normal[2] * offset),
                           width * 0.17, width * 0.24)


def add_pennant(builder, x, y, z, height, yaw, material="Cloth", length=0.6):
    right = axis_right(yaw)
    add_taper(builder, "Wood", [(x, y - 0.05, z), (x, y + height, z)], [0.045, 0.028], 5)
    points = [
        (x, y + height * 0.92, z),
        (x, y + height * 0.68, z),
        (x + right[0] * length, y + height * 0.8, z + right[2] * length),
    ]
    builder.add(material, points, [(0, 1, 2)])
    add_octahedron(builder, "Brass", (x, y + height + 0.04, z), 0.06, 0.1)


def add_flame_cluster(builder, x, y, z, scale=1.0, fire="Flame", ember="Ember"):
    for index, (ox, oz, h, r) in enumerate([(0.0, 0.0, 0.62, 0.17), (0.12, 0.1, 0.4, 0.1), (0.0, 0.0, 0.34, 0.12)]):
        add_loft(builder, fire if index < 2 else ember, [
            (x + ox * scale, y, z + oz * scale, r * scale, r * scale),
            (x + ox * 1.25 * scale, y + h * 0.56 * scale, z + oz * 1.25 * scale, r * 0.6 * scale, r * 0.6 * scale),
            (x + ox * 1.45 * scale, y + h * scale, z + oz * 1.45 * scale, 0.02, 0.02),
        ], 4, index * 0.55)


def add_brazier(builder, x, z, height=1.15, scale=1.0, base_material="Stone", fire="Flame"):
    s = scale
    add_loft(builder, base_material, [
        (x, 0.0, z, 0.36 * s, 0.36 * s), (x, 0.16 * s, z, 0.32 * s, 0.32 * s),
        (x, 0.2 * s, z, 0.17 * s, 0.17 * s), (x, height * s, z, 0.12 * s, 0.12 * s),
        (x, (height + 0.08) * s, z, 0.24 * s, 0.24 * s)], 8, 0.4)
    add_band(builder, "Brass", x, z, 0.15 * s, height * s - 0.12 * s, 0.05 * s, 0.1 * s, 8, 0.4)
    add_loft(builder, "Brass", [
        (x, (height + 0.06) * s, z, 0.22 * s, 0.22 * s), (x, (height + 0.28) * s, z, 0.38 * s, 0.38 * s),
        (x, (height + 0.36) * s, z, 0.34 * s, 0.34 * s)], 8, 0.4)
    add_loft(builder, "Ember", [
        (x, (height + 0.3) * s, z, 0.28 * s, 0.28 * s), (x, (height + 0.38) * s, z, 0.2 * s, 0.2 * s)], 8, 0.0)
    add_flame_cluster(builder, x, (height + 0.34) * s, z, 1.0 * s, fire, "Ember")


def add_lantern_pillar(builder, x, z, height=2.5, base_material="StoneLight", fire="Flame", emblem=True):
    add_loft(builder, "Stone", [(x, 0.0, z, 0.44, 0.44), (x, 0.22, z, 0.38, 0.38), (x, 0.3, z, 0.26, 0.26)], 8, 0.4)
    add_loft(builder, base_material, [(x, 0.3, z, 0.2, 0.2), (x, height * 0.52, z, 0.16, 0.16)], 8, 0.4)
    add_band(builder, "Brass", x, z, 0.17, height * 0.52 - 0.04, 0.045, 0.12, 8, 0.4)
    add_loft(builder, base_material, [(x, height * 0.52, z, 0.13, 0.13), (x, height * 0.74, z, 0.11, 0.11)], 8, 0.4)
    add_box(builder, "Brass", (x, height * 0.74 + 0.05, z), (0.62, 0.08, 0.08))
    for side in (-1, 1):
        add_taper(builder, "Brass", [(x + side * 0.24, height * 0.74, z), (x + side * 0.3, height * 0.62, z)],
                  [0.025, 0.015], 4)
        add_lantern_head(builder, x + side * 0.3, height * 0.62 - 0.08, z, 0.85, fire)
    add_loft(builder, "Brass", [(x, height * 0.74, z, 0.14, 0.14), (x, height * 0.84, z, 0.04, 0.04)], 6)
    if emblem:
        add_crescent(builder, "Brass", (x, height * 0.86 + 0.16, z), 0.2, 0.0, 0.035, 0.05, 2.0, 5, 0.4)


def add_merlons_along(builder, material, a, b, y, size_along=0.58, depth=0.4, height=0.55, gap=0.5, skip=None):
    """Row of merlons from point a to b (xz), each a box centred on the line."""
    ax, az = a
    bx, bz = b
    length = math.hypot(bx - ax, bz - az)
    if length < size_along:
        return
    count = max(1, int(length / (size_along + gap)))
    step = length / count
    ux, uz = (bx - ax) / length, (bz - az) / length
    for index in range(count):
        t = (index + 0.5) * step
        px, pz = ax + ux * t, az + uz * t
        if skip and skip(px, pz):
            continue
        # box_geometry yaw: local x maps to world (cos, -sin); we need local x along (ux, uz)
        yaw = math.atan2(-uz, ux)
        add_box(builder, material, (px, y + height * 0.5, pz), (size_along, height, depth), yaw=yaw)


def add_merlons_rect(builder, material, cx, cz, half_x, half_z, y, size_along=0.58, depth=0.38, height=0.55,
                     gap=0.5, skip=None):
    add_merlons_along(builder, material, (cx - half_x, cz - half_z), (cx + half_x, cz - half_z), y,
                      size_along, depth, height, gap, skip)
    add_merlons_along(builder, material, (cx - half_x, cz + half_z), (cx + half_x, cz + half_z), y,
                      size_along, depth, height, gap, skip)
    add_merlons_along(builder, material, (cx - half_x, cz - half_z), (cx - half_x, cz + half_z), y,
                      depth, depth, height, gap, skip)
    add_merlons_along(builder, material, (cx + half_x, cz - half_z), (cx + half_x, cz + half_z), y,
                      depth, depth, height, gap, skip)


def add_stairs(builder, x, z, width, steps, step_height, step_depth, yaw, material="StoneLight"):
    """Steps climbing along +forward(yaw); first step begins at (x, z)."""
    forward = axis_forward(yaw)
    right = axis_right(yaw)
    for index in range(steps):
        t = (index + 0.5) * step_depth
        cx = x + forward[0] * t
        cz = z + forward[2] * t
        h = step_height * (index + 1)
        add_oriented_box(builder, material, (cx, h * 0.5, cz), step_depth * 0.5, h * 0.5, width * 0.5,
                         forward, UP, right)


# ---------------------------------------------------------------------------
# 余烬月城 landmarks
# ---------------------------------------------------------------------------

def add_fountain(builder, x, z, radius, rng):
    """不灭月泉：石砌台阶、16 边月池、旧铜缺月托起余烬。"""
    add_loft(builder, "Stone", [(x, 0.04, z, 3.55, 3.55), (x, 0.2, z, 3.55, 3.55), (x, 0.26, z, 3.3, 3.3)], 16)
    add_loft(builder, "StoneLight", [(x, 0.26, z, 3.16, 3.16), (x, 0.42, z, 3.12, 3.12), (x, 0.5, z, 2.98, 2.98)], 16)
    add_loft(builder, "Stone", [(x, 0.4, z, 2.96, 2.96), (x, 0.92, z, 2.88, 2.88)], 16)
    add_ring_wall(builder, "StoneLight", x, z, 2.9, 2.5, 0.9, 1.2, 16)
    add_ring_wall(builder, "Brass", x, z, 2.94, 2.9, 1.1, 1.22, 16)
    add_flat_disc(builder, "Water", x, z, 2.54, 1.02, 16)
    add_flat_ring(builder, "Rune", x, z, 1.78, 1.92, 1.045, 16)
    add_flat_ring(builder, "Rune", x, z, 0.95, 1.02, 1.045, 16)
    for index in range(8):
        angle = index * math.tau / 8 + 0.2
        add_octahedron(builder, "Brass", (x + math.cos(angle) * 2.7, 1.34, z + math.sin(angle) * 2.7),
                       0.13, 0.2)
    # central pedestal and brass crescent cradling the ember
    add_loft(builder, "Stone", [(x, 0.92, z, 1.08, 1.08), (x, 1.14, z, 1.0, 1.0), (x, 1.34, z, 0.86, 0.86),
                                (x, 1.86, z, 0.72, 0.72)], 10, 0.3)
    add_band(builder, "Brass", x, z, 0.86, 1.3, 0.06, 0.14, 10, 0.3)
    add_loft(builder, "StoneLight", [(x, 1.86, z, 0.84, 0.84), (x, 2.02, z, 0.78, 0.78)], 10, 0.3)
    add_crescent(builder, "Brass", (x, 3.38, z), 1.3, 0.0, 0.17, 0.2, 2.5, 11, 0.45)
    add_crescent_flat(builder, "Brass", x, 3.3, z, 1.15, math.pi * 0.5, 0.12, 0.16, 2.4, 11, 0.45)
    # floating ember: core flame, stars and orbiting shards
    add_flat_disc(builder, "Star", x, z, 0.5, 3.2, 8)
    add_octahedron(builder, "Ember", (x, 3.25, z), 0.36, 1.05)
    add_octahedron(builder, "Flame", (x, 3.36, z), 0.2, 0.62)
    add_octahedron(builder, "Star", (x, 3.95, z), 0.11, 0.22)
    for index in range(3):
        angle = index * math.tau / 3 + 0.5
        add_octahedron(builder, "Ember", (x + math.cos(angle) * 0.78, 3.3 + index * 0.12, z + math.sin(angle) * 0.78),
                       0.09, 0.18)
    # four lantern pillars on the diagonals
    for index in range(4):
        angle = index * math.tau / 4 + math.pi / 4
        px, pz = x + math.cos(angle) * 3.34, z + math.sin(angle) * 3.34
        add_loft(builder, "Stone", [(px, 0.04, pz, 0.34, 0.34), (px, 0.24, pz, 0.28, 0.28)], 8, 0.3)
        add_loft(builder, "StoneLight", [(px, 0.24, pz, 0.17, 0.17), (px, 1.36, pz, 0.13, 0.13)], 8, 0.3)
        add_band(builder, "Brass", px, pz, 0.145, 0.9, 0.045, 0.1, 8, 0.3)
        add_loft(builder, "Brass", [(px, 1.36, pz, 0.24, 0.24), (px, 1.5, pz, 0.2, 0.2), (px, 1.6, pz, 0.06, 0.06)], 8, 0.3)
        add_flame_cluster(builder, px, 1.44, pz, 0.72)


def add_keep(builder, x, z, radius, height, rng):
    """守夜堡：面向广场（+X）的城墙主堡，四角圆塔、中央尖顶与残月徽记。"""
    half_x = min(radius * 0.7, 3.5)
    half_z = min(radius * 0.76, 3.8)
    wall_h = height * 0.56
    base_y = 0.7
    add_box(builder, "StoneLight", (x, 0.35, z), (half_x * 2 + 1.2, 0.7, half_z * 2 + 1.2))
    add_box(builder, "Stone", (x, base_y + 1.2, z), (half_x * 2 + 0.3, 2.4, half_z * 2 + 0.3))
    add_box(builder, "Stone", (x, base_y + 2.4 + (wall_h - 2.4) * 0.5, z),
            (half_x * 2 - 0.2, wall_h - 2.4, half_z * 2 - 0.2))
    top_y = base_y + wall_h
    add_box(builder, "StoneLight", (x, top_y + 0.14, z), (half_x * 2 + 0.7, 0.28, half_z * 2 + 0.7))
    add_box(builder, "DarkStone", (x, top_y + 0.34, z), (half_x * 2 + 0.1, 0.12, half_z * 2 + 0.1))
    walk_y = top_y + 0.4

    def keep_out(cx, cz):
        return abs(cx - x) < 2.15 and abs(cz - z) < 2.15

    add_merlons_rect(builder, "Stone", x, z, half_x + 0.18, half_z + 0.18, walk_y, 0.62, 0.36, 0.55, 0.5, keep_out)
    # corner towers
    for ox, oz in ((-1, -1), (-1, 1), (1, -1), (1, 1)):
        tx, tz = x + ox * (half_x - 0.1), z + oz * (half_z - 0.1)
        add_loft(builder, "Stone", [(tx, 0.0, tz, 1.34, 1.34), (tx, 0.6, tz, 1.3, 1.3), (tx, 4.2, tz, 1.18, 1.18),
                                    (tx, 7.2, tz, 1.12, 1.12)], 8, 0.39)
        add_band(builder, "StoneLight", tx, tz, 1.2, 4.15, 0.12, 0.24, 8, 0.39)
        add_band(builder, "Brass", tx, tz, 1.13, 6.7, 0.06, 0.16, 8, 0.39)
        add_loft(builder, "StoneLight", [(tx, 7.2, tz, 1.34, 1.34), (tx, 7.5, tz, 1.34, 1.34)], 8, 0.39)
        add_loft(builder, "Roof", [(tx, 7.5, tz, 1.58, 1.58), (tx, 7.78, tz, 1.28, 1.28), (tx, 9.28, tz, 0.16, 0.16),
                                   (tx, 9.46, tz, 0.03, 0.03)], 8, 0.39)
        add_octahedron(builder, "Brass", (tx, 9.56, tz), 0.12, 0.26)
        if ox == 1:
            add_pennant(builder, tx, 9.56, tz, 0.95, 0.6 if oz < 0 else 2.3, "Cloth", 0.72)
        add_box(builder, "DarkStone", (tx + ox * 1.06, 5.2, tz), (0.14, 0.62, 0.2))
        add_box(builder, "DarkStone", (tx, 5.2, tz + oz * 1.06), (0.2, 0.62, 0.14))
    # central watch tower
    add_box(builder, "Stone", (x, top_y + 1.5, z), (3.1, 3.0, 3.1))
    add_box(builder, "StoneLight", (x, top_y + 3.06, z), (3.62, 0.26, 3.62))
    add_merlons_rect(builder, "Stone", x, z, 1.62, 1.62, top_y + 3.2, 0.56, 0.3, 0.48, 0.42)
    add_loft(builder, "Roof", [(x, top_y + 3.68, z, 3.6, 3.6), (x, top_y + 3.96, z, 3.3, 3.3),
                               (x, top_y + 6.4, z, 0.16, 0.16), (x, top_y + 6.58, z, 0.03, 0.03)], 4, math.pi / 4)
    roof_mid = top_y + 5.0
    add_crescent_flat(builder, "Brass", x, roof_mid + 0.34, z, 1.12, math.pi * 0.5, 0.13, 0.17, 2.45, 11, 0.45)
    add_crescent(builder, "Brass", (x + 0.62, roof_mid + 0.22, z), 0.95, math.pi * 0.5, 0.13, 0.14, 2.35, 9, 0.45)
    add_octahedron(builder, "Brass", (x, top_y + 6.62, z), 0.14, 0.3)
    # gatehouse on the plaza side (+X)
    gx = x + half_x + 0.48
    for side in (-1, 1):
        gz = z + side * 1.5
        add_box(builder, "Stone", (gx, 2.2, gz), (1.05, 4.4, 1.15))
        add_box(builder, "StoneLight", (gx, 4.5, gz), (1.3, 0.22, 1.4))
        add_loft(builder, "Roof", [(gx, 4.62, gz, 1.2, 1.2), (gx, 5.7, gz, 0.05, 0.05)], 4, math.pi / 4)
        add_octahedron(builder, "Brass", (gx, 5.76, gz), 0.09, 0.2)
        add_brazier(builder, gx + 0.95, gz + side * 0.55, 1.05, 0.92)
    add_pointed_arch(builder, "StoneLight", "StoneLight", gx, 2.75, z, 1.14, 1.25, 0.42, 0.62,
                     math.pi * 0.5, "Ember")
    add_box(builder, "DeepStone", (x + half_x + 0.12, 1.6, z), (0.22, 3.2, 2.1))
    for side in (-1, 1):
        add_box(builder, "Wood", (x + half_x + 0.2, 1.62, z + side * 0.5), (0.14, 2.7, 0.92))
        add_box(builder, "Brass", (x + half_x + 0.25, 2.2, z + side * 0.5), (0.1, 0.14, 0.96))
        add_box(builder, "Brass", (x + half_x + 0.25, 1.05, z + side * 0.5), (0.1, 0.14, 0.96))
        add_octahedron(builder, "Brass", (x + half_x + 0.32, 1.5, z + side * 0.28), 0.09, 0.14)
    for index in range(3):
        add_oriented_box(builder, "StoneLight", (gx + 0.72 + index * 0.34, 0.1 + index * 0.04, z),
                         0.18, 0.16 - index * 0.03, 1.75, axis_forward(math.pi * 0.5), UP, axis_right(math.pi * 0.5))
    # banners on the plaza face and sides
    for side in (-1, 1):
        add_hanging_banner(builder, x + half_x + 0.3, top_y - 0.3, z + side * 2.9, 0.85, 2.3, math.pi * 0.5)
    for side in (-1, 1):
        add_hanging_banner(builder, x - 0.4, top_y - 0.3, z + side * (half_z + 0.32), 0.8, 2.1, 0.0 if side > 0 else math.pi)
    # buttresses on the flanks
    for side in (-1, 1):
        add_box(builder, "Stone", (x - 1.2, 2.2, z + side * (half_z + 0.22)), (1.1, 3.6, 0.75))
        add_box(builder, "StoneLight", (x - 1.2, 4.1, z + side * (half_z + 0.22)), (1.25, 0.2, 0.85))


def add_market(builder, x, z, radius, rng):
    """东市：条纹棚布摊棚、成组货物、灯柱与靠墙木桶。"""
    yaw = 0.06
    stalls = [(-1.9, -2.55, 0.12), (2.0, -2.0, -0.14), (-0.5, 2.1, 0.05)]
    for index, (ox, oz, rot) in enumerate(stalls):
        sx, sz = local_point(x, z, yaw, ox, oz)
        add_stall(builder, sx, sz, rot, index, rng)
    # market lantern pillar on the plaza-facing side
    lx, lz = local_point(x, z, yaw, -3.5, 0.1)
    add_lantern_pillar(builder, lx, lz, 3.0, "StoneLight", "Flame")
    # notice board beside the pillar
    add_box(builder, "Stone", (lx + 0.62, 0.36, lz + 0.5), (0.4, 0.72, 0.4))
    add_box(builder, "Wood", (lx + 0.62, 1.28, lz + 0.5), (0.09, 1.2, 1.05), yaw=0.2)
    add_box(builder, "StoneLight", (lx + 0.62, 1.98, lz + 0.5), (0.2, 0.14, 1.2), yaw=0.2)
    for side in (-1, 0, 1):
        add_box(builder, "StoneLight", (lx + 0.68, 1.42 + (side % 2) * 0.2, lz + 0.5 + side * 0.26),
                (0.03, 0.42, 0.2), yaw=0.2)
    # barrels and crates stacked against the east wall
    bx, bz = local_point(x, z, yaw, 3.35, 3.7)
    add_barrel(builder, bx, bz, 0.36, 0.78)
    add_barrel(builder, bx + 0.62, bz + 0.32, 0.3, 0.66)
    add_crate(builder, bx - 0.62, bz + 0.2, 0.56, 0.5, 0.22)
    add_crate(builder, bx - 0.55, bz + 0.22, 0.4, 0.36, 0.42, yaw=0.5)
    add_crate(builder, local_point(x, z, yaw, 3.1, -3.9)[0], local_point(x, z, yaw, 3.1, -3.9)[1], 0.52, 0.46, 0.3)
    add_barrel(builder, *local_point(x, z, yaw, 2.45, -3.75), 0.3, 0.64)


def add_crate(builder, x, z, size, height, y=0.0, yaw=0.0):
    add_box(builder, "Wood", (x, y + height * 0.5, z), (size, height, size * 0.86), yaw=yaw)
    add_box(builder, "Brass", (x, y + height * 0.86, z), (size + 0.04, 0.06, size * 0.86 + 0.04), yaw=yaw)
    add_box(builder, "Brass", (x, y + height * 0.5, z), (size + 0.035, 0.07, size * 0.86 + 0.035), yaw=yaw)
    add_box(builder, "Stone", (x, y + height + 0.035, z), (size * 0.96, 0.07, size * 0.82), yaw=yaw)


def add_barrel(builder, x, z, radius, height):
    add_loft(builder, "Wood", [(x, 0.0, z, radius * 0.84, radius * 0.84), (x, height * 0.3, z, radius, radius),
                                (x, height * 0.7, z, radius, radius), (x, height, z, radius * 0.82, radius * 0.82)], 8, 0.39)
    for fraction in (0.2, 0.78):
        add_band(builder, "Brass", x, z, radius * 0.94, height * fraction - 0.04, 0.035, 0.09, 8, 0.39)


def add_stall(builder, x, z, yaw, variant, rng):
    width, depth = 3.0, 2.1
    add_box(builder, "Wood", (x, 0.07, z), (width + 0.2, 0.14, depth + 0.2), yaw=yaw)
    front_y, back_y = 2.45, 2.1
    for lx in (-width * 0.5 + 0.1, width * 0.5 - 0.1):
        for lz, post_h in ((-depth * 0.5 + 0.1, front_y), (depth * 0.5 - 0.1, back_y)):
            px, pz = local_point(x, z, yaw, lx, lz)
            add_box(builder, "Wood", (px, post_h * 0.5, pz), (0.13, post_h, 0.13), yaw=yaw)
    add_oriented_box(builder, "Wood", (x, 2.28, z), 0.05, 0.05, depth * 0.5, axis_right(yaw), UP, axis_forward(yaw))
    # striped awning sloping toward the plaza side (local -z)
    forward = axis_forward(yaw)
    right = axis_right(yaw)
    run = depth + 0.5
    u_axis = (forward[0] * run, back_y - front_y, forward[2] * run)
    ul = math.sqrt(sum(c * c for c in u_axis))
    u = tuple(c / ul for c in u_axis)
    v = (-u[1] * forward[0], u[0], -u[1] * forward[2])
    vl = math.sqrt(sum(c * c for c in v)) or 1.0
    v = tuple(c / vl for c in v)
    stripes = 6
    for index in range(stripes):
        lx = -width * 0.5 - 0.12 + (width + 0.24) * (index + 0.5) / stripes
        width_stripe = (width + 0.24) / stripes
        cx, cz = local_point(x, z, yaw, lx, 0.0)
        cy = (front_y + back_y) * 0.5 - 0.02
        add_oriented_box(builder, "Cloth" if index % 2 == 0 else "ClothDark", (cx, cy, cz),
                         width_stripe * 0.5, 0.035, ul * 0.5, right, v, u)
    # scalloped valance along the front edge
    for index in range(stripes):
        lx = -width * 0.5 - 0.12 + (width + 0.24) * (index + 0.5) / stripes
        px, pz = local_point(x, z, yaw, lx, -depth * 0.5 - 0.26)
        add_oriented_box(builder, "Cloth" if index % 2 == 0 else "ClothDark",
                         (px, front_y - 0.13, pz), (width + 0.24) / stripes * 0.46, 0.13, 0.02, right, UP, forward)
    # counter and goods
    cx, cz = local_point(x, z, yaw, 0.0, -depth * 0.18)
    add_box(builder, "Wood", (cx, 0.56, cz), (width * 0.78, 0.72, 0.7), yaw=yaw)
    add_box(builder, "Cloth", (cx, 0.94, cz), (width * 0.8, 0.04, 0.74), yaw=yaw)
    for gx, kind in ((-0.9, "jar"), (-0.3, "crate"), (0.35, "sack"), (0.95, "trinket")):
        px, pz = local_point(x, z, yaw, gx, -depth * 0.18)
        if kind == "jar":
            add_loft(builder, "StoneLight", [(px, 0.96, pz, 0.12, 0.12), (px, 1.1, pz, 0.19, 0.19),
                                              (px, 1.26, pz, 0.13, 0.13), (px, 1.32, pz, 0.06, 0.06)], 8)
            add_band(builder, "Brass", px, pz, 0.14, 1.24, 0.03, 0.07, 8)
        elif kind == "crate":
            add_crate(builder, px, pz, 0.34, 0.26, 0.96, yaw=yaw + 0.2)
        elif kind == "sack":
            add_loft(builder, "StoneLight", [(px, 0.96, pz, 0.16, 0.14), (px, 1.12, pz, 0.2, 0.18),
                                              (px, 1.25, pz, 0.07, 0.06)], 7, 0.4)
        else:
            add_octahedron(builder, "Brass", (px, 1.16, pz), 0.15, 0.24)
            add_octahedron(builder, "Ember", (px + 0.26, 1.08, pz + 0.08), 0.07, 0.14)
    # goods laid on the ground beside the stall
    side_x, side_z = local_point(x, z, yaw, width * 0.5 + 0.42, -0.1)
    add_barrel(builder, side_x, side_z, 0.26, 0.58)
    # hanging lantern and pennant
    lx, lz = local_point(x, z, yaw, width * 0.5 - 0.1, -depth * 0.5 - 0.3)
    add_lantern_head(builder, lx, front_y - 0.16, lz, 0.85)
    if variant == 1:
        tx, tz = local_point(x, z, yaw, width * 0.5 - 0.1, depth * 0.5 - 0.1)
        add_pennant(builder, tx, back_y, tz, 1.0, 0.8, "Cloth", 0.62)


def add_portal_court(builder, x, z, radius, rng):
    """界门广场：同心石台、符文环、六座界塔与六座尖拱门环绕六座传送门。"""
    outer = radius * 0.94
    add_flat_disc(builder, "Paving", x, z, outer, 0.045, 28)
    add_ring_wall(builder, "StoneLight", x, z, outer * 1.045, outer * 0.99, 0.03, 0.21, 28)
    add_flat_ring(builder, "Rune", x, z, 2.5, 2.86, 0.06, 28)
    add_flat_ring(builder, "Brass", x, z, 1.42, 1.55, 0.06, 20)
    add_flat_disc(builder, "Star", x, z, 0.62, 0.065, 12)
    add_flat_ring(builder, "Rune", x, z, 3.3, 3.4, 0.06, 28)
    # inner ring: six rune monoliths
    for index in range(6):
        angle = index * math.tau / 6
        mx, mz = x + math.cos(angle) * 1.95, z + math.sin(angle) * 1.95
        add_box(builder, "Stone", (mx, 0.16, mz), (0.7, 0.24, 0.7), yaw=-angle)
        add_loft(builder, "StoneLight", [(mx, 0.28, mz, 0.36, 0.36), (mx, 1.3, mz, 0.3, 0.3), (mx, 2.3, mz, 0.2, 0.2),
                                         (mx, 2.48, mz, 0.04, 0.04)], 4, math.pi / 4 + angle)
        for k in range(2):
            glyph_y = 1.0 + k * 0.62
            add_box(builder, "Rune", (mx, glyph_y, mz), (0.2, 0.12, 0.5), yaw=-angle)
            add_box(builder, "Rune", (mx, glyph_y, mz), (0.5, 0.12, 0.2), yaw=-angle)
        add_octahedron(builder, "Brass", (mx, 2.56, mz), 0.12, 0.24)
        add_octahedron(builder, "Rune", (mx, 2.7, mz), 0.07, 0.16)
    # middle ring: six braziers
    for index in range(6):
        angle = index * math.tau / 6
        bx, bz = x + math.cos(angle) * 3.42, z + math.sin(angle) * 3.42
        add_brazier(builder, bx, bz, 1.05, 0.82)
    # outer ring: six pointed arches between the portals
    for index in range(6):
        angle = index * math.tau / 6
        px, pz = x + math.cos(angle) * 5.3, z + math.sin(angle) * 5.3
        yaw = angle + math.pi * 0.5
        right = axis_right(yaw)
        for side in (-1, 1):
            qx = px + right[0] * side * 0.95
            qz = pz + right[2] * side * 0.95
            add_box(builder, "Stone", (qx, 1.25, qz), (0.46, 2.5, 0.5), yaw=yaw)
            add_box(builder, "StoneLight", (qx, 0.18, qz), (0.6, 0.36, 0.64), yaw=yaw)
            add_box(builder, "StoneLight", (qx, 2.6, qz), (0.58, 0.2, 0.62), yaw=yaw)
            add_box(builder, "Brass", (qx, 1.52, qz), (0.5, 0.1, 0.54), yaw=yaw)
        add_pointed_arch(builder, "Stone", "StoneLight", px, 2.7, pz, 0.98, 1.05, 0.38, 0.5, yaw, "Rune")


def add_city_wall(builder, layout, style, rng):
    """余烬月城城墙：沿安全区八边形外沿的烟灰石墙、城垛、扶壁与八座角楼。"""
    polygon = layout["safe_zone"]["polygon_xz"]
    area = 0.0
    for index in range(len(polygon)):
        x0, z0 = polygon[index]
        x1, z1 = polygon[(index + 1) % len(polygon)]
        area += x0 * z1 - x1 * z0
    sign = 1.0 if area > 0 else -1.0
    offset = 0.62
    offset_points = []
    count = len(polygon)
    for index in range(count):
        px, pz = polygon[index]
        prev_x, prev_z = polygon[(index - 1) % count]
        next_x, next_z = polygon[(index + 1) % count]
        normals = []
        for ax, az, bx, bz in ((prev_x, prev_z, px, pz), (px, pz, next_x, next_z)):
            dx, dz = bx - ax, bz - az
            length = math.hypot(dx, dz) or 1.0
            normals.append((dz / length * sign, -dx / length * sign))
        nx, nz = normals[0][0] + normals[1][0], normals[0][1] + normals[1][1]
        nl = math.hypot(nx, nz) or 1.0
        nx, nz = nx / nl, nz / nl
        offset_points.append((px + nx * offset / max(0.72, (nx * normals[0][0] + nz * normals[0][1])),
                              pz + nz * offset / max(0.72, (nx * normals[0][0] + nz * normals[0][1]))))
    gate_openings = {0: 4.3, 4: 4.3}  # edge 0 is the north wall (portal court side), edge 4 the south main gate
    wall_h = 2.9
    for index in range(count):
        ax, az = offset_points[index]
        bx, bz = offset_points[(index + 1) % count]
        _add_wall_run(builder, ax, az, bx, bz, wall_h, gate_openings.get(index, 0.0), rng)
    # corner towers (with braziers) and gate towers
    for index, (px, pz) in enumerate(offset_points):
        is_gate_side = index in (0, 1, 4, 5)
        add_wall_tower(builder, px, pz, 1.95, 4.6 if is_gate_side else 4.3, index, rng)
    for gx, gz in ((-5.15, offset_points[0][1]), (5.15, offset_points[0][1]),
                   (-5.15, offset_points[4][1]), (5.15, offset_points[4][1])):
        add_box(builder, "Stone", (gx, 2.2, gz), (2.0, 4.4, 2.0))
        add_box(builder, "StoneLight", (gx, 0.35, gz), (2.3, 0.7, 2.3))
        add_box(builder, "StoneLight", (gx, 4.5, gz), (2.3, 0.24, 2.3))
        add_merlons_rect(builder, "Stone", gx, gz, 0.9, 0.9, 4.62, 0.5, 0.3, 0.45, 0.36)
        add_brazier(builder, gx, gz, 1.2, 1.05)
        add_hanging_banner(builder, gx, 3.9, gz + 1.02, 1.05, 2.5, 0.0)


def _add_wall_run(builder, ax, az, bx, bz, wall_h, gap, rng):
    dx, dz = bx - ax, bz - az
    length = math.hypot(dx, dz)
    if length < 0.5:
        return
    ux, uz = dx / length, dz / length
    yaw = math.atan2(-uz, ux)
    spans = [(0.0, length)]
    if gap > 0 and length > gap + 2.0:
        mid = length * 0.5
        spans = [(0.0, mid - gap * 0.5), (mid + gap * 0.5, length)]
    for start, end in spans:
        run = end - start
        if run < 0.6:
            continue
        mx = ax + ux * (start + end) * 0.5
        mz = az + uz * (start + end) * 0.5
        add_box(builder, "Stone", (mx, 0.35 + (wall_h - 0.35) * 0.5, mz), (run, wall_h - 0.35, 0.9), yaw=yaw)
        add_box(builder, "StoneLight", (mx, 0.24, mz), (run + 0.02, 0.48, 1.24), yaw=yaw)
        add_box(builder, "StoneLight", (mx, wall_h + 0.08, mz), (run + 0.02, 0.16, 1.16), yaw=yaw)
        add_box(builder, "DarkStone", (mx, wall_h + 0.18, mz), (run - 0.1, 0.06, 0.8), yaw=yaw)
        add_merlons_along(builder, "Stone", (ax + ux * start, az + uz * start), (ax + ux * end, az + uz * end),
                          wall_h + 0.16, 0.62, 0.34, 0.5, 0.46)
        # buttresses projecting outside the wall
        piers = max(1, int(round(run / 4.6)))
        for index in range(piers):
            t = (index + 0.5) / piers
            px = ax + ux * (start + run * t) + uz * 0.52
            pz = az + uz * (start + run * t) - ux * 0.52
            add_box(builder, "Stone", (px, 1.05, pz), (0.86, 2.1, 0.62), yaw=yaw)
            add_box(builder, "StoneLight", (px, 2.16, pz), (0.98, 0.14, 0.72), yaw=yaw)


def add_wall_tower(builder, x, z, half, height, index, rng):
    add_box(builder, "Stone", (x, height * 0.5, z), (half * 2, height, half * 2))
    add_box(builder, "StoneLight", (x, 0.32, z), (half * 2 + 0.34, 0.64, half * 2 + 0.34))
    add_box(builder, "StoneLight", (x, height + 0.12, z), (half * 2 + 0.32, 0.24, half * 2 + 0.32))
    add_box(builder, "DarkStone", (x, height + 0.26, z), (half * 2 - 0.1, 0.06, half * 2 - 0.1))
    add_merlons_rect(builder, "Stone", x, z, half - 0.06, half - 0.06, height + 0.26, 0.56, 0.32, 0.5, 0.44)
    add_box(builder, "DarkStone", (x, height * 0.62, z), (0.2, 0.72, 0.2))
    add_brazier(builder, x, z, 1.3, 1.1)
    if index % 2 == 0:
        add_pennant(builder, x + half * 0.62, 0.0, z, 4.9, index * 0.7, "Cloth", 0.6)


def add_camp_props(builder, layout, style, rng):
    polygon = layout["safe_zone"]["polygon_xz"]
    min_x = min(p[0] for p in polygon)
    max_x = max(p[0] for p in polygon)
    min_z = min(p[1] for p in polygon)
    max_z = max(p[1] for p in polygon)
    inset = 2.4
    biome = style.get("biome", "wild")
    for px, pz in ((min_x + inset, min_z + inset), (max_x - inset, min_z + inset),
                   (min_x + inset, max_z - inset), (max_x - inset, max_z - inset)):
        if biome == "city":
            add_lantern_pillar(builder, px, pz, 2.7, "StoneLight", "Flame")
        else:
            add_brazier(builder, px, pz, 1.1, 0.95)
    if biome == "city":
        return
    # supply crates, casks and a firewood stack gathered around the corner braziers
    for (cx, cz), facing in (((min_x + inset, min_z + inset), (1, 1)),
                             ((max_x - inset, max_z - inset), (-1, -1))):
        add_crate(builder, cx + 1.05 * facing[0], cz + 0.35 * facing[1], 0.56, 0.52, 0.0, rng.uniform(0, 0.5))
        add_crate(builder, cx + 1.12 * facing[0], cz + 0.42 * facing[1], 0.4, 0.36, 0.52, rng.uniform(0.3, 0.9))
        add_barrel(builder, cx + 0.45 * facing[0], cz + 1.05 * facing[1], 0.34, 0.74)
        add_barrel(builder, cx + 1.25 * facing[0], cz + 1.25 * facing[1], 0.27, 0.6)
        for k in range(4):
            add_taper(builder, "Wood", [(cx - 0.9 * facing[0], 0.5 - k * 0.11, cz + 0.5 * facing[1] + k * 0.06),
                                        (cx - 1.45 * facing[0], 0.5 - k * 0.11, cz + 0.95 * facing[1] + k * 0.06)],
                      [0.09, 0.08], 5)
        add_loft(builder, "ClothDark", [(cx + 0.9 * facing[0], 0.42, cz - 0.25 * facing[1], 0.3, 0.26),
                                        (cx + 0.9 * facing[0], 0.72, cz - 0.25 * facing[1], 0.2, 0.18),
                                        (cx + 0.9 * facing[0], 0.86, cz - 0.25 * facing[1], 0.05, 0.05)], 7, 0.4)


# ---------------------------------------------------------------------------
# 野外与副本共用地标
# ---------------------------------------------------------------------------

def add_shrine(builder, x, z, radius, height, rng, glowing="Rune"):
    """石祠：三级石台、四柱歇山尖顶、铜龛与供品。"""
    r = max(radius * 0.86, 1.0)
    add_box(builder, "Stone", (x, 0.14, z), (r * 2.5, 0.28, r * 2.3))
    add_box(builder, "StoneLight", (x, 0.34, z), (r * 2.15, 0.16, r * 2.0))
    add_box(builder, "Stone", (x, 0.52, z), (r * 1.85, 0.2, r * 1.72))
    h = max(height * 0.62, 1.8)
    for sx in (-1, 1):
        for sz in (-1, 1):
            px, pz = x + sx * r * 0.7, z + sz * r * 0.64
            add_box(builder, "StoneLight", (px, 0.62 + (h - 0.62) * 0.5, pz), (0.27, h - 0.62, 0.27))
            add_box(builder, "Stone", (px, 0.82, pz), (0.36, 0.24, 0.36))
            add_box(builder, "Brass", (px, h - 0.14, pz), (0.33, 0.1, 0.33))
            add_box(builder, "StoneLight", (px, h + 0.04, pz), (0.4, 0.14, 0.4))
    # gabled roof with ridge and upturned brass tips
    ridge_half = r * 0.88
    rise = 0.72
    yaw = 0.0
    run = r * 0.86
    u = (0.0, rise, run)
    ul = math.sqrt(sum(c * c for c in u))
    u = tuple(c / ul for c in u)
    v = (-u[1], u[0], 0.0)
    vl = math.sqrt(sum(c * c for c in v)) or 1.0
    v = tuple(c / vl for c in v)
    for side in (-1, 1):
        add_oriented_box(builder, "Roof", (x, h + 0.18 + rise * 0.5, z + side * run * 0.5),
                         ridge_half, 0.11, ul * 0.5, axis_right(yaw), v, (u[0], u[1], u[2] * side))
    add_box(builder, "StoneLight", (x, h + 0.24 + rise, z), (ridge_half * 2 + 0.2, 0.18, 0.26))
    for side in (-1, 1):
        add_octahedron(builder, "Brass", (x + side * (ridge_half + 0.12), h + 0.36 + rise, z), 0.12, 0.26)
    add_crescent(builder, "Brass", (x, h + 0.62 + rise, z + 0.18), 0.34, 0.0, 0.06, 0.07, 2.2, 7, 0.45)
    # inner niche with glowing bowl
    add_box(builder, "DeepStone", (x, 1.06, z), (r * 0.82, 1.12, r * 0.76))
    add_box(builder, "StoneLight", (x, 1.74, z), (r * 1.0, 0.2, r * 0.9))
    add_loft(builder, "Brass", [(x, 1.84, z, 0.42, 0.42), (x, 2.06, z, 0.56, 0.56), (x, 2.2, z, 0.5, 0.5)], 10, 0.3)
    add_loft(builder, glowing, [(x, 2.16, z, 0.4, 0.4), (x, 2.26, z, 0.28, 0.28)], 10, 0.0)
    add_flame_cluster(builder, x, 2.2, z, 0.95, glowing, glowing)
    # offering stones and cloth strips
    for side in (-1, 1):
        add_box(builder, "StoneLight", (x + side * r * 0.95, 0.62, z - r * 1.02), (0.46, 0.5, 0.4), yaw=0.3 * side)
        add_octahedron(builder, glowing, (x + side * r * 0.95, 0.98, z - r * 1.02), 0.1, 0.18)
        add_box(builder, "Cloth", (x + side * r * 0.7, h - 0.68, z - r * 0.64 - 0.02), (0.22, 0.9, 0.04))
        add_box(builder, "ClothDark", (x + side * r * 0.7, h - 0.9, z - r * 0.64 - 0.03), (0.26, 0.12, 0.05))


def add_mausoleum(builder, x, z, radius, height, rng, material="Stone", biome="crypt", glowing="Rune"):
    """寝陵：扶壁石室、尖拱门洞、赤陶双坡顶与脊饰。"""
    w = max(radius * 1.55, 3.4)
    d = max(radius * 1.85, 4.2)
    h = max(height * 0.5, 2.6)
    add_box(builder, "StoneLight", (x, 0.16, z), (w + 1.3, 0.32, d + 1.3))
    add_box(builder, "StoneLight", (x, 0.42, z), (w + 0.8, 0.2, d + 0.8))
    add_box(builder, material, (x, 0.52 + h * 0.5, z), (w, h, d))
    add_box(builder, "StoneLight", (x, 0.52 + h + 0.14, z), (w + 0.6, 0.28, d + 0.6))
    # pilasters and buttresses
    for sx in (-1, 1):
        add_box(builder, material, (x + sx * (w * 0.5 + 0.16), 0.52 + h * 0.42, z - d * 0.28), (0.5, h * 0.84, 0.8))
        add_box(builder, "StoneLight", (x + sx * (w * 0.5 + 0.16), 0.52 + h * 0.86, z - d * 0.28), (0.62, 0.16, 0.92))
        add_box(builder, material, (x + sx * (w * 0.5 + 0.16), 0.52 + h * 0.42, z + d * 0.28), (0.5, h * 0.84, 0.8))
        add_box(builder, "StoneLight", (x + sx * (w * 0.5 + 0.16), 0.52 + h * 0.86, z + d * 0.28), (0.62, 0.16, 0.92))
    # gabled roof (ridge along z)
    base_y = 0.52 + h + 0.28
    run = w * 0.5 + 0.65
    rise = height * 0.5
    length = d + 0.9
    u = (run, rise, 0.0)
    ul = math.sqrt(sum(c * c for c in u))
    ux, uy = u[0] / ul, u[1] / ul
    for side in (-1, 1):
        add_oriented_box(builder, "Roof", (x + side * run * 0.5, base_y + rise * 0.5, z),
                         ul * 0.5, 0.12, length * 0.5, (ux * side, uy, 0.0), (-uy * side, ux, 0.0), (0.0, 0.0, 1.0))
    add_box(builder, "StoneLight", (x, base_y + rise + 0.12, z), (0.3, 0.2, length + 0.24))
    for side in (-1, 1):
        add_octahedron(builder, "Brass", (x, base_y + rise + 0.3, z + side * (length * 0.5 + 0.1)), 0.14, 0.32)
        add_oriented_box(builder, "StoneLight", (x, base_y + 0.1, z + side * (length * 0.5 + 0.02)),
                         run * 0.96, 0.3, 0.12, (1.0, 0.0, 0.0), UP, (0.0, 0.0, 1.0))
    # front (+z) doorway with pointed arch
    fz = z + d * 0.5
    add_pointed_arch(builder, "StoneLight", "StoneLight", x, base_y - 0.22, fz + 0.04, 0.95, 0.95, 0.34, 0.4, 0.0, glowing)
    add_box(builder, "DeepStone", (x, 0.52 + h * 0.36, fz + 0.03), (1.5, h * 0.72, 0.16))
    for side in (-1, 1):
        add_box(builder, "Wood", (x + side * 0.35, 0.52 + h * 0.34, fz + 0.1), (0.62, h * 0.62, 0.1))
        add_box(builder, "Brass", (x + side * 0.35, 0.52 + h * 0.5, fz + 0.14), (0.66, 0.1, 0.08))
        add_box(builder, material, (x + side * w * 0.34, 0.52 + h * 0.5, fz + 0.06), (0.4, h * 0.96, 0.14))
    # skull ornament above the door and flanking braziers
    add_octahedron(builder, "Bone", (x, base_y - 0.34, fz + 0.24), 0.24, 0.42)
    for side in (-1, 1):
        add_taper(builder, "Bone", [(x + side * 0.12, base_y - 0.26, fz + 0.24),
                                    (x + side * 0.42, base_y - 0.02, fz + 0.26)], [0.07, 0.025], 5)
        add_brazier(builder, x + side * (w * 0.5 - 0.3), fz + 0.85, 0.95, 0.78, "Stone", "Flame" if glowing == "Rune" else glowing)
    # steps
    for index in range(2):
        add_box(builder, "StoneLight", (x, 0.1 + index * 0.13, fz + 1.1 + (1 - index) * 0.26),
                (w * 0.5, 0.16 + index * 0.26, 0.3))
    if biome == "frost":
        # icicles hanging from the eaves
        for side in (-1, 1):
            for k in (-1, 0, 1):
                px = x + side * (w * 0.5 + 0.52)
                pz = z + k * length * 0.27
                drop = 0.8 - 0.2 * abs(k)
                add_taper(builder, "Ice", [(px, base_y - 0.06, pz), (px, base_y - 0.06 - drop, pz)], [0.16, 0.015], 5)


def add_shipwreck(builder, x, z, radius, height, rng, yaw=0.35):
    """沉舟残骸：肋骨架、残舷板、断桅破帆与铜灯。"""
    c, s = math.cos(yaw), math.sin(yaw)

    def wp(lx, lz, y):
        return (x + lx * c + lz * s, y, z - lx * s + lz * c)

    length = radius * 2.0
    stations = 9
    for index in range(stations):
        t = (index / (stations - 1.0)) * 2.0 - 1.0
        cx = t * length * 0.46
        half_w = math.sqrt(max(0.06, 1.0 - t * t * 0.86)) * radius * 0.5
        height_side = (1.15 if t < 0.35 else 1.15 * max(0.35, 1.0 - (t - 0.35) * 0.8))
        for side in (-1, 1):
            add_taper(builder, "Wood", [
                wp(cx, side * half_w * 0.34, 0.12),
                wp(cx + 0.12, side * half_w * 0.78, 0.55 * height_side),
                wp(cx + 0.26, side * half_w, 1.02 * height_side),
            ], [0.17, 0.15, 0.12], 5)
    # keel
    add_taper(builder, "Wood", [wp(-length * 0.5, 0.0, 0.2), wp(-length * 0.2, 0.0, 0.08), wp(length * 0.34, 0.0, 0.1),
                                wp(length * 0.52, 0.0, 0.55)], [0.2, 0.23, 0.2, 0.1], 6)
    # partial planking strakes along both sides
    for side in (-1, 1):
        for level, (lo, hi, rad) in enumerate(((-0.85, 0.3, 0.12), (-0.3, 0.22, 0.115))):
            points = []
            radii = []
            for k in range(6):
                t = lo + (hi - lo) * k / 5.0
                cx = t * length * 0.46
                half_w = math.sqrt(max(0.06, 1.0 - t * t * 0.86)) * radius * 0.5
                height_side = (1.15 if t < 0.35 else 1.15 * max(0.35, 1.0 - (t - 0.35) * 0.8))
                points.append(wp(cx, side * half_w * (0.62 + 0.34 * level), (0.38 + 0.56 * level) * height_side))
                radii.append(rad)
            add_taper(builder, "Wood", points, radii, 5)
    # broken mast, yard and tattered sail
    mast_base = wp(-length * 0.08, 0.0, 0.15)
    mast_top = wp(-length * 0.08 + 0.5, 0.3, height * 0.98)
    add_taper(builder, "Wood", [mast_base, wp(-length * 0.08 + 0.16, 0.1, height * 0.55), mast_top],
              [0.24, 0.19, 0.12], 7)
    add_taper(builder, "Wood", [wp(-length * 0.08 + 0.3, -radius * 0.5, height * 0.7),
                                wp(-length * 0.08 + 0.44, radius * 0.52, height * 0.76)], [0.1, 0.085], 6)
    for lx0, lx1, drop, mat in ((-0.38, -0.14, 0.95, "Cloth"), (-0.1, 0.16, 1.35, "Cloth"),
                                 (0.2, 0.46, 0.72, "ClothDark")):
        y_top = height * 0.74
        pts = [wp(-length * 0.08 + 0.34 + (lx0 + lx1) * 0.5 * c, (lx0 + lx1) * 0.5 * 0.5, y_top),
               wp(-length * 0.08 + 0.4, lx0, y_top - drop * 0.3), wp(-length * 0.08 + 0.46, lx1, y_top - drop * 0.26),
               wp(-length * 0.08 + 0.5, lx1 * 0.9, y_top - drop), wp(-length * 0.08 + 0.46, (lx0 + lx1) * 0.5, y_top - drop * 0.76),
               wp(-length * 0.08 + 0.42, lx0 * 0.9, y_top - drop * 0.92)]
        builder.add(mat, pts, [(0, 1, 4), (0, 4, 5), (0, 2, 4), (4, 2, 3)])
    # stern deck and ember lantern
    sx, _, sz = wp(-length * 0.36, 0.0, 0.0)
    add_box(builder, "Wood", (sx, 0.92, sz), (radius * 0.56, 0.16, radius * 0.5), yaw=yaw)
    add_box(builder, "Wood", (sx - 0.35 * c, 0.62, sz + 0.35 * s), (radius * 0.36, 0.5, radius * 0.42), yaw=yaw)
    lx, _, lz = wp(-length * 0.36, radius * 0.26, 0.0)
    add_taper(builder, "Brass", [(lx, 1.0, lz), (lx, 1.72, lz), (lx + 0.24 * c, 1.8, lz - 0.24 * s)], [0.045, 0.04, 0.03], 5)
    add_lantern_head(builder, lx + 0.24 * c, 1.66, lz - 0.24 * s, 0.95, "Flame")
    # scattered debris and a broken barrel
    for index in range(5):
        angle = rng.uniform(0, math.tau)
        dist = rng.uniform(radius * 0.7, radius * 1.25)
        px, pz = x + math.cos(angle) * dist, z + math.sin(angle) * dist
        add_box(builder, "Wood", (px, 0.09, pz), (rng.uniform(1.0, 1.9), 0.12, rng.uniform(0.18, 0.3)),
                yaw=rng.uniform(0, math.pi))
    bx, _, bz = wp(length * 0.48, radius * 0.28, 0.0)
    add_loft(builder, "Wood", [(bx, 0.0, bz, 0.3, 0.3), (bx + 0.06, 0.42, bz, 0.34, 0.34), (bx + 0.12, 0.72, bz, 0.27, 0.27)], 8, 0.4)
    add_band(builder, "Brass", bx + 0.06, bz, 0.33, 0.34, 0.03, 0.08, 8, 0.4)


def add_furnace(builder, x, z, radius, height, rng, material="DarkStone", glowing="Ember"):
    """熔炉：鼓腹炉体、石箍、烟囱余焰、炉口熔光与煤堆。"""
    w = max(radius * 0.74, 1.6)
    add_loft(builder, material, [(x, 0.0, z, w * 1.2, w * 1.2), (x, 0.5, z, w * 1.12, w * 1.12),
                                 (x, height * 0.42, z, w * 0.98, w * 0.98), (x, height * 0.66, z, w * 0.78, w * 0.78)], 12, 0.26)
    add_band(builder, "StoneLight", x, z, w * 1.14, 0.42, 0.1, 0.26, 12, 0.26)
    add_band(builder, "StoneLight", x, z, w * 0.82, height * 0.64, 0.12, 0.28, 12, 0.26)
    add_band(builder, "Brass", x, z, w * 0.95, height * 0.4, 0.07, 0.18, 12, 0.26)
    # chimney
    cx, cz = x + w * 0.34, z - w * 0.24
    add_loft(builder, material, [(cx, height * 0.62, cz, w * 0.42, w * 0.42), (cx + 0.1, height * 0.98, cz, w * 0.32, w * 0.32),
                                 (cx + 0.14, height * 1.22, cz, w * 0.28, w * 0.28)], 9, 0.3)
    add_loft(builder, "StoneLight", [(cx + 0.12, height * 1.18, cz, w * 36 / 100.0 * 1.1, w * 0.42),
                                     (cx + 0.14, height * 1.3, cz, w * 0.4, w * 0.4)], 9, 0.3)
    add_flat_disc(builder, glowing, cx + 0.14, cz, w * 0.26, height * 1.31, 9)
    add_flame_cluster(builder, cx + 0.14, height * 1.3, cz, 1.5, "Flame", "Ember")
    # glowing mouth facing +z with brass frame
    fz = z + w * 0.92
    add_loft(builder, "Brass", [(x, height * 0.2, fz, w * 0.36, 0.4), (x, height * 0.42, fz, w * 0.34, 0.36)], 4, 0.785)
    add_box(builder, glowing, (x, height * 0.3, fz + 0.06), (w * 0.62, height * 0.34, 0.16))
    add_box(builder, "Brass", (x, height * 0.49, fz + 0.08), (w * 0.86, 0.16, 0.2))
    add_flat_polygon(builder, glowing, [
        (x + math.cos(i * math.tau / 10) * w * 0.72 * rng.uniform(0.8, 1.08),
         fz + 0.4 + math.sin(i * math.tau / 10) * 0.8 * rng.uniform(0.8, 1.08)) for i in range(10)], 0.055)
    for side in (-1, 1):
        add_box(builder, "StoneLight", (x + side * w * 1.02, height * 0.3, z - w * 0.12), (0.42, height * 0.58, 1.1))
        add_taper(builder, "Brass", [(x + side * w * 0.98, height * 0.2, z + w * 0.42), (x + side * w * 0.6, height * 0.02, z + w * 0.86)],
                  [0.11, 0.08], 6)
        add_brazier(builder, x + side * (w + 0.75), z + w * 0.7, 1.0, 0.85, "Stone", "Flame")
    for index in range(4):
        px = x - w * 1.05 + rng.uniform(-0.3, 0.3)
        pz = z + w * 0.55 + rng.uniform(-0.3, 0.35)
        add_loft(builder, "Rock", [(px, 0.0, pz, 0.3, 0.26), (px, 0.24 + index * 0.05, pz, 0.16, 0.14)], 6,
                 index, 0.2, rng)


def add_ice_spire(builder, x, z, height, rng, radius=1.0, material="Ice"):
    add_loft(builder, "Snow", [(x, 0.0, z, radius * 1.05, radius * 0.98), (x, 0.1, z, radius * 0.72, radius * 0.66),
                               (x, 0.18, z, radius * 0.34, radius * 0.3)], 8, 0.2, 0.12, rng)
    shards = 7
    for index in range(shards):
        angle = index * math.tau / shards + rng.uniform(-0.35, 0.35)
        ring = 0.0 if index == 0 else radius * rng.uniform(0.4, 0.78)
        px, pz = x + math.cos(angle) * ring, z + math.sin(angle) * ring
        shard_h = height * (1.0 if index == 0 else rng.uniform(0.4, 0.78))
        tilt = 0.0 if index == 0 else rng.uniform(0.1, 0.34)
        tx, tz = px + math.cos(angle) * tilt * shard_h, pz + math.sin(angle) * tilt * shard_h
        width = radius * (0.36 if index == 0 else rng.uniform(0.2, 0.28))
        add_loft(builder, material, [
            (px, 0.0, pz, width, width * 0.9),
            (px + (tx - px) * 0.42, shard_h * 0.42, pz + (tz - pz) * 0.42, width * 0.8, width * 0.72),
            (tx, shard_h, tz, 0.03, 0.03),
        ], 5, phase=angle)
    add_octahedron(builder, "IceLight", (x, height * 0.62, z), radius * 0.22, height * 0.24)
    add_octahedron(builder, "IceLight", (x - radius * 0.5, height * 0.3, z + radius * 0.38), radius * 0.13, height * 0.14)


def add_obelisk(builder, x, z, height, rng, material="Stone", glowing="Rune"):
    add_box(builder, "StoneLight", (x, 0.16, z), (1.9, 0.32, 1.9), yaw=0.785)
    add_box(builder, material, (x, 0.46, z), (1.45, 0.28, 1.45), yaw=0.785)
    add_loft(builder, material, [(x, 0.6, z, 0.68, 0.68), (x, height * 0.55, z, 0.46, 0.46),
                                 (x, height * 0.86, z, 0.3, 0.3)], 4, 0.785)
    # broken moon tip: one corner sheared off
    add_loft(builder, "StoneLight", [(x, height * 0.86, z, 0.36, 0.36), (x + 0.08, height, z - 0.06, 0.05, 0.05)], 4, 0.785)
    add_box(builder, "Brass", (x, height * 0.54, z), (0.78, 0.14, 0.78), yaw=0.785)
    for index in range(4):
        angle = index * math.pi * 0.5 + math.pi * 0.25
        nx, nz = math.cos(angle), math.sin(angle)
        for k in range(3):
            gy = height * (0.22 + k * 0.14)
            gx, gz = x + nx * (0.62 - k * 0.07), z + nz * (0.62 - k * 0.07)
            add_box(builder, glowing, (gx, gy, gz), (0.3, 0.12, 0.05) if abs(nx) > abs(nz) else (0.05, 0.12, 0.3),
                    yaw=0.0)
        add_octahedron(builder, glowing, (x + nx * 0.42, height * 0.98, z + nz * 0.42), 0.09, 0.2)


def add_crystal_cluster(builder, x, z, height, rng, material="Crystal", glowing="Star"):
    add_loft(builder, "Rock", [(x, 0.0, z, height * 0.42, height * 0.36), (x, height * 0.16, z, height * 0.3, height * 0.26),
                               (x, height * 0.24, z, height * 0.08, height * 0.08)], 7, rng.uniform(0, 1), 0.16, rng)
    for index in range(6):
        angle = index * math.tau / 6 + rng.uniform(-0.45, 0.45)
        ring = 0.0 if index == 0 else rng.uniform(0.26, 0.62) * max(height * 0.34, 0.55)
        px, pz = x + math.cos(angle) * ring, z + math.sin(angle) * ring
        shard_h = height * (1.0 if index == 0 else rng.uniform(0.42, 0.78))
        tilt = 0.0 if index == 0 else rng.uniform(0.14, 0.4)
        tx, tz = px + math.cos(angle) * tilt * shard_h, pz + math.sin(angle) * tilt * shard_h
        width = shard_h * (0.17 if index == 0 else 0.13)
        add_loft(builder, material, [
            (px, 0.0, pz, width, width),
            (px + (tx - px) * 0.5, shard_h * 0.62, pz + (tz - pz) * 0.5, width * 0.8, width * 0.74),
            (tx, shard_h, tz, 0.02, 0.02),
        ], 5, phase=angle)
    add_octahedron(builder, glowing, (x, height * 0.66, z), max(height * 0.15, 0.13), height * 0.24)


def add_moongate(builder, x, z, radius, height, rng, yaw=math.radians(35.0)):
    """蚀月古门：十二楔石残环（缺口在右上）、符文门面与两侧灯柱。"""
    r = max(radius, 2.6)
    for index, (scale, y, mat) in enumerate(((1.08, 0.06, "Stone"), (0.96, 0.3, "StoneLight"), (0.84, 0.52, "Stone"))):
        add_loft(builder, mat, [(x, y, z, r * scale, r * scale * 0.55), (x, y + 0.24, z, r * scale, r * scale * 0.55)], 12, index * 0.12)
    ring_r = r * 0.66
    ring_y = 0.78 + ring_r * 0.92
    normal = (math.sin(yaw), 0.0, math.cos(yaw))
    horiz = (math.cos(yaw), 0.0, -math.sin(yaw))
    segments = 12
    span = math.tau / segments
    for index in range(segments):
        if index == 1:  # broken moon notch at upper right
            continue
        angle = math.pi * 0.5 + index * span
        cx = x + horiz[0] * math.cos(angle) * ring_r
        cy = ring_y + math.sin(angle) * ring_r
        cz = z + horiz[2] * math.cos(angle) * ring_r
        radial = (horiz[0] * math.cos(angle), math.sin(angle), horiz[2] * math.cos(angle))
        tangent = (-horiz[0] * math.sin(angle), math.cos(angle), -horiz[2] * math.sin(angle))
        half = ring_r * math.sin(span * 0.5) * 0.96
        mat = "StoneLight" if index % 2 == 0 else "Stone"
        add_oriented_box(builder, mat, (cx, cy, cz), half, ring_r * 0.1, 0.62, tangent, radial, normal)
        if index in (3, 6, 9):
            add_octahedron(builder, "Rune", (cx + normal[0] * 0.6, cy, cz + normal[2] * 0.6), 0.14, 0.26)
            add_octahedron(builder, "Rune", (cx - normal[0] * 0.6, cy, cz - normal[2] * 0.6), 0.14, 0.26)
    # float shard beside the notch and rune portal face
    notch_angle = math.pi * 0.5 + span
    nx = x + horiz[0] * math.cos(notch_angle) * ring_r * 1.12 + normal[0] * 0.2
    ny = ring_y + math.sin(notch_angle) * ring_r * 1.12 + 0.34
    nz = z + horiz[2] * math.cos(notch_angle) * ring_r * 1.12 + normal[2] * 0.2
    add_octahedron(builder, "Star", (nx, ny, nz), 0.2, 0.46)
    add_octahedron(builder, "StoneLight", (nx - 0.26, ny + 0.2, nz), 0.16, 0.3)
    membrane = [(x + horiz[0] * math.cos(i * math.tau / 14) * ring_r * 0.66, ring_y + math.sin(i * math.tau / 14) * ring_r * 0.66,
                 z + horiz[2] * math.cos(i * math.tau / 14) * ring_r * 0.66) for i in range(14)]
    builder.add("Rune", membrane + [(x, ring_y, z)], [(14, i, (i + 1) % 14) for i in range(14)])
    add_flat_ring(builder, "Rune", x, z, ring_r * 0.6, ring_r * 0.86, 0.8, 16)
    # flanking pier lanterns
    for side in (-1, 1):
        px = x + horiz[0] * side * r * 0.98
        pz = z + horiz[2] * side * r * 0.98
        add_loft(builder, "Stone", [(px, 0.0, pz, 0.62, 0.62), (px, 0.5, pz, 0.5, 0.5), (px, height * 0.56, pz, 0.34, 0.34),
                                    (px, height * 0.64, pz, 0.5, 0.5)], 6, 0.3)
        add_band(builder, "Brass", px, pz, 0.42, height * 0.54, 0.06, 0.16, 6, 0.3)
        add_flame_cluster(builder, px, height * 0.64, pz, 1.1, "Flame", "Ember")
        add_loft(builder, "StoneLight", [(px, height * 0.64, pz, 0.3, 0.3), (px, height * 0.7, pz, 0.05, 0.05)], 6, 0.3)


def add_watchtower(builder, x, z, height, rng):
    """霜鸦哨塔：收分圆塔、木廊、冰锥顶、箭窗与旗帜。"""
    shaft_top = height * 0.64
    add_loft(builder, "Stone", [(x, 0.0, z, 1.78, 1.78), (x, 0.7, z, 1.7, 1.7), (x, shaft_top, z, 1.2, 1.2)], 9, 0.35)
    add_band(builder, "StoneLight", x, z, 1.7, 0.66, 0.12, 0.26, 9, 0.35)
    add_band(builder, "StoneLight", x, z, 1.42, shaft_top * 0.52, 0.07, 0.18, 9, 0.35)
    add_band(builder, "Brass", x, z, 1.24, shaft_top - 0.34, 0.06, 0.16, 9, 0.35)
    for k in range(3):
        angle = k * math.tau / 3 + 0.5
        add_box(builder, "DarkStone", (x + math.cos(angle) * 1.5, shaft_top * (0.42 + 0.2 * k), z + math.sin(angle) * 1.5),
                (0.24, 0.72, 0.36), yaw=-angle)
    # timber gallery
    add_loft(builder, "Wood", [(x, shaft_top - 0.02, z, 1.82, 1.82), (x, shaft_top + 0.2, z, 1.86, 1.86),
                               (x, shaft_top + 0.28, z, 1.7, 1.7)], 9, 0.35)
    for k in range(8):
        angle = k * math.tau / 8 + 0.2
        px, pz = x + math.cos(angle) * 1.66, z + math.sin(angle) * 1.66
        add_box(builder, "Wood", (px, shaft_top + 0.56, pz), (0.1, 0.56, 0.1))
    add_loft(builder, "StoneLight", [(x, shaft_top + 0.82, z, 1.74, 1.74), (x, shaft_top + 0.92, z, 1.74, 1.74)], 9, 0.35)
    # upper room and conical roof
    add_loft(builder, "Stone", [(x, shaft_top + 0.24, z, 1.16, 1.16), (x, height * 0.84, z, 1.0, 1.0)], 9, 0.35)
    add_loft(builder, "StoneLight", [(x, height * 0.84, z, 1.3, 1.3), (x, height * 0.86, z, 1.3, 1.3)], 9, 0.35)
    add_loft(builder, "Roof", [(x, height * 0.86, z, 1.58, 1.58), (x, height * 0.89, z, 1.3, 1.3),
                               (x, height * 0.98, z, 0.14, 0.14), (x, height, z, 0.03, 0.03)], 9, 0.35)
    add_octahedron(builder, "Brass", (x, height + 0.06, z), 0.11, 0.24)
    add_pennant(builder, x, height + 0.02, z, 1.0, 0.7, "Cloth", 0.78)
    # door, banner, brazier
    add_box(builder, "DeepStone", (x, 0.95, z + 1.62), (0.7, 1.3, 0.3), yaw=0.0)
    add_box(builder, "Wood", (x, 0.92, z + 1.72), (0.6, 1.16, 0.14))
    add_hanging_banner(builder, x + 1.74, shaft_top - 0.3, z, 0.7, 1.9, math.pi * 0.5)
    add_brazier(builder, x + 1.9, z + 1.1, 1.0, 0.86)


def add_lava_vent(builder, x, z, radius, rng):
    add_flat_polygon(builder, "Lava", [
        (x + math.cos(i * math.pi / 8) * radius * rng.uniform(0.74, 1.06),
         z + math.sin(i * math.pi / 8) * radius * rng.uniform(0.74, 1.06)) for i in range(16)], 0.03)
    add_flat_polygon(builder, "Ember", [
        (x + 0.12 + math.cos(i * math.pi / 6) * radius * 0.5 * rng.uniform(0.7, 1.0),
         z - 0.08 + math.sin(i * math.pi / 6) * radius * 0.46 * rng.uniform(0.7, 1.0)) for i in range(12)], 0.04)
    for index in range(8):
        angle = index * math.tau / 8 + rng.uniform(-0.2, 0.2)
        px, pz = x + math.cos(angle) * radius * rng.uniform(0.94, 1.16), z + math.sin(angle) * radius * rng.uniform(0.94, 1.16)
        add_loft(builder, "Rock" if index % 2 else "DarkStone",
                 [(px, 0.0, pz, radius * rng.uniform(0.2, 0.32), radius * rng.uniform(0.18, 0.28)),
                  (px, radius * rng.uniform(0.22, 0.42), pz, radius * 0.12, radius * 0.1)], 6, angle, 0.22, rng)
        if index % 2 == 0:
            add_octahedron(builder, "Ember", (px, 0.18, pz), 0.11, 0.22)


# ---------------------------------------------------------------------------
# Trees and vegetation
# ---------------------------------------------------------------------------

def add_conifer(builder, x, z, height, style, rng):
    """针叶树：树皮贴图树干与五层下垂冠层。"""
    trunk_radius = style["trees"]["trunk_radius_m"] * (height / style["trees"]["base_height_m"])
    sides = style["trees"]["sides"]
    lean_x, lean_z = rng.uniform(-0.14, 0.14), rng.uniform(-0.14, 0.14)
    add_taper(builder, "Bark", [
        (x, 0.0, z), (x + lean_x * 0.5, height * 0.28, z + lean_z * 0.5),
        (x + lean_x, height * 0.58, z + lean_z),
    ], [trunk_radius, trunk_radius * 0.72, trunk_radius * 0.36], 6)
    tiers = [(height * 0.26, height * 0.36), (height * 0.4, height * 0.31), (height * 0.54, height * 0.25),
             (height * 0.68, height * 0.18), (height * 0.8, height * 0.11)]
    for index, (base_y, radius) in enumerate(tiers):
        top = height if index == len(tiers) - 1 else base_y + height * 0.27
        material = "PineTip" if index >= 3 else "Pine"
        add_loft(builder, material, [
            (x + lean_x * 0.6, base_y, z + lean_z * 0.6, radius * 0.68, radius * 0.66),
            (x + lean_x * 0.6, base_y + (top - base_y) * 0.2, z + lean_z * 0.6, radius, radius * 0.93),
            (x + lean_x * 0.6, base_y + (top - base_y) * 0.6, z + lean_z * 0.6, radius * 0.6, radius * 0.58),
            (x + lean_x * 0.6, top, z + lean_z * 0.6, radius * 0.05, radius * 0.05),
        ], sides, index * 0.47 + rng.uniform(-0.2, 0.2), 0.16, rng)


def add_dead_tree(builder, x, z, height, rng, leaf_material=None, limbs=5):
    lean_x, lean_z = rng.uniform(-0.45, 0.45), rng.uniform(-0.45, 0.45)
    r = max(0.18, height * 0.06)
    mid = (x + lean_x * 0.32, height * 0.46, z + lean_z * 0.32)
    top = (x + lean_x, height * 0.86, z + lean_z)
    add_taper(builder, "Bark", [(x, 0.0, z), (x + lean_x * 0.08, height * 0.14, z + lean_z * 0.08), mid, top],
              [r * 1.18, r, r * 0.62, r * 0.24], 6)
    for index in range(limbs):
        ang = index * math.tau / limbs + rng.uniform(-0.5, 0.5)
        base_y = height * rng.uniform(0.42, 0.78)
        length = height * rng.uniform(0.26, 0.44)
        sx = x + lean_x * (base_y / height)
        sz = z + lean_z * (base_y / height)
        elbow = (sx + math.cos(ang) * length * 0.55, base_y + length * 0.34, sz + math.sin(ang) * length * 0.55)
        tip = (sx + math.cos(ang + 0.35) * length, base_y + length * 0.5, sz + math.sin(ang + 0.35) * length)
        add_taper(builder, "Bark" if index % 2 else "Root", [(sx, base_y, sz), elbow, tip], [r * 0.36, r * 0.24, 0.03], 5)
        if index % 2 == 0:
            fork = (elbow[0] + math.cos(ang - 0.8) * length * 0.42, elbow[1] + length * 0.3,
                    elbow[2] + math.sin(ang - 0.8) * length * 0.42)
            add_taper(builder, "Bark", [elbow, fork], [r * 0.2, 0.025], 5)
        if leaf_material:
            add_octahedron(builder, leaf_material, (tip[0], tip[1] + 0.1, tip[2]),
                           max(0.3, length * 0.2), max(0.35, length * 0.26))


def add_mangrove(builder, x, z, height, rng):
    for i in range(5):
        ang = i * math.tau / 5 + rng.uniform(-0.4, 0.4)
        add_taper(builder, "Root", [
            (x + math.cos(ang) * height * 0.3, 0.0, z + math.sin(ang) * height * 0.3),
            (x + math.cos(ang) * height * 0.12, height * 0.24, z + math.sin(ang) * height * 0.12),
            (x + math.cos(ang) * 0.16, height * 0.38, z + math.sin(ang) * 0.16),
        ], [0.13, 0.1, 0.07], 5)
    add_taper(builder, "Bark", [
        (x, 0.1, z), (x + rng.uniform(-0.2, 0.2), height * 0.6, z + rng.uniform(-0.2, 0.2)),
        (x + rng.uniform(-0.3, 0.3), height * 0.86, z + rng.uniform(-0.3, 0.3)),
    ], [0.25, 0.18, 0.09], 6)
    cam = "Moss" if rng.random() < 0.6 else "OrchardLeaf"
    for i in range(3):
        ox, oz = rng.uniform(-0.7, 0.7), rng.uniform(-0.7, 0.7)
        add_loft(builder, cam, [
            (x + ox, height * (0.66 + i * 0.08), z + oz, 1.05 - i * 0.22, 1.0 - i * 0.2),
            (x + ox, height * (0.88 + i * 0.06), z + oz, 0.38, 0.34),
            (x + ox, height * (0.98 + i * 0.02), z + oz, 0.05, 0.05),
        ], 7, 0.4 * i + rng.uniform(-0.2, 0.2), 0.18, rng)


def add_great_tree(builder, x, z, radius, height, rng):
    """枯冠古树：扭曲主干、盘根、分叉枯冠、悬挂符布与铜灯。"""
    add_loft(builder, "Rock", [(x, 0.0, z, radius * 0.62, radius * 0.56), (x, 0.5, z, radius * 0.52, radius * 0.46),
                               (x + 0.1, 0.86, z - 0.08, radius * 0.3, radius * 0.28)], 10, 0.3, 0.12, rng)
    add_loft(builder, "Bark", [
        (x, 0.3, z, 1.35, 1.3), (x + 0.22, 1.7, z - 0.14, 1.12, 1.08), (x - 0.16, 3.1, z + 0.12, 0.9, 0.86),
        (x + 0.12, 4.3, z - 0.08, 0.66, 0.64), (x - 0.04, 5.2, z + 0.06, 0.4, 0.38), (x + 0.04, 5.8, z, 0.2, 0.2),
    ], 10, 0.3, 0.14, rng)
    for index in range(8):
        angle = index * math.tau / 8 + rng.uniform(-0.22, 0.22)
        reach = radius * rng.uniform(0.78, 1.05)
        add_taper(builder, "Root", [
            (x + math.cos(angle) * 0.55, 0.7, z + math.sin(angle) * 0.55),
            (x + math.cos(angle) * reach * 0.55, 0.24, z + math.sin(angle) * reach * 0.55),
            (x + math.cos(angle + 0.2) * reach, 0.04, z + math.sin(angle + 0.2) * reach),
        ], [0.42, 0.3, 0.07], 6)
    tips = []
    boughs = 7
    for index in range(boughs):
        angle = index * math.tau / boughs + 0.35 + rng.uniform(-0.2, 0.2)
        start_y = 3.3 + (index % 3) * 0.72
        reach = radius * rng.uniform(0.72, 1.12)
        lift = height * rng.uniform(0.8, 0.98)
        points = [
            (x + math.cos(angle) * 0.3, start_y, z + math.sin(angle) * 0.3),
            (x + math.cos(angle + 0.18) * reach * 0.45, start_y + (lift - start_y) * 0.42, z + math.sin(angle + 0.18) * reach * 0.45),
            (x + math.cos(angle - 0.1) * reach * 0.8, lift - 0.25, z + math.sin(angle - 0.1) * reach * 0.8),
            (x + math.cos(angle + 0.12) * reach, lift, z + math.sin(angle + 0.12) * reach),
        ]
        add_taper(builder, "Bark" if index % 2 else "Root", points, [0.36, 0.25, 0.15, 0.035], 6)
        tips.append(points[-1])
        fork = (points[2][0] + math.cos(angle - 0.7) * reach * 0.3, points[2][1] + 0.55,
                points[2][2] + math.sin(angle - 0.7) * reach * 0.3)
        add_taper(builder, "Bark", [points[2], fork], [0.15, 0.03], 5)
        tips.append(fork)
        twig = (points[1][0] + math.cos(angle + 0.8) * reach * 0.24, points[1][1] + 0.7,
                points[1][2] + math.sin(angle + 0.8) * reach * 0.24)
        add_taper(builder, "Root", [points[1], twig], [0.16, 0.03], 5)
        tips.append(twig)
    # sparse dry moss clumps and hanging talisman cloth
    for index, tip in enumerate(sorted(tips, key=lambda p: p[1])[-6:]):
        add_loft(builder, "Moss", [(tip[0], tip[1] - 0.18, tip[2], 0.3, 0.28), (tip[0] + 0.06, tip[1] + 0.1, tip[2], 0.2, 0.18),
                                   (tip[0], tip[1] + 0.28, tip[2], 0.04, 0.04)], 6, index * 0.6, 0.18, rng)
    for index in range(5):
        tip = tips[index * 3]
        drop = rng.uniform(0.8, 1.5)
        add_box(builder, "Cloth" if index % 2 else "ClothDark", (tip[0], tip[1] - drop * 0.5, tip[2]), (0.24, drop, 0.04),
                yaw=index * 0.7)
        add_octahedron(builder, "Brass", (tip[0], tip[1] - drop - 0.06, tip[2]), 0.08, 0.14)
    # hollow ember and a hanging lantern on the lowest bough
    add_octahedron(builder, "Ember", (x + 0.35, 2.1, z + 0.86), 0.3, 0.62)
    add_octahedron(builder, "Flame", (x + 0.35, 2.16, z + 0.92), 0.15, 0.34)
    low = tips[2]
    add_taper(builder, "Brass", [(low[0], low[1], low[2]), (low[0], low[1] - 0.62, low[2])], [0.03, 0.03], 4)
    add_lantern_head(builder, low[0], low[1] - 0.76, low[2], 0.95)


def add_tombstone(builder, x, z, rng, yaw=None):
    yaw = rng.uniform(-0.35, 0.35) if yaw is None else yaw
    h = rng.uniform(0.7, 1.25)
    add_box(builder, "Stone", (x, 0.12, z), (0.86, 0.24, 0.44), yaw=yaw)
    add_box(builder, "Stone" if rng.random() < 0.6 else "StoneLight", (x, 0.24 + h * 0.5, z), (0.66, h, 0.18), yaw=yaw)
    add_box(builder, "StoneLight", (x, 0.24 + h + 0.06, z), (0.76, 0.16, 0.26), yaw=yaw)
    if rng.random() < 0.5:
        add_box(builder, "StoneLight", (x, 0.24 + h - 0.18, z), (0.5, 0.14, 0.24), yaw=yaw)
        add_octahedron(builder, "Bone", (x, 0.24 + h + 0.22, z), 0.11, 0.22)


def add_tent(builder, x, z, radius, height, rng, yaw=0.0):
    w = max(radius * 1.8, 2.6)
    d = max(radius * 1.5, 2.2)
    right = axis_right(yaw)
    forward = axis_forward(yaw)
    ridge_y = height
    half = w * 0.5
    for side in (-1, 1):
        eave_a = (x + right[0] * side * half - forward[0] * d * 0.5, 0.0, z + right[2] * side * half - forward[2] * d * 0.5)
        eave_b = (x + right[0] * side * half + forward[0] * d * 0.5, 0.0, z + right[2] * side * half + forward[2] * d * 0.5)
        ridge_a = (x - forward[0] * d * 0.5, ridge_y, z - forward[2] * d * 0.5)
        ridge_b = (x + forward[0] * d * 0.45, ridge_y, z + forward[2] * d * 0.45)
        builder.add("Cloth", [eave_a, eave_b, ridge_b, ridge_a], [(0, 1, 2, 3)])
        # darker hem strip
        hem_a = (eave_a[0] * 0.82 + ridge_a[0] * 0.18, ridge_y * 0.18, eave_a[2] * 0.82 + ridge_a[2] * 0.18)
        hem_b = (eave_b[0] * 0.82 + ridge_b[0] * 0.18, ridge_y * 0.18, eave_b[2] * 0.82 + ridge_b[2] * 0.18)
        builder.add("ClothDark", [eave_a, eave_b, hem_b, hem_a], [(0, 1, 2, 3)])
    # back wall
    corner_l = (x - right[0] * half - forward[0] * d * 0.5, 0.0, z - right[2] * half - forward[2] * d * 0.5)
    corner_r = (x + right[0] * half - forward[0] * d * 0.5, 0.0, z + right[2] * half - forward[2] * d * 0.5)
    builder.add("ClothDark", [corner_l, corner_r, (x - forward[0] * d * 0.5, ridge_y, z - forward[2] * d * 0.5)],
                [(0, 1, 2)])
    add_taper(builder, "Wood", [(x - forward[0] * d * 0.52, 0.0, z - forward[2] * d * 0.52),
                                (x - forward[0] * d * 0.52, ridge_y + 0.25, z - forward[2] * d * 0.52)], [0.07, 0.045], 5)
    add_taper(builder, "Wood", [(x + forward[0] * d * 0.46, 0.0, z + forward[2] * d * 0.46),
                                (x + forward[0] * d * 0.46, ridge_y + 0.25, z + forward[2] * d * 0.46)], [0.07, 0.045], 5)
    add_taper(builder, "Wood", [(x - forward[0] * d * 0.55, ridge_y + 0.12, z - forward[2] * d * 0.55),
                                (x + forward[0] * d * 0.5, ridge_y + 0.12, z + forward[2] * d * 0.5)], [0.05, 0.05], 5)
    # small pennant and a cook pot by the entrance
    add_octahedron(builder, "Brass", (x - forward[0] * d * 0.52, ridge_y + 0.32, z - forward[2] * d * 0.52), 0.07, 0.14)
    px, pz = x + forward[0] * d * 0.62 + right[0] * 0.52, z + forward[2] * d * 0.62 + right[2] * 0.52
    add_loft(builder, "Brass", [(px, 0.0, pz, 0.2, 0.2), (px, 0.14, pz, 0.26, 0.26), (px, 0.36, pz, 0.24, 0.24)], 8, 0.4)
    add_octahedron(builder, "Ember", (px, 0.3, pz), 0.16, 0.32)


def add_signpost(builder, x, z, rng):
    for index in range(3):
        px, pz = x + rng.uniform(-0.5, 0.5), z + rng.uniform(-0.4, 0.4)
        size = rng.uniform(0.3, 0.42)
        add_loft(builder, "Rock" if index % 2 else "Stone",
                 [(px, 0.0, pz, size * 0.66, size * 0.6), (px, 0.32, pz, size * 0.52, size * 0.48)], 6,
                 index, 0.15, rng)
    add_loft(builder, "StoneLight", [(x, 0.1, z, 0.28, 0.28), (x, 0.3, z, 0.2, 0.2)], 8, 0.4)
    add_taper(builder, "Wood", [(x, 0.28, z), (x + 0.05, 1.4, z), (x - 0.04, 2.7, z)],
              [0.1, 0.085, 0.065], 6)
    add_box(builder, "Wood", (x + 0.42, 2.3, z - 0.22), (1.05, 0.28, 0.08), direction=(1.0, -1.0))
    add_box(builder, "Wood", (x + 0.48, 1.86, z + 0.34), (0.95, 0.26, 0.08), direction=(0.28, 1.0))
    add_box(builder, "Brass", (x, 2.52, z), (0.24, 0.14, 0.24))
    add_octahedron(builder, "Brass", (x - 0.04, 2.86, z), 0.14, 0.22)
    for height, direction in [(2.3, (1.0, -1.0)), (1.86, (0.28, 1.0))]:
        length = math.hypot(*direction)
        ux, uz = direction[0] / length, direction[1] / length
        base_x = x + (0.42 if height > 2.0 else 0.48)
        base_z = z + (-0.22 if height > 2.0 else 0.34)
        tip = (base_x + ux * 0.62, height, base_z + uz * 0.62)
        add_octahedron(builder, "Brass", tip, 0.08, 0.11)
    lx, lz = x - 0.46, z - 0.2
    add_taper(builder, "Brass", [(x, 2.42, z), (lx, 2.42, lz), (lx, 2.3, lz)], [0.035, 0.03, 0.025], 5)
    add_lantern_head(builder, lx, 2.16, lz, 0.78)
