"""Generate the Phase 2 rare-pickup light pillar feedback sample."""

import math
import random

import bpy

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import asset_toolkit as kit


def ring_geometry(outer, inner, height, segments=16):
    vertices = []
    for i in range(segments):
        angle = math.tau * i / segments
        cos_a, sin_a = math.cos(angle), math.sin(angle)
        vertices.extend([
            (outer * cos_a, outer * sin_a, 0.0),
            (outer * cos_a, outer * sin_a, height),
            (inner * cos_a, inner * sin_a, height),
            (inner * cos_a, inner * sin_a, 0.0),
        ])
    faces = []
    for i in range(segments):
        j = (i + 1) % segments
        a, b = 4 * i, 4 * j
        faces.append((a, b, b + 1, a + 1))
        faces.append((a + 1, b + 1, b + 2, a + 2))
        faces.append((a + 2, b + 2, b + 3, a + 3))
        faces.append((a + 3, b + 3, b, a))
    return vertices, faces


def build_feedback(spec, builder):
    geometry = spec["geometry"]
    rng = random.Random(spec["seed"])

    def add(vertices, faces, material, color, context="part", smooth=False):
        builder.add(vertices, faces, material, color, {"root": 1.0}, smooth=smooth, context=context)

    outer = geometry["ring_outer_radius_m"]
    inner = geometry["ring_inner_radius_m"]
    ring_h = geometry["ring_height_m"]
    vertices, faces = ring_geometry(outer, inner, ring_h)
    add(vertices, faces, "PickupMetal", "brass", context="relic ring")
    vertices, faces = kit.loft_geometry([
        (0, 0, ring_h * 0.55, outer * 0.86, outer * 0.86),
        (0, 0, ring_h * 0.95, outer * 0.84, outer * 0.84),
    ], 12, 0.26, smooth=True)
    add(vertices, faces, "PickupGlow", "crystal", context="relic ring inlay", smooth=True)

    beam_h = geometry["beam_height_m"]
    vertices, faces = kit.loft_geometry([
        (0, 0, ring_h * 0.5, geometry["beam_bottom_radius_m"], geometry["beam_bottom_radius_m"]),
        (0, 0, beam_h * 0.52, geometry["beam_bottom_radius_m"] * 0.54,
         geometry["beam_bottom_radius_m"] * 0.54),
        (0, 0, beam_h, geometry["beam_top_radius_m"], geometry["beam_top_radius_m"]),
    ], 8, 0.2, smooth=True)
    add(vertices, faces, "PickupGlow", "glow", context="light beam", smooth=True)

    shard_count = geometry["shards"]
    if not 3 <= shard_count <= 8:
        raise ValueError("feedback shard count must stay between 3 and 8")
    spread = geometry["shard_spread_m"]
    shard_h = geometry["shard_height_m"]
    for index in range(shard_count):
        angle = math.tau * index / shard_count + 0.35
        x, y = spread * math.cos(angle), spread * math.sin(angle)
        height = shard_h * rng.uniform(0.86, 1.06)
        width = rng.uniform(0.040, 0.056)
        vertices, faces = kit.loft_geometry([
            (x, y, ring_h, width * 0.62, width * 0.62),
            (x + 0.01 * math.cos(angle), y + 0.01 * math.sin(angle), ring_h + height * 0.48,
             width, width),
            (x + 0.025 * math.cos(angle), y + 0.025 * math.sin(angle), ring_h + height,
             0.004, 0.004),
        ], 6, angle, smooth=False)
        add(vertices, faces, "PickupGlow",
            lambda v, limit=ring_h + height * 0.7: "glow" if v.z > limit else "crystal",
            context="crystal shard")

    vertices, faces = kit.octahedron_geometry((0.0, 0.0, ring_h + shard_h * 1.12), 0.065, 0.135, 0.065)
    add(vertices, faces, "PickupGlow", "glow", context="hovering core")
    return {"ring_height_m": ring_h, "beam_height_m": beam_h}


def main():
    spec, spec_sha256, glb_path, manifest_path, textures_dir = kit.prepare_cli("feedback")
    if spec["category"] != "feedback" or spec["origin"] != "base_center":
        raise SystemExit("feedback spec must target category feedback and base_center origin")
    geometry = spec["geometry"]
    for key in ("ring_outer_radius_m", "ring_inner_radius_m", "ring_height_m", "beam_height_m",
                "beam_bottom_radius_m", "beam_top_radius_m", "shard_height_m", "shard_spread_m"):
        if not isinstance(geometry.get(key), (int, float)) or geometry[key] <= 0:
            raise SystemExit(f"geometry.{key} must be positive")
    if geometry["ring_inner_radius_m"] >= geometry["ring_outer_radius_m"]:
        raise SystemExit("feedback ring inner radius must stay below outer radius")
    if geometry["beam_top_radius_m"] >= geometry["beam_bottom_radius_m"]:
        raise SystemExit("feedback beam must taper upward")
    pulse = spec.get("pulse")
    if not isinstance(pulse, dict) or pulse.get("period_s", 0) < 0.4 or pulse.get("period_s", 2) > 4.0:
        raise SystemExit("feedback pulse period must stay between 0.4 and 4.0 seconds")
    if pulse.get("hover_m", 0) < 0 or pulse.get("hover_m", 1) > 0.2:
        raise SystemExit("feedback hover must stay small")
    if not {"crystal", "glow", "brass"} <= set(spec["palette"]):
        raise SystemExit("feedback palette is missing required colours")
    lod_spec = spec.get("lod")
    if not isinstance(lod_spec, dict) or not 0.1 <= lod_spec.get("decimate_ratio", 0) < 0.95:
        raise SystemExit("lod.decimate_ratio must stay between 0.1 and 0.95")
    for key in ("texture_max_px", "lod1_max_ratio"):
        if key not in spec["budget"]:
            raise SystemExit(f"budget.{key} is required")
    materials, texture_records = kit.load_material_textures(spec, textures_dir)
    if set(materials) != {"PickupGlow", "PickupMetal"}:
        raise SystemExit("feedback materials must match PickupGlow and PickupMetal")
    for record in texture_records:
        if max(record["width"], record["height"]) > spec["budget"]["texture_max_px"]:
            raise SystemExit(f"{record['name']}: texture exceeds budget texture_max_px")

    kit.fresh_scene()
    builder = kit.MeshBuilder(spec["palette"])
    layout = build_feedback(spec, builder)
    obj = kit.build_mesh_object(builder, "SM_FeedbackPickup", "SM_FeedbackPickup", materials)
    lod1 = kit.duplicate_lod_object(obj, "SM_FeedbackPickup_LOD1", lod_spec["decimate_ratio"])
    bpy.context.view_layer.update()
    extents = kit.blender_extents(obj)
    if abs(extents["z"][0]) > 0.005:
        raise ValueError(f"feedback sample must sit on z=0, got {extents['z'][0]}")
    if abs(extents["x"][0] + extents["x"][1]) > 0.02 or abs(extents["y"][0] + extents["y"][1]) > 0.02:
        raise ValueError("feedback sample origin must sit at its base centre")
    if abs(extents["z"][1] - max(layout["beam_height_m"], layout["ring_height_m"] + geometry["shard_height_m"] * 1.3)) > 0.5:
        raise ValueError("feedback sample height does not match the authored beam and shards")
    metrics = kit.validate_mesh(obj, spec["budget"], weight_records=builder.weights)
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
                         "production/generators/feedback.py", metrics, bounds, spec["budget"], export,
                         textures=texture_records, lods=lods)


if __name__ == "__main__":
    main()
