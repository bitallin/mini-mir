# Phase 6 任务和自动化计划

2026-12-21 · 目标：在既有 Go 权威世界、PostgreSQL 检查点、协议 2 与 `RealmEntry → OnlineWorld` 正常入口上，交付**可数据驱动的 NPC/任务/战技、服务端权威自动寻敌/施法/拾取、在线挂机与异常停机策略**。路线图 Phase 6 行见 [ROADMAP](../ROADMAP.md)，架构选择与取舍见 [ADR-009](../decisions/README.md)。

## 范围与验收

| 能力 | 交付 | 验收门槛 |
| --- | --- | --- |
| 内容与 NPC | `skill`/`npc`/`quest` JSON Schema、源内容与 `build_maps.py` 双视图编译；NPC 复用 `asset.waywatcher` 正式资产、位置/朝向/交互半径/任务引用校验 | Schema/ID/引用/地图与战斗怪物存在性/出生点可行走且位于营地安全区/阻挡余量/朝向/任务发布者列表中恰好一次/奖励范围校验与负例；客户端公开字段白名单、服务端规则视图与内容指纹；`make content-test` 通过 |
| 战技 | 首个战技 `skill.flame_wheel`（焰轮斩）：服务端 20 Hz 权威蓄力/落点/扇形命中/冷却，`action:"skill"` 与 `skill_swing` 事件；快照 `skill`（施放中战技 ID，所有观察者）与 `skill_cd`（本人） | 非法/未知战技、冷却、施放中与安全区拒绝；伤害按攻击力百分比；两次挥击/多目标扇形结算与冷却恢复；正常入口 Q/触摸按钮、冷却环/秒数、施放声画与拒绝浮字 |
| NPC 与任务 | 守夜人·赫克（`npc.waywatcher`）与「守夜契约」`quest.ashroad_vigil`：击杀 3 只灰烬猎犬，奖励 100 经验；`action:"interact"` 与 `talk` 事件 `accepted/progress/completed/done`；任务状态可恢复并校验 | 过远/未知 NPC/倒地拒绝；接受→击杀计数封顶→复命→100 经验经共享 `grantXP` 发放→已完成仅回顾不重复奖励；重复交互不重复发奖；NPC 3D 演员、世界姓名/称号牌与 `!`/`?`/进行中标记、E/触摸交谈与对话框 |
| 自动战斗 | `action:"auto"` 在线开关；服务端导航网格（0.5 m）A* + 直线可达采样 + 卡位侧移；自动寻敌、接近、普攻/战技、仅拾取本人掉落（沿用原子 `pickup` 请求键）；手动接管/死亡/断线/停机停止策略 | 出营地穿过断门、自动击杀 3 只猎犬、施放战技、拾取本人必掉失落月脊、任务进度推进可复现；非零移动、按住攻击、战技/拾取/装备/丢弃/目标选择与死亡均停止自动；断线/重连/进程重启 `auto=false` 且在线专用；不拾取他人掉落、不越过行囊容量 |
| 持久化与异常恢复 | Schema v5：`characters.quest_state`、`position_checkpoints.quest_state` 随既有检查点事务/幂等比对提交；Schema v6：`pickup_claims` 纳入 `instance_slot` 主键与掉落唯一约束（修复多槽位同 `drop.N` 碰撞） | `quest_state` 版本脏检查、提交后推进已保存版本、无主/旧值校验与非法恢复拒绝；SIGKILL 后任务进度/完成、成长、行囊与位置恢复；重启/重连后自动关闭、冷却清零、无重复奖励与重复领取 |
| 正常入口与呈现 | 复用 `RealmEntry`/`OnlineWorld`/`CombatStage`/`CombatHud`：角色名、任务追踪、NPC 演员与世界牌、技能按钮/冷却、自动按钮/状态、交谈按钮与点击/E 关闭对话框；`combat_hud_smoke` 布局矩阵 | 真实 UI 注册/建角/进入→拒绝安全区战技→近 NPC 接受→进度对话→自动狩猎→手动接管→返回复命→奖励/升级→再开会话杀服务 SIGKILL 重启→自动恢复；Xvfb 960×540 七张截图与帧时/绘制/内存采样；低档关闭 HUD 底板阴影保持预算 |
| 压力与验证 | `worldload -pattern auto` 64 会话 3 槽位真实 PostgreSQL 负载与快照字节分解；`tools/phase6/check.py` 编排真实 PostgreSQL 16/Go/Godot；`make phase6-e2e`/`make phase6-check` | 64 账号会话无拒绝、槽位 24/24/16、全部启用自动并有战技/击杀/拾取、`auto` 停止原因健康、Tick p95 ≤25 ms/p99 ≤45 ms、检查点 0 失败、干净 SIGTERM；记录密集自动堆叠下行与分解，明确正常 20 KiB/s 预算对照；`make phase6-check` 汇总 Phase 0–6 本地无设备回归 |

## 非目标

- 不新增独立任务/技能/自动化服务、消息中间件、二进制协议或协议主版本；继续单进程 Go 单体、20 Hz 单写入者 Tick、10 Hz JSON 快照与协议 2 的加法字段。
- 不做离线挂机/离线奖励/断线后继续战斗：自动战斗是**在线连接内存状态**，断线、死亡、手动接管或服务重启即停止且不持久化。
- 不引入技能树、法力/资源系统、多层连招、任务链/分支/日常、队伍共享任务、交易邮件或跨图；本轮只验证 1 个冷却型战技、1 个击杀任务与 1 个营地 NPC。
- 自动战斗不自动换装/丢弃、不领取非归属掉落、不替代玩家选择安全区外目标；寻路仅服务现有小地图（0.5 m 网格），不承诺大地形/大量动态障碍最优路径。
- 不修改战斗数值、掉落经济或 Phase 3–5 已验收规则；不改变既有协议 2 的必填字段与旧地图/legacy 匿名路径行为。
- 不把 960×540 软件光栅截图、回环压测或模拟触控写成真机帧时/发热、真实 WSS/移动网络或人工体验签收；真实设备、密集下行优化验证与产品放行按外部清单采集。

## 关键设计

### 内容与双视图

- `shared/schemas/skill.schema.json` 约束 `skill.*`：`range_m`（0.5–8）、`half_angle_deg`（10–179）、`cast_ticks`（1–120）、`impact_ticks`（0–cast_ticks）、`cooldown_ticks`（1–1200）、`damage_percent`（1–500）；`combat.schema.json` 可选 `skills` 唯一定义引用列表。
- `npc.schema.json` 约束 `npc.*`：地图、资产引用、位置/朝向、交互半径 0.5–8 m 内校验、任务列表唯一；`quest.schema.json` 约束 `quest.*`：地图、发布 NPC、1–4 个 `kill` 目标（怪物/计数/标签）、XP 奖励、客户端对话 accepted/progress/completed。
- `build_maps.py` 读取 `content/skills`、`content/npcs`、`content/quests`：校验文件名/ID 唯一、NPC 资产存在且位于可行走安全区并避开阻挡、朝向非零、交互半径、任务与地图/战斗怪物/发布 NPC 一致、NPC 任务列表与任务反向引用双向一致且每任务仅一个发布槽位；对技能校验范围/时序/冷却/伤害并生成客户端公开字段（不含 `impact_ticks`/`damage_percent`）与服务端权威字段；NPC/任务客户端视图保留对话/标题/摘要，服务端视图只保留出生点、交互半径、任务目标与奖励。内容包顶层按地图输出 `skills`（并入 `combat_client`/`combat_server`）与 `npcs`/`quests`（各自独立指纹分节），内容指纹变化驱动握手。
- 源内容：`content/skills/flame_wheel.json`（焰轮斩：2.4 m、半角 75°、施放 22 Tick、落点 6 Tick、冷却 100 Tick=5 s、150% 攻击伤害）；`content/npcs/waywatcher.json`（守夜人·赫克，称号“边境守望”，`asset.waywatcher`，位于营地 `[-35.2,19.6]` 朝东，交互半径 2.6 m，发布 `quest.ashroad_vigil`）；`content/quests/ashroad_vigil.json`（守夜契约：击杀 3 只 `monster.ash_hound`，100 XP，三条中文对话）。

### 任务与 NPC 交互

- `questSystem` 在 `newInstance` 与 `combat` 同级持有，启动时校验 NPC 位置/交互半径/朝向与任务引用、目标怪物/计数/奖励、发布 NPC 列表与唯一性；每名玩家在 `player.questState` 保存 `map[questID]{status,progress[]}`，`view` 优先返回进行中任务，其次仍未接取任务，全部完成后返回最后任务的 `completed` 视图（供重连/重启恢复、不泄露未接任务进度）。
- `interact` 动作先校验存活（`dead`）、NPC 存在且发布任务（`unknown_npc`）、与 NPC 距离 ≤ `interaction_radius_m`（`too_far`），再按 NPC 发布顺序处理：未接取则创建 `active` 与零进度并发 `talk.reason=accepted`；进行中未达成发 `progress`；全部达成则固化为 `completed`、进度写满、调用 `growth.grantXP` 发放奖励并同批发出 `xp/levelup` 事件与 `talk.reason=completed(amount=xp)`；已完成则继续查找并最终发 `talk.reason=done`（`amount=0`），重复交谈不重复发奖。击杀回调在 `applyMonsterDamage` 死亡分支调用 `quests.onKill`，仅对进行中且未达上限目标加一，变更提升 `questVersion`。
- `questDirty(p)` 以 `questVersion > questSavedVersion` 标脏；检查点携带最新 `questProgressState`，成功提交后以 `result.questsVersion` 推进 `questSavedVersion`，避免保存期间变更被误清。启动/票据恢复校验任务 ID 已知、状态仅 `active/completed`、进度长度与目标数一致、范围合法且 `completed` 必须满进度，失败不落部分状态。

### 自动战斗与手动接管边界

- 自动状态是 `player.autoHunt` + `autoState`（路径、目标、拾取掉落/请求/重试节拍、卡位计数/侧移方向与截止 Tick），仅存在在线玩家内存中，不进入检查点/快照持久字段；`welcome`、票据重连、`prune`/断线、服务重启都以 `clearAuto` 归零，避免离线收益与跨进程残留。
- `action:"auto" enabled=true|false` 由服务端切换：开启时拒绝倒地 `dead`，已在自动中幂等；关闭时发出 `auto.reason=disabled`。自动战斗为显式开关模式：只有再次发送 `auto enabled=false` 才会以 `manual`/`disabled` 停止；移动输入、普攻、战技、拾取、穿戴/卸下/丢弃、目标选择等手动操作均不取消自动，自动战斗中发起导航以 `auto_active` 拒绝。倒地时 `hurtPlayer` 调用 `stopAuto(reason="dead")`，传送/切图仍以 `manual` 结束自动，决斗开始、断线/重连/重启也会结束自动。自动事件 `auto` 的 `reason` 为 `enabled/disabled/manual/dead`，客户端显示横幅/浮字/提示。
- 导航：首次构建 0.5 m `navGrid`（`navigation.canStand` 判定可站立与阻挡余量）并复用带 heap/代次戳的 A*；`followGoal` 先 `lineClear` 直接采样判断直线可达，否则按 10 Tick 间隔重寻路；每 Tick 若检测到连续 8 Tick 位移不足 0.015 m 则触发 12 Tick 垂直侧移（左右交替）避免贴边卡住；自动移动输出 `(dx,dz)` 由既有 `movePlayer` 速度/轴滑动结算。自动目标选择：优先最近存活怪物（按距离与 ID 确定性排序），在目标选择范围内更新服务端锁定，进入普攻距离且不在安全区时设置 `autoWantAttack`；若战技冷却为 0 且目标在战技范围则设置 `autoWantSkill` 交给 `stepPlayers` 权威起手；安全区内不发起攻击/战技。地面掉落：仅扫描 `Owner == self.ID` 且在当前行囊容量内、无在途拾取/排队的掉落（最大 8 m 或地图兴趣半径）；进入拾取范围后生成随机 `request_id` 走既有 `pickup` 原子流程，未成功则按 20 Tick 节流重试，掉落消失/失去归属时清理状态。自动不拾取无归属或他人归属掉落。
- `step` 在玩家移动前调用 `automation.drive` 统一驱赶所有在线自动玩家（按 token 排序确定性）；`stepPlayers` 对自动玩家优先处理自动战技/攻击意图，自动移动在移动循环中独立于 `lastInputAt` 持续推进；离线/死亡玩家跳过并在复活/重连后保持关闭。

### 协议加法与客户端严格校验

- 仍为协议 2；`action` 新增 `skill`（必带 `skill_id`）、`interact`（必带 `npc_id`）、`auto`（必带 `enabled` 布尔），与既有动作严格互斥字段，ID ≤64 字符 `._:-`；未知动作/缺失/混用字段拒绝连接。`combat.events` 新增 `skill_swing`（`skill` 为战技 ID、`amount` 为伤害、`target` 可空/自动选定目标）、`talk`（`target` NPC ID、`quest` 任务 ID、`reason=accepted/progress/completed/done`、`amount` 仅完成时奖励）、`auto`（`source` 本人、`reason` 停止/开启原因）。快照 `combat.players[]` 增加 `skill`（施放中的战技 ID，省略即无）、`skill_cd`（仅本人）、`auto`（仅本人）；本人 `quest` 视图 `{id,status,progress?}`，`progress` 仅进行中/完成时出现。客户端解析拒绝：非字符串/超长 `skill`、非数值或越界 `skill_cd`（0–100000）、非布尔 `auto`、非法 `quest`（ID 空/超长、未知状态、progress 非数组/超过 8 项/含非数值/负值/非 available 缺失或 available 携带）。`denied.reason` 文案新增 `cooldown`/`casting`/`unknown_skill`/`unknown_npc`（安全区战技沿用空 reason 文案“营地内无法战斗”）。拾取重试重复确认由服务端显式标记 `pickup.reason="duplicate"`，客户端据此只播放“行囊已确认”与 `ui.tap`，避免高速自动拾取首帧已入行囊时把首次确认误判为重复。
- 自动开关不是持久状态：`welcome`/重启基线不带 `auto=true`，客户端快照解析覆盖 `auto_active`、`self_skill_cd`、`quest`，重连后自动关闭、冷却归零、施放中 `skill` 清空；`WorldConnection` 提供 `request_skill/request_interact/request_auto` 与待发送单次动作队列（与自动/互动优先于目标/拾取/装备/丢弃排序）。

### 持久化与多槽位修复

- Schema v5（`migrations/005_quests.sql`）：`characters.quest_state JSONB` 与 `position_checkpoints.quest_state JSONB`；检查点事务在幂等比对中纳入 `quest_state`，同事务写入角色位置/战斗/成长/任务与地图战斗/掉落，修订号前进语义不变；`accounts_postgres.go` 角色读取解码任务状态以支持票据重连与重启恢复。
- Schema v6（`migrations/006_pickup_claims_slot.sql`）：Phase 5 将 `instance_slot` 纳入所有权/战斗/掉落，但遗漏了 `pickup_claims`；每个地图槽位各自从 `drop.1` 开始分配掉落序号，密集自动拾取暴露 `UNIQUE(realm_id, map_id, drop_id)` 跨槽碰撞导致检查点被拒绝。v6 为 `pickup_claims` 增加 `instance_slot`（默认 0，兼容旧行）、主键改为 `(realm_id, instance_slot, character_id, request_id)`、掉落唯一约束改为 `(realm_id, instance_slot, map_id, drop_id)`，保存事务写入当前槽位；同槽重复领取仍被拒绝。
- 自动战斗本身不写库：检查点仍只保存既有位置/战斗/成长/任务状态；自动拾取经既有原子 `pickup` 事务入包并影响行囊/进度，自动施放/攻击只改变既有战斗与成长状态。

### 客户端呈现与低档

- 复用现有 `RealmEntry` 登录/角色/进入与 `OnlineWorld` 票据重连；`CombatStage` 从内容包读取 `npcs`/`quests` 并创建静态 NPC 演员（`asset.waywatcher` 模型+默认武器+待机循环），不在运行时写死位置/任务文本。HUD 采用 `combat_ui.gd` 色板/字体/徽记：左上下方任务追踪（标题、目标行/计数、可复命提示、完成态、进度条），右下普攻左侧 60×60 技能按钮与冷却环/剩余秒数，拾取上方 96×36 自动战斗按钮与激活状态点，NPC 进入交互半径时的交谈按钮与快捷键；世界层 NPC 姓名/称号底牌与 `!`/`?`/进行中环，掉落地/怪物名牌沿用既有规则。对话卡 440×124 居中，标题与正文分离避免与徽记重叠，点击/触摸/E/Esc/Space/Enter 关闭；对话可见时屏蔽移动/攻击/战技/自动/交谈输入，关闭后恢复。
- 低档画质在既有“关闭场景阴影/无 MSAA”基础上额外令 HUD 底板不绘制投影阴影（`reduced_effects`），保留全部控件、文字、冷却环与任务信息；标准档视觉不变。HUD 9 组尺寸×刘海布局矩阵、技能/自动/NPC 按钮命中、冷却/激活状态阻断、对话打开/关闭与阻断移动/输入、任务标记与拒绝文案达到现有覆盖，并实测两档 draw calls/图元。

### 压力与观测

- `worldload` 新增 `-pattern auto`：全部账号进入后发送一次 `action:"auto" enabled=true`，持续发送零移动保持连接；解析自视角 `snapshot.combat.events` 统计 `auto` 启停、战技、击杀、掉落/拾取、死亡与拒绝，并解码快照分项字节（顶层 `players`、`combat.players`、`monsters`、`drops`、`events` 与其它）以定位带宽来源；报告仍记录 Tick、检查点队列/保存、RSS、CPU、快照尺寸与槽位。
- `tools/phase6/check.py`：`quest` 场景启动一次性 PostgreSQL 16 容器、真实 Go 进程（单槽）与窗口化 Godot 客户端，经正常 `RealmEntry` UI 完成注册/建角/进入/任务/自动/手动/复命/重启恢复全流程，校验 7 张截图、结果回执与 PostgreSQL `characters.quest_state`/`progress_state`/`schema_migrations`；`load` 场景以 64 账号会话、3 槽位、真实 PostgreSQL 运行 `worldload -pattern auto`，校验槽位/自动事件/检查点/清理退出/落库并显式记录密集下行与 20 KiB/s 正常预算对比（密集场景使用 100 KiB/s 工程回归护栏而非把 20 KiB/s 改成通过）。

## 里程碑

| 里程碑 | 内容 | 状态 |
| --- | --- | --- |
| M1 内容与编译器 | skill/npc/quest Schema 与源内容、双视图白名单、引用/安全区/可行走/唯一发布者校验、内容测试 | 完成 |
| M2 服务端战技与任务 | 20 Hz 战技扇形/冷却/拒绝与事件；NPC 交互、任务接受/击杀/复命/奖励/回顾（`done`）；恢复校验与单元测试 | 完成 |
| M3 持久化与修复 | Schema v5 任务检查点事务与幂等；Schema v6 多槽位 `pickup_claims` 修复；PostgreSQL 集成测试（重启/槽位领取） | 完成 |
| M4 自动战斗与网络 | `auto` 动作/事件、在线内存状态、A* 导航/直线采样/侧移、自动战技/普攻/拾取、手动/死亡/断线/重启停止、协议校验与客户端同步 | 完成 |
| M5 正常入口、视觉与门禁 | HUD NPC 牌/追踪/技能/自动/交谈/对话、低档阴影优化、`phase6_smoke.gd`、`tools/phase6/check.py`、`worldload -pattern auto`、`make phase6-e2e`/`make phase6-check` 与报告/清单 | 完成；外部真机/真实网络/人工评审/密集带宽优化待办 |

## 风险与后续

- **密集自动堆叠下行**：64 会话×3 槽位、每图 16–24 名玩家自动堆叠战斗时，观察者平均可见 22 名活跃战斗玩家，快照均值 6,627.7 B/10 Hz 帧（下行 P95 约 70.5 KiB/s），超过“正常兴趣范围 ≤20 KiB/s”目标；分解主要为 `players` 约 2,460 B（24 个 UUID 位置）与 `combat.players` 约 2,746 B（稀疏状态在持续战斗下几乎每帧变化），其次怪物 649 B、事件 520 B。正常环线 Phase 5 `realm-check` 的 20 KiB/s 门禁保持；若目标设备真实移动网络无法承受密集战斗流量，后续应评估会话内短 ID、坐标/朝向量化、位置/状态降频或合并、以及二进制/压缩协议，而不是放宽正常预算。
- 自动寻路/目标选择为小地图简化规则：所有自动玩家默认选择最近存活目标，容易在首个怪群堆叠（也是密集流量来源）；寻路网格性能与目标拥挤分摊等玩法调节需要真实体验数据，避免为压测指标擅自引入复杂规则。
- 自动战斗在线专用，不提供离线收益与断线续战；若产品希望挂机收益模型，需要单独设计上限、审计、经济与异常停机策略并经产品验收。
- 战技仅 1 个冷却型切片、任务仅 1 个击杀任务/NPC；多技能资源、任务链/分支、跨图与组队留给后续阶段。Schema v6 是兼容增量修复（旧行 `instance_slot=0`），生产发布前仍需在恢复库演练迁移窗口与回滚/备份方案。
- 外部验收：真机横屏安全区/触控/帧时/发热、真实 WSS/移动网络、24 人以上密集自动战斗网络实测、5 位首次体验者与人工美术/声画/体验评审、产品放行按 [Phase 6 设备与人工验收清单](../reports/PHASE_6_DEVICE_CHECKLIST.md) 执行；Phase 2–5 外部遗留项继续并行收集，不因本地门禁通过改为已验收。
