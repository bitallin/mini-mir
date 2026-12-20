# Phase 5 同服在线计划

2026-12-20 · 目标：在不引入独立账号/匹配服务或消息中间件的前提下，把 Phase 3/4 的匿名单图联机切片推进为**可注册、可归属、可重连、可恢复、可压测的同服在线世界**。路线图 Phase 5 行见 [ROADMAP](../ROADMAP.md)，架构选择见 [ADR-008](../decisions/README.md)。

## 范围与验收

| 能力 | 交付 | 验收门槛 |
| --- | --- | --- |
| 账号与角色归属 | 用户名/密码注册与登录、会话撤销、UUID 账号与角色、每区服唯一角色名、每账号最多 4 个角色 | 账号/角色 API 正常与错误路径；跨账号 404；重复名/上限/无效输入拒绝；密码错误与未知账号统一错误且耗时接近 |
| 世界票据与重连 | 30 s 可复用不透明票据（服务端仅存 SHA-256）、绑定区服/地图/槽位/账号/角色；单角色同时只允许一个在线连接；过期或服务重启后由 API 重签并恢复 | 同票重连、代次递增、第二在线连接 `session_active`、过期 `ticket_invalid`、退出后恢复；客户端进程重启后重新登录并恢复同一角色与已提交位置/成长 |
| 多实例同服 | 单 Go 进程内按地图槽位（`-instances 1..8`）托管多个独立权威实例；槽位 0 优先填满，达 24 人后开启下一槽位；角色绑定在已在线/已分配槽位，断线窗口内预留容量 | 24 玩家/地图限制与 64 会话（3 槽位 24/24/16）容量试验；跨槽位存档一致、各自检查点与指标合并 |
| 兴趣管理与带宽 | 8 m 固定网格兴趣裁剪保持；协议 2 下本人完整成长、其他玩家仅公开 `{level,item}`；基线全量、后续 `combat.players` 为稀疏增量（新可见/变更项），快照合并保留未送达事件与玩家变更 | 正常兴趣范围下行 p95 ≤ 20 KiB/s/客户端；客户端拒绝畸形/缺失新可见玩家/成长移除；合并不丢事件或战斗更新 |
| 持久化 | Schema v4：`accounts`/`account_sessions`/`world_tickets`、`characters.account_id/name/name_key/created_at`，所有权/战斗/掉落表按 `(realm,map,instance_slot)` 分区；角色进度/战斗/位置随检查点事务保存 | 迁移/重启/所有权丢失测试；角色位置、等级、攻击、行囊与装备经票据重新加载；旧续接令牌路径保持兼容 |
| 正常入口与呈现 | Godot `RealmEntry` 暗黑魔幻入口：区服目录、登录/注册、角色列表/创建/选择/进入/退出、返回角色选择；HUD 显示角色名和“返回角色”；在线世界票据刷新与自动重连 | 正常 UI 驱动注册→创建→进入→互见→移动→重启自动续接；Xvfb 960×540 固定截图；客户端离线/无效地址/错误映射烟测 |
| 压力与恢复 | `worldload` 支持账号/票据、槽位、路线/安全区环线移动与错峰；`tools/realm/check.py` 编排一次性 PostgreSQL 16、真实 Go 进程、Godot 客户端与 64 会话负载 | 64 会话全部接受、无拒绝、每图 ≤24、Tick p95 ≤25 ms/p99 ≤45 ms、下行 p95 ≤20 KiB/s、检查点 0 失败/重试、干净 SIGTERM；SIGKILL 服务重启后双客户端自动恢复 |

## 非目标

- 不改玩法和数值（保留 Phase 3/4 战斗、成长、掉落与装备规则）；不新增技能、任务、交易、邮件或跨服。
- 不做多进程区服调度、独立认证服务、OAuth、设备绑定、验证码、找回密码、封禁审计后台或真实 TLS 证书运营；票据与连接安全边界按本地回环技术验证记录。
- 不引入二进制协议、独立事件通道或客户端位置预测回滚；快照保持 WebSocket JSON 文本帧与 10 Hz 节奏。
- 不把桌面软件渲染、回环压测和安全区环线负载写成真机帧时、真实移动网络或人工美术/体验签收。

## 关键设计

### 账号、会话与角色

- `POST /api/v1/accounts` 注册（用户名 3–24 位字母/数字/下划线，大小写不敏感唯一；密码 8–128 位，PBKDF2-HMAC-SHA256 210,000 次、每账号 16 字节盐、32 字节摘要）；未知账号登录与密码错误都返回 `401 invalid_credentials`，未知账号也执行等量派生以降低枚举差异。
- `POST /api/v1/auth/login` 生成新的 30 天随机会话（64 位十六进制，数据库存 SHA-256）；`POST /api/v1/auth/logout` 撤销当前会话；API 要求 `Authorization: Bearer <session>`。
- `GET /api/v1/realms` 返回区服 ID/显示名/状态（`open`/`maintenance`）/地图/内容版本/在线人数/单图上限/实例数/总容量。
- `GET/POST /api/v1/characters` 列出或创建角色（名称 2–16 个 Unicode 文字/数字/下划线/连字符，每区服唯一，按账号最多 4 个）；角色 UUID 归属账号/区服/地图，等级从 `progress_state` 读取。
- `POST /api/v1/characters/{id}/enter` 校验归属、区服开放、角色位置边界与区服容量，分配地图槽位并签发 30 s 世界票据，返回 `ticket`、`expires_at`、`expires_in_s`、`realm_id`、`map_id`、`instance_slot`、`ws_path:/world?slot=N` 与角色摘要。

### 地图槽位与票据

- `realmHub` 在单进程中持有各槽位 `worldEndpoint`、在线数与票据预留；槽位从 0 起按顺序填充，已在线角色固定在原槽位，断线/票据未消费期间保留短时预留，过期后清理。容量按世界实例 `maxWorldSessions=24` 计算，3 个槽位即 72 会话容量，满足 64 会话试验。
- 每个槽位独立 PostgreSQL 存储（`instance_slot` 纳入 `world_ownership`/`world_combat_state`/`world_drop_state` 主键与检查点表查询）、独立咨询锁、独立 20 Hz Tick、检查点队列与 `/metrics`；顶层 `/metrics` 合并 Tick 分位数、检查点延迟与实例明细，并附 `instances[]`。
- 票据是短期可复用承载令牌而非一次性：同一票据在有效期内可重连并按连接代次恢复；世界实例用角色键 `account:<characterID>` 保证同一角色只有一条活跃连接，第二连接得到 `session_active`；客户端重连需要时调用 API 取得新票据，过期票据得到 `ticket_invalid`。服务端仅保存票据 SHA-256，不保存明文。
- 客户端 `WorldConnection` 新增 `WAITING_TICKET` 状态与 `ticket_required` 信号；`OnlineWorld` 通过 `AccountClient.enter_character` 异步取票并注入 `provide_ticket`。重连沿用未过期票据，过期/拒绝后重新取票；`ticket_invalid` 触发重试而非终止。遗留 `creation_token`/`resume_token` 匿名协议继续保留用于旧地图与回归。

### 协议 2、兴趣与增量快照

- `protocolVersion=2`；`hello` 接受互斥的 `ticket` 或 legacy `creation_token`/`resume_token`。`welcome` 增加可选 `character_name`、`instance_slot`，票据模式 `resume_token` 为空；`position` 增加可选 `name`。
- 兴趣裁剪沿用地图内容 `interest_radius_m`（8 m）固定网格（格宽=半径，查 3×3 邻格并按欧氏距离筛选）；玩家位置每快照列出可见集合。
- 快照 `combat.players`：本人 `growth` 为完整 `{level,xp,xp_next,attack,equipped,bag}`，其他玩家只下发公开摘要 `{level,item}`；`welcome.baseline` 与首次看到某玩家时发完整玩家战斗状态，后续只发新建/变更项。服务端为每个连接维护 `combatView` 指纹；覆盖尚未发送的快照时把旧快照的玩家增量与事件合并进新快照（新值优先，已离开视野的不再合并），保持“合并省流不丢确认/反馈/战斗更新”。客户端按可见位置合并/移除缓存状态，要求新可见玩家必须有状态条目。
- 世界负载 `worldload` 新增 `-accounts/-instances/-map/-pattern rotate|route|loop/-stagger`：账号模式通过 HTTP 注册/创建角色/取票；`loop` 使用编译导航安全区与阻挡体求最大无碰撞矩形环线（含出生点连接段），24 个会话沿环线均匀错峰移动，避免无战斗客户端被野外怪物阻挡导致全图堆叠；先以空移动保持连接，待全部账号接入后统一开始移动计时。
- 单连接消息上限 1 KiB、输入 40 条/秒、读超时 5 s（客户端 100 ms 心跳式移动保持），命令/检查点队列保持有界。

### 客户端入口与身份呈现

- `RealmEntry`（`bootstrap/realm_entry.tscn`）为深色暗黑魔幻卡片入口：静态矢量夜色背景/月环/叶徽水印，卡片含区服状态、服务器地址、账号/密码、进入/创建账号、角色列表（ButtonGroup 选择）、新角色名/创建、进入世界、退出账号、状态消息与页脚。支持 `--server-url`，布局适配桌面与移动安全区，失败消息用统一中文映射；进入世界传递 `account_join`，返回角色选择经 `RealmEntry.pending_return` 保留会话与账号。
- 战斗舞台显示角色名（HUD 身份区与远端名牌/视图），不再显示匿名“守夜人/同行者 + ID”；账号模式“更换线路”按钮显示“返回角色”。`AccountClient` 负责 HTTP 请求、Bearer 会话、结构化错误与 `http→ws`/`https→wss` 地址转换，客户端 URL 校验拒绝非 http(s)、userinfo、非法端口与空格。

### 数据与恢复边界

- Schema v4 新增 `accounts`、`account_sessions`、`world_tickets`；`characters` 的 `resume_token_hash` 改为可空并新增 `account_id`、`name`、`name_key`、`created_at` 以及 `(realm_id, name_key)` 唯一部分索引；`world_ownership`/`world_combat_state`/`world_drop_state` 加入 `instance_slot`（默认 0）并重建主键。
- 角色位置、战斗、成长/行囊/装备、地面掉落与领取记录仍走原有检查点事务、修订号与所有权围栏；角色归属行跨槽位共享，但战斗/怪物/掉落状态按槽位隔离。进程 SIGKILL 后新实例重新取锁并从 PostgreSQL 加载角色最近提交的位置与进度；客户端用新票据恢复同一角色。
- 票据过期或槽位变更不会自动迁移在线角色；若角色在旧槽位仍有预留且在位则返回原槽位，否则由 hub 重新分配可用槽位。数据库不可用仍按既有所有权失效路径退出，不在本阶段加入自动拉起。

## 里程碑

| 里程碑 | 内容 | 状态 |
| --- | --- | --- |
| M1 账号与角色 API | 迁移 v4、账号/会话/角色/票据存储与 HTTP API、错误路径与测试 | 完成 |
| M2 世界票据与槽位 | 多槽位 `realmHub`、票据加入世界、连接围栏、spawn/恢复/重连、合并指标 | 完成 |
| M3 协议与带宽 | 协议 2、角色名、成长公开摘要、稀疏增量快照与合并、客户端严格校验 | 完成 |
| M4 客户端入口与重连 | `AccountClient`、`RealmEntry`、`OnlineWorld` 票据刷新、角色名 HUD、返回角色、视觉与离线烟测 | 完成 |
| M5 压力与恢复验证 | `worldload` 账号/槽位/路线/环线、`tools/realm/check.py`（API、双人端到端、64 会话负载、视觉）、PostgreSQL 集成测试、门禁与报告 | 完成；外部真机/真实网络/人工签收待办 |

## 风险与后续

- 回环 64 会话为单进程 3 槽位、10 Hz 输入与环线移动；真实移动网络、TLS/WSS、跨机数据库、长时间热衰减、更多地图/动态实体密度仍需设备与预发环境实测。
- 票据为可复用短期承载令牌；若暴露到不可信网络需要强制 WSS、缩短有效期、旋转密钥与速率限制/审计。身份系统尚无设备绑定、找回密码、封禁与多区服目录运维。
- 当前地图槽位与数据库所有权绑单进程，进程级高可用依赖外部拉起；跨槽位传送、队伍/聊天、交易与跨服等待 Phase 6/7/8。
- `RealmEntry` 桌面已由 Xvfb 960×540 截图验证，移动端小屏/刘海/软键盘与 Android 真机入口仍需设备复核。
