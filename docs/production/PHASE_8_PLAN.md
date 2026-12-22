# Phase 8 区服与活动计划

2026-12-21 · 目标：在既有 Go 模块化单体、PostgreSQL 16、协议 2、`RealmEntry → OnlineWorld` 入口与 Phase 5 账号/角色/票据边界上，交付**多区服目录与隔离、数据驱动限时活动、活动/公告公告栏、运营权限与审计，以及可复现的发布/备份恢复演练**。路线图 Phase 8 行见 [ROADMAP](../ROADMAP.md)，关键取舍见 [ADR-011](../decisions/README.md)。

## 范围与验收

| 能力 | 交付 | 验收门槛 |
| --- | --- | --- |
| 多区服目录与存活 | Schema v8 `realms` 目录（`realm_id`、显示名、`status open|maintenance`、`api_base`、`map_id`、`content_version`、`map_instances`、`max_players_per_map`、`players_online`、`heartbeat_at`、`updated_at`）；进程启动注册自身、每 500 ms 心跳、`GET /api/v1/realms` 返回全部区服目录与容量；2500 ms 无心跳推导为 `offline`（显式 `maintenance` 优先）；`-api-base` 与 `-realm-id/-realm-name` 配置 | 两个真实区服进程共享同一数据库时任一区服可见完整有序目录、容量与内容版本；SIGKILL 一个区服后目录在约 2.5–3 s 内显示 `offline`；重启恢复心跳显示 `open`；显式 `maintenance` 跨重启保持且不被心跳覆盖；缺 `realms` 行的旧库回退本地目录 |
| 跨区隔离 | 账号/会话全局；角色列表、建角上限与进入按 `realm_id` 过滤；世界票据绑定 `realm_id/map_id/slot/account/character`；世界 WebSocket 仅接受本区服本票据；`handleEnterCharacter` 读取数据库区服状态而非仅启动参数 | 同一全局账号在两区服角色列表互不可见、同名角色可各建、单区每账号 4 角色上限互不影响；跨区 `/enter` 返回 `character_not_found`；A 区服票据在 B 区服 WebSocket 返回 `ticket_invalid`（含伪造票据）；维护状态下 `/enter` 返回 `503 realm_closed`，恢复 `open` 后可进入 |
| 数据驱动活动 | `shared/schemas/event.schema.json`（`event.*`、显示名 1–24、说明 1–120、默认时长 30–3600 s、效果 `xp_bonus` 1–200%）；`content/events/ash_tide.json`（灰烬潮汐，300 s，+50%）；`build_maps.py --events` 编译客户端公开摘要/服务端规则双视图并纳入内容指纹；服务端仅在怪物击杀经验上应用活动加成（`eventKillXP`，任务奖励不变，多活动叠加封顶 200%）；活动窗口存 `realm_events`（操作员启停、默认/自定义时长 30–3600 s、`revision`、`starts_at/ends_at`） | 内容测试覆盖双视图白名单、确定性/版本变化、非法 Schema/范围/空目录/未配置省略；活动生效时灰烬猎犬击杀经验 25→37、荒林怪 60→90，结束后回 25/60；未知活动 404、重复开启冲突 `event_active`、已停用停止冲突 `event_inactive`；实例本地过期即停发加成并广播移除，无需等待下次轮询 |
| 公告与推送 | Schema v8 `announcements`（单选文本 1–60 runes、`normal|urgent`、TTL 30–86400 s、默认 3600 s、每区服活跃上限 3、撤销）；`ops_audit`/`ops_requests` 记录发布与撤销；协议 2 仅加法：`welcome.bulletin={announcements:[{id,text,kind}],events:[{id,display_name,summary,remaining_s,xp_bonus_percent}]}` 与顶层 `{"type":"bulletin",...}`；区服每 500 ms 异步轮询 DB feed 写入 hub 命令队列，仅 fingerprint 变化时广播；公开 `GET /api/v1/realms/{realm}/announcements` 返回活跃公告（newest first，≤3） | 客户端严格校验 `bulletin`（≤3 公告/≤4 活动、重复 ID/超长/非法 kind/时长为负/超 86400/加成越界拒绝）；`welcome` 携带基线，变化时推送新公告/活动开始/结束；断线重连从基线恢复；`world_connection_smoke` 与 `combat_hud_smoke` 覆盖；真实 Godot 截图验证活动条、公告横幅与 3 行折行省略；公告不进入 10 Hz 快照字节 |
| 运营权限与审计 | `ops_accounts`（PBKDF2-HMAC-SHA256 210,000 次、角色 `viewer/operator/admin`）、`ops_realm_grants`（viewer/operator 按区服授权，admin 全局）、`ops_sessions`（12 h 哈希会话）；`cmd/opsadmin` 离线建号（`-username/-role/-realms/-database-url`，密码取环境变量或 stdin）；`/api/v1/ops/...` 登录/登出/区服目录/状态/审计/结算/公告发布撤销/活动启停/区服状态；`ops_requests` 以 `(operator_id,request_id)` 幂等，同载荷重放返回原结果 `replayed:true`，异载荷 409 `request_reused`；变更+审计在持区服行锁的同一事务；`ops_audit` 记录操作者、动作、目标、请求 ID、detail | `opsadmin` 重复用户名/缺授权/未注册区服/非法角色拒绝且不输出明文密码；viewer 只读授权区服、operator 可变更授权区服、admin 唯一切换区服状态；越权 403 `forbidden/forbidden_realm`，未知区服 404 `realm_not_found`；发布/撤销/启停/状态在真实 PostgreSQL 下幂等且失败回滚无残留；审计倒序/limit/区服隔离；真实代理丢弃已提交响应后同 `request_id` 重试返回 `replayed:true` 且仅一行；表锁下客户端超时回滚后可重试一次成功 |
| 客户端入口与 HUD | `RealmEntry` 多区服选择行（>1 时显示）、按区服目录切换 `api_base`/服务器地址/头部/公告提示、登录状态切换区服时重载该区服角色列表并显示空态、公告提示（普通金/紧急红）、单区服隐藏选择行保持旧布局；`CombatStage` 将 `bulletin` 接入 HUD 并在断线清理旧公告/横幅；`CombatHUD` 右上活动常驻条（148×28，`名称 · +50% · MM:SS` 与 WARN 脉冲点，位于“返回角色”左侧）、公告横幅（`公告 · ` / `紧急公告 · `，6 s，最多 3 行省略）、活动开始/结束横幅与 `ui.ready` 音效 | HUD 9 组尺寸×安全区矩阵纳入 `event` 矩形并断言与目标/小地图/返回角色/行囊/决斗/自动/提示/任务/身份/对话/交谈不重叠；`realm_entry_smoke` 保持旧单区服布局；`phase8_smoke.gd` 经真实 UI 走完多区服选择/切换/角色隔离、进入活动区服、Boosted XP、紧急公告推送、活动结束恢复基础 XP、SIGKILL 重启重连基线并采 9 张 960×540 截图 |
| 发布与事故演练 | `tools/phase8/check.py` 五场景：`realms`、`ops`（含表锁/响应丢失/权限矩阵/审计）、`live`（Godot）、`release`（v7 旧库种子→v8 自动迁移→旧账号登录/角色读取→运营操作→重启幂等→`pg_dump` v7/v8→恢复新库并继续服务→拒绝更新 Schema 版本）、`capacity`（两区服并发各 25 会话 2 槽位，共 50 会话共享 DB）；`make phase8-e2e`、`make phase8-check` | 五场景全部通过并输出 `build/phase8/result.json`、各场景摘要、日志、回执与截图；`release` 证明旧账号/角色/检查点/审计保留、v8 备份恢复后可登录/读公告/保留运营会话、schema_migrations 1–8 不重复、版本 9 拒绝启动；`capacity` 验证两区服目录在线合计 50、角色/检查点/票据/所有权按区服隔离、Tick/快照/检查点/RSS 预算与干净 SIGTERM |

## 非目标

- 不引入独立运营后台前端、独立账号/区服/公告微服务、消息队列、Redis、Cron 调度器或二进制协议；运营入口是带 RBAC 的 HTTP API 与离线 CLI。
- 不做跨区服跨服活动、角色迁移/合服、跨服结算或补发、排行榜、赛季、邮件、交易；公告和活动是单区服同服范围，窗口由运营显式启停，不做循环日程/自动续期。
- 不做多语言内容本地化、富文本/HTML/图片公告、公告回执已读、推送订阅或离线通知；公告只有单行短文本（≤60 runes）。
- 不做活动脚本/多效果引擎；首个活动只支持击杀怪物经验加成（`xp_bonus`），不含掉落倍率、任务奖励加成、BOSS 专属阶段、结算奖励或活动商店。
- 不做完整生产发布平台/蓝绿部署/自动回滚；发布演练在一次性 PostgreSQL 16 容器上以 `pg_dump`/`psql` 与真实 Go 进程验证迁移、备份恢复、重启幂等与拒绝新版本，不替代生产 RPO/RTO、PITR、WAL 归档、主备切换与灰度。
- 不将本地回环、软件光栅截图与单机 50 会话结果写成真机/真实 WSS/公网运营容量；真机与运营验收按 [Phase 8 设备与人工验收清单](../reports/PHASE_8_DEVICE_CHECKLIST.md) 在外部环境采集。

## 关键设计

### 多区服目录与心跳

- `main.go` 解析 `-realm-id/-realm-name/-instances/-api-base`，完成监听后推导/校验 `api_base`（仅 `http/https`、无用户信息/路径/查询/片段、≤256），启动时 `registerRealm` upsert 自身目录行（保留既有显式状态），随后每 500 ms 心跳更新 `players_online`（取 hub 实时在线数）与 `heartbeat_at`；`-api-base` 可显式声明公网接入地址。
- `GET /api/v1/realms` 从 `realms` 读取全部行并按 `realm_id` 排序；`realmCatalogJSON` 推导状态：`maintenance` 保持维护，其余若 `now-heartbeat_at > 2500 ms` 显示 `offline`，否则 `open`；当前进程自己的行覆盖 `status`（维护优先，否则 open）与 `players_online`（live hub）；容量字段为 `max_players_per_map=24`、`map_instances`、`capacity_sessions=map_instances*24`、`max_characters_per_account=4`。旧数据库无目录行时回退本地单区服合成目录，兼容旧测试与本地无库模式。
- 显式状态仅由运营 admin API 修改（`realm.status` 审计），进程重启注册不覆盖；心跳失败只记录日志不阻塞 Tick；目录查询失败返回 503。

### 跨区隔离边界

- 全局账号/会话不进区服过滤；角色表 `characters` 主键 `(realm_id, character_id)`、按 `(account_id, realm_id)` 列举与计数、`(realm_id, name_key)` 唯一；`handleEnterCharacter` 按当前区服的 `realmStatus`（数据库有行则以 DB 为准，否则回落启动标志）拒绝维护，再按 `realm_id` 查角色；票据 `world_tickets` 写入并校验 `realm_id/map_id/instance_slot`，`worldEndpoint.join` 只用本实例 `realm_id/map_id/slot` 查询票据。
- 多区服共享同一 PostgreSQL 时，所有权/检查点/掉落/战斗状态/任务/拾取约束仍按 `realm_id` 隔离；Phase 8 不改玩法表结构，新增独立 `realms/ops_*/announcements/realm_events/ops_requests/ops_audit` 表通过外键/显式 `realm_id` 过滤。

### 活动窗口、feed 与公告栏

- `event.schema.json` 与 `content/events/ash_tide.json` 编译为客户端视图（仅显示名/说明/加成/时长摘要字段）与服务端规则视图；`mapLayout.Events` 随 bundle 载入并校验，未知/空规则或非法范围使内容版本变化并进入指纹。运行时只把活动作用于怪物击杀 `rewardKill` 与 `rewardBossKill` 的 `grantXP` 数额，任务奖励/其他经验路径不调用。
- 活动窗口与公告持久化在 `realm_events`/`announcements`；`watchRealmFeed` 每 500 ms 在独立 goroutine 读取本区服活跃公告与活动窗口，发送闭包到每个 endpoint 命令队列（满则跳过，不阻塞世界 Tick）；`applyRealmFeed` 过滤过期/未知/重复记录、限制 3 公告/4 活动、按指纹仅在变化时更新并广播；`pruneFeed` 在 Tick 内本地移除已到期活动并广播；`welcome` 用 `bulletinAt(now)` 给新/重连客户端完整基线。
- 公告/活动费用与限流：活跃公告上限 3 由事务内计数在区服行锁下检查；活动按 `(realm_id,event_id)` 单行 + `revision` 每次启停递增；活动结束时间由数据库时钟写入。

### 运营鉴权、幂等与审计

- `opsadmin` 以 210,000 次 PBKDF2 生成 32 B 哈希+16 B 盐，输出仅 `operator` 元数据；`ops_accounts` 用户名唯一（lower key），`ops_realm_grants` 校验区服存在，admin 不写 grant。`ops_sessions` 存 12 h 会话 token 的 SHA-256。
- Ops HTTP API 使用 `Authorization: Bearer <token>`；`authorize` 依次校验区服 ID 格式、角色等级（viewer<operator<admin）、区服授权（admin 绕过）与区服存在；错误码区分 401 `unauthorized/invalid_credentials`、403 `forbidden/forbidden_realm`、404 `realm_not_found/unknown_event/announcement_not_found`、409 业务冲突、400 校验失败。
- 所有变更走 `applyOpsRequest`：事务开头 `getRealmForOpsTx ... FOR UPDATE` 锁区服行；`INSERT ops_requests ... ON CONFLICT DO NOTHING` 抢请求键（`request_id` 8–64 安全字符，载荷 SHA-256 含 action/realm/参数）；冲突则比对载荷哈希，相同返回已存 JSON 并把 `replayed` 置 true，不同 409 `request_reused`；新请求执行变更并同事务写 `ops_audit` 与结果 JSON，提交成功才返回。业务拒绝（上限/冲突/校验）与 DB 失败均回滚请求键、审计与变更；客户端超时取消使事务回滚。
- 审计动作：`announcement.publish`/`announcement.revoke`/`event.start`/`event.stop`/`realm.status`，含操作者快照、目标 ID、请求 ID、JSON detail；审计/结算查询只读且受区服授权，limit 1–200 默认 50，结算可按 kind 过滤。

### 客户端与 HUD

- `RealmEntry` 新增 `RealmRow`（仅在目录 >1 时显示）与 `RealmNotice`：以 `ButtonGroup` 显示“显示名 · 在线 N/维护中/离线”，点击切换切换 `AccountClient.api_base`、服务器地址与头部，登录后重新拉取目标区服角色清空选择并拉取该区服公告；公告提示普通金/紧急红，单区服保持 Phase 5 原布局。
- `WorldConnection` 在 `welcome` 解析可选 `bulletin`（旧服务端无字段时为空基线），顶层 `bulletin` 推送仅在 ONLINE 且严格 `_parse_bulletin` 后替换并触发 `bulletin_received`；`CombatStage` 在构造/重连后以 `_bulletin_resync` 首帧语义应用基线，在断线清理旧公告/横幅，在线增量推送按未见公告和活动进入/离开生成横幅与 `ui.ready`；`CombatHUD` 维护 `event_views` 本地倒计时，显示第一个活动条（`名称 · +N% · MM:SS`），公告横幅按 3 行折行省略，闪烁点与色板沿用 WARN/GOLD/ASH。

### 验证工具

- Go 单测：`events_test.go`（规则校验/bundle 载入/feed 过滤与过期/奖励仅怪物/BOSS 共享方法/空 bulletin JSON 形状）、`ops_test.go`（角色/区服授权/RBAC 顺序/请求 ID/载荷哈希/Authorization/文本与 kind 校验/API base/错误映射/limit/目录离线与容量）；集成 `phase8_integration_test.go`（真实 PostgreSQL 目录/隔离/跨区票据/维护/公告，运营权限/幂等/上限/审计/结算/回滚锁）。
- 内容测试：`tools/content_pipeline/test_phase8_content.py`（双视图、确定性版本、非法/空目录/未配置省略）。
- `tools/phase8/check.py` 以一次性 PostgreSQL 16 每次新建独立数据库，按场景启真实 Go 区服进程（`ServerProcess`）与 Godot 探针，写 `summary.json/result.json` 和原始日志/回执/截图；`tools/development/phase8-check.sh` 汇总 Phase 0–8 无设备门禁。
