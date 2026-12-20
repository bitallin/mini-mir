# Phase 4 成长切片评审与实测

2026-12-20 · 结论：**Phase 4 规划内的工程、玩法与本地验收门禁已全部完成**。正式联机世界已接入等级/经验/属性成长、两档武器与单槽换装、首次引导稀有掉落与内容加权掉落、限时归属与双人争夺、光柱/品质印/拾取/升级声画反馈、6 格行囊与两步丢弃确认、原子拾取与确认丢失幂等重试，以及 PostgreSQL Schema v3 跨进程保存成长进度与地面掉落。`make phase4-check` 通过；外部真机、首次体验者与人工评审采集步骤见 [Phase 4 设备与人工验收清单](PHASE_4_DEVICE_CHECKLIST.md)，本地可复现替代证据与差距在本报告列明。

完整计划与取舍见 [Phase 4 成长切片计划](../production/PHASE_4_PLAN.md)。

## 交付内容

| 层 | 文件 | 要点 |
| --- | --- | --- |
| 内容 | [item.schema.json](../../shared/schemas/item.schema.json)、[growth.schema.json](../../shared/schemas/growth.schema.json)、`content/items/*.json`、`content/growth/ashroad_slice.json` | 两件武器（普通初始 +0、稀有 +20）；1–10 级、基础 120 生命/60 攻击、每级 +20/+8、逐级经验 `[100,140,…,420]`、拾取 1.8 m、行囊 6 格、归属 600 Tick、地面 16 件；猎犬 25 XP/12%、守林兽 60 XP/30%、首次击杀必掉失落月脊 |
| 编译与运行时资源 | [build_maps.py](../../tools/content_pipeline/build_maps.py)、[sync_runtime.py](../../tools/content_pipeline/sync_runtime.py)、[test_growth_content.py](../../tools/content_pipeline/test_growth_content.py) | 校验 Schema/引用/关系/权重并输出公开与服务端 `growth` 双视图；运行时音频白名单新增 `sfx.loot`/`sfx.pickup`/`sfx.levelup`（清单共 21 条、757,674 B） |
| 服务端 | [growth.go](../../apps/server/growth.go)、[growth_test.go](../../apps/server/growth_test.go)、[growth_integration_test.go](../../apps/server/growth_integration_test.go)、`migrations/003_growth.sql`，以及 [combat.go](../../apps/server/combat.go)、[world.go](../../apps/server/world.go)、[world_socket.go](../../apps/server/world_socket.go)、[postgres.go](../../apps/server/postgres.go) | 同一 20 Hz 单写入者 Tick 结算击杀奖励/升级/掉落/归属/装备/丢弃；拾取实例串行预留与检查点事务；`pickup_claims` 唯一领取约束与有界 16 条领取记录；Schema v3 进度/掉落持久化与恢复 |
| 客户端 | [combat_stage.gd](../../apps/client/combat/combat_stage.gd)、[combat_hud.gd](../../apps/client/combat/combat_hud.gd)、[combat_bag.gd](../../apps/client/combat/combat_bag.gd)、[combat_ui.gd](../../apps/client/combat/combat_ui.gd)、[combat_actor.gd](../../apps/client/combat/combat_actor.gd)、[combat_audio.gd](../../apps/client/combat/combat_audio.gd)、[combat_ring.gdshader](../../apps/client/combat/combat_ring.gdshader)、`combat/icons/*.svg`、[world_connection.gd](../../apps/client/networking/world_connection.gd)、[online_world.gd](../../apps/client/world/online_world.gd) | 掉落光柱→悬浮武器/品质环揭示、拾取/升级环、武器模型切换、HUD 身份区（等级/经验条/攻击/武器）、掉落品质印/拾取按钮/行囊按钮、行囊模态面板（比较/穿戴/两步丢弃）、稳定 `request_id` 重试与严格快照校验 |
| 测试与门禁 | [combat_smoke.gd](../../apps/client/tests/combat_smoke.gd)、[combat_hud_smoke.gd](../../apps/client/tests/combat_hud_smoke.gd)、[world_connection_smoke.gd](../../apps/client/tests/world_connection_smoke.gd)、[check.py](../../tools/growth/check.py)、[phase4-check.sh](../../tools/development/phase4-check.sh)、`make growth-check`/`make phase4-check` | 真实 Go 进程 + Godot 正常入口驱动（成长/双人/代理重试/两档视觉）；HUD 9 组布局与行囊输入；协议负例校验；日志、JSON 回执、指标、峰值 RSS 与 PNG 证据；PostgreSQL 16 原子领取与 SIGKILL 重启 |

编译结果（2026-12-20）：内容版本 `4f2662500921e3c825e12eae5b7cd7c864612a8bbc5c14bb109ff1daad06296e`；`growth.ashroad_slice` 客户端视图仅含 `id`、两件物品公开字段、`pickup_range_m: 1.8` 与 `bag_capacity: 6`；服务端视图含完整玩家/掉落规则；`map.nightfall_ashroad` 服务端地图视图保持三字段不变。

## 复现环境与命令

- 主机：AMD EPYC 7542 32-Core（容器可见 128 逻辑核），Linux 3.10.0-1160.95.1.el7.x86_64，glibc 2.31。
- 工具链：Godot 4.7.2.stable.official.ed1daf0bf、Go 1.27.5、Blender 4.5.17 LTS、Python 3.11.15、PostgreSQL 16.16（`POSTGRES_IMAGE=postgres:16` Docker 容器）。
- 渲染证据环境：Xvfb `-screen 0 1280x720x24`，Compatibility（OpenGL 3.3 / `gl_compatibility`），Mesa 21.2.6 `llvmpipe (LLVM 12.0.0, 256 bits)`，音频驱动 `Dummy`，客户区 960×540。
- 本地门禁命令（本机 `rg` 为 shell 函数，需把真实 ripgrep 二进制目录放在 `PATH` 前部）：

```sh
PATH="<ripgrep-bin-dir>:$PATH" \
GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 \
POSTGRES_IMAGE=postgres:16 \
make phase4-check

make growth-check GROWTH_ARGS=--no-visual
```

`make phase4-check` 顺序执行 `client-check content-test server-check multiplayer-check combat-check growth-check persistence-check`，日志保存在 `build/ci/phase4-check.log`；`make persistence-check` 启动一次性 PostgreSQL 16 容器，执行 `go test -race -count=1 -tags=integration -v ./...` 与真实双客户端/SIGKILL/数据库故障重启。完整原始回执见 [growth-result.json](phase-4/growth-result.json)，门禁日志见 [phase4-check.log](phase-4/phase4-check.log) 与 [persistence-check.log](phase-4/persistence-check.log)。

## 本地门禁结果

| 检查 | 结果 | 证据 |
| --- | --- | --- |
| 内容管线单测 | **36 项通过**（`Ran 36 tests ... OK`）：既有内容/地图/小地图/战斗、2 项运行时音频同步、3 项成长内容（双视图公开字段/确定性/版本变化、非法引用与关系负例、配对依赖） | 门禁日志 |
| Go 规则/协议/成长 | **通过**：`go test -race ./...`（`mini-legend/server` 5.023 s、`cmd/nightfall` 缓存命中）与 `go vet ./...` 无输出；`growth_test.go` 14 项覆盖击杀经验/首次掉落/拾取/换装、拒绝路径（`too_far`/`not_owner`/`drop_gone`/`bag_full`/`protected`/`equipped`/`not_owned`/`request_conflict`/`busy`/`dead`）、归属到期与地面上限、升级/满级及满级溢出清零、原子检查点提交后确认/回滚/同请求重试、失败检查点释放待拾取槽、领取约束冲突终态、合法野地落点、状态恢复校验、配置/动作校验；`combat_test.go` 15 项保持通过（新增快照合并保留未送达事件） | 门禁日志 |
| 客户端导入与既有烟测 | **通过**：资产 9 件、地图夹具/正式地图、触控移动、移动入口与 `world_connection_smoke.gd` 协议负例（畸形 `growth`/`drops`/事件，以及 `alive`/`hp` 不一致、非布尔 `alive`、`xp_next=0` 非零 `xp` 或未满级 `xp≥xp_next` 均拒绝且不改写状态）；`client-import` 重建内容并导入无错误 | 门禁日志 |
| 旧地图双客户端回归 | **通过**：切断后 41 ms 观察到离线、恢复后 386 ms 观察到续接 | 门禁日志 |
| Phase 3 战斗回归 | **通过**：HUD 9/9、单人首击 267 ms / 复活 3,000 ms / 拒绝 67 ms、双人首击 318/318 ms 与 `death_seq=11`、手动选敌确认 117 ms、重连、视觉两档截图；标准档 103 draw calls / 99,886 图元（P50/P95 50.00/75.00 ms，320 帧），低档 93 / 42,548 图元（P50/P95 21.30/33.33 ms，201 帧），仍在 ≤160/200k 与 ≤100/120k 预算内 | `build/combat/result.json`、门禁日志 |
| 成长 HUD | **9/9 通过**：960×540、1170×540、1200×540 × 无/左/右内缩；身份区/行囊按钮/拾取按钮/小地图/摇杆/普攻不重叠且不出安全区；触摸/键盘打开关闭行囊、输入拦截、槽位选择、装备请求、两步丢弃确认与快照切换重置、点按空槽位仅播放取消音且不改变选中、倒地自动关闭行囊与不发送拾取、固定攻击控件优先于重叠掉落徽记、浮字避让活动横幅与重叠浮字错开、拒绝文案矩阵与离线清理 | `build/growth/result.json` `scenarios.hud` |
| 成长端到端 | **全部通过**：单人首掉/光柱/超距/拾取/换装/丢弃保护/升级；双人归属与争夺；代理切断确认丢失重试；两档 960×540 视觉与绘制预算 | `build/growth/result.json`、[growth-result.json](phase-4/growth-result.json) |
| PostgreSQL 16 原子领取与持久化 | **通过**：Schema v3 迁移；`pickup_claims` 原子/幂等/围栏与回滚；真实 Go 子进程 SIGKILL 后恢复成长与掉落并幂等重试；既有位置/战斗恢复回归 | [persistence-check.log](phase-4/persistence-check.log) |
| 本地门禁 | `make phase4-check` 退出码 0，日志 491 行、136 条 `PASS`，2026-12-20T16:27:29Z→16:33:40Z 约 6 分 11 秒；内容版本 `4f266250…` 不变 | [phase4-check.log](phase-4/phase4-check.log) |

`POSTGRES_IMAGE=postgres:16 make persistence-check` 验证结果摘要：

```text
Temporary PostgreSQL 16.16 (Debian 16.16-1.pgdg13+1)
--- PASS: TestPostgresPickupClaimIsAtomicIdempotentAndFenced (0.22s)
--- PASS: TestPostgresWorldRestoresGrowthAndDropsAfterRestart (5.35s)
--- PASS: TestPostgresGrowthSchemaVersion (0.09s)
--- PASS: TestGrowthProcessRestartRestoresProgressAndIdempotentPickup (2.45s)
--- PASS: TestCombatProcessRestartRestoresCombatState (0.88s)
--- PASS: TestPostgresCombatStateSurvivesRestart (0.86s)
PASS two clients restored the last committed position after SIGKILL in 436 ms
PASS two clients restored the last committed position after database pause and ownership loss in 2991 ms
PASS server exits with failure when PostgreSQL ownership connection is terminated
```

## 核心体验实测

### 单人正常入口（无头，本地回环）

经 `online_world.tscn` 与 HUD 触摸/键盘事件驱动，从营地出发穿过断门接战，不使用调试传送或直接注入状态。

| 阶段 | 实测 |
| --- | --- |
| 初始状态 | Lv.1，经验 0/100，攻击 60，行囊 `[starter]`，穿戴 `starter`（苔铁叶矛），角色武器资产 `asset.moss_iron_spear` |
| 首次击杀与掉落 | 击杀 `wilds_first` 第一只灰烬猎犬，死亡与 `loot` 事件同快照到达（0 ms）；掉落 `drop.1` 为稀有 `item.lost_moonspine`，归属击杀者；舞台生成掉落节点与光柱（140 ms 时 `beam.visible=true`），HUD 显示范围内掉落标记、稀有横幅“月脉回响 · 稀有掉落”与 `loot` 音效 |
| 超距拒绝 | 在范围外点击掉落标记 → 服务端 `denied.reason=too_far`（68 ms），掉落保留，浮字“距离过远”与 `deny` 音效，行囊不变 |
| 拾取 | 走近后点击掉落标记 → `pickup` 确认 51 ms，请求键 `42636270…`，事件携带 `drop.1`/`item.lost_moonspine`；掉落从地面快照与舞台移除，行囊变为 `[starter, drop.1]`（确认事件 1 次），浮字“获得 · 失落月脊”、`pickup` 音效、拾取收束环与火花 |
| 行囊与穿戴 | 按 B/点行囊按钮打开模态面板，打开期间移动输入被拦截（`move_blocked=true`）；选择槽位 1 并点“穿戴”，`equip` 确认 52 ms，`attack` 60→80，`equipped=drop.1`，角色武器资产切为 `asset.lost_moonspine`，HUD 武器名“失落月脊”，浮字“已穿戴 · 失落月脊”与 `ready` 音效 |
| 丢弃保护 | 丢弃初始武器返回 `protected`、丢弃已穿戴返回 `equipped`、装备/丢弃未持有实例返回 `not_owned`，对应浮字“初始武器无法丢弃”“已穿戴武器无法丢弃”“未持有该武器”均出现，行囊与穿戴不变 |
| 清场与升级 | 清剿首组 3 只猎犬（击杀耗时 9,133 / 1,367 / 4,699 ms）；待第 4 只重生后持稀有武器命中 80（基础 60），击杀后收到 `levelup`，从第 4 场战斗开始到事件到达 2,884 ms；达到 Lv.2、生命 140/140（回满）、攻击 88、经验 0/140；出现横幅“等级提升 · Lv.2”、浮字“升级！Lv.2”、上行环、`levelup` 音效；最终行囊 `[starter, drop.1]`，穿戴 `drop.1` |
| 资源与日志 | 客户端退出码 0、峰值 RSS 194,876 KiB；服务端 559 Tick，P50/P95/P99 0.027/0.075/0.115 ms（最大 0.170 ms），0 超时，峰值 RSS 11,572 KiB；音频历史包含 `loot`/`pickup`/`ready`/`deny`/`levelup`，无脚本错误 |

换装前后同目标对比：苔铁叶矛命中 60、失落月脊命中 80；按怪物生命（猎犬 150、守林兽 300）对应击杀击数由 3→2、5→4（Go 规则用例覆盖）。第 4 只猎犬击杀后经验 25×4=100 触发升级，符合“4–6 场普通战斗到首次升级”的设计假设。

### 拒绝路径与行囊规则（Go + HUD）

- `TestPickupDenialsOwnershipBagFullEquipAndDiscard` 覆盖归属他人 `not_owner`、已领取 `drop_gone`、行囊满 `bag_full`、初始武器 `protected`、已穿戴 `equipped`、未持有 `not_owned` 与备用武器丢弃成功；`TestPickupDeadAndBusyDenials` 覆盖倒地时拾取/装备/丢弃均 `dead` 且掉落保留、同一玩家并发拾取 `busy` 且队列中首个请求仅确认一次；`TestKillRewardsXPFirstDropAndPickupEquipFlow` 覆盖同请求键不同掉落 `request_conflict` 与重发原确认。
- `TestOwnershipExpiryAndDropCap` 验证归属计时到期后 `owner` 清空可被他人拾取，以及地面超过上限时移除最旧掉落；`TestLevelUpAttributesAndMaxLevel` 验证多级经验结转、升级回满与满级经验不溢出；`TestPickupCheckpointIsAtomicConfirmedAfterCommitAndRollsBack` 验证确认事件仅在提交后发出、失败回滚行囊/掉落/领取记录。
- HUD 烟测覆盖 `UI.denial_text` 全部拒绝原因文案、两步丢弃确认（首次点击只切换为“确认丢弃？再次点击”）、初始/已穿戴按钮禁用、离线清空行囊与掉落、行囊打开时摇杆/普攻输入拦截。

### 双人掉落归属与争夺

两个真实 Godot 客户端接入同一 Go 世界（玩家 ID `1` 与 `2`），共同击杀首只怪物：

| 项 | 实测 |
| --- | --- |
| 归属 | 本轮击杀者为 a（ID `2`），双方快照一致看到 `drop.1` 且 `owner=2`；击杀事件序号均为 12（归属跟随实际击杀者） |
| 非归属者尝试 | b 点按掉落标记 → `not_owner`，掉落保留，浮字“归属他人” |
| 归属者拾取 | a 拾取成功，行囊 `[starter, drop.1]`，浮字“获得 · 失落月脊”；b 行囊保持 `[starter]` |
| 归属者拾取后重试 | b 再请求同一掉落 → `drop_gone`，浮字“已被拾取”，不产生第二件物品 |
| 资源 | 客户端 a/b 峰值 RSS 193,252 / 192,500 KiB；服务端 156 Tick，P95 0.132 ms（最大 0.193 ms），0 超时，峰值 RSS 10,228 KiB |

### 确认丢失与幂等重试（真实 TCP 代理）

`growth_retry` 经 `PickupCutProxy` 接入：代理在客户端 WebSocket 文本帧中识别 `action:"pickup"` 后转发上游，但抑制服务端下行 0.45 s 以吞掉提交确认，随后切断双向连接并在 0.35 s 后恢复接受连接。

| 阶段 | 实测 |
| --- | --- |
| 代理动作 | 转发到切断 452 ms，切断到恢复 351 ms；仅切断一次，避免重连重发被再次切断 |
| 离线期间 | 客户端保留待确认拾取与请求键 `f9ef7443…`（`pending_while_offline=true`、`request_kept_across_cut=true`），输入与攻击被离线状态拦截 |
| 自动续接与重发 | 连接代次 1→2；以新 `action_seq` 重发同一 `request_id`；服务端从领取记录重发原 `pickup` 确认（`confirmation_request` 与原请求键一致，恢复后确认计数 1，`pickup_event_tick=472`），掉落已在服务端移除 |
| 结果一致性 | 行囊恰为 `[starter, drop.1]`、地面掉落数 0、`pickup_pending_after=false`；客户端识别重复确认显示“行囊已确认 · 失落月脊”并播放 `tap`，未重复播放 `pickup` 音效或拾取环（`duplicate_confirmation=true`、`pickup_cue_absent=true`） |
| 资源 | 客户端峰值 RSS 193,780 KiB；服务端 480 Tick，P95 0.068 ms（最大 0.394 ms），0 超时，峰值 RSS 10,732 KiB |

### 原子拾取与跨进程成长持久化（PostgreSQL 16）

- **Schema v3**：`003_growth.sql` 为 `characters` 与 `position_checkpoints` 增加 `progress_state JSONB`，新增 `world_drop_state(realm_id, map_id, state JSONB, updated_at)` 与 `pickup_claims(realm_id, map_id, character_id, request_id, drop_id, item_id, committed_revision, created_at)`，主键 `(realm_id, character_id, request_id)`、唯一 `(realm_id, map_id, drop_id)`、外键指向角色。
- **原子领取**（`TestPostgresPickupClaimIsAtomicIdempotentAndFenced`，0.22 s）：一次检查点写入角色进度（XP 25、行囊 2 件、领取记录 `req-1`）、清空地面掉落并插入 `pickup_claims`，修订号 1；相同操作重放返回原修订号；同操作不同进度判为 `errOperationReuse`；同请求键换 `drop.2` 被领取键拒绝；另一角色领取同一 `drop.1` 被掉落唯一约束拒绝且其角色/修订不变；缺少操作 ID 的失败事务整体回滚（进度仍 XP 25/行囊 2 件、无 `req-fail` 行、`next_drop` 不变）；世界重放 `req-1` 收到原 `pickup` 确认且行囊保持 2 件。
- **重启恢复**（`TestPostgresWorldRestoresGrowthAndDropsAfterRestart`，5.35 s）：真实世界端点经 WebSocket 击杀、拾取并再次击杀留下地面掉落 `groundDrop`，停止后确认数据库进度 XP 50/行囊 2 件/领取记录与地图掉落；关闭并重建存储与世界端点后恢复基线，进度/穿戴/行囊与地面掉落（`groundDrop`）与停止前一致，重放原请求键只返回一次确认且行囊不增加第三件。
- **真实子进程 SIGKILL**（`TestGrowthProcessRestartRestoresProgressAndIdempotentPickup`，2.45 s）：启动真实 `mini-legend-server` 二进制，击杀并拾取，轮询确认 PostgreSQL 中 `progress_state` 与 `pickup_claims` 已提交（行囊 2 件、XP 25、领取行 1），直接 SIGKILL（退出码 -1）；新进程以同一数据库与内容启动，恢复基线 XP 25、行囊 2 件（第二件 ID 为原 `dropID`）、穿戴 `starter`、地面掉落为空；以原请求键重试收到一次 `pickup` 确认，行囊未重复增加。
- **Schema 版本与校验**：`TestPostgresGrowthSchemaVersion`（0.09 s）核对迁移版本 3 与 `world_drop_state`/`pickup_claims` 两表存在；`TestProgressAndMapStateRestoreValidation` 覆盖非法等级/经验/行囊/重复或非法 ID 实例/缺失初始武器/非法装备/超长或重复领取记录/越界或安全区掉落/非法掉落或归属人 ID/超上限地面掉落/归属人与归属 Tick 不成对，以及恢复失败不残留部分掉落状态；`TestGrowthProfileValidationAndBundleLoading`、`TestLoadWorldConfigReadsGrowthProfile` 与 `TestActionValidationForGrowthActions` 覆盖配置与严格动作字段。
- **既有持久化回归**：`make persistence-check` 同时通过位置/战斗恢复（双客户端 SIGKILL 436 ms、数据库暂停/所有权丢失 2,991 ms、所有权连接终止失败退出、`TestCombatProcessRestartRestoresCombatState` 0.88 s、`TestPostgresCombatStateSurvivesRestart` 0.86 s、`TestSignalShutdownPersistsBlockedMovement` 0.57 s）。

## 视觉证据与画质

采集方式：Xvfb + llvmpipe 下以窗口模式运行正常入口脚本，按事件时刻读取实际 viewport 保存 960×540 PNG；两档各独立新服务端与新客户端，每档 4 张。完整指标、内存、draw calls 与音频历史见 `growth-result.json`。

| 画面 | 标准档 | 低档 |
| --- | --- | --- |
| 首次击杀稀有掉落光柱与横幅 | [01_loot_beam](phase-4/screenshots/standard/01_loot_beam.png) | [01_loot_beam](phase-4/screenshots/low/01_loot_beam.png) |
| 行囊比较（稀有 vs 初始，差值 60→80） | [02_bag_compare](phase-4/screenshots/standard/02_bag_compare.png) | [02_bag_compare](phase-4/screenshots/low/02_bag_compare.png) |
| 换装后世界（失落月脊模型与攻击 80） | [03_equipped_world](phase-4/screenshots/standard/03_equipped_world.png) | [03_equipped_world](phase-4/screenshots/low/03_equipped_world.png) |
| 升级 Lv.2（横幅、上行环与回满生命） | [04_level_up](phase-4/screenshots/standard/04_level_up.png) | [04_level_up](phase-4/screenshots/low/04_level_up.png) |

画面观察记录（供评审复核）：

- 01 画面在首杀后 140 ms 捕获：两档均可见稀有横幅“月脉回响 · 稀有掉落”、避让到横幅下方的 `+25 经验` 浮字、`击倒`/`-60` 浮字与地面月脉光柱/光屑；标准档玩家距掉落 2.2 m，标签显示“失落月脊 · 2.2 m”且拾取按钮隐藏；低档玩家在范围内，显示“失落月脊 · F 拾取”与右下“拾取 · 失落月脊”按钮（标准 120/120、低档 92/120）。标准档另有“闪避”浮字位于横幅下方，与横幅和 `+25 经验` 均不重叠；光柱底部与邻近怪物名牌仍有局部遮挡，深色底牌、品质印形状/文字与横幅承担主要可读性。
- 02 画面中行囊模态面板居中，背景战斗 HUD 隐藏并压暗；标题“行囊 · 武器 2/6”与“Lv.1 · 攻击 60”、六格槽位（穿戴标记、稀有品质印与图标）、详情卡“稀有 · 失落月脊 / 攻击 +20 · 月脉开环 / 攻击 +20（60 → 80）”及“穿戴”“丢弃”按钮层级清晰；空槽位不绘制多余文字。
- 03 画面中角色已切换为金色失落月脊模型，HUD 武器行显示“攻击 80 · 失落月脊”，世界浮字“已穿戴 · 失落月脊”，行囊按钮角标 2（标准 120/120、低档 92/120，经验均 75/100）；关闭行囊后战斗 HUD 恢复。
- 04 画面中两档均为 Lv.2、生命 140/140、经验 0/140、攻击 88 · 失落月脊同步更新；升级横幅“等级提升 · Lv.2”、金色上行环、浮字“升级！Lv.2”与 `levelup` 音效触发；同一快照的 `xp` 事件抑制“+25 经验”浮字，避免与升级浮字重叠；`击倒`/`-80` 与升级浮字错开，低档同帧的“闪避”浮字也与升级浮字错开，本帧无额外掉落标签遮挡，画面聚焦升级反馈。

| 指标（两档各一次，960×540 软件光栅） | 标准档 | 低档 |
| --- | --- | --- |
| 帧时 P50 / P95 / 最大（ms） | 53.33 / 73.69 / 148.71 | 24.10 / 29.48 / 146.94 |
| 采样帧数 | 316 | 1,098 |
| Draw calls（结束帧 / 峰值） | 127 / **141** | 95 / **99** |
| 可见图元（结束帧 / 峰值） | 122,790 / **123,268** | 42,224 / **42,818** |
| 渲染对象（结束帧 / 峰值） | 313 / 340 | 301 / 308 |
| 客户端峰值 RSS（KiB） | 1,030,628 | 1,013,092 |
| Godot 静态内存峰值（B） | 135,897,737 | 136,026,111 |
| 客户端退出日志 | 0 退出、无 `SCRIPT ERROR`/`ERROR:` | 同左 |
| 服务端 Tick P95 / 最大（ms） | 0.091 / 0.135 | 0.083 / 0.132 |
| 服务端峰值 RSS（KiB） | 11,088 | 11,972 |

两档预算：`tools/growth/check.py` 断言标准档峰值 ≤180 draw calls、≤200k 图元，低档峰值 ≤130 draw calls、≤120k 图元；实测峰值 141/99 calls 与 123,268/42,818 图元均在预算内（图元与 draw calls 峰值出现在光柱/多怪/升级环同屏阶段，较 Phase 3 战斗基线 103/93 calls 留出余量；低档峰值距 130 上限余 31 calls）。命中/拾取/升级火花池改为单个 `MultiMeshInstance3D`（28 个实例一次绘制）后，本轮门禁低档峰值 99 calls、标准 141 calls，较原逐实例绘制（153/125）显著下降；活动横幅显示时世界浮字自动下移避让，重叠浮字向上错开并在横幅阻挡时向下错开。低档关闭实时阴影与 MSAA、使用 LOD1 与接触影，图元约为标准档 35%。软件光栅帧时在不同轮次波动明显，仅作同环境正确性与趋势证据，不代表手机表现。

## 架构与工程取舍

- **沿用 ADR-002/003/004/006，只新增 ADR-007**：成长规则归属同一 Go 世界线程与 20 Hz 单写入者 Tick，事件复用 `combat.events` 有序流与观察者游标；不引入独立掉落/账号服务、消息队列或客户端本地判定。
- **手动穿戴与可观察差异**：首次击杀必掉稀有武器，但必须打开行囊比较并确认穿戴；`attack` 在服务端由“等级基础 + 已穿戴武器加成”计算并在挥击起手固定，因此换装后同一目标受击 60→80、猎犬击杀 3→2 击、守林兽 5→4 击，角色模型与 HUD 同步切换。
- **提交后确认与幂等键**：拾取在内存预留后由单个受所有权/修订保护的 PostgreSQL 事务同时写进度、掉落与 `pickup_claims`；提交成功才发 `pickup`，失败回滚内存并恢复掉落；同一 `request_id` 重试只重发原确认，不重复入包。客户端在断线与确认丢失时保留请求键并以新 `action_seq` 重发。
- **数据驱动与内容边界**：成长数值、经验表、拾取/行囊/归属限制、怪物经验与掉落权重全部来自 `content/growth` 与 `content/items`；编译器校验基础生命/攻击与战斗配置一致、奖励怪物集合一致、唯一初始武器与首次掉落非初始武器，并限制行囊上限为 6。
- **表现分层与预算**：舞台只读快照/事件驱动表现；掉落先光柱揭示再显示悬浮武器与品质环，掉落节点关闭投影；HUD 与行囊共用 `combat_ui.gd` 色板与 SVG 图标纹理，行囊打开时隐藏战斗 HUD 并按形状/纹理/字体分组绘制；有地面掉落时隐藏底部提示；火花池以单个 `MultiMeshInstance3D` 批量绘制，世界浮字自动避让活动横幅。两档 960×540 软件渲染峰值均落在门禁预算内，Phase 3 战斗回归预算不变。
- **Schema v3 与恢复**：`progress_state`、`world_drop_state`、`pickup_claims` 随既有检查点队列写入；空世界暂停归属倒计时与战斗推进；SIGKILL 后恢复等级/经验/行囊/已穿戴/首次掉落标记/地面掉落/下一掉落序号，重试原请求键仍只确认一次。

## 收口复核与并发边界加固（2026-12-20 第二轮）

在完整门禁之外按失败/重试/并发边界做了一轮代码审计，补齐以下回归：

- **满级经验不变式**：升级循环达到等级上限后清零溢出 `xp`，与恢复校验的“满级 `xp=0`”一致，避免 Lv.10 进度在重启加载时被判非法（`TestMaxLevelOverflowXPResetsForRestore`）。
- **提交后确认**：拾取检查点尚未提交时，同 `request_id` 重试不再从内存领取记录提前发 `pickup`；提交后只发一次确认，提交后重试仍重发原确认且不重复入包（`TestPickupCheckpointIsAtomicConfirmedAfterCommitAndRollsBack`）。
- **释放串行拾取槽**：该角色更早在途检查点（不含领取记录）终态失败时也回滚拾取预留并恢复掉落，避免地图唯一的在途拾取槽永久卡死；`pickup_claims` 约束冲突归为终态错误，检查点工作线程不再无限重试（`TestFailedCheckpointReleasesPendingPickupReservation`、`TestPickupClaimConflictIsTerminalForCheckpointWorker`）。
- **快照合并保留事件**：单连接待发快照在写入被覆盖时，把旧快照未送达的事件并入新快照，避免 `pickup`/`loot`/`denied` 等一次性反馈在慢连接或帧忙时丢失（`TestCoalescedSnapshotsPreserveUndeliveredEvents`）。
- **掉落落点与恢复校验**：掉落生成沿用既有 0.42 m 偏移；怪物位置或偏移不在合法野外点时，从怪物位置及外圈寻找可站立且非安全区的落点，保证导出的地图状态可被恢复校验接受（`TestDropSpawnUsesFreeWildGroundAndRestores`）；恢复校验要求归属人与归属 Tick 成对一致、地面掉落数不超过上限、行囊实例/掉落/归属人/领取记录 ID 符合动作字符集且不重复领取同一掉落；地图掉落在全部校验通过后才写入，失败不残留部分状态。
- **客户端协议与行囊**：`world_connection.gd` 拒绝 `alive` 与 `hp` 不一致、`xp_next=0` 时非零 `xp` 或未满级 `xp≥xp_next` 的快照；行囊点按空槽位只播放取消音且不改变选中（`world_connection_smoke.gd`、`combat_hud_smoke.gd`）。
- **冒烟脚本稳健性**：`combat_smoke.gd` 在预警出现时即松开普攻并脱离扇形，回到攻击距离后再按住，减少空挥与软件渲染帧时导致的偶发死亡；接近掉落停在 1.5 m 并等待 HUD 命中范围收敛，避免被存活怪物的近战避让圆或投影延迟卡住（拾取距离仍由服务端校验）。

完整门禁复核（2026-12-20）：`make phase4-check` 退出码 0，日志 491 行、136 条 `PASS`、约 6 分 11 秒；`growth_test.go` 14 项与 `combat_test.go` 15 项全部通过，无失败或超时。新增并发/恢复用例另以 `go test -race -count=20` 独立复测通过（1.494 s）。

## 验收边界与外部采集项

下列项目无法在当前无移动设备/无真人受试者的 Linux 环境内产生一手实测，按仓库规范不与本地工程证据混淆；采集步骤与通过标准保留在 [Phase 4 设备与人工验收清单](PHASE_4_DEVICE_CHECKLIST.md)、[设备/人工验收清单](PHASE_2_DEVICE_CHECKLIST.md) 与 [成长测试说明](../design/features/rewards/testing.md#acceptance-criteria)：

| 项 | 本地可复现替代证据 | 发布环境采集 |
| --- | --- | --- |
| 5 位首次体验者 | 正常入口自动回环：首次击杀必掉稀有武器、拾取/穿戴/升级完整链路、换装伤害 60→80、拒绝文案与两步丢弃 | 5 位首次体验者录屏/输入事件关联，记录 2 分钟内拾取率（目标 ≥4/5）与换装后可解释的可观测差异 |
| 真机触控/安全区/可读性 | HUD 9 组尺寸×刘海矩阵、合成触摸/鼠标/键盘事件、正常入口点按掉落标记/按钮与行囊面板操作 | Android/iOS 真机横屏触控、拇指舒适度、行囊/品质印/光柱可读性评审 |
| 真机帧时/内存/发热 | Xvfb + llvmpipe 960×540 两档帧时、峰值 draw calls/图元、静态内存与客户端 RSS；门禁断言标准 ≤180/200k、低档 ≤130/120k | 目标机型两档 3 分钟稳态与 15 分钟热衰减、PSS/温度 |
| 人工美术/声画/玩法签收 | 两档 4 张截图（光柱、行囊比较、换装世界、升级）、音频触发历史与无脚本错误日志 | 产品/美术/音频对照截图、录屏与真实听感评审并记录决议 |
| 真实移动网络/WSS/TLS | 本地回环正常入口、代理抑制确认并切断后的重连重试、PostgreSQL 16 原子领取与 SIGKILL 恢复 | 移动网络 150–300 ms RTT、丢包、WSS 证书与真实客户端时延；高并发经济负载 |
| 内容覆盖与后续范围 | 两件武器、单武器槽、6 格行囊、1–10 级、两种怪物掉落与 14 项 Go 成长规则/恢复测试 + 4 项成长集成测试 + `world_connection_smoke.gd` 协议负例 | 多职业、多部位/词条/强化/交易、BOSS 与多地图留给 Phase 5+ |

## 结论

Phase 4 规划内的交付与本地无设备门禁全部通过：成长切片已进入正常联机入口，首次引导掉落、光柱/品质印、原子拾取与确认丢失重试、双人归属争夺、武器外观/伤害差异、升级与 PostgreSQL 跨进程恢复均有自动化与真实进程证据（含满级溢出、提交后确认、检查点失败释放、快照合并保留事件与协议不变量回归）；`make phase4-check` 可复现。外部真机、首次体验者与人工美术/声画验收按上表在具备设备/受试者的发布流程中采集，不作为本地工程未完成项。
