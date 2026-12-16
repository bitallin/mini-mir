# Phase 2 · 治疗药剂试验（灰烬古道）

2026-12-16 · 在单人[灰烬古道野外试炼](PHASE_2_FIELD.md)上启用 HUD 一直保留的“治疗药剂”按钮，由 Go 服务端结算次数、回血与冷却，并接入自动战斗的低生命优先饮用。药瓶数、生命、冷却、飘字量和重试补给都随快照同步；客户端只发送一次性 `Action: "potion"` 指令。未接入正式联机世界、双人/职业/存档模式或商店经济。

![治疗药剂回血与冷却计数](phase-2/field/potion.png)

## 规则与交互

- HUD 右下“治疗药剂”按钮在单人灰烬古道试炼中启用（其它试炼、预览和存档模式维持禁用或静态占位）；按钮上的计数来自服务端快照，不再使用预览占位数字。满血、倒地、已清场、冷却中或无剩余药瓶时按钮置灰；受伤且可饮用时恢复高亮。
- 服务端在 `hunt` 中增加 `Potions` 与 `PotionCD`（均 `json:",omitempty"`），每次试炼（含再战）初始 3 瓶。收到 `potion` 动作时 `drinkPotion()` 校验玩家存活、未清场、有药、冷却为 0 且生命低于上限，然后回复 `min(50, MaxHP - HP)`、扣除 1 瓶、进入 20 Tick（1.0 秒）冷却，并把实际回复量写入 `Field.Healed` 供客户端显示绿色 `+N` 飘字。
- 饮用动作占用该服务端 Tick：不移动、不普攻、不施放地火，也不推进怪物与精英动作。`advance()` 每 Tick 递减冷却；满血、冷却中、空瓶、倒地或已清场时的请求被拒绝且不扣药。`retryField()` 由 `newField()` 补满 3 瓶并清空冷却。
- 自动战斗保持 `Auto` 开关规则，在 `autoIntent()` 最前检查 `2 * HP <= MaxHP` 且还有药、冷却结束，优先返回 `potion`；否则继续选最近目标、靠近、普攻或按冷却施放地火。手动点击治疗药剂不会关闭自动（自动战斗下的手动移动/普攻/地火/拾取/换装接管见[自动战斗试验](PHASE_2_AUTO.md)）；输入协议仍只有 `Seq/DX/DZ/Action`。
- 客户端无新增消息类型：`hud.gd` 增加 `potion_available`、`potion_requested` 与 `set_potions(remaining, ready)`；`trial.gd` 仅在单人野外置 `potion_available=true`，把按钮点击转成一次性 `Action: "potion"`，根据快照刷新计数、禁用状态和回血飘字，并新增 `--potion-check` 观察器选择。

## 验证

- Go 规则用例（[field_test.go](../../apps/server/cmd/nightfall/field_test.go)）：
  - `TestFieldPotionHealCooldownAndLimit`：初始 3 瓶；40 生命饮用回复 50 到 90（`Healed=50`）并扣至 2 瓶、进入 20 Tick 冷却；立即再按被冷却拦截且不扣药；冷却结束后 90 → 120 封顶只回 30（`Healed=30`）；满血与 0 瓶请求均被拒绝；清场后 `retry` 补满 3 瓶并清空冷却与飘字量。
  - `TestAutoFieldUsesPotionAtLowLife`：70 生命（高于一半）自动战斗不喝药；50 生命时自动喝药到 100、剩 2 瓶、进入冷却；冷却中不重复喝；冷却结束后再次自动喝药到 100、剩 1 瓶，自动开关保持开启。
- 无头端到端：`make field-potion-check` 在真实 Go 进程 + Godot 无头客户端上运行，结果为 `PASS potion field: hp 64 → 114, ×3 → ×2, HUD count + 20-tick cooldown lock at tick 119 (press tick 98, heal tick 99)`。客户端先摇杆进入三只猎犬包围，待生命降到 70 以下后触摸 HUD 药剂；核对实际回血、3→2 瓶、HUD 计数显示 `2`、冷却中按钮禁用，再撤回安全点并确认冷却结束后按钮重新解锁。
- 渲染窗口验证：Xvfb、960 × 540、Compatibility 低档（Mesa llvmpipe）下同一 `--check-trial --potion-check` 于第 139 Tick 通过（按下 117、回血 119）；上图为 `potion.png`，可见绿色 `+50`、生命 `114 / 120`、三只猎犬包围与右侧药剂计数 `2`。
- 回归：`make hud-check` 九组横屏/安全区控件对照、`make field-check`（6 杀、Lv.2 + 50 XP、换装 98/68/98）、`make field-auto-check`（自动两波/精英/拾取）、`make trial-check`、`make duo-check` 均通过；`go test -race ./...` 与 `go vet ./...` 通过。

```sh
make field-potion-check
mkdir -p build/field/potion-frames
xvfb-run -a build/field/nightfall --field "${GODOT_BIN:-godot}" \
  --path "$PWD/build/field/project" --resolution 960x540 --rendering-method gl_compatibility \
  --audio-driver Dummy -- nightfall --quality=low --check-trial --potion-check \
  --trial-frames="$PWD/build/field/potion-frames"
```

## 边界与下一步

- 仅单人灰烬古道试炼；双人、职业、行囊/领主/存档模式按钮仍禁用，`duo.step` 不处理药剂动作。
- 当前为每局固定 3 瓶、每瓶固定 50 点、1 秒冷却和固定半血自动饮用阈值；没有商店/金币购买、按比例回血、药剂强化或共享冷却，也没有饮药动作；除数值、按钮计数与飘字外，后续已接入[程序化音效](PHASE_2_SFX.md)的受伤 `hurt` 与治疗 `heal` 提示。
- 手动与自动模式共用服务端规则；自动战斗在饮用当 Tick 跳过移动与攻击，随后继续既定目标，不会绕行或等待回血；也没有离线托管或掉线恢复（清场后的自动再战见[自动战斗试验](PHASE_2_AUTO.md)）。手机触控体验、长期消耗与产出曲线、是否接入正式系统与产品验收留待后续评审。
