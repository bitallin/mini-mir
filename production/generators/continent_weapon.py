"""Generate original first-continent relic weapons sharing the weapon_r grip origin.

Supported styles: greatsword, sabre, waraxe, scythe, maul, staff, glaive.
Each asset uses two procedural materials (metal body + accent/grip material),
an explicit LOD1 and deterministic geometry from checked-in JSON parameters.
"""

import math
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))

import asset_toolkit as kit

STYLES = {"greatsword", "sabre", "waraxe", "scythe", "maul", "staff", "glaive"}
REQUIRED_PALETTE = {"blade", "blade_light", "trim", "wood", "leather", "glow", "deep", "armor", "armor_dark"}


def validate_spec(spec):
    if spec["category"] != "equipment" or spec["origin"] != "grip":
        raise SystemExit("continent weapon spec must target equipment and grip origin")
    if spec.get("attachment_socket") != "weapon_r":
        raise SystemExit("continent weapon must attach to weapon_r")
    style = spec.get("style")
    if style not in STYLES:
        raise SystemExit(f"unsupported weapon style {style!r}")
    geometry = spec.get("geometry", {})
    for key in ("shaft_below_grip_m", "shaft_above_grip_m", "shaft_radius_m", "grip_radius_m",
                "blade_length_m", "blade_width_m"):
        if not isinstance(geometry.get(key), (int, float)) or geometry[key] <= 0:
            raise SystemExit(f"geometry.{key} must be positive")
    if geometry["grip_radius_m"] <= geometry["shaft_radius_m"]:
        raise SystemExit("grip radius must be larger than the shaft radius")
    if geometry["blade_width_m"] > geometry["blade_length_m"] * 0.8:
        raise SystemExit("blade is too wide for its length")
    materials = spec.get("materials")
    if not isinstance(materials, list) or len(materials) != 2 or len(set(materials)) != 2:
        raise SystemExit("continent weapon must declare exactly two materials")
    if not REQUIRED_PALETTE <= set(spec["palette"]):
        raise SystemExit("weapon palette is missing required colours")
    lod = spec.get("lod", {})
    if not isinstance(lod, dict) or not 0.1 <= lod.get("decimate_ratio", 0) < 0.94:
        raise SystemExit("lod.decimate_ratio must stay between 0.1 and 0.94")
    for key in ("triangles", "materials", "bytes", "texture_max_px", "lod1_max_ratio"):
        if spec.get("budget", {}).get(key, 0) <= 0:
            raise SystemExit(f"budget.{key} must be positive")
    return style


class WeaponBuilder:
    def __init__(self, spec):
        self.spec = spec
        self.builder = kit.MeshBuilder(spec["palette"])
        self.materials = spec["materials"]

    def add(self, vertices, faces, material, color, smooth=False, context="part"):
        self.builder.add(vertices, faces, self.materials[material], color, {"root": 1.0},
                         smooth=smooth, context=context)

    def loft(self, material, color, rings, sides=8, phase=0.0, smooth=True, context="loft"):
        vertices, faces = kit.loft_geometry(rings, sides, phase, smooth=smooth)
        self.add(vertices, faces, material, color, smooth=smooth, context=context)

    def taper(self, material, color, points, radii, sides=8, smooth=True, context="taper"):
        vertices, faces = kit.taper_geometry(points, radii, sides)
        self.add(vertices, faces, material, color, smooth=smooth, context=context)

    def octa(self, material, color, center, width, height, depth, context="gem"):
        vertices, faces = kit.octahedron_geometry(center, width, height, depth)
        self.add(vertices, faces, material, color, context=context)

    def box(self, material, color, center, size, turn=0.0, context="box"):
        self.add(kit.box_vertices(center, size, turn), kit.BOX_FACES, material, color, context=context)

    def strip(self, material, color, stations, context="blade"):
        """Diamond cross-section blade strip. stations: (z, y_center, half_width, half_thick)."""
        vertices = []
        for z, yc, hw, ht in stations:
            vertices += [(-ht, yc - hw, z), (ht, yc - hw, z), (ht, yc + hw, z), (-ht, yc + hw, z)]
        faces = []
        for index in range(len(stations) - 1):
            a, b = index * 4, (index + 1) * 4
            for side in range(4):
                nxt = (side + 1) % 4
                faces.append((a + side, a + nxt, b + nxt, b + side))
        faces.append((3, 2, 1, 0))
        top = (len(stations) - 1) * 4
        faces.append((top, top + 1, top + 2, top + 3))
        self.add(vertices, faces, material, color, smooth=False, context=context)

    def prism_yz(self, material, color, contour, x_center, thickness, context="head"):
        half = thickness * 0.5
        front = len(contour)
        vertices = [(x_center - half, y, z) for y, z in contour]
        vertices += [(x_center + half, y, z) for y, z in contour]
        faces = [tuple(range(front)), tuple(reversed(range(front, 2 * front)))]
        for index in range(front):
            nxt = (index + 1) % front
            faces.append((index, nxt, nxt + front, index + front))
        self.add(vertices, faces, material, color, context=context)


def add_grip(w, geometry):
    below = geometry["shaft_below_grip_m"]
    above = geometry["shaft_above_grip_m"]
    sr = geometry["shaft_radius_m"]
    gr = geometry["grip_radius_m"]
    # Grip wrap and metal collars centred on the grip origin.
    w.taper(1, "leather", [(0, 0, -0.15), (0, 0, 0.0), (0, 0, 0.15)], [gr * 0.97, gr, gr * 0.97], 8,
            context="grip wrap")
    for z in (-0.165, 0.165):
        w.loft(0, "trim", [(0, 0, z - 0.025, gr * 1.06, gr * 1.06), (0, 0, z + 0.025, gr * 1.06, gr * 1.06)],
               sides=8, smooth=False, context="grip collar")
    w.octa(0, "trim", (0, 0, -0.225), gr * 1.35, 0.075, gr * 1.35, context="pommel")
    w.octa(1, "glow", (0, 0, -0.225), gr * 0.70, 0.045, gr * 0.70, context="pommel gem")
    butt_z = -max(below, 0.58)
    w.taper(0, "armor_dark", [(0, 0, -0.24), (0, 0, butt_z * 0.72), (0, 0, butt_z)],
            [sr * 0.98, sr * 0.82, sr * 0.66], 8, smooth=True, context="butt shaft")
    w.octa(0, "trim", (0, 0, butt_z - 0.02), sr * 1.25, 0.075, sr * 1.25, context="butt cap")
    w.octa(1, "glow", (0, 0, butt_z - 0.02), sr * 0.55, 0.04, sr * 0.55, context="butt gem")
    return below, above, sr, gr


def build_greatsword(w, geometry, style):
    below, above, sr, gr = add_grip(w, geometry)
    blade_len = geometry["blade_length_m"]
    blade_w = geometry["blade_width_m"]
    guard_z = above if above < 0.35 else 0.28
    w.taper(0, "armor_dark", [(0, 0, 0.15), (0, 0, guard_z - 0.04)], [sr * 1.05, sr * 1.15], 8, context="ricasso")
    w.box(0, "trim", (0, 0, guard_z), (blade_w * 2.25, 0.055, 0.060), context="crossguard")
    for sign in (-1.0, 1.0):
        w.octa(0, "trim", (sign * blade_w * 1.12, 0, guard_z), 0.055, 0.085, 0.060, context="guard quillon")
        w.octa(1, "glow", (sign * blade_w * 1.12, 0.01, guard_z), 0.028, 0.050, 0.036, context="quillon gem")
    stations = []
    for index in range(7):
        t = index / 6.0
        z = guard_z + 0.045 + blade_len * t
        if t < 0.72:
            hw = blade_w * (0.50 + 0.08 * math.sin(t * math.pi) - 0.16 * t)
        else:
            taper = (1.0 - t) / 0.28
            hw = blade_w * (0.34 - 0.07 * 0.72) * max(0.04, taper)
        ht = 0.028 * (1.0 - 0.72 * t)
        stations.append((z, 0.0, hw, ht))
    color = lambda v: "blade_light" if abs(v.x) > 0.004 and abs(v.y) > blade_w * 0.30 else "blade"
    w.strip(0, "blade", stations, context="greatsword blade")
    # Glow fuller and guard gem.
    w.box(1, "glow", (0, 0, guard_z + 0.045 + blade_len * 0.34), (0.020, 0.026, blade_len * 0.46), context="fuller")
    w.octa(1, "glow", (0, 0, guard_z), 0.040, 0.050, 0.052, context="guard gem")
    return guard_z + 0.045 + blade_len + 0.04


def build_sabre(w, geometry, style):
    below, above, sr, gr = add_grip(w, geometry)
    blade_len = geometry["blade_length_m"]
    blade_w = geometry["blade_width_m"]
    curve = geometry.get("curve_m", 0.22)
    guard_z = max(0.20, min(above * 0.5, 0.30))
    w.box(0, "trim", (0, 0, guard_z), (0.075, blade_w * 1.9, 0.055), context="sabre guard")
    w.octa(1, "glow", (0, 0.045, guard_z), 0.036, 0.048, 0.038, context="sabre guard gem")
    stations = []
    for index in range(8):
        t = index / 7.0
        z = guard_z + 0.035 + blade_len * t
        yc = curve * (t ** 1.7) * (1.0 if style == "sabre" else 0.5)
        hw = blade_w * (0.46 + 0.12 * math.sin(t * math.pi) - 0.22 * t ** 2.4) * (1.0 if t < 0.86 else max(0.06, (1.0 - t) / 0.14))
        ht = 0.024 * (1.0 - 0.55 * t)
        stations.append((z, yc, max(0.004, hw), ht))
    w.strip(0, "blade", stations, context="curved blade")
    w.taper(1, "glow", [(0, curve * 0.10 + 0.006, guard_z + blade_len * 0.16),
                        (0, curve * 0.45 + 0.006, guard_z + blade_len * 0.50),
                        (0, curve * 0.86 + 0.005, guard_z + blade_len * 0.76)],
            [0.011, 0.013, 0.006], 4, smooth=True, context="sabre fuller")
    return guard_z + 0.035 + blade_len + curve + 0.04


def build_waraxe(w, geometry, style):
    below, above, sr, gr = add_grip(w, geometry)
    blade_len = geometry["blade_length_m"]
    blade_w = geometry["blade_width_m"]
    top = max(above + 0.12, 0.95)
    w.taper(0, "armor_dark", [(0, 0, -below), (0, 0, -below * 0.4), (0, 0, top)],
            [sr * 1.05, sr, sr * 0.82], 8, smooth=True, context="axe haft")
    head_z = guard = top - blade_len * 0.45
    hw = blade_w * 0.90
    sh = blade_len * 0.48
    contour = [
        (0.035, head_z - sh * 0.72), (hw * 0.42, head_z - sh * 0.62),
        (hw * 0.90, head_z - sh * 0.32), (hw * 1.05, head_z + sh * 0.04),
        (hw * 0.92, head_z + sh * 0.52), (hw * 0.50, head_z + sh * 0.84),
        (0.040, head_z + sh * 0.96), (hw * 0.28, head_z + sh * 0.38),
        (hw * 0.34, head_z - sh * 0.18), (hw * 0.20, head_z - sh * 0.48),
    ]
    w.prism_yz(0, "blade", contour, 0.0, 0.050, context="axe crescent")
    w.prism_yz(0, "blade_light", [(hw * 0.86, head_z - sh * 0.20), (hw * 1.07, head_z + sh * 0.02),
                                  (hw * 0.90, head_z + sh * 0.48), (hw * 0.76, head_z + sh * 0.28),
                                  (hw * 0.82, head_z + sh * 0.02), (hw * 0.70, head_z - sh * 0.28)],
              0.032, 0.012, context="axe edge sheen")
    w.box(0, "trim", (0, 0, head_z), (0.085, 0.13, sh * 1.05), context="axe socket")
    w.octa(1, "glow", (0, 0.085, head_z), 0.045, 0.055, 0.040, context="axe socket gem")
    w.octa(0, "armor", (0, 0, top + 0.06), sr * 1.7, 0.12, sr * 1.7, context="axe top spike")
    w.octa(0, "armor_dark", (0, -0.11, head_z + 0.02), 0.045, 0.10, 0.145, context="axe back spike")
    return top + 0.14


def build_scythe(w, geometry, style):
    below, above, sr, gr = add_grip(w, geometry)
    blade_len = geometry["blade_length_m"]
    blade_w = geometry["blade_width_m"]
    top = max(above + 0.35, 1.05)
    w.taper(0, "wood", [(0, 0, -below), (0, 0.015, -below * 0.3), (0, 0.03, top * 0.55),
                        (0, 0.0, top + 0.10)],
            [sr * 1.05, sr, sr * 0.92, sr * 0.78], 8, smooth=True, context="scythe haft")
    for index in range(3):
        z = 0.38 + index * 0.26
        w.loft(0, "trim", [(0, 0.02 + 0.012 * index, z, sr * 1.20, sr * 1.20),
                           (0, 0.02 + 0.012 * index, z + 0.045, sr * 1.20, sr * 1.20)],
               sides=8, smooth=False, context="haft band")
    # Sweeping crescent blade extruded in the y-z plane.
    length = blade_len
    width = blade_w
    contour = [
        (0.025, top + 0.09), (length * 0.36, top + 0.14), (length * 0.76, top + 0.04),
        (length, top - 0.20), (length * 0.90, top - 0.44),
        (length * 0.72, top - 0.20), (length * 0.42, top - 0.02), (0.030, top - 0.01),
    ]
    w.prism_yz(0, "blade", contour, 0.0, width * 0.18, context="scythe blade")
    w.taper(0, "blade_light", [(0, length * 0.30, top + 0.125), (0, length * 0.66, top + 0.055),
                               (0, length * 0.97, top - 0.16)],
            [0.012, 0.010, 0.004], 4, smooth=True, context="scythe edge")
    w.octa(1, "glow", (0, 0.02, top + 0.08), 0.055, 0.070, 0.050, context="scythe soul gem")
    for sign in (-1.0, 1.0):
        w.octa(0, "trim", (sign * 0.055, 0.01, top + 0.10), 0.030, 0.085, 0.030, context="scythe horn")
    return top + 0.18


def build_maul(w, geometry, style):
    below, above, sr, gr = add_grip(w, geometry)
    blade_len = geometry["blade_length_m"]
    blade_w = geometry["blade_width_m"]
    top = max(above + 0.20, 0.95)
    w.taper(0, "wood", [(0, 0, -below), (0, 0, -below * 0.4), (0, 0, top + 0.10)],
            [sr * 1.05, sr, sr * 0.86], 8, smooth=True, context="maul haft")
    head_len = max(blade_len * 0.55, 0.34)
    head_w = blade_w * 1.25
    w.loft(0, "armor", [
        (0, 0, top - head_len * 0.50, head_w * 0.52, head_w * 0.58),
        (0, 0, top - head_len * 0.30, head_w * 0.66, head_w * 0.72),
        (0, 0, top + head_len * 0.30, head_w * 0.66, head_w * 0.72),
        (0, 0, top + head_len * 0.50, head_w * 0.52, head_w * 0.58),
    ], sides=8, phase=math.pi / 8, smooth=False, context="maul head")
    for z in (top - head_len * 0.38, top, top + head_len * 0.38):
        w.loft(0, "trim", [(0, 0, z - 0.028, head_w * 0.70, head_w * 0.76),
                           (0, 0, z + 0.028, head_w * 0.70, head_w * 0.76)],
               sides=8, phase=math.pi / 8, smooth=False, context="maul band")
    for sign in (-1.0, 1.0):
        w.box(0, "armor_dark", (0, sign * head_w * 0.72, top), (head_w * 0.98, 0.075, head_len * 0.82), context="maul face")
        w.octa(1, "glow", (0, sign * head_w * 0.80, top), 0.045, 0.060, 0.045, context="maul core")
    w.octa(0, "trim", (0, 0, top + head_len * 0.50 + 0.07), sr * 1.5, 0.11, sr * 1.5, context="maul finial")
    return top + head_len * 0.50 + 0.14


def build_staff(w, geometry, style):
    below, above, sr, gr = add_grip(w, geometry)
    blade_len = geometry["blade_length_m"]
    blade_w = geometry["blade_width_m"]
    top = max(above + 0.25, 0.92)
    w.taper(0, "wood", [(0, 0, -below), (0, 0, -below * 0.3), (0, 0, top)],
            [sr * 1.05, sr, sr * 0.82], 8, smooth=True, context="staff shaft")
    for z in (0.42, 0.72):
        w.loft(0, "trim", [(0, 0, z, sr * 1.25, sr * 1.25), (0, 0, z + 0.05, sr * 1.25, sr * 1.25)],
               sides=8, smooth=False, context="staff band")
    w.octa(0, "trim", (0, 0, top + 0.03), sr * 1.8, 0.13, sr * 1.8, context="staff socket")
    orb_z = top + 0.22
    rings = []
    for index in range(6):
        angle = -math.pi * 0.5 + math.pi * index / 5
        scale = max(0.08, math.cos(angle))
        rings.append((0, 0, orb_z + 0.14 * math.sin(angle), blade_w * 0.55 * scale, blade_w * 0.55 * scale))
    w.loft(1, "glow", rings, sides=8, smooth=True, context="staff orb")
    for sign in (-1.0, 1.0):
        w.taper(0, "trim", [(sign * 0.05, 0, top + 0.05), (sign * blade_w * 0.62, 0, orb_z + 0.02),
                            (sign * blade_w * 0.40, 0, orb_z + 0.22)],
                [0.026, 0.024, 0.004], 5, smooth=True, context="staff prong")
    w.taper(0, "trim", [(0, -0.05, top + 0.05), (0, -blade_w * 0.55, orb_z - 0.03),
                        (0, -blade_w * 0.36, orb_z + 0.18)],
            [0.026, 0.022, 0.004], 5, smooth=True, context="staff back prong")
    w.taper(1, "glow", [(0, 0, -0.24), (0, 0, -below * 0.75)], [0.010, 0.014], 5, context="staff butt inlay")
    return orb_z + 0.22


def build_glaive(w, geometry, style):
    below, above, sr, gr = add_grip(w, geometry)
    blade_len = geometry["blade_length_m"]
    blade_w = geometry["blade_width_m"]
    curve = geometry.get("curve_m", 0.16)
    top = max(above + 0.10, 0.82)
    w.taper(0, "wood", [(0, 0, -below), (0, 0, -below * 0.35), (0, 0, top)],
            [sr * 1.05, sr, sr * 0.85], 8, smooth=True, context="glaive haft")
    w.loft(0, "trim", [(0, 0, top - 0.10, sr * 1.25, sr * 1.25), (0, 0, top - 0.05, sr * 1.25, sr * 1.25),
                       (0, 0, top + 0.02, sr * 0.85, sr * 0.85)], sides=8, smooth=False, context="glaive socket")
    w.octa(1, "glow", (0, 0.055, top - 0.06), 0.040, 0.050, 0.045, context="glaive gem")
    stations = []
    for index in range(8):
        t = index / 7.0
        z = top + 0.04 + blade_len * t
        yc = curve * (t ** 1.8)
        hw = blade_w * (0.42 + 0.16 * math.sin(t * math.pi) - 0.22 * t ** 2.2) * (1.0 if t < 0.84 else max(0.05, (1.0 - t) / 0.16))
        ht = 0.026 * (1.0 - 0.65 * t)
        stations.append((z, yc, max(0.004, hw), ht))
    w.strip(0, "blade", stations, context="glaive blade")
    w.taper(1, "glow", [(0, curve * 0.06 + 0.006, top + 0.14), (0, curve * 0.45 + 0.006, top + 0.14 + blade_len * 0.45),
                        (0, curve * 0.86 + 0.005, top + 0.14 + blade_len * 0.76)],
            [0.011, 0.013, 0.005], 4, smooth=True, context="glaive fuller")
    w.octa(0, "armor_dark", (0, -0.08, top - 0.02), 0.035, 0.085, 0.115, context="glaive hook")
    return top + 0.04 + blade_len + curve + 0.05


BUILDERS = {
    "greatsword": build_greatsword,
    "sabre": build_sabre,
    "waraxe": build_waraxe,
    "scythe": build_scythe,
    "maul": build_maul,
    "staff": build_staff,
    "glaive": build_glaive,
}


def main():
    spec, spec_sha256, glb_path, manifest_path, textures_dir = kit.prepare_cli("continent_weapon")
    style = validate_spec(spec)
    geometry = spec["geometry"]
    materials, texture_records = kit.load_material_textures(spec, textures_dir)
    if set(materials) != set(spec["materials"]):
        raise SystemExit(f"weapon materials must match {sorted(spec['materials'])}")
    for record in texture_records:
        if max(record["width"], record["height"]) > spec["budget"]["texture_max_px"]:
            raise SystemExit(f"{record['name']}: texture exceeds budget texture_max_px")

    slug = Path(spec["_source_rel"]).stem
    mesh_name = "SM_" + "".join(part.capitalize() for part in slug.split("_"))
    kit.fresh_scene()
    builder = WeaponBuilder(spec)
    tip_z = BUILDERS[style](builder, geometry, style)
    obj = kit.build_mesh_object(builder.builder, mesh_name, mesh_name, materials)
    lod1 = kit.duplicate_lod_object(obj, f"{mesh_name}_LOD1", spec["lod"]["decimate_ratio"])
    bpy.context.view_layer.update()
    extents = kit.blender_extents(obj)
    if not extents["z"][0] < -0.5 or extents["z"][1] < 0.8:
        raise ValueError("weapon must extend both below -0.5 m and above 0.8 m")
    near_grip = [v for v in builder.builder.vertices if abs(v[2]) <= 0.035]
    if not near_grip:
        raise ValueError("weapon has no geometry at the grip origin")
    radii = [math.hypot(v[0], v[1]) for v in near_grip]
    if min(radii) < 0.004 or max(radii) > geometry["grip_radius_m"] * 1.45:
        raise ValueError(f"grip origin is not centred on the shaft: radii {min(radii):.4f}..{max(radii):.4f}")

    metrics = kit.validate_mesh(obj, spec["budget"], weight_records=builder.builder.weights)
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
                         "production/generators/continent_weapon.py", metrics, bounds,
                         spec["budget"], export, textures=texture_records, lods=lods)


if __name__ == "__main__":
    main()
