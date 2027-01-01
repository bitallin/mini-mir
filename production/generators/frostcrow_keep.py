"""Frostcrow Keep, the frozen raven court. XZ metres.

The third floor is a dedicated gothic ice chapel rather than a generic biome
scene: a camera-facing winged reliquary, a raven-wing floor crest, frozen
lantern finials and a snowbound outer bailey all share the compiled walkable
layout without changing its collision or navigation contract.
"""
import math

import embermoon_landmarks as kit
import map_scene as mesh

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
    """The main right-hand silhouette: twin gothic piers cradling a winged ice reliquary."""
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
    """Left-side reliquary pylon, low enough to stay clear of the task HUD."""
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
    """The frostcrow crown at the southern focus, visible as the player circles the dais."""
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


def paint_ground(builder, layout, lights):
    vertices = builder.parts["Ground"]["vertices"]
    colors = []
    for x, _y, z in vertices:
        arena = math.hypot(x - 24.0, z) <= 13.0
        walkable = mesh.walkable_contains(layout, x, z, 0.35)
        if arena:
            road_w, paving_w = 0.04, 0.94
        elif walkable:
            road_w, paving_w = 0.86, 0.18
        else:
            road_w, paving_w = 0.0, 0.0
        variation = 0.92 + 0.07 * math.sin(x * 0.37 + z * 0.51) + 0.03 * math.cos(x * 0.69 - z * 0.43)
        warmth = 0.0
        for lx, lz, strength in lights:
            dx, dz = x - lx, z - lz
            warmth += strength * math.exp(-(dx * dx + dz * dz) / 17.0)
        colors.append((min(1.0, road_w * variation), min(1.0, warmth * 0.95),
                       max(0.0, min(1.0, paving_w * variation)), 1.0))
    builder.ground_colors = colors


def build(builder, layout, style, rng):
    mesh.add_ground(builder, layout, style)
    mesh.add_camp_paving(builder, layout, style)
    lights = []
    dress_arena_floor(builder, 24, 0)
    apse_x, apse_z = arena_anchor(24, 0, 6.48, -0.38)
    build_raven_apse(builder, apse_x, apse_z, rng, lights)
    shrine_x, shrine_z = arena_anchor(24, 0, -5.70, -2.42)
    build_frozen_shrine(builder, shrine_x, shrine_z, rng, lights)
    # Six icy finials ring the chapel; the front pair sit outside the boss nova and remain legible.
    for right, up, scale in ((-8.35, 1.08, 0.82), (8.25, -1.28, 0.86),
                             (-5.30, 4.12, 0.76), (5.25, 3.98, 0.80),
                             (-7.65, -3.30, 0.68), (7.45, -3.72, 0.72)):
        px, pz = arena_anchor(24, 0, right, up)
        add_frozen_finial(builder, px, pz, 2.75 + 0.40 * scale, lights, scale=scale)
    # Snowbanks and crystal outcrops soften the rim between finials.
    for angle, radius in ((0.12, 1.35), (1.28, 1.15), (2.34, 1.4), (3.28, 1.2),
                          (4.22, 1.42), (5.28, 1.18)):
        px, pz = 24 + math.cos(angle) * 11.15, math.sin(angle) * 10.25
        add_snowbank(builder, px, pz, radius, rng)
        add_ice_shard(builder, px + 0.18, pz - 0.08, 1.05 + 0.35 * (int(angle * 2) % 2),
                      0.16, y=0.20, material="Crystal")
        lights.append((px, pz, 0.44))
    # The named landmarks remain visible during traversal and at the wider review camera.
    for landmark in layout["landmarks"]:
        kind = landmark["kind"]
        x, z = landmark["position_xz"]
        if kind == "gate":
            continue
        if kind == "mausoleum":
            kit.add_mausoleum(builder, x, z, landmark["radius_m"], landmark["height_m"],
                              rng, material="Stone", biome="frost", glowing="Rune")
            lights.append((x, z, 0.95))
        elif kind == "ice_spire":
            build_royal_focus(builder, x, z, landmark["radius_m"], landmark["height_m"], rng, lights)
    kit.add_camp_props(builder, layout, style, rng)
    # The court bailey: broken spires and snowbanks surround the impassable terraces.
    placed = 0
    attempts = 0
    while placed < 18 and attempts < 600:
        attempts += 1
        x = rng.uniform(-36.0, 36.0)
        z = rng.uniform(-27.0, 27.0)
        if not mesh.valid_scatter_position(layout, x, z, 1.6):
            continue
        if math.hypot(x - 24.0, z) < 14.5:
            continue
        add_snowbank(builder, x, z, rng.uniform(0.8, 1.45), rng)
        if placed % 3 == 0:
            add_frozen_finial(builder, x + 0.1, z, rng.uniform(2.1, 3.35), lights,
                              scale=rng.uniform(0.62, 0.82), fire=False)
        else:
            for index in range(3):
                angle = index * math.tau / 3 + rng.uniform(-0.35, 0.35)
                px = x + math.cos(angle) * rng.uniform(0.35, 0.75)
                pz = z + math.sin(angle) * rng.uniform(0.30, 0.65)
                add_ice_shard(builder, px, pz, rng.uniform(0.9, 2.25), rng.uniform(0.12, 0.24),
                              y=0.08, material="Ice" if index else "Crystal",
                              lean=(math.cos(angle) * 0.24, math.sin(angle) * 0.20))
        placed += 1
    paint_ground(builder, layout, lights)
    return builder
