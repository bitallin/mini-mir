"""Validate the Nightfall procedural sound effect ledger and WAV headers."""

import hashlib
import io
import json
import wave
from pathlib import Path, PurePosixPath

SCHEMA_VERSION = 1
KINDS = {"sfx", "ui", "ambience", "music"}
LOOP_KINDS = {"ambience", "music"}
HEX_DIGITS = set("0123456789abcdef")


class AudioError(ValueError):
    pass


def _unique_properties(pairs):
    data = {}
    for key, value in pairs:
        if key in data:
            raise AudioError(f"duplicate JSON property: {key}")
        data[key] = value
    return data


def read_json(path):
    path = Path(path)
    try:
        return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_unique_properties)
    except (OSError, ValueError) as exc:
        raise AudioError(f"{path}: {exc}") from exc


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


def wav_info(data):
    if len(data) < 44 or data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise AudioError("not a RIFF/WAVE file")
    try:
        with wave.open(io.BytesIO(data), "rb") as stream:
            channels = stream.getnchannels()
            width = stream.getsampwidth()
            rate = stream.getframerate()
            frames = stream.getnframes()
            compression = stream.getcomptype()
    except (wave.Error, EOFError) as exc:
        raise AudioError(f"invalid WAV data: {exc}") from exc
    if compression != "NONE" or channels != 1 or width != 2 or rate <= 0 or frames <= 0:
        raise AudioError("WAV must be mono 16-bit PCM with positive rate and frames")
    if len(data) != 44 + frames * channels * width:
        raise AudioError("WAV payload size does not match frames")
    return {
        "sample_rate": rate,
        "channels": channels,
        "sample_width": width,
        "frames": frames,
        "duration_ms": round(frames * 1000 / rate),
    }


def _validate_spec(spec, context="audio spec"):
    if not isinstance(spec, dict) or spec.get("schema_version") != SCHEMA_VERSION:
        raise AudioError(f"{context}: unsupported schema_version")
    for key in ("status", "rights"):
        if not isinstance(spec.get(key), str) or not spec[key]:
            raise AudioError(f"{context}: missing {key}")
    if not _safe_relative(spec.get("generator")):
        raise AudioError(f"{context}: invalid generator path")
    fmt = spec.get("format")
    if not isinstance(fmt, dict) or set(fmt) != {"sample_rate", "channels", "sample_width"} or any(
            not _positive_int(fmt[key]) for key in fmt):
        raise AudioError(f"{context}: invalid format")
    outputs = spec.get("outputs")
    if not isinstance(outputs, dict) or not outputs:
        raise AudioError(f"{context}: missing outputs")
    paths = set()
    clips = set()
    for output_id, output in outputs.items():
        if not _identifier(output_id) or not isinstance(output, dict):
            raise AudioError(f"{context}: invalid output {output_id!r}")
        clip = output.get("clip")
        if not _identifier(clip) or clip in clips:
            raise AudioError(f"{context}: invalid or duplicate clip for {output_id}")
        clips.add(clip)
        kind = output.get("kind")
        if kind not in KINDS or output_id != f"{kind}.{clip}":
            raise AudioError(f"{context}: invalid kind or id for {output_id}")
        path = output.get("path")
        if not _safe_relative(path) or path in paths or Path(path).name != f"{kind}_{clip}.wav":
            raise AudioError(f"{context}: invalid or duplicate path for {output_id}")
        paths.add(path)
        if not _positive_int(output.get("duration_ms")) or \
                not _positive_int(output.get("bytes")) or not _is_sha256(output.get("sha256")):
            raise AudioError(f"{context}: invalid metadata for {output_id}")
        loop = output.get("loop", False)
        if not isinstance(loop, bool):
            raise AudioError(f"{context}: output {output_id} has invalid loop flag")
        if loop and kind not in LOOP_KINDS:
            raise AudioError(f"{context}: output {output_id} cannot loop")
        if kind in LOOP_KINDS and not loop:
            raise AudioError(f"{context}: output {output_id} must declare loop")
        budget = output.get("budget")
        if not isinstance(budget, dict) or set(budget) != {"bytes"} or not _positive_int(budget["bytes"]):
            raise AudioError(f"{context}: output {output_id} has invalid budget")
    return spec


def validate_audio(spec_path, repo_root):
    spec = _validate_spec(read_json(spec_path), str(spec_path))
    repo_root = Path(repo_root)
    generator = repo_root / spec["generator"]
    if not generator.is_file():
        raise AudioError(f"missing sound generator {generator}")
    results = {}
    for output_id, output in spec["outputs"].items():
        path = repo_root / output["path"]
        if not path.is_file():
            raise AudioError(f"missing sound output {path}")
        data = path.read_bytes()
        try:
            info = wav_info(data)
        except AudioError as exc:
            raise AudioError(f"{path}: {exc}") from exc
        for key in ("sample_rate", "channels", "sample_width"):
            if info[key] != spec["format"][key]:
                raise AudioError(f"{output_id}: WAV {key} does not match ledger format")
        if len(data) != output["bytes"]:
            raise AudioError(f"{output_id}: bytes {len(data)} do not match {output['bytes']}")
        if info["duration_ms"] != output["duration_ms"]:
            raise AudioError(f"{output_id}: duration {info['duration_ms']} ms does not match {output['duration_ms']}")
        if len(data) > output["budget"]["bytes"]:
            raise AudioError(f"{output_id}: bytes {len(data)} exceeds budget {output['budget']['bytes']}")
        digest = hashlib.sha256(data).hexdigest()
        if digest != output["sha256"]:
            raise AudioError(f"{output_id}: output sha256 mismatch")
        results[output_id] = {"path": output["path"], "clip": output["clip"], "kind": output["kind"],
                              "duration_ms": info["duration_ms"], "bytes": len(data), "sha256": digest,
                              "loop": bool(output.get("loop", False))}
    return {"outputs": results}
