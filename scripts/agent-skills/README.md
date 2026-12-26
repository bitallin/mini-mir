# 游戏开发技能集（awesome-gamedev-agent-skills 3.1.0）

来源：<https://github.com/gamedev-skills/awesome-gamedev-agent-skills>
（Apache-2.0，`NOTICE` 声明全部技能为原创作品）。本机同步自 Claude 插件市场缓存
`~/.claude/plugins/marketplaces/awesome-gamedev-agent-skills`，修订
`2edd54a2af7234030770e862b155057df79988be`（Release 3.1.0，82 个技能 + `router` 路由技能）。

## 安装位置

- `.claude/skills/`：Claude Code 项目级技能目录（`/router`、`/godot-gdscript`、`/game-feel` 等）。
- `.agents/skills/`：Codex、Gemini CLI、GitHub Copilot 等共享的跨代理技能目录（初始快照已有旧版，
  本次一并更新到 3.1.0 并补齐 `game-loop`、`game-visuals`、`web-game-playtest`）。
- `AGENTS.md` 末尾已加入上游要求的路由提示行，游戏开发任务先加载 `router`。

两份目录是同一来源的完整平铺拷贝（每个技能一个文件夹，包含 `references/`、`scripts/`、`assets/`），
不依赖插件是否启用；`.claude/settings.json` 中的上游 marketplace 配置保留但不作为加载前提。

## 更新

```powershell
# 先更新本机 marketplace 缓存（或自行 git clone 上游后传 --source）
git -C "$HOME\.claude\plugins\marketplaces\awesome-gamedev-agent-skills" pull --ff-only
make skills-sync
make skills-check
```

`scripts/agent-skills/sync.py` 先校验每个 `SKILL.md` 的 front matter `name` 与文件夹名一致，
再在目标父目录暂存整棵树、替换旧目录，失败时回滚；`--check` 逐文件比对 SHA-256 与文件集合。
`AWESOME_GAMEDEV_SKILLS` 或 `--source` 可指向其他上游检出目录。

## 验证

2026-12-26：`make skills-sync` / `make skills-check` 通过（83 技能、每个目标 259 个文件逐文件 SHA-256 一致）；
篡改单文件时 `--check` 报 `1 different` 并非零退出，重新同步恢复；源 front matter `name` 与目录不符时退出 2 且不改动目标。
Claude Code 技能列表在会话启动时加载；安装或更新后需重开会话，`/router` 等才可用。

## 与 Mini Legend 相关的重点技能

- `router`：按任务路由到引擎/领域/品类/流程技能，游戏开发请求先读。
- `godot-*` 16 个：GDScript、节点与场景、信号、动画、着色器、UI、音频、多人、导出、无头测试等（项目为 Godot 4.7.2）。
- `create-game-assets`、`shader-programming`、`camera-systems`、`audio-design`、`game-feel`、`game-ui-ux`、
  `performance-optimization`、`game-visuals`：对应 Blender 资产管线、VFX、镜头、HUD 与音画反馈。
- `rpg`、`save-systems`、`game-ai`、`input-systems`：数值/任务、检查点与迁移、怪物 AI、输入缓冲。
- `game-loop`、`game-jam`、`prototype-fast`：从原型到试玩迭代流程；本项目仍以 `docs/ROADMAP.md` 与
  Phase 评审/验收边界为准，外部技能只作参考，不覆盖项目约定与产品决策。
