# 战士动作战斗与打击感（Warrior Action Combat & Feel）实现与验收报告

> **后续切片提示：** 本报告记录 2026-12-24 首个动作战斗切片（20 片段、单客户端 E2E PASS 134.96 s），其数值与归档 `docs/reports/warrior-action/` 保留为历史快照。双体型/重定向、25 片段、locomotion 状态机、Schema v9 与双客户端 Boss/PvP 验收见 [WARRIOR_RIGS_AND_VERSUS.md](WARRIOR_RIGS_AND_VERSUS.md)。

**日期：** 2026-12-24 · **状态：** 规划内工程完成（产品负责人验收、真机与人工美术/声画评审待外部采集）
[战士设计](../design/features/warrior/design.md) · [技能套件报告](WARRIOR_COMBAT_KIT.md) · [ADR-017](../decisions/README.md) · [实测回执](warrior-action/result.json)

## 1. 交付摘要

在既有 [战士职业技能体系](WARRIOR_COMBAT_KIT.md)（13 技能/9 Buff-Debuff/Go 20 Hz 权威/协议 2/PostgreSQL Schema v8）之上，本轮补齐“动作战斗与打击感”切片，不新增技能、协议字段或数据库迁移：

1. **正式角色动作集**：`production/generators/character.py` 与 `production/art/assets/waywatcher.json` 扩展为 **20 条原创程序化片段**（30 fps，沿用 24 骨骼 `asset.waywatcher` 与 `weapon_r` 握点）：基础 `idle/move/attack/hit/stun/death/interact`、普攻三连击 `attack_combo_a/b/c` 与 10 个主动技能独立片段；片段时长等于服务端 `cast_ticks × 0.05 s`，正常播放速度 1.0；导出启用 `export_optimize_animation_size` 后正式 GLB **792,360 B**（预算 1 MiB，SHA-256 `86cd0c16c396c287bf7e729c94d848de013aa2d6b41a5a6ebc1c8184fca08e47`），未引入任何外部资产/授权变化。
2. **服务端权威输入缓冲与后摇取消**：`apps/server/combat.go` 新增 transient `swingHit`/`bufferedSkill`：施放剩余 ≤6 Tick 时按键被记住，命中已结算后最后 2 Tick 后摇内提前启动；过早按键仍 `denied reason=casting`；死亡/眩晕/断线/复活/恢复清空缓冲。无协议/持久化变更，命中、伤害、魔法、冷却与时序仍由服务端唯一判定。
3. **客户端打击感层**：新增纯表 `combat_feel.gd`（武器族/技能轨迹/连击/命中反馈参数）、3D 武器拖尾/命中闪光/残影着色器（`combat_weapon_trail.gdshader`、`combat_impact.gdshader`、`combat_afterimage.gdshader`）、`combat_actor.gd` 片段播放/一次性受击锁/骨骼姿势残影快照、`combat_audio.gd` 10 声部 `AudioStreamPlayer3D` 空间池、`combat_stage.gd` 拖尾/闪光/残影/hit-stop/镜头轻推/暴击浮字与三连击切换；低档画质关闭残影并降低粒子/噪声/闪光强度。
4. **自动化与证据**：新增 Go 动作缓冲测试 2 项、无头 `combat_feel_smoke.gd`、动作/特效预览脚本与 `tools/warrior/check.py` 扩展断言；真实 PostgreSQL 16 + Go + Godot 端到端 **PASS 134.96 s**（初始 120.5 s、重启恢复 7.1 s、低档 pass），标准 21 张 + 低档 4 张 960×540 截图、17 张初始 + 4 张恢复/低档证据与动作/特效审阅图归档至 [warrior-action/](warrior-action/)。

## 2. 范围、取舍与架构决策

详见 [ADR-017](../decisions/README.md) 与 [设计 8.4 节](../design/features/warrior/design.md)：

- **动作驱动**：不引入 AnimationTree/脚本动画图/根运动；每个主动技能显式映射单一片段（`combat_skill_fx.gd` `ANIMATIONS`），未映射回退 `attack`；普攻在 1.65 s 连击窗口内 a→b→c 循环。动画只改变表现，服务端普攻/技能结算、攻杀触发与前摇/命中/后摇 Tick 不变。
- **缓冲只在服务端**：缓冲不扣蓝、不占冷却、不发 `skill_swing`，直到真正起手才走 `startPlayerSkill` 完整校验；因此无需新协议字段，客户端仅从现有快照/事件观察。`combat.go` 在死亡（`hurtPlayerPen`）、眩晕/控制、断线（`resetFighterForConnection`）、复活（`respawnPlayer`）与检查点恢复（`restorePlayerCombat`）清理缓冲，防止控制或重连后“幽灵施法”。
- **拖尾/残影/闪光为本地表现**：拖尾由参数化弧/直线几何按技能几何与 `impact_ticks` 调度（非逐骨骼武器路径采样）；残影复制当前模型与 Skeleton3D 姿势并换轮廓材质；hit-stop 仅把实体/掉落/特效/拖尾的 `motion_delta` 乘以 0.05，输入泵、网络、镜头与计时使用真实 `delta`，避免影响联机输入与判定。
- **保留正式 24 骨骼角色**：未切换到独立原型 `production/art/prototypes/warrior`（Quaternius CC0 71 骨骼），避免资产来源/装备挂点/动作重定向/16 件外显与回归基线风险；女性骨架与逐武器动作集列为后续资产切片。
- **低档降级**：`--quality=low` 禁用残影、减少命中/冲击火花波数、降低噪声与命中闪光强度 ×0.85、hit-stop ×0.75，保留范围/朝向/色相编码。

## 3. 工程改动清单

| 模块 | 文件 | 改动 |
| --- | --- | --- |
| 角色生成器 | `production/generators/character.py` | 新增三连击 a/b/c、`stun` 与 10 个 `skill_*` 轨迹构建器、`ACTION_SPECS` 扩至 20 动作、`export_optimize_animation_size` 导出控制 |
| 资产规格/产物 | `production/art/assets/waywatcher.json`、`apps/client/assets/generated/waywatcher.glb`、`apps/client/generated/assets.json`、`build/phase2-assets/manifests/waywatcher.json` | 20 动作规格/清单/导入；GLB 792,360 B、24 骨骼、LOD0 2,214 / LOD1 1,438 三角面、2 材质、`weapon_r/weapon_l/back` 挂点 |
| 服务端 | `apps/server/combat.go` | `actionBufferWindowTicks=6`、`recoveryCancelTicks=2`；fighter `swingHit/bufferedSkill`；`startPlayerSkill/startPlayerSwing` 与 Tick 主循环缓冲/取消/清理；无协议/Schema 改动 |
| 服务端测试 | `apps/server/action_buffer_test.go` | `TestWarriorSkillBufferCancelsRecoveryAfterImpact`（命中+3 Tick 起手、MP 60-8-9、冷却、伤害 84→81）与 `TestWarriorSkillBufferRejectsEarlyPressAndInterrupt`（早期 `casting` 拒绝、眩晕打断清空、MP 不重复扣） |
| 客户端调参/动作 | `apps/client/combat/combat_feel.gd`、`combat_skill_fx.gd`、`combat_actor.gd` | 武器四族/技能 feel/轨迹色板几何/连击常量；10 技能→片段映射；一次性动作锁、`play_oneshot`、`create_afterimage`、循环模式设置 |
| 客户端特效 | `combat_weapon_trail.gdshader`、`combat_impact.gdshader`、`combat_afterimage.gdshader`、`combat_slash.gdshader`、`combat_stage.gd` | 3D 弧/线拖尾、面向相机命中星芒/环、轮廓残影；拖尾/闪光/残影池、连击与链式施法动画切换、hit-stop、镜头轻推/变焦、暴击浮字弹出、残影冲刺/命中/终结、受击 flinch、眩晕/姿态、空间音频触发 |
| 客户端音频/HUD | `combat_audio.gd`、`combat_hud.gd` | 10 声部 3D `AudioStreamPlayer3D` 池与 `play_at` 共享历史/回退；大号暴击/击倒浮字弹出缩放与粗描边 |
| 客户端验收工具 | `tests/combat_feel_smoke.gd`、`tests/warrior_animation_preview.gd`、`tests/warrior_feel_preview.gd`、`tests/warrior_smoke.gd`、`tools/warrior/check.py` | 无头契约测试、动作/特效审阅图、三连击与真实网络缓冲取消断言、`feel_stats` 检查、截图清单与证据 |
| 构建入口 | `Makefile` | `warrior-animation-preview`、`warrior-feel-preview`；`warrior-check` 纳入 `combat_feel_smoke.gd`；`client-check` 纳入 `combat_feel_smoke.gd` |

## 4. 动作与输入缓冲规格

### 4.1 正式角色 20 条片段（30 fps）

| 片段 | 帧数/时长 | 用途 | 片段 | 帧数/时长 | 用途 |
| --- | --- | --- | --- | --- | --- |
| `idle` / `move` | 30f / 1.0 s / 24f / 0.8 s | 循环待机/移动 | `attack` | 24f / 0.8 s | 兼容回退 |
| `attack_combo_a/b/c` | 各 27f / 0.9 s | 普攻三连击（c 为终结式） | `hit` | 12f / 0.4 s | 受击 flinch（一次性锁 0.26 s） |
| `stun` | 18f / 0.6 s | 眩晕姿态 | `death` / `interact` | 30f / 1.0 s / 24f / 0.8 s | 倒地/交互 |
| `skill_flame_wheel` | 33f / 1.1 s | 焰轮斩（cast 22 Tick） | `skill_moon_cleave` | 24f / 0.8 s | 月弧斩（cast 16 Tick） |
| `skill_iron_vow` | 15f / 0.5 s | 守夜壁垒（cast 10 Tick） | `skill_battle_trance` | 15f / 0.5 s | 战意（开关） |
| `skill_half_moon` | 27f / 0.9 s | 半月弯刀（cast 18 Tick） | `skill_pierce_thrust` | 21f / 0.7 s | 刺杀剑术（cast 14 Tick） |
| `skill_fire_sword` | 21f / 0.7 s | 烈火剑法（cast 14 Tick） | `skill_wild_charge` | 21f / 0.7 s | 野蛮冲撞（cast 14 Tick） |
| `skill_sky_cleave` | 39f / 1.3 s | 开天斩（cast 26 Tick） | `skill_sun_chase` | 42f / 1.4 s | 逐日剑法（cast 28 Tick） |

- 生成器按 `frames = cast_ticks × 1.5` 与 `impact_ticks × 1.5` 关键帧对齐命中时刻；客户端仍按快照 `swing` 状态驱动并在快照丢失过渡时以 `started_cast = prev_swing == 0 || swing > prev_swing || skill_now != skill_before` 检测链式施法/同 Tick 重起（缓冲取消在同一 Tick 由半月切换到刺杀时不会漏播动画）。
- 武器族轮廓：`polearm`（spear/glaive：窄弧 0.58 rad、2.36 m、青蓝）、`heavy`（axe/maul/cleaver 等：宽弧 1.34 rad、2.30 m、金橙、重击定格/震屏）、`light`（sword/saber/moonspine 等：0.98 rad、1.68 m、银蓝）、`standard` 兜底；暴击/终结/重招分别提高 hit-stop、震屏、火花波数、变焦与闪光尺寸。

### 4.2 输入缓冲与后摇取消（Go 权威）

| 规则 | 行为 | 验证 |
| --- | --- | --- |
| 缓冲窗口 | 当前 `swing > 0` 且剩余 Tick ≤ `actionBufferWindowTicks (6)` 时收到技能请求 → 记 `bufferedSkill`，不立即扣蓝/冷却/发事件 | Go 两测试 + e2e 真实 `link.request_skill` 在半月剩余 ≤6 Tick 时按下 |
| 过早按键 | 剩余 Tick > 6 → `denied reason=casting`，不缓冲、不扣资源 | Go `RejectsEarlyPressAndInterrupt` |
| 后摇取消 | 当前命中结算后 `swingHit=true`；Tick 中 `bufferedSkill != "" && swingHit && swing <= recoveryCancelTicks (2)` 时清空当前挥击并在同一 Tick `startPlayerSkill(queued)` | Go 测试：半月起始 Tick T、命中 T+13、刺杀起手 T+16（命中+3，节省 2 Tick）；e2e：半月起手 Tick 723、命中 736、刺杀起手 739（节省 2 Tick） |
| 自然收尾 | 若缓冲按下时已进入最后 2 Tick 之后（如剩余 1 Tick），最迟在下一 Tick 起手，仍不晚于自然结束 | 同上逻辑 `swing <= 2` |
| 中断/清理 | 死亡、玩家眩晕、断线重连、复活、检查点恢复均清空 `swingHit/bufferedSkill` | Go 测试手动施加眩晕 6 Tick 后不发刺杀；代码审查清理点 |
| 资源/结算 | 真正起手时再校验已学/类型/魔法/冷却/眩晕/安全区并扣蓝/冷却，命中与伤害不变 | Go 断言 MP 60-8-9、冷却、半月 HP 150→84、刺杀 HP→81 |

## 5. 打击感表现与预览

| 表现 | 规则/实现 | 低档 |
| --- | --- | --- |
| 3D 武器拖尾 | 弧扫倾斜新月带（内径 0.62、外半径 1.0、30 段）与直线渐尖竖直光带（16 段，亮芯/外鞘/尖端），普通 alpha 混合；按武器/技能延迟（普攻 `impact_delay-0.16 s`、技能 `impact_delay × feel.delay`、冲撞 0.04 s）生成，寿命 0.26–0.62 s | shader `low_quality` 降噪声细节；拖尾仍保留 |
| 命中闪光 | 面向相机 Quad 星芒+压环，普通命中 0.62+0.46×flash 倍率，暴击更大更亮，池上限 18 | 强度 ×0.85 |
| 残影 | `create_afterimage` 复制角色模型/Skeleton3D 姿势、移除 AnimationPlayer、全网格替换 `combat_afterimage.gdshader`；冲刺每 0.085 s（0.26 s 寿命）、半月/开天/逐日命中身后、终结普攻追加、长 0.34–0.04×index | 关闭（`_spawn_afterimage` 直接返回） |
| Hit-stop / 镜头 | 命中按武器/技能/暴击/终结/溅射取 0.02–0.08 s（低档 ×0.75，上限 0.12 s）；方向镜头轻推上限 0.24、变焦 +0.025–0.078、震屏 0.12–0.35；尊重“屏幕震动”设置 | 降低 |
| 浮字 | 暴击/击倒/溅射大号浮字 0.16 s 内弹出 30% 缩放、字号 22/16、描边 4 | 保留 |
| 空间音频 | `combat_audio.gd` 10 声部 `AudioStreamPlayer3D`（unit 4.5、max 26、反距离、panning 0.85、SFX 总线）；他人施法/命中/受击/死亡/眩晕按世界位置 `play_at` 并记录共享 history | 共用 |

可复现审阅图：
- 动作预览：[animation-preview/sheet_basic.png](warrior-action/animation-preview/sheet_basic.png)（三连击/受击/眩晕）、[sheet_a.png](warrior-action/animation-preview/sheet_a.png)（焰轮/月弧/壁垒/战意/半月）、[sheet_b.png](warrior-action/animation-preview/sheet_b.png)（刺杀/烈火/冲撞/开天/逐日），各 5 片段 × 3 关键帧；脚本 `apps/client/tests/warrior_animation_preview.gd`（真实 GLB + AnimationPlayer，960×540）。
- 特效预览：[trail_arc.png](warrior-action/feel-preview/trail_arc.png)、[trail_line.png](warrior-action/feel-preview/trail_line.png)、[impact_crit.png](warrior-action/feel-preview/impact_crit.png)、[afterimage.png](warrior-action/feel-preview/afterimage.png)；脚本 `apps/client/tests/warrior_feel_preview.gd`。
- 真实玩法截图：[06_half_moon_vfx.png](warrior-action/screenshots/06_half_moon_vfx.png)、[07_pierce_vfx.png](warrior-action/screenshots/07_pierce_vfx.png)、[08_wild_charge_dash.png](warrior-action/screenshots/08_wild_charge_dash.png)、[09_wild_charge_impact.png](warrior-action/screenshots/09_wild_charge_impact.png)、[12_sky_cleave_vfx.png](warrior-action/screenshots/12_sky_cleave_vfx.png)、[13_sun_chase_vfx.png](warrior-action/screenshots/13_sun_chase_vfx.png)、[13b_combo_finisher.png](warrior-action/screenshots/13b_combo_finisher.png) 等 17 张初始 + 4 张恢复/低档。

## 6. 环境与运行命令

环境：2026-12-24，Linux x86_64 128 vCPU，Go 1.27.5（`GOTOOLCHAIN=go1.27.5`），Godot 4.7.2 stable，Blender 4.5.17，PostgreSQL 16.16（Docker 临时容器），Mesa llvmpipe 软件光栅（Xvfb `-screen 0 1280x720x24`），Python 3.11.15 `.venv`。

```sh
cd /data/nlp/ligen/mini-legend
# 资产重建与发布（72 assets；waywatcher LOD0 2,214 三角面、20 动作、GLB 792,360 B）
.venv/bin/python tools/asset_pipeline/build.py --blender blender --out build/phase2-assets --client apps/client
/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 --headless --path apps/client --import
# 服务端编译
cd apps/server && CGO_ENABLED=0 GOTOOLCHAIN=go1.27.5 go build -trimpath -o ../../build/bin/mini-legend-server . && cd ../..
# 战士门禁与回归
GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 make warrior-check
# 真实 PostgreSQL 16 + Go + Godot 端到端（约 135 s）
xvfb-run -a -s '-screen 0 1280x720x24' .venv/bin/python tools/warrior/check.py \
  --godot /tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 --project apps/client \
  --server build/bin/mini-legend-server --content build/server-content/maps.json --output build/warrior-action
# 动作 / 特效审阅图
GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 make warrior-animation-preview
GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 make warrior-feel-preview
# 无头动作手感契约
/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 --headless --path apps/client --script res://tests/combat_feel_smoke.gd
# 角色系统回归
xvfb-run -a -s '-screen 0 1280x720x24' .venv/bin/python tools/character/check.py \
  --godot /tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 --project apps/client \
  --server build/bin/mini-legend-server --content build/server-content/maps.json --output build/char-e2e-regress
```

说明：本机未安装独立 `rg` 二进制，`tools/development/godot-check.sh` 依赖 ripgrep，本轮运行 `make warrior-check` 时使用临时 PATH 中的 `grep -En` 兼容 shim；脚本/项目未修改该包装器。

## 7. 端到端验收结果（`tools/warrior/check.py`）

**PASS 134.96 s**（初始 120.5 s、PostgreSQL JSONB 持久化断言 PASS、重启恢复 7.1 s、低档 pass）。标准截图 17 张初始 + 4 张恢复 = 21 张，低档 4 张，均为 960×540。

### 7.1 新行为断言

| 项目 | 实测 |
| --- | --- |
| 三连击 | 3 次普攻起手 Tick 2040/2060/2080（间隔 20 Tick=1.0 s，连击窗口 1.65 s）；客户端记录 `attack_combo_a/b/c`（农怪阶段另行记录组合）；截图 `13b_combo_finisher.png` |
| 真实输入路径缓冲取消 | 半月起手 Tick 723、命中 736、缓冲刺杀起手 739（命中+3 Tick，较完整 18 Tick 施放节省 **2 Tick**），`skill_actions` 同时记录 `skill_half_moon` 与 `skill_pierce_thrust`；刺杀伤害 105、半月命中 85；无 `casting` 拒绝误报 |
| 打击感计数 `feel` | `hitstop=69`、`trails=36`、`impacts=43`、`afterimages=21`、`spatial_audio=19`、`trail_delays` 32 条；`combo_actions` 含 a/b/c；`skill_actions` 含 `skill_flame_wheel/half_moon/pierce_thrust/fire_sword/wild_charge/sky_cleave/sun_chase` |
| 既有技能/成长断言 | Lv5、XP 118、金币 24、月华 2、技能点 3、9 技能已学、战意姿态持久化；攻杀触发 32；冲撞伤害 73/眩晕 20 Tick/位移 3.20 m；烈火引爆 77/溅射 46；开天 220/破甲 160 Tick/追击刺杀 186=预期 186；逐日 255/日灼 140 Tick/焰轮追击 182=预期 182；24 条音频历史全部命中（含 `warrior_*`） |
| 低档 | `client-low` 以 `--quality=low` 通过，姿态/技能/等级恢复一致；低档战斗降级契约由 `combat_feel_smoke.gd` 在无头下断言（残影跳过、拖尾 `low_quality=1`） |

### 7.2 性能（Mesa llvmpipe 软件光栅，非真机）

| 指标 | 本轮战士动作战斗 | 上一轮技能套件（2026-12-24） | 变化 |
| --- | --- | --- | --- |
| 初始世界采样帧 | 1,786 帧 / 平均 17.9 fps | 1,628 帧 / 17.7 fps | 周期相近 |
| P50 / P95 / P99 | **52.52 / 78.30 / 113.90 ms** | 53.70 / 74.46 / 104.04 ms | P50 -1.18 ms；P95 +3.84 ms；P99 +9.86 ms |
| 峰值 draw calls / 图元 / objects | **615 / 138,761 / 1,230** | 615 / 138,965 / 1,321 | draw calls 持平；图元 -204；objects -91 |
| 静态内存 / 峰值 | 172,374,798 B / **213,766,253 B** | 169,641,291 B / 212,972,241 B | 峰值 +794,012 B（约 +0.76 MiB） |
| 纹理 / 视频内存 | 36,418,386 B / 46,385,590 B | 35,496,784 B / 45,325,672 B | 略增 |
| 恢复采样（66 帧） | P50/P95 57.68/138.62 ms，峰值 584 calls/106,778 图元 | 67 帧 P95 131.89 ms、峰值 990 calls | 短采样受面板/切图瞬态影响 |
| 低档采样（89 帧） | 平均 31.4 fps，P50/P95 22.22/127.66 ms，峰值 521 calls/69,752 图元 | 76 帧平均 25.1 fps、峰值 937 calls | 短采样 |

截图级 draw calls 峰值出现在城市面板（`14_city_skills_final` 249、`03` 233、`04` 236），战斗初始峰值 615 与角色面板基线一致；本轮新增 3D 拖尾/闪光/残影未抬高峰值 draw calls，但软件光栅下 P95/P99 略升（额外透明着色器与残影/拖尾绘制），作为真实基线记录，不作为真机结论。

## 8. 验收中修复的问题

1. **链式施法漏播动画**：缓冲/连击在同一 Tick 切换 `swing` 但 `prev_swing` 仍非 0，最初只在 `prev_swing==0` 触发动画切换 → 改为检测 skill 变化/`swing` 上升（`started_cast`），e2e 断言双技能片段记录。
2. **动作预览错位/静止**：预览脚本在 `seek` 后立即 `pause` 且镜头位于角色背面 → 改为播放中采样、正面 3/4 机位，并校正动画接触表（确认为预览脚本问题而非生成器）。
3. **GLB 超出 1 MiB 预算**：20 片段时间数据使 GLB 1,356,412 B 超限 → 导出启用 `export_optimize_animation_size=True`（保持 armature 动画），降到 792,360 B 且通过确定性/预算测试。
4. **着色器错误**：`combat_slash.gdshader` 修改后引用未定义变量 `hot` 导致 SHADER ERROR；拖尾着色器对负值做 `pow` → 分别改为现有 `band/edge` 混合与平方距离计算，重跑日志无着色器错误。
5. **拖尾/残影截图中不可见**：直线拖尾在命中后 +90 ms + 快照/截图延迟下已接近寿命末端，残影寿命偏短 → 延长直线/技能拖尾寿命、残影淡化寿命与 alpha，调整截图等待（野蛮冲撞 180 ms、连击 130 ms），并在特效预览中逐项确认。
6. **端到端脚本稳定性**（未放宽任何产品断言）：① 攻杀触发为概率，低普攻次数下偶发不触发 → 保留全程观测并在未触发时调用既有 `_farm_until_proc(0, 15000)` 实测到触发；② 多目标范围技能首个 `hit` 事件可能是未破甲/未日灼的邻近怪 → 命中过滤改为断言目标 `sky_id`/`sun_id`；③ 蚀骨守林兽被击杀后需等 15 s 重生，旧等待点会被猎犬追击 → 在距灰烬岭守林兽巢 6.65 m（8 m 兴趣圈内）且距灰烬路猎犬巢约 10 m（超出 6.8 m 牵引 + 1.9 m 攻击距离）的安全观察点 (-12.7,-6.4) 等待，并从北侧 3 m 接近以只拉守林兽；④ 回城路线在复活点增加营地出口路径点。

## 9. 回归测试结果

| 套件 | 命令/范围 | 结果 |
| --- | --- | --- |
| 资产构建与发布 | `tools/asset_pipeline/build.py` | **PASS**（72 assets，waywatcher 20 动作，GLB 792,360 B，SHA-256 `86cd0c16…`） |
| 资产目录/清单校验 | `unittest discover -s tools/asset_pipeline -p test_catalog.py` | **19 项 PASS**（198.294 s） |
| 生成器确定性 | `test_generators.py -k repeated_builds`（装备+角色两次构建逐字节一致）与 `-k character` | **PASS**（85.708 s / 75.650 s） |
| 内容管线 | `.venv/bin/python -m unittest discover -s tools/content_pipeline` | **62 项 PASS**（161.731 s） |
| 音频账本/生成器 | `.venv/bin/python -m unittest discover -s production/art/audio -p 'test_*.py'` | **7 项 PASS**（3.723 s） |
| Go 全量 | `cd apps/server && GOTOOLCHAIN=go1.27.5 go test ./... -count=1` | **PASS**（4.322 s） |
| Go `vet` | `cd apps/server && GOTOOLCHAIN=go1.27.5 go vet ./...` | **PASS** |
| Go 竞态 | `cd apps/server && GOTOOLCHAIN=go1.27.5 go test -race ./... -count=1` | **PASS** |
| Go 战士/角色专项 | `go test ./... -run 'TestWarrior|TestCharacter' -count=1 -v` | **PASS**（含新增动作缓冲 2 项，共 21 项） |
| 客户端无头冒烟 | `phase0_smoke`、`character_panel_smoke`、`warrior_panel_smoke`、`combat_feel_smoke`、`assets_smoke`、`maps_smoke`、`touch_move_smoke`、`mobile_entry_smoke`、`world_connection_smoke`、`realm_entry_smoke`、`combat_hud_smoke`、`--quit-after 3` | **全部 PASS**（0 个 ERROR/SCRIPT ERROR/Parse Error） |
| 战士专项入口 | `make warrior-check` | **PASS**（内容测试 4 项 + Go `TestWarrior` + `combat_feel_smoke`） |
| 战士端到端 | `tools/warrior/check.py`（真实 PostgreSQL 16 + Go + Godot） | **PASS 134.96 s**（初始 120.5 s、恢复 7.1 s、低档 pass） |
| 角色系统端到端回归 | `tools/character/check.py`（真实 PostgreSQL 16 + Go + Godot） | **PASS 89.13 s**（初始 72.3 s、恢复 8.4 s、低档 pass；峰值 615 draw calls） |

**本轮未重跑**：`make check` 全量门禁、`tools/equipment/check.py`、`tools/inventory/check.py`、`tools/first_continent/check.py`、全量 `make content` 资产重建（已单独重建并发布本切片资产）与多客户端/真机测试。`tools/character/check.py` 真实回归已通过。

## 10. 完成定义（DoD）对照

| 要求 | 状态 | 证据 |
| --- | --- | --- |
| 正式角色具备基础移动/待机/普攻连击/受击/眩晕与全技能独立动作，握点/装备外显兼容 | 完成 | 20 动作清单/时长测试、动作预览 3 张接触表、`combat_feel_smoke.gd`、装备外显回归 |
| 动作状态机与攻速/受击/眩晕/一次性动作衔接 | 完成 | `combat_actor.gd` loop/one-shot/action_lock；`combat_stage.gd` 挥击切换、连击窗口、链式施法检测；e2e 三连击与缓冲双技能 |
| 普攻连击/连续攻击、锁定/自动选择沿用权威服务端 | 完成（复用+动画） | 服务端普攻三连击时序/瞄准/攻杀/附刃已由原 Go/e2e 覆盖；新增 a/b/c 动作与终结表现断言 |
| 输入缓冲、后摇取消与中断清理 | 完成 | Go 2 项测试；e2e 真实网络按键 Tick 723/736/739 节省 2 Tick；死亡/眩晕/断线/复活/恢复清理 |
| 动作打击感：3D 拖尾、刀光/命中闪光、残影、hit-stop、镜头轻推、暴击浮字、空间音频 | 完成（工程） | 3 个新着色器 + 预览图 + e2e `feel` 计数；空间音频 10 声部与坐标/历史由无头测试断言 |
| 武器/普攻/技能差异化与低档降级 | 完成 | 四族武器参数、10 技能轨迹几何/色板/提前量/残影/定格差异；低档关闭残影/降噪/降火花/降闪光/降 hit-stop 经测试与代码路径 |
| 服务端权威、协议 2 无新字段、无数据库迁移、复用既有系统 | 完成 | 仅 `combat.go` transient 字段；无协议/Schema 改动；复用既有装备/怪物/地图/HUD/音频账本 |
| 真实运行、截图、性能与回归 | 完成（本地软件光栅） | e2e PASS 134.96 s、21 标准 + 4 低档 960×540 截图、17 张初始证据、P50/P95/P99 52.52/78.30/113.90 ms、峰值 615 calls/138,761 图元；上述套件回归 |
| 文档与 ADR | 完成 | 本报告、`docs/reports/warrior-action/`、ADR-017、设计 8.4、GAME_DESIGN、UI_UX_DESIGN、NETWORK_ARCHITECTURE、CONTENT_PIPELINE、PROJECT_STATUS、ROADMAP、WORKLOG、README |
| 产品/真机/人工验收 | 待外部采集 | 见第 11 节 |

## 11. 缺口、限制与下一步

- **女性角色与正式高模动作**：女性骨架/多体型未实现；`asset.waywatcher` 仍为 24 骨骼程序化角色（本次扩展了 20 条原创片段）；CC0 Quaternius 71 骨骼原型未接入正式世界。装备/怪物/地图外显沿用既有资产。
- **动作系统深度**：不含根运动、自由连段/取消到闪避、长按蓄力、逐武器独立动作集、AnimationTree/IK；拖尾为参数化几何而非骨骼武器轨迹采样；攻击动画速度由 cast 窗口决定，攻速仅改变服务端挥击 Tick 与播放速度比（若攻速低于 1.0 与片段时长不一致时仍按比例缩放）。
- **怪物受击/硬直动画**：怪物 hit/stun 仍以模型后坐、位置/状态与星环表现，无独立怪物受击动画片段。
- **PvP 与 Boss 实机 UI 验收**：动作缓冲、眩晕打断、连招表现通过 Go 测试与单客户端 PvE e2e 验证；双客户端 PvP/多人 Boss 同屏的动作密度、残影/拖尾数量上限与帧时未做专项 e2e/压力测试。当前残影/拖尾/闪光有池上限（闪光 18）但未在 24 人团战下负载验证。
- **低档战斗 e2e**：低档 resume 在城市安全区执行，仅验证设置/恢复与无头 contract（残影关闭等）；未在真实野外战斗连续采样低档帧时。
- **真机/音频评审**：帧时、内存、draw calls 为 Xvfb + Mesa llvmpipe 软件光栅基线；未测真机触控/发热/PSS、真实 WSS/移动网络、人工听感（空间声部量、音效平衡）与视频录制；`screen_shake` 关闭时镜头轻推被抑制，但未做无障碍人工验收。
- **下一步**：产品负责人确认动作/打击感方向与资源投入 → 结合实机数据调优 hit-stop/镜头幅度/音效混音与残影密度 → 评估正式高模/女性骨架/动作重定向与逐武器动作集 → 补双客户端 PvP/Boss 与团战密度 e2e、低档野外战斗帧时、真机与人工声画验收。
