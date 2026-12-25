#!/usr/bin/env python3
"""Reproducible rendered camera acceptance scenes (Xvfb + Godot llvmpipe).

Runs the real CombatStage/HUD/camera rig with the formal city and assets and a
deterministic in-process preview link (camera_bench.gd). Covers:
  * five camera presets in the same scene (legacy 42 deg/7 m, 50/14.8, 56/12.6,
    62/11.2 and the final map config)
  * solo exploration at 16:9, 19.5:9 and 20:9
  * building occlusion with and without the local dither cutaway
  * zoom-in (10.4 m) and zoom-out (14.0 m) framing at 16:9/20:9
  * a 50-unit monster crowd, a skill-hit moment and a 100-unit team fight at
    all three landscape aspect ratios, plus low-quality 100-unit rendering
  * old-camera vs new-camera draw-call/primitives sampling on the same crowd

Every shot is a real Godot viewport capture; results include camera snapshots,
actual on-screen unit counts, label statistics, LOD/shadow counts, frame time,
FPS, draw calls, primitives, objects and static memory. Real-server multiplayer
BOSS/PvP evidence is produced separately by `make warrior-versus-e2e` (see the
camera report).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import struct
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

ERROR_RE = re.compile(r"SCRIPT ERROR|SHADER ERROR|^ERROR:|^Parse Error:", re.MULTILINE)

SCENARIOS = [
    {"name": "presets_960x540", "size": (960, 540), "mode": "presets", "units": 1},
    {"name": "explore_960x540", "size": (960, 540), "mode": "explore", "units": 1},
    {"name": "explore_1170x540", "size": (1170, 540), "mode": "explore", "units": 1},
    {"name": "explore_1200x540", "size": (1200, 540), "mode": "explore", "units": 1},
    {"name": "explore_interior_960x540", "size": (960, 540), "mode": "explore", "units": 1,
     "extra": ["--map=map.cinder_forge_1"]},
    {"name": "explore_zoom_in_960x540", "size": (960, 540), "mode": "zoom_in", "units": 1,
     "extra": ["--zoom=in"]},
    {"name": "explore_zoom_out_960x540", "size": (960, 540), "mode": "zoom_out", "units": 1,
     "extra": ["--zoom=out"]},
    {"name": "explore_zoom_out_1200x540", "size": (1200, 540), "mode": "zoom_out", "units": 1,
     "extra": ["--zoom=out"]},
    {"name": "occlusion_no_cutaway_960x540", "size": (960, 540), "mode": "occlusion", "units": 1,
     "extra": ["--map=map.embermoon_city", "--hero=-49,-9", "--cutaway=0"]},
    {"name": "occlusion_cutaway_960x540", "size": (960, 540), "mode": "occlusion", "units": 1,
     "extra": ["--map=map.embermoon_city", "--hero=-49,-9"]},
    {"name": "crowd50_960x540", "size": (960, 540), "mode": "crowd", "units": 50},
    {"name": "crowd50_1170x540", "size": (1170, 540), "mode": "crowd", "units": 50},
    {"name": "crowd50_1200x540", "size": (1200, 540), "mode": "crowd", "units": 50},
    {"name": "crowd50_combat_960x540", "size": (960, 540), "mode": "crowd_combat", "units": 50,
     "extra": ["--events=1"]},
    {"name": "crowd50_combat_1200x540", "size": (1200, 540), "mode": "crowd_combat", "units": 50,
     "extra": ["--events=1"]},
    {"name": "team100_960x540", "size": (960, 540), "mode": "team100", "units": 100},
    {"name": "team100_1170x540", "size": (1170, 540), "mode": "team100", "units": 100},
    {"name": "team100_1200x540", "size": (1200, 540), "mode": "team100", "units": 100},
    {"name": "team100_low_960x540", "size": (960, 540), "mode": "team100", "units": 100,
     "extra": ["--quality=low"]},
    {"name": "presets_crowd100_960x540", "size": (960, 540), "mode": "presets", "units": 100},
]


def png_size(path: Path) -> tuple[int, int]:
    data = path.read_bytes()[:24]
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
        raise RuntimeError(f"{path.name}: not a PNG")
    return struct.unpack(">II", data[16:24])


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run_scenario(args, scenario: dict) -> dict:
    width, height = scenario["size"]
    label = scenario["name"]
    directory = args.output / label
    shots_dir = directory / "shots"
    shots_dir.mkdir(parents=True, exist_ok=True)
    for old in shots_dir.glob("*.png"):
        old.unlink()
    result_path = directory / "result.json"
    log_path = directory / "godot.log"
    screen = f"{max(1280, width + 80)}x{max(800, height + 120)}x24"
    command = [
        "xvfb-run", "-a", "-s", f"-screen 0 {screen}",
        args.godot, "--audio-driver", "Dummy", "--max-fps", "60",
        "--resolution", f"{width}x{height}",
        "--rendering-method", "gl_compatibility",
        "--path", args.project, "--script", "res://tests/camera_bench.gd", "--",
        f"--mode={scenario['mode']}", f"--units={scenario['units']}",
        f"--shots-dir={shots_dir}", f"--result={result_path}",
        *scenario.get("extra", []),
    ]
    env = os.environ.copy()
    env["GODOT_SILENCE_ROOT_WARNING"] = "1"
    env.pop("DISPLAY", None)
    started = time.monotonic()
    with log_path.open("w", encoding="utf-8") as log:
        completed = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, env=env, timeout=args.timeout)
    elapsed = round(time.monotonic() - started, 2)
    text = log_path.read_text(encoding="utf-8", errors="replace")
    if completed.returncode != 0 or "PASS camera bench" not in text:
        raise RuntimeError(f"{label}: Godot failed ({completed.returncode})\n{text[-3000:]}")
    if ERROR_RE.search(text):
        raise RuntimeError(f"{label}: Godot log contains errors\n{text[-3000:]}")
    if not result_path.is_file():
        raise RuntimeError(f"{label}: missing result JSON")
    result = json.loads(result_path.read_text(encoding="utf-8"))
    if result.get("result") != "pass" or result.get("errors"):
        raise RuntimeError(f"{label}: result failed: {result.get('errors')}")
    shots = []
    for shot_path in sorted(shots_dir.glob("*.png")):
        if shot_path.stat().st_size < 4096:
            raise RuntimeError(f"{label}: screenshot missing or tiny: {shot_path.name}")
        actual = png_size(shot_path)
        if actual != (width, height):
            raise RuntimeError(f"{label}: {shot_path.name} is {actual}, expected {(width, height)}")
        shots.append({
            "file": str(shot_path.relative_to(args.output)),
            "bytes": shot_path.stat().st_size,
            "dimensions": list(actual),
            "sha256": sha256(shot_path),
        })
    if not shots:
        raise RuntimeError(f"{label}: no screenshots captured")
    notes = result.get("notes", {})
    visible = notes.get("visible_units")
    if scenario["mode"] in ("crowd", "crowd_combat", "team100"):
        if int(visible.get("total", 0)) != int(scenario["units"]):
            raise RuntimeError(f"{label}: on-screen units {visible} != requested {scenario['units']}")
    if scenario["mode"] == "presets":
        presets = notes.get("presets", [])
        if len(presets) != 5:
            raise RuntimeError(f"{label}: expected 5 camera presets, got {len(presets)}")
    return {
        "name": label,
        "mode": scenario["mode"],
        "units_requested": scenario["units"],
        "extra": scenario.get("extra", []),
        "elapsed_s": elapsed,
        "result": result,
        "shots": shots,
    }


def main() -> int:
    root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", default=str(root / "apps" / "client"))
    parser.add_argument("--output", type=Path, default=root / "docs" / "reports" / "camera" / "bench")
    parser.add_argument("--timeout", type=float, default=180.0)
    parser.add_argument("--only", default="", help="comma-separated scenario names")
    args = parser.parse_args()
    args.output = args.output.resolve()
    args.output.mkdir(parents=True, exist_ok=True)
    wanted = [name.strip() for name in args.only.split(",") if name.strip()]
    scenarios = [item for item in SCENARIOS if not wanted or item["name"] in wanted]
    if wanted and len(scenarios) != len(wanted):
        print(f"FAIL camera check: unknown scenario in {wanted}", file=sys.stderr)
        return 1
    summary = {
        "result": "pass",
        "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "environment": {
            "platform": platform.platform(),
            "python": sys.version.split()[0],
            "cpu_count": os.cpu_count(),
            "godot": args.godot,
            "renderer": "gl_compatibility / Mesa llvmpipe (software rasterizer under Xvfb)",
        },
        "scenarios": [],
    }
    try:
        for scenario in scenarios:
            print(f"[camera] {scenario['name']} ...", flush=True)
            entry = run_scenario(args, scenario)
            summary["scenarios"].append(entry)
            shot_count = len(entry["shots"])
            metrics = entry["result"]["notes"].get("performance")
            suffix = ""
            if metrics:
                suffix = f" avg_fps={metrics['avg_fps']} p95_ms={metrics['p95_ms']}"
            print(f"[camera] {scenario['name']} PASS shots={shot_count}{suffix}", flush=True)
        summary_path = args.output / "result.json"
        summary_path.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"PASS camera check: {summary_path}")
        return 0
    except (OSError, RuntimeError, subprocess.TimeoutExpired, KeyError) as error:
        summary["result"] = "fail"
        summary["error"] = str(error)
        (args.output / "result.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"FAIL camera check: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
