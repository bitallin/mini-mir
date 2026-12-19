# Phase 2.4 · 灰烬古道营地与野外地图样板评审

2026-12-19 · 在「夜幕」暗黑魔幻方向与 2.1–2.3 渲染/资产样板之上，交付首个可播放的营地到野外地图样板 `map.nightfall_ashroad`：96 × 72 m 单加载单元、营地安全区、断门、主路与绕枯木岩台支路回环、四处小怪布位与烬冠祭坛 BOSS 场地、同源小地图底图、显式地图元数据、确定性 Blender 场景生成器、Godot 隔离预览、遮挡指标与动线盲测代理。**待人工地图评审与人工盲测走查；正常联机入口仍使用 Phase 1 Go 测试边界，未接入该地图，不替代 2.5–2.7 的体验、声画与整体验收。**

![2.4 地图样板总览拼图](phase-2/map/map-review-sheet.png)

## 交付对照

| 设计要求 | 实现与实测 | 证据 |
| --- | --- | --- |
| 营地初见断门轮廓与内侧营火 | 出生锚点 `anchor.spawn_camp` `[-31.5, 19.5]` 跟随跨度 7 m 实拍同时可见断门与营火；14 m 评审跨度覆盖铁匠炉、战旗、营火与断门 | [营地跟随](phase-2/map/camp-spawn-follow.png)、[营地评审跨度](phase-2/map/camp-spawn-review.png)、盲测 `first_target_at_spawn` |
| 安全区画面与逻辑边界对齐 | 逻辑安全区 `safe.camp_yard` 为 `x −43.5…−28.5`、`z 12.5…29.5`；地面铺装权重由同一布局矩形生成，营地铺装、拒马、灯柱与战旗共同给出边界 | [总览](phase-2/map/overview.png)、`content/maps/nightfall_ashroad.json` |
| 断门到第一段野外 18–24 m（4 m/s 约 4.5–6 s）并留首个遭遇位 | 断门中心到 `slot.wilds_first` 实测 18.53 m（4 m/s 为 4.63 s）；首个遭遇位 3 只灰烬猎犬 | `map-check.json`、`slot.wilds_first` |
| 主路 + 绕枯木岩台支路回环，路岔有指示，矮墙定向，树冠/屋檐离主交互线 | 主路 3.8 m 宽、支路 3.6 m 宽在 `anchor.fork` `[-3, 18]` 分岔；路牌地标临近路岔；岩台 `[12, 19.5]` 半径 4.8 m 位于两路之间；残垣围合，残林树冠放入院内 `[25.2, 18.4]` 避开主路线 | [路岔](phase-2/map/fork-follow.png)、[岩台接近](phase-2/map/terrace-approach.png)、[残垣接近](phase-2/map/orchard-approach.png) |
| 96 × 72 m 整图起点；3–4 组小怪，每组 3–5 只、组间 12–18 m | 边界 `[96, 72]`；4 个遭遇槽位（3 / 4 / 3 / 4 只，共 14 只：灰烬猎犬与蚀骨守林兽）加 1 个 BOSS 槽位（烬冠领主 1 只）；遭遇组最近邻间距 15.44 / 15.44 / 15.07 / 15.07 m | `map-check.json`、[槽位总览](phase-2/map/slots-overview.png) |
| BOSS 场地约 24 × 24 m，两条可见通路、可退回出口 | `arena.root_crown` 中心 `[30, -14]`、24 × 24 m；入口锚点 `anchor.altar_entry_main` `[24, -2]` 与 `anchor.altar_entry_side` `[31, -2]`，退路锚点北/南各一；警戒地环在两条入口方向留缺口，入口与退路无遮挡 | [BOSS 场地评审](phase-2/map/boss-arena-review.png)、[多人同屏](phase-2/map/multiplayer-arena.png)、盲测 `arena_two_exits` |
| 源场景、资源套件、显式元数据 | 逻辑源 `content/maps/nightfall_ashroad.json`（含 `layout`、`interest_radius_m: 8`）、风格源 `production/art/maps/nightfall_ashroad.json`（seed 2041、夜幕暗色板）、Blender 生成器 `production/generators/map_scene.py` → 单一 GLB（18 材质、35,620 三角面、1,453,344 字节、SHA-256 `675906af78a1…`） | [场景报告](phase-2/map/scene-report.json)、[地图元数据](../../content/maps/nightfall_ashroad.json)、[SOURCES](../../production/art/phase2_4/SOURCES.md) |
| 小地图底图同源坐标与四方位锚点校验 | 768 × 576、0.125 m/px、原点 `[384, 288]`、北向 `-z`；纯 Python 标准库从同一编译布局渲染底图（SHA-256 `e08d13eee3b5…`）；编译器、`minimap.py`、`map_check.gd` 核对四方位世界坐标/像素映射与边缘标记 | [小地图底图](phase-2/map/minimap-base.png)、[带标记小地图](phase-2/map/minimap.png) |
| 动线盲测与遮挡视频 | 8 个规则代理探针全部通过（不使用切出）；6 条路线 × 60 Hz × 16:9/20:9 遮挡与退路指标；16:9 与 20:9 路线 AVI | [盲测 JSON](phase-2/map/blind-route.json)、[遮挡指标](phase-2/map/occlusion-metrics.json)、[16:9 出营](phase-2/map/route-camp-exit-16x9.avi)、[16:9 支路回环](phase-2/map/route-loop-side-16x9.avi)、[20:9 支路回环](phase-2/map/route-loop-side-20x9.avi) |
| 正常入口只接已验证的 Go 边界 | 地图样板只在隔离预览运行；编译服务端视图严格白名单 `bounds_m` / `spawn_xz_m` / `interest_radius_m`，Go 测试验证可加载与非法边界拒绝；正常联机仍使用 12 × 12 m Phase 1 测试地图 | `apps/server/main_test.go`、`map_check.json` 的 `server_view_keys` |
| 低档仍可读道路与贴地关系 | 标准/低档均实拍营地与残垣多人场景；低档关闭动态阴影与 3D MSAA，道路色带、铺装砖缝、角色接触影、矮墙与树冠轮廓仍可辨 | [低档营地](phase-2/map/camp-spawn-low.png)、[低档残垣](phase-2/map/multiplayer-orchard-low.png) |

## 地图布局与显式元数据

`map.nightfall_ashroad` 的逻辑空间全部写在 `layout` 中，由 `shared/schemas/map.schema.json` 约束并由 `tools/content_pipeline/build_maps.py` 语义校验；Schema v1 保持 Phase 0 fixture 兼容，`layout` 与 `scene_glb` 为可选扩展，`interest_radius_m` 保持必填。沿用 [ADR-005](../decisions/README.md) 的 Blender + GLB + 显式白名单路线，没有新增架构选型。

| 项目 | 内容 |
| --- | --- |
| 边界与出生 | 96 × 72 m，中心原点；出生 `[-31.5, 19.5]`；`interest_radius_m: 8` |
| 坐标与碰撞半径 | +Y 向上、XZ 平面、米；角色半径 0.4 m |
| 安全区 | `safe.camp_yard` 矩形 `[-43.5, 12.5]…[-28.5, 29.5]`，纯色铺装与边界设施对齐 |
| 可行走区（5） | `walk.camp_yard`、`walk.camp_road`（3.4 m 走廊）、`walk.main_corridor`（4.0 m）、`walk.side_corridor`（4.0 m）、`walk.altar_arena`（24 × 24 m 多边形） |
| 阻挡体（11） | 断门双柱（净宽 1.72 m，与 `asset.waygate_arch` 一致）、营火、铁匠炉、营地战旗、路牌、岩台、残垣三段矮墙、烬冠祭坛 |
| 锚点（9） | `spawn` / `return` 各 1，`gate` 2（营地侧/野外侧），`junction` 1，`arena_entry` 2（主路/支路），`retreat` 2（北/南） |
| 地标（8） | 断门（`gate`，预览绑定 `asset.waygate_arch`）、营地余烬、铁匠炉、营地战旗、岔路古牌、枯木岩台、残垣枯林、烬冠祭坛；均带 `approach_xz`、半径、高度、遮挡标签与小地图符号 |
| 道路（3） | `road.camp` 3.4 m、`road.main` 3.8 m、`road.side` 3.6 m；主/支路在路岔汇合并各自进入祭坛场地 |
| 遭遇与 BOSS 槽位（5） | `slot.wilds_first` 3×灰烬猎犬（首遇，门距 18.53 m）、`slot.wilds_fork` 3×灰烬猎犬 + 1×蚀骨守林兽、`slot.wilds_terrace_south` 2×灰烬猎犬 + 1×蚀骨守林兽、`slot.wilds_orchard` 3×灰烬猎犬 + 1×蚀骨守林兽、`slot.boss_altar` 1×烬冠领主（场地中心南侧 `[30, -12]`） |
| 遮挡体（20） | 门楼 1（`fade_candidate`）；战旗、路牌、岩台、残垣墙、残林树冠、祭坛与 10 组树丛/3 组岩石为 `reposition_first` |
| 验证路线（6） | `route.camp_exit` 23.07 m、`route.return_to_camp` 23.58 m、`route.loop_main` 45.79 m、`route.loop_side` 77.71 m、`route.retreat_north` 74.44 m、`route.retreat_south` 106.36 m |
| 小地图 | 768 × 576 px、0.125 m/px、原点 `[384, 288]`、北向 `-z`；锚点：北 `[0,-36]→[384,0]`、南 `[0,36]→[384,576]`、西 `[-48,0]→[0,288]`、东 `[48,0]→[768,288]` |
| 相机与遮挡策略 | 方位角 35°、俯仰 42°、跨度跟随 7.0 / 拥挤 8.2 / 评审 14.0 m；策略顺序固定 `composition_placement → camera_height → local_cutaway` |

网格可达性由编译器的 0.25 m BFS 从出生点校验，覆盖全部锚点、地标接近点与槽位；路线按 0.5 m 采样检查位于可行走区并避开按 0.4 m 膨胀的阻挡体，`map_check.gd` 另在引擎中以布局阻挡体建立第一层 `StaticBody3D` 并对 745 个路线采样做 `intersect_shape` 复验。

## 场景生成与画面

- **单一数据源。** `production/art/maps/nightfall_ashroad.json` 仅保存 seed 2041、夜幕暗色原色板、地面网格/道路衰减/铺装尺度与树岩分段参数；所有逻辑位置来自地图 `layout`。`production/generators/map_scene.py` 用 Blender 4.5.17 LTS 固定 CLI 生成地面、营地铺装、拒马、灯柱、营火、铁匠炉、战旗、路牌、岩台、残垣、残林、烬冠祭坛、警戒地环与场边矮墙、石墙、树丛与岩石，并按材质合并为 18 个网格节点导出单一 GLB。
- **实测规模。** `scene-report.json`：35,620 三角面、19,532 顶点、18 材质、1,453,344 字节；包围盒 `[-48, -0.041, -36]…[48, 6.554, 36.459]`（树冠略越出 Z 边界的 0.459 m 为自然外伸，检查容差内）。最大网格为地面 13,824 三角面，松树与树梢各 5,168 面，木件 4,110 面，其余均小于 1,400 面。
- **地面与低档。** 97 × 73 顶点地面使用顶点色 R=道路权重、G=明暗变化、B=铺装权重，由 `map_ground.gdshader` 混合路肩/泥土、道路与铺装色；低档关闭实时方向阴影与 3D MSAA，保留角色/怪物接触影。道路带、铺装网格、岩台与树丛在低档仍能读出高差与贴地关系。
- **可复现。** 相同输入重复运行 `map_scene.py` 产生同一 GLB 哈希 `675906af78a196f62795f4894ca9c8b0d1661717bd726a8651715bb462cbd484`，`minimap.py` 产生同一 PNG 字节；场景哈希写入客户端视图并计入内容版本 `e413dafcfb6244007ffbb91fc1ffe738439a90f511c88cb68095ff40fe0cbeac`。
- **来源与权利。** 全部为 Mini Legend 原创程序化几何、顶点色与着色器，无外部模型/贴图/扫描/AI 生成内容，记录见 [2.4 SOURCES](../../production/art/phase2_4/SOURCES.md)。

## 小地图

`tools/content_pipeline/minimap.py` 仅用 Python 标准库（`zlib`/`struct`）按编译后的 `layout` 直接绘制 768 × 576 PNG：底色、可行走多边形/走廊、安全区、道路边线与中线、阻挡体/矮墙、岩台与残林/树丛/岩石轮廓、地标符号、四方位边缘锚点标记。`map_check.gd` 验证 PNG 尺寸、四个方位锚点的世界坐标到像素变换、边缘亮色标记像素和出生点像素非背景；预览 `minimap` 模式在同位置叠加北向、出生点与地标名，并进行人工对照。底图与主场景共用同一坐标与内容版本，后续角色坐标映射可直接复用 `origin_px` 与 `meters_per_px`。

## 编译边界、Go 契约与自动化

- **Schema 与语义校验。** `build_maps.py` 新增布局检查：集合逻辑 ID 唯一、边界与出生点/安全区、锚点角色/数量与可行走、道路种类与岔路/入口回环、路线不穿阻挡、遮挡标签交叉引用、地标接近点可行走、断门与祭坛必备、首遇 18–24 m、编组 3–5 只、组间最近邻 12–18 m、BOSS 场地约 24 × 24 m 且至少两个入口锚点、恰好一个 BOSS 槽位、小地图四方位锚点一致、相机策略顺序固定，以及 0.25 m 网格 BFS 可达性；`interest_radius_m` 保持必填正数。
- **客户端/服务端隔离。** 客户端视图保留 `display_name`、`preview_asset`，详细地图新增 `scene`、`scene_sha256` 与 `layout`；服务端视图严格只含 `bounds_m`、`spawn_xz_m`、`interest_radius_m`；`map_check.json` 实测 `server_view_keys = ["bounds_m", "interest_radius_m", "spawn_xz_m"]`。多清单目录加载支持 9 件资产清单与 Phase 0 标尺清单同批编译。
- **测试。** `tools/content_pipeline/test_build_maps.py` 23 项（含 15 项布局正反例）与 `test_minimap.py` 3 项，共 26 项通过。Go 新增 `TestLoadWorldConfigAcceptsCompiledBundleWithMapSample`、`TestLoadWorldConfigRejectsInvalidSampleBoundary`，`make server-check` 通过。`apps/client/tests/maps_smoke.gd` 通过并纳入 `make client-check`，验证客户端视图保留 Phase 0 fixture 与详细地图字段、无服务端字段且场景/预览资产可解析。
- **Godot 地图检查。** `map_check.gd` 无头通过：编译视图与 fixture 形状、场景文件路径/SHA-256/导入、18 网格与 35,620 三角面、18 个材质、包围、小地图与四方位锚点、阻挡体碰撞查询（岩台中心与门柱必命中；全部路线采样/锚点/地标接近点/槽位/出生点/门中心畅通）；日志 `PASS Phase 2.4 map metadata, scene import, collision boundary and minimap anchors`，指标写入 [map-check.json](phase-2/map/map-check.json)。
- **失败路径。** `capture.sh` 逐一验证 6 个非法参数（`--mode=unknown`、`--quality=ultra`、`--span=gigantic`、`--anchor=anchor.missing`、`--route=route.missing`、`--spot=nowhere`）均退出码 2；编译器 15 项布局负例覆盖缺场景、路线穿阻挡、首遇距离/编组/间距、BOSS 场地、地标接近受阻、出生点越出安全区、小地图锚点漂移、未知编组资产、重复逻辑 ID、未知入口锚点与相机策略顺序。

## 动线盲测（规则代理）

`review.gd --mode=blind` 用无切出的正交相机射线与屏幕范围代理检查 8 个关键观察位；`blind-route.json` 记录 `method: rule_proxy_camera_visibility`、`passed: true`、`uses_cutaway: false`。**这是自动可见性代理，不替代人工盲测走查。**

| 探针 | 位置 / 跨度 | 预期可见 | 实测可见 | 结果 |
| --- | --- | --- | --- | --- |
| `first_target_at_spawn` | 出生点 `[-31.5,19.5]` / 跟随 7 m | 断门、营火 | 断门、营火 | 通过 |
| `lookback_at_gate_wilds_follow` | 门外 `[-25.6,20]` / 跟随 7 m | 断门 | 断门 | 通过 |
| `lookback_at_gate_wilds_review` | 门外 / 评审 14 m | 断门、营地战旗 | 断门、营火、营地战旗 | 通过 |
| `fork_cue_follow` | 路岔 `[-3,18]` / 跟随 7 m | 路牌 | 路牌 | 通过 |
| `fork_overview` | 路岔 / 评审 14 m | 路牌 | 路牌、岩台 | 通过 |
| `side_loop_terrace_cue` | 支路岩台南 `[11,30]` / 评审 14 m | 岩台 | 岩台 | 通过 |
| `side_loop_orchard_cue` | 支路残垣东 `[19,29]` / 评审 14 m | 残垣 | 残垣 | 通过 |
| `arena_two_exits` | 祭坛场地 `[30,-12]` / 评审 14 m | 烬冠祭坛、主/支路入口锚点 | 烬冠祭坛、两个入口锚点 | 通过 |

所有探针 `occluded_landmarks` 为空，未使用门楼切出。**人工盲测记录待补**：首次进入后第一眼指出的目标、首次错误转向位置与原因、退回营地途中的遮挡位置、角色越过各大地标时的遮挡时长，以及 16:9 与 20:9 录像的人工复核结论。

## 遮挡指标与录像

6 条路线 × 60 Hz，同时检查 16:9 与 20:9；`mitigated` 为按 `composition_placement → camera_height → local_cutaway` 对断门启用局部淡出后的结果。所有路线 mitigated 后 `both_hidden=0`、`longest_hidden_ms=0`、退路遮挡 0；原始状态只在穿过断门/门框时出现 250 ms 头胸同时遮挡（退出/返回/南北退路各 15 采样），预览按策略对断门淡出后归零。完整分路线数据见 [occlusion-metrics.json](phase-2/map/occlusion-metrics.json)；录像：

- [route-camp-exit-16x9.avi](phase-2/map/route-camp-exit-16x9.avi)（960×540，出营 23.07 m）
- [route-loop-side-16x9.avi](phase-2/map/route-loop-side-16x9.avi)（960×540，支路回环 77.71 m）
- [route-loop-side-20x9.avi](phase-2/map/route-loop-side-20x9.avi)（1200×540，支路回环 77.71 m）

## 复现与耗时

```sh
make content
make phase2-4-preview
```

2026-12-19 实测（Linux x86-64、AMD EPYC 7542、Blender 4.5.17 LTS、Godot 4.7.2、Python 3.11.15、Xvfb + Mesa llvmpipe Compatibility、`RENDERER=gl_compatibility`）：`capture.sh` 全流程退出码 0。主要阶段耗时（`phase-2/map/capture-timings.json`）：资产构建 23,087 ms、地图场景生成 1,144 ms、内容编译与小地图 5,134 ms、Godot 导入 6,187 ms、地图检查 452 ms、遮挡采样 709 ms、盲测 535 ms、20 张截图/底图各 1.17–3.29 s（含 minimap 1.17 s）、3 段录像 6.36 / 15.51 / 16.03 s。作品清单 18 材质、35,620 三角面、1,453,344 字节；小地图 PNG 34,591 字节。

## 边界与下一步

- 地图只做隔离预览与编译视图/服务端白名单验证；正式联机仍使用 12 × 12 m Phase 1 测试地图（正常入口适配仅接已支持的 Go 边界）。未接入碰撞移动、寻路、战斗、掉落或多人同步。
- 人工地图评审与真实设备上的营地/路岔/回廊盲测、16:9 与 20:9 录像复核仍待；规则代理盲测不等于人工体验验收。
- 低档与标准档只在桌面软件渲染采图；移动 GPU 帧时、内存与触控设备表现未验证。
- 场景为低面数程序化样板（地面、建筑、植被与祭坛非正式替换资产）；正式地图、纹理压缩与更高密度多人遮挡在 Phase 3/设备阶段继续。
