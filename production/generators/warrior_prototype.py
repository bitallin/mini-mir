"""Build the open-source warrior prototype with a Mir-aligned default slash.

Sources:
  * Quaternius Universal Base Characters (Standard, CC0 1.0) - base body and rig.
  * Quaternius Universal Animation Library (Standard, CC0 1.0) - idle/move/hit/death/interact.
  * Original Mini Legend armor, saber, textures, cloth secondary motion and the
    six-beat Mir2-style default attack (15 frames @ 30 fps = 500 ms; Mir2 HA
    ActHit is 6 frames x 85 ms = 510 ms with impact at frame 3 / 255 ms).

Run:
  blender --background --factory-startup --python-exit-code 1 \
    --python production/generators/warrior_prototype.py -- \
    production/art/prototypes/warrior/spec.json \
    <out.glb> <out.manifest.json> <textures_dir>
"""

import hashlib
import json
import math
import shutil
import sys
import tempfile
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(REPO / "tools" / "asset_pipeline"))

import asset_toolkit as kit  # noqa: E402
import textures as texlib  # noqa: E402

IDENT = Quaternion((1.0, 0.0, 0.0, 0.0))
GRIP = Vector((-0.795, 0.048, 1.432))
CAPE_BONES = [
    ("cape_01", (0.0, 0.145, 1.430), (0.0, 0.175, 1.160), "spine_03"),
    ("cape_02", (0.0, 0.175, 1.160), (0.0, 0.200, 0.870), "cape_01"),
    ("cape_03", (0.0, 0.200, 0.870), (0.0, 0.230, 0.580), "cape_02"),
]
TABARD_BONES = [
    ("tabard_01", (0.0, -0.145, 0.950), (0.0, -0.185, 0.720), "pelvis"),
    ("tabard_02", (0.0, -0.185, 0.720), (0.0, -0.205, 0.420), "tabard_01"),
]
WEAPON_BONE = ("weapon_r", tuple(GRIP), tuple(GRIP + Vector((-0.28, 0.0, 0.0))), "hand_r")
EXTRA_BONES = [WEAPON_BONE] + CAPE_BONES + TABARD_BONES

UAL_CLIPS = {
    "idle": ("Idle_Loop", 75, True),
    "move": ("Jog_Fwd_Loop", 28, True),
    "hit": ("Hit_Chest", 10, False),
    "death": ("Death01", 72, False),
    "interact": ("Interact", 60, False),
}

ARMOR_MATERIALS = {
    "WarriorSteel": "warrior_steel",
    "WarriorBrass": "warrior_brass",
    "WarriorLeather": "warrior_leather",
    "WarriorCloth": "warrior_cloth",
    "WarriorBlade": "warrior_blade",
    "WarriorEmber": "warrior_ember",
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
    if len(weights) == 1:
        return {next(iter(weights)): 1.0}
    return weights


def read_spec(path):
    raw = path.read_bytes()
    spec = json.loads(raw.decode("utf-8"))
    return spec, hashlib.sha256(raw).hexdigest()


def validate_spec(spec):
    """Fail before building anything when the spec contract is broken."""
    if spec.get("generator") != "warrior_prototype":
        raise ValueError("spec generator must be warrior_prototype")
    animations = spec.get("animations", {})
    expected = set(UAL_CLIPS) | {"attack"}
    if set(animations) != expected:
        raise ValueError(f"spec animations must be {sorted(expected)}")
    for name, (_, frames, loop) in UAL_CLIPS.items():
        entry = animations[name]
        if entry.get("frames") != frames or entry.get("loop") is not loop:
            raise ValueError(f"{name}: expected {frames} frames loop={loop}")
    attack = animations["attack"]
    if attack.get("loop") is not False or attack.get("frames", 0) <= 0:
        raise ValueError("attack must be a non-looping clip with positive frames")
    ref = attack.get("reference", {})
    required_ref = ("frames", "frame_time_ms", "impact_frame", "impact_ms", "total_ms",
                    "key_frames", "prototype_fps", "prototype_duration_ms",
                    "prototype_impact_frame", "prototype_impact_ms")
    missing = [key for key in required_ref if key not in ref]
    if missing:
        raise ValueError(f"attack reference missing fields: {missing}")
    if ref["frames"] <= 0 or ref["frame_time_ms"] <= 0:
        raise ValueError("Mir reference frame count and time must be positive")
    if ref["frames"] * ref["frame_time_ms"] != ref["total_ms"]:
        raise ValueError("Mir reference timing is inconsistent")
    if not 0 <= ref["impact_frame"] <= ref["frames"]:
        raise ValueError("Mir reference impact frame out of range")
    if ref["impact_frame"] * ref["frame_time_ms"] != ref["impact_ms"]:
        raise ValueError("Mir reference impact time is inconsistent")
    fps = ref["prototype_fps"]
    if fps != 30:
        raise ValueError("prototype clips must be authored at 30 fps")
    frames = attack["frames"]
    if abs(frames / fps * 1000.0 - ref["prototype_duration_ms"]) > 0.5:
        raise ValueError("prototype attack duration is inconsistent with frames")
    if not 0 <= ref["prototype_impact_frame"] <= frames:
        raise ValueError("prototype impact frame out of range")
    if abs(ref["prototype_impact_frame"] / fps * 1000.0 - ref["prototype_impact_ms"]) > 1.0:
        raise ValueError("prototype impact time is inconsistent with its frame")
    if abs(ref["prototype_duration_ms"] - ref["total_ms"]) > 30:
        raise ValueError("prototype attack duration deviates from Mir2 ActHit by more than 30 ms")
    if abs(ref["prototype_impact_ms"] - ref["impact_ms"]) > 20:
        raise ValueError("prototype attack impact deviates from Mir2 ActHit by more than 20 ms")
    key_frames = ref["key_frames"]
    if (not isinstance(key_frames, list) or len(key_frames) < 2
            or key_frames[0] != 0 or key_frames[-1] != frames
            or any(not isinstance(k, int) or k < 0 or k > frames for k in key_frames)
            or key_frames != sorted(set(key_frames))):
        raise ValueError("attack key_frames must be strictly increasing from 0 to the last frame")
    authored_frames = [key["frame"] for key in mir_attack_keys()]
    if authored_frames != key_frames:
        raise ValueError(f"authored attack key frames {authored_frames} != spec {key_frames}")
    if mir_attack_keys()[3]["frame"] != ref["prototype_impact_frame"]:
        raise ValueError("authored impact key frame does not match spec reference")
    budget = spec.get("budget", {})
    for key in ("triangles", "materials", "bones", "bytes", "texture_max_px"):
        if budget.get(key, 0) <= 0:
            raise ValueError(f"budget {key} must be positive")
    ratio = budget.get("lod1_max_ratio", 0.0)
    if not 0.0 < ratio < 1.0:
        raise ValueError("budget lod1_max_ratio must be between 0 and 1")
    decimate = spec.get("lod", {}).get("decimate_ratio", 0.0)
    if not 0.0 < decimate <= 1.0:
        raise ValueError("lod decimate_ratio must be in (0, 1]")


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
    base_gltf = root / spec["source"]["base_gltf"]
    anim_glb = root / spec["source"]["animations"]
    if not base_gltf.is_file() or not anim_glb.is_file():
        raise ValueError("external base character or animation library is missing")
    return root


def build_textures(spec, textures_dir):
    textures_dir.mkdir(parents=True, exist_ok=True)
    records = []
    for entry in spec["textures"]:
        payload = texlib.render_texture(entry)
        info = texlib.png_info(payload)
        if (info["width"], info["height"]) != (entry["width"], entry["height"]):
            raise ValueError(f"{entry['name']}: generated PNG dimensions mismatch")
        path = textures_dir / entry["name"]
        path.write_bytes(payload)
        records.append({
            "name": entry["name"],
            "material": entry["material"],
            "map": entry["map"],
            "width": entry["width"],
            "height": entry["height"],
            "color_space": entry["color_space"],
            "channels": entry["channels"],
            "sha256": hashlib.sha256(payload).hexdigest(),
            "bytes": len(payload),
            "origin": "procedural-original",
        })
    expected = {entry["name"] for entry in spec["textures"]}
    actual = {record["name"] for record in records}
    if expected != actual:
        raise ValueError("texture records do not match spec")
    return records


def material_texture_paths(spec, textures_dir):
    materials = {}
    for entry in spec["textures"]:
        materials.setdefault(entry["material"], {})[entry["map"]] = textures_dir / entry["name"]
    for name, paths in materials.items():
        if set(paths) != {"albedo", "orm"}:
            raise ValueError(f"material {name} requires albedo and ORM textures")
    return materials


# ---------------------------------------------------------------------------
# Base character import (Quaternius Universal Base Characters, CC0)
# ---------------------------------------------------------------------------

def prepare_base_import(spec, source_root, temp_dir):
    temp_dir.mkdir(parents=True, exist_ok=True)
    base_gltf = source_root / spec["source"]["base_gltf"]
    base_dir = base_gltf.parent
    tex_dir = base_dir.parent / "tex1k"
    gltf = json.loads(base_gltf.read_text(encoding="utf-8"))
    shutil.copy(base_dir / "Superhero_Male_FullBody.bin", temp_dir / "base.bin")
    gltf["buffers"][0]["uri"] = "base.bin"
    copied = set()
    for image in gltf.get("images", []):
        uri = image.get("uri", "")
        name = Path(uri).name
        if uri.startswith("../tex1k/") or name in {"T_Eye_Brown.png", "T_Superhero_Male_Dark.jpg",
                                                    "T_Superhero_Male_Normal.jpg",
                                                    "T_Superhero_Male_Roughness.jpg"}:
            src = tex_dir / name
            if not src.is_file():
                raise ValueError(f"base texture missing: {name}")
            target_name = name
        else:
            # Unused hair / eye-normal slots reference files the mirror does not ship;
            # keep the glTF valid by pointing them at an existing image.
            src = tex_dir / "T_Eye_Brown.png"
            target_name = "T_Eye_Brown.png"
        if target_name not in copied:
            shutil.copy(src, temp_dir / target_name)
            copied.add(target_name)
        image["uri"] = target_name
    patched = temp_dir / "base.gltf"
    patched.write_text(json.dumps(gltf), encoding="utf-8")
    return patched


def import_base_character(scene, spec, source_root, temp_dir):
    patched = prepare_base_import(spec, source_root, temp_dir)
    result = bpy.ops.import_scene.gltf(filepath=str(patched))
    if result != {"FINISHED"}:
        raise RuntimeError("base character import failed")
    rigs = [o for o in scene.objects if o.type == "ARMATURE"]
    if len(rigs) != 1:
        raise ValueError(f"expected one base armature, got {len(rigs)}")
    rig = rigs[0]
    rig.name = "Armature"
    rig.data.name = "Armature"
    base_material_names = {"MI_Superhero_Male", "MI_Eyes", "MI_Hair_1"}
    meshes = []
    for obj in list(scene.objects):
        if obj.type != "MESH":
            continue
        materials = {material.name for material in obj.data.materials if material is not None}
        if materials & base_material_names:
            meshes.append(obj)
        else:
            # Blender's glTF importer adds a display-only Icosphere helper object.
            bpy.data.objects.remove(obj, do_unlink=True)
    if len(meshes) != 3:
        raise ValueError(f"expected three base meshes, got {[m.name for m in meshes]}")
    renames = {"MI_Superhero_Male": "WarriorSkin", "MI_Eyes": "WarriorEyes", "MI_Hair_1": "WarriorHair"}
    for material in bpy.data.materials:
        if material.name in renames:
            material.name = renames[material.name]
    for obj in meshes:
        mesh = obj.data
        # Keep only the first UV set (the one base materials sample) and replace
        # the source COLOR_0/COLOR_1 layers with a white point colour layer so
        # the armor vertex colours merge cleanly on join.
        while len(mesh.uv_layers) > 1:
            mesh.uv_layers.remove(mesh.uv_layers[-1])
        for attr in list(mesh.color_attributes):
            mesh.color_attributes.remove(attr)
        attr = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="POINT")
        for index in range(len(mesh.vertices)):
            attr.data[index].color = (1.0, 1.0, 1.0, 1.0)
        mesh.color_attributes.active_color_name = "Color"
        if hasattr(mesh.color_attributes, "render_color_index"):
            mesh.color_attributes.render_color_index = 0
    return rig, meshes


def add_extra_bones(rig):
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    try:
        bones = rig.data.edit_bones
        for name, head, tail, parent in EXTRA_BONES:
            if name in bones:
                raise ValueError(f"duplicate extra bone {name}")
            if parent not in bones:
                raise ValueError(f"extra bone {name} parent {parent} is missing")
            bone = bones.new(name)
            bone.head = Vector(head)
            bone.tail = Vector(tail)
            bone.parent = bones[parent]
            bone.use_connect = False
            bone.use_deform = True
    finally:
        bpy.ops.object.mode_set(mode="OBJECT")
        rig.select_set(False)


# ---------------------------------------------------------------------------
# UAL retargeting (CC0 clips onto the Universal Base Characters skeleton)
# ---------------------------------------------------------------------------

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
    from mathutils import Matrix
    return (Matrix.Translation(Vector(loc)) @ quat.to_matrix().to_4x4()
            @ Matrix.Diagonal((scl[0], scl[1], scl[2], 1.0)))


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


def write_action(armature, name, frames_samples):
    """frames_samples: list of dict bone -> (Quaternion, location or None)."""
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
    for frame_index, sample in enumerate(frames_samples):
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


def retarget_ual(scene, rig, anim_path, spec):
    existing_actions = set(bpy.data.actions.keys())
    result = bpy.ops.import_scene.gltf(filepath=str(anim_path))
    if result != {"FINISHED"}:
        raise RuntimeError("UAL animation import failed")
    imported_actions = [action for action in bpy.data.actions if action.name not in existing_actions]
    empties = {o.name: o for o in scene.objects if o.type == "EMPTY"}
    base_bones = [b.name for b in rig.data.bones if b.name in empties]
    if len(base_bones) < 60:
        raise ValueError(f"UAL skeleton does not match base rig: {len(base_bones)} bones")
    bone_set = set(base_bones)
    source_parents = {name: (empties[name].parent.name
                             if empties[name].parent and empties[name].parent.name in bone_set else None)
                      for name in base_bones}
    source_order = parent_order(source_parents)
    target_parents = {name: (rig.data.bones[name].parent.name
                             if rig.data.bones[name].parent and rig.data.bones[name].parent.name in bone_set else None)
                      for name in base_bones}
    target_order = parent_order(target_parents)
    target_rest_rot = {name: rig.data.bones[name].matrix_local.to_quaternion() for name in base_bones}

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
    ratio = 1.700 / source_rest["Head"].translation.z

    def retarget_clip(source_name, target_frames, loop):
        source_action = bpy.data.actions.get(source_name)
        if source_action is None:
            raise ValueError(f"UAL clip {source_name} is missing")
        cmap = channelbag_map(source_action)
        samples = []
        previous = {}
        source_end = source_action.frame_range[1]
        for frame_index in range(target_frames + 1):
            # Sample the source at the same normalised time so looping clips close on
            # themselves at the end frame.
            source_frame = (frame_index / target_frames) * source_end
            world = world_poses(cmap, source_frame)
            delta = {name: world[name].to_quaternion() @ source_rest[name].to_quaternion().inverted()
                     for name in base_bones if name in world}
            if frame_index == 0 and "hand_r" in delta:
                clip_hand_delta[source_name] = delta["hand_r"].copy()
            posed = {}
            frame_quats = {}
            for name in target_order:
                if name not in delta:
                    continue
                desired = delta[name] @ target_rest_rot[name]
                parent = target_parents[name]
                if parent and parent in posed:
                    local_rest = target_rest_rot[parent].inverted() @ target_rest_rot[name]
                    local_pose = (posed[parent] @ local_rest).inverted() @ desired
                else:
                    local_pose = target_rest_rot[name].inverted() @ desired
                local_pose = local_pose.normalized()
                if name in previous and local_pose.dot(previous[name]) < 0.0:
                    local_pose.negate()
                frame_quats[name] = local_pose
                posed[name] = desired
            previous = frame_quats
            offset = (world["pelvis"].translation - source_rest["pelvis"].translation) * ratio
            pelvis_loc = target_rest_rot["pelvis"].inverted() @ offset
            sample = {name: (frame_quats[name], pelvis_loc if name == "pelvis" else None)
                      for name in frame_quats}
            samples.append(sample)
        # End frame for loop clips must match frame 0 exactly.
        if samples and loop:
            first = samples[0]
            last_sample = samples[-1]
            for name, (quat, loc) in first.items():
                if name in last_sample:
                    last_sample[name] = (quat.copy(), loc)
        return samples

    clip_hand_delta = {}
    all_samples = {}
    for action_name, (source_name, frames, loop) in UAL_CLIPS.items():
        expected = spec["animations"][action_name]["frames"]
        if expected != frames:
            raise ValueError(f"{action_name}: expected {expected} frames, UAL clip mapped to {frames}")
        all_samples[action_name] = retarget_clip(source_name, frames, loop)
    # The saber bone is rigidly parented to hand_r. Rotate it by a constant local
    # wrist offset derived from the idle hand so the blade rests angled down-back
    # beside the right leg instead of hanging vertically in front of the knees.
    idle_hand_delta = clip_hand_delta["Idle_Loop"]
    weapon_rest = rig.data.bones["weapon_r"].matrix_local.to_quaternion()
    current_dir = idle_hand_delta @ Vector((-1.0, 0.0, 0.0))
    target_dir = Vector((-0.30, 0.32, -0.90)).normalized()
    align = current_dir.rotation_difference(target_dir)
    grip_offset = (weapon_rest.inverted() @ idle_hand_delta.inverted() @ align
                   @ idle_hand_delta @ weapon_rest).normalized()
    created = {}
    for action_name, samples in all_samples.items():
        for sample in samples:
            sample["weapon_r"] = (grip_offset.copy(), None)
        created[action_name] = write_action(rig, action_name, samples)

    # Remove imported UAL helper objects and raw clips, keeping only our actions.
    for obj in list(empties.values()):
        data = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
    for action in list(bpy.data.actions):
        if action.name not in {"idle", "move", "attack", "hit", "death", "interact"}:
            bpy.data.actions.remove(action)
    for obj in list(scene.objects):
        if obj.type == "EMPTY":
            bpy.data.objects.remove(obj, do_unlink=True)
    return created


# ---------------------------------------------------------------------------
# Armor, cloth and saber geometry
# ---------------------------------------------------------------------------

def make_torso_weights(side=0):
    def weights(v):
        z = v.z
        if z < 0.98:
            return {"pelvis": 1.0}
        if z < 1.12:
            return blend("pelvis", "spine_01", (z - 0.98) / 0.14)
        if z < 1.26:
            return blend("spine_01", "spine_02", (z - 1.12) / 0.14)
        if z < 1.40:
            return blend("spine_02", "spine_03", (z - 1.26) / 0.14)
        return {"spine_03": 1.0}
    return weights


def make_leg_weights(side):
    def weights(v):
        z = v.z
        if z < 0.48:
            return {"calf_" + side: 1.0}
        if z < 0.56:
            return blend("calf_" + side, "thigh_" + side, (z - 0.48) / 0.08)
        if z < 0.89:
            return {"thigh_" + side: 1.0}
        return blend("thigh_" + side, "pelvis", min(1.0, (z - 0.89) / 0.09))
    return weights


def make_cape_weights(v):
    z = v.z
    if z >= 1.36:
        return {"spine_03": 1.0}
    if z >= 1.17:
        return blend("spine_03", "cape_01", (1.36 - z) / 0.19)
    if z >= 0.97:
        return blend("cape_01", "cape_02", (1.17 - z) / 0.20)
    if z >= 0.78:
        return blend("cape_02", "cape_03", (0.97 - z) / 0.19)
    return {"cape_03": 1.0}


def make_tabard_weights(v):
    z = v.z
    if z >= 0.90:
        return {"pelvis": 1.0}
    if z >= 0.70:
        return blend("pelvis", "tabard_01", (0.90 - z) / 0.20)
    if z >= 0.50:
        return blend("tabard_01", "tabard_02", (0.70 - z) / 0.20)
    return {"tabard_02": 1.0}


def make_color_steel(palette):
    return lambda v: "steel_light" if v.y < -0.06 else ("steel_dark" if v.y > 0.12 else "steel")


def add_blade_solid(builder, centers, widths, thicknesses, material, color_fn, weights):
    sides = 5
    sections = []
    for (cx, cy, cz), width, thick in zip(centers, widths, thicknesses):
        half = thick * 0.5
        dy = [width, -width * 0.55, -width, -width * 0.55, width]
        dz = [half, half, 0.0, -half, -half]
        sections.append([(cx, cy + y, cz + z) for y, z in zip(dy, dz)])
    vertices = []
    for section in sections:
        vertices.extend(section)
    faces = [tuple(reversed(range(sides))), tuple(range((len(sections) - 1) * sides, len(sections) * sides))]
    for row in range(len(sections) - 1):
        for i in range(sides):
            j = (i + 1) % sides
            faces.append((row * sides + i, row * sides + j, (row + 1) * sides + j, (row + 1) * sides + i))
    builder.add(vertices, faces, material, color_fn, weights, smooth=False, context="saber blade")


def build_gear(builder, spec):
    palette = spec["palette"]

    def gradient(key_low, key_high, low, high):
        low_rgb = kit.color_from_hex(palette[key_low])
        high_rgb = kit.color_from_hex(palette[key_high])

        def fn(v):
            t = clamp((v.z - low) / (high - low))
            return tuple(low_rgb[i] * (1.0 - t) + high_rgb[i] * t for i in range(3))
        return fn

    def shade_steel(v):
        if v.y < -0.075:
            return "steel_light"
        if v.y > 0.12:
            return "steel_dark"
        return "steel"

    # --- trousers and leg armour -------------------------------------------
    for side, sign in ((".r", -1.0), (".l", 1.0)):
        bs = side[1]
        cx = 0.118 * sign
        rings = [
            (cx, 0.070, 0.140, 0.050, 0.056),
            (cx, 0.080, 0.300, 0.062, 0.071),
            (cx, 0.072, 0.450, 0.072, 0.082),
            (cx, 0.055, 0.550, 0.078, 0.092),
            (cx, 0.036, 0.700, 0.093, 0.109),
            (0.116 * sign, 0.030, 0.850, 0.100, 0.116),
            (0.112 * sign, 0.032, 0.925, 0.098, 0.112),
        ]
        verts, faces = kit.loft_geometry(rings, 12, 0.0, smooth=True)
        builder.add(verts, faces, "WarriorCloth", "trouser", make_leg_weights(side[1]),
                    smooth=True, context="trouser" + side)

        # Boot shell (leather) with a steel toe cap.
        boot_cx = 0.131 * sign
        boot_rings = [
            (boot_cx, 0.004, 0.000, 0.064, 0.146),
            (boot_cx, 0.004, 0.030, 0.070, 0.158),
            (boot_cx, 0.018, 0.075, 0.068, 0.145),
            (boot_cx, 0.045, 0.120, 0.060, 0.098),
            (0.118 * sign, 0.062, 0.175, 0.058, 0.080),
        ]
        verts, faces = kit.loft_geometry(boot_rings, 12, 0.0, smooth=True)
        builder.add(verts, faces, "WarriorLeather", gradient("sole", "leather_light", 0.0, 0.18),
                    {"foot_" + bs: 1.0}, smooth=True, context="boot" + side)
        # Sabaton / toe cap.
        verts, faces = kit.loft_geometry([
            (boot_cx, -0.085, 0.015, 0.060, 0.068),
            (boot_cx, -0.080, 0.050, 0.064, 0.062),
            (boot_cx, -0.055, 0.085, 0.056, 0.045),
        ], 10, 0.0, smooth=True)
        builder.add(verts, faces, "WarriorSteel", "steel_light", {"foot_" + bs: 1.0},
                    smooth=True, context="sabaton" + side)
        # Greave.
        greave_rings = [
            (cx, 0.060, 0.160, 0.070, 0.080),
            (cx, 0.072, 0.300, 0.078, 0.090),
            (cx, 0.070, 0.410, 0.084, 0.095),
            (cx, 0.058, 0.480, 0.080, 0.090),
        ]
        verts, faces = kit.loft_geometry(greave_rings, 12, 0.0, smooth=True)
        builder.add(verts, faces, "WarriorSteel", shade_steel, {"calf_" + bs: 1.0},
                    smooth=True, context="greave" + side)
        # Greave brass top band.
        verts, faces = kit.loft_geometry([
            (cx, 0.070, 0.438, 0.087, 0.098),
            (cx, 0.066, 0.462, 0.088, 0.099),
        ], 12, 0.0, smooth=True)
        builder.add(verts, faces, "WarriorBrass", "brass", {"calf_" + bs: 1.0},
                    smooth=True, context="greave band" + side)
        # Knee cop and central ridge.
        verts, faces = kit.octahedron_geometry((cx, -0.006, 0.505), 0.060, 0.082, 0.048)
        builder.add(verts, faces, "WarriorSteel", "steel_light",
                    {"thigh_" + bs: 0.45, "calf_" + bs: 0.55}, context="knee cop" + side)
        verts, faces = kit.taper_geometry([
            (cx, -0.045, 0.565), (cx, -0.058, 0.505), (cx, -0.040, 0.445),
        ], [0.012, 0.018, 0.010], 4)
        builder.add(verts, faces, "WarriorBrass", "brass",
                    {"thigh_" + bs: 0.45, "calf_" + bs: 0.55}, context="knee ridge" + side)

    # --- torso under-tunic, cuirass, lames ---------------------------------
    tunic_rings = [
        (0.0, 0.015, 0.880, 0.195, 0.136),
        (0.0, 0.020, 0.960, 0.190, 0.136),
        (0.0, 0.012, 1.080, 0.172, 0.126),
        (0.0, 0.010, 1.200, 0.192, 0.142),
        (0.0, 0.014, 1.320, 0.225, 0.156),
        (0.0, 0.020, 1.420, 0.242, 0.155),
        (0.0, 0.020, 1.480, 0.180, 0.132),
        (0.0, 0.016, 1.520, 0.118, 0.108),
    ]
    verts, faces = kit.loft_geometry(tunic_rings, 14, 0.0, smooth=True)
    torso_w = make_torso_weights()
    builder.add(verts, faces, "WarriorCloth", "cloth_dark", torso_w, smooth=True, context="under tunic")

    cuirass_rings = [
        (0.0, 0.012, 1.020, 0.178, 0.132),
        (0.0, 0.006, 1.100, 0.170, 0.130),
        (0.0, 0.008, 1.200, 0.198, 0.148),
        (0.0, 0.012, 1.320, 0.234, 0.164),
        (0.0, 0.018, 1.420, 0.250, 0.162),
        (0.0, 0.020, 1.470, 0.208, 0.148),
        (0.0, 0.018, 1.505, 0.132, 0.116),
    ]
    verts, faces = kit.loft_geometry(cuirass_rings, 16, 0.0, smooth=True)
    builder.add(verts, faces, "WarriorSteel", shade_steel, torso_w, smooth=True, context="cuirass")

    # Raised sternum keel and chest crest with ember gem.
    verts, faces = kit.taper_geometry([
        (0.0, -0.128, 1.050), (0.0, -0.146, 1.180), (0.0, -0.166, 1.310),
        (0.0, -0.170, 1.400), (0.0, -0.130, 1.470),
    ], [0.016, 0.022, 0.026, 0.022, 0.012], 6)
    builder.add(verts, faces, "WarriorSteel", "steel_light", torso_w, smooth=True, context="keel")
    verts, faces = kit.octahedron_geometry((0.0, -0.186, 1.330), 0.050, 0.070, 0.016)
    builder.add(verts, faces, "WarriorBrass", "brass", {"spine_03": 1.0}, context="chest crest")
    verts, faces = kit.octahedron_geometry((0.0, -0.202, 1.330), 0.022, 0.034, 0.012)
    builder.add(verts, faces, "WarriorEmber", "ember", {"spine_03": 1.0}, context="chest ember")

    # Overlapping abdominal lames with side rivets.
    for index, (z0, z1, rx, ry) in enumerate([(0.975, 1.030, 0.206, 0.150),
                                              (1.020, 1.078, 0.198, 0.144),
                                              (1.068, 1.122, 0.184, 0.138)]):
        verts, faces = kit.loft_geometry([
            (0.0, 0.008, z0, rx, ry),
            (0.0, 0.008, (z0 + z1) * 0.5, rx + 0.006, ry + 0.006),
            (0.0, 0.008, z1, rx - 0.004, ry - 0.004),
        ], 14, 0.0, smooth=True)
        builder.add(verts, faces, "WarriorSteel",
                    "steel_light" if index == 2 else "steel_dark", torso_w,
                    smooth=True, context=f"abdominal lame {index}")
        for sign in (-1.0, 1.0):
            verts, faces = kit.octahedron_geometry((sign * (rx - 0.006), -0.070, (z0 + z1) * 0.5),
                                                   0.016, 0.016, 0.012)
            builder.add(verts, faces, "WarriorBrass", "brass", torso_w, context="lame rivet")

    # Gorget ring and crimson scarf.
    verts, faces = kit.loft_geometry([
        (0.0, 0.018, 1.492, 0.146, 0.122),
        (0.0, 0.018, 1.522, 0.138, 0.116),
        (0.0, 0.018, 1.548, 0.112, 0.100),
    ], 14, 0.0, smooth=True)
    builder.add(verts, faces, "WarriorSteel", "steel_dark",
                {"spine_03": 0.7, "neck_01": 0.3}, smooth=True, context="gorget")
    verts, faces = kit.loft_geometry([
        (0.0, 0.018, 1.500, 0.134, 0.116),
        (0.0, 0.018, 1.545, 0.122, 0.108),
        (0.0, 0.018, 1.585, 0.108, 0.096),
    ], 12, 0.0, smooth=True)
    builder.add(verts, faces, "WarriorCloth", "crimson",
                {"spine_03": 0.4, "neck_01": 0.6}, smooth=True, context="scarf")

    # --- sleeves, bracers, pauldrons ---------------------------------------
    for side, sign in ((".r", -1.0), (".l", 1.0)):
        bs = side[1]
        # Upper-arm cloth sleeve.
        sleeve = [(0.225 * sign, 0.064, 1.456), (0.335 * sign, 0.068, 1.456),
                  (0.458 * sign, 0.072, 1.456)]
        verts, faces = kit.taper_geometry(sleeve, [0.086, 0.078, 0.066], 10)
        builder.add(verts, faces, "WarriorCloth", "trouser", {"upperarm_" + bs: 1.0},
                    smooth=True, context="sleeve" + side)
        # Forearm bracer.
        bracer = [(0.492 * sign, 0.071, 1.456), (0.560 * sign, 0.070, 1.456),
                  (0.645 * sign, 0.067, 1.456), (0.704 * sign, 0.065, 1.456)]
        verts, faces = kit.taper_geometry(bracer, [0.076, 0.080, 0.066, 0.055], 10)
        builder.add(verts, faces, "WarriorSteel", shade_steel, {"lowerarm_" + bs: 1.0},
                    smooth=True, context="bracer" + side)
        for offset in (0.510, 0.686):
            verts, faces = kit.taper_geometry([(offset * sign, 0.070, 1.456),
                                               ((offset + 0.022) * sign, 0.070, 1.456)],
                                              [0.084 if offset < 0.6 else 0.068,
                                               0.084 if offset < 0.6 else 0.068], 10)
            builder.add(verts, faces, "WarriorBrass", "brass", {"lowerarm_" + bs: 1.0},
                        smooth=True, context="bracer band" + side)
        # Hand guard plate on the back of the hand.
        verts, faces = kit.loft_geometry([
            (0.735 * sign, 0.065, 1.484, 0.028, 0.030),
            (0.800 * sign, 0.060, 1.478, 0.030, 0.032),
            (0.855 * sign, 0.055, 1.466, 0.022, 0.026),
        ], 8, 0.0, smooth=True)
        builder.add(verts, faces, "WarriorSteel", "steel_dark", {"hand_" + bs: 1.0},
                    smooth=True, context="hand guard" + side)

        # Layered pauldrons: the sword arm carries the larger spiked guard.
        scale = 1.0 if side == ".r" else 0.9
        shoulder_x = 0.0
        cap = [
            ((0.160 + shoulder_x) * sign, 0.062, 1.478),
            (0.212 * sign, 0.065, 1.492),
            (0.278 * sign, 0.068, 1.480),
            (0.335 * sign, 0.068, 1.462),
        ]
        verts, faces = kit.taper_geometry(cap, [0.080 * scale, 0.124 * scale, 0.136 * scale,
                                                0.112 * scale], 12)
        shoulder_weights = {"upperarm_" + bs: 0.55, "clavicle_" + bs: 0.45}
        builder.add(verts, faces, "WarriorSteel", shade_steel, shoulder_weights,
                    smooth=True, context="pauldron cap" + side)
        layer2 = [(0.272 * sign, 0.068, 1.464), (0.335 * sign, 0.070, 1.456),
                  (0.398 * sign, 0.070, 1.452), (0.444 * sign, 0.070, 1.450)]
        verts, faces = kit.taper_geometry(layer2, [0.110 * scale, 0.114 * scale,
                                                    0.102 * scale, 0.084 * scale], 12)
        builder.add(verts, faces, "WarriorSteel", "steel_dark",
                    {"upperarm_" + bs: 0.88, "clavicle_" + bs: 0.12},
                    smooth=True, context="pauldron lame" + side)
        layer3 = [(0.360 * sign, 0.070, 1.452), (0.412 * sign, 0.070, 1.451),
                  (0.462 * sign, 0.070, 1.450)]
        verts, faces = kit.taper_geometry(layer3, [0.094 * scale, 0.092 * scale, 0.076 * scale], 12)
        builder.add(verts, faces, "WarriorSteel", "steel_dark",
                    {"upperarm_" + bs: 0.94, "clavicle_" + bs: 0.06},
                    smooth=True, context="pauldron lower lame" + side)
        # Brass crest ridge on top of the cap.
        verts, faces = kit.taper_geometry([
            (0.172 * sign, 0.065, 1.558 * scale if False else 1.558),
            (0.245 * sign, 0.066, 1.612),
            (0.322 * sign, 0.068, 1.578),
        ], [0.022, 0.032, 0.018], 5)
        builder.add(verts, faces, "WarriorBrass", "brass", shoulder_weights,
                    smooth=True, context="pauldron crest" + side)
        # Back-swept spikes: two on the sword arm, one smaller on the off arm.
        spikes = [((0.268 * sign, 0.095, 1.575), (0.250 * sign, 0.205, 1.760), 0.040, 0.006)]
        if side == ".r":
            spikes.append(((0.198 * sign, 0.105, 1.570), (0.165 * sign, 0.215, 1.715), 0.032, 0.005))
        else:
            spikes[0] = ((0.268 * sign, 0.095, 1.560), (0.256 * sign, 0.180, 1.690), 0.032, 0.005)
        for base, tip, r0, r1 in spikes:
            mid = tuple((base[i] + tip[i]) * 0.5 + Vector((0.0, 0.02, 0.03))[i] for i in range(3))
            verts, faces = kit.taper_geometry([base, mid, tip], [r0, r0 * 0.5, r1], 5)
            builder.add(verts, faces, "WarriorSteel", gradient("brass_dark", "brass", 1.56, 1.76),
                        shoulder_weights, context="pauldron spike" + side)

    # --- belt, tassets, tabard ---------------------------------------------
    verts, faces = kit.loft_geometry([
        (0.0, 0.012, 0.930, 0.208, 0.152),
        (0.0, 0.012, 0.965, 0.214, 0.157),
        (0.0, 0.012, 1.000, 0.204, 0.150),
        (0.0, 0.012, 1.026, 0.192, 0.142),
    ], 16, 0.0, smooth=True)
    builder.add(verts, faces, "WarriorLeather", "leather",
                {"pelvis": 0.7, "spine_01": 0.3}, smooth=True, context="belt")
    verts, faces = kit.octahedron_geometry((0.0, -0.152, 0.975), 0.056, 0.050, 0.024)
    builder.add(verts, faces, "WarriorBrass", "brass", {"pelvis": 1.0}, context="belt buckle")
    verts, faces = kit.octahedron_geometry((0.0, -0.172, 0.975), 0.024, 0.028, 0.014)
    builder.add(verts, faces, "WarriorEmber", "ember", {"pelvis": 1.0}, context="buckle ember")

    for side, sign in ((".r", -1.0), (".l", 1.0)):
        bs = side[1]
        # Two layered hip tassets wrapping the outside of each thigh.
        for layer_index, (top_z, bottom_z, flare) in enumerate([(0.945, 0.770, 0.026),
                                                                (0.820, 0.610, 0.052)]):
            rows = []
            for r in range(4):
                t = r / 3.0
                z = top_z + (bottom_z - top_z) * t
                width_scale = 1.0 - 0.18 * t if layer_index else 1.0 - 0.10 * t
                row = []
                for c in range(4):
                    s = -1.0 + 2.0 * c / 3.0
                    y = 0.005 + s * 0.118 * width_scale
                    bulge = 1.0 - 0.16 * (s * s)
                    x = sign * (0.210 + flare * t + 0.046 * bulge)
                    row.append((x, y, z))
                rows.append(row)
            verts, faces = kit.sheet_geometry(rows, 0.020, axis=(1.0, 0.0, 0.0))
            weights = (lambda v, s=bs: blend("pelvis", "thigh_" + s, clamp((0.95 - v.z) / 0.36) * 0.62))
            builder.add(verts, faces, "WarriorSteel",
                        "steel_dark" if layer_index == 0 else shade_steel, weights,
                        context="tasset" + side)
            # Brass edge along the bottom row.
            edge = [(row[0][0] + sign * 0.012, row[0][1], row[0][2]) for row in []]
            del edge
            last = rows[-1]
            verts, faces = kit.taper_geometry([(p[0] + sign * 0.012, p[1], p[2]) for p in last],
                                              [0.010] * len(last), 4)
            builder.add(verts, faces, "WarriorBrass", "brass", weights, context="tasset trim" + side)

    # Front tabard (crimson) with pointed tattered hem and brass leaf sigil.
    tabard_rows = []
    row_z = [0.985, 0.820, 0.650, 0.490, 0.390]
    row_w = [0.235, 0.250, 0.268, 0.286, 0.278]
    for r in range(5):
        t = r / 4.0
        points = []
        for c in range(5):
            s = -1.0 + 2.0 * c / 4.0
            x = s * row_w[r] * 0.5
            y = -0.150 - 0.075 * t - 0.020 * (1.0 - abs(s)) - 0.010 * math.cos(s * math.pi)
            z = row_z[r]
            if r == 4 and abs(s) < 0.01:
                z -= 0.060
            elif r == 4 and abs(s) < 0.51:
                z -= 0.022
            points.append((x, y, z))
        tabard_rows.append(points)
    verts, faces = kit.sheet_geometry(tabard_rows, 0.016, axis=(0.0, 1.0, 0.0))
    builder.add(verts, faces, "WarriorCloth", gradient("crimson_dark", "crimson", 0.35, 0.95),
                make_tabard_weights, smooth=True, context="tabard")
    # Brass hem trim and ivory inner panel.
    outline = [(p[0], p[1] - 0.010, p[2]) for p in tabard_rows[-1]]
    verts, faces = kit.taper_geometry(outline, [0.008] * len(outline), 4)
    builder.add(verts, faces, "WarriorBrass", "brass", make_tabard_weights, context="tabard hem")
    verts, faces = kit.octahedron_geometry((0.0, -0.214, 0.740), 0.040, 0.058, 0.014)
    builder.add(verts, faces, "WarriorBrass", "brass", {"tabard_01": 1.0}, context="tabard sigil")

    # --- cape --------------------------------------------------------------
    cape_rows = []
    row_z = [1.440, 1.280, 1.090, 0.890, 0.690, 0.500, 0.340]
    row_w = [0.430, 0.486, 0.548, 0.606, 0.660, 0.706, 0.744]
    for r in range(7):
        t = r / 6.0
        points = []
        for c in range(7):
            s = -1.0 + 2.0 * c / 6.0
            x = s * row_w[r] * 0.5
            wave = 0.032 * math.cos(s * math.pi * 1.5) * (0.25 + 0.75 * t)
            y = 0.178 + 0.075 * t + wave
            z = row_z[r]
            if r == 6:
                z += [0.030, -0.020, -0.052, 0.010, -0.058, -0.026, 0.024][c]
            points.append((x, y, z))
        cape_rows.append(points)
    verts, faces = kit.sheet_geometry(cape_rows, 0.014, axis=(0.0, 1.0, 0.0))
    builder.add(verts, faces, "WarriorCloth", gradient("crimson_dark", "crimson", 0.30, 1.42),
                make_cape_weights, smooth=True, context="cape")
    # Brass hem accents and shoulder clasps.
    hem = [(p[0], p[1] + 0.010, p[2] + 0.014) for p in cape_rows[-1]]
    verts, faces = kit.taper_geometry(hem, [0.008] * len(hem), 4)
    builder.add(verts, faces, "WarriorBrass", "brass", make_cape_weights, context="cape hem")
    for sign in (-1.0, 1.0):
        verts, faces = kit.octahedron_geometry((sign * 0.200, -0.112, 1.455), 0.044, 0.044, 0.020)
        builder.add(verts, faces, "WarriorBrass", "brass", {"spine_03": 1.0},
                    context="cape clasp")

    # --- helmet ------------------------------------------------------------
    head_w = {"Head": 1.0}
    dome = [
        (0.0, 0.010, 1.735, 0.112, 0.126),
        (0.0, 0.010, 1.785, 0.112, 0.124),
        (0.0, 0.012, 1.835, 0.096, 0.108),
        (0.0, 0.012, 1.875, 0.062, 0.072),
        (0.0, 0.010, 1.896, 0.018, 0.022),
    ]
    verts, faces = kit.loft_geometry(dome, 14, 0.0, smooth=True)
    builder.add(verts, faces, "WarriorSteel", shade_steel, head_w, smooth=True, context="helm dome")
    # Brass brow band.
    verts, faces = kit.loft_geometry([
        (0.0, 0.010, 1.724, 0.118, 0.132),
        (0.0, 0.010, 1.756, 0.119, 0.131),
        (0.0, 0.010, 1.772, 0.114, 0.127),
    ], 14, 0.0, smooth=True)
    builder.add(verts, faces, "WarriorBrass", "brass", head_w, smooth=True, context="helm brow band")
    # Back aventail wrapping the skull and neck.
    aven_rows = []
    for r, (z, radius) in enumerate([(1.730, 0.118), (1.665, 0.124),
                                     (1.600, 0.130), (1.545, 0.136)]):
        row = []
        for c in range(7):
            angle = math.radians(-105.0 + 210.0 * c / 6.0)
            row.append((radius * math.sin(angle), 0.010 + radius * math.cos(angle), z))
        aven_rows.append(row)
    verts, faces = kit.sheet_geometry(aven_rows, 0.012, axis=(0.0, 1.0, 0.0))
    builder.add(verts, faces, "WarriorSteel", "steel_dark", head_w, context="helm aventail")
    last_row = aven_rows[-1]
    verts, faces = kit.taper_geometry(last_row, [0.008] * len(last_row), 4)
    builder.add(verts, faces, "WarriorBrass", "brass", head_w, context="helm aventail trim")
    # Cheek guards and nasal bar.
    for sign in (-1.0, 1.0):
        rows = []
        for z, y0, y1 in [(1.710, -0.070, 0.046), (1.655, -0.062, 0.060), (1.598, -0.032, 0.052)]:
            row = []
            for c in range(3):
                y = y0 + (y1 - y0) * c / 2.0
                x = sign * (0.110 + 0.014 * (1.0 - abs((y - (y0 + y1) * 0.5) / max(1e-3, (y1 - y0) * 0.5))))
                row.append((x, y, z))
            rows.append(row)
        verts, faces = kit.sheet_geometry(rows, 0.014, axis=(1.0, 0.0, 0.0))
        builder.add(verts, faces, "WarriorSteel", "steel_dark", head_w, context="cheek guard")
        verts, faces = kit.octahedron_geometry((sign * 0.122, 0.018, 1.665), 0.010, 0.020, 0.020)
        builder.add(verts, faces, "WarriorBrass", "brass", head_w, context="cheek rivet")
    verts, faces = kit.taper_geometry([
        (0.0, -0.118, 1.752), (0.0, -0.132, 1.685), (0.0, -0.128, 1.612),
    ], [0.016, 0.017, 0.011], 4)
    builder.add(verts, faces, "WarriorSteel", "steel_light", head_w, context="nasal bar")
    # Winged temple ornaments (classic Legend warrior silhouette).
    for sign in (-1.0, 1.0):
        feathers = [
            ([(0.104 * sign, 0.012, 1.742), (0.148 * sign, 0.088, 1.842),
              (0.182 * sign, 0.196, 1.982)], [0.032, 0.024, 0.006]),
            ([(0.110 * sign, 0.026, 1.712), (0.152 * sign, 0.108, 1.790),
              (0.184 * sign, 0.206, 1.902)], [0.028, 0.020, 0.005]),
            ([(0.108 * sign, 0.040, 1.682), (0.146 * sign, 0.112, 1.736),
              (0.168 * sign, 0.196, 1.820)], [0.024, 0.016, 0.004]),
        ]
        for points, radii in feathers:
            verts, faces = kit.taper_geometry(points, radii, 4)
            builder.add(verts, faces, "WarriorBrass", gradient("brass_dark", "brass", 1.70, 1.98),
                        head_w, context="helm wing")
        verts, faces = kit.octahedron_geometry((0.112 * sign, 0.010, 1.722), 0.018, 0.026, 0.024)
        builder.add(verts, faces, "WarriorBrass", "brass", head_w, context="wing socket")
    # Crimson crest plume along the top of the helm.
    plume_rows = []
    for i, (y, z, width) in enumerate([(-0.045, 1.888, 0.052), (-0.020, 1.936, 0.064),
                                       (0.035, 1.962, 0.070), (0.095, 1.958, 0.068),
                                       (0.155, 1.922, 0.058), (0.212, 1.858, 0.044),
                                       (0.256, 1.770, 0.028)]):
        plume_rows.append([(-width * 0.5, y, z - 0.012), (0.0, y, z + 0.012),
                           (width * 0.5, y, z - 0.012)])
    verts, faces = kit.sheet_geometry(plume_rows, 0.014, axis=(1.0, 0.0, 0.0))
    builder.add(verts, faces, "WarriorCloth", gradient("crimson_dark", "crimson", 1.75, 1.96),
                head_w, smooth=True, context="helm plume")

    # --- ember-edge saber --------------------------------------------------
    weapon_w = {"weapon_r": 1.0}
    gx, gy, gz = GRIP
    # Wrapped grip.
    grip_points = [(gx + 0.125, gy, gz), (gx + 0.050, gy, gz),
                   (gx - 0.030, gy, gz), (gx - 0.088, gy, gz)]
    verts, faces = kit.taper_geometry(grip_points, [0.027, 0.024, 0.023, 0.026], 8)
    builder.add(verts, faces, "WarriorLeather", gradient("leather", "leather_light", gz - 0.03, gz + 0.03),
                weapon_w, smooth=True, context="saber grip")
    for offset in (0.085, 0.020, -0.045):
        verts, faces = kit.taper_geometry([(gx + offset + 0.010, gy, gz), (gx + offset - 0.010, gy, gz)],
                                          [0.027, 0.027], 8)
        builder.add(verts, faces, "WarriorBrass", "brass_dark", weapon_w, smooth=True, context="grip wrap")
    # Pommel and crimson tassel.
    verts, faces = kit.taper_geometry([(gx + 0.126, gy, gz), (gx + 0.160, gy, gz),
                                       (gx + 0.178, gy, gz)], [0.032, 0.040, 0.030], 8)
    builder.add(verts, faces, "WarriorBrass", "brass", weapon_w, smooth=True, context="pommel")
    verts, faces = kit.taper_geometry([
        (gx + 0.168, gy, gz - 0.020), (gx + 0.164, gy + 0.010, gz - 0.100),
        (gx + 0.172, gy + 0.020, gz - 0.185), (gx + 0.180, gy + 0.016, gz - 0.250),
    ], [0.016, 0.024, 0.020, 0.006], 5)
    builder.add(verts, faces, "WarriorCloth", "crimson", weapon_w, smooth=True, context="saber tassel")
    # Crossguard and ember stone.
    guard_points = [(gx - 0.082, gy - 0.100, gz), (gx - 0.084, gy - 0.030, gz),
                    (gx - 0.084, gy + 0.030, gz), (gx - 0.082, gy + 0.100, gz)]
    verts, faces = kit.taper_geometry(guard_points, [0.020, 0.030, 0.030, 0.020], 6)
    builder.add(verts, faces, "WarriorBrass", "brass", weapon_w, smooth=True, context="saber guard")
    verts, faces = kit.octahedron_geometry((gx - 0.070, gy, gz), 0.016, 0.032, 0.028)
    builder.add(verts, faces, "WarriorEmber", "ember", weapon_w, context="guard ember")
    # Curved single-edged blade: eight stations, diamond-bevel section.
    stations = 8
    centers, widths, thicknesses = [], [], []
    for index in range(stations):
        t = index / (stations - 1)
        x = gx - 0.094 - 0.780 * t
        z = gz + 0.115 * (t ** 1.85)
        width = 0.040 + 0.004 * math.sin(math.pi * t) - 0.032 * (t ** 2.6)
        thick = 0.012 - 0.010 * (t ** 1.6)
        centers.append((x, gy, z))
        widths.append(width)
        thicknesses.append(thick)

    def blade_color(v):
        # Bright edge band on the cutting (-Y) side; darker spine (+Y).
        return "blade_edge" if v.y < gy - 0.020 else "blade"

    add_blade_solid(builder, centers, widths, thicknesses, "WarriorBlade", blade_color, weapon_w)
    # Ember fuller inlay strip running along the upper flat of the blade.
    inlay_points = []
    for index in range(6):
        t = 0.06 + 0.66 * index / 5.0
        x = gx - 0.094 - 0.780 * t
        z = gz + 0.115 * (t ** 1.85) + 0.0065
        inlay_points.append((x, gy + 0.010, z))
    verts, faces = kit.taper_geometry(inlay_points, [0.007, 0.008, 0.008, 0.007, 0.005, 0.003], 4)
    builder.add(verts, faces, "WarriorEmber", "ember", weapon_w, smooth=True, context="saber fuller")
    return builder


# ---------------------------------------------------------------------------
# Attack key poses (Mir2 HA ActHit six-beat motion, 15 frames @ 30 fps)
# ---------------------------------------------------------------------------

def mir_attack_keys():
    """Seven key poses mapped to Mir2's six 85 ms frames.

    Mir2 ActHit (HA table): 6 frames x 85 ms = 510 ms, impact at frame 3
    (255 ms). Our 30 fps clip is 15 frames (500 ms) with keys at frames
    [0, 3, 5, 8, 10, 13, 15]; the strike key lands at frame 8 (267 ms).
    """
    def pose(frame, *, pelvis, torso, head, feet, arm_r, arm_l, cloth, grip_r=1.0, grip_l=0.55,
             ease="smooth"):
        return {
            "frame": frame, "ease": ease,
            "pelvis": pelvis, "torso": torso, "head": head, "feet": feet,
            "arm_r": arm_r, "arm_l": arm_l, "cloth": cloth,
            "grip_r": grip_r, "grip_l": grip_l,
        }

    return [
        # P0 guard: bladed stance, saber angled low at the right side, off-hand
        # raised forward at chest height.
        pose(0,
             pelvis=[[0.0, 0.005, -0.065], 5.0, -10.0, 0.0],
             torso=[5.0, -6.0, 0.0],
             head=[2.0, 10.0, 0.0],
             feet={"l": [0.175, -0.165, 0.086], "r": [-0.175, 0.195, 0.086],
                   "l_pitch": 0.0, "r_pitch": 0.0},
             arm_r={"upper": [-0.68, -0.06, -0.73], "lower": [-0.58, -0.28, -0.76],
                    "blade": [-0.55, -0.12, -0.66]},
             arm_l={"upper": [0.50, -0.20, -0.84], "lower": [0.05, -0.86, 0.50],
                    "hand": [0.00, -0.88, 0.47]},
             cloth={"cape": [0.0, 1.0, 2.0], "tabard": [0.0, 0.0]},
             ease="smooth"),
        # P1 wind-up (Mir frame 1 @ 85 ms): torso coils right and arches back,
        # saber lifted high behind the right shoulder, off-hand raised forward.
        pose(3,
             pelvis=[[0.0, 0.055, -0.035], -6.0, -24.0, -3.0],
             torso=[-14.0, -22.0, -4.0],
             head=[4.0, 8.0, 0.0],
             feet={"l": [0.165, -0.160, 0.086], "r": [-0.165, 0.200, 0.086],
                   "l_pitch": 0.0, "r_pitch": 0.0},
             arm_r={"upper": [-0.46, 0.26, 0.85], "lower": [0.08, 0.46, 0.88],
                    "blade": [-0.12, 0.56, 0.82]},
             arm_l={"upper": [0.46, -0.45, 0.77], "lower": [0.02, -0.90, 0.43],
                    "hand": [-0.02, -0.92, 0.39]},
             cloth={"cape": [-6.0, -10.0, -14.0], "tabard": [-4.0, -7.0]},
             ease="out"),
        # P2 swing start (Mir frame 2 @ 170 ms): hips drive forward, torso uncoils,
        # saber sweeps down through the front.
        pose(5,
             pelvis=[[0.0, -0.030, -0.065], 12.0, -6.0, 1.0],
             torso=[15.0, 10.0, 2.0],
             head=[8.0, 4.0, 0.0],
             feet={"l": [0.165, -0.195, 0.086], "r": [-0.165, 0.185, 0.095],
                   "l_pitch": 0.0, "r_pitch": 8.0},
             arm_r={"upper": [-0.05, -0.78, 0.62], "lower": [0.22, -0.92, 0.32],
                    "blade": [0.35, -0.85, -0.10]},
             arm_l={"upper": [0.55, 0.10, -0.83], "lower": [0.36, 0.02, -0.93],
                    "hand": [0.34, -0.10, -0.94]},
             cloth={"cape": [10.0, 16.0, 22.0], "tabard": [-5.0, -8.0]},
             ease="in"),
        # P3 impact (Mir frame 3 @ 255 ms): full lunge, saber extended down-forward
        # across the body, back heel lifted. Prototype impact key at 267 ms.
        pose(8,
             pelvis=[[0.0, -0.165, -0.105], 23.0, 11.0, 3.0],
             torso=[21.0, 25.0, 4.0],
             head=[16.0, 10.0, 0.0],
             feet={"l": [0.175, -0.335, 0.086], "r": [-0.165, 0.205, 0.112],
                   "l_pitch": 0.0, "r_pitch": 23.0},
             arm_r={"upper": [-0.08, -0.70, -0.71], "lower": [0.24, -0.80, -0.55],
                    "blade": [0.30, -0.72, -0.62]},
             arm_l={"upper": [0.50, 0.46, -0.73], "lower": [0.32, 0.34, -0.88],
                    "hand": [0.28, 0.22, -0.93]},
             cloth={"cape": [22.0, 35.0, 48.0], "tabard": [8.0, 14.0]},
             ease="in"),
        # P4 follow-through (Mir frame 4 @ 340 ms): crouched low, saber swept to the
        # low-left, cape still flying.
        pose(10,
             pelvis=[[0.0, -0.185, -0.135], 29.0, 17.0, 4.0],
             torso=[25.0, 30.0, 6.0],
             head=[20.0, 16.0, 0.0],
             feet={"l": [0.175, -0.340, 0.086], "r": [-0.165, 0.210, 0.126],
                   "l_pitch": 0.0, "r_pitch": 29.0},
             arm_r={"upper": [0.10, -0.52, -0.85], "lower": [0.40, -0.44, -0.80],
                    "blade": [0.50, -0.34, -0.80]},
             arm_l={"upper": [0.48, 0.50, -0.72], "lower": [0.32, 0.32, -0.89],
                    "hand": [0.28, 0.22, -0.93]},
             cloth={"cape": [16.0, 26.0, 36.0], "tabard": [4.0, 8.0]},
             ease="out"),
        # P5 recover (Mir frame 5 @ 425 ms): rise back toward guard, saber returning.
        pose(13,
             pelvis=[[0.0, -0.070, -0.072], 12.0, 1.0, 1.0],
             torso=[8.0, 6.0, 1.0],
             head=[6.0, 8.0, 0.0],
             feet={"l": [0.170, -0.245, 0.086], "r": [-0.165, 0.195, 0.098],
                   "l_pitch": 0.0, "r_pitch": 10.0},
             arm_r={"upper": [-0.60, -0.12, -0.79], "lower": [-0.48, -0.40, -0.78],
                    "blade": [-0.47, -0.26, -0.66]},
             arm_l={"upper": [0.48, -0.36, -0.80], "lower": [0.08, -0.86, 0.05],
                    "hand": [0.04, -0.88, 0.02]},
             cloth={"cape": [4.0, 7.0, 10.0], "tabard": [0.0, 0.0]},
             ease="inout"),
        # P6 return to P0 (500 ms).
        pose(15,
             pelvis=[[0.0, 0.005, -0.065], 5.0, -10.0, 0.0],
             torso=[5.0, -6.0, 0.0],
             head=[2.0, 10.0, 0.0],
             feet={"l": [0.175, -0.165, 0.086], "r": [-0.175, 0.195, 0.086],
                   "l_pitch": 0.0, "r_pitch": 0.0},
             arm_r={"upper": [-0.68, -0.06, -0.73], "lower": [-0.58, -0.28, -0.76],
                    "blade": [-0.55, -0.12, -0.66]},
             arm_l={"upper": [0.50, -0.20, -0.84], "lower": [0.05, -0.86, 0.50],
                    "hand": [0.00, -0.88, 0.47]},
             cloth={"cape": [0.0, 1.0, 2.0], "tabard": [0.0, 0.0]},
             ease="smooth"),
    ]


def ease_value(kind, t):
    t = clamp(t)
    if kind == "linear":
        return t
    if kind == "in":
        return t * t
    if kind == "out":
        return 1.0 - (1.0 - t) * (1.0 - t)
    if kind == "inout":
        return t * t * (3.0 - 2.0 * t)
    return t * t * (3.0 - 2.0 * t)  # smooth


def lerp_list(first, second, t):
    return [first[i] + (second[i] - first[i]) * t for i in range(len(first))]


def lerp_dir(first, second, t):
    vector = Vector(first).normalized().lerp(Vector(second).normalized(), t)
    if vector.length < 1e-6:
        vector = Vector(second)
    vector.normalize()
    return [vector.x, vector.y, vector.z]


def interpolate_pose(first, second, t):
    out = {"frame": second["frame"], "ease": second["ease"]}
    out["pelvis"] = [lerp_list(first["pelvis"][0], second["pelvis"][0], t),
                     *[first["pelvis"][i] + (second["pelvis"][i] - first["pelvis"][i]) * t
                       for i in range(1, 4)]]
    out["torso"] = lerp_list(first["torso"], second["torso"], t)
    out["head"] = lerp_list(first["head"], second["head"], t)
    out["feet"] = {
        "l": lerp_list(first["feet"]["l"], second["feet"]["l"], t),
        "r": lerp_list(first["feet"]["r"], second["feet"]["r"], t),
        "l_pitch": first["feet"]["l_pitch"] + (second["feet"]["l_pitch"] - first["feet"]["l_pitch"]) * t,
        "r_pitch": first["feet"]["r_pitch"] + (second["feet"]["r_pitch"] - first["feet"]["r_pitch"]) * t,
    }
    for arm in ("arm_r", "arm_l"):
        out[arm] = {key: lerp_dir(first[arm][key], second[arm][key], t) for key in first[arm]}
    out["cloth"] = {
        "cape": lerp_list(first["cloth"]["cape"], second["cloth"]["cape"], t),
        "tabard": lerp_list(first["cloth"]["tabard"], second["cloth"]["tabard"], t),
    }
    out["grip_r"] = first["grip_r"] + (second["grip_r"] - first["grip_r"]) * t
    out["grip_l"] = first["grip_l"] + (second["grip_l"] - first["grip_l"]) * t
    return out


def pose_at_frame(keys, frame):
    if frame <= keys[0]["frame"]:
        return keys[0]
    if frame >= keys[-1]["frame"]:
        return keys[-1]
    for first, second in zip(keys, keys[1:]):
        if first["frame"] <= frame <= second["frame"]:
            span = second["frame"] - first["frame"]
            raw = (frame - first["frame"]) / span
            eased = ease_value(second.get("ease", "smooth"), raw)
            if frame == second["frame"]:
                return second
            return interpolate_pose(first, second, eased)
    return keys[-1]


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
    height_sq = max(0.0, length_a * length_a - x * x)
    height = math.sqrt(height_sq)
    pole_dir = Vector(pole)
    perpendicular = pole_dir - along * pole_dir.dot(along)
    if perpendicular.length < 1e-5:
        perpendicular = Vector((0.0, -1.0, 0.0)) - along * along.y * -1.0
    perpendicular.normalize()
    return hip + along * x + perpendicular * height


def compute_attack_delta(rig, rest_rot, rest_pos, parent_map, order, params):
    delta = {}
    pelvis = params["pelvis"]
    pelvis_offset = Vector(pelvis[0])
    pelvis_delta = torso_delta(pelvis[1], pelvis[2], pelvis[3])
    delta["pelvis"] = pelvis_delta
    extra = torso_delta(*params["torso"])
    delta["spine_01"] = IDENT.slerp(extra, 1.0 / 3.0) @ pelvis_delta
    delta["spine_02"] = IDENT.slerp(extra, 2.0 / 3.0) @ pelvis_delta
    delta["spine_03"] = extra @ pelvis_delta
    chest_delta = delta["spine_03"]
    delta["clavicle_r"] = chest_delta
    delta["clavicle_l"] = chest_delta
    head_delta = torso_delta(*params["head"])
    delta["neck_01"] = chest_delta.slerp(head_delta, 0.5)
    delta["Head"] = head_delta

    for side, rest_sign in (("r", -1.0), ("l", 1.0)):
        arm = params["arm_" + side]
        rest_dir = (rest_sign, 0.0, 0.0)
        delta["upperarm_" + side] = aim_delta(rest_dir, arm["upper"])
        delta["lowerarm_" + side] = aim_delta(rest_dir, arm["lower"])
        hand_vec = arm["blade"] if side == "r" else arm["hand"]
        delta["hand_" + side] = aim_delta(rest_dir, hand_vec)
        hand_delta = delta["hand_" + side]
        if side == "r":
            # The saber bone is rigidly parented to the hand: inherit the hand's
            # armature-space delta so the blade follows arm["blade"] instead of
            # being counter-rotated back to the rest T-pose direction.
            delta["weapon_r"] = hand_delta
        grip = params["grip_r"] if side == "r" else params["grip_l"]
        curl_sign = -1.0 if side == "r" else 1.0
        finger_names = ("index", "middle", "pinky", "ring")
        base_angles = (46.0, 74.0, 96.0)
        for finger in finger_names:
            for joint_index, angle in enumerate(base_angles, start=1):
                bone = f"{finger}_0{joint_index}_{side}"
                if bone in rest_rot:
                    curl = Quaternion((0.0, 1.0, 0.0), math.radians(curl_sign * angle * grip))
                    delta[bone] = hand_delta @ curl
        for joint_index, angle in enumerate((18.0, 26.0, 34.0), start=1):
            bone = f"thumb_0{joint_index}_{side}"
            if bone in rest_rot:
                curl = Quaternion((0.0, 1.0, 0.0), math.radians(curl_sign * angle * grip * 0.5))
                delta[bone] = hand_delta @ curl

    # Legs: analytic two-bone IK keeps both feet planted while the pelvis lunges.
    pelvis_head_rest = rest_pos["pelvis"]
    for side, sign in (("l", 1.0), ("r", -1.0)):
        thigh = "thigh_" + side
        calf = "calf_" + side
        foot = "foot_" + side
        rest_hip = rest_pos[thigh]
        hip = rest_hip + pelvis_offset + (pelvis_delta @ (rest_hip - pelvis_head_rest)) - (rest_hip - pelvis_head_rest)
        ankle = Vector(params["feet"][side])
        length_a = rig.data.bones[thigh].length
        length_b = rig.data.bones[calf].length
        knee = solve_leg_ik(hip, ankle, length_a, length_b, Vector((sign * 0.18, -1.0, 0.0)))
        thigh_dir = (knee - hip).normalized()
        calf_dir = (ankle - knee).normalized()
        delta[thigh] = aim_delta((0.0, 0.0, -1.0), thigh_dir)
        delta[calf] = aim_delta((0.0, 0.0, -1.0), calf_dir)
        foot_pitch = params["feet"][side + "_pitch"]
        delta[foot] = Quaternion((1.0, 0.0, 0.0), math.radians(foot_pitch))
        ball = "ball_" + side
        if ball in rest_rot:
            delta[ball] = delta[foot]

    for index, angle in enumerate(params["cloth"]["cape"], start=1):
        if f"cape_0{index}" in rest_rot:
            delta[f"cape_0{index}"] = Quaternion((1.0, 0.0, 0.0), math.radians(angle))
    for index, angle in enumerate(params["cloth"]["tabard"], start=1):
        if f"tabard_0{index}" in rest_rot:
            delta[f"tabard_0{index}"] = Quaternion((1.0, 0.0, 0.0), math.radians(angle))
    return delta, pelvis_offset


def build_attack_action(rig, spec):
    rest_rot = {name: rig.data.bones[name].matrix_local.to_quaternion() for name in rig.data.bones.keys()}
    rest_pos = {name: rig.data.bones[name].head_local.copy() for name in rig.data.bones.keys()}
    parent_map = {name: (rig.data.bones[name].parent.name if rig.data.bones[name].parent else None)
                  for name in rig.data.bones.keys()}
    order = parent_order(parent_map)
    keys = mir_attack_keys()
    frames = spec["animations"]["attack"]["frames"]
    if keys[-1]["frame"] != frames:
        raise ValueError("attack keys must end on the declared frame count")
    samples = []
    previous = {}
    for frame in range(frames + 1):
        params = pose_at_frame(keys, frame)
        delta, pelvis_offset = compute_attack_delta(rig, rest_rot, rest_pos, parent_map, order, params)
        posed = {}
        frame_quats = {}
        for name in order:
            bone_delta = delta.get(name, IDENT)
            desired = bone_delta @ rest_rot[name]
            parent = parent_map[name]
            if parent and parent in posed:
                local_rest = rest_rot[parent].inverted() @ rest_rot[name]
                local_pose = (posed[parent] @ local_rest).inverted() @ desired
            else:
                local_pose = rest_rot[name].inverted() @ desired
            local_pose = local_pose.normalized()
            if name in previous and local_pose.dot(previous[name]) < 0.0:
                local_pose.negate()
            frame_quats[name] = local_pose
            posed[name] = desired
        previous = frame_quats
        pelvis_loc = rest_rot["pelvis"].inverted() @ pelvis_offset
        sample = {name: (frame_quats[name], pelvis_loc if name == "pelvis" else None)
                  for name in frame_quats}
        samples.append(sample)
    # Guarantee identical first/last pose for clean re-entry into the guard stance.
    for name in samples[0]:
        samples[-1][name] = (samples[0][name][0].copy(), samples[0][name][1])
    return write_action(rig, "attack", samples)


# ---------------------------------------------------------------------------
# Secondary cloth motion for the retargeted clips
# ---------------------------------------------------------------------------

def add_cloth_overlay(rig, action, kind, frames, loop):
    rest_rot = {name: rig.data.bones[name].matrix_local.to_quaternion() for name in rig.data.bones.keys()}

    def local_swing(bone, axis_arm, angle_deg):
        axis_local = rest_rot[bone].inverted() @ Vector(axis_arm).normalized()
        return Quaternion(axis_local, math.radians(angle_deg))

    key_count = frames + 1
    channels = {}
    for bone in ("cape_01", "cape_02", "cape_03", "tabard_01", "tabard_02"):
        quat_path = f'pose.bones["{bone}"].rotation_quaternion'
        for index in range(4):
            channels[(quat_path, index, bone)] = [0.0] * key_count

    for frame in range(key_count):
        phase = (frame % frames) / frames if loop else frame / frames
        if kind == "idle":
            cape = [2.0 * math.sin(phase * math.tau), 3.0 * math.sin(phase * math.tau - 0.5),
                    4.0 * math.sin(phase * math.tau - 1.0)]
            tabard = [1.5 * math.sin(phase * math.tau + 0.4), 2.0 * math.sin(phase * math.tau)]
        elif kind == "move":
            bounce = math.sin(phase * math.tau * 2.0)
            cape = [14.0 + 4.0 * bounce, 22.0 + 7.0 * math.sin(phase * math.tau * 2.0 - 0.7),
                    30.0 + 9.0 * math.sin(phase * math.tau * 2.0 - 1.4)]
            tabard = [4.0 + 3.0 * bounce, 7.0 + 4.0 * math.sin(phase * math.tau * 2.0 - 0.6)]
        elif kind == "hit":
            impact = math.sin(min(1.0, phase * 2.0) * math.pi * 0.5) * (1.0 - phase)
            cape = [-8.0 * impact, -12.0 * impact, -16.0 * impact]
            tabard = [4.0 * impact, 6.0 * impact]
        elif kind == "death":
            fall = ease_value("out", min(1.0, phase * 1.4))
            cape = [24.0 * fall, 34.0 * fall, 42.0 * fall]
            tabard = [10.0 * fall, 16.0 * fall]
        else:  # interact
            sway = math.sin(phase * math.tau)
            cape = [3.0 * sway, 5.0 * sway, 7.0 * sway]
            tabard = [2.0 * sway, 3.0 * sway]
        rotations = {
            "cape_01": local_swing("cape_01", (1.0, 0.0, 0.0), cape[0]),
            "cape_02": local_swing("cape_02", (1.0, 0.0, 0.0), cape[1]),
            "cape_03": local_swing("cape_03", (1.0, 0.0, 0.0), cape[2]),
            "tabard_01": local_swing("tabard_01", (1.0, 0.0, 0.0), tabard[0]),
            "tabard_02": local_swing("tabard_02", (1.0, 0.0, 0.0), tabard[1]),
        }
        for bone, quat in rotations.items():
            quat_path = f'pose.bones["{bone}"].rotation_quaternion'
            for index in range(4):
                channels[(quat_path, index, bone)][frame] = quat[index]
    for (data_path, index, bone), values in channels.items():
        if any(fcurve.data_path == data_path and fcurve.array_index == index for fcurve in action.fcurves):
            continue
        fcurve = action.fcurves.new(data_path=data_path, index=index, action_group=bone)
        fcurve.keyframe_points.add(key_count)
        for frame, value in enumerate(values):
            point = fcurve.keyframe_points[frame]
            point.co = (frame, value)
            point.interpolation = "LINEAR"
        fcurve.update()


# ---------------------------------------------------------------------------
# Assembly, LOD, export and manifest
# ---------------------------------------------------------------------------

def bind_object_to_armature(obj, rig):
    obj.parent = rig
    modifier = obj.modifiers.new("Armature", "ARMATURE")
    modifier.object = rig
    modifier.use_vertex_groups = True


def join_character_meshes(scene, rig, base_meshes, gear_obj):
    for obj in base_meshes:
        bind_object_to_armature(obj, rig)
    bind_object_to_armature(gear_obj, rig)
    bpy.ops.object.select_all(action="DESELECT")
    active = base_meshes[2] if len(base_meshes) == 3 else base_meshes[0]
    # Ensure the largest body mesh is active so join keeps the body's data.
    active = max(base_meshes, key=lambda obj: len(obj.data.vertices))
    for obj in base_meshes + [gear_obj]:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = active
    result = bpy.ops.object.join()
    if result != {"FINISHED"}:
        raise RuntimeError(f"character mesh join failed: {result}")
    joined = bpy.context.view_layer.objects.active
    joined.name = "SM_Warrior"
    joined.data.name = "SM_Warrior"
    joined.select_set(False)
    clean_mesh_attributes(joined.data)
    return joined


def clean_mesh_attributes(mesh):
    while len(mesh.uv_layers) > 1:
        # Keep the layer containing the base UVs (first imported layer).
        mesh.uv_layers.remove(mesh.uv_layers[-1])
    colors = list(mesh.color_attributes)
    for attr in colors:
        if attr.name != "Color" and len(colors) > 1:
            mesh.color_attributes.remove(attr)
            colors = list(mesh.color_attributes)
    if not any(attr.name == "Color" for attr in mesh.color_attributes):
        raise ValueError("joined mesh lost its Color attribute")
    mesh.color_attributes.active_color_name = "Color"
    if hasattr(mesh.color_attributes, "render_color_index"):
        mesh.color_attributes.render_color_index = 0


def make_lod(joined, rig, ratio):
    lod = joined.copy()
    lod.data = joined.data.copy()
    lod.name = "SM_Warrior_LOD1"
    lod.data.name = "SM_Warrior_LOD1"
    bpy.context.scene.collection.objects.link(lod)
    for modifier in list(lod.modifiers):
        lod.modifiers.remove(modifier)
    decimate = lod.modifiers.new("LOD decimate", "DECIMATE")
    decimate.decimate_type = "COLLAPSE"
    decimate.ratio = ratio
    decimate.use_collapse_triangulate = True
    bpy.ops.object.select_all(action="DESELECT")
    lod.select_set(True)
    bpy.context.view_layer.objects.active = lod
    result = bpy.ops.object.modifier_apply(modifier=decimate.name)
    if result != {"FINISHED"}:
        raise RuntimeError(f"LOD decimate failed: {result}")
    import bmesh
    topo = bmesh.new()
    try:
        topo.from_mesh(lod.data)
        for vertex in [v for v in topo.verts if not v.link_faces]:
            topo.verts.remove(vertex)
        bmesh.ops.recalc_face_normals(topo, faces=topo.faces)
        topo.to_mesh(lod.data)
    finally:
        topo.free()
    lod.data.update(calc_edges=True)
    if lod.data.validate(verbose=False):
        raise ValueError("LOD1 mesh is invalid")
    bind_object_to_armature(lod, rig)
    lod.select_set(False)
    return lod


def mesh_metrics(obj):
    mesh = obj.data
    mesh.calc_loop_triangles()
    return {
        "triangles": len(mesh.loop_triangles),
        "vertices": len(mesh.vertices),
        "materials": len([m for m in mesh.materials if m is not None]),
        "uv_layers": len(mesh.uv_layers),
    }


def vertex_godot_bounds(obj):
    """Bounds from mesh vertices converted to Godot axes (+Y up, +Z forward)."""
    world = obj.matrix_world
    corners = [world @ vertex.co for vertex in obj.data.vertices]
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
        weights = [g.weight for g in vertex.groups if g.weight > 1e-8]
        if not weights or len(weights) > 4:
            raise ValueError(f"vertex {vertex.index} has invalid bone influence count {len(weights)}")
        total = sum(weights)
        if abs(total - 1.0) > 2e-3:
            raise ValueError(f"vertex {vertex.index} weights sum to {total:.5f}")
    for polygon in obj.data.polygons:
        if polygon.area <= 1e-10:
            raise ValueError("mesh contains a zero-area face")
    if not any(attr.name == "Color" for attr in obj.data.color_attributes):
        raise ValueError("mesh is missing its Color attribute")
    if obj.data.uv_layers.active is None:
        raise ValueError("mesh is missing a UV layer")
    return metrics


def export_glb(rig, joined, lod1, glb_path, textures_mode):
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    joined.select_set(True)
    lod1.select_set(True)
    bpy.context.view_layer.objects.active = rig
    result = bpy.ops.export_scene.gltf(
        filepath=str(glb_path), export_format="GLB", export_yup=True, use_selection=True,
        export_vertex_color="ACTIVE", export_cameras=False, export_lights=False,
        export_animations=True, export_animation_mode="ACTIONS", export_nla_strips=False,
        export_optimize_animation_size=False, export_force_sampling=True,
        export_skins=True, export_def_bones=False, export_rest_position_armature=True,
        export_anim_single_armature=True, export_apply=False, export_image_format="AUTO")
    if result != {"FINISHED"}:
        raise RuntimeError(f"GLB export failed: {result}")


def glb_json(path):
    import struct
    data = Path(path).read_bytes()
    chunk_length, chunk_type = struct.unpack_from("<II", data, 12)
    if chunk_type != 0x4E4F534A:
        raise ValueError("GLB JSON chunk missing")
    return json.loads(data[20:20 + chunk_length].decode("utf-8"))


def build(spec_path, glb_path, manifest_path, textures_dir):
    spec, spec_sha256 = read_spec(spec_path)
    validate_spec(spec)
    source_root = verify_external_sources(spec)
    textures_dir.mkdir(parents=True, exist_ok=True)
    texture_records = build_textures(spec, textures_dir)
    material_paths = material_texture_paths(spec, textures_dir)

    scene = kit.fresh_scene()
    scene.render.fps = 30
    rig, base_meshes = import_base_character(scene, spec, source_root, textures_dir / "_base_import_tmp")
    add_extra_bones(rig)

    # Import UAL clips and retarget them before building the armor.
    retarget_ual(scene, rig, source_root / spec["source"]["animations"], spec)
    for action_name, (_, frames, loop) in UAL_CLIPS.items():
        add_cloth_overlay(rig, bpy.data.actions[action_name], action_name, frames, loop)
    build_attack_action(rig, spec)

    # Build armor + saber gear mesh.
    palette = spec["palette"]
    builder = kit.MeshBuilder(palette)
    build_gear(builder, spec)
    gear_materials = {}
    for material_name in ARMOR_MATERIALS:
        if material_name not in material_paths:
            raise ValueError(f"missing texture spec for material {material_name}")
        gear_materials[material_name] = material_paths[material_name]
    gear_obj = kit.build_mesh_object(builder, "WarriorGear", "WarriorGear", gear_materials)
    # Give the ember inlay a warm emission (exports as glTF emissiveFactor).
    ember = bpy.data.materials.get("WarriorEmber")
    if ember is not None and ember.use_nodes:
        principled = next(node for node in ember.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
        if "Emission Color" in principled.inputs:
            principled.inputs["Emission Color"].default_value = (1.0, 0.28, 0.06, 1.0)
            principled.inputs["Emission Strength"].default_value = 2.5

    joined = join_character_meshes(scene, rig, base_meshes, gear_obj)
    lod1 = make_lod(joined, rig, spec["lod"]["decimate_ratio"])
    joined_metrics = validate_character_mesh(joined, rig, spec["budget"])
    lod_metrics = mesh_metrics(lod1)
    lod_ratio = round(lod_metrics["triangles"] / joined_metrics["triangles"], 4)
    if lod_ratio > spec["budget"]["lod1_max_ratio"]:
        raise ValueError(f"LOD1 ratio {lod_ratio} exceeds budget {spec['budget']['lod1_max_ratio']}")
    if abs(joined.location.length) > 1e-6:
        raise ValueError("character mesh has unexpected object offset")

    # Bind each direct-authored action to a single-strip NLA track so the
    # Blender 4.5 glTF exporter sees OBJECT action slots and exports every clip.
    rig.animation_data_create()
    rig.animation_data.action = None
    for track in list(rig.animation_data.nla_tracks):
        rig.animation_data.nla_tracks.remove(track)
    for action in sorted(bpy.data.actions, key=lambda item: item.name):
        rig.animation_data.action = action
        slot = rig.animation_data.action_slot
        track = rig.animation_data.nla_tracks.new()
        track.name = action.name
        strip = track.strips.new(action.name, int(action.frame_range[0]), action)
        strip.action_slot = slot
        track.mute = False
    rig.animation_data.action = None
    action_names = sorted(action.name for action in bpy.data.actions)
    expected_actions = sorted(spec["animations"].keys())
    if action_names != expected_actions:
        raise ValueError(f"export actions {action_names} do not match spec {expected_actions}")
    action_lengths = {name: round(action.frame_range[1] / 30.0, 4)
                      for name, action in ((a.name, a) for a in bpy.data.actions)}
    for name, entry in spec["animations"].items():
        expected = round(entry["frames"] / 30.0, 4)
        if abs(action_lengths[name] - expected) > 0.035:
            raise ValueError(f"action {name} length {action_lengths[name]} != {expected}")
    loops = {name: bool(entry["loop"]) for name, entry in spec["animations"].items()}

    # Verify the attack reach/timing contract against the Mir reference metadata.
    ref = spec["animations"]["attack"]["reference"]
    if ref["frames"] * ref["frame_time_ms"] != ref["total_ms"]:
        raise ValueError("Mir reference timing is inconsistent")
    if ref["key_frames"][0] != 0 or ref["key_frames"][-1] != spec["animations"]["attack"]["frames"]:
        raise ValueError("attack key frames do not span the action")

    bounds = kit.godot_bounds(joined)
    extents = kit.blender_extents(joined)
    if abs(extents["z"][0]) > 0.02:
        raise ValueError(f"rest mesh does not rest on the ground: z min {extents['z'][0]}")
    bones = len(rig.data.bones)
    if bones > spec["budget"]["bones"]:
        raise ValueError(f"bones: {bones} exceeds budget {spec['budget']['bones']}")
    sockets = [name for name in spec["sockets"] if name in rig.data.bones]
    if set(sockets) != set(spec["sockets"]):
        raise ValueError("sockets missing from skeleton")

    glb_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=glb_path.parent) as staging:
        staged_glb = Path(staging) / glb_path.name
        export_glb(rig, joined, lod1, staged_glb, "all")
        payload = staged_glb.read_bytes()
        if payload[:4] != b"glTF":
            raise ValueError("exported file is not a binary GLB")
        if len(payload) > spec["budget"]["bytes"]:
            raise ValueError(f"bytes: {len(payload)} exceeds budget {spec['budget']['bytes']}")
        document = glb_json(staged_glb)
        test_animations = [a.get("name") for a in document.get("animations", [])]
        if sorted(test_animations) != expected_actions:
            raise ValueError(f"exported GLB animations {test_animations} do not match spec")
        if len(document.get("images", [])) < 10:
            raise ValueError("exported GLB is missing embedded textures")
        base_texture_records = []
        for image in document.get("images", []):
            name = image.get("name", "image")
            if not any(record["name"].startswith(name) for record in texture_records):
                base_texture_records.append({"name": name, "origin": "quaternius-ubc-cc0"})
        manifest = {
            "schema_version": 1,
            "id": spec["id"],
            "display_name": spec["display_name"],
            "category": spec["category"],
            "version": spec["version"],
            "source": {"path": spec_path.relative_to(REPO).as_posix(), "sha256": spec_sha256},
            "generator": "production/generators/warrior_prototype.py",
            "tool": "Blender " + bpy.app.version_string,
            "seed": spec["seed"],
            "purpose": spec["purpose"],
            "file": glb_path.name,
            "sha256": hashlib.sha256(payload).hexdigest(),
            "bytes": len(payload),
            "units": spec["units"],
            "origin": spec["origin"],
            "bounds_m": bounds,
            "budget": spec["budget"],
            "metrics": {
                **joined_metrics,
                "bones": bones,
                "bone_names": sorted(rig.data.bones.keys()),
                "sockets": sockets,
                "animations": expected_actions,
                "action_lengths_s": action_lengths,
                "loop_actions": loops,
                "attack_reference": ref,
                "bytes": len(payload),
            },
            "external_sources": {
                "manifest": spec["source"]["manifest"],
                "base": "Quaternius Universal Base Characters (Standard, CC0-1.0): Superhero Male",
                "animations": "Quaternius Universal Animation Library (Standard, CC0-1.0): "
                              "Idle_Loop, Jog_Fwd_Loop, Hit_Chest, Death01, Interact",
                "attack_reference": "Legend of Mir 2 HA ActHit timing/pose beats (reference only; "
                                    "no Mir2 assets copied)",
            },
            "textures": texture_records + base_texture_records,
            "lods": [
                {"level": 0, "node": joined.name, "triangles": joined_metrics["triangles"],
                 "vertices": joined_metrics["vertices"], "ratio": 1.0, "bounds_m": bounds},
                {"level": 1, "node": lod1.name, "triangles": lod_metrics["triangles"],
                 "vertices": lod_metrics["vertices"], "material_count": lod_metrics["materials"],
                 "ratio": lod_ratio, "bounds_m": vertex_godot_bounds(lod1)},
            ],
        }
        staged_manifest = Path(staging) / manifest_path.name
        staged_manifest.write_text(json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
                                   encoding="utf-8")
        staged_glb.replace(glb_path)
        staged_manifest.replace(manifest_path)
        print(json.dumps({
            "id": spec["id"], "bytes": len(payload),
            "triangles": joined_metrics["triangles"], "lod1_ratio": lod_ratio,
            "materials": joined_metrics["materials"], "bones": bones,
            "actions": action_lengths, "bounds_m": bounds,
            "sha256": manifest["sha256"][:16],
        }, ensure_ascii=False, sort_keys=True))
        return manifest


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    if len(args) != 4:
        raise SystemExit("usage: blender ... -- <spec.json> <out.glb> <manifest.json> <textures_dir>")
    spec_path = Path(args[0]).resolve()
    glb_path = Path(args[1]).resolve()
    manifest_path = Path(args[2]).resolve()
    textures_dir = Path(args[3]).resolve()
    try:
        build(spec_path, glb_path, manifest_path, textures_dir)
    except (OSError, ValueError, RuntimeError) as exc:
        raise SystemExit(f"Warrior prototype build failed: {exc}")


if __name__ == "__main__":
    main()
