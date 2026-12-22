# 区服与跨服边界

区服目录记录开放状态、维护状态、内容版本、接入地址与角色归属。接入用认证账号和区服目录签发绑定到角色、目标区服、短期有效期和连接代次的世界票据。世界实例按 `realm_id` 与 `instance_id` 路由。初期使用单进程单测试区服，区服数可通过配置扩展。每个实例绑定一份已发布内容版本。

| 标识 | 作用域与编码 |
| --- | --- |
| AccountID | 全局不透明 UUID，账号系统签发 |
| RealmID | 全局稳定 ID，区服目录分配。显示名允许更改 |
| CharacterID | 全局 UUID，归属单个 RealmID。角色读取与写入使用区服和角色组成的业务键 |
| MapID | 内容标识，形如 `map.<slug>`。指向模板 |
| InstanceID | 进程内不透明实例 ID，指向某次地图实例运行。实例重建后更换 |
| EntityID | 匿名测试实体在实例内单调分配；账号角色使用 CharacterID，怪物/掉落实例随实例生成 |
| ContentID | 分类前缀与稳定 slug 构成。内容修订沿用 ID，删除后留迁移记录 |

持久层显式带区服条件。角色及依附数据通过组合外键维护归属，在线命令也通过认证会话验证区服、角色和实例。账号及目录可读多个所属区服，世界运行时只访问自己的区服。相同部署制品和内容版本可服务多个区服。第一个生产部署拆分条件是容量、故障域或运营隔离出现测量依据。

## 跨服演进

普通区服保留账号、角色、库存及经济真值。后续跨服协调方根据活动规则生成独立实例，为角色发行只包含允许数据的活动票据。跨服实例持有临时角色快照并处理战斗，在入场、活动中、离场和窗口超时分别记录状态。原区服负责进出状态转换与权限回收，重连根据活动生命周期恢复实例或者返回安全区域。

结算记录携带活动实例、参与角色、奖励类型、规则版本和幂等结算 ID，重复交付由归属区服去重后落库，完成后返回可审计回执。协调方保留交付状态、失败重试与补发记录。Phase 7–8 收集实际场景和运维需求，Phase 9 根据量级决定协调能力的部署边界。

## Phase 5 已实现：账号、角色、票据与地图槽位

- **账号与角色归属**：`accounts`（大小写不敏感唯一用户名、PBKDF2-HMAC-SHA256 密码摘要与盐）、`account_sessions`（30 天 SHA-256 会话）、`characters`（UUID、归属账号/区服/地图、区服唯一 `name_key`、每账号最多 4 个）。角色位置、战斗、成长/行囊/装备与领取状态归属角色，跨区服/槽位共享同一角色行；战斗怪物与地面掉落按 `(realm,map,instance_slot)` 隔离。
- **区服目录与入口**：`GET /api/v1/realms` 返回 `id/display_name/status/map_id/content_version/players_online/max_players_per_map/map_instances/capacity_sessions`；`open` 区服可生成世界票据，`maintenance` 拒绝进入（`realm_closed`）。世界票据 30 s 有效、数据库只存哈希，绑定区服/地图/槽位/账号/角色；客户端可在有效期内复用重连，过期或服务重启后通过 `enter` 重新签发。
- **同服多槽位**：单进程 `realmHub` 托管 1–8 个地图实例槽位（默认 3），每槽位 24 人上限，容量即 `槽位数 × 24`（3 槽 72，覆盖 64 会话试验）。槽位 0 优先填满，满 24 后分配槽位 1/2；角色在线时固定槽位，断线后在预留窗口内保留原槽位，票据未消费/过期后回收容量。各槽位独立 PostgreSQL 存储、咨询锁、所有权代次、20 Hz Tick、检查点队列与指标，`/metrics` 合并展示并附 `instances[]`。
- **单角色单连接**：世界连接以 `account:<characterID>` 绑定角色；第二活跃连接返回 `session_active`，重连代次递增并在快照/票据模式下恢复位置与成长；同一槽位内存会话优先于冷加载，跨进程重启后从 PostgreSQL 加载角色最近提交的检查点。
- **身份安全边界**：当前为本地回环技术验证，密码派生与统一错误用于降低枚举差异；尚未实现 WSS 强制、找回密码、设备绑定、封禁审计或多区服目录同步。区服目录和票据已是后续真实部署/跨服方案的接口边界。

## Phase 6 补充：任务存档与槽位领取（2026-12-21）

- 任务与 NPC 规则按地图内容编译并由各槽位实例内存服务：接受/进度/完成/回顾只在当前连接内推进；角色 `quest_state` 与成长/战斗/位置同事务写入 PostgreSQL Schema v5，跨槽位共享角色行但不跨槽迁移在线角色，重启/重连从最近提交检查点恢复任务、成长与行囊。
- 自动战斗只属于当前在线连接内存状态，不随角色存档、不跨槽位或重启续战；槽位内自动拾取沿用原子 `pickup` 事务，Schema v6 将 `instance_slot` 纳入 `pickup_claims` 主键与掉落唯一约束，使各槽位各自从 `drop.1` 开始的掉落序号互不冲突，同时保持同槽重复领取拒绝。

## Phase 7 补充：地图迁移、地图检查点与结算审计（2026-12-21）

- 单进程 `realmHub` 继续索引扁平地图 endpoint，新增按目标地图的槽位预占/释放/完成：传送时先在目标图占用槽位，随后源图检查点事务把 `characters.map_id`、目标位置、清空源图 `combat_state`、`position_checkpoints.map_id` 与 `settlement_audit(kind="transfer")` 原子提交，并同时保存目标图/槽位所有权；提交成功才通知并关闭源连接，客户端重新经账号 `/enter` 取票按新 `map_id` 进入。数据库地图围栏阻止源图在迁移后继续保存，提交前中断则保留源图状态并释放预占。
- Schema v7 新增 `settlement_audit` 记录转图、BOSS 击杀（贡献、掉落/物品）与决斗（死亡/认输、胜败者）结果，随检查点事务与角色/地图/掉落/领取幂等落库；`tools/phase7/check.py` 以真实 PostgreSQL 16 验证行锁阻塞检查点后 SIGKILL 保持源图且无审计、迁移后重启恢复目标图、双向回程与审计行；`phase7probe` 验证双人决斗与 BOSS 竞夺审计落库。Phase 7 仅做安全区传送与单区服多地图，不引入跨区服/跨图现场保留。


## Phase 8 补充：多区服目录、活动公告与运营审计（2026-12-21）

- **目录与心跳**：Schema v8 `realms` 保存 `realm_id/display_name/status/api_base/map_id/content_version/map_instances/max_players_per_map/players_online/heartbeat_at/updated_at`。进程启动时注册自身（不覆盖既有显式状态），每 500 ms 更新在线人数与心跳；目录读取全部行按 ID 排序，2500 ms 无心跳推导 `offline`，`maintenance` 优先且重启保持并阻止角色进入（`realm_closed`）。`-api-base` 必须是无路径/查询/片段的 http(s) 基址；无目录行的旧库回退本地单区服合成目录。当前为单数据库共享目录，无服务发现/多数据库联邦。
- **隔离边界**：账号/会话全局，角色列表/创建上限/进入/存档/票据/世界握手与所有玩法状态仍绑定 `realm_id`；同账号可在不同区服各建角色。A 区服票据与伪造票据在 B 区服世界 WebSocket 被 `ticket_invalid` 拒绝。
- **活动与公告**：`event.schema.json`/`content/events` 编译活动显示摘要与服务端规则；窗口存 `realm_events`（运营启停、revision、起止时间），首个效果 `xp_bonus` 仅作用于怪物击杀经验（含 BOSS 贡献者），多活动相加封顶 200%。`announcements` 存单行 1–60 字符公告（normal/urgent、TTL 30–86400 s、活跃上限 3、撤销保留）；公开只读接口列出活跃公告。`realmHub.watchRealmFeed` 异步轮询 DB 并在指纹变化时把 `bulletin` 推送给在线连接，`welcome.bulletin` 提供进入/重连基线，不占战斗快照带宽。
- **运营权限与审计**：`ops_accounts/ops_realm_grants/ops_sessions` 提供离线 CLI 建号、PBKDF2 210,000 次口令、viewer/operator/admin 等级与按区服授权（admin 全局），运营 API 覆盖目录/状态/审计/结算/公告/活动/区服状态。变更+`ops_audit`+`ops_requests` 幂等键在区服行锁同一事务提交，`request_id` 同载荷重放返回 `replayed:true`，异载荷 409；`cmd/opsadmin` 与 `/api/v1/ops/...` 是唯一写入口，玩家会话不能访问。
- **验证与边界**：`phase8` 的 `realms/ops/live/release/capacity` 覆盖目录离线 2.47 s、跨区拒绝、响应丢失重试、表锁超时回滚、公告/活动真实 HUD 与重连基线、v7→v8 迁移/备份恢复/拒绝新版本、双区服 50 会话并发。未实现运营 Web 后台、跨服活动/合服、自动循环排期、公告归档清理或生产级主备/灰度，按 [Phase 8 设备与人工验收清单](../reports/PHASE_8_DEVICE_CHECKLIST.md) 验收。
