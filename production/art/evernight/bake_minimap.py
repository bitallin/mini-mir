"""Render the Evernight city overhead map used by the big map and minimap.

Drives the live Godot CombatStage through tests/evernight_map_capture.gd (the
same GLB, kit shaders, lighting and props as gameplay), grades the north-up
orthographic frame and publishes it as production/art/evernight/minimap.png.
Requires Pillow and Godot (GODOT_BIN or godot on PATH); run after the city
content is compiled (see README.md for the full rebuild order).
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageEnhance

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
CLIENT = ROOT / "apps/client"
RAW = ROOT / "build/evernight/map-render.png"
TARGET = HERE / "minimap.png"
GRADE = {"brightness": 1.20, "contrast": 1.08, "color": 1.20}


def godot_bin():
    return os.environ.get("GODOT_BIN") or shutil.which("godot") or "godot"


def run(args, timeout=600):
    result = subprocess.run(args, cwd=ROOT, capture_output=True, text=True,
                            encoding="utf8", errors="replace", timeout=timeout)
    if result.returncode != 0:
        sys.stderr.write(result.stdout[-4000:] + result.stderr[-4000:])
        raise SystemExit(f"command failed ({result.returncode}): {' '.join(map(str, args))}")
    return result.stdout


def render():
    godot = godot_bin()
    run([godot, "--headless", "--path", str(CLIENT), "--import"])
    layout = json.loads((ROOT / "content/maps/embermoon_city.json").read_text(encoding="utf8"))["layout"]
    size = int(layout["minimap"]["width_px"])
    RAW.parent.mkdir(parents=True, exist_ok=True)
    run([godot, "--path", str(CLIENT), "--rendering-method", "gl_compatibility", "--audio-driver", "Dummy",
         "--resolution", f"{size}x{size}", "--position", "20,20",
         "--script", "res://tests/evernight_map_capture.gd", "--",
         f"--out={RAW.as_posix()}", f"--size={size}"])
    return RAW


def bake(raw_path=None, grade=None):
    raw_path = Path(raw_path) if raw_path else render()
    if not raw_path.is_absolute():
        raw_path = ROOT / raw_path
    image = Image.open(raw_path).convert("RGB")
    grade = grade or GRADE
    image = ImageEnhance.Brightness(image).enhance(grade["brightness"])
    image = ImageEnhance.Contrast(image).enhance(grade["contrast"])
    image = ImageEnhance.Color(image).enhance(grade["color"])
    image.save(TARGET, optimize=True)
    run([sys.executable, "tools/content_pipeline/minimap.py", "apps/client/generated/maps.json",
         "map.embermoon_city", "apps/client/generated/minimap_embermoon_city.png"])
    run([godot_bin(), "--headless", "--path", str(CLIENT), "--import"])
    print(f"Wrote {TARGET.relative_to(ROOT).as_posix()} ({image.size[0]}x{image.size[1]}) from {raw_path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--raw", type=Path, help="reuse an existing capture instead of rendering again")
    parser.add_argument("--brightness", type=float, default=GRADE["brightness"])
    parser.add_argument("--contrast", type=float, default=GRADE["contrast"])
    parser.add_argument("--color", type=float, default=GRADE["color"])
    args = parser.parse_args()
    bake(args.raw, {"brightness": args.brightness, "contrast": args.contrast, "color": args.color})


if __name__ == "__main__":
    main()
