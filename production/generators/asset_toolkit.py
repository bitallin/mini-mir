"""Shared Blender helpers for reproducible Phase 2 production assets."""

import hashlib
import json
import math
import struct
import sys
import tempfile
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Vector

REPO_GENERATOR_DIR = "production/generators"


def srgb_channel_to_linear(value):
    return value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4


def color_from_hex(value):
    if len(value) != 6:
        raise ValueError(f"expected 6-digit sRGB hex colour, got {value!r}")
    rgb = [int(value[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(srgb_channel_to_linear(c) for c in rgb) + (1.0,)


def resolve_color(palette, value):
    if isinstance(value, str):
        if value in palette:
            return color_from_hex(palette[value])
        return color_from_hex(value)
    if isinstance(value, (tuple, list)) and len(value) == 3:
        return tuple(srgb_channel_to_linear(float(c)) for c in value) + (1.0,)
    raise ValueError(f"invalid colour value {value!r}")


def normalize_weights(weights, context):
    if not isinstance(weights, dict) or not weights:
        raise ValueError(f"{context}: every vertex needs at least one bone weight")
    cleaned = {}
    for bone, weight in weights.items():
        if not isinstance(bone, str) or not bone:
            raise ValueError(f"{context}: invalid bone name {bone!r}")
        weight = float(weight)
        if not math.isfinite(weight) or weight <= 0:
            raise ValueError(f"{context}: invalid weight {weight} for {bone}")
        if weight > 0:
            cleaned[bone] = weight
    if len(cleaned) > 4:
        raise ValueError(f"{context}: more than four bone influences")
    total = sum(cleaned.values())
    if total <= 0:
        raise ValueError(f"{context}: bone weights sum to zero")
    return {bone: weight / total for bone, weight in cleaned.items()}


class MeshBuilder:
    """Accumulates closed shells with per-vertex colour, material and bone weights."""

    def __init__(self, palette):
        self.palette = palette
        self.vertices = []
        self.faces = []
        self.colors = []
        self.face_materials = []
        self.smooth = []
        self.weights = []

    def add(self, vertices, faces, material, color, weights, smooth=False, context="part"):
        if not faces:
            raise ValueError(f"{context}: no faces")
        offset = len(self.vertices)
        local = [Vector(v) for v in vertices]
        for index, vertex in enumerate(local):
            self.vertices.append(tuple(vertex))
            value = color(vertex) if callable(color) else color
            self.colors.append(resolve_color(self.palette, value))
            value = weights(vertex) if callable(weights) else weights
            self.weights.append(normalize_weights(value, f"{context} vertex {index}"))
        for face in faces:
            if len(face) < 3 or len(set(face)) != len(face):
                raise ValueError(f"{context}: invalid face {face!r}")
            if any(i < 0 or i >= len(local) for i in face):
                raise ValueError(f"{context}: face index out of range")
            self.faces.append(tuple(offset + i for i in face))
            self.face_materials.append(material)
            self.smooth.append(smooth)

    def triangle_count(self):
        return sum(len(face) - 2 for face in self.faces)


def box_vertices(center, size, turn=0.0):
    cx, cy, cz = center
    x, y, z = (d * 0.5 for d in size)
    corners = [(-x, -y, -z), (x, -y, -z), (x, y, -z), (-x, y, -z),
               (-x, -y, z), (x, -y, z), (x, y, z), (-x, y, z)]
    cos_a, sin_a = math.cos(turn), math.sin(turn)
    return [(cx + px * cos_a - py * sin_a, cy + px * sin_a + py * cos_a, cz + pz)
            for px, py, pz in corners]


BOX_FACES = [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4),
             (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]


def loft_geometry(rings, sides=10, phase=0.0, irregular=0.0, rng=None, smooth=False):
    if len(rings) < 2 or sides < 3:
        raise ValueError("loft needs at least two rings and three sides")
    scales = [1.0] * sides
    if irregular:
        if rng is None:
            raise ValueError("irregular lofts need a deterministic RNG")
        scales = [rng.uniform(1.0 - irregular, 1.0 + irregular) for _ in range(sides)]
    vertices = []
    for x, y, z, rx, ry in rings:
        for i in range(sides):
            angle = phase + math.tau * i / sides
            vertices.append((x + rx * scales[i] * math.cos(angle),
                             y + ry * scales[i] * math.sin(angle), z))
    top = len(vertices) - sides
    faces = [tuple(reversed(range(sides))), tuple(range(top, top + sides))]
    for row in range(0, top, sides):
        for i in range(sides):
            j = (i + 1) % sides
            faces.append((row + i, row + j, row + j + sides, row + i + sides))
    return vertices, faces


def taper_geometry(points, radii, sides=8):
    if len(points) < 2 or len(points) != len(radii) or sides < 3:
        raise ValueError("taper needs matching point/radius lists and three sides")
    points = [Vector(p) for p in points]
    vertices = []
    for index, point in enumerate(points):
        axis = (points[min(index + 1, len(points) - 1)] - points[max(index - 1, 0)]).normalized()
        reference = Vector((0, 1, 0)) if abs(axis.y) < 0.95 else Vector((1, 0, 0))
        u = axis.cross(reference).normalized()
        v = axis.cross(u).normalized()
        for j in range(sides):
            angle = j * math.tau / sides
            vertices.append(tuple(point + radii[index] * (u * math.cos(angle) + v * math.sin(angle))))
    top = len(vertices) - sides
    faces = [tuple(reversed(range(sides))), tuple(range(top, top + sides))]
    for row in range(0, top, sides):
        for i in range(sides):
            j = (i + 1) % sides
            faces.append((row + i, row + j, row + j + sides, row + i + sides))
    return vertices, faces


def sheet_geometry(rows, thickness, axis=(0.0, 1.0, 0.0)):
    """Closed slab from rows of point lists."""
    columns = len(rows[0])
    if len(rows) < 2 or columns < 2 or any(len(row) != columns for row in rows):
        raise ValueError("sheet rows must be rectangular and at least 2 x 2")
    offset = Vector(axis).normalized() * (thickness * 0.5)
    vertices = []
    for row in rows:
        vertices.extend(tuple(Vector(p) + offset) for p in row)
    for row in rows:
        vertices.extend(tuple(Vector(p) - offset) for p in row)
    stride = len(rows) * columns
    faces = []

    def idx(depth, r, c):
        return depth * stride + r * columns + c

    for r in range(len(rows) - 1):
        for c in range(columns - 1):
            faces.append((idx(0, r, c), idx(0, r, c + 1), idx(0, r + 1, c + 1), idx(0, r + 1, c)))
            faces.append((idx(1, r, c), idx(1, r + 1, c), idx(1, r + 1, c + 1), idx(1, r, c + 1)))
    for r in range(len(rows) - 1):
        faces.append((idx(0, r, 0), idx(0, r + 1, 0), idx(1, r + 1, 0), idx(1, r, 0)))
        faces.append((idx(0, r, columns - 1), idx(1, r, columns - 1),
                      idx(1, r + 1, columns - 1), idx(0, r + 1, columns - 1)))
    for c in range(columns - 1):
        faces.append((idx(0, 0, c), idx(1, 0, c), idx(1, 0, c + 1), idx(0, 0, c + 1)))
        faces.append((idx(0, len(rows) - 1, c), idx(0, len(rows) - 1, c + 1),
                      idx(1, len(rows) - 1, c + 1), idx(1, len(rows) - 1, c)))
    return vertices, faces


def prism_geometry(contour_xz, y_center, thickness):
    front = len(contour_xz)
    half = thickness * 0.5
    vertices = [(x, y_center + half, z) for x, z in contour_xz]
    vertices += [(x, y_center - half, z) for x, z in contour_xz]
    faces = [tuple(range(front)), tuple(reversed(range(front, 2 * front)))]
    for i in range(front):
        j = (i + 1) % front
        faces.append((i, j, j + front, i + front))
    return vertices, faces


def octahedron_geometry(center, half_width, half_height, half_depth):
    cx, cy, cz = center
    vertices = [
        (cx - half_width, cy, cz), (cx, cy, cz + half_height),
        (cx + half_width, cy, cz), (cx, cy, cz - half_height),
        (cx, cy - half_depth, cz), (cx, cy + half_depth, cz),
    ]
    faces = [(4, 1, 0), (4, 2, 1), (4, 3, 2), (4, 0, 3),
             (5, 0, 1), (5, 1, 2), (5, 2, 3), (5, 3, 0)]
    return vertices, faces


def create_textured_material(name, albedo_path, orm_path):
    material = bpy.data.materials.get(name)
    if material is not None:
        return material
    material = bpy.data.materials.new(name)
    material.use_backface_culling = True
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    principled = next(node for node in nodes if node.type == "BSDF_PRINCIPLED")
    albedo = bpy.data.images.load(str(albedo_path), check_existing=False)
    albedo.name = Path(albedo_path).stem
    albedo.colorspace_settings.name = "sRGB"
    albedo_tex = nodes.new("ShaderNodeTexImage")
    albedo_tex.image = albedo
    albedo_tex.interpolation = "Linear"
    links.new(albedo_tex.outputs["Color"], principled.inputs["Base Color"])
    orm = bpy.data.images.load(str(orm_path), check_existing=False)
    orm.name = Path(orm_path).stem
    orm.colorspace_settings.name = "Non-Color"
    orm_tex = nodes.new("ShaderNodeTexImage")
    orm_tex.image = orm
    orm_tex.interpolation = "Linear"
    separate = nodes.new("ShaderNodeSeparateColor")
    links.new(orm_tex.outputs["Color"], separate.inputs["Color"])
    links.new(separate.outputs["Green"], principled.inputs["Roughness"])
    links.new(separate.outputs["Blue"], principled.inputs["Metallic"])
    material["albedo_source"] = Path(albedo_path).name
    material["orm_source"] = Path(orm_path).name
    return material


def build_mesh_object(builder, object_name, mesh_name, materials):
    """materials: ordered dict name -> {"albedo": Path, "orm": Path}."""
    used = {name for name in builder.face_materials}
    unknown = used - set(materials)
    if unknown:
        raise ValueError(f"mesh uses undefined materials: {sorted(unknown)}")
    unused = set(materials) - used
    if unused:
        raise ValueError(f"mesh defines unused materials: {sorted(unused)}")
    if builder.triangle_count() <= 0:
        raise ValueError("mesh has no triangles")

    mesh = bpy.data.meshes.new(mesh_name)
    mesh.from_pydata([tuple(v) for v in builder.vertices], [], builder.faces)
    mesh.update(calc_edges=True)
    if mesh.validate(verbose=False):
        raise ValueError("mesh builder produced invalid topology")
    if len(mesh.polygons) != len(builder.faces) or len(mesh.vertices) != len(builder.vertices):
        raise ValueError("mesh validation changed the authored geometry")

    slots = {name: index for index, name in enumerate(materials)}
    for name, paths in materials.items():
        if set(paths) != {"albedo", "orm"}:
            raise ValueError(f"material {name} must define albedo and orm textures")
        mesh.materials.append(create_textured_material(name, paths["albedo"], paths["orm"]))
    for polygon, material, smooth in zip(mesh.polygons, builder.face_materials, builder.smooth, strict=True):
        polygon.material_index = slots[material]
        polygon.use_smooth = bool(smooth)

    topology = bmesh.new()
    try:
        topology.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(topology, faces=topology.faces)
        topology.to_mesh(mesh)
    finally:
        topology.free()
    mesh.update(calc_edges=True)

    colors = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="POINT")
    for index, value in enumerate(builder.colors):
        colors.data[index].color = value
    if hasattr(mesh.color_attributes, "active_color_name"):
        mesh.color_attributes.active_color_name = "Color"
    elif hasattr(mesh.color_attributes, "active_color"):
        mesh.color_attributes.active_color = colors
    if hasattr(mesh.color_attributes, "render_color_index"):
        mesh.color_attributes.render_color_index = 0

    uv_layer = mesh.uv_layers.new(name="UVMap")
    for polygon in mesh.polygons:
        normal = polygon.normal
        nx, ny, nz = abs(normal.x), abs(normal.y), abs(normal.z)
        for loop_index in polygon.loop_indices:
            coordinate = mesh.vertices[mesh.loops[loop_index].vertex_index].co
            if nx >= ny and nx >= nz:
                u, v = coordinate.y, coordinate.z
            elif ny >= nx and ny >= nz:
                u, v = coordinate.x, coordinate.z
            else:
                u, v = coordinate.x, coordinate.y
            uv_layer.data[loop_index].uv = (u, v)

    obj = bpy.data.objects.new(object_name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    groups = {}
    for index, weights in enumerate(builder.weights):
        for bone_name, weight in weights.items():
            if bone_name not in groups:
                groups[bone_name] = obj.vertex_groups.new(name=bone_name)
            groups[bone_name].add([index], weight, "REPLACE")
    return obj


def create_armature(name, bones):
    armature = bpy.data.armatures.new(name)
    obj = bpy.data.objects.new(name, armature)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    created = {}
    for bone_name, head, tail, parent, deform in bones:
        if bone_name in created:
            raise ValueError(f"duplicate bone {bone_name}")
        edit_bone = armature.edit_bones.new(bone_name)
        edit_bone.head = head
        edit_bone.tail = tail
        edit_bone.use_deform = deform
        if parent is not None:
            if parent not in created:
                raise ValueError(f"bone {bone_name} parent {parent} is not defined before it")
            edit_bone.parent = created[parent]
            edit_bone.use_connect = False
        created[bone_name] = edit_bone
    bpy.ops.object.mode_set(mode="OBJECT")
    obj.select_set(False)
    return obj


def bind_mesh_to_armature(mesh_obj, armature_obj, bone_names):
    unknown = set(mesh_obj.vertex_groups.keys()) - set(bone_names)
    if unknown:
        raise ValueError(f"mesh weights reference unknown bones: {sorted(unknown)}")
    mesh_obj.parent = armature_obj
    modifier = mesh_obj.modifiers.new("Armature", "ARMATURE")
    modifier.object = armature_obj
    modifier.use_vertex_groups = True


def reset_pose(armature_obj):
    for pose_bone in armature_obj.pose.bones:
        pose_bone.rotation_mode = "QUATERNION"
        pose_bone.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pose_bone.location = (0.0, 0.0, 0.0)
        pose_bone.scale = (1.0, 1.0, 1.0)


def create_action(armature_obj, name, tracks):
    """tracks: bone -> frame -> {"rotation_euler": (x,y,z), "location": (x,y,z)}."""
    scene = bpy.context.scene
    scene.render.fps = 30
    armature_obj.animation_data_create()
    armature_obj.animation_data.action = None
    reset_pose(armature_obj)
    for bone_name in sorted(tracks):
        if bone_name not in armature_obj.pose.bones:
            raise ValueError(f"action {name} references unknown bone {bone_name}")
        pose_bone = armature_obj.pose.bones[bone_name]
        pose_bone.rotation_mode = "QUATERNION"
        for frame in sorted(tracks[bone_name]):
            pose = tracks[bone_name][frame]
            scene.frame_set(frame)
            if "rotation_euler" in pose:
                pose_bone.rotation_quaternion = Euler(pose["rotation_euler"], "XYZ").to_quaternion()
                pose_bone.keyframe_insert(data_path="rotation_quaternion", frame=frame, group=bone_name)
            if "scale" in pose:
                pose_bone.scale = pose["scale"]
                pose_bone.keyframe_insert(data_path="scale", frame=frame, group=bone_name)
            if "location" in pose:
                pose_bone.location = pose["location"]
                pose_bone.keyframe_insert(data_path="location", frame=frame, group=bone_name)
    action = armature_obj.animation_data.action
    if action is None:
        raise RuntimeError(f"action {name} was not created")
    action.name = name
    action.use_fake_user = True
    armature_obj.animation_data.action = None
    reset_pose(armature_obj)
    scene.frame_set(0)
    return action


def png_info(payload):
    if len(payload) < 33 or payload[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG file")
    length, chunk_type = struct.unpack(">I4s", payload[8:16])
    if length != 13 or chunk_type != b"IHDR":
        raise ValueError("PNG is missing IHDR")
    width, height, depth, color_type, compression, filtering, interlace = struct.unpack(">IIBBBBB", payload[16:29])
    if depth != 8 or color_type != 2 or compression != 0 or filtering != 0 or interlace != 0:
        raise ValueError("PNG must be non-interlaced 8-bit RGB")
    return {"width": width, "height": height, "channels": "RGB"}


def load_material_textures(spec, textures_dir):
    """Read the asset texture spec and verify generated PNGs before material creation."""
    source_rel = spec["_source_rel"]
    stem = Path(source_rel).stem
    texture_spec_path = Path.cwd() / "production/art/textures" / f"{stem}.json"
    if not texture_spec_path.is_file():
        raise ValueError(f"missing texture specification {texture_spec_path}")
    raw = texture_spec_path.read_bytes()
    texture_spec = json.loads(raw.decode("utf-8"))
    if texture_spec.get("schema_version") != 1 or texture_spec.get("asset") != spec["id"]:
        raise ValueError(f"{texture_spec_path}: texture specification does not match asset")
    textures_dir = Path(textures_dir)
    if not textures_dir.is_dir():
        raise ValueError(f"textures directory does not exist: {textures_dir}")
    materials = {}
    records = []
    names = set()
    for entry in texture_spec.get("textures", []):
        required = ("name", "material", "map", "width", "height", "color_space", "channels", "pattern")
        if any(key not in entry for key in required):
            raise ValueError(f"{texture_spec_path}: texture entry is missing fields")
        name = entry["name"]
        if name in names or Path(name).name != name or not name.endswith(".png"):
            raise ValueError(f"{texture_spec_path}: invalid or duplicate texture name {name!r}")
        names.add(name)
        path = textures_dir / name
        if not path.is_file():
            raise ValueError(f"missing generated texture {name}")
        payload = path.read_bytes()
        info = png_info(payload)
        if info["width"] != entry["width"] or info["height"] != entry["height"]:
            raise ValueError(f"{name}: PNG dimensions do not match the texture spec")
        expected_space = "srgb" if entry["map"] == "albedo" else "linear"
        if entry["color_space"] != expected_space or entry["channels"] != "RGB":
            raise ValueError(f"{name}: invalid colour space or channels in texture spec")
        if entry["width"] > 1024 or entry["height"] > 1024:
            raise ValueError(f"{name}: texture dimensions exceed 1024")
        pattern_type = entry["pattern"]["type"]
        if entry["map"] == "albedo" and pattern_type == "orm":
            raise ValueError(f"{name}: albedo texture cannot use the orm pattern")
        if entry["map"] == "orm" and pattern_type != "orm":
            raise ValueError(f"{name}: orm texture must use the orm pattern")
        material = materials.setdefault(entry["material"], {})
        if entry["map"] in material:
            raise ValueError(f"{texture_spec_path}: duplicate {entry['map']} for {entry['material']}")
        material[entry["map"]] = path
        records.append({
            "name": name,
            "material": entry["material"],
            "map": entry["map"],
            "width": entry["width"],
            "height": entry["height"],
            "color_space": entry["color_space"],
            "channels": entry["channels"],
            "sha256": hashlib.sha256(payload).hexdigest(),
            "bytes": len(payload),
        })
    if not materials:
        raise ValueError(f"{texture_spec_path}: no textures declared")
    for material, paths in materials.items():
        if set(paths) != {"albedo", "orm"}:
            raise ValueError(f"{texture_spec_path}: material {material} needs albedo and orm maps")
    records.sort(key=lambda item: (item["material"], item["map"]))
    return materials, records


def duplicate_lod_object(source_obj, name, ratio):
    if not 0.1 <= ratio < 0.95:
        raise ValueError(f"LOD decimate ratio must stay between 0.1 and 0.95, got {ratio}")
    if source_obj.modifiers:
        raise ValueError("create LODs before binding the source mesh to an armature")
    lod = source_obj.copy()
    lod.data = source_obj.data.copy()
    lod.name = name
    lod.data.name = name
    bpy.context.scene.collection.objects.link(lod)
    modifier = lod.modifiers.new("LOD decimate", "DECIMATE")
    modifier.decimate_type = "COLLAPSE"
    modifier.ratio = ratio
    modifier.use_collapse_triangulate = True
    bpy.ops.object.select_all(action="DESELECT")
    lod.select_set(True)
    bpy.context.view_layer.objects.active = lod
    result = bpy.ops.object.modifier_apply(modifier=modifier.name)
    if result != {"FINISHED"}:
        raise RuntimeError(f"decimate modifier did not apply: {result}")
    topology = bmesh.new()
    try:
        topology.from_mesh(lod.data)
        for vertex in [v for v in topology.verts if not v.link_faces]:
            topology.verts.remove(vertex)
        bmesh.ops.remove_doubles(topology, verts=topology.verts, dist=1e-6)
        bmesh.ops.dissolve_degenerate(topology, dist=1e-6, edges=topology.edges)
        seen = set()
        duplicates = []
        invalid = []
        for face in topology.faces:
            vertices = [vertex.index for vertex in face.verts]
            key = tuple(sorted(vertices))
            if len(set(vertices)) != len(vertices) or face.calc_area() <= 1e-12:
                invalid.append(face)
            elif key in seen:
                duplicates.append(face)
            else:
                seen.add(key)
        if duplicates:
            bmesh.ops.delete(topology, geom=duplicates, context="FACES_ONLY")
        if invalid:
            bmesh.ops.delete(topology, geom=invalid, context="FACES")
        for vertex in [v for v in topology.verts if not v.link_faces]:
            topology.verts.remove(vertex)
        bmesh.ops.recalc_face_normals(topology, faces=topology.faces)
        topology.to_mesh(lod.data)
    finally:
        topology.free()
    lod.data.update(calc_edges=True)
    if lod.data.validate(verbose=False):
        raise ValueError(f"{name}: LOD mesh is invalid after cleanup")
    if len(lod.data.color_attributes) != 1 or len(lod.data.uv_layers) != 1:
        raise ValueError(f"{name}: LOD mesh lost colour or UV layers")
    primitive_count = sum(len(p.vertices) - 2 for p in lod.data.polygons)
    if primitive_count <= 0:
        raise ValueError(f"{name}: LOD mesh is empty")
    return lod


def validate_object_weights(obj, bone_names=None):
    group_names = {group.index: group.name for group in obj.vertex_groups}
    if bone_names is not None:
        unknown = set(group_names.values()) - set(bone_names)
        if unknown:
            raise ValueError(f"{obj.name}: weights reference unknown bones {sorted(unknown)}")
    for vertex in obj.data.vertices:
        weights = [(group_names[group.group], group.weight) for group in vertex.groups if group.weight > 1e-8]
        if not weights:
            raise ValueError(f"{obj.name}: vertex {vertex.index} has no bone weights")
        if len(weights) > 4:
            raise ValueError(f"{obj.name}: vertex {vertex.index} has more than four influences")
        total = sum(weight for _, weight in weights)
        if abs(total - 1.0) > 1e-4:
            raise ValueError(f"{obj.name}: vertex {vertex.index} weights sum to {total:.6f}")
    return len(obj.data.vertices)


def validate_mesh(obj, budget, weight_records=None, bone_names=None, extra_metrics=None):
    mesh = obj.data
    mesh.calc_loop_triangles()
    triangles = len(mesh.loop_triangles)
    materials = len([material for material in mesh.materials if material is not None])
    metrics = {
        "triangles": triangles,
        "vertices": len(mesh.vertices),
        "materials": materials,
        "uv_layers": len(mesh.uv_layers),
    }
    for key in ("triangles", "materials"):
        limit = budget.get(key)
        if limit is not None and not 0 < metrics[key] <= limit:
            raise ValueError(f"{key}: {metrics[key]} exceeds budget {limit} or is empty")
    if not obj.matrix_world.is_identity:
        raise ValueError("unapplied object transform")
    if mesh.materials and any(material is None for material in mesh.materials):
        raise ValueError("mesh has an empty material slot")
    for polygon in mesh.polygons:
        if polygon.area <= 1e-9:
            raise ValueError("mesh contains a zero-area face")
        if not all(math.isfinite(c) for c in polygon.normal):
            raise ValueError("mesh contains a non-finite normal")
    uv_layer = mesh.uv_layers.active
    if uv_layer is None:
        raise ValueError("mesh is missing a UV layer")
    for loop in uv_layer.data:
        if not (math.isfinite(loop.uv.x) and math.isfinite(loop.uv.y)):
            raise ValueError("mesh contains a non-finite UV coordinate")
    for triangle in mesh.loop_triangles:
        a, b, c = (Vector(uv_layer.data[loop].uv) for loop in triangle.loops)
        if abs((b - a).cross(c - a)) * 0.5 <= 1e-9:
            raise ValueError("mesh contains a degenerate UV triangle")
    if weight_records is not None:
        if len(weight_records) != len(mesh.vertices):
            raise ValueError("weight record count does not match vertices")
        for index, weights in enumerate(weight_records):
            if not weights or abs(sum(weights.values()) - 1.0) > 1e-6:
                raise ValueError(f"vertex {index} weights are not normalized")
            if len(weights) > 4:
                raise ValueError(f"vertex {index} has more than four influences")
            if bone_names is not None and (set(weights) - set(bone_names)):
                raise ValueError(f"vertex {index} references an unknown bone")
    if extra_metrics:
        metrics.update(extra_metrics)
    return metrics


def godot_bounds(obj):
    corners = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    x = [corner.x for corner in corners]
    y = [corner.z for corner in corners]
    z = [-corner.y for corner in corners]
    return {
        "min": [round(min(x), 4), round(min(y), 4), round(min(z), 4)],
        "max": [round(max(x), 4), round(max(y), 4), round(max(z), 4)],
    }


def blender_extents(obj):
    corners = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    return {axis: (min(c[index] for c in corners), max(c[index] for c in corners))
            for index, axis in enumerate("xyz")}


def read_spec(path):
    raw = path.read_bytes()

    def unique(pairs):
        data = {}
        for key, value in pairs:
            if key in data:
                raise ValueError(f"{path}: duplicate JSON property {key}")
            data[key] = value
        return data

    def bad_constant(token):
        raise ValueError(f"{path}: non-JSON constant {token}")

    spec = json.loads(raw.decode("utf-8"), object_pairs_hook=unique, parse_constant=bad_constant)
    return spec, hashlib.sha256(raw).hexdigest()


def require_keys(spec, keys, label="spec"):
    missing = [key for key in keys if key not in spec]
    if missing:
        raise ValueError(f"{label}: missing required fields {missing}")


def export_and_write(spec, spec_sha256, glb_path, manifest_path, generator_rel, metrics,
                     bounds, budget, export, textures=None, lods=None):
    """Export to a staging file, enforce budgets, then publish GLB and manifest."""
    for key in ("triangles", "materials", "bones"):
        limit = budget.get(key)
        if limit is not None:
            actual = metrics.get(key if key != "bones" else "bones")
            if actual is None or not 0 < actual <= limit:
                raise ValueError(f"{key}: {actual} exceeds budget {limit} or is missing")
    glb_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=glb_path.parent) as staging:
        staged = Path(staging)
        target = staged / glb_path.name
        export(target)
        payload = target.read_bytes()
        if payload[:4] != b"glTF":
            raise ValueError("exported file is not a binary GLB")
        byte_limit = budget.get("bytes")
        if byte_limit is not None and len(payload) > byte_limit:
            raise ValueError(f"bytes: {len(payload)} exceeds budget {byte_limit}")
        metrics = {**metrics, "bytes": len(payload)}
        manifest = {
            "schema_version": 1,
            "id": spec["id"],
            "display_name": spec["display_name"],
            "category": spec["category"],
            "version": spec["version"],
            "source": {"path": spec["_source_rel"], "sha256": spec_sha256},
            "generator": generator_rel,
            "tool": "Blender " + bpy.app.version_string,
            "seed": spec["seed"],
            "file": glb_path.name,
            "sha256": hashlib.sha256(payload).hexdigest(),
            "bytes": len(payload),
            "units": spec["units"],
            "origin": spec["origin"],
            "bounds_m": bounds,
            "budget": budget,
            "metrics": metrics,
            "textures": textures or [],
            "lods": lods or [],
        }
        staged_manifest = staged / manifest_path.name
        staged_manifest.write_text(json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
                                   encoding="utf-8")
        target.replace(glb_path)
        staged_manifest.replace(manifest_path)
    print(json.dumps(metrics, sort_keys=True))
    return manifest


def prepare_cli(generator_name, argv=None):
    argv = sys.argv if argv is None else argv
    args = argv[argv.index("--") + 1:] if "--" in argv else argv[1:]
    if len(args) != 4:
        raise SystemExit("usage: blender ... -- <spec.json> <output.glb> <manifest.json> <textures_dir>")
    spec_path = Path(args[0]).resolve()
    glb_path = Path(args[1]).resolve()
    manifest_path = Path(args[2]).resolve()
    textures_dir = Path(args[3]).resolve()
    cwd = Path.cwd().resolve()
    try:
        source_rel = spec_path.relative_to(cwd).as_posix()
    except ValueError as exc:
        raise SystemExit(f"spec must be inside the repository working directory: {spec_path}") from exc
    spec, spec_sha256 = read_spec(spec_path)
    require_keys(spec, ["id", "display_name", "category", "version", "seed", "purpose", "generator",
                        "rights", "units", "origin", "palette", "geometry", "budget"], spec_path.name)
    if spec["generator"] != generator_name:
        raise SystemExit(f"{spec_path}: generator is {spec['generator']!r}, expected {generator_name!r}")
    if spec["units"] != "m":
        raise SystemExit(f"{spec_path}: units must be metres")
    if spec["id"] != "asset." + spec_path.stem:
        raise SystemExit(f"{spec_path}: id {spec['id']!r} must match file name")
    spec["_source_rel"] = source_rel
    if source_rel != f"production/art/assets/{spec_path.name}":
        raise SystemExit(f"{spec_path}: spec must live under production/art/assets/")
    if not textures_dir.is_dir():
        raise SystemExit(f"textures directory does not exist: {textures_dir}")
    return spec, spec_sha256, glb_path, manifest_path, textures_dir


def fresh_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.fps = 30
    return scene
