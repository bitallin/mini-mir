#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 ]]; then
    printf 'Usage: %s TEMPLATE_DIRECTORY\n' "$0" >&2
    exit 2
fi
destination=$(mkdir -p "$1" && cd "$1" && pwd)
archive=$(mktemp)
trap 'rm -f "$archive"' EXIT
curl --fail --location --retry 3 --output "$archive" \
    https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz
printf '%s  %s\n' f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011 "$archive" | sha256sum --check -
unzip -j -o "$archive" templates/android_debug.apk templates/android_source.zip templates/version.txt -d "$destination"
