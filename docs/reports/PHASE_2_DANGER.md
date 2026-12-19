# Phase 2.6 · 危殆与受击反馈

2026-12-17 · 在既有 HUD 全屏暗角上加入由权威生命值驱动的**受伤闪红**与**低生命脉冲暗角**，补充低于半血时的中央“生命垂危”非颜色文字提示（不随脉冲闪烁、倒地隐藏），并加入持久化的“降低闪光”与“屏幕震动”无障碍开关，与[程序化音效](PHASE_2_SFX.md)（含 `low_life`、`death`、`dodge` 与界面提示）共同覆盖关键生存反馈。客户端只消费 Go 快照中的 `HP` / `Field.MaxHP` / `Round`，不新增协议字段或服务端规则；表现仍为候选/内部评审，真机听感与产品声画评审待后续。

![受击闪红、低生命暗角与生命垂危横幅](phase-2/field/danger.png)

## 规则与实现

- [hud_vignette.gdshader](../../production/art/phase2_preview/godot/hud_vignette.gdshader) 保留原暗蓝边缘压暗，新增三个 float uniform：
  - `low_life`：0–1，沿屏幕四边向内衰减的深红边缘；低于满强度时以 `TIME` 约 6.5 rad/s 脉冲，接近 1（倒地）时转为稳定红边避免死亡画面闪烁。
  - `hurt`：0–1，受击时额外叠加的短促红边闪烁，与低生命红边共用边缘场，不遮住中央战场和 HUD。
  - `reduce_flash`：0/1；开启时将低生命 `TIME` 脉冲改为稳定边缘（保留危险提示），并把 `hurt` 闪烁乘 0，去掉瞬闪与脉动而不改中央战场和 HUD。
- [hud.gd](../../production/art/phase2_preview/godot/hud.gd) 保存 `_vignette` ShaderMaterial，新增 `set_danger(low_life, hurt := 0.0, dead := false)` 钳制并写入两个危殆 uniform，并在 `_chrome` 中创建默认隐藏、鼠标穿透的 `_danger_banner`（132×26 暗红底牌 + 居中“生命垂危”）：`low_life > 0.001` 且 `not dead` 时显示，满血/半血以上、倒地与再战复位时隐藏；位于顶部目标面板下方、居中随安全区定位，不依赖着色器脉冲，因此“降低闪光”下仍可见。预览与未进入战斗时保持默认 0。live 模式启动时读取 [feedback_settings.gd](../../production/art/phase2_preview/godot/feedback_settings.gd) 的 `user://feedback.cfg` `[feedback] reduce_flash`（默认 `false`）与 `screen_shake`（默认 `true`）；测试可用 `MINI_LEGEND_FEEDBACK_CONFIG` 指向一次性文件。`reduce_flash` 写入材质 uniform，`screen_shake` 保存为 HUD 属性供 `trial.gd` 触发震动；设置弹窗 `降低闪光：关闭/开启` 与 `屏幕震动：开启/关闭` 两行立即切换并保存，弹窗由 340×288 扩至 340×330（后续加入环境与音乐音量行，现为 340×374）。
- [trial.gd](../../production/art/phase2_preview/godot/trial.gd) 在 `start` 记录 `_camera_base = camera.position`；`receive` 在权威 `HP` 下降时调用 `_shake_camera(0.12)`、在精英砸地（`Warning > 0 → 0` 且 `EnemyHP > 0`）时调用 `_shake_camera(0.24)`；关闭 `ui._screen_shake` 时直接返回。`_update_camera_shake(dt)` 以 1.5/s 衰减、按 `_shake_phase` 生成相机 X/Y 偏移并在归零时恢复 `_camera_base`；`reduce_flash` 不自动关闭震动。
- [combat_bindings.gd](../../production/art/phase2_preview/godot/combat_bindings.gd) 在每次 `display(state)` 时调用 `_update_danger(state, hp_limit)`：
  - `low_life = clamp((0.5 - HP / MaxHP) / 0.5, 0, 1)`：满血与半血以上为 0，低于半血开始提示（与自动战斗半血喝药阈值一致），0 血为 1。
  - 同一 `Round` 内 `HP` 下降时触发 `hurt = 1.0`，用 0.42 s Tween 衰减到 0；连续受击会重启 Tween，回血、切换回合或首次快照时终止闪烁并归零。`_dead = hp <= 0` 与 `set_danger` 同步传给横幅，倒地后 `low_life = 1` 保持到再战复位且横幅隐藏，由倒地提示接管。`reduce_flash` 只抑制着色器中的脉动与闪红，不改权威生命值、衰减逻辑与中央文字。
  - 所有共享试炼入口（单人野外、单精英试战、双人、职业、存档）使用同一 HUD 绑定，因此自动获得危殆反馈；本轮只在单人野外与基础试炼/双人回归验证。
- 着色器源变化已同步到 [effects.json](../../production/art/phase2_preview/effects.json)：`fx.hud_vignette` 由 0 个 uniform / 357 B 更新为 `low_life`、`hurt`、`reduce_flash` 三个 float uniform / 1,103 B（SHA-256 前缀 `14903a5ecb5e`）；整包由 19 uniform / 8,198 B 更新为 22 uniform / 8,944 B，预算仍为单文件 4,096 B、整包 12 shader / 32 uniform / 16,384 B。清单校验与[着色器/VFX 源清单](PHASE_2_EFFECTS.md)文档同步刷新。

## 验证

- 新增 `production/art/phase2_preview/godot/field_danger_check.gd` 与 `trial.gd --danger-check` 分支、Makefile `field-danger-check`：无头在真实 Go 进程 + Godot 客户端中从满血开始：
  1. 满血断言 `low_life = 0`、`hurt = 0`、`reduce_flash` 与当前配置一致（默认 0）；走到猎犬群中央 `(1.0, 0, -0.8)` 后松手原地不攻击；
  2. 每帧断言 `low_life` 与生命比例公式误差 ≤ 0.03、`reduce_flash` 与 `MINI_LEGEND_FEEDBACK_CONFIG` 配置一致，并断言中央横幅可见性等于 `low_life > 0.001 且 HP > 0`（满血隐藏、低于半血且存活显示、倒地隐藏）；每次观察到的掉血帧断言 `hurt > 0.5`；首次低于半血时记录 `danger` 截图；
  3. 0 血时断言提示包含“已倒下”并记录 `down` 截图；等待 30 Tick 后断言 `low_life ≥ 0.97` 且 `hurt ≤ 0.05`（闪烁已衰减）；
  4. 点击“再战”，断言进入第 2 场、回满生命且危殆 uniform 归零、横幅隐藏；要求受伤闪烁、低生命、低生命横幅与倒地均被观察到且只倒地一次，并在音效历史中检查 `hurt`/`low_life`/`death`，否则退出 1。
- 无头（60 帧上限）：`make field-danger-check` 第 200 Tick 倒地、第 231 Tick 再战进入第 2 场 PASS（初始 120 血，19 条音效事件，断言含 `hurt`/`low_life`/`death` 与默认开启时观察到相机偏移）；新增 `make field-flash-check` 以 `[feedback] reduce_flash=true` 配置跑同一流程，第 200 / 231 Tick PASS 并断言 `reduce_flash = 1.0`；新增 `make field-shake-check` 以 `reduce_flash=false`、`screen_shake=false` 配置跑同一流程，断言相机偏移始终为 0。
- 窗口（Xvfb 960×540、Compatibility 低档、Dummy 音频）：默认配置重测第 216 / 248 Tick PASS；保存 `danger.png`（57/120 血，受击闪红、低生命暗角与顶部目标面板下方居中的“生命垂危”横幅同时可见，中央战场与 HUD 保持清晰）与 `down.png`（0/120 血，红边保持、横幅隐藏、“已倒下 · 点击再战，回到古道入口”、按钮切为“再战”）。`field-flash-check` 同条件窗口运行在第 217 / 248 Tick PASS，保存 `danger-reduced.png`（57/120 血，无受击闪红、低生命边缘稳定、“生命垂危”横幅保持，中央战场与 HUD 清晰）。
- `field_settings_check.gd` / `make field-settings-check` 覆盖设置弹窗 `降低闪光`/`屏幕震动` 开关：初始“降低闪光：关闭”/“屏幕震动：开启”与对应状态，键盘空格切换降低闪光核对 uniform 与 `feedback.cfg`，下移到屏幕震动切换关闭/开启核对标签、HUD 属性与 `feedback.cfg` 的 `screen_shake=false/true`，Esc 关闭后保持并重开核对；无头与 Xvfb 960×540 低档均 PASS。
- 回归：`make nightfall-assets`（43 个单元用例 + 三模式暂存重建 + GLB/HUD/音频/着色器四个 CLI）、`field-auto-check`、`field-potion-check`、`field-loop-check`、`field-takeover-check`、`field-check`、`trial-check`、`duo-check`、`sfx-check`、`hud-check` 九组全部 PASS。

## 复现

```sh
make field-danger-check
make field-flash-check
make field-shake-check
mkdir -p build/field/danger-frames
xvfb-run -a build/field/nightfall --field "${GODOT_BIN:-godot}" \
  --path "$PWD/build/field/project" --resolution 960x540 --rendering-method gl_compatibility \
  --audio-driver Dummy -- nightfall --quality=low --check-trial --danger-check \
  --trial-frames="$PWD/build/field/danger-frames"
```

## 边界与下一步

- 仅依据 HP 比例做边缘暗角与中央文字：恰在半血时 `low_life = 0`，低于半血且存活才显示“生命垂危”，倒地由既有“已倒下”提示接管；横幅本身不闪烁且不依赖颜色，但尚无完整色盲调色板、图案/图标替代或色觉分级选项；脉冲频率与红色强度需真机外放/弱光/色觉评审。“降低闪光”持久化到 `user://feedback.cfg` 并即时作用于危殆暗角；“屏幕震动”仅覆盖受伤与砸地两种事件，幅度/衰减（0.12/0.24、1.5/s）为候选默认值，可持久化关闭，但没有设备触觉震动、震动强度调节、降低特效档或逐模式快捷键；脉冲/强度/震动幅度与节奏需真机与人工评审。
- 没有改动倒地姿态、提示文案、再战规则或服务端协议；倒地提示与姿态沿用既有实现，仅新增暗角反馈与自动验证。双人、职业、领主与存档模式共享同一套 HUD 逻辑，但未逐模式断言阈值表现。
- 截图来自桌面 Xvfb 软件渲染（Mesa llvmpipe），不等同于真机画面、触控体验或产品声画验收；`fx.hud_vignette` 的移动 GPU 着色器编译与帧耗时仍未实测。
