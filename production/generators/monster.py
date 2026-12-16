"""Generate Phase 2.3 monsters: normal, elite and boss silhouettes on one shared beast skeleton."""

import math

import bpy

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import asset_toolkit as kit

REQUIRED_PALETTE = {"hide", "moss", "bone", "eye", "deep"}
MONSTER_ACTIONS = {
    "idle": (30, True, (0, 15, 30)),
    "move": (30, True, (0, 8, 15, 23, 30)),
    "attack": (24, False, (0, 6, 12, 18, 24)),
    "hit": (12, False, (0, 4, 8, 12)),
    "death": (30, False, (0, 8, 18, 30)),
}


def clamp(value, low=0.0, high=1.0):
    return max(low, min(high, value))


def blend(first, second, t):
    t = clamp(t)
    weights = {}
    if first and 1.0 - t > 1e-6:
        weights[first] = 1.0 - t
    if second and t > 1e-6:
        weights[second] = t
    return weights


def horn_path(layout_data, sign):
    head_y, head_z, head_r = layout_data["head_y"], layout_data["head_z"], layout_data["head_r"]
    horn_len = layout_data["horn_len"]
    if layout_data["hulking"]:
        base = (sign * head_r * 0.58, head_y + head_r * 1.45, head_z - head_r * 0.05)
        mid = (sign * head_r * 1.02, head_y + head_r * 2.0 + horn_len * 0.25,
               head_z + head_r * 0.05)
        tip = (sign * head_r * 1.12, head_y + head_r * 1.92 + horn_len * 0.55,
               head_z + head_r * 0.10 + horn_len * 0.75)
    else:
        base = (sign * head_r * 0.55, head_y + head_r * 1.0, head_z + head_r * 0.55)
        mid = (sign * head_r * 1.08, head_y + head_r * 0.75,
               head_z + head_r * 0.95 + horn_len * 0.35)
        tip = (sign * head_r * 1.36, head_y + head_r * 1.15, head_z + head_r * 0.90 + horn_len)
    return [base, mid, tip]


def layout(spec):
    g = spec["geometry"]
    f = spec["features"]
    h = g["height_m"]
    L = g["body_length_m"]
    R = g["body_radius_m"]
    cz = g["body_center_z_m"]
    spread = g["leg_spread_m"]
    front = g["front_leg_y_m"]
    hind = g["hind_leg_y_m"]
    leg_r = g["leg_radius_m"]
    neck_len = g["neck_length_m"]
    head_r = g["head_radius_m"]
    horn_len = g["horn_length_m"]
    tail_len = g["tail_length_m"]
    hulking = bool(f.get("hulking"))
    raised = bool(f.get("raised_foreclaw"))
    fore_scale = float(f.get("forelimb_scale", 1.0))
    neck_y = L * 0.30 + neck_len
    neck_z = cz + h * 0.13
    head_z = cz + h * 0.18
    legs = {}
    for side, sign in ((".l", -1), (".r", 1)):
        shoulder = (sign * spread, front, cz - R * 0.12)
        if raised and sign < 0:
            elbow = (sign * (spread + 0.04), front + 0.20, cz + 0.02)
            wrist = (sign * spread, front + 0.30, cz + 0.02 - cz * 0.16)
            paw = (sign * spread, front + 0.38, cz + 0.02 - cz * 0.26)
        else:
            elbow = (sign * (spread + 0.03), front + (0.16 if hulking else 0.02), cz * 0.50)
            wrist = (sign * (spread + 0.02), front + (0.31 if hulking else 0.05), cz * 0.14)
            paw = (sign * spread, front + (0.45 if hulking else 0.15), leg_r * 0.55)
        legs["fore" + side] = (shoulder, elbow, wrist, paw)
        hip = (sign * spread * 0.85, hind, cz * 0.92)
        knee = (sign * spread * 0.92, hind - 0.04, cz * 0.50)
        ankle = (sign * spread * 0.90, hind + 0.02, cz * 0.14)
        foot = (sign * spread * 0.90, hind + (0.20 if hulking else 0.13), leg_r * 0.5)
        legs["hind" + side] = (hip, knee, ankle, foot)
    tail_head = (0.0, -L * 0.22, cz)
    tail_mid = (0.0, -L * 0.22 - tail_len * 0.45, cz - tail_len * 0.10)
    tail_tip = (0.0, -L * 0.22 - tail_len, cz - tail_len * 0.34)
    data = {
        "height": h, "L": L, "R": R, "cz": cz, "spread": spread, "front": front, "hind": hind,
        "leg_r": leg_r, "neck_len": neck_len, "head_r": head_r, "horn_len": horn_len,
        "tail_len": tail_len, "hulking": hulking, "raised": raised, "fore_scale": fore_scale,
        "neck_y": neck_y, "neck_z": neck_z, "head_y": neck_y, "head_z": head_z,
        "head_end": (0.0, neck_y + head_r * 2.0, head_z - head_r * 0.15),
        "tail": (tail_head, tail_mid, tail_tip),
        "crest": ((0.0, L * 0.08, cz + R * 0.68), (0.0, L * 0.04, cz + R * 0.68 + h * 0.10)),
        "legs": legs,
        "horn": {".l": horn_path({"head_y": neck_y, "head_z": head_z, "head_r": head_r,
                                  "horn_len": horn_len, "hulking": hulking}, -1),
                 ".r": horn_path({"head_y": neck_y, "head_z": head_z, "head_r": head_r,
                                  "horn_len": horn_len, "hulking": hulking}, 1)},
    }
    return data


def build_skeleton(spec, data):
    L, R, cz = data["L"], data["R"], data["cz"]
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.2), None, True),
        ("hips", (0, -L * 0.22, cz), (0, -L * 0.05, cz), "root", True),
        ("spine", (0, -L * 0.05, cz), (0, L * 0.10, cz), "hips", True),
        ("chest", (0, L * 0.10, cz), (0, L * 0.30, cz), "spine", True),
        ("neck", (0, L * 0.30, cz), (0, data["neck_y"], data["neck_z"]), "chest", True),
        ("head", (0, data["neck_y"], data["neck_z"]), data["head_end"], "neck", True),
        ("jaw", (0, data["head_y"] + data["head_r"] * 0.8, data["head_z"] - data["head_r"] * 0.45),
         (0, data["head_y"] + data["head_r"] * 2.1, data["head_z"] - data["head_r"] * 0.55), "head", True),
        ("tail_1", data["tail"][0], data["tail"][1], "hips", True),
        ("tail_2", data["tail"][1], data["tail"][2], "tail_1", True),
    ]
    for side in (".l", ".r"):
        shoulder, elbow, wrist, paw = data["legs"]["fore" + side]
        bones += [
            ("fore_upper" + side, shoulder, elbow, "chest", True),
            ("fore_lower" + side, elbow, wrist, "fore_upper" + side, True),
            ("fore_paw" + side, wrist, paw, "fore_lower" + side, True),
        ]
    for side in (".l", ".r"):
        hip, knee, ankle, foot = data["legs"]["hind" + side]
        bones += [
            ("hind_upper" + side, hip, knee, "hips", True),
            ("hind_lower" + side, knee, ankle, "hind_upper" + side, True),
            ("hind_foot" + side, ankle, foot, "hind_lower" + side, True),
        ]
    for side in (".l", ".r"):
        path = data["horn"][side]
        bones.append(("horn" + side, path[0], path[-1], "head", True))
    bones.append(("crest", data["crest"][0], data["crest"][1], "chest", True))
    names = {bone[0] for bone in bones}
    for socket in spec.get("sockets", []):
        if socket not in names:
            raise ValueError(f"spec declares unknown socket {socket}")
    budget = spec["budget"].get("bones")
    if budget is not None and len(bones) > budget:
        raise ValueError(f"armature has {len(bones)} bones, budget is {budget}")
    return bones


def fin_geometry(center, thickness, length_y, height, rake):
    cx, cy, cz = center
    contour = [(cy - length_y * 0.5, cz), (cy + length_y * 0.5, cz), (cy + rake, cz + height)]
    half = thickness * 0.5
    vertices = [(cx - half, y, z) for y, z in contour] + [(cx + half, y, z) for y, z in contour]
    faces = [(0, 2, 1), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)]
    return vertices, faces


def torso_weight(data, vertex):
    y = vertex.y
    L = data["L"]
    t = clamp((y + L * 0.28) / (L * 0.62))
    if t < 0.35:
        return blend("hips", "spine", t / 0.35)
    if t < 0.75:
        return blend("spine", "chest", (t - 0.35) / 0.40)
    return {"chest": 1.0}


def neck_weight(data, vertex):
    L = data["L"]
    t = clamp((vertex.y - L * 0.30) / max(0.05, data["neck_y"] - L * 0.30))
    if t < 0.55:
        return blend("chest", "neck", t / 0.55)
    return blend("neck", "head", (t - 0.55) / 0.45)


def build_monster(spec, data):
    palette = spec["palette"]
    f = spec["features"]
    materials = spec["materials"]
    hide_mat = materials[0]
    bone_mat = materials[1] if len(materials) > 1 else hide_mat
    builder = kit.MeshBuilder(palette)
    L, R, cz = data["L"], data["R"], data["cz"]
    head_y, head_z, head_r = data["head_y"], data["head_z"], data["head_r"]
    leg_r = data["leg_r"]
    fore_scale = data["fore_scale"]

    def add(vertices, faces, material, color, weights, smooth=False, context="part"):
        builder.add(vertices, faces, material, color, weights, smooth=smooth, context=context)

    # Barrel torso with mossy upper colour.
    vertices, faces = kit.taper_geometry(
        [(0, -L * 0.45, cz * 0.96), (0, -L * 0.18, cz * 1.02),
         (0, L * 0.10, cz * 1.03), (0, L * 0.36, cz * 0.98)],
        [R * 0.60, R * 0.94, R, R * 0.80], 10)
    add(vertices, faces, hide_mat,
        lambda v: "moss" if v.z > cz + R * 0.30 else "hide",
        lambda v: torso_weight(data, v), smooth=True, context="torso")

    hump = float(f.get("shoulder_hump", 0.0))
    if hump > 0.01:
        hump_rings = [
            (0, L * 0.15, cz + R * 0.35, R * 0.62, R * 0.72),
            (0, L * 0.15, cz + R * 0.72, R * 0.70, R * 0.78),
            (0, L * 0.14, cz + R * 0.88 + hump * 0.45, R * 0.56, R * 0.62),
            (0, L * 0.13, cz + R * 0.88 + hump, R * 0.24, R * 0.30),
        ]
        vertices, faces = kit.loft_geometry(hump_rings, 10, 0.15, smooth=True)
        add(vertices, faces, hide_mat, "moss", {"chest": 0.8, "spine": 0.2}, smooth=True,
            context="shoulder hump")

    # Neck, head, jaw and eyes.
    vertices, faces = kit.taper_geometry(
        [(0, L * 0.28, cz), (0, (L * 0.30 + data["neck_y"]) * 0.5, (cz + data["neck_z"]) * 0.5),
         (0, data["neck_y"], data["neck_z"])],
        [R * 0.66, R * 0.48, head_r * 0.92], 8)
    add(vertices, faces, hide_mat,
        lambda v: "moss" if v.z > (cz + data["neck_z"]) * 0.5 + R * 0.10 else "hide",
        lambda v: neck_weight(data, v), smooth=True, context="neck")
    vertices, faces = kit.taper_geometry(
        [(0, head_y, head_z), (0, head_y + head_r * 1.05, head_z + head_r * 0.05),
         (0, head_y + head_r * 2.0, head_z - head_r * 0.15)],
        [head_r * 0.92, head_r, head_r * 0.56], 8)
    add(vertices, faces, hide_mat,
        lambda v: "moss" if v.z > head_z + head_r * 0.30 else "hide",
        {"head": 1.0}, smooth=True, context="head")
    vertices, faces = kit.taper_geometry(
        [(0, head_y + head_r * 0.75, head_z - head_r * 0.42),
         (0, head_y + head_r * 1.65, head_z - head_r * 0.62),
         (0, head_y + head_r * 2.05, head_z - head_r * 0.55)],
        [head_r * 0.48, head_r * 0.40, head_r * 0.20], 6)
    add(vertices, faces, hide_mat, "moss", {"jaw": 1.0}, smooth=True, context="jaw")
    for sign in (-1, 1):
        center = (sign * head_r * 0.56, head_y + head_r * 1.18, head_z + head_r * 0.30)
        vertices, faces = kit.octahedron_geometry(center, head_r * 0.16, head_r * 0.13, head_r * 0.18)
        add(vertices, faces, hide_mat, "eye", {"head": 1.0}, context="eye")

    # Curved primary horns / boss tusks and optional elite antler branches.
    for side in (".l", ".r"):
        path = data["horn"][side]
        vertices, faces = kit.taper_geometry(
            [path[0], path[1], path[2]],
            [head_r * 0.22, head_r * 0.16, head_r * 0.045], 6)
        add(vertices, faces, bone_mat, "bone", {"horn" + side: 1.0}, smooth=True, context="horn")
        branches = int(f.get("side_antler_branches", 0))
        if branches:
            sign = -1 if side == ".l" else 1
            for index in range(branches):
                base = tuple(path[1][axis] + (path[0][axis] - path[1][axis]) * 0.15 * index
                             for axis in range(3))
                spread_out = head_r * (1.3 + 0.45 * index)
                tip = (base[0] + sign * spread_out * 0.85,
                       base[1] - head_r * (0.15 + 0.25 * index),
                       base[2] + head_r * (0.45 + 0.30 * index))
                mid = tuple(base[axis] + (tip[axis] - base[axis]) * 0.55 for axis in range(3))
                vertices, faces = kit.taper_geometry([base, mid, tip],
                                                      [head_r * 0.11, head_r * 0.075, head_r * 0.025], 5)
                add(vertices, faces, bone_mat, "bone", {"horn" + side: 1.0}, smooth=True,
                    context="antler branch")

    # Dorsal bone fins.
    plate_count = int(f.get("back_plates", 0))
    if plate_count:
        for index in range(plate_count):
            t = (index + 0.5) / plate_count
            y = -L * 0.08 + t * L * 0.36
            plate_h = data["height"] * (0.11 + 0.06 * math.sin(t * math.pi))
            base_z = cz + R * 0.72
            vertices, faces = fin_geometry((0.0, y, base_z), 0.075, L * 0.13, plate_h, -0.07)
            add(vertices, faces, bone_mat, "bone", {"crest": 0.55, "chest": 0.45},
                context="dorsal fin")

    # Four legs with paws/hooves.
    for side in (".l", ".r"):
        sign = -1 if side == ".l" else 1
        shoulder, elbow, wrist, paw = data["legs"]["fore" + side]
        r_fore = leg_r * fore_scale
        vertices, faces = kit.taper_geometry(
            [shoulder, tuple((shoulder[i] + elbow[i]) * 0.5 for i in range(3)), elbow],
            [r_fore * 1.32, r_fore * 1.18, r_fore * 0.95], 8)
        add(vertices, faces, hide_mat, "hide", {"fore_upper" + side: 1.0}, smooth=True,
            context="fore upper")
        vertices, faces = kit.taper_geometry(
            [elbow, wrist, paw], [r_fore * 0.86, r_fore * 0.68, r_fore * 0.60], 8)
        add(vertices, faces, hide_mat, "deep", {"fore_lower" + side: 1.0}, smooth=True,
            context="fore lower")
        paw_color = "bone" if bone_mat != hide_mat else "deep"
        if data["raised"] and sign < 0:
            vertices, faces = kit.loft_geometry([
                (paw[0], paw[1], paw[2] - r_fore * 0.85, r_fore * 0.82, r_fore * 1.00),
                (paw[0], paw[1], paw[2], r_fore * 1.08, r_fore * 1.24),
                (paw[0], paw[1], paw[2] + r_fore * 0.75, r_fore * 0.68, r_fore * 0.80),
            ], 8, 0.15)
        else:
            paw_h = max(0.12, paw[2] * 2.0)
            vertices, faces = kit.loft_geometry([
                (paw[0], paw[1], 0.0, r_fore * 1.18, r_fore * 1.35),
                (paw[0], paw[1], paw_h * 0.65, r_fore * 1.24, r_fore * 1.42),
                (paw[0], paw[1], paw_h, r_fore * 0.92, r_fore * 1.02),
            ], 8, 0.15)
        add(vertices, faces, hide_mat, paw_color, {"fore_paw" + side: 1.0}, context="fore paw")

        hip, knee, ankle, foot = data["legs"]["hind" + side]
        r_hind = leg_r * (0.86 if not data["hulking"] else 0.78)
        vertices, faces = kit.taper_geometry(
            [hip, tuple((hip[i] + knee[i]) * 0.5 for i in range(3)), knee],
            [r_hind * 1.15, r_hind * 1.05, r_hind * 0.88], 8)
        add(vertices, faces, hide_mat, "hide", {"hind_upper" + side: 1.0}, smooth=True,
            context="hind upper")
        vertices, faces = kit.taper_geometry(
            [knee, ankle, foot], [r_hind * 0.78, r_hind * 0.62, r_hind * 0.54], 8)
        add(vertices, faces, hide_mat, "deep", {"hind_lower" + side: 1.0}, smooth=True,
            context="hind lower")
        foot_z = max(0.08, foot[2])
        vertices, faces = kit.loft_geometry([
            (foot[0], foot[1], 0.0, r_hind * 1.05, r_hind * 1.25),
            (foot[0], foot[1], foot_z, r_hind * 1.10, r_hind * 1.30),
            (foot[0], foot[1], foot_z * 1.6, r_hind * 0.82, r_hind * 0.92),
        ], 8, 0.15)
        add(vertices, faces, hide_mat, "deep", {"hind_foot" + side: 1.0}, context="hind hoof")

    # Tail in two rigid skinned segments.
    tail_head, tail_mid, tail_tip = data["tail"]
    vertices, faces = kit.taper_geometry(
        [tail_head, tuple((tail_head[i] + tail_mid[i]) * 0.5 for i in range(3)), tail_mid],
        [R * 0.34, R * 0.27, R * 0.20], 6)
    add(vertices, faces, hide_mat, "hide", {"tail_1": 1.0}, smooth=True, context="tail base")
    vertices, faces = kit.taper_geometry(
        [tail_mid, tuple((tail_mid[i] + tail_tip[i]) * 0.5 for i in range(3)), tail_tip],
        [R * 0.20, R * 0.14, R * 0.045], 6)
    add(vertices, faces, hide_mat, "moss", {"tail_2": 1.0}, smooth=True, context="tail tip")
    return builder


def _action_tracks(name, frames):
    bones = ["chest", "spine", "neck", "head", "jaw", "tail_1", "tail_2", "horn.l", "horn.r",
             "crest", "fore_upper.l", "fore_lower.l", "fore_paw.l",
             "fore_upper.r", "fore_lower.r", "fore_paw.r",
             "hind_upper.l", "hind_lower.l", "hind_foot.l",
             "hind_upper.r", "hind_lower.r", "hind_foot.r", "hips"]
    tracks = {bone: {} for bone in bones}
    if name == "idle":
        poses = {
            0: {},
            15: {"chest": (0.035, 0, 0), "neck": (0.03, 0, 0.03), "head": (-0.04, 0, -0.04),
                 "jaw": (0.05, 0, 0), "tail_1": (0, 0, 0.12), "tail_2": (0, 0, 0.16),
                 "crest": (0.02, 0, 0)},
            30: {},
        }
    elif name == "move":
        poses = {
            0: {},
            8: {"chest": (0.04, 0.05, 0.03), "spine": (0.02, 0.03, 0.02), "neck": (0.04, 0, -0.03),
                "head": (-0.03, 0, 0.03), "tail_1": (0, 0, -0.18), "tail_2": (0, 0, -0.22),
                "fore_upper.l": (-0.38, 0, 0), "fore_lower.l": (0.26, 0, 0), "fore_paw.l": (0.12, 0, 0),
                "fore_upper.r": (0.34, 0, 0), "fore_lower.r": (-0.20, 0, 0), "fore_paw.r": (-0.10, 0, 0),
                "hind_upper.l": (0.32, 0, 0), "hind_lower.l": (-0.22, 0, 0),
                "hind_upper.r": (-0.36, 0, 0), "hind_lower.r": (0.24, 0, 0)},
            15: {"chest": (0.03, 0, 0), "spine": (0.01, 0, 0), "tail_1": (0, 0, 0),
                 "tail_2": (0, 0, 0)},
            23: {"chest": (0.04, -0.05, -0.03), "spine": (0.02, -0.03, -0.02), "neck": (0.04, 0, 0.03),
                 "head": (-0.03, 0, -0.03), "tail_1": (0, 0, 0.18), "tail_2": (0, 0, 0.22),
                 "fore_upper.l": (0.34, 0, 0), "fore_lower.l": (-0.20, 0, 0), "fore_paw.l": (-0.10, 0, 0),
                 "fore_upper.r": (-0.38, 0, 0), "fore_lower.r": (0.26, 0, 0), "fore_paw.r": (0.12, 0, 0),
                 "hind_upper.l": (-0.36, 0, 0), "hind_lower.l": (0.24, 0, 0),
                 "hind_upper.r": (0.32, 0, 0), "hind_lower.r": (-0.22, 0, 0)},
            30: {},
        }
    elif name == "attack":
        poses = {
            0: {},
            6: {"chest": (-0.20, 0, 0.12), "spine": (-0.10, 0, 0.06), "neck": (-0.26, 0, 0.10),
                "head": (-0.18, 0, 0.08), "jaw": (-0.12, 0, 0),
                "fore_upper.r": (-0.62, 0, 0), "fore_lower.r": (-0.36, 0, 0), "fore_paw.r": (-0.20, 0, 0),
                "fore_upper.l": (0.18, 0, 0), "hind_upper.l": (0.16, 0, 0), "hind_upper.r": (-0.12, 0, 0),
                "tail_1": (0, 0, -0.24), "tail_2": (0, 0, -0.28), "crest": (-0.10, 0, 0),
                "horn.l": (-0.06, 0, 0), "horn.r": (-0.06, 0, 0)},
            12: {"chest": (0.30, 0, -0.06), "spine": (0.18, 0, -0.03), "neck": (0.26, 0, -0.08),
                 "head": (0.20, 0, -0.05), "jaw": (0.42, 0, 0),
                 "fore_upper.r": (0.52, 0, 0), "fore_lower.r": (0.30, 0, 0), "fore_paw.r": (0.22, 0, 0),
                 "fore_upper.l": (-0.22, 0, 0), "hind_upper.l": (-0.26, 0, 0), "hind_upper.r": (0.22, 0, 0),
                 "tail_1": (0, 0, 0.28), "tail_2": (0, 0, 0.32), "crest": (0.14, 0, 0),
                 "horn.l": (0.08, 0, 0), "horn.r": (0.08, 0, 0)},
            18: {"chest": (0.12, 0, -0.02), "spine": (0.07, 0, -0.01), "neck": (0.10, 0, -0.03),
                 "head": (0.08, 0, -0.02), "jaw": (0.16, 0, 0),
                 "fore_upper.r": (0.20, 0, 0), "fore_lower.r": (0.12, 0, 0),
                 "tail_1": (0, 0, 0.10), "tail_2": (0, 0, 0.12)},
            24: {},
        }
    elif name == "hit":
        poses = {
            0: {},
            4: {"chest": (-0.22, 0, 0.14), "spine": (-0.12, 0, 0.08), "neck": (-0.18, 0, 0.10),
                "head": (0.16, 0, 0.08), "jaw": (0.28, 0, 0),
                "fore_upper.l": (0.20, 0, 0), "fore_upper.r": (0.20, 0, 0),
                "hind_upper.l": (-0.12, 0, 0), "hind_upper.r": (-0.12, 0, 0),
                "tail_1": (0, 0, -0.26), "tail_2": (0, 0, -0.30), "crest": (-0.12, 0, 0)},
            8: {"chest": (-0.07, 0, 0.05), "spine": (-0.03, 0, 0.02), "neck": (-0.06, 0, 0.04),
                "head": (0.05, 0, 0.03), "jaw": (0.08, 0, 0),
                "tail_1": (0, 0, -0.08), "tail_2": (0, 0, -0.10)},
            12: {},
        }
    else:  # death
        poses = {
            0: {},
            8: {"hips": (0.10, 0, 0.05), "chest": (-0.16, 0, 0.12), "spine": (-0.08, 0, 0.06),
                "neck": (-0.14, 0, 0.10), "head": (0.16, 0, 0.06), "jaw": (0.24, 0, 0),
                "fore_upper.l": (0.22, 0, 0), "fore_upper.r": (-0.18, 0, 0),
                "hind_upper.l": (0.18, 0, 0), "hind_upper.r": (-0.16, 0, 0),
                "tail_1": (0, 0, -0.22), "tail_2": (0, 0, -0.26), "crest": (-0.08, 0, 0)},
            18: {"hips": (0.42, 0, 0.06), "chest": (0.32, 0, -0.08), "spine": (0.22, 0, -0.04),
                 "neck": (0.30, 0, -0.06), "head": (0.26, 0, 0.04), "jaw": (0.18, 0, 0),
                 "fore_upper.l": (-0.62, 0, 0), "fore_lower.l": (0.56, 0, 0),
                 "fore_upper.r": (-0.58, 0, 0), "fore_lower.r": (0.52, 0, 0),
                 "hind_upper.l": (-0.56, 0, 0), "hind_lower.l": (0.62, 0, 0),
                 "hind_upper.r": (-0.54, 0, 0), "hind_lower.r": (0.60, 0, 0),
                 "tail_1": (0, 0, 0.18), "tail_2": (0, 0, 0.22), "crest": (0.10, 0, 0)},
            30: {"hips": (0.58, 0, 0.08), "chest": (0.46, 0, -0.12), "spine": (0.30, 0, -0.06),
                 "neck": (0.40, 0, -0.08), "head": (0.34, 0, 0.06), "jaw": (0.10, 0, 0),
                 "fore_upper.l": (-0.82, 0, 0), "fore_lower.l": (0.72, 0, 0),
                 "fore_upper.r": (-0.78, 0, 0), "fore_lower.r": (0.68, 0, 0),
                 "hind_upper.l": (-0.76, 0, 0), "hind_lower.l": (0.80, 0, 0),
                 "hind_upper.r": (-0.74, 0, 0), "hind_lower.r": (0.78, 0, 0),
                 "tail_1": (0, 0, 0.10), "tail_2": (0, 0, 0.14), "crest": (0.16, 0, 0)},
        }
    animated = set()
    for pose in poses.values():
        animated.update(pose.keys())
    if name == "death":
        animated.add("hips")
    for bone in animated:
        if bone not in tracks:
            raise ValueError(f"action {name} references unknown bone {bone}")
        for frame in frames:
            rotation = poses.get(frame, {}).get(bone, (0.0, 0.0, 0.0))
            tracks[bone][frame] = {"rotation_euler": rotation}
    if name == "death":
        for frame, drop in [(0, 0.0), (8, 0.03), (18, 0.16), (30, 0.26)]:
            tracks["hips"][frame]["location"] = (0.0, 0.0, -drop)
    return {bone: keys for bone, keys in tracks.items() if keys}


def main():
    spec, spec_sha256, glb_path, manifest_path, textures_dir = kit.prepare_cli("monster")
    if spec["category"] != "monster" or spec["origin"] != "feet_between":
        raise SystemExit("monster spec must target category monster and feet_between origin")
    tier = spec.get("tier")
    if tier not in ("normal", "elite", "boss"):
        raise SystemExit("monster tier must be normal, elite or boss")
    style = spec.get("style")
    if style not in ("beast_of_thorns", "mirebone_colossus"):
        raise SystemExit("monster style must be beast_of_thorns or mirebone_colossus")
    if (tier == "boss") != (style == "mirebone_colossus"):
        raise SystemExit("boss tier must use mirebone_colossus style and other tiers beast_of_thorns")
    geometry = spec["geometry"]
    positive = ("height_m", "body_length_m", "body_radius_m", "body_center_z_m", "leg_spread_m",
                "front_leg_y_m", "leg_radius_m", "neck_length_m", "head_radius_m", "horn_length_m",
                "tail_length_m")
    for key in positive:
        if not isinstance(geometry.get(key), (int, float)) or geometry[key] <= 0:
            raise SystemExit(f"geometry.{key} must be positive")
    if not isinstance(geometry.get("hind_leg_y_m"), (int, float)) or geometry["hind_leg_y_m"] >= 0:
        raise SystemExit("geometry.hind_leg_y_m must be negative")
    if not 1.2 <= geometry["height_m"] <= 4.0:
        raise SystemExit("monster height must stay within 1.2-4.0 m")
    if geometry["body_center_z_m"] <= geometry["body_radius_m"] * 0.9:
        raise SystemExit("monster body centre must clear the ground")
    features = spec.get("features")
    if not isinstance(features, dict):
        raise SystemExit("monster features object is required")
    for key in ("side_antler_branches", "back_plates"):
        if not isinstance(features.get(key), int) or features[key] < 0:
            raise SystemExit(f"features.{key} must be a non-negative integer")
    for key in ("raised_foreclaw", "hulking"):
        if not isinstance(features.get(key), bool):
            raise SystemExit(f"features.{key} must be boolean")
    if features.get("forelimb_scale", 1.0) <= 0 or features.get("shoulder_hump", 0.0) < 0:
        raise SystemExit("monster forelimb scale and shoulder hump must be non-negative")
    if not REQUIRED_PALETTE <= set(spec["palette"]):
        raise SystemExit("monster palette is missing required colours")
    materials_names = spec.get("materials")
    if not isinstance(materials_names, list) or not 1 <= len(materials_names) <= 2 \
            or len(set(materials_names)) != len(materials_names):
        raise SystemExit("monster must declare one or two unique materials")
    if tier == "normal" and len(materials_names) != 1:
        raise SystemExit("normal monsters use one material")
    if tier != "normal" and len(materials_names) != 2:
        raise SystemExit("elite and boss monsters use two materials")
    actions = spec.get("animations")
    if not isinstance(actions, dict) or set(actions) != set(MONSTER_ACTIONS):
        raise SystemExit(f"monster actions must be {sorted(MONSTER_ACTIONS)}")
    for action_name, (frames, loop, _) in MONSTER_ACTIONS.items():
        declared = actions[action_name]
        if declared.get("frames") != frames or bool(declared.get("loop")) != loop:
            raise SystemExit(f"action {action_name} must use {frames} frames and loop={loop}")
    lod_spec = spec.get("lod")
    if not isinstance(lod_spec, dict) or not 0.1 <= lod_spec.get("decimate_ratio", 0) < 0.95:
        raise SystemExit("lod.decimate_ratio must stay between 0.1 and 0.95")
    for key in ("texture_max_px", "lod1_max_ratio"):
        if key not in spec["budget"]:
            raise SystemExit(f"budget.{key} is required")
    materials, texture_records = kit.load_material_textures(spec, textures_dir)
    if set(materials) != set(materials_names):
        raise SystemExit(f"monster materials must match {sorted(materials_names)}")
    for record in texture_records:
        if max(record["width"], record["height"]) > spec["budget"]["texture_max_px"]:
            raise SystemExit(f"{record['name']}: texture exceeds budget texture_max_px")

    slug = Path(spec["_source_rel"]).stem
    mesh_name = "SM_" + "".join(part.capitalize() for part in slug.split("_"))
    kit.fresh_scene()
    data = layout(spec)
    bones = build_skeleton(spec, data)
    armature = kit.create_armature("Armature", bones)
    builder = build_monster(spec, data)
    for index, vertex in enumerate(builder.vertices):
        if vertex[2] < 0.0:
            builder.vertices[index] = (vertex[0], vertex[1], 0.0)
    obj = kit.build_mesh_object(builder, mesh_name, mesh_name, materials)
    bone_names = [bone[0] for bone in bones]
    lod1 = kit.duplicate_lod_object(obj, f"{mesh_name}_LOD1", lod_spec["decimate_ratio"])
    kit.bind_mesh_to_armature(obj, armature, bone_names)
    kit.bind_mesh_to_armature(lod1, armature, bone_names)
    bpy.context.view_layer.update()

    extents = kit.blender_extents(obj)
    if abs(extents["z"][0]) > 0.01:
        raise ValueError(f"monster must stand on z=0, got {extents['z'][0]}")
    if abs(extents["x"][0] + extents["x"][1]) > 0.04:
        raise ValueError("monster origin must be centred on x")
    height = extents["z"][1] - extents["z"][0]
    if abs(height - geometry["height_m"]) > 0.12:
        raise ValueError(f"monster height {height:.3f} m is not close to the authored {geometry['height_m']} m")

    created_actions = []
    for action_name in sorted(MONSTER_ACTIONS):
        _, _, keyframes = MONSTER_ACTIONS[action_name]
        created_actions.append(kit.create_action(armature, action_name, _action_tracks(action_name, keyframes)))

    metrics = kit.validate_mesh(obj, spec["budget"], weight_records=builder.weights, bone_names=bone_names)
    lod1_metrics = kit.validate_mesh(lod1, spec["budget"])
    kit.validate_object_weights(lod1, bone_names)
    sockets = list(spec.get("sockets", []))
    for socket in sockets:
        bone = armature.data.bones[socket]
        if bone.use_deform:
            raise ValueError(f"socket {socket} must be non-deforming")
    bounds = kit.godot_bounds(obj)
    lod1_bounds = kit.godot_bounds(lod1)
    lod1_ratio = round(lod1_metrics["triangles"] / metrics["triangles"], 4)
    if lod1_ratio > spec["budget"]["lod1_max_ratio"]:
        raise ValueError(f"LOD1 ratio {lod1_ratio} exceeds budget {spec['budget']['lod1_max_ratio']}")
    metrics = {
        **metrics,
        "bones": len(armature.data.bones),
        "bone_names": sorted(bone[0] for bone in bones),
        "sockets": sockets,
        "animations": sorted(action.name for action in created_actions),
        "action_lengths_s": {action.name: round(action.frame_range[1] / 30.0, 4)
                             for action in created_actions},
    }
    lods = [
        {"level": 0, "node": obj.name, "triangles": metrics["triangles"],
         "vertices": metrics["vertices"], "materials": metrics["materials"],
         "ratio": 1.0, "bounds_m": bounds},
        {"level": 1, "node": lod1.name, "triangles": lod1_metrics["triangles"],
         "vertices": lod1_metrics["vertices"], "materials": lod1_metrics["materials"],
         "ratio": lod1_ratio, "bounds_m": lod1_bounds},
    ]
    bpy.ops.object.select_all(action="DESELECT")
    armature.select_set(True)
    obj.select_set(True)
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
                         "production/generators/monster.py", metrics, bounds, spec["budget"], export,
                         textures=texture_records, lods=lods)


if __name__ == "__main__":
    main()
