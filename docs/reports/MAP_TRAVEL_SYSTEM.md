# 地图、导航与传送系统实现验收报告

2026-12-25 · [设计文档](../design/features/travel/design.md) · [ADR-019](../decisions/README.md) · [实测回执](travel/result.json) · [截图](travel/screenshots/) · [低档截图](travel/screenshots-low/)

## 1. 交付结论

**规划内工程完成；产品负责人验收与外部设备/人工评审待采集。**

在既有 Go 20 Hz 权威服务端、协议 2、PostgreSQL 16 Schema v9 与 Godot 4.7.2 上，完整交付统一的地图、导航与传送系统：

- **常驻小地图**：16 m 圆形雷达、地图短名/坐标条、区域胶囊、自身朝向、NPC/传送门/传送阵/怪物/BOSS/同行者/任务/标记/掉落品质印、寻路折线、跨图/多跳边缘方向箭头，点击（或 `M`）展开大地图。
- **三层大地图「月陨舆图」**：936×516 安全区自适应面板，地图/大陆/世界三层，缩放/拖拽/双指/定位、6 类筛选兼图例、5 行分页列表、详情与 1–3 个动作、坐标查询数字键盘、会话内 24 个标记、POI 寻路/传送/入口前往、路线与消耗预览、标签防重叠、toast 与两步确认。
- **权威寻路**：服务端 0.5 m 网格 A* + 视线平滑；单地图寻路、跨地图/跨图多跳传送门 BFS 与等级门、自动进传送门、换图后续接剩余目标、卡位侧移/最多 5 次重寻、到达/取消/手动接管/死亡/眩晕/不可达事件与路径清理。
- **权威传送**：定点传送阵（8 个，跨大陆 45 金币）、回城（卷轴优先/金币 25）、随机传送（仅野外/禁安全区/最小 18 m/避开怪物与 BOSS 危险圈）；共享冷却、5 s 战斗锁定、禁传区（BOSS 场地）、等级与解锁条件、一次性旅行补给 NPC、卷轴经行囊幂等使用、失败中文反馈、全链路服务端校验与审计。
- **统一数据架构**：`content/atlas/atlas.json` + `shared/schemas/atlas.schema.json` 单一源，编译为客户端公开/服务端规则双视图并纳入内容指纹；小地图与大地图共享 `MapData`/`MapMarkers`；新地图零逐图代码接入（规范见设计文档第 10 节）。
- **跨大陆样板**：新增 `map.frostfall_outpost`（72×56 m 凛风哨站，Lv5 自动结契传送阵、返回月城界门、守界人 NPC、第 38 条第一大陆传送门），验证跨大陆定点传送、城镇绑定、入口寻路与地图预览。
- **原创视觉/声音资产**：4 张程序化大陆/世界底图（1,614,024 B）、27 个原创确定性 SVG 地图图标（32,652 B）+ 2 个卷轴图标、10 条程序化 UI 音效（119,068 B）。

## 2. 实现摘要与主要文件

| 层 | 文件 | 说明 |
| --- | --- | --- |
| 内容源 | `content/atlas/atlas.json`（4,594 行 / 88,199 B） | 世界、3 大陆、21 图、8 传送阵、3 旅行模式、区域/禁传区、POI 源 |
| Schema | `shared/schemas/atlas.schema.json`（685 行） | atlas 严格 JSON Schema（draft 2020-12） |
| 生成/编译 | `tools/content_pipeline/generate_atlas_content.py`、`build_maps.py`（`--atlas`/`load_atlas_content`）、`atlas_art.py`、`atlas_icons.py`、`sync_runtime.py`、`minimap.py` | 确定性派生 atlas、校验双视图、程序化底图/图标、小地图/样式/音频同步；`LANDMARK_KIND_LABELS` 中文地标类型 |
| 服务端 | `apps/server/nav.go`（559 行）、`travel.go`（956 行）、`nav_test.go`、`travel_test.go` | 权威寻路、跨图链路、传送规则/执行/随机落点安全、解锁/城镇绑定/审计、atlas 运行时校验 |
| 服务端接入 | `apps/server/combat.go`、`world.go`、`world_socket.go`、`growth.go`、`inventory.go`、`postgres.go`、`quest.go` | 动作/事件/快照字段、导航接管与清理、transfer 元数据 35 ms 宽限、卷轴 `use.travel`、进度 JSONB 持久化/恢复、检查点地图 |
| 协议 | `apps/client/networking/world_connection.gd` | `navigate/nav_cancel/travel` 请求、`nav_path` 严格解析、transfer/pending_travel 回退、`nav/travel_cd/waypoints/town_bind` 解析与清理 |
| 客户端数据 | `apps/client/map/map_data.gd`（781 行）、`map_markers.gd`（160 行） | 坐标换算（地图/大陆/世界）、区域/禁传、解锁提示、路线与旅行预览、共享标记词汇/图标/筛选 |
| 客户端地图 | `apps/client/combat/map_panel.gd`（2,760 行） | 936×516 三层大地图、列表/筛选/详情/动作、键盘、标记、缩放拖拽、标签避让、toast、音效 |
| 客户端接入 | `apps/client/combat/combat_hud.gd`、`combat_stage.gd`、`combat_ui.gd`、`combat_audio.gd`、`online_world.gd` | 小地图扩展、寻路/旅行信号、传送阵世界节点、到达/拒绝横幅与浮字、10 条新音效与拒绝文案 |
| 新内容 | `content/maps|combat|growth|npcs|portals|items/*frost/outpost/wayfinder/scroll*`、`content/npcs/wayfinder.json` | 凛风哨站、守界人、引路人旅行补给、回城/随机卷轴 |
| 资产 | `apps/client/generated/atlas_art/`、`apps/client/combat/icons/map/`、`icons/items/`、`production/art/audio/` | 4 张底图、27+2 SVG、10 条 WAV 与清单 |
| 验收 | `tools/travel/check.py`（清理后 874 行）、`apps/client/tests/travel_smoke.gd`（1,887 行）、`map_smoke.gd`（885 行）、`Makefile` | 真实 PG16+Go+双 Godot 全流程、无头 smoke、`travel-check`/`travel-e2e` 入口 |
| 回归适配 | `tools/first_continent/check.py` + equipment/inventory/character/warrior/versus `MAP_IDS` | 托管新图、传送门计数 37→38、地图集合断言 |

未新增数据库迁移（Schema v9 复用 `progress_state`/`combat_state`/`position_checkpoints`/`settlement_audit`）；协议仍为 2 的加法字段。

## 3. 关键设计/实现要点

- **单一 atlas 源与双视图**：客户端收到世界/大陆/地图展示信息与 POI；服务端仅收到规则字段（区域/禁传、传送阵、旅行模式）。`build_maps.py` 校验地图覆盖完全一致、同 group 层级连续、区域在地图内、传送阵位于安全区可行走地面且避开阻挡/传送门/NPC/出生点、卷轴物品存在、成本与冷却范围、随机类别/距离。服务端启动再次校验，防止错误内容上线。
- **寻路状态机**：`player.nav` 为在线内存状态，不持久化；`applyNavigate`/`driveNav` 与自动战斗共享 0.5 m 网格和移动碰撞；跨图用 `realmHub` 传送门图 BFS 得到 `route`，客户端换图后由 `_resume_pending_nav` 续接；`nav_path` 为独立路由消息并带单调 `seq`；终态事件清理客户端路径与目标。
- **传送校验与事务**：`checkTravel` 返回完整 `travelPlan` 后才扣费；卷轴优先于金币；物品使用走 `viaItem=true` 不重复扣金币；跨图复用 Phase 7 槽位预占 + 单检查点事务 + `settlement_audit(kind="transfer")`，提交成功后发送 `transfer`（附 `mode/waypoint`）并等待 35 ms 再关连接；同图写 `settlement_audit(kind="travel")`；失败预占退还成本并清冷却。
- **随机落点安全**：候选点以 2 m 采样可行走网格，排除安全区、禁传区，以及所有怪物/BOSS 出生点与游荡点周围危险圈（普通怪 `max(aggro+4, 7.5) m`、BOSS `12.5 m`）和当前巢位 7.5 m，并要求距当前位置 ≥18 m。端到端额外在野外随机落点后安全等待 30 s，实测 `hurt=0`。
- **解锁与城镇绑定**：`initial` 直接解锁；`visit` 需首次到访（且满足等级）；`!visit` 达到等级自动结契（哨站 Lv5）；位于城市/哨站时更新 `town_bind`，回城卷轴/向导返回最近驻留城镇；旧档缺省自动补城市初始传送阵并兼容缺失字段。
- **transfer 抵达反馈可靠性**：服务端在写 transfer 文本帧后等待 35 ms 再发送关闭帧（规避 Godot WebSocketPeer 同一轮询丢弃文本帧）；客户端同时维护 `transfer_arrival_pending` 与本地 `pending_travel`，即使通知帧丢失也能显示「传送 · …」并回退到本地请求模式；`_handle_transfer_arrival` 始终显示「抵达 · 地图」横幅、浮字与音效。
- **大地图视觉修复**：验收截图发现数字键盘整体偏移、toast 被裁剪不可见 → 在 `_map_clip` 裁剪绘制结束后恢复 `-view.position` 变换再绘制键盘/toast；地标原始英文类型（`fountain`/`portal_court`/`keep`）→ 编译中文副标题 + 详情中文映射；城市密集区标签重叠 → 按图标/标签矩形避让并按缩放/选中分级显示；多层副本寻路终点无传送阵 → `_target_spawn`/`map_waypoint_pos` 回退 map spawn 锚点；寻路结束后残留路径 → 终态清理 `nav_path` 且小地图/大地图仅 `nav_active` 时绘制。

## 4. 验收环境

- 时间：2026-12-25T05:01:25Z（UTC）；Linux 3.10.0-1160.95.1.el7.x86_64，128 逻辑 CPU。
- Godot 4.7.2.stable.official.ed1daf0bf（Compatibility / OpenGL，Xvfb 960×540，Mesa llvmpipe LLVM 12.0.0 软件光栅）；Python 3.11.15（仓库 `.venv`）；Go 工具链 1.27.5；PostgreSQL 16.16（临时 Docker 容器 `postgres:16`）。
- 内容版本：`c1c1f2a265e13f197748917bde3f17cdc0054f71ff20914ba16cc994293d8d1a`（客户端与服务端一致，21 张地图、20 个 portal 定义文件、3 个 NPC 文件）。
- 证据：`docs/reports/travel/result.json`、`summary.json`、`server*.log`、`client-*.log`、`screenshots/`（43 张标准 960×540）、`screenshots-low/`（4 张）、`peer/peer_hold.png`。

## 5. 实测结果

### 5.1 端到端总览（`tools/travel/check.py`，`make travel-e2e`）

**PASS 215.75 s**：初始 56.6 s → 停机后初始 PostgreSQL 持久化/审计断言 → Lv26 夹具与重启 → 恢复阶段 150.0 s → 停机后最终持久化/审计断言 → 低档 4 张截图 pass。

**初始阶段（余烬月城，Lv1，双客户端，真实触摸输入）**

- 条件：金币 0、初始传送阵仅 `waypoint.embermoon_city`、`town_bind=map.embermoon_city`、同行者 1 人在城（`remotes=1`）。
- UI 流程：小地图点击展开 → 大地图城市层/队友点击/6 类筛选/POI 列表/详情 → 大陆层 → 世界层（锁定沉星海提示）→ 预览哨站 → 未解锁哨站传送阵提示 → 定位自身 → 缩放/拖拽 → 坐标查询数字键盘（非法输入与越界 toast、光标/标记/删除）→ `Esc` 关闭 → 键鼠寻路至引路人对话领取一次性旅行补给（回城×2、随机×2，再次交谈 `wayfarer_done`）→ 军需官补给回收换金币（行囊 9 件，金币 144）→ 城市随机传送 toast「此处无法使用该传送」→ 传送阵列表（未解锁墓窟提示）→ 定点传送到主城传送阵（**金币 144→124、冷却 198 Tick、坐标 (-14,14)、审计 `travel` 20 金币**）→ 冷却内再次传送被拒（`travel_cooldown`，toast「传送冷却中」）→ 入口 POI 跨图寻路主城→边关（`nav_path.route[0]=portal.city_to_wild`、小地图跨图箭头、大地图路线、自动进入传送门、transfer 通知、抵达横幅「抵达 · 余烬边关」与 `travel_cast/travel_arrive` 音效）→ 新图续接并寻路到边关传送阵（到访点亮 `waypoint.embermoon_wilds`，横幅/音效）→ 摇杆手动打断（`navigate reason=manual`、路径清理）→ 工具栏停止寻路（`cancelled`、路径清理）→ 不可达坐标拒绝（`unreachable` 浮字/toast）→ 等级门（墓窟 `level_too_low`，面板禁用与 toast「等级不足」）→ 最终停在边关传送阵附近。
- 音频检查：`map_open/map_close/map_tab/map_pin/nav_start/nav_arrive/nav_cancel/travel_cast/travel_arrive/waypoint_unlock` 全部实际触发。
- 初始持久化断言：角色位于 `map.embermoon_wilds` 传送阵附近，Lv1/XP0/金币 124，`waypoints=[city,wilds]`，`town_bind=city`，`travel_kit_claimed=true`，`travel_ready_at_ms>0`，行囊回城/随机卷轴各 2、守夜札记 1；2 条审计（`travel` 主城传送阵 20 金币 + `transfer` 主城→边关）；位置检查点包含城市与边关。

**恢复阶段（Lv26 夹具，Lv26/XP0，金币 124，卷轴 2+2，地图边关，重启恢复）**

- 恢复断言：`map.embermoon_wilds` 附近、金币 124、Lv26、`waypoints=[city,wilds,frostfall_outpost]`、`town_bind=city`、`travel_cd=0`。
- 战斗锁定：先接战怪物受伤（`hurt_received=true`），地图面板传送按钮禁用与 toast「战斗中无法传送」，服务端拒绝 `in_combat`；随后脱离至边关传送阵。
- 安全区随机：在营地内尝试随机传送 → 服务端 `forbid_safe_zone`、浮字/toast。
- 移动出安全区，用行囊随机卷轴（真实 UI 选中/使用）→ 服务端 `travel reason=random`（金币 124 不变、随机卷轴 2→1、位移 26.47 m、冷却 594 Tick），地图面板冷却显示；在落点安全等待 30 s，**`safe_wait_hurt=0`**。
- 回城：工具栏「回城」两步确认优先消耗回城卷轴 → transfer 至主城，金币仍 124、卷轴 2→1，横幅「传送 · 回城」「抵达 · 余烬月城」。
- 多跳跨图寻路：主城 → 墓窟 1 层 → 墓窟 2 层（`route` 2 跳：`portal.city_to_bonecrypt`、`portal.bonecrypt_1_next`；2 次 transfer、跨图箭头、到访点亮 `waypoint.bonecrypt`、最终抵达 `map.bonecrypt_2` 入口 [-34,0]）。
- 禁传区：走到 BOSS 场地尝试传送 → 面板 toast「禁传区域无法传送」+ 服务端 `no_teleport_zone`；返回入口后可继续。
- 跨大陆定点传送至哨站：从墓窟 2 层传送到 `waypoint.frostfall_outpost`（金币 124→79，扣 45；横幅「传送 · 定点传送 · 凛风界阵」「抵达 · 凛风哨站」；城镇绑定更新为 `map.frostfall_outpost`；面板路线文案「已点亮|传送消耗：金币 ×45|跨大陆传送阵|凛风哨站 · (-10, 4)」）。
- 哨站地图/入口：查看哨站当前地图；选中返回月城入口 POI 的详情，发起寻路自动进入界门返回余烬月城并抵达主城传送阵 (-14,14)。
- 等待冷却后最终定点传回哨站（金币 79→34、冷却 184 Tick、`town_bind=outpost`、解锁集合 `[bonecrypt, embermoon_city, embermoon_wilds, frostfall_outpost]`、卷轴各 1）。
- 最终持久化断言：角色位于 `map.frostfall_outpost` (-10,4)，Lv26/XP0，金币 34，卷轴 1+1，解锁 4 个传送阵，`town_bind=frostfall_outpost`，`travel_ready_at_ms` 有效；**9 条审计**（2 条 `travel` + 7 条 `transfer`，含随机、回城、多跳、跨大陆、入口门）；检查点地图覆盖 `map.bonecrypt_1`、`map.bonecrypt_2`、`map.embermoon_city`、`map.embermoon_wilds`、`map.frostfall_outpost`。
- 低档恢复：重启后低档画质恢复哨站状态（金币 34、Lv26、卷轴 1+1、4 传送阵），抓取 4 张低档地图层/大陆/世界截图。

### 5.2 截图与视觉检查（43 标准 + 4 低档 + 1 同行者）

- 初始 24 张（`00_city_minimap_peer` … `23_wilds_initial_final`）：双人小地图、城市/大陆/世界层、队友标记、NPC 详情、哨站预览与未解锁提示、键盘非法输入、光标+键盘、标记、小地图寻路折线、引路人对话、传送阵详情、到达、冷却拒绝、入口详情、跨图小地图箭头、跨图路线、边关解锁、停止寻路、不可达反馈、等级门、边关终态。
- 恢复 19 张（`20_resumed_wilds_minimap` … `38_outpost_final`）：边关小地图、怪物选中、战斗锁定 toast、安全区拒绝、营地外、行囊随机卷轴选中、随机落点、随机后地图、安全等待、回城到达、多跳小地图箭头、墓窟 2 层、BOSS 场地禁传、哨站传送阵详情、抵达哨站、哨站当前地图、入口详情、返回主城、哨站终态。
- 低档 4 张（`40_low_outpost_map`、`41_low_continent`、`42_low_world`、`43_low_outpost_world`）：无阴影/脉冲，地图、标记、路线、文字、状态色仍可读。
- 人工检查确认：键盘居中且可操作、toast 可见、标签不重叠、地标中文副标题、地图名/坐标/区域/寻路状态清晰、低档信息完整；世界传送阵节点与「抵达/传送」横幅/浮字正常呈现。

### 5.3 帧时、绘制与内存（Xvfb 960×540 + Mesa llvmpipe 软件光栅，非真机）

| 阶段 | 帧数 | 平均 FPS | P50 / P95 / P99 (ms) | 最大 (ms) | 峰值 draw calls / 图元 / objects | 静态 / 峰值内存 | 纹理 / 视频内存 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 初始（含地图/键盘/行囊/切图） | 861 | 19.0 | 50.00 / 77.16 / 125.27 | 146.01 | 659 / 126,863 / 1,564 | 176,420,721 / 219,584,280 B | 33,896,350 / 43,023,822 B |
| 恢复（野外/随机/多跳/跨大陆，150 s） | 2,508 | 17.3 | 55.56 / 78.43 / 127.45 | 149.52 | 1,028 / 158,180 / 1,208 | 175,754,871 / 219,487,738 B | 27,890,539 / 35,614,371 B |
| 低档（哨站 4 图） | 95 | 31.7 | 19.33 / 118.26 / 146.37 | 148.41 | 542 / 38,569 / 1,466 | 173,825,400 / 176,194,261 B | 23,361,479 / 31,114,203 B |

- 地图层单帧截图 draw calls：城市 235、大陆 398、世界 217、哨站 218–224、键盘 294、标记 268、BOSS 场地 200；明显低于既有背包/角色面板峰值 615，但大陆层因底图+多节点约 398。
- 服务端峰值 RSS 33,280 KiB（18 图托管、单客户端 + 同行者）。未做 24 人同屏/多客户端地图专项压力。

### 5.4 构建与回归命令

| 命令/套件 | 结果 |
| --- | --- |
| 内容构建与双端同步（`build_maps.py --atlas ...`、`sync_runtime.py`、`atlas_art.py`、`atlas_icons.py`、`make client-import`） | PASS；内容版本 `c1c1f2a2…`，客户端/服务端一致；10 音频同步、Godot 导入无错误 |
| `tools/content_pipeline` 全量内容测试（含 `test_atlas_content.py` 7 项） | 69 项 PASS（约 312 s；单独 `test_atlas_content.py` 最近复跑 7 项 147.99 s） |
| 音频账本测试 | 7 项 PASS（约 3.6 s），59 条运行时片段含 10 条新 UI 音 |
| Go 全量 `go test ./... -count=1 -race` | PASS（10.82 s）；`go vet` PASS |
| `make travel-check` 组件：`test_atlas_content.py` / Go 定向测试（`TestTravel|TestNavigate|TestCrossMap|TestWaypoint|TestRandom|TestWayfinder|TestValidAction|TestValidateAtlas|TestRealAtlas`）/ `map_smoke.gd` | 7 项 PASS / 0.551 s PASS / PASS（本机缺独立 `rg`，按仓库既有做法临时 PATH 提供 `grep -En` shim 运行 `godot-check.sh`；未修改包装器） |
| 客户端无头冒烟（phase0、character_panel、warrior_panel、combat_feel、combat_hud、map_smoke、assets、maps、touch_move、mobile_entry、world_connection、realm_entry） | 全部 PASS |
| `tools/travel/check.py`（`make travel-e2e`） | **PASS 215.75 s**（初始 56.6 s、恢复 150.0 s、低档 pass） |
| 第一大陆回归 `tools/first_continent/check.py --scenarios smoke` | PASS 121.0 s |
| 第一大陆回归 `--scenarios fresh,portals` | fresh PASS 120.82 s；portals PASS 4.64 s（38 条传送边，含 `portal.outpost_to_city`；`MAP_IDS` 已加入 `map.frostfall_outpost`） |

> 本轮未重跑 `make check` 全量、装备/背包/角色/战士 e2e 与资产 Blender 重建全量；已同步更新这些工具的 `MAP_IDS` 并在其上运行 Go/无头/第一大陆关键回归。

## 6. 验收中修复的问题

1. **键盘/toast 绘制在裁剪子画布后坐标错位**：`_draw_map_layer` 在 clip 容器重置 transform 后直接绘制键盘/toast，导致偏移与裁剪不可见 → 以 `-view.position` 恢复画布变换后绘制，截图确认居中可见。
2. **随机传送落到高阶怪群/BOSS 漫游圈**：首次安全过滤只避开怪物出生点/当前位置，BOSS 巡游点仍可命中，验收中角色在打开地图时被打死 → 排除所有出生点与 `RoamPoints` 危险圈（BOSS 12.5 m、普通 `max(aggro+4, 7.5) m`）与当前巢位，并增加 8 次重复服务端测试与 30 s 端到端安全等待断言；同时调整验收顺序为先测试安全区拒绝、再在营地外使用随机卷轴并安全等待后直接回城。
3. **Transfer 文本帧丢失导致抵达横幅/音效为空**：服务端写通知后立即关闭，Godot 同一轮询只见关闭 → 服务端 35 ms 宽限 + 客户端 `transfer_arrival_pending`/`pending_travel` 回退与抵达处理不因空通知提前返回。
4. **数学/断言证据取值时机错误**：随机位置、金币、横幅等在阶段结束时读取实时值，被后续操作覆盖 → 改为事件发生时捕获并断言；音频历史被脚步事件淹没且跨地图重建音频节点 → 用 `_audio_seen` 累积记录。
5. **行囊回收后格数与预期不符**：新增两种卷轴堆叠占格，断言改为实际 9 格；键盘 z 字段初始值未清空导致输入拼接 → 清空两字段后重输。
6. **寻路结束残留路径/跨图小地图方向**：终态清理 `nav_path`，绘制以 `nav_active` 为条件；跨图/多跳时小地图改取 `nav_path.route[0].portal` 位置计算边缘箭头；无传送阵地图的寻路终点回退 `map_spawn`。
7. **标签重叠 / 地标英文 / 提示文案**：实现矩形避让与按缩放阈值显示；编译中文地标副标题 + 客户端详情映射；到访类传送阵提示区分「抵达并达到等级/抵达附近」与自动结契「达到等级自动结契」。
8. **新传送门导致第一大陆回归失败**：`tools/first_continent/check.py` 及其他工具未托管 `map.frostfall_outpost` 且断言 37 条传送边 → 加入 `MAP_IDS`、更新为 38 条并重跑 portals/smoke 通过。
9. **服务端测试重放检查顺序**：新增随机重复测试插入在幂等重放断言前产生第二次随机传送 → 移到重放检查之后并保留安全检查。
10. **旧档/空图边界**：测试图/夜落灰烬地图无传送阵时 POI/入口寻路、无 layout、缺失字段兼容；`restoreProgress` 严格校验新字段；`tools/travel/check.py` 清理未使用死代码。

## 7. 缺口与后续

- **外部调研受限**：WebSearch 无返回、WebFetch 受网络策略限制；无法对照外部网页/实机视频做交互细节比对，本系统设计与资产基于仓库与品类知识原创，需产品负责人与人工评审验收。
- **真机与真实网络**：所有 UI/性能证据为 Xvfb + Mesa llvmpipe 软件光栅 960×540 基线；真机触控热区、刘海/超宽屏、软键盘、真实移动网络/WSS、帧时/发热/PSS 尚未验证；2,508 帧长采样含多图切换与战斗，P95 78.43 ms（llvmpipe），低档 P95 118 ms 受瞬态影响。
- **组队与社交**：无正式队伍系统，地图队友标记以同图在线同行者（`remotes`）呈现；组队传送/队友目的地/跟随待组队系统落地后接入。
- **跨大陆内容**：霜陨北境仅交付 `frostfall_outpost` 样板，沉星海仅世界图展示（锁定）；更多跨大陆地图、航路规则与任务需后续内容切片；跨图寻路只走已编译传送门并校验等级门。
- **随机传送安全与体验**：保证避开危险圈与 30 s 零受伤验证，但未穷举所有随机种子/长时间怪物移动；随机后如何返回（回城卷轴/跑图）依赖既有经济与补给，后续可评估“随机后短时保护/引导”但需产品决策。
- **持久化/审计**：解锁/冷却/绑定复用 JSONB 无迁移；个人标记为会话内状态不持久化；跨图审计写入既有 `settlement_audit`，无运营查询 UI（沿用 Phase 7 边界）。
- **美术/声音**：底图、图标、程序化 UI 音效为原创实现，未做人工美术/声画评审与正式资源替换评估；大陆层 draw calls 398 为软件光栅下较高一帧，真机 GPU 与更大屏/更高分辨率需复测。
- **测试范围**：`tools/travel/check.py` 使用 Lv26 夹具覆盖高等级解锁/禁传/跨大陆场景，低等级真实升级链路由第一大陆/角色/战士 e2e 回归；未重跑 `make check` 全量及其他系统 e2e；`make travel-check` 在本环境需 `rg`（用临时 shim 验证组件通过）。
- **下一步建议**：产品负责人验收地图信息密度、三层地图交互与传送经济（价格/冷却/解锁节奏）；补真机与真实弱网/24 人同屏地图负载测试；依据数据决定是否扩展跨大陆内容、组队传送、地图内分区保护/随机落点体验与正式美术资源投入。
