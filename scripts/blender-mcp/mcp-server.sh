#!/usr/bin/env bash
# MCP stdio server for the "MCP for Blender" add-on (POSIX entry point).
#
# Prefer the project virtualenv (pip install mcp-for-blender==2.7.0), which
# also ships the matching Blender add-on (`python -m blender_mcp install-addon`).
# Fall back to uvx on machines that only have uv.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
export DISABLE_TELEMETRY="${DISABLE_TELEMETRY:-1}"

for PY in "${BLENDER_MCP_PYTHON:-}" "$ROOT/.venv/bin/python" "$ROOT/.venv/Scripts/python.exe"; do
  if [ -n "$PY" ] && [ -x "$PY" ] && "$PY" -c 'import blender_mcp' >/dev/null 2>&1; then
    exec "$PY" -m blender_mcp "$@"
  fi
done

if command -v uvx >/dev/null 2>&1; then
  exec uvx mcp-for-blender "$@"
fi

echo "blender MCP: install mcp-for-blender into $ROOT/.venv or install uv" >&2
exit 127
