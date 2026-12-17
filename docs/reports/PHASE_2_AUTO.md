# Phase 2 · 自动战斗试验（灰烬古道）

2026-12-16 · 2026-12-17 补充精英预警闪避。在单人[灰烬古道野外试炼](PHASE_2_FIELD.md)上启用 HUD 一直保留的“自动战斗”按钮，验证传奇式自动寻敌、走位、普攻、地火、挑战精英与拾取的独立试验。状态、伤害、击杀、升级、掉落和拾取仍由 Go 按 20 Hz 结算；客户端只发送开关指令和既有控件输入。未接入正式联机世界、职业/双人/存档模式或关掉客户端后的离线挂机。

![自动战斗施放地火](phase-2/field/auto.png)

## 规则与交互

- HUD 右下“自动战斗”按钮在单人灰烬古道试炼中启用（其它试炼和预览维持禁用/静态外观）；点击/触摸切换后按钮文字变为“开启”并显示绿色，客户端发一次 `Action: "auto"` 指令。
- 服务端在 `intent` 之外不新增消息类型：收到 `auto` 就翻转本席 `Field.Auto`，在快照 `Field` 中带回（`omitempty`）。开启后每个服务端 Tick 自动决策移动、普攻和地火；再点一次“自动”关闭并立即清除移动与按键意图。自动开启期间收到新的手动移动、普攻、地火、拾取或切换装备输入时，服务端立即关闭自动并在同一 Tick 执行该手动输入（见“手动接管”）；点击治疗药剂不会关闭自动。
- 自动策略（仅开放场地直线移动）：
  - 每个 Tick 先检查生命：`2 * HP <= MaxHP` 且还有治疗药剂、冷却结束时优先返回 `potion`，由同一步结算回血并跳过本 Tick 战斗；否则再按下列规则行动（详见[治疗药剂试验](PHASE_2_POTION.md)）。
  - 猎犬波次中选最近的存活猎犬。距目标大于 `reach - 0.15 m`（默认 1.65 m）时沿直线靠近；地火冷却结束且最近目标在 `FireRadius`（2.45 m）内时施放地火；进入 `reach` 后保持普攻。
  - 两波清完后目标切到场地精英点：进入 1.65 m 内普攻并在冷却结束施放地火；精英进入预警（`Warning > 0`）时暂停进攻，按 16 方向单步风险评估移出重击扇形与 2.66 m 半径并等待预警结束，随后恢复进攻；出现掉落时走到 1.6 m 内提交 `pickup`；拾取完成即清场，并在自动仍开启时进入 3.0 秒自动再战倒计时（见下节）。
  - 倒地后仍可手动重试；清场后若自动仍开启则进入 3 秒自动再战倒计时，手动再战或关闭自动立即接管；`retryField` 保留 `Auto` 状态，重试后自动继续。状态由快照驱动，与手动试炼共用动作、特效、血条、经验与 HUD 逻辑。

## 验证

- 自动低血喝药由 `TestAutoFieldUsesPotionAtLowLife` 覆盖（高于半血不喝、低于半血自动喝、冷却中不重复、冷却结束再喝）。Go 规则用例（[field_test.go](../../apps/server/cmd/nightfall/field_test.go)）：`TestAutoFieldClearsWavesEliteAndLoot` 确定性在 246 个模拟步内清完两波、闪避重击、击杀精英、拾取并达到 6 杀 / Lv.2 / 50 XP / 攻击 98，玩家 HP 140、地火 4 次；`TestAutoFieldDodgesEliteSlam` 覆盖开阔地与贴右墙两种情况（见下节）；`TestAutoToggleOffStopsAndRetryKeepsToggle` 验证关闭自动后 80 Tick 内不移动、不击杀、不施法，以及重试保留自动开启状态。
- 无头端到端：`make field-auto-check` 在真实 Go 进程 + Godot 无头客户端上只点击一次 HUD“自动战斗”按钮，于第 245 Tick 输出 `PASS auto field: auto toggle, waves dodge and clear, fire, elite, loot, Lv.2 + 50 XP at tick 245 (toggle tick 1, casts 4, sfx 33)`；同时断言界面音历史含点击按钮的 `tap` 与地火冷却结束的 `ready` 轻音。x86-64、Go 1.27.5、Godot 4.7.2、headless 60 帧上限。
- 共享 HUD 回归：`make field-check` 的手动弹窗试炼仍为 `PASS field: chase, fire, 2 waves, 6 kills, Lv.2 + 50 XP, elite, pickup, rematch, swap 98/68/98`；`make trial-check` 仍为 `PASS trial: movement, windup, damage, pickup, rematch, hits [4, 3]`；`make field-auto-check` 的 `go test -race ./cmd/nightfall` 通过。
- 渲染窗口验证：Xvfb、960 × 540、Compatibility 低档（Mesa llvmpipe）下同一 `--check-trial --auto-check` 运行于第 261 Tick 通过（切换 Tick 17，地火 4 次，33 条音效事件），并保存 `auto-fire.png`（上图为其中一帧：地火命中三只猎犬、-110 伤害、按钮显示“开启”）、`auto-elite.png` 与 `auto-dodge.png`（见下节）。

```sh
make field-auto-check
mkdir -p build/field/auto-frames
xvfb-run -a build/field/nightfall --field "${GODOT_BIN:-godot}" \
  --path "$PWD/build/field/project" --resolution 960x540 --audio-driver Dummy -- \
  nightfall --quality=low --check-trial --auto-check --trial-frames="$PWD/build/field/auto-frames"
```

## 自动闪避精英重击预警

2026-12-17 补充：自动战斗面对精英扇形重击预警时不再原地硬吃伤害，而是先侧移出红色扇形/半径并等待预警结束，再继续输出。

![自动闪避精英重击预警](phase-2/field/auto-dodge.png)

- 服务端：`field.go` 提取场地边界与 `eliteSlamRadius = 2.66` 常量，`autoIntent` 在精英阶段且 `s.Warning > 0` 时不再开始普攻/地火或继续靠近，只做规避移动并等到预警归零后再进入正常进攻分支。`slamRisk(x, z)` 复用与 `resolveSlam` / `telegraph.gdshader` 相同的判定：在半径内且 `along*.47 - across*.883 > 0` 时返回距离开出扇形/半径的剩余安全距离（`min(2.66-d, side)`），否则为 0。`dodgeSlam()` 枚举 16 个方向、每步 `moveStep=0.2 m` 并钳制在场地 `x∈[-2.6,4.4]`、`z∈[-2.8,1.85]`，取风险最低的相邻点；风险相同保留较早候选保证确定性。贴墙时即使无法径向外移，也会沿墙侧移出扇形；预警结束后 `Result == "dodge"`，未避开则仍按原规则受到 40 点伤害。
- Go 用例：`TestAutoFieldDodgesEliteSlam` 分别把自动角色放在开阔地 `(eliteX+1.6, eliteZ)` 与贴右墙 `(maxFieldX, eliteZ)`，设置 `Warning=16` 与指向玩家的 `AimX/AimZ`，逐 Tick 推进 16 次后断言 `Result == "dodge"`、玩家生命与精英生命均未变化；覆盖开阔地与场地边界两种路径。
- 端到端：`field_auto_check.gd` 在 `Result == "dodge"` 时记录 `saw_dodge`，在预警剩余 ≤12 Tick 时捕获 `auto-dodge` 截图，并在清场音效断言中加入 `slam` 与 `dodge`（共 11 类事件），同时要求界面音历史含 `tap` 与冷却结束 `ready`；无头 `make field-auto-check` 于第 245 Tick PASS（`sfx 33`），Xvfb 960 × 540 Compatibility 低档于第 261 Tick PASS（切换 Tick 17，`sfx 33`），`auto-dodge.png` 显示自动按钮“开启”、精英预警 0.6 秒与红色扇形、角色已移至扇形边缘外且未被击中。
- 影响：精英在预警中段被击杀的旧路径改为等待预警结束后击杀，首场清场由第 233 Tick 推后到第 245 Tick（无头）；后续自动再战倒计时与第二场就绪相应顺延（见上节 305 / 323 Tick）；无头与窗口回归均无新增伤害，仍为 Lv.2 / 50 XP / 攻击 98 / HP 140。

## 自动再战循环

2026-12-16 补充：自动战斗清场后不再停在结算画面等待手动再战，而是进入 60 Tick（3.0 秒）倒计时并自动开始下一场，形成单人在线试炼内的连续挑战循环。

![自动再战倒计时](phase-2/field/loop.png)

- 服务端：`hunt` 新增导出的 `AutoWait`（`json:",omitempty"`）。清场动作（拾取完成或已拥有月脊击败精英）在自动开启时把 `AutoWait` 置为 60；已清场且存活时每个服务端 Tick 递减，归零后调用 `retryField()` 进入下一场，保留等级、经验、装备与 `Auto`，补满生命和 3 瓶药剂并清空冷却与倒计时。`Action:"retry"` 立即再战并保留自动；关闭自动将 `AutoWait` 清 0 并取消倒计时；倒地不自动复活，仍需手动再战。
- 客户端：`combat_bindings.gd` 在已清场且自动开启时于提示区显示 `自动再战 X.X 秒`；`trial.gd` 新增 `--loop-check` 观察器选择。
- Go 用例（[field_test.go](../../apps/server/cmd/nightfall/field_test.go)）：`TestAutoFieldRetriesClearedRound` 验证自动清场时 `AutoWait=60`、倒计时结束前保持第一场、第 60 Tick 自动进入第二场（Lv.2 / 50 XP / 攻击 98 / 生命 140 / 3 瓶药剂 / 自动仍开启）；`TestAutoRetryCancelsAndIgnoresDeath` 验证关闭自动取消倒计时、重新开启重新计时、手动再战立即接管，以及倒地不自动重试。
- 端到端：`make field-loop-check` 无头通过 `PASS auto loop field: 60-tick retry countdown, Round 2 ready at tick 305 (clear tick 245, toggle tick 1, auto true)`；Xvfb 960 × 540 Compatibility 低档窗口通过，输出 `PASS auto loop field: 60-tick retry countdown, Round 2 ready at tick 323 (clear tick 264, toggle tick 20, auto true)`，并保存 `loop.png`（图中已清场结算画面下方显示 `自动再战 2.5 秒`、Lv.2、攻击 98、药剂计数 3、自动按钮“开启”）。

```sh
make field-loop-check
mkdir -p build/field/loop-frames
xvfb-run -a build/field/nightfall --field "${GODOT_BIN:-godot}" \
  --path "$PWD/build/field/project" --resolution 960x540 --rendering-method gl_compatibility \
  --audio-driver Dummy -- nightfall --quality=low --check-trial --loop-check \
  --trial-frames="$PWD/build/field/loop-frames"
```

## 手动接管

2026-12-16 补充：自动战斗期间玩家不再被锁定；摇杆/移动、普攻、地火、拾取或切换装备输入会立即接管。

![手动移动接管自动战斗](phase-2/field/takeover.png)

- 服务端：`encounter.step` 只对序号递增的新输入判定手动接管：`DX/DZ` 非零或 `Action` 为 `attack`、`fire`、`pickup`、`swap` 时，若本席 `Field.Auto` 开启则置为关闭并清空 `AutoWait`，同一 Tick 继续按手动输入移动、施放、拾取或换装；`potion` 与 `auto` 开关不触发接管。倒地/结算流程仍按既有规则处理手动 `retry`。
- 客户端：`hud.gd` 新增 `set_auto()`/`sync_auto()`，`combat_bindings.display` 按服务端快照同步“自动战斗”按钮的按下状态、文字（`自动`/`开启`）和颜色；仅在服务端快照的 `Field.Auto` 发生切换时更新，避免本地点击后等待回包期间被旧快照闪回。`trial.gd` 新增 `--takeover-check` 观察器选择。
- Go 用例：`TestAutoStopsOnManualInput` 验证手动移动取消自动并实际移动、之后不再自动移动或施法；手动普攻、地火、切换装备在取消自动的同一 Tick 生效；点击治疗药剂不关闭自动。
- 端到端：`make field-takeover-check` 无头输出 `PASS auto takeover: manual stick canceled auto, HUD synced off and player stopped at tick 52 (auto tick 2, move 0.55 → 0.35)`；Xvfb 960 × 540 Compatibility 低档窗口输出 `PASS auto takeover: manual stick canceled auto, HUD synced off and player stopped at tick 78 (auto tick 25, move 0.51 → 0.11)`，并保存 `takeover.png`（手动左移后自动按钮文字为“自动”且未按下，停止摇杆后位置保持不变）。

```sh
make field-takeover-check
mkdir -p build/field/takeover-frames
xvfb-run -a build/field/nightfall --field "${GODOT_BIN:-godot}" \
  --path "$PWD/build/field/project" --resolution 960x540 --rendering-method gl_compatibility \
  --audio-driver Dummy -- nightfall --quality=low --check-trial --takeover-check \
  --trial-frames="$PWD/build/field/takeover-frames"
```

## 边界与下一步

- 仅单人灰烬古道试炼；双人、职业、行囊/领主/存档模式仍禁用按钮且服务端不处理双人房间的 `auto`。没有离线挂机、后台运行、掉线后托管或跨会话恢复；自动再战只在客户端保持连接的试炼会话内循环，长期轮次收益曲线尚未调优。
- 自动走位在开放场地直线靠近，精英重击预警时按 16 方向单步风险规避并等待预警结束，但没有障碍寻路、绕行、目标切换策略或对猎犬攻击的闪避；地火按冷却与最近目标距离施放，不做多目标密度判断。手动移动、普攻、地火、拾取与切换装备会关闭自动并在同一 Tick 接管；点击治疗药剂与“自动”按钮不触发接管。
- 现有 HUD 布局、截屏与数值未改；自动按钮在预览静态样式中仍为占位外观。手机触控体验、长时间挂机收益曲线、掉线/重连下的自动状态、是否进入正式联机与产品验收留待后续评审。
