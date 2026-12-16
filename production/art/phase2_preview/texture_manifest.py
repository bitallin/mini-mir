"""Validate Nightfall HUD texture provenance and packed WebP outputs."""

import hashlib
import json
import struct
from pathlib import Path, PurePosixPath

SCHEMA_VERSION = 1
HEX_DIGITS = set("0123456789abcdef")


class TextureError(ValueError):
    pass


def _unique_properties(pairs):
    data = {}
    for key, value in pairs:
        if key in data:
            raise TextureError(f"duplicate JSON property: {key}")
        data[key] = value
    return data


def read_json(path):
    path = Path(path)
    try:
        return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_unique_properties)
    except (OSError, ValueError) as exc:
        raise TextureError(f"{path}: {exc}") from exc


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


def _positive_int(value):
    return isinstance(value, int) and not isinstance(value, bool) and value > 0


def webp_size(data):
    if len(data) < 20 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        raise TextureError("not a WebP RIFF container")
    if struct.unpack_from("<I", data, 4)[0] + 8 != len(data):
        raise TextureError("WebP RIFF size mismatch")
    offset = 12
    dimensions = None
    while offset + 8 <= len(data):
        fourcc = data[offset:offset + 4]
        size = struct.unpack_from("<I", data, offset + 4)[0]
        start = offset + 8
        end = start + size
        if end > len(data):
            raise TextureError("truncated WebP chunk")
        payload = data[start:end]
        if fourcc == b"VP8 ":
            if len(payload) < 10 or payload[3:6] != b"\x9d\x01\x2a":
                raise TextureError("invalid VP8 keyframe")
            width = struct.unpack_from("<H", payload, 6)[0] & 0x3FFF
            height = struct.unpack_from("<H", payload, 8)[0] & 0x3FFF
            found = (width, height)
        elif fourcc == b"VP8L":
            if len(payload) < 5 or payload[0] != 0x2F:
                raise TextureError("invalid VP8L header")
            bits = struct.unpack_from("<I", payload, 1)[0]
            found = ((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1)
        elif fourcc == b"VP8X":
            if len(payload) < 10:
                raise TextureError("invalid VP8X header")
            found = (int.from_bytes(payload[4:7], "little") + 1,
                     int.from_bytes(payload[7:10], "little") + 1)
        else:
            found = None
        if found is not None:
            if dimensions is not None and dimensions != found:
                raise TextureError("inconsistent WebP dimensions")
            dimensions = found
        offset = end + (size & 1)
    if dimensions is None:
        raise TextureError("WebP has no image chunk")
    if dimensions[0] <= 0 or dimensions[1] <= 0:
        raise TextureError("WebP has empty dimensions")
    return dimensions


def _validate_spec(spec, context="texture spec"):
    if not isinstance(spec, dict) or spec.get("schema_version") != SCHEMA_VERSION:
        raise TextureError(f"{context}: unsupported schema_version")
    for key in ("status", "rights"):
        if not isinstance(spec.get(key), str) or not spec[key]:
            raise TextureError(f"{context}: missing {key}")
    pipeline = spec.get("pipeline")
    if not isinstance(pipeline, dict) or not _safe_relative(pipeline.get("script")) or not isinstance(
            pipeline.get("tool"), str) or not pipeline["tool"]:
        raise TextureError(f"{context}: invalid pipeline")
    sources = spec.get("sources")
    if not isinstance(sources, dict) or not sources:
        raise TextureError(f"{context}: missing sources")
    source_paths = set()
    for source_id, source in sources.items():
        if not _identifier(source_id) or not isinstance(source, dict):
            raise TextureError(f"{context}: invalid source {source_id!r}")
        if not _safe_relative(source.get("path")) or source["path"] in source_paths:
            raise TextureError(f"{context}: invalid or duplicate source path for {source_id}")
        source_paths.add(source["path"])
        if not _positive_int(source.get("width")) or not _positive_int(source.get("height")) or \
                not _positive_int(source.get("bytes")) or not _is_sha256(source.get("sha256")):
            raise TextureError(f"{context}: invalid metadata for source {source_id}")
    outputs = spec.get("outputs")
    if not isinstance(outputs, dict) or not outputs:
        raise TextureError(f"{context}: missing outputs")
    output_paths = set()
    for output_id, output in outputs.items():
        if not _identifier(output_id) or not isinstance(output, dict):
            raise TextureError(f"{context}: invalid output {output_id!r}")
        if output.get("source") not in sources:
            raise TextureError(f"{context}: output {output_id} references unknown source")
        if not _safe_relative(output.get("path")) or output["path"] in output_paths or output["path"] in source_paths:
            raise TextureError(f"{context}: invalid or duplicate output path for {output_id}")
        output_paths.add(output["path"])
        if not isinstance(output.get("kind"), str) or not output["kind"]:
            raise TextureError(f"{context}: output {output_id} missing kind")
        if not _positive_int(output.get("width")) or not _positive_int(output.get("height")) or \
                not _positive_int(output.get("bytes")) or not _is_sha256(output.get("sha256")):
            raise TextureError(f"{context}: invalid metadata for output {output_id}")
        budget = output.get("budget")
        if not isinstance(budget, dict) or set(budget) != {"bytes"} or not _positive_int(budget["bytes"]):
            raise TextureError(f"{context}: output {output_id} has invalid budget")
    return spec


def validate_textures(spec_path, repo_root):
    spec = _validate_spec(read_json(spec_path), str(spec_path))
    repo_root = Path(repo_root)
    script = repo_root / spec["pipeline"]["script"]
    if not script.is_file():
        raise TextureError(f"missing pipeline script {script}")
    results = {"sources": {}, "outputs": {}}
    for source_id, source in spec["sources"].items():
        path = repo_root / source["path"]
        if not path.is_file():
            raise TextureError(f"missing texture source {path}")
        data = path.read_bytes()
        try:
            dimensions = webp_size(data)
        except TextureError as exc:
            raise TextureError(f"{path}: {exc}") from exc
        if len(data) != source["bytes"]:
            raise TextureError(f"{source_id}: bytes {len(data)} do not match {source['bytes']}")
        if dimensions != (source["width"], source["height"]):
            raise TextureError(f"{source_id}: dimensions {dimensions} do not match manifest")
        digest = hashlib.sha256(data).hexdigest()
        if digest != source["sha256"]:
            raise TextureError(f"{source_id}: source sha256 mismatch")
        results["sources"][source_id] = {"path": source["path"], "width": dimensions[0],
                                         "height": dimensions[1], "bytes": len(data), "sha256": digest}
    for output_id, output in spec["outputs"].items():
        path = repo_root / output["path"]
        if not path.is_file():
            raise TextureError(f"missing texture output {path}")
        data = path.read_bytes()
        try:
            dimensions = webp_size(data)
        except TextureError as exc:
            raise TextureError(f"{path}: {exc}") from exc
        if len(data) > output["budget"]["bytes"]:
            raise TextureError(f"{output_id}: bytes {len(data)} exceeds budget {output['budget']['bytes']}")
        if len(data) != output["bytes"]:
            raise TextureError(f"{output_id}: bytes {len(data)} do not match {output['bytes']}")
        if dimensions != (output["width"], output["height"]):
            raise TextureError(f"{output_id}: dimensions {dimensions} do not match manifest")
        digest = hashlib.sha256(data).hexdigest()
        if digest != output["sha256"]:
            raise TextureError(f"{output_id}: output sha256 mismatch")
        results["outputs"][output_id] = {"path": output["path"], "kind": output["kind"],
                                         "width": dimensions[0], "height": dimensions[1],
                                         "bytes": len(data), "sha256": digest}
    return results
