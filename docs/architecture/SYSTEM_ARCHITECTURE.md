# 总体技术架构

初期部署一个 Linux 游戏进程和一套 PostgreSQL。进程内的接入、区服路由和地图实例拥有各自边界。桌面与移动使用同一客户端工程。生产工具在发布前生成经过验证的内容和资源，制品带版本指纹。

```mermaid
flowchart LR
    C["Godot 客户端"] -->|"HTTPS / WSS 指令"| A["Go 接入与会话"]
    A --> R["区服路由"]
    R --> W["地图实例与权威 Tick"]
    W -->|"事务与检查点"| P["PostgreSQL"]
    W -->|"快照 / 领域事件"| A
    A -->|"状态 / 事件"| C
    O["运营入口（后续）"] -->|"权限校验与审计"| A
    S["内容源 / Blender 源"] --> B["校验与发布"]
    B -->|"公开配置和运行时资产"| C
    B -->|"权威配置"| W
```

| 所有者 | 职责与接口 |
| --- | --- |
| 客户端输入与 UI | 采集移动向量、技能和交互意图。将本地输入与服务端状态映射至 HUD 与表现 |
| 客户端世界与表现 | 维护只读镜像、预测和插值、地图资源生命周期。按事件驱动动画、音频、VFX 与 HUD |
| Go 接入与会话 | TLS 边界、账号身份、区服与角色归属、连接代次、协议校验、限流、日志 |
| 世界 / 地图实例 | 单写入者按固定 Tick 处理对应地图命令、空间查询、规则、怪物 AI、活动及兴趣管理 |
| 持久化 | 角色、背包、装备、进度、幂等记录、审核历史、迁移与恢复 |
| 运营 | 区服目录、公告、活动与内容发布。后续提供经授权和记录审计的入口，业务修改走既有应用接口 |

世界规则接收显式输入和内容数据，输出状态及领域事件。移动、命中、伤害、拾取和经验由服务端确认。客户端的预测只影响本地过渡。客户端预览碰撞与服务端移动查询使用同一份离线逻辑边界来源。第一版采用以 XZ 为主的简单碰撞和可行走区域，场景坡面与复杂高度差在明确需求出现后扩展。

攻击流程为指令入队 → Tick 验证归属、距离、冷却与状态 → 权威计算 → 状态和战斗事件分发 → 本地动画、拖尾、数字和声音。重要奖励在事务提交后公开确认。表现系统使用实体与事件 ID 关联动画，资源缺失时允许降级反馈。

Phase 3 已落地正式战斗切片的实例内归属：`combat.go`/`navigation.go` 作为 `instance` 持有的规则模块，在同一 20 Hz Tick 与玩家移动后结算挥击、目标锁定、怪物状态机与受击；客户端舞台只读快照并播放表现。角色生命/倒地倒计时/锁定目标与地图怪物状态随位置检查点写入 PostgreSQL Schema v2，服务进程重启时在启动 Tick 循环前恢复并在无玩家时暂停战斗。规则细节见[战斗切片计划](../production/PHASE_3_PLAN.md)与[联网协议](NETWORK_ARCHITECTURE.md)。

Phase 4 在同一实例内增加 `growth.go` 成长规则模块：`combat.go` 在挥击起手读取权威攻击力、击杀时回调发放经验/升级/内容加权掉落，事件复用同一有序流；每名玩家持有等级/经验/行囊实例/已穿戴/首次掉落/有界领取记录，地图持有地面掉落与归属计时。拾取由实例串行预留并在单个 PostgreSQL 事务内提交角色进度、地面掉落与 `pickup_claims` 唯一领取记录（Schema v3），提交成功后才广播确认，失败回滚内存并恢复掉落；空世界暂停归属倒计时与战斗推进。规则细节见[成长切片计划](../production/PHASE_4_PLAN.md)与[成长评审](../reports/PHASE_4_GROWTH.md)。

## 一致性与恢复

- Phase 1 已实现 PostgreSQL 角色位置检查点；Phase 3 Schema v2 将玩家战斗快照（血量/存活/复活倒计时/锁定目标）与地图怪物状态并入同一受所有权保护的事务、幂等记录与修订号；Phase 4 Schema v3 再将玩家成长进度、地图地面掉落与 `pickup_claims` 并入同一事务。相同操作及参数重试返回原修订号，同键不同参数（含战斗与进度状态）与过期修订被拒绝。每个角色同一时刻最多有一个待写检查点，写入队列和地图 Tick 分离，故障重试复用原操作 ID；战斗/成长/掉落脏版本随检查点结果推进。
- 当前区服地图使用 PostgreSQL 会话级互斥锁确保单个运行进程。每次取得所有权后递增数据库中的所有权代次，创建角色和保存检查点的事务校验代次。数据库锁连接失效时停止世界服务。生产级跨进程故障切换、认证和监控留待后续验证。
- 地图实例是活动实体的唯一写入者。网络与数据库回调通过有界队列进入实例，归并到下一次可用 Tick。实例运行期间持有角色写入权限，数据库用角色版本或代次拒绝过期写入。Phase 1 验证进程内排他会话与持久化写入序列，区服拆分时再引入跨进程租约。
- 移动位置按周期和下线时写检查点。装备、经验、拾取与奖励使用同一数据库事务更新经济状态和幂等记录。操作键作用域绑定区服、角色和命令类型，记录请求摘要及结果。重复同内容返回已提交结果，复用键但输入不同则拒绝。Phase 4 以 `request_id` 作为拾取操作键，领取记录与 `pickup_claims` 保存 `drop_id`/`item_id` 与提交修订号；行囊实例 ID 等于来源掉落 ID，初始武器固定为 `starter`。
- 影响同一地面掉落的拾取由实例串行预留（同一时刻至多一个在途检查点），数据库以 `pickup_claims` 的请求键主键与掉落唯一约束作为最后一道保护。提交前保持待处理且不发确认事件，事务失败回滚内存并恢复掉落，提交结果未知时重试同一请求键返回原确认。经济事务提交后才触发成功表现。进程重启恢复角色进度、领取记录、地面掉落与检查点；怪物与实体 ID 随实例重建，奖励审计保留可追溯的掉落标识。领取记录有界 16 条，地面掉落与行囊当前以 JSONB 保存，多实例或交易场景再拆表。
- PostgreSQL SQL 迁移随版本编号。发布前在同版本恢复库跑迁移与兼容检查。生产采用基准备份与 WAL 归档，定期恢复演练，角色与物品抽样核对，凭 RPO/RTO 实测决定备份间隔。破坏性变更走扩展 → 回填 → 切换 → 观察 → 收缩。初始运营目标 RPO ≤ 5 分钟、RTO ≤ 60 分钟，需在上线环境演练。
- 管理入口使用最小权限及操作审计。会话票据、凭证和个人标识按用途最少化。日志保留请求、区服、实例、Tick 与内容版本关联，指标包含阶段耗时、队列水位、慢客户端、持久化冲突及恢复结果。

[联网协议与状态同步](NETWORK_ARCHITECTURE.md) · [区服与跨服](REALM_ARCHITECTURE.md) · [技术决策](../decisions/README.md)

Phase 5 在同服在线方向落地账号与多槽位边界：`accounts.go`/`accounts_postgres.go` 提供注册/登录/会话/角色/区服目录和 30 s 世界票据 HTTP API，`realm.go` 的单进程 `realmHub` 管理 1–8 个地图槽位并按 24 人/图顺序填充，`main.go` 为每槽位打开独立 PostgreSQL 存储与咨询锁；`migrations/004_accounts.sql` 将 Schema 升至 v4，新增账号/会话/票据表并把 `instance_slot` 纳入所有权、战斗与掉落主键。世界协议升至 2：票据 `hello`、角色名、本人完整成长/他人公开摘要与基线后稀疏玩家战斗增量（合并快照时保留未送达事件和玩家更新）。Godot 新增 `RealmEntry` 账号/角色入口、`AccountClient` 与钱包式票据刷新/自动重连；角色名进入 HUD 与世界视图。`make realm-check` 以真实 PostgreSQL、Go 进程、Godot 客户端与 64 会话（3 槽位）验证 API、重连恢复、容量、带宽和视觉。详细边界见[Phase 5 计划](../production/PHASE_5_PLAN.md)、[ADR-008](../decisions/README.md)与[评审](../reports/PHASE_5_ONLINE.md)。

Phase 6 在任务和自动化方向继续沿用同一单进程与规则模块边界：`quest.go` 作为实例级任务系统校验 NPC/任务内容、按任务发布顺序处理服务端 `interact`、登记击杀进度、复命经共享 `growth.grantXP` 发放奖励并生成 `talk` 事件；`automation.go` 持有在线玩家的自动寻敌/施放/拾取状态机与轻量导航（0.5 m 网格 A*、直线可达采样、卡位侧移），只在 20 Hz Tick 内输出攻击/战技/移动意图并调用既有权威规则，不持久化自动状态、不做离线战斗或离线收益。`combat.go` 增加冷却型扇形战技起手/落点与 `skill_swing` 事件、`skill`/`skill_cd`/`auto`/`quest` 快照字段与安全区/冷却/施放拒绝；`migrations/005_quests.sql` 将 Schema 升至 v5，把 `quest_state` 并入角色与检查点幂等事务列并在启动/票据恢复时校验，`migrations/006_pickup_claims_slot.sql` 升至 v6，为多槽位 `pickup_claims` 补入 `instance_slot` 主键与掉落唯一约束。自动拾取继续使用既有原子 `pickup` 流程，重复确认显式带 `duplicate` 原因；协议 2 仅增加可选动作/事件/快照字段与严格客户端校验。`worldload -pattern auto` 与 `tools/phase6/check.py` 提供真实 PostgreSQL 16 + Go + Godot 的任务闭环、异常重启与 64 会话密集自动战斗证据；详细边界见[Phase 6 计划](../production/PHASE_6_PLAN.md)、[ADR-009](../decisions/README.md)与[评审](../reports/PHASE_6_AUTOMATION.md)。

Phase 7 在地图与对抗方向扩展同一单进程边界：第二张正式地图 `map.crown_sanctum` 由内容编译器经同一套布局/资产/战斗/成长校验生成客户端公开与服务端规则视图，`portal.schema.json` 校验双向传送门的源安全区可行走位置与目标安全区出生点；`realmHub` 增加跨地图 endpoint 路由、传送槽位预占/完成/释放与地图围栏，`portal.go` 校验 `action:"portal"` 并在 `postgres.go` 的同一检查点事务中提交 `characters.map_id`/目标位置/清空源图战斗/`position_checkpoints.map_id`/`settlement_audit(kind="transfer")`，提交后通知并关闭源连接，客户端经账号票据重新进入目标地图。`duel.go` 作为实例模块管理邀请/活跃决斗/断线清理/安全区免伤与结算审计；`combat.go` 增加 BOSS 贡献表、半血狂怒倍率、`enrage` 事件与决斗攻击/技能瞄准与快照 `duel` 字段，`growth.go` 的 `rewardBossKill` 给合作半径内存活贡献者发放 300 经验并生成无归属单件史诗掉落与 `boss_kill` 审计；`migrations/007_maps_audit.sql` 将 Schema 升至 v7，新增 `position_checkpoints.map_id` 与 `settlement_audit`，审计与检查点/掉落/拾取在同一受所有权/修订/幂等保护事务落库。客户端 `CombatStage` 按地图 slug 加载独立样式/小地图并在切图时重建，`CombatHud`/`CombatUi`/`Bag` 增加传送门/决斗/狂怒/史诗品质交互与图标，`WorldConnection` 处理 `transfer` 通知与关闭竞态重取票；`tools/phase7/check.py` 与 `phase7probe` 提供真实 PostgreSQL/Go/Godot 双场景证据。协议仍为 2 的加法字段。详细边界见[Phase 7 计划](../production/PHASE_7_PLAN.md)、[ADR-010](../decisions/README.md)与[评审](../reports/PHASE_7_MAPS_CONFLICT.md)。


Phase 8 在区服与运营方向沿用同一单进程/单库边界：`events.go` 定义活动规则与 feed 视图（`welcome.bulletin`/顶层 `bulletin`）、`ops.go`/`ops_postgres.go` 提供多区服目录心跳与离线推导、RBAC/授权会话、公告与活动窗口、幂等请求与审计；`migrations/008_realms_ops.sql` 将 Schema 升至 v8（`realms/ops_accounts/ops_realm_grants/ops_sessions/announcements/realm_events/ops_requests/ops_audit`）；`main.go` 启动注册区服并每 500 ms 心跳，`realmHub.watchRealmFeed` 每 500 ms 异步读取 DB 公告/活动窗口写入槽位命令队列；`cmd/opsadmin` 离线建号，`-api-base` 可显式声明公网接入地址。活动定义经 `event.schema.json` 与 `build_maps.py --events` 编译双视图并进入内容指纹，运行时仅对怪物击杀经验应用 `xp_bonus`。客户端 `RealmEntry` 增加多区服选择行与公告提示，`CombatHUD` 增加活动常驻条与 3 行公告横幅，`WorldConnection` 严格解析并推送 `bulletin`。`tools/phase8/check.py` 的 `realms/ops/live/release/capacity` 以真实 PostgreSQL 16、Go 进程、运营 API/CLI 与 Godot 验证隔离、权限、幂等重试、公告活动、v7→v8 迁移备份恢复与双区服 50 会话容量。详细边界见[Phase 8 计划](../production/PHASE_8_PLAN.md)、[ADR-011](../decisions/README.md)与[评审](../reports/PHASE_8_REALMS_OPS.md)。

Phase 9 前的地图、导航与传送系统继续沿用同一单进程与规则模块边界：`content/atlas/atlas.json`（Schema `atlas.schema.json`）由 `generate_atlas_content.py` 派生并经 `build_maps.py --atlas` 校验编译客户端公开/服务端规则双视图；`apps/server/nav.go` 作为实例内的在线导航状态机（0.5 m 网格 A*、视线平滑、跨图传送门等级门 BFS、自动进传送门、卡位重寻、到达/取消/手动/不可达清理，不持久化），`apps/server/travel.go` 统一校验并执行地图直达/回城/随机三种配置驱动传送（战斗锁定、共享冷却、禁传区、等级门、传送石优先、随机落点安全）；每名玩家初始配发回城石×5、随机传送石×5，可直接使用且不依赖传送门；地图直达按 `target_map` 落到目标安全出生点，跨图复用既有槽位预占与检查点事务，同图写 `settlement_audit(kind="travel")`，跨图写 `transfer` 审计并附 `mode`；城镇绑定/冷却/一次性补给/初始发放标记存 `characters.progress_state` JSONB（Schema v9 无迁移）。协议 2 加法增加 `navigate/nav_cancel/travel` 动作、`nav_path` 顶层消息、`nav/travel_cd/town_bind` 快照与 `navigate/travel` 事件。客户端 `map/map_data.gd`、`map_markers.gd` 与 `combat/map_panel.gd` 通过同一数据源驱动 16 m 小地图与 936×516 三层大地图，`CombatStage`/`WorldConnection` 接入到达/拒绝反馈与 transfer 元数据回退；`tools/travel/check.py` 以真实 PostgreSQL 16 + Go 18 图区服 + 双渲染 Godot 验证完整流程、持久化、审计与低档。详细边界见[地图设计](../design/features/travel/design.md)、[ADR-019](../decisions/README.md) 与[评审](../reports/MAP_TRAVEL_SYSTEM.md)。
