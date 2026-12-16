"""Validate the Nightfall candidate asset ledger and emit build manifests."""

import hashlib
import json
import struct
import tempfile
from pathlib import Path, PurePosixPath

MANIFEST_SCHEMA = 1
HEX_DIGITS = set("0123456789abcdef")


class AssetError(ValueError):
    pass


def _unique_properties(pairs):
    data = {}
    for key, value in pairs:
        if key in data:
            raise AssetError(f"duplicate JSON property: {key}")
        data[key] = value
    return data


def read_json(path):
    path = Path(path)
    try:
        return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_unique_properties)
    except (OSError, ValueError) as exc:
        raise AssetError(f"{path}: {exc}") from exc


def file_sha256(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def _is_sha256(value):
    return isinstance(value, str) and len(value) == 64 and set(value) <= HEX_DIGITS


def _identifier(value):
    return isinstance(value, str) and value[:1].isalnum() and all(c.isalnum() or c in "._-" for c in value)


def _safe_relative(value):
    if not isinstance(value, str) or not value:
        return False
    path = PurePosixPath(value)
    return not path.is_absolute() and ".." not in path.parts and str(path) == value


def _is_positive_int(value):
    return isinstance(value, int) and not isinstance(value, bool) and value > 0


def _is_non_negative_int(value):
    return isinstance(value, int) and not isinstance(value, bool) and value >= 0


def parse_glb(path):
    path = Path(path)
    try:
        data = path.read_bytes()
    except OSError as exc:
        raise AssetError(f"{path}: {exc}") from exc
    if len(data) < 20:
        raise AssetError(f"{path}: truncated GLB header")
    magic, version, length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2:
        raise AssetError(f"{path}: invalid GLB header")
    if length != len(data):
        raise AssetError(f"{path}: GLB length mismatch")

    document = None
    offset = 12
    while offset < len(data):
        if offset + 8 > len(data):
            raise AssetError(f"{path}: truncated GLB chunk header")
        chunk_length, chunk_type = struct.unpack_from("<II", data, offset)
        offset += 8
        if offset + chunk_length > len(data):
            raise AssetError(f"{path}: truncated GLB chunk")
        chunk = data[offset:offset + chunk_length]
        offset += chunk_length
        if chunk_type == 0x4E4F534A and document is None:
            try:
                document = json.loads(chunk.decode("utf-8"))
            except (UnicodeDecodeError, ValueError) as exc:
                raise AssetError(f"{path}: invalid JSON chunk: {exc}") from exc
    if not isinstance(document, dict):
        raise AssetError(f"{path}: missing JSON chunk")
    version_text = str(document.get("asset", {}).get("version", ""))
    if version_text != "2.0":
        raise AssetError(f"{path}: unsupported glTF version {version_text!r}")

    accessors = document.get("accessors", [])
    meshes = document.get("meshes", [])
    if not isinstance(accessors, list) or not isinstance(meshes, list) or not meshes:
        raise AssetError(f"{path}: empty or invalid glTF meshes")
    triangles = 0
    primitives = 0
    for mesh_index, mesh in enumerate(meshes):
        mesh_primitives = mesh.get("primitives", []) if isinstance(mesh, dict) else []
        if not isinstance(mesh_primitives, list) or not mesh_primitives:
            raise AssetError(f"{path}: mesh {mesh_index} has no primitives")
        for primitive_index, primitive in enumerate(mesh_primitives):
            primitives += 1
            if not isinstance(primitive, dict):
                raise AssetError(f"{path}: invalid primitive {mesh_index}:{primitive_index}")
            if primitive.get("mode", 4) != 4:
                raise AssetError(f"{path}: primitive {mesh_index}:{primitive_index} is not triangles")
            if "indices" in primitive:
                index = primitive["indices"]
            else:
                index = primitive.get("attributes", {}).get("POSITION")
            if not isinstance(index, int) or not 0 <= index < len(accessors):
                raise AssetError(f"{path}: primitive {mesh_index}:{primitive_index} missing accessor")
            accessor = accessors[index]
            count = accessor.get("count") if isinstance(accessor, dict) else None
            if not _is_positive_int(count) or count % 3:
                raise AssetError(f"{path}: primitive {mesh_index}:{primitive_index} invalid vertex count")
            triangles += count // 3

    materials = document.get("materials", [])
    if not isinstance(materials, list):
        raise AssetError(f"{path}: invalid glTF materials")
    material_names = []
    for material in materials:
        name = material.get("name") if isinstance(material, dict) else None
        if not isinstance(name, str) or not name:
            raise AssetError(f"{path}: unnamed glTF material")
        material_names.append(name)
    if len(set(material_names)) != len(material_names):
        raise AssetError(f"{path}: duplicate glTF material name")
    nodes = document.get("nodes", [])
    if not isinstance(nodes, list):
        raise AssetError(f"{path}: invalid glTF nodes")
    return {
        "version": version_text,
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "triangles": triangles,
        "meshes": len(meshes),
        "nodes": len(nodes),
        "materials": len(material_names),
        "material_names": sorted(material_names),
        "primitives": primitives,
    }


def _validate_spec(spec, label="asset spec"):
    if not isinstance(spec, dict):
        raise AssetError(f"{label}: expected object")
    if spec.get("schema_version") != MANIFEST_SCHEMA:
        raise AssetError(f"{label}: unsupported schema_version")
    for key in ("generator", "status", "rights"):
        if not isinstance(spec.get(key), str) or not spec[key]:
            raise AssetError(f"{label}: missing {key}")
    seeds = spec.get("seeds")
    if not isinstance(seeds, dict) or not seeds or any(
            not isinstance(key, str) or not key or not isinstance(value, int) or isinstance(value, bool)
            for key, value in seeds.items()):
        raise AssetError(f"{label}: invalid seeds")
    sources = spec.get("sources")
    if not isinstance(sources, list) or not sources or len(set(sources)) != len(sources):
        raise AssetError(f"{label}: invalid sources")
    for source in sources:
        if not _safe_relative(source):
            raise AssetError(f"{label}: unsafe source path {source!r}")
    components = spec.get("components")
    if not isinstance(components, dict) or not components:
        raise AssetError(f"{label}: missing components")
    for component_id, component in components.items():
        if not _identifier(component_id):
            raise AssetError(f"{label}: invalid component id {component_id!r}")
        if not isinstance(component, dict) or not isinstance(component.get("kind"), str) or not component["kind"]:
            raise AssetError(f"{label}: component {component_id} missing kind")
        prefixes = component.get("group_prefixes")
        if not isinstance(prefixes, list) or not prefixes or len(set(prefixes)) != len(prefixes) or any(
                not isinstance(prefix, str) or not prefix for prefix in prefixes):
            raise AssetError(f"{label}: component {component_id} has invalid group_prefixes")
        budget = component.get("budget")
        if not isinstance(budget, dict) or set(budget) != {"triangles", "materials"} or any(
                not _is_positive_int(value) for value in budget.values()):
            raise AssetError(f"{label}: component {component_id} has invalid budget")
    bundles = spec.get("bundles")
    if not isinstance(bundles, dict) or not bundles:
        raise AssetError(f"{label}: missing bundles")
    seen_ids = set()
    for mode, bundle in bundles.items():
        if not _identifier(mode) or not isinstance(bundle, dict):
            raise AssetError(f"{label}: invalid bundle {mode!r}")
        asset_id = bundle.get("id")
        if not _identifier(asset_id) or asset_id != asset_id.strip() or asset_id in seen_ids:
            raise AssetError(f"{label}: invalid or duplicate bundle id for {mode}")
        seen_ids.add(asset_id)
        args = bundle.get("args")
        if not isinstance(args, list) or any(not isinstance(arg, str) or not arg.startswith("--") for arg in args):
            raise AssetError(f"{label}: bundle {mode} has invalid args")
        artifact = bundle.get("artifact")
        if not isinstance(artifact, str) or not artifact.endswith(".glb") or Path(artifact).name != artifact:
            raise AssetError(f"{label}: bundle {mode} has invalid artifact")
        listed = bundle.get("components")
        if not isinstance(listed, list) or not listed or len(set(listed)) != len(listed):
            raise AssetError(f"{label}: bundle {mode} has invalid components")
        for component_id in listed:
            if component_id not in components:
                raise AssetError(f"{label}: bundle {mode} references unknown component {component_id}")
        budget = bundle.get("budget")
        if not isinstance(budget, dict) or set(budget) != {"triangles", "materials", "meshes", "bytes"} or any(
                not _is_positive_int(value) for value in budget.values()):
            raise AssetError(f"{label}: bundle {mode} has invalid budget")
    return spec


def load_spec(path):
    return _validate_spec(read_json(path), str(path))


def _matches(group, prefix):
    return group == prefix or group.startswith(prefix + "_")


def _validate_groups(groups, context):
    if not isinstance(groups, dict) or not groups:
        raise AssetError(f"{context}: groups must be a non-empty object")
    clean = {}
    for name, data in groups.items():
        if not isinstance(name, str) or not name:
            raise AssetError(f"{context}: invalid group name {name!r}")
        if not isinstance(data, dict):
            raise AssetError(f"{context}: group {name} must be an object")
        if not _is_positive_int(data.get("meshes")) or not _is_positive_int(data.get("triangles")):
            raise AssetError(f"{context}: group {name} needs positive meshes and triangles")
        materials = data.get("materials")
        if not isinstance(materials, list) or not materials or len(set(materials)) != len(materials) or any(
                not isinstance(material, str) or not material for material in materials):
            raise AssetError(f"{context}: group {name} has invalid materials")
        if materials != sorted(materials):
            raise AssetError(f"{context}: group {name} materials must be sorted")
        clean[name] = {"meshes": data["meshes"], "triangles": data["triangles"],
                       "materials": list(materials)}
    return clean


def _check_budget(label, metrics, budget):
    for key, limit in budget.items():
        if key not in metrics:
            continue
        value = metrics[key]
        if value > limit:
            raise AssetError(f"{label} {key} {value} exceeds budget {limit}")


def _expected_bundle(spec, bundle_key, groups):
    bundle = spec["bundles"][bundle_key]
    components = spec["components"]
    owners = {}
    expected_components = []
    for component_id in bundle["components"]:
        component = components[component_id]
        matched = sorted(name for name in groups
                         if any(_matches(name, prefix) for prefix in component["group_prefixes"]))
        if not matched:
            raise AssetError(f"{bundle['id']}: component {component_id} matched no groups")
        for name in matched:
            if name in owners:
                raise AssetError(f"{bundle['id']}: group {name} matches {owners[name]} and {component_id}")
            owners[name] = component_id
        material_names = sorted({material for name in matched for material in groups[name]["materials"]})
        metrics = {
            "triangles": sum(groups[name]["triangles"] for name in matched),
            "materials": len(material_names),
        }
        _check_budget(component_id, metrics, component["budget"])
        expected_components.append({
            "id": component_id,
            "kind": component["kind"],
            "groups": matched,
            "metrics": metrics,
            "budget": dict(component["budget"]),
        })
    unclaimed = sorted(set(groups) - set(owners))
    if unclaimed:
        raise AssetError(f"{bundle['id']}: unexpected groups {unclaimed}")
    all_materials = sorted({material for name in groups for material in groups[name]["materials"]})
    metrics = {
        "triangles": sum(data["triangles"] for data in groups.values()),
        "meshes": sum(data["meshes"] for data in groups.values()),
        "materials": len(all_materials),
    }
    _check_budget(bundle["id"], metrics, bundle["budget"])
    return expected_components, metrics, all_materials


def _validate_artifact(manifest, bundle, expected_materials, base_dir):
    artifact = manifest.get("artifact")
    if not isinstance(artifact, dict) or artifact.get("file") != bundle["artifact"]:
        raise AssetError(f"{bundle['id']}: invalid artifact entry")
    if not _is_sha256(artifact.get("sha256")) or not _is_positive_int(artifact.get("bytes")):
        raise AssetError(f"{bundle['id']}: invalid artifact checksum or size")
    gltf = artifact.get("gltf")
    if not isinstance(gltf, dict):
        raise AssetError(f"{bundle['id']}: missing glTF summary")
    if gltf.get("version") != "2.0":
        raise AssetError(f"{bundle['id']}: unsupported glTF version {gltf.get('version')!r}")
    for key in ("triangles", "meshes", "materials", "primitives"):
        if not _is_positive_int(gltf.get(key)):
            raise AssetError(f"{bundle['id']}: invalid glTF {key}")
    if not _is_non_negative_int(gltf.get("nodes")):
        raise AssetError(f"{bundle['id']}: invalid glTF nodes")
    if gltf.get("material_names") != expected_materials:
        raise AssetError(f"{bundle['id']}: glTF materials do not match group materials")
    if gltf["triangles"] != manifest["metrics"]["triangles"] or gltf["meshes"] != manifest["metrics"]["meshes"]:
        raise AssetError(f"{bundle['id']}: glTF geometry does not match group metrics")
    if gltf["materials"] != len(expected_materials):
        raise AssetError(f"{bundle['id']}: glTF material count mismatch")
    if gltf["primitives"] != gltf["meshes"]:
        raise AssetError(f"{bundle['id']}: expected one triangle primitive per mesh")
    if base_dir is not None:
        path = Path(base_dir) / artifact["file"]
        actual = parse_glb(path)
        if actual["bytes"] != artifact["bytes"] or actual["sha256"] != artifact["sha256"]:
            raise AssetError(f"{path}: artifact bytes or checksum do not match manifest")
        for key in ("version", "triangles", "meshes", "nodes", "materials", "material_names", "primitives"):
            if actual[key] != gltf.get(key):
                raise AssetError(f"{path}: glTF {key} does not match manifest")
    return artifact


def validate_manifest(spec, manifest, base_dir=None, repo_root=None):
    _validate_spec(spec)
    if not isinstance(manifest, dict):
        raise AssetError("manifest: expected object")
    if manifest.get("schema_version") != MANIFEST_SCHEMA:
        raise AssetError("manifest: unsupported schema_version")
    mode = manifest.get("mode")
    if mode not in spec["bundles"]:
        raise AssetError(f"manifest: unknown mode {mode!r}")
    bundle = spec["bundles"][mode]
    if manifest.get("asset_id") != bundle["id"]:
        raise AssetError(f"manifest: asset_id does not match bundle {bundle['id']}")
    for key in ("status", "rights"):
        if manifest.get(key) != spec[key]:
            raise AssetError(f"manifest: {key} does not match spec")
    if not isinstance(manifest.get("tool"), str) or not manifest["tool"]:
        raise AssetError("manifest: missing tool")
    generator = manifest.get("generator")
    if not isinstance(generator, dict) or generator.get("path") != spec["generator"] or \
            generator.get("args") != bundle["args"] or generator.get("seeds") != spec["seeds"]:
        raise AssetError("manifest: generator does not match spec")
    sources = manifest.get("sources")
    if not isinstance(sources, list) or len(sources) != len(spec["sources"]):
        raise AssetError("manifest: sources do not match spec")
    for entry, expected_path in zip(sources, spec["sources"]):
        if not isinstance(entry, dict) or entry.get("path") != expected_path or not _is_sha256(entry.get("sha256")):
            raise AssetError(f"manifest: invalid source entry for {expected_path}")
        if repo_root is not None:
            path = Path(repo_root) / expected_path
            if not path.is_file() or file_sha256(path) != entry["sha256"]:
                raise AssetError(f"manifest: source hash mismatch for {path}")
    groups = _validate_groups(manifest.get("groups"), f"{bundle['id']}")
    expected_components, expected_metrics, all_materials = _expected_bundle(spec, mode, groups)
    if manifest.get("components") != expected_components:
        raise AssetError(f"{bundle['id']}: components do not match spec and groups")
    artifact = _validate_artifact(manifest, bundle, all_materials, base_dir)
    expected_metrics = dict(expected_metrics, bytes=artifact["bytes"])
    metrics = manifest.get("metrics")
    if not isinstance(metrics, dict) or set(metrics) != set(expected_metrics) or any(
            metrics[key] != expected_metrics[key] for key in expected_metrics):
        raise AssetError(f"{bundle['id']}: metrics do not match groups and artifact")
    if manifest.get("budget") != bundle["budget"]:
        raise AssetError(f"{bundle['id']}: budget does not match spec")
    _check_budget(bundle["id"], metrics, bundle["budget"])
    return manifest


def build_manifest(spec, bundle_key, args, tool, repo_root, groups, glb_path):
    _validate_spec(spec)
    if bundle_key not in spec["bundles"]:
        raise AssetError(f"unknown bundle {bundle_key!r}")
    bundle = spec["bundles"][bundle_key]
    if list(args) != bundle["args"]:
        raise AssetError(f"{bundle['id']}: generator args {list(args)!r} do not match spec {bundle['args']!r}")
    glb_path = Path(glb_path)
    if glb_path.name != bundle["artifact"]:
        raise AssetError(f"{bundle['id']}: expected {bundle['artifact']}, got {glb_path.name}")
    clean_groups = _validate_groups(groups, f"{bundle['id']} build")
    expected_components, expected_metrics, all_materials = _expected_bundle(spec, bundle_key, clean_groups)
    glb = parse_glb(glb_path)
    metrics = dict(expected_metrics, bytes=glb["bytes"])
    _check_budget(bundle["id"], metrics, bundle["budget"])
    if glb["triangles"] != metrics["triangles"] or glb["meshes"] != metrics["meshes"] or \
            glb["materials"] != metrics["materials"] or glb["material_names"] != all_materials or \
            glb["primitives"] != glb["meshes"]:
        raise AssetError(f"{bundle['id']}: exported GLB does not match authored groups")
    sources = []
    for relative in spec["sources"]:
        path = Path(repo_root) / relative
        if not path.is_file():
            raise AssetError(f"missing source {path}")
        sources.append({"path": relative, "sha256": file_sha256(path)})
    manifest = {
        "schema_version": MANIFEST_SCHEMA,
        "asset_id": bundle["id"],
        "mode": bundle_key,
        "status": spec["status"],
        "rights": spec["rights"],
        "tool": tool,
        "generator": {"path": spec["generator"], "args": list(bundle["args"]), "seeds": dict(spec["seeds"])},
        "sources": sources,
        "groups": clean_groups,
        "components": expected_components,
        "metrics": metrics,
        "budget": dict(bundle["budget"]),
        "artifact": {
            "file": glb_path.name,
            "sha256": glb["sha256"],
            "bytes": glb["bytes"],
            "gltf": {
                "version": glb["version"],
                "triangles": glb["triangles"],
                "meshes": glb["meshes"],
                "nodes": glb["nodes"],
                "materials": glb["materials"],
                "material_names": glb["material_names"],
                "primitives": glb["primitives"],
            },
        },
    }
    validate_manifest(spec, manifest, base_dir=glb_path.parent, repo_root=repo_root)
    return manifest


def write_manifest(path, manifest):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    payload = (json.dumps(manifest, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode("utf-8")
    with tempfile.TemporaryDirectory(dir=path.parent) as staging:
        temporary = Path(staging) / path.name
        temporary.write_bytes(payload)
        temporary.replace(path)
