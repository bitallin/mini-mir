"""Render original 3D consumable icons for the HUD consumable belt.

Run headless:
  blender -b --factory-startup --python production/art/consumables/render_icons.py -- \
      --out apps/client/combat/icons/consumables --items all --samples 192 --size 256

Every mesh, material and emblem is built procedurally in this file; no external
models, textures or fonts are used. Lighting is the approved warm "ember" set
(forge key light plus ember rim light) that matches the Embermoon HUD.
"""

import argparse
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ITEMS = ["health_potion", "greater_potion", "return_scroll", "random_scroll",
         "fallback_travel", "fallback_potion", "fallback_consumable"]


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--items", default="all")
    parser.add_argument("--size", type=int, default=320)
    parser.add_argument("--samples", type=int, default=96)
    return parser.parse_args(argv)


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "GPU"
    scene.cycles.samples = 96
    scene.cycles.use_denoising = True
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.adaptive_threshold = 0.02
    scene.cycles.max_bounces = 8
    scene.cycles.transmission_bounces = 8
    scene.cycles.glossy_bounces = 6
    scene.cycles.transparent_max_bounces = 8
    scene.cycles.seed = 7
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.0
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for kind in ("OPTIX", "CUDA"):
        try:
            prefs.compute_device_type = kind
            prefs.get_devices()
            if any(d.type == kind for d in prefs.devices):
                for device in prefs.devices:
                    device.use = device.type == kind
                break
        except Exception:
            continue
    return scene


# ---------------------------------------------------------------------------
# Materials


def principled(name, base, *, metal=0.0, rough=0.5, emit=None, emit_strength=0.0,
               transmission=0.0, ior=1.45, coat=0.0, alpha=1.0, noise_bump=0.0, noise_scale=18.0,
               color_variation=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*base, 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["IOR"].default_value = ior
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat
    if transmission > 0.0:
        bsdf.inputs["Transmission Weight"].default_value = transmission
    if emit is not None:
        bsdf.inputs["Emission Color"].default_value = (*emit, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit_strength
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
    if noise_bump > 0.0 or color_variation > 0.0:
        tex = nodes.new("ShaderNodeTexNoise")
        tex.inputs["Scale"].default_value = noise_scale
        tex.inputs["Detail"].default_value = 5.0
        tex.inputs["Roughness"].default_value = 0.62
        if noise_bump > 0.0:
            bump = nodes.new("ShaderNodeBump")
            bump.inputs["Strength"].default_value = noise_bump
            bump.inputs["Distance"].default_value = 0.04
            links.new(tex.outputs["Fac"], bump.inputs["Height"])
            links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
        if color_variation > 0.0:
            ramp = nodes.new("ShaderNodeValToRGB")
            dark = tuple(max(0.0, c * (1.0 - color_variation)) for c in base)
            light = tuple(min(1.0, c * (1.0 + color_variation * 0.55) + 0.015) for c in base)
            ramp.color_ramp.elements[0].position = 0.32
            ramp.color_ramp.elements[0].color = (*dark, 1.0)
            ramp.color_ramp.elements[1].position = 0.72
            ramp.color_ramp.elements[1].color = (*light, 1.0)
            links.new(tex.outputs["Fac"], ramp.inputs["Fac"])
            links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def make_materials():
    return {
        "glass": principled("glass", (0.32, 0.40, 0.48), rough=0.012, transmission=0.93, ior=1.47, coat=0.5),
        "glass_dark": principled("glass_dark", (0.30, 0.24, 0.34), rough=0.02, transmission=0.9, ior=1.5, coat=0.5),
        "liquid_red": principled("liquid_red", (0.58, 0.02, 0.02), rough=0.14, emit=(1.0, 0.07, 0.025),
                                 emit_strength=1.15, coat=0.7),
        "liquid_gold": principled("liquid_gold", (0.86, 0.42, 0.03), rough=0.12, emit=(1.0, 0.5, 0.06),
                                  emit_strength=1.25, coat=0.7),
        "liquid_teal": principled("liquid_teal", (0.02, 0.42, 0.36), rough=0.12, emit=(0.08, 0.85, 0.7),
                                  emit_strength=1.1, coat=0.7),
        "bubble": principled("bubble", (0.9, 0.8, 0.6), rough=0.1, emit=(1.0, 0.5, 0.25), emit_strength=0.6),
        "parchment": principled("parchment", (0.74, 0.58, 0.34), rough=0.86, noise_bump=0.28, noise_scale=16.0,
                                color_variation=0.22),
        "parchment_roll": principled("parchment_roll", (0.52, 0.38, 0.2), rough=0.9, noise_bump=0.3, noise_scale=22.0,
                                     color_variation=0.18),
        "parchment_dark": principled("parchment_dark", (0.23, 0.16, 0.27), rough=0.84, noise_bump=0.3,
                                     noise_scale=16.0, color_variation=0.3),
        "parchment_dark_roll": principled("parchment_dark_roll", (0.12, 0.08, 0.16), rough=0.88, noise_bump=0.3,
                                          noise_scale=22.0, color_variation=0.25),
        "leather": principled("leather", (0.16, 0.085, 0.045), rough=0.6, noise_bump=0.2, noise_scale=26.0, coat=0.2),
        "leather_purple": principled("leather_purple", (0.11, 0.06, 0.17), rough=0.58, noise_bump=0.2,
                                     noise_scale=26.0, coat=0.2),
        "brass": principled("brass", (0.86, 0.56, 0.2), metal=1.0, rough=0.24, noise_bump=0.06, noise_scale=40.0),
        "brass_dark": principled("brass_dark", (0.42, 0.26, 0.1), metal=1.0, rough=0.34, noise_bump=0.12,
                                 noise_scale=38.0),
        "iron": principled("iron", (0.14, 0.15, 0.19), metal=0.9, rough=0.4, noise_bump=0.14, noise_scale=34.0),
        "cork": principled("cork", (0.44, 0.25, 0.1), rough=0.9, noise_bump=0.4, noise_scale=45.0,
                           color_variation=0.25),
        "wax_red": principled("wax_red", (0.52, 0.04, 0.03), rough=0.36, coat=0.4, noise_bump=0.08, noise_scale=30.0),
        "rune_teal": principled("rune_teal", (0.02, 0.28, 0.25), emit=(0.10, 0.95, 0.80), emit_strength=1.05),
        "rune_violet": principled("rune_violet", (0.18, 0.06, 0.36), emit=(0.62, 0.32, 1.0), emit_strength=1.15),
        "rune_gold": principled("rune_gold", (0.42, 0.25, 0.04), emit=(1.0, 0.62, 0.18), emit_strength=0.66),
        "rune_ember": principled("rune_ember", (0.4, 0.1, 0.02), emit=(1.0, 0.34, 0.08), emit_strength=1.15),
        "stone": principled("stone", (0.09, 0.115, 0.16), rough=0.5, metal=0.45, noise_bump=0.42, noise_scale=9.0,
                            color_variation=0.4, coat=0.25),
        "stone_light": principled("stone_light", (0.18, 0.24, 0.32), rough=0.42, metal=0.35, noise_bump=0.32,
                                  noise_scale=11.0, color_variation=0.35, coat=0.3),
        "ink": principled("ink", (0.05, 0.045, 0.06), rough=0.8),
    }


# ---------------------------------------------------------------------------
# Geometry helpers


def link_object(obj, mat=None, collection=None):
    target = collection or bpy.context.scene.collection
    if obj.name not in target.objects:
        target.objects.link(obj)
    if mat is not None and hasattr(obj.data, "materials"):
        obj.data.materials.append(mat)
    return obj


def shade_smooth(obj):
    for poly in obj.data.polygons:
        poly.use_smooth = True
    return obj


def add_sphere(loc, radius, mat, scale=(1, 1, 1), segments=48, rings=24, name="sphere"):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, radius=radius, location=loc)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    shade_smooth(obj)
    return link_object(obj, mat)


def add_cylinder(loc, radius, depth, mat, rotation=(0, 0, 0), vertices=48, bevel=0.0, name="cyl", scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=depth, location=loc,
                                        rotation=rotation)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    if bevel > 0.0:
        modifier = obj.modifiers.new("bevel", "BEVEL")
        modifier.width = bevel
        modifier.segments = 3
        modifier.limit_method = "ANGLE"
    shade_smooth(obj)
    return link_object(obj, mat)


def add_torus(loc, major, minor, mat, rotation=(0, 0, 0), major_segments=64, minor_segments=16, name="torus",
              scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor, major_segments=major_segments,
                                     minor_segments=minor_segments, location=loc, rotation=rotation)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    shade_smooth(obj)
    return link_object(obj, mat)


def add_tube(points, radius, mat, cyclic=False, name="tube", resolution=10):
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = radius
    curve.bevel_resolution = 4
    curve.use_fill_caps = True
    curve.resolution_u = resolution
    spline = curve.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for index, point in enumerate(points):
        spline.points[index].co = (point[0], point[1], point[2], 1.0)
    spline.use_cyclic_u = cyclic
    obj = bpy.data.objects.new(name, curve)
    return link_object(obj, mat)


def add_lathe(profile, mat, segments=64, name="lathe", location=(0, 0, 0), smooth=True):
    """Spin an (r, z) profile around Z. Profile runs bottom to top."""
    verts = []
    faces = []
    rings = len(profile)
    for index, (radius, z) in enumerate(profile):
        for step in range(segments):
            angle = math.tau * step / segments
            verts.append((math.cos(angle) * radius, math.sin(angle) * radius, z))
    for ring in range(rings - 1):
        for step in range(segments):
            a = ring * segments + step
            b = ring * segments + (step + 1) % segments
            c = (ring + 1) * segments + (step + 1) % segments
            d = (ring + 1) * segments + step
            faces.append((a, b, c, d))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = location
    if smooth:
        shade_smooth(obj)
    return link_object(obj, mat)


def arc_points(center, radius, start_deg, end_deg, steps=36, plane="XZ"):
    points = []
    for index in range(steps + 1):
        angle = math.radians(start_deg + (end_deg - start_deg) * index / steps)
        u, v = math.cos(angle) * radius, math.sin(angle) * radius
        if plane == "XZ":
            points.append((center[0] + u, center[1], center[2] + v))
        else:
            points.append((center[0] + u, center[1] + v, center[2]))
    return points


def crescent_polygon(radius_outer, radius_inner, offset, steps=40):
    """Return 2D points of a crescent: big disc minus a shifted smaller disc."""
    # Intersection of circles: outer at origin, inner at (offset, 0)
    d = offset
    a = (radius_outer ** 2 - radius_inner ** 2 + d ** 2) / (2 * d)
    h = math.sqrt(max(0.0, radius_outer ** 2 - a ** 2))
    theta = math.atan2(h, a)
    phi = math.atan2(h, a - d)
    points = []
    # Outer arc from theta around the far side (through +PI) back to -theta... use the long arc facing -X
    outer_start = theta
    outer_end = math.tau - theta
    for index in range(steps + 1):
        angle = outer_start + (outer_end - outer_start) * index / steps
        points.append((math.cos(angle) * radius_outer, math.sin(angle) * radius_outer))
    # Inner arc on the shifted circle from its lower intersection back to upper intersection, going the short way (through -X)
    inner_start = math.atan2(-h, a - d)
    inner_end = math.atan2(h, a - d) - math.tau
    for index in range(steps + 1):
        angle = inner_start + (inner_end - inner_start) * index / steps
        x, y = math.cos(angle) * radius_inner, math.sin(angle) * radius_inner
        points.append((x + d, y))
    return points


def add_flat_shape(points, mat, location, thickness=0.03, rotation=(0, 0, 0), name="emblem", bevel=0.008):
    """Extrude a 2D polygon in the local XZ plane with thickness along Y."""
    half = thickness * 0.5
    count = len(points)
    verts = [(x, -half, z) for x, z in points] + [(x, half, z) for x, z in points]
    faces = []
    faces.append(tuple(range(count - 1, -1, -1)))
    faces.append(tuple(range(count, count * 2)))
    for index in range(count):
        a = index
        b = (index + 1) % count
        faces.append((a, b, b + count, a + count))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = location
    obj.rotation_euler = rotation
    if bevel > 0.0:
        modifier = obj.modifiers.new("bevel", "BEVEL")
        modifier.width = bevel
        modifier.segments = 3
        modifier.limit_method = "ANGLE"
    return link_object(obj, mat)


def add_cube(loc, scale, mat, rotation=(0, 0, 0), bevel=0.03, name="cube"):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rotation)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    if bevel > 0.0:
        modifier = obj.modifiers.new("bevel", "BEVEL")
        modifier.width = bevel
        modifier.segments = 4
        modifier.limit_method = "ANGLE"
    return link_object(obj, mat)


def parent_all(objects, rotation=(0, 0, 0), location=(0, 0, 0)):
    empty = bpy.data.objects.new("pivot", None)
    bpy.context.scene.collection.objects.link(empty)
    for obj in objects:
        obj.parent = empty
    empty.rotation_euler = rotation
    empty.location = location
    return empty


def track_scene_objects():
    return [o for o in bpy.context.scene.objects if o.type in {"MESH", "CURVE", "EMPTY"}]


# ---------------------------------------------------------------------------
# Item models. Each builder creates geometry around the origin; the camera and
# lights frame everything uniformly.


def add_sheet(width, height, curve, mat, nx=26, nz=30, thickness=0.04, wobble=0.0, name="sheet"):
    """A gently curved parchment sheet facing -Y, with thickness and torn edges."""
    verts = []
    faces = []
    for iz in range(nz + 1):
        v = iz / nz
        z = (v - 0.5) * height
        for ix in range(nx + 1):
            u = ix / nx
            taper = 1.0
            if wobble > 0.0:
                taper = 1.0 - wobble * (abs(math.sin(v * 11.0 + 0.7)) * 0.6 + abs(math.sin(v * 23.0)) * 0.4)
            x = (u - 0.5) * width * taper
            y = curve(x, z) + (math.sin(v * 19.0 + u * 7.0) * wobble * 0.05 if wobble > 0.0 else 0.0)
            verts.append((x, y, z))
    for iz in range(nz):
        for ix in range(nx):
            a = iz * (nx + 1) + ix
            b = a + 1
            c = a + nx + 2
            d = a + nx + 1
            faces.append((a, b, c, d))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    solid = obj.modifiers.new("solid", "SOLIDIFY")
    solid.thickness = thickness
    solid.offset = 0.0
    bevel = obj.modifiers.new("bevel", "BEVEL")
    bevel.width = 0.012
    bevel.segments = 2
    bevel.limit_method = "ANGLE"
    bevel.angle_limit = math.radians(55)
    return link_object(obj, mat)


def add_faceted_ring(radius, z, height, mat, segments=6, name="facet_ring"):
    profile = [
        (radius, z - height * 0.5), (radius + 0.03, z - height * 0.3),
        (radius + 0.03, z + height * 0.3), (radius, z + height * 0.5),
    ]
    return add_lathe(profile, mat, segments=segments, name=name, smooth=False)


def build_health_potion(mats):
    parts = []
    body_profile = [
        (0.0, -0.80), (0.20, -0.80), (0.42, -0.72), (0.59, -0.54), (0.67, -0.28),
        (0.65, -0.02), (0.54, 0.20), (0.36, 0.36), (0.20, 0.46), (0.145, 0.56),
        (0.14, 0.76), (0.17, 0.82), (0.215, 0.86), (0.215, 0.91), (0.15, 0.93), (0.0, 0.93),
    ]
    liquid_profile = [
        (0.0, -0.72), (0.19, -0.72), (0.39, -0.65), (0.54, -0.49), (0.605, -0.26),
        (0.585, -0.04), (0.50, 0.14), (0.34, 0.28), (0.0, 0.26),
    ]
    parts.append(add_lathe(body_profile, mats["glass"], name="flask", segments=72))
    parts.append(add_lathe(liquid_profile, mats["liquid_red"], name="liquid", segments=72))
    # Surface bubbles.
    for x, y, z, r in [(0.18, -0.36, 0.2, 0.045), (-0.3, -0.32, 0.12, 0.032), (0.36, -0.3, 0.05, 0.026)]:
        parts.append(add_sphere((x, y, z), r, mats["bubble"], name="bubble"))
    # Brass neck collar and a leather thong with a crescent charm.
    parts.append(add_torus((0, 0, 0.62), 0.165, 0.042, mats["brass"], name="collar"))
    parts.append(add_torus((0, 0, 0.74), 0.15, 0.026, mats["brass_dark"], name="collar_high"))
    # Leather thong with a glowing crescent pendant resting on the belly.
    parts.append(add_tube([(0.0, -0.17, 0.64), (0.0, -0.5, 0.5), (0.0, -0.68, 0.36)], 0.026, mats["leather"],
                          name="thong"))
    parts.append(add_flat_shape(crescent_polygon(0.165, 0.156, 0.033, 44), mats["rune_gold"],
                                (0.0, -0.705, 0.2), thickness=0.04, bevel=0.008, name="pendant"))
    parts.append(add_sphere((0.075, -0.72, 0.215), 0.032, mats["rune_ember"], name="pendant_gem"))
    # Cork and cap.
    parts.append(add_cylinder((0, 0, 1.03), 0.12, 0.24, mats["cork"], bevel=0.03, name="cork"))
    parts.append(add_torus((0, 0, 1.14), 0.1, 0.034, mats["brass"], name="cork_cap"))
    # Floating embers.
    for x, y, z, r in [(-0.66, -0.25, 0.48, 0.042), (0.62, -0.28, 0.58, 0.034), (0.72, -0.2, -0.22, 0.028),
                       (-0.74, -0.2, -0.26, 0.026), (0.4, -0.3, 0.78, 0.026)]:
        parts.append(add_sphere((x, y, z), r, mats["rune_ember"], name="ember"))
    parent_all(parts, rotation=(0, 0, math.radians(-5)))
    return parts


def build_greater_potion(mats):
    parts = []
    segments = 6
    body_profile = [
        (0.0, -0.86), (0.30, -0.86), (0.50, -0.72), (0.60, -0.42), (0.60, 0.02),
        (0.50, 0.3), (0.30, 0.52), (0.175, 0.66), (0.165, 0.88), (0.25, 0.94),
        (0.25, 1.0), (0.15, 1.02), (0.0, 1.02),
    ]
    liquid_profile = [
        (0.0, -0.78), (0.27, -0.78), (0.455, -0.65), (0.545, -0.4), (0.545, 0.0),
        (0.455, 0.26), (0.28, 0.46), (0.0, 0.44),
    ]
    parts.append(add_lathe(body_profile, mats["glass_dark"], name="flask", segments=segments, smooth=False))
    parts.append(add_lathe(liquid_profile, mats["liquid_gold"], name="liquid", segments=segments, smooth=False))
    # Angular brass cage rings that hug the faceted bottle.
    parts.append(add_faceted_ring(0.545, -0.74, 0.12, mats["brass"], segments, name="ring_base"))
    parts.append(add_faceted_ring(0.60, -0.46, 0.09, mats["brass"], segments, name="ring_low"))
    parts.append(add_faceted_ring(0.585, 0.06, 0.09, mats["brass_dark"], segments, name="ring_high"))
    parts.append(add_faceted_ring(0.25, 0.62, 0.08, mats["brass"], segments, name="ring_neck"))
    # Symmetric gold wings / crescent cradle on the front facets.
    parts.append(add_flat_shape(crescent_polygon(0.215, 0.204, 0.042, 44), mats["rune_gold"], (0.0, -0.545, 0.02),
                                thickness=0.04, bevel=0.007, name="sigil"))
    parts.append(add_sphere((0.1, -0.575, 0.03), 0.04, mats["rune_ember"], name="sigil_core"))
    for side in (-1, 1):
        wing = [(side * 0.5, -0.28, -0.1), (side * 0.66, -0.22, 0.08), (side * 0.7, -0.16, 0.34)]
        parts.append(add_tube(wing, 0.038, mats["brass"], name="wing"))
        parts.append(add_sphere((side * 0.7, -0.16, 0.38), 0.06, mats["brass"], name="wing_tip"))
    # Crowned stopper.
    parts.append(add_cylinder((0, 0, 1.1), 0.125, 0.22, mats["cork"], bevel=0.03, name="cork"))
    parts.append(add_torus((0, 0, 1.2), 0.135, 0.045, mats["brass"], name="crown"))
    parts.append(add_sphere((0, 0, 1.29), 0.095, mats["rune_gold"], name="crown_gem"))
    parts.append(add_torus((0, 0, 1.33), 0.16, 0.024, mats["brass"], rotation=(math.radians(18), 0, 0),
                           name="crown_halo"))
    for x, y, z, r in [(-0.62, -0.24, 0.62, 0.044), (0.66, -0.26, 0.5, 0.036), (0.56, -0.24, 0.86, 0.03),
                       (-0.56, -0.26, -0.62, 0.034), (-0.7, -0.2, 0.16, 0.026), (0.3, -0.3, -0.86, 0.028)]:
        parts.append(add_sphere((x, y, z), r, mats["rune_gold"], name="mote"))
    parent_all(parts, rotation=(0, 0, math.radians(5)))
    return parts


def build_scroll_parts(mats, dark):
    parts = []
    mat_sheet = mats["parchment_dark"] if dark else mats["parchment"]
    mat_roll = mats["parchment_dark_roll"] if dark else mats["parchment_roll"]
    mat_trim = mats["iron"] if dark else mats["brass"]
    mat_trim_low = mats["brass_dark"] if dark else mats["brass"]
    mat_rune = mats["rune_violet"] if dark else mats["rune_teal"]
    mat_core = mats["rune_gold"] if dark else mats["rune_gold"]
    width, height = 0.92, 1.08
    if dark:
        curve = lambda x, z: -0.10 * math.cos(math.pi * x / width * 0.82) + 0.035 * math.cos(z * 2.6)
    else:
        curve = lambda x, z: -0.12 * math.cos(math.pi * x / width * 0.8) + 0.03 * math.cos(z * 2.4 + 0.4)
    parts.append(add_sheet(width, height, curve, mat_sheet, wobble=0.035 if dark else 0.014, name="sheet"))
    roll_z = height * 0.5 + 0.01
    for side in (-1, 1):
        parts.append(add_cylinder((0, curve(0, 0) - 0.02, side * roll_z), 0.115, width * 1.1, mat_roll,
                                  rotation=(0, math.radians(90), 0), vertices=48, bevel=0.02, name="roll"))
        for end in (-1, 1):
            x = end * width * 0.55
            parts.append(add_torus((x, curve(0, 0) - 0.02, side * roll_z), 0.118, 0.028, mat_trim,
                                   rotation=(0, math.radians(90), 0), name="roll_trim"))
            parts.append(add_sphere((x + end * 0.02, curve(0, 0) - 0.02, side * roll_z), 0.085, mat_trim_low,
                                    name="roll_knob"))
    front = curve(0.0, 0.0) - 0.045
    if dark:
        # Shattered portal ring and rift star.
        for start, end in [(18, 72), (108, 162), (198, 252), (288, 342)]:
            parts.append(add_tube(arc_points((0, front - 0.01, 0.04), 0.235, start, end, 18), 0.034, mat_rune,
                                  name="ring_shard"))
        star = []
        for index in range(8):
            angle = index * math.pi / 4.0 + math.pi / 4.0
            radius = 0.185 if index % 2 == 0 else 0.05
            star.append((math.cos(angle) * radius, math.sin(angle) * radius))
        parts.append(add_flat_shape(star, mat_rune, (0, front, 0.04), thickness=0.035, bevel=0.006, name="rift"))
        parts.append(add_sphere((0, front - 0.03, 0.04), 0.055, mat_core, name="rift_core"))
        # Dark ink script and a brass rule at the foot.
        for row, z in enumerate((-0.42, -0.35)):
            parts.append(add_tube([(-0.24, front + 0.02, z), (0.22, front + 0.02, z)], 0.014, mats["rune_violet"],
                                  name="script"))
        parts.append(add_tube([(-0.3, front + 0.02, -0.49), (0.3, front + 0.02, -0.49)], 0.02, mat_trim, name="rule"))
        # Leather strap over the left roll.
        parts.append(add_tube([(-0.42, front + 0.02, 0.36), (-0.4, front - 0.02, 0.5), (-0.38, curve(0, 0) - 0.1, 0.62),
                               (-0.38, curve(0, 0) + 0.06, 0.66)], 0.045, mats["leather_purple"], name="strap"))
    else:
        parts.append(add_torus((0, front + 0.01, 0.08), 0.285, 0.03, mat_trim, rotation=(math.radians(90), 0, 0),
                               name="moon_ring"))
        parts.append(add_flat_shape(crescent_polygon(0.235, 0.224, 0.046, 48), mat_rune, (0.01, front, 0.08),
                                    thickness=0.04, bevel=0.007, name="crescent"))
        parts.append(add_sphere((0.115, front - 0.035, 0.095), 0.04, mat_core, name="moon_star"))
        for row, z in enumerate((-0.36, -0.29, -0.22)):
            x0 = -0.26 if row != 1 else -0.2
            parts.append(add_tube([(x0, front + 0.02, z), (0.22, front + 0.02, z)], 0.015, mats["ink"], name="script"))
        parts.append(add_tube([(-0.3, front + 0.02, -0.45), (0.3, front + 0.02, -0.45)], 0.018, mat_trim, name="rule"))
        # Crimson wax seal pressed with a crescent.
        parts.append(add_cylinder((0.26, front - 0.01, -0.38), 0.13, 0.06, mats["wax_red"],
                                  rotation=(math.radians(90), 0, 0), bevel=0.025, name="wax"))
        parts.append(add_flat_shape(crescent_polygon(0.078, 0.074, 0.015, 32), mats["rune_gold"],
                                    (0.26, front - 0.05, -0.38), thickness=0.03, bevel=0.004, name="wax_mark"))
    motes = [(-0.66, -0.3, 0.42, 0.036), (0.68, -0.26, 0.34, 0.044), (0.74, -0.22, -0.16, 0.026),
             (-0.72, -0.24, -0.3, 0.026), (0.56, -0.3, 0.72, 0.024)]
    for x, y, z, r in motes:
        parts.append(add_sphere((x, y, z), r, mat_rune, name="mote"))
    if dark:
        parent_all(parts, rotation=(math.radians(-4), math.radians(9), math.radians(8)))
    else:
        parent_all(parts, rotation=(math.radians(-3), math.radians(-8), math.radians(-7)))
    return parts


def build_fallback_travel(mats):
    """A rune-carved waystone stele with a glowing portal ring and floating halo."""
    parts = []
    parts.append(add_cube((0, 0, -0.08), (0.7, 0.32, 1.1), mats["stone_light"], bevel=0.1, name="stele"))
    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=0.35, depth=0.30, location=(0, 0, 0.47),
                                        rotation=(math.radians(90), 0, 0))
    arch = link_object(bpy.context.object, mats["stone_light"])
    arch.name = "arch"
    parts.append(arch)
    parts.append(add_cube((0, 0, -0.66), (0.94, 0.48, 0.16), mats["brass_dark"], bevel=0.05, name="plinth"))
    parts.append(add_cube((0, 0, -0.56), (0.76, 0.38, 0.06), mats["brass"], bevel=0.028, name="plinth_trim"))
    face_y = -0.175
    parts.append(add_tube(arc_points((0, face_y, 0.0), 0.185, 0, 360, 48), 0.032, mats["rune_teal"], cyclic=True,
                          name="portal_ring"))
    parts.append(add_flat_shape(crescent_polygon(0.135, 0.128, 0.027, 40), mats["rune_gold"],
                                (0.012, face_y - 0.012, 0.0), thickness=0.035, bevel=0.005, name="sigil"))
    parts.append(add_sphere((0.062, face_y - 0.03, 0.01), 0.03, mats["rune_ember"], name="core"))
    for z in (0.36, -0.36):
        parts.append(add_tube([(0, face_y, z), (0, face_y, z + (0.09 if z > 0 else -0.09))], 0.024,
                              mats["rune_teal"], name="glyph"))
        parts.append(add_tube([(-0.075, face_y, z + 0.02), (0, face_y, z + (0.08 if z > 0 else -0.08)),
                               (0.075, face_y, z + 0.02)], 0.022, mats["rune_teal"], name="glyph_wing"))
    for side in (-1, 1):
        claw = [(side * 0.39, -0.12, 0.36), (side * 0.37, -0.17, 0.2), (side * 0.39, -0.12, 0.04)]
        parts.append(add_tube(claw, 0.04, mats["brass"], name="claw"))
        parts.append(add_sphere((side * 0.39, -0.12, 0.02), 0.055, mats["brass"], name="claw_tip"))
    parts.append(add_tube(arc_points((0, 0.0, 0.9), 0.24, 198, 342, 32), 0.04, mats["rune_teal"], name="halo"))
    for x, y, z, r in [(-0.26, -0.18, 1.04, 0.034), (0.3, -0.2, 1.0, 0.03), (0.66, -0.25, -0.3, 0.034),
                       (-0.62, -0.2, -0.42, 0.03)]:
        parts.append(add_sphere((x, y, z), r, mats["rune_teal"], name="mote"))
    parent_all(parts, rotation=(math.radians(4), math.radians(-6), math.radians(-6)))
    return parts


def build_fallback_potion(mats):
    parts = []
    body_profile = [
        (0.0, -0.66), (0.2, -0.66), (0.4, -0.56), (0.52, -0.36), (0.52, -0.1),
        (0.42, 0.1), (0.24, 0.26), (0.145, 0.36), (0.14, 0.62), (0.2, 0.68), (0.2, 0.74), (0.0, 0.76),
    ]
    liquid_profile = [
        (0.0, -0.59), (0.19, -0.59), (0.36, -0.5), (0.465, -0.33), (0.465, -0.1), (0.38, 0.06), (0.0, 0.04),
    ]
    parts.append(add_lathe(body_profile, mats["glass"], name="flask", segments=64))
    parts.append(add_lathe(liquid_profile, mats["liquid_teal"], name="liquid", segments=64))
    parts.append(add_torus((0, 0, 0.44), 0.165, 0.04, mats["iron"], name="collar"))
    parts.append(add_cylinder((0, 0, 0.84), 0.12, 0.22, mats["cork"], bevel=0.03, name="cork"))
    parts.append(add_torus((0, 0, 0.78), 0.14, 0.03, mats["brass_dark"], name="collar_low"))
    parts.append(add_flat_shape(crescent_polygon(0.145, 0.137, 0.03, 40), mats["rune_teal"], (0.0, -0.545, -0.08),
                                thickness=0.035, bevel=0.007, name="pendant"))
    parts.append(add_sphere((0.066, -0.562, -0.072), 0.026, mats["rune_gold"], name="pendant_gem"))
    for x, y, z, r in [(-0.5, -0.24, 0.5, 0.038), (0.54, -0.22, 0.4, 0.03), (0.3, -0.28, -0.56, 0.03),
                       (-0.44, -0.26, -0.46, 0.026)]:
        parts.append(add_sphere((x, y, z), r, mats["rune_teal"], name="mote"))
    parent_all(parts, rotation=(0, 0, math.radians(-5)))
    return parts


def build_fallback_consumable(mats):
    """A sealed reliquary orb with a glowing core band, for future consumable kinds."""
    parts = []
    parts.append(add_sphere((0, 0, 0.0), 0.43, mats["rune_teal"], name="core_orb"))
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=0.5, location=(0, 0, 0.0))
    shell = link_object(bpy.context.object, mats["brass_dark"])
    shell.name = "shell"
    shade_smooth(shell)
    cutter = add_cube((0, 0, 0.0), (1.4, 1.4, 0.16), None, rotation=(0, 0, 0), bevel=0.0, name="cutter")
    boolean = shell.modifiers.new("slit", "BOOLEAN")
    boolean.operation = "DIFFERENCE"
    boolean.object = cutter
    boolean.solver = "EXACT"
    cutter.hide_render = True
    parts.extend([shell, cutter])
    parts.append(add_torus((0, 0, 0.0), 0.52, 0.045, mats["brass"], rotation=(math.radians(0), math.radians(0), 0),
                           name="band_top"))
    parts.append(add_torus((0, 0, 0.0), 0.5, 0.035, mats["rune_gold"], rotation=(math.radians(72), 0, 0),
                           name="orbit"))
    parts.append(add_torus((0, 0, 0.64), 0.12, 0.035, mats["brass"], rotation=(math.radians(90), 0, 0),
                           name="loop"))
    parts.append(add_cylinder((0, 0, 0.52), 0.1, 0.12, mats["brass"], bevel=0.03, name="loop_stem"))
    parts.append(add_flat_shape(crescent_polygon(0.155, 0.147, 0.032, 40), mats["rune_gold"], (0.0, -0.505, 0.0),
                                thickness=0.04, bevel=0.006, name="sigil"))
    for x, y, z, r in [(-0.66, -0.24, 0.36, 0.036), (0.68, -0.22, 0.22, 0.042), (-0.56, -0.22, -0.42, 0.03),
                       (0.52, -0.26, -0.48, 0.028), (0.56, -0.26, 0.62, 0.026)]:
        parts.append(add_sphere((x, y, z), r, mats["rune_teal"], name="mote"))
    parent_all(parts, rotation=(math.radians(0), 0, math.radians(-8)))
    return parts


BUILDERS = {
    "health_potion": build_health_potion,
    "greater_potion": build_greater_potion,
    "return_scroll": lambda mats: build_scroll_parts(mats, dark=False),
    "random_scroll": lambda mats: build_scroll_parts(mats, dark=True),
    "fallback_travel": build_fallback_travel,
    "fallback_potion": build_fallback_potion,
    "fallback_consumable": build_fallback_consumable,
}

# Per-item camera framing: (ortho scale, target z, azimuth deg, elevation deg).
FRAMING = {
    "health_potion": (2.35, 0.14, 16, 11),
    "greater_potion": (2.8, 0.2, 15, 10),
    "return_scroll": (2.4, 0.0, -8, 11),
    "random_scroll": (2.4, 0.0, 8, 11),
    "fallback_travel": (2.45, 0.14, 8, 12),
    "fallback_potion": (2.15, 0.12, 14, 11),
    "fallback_consumable": (2.3, 0.12, 12, 10),
}


def setup_camera(ortho_scale, target_z, azimuth_deg, elevation_deg):
    cam_data = bpy.data.cameras.new("Camera")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = ortho_scale
    cam = bpy.data.objects.new("Camera", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    azimuth = math.radians(azimuth_deg)
    elevation = math.radians(elevation_deg)
    distance = 8.0
    direction = Vector((math.sin(azimuth) * math.cos(elevation), -math.cos(azimuth) * math.cos(elevation),
                        math.sin(elevation)))
    target = Vector((0, 0, target_z))
    cam.location = target + direction * distance
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.camera = cam
    return cam


def add_area(name, location, target, energy, color, size):
    data = bpy.data.lights.new(name, "AREA")
    data.energy = energy
    data.color = color
    data.size = size
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = location
    obj.rotation_euler = (Vector(target) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
    return obj


def setup_lighting():
    key_color, rim_color, fill_color = (1.0, 0.82, 0.62), (1.0, 0.46, 0.18), (0.45, 0.62, 0.72)
    key_energy, rim_energy, fill_energy = 150.0, 260.0, 26.0
    world_color, world_strength = (0.07, 0.04, 0.025), 0.22
    add_area("key", (-2.6, -3.2, 3.4), (0, 0, 0.1), key_energy, key_color, 3.0)
    add_area("rim", (2.4, 2.8, 2.2), (0, 0, 0.1), rim_energy, rim_color, 2.4)
    add_area("rim_left", (-3.0, 2.0, 1.2), (0, 0, 0.1), rim_energy * 0.35, rim_color, 2.0)
    add_area("fill", (0.5, -3.0, -2.2), (0, 0, -0.1), fill_energy, fill_color, 3.0)
    world = bpy.data.worlds.new("World")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (*world_color, 1.0)
    bg.inputs["Strength"].default_value = world_strength
    bpy.context.scene.world = world


def setup_compositor(scene):
    scene.use_nodes = True
    tree = scene.node_tree
    for node in list(tree.nodes):
        tree.nodes.remove(node)
    layers = tree.nodes.new("CompositorNodeRLayers")
    glare = tree.nodes.new("CompositorNodeGlare")
    glare.glare_type = "FOG_GLOW"
    glare.quality = "HIGH"
    glare.threshold = 0.95
    glare.size = 6
    composite = tree.nodes.new("CompositorNodeComposite")
    tree.links.new(layers.outputs["Image"], glare.inputs["Image"])
    tree.links.new(glare.outputs["Image"], composite.inputs["Image"])


def render_item(item, args):
    scene = reset_scene()
    scene.cycles.samples = args.samples
    scene.render.resolution_x = args.size
    scene.render.resolution_y = args.size
    scene.render.resolution_percentage = 100
    mats = make_materials()
    BUILDERS[item](mats)
    scale, target_z, azimuth, elevation = FRAMING[item]
    setup_camera(scale, target_z, azimuth, elevation)
    setup_lighting()
    setup_compositor(scene)
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str((out_dir / f"{item}.png").resolve())
    bpy.ops.render.render(write_still=True)
    print(f"ICON_OK {item} -> {scene.render.filepath}")


def main():
    args = parse_args()
    items = ITEMS if args.items == "all" else [name.strip() for name in args.items.split(",") if name.strip()]
    for item in items:
        if item not in BUILDERS:
            raise SystemExit(f"unknown icon item: {item}")
        render_item(item, args)


if __name__ == "__main__":
    main()
