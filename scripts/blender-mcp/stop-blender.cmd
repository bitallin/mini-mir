@echo off
rem Stop Blender GUI instances serving MCP; headless --background jobs keep running.
setlocal
powershell -NoProfile -Command "$p = Get-CimInstance Win32_Process -Filter \"Name='blender.exe'\" | Where-Object { $_.CommandLine -notmatch '--background' }; if (-not $p) { Write-Host 'Blender MCP instance is not running'; exit 0 }; $p | ForEach-Object { Write-Host ('Stopping Blender MCP instance (PID ' + $_.ProcessId + ')'); Stop-Process -Id $_.ProcessId -Force }"
