# Phase 2 · 自动战斗试验（灰烬古道）

2026-12-16 · 在单人[灰烬古道野外试炼](PHASE_2_FIELD.md)上启用 HUD 一直保留的“自动战斗”按钮，验证传奇式自动寻敌、走位、普攻、地火、挑战精英与拾取的独立试验。状态、伤害、击杀、升级、掉落和拾取仍由 Go 按 20 Hz 结算；客户端只发送开关指令和既有控件输入。未接入正式联机世界、职业/双人/存档模式或关掉客户端后的离线挂机。

![自动战斗施放地火](phase-2/field/auto.png)

## 规则与交互

- HUD 右下“自动战斗”按钮在单人灰烬古道试炼中启用（其它试炼和预览维持禁用/静态外观）；点击/触摸切换后按钮文字变为“开启”并显示绿色，客户端发一次 `Action: "auto"` 指令。
- 服务端在 `intent` 之外不新增消息类型：收到 `auto` 就翻转本席 `Field.Auto`，在快照 `Field` 中带回（`omitempty`）。开启后每个服务端 Tick 覆盖移动、普攻和地火为自动决策；玩家手动摇杆/普攻输入暂不生效，再点一次“自动”关闭并立即清除移动与按键意图。
- 自动策略（仅开放场地直线移动）：
  - 每个 Tick 先检查生命：`2 * HP <= MaxHP` 且还有治疗药剂、冷却结束时优先返回 `potion`，由同一步结算回血并跳过本 Tick 战斗；否则再按下列规则行动（详见[治疗药剂试验](PHASE_2_POTION.md)）。
  - 猎犬波次中选最近的存活猎犬。距目标大于 `reach - 0.15 m`（默认 1.65 m）时沿直线靠近；地火冷却结束且最近目标在 `FireRadius`（2.45 m）内时施放地火；进入 `reach` 后保持普攻。
  - 两波清完后目标切到场地精英点：进入 1.65 m 内普攻并在冷却结束施放地火；出现掉落时走到 1.6 m 内提交 `pickup`；拾取完成即停止动作。
  - 倒地或被清场后仍可手动重试；`retryField` 保留 `Auto` 状态，重试后自动继续。状态由快照驱动，与手动试炼共用动作、特效、血条、经验与 HUD 逻辑。

## 验证

- 自动低血喝药由 `TestAutoFieldUsesPotionAtLowLife` 覆盖（高于半血不喝、低于半血自动喝、冷却中不重复、冷却结束再喝）。Go 规则用例（[field_test.go](../../apps/server/cmd/nightfall/field_test.go)）：`TestAutoFieldClearsWavesEliteAndLoot` 确定性在 235 Tick 内清完两波、击杀精英、拾取并达到 6 杀 / Lv.2 / 50 XP / 攻击 98，玩家 HP 140、地火 4 次；`TestAutoToggleOffStopsAndRetryKeepsToggle` 验证关闭自动后 80 Tick 内不移动、不击杀、不施法，以及重试保留自动开启状态。
- 无头端到端：`make field-auto-check` 在真实 Go 进程 + Godot 无头客户端上只点击一次 HUD“自动战斗”按钮，于第 233 Tick 输出 `PASS auto field: auto toggle, two waves, fire, elite, loot, Lv.2 + 50 XP at tick 233 (toggle tick 1, casts 4)`。x86-64、Go 1.27.5、Godot 4.7.2、headless 60 帧上限。
- 共享 HUD 回归：`make field-check` 的手动弹窗试炼仍为 `PASS field: chase, fire, 2 waves, 6 kills, Lv.2 + 50 XP, elite, pickup, rematch, swap 98/68/98`；`make trial-check` 仍为 `PASS trial: movement, windup, damage, pickup, rematch, hits [4, 3]`；`make field-auto-check` 的 `go test -race ./cmd/nightfall` 通过。
- 渲染窗口验证：Xvfb、960 × 540、Compatibility 低档（Mesa llvmpipe）下同一 `--check-trial --auto-check` 运行于第 250 Tick 通过（切换 Tick 19，地火 4 次），并保存 `auto-fire.png`（上图为其中一帧：地火命中三只猎犬、-110 伤害、按钮显示“开启”）与 `auto-elite.png`。

```sh
make field-auto-check
mkdir -p build/field/auto-frames
xvfb-run -a build/field/nightfall --field "${GODOT_BIN:-godot}" \
  --path "$PWD/build/field/project" --resolution 960x540 --audio-driver Dummy -- \
  nightfall --quality=low --check-trial --auto-check --trial-frames="$PWD/build/field/auto-frames"
```

## 边界与下一步

- 仅单人灰烬古道试炼；双人、职业、行囊/领主/存档模式仍禁用按钮且服务端不处理双人房间的 `auto`。没有离线挂机、后台运行、自动重试循环或掉线后托管。
- 自动走位只有开放场地直线靠近，没有障碍寻路、走位闪避预警或目标切换策略；地火按冷却与最近目标距离施放，不做多目标密度判断。手动输入在自动开启期间被覆盖，未提供“手动立即接管”。
- 现有 HUD 布局、截屏与数值未改；自动按钮在预览静态样式中仍为占位外观。手机触控体验、长时间挂机收益曲线、掉线/重连下的自动状态、是否进入正式联机与产品验收留待后续评审。
