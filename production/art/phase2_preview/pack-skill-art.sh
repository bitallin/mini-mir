#!/usr/bin/env bash
set -euo pipefail
spec="$(cd "$(dirname "$0")" && pwd)"
source_grid="$spec/source/skill-grid.webp"
output="$spec/godot"
slice() {
    local name="$1" crop="$2"
    convert "$source_grid" -crop "625x625+$crop" +repage -resize 128x128 \
        -quality 89 "$output/skill_$name.webp"
}
convert "$source_grid" -crop 625x625+1+1 +repage -resize 132x132 \
    -virtual-pixel edge -set option:distort:viewport 176x176-22-22 -distort SRT 0 +repage \
    -quality 89 "$output/skill_sword.webp"
slice slash 628+1
slice vortex 1+628
slice ice 628+628
convert "$spec/source/skill-flare.webp" -resize 128x128 -quality 89 "$output/skill_flare.webp"
