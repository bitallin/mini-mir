#!/usr/bin/env bash
set -euo pipefail
command -v rg >/dev/null

log_file=$(mktemp)
trap 'rm -f "$log_file"' EXIT
timeout 90 "$@" 2>&1 | tee "$log_file"
if rg -n '(^ERROR:|SCRIPT ERROR|Parse Error:)' "$log_file"; then
    exit 1
fi
