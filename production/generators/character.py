"""Build the formal Waywatcher warrior rigs (male/female) for Mini Legend.

Pipeline:
  * Quaternius Universal Base Characters (Standard, CC0-1.0) supply the
    realistic 65-bone humanoid body and UVs. Universal Animation Library
    (Standard, CC0-1.0) supplies gait / idle / hit / death / interact cycles.
  * Mini Legend original work: dark-fantasy plate, layered spiked pauldrons,
    horned / valkyrie helms, knee-length cape, tabard, tassets, bracers,
    greaves and gauntlets, all procedurally built around the actual rest
    joints of each body. Textures, vertex colours and four shared materials
    are authored here.
  * The animation set covers locomotion, a bladed combat stance, a three-hit
    downward cleave combo, ten active skill clips, hit reactions, death and
    revival. Every combat clip is authored at 30 fps with the contact pose
    placed on the exact authoritative impact tick (impact_ticks * 50 ms), so
    the visible hit, blade trail peak, hit-stop and damage event coincide.

Run:
  blender --background --factory-startup --python-exit-code 1 \
    --python production/generators/character.py -- \
    production/art/assets/waywatcher.json <out.glb> <manifest.json> <textures_dir>
"""

import hashlib
import json
import math
import shutil
import struct
import sys
import tempfile
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Quaternion, Vector

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(REPO / "tools" / "asset_pipeline"))

import asset_toolkit as kit  # noqa: E402

IDENT = Quaternion((1.0, 0.0, 0.0, 0.0))
MATERIALS = ("WaywatcherBody", "WaywatcherMetal", "WaywatcherEmber")
# Cloth/leather share the body cloth material so a hero costs three materials.
MATERIAL_ALIASES = {"WaywatcherSoft": "WaywatcherBody"}

# Source clip -> (UAL action, target frames, loop). The frame counts are the
# canonical durations consumed by combat_stage.gd (30 fps clips).
UAL_CLIPS = {
    "idle": ("Idle_Loop", 75, True),
    "move": ("Jog_Fwd_Loop", 24, True),
    "run": ("Sprint_Loop", 18, True),
    "death": ("Death01", 72, False),
    "interact": ("Interact", 60, False),
}

# Canonical clip frame counts / loop flags. Stage animation lengths are derived
# from these, and server cast_ticks * 0.05 s must equal frames / 30.
ACTION_SPECS = {
    "idle": (75, True),
    "combat_idle": (30, True),
    "move": (24, True),
    "run": (18, True),
    "turn": (12, False),
    "attack": (27, False),
    "attack_combo_a": (27, False),
    "attack_combo_b": (27, False),
    "attack_combo_c": (27, False),
    "hit": (12, False),
    "knockback": (14, False),
    "stun": (18, False),
    "death": (72, False),
    "revive": (30, False),
    "interact": (60, False),
    "skill_flame_wheel": (33, False),
    "skill_moon_cleave": (24, False),
    "skill_iron_vow": (15, False),
    "skill_battle_trance": (15, False),
    "skill_half_moon": (27, False),
    "skill_pierce_thrust": (21, False),
    "skill_fire_sword": (21, False),
    "skill_wild_charge": (21, False),
    "skill_sky_cleave": (39, False),
    "skill_sun_chase": (42, False),
}

CLOTH_BONES = ("cape_01", "cape_02", "cape_03", "tabard_01", "tabard_02",
               "tasset_l", "tasset_r", "plume_01", "plume_02")
SOCKET_BONES = ("weapon_r", "weapon_l", "back")


def clamp(value, low=0.0, high=1.0):
    return max(low, min(high, value))


def blend(first, second, t):
    t = clamp(t)
    weights = {}
    if first and 1.0 - t > 1e-6:
        weights[first] = 1.0 - t
    if second and t > 1e-6:
        weights[second] = t
    if len(weights) == 1:
        return {next(iter(weights)): 1.0}
    return weights


# ---------------------------------------------------------------------------
# Spec validation and external sources
# ---------------------------------------------------------------------------

def validate_spec(spec):
    if spec.get("generator") != "character":
        raise ValueError("spec generator must be character")
    if spec.get("category") != "character" or spec.get("origin") != "feet_between":
        raise ValueError("character spec must target category character and feet_between origin")
    variant = spec.get("rig_variant")
    if variant not in ("male", "female"):
        raise ValueError(f"rig_variant must be male or female, got {variant!r}")
    required_palette = {
        "deep", "cloth_dark", "trouser", "sole", "steel_dark", "steel", "steel_light",
        "steel_edge", "brass_dark", "brass", "brass_light", "crimson_dark", "crimson",
        "ivory", "leather_dark", "leather", "leather_light", "skin", "ember", "ember_hot",
    }
    missing = sorted(required_palette - set(spec.get("palette", {})))
    if missing:
        raise ValueError(f"palette is missing required colours {missing}")
    for key, value in spec.get("palette", {}).items():
        if not isinstance(value, str) or len(value) != 6:
            raise ValueError(f"palette.{key} must be a 6-digit hex colour")
        int(value, 16)
    geometry = spec.get("geometry", {})
    if not isinstance(geometry.get("height_m"), (int, float)) or not 1.5 <= geometry["height_m"] <= 2.1:
        raise ValueError("geometry.height_m must stay within the 1.5-2.1 m envelope")
    silhouette = spec.get("silhouette", {})
    for key in ("torso_mul", "waist_mul", "hip_mul", "shoulder_mul", "pauldron_mul", "cape_mul",
                "cape_length_mul"):
        value = silhouette.get(key, 1.0)
        if not isinstance(value, (int, float)) or not 0.65 <= value <= 1.4:
            raise ValueError(f"silhouette.{key} must stay within 0.65-1.4")
    if silhouette.get("helm_style") not in ("horned_knight", "valkyrie"):
        raise ValueError("silhouette.helm_style must be horned_knight or valkyrie")
    if silhouette["helm_style"] == "valkyrie" and variant != "female":
        raise ValueError("valkyrie helm is reserved for the female rig")
    declared = spec.get("animations", {})
    if set(declared) != set(ACTION_SPECS):
        raise ValueError(f"character actions must be exactly {sorted(ACTION_SPECS)}")
    for name, (frames, loop) in ACTION_SPECS.items():
        entry = declared[name]
        if entry.get("frames") != frames or bool(entry.get("loop")) is not loop:
            raise ValueError(f"action {name} must use {frames} frames and loop={loop}")
    reference = spec.get("attack_reference", {})
    if (reference.get("frames"), reference.get("frame_time_ms"), reference.get("impact_frame"),
            reference.get("total_ms")) != (6, 85, 3, 510):
        raise ValueError("attack_reference must record the Mir2 ActHit 6x85 ms / impact frame 3 timing")
    if reference.get("client_impact_ticks") != 4 or reference.get("client_tick_ms") != 50:
        raise ValueError("client impact timing must stay 4 ticks x 50 ms")
    if not 0 <= reference["client_impact_ticks"] * reference["client_tick_ms"] <= frames * 1000.0 / 30.0:
        raise ValueError("client impact tick falls outside the attack clip")
    budget = spec.get("budget", {})
    for key in ("triangles", "materials", "bones", "bytes", "texture_max_px"):
        if not isinstance(budget.get(key), int) or budget[key] <= 0:
            raise ValueError(f"budget.{key} must be a positive integer")
    ratio = budget.get("lod1_max_ratio", 0.0)
    if not 0.0 < ratio < 1.0:
        raise ValueError("budget.lod1_max_ratio must be between 0 and 1")
    if not 0.1 <= spec.get("lod", {}).get("decimate_ratio", 0.0) < 0.95:
        raise ValueError("lod.decimate_ratio must stay within 0.1-0.95")
    if set(spec.get("sockets", [])) != set(SOCKET_BONES):
        raise ValueError(f"sockets must be {list(SOCKET_BONES)}")


def verify_external_sources(spec):
    root = REPO / spec["source"]["external_root"]
    snapshot_path = REPO / spec["source"]["manifest"]
    if not snapshot_path.is_file():
        raise ValueError(f"external source manifest missing: {snapshot_path}")
    snapshot = json.loads(snapshot_path.read_text(encoding="utf-8"))
    files = snapshot.get("files")
    if not isinstance(files, dict) or not files:
        raise ValueError("external source manifest has no file hashes")
    for rel, record in sorted(files.items()):
        path = root / rel
        if not path.is_file():
            raise ValueError(f"external source missing: {rel}")
        payload = path.read_bytes()
        if len(payload) != record["bytes"] or hashlib.sha256(payload).hexdigest() != record["sha256"]:
            raise ValueError(f"external source hash mismatch: {rel}")
    for key in ("base_gltf", "base_bin", "animations"):
        path = root / spec["source"][key]
        if not path.is_file():
            raise ValueError(f"external source {key} missing: {path}")
    licenses = [path for path in sorted(root.glob("LICENSE*.txt"))]
    if not licenses or not all("CC0" in path.read_text(encoding="utf-8", errors="replace") for path in licenses):
        raise ValueError("external Quaternius sources must carry a CC0 license record")
    return root


# ---------------------------------------------------------------------------
# Base character import (Quaternius Universal Base Characters, CC0-1.0)
# ---------------------------------------------------------------------------

def prepare_base_import(spec, source_root, temp_dir):
    temp_dir.mkdir(parents=True, exist_ok=True)
    base_gltf = source_root / spec["source"]["base_gltf"]
    base_bin = source_root / spec["source"]["base_bin"]
    tex_dir = base_gltf.parent.parent / "tex1k"
    gltf = json.loads(base_gltf.read_text(encoding="utf-8"))
    bin_name = base_bin.name
    shutil.copy(base_bin, temp_dir / bin_name)
    for buffer in gltf.get("buffers", []):
        buffer["uri"] = bin_name
    copied = set()
    for image in gltf.get("images", []):
        uri = image.get("uri", "")
        name = Path(uri).name
        src = tex_dir / name
        if not src.is_file():
            src = tex_dir / "T_Eye_Brown.png"
            name = "T_Eye_Brown.png"
        if name not in copied:
            shutil.copy(src, temp_dir / name)
            copied.add(name)
        image["uri"] = name
    patched = temp_dir / "base.gltf"
    patched.write_text(json.dumps(gltf), encoding="utf-8")
    return patched


def import_base_character(scene, spec, source_root, temp_dir):
    patched = prepare_base_import(spec, source_root, temp_dir)
    result = bpy.ops.import_scene.gltf(filepath=str(patched))
    if result != {"FINISHED"}:
        raise RuntimeError("base character import failed")
    rigs = [obj for obj in scene.objects if obj.type == "ARMATURE"]
    if len(rigs) != 1:
        raise ValueError(f"expected one base armature, got {len(rigs)}")
    rig = rigs[0]
    rig.name = "Armature"
    rig.data.name = "Armature"
    variant_name = "Female" if spec["rig_variant"] == "female" else "Male"
    body_material = f"MI_Superhero_{variant_name}"
    body = None
    for obj in list(scene.objects):
        if obj.type != "MESH":
            continue
        materials = {material.name for material in obj.data.materials if material is not None}
        if body_material in materials:
            body = obj
        else:
            # Eyebrows, separate eyes and Blender's display-only Icosphere helper
            # are discarded: the helm carries glowing ember eyes and every
            # visible body region uses the body material.
            bpy.data.objects.remove(obj, do_unlink=True)
    if body is None:
        raise ValueError(f"base body mesh with material {body_material} is missing")
    body.name = "BaseBody"
    body.data.name = "BaseBody"
    for material in list(bpy.data.materials):
        if material.name.startswith("MI_"):
            bpy.data.materials.remove(material)
    return rig, body


def add_extra_bones(rig, spec):
    """Add weapon sockets and secondary cloth/plume bones to the UE-style rig."""
    bones = rig.data.bones
    for name in SOCKET_BONES:
        if name in bones:
            raise ValueError(f"socket bone {name} already exists in base rig")
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    try:
        edit = rig.data.edit_bones
        rest = {bone.name: (bone.head_local.copy(), bone.tail_local.copy()) for bone in bones}

        def add_bone(name, head, tail, parent, deform=False):
            if parent not in edit:
                raise ValueError(f"extra bone {name} parent {parent} is missing")
            bone = edit.new(name)
            bone.head = Vector(head)
            bone.tail = Vector(tail)
            bone.parent = edit[parent]
            bone.use_connect = False
            bone.use_deform = deform
            return bone

        def socket_head(side):
            tail = rest["hand_" + side][1]
            sign = -1.0 if side == "r" else 1.0
            return tail + Vector((0.028 * sign, -0.016, -0.022))

        for side in ("r", "l"):
            head = socket_head(side)
            add_bone("weapon_" + side, head, head + Vector((0.0, 0.0, 0.34)), "hand_" + side)
        # `back` is a character-space harness socket, oriented straight up.
        add_bone("back", (0.0, 0.205, 1.360), (0.0, 0.205, 1.640), "spine_03")

        sil = spec.get("silhouette", {})
        spine_z = rest["spine_03"][0].z
        pelvis_z = rest["pelvis"][0].z
        head_tip = rest["Head"][1].z
        cape_top = rest["spine_03"][1].z - 0.045
        cape_len = 1.08 * float(sil.get("cape_length_mul", 1.0))
        seg = cape_len / 3.0
        cape_x = 0.0
        y0 = 0.155
        prev = "spine_03"
        for index in range(3):
            top = cape_top - seg * index
            bottom = cape_top - seg * (index + 1)
            name = f"cape_0{index + 1}"
            add_bone(name, (cape_x, y0 + 0.03 * index, top),
                     (cape_x, y0 + 0.03 * (index + 1), bottom), prev, deform=True)
            prev = name
        tab_top = pelvis_z + 0.005
        add_bone("tabard_01", (0.0, -0.155, tab_top), (0.0, -0.195, tab_top - 0.24), "pelvis", deform=True)
        add_bone("tabard_02", (0.0, -0.195, tab_top - 0.24), (0.0, -0.215, tab_top - 0.50),
                 "tabard_01", deform=True)
        for key, sign in (("l", 1.0), ("r", -1.0)):
            add_bone("tasset_" + key, (0.195 * sign, 0.005, pelvis_z - 0.005),
                     (0.245 * sign, 0.005, pelvis_z - 0.31), "pelvis", deform=True)
        plume_top = head_tip + 0.25
        add_bone("plume_01", (0.0, 0.035, plume_top), (0.0, 0.145, plume_top - 0.055),
                 "Head", deform=True)
        add_bone("plume_02", (0.0, 0.145, plume_top - 0.055), (0.0, 0.255, plume_top - 0.150),
                 "plume_01", deform=True)
    finally:
        bpy.ops.object.mode_set(mode="OBJECT")
        rig.select_set(False)


# ---------------------------------------------------------------------------
# Skin weights
# ---------------------------------------------------------------------------

def make_torso_weights(z0=0.98, z1=1.40):
    """Blend pelvis -> spine_01 -> spine_02 -> spine_03 along the cuirass."""
    span = z1 - z0

    def weights(v):
        t = clamp((v.z - z0) / span)
        if t <= 0.16:
            return blend("pelvis", "spine_01", t / 0.16)
        if t <= 0.42:
            return blend("spine_01", "spine_02", (t - 0.16) / 0.26)
        if t <= 0.68:
            return blend("spine_02", "spine_03", (t - 0.42) / 0.26)
        return {"spine_03": 1.0}
    return weights


def make_leg_weights(side, knee_z, hip_z, ankle_z):
    def weights(v):
        if v.z <= knee_z - 0.06:
            return {"calf_" + side: 1.0}
        if v.z < knee_z + 0.05:
            return blend("calf_" + side, "thigh_" + side, (v.z - (knee_z - 0.06)) / 0.11)
        if v.z <= hip_z - 0.06:
            return {"thigh_" + side: 1.0}
        return blend("thigh_" + side, "pelvis", clamp((v.z - (hip_z - 0.06)) / 0.14))
    return weights


def make_tasset_weights(side, pelvis_z):
    def weights(v):
        t = clamp((pelvis_z + 0.01 - v.z) / 0.36)
        return blend("pelvis", "tasset_" + side, t * 0.78)
    return weights


def make_cape_weights(top_z, seg_len):
    def weights(v):
        depth = top_z - v.z
        if depth <= 0.02:
            return {"spine_03": 1.0}
        if depth < seg_len * 0.7:
            return blend("spine_03", "cape_01", depth / (seg_len * 0.7))
        if depth < seg_len * 1.5:
            return blend("cape_01", "cape_02", (depth - seg_len * 0.9) / seg_len)
        if depth < seg_len * 2.4:
            return blend("cape_02", "cape_03", (depth - seg_len * 1.6) / seg_len)
        return {"cape_03": 1.0}
    return weights


def make_tabard_weights(pelvis_z):
    def weights(v):
        depth = pelvis_z - v.z
        if depth <= 0.03:
            return {"pelvis": 1.0}
        if depth < 0.24:
            return blend("pelvis", "tabard_01", (depth - 0.03) / 0.21)
        if depth < 0.44:
            return blend("tabard_01", "tabard_02", (depth - 0.24) / 0.20)
        return {"tabard_02": 1.0}
    return weights


def make_plume_weights(attached_z, seg_len=0.11):
    def weights(v):
        depth = v.y
        if depth <= 0.08:
            return {"Head": 1.0}
        if depth < 0.16:
            return blend("Head", "plume_01", (depth - 0.08) / 0.08)
        if depth < 0.26:
            return blend("plume_01", "plume_02", (depth - 0.16) / 0.10)
        return {"plume_02": 1.0}
    return weights


# ---------------------------------------------------------------------------
# Original armor, cloth and silhouette builder
# ---------------------------------------------------------------------------

def build_armor(builder, rig, spec):
    palette = spec["palette"]
    sil = spec.get("silhouette", {})
    variant = spec["rig_variant"]
    rest = {bone.name: (bone.head_local.copy(), bone.tail_local.copy()) for bone in rig.data.bones}

    torso_mul = float(sil.get("torso_mul", 1.0))
    waist_mul = float(sil.get("waist_mul", 1.0))
    hip_mul = float(sil.get("hip_mul", 1.0))
    shoulder_mul = float(sil.get("shoulder_mul", 1.0))
    pauldron_mul = float(sil.get("pauldron_mul", 1.0))
    cape_mul = float(sil.get("cape_mul", 1.0))
    cape_len_mul = float(sil.get("cape_length_mul", 1.0))
    helm_style = sil.get("helm_style", "horned_knight")
    female = variant == "female"

    sh_z = rest["upperarm_r"][0].z
    sh_x = abs(rest["upperarm_r"][0].x)
    elbow_x = abs(rest["lowerarm_r"][0].x)
    wrist_x = abs(rest["hand_r"][0].x)
    hand_tip_x = abs(rest["hand_r"][1].x)
    arm_y = rest["upperarm_r"][0].y + 0.004
    hip_x = abs(rest["thigh_r"][0].x)
    hip_y = rest["thigh_r"][0].y
    hip_z = rest["thigh_r"][0].z
    knee_z = rest["calf_r"][0].z
    knee_y = rest["calf_r"][0].y
    ankle_z = rest["foot_r"][0].z
    ankle_y = rest["foot_r"][0].y
    pelvis_z = rest["pelvis"][0].z
    chest_z = sh_z + 0.012
    top_z = sh_z + 0.055
    waist_z = pelvis_z + 0.142
    bottom_z = pelvis_z + 0.056
    neck_z = rest["neck_01"][0].z
    head_base_z = rest["Head"][0].z
    head_top_z = rest["Head"][1].z

    chest_w = 0.236 * torso_mul
    chest_d = 0.158 * torso_mul
    waist_w = 0.170 * waist_mul
    waist_d = 0.126 * waist_mul
    hip_w = 0.194 * hip_mul
    hip_d = 0.144 * hip_mul
    cape_top_z = rest["spine_03"][1].z - 0.045
    plate_top = top_z

    def grad(key_low, key_high, low, high):
        # MeshBuilder treats 3-tuples as sRGB and converts to linear itself.
        low_hex, high_hex = palette[key_low], palette[key_high]
        low_rgb = [int(low_hex[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
        high_rgb = [int(high_hex[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]

        def fn(v):
            t = clamp((v.z - low) / max(1e-5, high - low))
            return list(low_rgb[i] + (high_rgb[i] - low_rgb[i]) * t for i in range(3))
        return fn

    def metal(v):
        if v.y < -0.070:
            return "steel_light"
        if v.y > 0.110:
            return "steel_dark"
        return "steel"

    def metal_top(v):
        if v.z > chest_z + 0.03:
            return "steel_light"
        return metal(v)

    def add(verts, faces, material, color, weights, smooth=False, context="part"):
        material = MATERIAL_ALIASES.get(material, material)
        builder.add(verts, faces, material, color, weights, smooth=smooth, context=context)

    def loft(rings, material, color, weights, sides=12, phase=0.0, smooth=True, context="loft"):
        verts, faces = kit.loft_geometry(rings, sides, phase, smooth=smooth)
        add(verts, faces, material, color, weights, smooth=smooth, context=context)

    def taper(points, radii, material, color, weights, sides=8, smooth=True, context="taper"):
        verts, faces = kit.taper_geometry(points, radii, sides)
        add(verts, faces, material, color, weights, smooth=smooth, context=context)

    def sheet(rows, thickness, axis, material, color, weights, smooth=False, context="sheet"):
        verts, faces = kit.sheet_geometry(rows, thickness, axis=axis)
        add(verts, faces, material, color, weights, smooth=smooth, context=context)

    def octa(center, half_w, half_h, half_d, material, color, weights, context="gem"):
        verts, faces = kit.octahedron_geometry(center, half_w, half_h, half_d)
        add(verts, faces, material, color, weights, context=context)

    torso_w = make_torso_weights(bottom_z - 0.03, top_z + 0.02)
    tabard_w = make_tabard_weights(pelvis_z)
    cape_w = make_cape_weights(cape_top_z, 1.08 * cape_len_mul / 3.0)
    plume_w = make_plume_weights(head_top_z)

    # --- under-tunic and cuirass ------------------------------------------
    loft([
        (0.0, 0.012, bottom_z - 0.03, waist_w * 0.96, waist_d * 0.95),
        (0.0, 0.010, waist_z, waist_w * 0.98, waist_d * 0.97),
        (0.0, 0.010, chest_z - 0.07, chest_w * 0.92, chest_d * 0.92),
        (0.0, 0.012, top_z - 0.02, chest_w * 0.72, chest_d * 0.78),
    ], "WaywatcherSoft", "cloth_dark", torso_w, sides=14, smooth=True, context="under tunic")

    cuirass_rings = [
        (0.0, 0.006, bottom_z, waist_w * 1.03, waist_d * 1.04),
        (0.0, 0.006, waist_z - 0.015, waist_w, waist_d),
        (0.0, 0.004, waist_z + 0.075, (waist_w + chest_w) * 0.5 * 1.01, (waist_d + chest_d) * 0.5),
        (0.0, 0.004, chest_z - 0.075, chest_w * 0.965, chest_d * 0.985),
        (0.0, 0.006, chest_z - 0.020, chest_w, chest_d),
        (0.0, 0.008, chest_z + 0.032, chest_w * 0.91, chest_d * 0.90),
        (0.0, 0.010, top_z - 0.024, chest_w * 0.64, chest_d * 0.76),
        (0.0, 0.012, top_z, chest_w * 0.42, chest_d * 0.62),
    ]
    loft(cuirass_rings, "WaywatcherMetal", metal_top, torso_w, sides=16, smooth=True,
         context="cuirass")
    # Raised armour edge around the top rim and a brass collar trim.
    loft([
        (0.0, 0.010, top_z - 0.020, chest_w * 0.66, chest_d * 0.78),
        (0.0, 0.010, top_z - 0.006, chest_w * 0.67, chest_d * 0.79),
        (0.0, 0.011, top_z - 0.001, chest_w * 0.60, chest_d * 0.74),
    ], "WaywatcherMetal", "steel_light", torso_w, sides=16, smooth=False, context="cuirass rim")
    # Waist / rib gold trim bands.
    for z, rx, ry, h in ((waist_z - 0.010, waist_w * 1.015, waist_d * 1.025, 0.026),
                         (chest_z - 0.108, chest_w * 0.948, chest_d * 0.972, 0.024)):
        loft([
            (0.0, 0.004, z - h * 0.5, rx, ry),
            (0.0, 0.004, z, rx + 0.006, ry + 0.006),
            (0.0, 0.004, z + h * 0.5, rx, ry),
        ], "WaywatcherMetal", "brass", torso_w, sides=16, smooth=True, context="cuirass trim")

    # Sternum keel, curved brass ribs, chest crest and ember core.
    keel_z = [bottom_z + 0.025, waist_z + 0.01, chest_z - 0.115, chest_z - 0.035, top_z - 0.035]
    keel_y = [-(waist_d * 1.04 + 0.010), -(waist_d + 0.009),
              -(chest_d * 0.985 + 0.012), -(chest_d + 0.011), -(chest_d * 0.66 + 0.016)]
    taper([(0.0, keel_y[i], keel_z[i]) for i in range(len(keel_z))],
          [0.013, 0.019, 0.026, 0.024, 0.012], "WaywatcherMetal", "steel_light", torso_w,
          sides=6, smooth=True, context="sternum keel")
    for sign in (-1.0, 1.0):
        rib = [
            (sign * 0.012, -(chest_d * 0.95 + 0.006), chest_z - 0.125),
            (sign * 0.085, -(chest_d * 0.78 + 0.008), chest_z - 0.070),
            (sign * 0.150, -(chest_d * 0.56 + 0.006), chest_z - 0.020),
            (sign * 0.175, -(chest_d * 0.38 + 0.004), chest_z + 0.020),
        ]
        taper(rib, [0.014, 0.016, 0.012, 0.006], "WaywatcherMetal", "brass", torso_w,
              sides=5, smooth=True, context="cuirass rib")
        # Ember rune slits lower on the plate.
        rune = [
            (sign * 0.060, -(waist_d + 0.012), waist_z + 0.080),
            (sign * 0.050, -(chest_d * 0.80 + 0.008), chest_z - 0.145),
        ]
        taper(rune, [0.008, 0.004], "WaywatcherEmber", "ember", torso_w, sides=4,
              smooth=False, context="chest rune")

    crest_z = chest_z - 0.055
    crest_y = -(chest_d + 0.006)
    if female:
        crest_z -= 0.012
    octa((0.0, crest_y - 0.010, crest_z), 0.058 if not female else 0.050, 0.078, 0.020,
         "WaywatcherMetal", "brass", {"spine_03": 1.0}, context="chest crest")
    octa((0.0, crest_y - 0.026, crest_z), 0.026, 0.039, 0.014,
         "WaywatcherEmber", "ember_hot", {"spine_03": 1.0}, context="chest ember")
    if female:
        # Shaped V-shaped breastplate flutes, narrower and lifted.
        for sign in (-1.0, 1.0):
            flare = [
                (sign * 0.030, -(chest_d + 0.004), crest_z - 0.020),
                (sign * 0.120, -(chest_d * 0.74 + 0.006), crest_z + 0.030),
                (sign * 0.180, -(chest_d * 0.46 + 0.004), crest_z + 0.060),
            ]
            taper(flare, [0.016, 0.020, 0.008], "WaywatcherMetal", "steel_light", torso_w,
                  sides=5, smooth=True, context="breastplate flute")

    # Overlapping abdominal lames.
    lame_levels = [
        (bottom_z - 0.010, bottom_z + 0.038, waist_w * 1.075, waist_d * 1.095),
        (bottom_z + 0.028, bottom_z + 0.078, waist_w * 1.045, waist_d * 1.065),
        (bottom_z + 0.070, bottom_z + 0.122, waist_w * 1.010, waist_d * 1.035),
    ]
    for index, (z0, z1, rx, ry) in enumerate(lame_levels):
        color = "steel_light" if index == 2 else "steel_dark"
        loft([
            (0.0, 0.005, z0, rx, ry),
            (0.0, 0.005, (z0 + z1) * 0.5, rx + 0.008, ry + 0.008),
            (0.0, 0.005, z1, rx - 0.008, ry - 0.008),
        ], "WaywatcherMetal", color, torso_w, sides=14, smooth=True, context=f"abdominal lame {index}")
        for sign in (-1.0, 1.0):
            octa((sign * rx * 0.60, -(ry * 0.86), (z0 + z1) * 0.5), 0.014, 0.014, 0.012,
                 "WaywatcherMetal", "brass", torso_w, context="lame rivet")

    # Gorget, mail collar and crimson scarf.
    loft([
        (0.0, 0.014, top_z - 0.015, chest_w * 0.52, chest_d * 0.68),
        (0.0, 0.014, top_z + 0.020, chest_w * 0.47, chest_d * 0.62),
        (0.0, 0.014, top_z + 0.058, chest_w * 0.39, chest_d * 0.54),
    ], "WaywatcherMetal", "steel_dark", {"spine_03": 0.7, "neck_01": 0.3}, sides=14, smooth=True,
         context="gorget")
    loft([
        (0.0, 0.014, top_z - 0.004, chest_w * 0.46, chest_d * 0.60),
        (0.0, 0.014, top_z + 0.040, chest_w * 0.40, chest_d * 0.54),
        (0.0, 0.014, top_z + 0.086, chest_w * 0.34, chest_d * 0.47),
    ], "WaywatcherSoft", grad("crimson_dark", "crimson", top_z, top_z + 0.09),
         {"spine_03": 0.4, "neck_01": 0.6}, sides=12, smooth=True, context="collar scarf")

    # --- belt, tassets, tabard --------------------------------------------
    belt_z = pelvis_z + 0.010
    loft([
        (0.0, 0.008, belt_z - 0.030, hip_w * 1.055, hip_d * 1.075),
        (0.0, 0.008, belt_z + 0.012, hip_w * 1.075, hip_d * 1.095),
        (0.0, 0.008, belt_z + 0.048, hip_w * 1.045, hip_d * 1.065),
    ], "WaywatcherSoft", "leather", {"pelvis": 0.75, "spine_01": 0.25}, sides=16, smooth=True,
         context="belt")
    for zoff in (-0.026, 0.044):
        loft([
            (0.0, 0.008, belt_z + zoff, hip_w * 1.068, hip_d * 1.088),
            (0.0, 0.008, belt_z + zoff + 0.012, hip_w * 1.078, hip_d * 1.098),
        ], "WaywatcherMetal", "brass", {"pelvis": 0.75, "spine_01": 0.25}, sides=16, smooth=False,
             context="belt trim")
    octa((0.0, -(hip_d * 1.085 + 0.018), belt_z + 0.010), 0.070, 0.064, 0.026,
         "WaywatcherMetal", "brass", {"pelvis": 1.0}, context="belt buckle")
    octa((0.0, -(hip_d * 1.085 + 0.040), belt_z + 0.010), 0.032, 0.036, 0.016,
         "WaywatcherEmber", "ember_hot", {"pelvis": 1.0}, context="buckle ember")

    for side, sign in ((".r", -1.0), (".l", 1.0)):
        bs = side[1]
        tasset_weights = make_tasset_weights(bs, pelvis_z)
        for layer_index, (top_z_t, span, flare) in enumerate([(belt_z - 0.020, 0.26, 0.030),
                                                              (belt_z - 0.130, 0.25, 0.070)]):
            rows = []
            for r in range(4):
                t = r / 3.0
                z = top_z_t - span * t
                width_scale = 1.0 - (0.10 + 0.06 * layer_index) * t
                half_y = (hip_d + 0.012 + 0.010 * layer_index) * (0.92 + 0.04 * (1 - t))
                row = []
                for c in range(4):
                    s = -1.0 + 2.0 * c / 3.0
                    y = 0.008 + s * half_y * width_scale
                    bulge = 1.0 - 0.12 * (s * s)
                    x = sign * (hip_w * 0.985 + 0.030 * layer_index + flare * t + 0.040 * bulge)
                    row.append((x, y, z))
                rows.append(row)
            sheet(rows, 0.020, axis=(1.0, 0.0, 0.0), material="WaywatcherMetal",
                  color="steel_dark" if layer_index == 0 else metal, weights=tasset_weights,
                  smooth=False, context="tasset" + side)
            last = rows[-1]
            taper([(p[0] + sign * 0.012, p[1], p[2]) for p in last], [0.009] * len(last),
                  "WaywatcherMetal", "brass", tasset_weights, sides=4, smooth=False,
                  context="tasset trim" + side)
            # Rivet on the outer face.
            mid = rows[1][2] if sign > 0 else rows[1][1]
            octa((mid[0] + sign * 0.012, mid[1], mid[2]), 0.014, 0.018, 0.016,
                 "WaywatcherMetal", "brass", tasset_weights, context="tasset stud" + side)

    # Long front tabard with pointed tattered hem and a bronze inner border.
    tab_top = belt_z - 0.030
    tab_len = (0.56 if not female else 0.50) * (0.92 + 0.08 * cape_len_mul)
    tab_rows = []
    row_fracs = [0.0, 0.26, 0.52, 0.76, 0.93, 1.0]
    row_widths = [0.250, 0.270, 0.294, 0.316, 0.330, 0.314]
    for r, frac in enumerate(row_fracs):
        width = row_widths[r] * (0.92 if female else 1.0) * hip_mul
        points = []
        for c in range(5):
            s = -1.0 + 2.0 * c / 4.0
            x = s * width * 0.5
            y = -(hip_d * 1.10 + 0.030) - 0.055 * frac - 0.014 * (1.0 - abs(s))
            z = tab_top - tab_len * frac
            if r == len(row_fracs) - 1:
                z += [0.026, -0.014, -0.060, -0.010, 0.030][c]
            points.append((x, y, z))
        tab_rows.append(points)
    sheet(tab_rows, 0.015, axis=(0.0, 1.0, 0.0), material="WaywatcherSoft",
          color=grad("crimson_dark", "crimson", tab_top - tab_len, tab_top),
          weights=tabard_w, smooth=True, context="tabard")
    # Narrow ivory stripe and glowing ember diamond.
    stripe_rows = []
    for r, frac in enumerate(row_fracs):
        width = row_widths[r] * (0.92 if female else 1.0) * hip_mul
        y = -(hip_d * 1.10 + 0.030) - 0.055 * frac - 0.024
        z = tab_top - tab_len * frac
        if r == len(row_fracs) - 1:
            z -= 0.022
        stripe_rows.append([(-width * 0.085, y, z), (0.0, y - 0.008, z), (width * 0.085, y, z)])
    sheet(stripe_rows, 0.010, axis=(0.0, 1.0, 0.0), material="WaywatcherSoft", color="ivory",
          weights=tabard_w, smooth=False, context="tabard stripe")
    hem = [(p[0], p[1] - 0.012, p[2] + 0.010) for p in tab_rows[-1]]
    taper(hem, [0.008] * len(hem), "WaywatcherMetal", "brass", tabard_w, sides=4, smooth=False,
          context="tabard hem")
    sigil_z = tab_top - tab_len * 0.36
    sigil_y = -(hip_d * 1.10 + 0.030) - 0.055 * 0.36 - 0.030
    octa((0.0, sigil_y, sigil_z), 0.040, 0.058, 0.014, "WaywatcherMetal", "brass", {"tabard_01": 1.0},
         context="tabard sigil")
    octa((0.0, sigil_y - 0.012, sigil_z), 0.018, 0.028, 0.010, "WaywatcherEmber", "ember",
         {"tabard_01": 1.0}, context="tabard ember")

    # --- cape --------------------------------------------------------------
    cape_len = 1.08 * cape_len_mul
    cape_bottom = max(0.16, cape_top_z - cape_len)
    cape_top_w = 0.470 * cape_mul
    cape_bottom_w = 0.900 * cape_mul
    cape_rows = []
    row_count = 7
    for r in range(row_count):
        t = r / (row_count - 1)
        z = cape_top_z + (cape_bottom - cape_top_z) * t
        width = cape_top_w + (cape_bottom_w - cape_top_w) * (t ** 0.85)
        points = []
        for c in range(7):
            s = -1.0 + 2.0 * c / 6.0
            wave = 0.040 * math.cos(s * math.pi * 1.5) * (0.25 + 0.75 * t)
            y = 0.185 + 0.120 * (t ** 1.15) + wave
            z_here = z
            if r == row_count - 1:
                z_here += [0.040, -0.028, -0.070, 0.006, -0.075, -0.032, 0.035][c]
            points.append((s * width * 0.5, y, z_here))
        cape_rows.append(points)
    sheet(cape_rows, 0.014, axis=(0.0, 1.0, 0.0), material="WaywatcherSoft",
          color=grad("crimson_dark", "crimson", cape_bottom, cape_top_z),
          weights=cape_w, smooth=True, context="cape")
    # Darker inner lining edge gives the hem a second value band at game scale.
    lining = [(p[0] * 0.93, p[1] + 0.010, p[2] + 0.060) for p in cape_rows[-1]]
    taper(lining, [0.012] * len(lining), "WaywatcherSoft", "crimson_dark", cape_w, sides=4,
          smooth=False, context="cape lining")
    hem_cape = [(p[0], p[1] + 0.018, p[2] + 0.012) for p in cape_rows[-1]]
    taper(hem_cape, [0.008] * len(hem_cape), "WaywatcherMetal", "brass", cape_w, sides=4,
          smooth=False, context="cape hem")
    # Upper-back emblem (visible when the camera looks down from behind).
    em_y = 0.185 + 0.120 * (0.30 ** 1.15) + 0.030
    octa((0.0, em_y, cape_top_z - cape_len * 0.30), 0.070, 0.095, 0.012,
         "WaywatcherMetal", "brass", make_cape_weights(cape_top_z - 0.28, 1.0), context="cape emblem")
    octa((0.0, em_y + 0.012, cape_top_z - cape_len * 0.30), 0.032, 0.048, 0.010,
         "WaywatcherEmber", "ember", make_cape_weights(cape_top_z - 0.28, 1.0), context="cape ember")
    for sign in (-1.0, 1.0):
        octa((sign * 0.185, -(chest_d * 0.55), top_z - 0.010), 0.044, 0.044, 0.022,
             "WaywatcherMetal", "brass", {"spine_03": 1.0}, context="cape clasp")

    # --- arms, bracers, gauntlets and layered pauldrons --------------------
    for side, sign in ((".r", -1.0), (".l", 1.0)):
        bs = side[1]
        ua = {"upperarm_" + bs: 1.0}
        fa = {"lowerarm_" + bs: 1.0}
        hw = {"hand_" + bs: 1.0}

        # Padded sleeve from shoulder to elbow.
        taper([
            (sign * (sh_x + 0.006), arm_y, sh_z),
            (sign * (sh_x * 0.55 + elbow_x * 0.45), arm_y + 0.002, sh_z),
            (sign * (elbow_x + 0.018), arm_y + 0.004, sh_z),
        ], [0.090, 0.086, 0.074], "WaywatcherSoft", "cloth_dark", ua, sides=10, smooth=True,
            context="sleeve" + side)

        # Steel bracer with brass collars and raised front ridge.
        bracer_start = elbow_x + 0.006
        bracer_end = wrist_x + 0.016
        taper([
            (sign * bracer_start, arm_y + 0.004, sh_z),
            (sign * (bracer_start + 0.035), arm_y + 0.004, sh_z + 0.002),
            (sign * ((bracer_start + bracer_end) * 0.5), arm_y + 0.004, sh_z + 0.002),
            (sign * (bracer_end - 0.030), arm_y + 0.003, sh_z),
            (sign * bracer_end, arm_y + 0.002, sh_z),
        ], [0.080, 0.086, 0.081, 0.068, 0.059], "WaywatcherMetal", metal, fa, sides=10, smooth=True,
            context="bracer" + side)
        for bx, radius in ((bracer_start + 0.020, 0.091), (bracer_end - 0.020, 0.068)):
            taper([(sign * (bx - 0.012), arm_y + 0.003, sh_z + 0.001),
                   (sign * (bx + 0.012), arm_y + 0.003, sh_z + 0.001)],
                  [radius, radius], "WaywatcherMetal", "brass", fa, sides=10, smooth=True,
                  context="bracer band" + side)
        taper([
            (sign * (bracer_start + 0.020), arm_y - 0.074, sh_z + 0.004),
            (sign * ((bracer_start + bracer_end) * 0.5), arm_y - 0.078, sh_z + 0.004),
            (sign * (bracer_end - 0.012), arm_y - 0.060, sh_z + 0.004),
        ], [0.020, 0.024, 0.014], "WaywatcherMetal", "steel_light", fa, sides=5, smooth=True,
            context="bracer ridge" + side)

        # Couter (elbow cop) with a swept point.
        octa((sign * (elbow_x + 0.004), arm_y + 0.034, sh_z + 0.010), 0.060, 0.070, 0.057,
             "WaywatcherMetal", "steel_light", {"upperarm_" + bs: 0.45, "lowerarm_" + bs: 0.55},
             context="couter" + side)
        taper([
            (sign * (elbow_x + 0.004), arm_y + 0.060, sh_z + 0.025),
            (sign * (elbow_x - 0.012), arm_y + 0.105, sh_z + 0.055),
            (sign * (elbow_x - 0.030), arm_y + 0.140, sh_z + 0.078),
        ], [0.024, 0.016, 0.004], "WaywatcherMetal", "brass", fa, sides=5, smooth=True,
            context="couter point" + side)

        # Flared gauntlet cuff and plated glove.
        taper([
            (sign * (wrist_x - 0.014), arm_y + 0.002, sh_z),
            (sign * (wrist_x + 0.030), arm_y, sh_z - 0.004),
            (sign * (hand_tip_x + 0.006), arm_y - 0.004, sh_z - 0.010),
            (sign * (hand_tip_x + 0.058), arm_y - 0.008, sh_z - 0.018),
            (sign * (hand_tip_x + 0.098), arm_y - 0.010, sh_z - 0.026),
        ], [0.060, 0.069, 0.064, 0.050, 0.032], "WaywatcherMetal", metal, hw, sides=9, smooth=True,
            context="gauntlet" + side)
        octa((sign * (hand_tip_x + 0.035), arm_y - 0.035, sh_z - 0.014), 0.040, 0.040, 0.034,
             "WaywatcherMetal", "steel_light", hw, context="knuckle plate" + side)

        # Layered pauldron. The sword arm is deliberately larger and carries
        # two back-swept horns; the off arm one.
        pm = pauldron_mul * (1.06 if side == ".r" else 0.94) * shoulder_mul
        shoulder_w = {"upperarm_" + bs: 0.55, "clavicle_" + bs: 0.45}
        inner_x = sh_x - 0.085 * pm
        cap_mid = sh_x + 0.010 * pm
        cap_outer = sh_x + 0.120 * pm
        cap_z = sh_z + 0.024
        taper([
            (sign * inner_x, arm_y + 0.004, cap_z),
            (sign * cap_mid, arm_y + 0.006, cap_z + 0.020),
            (sign * (sh_x + 0.070 * pm), arm_y + 0.008, cap_z + 0.012),
            (sign * cap_outer, arm_y + 0.008, cap_z - 0.006),
        ], [0.088 * pm, 0.135 * pm, 0.148 * pm, 0.124 * pm], "WaywatcherMetal", metal_top,
            shoulder_w, sides=12, smooth=True, context="pauldron cap" + side)
        # Raised brass rim skirting the cap.
        taper([
            (sign * (sh_x - 0.060 * pm), arm_y + 0.004, cap_z + 0.040),
            (sign * (sh_x + 0.020 * pm), arm_y + 0.006, cap_z + 0.068),
            (sign * (sh_x + 0.095 * pm), arm_y + 0.008, cap_z + 0.048),
        ], [0.020, 0.026, 0.018], "WaywatcherMetal", "brass", shoulder_w, sides=5, smooth=True,
            context="pauldron rim" + side)
        # Stepped lames below the cap.
        taper([
            (sign * (sh_x + 0.060 * pm), arm_y + 0.006, cap_z - 0.022),
            (sign * (sh_x + 0.130 * pm), arm_y + 0.008, cap_z - 0.038),
            (sign * (sh_x + 0.190 * pm), arm_y + 0.008, cap_z - 0.054),
            (sign * (sh_x + 0.238 * pm), arm_y + 0.008, cap_z - 0.070),
        ], [0.122 * pm, 0.128 * pm, 0.114 * pm, 0.096 * pm], "WaywatcherMetal", "steel_dark",
            {"upperarm_" + bs: 0.88, "clavicle_" + bs: 0.12}, sides=12, smooth=True,
            context="pauldron lame" + side)
        taper([
            (sign * (sh_x + 0.165 * pm), arm_y + 0.008, cap_z - 0.050),
            (sign * (sh_x + 0.215 * pm), arm_y + 0.008, cap_z - 0.068),
            (sign * (sh_x + 0.262 * pm), arm_y + 0.008, cap_z - 0.084),
        ], [0.102 * pm, 0.100 * pm, 0.082 * pm], "WaywatcherMetal", "steel",
            {"upperarm_" + bs: 0.95, "clavicle_" + bs: 0.05}, sides=12, smooth=True,
            context="pauldron lower lame" + side)
        # Gold edge band on the cap's outer lip.
        taper([
            (sign * (cap_outer - 0.010), arm_y + 0.008, cap_z - 0.002),
            (sign * (cap_outer + 0.014), arm_y + 0.008, cap_z - 0.010),
        ], [0.128 * pm, 0.122 * pm], "WaywatcherMetal", "brass", shoulder_w, sides=12, smooth=True,
            context="pauldron edge" + side)
        # Back-swept horns / spikes.
        spikes = [((sh_x + 0.018 * pm, arm_y + 0.055, cap_z + 0.108 * pm),
                   (sh_x + 0.030 * pm, arm_y + 0.155, cap_z + 0.255 * pm),
                   (sh_x + 0.050 * pm, arm_y + 0.235, cap_z + 0.360 * pm), 0.040, 0.005)]
        if side == ".r":
            spikes.append(((sh_x - 0.042 * pm, arm_y + 0.065, cap_z + 0.090 * pm),
                           (sh_x - 0.048 * pm, arm_y + 0.160, cap_z + 0.215 * pm),
                           (sh_x - 0.042 * pm, arm_y + 0.240, cap_z + 0.290 * pm), 0.032, 0.004))
        for base, mid, tip, r0, r1 in spikes:
            taper([(sign * base[0], base[1], base[2]), (sign * mid[0], mid[1], mid[2]),
                   (sign * tip[0], tip[1], tip[2])], [r0, r0 * 0.50, r1], "WaywatcherMetal",
                  grad("brass_dark", "brass", tip[2] - 0.18, tip[2]), shoulder_w, sides=5,
                  smooth=True, context="pauldron horn" + side)
        # Ember stud on the cap front.
        octa((sign * (sh_x + 0.012 * pm), arm_y - 0.090 * pm, cap_z + 0.008), 0.026, 0.034, 0.024,
             "WaywatcherEmber", "ember", shoulder_w, context="pauldron ember" + side)

    # --- legs, greaves, boots, sabatons and cuisses ------------------------
    for side, sign in ((".r", -1.0), (".l", 1.0)):
        bs = side[1]
        leg_w = make_leg_weights(bs, knee_z, hip_z, ankle_z)
        thigh_w = {"thigh_" + bs: 1.0}
        calf_w = {"calf_" + bs: 1.0}
        foot_w = {"foot_" + bs: 1.0}
        x_leg = sign * hip_x
        y_hip = hip_y
        y_knee = knee_y
        y_ankle = ankle_y

        # Padded trousers.
        loft([
            (x_leg, y_hip, hip_z + 0.020, 0.102, 0.116),
            (x_leg, y_hip - 0.004, hip_z - 0.110, 0.104, 0.118),
            (sign * (hip_x + 0.004), y_hip - 0.006, (hip_z + knee_z) * 0.5, 0.098, 0.110),
            (sign * (hip_x + 0.002), y_knee, knee_z + 0.070, 0.088, 0.098),
            (x_leg, y_knee + 0.008, knee_z - 0.060, 0.080, 0.088),
            (x_leg, y_ankle - 0.030, ankle_z + 0.140, 0.071, 0.079),
            (x_leg, y_ankle - 0.010, ankle_z + 0.035, 0.062, 0.070),
        ], "WaywatcherSoft", grad("trouser", "cloth_dark", knee_z, hip_z), leg_w, sides=12,
            smooth=True, context="trouser" + side)

        # Steel cuisse on the outer/front thigh.
        loft([
            (x_leg, y_hip - 0.004, hip_z - 0.020, 0.112, 0.126),
            (x_leg, y_hip - 0.008, hip_z - 0.120, 0.113, 0.126),
            (sign * (hip_x + 0.006), y_hip - 0.008, (hip_z + knee_z) * 0.5 + 0.020, 0.104, 0.114),
            (sign * (hip_x + 0.004), y_knee, knee_z + 0.115, 0.092, 0.100),
        ], "WaywatcherMetal", metal, leg_w, sides=12, smooth=True, context="cuisse" + side)
        taper([
            (sign * (hip_x + 0.004), y_knee - 0.100, knee_z + 0.125),
            (sign * (hip_x + 0.004), y_knee - 0.106, (hip_z + knee_z) * 0.5),
            (sign * (hip_x + 0.004), y_hip - 0.124, hip_z - 0.080),
        ], [0.014, 0.020, 0.016], "WaywatcherMetal", "steel_light", leg_w, sides=5, smooth=True,
            context="cuisse ridge" + side)

        # Leather boot shell with a long pointed steel sabaton.
        boot_y = -0.020
        loft([
            (x_leg, boot_y, 0.000, 0.069, 0.150),
            (x_leg, boot_y, 0.042, 0.076, 0.162),
            (x_leg, boot_y + 0.020, 0.088, 0.069, 0.132),
            (x_leg, y_ankle - 0.036, 0.140, 0.063, 0.090),
            (x_leg, y_ankle - 0.020, 0.180, 0.061, 0.076),
        ], "WaywatcherSoft", grad("sole", "leather_light", 0.0, 0.18), foot_w, sides=12,
            smooth=True, context="boot" + side)
        taper([
            (x_leg, boot_y - 0.060, 0.060),
            (x_leg, boot_y - 0.135, 0.048),
            (x_leg, boot_y - 0.196, 0.026),
        ], [0.070, 0.058, 0.020], "WaywatcherMetal", "steel_light", foot_w, sides=9, smooth=True,
            context="sabaton" + side)
        # Ankle and top-of-foot straps.
        for sx_off, radius in ((0.020, 0.070),):
            taper([(x_leg, y_ankle - 0.010, 0.150), (x_leg, y_ankle - 0.002, 0.168)],
                  [radius, radius * 0.93], "WaywatcherMetal", "brass", foot_w, sides=10,
                  smooth=True, context="ankle band" + side)

        # Greave with front shin ridge and brass rim.
        greave_y = (y_knee + y_ankle) * 0.5 - 0.010
        loft([
            (x_leg, greave_y + 0.006, ankle_z + 0.110, 0.074, 0.084),
            (x_leg, greave_y - 0.002, ankle_z + 0.230, 0.084, 0.098),
            (x_leg, greave_y, ankle_z + 0.350, 0.092, 0.104),
            (x_leg, y_knee, knee_z - 0.048, 0.086, 0.096),
        ], "WaywatcherMetal", metal, calf_w, sides=12, smooth=True, context="greave" + side)
        taper([
            (x_leg, y_ankle - 0.094, ankle_z + 0.130),
            (x_leg, greave_y - 0.110, ankle_z + 0.290),
            (x_leg, y_knee - 0.100, knee_z - 0.040),
        ], [0.012, 0.018, 0.016], "WaywatcherMetal", "steel_light", calf_w, sides=5, smooth=True,
            context="greave ridge" + side)
        loft([
            (x_leg, y_knee, knee_z - 0.060, 0.091, 0.101),
            (x_leg, y_knee, knee_z - 0.036, 0.094, 0.104),
        ], "WaywatcherMetal", "brass", calf_w, sides=12, smooth=True, context="greave band" + side)
        knee_w = {"thigh_" + bs: 0.42, "calf_" + bs: 0.58}
        octa((x_leg, y_knee - 0.078, knee_z + 0.012), 0.070, 0.092, 0.056, "WaywatcherMetal",
             "steel_light", knee_w, context="knee cop" + side)
        taper([
            (x_leg, y_knee - 0.086, knee_z + 0.060),
            (x_leg, y_knee - 0.126, knee_z + 0.128),
            (x_leg, y_knee - 0.142, knee_z + 0.178),
        ], [0.030, 0.020, 0.005], "WaywatcherMetal", "brass", knee_w, sides=5, smooth=True,
            context="knee point" + side)

    # --- helm, glowing eyes, crest and plume -------------------------------
    head_w = {"Head": 1.0}
    hc_y = 0.010
    rx = 0.122 if not female else 0.108
    ry = 0.138 if not female else 0.122
    dome_top = head_top_z + 0.190
    # Skull dome.
    loft([
        (0.0, hc_y, head_top_z + 0.000, rx, ry),
        (0.0, hc_y, head_top_z + 0.052, rx * 0.985, ry * 0.985),
        (0.0, hc_y, head_top_z + 0.108, rx * 0.80, ry * 0.86),
        (0.0, hc_y, head_top_z + 0.155, rx * 0.49, ry * 0.58),
        (0.0, hc_y, dome_top, 0.018, 0.022),
    ], "WaywatcherMetal", grad("steel_dark", "steel_light", head_top_z, dome_top), head_w,
        sides=16, smooth=True, context="helm dome")
    # Brass brow band with a raised centre point.
    loft([
        (0.0, hc_y, head_top_z - 0.030, rx + 0.008, ry + 0.008),
        (0.0, hc_y, head_top_z - 0.006, rx + 0.014, ry + 0.014),
        (0.0, hc_y, head_top_z + 0.020, rx + 0.004, ry + 0.004),
    ], "WaywatcherMetal", "brass", head_w, sides=16, smooth=True, context="helm brow")
    octa((0.0, -(ry + 0.030), head_top_z + 0.012), 0.036, 0.054, 0.022, "WaywatcherMetal",
         "brass_light", head_w, context="brow crown")
    octa((0.0, -(ry + 0.048), head_top_z + 0.012), 0.016, 0.026, 0.012, "WaywatcherEmber",
         "ember_hot", head_w, context="brow ember")

    # Back aventail / chain curtain around the neck.
    aven_rows = []
    for z, radius, yc in ((head_top_z - 0.020, rx + 0.006, hc_y),
                          (head_top_z - 0.085, rx + 0.014, hc_y + 0.006),
                          (head_top_z - 0.150, rx + 0.022, hc_y + 0.012),
                          (head_base_z - 0.085, rx + 0.030, hc_y + 0.016)):
        row = []
        for c in range(7):
            angle = math.radians(-108.0 + 216.0 * c / 6.0)
            row.append(((radius + 0.012) * math.sin(angle), yc + radius * math.cos(angle), z))
        aven_rows.append(row)
    sheet(aven_rows, 0.012, axis=(0.0, 1.0, 0.0), material="WaywatcherMetal", color="steel_dark",
          weights={"Head": 0.45, "neck_01": 0.55}, smooth=False, context="helm aventail")
    taper(aven_rows[-1], [0.009] * len(aven_rows[-1]), "WaywatcherMetal", "brass",
          {"Head": 0.45, "neck_01": 0.55}, sides=4, smooth=False, context="aventail trim")

    # Cheek guards and nasal bar.
    for sign in (-1.0, 1.0):
        rows = []
        for z, y_front, y_back in ((head_top_z - 0.010, -0.070, 0.060),
                                   (head_top_z - 0.070, -0.062, 0.075),
                                   (head_base_z - 0.050, -0.030, 0.060)):
            row = []
            for c in range(3):
                y = y_front + (y_back - y_front) * c / 2.0
                bulge = 1.0 - abs((y - (y_front + y_back) * 0.5) / max(1e-3, (y_back - y_front) * 0.5))
                x = sign * (rx * 0.97 + 0.010 * bulge)
                row.append((x, y, z))
            rows.append(row)
        sheet(rows, 0.014, axis=(1.0, 0.0, 0.0), material="WaywatcherMetal", color="steel_dark",
              weights=head_w, smooth=False, context="cheek guard")
        octa((sign * (rx + 0.008), -0.005, head_top_z - 0.045), 0.012, 0.022, 0.024,
             "WaywatcherMetal", "brass", head_w, context="cheek rivet")
    taper([
        (0.0, -(ry + 0.010), head_top_z + 0.030),
        (0.0, -(ry + 0.026), head_top_z - 0.030),
        (0.0, -(ry + 0.014), head_base_z - 0.030),
    ], [0.018, 0.020, 0.010], "WaywatcherMetal", "steel_light", head_w, sides=5, smooth=True,
        context="nasal bar")

    if helm_style == "horned_knight":
        # Full barbute face plate with a T-shaped breath / eye opening.
        for sign in (-1.0, 1.0):
            rows = []
            for z, x_in, x_out, y_add in ((head_top_z - 0.020, 0.020, 0.096, 0.000),
                                          (head_top_z - 0.095, 0.026, 0.106, 0.014),
                                          (head_base_z - 0.060, 0.050, 0.100, 0.000)):
                row = []
                for c in range(3):
                    t = c / 2.0
                    x = sign * (x_in + (x_out - x_in) * t)
                    # Plate wraps from the front centre toward the cheek.
                    y = -(ry - 0.006 - 0.060 * t * t) - y_add
                    row.append((x, y, z))
                rows.append(row)
            sheet(rows, 0.016, axis=(0.0, 1.0, 0.0), material="WaywatcherMetal", color="steel",
                  weights=head_w, smooth=True, context="face plate")
        # Cheek plates lower.
        for sign in (-1.0, 1.0):
            rows = []
            for z, y_front, y_back in ((head_top_z - 0.090, -0.058, 0.050),
                                       (head_base_z - 0.075, -0.048, 0.048)):
                rows.append([(sign * (rx + 0.006), y_front, z),
                             (sign * (rx + 0.018), (y_front + y_back) * 0.5, z - 0.006),
                             (sign * (rx + 0.010), y_back, z)])
            sheet(rows, 0.014, axis=(1.0, 0.0, 0.0), material="WaywatcherMetal", color="steel_dark",
                  weights=head_w, smooth=False, context="barbute cheek")
        # Swept wing-horns: two pairs, steel blades with brass root sockets.
        for sign in (-1.0, 1.0):
            feathers = [
                ([(rx * 0.72 * sign, 0.028, head_top_z + 0.070),
                  (rx * 1.10 * sign, 0.090, head_top_z + 0.200),
                  (rx * 1.44 * sign, 0.190, head_top_z + 0.345)],
                 [0.038, 0.028, 0.006]),
                ([(rx * 0.86 * sign, 0.045, head_top_z + 0.020),
                  (rx * 1.24 * sign, 0.115, head_top_z + 0.125),
                  (rx * 1.56 * sign, 0.210, head_top_z + 0.235)],
                 [0.032, 0.022, 0.005]),
                ([(rx * 0.92 * sign, 0.060, head_top_z - 0.030),
                  (rx * 1.28 * sign, 0.125, head_top_z + 0.045),
                  (rx * 1.56 * sign, 0.200, head_top_z + 0.125)],
                 [0.026, 0.018, 0.004]),
            ]
            for points, radii in feathers:
                taper(points, radii, "WaywatcherMetal",
                      grad("steel_dark", "steel_light", head_top_z - 0.05, head_top_z + 0.34),
                      head_w, sides=5, smooth=True, context="helm wing")
                taper([points[0], points[1]], [radii[0] + 0.008, radii[1] + 0.002],
                      "WaywatcherMetal", "brass", head_w, sides=5, smooth=True,
                      context="helm wing edge")
            octa((rx * 0.94 * sign, 0.030, head_top_z + 0.010), 0.026, 0.036, 0.034,
                 "WaywatcherMetal", "brass", head_w, context="wing socket")
    else:
        # Valkyrie open-face helm: three upswept silver wing-crescents per side.
        for sign in (-1.0, 1.0):
            crescents = [
                ([(rx * 0.80 * sign, 0.010, head_top_z + 0.075),
                  (rx * 1.35 * sign, 0.060, head_top_z + 0.245),
                  (rx * 1.95 * sign, 0.170, head_top_z + 0.405)],
                 [0.040, 0.030, 0.005]),
                ([(rx * 0.90 * sign, 0.036, head_top_z + 0.022),
                  (rx * 1.48 * sign, 0.100, head_top_z + 0.150),
                  (rx * 2.10 * sign, 0.215, head_top_z + 0.268)],
                 [0.034, 0.025, 0.005]),
                ([(rx * 0.98 * sign, 0.060, head_top_z - 0.028),
                  (rx * 1.52 * sign, 0.130, head_top_z + 0.062),
                  (rx * 2.02 * sign, 0.230, head_top_z + 0.140)],
                 [0.028, 0.020, 0.004]),
            ]
            for points, radii in crescents:
                taper(points, radii, "WaywatcherMetal",
                      grad("steel_light", "steel_edge", head_top_z, head_top_z + 0.40), head_w,
                      sides=5, smooth=True, context="valkyrie wing")
            octa((rx * 0.98 * sign, 0.026, head_top_z + 0.005), 0.030, 0.040, 0.036,
                 "WaywatcherMetal", "brass", head_w, context="valkyrie socket")
    # Glowing ember eyes behind the visor / under the brow.
    for sign in (-1.0, 1.0):
        octa((sign * 0.042, -(ry + 0.002), head_top_z - 0.030), 0.022, 0.011, 0.012,
             "WaywatcherEmber", "ember_hot", head_w, context="helm eye")

    # Crest / plume. The male has a tall swept-back crimson crest; the female
    # has a long banner-like ponytail sweeping down behind the shoulders.
    if not female:
        plume_rows = []
        for y, z, width in ((-0.060, head_top_z + 0.178, 0.046),
                            (-0.028, head_top_z + 0.232, 0.062),
                            (0.030, dome_top + 0.034, 0.072),
                            (0.096, dome_top + 0.024, 0.070),
                            (0.162, head_top_z + 0.235, 0.060),
                            (0.228, head_top_z + 0.186, 0.046),
                            (0.292, head_top_z + 0.128, 0.028)):
            plume_rows.append([(-width * 0.5, y, z - 0.010), (0.0, y, z + 0.012),
                               (width * 0.5, y, z - 0.010)])
        sheet(plume_rows, 0.014, axis=(1.0, 0.0, 0.0), material="WaywatcherSoft",
              color=grad("crimson_dark", "crimson_light", head_top_z + 0.10, dome_top + 0.04),
              weights=make_plume_weights(head_top_z, 0.11), smooth=True, context="helm crest")
        taper([(0.0, y, z + 0.006) for y, z, _ in
               ((-0.060, head_top_z + 0.178, 0), (0.030, dome_top + 0.034, 0),
                (0.162, head_top_z + 0.235, 0), (0.292, head_top_z + 0.128, 0))],
              [0.012, 0.016, 0.014, 0.005], "WaywatcherMetal", "brass",
              make_plume_weights(head_top_z, 0.11), sides=4, smooth=True, context="crest spine")
    else:
        plume_rows = []
        pony_spine = (
            (0.000, 0.030, dome_top + 0.010, 0.058),
            (0.012, 0.095, dome_top + 0.022, 0.078),
            (0.036, 0.180, head_top_z + 0.168, 0.090),
            (0.070, 0.272, head_top_z + 0.092, 0.086),
            (0.102, 0.360, head_top_z + 0.000, 0.074),
            (0.128, 0.440, head_top_z - 0.110, 0.056),
            (0.142, 0.505, head_top_z - 0.235, 0.034),
            (0.146, 0.545, head_top_z - 0.350, 0.012),
        )
        for cx, y, z, width in pony_spine:
            plume_rows.append([(cx - width * 0.5, y, z - 0.006), (cx, y, z + 0.014),
                               (cx + width * 0.5, y, z - 0.006)])
        sheet(plume_rows, 0.018, axis=(1.0, 0.0, 0.0), material="WaywatcherSoft",
              color=grad("teal_dark", "teal_light", head_top_z - 0.34, dome_top + 0.02),
              weights=make_plume_weights(head_top_z, 0.11), smooth=True, context="helm ponytail")
        for sign in (-1.0, 1.0):
            taper([(cx + sign * width * 0.28, y, z + (0.010 if sign > 0 else 0.004)) for cx, y, z, width in
                   pony_spine[:-1]],
                  [0.014, 0.016, 0.015, 0.013, 0.011, 0.008, 0.004], "WaywatcherMetal", "brass",
                  make_plume_weights(head_top_z, 0.11), sides=4, smooth=True,
                  context="ponytail clasp")
    return builder


# ---------------------------------------------------------------------------
# Pose evaluation and keyframe interpolation
# ---------------------------------------------------------------------------

def ease_value(kind, t):
    t = clamp(t)
    if kind == "linear":
        return t
    if kind == "in":
        return t * t
    if kind == "out":
        return 1.0 - (1.0 - t) * (1.0 - t)
    if kind == "in2":
        return t * t * t
    if kind == "out2":
        return 1.0 - (1.0 - t) ** 3
    if kind == "hold":
        return 0.0 if t < 1.0 else 1.0
    return t * t * (3.0 - 2.0 * t)


def lerp_list(first, second, t):
    return [first[i] + (second[i] - first[i]) * t for i in range(len(first))]


def lerp_dir(first, second, t):
    vector = Vector(first).normalized().lerp(Vector(second).normalized(), t)
    if vector.length < 1e-7:
        vector = Vector(second).normalized()
    vector.normalize()
    return [vector.x, vector.y, vector.z]


def torso_delta(pitch_deg, yaw_deg, roll_deg):
    return (Quaternion((0.0, 0.0, 1.0), math.radians(yaw_deg))
            @ Quaternion((1.0, 0.0, 0.0), math.radians(pitch_deg))
            @ Quaternion((0.0, 1.0, 0.0), math.radians(roll_deg)))


def aim_delta(rest_dir, target_dir, twist_deg=0.0):
    rest = Vector(rest_dir).normalized()
    target = Vector(target_dir).normalized()
    delta = rest.rotation_difference(target)
    if twist_deg:
        delta = Quaternion(target, math.radians(twist_deg)) @ delta
    return delta


def solve_leg_ik(hip, ankle, length_a, length_b, pole):
    hip = Vector(hip)
    ankle = Vector(ankle)
    axis = ankle - hip
    distance = axis.length
    if distance < 1e-5:
        return hip + Vector((0.0, 0.0, -length_a))
    max_reach = length_a + length_b - 1e-4
    min_reach = abs(length_a - length_b) + 1e-4
    clamped = max(min_reach, min(max_reach, distance))
    along = axis.normalized()
    ankle_eff = hip + along * clamped
    x = (length_a * length_a - length_b * length_b + clamped * clamped) / (2.0 * clamped)
    height = math.sqrt(max(0.0, length_a * length_a - x * x))
    pole_dir = Vector(pole)
    perpendicular = pole_dir - along * pole_dir.dot(along)
    if perpendicular.length < 1e-5:
        perpendicular = Vector((0.0, -1.0, 0.0)) - along * along.y * -1.0
    perpendicular.normalize()
    return hip + along * x + perpendicular * height


def full_pose(frame, pelvis, torso, head, feet, arm_r, arm_l, cloth=None,
              root_yaw=0.0, grip_r=1.0, grip_l=0.9, ease="smooth", knee_pole=0.2):
    """Normalise a key pose into a complete, interpolatable dictionary."""
    base_cloth = {"cape": [0.0, 0.0, 0.0], "tabard": [0.0, 0.0],
                  "tasset_l": 0.0, "tasset_r": 0.0, "plume": [0.0, 0.0]}
    if cloth:
        for key, value in cloth.items():
            if isinstance(value, (int, float)):
                base_cloth[key] = float(value)
            else:
                base_cloth[key] = [float(x) for x in value]
    return {
        "frame": frame, "ease": ease, "root_yaw": float(root_yaw),
        "pelvis": [float(x) for x in pelvis],
        "torso": [float(x) for x in torso],
        "head": [float(x) for x in head],
        "feet": {
            "l": [float(x) for x in feet["l"]],
            "r": [float(x) for x in feet["r"]],
        },
        "arm_r": {
            "upper": [float(x) for x in arm_r["upper"]],
            "lower": [float(x) for x in arm_r["lower"]],
            "blade": [float(x) for x in arm_r["blade"]],
            "shrug": float(arm_r.get("shrug", 0.0)),
        },
        "arm_l": {
            "upper": [float(x) for x in arm_l["upper"]],
            "lower": [float(x) for x in arm_l["lower"]],
            "hand": [float(x) for x in arm_l["hand"]],
            "shrug": float(arm_l.get("shrug", 0.0)),
        },
        "cloth": base_cloth,
        "grip_r": float(grip_r), "grip_l": float(grip_l),
        "knee_pole": float(knee_pole),
    }


def interpolate_pose(first, second, t):
    out = {"frame": second["frame"], "ease": second["ease"]}
    for key in ("root_yaw", "grip_r", "grip_l", "knee_pole"):
        out[key] = first[key] + (second[key] - first[key]) * t
    for key in ("pelvis", "torso", "head"):
        out[key] = lerp_list(first[key], second[key], t)
    out["feet"] = {side: lerp_list(first["feet"][side], second["feet"][side], t)
                   for side in ("l", "r")}
    for side, hand_key in (("arm_r", "blade"), ("arm_l", "hand")):
        out[side] = {}
        for key in ("upper", "lower", hand_key):
            out[side][key] = lerp_dir(first[side][key], second[side][key], t)
        out[side]["shrug"] = first[side]["shrug"] + (second[side]["shrug"] - first[side]["shrug"]) * t
    out["cloth"] = {}
    for key in ("cape", "tabard", "plume"):
        out["cloth"][key] = lerp_list(first["cloth"][key], second["cloth"][key], t)
    for key in ("tasset_l", "tasset_r"):
        out["cloth"][key] = first["cloth"][key] + (second["cloth"][key] - first["cloth"][key]) * t
    return out


def pose_at_frame(keys, frame):
    if frame <= keys[0]["frame"]:
        return keys[0]
    if frame >= keys[-1]["frame"]:
        return keys[-1]
    for first, second in zip(keys, keys[1:]):
        if first["frame"] <= frame <= second["frame"]:
            if frame == second["frame"]:
                return second
            raw = (frame - first["frame"]) / max(1e-6, second["frame"] - first["frame"])
            return interpolate_pose(first, second, ease_value(second.get("ease", "smooth"), raw))
    return keys[-1]


def parent_order(parent_map):
    order = []
    seen = set()

    def visit(name):
        if name in seen:
            return
        parent = parent_map.get(name)
        if parent:
            visit(parent)
        seen.add(name)
        order.append(name)

    for name in parent_map:
        visit(name)
    return order


class PoseEngine:
    """Convert absolute, human-readable pose targets into local bone keys."""

    def __init__(self, rig):
        self.rig = rig
        self.rest_rot = {bone.name: bone.matrix_local.to_quaternion() for bone in rig.data.bones}
        self.rest_pos = {bone.name: bone.head_local.copy() for bone in rig.data.bones}
        self.parent = {bone.name: (bone.parent.name if bone.parent else None) for bone in rig.data.bones}
        self.order = parent_order(self.parent)
        self.bone_length = {bone.name: bone.length for bone in rig.data.bones}
        self.foot_base = {
            "l": self.rest_pos["foot_l"].copy(),
            "r": self.rest_pos["foot_r"].copy(),
        }
        self.grip_rest = {
            "r": self.rest_pos["weapon_r"].copy(),
            "l": self.rest_pos["weapon_l"].copy(),
        }

    def evaluate(self, pose):
        delta = {}
        root_yaw = float(pose.get("root_yaw", 0.0))
        if abs(root_yaw) > 1e-6:
            delta["root"] = Quaternion((0.0, 0.0, 1.0), math.radians(root_yaw))

        pelvis = pose["pelvis"]
        pelvis_offset = Vector((pelvis[0], pelvis[1], pelvis[2]))
        pelvis_delta = torso_delta(pelvis[3], pelvis[4], pelvis[5])
        delta["pelvis"] = pelvis_delta
        extra = torso_delta(*pose["torso"])
        delta["spine_01"] = IDENT.slerp(extra, 1.0 / 3.0) @ pelvis_delta
        delta["spine_02"] = IDENT.slerp(extra, 2.0 / 3.0) @ pelvis_delta
        delta["spine_03"] = extra @ pelvis_delta
        chest_delta = delta["spine_03"]
        head_delta = torso_delta(*pose["head"])
        delta["neck_01"] = chest_delta.slerp(head_delta, 0.55)
        delta["Head"] = head_delta
        for name in ("clavicle_r", "clavicle_l"):
            delta[name] = chest_delta
        # Shoulder shrug: elevate the arm-root around the forward axis.
        shrug_r = float(pose["arm_r"].get("shrug", 0.0))
        shrug_l = float(pose["arm_l"].get("shrug", 0.0))
        delta["clavicle_r"] = Quaternion((0.0, 1.0, 0.0), math.radians(shrug_r)) @ chest_delta
        delta["clavicle_l"] = Quaternion((0.0, 1.0, 0.0), math.radians(-shrug_l)) @ chest_delta

        for side, rest_sign, hand_key in (("r", -1.0, "blade"), ("l", 1.0, "hand")):
            arm = pose["arm_" + side]
            rest_dir = (rest_sign, 0.0, 0.0)
            hand_delta = aim_delta(rest_dir, arm[hand_key])
            delta["upperarm_" + side] = aim_delta(rest_dir, arm["upper"])
            delta["lowerarm_" + side] = aim_delta(rest_dir, arm["lower"])
            delta["hand_" + side] = hand_delta
            if side == "r":
                # The weapon socket rest axis is +Z (vertical). The pose gives
                # the world-space blade direction directly, so the blade stays
                # planted in the gripping hand while never "floating".
                delta["weapon_r"] = aim_delta((0.0, 0.0, 1.0), arm["blade"])
            else:
                delta["weapon_l"] = hand_delta
            grip = float(pose.get("grip_r" if side == "r" else "grip_l", 0.9))
            curl_sign = -1.0 if side == "r" else 1.0
            for finger in ("index", "middle", "pinky", "ring"):
                for joint_index, angle in enumerate((46.0, 74.0, 96.0), start=1):
                    bone = f"{finger}_0{joint_index}_{side}"
                    if bone in self.rest_rot:
                        curl = Quaternion((0.0, 1.0, 0.0), math.radians(curl_sign * angle * grip))
                        delta[bone] = hand_delta @ curl
            for joint_index, angle in enumerate((18.0, 26.0, 34.0), start=1):
                bone = f"thumb_0{joint_index}_{side}"
                if bone in self.rest_rot:
                    curl = Quaternion((0.0, 1.0, 0.0), math.radians(curl_sign * angle * grip * 0.5))
                    delta[bone] = hand_delta @ curl

        # Two-bone analytic leg IK: feet stay planted in armature space while
        # the pelvis lunges, drops and twists. Positive foot pitch lifts the
        # heel; the ankle is raised by the same amount so the toe stays on z=0.
        pelvis_head_rest = self.rest_pos["pelvis"]
        for side, sign in (("l", 1.0), ("r", -1.0)):
            thigh = "thigh_" + side
            calf = "calf_" + side
            foot = "foot_" + side
            foot_data = pose["feet"][side]
            pitch = float(foot_data[3])
            yaw = float(foot_data[4]) if len(foot_data) > 4 else 0.0
            ankle = Vector((foot_data[0], foot_data[1], foot_data[2]))
            if pitch > 0.0:
                ankle.z += 0.145 * math.sin(math.radians(pitch))
            rest_hip = self.rest_pos[thigh]
            hip = rest_hip + pelvis_offset + (pelvis_delta @ (rest_hip - pelvis_head_rest)) - (rest_hip - pelvis_head_rest)
            knee = solve_leg_ik(hip, ankle, self.bone_length[thigh], self.bone_length[calf],
                                Vector((sign * float(pose.get("knee_pole", 0.2)), -1.0, 0.0)))
            thigh_dir = (knee - hip).normalized()
            calf_dir = (ankle - knee).normalized()
            delta[thigh] = aim_delta((0.0, 0.0, -1.0), thigh_dir)
            delta[calf] = aim_delta((0.0, 0.0, -1.0), calf_dir)
            foot_delta = (Quaternion((0.0, 0.0, 1.0), math.radians(yaw))
                          @ Quaternion((1.0, 0.0, 0.0), math.radians(pitch)))
            delta[foot] = foot_delta
            ball = "ball_" + side
            if ball in self.rest_rot:
                delta[ball] = foot_delta

        cloth = pose["cloth"]
        for index, angle in enumerate(cloth["cape"], start=1):
            name = f"cape_0{index}"
            if name in self.rest_rot:
                delta[name] = Quaternion((1.0, 0.0, 0.0), math.radians(angle))
        for index, angle in enumerate(cloth["tabard"], start=1):
            name = f"tabard_0{index}"
            if name in self.rest_rot:
                delta[name] = Quaternion((1.0, 0.0, 0.0), math.radians(angle))
        for key in ("tasset_l", "tasset_r"):
            if key in self.rest_rot:
                delta[key] = Quaternion((1.0, 0.0, 0.0), math.radians(cloth.get(key, 0.0)))
        for index, angle in enumerate(cloth.get("plume", [0.0, 0.0]), start=1):
            name = f"plume_0{index}"
            if name in self.rest_rot:
                delta[name] = Quaternion((1.0, 0.0, 0.0), math.radians(angle))

        return self._local_samples(delta, pelvis_offset, pelvis_delta)

    def _local_samples(self, delta, pelvis_offset, pelvis_delta):
        posed = {}
        frame_quats = {}
        for name in self.order:
            bone_delta = delta.get(name, IDENT)
            desired = bone_delta @ self.rest_rot[name]
            parent = self.parent[name]
            if parent and parent in posed:
                local_rest = self.rest_rot[parent].inverted() @ self.rest_rot[name]
                local_pose = (posed[parent] @ local_rest).inverted() @ desired
            else:
                local_pose = self.rest_rot[name].inverted() @ desired
            local_pose.normalize()
            frame_quats[name] = local_pose
            posed[name] = desired
        pelvis_loc = self.rest_rot["pelvis"].inverted() @ pelvis_offset
        return {name: (frame_quats[name], pelvis_loc if name == "pelvis" else None)
                for name in frame_quats}


def write_action(armature, name, frames_samples):
    existing = bpy.data.actions.get(name)
    if existing is not None:
        bpy.data.actions.remove(existing)
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    frame_count = len(frames_samples)
    channels = {}
    for bone in armature.pose.bones.keys():
        if not any(bone in sample for sample in frames_samples):
            continue
        quat_path = f'pose.bones["{bone}"].rotation_quaternion'
        for index in range(4):
            channels[(quat_path, index, bone)] = [0.0] * frame_count
        if any(sample.get(bone, (None, None))[1] is not None for sample in frames_samples):
            loc_path = f'pose.bones["{bone}"].location'
            for index in range(3):
                channels[(loc_path, index, bone)] = [0.0] * frame_count
    # Keep quaternion signs continuous per channel to avoid flips between keys.
    previous = {}
    ordered = []
    for sample in frames_samples:
        fixed = {}
        for bone, (quat, loc) in sample.items():
            q = quat.copy()
            if bone in previous and q.dot(previous[bone]) < 0.0:
                q.negate()
            previous[bone] = q
            fixed[bone] = (q, loc)
        ordered.append(fixed)
    for frame_index, sample in enumerate(ordered):
        for bone, (quat, loc) in sample.items():
            quat_path = f'pose.bones["{bone}"].rotation_quaternion'
            for index in range(4):
                channels[(quat_path, index, bone)][frame_index] = quat[index]
            if loc is not None:
                loc_path = f'pose.bones["{bone}"].location'
                for index in range(3):
                    channels[(loc_path, index, bone)][frame_index] = loc[index]
    for (data_path, index, bone), values in channels.items():
        fcurve = action.fcurves.new(data_path=data_path, index=index, action_group=bone)
        fcurve.keyframe_points.add(frame_count)
        for frame_index, value in enumerate(values):
            point = fcurve.keyframe_points[frame_index]
            point.co = (frame_index, value)
            point.interpolation = "LINEAR"
        fcurve.update()
    return action


def build_pose_action(rig, engine, name, keys, frames, loop=False, tail_keys=None):
    """Sample key poses for frames 0..frames and write one action."""
    if keys[0]["frame"] != 0 or keys[-1]["frame"] != frames:
        raise ValueError(f"{name}: key poses must span frames 0..{frames}")
    samples = []
    for frame in range(frames + 1):
        pose = pose_at_frame(keys, frame)
        samples.append(engine.evaluate(pose))
    if loop and tail_keys is not None:
        raise ValueError("loop clips should end on their own opening key")
    if loop:
        first, last = samples[0], samples[-1]
        for bone in first:
            last[bone] = (first[bone][0].copy(), first[bone][1])
    return write_action(rig, name, samples)


# ---------------------------------------------------------------------------
# Warrior animation set: authored key poses
# ---------------------------------------------------------------------------

class PoseKit:
    """Shared stance constants so every combat clip returns to the same guard."""

    def __init__(self, rig, spec):
        self.rig = rig
        self.spec = spec
        self.ankle = rig.data.bones["foot_l"].head_local.z
        self.stance = 1.0 if spec["rig_variant"] == "male" else 0.90
        self.attack_impact_frame = int(round(
            spec["attack_reference"]["client_impact_ticks"] * spec["attack_reference"]["client_tick_ms"] * 30.0 / 1000.0))

    def P(self, frame, **kwargs):
        return full_pose(frame, **kwargs)

    def guard(self, frame=0, **overrides):
        a = self.ankle
        s = self.stance
        values = dict(
            pelvis=[0.0, 0.0, -0.070, 4.0, -12.0, 0.0],
            torso=[6.0, 9.0, 0.0],
            head=[1.0, 2.0, 0.0],
            feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 12.0],
                  "r": [-0.175 * s, 0.195 * s, a, 0.0, -16.0]},
            arm_r={"upper": [-0.34, -0.10, -0.93], "lower": [-0.10, -0.52, -0.85],
                   "blade": [-0.18, -0.74, -0.65], "shrug": 4.0},
            arm_l={"upper": [0.34, -0.24, -0.91], "lower": [-0.08, -0.89, 0.45],
                   "hand": [-0.08, -0.92, 0.38], "shrug": 2.0},
            cloth={"cape": [0.0, 2.0, 4.0], "tabard": [1.0, 2.0], "plume": [0.0, 0.0]},
            grip_r=1.0, grip_l=0.55, ease="smooth",
        )
        values.update(overrides)
        return self.P(frame, **values)

    def combat_idle_keys(self, frames=30):
        s = self.stance
        a = self.ankle

        def breath(frame, phase, amp=1.0):
            # Slow, coiled breathing with a tiny weapon-tip drift and cape sway.
            inhale = math.sin(phase * math.tau)
            return self.guard(
                frame,
                pelvis=[0.0 + 0.004 * s * math.sin(phase * math.tau + 0.4), 0.004 * inhale,
                        -0.070 + 0.010 * amp * inhale, 4.0 + 0.7 * inhale, -12.0 + 0.5 * inhale, 0.0],
                torso=[6.0 + 1.2 * amp * inhale, 9.0 + 0.8 * inhale, 0.0],
                head=[1.0 - 0.6 * inhale, 2.0 + 0.4 * inhale, 0.0],
                arm_r={"upper": [-0.34, -0.10 - 0.015 * inhale, -0.93],
                       "lower": [-0.10, -0.52 - 0.012 * inhale, -0.85],
                       "blade": [-0.18, -0.74 - 0.018 * inhale, -0.65 + 0.010 * inhale], "shrug": 4.0},
                arm_l={"upper": [0.34, -0.24 - 0.012 * inhale, -0.91],
                       "lower": [-0.08, -0.89, 0.45 + 0.012 * inhale],
                       "hand": [-0.08, -0.92, 0.38 + 0.016 * inhale], "shrug": 2.0},
                cloth={"cape": [0.5 * inhale, 2.0 + 1.0 * inhale, 4.0 + 1.6 * inhale],
                       "tabard": [1.0 + 0.4 * inhale, 2.0 + 0.7 * inhale], "plume": [0.8 * inhale, -0.5 * inhale]},
                ease="smooth")
        keys = [self.guard(0)]
        count = 4
        for index in range(1, count):
            frame = round(frames * index / count)
            keys.append(breath(frame, index / count))
        keys.append(self.guard(frames))
        return keys

    # -- basic three-hit chain ------------------------------------------------
    def combo_a_keys(self, frames=27):
        a = self.ankle
        s = self.stance
        hit = self.attack_impact_frame
        keys = [
            self.guard(0),
            # f2: sweep the blade up along the outside of the right shoulder.
            self.P(2,
                   pelvis=[0.0, 0.032 * s, -0.054, 2.0, -18.0, -1.0],
                   torso=[-2.0, -10.0, 0.0],
                   head=[2.0, 12.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.175 * s, 0.198 * s, a, 4.0, -16.0]},
                   arm_r={"upper": [-0.82, 0.02, 0.57], "lower": [-0.62, 0.24, 0.75],
                          "blade": [-0.42, 0.20, 0.88], "shrug": 15.0},
                   arm_l={"upper": [0.36, -0.56, -0.70], "lower": [-0.02, -0.94, 0.34],
                          "hand": [-0.02, -0.96, 0.26], "shrug": 3.0},
                   cloth={"cape": [-4.0, -6.0, -8.0], "tabard": [2.0, 4.0], "plume": [-2.0, 2.0]},
                   grip_r=1.0, grip_l=0.55, ease="out"),
            # f3: apex - hips coil right, chest arches back, blade crowns the head.
            self.P(3,
                   pelvis=[0.0, 0.062 * s, -0.046, -3.0, -26.0, -2.0],
                   torso=[-11.0, -18.0, -3.0],
                   head=[3.0, 16.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.175 * s, 0.202 * s, a, 8.0, -18.0]},
                   arm_r={"upper": [-0.58, 0.26, 0.77], "lower": [-0.20, 0.36, 0.91],
                          "blade": [-0.20, 0.36, 0.91], "shrug": 20.0},
                   arm_l={"upper": [0.30, -0.72, -0.10], "lower": [0.0, -0.96, 0.28],
                          "hand": [-0.02, -0.98, 0.18], "shrug": 6.0},
                   cloth={"cape": [-8.0, -12.0, -16.0], "tabard": [-4.0, -6.0], "plume": [-5.0, 4.0]},
                   grip_r=1.0, grip_l=0.45, ease="out"),
            # f4: hips fire forward; blade passes through the vertical.
            self.P(4,
                   pelvis=[0.0, -0.020, -0.084, 8.0, -14.0, 0.0],
                   torso=[2.0, -4.0, 0.0],
                   head=[0.0, 6.0, 0.0],
                   feet={"l": [0.166 * s, -0.215 * s, a, 0.0, 11.0],
                         "r": [-0.175 * s, 0.202 * s, a, 13.0, -18.0]},
                   arm_r={"upper": [-0.44, -0.10, 0.89], "lower": [-0.08, -0.30, 0.95],
                          "blade": [-0.06, -0.26, 0.96], "shrug": 17.0},
                   arm_l={"upper": [0.36, -0.52, -0.36], "lower": [0.0, -0.88, 0.46],
                          "hand": [-0.02, -0.92, 0.38], "shrug": 3.0},
                   cloth={"cape": [2.0, 4.0, 6.0], "tabard": [-6.0, -9.0], "plume": [-6.0, 5.0]},
                   grip_r=1.0, grip_l=0.50, ease="in"),
            # f5: blade drives into the target plane one frame before contact.
            self.P(5,
                   pelvis=[0.0, -0.085 * s, -0.108, 13.0, -5.0, 1.0],
                   torso=[12.0, 9.0, 1.0],
                   head=[5.0, 4.0, 0.0],
                   feet={"l": [0.170 * s, -0.280 * s, a, 0.0, 10.0],
                         "r": [-0.172 * s, 0.204 * s, a, 19.0, -18.0]},
                   arm_r={"upper": [-0.22, -0.42, 0.88], "lower": [0.02, -0.64, 0.77],
                          "blade": [0.02, -0.74, 0.67], "shrug": 13.0},
                   arm_l={"upper": [0.46, -0.20, -0.86], "lower": [0.14, -0.56, 0.30],
                          "hand": [0.08, -0.62, 0.20], "shrug": 2.0},
                   cloth={"cape": [14.0, 22.0, 30.0], "tabard": [-2.0, -3.0], "plume": [-2.0, 6.0]},
                   grip_r=1.0, grip_l=0.50, ease="in"),
            # f6: CONTACT - full lunge, torso folded over the strike, blade down-forward.
            self.P(hit,
                   pelvis=[0.0, -0.165 * s, -0.135, 18.0, 3.0, 2.0],
                   torso=[22.0, 21.0, 2.0],
                   head=[10.0, 3.0, 0.0],
                   feet={"l": [0.175 * s, -0.335 * s, a, 0.0, 8.0],
                         "r": [-0.170 * s, 0.205 * s, a, 24.0, -18.0]},
                   arm_r={"upper": [-0.08, -0.58, -0.81], "lower": [0.16, -0.94, -0.30],
                          "blade": [0.20, -0.86, -0.47], "shrug": 10.0},
                   arm_l={"upper": [0.54, 0.32, -0.78], "lower": [0.34, 0.26, -0.90],
                          "hand": [0.24, 0.16, -0.96], "shrug": 2.0},
                   cloth={"cape": [30.0, 46.0, 58.0], "tabard": [10.0, 16.0],
                          "tasset_l": 4.0, "tasset_r": 2.0, "plume": [8.0, -6.0]},
                   grip_r=1.0, grip_l=0.90, ease="in2"),
            # f8: follow-through settles low and forward, cape still flying.
            self.P(8,
                   pelvis=[0.0, -0.180 * s, -0.155, 23.0, 8.0, 3.0],
                   torso=[27.0, 28.0, 3.0],
                   head=[14.0, 4.0, 0.0],
                   feet={"l": [0.175 * s, -0.338 * s, a, 0.0, 8.0],
                         "r": [-0.170 * s, 0.205 * s, a, 28.0, -18.0]},
                   arm_r={"upper": [0.02, -0.55, -0.84], "lower": [0.36, -0.80, -0.48],
                          "blade": [0.40, -0.60, -0.70], "shrug": 5.0},
                   arm_l={"upper": [0.56, 0.38, -0.74], "lower": [0.36, 0.32, -0.88],
                          "hand": [0.26, 0.20, -0.94], "shrug": 2.0},
                   cloth={"cape": [24.0, 38.0, 50.0], "tabard": [7.0, 12.0],
                          "tasset_l": 2.0, "tasset_r": 1.0, "plume": [12.0, -8.0]},
                   grip_r=1.0, grip_l=0.85, ease="out"),
            # f11: weight begins to return to the back foot.
            self.P(11,
                   pelvis=[0.0, -0.145 * s, -0.135, 19.0, 5.0, 2.0],
                   torso=[21.0, 20.0, 2.0],
                   head=[10.0, 4.0, 0.0],
                   feet={"l": [0.175 * s, -0.330 * s, a, 0.0, 8.0],
                         "r": [-0.170 * s, 0.204 * s, a, 20.0, -17.0]},
                   arm_r={"upper": [-0.05, -0.52, -0.85], "lower": [0.22, -0.78, -0.58],
                          "blade": [0.16, -0.70, -0.70], "shrug": 5.0},
                   arm_l={"upper": [0.48, 0.05, -0.88], "lower": [0.10, -0.62, -0.78],
                          "hand": [0.06, -0.76, -0.65], "shrug": 2.0},
                   cloth={"cape": [14.0, 22.0, 32.0], "tabard": [4.0, 7.0], "plume": [6.0, -4.0]},
                   grip_r=1.0, grip_l=0.75, ease="out"),
            # f16: rise, blade drawn back along the right flank.
            self.P(16,
                   pelvis=[0.0, -0.080 * s, -0.095, 11.0, -2.0, 1.0],
                   torso=[11.0, 6.0, 1.0],
                   head=[6.0, 3.0, 0.0],
                   feet={"l": [0.170 * s, -0.255 * s, a, 0.0, 10.0],
                         "r": [-0.170 * s, 0.200 * s, a, 10.0, -17.0]},
                   arm_r={"upper": [-0.28, -0.28, -0.92], "lower": [-0.06, -0.52, -0.85],
                          "blade": [-0.12, -0.70, -0.70], "shrug": 5.0},
                   arm_l={"upper": [0.36, -0.18, -0.92], "lower": [-0.06, -0.84, 0.30],
                          "hand": [-0.06, -0.88, 0.26], "shrug": 2.0},
                   cloth={"cape": [6.0, 10.0, 14.0], "tabard": [2.0, 3.0], "plume": [2.0, -1.0]},
                   grip_r=1.0, grip_l=0.60, ease="smooth"),
            # f21: almost home.
            self.P(21,
                   pelvis=[0.0, -0.030 * s, -0.080, 6.0, -9.0, 0.0],
                   torso=[8.0, 8.0, 0.0],
                   head=[2.0, 2.0, 0.0],
                   feet={"l": [0.165 * s, -0.205 * s, a, 0.0, 12.0],
                         "r": [-0.175 * s, 0.195 * s, a, 2.0, -16.0]},
                   arm_r={"upper": [-0.33, -0.14, -0.93], "lower": [-0.09, -0.52, -0.85],
                          "blade": [-0.17, -0.73, -0.66], "shrug": 4.0},
                   arm_l={"upper": [0.34, -0.22, -0.91], "lower": [-0.08, -0.88, 0.42],
                          "hand": [-0.08, -0.91, 0.35], "shrug": 2.0},
                   cloth={"cape": [2.0, 4.0, 6.0], "tabard": [1.0, 2.0], "plume": [1.0, 0.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.guard(frames),
        ]
        return keys

    def combo_b_keys(self, frames=27):
        """Diagonal shoulder-to-hip cleave with a planted left-foot step."""
        a = self.ankle
        s = self.stance
        hit = self.attack_impact_frame
        return [
            self.guard(0),
            self.P(2,
                   pelvis=[-0.028 * s, 0.028 * s, -0.058, 1.0, -24.0, 2.0],
                   torso=[-4.0, -20.0, 4.0],
                   head=[2.0, 14.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.180 * s, 0.198 * s, a, 4.0, -18.0]},
                   arm_r={"upper": [-0.68, 0.18, 0.71], "lower": [-0.52, 0.28, 0.80],
                          "blade": [-0.46, 0.34, 0.82], "shrug": 16.0},
                   arm_l={"upper": [0.32, -0.70, -0.24], "lower": [0.0, -0.96, 0.28],
                          "hand": [-0.03, -0.98, 0.16], "shrug": 5.0},
                   cloth={"cape": [-6.0, -10.0, -14.0], "tabard": [-2.0, -4.0], "plume": [-3.0, 3.0]},
                   grip_r=1.0, grip_l=0.45, ease="out"),
            self.P(3,
                   pelvis=[-0.036 * s, 0.055 * s, -0.050, -3.0, -32.0, 3.0],
                   torso=[-8.0, -24.0, 5.0],
                   head=[2.0, 18.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.182 * s, 0.202 * s, a, 6.0, -20.0]},
                   arm_r={"upper": [-0.62, 0.30, 0.72], "lower": [-0.42, 0.38, 0.82],
                          "blade": [-0.40, 0.48, 0.78], "shrug": 18.0},
                   arm_l={"upper": [0.30, -0.76, 0.02], "lower": [0.0, -0.94, 0.34],
                          "hand": [-0.03, -0.96, 0.22], "shrug": 6.0},
                   cloth={"cape": [-9.0, -13.0, -18.0], "tabard": [-4.0, -6.0], "plume": [-5.0, 4.0]},
                   grip_r=1.0, grip_l=0.45, ease="out"),
            # f4: left foot lifts while the blade whips across the vertical.
            self.P(4,
                   pelvis=[-0.010 * s, -0.020, -0.090, 8.0, -12.0, 0.0],
                   torso=[2.0, 0.0, 0.0],
                   head=[0.0, 6.0, 0.0],
                   feet={"l": [0.170 * s, -0.235 * s, a + 0.050, 12.0, 10.0],
                         "r": [-0.178 * s, 0.202 * s, a, 13.0, -19.0]},
                   arm_r={"upper": [-0.42, -0.30, 0.86], "lower": [-0.14, -0.52, 0.84],
                          "blade": [-0.18, -0.42, 0.89], "shrug": 14.0},
                   arm_l={"upper": [0.38, -0.40, -0.52], "lower": [0.04, -0.80, 0.44],
                          "hand": [0.0, -0.88, 0.34], "shrug": 3.0},
                   cloth={"cape": [4.0, 6.0, 9.0], "tabard": [-6.0, -9.0], "plume": [-6.0, 5.0]},
                   grip_r=1.0, grip_l=0.50, ease="in"),
            self.P(5,
                   pelvis=[0.015 * s, -0.088 * s, -0.108, 12.0, -3.0, -1.0],
                   torso=[10.0, 10.0, 1.0],
                   head=[5.0, 4.0, 0.0],
                   feet={"l": [0.174 * s, -0.300 * s, a + 0.040, 4.0, 9.0],
                         "r": [-0.174 * s, 0.204 * s, a, 19.0, -19.0]},
                   arm_r={"upper": [-0.26, -0.52, 0.81], "lower": [0.02, -0.86, 0.50],
                          "blade": [0.10, -0.90, 0.42], "shrug": 12.0},
                   arm_l={"upper": [0.48, 0.06, -0.74], "lower": [0.18, -0.30, 0.42],
                          "hand": [0.12, -0.46, 0.30], "shrug": 2.0},
                   cloth={"cape": [16.0, 26.0, 36.0], "tabard": [-3.0, -5.0], "plume": [-2.0, 6.0]},
                   grip_r=1.0, grip_l=0.55, ease="in"),
            # f6: CONTACT - diagonal cut finishes low-left across the target.
            self.P(hit,
                   pelvis=[0.020 * s, -0.165 * s, -0.135, 17.0, 5.0, -3.0],
                   torso=[20.0, 26.0, -2.0],
                   head=[9.0, 5.0, 0.0],
                   feet={"l": [0.175 * s, -0.335 * s, a, 0.0, 8.0],
                         "r": [-0.170 * s, 0.205 * s, a, 24.0, -18.0]},
                   arm_r={"upper": [-0.08, -0.62, -0.78], "lower": [0.30, -0.86, -0.40],
                          "blade": [0.42, -0.72, -0.55], "shrug": 8.0},
                   arm_l={"upper": [0.56, 0.36, -0.74], "lower": [0.36, 0.30, -0.88],
                          "hand": [0.26, 0.18, -0.95], "shrug": 2.0},
                   cloth={"cape": [30.0, 46.0, 58.0], "tabard": [10.0, 16.0],
                          "tasset_l": 4.0, "tasset_r": 2.0, "plume": [8.0, -6.0]},
                   grip_r=1.0, grip_l=0.90, ease="in2"),
            self.P(8,
                   pelvis=[0.028 * s, -0.180 * s, -0.152, 21.0, 10.0, -3.0],
                   torso=[25.0, 34.0, -3.0],
                   head=[13.0, 6.0, 0.0],
                   feet={"l": [0.175 * s, -0.338 * s, a, 0.0, 8.0],
                         "r": [-0.170 * s, 0.205 * s, a, 28.0, -18.0]},
                   arm_r={"upper": [0.05, -0.55, -0.83], "lower": [0.50, -0.62, -0.60],
                          "blade": [0.62, -0.44, -0.65], "shrug": 5.0},
                   arm_l={"upper": [0.58, 0.40, -0.70], "lower": [0.38, 0.34, -0.86],
                          "hand": [0.28, 0.22, -0.93], "shrug": 2.0},
                   cloth={"cape": [24.0, 38.0, 50.0], "tabard": [7.0, 12.0],
                          "tasset_l": 2.0, "tasset_r": 1.0, "plume": [12.0, -8.0]},
                   grip_r=1.0, grip_l=0.85, ease="out"),
            self.P(11,
                   pelvis=[0.020 * s, -0.145 * s, -0.135, 17.0, 7.0, -1.0],
                   torso=[19.0, 24.0, -1.0],
                   head=[9.0, 5.0, 0.0],
                   feet={"l": [0.175 * s, -0.330 * s, a, 0.0, 8.0],
                         "r": [-0.170 * s, 0.204 * s, a, 20.0, -17.0]},
                   arm_r={"upper": [-0.02, -0.52, -0.85], "lower": [0.40, -0.72, -0.56],
                          "blade": [0.50, -0.55, -0.67], "shrug": 5.0},
                   arm_l={"upper": [0.46, 0.08, -0.88], "lower": [0.10, -0.60, -0.79],
                          "hand": [0.06, -0.74, -0.67], "shrug": 2.0},
                   cloth={"cape": [14.0, 22.0, 32.0], "tabard": [4.0, 7.0], "plume": [6.0, -4.0]},
                   grip_r=1.0, grip_l=0.75, ease="out"),
            # f16: left foot lifts back toward guard while the blade returns.
            self.P(16,
                   pelvis=[0.010 * s, -0.075 * s, -0.095, 10.0, 0.0, 0.0],
                   torso=[11.0, 9.0, 0.0],
                   head=[6.0, 3.0, 0.0],
                   feet={"l": [0.170 * s, -0.265 * s, a + 0.035, 8.0, 10.0],
                         "r": [-0.172 * s, 0.200 * s, a, 10.0, -17.0]},
                   arm_r={"upper": [-0.26, -0.30, -0.92], "lower": [-0.02, -0.56, -0.83],
                          "blade": [-0.02, -0.72, -0.69], "shrug": 5.0},
                   arm_l={"upper": [0.38, -0.14, -0.91], "lower": [-0.04, -0.82, 0.25],
                          "hand": [-0.04, -0.88, 0.22], "shrug": 2.0},
                   cloth={"cape": [7.0, 11.0, 16.0], "tabard": [2.0, 4.0], "plume": [2.0, -1.0]},
                   grip_r=1.0, grip_l=0.60, ease="smooth"),
            self.P(21,
                   pelvis=[0.004 * s, -0.028 * s, -0.080, 6.0, -8.0, 0.0],
                   torso=[8.0, 8.0, 0.0],
                   head=[2.0, 2.0, 0.0],
                   feet={"l": [0.165 * s, -0.205 * s, a, 0.0, 12.0],
                         "r": [-0.175 * s, 0.195 * s, a, 2.0, -16.0]},
                   arm_r={"upper": [-0.33, -0.14, -0.93], "lower": [-0.09, -0.52, -0.85],
                          "blade": [-0.17, -0.73, -0.66], "shrug": 4.0},
                   arm_l={"upper": [0.34, -0.22, -0.91], "lower": [-0.08, -0.88, 0.42],
                          "hand": [-0.08, -0.91, 0.35], "shrug": 2.0},
                   cloth={"cape": [2.0, 4.0, 6.0], "tabard": [1.0, 2.0], "plume": [1.0, 0.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.guard(frames),
        ]

    def combo_c_keys(self, frames=27):
        """Falling-mountain finisher: gather the full body high, drop deep."""
        a = self.ankle
        s = self.stance
        hit = self.attack_impact_frame
        return [
            self.guard(0),
            self.P(2,
                   pelvis=[0.0, 0.036 * s, -0.078, 0.0, -12.0, 0.0],
                   torso=[-4.0, -4.0, 0.0],
                   head=[0.0, 6.0, 0.0],
                   feet={"l": [0.182 * s, -0.190 * s, a, 0.0, 14.0],
                         "r": [-0.186 * s, 0.202 * s, a, 6.0, -18.0]},
                   arm_r={"upper": [-0.55, 0.10, 0.82], "lower": [-0.30, 0.30, 0.90],
                          "blade": [-0.25, 0.22, 0.94], "shrug": 16.0},
                   arm_l={"upper": [0.52, 0.08, 0.85], "lower": [-0.10, 0.25, 0.96],
                          "hand": [-0.15, 0.15, 0.98], "shrug": 16.0},
                   cloth={"cape": [-5.0, -8.0, -12.0], "tabard": [-3.0, -5.0], "plume": [-3.0, 3.0]},
                   grip_r=1.0, grip_l=0.35, ease="out"),
            self.P(3,
                   pelvis=[0.0, 0.066 * s, -0.044, -6.0, -14.0, 0.0],
                   torso=[-12.0, -6.0, 0.0],
                   head=[0.0, 8.0, 0.0],
                   feet={"l": [0.184 * s, -0.190 * s, a, 6.0, 14.0],
                         "r": [-0.188 * s, 0.204 * s, a, 10.0, -18.0]},
                   arm_r={"upper": [-0.42, 0.25, 0.87], "lower": [0.06, 0.38, 0.92],
                          "blade": [0.02, 0.32, 0.95], "shrug": 20.0},
                   arm_l={"upper": [0.48, 0.20, 0.85], "lower": [0.02, 0.30, 0.95],
                          "hand": [-0.05, 0.22, 0.97], "shrug": 18.0},
                   cloth={"cape": [-10.0, -15.0, -20.0], "tabard": [-5.0, -8.0], "plume": [-6.0, 5.0]},
                   grip_r=1.0, grip_l=0.35, ease="out"),
            self.P(4,
                   pelvis=[0.0, -0.028 * s, -0.112, 10.0, -4.0, 0.0],
                   torso=[4.0, 4.0, 0.0],
                   head=[2.0, 4.0, 0.0],
                   feet={"l": [0.186 * s, -0.245 * s, a + 0.020, 4.0, 12.0],
                         "r": [-0.184 * s, 0.204 * s, a, 14.0, -19.0]},
                   arm_r={"upper": [-0.28, -0.28, 0.92], "lower": [-0.02, -0.42, 0.91],
                          "blade": [0.04, -0.30, 0.95], "shrug": 16.0},
                   arm_l={"upper": [0.40, -0.30, 0.87], "lower": [0.02, -0.46, 0.89],
                          "hand": [0.0, -0.52, 0.85], "shrug": 14.0},
                   cloth={"cape": [2.0, 4.0, 6.0], "tabard": [-6.0, -10.0], "plume": [-6.0, 6.0]},
                   grip_r=1.0, grip_l=0.40, ease="in"),
            self.P(5,
                   pelvis=[0.0, -0.128 * s, -0.178, 18.0, 2.0, 0.0],
                   torso=[14.0, 10.0, 0.0],
                   head=[6.0, 3.0, 0.0],
                   feet={"l": [0.190 * s, -0.320 * s, a, 0.0, 11.0],
                         "r": [-0.180 * s, 0.204 * s, a, 24.0, -19.0]},
                   arm_r={"upper": [-0.18, -0.42, 0.89], "lower": [0.0, -0.66, 0.75],
                          "blade": [0.05, -0.78, 0.62], "shrug": 12.0},
                   arm_l={"upper": [0.32, -0.46, 0.83], "lower": [0.02, -0.72, 0.69],
                          "hand": [-0.02, -0.82, 0.57], "shrug": 10.0},
                   cloth={"cape": [18.0, 28.0, 38.0], "tabard": [-2.0, -4.0], "plume": [-3.0, 7.0]},
                   grip_r=1.0, grip_l=0.55, ease="in"),
            # f6: CONTACT - the whole body drops into a two-arm overhead smash.
            self.P(hit,
                   pelvis=[0.0, -0.200 * s, -0.255, 25.0, 4.0, 0.0],
                   torso=[25.0, 19.0, 0.0],
                   head=[11.0, 4.0, 0.0],
                   feet={"l": [0.194 * s, -0.342 * s, a, 0.0, 10.0],
                         "r": [-0.180 * s, 0.205 * s, a, 30.0, -20.0]},
                   arm_r={"upper": [-0.08, -0.62, -0.78], "lower": [0.12, -0.90, -0.42],
                          "blade": [0.08, -0.78, -0.62], "shrug": 6.0},
                   arm_l={"upper": [0.26, -0.60, -0.76], "lower": [-0.02, -0.86, -0.50],
                          "hand": [-0.06, -0.84, -0.54], "shrug": 6.0},
                   cloth={"cape": [40.0, 60.0, 72.0], "tabard": [14.0, 22.0],
                          "tasset_l": 5.0, "tasset_r": 4.0, "plume": [12.0, -9.0]},
                   grip_r=1.0, grip_l=0.85, ease="in2"),
            self.P(9,
                   pelvis=[0.0, -0.208 * s, -0.282, 29.0, 6.0, 0.0],
                   torso=[28.0, 23.0, 0.0],
                   head=[14.0, 4.0, 0.0],
                   feet={"l": [0.194 * s, -0.344 * s, a, 0.0, 10.0],
                         "r": [-0.180 * s, 0.205 * s, a, 32.0, -20.0]},
                   arm_r={"upper": [-0.02, -0.58, -0.81], "lower": [0.18, -0.86, -0.48],
                          "blade": [0.12, -0.68, -0.72], "shrug": 4.0},
                   arm_l={"upper": [0.26, -0.52, -0.81], "lower": [-0.03, -0.78, -0.62],
                          "hand": [-0.06, -0.76, -0.65], "shrug": 4.0},
                   cloth={"cape": [34.0, 52.0, 64.0], "tabard": [10.0, 17.0],
                          "tasset_l": 3.0, "tasset_r": 2.0, "plume": [16.0, -11.0]},
                   grip_r=1.0, grip_l=0.85, ease="out"),
            self.P(13,
                   pelvis=[0.0, -0.195 * s, -0.268, 27.0, 6.0, 0.0],
                   torso=[26.0, 21.0, 0.0],
                   head=[12.0, 4.0, 0.0],
                   feet={"l": [0.192 * s, -0.338 * s, a, 0.0, 10.0],
                         "r": [-0.180 * s, 0.204 * s, a, 27.0, -19.0]},
                   arm_r={"upper": [-0.04, -0.58, -0.81], "lower": [0.16, -0.86, -0.47],
                          "blade": [0.12, -0.70, -0.70], "shrug": 4.0},
                   arm_l={"upper": [0.30, -0.42, -0.86], "lower": [0.0, -0.60, -0.80],
                          "hand": [0.0, -0.56, -0.83], "shrug": 4.0},
                   cloth={"cape": [22.0, 36.0, 48.0], "tabard": [6.0, 10.0], "plume": [12.0, -8.0]},
                   grip_r=1.0, grip_l=0.80, ease="out"),
            self.P(18,
                   pelvis=[0.0, -0.100 * s, -0.130, 14.0, 2.0, 0.0],
                   torso=[14.0, 11.0, 0.0],
                   head=[7.0, 3.0, 0.0],
                   feet={"l": [0.186 * s, -0.285 * s, a, 0.0, 11.0],
                         "r": [-0.178 * s, 0.202 * s, a, 16.0, -18.0]},
                   arm_r={"upper": [-0.22, -0.34, -0.91], "lower": [-0.02, -0.60, -0.80],
                          "blade": [-0.02, -0.72, -0.69], "shrug": 5.0},
                   arm_l={"upper": [0.36, -0.24, -0.90], "lower": [-0.02, -0.80, 0.05],
                          "hand": [-0.04, -0.86, 0.05], "shrug": 2.0},
                   cloth={"cape": [10.0, 16.0, 22.0], "tabard": [3.0, 5.0], "plume": [5.0, -3.0]},
                   grip_r=1.0, grip_l=0.65, ease="smooth"),
            self.P(23,
                   pelvis=[0.0, -0.034 * s, -0.084, 6.0, -8.0, 0.0],
                   torso=[8.0, 8.0, 0.0],
                   head=[2.0, 2.0, 0.0],
                   feet={"l": [0.166 * s, -0.210 * s, a, 0.0, 12.0],
                         "r": [-0.176 * s, 0.196 * s, a, 3.0, -16.0]},
                   arm_r={"upper": [-0.33, -0.14, -0.93], "lower": [-0.09, -0.52, -0.85],
                          "blade": [-0.17, -0.73, -0.66], "shrug": 4.0},
                   arm_l={"upper": [0.34, -0.23, -0.91], "lower": [-0.08, -0.88, 0.40],
                          "hand": [-0.08, -0.91, 0.33], "shrug": 2.0},
                   cloth={"cape": [3.0, 5.0, 8.0], "tabard": [1.0, 2.0], "plume": [1.0, 0.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.guard(frames),
        ]

    # -- active skills --------------------------------------------------------
    def skill_moon_cleave_keys(self, frames=24):
        """Horizontal crescent cut from the right shoulder across the front."""
        a = self.ankle
        s = self.stance
        hit = 6  # impact_ticks 4 => 0.2 s
        return [
            self.guard(0),
            self.P(2,
                   pelvis=[-0.020 * s, 0.040 * s, -0.070, 2.0, -26.0, -2.0],
                   torso=[2.0, -24.0, -2.0],
                   head=[2.0, 20.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.178 * s, 0.200 * s, a, 4.0, -18.0]},
                   arm_r={"upper": [-0.70, 0.24, 0.20], "lower": [-0.56, 0.50, 0.12],
                          "blade": [-0.56, 0.80, 0.16], "shrug": 12.0},
                   arm_l={"upper": [0.36, -0.56, -0.66], "lower": [-0.06, -0.94, 0.18],
                          "hand": [-0.08, -0.97, 0.10], "shrug": 4.0},
                   cloth={"cape": [-6.0, -10.0, -14.0], "tabard": [-2.0, -4.0], "plume": [-3.0, 3.0]},
                   grip_r=1.0, grip_l=0.45, ease="out"),
            self.P(3,
                   pelvis=[-0.026 * s, 0.056 * s, -0.062, 0.0, -34.0, -3.0],
                   torso=[0.0, -30.0, -3.0],
                   head=[2.0, 26.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.180 * s, 0.202 * s, a, 6.0, -20.0]},
                   arm_r={"upper": [-0.66, 0.36, 0.26], "lower": [-0.50, 0.62, 0.16],
                          "blade": [-0.54, 0.84, 0.14], "shrug": 14.0},
                   arm_l={"upper": [0.34, -0.64, -0.60], "lower": [-0.06, -0.95, 0.14],
                          "hand": [-0.08, -0.97, 0.08], "shrug": 4.0},
                   cloth={"cape": [-9.0, -14.0, -19.0], "tabard": [-4.0, -6.0], "plume": [-5.0, 4.0]},
                   grip_r=1.0, grip_l=0.45, ease="out"),
            self.P(4,
                   pelvis=[-0.006 * s, -0.020, -0.095, 8.0, -12.0, 0.0],
                   torso=[8.0, -4.0, 0.0],
                   head=[4.0, 8.0, 0.0],
                   feet={"l": [0.170 * s, -0.215 * s, a, 0.0, 11.0],
                         "r": [-0.178 * s, 0.202 * s, a, 12.0, -19.0]},
                   arm_r={"upper": [-0.48, -0.12, 0.36], "lower": [-0.30, -0.32, 0.24],
                          "blade": [-0.26, -0.46, 0.20], "shrug": 10.0},
                   arm_l={"upper": [0.40, -0.40, -0.60], "lower": [0.0, -0.86, 0.30],
                          "hand": [0.0, -0.92, 0.22], "shrug": 3.0},
                   cloth={"cape": [2.0, 4.0, 6.0], "tabard": [-5.0, -8.0], "plume": [-5.0, 5.0]},
                   grip_r=1.0, grip_l=0.50, ease="in"),
            self.P(5,
                   pelvis=[0.012 * s, -0.095 * s, -0.118, 12.0, 0.0, 0.0],
                   torso=[13.0, 18.0, 0.0],
                   head=[6.0, 2.0, 0.0],
                   feet={"l": [0.172 * s, -0.275 * s, a, 0.0, 10.0],
                         "r": [-0.174 * s, 0.204 * s, a, 18.0, -19.0]},
                   arm_r={"upper": [-0.26, -0.56, -0.10], "lower": [0.18, -0.86, -0.02],
                          "blade": [0.48, -0.86, -0.06], "shrug": 8.0},
                   arm_l={"upper": [0.46, 0.08, -0.78], "lower": [0.20, -0.34, 0.32],
                          "hand": [0.14, -0.50, 0.26], "shrug": 2.0},
                   cloth={"cape": [16.0, 25.0, 34.0], "tabard": [-2.0, -4.0], "plume": [-2.0, 6.0]},
                   grip_r=1.0, grip_l=0.55, ease="in"),
            self.P(hit,
                   pelvis=[0.018 * s, -0.160 * s, -0.132, 14.0, 8.0, 0.0],
                   torso=[16.0, 33.0, 0.0],
                   head=[8.0, 6.0, 0.0],
                   feet={"l": [0.175 * s, -0.330 * s, a, 0.0, 8.0],
                         "r": [-0.170 * s, 0.205 * s, a, 24.0, -18.0]},
                   arm_r={"upper": [-0.10, -0.72, -0.34], "lower": [0.32, -0.86, -0.16],
                          "blade": [0.86, -0.46, -0.14], "shrug": 6.0},
                   arm_l={"upper": [0.56, 0.36, -0.72], "lower": [0.36, 0.30, -0.88],
                          "hand": [0.26, 0.18, -0.95], "shrug": 2.0},
                   cloth={"cape": [28.0, 42.0, 54.0], "tabard": [9.0, 15.0],
                          "tasset_l": 4.0, "tasset_r": 2.0, "plume": [8.0, -6.0]},
                   grip_r=1.0, grip_l=0.85, ease="in2"),
            self.P(8,
                   pelvis=[0.022 * s, -0.168 * s, -0.140, 17.0, 13.0, 0.0],
                   torso=[19.0, 39.0, 0.0],
                   head=[10.0, 8.0, 0.0],
                   feet={"l": [0.175 * s, -0.332 * s, a, 0.0, 8.0],
                         "r": [-0.170 * s, 0.205 * s, a, 26.0, -18.0]},
                   arm_r={"upper": [0.02, -0.62, -0.52], "lower": [0.48, -0.68, -0.36],
                          "blade": [0.95, 0.06, -0.24], "shrug": 4.0},
                   arm_l={"upper": [0.56, 0.40, -0.70], "lower": [0.36, 0.34, -0.86],
                          "hand": [0.28, 0.22, -0.93], "shrug": 2.0},
                   cloth={"cape": [22.0, 35.0, 46.0], "tabard": [6.0, 10.0],
                          "tasset_l": 2.0, "tasset_r": 1.0, "plume": [10.0, -7.0]},
                   grip_r=1.0, grip_l=0.80, ease="out"),
            self.P(12,
                   pelvis=[0.014 * s, -0.125 * s, -0.125, 14.0, 8.0, 0.0],
                   torso=[16.0, 27.0, 0.0],
                   head=[8.0, 6.0, 0.0],
                   feet={"l": [0.173 * s, -0.310 * s, a, 0.0, 9.0],
                         "r": [-0.170 * s, 0.202 * s, a, 18.0, -17.0]},
                   arm_r={"upper": [-0.04, -0.56, -0.76], "lower": [0.34, -0.76, -0.46],
                          "blade": [0.66, -0.42, -0.48], "shrug": 5.0},
                   arm_l={"upper": [0.46, 0.10, -0.86], "lower": [0.12, -0.50, -0.80],
                          "hand": [0.08, -0.64, -0.70], "shrug": 2.0},
                   cloth={"cape": [14.0, 22.0, 32.0], "tabard": [4.0, 7.0], "plume": [6.0, -4.0]},
                   grip_r=1.0, grip_l=0.70, ease="out"),
            self.P(17,
                   pelvis=[0.004 * s, -0.045 * s, -0.086, 7.0, -4.0, 0.0],
                   torso=[9.0, 10.0, 0.0],
                   head=[3.0, 3.0, 0.0],
                   feet={"l": [0.168 * s, -0.230 * s, a, 0.0, 11.0],
                         "r": [-0.174 * s, 0.198 * s, a, 6.0, -17.0]},
                   arm_r={"upper": [-0.30, -0.28, -0.90], "lower": [-0.04, -0.56, -0.83],
                          "blade": [-0.06, -0.72, -0.69], "shrug": 4.0},
                   arm_l={"upper": [0.36, -0.18, -0.91], "lower": [-0.07, -0.87, 0.34],
                          "hand": [-0.07, -0.90, 0.27], "shrug": 2.0},
                   cloth={"cape": [6.0, 10.0, 14.0], "tabard": [2.0, 3.0], "plume": [2.0, -1.0]},
                   grip_r=1.0, grip_l=0.60, ease="smooth"),
            self.guard(frames),
        ]

    def skill_half_moon_keys(self, frames=27):
        """Wide 230-degree low sweep: long coil, explosive release at f20."""
        a = self.ankle
        s = self.stance
        hit = 20  # impact_ticks 13 => 0.65 s
        return [
            self.guard(0),
            self.P(4,
                   pelvis=[-0.030 * s, 0.040 * s, -0.085, 4.0, -28.0, -2.0],
                   torso=[6.0, -26.0, -3.0],
                   head=[3.0, 22.0, 0.0],
                   feet={"l": [0.168 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.182 * s, 0.204 * s, a, 6.0, -20.0]},
                   arm_r={"upper": [-0.72, 0.22, 0.10], "lower": [-0.56, 0.52, -0.02],
                          "blade": [-0.52, 0.84, 0.06], "shrug": 10.0},
                   arm_l={"upper": [0.34, -0.70, -0.30], "lower": [-0.04, -0.96, 0.14],
                          "hand": [-0.06, -0.98, 0.08], "shrug": 5.0},
                   cloth={"cape": [-7.0, -11.0, -15.0], "tabard": [-3.0, -5.0], "plume": [-4.0, 3.5]},
                   grip_r=1.0, grip_l=0.45, ease="out"),
            self.P(10,
                   pelvis=[-0.042 * s, 0.060 * s, -0.115, 2.0, -40.0, -4.0],
                   torso=[4.0, -38.0, -5.0],
                   head=[2.0, 32.0, 0.0],
                   feet={"l": [0.172 * s, -0.190 * s, a, 0.0, 13.0],
                         "r": [-0.188 * s, 0.208 * s, a, 9.0, -24.0]},
                   arm_r={"upper": [-0.68, 0.36, -0.06], "lower": [-0.52, 0.64, -0.18],
                          "blade": [-0.50, 0.82, -0.26], "shrug": 8.0},
                   arm_l={"upper": [0.30, -0.78, -0.24], "lower": [-0.05, -0.96, 0.10],
                          "hand": [-0.08, -0.98, 0.04], "shrug": 6.0},
                   cloth={"cape": [-10.0, -16.0, -22.0], "tabard": [-5.0, -8.0], "plume": [-6.0, 5.0]},
                   grip_r=1.0, grip_l=0.40, ease="out"),
            self.P(15,
                   pelvis=[-0.040 * s, 0.055 * s, -0.120, 2.0, -42.0, -4.0],
                   torso=[4.0, -40.0, -5.0],
                   head=[2.0, 34.0, 0.0],
                   feet={"l": [0.172 * s, -0.190 * s, a, 0.0, 13.0],
                         "r": [-0.190 * s, 0.210 * s, a, 10.0, -24.0]},
                   arm_r={"upper": [-0.66, 0.42, -0.08], "lower": [-0.50, 0.68, -0.20],
                          "blade": [-0.48, 0.82, -0.30], "shrug": 8.0},
                   arm_l={"upper": [0.30, -0.78, -0.22], "lower": [-0.05, -0.96, 0.10],
                          "hand": [-0.08, -0.98, 0.04], "shrug": 6.0},
                   cloth={"cape": [-8.0, -13.0, -18.0], "tabard": [-4.0, -6.0], "plume": [-5.0, 4.0]},
                   grip_r=1.0, grip_l=0.40, ease="linear"),
            # f17-19: the blade whips around the body in a wide, low crescent.
            self.P(17,
                   pelvis=[-0.010 * s, -0.040 * s, -0.135, 8.0, -16.0, 0.0],
                   torso=[10.0, -10.0, 0.0],
                   head=[4.0, 12.0, 0.0],
                   feet={"l": [0.175 * s, -0.240 * s, a, 0.0, 11.0],
                         "r": [-0.180 * s, 0.206 * s, a, 16.0, -22.0]},
                   arm_r={"upper": [-0.48, -0.14, -0.60], "lower": [-0.20, -0.52, -0.60],
                          "blade": [-0.10, -0.72, -0.60], "shrug": 8.0},
                   arm_l={"upper": [0.42, -0.42, -0.62], "lower": [0.0, -0.84, 0.24],
                          "hand": [0.0, -0.90, 0.16], "shrug": 4.0},
                   cloth={"cape": [6.0, 10.0, 14.0], "tabard": [-5.0, -8.0], "plume": [-4.0, 6.0]},
                   grip_r=1.0, grip_l=0.50, ease="in"),
            self.P(19,
                   pelvis=[0.010 * s, -0.125 * s, -0.155, 13.0, -2.0, 0.0],
                   torso=[15.0, 16.0, 0.0],
                   head=[7.0, 4.0, 0.0],
                   feet={"l": [0.176 * s, -0.310 * s, a, 0.0, 9.0],
                         "r": [-0.176 * s, 0.208 * s, a, 22.0, -20.0]},
                   arm_r={"upper": [-0.24, -0.62, -0.60], "lower": [0.14, -0.92, -0.26],
                          "blade": [0.42, -0.90, -0.28], "shrug": 7.0},
                   arm_l={"upper": [0.52, 0.20, -0.76], "lower": [0.28, 0.08, -0.92],
                          "hand": [0.20, -0.04, -0.94], "shrug": 2.0},
                   cloth={"cape": [20.0, 31.0, 42.0], "tabard": [2.0, 2.0], "plume": [2.0, 7.0]},
                   grip_r=1.0, grip_l=0.65, ease="in"),
            self.P(hit,
                   pelvis=[0.022 * s, -0.175 * s, -0.165, 16.0, 8.0, 0.0],
                   torso=[18.0, 36.0, 0.0],
                   head=[9.0, 6.0, 0.0],
                   feet={"l": [0.178 * s, -0.340 * s, a, 0.0, 8.0],
                         "r": [-0.174 * s, 0.210 * s, a, 27.0, -20.0]},
                   arm_r={"upper": [-0.08, -0.70, -0.62], "lower": [0.36, -0.86, -0.28],
                          "blade": [0.88, -0.34, -0.28], "shrug": 6.0},
                   arm_l={"upper": [0.56, 0.40, -0.70], "lower": [0.36, 0.32, -0.88],
                          "hand": [0.26, 0.20, -0.94], "shrug": 2.0},
                   cloth={"cape": [32.0, 48.0, 62.0], "tabard": [10.0, 17.0],
                          "tasset_l": 4.0, "tasset_r": 3.0, "plume": [9.0, -7.0]},
                   grip_r=1.0, grip_l=0.85, ease="in2"),
            self.P(22,
                   pelvis=[0.026 * s, -0.180 * s, -0.170, 19.0, 13.0, 0.0],
                   torso=[21.0, 43.0, 0.0],
                   head=[11.0, 8.0, 0.0],
                   feet={"l": [0.178 * s, -0.342 * s, a, 0.0, 8.0],
                         "r": [-0.174 * s, 0.210 * s, a, 30.0, -20.0]},
                   arm_r={"upper": [0.04, -0.62, -0.66], "lower": [0.52, -0.68, -0.38],
                          "blade": [0.92, 0.20, -0.32], "shrug": 4.0},
                   arm_l={"upper": [0.56, 0.42, -0.68], "lower": [0.36, 0.34, -0.86],
                          "hand": [0.28, 0.22, -0.93], "shrug": 2.0},
                   cloth={"cape": [24.0, 38.0, 50.0], "tabard": [6.0, 11.0],
                          "tasset_l": 2.0, "tasset_r": 1.0, "plume": [12.0, -8.0]},
                   grip_r=1.0, grip_l=0.80, ease="out"),
            self.P(25,
                   pelvis=[0.010 * s, -0.080 * s, -0.100, 10.0, 0.0, 0.0],
                   torso=[11.0, 10.0, 0.0],
                   head=[5.0, 3.0, 0.0],
                   feet={"l": [0.170 * s, -0.255 * s, a, 0.0, 10.0],
                         "r": [-0.172 * s, 0.202 * s, a, 10.0, -18.0]},
                   arm_r={"upper": [-0.24, -0.32, -0.90], "lower": [0.02, -0.54, -0.84],
                          "blade": [0.08, -0.70, -0.71], "shrug": 5.0},
                   arm_l={"upper": [0.38, -0.10, -0.92], "lower": [-0.04, -0.82, 0.14],
                          "hand": [-0.06, -0.90, 0.10], "shrug": 2.0},
                   cloth={"cape": [12.0, 19.0, 27.0], "tabard": [3.0, 5.0], "plume": [4.0, -2.0]},
                   grip_r=1.0, grip_l=0.65, ease="smooth"),
            self.guard(frames),
        ]

    def skill_pierce_thrust_keys(self, frames=21):
        """Chambered straight thrust: contact held at f14."""
        a = self.ankle
        s = self.stance
        hit = 14  # impact_ticks 9 => 0.45 s
        return [
            self.guard(0),
            self.P(4,
                   pelvis=[-0.020 * s, 0.040 * s, -0.105, 4.0, -24.0, 0.0],
                   torso=[6.0, -26.0, 0.0],
                   head=[3.0, 20.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.180 * s, 0.200 * s, a, 6.0, -18.0]},
                   arm_r={"upper": [-0.36, 0.28, -0.89], "lower": [-0.10, 0.32, -0.94],
                          "blade": [0.04, -0.98, 0.10], "shrug": 5.0},
                   arm_l={"upper": [0.34, -0.74, -0.20], "lower": [-0.02, -0.97, 0.16],
                          "hand": [-0.04, -0.98, 0.10], "shrug": 5.0},
                   cloth={"cape": [-6.0, -9.0, -12.0], "tabard": [-2.0, -4.0], "plume": [-3.0, 2.5]},
                   grip_r=1.0, grip_l=0.50, ease="out"),
            self.P(10,
                   pelvis=[-0.028 * s, 0.056 * s, -0.128, 3.0, -32.0, 0.0],
                   torso=[5.0, -32.0, 0.0],
                   head=[2.0, 26.0, 0.0],
                   feet={"l": [0.166 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.186 * s, 0.204 * s, a, 9.0, -20.0]},
                   arm_r={"upper": [-0.38, 0.34, -0.86], "lower": [-0.12, 0.38, -0.92],
                          "blade": [0.02, -0.995, 0.06], "shrug": 4.0},
                   arm_l={"upper": [0.32, -0.78, -0.16], "lower": [-0.02, -0.98, 0.12],
                          "hand": [-0.04, -0.99, 0.06], "shrug": 6.0},
                   cloth={"cape": [-8.0, -12.0, -16.0], "tabard": [-4.0, -6.0], "plume": [-4.0, 3.0]},
                   grip_r=1.0, grip_l=0.50, ease="smooth"),
            self.P(12,
                   pelvis=[0.0, -0.045 * s, -0.110, 11.0, -12.0, 0.0],
                   torso=[12.0, 0.0, 0.0],
                   head=[5.0, 10.0, 0.0],
                   feet={"l": [0.170 * s, -0.250 * s, a + 0.020, 6.0, 11.0],
                         "r": [-0.178 * s, 0.204 * s, a, 14.0, -19.0]},
                   arm_r={"upper": [-0.24, -0.70, -0.52], "lower": [-0.02, -0.98, -0.10],
                          "blade": [0.02, -0.995, -0.02], "shrug": 7.0},
                   arm_l={"upper": [0.42, -0.42, -0.66], "lower": [0.06, -0.80, 0.14],
                          "hand": [0.04, -0.90, 0.08], "shrug": 3.0},
                   cloth={"cape": [12.0, 18.0, 24.0], "tabard": [-2.0, -3.0], "plume": [-2.0, 5.0]},
                   grip_r=1.0, grip_l=0.55, ease="in"),
            self.P(hit,
                   pelvis=[0.0, -0.215 * s, -0.145, 18.0, 4.0, 0.0],
                   torso=[20.0, 22.0, 0.0],
                   head=[9.0, 4.0, 0.0],
                   feet={"l": [0.178 * s, -0.360 * s, a, 0.0, 8.0],
                         "r": [-0.174 * s, 0.215 * s, a, 28.0, -18.0]},
                   arm_r={"upper": [-0.10, -0.94, -0.10], "lower": [0.02, -0.995, 0.02],
                          "blade": [0.03, -0.997, -0.06], "shrug": 10.0},
                   arm_l={"upper": [0.56, 0.36, -0.72], "lower": [0.36, 0.30, -0.88],
                          "hand": [0.26, 0.18, -0.95], "shrug": 2.0},
                   cloth={"cape": [36.0, 52.0, 66.0], "tabard": [11.0, 18.0],
                          "tasset_l": 4.0, "tasset_r": 2.0, "plume": [9.0, -7.0]},
                   grip_r=1.0, grip_l=0.90, ease="in2"),
            self.P(17,
                   pelvis=[0.0, -0.160 * s, -0.130, 15.0, 2.0, 0.0],
                   torso=[16.0, 16.0, 0.0],
                   head=[8.0, 4.0, 0.0],
                   feet={"l": [0.178 * s, -0.350 * s, a, 0.0, 8.0],
                         "r": [-0.174 * s, 0.212 * s, a, 22.0, -18.0]},
                   arm_r={"upper": [-0.16, -0.80, -0.54], "lower": [0.08, -0.96, -0.20],
                          "blade": [0.06, -0.96, -0.24], "shrug": 8.0},
                   arm_l={"upper": [0.50, 0.16, -0.82], "lower": [0.22, -0.20, -0.90],
                          "hand": [0.16, -0.32, -0.90], "shrug": 2.0},
                   cloth={"cape": [22.0, 34.0, 46.0], "tabard": [6.0, 10.0], "plume": [8.0, -5.0]},
                   grip_r=1.0, grip_l=0.80, ease="out"),
            self.P(19,
                   pelvis=[0.0, -0.070 * s, -0.100, 9.0, -4.0, 0.0],
                   torso=[10.0, 8.0, 0.0],
                   head=[4.0, 3.0, 0.0],
                   feet={"l": [0.172 * s, -0.260 * s, a, 0.0, 10.0],
                         "r": [-0.174 * s, 0.202 * s, a, 10.0, -17.0]},
                   arm_r={"upper": [-0.30, -0.32, -0.91], "lower": [-0.06, -0.54, -0.84],
                          "blade": [-0.08, -0.72, -0.68], "shrug": 4.0},
                   arm_l={"upper": [0.38, -0.14, -0.92], "lower": [-0.06, -0.84, 0.30],
                          "hand": [-0.06, -0.88, 0.24], "shrug": 2.0},
                   cloth={"cape": [8.0, 13.0, 18.0], "tabard": [3.0, 5.0], "plume": [2.0, -1.0]},
                   grip_r=1.0, grip_l=0.60, ease="smooth"),
            self.guard(frames),
        ]

    def skill_fire_sword_keys(self, frames=21):
        """Blazing-edge imbue: lift the blade, then drive fire down through it."""
        a = self.ankle
        s = self.stance
        hit = 12  # impact_ticks 8 => 0.4 s
        return [
            self.guard(0),
            self.P(4,
                   pelvis=[0.0, 0.010, -0.060, 2.0, -14.0, 0.0],
                   torso=[2.0, -6.0, 0.0],
                   head=[0.0, 8.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.176 * s, 0.198 * s, a, 4.0, -16.0]},
                   arm_r={"upper": [-0.40, -0.20, 0.50], "lower": [-0.20, -0.30, 0.87],
                          "blade": [-0.14, 0.10, 0.98], "shrug": 12.0},
                   arm_l={"upper": [0.38, -0.46, -0.66], "lower": [-0.20, -0.82, 0.38],
                          "hand": [-0.26, -0.84, 0.32], "shrug": 6.0},
                   cloth={"cape": [-3.0, -5.0, -7.0], "tabard": [-1.0, -2.0], "plume": [-2.0, 2.0]},
                   grip_r=1.0, grip_l=0.40, ease="out"),
            self.P(7,
                   pelvis=[0.0, 0.040 * s, -0.050, -2.0, -20.0, -1.0],
                   torso=[-8.0, -12.0, -1.0],
                   head=[2.0, 12.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.176 * s, 0.202 * s, a, 6.0, -18.0]},
                   arm_r={"upper": [-0.36, 0.20, 0.84], "lower": [-0.04, 0.32, 0.94],
                          "blade": [0.02, 0.30, 0.95], "shrug": 16.0},
                   arm_l={"upper": [0.34, -0.70, 0.16], "lower": [-0.10, -0.88, 0.40],
                          "hand": [-0.14, -0.90, 0.32], "shrug": 8.0},
                   cloth={"cape": [-7.0, -10.0, -14.0], "tabard": [-3.0, -5.0], "plume": [-4.0, 3.0]},
                   grip_r=1.0, grip_l=0.40, ease="out"),
            self.P(10,
                   pelvis=[0.0, -0.040 * s, -0.090, 8.0, -8.0, 0.0],
                   torso=[6.0, 2.0, 0.0],
                   head=[2.0, 4.0, 0.0],
                   feet={"l": [0.168 * s, -0.225 * s, a, 0.0, 11.0],
                         "r": [-0.174 * s, 0.202 * s, a, 13.0, -18.0]},
                   arm_r={"upper": [-0.24, -0.30, 0.92], "lower": [-0.02, -0.46, 0.89],
                          "blade": [0.04, -0.42, 0.91], "shrug": 14.0},
                   arm_l={"upper": [0.38, -0.50, -0.30], "lower": [0.0, -0.84, 0.42],
                          "hand": [-0.02, -0.90, 0.34], "shrug": 4.0},
                   cloth={"cape": [4.0, 7.0, 10.0], "tabard": [-4.0, -6.0], "plume": [-4.0, 4.0]},
                   grip_r=1.0, grip_l=0.45, ease="in"),
            self.P(11,
                   pelvis=[0.0, -0.100 * s, -0.112, 12.0, -2.0, 0.0],
                   torso=[12.0, 10.0, 0.0],
                   head=[5.0, 4.0, 0.0],
                   feet={"l": [0.172 * s, -0.280 * s, a, 0.0, 10.0],
                         "r": [-0.172 * s, 0.204 * s, a, 19.0, -18.0]},
                   arm_r={"upper": [-0.18, -0.48, 0.86], "lower": [0.02, -0.72, 0.69],
                          "blade": [0.06, -0.76, 0.64], "shrug": 11.0},
                   arm_l={"upper": [0.46, -0.24, -0.70], "lower": [0.12, -0.62, 0.32],
                          "hand": [0.08, -0.72, 0.24], "shrug": 3.0},
                   cloth={"cape": [14.0, 22.0, 30.0], "tabard": [-1.0, -2.0], "plume": [-2.0, 6.0]},
                   grip_r=1.0, grip_l=0.50, ease="in"),
            self.P(hit,
                   pelvis=[0.0, -0.160 * s, -0.140, 17.0, 3.0, 2.0],
                   torso=[20.0, 21.0, 2.0],
                   head=[9.0, 4.0, 0.0],
                   feet={"l": [0.176 * s, -0.330 * s, a, 0.0, 8.0],
                         "r": [-0.170 * s, 0.205 * s, a, 25.0, -18.0]},
                   arm_r={"upper": [-0.10, -0.56, -0.82], "lower": [0.12, -0.95, -0.28],
                          "blade": [0.10, -0.86, -0.50], "shrug": 9.0},
                   arm_l={"upper": [0.54, 0.32, -0.78], "lower": [0.34, 0.26, -0.90],
                          "hand": [0.24, 0.16, -0.96], "shrug": 2.0},
                   cloth={"cape": [30.0, 46.0, 58.0], "tabard": [10.0, 16.0],
                          "tasset_l": 4.0, "tasset_r": 2.0, "plume": [8.0, -6.0]},
                   grip_r=1.0, grip_l=0.88, ease="in2"),
            self.P(15,
                   pelvis=[0.0, -0.120 * s, -0.130, 15.0, 1.0, 1.0],
                   torso=[16.0, 16.0, 1.0],
                   head=[8.0, 4.0, 0.0],
                   feet={"l": [0.176 * s, -0.328 * s, a, 0.0, 8.0],
                         "r": [-0.170 * s, 0.204 * s, a, 20.0, -18.0]},
                   arm_r={"upper": [-0.10, -0.54, -0.84], "lower": [0.14, -0.90, -0.40],
                          "blade": [0.12, -0.78, -0.61], "shrug": 7.0},
                   arm_l={"upper": [0.50, 0.16, -0.84], "lower": [0.20, -0.24, -0.94],
                          "hand": [0.14, -0.36, -0.92], "shrug": 2.0},
                   cloth={"cape": [18.0, 28.0, 38.0], "tabard": [5.0, 9.0], "plume": [5.0, -3.0]},
                   grip_r=1.0, grip_l=0.80, ease="out"),
            self.P(18,
                   pelvis=[0.0, -0.055 * s, -0.090, 8.0, -6.0, 0.0],
                   torso=[9.0, 8.0, 0.0],
                   head=[3.0, 2.0, 0.0],
                   feet={"l": [0.168 * s, -0.235 * s, a, 0.0, 11.0],
                         "r": [-0.174 * s, 0.200 * s, a, 8.0, -17.0]},
                   arm_r={"upper": [-0.31, -0.24, -0.92], "lower": [-0.06, -0.54, -0.84],
                          "blade": [-0.10, -0.72, -0.68], "shrug": 4.0},
                   arm_l={"upper": [0.36, -0.20, -0.91], "lower": [-0.07, -0.87, 0.36],
                          "hand": [-0.07, -0.90, 0.29], "shrug": 2.0},
                   cloth={"cape": [7.0, 11.0, 16.0], "tabard": [2.0, 3.0], "plume": [2.0, -1.0]},
                   grip_r=1.0, grip_l=0.60, ease="smooth"),
            self.guard(frames),
        ]

    def skill_wild_charge_keys(self, frames=21):
        """In-place shoulder rush; the server translates the root during the dash."""
        a = self.ankle
        s = self.stance
        hit = 12  # 8 ticks of dash travel before the shoulder lands
        return [
            self.guard(0),
            self.P(3,
                   pelvis=[0.0, 0.050 * s, -0.130, 10.0, -18.0, 0.0],
                   torso=[12.0, -14.0, 0.0],
                   head=[4.0, 14.0, 0.0],
                   feet={"l": [0.165 * s, -0.180 * s, a, 0.0, 12.0],
                         "r": [-0.178 * s, 0.215 * s, a, 16.0, -18.0]},
                   arm_r={"upper": [-0.44, 0.30, -0.84], "lower": [-0.28, 0.34, -0.90],
                          "blade": [-0.30, 0.52, -0.80], "shrug": 4.0},
                   arm_l={"upper": [0.30, -0.55, -0.78], "lower": [-0.30, -0.86, -0.26],
                          "hand": [-0.42, -0.86, -0.20], "shrug": 6.0},
                   cloth={"cape": [-8.0, -12.0, -16.0], "tabard": [-4.0, -6.0], "plume": [-4.0, 3.0]},
                   grip_r=1.0, grip_l=0.85, ease="out"),
            self.P(5,
                   pelvis=[0.0, -0.030, -0.165, 24.0, -10.0, 0.0],
                   torso=[20.0, -2.0, 2.0],
                   head=[10.0, 8.0, 0.0],
                   feet={"l": [0.165 * s, -0.290 * s, a + 0.055, 10.0, 10.0],
                         "r": [-0.170 * s, 0.250 * s, a + 0.020, 26.0, -18.0]},
                   arm_r={"upper": [-0.40, 0.46, -0.76], "lower": [-0.26, 0.50, -0.82],
                          "blade": [-0.28, 0.64, -0.72], "shrug": 4.0},
                   arm_l={"upper": [0.10, -0.48, -0.60], "lower": [-0.54, -0.78, 0.12],
                          "hand": [-0.60, -0.78, 0.14], "shrug": 10.0},
                   cloth={"cape": [20.0, 32.0, 44.0], "tabard": [8.0, 12.0], "tasset_l": 3.0, "tasset_r": 2.0, "plume": [7.0, -5.0]},
                   grip_r=1.0, grip_l=0.90, ease="in"),
            self.P(8,
                   pelvis=[0.0, -0.070, -0.175, 27.0, -8.0, 0.0],
                   torso=[23.0, 0.0, 2.0],
                   head=[11.0, 6.0, 0.0],
                   feet={"l": [0.165 * s, -0.250 * s, a + 0.020, 8.0, 10.0],
                         "r": [-0.170 * s, 0.285 * s, a + 0.065, 20.0, -18.0]},
                   arm_r={"upper": [-0.42, 0.50, -0.74], "lower": [-0.28, 0.54, -0.80],
                          "blade": [-0.30, 0.66, -0.70], "shrug": 4.0},
                   arm_l={"upper": [0.08, -0.50, -0.54], "lower": [-0.56, -0.82, 0.10],
                          "hand": [-0.62, -0.80, 0.12], "shrug": 12.0},
                   cloth={"cape": [26.0, 40.0, 52.0], "tabard": [9.0, 14.0], "tasset_l": 3.0, "tasset_r": 2.0, "plume": [9.0, -6.0]},
                   grip_r=1.0, grip_l=0.90, ease="linear"),
            # f12: CONTACT - left shoulder rams through, legs braced wide.
            self.P(hit,
                   pelvis=[0.0, -0.120 * s, -0.190, 30.0, -4.0, 0.0],
                   torso=[25.0, 4.0, 2.0],
                   head=[13.0, 6.0, 0.0],
                   feet={"l": [0.180 * s, -0.350 * s, a, 0.0, 10.0],
                         "r": [-0.178 * s, 0.245 * s, a, 34.0, -20.0]},
                   arm_r={"upper": [-0.44, 0.52, -0.74], "lower": [-0.30, 0.56, -0.80],
                          "blade": [-0.32, 0.66, -0.70], "shrug": 4.0},
                   arm_l={"upper": [0.06, -0.54, -0.50], "lower": [-0.60, -0.82, 0.08],
                          "hand": [-0.66, -0.78, 0.10], "shrug": 14.0},
                   cloth={"cape": [38.0, 56.0, 70.0], "tabard": [12.0, 19.0], "tasset_l": 4.0, "tasset_r": 3.0, "plume": [10.0, -8.0]},
                   grip_r=1.0, grip_l=0.95, ease="in2"),
            self.P(15,
                   pelvis=[0.0, -0.090 * s, -0.170, 24.0, -6.0, 0.0],
                   torso=[19.0, 4.0, 1.0],
                   head=[9.0, 5.0, 0.0],
                   feet={"l": [0.178 * s, -0.340 * s, a, 0.0, 10.0],
                         "r": [-0.176 * s, 0.238 * s, a, 24.0, -19.0]},
                   arm_r={"upper": [-0.40, 0.40, -0.82], "lower": [-0.26, 0.42, -0.88],
                          "blade": [-0.28, 0.56, -0.78], "shrug": 4.0},
                   arm_l={"upper": [0.14, -0.42, -0.76], "lower": [-0.42, -0.80, 0.24],
                          "hand": [-0.46, -0.82, 0.22], "shrug": 8.0},
                   cloth={"cape": [22.0, 34.0, 46.0], "tabard": [7.0, 11.0], "plume": [6.0, -4.0]},
                   grip_r=1.0, grip_l=0.85, ease="out"),
            self.P(18,
                   pelvis=[0.0, -0.045 * s, -0.105, 11.0, -8.0, 0.0],
                   torso=[12.0, 4.0, 0.0],
                   head=[5.0, 3.0, 0.0],
                   feet={"l": [0.170 * s, -0.270 * s, a, 0.0, 11.0],
                         "r": [-0.174 * s, 0.210 * s, a, 10.0, -17.0]},
                   arm_r={"upper": [-0.36, 0.02, -0.92], "lower": [-0.12, -0.20, -0.96],
                          "blade": [-0.16, -0.42, -0.88], "shrug": 4.0},
                   arm_l={"upper": [0.32, -0.30, -0.88], "lower": [-0.14, -0.84, 0.34],
                          "hand": [-0.16, -0.88, 0.28], "shrug": 4.0},
                   cloth={"cape": [10.0, 16.0, 22.0], "tabard": [3.0, 5.0], "plume": [3.0, -2.0]},
                   grip_r=1.0, grip_l=0.70, ease="smooth"),
            self.guard(frames),
        ]

    def skill_sky_cleave_keys(self, frames=39):
        """Sky-splitting cleave: two-hand gather, long apex, deep contact at f26."""
        a = self.ankle
        s = self.stance
        hit = 26  # impact_ticks 17 => 0.85 s
        return [
            self.guard(0),
            self.P(6,
                   pelvis=[0.0, 0.036 * s, -0.075, 0.0, -12.0, 0.0],
                   torso=[-4.0, -4.0, 0.0],
                   head=[0.0, 6.0, 0.0],
                   feet={"l": [0.182 * s, -0.190 * s, a, 0.0, 14.0],
                         "r": [-0.186 * s, 0.202 * s, a, 6.0, -18.0]},
                   arm_r={"upper": [-0.55, 0.10, 0.82], "lower": [-0.30, 0.30, 0.90],
                          "blade": [-0.25, 0.22, 0.94], "shrug": 16.0},
                   arm_l={"upper": [0.52, 0.08, 0.85], "lower": [-0.10, 0.25, 0.96],
                          "hand": [-0.15, 0.15, 0.98], "shrug": 16.0},
                   cloth={"cape": [-5.0, -8.0, -12.0], "tabard": [-3.0, -5.0], "plume": [-3.0, 3.0]},
                   grip_r=1.0, grip_l=0.35, ease="out"),
            self.P(12,
                   pelvis=[0.0, 0.070 * s, -0.040, -7.0, -14.0, 0.0],
                   torso=[-13.0, -6.0, 0.0],
                   head=[0.0, 8.0, 0.0],
                   feet={"l": [0.190 * s, -0.190 * s, a, 8.0, 14.0],
                         "r": [-0.192 * s, 0.204 * s, a, 12.0, -18.0]},
                   arm_r={"upper": [-0.42, 0.26, 0.87], "lower": [0.06, 0.38, 0.92],
                          "blade": [0.02, 0.34, 0.94], "shrug": 21.0},
                   arm_l={"upper": [0.46, 0.22, 0.86], "lower": [0.02, 0.30, 0.95],
                          "hand": [-0.05, 0.22, 0.97], "shrug": 19.0},
                   cloth={"cape": [-11.0, -16.0, -22.0], "tabard": [-5.0, -8.0], "plume": [-6.0, 5.0]},
                   grip_r=1.0, grip_l=0.35, ease="out"),
            self.P(17,
                   pelvis=[0.0, 0.078 * s, -0.036, -8.0, -15.0, 0.0],
                   torso=[-14.0, -7.0, 0.0],
                   head=[0.0, 9.0, 0.0],
                   feet={"l": [0.192 * s, -0.190 * s, a, 10.0, 14.0],
                         "r": [-0.192 * s, 0.204 * s, a, 14.0, -18.0]},
                   arm_r={"upper": [-0.40, 0.29, 0.87], "lower": [0.07, 0.40, 0.91],
                          "blade": [0.03, 0.36, 0.93], "shrug": 22.0},
                   arm_l={"upper": [0.46, 0.24, 0.85], "lower": [0.02, 0.32, 0.95],
                          "hand": [-0.05, 0.24, 0.97], "shrug": 20.0},
                   cloth={"cape": [-12.0, -18.0, -24.0], "tabard": [-6.0, -9.0], "plume": [-7.0, 6.0]},
                   grip_r=1.0, grip_l=0.35, ease="linear"),
            self.P(21,
                   pelvis=[0.0, -0.020 * s, -0.110, 10.0, -5.0, 0.0],
                   torso=[4.0, 1.0, 0.0],
                   head=[2.0, 4.0, 0.0],
                   feet={"l": [0.190 * s, -0.250 * s, a + 0.022, 4.0, 12.0],
                         "r": [-0.188 * s, 0.206 * s, a, 15.0, -19.0]},
                   arm_r={"upper": [-0.28, -0.28, 0.92], "lower": [-0.02, -0.42, 0.91],
                          "blade": [0.04, -0.32, 0.95], "shrug": 17.0},
                   arm_l={"upper": [0.40, -0.30, 0.87], "lower": [0.02, -0.46, 0.89],
                          "hand": [0.0, -0.52, 0.85], "shrug": 15.0},
                   cloth={"cape": [2.0, 4.0, 6.0], "tabard": [-6.0, -10.0], "plume": [-6.0, 6.0]},
                   grip_r=1.0, grip_l=0.40, ease="in"),
            self.P(24,
                   pelvis=[0.0, -0.130 * s, -0.185, 19.0, 0.0, 0.0],
                   torso=[17.0, 11.0, 0.0],
                   head=[7.0, 3.0, 0.0],
                   feet={"l": [0.196 * s, -0.325 * s, a, 0.0, 11.0],
                         "r": [-0.184 * s, 0.206 * s, a, 25.0, -19.0]},
                   arm_r={"upper": [-0.18, -0.44, 0.88], "lower": [0.0, -0.68, 0.73],
                          "blade": [0.05, -0.80, 0.60], "shrug": 12.0},
                   arm_l={"upper": [0.32, -0.48, 0.82], "lower": [0.02, -0.74, 0.67],
                          "hand": [-0.02, -0.84, 0.54], "shrug": 10.0},
                   cloth={"cape": [20.0, 31.0, 42.0], "tabard": [-2.0, -4.0], "plume": [-3.0, 7.0]},
                   grip_r=1.0, grip_l=0.55, ease="in"),
            self.P(25,
                   pelvis=[0.0, -0.170 * s, -0.205, 23.0, 2.0, 0.0],
                   torso=[21.0, 15.0, 0.0],
                   head=[9.0, 3.0, 0.0],
                   feet={"l": [0.200 * s, -0.340 * s, a, 0.0, 10.0],
                         "r": [-0.182 * s, 0.206 * s, a, 29.0, -20.0]},
                   arm_r={"upper": [-0.14, -0.54, 0.83], "lower": [0.04, -0.82, 0.57],
                          "blade": [0.06, -0.90, 0.42], "shrug": 10.0},
                   arm_l={"upper": [0.28, -0.56, 0.78], "lower": [0.0, -0.86, 0.50],
                          "hand": [-0.02, -0.92, 0.38], "shrug": 8.0},
                   cloth={"cape": [36.0, 54.0, 68.0], "tabard": [4.0, 6.0], "plume": [4.0, -2.0]},
                   grip_r=1.0, grip_l=0.75, ease="in2"),
            self.P(hit,
                   pelvis=[0.0, -0.215 * s, -0.250, 27.0, 5.0, 0.0],
                   torso=[26.0, 20.0, 0.0],
                   head=[12.0, 4.0, 0.0],
                   feet={"l": [0.200 * s, -0.355 * s, a, 0.0, 10.0],
                         "r": [-0.182 * s, 0.208 * s, a, 32.0, -20.0]},
                   arm_r={"upper": [-0.08, -0.60, -0.80], "lower": [0.12, -0.92, -0.37],
                          "blade": [0.08, -0.82, -0.56], "shrug": 7.0},
                   arm_l={"upper": [0.28, -0.58, -0.76], "lower": [-0.02, -0.88, -0.47],
                          "hand": [-0.06, -0.86, -0.50], "shrug": 6.0},
                   cloth={"cape": [42.0, 62.0, 76.0], "tabard": [15.0, 23.0],
                          "tasset_l": 5.0, "tasset_r": 4.0, "plume": [12.0, -9.0]},
                   grip_r=1.0, grip_l=0.86, ease="in2"),
            self.P(29,
                   pelvis=[0.0, -0.222 * s, -0.275, 31.0, 8.0, 0.0],
                   torso=[29.0, 25.0, 0.0],
                   head=[15.0, 4.0, 0.0],
                   feet={"l": [0.200 * s, -0.358 * s, a, 0.0, 10.0],
                         "r": [-0.182 * s, 0.208 * s, a, 34.0, -20.0]},
                   arm_r={"upper": [-0.02, -0.58, -0.81], "lower": [0.18, -0.86, -0.48],
                          "blade": [0.12, -0.68, -0.72], "shrug": 4.0},
                   arm_l={"upper": [0.27, -0.52, -0.81], "lower": [-0.03, -0.78, -0.62],
                          "hand": [-0.06, -0.76, -0.65], "shrug": 4.0},
                   cloth={"cape": [36.0, 54.0, 66.0], "tabard": [10.0, 17.0],
                          "tasset_l": 3.0, "tasset_r": 2.0, "plume": [16.0, -11.0]},
                   grip_r=1.0, grip_l=0.85, ease="out"),
            self.P(34,
                   pelvis=[0.0, -0.110 * s, -0.145, 15.0, 2.0, 0.0],
                   torso=[15.0, 12.0, 0.0],
                   head=[7.0, 3.0, 0.0],
                   feet={"l": [0.188 * s, -0.290 * s, a, 0.0, 11.0],
                         "r": [-0.178 * s, 0.204 * s, a, 17.0, -18.0]},
                   arm_r={"upper": [-0.22, -0.34, -0.91], "lower": [-0.02, -0.60, -0.80],
                          "blade": [-0.02, -0.72, -0.69], "shrug": 5.0},
                   arm_l={"upper": [0.36, -0.24, -0.90], "lower": [-0.02, -0.80, 0.05],
                          "hand": [-0.04, -0.86, 0.05], "shrug": 2.0},
                   cloth={"cape": [12.0, 20.0, 28.0], "tabard": [4.0, 6.0], "plume": [6.0, -4.0]},
                   grip_r=1.0, grip_l=0.65, ease="smooth"),
            self.guard(frames),
        ]

    def skill_sun_chase_keys(self, frames=42):
        """Sun-chasing wave: long low charge, sweeping release at f27."""
        a = self.ankle
        s = self.stance
        hit = 27  # impact_ticks 18 => 0.9 s
        return [
            self.guard(0),
            self.P(6,
                   pelvis=[-0.028 * s, 0.050 * s, -0.120, 6.0, -28.0, -2.0],
                   torso=[8.0, -26.0, -2.0],
                   head=[3.0, 22.0, 0.0],
                   feet={"l": [0.170 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.184 * s, 0.206 * s, a, 8.0, -20.0]},
                   arm_r={"upper": [-0.66, 0.30, -0.34], "lower": [-0.50, 0.56, -0.40],
                          "blade": [-0.48, 0.76, -0.36], "shrug": 6.0},
                   arm_l={"upper": [0.32, -0.74, -0.24], "lower": [-0.02, -0.96, 0.14],
                          "hand": [-0.04, -0.98, 0.08], "shrug": 6.0},
                   cloth={"cape": [-8.0, -12.0, -16.0], "tabard": [-3.0, -5.0], "plume": [-4.0, 3.0]},
                   grip_r=1.0, grip_l=0.45, ease="out"),
            self.P(14,
                   pelvis=[-0.036 * s, 0.064 * s, -0.145, 5.0, -34.0, -3.0],
                   torso=[7.0, -32.0, -3.0],
                   head=[2.0, 27.0, 0.0],
                   feet={"l": [0.172 * s, -0.190 * s, a, 0.0, 13.0],
                         "r": [-0.186 * s, 0.210 * s, a, 10.0, -22.0]},
                   arm_r={"upper": [-0.62, 0.40, -0.40], "lower": [-0.46, 0.64, -0.46],
                          "blade": [-0.44, 0.80, -0.42], "shrug": 4.0},
                   arm_l={"upper": [0.30, -0.78, -0.20], "lower": [-0.04, -0.96, 0.10],
                          "hand": [-0.06, -0.98, 0.04], "shrug": 7.0},
                   cloth={"cape": [-10.0, -15.0, -20.0], "tabard": [-4.0, -7.0], "plume": [-5.0, 4.0]},
                   grip_r=1.0, grip_l=0.40, ease="out"),
            self.P(20,
                   pelvis=[-0.038 * s, 0.062 * s, -0.150, 5.0, -36.0, -3.0],
                   torso=[7.0, -34.0, -3.0],
                   head=[2.0, 28.0, 0.0],
                   feet={"l": [0.172 * s, -0.190 * s, a, 0.0, 13.0],
                         "r": [-0.186 * s, 0.210 * s, a, 11.0, -22.0]},
                   arm_r={"upper": [-0.60, 0.44, -0.44], "lower": [-0.44, 0.66, -0.50],
                          "blade": [-0.42, 0.80, -0.44], "shrug": 4.0},
                   arm_l={"upper": [0.30, -0.78, -0.18], "lower": [-0.04, -0.96, 0.10],
                          "hand": [-0.06, -0.98, 0.04], "shrug": 7.0},
                   cloth={"cape": [-8.0, -12.0, -16.0], "tabard": [-3.0, -6.0], "plume": [-4.0, 3.0]},
                   grip_r=1.0, grip_l=0.40, ease="linear"),
            self.P(23,
                   pelvis=[-0.006 * s, -0.040, -0.140, 12.0, -12.0, 0.0],
                   torso=[14.0, -4.0, 0.0],
                   head=[5.0, 8.0, 0.0],
                   feet={"l": [0.178 * s, -0.260 * s, a, 0.0, 11.0],
                         "r": [-0.180 * s, 0.208 * s, a, 18.0, -20.0]},
                   arm_r={"upper": [-0.44, -0.10, -0.54], "lower": [-0.18, -0.52, -0.58],
                          "blade": [-0.08, -0.70, -0.58], "shrug": 8.0},
                   arm_l={"upper": [0.42, -0.44, -0.60], "lower": [0.0, -0.84, 0.24],
                          "hand": [0.0, -0.90, 0.16], "shrug": 4.0},
                   cloth={"cape": [8.0, 13.0, 18.0], "tabard": [-5.0, -8.0], "plume": [-4.0, 6.0]},
                   grip_r=1.0, grip_l=0.50, ease="in"),
            self.P(25,
                   pelvis=[0.010 * s, -0.130 * s, -0.150, 16.0, -2.0, 0.0],
                   torso=[18.0, 16.0, 0.0],
                   head=[8.0, 4.0, 0.0],
                   feet={"l": [0.182 * s, -0.315 * s, a, 0.0, 9.0],
                         "r": [-0.176 * s, 0.210 * s, a, 25.0, -20.0]},
                   arm_r={"upper": [-0.22, -0.60, -0.52], "lower": [0.14, -0.92, -0.18],
                          "blade": [0.40, -0.90, -0.14], "shrug": 8.0},
                   arm_l={"upper": [0.50, 0.16, -0.80], "lower": [0.26, 0.02, -0.94],
                          "hand": [0.18, -0.10, -0.96], "shrug": 2.0},
                   cloth={"cape": [24.0, 36.0, 48.0], "tabard": [2.0, 2.0], "plume": [2.0, 8.0]},
                   grip_r=1.0, grip_l=0.65, ease="in"),
            self.P(hit,
                   pelvis=[0.024 * s, -0.190 * s, -0.165, 20.0, 8.0, 0.0],
                   torso=[22.0, 34.0, 0.0],
                   head=[11.0, 6.0, 0.0],
                   feet={"l": [0.184 * s, -0.345 * s, a, 0.0, 8.0],
                         "r": [-0.176 * s, 0.212 * s, a, 30.0, -20.0]},
                   arm_r={"upper": [-0.08, -0.72, -0.44], "lower": [0.36, -0.88, -0.18],
                          "blade": [0.78, -0.58, -0.22], "shrug": 6.0},
                   arm_l={"upper": [0.56, 0.40, -0.70], "lower": [0.36, 0.32, -0.88],
                          "hand": [0.26, 0.20, -0.94], "shrug": 2.0},
                   cloth={"cape": [36.0, 54.0, 68.0], "tabard": [11.0, 18.0],
                          "tasset_l": 5.0, "tasset_r": 3.0, "plume": [9.0, -7.0]},
                   grip_r=1.0, grip_l=0.88, ease="in2"),
            self.P(31,
                   pelvis=[0.028 * s, -0.200 * s, -0.175, 23.0, 13.0, 0.0],
                   torso=[25.0, 42.0, 0.0],
                   head=[13.0, 8.0, 0.0],
                   feet={"l": [0.184 * s, -0.348 * s, a, 0.0, 8.0],
                         "r": [-0.176 * s, 0.212 * s, a, 33.0, -20.0]},
                   arm_r={"upper": [0.04, -0.64, -0.62], "lower": [0.52, -0.70, -0.36],
                          "blade": [0.94, 0.14, -0.30], "shrug": 4.0},
                   arm_l={"upper": [0.56, 0.42, -0.68], "lower": [0.36, 0.34, -0.86],
                          "hand": [0.28, 0.22, -0.93], "shrug": 2.0},
                   cloth={"cape": [26.0, 40.0, 52.0], "tabard": [7.0, 12.0],
                          "tasset_l": 2.0, "tasset_r": 1.0, "plume": [12.0, -8.0]},
                   grip_r=1.0, grip_l=0.82, ease="out"),
            self.P(36,
                   pelvis=[0.012 * s, -0.100 * s, -0.115, 12.0, 0.0, 0.0],
                   torso=[13.0, 14.0, 0.0],
                   head=[6.0, 4.0, 0.0],
                   feet={"l": [0.174 * s, -0.275 * s, a, 0.0, 10.0],
                         "r": [-0.174 * s, 0.204 * s, a, 13.0, -18.0]},
                   arm_r={"upper": [-0.14, -0.50, -0.78], "lower": [0.22, -0.70, -0.58],
                          "blade": [0.30, -0.62, -0.66], "shrug": 5.0},
                   arm_l={"upper": [0.42, 0.04, -0.88], "lower": [0.08, -0.62, -0.70],
                          "hand": [0.06, -0.76, -0.60], "shrug": 2.0},
                   cloth={"cape": [14.0, 22.0, 32.0], "tabard": [4.0, 7.0], "plume": [5.0, -3.0]},
                   grip_r=1.0, grip_l=0.68, ease="smooth"),
            self.guard(frames),
        ]

    def skill_flame_wheel_keys(self, frames=33):
        """Full spinning flame wheel; root yaw wraps once and settles back."""
        a = self.ankle
        s = self.stance
        hit = 9  # impact_ticks 6 => 0.3 s
        return [
            self.guard(0),
            self.P(3,
                   pelvis=[-0.020 * s, 0.036 * s, -0.125, 6.0, -32.0, -2.0],
                   torso=[8.0, -34.0, -3.0],
                   head=[3.0, 28.0, 0.0],
                   feet={"l": [0.172 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.186 * s, 0.208 * s, a, 8.0, -20.0]},
                   arm_r={"upper": [-0.70, 0.28, -0.24], "lower": [-0.54, 0.62, -0.34],
                          "blade": [-0.54, 0.76, -0.36], "shrug": 6.0},
                   arm_l={"upper": [0.32, -0.72, -0.28], "lower": [-0.04, -0.95, 0.12],
                          "hand": [-0.06, -0.97, 0.08], "shrug": 5.0},
                   cloth={"cape": [-8.0, -12.0, -16.0], "tabard": [-4.0, -6.0], "plume": [-4.0, 3.0]},
                   grip_r=1.0, grip_l=0.45, ease="out", root_yaw=0.0),
            self.P(6,
                   pelvis=[0.0, -0.020, -0.150, 12.0, -22.0, 0.0],
                   torso=[14.0, -10.0, 0.0],
                   head=[6.0, 12.0, 0.0],
                   feet={"l": [0.190 * s, -0.200 * s, a, 0.0, 14.0],
                         "r": [-0.190 * s, 0.200 * s, a, 14.0, -20.0]},
                   arm_r={"upper": [-0.48, -0.36, -0.42], "lower": [-0.20, -0.74, -0.36],
                          "blade": [-0.20, -0.86, -0.44], "shrug": 8.0},
                   arm_l={"upper": [0.48, -0.30, -0.52], "lower": [0.20, -0.62, -0.10],
                          "hand": [0.24, -0.74, 0.02], "shrug": 4.0},
                   cloth={"cape": [16.0, 26.0, 36.0], "tabard": [2.0, 2.0], "plume": [2.0, 6.0]},
                   grip_r=1.0, grip_l=0.55, ease="in", root_yaw=-70.0),
            self.P(hit,
                   pelvis=[0.0, -0.090 * s, -0.155, 13.0, 4.0, 0.0],
                   torso=[15.0, 26.0, 0.0],
                   head=[7.0, 4.0, 0.0],
                   feet={"l": [0.190 * s, -0.240 * s, a, 0.0, 12.0],
                         "r": [-0.190 * s, 0.220 * s, a, 20.0, -20.0]},
                   arm_r={"upper": [-0.16, -0.70, -0.26], "lower": [0.28, -0.88, -0.14],
                          "blade": [0.80, -0.56, -0.16], "shrug": 7.0},
                   arm_l={"upper": [0.52, 0.20, -0.76], "lower": [0.26, 0.02, -0.92],
                          "hand": [0.18, -0.10, -0.94], "shrug": 2.0},
                   cloth={"cape": [34.0, 50.0, 64.0], "tabard": [10.0, 16.0],
                          "tasset_l": 4.0, "tasset_r": 3.0, "plume": [8.0, -6.0]},
                   grip_r=1.0, grip_l=0.85, ease="linear", root_yaw=-170.0),
            self.P(12,
                   pelvis=[0.0, -0.100 * s, -0.160, 15.0, 10.0, 0.0],
                   torso=[17.0, 36.0, 0.0],
                   head=[8.0, 6.0, 0.0],
                   feet={"l": [0.190 * s, -0.240 * s, a, 0.0, 12.0],
                         "r": [-0.190 * s, 0.220 * s, a, 24.0, -20.0]},
                   arm_r={"upper": [0.02, -0.62, -0.60], "lower": [0.48, -0.72, -0.34],
                          "blade": [0.92, 0.18, -0.30], "shrug": 5.0},
                   arm_l={"upper": [0.54, 0.34, -0.74], "lower": [0.34, 0.28, -0.88],
                          "hand": [0.24, 0.16, -0.95], "shrug": 2.0},
                   cloth={"cape": [28.0, 42.0, 54.0], "tabard": [8.0, 12.0],
                          "tasset_l": 2.0, "tasset_r": 2.0, "plume": [11.0, -8.0]},
                   grip_r=1.0, grip_l=0.80, ease="linear", root_yaw=-270.0),
            self.P(15,
                   pelvis=[0.0, -0.070 * s, -0.140, 12.0, 4.0, 0.0],
                   torso=[13.0, 26.0, 0.0],
                   head=[6.0, 4.0, 0.0],
                   feet={"l": [0.180 * s, -0.210 * s, a, 0.0, 12.0],
                         "r": [-0.180 * s, 0.205 * s, a, 16.0, -18.0]},
                   arm_r={"upper": [-0.10, -0.62, -0.60], "lower": [0.22, -0.84, -0.44],
                          "blade": [0.36, -0.70, -0.60], "shrug": 6.0},
                   arm_l={"upper": [0.46, 0.12, -0.86], "lower": [0.16, -0.30, -0.90],
                          "hand": [0.10, -0.44, -0.88], "shrug": 2.0},
                   cloth={"cape": [18.0, 28.0, 38.0], "tabard": [5.0, 8.0], "plume": [7.0, -5.0]},
                   grip_r=1.0, grip_l=0.70, ease="out", root_yaw=-360.0),
            self.P(21,
                   pelvis=[0.0, -0.020, -0.090, 7.0, -8.0, 0.0],
                   torso=[8.0, 8.0, 0.0],
                   head=[2.0, 2.0, 0.0],
                   feet={"l": [0.168 * s, -0.200 * s, a, 0.0, 12.0],
                         "r": [-0.176 * s, 0.196 * s, a, 3.0, -16.0]},
                   arm_r={"upper": [-0.32, -0.16, -0.93], "lower": [-0.09, -0.52, -0.85],
                          "blade": [-0.16, -0.73, -0.67], "shrug": 4.0},
                   arm_l={"upper": [0.35, -0.22, -0.91], "lower": [-0.08, -0.88, 0.42],
                          "hand": [-0.08, -0.91, 0.35], "shrug": 2.0},
                   cloth={"cape": [5.0, 8.0, 12.0], "tabard": [2.0, 3.0], "plume": [2.0, -1.0]},
                   grip_r=1.0, grip_l=0.58, ease="smooth", root_yaw=-360.0),
            self.guard(frames, root_yaw=-360.0),
        ]

    def skill_iron_vow_keys(self, frames=15):
        """Iron Vow: bring the blade upright before the chest and brace."""
        a = self.ankle
        s = self.stance
        hit = 6
        return [
            self.guard(0),
            self.P(3,
                   pelvis=[0.0, 0.008, -0.060, 1.0, -6.0, 0.0],
                   torso=[0.0, 2.0, 0.0],
                   head=[0.0, 2.0, 0.0],
                   feet={"l": [0.172 * s, -0.180 * s, a, 0.0, 12.0],
                         "r": [-0.178 * s, 0.190 * s, a, 0.0, -17.0]},
                   arm_r={"upper": [-0.32, -0.28, -0.90], "lower": [0.52, -0.80, 0.24],
                          "blade": [0.08, 0.04, 0.99], "shrug": 8.0},
                   arm_l={"upper": [0.26, -0.56, -0.78], "lower": [-0.52, -0.76, 0.38],
                          "hand": [-0.72, -0.64, 0.26], "shrug": 8.0},
                   cloth={"cape": [-2.0, -3.0, -4.0], "tabard": [-1.0, -1.0], "plume": [-1.0, 1.0]},
                   grip_r=1.0, grip_l=0.80, ease="out"),
            self.P(hit,
                   pelvis=[0.0, 0.000, -0.076, 1.0, -5.0, 0.0],
                   torso=[-2.0, 2.0, 0.0],
                   head=[-1.0, 2.0, 0.0],
                   feet={"l": [0.174 * s, -0.180 * s, a, 0.0, 12.0],
                         "r": [-0.180 * s, 0.190 * s, a, 0.0, -17.0]},
                   arm_r={"upper": [-0.30, -0.30, -0.90], "lower": [0.54, -0.80, 0.22],
                          "blade": [0.06, 0.02, 0.99], "shrug": 10.0},
                   arm_l={"upper": [0.24, -0.58, -0.76], "lower": [-0.56, -0.74, 0.36],
                          "hand": [-0.76, -0.60, 0.24], "shrug": 10.0},
                   cloth={"cape": [3.0, 5.0, 7.0], "tabard": [2.0, 3.0], "plume": [2.0, -1.0]},
                   grip_r=1.0, grip_l=0.90, ease="in"),
            self.P(10,
                   pelvis=[0.0, 0.000, -0.070, 2.0, -7.0, 0.0],
                   torso=[1.0, 3.0, 0.0],
                   head=[0.0, 2.0, 0.0],
                   feet={"l": [0.172 * s, -0.180 * s, a, 0.0, 12.0],
                         "r": [-0.178 * s, 0.190 * s, a, 0.0, -17.0]},
                   arm_r={"upper": [-0.31, -0.29, -0.90], "lower": [0.52, -0.80, 0.24],
                          "blade": [0.07, 0.03, 0.99], "shrug": 8.0},
                   arm_l={"upper": [0.25, -0.57, -0.77], "lower": [-0.54, -0.75, 0.37],
                          "hand": [-0.74, -0.62, 0.25], "shrug": 8.0},
                   cloth={"cape": [1.0, 2.0, 3.0], "tabard": [1.0, 1.0], "plume": [0.0, 0.0]},
                   grip_r=1.0, grip_l=0.85, ease="smooth"),
            self.guard(frames),
        ]

    def skill_battle_trance_keys(self, frames=15):
        """Battle Trance: open the chest, raise the blade and roar."""
        a = self.ankle
        s = self.stance
        hit = 6
        return [
            self.guard(0),
            self.P(3,
                   pelvis=[0.0, 0.020, -0.090, 6.0, -10.0, 0.0],
                   torso=[8.0, 4.0, 0.0],
                   head=[3.0, 2.0, 0.0],
                   feet={"l": [0.180 * s, -0.190 * s, a, 0.0, 13.0],
                         "r": [-0.184 * s, 0.200 * s, a, 6.0, -18.0]},
                   arm_r={"upper": [-0.42, 0.02, -0.90], "lower": [-0.20, -0.34, -0.92],
                          "blade": [-0.26, -0.58, -0.77], "shrug": 4.0},
                   arm_l={"upper": [0.36, -0.16, -0.92], "lower": [-0.06, -0.78, -0.20],
                          "hand": [-0.06, -0.82, -0.24], "shrug": 2.0},
                   cloth={"cape": [-3.0, -5.0, -7.0], "tabard": [-2.0, -3.0], "plume": [-2.0, 2.0]},
                   grip_r=1.0, grip_l=0.70, ease="in"),
            self.P(hit,
                   pelvis=[0.0, -0.010, -0.046, -2.0, -6.0, 0.0],
                   torso=[-7.0, 6.0, 0.0],
                   head=[-7.0, 3.0, 0.0],
                   feet={"l": [0.188 * s, -0.196 * s, a, 0.0, 14.0],
                         "r": [-0.190 * s, 0.206 * s, a, 4.0, -19.0]},
                   arm_r={"upper": [-0.50, 0.10, 0.86], "lower": [-0.30, 0.20, 0.93],
                          "blade": [-0.22, 0.18, 0.96], "shrug": 16.0},
                   arm_l={"upper": [0.56, -0.12, -0.82], "lower": [0.30, -0.18, -0.94],
                          "hand": [0.20, -0.22, -0.95], "shrug": 6.0},
                   cloth={"cape": [12.0, 19.0, 26.0], "tabard": [4.0, 7.0], "plume": [4.0, -3.0]},
                   grip_r=1.0, grip_l=0.95, ease="out"),
            self.P(9,
                   pelvis=[0.0, -0.008, -0.052, -1.0, -7.0, 0.0],
                   torso=[-5.0, 6.0, 0.0],
                   head=[-5.0, 3.0, 0.0],
                   feet={"l": [0.186 * s, -0.194 * s, a, 0.0, 14.0],
                         "r": [-0.188 * s, 0.204 * s, a, 3.0, -19.0]},
                   arm_r={"upper": [-0.49, 0.08, 0.87], "lower": [-0.29, 0.18, 0.94],
                          "blade": [-0.21, 0.16, 0.97], "shrug": 15.0},
                   arm_l={"upper": [0.55, -0.12, -0.83], "lower": [0.29, -0.18, -0.94],
                          "hand": [0.19, -0.22, -0.95], "shrug": 6.0},
                   cloth={"cape": [8.0, 13.0, 18.0], "tabard": [3.0, 5.0], "plume": [3.0, -2.0]},
                   grip_r=1.0, grip_l=0.90, ease="smooth"),
            self.guard(frames),
        ]

    # -- reactions and recovery ----------------------------------------------
    def turn_keys(self, frames=12):
        """Quick planted pivot; stage snaps facing and plays this in place."""
        a = self.ankle
        s = self.stance
        return [
            self.guard(0),
            self.P(3,
                   pelvis=[0.014 * s, 0.006, -0.084, 6.0, -22.0, 2.0],
                   torso=[8.0, 2.0, 1.0],
                   head=[2.0, 12.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 6.0],
                         "r": [-0.175 * s, 0.195 * s, a, 6.0, -22.0]},
                   arm_r={"upper": [-0.36, -0.04, -0.93], "lower": [-0.12, -0.46, -0.88],
                          "blade": [-0.22, -0.66, -0.72], "shrug": 4.0},
                   arm_l={"upper": [0.36, -0.26, -0.89], "lower": [-0.10, -0.86, 0.50],
                          "hand": [-0.10, -0.90, 0.42], "shrug": 2.0},
                   cloth={"cape": [-4.0, -6.0, -8.0], "tabard": [-2.0, -3.0], "plume": [-2.0, 2.0]},
                   grip_r=1.0, grip_l=0.55, ease="out"),
            self.P(7,
                   pelvis=[-0.010 * s, -0.004, -0.080, 5.0, 16.0, -1.0],
                   torso=[7.0, 2.0, -1.0],
                   head=[2.0, 4.0, 0.0],
                   feet={"l": [0.165 * s, -0.190 * s, a, 0.0, 16.0],
                         "r": [-0.175 * s, 0.195 * s, a, 4.0, -12.0]},
                   arm_r={"upper": [-0.34, -0.12, -0.93], "lower": [-0.10, -0.52, -0.85],
                          "blade": [-0.18, -0.74, -0.65], "shrug": 4.0},
                   arm_l={"upper": [0.34, -0.24, -0.91], "lower": [-0.08, -0.89, 0.45],
                          "hand": [-0.08, -0.92, 0.38], "shrug": 2.0},
                   cloth={"cape": [6.0, 9.0, 12.0], "tabard": [3.0, 5.0], "plume": [3.0, -2.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.guard(frames),
        ]

    def knockback_keys(self, frames=14):
        """Stagger backwards from a heavy blow, catch balance on the rear foot."""
        a = self.ankle
        s = self.stance
        return [
            self.guard(0),
            self.P(2,
                   pelvis=[0.0, 0.035, -0.070, -4.0, -4.0, 0.0],
                   torso=[-8.0, 4.0, 0.0],
                   head=[-6.0, 2.0, 0.0],
                   feet={"l": [0.168 * s, -0.180 * s, a, 0.0, 12.0],
                         "r": [-0.180 * s, 0.205 * s, a, 6.0, -18.0]},
                   arm_r={"upper": [-0.48, -0.06, -0.82], "lower": [-0.26, -0.46, -0.78],
                          "blade": [-0.34, -0.58, -0.70], "shrug": 8.0},
                   arm_l={"upper": [0.48, -0.22, -0.76], "lower": [0.08, -0.82, 0.32],
                          "hand": [0.08, -0.88, 0.24], "shrug": 6.0},
                   cloth={"cape": [-10.0, -15.0, -20.0], "tabard": [5.0, 8.0], "plume": [-6.0, 5.0]},
                   grip_r=1.0, grip_l=0.55, ease="out"),
            self.P(5,
                   pelvis=[0.0, 0.105 * s, -0.095, -11.0, 2.0, 0.0],
                   torso=[-15.0, -4.0, -2.0],
                   head=[-10.0, 0.0, 0.0],
                   feet={"l": [0.170 * s, -0.200 * s, a, 0.0, 12.0],
                         "r": [-0.186 * s, 0.315 * s, a, 8.0, -19.0]},
                   arm_r={"upper": [-0.56, -0.18, -0.74], "lower": [-0.34, -0.58, -0.66],
                          "blade": [-0.44, -0.70, -0.56], "shrug": 10.0},
                   arm_l={"upper": [0.52, -0.34, -0.68], "lower": [0.12, -0.86, 0.24],
                          "hand": [0.12, -0.90, 0.16], "shrug": 8.0},
                   cloth={"cape": [-16.0, -24.0, -32.0], "tabard": [9.0, 14.0], "plume": [-9.0, 7.0]},
                   grip_r=1.0, grip_l=0.60, ease="smooth"),
            self.P(8,
                   pelvis=[0.0, 0.090 * s, -0.125, 2.0, 0.0, 0.0],
                   torso=[6.0, -2.0, 0.0],
                   head=[4.0, 2.0, 0.0],
                   feet={"l": [0.170 * s, -0.205 * s, a, 0.0, 12.0],
                         "r": [-0.186 * s, 0.315 * s, a, 2.0, -19.0]},
                   arm_r={"upper": [-0.40, -0.14, -0.90], "lower": [-0.24, -0.52, -0.82],
                          "blade": [-0.32, -0.64, -0.70], "shrug": 5.0},
                   arm_l={"upper": [0.42, -0.26, -0.84], "lower": [-0.02, -0.86, 0.40],
                          "hand": [-0.02, -0.90, 0.32], "shrug": 4.0},
                   cloth={"cape": [-6.0, -9.0, -12.0], "tabard": [4.0, 6.0], "plume": [-3.0, 3.0]},
                   grip_r=1.0, grip_l=0.55, ease="out"),
            self.P(11,
                   pelvis=[0.0, 0.035 * s, -0.090, 7.0, -6.0, 0.0],
                   torso=[9.0, 6.0, 0.0],
                   head=[3.0, 2.0, 0.0],
                   feet={"l": [0.166 * s, -0.195 * s, a, 0.0, 12.0],
                         "r": [-0.178 * s, 0.230 * s, a, 2.0, -17.0]},
                   arm_r={"upper": [-0.34, -0.12, -0.93], "lower": [-0.10, -0.52, -0.85],
                          "blade": [-0.18, -0.74, -0.65], "shrug": 4.0},
                   arm_l={"upper": [0.34, -0.24, -0.91], "lower": [-0.08, -0.89, 0.45],
                          "hand": [-0.08, -0.92, 0.38], "shrug": 2.0},
                   cloth={"cape": [2.0, 4.0, 6.0], "tabard": [1.0, 2.0], "plume": [1.0, 0.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.guard(frames),
        ]

    def hit_keys(self, frames=12):
        """Sharp flinch: torso snapped back and twisted, sword arm flung out,
        rear foot braces, then the guard snaps back."""
        a = self.ankle
        s = self.stance
        return [
            self.guard(0),
            self.P(2,
                   pelvis=[0.0, 0.045 * s, -0.060, -4.0, -6.0, -2.0],
                   torso=[-9.0, 6.0, -3.0],
                   head=[-8.0, -4.0, 2.0],
                   feet={"l": [0.166 * s, -0.188 * s, a, 0.0, 12.0],
                         "r": [-0.178 * s, 0.225 * s, a, 4.0, -17.0]},
                   arm_r={"upper": [-0.56, -0.06, -0.79], "lower": [-0.24, -0.42, -0.86],
                          "blade": [-0.36, -0.48, -0.78], "shrug": 10.0},
                   arm_l={"upper": [0.50, -0.20, -0.80], "lower": [0.12, -0.76, 0.36],
                          "hand": [0.14, -0.80, 0.30], "shrug": 8.0},
                   cloth={"cape": [-8.0, -12.0, -16.0], "tabard": [4.0, 6.0], "plume": [-6.0, 4.0]},
                   grip_r=1.0, grip_l=0.50, ease="out"),
            self.P(4,
                   pelvis=[0.0, 0.085 * s, -0.095, -10.0, 4.0, -3.0],
                   torso=[-15.0, 14.0, -5.0],
                   head=[-12.0, -6.0, 4.0],
                   feet={"l": [0.168 * s, -0.192 * s, a, 0.0, 12.0],
                         "r": [-0.186 * s, 0.275 * s, a, 9.0, -19.0]},
                   arm_r={"upper": [-0.64, -0.16, -0.69], "lower": [-0.34, -0.56, -0.72],
                          "blade": [-0.44, -0.62, -0.64], "shrug": 13.0},
                   arm_l={"upper": [0.56, -0.34, -0.68], "lower": [0.18, -0.84, 0.26],
                          "hand": [0.20, -0.88, 0.18], "shrug": 10.0},
                   cloth={"cape": [-15.0, -22.0, -30.0], "tabard": [8.0, 13.0], "plume": [-10.0, 7.0]},
                   grip_r=1.0, grip_l=0.55, ease="out"),
            self.P(7,
                   pelvis=[0.0, 0.040 * s, -0.130, 6.0, -8.0, -1.0],
                   torso=[10.0, 4.0, -2.0],
                   head=[6.0, 6.0, 1.0],
                   feet={"l": [0.168 * s, -0.192 * s, a, 0.0, 12.0],
                         "r": [-0.184 * s, 0.252 * s, a, 2.0, -18.0]},
                   arm_r={"upper": [-0.42, -0.16, -0.88], "lower": [-0.16, -0.52, -0.82],
                          "blade": [-0.24, -0.68, -0.68], "shrug": 6.0},
                   arm_l={"upper": [0.40, -0.30, -0.85], "lower": [-0.04, -0.88, 0.38],
                          "hand": [-0.04, -0.92, 0.30], "shrug": 4.0},
                   cloth={"cape": [-4.0, -6.0, -9.0], "tabard": [3.0, 5.0], "plume": [-3.0, 3.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.P(10,
                   pelvis=[0.0, 0.010 * s, -0.088, 5.0, -11.0, 0.0],
                   torso=[7.0, 8.0, 0.0],
                   head=[2.0, 3.0, 0.0],
                   feet={"l": [0.166 * s, -0.190 * s, a, 0.0, 12.0],
                         "r": [-0.178 * s, 0.218 * s, a, 0.0, -17.0]},
                   arm_r={"upper": [-0.35, -0.12, -0.92], "lower": [-0.10, -0.52, -0.85],
                          "blade": [-0.18, -0.74, -0.65], "shrug": 4.0},
                   arm_l={"upper": [0.35, -0.25, -0.90], "lower": [-0.07, -0.89, 0.44],
                          "hand": [-0.07, -0.92, 0.37], "shrug": 2.0},
                   cloth={"cape": [2.0, 4.0, 6.0], "tabard": [1.0, 2.0], "plume": [1.0, 0.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.guard(frames),
        ]

    def stun_keys(self, frames=18):
        """Dazed, sword tip sagging; body sways off balance."""
        a = self.ankle
        s = self.stance
        return [
            self.guard(0),
            self.P(3,
                   pelvis=[0.0, 0.020, -0.090, -3.0, -8.0, 1.0],
                   torso=[-6.0, 4.0, 2.0],
                   head=[-8.0, -6.0, 3.0],
                   feet={"l": [0.168 * s, -0.180 * s, a, 0.0, 14.0],
                         "r": [-0.184 * s, 0.196 * s, a, 0.0, -20.0]},
                   arm_r={"upper": [-0.40, -0.08, -0.91], "lower": [-0.18, -0.40, -0.90],
                          "blade": [-0.26, -0.60, -0.76], "shrug": 3.0},
                   arm_l={"upper": [0.38, -0.16, -0.91], "lower": [0.0, -0.76, 0.10],
                          "hand": [0.0, -0.82, 0.04], "shrug": 2.0},
                   cloth={"cape": [-4.0, -6.0, -8.0], "tabard": [-2.0, -3.0], "plume": [-4.0, 3.0]},
                   grip_r=1.0, grip_l=0.35, ease="out"),
            self.P(6,
                   pelvis=[0.0, 0.010, -0.120, 9.0, -4.0, -1.0],
                   torso=[14.0, 2.0, -2.0],
                   head=[18.0, 2.0, -3.0],
                   feet={"l": [0.172 * s, -0.190 * s, a, 0.0, 14.0],
                         "r": [-0.184 * s, 0.198 * s, a, 0.0, -20.0]},
                   arm_r={"upper": [-0.36, -0.16, -0.92], "lower": [-0.12, -0.38, -0.92],
                          "blade": [-0.20, -0.55, -0.81], "shrug": 2.0},
                   arm_l={"upper": [0.36, -0.16, -0.92], "lower": [-0.02, -0.70, -0.04],
                          "hand": [-0.02, -0.76, -0.10], "shrug": 2.0},
                   cloth={"cape": [5.0, 8.0, 11.0], "tabard": [3.0, 5.0], "plume": [5.0, -3.0]},
                   grip_r=1.0, grip_l=0.25, ease="smooth"),
            self.P(10,
                   pelvis=[0.030 * s, 0.000, -0.118, 8.0, -2.0, 3.0],
                   torso=[13.0, 0.0, 5.0],
                   head=[16.0, -2.0, 6.0],
                   feet={"l": [0.174 * s, -0.192 * s, a, 0.0, 14.0],
                         "r": [-0.184 * s, 0.198 * s, a, 0.0, -20.0]},
                   arm_r={"upper": [-0.36, -0.16, -0.92], "lower": [-0.12, -0.38, -0.92],
                          "blade": [-0.20, -0.55, -0.81], "shrug": 2.0},
                   arm_l={"upper": [0.36, -0.16, -0.92], "lower": [-0.02, -0.70, -0.04],
                          "hand": [-0.02, -0.76, -0.10], "shrug": 2.0},
                   cloth={"cape": [3.0, 5.0, 7.0], "tabard": [2.0, 3.0], "plume": [2.0, -1.0]},
                   grip_r=1.0, grip_l=0.25, ease="smooth"),
            self.P(14,
                   pelvis=[-0.026 * s, 0.004, -0.122, 10.0, -6.0, -3.0],
                   torso=[15.0, 4.0, -5.0],
                   head=[19.0, 4.0, -6.0],
                   feet={"l": [0.172 * s, -0.190 * s, a, 0.0, 14.0],
                         "r": [-0.184 * s, 0.198 * s, a, 0.0, -20.0]},
                   arm_r={"upper": [-0.36, -0.18, -0.92], "lower": [-0.12, -0.40, -0.91],
                          "blade": [-0.20, -0.56, -0.80], "shrug": 2.0},
                   arm_l={"upper": [0.36, -0.16, -0.92], "lower": [-0.02, -0.70, -0.04],
                          "hand": [-0.02, -0.76, -0.10], "shrug": 2.0},
                   cloth={"cape": [5.0, 8.0, 11.0], "tabard": [3.0, 5.0], "plume": [5.0, -3.0]},
                   grip_r=1.0, grip_l=0.25, ease="smooth"),
            self.P(frames,
                   pelvis=[0.0, 0.010, -0.118, 9.0, -4.0, -1.0],
                   torso=[14.0, 2.0, -2.0],
                   head=[18.0, 2.0, -3.0],
                   feet={"l": [0.172 * s, -0.190 * s, a, 0.0, 14.0],
                         "r": [-0.184 * s, 0.198 * s, a, 0.0, -20.0]},
                   arm_r={"upper": [-0.36, -0.16, -0.92], "lower": [-0.12, -0.38, -0.92],
                          "blade": [-0.20, -0.55, -0.81], "shrug": 2.0},
                   arm_l={"upper": [0.36, -0.16, -0.92], "lower": [-0.02, -0.70, -0.04],
                          "hand": [-0.02, -0.76, -0.10], "shrug": 2.0},
                   cloth={"cape": [5.0, 8.0, 11.0], "tabard": [3.0, 5.0], "plume": [5.0, -3.0]},
                   grip_r=1.0, grip_l=0.25, ease="smooth"),
        ]

    def revive_keys(self, frames=30):
        """Push up from a slumped kneel, plant the blade and rise into guard."""
        a = self.ankle
        s = self.stance
        return [
            self.P(0,
                   pelvis=[0.0, 0.060, -0.420, 26.0, -8.0, 0.0],
                   torso=[26.0, 6.0, 0.0],
                   head=[20.0, 2.0, 0.0],
                   feet={"l": [0.175 * s, -0.260 * s, a, 0.0, 12.0],
                         "r": [-0.180 * s, 0.250 * s, a, 30.0, -18.0]},
                   arm_r={"upper": [-0.26, -0.42, -0.87], "lower": [-0.18, -0.58, -0.80],
                          "blade": [-0.10, -0.30, -0.95], "shrug": 2.0},
                   arm_l={"upper": [0.34, -0.52, -0.78], "lower": [-0.22, -0.74, -0.64],
                          "hand": [-0.32, -0.72, -0.60], "shrug": 2.0},
                   cloth={"cape": [16.0, 24.0, 32.0], "tabard": [8.0, 12.0], "plume": [10.0, -6.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.P(6,
                   pelvis=[0.0, 0.050, -0.390, 22.0, -8.0, 0.0],
                   torso=[20.0, 6.0, 0.0],
                   head=[8.0, 2.0, 0.0],
                   feet={"l": [0.175 * s, -0.260 * s, a, 0.0, 12.0],
                         "r": [-0.180 * s, 0.250 * s, a, 30.0, -18.0]},
                   arm_r={"upper": [-0.26, -0.42, -0.87], "lower": [-0.18, -0.58, -0.80],
                          "blade": [-0.10, -0.30, -0.95], "shrug": 2.0},
                   arm_l={"upper": [0.34, -0.52, -0.78], "lower": [-0.22, -0.74, -0.64],
                          "hand": [-0.32, -0.72, -0.60], "shrug": 2.0},
                   cloth={"cape": [12.0, 18.0, 24.0], "tabard": [6.0, 9.0], "plume": [6.0, -4.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.P(12,
                   pelvis=[0.0, 0.020, -0.240, 17.0, -8.0, 0.0],
                   torso=[16.0, 6.0, 0.0],
                   head=[6.0, 2.0, 0.0],
                   feet={"l": [0.175 * s, -0.250 * s, a, 0.0, 12.0],
                         "r": [-0.180 * s, 0.230 * s, a, 20.0, -18.0]},
                   arm_r={"upper": [-0.28, -0.36, -0.89], "lower": [-0.14, -0.56, -0.82],
                          "blade": [-0.12, -0.42, -0.90], "shrug": 3.0},
                   arm_l={"upper": [0.36, -0.42, -0.83], "lower": [-0.12, -0.82, -0.10],
                          "hand": [-0.14, -0.86, -0.16], "shrug": 2.0},
                   cloth={"cape": [8.0, 12.0, 16.0], "tabard": [4.0, 6.0], "plume": [4.0, -3.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.P(19,
                   pelvis=[0.0, -0.010, -0.125, 12.0, -10.0, 0.0],
                   torso=[11.0, 8.0, 0.0],
                   head=[4.0, 2.0, 0.0],
                   feet={"l": [0.172 * s, -0.220 * s, a, 0.0, 12.0],
                         "r": [-0.178 * s, 0.212 * s, a, 10.0, -17.0]},
                   arm_r={"upper": [-0.31, -0.22, -0.92], "lower": [-0.10, -0.52, -0.85],
                          "blade": [-0.16, -0.68, -0.72], "shrug": 4.0},
                   arm_l={"upper": [0.36, -0.26, -0.90], "lower": [-0.08, -0.86, 0.22],
                          "hand": [-0.08, -0.90, 0.16], "shrug": 2.0},
                   cloth={"cape": [4.0, 6.0, 9.0], "tabard": [2.0, 3.0], "plume": [2.0, -1.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.P(25,
                   pelvis=[0.0, -0.006, -0.082, 6.0, -11.0, 0.0],
                   torso=[8.0, 9.0, 0.0],
                   head=[2.0, 2.0, 0.0],
                   feet={"l": [0.166 * s, -0.200 * s, a, 0.0, 12.0],
                         "r": [-0.176 * s, 0.198 * s, a, 2.0, -16.0]},
                   arm_r={"upper": [-0.33, -0.14, -0.93], "lower": [-0.10, -0.52, -0.85],
                          "blade": [-0.17, -0.73, -0.66], "shrug": 4.0},
                   arm_l={"upper": [0.34, -0.23, -0.91], "lower": [-0.08, -0.88, 0.40],
                          "hand": [-0.08, -0.91, 0.33], "shrug": 2.0},
                   cloth={"cape": [2.0, 3.0, 5.0], "tabard": [1.0, 2.0], "plume": [1.0, 0.0]},
                   grip_r=1.0, grip_l=0.55, ease="smooth"),
            self.guard(frames),
        ]


# ---------------------------------------------------------------------------
# Universal Animation Library retargeting (CC0) onto the production rig
# ---------------------------------------------------------------------------

UAL_BLADE_DIR = {
    "idle": (-0.24, -0.26, -0.94),
    "move": (-0.26, 0.08, -0.96),
    "run": (-0.28, 0.18, -0.94),
    "hit": (-0.36, -0.28, -0.89),
    "death": (-0.42, -0.24, -0.87),
    "interact": (-0.24, -0.24, -0.94),
}


def channelbag_map(action):
    out = {}
    for layer in action.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                if bag.slot and bag.slot.identifier.startswith("OB"):
                    out[bag.slot.identifier[2:]] = bag
    return out


def eval_slot_matrix(bag, frame):
    loc = [0.0, 0.0, 0.0]
    rot = [0.0, 0.0, 0.0, 1.0]
    scl = [1.0, 1.0, 1.0]
    for fcurve in bag.fcurves:
        value = fcurve.evaluate(frame)
        if fcurve.data_path == "location":
            loc[fcurve.array_index] = value
        elif fcurve.data_path == "rotation_quaternion":
            rot[fcurve.array_index] = value
        elif fcurve.data_path == "scale":
            scl[fcurve.array_index] = value
    quat = Quaternion((rot[0], rot[1], rot[2], rot[3]))
    quat.normalize()
    return (Matrix.Translation(Vector(loc)) @ quat.to_matrix().to_4x4()
            @ Matrix.Diagonal((scl[0], scl[1], scl[2], 1.0)))


def ual_cloth_angles(kind, phase):
    tau = math.tau
    if kind == "idle":
        s = math.sin(phase * tau)
        return {"cape": [2.0 * math.sin(phase * tau), 3.0 * math.sin(phase * tau - 0.5),
                         4.0 * math.sin(phase * tau - 1.0)],
                "tabard": [1.5 * math.sin(phase * tau + 0.4), 2.0 * s],
                "plume": [1.5 * math.sin(phase * tau - 0.3), 1.0 * math.sin(phase * tau - 0.8)],
                "tasset_l": 1.2 * math.sin(phase * tau - 0.2), "tasset_r": 1.2 * math.sin(phase * tau - 0.6)}
    if kind in ("move", "run"):
        amp = 1.0 if kind == "move" else 1.8
        b = math.sin(phase * tau * 2.0)
        return {"cape": [(12.0 + 4.0 * b) * amp, (19.0 + 7.0 * math.sin(phase * tau * 2.0 - 0.7)) * amp,
                         (27.0 + 9.0 * math.sin(phase * tau * 2.0 - 1.4)) * amp],
                "tabard": [(3.0 + 2.5 * b) * amp, (5.0 + 3.5 * math.sin(phase * tau * 2.0 - 0.6)) * amp],
                "plume": [4.0 * b * amp, 3.0 * math.sin(phase * tau * 2.0 - 0.5) * amp],
                "tasset_l": 3.0 * b * amp, "tasset_r": -3.0 * math.sin(phase * tau * 2.0 - 0.4) * amp}
    if kind == "hit":
        impact = math.sin(min(1.0, phase * 2.0) * math.pi * 0.5) * (1.0 - phase)
        return {"cape": [-10.0 * impact, -15.0 * impact, -20.0 * impact],
                "tabard": [5.0 * impact, 8.0 * impact], "plume": [-6.0 * impact, 4.0 * impact],
                "tasset_l": 3.0 * impact, "tasset_r": 2.0 * impact}
    if kind == "death":
        fall = ease_value("out", min(1.0, phase * 1.4))
        return {"cape": [24.0 * fall, 34.0 * fall, 42.0 * fall],
                "tabard": [10.0 * fall, 16.0 * fall], "plume": [10.0 * fall, -6.0 * fall],
                "tasset_l": 5.0 * fall, "tasset_r": 5.0 * fall}
    s = math.sin(phase * tau)
    return {"cape": [3.0 * s, 5.0 * s, 7.0 * s], "tabard": [2.0 * s, 3.0 * s],
            "plume": [2.0 * s, 1.5 * s], "tasset_l": 1.0 * s, "tasset_r": 1.0 * s}


def _abs_quat(rest_rot, posed, parent_map, name, delta):
    desired = delta @ rest_rot[name]
    parent = parent_map.get(name)
    if parent and parent in posed:
        local_rest = rest_rot[parent].inverted() @ rest_rot[name]
        local = (posed[parent] @ local_rest).inverted() @ desired
    else:
        local = rest_rot[name].inverted() @ desired
    return local.normalized(), desired


def retarget_ual_clips(scene, rig, engine, anim_path, spec):
    """Retarget the six CC0 UAL clips; add blade hold, cloth and plume motion."""
    existing_actions = set(bpy.data.actions.keys())
    result = bpy.ops.import_scene.gltf(filepath=str(anim_path))
    if result != {"FINISHED"}:
        raise RuntimeError("UAL animation import failed")
    imported_actions = [action for action in bpy.data.actions if action.name not in existing_actions]
    empties = {obj.name: obj for obj in scene.objects if obj.type == "EMPTY"}
    base_bones = [bone.name for bone in rig.data.bones if bone.name in empties]
    if len(base_bones) < 60:
        raise ValueError(f"UAL skeleton does not match base rig: {len(base_bones)} bones")
    bone_set = set(base_bones)
    source_parents = {name: (empties[name].parent.name
                             if empties[name].parent and empties[name].parent.name in bone_set else None)
                      for name in base_bones}
    source_order = parent_order(source_parents)
    target_parents = {name: engine.parent[name] for name in base_bones}
    target_order = parent_order(target_parents)
    rest_rot = engine.rest_rot
    rest_pos = engine.rest_pos

    tpose_action = bpy.data.actions.get("A_TPose")
    if tpose_action is None:
        raise ValueError("UAL package is missing A_TPose rest clip")
    tpose_map = channelbag_map(tpose_action)

    def world_poses(cmap, frame):
        local = {name: eval_slot_matrix(bag, frame) for name, bag in cmap.items()}
        world = {}
        for name in source_order:
            if name not in local:
                continue
            parent = source_parents.get(name)
            world[name] = (world[parent] @ local[name]) if parent and parent in world else local[name]
        return world

    source_rest = world_poses(tpose_map, 0.0)
    # Match the source pelvis height to the production rig so UAL translations
    # never lift the character's hips off the legs.
    def retarget_clip(action_name, source_name, target_frames, loop, blade_dir):
        source_action = bpy.data.actions.get(source_name)
        if source_action is None:
            raise ValueError(f"UAL clip {source_name} is missing")
        cmap = channelbag_map(source_action)
        source_end = source_action.frame_range[1]
        samples = []
        previous = {}
        for frame_index in range(target_frames + 1):
            source_frame = (frame_index / target_frames) * source_end
            world = world_poses(cmap, source_frame)
            delta = {name: world[name].to_quaternion() @ source_rest[name].to_quaternion().inverted()
                     for name in base_bones if name in world}
            posed = {}
            frame_quats = {}
            for name in target_order:
                if name not in delta:
                    continue
                desired = delta[name] @ rest_rot[name]
                parent = target_parents[name]
                if parent and parent in posed:
                    local_rest = rest_rot[parent].inverted() @ rest_rot[name]
                    local_pose = (posed[parent] @ local_rest).inverted() @ desired
                else:
                    local_pose = rest_rot[name].inverted() @ desired
                local_pose.normalize()
                frame_quats[name] = local_pose
                posed[name] = desired
            # UAL moves the pelvis in source units. Rescale the translation to
            # the production leg length and leave the horizontal drift in
            # place only for the hit/death reactions (which are in-place).
            pelvis_delta = world["pelvis"].translation - source_rest["pelvis"].translation
            pelvis_loc = rest_rot["pelvis"].inverted() @ pelvis_delta
            # Weapon hold: blade kept at the requested world direction.
            blade_delta = aim_delta((0.0, 0.0, 1.0), blade_dir)
            fq, fd = _abs_quat(rest_rot, posed, engine.parent, "weapon_r", blade_delta)
            frame_quats["weapon_r"] = fq
            posed["weapon_r"] = fd
            # Cloth / plume secondary motion.
            phase = (frame_index % target_frames) / target_frames if loop else frame_index / target_frames
            angles = ual_cloth_angles(action_name, phase)
            for index, angle in enumerate(angles["cape"], start=1):
                name = f"cape_0{index}"
                fq, fd = _abs_quat(rest_rot, posed, engine.parent, name,
                                   Quaternion((1.0, 0.0, 0.0), math.radians(angle)))
                frame_quats[name] = fq
                posed[name] = fd
            for index, angle in enumerate(angles["tabard"], start=1):
                name = f"tabard_0{index}"
                fq, fd = _abs_quat(rest_rot, posed, engine.parent, name,
                                   Quaternion((1.0, 0.0, 0.0), math.radians(angle)))
                frame_quats[name] = fq
                posed[name] = fd
            for key in ("tasset_l", "tasset_r"):
                fq, fd = _abs_quat(rest_rot, posed, engine.parent, key,
                                   Quaternion((1.0, 0.0, 0.0), math.radians(angles[key])))
                frame_quats[key] = fq
                posed[key] = fd
            for index, angle in enumerate(angles["plume"], start=1):
                name = f"plume_0{index}"
                fq, fd = _abs_quat(rest_rot, posed, engine.parent, name,
                                   Quaternion((1.0, 0.0, 0.0), math.radians(angle)))
                frame_quats[name] = fq
                posed[name] = fd
            frame_quats = {name: q.normalized() for name, q in frame_quats.items()}
            sample = {name: (frame_quats[name], pelvis_loc if name == "pelvis" else None)
                      for name in frame_quats}
            samples.append(sample)
        if loop:
            first, last = samples[0], samples[-1]
            for name in first:
                if name in last:
                    last[name] = (first[name][0].copy(), first[name][1])
        return samples

    created = {}
    for action_name, (source_name, frames, loop) in UAL_CLIPS.items():
        samples = retarget_clip(action_name, source_name, frames, loop, UAL_BLADE_DIR[action_name])
        created[action_name] = write_action(rig, action_name, samples)

    for obj in list(empties.values()):
        bpy.data.objects.remove(obj, do_unlink=True)
    # Remove imported raw UAL actions and any leftover helper objects.
    for action in list(bpy.data.actions):
        if action.name not in created:
            bpy.data.actions.remove(action)
    for obj in list(scene.objects):
        if obj.type == "EMPTY":
            bpy.data.objects.remove(obj, do_unlink=True)
    return created


# ---------------------------------------------------------------------------
# Mesh assembly, validation, LOD and export
# ---------------------------------------------------------------------------

def bind_object_to_armature(obj, rig):
    obj.parent = rig
    modifier = obj.modifiers.new("Armature", "ARMATURE")
    modifier.object = rig
    modifier.use_vertex_groups = True


def normalize_color_attribute(obj):
    """Ensure a single corner BYTE_COLOR `Color` attribute (deterministic join)."""
    mesh = obj.data
    source = mesh.color_attributes.get("Color")
    if source is None:
        raise ValueError(f"{obj.name}: mesh is missing its Color attribute")
    if source.domain == "POINT":
        values = [tuple(source.data[loop.vertex_index].color) for loop in mesh.loops]
    else:
        values = [tuple(source.data[index].color) for index in range(len(mesh.loops))]
    attribute_name = source.name
    for attribute in list(mesh.color_attributes):
        mesh.color_attributes.remove(attribute)
    attribute = mesh.color_attributes.new(name=attribute_name, type="BYTE_COLOR", domain="CORNER")
    for index, value in enumerate(values):
        attribute.data[index].color = value
    mesh.color_attributes.active_color_name = attribute_name
    if hasattr(mesh.color_attributes, "render_color_index"):
        mesh.color_attributes.render_color_index = 0


def paint_body(body, rig, spec):
    """Vertex-colour the CC0 body: skin on exposed neck/face, leather gloves
    on the hands, dark cloth on limbs hidden under plate and sleeves."""
    palette = spec["palette"]
    skin = kit.color_from_hex(palette["skin"])
    skin_shadow = kit.color_from_hex("a87a62")[:3]
    glove = kit.color_from_hex(palette["leather_dark"])
    sleeve = kit.color_from_hex(palette["cloth_dark"])
    trousers = kit.color_from_hex(palette["trouser"])
    groups = {group.index: group.name for group in body.vertex_groups}
    neck_z = rig.data.bones["neck_01"].head_local.z
    colors = []
    for vertex in body.data.vertices:
        weights = {groups[item.group]: item.weight for item in vertex.groups if item.group in groups}
        hand = weights.get("hand_r", 0.0) + weights.get("hand_l", 0.0)
        forearm = weights.get("lowerarm_r", 0.0) + weights.get("lowerarm_l", 0.0)
        foot = weights.get("foot_r", 0.0) + weights.get("foot_l", 0.0)
        if hand > 0.30:
            color = glove[:3]
        elif forearm > 0.45:
            color = sleeve[:3]
        elif foot > 0.45:
            color = glove[:3]
        elif vertex.co.z > neck_z - 0.035:
            shade = clamp((neck_z + 0.16 - vertex.co.z) / 0.24, 0.0, 1.0)
            color = tuple(skin_shadow[i] * (1.0 - 0.55 * shade) + skin[i] * (0.55 + 0.45 * shade)
                          for i in range(3))
        else:
            color = trousers[:3]
        colors.append(color)
    mesh = body.data
    for attribute in list(mesh.color_attributes):
        mesh.color_attributes.remove(attribute)
    corner = mesh.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
    for loop in mesh.loops:
        corner.data[loop.index].color = (*colors[loop.vertex_index], 1.0)
    mesh.color_attributes.active_color_name = "Color"
    if hasattr(mesh.color_attributes, "render_color_index"):
        mesh.color_attributes.render_color_index = 0


def join_character_meshes(body, armor, rig):
    for obj in (body, armor):
        normalize_color_attribute(obj)
        bind_object_to_armature(obj, rig)
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    armor.select_set(True)
    bpy.context.view_layer.objects.active = body
    result = bpy.ops.object.join()
    if result != {"FINISHED"}:
        raise RuntimeError(f"character mesh join failed: {result}")
    joined = bpy.context.view_layer.objects.active
    joined.name = "SM_Waywatcher"
    joined.data.name = "SM_Waywatcher"
    joined.select_set(False)
    # Remove any degenerate slivers created at tangent seams before validation.
    topo = bmesh.new()
    try:
        topo.from_mesh(joined.data)
        bmesh.ops.dissolve_degenerate(topo, dist=1e-6, edges=list(topo.edges))
        for face in [item for item in topo.faces if item.calc_area() <= 1e-10]:
            topo.faces.remove(face)
        for vertex in [item for item in topo.verts if not item.link_faces]:
            topo.verts.remove(vertex)
        bmesh.ops.recalc_face_normals(topo, faces=topo.faces)
        topo.to_mesh(joined.data)
    finally:
        topo.free()
    joined.data.update(calc_edges=True)
    # Join may create a second (all-white) color layer; keep the merged one.
    for attribute in list(joined.data.color_attributes):
        if attribute.name != "Color":
            joined.data.color_attributes.remove(attribute)
    if not any(attribute.name == "Color" for attribute in joined.data.color_attributes):
        raise ValueError("joined mesh lost its Color attribute")
    joined.data.color_attributes.active_color_name = "Color"
    if hasattr(joined.data.color_attributes, "render_color_index"):
        joined.data.color_attributes.render_color_index = 0
    while len(joined.data.uv_layers) > 1:
        joined.data.uv_layers.remove(joined.data.uv_layers[-1])
    if len(joined.data.uv_layers) == 1:
        joined.data.uv_layers[0].name = "UVMap"
    # Guarantee the rest pose sits exactly on z=0 (catalog feet_between rule).
    for vertex in joined.data.vertices:
        if vertex.co.z < 0.0:
            vertex.co.z = 0.0
    joined.data.update()
    return joined


def limit_vertex_weights(obj, max_influences):
    """Collapse decimation can merge up to 5+ influences; keep and renormalise
    the strongest four so runtime skinning stays within the 4-bone contract."""
    groups = obj.vertex_groups
    for vertex in obj.data.vertices:
        entries = sorted(((item.group, item.weight) for item in vertex.groups if item.weight > 1e-5),
                         key=lambda pair: pair[1], reverse=True)
        kept = entries[:max_influences]
        dropped = [group_index for group_index, _weight in entries[max_influences:]]
        dropped.extend(item.group for item in vertex.groups
                       if item.weight <= 1e-5 and item.group not in dropped)
        for group_index in dropped:
            groups[group_index].remove([vertex.index])
        total = sum(weight for _, weight in kept)
        if total <= 1e-6:
            continue
        for group_index, weight in kept:
            groups[group_index].add([vertex.index], weight / total, "REPLACE")


def decimate_mesh(obj, ratio, label):
    for modifier in list(obj.modifiers):
        obj.modifiers.remove(modifier)
    decimate = obj.modifiers.new(label + " decimate", "DECIMATE")
    decimate.decimate_type = "COLLAPSE"
    decimate.ratio = ratio
    decimate.use_collapse_triangulate = True
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    result = bpy.ops.object.modifier_apply(modifier=decimate.name)
    if result != {"FINISHED"}:
        raise RuntimeError(f"{label} decimate failed: {result}")
    topo = bmesh.new()
    try:
        topo.from_mesh(obj.data)
        bmesh.ops.dissolve_degenerate(topo, dist=1e-5, edges=list(topo.edges))
        for face in [item for item in topo.faces if item.calc_area() <= 1e-9]:
            topo.faces.remove(face)
        for edge in [item for item in topo.edges if not item.link_faces]:
            topo.edges.remove(edge)
        for vertex in [item for item in topo.verts if not item.link_faces]:
            topo.verts.remove(vertex)
        bmesh.ops.recalc_face_normals(topo, faces=topo.faces)
        topo.to_mesh(obj.data)
    finally:
        topo.free()
    obj.data.update(calc_edges=True)
    if obj.data.validate(verbose=False):
        obj.data.update(calc_edges=True)
        if obj.data.validate(verbose=False):
            raise ValueError(f"{label} mesh is invalid")
    for vertex in obj.data.vertices:
        if vertex.co.z < 0.0:
            vertex.co.z = 0.0
    limit_vertex_weights(obj, 4)
    obj.select_set(False)


def make_lod(joined, rig, ratio):
    lod = joined.copy()
    lod.data = joined.data.copy()
    lod.name = "SM_Waywatcher_LOD1"
    lod.data.name = "SM_Waywatcher_LOD1"
    bpy.context.scene.collection.objects.link(lod)
    decimate_mesh(lod, ratio, "LOD1")
    bind_object_to_armature(lod, rig)
    return lod


def mesh_metrics(obj):
    mesh = obj.data
    mesh.calc_loop_triangles()
    return {
        "triangles": len(mesh.loop_triangles),
        "vertices": len(mesh.vertices),
        "materials": len([material for material in mesh.materials if material is not None]),
        "uv_layers": len(mesh.uv_layers),
    }


def vertex_godot_bounds(obj):
    matrix = obj.matrix_world
    corners = [matrix @ vertex.co for vertex in obj.data.vertices]
    x = [corner.x for corner in corners]
    y = [corner.z for corner in corners]
    z = [-corner.y for corner in corners]
    return {
        "min": [round(min(x), 4), round(min(y), 4), round(min(z), 4)],
        "max": [round(max(x), 4), round(max(y), 4), round(max(z), 4)],
    }


def validate_character_mesh(obj, rig, budget):
    metrics = mesh_metrics(obj)
    for key in ("triangles", "materials"):
        limit = budget.get(key)
        if limit is not None and not 0 < metrics[key] <= limit:
            raise ValueError(f"{key}: {metrics[key]} exceeds budget {limit} or is empty")
    bone_names = set(rig.data.bones.keys())
    for group in obj.vertex_groups:
        if group.name not in bone_names:
            raise ValueError(f"mesh weight references unknown bone {group.name}")
    for vertex in obj.data.vertices:
        weights = [item.weight for item in vertex.groups if item.weight > 1e-8]
        if not weights or len(weights) > 4:
            raise ValueError(f"vertex {vertex.index} has invalid bone influence count {len(weights)}")
        total = sum(weights)
        if abs(total - 1.0) > 2e-3:
            raise ValueError(f"vertex {vertex.index} weights sum to {total:.5f}")
    zero_faces = [polygon for polygon in obj.data.polygons if polygon.area <= 1e-10]
    if zero_faces:
        sample = [(obj.data.materials[polygon.material_index].name if obj.data.materials else "?",
                   [round(x, 3) for x in polygon.center], round(polygon.area, 10)) for polygon in zero_faces[:6]]
        raise ValueError(f"mesh contains {len(zero_faces)} zero-area faces: {sample}")
    if sum(1 for attribute in obj.data.color_attributes if attribute.name == "Color") != 1:
        raise ValueError("mesh must contain exactly one Color attribute")
    if obj.data.uv_layers.active is None or len(obj.data.uv_layers) != 1:
        raise ValueError("mesh must contain exactly one UV layer")
    return metrics


def glb_json(path):
    data = Path(path).read_bytes()
    chunk_length, chunk_type = struct.unpack_from("<II", data, 12)
    if chunk_type != 0x4E4F534A:
        raise ValueError("GLB JSON chunk missing")
    return json.loads(data[20:20 + chunk_length].decode("utf-8"))


def build_actions(rig, spec):
    engine = PoseEngine(rig)
    kit_ = PoseKit(rig, spec)
    created = {}
    # UAL-derived locomotion and reactions first (imports and cleans helpers).
    created.update(retarget_ual_clips(
        bpy.context.scene, rig, engine, REPO / spec["source"]["external_root"] / spec["source"]["animations"], spec))
    custom = {
        "combat_idle": lambda n: kit_.combat_idle_keys(n),
        "turn": lambda n: kit_.turn_keys(n),
        "attack": lambda n: kit_.combo_a_keys(n),
        "attack_combo_a": lambda n: kit_.combo_a_keys(n),
        "attack_combo_b": lambda n: kit_.combo_b_keys(n),
        "attack_combo_c": lambda n: kit_.combo_c_keys(n),
        "knockback": lambda n: kit_.knockback_keys(n),
        "stun": lambda n: kit_.stun_keys(n),
        "revive": lambda n: kit_.revive_keys(n),
        "hit": lambda n: kit_.hit_keys(n),
        "skill_flame_wheel": lambda n: kit_.skill_flame_wheel_keys(n),
        "skill_moon_cleave": lambda n: kit_.skill_moon_cleave_keys(n),
        "skill_iron_vow": lambda n: kit_.skill_iron_vow_keys(n),
        "skill_battle_trance": lambda n: kit_.skill_battle_trance_keys(n),
        "skill_half_moon": lambda n: kit_.skill_half_moon_keys(n),
        "skill_pierce_thrust": lambda n: kit_.skill_pierce_thrust_keys(n),
        "skill_fire_sword": lambda n: kit_.skill_fire_sword_keys(n),
        "skill_wild_charge": lambda n: kit_.skill_wild_charge_keys(n),
        "skill_sky_cleave": lambda n: kit_.skill_sky_cleave_keys(n),
        "skill_sun_chase": lambda n: kit_.skill_sun_chase_keys(n),
    }
    for name, builder in custom.items():
        frames, loop = ACTION_SPECS[name]
        created[name] = build_pose_action(rig, engine, name, builder(frames), frames, loop=loop)
    return created


def prepare_materials(spec, materials):
    if set(materials) != set(MATERIALS):
        raise ValueError(f"character materials must match {list(MATERIALS)}, got {sorted(materials)}")
    for name in MATERIALS:
        kit.create_textured_material(name, materials[name]["albedo"], materials[name]["orm"])
    ember = bpy.data.materials.get("WaywatcherEmber")
    principled = next(node for node in ember.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    principled.inputs["Emission Color"].default_value = (1.0, 0.28, 0.06, 1.0)
    principled.inputs["Emission Strength"].default_value = 3.2
    return {name: bpy.data.materials[name] for name in MATERIALS}


def build_character(spec, spec_sha256, glb_path, manifest_path, textures_dir):
    validate_spec(spec)
    source_root = verify_external_sources(spec)
    materials, texture_records = kit.load_material_textures(spec, textures_dir)
    for record in texture_records:
        if max(record["width"], record["height"]) > spec["budget"]["texture_max_px"]:
            raise ValueError(f"{record['name']}: texture exceeds budget texture_max_px")

    scene = kit.fresh_scene()
    scene.render.fps = 30
    rig, body = import_base_character(scene, spec, source_root, Path(tempfile.mkdtemp(prefix="waywatcher_base_")))
    add_extra_bones(rig, spec)
    actions = build_actions(rig, spec)
    if set(actions) != set(ACTION_SPECS):
        raise ValueError(f"actions mismatch: {sorted(actions)}")

    created_materials = prepare_materials(spec, materials)
    # Body: single textured material, skin/glove vertex colours, first UV set.
    paint_body(body, rig, spec)
    body.data.materials.clear()
    body.data.materials.append(created_materials["WaywatcherBody"])
    while len(body.data.uv_layers) > 1:
        body.data.uv_layers.remove(body.data.uv_layers[-1])
    if len(body.data.uv_layers) == 1:
        body.data.uv_layers[0].name = "UVMap"

    builder = kit.MeshBuilder(spec["palette"])
    build_armor(builder, rig, spec)
    armor_paths = {name: materials[name] for name in ("WaywatcherBody", "WaywatcherMetal", "WaywatcherEmber")}
    armor = kit.build_mesh_object(builder, "WarriorArmor", "WarriorArmor", armor_paths)

    joined = join_character_meshes(body, armor, rig)
    lod0_ratio = float(spec["lod"].get("lod0_decimate_ratio", 1.0))
    if 0.3 <= lod0_ratio < 0.999:
        decimate_mesh(joined, lod0_ratio, "LOD0")
        bind_object_to_armature(joined, rig)
        joined.data.color_attributes.active_color_name = "Color"
    lod1 = make_lod(joined, rig, spec["lod"]["decimate_ratio"])
    joined_metrics = validate_character_mesh(joined, rig, spec["budget"])
    lod_metrics = mesh_metrics(lod1)
    lod_ratio = round(lod_metrics["triangles"] / joined_metrics["triangles"], 4)
    if lod_ratio > spec["budget"]["lod1_max_ratio"]:
        raise ValueError(f"LOD1 ratio {lod_ratio} exceeds budget {spec['budget']['lod1_max_ratio']}")

    extents = kit.blender_extents(joined)
    if abs(extents["z"][0]) > 0.02:
        raise ValueError(f"character must stand on z=0, got {extents['z'][0]}")
    height = extents["z"][1] - extents["z"][0]
    if abs(height - spec["geometry"]["height_m"]) > 0.12:
        raise ValueError(f"character height {height:.3f} m is not close to authored {spec['geometry']['height_m']} m")
    bones = len(rig.data.bones)
    if bones > spec["budget"]["bones"]:
        raise ValueError(f"bones: {bones} exceeds budget {spec['budget']['bones']}")
    sockets = list(spec["sockets"])
    if any(socket not in rig.data.bones for socket in sockets):
        raise ValueError("sockets missing from skeleton")

    # Bind every action to one NLA strip so the glTF exporter emits all clips.
    rig.animation_data_create()
    rig.animation_data.action = None
    for track in list(rig.animation_data.nla_tracks):
        rig.animation_data.nla_tracks.remove(track)
    for name in sorted(actions):
        action = bpy.data.actions[name]
        rig.animation_data.action = action
        slot = rig.animation_data.action_slot
        track = rig.animation_data.nla_tracks.new()
        track.name = action.name
        strip = track.strips.new(action.name, int(action.frame_range[0]), action)
        strip.action_slot = slot
        track.mute = False
    rig.animation_data.action = None
    action_lengths = {name: round(bpy.data.actions[name].frame_range[1] / 30.0, 4) for name in sorted(actions)}
    for name, (frames, _loop) in ACTION_SPECS.items():
        expected = round(frames / 30.0, 4)
        if abs(action_lengths[name] - expected) > 0.001:
            raise ValueError(f"action {name} length {action_lengths[name]} != {expected}")
    loops = {name: bool(ACTION_SPECS[name][1]) for name in sorted(actions)}

    # The generator authors the warrior facing Blender -Y for convenient pose
    # targets. Godot actors face local -Z, so wrap the exported hierarchy in a
    # root node rotated 180 degrees around Z (glTF Y). Bone rest matrices and
    # every keyframe remain untouched; the visual front now matches the shared
    # snap_facing()/movement convention.
    root_node = bpy.data.objects.new("WaywatcherRoot", None)
    scene.collection.objects.link(root_node)
    root_node.rotation_euler[2] = math.pi
    rig.parent = root_node
    rig.matrix_parent_inverse = Matrix.Identity(4)
    bpy.context.view_layer.update()
    bounds = vertex_godot_bounds(joined)
    if abs(bounds["min"][1]) > 0.005:
        raise ValueError(f"character feet do not rest on y=0 ({bounds['min'][1]})")
    lod1_bounds = vertex_godot_bounds(lod1)
    sockets_list = sorted(sockets)
    metrics = {
        **joined_metrics,
        "bones": bones,
        "bone_names": sorted(bone.name for bone in rig.data.bones),
        "sockets": sockets_list,
        "animations": sorted(actions),
        "action_lengths_s": action_lengths,
        "loop_actions": loops,
        "attack_reference": spec["attack_reference"],
        "external_sources": [
            {"id": "quaternius.ubc.standard", "license": "CC0-1.0",
             "source": spec["source"]["manifest"], "use": "base body and 65-bone rig"},
            {"id": "quaternius.ual.standard", "license": "CC0-1.0",
             "source": spec["source"]["manifest"], "use": "idle/move/run/death/interact clips"},
            {"id": "legend-of-mir-2-acthit", "license": "timing reference only",
             "use": "attack rhythm (6x85 ms, impact on frame 3); no assets copied"},
        ],
    }
    lods = [
        {"level": 0, "node": joined.name, "triangles": joined_metrics["triangles"],
         "vertices": joined_metrics["vertices"], "materials": joined_metrics["materials"],
         "ratio": 1.0, "bounds_m": bounds},
        {"level": 1, "node": lod1.name, "triangles": lod_metrics["triangles"],
         "vertices": lod_metrics["vertices"], "materials": lod_metrics["materials"],
         "ratio": lod_ratio, "bounds_m": lod1_bounds},
    ]

    def export(target):
        bpy.ops.object.select_all(action="DESELECT")
        root_node.select_set(True)
        rig.select_set(True)
        joined.select_set(True)
        lod1.select_set(True)
        bpy.context.view_layer.objects.active = rig
        result = bpy.ops.export_scene.gltf(
            filepath=str(target), export_format="GLB", export_yup=True, use_selection=True,
            export_vertex_color="ACTIVE", export_cameras=False, export_lights=False,
            export_animations=True, export_animation_mode="ACTIONS", export_nla_strips=False,
            export_optimize_animation_size=True, export_optimize_animation_keep_anim_armature=True,
            export_force_sampling=True, export_skins=True, export_def_bones=False,
            export_rest_position_armature=True, export_anim_single_armature=True,
            export_apply=False, export_image_format="AUTO")
        if result != {"FINISHED"}:
            raise RuntimeError(f"GLB export did not finish: {result}")

    manifest = kit.export_and_write(
        spec, spec_sha256, glb_path, manifest_path, "production/generators/character.py",
        metrics, bounds, spec["budget"], export, textures=texture_records, lods=lods)
    document = glb_json(glb_path)
    exported_actions = sorted(item.get("name") for item in document.get("animations", []))
    if exported_actions != sorted(actions):
        raise ValueError(f"exported GLB animations {exported_actions} do not match {sorted(actions)}")
    if len(document.get("images", [])) != len(texture_records):
        raise ValueError(f"GLB embedded images {len(document.get('images', []))} != {len(texture_records)}")
    print(json.dumps({
        "id": spec["id"], "bytes": manifest["bytes"], "triangles": joined_metrics["triangles"],
        "lod1_triangles": lod_metrics["triangles"], "lod1_ratio": lod_ratio,
        "materials": joined_metrics["materials"], "bones": bones, "actions": len(actions),
        "height_m": round(height, 3), "sha256": manifest["sha256"][:16],
    }, ensure_ascii=False, sort_keys=True))
    return manifest


def main():
    spec, spec_sha256, glb_path, manifest_path, textures_dir = kit.prepare_cli("character")
    try:
        build_character(spec, spec_sha256, glb_path, manifest_path, textures_dir)
    except (OSError, ValueError, RuntimeError) as exc:
        raise SystemExit(f"Waywatcher build failed: {exc}")


if __name__ == "__main__":
    main()
