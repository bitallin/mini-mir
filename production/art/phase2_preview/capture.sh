#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/../../.." && pwd)"
spec="$repo/production/art/phase2_preview"
godot="${GODOT_BIN:-godot}"
blender="${BLENDER_BIN:-blender}"
mode="${2:-nightfall}"
extra=()
case "$mode" in
    nightfall) ;;
    trial) extra=(--trial) ;;
    field) extra=(--trial --field) ;;
    *) echo 'Usage: capture.sh [output] [nightfall|trial|field]' >&2; exit 2 ;;
esac
output="$(realpath -m "${1:-$repo/build/$mode}")"
renderer="${RENDERER:-gl_compatibility}"
mkdir -p "$output/project" "$output/source" "$output/$renderer"

"$blender" --background --factory-startup --python-exit-code 1 --python "$spec/build_nightfall.py" -- "$output/source" "${extra[@]}" >"$output/blender.log" 2>&1
# A reused generated Godot project must not load retired HUD scripts.
if [[ -f "$output/project/waygate.glb" && -f "$output/project/review.gd" ]]; then
    rm -f -- "$output/project/ground.gdshader" "$output/project/ground.gdshader.uid" "$output/project/palettes.json"
    for retired in trial field career forge relic class; do
        old="$output/project/${retired}_hud.gd"
        rm -f -- "$old" "$old.uid"
    done
fi
cp "$spec"/godot/* "$output/source/waygate.glb" "$output/project/"
"$repo/tools/development/godot-check.sh" "$godot" --headless --path "$output/project" --import >"$output/import.log" 2>&1

if [ "$mode" = trial ] || [ "$mode" = field ]; then
    echo "Prepared articulated trial at $output/project"
    exit 0
fi

capture() {
    local name="$1" size="$2"
    shift 2
    local prefix="$output/$renderer/$name"
    "$repo/tools/development/godot-check.sh" "$godot" --path "$output/project" \
        --rendering-method "$renderer" --resolution "$size" --audio-driver Dummy \
        -- "$@" "--snapshot=$prefix.png" >"$prefix.log" 2>&1
    test -s "$prefix.png"
    if command -v identify >/dev/null; then
        [ "$(identify -format '%wx%h' "$prefix.png")" = "$size" ]
    fi
}

capture hud 1600x900
capture nightfall 960x540
capture common 960x540 --common
capture low 960x540 --quality=low
capture left-safe 1170x540 --notch-left
capture right-safe 1200x540 --notch-right
capture components 960x540 --components

if [ "${CHECK_HUD:-0}" = 1 ]; then
    for size in 960x540 1170x540 1200x540; do
        for notch in none notch-left notch-right; do
            options=(--check-hud)
            if [ "$notch" != none ]; then
                options+=("--$notch")
            fi
            "$repo/tools/development/godot-check.sh" "$godot" --path "$output/project" \
                --rendering-method "$renderer" --resolution "$size" --audio-driver Dummy \
                -- "${options[@]}" >"$output/$renderer/check-$size-$notch.log" 2>&1
        done
    done
fi

if [ "${VIDEO:-0}" = 1 ]; then
    "$repo/tools/development/godot-check.sh" "$godot" --path "$output/project" \
        --rendering-method "$renderer" --resolution 960x540 --audio-driver Dummy \
        --write-movie "$output/$renderer/hud-replay.avi" --fixed-fps 15 --quit-after 39 \
        -- --replay >"$output/$renderer/hud-replay.log" 2>&1
fi
