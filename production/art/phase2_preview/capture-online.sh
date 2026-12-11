#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$repo"
godot="${GODOT_BIN:-godot}"
output="$(realpath -m "${1:-build/phase2-review/online}")"
address="${SERVER_ADDR:-127.0.0.1:18742}"
mkdir -p "$output"
server_pid= first_pid= second_pid=
cleanup() {
    local pid
    for pid in "$first_pid" "$second_pid" "$server_pid"; do
        if [ -n "$pid" ]; then
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
        fi
    done
}
trap cleanup EXIT
make client-import server-build GODOT_BIN="$godot" OUT="$output" >"$output/build.log" 2>&1
"$output/bin/mini-legend-server" -addr "$address" -content "$output/server-content/maps.json" >"$output/server.log" 2>&1 &
server_pid=$!
for i in {1..80}; do
    if curl --silent --fail "http://$address/healthz" >/dev/null; then break; fi
    kill -0 "$server_pid"
    sleep .1
done
curl --silent --fail "http://$address/healthz" >/dev/null

"$godot" --path apps/client --audio-driver Dummy --position 100,35 --resolution 960x540 res://world/online_world.tscn \
    -- --world-url "ws://$address/world" >"$output/first.log" 2>&1 &
first_pid=$!
"$godot" --path apps/client --audio-driver Dummy --position 100,590 --resolution 960x540 res://world/online_world.tscn \
    -- --world-url "ws://$address/world" >"$output/second.log" 2>&1 &
second_pid=$!
first="$(timeout 15 xdotool search --sync --onlyvisible --pid "$first_pid" | head -1)"
second="$(timeout 15 xdotool search --sync --onlyvisible --pid "$second_pid" | head -1)"
sleep 2
import -window "$first" "$output/first-before.png"
import -window "$second" "$output/second-before.png"
xdotool windowfocus "$first" keydown d
sleep 1.1
xdotool keyup d
sleep .7
import -window "$first" "$output/first-after.png"
import -window "$second" "$output/second-after.png"
if rg -n '(^ERROR:|SCRIPT ERROR|Parse Error:)' "$output"/{first,second}.log; then
    exit 1
fi
