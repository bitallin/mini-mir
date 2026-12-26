# 战士统一攻击动画与战斗表现系统 · 验收报告

> 2026-12-27 · 对应 [ADR-023](../../decisions/README.md)、[设计说明](../../design/features/combat/warrior_attack_cycle.md)。
> 结论：**统一动作、Attack Cycle、服务端权威字段、VFX/SFX 分层与独立调试实验室均已完成并通过本地验证**；真实服务端 E2E（本机无 PostgreSQL/Docker）、真机与人工评审仍是缺口，见 §7。评审反馈（双手上举、双腿下蹲）后已把 `attack_overhead`、`combat_idle` 与 guard 返工为**右手单手纵劈 + 单腿前跨弓步（前腿屈膝承重、后腿蹬直）**，全部证据已按返工后的资产重新采集（§3 末、§4.1、§5）。

## 1. 结果摘要

| 项目 | 结果 |
| --- | --- |
| 动作资产 | 双体型各 15 条 30 fps 片段；普通攻击与 7 个非位移攻击技能（含烈火剑法）共用唯一 `attack_overhead`（27 帧 / 0.90 s，apex f3 0.10 s，contact f6 0.20 s）；**右手单手纵劈**（左臂蓄力前伸、命中后摆平衡），命中时左腿前跨屈膝承重、右腿后蹬伸直抬跟；删除三连击 a/b/c 与 7 条技能专属攻击片段；保留 `skill_wild_charge` / `skill_iron_vow` / `skill_battle_trance` |
| 资产构建 | `PASS Phase 2 assets: 73 assets, content 960c9952af0f…`；男性 LOD0 6,779 / LOD1 2,823 面，女性 6,853 / 2,851 面；Godot `--import` 无错误 |
| 运行时架构 | `combat_attack_catalog.gd`（数据驱动档案）+ `combat_attack_cycle.gd`（纯时钟）+ `combat_actor.gd`（单棵 AnimationTree 四相位状态机，单次播放锁，延迟 hit-stop）+ `combat_stage.gd`（单一入口、VFX/SFX 仅表现） |
| 服务端 | `combat.go` 快照新增 `swing_total` / `swing_impact`（omitempty），普通攻击命中判定改为 `swing == swingTotal − swingImpact`，所有清空路径归零；`go test ./...`、`go vet ./...` 通过 |
| 30 秒混战压测 | 40 次出刀（23 普攻 / 17 技能），命中前被替换 0、重复启动 0、命中误差最大 8.33 ms（固定 120 Hz 步长）、朝向漂移 0.0000°；所有攻击技能实际播放 `attack_overhead`，`skill.wild_charge` 播放 `skill_wild_charge` |
| 实验室取帧 | 133 张（8 朝向 × VFX 开/关 × 6 拍 + 摄影棚近景 2 张 + 9 技能 35 张），背景真实地图 `map.embermoon_city`，游戏机位 35°/56°/span 12.6 m |
| 录像 | 30 s 混战 VFX 开 / 关各 1 段（60 fps，1844 帧），0.25× 慢动作 1 段（1041 帧），近景 1 段（504 帧），均 H.264 MP4，`violations=0` |
| 性能（桌面真 GPU） | 960×540，RTX 4070 SUPER，Compatibility/OpenGL，垂直同步：VFX 开 59.2 FPS 均值 / 最低 39.9、77.4 draw calls、73,824 图元、静态内存峰值 62.9 MB；VFX 关 59.2 FPS / 40.0、71.9 calls、72,279 图元、57.3 MB |
| 自动化 | 客户端无头冒烟 14 项（含新增 `attack_cycle_smoke.gd`）全过；内容管线 69 项、Go 全量、工坊库 9 项、工坊字段冒烟通过；未通过/未运行项见 §7 |

## 2. 调研与参考

| 来源 | 采用要点 |
| --- | --- |
| [Godot AnimationTree](https://docs.godotengine.org/en/stable/tutorials/animation/animation_tree.html)、[AnimationTree 类](https://docs.godotengine.org/en/stable/classes/class_animationtree.html)、[AnimationNodeAnimation 类](https://docs.godotengine.org/en/stable/classes/class_animationnodeanimation.html) | 用 `AnimationNodeStateMachine` + 每状态 `BlendTree(AnimationNodeAnimation → AnimationNodeTimeScale)` 统一调度；`AnimationNodeAnimation` 自定义时间轴（`use_custom_timeline / start_offset / timeline_length / stretch_time_scale`）截取同一片段子区间；手动推进用于逐帧/慢放/无头测试 |
| [Legendary Mir · Combat](https://legendarymir.uk/guide/combat.html) | 传奇系近战普攻有固定基础前摇/命中延迟，攻击速度按比例缩短总时长；命中时刻保持稳定——本实现保持 `impact_ticks` 不变、只压缩总时长 |
| [State of Mir 开发日志 2026-11-20](https://stateofmir.com/en/news/20261120/) | 20 Hz 服务端帧上的动作/特效应与权威 Tick 对齐，客户端表现不另起时钟 |
| [Jason de Heras · Melee hit feel](https://www.jasondeheras.com/gamedesign/2021/4/23/how-do-3rd-person-melee-combat-games-communicate-game-and-hit-feel) | 清晰前摇蓄力→快速挥击→接触定格（hit-stop）→跟随/收势；命中瞬间的停顿、闪光、镜头反馈共同传达重量 |
| [SLYNYRD · Top-down attack animation](https://raymond-schlitter.squarespace.com/blog/2025/5/23/pixelblog-56-top-down-character-attack-animation) | 俯视角下挥砍轮廓需要远离身体、可辨读；只看姿态剪影也能分辨蓄力与命中 |

## 3. 现状审计与根因

1. **动作按“连段/技能”分裂**：`character.py` 曾为三连击 a/b/c 与 7 个攻击技能各自生成片段（共 25 条），普攻随机/顺序切片段，技能触发时用 `play_action` 抢占当前普攻，导致同一角色同一把武器出现多种出刀路线、节奏互不衔接。
2. **动画与事件双时钟**：`combat_stage._on_swing` 用旧连段表另起动画，同时快照/事件再驱动一次；攻速变化只压缩服务端 Tick，客户端动作长度与命中时刻脱节，出现“刀还没到就出伤害”或重复起手。
3. **表现逻辑与结果耦合**：`combat_feel.gd` 持有 `COMBO_ACTIONS` 与终结技判断，`combat_skill_fx.gd` 维护 `ANIMATIONS` 技能片段表，技能身份被写进动画选择而不是 VFX/SFX。
4. **俯视机位下举刀剪影不足**：原 apex 刀尖偏向正后上方，在 56° 固定俯视下朝向镜头（背对镜头）时被身体遮挡并透视缩短。
5. **拖尾与命中反馈偏弱**：采样拖尾中段透明度仅 0.18、刃缘 0.55，火花细短；逐日剑法远端火焰是一块平贴地面的圆盘，开天斩竖劈带存在感不足。
6. **缺少独立验收工具**：没有脱离服务端的调试场景，无法逐帧确认“关特效后仍能看清举刀/下劈”，也没有可自动断言的 30 秒混战不变量。

本轮实现中定位并修复的三个关键实现缺陷（已加回归测试）：

- `AnimationNodeAnimation.stretch_time_scale` 在 Godot 4.7 默认为 `true`，会把整段 0.9 s 源片段压缩到 `timeline_length`，导致四相位状态全部播放错误子区间 → 显式设为 `false`，并在 `attack_cycle_smoke.gd` 增加举刀高度回归断言。
- `profile_for` 把相位时长误当播放倍率、且后摇倍率取倒数 → 改为 `片段跨度 / 相位时长`，测试逐段校验 `跨度 ≈ 时长 × speed`。
- 命中定格延迟了命中 Tick（循环在冻结期间被暂停）→ 改为循环到达 `impact_reached` 时才应用冻结（延迟 hit-stop）。

**人工试玩复核与姿态返工（同日晚）**：实验室试玩反馈“武器在右手，应该右手单手向下砍；目前双手向上、双腿弯曲，应该单手单腿更自然”。审计确认：guard/combat_idle 与 `attack_overhead` 原为双手握杆，apex 双手上举且骨盆仅下沉 3–4 cm，contact 骨盆下沉 0.245 m、胸椎前折 52°、两膝弯曲均约 80°，读作“双手上举深蹲”。返工内容：

- `guard()` / `combat_idle_keys()`：改为右手单手斜垂持刀、左臂自然下垂（松握不握杆）、与髋同宽的直立预备站姿（骨盆下沉 3.5 cm、双膝约 27–30°）；`turn/hit/knockback/stun/revive/wild_charge/iron_vow/battle_trance` 首尾回到同一 guard，预览图确认衔接自然。
- `overhead_slash_keys()`：右臂独自举刀与下劈，左臂蓄力前伸、命中向后外侧摆开配重；蓄力时右腿蹬直顶高（膝约 16–17°）、左脚抬起前踏；contact 时骨盆较 apex 前移 0.25 m、下沉 4.5 cm，左腿前跨屈膝约 33°承重、右腿后蹬仅屈约 19°且脚跟抬起 30°，髋/胸由右转左约 35° 扭转、合计前倾 28°；刀身在 contact 为水平下 20°（刀环高约 0.72 m、刀尖约 0.62 m，前伸约 2.0 m 落在 2.15 m 木桩腰腹），跟随段继续下扫到 28–31°，收招全程刀尖离地 ≥ 0.04 m（guard 0.08 m）。
- 实验室脚本化 demo 收尾缺陷：到达 `duration` 后若仍有排队/缓冲输入会被再触发一刀，使 `--slow` 录像片段永不结束；新增 `combat_debug_sim.clear_input()` 并在 `_on_swing_started` 中阻止结束后的再次排程，`--slow=0.25 --duration=4.2` 稳定收尾 1041 帧；交互式“30 秒混战演示”按钮结束后不再退出窗口（只有命令行 `--demo` 才自动退出）。
- 命中边界 hit-stop 缺陷（实时试玩中暴露）：`freeze_animation_at_impact` 原用 `time_to_impact() > 0.0005` 判断“是否已越过命中边界”；当循环恰好停在边界前 < 0.5 ms（浮点余量）时被误判为已越过，命中定格在命中前一帧生效并暂停循环时钟，使该次命中被延后 3–4 帧（实时采样观测到 half_moon 50 ms、sky_cleave/sun_chase 66.6 ms 漂移）。改为 `AttackCycle.impact_pending()`（以 `_impact_emitted` 为准），实时演示与 12 s 性能采样多次重跑均 `violations=0`；`attack_cycle_smoke.gd` 新增 3b 组回归断言（在边界前 0.1 ms 请求 hit-stop，下一步必须命中）。实验室实时容差同时改为跟随“本次出刀以来最大帧步长”，避免单帧系统卡顿误报。

## 4. 交付内容

### 4.1 统一动作（`production/generators/character.py`）

- `overhead_slash_keys(frames=27)`：f0 guard → f2 gather → f3 apex → f4 apex hold → f5 drop → f6 contact → f8/f11 follow-through → f16/f21 rise → f27 guard；**右手单手纵劈 + 前跨弓步**，双骨 IK 定位双脚，发力顺序为后腿蹬伸顶高 → 髋前送/转动 → 胸椎扭转与肩带（`shrug` 22→6）→ 右臂挥砍，左臂反向摆动，披风/战袍/羽饰滞后。逐帧侧视轮廓见 [silhouette_side_sequence.png](keyframes/silhouette_side_sequence.png)，正/背 3/4 见 [silhouette_front_back_views.png](keyframes/silhouette_front_back_views.png)，三拍 3/4 序列见 [preview_beats_3quarter.png](keyframes/preview_beats_3quarter.png)。
- apex 刀身在头盔右上方（向上为主、略向右后倾，右臂单手举过头顶），8 个朝向在固定机位下都能看到举起的刀环；contact 前腿屈膝承重、后腿蹬直抬跟，刀从肩上方沿矢状面下劈到木桩腰腹高度。
- 片段集：`idle, combat_idle, move, run, turn, attack_overhead, hit, knockback, stun, death, revive, interact, skill_iron_vow, skill_battle_trance, skill_wild_charge`。

### 4.2 数据与运行时

见[设计说明](../../design/features/combat/warrior_attack_cycle.md)。要点：

- `combat_attack_catalog.gd`：`profile_for` 产出唯一时间轴（分段状态、片段区间、倍率），`blade_trail_window` 推导拖尾窗口，`effective_swing_ticks` 镜像 Go，`with_clip_length` 用真实片段长度换算专属手势倍率。
- `combat_attack_cycle.gd`：纯时钟，三段相位 + 命中/完成/替换/中止事件与计数。
- `combat_actor.gd`：单棵 AnimationTree；`begin_attack_cycle / cancel_attack / freeze_animation_at_impact / lunge / snap_facing / manual_advance`；`attack_started / phase_changed / impact / finished / aborted` 信号。
- `combat_stage.gd`：`_update_player_transition` 在快照切到出刀时构造 profile 并锁朝向启动循环；`_on_swing / _on_skill_swing` 只做 VFX/SFX；`_on_hit` 去终结技分支并统一 `hit_feedback(skill_id, crit, weapon)`；`LOG` 记录 `combo_actions`（普攻实际片段）与 `skill_actions`（技能实际片段）。
- `combat_feel.gd` 移除连段表；`combat_skill_fx.gd` 移除动画表，`animation_for` 委托目录。
- `combat.go` + `world_connection.gd`：权威 `swing_total / swing_impact` 加法字段与严格校验（`1 ≤ impact < total ≤ 120`，`swing ≤ total`）。
- `combat_debug_sim.gd`：镜像 Go 的本地 20 Hz 模拟器（6 Tick 缓冲、命中后 2 Tick 取消、攻速、烈火附刃），只服务实验室。

### 4.3 VFX / SFX

- `combat_blade_trail.gdshader`：中段透明度 0.18→0.34、刃缘 0.55→0.85、衰减更慢；`blade_trail_window` 基础强度 1.08→1.32、寿命 +15%；技能拖尾 `intensity + 0.08`（线上 `combat_stage.gd` 与实验室同步）。
- 实验室命中反馈：冲击闪光 0.82→1.05、寿命 0.24、强度 1.3、火花 5→9、火花尺寸与自发光提高；线上保持 MultiMesh 28 实例池，低档减少波次。
- 逐日剑法：新增沿 aim 轴覆盖 `range_m` 的火焰剑气带（`combat_weapon_trail.gdshader` line 形），远端爆点半径 0.92→0.62，火花 +4；线上 `_launch_skill_impact` 与实验室 `combat_lab_fx.gd` 同步。
- 开天斩：竖向斩击带强度 1.32→1.6、宽度 ×1.12、寿命 0.36→0.42、火花 +4。
- SFX：沿用既有 10 声部空间音频池与 `visual.cast_sfx / impact_sfx` 分层（`swing → hit → skill cast/impact`），本轮未新增音频素材。
- 低档/关闭：`set_combat_vfx_enabled(false)` 与实验室 VFX 开关会清空并阻止拖尾、技能片、冲击、火花、浮字、残影、光环；`low_quality` 标志保留。

### 4.4 独立调试实验室

- 入口：`apps/client/tests/combat_attack_lab.tscn`（脚本 `combat_attack_lab.gd`，辅助 `combat_debug_sim.gd`、`combat_lab_fx.gd`）。
- 截图见 [keyframes/lab_ui_960x540.png](keyframes/lab_ui_960x540.png)。
- 参数：`--map=<map id|none>`、`--map-at=x,z`、`--facing=0..7`、`--speed=-25..100`、`--slow=1|0.5|0.25|0.1`、`--vfx=0|1`、`--camera=game|close`、`--weapon=`、`--target=0|1`、`--ui=0|1`、`--demo=combo_mix --duration=`、`--stress=1 --result=`、`--capture=DIR --result=`。

## 5. 验收对照

### 5.1 关闭所有特效后仍能清楚看到举刀并砍向目标

- 8 朝向 × 6 拍（VFX 关）：[sheet_off_apex_8dir.png](keyframes/sheet_off_apex_8dir.png)、[sheet_off_impact_8dir.png](keyframes/sheet_off_impact_8dir.png)；局部放大 [zoom_off_apex_8dir.png](keyframes/zoom_off_apex_8dir.png)、[zoom_off_impact_8dir.png](keyframes/zoom_off_impact_8dir.png)。
  - 正东/东南/正南/西南/正西/东北：右臂单手举刀、刀环高举于头盔右上方；下劈后左腿前跨屈膝、右腿后蹬，右臂前伸把刀环送到木桩腰腹（不再插地，也不再是双手深蹲）。
  - 正北/西北（背对固定机位）：apex 刀环位于头盔右上方可见（见 [studio_apex_zoom.png](keyframes/studio_apex_zoom.png)、`beats_vfxoff_dir2/4`）；修改前正后方举刀被身体遮挡，修改后通过右倾 apex 改善。
- 逐拍对照：[beats_vfxoff_dir2.png](keyframes/beats_vfxoff_dir2.png)、[beats_vfxoff_dir4.png](keyframes/beats_vfxoff_dir4.png)。
- 摄影棚近景（span 6.4 m）：[studio_closeup_apex.png](keyframes/studio_closeup_apex.png)、[studio_closeup_impact.png](keyframes/studio_closeup_impact.png)、[studio_apex_zoom.png](keyframes/studio_apex_zoom.png)、[studio_impact_zoom.png](keyframes/studio_impact_zoom.png)。
- 侧面/正背轮廓与 0.25× 慢动作序列：[silhouette_side_sequence.png](keyframes/silhouette_side_sequence.png)（f1→f3→f4→f5→f6→f8→f11→f16→f24：预备 → 后腿蹬直单手上举 → 前跨 → 弓步下劈 → 跟随 → 收招）、[silhouette_front_back_views.png](keyframes/silhouette_front_back_views.png)、[preview_beats_3quarter.png](keyframes/preview_beats_3quarter.png)、[slow_motion_swing_sequence.png](keyframes/slow_motion_swing_sequence.png)（游戏机位逐拍：f0 预备、f0.033–0.067 举刀、f0.10–0.133 apex、f0.167 下落、f0.183 挥砍、f0.200 命中出字、f0.217–0.333 跟随、f0.40–0.667 收招）。
- VFX 开：拖尾在接触段形成跨越左上→目标的宽弧带，命中闪光/火花/浮字对齐木桩受击点：[beats_vfxon_dir2.png](keyframes/beats_vfxon_dir2.png)、[beats_vfxon_dir4.png](keyframes/beats_vfxon_dir4.png)、[sheet_on_impact_8dir.png](keyframes/sheet_on_impact_8dir.png)、[zoom_on_impact_8dir.png](keyframes/zoom_on_impact_8dir.png)、[sheet_on_strike_8dir.png](keyframes/sheet_on_strike_8dir.png)。

### 5.2 30 秒连续攻击穿插技能：节奏统一、稳定、流畅

- 固定 120 Hz 压测（`data/stress_result.json`）：30 s、629 Tick 收尾，40 次出刀（23 普攻 / 17 技能），后摇覆盖 37、自然完成 3，命中前被抢占 0，重复启动 0，命中误差最大 8.33 ms / 均值 8.13 ms，朝向漂移 0.0000°，`violations=[]`。
- 实际录像 `videos/after_30s_mixed_vfx_on.mp4` / `after_30s_mixed_vfx_off.mp4`：60 fps，30 s 轮转普攻 + 焰轮斩/刺杀/半月/烈火/开天/逐日/月弧/野蛮冲撞，期间每两拍切换一次朝向，`LAB demo … cycles=35 completed=3 replaced=32 violations=0`（`data/demo_30s_vfx_on.json`、`data/demo_30s_vfx_off.json`）。
- 慢动作 `videos/after_slowmo_025x.mp4`（0.25×，4.2 s 模拟 / 1041 帧：普攻 → 焰轮斩 → 刺杀剑术，`cycles=5 completed=1 replaced=4 violations=0`）与近景 `videos/after_closeup_game_camera.mp4`（8 s / 504 帧，`cycles=10 violations=0`）；逐拍见 [slow_motion_swing_sequence.png](keyframes/slow_motion_swing_sequence.png)。
- 主流程 `skill_actions` 记录：所有攻击技能实际片段均为 `attack_overhead`，`skill.wild_charge` 为 `skill_wild_charge`（`actions_by_skill`）。

### 5.3 不抢占、不重复、无异常停顿、无朝向混乱

- 不抢占：`attack_active` 期间 `play_loop` / `play_action` 被忽略（`attack_cycle_smoke.gd` 第 4 组断言）；替换仅发生在命中之后（`cycles_replaced_after_impact = 37`，`cycles_aborted_before_impact = 0`）。
- 不重复：`started_count == 1`、`impact_count == 1`、`duplicate_starts = 0`；每个循环四个相位状态按 `AttackRaise → AttackHold → AttackStrike → AttackRecover` 单次进入。
- 无异常停顿：hit-stop 仅在命中后冻结一次并延后释放（`freeze_animation_at_impact` 测试），冷却与收势连续；后摇速度由权威窗口反推且封顶 2.4×。
- 朝向：出刀起点锁定 `atan2(-dir.x, -dir.y)`，循环内不旋转（漂移 0°），收势后恢复自由面向；8 朝向各拍截图确认刀向与木桩位置一致。

### 5.4 攻速 / 朝向 / PvE / PvP / 多人

- 攻速：实验室 −25/0/25/50/100 五档；`attack_cycle_smoke.gd` 验证 −25、50、100 三档命中时刻均落在权威 Tick（误差 < 1 步长）且循环总长 = 权威总时长；服务端 `TestWarriorSwingWindowAuthoritativeFields` 验证 0 攻速 18/4、战意 +8 攻速压缩为 17/4（命中仍 4）、半月弯刀 18/13、空闲清零。
- 朝向：8 方向取帧 + 录像每两拍换向。
- PvE/PvP/多人：服务端命中与动画无关（同一 `swing/swingTotal/swingImpact` 对怪物与玩家一致）；客户端 `combat_actor` 对每个玩家/怪物实例独立持有 Attack Cycle，不与身份耦合。**但本轮没有运行真实服务端 E2E / 双客户端 PvP / 多人同屏**（本机无 PostgreSQL 16 与 Docker），见 §7。

### 5.5 实际游戏相机前后对比视频、关键帧与测试结果

- 视频目录 [videos/](videos/)：`before_solo_combo_continuous.mp4`（上一轮 `tools/warrior/showcase.py` 录制的旧连段）对照 `after_*` 四段（本轮实验室 60 fps 录制，同一 35°/56°/span 12.6 m 机位，背景为真实 `map.embermoon_city`）。
- 录像抽帧：`keyframes/video_vfx_on_f0235_overhead_apex.png`、`video_vfx_on_f0460_fire_sword_imbue.png`、`video_vfx_on_f0910_skill_mix.png`、`video_vfx_on_f1510_half_moon.png`、`video_vfx_on_f1810_sun_chase.png`。
- 技能冲击对照：[sheet_skills_impact.png](keyframes/sheet_skills_impact.png)（焰轮斩、月弧斩、半月弯刀、刺杀剑术、烈火附刃、烈火引爆、开天斩、逐日剑法、野蛮冲撞、守夜壁垒、焰轮跟随）。
- 姿势序列（非游戏机位，仅作动作评审）：[silhouette_side_sequence.png](keyframes/silhouette_side_sequence.png)（纯侧面 9 拍）、[silhouette_front_back_views.png](keyframes/silhouette_front_back_views.png)（正面 / 背面 3/4）、[preview_beats_3quarter.png](keyframes/preview_beats_3quarter.png)（3/4 八拍，含 `combat_idle` 衔接）。
- 数据：[data/stress_result.json](data/stress_result.json)、[data/capture_meta.json](data/capture_meta.json)、[data/perf_vfx_on.json](data/perf_vfx_on.json)、[data/perf_vfx_off.json](data/perf_vfx_off.json)、[data/demo_30s_vfx_on.json](data/demo_30s_vfx_on.json)、[data/demo_30s_vfx_off.json](data/demo_30s_vfx_off.json)。

## 6. 性能

| 场景（12 s 混战录像，960×540，vsync 开） | FPS 均值 / 最低 | Draw calls | 图元 | 静态内存峰值 |
| --- | --- | --- | --- | --- |
| VFX 开 | 59.2 / 39.9 | 77.4 | 73,824 | 62.9 MB |
| VFX 关 | 59.2 / 40.0 | 71.9 | 72,279 | 57.3 MB |

环境：Windows 11，NVIDIA GeForce RTX 4070 SUPER，Godot 4.7.2 Compatibility（OpenGL 3.3），垂直同步开启（`vsync_mode=1`），真实地图 `map.embermoon_city` + 1 英雄 + 1 木桩。VFX 开仅增加约 5.5 次 draw call 与 1.5 千图元；未做移动端/低档/同屏数十单位测量。**采样说明**：命中边界 hit-stop 缺陷修复后，实时 12 s 采样的 VFX 开/关两次均首跑 `violations=0`（连续 8 次实时复测 0 违规）；固定步长 120 Hz 压测与 Movie Maker 固定 60 fps 录像均无违规（录像 `impact_error_max_abs_ms=16.67`，即命中落在下一个 60 fps 帧）。

## 7. 验证记录与缺口

**已运行并通过**

- `.venv/Scripts/python.exe tools/asset_pipeline/build.py --blender blender --out build/phase2-assets --client apps/client` → `PASS Phase 2 assets: 73 assets, content 960c9952af0f`（返工后最终构建；男性 LOD0 6,779 / LOD1 2,823 面、女性 6,853 / 2,851 面不变）；`godot --headless --path apps/client --import` 无错误。
- `go test ./... -count=1`（`apps/server` ok 4.3 s，含 `TestWarriorSwingWindowAuthoritativeFields`）、`go vet ./...` 无输出。
- 客户端无头冒烟：`phase0_smoke`、`character_panel_smoke`、`warrior_panel_smoke`、`combat_feel_smoke`（已更新）、`combat_hud_smoke`、`camera_smoke`、`map_smoke`、`assets_smoke`（已更新）、`maps_smoke`、`touch_move_smoke`、`mobile_entry_smoke`、`world_connection_smoke`（新增 swing 窗口正负例）、`realm_entry_smoke`、`attack_cycle_smoke`（新增；含 apex 刀身朝上、contact 刀身朝前下且不下插地面的姿态守卫，以及命中边界前 0.1 ms 请求 hit-stop 不得延后命中的回归断言）全部 PASS（最终代码上重跑全部 14 项通过）。
- `.venv/Scripts/python.exe -m unittest discover -s tools/content_pipeline`：69 项 OK（129 s）。
- `make art-prepare`：`atelier.py` 重渲染 2 张材质/造型缩略图、`godot --import`、`tools/atelier/library.py` 建库（1346 条）+ 单测 9 项 OK；`addons/art_atelier/field.gd --controls` PASS（`looks.json` 的 `action` 为 `attack_overhead`）。
- 实验室：`--stress=1` PASS；`--capture` PASS（133 张）；4 段 Movie Maker 录像 `violations=0`（1844 / 1844 / 1041 / 504 帧）；`--ui=1` 面板与遥测正常（[lab_ui_960x540.png](keyframes/lab_ui_960x540.png)，取自 `--ui=1 --demo=combo_mix --duration=0.8 --slow=0.5` 的 Movie Maker 帧）。

**未通过 / 未运行（如实记录）**

- `tools/asset_pipeline` 单测 37 项（324 s）中 1 项失败：`test_catalog.AssetCatalogTests.test_source_change_after_generation_is_rejected` 报 `moss_iron_spear.json: display_name does not match its registry entry`；该夹具与 `moss_iron_spear` 资产本轮未改动，疑似既有夹具/注册表漂移，未深入修复。
- `make art-check` 中 `addons/art_atelier/check.gd -- --test` 在 `icon override` 断言失败（工作台 UI 自检，未涉及攻击片段/动作）；未定位根因（`make art-prepare` 与 `field.gd --controls` 已通过）。
- （已修复）实时 demo 命中时刻漂移：曾观测到链式技能命中晚 50–66 ms，根因为命中边界 hit-stop 误判（见 §3）；修复后实时采样与交互演示多次复测 `violations=0`。
- 真实服务端端到端（`tools/warrior/check.py`、`versus_check.py`、`make warrior-e2e` / `warrior-versus-e2e`）：本机无 PostgreSQL 16、Docker 与 ffmpeg，未运行；`check.py` 与 `warrior_smoke.gd` 已按新架构更新断言但未实机执行。因此 **PvE/PvP/多人真实快照流下的表现尚未端到端验证**。
- `combat_stage.gd` 线上路径只做了语法/无头冒烟与代码走查，未在真实世界场景里运行；`warrior_trail_preview.gd` / `warrior_feel_preview.gd` 已改为统一动作但未重新出图。
- 移动端/低档画质/同屏数十单位的帧时间与内存未测；真机触控、发热与人工美术/声画评审未采集（本轮右手单手返工依据为实验室试玩的口头反馈与本地逐帧检查，尚未经产品负责人正式验收）。
- 迟滞/丢包下快照字段的时序影响未做专项弱网测试。

## 8. 下一步

1. 在具备 PostgreSQL 16 的环境运行 `make warrior-e2e`、`make warrior-versus-e2e`（必要时用 `warrior-check` 先行），验证真实快照下 `swing_total/swing_impact`、姿态切换、烈火附刃、PvP 与复活清空。
2. 定位并修复 `test_source_change_after_generation_is_rejected` 与工坊 `check.gd` 的 `icon override` 失败，使 `make check`/`make art-check` 恢复全绿。
3. 在低档画质与移动设备复测 VFX 开关帧时间；评估是否把逐日剑法/开天斩的新拖尾强度按低档减半。
4. 请产品负责人/动画评审过目返工后的右手单手纵劈（重点：apex 刀环右倾角度、contact 前跨幅度与收招步回节奏、刀环落点高度）；后续微调参数集中在 `character.py` 的 `guard()` / `overhead_slash_keys()`、`combat_attack_catalog.gd` 与 `combat_lab_fx.gd` / `combat_stage.gd`，并同步更新 `attack_cycle_smoke.gd` 的姿态守卫与报告证据。

## 9. 复现命令（Git Bash / PowerShell 均可）

```bash
# 重建资产并导入
.venv/Scripts/python.exe tools/asset_pipeline/build.py --blender blender --out build/phase2-assets --client apps/client
godot --headless --path apps/client --import

# 打开调试实验室（交互）
godot --path apps/client --resolution 960x540 --rendering-method gl_compatibility res://tests/combat_attack_lab.tscn

# 30 秒压测 / 取帧 / 录像（VFX 开、关）
godot --headless --path apps/client res://tests/combat_attack_lab.tscn -- --stress=1 --result=build/attack-lab/stress_result.json
godot --path apps/client --resolution 960x540 --rendering-method gl_compatibility --audio-driver Dummy res://tests/combat_attack_lab.tscn -- --capture="$PWD/build/attack-lab/capture" --result="$PWD/build/attack-lab/capture_meta.json"
godot --path apps/client --resolution 960x540 --rendering-method gl_compatibility --audio-driver Dummy --write-movie "$PWD/build/attack-lab/movies/demo_on.avi" --fixed-fps 60 res://tests/combat_attack_lab.tscn -- --demo=combo_mix --duration=30 --vfx=1 --ui=0 --result="$PWD/build/attack-lab/demo_on.json"
# 慢动作（0.25×，4.2 s 模拟）/ 近景（8 s，镜头 6.4 m）/ UI 截图（--ui=1, 0.5×, 0.8 s）
godot --path apps/client --resolution 960x540 --rendering-method gl_compatibility --audio-driver Dummy --write-movie "$PWD/build/attack-lab/movies/demo_slow.avi" --fixed-fps 60 res://tests/combat_attack_lab.tscn -- --demo=combo_mix --duration=4.2 --slow=0.25 --vfx=1 --ui=0 --result="$PWD/build/attack-lab/demo_slow.json"
godot --path apps/client --resolution 960x540 --rendering-method gl_compatibility --audio-driver Dummy --write-movie "$PWD/build/attack-lab/movies/demo_close.avi" --fixed-fps 60 res://tests/combat_attack_lab.tscn -- --demo=combo_mix --duration=8 --vfx=1 --ui=0 --camera=close --result="$PWD/build/attack-lab/demo_close.json"
blender --background --factory-startup --python-exit-code 1 --python tools/warrior/encode_clip.py -- --movie "D:/projects/mini-mir/build/attack-lab/movies/demo_on.avi" --out "D:/projects/mini-mir/build/attack-lab/movies/lab_on.mp4" --fps 60 --width 960 --height 540
# 性能采样（实时 12 s，VFX 开/关各一次）
godot --path apps/client --resolution 960x540 --rendering-method gl_compatibility --audio-driver Dummy res://tests/combat_attack_lab.tscn -- --demo=combo_mix --duration=12 --vfx=1 --ui=0 --result="$PWD/build/attack-lab/perf_vfx_on.json"

# 自动化
cd apps/server && go test ./... -count=1 && go vet ./... && cd ../..
godot --headless --path apps/client --script res://tests/attack_cycle_smoke.gd
godot --headless --path apps/client --script res://tests/combat_feel_smoke.gd
godot --headless --path apps/client --script res://tests/world_connection_smoke.gd
```

> 编码注意：`encode_clip.py` 的 `--movie/--out` 需传绝对路径（或确认 Blender 能解析），否则 Blender 只读取 1 帧；Godot 4.7 Movie Maker 的 AVI 可被 Blender 4.5.17 正常读取（`demo_slow.avi` 1041 帧），PNG 序列在本机 Blender 上会崩溃。

## 10. 文件清单

**新增**：`apps/client/combat/combat_attack_catalog.gd`、`combat_attack_cycle.gd`、`combat_debug_sim.gd`、`combat_lab_fx.gd`；`apps/client/tests/combat_attack_lab.gd/.tscn`、`attack_cycle_smoke.gd`；`docs/design/features/combat/warrior_attack_cycle.md`；`docs/reports/warrior-attack-system/*`。

**修改**：`Makefile`（`client-check` 加入 `attack_cycle_smoke.gd`）；`production/generators/character.py`；`apps/client/combat/combat_attack_cycle.gd`（`impact_pending()`）、`combat_actor.gd`（命中边界 hit-stop 判定）、`combat_stage.gd`（删除废弃的 `_combo_window_s`）；`production/art/assets/waywatcher*.json`、`content/assets/waywatcher*.json`（v3，15 片段）；`apps/client/combat/combat_actor.gd`、`combat_blade_trail.gd`、`combat_blade_trail.gdshader`、`combat_feel.gd`、`combat_skill_fx.gd`、`combat_stage.gd`、`combat_debug_sim.gd`（`clear_input` 供脚本化 demo 收尾）；`apps/client/networking/world_connection.gd`；`apps/server/combat.go`、`warrior_test.go`；测试 `attack_cycle_smoke.gd`（姿态守卫含刀身朝向）、`combat_feel_smoke.gd`、`assets_smoke.gd`、`world_connection_smoke.gd`、`warrior_smoke.gd`、`combat_attack_lab.gd`（demo 收尾修复）、`warrior_animation_preview.gd`、`warrior_feel_preview.gd`（`_pose` 只接受片段进度 0..1，移除已删除片段的参数）、`warrior_trail_preview.gd`；`tools/warrior/check.py`；`production/art/atelier/looks.json`；`docs/design/features/combat/warrior_attack_cycle.md`、`docs/decisions/README.md`、`docs/PROJECT_STATUS.md`、`docs/WORKLOG.md`、`docs/ROADMAP.md`；过时说明清理：`docs/design/GAME_DESIGN.md`（新增 D-016 与 1.8 记录，D-011/D-015 标注被取代部分）、`docs/design/features/warrior/design.md`（文首取代声明，§8.4 动作集与三连击标注已废弃）、`docs/production/CONTENT_PIPELINE.md`（新增统一攻击动作一节，旧节目标注历史）、`docs/architecture/NETWORK_ARCHITECTURE.md`（客户端表现边界改为统一攻击循环与命中定格）、`docs/design/UI_UX_DESIGN.md`（旧动作战斗验证条目补充取代说明）。
