"""Validate Phase 2 asset registrations, manifests and compiled catalog views."""

import hashlib
import json
import shutil
import struct
import tempfile
from pathlib import Path

from jsonschema import Draft202012Validator
from jsonschema.exceptions import SchemaError, ValidationError

import textures

REQUIRED_SOURCE_PREFIX = "production/art/assets/"


def unique_properties(pairs):
    properties = {}
    for key, value in pairs:
        if key in properties:
            raise ValueError(f"duplicate JSON property: {key}")
        properties[key] = value
    return properties


def invalid_constant(token):
    raise ValueError(f"non-JSON constant: {token}")


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"),
                          object_pairs_hook=unique_properties, parse_constant=invalid_constant)
    except ValueError as exc:
        raise ValueError(f"{path}: {exc}") from exc


def json_bytes(data):
    return (json.dumps(data, ensure_ascii=False, sort_keys=True, indent=2, allow_nan=False) + "\n").encode("utf-8")


def write_atomic(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as staging:
        temporary = Path(staging) / path.name
        temporary.write_bytes(payload)
        temporary.replace(path)


def load_schema(path):
    schema = read_json(path)
    try:
        Draft202012Validator.check_schema(schema)
    except SchemaError as exc:
        raise ValueError(f"{path}: {exc.message}") from exc
    return Draft202012Validator(schema)


def load_registry(repo_root):
    repo_root = Path(repo_root).resolve()
    validator = load_schema(repo_root / "shared/schemas/asset.schema.json")
    texture_specs = textures.load_texture_specs(repo_root)
    registry_dir = repo_root / "content/assets"
    entries = {}
    models = set()
    manifests = set()
    for path in sorted(registry_dir.glob("*.json")):
        record = read_json(path)
        try:
            validator.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        key = record["id"]
        if key in entries:
            raise ValueError(f"{path}: duplicate asset ID {key}")
        if record["id"] != "asset." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        for field in ("generator", "source"):
            target = repo_root / record[field]
            if not target.is_file():
                raise ValueError(f"{path}: {field} does not exist: {record[field]}")
        if not record["source"].startswith(REQUIRED_SOURCE_PREFIX):
            raise ValueError(f"{path}: source must live under {REQUIRED_SOURCE_PREFIX}")
        if not (repo_root / record["texture_spec"]).is_file():
            raise ValueError(f"{path}: texture_spec does not exist: {record['texture_spec']}")
        if not (repo_root / record["preview"]).is_file():
            raise ValueError(f"{path}: preview does not exist: {record['preview']}")
        if key not in texture_specs:
            raise ValueError(f"{path}: no texture specification for {key}")
        actual_texture_spec = texture_specs[key]["path"].resolve().relative_to(repo_root).as_posix()
        if record["texture_spec"] != actual_texture_spec:
            raise ValueError(f"{path}: texture_spec must be {actual_texture_spec}")
        if record["model"] in models:
            raise ValueError(f"{path}: duplicate model file {record['model']}")
        if record["manifest"] in manifests:
            raise ValueError(f"{path}: duplicate manifest file {record['manifest']}")
        models.add(record["model"])
        manifests.add(record["manifest"])
        if record["review"]["status"] == "approved" and (
                not record["review"]["reviewer"] or not record["review"]["date"]):
            raise ValueError(f"{path}: approved assets need a reviewer and date")
        if record.get("attachments") and record["category"] != "character":
            raise ValueError(f"{path}: only characters may declare attachments")
        if record["category"] == "character" and record.get("attachments"):
            fits = set()
            defaults = {}
            sockets = set()
            for item in record["attachments"]:
                fit_key = (item["socket"], item["asset"])
                if fit_key in fits:
                    raise ValueError(f"{path}: duplicate attachment fit {item['asset']} on {item['socket']}")
                fits.add(fit_key)
                sockets.add(item["socket"])
                if item.get("default", False):
                    if item["socket"] in defaults:
                        raise ValueError(f"{path}: duplicate default attachment for socket {item['socket']}")
                    defaults[item["socket"]] = item["asset"]
            for socket in sorted(sockets):
                if socket not in defaults:
                    raise ValueError(f"{path}: attachment socket {socket} needs a default fit")
        entries[key] = record
    if not entries:
        raise ValueError(f"{registry_dir}: no asset registrations")
    return entries


def expected_origin(category):
    return {"character": "feet_between", "monster": "feet_between", "equipment": "grip",
            "gear": "character_space", "environment": "base_center", "feedback": "base_center"}[category]


def load_spec(repo_root, entry):
    repo_root = Path(repo_root).resolve()
    spec_path = repo_root / entry["source"]
    raw = spec_path.read_bytes()
    spec = read_json(spec_path)
    for field in ("id", "display_name", "category", "version", "origin", "units"):
        if spec.get(field) != entry[field]:
            raise ValueError(f"{spec_path}: {field} does not match its registry entry")
    if Path(entry["generator"]).stem != spec.get("generator"):
        raise ValueError(f"{spec_path}: generator does not match registry entry")
    if entry["origin"] != expected_origin(entry["category"]):
        raise ValueError(f"{spec_path}: category {entry['category']} must use origin {expected_origin(entry['category'])}")
    if not isinstance(spec.get("budget"), dict) or not spec["budget"]:
        raise ValueError(f"{spec_path}: budget is missing")
    if not isinstance(spec.get("palette"), dict) or not spec["palette"]:
        raise ValueError(f"{spec_path}: palette is missing")
    if "geometry" not in spec or "seed" not in spec:
        raise ValueError(f"{spec_path}: geometry or seed is missing")
    return spec, hashlib.sha256(raw).hexdigest()


def glb_json_chunk(path):
    data = Path(path).read_bytes()
    if len(data) < 20 or data[:4] != b"glTF":
        raise ValueError(f"{path}: not a binary GLB")
    _, version, length = struct.unpack_from("<4sII", data, 0)
    if version != 2 or length != len(data):
        raise ValueError(f"{path}: invalid GLB header or length")
    chunk_length, chunk_type = struct.unpack_from("<II", data, 12)
    if chunk_type != 0x4E4F534A or 20 + chunk_length > len(data):
        raise ValueError(f"{path}: missing JSON chunk")
    try:
        return json.loads(data[20:20 + chunk_length].decode("utf-8")), data
    except (UnicodeDecodeError, ValueError) as exc:
        raise ValueError(f"{path}: invalid GLB JSON chunk: {exc}") from exc


def check_origin(manifest, spec):
    bounds = manifest["bounds_m"]
    low, high = bounds["min"][1], bounds["max"][1]
    origin = manifest["origin"]
    if origin == "feet_between":
        if abs(low) > 0.005:
            raise ValueError(f"{manifest['id']}: feet must sit on y=0")
        height = spec.get("geometry", {}).get("height_m")
        if height is not None and abs((high - low) - height) > 0.12:
            raise ValueError(f"{manifest['id']}: height does not match authored height")
    elif origin == "grip":
        if not low < -0.5 < high or high < 0.8 or not manifest["metrics"].get("grip_at_origin"):
            raise ValueError(f"{manifest['id']}: grip origin is not inside the weapon")
    elif origin == "base_center":
        if abs(low) > 0.005:
            raise ValueError(f"{manifest['id']}: base must sit on y=0")
        if abs(bounds["min"][0] + bounds["max"][0]) > 0.03:
            raise ValueError(f"{manifest['id']}: base origin must be centred on x")
        if abs(bounds["min"][2] + bounds["max"][2]) > 0.2:
            raise ValueError(f"{manifest['id']}: base origin must be centred through the depth")
    elif origin == "character_space":
        if low < -0.05 or high > 2.2:
            raise ValueError(f"{manifest['id']}: character-space gear must fit the 0-2.2 m body envelope")
        if bounds["min"][0] < -1.0 or bounds["max"][0] > 1.0:
            raise ValueError(f"{manifest['id']}: character-space gear exceeds body width")
        if bounds["min"][2] < -1.0 or bounds["max"][2] > 1.0:
            raise ValueError(f"{manifest['id']}: character-space gear exceeds body depth")


def check_collision(manifest, spec):
    metrics = manifest["metrics"]
    collision = metrics.get("collision")
    if not isinstance(collision, list) or not collision:
        raise ValueError(f"{manifest['id']}: environment kit has no collision proxies")
    bounds = manifest["bounds_m"]
    names = set()
    blocking = []
    for proxy in collision:
        if proxy["name"] in names:
            raise ValueError(f"{manifest['id']}: duplicate collision proxy {proxy['name']}")
        names.add(proxy["name"])
        low = [c - s * 0.5 for c, s in zip(proxy["center_m"], proxy["size_m"], strict=True)]
        high = [c + s * 0.5 for c, s in zip(proxy["center_m"], proxy["size_m"], strict=True)]
        for axis in range(3):
            if low[axis] < bounds["min"][axis] - 0.03 or high[axis] > bounds["max"][axis] + 0.03:
                raise ValueError(f"{manifest['id']}: collision proxy {proxy['name']} exceeds mesh bounds")
        if proxy["purpose"] == "blocking":
            blocking.append(proxy)
        elif proxy["purpose"] == "overhead":
            if low[1] < spec["geometry"].get("post_height_m", 0) - 0.05:
                raise ValueError(f"{manifest['id']}: overhead proxy {proxy['name']} blocks headroom")
        else:
            raise ValueError(f"{manifest['id']}: unsupported collision purpose {proxy['purpose']}")
    left = [p for p in blocking if p["center_m"][0] < 0]
    right = [p for p in blocking if p["center_m"][0] > 0]
    if not left or not right:
        raise ValueError(f"{manifest['id']}: blocking proxies must flank the passage")
    gap = (min(p["center_m"][0] - p["size_m"][0] * 0.5 for p in right)
           - max(p["center_m"][0] + p["size_m"][0] * 0.5 for p in left))
    clearance = metrics.get("passage_clearance_m")
    minimum = spec["geometry"].get("min_passage_m")
    if clearance is None or minimum is None:
        raise ValueError(f"{manifest['id']}: passage clearance metadata is missing")
    if abs(gap - clearance) > 1e-4 or clearance < minimum - 1e-6:
        raise ValueError(f"{manifest['id']}: passage clearance {clearance} m is below {minimum} m")


def validate_textures(entry, manifest, document, glb_path):
    repo_root = Path(entry["_repo_root"])
    texture_spec = textures.read_json(repo_root / entry["texture_spec"])
    if texture_spec["asset"] != entry["id"]:
        raise ValueError(f"{entry['texture_spec']}: asset id mismatch")
    spec_entries = {item["name"]: item for item in texture_spec["textures"]}
    manifest_entries = {item["name"]: item for item in manifest["textures"]}
    if set(spec_entries) != set(manifest_entries):
        raise ValueError(f"{entry['manifest']}: textures do not match the texture specification")
    material_names = {material.get("name") for material in document.get("materials", [])}
    textures_dir = Path(glb_path).parent.parent / "textures"
    albedo_materials = set()
    orm_materials = set()
    max_px = manifest["budget"].get("texture_max_px")
    for name, record in sorted(manifest_entries.items()):
        expected = spec_entries[name]
        for field in ("material", "map", "width", "height", "color_space", "channels"):
            if record[field] != expected[field]:
                raise ValueError(f"{entry['manifest']}: texture {name} field {field} differs from its spec")
        if max_px is not None and max(record["width"], record["height"]) > max_px:
            raise ValueError(f"{entry['manifest']}: texture {name} exceeds texture_max_px {max_px}")
        expected_space = "srgb" if record["map"] == "albedo" else "linear"
        if record["color_space"] != expected_space:
            raise ValueError(f"{entry['manifest']}: texture {name} has wrong colour space")
        if record["material"] not in material_names:
            raise ValueError(f"{entry['manifest']}: texture {name} references unknown material {record['material']}")
        source_path = textures_dir / name
        if not source_path.is_file():
            raise ValueError(f"{entry['manifest']}: staged texture file is missing: {name}")
        payload = source_path.read_bytes()
        if hashlib.sha256(payload).hexdigest() != record["sha256"] or len(payload) != record["bytes"]:
            raise ValueError(f"{source_path}: texture does not match its manifest record")
        info = textures.png_info(payload)
        if (info["width"], info["height"], info["channels"]) != (record["width"], record["height"], record["channels"]):
            raise ValueError(f"{source_path}: PNG header does not match its manifest record")
        if record["map"] == "albedo":
            albedo_materials.add(record["material"])
        else:
            orm_materials.add(record["material"])
    if albedo_materials != material_names or orm_materials != material_names:
        raise ValueError(f"{entry['manifest']}: every material needs albedo and ORM textures")
    for material in document.get("materials", []):
        pbr = material.get("pbrMetallicRoughness", {})
        if "baseColorTexture" not in pbr or "metallicRoughnessTexture" not in pbr:
            raise ValueError(f"{entry['manifest']}: GLB material {material.get('name')} lacks textures")
    if len(document.get("images", [])) != len(manifest_entries):
        raise ValueError(f"{entry['manifest']}: GLB embedded image count does not match the manifest")


def validate_lods(entry, manifest, document):
    lods = manifest["lods"]
    levels = [lod["level"] for lod in lods]
    if levels != list(range(len(lods))) or lods[0]["level"] != 0:
        raise ValueError(f"{entry['manifest']}: LOD levels must be contiguous from zero")
    nodes = [lod["node"] for lod in lods]
    if len(set(nodes)) != len(nodes):
        raise ValueError(f"{entry['manifest']}: duplicate LOD node names")
    metrics = manifest["metrics"]
    if (lods[0]["triangles"], lods[0]["materials"]) != (metrics["triangles"], metrics["materials"]):
        raise ValueError(f"{entry['manifest']}: LOD0 does not match manifest metrics")
    if "vertices" in metrics and lods[0]["vertices"] != metrics["vertices"]:
        raise ValueError(f"{entry['manifest']}: LOD0 vertices do not match manifest metrics")
    if lods[0]["ratio"] != 1.0 or lods[0]["bounds_m"] != manifest["bounds_m"]:
        raise ValueError(f"{entry['manifest']}: LOD0 ratio or bounds do not match the manifest")
    budget_ratio = manifest["budget"].get("lod1_max_ratio")
    node_map = {node.get("name"): node for node in document.get("nodes", [])}
    meshes = document.get("meshes", [])
    for lod in lods[1:]:
        ratio = lod["triangles"] / lods[0]["triangles"]
        if abs(lod["ratio"] - ratio) > 1e-3 or lod["ratio"] <= 0 or lod["ratio"] > 1.0:
            raise ValueError(f"{entry['manifest']}: LOD{lod['level']} ratio is inconsistent")
        if budget_ratio is not None and lod["ratio"] > budget_ratio:
            raise ValueError(f"{entry['manifest']}: LOD{lod['level']} ratio {lod['ratio']:.3f} exceeds budget {budget_ratio}")
        if lod["materials"] != metrics["materials"]:
            raise ValueError(f"{entry['manifest']}: LOD{lod['level']} material count differs from LOD0")
        if lod["node"] not in node_map:
            raise ValueError(f"{entry['manifest']}: LOD node {lod['node']} is missing from the GLB")
        mesh_index = node_map[lod["node"]].get("mesh")
        if mesh_index is None or not 0 <= mesh_index < len(meshes):
            raise ValueError(f"{entry['manifest']}: LOD node {lod['node']} has no GLB mesh")
        if len(meshes[mesh_index].get("primitives", [])) != lod["materials"]:
            raise ValueError(f"{entry['manifest']}: LOD{lod['level']} primitive count differs from materials")
        for axis in range(3):
            low0, high0 = lods[0]["bounds_m"]["min"][axis], lods[0]["bounds_m"]["max"][axis]
            low1, high1 = lod["bounds_m"]["min"][axis], lod["bounds_m"]["max"][axis]
            if low1 > high1 or abs(low1 - low0) > 0.25 or abs(high1 - high0) > 0.25:
                raise ValueError(f"{entry['manifest']}: LOD{lod['level']} bounds diverge from LOD0")
    if len(meshes) < len(lods):
        raise ValueError(f"{entry['manifest']}: GLB has fewer meshes than LODs")


def validate_asset(entry, spec, manifest, glb_path, entries):
    validator = load_schema(Path(entry["_repo_root"]) / "shared/schemas/asset-manifest.schema.json")
    try:
        validator.validate(manifest)
    except ValidationError as exc:
        raise ValueError(f"{entry['manifest']}:{exc.json_path}: {exc.message}") from exc
    for field in ("id", "display_name", "category", "version"):
        if manifest[field] != entry[field]:
            raise ValueError(f"{entry['manifest']}: {field} does not match its registry entry")
    if manifest["source"]["path"] != entry["source"]:
        raise ValueError(f"{entry['manifest']}: source path mismatch")
    if manifest["source"]["sha256"] != spec["_sha256"]:
        raise ValueError(f"{entry['manifest']}: source changed since generation; rebuild the asset")
    if manifest["generator"] != entry["generator"]:
        raise ValueError(f"{entry['manifest']}: generator mismatch")
    if manifest["seed"] != spec["seed"]:
        raise ValueError(f"{entry['manifest']}: seed mismatch")
    if manifest["budget"] != spec["budget"]:
        raise ValueError(f"{entry['manifest']}: budget does not match the spec")
    if manifest["units"] != "m":
        raise ValueError(f"{entry['manifest']}: units must be metres")
    if manifest["origin"] != entry["origin"]:
        raise ValueError(f"{entry['manifest']}: origin mismatch")
    glb_path = Path(glb_path)
    if not glb_path.is_file():
        raise ValueError(f"{entry['manifest']}: GLB is missing")
    document, payload = glb_json_chunk(glb_path)
    digest = hashlib.sha256(payload).hexdigest()
    if len(payload) != manifest["bytes"] or digest != manifest["sha256"]:
        raise ValueError(f"{glb_path.name}: GLB does not match its manifest")
    metrics = manifest["metrics"]
    if metrics["bytes"] != manifest["bytes"]:
        raise ValueError(f"{entry['manifest']}: metrics.bytes mismatch")
    for key, limit in manifest["budget"].items():
        if key == "texture_max_px":
            actual = max(max(item["width"], item["height"]) for item in manifest["textures"])
            if not 0 < actual <= limit:
                raise ValueError(f"{entry['manifest']}: {key} {actual} exceeds budget {limit}")
        elif key == "lod1_max_ratio":
            if not manifest["lods"][1:]:
                raise ValueError(f"{entry['manifest']}: lod1_max_ratio needs LOD1")
            continue
        else:
            actual = metrics.get(key)
            if actual is None or not 0 < actual <= limit:
                raise ValueError(f"{entry['manifest']}: {key} {actual} exceeds budget {limit}")
    if "materials" in manifest["budget"]:
        glb_materials = len(document.get("materials", []))
        if glb_materials != metrics["materials"]:
            raise ValueError(f"{glb_path.name}: GLB material count {glb_materials} != manifest {metrics['materials']}")
    validate_textures(entry, manifest, document, glb_path)
    validate_lods(entry, manifest, document)
    check_origin(manifest, spec)

    category = entry["category"]
    if category in ("character", "monster"):
        sockets = manifest["metrics"].get("sockets", [])
        bone_names = manifest["metrics"].get("bone_names", [])
        if len(bone_names) != manifest["metrics"].get("bones"):
            raise ValueError(f"{entry['manifest']}: bone_names does not match bone count")
        if not set(spec.get("sockets", [])) <= set(sockets) or not set(sockets) <= set(bone_names):
            raise ValueError(f"{entry['manifest']}: sockets must be declared skeleton bones")
        animations = manifest["metrics"].get("animations", [])
        if set(animations) != set(spec.get("animations", {})):
            raise ValueError(f"{entry['manifest']}: exported animations do not match the spec")
        lengths = manifest["metrics"].get("action_lengths_s", {})
        if set(lengths) != set(animations):
            raise ValueError(f"{entry['manifest']}: action lengths must cover every exported animation")
        for name, action in spec.get("animations", {}).items():
            expected = action.get("frames", 0) / 30.0
            if expected <= 0 or abs(lengths.get(name, 0) - expected) > 0.02:
                raise ValueError(f"{entry['manifest']}: action {name} length does not match its frame count")
        for attachment in entry.get("attachments", []):
            if attachment["socket"] not in sockets:
                raise ValueError(f"{entry['source']}: attachment socket {attachment['socket']} is not exported")
    elif category == "equipment":
        if spec.get("attachment_socket") not in ("weapon_r", "weapon_l", "back"):
            raise ValueError(f"{entry['source']}: equipment needs a known attachment socket")
        referenced = any(
            attachment["asset"] == entry["id"]
            for other in entries.values() for attachment in other.get("attachments", []))
        if not referenced:
            raise ValueError(f"{entry['source']}: equipment is not attached by any character")
    elif category == "gear":
        if spec.get("slot") not in ("armor", "helmet", "necklace", "bracelet", "ring", "belt", "boots", "medal"):
            raise ValueError(f"{entry['source']}: gear needs a valid slot")
        if spec.get("attachment_socket") != "character_space":
            raise ValueError(f"{entry['source']}: gear must declare attachment_socket character_space")
    elif category == "environment":
        check_collision(manifest, spec)
    elif category == "feedback":
        pulse = spec.get("pulse", {})
        if not (0.4 <= pulse.get("period_s", 0) <= 4.0):
            raise ValueError(f"{entry['source']}: invalid feedback pulse")
    return document


def compile_catalog(records):
    client_assets = {}
    server_assets = {}
    fingerprints = {}
    for item in sorted(records, key=lambda record: record["entry"]["id"]):
        entry, spec, manifest, glb_path = item["entry"], item["spec"], item["manifest"], item["glb"]
        key = entry["id"]
        metrics = manifest["metrics"]
        client_view = {
            "display_name": entry["display_name"],
            "category": entry["category"],
            "version": entry["version"],
            "model": f"res://assets/generated/{manifest['file']}",
            "origin": manifest["origin"],
            "bounds_m": manifest["bounds_m"],
            "lods": [{"level": lod["level"], "node": lod["node"], "triangles": lod["triangles"]}
                     for lod in manifest["lods"]],
            "textures": [{"name": item["name"], "map": item["map"], "width": item["width"],
                          "height": item["height"], "color_space": item["color_space"]}
                         for item in manifest["textures"]],
        }
        if entry["category"] in ("character", "monster"):
            client_view["sockets"] = metrics.get("sockets", [])
            client_view["animations"] = metrics.get("animations", [])
            client_view["action_lengths_s"] = metrics.get("action_lengths_s", {})
        if entry["category"] == "character":
            client_view["attachments"] = entry.get("attachments", [])
        server_view = {
            "category": entry["category"],
            "version": entry["version"],
            "origin": manifest["origin"],
            "bounds_m": manifest["bounds_m"],
        }
        if entry["category"] == "environment":
            server_view["collision"] = metrics["collision"]
            server_view["passage_clearance_m"] = metrics["passage_clearance_m"]
        client_assets[key] = client_view
        server_assets[key] = server_view
        fingerprints[key] = manifest["sha256"]
    version = hashlib.sha256(json_bytes({
        "schema_version": 1, "client": client_assets, "server": server_assets, "models": fingerprints,
    })).hexdigest()
    client = {"schema_version": 1, "content_version": version, "assets": client_assets}
    server = {"schema_version": 1, "content_version": version, "assets": server_assets}
    return client, server


def validate_attachment_contracts(repo_root, entries):
    for entry in entries.values():
        for attachment in entry.get("attachments", []):
            target = entries.get(attachment["asset"])
            if target is None:
                raise ValueError(f"{entry['source']}: missing attachment asset {attachment['asset']}")
            if target["category"] != "equipment":
                raise ValueError(f"{entry['source']}: attachment {attachment['asset']} is not equipment")
            target_spec, _ = load_spec(repo_root, target)
            if target_spec.get("attachment_socket") != attachment["socket"]:
                raise ValueError(f"{entry['source']}: {attachment['asset']} does not accept socket {attachment['socket']}")


def validate_staging(repo_root, staging_dir):
    repo_root = Path(repo_root).resolve()
    staging_dir = Path(staging_dir).resolve()
    entries = load_registry(repo_root)
    validate_attachment_contracts(repo_root, entries)
    records = []
    for key in sorted(entries):
        entry = dict(entries[key])
        entry["_repo_root"] = str(repo_root)
        spec, spec_sha = load_spec(repo_root, entry)
        spec["_sha256"] = spec_sha
        manifest_path = staging_dir / "manifests" / entry["manifest"]
        if not manifest_path.is_file():
            raise ValueError(f"{manifest_path}: generated manifest is missing")
        manifest = read_json(manifest_path)
        glb_path = staging_dir / "glb" / entry["model"]
        validate_asset(entry, spec, manifest, glb_path, entries)
        records.append({"entry": entry, "spec": spec, "manifest": manifest, "glb": glb_path})
    return records


def publish(repo_root, staging_dir, out_dir, client_root, records):
    repo_root = Path(repo_root).resolve()
    staging_dir = Path(staging_dir).resolve()
    out_dir = Path(out_dir).resolve()
    client_root = Path(client_root).resolve()
    client_catalog, server_catalog = compile_catalog(records)
    client_assets_dir = client_root / "assets/generated"
    client_assets_dir.mkdir(parents=True, exist_ok=True)
    published = {}
    for item in records:
        entry, manifest, glb_path = item["entry"], item["manifest"], item["glb"]
        write_atomic(client_assets_dir / manifest["file"], glb_path.read_bytes())
        write_atomic(out_dir / "glb" / manifest["file"], glb_path.read_bytes())
        write_atomic(out_dir / "manifests" / entry["manifest"], json_bytes(manifest))
        for texture in manifest["textures"]:
            source = staging_dir / "textures" / texture["name"]
            write_atomic(out_dir / "textures" / texture["name"], source.read_bytes())
        published[entry["id"]] = {
            "category": entry["category"],
            "version": entry["version"],
            "source": entry["source"],
            "generator": entry["generator"],
            "model": manifest["file"],
            "sha256": manifest["sha256"],
            "bytes": manifest["bytes"],
            "budget": manifest["budget"],
            "metrics": manifest["metrics"],
            "bounds_m": manifest["bounds_m"],
            "origin": manifest["origin"],
            "lods": manifest["lods"],
            "textures": manifest["textures"],
        }
    write_atomic(out_dir / "asset-report.json", json_bytes({
        "schema_version": 1,
        "content_version": client_catalog["content_version"],
        "assets": published,
    }))
    write_atomic(Path(client_root) / "generated/assets.json", json_bytes(client_catalog))
    write_atomic(out_dir / "server-assets.json", json_bytes(server_catalog))
    return client_catalog, server_catalog, published
