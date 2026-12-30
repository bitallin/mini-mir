# Mini Legend

**[月陨之境 · 世界观圣经](docs/design/WORLD_BIBLE.md)**　创作前查阅世界法则、文明演进与首卷《长夜人间》十地志。含剧情结局。地图与运行内容见[世界与地图](docs/design/WORLD_DESIGN.md)。

**[烬月美术工坊](docs/reports/ART_ATELIER.md)**　配置好下方工具链后执行 `make art-open`。也可先执行 `make art-prepare`，从 Godot 的「项目 → 工具 → 烬月美术工坊」打开。[三套候选实景](docs/reports/atelier/board.png) · [打击录像](docs/reports/atelier/trial.mp4) · [美术规范](docs/design/ART_ATELIER.md)

Mini Legend 的产品定位是**暗黑魔幻风格的传奇类 MMORPG 手游**，面向 Android 和 iOS，采用横屏、固定斜俯视的 3D 视角。玩家在同服世界里打怪爆装、换装变强，与其他玩家协作或争夺高价值目标。

Phase 0 已验收，Phase 1 已验证双人联机移动和重连。Phase 2 工程交付已完成（[阶段评审](docs/reports/PHASE_2_REVIEW.md)）：已有[「夜幕」暗黑魔幻样板](docs/reports/PHASE_2_NIGHTFALL.md)、[2.2 正式资产链](docs/reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md)、[2.3 角色/三档武器/怪物样板](docs/reports/PHASE_2_3_ASSET_REVIEW.md)与 [2.4 灰烬古道营地与野外地图样板](docs/reports/PHASE_2_4_MAP_REVIEW.md)；真机/iOS 与人工美术/声画/地图签收见[设备与人工验收清单](docs/reports/PHASE_2_DEVICE_CHECKLIST.md)。Phase 2 的独立试炼原型（单精英、野外、双人、存档、三职业及强化/饰品/词条/领主试验）已被正式世界取代，其代码与对应 `make` 入口已移除，历史证据保留在评审报告中。

**Phase 3 战斗切片规划内范围于 2026-12-19 完成**：正式联机入口（`make server-run` 默认 `map.nightfall_ashroad`）已接入灰烬古道地图、守夜人/怪物正式资产、权威普攻与手动锁定目标（点选怪物/Tab/点目标卡解除）、地面扇形预警与闪避、受击/倒地/营地复活、战斗 HUD（摇杆/普攻/目标蓄力条/锁定环/小地图/倒地遮罩）、四总线音频与断门遮挡渐隐、近战模型避让，以及 PostgreSQL 跨进程检查点保存玩家战斗与地图怪物状态；支持双人共享怪物与断线/进程重启续接。详见 [Phase 3 计划](docs/production/PHASE_3_PLAN.md) 与 [战斗切片评审与实测](docs/reports/PHASE_3_COMBAT.md)（2026-12-19 本地 `make phase3-check` 与 `POSTGRES_IMAGE=postgres:16 make persistence-check` 通过；真机与人工体验按设备清单在外部验收环境采集）。

**Phase 4 成长切片规划内范围于 2026-12-20 完成**：正式联机世界已接入 1–10 级与逐级经验、击杀经验/升级、普通/稀有两档武器与单槽换装、首次引导稀有掉落与限时归属、光柱/品质印/拾取/升级声画反馈、6 格行囊与两步丢弃确认、原子拾取与确认丢失幂等重试，以及 PostgreSQL Schema v3 跨进程保存成长进度与地面掉落；支持双人掉落争夺与断线重试。详见 [Phase 4 计划](docs/production/PHASE_4_PLAN.md) 与 [成长切片评审与实测](docs/reports/PHASE_4_GROWTH.md)（本地 `make growth-check` 与 `make phase4-check` 通过；真机与首次体验者按设备清单在外部验收环境采集）。

**Phase 5 同服在线首个切片规划内范围于 2026-12-20 完成**：新增账号注册/登录/会话撤销、账号归属角色（每区服唯一角色名、每账号 4 角色）、30 s 世界票据与断线/进程重启自动续接、单进程多地图槽位（3 槽位 × 24 人/图）、协议 2 角色名与稀疏战斗增量快照、PostgreSQL Schema v4 账号/角色/槽位存档，以及暗黑魔幻账号/角色入口。`make realm-check` 以一次性 PostgreSQL 16、真实 Go 进程与 Godot 客户端验证 API（含维护拒绝）、双人注册进入/互见/移动/SIGKILL 重启自动恢复/客户端重启重登、64 会话容量与 960×540 两档入口截图；`make phase5-check` 汇总全部本地回归。详见 [Phase 5 计划](docs/production/PHASE_5_PLAN.md) 与 [同服在线评审与实测](docs/reports/PHASE_5_ONLINE.md)（真机、真实网络与人工评审按 [设备清单](docs/reports/PHASE_5_DEVICE_CHECKLIST.md) 在外部验收环境采集）。

**Phase 6 任务和自动化首个切片规划内范围于 2026-12-21 完成**：正式联机世界加入营地 NPC「守夜人·赫克」与「守夜契约」击杀任务、冷却型扇形战技「焰轮斩」、服务端权威自动寻敌/施放/普攻/本人掉落拾取与手动接管及死亡/断线/重启停止策略、任务追踪/NPC 世界牌/技能与自动按钮/交谈对话框 HUD，以及 PostgreSQL Schema v5 任务状态检查点与 Schema v6 多槽位 `pickup_claims` 修复；`make phase6-check` 汇总 Phase 0–6 无设备本地门禁，详见 [Phase 6 计划](docs/production/PHASE_6_PLAN.md) 与 [评审与实测](docs/reports/PHASE_6_AUTOMATION.md)（真机、真实网络、人工体验评审与密集自动堆叠带宽优化按 [设备与人工验收清单](docs/reports/PHASE_6_DEVICE_CHECKLIST.md) 在外部验收/后续处理）。
**Phase 7 地图扩展与对抗规划内范围于 2026-12-21 完成**：新增第二张正式地图 `map.crown_sanctum`、数据驱动双向传送门（Lv≥2 等级门、目标槽位预占、原子地图/位置/检查点与 `settlement_audit(kind="transfer")` 提交、客户端重新取票与中断恢复）、半血狂怒/合作经验/单件无归属史诗竞夺的 Crown Lord BOSS、安全区免伤的 1v1 主动决斗，以及 Schema v7 地图检查点与转图/BOSS/决斗结算审计、每地图样式/小地图/舞台重建、传送门/狂怒/决斗/史诗品质 HUD 呈现；`make phase7-e2e` 以真实 PostgreSQL 16/Go/Godot 与双人探针验证行锁中断恢复、传送/重启/回程与 BOSS/决斗审计，`make phase7-check` 汇总 Phase 0–7 无设备本地门禁。详见 [Phase 7 计划](docs/production/PHASE_7_PLAN.md) 与 [地图扩展与对抗评审](docs/reports/PHASE_7_MAPS_CONFLICT.md)（真机、真实网络、多客户端 BOSS 同屏与双图负载、迁移/备份演练与人工评审按 [设备与人工验收清单](docs/reports/PHASE_7_DEVICE_CHECKLIST.md) 在外部验收环境采集）。

**Phase 8 区服与活动规划内范围于 2026-12-21 完成**：在既有 Go 单体、PostgreSQL 16 与协议 2 上新增 Schema v8 多区服目录（启动注册、500 ms 心跳、2500 ms 离线推导、显式维护跨重启阻断进入、容量/api_base/内容版本）、跨区隔离（全局账号，角色/进入/票据/世界握手按 `realm_id`）、数据驱动活动（`event.ash_tide` 灰烬潮汐 300 s 击杀怪物经验 +50%，仅怪物击杀/合作 BOSS 经验，多活动叠加封顶 200%）、公告（单行 1–60 字、普通/紧急、每区活跃 ≤3、撤销）与 `welcome.bulletin`/顶层 `bulletin` 变化推送、`opsadmin` 离线建号与 RBAC 运营 API（viewer/operator/admin、按区服授权、请求幂等重放/异载荷冲突、同事务审计、运营查询与结算）、以及 `RealmEntry` 多区服选择/公告提示与 `CombatHUD` 活动条/3 行公告横幅；`make phase8-e2e` 以真实 PostgreSQL 16/Go/Godot 通过 `realms`/`ops`/`live`/`release`/`capacity` 五场景（跨区拒绝、权限矩阵、响应丢失重试、表锁回滚、v7→v8 升级/备份恢复/新版本拒绝、双区服 50 会话并发与 9 张 960×540 截图）。详见 [Phase 8 计划](docs/production/PHASE_8_PLAN.md)、[区服与活动评审](docs/reports/PHASE_8_REALMS_OPS.md) 与 [设备与人工验收清单](docs/reports/PHASE_8_DEVICE_CHECKLIST.md)（真机/真实网络、生产发布/备份与运营后台/人工评审按外部清单采集）。

**战斗 HUD 以[「夜幕」统一布局](docs/reports/PHASE_2_HUD.md)为基准。** 正式联机世界由 [combat_hud.gd](apps/client/combat/combat_hud.gd) 统一创建和排列常驻控件，[combat_stage.gd](apps/client/combat/combat_stage.gd) 负责世界表现与战斗反馈；Phase 4–7 的成长、任务、多地图、传送门、BOSS 与决斗扩展沿用同一色板与安全区布局，并由 `combat_hud_smoke.gd` 校验尺寸与遮挡。

**战士职业技能体系（Warrior Class Combat Kit）规划内工程于 2026-12-24 完成**：在既有 Go 20 Hz 权威、协议 2、PostgreSQL Schema v8 与 Godot 4.7.2 上交付 13 技能/9 Buff-Debuff（含攻杀剑术、战意、半月弯刀、刺杀剑术、烈火剑法、野蛮冲撞、开天斩、逐日剑法 8 个新技能），独立 `skill_runtime.go` 数据驱动几何/冲刺/眩晕打断/破甲日灼/附刃引爆/保底触发，协议 2 加法 `skill_toggle`/`skill_proc`/`stun`/`growth.toggles`，角色面板双列 13 技能与开关/快捷栏，原创图标/VFX 着色器/程序化音效与真实 PostgreSQL/Go/Godot 端到端验收；详见[战士技能设计](docs/design/features/warrior/design.md)与[实现验收报告](docs/reports/WARRIOR_COMBAT_KIT.md)。

**战士动作战斗与打击感于 2026-12-24 完成（规划内工程）**：正式角色 `asset.waywatcher` 扩展至 20 条原创程序化动作片段（三连击 a/b/c、受击/眩晕与 10 个主动技能，30 fps，片段时长=服务端施放窗口，GLB 792,360 B < 1 MiB）；服务端权威实现 6 Tick 最后窗口输入缓冲 + 命中后 2 Tick 后摇取消（无协议/数据库迁移，死亡/眩晕/断线/复活/恢复清空，提前按键仍 `casting` 拒绝）；客户端新增 `combat_feel.gd` 参数表、3D 武器拖尾/命中闪光/残影着色器、10 声部 `AudioStreamPlayer3D` 空间音频、hit-stop、镜头轻推、暴击浮字、三连击与链式施放动画切换，低档关闭残影并降级粒子/噪声/闪光。真实 PostgreSQL 16 + Go + Godot 端到端 PASS 134.96 s（21 标准 + 4 低档 960×540 截图，初始 P50/P95/P99 52.52/78.30/113.90 ms、峰值 615 draw calls/138,761 图元，llvmpipe 基线）；无头 `combat_feel_smoke.gd`、动作/特效预览与 Go/内容/资产/角色 e2e 回归通过。详见[战士设计](docs/design/features/warrior/design.md)与[动作战斗验收报告](docs/reports/WARRIOR_ACTION_COMBAT.md)。

**战士双体型、动作状态机与 Boss/PvP 实战于 2026-12-24 完成（规划内工程）**：新增同拓扑 24 骨骼女性正式资产 `asset.waywatcher_female`（守月人，青黛披风/发辫/独立色板与全武器挂点），由规范源骨架按 Blender 姿态矩阵增量重定向并逐片段回检（男女各 25 条 30 fps 动作，新增 `combat_idle/run/turn/knockback/revive`）；客户端接入移动→奔跑、战斗待机、原地转向、重击/普通受击、复活与怪物受击表现；角色创建新增体型选择并随迁移 009 `characters.body`（Schema v9，默认男性）持久化与全链路严格同步；新增 `make warrior-versus-e2e`（`tools/warrior/versus_check.py`）以真实 PostgreSQL 16 + Go + 双渲染客户端验证 Boss 预警/冲撞打断/六技能轮转/狂怒/贡献/击杀与 PvP 开放 PK/决斗/复活，PASS 34.81 s / 22 张截图；主流程 `tools/warrior/check.py` PASS 136.2 s（初始 121.8 s、恢复 7.2 s、低档 pass；初始 P50/P95 51.52/72.22 ms、峰值 615 calls）。详见[战士设计](docs/design/features/warrior/design.md)与[双体型/Boss/PvP 验收报告](docs/reports/WARRIOR_RIGS_AND_VERSUS.md)。

**游戏镜头与多人战斗视图于 2026-12-25 完成（规划内工程）**：固定高斜俯视升级为正交 35°/56°、常态 12.6 m/拥挤 14.0 m/缩放 10.4–14.0 m（主角屏占比 7.37%/6.63%），21 张地图数据驱动并校验；落地分层遮挡（局部视线走廊 Bayer 抖动消隐）、优先级/距离档位/避让世界标签、≥28 单位自动紧凑 HUD、投影像素 LOD/阴影/VFX 预算与 20 m AOI 快照压缩（64 会话容量下行 p95 19.22 KiB/s、Tick p95 9.15 ms）；同场景 5 预设、16:9/19.5:9/20:9、遮挡前后、50 单位群怪/技能暴击、100 单位团战/低档与真实双客户端 BOSS/PvP 及 21 图旅行 e2e 均通过，详见[镜头设计](docs/design/CAMERA_SYSTEM.md)与[验收报告](docs/reports/CAMERA_SYSTEM.md)。

**战士角色美术与近战战斗动画系统重构于 2026-12-25 完成（规划内工程）**：正式男/女战士升级为 Quaternius CC0 65 骨骼基底 + 原创程序化暗钢/鎏金/余烬铠甲（男 2.031 m/女 2.029 m 三银月翼饰与长辫）与 77 骨骼（含武器/披风/战袍/护裙/羽饰挂点），25 条 30 fps 动作（三连击竖劈、10 技能命中帧对齐 `impact_ticks`、自研快速受击与死亡/复活/受击/击倒），3 材质 6 张 256² 贴图与 LOD0 0.36/LOD1 0.42 减面（6,779/6,853 与 2,823/2,851 三角面，单 GLB 2.81 MB），来源/授权/哈希留存 `production/art/external/quaternius/SOURCE.json`；新增按武器真实变换采样的刃轨迹拖尾（`combat_blade_trail.gd`）、关闭全部攻击 VFX 的验收开关、命中 `hitstop` 动画定格与受击 0.05 s 定格、旧装备按骨骼规则/左右分割挂载；新增 `tools/warrior/showcase.py` 在真实 PostgreSQL 16 + Go + Godot 上录制 8 方向 VFX 开/关、连续连击、三武器与野外群战 11 段 960×540 视频并抽帧评审；主流程 `tools/warrior/check.py` PASS 139.9 s（初始 123.3 s、llvmpipe 13.0 FPS，P50/P95 74.19/107.61 ms、峰值 652 calls/155,084 图元）。详见[重构验收报告](docs/reports/WARRIOR_REBUILD.md)、[战士设计 8.6](docs/design/features/warrior/design.md)与 [ADR-021](docs/decisions/README.md)。

[布局基准](docs/reports/phase-2/nightfall/hud.png) · [三职业实战](docs/reports/phase-2/unified/frost.png) · [美术规范](docs/design/ART_DIRECTION.md)

## 本地运行

Linux 开发基线需要 Git、GNU Make、Bash、GNU coreutils、ripgrep、C 编译器和可用的 Docker 守护进程。安装标准版 Godot 4.7.2、Blender 4.5.17 LTS、Go 1.27.5 与 Python 3.10 或更新版本。Go 旧启动器也可通过工具链下载使用指定版本。Godot 和 Blender 各自解压后可通过绝对路径调用。版本来源见 [ADR](docs/decisions/README.md)。

```sh
python3.11 -m venv .venv
.venv/bin/python -m pip install -r tools/content_pipeline/requirements.txt
make check
```

`GODOT_BIN`、`BLENDER_BIN`、`GO_BIN` 和 `PYTHON_BIN` 支持覆盖。二进制变量填可执行文件名或绝对路径。无桌面的 Linux 主机使用 Xvfb 和支持 OpenGL 3.3 的 Mesa 环境。

**Windows 11 本机（2026-12-26 已配置）**：使用 Git Bash（`make` 的配方需要 POSIX shell）。Godot 4.7.2 在 `D:\godot`（`GODOT_BIN` 指向 `*_console.exe`），Blender 4.5.17 LTS 在 `D:\blender`（`BLENDER_BIN`），Go 1.27.5 在 `D:\go`（`GO_BIN`），make/gcc 在 `D:\tools\w64devkit\bin`，ripgrep 在 `D:\tools\bin`，项目虚拟环境为 `.venv`（`PYTHON_BIN=.venv\Scripts\python.exe`，含 `tools/content_pipeline/requirements.txt` 与 `mcp-for-blender==2.7.0`）。以上已写入用户 PATH/环境变量，并设置 `PYTHONUTF8=1`（中文 Windows 默认 GBK 会读坏 UTF-8 文件）与 `DISABLE_TELEMETRY=1`；`D:\tools\bin\xvfb-run` 是直通包装（本机有真实桌面和 GPU，无需 Xvfb）。配置环境变量之前已打开的终端需重开。Blender MCP 见 [scripts/blender-mcp/README.md](scripts/blender-mcp/README.md)：先运行 `scripts\blender-mcp\start-blender.cmd`，`.mcp.json` 的 `blender` 服务端使用 `.venv/Scripts/python.exe -m blender_mcp`；游戏开发技能集（awesome-gamedev-agent-skills 3.1.0，82 技能 + `router`，同步到 `.claude/skills` 与 `.agents/skills`，用 `make skills-sync`/`make skills-check` 更新校验）见 [scripts/agent-skills/README.md](scripts/agent-skills/README.md)，`.mcp.json` 的 `blender` 服务端使用 `.venv/Scripts/python.exe -m blender_mcp`。在 Git Bash 中运行 `make doctor`、`make content`、`make art-prepare`、`make art-open`、`make server-run`/`make client-realm` 等；`make server-run` 与 `make client-realm` 会先按依赖重建内容，直接试玩可运行 `build/bin/mini-legend-server.exe -addr 127.0.0.1:8080 -content build/server-content/maps.json -map map.embermoon_city -maps map.embermoon_city,map.embermoon_wilds,map.nightfall_ashroad,map.bonecrypt_1,map.bonecrypt_2,map.bonecrypt_3,map.bonecrypt_4` 与 `godot --path apps/client res://bootstrap/realm_entry.tscn -- --server-url http://127.0.0.1:8080`。PostgreSQL 16.16 本机便携安装于 `D:\pgsql`（端口 5432，库 `mini_legend`，用户 `mini_legend`；启动脚本 `D:\pgsql\start-pg.cmd`，重启后需手动启动一次）；Docker 与 Android SDK/JDK 尚未安装，依赖 Docker 的容器化持久化/全量 e2e 与 Android 构建门禁暂不可用；设置 `DATABASE_URL` 后 `make server-run`/`make client-realm` 即以 PostgreSQL 持久化试玩。本机已通过的验证见 [开发日志](docs/WORKLOG.md)。

| 命令 | 结果 |
| --- | --- |
| `make doctor` | 校验开发工具链 |
| `make asset` | 导出标尺 GLB 并生成预算和 SHA-256 清单 |
| `make growth-check` | 运行 Phase 4 成长切片回归：9 组 HUD 布局/行囊/拾取按钮、单人首掉/光柱/拾取/换装/升级/拒绝、双人掉落归属争夺、经代理切断验证的确认丢失重试、Xvfb 两档 960×540 截图与绘制/帧时采样；输出 `build/growth/result.json` 与 `build/growth/visual-*/shots/`；`GROWTH_ARGS=--no-visual` 可跳过窗口截图 |
| `make phase6-e2e` | 运行 Phase 6 任务/自动化端到端：一次性 PostgreSQL 16 + 真实 Go + Godot 客户端经 `RealmEntry` 注册建角进入、接取/推进/完成守夜契约、自动战斗/战技/拾取/手动接管、服务 SIGKILL 重启后任务与成长/行囊恢复且自动关闭；另以 `worldload -pattern auto` 采 64 会话 3 槽位密集自动负载与快照字节分解；输出 `build/phase6/result.json` 与七张 960×540 截图 |
| `make phase7-e2e` | 运行 Phase 7 地图扩展与对抗端到端：一次性 PostgreSQL 16 + 真实 Go 两地图进程 + Godot `journey`（正常 UI 注册建角进入、Lv1 传送门等级门、守夜契约/自动升级、行锁阻塞检查点 SIGKILL 中断恢复、正常传送/重启恢复/回程/重进、Crown Lord 呈现与 7 张 960×540 截图）与 `phase7probe` `arena` 双人探针（决斗死亡/认输、合作击杀 Crown Lord、狂怒/竞夺史诗拾取、`settlement_audit` 落库）；输出 `build/phase7/result.json`、摘要、日志与截图；`PHASE7_ARGS=--scenarios journey` 可裁剪场景 |
| `make phase8-e2e` | 运行 Phase 8 区服与活动端到端：一次性 PostgreSQL 16 + 真实 Go 区服/运营进程 + Godot 探针，五场景 `realms`（目录/心跳离线/维护/跨区角色与票据）、`ops`（opsadmin/RBAC/幂等/响应丢失重试/表锁回滚/审计/结算）、`live`（多区服入口/公告/活动条/击杀经验 +50%→基础/紧急公告推送/SIGKILL 重启重连与 9 张 960×540 截图/帧时）、`release`（v7 种子→v8 迁移/备份恢复/重启幂等/schema v9 拒绝）与 `capacity`（两区服并发 25+25 会话、2 槽位、目录在线 50、隔离与 Tick/下行/RSS）；输出 `build/phase8/result.json`、各场景摘要/回执/日志/截图；`PHASE8_ARGS=--scenarios ops` 可裁剪 |
| `make continent-e2e` | 运行第一大陆端到端验收：一次性 PostgreSQL 16 + 真实 Go 17 图区服 + `continentprobe` 与 Godot 客户端，依次验证 `fresh`（新号注册/四 NPC 服务/等级门/首次掉落归属/自动战斗/交易换装/任务/重连与重启持久化）、`portals`（38 条传送边逐一提交与落点，含 `portal.outpost_to_city`）、`smoke`（真实触屏 UI 进城出城任务闭环与 10 张截图/帧时/内存）、`tour`（17 张地图楼层与 10 个 BOSS 预警实拍共 24 张）与 `bosses`（10 个 BOSS 六人队实战、预警/狂怒/竞夺/拒绝/游荡重生与审计落库）；输出 `build/first-continent/result.json`、回执、日志与截图；`CONTINENT_ARGS=--scenarios tour` 可裁剪场景；[第一大陆评审](docs/reports/FIRST_CONTINENT.md) |
| `make continent-check` | 运行第一大陆本地无设备门禁：`client-check`、`content-test`、`server-check` 与 `continent-e2e`，日志写入 `build/ci/continent-check.log`；需 `rg`、`xvfb-run`、Docker PostgreSQL 16、Godot 4.7.2 与 Blender 4.5.17；[评审与证据](docs/reports/FIRST_CONTINENT.md) |
| `make phase6-check` | 运行 Phase 0–6 无设备本地门禁：`client-check`、48 项内容/音频测试、Go 竞态+vet、旧双客户端回归、`combat-check`、`growth-check`、`persistence-check`、`realm-check` 与 `phase6-e2e`，日志写入 `build/ci/phase6-check.log`；[评审与证据](docs/reports/PHASE_6_AUTOMATION.md) |
| `make phase7-check` | 运行 Phase 0–7 无设备本地门禁：`client-check`、48 项内容/音频测试、Go 竞态+vet、旧双客户端回归、`combat-check`、`growth-check`、`persistence-check`、`realm-check`、`phase6-e2e` 与 `phase7-e2e`，日志写入 `build/ci/phase7-check.log`；[评审与证据](docs/reports/PHASE_7_MAPS_CONFLICT.md) |
| `make phase8-check` | 运行 Phase 0–8 无设备本地门禁：`client-check`、46 项内容测试与 7 项音频测试、Go 竞态+vet、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`、`realm-check`、`phase6-e2e`、`phase7-e2e` 与 `phase8-e2e`，日志写入 `build/ci/phase8-check.log`；[评审与证据](docs/reports/PHASE_8_REALMS_OPS.md) |
| `make realm-check` | 运行 Phase 5 同服在线检查：自动启动一次性 PostgreSQL 16 与真实 Go 区服（3 地图槽位），验证区服目录/注册登录/角色/票据/维护拒绝 API，两个 Godot 客户端经 `RealmEntry` 注册建角进入、互见角色名、移动检查点、服务 SIGKILL 后自动票据续接、客户端进程重启重登恢复；`worldload` 驱动 64 账号会话分布于 3 槽位（24/24/16）并采 Tick/带宽/检查点/RSS；Xvfb 960×540 抓取登录与角色选择截图。输出 `build/realm/result.json` 及原始日志/指标/截图；`REALM_ARGS=--scenarios api,online` 可裁剪场景 |
| `make phase5-check` | 运行 Phase 5 无设备本地门禁：`client-check`、48 项内容/音频测试、Go 竞态+vet、旧双客户端回归、`combat-check`、`growth-check`、`persistence-check`（含 Schema v4 账号/成长集成）与 `realm-check`，日志写入 `build/ci/phase5-check.log`；[评审与证据](docs/reports/PHASE_5_ONLINE.md) |
| `make phase4-check` | 运行 Phase 4 无设备本地门禁：`client-check`、48 项内容/音频测试、Go 竞态+vet、旧双客户端回归、`combat-check`、`growth-check` 与 `persistence-check`，日志写入 `build/ci/phase4-check.log`；[评审与证据](docs/reports/PHASE_4_GROWTH.md) |
| `make combat-check` | 运行 Phase 3 正式世界战斗回归：9 组 HUD 布局/触控/选敌、单人完整循环、双人共享怪物、手动锁定目标、TCP 切断续接、Xvfb 两档 960×540 截图与帧时采样；输出 `build/combat/result.json` 与 `build/combat/visual-*/shots/`；`COMBAT_ARGS=--no-visual` 可跳过窗口截图 |
| `make phase3-check` | 运行 Phase 3 无设备本地门禁：`client-check`、48 项内容/音频测试、Go 竞态+vet、旧双客户端回归、`combat-check`（含 `target` 场景与锁定截图断言），日志写入 `build/ci/phase3-check.log`；[评审与证据](docs/reports/PHASE_3_COMBAT.md) |
| `make content` | 由 `content/assets`、`content/maps` 与 `production/art` 参数重建全部已注册资产（当前 73 件）与地图 GLB（当前 21 张，含第一大陆 18 张与凛风哨站）、小地图/样式、地图目录 atlas、大陆/世界底图与图标，校验并编译客户端及服务端内容视图，并同步运行时音频 |
| `make phase2-assets` | 重新生成 9 件夜幕正式感资产（GLB、显式 LOD1、256² 程序化贴图、清单）并暂存发布；[2.2 资产链](docs/reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md) |
| `make phase2-asset-test` | 运行资产管线 37 项测试（清单/失败路径、程序化纹理、Blender 生成器、战士原型来源/契约/确定性） |
| `make warrior-prototype` | 构建独立战士原型（CC0 Quaternius 基础体/动作库 + 原创铠甲弯刀），运行 Godot 契约检查、非法参数失败路径并实拍 16 张 960×540 截图/三张拼图；需 `xvfb-run`；[原型评审](docs/reports/WARRIOR_PROTOTYPE.md) |
| `make warrior-prototype-test` | 运行战士原型 9 项测试（外部来源哈希/CC0、Mir2 时序对齐、纹理确定性、重复构建逐字节一致、GLB 契约、fail-fast 与原子失败保留） |
| `make phase2-preview` | 构建并实拍 2.2 首件资产链（960×540 标准/低档、面板、挂点姿态、画质对照）；需 `xvfb-run`；[2.2 评审](docs/reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md) |
| `make phase2-3-preview` | 构建并实拍 2.3 阵容（标准/低档/关发光/灰阶、三档武器、怪物、守门人六动作）并运行 Godot 契约检查；需 `xvfb-run`；[2.3 评审](docs/reports/PHASE_2_3_ASSET_REVIEW.md) |
| `make phase2-4-preview` | 生成灰烬古道地图场景、小地图并实拍/录像/盲测/遮挡指标；需 `xvfb-run`；[2.4 评审](docs/reports/PHASE_2_4_MAP_REVIEW.md) |
| `make phase2-change-cycle` | 在临时副本中改动一个武器参数，测量 Blender 重建→发布→Godot 导入→契约复验耗时；[改源周期](docs/reports/phase-2/assets/change-cycle.json) |
| `make map-scene` | 由 `MAPS`（默认 19 图，含第一大陆 17 图）的 `content/maps/<map>.json` 与各自 `generator` 风格参数生成各图单一 GLB 与场景报告 |
| `make client-run` | 导入资源并打开桌面技术预览 |
| `xvfb-run -a make preview` | 输出固定相机 PNG 到 `build/preview/gl_compatibility/` |
| `xvfb-run -a make preview RENDERER=mobile` | 使用支持 Vulkan 的环境生成 Mobile 对照图 |
| `make server-run` | 启动 Go 区服/地图实例，默认监听 `127.0.0.1:8080`，默认地图 `MAP_ID=map.nightfall_ashroad`（可用 `MAP_ID=map.crown_sanctum` 启动第二张地图；`MAP_ID=map.phase0_fixture` 可切回旧测试图）。可追加 `SERVER_ARGS` 或直接运行二进制参数 `-instances N`（1–8 地图槽位）、`-maps`、`-realm-id`、`-realm-name`、`-realm-status open|maintenance`；默认拒绝非回环监听，内网/容器试玩时显式加 `-allow-remote` 并配合 `-api-base http://<主机>:<端口>` 声明客户端可达地址。设置 `DATABASE_URL` 后启用 PostgreSQL 持久化（自动迁移至 Schema v9），检查点同步保存玩家位置/战斗/成长进度/任务状态、地面掉落与领取记录、地图检查点与转图/BOSS/决斗结算审计，账号/会话/票据/角色归属/区服目录/公告/活动窗口/运营账号与审计一并持久化，进程重启后恢复；`-api-base` 可声明目录中公网接入地址 |
| `make client-online` | 打开同一地图的正式联机窗口（legacy 匿名/续接令牌入口，用于双人共享怪物/掉落归属/断线回归）。左下摇杆或 WASD/方向键移动，右下普攻或空格攻击（点按单次、按住连击、松开停止）；点选怪物、按 Tab 或点目标卡锁定/解除 7.5 m 内目标（再次点已锁定怪物也解除）；靠近掉落后按 F、点拾取按钮或点掉落标记拾取，按 B 打开行囊选择槽位并穿戴或两步确认丢弃 |
| `make client-realm` | 打开账号/角色入口（`RealmEntry`），先运行 `make server-run`（可设 `DATABASE_URL` 启用 PostgreSQL 账号/存档）；目录有多个区服时显示区服选择行与公告提示，切换区服按 `api_base` 重载角色/公告；注册/登录后创建或选择角色进入世界，支持断线/服务重启自动票据续接与“返回角色”；世界内公告/活动通过 `bulletin` 推送与 HUD 活动条/公告横幅呈现。`REALM_SERVER_URL` 可修改默认 `http://127.0.0.1:8080` |
| `curl --fail http://127.0.0.1:8080/healthz` | 读取进程健康状态 |
| `make multiplayer-check` | 启动一个 Go 进程和两个无头客户端，切断其中一个连接并验证自动重连，日志与数据保存在 `build/multiplayer/` |
| `make multiplayer-touch-check` | 经移动连接页和模拟屏幕触摸运行同一双客户端检查，证据保存在 `build/multiplayer-touch/`；`MULTIPLAYER_ARGS=--windowed` 可运行两个窗口 |
| `make android-pack-check` | 使用 Android 导出预设生成资源包，在独立目录加载并验证连接页和地图数据 |
| `make android-debug` | 生成并检查签名后的 Android arm64 调试 APK；需要下述移动构建依赖 |
| `make persistence-check` | 自动创建临时 PostgreSQL，验证写入受阻和提交响应丢失后的重试、服务崩溃及数据库暂停后的双客户端恢复，以及战斗状态、成长进度、任务状态与地面掉落跨 Go 进程重启恢复（当前 Schema v7、原子拾取 `pickup_claims`、真实子进程 SIGKILL 与端点重启）。日志与数据保存在 `build/persistence/` |
| `make weak-network-check` | 在隔离的 Linux 容器中用 `tc netem` 注入 40/150/300 ms 往返延迟以及 150 ms 下 1%/5% 丢包，运行双 Godot 客户端断线与重连回归。结果保存在 `build/weak-network/`；`WEAK_NETWORK_ARGS="--samples 3"` 可重复采样 |
| `make postgres-check` | 在临时数据库中复验幂等事务和逻辑备份恢复 |
| `make world-load` | 启动内存模式 Go 世界进程，默认以 24 个回环 WebSocket 会话各 10 Hz 输入采 15 s 负载，输出 Tick、快照、下行与 RSS 到 `build/world-load/world-load.json`；`WORLD_LOAD_ARGS="-sessions 12 -duration 5s"` 可调参；`-instances N -map map.nightfall_ashroad -pattern rotate|route|loop -accounts` 支持多槽位/账号票据/环线移动压测 |
| `make world-load-postgres` | 以一次性 PostgreSQL 16 容器运行同一 24 会话负载，记录检查点队列/保存/总耗时并核对角色与检查点行数，输出 `build/world-load/world-load-postgres-24.json`；`POSTGRES_IMAGE` 可指定镜像；`make worldload-build` 后可运行 `build/bin/worldload` 支持 64 会话、多槽位、`-accounts` 票据与 `-pattern loop` 环线移动（`make realm-check` 已自动覆盖） |
| `make warrior-check` | 运行战士专项检查：内容管线（含 13 技能/保底/图标确定性）、Go `TestWarrior*` 13 项（含动作缓冲/取消/中断 2 项）与无头 `combat_feel_smoke.gd` |
| `make warrior-e2e` | 运行战士端到端验收：一次性 PostgreSQL 16 + 真实 Go + Godot 客户端，从真实 UI 学习/装配/实战攻杀、战意、半月、刺杀、冲撞、烈火、开天、逐日，验证 Buff/Debuff/眩晕/破甲/日灼/姿态、三连击、真实输入缓冲后摇取消、`feel` 计数与重启恢复，输出 `build/warrior/result.json`、21 张标准 + 4 张低档 960×540 截图与帧时/内存指标；需先用 `make content`/`make server-build` 准备内容与二进制（或直接调用 `tools/warrior/check.py`） |
| `make warrior-versus-e2e` | 运行战士双客户端 Boss/PvP 端到端验收：一次性 PostgreSQL 16 + 真实 Go 全区服 + 两个渲染 Godot 客户端经 `RealmEntry` 建角（男/女）进入灰烬野外，侦察触发地图检查点定位随机 Boss 巢，验证侧翼/预警/`wild_charge` 打断眩晕 20 Tick/六技能轮转/半血狂怒/合作贡献/击杀，以及营地外自由 PK 命中、决斗邀请接受、决斗击杀、60 Tick 复活与 `revive` 片段；输出 `build/warrior-versus/result.json`、22 张 960×540 截图与帧时；需先 `make content`/`make server-build`（或直接调用 `tools/warrior/versus_check.py`） |
| `make warrior-fx-preview` | 渲染 11 例战士技能地面特效接触表与单张 PNG 到 `build/warrior-fx/`；需 `xvfb-run` |
| `make warrior-animation-preview` | 用真实 `waywatcher.glb` 与 `waywatcher_female.glb` 分别渲染 20 个采样动作片段 × 3 关键帧到 `build/anim-preview/male` 与 `build/anim-preview/female`（locomotion 新增 5 片段、三连击/受击/眩晕与 10 主动技能）；需 `xvfb-run` |
| `make warrior-feel-preview` | 渲染 3D 武器拖尾（弧/线）、命中闪光与骨骼姿势残影 4 张 PNG 到 `build/feel-preview/`；需 `xvfb-run` |
| `make travel-check` | 运行地图、导航与传送专项检查：`test_atlas_content.py` 7 项、Go `TestTravel|TestNavigate|TestCrossMap|TestWaypoint|TestRandom|TestWayfinder|TestValidAction|TestValidateAtlas|TestRealAtlas` 与无头 `map_smoke.gd` |
| `make travel-e2e` | 运行地图、导航与传送端到端验收：一次性 PostgreSQL 16 + 真实 Go 18 图区服 + 双渲染 Godot 客户端（同行者 + 主客户端），经真实触摸 UI 验证小地图/三层大地图/键盘/标记/筛选/先行补给、定点传送（20/跨大陆 45 金币与冷却）、跨图寻路自动进传送门与到访解锁、手动/停止打断、不可达/等级门/战斗锁/安全区/禁传区拒绝、随机卷轴安全落点（30 s 零受伤）、回城卷轴、主城→墓窟1→墓窟2 多跳、跨大陆哨站传送与入口寻路、审计/检查点/重启恢复与低档画质，输出 `build/travel/result.json`、43 张标准 + 4 张低档 + 1 张同行者 960×540 截图与帧时/内存；[实现验收](docs/reports/MAP_TRAVEL_SYSTEM.md) |
| `make camera-check` | 运行 `camera_smoke.gd` 无头校验与 `tools/camera/check.py` 20 个渲染场景（同场景 5 预设、16:9/19.5:9/20:9 探索、遮挡前后、50 单位群怪/技能暴击、100 单位团战/低档），输出 `build/camera/bench/result.json` 与截图；`GODOT_BIN=<4.7.2>` |
| `make camera-bench` | 只运行渲染场景对比 `tools/camera/check.py`（需 Xvfb + OpenGL；可用 `CAMERA_ARGS=--only=presets_960x540` 裁剪） |
| `make camera-e2e` | 汇总镜头渲染场景 + 真实 PostgreSQL/Go/Godot 双客户端 BOSS/PvP（`warrior-versus-e2e`）与 21 图旅行（`travel-e2e`）验收 |
| `make check` | 运行内容、Godot、Go、双客户端、PostgreSQL 故障恢复和弱网回归 |
| `tools/development/ci-check.sh` | 与 CI 相同的全量回归及 PostgreSQL 备份恢复检查，日志保存在 `build/ci/` |

Godot 手动打开前先执行 `make client-import`。发布时从干净检出生成部署产物，版本配对与回滚方式见 [工程结构](docs/architecture/PROJECT_STRUCTURE.md)。

弱网回归需要 Linux Docker 守护进程、容器内 `NET_ADMIN` 能力及可从测试进程访问的 Docker bridge。首次运行构建测试镜像并安装 `iproute2`，可用 `NETEM_BASE_IMAGE` 覆盖默认 Python 基础镜像。延迟和丢包仅应用于一次性容器的回环设备；代理会分段终止 TCP，因此测试能覆盖该中间 TCP 跳上的重传及队首阻塞，不能代替端到端移动网络测量。丢包是随机的，每次的具体丢包和耗时会不同；测试会核对配置、回显延迟和客户端运行期间确有丢包。可用 `WEAK_NETWORK_ARGS="--profile rtt150-loss5 --samples 3"` 单独复跑一档。

GitHub Actions 配置位于 `.github/workflows/phase1.yml`，在 push、pull request 和手动触发时执行全量回归及 Android 调试构建，并上传对应证据。安装工具需要访问 Godot 和 Blender 官方下载站；联机回归还需要 Docker 镜像及容器网络管理能力。仓库已连接 GitHub，首次托管运行在 Godot 导入和 Android 构建环境准备阶段失败，详细记录见 Phase 1 阶段报告；iOS 构建尚未接入。

Android 构建需要 OpenJDK 17、Android SDK Platform 36、Build Tools 36.1.0、Platform Tools，以及 Godot 4.7.2 stable 的 `android_debug.apk`、`android_source.zip` 和 `version.txt` 导出模板。可从官方 `.tpz` 中提取三个文件到同一目录后执行：

```sh
make android-debug GODOT_BIN=/path/to/godot \
  ANDROID_JAVA=/path/to/jdk17 ANDROID_SDK=/path/to/android-sdk \
  ANDROID_TEMPLATES=/path/to/godot-4.7.2-templates
```

产物为 `build/android/mini-legend-debug.apk`，使用仅供调试的本地密钥，不能用于发布。构建使用独立的 `build/android-env/` 编辑器设置及密钥，检查 APK 签名、权限、启动入口和 provider authority；Gradle 首次构建需要下载依赖。网络受限时可用 `GRADLE_ARCHIVE=/path/to/gradle-8.11.1-bin.zip` 提供已下载的发行包，脚本会核对固定 SHA-256。不同构建目录或 CI 运行的调试密钥可能不同，不能假定可覆盖安装。

手动联机时，先在一个终端运行 `make server-run`，再依次打开两个 `make client-online` 窗口。使用 `SERVER_ADDR` 和 `WORLD_URL` 配对修改回环端口。自动验证可用 `xvfb-run -a make multiplayer-check MULTIPLAYER_ARGS=--windowed` 在虚拟显示中跑两个桌面窗口。

移动端启动后进入技术连接页，可输入 `wss://主机/world`；受控开发网络也可输入 `ws://主机:端口/world`。进入地图后拖动左下圆形控件移动，松手、取消触摸或应用失焦时停止输入，右上角可返回连接页。调试包尚未在手机上验证；真实设备必须使用可从设备访问的服务地址，手机上的 `127.0.0.1` 指向手机本身。

正常停止服务可发送 SIGTERM 或 SIGINT：服务冻结世界并最多等待 10 秒以保存最终位置，无法完成时以非零状态退出；强制终止仍可能丢失上次检查点后的移动。

使用持久化联机时，将 `DATABASE_URL` 设置为专用 PostgreSQL 16 开发库的连接字符串后运行 `make server-run`。服务端启动时检查并执行版本化迁移，连接失败时退出。未设置该变量时沿用本地内存模式。自动化测试自建临时容器并在结束后清理，可通过 `POSTGRES_IMAGE` 指定 PostgreSQL 16 镜像。客户端进程持有本地测试续接令牌，重启服务期间保留客户端窗口即可自动恢复。

- [当前状态](docs/PROJECT_STATUS.md) · [Phase 1 阶段评审](docs/reports/PHASE_1_REVIEW.md) · [Phase 0 评审](docs/reports/PHASE_0_REVIEW.md) · [路线图](docs/ROADMAP.md)
- [产品基线](docs/product/PRODUCT_VISION.md) · [玩法设计](docs/design/GAME_DESIGN.md) · [总体架构](docs/architecture/SYSTEM_ARCHITECTURE.md)
- [内容管线](docs/production/CONTENT_PIPELINE.md) · [资产管线](docs/production/ASSET_PIPELINE.md) · [验收标准](docs/standards/QUALITY_GATES.md)

- [Phase 2 实施计划](docs/production/PHASE_2_PLAN.md) · [Phase 2 完整收口计划](docs/production/PHASE_2_COMPLETION_PLAN.md) · [Phase 2 阶段评审与无真机收口](docs/reports/PHASE_2_REVIEW.md) · [设备与人工验收清单](docs/reports/PHASE_2_DEVICE_CHECKLIST.md)
- [Phase 3 战斗切片计划](docs/production/PHASE_3_PLAN.md) · [Phase 3 战斗切片评审与实测](docs/reports/PHASE_3_COMBAT.md) · [实测回执](docs/reports/phase-3/combat-result.json) · [持久化门禁日志](docs/reports/phase-3/persistence-check.log) · [锁定目标截图](docs/reports/phase-3/screenshots/standard/03b_target_lock.png)
- [Phase 4 成长切片计划](docs/production/PHASE_4_PLAN.md) · [Phase 4 成长切片评审与实测](docs/reports/PHASE_4_GROWTH.md) · [设备与人工验收清单](docs/reports/PHASE_4_DEVICE_CHECKLIST.md) · [实测回执](docs/reports/phase-4/growth-result.json) · [门禁日志](docs/reports/phase-4/phase4-check.log) · [成长截图](docs/reports/phase-4/screenshots/standard/02_bag_compare.png)
- [Phase 5 同服在线计划](docs/production/PHASE_5_PLAN.md) · [Phase 5 同服在线评审与实测](docs/reports/PHASE_5_ONLINE.md) · [设备与人工验收清单](docs/reports/PHASE_5_DEVICE_CHECKLIST.md) · [实测回执](docs/reports/phase-5/result.json) · [门禁日志](docs/reports/phase-5/phase5-check.log) · [账号入口截图](docs/reports/phase-5/screenshots/01_realm_login.png)
- [Phase 6 任务和自动化计划](docs/production/PHASE_6_PLAN.md) · [Phase 6 评审与实测](docs/reports/PHASE_6_AUTOMATION.md) · [设备与人工验收清单](docs/reports/PHASE_6_DEVICE_CHECKLIST.md) · [实测回执](docs/reports/phase-6/result.json) · [门禁日志](docs/reports/phase-6/phase6-check.log)
- [Phase 7 地图扩展与对抗计划](docs/production/PHASE_7_PLAN.md) · [评审与实测](docs/reports/PHASE_7_MAPS_CONFLICT.md) · [设备与人工验收清单](docs/reports/PHASE_7_DEVICE_CHECKLIST.md) · [实测回执](docs/reports/phase-7/result.json) · [门禁日志](docs/reports/phase-7/phase7-check.log) · [探索与对抗规则](docs/design/features/exploration/design.md)
- [Phase 8 区服与活动计划](docs/production/PHASE_8_PLAN.md) · [评审与实测](docs/reports/PHASE_8_REALMS_OPS.md) · [设备与人工验收清单](docs/reports/PHASE_8_DEVICE_CHECKLIST.md) · [实测回执](docs/reports/phase-8/result.json) · [区服与活动规则](docs/design/features/events/design.md)
- [夜幕场景与渲染复测](docs/reports/PHASE_2_NIGHTFALL.md) · [战斗 HUD 验收](docs/reports/PHASE_2_HUD.md) · [2.2 资产链评审](docs/reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md) · [2.3 资产样板评审](docs/reports/PHASE_2_3_ASSET_REVIEW.md) · [2.4 灰烬古道地图评审](docs/reports/PHASE_2_4_MAP_REVIEW.md)
- [战士职业技能体系设计](docs/design/features/warrior/design.md) · [战士职业技能体系实现验收](docs/reports/WARRIOR_COMBAT_KIT.md) · [战士实测回执](docs/reports/warrior/result.json) · [特效接触表](docs/reports/warrior/fx-preview/contact.png)
- [战士动作战斗与打击感实现验收](docs/reports/WARRIOR_ACTION_COMBAT.md) · [动作战斗实测回执](docs/reports/warrior-action/result.json) · [动作接触表](docs/reports/warrior-action/animation-preview/sheet_basic.png) · [动作战斗截图](docs/reports/warrior-action/screenshots/13b_combo_finisher.png)
- [战士双体型、动作状态机与 Boss/PvP 实战验收](docs/reports/WARRIOR_RIGS_AND_VERSUS.md) · [主流程实测回执](docs/reports/warrior-battlefield/e2e/result.json) · [Boss/PvP 实测回执](docs/reports/warrior-battlefield/versus/result.json) · [男女动作对比](docs/reports/warrior-battlefield/animation/rig_compare.png) · [PvP 复活截图](docs/reports/warrior-battlefield/versus/shots/pvp_b_pvp_respawn.png)
- [战士原型与传奇默认挥刀对齐评审](docs/reports/WARRIOR_PROTOTYPE.md) · [开源来源与授权](production/art/prototypes/warrior/SOURCES.md)
- [第一大陆 · 烬月大陆评审与实测](docs/reports/FIRST_CONTINENT.md) · [第一大陆内容清单](docs/reports/first-continent/continent-manifest.json) · [实测回执](docs/reports/first-continent/result.json)
- [地图、导航与传送系统设计](docs/design/features/travel/design.md) · [地图、导航与传送实现验收](docs/reports/MAP_TRAVEL_SYSTEM.md) · [实测回执](docs/reports/travel/result.json) · [新地图接入规范](docs/design/features/travel/design.md#10-新地图接入规范onboarding-guide)
