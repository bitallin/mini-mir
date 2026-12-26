# 战士统一攻击循环（Unified Warrior Attack Cycle）

> 设计说明 · 2026-12-27 · 对应 [ADR-023](../../../decisions/README.md) 与[验收报告](../../../reports/warrior-attack-system/REPORT.md)

## 1. 目标与边界

- 战士的普通攻击与全部**非位移攻击技能**共用同一个 3D 原型（`asset.waywatcher` / `asset.waywatcher_female`）、同一把武器挂点（`weapon_r`）与同一段右手单手纵劈动作 `attack_overhead`。
- 技能差异只允许存在于服务端规则（范围/伤害/冷却/几何/效果）与客户端的独立 VFX/SFX/受击反馈，不再拥有独立施法动作，也不得抢占、重播或打断普攻。
- 所有主动 `damage` / `imbue` 技能都是**攻击附加技能**：没有自己的 `cast_ticks / impact_ticks`，直接复用普攻的攻速缩放总时长与基础命中 Tick（默认 18/4），目标选取同普攻，技能范围/倍率/特效/附刃在该次攻击命中时结算；普攻或另一个攻击附加挥击期间任意时刻按下的攻击附加技能会被排队为下一次挥击。
- 位移技能（`skill.wild_charge`）与两个姿态技能（`skill.iron_vow` / `skill.battle_trance`）保留各自的手势片段。
- 状态归属：Go 服务端权威结算命中 Tick 与总时长；Godot 客户端只负责把权威窗口映射到动画/VFX/SFX/受击反馈。

## 2. 数据流

```
Go combat.go (20 Hz)
  startPlayerSwing: swing_total = max(6, round(base*100/(100+attack_speed))), swing_impact = clamp(impact)
  startPlayerSkill: 攻击附加(damage/imbue) 与普攻相同；独立施放(buff/dash) = cast_ticks / impact_ticks
        │  快照 player state 新增 swing_total / swing_impact（omitempty，协议 2 纯加法）
        ▼
world_connection.gd  ── 校验并写入 combat_players[id].swing_total / swing_impact
        ▼
combat_attack_catalog.gd  profile_for(skill_id, skill_def, base_ticks, base_impact, attack_speed, auth_total, auth_impact)
  → 单一 profile：{action, uses_overhead, total_ticks, impact_ticks, cycle_s, impact_s, segments[]}
        │
        ├─ combat_attack_cycle.gd（纯时钟）: phase_at_time / impact_reached / finished / aborted
        │        ▼
        │  combat_actor.gd: AnimationTree 状态机（AttackRaise → AttackHold → AttackStrike → AttackRecover）
        │                  手动/自动时钟、单次播放锁、延迟 hit-stop、同步 lunge
        ▼
combat_stage.gd: _on_swing / _on_skill_swing 仅生成 VFX/SFX/浮字/受击反馈（时间轴与 profile 一致）
combat_attack_lab.tscn: 独立调试场景（真实地图作为背景、本地 20 Hz 模拟器、同一 profile/时钟/FX 着色器）
```

## 3. 统一动作节拍（`production/generators/character.py · overhead_slash_keys`）

普通待机时右肘微屈，握点离开腰侧，刃尖朝右前方斜挑，随呼吸稍滞后起伏。战斗待机时前臂前送，刃尖略低，便于直接举刀。移动和奔跑时降低武器，右臂随步伐小幅摆动。四个循环间由 AnimationTree 混合 0.14 s，攻击和受击仍立即切入。

右手单手纵劈时，右腿蹬伸蓄力，髋前送并右转，胸椎扭转、肩带上提，右臂举刀过头。髋先发动，右臂带刀前劈，左腿前跨屈膝承重，右腿在后蹬直，左臂后摆平衡，披风、战袍与羽饰滞后，最后重心回正收脚。

| 帧（30 fps） | 时间 | 内容 |
| --- | --- | --- |
| f0 | 0.000 s | 右手持武器向右前方上挑约 22°，左臂自然下垂，窄站姿微屈膝（约 27–30°） |
| f2 | 0.067 s | gather：右手把武器提向右肩上方，左臂前伸起平衡，重心移向右（后）腿 |
| f3 | 0.100 s | **apex**：右腿蹬直（膝屈约 17°）把身体顶高，挺胸后弓约 16°、髋部右转；右臂单手把刀举到头盔右上方（略向右后倾）；左臂前伸，左脚离地前踏 |
| f4 | 0.133 s | apex hold：刀尖再高一点、右一点，左脚前摆到最高，保持到劈砍开始 |
| f5 | 0.167 s | 髋前送、胸椎先转，右臂带刀沿矢状面下落；左脚前探下踩，右脚跟离地（16°） |
| f6 | 0.200 s | **contact**：左腿前跨屈膝承重（约 33°）、右腿在后蹬直（约 19°）脚跟抬起 30°；骨盆较 apex 前移约 25 cm、下沉约 4.5 cm；髋/胸由右转左累计约 35° 扭转、合计前倾约 28°；右臂前伸下劈，刀身约水平下 20°、刀环落在目标腰腹高度（基础攻速加表现层前冲 0.10 m 后约 2.0 m）；左臂向后外侧摆开平衡（= 服务端 `impact_ticks=4`） |
| f8–f11 | 0.267–0.367 s | 重心继续压在前腿（前膝约 38–40°、后膝约 22–28°），刀继续下扫到约 26–27°，左臂后摆到位，披风、战袍与羽饰滞后 |
| f16–f21 | 0.533–0.700 s | 重心后移回正，左脚收回，右臂把刀提回体侧 |
| f27 | 0.900 s | 回到 guard |

- **非对称**：全程右手独持（`grip_r=1.0`、左手松握 `grip_l=0.35–0.50` 不参与握持）；左臂在蓄力时前伸、命中时向后外侧摆动做反向配重；左右肩（`shrug` 22→6）、肘、髋、膝角度均不同。
- **重心与腿部职责**：蓄力时重心后移并蹬直后腿、左腿抬起前踏；命中时前腿屈膝吸收、后腿蹬伸、脚跟离地；收招时重心后移、左脚收回。双脚由双骨 IK 定位在角色空间，前脚踏地前全程抬起前摆（不是踢腿），后脚在命中段以前掌为轴抬跟（16°→34°），片段内后移 0.11 m 与表现层前冲相抵后世界系约 0.10 m。
- **武器离地**。在平地按 30 fps 逐帧检查男女两种体型和 23 件武器的两档模型，纵劈最低点出现在 f11，武器最低顶点距地约 6 cm。f16 刀身已抬至水平下约 7°，f21 回到水平上方。
- apex 刻意向**角色右侧**偏移而非正后方：固定 35°/56° 镜头下，背向镜头（正北/西北）时若刀正举在脑后会被身体遮挡并产生透视缩短；右臂单手举刀并右倾后 8 个朝向都能看到举起的刀环。
- 资产片段集从 25 条收敛为 15 条：删除 `attack_combo_a/b/c` 与全部 `skill_flame_wheel/half_moon/pierce_thrust/fire_sword/sky_cleave/sun_chase/moon_cleave` 片段；保留 `skill_wild_charge/iron_vow/battle_trance`。其起始/结束 guard 同步切换为单手预备姿；`skill_wild_charge`/`skill_iron_vow`/`revive` 等片段内部仍保留各自原有的双手/辅助手势。男性 LOD0 6,779 面 / LOD1 2,823 面不变，GLB 内嵌动作减少。

## 4. 攻击档案（`apps/client/combat/combat_attack_catalog.gd`）

`profile_for` 是唯一的时间轴来源：

- `total_ticks` / `impact_ticks`：基础攻击与攻击附加技能（`attaches_to_attack`，镜像 Go `skillAttachesToAttack`）= 权威 `swing_total/swing_impact`（缺失时用 `effective_swing_ticks` 镜像 Go：`max(6, round(base*100/(100+speed)))`，速度 ≤0 时取基础值，基础命中 Tick）；仅独立施放技能（守夜壁垒/野蛮冲撞）使用 `cast_ticks / impact_ticks`。攻击附加技能的技能定义中禁止出现这两个字段（Schema 与 Go 校验一致）。
- 下劈类 profile 的四个动画状态都引用同一个 `attack_overhead` 片段，按时间重映射（`speed` = 片段秒 / 真实秒，必须满足 `片段跨度 ≈ 时长 × speed`）：
  - `AttackRaise`：片段 [0, 0.100]，时长 `raise_s = impact_s − hold_s − strike_s`
  - `AttackHold`：片段 [0.100, 0.1333]，时长 `hold_s = clamp(impact_s × 0.18, 0, 0.28)`
  - `AttackStrike`：片段 [0.1333, 0.200]，时长 `strike_s = clamp(impact_s × 0.30, 0.06, 0.12)`
  - `AttackRecover`：片段 [0.200, 0.800]，时长 `recovery_s = cycle_s − impact_s`，速度上限 2.4
- 专属手势 profile：单段 [0, clip_length] 映射到整个 `cycle_s`。
- `blade_trail_window(profile, weapon)`：拖尾起点 = `impact_s − strike_s − 0.015`，终点 = `impact_s + 0.13`，保证拖尾峰值正好落在下劈接触段。
- `in_buffer_window(6)` / `can_cancel_recovery(2, hit_resolved)` 与服务端 6 Tick 输入缓冲、命中后 2 Tick 后摇取消保持一致。

新增技能时的约束：只要 `effect` 是 `damage`（非位移），`action_for` 自动返回 `attack_overhead`；技能个性写在 `skill_defs` 与 `combat_skill_fx` / `combat_feel` 的 VFX/SFX 表中，不新增片段。

## 5. Attack Cycle 与 Actor（`combat_attack_cycle.gd` / `combat_actor.gd`）

- `AttackCycle` 是纯时钟：`start(profile)`（若已有进行中的循环则先 `aborted("replaced")`）、`advance(dt)`、`abort(reason)`、`seek(t)`；输出 `segment_started / phase_changed / impact_reached / finished / aborted` 与计数器 `started_count / completed_count / aborted_count / impact_count / replaced_count`。`phase` 只有 `windup / strike / recovery` 三段。
- `CombatActor` 只保留一棵 `AnimationTree`（`AnimationNodeStateMachine`）：每个片段一个 `AnimationNodeBlendTree(AnimationNodeAnimation → AnimationNodeTimeScale)`；下劈另有 4 个相位状态，用 `AnimationNodeAnimation.use_custom_timeline` 取片段子区间。
  - **关键点**：Godot 4.7 的 `AnimationNodeAnimation.stretch_time_scale` 默认为 `true`，会把整段源片段拉伸到 `timeline_length`；必须显式设为 `false` 才表示“以原速播放 `[start_offset, start_offset + timeline_length]`”。
  - `anim_tree.anim_player = anim_tree.get_path_to(anim)`（相对 Tree 自身，而非 Actor）。
  - 手动时钟：`set_manual_mode(true)` + `manual_advance(dt)`，Tree 用 `ANIMATION_CALLBACK_MODE_PROCESS_MANUAL`，供实验室暂停/慢放/逐帧与无头测试使用。
- 单次播放锁：`attack_active` 期间 `play_loop` 与 `play_action` 直接忽略；`play_oneshot`、`play_death`、`play_action(interrupt_attack=true)` 与新的 `begin_attack_cycle` 才会中断（原因 `interrupted:*` / `replaced`）。
- hit-stop：`freeze_animation_at_impact(seconds)` 在循环 `impact_reached` 回调里才真正冻结，避免命中前冻结导致命中 Tick 延后；冻结期间循环时钟暂停，`begin_attack_cycle` 会释放冻结。是否已越过边界以 `AttackCycle.impact_pending()`（`active and not _impact_emitted`）判定，不用时间差阈值：循环停在边界前不足 0.5 ms 时旧写法会误判为已越过，定格在命中前一帧生效并把命中延后 `hitstop` 时长（实时观测 50–66 ms）；`attack_cycle_smoke.gd` 3b 组在边界前 0.1 ms 请求 hit-stop 验证下一步仍按时命中。
- 位移：`lunge(distance, duration, peak_s)` 按命中时刻对齐包络，仅由表现层调用。

## 6. 服务端（`apps/server/combat.go`）

- `fighter.swingTotal / swingImpact`，快照 `combatPlayerState` 新增 JSON `swing_total` / `swing_impact`（`omitempty`），仅在 `swing > 0` 时填充；所有清空路径（完成、打断、死亡、复活、离场、恢复）一并清零。
- 普通攻击与全部技能命中判定统一为 `f.swing == f.swingTotal - f.swingImpact`；`startPlayerSwing` 记录攻速压缩后的有效总时长与钳制后的命中 Tick；`startPlayerSkill` 对攻击附加技能写入同一组普攻窗口，对独立施放技能写入 `cast_ticks / impact_ticks`。
- 目标选取：攻击附加技能与普攻共用 `resolveAttackAim`（决斗对手 → 选中怪物 → 范围内最近怪物 → 纷争玩家 → 最后移动方向）。
- 输入：普攻/攻击附加挥击期间可按任意时机排队攻击附加技能（不返回 `casting`）；独立施放（buff/dash）与开关技能维持 6 Tick 缓冲窗口。
- 烈火剑法（imbue）的挥击按普攻结算一次伤害/攻杀/旧附刃引爆，随后施加或刷新 `buff.fire_blade`。
- 未改动冷却、伤害管线、后摇取消等规则；旧客户端缺字段时快照兼容（omitempty）。

## 7. 调试实验室（`apps/client/tests/combat_attack_lab.tscn`）

- 场景：真实 `asset.waywatcher` + 三把武器（默认 `asset.lost_moonspine`），木桩 `asset.bone_guard`（2.15 m），背景默认加载真实地图 `map.embermoon_city`（焦点 `-11, 2`，复用 `combat_stage` 的调色板/地面着色器/遮挡裁剪/光照默认值），`--map=none` 切回中性摄影棚。
- 相机：`combat_camera.gd` 默认值 35° 方位 / 56° 俯角 / 正交 span 12.6 m（`--camera=close` 6.4 m）。
- 交互：11 个技能按钮、攻速（−25/0/25/50/100）、木桩/空挥、8 朝向、播放速度（1/0.5/0.25/0.1）、镜头、武器、VFX 开关、自动连击、暂停、出招/单步 1/60 s/重置/选定技能/30 秒混战演示；右侧遥测显示阶段、动作、总时长/命中/分段、时间映射倍率、Cycle 命中与权威命中误差、锁定朝向、出刀/完成/后摇覆盖/误抢占计数、违规与最大误差。
- 模式：交互运行、`--stress=1 --result=`（120 Hz 固定步长 30 秒混战不变量断言）、`--capture=DIR`（133 张按键帧）、`--demo=combo_mix --duration= --vfx= --slow= --camera=`（Movie Maker 录像，结果 JSON 含性能采样）。
- 脚本化 demo 收尾：到达 `duration` 时调用 `sim.clear_input()` 清空排队/缓冲输入，`_on_swing_started` 在 `demo_finish_requested` 后不再排下一次请求；修复了慢放录像在结尾被缓冲输入再触发一刀、导致 demo 永不结束的问题（`--slow=0.25 --duration=4.2` 现稳定收尾于 1041 帧）。界面上的“30秒混战演示”属于交互运行：结束后只停演示、保留窗口；只有命令行 `--demo` 才写结果并自动退出。
- 实时容差：命中误差容差取 `max(32 ms, max(当前帧步长, 本次出刀以来最大帧步长) × 2.2 + 2 ms)`，单帧系统卡顿按帧步长折算，不误报为动作不同步；固定步长（压测/Movie Maker）下仍为 32 ms。
- 不变量：命中前被替换、朝向漂移 >0.5°、动作与目录不符、重复启动、命中时间误差超过容差（固定步长 32 ms）。
- 实验室的 FX 层 `combat_lab_fx.gd` 复用线上 `combat_skill_fx.gdshader` / `combat_weapon_trail.gdshader` / `combat_impact.gdshader` / `combat_ring.gdshader` 与 `combat_skill_fx.gd` 视觉表、采样拖尾；不参与线上规则。

## 8. VFX / SFX 分层规则

| 层 | 普通攻击 | 下劈类技能 |
| --- | --- | --- |
| 骨骼动作 | `attack_overhead` | 同一 `attack_overhead`（同一 Attack Cycle） |
| 武器拖尾（采样真实刃口） | 武器色，窗口由 profile 推导 | 技能色（`SKILL_TRAIL_COLORS`），同窗口，略增强度 |
| 命中反馈 | 冲击闪光 + 火花 + 浮字 + hit-stop + 镜头轻推 + 后坐 | 同类，按技能 `SKILL_FEEL` 放大 |
| 技能特征 VFX | 无 | 由技能几何与时间轴生成：焰轮/月弧/半月/刺杀/开天/逐日/烈火附刃等，方向与原点取自 aim、范围取自 `skill_defs` |
| SFX（线上） | `swing` / `hit` | `visual.cast_sfx` / `visual.impact_sfx` / `hit`，空间音频池 10 声部 |

- 拖尾片元着色器提高带体不透明度（中段 0.18→0.34、刃缘 0.55→0.85）并加长寿命；基础命中闪光尺寸/强度上调、火花条更长更亮。
- 逐日剑法新增沿 aim 轴覆盖服务端 range 的火焰剑气带（`LINE_SUN` 贴地波 + 锥形火带），远端爆点缩小到 0.62 倍避免盖住角色；开天斩竖向斩击带提高强度/宽度/寿命与火花数；线上与实验室同步修改。
- VFX 关闭（`set_combat_vfx_enabled(false)` / 实验室 VFX 开关）时：拖尾、技能片、冲击、火花、浮字、残影、光环全部不生成，仅保留骨骼动作、位移与受击硬直。
