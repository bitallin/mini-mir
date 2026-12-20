# Phase 5 同服在线评审与实测

2026-12-20 · 结论：**Phase 5 规划内工程、玩法与本地无设备门禁已完成**。在既有 Go 模块化单体、PostgreSQL 16 与 WebSocket JSON 上落地了账号/会话/角色归属、30 s 世界票据与断线/进程重启自动续接、单进程多地图槽位（3 × 24 人/图）、协议 2 角色名与稀疏战斗增量快照、Schema v4 存档、暗黑魔幻 `RealmEntry` 账号/角色入口及 64 会话压力验证。`make realm-check` 与 `make phase5-check` 通过；真机、真实网络/WSS、数据库运营与人工评审按 [Phase 5 设备与人工验收清单](PHASE_5_DEVICE_CHECKLIST.md) 在外部验收环境采集。

完整计划与取舍见 [Phase 5 同服在线计划](../production/PHASE_5_PLAN.md)，关键选型见 [ADR-008](../decisions/README.md)。

## 交付内容

| 层 | 文件 | 要点 |
| --- | --- | --- |
| 数据库迁移 | [004_accounts.sql](../../apps/server/migrations/004_accounts.sql)、[postgres.go](../../apps/server/postgres.go) | Schema v4：`accounts`、`account_sessions`、`world_tickets`；`characters` 增加 `account_id/name/name_key/created_at` 与区服唯一名索引，`resume_token_hash` 可空；`world_ownership`/`world_combat_state`/`world_drop_state` 加入 `instance_slot` 并重建主键 |
| 账号与角色 API | [accounts.go](../../apps/server/accounts.go)、[accounts_postgres.go](../../apps/server/accounts_postgres.go) | 注册/登录/退出撤销、区服目录、角色列表/创建、进入签发 30 s 票据；PBKDF2-HMAC-SHA256 210,000 次、16 字节盐、32 字节摘要；未知账号等量派生与统一 `invalid_credentials`；会话/票据仅存 SHA-256；用户名/角色名校验、每账号 4 角色、维护 `503 realm_closed` |
| 多槽位与票据世界 | [realm.go](../../apps/server/realm.go)、[main.go](../../apps/server/main.go)、[world.go](../../apps/server/world.go)、[world_socket.go](../../apps/server/world_socket.go)、[world_metrics.go](../../apps/server/world_metrics.go) | `realmHub` 顺序填充/在线固定/预留清理；每槽位独立 PostgreSQL 存储、咨询锁、所有权/检查点/Tick；`-instances 1..8`、`-realm-id/-name/-status`；协议 2 ticket hello、角色名、`instance_slot`、`session_active` 单连接围栏；合并 `/metrics` 与 `instances[]` |
| 协议与快照 | [combat.go](../../apps/server/combat.go)、[growth.go](../../apps/server/growth.go)、[world_connection.gd](../../apps/client/networking/world_connection.gd) | 本人完整成长、其他玩家 `{level,item}` 公开摘要；基线全量、后续 `combat.players` 稀疏增量；每连接 `combatView` 指纹与未送达增量/事件合并；客户端严格合并/移除/新可见校验；角色名位置字段与 HUD/远端视图 |
| 客户端入口与重连 | [account_client.gd](../../apps/client/networking/account_client.gd)、[realm_entry.gd](../../apps/client/bootstrap/realm_entry.gd)、[realm_entry.tscn](../../apps/client/bootstrap/realm_entry.tscn)、[realm_backdrop.gd](../../apps/client/bootstrap/realm_backdrop.gd)、[online_world.gd](../../apps/client/world/online_world.gd)、[combat_hud.gd](../../apps/client/combat/combat_hud.gd)、[combat_stage.gd](../../apps/client/combat/combat_stage.gd) | `RealmEntry` 暗黑魔幻卡片、区服状态、登录/注册、角色列表/创建/进入/退出、返回角色保留会话；`WorldConnection` `WAITING_TICKET`/`ticket_required` 自动重签与重连；`OnlineWorld` 账号票据刷新与“返回角色”；角色名身份显示 |
| 测试与工具 | [accounts_test.go](../../apps/server/accounts_test.go)、[accounts_integration_test.go](../../apps/server/accounts_integration_test.go)、[interest_test.go](../../apps/server/interest_test.go)、[realm_smoke.gd](../../apps/client/tests/realm_smoke.gd)、[realm_entry_smoke.gd](../../apps/client/tests/realm_entry_smoke.gd)、[worldload](../../apps/server/cmd/worldload/main.go)、[check.py](../../tools/realm/check.py)、[phase5-check.sh](../../tools/development/phase5-check.sh) | Go 单元/集成（票据、重连、过期、维护、跨账号、角色上限、Schema v4、成长经票据恢复、所有权）；真实 UI 驱动双人/重启/重登；`worldload -accounts -instances -pattern loop` 64 会话；`make realm-check`/`make phase5-check` |

## 复现环境与命令

- 主机：AMD EPYC 7542 32-Core（容器可见 128 逻辑核），Linux 3.10.0-1160.95.1.el7.x86_64，glibc 2.31。
- 工具链：Godot 4.7.2.stable.official.ed1daf0bf、Go 1.27.5、Python 3.11.15、PostgreSQL 16.16（`POSTGRES_IMAGE=postgres:16` Docker 容器）。
- 渲染证据：Xvfb `-screen 0 1280x800x24`，Compatibility（`gl_compatibility`），Mesa 21.2.6 `llvmpipe (LLVM 12.0.0, 256 bits)`，音频驱动 `Dummy`，客户区 960×540。本机 `rg` 为 shell 函数，需把真实 ripgrep 二进制目录置于 `PATH` 前部。

```sh
PATH="<ripgrep-bin-dir>:$PATH" \
GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64 \
GO_BIN=/path/to/go1.27.5/bin/go \
POSTGRES_IMAGE=postgres:16 \
make realm-check

make phase5-check

# 单场景复跑（自动启动/清理一次性 PostgreSQL）
.venv/bin/python tools/realm/check.py --godot "$GODOT_BIN" --project apps/client \
  --server build/bin/mini-legend-server --content build/server-content/maps.json \
  --worldload build/bin/worldload --output build/realm --scenarios api,online,capacity,visual
```

`make realm-check` 依次运行 `api`、`online`、`capacity`、`visual` 并写出 `build/realm/result.json` 与各场景原始日志/回执；原始结果与关键截图已归档到 [phase-5/result.json](phase-5/result.json)、[realm-load-64.json](phase-5/realm-load-64.json)、[在线双人摘要](phase-5/online/summary.json) 与 [截图](phase-5/screenshots/01_realm_login.png)。

## 实测结果

| 检查 | 结果 | 证据 |
| --- | --- | --- |
| API 失败路径（`api`，0.79 s） | **通过**：目录返回 `realm.local`/`open`/3 实例/72 容量；注册成功/大小写重复 `username_taken`；错误密码 `401 invalid_credentials`；新登录会话与原 token 不同；无会话角色列表 `401`；创建“月色行者”（UUID，Lv.1）；重复名 `character_name_taken`；非法名 `invalid_character_name`；跨账号进入 `404 character_not_found`；票据 64 hex、`/world?slot=0`、槽位 0/角色名匹配；退出撤销后列表 `401`；维护区服目录 `maintenance` 且 `enter` 返回 `503 realm_closed` | `build/realm/result.json`、`build/realm/api*.log` |
| 双人正常入口、重启与重登（`online`，4.23 s） | **通过**：两个真实 Godot 客户端经 `RealmEntry` 注册/创建“行者甲/行者乙”/进入槽位 0 同一实例；ID/角色名/HUD 名/初始成长一致；互见名牌与角色名；移动后检查点修订 >0 且 X 前移 >0.9 m，双方对彼此位置观察一致；服务端 SIGKILL 后自动新票据重连到新实例，恢复同一角色 ID/名/检查点位置/成长；终止甲客户端进程后重新登录账号选择同一角色，恢复同一 ID/名/位置/成长；乙再次看到甲角色名 | `build/realm/online/`（回执、客户端/服务端日志、`summary.json`） |
| 64 会话容量与带宽（`capacity`，36.59 s） | **通过**：`worldload -accounts -sessions 64 -instances 3 -map map.nightfall_ashroad -pattern loop -warmup 15s -duration 15s`；槽位 24/24/16（总 64，无拒绝），模式中 3 个公告板/世界实例均 ≤24；端口指标见下 | [realm-load-64.json](phase-5/realm-load-64.json)、[capacity/summary.json](phase-5/capacity/summary.json) |
| 入口视觉（`visual`，2.53 s） | **通过**：Xvfb 960×540 抓取 `01_realm_login.png`（登录/注册卡片、服务器地址、区服状态“夜色边境 · 开放 · 在线 0”）与 `02_realm_characters.png`（角色“月下守夜 · Lv.1”、创建/进入/退出、页脚）；卡片完整居中、无裁切、文本清晰 | [01_realm_login.png](phase-5/screenshots/01_realm_login.png) · [02_realm_characters.png](phase-5/screenshots/02_realm_characters.png) |
| 服务器与数据库 | **通过**：合并 Tick P50/P95/P99 **0.202/7.938/9.458 ms**（最大 13.299 ms，0 超时）；快照 P50/P95 **1,041/1,446 B**（最大 1,991 B）；下行 P50/P95 **10.42/11.23 KiB/s**（预算 ≤20）；平均可见玩家 7.52（最大 14，单图 24 人环线错峰）；检查点 **1,418 完成 / 0 失败 / 0 重试**，队列峰值 9，保存 P95 5.129 ms、总耗时 P95 7.771 ms；峰值 RSS **28,412 KiB**，15 s 测量窗 CPU 9.22 s；干净 SIGTERM；库内 3 槽位所有权、1,487 检查点行、新增 64 角色 | [realm-load-64.json](phase-5/realm-load-64.json) |
| Go 单元/集成 | **通过**：`go test -race ./...`、`go vet ./...`；账号/密码/角色校验、摘要/UUID、hub 顺序填充/预留释放/过期/在线固定、票据/成长摘要/稀疏增量合并；集成测试覆盖票据 API/WS 全流程、`session_active`、过期票据、SIGKILL 后同角色位置/等级 2/攻击 88/装备与 2 件行囊经新票据恢复、列表等级一致 | `make server-check` / `make persistence-check` |
| 全量回归门禁 | **通过**：`make phase5-check` 退出码 0（`client-check`、`content-test` 36 项、`server-check`、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`、`realm-check`），2026-12-20T20:43:08Z→20:49:53Z 约 6 分 45 秒，日志 529 行 / 151 条 `PASS`；战斗回归首击 268 ms/复活 3,000 ms、成长回归拾取 51 ms/攻击 60→80/Lv.2、旧双客户端离线 82 ms/续接 389 ms | [phase5-check.log](phase-5/phase5-check.log) |

### 关键设计取舍与审计

- **票据而非一次性令牌**：30 s 可复用票据让客户端断线/超时重试无需先判断服务端是否消费；同角色单连接由世界实例 `session_active` 围栏保证，第二活跃连接被拒绝，过期后 `ticket_invalid` 再由 API 重签。数据库只保存 SHA-256 摘要，票据绑定区服/地图/槽位/账号/角色，不跨槽位或角色使用。
- **槽位顺序填充**：早期玩家共享槽位 0，满 24 人才开启槽位 1/2；已在线和断线窗口内角色固定在原槽位，预留过期后回收。每槽位独立数据库所有权与检查点，角色行跨槽位共享，避免单图实体状态互相覆盖；合并 `/metrics` 暴露每个槽位的 Tick/会话/检查点。
- **稀疏战斗增量与合并**：原每帧完整 `combat.players` 在 24 人密集同图下约 6 KiB/帧（60 KiB/s，超预算）；仅把其他玩家成长换成摘要在高密度下仍超 20 KiB/s。改为基线全量 + 每连接指纹只发变更/新可见玩家后，正常与高密度环线负载下行降至 10–11 KiB/s（P95 1,446 B/帧）。连接待发帧被覆盖时把旧帧玩家更新与事件并入新帧，新增 `TestCombatSnapshotDeltaAndCoalescing` 验证未送达更新不丢；客户端严格合并并拒绝缺失新可见玩家/成长被移除的快照，`world_connection_smoke.gd` 覆盖稀疏/离开视野/畸形负例。
- **角色名与身份**：`welcome.character_name`、位置 `name` 与 HUD 角色名让同服玩家可辨识；账号模式不返回 `resume_token`，匿名 legacy 仍用于旧地图回归；无战斗地图的空 `combat` 基线经 `multiplayer-check` 回归发现并修正。
- **Gateway 入口呈现**：沿用 `combat_ui.gd` 色板、字体（Noto Sans CJK）与 SVG 徽记，暗色渐变/月环/叶徽水印背景；修正 Center 锚点导致卡片初始偏移，增加 `realm_entry_smoke.gd` 卡片不越界与离线错误断言。

### 已知边界与外部验收

- 账号系统是本地回环技术验证：无设备绑定/找回密码/验证码/封禁/审计、无速率限制与登录审计，票据为短期承载令牌（公网需强制 WSS、轮换/限流等）；未实现多区服目录运维或跨服。
- 64 会话压测为单进程 3 槽位、环线导航移动（安全区无怪物战斗）、同机回环与一次性 PostgreSQL；真实 WSS/移动网络 150/300 ms RTT 与丢包、长时热衰减、真实战斗密度、跨机数据库/所有权故障与自动拉起仍未验证。`worldload -pattern route` 在野外走廊会被无战斗机器人无法处理的怪物阻挡，压测使用 `loop` 模拟安全区均匀移动，不替代真实玩家行为。
- 客户端无位置预测/回滚，仍用权威快照平滑；增量快照依赖当前连接基线，重连/重启通过新基线恢复，不重放旧事件；增量缓存更新与事件合并在单实例内存中，若后续需要跨重连游标/确认序列或外部事件订阅需升级协议。
- 入口仅在 Xvfb 960×540 桌面环境做静态截图与离线布局校验；手机小屏/刘海/软键盘、真机触控、真机帧时/PSS 与人工视觉/体验评审按 [Phase 5 设备与人工验收清单](PHASE_5_DEVICE_CHECKLIST.md) 执行，不因本地门禁通过改写为已验收。
