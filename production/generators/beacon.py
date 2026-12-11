"""Generate the Phase 0 GLB fixture from its checked-in parameters."""

import argparse
import hashlib
import json
import math
import sys
import tempfile
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector


def build_beacon(spec):
    sides = spec["sides"]
    rings = spec["rings"]
    # Cardinal points make the extents exact. Every ring uses the same winding.
    vertices = [
        (radius * math.cos(i * math.tau / sides),
         radius * math.sin(i * math.tau / sides), height)
        for height, radius in rings
        for i in range(sides)
    ]
    faces = [tuple(reversed(range(sides)))]
    bands = [spec["bands"][0]]
    for level, material in enumerate(spec["bands"]):
        for i in range(sides):
            current = level * sides + i
            following = level * sides + (i + 1) % sides
            faces.append((current, following, following + sides, current + sides))
            bands.append(material)
    faces.append(tuple(range(len(vertices) - sides, len(vertices))))
    bands.append(spec["bands"][-1])

    mesh = bpy.data.meshes.new("SM_Phase0Beacon")
    mesh.from_pydata(vertices, [], faces)
    if mesh.validate():
        raise ValueError("generator produced invalid mesh topology")
    mesh.update()

    obj = bpy.data.objects.new(mesh.name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    slots = {}
    for name, color in spec["materials"].items():
        material = bpy.data.materials.new("MAT_" + name)
        material.diffuse_color = (*color, 1.0)
        material.use_nodes = True
        principled = next(node for node in material.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
        principled.inputs["Base Color"].default_value = material.diffuse_color
        principled.inputs["Roughness"].default_value = 0.82
        slots[name] = len(mesh.materials)
        mesh.materials.append(material)
    for polygon, material in zip(mesh.polygons, bands, strict=True):
        polygon.material_index = slots[material]
    return obj


def validate(obj, budget):
    mesh = obj.data
    mesh.calc_loop_triangles()
    metrics = {"triangles": len(mesh.loop_triangles), "materials": len(mesh.materials)}
    for key, value in metrics.items():
        if not 0 < value <= budget[key]:
            raise ValueError(f"{key}: {value} exceeds budget or is empty")

    topology = bmesh.new()
    try:
        topology.from_mesh(mesh)
        if (
            any(not edge.is_manifold or not edge.is_contiguous for edge in topology.edges)
            or any(not vertex.link_edges for vertex in topology.verts)
            or any(face.calc_area() <= 1e-8 for face in topology.faces)
            or topology.calc_volume(signed=True) <= 0
        ):
            raise ValueError("beacon must be a closed, outward-facing solid")
    finally:
        topology.free()

    if not obj.matrix_world.is_identity:
        raise ValueError("unapplied fixture transform")
    corners = [Vector(corner) for corner in obj.bound_box]
    if not math.isclose(min(corner.z for corner in corners), 0.0, abs_tol=1e-6):
        raise ValueError("fixture must be grounded at its origin")
    metrics["size_m"] = [round(value, 4) for value in obj.dimensions]
    return metrics


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("spec", type=Path)
    parser.add_argument("glb", type=Path)
    parser.add_argument("manifest", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    spec = json.loads(args.spec.read_text(encoding="utf-8"))
    if spec["sides"] < 3 or len(spec["rings"]) != len(spec["bands"]) + 1:
        raise ValueError("rings and material bands do not describe a closed fixture")
    if {name for name in spec["bands"]} != set(spec["materials"]):
        raise ValueError("material slots and used material bands must match")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    obj = build_beacon(spec)
    bpy.context.view_layer.update()
    metrics = validate(obj, spec["budget"])
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    args.glb.parent.mkdir(parents=True, exist_ok=True)
    args.manifest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.glb.parent) as staging:
        target = Path(staging) / args.glb.name
        result = bpy.ops.export_scene.gltf(
            filepath=str(target),
            export_format="GLB",
            export_yup=True,
            use_selection=True,
            export_animations=False,
        )
        if result != {"FINISHED"}:
            raise RuntimeError(f"GLB export did not finish: {result}")
        payload = target.read_bytes()
        if payload[:4] != b"glTF" or len(payload) > spec["budget"]["bytes"]:
            raise ValueError("invalid GLB header or file exceeds byte budget")
        metrics["bytes"] = len(payload)
        manifest = {
            "id": spec["id"],
            "version": spec["version"],
            "purpose": spec["purpose"],
            "rights": spec["rights"],
            "file": args.glb.name,
            "sha256": hashlib.sha256(payload).hexdigest(),
            "tool": "Blender " + bpy.app.version_string,
            "budget": spec["budget"],
            "metrics": metrics,
        }
        target.replace(args.glb)

    with tempfile.NamedTemporaryFile(mode="w", dir=args.manifest.parent, delete=False, encoding="utf-8") as report:
        json.dump(manifest, report, indent=2, sort_keys=True)
        report.write("\n")
    Path(report.name).replace(args.manifest)
    print(json.dumps(metrics, sort_keys=True))


if __name__ == "__main__":
    main()
