# Phase 8 区服与活动评审与实测

2026-12-21 · 结论：**Phase 8 规划内工程与本地无设备门禁完成**。在既有 Go 模块化单体、PostgreSQL 16、协议 2 与 `RealmEntry → OnlineWorld` 正常入口上，交付多区服目录/心跳与跨区隔离、数据驱动限时活动与公告栏推送、取权分级与幂等审计的运营 API/CLI，以及 v7→v8 升级/备份恢复/新版本拒绝演练与双区服并发容量测量。最终一次 `make phase8-e2e` 五场景与完整 Phase 0–8 门禁目标序列全部通过（最新 `build/phase8/result.json`，归档 [phase-8/result.json](phase-8/result.json) 与 [phase8-check.log](phase-8/phase8-check.log)）；真机、真实 WSS/移动网络、生产发布与人工运营/体验评审按 [Phase 8 设备与人工验收清单](PHASE_8_DEVICE_CHECKLIST.md) 在外部环境采集。

## 交付范围

| 关注面 | 实际交付 | 边界与证据 |
| --- | --- | --- |
| 多区服目录与心跳 | Schema v8 `realms` 表；`main.go` 启动注册自身并每 500 ms 心跳（`players_online`/`heartbeat_at`），`-realm-id/-realm-name/-api-base` 配置；`GET /api/v1/realms` 返回全部区服容量/内容版本；2500 ms 无心跳推导 `offline`，显式 `maintenance` 优先并在重启后保留；旧库无行时回退本地目录 | `realms` 场景两进程共享 DB：目录含两区服且 `api_base/capacity_sessions=48/max_players_per_map=24/map_instances=2/max_characters_per_account=4` 正确；SIGKILL 后 **2.47 s** 目录显示 `offline`；重启后心跳恢复 `open`；显式维护跨重启保持；`Go` 单测 `realmCatalogJSON` 离线/维护/容量与目录回退 |
| 跨区隔离 | 全局账号/会话；角色列举/创建上限/进入按 `realm_id`；票据绑定 `realm_id/map_id/slot/account/character`；世界 WebSocket 按实例区服校验；维护状态由 DB 驱动 | 同账号 A 区 4 角色上限 409 `character_limit`、B 区独立且同名角色可建；跨区 `/enter` 404 `character_not_found`；A 票据与伪造票据在 B WebSocket 均 `{"type":"rejected","code":"ticket_invalid"}`；DB 维护时 `/enter` 503 `realm_closed`，恢复后可进；Go 集成测试覆盖角色/票据/目录/公告隔离 |
| 活动定义与窗口 | `shared/schemas/event.schema.json`、`content/events/ash_tide.json`（灰烬潮汐 300 s +50%）、`build_maps.py --events` 双视图与内容指纹；`realm_events` 窗口（运营启停、时长 30–3600 s、`revision`）；`eventKillXP` 仅作用于怪物击杀（含 BOSS 贡献者），多活动相加封顶 200%；到期自动停止加成 | `test_phase8_content.py` 5 项通过；Go 单测/集成与 `live` 真实 HUD 验证活动条 `灰烬潮汐 · +50% · 04:56`；灰烬猎犬击杀 XP **+37**（基础 25），活动结束下一杀 **+25**；事件结束/开始横幅与 `ui.ready`；实例到期 `pruneFeed` 广播移除；未知/重开/重停 404/409 边界通过 |
| 公告与推送 | `announcements`（1–60 runes 单行、normal/urgent、TTL 30–86400 s、默认 3600 s、活跃上限 3、撤销）；公开只读接口；协议 2 加法 `welcome.bulletin` 与顶层 `bulletin`；500 ms 异步 DB feed 轮询经 hub 命令队列、指纹去重后广播；客户端严格解析与 HUD 展示/断线清理 | 发布/重放/撤销/上限/过期过滤全部通过；`live` 进入收到 `公告 · 灰烬潮汐将至…` 横幅，运行中收到紧急公告推送 `紧急公告 · 紧急：灰烬潮汐将提前平息`（未重连、事件保持激活），停止事件显示 `活动结束 · 灰烬潮汐`；SIGKILL 重启后 434 ms 重连并恢复两条公告基线、无活动条；`world_connection_smoke` 畸形 `bulletin` 负例与 `combat_hud_smoke` 布局/横幅通过；公告不进入快照 |
| 运营鉴权与审计 | `ops_accounts`（PBKDF2 210,000 次、viewer/operator/admin）、`ops_realm_grants`、`ops_sessions`（12 h 哈希令牌）、`ops_requests`（`operator_id+request_id` 幂等、载荷哈希、重放结果）、`ops_audit`；`cmd/opsadmin` 离线建号；`/api/v1/ops/...` 登录/登出/目录/状态/审计/结算/公告/活动/区服状态；`applyOpsRequest` 持区服行锁同事务变更+审计+幂等键 | `ops` 场景：`opsadmin` 成功/重复用户名/缺授权/未注册区服/非法角色/密码参数（32 B 哈希+16 B 盐、210000 次迭代）与不输出明文；viewer 只读授权区服、operator 变更授权区服、admin 切换 B 区维护并让真实 `/enter` 返回 `realm_closed`；未知事件/回收站/越权/校验/上限/冲突状态码全部断言；审计 9 行公告动作倒序+全部事件动作=12 行、账本与请求行数一致；`settlements` 空/过滤/非法 kind 断言 |
| 幂等重试与事故 | 响应丢失：本地 TCP 代理丢弃已提交 201 响应，客户端 `RemoteDisconnected` 后同 `request_id` 重试；锁超时：PostgreSQL 表锁令发布请求超时，事务回滚无状态/审计/请求残留，解锁后重试成功 | `ops` 场景实测：后端 201 被代理丢弃后重试返回 `200 replayed:true` 且同一公告 ID，公告/请求/审计各 1；2.74 s 表锁下客户端超时后 DB 0 残留，重试 201、再重放 200；Go 集成测试以表锁+cancel 复验同样回滚；最终 A 区 6 公告（3 活跃）/12 审计/12 请求，B 区 2 审计/2 请求 |
| 客户端入口与 HUD | `RealmEntry` 多区服选择行、公告提示、按区服切换 base URL/头部/角色列表/公告；`CombatStage` bulletin 重同步/断线清理；`CombatHUD` 148×28 活动常驻条（位于返回角色左侧）、3 行折行公告横幅、紧急公告/活动开始/结束提示；单区服隐藏选择行 | `realm_entry_smoke.gd`、`world_connection_smoke.gd`、`combat_hud_smoke.gd` 无头通过；`live` 9 张 960×540 截图（见下）与帧时/绘制/内存采样；`phase8_smoke.gd` 走完正常 UI 流程并断言公告/活动/角色空态/重连基线 |
| 发布与容量演练 | `release` 场景：psql 应用 001–007 并种子旧账号/角色/检查点/审计/所有权 → `pg_dump` v7 → v8 进程自动迁移 → 旧账号登录/角色列表 → opsadmin/运营操作 → 重启幂等 → `pg_dump` v8 → 恢复新库并重启服务 → 拒绝 schema 版本 9；`capacity`：两区服并发各 25 会话/2 槽位共享 DB，验证目录在线合计 50、隔离与资源预算 | 详见下方实测表与 [release 摘要](phase-8/release/summary.json)、[capacity 摘要](phase-8/capacity/summary.json) |
| 工具与文档 | `events_test.go`/`ops_test.go`/`phase8_integration_test.go`、`test_phase8_content.py`、`tools/phase8/check.py`、`tools/development/phase8-check.sh`、`Makefile` `opsadmin-build/phase8-e2e/phase8-check`；计划、规则设计、ADR-011、架构/内容/UI/性能/质量门禁/状态/路线图/日志/设备清单 | 归档 `docs/reports/phase-8/`（`result.json`、五场景 `summary.json`、回执、`live/shots/`、`release/backup-v7.sql`/`backup-v8.sql`、两组 capacity 原始报告、日志） |

## 运行方式

```bash
# 完整 Phase 8 端到端（一次性 PostgreSQL 16 + 真实 Go + Godot Xvfb + 运营 API/CLI）
make phase8-e2e

# 只跑某场景
make phase8-e2e PHASE8_ARGS="--scenarios ops"
make phase8-e2e PHASE8_ARGS="--scenarios live"

# 本地无设备全量门禁（Phase 0–8）
make phase8-check
```

环境：Linux x86_64（报告 128 CPU，软件渲染）、Godot 4.7.2.stable、Python 3.11.15、PostgreSQL 16.16（一次性 Docker 容器）、Xvfb 960×540 / Compatibility / llvmpipe / Audio Dummy。`make phase8-e2e` 输出 `build/phase8/result.json`、各场景摘要/日志/回执/截图；本次证据归档到 [docs/reports/phase-8/](phase-8/)。

## 实测结果

| 验证面 | 结果 | 关键实测 |
| --- | --- | --- |
| `make phase8-e2e` 五场景 | **通过**（总计约 62.5 s） | `realms` 5.96 s、`ops` 10.64 s、`live` 19.14 s、`release` 12.27 s、`capacity` 14.06 s；全部退出码 0，服务 SIGTERM 0 且无 panic |
| `make server-check` | **通过** | `go test -race ./...` + `go vet ./...`；新增 `events_test.go`（规则/bundle/feed 过滤与过期/活动加成仅怪物/叠加封顶/空公告 JSON）与 `ops_test.go`（RBAC/区服授权/请求 ID/载荷哈希/文本与 kind/API base/错误/limit/目录离线容量）通过，旧 Phase 0–7 测试保持通过 |
| Go 集成测试（真实 PG 16） | **通过**（32.640 s） | 在一次性容器新建空库执行 `go test -race -tags integration -count=1 .`（设置 `MINI_LEGEND_TEST_SERVER`/`MINI_LEGEND_TEST_CONTENT`）：新增 2 项 Phase 8 真实 PostgreSQL 测试与既有账号/战斗/成长/任务/地图/停机/进程重启集成全部通过；覆盖目录/隔离/票据握手/维护、权限/幂等/上限/审计/结算/锁超时回滚 |
| 内容与音频测试 | **通过** | `python -m unittest discover -s tools/content_pipeline` 46 项通过（含 5 项 Phase 8 活动内容编译/双视图/非法/空目录/省略）共 76.45 s；`make content` 重建两图/内容/音频并更新内容版本 `6faec30e6e93247e938cd4e050d83183e21e197942606122b70d8b1b6e0b9c5c` |
| 客户端无头回归 | **通过** | `realm_entry_smoke.gd`（旧单区服入口布局/错误）、`world_connection_smoke.gd`（bulletin welcome/增量/畸形/旧欢迎兼容）、`combat_hud_smoke.gd`（9 组尺寸×安全区含 `event` 矩形与公告横幅/活动条/多行折行）均 PASS 退出 0 |
| `live` Godot 端到端 | **通过**（19.14 s） | 真实 UI：两区服选择行/公告提示→切换 B 改 URL 与角色空态→切回 A 注册建角进入→欢迎 bullet 活动条 `灰烬潮汐 +50%`（剩余约 295.7 s）与公告横幅→自动击杀首经验 **37**→紧急公告实时推送横幅→停止活动横幅与活动条移除→下一杀经验 **25**→SIGKILL/重启重连 **434 ms** 且公告两条恢复、活动条为空；9 张 960×540 截图 64,947–502,355 B；189 帧采样帧时 P50/P95/P99 **0.050/0.071/0.142 s**（最大 0.144 s），峰值 **185 draw calls / 126,796 图元 / 476 objects**，Godot 静态内存 156,572,006 B / 峰值 158,930,567 B；目录在线观测 A=1、B=0；DB 核对 A 公告 2/B 1、事件 stopped revision 2、A 审计 publish×2+start+stop、请求 5、角色 A 1/B 0 |
| `ops` 事故与权限 | **通过**（10.64 s） | 上述代理响应丢失重试、2.74 s 表锁超时回滚后重试、RBAC/区服授权/校验/上限/审计/结算、维护阻断真实账户进入；最终 DB 账本 6 公告（3 活跃）/12 审计/12 请求（A）与 2/2（B）一致；`opsadmin` 与真实 API 路径全部成功 |
| `release` 发布演练 | **通过**（12.27 s） | v7 种子检查点/角色/账号/结算保留；v8 进程自动升级 **0.12 s**（schema_migrations `1..8`），旧账号 `legacy_keeper` 登录并读出 Lv3 `旧夜行者`；升级后 opsadmin/公告/活动/审计写读正常；重启后 schema 不变、审计 2/请求 2、所有权 epoch 8→9；`pg_dump` v7 **16,426 B**（SHA-256 `e1c2011e…`）、v8 **32,209 B**（`19b29f53…`）恢复新库后可登录/读角色/读公告/复用运营会话，所有权 epoch 10；schema 版本 9 数据库启动被拒绝（退出码 1，`newer than this server`） |
| `capacity` 双区服并发 | **通过**（14.06 s，其中负载 12.35 s） | 每区服 `worldload -accounts -pattern auto -sessions 25 -instances 2` 同时共享 DB：两区服槽位均 **24/1**、无拒绝；目录在线合计 **50**；A Tick P50/P95/P99 **0.160/9.704/11.273 ms**（最大 29.213 ms，0 超时），B **0.190/9.838/11.419 ms**（最大 28.698 ms，0 超时）；快照间隔 P95 **105.34/105.34 ms**，密集自动下行 P95 **58.59/59.72 KiB/s**（≤100 密集护栏）；检查点 **400/451 行**，0 失败/0 重试；峰值 RSS **24,164/25,064 KiB**，测量窗 CPU **3.62/3.88 s**；DB 每区 25 角色/25 票据/2 所有权槽位、400/451 检查点行，跨区账号角色 0 泄漏 |


## 重放与归档

- 完整结果与五场景摘要：[result.json](phase-8/result.json) · [realms 摘要](phase-8/realms/summary.json) · [ops 摘要](phase-8/ops/summary.json) · [live 摘要](phase-8/live/summary.json) · [release 摘要](phase-8/release/summary.json) · [capacity 摘要](phase-8/capacity/summary.json)
- 截图（960×540，llvmpipe）：[01_realm_select](phase-8/live/shots/01_realm_select.png) · [02_realm_switch_notice](phase-8/live/shots/02_realm_switch_notice.png) · [03_cross_realm_characters](phase-8/live/shots/03_cross_realm_characters.png) · [04_world_event_banner](phase-8/live/shots/04_world_event_banner.png) · [05_event_hunt_bonus](phase-8/live/shots/05_event_hunt_bonus.png) · [06_urgent_announcement](phase-8/live/shots/06_urgent_announcement.png) · [07_event_ended](phase-8/live/shots/07_event_ended.png) · [08_after_stop_hunt](phase-8/live/shots/08_after_stop_hunt.png) · [09_reconnected_baseline](phase-8/live/shots/09_reconnected_baseline.png)
- 原始回执与报告：`phase-8/live/{entered_world,event_active,urgent_received,event_ended,event_stopped,reconnected}.json`、`client-result.json`、`phase-8/capacity/realm-{a,b}.json`、`phase-8/release/backup-v{7,8}.sql`；日志归档在 `phase-8/logs/`。

## 验收结论与缺口

- **已满足本地可复现门槛**：目录/心跳离线与维护保留、跨区角色/票据/世界握手隔离、活动规则与击杀加成/到期、公告与紧急推送/重连基线、viewer/operator/admin 授权、请求幂等重放与响应丢失重试、表锁超时回滚、审计与结算查询、v7→v8 升级/备份恢复/拒绝新版本、双区服 50 会话容量与隔离、客户端截图/布局与日志无错误。
- **观察到的工程缺口**：`live` 场景峰值 **185 draw calls** 高于既有战斗稳态 160 预算（与 Phase 6 端到端 182 同类，出现于 3 只怪物+自动战斗+多条横幅场景，截图 `05_event_hunt_bonus` 183 calls）；后续在新增 HUD/活动特效前需继续批处理/精简并按真机数据复核。`ops` 公告/审计未做保留清理策略、公告到期行保留在表内；`ops_sessions` 过期清理仅带索引无定时清理，长期需加维护任务。
- **外部验收/后续项**：真机触控/小屏/刘海/软键盘、帧时/发热/PSS、真实 WSS/移动网络、2 vCPU/2 GiB 目标主机与多区服长时容量/故障域、生产级发布审批/灰度/回滚与 PostgreSQL 备份/WAL/PITR/主备演练、运营后台 UI（当前仅 API/CLI）与活动排期、更多活动效果、5 位首次体验者、人工美术/声画/体验评审和产品放行按 [Phase 8 设备与人工验收清单](PHASE_8_DEVICE_CHECKLIST.md) 执行。
- **全量 Phase 0–8 门禁**：`tools/development/phase8-check.sh` 的完整目标序列已在本地执行通过（因单条工具命令 10 分钟上限，按三段运行并合并日志至 [phase8-check.log](phase-8/phase8-check.log)，共 757 行/47 处 `PASS`，三段耗时 2m05.7s + 4m43.7s + 5m24.0s ≈ **12m13.5s**）：`client-check`、`content-test`（46+7=53 项）、`server-check`、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`（含全量 Go 集成）、`realm-check`、`phase6-e2e`、`phase7-e2e`、`phase8-e2e` 全部通过；`realm-check` 的 `api/online/capacity/visual` 均 PASS（online 4.47 s、capacity 36.49 s）。首轮试跑发现 Phase 5 `realm-check` 的 `api` 场景遗留显式 `maintenance`，Phase 8 按设计跨重启保持维护状态导致后续 `online` 场景 `/enter` 被拒；已将 `tools/realm/check.py` 的 `api` 场景结束前以显式 `-realm-status open` 恢复测试账号区服并断言目录回到 `open`（并增强 `realm_smoke.gd` 进入失败诊断），这属于测试夹具适配新持久语义，不改变生产行为。三段合并日志不含 `persistence-check` 段（该目标在早先同代码运行中已通过）；收尾时又以相同工作区单独重跑 `make persistence-check` 退出 0（日志 [persistence-check.log](phase-8/persistence-check.log)：Go 全量集成 32.640 s、SIGKILL 后位置恢复 440 ms、数据库暂停/所有权丢失 2,908 ms、所有权连接终止失败退出），与 [phase8-check.log](phase-8/phase8-check.log) 一并归档。
