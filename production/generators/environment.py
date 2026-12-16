"""Generate the Phase 2 Mossgate waygate arch kit with explicit collision proxies."""

import math

import bpy

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import asset_toolkit as kit


def wedge_geometry(center_z, radius_inner, radius_outer, angle_start, angle_end, depth, y_center=0.0):
    half_depth = depth * 0.5
    section = []
    for angle, radius in [(angle_start, radius_inner), (angle_start, radius_outer),
                          (angle_end, radius_outer), (angle_end, radius_inner)]:
        section.append((radius * math.cos(angle), center_z + radius * math.sin(angle)))
    vertices = [(x, y_center + half_depth, z) for x, z in section]
    vertices += [(x, y_center - half_depth, z) for x, z in section]
    faces = [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
    return vertices, faces


def build_gate(spec, builder):
    palette = spec["palette"]
    geometry = spec["geometry"]
    clear = geometry["post_clear_width_m"]
    post_w = geometry["post_width_m"]
    post_d = geometry["post_depth_m"]
    post_h = geometry["post_height_m"]
    plinth_h = geometry["plinth_height_m"]
    r_in = geometry["arch_inner_radius_m"]
    r_out = geometry["arch_outer_radius_m"]
    arch_d = geometry["arch_depth_m"]
    banner_drop = geometry["banner_drop_m"]

    def add(vertices, faces, material, color, context="part", smooth=False):
        builder.add(vertices, faces, material, color, {"root": 1.0}, smooth=smooth, context=context)

    post_x = clear * 0.5 + post_w * 0.5
    impost_h = 0.16
    shaft_top = post_h - impost_h
    plinth_size = (post_w + 0.16, post_d + 0.16, plinth_h)
    ashlar_gap = 0.016
    frieze_h = shaft_top - plinth_h
    courses = 4
    course_h = (frieze_h - ashlar_gap * (courses - 1)) / courses
    for sign in (-1, 1):
        x = sign * post_x
        add(kit.box_vertices((x, 0.0, plinth_h * 0.5), plinth_size), kit.BOX_FACES,
            "GateStone", "rock_light", context="post plinth")
        for layer in range(courses):
            z = plinth_h + course_h * 0.5 + layer * (course_h + ashlar_gap)
            width = post_w + (0.035 if layer % 2 else 0.0)
            color = ("stone", "stone_light", "rock_light", "stone")[layer % 4]
            add(kit.box_vertices((x + sign * 0.012 * (layer % 2), 0.0, z), (width, post_d, course_h)),
                kit.BOX_FACES, "GateStone", color, context="post ashlar")
        add(kit.box_vertices((x, 0.0, post_h - impost_h * 0.5),
                             (post_w + 0.18, post_d + 0.08, impost_h)),
            kit.BOX_FACES, "GateStone", "stone_light", context="post impost")
        front_y = post_d * 0.5 + 0.035
        rod_z = post_h - 0.31
        banner_top = rod_z - 0.025
        banner_bottom = banner_top - banner_drop
        add(kit.taper_geometry(
            [(x - 0.37, front_y, rod_z), (x + 0.37, front_y, rod_z)],
            [0.032, 0.032], 6)[0],
            kit.taper_geometry(
                [(x - 0.37, front_y, rod_z), (x + 0.37, front_y, rod_z)],
                [0.032, 0.032], 6)[1],
            "GateCloth", "wood", context="banner rod")
        for end in (-0.38, 0.38):
            vertices, faces = kit.octahedron_geometry((x + end, front_y, rod_z), 0.05, 0.06, 0.05)
            add(vertices, faces, "GateMetal", "brass", context="banner rod finial")
        contour = [
            (x - 0.27, banner_top), (x + 0.27, banner_top),
            (x + 0.25, banner_bottom + 0.13), (x, banner_bottom),
            (x - 0.25, banner_bottom + 0.13),
        ]
        vertices, faces = kit.prism_geometry(contour, front_y + 0.028, 0.036)
        add(vertices, faces, "GateCloth", "banner", context="split swallowtail pennant")
        vertices, faces = kit.octahedron_geometry(
            (x, front_y + 0.060, banner_top - banner_drop * 0.48), 0.075, 0.105, 0.022)
        add(vertices, faces, "GateMetal", "brass", context="pennant crest")
        add(kit.box_vertices((x, 0.0, plinth_h + 0.02), (post_w + 0.19, post_d + 0.18, 0.04)),
            kit.BOX_FACES, "GateStone", "rock", context="plinth step")

    # Half-round arch ring.
    segments = 13
    gap = 0.018
    for index in range(segments):
        start = index * math.pi / segments + gap * 0.5
        end = (index + 1) * math.pi / segments - gap * 0.5
        vertices, faces = wedge_geometry(post_h, r_in, r_out, start, end, arch_d)
        color = ("stone", "stone_light", "rock_light")[index % 3]
        add(vertices, faces, "GateStone", color, context="arch voussoir")
    # Keystone and brass identity crest on the front face.
    key_z = post_h + r_out - 0.12
    add(kit.box_vertices((0.0, 0.0, key_z), (0.42, arch_d + 0.06, 0.60)),
        kit.BOX_FACES, "GateStone", "rock", context="keystone")
    front_face = arch_d * 0.5 + 0.06
    vertices, faces = kit.octahedron_geometry((0.0, front_face, key_z), 0.17, 0.24, 0.045)
    add(vertices, faces, "GateMetal", "brass", context="keystone crest")
    return {"post_x": post_x, "opening_top_z": post_h, "top_z": post_h + r_out + 0.18,
            "front_y": arch_d * 0.5 + 0.06}


def validate_collision(spec, bounds):
    collision = spec.get("collision")
    if not isinstance(collision, list) or not collision:
        raise ValueError("environment kit needs explicit collision proxies")
    names = set()
    blocking = []
    for proxy in collision:
        if set(proxy) != {"name", "type", "purpose", "center_m", "size_m"}:
            raise ValueError(f"collision proxy has unexpected fields: {proxy}")
        if proxy["name"] in names:
            raise ValueError(f"duplicate collision proxy name {proxy['name']}")
        names.add(proxy["name"])
        if proxy["type"] != "box" or proxy["purpose"] not in ("blocking", "overhead"):
            raise ValueError(f"invalid collision proxy {proxy['name']}")
        center, size = proxy["center_m"], proxy["size_m"]
        if len(center) != 3 or len(size) != 3 or any(d <= 0 for d in size):
            raise ValueError(f"collision proxy {proxy['name']} needs 3D center and positive size")
        low = [c - s * 0.5 for c, s in zip(center, size, strict=True)]
        high = [c + s * 0.5 for c, s in zip(center, size, strict=True)]
        for axis in range(3):
            if low[axis] < bounds["min"][axis] - 0.03 or high[axis] > bounds["max"][axis] + 0.03:
                raise ValueError(f"collision proxy {proxy['name']} lies outside the mesh bounds")
        if proxy["purpose"] == "blocking":
            blocking.append(proxy)
    if len(blocking) < 2:
        raise ValueError("environment kit needs at least two blocking proxies")
    left = max((p for p in blocking if p["center_m"][0] < 0),
               key=lambda p: p["center_m"][0] + p["size_m"][0] * 0.5)
    right = min((p for p in blocking if p["center_m"][0] > 0),
                key=lambda p: p["center_m"][0] - p["size_m"][0] * 0.5)
    gap = (right["center_m"][0] - right["size_m"][0] * 0.5) - (left["center_m"][0] + left["size_m"][0] * 0.5)
    geometry = spec["geometry"]
    if gap < geometry["min_passage_m"] - 1e-6:
        raise ValueError(f"passage clearance {gap:.3f} m is below {geometry['min_passage_m']} m")
    if abs(gap - geometry["post_clear_width_m"]) > 0.05:
        raise ValueError("collision passage does not match the authored post clearance")
    for proxy in collision:
        if proxy["purpose"] == "overhead":
            bottom = proxy["center_m"][1] - proxy["size_m"][1] * 0.5
            if bottom < geometry["post_height_m"] - 0.05:
                raise ValueError(f"overhead proxy {proxy['name']} blocks the passage below the arch")
    return collision, round(gap, 4)


def main():
    spec, spec_sha256, glb_path, manifest_path, textures_dir = kit.prepare_cli("environment")
    if spec["category"] != "environment" or spec["origin"] != "base_center":
        raise SystemExit("environment spec must target category environment and base_center origin")
    geometry = spec["geometry"]
    keys = ("post_clear_width_m", "post_width_m", "post_depth_m", "post_height_m", "plinth_height_m",
            "arch_inner_radius_m", "arch_outer_radius_m", "arch_depth_m", "banner_drop_m", "min_passage_m")
    for key in keys:
        if not isinstance(geometry.get(key), (int, float)) or geometry[key] <= 0:
            raise SystemExit(f"geometry.{key} must be positive")
    if geometry["arch_inner_radius_m"] * 2 > geometry["post_clear_width_m"] + 0.05:
        raise SystemExit("arch inner radius must not narrow the authored post clearance")
    if geometry["arch_outer_radius_m"] <= geometry["arch_inner_radius_m"]:
        raise SystemExit("arch outer radius must exceed inner radius")
    if geometry["min_passage_m"] > geometry["post_clear_width_m"]:
        raise SystemExit("minimum passage cannot exceed authored clearance")
    lod_spec = spec.get("lod")
    if not isinstance(lod_spec, dict) or not 0.1 <= lod_spec.get("decimate_ratio", 0) < 0.95:
        raise SystemExit("lod.decimate_ratio must stay between 0.1 and 0.95")
    for key in ("texture_max_px", "lod1_max_ratio"):
        if key not in spec["budget"]:
            raise SystemExit(f"budget.{key} is required")
    materials, texture_records = kit.load_material_textures(spec, textures_dir)
    if set(materials) != {"GateStone", "GateMetal", "GateCloth"}:
        raise SystemExit("environment materials must match GateStone, GateMetal and GateCloth")
    for record in texture_records:
        if max(record["width"], record["height"]) > spec["budget"]["texture_max_px"]:
            raise SystemExit(f"{record['name']}: texture exceeds budget texture_max_px")

    kit.fresh_scene()
    builder = kit.MeshBuilder(spec["palette"])
    build_gate(spec, builder)
    obj = kit.build_mesh_object(builder, "SM_WaygateArch", "SM_WaygateArch", materials)
    lod1 = kit.duplicate_lod_object(obj, "SM_WaygateArch_LOD1", lod_spec["decimate_ratio"])
    bpy.context.view_layer.update()
    extents = kit.blender_extents(obj)
    if abs(extents["z"][0]) > 0.005:
        raise ValueError(f"waygate must sit on z=0, got {extents['z'][0]}")
    if abs(extents["x"][0] + extents["x"][1]) > 0.03:
        raise ValueError("waygate origin must be centred between the posts")
    if abs(extents["y"][0] + extents["y"][1]) > 0.2:
        raise ValueError("waygate origin must be centred through the passage")
    expected_height = geometry["post_height_m"] + geometry["arch_outer_radius_m"]
    if abs(extents["z"][1] - expected_height) > 0.35:
        raise ValueError("waygate height does not match the authored arch")
    metrics = kit.validate_mesh(obj, spec["budget"], weight_records=builder.weights)
    lod1_metrics = kit.validate_mesh(lod1, spec["budget"])
    kit.validate_object_weights(lod1)
    bounds = kit.godot_bounds(obj)
    lod1_bounds = kit.godot_bounds(lod1)
    collision, clearance = validate_collision(spec, bounds)
    metrics["collision"] = collision
    metrics["passage_clearance_m"] = clearance
    lod1_ratio = round(lod1_metrics["triangles"] / metrics["triangles"], 4)
    if lod1_ratio > spec["budget"]["lod1_max_ratio"]:
        raise ValueError(f"LOD1 ratio {lod1_ratio} exceeds budget {spec['budget']['lod1_max_ratio']}")
    lods = [
        {"level": 0, "node": obj.name, "triangles": metrics["triangles"],
         "vertices": metrics["vertices"], "materials": metrics["materials"],
         "ratio": 1.0, "bounds_m": bounds},
        {"level": 1, "node": lod1.name, "triangles": lod1_metrics["triangles"],
         "vertices": lod1_metrics["vertices"], "materials": lod1_metrics["materials"],
         "ratio": lod1_ratio, "bounds_m": lod1_bounds},
    ]
    obj.select_set(True)
    lod1.select_set(True)
    bpy.context.view_layer.objects.active = obj

    def export(target):
        result = bpy.ops.export_scene.gltf(
            filepath=str(target), export_format="GLB", export_yup=True, use_selection=True,
            export_vertex_color="ACTIVE", export_cameras=False, export_lights=False,
            export_animations=False, export_skins=False, export_apply=False)
        if result != {"FINISHED"}:
            raise RuntimeError(f"GLB export did not finish: {result}")

    kit.export_and_write(spec, spec_sha256, glb_path, manifest_path,
                         "production/generators/environment.py", metrics, bounds, spec["budget"], export,
                         textures=texture_records, lods=lods)


if __name__ == "__main__":
    main()
