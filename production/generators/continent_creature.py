"""Generate original biome creature, boss and town NPC assets for the first continent.

Six rigged archetypes share the same 30 fps idle/move/attack/hit/death contract as
the formal monster pipeline: humanoid, toad, arachnid, golem, wraith and bird.
All geometry, weights, textures and keyframes are deterministic and original.

Run:
  blender --background --factory-startup --python-exit-code 1 \
    --python production/generators/continent_creature.py -- \
    production/art/assets/<slug>.json <out.glb> <out.manifest.json> <textures_dir>
"""

import math
import random
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))

import asset_toolkit as kit

ACTIONS = {
    "idle": (30, True, (0, 15, 30)),
    "move": (30, True, (0, 8, 15, 23, 30)),
    "attack": (24, False, (0, 6, 12, 18, 24)),
    "hit": (12, False, (0, 4, 8, 12)),
    "death": (30, False, (0, 8, 18, 30)),
}
ARCHETYPES = {"humanoid", "toad", "arachnid", "golem", "wraith", "bird"}


def clamp(value, low=0.0, high=1.0):
    return max(low, min(high, value))


def mix(first, second, t):
    t = clamp(t)
    weights = {}
    if first and 1.0 - t > 1e-6:
        weights[first] = 1.0 - t
    if second and t > 1e-6:
        weights[second] = t
    return weights


def ellipsoid_rings(cx, cy, cz, rx, ry, rz, count=5, swell=1.0):
    rings = []
    for index in range(count + 1):
        angle = -math.pi * 0.5 + math.pi * index / count
        scale = max(0.06, math.cos(angle)) ** swell
        rings.append((cx, cy, cz + rz * math.sin(angle), rx * scale, ry * scale))
    return rings


class CreatureBuilder:
    def __init__(self, spec):
        self.spec = spec
        self.materials = spec["materials"]
        self.builder = kit.MeshBuilder(spec["palette"])

    def add(self, vertices, faces, material, color, weights, smooth=False, context="part"):
        if isinstance(weights, str):
            weights = {weights: 1.0}
        self.builder.add(vertices, faces, self.materials[material], color, weights,
                         smooth=smooth, context=context)

    def loft(self, material, color, weights, rings, sides=8, phase=0.0, smooth=True,
             irregular=0.0, rng=None, context="loft"):
        if irregular and rng is None:
            rng = random.Random(len(self.builder.vertices) + 17)
        vertices, faces = kit.loft_geometry(rings, sides, phase, irregular, rng, smooth=smooth)
        self.add(vertices, faces, material, color, weights, smooth=smooth, context=context)

    def taper(self, material, color, weights, points, radii, sides=6, smooth=True, context="taper"):
        vertices, faces = kit.taper_geometry(points, radii, sides)
        self.add(vertices, faces, material, color, weights, smooth=smooth, context=context)

    def ellipsoid(self, material, color, weights, center, radii, count=5, sides=10, phase=0.0,
                  smooth=True, swell=1.0, context="ellipsoid"):
        rings = ellipsoid_rings(*center, *radii, count=count, swell=swell)
        self.loft(material, color, weights, rings, sides=sides, phase=phase, smooth=smooth,
                  context=context)

    def octa(self, material, color, weights, center, width, height, depth, context="gem"):
        vertices, faces = kit.octahedron_geometry(center, width, height, depth)
        self.add(vertices, faces, material, color, weights, context=context)

    def box(self, material, color, weights, center, size, turn=0.0, context="box"):
        vertices = kit.box_vertices(center, size, turn)
        self.add(vertices, kit.BOX_FACES, material, color, weights, context=context)

    def spike(self, material, color, weights, base, tip, radius, sides=5, context="spike"):
        mid = tuple((base[i] + tip[i]) * 0.5 + (0.0, 0.0, radius * 0.2)[i] for i in range(3))
        self.taper(material, color, weights, [base, mid, tip], [radius, radius * 0.55, 0.004],
                   sides, smooth=False, context=context)


# ---------------------------------------------------------------------------
# Humanoid rig: undead, knights, priests, leaders and town NPCs
# ---------------------------------------------------------------------------

def humanoid_skeleton(spec):
    h = spec["geometry"]["height_m"]
    bulk = float(spec["geometry"].get("bulk", 1.0))
    hip_x = 0.105 * h * bulk
    shoulder_x = 0.205 * h * bulk
    hand_x = 0.275 * h * bulk
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.12 * h), None, True),
        ("hips", (0, 0, 0.50 * h), (0, 0, 0.56 * h), "root", True),
        ("spine", (0, 0, 0.56 * h), (0, 0, 0.67 * h), "hips", True),
        ("chest", (0, 0, 0.67 * h), (0, 0, 0.80 * h), "spine", True),
        ("neck", (0, 0, 0.80 * h), (0, 0, 0.84 * h), "chest", True),
        ("head", (0, 0, 0.84 * h), (0, 0, 0.97 * h), "neck", True),
        ("jaw", (0, 0.035 * h, 0.86 * h), (0, 0.105 * h, 0.835 * h), "head", True),
        ("cape_01", (0, -0.115 * h * bulk, 0.79 * h), (0, -0.19 * h * bulk, 0.56 * h), "chest", True),
        ("cape_02", (0, -0.19 * h * bulk, 0.56 * h), (0, -0.25 * h * bulk, 0.26 * h), "cape_01", True),
        ("halo", (0, 0, 0.98 * h), (0, 0, 1.08 * h), "head", True),
    ]
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        bones += [
            ("upper_arm" + side, (sign * shoulder_x, 0.0, 0.775 * h),
             (sign * 0.255 * h * bulk, 0.025 * h, 0.615 * h), "chest", True),
            ("forearm" + side, (sign * 0.255 * h * bulk, 0.025 * h, 0.615 * h),
             (sign * hand_x, 0.065 * h, 0.49 * h), "upper_arm" + side, True),
            ("hand" + side, (sign * hand_x, 0.065 * h, 0.49 * h),
             (sign * hand_x, 0.085 * h, 0.43 * h), "forearm" + side, True),
            ("thigh" + side, (sign * hip_x, 0.0, 0.50 * h), (sign * hip_x, 0.0, 0.27 * h), "hips", True),
            ("shin" + side, (sign * hip_x, 0.0, 0.27 * h), (sign * hip_x, 0.0, 0.08 * h), "thigh" + side, True),
            ("foot" + side, (sign * hip_x, 0.0, 0.08 * h), (sign * hip_x, 0.115 * h, 0.025 * h), "shin" + side, True),
        ]
    bones.append(("weapon_r", (hand_x, 0.085 * h, 0.47 * h), (hand_x, 0.085 * h, 0.64 * h), "hand.r", True))
    return bones


def humanoid_torso_weights(h):
    def weights(vertex):
        t = vertex.z / h
        if t < 0.56:
            return {"hips": 1.0}
        if t < 0.67:
            return mix("hips", "spine", (t - 0.56) / 0.11)
        if t < 0.77:
            return mix("spine", "chest", (t - 0.67) / 0.10)
        return {"chest": 1.0}
    return weights


def humanoid_cape_weights(h):
    def weights(vertex):
        t = clamp((0.80 * h - vertex.z) / (0.55 * h))
        if t < 0.55:
            return mix("chest", "cape_01", t / 0.55)
        return mix("cape_01", "cape_02", (t - 0.55) / 0.45)
    return weights


def build_humanoid(spec, out):
    look = spec.get("look", {})
    h = spec["geometry"]["height_m"]
    bulk = float(spec["geometry"].get("bulk", 1.0))
    hip_x = 0.105 * h * bulk
    shoulder_x = 0.205 * h * bulk
    hand_x = 0.275 * h * bulk
    robe = bool(look.get("robe", False))
    armor = String = str(look.get("armor", "plate"))
    head_kind = str(look.get("head", "helm"))
    torso_w = humanoid_torso_weights(h)

    # Legs and boots. Robed figures keep thinner legs mostly hidden under the skirt.
    leg_scale = 0.78 if robe else 1.0
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        x = sign * hip_x
        out.taper(0, "base_dark", "thigh" + side,
                  [(x, 0.0, 0.50 * h), (x, 0.0, 0.39 * h), (x, 0.0, 0.27 * h)],
                  [0.080 * h * bulk * leg_scale, 0.072 * h * bulk * leg_scale, 0.062 * h * bulk * leg_scale],
                  7, context="thigh" + side)
        out.taper(0 if armor != "bone" else 1, "armor_dark" if armor != "bone" else "bone",
                  "shin" + side,
                  [(x, 0.0, 0.275 * h), (x, 0.005 * h, 0.18 * h), (x, 0.0, 0.085 * h)],
                  [0.068 * h * bulk * leg_scale, 0.060 * h * bulk * leg_scale, 0.052 * h * bulk * leg_scale],
                  7, context="greave" + side)
        out.ellipsoid(0, "base_dark", "foot" + side,
                      (x, 0.045 * h, 0.045 * h), (0.062 * h * bulk, 0.115 * h, 0.050 * h),
                      count=3, sides=8, context="boot" + side)
        out.box(1, "trim", "shin" + side, (x, 0.045 * h, 0.056 * h),
                (0.075 * h * bulk, 0.065 * h, 0.035 * h), context="boot cap" + side)

    # Under-robe / armoured hips and waist.
    out.loft(0, "cloth_dark", "hips", [
        (0, 0.0, 0.46 * h, 0.135 * h * bulk, 0.105 * h * bulk),
        (0, 0.0, 0.52 * h, 0.150 * h * bulk, 0.115 * h * bulk),
        (0, 0.0, 0.58 * h, 0.145 * h * bulk, 0.110 * h * bulk),
    ], sides=10, context="pelvis")

    # Torso core with armor plates or exposed ribs.
    out.loft(0, "armor_dark" if armor != "bone" else "bone", torso_w, [
        (0, 0.005 * h, 0.55 * h, 0.135 * h * bulk, 0.105 * h * bulk),
        (0, 0.005 * h, 0.63 * h, 0.155 * h * bulk, 0.118 * h * bulk),
        (0, 0.010 * h, 0.72 * h, 0.195 * h * bulk, 0.135 * h * bulk),
        (0, 0.012 * h, 0.79 * h, 0.215 * h * bulk, 0.140 * h * bulk),
        (0, 0.012 * h, 0.83 * h, 0.150 * h * bulk, 0.115 * h * bulk),
    ], sides=10, context="torso")
    out.loft(1, "armor" if armor != "bone" else "bone_light", torso_w, [
        (0, 0.018 * h, 0.64 * h, 0.140 * h * bulk, 0.118 * h * bulk),
        (0, 0.022 * h, 0.72 * h, 0.188 * h * bulk, 0.140 * h * bulk),
        (0, 0.020 * h, 0.79 * h, 0.208 * h * bulk, 0.145 * h * bulk),
        (0, 0.016 * h, 0.82 * h, 0.156 * h * bulk, 0.120 * h * bulk),
    ], sides=10, phase=0.18, context="cuirass")
    # Abdomen lames and belt.
    for index, z in enumerate((0.57, 0.60, 0.63)):
        out.loft(0, "armor" if index % 2 else "armor_dark", torso_w, [
            (0, 0.010 * h, (z - 0.018) * h, (0.145 + 0.006 * index) * h * bulk, (0.112 + 0.004 * index) * h * bulk),
            (0, 0.012 * h, (z + 0.018) * h, (0.150 + 0.006 * index) * h * bulk, (0.117 + 0.004 * index) * h * bulk),
        ], sides=10, context="lame")
    out.loft(0, "leather", "hips", [
        (0, 0.0, 0.545 * h, 0.160 * h * bulk, 0.123 * h * bulk),
        (0, 0.0, 0.575 * h, 0.164 * h * bulk, 0.126 * h * bulk),
        (0, 0.0, 0.600 * h, 0.154 * h * bulk, 0.119 * h * bulk),
    ], sides=10, context="belt")
    out.octa(1, "glow", "hips", (0, 0.132 * h * bulk, 0.572 * h), 0.036 * h, 0.042 * h, 0.026 * h,
             context="belt sigil")

    if armor == "bone" or look.get("ribs", False):
        for index in range(4):
            z = (0.66 + 0.038 * index) * h
            width = (0.115 + 0.018 * index) * h * bulk
            out.taper(1, "bone", torso_w,
                      [(-width, 0.135 * h * bulk, z), (0, 0.158 * h * bulk, z + 0.010 * h),
                       (width, 0.135 * h * bulk, z)],
                      [0.012 * h, 0.016 * h, 0.012 * h], 5, smooth=False, context="rib")
        out.taper(1, "bone", "spine", [(0, -0.01 * h, 0.55 * h), (0, -0.02 * h, 0.68 * h),
                                       (0, -0.01 * h, 0.82 * h)],
                  [0.022 * h, 0.028 * h, 0.018 * h], 6, context="spine ridge")

    if look.get("chest_gem", True):
        out.octa(1, "glow", "chest", (0, 0.165 * h * bulk, 0.735 * h), 0.040 * h, 0.050 * h, 0.024 * h,
                 context="chest gem")

    # Pauldrons and spikes.
    shoulders = str(look.get("shoulders", "spikes"))
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        sx = sign * shoulder_x
        if shoulders != "none":
            out.ellipsoid(1, "armor", "upper_arm" + side,
                          (sx * 1.04, 0.010 * h, 0.795 * h),
                          ((0.100 if shoulders != "round" else 0.090) * h * bulk, 0.105 * h * bulk,
                           0.075 * h * bulk), count=4, sides=8, context="pauldron" + side)
            if shoulders == "spikes":
                for offset, tilt in ((0.0, 0.0), (-0.045 * sign, -0.03)):
                    base = (sx * 1.08 + offset * h, 0.02 * h, 0.84 * h)
                    tip = (base[0] + sign * 0.035 * h, base[1] - 0.035 * h, base[2] + 0.14 * h)
                    out.spike(1, "trim", "upper_arm" + side, base, tip, 0.034 * h, context="pauldron spike")
            elif shoulders == "horns":
                base = (sx * 1.08, 0.0, 0.84 * h)
                tip = (sx * 1.30, -0.02 * h, 1.00 * h)
                out.spike(1, "trim", "upper_arm" + side, base, tip, 0.038 * h, context="shoulder horn")

    # Arms, bracers and hands.
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        sx = sign * shoulder_x
        ex = sign * 0.255 * h * bulk
        out.taper(0, "cloth_dark", "upper_arm" + side,
                  [(sx, 0.0, 0.775 * h), (ex, 0.025 * h, 0.615 * h)],
                  [0.064 * h * bulk, 0.052 * h * bulk], 7, context="sleeve" + side)
        out.taper(1, "armor_dark", "forearm" + side,
                  [(ex, 0.025 * h, 0.615 * h), (sign * hand_x, 0.065 * h, 0.49 * h)],
                  [0.058 * h * bulk, 0.050 * h * bulk], 7, context="bracer" + side)
        out.ellipsoid(0, "base_dark", "hand" + side,
                      (sign * hand_x, 0.078 * h, 0.447 * h), (0.040 * h * bulk, 0.045 * h * bulk, 0.045 * h),
                      count=3, sides=6, context="hand" + side)
        if look.get("shield") and side == ".l":
            out.loft(1, "armor", "forearm.l", [
                (sign * (hand_x + 0.04 * h), 0.09 * h, 0.40 * h, 0.020 * h, 0.135 * h),
                (sign * (hand_x + 0.05 * h), 0.09 * h, 0.49 * h, 0.028 * h, 0.155 * h),
                (sign * (hand_x + 0.04 * h), 0.09 * h, 0.58 * h, 0.020 * h, 0.135 * h),
            ], sides=8, context="shield")
            out.octa(1, "trim", "forearm.l", (sign * (hand_x + 0.075 * h), 0.10 * h, 0.49 * h),
                     0.022 * h, 0.060 * h, 0.060 * h, context="shield boss")

    # Tattered robe skirt or armoured tassets.
    if robe:
        out.loft(0, "cloth", "hips", [
            (0, 0.0, 0.56 * h, 0.155 * h * bulk, 0.125 * h * bulk),
            (0, 0.0, 0.40 * h, 0.220 * h * bulk, 0.185 * h * bulk),
            (0, 0.0, 0.22 * h, 0.285 * h * bulk, 0.240 * h * bulk),
            (0, 0.0, 0.075 * h, 0.330 * h * bulk, 0.280 * h * bulk),
        ], sides=12, phase=0.15, irregular=0.05, smooth=False, context="robe")
        out.loft(1, "cloth_dark", "hips", [
            (0, 0.135 * h, 0.55 * h, 0.060 * h, 0.022 * h),
            (0, 0.175 * h, 0.34 * h, 0.075 * h, 0.020 * h),
            (0, 0.205 * h, 0.14 * h, 0.082 * h, 0.018 * h),
        ], sides=5, context="tabard")
    else:
        for side, sign in ((".l", -1.0), (".r", 1.0)):
            x = sign * (hip_x + 0.035 * h * bulk)
            out.loft(0, "armor_dark", "thigh" + side, [
                (x, 0.0, 0.52 * h, 0.075 * h * bulk, 0.110 * h * bulk),
                (x + sign * 0.012 * h, 0.0, 0.44 * h, 0.068 * h * bulk, 0.115 * h * bulk),
                (x + sign * 0.025 * h, 0.0, 0.35 * h, 0.052 * h * bulk, 0.100 * h * bulk),
            ], sides=6, context="tasset" + side)

    if look.get("cape"):
        rows = []
        for r in range(5):
            t = r / 4.0
            z = (0.80 - 0.60 * t) * h
            y = (-0.125 - 0.13 * t - 0.02 * math.sin(t * math.pi)) * h * bulk
            width = (0.27 + 0.20 * t) * h * bulk
            row = []
            for c in range(5):
                s = -1.0 + 0.5 * c
                wave = 0.025 * h * math.cos(s * math.pi * 1.5) * (0.2 + 0.8 * t)
                row.append((s * width * 0.5, y + wave, z + (0.036 * h * s * s if r == 4 else 0.0)))
            rows.append(row)
        vertices, faces = kit.sheet_geometry(rows, 0.016 * h, axis=(0.0, 1.0, 0.0))
        cape_w = humanoid_cape_weights(h)
        color = lambda v: "cloth_dark" if (0.80 * h - v.z) / (0.55 * h) > 0.72 else "cloth"
        out.add(vertices, faces, 0, color, cape_w, smooth=True, context="cape")

    # Neck and head.
    out.taper(0, "base_dark", "neck",
              [(0, 0.0, 0.80 * h), (0, 0.005 * h, 0.855 * h)],
              [0.062 * h * bulk, 0.055 * h * bulk], 7, context="neck")
    head_w = {"head": 1.0}
    if head_kind == "skull":
        out.ellipsoid(1, "bone", head_w, (0, 0.010 * h, 0.895 * h),
                      (0.075 * h, 0.090 * h, 0.082 * h), count=4, sides=8, context="skull")
        out.box(1, "bone", "jaw", (0, 0.070 * h, 0.842 * h), (0.092 * h, 0.075 * h, 0.044 * h),
                context="jawbone")
        for sign in (-1.0, 1.0):
            out.octa(1, "eye", head_w, (sign * 0.033 * h, 0.090 * h, 0.905 * h),
                     0.022 * h, 0.018 * h, 0.016 * h, context="socket")
            out.box(0, "deep", "jaw", (sign * 0.020 * h, 0.084 * h, 0.850 * h),
                    (0.012 * h, 0.018 * h, 0.014 * h), context="tooth gap")
        if look.get("helm") == "crown":
            for index in range(5):
                angle = -0.9 + 0.45 * index
                out.spike(1, "trim", head_w,
                          (math.sin(angle) * 0.062 * h, 0.010 * h, 0.955 * h),
                          (math.sin(angle) * 0.085 * h, 0.010 * h, 1.02 * h), 0.016 * h, context="crown point")
    elif head_kind == "hood":
        out.ellipsoid(0, "cloth_dark", head_w, (0, 0.005 * h, 0.900 * h),
                      (0.098 * h, 0.108 * h, 0.108 * h), count=4, sides=9, context="hood shell")
        out.loft(0, "deep", "head", [
            (0, 0.082 * h, 0.846 * h, 0.060 * h, 0.036 * h),
            (0, 0.090 * h, 0.895 * h, 0.070 * h, 0.040 * h),
            (0, 0.082 * h, 0.946 * h, 0.055 * h, 0.032 * h),
        ], sides=7, context="hood face")
        for sign in (-1.0, 1.0):
            out.octa(1, "eye", head_w, (sign * 0.030 * h, 0.118 * h, 0.900 * h),
                     0.018 * h, 0.014 * h, 0.012 * h, context="hood eye")
        out.loft(0, "cloth", head_w, [
            (0, -0.02 * h, 0.96 * h, 0.078 * h, 0.080 * h),
            (0, -0.06 * h, 1.00 * h, 0.048 * h, 0.060 * h),
            (0, -0.10 * h, 1.015 * h, 0.008 * h, 0.018 * h),
        ], sides=6, context="hood peak")
    else:  # helm / horned / crowned / winged
        out.ellipsoid(1, "armor", head_w, (0, 0.010 * h, 0.902 * h),
                      (0.083 * h, 0.096 * h, 0.094 * h), count=4, sides=9, context="helm")
        out.box(1, "armor_dark", head_w, (0, 0.099 * h, 0.880 * h), (0.026 * h, 0.030 * h, 0.115 * h),
                context="nasal bar")
        out.loft(1, "trim", head_w, [
            (0, 0.010 * h, 0.945 * h, 0.090 * h, 0.101 * h),
            (0, 0.010 * h, 0.965 * h, 0.084 * h, 0.095 * h),
        ], sides=9, context="helm brow")
        for sign in (-1.0, 1.0):
            out.octa(1, "eye", head_w, (sign * 0.036 * h, 0.101 * h, 0.895 * h),
                     0.016 * h, 0.012 * h, 0.010 * h, context="visor gap")
        if head_kind in ("horned", "crowned"):
            for sign in (-1.0, 1.0):
                out.spike(1, "trim", head_w,
                          (sign * 0.065 * h, 0.010 * h, 0.955 * h),
                          (sign * 0.135 * h, -0.030 * h, 1.065 * h), 0.026 * h, context="helm horn")
        if head_kind in ("winged", "crowned"):
            for sign in (-1.0, 1.0):
                for index in range(3):
                    out.spike(1, "trim", head_w,
                              (sign * 0.072 * h, 0.010 * h, 0.930 * h),
                              (sign * (0.140 + 0.035 * index) * h,
                               (0.025 + 0.025 * index) * h, (1.00 + 0.022 * index) * h),
                              0.020 * h, context="helm wing")
    if look.get("halo"):
        points = []
        for index in range(12):
            angle = math.tau * index / 12
            points.append((math.cos(angle) * 0.18 * h, -0.02 * h + math.sin(angle) * 0.045 * h,
                           1.00 * h + math.sin(angle * 2.0) * 0.02 * h))
        for index in range(12):
            a, b = points[index], points[(index + 1) % 12]
            out.taper(1, "glow", "halo", [a, b], [0.014 * h, 0.014 * h], 5, smooth=True, context="halo ring")

    # Hand-held weapon.
    build_humanoid_weapon(spec, out, h, hand_x)
    return out


def build_humanoid_weapon(spec, out, h, hand_x):
    look = spec.get("look", {})
    kind = str(look.get("weapon", "sword"))
    if kind == "none":
        return
    base = (hand_x, 0.085 * h, 0.47 * h)
    grip = 0.05 * h
    material_blade = 1
    material_shaft = 0
    if kind in ("sword", "greatsword", "dagger"):
        length = {"sword": 0.52 * h, "greatsword": 0.74 * h, "dagger": 0.28 * h}[kind]
        width = {"sword": 0.070 * h, "greatsword": 0.105 * h, "dagger": 0.044 * h}[kind]
        out.taper(0, "leather", "weapon_r",
                  [(base[0], base[1], base[2] - 0.08 * h), (base[0], base[1], base[2] + 0.02 * h)],
                  [0.022 * h, 0.024 * h], 6, context="grip")
        out.octa(1, "trim", "weapon_r", (base[0], base[1], base[2] - 0.085 * h),
                 0.032 * h, 0.036 * h, 0.032 * h, context="pommel")
        guard_z = base[2] + 0.055 * h
        out.box(1, "trim", "weapon_r", (base[0], base[1], guard_z),
                (width * 2.0, 0.034 * h, 0.028 * h), context="crossguard")
        blade_start = guard_z + 0.010 * h
        blade_end = blade_start + length
        tip = blade_end + 0.075 * h
        out.loft(material_blade, "blade", "weapon_r", [
            (base[0], base[1], blade_start, width * 0.46, 0.014 * h),
            (base[0], base[1], blade_start + length * 0.45, width * 0.50, 0.016 * h),
            (base[0], base[1], blade_end, width * 0.36, 0.010 * h),
            (base[0], base[1], tip, 0.004 * h, 0.004 * h),
        ], sides=4, phase=math.pi * 0.25, smooth=False, context="blade")
        out.box(1, "glow", "weapon_r", (base[0], base[1] + 0.004 * h, blade_start + length * 0.45),
                (0.018 * h, 0.020 * h, length * 0.55), context="fuller")
    elif kind in ("staff", "scepter"):
        top = base[2] + 0.46 * h
        out.taper(material_shaft, "wood", "weapon_r",
                  [(base[0], base[1], base[2] - 0.46 * h), (base[0], base[1], top)],
                  [0.028 * h, 0.022 * h], 6, context="staff shaft")
        out.loft(1, "trim", "weapon_r", [
            (base[0], base[1], top - 0.05 * h, 0.036 * h, 0.036 * h),
            (base[0], base[1], top + 0.015 * h, 0.050 * h, 0.050 * h),
            (base[0], base[1], top + 0.065 * h, 0.028 * h, 0.028 * h),
        ], sides=7, context="staff head")
        out.ellipsoid(1, "glow", "weapon_r", (base[0], base[1], top + 0.115 * h),
                      (0.060 * h, 0.060 * h, 0.075 * h), count=4, sides=7, context="staff orb")
        for sign in (-1.0, 1.0):
            out.spike(1, "trim", "weapon_r",
                      (base[0] + sign * 0.045 * h, base[1], top + 0.035 * h),
                      (base[0] + sign * 0.105 * h, base[1], top + 0.150 * h), 0.020 * h, context="orb prong")
    elif kind in ("scythe", "sickle"):
        top = base[2] + 0.58 * h
        out.taper(material_shaft, "wood", "weapon_r",
                  [(base[0], base[1], base[2] - 0.50 * h), (base[0], base[1] + 0.02 * h, top)],
                  [0.026 * h, 0.022 * h], 6, context="scythe shaft")
        reach = 0.36 * h if kind == "scythe" else 0.22 * h
        out.taper(material_blade, "blade", "weapon_r", [
            (base[0], base[1] + 0.02 * h, top),
            (base[0], base[1] + reach * 0.55, top + 0.075 * h),
            (base[0], base[1] + reach, top - 0.02 * h),
            (base[0], base[1] + reach * 0.86, top - 0.17 * h),
        ], [0.045 * h, 0.040 * h, 0.028 * h, 0.006 * h], 4, smooth=False, context="scythe blade")
        out.octa(1, "glow", "weapon_r", (base[0], base[1] + 0.02 * h, top + 0.025 * h),
                 0.040 * h, 0.050 * h, 0.040 * h, context="scythe jewel")
    elif kind in ("hammer", "maul", "axe"):
        top = base[2] + 0.44 * h
        out.taper(material_shaft, "wood", "weapon_r",
                  [(base[0], base[1], base[2] - 0.46 * h), (base[0], base[1], top + 0.04 * h)],
                  [0.030 * h, 0.026 * h], 6, context="haft")
        if kind == "axe":
            out.box(material_blade, "blade", "weapon_r", (base[0] + 0.11 * h, base[1], top),
                    (0.19 * h, 0.030 * h, 0.26 * h), context="axe head")
            out.octa(material_blade, "blade_light", "weapon_r",
                     (base[0] + 0.20 * h, base[1], top), 0.055 * h, 0.16 * h, 0.035 * h, context="axe edge")
        else:
            size = (0.20 * h, 0.20 * h, 0.18 * h) if kind == "maul" else (0.32 * h, 0.20 * h, 0.18 * h)
            out.box(material_blade, "armor", "weapon_r", (base[0], base[1], top), size, context="hammer head")
            out.box(1, "trim", "weapon_r", (base[0], base[1], top), (size[0] * 1.04, 0.045 * h, size[2] * 1.05),
                    context="hammer band")
            out.octa(1, "glow", "weapon_r", (base[0], base[1] + size[1] * 0.5, top),
                     0.035 * h, 0.055 * h, 0.020 * h, context="hammer sigil")


# ---------------------------------------------------------------------------
# Toad rig: mire toads, matriarch and the bog colossus
# ---------------------------------------------------------------------------

def toad_skeleton(spec):
    h = spec["geometry"]["height_m"]
    bulk = float(spec["geometry"].get("bulk", 1.0))
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.10 * h), None, True),
        ("body", (0, 0, 0.18 * h), (0, 0, 0.50 * h), "root", True),
        ("head", (0, 0.22 * h * bulk, 0.47 * h), (0, 0.54 * h * bulk, 0.44 * h), "body", True),
        ("jaw", (0, 0.20 * h * bulk, 0.30 * h), (0, 0.58 * h * bulk, 0.26 * h), "head", True),
        ("throat", (0, 0.22 * h * bulk, 0.26 * h), (0, 0.46 * h * bulk, 0.185 * h), "head", True),
        ("back", (0, -0.08 * h, 0.54 * h), (0, -0.08 * h, 0.68 * h), "body", True),
    ]
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        bones += [
            ("leg_fore" + side, (sign * 0.24 * h * bulk, 0.24 * h * bulk, 0.34 * h),
             (sign * 0.38 * h * bulk, 0.36 * h * bulk, 0.02 * h), "body", True),
            ("leg_hind" + side, (sign * 0.30 * h * bulk, -0.20 * h * bulk, 0.36 * h),
             (sign * 0.47 * h * bulk, -0.26 * h * bulk, 0.02 * h), "body", True),
        ]
    return bones


def build_toad(spec, out):
    h = spec["geometry"]["height_m"]
    bulk = float(spec["geometry"].get("bulk", 1.0))
    look = spec.get("look", {})
    # Barrel body: low, wide and heavy.
    out.ellipsoid(0, "base_dark", "body", (0, -0.06 * h * bulk, 0.40 * h),
                  (0.40 * h * bulk, 0.47 * h * bulk, 0.33 * h), count=6, sides=12, context="toad body")
    out.ellipsoid(0, "base_light", "body", (0, -0.02 * h * bulk, 0.33 * h),
                  (0.34 * h * bulk, 0.38 * h * bulk, 0.23 * h), count=4, sides=10, context="belly")
    # Upper head and separate lower jaw with a dark mouth gap.
    out.ellipsoid(0, "base", "head", (0, 0.31 * h * bulk, 0.46 * h),
                  (0.34 * h * bulk, 0.28 * h * bulk, 0.18 * h), count=4, sides=10, context="head")
    out.ellipsoid(0, "base_dark", "jaw", (0, 0.33 * h * bulk, 0.32 * h),
                  (0.31 * h * bulk, 0.29 * h * bulk, 0.105 * h), count=4, sides=10, context="jaw")
    out.loft(0, "deep", "head", [
        (0, 0.575 * h * bulk, 0.385 * h, 0.24 * h * bulk, 0.020 * h),
        (0, 0.565 * h * bulk, 0.415 * h, 0.26 * h * bulk, 0.026 * h),
    ], sides=8, context="mouth gap")
    out.ellipsoid(0, "base_light", "throat", (0, 0.30 * h * bulk, 0.245 * h),
                  (0.22 * h * bulk, 0.23 * h * bulk, 0.135 * h), count=4, sides=8, context="throat sac")
    # Bulging eyes with dark pupils and glowing irises.
    for sign in (-1.0, 1.0):
        center = (sign * 0.20 * h * bulk, 0.36 * h * bulk, 0.595 * h)
        out.ellipsoid(1, "bone", "head", center, (0.095 * h * bulk, 0.095 * h * bulk, 0.090 * h),
                      count=4, sides=8, context="eye bulge")
        out.octa(1, "eye", "head", (center[0] + sign * 0.035 * h * bulk, center[1] + 0.055 * h * bulk,
                                    center[2] + 0.018 * h), 0.036 * h * bulk, 0.044 * h, 0.028 * h, context="eye")
        out.octa(0, "deep", "head", (center[0] + sign * 0.045 * h * bulk, center[1] + 0.073 * h * bulk,
                                     center[2] + 0.018 * h), 0.016 * h, 0.032 * h, 0.012 * h, context="pupil")
    # Warty spines and optional crown of eyes for the boss variants.
    count = 7 if look.get("crown") else 5
    for index in range(count):
        angle = -1.1 + 2.2 * index / max(1, count - 1)
        px = math.sin(angle) * 0.30 * h * bulk
        py = -0.10 * h * bulk - math.cos(angle) * 0.26 * h * bulk
        pz = 0.64 * h + (0.06 * h if index % 2 else 0.0)
        out.octa(1, "glow" if look.get("crown") and index % 2 == 0 else "trim", "back",
                 (px, py, pz), 0.050 * h * bulk, 0.075 * h * bulk, 0.050 * h * bulk, context="back wart")
    if look.get("crown"):
        for index in range(6):
            angle = math.tau * index / 6
            base = (math.cos(angle) * 0.18 * h * bulk, 0.27 * h * bulk + math.sin(angle) * 0.13 * h * bulk, 0.61 * h)
            tip = (base[0] * 1.45, base[1] + 0.05 * h * bulk, 0.76 * h)
            out.spike(1, "bone", "head", base, tip, 0.030 * h * bulk, context="bog crown")
    # Folded legs and webbed feet.
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        fx = sign * 0.34 * h * bulk
        out.taper(0, "base", "leg_fore" + side, [
            (sign * 0.24 * h * bulk, 0.22 * h * bulk, 0.33 * h),
            (fx, 0.32 * h * bulk, 0.20 * h), (sign * 0.40 * h * bulk, 0.40 * h * bulk, 0.03 * h),
        ], [0.090 * h * bulk, 0.075 * h * bulk, 0.060 * h * bulk], 7, context="fore leg")
        out.ellipsoid(0, "base_light", "leg_fore" + side,
                      (sign * 0.41 * h * bulk, 0.42 * h * bulk, 0.035 * h),
                      (0.105 * h * bulk, 0.135 * h * bulk, 0.040 * h), count=3, sides=7, context="fore foot")
        hx = sign * 0.36 * h * bulk
        out.ellipsoid(0, "base_dark", "leg_hind" + side,
                      (hx, -0.20 * h * bulk, 0.29 * h),
                      (0.185 * h * bulk, 0.245 * h * bulk, 0.200 * h), count=4, sides=9, context="hind thigh")
        out.taper(0, "base", "leg_hind" + side, [
            (hx, -0.24 * h * bulk, 0.24 * h),
            (sign * 0.44 * h * bulk, -0.28 * h * bulk, 0.12 * h),
            (sign * 0.47 * h * bulk, -0.18 * h * bulk, 0.035 * h),
        ], [0.110 * h * bulk, 0.085 * h * bulk, 0.070 * h * bulk], 7, context="hind leg")
        out.ellipsoid(0, "base_light", "leg_hind" + side,
                      (sign * 0.47 * h * bulk, -0.12 * h * bulk, 0.038 * h),
                      (0.120 * h * bulk, 0.170 * h * bulk, 0.042 * h), count=3, sides=7, context="hind foot")
    return out


# ---------------------------------------------------------------------------
# Arachnid rig: crypt spiders and void crawlers
# ---------------------------------------------------------------------------

def arachnid_skeleton(spec):
    h = spec["geometry"]["height_m"]
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.10 * h), None, True),
        ("thorax", (0, 0.0, 0.34 * h), (0, 0.18 * h, 0.34 * h), "root", True),
        ("abdomen", (0, -0.10 * h, 0.34 * h), (0, -0.46 * h, 0.34 * h), "thorax", True),
        ("head", (0, 0.12 * h, 0.32 * h), (0, 0.36 * h, 0.30 * h), "thorax", True),
        ("mandible.l", (-0.07 * h, 0.30 * h, 0.28 * h), (-0.10 * h, 0.48 * h, 0.20 * h), "head", True),
        ("mandible.r", (0.07 * h, 0.30 * h, 0.28 * h), (0.10 * h, 0.48 * h, 0.20 * h), "head", True),
    ]
    for index in range(4):
        for side, sign in ((".l", -1.0), (".r", 1.0)):
            bones.append(("leg_%d%s" % (index, side),
                          (sign * 0.12 * h, 0.18 * h - index * 0.11 * h, 0.34 * h),
                          (sign * 0.64 * h, 0.16 * h - index * 0.13 * h, 0.02 * h), "thorax", True))
    return bones


def build_arachnid(spec, out):
    h = spec["geometry"]["height_m"]
    look = spec.get("look", {})
    bulk = float(spec["geometry"].get("bulk", 1.0))
    out.ellipsoid(0, "base_dark", "abdomen", (0, -0.30 * h, 0.38 * h),
                  (0.25 * h * bulk, 0.30 * h * bulk, 0.22 * h * bulk), count=5, sides=10, context="abdomen")
    out.ellipsoid(0, "base", "abdomen", (0, -0.26 * h, 0.43 * h),
                  (0.19 * h * bulk, 0.22 * h * bulk, 0.12 * h * bulk), count=3, sides=8, context="abdomen plate")
    out.ellipsoid(0, "base", "thorax", (0, 0.06 * h, 0.35 * h),
                  (0.17 * h * bulk, 0.20 * h * bulk, 0.14 * h * bulk), count=4, sides=9, context="thorax")
    out.ellipsoid(0, "base_dark", "head", (0, 0.27 * h, 0.30 * h),
                  (0.115 * h * bulk, 0.13 * h * bulk, 0.10 * h * bulk), count=4, sides=8, context="head")
    # Mandibles, fangs and clustered eyes.
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        out.taper(1, "bone", "mandible" + side, [
            (sign * 0.065 * h, 0.32 * h, 0.27 * h),
            (sign * 0.11 * h, 0.41 * h, 0.22 * h),
            (sign * 0.045 * h, 0.47 * h, 0.17 * h),
        ], [0.045 * h * bulk, 0.035 * h * bulk, 0.006 * h], 5, smooth=False, context="mandible")
        for index in range(3):
            out.octa(1, "eye", "head",
                     (sign * (0.035 + 0.028 * index) * h, 0.385 * h - 0.020 * index * h, 0.34 * h + 0.015 * index * h),
                     0.022 * h, 0.024 * h, 0.020 * h, context="spider eye")
    # Markings, spikes and glowing sacs on the abdomen.
    for index in range(3 if not look.get("spikes") else 5):
        py = (-0.20 - 0.085 * index) * h
        out.octa(1, "glow" if index % 2 == 0 else "trim", "abdomen",
                 (0, py, 0.56 * h - 0.035 * index * h),
                 0.065 * h * bulk, 0.055 * h, 0.060 * h * bulk, context="abdomen marking")
    if look.get("spikes"):
        for sign in (-1.0, 1.0):
            for index in range(3):
                base = (sign * 0.14 * h * bulk, (-0.18 - 0.10 * index) * h, 0.52 * h)
                tip = (sign * 0.24 * h * bulk, base[1] - 0.05 * h, 0.72 * h)
                out.spike(1, "trim", "abdomen", base, tip, 0.032 * h, context="void spine")
    # Eight jointed legs.
    for index in range(4):
        for side, sign in ((".l", -1.0), (".r", 1.0)):
            bone = "leg_%d%s" % (index, side)
            ay = 0.18 * h - index * 0.11 * h
            ax = sign * 0.12 * h
            kx = sign * (0.42 + 0.02 * index) * h
            ky = ay + (0.05 - 0.025 * index) * h
            kz = (0.56 - 0.03 * abs(index - 1.5)) * h
            fx = sign * (0.64 + 0.020 * index) * h
            fy = ay + 0.02 * h - 0.02 * index * h
            out.taper(0, "base", bone, [(ax, ay, 0.35 * h), (kx, ky, kz)],
                      [0.055 * h * bulk, 0.046 * h * bulk], 6, smooth=True, context="leg upper")
            out.taper(0, "base_dark", bone, [(kx, ky, kz), (kx + sign * 0.05 * h, ky, 0.22 * h),
                                             (fx, fy, 0.025 * h)],
                      [0.044 * h * bulk, 0.036 * h * bulk, 0.012 * h], 6, smooth=True, context="leg lower")
    return out


# ---------------------------------------------------------------------------
# Golem rig: iron mine constructs, magma colossus and the forge tyrant
# ---------------------------------------------------------------------------

def golem_skeleton(spec):
    h = spec["geometry"]["height_m"]
    bulk = float(spec["geometry"].get("bulk", 1.0))
    sx = 0.29 * h * bulk
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.12 * h), None, True),
        ("hips", (0, 0, 0.44 * h), (0, 0, 0.55 * h), "root", True),
        ("chest", (0, 0, 0.55 * h), (0, 0, 0.82 * h), "hips", True),
        ("head", (0, 0.03 * h, 0.84 * h), (0, 0.05 * h, 0.98 * h), "chest", True),
        ("core", (0, 0.16 * h, 0.68 * h), (0, 0.25 * h, 0.68 * h), "chest", True),
    ]
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        bones += [
            ("arm_upper" + side, (sign * sx, 0.0, 0.78 * h), (sign * (sx + 0.10 * h), 0.03 * h, 0.56 * h),
             "chest", True),
            ("arm_lower" + side, (sign * (sx + 0.10 * h), 0.03 * h, 0.56 * h),
             (sign * (sx + 0.18 * h), 0.08 * h, 0.28 * h), "arm_upper" + side, True),
            ("leg_upper" + side, (sign * 0.15 * h * bulk, 0.0, 0.44 * h),
             (sign * 0.16 * h * bulk, 0.0, 0.25 * h), "hips", True),
            ("leg_lower" + side, (sign * 0.16 * h * bulk, 0.0, 0.25 * h),
             (sign * 0.17 * h * bulk, 0.02 * h, 0.04 * h), "leg_upper" + side, True),
        ]
    return bones


def build_golem(spec, out):
    h = spec["geometry"]["height_m"]
    bulk = float(spec["geometry"].get("bulk", 1.0))
    look = spec.get("look", {})
    sx = 0.29 * h * bulk
    # Legs and wide feet.
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        x = sign * 0.16 * h * bulk
        out.loft(0, "base_dark", "leg_upper" + side, [
            (x, 0, 0.23 * h, 0.095 * h * bulk, 0.110 * h * bulk),
            (x, 0, 0.34 * h, 0.115 * h * bulk, 0.125 * h * bulk),
            (x, 0, 0.45 * h, 0.110 * h * bulk, 0.120 * h * bulk),
        ], sides=6, smooth=False, context="golem thigh")
        out.loft(0, "base", "leg_lower" + side, [
            (x, 0.010 * h, 0.04 * h, 0.100 * h * bulk, 0.120 * h * bulk),
            (x, 0.010 * h, 0.14 * h, 0.120 * h * bulk, 0.135 * h * bulk),
            (x, 0.005 * h, 0.25 * h, 0.100 * h * bulk, 0.112 * h * bulk),
        ], sides=6, smooth=False, context="golem shin")
        out.box(1, "armor_dark", "leg_lower" + side, (x, 0.040 * h, 0.030 * h),
                (0.165 * h * bulk, 0.22 * h * bulk, 0.060 * h), context="golem foot")
        out.box(1, "glow" if look.get("molten") else "trim", "leg_lower" + side,
                (x, 0.014 * h, 0.16 * h), (0.112 * h * bulk, 0.030 * h, 0.085 * h), context="leg rune")
    # Pelvis and barrel chest made of stacked stone blocks.
    out.box(0, "base_dark", "hips", (0, 0, 0.50 * h), (0.34 * h * bulk, 0.25 * h * bulk, 0.13 * h),
            context="golem pelvis")
    out.box(1, "trim", "hips", (0, 0.132 * h * bulk, 0.50 * h), (0.14 * h * bulk, 0.035 * h, 0.10 * h),
            context="golem buckle")
    out.loft(0, "base", "chest", [
        (0, 0.01 * h, 0.55 * h, 0.20 * h * bulk, 0.155 * h * bulk),
        (0, 0.01 * h, 0.66 * h, 0.28 * h * bulk, 0.195 * h * bulk),
        (0, 0.01 * h, 0.78 * h, 0.34 * h * bulk, 0.215 * h * bulk),
        (0, 0.01 * h, 0.86 * h, 0.24 * h * bulk, 0.165 * h * bulk),
    ], sides=7, phase=math.pi / 7, smooth=False, context="golem chest")
    out.loft(1, "armor_dark", "chest", [
        (0, 0.02 * h, 0.62 * h, 0.22 * h * bulk, 0.19 * h * bulk),
        (0, 0.02 * h, 0.74 * h, 0.30 * h * bulk, 0.22 * h * bulk),
        (0, 0.02 * h, 0.84 * h, 0.22 * h * bulk, 0.17 * h * bulk),
    ], sides=7, phase=0.24, smooth=False, context="chest slab")
    # Molten/crystal core and fissures.
    out.octa(1, "glow", "core", (0, 0.20 * h * bulk, 0.70 * h), 0.085 * h * bulk, 0.110 * h, 0.065 * h,
             context="golem core")
    for sign in (-1.0, 1.0):
        out.taper(1, "glow", "chest", [
            (sign * 0.07 * h, 0.195 * h * bulk, 0.72 * h),
            (sign * 0.16 * h * bulk, 0.175 * h * bulk, 0.66 * h),
            (sign * 0.22 * h * bulk, 0.135 * h * bulk, 0.60 * h),
        ], [0.024 * h, 0.021 * h, 0.008 * h], 5, smooth=False, context="core fissure")
    # Head: low block with glowing eye slit and crown/horns.
    out.loft(0, "base_dark", "head", [
        (0, 0.03 * h, 0.84 * h, 0.095 * h * bulk, 0.090 * h * bulk),
        (0, 0.04 * h, 0.91 * h, 0.105 * h * bulk, 0.095 * h * bulk),
        (0, 0.04 * h, 0.97 * h, 0.072 * h * bulk, 0.070 * h * bulk),
    ], sides=6, smooth=False, context="golem head")
    out.box(1, "glow", "head", (0, 0.126 * h * bulk, 0.905 * h), (0.105 * h * bulk, 0.030 * h, 0.028 * h),
            context="golem eye slit")
    if look.get("crown"):
        for index in range(5):
            angle = -0.9 + 0.45 * index
            base = (math.sin(angle) * 0.085 * h * bulk, 0.03 * h, 0.955 * h)
            tip = (base[0] * 1.25, base[1], 1.075 * h)
            out.spike(1, "trim", "head", base, tip, 0.028 * h * bulk, context="golem crown")
    if look.get("horns"):
        for sign in (-1.0, 1.0):
            out.spike(1, "trim", "head", (sign * 0.085 * h * bulk, 0.02 * h, 0.95 * h),
                      (sign * 0.22 * h * bulk, -0.02 * h, 1.08 * h), 0.040 * h * bulk, context="golem horn")
    # Massive arms with shoulder boulders, bands and slam fists. Every arm
    # offset stays in single-bulk space so wide golem bosses keep a ~1.8x
    # height-to-span silhouette instead of ballooning past dungeon lanes.
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        out.ellipsoid(0, "base", "arm_upper" + side, (sign * (sx + 0.02 * h), 0.01 * h, 0.80 * h),
                      (0.145 * h * bulk, 0.155 * h * bulk, 0.125 * h * bulk), count=4, sides=7,
                      smooth=False, context="shoulder boulder")
        out.loft(0, "base_dark", "arm_upper" + side, [
            (sign * (sx + 0.09 * h), 0.02 * h, 0.60 * h, 0.095 * h * bulk, 0.105 * h * bulk),
            (sign * (sx + 0.04 * h), 0.02 * h, 0.72 * h, 0.115 * h * bulk, 0.125 * h * bulk),
            (sign * (sx + 0.01 * h), 0.01 * h, 0.82 * h, 0.105 * h * bulk, 0.115 * h * bulk),
        ], sides=6, smooth=False, context="upper arm")
        out.loft(0, "base", "arm_lower" + side, [
            (sign * (sx + 0.19 * h), 0.08 * h, 0.28 * h, 0.130 * h * bulk, 0.140 * h * bulk),
            (sign * (sx + 0.15 * h), 0.05 * h, 0.42 * h, 0.145 * h * bulk, 0.155 * h * bulk),
            (sign * (sx + 0.11 * h), 0.035 * h, 0.56 * h, 0.115 * h * bulk, 0.120 * h * bulk),
        ], sides=6, smooth=False, context="forearm")
        out.box(1, "armor_dark", "arm_lower" + side,
                (sign * (sx + 0.19 * h), 0.085 * h, 0.245 * h),
                (0.235 * h * bulk, 0.235 * h * bulk, 0.135 * h), context="slam fist")
        out.box(1, "glow" if look.get("molten") else "trim", "arm_lower" + side,
                (sign * (sx + 0.15 * h), 0.05 * h, 0.44 * h),
                (0.155 * h * bulk, 0.165 * h * bulk, 0.035 * h), context="arm band")
        for index in range(2):
            out.spike(1, "trim" if not look.get("molten") else "glow", "arm_upper" + side,
                      (sign * (sx + 0.08 * h), -0.06 * h, (0.86 + 0.04 * index) * h),
                      (sign * (sx + 0.14 * h), -0.13 * h, (1.00 + 0.05 * index) * h),
                      0.038 * h * bulk, context="shoulder shard")
    # Jagged back plates.
    for index, sign in enumerate((-1.0, 0.0, 1.0)):
        out.octa(1, "armor_dark", "chest",
                 (sign * 0.14 * h * bulk, -0.19 * h * bulk, (0.64 + 0.05 * (index % 2)) * h),
                 0.085 * h * bulk, 0.120 * h, 0.055 * h, context="back plate")
    return out


# ---------------------------------------------------------------------------
# Wraith rig: vine-bound spirits and eclipse walkers
# ---------------------------------------------------------------------------

def wraith_skeleton(spec):
    h = spec["geometry"]["height_m"]
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.12 * h), None, True),
        ("body", (0, 0, 0.50 * h), (0, 0, 0.72 * h), "root", True),
        ("cloak_1", (0, 0, 0.52 * h), (0, 0, 0.34 * h), "body", True),
        ("cloak_2", (0, 0, 0.34 * h), (0, 0, 0.10 * h), "cloak_1", True),
        ("hood", (0, 0, 0.76 * h), (0, 0, 0.92 * h), "body", True),
        ("head", (0, 0.02 * h, 0.82 * h), (0, 0.03 * h, 0.97 * h), "hood", True),
        ("arm.l", (-0.18 * h, 0.02 * h, 0.72 * h), (-0.32 * h, 0.12 * h, 0.45 * h), "body", True),
        ("arm.r", (0.18 * h, 0.02 * h, 0.72 * h), (0.32 * h, 0.12 * h, 0.45 * h), "body", True),
        ("tendril.l", (-0.22 * h, -0.02 * h, 0.36 * h), (-0.34 * h, 0.02 * h, 0.08 * h), "cloak_1", True),
        ("tendril.r", (0.22 * h, -0.02 * h, 0.36 * h), (0.34 * h, 0.02 * h, 0.08 * h), "cloak_1", True),
        ("halo", (0, -0.04 * h, 0.94 * h), (0, -0.04 * h, 1.06 * h), "head", True),
    ]
    return bones


def build_wraith(spec, out):
    h = spec["geometry"]["height_m"]
    look = spec.get("look", {})
    bulk = float(spec["geometry"].get("bulk", 1.0))

    def cloak_color(vertex):
        return "cloth_dark" if vertex.z < 0.28 * h else "cloth"

    def cloak_weights(vertex):
        t = clamp((0.62 * h - vertex.z) / (0.52 * h))
        if t < 0.5:
            return mix("body", "cloak_1", t * 2.0)
        return mix("cloak_1", "cloak_2", (t - 0.5) * 2.0)

    # Tattered floating robe with no feet.
    out.loft(0, cloak_color, cloak_weights, [
        (0, 0.0, 0.70 * h, 0.155 * h * bulk, 0.115 * h * bulk),
        (0, 0.0, 0.58 * h, 0.185 * h * bulk, 0.140 * h * bulk),
        (0, 0.0, 0.42 * h, 0.225 * h * bulk, 0.175 * h * bulk),
        (0, 0.0, 0.26 * h, 0.270 * h * bulk, 0.210 * h * bulk),
        (0, 0.0, 0.075 * h, 0.315 * h * bulk, 0.245 * h * bulk),
    ], sides=12, phase=0.2, irregular=0.07, smooth=False, context="wraith cloak")
    # Tattered strips at the hem.
    for index in range(6):
        angle = -1.2 + 0.48 * index
        px = math.sin(angle) * 0.27 * h * bulk
        py = math.cos(angle) * 0.20 * h * bulk
        out.taper(0, "cloth_dark", "cloak_2", [
            (px, py, 0.16 * h), (px * 1.10, py * 1.10, 0.04 * h)
        ], [0.050 * h * bulk, 0.008 * h], 4, smooth=False, context="cloak tatter")
    # Chest, collar and hood.
    out.ellipsoid(1, "armor_dark", "body", (0, 0.015 * h, 0.66 * h),
                  (0.150 * h * bulk, 0.115 * h * bulk, 0.140 * h * bulk), count=4, sides=8, context="wraith chest")
    out.loft(1, "trim", "body", [
        (0, 0.0, 0.73 * h, 0.170 * h * bulk, 0.130 * h * bulk),
        (0, 0.0, 0.775 * h, 0.135 * h * bulk, 0.110 * h * bulk),
    ], sides=10, context="wraith collar")
    out.ellipsoid(0, "cloth_dark", "hood", (0, 0.005 * h, 0.865 * h),
                  (0.105 * h * bulk, 0.115 * h * bulk, 0.115 * h), count=4, sides=9, context="wraith hood")
    out.loft(0, "deep", "head", [
        (0, 0.088 * h, 0.81 * h, 0.060 * h, 0.036 * h),
        (0, 0.098 * h, 0.86 * h, 0.068 * h, 0.040 * h),
        (0, 0.086 * h, 0.91 * h, 0.052 * h, 0.032 * h),
    ], sides=7, context="wraith face void")
    for sign in (-1.0, 1.0):
        out.octa(1, "eye", "head", (sign * 0.030 * h, 0.125 * h, 0.865 * h),
                 0.022 * h, 0.020 * h, 0.016 * h, context="wraith eye")
        out.taper(0, "cloth", "hood", [
            (sign * 0.065 * h, 0.015 * h, 0.925 * h), (sign * 0.115 * h, -0.045 * h, 0.955 * h),
        ], [0.030 * h, 0.006 * h], 5, context="hood horn")
    # Bone arms with long claws.
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        out.taper(1, "bone", "arm" + side, [
            (sign * 0.165 * h * bulk, 0.015 * h, 0.715 * h),
            (sign * 0.245 * h * bulk, 0.070 * h, 0.60 * h),
            (sign * 0.315 * h * bulk, 0.125 * h, 0.47 * h),
        ], [0.046 * h * bulk, 0.038 * h * bulk, 0.026 * h * bulk], 6, context="wraith arm")
        for index in range(3):
            base = (sign * 0.315 * h * bulk, 0.130 * h, 0.47 * h)
            tip = (base[0] + sign * (0.02 + 0.025 * index) * h, base[1] + (0.06 - 0.015 * index) * h,
                   (0.37 - 0.01 * index) * h)
            out.spike(1, "bone", "arm" + side, base, tip, 0.018 * h, context="wraith claw")
    # Hanging tendrils and thorns.
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        out.taper(0, "base_dark", "tendril" + side, [
            (sign * 0.22 * h * bulk, -0.02 * h, 0.36 * h),
            (sign * 0.30 * h * bulk, 0.02 * h, 0.22 * h),
            (sign * 0.26 * h * bulk, 0.05 * h, 0.08 * h),
        ], [0.045 * h * bulk, 0.034 * h * bulk, 0.008 * h], 5, context="wraith tendril")
        if look.get("thorns"):
            for index in range(3):
                z = (0.56 - 0.10 * index) * h
                out.spike(1, "trim", "body", (sign * 0.16 * h * bulk, -0.02 * h, z),
                          (sign * 0.30 * h * bulk, -0.04 * h, z + 0.08 * h), 0.025 * h, context="vine thorn")
    if look.get("crown"):
        for index in range(6):
            angle = math.tau * index / 6
            base = (math.cos(angle) * 0.10 * h * bulk, math.sin(angle) * 0.07 * h * bulk, 0.95 * h)
            tip = (base[0] * 1.6, base[1] * 1.6, 1.075 * h)
            out.spike(1, "glow", "head", base, tip, 0.020 * h, context="eclipse crown")
    if look.get("halo"):
        for index in range(10):
            angle = math.tau * index / 10
            a = (math.cos(angle) * 0.21 * h, -0.05 * h, 0.99 * h + math.sin(angle) * 0.045 * h)
            b_angle = math.tau * (index + 1) / 10
            b = (math.cos(b_angle) * 0.21 * h, -0.05 * h, 0.99 * h + math.sin(b_angle) * 0.045 * h)
            out.taper(1, "glow", "halo", [a, b], [0.013 * h, 0.013 * h], 5, context="eclipse halo")
    # Chest rune.
    out.octa(1, "glow", "body", (0, 0.128 * h, 0.66 * h), 0.050 * h * bulk, 0.065 * h, 0.028 * h,
             context="wraith sigil")
    return out


# ---------------------------------------------------------------------------
# Bird rig: frost ravens and the frost roc
# ---------------------------------------------------------------------------

def bird_skeleton(spec):
    h = spec["geometry"]["height_m"]
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.10 * h), None, True),
        ("body", (0, 0, 0.38 * h), (0, 0.16 * h, 0.52 * h), "root", True),
        ("neck", (0, 0.14 * h, 0.55 * h), (0, 0.24 * h, 0.74 * h), "body", True),
        ("head", (0, 0.24 * h, 0.74 * h), (0, 0.36 * h, 0.82 * h), "neck", True),
        ("beak", (0, 0.34 * h, 0.80 * h), (0, 0.54 * h, 0.76 * h), "head", True),
        ("tail", (0, -0.24 * h, 0.48 * h), (0, -0.52 * h, 0.34 * h), "body", True),
    ]
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        bones += [
            ("wing_a" + side, (sign * 0.11 * h, 0.02 * h, 0.58 * h),
             (sign * 0.42 * h, -0.02 * h, 0.67 * h), "body", True),
            ("wing_b" + side, (sign * 0.42 * h, -0.02 * h, 0.67 * h),
             (sign * 0.79 * h, -0.16 * h, 0.48 * h), "wing_a" + side, True),
            ("leg" + side, (sign * 0.10 * h, 0.02 * h, 0.26 * h),
             (sign * 0.12 * h, 0.10 * h, 0.02 * h), "body", True),
        ]
    return bones


def build_bird(spec, out):
    h = spec["geometry"]["height_m"]
    look = spec.get("look", {})
    bulk = float(spec["geometry"].get("bulk", 1.0))
    # Layered body, breast and neck.
    out.ellipsoid(0, "base_dark", "body", (0, -0.02 * h, 0.46 * h),
                  (0.16 * h * bulk, 0.30 * h * bulk, 0.17 * h * bulk), count=5, sides=10, context="raven body")
    out.ellipsoid(0, "base_light", "body", (0, 0.08 * h * bulk, 0.44 * h),
                  (0.115 * h * bulk, 0.17 * h * bulk, 0.13 * h * bulk), count=4, sides=8, context="breast")
    out.taper(0, "base", "neck", [
        (0, 0.15 * h, 0.52 * h), (0, 0.21 * h, 0.66 * h), (0, 0.26 * h, 0.77 * h),
    ], [0.095 * h * bulk, 0.075 * h * bulk, 0.065 * h * bulk], 7, context="neck")
    out.ellipsoid(0, "base_dark", "head", (0, 0.29 * h, 0.79 * h),
                  (0.082 * h * bulk, 0.100 * h * bulk, 0.080 * h * bulk), count=4, sides=8, context="head")
    # Hooked beak and eyes.
    out.taper(1, "trim", "beak", [
        (0, 0.35 * h, 0.795 * h), (0, 0.45 * h, 0.775 * h), (0, 0.54 * h, 0.735 * h),
    ], [0.045 * h * bulk, 0.030 * h * bulk, 0.006 * h], 5, smooth=False, context="beak")
    for sign in (-1.0, 1.0):
        out.octa(1, "eye", "head", (sign * 0.066 * h * bulk, 0.335 * h, 0.81 * h),
                 0.020 * h, 0.022 * h, 0.018 * h, context="raven eye")
    # Crest feathers.
    crest = 4 if look.get("boss_crest") else 2
    for index in range(crest):
        sign = -1.0 if index % 2 else 1.0
        out.spike(1, "glow" if look.get("boss_crest") else "trim", "head",
                  (sign * 0.02 * h, (0.23 - 0.02 * index) * h, 0.86 * h),
                  (sign * 0.06 * h, (0.14 - 0.04 * index) * h, (0.98 + 0.02 * index) * h),
                  0.026 * h * bulk, context="crest feather")
    # Layered wings: inner and outer feather fans.
    span = 1.25 if look.get("boss_crest") else 1.0
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        root_pt = (sign * 0.10 * h * bulk, 0.02 * h, 0.60 * h)
        elbow = (sign * 0.42 * h * bulk * span, -0.02 * h, 0.69 * h)
        tip = (sign * 0.80 * h * bulk * span, -0.15 * h, 0.50 * h)
        out.taper(0, "base_dark", "wing_a" + side, [root_pt, elbow],
                  [0.090 * h * bulk, 0.062 * h * bulk], 6, smooth=False, context="wing arm")
        out.taper(1, "base", "wing_b" + side, [elbow, tip],
                  [0.062 * h * bulk, 0.018 * h], 5, smooth=False, context="wing tip")
        outer = "wing_b" + side
        inner = "wing_a" + side
        for index in range(5):
            t = index / 4.0
            a_pt = (sign * (0.30 + 0.42 * t) * h * bulk * span, (0.01 - 0.12 * t) * h,
                    (0.66 + 0.02 * math.sin(t * math.pi)) * h)
            length = (0.26 + 0.10 * math.sin(t * math.pi)) * h * (1.15 if look.get("boss_crest") else 1.0)
            b_pt = (a_pt[0] + sign * 0.05 * h, a_pt[1] - length * 0.82, a_pt[2] - length * 0.42)
            out.taper(1, "glow" if (look.get("boss_crest") and index >= 3) else "base_light",
                      outer if t > 0.45 else inner, [a_pt, b_pt],
                      [0.040 * h * bulk, 0.008 * h], 4, smooth=False, context="wing feather")
    # Tail fan.
    for index in range(5):
        angle = -0.5 + 0.25 * index
        out.taper(0, "base_dark" if index % 2 else "base", "tail", [
            (0, -0.22 * h, 0.48 * h),
            (math.sin(angle) * 0.15 * h, (-0.44 - 0.04 * math.cos(angle)) * h, (0.37 - 0.05 * math.cos(angle)) * h),
            (math.sin(angle) * 0.20 * h, (-0.54 - 0.05 * math.cos(angle)) * h, (0.31 - 0.06 * math.cos(angle)) * h),
        ], [0.042 * h * bulk, 0.032 * h * bulk, 0.006 * h], 4, smooth=False, context="tail feather")
    # Legs and hooked talons.
    for side, sign in ((".l", -1.0), (".r", 1.0)):
        out.taper(0, "base_dark", "leg" + side, [
            (sign * 0.09 * h * bulk, 0.02 * h, 0.30 * h),
            (sign * 0.11 * h * bulk, 0.05 * h, 0.12 * h),
            (sign * 0.12 * h * bulk, 0.10 * h, 0.025 * h),
        ], [0.032 * h * bulk, 0.024 * h * bulk, 0.018 * h * bulk], 5, context="bird leg")
        for toe in (-1.0, 0.0, 1.0):
            out.spike(1, "trim", "leg" + side,
                      (sign * 0.12 * h * bulk, 0.10 * h, 0.030 * h),
                      (sign * (0.12 + 0.05 * toe) * h * bulk, (0.21 + 0.03 * abs(toe)) * h, 0.018 * h),
                      0.020 * h * bulk, sides=4, context="talon")
    return out


# ---------------------------------------------------------------------------
# Animation tracks (30 fps)
# ---------------------------------------------------------------------------

def _key(tracks, bone, frame, rotation=None, location=None):
    entry = tracks.setdefault(bone, {}).setdefault(frame, {})
    if rotation is not None:
        entry["rotation_euler"] = rotation
    if location is not None:
        entry["location"] = location


def _humanoid_tracks(spec):
    h = spec["geometry"]["height_m"]
    bob = 0.012 * h
    tracks = {}
    # idle: slow breathing, cloth drift and weapon sway.
    idle = {}
    for frame, phase in ((0, 0.0), (15, 1.0), (30, 0.0)):
        _key(idle, "chest", frame, rotation=(0.025 + 0.03 * phase, 0.02 * phase, 0.0))
        _key(idle, "spine", frame, rotation=(0.01 * phase, 0.015 * phase, 0.0))
        _key(idle, "head", frame, rotation=(-0.02 * phase, 0.05 - 0.10 * phase, 0.0))
        _key(idle, "upper_arm.l", frame, rotation=(0.04 * phase, 0.0, 0.04 + 0.03 * phase))
        _key(idle, "upper_arm.r", frame, rotation=(0.06 + 0.05 * phase, 0.0, -0.04 - 0.03 * phase))
        _key(idle, "cape_01", frame, rotation=(0.05 + 0.05 * phase, 0.0, 0.02 * phase))
        _key(idle, "cape_02", frame, rotation=(0.03 + 0.07 * phase, 0.0, -0.03 * phase))
        _key(idle, "weapon_r", frame, rotation=(0.02 * phase, 0.0, 0.0))
        _key(idle, "root", frame, location=(0.0, 0.0, 0.0))
    tracks["idle"] = idle
    # move: deliberate armored stride.
    move = {}
    for frame, s in ((0, 0.0), (8, 1.0), (15, 0.0), (23, -1.0), (30, 0.0)):
        _key(move, "thigh.l", frame, rotation=(-0.46 * s, 0.0, 0.0))
        _key(move, "thigh.r", frame, rotation=(0.46 * s, 0.0, 0.0))
        _key(move, "shin.l", frame, rotation=(0.34 * max(0.0, s), 0.0, 0.0))
        _key(move, "shin.r", frame, rotation=(0.34 * max(0.0, -s), 0.0, 0.0))
        _key(move, "upper_arm.l", frame, rotation=(0.36 * s, 0.0, 0.06))
        _key(move, "upper_arm.r", frame, rotation=(-0.30 * s - 0.08, 0.0, -0.06))
        _key(move, "forearm.r", frame, rotation=(-0.18, 0.0, 0.0))
        _key(move, "chest", frame, rotation=(0.07, -0.05 * s, 0.0))
        _key(move, "hips", frame, rotation=(0.02, 0.08 * s, 0.0))
        _key(move, "cape_01", frame, rotation=(0.10 + 0.10 * abs(s), 0.0, 0.06 * s))
        _key(move, "cape_02", frame, rotation=(0.08 + 0.12 * abs(s), 0.0, -0.06 * s))
        _key(move, "root", frame, location=(0.0, bob * (1.0 - abs(s) * 0.4), 0.0))
    tracks["move"] = move
    # attack: readable wind-up, strike frame 12, follow-through and recovery.
    attack = {}
    poses = {
        0: {"chest": (0.02, 0.0, 0.0), "upper_arm.r": (-0.10, 0.0, -0.06), "forearm.r": (-0.22, 0.0, 0.0),
            "upper_arm.l": (0.05, 0.0, 0.06), "hips": (0.0, 0.0, 0.0), "weapon_r": (0.0, 0.0, 0.0),
            "root": (0.0, 0.0, 0.0)},
        6: {"chest": (-0.26, 0.36, 0.0), "upper_arm.r": (-1.55, 0.10, -0.15), "forearm.r": (-0.55, 0.0, 0.0),
            "upper_arm.l": (-0.35, 0.0, 0.25), "hips": (-0.08, -0.18, 0.0), "weapon_r": (-0.35, 0.0, 0.0),
            "root": (0.0, 0.0, 0.0)},
        12: {"chest": (0.36, -0.32, 0.0), "upper_arm.r": (0.62, -0.10, 0.10), "forearm.r": (0.10, 0.0, 0.0),
             "upper_arm.l": (0.28, 0.0, 0.20), "hips": (0.14, 0.20, 0.0), "weapon_r": (0.25, 0.0, 0.0),
             "root": (0.0, 0.0, 0.0)},
        18: {"chest": (0.24, -0.16, 0.0), "upper_arm.r": (0.38, 0.0, 0.05), "forearm.r": (-0.05, 0.0, 0.0),
             "upper_arm.l": (0.15, 0.0, 0.14), "hips": (0.08, 0.10, 0.0), "weapon_r": (0.12, 0.0, 0.0),
             "root": (0.0, 0.0, 0.0)},
        24: {"chest": (0.02, 0.0, 0.0), "upper_arm.r": (-0.10, 0.0, -0.06), "forearm.r": (-0.22, 0.0, 0.0),
             "upper_arm.l": (0.05, 0.0, 0.06), "hips": (0.0, 0.0, 0.0), "weapon_r": (0.0, 0.0, 0.0),
             "root": (0.0, 0.0, 0.0)},
    }
    for frame, bones in poses.items():
        for bone, rotation in bones.items():
            if bone == "root":
                _key(attack, bone, frame, location=rotation)
            else:
                _key(attack, bone, frame, rotation=rotation)
        _key(attack, "cape_01", frame, rotation=(0.10 + (0.35 if frame in (6, 12) else 0.0), 0.0, 0.0))
        _key(attack, "cape_02", frame, rotation=(0.06 + (0.30 if frame in (6, 12) else 0.0), 0.0, 0.0))
    tracks["attack"] = attack
    hit = {}
    for frame, amount in ((0, 0.0), (4, 1.0), (8, 0.45), (12, 0.0)):
        _key(hit, "chest", frame, rotation=(-0.22 * amount, 0.10 * amount, 0.0))
        _key(hit, "head", frame, rotation=(-0.18 * amount, 0.0, 0.0))
        _key(hit, "upper_arm.l", frame, rotation=(-0.12 * amount, 0.0, 0.20 * amount))
        _key(hit, "hips", frame, rotation=(-0.08 * amount, 0.0, 0.0))
        _key(hit, "root", frame, location=(0.0, 0.0, 0.0))
    tracks["hit"] = hit
    death = {}
    for frame, amount, drop in ((0, 0.0, 0.0), (8, 0.28, -0.02 * h), (18, 0.82, -0.06 * h), (30, 1.38, -0.10 * h)):
        _key(death, "root", frame, rotation=(amount, 0.0, 0.0), location=(0.0, drop, 0.0))
        _key(death, "hips", frame, rotation=(0.18 * amount, 0.0, 0.0))
        _key(death, "chest", frame, rotation=(-0.20 * amount, 0.0, 0.0))
        _key(death, "upper_arm.l", frame, rotation=(-0.45 * amount, 0.0, 0.55 * amount))
        _key(death, "upper_arm.r", frame, rotation=(-0.35 * amount, 0.0, -0.50 * amount))
        _key(death, "cape_01", frame, rotation=(0.25 * amount, 0.0, 0.0))
    tracks["death"] = death
    return tracks


def _toad_tracks(spec):
    h = spec["geometry"]["height_m"]
    tracks = {"idle": {}, "move": {}, "attack": {}, "hit": {}, "death": {}}
    for frame, phase in ((0, 0.0), (15, 1.0), (30, 0.0)):
        _key(tracks["idle"], "body", frame, rotation=(0.015 * phase, 0.0, 0.0))
        _key(tracks["idle"], "throat", frame, rotation=(-0.18 * phase, 0.0, 0.0))
        _key(tracks["idle"], "head", frame, rotation=(-0.04 * phase, 0.03 * phase, 0.0))
        _key(tracks["idle"], "back", frame, rotation=(0.04 * phase, 0.0, 0.0))
        _key(tracks["idle"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, s in ((0, 0.0), (8, 1.0), (15, 0.0), (23, 1.0), (30, 0.0)):
        _key(tracks["move"], "root", frame, location=(0.0, 0.085 * h * s, 0.0))
        _key(tracks["move"], "body", frame, rotation=(0.10 * s, 0.0, 0.0))
        _key(tracks["move"], "leg_hind.l", frame, rotation=(-0.35 * s, 0.0, 0.10 * s))
        _key(tracks["move"], "leg_hind.r", frame, rotation=(-0.35 * s, 0.0, -0.10 * s))
        _key(tracks["move"], "leg_fore.l", frame, rotation=(0.30 * s, 0.0, 0.0))
        _key(tracks["move"], "leg_fore.r", frame, rotation=(0.30 * s, 0.0, 0.0))
        _key(tracks["move"], "jaw", frame, rotation=(0.08 * s, 0.0, 0.0))
    for frame, rot in ((0, (0.0, 0.0)), (6, (-0.20, -0.25)), (12, (0.20, 0.40)), (18, (0.08, 0.12)), (24, (0.0, 0.0))):
        pitch, jaw = rot
        _key(tracks["attack"], "body", frame, rotation=(pitch, 0.0, 0.0))
        _key(tracks["attack"], "head", frame, rotation=(pitch * 0.8, 0.0, 0.0))
        _key(tracks["attack"], "jaw", frame, rotation=(jaw, 0.0, 0.0))
        _key(tracks["attack"], "throat", frame, rotation=(-0.22 if frame == 6 else 0.10 if frame == 12 else 0.0, 0.0, 0.0))
        _key(tracks["attack"], "leg_fore.l", frame, rotation=(-0.25 if frame in (6, 12) else 0.0, 0.0, 0.0))
        _key(tracks["attack"], "leg_fore.r", frame, rotation=(-0.25 if frame in (6, 12) else 0.0, 0.0, 0.0))
        _key(tracks["attack"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, amount in ((0, 0.0), (4, 1.0), (8, 0.4), (12, 0.0)):
        _key(tracks["hit"], "body", frame, rotation=(-0.14 * amount, 0.0, 0.06 * amount))
        _key(tracks["hit"], "head", frame, rotation=(-0.10 * amount, 0.0, 0.0))
        _key(tracks["hit"], "jaw", frame, rotation=(0.20 * amount, 0.0, 0.0))
        _key(tracks["hit"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, amount in ((0, 0.0), (8, 0.30), (18, 0.85), (30, 1.30)):
        _key(tracks["death"], "root", frame, rotation=(amount, 0.0, 0.0), location=(0.0, 0.0, 0.0))
        _key(tracks["death"], "jaw", frame, rotation=(0.28 * amount, 0.0, 0.0))
        _key(tracks["death"], "leg_hind.l", frame, rotation=(-0.30 * amount, 0.0, 0.0))
        _key(tracks["death"], "leg_hind.r", frame, rotation=(-0.30 * amount, 0.0, 0.0))
    return tracks


def _arachnid_tracks(spec):
    h = spec["geometry"]["height_m"]
    tracks = {"idle": {}, "move": {}, "attack": {}, "hit": {}, "death": {}}
    for frame, phase in ((0, 0.0), (15, 1.0), (30, 0.0)):
        _key(tracks["idle"], "thorax", frame, rotation=(0.02 * phase, 0.0, 0.0))
        _key(tracks["idle"], "abdomen", frame, rotation=(-0.04 * phase, 0.0, 0.05 * phase))
        _key(tracks["idle"], "head", frame, rotation=(0.04 * phase, 0.0, 0.0))
        for index in range(4):
            for side, sign in ((".l", 1.0), (".r", -1.0)):
                _key(tracks["idle"], "leg_%d%s" % (index, side), frame, rotation=(0.0, 0.0, 0.06 * sign * phase))
        _key(tracks["idle"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, s in ((0, 0.0), (8, 1.0), (15, 0.0), (23, -1.0), (30, 0.0)):
        _key(tracks["move"], "root", frame, location=(0.0, 0.0, 0.0))
        _key(tracks["move"], "thorax", frame, rotation=(0.03, 0.0, 0.06 * s))
        _key(tracks["move"], "abdomen", frame, rotation=(0.0, 0.0, -0.10 * s))
        for index in range(4):
            phase = s if index % 2 == 0 else -s
            _key(tracks["move"], "leg_%d.l" % index, frame, rotation=(0.20 * phase, 0.0, 0.08 * phase))
            _key(tracks["move"], "leg_%d.r" % index, frame, rotation=(-0.20 * phase, 0.0, 0.08 * phase))
    for frame, amount in ((0, 0.0), (6, -0.35), (12, 0.42), (18, 0.15), (24, 0.0)):
        _key(tracks["attack"], "head", frame, rotation=(amount, 0.0, 0.0))
        _key(tracks["attack"], "thorax", frame, rotation=(amount * 0.4, 0.0, 0.0))
        _key(tracks["attack"], "abdomen", frame, rotation=(-amount * 0.3, 0.0, 0.0))
        _key(tracks["attack"], "mandible.l", frame, rotation=(0.0, 0.0, 0.55 * amount))
        _key(tracks["attack"], "mandible.r", frame, rotation=(0.0, 0.0, -0.55 * amount))
        for side, sign in ((".l", -1.0), (".r", 1.0)):
            _key(tracks["attack"], "leg_0" + side, frame, rotation=(-0.40 * abs(amount), 0.0, 0.12 * sign))
            _key(tracks["attack"], "leg_1" + side, frame, rotation=(-0.30 * abs(amount), 0.0, 0.10 * sign))
        _key(tracks["attack"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, amount in ((0, 0.0), (4, 1.0), (8, 0.4), (12, 0.0)):
        _key(tracks["hit"], "abdomen", frame, rotation=(0.0, 0.0, 0.18 * amount))
        _key(tracks["hit"], "head", frame, rotation=(-0.22 * amount, 0.0, 0.0))
        _key(tracks["hit"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, amount in ((0, 0.0), (8, 0.30), (18, 0.75), (30, 1.15)):
        _key(tracks["death"], "root", frame, rotation=(amount * 0.8, 0.0, amount * 0.45), location=(0.0, 0.0, 0.0))
        for index in range(4):
            for side, sign in ((".l", 1.0), (".r", -1.0)):
                _key(tracks["death"], "leg_%d%s" % (index, side), frame, rotation=(0.45 * amount, 0.0, 0.35 * sign * amount))
    return tracks


def _golem_tracks(spec):
    h = spec["geometry"]["height_m"]
    bob = 0.015 * h
    tracks = {"idle": {}, "move": {}, "attack": {}, "hit": {}, "death": {}}
    for frame, phase in ((0, 0.0), (15, 1.0), (30, 0.0)):
        _key(tracks["idle"], "chest", frame, rotation=(0.02 * phase, 0.0, 0.0))
        _key(tracks["idle"], "core", frame, rotation=(0.0, 0.5 * phase, 0.0))
        _key(tracks["idle"], "arm_upper.l", frame, rotation=(0.04 * phase, 0.0, 0.05 + 0.03 * phase))
        _key(tracks["idle"], "arm_upper.r", frame, rotation=(0.04 * phase, 0.0, -0.05 - 0.03 * phase))
        _key(tracks["idle"], "head", frame, rotation=(0.03 * phase, 0.0, 0.0))
        _key(tracks["idle"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, s in ((0, 0.0), (8, 1.0), (15, 0.0), (23, -1.0), (30, 0.0)):
        _key(tracks["move"], "leg_upper.l", frame, rotation=(-0.34 * s, 0.0, 0.0))
        _key(tracks["move"], "leg_upper.r", frame, rotation=(0.34 * s, 0.0, 0.0))
        _key(tracks["move"], "leg_lower.l", frame, rotation=(0.26 * max(0.0, s), 0.0, 0.0))
        _key(tracks["move"], "leg_lower.r", frame, rotation=(0.26 * max(0.0, -s), 0.0, 0.0))
        _key(tracks["move"], "chest", frame, rotation=(0.07, -0.10 * s, 0.03 * s))
        _key(tracks["move"], "arm_upper.l", frame, rotation=(0.32 * s, 0.0, 0.10))
        _key(tracks["move"], "arm_upper.r", frame, rotation=(-0.32 * s, 0.0, -0.10))
        _key(tracks["move"], "root", frame, location=(0.0, bob * abs(s), 0.0))
    for frame, amount in ((0, 0.0), (6, -1.0), (12, 1.0), (18, 0.45), (24, 0.0)):
        up = max(0.0, -amount)
        down = max(0.0, amount)
        _key(tracks["attack"], "chest", frame, rotation=(-0.25 * up + 0.42 * down, 0.0, 0.0))
        _key(tracks["attack"], "hips", frame, rotation=(-0.08 * up + 0.16 * down, 0.0, 0.0))
        for side, sign in ((".l", -1.0), (".r", 1.0)):
            _key(tracks["attack"], "arm_upper" + side, frame,
                 rotation=(-1.45 * up + 0.55 * down, 0.0, 0.10 * sign))
            _key(tracks["attack"], "arm_lower" + side, frame,
                 rotation=(-0.35 * up + 0.50 * down, 0.0, 0.0))
        _key(tracks["attack"], "core", frame, rotation=(0.0, 0.9 * up + 0.3 * down, 0.0))
        _key(tracks["attack"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, amount in ((0, 0.0), (4, 1.0), (8, 0.4), (12, 0.0)):
        _key(tracks["hit"], "chest", frame, rotation=(-0.18 * amount, 0.10 * amount, 0.0))
        _key(tracks["hit"], "head", frame, rotation=(-0.15 * amount, 0.0, 0.0))
        _key(tracks["hit"], "arm_upper.l", frame, rotation=(-0.12 * amount, 0.0, 0.15 * amount))
        _key(tracks["hit"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, amount, drop in ((0, 0.0, 0.0), (8, 0.28, -0.02 * h), (18, 0.80, -0.12 * h), (30, 1.30, -0.24 * h)):
        _key(tracks["death"], "root", frame, rotation=(amount, 0.0, 0.0), location=(0.0, drop, 0.0))
        _key(tracks["death"], "chest", frame, rotation=(-0.22 * amount, 0.0, 0.0))
        _key(tracks["death"], "arm_upper.l", frame, rotation=(-0.40 * amount, 0.0, 0.55 * amount))
        _key(tracks["death"], "arm_upper.r", frame, rotation=(-0.40 * amount, 0.0, -0.55 * amount))
        _key(tracks["death"], "head", frame, rotation=(0.30 * amount, 0.0, 0.0))
    return tracks


def _wraith_tracks(spec):
    h = spec["geometry"]["height_m"]
    bob = 0.045 * h
    tracks = {"idle": {}, "move": {}, "attack": {}, "hit": {}, "death": {}}
    for frame, phase in ((0, 0.0), (15, 1.0), (30, 0.0)):
        _key(tracks["idle"], "root", frame, location=(0.0, bob * phase, 0.0))
        _key(tracks["idle"], "body", frame, rotation=(0.03 * phase, 0.03 * phase, 0.0))
        _key(tracks["idle"], "cloak_1", frame, rotation=(0.05 + 0.08 * phase, 0.0, 0.06 * phase))
        _key(tracks["idle"], "cloak_2", frame, rotation=(0.04 + 0.12 * phase, 0.0, -0.08 * phase))
        _key(tracks["idle"], "arm.l", frame, rotation=(0.05 * phase, 0.0, 0.08 + 0.05 * phase))
        _key(tracks["idle"], "arm.r", frame, rotation=(0.05 * phase, 0.0, -0.08 - 0.05 * phase))
        _key(tracks["idle"], "tendril.l", frame, rotation=(0.10 * phase, 0.0, 0.08 * phase))
        _key(tracks["idle"], "tendril.r", frame, rotation=(0.10 * phase, 0.0, -0.08 * phase))
        _key(tracks["idle"], "halo", frame, rotation=(0.0, 0.4 * phase, 0.0))
    for frame, s in ((0, 0.0), (8, 1.0), (15, 0.0), (23, -1.0), (30, 0.0)):
        _key(tracks["move"], "root", frame, location=(0.0, bob * 0.6 * (1.0 + abs(s)), 0.0))
        _key(tracks["move"], "body", frame, rotation=(0.14, 0.0, 0.05 * s))
        _key(tracks["move"], "cloak_1", frame, rotation=(0.20 + 0.08 * s, 0.0, 0.10 * s))
        _key(tracks["move"], "cloak_2", frame, rotation=(0.22 + 0.10 * s, 0.0, -0.12 * s))
        _key(tracks["move"], "arm.l", frame, rotation=(-0.28, 0.0, 0.18 + 0.08 * s))
        _key(tracks["move"], "arm.r", frame, rotation=(-0.28, 0.0, -0.18 - 0.08 * s))
        _key(tracks["move"], "tendril.l", frame, rotation=(0.25 * s, 0.0, 0.10 * s))
        _key(tracks["move"], "tendril.r", frame, rotation=(-0.25 * s, 0.0, -0.10 * s))
    for frame, amount in ((0, 0.0), (6, -0.75), (12, 0.85), (18, 0.35), (24, 0.0)):
        _key(tracks["attack"], "body", frame, rotation=(-0.18 * max(0.0, -amount) + 0.30 * max(0.0, amount), 0.0, 0.0))
        _key(tracks["attack"], "arm.l", frame, rotation=(-0.95 * max(0.0, -amount) + 0.70 * max(0.0, amount), 0.0, 0.35))
        _key(tracks["attack"], "arm.r", frame, rotation=(-0.95 * max(0.0, -amount) + 0.70 * max(0.0, amount), 0.0, -0.35))
        _key(tracks["attack"], "hood", frame, rotation=(-0.12 * max(0.0, -amount) + 0.20 * max(0.0, amount), 0.0, 0.0))
        _key(tracks["attack"], "cloak_1", frame, rotation=(0.18 + 0.25 * abs(amount), 0.0, 0.0))
        _key(tracks["attack"], "cloak_2", frame, rotation=(0.12 + 0.30 * abs(amount), 0.0, 0.0))
        _key(tracks["attack"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, amount in ((0, 0.0), (4, 1.0), (8, 0.4), (12, 0.0)):
        _key(tracks["hit"], "body", frame, rotation=(-0.22 * amount, 0.0, 0.10 * amount))
        _key(tracks["hit"], "hood", frame, rotation=(-0.15 * amount, 0.0, 0.0))
        _key(tracks["hit"], "cloak_1", frame, rotation=(-0.20 * amount, 0.0, 0.0))
        _key(tracks["hit"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, amount in ((0, 0.0), (8, 0.25), (18, 0.72), (30, 1.25)):
        _key(tracks["death"], "root", frame, rotation=(amount, 0.0, 0.0), location=(0.0, -0.04 * h * amount, 0.0))
        _key(tracks["death"], "cloak_1", frame, rotation=(0.35 * amount, 0.0, 0.0))
        _key(tracks["death"], "cloak_2", frame, rotation=(0.45 * amount, 0.0, 0.0))
        _key(tracks["death"], "arm.l", frame, rotation=(-0.50 * amount, 0.0, 0.50 * amount))
        _key(tracks["death"], "arm.r", frame, rotation=(-0.50 * amount, 0.0, -0.50 * amount))
    return tracks


def _bird_tracks(spec):
    h = spec["geometry"]["height_m"]
    bob = 0.035 * h
    tracks = {"idle": {}, "move": {}, "attack": {}, "hit": {}, "death": {}}
    for frame, phase in ((0, 0.0), (15, 1.0), (30, 0.0)):
        _key(tracks["idle"], "root", frame, location=(0.0, 0.0, 0.0))
        _key(tracks["idle"], "body", frame, rotation=(0.02 * phase, 0.0, 0.0))
        _key(tracks["idle"], "neck", frame, rotation=(0.10 * phase, 0.0, 0.0))
        _key(tracks["idle"], "head", frame, rotation=(-0.12 * phase, 0.15 * phase, 0.0))
        _key(tracks["idle"], "beak", frame, rotation=(0.0, 0.0, 0.10 * phase))
        _key(tracks["idle"], "tail", frame, rotation=(0.0, 0.0, 0.10 * phase))
        _key(tracks["idle"], "wing_a.l", frame, rotation=(0.08 + 0.06 * phase, 0.0, 0.12))
        _key(tracks["idle"], "wing_a.r", frame, rotation=(0.08 + 0.06 * phase, 0.0, -0.12))
        _key(tracks["idle"], "wing_b.l", frame, rotation=(0.0, 0.0, 0.18 + 0.08 * phase))
        _key(tracks["idle"], "wing_b.r", frame, rotation=(0.0, 0.0, -0.18 - 0.08 * phase))
    for frame, s in ((0, 0.0), (8, 1.0), (15, 0.0), (23, -1.0), (30, 0.0)):
        _key(tracks["move"], "root", frame, location=(0.0, bob * (0.5 + 0.5 * s), 0.0))
        _key(tracks["move"], "body", frame, rotation=(0.10, 0.0, 0.04 * s))
        _key(tracks["move"], "neck", frame, rotation=(0.18, 0.0, 0.0))
        _key(tracks["move"], "tail", frame, rotation=(-0.10, 0.0, 0.0))
        for side, sign in ((".l", 1.0), (".r", -1.0)):
            _key(tracks["move"], "wing_a" + side, frame, rotation=(-0.25 - 0.20 * s * sign, 0.0, 0.30 * sign * s))
            _key(tracks["move"], "wing_b" + side, frame, rotation=(0.0, 0.0, sign * (0.35 + 0.35 * s)))
            _key(tracks["move"], "leg" + side, frame, rotation=(-0.20 * max(0.0, s * sign), 0.0, 0.0))
    for frame, amount in ((0, 0.0), (6, -0.8), (12, 0.9), (18, 0.35), (24, 0.0)):
        up = max(0.0, -amount)
        down = max(0.0, amount)
        _key(tracks["attack"], "body", frame, rotation=(-0.18 * up + 0.28 * down, 0.0, 0.0))
        _key(tracks["attack"], "neck", frame, rotation=(-0.30 * up + 0.45 * down, 0.0, 0.0))
        _key(tracks["attack"], "head", frame, rotation=(-0.25 * up + 0.30 * down, 0.0, 0.0))
        _key(tracks["attack"], "beak", frame, rotation=(0.0, 0.0, 0.30 * down))
        _key(tracks["attack"], "tail", frame, rotation=(0.35 * up + 0.20 * down, 0.0, 0.0))
        for side, sign in ((".l", 1.0), (".r", -1.0)):
            _key(tracks["attack"], "wing_a" + side, frame,
                 rotation=(-0.55 * up + 0.35 * down, 0.0, 0.65 * up + 0.10 * down))
            _key(tracks["attack"], "wing_b" + side, frame,
                 rotation=(0.0, 0.0, sign * (-0.30 * up + 0.65 * down)))
            _key(tracks["attack"], "leg" + side, frame, rotation=(-0.35 * up, 0.0, 0.0))
        _key(tracks["attack"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, amount in ((0, 0.0), (4, 1.0), (8, 0.4), (12, 0.0)):
        _key(tracks["hit"], "body", frame, rotation=(-0.18 * amount, 0.0, 0.10 * amount))
        _key(tracks["hit"], "neck", frame, rotation=(-0.20 * amount, 0.0, 0.0))
        _key(tracks["hit"], "head", frame, rotation=(-0.18 * amount, 0.0, 0.0))
        for side, sign in ((".l", 1.0), (".r", -1.0)):
            _key(tracks["hit"], "wing_a" + side, frame, rotation=(-0.20 * amount, 0.0, 0.35 * amount * sign))
        _key(tracks["hit"], "root", frame, location=(0.0, 0.0, 0.0))
    for frame, amount in ((0, 0.0), (8, 0.30), (18, 0.80), (30, 1.32)):
        _key(tracks["death"], "root", frame, rotation=(amount, 0.0, amount * 0.20), location=(0.0, 0.0, 0.0))
        _key(tracks["death"], "neck", frame, rotation=(0.25 * amount, 0.0, 0.0))
        for side, sign in ((".l", 1.0), (".r", -1.0)):
            _key(tracks["death"], "wing_a" + side, frame, rotation=(-0.45 * amount, 0.0, 0.55 * amount * sign))
            _key(tracks["death"], "wing_b" + side, frame, rotation=(0.0, 0.0, sign * 0.60 * amount))
            _key(tracks["death"], "leg" + side, frame, rotation=(-0.30 * amount, 0.0, 0.0))
    return tracks


TRACK_BUILDERS = {
    "humanoid": _humanoid_tracks,
    "toad": _toad_tracks,
    "arachnid": _arachnid_tracks,
    "golem": _golem_tracks,
    "wraith": _wraith_tracks,
    "bird": _bird_tracks,
}
SKELETON_BUILDERS = {
    "humanoid": humanoid_skeleton,
    "toad": toad_skeleton,
    "arachnid": arachnid_skeleton,
    "golem": golem_skeleton,
    "wraith": wraith_skeleton,
    "bird": bird_skeleton,
}
MESH_BUILDERS = {
    "humanoid": build_humanoid,
    "toad": build_toad,
    "arachnid": build_arachnid,
    "golem": build_golem,
    "wraith": build_wraith,
    "bird": build_bird,
}
REQUIRED_PALETTE = {
    "base", "base_dark", "base_light", "armor", "armor_dark", "armor_light", "trim",
    "cloth", "cloth_dark", "bone", "bone_light", "glow", "eye", "deep", "wood",
    "leather", "blade", "blade_light",
}


def validate_spec(spec):
    if spec["category"] not in ("monster", "character"):
        raise SystemExit("continent creature must be a monster or character")
    if spec["origin"] != "feet_between":
        raise SystemExit("continent creature must use feet_between origin")
    archetype = spec.get("archetype")
    if archetype not in ARCHETYPES:
        raise SystemExit(f"archetype must be one of {sorted(ARCHETYPES)}")
    height = spec["geometry"].get("height_m")
    if not isinstance(height, (int, float)) or not 0.4 <= height <= 6.0:
        raise SystemExit("geometry.height_m must stay within 0.4-6.0 m")
    bulk = spec["geometry"].get("bulk", 1.0)
    if not isinstance(bulk, (int, float)) or not 0.4 <= bulk <= 2.5:
        raise SystemExit("geometry.bulk must stay within 0.4-2.5")
    materials = spec.get("materials")
    if not isinstance(materials, list) or not 1 <= len(materials) <= 2 or len(set(materials)) != len(materials):
        raise SystemExit("continent creature declares one or two unique materials")
    if not REQUIRED_PALETTE <= set(spec["palette"]):
        raise SystemExit("creature palette is missing required colours")
    actions = spec.get("animations")
    if not isinstance(actions, dict) or set(actions) != set(ACTIONS):
        raise SystemExit(f"creature actions must be {sorted(ACTIONS)}")
    for name, (frames, loop, _) in ACTIONS.items():
        declared = actions[name]
        if declared.get("frames") != frames or bool(declared.get("loop")) is not loop:
            raise SystemExit(f"action {name} must use {frames} frames and loop={loop}")
    sockets = spec.get("sockets", [])
    if not isinstance(sockets, list) or sockets:
        raise SystemExit("continent creatures do not export sockets")
    budget = spec.get("budget", {})
    for key in ("triangles", "materials", "bones", "bytes", "texture_max_px", "lod1_max_ratio"):
        if budget.get(key, 0) <= 0:
            raise SystemExit(f"budget.{key} must be positive")
    lod = spec.get("lod", {})
    if not isinstance(lod, dict) or not 0.1 <= lod.get("decimate_ratio", 0) < 0.94:
        raise SystemExit("lod.decimate_ratio must stay between 0.1 and 0.94")
    return archetype, materials


def main():
    spec, spec_sha256, glb_path, manifest_path, textures_dir = kit.prepare_cli("continent_creature")
    archetype, material_names = validate_spec(spec)
    materials, texture_records = kit.load_material_textures(spec, textures_dir)
    if set(materials) != set(material_names):
        raise SystemExit(f"creature materials must match {sorted(material_names)}")
    for record in texture_records:
        if max(record["width"], record["height"]) > spec["budget"]["texture_max_px"]:
            raise SystemExit(f"{record['name']}: texture exceeds budget texture_max_px")

    slug = Path(spec["_source_rel"]).stem
    mesh_name = "SM_" + "".join(part.capitalize() for part in slug.split("_"))
    kit.fresh_scene()
    bones = SKELETON_BUILDERS[archetype](spec)
    if len(bones) > spec["budget"]["bones"]:
        raise ValueError(f"skeleton has {len(bones)} bones, budget is {spec['budget']['bones']}")
    out = CreatureBuilder(spec)
    boss = spec.get("purpose") == "first_continent_dungeon_boss"
    if boss:
        import embermoon_bosses
        bones = embermoon_bosses.sculpt(slug, spec, out, bones)
    else:
        MESH_BUILDERS[archetype](spec, out)
    armature = kit.create_armature("Armature", bones)
    builder = out.builder
    if not builder.vertices:
        raise ValueError("creature builder produced no geometry")
    low = min(vertex[2] for vertex in builder.vertices)
    high = max(vertex[2] for vertex in builder.vertices)
    if high - low <= 1e-6:
        raise ValueError("creature geometry has no height")
    scale = spec["geometry"]["height_m"] / (high - low)
    builder.vertices = [((vx) * scale, (vy) * scale, max(0.0, (vz - low) * scale))
                        for vx, vy, vz in builder.vertices]
    obj = kit.build_mesh_object(builder, mesh_name, mesh_name, materials)
    bone_names = [bone[0] for bone in bones]
    lod_spec = spec["lod"]
    lod1 = kit.duplicate_lod_object(obj, f"{mesh_name}_LOD1", lod_spec["decimate_ratio"])
    kit.bind_mesh_to_armature(obj, armature, bone_names)
    kit.bind_mesh_to_armature(lod1, armature, bone_names)
    bpy.context.view_layer.update()
    extents = kit.blender_extents(obj)
    if abs(extents["z"][0]) > 0.01:
        raise ValueError(f"creature must stand on z=0, got {extents['z'][0]}")
    height = extents["z"][1] - extents["z"][0]
    if abs(height - spec["geometry"]["height_m"]) > 0.05:
        raise ValueError(f"creature height {height:.3f} m is not close to the authored {spec['geometry']['height_m']} m")

    action_tracks = TRACK_BUILDERS[archetype](spec)
    if boss:
        embermoon_bosses.choreograph(slug, armature, action_tracks)
    created_actions = []
    for action_name in sorted(ACTIONS):
        tracks = action_tracks.get(action_name, {})
        created_actions.append(kit.create_action(armature, action_name, tracks))

    metrics = kit.validate_mesh(obj, spec["budget"], weight_records=builder.weights, bone_names=bone_names)
    lod1_metrics = kit.validate_mesh(lod1, spec["budget"])
    kit.validate_object_weights(lod1, bone_names)
    bounds = kit.godot_bounds(obj)
    lod1_bounds = kit.godot_bounds(lod1)
    lod1_ratio = round(lod1_metrics["triangles"] / metrics["triangles"], 4)
    if lod1_ratio > spec["budget"]["lod1_max_ratio"]:
        raise ValueError(f"LOD1 ratio {lod1_ratio} exceeds budget {spec['budget']['lod1_max_ratio']}")
    metrics = {
        **metrics,
        "bones": len(armature.data.bones),
        "bone_names": sorted(bone[0] for bone in bones),
        "sockets": [],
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
                         "production/generators/continent_creature.py", metrics, bounds,
                         spec["budget"], export, textures=texture_records, lods=lods)


if __name__ == "__main__":
    main()
