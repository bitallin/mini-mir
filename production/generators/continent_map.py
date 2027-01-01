"""Generate first-continent biome map scenes from compiled layout metadata.

Ground, paving and scatter helpers come from map_scene; landmark and prop
silhouettes come from embermoon_landmarks. Output is one joined mesh per material
in a single GLB. CLI matches map_scene.py:
  blender ... --python production/generators/continent_map.py -- <map.json> <style.json> <out.glb> <report.json>
"""

import json
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))

import embermoon_landmarks as lm
import map_scene as base

FLAT_MATERIALS = {
    "Ground", "WarnGround", "Soil", "Cloth", "Flame", "Ember",
    "Water", "Lava", "Mist", "Rune",
}


def add_reed_clump(builder, x, z, height, rng):
    for i in range(5):
        ang = i * 1.3 + rng.uniform(-0.2, 0.2)
        r = rng.uniform(0.15, 0.55)
        px, pz = x + math.cos(ang) * r, z + math.sin(ang) * r
        h = height * rng.uniform(0.65, 1.1)
        base.add_taper(builder, "Reed", [
            (px, 0.0, pz), (px + rng.uniform(-0.2, 0.2), h * 0.5, pz + rng.uniform(-0.2, 0.2)),
            (px + rng.uniform(-0.4, 0.4), h, pz + rng.uniform(-0.4, 0.4)),
        ], [0.06, 0.04, 0.015], 4)
    if rng.random() < 0.45:
        base.add_loft(builder, "Mushroom", [
            (x + rng.uniform(-0.3, 0.3), 0.0, z + rng.uniform(-0.3, 0.3), 0.09, 0.09),
            (x + rng.uniform(-0.3, 0.3), height * 0.32, z + rng.uniform(-0.3, 0.3), 0.24, 0.24),
            (x + rng.uniform(-0.3, 0.3), height * 0.4, z + rng.uniform(-0.3, 0.3), 0.04, 0.04),
        ], 7)


def add_forge_spire(builder, x, z, height, rng):
    base.add_rock(builder, x, z, height, rng)
    px = x + rng.uniform(-0.3, 0.3)
    pz = z + rng.uniform(-0.3, 0.3)
    base.add_loft(builder, "Ember", [
        (px, 0.05, pz, height * 0.12, height * 0.08),
        (px, height * 0.42, pz, height * 0.06, height * 0.05),
        (px, height * 0.62, pz, 0.02, 0.02),
    ], 4)


def add_crystal_tree(builder, x, z, height, rng):
    for i in range(3):
        ang = i * 2.1 + rng.uniform(-0.4, 0.4)
        r = 0.0 if i == 0 else 0.35
        px, pz = x + math.cos(ang) * r, z + math.sin(ang) * r
        h = height * (1.0 if i == 0 else 0.62)
        base.add_loft(builder, "CrystalDark", [
            (px, 0.0, pz, h * 0.12, h * 0.12),
            (px, h * 0.6, pz, h * 0.09, h * 0.09),
            (px + math.cos(ang) * h * 0.14, h, pz + math.sin(ang) * h * 0.14, 0.02, 0.02),
        ], 5, phase=ang)


def add_bone_cluster(builder, x, z, rng, scale=1.0):
    for i in range(4):
        ang = i * 1.5 + rng.uniform(-0.4, 0.4)
        length = rng.uniform(0.7, 1.3) * scale
        px, pz = x + rng.uniform(-0.5, 0.5) * scale, z + rng.uniform(-0.5, 0.5) * scale
        base.add_taper(builder, "Bone", [
            (px, 0.08, pz),
            (px + math.cos(ang) * length, 0.25 + rng.uniform(0, 0.4) * scale, pz + math.sin(ang) * length),
        ], [0.1 * scale, 0.04 * scale], 5)
    base.add_octahedron(builder, "Bone", (x, 0.38 * scale, z), 0.26 * scale, 0.46 * scale)
    base.add_box(builder, "BoneDark", (x, 0.18 * scale, z + 0.28 * scale), (0.22 * scale, 0.16 * scale, 0.18 * scale))


def add_arena_ring_continent(builder, arena, entry_angle=math.pi):
    cx, cz = arena["center_xz"]
    half_x, half_z = arena["size_m"][0] * 0.5, arena["size_m"][1] * 0.5
    inner, outer = 8.4, 9.3
    segments = 28
    for index in range(segments):
        a0 = math.tau * index / segments
        a1 = math.tau * (index + 1) / segments - 0.018
        mid = (a0 + a1) * 0.5
        delta = abs((mid - entry_angle + math.pi) % math.tau - math.pi)
        if delta < 0.38:
            continue
        vertices = []
        for radius in (inner, outer):
            vertices.append((cx + math.cos(a0) * radius, 0.025, cz + math.sin(a0) * radius))
            vertices.append((cx + math.cos(a1) * radius, 0.025, cz + math.sin(a1) * radius))
        builder.add("WarnGround", vertices, [(0, 1, 3, 2)])
    for dx, dz in ((-1, -1), (-1, 1), (1, -1), (1, 1)):
        px = cx + dx * (half_x - 0.4)
        pz = cz + dz * (half_z - 0.4)
        base.add_loft(builder, "Stone", [
            (px, 0, pz, 0.5, 0.5), (px, 0.6, pz, 0.4, 0.4), (px, 0.95, pz, 0.48, 0.48),
        ], 8)
        base.add_box(builder, "Brass", (px, 1.06, pz), (0.78, 0.16, 0.78), yaw=math.pi * 0.25)
        base.add_octahedron(builder, "Flame", (px, 1.3, pz), 0.22, 0.42)


def add_ruin_cluster_piece(builder, x, z, rng):
    if rng.random() < 0.55:
        h = rng.uniform(1.3, 2.7)
        base.add_loft(builder, "Stone", [
            (x, 0.0, z, 0.42, 0.42), (x, h * 0.82, z, 0.35, 0.35), (x, h, z, 0.44, 0.44),
        ], 6)
        if rng.random() < 0.5:
            base.add_box(builder, "StoneLight", (x, h + 0.16, z), (0.95, 0.24, 0.95), yaw=rng.uniform(0, 1.5))
    else:
        base.add_box(builder, "Stone", (x, 0.35, z), (rng.uniform(1.0, 1.8), 0.7, 0.4), yaw=rng.uniform(0, 3.1))


def add_biome_tree(builder, biome, x, z, height, style, rng):
    if biome == "mire":
        lm.add_mangrove(builder, x, z, height, rng)
    elif biome in ("crypt", "abyss", "forge"):
        lm.add_dead_tree(builder, x, z, height, rng, "CrystalDark" if biome == "abyss" else None)
    elif biome == "wild":
        if rng.random() < 0.35:
            lm.add_dead_tree(builder, x, z, height, rng, "Moss")
        else:
            lm.add_conifer(builder, x, z, height, style, rng)
    else:
        lm.add_conifer(builder, x, z, height, style, rng)


def add_biome_rock(builder, biome, x, z, height, rng):
    if biome == "forge":
        add_forge_spire(builder, x, z, height, rng)
    elif biome == "frost":
        lm.add_ice_spire(builder, x, z, height, rng, radius=max(0.5, height * 0.32))
    elif biome == "abyss":
        lm.add_crystal_cluster(builder, x, z, height, rng)
    elif biome == "mire":
        base.add_rock(builder, x, z, height * 0.6, rng)
        base.add_flat_polygon(builder, "Water", [
            (x + math.cos(i * math.pi / 4) * (height * 0.6 + 0.6),
             z + math.sin(i * math.pi / 4) * (height * 0.6 + 0.6)) for i in range(8)
        ], 0.04)
    else:
        base.add_rock(builder, x, z, height, rng)


def build_scene(layout, style):
    rng = random.Random(style["seed"])
    builder = base.SceneBuilder(style["palette"])
    if style["id"].startswith("scene.frostcrow_keep_"):
        import frostcrow_keep
        return frostcrow_keep.build(builder, layout, style, rng)
    if style["biome"] == "crypt":
        import watch_legion
        return watch_legion.build(builder, layout, style, rng)
    if style["biome"] == "chasm":
        import bone_chasm
        return bone_chasm.build(builder, layout, style, rng)
    if style["biome"] == "eclipse":
        import eclipse_mausoleum
        return eclipse_mausoleum.build(builder, layout, style, rng)
    if style["biome"] == "forge":
        import cinder_forge
        return cinder_forge.build(builder, layout, style, rng)
    builder.ground_colors = None
    base.add_ground(builder, layout, style)
    base.add_camp_paving(builder, layout, style)
    biome = style.get("biome", "wild")
    glow = "Rune" if biome in ("abyss", "frost") else "Flame"
    for landmark in layout["landmarks"]:
        if landmark["kind"] == "gate":
            continue
        x, z = landmark["position_xz"]
        radius = landmark["radius_m"]
        height = landmark["height_m"]
        kind = landmark["kind"]
        if kind == "shrine":
            lm.add_shrine(builder, x, z, radius, height, rng, glow)
        elif kind == "mausoleum" or kind == "crypt":
            lm.add_mausoleum(builder, x, z, radius, height, rng,
                             "Stone" if biome != "abyss" else "DeepStone", biome, glow)
        elif kind == "shipwreck":
            lm.add_shipwreck(builder, x, z, radius, height, rng)
        elif kind == "furnace":
            lm.add_furnace(builder, x, z, radius, height, rng)
        elif kind == "ice_spire":
            lm.add_ice_spire(builder, x, z, height, rng, radius=max(0.7, radius * 0.55))
        elif kind == "obelisk":
            lm.add_obelisk(builder, x, z, height, rng, "DeepStone" if biome == "abyss" else "Stone", glow)
        elif kind == "crystal":
            for i in range(3):
                a = i * math.tau / 3 + rng.uniform(-0.4, 0.4)
                lm.add_crystal_cluster(builder, x + math.cos(a) * radius * 0.45,
                                       z + math.sin(a) * radius * 0.45, height * rng.uniform(0.6, 1.0), rng)
        elif kind == "moongate":
            lm.add_moongate(builder, x, z, radius, height, rng)
        elif kind == "tree_giant":
            lm.add_great_tree(builder, x, z, radius, height, rng)
        elif kind == "watchtower":
            lm.add_watchtower(builder, x, z, height, rng)
        elif kind == "lava_vent":
            lm.add_lava_vent(builder, x, z, radius, rng)
        elif kind == "bone_pile":
            for i in range(3):
                add_bone_cluster(builder, x + rng.uniform(-radius * 0.5, radius * 0.5),
                                 z + rng.uniform(-radius * 0.5, radius * 0.5), rng, 1.1)
        elif kind == "altar":
            base.add_altar(builder, x, z, radius, height, rng)
        elif kind == "tent":
            lm.add_tent(builder, x, z, radius, height, rng, rng.uniform(0, math.pi))
        elif kind == "terrace":
            base.add_terrace(builder, x, z, radius, height, rng)
        elif kind == "banner":
            base.add_banner(builder, x, z)
        elif kind == "signpost":
            lm.add_signpost(builder, x, z, rng)
        elif kind == "anvil":
            base.add_forge(builder, x, z)
        elif kind == "hearth":
            base.add_hearth(builder, x, z, rng)
    lm.add_camp_props(builder, layout, style, rng)
    for blocker in layout["blockers"]:
        if blocker["id"] in ("block.fountain", "block.market_stalls", "block.keep"):
            continue
        x, z = blocker["center_xz"]
        if blocker["kind"] == "circle":
            r = blocker["radius_m"]
            h = blocker["height_m"]
            if biome == "mire":
                base.add_loft(builder, "Rock", [(x, 0, z, r, r * 0.9), (x, h, z, r * 0.4, r * 0.35)], 7, rng=rng, irregular=0.15)
            elif biome == "frost":
                lm.add_ice_spire(builder, x, z, max(h, 1.2), rng, radius=r)
            elif biome == "abyss":
                lm.add_crystal_cluster(builder, x, z, max(h, 1.2), rng)
            elif biome == "forge":
                add_forge_spire(builder, x, z, max(h, 1.0), rng)
            elif biome == "crypt":
                add_bone_cluster(builder, x, z, rng, max(0.8, r * 0.45))
            else:
                base.add_rock(builder, x, z, max(h, 1.0), rng)
        else:
            sx, sz = blocker["size_xz"]
            h = blocker["height_m"]
            mat = "DeepStone" if biome == "abyss" else ("Stone" if biome == "crypt" else "Rock")
            base.add_box(builder, mat, (x, h * 0.5, z), (sx, h, sz))
    if layout.get("boss_arena"):
        add_arena_ring_continent(builder, layout["boss_arena"], math.pi)
    placed = []
    for occluder in sorted(layout["occluders"], key=lambda entry: entry["id"]):
        kind = occluder["kind"]
        if kind in ("gate", "signpost", "banner"):
            continue
        if kind == "tree_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.9, placed):
                add_biome_tree(builder, biome, px, pz, occluder["height_m"] * rng.uniform(0.9, 1.05), style, rng)
        elif kind == "rock_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.7, placed):
                add_biome_rock(builder, biome, px, pz, occluder["height_m"] * rng.uniform(0.75, 1.05), rng)
        elif kind == "crystal_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.8, placed):
                lm.add_crystal_cluster(builder, px, pz, occluder["height_m"] * rng.uniform(0.65, 1.0), rng)
        elif kind == "ice_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.8, placed):
                lm.add_ice_spire(builder, px, pz, occluder["height_m"] * rng.uniform(0.7, 1.05), rng, radius=1.0)
        elif kind == "reed_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.5, placed):
                add_reed_clump(builder, px, pz, occluder["height_m"] * rng.uniform(0.75, 1.0), rng)
        elif kind == "ruin_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.8, placed):
                add_ruin_cluster_piece(builder, px, pz, rng)
        elif kind == "lava_rock":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.8, placed):
                add_forge_spire(builder, px, pz, occluder["height_m"] * rng.uniform(0.7, 1.0), rng)
        elif kind == "bone_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.6, placed):
                add_bone_cluster(builder, px, pz, rng, 1.15)
        elif kind == "moor_tree":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.9, placed):
                lm.add_mangrove(builder, px, pz, occluder["height_m"] * rng.uniform(0.9, 1.05), rng)
        elif kind == "stall_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.8, placed):
                lm.add_tent(builder, px, pz, 1.0, 1.8, rng, rng.uniform(0, math.pi))
    # Ambient scatter outside walkable ground keeps the continent readable but populated.
    ambient_rng = random.Random(style["seed"] + 91)
    target = {"wild": 54, "crypt": 26, "mire": 26, "forge": 24, "frost": 26, "abyss": 26}.get(biome, 24)
    bounds_x, bounds_z = layout["bounds_m"]
    added = 0
    attempts = 0
    while added < target and attempts < target * 60:
        attempts += 1
        x = ambient_rng.uniform(-bounds_x * 0.5 + 1.5, bounds_x * 0.5 - 1.5)
        z = ambient_rng.uniform(-bounds_z * 0.5 + 1.5, bounds_z * 0.5 - 1.5)
        if not base.valid_scatter_position(layout, x, z, 1.15):
            continue
        if any(math.hypot(x - ox, z - oz) < 1.1 for ox, oz in placed):
            continue
        placed.append((x, z))
        roll = ambient_rng.random()
        if biome == "crypt":
            if roll < 0.45:
                lm.add_tombstone(builder, x, z, ambient_rng)
            elif roll < 0.72:
                lm.add_dead_tree(builder, x, z, ambient_rng.uniform(2.2, 3.8), ambient_rng)
            elif roll < 0.88:
                add_bone_cluster(builder, x, z, ambient_rng, 0.9)
            else:
                add_ruin_cluster_piece(builder, x, z, ambient_rng)
        elif biome == "mire":
            if roll < 0.35:
                add_reed_clump(builder, x, z, ambient_rng.uniform(1.0, 1.6), ambient_rng)
            elif roll < 0.62:
                lm.add_mangrove(builder, x, z, ambient_rng.uniform(2.4, 4.0), ambient_rng)
            elif roll < 0.82:
                base.add_rock(builder, x, z, ambient_rng.uniform(0.5, 1.0), ambient_rng)
            else:
                base.add_flat_polygon(builder, "Water", [
                    (x + math.cos(i * math.pi / 6) * ambient_rng.uniform(1.1, 1.6),
                     z + math.sin(i * math.pi / 6) * ambient_rng.uniform(0.9, 1.4)) for i in range(12)
                ], 0.032)
        elif biome == "forge":
            if roll < 0.48:
                add_forge_spire(builder, x, z, ambient_rng.uniform(1.2, 2.6), ambient_rng)
            elif roll < 0.76:
                base.add_rock(builder, x, z, ambient_rng.uniform(0.7, 1.4), ambient_rng)
            else:
                add_ruin_cluster_piece(builder, x, z, ambient_rng)
        elif biome == "frost":
            if roll < 0.4:
                lm.add_conifer(builder, x, z, ambient_rng.uniform(2.6, 4.2), style, ambient_rng)
            elif roll < 0.72:
                lm.add_ice_spire(builder, x, z, ambient_rng.uniform(1.2, 2.8), ambient_rng, radius=0.9)
            else:
                base.add_rock(builder, x, z, ambient_rng.uniform(0.6, 1.2), ambient_rng)
        elif biome == "abyss":
            if roll < 0.44:
                lm.add_crystal_cluster(builder, x, z, ambient_rng.uniform(1.4, 2.8), ambient_rng)
            elif roll < 0.68:
                lm.add_obelisk(builder, x, z, ambient_rng.uniform(2.0, 3.4), ambient_rng, "DeepStone", "Rune")
            elif roll < 0.84:
                add_crystal_tree(builder, x, z, ambient_rng.uniform(2.2, 3.4), ambient_rng)
            else:
                base.add_rock(builder, x, z, ambient_rng.uniform(0.6, 1.2), ambient_rng)
        elif biome == "wild":
            region_roll = x / (bounds_x * 0.5)
            if region_roll < -0.55:
                lm.add_conifer(builder, x, z, ambient_rng.uniform(2.8, 4.4), style, ambient_rng)
            elif region_roll < 0.05:
                if roll < 0.5:
                    lm.add_mangrove(builder, x, z, ambient_rng.uniform(2.4, 3.8), ambient_rng)
                else:
                    add_reed_clump(builder, x, z, ambient_rng.uniform(1.0, 1.6), ambient_rng)
            elif region_roll < 0.35:
                add_forge_spire(builder, x, z, ambient_rng.uniform(1.0, 2.2), ambient_rng)
            elif region_roll < 0.62:
                lm.add_ice_spire(builder, x, z, ambient_rng.uniform(1.2, 2.6), ambient_rng, radius=0.85)
            else:
                lm.add_crystal_cluster(builder, x, z, ambient_rng.uniform(1.2, 2.4), ambient_rng)
        else:
            if roll < 0.6:
                lm.add_conifer(builder, x, z, ambient_rng.uniform(2.8, 4.2), style, ambient_rng)
            elif roll < 0.8:
                base.add_rock(builder, x, z, ambient_rng.uniform(0.5, 1.0), ambient_rng)
            else:
                lm.add_tombstone(builder, x, z, ambient_rng)
        added += 1
    return builder


def export_scene(builder, style, glb_path, report_path):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    report_meshes = {}
    for material_name in sorted(builder.parts):
        part = builder.parts[material_name]
        mesh = bpy.data.meshes.new("Map_" + material_name)
        vertices = [base.godot_to_blender(vertex) for vertex in part["vertices"]]
        mesh.from_pydata(vertices, [], part["faces"])
        mesh.update()
        if material_name not in FLAT_MATERIALS:
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            bm.to_mesh(mesh)
            bm.free()
            mesh.update()
        if material_name == "Ground":
            color_attribute = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="POINT")
            for index, color in enumerate(builder.ground_colors):
                color_attribute.data[index].color = color
        obj = bpy.data.objects.new("Map_" + material_name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.data.materials.append(base.make_material(material_name, style["palette"]))
        report_meshes[material_name] = {
            "object": obj.name,
            "vertices": len(mesh.vertices),
            "triangles": sum(len(face) - 2 for face in part["faces"]),
        }
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="SELECT")
    result = bpy.ops.export_scene.gltf(
        filepath=str(glb_path), export_format="GLB", export_yup=True, use_selection=True,
        export_vertex_color="ACTIVE", export_cameras=False, export_lights=False,
        export_animations=False, export_skins=False, export_apply=False)
    if result != {"FINISHED"}:
        raise RuntimeError(f"GLB export did not finish: {result}")
    bounds = builder.bounds()
    report = {
        "id": style["id"],
        "map": style["map_source"],
        "generator": style["generator"],
        "seed": style["seed"],
        "glb": glb_path.name,
        "bytes": glb_path.stat().st_size,
        "triangles": builder.triangles(),
        "vertices": sum(len(part["vertices"]) for part in builder.parts.values()),
        "materials": sorted(builder.parts),
        "meshes": report_meshes,
        "bounds_m": {
            "min": [round(value, 3) for value in bounds["min"]],
            "max": [round(value, 3) for value in bounds["max"]],
        },
    }
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return report


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    if len(args) != 4:
        raise SystemExit("usage: continent_map.py -- <map.json> <style.json> <out.glb> <report.json>")
    map_path, style_path, glb_path, report_path = (Path(value).resolve() for value in args)
    layout = json.loads(map_path.read_text(encoding="utf-8"))
    style = json.loads(style_path.read_text(encoding="utf-8"))
    if "layout" not in layout:
        raise SystemExit("map source needs an explicit layout block")
    glb_path.parent.mkdir(parents=True, exist_ok=True)
    builder = build_scene(layout["layout"] | {"bounds_m": layout["bounds_m"]}, style)
    report = export_scene(builder, style, glb_path, report_path)
    print(f"PASS map scene {report['id']}: {report['triangles']} triangles, "
          f"{len(report['materials'])} materials, {report['bytes']} bytes")


if __name__ == "__main__":
    main()
