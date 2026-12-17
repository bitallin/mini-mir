#!/usr/bin/env python3
"""Validate the Nightfall ledgers and publish the runtime Godot project atomically."""

import argparse
import hashlib
import shutil
from pathlib import Path

from asset_manifest import AssetError, load_spec, read_json, validate_manifest
from asset_staging import StagingError, staged_artifacts
from audio_manifest import validate_audio
from effect_manifest import validate_effects
from texture_manifest import validate_textures

SPEC_DIR = Path(__file__).resolve().parent
RUNTIME_SUFFIXES = {".gd", ".gdshader", ".wav", ".webp", ".json", ".tscn", ".glb"}
SIDECAR_SUFFIXES = (".uid", ".import")


class ProjectStageError(ValueError):
    pass


def _sha256(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def runtime_sources(godot_dir, glb_path):
    """Return runtime artifact names mapped to their source files."""
    godot_dir = Path(godot_dir)
    glb_path = Path(glb_path)
    if not godot_dir.is_dir():
        raise ProjectStageError(f"missing Godot source directory {godot_dir}")
    if not glb_path.is_file():
        raise ProjectStageError(f"missing GLB artifact {glb_path}")
    sources = {}
    for entry in sorted(godot_dir.iterdir()):
        if entry.is_symlink() or not entry.is_file():
            raise ProjectStageError(f"unexpected non-file Godot source {entry.name!r}")
        if entry.name == glb_path.name:
            raise ProjectStageError(f"Godot source name collides with GLB {entry.name!r}")
        sources[entry.name] = entry
    if "project.godot" not in sources:
        raise ProjectStageError("Godot source is missing project.godot")
    sources[glb_path.name] = glb_path
    return sources


def validate_audio_ledger(spec_dir, repo_root):
    return validate_audio(Path(spec_dir) / "audio.json", repo_root)["outputs"]


def validate_effect_ledger(spec_dir, repo_root):
    return validate_effects(Path(spec_dir) / "effects.json", repo_root)["outputs"]


def validate_texture_ledger(spec_dir, repo_root):
    return validate_textures(Path(spec_dir) / "textures.json", repo_root)["outputs"]


def validate_asset_ledger(spec_dir, repo_root, manifest_path):
    try:
        spec = load_spec(Path(spec_dir) / "assets.json")
        manifest = read_json(manifest_path)
        validate_manifest(spec, manifest, base_dir=Path(manifest_path).parent, repo_root=repo_root)
    except AssetError as exc:
        raise ProjectStageError(str(exc)) from exc
    artifact = manifest["artifact"]
    return artifact["file"], artifact["sha256"], artifact["bytes"]


def _runtime_name(path, godot_dir, repo_root):
    if not isinstance(path, str) or not path:
        raise ProjectStageError("manifest output path is missing")
    full = (Path(repo_root) / path).resolve()
    try:
        relative = full.relative_to(Path(godot_dir).resolve())
    except ValueError as exc:
        raise ProjectStageError(f"manifest output outside Godot source: {path}") from exc
    if relative.parent != Path("."):
        raise ProjectStageError(f"manifest output is not a flat Godot file: {path}")
    return relative.name


def expected_outputs(spec_dir, repo_root, godot_dir, glb_manifest):
    expected = {}
    ledgers = (
        ("audio", validate_audio_ledger(spec_dir, repo_root)),
        ("effects", validate_effect_ledger(spec_dir, repo_root)),
        ("textures", validate_texture_ledger(spec_dir, repo_root)),
    )
    for ledger, outputs in ledgers:
        for output_id, info in outputs.items():
            name = _runtime_name(info.get("path"), godot_dir, repo_root)
            if name in expected:
                raise ProjectStageError(f"duplicate runtime artifact {name!r} from {ledger}")
            expected[name] = (info["sha256"], info["bytes"], output_id)
    glb_name, glb_sha, glb_bytes = validate_asset_ledger(spec_dir, repo_root, glb_manifest)
    if not isinstance(glb_name, str) or not glb_name or Path(glb_name).name != glb_name:
        raise ProjectStageError(f"invalid GLB artifact name {glb_name!r}")
    if glb_name in expected:
        raise ProjectStageError(f"duplicate runtime artifact {glb_name!r} from assets")
    expected[glb_name] = (glb_sha, glb_bytes, "asset.bundle")
    return expected


def verify_sources(sources, expected):
    for name, (digest, size, output_id) in expected.items():
        path = sources.get(name)
        if path is None:
            raise ProjectStageError(f"missing runtime artifact {name!r} for {output_id}")
        if path.stat().st_size != size or _sha256(path) != digest:
            raise ProjectStageError(f"{name} does not match {output_id} ledger")


def prune_stale(target, names):
    kept = set(names)
    keep_sidecars = {f"{name}{suffix}" for name in kept for suffix in SIDECAR_SUFFIXES}
    removed = []
    target = Path(target)
    if not target.is_dir():
        return removed
    for entry in sorted(target.iterdir()):
        if entry.is_symlink() or not entry.is_file() or entry.name in kept or entry.name in keep_sidecars:
            continue
        base = entry.name
        for suffix in SIDECAR_SUFFIXES:
            if base.endswith(suffix):
                base = base[:-len(suffix)]
                break
        if base == "project.godot" or Path(base).suffix in RUNTIME_SUFFIXES:
            entry.unlink()
            removed.append(entry.name)
    return removed


def publish_project(godot_dir, glb_path, target, spec_dir=SPEC_DIR, repo_root=None):
    godot_dir = Path(godot_dir)
    glb_path = Path(glb_path)
    target = Path(target)
    spec_dir = Path(spec_dir)
    repo_root = Path(repo_root) if repo_root is not None else spec_dir.resolve().parents[2]
    sources = runtime_sources(godot_dir, glb_path)
    expected = expected_outputs(spec_dir, repo_root, godot_dir, glb_path.with_name("waygate.asset.json"))
    verify_sources(sources, expected)
    names = tuple(sorted(sources))
    total_bytes = sum(sources[name].stat().st_size for name in names)
    with staged_artifacts(target, names) as staging:
        for name in names:
            shutil.copy2(sources[name], staging / name)
    pruned = prune_stale(target, names)
    return {"files": len(names), "bytes": total_bytes, "validated": len(expected), "pruned": len(pruned)}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("godot", type=Path)
    parser.add_argument("glb", type=Path)
    parser.add_argument("target", type=Path)
    parser.add_argument("--spec-dir", type=Path, default=SPEC_DIR)
    parser.add_argument("--repo-root", type=Path)
    args = parser.parse_args()
    try:
        summary = publish_project(args.godot, args.glb, args.target,
                                  spec_dir=args.spec_dir, repo_root=args.repo_root)
    except (ProjectStageError, StagingError, ValueError, OSError) as exc:
        parser.exit(1, f"Project stage failed: {exc}\n")
    print(f"PASS project  files={summary['files']}  bytes={summary['bytes']}  "
          f"validated={summary['validated']}  pruned={summary['pruned']}")


if __name__ == "__main__":
    main()
