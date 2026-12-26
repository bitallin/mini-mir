@echo off
rem MCP stdio server for the "MCP for Blender" add-on (Windows entry point).
setlocal
set "ROOT=%~dp0..\.."
if "%DISABLE_TELEMETRY%"=="" set "DISABLE_TELEMETRY=1"
if exist "%ROOT%\.venv\Scripts\python.exe" (
  "%ROOT%\.venv\Scripts\python.exe" -m blender_mcp %*
  exit /b %ERRORLEVEL%
)
where uvx >nul 2>nul
if %ERRORLEVEL%==0 (
  uvx mcp-for-blender %*
  exit /b %ERRORLEVEL%
)
echo blender MCP: install mcp-for-blender into %ROOT%\.venv or install uv 1>&2
exit /b 127
