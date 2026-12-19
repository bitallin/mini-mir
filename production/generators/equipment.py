"""Generate Phase 2 weapons: leaf spear and moon-glaive tiers sharing the grip origin."""

import math

import bpy

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import asset_toolkit as kit

LEAF_GEOMETRY = ("shaft_below_grip_m", "shaft_above_grip_m", "shaft_radius_m", "grip_radius_m",
                 "butt_radius_m", "socket_length_m", "blade_length_m", "blade_width_m", "blade_ridge_m")
MOON_GEOMETRY = ("shaft_below_grip_m", "shaft_above_grip_m", "shaft_radius_m", "grip_radius_m",
                 "butt_radius_m", "socket_length_m", "ring_center_z_m", "ring_outer_radius_m",
                 "ring_inner_radius_m", "ring_depth_m", "ring_arc_deg", "ring_gap_center_deg",
                 "ring_segments", "inlay_width_m")
MOON_PALETTE = {"wrap", "bark", "steel", "brass", "cyan", "bone", "deep"}


def build_spear(spec, builder):
    geometry = spec["geometry"]
    below = geometry["shaft_below_grip_m"]
    above = geometry["shaft_above_grip_m"]
    radius = geometry["shaft_radius_m"]
    grip_radius = geometry["grip_radius_m"]
    butt_radius = geometry["butt_radius_m"]
    socket_length = geometry["socket_length_m"]
    blade_length = geometry["blade_length_m"]
    blade_width = geometry["blade_width_m"]
    ridge = geometry["blade_ridge_m"]

    def add(vertices, faces, material, color, context="part", smooth=False):
        builder.add(vertices, faces, material, color, {"root": 1.0}, smooth=smooth, context=context)

    butt_z = -below
    socket_base = above
    vertices, faces = kit.taper_geometry(
        [(0, 0, butt_z), (0, 0, butt_z * 0.45), (0, 0, 0),
         (0, 0, socket_base * 0.55), (0, 0, socket_base)],
        [butt_radius * 0.82, radius * 0.98, radius, radius * 0.94, radius * 0.86], 8)
    add(vertices, faces, "SpearWood", "wood", context="ash haft")
    vertices, faces = kit.taper_geometry(
        [(0, 0, butt_z - 0.012), (0, 0, butt_z + 0.035), (0, 0, butt_z + 0.095)],
        [butt_radius * 1.16, butt_radius * 0.98, butt_radius * 0.86], 8)
    add(vertices, faces, "SpearMetal", "brass", context="butt cap")
    for center in (-0.08, 0.0, 0.08):
        vertices, faces = kit.loft_geometry([
            (0, 0, center - 0.026, grip_radius * 0.97, grip_radius * 0.97),
            (0, 0, center - 0.018, grip_radius, grip_radius),
            (0, 0, center + 0.018, grip_radius, grip_radius),
            (0, 0, center + 0.026, grip_radius * 0.97, grip_radius * 0.97),
        ], 8, 0.12, smooth=True)
        add(vertices, faces, "SpearWood", "bark", context="grip wrap", smooth=True)
    for center in (-0.115, 0.115):
        vertices, faces = kit.loft_geometry([
            (0, 0, center - 0.010, grip_radius * 1.02, grip_radius * 1.02),
            (0, 0, center + 0.010, grip_radius * 1.02, grip_radius * 1.02),
        ], 8, 0.12)
        add(vertices, faces, "SpearMetal", "brass", context="grip collar")

    socket_top = socket_base + socket_length
    vertices, faces = kit.taper_geometry(
        [(0, 0, socket_base - 0.015), (0, 0, socket_base + 0.04),
         (0, 0, socket_base + socket_length * 0.55), (0, 0, socket_top)],
        [radius * 1.36, radius * 1.56, radius * 1.18, radius * 0.55], 8)
    add(vertices, faces, "SpearMetal", "brass", context="leaf socket")
    blade_base = socket_top + 0.010
    for sign in (-1, 1):
        vertices, faces = kit.taper_geometry(
            [(sign * 0.018, 0, socket_top - 0.020),
             (sign * blade_width * 0.26, 0, socket_top + 0.055),
             (sign * blade_width * 0.34, 0, blade_base + 0.075)],
            [0.016, 0.011, 0.005], 6)
        add(vertices, faces, "SpearMetal", "brass", context="split socket prong")

    mid_z = blade_base + blade_length * 0.28
    tip_z = blade_base + blade_length
    rim = [
        (0.0, 0.0, blade_base),
        (-blade_width * 0.5, 0.0, mid_z),
        (0.0, 0.0, tip_z),
        (blade_width * 0.5, 0.0, mid_z),
    ]
    front = (0.0, ridge, mid_z - blade_length * 0.03)
    back = (0.0, -ridge, mid_z - blade_length * 0.03)
    vertices = rim + [front, back]
    faces = [(4, 0, 1), (4, 1, 2), (4, 2, 3), (4, 3, 0),
             (5, 1, 0), (5, 2, 1), (5, 3, 2), (5, 0, 3)]

    def blade_color(vertex):
        if math.isclose(vertex.y, 0.0, abs_tol=1e-9):
            return "steel"
        return "moss_steel"

    builder.add(vertices, faces, "SpearMetal", blade_color, {"root": 1.0}, context="leaf blade")
    return {"blade_base_z": blade_base, "socket_top_z": socket_top, "butt_z": butt_z, "tip_z": tip_z}


def wedge_geometry(center_z, radius_inner, radius_outer, angle_start, angle_end, depth, y_center=0.0):
    section = []
    for angle, radius in [(angle_start, radius_inner), (angle_start, radius_outer),
                          (angle_end, radius_outer), (angle_end, radius_inner)]:
        section.append((radius * math.cos(angle), center_z + radius * math.sin(angle)))
    vertices = [(x, y_center + depth * 0.5, z) for x, z in section]
    vertices += [(x, y_center - depth * 0.5, z) for x, z in section]
    faces = [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
    return vertices, faces


def build_moon_glaive(spec, builder):
    geometry = spec["geometry"]
    metal_material, secondary_material = spec["materials"]
    shaft_material = secondary_material if spec.get("shaft_material") == "wrap" else metal_material
    below = geometry["shaft_below_grip_m"]
    above = geometry["shaft_above_grip_m"]
    radius = geometry["shaft_radius_m"]
    grip_radius = geometry["grip_radius_m"]
    butt_radius = geometry["butt_radius_m"]
    socket_length = geometry["socket_length_m"]
    center_z = geometry["ring_center_z_m"]
    r_inner = geometry["ring_inner_radius_m"]
    r_outer = geometry["ring_outer_radius_m"]
    depth = geometry["ring_depth_m"]
    arc_deg = geometry["ring_arc_deg"]
    gap_center = geometry["ring_gap_center_deg"]
    segments = int(geometry["ring_segments"])
    inlay_width = geometry["inlay_width_m"]
    bone_length = geometry.get("inner_bone_length_m", 0.0)

    def add(vertices, faces, material, color, context="part", smooth=False):
        builder.add(vertices, faces, material, color, {"root": 1.0}, smooth=smooth, context=context)

    butt_z = -below
    socket_base = above
    shaft_color = "bark" if spec.get("shaft_material") == "wrap" else "deep"
    vertices, faces = kit.taper_geometry(
        [(0, 0, butt_z), (0, 0, butt_z * 0.45), (0, 0, 0),
         (0, 0, socket_base * 0.55), (0, 0, socket_base)],
        [butt_radius * 0.82, radius * 0.98, radius, radius * 0.94, radius * 0.86], 8)
    add(vertices, faces, shaft_material, shaft_color, context="glaive haft")
    vertices, faces = kit.taper_geometry(
        [(0, 0, butt_z - 0.012), (0, 0, butt_z + 0.035), (0, 0, butt_z + 0.095)],
        [butt_radius * 1.16, butt_radius * 0.98, butt_radius * 0.86], 8)
    add(vertices, faces, metal_material, "brass", context="butt cap")
    for center in (-0.08, 0.0, 0.08):
        vertices, faces = kit.loft_geometry([
            (0, 0, center - 0.026, grip_radius * 0.97, grip_radius * 0.97),
            (0, 0, center - 0.018, grip_radius, grip_radius),
            (0, 0, center + 0.018, grip_radius, grip_radius),
            (0, 0, center + 0.026, grip_radius * 0.97, grip_radius * 0.97),
        ], 8, 0.12, smooth=True)
        add(vertices, faces, secondary_material, "wrap", context="grip wrap", smooth=True)
    for center in (-0.115, 0.115):
        vertices, faces = kit.loft_geometry([
            (0, 0, center - 0.010, grip_radius * 1.02, grip_radius * 1.02),
            (0, 0, center + 0.010, grip_radius * 1.02, grip_radius * 1.02),
        ], 8, 0.12)
        add(vertices, faces, metal_material, "brass", context="grip collar")

    socket_top = socket_base + socket_length
    vertices, faces = kit.taper_geometry(
        [(0, 0, socket_base - 0.015), (0, 0, socket_base + 0.04),
         (0, 0, socket_base + socket_length * 0.55), (0, 0, socket_top)],
        [radius * 1.36, radius * 1.56, radius * 1.18, radius * 0.55], 8)
    add(vertices, faces, metal_material, "brass", context="moon socket")

    # Open crescent blade with a deliberate gap and deep cyan inlay band.
    gap_deg = 360.0 - arc_deg
    start = math.radians(gap_center + gap_deg * 0.5)
    arc = math.radians(arc_deg)
    segment_gap = 0.004
    for index in range(segments):
        a0 = start + arc * index / segments + segment_gap
        a1 = start + arc * (index + 1) / segments - segment_gap
        vertices, faces = wedge_geometry(center_z, r_inner, r_outer, a0, a1, depth)
        color = "brass" if index in (0, segments - 1) else ("steel" if index % 3 else "bone")
        add(vertices, faces, metal_material, color, context="moon crescent segment")
    inlay_start = start + arc * 0.10
    inlay_span = arc * 0.80
    inlay_segments = max(3, segments - 2)
    inlay_in = r_inner + 0.012
    inlay_out = inlay_in + inlay_width
    if inlay_out >= r_outer - 0.02:
        raise ValueError("inlay band exceeds the crescent thickness")
    for index in range(inlay_segments):
        a0 = inlay_start + inlay_span * index / inlay_segments + segment_gap
        a1 = inlay_start + inlay_span * (index + 1) / inlay_segments - segment_gap
        vertices, faces = wedge_geometry(center_z, inlay_in, inlay_out, a0, a1, depth + 0.026)
        add(vertices, faces, metal_material, "cyan", context="moon inlay")

    bridge_z = center_z - r_outer + 0.035
    add(kit.box_vertices((0.0, 0.0, bridge_z), (0.16, depth + 0.04, 0.10)), kit.BOX_FACES,
        metal_material, "brass", context="crescent heel")
    for angle in (start, start + arc):
        mid_radius = (r_inner + r_outer) * 0.5
        tip = (mid_radius * math.cos(angle), 0.0, center_z + mid_radius * math.sin(angle))
        vertices, faces = kit.octahedron_geometry(tip, 0.030, 0.042, depth * 0.62)
        add(vertices, faces, metal_material, "brass", context="crescent tip")
    for side in (-1, 1):
        vertices, faces = kit.octahedron_geometry(
            (0.0, side * (depth * 0.5 + 0.024), bridge_z), 0.055, 0.070, 0.022)
        add(vertices, faces, metal_material, "brass", context="crescent rivet")

    if bone_length > 0:
        cord_top = center_z + r_inner - 0.015
        vertices, faces = kit.taper_geometry(
            [(0, 0, cord_top), (0, 0, cord_top - 0.11)], [0.006, 0.006], 5)
        add(vertices, faces, metal_material, "brass", context="suspended bone cord")
        bone_center = cord_top - 0.11 - bone_length * 0.5
        vertices, faces = kit.taper_geometry(
            [(0, 0, bone_center + bone_length * 0.5), (0, 0, bone_center + bone_length * 0.15),
             (0, 0, bone_center - bone_length * 0.15), (0, 0, bone_center - bone_length * 0.5)],
            [0.014, 0.040, 0.036, 0.012], 6)
        add(vertices, faces, secondary_material, "bone", context="suspended bone")

    return {"socket_top_z": socket_top, "butt_z": butt_z,
            "tip_z": center_z + r_outer + 0.06, "ring_center_z": center_z}


def validate_spec(spec):
    style = spec.get("style", "leaf_spear")
    geometry = spec["geometry"]
    if style == "leaf_spear":
        for key in LEAF_GEOMETRY:
            if not isinstance(geometry.get(key), (int, float)) or geometry[key] <= 0:
                raise SystemExit(f"geometry.{key} must be positive")
        if geometry["blade_width_m"] > geometry["blade_length_m"] * 0.6:
            raise SystemExit("leaf blade is too wide for its length")
        if not {"wood", "bark", "steel", "moss_steel", "brass"} <= set(spec["palette"]):
            raise SystemExit("equipment palette is missing required colours")
        expected_materials = {"SpearWood", "SpearMetal"}
    elif style == "moon_glaive":
        for key in MOON_GEOMETRY:
            if not isinstance(geometry.get(key), (int, float)) or geometry[key] <= 0:
                raise SystemExit(f"geometry.{key} must be positive")
        bone_length = geometry.get("inner_bone_length_m", 0.0)
        if not isinstance(bone_length, (int, float)) or bone_length < 0:
            raise SystemExit("geometry.inner_bone_length_m must be zero or positive")
        if geometry["ring_inner_radius_m"] <= 0.08:
            raise SystemExit("moon ring inner radius is too small")
        if geometry["ring_inner_radius_m"] >= geometry["ring_outer_radius_m"]:
            raise SystemExit("moon ring inner radius must be smaller than the outer radius")
        if not 180.0 <= geometry["ring_arc_deg"] <= 345.0:
            raise SystemExit("moon ring arc must stay between 180 and 345 degrees")
        if not isinstance(geometry["ring_segments"], int) or not 5 <= geometry["ring_segments"] <= 32:
            raise SystemExit("moon ring segments must be an integer between 5 and 32")
        if bone_length > 0 and bone_length > geometry["ring_inner_radius_m"] * 1.6:
            raise SystemExit("suspended bone must fit inside the moon ring opening")
        if not MOON_PALETTE <= set(spec["palette"]):
            raise SystemExit("moon glaive palette is missing required colours")
        materials = spec.get("materials")
        if not isinstance(materials, list) or len(materials) != 2 or len(set(materials)) != 2:
            raise SystemExit("moon glaive must declare exactly two materials")
        if spec.get("shaft_material") not in ("wrap", "metal"):
            raise SystemExit("moon glaive shaft_material must be wrap or metal")
        expected_materials = set(materials)
    else:
        raise SystemExit(f"unsupported equipment style {style}")
    if geometry["grip_radius_m"] <= geometry["shaft_radius_m"]:
        raise SystemExit("grip radius must be larger than the haft radius")
    if spec.get("attachment_socket") != "weapon_r":
        raise SystemExit("equipment must declare weapon_r as its attachment socket")
    return style, expected_materials


def main():
    spec, spec_sha256, glb_path, manifest_path, textures_dir = kit.prepare_cli("equipment")
    if spec["category"] != "equipment" or spec["origin"] != "grip":
        raise SystemExit("equipment spec must target category equipment and grip origin")
    style, expected_materials = validate_spec(spec)
    geometry = spec["geometry"]
    lod_spec = spec.get("lod")
    if not isinstance(lod_spec, dict) or not 0.1 <= lod_spec.get("decimate_ratio", 0) < 0.95:
        raise SystemExit("lod.decimate_ratio must stay between 0.1 and 0.95")
    for key in ("texture_max_px", "lod1_max_ratio"):
        if key not in spec["budget"]:
            raise SystemExit(f"budget.{key} is required")
    materials, texture_records = kit.load_material_textures(spec, textures_dir)
    if set(materials) != expected_materials:
        raise SystemExit(f"equipment materials must match {sorted(expected_materials)}")
    for record in texture_records:
        if max(record["width"], record["height"]) > spec["budget"]["texture_max_px"]:
            raise SystemExit(f"{record['name']}: texture exceeds budget texture_max_px")

    slug = Path(spec["_source_rel"]).stem
    mesh_name = "SM_" + "".join(part.capitalize() for part in slug.split("_"))
    kit.fresh_scene()
    builder = kit.MeshBuilder(spec["palette"])
    layout = build_spear(spec, builder) if style == "leaf_spear" else build_moon_glaive(spec, builder)
    obj = kit.build_mesh_object(builder, mesh_name, mesh_name, materials)
    lod1 = kit.duplicate_lod_object(obj, f"{mesh_name}_LOD1", lod_spec["decimate_ratio"])
    bpy.context.view_layer.update()
    extents = kit.blender_extents(obj)
    if not extents["z"][0] < -0.5 or extents["z"][1] < 0.8:
        raise ValueError("weapon must extend both below and above the grip origin")
    near_grip = [v for v in builder.vertices if abs(v[2]) <= 0.035]
    if not near_grip:
        raise ValueError("weapon has no geometry at the grip origin")
    radii = [math.hypot(v[0], v[1]) for v in near_grip]
    if min(radii) < 0.004 or max(radii) > geometry["grip_radius_m"] * 1.45:
        raise ValueError(f"grip origin is not centred on the shaft: radii {min(radii):.4f}..{max(radii):.4f}")

    metrics = kit.validate_mesh(obj, spec["budget"], weight_records=builder.weights)
    metrics["grip_at_origin"] = True
    lod1_metrics = kit.validate_mesh(lod1, spec["budget"])
    kit.validate_object_weights(lod1)
    bounds = kit.godot_bounds(obj)
    lod1_bounds = kit.godot_bounds(lod1)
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
                         "production/generators/equipment.py", metrics, bounds, spec["budget"], export,
                         textures=texture_records, lods=lods)


if __name__ == "__main__":
    main()
