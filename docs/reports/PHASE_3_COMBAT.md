# Phase 3 战斗切片评审与实测

2026-12-19 · 结论：**Phase 3 规划内的工程、玩法和验收门禁已全部完成**。正式世界接入灰烬古道地图、守夜人/怪物正式资产、权威普攻与怪物预警、自动/手动锁定目标、受击/倒地/复活、战斗 HUD、程序化声画反馈与 PostgreSQL 跨进程战斗检查点。`make phase3-check` 与 `POSTGRES_IMAGE=postgres:16 make persistence-check` 均通过；完整证据与复现入口见下。外部真机设备与真人受试者的采集步骤保留在[设备/人工验收清单](PHASE_2_DEVICE_CHECKLIST.md)，本地可复现的替代证据与差距在本报告列明。

完整计划与取舍见 [Phase 3 战斗切片计划](../production/PHASE_3_PLAN.md)。

## 交付内容

| 层 | 文件 | 要点 |
| --- | --- | --- |
| 内容 | [monster.schema.json](../../shared/schemas/monster.schema.json)、[combat.schema.json](../../shared/schemas/combat.schema.json)、`content/monsters/*.json`、`content/combat/ashroad_slice.json` | 数据驱动怪物数值/时序与玩家切片规则；`standoff_radius_m` 玩家避让半径、`target_select_range_m` 手动选敌范围；`asset.ash_hound`/`asset.barkkin` 显式映射到怪物 ID |
| 编译与运行时资源 | [build_maps.py](../../tools/content_pipeline/build_maps.py)、[sync_runtime.py](../../tools/content_pipeline/sync_runtime.py)、[test_combat_content.py](../../tools/content_pipeline/test_combat_content.py)、[test_runtime_sync.py](../../tools/content_pipeline/test_runtime_sync.py) | 校验 Schema、跨引用、数值/几何关系与落点；顶层 `combat` 双视图；18 条程序化音频按来源账本哈希校验复制到客户端（696,244 B） |
| 服务端 | [navigation.go](../../apps/server/navigation.go)、[combat.go](../../apps/server/combat.go)、[combat_test.go](../../apps/server/combat_test.go)、[combat_integration_test.go](../../apps/server/combat_integration_test.go)、`migrations/002_combat.sql`，以及 [world.go](../../apps/server/world.go)、[world_socket.go](../../apps/server/world_socket.go)、[main.go](../../apps/server/main.go)、[postgres.go](../../apps/server/postgres.go)、[postgres_integration_test.go](../../apps/server/postgres_integration_test.go) | 同一世界线程内结算移动/战斗/AI；可行走多边形/走廊与阻挡体；`action` 攻击/目标选择协议；快照 `combat` 子视图（含 `target`）与按观察者事件游标；PostgreSQL Schema v2 角色与地图战斗检查点、SIGKILL 恢复 |
| 客户端 | [combat_stage.gd](../../apps/client/combat/combat_stage.gd)、[combat_hud.gd](../../apps/client/combat/combat_hud.gd)、[combat_actor.gd](../../apps/client/combat/combat_actor.gd)、[combat_audio.gd](../../apps/client/combat/combat_audio.gd)、预警/斩击/地表/暗角着色器，[world_connection.gd](../../apps/client/networking/world_connection.gd)、[online_world.gd](../../apps/client/world/online_world.gd) | 正式地图/断门/角色/怪物舞台；HUD 与怪物屏幕命中/锁定环/目标卡解除/Tab 循环；目标选择与攻击协议顺序；断门遮挡渐隐；两档画质 |
| 测试与门禁 | [combat_smoke.gd](../../apps/client/tests/combat_smoke.gd)、[combat_hud_smoke.gd](../../apps/client/tests/combat_hud_smoke.gd)、[check.py](../../tools/combat/check.py)、[phase3-check.sh](../../tools/development/phase3-check.sh)、`make combat-check`/`make phase3-check`/`make persistence-check` | 真实 Go 进程 + 真实 Godot 客户端驱动正常入口（单人/双人/手动选敌/重连/视觉）；日志、JSON 回执、指标、峰值 RSS 与 PNG 证据；PostgreSQL 16 真实进程 SIGKILL 重启验收 |

编译结果（2026-12-19 最终门禁）：内容版本 `65f1d664354c8796a6b8ceaab1344317bcaeb69e6d6e0578c23079d27b29efe8`；`map.nightfall_ashroad` 服务端视图仍严格为 `{bounds_m: [96,72], spawn_xz_m: [-31.5,19.5], interest_radius_m: 8}`；战斗导航 5 个可行走区、11 个阻挡体，4 个遭遇槽生成 14 只怪物；怪物 `body_radius_m` 为猎犬 0.86 m / 守林兽 1.02 m，`standoff_radius_m` 1.45 / 1.6 m，猎犬攻击触发/扇形半径 1.6 / 1.9 m、守林兽 1.9 / 2.15 m（见“第三轮：选敌、间距与持久化”）。

## 复现环境与命令

- 主机：AMD EPYC 7542 32-Core（容器可见 128 逻辑核），Linux 3.10.0-1160.95.1.el7.x86_64，glibc 2.31。
- 工具链：Godot 4.7.2.stable.official.ed1daf0bf、Go 1.27.5、Blender 4.5.17 LTS、Python 3.11.15、PostgreSQL 16.16（`POSTGRES_IMAGE=postgres:16` Docker 容器）。
- 渲染证据环境：Xvfb `-screen 0 1280x720x24`，Compatibility（OpenGL 3.3 / `gl_compatibility`），Mesa 21.2.6 `llvmpipe (LLVM 12.0.0, 256 bits)`，音频驱动 `Dummy`，客户区 960×540。
- 本地门禁命令（本机 `rg` 为 shell 函数，需把真实 ripgrep 二进制目录放在 `PATH` 前部）：

```sh
PATH="<ripgrep-bin-dir>:$PATH" \
GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 \
GOTOOLCHAIN=go1.27.5 \
timeout 900 make phase3-check

PATH="<ripgrep-bin-dir>:$PATH" \
GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 \
GOTOOLCHAIN=go1.27.5 POSTGRES_IMAGE=postgres:16 \
timeout 600 make persistence-check
```

`make phase3-check` 顺序执行 `client-check content-test server-check multiplayer-check combat-check`，日志保存在 `build/ci/phase3-check.log`；`make persistence-check` 启动一次性 PostgreSQL 16 容器，执行 `go test -race -count=1 -tags=integration -v ./...` 与真实双客户端/SIGKILL/数据库故障重启。完整原始回执见 [combat-result.json](phase-3/combat-result.json)，门禁日志见 [phase3-check.log](phase-3/phase3-check.log) 与 [persistence-check.log](phase-3/persistence-check.log)。

## 本地门禁结果

| 检查 | 结果 | 证据 |
| --- | --- | --- |
| 内容管线单测 | **33 项通过**（`Ran 33 tests ... OK`）：既有内容/地图/小地图、战斗内容编译与负例（含 `target_select_range_m`/`standoff_radius_m` 关系）、2 项运行时音频同步及篡改/缺项负例 | 门禁日志 |
| Go 规则/协议/导航/确定性 | **通过**：最终独立执行 `go test -race -count=1 ./...`（`mini-legend/server` 4.890 s、`cmd/nightfall` 2.597 s）与 `go vet ./...` 无输出。`combat_test.go` 14 项覆盖攻击生命周期/击杀/重生、超距与安全区、按住/松开、**手动锁定覆盖最近目标/超距未命中/死亡与越界清除**、**状态导出恢复往返**、动作序列重放与重连重置、预警/命中/闪避、玩家死亡/离线/复活、锁链回巢回满、双人共享目标与最近选择、导航滑动与动态圆、逐 Tick 确定性、WebSocket 协议（含 `target` 设置/解除）与非法动作、配置加载与旧地图回归 | 独立命令与门禁日志 |
| 客户端导入与既有烟测 | **通过**：资产 9 件、地图夹具/正式地图、触控移动、移动入口；`client-import` 重建内容与 Godot 导入无错误 | 门禁日志 |
| 旧地图双客户端回归 | **通过**：最终门禁中切断后 122 ms 观察到离线、恢复后 304 ms 观察到续接（`build/multiplayer/`） | 门禁日志 |
| 战斗 HUD | **9/9 通过**：960×540、1170×540、1200×540 × 无内缩/左内缩/右内缩；版面无重叠、出安全区与锚点检查；摇杆/普攻双指、拖出取消、空格、死亡锁定、离线复位、变更线路信号、单通道暗角随低血/受击/降低闪光偏好更新；**怪物屏幕命中测试、范围外不可选、触摸/鼠标请求、目标卡解除、再次点击解除与 Tab 循环** | `combat-result.json` `scenarios.hud` |
| 战斗端到端（HUD + 单人 + 双人 + 手动选敌 + 重连 + 视觉） | **全部通过**（`combat-check` 总耗时约 95 s 客户端播放时间） | `combat-result.json` |
| PostgreSQL 16 持久化与故障 | **通过**：Schema v1→v2 迁移、并发创建/幂等/未来版本拒绝；`TestPostgresCombatStateSurvivesRestart` 与真实 Go 子进程 **SIGKILL** 的 `TestCombatProcessRestartRestoresCombatState` 恢复玩家血量/存活/锁定目标与地图怪物血量/状态/位置；双客户端 SIGKILL 517 ms、数据库暂停/所有权丢失 3,112 ms 恢复最后提交位置；所有权连接终止时服务以失败退出 | [persistence-check.log](phase-3/persistence-check.log) |

`POSTGRES_IMAGE=postgres:16 make persistence-check` 验证结果摘要：

```text
--- PASS: TestCombatProcessRestartRestoresCombatState (0.91s)
--- PASS: TestPostgresCombatStateSurvivesRestart (0.86s)
--- PASS: TestSignalShutdownPersistsBlockedMovement (0.56s)
PASS two clients restored the last committed position after SIGKILL in 517 ms
PASS two clients restored the last committed position after database pause and ownership loss in 3112 ms
PASS server exits with failure when PostgreSQL ownership connection is terminated
```

`make combat-check` 实测摘要（最终门禁）：

```text
[combat-check] hud PASS (6.73s) cases=9
[combat-check] solo PASS (24.75s) first_hit=267ms respawn=3000ms
[combat-check] duo PASS (7.37s) death_seq=12
[combat-check] target PASS (8.8s) select=117ms
[combat-check] reconnect PASS (7.52s)
[combat-check] visual PASS (39.51s) standard:p95=66.67ms, low:p95=25.54ms
PASS Phase 3 combat check
```

补充回归（同一工作树）：

- `make multiplayer-touch-check`：通过（旧测试地图经移动端连接页与模拟触摸；断开观察到离线 61 ms，恢复观察到续接 408 ms），确认 `online_world.gd` 接入正式舞台后未破坏旧测试图触控路径。
- 受控弱网与托管 CI 本轮未重跑；其既有证据与设备边界见 Phase 1/2 评审。

## 核心体验实测

### 单人正常入口（无头，本地回环）

脚本通过 `online_world.tscn` 正常入口进入 `map.nightfall_ashroad`，用 HUD 触摸摇杆/普攻按钮与键盘空格驱动；所有角色/怪物/门/音频节点均由真实快照与事件驱动。

| 节点 | 实测 |
| --- | --- |
| 进入正式舞台 | `map_id=map.nightfall_ashroad`；正式地图 GLB、断门 GLB、默认武器、玩家动画均加载；HUD 小地图纹理与布局就绪；出生点 `(-31.5, 19.5)` |
| 安全区拒绝 | 起点点击普攻：收到 `denied` 延迟 **83 ms**（本轮快照相位；无 `swing`）；播放 `deny` 并显示“营地内无法战斗”飘字 |
| 触控走位与导航 | 触摸摇杆经营地→断门中央→主路走到首个遭遇点；路径经 `(-29.3,20.0) → (-24.4,20.0) → (-14.0,19.5) → (-12.0,19.3)`，石路脚步触发，断门阻挡体与走廊碰撞正常 |
| 预警与危险可读 | 首次 `windup` 观测 `warning=12`，3D 地面扇形指示器可见；`warning` 音效触发；目标条显示蓄力；检测到锁定方向后沿扇形外侧移动，蓄力结束收到 `dodge`（预警到闪避事件 **600 ms**），播放 `dodge` 且本次未受击 |
| 首次有效攻击 | 点按普攻到收到 `hit` **267 ms**；其中按下→`swing` 事件 69 ms，服务端 `swing→hit` 固定 **4 Tick**（到达间隔 198 ms）；伤害 60 作用于 `actor.wilds_first.2`；`swing`/`hit` 音效与 `-60` 金色飘字出现 |
| 单点不连击 | 快速点按后观察 1.05 s，仅 1 次 `swing` 事件 |
| 按住击杀 | 按住普攻：3 次挥击/3 次落点（含首击）击杀 `actor.wilds_first.1`，按住到 `death` 事件 **2,067 ms**；出现月牙斩击、`death` 音效、音乐避让、“击倒”飘字与怪物死亡动画；击杀后自身 92/120 存活 |
| 倒地 | 站在剩余怪物旁 8,716 ms 内承受 7 次 `hurt` 后死亡；播放 `hurt`/`low_life`/`death`，HUD 显示倒地遮罩，`hud_alive=false`，初始复活读数 60 Tick；倒地期间推动摇杆与点击普攻不移动、不挥击 |
| 复活 | 死亡事件到 `respawn` 事件 **3,000 ms**（60 Tick）；位置精确 `(-32.0, 20.5)`，生命 120/120，HUD 在线且存活；`clear` 音效与“重返营地 · 余烬未熄”横幅出现；角色表现节点回到营地；随后摇杆移动重新生效 |

单客户端无头进程峰值 RSS **150,796 KiB**；Go 服务端本场景 494 Tick、P50/P95/P99 **0.026/0.082/0.109 ms**、最大 0.158 ms、0 超时，峰值 RSS **10,548 KiB**。

### 手动选敌（`target` 场景）

进入首个遭遇点后等待至少两只怪物进入近战范围，HUD 自动聚焦 `actor.wilds_first.1`；脚本通过真实触摸事件点击屏幕上的另一只 `actor.wilds_first.2`：

| 项 | 实测 |
| --- | --- |
| 服务端确认延迟 | 触摸按下到快照回传 `combat.players[].target == actor.wilds_first.2` **117 ms** |
| 锁定可见性 | HUD `target_id == actor.wilds_first.2` 且 `target_view.selected=true`；目标卡徽记与世界标记显示金色锁定环 |
| 挥击归属 | 普攻 `swing.target == actor.wilds_first.2`，命中 `hit.target == actor.wilds_first.2`，未回到自动最近目标 |
| 目标卡解除 | 点击目标卡中心后服务端 `target==""` 且 HUD 取消锁定，自动聚焦恢复 |
| 击杀清锁 | 重新选中并按住普攻 **1,584 ms** 击杀该怪物后，服务端 `target==""`（死亡自动清锁） |
| 客户端/服务端 | 无头峰值 RSS 137,992 KiB；服务端 175 Tick、P95 0.084 ms、0 超时、峰值 RSS 9,832 KiB |

服务端规则测试另行覆盖：锁定远处目标时超距挥击产生 `miss` 而不改打更近怪物；同一距离窗口下锁定目标优先于最近目标；死亡、未知 ID 与离开 7.5 m 选择范围都会清空；WebSocket 严格校验 `target`/`held` 组合与空串解除。

### 双人对照（两个真实客户端同图）

两名玩家同时进入同一世界，站在首个遭遇点附近，通过文件屏障同时开始接近并按住普攻。两人位置/角色/队友 HUD 标记互相可见。

| 项 | 结果 |
| --- | --- |
| 玩家 ID | 两客户端分别 `2` 与 `1`（启动次序），互相识别的 `other_id` 一致 |
| 队友表现 | 双方 `teammate_actor_seen=true`，`remote_views=1` |
| 双向命中 | 双方日志均包含 `hit` 来源 `{1, 2}`，`both_players_hit=true` |
| 击杀一致性 | 两边收到同一 `death_seq=12`，目标怪物 `actor.wilds_first.1` |
| 首次有效攻击 | a **268 ms** / b **268 ms**（各自触控按下到命中事件到达） |
| 存活/血量 | 双方均存活，生命各 92/120 |
| 音效 | 双方音频历史均含 `swing`/`hit`/`hurt`/`warning`/`death` 等关键提示 |

双客户端无头峰值 RSS **138,580 / 137,720 KiB**；服务端 147 Tick、P95 **0.077 ms**、0 超时、峰值 RSS 10,368 KiB。

### 断线续接（真实 TCP 中间跳）

客户端经可切断代理接入；战斗进行中（3 只怪物、3 个表现节点）写入切断标记，代理断开双向连接并拒绝新连接 750 ms 后恢复。

| 阶段 | 实测 |
| --- | --- |
| 切断前 | 玩家 ID `1`、代次 1、位置 `(-11.982, 19.298)`、生命 120、怪物/表现节点 3/3 |
| 离线期间 | 连接进入重试；HUD 离线遮罩、输入清空；`players`/`monsters` 表现节点全部释放（`stage.players.is_empty()` 与 `stage.monsters.is_empty()`） |
| 自动续接 | 代次 1→2；玩家 ID、实例 ID 不变；位置 `(-11.982, 19.298)` 与血量 120 保持；3 只怪物与 3 个表现节点从基线重建；HUD 恢复在线/存活 |
| 恢复可玩 | 新点按产生 `swing` 事件；`ack_action_seq=2`；客户端进程无脚本错误 |

无头客户端峰值 RSS **150,844 KiB**；服务端 149 Tick、P95 **0.078 ms**、0 超时（最大 0.110 ms），RSS 9,428 KiB。

### 跨进程战斗持久化（PostgreSQL 16 真实子进程 SIGKILL）

- Schema：`002_combat.sql` 为 `characters` 与 `position_checkpoints` 增加 `combat_state JSONB`，新增 `world_combat_state(realm_id, map_id, state JSONB, updated_at)`。
- 检查点写入在同一所有权事务内更新角色位置、玩家战斗状态（`hp/alive/respawn/target`）、操作幂等记录与地图怪物状态（`x/z/hp/state/warning/recover/target/respawn/aim`）；重复操作 ID 同时比较位置与战斗 JSON，参数不同即拒绝。
- 脏状态：`fighter.version` 在血量/存活/复活倒计时/锁定目标变化时递增；`combat.mapVersion` 由每 Tick 怪物指纹变化递增。非活动角色的脏状态立即排队，活动移动按 20 Tick 节流，地图状态由单个检查点搭载并节流；`flushCheckpoints` 在停机时冻结世界并循环刷写至无脏状态。
- 启动：`newWorldEndpoint` 在启动 Tick 循环前读取并清洗地图怪物状态；世界尚无玩家时跳过战斗推进，避免恢复后的蓄力/恢复/回巢计时在无人时流失；玩家经 `hello.resume_token` 接入时从数据库恢复 `Combat` 状态并作为 `welcome.baseline` 下发。
- 实测：真实 `mini-legend-server` 子进程 + `postgres:16` 容器中，玩家锁定猎犬、命中（猎犬 90 HP）并受击（玩家 <120 HP）后等待自动检查点提交，直接 `SIGKILL`（退出码 -1）终止；新进程以同一数据库和内容启动，恢复后的 `welcome.baseline.combat` 与数据库中最后提交的玩家血量/存活/锁定目标及怪物血量/阶段/坐标逐字段一致。`TestCombatProcessRestartRestoresCombatState` 0.91 s、`TestPostgresCombatStateSurvivesRestart` 0.86 s 均通过。

## 视觉证据与画质

采集方式：Xvfb + llvmpipe 下以窗口模式运行同一套正常入口脚本，按事件时刻读取实际 viewport 保存 960×540 PNG；每档独立新服务端与新客户端。标准档拍 9 张、低档拍 7 张（低档跳过倒地/复活以缩短软件渲染时间）；两档均包含用 Tab 锁定下一只怪物后的 `03b_target_lock`。完整两档指标、内存、draw calls 见 `combat-result.json`。

| 画面 | 标准档 | 低档 |
| --- | --- | --- |
| 营地出生与 HUD | [01_camp_spawn](phase-3/screenshots/standard/01_camp_spawn.png) | [01_camp_spawn](phase-3/screenshots/low/01_camp_spawn.png) |
| 穿过断门（切出渐隐） | [02_gate_arch](phase-3/screenshots/standard/02_gate_arch.png) | [02_gate_arch](phase-3/screenshots/low/02_gate_arch.png) |
| 怪物蓄力扇形与 HUD 蓄力读数 | [03_telegraph](phase-3/screenshots/standard/03_telegraph.png) | [03_telegraph](phase-3/screenshots/low/03_telegraph.png) |
| 手动锁定目标环与提示 | [03b_target_lock](phase-3/screenshots/standard/03b_target_lock.png) | [03b_target_lock](phase-3/screenshots/low/03b_target_lock.png) |
| 挥击月牙与多怪预警 | [04_slash](phase-3/screenshots/standard/04_slash.png) | [04_slash](phase-3/screenshots/low/04_slash.png) |
| 命中飘字与目标血条 | [04_first_hit](phase-3/screenshots/standard/04_first_hit.png) | [04_first_hit](phase-3/screenshots/low/04_first_hit.png) |
| 击杀“击倒”与目标切换 | [05_defeat](phase-3/screenshots/standard/05_defeat.png) | [05_defeat](phase-3/screenshots/low/05_defeat.png) |
| 倒地遮罩与复活倒计时 | [06_death_overlay](phase-3/screenshots/standard/06_death_overlay.png) | —（低档省略） |
| 营地复活与横幅 | [07_respawn_banner](phase-3/screenshots/standard/07_respawn_banner.png) | —（低档省略） |

画面观察记录（供评审复核）：

- 标准档 02 画面中玩家位于断门内侧时，断门整体渐隐为半透明，角色可见；离开遮挡关系后恢复实体阴影，与 Phase 2.4 审阅过的切出行为一致。
- 03/03b/04 中蓄力扇形贴地绘制在怪物脚前，外沿/进度/前导环与目标条“蓄力 0.2–0.5s”同步；月牙斩击、`-60` 金色伤害与 `-14` 红色受击数字区分明确；名字与血条只保留当前聚焦目标及正在蓄力的怪物。03b 中目标卡徽记与世界标记出现金色菱形外环，底部提示切换为“已锁定目标 · 点目标条解除 · 按住普攻”。
- 本轮间距复核：在 `body_radius_m` 0.86/1.02 的基础上增加 `standoff_radius_m` 1.45/1.6 m 并调整猎犬攻击触发/扇形半径为 1.6/1.9 m；03_telegraph 中三只猎犬扇形站位轮廓互不遮挡，04_slash 中三只猎犬与玩家可分别辨认，04_first_hit 中玩家与近战猎犬之间留有可见间隙，先前“猎犬长鼻压入玩家模型”的重叠已消除。
- 06 倒地遮罩、倒计时进度条与 0/120 身份栏清晰；07 复活横幅、满血与本人在营地中心构图正常。
- 锁定时目标卡/世界标记增加一次折线描边，标准档 draw calls 保持 106，低档由 88 增至 91（预算 100）；非锁定画面仍不绘制额外标记。

| 指标（两档各一次，960×540 软件光栅） | 标准档 | 低档 |
| --- | --- | --- |
| 帧时 P50 / P95 / 最大（ms） | 46.44 / 66.67 / 150.00 | 17.37 / 25.54 / 150.00 |
| 采样帧数 | 345 | 165 |
| Draw calls | 106 | 91 |
| 可见图元（三角面近似计数） | 99,857 | 41,177 |
| 渲染对象 | 249 | 257 |
| 客户端峰值 RSS（KiB） | 1,029,224 | 1,012,536 |
| Godot 静态内存峰值（B） | 91,934,819 | 91,692,105 |
| 客户端退出日志 | 0 退出、无 `SCRIPT ERROR`/`ERROR:` | 同左 |
| 服务端 Tick P95（ms）/ 峰值 RSS（KiB） | 0.078 / 10,600 | 0.071 / 9,736 |

两档差异来自：低档关闭实时阴影与 MSAA、使用 LOD1 与接触影，因此图元约减 59%（99,857→41,177）；HUD 单通道暗角与绘制命令精简后，标准档 draw calls 为 **106**（≤160 预算），低档为 **91**（≤100 初始预算）。`tools/combat/check.py` 断言标准/低档 draw calls 与图元上限，并断言 `03b_target_lock` 实际生成。软件光栅帧时在不同轮次波动明显，仅作同环境正确性与趋势证据，不代表手机表现。

## 架构与工程取舍

- **沿用 ADR-002/003/005/006，不新增传输或服务端运行时**：战斗仍由同一 Go 世界线程在固定 20 Hz Tick 中结算，Godot 负责输入意图与表现。没有把试炼原型里的本地会话、等级、掉落或职业代码迁入正式地图。
- **旧地图兼容优先**：不修改服务端 `maps.<id>` 的三字段契约，新增顶层 `combat` 视图由编译参数控制；旧 `map.phase0_fixture`、Phase 2.4 预览/烟测与既有双客户端回归保持通过。
- **手动锁定由服务端确认**：客户端仅采集点击/Tab 意图并发送 `action:"target"`，不本地预测目标；服务端校验存活与 7.5 m 选择范围并在 `combat.players[].target` 回传，死亡/越界/离域统一清除；攻击与目标共用 `action_seq` 避免乱序。未锁定时保留最近目标兜底，兼容单拇指操作。
- **模型间距数据化**：`body_radius_m` 负责出生点与怪物间间距，`standoff_radius_m` 负责玩家靠近怪物时的中心避让，`attack_range_m`/`attack_radius_m` 负责怪物起手与命中几何；编译器校验 `body ≤ standoff ≤ attack_range < attack_radius`、`player.attack_range > standoff` 与 `target_select_range ≥ attack_range`，避免规则靠散落常量维持。
- **快照内嵌增量事件与持久化边界**：事件按观察者游标随 10 Hz 快照下发，带实例内单调 `seq` 供客户端去重；基线不带事件。战斗/地图状态复用现有 PostgreSQL 队列、所有权锁、修订号与幂等操作事务，不引入第二数据库写入者或存档系统；瞬态输入/挥击不持久化，跨重启以新基线恢复，不重放旧事件。
- **表现与规则分离**：怪物预警几何、血量、蓄力 Tick 全量来自服务端快照；客户端只读配置里的显示名/预警外观、选择范围与自身偏好，不复制伤害或 AI 公式。
- **HUD 自绘与安全区**：为正式切片建立独立可测的 `Control`，通过 `layout_rects()` 暴露九个矩形供测试核对；刘海/安全区、失焦、死亡、离线复位与锁定/解除均在 HUD 输入状态机内处理。

## 第三轮：选敌、间距与持久化（2026-12-19）

针对前两轮评审保留的三项缺口完成收口并重跑全部门禁：

1. **手动选敌**：`combat` Schema/客户端视图新增 `target_select_range_m`（7.5 m），`action` 增加 `action:"target"` 与 `combat.players[].target`；服务端实现锁定优先级、越界/死亡/无效清理与超距 `miss`；HUD 实现怪物投影命中测试、点击/鼠标/Tab 选择、目标卡与世界标记锁定环、目标卡解除/重复点击切换；新增 Go 规则/协议测试、HUD 交互断言、`combat_smoke.gd --mode=target` 端到端场景与视觉锁定截图。
2. **近战模型重叠**：新增 `standoff_radius_m` 1.45/1.6 m 作为玩家与怪物中心的避让距离，猎犬攻击触发 1.35→1.6 m、扇形半径 1.6→1.9 m（编译校验同步更新）；三犬接敌时模型不再互相压叠，近战猎犬长鼻与玩家模型之间保留间隙，玩家 1.8 m 普攻仍可命中。
3. **战斗状态跨进程持久化**：PostgreSQL Schema v2 将玩家战斗与地图怪物状态并入既有检查点事务，新增版本标脏、节流、幂等战斗比较、启动恢复与空世界暂停；`TestPostgresCombatStateSurvivesRestart` 与真实 Go 子进程 SIGKILL 的 `TestCombatProcessRestartRestoresCombatState` 通过，`make persistence-check` 全绿。
4. **门禁刷新**：`tools/combat/check.py` 默认场景扩为 `hud,solo,duo,target,reconnect,visual`，视觉场景追加锁定截图与存在性断言；`docs/reports/phase-3/` 下截图、`combat-result.json`、`phase3-check.log` 与新增 `persistence-check.log` 已用最终结果覆盖。

## 验收边界与外部采集项

下列项目无法在当前无移动设备/无真人受试者的 Linux 环境内产生一手实测，按仓库规范不与本地工程证据混淆；其采集步骤与通过标准保留在 [设备/人工验收清单](PHASE_2_DEVICE_CHECKLIST.md) 与 [战斗测试说明](../design/features/combat/testing.md#acceptance-criteria)：

| 项 | 本地可复现替代证据 | 发布环境采集 |
| --- | --- | --- |
| 真机触控/安全区/双拇指舒适度 | HUD 9 组尺寸×刘海安全区矩阵、合成 `InputEventScreenTouch`/鼠标/键盘事件、正常入口触摸走位与点击选敌 | Android/iOS 真机横屏触控与可读性评审 |
| 真机帧时/内存/发热 | Xvfb + llvmpipe 960×540 两档帧时、draw calls/图元、静态内存与客户端 RSS；门禁断言渲染数量预算 | 目标机型标准/低档 3 分钟稳态与 15 分钟热衰减、PSS/温度 |
| 首次体验者 5 人人因测试 | 自动正常入口首次命中 267 ms（双人 268/268 ms）、手动选敌确认 117 ms、完整循环与失败路径自动回环 | 5 位首次体验者录屏/输入/命中关联，记录 30 秒内有效攻击与危险误判 |
| 人工美术/声画/玩法签收 | 两档 9/7 张截图、音频触发历史、无脚本错误日志与性能指标 | 产品/美术对照截图、录屏与真实听感评审并记录决议 |
| 真实移动网络/WSS/TLS | 本地回环正常入口、TCP 750 ms 切换续接、PostgreSQL 16 重启/故障恢复 | 移动网络 150–300 ms RTT、丢包、WSS 证书与真实客户端时延 |
| 内容覆盖与后续范围 | 两种怪物、1 个近战职业、4 个遭遇槽 14 只怪物、14 项 Go 规则测试与内容负例 | Phase 4 成长/掉落/装备与后续 BOSS/多地图内容 |

## 结论

Phase 3 规划内的交付与本地无设备门禁全部通过：正式战斗切片已进入正常联机入口，手动选敌、怪物近战间距与 PostgreSQL 跨进程战斗持久化均已实现并有自动化与真实进程证据；`make phase3-check` 与 `POSTGRES_IMAGE=postgres:16 make persistence-check` 可复现。外部真机与人因验收按上表在具备设备/受试者的发布流程中采集，不作为本地工程未完成项。
