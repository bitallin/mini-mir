# Rewards: implementation

**Updated:** 2026-12-20 · [Design](design.md) · [Testing](testing.md)

## Approach

成长规则由 Go 地图实例在既有 20 Hz 单写入者 Tick 内结算（[ADR-007](../../../decisions/README.md)）：`growth.go` 持有每名玩家的等级/经验/行囊/已穿戴/首次掉落标记/有界领取记录，以及地图地面掉落表、归属计时与至多一个在途拾取检查点。`combat.go` 在挥击起手读取 `growth.attack(p)` 固定伤害，怪物死亡后调用 `growth.rewardKill` 发放经验、升级与掉落；成长事件复用 `combat.emitEvent` 的有序流与观察者裁剪。拾取先在内存预留（移除掉落、写入行囊与领取记录），再由同一受所有权和修订保护的 PostgreSQL 事务写入角色进度、地面掉落与 `pickup_claims`；提交成功才发 `pickup` 事件，终端失败回滚内存并恢复掉落；同一拾取仍在途时同键重试等待提交，不提前确认。Godot 只发送 `pickup`/`equip`/`discard` 意图并渲染快照与事件，不预测经验、掉落、行囊或伤害。

## Code map

| File / module | Role in this feature |
| --- | --- |
| `apps/server/growth.go` | 成长配置校验、击杀奖励/升级、内容加权掉落、归属倒计时、地面掉落上限、拾取预留/确认/回滚、装备/丢弃、进度与地图状态导出/恢复 |
| `apps/server/combat.go`、`world.go`、`world_socket.go`、`postgres.go`、`migrations/003_growth.sql` | 攻击读取成长攻击力、击杀回调、`action` 的 `pickup`/`equip`/`discard`、`growth`/`drops`/事件字段、拾取检查点组合与事务写入、启动恢复、空世界暂停归属计时 |
| `shared/schemas/item.schema.json`、`growth.schema.json`、`content/items/*.json`、`content/growth/ashroad_slice.json` | 两档武器与成长/掉落规则源数据 |
| `tools/content_pipeline/build_maps.py`、`sync_runtime.py` | 校验 Schema/引用/数值关系/初始武器/首次掉落/权重并编译客户端公开与服务端权威视图；运行时音频白名单新增 `sfx.loot`/`sfx.pickup`/`sfx.levelup` |
| `apps/client/combat/combat_stage.gd`、`combat_actor.gd`、`combat_audio.gd` | 拾取/升级环、按 `equipped` 切换角色武器模型、事件到浮字/横幅/音频、掉落视图 |
| `apps/client/combat/combat_hud.gd`、`combat_bag.gd`、`combat_ui.gd`、`combat_ring.gdshader`、`combat/icons/*.svg` | 身份区（等级/经验条/攻击/武器）、掉落图标、名称与拾取按钮/命中测试、行囊模态面板（槽位/比较/穿戴/两步丢弃）、统一色板与 SVG 图标纹理、地面/拾取/升级环 shader |
| `apps/client/networking/world_connection.gd`、`world/online_world.gd` | 严格解析 `growth`/`drops`/事件新字段；稳定 `request_id` 的拾取重发与超时清理；把 `growth` 公开配置传入舞台 |

## Data and config

- `content/items/moss_iron_spear.json`（`slot: weapon`、`rarity: common`、`attack_bonus: 0`、`starter: true`）与 `content/items/lost_moonspine.json`（`rarity: rare`、`attack_bonus: 20`）。
- `content/growth/ashroad_slice.json`：`base_max_hp 120`、`max_hp_per_level 20`、`base_attack 60`、`attack_per_level 8`、`max_level 10`、`xp_to_next [100,140,180,220,260,300,340,380,420]`、`pickup_range_m 1.8`、`bag_capacity 6`、`ownership_ticks 1200`（60 秒归属保护）、`drop_lifetime_ticks 2400`（120 秒存在时长）、`max_ground_drops 16`、`starter_item item.moss_iron_spear`、`first_drop item.lost_moonspine`；猎犬 25 经验/12% 失落月脊，守林兽 60 经验/30%。
- 编译器校验 Schema、文件名/ID、重复定义、资产引用与 GLB 哈希、唯一初始武器、成长基础生命/攻击与战斗配置一致、等级上限与经验表长度、奖励怪物集合与战斗怪物一致、掉落引用/权重≤100/重复条目、首次掉落非初始武器；服务端视图含完整数值与权重，客户端只含显示名/资产/品质/攻击加成/初始标记与拾取/行囊规则。
- 行囊实例 ID 等于来源 `drop.N`（初始武器固定为 `starter`），保证每件奖励可追溯到领取记录；服务端与 Schema 将 `bag_capacity` 上限收紧为 6。`progress_state` 中领取记录最多保留 16 条，更早请求键淘汰。
- PostgreSQL Schema v3（`003_growth.sql`）：`characters.progress_state` 保存等级/经验/行囊/已穿戴/首次掉落/领取记录；`position_checkpoints.progress_state` 参与幂等比对；`world_drop_state` 保存 `{next_drop, drops[]}`；`pickup_claims` 主键 `(realm_id, character_id, request_id)`、唯一 `(realm_id, map_id, drop_id)`，记录提交修订号。检查点事务在同一所有权校验内更新角色位置/战斗/进度、检查点与地面掉落并插入领取记录；同一拾取在途时只允许其自身检查点写入掉落。

## Flow

1. 击杀：`combat.stepPlayers` 落点结算击杀 → `growth.rewardKill` 发放 `xp` 事件并按经验表循环升级（升级回满生命、更新上限并追加 `levelup` 事件；达到等级上限时丢弃溢出经验并保持 `xp=0`，保证满级进度可恢复）→ 首次击杀或权重掷落成功时在怪物附近可站立且非安全区的野外点生成 `drop.N`（首选既有 0.42 m 偏移，否则在怪物位置及外圈寻找合法点），归属击杀者并以 `ownership_ticks` 启动归属保护，同时以 `drop_lifetime_ticks` 启动存在倒计时，广播 `loot` 事件；首次掉落标记只在掉落成功生成后置位。无连接世界不推进 Tick，因此归属与存在倒计时自然暂停。启动恢复校验行囊实例/掉落/归属人 ID 字符集、地面掉落数不超过 `max_ground_drops`、存在时长不超过 `drop_lifetime_ticks`（旧存档缺省字段按满时长补齐）、归属人与归属 Tick 成对且不超出剩余存在时长、不重复，校验失败不写入部分掉落状态。
2. 拾取：`action:"pickup",drop_id,request_id` 入队；`growth.step` 每 Tick 至多启动一个请求。已有领取记录：若该请求仍在途（`pendingPickup`）则不提前发确认，仅在事务提交后发一次；已提交的同 `drop_id` 重发原 `pickup` 确认，不同则 `denied.request_conflict`；玩家已有待处理请求：同键忽略、异键 `denied.busy`。校验顺序为存活 → 掉落存在 → 1.8 m 距离 → 归属 → 行囊容量 → 物品存在，失败发 `denied` 并附原因。成功预留后若为内存模式立即确认；持久化模式等待检查点提交回调 `confirmPickup` 或失败回调 `rollbackPickup`。该角色更早在途检查点终态失败时同样释放预留并回滚，避免单个拾取槽阻塞整张地图；`pickup_claims` 约束冲突按终态拒绝，不进入重试循环。
3. 装备/丢弃：`action:"equip"`/`"discard"` 携带行囊实例 ID；装备校验持有并广播 `equip`，已穿戴同件为幂等无操作；丢弃拒绝初始武器（`protected`）、已穿戴（`equipped`）与未持有（`not_owned`），成功后广播 `discard` 并移除实例。
4. 快照与事件：`combat.players[]` 与位置玩家一一对应，每人带 `growth:{level,xp,xp_next,attack,equipped,bag:[{id,item}]}`；`combat.drops[]` 仅包含观察者 8 m 兴趣半径内 `{id,item,x,z,owner?}`；事件新增 `xp/loot/pickup/equip/discard/levelup`，字段扩展 `item/drop/request/reason/level`，`denied` 仅对当事人可见。单连接待发通道覆盖旧快照时，把旧快照尚未送达的事件合并进新快照，避免合并省流丢失确认或反馈。
5. 客户端：`world_connection.gd` 严格校验成长/掉落字段（含 `alive` 与 `hp` 一致、`xp_next=0` 时 `xp=0`、未满级 `xp<xp_next`）并在重连后以新 `action_seq` 重发同一 `request_id`，收到匹配 `request` 的 `pickup`/`denied` 或 8 秒超时清理待确认状态。`combat_stage.gd` 按事件驱动音频、横幅、浮字与环；地面物品从快照直接生成 HUD 视图，复用行囊图标。`combat_hud.gd` 在行囊打开时隐藏战斗 HUD 并拦截移动/攻击输入，玩家倒地或离线时自动关闭行囊面板；固定攻击/摇杆控件优先于重叠的世界掉落命中区，倒地时不发送拾取请求；拾取优先选择范围内归属自己的最近掉落，否则回退到归属他人的掉落（由服务端拒绝并反馈）。`combat_bag.gd` 在快照切换选中槽位时重置两步丢弃确认，点按空槽位只播放取消音、不改变选中槽位；图标按物品 ID 加载并缓存。

## Deviations from design

- 设计稿的“首次引导奖励确保完成比较、拾取和穿戴”实现为首次击杀必掉稀有武器并需手动打开行囊穿戴，不做自动换装；这样可以观测换装前后伤害与模型差异。
- 行囊容量上限 6 同时写入 Schema 与 Go 校验；丢弃初始/已穿戴武器由服务端拒绝，客户端按钮置灰并二次确认非穿戴物品。
- 归属到期后 `owner` 清空，任何玩家可拾取；存在时长到期后掉落直接移除（不再进入拾取校验，请求返回 `drop_gone`）；击杀者离线不释放归属，归属与存在倒计时在空世界暂停。

## Performance

- 图标、品质印、身份徽记与行囊按钮改为预载 SVG 纹理；行囊面板按“平铺形状 → 分组纹理 → 按字体/字号排序文本”分阶段绘制，打开时隐藏战斗 HUD；地面物品以 14 px 图标和压在其上沿的 9 px 带描边名称显示（名称居中悬于图标上方并微叠图标顶部，便于密集掉落堆叠），点击区域跟随避让后的标签；升级与经验在同一快照到达时抑制 `+经验` 浮字，只保留升级浮字与横幅避免重叠；浮字遇到活动横幅时自动下移避让，多条浮字重叠时向上错开。命中/拾取/升级火花池改为单个 `MultiMeshInstance3D`（28 个实例一次绘制）。两档 960×540 软件渲染峰值绘制与帧时见 [成长评审](../../../reports/PHASE_4_GROWTH.md)，门禁断言标准 ≤180 draw calls/200k 图元、低档 ≤130/120k；Phase 3 战斗回归预算不变。

## Known limits

- 只有两件武器、单武器槽与 6 格行囊，没有强化/词条/交易/金币；掉落池为固定权重且随机源来自进程级 RNG，未做保底或防脸黑。
- 拾取每实例同一时刻只处理一个在途检查点；其他玩家请求排队等待下一 Tick，高并发下可能短暂 `busy`。领取记录仅保留最近 16 条，更早请求键重放会按新请求校验（掉落已不存在则 `drop_gone`）。
- 地面掉落与行囊以地图/角色 JSONB 保存，适合当前单实例与低并发；多实例地图、交易或大行囊需拆表与迁移。未提交的最多约一个检查点窗口的进度/掉落随进程崩溃回退到最后提交状态。
- 无真机触控/帧时/发热与 5 位首次体验者数据；数值与音量为首轮候选，需外部评审调参。

## Phase 6 补充：重复拾取确认显式标识（2026-12-21）

自动战斗拾取与手动拾取共用同一原子流程。服务端在同请求已提交后的重试确认上显式附带 `reason:"duplicate"`，首次确认省略 `reason`；Godot 客户端据此区分首次“获得”声画/浮字与重复确认“行囊已确认 · 名称”/`ui.tap`，不再仅凭前一快照行囊是否已有该实例判断重复（高速自动拾取可能在首次确认事件到达前快照已含入包物品，旧启发式会把首次确认误判为重复并吞掉拾取音效/光环）。重试仍只确认一次、不重复入包。
