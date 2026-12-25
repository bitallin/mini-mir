# 游戏镜头系统与多人战斗视图验收报告

2026-12-25 · 环境：Linux x86-64（内核 3.10.0-1160.95.1.el7.x86_64，128 逻辑 CPU）、Python 3.11.15、Go 1.27.5、PostgreSQL 16.16 临时容器、Godot 4.7.2 stable（`gl_compatibility` / OpenGL，Xvfb + Mesa llvmpipe 21.2.6 软件光栅化）。**llvmpipe 帧率与 draw call 仅作像素/兼容性和相对对照证据，不代表手机 GPU 帧率。**

## 1. 最终参数（全部地图统一，配置驱动）

| 参数 | 最终值 |
| --- | --- |
| 投影 / 方位 | 正交 `KEEP_HEIGHT`，固定方位 35° |
| 俯角 `pitch_deg` | **56.0°**（需求区间 50–65°） |
| 常态 / 拥挤跨度 | **12.6 m / 14.0 m**（主角纵向屏占比 7.37% / 6.63%） |
| 缩放范围 | 10.4–14.0 m（8.93%–6.63%），步进 1.1，键盘 `=`/`-`/`0`、滚轮、双指捏合 |
| 跟随 | 阻尼 10.0，死区 0.25 m，前探 1.0 m，目标偏置 0.10 / 上限 2.0 m，`bounds_margin_m=0` |
| 边界 | 视口先夹紧在地图矩形内；主角将离开屏幕中央 24%–76% 安全区时按最小幅度放宽，镜头中心不离开地图 |
| 遮挡顺序 | `composition_placement → camera_height → local_cutaway`；局部消隐半径 1.8 m、扩张 0.14、reach 12 m、强度 1.0 |
| LOD 阈值 | 主角投影高度 <40 px 时非关键单位切 LOD1；关键单位（自身/锁定/预警/BOSS）恒 LOD0 |
| AOI 半径 | `interest_radius_m = 20.0 m`（覆盖 20:9、14 m 跨度四角最远 19.97 m） |
| 900×480 等窄屏 | 仍由安全区布局处理；本次渲染验收覆盖 16:9（960×540）、19.5:9（1170×540）、20:9（1200×540） |

16:9 默认地面视野 **22.4 × 22.53 m**（旧版 42°/7 m 为 12.44 × 9.42 m）；19.5:9 为 27.3 × 22.53 m；20:9 为 28.0 × 22.53 m。拥挤时 16:9 为 24.89 × 25.04 m、20:9 为 31.11 × 25.04 m。设计依据、公式与调研见 [镜头系统设计](../design/CAMERA_SYSTEM.md)。

## 2. 实现清单

- **镜头**：新增 `apps/client/combat/combat_camera.gd`（配置解析、正交投影、死区/前探/目标偏置、缩放、边界安全区、拥挤跨度、震动/轻推解耦、调试预设与状态快照）；`combat_stage.gd` 接入并将输入/镜头/遮挡/LOD/VFX 预算分层。
- **遮挡**：新增 `combat/map_cutaway.gdshader`，对合并地图材质按正交视线走廊做 Bayer 抖动消隐，保留地面/布料/水/熔岩/发光/黄铜等材质。
- **标签/HUD**：`combat_hud.gd` 重写世界标签为“优先级 + 距离档位 + 矩形碰撞/HUD 避让”，记录 `label_stats`；新增紧凑 HUD（自动 ≥28 单位或 `H` 手动）、“展开”按钮与 `combat_playfield()`；暴露 `zoom_requested(factor)` 与双指/键/滚轮输入。
- **LOD/阴影/VFX**：`combat_actor.gd` 支持动态 LOD0/LOD1 与 `cast_shadow` 切换；`combat_stage.gd` 按主角投影高度/关键单位位置每 0.16 s 更新预算，拥挤时限制拖尾/闪光/技能/圆环/斩击/火花/残影/远距强度并抑制普通非焦点命中浮字。
- **内容/校验**：`shared/schemas/map.schema.json` 固化相机字段与范围；`build_maps.py` 校验 35° 方位、俯角 50–65°、6–9% 屏占比、跨度顺序、缩放/遮挡参数、策略顺序与 AOI 覆盖；21 张地图统一配置并重新编译内容（内容版本 `103ac720…`）。
- **AOI/网络**：`apps/server/world.go`/`combat.go` 在 20 m 兴趣半径下压缩快照：远端名称首次可见/改名才下发（客户端 `world_connection.gd` 跨快照保留名字）、非基线位置毫米量化、远端战斗状态与指纹按广播 Tick 复用缓存。协议版本仍为 2。
- **测试/工具**：新增 `apps/client/tests/camera_smoke.gd`、`apps/client/tests/camera_bench.gd`、`tools/camera/check.py` 与 Makefile 目标 `camera-check`/`camera-e2e`。

## 3. 同场景镜头参数对比（960×540，主城，同一主角/掉落/任务）

| 预设 | 俯角/跨度 | 主角屏占比 | 地面视野 | Draw Calls | 评价 |
| --- | --- | --- | --- | --- | --- |
| `00_legacy_42deg_7m` | 42° / 7.0 m | 17.62% | 12.44 × 9.42 m | 130 | 旧版：主角过大、同屏信息少、纵深压缩明显 |
| `01_candidateA_50deg_14.8m` | 50° / 14.8 m | 7.21% | 26.31 × 23.02 m | 146 | 视野最大，但纵深/屏占比接近下限，远景略散 |
| `02_candidateB_56deg_12.6m` | 56° / 12.6 m | 7.37% | 22.40 × 22.53 m | 138 | 视野与主角辨识平衡，纵深展开接近正方 |
| `03_candidateC_62deg_11.2m` | 62° / 11.2 m | 6.96% | 19.91 × 23.86 m | 138 | 俯角高但横向视野收窄，20:9 增益较小 |
| `04_final_56deg_12.6m` | **56° / 12.6 m** | **7.37%** | **22.40 × 22.53 m** | 138 | **选定**：P0 目标 6–9% 中位，16:9/20:9 兼顾，拥挤可平滑放大到 14 m |

截图：`docs/reports/camera/bench/presets_960x540/shots/`（5 张，全部 960×540 实测）。结论：保留候选 B（56°/12.6 m）；P0/P1 用 14 m 拥挤跨度、10.4 m 放大上限包围 6–9% 屏占比。100 单位场景下同场景五预设 draw calls 为 569（旧）→ 686/696（新 56°/12.6–14 m），更多单位/建筑进入视野是预期成本；LOD/阴影/VFX 预算在 50/100 场景单独计量。

## 4. 渲染场景验收（真实 `CombatStage` + 正式资产 + HUD + 镜头）

均使用 `tools/camera/check.py`（`camera_bench.gd`），每场景 24 帧采样；详细 JSON 在 `docs/reports/camera/bench/result.json`，每场景含 `result.json`、`godot.log` 与 `shots/`。实际同屏单位数来自 `visible_units`（玩家+怪物，不含 NPC/掉落）。

### 4.1 单人探索与三比例

| 场景 | 分辨率 | 同屏单位 | 主角占比 | 地面视野 | HUD | 标签 shown/candidates | FPS / p95 ms | Draw Calls / 三角面 | 峰值静态内存 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 主城探索 | 960×540 | 1 玩家 + 5 NPC + 2 掉落 | 7.37% | 22.4 × 22.53 m | 全量 | 2/3 | 17.3 / 69.86 | 138 / 67,665 | 148.4 MB |
| 主城探索 | 1170×540 | 同上 | 7.37% | 27.3 × 22.53 m | 全量 | 3/3 | 19.1 / 56.05 | 140 / 67,751 | 148.4 MB |
| 主城探索 | 1200×540 | 同上 | 7.37% | 28.0 × 22.53 m | 全量 | 3/3 | 17.7 / 63.99 | 140 / 67,751 | 148.4 MB |
| 熔炉深坑（副本） | 960×540 | 1 玩家 | 7.37% | 22.4 × 22.53 m | 全量 | 0/1 | 20.8 / 55.43 | 100 / 25,103 | 147.2 MB |

截图：`bench/explore_960x540/shots/explore.png`、`bench/explore_1170x540/shots/explore.png`、`bench/explore_1200x540/shots/explore.png`、`bench/explore_interior_960x540/shots/explore.png`、`bench/explore_zoom_in_960x540/shots/zoom_in.png`、`bench/explore_zoom_out_960x540/shots/zoom_out.png`、`bench/explore_zoom_out_1200x540/shots/zoom_out.png`。三比例下主角像素高度与 HUD 位置（安全区锚点）稳定，超宽只增加两侧地面；副本出生点靠边时边界安全区将主角拉回 HUD 外侧（主角约在画面 24%/18% 区域，未被身份/物品面板遮挡）。

HUD 安全区与有效战斗区域（`combat_playfield()` 实测口径，无刘海 540 高）：

| 分辨率 | 全量模式可用区 | 占视口 | 紧凑模式可用区 | 占视口 |
| --- | --- | --- | --- | --- |
| 960×540（16:9） | 508×362 | 35.5% | 912×460 | 80.9% |
| 1170×540（19.5:9） | 718×362 | 41.1% | 1122×460 | 81.7% |
| 1200×540（20:9） | 748×362 | 41.8% | 1152×460 | 81.8% |

手动缩放操作实测（`explore_zoom_*`）：16:9 放大到 10.4 m 时主角占比 8.93%、地面 18.5×18.6 m；16:9 缩小到 14.0 m 时 6.63%、24.9×25.0 m；20:9 缩小到 14.0 m 时 6.63%、31.1×25.0 m；均保持 HUD 安全区、标签避让与主角可辨，缩放夹紧在配置区间内。

### 4.2 建筑遮挡：局部消隐前后（同场景/同参数，主城 `--hero=-49,-9`）

- 关闭消隐：`bench/occlusion_no_cutaway_960x540/shots/occlusion.png` — 主角被前方房屋完全挡住，画面中看不到角色。
- 开启消隐：`bench/occlusion_cutaway_960x540/shots/occlusion.png` — 同一视图中主角从 Bayer 抖动窗口内可见，建筑屋顶/墙体其余部分保持完整；draw calls 110、三角面 56,531 两者一致（仅着色器 discard）。人工像素复核确认英雄剪影可辨。

### 4.3 50 单位群怪 + 技能命中

| 场景 | 分辨率 | 实际同屏单位 | 主角占比 | 紧凑 HUD | 标签 shown/candidates（类型） | FPS / p95 ms | Draw Calls / 三角面 | LOD0/LOD1 / 阴影视体 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 群怪（45 怪 + 5 玩家） | 960×540 | **50** | 6.63% | 是 | 11/12（掉落2、怪5、NPC1、同行3） | 9.0 / 125.54 | 457 / 126,832 | 11/44 / 32 |
| 群怪 | 1170×540 | **50** | 6.63% | 是 | 12/12（掉落2、怪5、NPC1、同行4） | 8.7 / 131.82 | 457 / 126,848 | 11/44 / 32 |
| 群怪 | 1200×540 | **50** | 6.63% | 是 | 12/12 | 8.7 / 128.53 | 457 / 126,848 | 11/44 / 32 |
| 群怪 + 焰轮斩暴击瞬间 | 960×540 | **50** | 6.63% | 是 | 11/12 | 9.4 / 109.31 | 457 / 126,832 | 11/44 / 32 |
| 群怪 + 焰轮斩暴击瞬间 | 1200×540 | **50** | 6.63% | 是 | 12/12 | 8.5 / 133.33 | 457 / 126,848 | 11/44 / 32 |

截图：`bench/crowd50_960x540/shots/crowd.png`、`bench/crowd50_1170x540/shots/crowd.png`、`bench/crowd50_1200x540/shots/crowd.png`、`bench/crowd50_combat_960x540/shots/crowd_combat.png`、`bench/crowd50_combat_1200x540/shots/crowd_combat.png`。技能瞬间可见主角橙色斩击/命中闪光、“暴击 -87” 浮字、锁定怪血条与扇形预警，普通怪名字被收起，只保留预警/锁定/BOSS/受伤血条与少量同行/NPC/掉落标签。

### 4.4 100 单位团战与低档

| 场景 | 分辨率/档位 | 实际同屏单位 | 主角占比 | 标签 shown/candidates | FPS / p95 ms | Draw Calls / 三角面 | LOD0/LOD1 / 阴影视体 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 团战（90 怪含 1 BOSS + 10 玩家） | 960×540 标准 | **100** | 6.63% | 15/17（掉落2、怪5、NPC1、同行7） | 7.5 / 141.67 | 696 / 175,782 | 11/94 / 43 |
| 团战 | 1170×540 标准 | **100** | 6.63% | 15/17 | 7.5 / 145.24 | 696 / 175,782 | 11/94 / 43 |
| 团战 | 1200×540 标准 | **100** | 6.63% | 15/17 | 7.5 / 140.01 | 696 / 175,782 | 11/94 / 43 |
| 团战 | 960×540 低档 | **100** | 6.63% | 15/17 | 11.5 / 98.81 | 620 / 132,103 | 0/105 / 0 |

截图：`bench/team100_{960,1170,1200}x540/shots/team100.png`、`bench/team100_low_960x540/shots/team100.png`。100 单位场景中主角（暖色披风+阴影）、锁定目标、BOSS“熔脉巨像”与 3 个扇形预警攻击可辨；普通怪无名字刷屏，同行在拥挤时仅近距（≤4.5 m）完整牌、中距紧凑名、更远单名。低档关闭 MSAA/实时阴影并强制 LOD1，软件帧率相对标准档 +53%（7.5→11.5 FPS），三角面 −25%、draw calls −11%。

> 说明：`team100` 与 `crowd50` 使用真实 `CombatStage`/正式资产/正式 HUD/镜头与预览快照（`PreviewLink`），用于可复现的渲染与信息密度压力测试；它们不是 50/100 个真实网络客户端。服务端真实上限仍为 24 活跃玩家/实例，多人真实网络场景见下一节。

## 5. 真实 PostgreSQL 16 + Go + Godot 端到端验收

真实 e2e 原始结果归档在 `docs/reports/camera/real_server/result.json`，截图在同目录。

### 5.1 多人 BOSS 与 PvP（`tools/warrior/versus_check.py`，真实双渲染客户端）

运行命令：`NO_PROXY=127.0.0.1,localhost make warrior-versus-e2e GODOT_BIN=/tmp/godot-bin/Godot_v4.7.2-stable_linux.x86_64`（本次直接执行对应 Python 命令；37.5 s）。

- 结果：**PASS**（scout、boss duo、pvp duel 全部通过；男 `asset.waywatcher` + 女 `asset.waywatcher_female` 两客户端）；Boss 为 `monster.ash_hound_alpha`，双人验证预警、`wild_charge` 打断/眩晕 20 Tick、六技能轮转、半血狂怒、合作贡献与击杀；营地外验证开放 PK、决斗邀请、PvP 击杀与复活。
- 真实 BOSS 战客户端帧采样：A 客户端 11.4 FPS / p95 131.59 ms / peak draw calls 622 / 148,466 三角面；B 客户端 11.4 FPS / p95 133.09 ms / peak 604。均与 Bench 50 单位接近，e2e 在新镜头下稳定通过。
- 截图：`real_server/boss_a_start.png`、`boss_a_telegraph.png`、`boss_b_interrupt.png`、`boss_b_death.png`、`pvp_a_duel_start.png`。新镜头下预警扇形、锁定/BOSS 血条、技能拖尾/浮字与同伴标签均可见。

### 5.2 主城/野外/副本探索与三张地图（`tools/travel/check.py`，真实双客户端 + 全 21 图）

运行命令：`NO_PROXY=127.0.0.1,localhost make travel-e2e GODOT_BIN=/tmp/godot-bin/Godot_v4.7.2-stable_linux.x86_64`；218.32 s，**PASS**（初始/持久化/重启恢复/低档全部通过；43 张标准 + 4 张低档截图；40+ 传送/寻路断言）。

- 初始阶段帧采样：17.5 FPS / p95 83.14 ms / peak draw calls 666 / 129,459 三角面；恢复阶段（跨图战斗/寻路密集）18.9 FPS / p95 73.92 ms / peak 1044 / 156,470 三角面；低档 34.5 FPS / p95 107.15 ms（低档采样窗口短，含切图峰值，仅作参考）。
- 截图：`real_server/travel_city_peer.png`（主城双人，同行标签与 HUD 正常）、`travel_wilds_spawn.png`（野外出生点、怪物/传送门标签）、`travel_bonecrypt2_arrived.png`（副本传送阵到达，靠边边界安全区生效）。

## 6. 服务端 AOI / 网络 / Tick 实测

工具：`tools/realm/check.py --scenarios capacity --load-warmup 5s --load-duration 10s`（临时 PostgreSQL 16 + Go 服务器 + worldload，64 会话、3 槽位 24/24/16、`map.nightfall_ashroad`、10 s 采样，2 次重复）。原始报告：`build/camera-load/repeat-aoi8/capacity/realm-load-64.json`、`build/camera-load/realm-capacity-opt3-{1,2}/capacity/realm-load-64.json`、`build/camera-load/realm-capacity/capacity/realm-load-64.json`。

| 版本 | AOI | 每快照可见玩家均值 | 下行 p95 | Tick p50 / p95 / p99 | 预算结果 |
| --- | --- | --- | --- | --- | --- |
| 旧 8 m 基线（重复实测） | 8 m | 14.83 | 19.21 KiB/s | 1.14–1.16 / 23.69 / 26.78 ms | 通过（对照） |
| 20 m AOI 未优化 | 20 m | 21.96 | **26.57 KiB/s** | 1.14 / 25.37 / 27.41 ms | 失败（超 20 KiB/s 与 25 ms） |
| 20 m AOI 优化后（两次） | 20 m | 21.96 | **19.22 / 19.23 KiB/s** | 1.26 / **9.15 ms**；1.19 / **8.88 ms** | **通过** |

优化项：远端名称仅首次/改名下发（客户端保留旧名）、非基线坐标毫米量化、远端战斗状态与指纹按广播 Tick 一次计算复用；峰值 RSS 30–32 MiB。旧 8 m 基线 tick p50 约 1.14–1.16 ms，优化后 p50 约 1.19–1.26 ms，主要收益在快照 Tick p95（25.37→~9 ms）与下行字节（−22%）。

## 7. 自动化与回归命令结果

| 命令 / 测试 | 结果 |
| --- | --- |
| `.venv/bin/python -m unittest discover -s tools/content_pipeline` | **69 tests OK**（311.4 s；含 schema/相机约束/build_maps/continent 等） |
| `.venv/bin/python -m unittest discover -s production/art/audio -p 'test_*.py'` | **7 tests OK**（3.7 s） |
| `cd apps/server && GOTOOLCHAIN=go1.27.5 go test ./... -count=1` / `go test -race ./... -count=1` / `go vet ./...` | **全部 ok**（含新增 `TestSnapshotWireCompactionOmitsRepeatedNamesAndQuantizes`；`TestInstanceMovementAndInputExpiry` 断言按毫米线精度更新；race 与 vet 退出码 0） |
| 客户端无头冒烟 13 项（`phase0`、`character_panel`、`warrior_panel`、`combat_feel`、`combat_hud`、`map`、`assets`、`maps`、`touch_move`、`mobile_entry`、`world_connection`、`realm_entry`、`camera_smoke` 等） | 全部 **PASS**；`camera_smoke` 的紧凑 HUD/滚轮/键/双指/双指状态清理在三比例循环通过，`combat_hud_smoke` 另在 960×540、1170×540、1200×540 分别运行并全部 PASS（布局/命中/热区/互不重叠）；`world_connection_smoke` 新增名字跨快照保留断言 |
| `.venv/bin/python tools/camera/check.py --godot <Godot 4.7.2> --output docs/reports/camera/bench` | **20/20 场景 PASS**，全部截图尺寸/非空校验、日志无 ERROR/SHADER ERROR、单位数匹配（详见 `bench/result.json`） |
| `make travel-e2e`（真实 PG/Go/Godot） | **PASS** 218.32 s（初始/恢复/低档/持久化） |
| `make warrior-versus-e2e`（真实 PG/Go/Godot） | **PASS** 37.5 s（Boss 双人/PvP/复活） |
| `make server-build` / `make worldload-build` | 通过 |

> 注：客户端冒烟为逐脚本直接执行（与 `client-check` 相同脚本集，未通过 `make client-check` 重跑包含 Blender 重建的完整目标）；`make camera-check` 目标与 `tools/camera/check.py` 逻辑一致，本报告工具输出由直接调用 `tools/camera/check.py` 产生。

## 8. 缺口、未测量项与后续

**已明确未测量或仅部分验证：**
- 真机 Android/iOS 触控（双指缩放、摇杆+技能同时操作、刘海/挖孔/曲面屏）、真实 WSS/移动网络延迟抖动丢包、长时 3–5 分钟稳态与 15 分钟热衰减、GPU 厂商差异、内存 PSS/VRAM。
- 人工美术/体验评审：世界标签字号/配色/遮挡窗口观感、低档观感、100 单位团战视觉噪音与疲劳度、首次体验者任务；当前仅记录技术截图与自动指标，未进行真人签收。
- 100 单位团战为本地渲染压测，不是 100 真实玩家网络实例；服务端容量按 24 活跃玩家/槽位验证，64 会话/3 槽压测只覆盖容量场景（`--scenarios capacity`），未重跑 realm 全套在线/视觉场景。
- 性能预算对照：Xvfb llvmpipe 软件光栅下 50 单位 457 draw calls、100 单位 696 draw calls 高于性能预算中“桌面/移动 GPU ≤160 draw calls（50 实体）”的初始调优阈值；帧时间同样不可直接对照 30/60 FPS 目标。LOD/阴影/VFX 限流已把 100 单位低档三角面降到 132k、draw calls 620、软件帧率 +49%，但进一步合批/材质图集优化与真机测量仍是后续工作。
- 遮挡消隐为合并地图网格上的窗口式抖动，未做逐地标淡出或更高精度的轮廓遮罩；地图遮挡摆位/美术评审仍待进行。
- 内容测试（69+7）、客户端导入、Go 全量测试/race/vet、客户端 13 项无头冒烟、渲染 20 场景与两套真实 e2e 均已执行通过；未执行包含 Blender 重建与全部阶段 e2e 的完整 `make check`。

## 9. 证据索引

- 设计/调研：[docs/design/CAMERA_SYSTEM.md](../design/CAMERA_SYSTEM.md)
- ADR：[ADR-020](../decisions/README.md)
- Bench 汇总：[docs/reports/camera/bench/result.json](camera/bench/result.json)
- 真实 e2e 摘录与截图：[docs/reports/camera/real_server/result.json](camera/real_server/result.json)
- 截图目录：`docs/reports/camera/bench/`（28 张：5 预设、3 比例探索、副本探索、3 缩放档位、遮挡前后、50 群怪/技能、100 团战/低档、100 团战预设对比）与 `docs/reports/camera/real_server/`（8 张：真实双客户端 BOSS/PvP/主城/野外/副本）。
