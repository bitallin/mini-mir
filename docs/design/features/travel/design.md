# 地图、导航与传送系统设计（Map, Navigation & Travel）

**Status:** implemented · **Updated:** 2026-12-25 · [GDD](../../GAME_DESIGN.md) · [UI/UX](../../UI_UX_DESIGN.md) · [实现验收](../../../reports/MAP_TRAVEL_SYSTEM.md) · [ADR-019](../../../decisions/README.md)

## 1. 背景与目标

「第一大陆 · 烬月大陆」交付后已有 17 张地图、37 条传送门、10 位 BOSS、4 位主城 NPC 与跨图任务，但探索主要依赖世界内传送门与记忆路线：没有统一的小地图/大地图入口，没有坐标查询与标记，没有自动寻路，没有回到城镇或随机落点，也没有跨地图/跨大陆的固定传送阵。玩家在 17 图（21 张内容记录，含 2 张旧图与 1 张测试图）之间移动成本高，主城与野外之间缺少一键往返与练级动线，新地图也只能复用零散的世界内传送门。

本系统交付一个**统一、数据驱动、服务端权威**的地图层：

1. **常驻小地图**：地图名、实时坐标与区域名、自身位置/朝向、地形、任务/NPC/传送门/传送阵/BOSS/怪物/同行者/标记，寻路折线与边缘方向箭头；点击展开大地图。
2. **世界大地图**：地图 / 大陆 / 世界三层，缩放、拖拽、定位自身、坐标查询、标记与删除、6 类 POI 筛选（同时承担图例）、5 行分页 POI 列表、详情、寻路、传送与模式预览。
3. **导航与自动寻路**：地图点选、POI/任务目标、跨地图入口均可发起；服务端 A* 网格寻路、路径平滑、卡位侧移与重寻、跨地图传送门链路 BFS、到达/取消/手动接管/不可达/死亡/眩晕等状态反馈。
4. **传送系统**：城镇回城、随机传送、定点传送阵；跨地图/跨大陆、消耗金币或卷轴、共享冷却、战斗锁定、禁传区域、安全区限制、解锁条件（初始/首次到访/等级/自动结契）、随机落点安全、失败原因中文反馈、全链路服务端校验与审计。
5. **统一地图架构**：一张 `atlas.json` 描述世界、大陆、地图层级、区域、禁传区、传送阵与旅行规则；编译为客户端公开视图与服务端规则视图；小地图与大地图共享 `MapData`/`MapMarkers` 数据源；新地图只需内容配置与资产，不写逐地图代码。

**调研说明**：本执行环境的 WebSearch 无返回、WebFetch 受网络策略限制，无法抓取外部网页或实机录屏；设计基于仓库既有地图/传送门/HUD 文档、经典传奇类（回城卷、随机传送、定点传送阵、跨图传送）、暗黑破坏神类（覆盖式地图、标记、半透明地形）与现代 MMORPG（多层世界地图、POI 筛选、自动寻路与跨图路线）的公开品类结构归纳，未复制任何外部代码、素材、图标或数值表。外部审美与手感结论需由产品负责人与人工评审在可联网/真机环境补充确认。

## 2. 设计原则

- **服务端权威**：寻路路径、移动步进、传送校验、扣费/扣卷、冷却、解锁、随机落点与跨图事务全部由 Go 在 20 Hz 单写入者 Tick 内结算；Godot 只提交意图（`navigate` / `nav_cancel` / `travel` / 背包使用卷轴）并绘制服务端返回的路径与事件。
- **数据驱动、稳定 ID**：世界/大陆/地图/区域/传送阵/POI 均以内容 ID 命名（`world.*`、`continent.*`、`map.*`、`region.*`、`waypoint.*`、`poi.<kind>.<slug>`），由 `shared/schemas/atlas.schema.json` 与 `build_maps.py` 校验引用、范围、可行走性与重叠。
- **单一数据源**：`apps/client/generated/maps.json` 的 `atlas` 一节同时驱动小地图覆盖层与大地图三层、列表、详情与规则预览；不允许客户端硬编码地图名、POI 或传送阵。
- **显式状态归属**：寻路意图（`player.nav`）与自动战斗一样是**在线连接内存状态**，不持久化；传送阵解锁、城镇绑定、冷却就绪时间、一次性旅行补给领取标记进入 `progress_state` JSONB（Schema v9 无迁移）；位置/地图/战斗清空/`settlement_audit` 随既有检查点事务提交。
- **可读与可预期**：所有拒绝先在前端预判为禁用原因或 toast，服务端仍二次校验并回传 `denied.reason`；按钮/筛选/标记同时使用颜色、图标与中文文字；低档画质关闭阴影与脉冲但保留全部信息。
- **可扩展而不复杂**：不引入独立地图/寻路/匹配服务、脚本引擎或新表；新地图只更新内容源、atlas 与资产，编译/测试/运行时自动覆盖。

## 3. 体验流程

### 3.1 探索循环

1. 进入任意地图，右上圆形小地图显示 16 m 半径范围内的地形、自身朝向、NPC/传送门/传送阵、怪物/BOSS、同行者、任务目标与当前区域牌；下方条带显示地图短名与取整坐标。
2. 点击小地图（或 `M`）展开 936×516「月陨舆图」；顶部可切换 地图 / 大陆 / 世界 三层，右上「坐标查询」打开数字键盘，关闭按钮或 `Esc` 收起。
3. 在地图层可直接点图或点 POI/标记：下方详情卡显示名称、类型、说明、坐标、距离/路线/消耗/解锁状态，并按对象给出 1–3 个动作（寻路、定点传送、标记/删除标记、进入传送门等）。
4. 发起寻路后服务端返回 `nav_path`：大地图绘制发光折线，小地图绘制折线/首段方向箭头（跨图时指向下一传送门），底部状态显示「寻路中」或「寻路 · 目标地图」。到达、取消、手动摇杆/普攻/技能/交互/拾取/传送/自动战斗、死亡、眩晕、断连均清理寻路。
5. 传送通过地图工具栏「回城 / 随机 / 传送阵」列表、POI 详情动作，或行囊里使用回城/随机卷轴触发；跨图成功后以「传送 · …」「抵达 · …」横幅、浮字与音效确认，并自动续接未完成的跨图寻路目标。

### 3.2 失败与边界反馈

- 客户端先按同源规则给出禁用态与原因（等级不足、冷却中、未点亮、战斗中、禁传区域、安全区不可随机、此处不可用等）；服务端返回 `denied.reason` 后统一映射为中文浮字、toast 与日志，不在客户端自行判定成功。
- 跨图传送提交前被阻塞或服务中断时数据库保持源图，客户端重连按最后检查点恢复并显示中断提示；提交后丢失 transfer 文本帧时客户端以本地 `pending_travel` 回退显示「传送 · …」与抵达信息。
- 不可达坐标、被占领落点、目标地图未托管、槽位已满、缺少卷轴/金币、冷却/战斗锁定等均有明确拒绝且不扣资源。

## 4. 统一地图数据架构

### 4.1 源数据与 Schema

`content/atlas/atlas.json` 是唯一地图目录与旅行规则源（由 `tools/content_pipeline/generate_atlas_content.py` 从地图/传送门/战斗源确定性派生，也可手工维护后重生成）：

| 顶层键 | 内容 | 关键约束（`shared/schemas/atlas.schema.json`） |
| --- | --- | --- |
| `world` | 世界 ID/显示名/简介/世界图；`continents[]`（ID、名、摘要、accent、归一化 rect、美术、顺序、`open/locked`）；`links[]`（大陆航路标签） | 1–6 大陆；ID 前缀 `continent.`；links 引用存在且不自环 |
| `maps` | 每张地图的 `continent`、`category`（`city/wild/dungeon/outpost/test`）、可选 `hidden`、`group/layer/layers`、`short_name`、`summary`、`recommended_level`、`rect`、可选 `forbid`、`regions[]` | 必须与已编译地图集合完全一致；同 group 层数一致且从 1 连续；rect 在 0–1 画布内；region 多边形 3–32 点且在地图边界内；ID 前缀 `region.`；`forbid` 仅 `town/random/waypoint` |
| `waypoints` | `id`、`map`、`display_name`、`summary`、`position_xz`、`radius_m`（1.2–3.2）、`unlock{initial,visit,level}`、`order` | 1–32 个；踩点必须在安全区可行走地面、不压阻挡体/传送门/NPC/出生点 1.5 m；地图必须存在 layout |
| `travel` | `combat_lock_ticks`（0–600）；`modes.waypoint/town/random`：显示名、摘要、图标、金币、`cross_continent_gold`、卷轴 `item/item_count`、冷却 Tick、是否禁传区受阻；random 另含 `allow_categories`、`forbid_safe_zone`、`min_distance_m`（4–80） | 模式至少有一种成本；卷轴必须存在于成长物品表且 `item_count≥1`；跨大陆金币 ≥ 本地金币；随机模式必须声明允许类别 |

当前内容：1 个世界「月陨之境」、3 个大陆（烬月大陆 open、霜陨北境 open、沉星海 locked）、26 张地图（22 第一大陆 + 旧夜幕灰烬古道/烬冠圣所 + Phase0 测试图 + 新 `map.frostfall_outpost`）、8 个传送阵、3 种旅行模式；`frostfall_outpost`（72×56 m，安全营地，`category=outpost`，Lv5–12 推荐，界门 `portal.outpost_to_city` 返回余烬月城）作为跨大陆接入样板。

### 4.2 编译双视图

`build_maps.py --atlas content/atlas` 在 `load_atlas_content` 中：

1. 校验 Schema、地图覆盖、层级连续、区域范围、传送阵可行走/安全区/避让、旅行模式成本与物品引用。
2. 生成 **客户端公开视图** `client["atlas"]`：`world`、`maps`（含 regions/rect/summary 等展示数据）、`waypoints`、`travel`、`pois[map_id]`。
3. 生成 **服务端规则视图** `server["atlas"]`：`continents`、`maps`（仅 `continent/category/group/layer/layers/regions/forbid/hidden`）、`waypoints`、`travel`；不发送展示文案、rect、POI 或 world 美术。
4. POI 由地图 layout、NPC、传送门、传送阵、战斗槽与地标派生并稳定排序（waypoint → npc → portal → boss → monster → landmark）：
   - `poi.npc.*`：服务、任务数、交互半径；`poi.portal.*`：目标图/目标名/等级门；`poi.waypoint.*`：解锁、顺序、大陆；`poi.boss.*`：领主名单、游荡点、是否游荡；`poi.monster.*`：据点怪物名与数量；`poi.landmark.*`：地标中文类型（`LANDMARK_KIND_LABELS` 25 类，如 `fountain=月泉`、`portal_court=传送庭`、`keep=主堡`）。
5. 两端视图进入内容指纹；客户端 `apps/client/generated/maps.json` 与服务端 `build/server-content/maps.json` 同步重建（当前 `content_version=c1c1f2a265e13f197748917bde3f17cdc0054f71ff20914ba16cc994293d8d1a`）。

### 4.3 区域与禁传区

`generate_atlas_content.py` 为每张地图自动生成区域：BOSS 场地（`region.<slug>_lord`，默认 `forbid=["town","random","waypoint"]`）、安全区（按类别命名）、地标圆形区域（半径 `max(radius+4, 6)`，跳过路牌/战旗/炉火/铁砧/骸骨堆/帐篷等杂物），上限 12 个；无区域时回退整图 `region.<slug>_field`。区域同时用于小地图区域牌、图内命名、详情中的区域显示与服务端 `inNoTeleportZone` 判定（点落入任一带对应 mode 的 `forbid` 区域即拒绝 `no_teleport_zone`）。当前所有 BOSS 祭坛/领主场地禁传；安全区不禁止定点/回城，但随机传送以 `forbid_safe_zone` 拒绝。

### 4.4 坐标换算

- 地图世界坐标 XZ（米，地图中心为原点）通过布局 `minimap{meters_per_px, origin_px, width_px, height_px}` 映射为地图 UV：`u = 0.5 + x / (width*mpp)`，`v = 0.5 + z / (height*mpp)`；反向为 `world = (uv-0.5) * size_m`。`MapData.map_bounds/world_to_map_uv/map_uv_to_world` 为唯一实现。
- 大陆层：`continent_uv = rect.xy + map_uv * rect.zw`；世界层：`world_uv = continent.rect.xy + continent_uv * continent.rect.zw`；一层比一层嵌套，支持任意层点击/节点选中与从世界/大陆预览地图。
- 小地图雷达不经过 UV：以自身当前位置为圆心、`MINIMAP_RANGE_M=16 m` 半径对底图做圆形局部采样，再按米制叠加标记；因此小地图与大地图在同一坐标下必然一致。

## 5. 服务端权威设计

### 5.1 导航（`apps/server/nav.go`）

- **网格与 A***：复用 `automation.go` 的 0.5 m 导航网格与 `pf.findPath`；起点/目标必须有限，目标在阻挡上时 `planNavPath` 搜索 2 m 内最近可行走格；路径经 `smoothNavPath` 逐段直线采样做视线平滑。
- **状态** `navState`（`player.nav`，不持久化）：`path/index/targetMap/targetX/targetZ/portalID/mode(route)/lastX/lastZ/best/stuck/side/repaths/seq`。
- **单地图寻路** `applyNavigate(targetMap=="", x, z)`：校验存活/非转移/非施法/非眩晕/非决斗；若自动战斗中按手动接管关闭；清旧路径；A* 成功则设置 `mode="walk"`，发 `navigate reason=started` 与 `nav_path reason=start`，快照本人 `nav:{target_map?,x,z}`。
- **跨地图寻路**：`planPortalRoute(targetMap, level)` 在 `realmHub.portalsByMap()` 上按等级门做 BFS，得到最短传送门跳数 `route:[{map,portal,target_map}]`，区分 `portal_unavailable` 与 `level_too_low`；首段走向首个传送门，`mode="portal"`；进入传送门半径减 0.12 m 余量后自动调用既有 `applyPortal`（同一检查点/槽位预占/审计事务），客户端重新取票进入下一图；新图恢复时 `_resume_pending_nav` 续接剩余目标（多跳依次重复）。
- **Tick 驱动** `driveNav`：每 Tick 对每在线导航玩家写 `p.dx/p.dz` 走既有碰撞圆滑动；距节点 ≤0.32 m 推进；到达终点发 `navigate reason=arrived` 并清空；引擎/传送门路径耗尽时重寻或 `failNav`（`navigate unreachable` + `denied unreachable`）。
- **卡位/重寻**：若距当前节点最小距离连续 10 Tick 无改善（容差 0.02 m）则重寻（最多 5 次，交换侧移方向），3 Tick 起先以 0.4 直向 + 0.95 侧向混合绕开移动玩家/怪物站位圈；每次重寻发送 `nav_path reason=repath` 新 `seq`。
- **打断/终止**：`navTakeoverAction` 对 `attack/skill/interact/pickup/portal/duel/travel/auto` 先 `stopNav("manual")`；移动输入清导航（`manual`）；`nav_cancel` → `cancelled`；死亡 `dead`；眩晕 `stunned`；断连/转移静默清空；传送 `executeTravelPlan` 清空；自动战斗开启接管。客户端收到终态事件后清理 `nav_active/nav_path/nav_goal`。
- **路径消息** `{"type":"nav_path","seq","map_id","target_map","x","z","path":[[x,z]...],"route":[...],"reason":"start|repath"}` 走连接 `route` 有界队列（满则丢弃，等待下次重寻/快照），坐标保留 2 位小数。

### 5.2 传送（`apps/server/travel.go`）

`checkTravel(p, f, mode, waypointID, viaItem)` 先完成全部校验再返回 `travelPlan`，任一拒绝不修改金币/卷轴/位置/冷却：

**通用校验顺序**

1. 运行环境/atlas/战斗/成长可用 → `travel_unavailable`
2. 存活 `dead`、转移中 `busy`、挥击中 `casting`、眩晕 `stunned`、决斗 `duel_active`、拾取在途 `busy`
3. 战斗锁定：距 `lastCombatAt` 小于 `combat_lock_ticks×50 ms`（当前 100 Tick = 5 s）→ `in_combat`
4. 共享冷却：`travelReadyAt > now` → `travel_cooldown`

**模式规则**

| 模式 | 目标 | 校验 | 成本（`atlas.travel.modes`） | 冷却 |
| --- | --- | --- | --- | --- |
| `waypoint` 定点传送 | 已解锁传送阵的地图与坐标 | `unknown_waypoint`；禁传区 `no_teleport_zone`；`waypoint_locked`；`level_too_low`；目标图已托管且合法（跨图需票据模式与 hub 支持） | 优先消耗卷轴（当前无）；否则金币 20，跨大陆 45；不足 `travel_cost` | 200 Tick（10 s） |
| `town` 回城 | `town_bind`（最近驻留的城镇：位于城市/哨站则更新为该图）的出生点 | 禁传区 `no_teleport_zone`；目标未托管 `portal_unavailable` | 背包有回城卷轴则优先消耗 1 张（`item.return_scroll`），否则金币 25 | 600 Tick（30 s） |
| `random` 随机传送 | 当前地图随机合法落点 | 地图类别必须在 `allow_categories`（当前仅 `wild`），否则 `mode_forbidden`；禁传区 `no_teleport_zone`；安全区内 `forbid_safe_zone`；无候选 `no_landing` | 优先随机卷轴 1 张（`item.random_scroll`），否则金币 20 | 600 Tick（30 s） |

同图传送要求目标落点可站立（`portal_unavailable`）；跨图预占目标槽位失败返回 `portal_unavailable` 并**退还**已扣成本、清冷却。

**随机落点安全**：`randomLandingCandidates` 以 2 m 步长遍历 0.5 m 导航网格，要求可行走、不在安全区、不在禁传区，并排除所有战斗出生点与游荡点周围危险圈：普通怪 `max(aggro+4, 7.5) m`、BOSS `12.5 m`，以及当前怪物巢位 7.5 m；`pickRandomLanding` 再要求距当前位置 ≥ `min_distance_m`（18 m，最多 48 次尝试）且可站立。候选按实例缓存。这修复了早期验收中随机落到高阶怪群/BOSS 巡游路径导致立刻阵亡的问题；`travel_test.go` 重复随机 8 次断言落点与所有出生/游荡点保持安全距离，端到端在野外安全等待 30 s 断言 `hurt=0`。

**执行与事务**：`executeTravelPlan` 按计划扣卷轴或金币，写入 `travelReadyAt = now + cooldown_ticks×50 ms`，清移动/攻击/寻路/自动战斗并 `f.version++`；发 `travel` 事件（`reason=mode`、`waypoint`、`x/z`、`gold`、`item/count`）。

- **同图**：立即写权威坐标并追加 `settlement_audit(kind="travel", detail{mode,waypoint,map,x,z,gold,item,item_count,from_map,tick})`，随下一检查点事务提交。
- **跨图**：复用 Phase 7 `hub.reserveTransfer` 预占目标槽位，设置 `p.transferring{PortalID=waypointID||"travel."+mode, TargetMapID, X, Z, Mode, WaypointID}`；`world.go` 检查点事务提交角色地图/坐标、清空源图战斗、检查点 `map_id` 与 `settlement_audit(kind="transfer")`（带 `mode/waypoint`），提交成功后 `completeTransfer` 向连接发送 `{"type":"transfer","map_id","portal","mode"?,"waypoint"?}`，等待 35 ms 后以正常关闭原因 `transfer` 关闭，避免 Godot 同一轮询吞掉关闭前的文本帧；客户端重新取票进入目标图。提交前中断则数据库保持源图。

**城镇绑定**：`townBindMap` 在城市/哨站类地图时返回当前地图并在 `syncTravelState` 中写 `town_bind`，否则沿用已保存绑定（默认 `map.embermoon_city`），使回城卷轴与 NPC 向导都符合“返回最近驻留城镇”。

**解锁**：`syncTravelState` 每 Tick 轻量检查：`initial` 直接解锁；`visit` 仅在身处对应地图且距传送阵 `radius_m` 内解锁；`!visit` 达到等级自动结契（`waypoint.frostfall_outpost` Lv5 自动解锁）；新解锁写入 `progress.waypoints` 并发 `waypoint reason=unlocked`（其中 `visit` 且需等级的传送阵需同时满足到访与等级）。旅行导引 NPC `npc.wayfinder` 提供一次性旅行补给（回城×2、随机×2，标记 `travel_kit_claimed`，重复交谈 `talk reason=wayfarer_done`），避免新手资源门槛导致无法体验传送。

### 5.3 卷轴使用

`item.return_scroll` / `item.random_scroll` 定义 `use.travel="town"|"random"`。`inventory.go` 校验 `use.travel` 后走 `checkTravel(..., viaItem=true)`：只校验存活/状态/冷却/禁传/安全区/落点等，**不额外扣金币**，物品扣除由既有幂等 `use` 动作（`request_id` + `inventory_ops`）完成；传送失败不扣卷轴并返回拒绝原因。

### 5.4 持久化、审计与协议

- **JSONB（Schema v9，无迁移）**：`progress_state` 新增 `waypoints[]`、`town_bind`、`travel_ready_at_ms`、`travel_kit_claimed`；`restoreProgress` 校验传送阵前缀/去重/上限、冷却范围并兼容旧档。跨图时地图/位置仍走 `characters.map_id` 与检查点事务。
- **审计**：同图传送写 `settlement_audit(kind="travel")`；跨图写既有 `kind="transfer"` 并附加 `mode/waypoint` 字段；Portal 自动寻路仍使用原 `kind="transfer"`。
- **协议 2 仅加法**：
  - 动作：`navigate{target_map?,x,z}`（字段闭包严格，互斥其他动作字段）、`nav_cancel`（无附加字段）、`travel{mode, waypoint_id?}`（`mode ∈ waypoint/town/random`，waypoint 必带合法 ID，其余禁止）。
  - 服务端消息：`nav_path`（新类型，带严格解析、序号单调、坐标范围/有限性/点数限制校验）；`transfer` 增加可选 `mode/waypoint`。
  - 快照本人 `combat.players[]`：`nav:{target_map?,x,z}`（目标权威展示）、`travel_cd`（剩余 Tick）；成长 `waypoints[]/town_bind`。
  - 事件：`navigate`（`reason=started/arrived/cancelled/manual/dead/stunned/unreachable/repath`）、`travel`（`reason=mode`, `waypoint`, `x/z/gold/item/count`）、`waypoint`（`reason=unlocked`, `waypoint`, `x/z`）；拒绝原因新增 `travel_unavailable/in_combat/travel_cooldown/unknown_waypoint/no_teleport_zone/waypoint_locked/level_too_low/travel_cost/missing_item/mode_forbidden/forbid_safe_zone/no_landing/unknown_travel_mode/busy/duel_active/portal_unavailable/unreachable` 等。
- **配置校验**：`validateAtlasRules` 在服务端启动时再次验证 atlas（ID、地图引用、传送阵位置/安全区、模式成本/物品/类别/距离），防止内容错误进入运行时；`TestValidateAtlas*`/`TestRealAtlas*` 锁定。

## 6. 客户端架构

### 6.1 数据与标记（共享源）

- `apps/client/map/map_data.gd`（RefCounted，781 行）：加载 `maps.json` 的 `atlas`、`portals`、`npcs`、`quests`、`combat`、`growth` 等；提供地图/大陆/世界查询、坐标换算（§4.4）、区域与禁传判断、传送阵与解锁提示（区分首次到访/等级/自动结契）、`plan_route` 客户端预判跨图链路、`travel_cost_preview/travel_rule_preview`（卷轴优先/金币/跨大陆/冷却展示）、POI/传送门/区域查询。`_target_spawn` 对无传送阵地图回退布局 `spawn` 锚点（修复多层副本寻路终点）。
- `apps/client/map/map_markers.gd`（160 行）：统一小地图与大地图的标记词汇/颜色/图标/筛选（npc 金、monster 橙红、boss 深红、portal 青绿、waypoint 翠绿、landmark 骨白、quest 金、pin 天蓝、player 青、teammate 天蓝）；`build_markers` 合并静态 POI 与实时状态（活动怪物、同行者 `remotes`、任务目标、个人标记）。当前没有组队系统，因此“队友”以同图在线同行者（`remotes`，标签「同行者」）呈现。
- 个人标记存于 `MapPanel` 静态数组（最多 24 个，跨开关保留，会话内有效，不持久化/不跨设备）。

### 6.2 大地图面板（`apps/client/combat/map_panel.gd`，2760 行）

- 自绘 Control，设计基准 936×516，按安全区 `min(1, min(safe_w/948, safe_h/528))` 居中缩放，命中矩形与字号同步；全屏暗角遮罩，打开时 HUD 隐藏战斗输入、清空摇杆/攻击，`M`/`Esc`/关闭按钮关闭，死亡/离线/转图自动关闭。
- **布局**（设计坐标）：顶部标题「月陨舆图 · 世界名」、三页签（168/250/332 起 78×28）、坐标查询 96×30、关闭 38×30；左侧地图视口 12,48 640×414，底部工具栏：坐标+区域 150×38、缩小/放大/定位/停止寻路 36–40 px、回城/随机 60×36（两步 3 s 确认）、传送阵列表 66×36、寻路状态 120×36；右侧 264 宽：筛选面板 2 行 7 枚 chip（全部/NPC/首领/入口 与 怪物/传送阵/地标，兼作图例，金框高亮/文字），列表 264×176（5 行×28，可上下翻页/滚动，随选中自动滚动），详情 264×220 + 底部 3 个动作按钮（78/78/82×32）。
- **三层地图**：
  - 地图层：底图为同源 `minimap_<slug>.png`（缺图时按 `map.fallback` 程序化绘制可行走区/边界），叠加区域多边形（安全区青绿、禁传区橙红斜纹、普通区域淡金；选中/追踪区域加强）、POI 静态标记 + 实时怪物/同行者/任务/标记/自身箭头、寻路折线与目标脉冲、坐标光标；缩放 1–6×（滚轮、双指捏合、按钮），单指拖拽平移，点空白处放置坐标光标并显示坐标/区域与「寻路到此/标记」。
  - 大陆层：`continent_*.png` 底图 + 地图节点（按 `rect` 定位，名称/类别/推荐等级/探索状态/当前位置环，锁定大陆压暗并提示），点节点选中，可「查看地图/寻路前往/定点传送」；支持缩放/拖拽/定位。
  - 世界层：`world_map.png` 底图 + 三大陆节点 + 航路连线与标签；锁定大陆（沉星海）仅展示不可进入；可进入大陆并选中查看其地图概览。
- **详情与动作**：`_selection` 统一产出详情结构（图标/色调/标题/副标题/摘要/行文本/动作）；不同类型动作：NPC 显示职能/任务数/坐标 + 寻路/标记；传送阵显示已点亮或未点亮提示、消耗预览、跨大陆标记、坐标 + 寻路/定点传送/标记（等级/冷却/战斗锁定/禁传/未解锁为禁用态并给出中文原因）；入口显示目标/等级门/路线段数 + 「前往目标地图」（跨图寻路到目标传送阵/入口）+ 寻路入口 + 标记；BOSS/怪物显示出没名单与禁传提示；地图节点显示大陆/传送阵/路线 + 查看地图/寻路/定点传送；坐标光标显示区域/坐标 + 寻路到此/标记；标记显示坐标 + 寻路/删除。
- **坐标查询**：打开 300×356 数字键盘（X/Z 两字段，顶部显示当前地图，16 键：0–9、退格、清空、切换字段、`-`、`.`、确认）；输入实时校验有限数/范围/是否在本图可寻路；非法或越界以 toast + 音效反馈并停留在键盘，确认后放置坐标光标、聚焦该点并关闭键盘，可继续「寻路到此/标记」。
- **反馈**：面板内 toast 2.4 s、动作两步确认 3 s、选中金边/脉冲、POI 悬停/点击音效 `map_open/map_close/map_tab/map_pin` 与既有 `tap/cancel/ready`；所有 toast/键盘绘制在裁剪子画布之后以 `-view.position` 恢复画布变换，保证居中且不被裁切（验收中修复的实际视觉缺陷）。
- **标签防重叠**：地图层先收集已放置图标矩形，再按重要度/选中/缩放阈值放置标签（选中始终显示；waypoint/portal/boss/quest/pin 在 zoom≥1.35 或选中时显示；npc 仅 zoom≥1.35；地标中文/普通在 zoom≥1.35），文本宽度按中英文字宽估算并避让已占矩形；选中项标签置顶；避免主城与传送庭等密集区标签重叠。
- **低档**：`UI.reduced_effects` 下关闭阴影与脉冲动画，保留地形、图标、路线、文字与所有状态反馈；键盘与 toast 仍显示。

### 6.3 常驻小地图（`combat_hud.gd`）

- 右上 103×114 组：94 px 圆形雷达（`map_base` 皮肤、金边、N 北标）+ 底部 103×18 条（地图短名最多 8 字宽、右侧坐标 `x,z`、chevron 展开提示）；点击整组或 `M` 打开大地图。
- 雷达：16 m 圆形采样真实底图（限制边缘不越界）、区域胶囊（最多 7 字宽）、自身朝向箭头（青绿）、掉落品质印、传送门（青绿/范围内金）、NPC（金点，可交互任务脉冲环）、传送阵菱形（已点亮青绿/未点亮灰）、怪物（红点，选中/首领更大 + 首领环）、同行者蓝点环、任务目标金色菱形、个人标记、寻路折线（青绿 1.8 px 带黑描边）与终点脉冲；寻路目标在雷达外时显示金色边缘三角箭头，跨地图时取 `nav_path.route[0].portal` 位置换算方向，因此多跳寻路在小地图始终指向下一道传送门。
- 大数字/密集标记裁剪在雷达内；导航未激活时不绘制/不响应路径（修复寻路结束后残留线）。

### 6.4 舞台与网络衔接（`combat_stage.gd` / `world_connection.gd` / `online_world.gd`）

- `WorldConnection`：新增 `request_navigate(target_map,x,z)`、`request_nav_cancel()`、`request_travel(mode,waypoint_id)`；解析并严格校验 `nav_path`、`transfer` 可选字段、快照本人 `nav/travel_cd`、成长 `waypoints/town_bind`、事件 `navigate/travel/waypoint`；维护 `nav_goal`（跨图续接目标）、`nav_path`（只接受更高 `seq`）、`transfer_arrival_pending`（welcome 紧接 `transfer_pending` 时置位）、`pending_travel`（本地旅行意图，用于丢失 transfer 帧时回退展示）；提供 `take_transfer_arrival/take_transfer_notice/take_pending_travel/clear_pending_travel/clear_nav_path`。断线/拒绝时清空临时状态。
- `CombatStage`：地图就绪后构建 `top_state`（自身坐标/朝向/区域、怪物、同行者、掉落、任务目标、解锁传送阵、冷却、寻路状态、pins）推送 HUD；传送阵世界节点（双层青绿/金环 shader，未解锁灰、已解锁脉冲）与传送阵解锁横幅/浮字/音效；`_on_travel_requested` 发起 `travel`，`_on_navigate_requested` 发起 `navigate`；拒绝事件映射 `UI.denial_text`，旅行拒绝清 `pending_travel`，导航拒绝清导航目标/路径；`_handle_transfer_arrival` 在进入新图后读取 transfer 通知（或 `pending_travel` 回退）显示「传送 · 定点传送/回城/…」「抵达 · 地图名」+ `travel_cast/travel_arrive` 音效；同图旅行清 `pending_travel`；`_resume_pending_nav` 在新图自动续接未完成目标（多跳逐段）。
- `CombatAudio` 运行时音效扩至 59 条，新增 10 条地图/旅行 UI 音：`ui.map_open/close/tab/pin`、`ui.nav_start/cancel/arrive`、`ui.travel_cast/arrive`、`ui.waypoint_unlock`（程序化合成、确定性、写入 `production/art/audio/audio.json` 与运行时清单）。

## 7. 规则与数值总表

### 7.1 传送阵（8）

| ID | 地图 | 位置 | 解锁条件 | 说明 |
| --- | --- | --- | --- | --- |
| `waypoint.embermoon_city` | 余烬月城 | (-14,14) | 初始 | 月泉传送阵 |
| `waypoint.embermoon_wilds` | 余烬边关 | (-52,5) | 首次到访（无等级） | 边关传送阵 |
| `waypoint.bonecrypt` | 蚀骸墓窟 1 层 | 入口营地自动落入 | 到访 + Lv3 | 墓窟入口阵 |
| `waypoint.drowned_mire` | 蚀骨深渊 1 层（碎骨环谷） | 入口营地 | 到访 + Lv6 | 深渊入口阵 |
| `waypoint.cinder_forge` | 熔脊深坑 1 层（矿轨环坑） | 入口营地 | 到访 + Lv10 | 深坑入口阵 |
| `waypoint.frostcrow_keep` | 霜鸦冰堡 1 层（雪岭哨道） | 入口营地 | 到访 + Lv13 | 冰堡入口阵 |
| `waypoint.abyssal_moonwell` | 月蚀圣陵 1 层（星盘前庭） | 入口营地 | 到访 + Lv16 | 圣陵入口阵 |
| `waypoint.frostfall_outpost` | 凛风哨站 | (-10,4) | Lv5 自动结契（无需到访） | 凛风界阵，跨大陆目标 |

### 7.2 旅行模式与限制

| 模式 | 金币（无卷轴时） | 卷轴（优先） | 冷却 | 禁传区 | 其他限制 |
| --- | --- | --- | --- | --- | --- |
| `waypoint` | 20 / 跨大陆 45 | 无 | 200 Tick（10 s） | 禁止 | 需已点亮 + 等级达标；跨图需目标图托管槽位 |
| `town` | 25 | 回城卷轴×1 | 600 Tick（30 s） | 禁止 | 回到最近驻留城镇出生点 |
| `random` | 20 | 随机卷轴×1 | 600 Tick（30 s） | 禁止 | 仅 `wild` 类别；安全区禁止；距离 ≥18 m；避开怪物/BOSS 危险圈 |

通用：战斗锁定 100 Tick（5 s，自最近受伤/出手起）；跨所有模式共享冷却；死亡/眩晕/施法/拾取/决斗/转移中不可传送；旧档缺省无传送阵/冷却/绑定按默认城市初始化（城市初始传送阵由 `initial` 自动补发）。

## 8. 视觉与交互规范

- **语言**：延续暗黑锻铁/暗金描边/骨白纸色/青绿强调的「夜幕」HUD 与 936×516 面板体系；地图底色 `#0a0f15`，面板 `#14131a`，边框 `UI.BRASS`，高亮/选中 `UI.GOLD`，青绿 `UI.TEAL`，警告橙 `#ffb45c`，敌对红、任务金、标记蓝；状态从不只靠颜色（文字、图标、图形、禁用原因并用）。
- **地图美术**：原创程序化大陆/世界底图（`atlas_art.py`：确定性地形噪声、浮雕阴影、海岸线、等高/山脊、森林、河流、雾气、经纬/罗盘纹饰；840×630 大陆、1000×620 世界），暗色低饱和底图保证 POI 与路线高对比；每张地图小地图/场景仍由 `minimap.py` 与地图布局同源生成（含新哨站 `minimap_frostfall_outpost.png` 与场景样式）。
- **图标**：27 个原创确定性 SVG（`atlas_icons.py`，128×128 视框、统一深铜底/金青描边，`apps/client/combat/icons/map/`：npc/monster/boss/portal/waypoint/landmark/quest/player/pin/locate/zoom/layer/travel/nav/close/lock/filter/compass/chest 等）+ 回城/随机卷轴物品图标（`icons/items/return_scroll.svg`、`random_scroll.svg`）；无外部素材。
- **触控**：面板在 960×540 下完整显示；按钮最小 36–40 px 高，动作按钮 78×32；列表行 26 px、筛选 chip 高 20（横屏多项目标）；数字键盘 5×4 网格、单键约 56×48；拖拽阈值 6 px 区分点按/平移，双指缩放；所有交互经真实触摸事件路径在端到端中验证（`travel_smoke.gd` 使用 InputEventScreenTouch 等真实输入注入）。
- **动态与降级**：路线虚线流动/终点脉冲/选中环/解锁节点呼吸；低档关闭阴影与脉冲，不改变布局与数据；世界内传送阵节点在低档同样保留双层环与状态色。
- **无障碍/可读性**：中文字体系统 Noto Sans CJK SC，面板正文 8–10 px、标题 16 px、标题粗描边；重要名字/坐标 > 世界背景时加底板/描边；所有拒绝原因有中文文案（`UI.denial_text`）与浮字/toast；`M`/`Esc` 键盘可达；标记上限 24 并给出“标记数量已达上限”禁用原因。

## 9. 资产与可复现输出

| 类别 | 源与生成 | 输出 | 体积 |
| --- | --- | --- | --- |
| 地图目录 | `content/atlas/atlas.json` + `generate_atlas_content.py` | 编译进两端 `maps.json`（atlas 节） | atlas 源 88,199 B |
| 大陆/世界底图 | `tools/content_pipeline/atlas_art.py`（纯标准库确定性 PNG） | `apps/client/generated/atlas_art/{world_map,continent_embermoon,continent_frostfall,continent_drowned}.png` | 1,614,024 B（4 张） |
| 地图/卷轴图标 | `tools/content_pipeline/atlas_icons.py` | `apps/client/combat/icons/map/*.svg`（27）+ `icons/items/{return,random}_scroll.svg` | 32,652 B（27 张）+ 卷轴图标 |
| UI 音效 | `production/art/audio/build_sound.py` + `audio.json` | 10 条新 WAV（22,050 Hz/16-bit 单声道程序化）与运行时清单 | 119,068 B |
| 新地图内容 | `content/maps|combat|growth/npcs|portals|items` + `production/art/maps/frostfall_outpost.json` + 生成器 | `frostfall_outpost` 场景 GLB/小地图/样式及 38 条第一大陆传送门（含 `portal.outpost_to_city`） | 场景/小地图由 `make content` 重建 |

所有产物可通过 `make content`/`atlas_icons.py`/`atlas_art.py` 从源逐字节重建；音频测试核对确定性；图标/底图均原创程序生成，不依赖外部下载（网络受限环境下可完整复现）。

## 10. 新地图接入规范（Onboarding Guide）

新增一张可探索、可传送、可寻路的地图**不需要修改任何逐地图代码**，按以下顺序提供数据与资产：

### 10.1 内容源（必需）

1. **地图** `content/maps/<slug>.json`：合法 `layout`（`kind` 与 `atlas.category` 对应：`city/outpost/wild/dungeon/test`；`safe_zone`、`walkable_areas`、`blockers`、`spawn_xz_m`、`minimap` 尺寸/原点/`meters_per_px`/朝向锚点、`slots`/`landmarks` 等）；`bounds_m`；`interest_radius_m: 8`。`kind=city` 同时用于 `city`/`outpost` 两类 atlas 类别。
2. **战斗/成长** `content/combat/<slug>.json`、`content/growth/<slug>.json`（安全城可 `monsters:{}`、`safe:true`；野外/副本填怪物、掉落、等级等；成长引用已有物品或新增物品定义）。
3. **传送门**（可选）`content/portals/<name>.json`：`map/display_name/position_xz(安全区可行走)/radius_m/target_map/target_spawn_xz/min_level`；双向地图需两条。
4. **NPC/任务/物品**（可选）：NPC 引用存在资产、位于安全区可行走且避开阻挡/传送阵/传送门；旅行功能 NPC 用 `service:"travel"`；卷轴类物品用 `use.travel:"town"|"random"`（Schema 已支持）。
5. **场景美术**：在 `production/art/maps/<slug>.json` 定义风格参数，运行 `make content` 由 `map_scene.py`/`minimap.py` 生成场景 GLB、样式与同源小地图 PNG（新区域先确保样式配置键存在；也可复用既有主题）。

### 10.2 地图目录（Atlas）

6. 在 `content/atlas/atlas.json`（或 `generate_atlas_content.py` 的 `MAP_HINTS`/`WAYPOINTS`/`TRAVEL`，推荐改生成器后重生成，保持可复现）登记：
   - `maps.<map_id>`：`continent`、`category`、`group/layer/layers`（副本多层需从 1 连续且层数一致，如 `bonecrypt` 2 层）、`short_name`、`summary`、`recommended_level`、`rect`（大陆画布归一化位置，避免与其它图重叠）、`regions[]`（至少安全区；BOSS 场地加 `forbid:["town","random","waypoint"]`；可增命名区域）、可选 `hidden`（测试图必须 hidden）。
   - 若新增大陆：在 `world.continents` 添加 `id/display_name/summary/accent/rect/art/order/status`，并在 `world.links` 增加与既有大陆的航路；`continuity` 必须提供对应 `atlas_art` 底图（可扩展 `atlas_art.py` 调色板）或复用同源生成脚本。
   - `waypoints[]`：只能放在安全区可行走地面、不压阻挡/传送门/NPC/出生点 1.5 m、距其他传送阵 ≥2 m；设定 `unlock{initial,visit,level}` 与 `order`。
   - `travel.modes` 如无新规则无需改；新类别/成本/冷却/禁传策略只改 `atlas.json` 的 `travel` 即可（服务端与客户端自动读取）。
7. 若新增旅行相关物品/NPC，更新 `content/items`、`content/npcs` 与 Schema 校验；第一大陆工具链的 `MAP_IDS`（`tools/*/check.py`、`tools/travel/check.py` 的 `MAP_IDS`）按需加入新图，保证服务端 `-maps` 托管。
8. 重新编译内容：`make content`（或内容只改 atlas 时直接 `python tools/content_pipeline/build_maps.py --atlas content/atlas ...` + `sync_runtime.py`）；确认两端 `content_version` 一致，客户端 `--import` 导入新 SVG/PNG/WAV。

### 10.3 校验与验收清单

9. **Schema/引用**：`python -m unittest discover -s tools/content_pipeline -p 'test_atlas_content.py'`（以及 `make content-test`）；`test_build_maps.py` 覆盖非法 rect/区域/传送阵/成本/类别/物品/POI 负例。
10. **服务端规则**：`GOTOOLCHAIN=go1.27.5 go test ./... -run 'TestTravel|TestNavigate|TestCrossMap|TestWaypoint|TestRandom|TestWayfinder|TestValidAction|TestValidateAtlas|TestRealAtlas' -count=1`；全量 `go test ./... -count=1 -race`。
11. **客户端无头**：`godot --headless --path apps/client -s res://tests/map_smoke.gd`（atlas 数据/坐标/解锁提示/POI/寻路协议/待旅行意图）与 `tests/travel_smoke.gd`（真实 UI 全流程）；`make travel-check` 汇总上述门禁。
12. **端到端**：`make travel-e2e`（真实 PostgreSQL 16 + Go 全 18 图区服 + 双 Godot 客户端，涵盖初始/持久化/重启/低档/双人同行者/43 张标准+4 张低档 960×540 截图）；`make continent-e2e` 与相关系统 e2e（equipment/inventory/character/warrior）确保第一大陆 38 条传送边与新图回归通过。
13. **人工/真机**：至少检查小地图雷达可读性、地图三层缩放/拖拽/键盘、标签不重叠、低档画面与触控热区；记录到评审报告，真机与网络验证按外部验收清单补齐。

> 不需要为新地图写 GDScript 特例：`MapData` 读取 atlas；`MapPanel`/`CombatHud` 通过数据驱动渲染；`CombatStage` 自动生成传送阵节点并读取服务端 `waypoints`；服务端 `atlasRules`/`nav`/`travel` 通用处理。新地图仅在缺少底图时回退程序化区域，不阻塞接入。

## 11. 验收与证据摘要

- 设计/实现/验收报告：[`docs/reports/MAP_TRAVEL_SYSTEM.md`](../../../reports/MAP_TRAVEL_SYSTEM.md)；证据归档 [`docs/reports/travel/`](../../../reports/travel/)（`result.json`、`summary.json`、日志、43 张标准 + 4 张低档截图）。
- `tools/travel/check.py`（`make travel-e2e`）：**PASS 215.75 s**（初始 56.6 s、初始 PostgreSQL 持久化/审计断言、重启恢复 150.0 s、重启持久化/审计断言、低档 pass），双客户端（peer 同行者）+ 真实 UI 输入（小地图点击、拖拽缩放、数字键盘、筛选、列表滚动、两步确认、行囊使用卷轴等）。
- 断言覆盖：初始小地图/大地图三层/筛选/列表/POI 详情/键盘非法与越界/光标/标记/ESC；寻路至引路人领取一次性旅行补给（回城×2、随机×2、`wayfarer_done`）；回收补给换金币后定点传送到主城传送阵（金币 144→124、冷却 198 Tick、审计 `travel`）；同图随机拒绝 `mode_forbidden`、冷却拒绝 `travel_cooldown`、入口 POI 跨图寻路主城→边关（自动进传送门、transfer 通知、抵达横幅/音效、到访解锁 `waypoint.embermoon_wilds`）；摇杆/停止寻路打断（`manual`/`cancelled`）；不可达坐标 `unreachable` 与浮字；等级门 `level_too_low`；并发同行者标记；重启恢复 Lv26/金币124/解锁城+边关+哨站/卷轴 2+2；战斗锁定 `in_combat`、安全区随机 `forbid_safe_zone`；背包使用随机卷轴（金币不变、位移 26.47 m、冷却 594、安全等待 30 s 零受伤）；回城卷轴回城（transfer→主城、卷轴 2→1、金币不变）；跨图寻路主城→墓窟1→墓窟2（2 跳、到访点亮 bonecrypt、抵达入口 [-34,0]）；BOSS 场地禁传 `no_teleport_zone`；跨大陆定点到哨站（金币 124→79、城镇绑定哨站、跨大陆 45 金币文案）；哨站入口 POI 寻路返回主城传送阵；最终定点回哨站（金币 34、冷却 184、解锁集合城/边关/墓窟/哨站）；9 条审计（2 travel + 7 transfer）、检查点地图跨越 bonecrypt_1/2、embermoon_city/wilds、frostfall_outpost；低档恢复。
- 回归：Go 全量 `-race` PASS；内容测试 69 项 + 音频 7 项 PASS；客户端 12 项无头冒烟 PASS；第一大陆 `portals` 38 条与 `smoke` 回归 PASS。
- 性能（Xvfb + Mesa llvmpipe 960×540，软件光栅基线，非真机）：初始 861 帧平均 19.0 fps、P50/P95/P99 50.00/77.16/125.27 ms、峰值 659 draw calls / 126,863 图元、静态内存 176.4 MB/峰值 219.6 MB；重启恢复 2,508 帧平均 17.3 fps、P50/P95/P99 55.56/78.43/127.45 ms、峰值 1,028 draw calls / 158,180 图元；低档 95 帧平均 31.7 fps、P95 118.26 ms、峰值 542 draw calls / 38,569 图元；服务端峰值 RSS 33,280 KiB。大地图面板本身单帧 draw calls 约 217–398（城市/大陆/世界层），低于既有背包/角色面板 615 峰值。

## 12. 已知边界与后续

- **外部调研/真机**：WebSearch/WebFetch 受环境限制，未引用外部网页/素材；触控热区、小屏/刘海、软键盘与真机帧时/发热/PSS 未在真实设备验证，仅 Xvfb + llvmpipe 960×540 基线；`M` 键与双指缩放在桌面模拟，移动端软键盘（目前用游戏内数字键盘规避系统键盘）需真机确认。
- **队伍系统**：当前无组队/好友数据，地图与雷达中的“队友”以同图在线玩家（同行者）表示；正式组队后应接入队伍标记、队友目的地/跟随与队伍传送规则。
- **跨大陆内容**：目前只有 `frostfall_outpost` 一张跨大陆哨站样板与返回主城门户；霜陨北境其余区域、沉星海大陆保持锁定/仅展示，跨大陆更多地图、任务与 PvP/市场规则需后续内容切片。
- **寻路/传送边界**：寻路不穿越未托管服务器或非安全区传送门（跨图链路只规划已编译传送门并检查等级门，实际进入需目标图有空槽）；不持久化寻路/自动移动，不提供离线寻路；断线后以本地目标重发（`nav_goal` 为会话内状态，重连后舞台尝试续接，若客户端进程重启则丢失目标）。大地图缩放/拖拽与标签避让在 960×540 验证，超宽屏/高密度 POI 地图可能需要继续调优。
- **性能与内存**：标准档全程峰值 1,028 draw calls（重启恢复阶段含战斗/面板/地图混合瞬态），地图层高分辨率美术图增加纹理占用；低档短采样 P95 118 ms 受场景切换/面板瞬态影响。未做长时挂机/24 人同屏地图负载专项。
- **美术与审美**：大陆/世界底图、POI 图标与 10 条合成 UI 音效为原创程序化实现，未经过人工美术/声画评审；正式美术替换应保持同源数据、稳定 ID 与低档降级不变。
- **测试缺口**：`tools/travel/check.py` 采用 Lv26 夹具验证高等级解锁与中后期地图（bonecrypt/outpost/禁传区），低等级真实升级链路仍由第一大陆/角色/战士 e2e 回归覆盖；随机落点安全用 8 次服务端重复与 30 s 端到端等待证明，未做全种子穷举；未重跑 `make check` 全量（已重跑 Go 全量、内容/音频、客户端无头、travel e2e、第一大陆 portals/smoke）；未运行真机/真实 WSS/弱网。

## 13. 变更记录

- 2026-12-25：初版落地并验收：统一 atlas 数据模型与双视图编译、8 传送阵/3 旅行模式、服务端 A* 寻路与跨图 BFS/多跳续接、随机落点安全、传送锁定/冷却/禁传/解锁/审计、小地图+三层大地图+数字键盘+标记+筛选/图例/列表/详情、原创底图/27 图标/10 音效、新图 `frostfall_outpost` 与接入规范、完整 e2e 与回归证据。
