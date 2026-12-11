#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 ]]; then
    printf 'Usage: %s INSTALL_DIRECTORY\n' "$0" >&2
    exit 2
fi
destination=$(mkdir -p "$1" && cd "$1" && pwd)
download=$(mktemp -d)
trap 'rm -rf "$download"' EXIT

godot_archive=Godot_v4.7.2-stable_linux.x86_64.zip
curl --fail --location --retry 3 --output "$download/$godot_archive" \
    "https://github.com/godotengine/godot/releases/download/4.7.2-stable/$godot_archive"
printf '%s  %s\n' cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4 "$download/$godot_archive" | sha256sum --check -
unzip -q "$download/$godot_archive" -d "$download/godot"
install -m 755 "$download/godot/Godot_v4.7.2-stable_linux.x86_64" "$destination/godot"

blender_archive=blender-4.5.17-linux-x64.tar.xz
blender_url=https://download.blender.org/release/Blender4.5
curl --fail --location --retry 3 --output "$download/$blender_archive" "$blender_url/$blender_archive"
curl --fail --location --retry 3 --output "$download/blender.sha256" "$blender_url/blender-4.5.17.sha256"
checksum=$(awk -v file="$blender_archive" '$2 == file || $2 == "*" file {print $1}' "$download/blender.sha256")
if [[ ! "$checksum" =~ ^[[:xdigit:]]{64}$ ]]; then
    printf 'Missing or ambiguous Blender checksum for %s\n' "$blender_archive" >&2
    exit 1
fi
printf '%s  %s\n' "$checksum" "$download/$blender_archive" | sha256sum --check -
mkdir -p "$destination/blender"
tar -xJf "$download/$blender_archive" --strip-components=1 -C "$destination/blender"
