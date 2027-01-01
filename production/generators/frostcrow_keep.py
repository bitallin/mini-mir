"""Frostcrow Keep: snowbound watch road, twin courts, fractured lake and ducal chapel."""
import math

import embermoon_landmarks as kit
import map_scene as mesh
import cinder_forge as masonry

SCREEN_RIGHT = (math.cos(math.radians(35.0)), -math.sin(math.radians(35.0)))
SCREEN_UP = (-math.sin(math.radians(35.0)), -math.cos(math.radians(35.0)))
TOWARD_CAMERA = (math.sin(math.radians(35.0)), math.cos(math.radians(35.0)))
CAMERA_YAW = math.radians(35.0)


def arena_anchor(cx, cz, screen_right, screen_up):
    return (cx + SCREEN_RIGHT[0] * screen_right + SCREEN_UP[0] * screen_up,
            cz + SCREEN_RIGHT[1] * screen_right + SCREEN_UP[1] * screen_up)


def toward_camera(x, z, distance):
    return x + TOWARD_CAMERA[0] * distance, z + TOWARD_CAMERA[1] * distance


def add_ice_shard(builder, x, z, height, radius, y=0.06, material="Crystal", lean=(0.0, 0.0)):
    base_r = max(0.08, radius)
    mesh.add_taper(builder, material, [
        (x, y, z),
        (x + lean[0] * 0.42, y + height * 0.58, z + lean[1] * 0.42),
        (x + lean[0], y + height, z + lean[1]),
    ], [base_r, base_r * 0.68, 0.015], 5)


def add_snowbank(builder, x, z, radius, rng, material="Snow"):
    phase = rng.uniform(0.0, math.tau)
    mesh.add_loft(builder, material, [
        (x, -0.02, z, radius * 1.22, radius * 0.78),
        (x + rng.uniform(-0.16, 0.16), radius * 0.12, z + rng.uniform(-0.1, 0.1),
         radius * 1.04, radius * 0.67),
        (x + rng.uniform(-0.25, 0.25), radius * 0.26, z + rng.uniform(-0.18, 0.18),
         radius * 0.59, radius * 0.40),
    ], 8, phase, 0.13, rng)


def add_frozen_finial(builder, x, z, height, lights, scale=1.0, fire=True):
    """A slender chapel spire with silver bands and a cyan crystal crown."""
    for y, r, h, mat in ((0.12, 0.58, 0.24, "DarkStone"), (0.34, 0.45, 0.20, "StoneLight")):
        mesh.add_loft(builder, mat, [(x, (y - h * 0.5) * scale, z, r * scale, r * scale),
                                     (x, (y + h * 0.5) * scale, z, r * scale, r * scale)],
                      8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, 0.42 * scale, 0.25 * scale, 0.045 * scale, 0.10 * scale, 8, math.pi / 8)
    mesh.add_loft(builder, "StoneLight", [(x, 0.43 * scale, z, 0.25 * scale, 0.25 * scale),
                                          (x, height * 0.66, z, 0.17 * scale, 0.17 * scale)], 6, 0.52)
    kit.add_band(builder, "Brass", x, z, 0.20 * scale, height * 0.60, 0.04 * scale, 0.13 * scale, 6, 0.52)
    mesh.add_loft(builder, "DarkStone", [(x, height * 0.64, z, 0.20 * scale, 0.20 * scale),
                                         (x, height * 0.78, z, 0.30 * scale, 0.30 * scale),
                                         (x, height * 0.83, z, 0.18 * scale, 0.18 * scale)], 6, 0.52)
    add_ice_shard(builder, x, z, height * 0.55, 0.21 * scale, y=height * 0.72, material="Ice")
    add_ice_shard(builder, x + 0.09 * scale, z, height * 0.41, 0.14 * scale, y=height * 0.73, material="Crystal",
                  lean=(0.20 * scale, 0.08 * scale))
    if fire:
        kit.add_flame_cluster(builder, x, height * 0.80, z, 0.72 * scale, fire="Flame", ember="Rune")
        lights.append((x, z, 0.62))


def wing_feather(builder, cx, cz, side, root_right, root_up, tip_right, tip_up, width):
    root = arena_anchor(cx, cz, root_right, root_up)
    tip = arena_anchor(cx, cz, tip_right, tip_up)
    dx, dz = tip[0] - root[0], tip[1] - root[1]
    length = math.hypot(dx, dz) or 1.0
    nx, nz = -dz / length, dx / length
    t = 0.60
    mid = (root[0] + dx * t, root[1] + dz * t)
    polygon = [
        (root[0], root[1]),
        (root[0] + dx * 0.26 + nx * width * 0.70, root[1] + dz * 0.26 + nz * width * 0.70),
        (mid[0] + nx * width, mid[1] + nz * width),
        tip,
        (mid[0] - nx * width * 0.72, mid[1] - nz * width * 0.72),
        (root[0] + dx * 0.22 - nx * width * 0.45, root[1] + dz * 0.22 - nz * width * 0.45),
    ]
    mesh.add_flat_polygon(builder, "Ice", polygon, 0.036)
    mesh.add_taper(builder, "Brass", [(root[0], 0.047, root[1]),
                                      (mid[0], 0.050, mid[1]),
                                      (tip[0], 0.047, tip[1])], [0.085, 0.060, 0.018], 5)
    mesh.add_octahedron(builder, "Rune", (tip[0], 0.095, tip[1]), 0.085, 0.055)


def dress_arena_floor(builder, cx, cz):
    for radius, width, mat, y in ((10.72, 0.20, "Brass", 0.030),
                                  (10.02, 0.085, "Brass", 0.033),
                                  (7.35, 0.070, "Rune", 0.035)):
        kit.add_flat_ring(builder, mat, cx, cz, radius - width, radius, y, 64)
    for index in range(20):
        angle = math.tau * index / 20 + math.pi / 20
        px, pz = cx + math.cos(angle) * 8.76, cz + math.sin(angle) * 8.76
        mesh.add_octahedron(builder, "Crystal" if index % 4 else "Star", (px, 0.10, pz), 0.09, 0.14)
    # A wide six-feather wing fan on each side makes the raven heraldry readable from play zoom.
    for side in (-1, 1):
        reach = 1.0 if side > 0 else 0.92
        for index in range(6):
            root_r = side * (6.02 - 0.05 * index)
            root_u = 0.20 + index * 0.13
            tip_r = side * ((9.86 - index * 0.30) * reach)
            tip_u = -1.72 + index * 0.76
            wing_feather(builder, cx, cz, side, root_r, root_u, tip_r, tip_u,
                         0.32 + 0.035 * index)
        root = arena_anchor(cx, cz, side * 6.08, 0.42)
        joint = arena_anchor(cx, cz, side * 5.72, -0.15)
        mesh.add_taper(builder, "Crystal", [
            (root[0], 0.068, root[1]),
            (joint[0], 0.070, joint[1]),
        ], [0.16, 0.10], 6)


def build_raven_apse(builder, x, z, rng, lights):
    """Twin gothic piers cradle the winged ice reliquary behind the duchess."""
    for y, r, h, mat in ((0.15, 1.78, 0.30, "DarkStone"), (0.40, 1.53, 0.22, "Stone"),
                         (0.63, 1.29, 0.24, "StoneLight")):
        mesh.add_loft(builder, mat, [(x, y - h * 0.5, z, r, r), (x, y + h * 0.5, z, r, r)],
                      10, math.pi / 10)
    kit.add_band(builder, "Brass", x, z, 1.42, 0.33, 0.06, 0.11, 10, math.pi / 10)
    kit.add_band(builder, "Rune", x, z, 1.18, 0.61, 0.035, 0.075, 10, math.pi / 10)
    for side in (-1, 1):
        tx = x + SCREEN_RIGHT[0] * side * 1.26
        tz = z + SCREEN_RIGHT[1] * side * 1.26
        mesh.add_loft(builder, "DarkStone", [(tx, 0.52, tz, 0.48, 0.48),
                                             (tx, 0.88, tz, 0.38, 0.38),
                                             (tx, 3.82, tz, 0.27, 0.27),
                                             (tx, 4.08, tz, 0.36, 0.36)], 6, 0.52)
        for y in (0.88, 2.18, 3.68):
            kit.add_band(builder, "Brass", tx, tz, 0.34 if y < 3 else 0.36, y,
                         0.045, 0.12, 6, 0.52)
        mesh.add_loft(builder, "StoneLight", [(tx, 4.02, tz, 0.44, 0.44),
                                              (tx, 4.28, tz, 0.33, 0.33),
                                              (tx, 5.12, tz, 0.045, 0.045)], 6, 0.52)
        add_ice_shard(builder, tx, tz, 0.92, 0.17, y=4.10, material="Crystal",
                      lean=(SCREEN_RIGHT[0] * side * 0.15, SCREEN_RIGHT[1] * side * 0.15))
        kit.add_flame_cluster(builder, tx, 1.18, tz, 0.74, fire="Flame", ember="Rune")
        # Tall blue-black pennants hang from the outside faces of the two piers.
        bx = tx + SCREEN_RIGHT[0] * side * 0.46
        bz = tz + SCREEN_RIGHT[1] * side * 0.46
        mesh.add_box(builder, "Brass", (bx, 3.88, bz), (0.07, 2.25, 0.07), yaw=CAMERA_YAW)
        kit.add_hanging_banner(builder, bx, 3.78, bz, 0.76, 1.86, CAMERA_YAW)
    mesh.add_box(builder, "DeepStone", (x, 2.22, z), (2.10, 2.80, 0.38), yaw=CAMERA_YAW)
    # The heraldic panel must sit in front of the box along the camera-facing
    # local +Z axis; a raw world-Z offset buried it inside the reliquary.
    panel_x, panel_z = toward_camera(x, z, 0.235)
    mesh.add_box(builder, "Cloth", (panel_x, 2.18, panel_z), (1.58, 2.18, 0.05), yaw=CAMERA_YAW)
    frame_x, frame_z = toward_camera(x, z, 0.275)
    for side in (-1, 1):
        mesh.add_box(builder, "Brass",
                     (frame_x + SCREEN_RIGHT[0] * side * 0.79, 2.18,
                      frame_z + SCREEN_RIGHT[1] * side * 0.79),
                     (0.065, 2.27, 0.07), yaw=CAMERA_YAW)
    for height in (1.09, 3.27):
        mesh.add_box(builder, "Brass", (frame_x, height, frame_z),
                     (1.64, 0.065, 0.07), yaw=CAMERA_YAW)
    sigil_x, sigil_z = toward_camera(x, z, 0.315)
    mesh.add_octahedron(builder, "Star", (sigil_x, 2.42, sigil_z), 0.29, 0.64)
    mesh.add_octahedron(builder, "Rune", (sigil_x, 2.42, sigil_z), 0.52, 0.19)
    for side in (-1, 1):
        mesh.add_taper(builder, "Crystal", [
            (sigil_x + SCREEN_RIGHT[0] * side * 0.20, 2.48,
             sigil_z + SCREEN_RIGHT[1] * side * 0.20),
            (sigil_x + SCREEN_RIGHT[0] * side * 0.60, 2.86,
             sigil_z + SCREEN_RIGHT[1] * side * 0.60),
            (sigil_x + SCREEN_RIGHT[0] * side * 0.86, 3.10,
             sigil_z + SCREEN_RIGHT[1] * side * 0.86),
        ], [0.085, 0.060, 0.018], 5)
    # Three ice blades sweep outward from each pier like folded raven wings.
    for side in (-1, 1):
        for index in range(3):
            start = (x + SCREEN_RIGHT[0] * side * (1.10 + 0.15 * index), 2.62 + index * 0.34,
                     z + SCREEN_RIGHT[1] * side * (1.10 + 0.15 * index))
            mid = (x + SCREEN_RIGHT[0] * side * (2.12 + 0.28 * index), 3.56 + index * 0.43,
                   z + SCREEN_RIGHT[1] * side * (2.12 + 0.28 * index))
            tip = (x + SCREEN_RIGHT[0] * side * (2.88 + 0.40 * index), 4.18 + index * 0.62,
                   z + SCREEN_RIGHT[1] * side * (2.88 + 0.40 * index))
            mesh.add_taper(builder, "Ice", [start, mid, tip], [0.25, 0.19, 0.025], 5)
            mesh.add_taper(builder, "Crystal", [start, mid, tip], [0.085, 0.065, 0.015], 4)
    arch_x, arch_z = toward_camera(x, z, 0.08)
    apex = kit.add_pointed_arch(builder, "DarkStone", "Brass", arch_x, 3.20, arch_z,
                                1.36, 1.52, 0.40, 0.74, yaw=CAMERA_YAW, gem="Rune")
    # The crown window holds a luminous eight-point raven star.
    window_x, window_z = toward_camera(x, z, 0.33)
    mesh.add_loft(builder, "Crystal", [(window_x, 3.80, window_z, 0.20, 0.20),
                                       (window_x, 4.48, window_z, 0.44, 0.30),
                                       (window_x, 5.20, window_z, 0.14, 0.16),
                                       (window_x, 5.58, window_z, 0.02, 0.02)], 4, math.pi / 4)
    mesh.add_octahedron(builder, "Star", (apex[0], apex[1] + 0.42, apex[2]), 0.31, 0.54)
    crown_x, crown_z = toward_camera(apex[0], apex[2], 0.10)
    kit.add_crescent(builder, "Brass", (crown_x, apex[1] + 1.16, crown_z),
                     0.94, CAMERA_YAW, thickness=0.11, depth=0.14, span=3.25, segments=20, taper=0.84)
    lights.append((x, z, 1.45))


def build_frozen_shrine(builder, x, z, rng, lights):
    """A slim reliquary pylon marks the eastern edge of the court."""
    for y, r, h, mat in ((0.12, 0.98, 0.26, "DarkStone"), (0.34, 0.78, 0.20, "StoneLight")):
        mesh.add_loft(builder, mat, [(x, y - h * 0.5, z, r, r), (x, y + h * 0.5, z, r, r)],
                      8, math.pi / 8)
    kit.add_band(builder, "Brass", x, z, 0.72, 0.29, 0.055, 0.11, 8, math.pi / 8)
    mesh.add_loft(builder, "StoneLight", [(x, 0.42, z, 0.33, 0.33), (x, 1.32, z, 0.23, 0.23),
                                          (x, 1.94, z, 0.31, 0.31)], 6, 0.52)
    kit.add_band(builder, "Brass", x, z, 0.27, 1.24, 0.045, 0.13, 6, 0.52)
    add_ice_shard(builder, x, z, 2.12, 0.30, y=1.82, material="Crystal")
    for side in (-1, 1):
        ox = SCREEN_RIGHT[0] * side * 0.52
        oz = SCREEN_RIGHT[1] * side * 0.52
        add_ice_shard(builder, x + ox, z + oz, 1.32 + 0.18 * side, 0.17, y=0.40,
                      material="Ice", lean=(SCREEN_RIGHT[0] * side * 0.32, SCREEN_RIGHT[1] * side * 0.32))
        mesh.add_octahedron(builder, "Star", (x + ox, 1.72, z + oz), 0.115, 0.22)
    kit.add_crescent(builder, "Brass", (x, 3.50, z), 0.62, CAMERA_YAW, thickness=0.075,
                     depth=0.10, span=3.1, segments=16, taper=0.82)
    mesh.add_octahedron(builder, "Star", (x, 3.46, z + 0.05), 0.20, 0.36)
    lights.append((x, z, 1.25))


def build_royal_focus(builder, x, z, radius, height, rng, lights):
    """An ice crown on the lake, visible from both banks."""
    top = 0.42
    for y, k, h, mat in ((0.16, 1.0, 0.32, "DarkStone"), (0.42, 0.84, 0.24, "StoneLight")):
        mesh.add_loft(builder, mat, [(x, y - h * 0.5, z, radius * k, radius * k),
                                     (x, y + h * 0.5, z, radius * k, radius * k)], 10, math.pi / 10)
    kit.add_band(builder, "Brass", x, z, radius * 0.76, 0.34, 0.07, 0.14, 10, math.pi / 10)
    kit.add_flame_cluster(builder, x, 0.68, z, 1.35, fire="Flame", ember="Rune")
    for side in (-1, 1):
        bx = x + SCREEN_RIGHT[0] * side * radius * 0.62
        bz = z + SCREEN_RIGHT[1] * side * radius * 0.62
        mesh.add_taper(builder, "Ice", [
            (bx, top, bz),
            (bx + SCREEN_RIGHT[0] * side * radius * 0.38, height * 0.56,
             bz + SCREEN_RIGHT[1] * side * radius * 0.38),
            (bx + SCREEN_RIGHT[0] * side * radius * 0.16, height * 0.92,
             bz + SCREEN_RIGHT[1] * side * radius * 0.16),
        ], [0.30, 0.21, 0.025], 5)
    add_ice_shard(builder, x, z, height, radius * 0.26, y=top, material="Crystal")
    mesh.add_octahedron(builder, "Star", (x, height * 0.86, z + 0.08), radius * 0.18, radius * 0.34)
    kit.add_crescent(builder, "Brass", (x, height * 0.93, z), radius * 0.62, CAMERA_YAW,
                     thickness=0.11, depth=0.13, span=3.28, segments=22, taper=0.86)
    lights.append((x, z, 1.35))


def watchtower(builder, x, z, lights):
    # Lantern chamber, snow-lined eaves and a gilded crescent above the slate roof.
    for mat, bottom, top, r0, r1 in (
            ("DarkStone", 0, 0.6, 2.35, 2.16), ("Stone", 0.6, 3.5, 2.0, 1.68),
            ("Brass", 3.45, 3.64, 1.88, 1.88), ("Flame", 3.65, 4.75, 1.42, 1.42),
            ("Snow", 4.74, 4.92, 2.28, 2.24), ("Roof", 4.92, 6.25, 2.26, 0.38)):
        mesh.add_loft(builder, mat, [(x, bottom, z, r0, r0), (x, top, z, r1, r1)], 8, math.pi / 8)
    for i in range(8):
        a = math.tau * i / 8 + math.pi / 8
        px, pz = x + math.cos(a) * 1.54, z + math.sin(a) * 1.54
        mesh.add_box(builder, "DarkStone", (px, 4.18, pz), (0.32, 1.2, 0.32), -a)
    kit.add_crescent(builder, "Brass", (x, 6.85, z), 0.76, CAMERA_YAW, span=3.5)
    px, pz = toward_camera(x, z, 2.0)
    kit.add_hanging_banner(builder, px, 3.4, pz, 1.1, 2.54, CAMERA_YAW)
    lights.append((x, z, 2.0))


def parapet(builder, layout, index, polygon, lights, rng, floor):
    distance = 0.0
    for ax, az, bx, bz, nx, nz in masonry.exposed_segments(layout, index, polygon):
        length = math.hypot(bx - ax, bz - az)
        count = max(1, math.ceil(length / 2.6))
        for j in range(count):
            t = (j + 0.5) / count
            x, z = ax + t * (bx - ax), az + t * (bz - az)
            if masonry.near_walkable(layout, x + nx * 0.38, z + nz * 0.38, 0.05):
                continue
            distance += length / count
            dx, dz = (bx - ax) / (2 * count), (bz - az) / (2 * count)
            for mat, width, y, height in (("DarkStone", 0.48, -0.53, 2.0),
                                          ("Brass", 0.50, 0.47, 0.08), ("Snow", 0.54, 0.56, 0.12)):
                masonry.add_segment_box(builder, mat, x-dx, z-dz, x+dx, z+dz, width, y, height)
            # Twin narrow inlays run along the road, with breaks at junctions.
            if index and length > 1.0:
                for offset, width in ((0.70, 0.075), (0.92, 0.035)):
                    u, v = x - nx * offset, z - nz * offset
                    masonry.add_segment_box(builder, "Brass", u-dx, v-dz, u+dx, v+dz, width, 0.034, 0.01)
            if distance > 8:
                distance = 0
                kit.add_lantern_pillar(builder, x, z, 1.8, emblem=False)
                lights.append((x, z, 0.88))
            else:
                mesh.add_box(builder, "Stone", (x, 0.75, z), (0.65, 0.46, 0.65), -math.atan2(dz, dx))
            if floor in (2, 3):
                px, pz = x + nx * 0.32, z + nz * 0.32
                mesh.add_taper(builder, "Ice", [(px, -0.16, pz), (px, -rng.uniform(1.1, 3.8), pz)],
                               [0.32, 0.02], 5)


def frozen_lake(builder, rng):
    # Branching seams on the ice lie below the bridges, outside traversable space.
    mesh.add_box(builder, "Water", (10, -1.72, 0), (122, 0.30, 90))
    for i in range(46):
        x, z = rng.uniform(-32, 56), rng.uniform(-33, 33)
        a = rng.random() * math.tau
        for j in range(6):
            a += rng.uniform(-0.82, 0.82)
            size = rng.uniform(1.3, 3.8)
            u, v = x + math.cos(a) * size, z + math.sin(a) * size
            masonry.add_segment_box(builder, "Ice", x, z, u, v, 0.09 - j * 0.012, -1.55, 0.025)
            if j == 2:
                masonry.add_segment_box(builder, "Crystal", x, z, x + v-z, z + x-u, 0.046, -1.54, 0.024)
            x, z = u, v


def pine_islands(builder, layout, rng):
    for _ in range(100):
        x, z = rng.uniform(-39, 62), rng.uniform(-36, 36)
        if masonry.near_walkable(layout, x, z, 3.3) or not masonry.near_walkable(layout, x, z, 10):
            continue
        mesh.add_loft(builder, "Rock", [(x, -6, z, 3, 3), (x, 0, z, 2.6, 2.6)], 7, 0, 0.12, rng)
        add_snowbank(builder, x, z, 2.3, rng)
        h = rng.uniform(2.6, 5.8)
        for i in range(3):
            r, y = h * (0.29 - 0.05*i), h * (0.12 + 0.22*i)
            for material, offset, width in (("Pine", 0, r), ("Snow", 0.10*h, r*0.82)):
                mesh.add_loft(builder, material, [(x, y+offset, z, width, width),
                                                  (x, y+0.49*h+offset, z, 0.03, 0.03)], 7, i)


def build(builder, layout, style, rng):
    floor = int(style["id"].rsplit("_", 1)[1])
    lights = []
    info = {"meta": []}
    if floor == 3:
        frozen_lake(builder, rng)
    else:
        pine_islands(builder, layout, rng)
    for index, area in enumerate(layout["walkable_areas"]):
        if "polygon_xz" in area:
            polygon = area["polygon_xz"]
            masonry.add_ground_polygon(builder, polygon, info)
            masonry.build_polygon_skirt(builder, polygon, -5, floor, buttresses=False)
            parapet(builder, layout, index, polygon, lights, rng, floor)
        else:
            masonry.build_corridor(builder, index, area, layout, rng, lights, info, floor, -5, rails=False, deck_y=-0.10)
            points = area["points_xz"]
            half = area["width_m"] / 2
            for a, b in zip(points, points[1:]):
                angle = math.atan2(b[1]-a[1], b[0]-a[0])
                outline = []
                for center, start in ((a, angle + math.pi/2), (b, angle - math.pi/2)):
                    for step in range(9):
                        t = start + step * math.pi/8
                        outline.append((center[0]+half*math.cos(t), center[1]+half*math.sin(t)))
                parapet(builder, layout, index, outline, lights, rng, floor)
    kit.add_camp_props(builder, layout, style, rng)
    for mark in layout["landmarks"]:
        x, z = mark["position_xz"]
        if mark["id"] == "landmark.throne":
            build_raven_apse(builder, x, z, rng, lights)
        elif mark["id"] == "landmark.crown":
            build_frozen_shrine(builder, x, z, rng, lights)
        elif mark["kind"] == "mausoleum":
            watchtower(builder, x, z, lights)
        elif mark["kind"] == "ice_spire":
            build_royal_focus(builder, x, z, mark["radius_m"], mark["height_m"], rng, lights)
    if floor == 4:
        dress_arena_floor(builder, 24, 0)
        for right in (-10, -6, 6, 10):
            x, z = arena_anchor(24, 0, right, 11.8)
            add_frozen_finial(builder, x, z, 3.2, lights)
    else:
        kit.add_flat_ring(builder, "Brass", 60, 0, 6.2, 6.38, 0.042, 48)
        kit.add_crescent_flat(builder, "Brass", 60, 0.044, 0, 4.3, CAMERA_YAW, thickness=0.36, span=3.8)
    colors = []
    for (x, _, z), kind in zip(builder.parts["Ground"]["vertices"], info["meta"], strict=True):
        warmth = sum(power * math.exp(-((x-lx)**2 + (z-lz)**2)/18) for lx, lz, power in lights)
        road = kind == "corridor"
        colors.append((0.84 if road else 0.06, min(warmth * 0.46, 0.55), 0.77 if road else 0.94, 1.0))
    builder.ground_colors = colors
    return builder
