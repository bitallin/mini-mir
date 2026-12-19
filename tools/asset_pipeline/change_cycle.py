#!/usr/bin/env python3
"""Measure the first-chain handoff from one source edit back to a Godot check."""

import argparse
import json
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import catalog


def run(command, cwd, log_path, timeout=120):
    started = time.monotonic()
    with Path(log_path).open("w", encoding="utf-8") as log:
        result = subprocess.run(command, cwd=cwd, stdout=log, stderr=subprocess.STDOUT, timeout=timeout)
    elapsed = round((time.monotonic() - started) * 1000, 1)
    if result.returncode != 0:
        tail = "\n".join(Path(log_path).read_text(encoding="utf-8", errors="replace").splitlines()[-15:])
        raise RuntimeError(f"command failed with {result.returncode}: {' '.join(map(str, command))}\n{tail}")
    return elapsed


def assemble_project(repo_root, build_dir, client_dir, project):
    if project.exists():
        shutil.rmtree(project)
    (project / "assets/generated").mkdir(parents=True)
    (project / "manifests").mkdir()
    (project / "specs").mkdir()
    preview = repo_root / "production/art/phase2_assets/preview"
    for pattern in ("*.gd", "*.tscn", "*.gdshader", "project.godot"):
        for source in preview.glob(pattern):
            shutil.copy(source, project / source.name)
    for source in (build_dir / "glb").glob("*.glb"):
        shutil.copy(source, project / "assets/generated" / source.name)
    for source in (build_dir / "manifests").glob("*.json"):
        shutil.copy(source, project / "manifests" / source.name)
    shutil.copy(repo_root / "production/art/assets/feedback_pickup.json", project / "specs/feedback_pickup.json")
    shutil.copy(client_dir / "generated/assets.json", project / "assets.json")
    shutil.copy(build_dir / "server-assets.json", project / "server-assets.json")


def run_godot_check(godot, project, log_path):
    elapsed = run([godot, "--headless", "--path", str(project), "--script", "res://check.gd"],
                  project.parent, log_path)
    text = Path(log_path).read_text(encoding="utf-8")
    if "PASS Phase 2" not in text:
        raise RuntimeError(f"Godot check did not pass. See {log_path}")
    record = next(line[len("ASSET_CHECK "):] for line in text.splitlines() if line.startswith("ASSET_CHECK "))
    return elapsed, json.loads(record)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender", default="blender")
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--out", type=Path, default=Path("build/phase2-assets/change-cycle"))
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    args = parser.parse_args()
    repo = args.repo_root.resolve()
    work = args.out.resolve()
    if work.exists():
        shutil.rmtree(work)
    logs = work / "logs"
    logs.mkdir(parents=True)
    temp = work / "repo"
    for relative in ("shared", "content/assets", "production/art/assets", "production/art/textures",
                     "production/generators", "production/art/phase2_assets/preview",
                     "docs/reports/phase-2/assets"):
        shutil.copytree(repo / relative, temp / relative)
    build_dir = temp / "build"
    client_dir = temp / "client"

    elapsed_build = run([
        sys.executable, str(repo / "tools/asset_pipeline/build.py"),
        "--blender", args.blender, "--out", str(build_dir), "--client", str(client_dir),
        "--repo-root", str(temp),
    ], temp, logs / "baseline-build.log")
    build_timings = catalog.read_json(build_dir / "timings.json")
    project = work / "preview"
    assemble_project(temp, build_dir, client_dir, project)
    baseline_import = run([args.godot, "--headless", "--path", str(project), "--import"],
                          work, logs / "baseline-import.log")
    baseline_check, baseline_metrics = run_godot_check(args.godot, project, logs / "baseline-check.log")
    baseline_catalog = catalog.read_json(client_dir / "generated/assets.json")
    baseline_spear = catalog.read_json(build_dir / "manifests/moss_iron_spear.json")

    # One authoring edit: narrow the leaf blade by 2 cm.
    spec_path = temp / "production/art/assets/moss_iron_spear.json"
    spec = catalog.read_json(spec_path)
    old_width = spec["geometry"]["blade_width_m"]
    new_width = round(old_width - 0.02, 3)
    spec["geometry"]["blade_width_m"] = new_width
    catalog.write_atomic(spec_path, catalog.json_bytes(spec))

    regenerated = run([
        args.blender, "--background", "--factory-startup", "--python-exit-code", "1",
        "--python", str(temp / "production/generators/equipment.py"), "--",
        "production/art/assets/moss_iron_spear.json",
        str(build_dir / "staging/glb/moss_iron_spear.glb"),
        str(build_dir / "staging/manifests/moss_iron_spear.json"),
        str(build_dir / "staging/textures"),
    ], temp, logs / "change-regenerate.log")
    started = time.monotonic()
    records = catalog.validate_staging(temp, build_dir / "staging")
    client_catalog, server_catalog, _ = catalog.publish(
        temp, build_dir / "staging", build_dir, client_dir, records)
    catalog_ms = round((time.monotonic() - started) * 1000, 1)
    if client_catalog["content_version"] == baseline_catalog["content_version"]:
        raise RuntimeError("source edit did not change the content version")
    changed_spear = catalog.read_json(build_dir / "manifests/moss_iron_spear.json")
    if changed_spear["sha256"] == baseline_spear["sha256"]:
        raise RuntimeError("source edit did not change the exported GLB")

    started = time.monotonic()
    assemble_project(temp, build_dir, client_dir, project)
    refresh_ms = round((time.monotonic() - started) * 1000, 1)
    import_ms = run([args.godot, "--headless", "--path", str(project), "--import"],
                    work, logs / "change-import.log")
    check_ms, changed_metrics = run_godot_check(args.godot, project, logs / "change-check.log")
    changed_bounds = changed_metrics["assets"]["asset.moss_iron_spear"]
    expected = changed_spear["bounds_m"]
    tolerance = 0.05
    if abs(changed_bounds["bounds_max"][0] - expected["max"][0]) > tolerance:
        raise RuntimeError("Godot did not observe the edited blade width")

    summary = {
        "blender": build_timings["blender"],
        "baseline": {
            "build_wrapper_ms": elapsed_build,
            "stages_ms": build_timings["stages"],
            "godot_import_ms": baseline_import,
            "godot_check_ms": baseline_check,
            "content_version": baseline_catalog["content_version"],
        },
        "single_change": {
            "asset": "asset.moss_iron_spear",
            "parameter": "geometry.blade_width_m",
            "from": old_width,
            "to": new_width,
            "stages_ms": {
                "blender_regenerate": regenerated,
                "catalog_validate_and_publish": catalog_ms,
                "preview_refresh": refresh_ms,
                "godot_import": import_ms,
                "godot_check": check_ms,
            },
            "total_ms": round(regenerated + catalog_ms + refresh_ms + import_ms + check_ms, 1),
            "content_version": client_catalog["content_version"],
            "glb_sha256_before": baseline_spear["sha256"],
            "glb_sha256_after": changed_spear["sha256"],
            "godot_bounds_after": changed_bounds,
        },
    }
    catalog.write_atomic(work / "change-cycle.json", catalog.json_bytes(summary))
    print("PASS single-source change cycle")
    print(json.dumps(summary["single_change"], indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
