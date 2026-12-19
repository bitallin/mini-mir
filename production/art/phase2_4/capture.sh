#!/usr/bin/env bash
# Build the Phase 2.4 map sample, validate it and capture map review evidence.
set -euo pipefail
repo="$(cd "$(dirname "$0")/../../.." && pwd)"
godot="${GODOT_BIN:-godot}"
blender="${BLENDER_BIN:-blender}"
python="${PYTHON_BIN:-$repo/.venv/bin/python}"
renderer="${RENDERER:-gl_compatibility}"
output="$(realpath -m "${1:-$repo/build/phase2-4-preview}")"
assets_out="${ASSETS_OUT:-$repo/build/phase2-assets}"
mkdir -p "$output" "$output/$renderer" "$assets_out" "$repo/build/phase2-map" "$repo/build/assets" \
    "$repo/apps/client/assets/generated/maps" "$repo/apps/client/generated"

now_ms() { date +%s%3N; }

run_checked() {
    local log="$1"
    shift
    local code=0
    timeout 180 "$@" >"$log" 2>&1 || code=$?
    if [ "$code" -ne 0 ] || grep -nE '(^ERROR:|SCRIPT ERROR|Parse Error:|SCRIPT ERROR:)' "$log"; then
        echo "Command failed (exit $code): $*" >&2
        tail -30 "$log" >&2 || true
        return 1
    fi
}

echo "== Phase 2.4 prerequisite assets =="
"$blender" --background --factory-startup --python-exit-code 1 --python "$repo/production/generators/beacon.py" -- \
    "$repo/production/art/fixtures/beacon.json" "$repo/apps/client/assets/generated/phase0_beacon.glb" \
    "$repo/build/assets/phase0_beacon.json" >"$output/beacon.log" 2>&1
started=$(now_ms)
"$python" "$repo/tools/asset_pipeline/build.py" --blender "$blender" --out "$assets_out" --client "$repo/apps/client" >"$output/assets-build.log" 2>&1
assets_ms=$(( $(now_ms) - started ))

echo "== Phase 2.4 map scene =="
started=$(now_ms)
"$blender" --background --factory-startup --python-exit-code 1 --python "$repo/production/generators/map_scene.py" -- \
    "$repo/content/maps/nightfall_ashroad.json" "$repo/production/art/maps/nightfall_ashroad.json" \
    "$repo/apps/client/assets/generated/maps/nightfall_ashroad.glb" "$repo/build/phase2-map/scene-report.json" \
    >"$output/map-scene.log" 2>&1
scene_ms=$(( $(now_ms) - started ))
cp "$repo/build/phase2-map/scene-report.json" "$output/scene-report.json"

echo "== Content compile and minimap base =="
started=$(now_ms)
rm -rf "$repo/build/content-manifests"
mkdir -p "$repo/build/content-manifests"
cp "$repo/build/assets/phase0_beacon.json" "$repo/build/content-manifests/"
cp "$assets_out/manifests/"*.json "$repo/build/content-manifests/"
"$python" "$repo/tools/content_pipeline/build_maps.py" "$repo/shared/schemas/map.schema.json" "$repo/content/maps" \
    "$repo/build/content-manifests" "$repo/apps/client/assets/generated" \
    "$repo/apps/client/generated/maps.json" "$repo/build/server-content/maps.json" >"$output/content-build.log" 2>&1
"$python" "$repo/tools/content_pipeline/minimap.py" "$repo/apps/client/generated/maps.json" map.nightfall_ashroad \
    "$output/minimap-base.png" >"$output/minimap.log" 2>&1
compile_ms=$(( $(now_ms) - started ))

project="$output/project"
rm -rf "$project"
mkdir -p "$project/assets/generated/maps"
cp "$repo/production/art/phase2_4/preview/"*.gd \
   "$repo/production/art/phase2_4/preview/"*.tscn \
   "$repo/production/art/phase2_4/preview/"*.gdshader \
   "$repo/production/art/phase2_4/preview/project.godot" "$project/"
cp "$assets_out"/glb/*.glb "$project/assets/generated/"
cp "$repo/apps/client/assets/generated/phase0_beacon.glb" "$project/assets/generated/"
cp "$repo/apps/client/assets/generated/maps/nightfall_ashroad.glb" "$project/assets/generated/maps/"
cp "$repo/apps/client/generated/assets.json" "$repo/apps/client/generated/maps.json" "$project/"
cp "$repo/build/server-content/maps.json" "$project/server-maps.json"
cp "$repo/production/art/maps/nightfall_ashroad.json" "$project/map_style.json"
cp "$repo/build/phase2-map/scene-report.json" "$project/map_scene_report.json"
cp "$output/minimap-base.png" "$project/minimap_base.png"

echo "== Godot import =="
started=$(now_ms)
run_checked "$output/import.log" "$godot" --headless --path "$project" --import
import_ms=$(( $(now_ms) - started ))

echo "== Godot map check =="
started=$(now_ms)
code=0
timeout 120 "$godot" --headless --path "$project" --script res://map_check.gd >"$output/map-check.log" 2>&1 || code=$?
if [ "$code" -ne 0 ] || grep -nE '(^ERROR:|SCRIPT ERROR|Parse Error:)' "$output/map-check.log"; then
    echo "Godot map check failed (exit $code). See $output/map-check.log" >&2
    cat "$output/map-check.log" >&2
    exit 1
fi
grep -q '^PASS Phase 2.4' "$output/map-check.log" || { echo "Missing PASS line in $output/map-check.log" >&2; cat "$output/map-check.log" >&2; exit 1; }
map_check_ms=$(( $(now_ms) - started ))
"$python" - "$output/map-check.log" "$output/map-check.json" <<'PY'
import json
import sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
record = next(line[len("MAP_CHECK "):] for line in lines if line.startswith("MAP_CHECK "))
Path(sys.argv[2]).write_text(json.dumps(json.loads(record), indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY

echo "== Occlusion and blind-route probes =="
started=$(now_ms)
run_checked "$output/occlusion.log" "$godot" --headless --path "$project" -- --mode=occlusion
"$python" - "$output/occlusion.log" "$output/occlusion-metrics.json" <<'PY'
import json
import sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
record = next(line[len("OCCLUSION_REPORT "):] for line in lines if line.startswith("OCCLUSION_REPORT "))
Path(sys.argv[2]).write_text(json.dumps(json.loads(record), indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY
occlusion_ms=$(( $(now_ms) - started ))
started=$(now_ms)
run_checked "$output/blind.log" "$godot" --headless --path "$project" -- --mode=blind
"$python" - "$output/blind.log" "$output/blind-route.json" <<'PY'
import json
import sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
record = next(line[len("BLIND_REPORT "):] for line in lines if line.startswith("BLIND_REPORT "))
Path(sys.argv[2]).write_text(json.dumps(json.loads(record), indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY
blind_ms=$(( $(now_ms) - started ))

echo "== Invalid argument failure paths =="
set +e
timeout 60 "$godot" --headless --path "$project" -- --mode=unknown >"$output/invalid-mode.log" 2>&1; invalid_mode=$?
timeout 60 "$godot" --headless --path "$project" -- --mode=scene --quality=ultra >"$output/invalid-quality.log" 2>&1; invalid_quality=$?
timeout 60 "$godot" --headless --path "$project" -- --mode=scene --span=gigantic >"$output/invalid-span.log" 2>&1; invalid_span=$?
timeout 60 "$godot" --headless --path "$project" -- --mode=scene --anchor=anchor.missing >"$output/invalid-anchor.log" 2>&1; invalid_anchor=$?
timeout 60 "$godot" --headless --path "$project" -- --mode=route --route=route.missing >"$output/invalid-route.log" 2>&1; invalid_route=$?
timeout 60 "$godot" --headless --path "$project" -- --mode=multiplayer --spot=nowhere >"$output/invalid-spot.log" 2>&1; invalid_spot=$?
set -e
for pair in "mode:$invalid_mode" "quality:$invalid_quality" "span:$invalid_span" "anchor:$invalid_anchor" "route:$invalid_route" "spot:$invalid_spot"; do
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

timings_json="$output/capture-timings.json"
"$python" - "$timings_json" "$assets_ms" "$scene_ms" "$compile_ms" "$import_ms" "$map_check_ms" "$occlusion_ms" "$blind_ms" <<'PY'
import json
import sys
from pathlib import Path
names = ["assets_ms", "map_scene_ms", "content_compile_ms", "godot_import_ms", "map_check_ms", "occlusion_ms", "blind_ms"]
values = [int(value) for value in sys.argv[2:]]
data = {name: value for name, value in zip(names, values)}
data["snapshots_ms"] = {}
data["videos_ms"] = {}
Path(sys.argv[1]).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY

capture() {
    local name="$1"
    local size="$2"
    shift 2
    local prefix="$output/$renderer/$name"
    local started_ms
    started_ms=$(now_ms)
    run_checked "$prefix.log" "$godot" --path "$project" --rendering-method "$renderer" \
        --resolution "$size" --audio-driver Dummy -- "$@" "--snapshot=$prefix.png"
    test -s "$prefix.png"
    if ! grep -q "$backend" "$prefix.log"; then
        echo "Renderer did not use $backend. See $prefix.log" >&2
        exit 1
    fi
    if command -v identify >/dev/null; then
        [ "$(identify -format '%wx%h' "$prefix.png")" = "$size" ] || {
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
capture overview 960x540 --mode=overview
capture slots-overview 960x540 --mode=slots
capture camp-spawn-follow 960x540 --mode=scene --anchor=anchor.spawn_camp --span=follow
capture camp-spawn-review 960x540 --mode=scene --anchor=anchor.spawn_camp --span=review
capture camp-spawn-low 960x540 --mode=scene --anchor=anchor.spawn_camp --span=follow --quality=low
capture camp-spawn-ultrawide 1200x540 --mode=scene --anchor=anchor.spawn_camp --span=follow
capture gate-wilds-lookback 960x540 --mode=scene --anchor=anchor.gate_wilds --span=follow
capture fork-follow 960x540 --mode=scene --anchor=anchor.fork --span=follow
capture fork-review 960x540 --mode=scene --anchor=anchor.fork --span=review
capture terrace-approach 960x540 --mode=scene --at=7,10 --span=review
capture orchard-approach 960x540 --mode=scene --at=21,26 --span=crowded
capture boss-arena-review 960x540 --mode=scene --at=30,-12 --span=review
capture multiplayer-gate 960x540 --mode=multiplayer --spot=gate --span=crowded
capture multiplayer-orchard 960x540 --mode=multiplayer --spot=orchard --span=crowded
capture multiplayer-orchard-low 960x540 --mode=multiplayer --spot=orchard --span=crowded --quality=low
capture multiplayer-orchard-ultrawide 1200x540 --mode=multiplayer --spot=orchard --span=crowded
capture multiplayer-arena 960x540 --mode=multiplayer --spot=arena --span=crowded
capture gate-cutaway-off 960x540 --mode=scene --at=-27.6,20 --span=follow --no-cutaway
capture gate-cutaway-on 960x540 --mode=scene --at=-27.6,20 --span=follow
capture minimap 768x576 --mode=minimap

capture_video() {
    local name="$1"
    local size="$2"
    shift 2
    local prefix="$output/$renderer/$name"
    local started_ms
    started_ms=$(now_ms)
    local code=0
    timeout 420 "$godot" --path "$project" --rendering-method "$renderer" --resolution "$size" \
        --audio-driver Dummy --fixed-fps 12 --write-movie "$prefix.avi" -- "$@" >"$prefix.log" 2>&1 || code=$?
    if [ "$code" -ne 0 ] || grep -nE '(^ERROR:|SCRIPT ERROR|Parse Error:)' "$prefix.log"; then
        echo "Video capture failed ($name, exit $code). See $prefix.log" >&2
        tail -25 "$prefix.log" >&2 || true
        return 1
    fi
    test -s "$prefix.avi"
    if ! grep -q "$backend" "$prefix.log"; then
        echo "Video renderer did not use $backend. See $prefix.log" >&2
        exit 1
    fi
    local elapsed=$(( $(now_ms) - started_ms ))
    "$python" - "$timings_json" "$name" "$elapsed" <<'PY'
import json
import sys
from pathlib import Path
path = Path(sys.argv[1])
data = json.loads(path.read_text(encoding="utf-8"))
data["videos_ms"][sys.argv[2]] = int(sys.argv[3])
path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY
    echo "captured video $name in ${elapsed} ms"
}

echo "== Route videos ($renderer) =="
capture_video route-camp-exit-16x9 960x540 --mode=route --route=route.camp_exit --span=follow
capture_video route-loop-side-16x9 960x540 --mode=route --route=route.loop_side --span=follow
capture_video route-loop-side-20x9 1200x540 --mode=route --route=route.loop_side --span=follow

if command -v montage >/dev/null; then
    montage "$output/$renderer/overview.png" "$output/$renderer/camp-spawn-follow.png" \
        "$output/$renderer/gate-wilds-lookback.png" "$output/$renderer/fork-follow.png" \
        "$output/$renderer/orchard-approach.png" "$output/$renderer/boss-arena-review.png" \
        -tile 3x2 -geometry 640x360+0+0 "$output/$renderer/map-review-sheet.png"
    montage "$output/$renderer/gate-cutaway-off.png" "$output/$renderer/gate-cutaway-on.png" \
        -tile 2x1 -geometry 640x360+0+0 "$output/$renderer/gate-cutaway-contrast.png"
fi

echo "PASS Phase 2.4 map sample; evidence in $output"
