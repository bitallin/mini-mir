"""Generate original character-space equipment meshes (armor, helm, boots, belt,
amulet, bracer, ring, medal) from checked-in JSON parameters.

Gear shares the character's rest-pose space (feet between, Y forward, Z up in
Blender) so the client can attach it to the waywatcher model without extra
sockets. Each asset uses two procedural materials, one explicit LOD1 and a
deterministic manifest matching the existing asset pipeline.
"""

import math
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))

import asset_toolkit as kit

STYLES = {"vest", "plate", "cuirass", "helm", "greathelm", "boots", "greaves",
          "belt", "amulet", "bracer", "ring", "signet", "medal"}
SLOTS = {"armor", "helmet", "necklace", "bracelet", "ring", "belt", "boots", "medal"}
REQUIRED_PALETTE = {"base", "base_dark", "base_light", "trim", "glow", "leather", "deep"}


def validate_spec(spec):
    if spec["category"] != "gear" or spec["origin"] != "character_space":
        raise SystemExit("gear spec must target category gear and origin character_space")
    if spec.get("attachment_socket") != "character_space":
        raise SystemExit("gear must attach in character_space")
    slot = spec.get("slot")
    if slot not in SLOTS:
        raise SystemExit(f"unsupported gear slot {slot!r}")
    style = spec.get("style")
    if style not in STYLES:
        raise SystemExit(f"unsupported gear style {style!r}")
    if not REQUIRED_PALETTE <= set(spec.get("palette", {})):
        raise SystemExit("gear palette is missing required colours")
    materials = spec.get("materials")
    if not isinstance(materials, list) or len(materials) != 2 or len(set(materials)) != 2:
        raise SystemExit("gear must declare exactly two materials")
    lod = spec.get("lod", {})
    if not isinstance(lod, dict) or not 0.1 <= lod.get("decimate_ratio", 0) < 0.94:
        raise SystemExit("lod.decimate_ratio must stay between 0.1 and 0.94")
    for key in ("triangles", "materials", "bytes", "texture_max_px", "lod1_max_ratio"):
        if spec.get("budget", {}).get(key, 0) <= 0:
            raise SystemExit(f"budget.{key} must be positive")
    if not isinstance(spec.get("geometry"), dict) or not spec["geometry"]:
        raise SystemExit("geometry is required")
    return style, slot


class GearBuilder:
    def __init__(self, spec):
        self.spec = spec
        self.builder = kit.MeshBuilder(spec["palette"])
        self.materials = spec["materials"]

    def add(self, vertices, faces, material, color, smooth=False, context="part"):
        self.builder.add(vertices, faces, self.materials[material], color, {"root": 1.0},
                         smooth=smooth, context=context)

    def loft(self, material, color, rings, sides=10, phase=0.0, smooth=True, context="loft"):
        vertices, faces = kit.loft_geometry(rings, sides, phase, smooth=smooth)
        self.add(vertices, faces, material, color, smooth=smooth, context=context)

    def box(self, material, color, center, size, turn=0.0, context="box"):
        self.add(kit.box_vertices(center, size, turn), kit.BOX_FACES, material, color, context=context)

    def taper(self, material, color, points, radii, sides=8, smooth=True, context="taper"):
        vertices, faces = kit.taper_geometry(points, radii, sides)
        self.add(vertices, faces, material, color, smooth=smooth, context=context)

    def octa(self, material, color, center, width, height, depth, context="gem"):
        vertices, faces = kit.octahedron_geometry(center, width, height, depth)
        self.add(vertices, faces, material, color, context=context)


def build_armor(g, geometry, style):
    bw = geometry.get("waist_half_width_m", 0.18)
    bd = geometry.get("waist_half_depth_m", 0.13)
    cw = geometry.get("chest_half_width_m", 0.23)
    cd = geometry.get("chest_half_depth_m", 0.155)
    bottom = geometry.get("bottom_z_m", 0.92)
    top = geometry.get("top_z_m", 1.40)
    shoulder = geometry.get("shoulder_pad_m", 0.07)
    trim = geometry.get("trim_width_m", 0.03)
    mid = bottom + (top - bottom) * 0.52
    g.loft(0, "base", [
        (0, 0, bottom, bw * 1.04, bd * 1.04),
        (0, 0, bottom + 0.08, bw * 0.98, bd * 0.98),
        (0, 0, mid, (bw + cw) * 0.5, (bd + cd) * 0.5),
        (0, 0, top - 0.09, cw * 0.98, cd * 0.98),
        (0, 0, top, cw * 0.80, cd * 0.78),
    ], sides=10, phase=math.pi / 10, smooth=True, context="torso shell")
    # Waist and chest trim bands.
    for z, factor in ((bottom + 0.03, 1.06), (mid + 0.03, 1.05)):
        width = bw if z < mid else cw
        depth = bd if z < mid else cd
        g.loft(1, "trim", [
            (0, 0, z - trim * 0.5, width * factor, depth * factor),
            (0, 0, z + trim * 0.5, width * factor, depth * factor),
        ], sides=10, phase=math.pi / 10, smooth=False, context="armor trim")
    # Skirt/tassets below the waist.
    if style in ("plate", "cuirass"):
        g.loft(1, "base_dark", [
            (0, 0, bottom - 0.10, bw * 1.20, bd * 1.18),
            (0, 0, bottom + 0.02, bw * 1.05, bd * 1.05),
        ], sides=10, phase=math.pi / 10, smooth=False, context="tasset skirt")
    # Shoulder pauldrons.
    for side in (-1.0, 1.0):
        g.octa(1 if style == "cuirass" else 0, "base_light",
               (side * (cw + shoulder * 0.25), 0.0, top - 0.06),
               shoulder, shoulder * 0.82, shoulder * 1.25, context="pauldron")
        g.octa(1, "trim", (side * (cw + shoulder * 0.34), 0.02, top - 0.02),
               shoulder * 0.36, shoulder * 0.36, shoulder * 0.46, context="pauldron stud")
    # Front chest emblem and gorget.
    g.octa(1, "glow", (0.0, cd + 0.018, mid + 0.10), 0.038, 0.055, 0.022, context="chest emblem")
    g.loft(1, "trim", [
        (0, 0, top - 0.015, cw * 0.72, cd * 0.66),
        (0, 0, top + 0.035, cw * 0.62, cd * 0.56),
    ], sides=10, phase=math.pi / 10, smooth=False, context="gorget")


def build_helm(g, geometry, style):
    rx = geometry.get("head_radius_x_m", 0.145)
    ry = geometry.get("head_radius_y_m", 0.155)
    bottom = geometry.get("bottom_z_m", 1.50)
    top = geometry.get("top_z_m", 1.76)
    crest = geometry.get("crest_height_m", 0.10)
    g.loft(0, "base", [
        (0, 0, bottom, rx, ry),
        (0, 0, bottom + 0.07, rx * 1.03, ry * 1.02),
        (0, 0, top - 0.10, rx * 0.92, ry * 0.92),
        (0, 0, top - 0.03, rx * 0.60, ry * 0.62),
        (0, 0, top, rx * 0.20, ry * 0.22),
    ], sides=10, phase=math.pi / 10, smooth=True, context="helm dome")
    g.loft(1, "trim", [
        (0, 0, bottom - 0.012, rx * 1.07, ry * 1.07),
        (0, 0, bottom + 0.032, rx * 1.07, ry * 1.07),
    ], sides=10, phase=math.pi / 10, smooth=False, context="helm brow band")
    # Face plate and eye slit.
    g.box(0, "base_dark", (0.0, ry * 0.82, bottom + 0.105), (rx * 1.45, 0.045, 0.095), context="face plate")
    g.box(1, "glow", (0.0, ry * 0.86, bottom + 0.128), (rx * 1.15, 0.022, 0.024), context="eye slit")
    # Cheek guards.
    for side in (-1.0, 1.0):
        g.box(0, "base_dark", (side * rx * 0.88, 0.03, bottom + 0.075), (0.035, ry * 1.25, 0.13), context="cheek guard")
    # Crest fin along the crown.
    g.box(1, "trim", (0.0, -0.015, top + crest * 0.35), (0.028, ry * 1.45, crest), context="helm crest")
    g.octa(1, "glow", (0.0, ry + 0.012, bottom + 0.19), 0.026, 0.034, 0.018, context="helm gem")
    if style == "greathelm":
        for side in (-1.0, 1.0):
            g.taper(1, "trim", [
                (side * rx * 0.78, -0.02, top - 0.08),
                (side * rx * 1.35, -0.04, top + crest * 0.55),
            ], [0.020, 0.006], 5, smooth=True, context="helm horn")


def build_boots(g, geometry, style):
    spread = geometry.get("spread_m", 0.135)
    boot_h = geometry.get("boot_height_m", 0.18)
    shaft_top = geometry.get("shaft_top_m", 0.34)
    radius = geometry.get("radius_m", 0.088)
    for side in (-1.0, 1.0):
        x = side * spread
        g.loft(0, "leather", [
            (x, 0.045, 0.015, radius * 0.92, radius * 1.55),
            (x, 0.040, 0.075, radius * 1.02, radius * 1.68),
            (x, 0.020, 0.145, radius * 0.92, radius * 1.15),
            (x, 0.0, 0.200, radius * 0.84, radius * 0.92),
        ], sides=10, phase=math.pi / 10, smooth=True, context="boot foot")
        g.loft(0 if style == "boots" else 0, "base", [
            (x, 0.0, 0.185, radius * 0.92, radius * 0.96),
            (x, 0.0, (0.185 + shaft_top) * 0.5, radius * 0.90, radius * 0.94),
            (x, 0.0, shaft_top, radius * 0.82, radius * 0.86),
        ], sides=10, phase=math.pi / 10, smooth=True, context="boot shaft")
        g.loft(1, "trim", [
            (x, 0.0, shaft_top - 0.032, radius * 0.96, radius * 1.0),
            (x, 0.0, shaft_top + 0.010, radius * 0.94, radius * 0.98),
        ], sides=10, phase=math.pi / 10, smooth=False, context="boot cuff")
        g.octa(1, "trim", (x, 0.045 + radius * 1.35, 0.06), radius * 0.52, 0.030, 0.045, context="toe cap")
        if style == "greaves":
            g.box(1, "trim", (x, radius * 0.92, 0.255), (0.028, 0.070, 0.14), context="greave plate")


def build_belt(g, geometry, style):
    w = geometry.get("waist_half_width_m", 0.20)
    d = geometry.get("waist_half_depth_m", 0.15)
    h = geometry.get("height_m", 0.07)
    buckle = geometry.get("buckle_m", 0.055)
    z = 1.01
    g.loft(0, "leather", [
        (0, 0, z - h * 0.5, w, d),
        (0, 0, z, w * 1.02, d * 1.02),
        (0, 0, z + h * 0.5, w, d),
    ], sides=12, phase=math.pi / 12, smooth=True, context="belt band")
    for dz in (-h * 0.5, h * 0.5):
        g.loft(1, "trim", [
            (0, 0, z + dz - 0.010, w * 1.04, d * 1.04),
            (0, 0, z + dz + 0.010, w * 1.04, d * 1.04),
        ], sides=12, phase=math.pi / 12, smooth=False, context="belt edge")
    g.box(1, "trim", (0.0, d + 0.022, z), (buckle * 1.8, 0.035, buckle * 1.45), context="buckle")
    g.octa(1, "glow", (0.0, d + 0.045, z), buckle * 0.46, buckle * 0.60, 0.022, context="buckle gem")
    g.box(0, "base_dark", (w * 0.70, d * 0.78, z - 0.035), (0.07, 0.055, 0.11), context="belt pouch")


def build_amulet(g, geometry, style):
    nr = geometry.get("neck_radius_m", 0.125)
    pz = geometry.get("pendant_z_m", 1.25)
    size = geometry.get("pendant_size_m", 0.05)
    # Chain links around the neck.
    links = 12
    for index in range(links):
        angle = math.tau * index / links
        x = nr * math.cos(angle)
        y = nr * 0.86 * math.sin(angle)
        if y < -0.02:
            continue
        g.box(1, "trim", (x, y, 1.405 + 0.02 * math.sin(angle)), (0.026, 0.026, 0.022),
              turn=angle, context="chain link")
    g.box(1, "trim", (0.0, 0.125, 1.355), (0.022, 0.022, 0.10), context="pendant bail")
    g.octa(0, "base_light", (0.0, 0.155, pz), size, size * 1.35, size * 0.55, context="pendant stone")
    g.octa(1, "glow", (0.0, 0.175, pz), size * 0.46, size * 0.62, size * 0.30, context="pendant core")


def build_bracer(g, geometry, style):
    ax = geometry.get("arm_x_m", 0.31)
    ay = geometry.get("arm_y_m", 0.055)
    cz = geometry.get("center_z_m", 1.00)
    radius = geometry.get("radius_m", 0.062)
    height = geometry.get("height_m", 0.15)
    for side in (-1.0, 1.0):
        x = side * ax
        g.loft(0, "leather", [
            (x, ay, cz - height * 0.5, radius * 0.94, radius * 0.94),
            (x, ay, cz, radius, radius),
            (x, ay, cz + height * 0.5, radius * 0.90, radius * 0.90),
        ], sides=8, smooth=True, context="bracer wrap")
        for dz in (-height * 0.5, height * 0.5):
            g.loft(1, "trim", [
                (x, ay, cz + dz - 0.015, radius * 1.06, radius * 1.06),
                (x, ay, cz + dz + 0.015, radius * 1.06, radius * 1.06),
            ], sides=8, smooth=False, context="bracer band")
        g.octa(1, "glow", (x + side * radius * 0.92, ay, cz), 0.022, 0.030, 0.030, context="bracer stud")


def build_ring(g, geometry, style):
    hx = geometry.get("hand_x_m", -0.33)
    hy = geometry.get("hand_y_m", 0.06)
    hz = geometry.get("hand_z_m", 0.91)
    radius = geometry.get("radius_m", 0.048)
    gem = geometry.get("gem_m", 0.026)
    g.loft(0, "trim", [
        (hx, hy, hz - 0.014, radius, radius),
        (hx, hy, hz + 0.014, radius, radius),
    ], sides=10, smooth=True, context="ring band")
    g.octa(1, "glow", (hx, hy, hz + 0.022), gem, gem * 0.75, gem * 1.15, context="ring stone")
    if style == "signet":
        g.box(0, "base_light", (hx, hy + 0.012, hz + 0.004), (radius * 1.25, 0.028, 0.026), context="signet face")
        g.octa(1, "glow", (hx, hy + 0.030, hz + 0.010), gem * 0.80, gem * 0.58, gem * 0.48, context="signet crest")


def build_medal(g, geometry, style):
    cy = geometry.get("center_y_m", 0.185)
    cz = geometry.get("center_z_m", 1.25)
    size = geometry.get("size_m", 0.062)
    for side in (-1.0, 1.0):
        g.box(0, "base_dark", (side * 0.035, cy - 0.015, cz + 0.135), (0.045, 0.020, 0.19),
              turn=side * 0.10, context="medal ribbon")
    g.octa(0, "base_light", (0.0, cy, cz), size, size, 0.026, context="medal disc")
    g.octa(1, "glow", (0.0, cy + 0.024, cz), size * 0.58, size * 0.58, 0.018, context="medal emblem")
    g.box(1, "trim", (0.0, cy + 0.012, cz + size * 0.95), (0.035, 0.020, 0.050), context="medal clasp")


BUILDERS = {
    "vest": build_armor, "plate": build_armor, "cuirass": build_armor,
    "helm": build_helm, "greathelm": build_helm,
    "boots": build_boots, "greaves": build_boots,
    "belt": build_belt,
    "amulet": build_amulet,
    "bracer": build_bracer,
    "ring": build_ring, "signet": build_ring,
    "medal": build_medal,
}


def main():
    spec, spec_sha256, glb_path, manifest_path, textures_dir = kit.prepare_cli("gear")
    style, _slot = validate_spec(spec)
    geometry = spec["geometry"]
    materials, texture_records = kit.load_material_textures(spec, textures_dir)
    if set(materials) != set(spec["materials"]):
        raise SystemExit(f"gear materials must match {sorted(spec['materials'])}")
    for record in texture_records:
        if max(record["width"], record["height"]) > spec["budget"]["texture_max_px"]:
            raise SystemExit(f"{record['name']}: texture exceeds budget texture_max_px")

    slug = Path(spec["_source_rel"]).stem
    mesh_name = "SM_" + "".join(part.capitalize() for part in slug.split("_"))
    kit.fresh_scene()
    builder = GearBuilder(spec)
    BUILDERS[style](builder, geometry, style)
    obj = kit.build_mesh_object(builder.builder, mesh_name, mesh_name, materials)
    lod1 = kit.duplicate_lod_object(obj, f"{mesh_name}_LOD1", spec["lod"]["decimate_ratio"])
    bpy.context.view_layer.update()
    metrics = kit.validate_mesh(obj, spec["budget"], weight_records=builder.builder.weights)
    lod1_metrics = kit.validate_mesh(lod1, spec["budget"])
    bounds = kit.godot_bounds(obj)
    lod1_bounds = kit.godot_bounds(lod1)
    if bounds["min"][1] < -0.05 or bounds["max"][1] > 2.2:
        raise ValueError("gear must fit the 0-2.2 m body envelope")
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
    bpy.ops.object.select_all(action="DESELECT")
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
                         "production/generators/gear.py", metrics, bounds,
                         spec["budget"], export, textures=texture_records, lods=lods)


if __name__ == "__main__":
    main()
