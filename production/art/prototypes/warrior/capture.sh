#!/usr/bin/env bash
# Build, validate and capture the open-source warrior prototype in Godot.
set -euo pipefail
repo="$(cd "$(dirname "$0")/../../../.." && pwd)"
godot="${GODOT_BIN:-godot}"
blender="${BLENDER_BIN:-blender}"
python="${PYTHON_BIN:-$repo/.venv/bin/python}"
renderer="${RENDERER:-gl_compatibility}"
output="$(realpath -m "${1:-$repo/build/warrior-prototype}")"
assets_out="${ASSETS_OUT:-$output/assets}"
project="$output/project"
mkdir -p "$output" "$assets_out"

now_ms() { date +%s%3N; }

run_checked() {
    local log="$1"
    shift
    local code=0
    timeout 180 "$@" >"$log" 2>&1 || code=$?
    if [ "$code" -ne 0 ] || grep -nE '(^ERROR:|SCRIPT ERROR|Parse Error:)' "$log"; then
        echo "Command failed (exit $code): $*" >&2
        tail -25 "$log" >&2 || true
        return 1
    fi
}

echo "== Warrior prototype build =="
started=$(now_ms)
"$blender" --background --factory-startup --python-exit-code 1 \
    --python "$repo/production/generators/warrior_prototype.py" -- \
    "$repo/production/art/prototypes/warrior/spec.json" \
    "$assets_out/warrior_prototype.glb" "$assets_out/warrior_prototype.json" "$assets_out/textures" \
    >"$output/build.log" 2>&1 || { tail -30 "$output/build.log" >&2; exit 1; }
build_ms=$(( $(now_ms) - started ))

echo "== Stage preview project =="
rm -rf "$project"
mkdir -p "$project/assets"
cp "$repo/production/art/prototypes/warrior/preview/review.gd" \
   "$repo/production/art/prototypes/warrior/preview/review.tscn" \
   "$repo/production/art/prototypes/warrior/preview/check.gd" \
   "$repo/production/art/prototypes/warrior/preview/project.godot" "$project/"
cp "$assets_out/warrior_prototype.glb" "$project/assets/warrior_prototype.glb"
cp "$assets_out/warrior_prototype.json" "$project/warrior_prototype.json"

echo "== Godot import =="
started=$(now_ms)
run_checked "$output/import.log" "$godot" --headless --path "$project" --import
import_ms=$(( $(now_ms) - started ))

echo "== Godot contract check =="
started=$(now_ms)
code=0
timeout 120 "$godot" --headless --path "$project" --script res://check.gd >"$output/check.log" 2>&1 || code=$?
if [ "$code" -ne 0 ] || grep -nE '(^ERROR:|SCRIPT ERROR|Parse Error:)' "$output/check.log"; then
    echo "Godot warrior check failed (exit $code). See $output/check.log" >&2
    cat "$output/check.log" >&2
    exit 1
fi
grep -q '^PASS Warrior prototype contract' "$output/check.log" || {
    echo "Missing PASS line in $output/check.log" >&2
    cat "$output/check.log" >&2
    exit 1
}
"$python" - "$output/check.log" "$output/godot-check.json" <<'PY'
import json
import sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
record = next(line[len("WARRIOR_CHECK "):] for line in lines if line.startswith("WARRIOR_CHECK "))
Path(sys.argv[2]).write_text(json.dumps(json.loads(record), indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY
check_ms=$(( $(now_ms) - started ))

echo "== Invalid argument failure paths =="
set +e
timeout 60 "$godot" --headless --path "$project" -- --action=fly >"$output/invalid-action.log" 2>&1
invalid_action_code=$?
timeout 60 "$godot" --headless --path "$project" -- --camera=under >"$output/invalid-camera.log" 2>&1
invalid_camera_code=$?
timeout 60 "$godot" --headless --path "$project" -- --quality=ultra >"$output/invalid-quality.log" 2>&1
invalid_quality_code=$?
set -e
for pair in "action:$invalid_action_code" "camera:$invalid_camera_code" "quality:$invalid_quality_code"; do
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
capture attack-0-guard --action=attack --time=0.0 --camera=game
capture attack-1-windup --action=attack --time=0.1 --camera=game
capture attack-2-swing --action=attack --time=0.1667 --camera=game
capture attack-3-impact --action=attack --time=0.2667 --camera=game
capture attack-4-follow --action=attack --time=0.3333 --camera=game
capture attack-5-recover --action=attack --time=0.4333 --camera=game
capture attack-6-guard --action=attack --time=0.5 --camera=game
capture idle-game --action=idle --time=0.8 --camera=game
capture hero-front --action=idle --time=0.8 --camera=front
capture hero-back --action=idle --time=0.8 --camera=back
capture hero-side --action=idle --time=0.8 --camera=side
capture move-jog --action=move --time=0.2 --camera=game
capture hit --action=hit --time=0.15 --camera=game
capture death --action=death --time=1.5 --camera=game
capture interact --action=interact --time=0.6 --camera=game
capture attack-impact-low --action=attack --time=0.2667 --camera=game --quality=low

if command -v montage >/dev/null; then
    montage_font=()
    for candidate in \
        /usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf \
        /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf; do
        if [ -r "$candidate" ]; then
            montage_font=(-font "$candidate" -pointsize 16)
            break
        fi
    done
    if [ "${#montage_font[@]}" -eq 0 ]; then
        echo "No label font found; writing unlabeled attack montage" >&2
    fi
    montage ${montage_font[@]+"${montage_font[@]}"} \
        -label 'f0 guard 0 ms' "$output/$renderer/attack-0-guard.png" \
        -label 'f3 windup 100 ms (Mir f1 85 ms)' "$output/$renderer/attack-1-windup.png" \
        -label 'f5 swing 167 ms (Mir f2 170 ms)' "$output/$renderer/attack-2-swing.png" \
        -label 'f8 impact 267 ms (Mir f3 255 ms)' "$output/$renderer/attack-3-impact.png" \
        -label 'f10 follow-through 333 ms (Mir f4 340 ms)' "$output/$renderer/attack-4-follow.png" \
        -label 'f13 recover 433 ms (Mir f5 425 ms)' "$output/$renderer/attack-5-recover.png" \
        -label 'f15 guard 500 ms (Mir 510 ms total)' "$output/$renderer/attack-6-guard.png" \
        -label 'low quality / LOD1 impact' "$output/$renderer/attack-impact-low.png" \
        -tile 4x2 -geometry 480x270+2+2 "$output/$renderer/attack-mir-beats.png"
    montage "$output/$renderer/hero-front.png" "$output/$renderer/hero-side.png" \
        "$output/$renderer/hero-back.png" -tile 3x1 -geometry 640x360+0+0 \
        "$output/$renderer/hero-views.png"
    montage "$output/$renderer/idle-game.png" "$output/$renderer/move-jog.png" \
        "$output/$renderer/hit.png" "$output/$renderer/interact.png" \
        "$output/$renderer/death.png" -tile 3x2 -geometry 640x360+0+0 \
        "$output/$renderer/clip-overview.png"
fi

echo "PASS Warrior prototype; evidence in $output"
