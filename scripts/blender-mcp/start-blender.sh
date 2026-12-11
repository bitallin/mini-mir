#!/usr/bin/env bash
# Start Blender 4.5 with the MCP add-on on a virtual display.
#
# This host has no monitor and no GPU-backed X server. Blender 4.5 refuses the
# system Mesa 21 llvmpipe (8 SSBO blocks per stage; it needs more), so it runs
# against Mesa 26's software Vulkan (lavapipe) via `--gpu-backend vulkan`.
# The add-on refuses `blender -b` background mode, so Blender runs windowed
# inside Xvfb; it then listens for MCP on 127.0.0.1:9876.
#
# Override BLENDER_BIN / MESA_PREFIX / DISPLAY_NUM to point elsewhere.
set -euo pipefail

BLENDER_BIN="${BLENDER_BIN:-/opt/blender/blender}"
MESA_PREFIX="${MESA_PREFIX:-/opt/mesa-gl}"
DISPLAY_NUM="${DISPLAY_NUM:-97}"
XVFB_LOG="${XVFB_LOG:-/tmp/xvfb-$DISPLAY_NUM.log}"

if [ ! -x "$BLENDER_BIN" ]; then
  echo "Blender not found at $BLENDER_BIN" >&2
  exit 1
fi

export VK_ICD_FILENAMES="${VK_ICD_FILENAMES:-$MESA_PREFIX/share/vulkan/icd.d/lvp_icd.x86_64.json}"
export LD_LIBRARY_PATH="$MESA_PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp/xdg-runtime-blender}"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

if ! xdpyinfo -display ":$DISPLAY_NUM" >/dev/null 2>&1; then
  Xvfb ":$DISPLAY_NUM" -screen 0 1600x900x24 -nolisten tcp -ac >"$XVFB_LOG" 2>&1 &
  for _ in $(seq 1 50); do
    xdpyinfo -display ":$DISPLAY_NUM" >/dev/null 2>&1 && break
    sleep 0.1
  done
fi

exec env DISPLAY=":$DISPLAY_NUM" "$BLENDER_BIN" --gpu-backend vulkan "$@"
