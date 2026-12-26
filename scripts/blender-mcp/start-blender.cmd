@echo off
rem Start the Blender GUI that serves MCP on 127.0.0.1:9876.
rem Background builds (blender --background) are separate and not touched.
setlocal
if not defined BLENDER_BIN for /f "tokens=2*" %%A in ('%SystemRoot%\System32\reg.exe query "HKCU\Environment" /v BLENDER_BIN 2^>nul ^| %SystemRoot%\System32\findstr.exe /C:"BLENDER_BIN"') do set "BLENDER_BIN=%%B"
if not defined BLENDER_BIN for %%I in (blender.exe) do set "BLENDER_BIN=%%~$PATH:I"
if not defined BLENDER_BIN if exist "D:\blender\blender-4.5.17-windows-x64\blender.exe" set "BLENDER_BIN=D:\blender\blender-4.5.17-windows-x64\blender.exe"
if not defined BLENDER_BIN (
  echo Blender not found. Set BLENDER_BIN or add Blender to PATH. 1>&2
  exit /b 1
)
start "Blender MCP" "%BLENDER_BIN%" --python-expr "import bpy, addon_utils; addon_utils.enable('blender_mcp', default_set=True) if 'blender_mcp' not in bpy.context.preferences.addons else None" %*
