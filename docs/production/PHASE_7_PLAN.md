# Phase 7 地图扩展与对抗计划

2026-12-21 · 目标：在既有 Go 权威世界、PostgreSQL 检查点、协议 2 与 `RealmEntry → OnlineWorld` 正常入口上，交付**第二张正式地图 `map.crown_sanctum`、双向数据驱动传送门、可合作/竞夺的烬冠领主 BOSS，以及可审计的主动决斗 PK 切片**。路线图 Phase 7 行见 [ROADMAP](../ROADMAP.md)，架构选择与取舍见 [ADR-010](../decisions/README.md)。

## 范围与验收

| 能力 | 交付 | 验收门槛 |
| --- | --- | --- |
| 新地图与内容 | `map.crown_sanctum`（72 × 56 m，营地安全区 → 前哨通道 → 守夜空地 → 回廊/圣所竞技场），独立 `content/combat/crown_sanctum.json` 与 `content/growth/crown_sanctum.json`、`content/monsters/crown_lord.json`、`content/items/crown_moonspine.json`；`map_scene.py` 由同一布局与 `production/art/maps/crown_sanctum.json` 生成 GLB；`minimap.py` 生成同源小地图与样式 | Schema/ID/资产 GLB 哈希/可行走区与阻挡/路线/安全区/怪物出生点可行走与间距/成长与战斗怪物一致/引用校验与负例；内容指纹与两份视图确定性；`content-test` 通过；Ashroad 原有 14 只遭遇与空置祭坛保持不变 |
| 传送门与地图迁移 | `shared/schemas/portal.schema.json` 与 `content/portals/*`：`portal.ashroad_sanctum`（Lv≥2，`[-39,25.5]`）↔ `portal.sanctum_ashroad`（`[-21.5,-4.8]`）；`action:"portal"` 校验存活/范围/等级/施法/决斗/拾取/目标槽位；同事务更新 `characters.map_id`、`position_checkpoints.map_id`、目标位置、清空源图战斗状态并写 `settlement_audit`（`kind="transfer"`）；源连接收 `transfer` 通知后关闭，客户端经账号票据重新进入目标地图 | 过远/等级不足/未知门/决斗中/安全区外/目标满/施法/倒地拒绝；检查点被 PostgreSQL 行锁阻塞时 SIGKILL 服务进程，数据库仍停留源图且无审计，客户端重连源图恢复；正常迁移后重启服务恢复目标图/位置/成长/任务；双向回程与再次进入一致；所有迁移审计含 `portal`/`from_map`/`to_map` |
| BOSS 与竞夺 | `monster.schema.json` 可选 `boss`（半血狂怒百分比、移速/伤害倍率、合作半径）；服务端以伤害贡献表、合作半径与狂怒驱动 Crown Lord：2,400 生命、半血狂怒、共享 `grantXP` 给半径内存活贡献者、唯一无归属史诗掉落 `item.crown_moonspine`（+35 攻击，`epic`），`enrage`/`death`/`loot` 事件；原子 `pickup` 首占即得，失败方 `drop_gone`；`boss_kill` 审计入下一检查点 | 两人合作贡献可击杀、狂怒只触发一次、存活贡献者获得 300 经验、死亡玩家不重复领奖、单件竞夺史诗仅一人可从行囊/存档获得；无归属掉落竞夺原子性、重复请求/容量/距离/死亡拒绝；`boss_kill` 审计含怪物、击杀者、贡献表、掉落 ID/物品与地图；`phase7probe` 真实内容端到端验证 |
| 主动决斗 PK | `action:"duel" target`（空目标取消/拒绝/认输）；邀请 15 s 过期、双向确认、安全区拒绝、双方存活且不在决斗中；开始后停止自动战斗并清空目标；普攻/战技自动指向对手并复用受伤/死亡/复活规则；对手在安全区时 PvP 命中不生效；主动死亡/认输结算，断线取消；`duel` 事件 `requested/started/declined/cancelled/finished`；快照 `combat.players[].duel` 仅供观察；`duel` 审计入下一检查点 | 邀请/接受/拒绝/取消/过期/重复邀请/自我邀请/安全区/自动战斗冲突/断线清理/死亡/认输/技能命中与死亡方复活边界；HUD 靠近玩家显示“决斗”按钮与 G 键、对手/邀请状态、接受/认输/拒绝交互；`phase7probe` 验证死亡与认输两种真实结算及审计 |
| 持久化与结算审计 | Schema v7（`migrations/007_maps_audit.sql`）：`position_checkpoints.map_id`（回填既有行）与 `settlement_audit`（`realm_id`、`settlement_id` 主键、地图/槽位、类型、主体/目标/胜者/败者/掉落/物品、`detail JSONB`、时间、地图索引）；迁移审计与角色检查点/地图战斗/拾取在同一所有权/修订/幂等事务提交 | v7 迁移幂等与旧行回填；保存失败回滚不落审计；重复检查点不重复写审计；源图保存被地图围栏拒绝；真实 PostgreSQL 集成测试验证地图/审计/角色重入票据与所有权；`phase7-check` 断言实际落库行 |
| 正常入口与呈现 | Godot 按地图加载独立场景样式/小地图（`map_style_crown_sanctum.json`/`minimap_crown_sanctum.png`）、地图切换时重建舞台；传送门世界演员/金色门环/光柱/“E 前往”按钮/小地图标记/等级与目标不足浮字；BOSS 目标卡/血条/狂怒横幅/范围警戒/音效；史诗品质 `#d7a1ff` 掉落光柱、行囊、图标与浮字；决斗按钮/邀请/对手标识/结算反馈；跨图任务追踪保留；`WorldConnection` 对 `transfer` 正常关闭与 `ticket_invalid` 竞态恢复 | HUD 9 组布局矩阵含决斗/传送/史诗控件且无重叠；`combat_hud_smoke`/`world_connection_smoke` 协议与布局通过；`phase7_smoke.gd` 经真实 `RealmEntry` 与 Xvfb 960×540 走完等级门→任务/自动升级→中断恢复/切图→重启恢复→回程→重进→BOSS 呈现并采 7 张截图/帧时/绘制/内存；真实 UI 启动与错误日志为空 |
| 验证与门禁 | `apps/server/phase7_test.go`、`phase7_integration_test.go`、`tools/content_pipeline/test_phase7_content.py`、`apps/server/cmd/phase7probe`、`tools/phase7/check.py`（`journey`/`arena`）、`make phase7-e2e`/`make phase7-check`、`tools/development/phase7-check.sh` | 单元/竞态/vet、内容负例、真实 PostgreSQL 集成、`journey` 60 s 左右与 `arena` 40 s 左右端到端、干净 SIGTERM、服务器日志无 panic；`make phase7-check` 汇总 Phase 0–7 本地无设备回归 |

## 非目标

- 不新增服务进程、消息中间件、二进制协议或协议主版本；延续单进程 Go 单体、每实例单写入者 20 Hz Tick、10 Hz JSON 快照与协议 2 加法字段。
- 不做完整无缝大世界/开放大陆：本轮只有两张正式地图与成对短距离传送门，切换以安全区传送、原子检查点与客户端重新取票连接完成，不保留跨图战斗现场、不迁移地上掉落/怪物血量、不做跨图组队/交易/邮件/排行榜/公会/竞技段位。
- PK 仅主动决斗（1v1 邀请、死亡/认输结算），不开放野外无同意击杀、不扣装备/经验/货币、不做红名/通缉/安全区外强制 PvP、不做观战/下注/赛季。
- BOSS 仅 1 个切片：单阶段半血狂怒 + 合作贡献 + 竞夺史诗掉落，不做多阶段/技能循环/仇恨列表 UI/队伍拾取分配/个人保底；掉落权重固定为 100% 但需竞夺。
- 不新增 3D 角色/怪物/地图资产建模；新地图场景由既有确定性格局生成器与既有资产组合，复用既有领主模型/音效/特效。
- 不将回环端到端、960×540 软件光栅截图、当前 2 客户端负载写成真机帧时/发热、真实 WSS/移动网络、大规模 BOSS 同屏压测、数据库迁移/备份恢复演练或产品放行；相关矩阵按 [Phase 7 设备与人工验收清单](../reports/PHASE_7_DEVICE_CHECKLIST.md) 在外部验收环境采集。

## 关键设计

### 地图、内容与编译器

- `content/maps/crown_sanctum.json` 声明 72 × 56 m 居中边界、8 m 兴趣半径与完整 `layout`：安全区 `safe.crown_outpost`、`walk.crown_outpost` 营地、`walk.outpost_road`、`walk.sanctum_main`、`walk.vigil_clearing`（`[-3.5,6.5] × [-6,4]` 供绕行）、`walk.sanctum_side` 与 `walk.sanctum_arena`（`[5.5,30.5] × [-22.5,2.5]`）；BOSS 场地 24 × 24 m 居中 `[18,-10]`，两个入口锚点 `anchor.sanctum_entry_main`（`[6.5,-4]`）与 `anchor.sanctum_entry_side`（`[18,2]`）；3 个槽位：`slot.sanctum_vigil`（4 只）、`slot.sanctum_choir`（3 只）与 `slot.sanctum_crown_lord`（1 只烬冠领主）。为使单人绕行路线可通行并避开动态阻挡，前哨空地向南扩宽并把两个遭遇槽位移至 `[3.5,1.5]` 与 `[16,10]`；该内容调参记录在评审与工作日志。
- `build_maps.py` 的通用槽位生成扩展为全部 `slots`：遭遇槽依然要求 3–5 只且每个 roster 资产都有战斗映射；BOSS 槽要求 1 名领主并优先落在槽位中心。为兼容 Ashroad Phase 3 起保留的空置祭坛，**若某 BOSS 槽的所有 roster 资产都未在当前战斗配置映射，则视为保留空场跳过**；一旦任一资产映射则每个资产仍必须可解析。`crown_sanctum` 映射 `asset.crown_lord → monster.crown_lord`，生成 `actor.sanctum_crown_lord.0`（`[18,-10]`）；Ashroad 保持 14 只遭遇与空祭坛。
- `shared/schemas/portal.schema.json` 约束 `portal.*`（源地图、显示名、位置、半径 1–4 m、目标地图、目标出生点、等级门槛 1–50）；`load_portal_content` 校验 ID 与文件名/唯一性、源位置在地图内且位于可行走安全区、避开阻挡，目标出生点在目标地图安全区内可行走且避开阻挡；客户端视图只暴露 `id/display_name/position_xz/radius_m`，服务端保留 `target_map/target_spawn_xz/min_level`。源内容为双向配对。
- `item.schema.json` 允许品质 `epic`；`monster.schema.json` 允许可选 `boss` 块并约束半血狂怒 1–99%、移速 1–2、伤害 1–3、合作半径 4–24 m。`growth.crown_sanctum` 绑定新地图、复用 1–10 级曲线与 6 格行囊，新增 300 经验/必掉史诗的领主奖励；客户端公开视图仍只保留显示名/资产/品质/加成/初始标记，隐藏权重与怪物奖励。
- 内容测试（`test_phase7_content.py`）覆盖真实源内容编译：新地图/BOSS 出生点/双向门双视图/史诗物品/Ashroad 空祭坛保留，以及战斗映射缺失时成长一致性拒绝、未知目标图、非安全区传送门、不安全目标出生点、阻挡重叠与半径越界负例。

### 地图迁移与错误恢复

- `realmHub` 以扁平 endpoint 索引托管多张地图；账号 `/enter` 与 `/world?map=` 依据角色持久 `map_id` 选择目标地图 endpoint。传送时 `reserveTransfer` 先预占目标地图槽位（与其他在线/预占冲突返回 `world_full`/`realm_full`），成功后源世界停止自动战斗、清空移动与蓄力并构造 `portalTransfer{SettlementID,PortalID,TargetMapID,X,Z}`。
- 下一次检查点事务把 `characters.map_id/position_x/position_z/combat_state=NULL`、`position_checkpoints.map_id` 与 `settlement_audit(kind="transfer", detail={portal,from_map,to_map,x,z,tick})` 原子提交，同时保存目标地图/槽位所有权；事务成功才向源连接发送 `{"type":"transfer","map_id","portal"}` 并正常关闭。失败或进程中断回滚全部，源世界保留状态并释放传送预占；数据库地图围栏阻止旧源图在迁移后继续写角色。
- 客户端收到 `transfer` 通知或关闭原因 `transfer`（Godot 可能来不及读到最后一帧）都进入 `transfer_pending`，清除旧票据/待发动作并向账号 API 申请新票据，按响应 `ws_path`（含目标 `map` 参数）重连；正常进入目标图欢迎基线落在 `target_spawn_xz`。若在迁移前被中断，新票据仍指向源地图，客户端按原位置/检查点恢复并明确反馈“传送被中断”。`ticket_invalid` 发生在票据竞态时也会回到取票重试而非终态拒绝。
- 跨图任务状态随角色 `quest_state` 持久化；目标地图没有本地任务发布者时，`questSystem.view` 只回显角色已接取/已完成且存在于当前内容世界任务表中的任务，不凭空发放未接任务，客户端汇总全地图任务定义供 HUD 追踪显示。

### BOSS、合作与竞夺

- `combatProfile` 校验 BOSS 规则范围；`monsterRules` 携带 `Boss *bossRules`。怪物受击在 `applyMonsterDamage` 中累积 `damageBy[playerID]`；首次跨过半血阈值发出一次 `enrage` 事件。狂怒状态由当前 HP 推导，移动速度与命中伤害按倍率调整，死亡/重置清空贡献表。
- BOSS 死亡由击杀者触发 `growth.rewardBossKill`：按贡献表枚举参与者，只有仍存活且位于 `coop_radius_m`（14 m）内的贡献者通过共享 `grantXP` 获得 300 经验（满级或范围外/死亡不发）；按权重生成唯一史诗掉落 `spawnDropOwned(..., owner="")`（无归属、任何人可抢），发出 `loot`；随后把 `boss_kill` 审计（怪物 ID、击杀者、贡献伤害表、掉落 ID/物品、Tick、地图）放入 `instance.pendingAudits`，由下一检查点事务落库。空世界/停机不丢审计，待保存的审计也会驱使检查点写入。
- 竞夺掉落走既有原子 `pickup`：实例一次只处理一个在途拾取请求；首个通过范围/存活/容量/归属校验者移除掉落、写行囊并在检查点事务内连同 `pickup_claims` 提交；失败回滚恢复掉落，后续请求返回 `denied.reason="drop_gone"`。这样“谁先提交谁获得”由 PostgreSQL 唯一约束和检查点确认保证，不依赖客户端先后。

### 决斗与安全区

- `duelSystem` 作为实例模块持有邀请表与活跃决斗表；`action:"duel"` 以目标 ID 发起/接受，重复邀请只续期；空目标依次处理撤回邀请、拒绝邀请、认输。邀请 300 Tick 过期发 `cancelled`；断线清理邀请与进行中的决斗并广播 `cancelled`；自动战斗开启在决斗中拒绝 `denied.reason="duel"`。
- 接受条件：目标为同实例在线且存活玩家、双方均不在安全区、双方均不在其他决斗；成功后停止双方自动战斗、清空锁定目标、写双向活跃表并发 `started`。攻击/战技的起手在活跃决斗中自动选中对手并朝对手瞄准，仅对存活且不在安全区的对手结算伤害；安全区玩家不会受到 PvP 命中。受击复用 `hurtPlayer`，死亡触发 `duelSystem.onDeath` 以 `outcome="death"` 结算并写 `duel` 审计；主动认输以 `outcome="forfeit"` 结算并写审计。快照对每个观察者显示 `combat.players[].duel=对手ID`（无决斗省略），客户端显示对手标记/邀请/认输控件。

### 持久化与 Schema v7

- `migrations/007_maps_audit.sql`：`ALTER TABLE position_checkpoints ADD COLUMN map_id TEXT` 并以 `characters.map_id` 回填旧检查点行；新增 `settlement_audit(realm_id, settlement_id, map_id, instance_slot, kind, subject_id, target_id, winner_id, loser_id, drop_id, item_id, detail JSONB, created_at)`，主键 `(realm_id, settlement_id)`，索引 `(realm_id, map_id, instance_slot, created_at)`。
- 检查点保存事务继续以角色行 `FOR UPDATE`、所有权/槽位与修订/幂等操作键保护，同时写入 `characters` 地图/状态、`position_checkpoints.map_id`、地图战斗/掉落与 `settlement_audit`；同一 `settlement_id` 重放不重复插审计。保存失败回滚不留下任何已发事件/审计；源图在迁移提交后拒绝保存（地图围栏）。`accounts_postgres.go` 角色查询按 `map_id` 定位，保证迁移后只能从目标图票据恢复。
- 集成测试覆盖真实 PostgreSQL 16：Schema v7 列/版本、检查点+三类审计（transfer/boss_kill/duel）原子落库与重放幂等、源图围栏、真实 HTTP 账号/角色/票据与 WebSocket 传送通知→重新取票→目标图欢迎出生点；单元测试另覆盖 BOSS/决斗/传送门校验拒绝、检查点失败释放预占、合作/竞夺/安全区/断线边界。

### 客户端呈现与输入

- `CombatStage` 按当前 `map_id` slug 加载 `res://generated/map_style_<slug>.json` 与 `minimap_<slug>.png`（旧单图路径保留回退）；`OnlineWorld` 在欢迎/传送后比较 `connection.map_id` 与舞台地图，先解绑信号/释放旧舞台再按新图内容包（战斗、成长、传送门、跨图任务）重建。地图样式与任务追踪一起跨图保留，避免短暂显示旧图 HUD。
- 新世界元素：传送门使用既有 `asset.waygate_arch` 场景组合/门环与光柱表现，世界牌显示目的地与“前往”，小地图显示门标记；HUD 在进入范围显示“前往 · 目的地 [E]”交互按钮，与 NPC 交谈按最近距离统一选择，拒绝文案覆盖 `unknown_portal`/`level_too_low`/`portal_unavailable`/`world_full`/`duel_active`/`invalid_target`/`safe_zone` 等；传送/中断/恢复显示状态横幅与浮字。
- 决斗交互：靠近其他在线玩家且非安全区时在自动按钮上方显示“决斗 [G]”按钮，触摸/点击/G 发出邀请或接受；邀请/对手状态显示在提示与目标区，可用“接受/拒绝/认输”按钮或 G/空目标动作完成；决斗中禁用自动按钮并显示对手。史诗品质使用统一 `EPIC=#d7a1ff` 色值、`weapon_epic.svg`/`seal_epic.svg` 图标、橙色/紫色掉落光柱与行囊品质文案“烬冠遗物”；BOSS 目标卡显示名称/血条/距离，狂怒触发横幅/浮字/场景警示与既有领主音效。
- 低档画质继续关闭 HUD 底板阴影；`combat_hud_smoke` 在 960×540/1170×540/1200×540 与三种刘海安全区矩阵断言决斗/传送/史诗控件、拒绝文案与按钮命中，`world_connection_smoke` 覆盖新协议字段、非法/超长 duel/target/portal 拒绝、transfer 通知重取票与畸形通知拒绝。

### 验证与工具

- Go 单元测试 `phase7_test.go` 使用内存 world/store 驱动：hub 多图端点位分配/预占/完成/释放、portal 校验与各拒绝、传送检查点原子审计/失败回滚/预占释放、BOSS 狂怒/合作经验/竞夺掉落/审计、决斗邀请/接受/攻击/死亡/认输/拒绝/取消/断线/安全区/自动冲突/倍率校验、无本地 NPC 地图的任务回显。集成测试 `phase7_integration_test.go` 在真实 PostgreSQL 16 上验证迁移/事务/审计/围栏与票据重入。
- `apps/server/cmd/phase7probe` 是真实 HTTP/WS 双玩家探针：注册账号、创建角色、仅以 SQL 注入地图/等级/装备测试夹具（默认 10 级与初始武器，记录在回执），通过正常 `/enter` 票据进入圣所；在安全区外完成一次死亡决斗与一次认输决斗，走向 BOSS 竞技场双人按键击杀 Crown Lord（狂怒/死亡事件、贡献表、无归属史诗掉落、双方竞夺拾取），输出结构化回执与服务器 `/metrics`。
- `tools/phase7/check.py` 编排一次性 PostgreSQL 16 容器、真实 Go 进程（`-maps map.nightfall_ashroad,map.crown_sanctum`）与 Godot 探针：`journey` 覆盖真实 UI 正常入口、等级门、任务/自动升级、行锁阻塞检查点后 SIGKILL 中断恢复、正常传送/重启恢复/回程/重进/BOSS 呈现与截图帧时；`arena` 运行 `phase7probe` 并直接查询 PostgreSQL 审计/角色/检查点与 `boss_kill`/`duel` 行，检查服务日志、干净 SIGTERM 与指标。

## 里程碑

| 里程碑 | 内容 | 状态 |
| --- | --- | --- |
| M1 内容与编译器 | 新地图/战斗/成长/怪物/史诗物品/双向传送门 Schema 与源内容、场景/小地图、编译器 BOSS 槽位规则与内容测试 | 完成 |
| M2 服务端传送与存档 | 多图 hub 路由、portal 动作/预占/传送检查点事务/审计/Schema v7、客户端重取票恢复与跨图任务回显 | 完成 |
| M3 BOSS 与决斗 | BOSS 狂怒/合作经验/竞夺史诗/审计、决斗邀请/接受/攻击/死亡/认输/安全区/断线清理与快照字段 | 完成 |
| M4 客户端与 HUD | 每地图样式/小地图/舞台重建、传送门/史诗/BOSS/决斗呈现与输入、跨图任务追踪、协议严格校验与布局矩阵 | 完成 |
| M5 正常入口、实测与门禁 | `phase7_smoke.gd`、`phase7probe`、`tools/phase7/check.py`、`make phase7-e2e`/`phase7-check`、报告/清单/文档 | 完成；真机/真实网络/人工评审/压力与迁移演练待外部项 |

## 风险与后续

- **BOSS 同屏与战斗时长**：本地 2 客户端 10 级夹具（260/300 生命）验证了机制、审计与竞夺，未验证 10+ 玩家/移动端同屏帧时、技能特效叠加与服务器 Tick 压力；BOSS 当前只有单阶段狂怒与扇形攻击，缺少仇恨 UI/多技能/阶段转场与数值平衡。后续在真机和预发环境采集人数/帧时/带宽并按体验调参。
- **地图规模与内容量**：第二张地图为 72 × 56 m 手工布局并复用既有资产，未形成大陆/无缝地图/流式加载；跨图传送依赖安全区与重新取票，传送瞬间有短暂连接重建（本地约 0.4–4.4 s，取决于检查点/重启），不保留跨图战斗现场与地上掉落。更多地图需评估内容生产速率、场景 GLB 体积/加载与跨图任务链。
- **决斗与 PvP 边界**：只做双方同意的 1v1，安全区完全免伤、无野外强制对抗/红名/装备损失与观战；缺少真机手势（G/E/触摸组合）冲突验证、移动网络延迟下命中判定体验与防刷分/消极比赛规则。后续若扩展野外 PvP 需另立产品与审计方案。
- **竞夺与审计**：竞夺史诗依赖原子 `pickup` 首占，叙事上“抢装”会带来玩家冲突与负面体验；当前没有队伍分配/个人保底/掉落归属保护。`settlement_audit` 为运营前审计基础，未做查询后台/导出/保留策略；上线前需评估审计增长与归档。
- **迁移与持久化演练**：Schema v7 已在集成测试空库完整迁移并验证检查点/审计事务与地图围栏；旧库 `position_checkpoints.map_id` 回填 SQL 未在不带该列的既有数据恢复库上实测，也未演练迁移窗口锁表影响与回滚；检查点行锁中断仅用 SIGKILL 模拟，未覆盖数据库故障切换/长时间分区与跨机高可用。
- **外部验收**：真机触控/小屏/刘海/帧时/发热、真实 WSS/弱网、2 vCPU 目标主机/多客户端 BOSS 同屏与双图负载、数据库迁移备份恢复演练、5 位首次体验者、人工美术/声画/体验评审与产品放行按 [Phase 7 设备与人工验收清单](../reports/PHASE_7_DEVICE_CHECKLIST.md) 执行；Phase 2–6 外部遗留项继续并行收集，不因本地门禁通过改为已验收。
