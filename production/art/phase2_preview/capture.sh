#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/../../.." && pwd)"
spec="$repo/production/art/phase2_preview"
godot="${GODOT_BIN:-godot}"
blender="${BLENDER_BIN:-blender}"
output="$(realpath -m "${1:-$repo/build/phase2-review}")"
renderer="${RENDERER:-gl_compatibility}"
mkdir -p "$output/project" "$output/source" "$output/$renderer"

"$blender" --background --factory-startup --python-exit-code 1 --python "$spec/build_scene.py" -- "$output/source" >"$output/blender.log" 2>&1
cp "$spec"/godot/* "$output/source/waygate.glb" "$output/project/"
"$repo/tools/development/godot-check.sh" "$godot" --headless --path "$output/project" --import >"$output/import.log" 2>&1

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

capture hud 1600x900 mossgate
capture mossgate 960x540 mossgate
capture cinderwatch 960x540 cinderwatch
capture frostglass 960x540 frostglass
capture left-safe 1170x540 mossgate --notch-left
capture right-safe 1200x540 mossgate --notch-right
capture components 960x540 mossgate --components

if [ "${CHECK_HUD:-0}" = 1 ]; then
    for size in 960x540 1170x540 1200x540; do
        for notch in none notch-left notch-right; do
            options=(mossgate --check-hud)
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
        -- mossgate --replay >"$output/$renderer/hud-replay.log" 2>&1
fi
