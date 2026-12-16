# Phase 2.4 · 苔门边境营地与野外地图样板评审

2026-12-15 · 在 Phase 2.0 A「苔门边境」方向与 2.1–2.3 渲染/资产样板之上，交付首个可播放的营地到野外地图样板 `map.mossgate_border`：96 × 72 m 单加载单元、营地安全区、旧月门、主路与绕岩台支路回环、四处小怪布位与根冠祭坛 BOSS 场地、同源小地图底图、显式地图元数据、确定性 Blender 场景生成器、Godot 隔离预览、遮挡指标与动线盲测代理。**待地图/技术美术评审、人工盲测走查与真机验证；正常联机入口仍使用 Phase 1 Go 测试边界，未接入该地图，不替代 2.5–2.7 的体验、声画与整体验收。**

![2.4 地图样板总览拼图](phase-2/map/map-review-sheet.png)

## 交付对照

| 设计要求 | 实现与实测 | 证据 |
| --- | --- | --- |
| 营地初见旧门轮廓与内侧营火 | 出生锚点 `anchor.spawn_camp` `[-31.5, 19.5]` 跟随跨度 7 m 实拍同时可见旧月门与营火；14 m 评审跨度同时覆盖铁匠、旗面、营火与旧门 | [营地跟随](phase-2/map/camp-spawn-follow.png)、[营地评审跨度](phase-2/map/camp-spawn-review.png)、盲测 `first_target_at_spawn` |
| 安全区画面与逻辑边界对齐 | 逻辑安全区 `safe.camp_yard` 为 `x −43.5…−28.5`、`z 12.5…29.5`；地面铺装权重由同一布局矩形生成，营地铺装、拒马、灯柱与旗面共同给出边界 | [总览](phase-2/map/overview.png)、`content/maps/mossgate_border.json` |
| 旧门到第一段野外 18–24 m（4 m/s 约 4.5–6 s）并留首个遭遇位 | 旧门中心到 `slot.wilds_first` 实测 18.53 m（4 m/s 为 4.63 s）；首个遭遇位 3 只棘角守林兽 | `map-check.json`、`slot.wilds_first` |
| 主路 + 绕岩台支路回环，路岔有指示，矮墙定向，树冠/屋檐离主交互线 | 主路 3.8 m 宽、支路 3.6 m 宽在 `anchor.fork` `[-3, 18]` 分岔；路牌地标临近路岔；岩台 `[12, 19.5]` 半径 4.8 m 位于两路之间；果园矮墙围合，果园树冠放入院内 `[25.2, 18.4]` 避开主路线 | [路岔](phase-2/map/fork-follow.png)、[岩台接近](phase-2/map/terrace-approach.png)、[果园接近](phase-2/map/orchard-approach.png) |
| 96 × 72 m 整图起点；3–4 组小怪，每组 3–5 只、组间 12–18 m | 边界 `[96, 72]`；4 个遭遇槽位（3 / 4 / 3 / 4 只，共 14 只）加 1 个 BOSS 槽位（苔骨巨像 1 只）；遭遇组最近邻间距 15.44 / 15.44 / 15.07 / 15.07 m | `map-check.json`、[槽位总览](phase-2/map/slots-overview.png) |
| BOSS 场地约 24 × 24 m，两条可见通路、可退回出口 | `arena.root_crown` 中心 `[30, -14]`、24 × 24 m；入口锚点 `anchor.altar_entry_main` `[24, -2]` 与 `anchor.altar_entry_side` `[31, -2]`，退路锚点北/南各一；警戒地环在两条入口方向留缺口，入口与退路无遮挡 | [BOSS 场地评审](phase-2/map/boss-arena-review.png)、[多人同屏](phase-2/map/multiplayer-arena.png)、盲测 `arena_two_exits`、退路遮挡指标 |
| 源场景、资源套件、显式元数据 | 逻辑源 `content/maps/mossgate_border.json`（含 `layout`）、风格源 `production/art/maps/mossgate_border.json`（seed 2041）、Blender 生成器 `production/generators/map_scene.py` → 单一 GLB（18 材质、35,620 三角面、1,453,372 字节、SHA-256 `535c09804877…`） | [场景报告](phase-2/map/scene-report.json)、[地图元数据](../../content/maps/mossgate_border.json)、[SOURCES](../../production/art/phase2_4/SOURCES.md) |
| 小地图底图同源坐标与四方位锚点校验 | 768 × 576、0.125 m/px、原点 `[384, 288]`、北向 `-z`；纯 Python 标准库从同一编译布局渲染底图；编译器、`minimap.py`、`map_check.gd` 核对四方位世界坐标/像素映射与边缘标记 | [小地图底图](phase-2/map/minimap-base.png)、[带标记小地图](phase-2/map/minimap.png) |
| 动线盲测与遮挡视频 | 8 个规则代理探针全部通过（不使用切出）；6 条路线 × 60 Hz × 16:9/20:9 遮挡与退路指标；16:9 与 20:9 路线 AVI | [盲测 JSON](phase-2/map/blind-route.json)、[遮挡指标](phase-2/map/occlusion-metrics.json)、[16:9 出营](phase-2/map/route-camp-exit-16x9.avi)、[16:9 支路回环](phase-2/map/route-loop-side-16x9.avi)、[20:9 支路回环](phase-2/map/route-loop-side-20x9.avi) |
| 正常入口只接已验证的 Go 边界 | 地图样板只在隔离预览运行；编译服务端视图仍严格白名单 `bounds_m` / `spawn_xz_m`，Go 测试验证可加载与非法边界拒绝；正常联机仍使用 12 × 12 m Phase 1 测试地图 | `apps/server/main_test.go`、`map_check.json` 的 `server_view_keys` |
| 低档仍可读道路与贴地关系 | 标准/低档均实拍营地与果园多人场景；低档关闭动态阴影与 3D MSAA，道路色带、铺装砖缝、角色接触影、矮墙与树冠轮廓仍可辨 | [低档营地](phase-2/map/camp-spawn-low.png)、[低档果园](phase-2/map/multiplayer-orchard-low.png) |

## 地图布局与显式元数据

`map.mossgate_border` 的逻辑空间全部写在 `layout` 中，由 `shared/schemas/map.schema.json` 约束并由 `tools/content_pipeline/build_maps.py` 语义校验；Schema v1 保持 Phase 0 fixture 兼容，`layout` 与 `scene_glb` 为可选扩展。沿用 [ADR-005](../decisions/README.md) 的 Blender + GLB + 显式白名单路线，没有新增架构选型。

| 项目 | 内容 |
| --- | --- |
| 边界与出生 | 96 × 72 m，中心原点；出生 `[-31.5, 19.5]` |
| 坐标与碰撞半径 | +Y 向上、XZ 平面、米；角色半径 0.4 m |
| 安全区 | `safe.camp_yard` 矩形 `[-43.5, 12.5]…[-28.5, 29.5]`，纯色铺装与边界设施对齐 |
| 可行走区（5） | `walk.camp_yard`、`walk.camp_road`（3.4 m 走廊）、`walk.main_corridor`（4.0 m）、`walk.side_corridor`（4.0 m）、`walk.altar_arena`（24 × 24 m 多边形） |
| 阻挡体（11） | 旧门双柱（净宽 1.72 m，与 `asset.waygate_arch` 一致）、营火、铁匠炉、营地旗、路牌、岩台、果园三段矮墙、根冠祭坛 |
| 锚点（9） | `spawn` / `return` 各 1，`gate` 2（营地侧/野外侧），`junction` 1，`arena_entry` 2（主路/支路），`retreat` 2（北/南） |
| 地标（8） | 旧月门（`gate`，预览绑定 `asset.waygate_arch`）、营火、铁匠炉、营地旗、路牌、岩台、果园矮墙、根冠祭坛；均带 `approach_xz`、半径、高度、遮挡标签与小地图符号 |
| 道路（3） | `road.camp` 3.4 m、`road.main` 3.8 m、`road.side` 3.6 m；主/支路在路岔汇合并各自进入祭坛场地 |
| 遭遇与 BOSS 槽位（5） | `slot.wilds_first` 3×守林兽（首遇，门距 18.53 m）、`slot.wilds_fork` 3×守林兽 + 1×长老、`slot.wilds_terrace_south` 2×守林兽 + 1×长老、`slot.wilds_orchard` 3×守林兽 + 1×长老、`slot.boss_altar` 1×苔骨巨像（场地中心南侧 `[30, -12]`） |
| 遮挡体（20） | 门楼 1（`fade_candidate`）；旗、路牌、岩台、果园墙、果园树冠、祭坛与 10 组树丛/3 组岩石为 `reposition_first` |
| 验证路线（6） | `route.camp_exit` 23.07 m、`route.return_to_camp` 23.58 m、`route.loop_main` 45.79 m、`route.loop_side` 77.71 m、`route.retreat_north` 74.44 m、`route.retreat_south` 106.36 m |
| 小地图 | 768 × 576 px、0.125 m/px、原点 `[384, 288]`、北向 `-z`；锚点：北 `[0,-36]→[384,0]`、南 `[0,36]→[384,576]`、西 `[-48,0]→[0,288]`、东 `[48,0]→[768,288]` |
| 相机与遮挡策略 | 方位角 35°、俯仰 42°、跨度跟随 7.0 / 拥挤 8.2 / 评审 14.0 m；策略顺序固定 `composition_placement → camera_height → local_cutaway` |

网格可达性由编译器的 0.25 m BFS 从出生点校验，覆盖全部锚点、地标接近点与槽位；路线按 0.5 m 采样检查位于可行走区并避开按 0.4 m 膨胀的阻挡体，`map_check.gd` 另在引擎中以布局阻挡体建立第一层 `StaticBody3D` 并对 745 个路线采样做 `intersect_shape` 复验。

## 场景生成与画面

- **单一数据源。** `production/art/maps/mossgate_border.json` 仅保存 seed 2041、原创色板、地面网格/道路衰减/铺装尺度与树岩分段参数；所有逻辑位置来自地图 `layout`。`production/generators/map_scene.py` 用 Blender 4.5.17 LTS 固定 CLI 生成地面、营地铺装、拒马、灯柱、营火、铁匠炉、旗面、路牌、岩台、果园矮墙与果树、根冠祭坛、警戒地环与场边矮墙、石墙、树丛与岩石，并按材质合并为 18 个网格节点导出单一 GLB。
- **实测规模。** `scene-report.json`：35,620 三角面、19,532 顶点、18 材质、1,453,372 字节；包围盒 `[-48, -0.04, -36]…[48, 6.55, 36.46]`（树冠略越出 Z 边界的 0.46 m 为自然外伸，检查容差内）。最大网格为地面 13,824 三角面，松树与树梢各 5,168 面，木件 4,110 面，其余均小于 1,400 面。
- **地面与低档。** 97 × 73 顶点地面使用顶点色 R=道路权重、G=明暗变化、B=铺装权重，由 `map_ground.gdshader` 混合路肩/泥土、道路与铺装色；低档关闭实时方向阴影与 3D MSAA，保留角色/怪物接触影。道路带、铺装网格、岩台与树丛在低档仍能读出高差与贴地关系。
- **可复现。** 相同输入重复运行 `map_scene.py` 产生同一 GLB 哈希 `535c0980487776ea9f7438f8690a8568d243deb0f5ecf85e0d30dd8aadc20f85`，`minimap.py` 产生同一 PNG 字节；场景哈希写入客户端视图并计入内容版本 `bc91280ff1a17edbe95e5b2c64387cfef6ec655ea419ed4139f0210f308adb8d`。
- **来源与权利。** 全部为 Mini Legend 原创程序化几何、顶点色与着色器，无外部模型/贴图/扫描/AI 生成内容，记录见 [2.4 SOURCES](../../production/art/phase2_4/SOURCES.md)。

## 小地图

`tools/content_pipeline/minimap.py` 仅用 Python 标准库（`zlib`/`struct`）按编译后的 `layout` 直接绘制 768 × 576 PNG：底色、可行走多边形/走廊、安全区、道路边线与中线、阻挡体/矮墙、岩台与果园/树丛/岩石轮廓、地标符号、四方位边缘锚点标记。`map_check.gd` 验证 PNG 尺寸、四个方位锚点的世界坐标到像素变换、边缘亮色标记像素和出生点像素非背景；预览 `minimap` 模式在同位置叠加北向、出生点与地标名，并进行人工对照。底图与主场景共用同一坐标与内容版本，后续角色坐标映射可直接复用 `origin_px` 与 `meters_per_px`。

## 编译边界、Go 契约与自动化

- **Schema 与语义校验。** `build_maps.py` 新增布局检查：集合逻辑 ID 唯一、边界与出生点/安全区、锚点角色/数量与可行走、道路种类与岔路/入口回环、路线不穿阻挡、遮挡标签交叉引用、地标接近点可行走、石门与祭坛必备、首遇 18–24 m、编组 3–5 只、组间最近邻 12–18 m、BOSS 场地约 24 × 24 m 且至少两个入口锚点、恰好一个 BOSS 槽位、小地图四方位锚点一致、相机策略顺序固定，以及 0.25 m 网格 BFS 可达性。
- **客户端/服务端隔离。** 客户端视图新增 `scene`、`scene_sha256` 与 `layout`（以及既有 `display_name`、`preview_asset`），服务端视图仍严格只含 `bounds_m`、`spawn_xz_m`；`map_check.json` 实测 `server_view_keys = ["bounds_m", "spawn_xz_m"]`。多清单目录加载已支持 9 件资产清单与 Phase 0 标尺清单同批编译。
- **测试。** `tools/content_pipeline/test_build_maps.py` 23 项（含 15 项布局正反例）与 `test_minimap.py` 3 项，共 26 项通过。Go 新增 `TestLoadWorldConfigAcceptsCompiledBundleWithMapSample`、`TestLoadWorldConfigRejectsInvalidSampleBoundary`，`go test ./...` 通过。`apps/client/tests/maps_smoke.gd` 通过并纳入 `make client-check`，验证客户端视图保留 Phase 0 fixture 与详细地图字段、无服务端字段且场景/预览资产可解析。
- **Godot 地图检查。** `map_check.gd` 无头通过：编译视图与 fixture 形状、场景文件路径/SHA-256/导入、18 网格与 35,620 三角面、18 个材质、包围、小地图与四方位锚点、阻挡体碰撞查询（石台中心与门柱必命中；全部路线采样/锚点/地标接近点/槽位/出生点/门中心畅通）；日志 `PASS Phase 2.4 map metadata, scene import, collision boundary and minimap anchors`，指标写入 [map-check.json](phase-2/map/map-check.json)。
- **失败路径。** `capture.sh` 逐一验证 6 个非法参数（`--mode=unknown`、`--quality=ultra`、`--span=gigantic`、`--anchor=anchor.missing`、`--route=route.missing`、`--spot=nowhere`）均退出码 2；编译器 15 项布局负例覆盖缺场景、路线穿阻挡、首遇距离/编组/间距、BOSS 场地、地标接近受阻、出生点越出安全区、小地图锚点漂移、未知编组资产、重复逻辑 ID、未知入口锚点与相机策略顺序。

## 动线盲测（规则代理）

`review.gd --mode=blind` 用无切出的正交相机射线与屏幕范围代理检查 8 个关键观察位；`blind-route.json` 记录 `method: rule_proxy_camera_visibility`、`passed: true`、`uses_cutaway: false`。**这是自动可见性代理，不替代人工盲测走查。**

| 探针 | 位置 / 跨度 | 预期可见 | 实测可见 | 结果 |
| --- | --- | --- | --- | --- |
| `first_target_at_spawn` | 出生点 `[-31.5,19.5]` / 跟随 7 m | 旧月门、营火 | 旧月门、营火 | 通过 |
| `lookback_at_gate_wilds_follow` | 门外 `[-25.6,20]` / 跟随 7 m | 旧月门 | 旧月门 | 通过 |
| `lookback_at_gate_wilds_review` | 门外 / 评审 14 m | 旧月门、营地旗 | 旧月门、营火、营地旗 | 通过 |
| `fork_cue_follow` | 路岔 `[-3,18]` / 跟随 7 m | 路牌 | 路牌 | 通过 |
| `fork_overview` | 路岔 / 评审 14 m | 路牌 | 路牌、岩台 | 通过 |
| `side_loop_terrace_cue` | 支路岩台南 `[11,30]` / 评审 14 m | 岩台 | 岩台 | 通过 |
| `side_loop_orchard_cue` | 支路果园东 `[19,29]` / 评审 14 m | 果园矮墙 | 果园矮墙 | 通过 |
| `arena_two_exits` | 祭坛场地 `[30,-12]` / 评审 14 m | 根冠祭坛、主/支路入口锚点 | 根冠祭坛、两个入口锚点 | 通过 |

所有探针 `occluded_landmarks` 为空，未使用门楼切出。**人工盲测记录待补**：首次进入后第一眼指出的目标、首次错误转向位置与原因、退回营地途中的遮挡位置、角色越过各大地标时的遮挡时长，以及 16:9 与 20:9 录像的人工复核结论。

## 遮挡、退路与处理顺序

遮挡采样按 4 m/s、60 Hz 沿 6 条路线运动，在每个 `16:9` 与 `20:9` 画幅分别统计角色头/胸遮挡（`head_hidden` / `chest_hidden` / `both_hidden`）、最长连续头胸同时遮挡、命中的遮挡网格，以及沿路线后方 3 m 的退路探测点被遮挡情况；`raw` 为未处理原始几何，`mitigated` 为当前策略（仅旧月门局部淡出）后的结果。两个画幅因相机保持纵向跨度（`KEEP_HEIGHT`）在本样板上结果一致。指标见 [occlusion-metrics.json](phase-2/map/occlusion-metrics.json)。

| 路线 | 原始 头/胸/同时（采样） | 原始最长同时遮挡 | 命中的遮挡体 | 原始退路被遮（采样）/最长 | 处理后 同时遮挡 / 命中 / 退路被遮 |
| --- | --- | --- | --- | --- | --- |
| `route.camp_exit` 出营 23.07 m | 16 / 18 / 15 | 250 ms（1 段，`t=0.83 s`，`[-28.19,19.87]→[-27.26,19.97]`） | `SM_WaygateArch` 34 | 21 / 350 ms，首次于 `[-25.39, 20.0]` | 0 / 0 / 0 |
| `route.return_to_camp` 回营 23.58 m | 16 / 17 / 15 | 250 ms（1 段，`t=4.70 s`） | `SM_WaygateArch` 33 | 20 / 333 ms，首次于 `[-30.04, 20.23]` | 0 / 0 / 0 |
| `route.loop_main` 主路回环 45.79 m | 0 / 0 / 0 | 0 ms | 无 | 0 / 0 ms | 0 / 0 / 0 |
| `route.loop_side` 支路回环 77.71 m | 0 / 0 / 0 | 0 ms | 无 | 0 / 0 ms | 0 / 0 / 0 |
| `route.retreat_north` 北退路 74.44 m | 17 / 18 / 15 | 250 ms（1 段，`t=17.55 s`） | `SM_WaygateArch` 35 | 21 / 350 ms，首次于 `[-30.06, 19.66]` | 0 / 0 / 0 |
| `route.retreat_south` 南退路 106.36 m | 16 / 18 / 15 | 250 ms（1 段，`t=25.52 s`） | `SM_WaygateArch` 34 | 20 / 333 ms，首次于 `[-30.08, 19.66]` | 0 / 0 / 0 |

- **构图摆位优先。** 早期支路侧的果园树冠与岩台边缘在路线和退路上造成遮挡：将果园树冠移入矮墙围合的院内 `[25.2, 18.4]`、调整岩台位置到 `[12, 19.5]` 并移去顶部测绘石后，`loop_main` / `loop_side` 原始头胸遮挡均为 0，全部路线 `off_screen` 与 `retreat_offscreen` 为 0。果园树冠在布局中标记 `policy: reposition_first`。
- **相机高度其次。** 保持 2.1 已定的 35°/42° 高位正交镜头与 7 m 跟随跨度，不为单点遮挡降低镜头；本样板不需要启用第二级策略。
- **局部切出最后。** 只有旧月门标为 `fade_candidate`：穿越门洞时原始 250 ms 的头胸同时遮挡与 333–350 ms 的退路遮挡全部来自门楼网格；预览在门楼遮挡聚焦角色时把门楼材质 alpha 降至 0.22，处理后所有路线头胸/退路遮挡归零。旧门地标累计穿越统计同样从原始 250 ms（96 个地标范围内采样中的 15 个同时遮挡）降至 0。关闭切出与开启切出对照见 [对照图](phase-2/map/gate-cutaway-contrast.png)（左关右开，关时角色被门楼完全挡住，开时透过门楼可见角色）。
- **证据视频。** `route-camp-exit-16x9.avi`（出营穿门，16:9）、`route-loop-side-16x9.avi`（支路回环，16:9）、`route-loop-side-20x9.avi`（支路回环，20:9），均为 Godot Movie Maker 12 FPS 固定步长录制的 MJPEG AVI。当前环境缺少系统 ffmpeg 解码器，未转码为 WebP/GIF；AVI 可由带 MJPEG 支持的播放器打开，人工复核与转码待补。
- **多人同屏。** `multiplayer` 模式是本地同时摆放 3 名守门人与对应怪物/精英/BOSS 的构图评审（不是网络同步测试）：`multiplayer-gate`、`multiplayer-orchard`、`multiplayer-orchard-ultrawide`（1200 × 540）、`multiplayer-orchard-low`、`multiplayer-arena`。遮挡指标为单聚焦角色，多人遮挡的人工评审仍待进行。

## 画面证据

| 用途 | 文件 |
| --- | --- |
| 总览（96 × 72 m 整图，88 m 跨度） | [overview.png](phase-2/map/overview.png) |
| 槽位与怪物布位总览 | [slots-overview.png](phase-2/map/slots-overview.png) |
| 营地跟随 / 评审跨度 / 低档 / 20:9 超宽 | [follow](phase-2/map/camp-spawn-follow.png)、[review](phase-2/map/camp-spawn-review.png)、[low](phase-2/map/camp-spawn-low.png)、[ultrawide](phase-2/map/camp-spawn-ultrawide.png) |
| 门外回望营地 | [gate-wilds-lookback.png](phase-2/map/gate-wilds-lookback.png) |
| 路岔跟随 / 评审跨度 | [fork-follow.png](phase-2/map/fork-follow.png)、[fork-review.png](phase-2/map/fork-review.png) |
| 岩台接近 / 果园接近 | [terrace-approach.png](phase-2/map/terrace-approach.png)、[orchard-approach.png](phase-2/map/orchard-approach.png) |
| BOSS 场地评审跨度 | [boss-arena-review.png](phase-2/map/boss-arena-review.png) |
| 多人同屏（门 / 果园 / 果园低档 / 果园超宽 / 祭坛） | [gate](phase-2/map/multiplayer-gate.png)、[orchard](phase-2/map/multiplayer-orchard.png)、[orchard low](phase-2/map/multiplayer-orchard-low.png)、[orchard 20:9](phase-2/map/multiplayer-orchard-ultrawide.png)、[arena](phase-2/map/multiplayer-arena.png) |
| 门楼切出关 / 开 / 对照 | [off](phase-2/map/gate-cutaway-off.png)、[on](phase-2/map/gate-cutaway-on.png)、[contrast](phase-2/map/gate-cutaway-contrast.png) |
| 小地图底图 / 带标记叠加 | [minimap-base.png](phase-2/map/minimap-base.png)、[minimap.png](phase-2/map/minimap.png) |
| 评审拼图 | [map-review-sheet.png](phase-2/map/map-review-sheet.png) |
| 路线录像 16:9 出营 / 16:9 回环 / 20:9 回环 | [AVI 1](phase-2/map/route-camp-exit-16x9.avi)、[AVI 2](phase-2/map/route-loop-side-16x9.avi)、[AVI 3](phase-2/map/route-loop-side-20x9.avi) |
| 数据记录 | [map-check.json](phase-2/map/map-check.json)、[occlusion-metrics.json](phase-2/map/occlusion-metrics.json)、[blind-route.json](phase-2/map/blind-route.json)、[scene-report.json](phase-2/map/scene-report.json)、[capture-timings.json](phase-2/map/capture-timings.json) |

## 构建耗时、环境与复现

环境为 AMD EPYC 7542、Linux 3.10.0、Blender 4.5.17 LTS、Godot 4.7.2、Python 3.11、Xvfb 与 Mesa 21.2.6 llvmpipe（OpenGL 4.5 Compatibility）。

| 阶段 | 本轮实测 |
| --- | ---: |
| 资产流水线重建（9 件资产、36 张贴图，作为地图预览前置） | 22.93 s（22,933 ms） |
| Blender 生成地图 GLB 与场景报告 | 1.19 s（1,193 ms） |
| 内容编译（地图 + 小地图底图） | 5.06 s（5,060 ms） |
| Godot 隔离工程导入 | 6.00 s（6,003 ms） |
| Godot 无头 `map_check.gd` | 408 ms |
| 无头遮挡采样（6 路线 × 2 画幅 × 原始/处理） | 669 ms（5267 个 60 Hz 采样 × 原始/处理） |
| 无头盲测代理（8 探针） | 596 ms（8 探针） |
| 20 张截图（含进程启动与软件渲染） | 单张 1.45–3.09 s（小地图 1.45 s，其余 2.19–3.09 s；20 张合计 52.4 s） |
| 3 段 12 FPS 路线录像（AVI） | 7.02 s / 16.09 s / 15.93 s（74 / 238 / 238 帧，12 FPS；CPU 渲染均值 39.50 / 40.15 / 37.90 ms/帧，llvmpipe 软件路径） |

复现命令（主机缺少独立 `rg` 时确保兼容脚本在 `PATH` 中）：

```sh
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender PYTHON_BIN=/path/to/python \
  RENDERER=gl_compatibility make phase2-4-preview
make content-test
make phase2-asset-test
make server-check
make client-check
```

`make phase2-4-preview` 依赖 `client-import`（含 `asset phase2-assets map-scene content`），在独立目录 `build/phase2-4-preview/project` 导入并检查，证据输出到 `build/phase2-4-preview/` 并复制到 `docs/reports/phase-2/map/`。`make map-scene` 可单独重建场景 GLB；`make content` 现构建 Phase 0 标尺、9 件资产清单与地图场景并编译双端视图。

## 缺口与下一步

- **人工评审待办。** 本报告只有自动检查、规则代理与本地截图；地图/技术美术尚未人工确认构图、配色、道路可读性、地标辨识与低档效果，也未完成真实人工盲测走查（第一目标、首次错误转向、退路被挡位置、跨地标遮挡时长）。16:9 与 20:9 AVI 需人工播放复核；当前环境未安装 ffmpeg，未转码 WebP/GIF。
- **正常入口未接入。** 地图样板仅在隔离预览运行；正常联机仍是 12 × 12 m Phase 1 权威边界。将 96 × 72 m 逻辑边界、可行走区、阻挡体与出生点接入 Go 权威移动和 Godot 场景装载属于后续整合（2.5/2.7 或独立任务），需要重新验证服务端边界、碰撞与客户端同步视图；不在本轮假装已接入。
- **遮挡切出仅在预览。** 门楼局部淡出由预览材质复制实现，尚未固化为正式场景/渲染配置；退路与多人遮挡指标只为单聚焦角色，多角色/怪物叠层与危险预警优先级未量化。人工评审若要求更多切出体，应按 构图 → 相机 → 局部切出 的顺序记录。
- **画面完成度。** 场景为原创低面数程序化样板：地面为单平面，仅以顶点色和着色器表达道路/铺装/明暗；无正式水体、高度差、建筑室内或手绘纹理；部分地标（果园树冠、祭坛）造型较简，远景地图外为背景色。正式美术与 2.5/2.6 的 HUD/反馈会进一步打磨。
- **范围限制。** 仅验证 XZ 平面单加载单元；复杂高度差、刷新、传送、大陆准入、寻路与多人同步沿后续阶段；未测真机、移动 GPU、帧时间/内存长跑、20/50/100 实体阶梯与包体体积；Mobile 渲染器因本机无 Vulkan ICD 未重拍；托管 CI 仍未重跑。
- **下一步。** 由美术/技术美术在地图评审中确认动线、构图、遮挡切出与低档可读性，并安排一次人工盲测；随后按评审意见修正摆位/构图，计划将地图边界与场景接入正常联机入口，并推进 2.5 HUD/触控与 2.6 反馈样板。
