#!/usr/bin/env bash
# Build the Phase 2.3 cast, validate it in Godot and capture review frames.
set -euo pipefail
repo="$(cd "$(dirname "$0")/../../.." && pwd)"
godot="${GODOT_BIN:-godot}"
blender="${BLENDER_BIN:-blender}"
python="${PYTHON_BIN:-$repo/.venv/bin/python}"
renderer="${RENDERER:-gl_compatibility}"
output="$(realpath -m "${1:-$repo/build/phase2-3-preview}")"
assets_out="${ASSETS_OUT:-$repo/build/phase2-assets}"
mkdir -p "$output" "$assets_out"

now_ms() { date +%s%3N; }

run_checked() {
    local log="$1"
    shift
    local code=0
    timeout 120 "$@" >"$log" 2>&1 || code=$?
    if [ "$code" -ne 0 ] || grep -nE '(^ERROR:|SCRIPT ERROR|Parse Error:)' "$log"; then
        echo "Command failed (exit $code): $*" >&2
        tail -25 "$log" >&2 || true
        return 1
    fi
}

echo "== Phase 2.3 build =="
started=$(now_ms)
"$python" "$repo/tools/asset_pipeline/build.py" --blender "$blender" --out "$assets_out" --client "$repo/apps/client"
build_ms=$(( $(now_ms) - started ))

project="$output/project"
rm -rf "$project"
mkdir -p "$project/assets/generated" "$project/manifests" "$project/specs"
cp "$repo/production/art/phase2_3/preview/"*.gd \
   "$repo/production/art/phase2_3/preview/"*.tscn \
   "$repo/production/art/phase2_3/preview/"*.gdshader \
   "$repo/production/art/phase2_3/preview/project.godot" "$project/"
cp "$repo/production/art/phase2_assets/preview/check.gd" "$project/check.gd"
cp "$assets_out"/glb/*.glb "$project/assets/generated/"
cp "$assets_out"/manifests/*.json "$project/manifests/"
cp "$repo/production/art/assets/feedback_pickup.json" "$project/specs/feedback_pickup.json"
cp "$repo/apps/client/generated/assets.json" "$project/assets.json"
cp "$assets_out/server-assets.json" "$project/server-assets.json"

echo "== Godot import =="
started=$(now_ms)
run_checked "$output/import.log" "$godot" --headless --path "$project" --import
import_ms=$(( $(now_ms) - started ))

echo "== Godot asset contract check =="
started=$(now_ms)
code=0
timeout 120 "$godot" --headless --path "$project" --script res://check.gd >"$output/check.log" 2>&1 || code=$?
if [ "$code" -ne 0 ] || grep -nE '(^ERROR:|SCRIPT ERROR|Parse Error:)' "$output/check.log"; then
    echo "Godot asset check failed (exit $code). See $output/check.log" >&2
    cat "$output/check.log" >&2
    exit 1
fi
grep -q '^PASS Phase 2.2/2.3' "$output/check.log" || { echo "Missing PASS line in $output/check.log" >&2; exit 1; }
check_ms=$(( $(now_ms) - started ))
"$python" - "$output/check.log" "$output/godot-check.json" <<'PY'
import json
import sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
record = next(line[len("ASSET_CHECK "):] for line in lines if line.startswith("ASSET_CHECK "))
Path(sys.argv[2]).write_text(json.dumps(json.loads(record), indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY

echo "== Invalid argument failure paths =="
set +e
timeout 60 "$godot" --headless --path "$project" -- --mode=gameplay --quality=ultra >"$output/invalid-quality.log" 2>&1
invalid_quality_code=$?
timeout 60 "$godot" --headless --path "$project" -- --mode=unknown >"$output/invalid-mode.log" 2>&1
invalid_mode_code=$?
timeout 60 "$godot" --headless --path "$project" -- --mode=pose --pose=fly >"$output/invalid-pose.log" 2>&1
invalid_pose_code=$?
timeout 60 "$godot" --headless --path "$project" -- --mode=pose --weapon=asset.missing >"$output/invalid-weapon.log" 2>&1
invalid_weapon_code=$?
set -e
for pair in "quality:$invalid_quality_code" "mode:$invalid_mode_code" "pose:$invalid_pose_code" "weapon:$invalid_weapon_code"; do
    label="${pair%%:*}"; value="${pair##*:}"
    [ "$value" -eq 2 ] || { echo "Expected exit code 2 for invalid $label, got $value" >&2; exit 1; }
done

if [ "$renderer" = "gl_compatibility" ]; then
    backend="Compatibility"
elif [ "$renderer" = "mobile" ]; then
    backend="Forward Mobile"
else
    echo "Unsupported RENDERER=$renderer" >&2
    exit 2
fi

mkdir -p "$output/$renderer"
timings_json="$output/capture-timings.json"
"$python" - "$timings_json" "$build_ms" "$import_ms" "$check_ms" <<'PY'
import json
import sys
from pathlib import Path
Path(sys.argv[1]).write_text(json.dumps({
    "build_ms": int(sys.argv[2]),
    "godot_import_ms": int(sys.argv[3]),
    "godot_check_ms": int(sys.argv[4]),
    "snapshots_ms": {},
}, indent=2) + "\n", encoding="utf-8")
PY

capture() {
    local name="$1"
    shift
    local prefix="$output/$renderer/$name"
    local started_ms
    started_ms=$(now_ms)
    run_checked "$prefix.log" "$godot" --path "$project" --rendering-method "$renderer" \
        --resolution 960x540 --audio-driver Dummy -- "$@" "--snapshot=$prefix.png"
    test -s "$prefix.png"
    if ! grep -q "$backend" "$prefix.log"; then
        echo "Renderer did not use $backend. See $prefix.log" >&2
        exit 1
    fi
    if command -v identify >/dev/null; then
        [ "$(identify -format '%wx%h' "$prefix.png")" = "960x540" ] || {
            echo "Unexpected snapshot size for $name" >&2
            exit 1
        }
    fi
    local elapsed=$(( $(now_ms) - started_ms ))
    "$python" - "$timings_json" "$name" "$elapsed" <<'PY'
import json
import sys
from pathlib import Path
path = Path(sys.argv[1])
data = json.loads(path.read_text(encoding="utf-8"))
data["snapshots_ms"][sys.argv[2]] = int(sys.argv[3])
path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY
    echo "captured $name in ${elapsed} ms"
}

echo "== Snapshots ($renderer) =="
capture cast-gameplay --mode=gameplay --pose=idle --pose-time=0.5
capture cast-low --mode=gameplay --quality=low --pose=idle --pose-time=0.5
capture cast-no-emission --mode=gameplay --pose=idle --pose-time=0.5 --no-emission
capture weapon-tiers --mode=weapon --pose=idle --pose-time=0.5
capture weapon-closeup-moss --mode=weapon-closeup --weapon=asset.moss_iron_spear --pose=idle --pose-time=0.5
capture weapon-closeup-rare --mode=weapon-closeup --weapon=asset.lost_moonspine --pose=idle --pose-time=0.5
capture weapon-closeup-legendary --mode=weapon-closeup --weapon=asset.eclipse_moonspine --pose=idle --pose-time=0.5
capture monster-lineup --mode=monsters --pose=idle --pose-time=0.5
capture monster-attack --mode=monsters --pose=attack --pose-time=0.4
capture guard-idle --mode=pose --pose=idle --pose-time=0.5
capture guard-move --mode=pose --pose=move --pose-time=0.25
capture guard-attack --mode=pose --pose=attack --pose-time=0.4
capture guard-hit --mode=pose --pose=hit --pose-time=0.15
capture guard-death --mode=pose --pose=death --pose-time=0.75
capture guard-interact --mode=pose --pose=interact --pose-time=0.4

if command -v convert >/dev/null; then
    convert "$output/$renderer/cast-gameplay.png" -colorspace Gray "$output/$renderer/cast-grayscale.png"
fi
if command -v montage >/dev/null; then
    montage "$output/$renderer/weapon-closeup-moss.png" "$output/$renderer/weapon-closeup-rare.png" \
        "$output/$renderer/weapon-closeup-legendary.png" -tile 3x1 -geometry 640x360+0+0 \
        "$output/$renderer/weapon-closeups.png"
    montage "$output/$renderer/guard-idle.png" "$output/$renderer/guard-move.png" \
        "$output/$renderer/guard-attack.png" "$output/$renderer/guard-hit.png" \
        "$output/$renderer/guard-death.png" "$output/$renderer/guard-interact.png" \
        -tile 3x2 -geometry 640x360+0+0 "$output/$renderer/guard-actions.png"
fi

echo "PASS Phase 2.3 cast; evidence in $output"
