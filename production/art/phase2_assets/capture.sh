#!/usr/bin/env bash
# Build the Phase 2.2 first asset chain, check it in Godot and capture review frames.
set -euo pipefail
repo="$(cd "$(dirname "$0")/../../.." && pwd)"
godot="${GODOT_BIN:-godot}"
blender="${BLENDER_BIN:-blender}"
python="${PYTHON_BIN:-$repo/.venv/bin/python}"
renderer="${RENDERER:-gl_compatibility}"
output="$(realpath -m "${1:-$repo/build/phase2-preview}")"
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

echo "== Phase 2.2 build =="
started=$(now_ms)
"$python" "$repo/tools/asset_pipeline/build.py" --blender "$blender" --out "$assets_out" --client "$repo/apps/client"
build_ms=$(( $(now_ms) - started ))

project="$output/project"
rm -rf "$project"
mkdir -p "$project/assets/generated" "$project/manifests" "$project/specs"
cp "$repo/production/art/phase2_assets/preview/"*.gd \
   "$repo/production/art/phase2_assets/preview/"*.tscn \
   "$repo/production/art/phase2_assets/preview/"*.gdshader \
   "$repo/production/art/phase2_assets/preview/project.godot" "$project/"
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
grep -q '^PASS Phase 2.2' "$output/check.log" || { echo "Missing PASS line in $output/check.log" >&2; exit 1; }
check_ms=$(( $(now_ms) - started ))
"$python" - "$output/check.log" "$output/godot-check.json" <<'PY'
import json
import sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
record = next(line[len("ASSET_CHECK "):] for line in lines if line.startswith("ASSET_CHECK "))
Path(sys.argv[2]).write_text(json.dumps(json.loads(record), indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY

echo "== Invalid quality failure path =="
set +e
timeout 60 "$godot" --headless --path "$project" -- --mode=gameplay --quality=ultra >"$output/invalid-quality.log" 2>&1
invalid_quality_code=$?
timeout 60 "$godot" --headless --path "$project" -- --mode=unknown >"$output/invalid-mode.log" 2>&1
invalid_mode_code=$?
set -e
[ "$invalid_quality_code" -eq 2 ] || { echo "Expected exit code 2 for invalid quality, got $invalid_quality_code" >&2; exit 1; }
[ "$invalid_mode_code" -eq 2 ] || { echo "Expected exit code 2 for invalid mode, got $invalid_mode_code" >&2; exit 1; }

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
Path = __import__("pathlib").Path
Path(sys.argv[1]).write_text(json.dumps({
    "build_ms": int(sys.argv[2]),
    "godot_import_ms": int(sys.argv[3]),
    "godot_check_ms": int(sys.argv[4]),
    "snapshots_ms": {},
}, indent=2) + "\n", encoding="utf-8")
PY

capture() {
    local name="$1"
    local expected_lod="$2"
    shift 2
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
    local lod_line
    lod_line="$(grep -m1 '^VISIBLE_LOD_MESHES ' "$prefix.log" || true)"
    if [ -z "$lod_line" ]; then
        echo "Missing VISIBLE_LOD_MESHES in $prefix.log" >&2
        exit 1
    fi
    if [ "$expected_lod" = "lod1" ]; then
        echo "$lod_line" | grep -q '"SM_Waywatcher_LOD1"' || { echo "$name: character LOD1 not visible" >&2; exit 1; }
        echo "$lod_line" | grep -q '"SM_WaygateArch_LOD1"' || { echo "$name: gate LOD1 not visible" >&2; exit 1; }
        echo "$lod_line" | grep -q '"SM_MossIronSpear_LOD1"' || { echo "$name: spear LOD1 not visible" >&2; exit 1; }
        echo "$lod_line" | grep -q '"SM_FeedbackPickup_LOD1"' || { echo "$name: feedback LOD1 not visible" >&2; exit 1; }
        if echo "$lod_line" | grep -qE '"SM_[A-Za-z]+"'; then
            echo "$name: LOD0 mesh remained visible beside LOD1" >&2
            exit 1
        fi
    else
        echo "$lod_line" | grep -q '"SM_Waywatcher"' || { echo "$name: character LOD0 not visible" >&2; exit 1; }
        echo "$lod_line" | grep -q '"SM_WaygateArch"' || { echo "$name: gate LOD0 not visible" >&2; exit 1; }
        echo "$lod_line" | grep -q '"SM_MossIronSpear"' || { echo "$name: spear LOD0 not visible" >&2; exit 1; }
        echo "$lod_line" | grep -q '"SM_FeedbackPickup"' || { echo "$name: feedback LOD0 not visible" >&2; exit 1; }
        if echo "$lod_line" | grep -q '_LOD1'; then
            echo "$name: LOD1 mesh visible alongside LOD0" >&2
            exit 1
        fi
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
capture gameplay lod0 --mode=gameplay --pose=idle --pose-time=0.5
capture low lod1 --mode=gameplay --quality=low --pose=idle --pose-time=0.5
capture panel lod0 --mode=panel --pose=idle --pose-time=0.5
capture panel-lod1 lod1 --mode=panel --quality=low --pose=idle --pose-time=0.5
capture pose-idle lod0 --mode=pose --pose=idle --pose-time=0.5
capture pose-attack lod0 --mode=pose --pose=attack --pose-time=0.4

if command -v convert >/dev/null; then
    convert "$output/$renderer/pose-idle.png" "$output/$renderer/pose-attack.png" +append \
        "$output/$renderer/attachment-poses.png"
    convert "$output/$renderer/gameplay.png" "$output/$renderer/low.png" +append \
        "$output/$renderer/quality-pair.png"
    convert "$output/$renderer/panel.png" "$output/$renderer/panel-lod1.png" +append \
        "$output/$renderer/equipment-panel-lod-pair.png"
fi

echo "PASS Phase 2.2 asset chain; evidence in $output"
