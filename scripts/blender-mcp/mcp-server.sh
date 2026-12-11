#!/usr/bin/env bash
# MCP stdio server for the Blender add-on (entry point used by .mcp.json).
#
# This host has no Python >= 3.10 and cannot download uv-managed Python builds,
# so prefer the interpreter bundled with the local Blender. Other machines fall
# back to a plain `uvx` that fetches Python itself.
set -euo pipefail

LOCAL_PYTHON="${BLENDER_MCP_PYTHON:-/opt/blender/4.5/python/bin/python3.11}"

if [ -x "$LOCAL_PYTHON" ]; then
  exec env \
    UV_PYTHON_DOWNLOADS=never \
    UV_DEFAULT_INDEX="${UV_DEFAULT_INDEX:-https://mirrors.aliyun.com/pypi/simple}" \
    uvx --python "$LOCAL_PYTHON" mcp-for-blender "$@"
fi

exec uvx mcp-for-blender "$@"
