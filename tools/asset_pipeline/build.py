#!/usr/bin/env python3
"""Generate Phase 2.2 assets into staging, validate and publish atomically."""

import argparse
import json
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import catalog
import textures


def tool_version(command):
    try:
        completed = subprocess.run(command, capture_output=True, text=True, timeout=30)
        lines = [line.strip() for line in (completed.stdout + "\n" + completed.stderr).splitlines() if line.strip()]
        return lines[0] if lines else "unknown"
    except (OSError, subprocess.TimeoutExpired):
        return "unavailable"


def build(repo_root, blender, out_dir, client_root):
    repo_root = Path(repo_root).resolve()
    out_dir = Path(out_dir).resolve()
    client_root = Path(client_root).resolve()
    entries = catalog.load_registry(repo_root)
    staging = out_dir / "staging"
    if staging.exists():
        shutil.rmtree(staging)
    (staging / "glb").mkdir(parents=True)
    (staging / "manifests").mkdir(parents=True)
    (staging / "textures").mkdir(parents=True)
    logs = out_dir / "logs"
    logs.mkdir(parents=True, exist_ok=True)
    timings = {"assets": {}, "stages": {}, "blender": tool_version([blender, "--version"])}

    started = time.monotonic()
    texture_records = textures.build_textures(repo_root, staging / "textures")
    timings["stages"]["textures_ms"] = round((time.monotonic() - started) * 1000, 1)
    print(f"generated {sum(len(items) for items in texture_records.values())} textures "
          f"in {timings['stages']['textures_ms']:.0f} ms", flush=True)

    started = time.monotonic()
    for key in sorted(entries):
        entry = entries[key]
        slug = Path(entry["model"]).stem
        log_path = logs / f"{slug}.log"
        command = [
            blender, "--background", "--factory-startup", "--python-exit-code", "1",
            "--python", str(repo_root / entry["generator"]), "--",
            entry["source"], str(staging / "glb" / entry["model"]),
            str(staging / "manifests" / entry["manifest"]), str(staging / "textures"),
        ]
        asset_start = time.monotonic()
        with log_path.open("w", encoding="utf-8") as log:
            result = subprocess.run(command, cwd=repo_root, stdout=log, stderr=subprocess.STDOUT)
        elapsed_ms = round((time.monotonic() - asset_start) * 1000, 1)
        if result.returncode != 0:
            tail = "\n".join(log_path.read_text(encoding="utf-8", errors="replace").splitlines()[-12:])
            raise RuntimeError(f"{key}: generator failed with exit code {result.returncode}. See {log_path}\n{tail}")
        timings["assets"][key] = {"generator_ms": elapsed_ms}
        print(f"generated {key} in {elapsed_ms:.0f} ms", flush=True)
    timings["stages"]["generate_ms"] = round((time.monotonic() - started) * 1000, 1)

    started = time.monotonic()
    records = catalog.validate_staging(repo_root, staging)
    timings["stages"]["validate_ms"] = round((time.monotonic() - started) * 1000, 1)

    started = time.monotonic()
    client_catalog, server_catalog, published = catalog.publish(
        repo_root, staging, out_dir, client_root, records)
    timings["stages"]["publish_ms"] = round((time.monotonic() - started) * 1000, 1)
    timings["content_version"] = client_catalog["content_version"]
    timings["assets_count"] = len(published)
    catalog.write_atomic(out_dir / "timings.json", catalog.json_bytes(timings))
    print(f"PASS Phase 2 assets: {len(published)} assets, content {client_catalog['content_version'][:12]}, "
          f"textures {timings['stages']['textures_ms']:.0f} ms, "
          f"generate {timings['stages']['generate_ms']:.0f} ms, validate {timings['stages']['validate_ms']:.0f} ms")
    return published


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender", default="blender")
    parser.add_argument("--out", type=Path, default=Path("build/phase2-assets"))
    parser.add_argument("--client", type=Path, default=Path("apps/client"))
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    args = parser.parse_args()
    try:
        build(args.repo_root, args.blender, args.out, args.client)
    except (OSError, ValueError, RuntimeError) as exc:
        parser.exit(1, f"Asset build failed: {exc}\n")


if __name__ == "__main__":
    main()
