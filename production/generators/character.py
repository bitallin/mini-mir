"""Generate the Phase 2 Waywatcher character sample with rig, sockets and check actions."""

import math

import bpy
from mathutils import Matrix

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
    silhouette = spec.get("silhouette", {})
    torso_mul = float(silhouette.get("torso_mul", 1.0))
    hip_mul = float(silhouette.get("hip_mul", 1.0))
    pauldron_mul = float(silhouette.get("pauldron_mul", 1.0))
    variant = spec.get("rig_variant", "male")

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
        (0, 0.0, 0.60, 0.238 * hip_mul, 0.185 * hip_mul),
        (0, 0.0, 0.70, 0.225 * hip_mul, 0.175 * hip_mul),
        (0, 0.0, 0.80, 0.210 * hip_mul, 0.160 * hip_mul),
    ], 12, 0.26, smooth=True)
    add(vertices, faces, "WaywatcherCloth", "leather", {"hips": 1.0}, smooth=True, context="tunic skirt")

    # Cuirass, harness and tabard.
    vertices, faces = kit.loft_geometry([
        (0, 0.005, 0.66, 0.178 * torso_mul, 0.138 * torso_mul),
        (0, 0.005, 0.80, 0.205 * torso_mul, 0.155 * torso_mul),
        (0, 0.005, 0.96, 0.225 * torso_mul, 0.165 * torso_mul),
        (0, 0.005, 1.12, 0.250 * torso_mul, 0.160 * torso_mul),
        (0, 0.005, 1.26, 0.225 * torso_mul, 0.150 * torso_mul),
        (0, 0.005, 1.34, 0.145 * torso_mul, 0.125 * torso_mul),
    ], 12, 0.26, smooth=True)
    add(vertices, faces, "WaywatcherCloth", "indigo", torso_weights, smooth=True, context="cuirass")
    vertices, faces = kit.loft_geometry([
        (0, 0.005, 0.77, 0.210 * torso_mul, 0.162 * torso_mul),
        (0, 0.005, 0.80, 0.216 * torso_mul, 0.168 * torso_mul),
        (0, 0.005, 0.85, 0.212 * torso_mul, 0.164 * torso_mul),
        (0, 0.005, 0.88, 0.203 * torso_mul, 0.156 * torso_mul),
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
            (center_x, 0.0, 1.245, 0.095 * pauldron_mul, 0.120 * pauldron_mul),
            (center_x, 0.0, 1.310, 0.140 * pauldron_mul, 0.140 * pauldron_mul),
            (center_x, 0.0, 1.385, 0.115 * pauldron_mul, 0.122 * pauldron_mul),
            (center_x, 0.0, 1.425, 0.050 * pauldron_mul, 0.060 * pauldron_mul),
        ], 10, 0.2, smooth=True)
        add(vertices, faces, "WaywatcherMetal", "brass", shoulder_weights, smooth=True, context="pauldron")
        vertices, faces = kit.loft_geometry([
            (center_x, 0.028, 1.295, 0.095 * pauldron_mul, 0.100 * pauldron_mul),
            (center_x, 0.028, 1.350, 0.108 * pauldron_mul, 0.108 * pauldron_mul),
            (center_x, 0.020, 1.392, 0.060 * pauldron_mul, 0.066 * pauldron_mul),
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

    if variant == "female":
        # Long tied braid and hood-side locks give the female silhouette a
        # readable rear/front cue for remote players and in combat.
        hair_points = [(0.0, -0.155, 1.54), (0.012, -0.205, 1.43), (-0.010, -0.238, 1.30),
                       (0.012, -0.250, 1.16), (0.0, -0.236, 1.04)]
        vertices, faces = kit.taper_geometry(hair_points, [0.050, 0.062, 0.052, 0.036, 0.014], 8)
        add(vertices, faces, "WaywatcherCloth", "hair", {"head": 0.55, "neck": 0.45},
            smooth=True, context="braid")
        vertices, faces = kit.loft_geometry([
            (0.0, -0.232, 1.19, 0.034, 0.030),
            (0.0, -0.236, 1.24, 0.044, 0.038),
            (0.0, -0.230, 1.28, 0.034, 0.030),
        ], 8, 0.2, smooth=True)
        add(vertices, faces, "WaywatcherMetal", "brass", {"chest": 0.6, "neck": 0.4}, context="braid clasp")
        for sign in (-1, 1):
            lock = [(0.105 * sign, 0.125, 1.500), (0.128 * sign, 0.142, 1.415),
                    (0.118 * sign, 0.132, 1.330), (0.100 * sign, 0.112, 1.275)]
            vertices, faces = kit.taper_geometry(lock, [0.026, 0.030, 0.024, 0.010], 6)
            add(vertices, faces, "WaywatcherCloth", "hair", {"head": 0.7, "neck": 0.3},
                smooth=True, context="hair lock")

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


# ---------------------------------------------------------------------------
# Action-combat clips. Skill clips are authored at 30 fps for exactly
# cast_ticks x 1.5 frames, so playing them at speed 1.0 spans the authoritative
# cast window and their strike key lands on impact_ticks x 1.5. The three
# combo clips share the 18-tick basic swing window with the strike on frame 6
# (0.2 s, matching impact_ticks=4).
# ---------------------------------------------------------------------------

UPPER_REST = {
    "chest": (0.0, 0.0, 0.0), "spine": (0.0, 0.0, 0.0), "head": (0.0, 0.0, 0.0),
    "upper_arm.l": (0.0, 0.0, 0.0), "forearm.l": (0.0, 0.0, 0.0), "hand.l": (0.0, 0.0, 0.0),
    "upper_arm.r": (0.0, 0.0, 0.0), "forearm.r": (0.0, 0.0, 0.0), "hand.r": (0.0, 0.0, 0.0),
    "thigh.l": (0.0, 0.0, 0.0), "thigh.r": (0.0, 0.0, 0.0),
    "shin.l": (0.0, 0.0, 0.0), "shin.r": (0.0, 0.0, 0.0),
    "cape_c": (0.0, 0.0, 0.0), "cape_l": (0.0, 0.0, 0.0), "cape_r": (0.0, 0.0, 0.0),
}


def _clip_tracks(poses, hips):
    """Build full tracks from sparse per-frame overrides and hip offsets."""
    tracks = {bone: {} for bone in UPPER_REST}
    for frame, overrides in poses.items():
        pose = dict(UPPER_REST)
        pose.update(overrides)
        for bone in UPPER_REST:
            tracks[bone][frame] = {"rotation_euler": pose[bone]}
    tracks["hips"] = {frame: {"location": location} for frame, location in hips.items()}
    return tracks


def _combo_tracks(frames, windup, strike, follow, recover, hips):
    """Shared three-beat combo structure: fast coil, strike, follow, settle."""
    windup_frame, strike_frame, follow_frame, recover_frame = frames
    poses = {
        0: dict(UPPER_REST),
        windup_frame: windup,
        strike_frame: strike,
        follow_frame: follow,
        recover_frame: recover,
        27: dict(UPPER_REST),
    }
    return _clip_tracks(poses, hips)


def attack_combo_a_tracks():
    # Right-to-left diagonal cut, the default opening hit.
    return _combo_tracks(
        (4, 6, 11, 19),
        {"chest": (-0.14, 0.0, 0.42), "spine": (-0.06, 0.0, 0.20), "head": (0.05, 0.0, -0.18),
         "upper_arm.r": (-0.58, 0.0, 0.70), "forearm.r": (-0.34, 0.0, 0.32),
         "upper_arm.l": (0.12, 0.0, 0.0),
         "thigh.l": (0.08, 0.0, 0.0), "thigh.r": (-0.06, 0.0, 0.0),
         "cape_c": (0.06, 0.0, -0.16), "cape_l": (0.04, 0.0, -0.10), "cape_r": (0.06, 0.0, -0.18)},
        {"chest": (0.26, 0.0, -0.40), "spine": (0.14, 0.0, -0.18), "head": (-0.10, 0.0, 0.26),
         "upper_arm.r": (0.66, 0.0, 0.18), "forearm.r": (0.42, 0.0, 0.08), "hand.r": (0.30, 0.0, 0.0),
         "upper_arm.l": (-0.28, 0.0, -0.16),
         "thigh.l": (-0.34, 0.0, 0.0), "thigh.r": (0.36, 0.0, 0.0),
         "cape_c": (-0.15, 0.0, 0.24), "cape_l": (-0.12, 0.0, 0.18), "cape_r": (-0.15, 0.0, 0.26)},
        {"chest": (0.14, 0.0, -0.18), "spine": (0.07, 0.0, -0.09), "head": (-0.05, 0.0, 0.12),
         "upper_arm.r": (0.32, 0.0, 0.12), "forearm.r": (0.24, 0.0, 0.04), "hand.r": (0.12, 0.0, 0.0),
         "upper_arm.l": (-0.12, 0.0, -0.05),
         "thigh.l": (-0.14, 0.0, 0.0), "thigh.r": (0.16, 0.0, 0.0),
         "cape_c": (-0.05, 0.0, 0.09), "cape_l": (-0.04, 0.0, 0.06), "cape_r": (-0.05, 0.0, 0.10)},
        {"chest": (0.04, 0.0, -0.04), "spine": (0.02, 0.0, -0.02),
         "upper_arm.r": (0.08, 0.0, 0.02), "forearm.r": (0.06, 0.0, 0.0),
         "cape_c": (-0.01, 0.0, 0.02)},
        {0: (0.0, 0.0, 0.0), 4: (0.0, -0.030, 0.0), 6: (0.0, 0.075, 0.0),
         11: (0.0, 0.030, 0.0), 19: (0.0, 0.006, 0.0), 27: (0.0, 0.0, 0.0)},
    )


def attack_combo_b_tracks():
    # Backhand return cut: coils across the body and sweeps outward.
    return _combo_tracks(
        (4, 6, 11, 19),
        {"chest": (-0.10, 0.0, -0.48), "spine": (-0.04, 0.0, -0.24), "head": (0.04, 0.0, 0.22),
         "upper_arm.r": (-0.22, 0.0, -0.50), "forearm.r": (-0.46, 0.0, 0.30),
         "upper_arm.l": (0.30, 0.0, 0.20),
         "thigh.l": (-0.10, 0.0, 0.0), "thigh.r": (0.14, 0.0, 0.0),
         "cape_c": (0.05, 0.0, 0.16), "cape_l": (0.04, 0.0, 0.12), "cape_r": (0.05, 0.0, 0.18)},
        {"chest": (0.20, 0.0, 0.48), "spine": (0.11, 0.0, 0.24), "head": (-0.08, 0.0, -0.26),
         "upper_arm.r": (0.52, 0.0, 0.74), "forearm.r": (0.30, 0.0, 0.24), "hand.r": (0.18, 0.0, -0.26),
         "upper_arm.l": (-0.20, 0.0, -0.34),
         "thigh.l": (0.26, 0.0, 0.0), "thigh.r": (-0.22, 0.0, 0.0),
         "cape_c": (-0.14, 0.0, -0.24), "cape_l": (-0.11, 0.0, -0.20), "cape_r": (-0.14, 0.0, -0.26)},
        {"chest": (0.10, 0.0, 0.20), "spine": (0.05, 0.0, 0.10), "head": (-0.04, 0.0, -0.10),
         "upper_arm.r": (0.26, 0.0, 0.38), "forearm.r": (0.16, 0.0, 0.14), "hand.r": (0.08, 0.0, -0.12),
         "upper_arm.l": (-0.08, 0.0, -0.14),
         "thigh.l": (0.10, 0.0, 0.0), "thigh.r": (-0.08, 0.0, 0.0),
         "cape_c": (-0.04, 0.0, -0.08), "cape_l": (-0.03, 0.0, -0.07), "cape_r": (-0.04, 0.0, -0.09)},
        {"chest": (0.03, 0.0, 0.04), "upper_arm.r": (0.06, 0.0, 0.08),
         "cape_c": (-0.01, 0.0, -0.02)},
        {0: (0.0, 0.0, 0.0), 4: (0.0, -0.024, 0.0), 6: (0.0, 0.064, 0.0),
         11: (0.0, 0.026, 0.0), 19: (0.0, 0.005, 0.0), 27: (0.0, 0.0, 0.0)},
    )


def attack_combo_c_tracks():
    # Finisher: both hands raise the blade high, then drive down into a deep
    # lunge with a longer follow-through and stronger cloth reaction.
    return _combo_tracks(
        (5, 6, 12, 21),
        {"chest": (-0.30, 0.0, 0.16), "spine": (-0.16, 0.0, 0.08), "head": (0.12, 0.0, -0.06),
         "upper_arm.r": (-0.82, 0.0, 0.42), "forearm.r": (-0.48, 0.0, 0.22), "hand.r": (-0.20, 0.0, 0.0),
         "upper_arm.l": (-0.78, 0.0, -0.40), "forearm.l": (-0.46, 0.0, -0.20),
         "thigh.l": (0.12, 0.0, 0.0), "thigh.r": (-0.10, 0.0, 0.0),
         "cape_c": (0.10, 0.0, -0.08), "cape_l": (0.08, 0.0, -0.06), "cape_r": (0.10, 0.0, -0.09)},
        {"chest": (0.42, 0.0, -0.08), "spine": (0.24, 0.0, -0.04), "head": (-0.18, 0.0, 0.04),
         "upper_arm.r": (0.86, 0.0, 0.10), "forearm.r": (0.48, 0.0, 0.06), "hand.r": (0.34, 0.0, 0.0),
         "upper_arm.l": (0.80, 0.0, -0.10), "forearm.l": (0.44, 0.0, -0.05),
         "thigh.l": (-0.46, 0.0, 0.0), "thigh.r": (0.48, 0.0, 0.0), "shin.l": (0.22, 0.0, 0.0),
         "cape_c": (-0.24, 0.0, 0.10), "cape_l": (-0.20, 0.0, 0.08), "cape_r": (-0.24, 0.0, 0.11)},
        {"chest": (0.54, 0.0, -0.06), "spine": (0.30, 0.0, -0.03), "head": (-0.16, 0.0, 0.04),
         "upper_arm.r": (0.72, 0.0, 0.08), "forearm.r": (0.52, 0.0, 0.04), "hand.r": (0.42, 0.0, 0.0),
         "upper_arm.l": (0.66, 0.0, -0.08), "forearm.l": (0.46, 0.0, -0.04),
         "thigh.l": (-0.50, 0.0, 0.0), "thigh.r": (0.50, 0.0, 0.0), "shin.l": (0.34, 0.0, 0.0),
         "cape_c": (-0.16, 0.0, 0.06), "cape_l": (-0.13, 0.0, 0.05), "cape_r": (-0.16, 0.0, 0.07)},
        {"chest": (0.14, 0.0, -0.02), "spine": (0.07, 0.0, -0.01),
         "upper_arm.r": (0.20, 0.0, 0.02), "forearm.r": (0.16, 0.0, 0.0), "hand.r": (0.08, 0.0, 0.0),
         "upper_arm.l": (0.14, 0.0, -0.02),
         "thigh.l": (-0.12, 0.0, 0.0), "thigh.r": (0.12, 0.0, 0.0)},
        {0: (0.0, 0.0, 0.0), 5: (0.0, -0.040, 0.0), 6: (0.0, 0.105, 0.0),
         12: (0.0, 0.036, 0.0), 21: (0.0, 0.008, 0.0), 27: (0.0, 0.0, 0.0)},
    )


def _skill_tracks(timeline):
    """timeline: list of (frame, overrides, hips_location)."""
    poses = {}
    hips = {}
    for frame, overrides, location in timeline:
        poses[frame] = overrides
        hips[frame] = location
    return _clip_tracks(poses, hips)


def skill_flame_wheel_tracks():
    # 33 frames / impact 9 (cast 22, impact 6 ticks): spin outward into a fire arc.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (5, {"chest": (-0.14, 0.0, 0.72), "spine": (-0.07, 0.0, 0.34), "head": (0.06, 0.0, -0.30),
             "upper_arm.r": (-0.42, 0.0, 0.92), "forearm.r": (-0.30, 0.0, 0.36),
             "upper_arm.l": (0.36, 0.0, 0.22), "cape_c": (0.08, 0.0, -0.24), "cape_r": (0.08, 0.0, -0.26)},
         (0.0, -0.036, 0.0)),
        (9, {"chest": (0.16, 0.0, -0.86), "spine": (0.08, 0.0, -0.40), "head": (-0.08, 0.0, 0.34),
             "upper_arm.r": (0.58, 0.0, 0.62), "forearm.r": (0.30, 0.0, 0.20), "hand.r": (0.24, 0.0, -0.20),
             "upper_arm.l": (-0.34, 0.0, -0.46), "thigh.l": (-0.24, 0.0, 0.0), "thigh.r": (0.24, 0.0, 0.0),
             "cape_c": (-0.22, 0.0, 0.34), "cape_l": (-0.18, 0.0, 0.26), "cape_r": (-0.22, 0.0, 0.36)},
         (0.0, 0.060, 0.0)),
        (15, {"chest": (0.10, 0.0, -0.46), "spine": (0.05, 0.0, -0.22), "head": (-0.04, 0.0, 0.18),
              "upper_arm.r": (0.34, 0.0, 0.34), "forearm.r": (0.20, 0.0, 0.10), "hand.r": (0.12, 0.0, -0.10),
              "upper_arm.l": (-0.16, 0.0, -0.22), "thigh.l": (-0.10, 0.0, 0.0), "thigh.r": (0.10, 0.0, 0.0),
              "cape_c": (-0.08, 0.0, 0.12), "cape_l": (-0.06, 0.0, 0.10), "cape_r": (-0.08, 0.0, 0.13)},
         (0.0, 0.020, 0.0)),
        (23, {"chest": (0.04, 0.0, -0.14), "spine": (0.02, 0.0, -0.06),
              "upper_arm.r": (0.10, 0.0, 0.08), "upper_arm.l": (-0.04, 0.0, -0.04),
              "cape_c": (-0.02, 0.0, 0.03)}, (0.0, 0.004, 0.0)),
        (33, rest, (0.0, 0.0, 0.0)),
    ])


def skill_moon_cleave_tracks():
    # 24 frames / impact 6 (cast 16, impact 4 ticks): quick low shadow cut.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (3, {"chest": (-0.12, 0.0, 0.38), "spine": (-0.05, 0.0, 0.18), "head": (0.04, 0.0, -0.18),
             "upper_arm.r": (-0.42, 0.0, 0.64), "forearm.r": (-0.26, 0.0, 0.22),
             "upper_arm.l": (0.20, 0.0, 0.0), "cape_c": (0.05, 0.0, -0.14)},
         (0.0, -0.024, 0.0)),
        (6, {"chest": (0.26, 0.0, -0.44), "spine": (0.13, 0.0, -0.22), "head": (-0.10, 0.0, 0.26),
             "upper_arm.r": (0.60, 0.0, 0.42), "forearm.r": (0.38, 0.0, 0.14), "hand.r": (0.26, 0.0, -0.14),
             "upper_arm.l": (-0.24, 0.0, -0.20), "thigh.l": (-0.28, 0.0, 0.0), "thigh.r": (0.28, 0.0, 0.0),
             "cape_c": (-0.18, 0.0, 0.26), "cape_l": (-0.14, 0.0, 0.20), "cape_r": (-0.18, 0.0, 0.28)},
         (0.0, 0.068, 0.0)),
        (10, {"chest": (0.16, 0.0, -0.20), "spine": (0.08, 0.0, -0.10), "head": (-0.05, 0.0, 0.12),
              "upper_arm.r": (0.36, 0.0, 0.32), "forearm.r": (0.22, 0.0, 0.08),
              "upper_arm.l": (-0.10, 0.0, -0.10), "thigh.l": (-0.12, 0.0, 0.0), "thigh.r": (0.12, 0.0, 0.0),
              "cape_c": (-0.08, 0.0, 0.12)}, (0.0, 0.022, 0.0)),
        (16, {"chest": (0.05, 0.0, -0.06), "spine": (0.02, 0.0, -0.03),
              "upper_arm.r": (0.12, 0.0, 0.10), "cape_c": (-0.02, 0.0, 0.04)}, (0.0, 0.005, 0.0)),
        (24, rest, (0.0, 0.0, 0.0)),
    ])


def skill_iron_vow_tracks():
    # 15 frames / impact 6 (cast 10, impact 4 ticks): plant feet, cross then brace.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (4, {"chest": (-0.08, 0.0, 0.0), "spine": (-0.04, 0.0, 0.0), "head": (0.06, 0.0, 0.0),
             "upper_arm.r": (-0.34, 0.0, 0.18), "forearm.r": (-0.48, 0.0, -0.30),
             "upper_arm.l": (-0.34, 0.0, -0.18), "forearm.l": (-0.48, 0.0, 0.30),
             "thigh.l": (0.06, 0.0, 0.0), "thigh.r": (-0.06, 0.0, 0.0),
             "cape_c": (0.06, 0.0, 0.0), "cape_l": (0.04, 0.0, 0.0), "cape_r": (0.04, 0.0, 0.0)},
         (0.0, -0.028, 0.0)),
        (6, {"chest": (0.14, 0.0, 0.0), "spine": (0.07, 0.0, 0.0), "head": (-0.06, 0.0, 0.0),
             "upper_arm.r": (0.10, 0.0, 0.36), "forearm.r": (-0.52, 0.0, -0.54), "hand.r": (0.10, 0.0, 0.0),
             "upper_arm.l": (0.10, 0.0, -0.36), "forearm.l": (-0.52, 0.0, 0.54),
             "thigh.l": (0.14, 0.0, 0.0), "thigh.r": (-0.14, 0.0, 0.0),
             "cape_c": (-0.10, 0.0, 0.0), "cape_l": (-0.08, 0.0, 0.0), "cape_r": (-0.08, 0.0, 0.0)},
         (0.0, -0.050, 0.0)),
        (10, {"chest": (0.06, 0.0, 0.0), "spine": (0.03, 0.0, 0.0),
              "upper_arm.r": (0.04, 0.0, 0.22), "forearm.r": (-0.34, 0.0, -0.38),
              "upper_arm.l": (0.04, 0.0, -0.22), "forearm.l": (-0.34, 0.0, 0.38),
              "thigh.l": (0.08, 0.0, 0.0), "thigh.r": (-0.08, 0.0, 0.0),
              "cape_c": (-0.04, 0.0, 0.0)}, (0.0, -0.022, 0.0)),
        (15, rest, (0.0, 0.0, 0.0)),
    ])


def skill_half_moon_tracks():
    # 27 frames / impact 20 (cast 18, impact 13 ticks): slow 230-degree wind-up
    # that unwinds through the whole torso, inviting a step-in before release.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (11, {"chest": (-0.12, 0.0, 0.92), "spine": (-0.06, 0.0, 0.44), "head": (0.06, 0.0, -0.36),
              "upper_arm.r": (-0.36, 0.0, 1.02), "forearm.r": (-0.28, 0.0, 0.30),
              "upper_arm.l": (0.42, 0.0, 0.30), "forearm.l": (0.10, 0.0, 0.0),
              "thigh.l": (0.10, 0.0, 0.0), "thigh.r": (-0.08, 0.0, 0.0),
              "cape_c": (0.10, 0.0, -0.30), "cape_l": (0.08, 0.0, -0.24), "cape_r": (0.10, 0.0, -0.32)},
         (0.0, -0.040, 0.0)),
        (16, {"chest": (-0.04, 0.0, 0.44), "spine": (-0.02, 0.0, 0.22), "head": (0.02, 0.0, -0.18),
              "upper_arm.r": (-0.10, 0.0, 0.96), "forearm.r": (-0.22, 0.0, 0.34),
              "upper_arm.l": (0.22, 0.0, 0.12),
              "thigh.l": (0.04, 0.0, 0.0), "thigh.r": (-0.04, 0.0, 0.0),
              "cape_c": (0.04, 0.0, -0.12)}, (0.0, -0.018, 0.0)),
        (20, {"chest": (0.10, 0.0, -1.04), "spine": (0.05, 0.0, -0.50), "head": (-0.06, 0.0, 0.44),
              "upper_arm.r": (0.34, 0.0, 0.90), "forearm.r": (0.26, 0.0, 0.16), "hand.r": (0.20, 0.0, -0.28),
              "upper_arm.l": (-0.44, 0.0, -0.56), "forearm.l": (-0.20, 0.0, 0.0),
              "thigh.l": (-0.30, 0.0, 0.0), "thigh.r": (0.34, 0.0, 0.0),
              "cape_c": (-0.26, 0.0, 0.44), "cape_l": (-0.20, 0.0, 0.34), "cape_r": (-0.26, 0.0, 0.46)},
         (0.0, 0.066, 0.0)),
        (23, {"chest": (0.14, 0.0, -0.70), "spine": (0.07, 0.0, -0.34), "head": (-0.06, 0.0, 0.28),
              "upper_arm.r": (0.28, 0.0, 0.62), "forearm.r": (0.22, 0.0, 0.10), "hand.r": (0.14, 0.0, -0.18),
              "upper_arm.l": (-0.28, 0.0, -0.36), "thigh.l": (-0.18, 0.0, 0.0), "thigh.r": (0.20, 0.0, 0.0),
              "cape_c": (-0.16, 0.0, 0.26), "cape_l": (-0.12, 0.0, 0.20), "cape_r": (-0.16, 0.0, 0.28)},
         (0.0, 0.030, 0.0)),
        (27, rest, (0.0, 0.0, 0.0)),
    ])


def skill_pierce_thrust_tracks():
    # 21 frames / impact 14 (cast 14, impact 9 ticks): draw the point to the hip
    # then drive it straight forward with a full lunge.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (8, {"chest": (0.04, 0.0, 0.52), "spine": (0.02, 0.0, 0.24), "head": (-0.02, 0.0, -0.32),
             "upper_arm.r": (-0.42, 0.0, 0.22), "forearm.r": (-0.48, 0.0, 0.10), "hand.r": (-0.10, 0.0, 0.0),
             "upper_arm.l": (0.34, 0.0, 0.12), "forearm.l": (0.24, 0.0, 0.0),
             "thigh.l": (0.16, 0.0, 0.0), "thigh.r": (-0.16, 0.0, 0.0),
             "cape_c": (0.06, 0.0, -0.16), "cape_l": (0.05, 0.0, -0.12), "cape_r": (0.05, 0.0, -0.14)},
         (0.0, -0.034, 0.0)),
        (14, {"chest": (0.30, 0.0, -0.34), "spine": (0.15, 0.0, -0.16), "head": (-0.12, 0.0, 0.28),
              "upper_arm.r": (0.78, 0.0, -0.06), "forearm.r": (0.20, 0.0, 0.0), "hand.r": (0.04, 0.0, 0.0),
              "upper_arm.l": (-0.46, 0.0, -0.16), "forearm.l": (-0.20, 0.0, 0.0),
              "thigh.l": (-0.44, 0.0, 0.0), "thigh.r": (0.46, 0.0, 0.0), "shin.l": (0.22, 0.0, 0.0),
              "cape_c": (-0.22, 0.0, 0.22), "cape_l": (-0.18, 0.0, 0.16), "cape_r": (-0.22, 0.0, 0.24)},
         (0.0, 0.090, 0.0)),
        (17, {"chest": (0.20, 0.0, -0.22), "spine": (0.10, 0.0, -0.10), "head": (-0.08, 0.0, 0.18),
              "upper_arm.r": (0.60, 0.0, -0.02), "forearm.r": (0.16, 0.0, 0.0),
              "upper_arm.l": (-0.28, 0.0, -0.10), "thigh.l": (-0.28, 0.0, 0.0), "thigh.r": (0.30, 0.0, 0.0),
              "cape_c": (-0.12, 0.0, 0.12), "cape_l": (-0.10, 0.0, 0.09), "cape_r": (-0.12, 0.0, 0.13)},
         (0.0, 0.050, 0.0)),
        (21, rest, (0.0, 0.0, 0.0)),
    ])


def skill_fire_sword_tracks():
    # 21 frames / impact 12 (cast 14, impact 8 ticks): raise the saber overhead
    # like a torch, then bring it down across the chest to kindle the blade.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (7, {"chest": (-0.16, 0.0, 0.12), "spine": (-0.08, 0.0, 0.06), "head": (0.08, 0.0, -0.06),
             "upper_arm.r": (-0.86, 0.0, 0.34), "forearm.r": (-0.52, 0.0, 0.16), "hand.r": (-0.24, 0.0, 0.0),
             "upper_arm.l": (-0.24, 0.0, -0.34), "forearm.l": (-0.32, 0.0, 0.22),
             "thigh.l": (0.08, 0.0, 0.0), "thigh.r": (-0.08, 0.0, 0.0),
             "cape_c": (0.08, 0.0, -0.08), "cape_l": (0.06, 0.0, -0.06), "cape_r": (0.08, 0.0, -0.08)},
         (0.0, -0.026, 0.0)),
        (12, {"chest": (0.24, 0.0, -0.18), "spine": (0.12, 0.0, -0.08), "head": (-0.10, 0.0, 0.12),
              "upper_arm.r": (0.46, 0.0, 0.24), "forearm.r": (0.48, 0.0, 0.18), "hand.r": (0.30, 0.0, 0.0),
              "upper_arm.l": (0.30, 0.0, -0.22), "forearm.l": (0.42, 0.0, 0.22),
              "thigh.l": (-0.20, 0.0, 0.0), "thigh.r": (0.20, 0.0, 0.0),
              "cape_c": (-0.16, 0.0, 0.12), "cape_l": (-0.12, 0.0, 0.09), "cape_r": (-0.16, 0.0, 0.13)},
         (0.0, 0.040, 0.0)),
        (16, {"chest": (0.12, 0.0, -0.08), "spine": (0.06, 0.0, -0.04),
              "upper_arm.r": (0.28, 0.0, 0.16), "forearm.r": (0.34, 0.0, 0.12), "hand.r": (0.18, 0.0, 0.0),
              "upper_arm.l": (0.16, 0.0, -0.12), "forearm.l": (0.24, 0.0, 0.12),
              "cape_c": (-0.06, 0.0, 0.05)}, (0.0, 0.016, 0.0)),
        (21, rest, (0.0, 0.0, 0.0)),
    ])


def skill_wild_charge_tracks():
    # 21 frames / impact 12 (cast 14, impact 8 ticks): crouch, drop the shoulder
    # and drive forward; the server owns the actual 3.2 m displacement.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (5, {"chest": (0.26, 0.0, 0.28), "spine": (0.12, 0.0, 0.14), "head": (-0.18, 0.0, -0.20),
             "upper_arm.r": (-0.30, 0.0, 0.22), "forearm.r": (-0.52, 0.0, 0.10),
             "upper_arm.l": (0.46, 0.0, 0.18), "forearm.l": (0.34, 0.0, 0.0),
             "thigh.l": (0.34, 0.0, 0.0), "thigh.r": (-0.30, 0.0, 0.0), "shin.l": (0.20, 0.0, 0.0),
             "cape_c": (0.12, 0.0, -0.12), "cape_l": (0.08, 0.0, -0.08), "cape_r": (0.08, 0.0, -0.10)},
         (0.0, -0.060, 0.0)),
        (8, {"chest": (0.42, 0.0, 0.10), "spine": (0.20, 0.0, 0.04), "head": (-0.26, 0.0, -0.06),
             "upper_arm.r": (0.10, 0.0, 0.04), "forearm.r": (-0.62, 0.0, 0.18), "hand.r": (-0.16, 0.0, 0.0),
             "upper_arm.l": (0.62, 0.0, 0.08), "forearm.l": (0.46, 0.0, 0.0),
             "thigh.l": (0.48, 0.0, 0.0), "thigh.r": (-0.44, 0.0, 0.0), "shin.l": (0.34, 0.0, 0.0),
             "cape_c": (0.24, 0.0, 0.04), "cape_l": (0.20, 0.0, 0.03), "cape_r": (0.20, 0.0, 0.03)},
         (0.0, 0.036, 0.0)),
        (12, {"chest": (0.50, 0.0, -0.26), "spine": (0.24, 0.0, -0.12), "head": (-0.24, 0.0, 0.20),
              "upper_arm.r": (0.44, 0.0, 0.34), "forearm.r": (0.26, 0.0, 0.14), "hand.r": (0.12, 0.0, 0.0),
              "upper_arm.l": (0.66, 0.0, -0.06), "forearm.l": (0.40, 0.0, -0.04),
              "thigh.l": (-0.44, 0.0, 0.0), "thigh.r": (0.50, 0.0, 0.0), "shin.l": (0.24, 0.0, 0.0),
              "cape_c": (-0.26, 0.0, 0.28), "cape_l": (-0.22, 0.0, 0.20), "cape_r": (-0.24, 0.0, 0.30)},
         (0.0, 0.096, 0.0)),
        (16, {"chest": (0.22, 0.0, -0.10), "spine": (0.10, 0.0, -0.05), "head": (-0.10, 0.0, 0.08),
              "upper_arm.r": (0.24, 0.0, 0.16), "forearm.r": (0.14, 0.0, 0.06),
              "upper_arm.l": (0.26, 0.0, -0.04), "thigh.l": (-0.20, 0.0, 0.0), "thigh.r": (0.22, 0.0, 0.0),
              "cape_c": (-0.10, 0.0, 0.10), "cape_l": (-0.08, 0.0, 0.08), "cape_r": (-0.10, 0.0, 0.11)},
         (0.0, 0.040, 0.0)),
        (21, rest, (0.0, 0.0, 0.0)),
    ])


def skill_sky_cleave_tracks():
    # 39 frames / impact 26 (cast 26, impact 17 ticks): long two-handed raise,
    # then a committed overhead cleave with a deep landing pose.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (14, {"chest": (-0.34, 0.0, 0.12), "spine": (-0.18, 0.0, 0.06), "head": (0.14, 0.0, -0.04),
              "upper_arm.r": (-0.94, 0.0, 0.36), "forearm.r": (-0.56, 0.0, 0.18), "hand.r": (-0.26, 0.0, 0.0),
              "upper_arm.l": (-0.90, 0.0, -0.34), "forearm.l": (-0.54, 0.0, -0.16),
              "thigh.l": (0.14, 0.0, 0.0), "thigh.r": (-0.12, 0.0, 0.0),
              "cape_c": (0.14, 0.0, -0.10), "cape_l": (0.11, 0.0, -0.08), "cape_r": (0.14, 0.0, -0.11)},
         (0.0, -0.054, 0.0)),
        (22, {"chest": (-0.42, 0.0, 0.06), "spine": (-0.22, 0.0, 0.03), "head": (0.18, 0.0, -0.02),
              "upper_arm.r": (-1.02, 0.0, 0.28), "forearm.r": (-0.60, 0.0, 0.14), "hand.r": (-0.32, 0.0, 0.0),
              "upper_arm.l": (-0.98, 0.0, -0.28), "forearm.l": (-0.58, 0.0, -0.12),
              "thigh.l": (0.18, 0.0, 0.0), "thigh.r": (-0.16, 0.0, 0.0),
              "cape_c": (0.18, 0.0, -0.06), "cape_l": (0.14, 0.0, -0.05), "cape_r": (0.18, 0.0, -0.06)},
         (0.0, -0.066, 0.0)),
        (26, {"chest": (0.52, 0.0, -0.10), "spine": (0.30, 0.0, -0.05), "head": (-0.24, 0.0, 0.06),
              "upper_arm.r": (0.94, 0.0, 0.08), "forearm.r": (0.54, 0.0, 0.04), "hand.r": (0.38, 0.0, 0.0),
              "upper_arm.l": (0.88, 0.0, -0.08), "forearm.l": (0.50, 0.0, -0.04),
              "thigh.l": (-0.54, 0.0, 0.0), "thigh.r": (0.56, 0.0, 0.0), "shin.l": (0.30, 0.0, 0.0),
              "cape_c": (-0.32, 0.0, 0.12), "cape_l": (-0.26, 0.0, 0.10), "cape_r": (-0.32, 0.0, 0.13)},
         (0.0, 0.122, 0.0)),
        (31, {"chest": (0.60, 0.0, -0.08), "spine": (0.34, 0.0, -0.04), "head": (-0.22, 0.0, 0.05),
              "upper_arm.r": (0.72, 0.0, 0.06), "forearm.r": (0.56, 0.0, 0.02), "hand.r": (0.46, 0.0, 0.0),
              "upper_arm.l": (0.68, 0.0, -0.06), "forearm.l": (0.50, 0.0, -0.02),
              "thigh.l": (-0.58, 0.0, 0.0), "thigh.r": (0.58, 0.0, 0.0), "shin.l": (0.42, 0.0, 0.0),
              "cape_c": (-0.20, 0.0, 0.08), "cape_l": (-0.16, 0.0, 0.06), "cape_r": (-0.20, 0.0, 0.09)},
         (0.0, 0.088, 0.0)),
        (35, {"chest": (0.22, 0.0, -0.03), "spine": (0.12, 0.0, -0.02),
              "upper_arm.r": (0.26, 0.0, 0.03), "forearm.r": (0.20, 0.0, 0.0), "hand.r": (0.10, 0.0, 0.0),
              "upper_arm.l": (0.22, 0.0, -0.03), "forearm.l": (0.16, 0.0, 0.0),
              "thigh.l": (-0.16, 0.0, 0.0), "thigh.r": (0.16, 0.0, 0.0)}, (0.0, 0.022, 0.0)),
        (39, rest, (0.0, 0.0, 0.0)),
    ])


def skill_sun_chase_tracks():
    # 42 frames / impact 27 (cast 28, impact 18 ticks): gather fire at the far
    # hip, then release a long horizontal blade wave toward the target line.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (15, {"chest": (-0.14, 0.0, 0.80), "spine": (-0.07, 0.0, 0.38), "head": (0.06, 0.0, -0.32),
              "upper_arm.r": (-0.46, 0.0, 0.88), "forearm.r": (-0.42, 0.0, 0.26), "hand.r": (-0.16, 0.0, 0.0),
              "upper_arm.l": (0.40, 0.0, 0.30), "forearm.l": (0.18, 0.0, 0.0),
              "thigh.l": (0.16, 0.0, 0.0), "thigh.r": (-0.14, 0.0, 0.0),
              "cape_c": (0.12, 0.0, -0.26), "cape_l": (0.09, 0.0, -0.20), "cape_r": (0.12, 0.0, -0.28)},
         (0.0, -0.050, 0.0)),
        (23, {"chest": (-0.06, 0.0, 0.48), "spine": (-0.03, 0.0, 0.24), "head": (0.03, 0.0, -0.20),
              "upper_arm.r": (-0.30, 0.0, 0.96), "forearm.r": (-0.34, 0.0, 0.24), "hand.r": (-0.08, 0.0, 0.0),
              "upper_arm.l": (0.30, 0.0, 0.14), "forearm.l": (0.10, 0.0, 0.0),
              "thigh.l": (0.08, 0.0, 0.0), "thigh.r": (-0.08, 0.0, 0.0),
              "cape_c": (0.06, 0.0, -0.14)}, (0.0, -0.026, 0.0)),
        (27, {"chest": (0.28, 0.0, -0.72), "spine": (0.14, 0.0, -0.34), "head": (-0.12, 0.0, 0.36),
              "upper_arm.r": (0.78, 0.0, 0.44), "forearm.r": (0.34, 0.0, 0.12), "hand.r": (0.22, 0.0, -0.26),
              "upper_arm.l": (-0.40, 0.0, -0.46), "forearm.l": (-0.18, 0.0, 0.0),
              "thigh.l": (-0.44, 0.0, 0.0), "thigh.r": (0.44, 0.0, 0.0), "shin.l": (0.22, 0.0, 0.0),
              "cape_c": (-0.28, 0.0, 0.38), "cape_l": (-0.22, 0.0, 0.30), "cape_r": (-0.28, 0.0, 0.40)},
         (0.0, 0.094, 0.0)),
        (33, {"chest": (0.30, 0.0, -0.44), "spine": (0.15, 0.0, -0.20), "head": (-0.10, 0.0, 0.22),
              "upper_arm.r": (0.62, 0.0, 0.30), "forearm.r": (0.26, 0.0, 0.08), "hand.r": (0.14, 0.0, -0.16),
              "upper_arm.l": (-0.24, 0.0, -0.26), "thigh.l": (-0.30, 0.0, 0.0), "thigh.r": (0.30, 0.0, 0.0),
              "shin.l": (0.14, 0.0, 0.0),
              "cape_c": (-0.14, 0.0, 0.18), "cape_l": (-0.11, 0.0, 0.14), "cape_r": (-0.14, 0.0, 0.19)},
         (0.0, 0.056, 0.0)),
        (37, {"chest": (0.10, 0.0, -0.10), "spine": (0.05, 0.0, -0.05),
              "upper_arm.r": (0.22, 0.0, 0.10), "forearm.r": (0.12, 0.0, 0.02),
              "upper_arm.l": (-0.06, 0.0, -0.08), "thigh.l": (-0.08, 0.0, 0.0), "thigh.r": (0.08, 0.0, 0.0),
              "cape_c": (-0.04, 0.0, 0.05)}, (0.0, 0.016, 0.0)),
        (42, rest, (0.0, 0.0, 0.0)),
    ])


def skill_battle_trance_tracks():
    # 15 frames (toggle, no server cast): short roar that throws the arms wide.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (5, {"chest": (-0.14, 0.0, 0.0), "spine": (-0.08, 0.0, 0.0), "head": (-0.20, 0.0, 0.0),
             "upper_arm.r": (-0.46, 0.0, 0.58), "forearm.r": (-0.42, 0.0, 0.12),
             "upper_arm.l": (-0.46, 0.0, -0.58), "forearm.l": (-0.42, 0.0, -0.12),
             "thigh.l": (0.10, 0.0, 0.0), "thigh.r": (-0.10, 0.0, 0.0),
             "cape_c": (0.16, 0.0, 0.0), "cape_l": (0.12, 0.0, -0.06), "cape_r": (0.12, 0.0, 0.06)},
         (0.0, -0.036, 0.0)),
        (9, {"chest": (-0.06, 0.0, 0.0), "spine": (-0.04, 0.0, 0.0), "head": (-0.10, 0.0, 0.0),
             "upper_arm.r": (-0.32, 0.0, 0.46), "forearm.r": (-0.34, 0.0, 0.10),
             "upper_arm.l": (-0.32, 0.0, -0.46), "forearm.l": (-0.34, 0.0, -0.10),
             "cape_c": (0.10, 0.0, 0.0), "cape_l": (0.08, 0.0, -0.04), "cape_r": (0.08, 0.0, 0.04)},
         (0.0, -0.018, 0.0)),
        (15, rest, (0.0, 0.0, 0.0)),
    ])


def stun_tracks():
    # 18-frame hit reaction for control/lockout feedback; loops only while held.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (4, {"chest": (-0.26, 0.0, 0.28), "spine": (-0.12, 0.0, 0.14), "head": (0.22, 0.0, -0.24),
             "upper_arm.r": (0.24, 0.0, 0.34), "forearm.r": (0.16, 0.0, 0.10),
             "upper_arm.l": (0.30, 0.0, -0.26), "forearm.l": (0.18, 0.0, -0.08),
             "thigh.l": (0.16, 0.0, 0.0), "thigh.r": (-0.14, 0.0, 0.0),
             "cape_c": (0.10, 0.0, -0.10), "cape_l": (0.08, 0.0, -0.08), "cape_r": (0.08, 0.0, -0.06)},
         (0.0, -0.034, 0.0)),
        (10, {"chest": (0.08, 0.0, -0.12), "spine": (0.04, 0.0, -0.06), "head": (0.10, 0.0, 0.14),
              "upper_arm.r": (0.10, 0.0, 0.18), "forearm.r": (0.06, 0.0, 0.04),
              "upper_arm.l": (0.14, 0.0, -0.14), "thigh.l": (0.06, 0.0, 0.0), "thigh.r": (-0.06, 0.0, 0.0),
              "cape_c": (0.04, 0.0, 0.05)}, (0.0, -0.018, 0.0)),
        (18, rest, (0.0, 0.0, 0.0)),
    ])


def combat_idle_tracks():
    # 30-frame guard stance loop: weapon up, weight settled, small breathing.
    ready = {"chest": (0.06, 0.0, 0.16), "spine": (0.03, 0.0, 0.08), "head": (-0.04, 0.0, -0.12),
             "upper_arm.r": (-0.30, 0.0, 0.26), "forearm.r": (-0.58, 0.0, 0.16), "hand.r": (0.10, 0.0, 0.0),
             "upper_arm.l": (0.14, 0.0, -0.16), "forearm.l": (-0.24, 0.0, -0.08),
             "thigh.l": (-0.12, 0.0, 0.0), "thigh.r": (0.10, 0.0, 0.0),
             "shin.l": (0.08, 0.0, 0.0), "shin.r": (0.06, 0.0, 0.0),
             "cape_c": (0.04, 0.0, -0.04), "cape_l": (0.03, 0.0, -0.03), "cape_r": (0.04, 0.0, -0.04)}
    breath = dict(ready)
    breath.update({"chest": (0.08, 0.0, 0.18), "spine": (0.04, 0.0, 0.09), "head": (-0.05, 0.0, -0.13),
                   "forearm.r": (-0.62, 0.0, 0.18), "upper_arm.r": (-0.32, 0.0, 0.28),
                   "cape_c": (0.07, 0.0, -0.05)})
    return _skill_tracks([
        (0, ready, (0.0, -0.020, 0.0)),
        (10, breath, (0.0, -0.028, 0.0)),
        (20, ready, (0.0, -0.022, 0.0)),
        (30, ready, (0.0, -0.020, 0.0)),
    ])


def run_tracks():
    # 18-frame sprint loop (0.6 s) with a stronger lean and stride than walk.
    rest = dict(UPPER_REST)
    stride_a = {"chest": (0.22, 0.08, 0.10), "spine": (0.10, 0.04, 0.05), "head": (-0.18, 0.0, -0.08),
                "upper_arm.l": (0.62, 0.0, 0.0), "forearm.l": (-0.34, 0.0, 0.0),
                "upper_arm.r": (-0.58, 0.0, 0.12), "forearm.r": (-0.30, 0.0, 0.08),
                "thigh.l": (-0.68, 0.0, 0.0), "thigh.r": (0.58, 0.0, 0.0),
                "shin.l": (0.30, 0.0, 0.0), "shin.r": (0.62, 0.0, 0.0),
                "cape_c": (0.28, 0.0, -0.06), "cape_l": (0.24, 0.0, -0.04), "cape_r": (0.28, 0.0, -0.07)}
    pass_a = {"chest": (0.24, 0.0, 0.0), "spine": (0.12, 0.0, 0.0), "head": (-0.20, 0.0, 0.0),
              "upper_arm.l": (0.20, 0.0, 0.0), "forearm.l": (-0.42, 0.0, 0.0),
              "upper_arm.r": (-0.16, 0.0, 0.08), "forearm.r": (-0.44, 0.0, 0.06),
              "thigh.l": (-0.10, 0.0, 0.0), "thigh.r": (0.14, 0.0, 0.0),
              "shin.l": (0.42, 0.0, 0.0), "shin.r": (0.34, 0.0, 0.0),
              "cape_c": (0.34, 0.0, 0.0), "cape_l": (0.28, 0.0, 0.0), "cape_r": (0.34, 0.0, 0.02)}
    stride_b = {"chest": (0.22, -0.08, -0.10), "spine": (0.10, -0.04, -0.05), "head": (-0.18, 0.0, 0.08),
                "upper_arm.l": (-0.58, 0.0, 0.0), "forearm.l": (-0.30, 0.0, 0.0),
                "upper_arm.r": (0.62, 0.0, -0.10), "forearm.r": (0.34, 0.0, -0.06),
                "thigh.l": (0.58, 0.0, 0.0), "thigh.r": (-0.68, 0.0, 0.0),
                "shin.l": (0.62, 0.0, 0.0), "shin.r": (0.30, 0.0, 0.0),
                "cape_c": (0.28, 0.0, 0.06), "cape_l": (0.24, 0.0, 0.04), "cape_r": (0.28, 0.0, 0.07)}
    pass_b = {"chest": (0.24, 0.0, 0.0), "spine": (0.12, 0.0, 0.0), "head": (-0.20, 0.0, 0.0),
              "upper_arm.l": (-0.16, 0.0, 0.0), "forearm.l": (-0.44, 0.0, 0.0),
              "upper_arm.r": (0.20, 0.0, -0.08), "forearm.r": (0.42, 0.0, -0.06),
              "thigh.l": (0.14, 0.0, 0.0), "thigh.r": (-0.10, 0.0, 0.0),
              "shin.l": (0.34, 0.0, 0.0), "shin.r": (0.42, 0.0, 0.0),
              "cape_c": (0.34, 0.0, 0.0), "cape_l": (0.28, 0.0, 0.0), "cape_r": (0.34, 0.0, -0.02)}
    return _skill_tracks([
        (0, stride_a, (0.0, 0.026, 0.0)),
        (4, pass_a, (0.0, -0.012, 0.0)),
        (9, stride_b, (0.0, 0.026, 0.0)),
        (13, pass_b, (0.0, -0.012, 0.0)),
        (18, stride_a, (0.0, 0.026, 0.0)),
    ])


def turn_tracks():
    # 12-frame in-place pivot: torso and head lead, feet follow through.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (4, {"chest": (0.06, 0.0, -0.46), "spine": (0.03, 0.0, -0.24), "head": (-0.04, 0.0, -0.34),
             "upper_arm.r": (-0.20, 0.0, 0.16), "upper_arm.l": (0.22, 0.0, 0.10),
             "thigh.l": (-0.14, 0.0, 0.0), "thigh.r": (0.18, 0.0, 0.0),
             "cape_c": (0.04, 0.0, 0.20), "cape_l": (0.04, 0.0, 0.15), "cape_r": (0.04, 0.0, 0.22)},
         (0.0, -0.018, 0.0)),
        (8, {"chest": (0.04, 0.0, 0.38), "spine": (0.02, 0.0, 0.20), "head": (-0.02, 0.0, 0.30),
             "upper_arm.r": (-0.14, 0.0, -0.12), "upper_arm.l": (-0.10, 0.0, -0.14),
             "thigh.l": (0.12, 0.0, 0.0), "thigh.r": (-0.12, 0.0, 0.0),
             "cape_c": (0.02, 0.0, -0.16), "cape_l": (0.02, 0.0, -0.12), "cape_r": (0.02, 0.0, -0.18)},
         (0.0, -0.014, 0.0)),
        (12, rest, (0.0, 0.0, 0.0)),
    ])


def knockback_tracks():
    # 14-frame heavy stagger: chest snaps back, knees absorb, then recover.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, rest, (0.0, 0.0, 0.0)),
        (3, {"chest": (-0.46, 0.0, 0.18), "spine": (-0.24, 0.0, 0.10), "head": (0.34, 0.0, -0.14),
             "upper_arm.r": (-0.44, 0.0, 0.44), "forearm.r": (-0.30, 0.0, 0.18),
             "upper_arm.l": (0.46, 0.0, -0.34), "forearm.l": (0.28, 0.0, -0.12),
             "thigh.l": (0.28, 0.0, 0.0), "thigh.r": (-0.24, 0.0, 0.0),
             "shin.l": (0.26, 0.0, 0.0), "shin.r": (0.18, 0.0, 0.0),
             "cape_c": (-0.36, 0.0, 0.14), "cape_l": (-0.30, 0.0, 0.10), "cape_r": (-0.36, 0.0, 0.16)},
         (0.0, -0.085, 0.0)),
        (7, {"chest": (0.14, 0.0, 0.06), "spine": (0.08, 0.0, 0.03), "head": (-0.12, 0.0, -0.04),
             "upper_arm.r": (-0.12, 0.0, 0.14), "forearm.r": (-0.12, 0.0, 0.06),
             "upper_arm.l": (0.16, 0.0, -0.10), "forearm.l": (0.08, 0.0, -0.04),
             "thigh.l": (0.14, 0.0, 0.0), "thigh.r": (-0.12, 0.0, 0.0),
             "cape_c": (0.18, 0.0, -0.06), "cape_l": (0.14, 0.0, -0.05), "cape_r": (0.18, 0.0, -0.07)},
         (0.0, -0.060, 0.0)),
        (11, {"chest": (0.03, 0.0, 0.02), "spine": (0.02, 0.0, 0.01),
              "upper_arm.r": (-0.04, 0.0, 0.04), "upper_arm.l": (0.05, 0.0, -0.03),
              "cape_c": (0.04, 0.0, -0.02)}, (0.0, -0.020, 0.0)),
        (14, rest, (0.0, 0.0, 0.0)),
    ])


def revive_tracks():
    # 30-frame get-up: rise from one knee, plant weapon foot and straighten.
    rest = dict(UPPER_REST)
    return _skill_tracks([
        (0, {"chest": (0.42, 0.0, 0.0), "spine": (0.22, 0.0, 0.0), "head": (-0.18, 0.0, 0.0),
             "upper_arm.r": (0.36, 0.0, 0.18), "forearm.r": (0.30, 0.0, 0.06),
             "upper_arm.l": (0.28, 0.0, -0.14), "forearm.l": (0.22, 0.0, -0.06),
             "thigh.l": (-0.62, 0.0, 0.0), "thigh.r": (0.46, 0.0, 0.0),
             "shin.l": (0.88, 0.0, 0.0), "shin.r": (0.34, 0.0, 0.0),
             "cape_c": (0.20, 0.0, 0.0), "cape_l": (0.16, 0.0, 0.0), "cape_r": (0.20, 0.0, 0.0)},
         (0.0, -0.420, 0.0)),
        (10, {"chest": (0.30, 0.0, 0.04), "spine": (0.16, 0.0, 0.02), "head": (-0.12, 0.0, -0.02),
              "upper_arm.r": (0.16, 0.0, 0.14), "forearm.r": (-0.10, 0.0, 0.08),
              "upper_arm.l": (0.20, 0.0, -0.10), "forearm.l": (-0.16, 0.0, -0.04),
              "thigh.l": (-0.46, 0.0, 0.0), "thigh.r": (0.32, 0.0, 0.0),
              "shin.l": (0.66, 0.0, 0.0), "shin.r": (0.24, 0.0, 0.0),
              "cape_c": (0.14, 0.0, 0.02), "cape_l": (0.12, 0.0, 0.02), "cape_r": (0.14, 0.0, 0.02)},
         (0.0, -0.250, 0.0)),
        (20, {"chest": (0.12, 0.0, 0.02), "spine": (0.06, 0.0, 0.01), "head": (-0.06, 0.0, -0.02),
              "upper_arm.r": (-0.10, 0.0, 0.12), "forearm.r": (-0.28, 0.0, 0.08),
              "upper_arm.l": (0.08, 0.0, -0.06), "forearm.l": (-0.08, 0.0, -0.02),
              "thigh.l": (-0.18, 0.0, 0.0), "thigh.r": (0.12, 0.0, 0.0),
              "shin.l": (0.22, 0.0, 0.0), "shin.r": (0.08, 0.0, 0.0),
              "cape_c": (0.06, 0.0, 0.01), "cape_l": (0.05, 0.0, 0.01), "cape_r": (0.06, 0.0, 0.01)},
         (0.0, -0.090, 0.0)),
        (26, {"chest": (-0.04, 0.0, 0.0), "spine": (-0.02, 0.0, 0.0), "head": (0.03, 0.0, 0.0),
              "upper_arm.r": (-0.10, 0.0, 0.06), "forearm.r": (-0.16, 0.0, 0.04),
              "cape_c": (0.02, 0.0, 0.0)}, (0.0, -0.020, 0.0)),
        (30, rest, (0.0, 0.0, 0.0)),
    ])


ACTION_SPECS = {
    "idle": (idle_tracks, 30, True),
    "combat_idle": (combat_idle_tracks, 30, True),
    "move": (move_tracks, 24, True),
    "run": (run_tracks, 18, True),
    "turn": (turn_tracks, 12, False),
    "move": (move_tracks, 24, True),
    "attack": (attack_tracks, 24, False),
    "attack_combo_a": (attack_combo_a_tracks, 27, False),
    "attack_combo_b": (attack_combo_b_tracks, 27, False),
    "attack_combo_c": (attack_combo_c_tracks, 27, False),
    "hit": (hit_tracks, 12, False),
    "knockback": (knockback_tracks, 14, False),
    "stun": (stun_tracks, 18, False),
    "death": (death_tracks, 30, False),
    "revive": (revive_tracks, 30, False),
    "interact": (interact_tracks, 24, False),
    "skill_flame_wheel": (skill_flame_wheel_tracks, 33, False),
    "skill_moon_cleave": (skill_moon_cleave_tracks, 24, False),
    "skill_iron_vow": (skill_iron_vow_tracks, 15, False),
    "skill_battle_trance": (skill_battle_trance_tracks, 15, False),
    "skill_half_moon": (skill_half_moon_tracks, 27, False),
    "skill_pierce_thrust": (skill_pierce_thrust_tracks, 21, False),
    "skill_fire_sword": (skill_fire_sword_tracks, 21, False),
    "skill_wild_charge": (skill_wild_charge_tracks, 21, False),
    "skill_sky_cleave": (skill_sky_cleave_tracks, 39, False),
    "skill_sun_chase": (skill_sun_chase_tracks, 42, False),
}


RETARGET_BASE_GEOMETRY = {
    "height_m": 1.66,
    "boot_spread_m": 0.135,
    "shoulder_half_width_m": 0.24,
    "cape_top_width_m": 0.3,
    "cape_bottom_width_m": 0.82,
    "cape_length_m": 0.62,
    "grip_height_m": 1.0,
    "grip_lateral_m": 0.345,
    "grip_forward_m": 0.2,
}


def _create_retargeted_actions(target_armature, target_bones, spec):
    """Retarget the canonical waywatcher clips onto a variant rest skeleton.

    For every frame the source armature is evaluated in Blender and the
    armature-space rotation delta D = R_pose * R_rest^-1 is applied to the
    target rest frame: R_target_pose = D * R_target_rest.  Local basis
    rotations are recovered per bone, and hip translation is scaled by the
    pelvis-height ratio.  A numeric round-trip check runs per clip before the
    temporary source rig is removed.
    """
    if spec.get("retarget_source") != "asset.waywatcher":
        raise SystemExit("retarget_source must be asset.waywatcher for variant characters")
    source_spec = dict(spec)
    source_spec["geometry"] = dict(RETARGET_BASE_GEOMETRY)
    source_bones = build_skeleton(source_spec)
    source_armature = kit.create_armature("RetargetSource", source_bones)
    scene = bpy.context.scene
    bone_order = [bone[0] for bone in target_bones]
    parents = {bone[0]: bone[3] for bone in target_bones}
    target_rest = {bone.name: bone.matrix_local.to_3x3() for bone in target_armature.data.bones}
    source_rest = {bone.name: bone.matrix_local.to_3x3() for bone in source_armature.data.bones}
    source_hips_z = dict((bone[0], bone[1][2]) for bone in source_bones)["hips"]
    target_hips_z = dict((bone[0], bone[1][2]) for bone in target_bones)["hips"]
    hip_scale = target_hips_z / source_hips_z
    identity = Matrix.Identity(3)
    actions = []
    try:
        for action_name in sorted(ACTION_SPECS):
            builder_fn, expected_frames, _expected_loop = ACTION_SPECS[action_name]
            tracks = builder_fn()
            source_action = kit.create_action(source_armature, "src_" + action_name, tracks)
            max_frame = max(frame for bone in tracks.values() for frame in bone.keys())
            if max_frame != expected_frames:
                raise ValueError(f"retarget source {action_name} ends at {max_frame}, expected {expected_frames}")
            source_armature.animation_data.action = source_action
            retarget_tracks = {bone: {} for bone in bone_order}
            delivered = {}
            for frame in range(max_frame + 1):
                scene.frame_set(frame)
                bpy.context.view_layer.update()
                target_pose = {}
                for bone in bone_order:
                    pose_rot = source_armature.pose.bones[bone].matrix.to_3x3()
                    delta = pose_rot @ source_rest[bone].inverted()
                    target_pose[bone] = delta @ target_rest[bone]
                for bone in bone_order:
                    parent = parents[bone]
                    if parent is None:
                        rest_local = target_rest[bone]
                        parent_world = identity
                    else:
                        rest_local = target_rest[parent].inverted() @ target_rest[bone]
                        parent_world = target_pose[parent]
                    local = (parent_world @ rest_local).inverted() @ target_pose[bone]
                    euler = local.to_quaternion().to_euler("XYZ")
                    retarget_tracks[bone][frame] = {"rotation_euler": (euler.x, euler.y, euler.z)}
                hips_location = source_armature.pose.bones["hips"].location * hip_scale
                retarget_tracks["hips"][frame]["location"] = tuple(hips_location)
                delivered[frame] = target_pose
            target_action = kit.create_action(target_armature, action_name, retarget_tracks)
            target_armature.animation_data.action = target_action
            check_frames = sorted({0, max_frame // 2, max_frame})
            for frame in check_frames:
                scene.frame_set(frame)
                bpy.context.view_layer.update()
                for bone in bone_order:
                    actual = target_armature.pose.bones[bone].matrix.to_3x3()
                    expected = delivered[frame][bone]
                    error = max(abs(actual[row][column] - expected[row][column])
                                for row in range(3) for column in range(3))
                    if error > 2e-3:
                        raise ValueError(f"retarget check failed for {action_name}/{bone} frame {frame}: {error:.5f}")
            target_armature.animation_data.action = None
            source_armature.animation_data.action = None
            kit.reset_pose(target_armature)
            kit.reset_pose(source_armature)
            bpy.data.actions.remove(source_action)
            actions.append(target_action)
        scene.frame_set(0)
        return actions
    finally:
        bpy.data.objects.remove(source_armature, do_unlink=True)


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
    variant = spec.get("rig_variant", "male")
    if variant not in ("male", "female"):
        raise SystemExit(f"rig_variant must be male or female, got {variant!r}")
    for key in ("torso_mul", "hip_mul", "pauldron_mul"):
        value = spec.get("silhouette", {}).get(key, 1.0)
        if not isinstance(value, (int, float)) or not 0.6 <= value <= 1.4:
            raise SystemExit(f"silhouette.{key} must stay within 0.6-1.4")
    if variant == "female" and spec.get("retarget_source") != "asset.waywatcher":
        raise SystemExit("female variant must retarget from asset.waywatcher")
    if "hair" in spec["palette"] and not spec["palette"]["hair"]:
        raise SystemExit("hair palette entry must not be empty")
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
    for action_name in sorted(ACTION_SPECS):
        builder_fn, expected_frames, expected_loop = ACTION_SPECS[action_name]
        declared = actions[action_name]
        if declared.get("frames") != expected_frames or bool(declared.get("loop")) != expected_loop:
            raise SystemExit(f"action {action_name} must use {expected_frames} frames and loop={expected_loop}")
    if spec.get("retarget_source"):
        created_actions = _create_retargeted_actions(armature, bones, spec)
    else:
        created_actions = []
        for action_name in sorted(ACTION_SPECS):
            builder_fn, _expected_frames, _expected_loop = ACTION_SPECS[action_name]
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
            export_optimize_animation_size=True, export_optimize_animation_keep_anim_armature=False,
            export_force_sampling=True,
            export_skins=True, export_def_bones=False, export_rest_position_armature=True,
            export_anim_single_armature=True, export_apply=False)
        if result != {"FINISHED"}:
            raise RuntimeError(f"GLB export did not finish: {result}")

    kit.export_and_write(spec, spec_sha256, glb_path, manifest_path,
                         "production/generators/character.py", metrics, bounds, spec["budget"], export,
                         textures=texture_records, lods=lods)


if __name__ == "__main__":
    main()
