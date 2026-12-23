"""Multi-resolution screenshot capture for the inventory panel (Xvfb + Godot)."""

from __future__ import annotations

import argparse
import json
import os
import struct
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

SIZES = [(960, 540), (1170, 540), (1280, 720), (1920, 1080), (2400, 1080)]
ERROR_RE = __import__("re").compile(r"SCRIPT ERROR|^ERROR:|^Parse Error:", __import__("re").MULTILINE)


def png_size(path: Path) -> tuple[int, int]:
    data = path.read_bytes()[:24]
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
        raise RuntimeError(f"{path.name}: not a PNG")
    return struct.unpack(">II", data[16:24])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    output = args.output.resolve()
    shots = output / "shots"
    shots.mkdir(parents=True, exist_ok=True)
    cases = []
    try:
        for width, height in SIZES:
            screen = f"{max(1280, width + 80)}x{max(800, height + 120)}x24"
            label = f"{width}x{height}"
            log_path = output / f"visual-{label}.log"
            env = os.environ.copy()
            env["GODOT_SILENCE_ROOT_WARNING"] = "1"
            command = [
                "xvfb-run", "-a", "-s", f"-screen 0 {screen}",
                args.godot, "--audio-driver", "Dummy", "--max-fps", "60",
                "--resolution", label, "--rendering-method", "gl_compatibility",
                "--path", args.project, "--script", "res://tests/inventory_visual.gd", "--",
                f"--size={label}", f"--shots-dir={shots}",
            ]
            with log_path.open("w", encoding="utf-8") as log:
                completed = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, env=env, timeout=90)
            text = log_path.read_text(encoding="utf-8", errors="replace")
            if completed.returncode != 0 or "PASS inventory visual" not in text or ERROR_RE.search(text):
                raise RuntimeError(f"{label}: capture failed\n{text[-2000:]}")
            image = shots / f"inventory_{label}.png"
            if not image.is_file() or image.stat().st_size < 4096:
                raise RuntimeError(f"{label}: screenshot missing or tiny")
            actual = png_size(image)
            if actual != (width, height):
                raise RuntimeError(f"{label}: captured {actual} instead of {(width, height)}")
            cases.append({"size": label, "path": str(image), "bytes": image.stat().st_size, "dimensions": list(actual)})
            print(f"[inventory-visual] {label} PASS ({image.stat().st_size} bytes)", flush=True)
        summary = {
            "result": "pass",
            "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "cases": cases,
        }
        (output / "result.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"PASS inventory visual: {output / 'result.json'}")
        return 0
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
        print(f"FAIL inventory visual: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
