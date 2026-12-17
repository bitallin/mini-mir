# Phase 2.6 · 危殆与受击反馈

2026-12-17 · 在既有 HUD 全屏暗角上加入由权威生命值驱动的**受伤闪红**与**低生命脉冲暗角**，与[程序化音效](PHASE_2_SFX.md)（含后续新增的 `low_life`、`death`、`dodge` 提示）共同覆盖关键生存反馈。客户端只消费 Go 快照中的 `HP` / `Field.MaxHP` / `Round`，不新增协议字段或服务端规则；表现仍为候选/内部评审，真机听感与产品声画评审待后续。

![受击闪红与低生命暗角](phase-2/field/danger.png)

## 规则与实现

- [hud_vignette.gdshader](../../production/art/phase2_preview/godot/hud_vignette.gdshader) 保留原暗蓝边缘压暗，新增两个 float uniform：
  - `low_life`：0–1，沿屏幕四边向内衰减的深红边缘；低于满强度时以 `TIME` 约 6.5 rad/s 脉冲，接近 1（倒地）时转为稳定红边避免死亡画面闪烁。
  - `hurt`：0–1，受击时额外叠加的短促红边闪烁，与低生命红边共用边缘场，不遮住中央战场和 HUD。
- [hud.gd](../../production/art/phase2_preview/godot/hud.gd) 保存 `_vignette` ShaderMaterial，新增 `set_danger(low_life, hurt := 0.0)` 钳制并写入两个 uniform；预览与未进入战斗时保持默认 0，不改变现有 HUD 布局与控件。
- [combat_bindings.gd](../../production/art/phase2_preview/godot/combat_bindings.gd) 在每次 `display(state)` 时调用 `_update_danger(state, hp_limit)`：
  - `low_life = clamp((0.5 - HP / MaxHP) / 0.5, 0, 1)`：满血与半血以上为 0，低于半血开始提示（与自动战斗半血喝药阈值一致），0 血为 1。
  - 同一 `Round` 内 `HP` 下降时触发 `hurt = 1.0`，用 0.42 s Tween 衰减到 0；连续受击会重启 Tween，回血、切换回合或首次快照时终止闪烁并归零。倒地后 `low_life = 1` 保持到再战复位。
  - 所有共享试炼入口（单人野外、单精英试战、双人、职业、存档）使用同一 HUD 绑定，因此自动获得危殆反馈；本轮只在单人野外与基础试炼/双人回归验证。
- 着色器源变化已同步到 [effects.json](../../production/art/phase2_preview/effects.json)：`fx.hud_vignette` 由 0 个 uniform / 357 B 更新为 `low_life`、`hurt` 两个 float uniform / 1,002 B（SHA-256 前缀 `2cb3de773bdd`）；整包由 19 uniform / 8,198 B 更新为 21 uniform / 8,843 B，预算仍为单文件 4,096 B、整包 12 shader / 32 uniform / 16,384 B。清单校验与[着色器/VFX 源清单](PHASE_2_EFFECTS.md)文档同步刷新。

## 验证

- 新增 `production/art/phase2_preview/godot/field_danger_check.gd` 与 `trial.gd --danger-check` 分支、Makefile `field-danger-check`：无头在真实 Go 进程 + Godot 客户端中从满血开始：
  1. 满血断言 `low_life = 0`、`hurt = 0`；走到猎犬群中央 `(1.0, 0, -0.8)` 后松手原地不攻击；
  2. 每帧断言 `low_life` 与生命比例公式误差 ≤ 0.03；每次观察到的掉血帧断言 `hurt > 0.5`；首次低于半血时记录 `danger` 截图；
  3. 0 血时断言提示包含“已倒下”并记录 `down` 截图；等待 30 Tick 后断言 `low_life ≥ 0.97` 且 `hurt ≤ 0.05`（闪烁已衰减）；
  4. 点击“再战”，断言进入第 2 场、回满生命且两个 uniform 归零；要求受伤闪烁、低生命与倒地均被观察到且只倒地一次，并在音效历史中检查 `hurt`/`low_life`/`death`，否则退出 1。
- 无头（60 帧上限）：`make field-danger-check` 第 200 Tick 倒地、第 231 Tick 再战进入第 2 场 PASS（初始 120 血，19 条音效事件，断言含 `hurt`/`low_life`/`death`）。
- 窗口（Xvfb 960×540、Compatibility 低档、Dummy 音频）：同检查第 218 / 250 Tick 与扩音效后第 217 / 249 Tick 均 PASS；保存 `danger.png`（57/120 血，受击闪红与低生命暗角同时可见，中央战场与 HUD 保持清晰）与 `down.png`（0/120 血，红边保持、“已倒下 · 点击再战，回到古道入口”、按钮切为“再战”）。
- 回归：`make nightfall-assets`（36 个单元用例 + 三模式暂存重建 + GLB/HUD/音频/着色器四个 CLI）、`field-auto-check`、`field-potion-check`、`field-loop-check`、`field-takeover-check`、`field-check`、`trial-check`、`duo-check`、`sfx-check`、`hud-check` 九组全部 PASS。

## 复现

```sh
make field-danger-check
mkdir -p build/field/danger-frames
xvfb-run -a build/field/nightfall --field "${GODOT_BIN:-godot}" \
  --path "$PWD/build/field/project" --resolution 960x540 --rendering-method gl_compatibility \
  --audio-driver Dummy -- nightfall --quality=low --check-trial --danger-check \
  --trial-frames="$PWD/build/field/danger-frames"
```

## 边界与下一步

- 仅依据 HP 比例做边缘暗角：恰在半血时 `low_life = 0`，低于半血才增长；没有低血提示音、屏幕震动或中央文字，也没有独立的“降低闪光/关闭脉冲”设置与色弱模式；脉冲频率与红色强度需真机外放/弱光/色觉评审。
- 没有改动倒地姿态、提示文案、再战规则或服务端协议；倒地提示与姿态沿用既有实现，仅新增暗角反馈与自动验证。双人、职业、领主与存档模式共享同一套 HUD 逻辑，但未逐模式断言阈值表现。
- 截图来自桌面 Xvfb 软件渲染（Mesa llvmpipe），不等同于真机画面、触控体验或产品声画验收；`fx.hud_vignette` 的移动 GPU 着色器编译与帧耗时仍未实测。
