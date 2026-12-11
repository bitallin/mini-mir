#!/usr/bin/env bash
set -euo pipefail

godot_bin=${GODOT_BIN:-godot}
blender_bin=${BLENDER_BIN:-blender}
go_bin=${GO_BIN:-go}
python_bin=${PYTHON_BIN:-.venv/bin/python}
failed=0

check() {
    local label=$1 expected=$2 output
    shift 2
    if output=$(timeout 30 "$@" 2>&1) && [[ "$output" =~ $expected ]]; then
        printf '%s  %s\n' "$label" "${output%%$'\n'*}"
    else
        printf '%s  expected %s. %s\n' "$label" "$expected" "$output" >&2
        failed=1
    fi
}

check Godot '^4\.7\.2\.stable\.' "$godot_bin" --version
check Blender '^Blender 4\.5\.17([[:space:]]|$)' "$blender_bin" --version
check Go '^go version go1\.27\.5[[:space:]]' env GOTOOLCHAIN=go1.27.5 "$go_bin" version
check Python 'Python 3\.(1[0-9]|[2-9][0-9])\.' "$python_bin" --version
check jsonschema '^4\.26\.0$' "$python_bin" -c 'from importlib.metadata import version; print(version("jsonschema"))'
exit "$failed"
