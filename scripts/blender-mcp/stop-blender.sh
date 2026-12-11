#!/usr/bin/env bash
# Stop the Blender instance started by start-blender.sh (the GUI one serving MCP).
#
# Other Blender jobs may be running on this host, for example headless
# `blender -b -P scripts/art/...` renders from another session. Match on the
# MCP-specific flag so those are left alone. Leaves Xvfb running.
set -euo pipefail

pids=$(ps -eo pid=,args= | awk '$2=="/opt/blender/blender" && /--gpu-backend vulkan/{print $1}')
if [ -z "$pids" ]; then
  echo "Blender MCP instance is not running"
  exit 0
fi

for pid in $pids; do
  kill -TERM "$pid"
done
echo "Stopped Blender MCP instance ($pids)"
