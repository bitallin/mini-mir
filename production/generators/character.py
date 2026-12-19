"""Generate the Phase 2 Waywatcher character sample with rig, sockets and check actions."""

import math

import bpy

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import asset_toolkit as kit


def clamp(value, low=0.0, high=1.0):
    return max(low, min(high, value))


def lerp_weights(first, second, t):
    t = clamp(t)
    weights = {}
    if first and 1.0 - t > 1e-6:
        weights[first] = 1.0 - t
    if second and t > 1e-6:
        weights[second] = t
    return weights


def torso_weights(v):
    z = v.z
    if z <= 0.90:
        return {"hips": 1.0}
    if z < 1.08:
        return lerp_weights("hips", "spine", (z - 0.90) / 0.18)
    if z < 1.24:
        return lerp_weights("spine", "chest", (z - 1.08) / 0.16)
    return {"chest": 1.0}


def neck_weights(v):
    t = clamp((v.z - 1.26) / 0.12)
    return lerp_weights("chest", "neck", t)


def hood_weights(v):
    t = clamp((v.z - 1.30) / 0.14)
    return lerp_weights("neck", "head", t)


def cape_weights(v):
    t = clamp((1.28 - v.z) / 0.62)
    if v.x < -0.10:
        bone = "cape_l"
    elif v.x > 0.10:
        bone = "cape_r"
    else:
        bone = "cape_c"
    blend = clamp(t * 1.6)
    return lerp_weights("chest", bone, blend)


def build_skeleton(spec):
    geometry = spec["geometry"]
    half = geometry["shoulder_half_width_m"]
    grip_z = geometry["grip_height_m"]
    grip_x = geometry["grip_lateral_m"]
    grip_y = geometry["grip_forward_m"]
    spread = geometry["boot_spread_m"]
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.2), None, True),
        ("hips", (0, 0, 0.86), (0, 0, 1.02), "root", True),
        ("spine", (0, 0, 1.02), (0, 0, 1.18), "hips", True),
        ("chest", (0, 0, 1.18), (0, 0, 1.42), "spine", True),
        ("neck", (0, 0, 1.42), (0, 0, 1.52), "chest", True),
        ("head", (0, 0, 1.52), (0, 0, 1.68), "neck", True),
        ("cape_c", (0, -0.16, 1.30), (0, -0.26, 0.76), "chest", True),
        ("cape_l", (-0.20, -0.15, 1.28), (-0.34, -0.24, 0.76), "chest", True),
        ("cape_r", (0.20, -0.15, 1.28), (0.34, -0.24, 0.76), "chest", True),
        ("thigh.l", (-spread, 0, 0.86), (-spread, 0, 0.47), "hips", True),
        ("shin.l", (-spread, 0, 0.47), (-spread, 0, 0.11), "thigh.l", True),
        ("foot.l", (-spread, 0.0, 0.11), (-spread, 0.16, 0.03), "shin.l", True),
        ("thigh.r", (spread, 0, 0.86), (spread, 0, 0.47), "hips", True),
        ("shin.r", (spread, 0, 0.47), (spread, 0, 0.11), "thigh.r", True),
        ("foot.r", (spread, 0.0, 0.11), (spread, 0.16, 0.03), "shin.r", True),
        ("upper_arm.l", (-half, 0, 1.34), (-0.31, 0.01, 1.13), "chest", True),
        ("forearm.l", (-0.31, 0.01, 1.13), (-0.33, 0.04, 0.93), "upper_arm.l", True),
        ("hand.l", (-0.33, 0.04, 0.93), (-0.33, 0.05, 0.84), "forearm.l", True),
        ("upper_arm.r", (half, 0, 1.34), (0.30, 0.08, 1.15), "chest", True),
        ("forearm.r", (0.30, 0.08, 1.15), (0.33, 0.17, 1.03), "upper_arm.r", True),
        ("hand.r", (0.33, 0.17, 1.03), (grip_x, grip_y, grip_z - 0.06), "forearm.r", True),
        ("weapon_r", (grip_x, grip_y, grip_z), (grip_x, grip_y, grip_z + 0.25), "hand.r", False),
        ("weapon_l", (-0.33, 0.05, 0.90), (-0.33, 0.05, 1.15), "hand.l", False),
        ("back", (0, -0.20, 1.34), (0, -0.20, 1.59), "chest", False),
    ]
    names = [bone[0] for bone in bones]
    for socket in spec["sockets"]:
        if socket not in names:
            raise ValueError(f"spec declares unknown socket {socket}")
    bone_budget = spec["budget"].get("bones")
    if bone_budget is not None and len(bones) > bone_budget:
        raise ValueError(f"armature has {len(bones)} bones, budget is {bone_budget}")
    return bones


def build_character(spec):
    palette = spec["palette"]
    geometry = spec["geometry"]
    builder = kit.MeshBuilder(palette)
    spread = geometry["boot_spread_m"]
    half = geometry["shoulder_half_width_m"]
    grip_x = geometry["grip_lateral_m"]
    grip_y = geometry["grip_forward_m"]
    grip_z = geometry["grip_height_m"]

    def add(vertices, faces, material, color, weights, smooth=False, context="part"):
        builder.add(vertices, faces, material, color, weights, smooth=smooth, context=context)

    # Boots, greaves and trousers.
    for side, sign in ((".l", -1), (".r", 1)):
        x = sign * spread
        vertices, faces = kit.loft_geometry([
            (x, 0.035, 0.0, 0.086, 0.160),
            (x, 0.035, 0.055, 0.100, 0.176),
            (x, 0.020, 0.130, 0.088, 0.116),
            (x, 0.0, 0.200, 0.076, 0.086),
        ], 10, 0.1, smooth=False)
        add(vertices, faces, "WaywatcherCloth", "leather", {"foot" + side: 1.0}, context="boot")
        vertices, faces = kit.loft_geometry([
            (x, 0.0, 0.185, 0.082, 0.087),
            (x, 0.0, 0.300, 0.087, 0.092),
            (x, 0.0, 0.440, 0.085, 0.089),
            (x, 0.0, 0.485, 0.074, 0.078),
        ], 10, 0.1, smooth=True)
        add(vertices, faces, "WaywatcherMetal", "steel", {"shin" + side: 1.0}, smooth=True, context="greave")
        vertices, faces = kit.loft_geometry([
            (x, 0.0, 0.455, 0.094, 0.097),
            (x, 0.0, 0.495, 0.090, 0.093),
        ], 10, 0.1, smooth=False)
        add(vertices, faces, "WaywatcherMetal", "brass", {"shin" + side: 1.0}, context="knee band")
        hip_x = sign * 0.120
        vertices, faces = kit.loft_geometry([
            (x, 0.0, 0.300, 0.078, 0.084),
            (x, 0.0, 0.440, 0.090, 0.098),
            (sign * 0.133, 0.0, 0.600, 0.103, 0.112),
            (hip_x, 0.0, 0.760, 0.118, 0.126),
            (hip_x, 0.0, 0.865, 0.114, 0.120),
        ], 10, 0.1, smooth=True)
        add(vertices, faces, "WaywatcherCloth", "deep", {"thigh" + side: 1.0}, smooth=True, context="trouser")

    # Secondary tunic skirt over the hips.
    vertices, faces = kit.loft_geometry([
        (0, 0.0, 0.60, 0.238, 0.185),
        (0, 0.0, 0.70, 0.225, 0.175),
        (0, 0.0, 0.80, 0.210, 0.160),
    ], 12, 0.26, smooth=True)
    add(vertices, faces, "WaywatcherCloth", "leather", {"hips": 1.0}, smooth=True, context="tunic skirt")

    # Cuirass, harness and tabard.
    vertices, faces = kit.loft_geometry([
        (0, 0.005, 0.66, 0.178, 0.138),
        (0, 0.005, 0.80, 0.205, 0.155),
        (0, 0.005, 0.96, 0.225, 0.165),
        (0, 0.005, 1.12, 0.250, 0.160),
        (0, 0.005, 1.26, 0.225, 0.150),
        (0, 0.005, 1.34, 0.145, 0.125),
    ], 12, 0.26, smooth=True)
    add(vertices, faces, "WaywatcherCloth", "indigo", torso_weights, smooth=True, context="cuirass")
    vertices, faces = kit.loft_geometry([
        (0, 0.005, 0.77, 0.210, 0.162),
        (0, 0.005, 0.80, 0.216, 0.168),
        (0, 0.005, 0.85, 0.212, 0.164),
        (0, 0.005, 0.88, 0.203, 0.156),
    ], 12, 0.26, smooth=True)
    add(vertices, faces, "WaywatcherCloth", "leather", torso_weights, smooth=True, context="waist harness")
    vertices, faces = kit.octahedron_geometry((0.0, 0.176, 1.19), 0.058, 0.088, 0.022)
    add(vertices, faces, "WaywatcherMetal", "brass", {"chest": 1.0}, context="leaf clasp")
    tabard_rows = []
    for z, width, depth in [(0.50, 0.130, 0.146), (0.62, 0.150, 0.160),
                            (0.74, 0.170, 0.170), (0.86, 0.182, 0.162)]:
        tabard_rows.append([(-width * 0.5, depth + 0.020, z), (0.0, depth + 0.038, z), (width * 0.5, depth + 0.020, z)])
    vertices, faces = kit.sheet_geometry(tabard_rows, 0.022)
    add(vertices, faces, "WaywatcherCloth", "ivory", {"hips": 1.0}, context="tabard")
    vertices, faces = kit.octahedron_geometry((0.0, 0.196, 0.70), 0.040, 0.062, 0.014)
    add(vertices, faces, "WaywatcherMetal", "brass", {"hips": 1.0}, context="leaf embroidery")

    # Arms, bracers, gloves and layered pauldrons.
    arms = {
        ".l": {"shoulder": (-half, 0.0, 1.34), "elbow": (-0.31, 0.01, 1.13),
               "wrist": (-0.33, 0.04, 0.93), "hand": (-0.33, 0.05, 0.86)},
        ".r": {"shoulder": (half, 0.0, 1.34), "elbow": (0.30, 0.08, 1.15),
               "wrist": (0.33, 0.17, 1.03), "hand": (grip_x, grip_y, grip_z)},
    }
    for side, sign in ((".l", -1), (".r", 1)):
        joint = arms[side]
        shoulder, elbow, wrist = joint["shoulder"], joint["elbow"], joint["wrist"]
        vertices, faces = kit.taper_geometry(
            [shoulder, ((shoulder[0] * 2 + elbow[0]) / 3, (shoulder[1] + elbow[1]) / 2, (shoulder[2] + elbow[2]) / 2), elbow],
            [0.090, 0.080, 0.068], 8)
        add(vertices, faces, "WaywatcherCloth", "deep", {"upper_arm" + side: 1.0}, smooth=True, context="upper arm")
        vertices, faces = kit.taper_geometry([elbow, wrist], [0.064, 0.050], 8)
        add(vertices, faces, "WaywatcherCloth", "leather", {"forearm" + side: 1.0}, smooth=True, context="forearm")
        guard_start = tuple(elbow[i] + (wrist[i] - elbow[i]) * 0.18 for i in range(3))
        guard_end = tuple(elbow[i] + (wrist[i] - elbow[i]) * 0.82 for i in range(3))
        vertices, faces = kit.taper_geometry([guard_start, guard_end], [0.074, 0.059], 8)
        add(vertices, faces, "WaywatcherMetal", "steel", {"forearm" + side: 1.0}, smooth=True, context="bracer")
        if side == ".r":
            hand_rings = [(grip_x, grip_y, grip_z - 0.075, 0.050, 0.055),
                          (grip_x, grip_y, grip_z - 0.020, 0.058, 0.062),
                          (grip_x, grip_y, grip_z + 0.035, 0.054, 0.058),
                          (grip_x, grip_y, grip_z + 0.072, 0.044, 0.048)]
        else:
            hand_rings = [(-0.33, 0.05, 0.795, 0.045, 0.048),
                          (-0.33, 0.05, 0.835, 0.052, 0.056),
                          (-0.33, 0.05, 0.885, 0.049, 0.052),
                          (-0.33, 0.05, 0.925, 0.040, 0.044)]
        vertices, faces = kit.loft_geometry(hand_rings, 8, 0.2, smooth=True)
        add(vertices, faces, "WaywatcherCloth", "leather", {"hand" + side: 1.0}, smooth=True, context="glove")
        shoulder_weights = {"upper_arm" + side: 0.75, "chest": 0.25}
        center_x = sign * (half + 0.012)
        vertices, faces = kit.loft_geometry([
            (center_x, 0.0, 1.245, 0.095, 0.120),
            (center_x, 0.0, 1.310, 0.140, 0.140),
            (center_x, 0.0, 1.385, 0.115, 0.122),
            (center_x, 0.0, 1.425, 0.050, 0.060),
        ], 10, 0.2, smooth=True)
        add(vertices, faces, "WaywatcherMetal", "brass", shoulder_weights, smooth=True, context="pauldron")
        vertices, faces = kit.loft_geometry([
            (center_x, 0.028, 1.295, 0.095, 0.100),
            (center_x, 0.028, 1.350, 0.108, 0.108),
            (center_x, 0.020, 1.392, 0.060, 0.066),
        ], 8, 0.2, smooth=True)
        add(vertices, faces, "WaywatcherMetal", "steel", shoulder_weights, smooth=True, context="pauldron inset")

    # Scarf, hood, recess, face and eyes.
    vertices, faces = kit.loft_geometry([
        (0, 0.005, 1.255, 0.170, 0.146),
        (0, 0.005, 1.320, 0.160, 0.140),
        (0, 0.005, 1.380, 0.144, 0.132),
    ], 12, 0.2, smooth=True)
    add(vertices, faces, "WaywatcherCloth", "ivory", neck_weights, smooth=True, context="scarf")
    vertices, faces = kit.loft_geometry([
        (0, -0.005, 1.300, 0.148, 0.137),
        (0, -0.005, 1.380, 0.175, 0.160),
        (0, -0.005, 1.500, 0.168, 0.155),
        (0, -0.005, 1.600, 0.125, 0.120),
        (0, -0.005, 1.640, 0.080, 0.085),
        (0, -0.005, 1.660, 0.020, 0.025),
    ], 12, 0.2, smooth=True)
    add(vertices, faces, "WaywatcherCloth", "ivory", hood_weights, smooth=True, context="hood")
    vertices, faces = kit.loft_geometry([
        (0, 0.105, 1.340, 0.085, 0.036),
        (0, 0.115, 1.440, 0.106, 0.046),
        (0, 0.105, 1.545, 0.078, 0.042),
        (0, 0.090, 1.575, 0.030, 0.020),
    ], 10, 0.2, smooth=True)
    add(vertices, faces, "WaywatcherCloth", "deep", {"head": 1.0}, smooth=True, context="hood recess")
    vertices, faces = kit.loft_geometry([
        (0, 0.145, 1.370, 0.056, 0.040),
        (0, 0.150, 1.450, 0.084, 0.050),
        (0, 0.140, 1.525, 0.070, 0.044),
        (0, 0.125, 1.558, 0.028, 0.020),
    ], 10, 0.2, smooth=True)
    add(vertices, faces, "WaywatcherCloth", "skin", {"head": 1.0}, smooth=True, context="face")
    for sign in (-1, 1):
        vertices = kit.box_vertices((0.036 * sign, 0.196, 1.465), (0.040, 0.022, 0.016))
        add(vertices, kit.BOX_FACES, "WaywatcherCloth", "deep", {"head": 1.0}, context="eye")

    # Pleated mantle with thickness, stitched bronze edges and hem.
    rows = []
    row_count, column_count = 6, 7
    for r in range(row_count):
        t = r / (row_count - 1)
        z = 1.28 - t * geometry["cape_length_m"]
        width = geometry["cape_top_width_m"] + (geometry["cape_bottom_width_m"] - geometry["cape_top_width_m"]) * t ** 0.85
        row = []
        for c in range(column_count):
            s = -1.0 + 2.0 * c / (column_count - 1)
            x = s * width * 0.5
            wave = 0.042 * math.cos(s * math.pi * 1.5) * (0.35 + 0.65 * t)
            y = -0.135 - 0.165 * t + wave
            row.append((x, y, z))
        rows.append(row)
    vertices, faces = kit.sheet_geometry(rows, 0.016)
    add(vertices, faces, "WaywatcherCloth", "indigo", cape_weights, context="cape")
    for column in (1, 5):
        points = []
        for r in range(row_count):
            x, y, z = rows[r][column]
            points.append((x, y - 0.014, z))
        vertices, faces = kit.taper_geometry(points, [0.008] * len(points), 5)
        add(vertices, faces, "WaywatcherMetal", "brass", cape_weights, context="cape stitch")
    hem_points = [(rows[-1][c][0], rows[-1][c][1] - 0.012, rows[-1][c][2] + 0.026)
                  for c in range(column_count)]
    vertices, faces = kit.taper_geometry(hem_points, [0.009] * len(hem_points), 5)
    add(vertices, faces, "WaywatcherMetal", "brass", cape_weights, context="cape hem")

    return builder


def idle_tracks():
    def key(frame, **bones):
        return frame, bones
    tracks = {name: {} for name in ("chest", "spine", "head", "upper_arm.l", "upper_arm.r",
                                    "forearm.r", "cape_c", "cape_l", "cape_r", "hips")}
    poses = {
        0: {"chest": (0.0, 0.0, 0.0), "spine": (0.0, 0.0, 0.0), "head": (0.0, 0.0, 0.0),
            "upper_arm.l": (0.0, 0.0, 0.0), "upper_arm.r": (0.0, 0.0, 0.0),
            "forearm.r": (0.0, 0.0, 0.0), "cape_c": (0.0, 0.0, 0.0),
            "cape_l": (0.0, 0.0, 0.0), "cape_r": (0.0, 0.0, 0.0)},
        15: {"chest": (0.025, 0.0, 0.018), "spine": (0.012, 0.0, 0.0), "head": (-0.018, 0.0, -0.020),
             "upper_arm.l": (0.03, 0.0, 0.0), "upper_arm.r": (-0.025, 0.0, 0.0),
             "forearm.r": (0.025, 0.0, 0.0), "cape_c": (0.035, 0.0, 0.0),
             "cape_l": (0.03, 0.0, 0.0), "cape_r": (0.03, 0.0, 0.0)},
        30: {"chest": (0.0, 0.0, 0.0), "spine": (0.0, 0.0, 0.0), "head": (0.0, 0.0, 0.0),
             "upper_arm.l": (0.0, 0.0, 0.0), "upper_arm.r": (0.0, 0.0, 0.0),
             "forearm.r": (0.0, 0.0, 0.0), "cape_c": (0.0, 0.0, 0.0),
             "cape_l": (0.0, 0.0, 0.0), "cape_r": (0.0, 0.0, 0.0)},
    }
    for frame, rotations in poses.items():
        for bone, rotation in rotations.items():
            tracks[bone][frame] = {"rotation_euler": rotation}
    tracks["hips"][0] = {"location": (0.0, 0.0, 0.0)}
    tracks["hips"][15] = {"location": (0.0, 0.012, 0.0)}
    tracks["hips"][30] = {"location": (0.0, 0.0, 0.0)}
    return tracks


def attack_tracks():
    rest = {"chest": (0.0, 0.0, 0.0), "spine": (0.0, 0.0, 0.0), "head": (0.0, 0.0, 0.0),
            "upper_arm.l": (0.0, 0.0, 0.0), "upper_arm.r": (0.0, 0.0, 0.0),
            "forearm.r": (0.0, 0.0, 0.0), "hand.r": (0.0, 0.0, 0.0),
            "thigh.l": (0.0, 0.0, 0.0), "thigh.r": (0.0, 0.0, 0.0),
            "cape_c": (0.0, 0.0, 0.0), "cape_l": (0.0, 0.0, 0.0), "cape_r": (0.0, 0.0, 0.0)}
    poses = {
        0: dict(rest),
        6: {"chest": (-0.18, 0.0, 0.42), "spine": (-0.08, 0.0, 0.22), "head": (0.06, 0.0, -0.20),
            "upper_arm.l": (0.10, 0.0, 0.0), "upper_arm.r": (-0.55, 0.0, 0.65),
            "forearm.r": (-0.35, 0.0, 0.35), "hand.r": (0.0, 0.0, 0.0),
            "thigh.l": (0.0, 0.0, 0.0), "thigh.r": (0.0, 0.0, 0.0),
            "cape_c": (0.05, 0.0, -0.15), "cape_l": (0.04, 0.0, -0.10), "cape_r": (0.05, 0.0, -0.16)},
        12: {"chest": (0.22, 0.0, -0.38), "spine": (0.12, 0.0, -0.18), "head": (-0.10, 0.0, 0.25),
             "upper_arm.l": (-0.25, 0.0, -0.15), "upper_arm.r": (0.55, 0.0, 0.25),
             "forearm.r": (0.40, 0.0, 0.10), "hand.r": (0.25, 0.0, 0.0),
             "thigh.l": (-0.30, 0.0, 0.0), "thigh.r": (0.35, 0.0, 0.0),
             "cape_c": (-0.12, 0.0, 0.22), "cape_l": (-0.10, 0.0, 0.18), "cape_r": (-0.12, 0.0, 0.24)},
        18: {"chest": (0.10, 0.0, -0.16), "spine": (0.05, 0.0, -0.08), "head": (-0.04, 0.0, 0.10),
             "upper_arm.l": (-0.10, 0.0, -0.05), "upper_arm.r": (0.25, 0.0, 0.15),
             "forearm.r": (0.20, 0.0, 0.05), "hand.r": (0.10, 0.0, 0.0),
             "thigh.l": (-0.12, 0.0, 0.0), "thigh.r": (0.14, 0.0, 0.0),
             "cape_c": (-0.04, 0.0, 0.08), "cape_l": (-0.03, 0.0, 0.06), "cape_r": (-0.04, 0.0, 0.09)},
        24: dict(rest),
    }
    tracks = {bone: {frame: {"rotation_euler": rotation} for frame, rotations in poses.items()
                     for name, rotation in rotations.items() if name == bone and bone in rotations}
              for bone in rest}
    tracks["hips"] = {
        0: {"location": (0.0, 0.0, 0.0)},
        6: {"location": (0.0, -0.035, 0.0)},
        12: {"location": (0.0, 0.075, 0.0)},
        18: {"location": (0.0, 0.020, 0.0)},
        24: {"location": (0.0, 0.0, 0.0)},
    }
    return tracks


def move_tracks():
    rest = {"chest": (0.0, 0.0, 0.0), "spine": (0.0, 0.0, 0.0), "head": (0.0, 0.0, 0.0),
            "upper_arm.l": (0.0, 0.0, 0.0), "upper_arm.r": (0.0, 0.0, 0.0),
            "forearm.r": (0.0, 0.0, 0.0), "thigh.l": (0.0, 0.0, 0.0), "thigh.r": (0.0, 0.0, 0.0),
            "shin.l": (0.0, 0.0, 0.0), "shin.r": (0.0, 0.0, 0.0),
            "cape_c": (0.0, 0.0, 0.0), "cape_l": (0.0, 0.0, 0.0), "cape_r": (0.0, 0.0, 0.0)}
    poses = {
        0: dict(rest),
        6: {"chest": (0.05, 0.06, 0.04), "spine": (0.02, 0.03, 0.02), "head": (-0.02, 0.0, -0.03),
            "upper_arm.l": (0.25, 0.0, 0.0), "upper_arm.r": (-0.20, 0.0, 0.0),
            "forearm.r": (0.06, 0.0, 0.0), "thigh.l": (-0.32, 0.0, 0.0), "thigh.r": (0.30, 0.0, 0.0),
            "shin.l": (0.18, 0.0, 0.0), "shin.r": (0.10, 0.0, 0.0),
            "cape_c": (0.12, 0.0, -0.06), "cape_l": (0.10, 0.0, -0.05), "cape_r": (0.12, 0.0, -0.07)},
        12: {"chest": (0.04, 0.0, 0.0), "spine": (0.02, 0.0, 0.0), "head": (-0.02, 0.0, 0.0),
             "upper_arm.l": (0.0, 0.0, 0.0), "upper_arm.r": (0.0, 0.0, 0.0),
             "forearm.r": (0.02, 0.0, 0.0), "thigh.l": (0.0, 0.0, 0.0), "thigh.r": (0.0, 0.0, 0.0),
             "shin.l": (0.0, 0.0, 0.0), "shin.r": (0.0, 0.0, 0.0),
             "cape_c": (0.06, 0.0, 0.0), "cape_l": (0.05, 0.0, 0.0), "cape_r": (0.06, 0.0, 0.0)},
        18: {"chest": (0.05, -0.06, -0.04), "spine": (0.02, -0.03, -0.02), "head": (-0.02, 0.0, 0.03),
             "upper_arm.l": (-0.20, 0.0, 0.0), "upper_arm.r": (0.25, 0.0, 0.0),
             "forearm.r": (-0.04, 0.0, 0.0), "thigh.l": (0.30, 0.0, 0.0), "thigh.r": (-0.32, 0.0, 0.0),
             "shin.l": (0.10, 0.0, 0.0), "shin.r": (0.18, 0.0, 0.0),
             "cape_c": (0.12, 0.0, 0.06), "cape_l": (0.10, 0.0, 0.05), "cape_r": (0.12, 0.0, 0.07)},
        24: dict(rest),
    }
    tracks = {bone: {frame: {"rotation_euler": poses[frame][bone]}
                     for frame in poses if bone in poses[frame]} for bone in rest}
    tracks["hips"] = {
        0: {"location": (0.0, 0.0, 0.0)},
        6: {"location": (0.0, 0.020, 0.0)},
        12: {"location": (0.0, 0.0, 0.0)},
        18: {"location": (0.0, 0.020, 0.0)},
        24: {"location": (0.0, 0.0, 0.0)},
    }
    return tracks


def hit_tracks():
    rest = {"chest": (0.0, 0.0, 0.0), "spine": (0.0, 0.0, 0.0), "head": (0.0, 0.0, 0.0),
            "upper_arm.l": (0.0, 0.0, 0.0), "upper_arm.r": (0.0, 0.0, 0.0),
            "forearm.r": (0.0, 0.0, 0.0), "thigh.l": (0.0, 0.0, 0.0), "thigh.r": (0.0, 0.0, 0.0),
            "cape_c": (0.0, 0.0, 0.0), "cape_l": (0.0, 0.0, 0.0), "cape_r": (0.0, 0.0, 0.0)}
    poses = {
        0: dict(rest),
        4: {"chest": (-0.20, 0.0, 0.22), "spine": (-0.10, 0.0, 0.12), "head": (0.14, 0.0, 0.12),
            "upper_arm.l": (0.25, 0.0, 0.0), "upper_arm.r": (-0.20, 0.0, 0.10),
            "forearm.r": (-0.15, 0.0, 0.05), "thigh.l": (0.12, 0.0, 0.0), "thigh.r": (-0.10, 0.0, 0.0),
            "cape_c": (-0.22, 0.0, 0.10), "cape_l": (-0.18, 0.0, 0.08), "cape_r": (-0.22, 0.0, 0.10)},
        8: {"chest": (-0.06, 0.0, 0.07), "spine": (-0.03, 0.0, 0.04), "head": (0.05, 0.0, 0.04),
            "upper_arm.l": (0.08, 0.0, 0.0), "upper_arm.r": (-0.06, 0.0, 0.03),
            "forearm.r": (-0.05, 0.0, 0.02), "thigh.l": (0.04, 0.0, 0.0), "thigh.r": (-0.03, 0.0, 0.0),
            "cape_c": (-0.08, 0.0, 0.04), "cape_l": (-0.06, 0.0, 0.03), "cape_r": (-0.08, 0.0, 0.04)},
        12: dict(rest),
    }
    tracks = {bone: {frame: {"rotation_euler": poses[frame][bone]}
                     for frame in poses if bone in poses[frame]} for bone in rest}
    tracks["hips"] = {
        0: {"location": (0.0, 0.0, 0.0)},
        4: {"location": (0.0, -0.025, 0.0)},
        8: {"location": (0.0, -0.010, 0.0)},
        12: {"location": (0.0, 0.0, 0.0)},
    }
    return tracks


def death_tracks():
    rest = {"hips": (0.0, 0.0, 0.0), "chest": (0.0, 0.0, 0.0), "spine": (0.0, 0.0, 0.0),
            "head": (0.0, 0.0, 0.0), "upper_arm.l": (0.0, 0.0, 0.0), "upper_arm.r": (0.0, 0.0, 0.0),
            "forearm.r": (0.0, 0.0, 0.0), "thigh.l": (0.0, 0.0, 0.0), "thigh.r": (0.0, 0.0, 0.0),
            "shin.l": (0.0, 0.0, 0.0), "shin.r": (0.0, 0.0, 0.0),
            "cape_c": (0.0, 0.0, 0.0), "cape_l": (0.0, 0.0, 0.0), "cape_r": (0.0, 0.0, 0.0)}
    poses = {
        0: dict(rest),
        8: {"hips": (0.10, 0.0, 0.04), "chest": (-0.18, 0.0, 0.18), "spine": (-0.08, 0.0, 0.08),
            "head": (0.16, 0.0, 0.08), "upper_arm.l": (0.30, 0.0, 0.0),
            "upper_arm.r": (-0.24, 0.0, 0.20), "forearm.r": (-0.20, 0.0, 0.10),
            "thigh.l": (0.25, 0.0, 0.0), "thigh.r": (-0.22, 0.0, 0.0),
            "shin.l": (-0.15, 0.0, 0.0), "shin.r": (0.18, 0.0, 0.0),
            "cape_c": (-0.15, 0.0, 0.10), "cape_l": (-0.12, 0.0, 0.08), "cape_r": (-0.16, 0.0, 0.11)},
        18: {"hips": (0.34, 0.0, 0.05), "chest": (0.34, 0.0, -0.10), "spine": (0.22, 0.0, -0.04),
             "head": (0.20, 0.0, 0.08), "upper_arm.l": (-0.35, 0.0, -0.10),
             "upper_arm.r": (0.30, 0.0, 0.10), "forearm.r": (0.28, 0.0, 0.05),
             "thigh.l": (-0.58, 0.0, 0.0), "thigh.r": (0.52, 0.0, 0.0),
             "shin.l": (0.75, 0.0, 0.0), "shin.r": (-0.68, 0.0, 0.0),
             "cape_c": (0.22, 0.0, -0.04), "cape_l": (0.18, 0.0, -0.03), "cape_r": (0.24, 0.0, -0.05)},
        30: {"hips": (0.48, 0.0, 0.06), "chest": (0.58, 0.0, -0.16), "spine": (0.32, 0.0, -0.06),
             "head": (0.30, 0.0, 0.12), "upper_arm.l": (-0.48, 0.0, -0.15),
             "upper_arm.r": (0.44, 0.0, 0.15), "forearm.r": (0.38, 0.0, 0.08),
             "thigh.l": (-0.80, 0.0, 0.0), "thigh.r": (0.70, 0.0, 0.0),
             "shin.l": (0.95, 0.0, 0.0), "shin.r": (-0.85, 0.0, 0.0),
             "cape_c": (0.34, 0.0, -0.05), "cape_l": (0.28, 0.0, -0.04), "cape_r": (0.36, 0.0, -0.06)},
    }
    tracks = {bone: {frame: {"rotation_euler": poses[frame][bone]}
                     for frame in poses if bone in poses[frame]}
              for bone in rest if bone != "hips"}
    tracks["hips"] = {
        0: {"rotation_euler": poses[0]["hips"], "location": (0.0, 0.0, 0.0)},
        8: {"rotation_euler": poses[8]["hips"], "location": (0.0, -0.05, 0.0)},
        18: {"rotation_euler": poses[18]["hips"], "location": (0.0, -0.30, 0.0)},
        30: {"rotation_euler": poses[30]["hips"], "location": (0.0, -0.44, 0.0)},
    }
    return tracks


def interact_tracks():
    rest = {"chest": (0.0, 0.0, 0.0), "spine": (0.0, 0.0, 0.0), "head": (0.0, 0.0, 0.0),
            "upper_arm.l": (0.0, 0.0, 0.0), "forearm.l": (0.0, 0.0, 0.0),
            "hand.l": (0.0, 0.0, 0.0), "upper_arm.r": (0.0, 0.0, 0.0),
            "cape_c": (0.0, 0.0, 0.0), "cape_l": (0.0, 0.0, 0.0), "cape_r": (0.0, 0.0, 0.0)}
    poses = {
        0: dict(rest),
        6: {"chest": (0.06, 0.0, -0.05), "spine": (0.03, 0.0, -0.03), "head": (0.10, 0.0, 0.06),
            "upper_arm.l": (-0.55, 0.0, -0.30), "forearm.l": (-0.45, 0.0, 0.15),
            "hand.l": (0.0, 0.0, 0.20), "upper_arm.r": (0.05, 0.0, 0.0),
            "cape_c": (0.04, 0.0, 0.02), "cape_l": (0.03, 0.0, 0.02), "cape_r": (0.04, 0.0, 0.02)},
        12: {"chest": (0.08, 0.0, -0.07), "spine": (0.04, 0.0, -0.04), "head": (0.14, 0.0, 0.08),
             "upper_arm.l": (-0.65, 0.0, -0.36), "forearm.l": (-0.52, 0.0, 0.18),
             "hand.l": (0.0, 0.0, 0.26), "upper_arm.r": (0.06, 0.0, 0.0),
             "cape_c": (0.05, 0.0, 0.03), "cape_l": (0.04, 0.0, 0.02), "cape_r": (0.05, 0.0, 0.03)},
        18: {"chest": (0.03, 0.0, -0.02), "spine": (0.01, 0.0, -0.01), "head": (0.05, 0.0, 0.03),
             "upper_arm.l": (-0.24, 0.0, -0.12), "forearm.l": (-0.16, 0.0, 0.06),
             "hand.l": (0.0, 0.0, 0.08), "upper_arm.r": (0.02, 0.0, 0.0),
             "cape_c": (0.02, 0.0, 0.01), "cape_l": (0.02, 0.0, 0.01), "cape_r": (0.02, 0.0, 0.01)},
        24: dict(rest),
    }
    return {bone: {frame: {"rotation_euler": poses[frame][bone]}
                   for frame in poses if bone in poses[frame]} for bone in rest}


ACTION_SPECS = {
    "idle": (idle_tracks, 30, True),
    "move": (move_tracks, 24, True),
    "attack": (attack_tracks, 24, False),
    "hit": (hit_tracks, 12, False),
    "death": (death_tracks, 30, False),
    "interact": (interact_tracks, 24, False),
}


def main():
    spec, spec_sha256, glb_path, manifest_path, textures_dir = kit.prepare_cli("character")
    if spec["category"] != "character" or spec["origin"] != "feet_between":
        raise SystemExit("character spec must target category character and feet_between origin")
    if spec["palette"].keys() < {"indigo", "ivory", "brass", "leather", "deep", "skin", "steel"}:
        raise SystemExit("character palette is missing required colours")
    geometry = spec["geometry"]
    for key in ("height_m", "boot_spread_m", "shoulder_half_width_m", "cape_top_width_m",
                "cape_bottom_width_m", "cape_length_m", "grip_height_m", "grip_lateral_m", "grip_forward_m"):
        if not isinstance(geometry.get(key), (int, float)) or geometry[key] <= 0:
            raise SystemExit(f"geometry.{key} must be positive")
    if geometry["height_m"] < 1.5 or geometry["height_m"] > 1.7:
        raise SystemExit("character height must stay within the 1.5-1.7 m Art Bible range")
    if geometry["cape_bottom_width_m"] <= geometry["cape_top_width_m"]:
        raise SystemExit("cape must widen toward the hem")
    lod_spec = spec.get("lod")
    if not isinstance(lod_spec, dict) or not 0.1 <= lod_spec.get("decimate_ratio", 0) < 0.95:
        raise SystemExit("lod.decimate_ratio must stay between 0.1 and 0.95")
    for key in ("texture_max_px", "lod1_max_ratio"):
        if key not in spec["budget"]:
            raise SystemExit(f"budget.{key} is required")
    materials, texture_records = kit.load_material_textures(spec, textures_dir)
    if set(materials) != {"WaywatcherCloth", "WaywatcherMetal"}:
        raise SystemExit("character materials must match WaywatcherCloth and WaywatcherMetal")
    for record in texture_records:
        if max(record["width"], record["height"]) > spec["budget"]["texture_max_px"]:
            raise SystemExit(f"{record['name']}: texture exceeds budget texture_max_px")

    scene = kit.fresh_scene()
    bones = build_skeleton(spec)
    armature = kit.create_armature("Armature", bones)
    builder = build_character(spec)
    mesh_obj = kit.build_mesh_object(builder, "SM_Waywatcher", "SM_Waywatcher", materials)
    bone_names = [bone[0] for bone in bones]
    lod1 = kit.duplicate_lod_object(mesh_obj, "SM_Waywatcher_LOD1", lod_spec["decimate_ratio"])
    kit.bind_mesh_to_armature(mesh_obj, armature, bone_names)
    kit.bind_mesh_to_armature(lod1, armature, bone_names)
    bpy.context.view_layer.update()

    extents = kit.blender_extents(mesh_obj)
    if abs(extents["z"][0]) > 0.002:
        raise ValueError(f"character must stand on z=0, got {extents['z'][0]}")
    if abs(extents["x"][0] + extents["x"][1]) > 0.02:
        raise ValueError("character origin must sit between the feet on x")
    if abs(extents["y"][0] + extents["y"][1]) > 0.25:
        raise ValueError("character origin must sit between the feet on the front/back axis")
    height = extents["z"][1] - extents["z"][0]
    if abs(height - geometry["height_m"]) > 0.12:
        raise ValueError(f"character height {height:.3f} m is not close to the authored {geometry['height_m']} m")

    actions = spec["animations"]
    if set(actions) != set(ACTION_SPECS):
        raise SystemExit(f"character actions must be {sorted(ACTION_SPECS)}")
    created_actions = []
    for action_name in sorted(ACTION_SPECS):
        builder_fn, expected_frames, expected_loop = ACTION_SPECS[action_name]
        declared = actions[action_name]
        if declared.get("frames") != expected_frames or bool(declared.get("loop")) != expected_loop:
            raise SystemExit(f"action {action_name} must use {expected_frames} frames and loop={expected_loop}")
        created_actions.append(kit.create_action(armature, action_name, builder_fn()))

    mesh_metrics = kit.validate_mesh(
        mesh_obj, spec["budget"], weight_records=builder.weights, bone_names=bone_names)
    lod1_metrics = kit.validate_mesh(lod1, spec["budget"])
    kit.validate_object_weights(lod1, bone_names)
    sockets = [name for name in spec["sockets"]]
    for socket in sockets:
        bone = armature.data.bones[socket]
        if bone.use_deform:
            raise ValueError(f"socket {socket} must be non-deforming")
        if bone.parent is None:
            raise ValueError(f"socket {socket} must be parented into the skeleton")
    metrics = {
        **mesh_metrics,
        "bones": len(armature.data.bones),
        "bone_names": sorted(bone[0] for bone in bones),
        "sockets": sockets,
        "animations": sorted(action.name for action in created_actions),
        "action_lengths_s": {action.name: round(action.frame_range[1] / 30.0, 4)
                             for action in created_actions},
    }
    bounds = kit.godot_bounds(mesh_obj)
    lod1_bounds = kit.godot_bounds(lod1)
    lod1_ratio = round(lod1_metrics["triangles"] / mesh_metrics["triangles"], 4)
    if lod1_ratio > spec["budget"]["lod1_max_ratio"]:
        raise ValueError(f"LOD1 ratio {lod1_ratio} exceeds budget {spec['budget']['lod1_max_ratio']}")
    lods = [
        {"level": 0, "node": mesh_obj.name, "triangles": mesh_metrics["triangles"],
         "vertices": mesh_metrics["vertices"], "materials": mesh_metrics["materials"],
         "ratio": 1.0, "bounds_m": bounds},
        {"level": 1, "node": lod1.name, "triangles": lod1_metrics["triangles"],
         "vertices": lod1_metrics["vertices"], "materials": lod1_metrics["materials"],
         "ratio": lod1_ratio, "bounds_m": lod1_bounds},
    ]
    for key in ("x", "y", "z"):
        values = [corner for corner in extents[key]]
        if not all(abs(value) < 10 for value in values):
            raise ValueError("character bounds are implausible")

    bpy.ops.object.select_all(action="DESELECT")
    armature.select_set(True)
    mesh_obj.select_set(True)
    lod1.select_set(True)
    bpy.context.view_layer.objects.active = armature

    def export(target):
        result = bpy.ops.export_scene.gltf(
            filepath=str(target), export_format="GLB", export_yup=True, use_selection=True,
            export_vertex_color="ACTIVE", export_cameras=False, export_lights=False,
            export_animations=True, export_animation_mode="ACTIONS", export_nla_strips=False,
            export_optimize_animation_size=False, export_force_sampling=True,
            export_skins=True, export_def_bones=False, export_rest_position_armature=True,
            export_anim_single_armature=True, export_apply=False)
        if result != {"FINISHED"}:
            raise RuntimeError(f"GLB export did not finish: {result}")

    kit.export_and_write(spec, spec_sha256, glb_path, manifest_path,
                         "production/generators/character.py", metrics, bounds, spec["budget"], export,
                         textures=texture_records, lods=lods)


if __name__ == "__main__":
    main()
