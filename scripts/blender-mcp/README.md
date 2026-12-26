# Blender MCP（MCP for Blender 2.7.0）

MCP 服务端为 PyPI 包 `mcp-for-blender==2.7.0`（上游 `ahujasid/blender-mcp`，GPL-3.0），
由两个进程组成：

1. **MCP stdio 服务端**：`python -m blender_mcp`，由 Claude Code 按 `.mcp.json` 启动，
   通过 TCP `127.0.0.1:9876` 连接 Blender 插件。
2. **Blender 插件（add-on）**：`blender_mcp.py`，安装在 Blender 用户插件目录并启用；
   Blender 以 GUI 启动时自动在 `127.0.0.1:9876` 监听（`--background` 无头任务不会占用端口）。

## 本机（Windows 11）已完成的配置

- Blender 4.5.17 LTS：`D:\blender\blender-4.5.17-windows-x64\blender.exe`（用户环境变量 `BLENDER_BIN` 与用户 `PATH`）
- 虚拟环境：`.venv`（`tools/content_pipeline/requirements.txt` + `mcp-for-blender==2.7.0`）
- 插件文件：`%APPDATA%\Blender Foundation\Blender\4.5\scripts\addons\blender_mcp.py`
- 插件启用并写入：`%APPDATA%\Blender Foundation\Blender\4.5\config\userpref.blend`
- `DISABLE_TELEMETRY=1`（用户环境变量与 `.mcp.json` 的 `env` 均已设置）
- `.codex/config.toml` 的 `mcp_servers.blender` 同样指向 `D:/projects/mini-mir/.venv/Scripts/python.exe`
  （`-m blender_mcp`，`DISABLE_TELEMETRY=1`），替换了初始快照里失效的 Linux 路径

## 使用

```powershell
# 启动带 MCP 服务的 Blender GUI（默认 127.0.0.1:9876）
.\scripts\blender-mcp\start-blender.cmd

# 只看 MCP 服务的 Blender GUI 是否在监听
Get-NetTCPConnection -LocalPort 9876 -State Listen

# 停止 MCP 的 Blender GUI（不会结束 blender --background 无头构建）
.\scripts\blender-mcp\stop-blender.cmd
```

- MCP 服务端入口：`.mcp.json` 使用 `.venv/Scripts/python.exe -m blender_mcp`；
  POSIX 机器可用 `scripts/blender-mcp/mcp-server.sh`（或在 `.mcp.json` 里改回该脚本）。
- 修改 `.mcp.json` 后需要完全退出并重新打开客户端，或让客户端重连 MCP 服务。
- 若用户配置被重置，可重新启用插件（Blender 内 Preferences → Add-ons → 勾选
  “Interface: MCP for Blender”），或直接运行 `start-blender.cmd`（启动时会兜底启用）。
- 重装/升级插件（例如升级 `mcp-for-blender` 后）：

```powershell
.venv\Scripts\python.exe -m blender_mcp install-addon
```

## 冒烟检查

```powershell
.venv\Scripts\python.exe -c "import socket; s=socket.create_connection(('127.0.0.1',9876),2); s.close(); print('blender socket ok')"
```

通过 MCP 客户端（`mcp.client.stdio`）启动 `.venv\Scripts\python.exe -m blender_mcp` 后调用
`get_scene_info` 或 `execute_blender_code`，可读取当前 Blender 场景（2026-12-26 实测
Blender 4.5.17 LTS、14 个工具、默认场景 3 个对象）。
