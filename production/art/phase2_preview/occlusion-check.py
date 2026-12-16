#!/usr/bin/env python3
"""Fail when the preview camera loses the hero along the gate or verge route."""
import argparse
import json
import os
import shutil
import subprocess
from pathlib import Path

ROUTES = {"gate": "--occlusion", "verge": "--occlusion-verge"}


def sample(command, log):
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=90)
    except subprocess.TimeoutExpired as error:
        raise RuntimeError(f"Godot timed out. See {log}") from error
    log.write_text(result.stdout + result.stderr)
    if result.returncode != 0:
        raise RuntimeError(f"Godot failed with {result.returncode}. See {log}")
    prefix = "OCCLUSION_SAMPLE "
    record = next((line[len(prefix):] for line in result.stdout.splitlines()
                   if line.startswith(prefix)), None)
    if record is None:
        raise RuntimeError(f"OCCLUSION_SAMPLE missing. See {log}")
    return json.loads(record)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--project", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    base = [args.godot, "--path", str(args.project.resolve()), "--resolution", "960x540",
            "--audio-driver", "Dummy", "--fixed-fps", "12", "--disable-render-loop", "--", "nightfall"]
    if not os.environ.get("DISPLAY") and shutil.which("xvfb-run"):
        base = ["xvfb-run", "-a", *base]
    records, failed = {}, []
    for name, route in ROUTES.items():
        record = sample([*base, route], out / f"{name}.log")
        records[name] = record
        if (record.get("route") != name or record.get("samples") != 300
                or record.get("both_hidden") != 0 or record.get("longest_hidden_ms") != 0
                or record.get("blocker_hits")):
            failed.append((name, record))
    (out / "occlusion.json").write_text(json.dumps(records, indent=2) + "\n")
    if failed:
        for name, record in failed:
            print(f"FAIL {name}: {json.dumps(record, sort_keys=True)}", flush=True)
        raise SystemExit(1)
    for name, record in records.items():
        print(f"PASS {name}: 0/300 hidden, off_screen {record['off_screen']}", flush=True)


if __name__ == "__main__":
    main()
