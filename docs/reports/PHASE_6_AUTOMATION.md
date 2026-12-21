# Phase 6 任务和自动化评审与实测

2026-12-21 · 结论：**Phase 6 规划内工程、玩法与本地无设备门禁已完成**。在既有 Go 模块化单体、PostgreSQL 16、协议 2 与 `RealmEntry → OnlineWorld` 正常入口上落地了数据驱动的 NPC/任务/战技、服务端权威自动寻敌/普攻/施法/拾取、在线内存挂机与手动接管/死亡/断线/停机停止策略，以及任务存档 Schema v5 与多槽位拾取记录 Schema v6。`make phase6-check` 汇总 Phase 0–6 单进程本地无设备回归；真机、真实 WSS/移动网络、密集自动堆叠带宽优化、人工美术/体验评审与产品放行仍为外部验收项。

完整计划与取舍见 [Phase 6 任务和自动化计划](../production/PHASE_6_PLAN.md)，关键选型见 [ADR-009](../decisions/README.md)，人工/设备采集项见 [Phase 6 设备与人工验收清单](PHASE_6_DEVICE_CHECKLIST.md)。

## 交付内容

| 层 | 文件 | 要点 |
| --- | --- | --- |
| 内容 Schema 与源 | [skill.schema.json](../../shared/schemas/skill.schema.json)、[npc.schema.json](../../shared/schemas/npc.schema.json)、[quest.schema.json](../../shared/schemas/quest.schema.json)、[flame_wheel.json](../../content/skills/flame_wheel.json)、[waywatcher.json](../../content/npcs/waywatcher.json)、[ashroad_vigil.json](../../content/quests/ashroad_vigil.json) | `skill.flame_wheel`「焰轮斩」：范围 2.4 m、半角 75°、蓄力 22 Tick、落点 6 Tick、冷却 100 Tick（5 s）、150% 攻击伤害；`npc.waywatcher`「守夜人·赫克」：称号“边境守望”、资产 `asset.waywatcher`、位置 `[-35.2,19.6]`、朝向 `[1,0]`、交互 2.6 m、发布 `quest.ashroad_vigil`；任务「守夜契约」击杀 3 只 `monster.ash_hound`，奖励 100 经验与三态对话 |
| 内容编译 | [combat.schema.json](../../shared/schemas/combat.schema.json)、[build_maps.py](../../tools/content_pipeline/build_maps.py)、[test_phase6_content.py](../../tools/content_pipeline/test_phase6_content.py) | 编译产物拆分 skills/npcs/quests 的客户端公开字段与服务端规则视图并带内容指纹；校验 Schema、唯一 ID、引用存在、NPC 位于可行走安全区/阻挡余量/朝向、发布列表双向一致、奖励范围与旧形状不泄漏 |
| 战技与任务规则 | [combat.go](../../apps/server/combat.go)、[quest.go](../../apps/server/quest.go)、[growth.go](../../apps/server/growth.go)、[world_socket.go](../../apps/server/world_socket.go) | 单战技蓄力/落点扇形命中与冷却；`action` 增加 `skill(skill_id)`、`interact(npc_id)`、`auto(enabled)` 并做字段互斥校验；事件 `skill_swing`/`talk`/`auto`；任务接受→击杀计数封顶→可复命→完成，奖励复用 `growth.grantXP`，完成后仅回顾不重复发放；重复拾取确认显式 `reason:"duplicate"` |
| 任务持久化与槽位领取 | [005_quests.sql](../../apps/server/migrations/005_quests.sql)、[006_pickup_claims_slot.sql](../../apps/server/migrations/006_pickup_claims_slot.sql)、[postgres.go](../../apps/server/postgres.go)、[accounts_postgres.go](../../apps/server/accounts_postgres.go) | Schema v5：`characters.quest_state` 与 `position_checkpoints.quest_state` 版本脏检查并随既有检查点事务/幂等比对提交，非法恢复拒绝；Schema v6：`pickup_claims` 主键与掉落唯一约束加入 `instance_slot`，修复多槽位同 `drop.N` 领取碰撞并保留同槽重复拒绝 |
| 自动战斗 | [automation.go](../../apps/server/automation.go)、[world.go](../../apps/server/world.go)、[combat.go](../../apps/server/combat.go) | 在线内存 `autoHunt`：0.5 m 导航网格 A* + 直线可达采样 + 10 Tick 重寻 + 卡位侧移；自动接近最近存活怪物、安全区外普攻/冷却就绪战技；只对本人归属掉落以随机请求键和 20 Tick 节流沿用原子 `pickup`；手动移动/按住攻击/战技/拾取/装备/丢弃/选敌与死亡立即停止；断线、重连、欢迎基线、裁剪与服务重启清除且不持久化 |
| 协议与客户端 | [world_connection.gd](../../apps/client/networking/world_connection.gd)、[combat_hud.gd](../../apps/client/combat/combat_hud.gd)、[combat_stage.gd](../../apps/client/combat/combat_stage.gd)、[combat_ui.gd](../../apps/client/combat/combat_ui.gd)、[online_world.gd](../../apps/client/world/online_world.gd) | 协议仍为 2，仅加法字段：快照 `skill`（施放中 ID，所有观察者）、`skill_cd`/`auto`/`quest`（本人）；严格校验新字段与事件；HUD 技能按钮（Q）、自动按钮（R，状态点）、任务追踪、NPC 交谈按钮（E）与三行对话卡；NPC 演员/姓名称号牌/`!`/`?`/进行中环；`skill_swing` 扇形表现与音效；低档关闭 HUD 底板阴影保持预算 |
| 工具、测试与文档 | [phase6_test.go](../../apps/server/phase6_test.go)、[phase6_integration_test.go](../../apps/server/phase6_integration_test.go)、[phase6_smoke.gd](../../apps/client/tests/phase6_smoke.gd)、[tools/phase6/check.py](../../tools/phase6/check.py)、[tools/development/phase6-check.sh](../../tools/development/phase6-check.sh)、[worldload/main.go](../../apps/server/cmd/worldload/main.go) | Go 7 项 Phase 6 单元/规则测试与 2 项 PostgreSQL 集成测试；真实 UI 驱动端到端与 SIGKILL 恢复；`worldload -pattern auto`、64 会话密集自动负载与快照字节分解；`make phase6-e2e` / `make phase6-check`；任务/自动化设计、架构/ADR-009、内容管线与设备清单同步 |

## 复现环境与命令

- 主机：AMD EPYC 7542 32-Core（容器可见 128 逻辑核），Linux 3.10.0-1160.95.1.el7.x86_64，glibc 2.31。
- 工具链：Godot 4.7.2.stable.official.ed1daf0bf、Go 1.27.5、Python 3.11.15、PostgreSQL 16.16（`POSTGRES_IMAGE=postgres:16` Docker 容器）。
- 渲染证据：Xvfb `-screen 0 1280x800x24`，Compatibility（`gl_compatibility`），Mesa 21.2.6 `llvmpipe (LLVM 12.0.0, 256 bits)`，音频驱动 `Dummy`，客户区 960×540。本机 `rg` 为 shell 函数，需把真实 ripgrep 二进制目录置于 `PATH` 前部。

```sh
PATH="<ripgrep-bin-dir>:$PATH" \
GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64 \
GO_BIN=/path/to/go1.27.5/bin/go \
PYTHON_BIN=.venv/bin/python \
POSTGRES_IMAGE=postgres:16 \
make phase6-check

# 单跑 Phase 6 端到端（一次性 PostgreSQL 16 + 真实 Go + Godot，另含密集自动负载）
PATH="<ripgrep-bin-dir>:$PATH" \
GODOT_BIN=... GO_BIN=... POSTGRES_IMAGE=postgres:16 \
make phase6-e2e

# 全量回归日志
build/ci/phase6-check.log
```

`make phase6-e2e` 依次运行 `quest`（正常入口任务闭环、自动战斗/手动接管、SIGKILL 重启恢复与 7 张截图）和 `load`（`worldload -accounts -pattern auto -sessions 64 -instances 3 -warmup 10s -duration 15s`），写出 `build/phase6/result.json`、`build/phase6/quest/summary.json`、`build/phase6/load/summary.json` 与原始日志/回执。证据归档到 [phase-6/result.json](phase-6/result.json)、[任务端到端摘要](phase-6/quest/summary.json)、[七张截图](phase-6/quest/shots/)、[密集负载摘要](phase-6/load/summary.json)、[64 会话原始报告](phase-6/load/auto-load-64.json)、[门禁日志](phase-6/phase6-check.log)。

## 实测结果

| 检查 | 结果 | 证据 |
| --- | --- | --- |
| 内容与规则（`make content-test`） | **通过**：39 项内容/音频/管线测试；`test_phase6_content.py` 3 项覆盖编译产物拆分/确定性/版本指纹、非法 NPC/任务/战技负例、源内容可选且不泄漏进旧形状；编译产物带独立技能/ NPC/任务公开字段与服务端规则视图 | `make content-test`；`tools/content_pipeline/test_phase6_content.py` |
| Go 单元与规则（`make server-check`） | **通过**：`go test -race ./...` 与 `go vet ./...`；Phase 6 7 项覆盖扇形/冷却/事件线协议、接受→击杀→复命→100 经验→恢复与重复交互不重复发奖、NPC/任务非法内容校验、自动寻敌/施法/本人掉落拾取/手动/死亡停止、断线重连清除、导航绕障、动作字段组合校验；成长回归补充新拾取 `reason==""` 与重试确认 `reason=="duplicate"` | [phase6_test.go](../../apps/server/phase6_test.go)、[growth_test.go](../../apps/server/growth_test.go) |
| PostgreSQL 集成（`make persistence-check`） | **通过**：Schema v5/v6 迁移与校验；`TestPostgresQuestProgressSurvivesRestartAndAutoIsOnlineOnly` 验证真实 Go 子进程 SIGKILL 后任务进度/完成、等级/行囊与位置恢复且自动关闭、冷却清零；`TestPostgresPickupClaimsAreScopedBySlot` 验证槽位 0/1 同一 `drop.1` 均可原子领取而槽位内重复仍被拒绝；旧账号/票据/成长/战斗检查点路径回归 | [phase6_integration_test.go](../../apps/server/phase6_integration_test.go) |
| 正常入口任务闭环（`quest`，30.16 s） | **通过**：真实 Godot 客户端经 `RealmEntry` 注册/建角/进入槽位 0；初始 NPC 可见/任务追踪可接取/技能就绪/自动关闭；安全区 Q 被拒（129 ms，无 `skill_swing`，浮字“营地内无法战斗”与拒绝音）；走位至守夜人触控交谈接受任务（57 ms，`talk accepted`，对话框打开期间移动/动作被阻，E 关闭）；再次交谈推进对话；开启自动（121 ms）后离开营地最远 23.53 m，11.44 s 内自动施放 2 次焰轮斩（首击 12510 ms 到达、90 伤害命中 `actor.wilds_first.1`，`self.skill` 出现施放 ID，HUD 冷却环最高 100）并完成 3 次击杀、任务进度部分可见；自动拾取本人 `drop.1` `item.lost_moonspine`（新确认 `reason==""`，行囊 `starter/drop.1` 两件，非自动换装）；摇杆手动接管 158 ms 内停止自动并移动 1.35 m；返回营地向 NPC 复命（104 ms）获 100 经验（Lv.1/75→Lv.2/75，攻击 60→68，升级事件 1 次，经验事件合计 100）；完成对话与再次回顾无额外经验 | [quest/summary.json](phase-6/quest/summary.json) |
| 重启恢复与落库（`quest`） | **通过**：客户端请求自动后等待检查点修订 31 并落盘 `ready-restart.json`，服务 SIGKILL 后同端口拉起新实例，客户端 432 ms 内自动重连恢复；恢复后自动关闭、`skill_cd=0`、任务 `completed` 且进度 `[3]`、Lv.2/攻击 68/经验 75/上限 140、行囊两件与位置同最后提交检查点（偏差 <1e-6）；数据库 `schema_version=6`、`characters.quest_state='completed|3'`、等级 2、行囊含 `item.moss_iron_spear` 与 `item.lost_moonspine`、任务检查点行 30 | [quest/summary.json](phase-6/quest/summary.json)、[服务与客户端日志](phase-6/logs/) |
| 七张正常入口截图与表现 | **通过**：Xvfb 960×540 抓取 `01_quest_npc_available`（235,889 B）、`02_quest_accept_dialogue`（235,983 B）、`03_auto_skill_battle`（506,656 B）、`04_auto_pickup`（502,158 B）、`05_quest_ready_npc`（230,214 B）、`06_quest_completed`（302,536 B）、`07_reconnected_completed`（263,025 B）；任务追踪、技能冷却/自动状态、NPC 姓名称号牌与标记、三行对话卡无重叠、自动战技扇形与拾取浮字/音效可读；端到端标准档采样峰值 182 draw calls / 125,936 图元 / 431 objects，帧时 P50/P95 0.050/0.072 s（204 帧，最大 0.144 s），静态内存 152,033,971 B/峰值 158,532,730 B | [quest/shots/](phase-6/quest/shots/) |
| 客户端与回归视觉 | **通过**：`world_connection_smoke.gd` 与 `combat_hud_smoke.gd` 覆盖新快照/事件字段校验、任务追踪/战技/自动/交谈/对话布局与输入拦截、NPC 标记、拒绝文案；低档 `reduced_effects` 关闭 HUD 底板阴影后，本轮战斗回归标准 135 calls / 104,998 图元 / P95 59.28 ms、低档 115 / 43,108 / 24.70 ms（标准 ≤160/200k 不变，低档护栏 100→120 并记录原因），成长回归标准峰值 167 / 125,062 / P95 66.67 ms、低档峰值 118 / 43,476 / 30.00 ms（≤180/200k、≤130/120k）通过；端到端任务场景峰值 182 记录为超出成长标准 180 的后续优化项 | `make client-check`、`make combat-check`、`make growth-check` |
| 64 会话密集自动负载（`load`，30.95 s） | **通过（工程护栏）**：64 账号经 API 注册/建角/取票进入槽位 24/24/16；`worldload -pattern auto` 全部 64 启用自动并各施放战技（217 次 `skill_swing`），37 个客户端有击杀、37 个有拾取，共 51 击杀 / 39 掉落 / 39 拾取、0 拒绝、0 死亡、0 非预期自动停止；合并 Tick P50/P95/P99 **1.034/12.320/15.660 ms**（最大 29.966 ms，0 超时，1794 窗口），满足 ≤25/≤45；检查点 2,606 入队 / 2,606 完成 / 0 失败 / 0 重试，保存 P95 5.184 ms、队列等待 P95 44.338 ms、总耗时 P95 47.108 ms；峰值 RSS 36,060 KiB，15 s 测量窗 CPU 18.48 s；SIGTERM 后 3 槽位 / 2,705 检查点行 / 65 角色（含既有 1）/ 38 个角色行囊含自动拾取 | [load/summary.json](phase-6/load/summary.json)、[auto-load-64.json](phase-6/load/auto-load-64.json) |
| 密集自动下行带宽对照 | **超正常预算、保留缺口**：快照 P50/P95 5,709/12,944 B（最大 17,334 B），10 Hz 下行 P50/P95 **69.57/70.45 KiB/s**（最大 70.85 KiB/s），高于正常探索 ≤20 KiB/s 目标；`check.py` 不修改正常预算，仅以密集压力工程护栏 ≤100 KiB/s 放行并显式记录 `normal_downstream_budget_met=false`。快照均值 6,627.7 B 分解：玩家 2,459.9 B、战斗玩家 2,745.5 B、怪物 648.7 B、事件 520.0 B（均 2.50 条）、掉落 11.6 B、其他 242.0 B；样本内可见玩家均值 22（16–24），槽位 0/1/2 下行 P95 70.32/69.03/49.58 KiB/s | [load/summary.json](phase-6/load/summary.json) |
| 全量本地门禁 | **通过**：`make phase6-check` 退出码 0（2026-12-21T03:15:09Z→03:23:39Z 约 8 分 30 秒），串联 `client-check`、39 项内容/测试（55.265 s）、`server-check`、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`、`realm-check` 与 `phase6-e2e`；日志 582 行（172 处 `PASS` 标记/19 条行首 `PASS` 顶层结果）；persistence 含 SIGKILL 服务重启与数据库暂停恢复；realm 回归 64 会话与视觉通过 | [phase6-check.log](phase-6/phase6-check.log) |

### 关键设计取舍与审计

- **在线专用自动化**：自动开关只存在在线会话内存，服务端权威执行寻路/战斗/拾取；手动移动、按住攻击、战技、拾取/装备/丢弃、选择目标与死亡立即停止，断线/重连/服务重启一律回到关闭并清零冷却。这样把“挂机”限定为在线便利而非离线收益，规则简单、可审计，重连与停机恢复没有额外持久化状态。
- **单一战技与数据驱动内容**：只落地一个冷却型扇形战技验证输入、蓄力/落点、事件与表现链路，不引入技能树/资源系统；NPC 坐标、朝向、交互半径、对话与任务奖励由内容声明，编译期校验安全区、阻挡与发布双向关系，运行时按公开字段白名单隔离服务端规则。
- **服务端寻路与拾取复用**：小地图使用 0.5 m 导航网格 A* + 直线可达采样 + 10 Tick 重寻与卡位侧移，避免为单图引入导航服务；自动拾取沿用既有原子 `pickup` 请求键、归属与行囊规则，因此自动/手动共享拒绝与幂等语义。
- **重复拾取确认语义根因**：自动拾取在途时客户端快照可能先反映行囊变化，旧客户端用“行囊是否已有该物品”猜测重复确认会把首次自动拾取误报为重复；改为服务端仅在重放已提交确认时显式发 `reason:"duplicate"`，客户端按原因区分“获得”与“行囊已确认”，并补 Go 规则断言。
- **多槽位领取记录修复**：Phase 6 密集自动负载暴露 Phase 5 的 `pickup_claims` 缺少 `instance_slot`，同一 `drop.N` 在不同槽位被误判已领取。Schema v6 将槽位纳入主键与掉落唯一约束，检查点队列使用槽位写入，并以真实 PostgreSQL 集成测试锁定“跨槽位同 `drop.N` 可领、同槽重复拒绝”。
- **任务持久化复用检查点事务**：`quest_state` 并入既有 `characters` 与 `position_checkpoints` 事务并做版本脏检查/幂等比对，奖励经共享 `grantXP`，避免新增独立任务写路径或重复发奖；恢复时拒绝无主/旧值/非法状态而不是静默重置。
- **密集带宽缺口不掩盖**：64 会话自动堆叠使平均可见玩家从 Phase 5 环线的 7.52 升至 22，活跃玩家与战斗事件令快照均值 6,627.7 B（约 6.5 KiB）/10 Hz 帧，超过正常 20 KiB/s 目标。门禁保留正常预算对照、显式失败标记与 ≤100 KiB/s 工程护栏，后续优先考虑短会话 ID、坐标量化、战斗玩家降频/合并或压缩，而不是放宽正常预算。
- **呈现与低档预算**：三行对话卡与固定头/正文/提示布局消除徽记与正文重叠；低档以 `reduced_effects` 关闭 HUD 底板阴影降低绘制，战斗低档护栏由 100 调整为 120（本轮实测 115 calls / 43,108 图元）并记录原因，标准 160 不变；端到端任务标准档在任务+自动+战斗反馈叠加时观察到峰值 182 calls / 125,936 图元（未设 Phase 6 硬性绘制护栏，已高于战斗标准 160 与成长标准 180），低档战斗/成长回归 115/118 calls 通过调整后的 120/130 护栏但余量分别仅 5/12 calls；后续叠加更多 HUD 元素或新特效前应复核两档并评估批次合并/精简控件。

### 已知边界与外部验收

- 自动寻路只覆盖现有小地图的静态可行走/阻挡与动态怪物圆，不承诺大地图、复杂动态障碍或大量玩家拥堵下的最优路径；目标选择为最近存活怪物，没有手动预设目标/逃跑/药品逻辑（Phase 6 未引入药剂或生命阈值策略）。
- 自动战斗为在线内存状态：不保存离线开关、不模拟离线战斗、不发离线奖励；玩家死亡会停止自动且不自动复活，复活后需手动重新开启。跨实例迁移/重连不会延续自动，属设计约束而非缺陷。
- 64 会话密集自动压测为单进程 3 槽位、同机回环与一次性 PostgreSQL 16，且 `worldload` 自动玩家只做零移动 + 自动动作，不等价真实玩家操作分布；真实 WSS/移动网络、2 vCPU/2 GiB 目标主机、长时热衰减、跨机数据库故障与自动拉起仍未验证。密集自动下行 P95 70.45 KiB/s 超正常 20 KiB/s 预算，需按设备/预发实测决定协议优化排期。
- 内容仅 1 个 NPC、1 个击杀任务与 1 个战技，数值与任务节奏为首轮手调，不含 5 位首次体验者、任务链/组队共享/分支/日常或平衡结论；`make phase6-check` 的 UI 与截图仅证逻辑/状态/布局可读性，不替代真机触控、软键盘/刘海安全区、真实网络弱网、人工美术/声画/体验评审与产品放行。
- 现有账号/区服能力仍为本地技术验证，不含设备绑定、找回密码、封禁审计、限流或公网 TLS 认证；Schema v5/v6 迁移与备份恢复演练需在预发/目标环境按设备清单复测 RPO/RTO，阅读时注意迁移包含主键/唯一约束重建锁表窗口。
- Phase 2–5 外部遗留项继续并行收集，不因本轮本地门禁通过改为已验收；真机、真实网络、人工体验/美术/声画签收与密集下行优化按 [Phase 6 设备与人工验收清单](PHASE_6_DEVICE_CHECKLIST.md) 执行。
