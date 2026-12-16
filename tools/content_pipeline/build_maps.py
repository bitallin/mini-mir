"""Validate authoring data and compile separate client and server map bundles."""

import argparse
import hashlib
import json
import tempfile
from pathlib import Path

from jsonschema import Draft202012Validator
from jsonschema.exceptions import SchemaError, ValidationError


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
        return json.loads(
            path.read_text(encoding="utf-8"),
            object_pairs_hook=unique_properties,
            parse_constant=invalid_constant,
        )
    except ValueError as exc:
        raise ValueError(f"{path}: {exc}") from exc


def json_bytes(data):
    return (json.dumps(data, ensure_ascii=False, sort_keys=True, indent=2, allow_nan=False) + "\n").encode("utf-8")


def write_bundle(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as staging:
        tmp = Path(staging) / path.name
        tmp.write_bytes(json_bytes(data))
        tmp.replace(path)


def compile_maps(schema_path, source, manifest_path, asset_dir):
    schema = read_json(schema_path)
    Draft202012Validator.check_schema(schema)
    validator = Draft202012Validator(schema)

    asset = read_json(manifest_path)
    filename = asset["file"]
    if Path(filename).name != filename or not filename.endswith(".glb"):
        raise ValueError(f"{manifest_path}: invalid asset filename {filename!r}")
    digest = hashlib.sha256((asset_dir / filename).read_bytes()).hexdigest()
    if digest != asset["sha256"]:
        raise ValueError(f"{filename}: GLB does not match its asset manifest")

    client_maps = {}
    server_maps = {}
    for path in sorted(source.glob("*.json")):
        record = read_json(path)
        try:
            validator.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        key = record["id"]
        if key in server_maps:
            raise ValueError(f"{path}: duplicate ContentID {key}")
        if record["preview_asset"] != asset["id"]:
            raise ValueError(f"{path}: missing asset {record['preview_asset']}")
        if any(2 * abs(coord) >= extent for coord, extent in zip(record["spawn_xz_m"], record["bounds_m"], strict=True)):
            raise ValueError(f"{path}: spawn must be inside centered map bounds")

        client_maps[key] = {
            "display_name": record["display_name"],
            "preview_asset": f"res://assets/generated/{filename}",
        }
        server_maps[key] = {
            "bounds_m": record["bounds_m"],
            "interest_radius_m": record["interest_radius_m"],
            "spawn_xz_m": record["spawn_xz_m"],
        }
    if not server_maps:
        raise ValueError(f"{source}: no map definitions")

    version = hashlib.sha256(json_bytes({
        "schema_version": 1,
        "client": client_maps,
        "server": server_maps,
        "asset_sha256": digest,
    })).hexdigest()
    header = {"schema_version": 1, "content_version": version}
    return {**header, "maps": client_maps}, {**header, "maps": server_maps}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("schema", type=Path)
    parser.add_argument("source", type=Path)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("asset_dir", type=Path)
    parser.add_argument("client_output", type=Path)
    parser.add_argument("server_output", type=Path)
    args = parser.parse_args()

    try:
        client, server = compile_maps(args.schema, args.source, args.manifest, args.asset_dir)
        write_bundle(args.client_output, client)
        write_bundle(args.server_output, server)
    except (KeyError, OSError, ValueError, SchemaError) as exc:
        parser.exit(1, f"Content build failed: {exc}\n")
    print(f"Compiled {len(client['maps'])} map(s), version {client['content_version']}")


if __name__ == "__main__":
    main()
