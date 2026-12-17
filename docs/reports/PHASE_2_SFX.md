# Phase 2.6 · 原创程序化音效与音频资产清单

2026-12-17 · Phase 2.6 反馈样板：为灰烬古道试炼接入 18 个原创程序化音效：15 个战斗提示音与 3 个界面操作音（点击、取消、冷却就绪；2026-12-16 首批 11 个，随后补充低生命、倒地、闪避、权威拒绝与界面操作提示）。客户端从服务端权威快照的可见变化推导战斗播放事件，在本地 HUD 按钮与技能冷却结束时播放界面音，并把音源生成参数、时长、字节预算与哈希纳入可校验的音频清单。音源由仓库内 Python 标准库合成，不引入外部采样、音频库或竞品声音；当前仍为**候选/内部评审**状态，产品听感与正式资产签收不在本轮范围。

## 音效清单

[audio.json](../../production/art/phase2_preview/audio.json) 声明 `schema_version: 1`、候选状态、原创合成权利说明、生成器 `production/art/phase2_preview/build_sound.py`、统一格式（22,050 Hz、单声道、16-bit PCM WAV）与 18 个输出；每个输出含稳定 ID `<kind>.<clip>`、`clip`、相对路径、`kind`（`sfx` 或 `ui`）、`duration_ms`、`bytes`、`sha256` 与单文件 32,768 字节预算。

| 输出 ID | 时长 | 字节 / 预算 | SHA-256 前缀 | 合成内容 |
| --- | --- | --- | --- | --- |
| `sfx.swing` | 160 ms | 7,100 / 32,768 | `77d17ca951d6` | 带随机气流的升频扫频 |
| `sfx.dodge` | 220 ms | 9,746 / 32,768 | `a738a65b2b8a` | 短促气流与下行扫频闪避提示 |
| `sfx.deny` | 180 ms | 7,982 / 32,768 | `3a81e109f254` | 两拍下行低木石拒绝音（权威拒绝/距离不足） |
| `sfx.hit` | 140 ms | 6,218 / 32,768 | `c2a8fc64c906` | 短促噪声、低频鼓体与金属泛音 |
| `sfx.fire` | 420 ms | 18,566 / 32,768 | `e9b09765c001` | 下行扫频、噪声与随机爆裂 |
| `sfx.warning` | 420 ms | 18,566 / 32,768 | `6b7aec08dd30` | 5.5 Hz 脉冲低鸣与二次泛音 |
| `sfx.slam` | 480 ms | 21,212 / 32,768 | `1c2304cfb30b` | 低频下砸扫频与重击噪声 |
| `sfx.hurt` | 180 ms | 7,982 / 32,768 | `c0ba80247883` | 下行音高与受击擦响 |
| `sfx.low_life` | 420 ms | 18,566 / 32,768 | `06ffbbb5ef9b` | 72 Hz 双击下行低鸣（低生命警告） |
| `sfx.death` | 680 ms | 30,032 / 32,768 | `e7dbc494288d` | 110→54 Hz 下坠低音、次低频与闷响 |
| `sfx.heal` | 320 ms | 14,156 / 32,768 | `e73056476b86` | G4–C5–E5 三段钟琴泛音 |
| `sfx.levelup` | 550 ms | 24,298 / 32,768 | `56520d82b165` | G4–B4–D5–G5 上行号角与八度 |
| `sfx.loot` | 620 ms | 27,386 / 32,768 | `c386e7ce36d7` | C5–G5–C6 掉落铃音与高泛音 |
| `sfx.pickup` | 220 ms | 9,746 / 32,768 | `d11d86fb43cd` | G5→A5 两段短提示音 |
| `sfx.clear` | 650 ms | 28,708 / 32,768 | `23f6535ddeb1` | C4–E4–G4–C5 和弦琶音与 C3 低音 |
| `ui.tap` | 60 ms | 2,690 / 32,768 | `6ca588965e0f` | 低量级木骨“嗒”：520 Hz 木体、1,320 Hz 敲击与短噪声 |
| `ui.cancel` | 40 ms | 1,808 / 32,768 | `17ef00511283` | 更短下行骨音：780→420 Hz 滑降与 1,650 Hz 脆响 |
| `ui.ready` | 140 ms | 6,218 / 32,768 | `f642ab844ba9` | G5→D6 两声轻鸣（技能冷却结束） |

- 18 条共 5,900 ms、260,980 字节（约 255 KiB），单文件均低于 32 KiB 预算（最长最大为 `death` 680 ms / 30,032 B，余量 2,736 B）；战斗音效保存为 `sfx_<clip>.wav`，界面音保存为 `ui_<clip>.wav`，同一输出 ID 的哈希与 `build_sound.py` 重渲染逐字节一致。
- 合成器使用固定时长、按 `clip` 名称固定随机种子的噪声源、包络、软削波与峰值归一化（0.75），不使用第三方音频库或外部采样。`build_sound.py --output <dir>` 可独立重建全部 WAV，默认输出到 `production/art/phase2_preview/godot/`；界面操作音以较低的音量层（`-10.0` / `-12.0` / `-11.0 dB`）避免盖过战斗提示。

## 音频清单校验

- `audio_manifest.py` 仅依赖 Python 标准库：严格读取 JSON（拒绝重复键）、校验 schema/状态/权利/生成器路径/统一格式与输出字段，校验相对路径安全、`clip` 与路径唯一、`kind` 仅允许 `sfx`/`ui`、输出 ID 必须为 `<kind>.<clip>` 且文件名必须为 `<kind>_<clip>.wav`。
- `wav_info` 校验 RIFF/WAVE 容器与 `wave` 可读性，要求单声道 16-bit PCM、有效采样率与帧数，且实际字节数必须等于 `44 + frames × channels × width`；`validate_audio` 再核对采样率/声道/位宽与清单统一格式、字节数、时长、SHA-256 与单文件预算，并确认生成器文件存在。
- 独立 CLI `check-audio.py` 输出每条 `PASS sfx.*`/`PASS ui.*` 的 `clip=... duration bytes sha256`；Makefile 的 `nightfall-assets` 已追加该 CLI 校验。
- 当前共 15 条 `sfx.*` 战斗音效与 3 条 `ui.*` 操作音效（`ui.cancel`/`ui.ready`/`ui.tap`）。
- `test_audio_manifest.py`（4 例）：有效清单返回 WAV 元数据；仓库内 `audio.json` 通过校验且按 `(kind, clip)` 重渲染与已跟踪 WAV 逐字节一致；时长/哈希/字节/预算/格式及 `kind`/ID 不匹配被拒绝；缺失生成器或输出、非法/重复路径、非 RIFF、负载长度不符、非单声道被拒绝。

## 客户端播放与事件映射

[sfx.gd](../../production/art/phase2_preview/godot/sfx.gd) 是独立的 Godot 表现节点，由 [trial.gd](../../production/art/phase2_preview/godot/trial.gd) 在试炼启动时挂载，并在每次收到快照、更新本地状态之前调用 `on_snapshot(prior, data)`。服务端不新增协议字段；音效完全由相邻快照中已经权威结算的状态变化推导。

- 启动时确保存在 `SFX` 总线并送往 `Master`；15 个音源以 `preload` 导入为 `AudioStreamWAV`，每个音效建立 3 个 `AudioStreamPlayer` 声部（共 45 个），分配到 `SFX` 总线并设置分音效音量（−8.0 至 −1.0 dB）。`play(clip)` 轮换声部、从头重播并截断记录到最多 128 条的历史；未知 `clip` 返回失败而不播放。
- 首个快照与轮次切换（`Round` 变化）保持静音，避免重试/再战瞬间误触发。同一回合的事件规则：

| 事件 | 触发条件 | 音效 |
| --- | --- | --- |
| 玩家受伤 | `HP` 下降且未倒地 | `hurt` |
| 倒地 | `HP` 从大于 0 变为 0（替代当次 `hurt`） | `death` |
| 低生命警告 | 同一回合 `HP` 从半血以上首次进入 `2*HP <= MaxHP`（`HP > 0`，仅触发一次，不循环） | `low_life` |
| 药剂治疗 | `Field.Healed > 0` | `heal` |
| 地火施放 | `Field.Casts` 增加 | `fire` |
| 升级 | `Field.Level` 增加 | `levelup` |
| 起手普攻 | `Swing` 从 0 变为大于 0（持续挥砍不重复） | `swing` |
| 精英预警 | `Warning` 从 0 变为大于 0 | `warning` |
| 精英砸地 | `Warning` 从大于 0 归 0 且 `EnemyHP > 0`（被击杀打断不算砸地） | `slam` |
| 掉落出现 | `Loot` `false → true` | `loot` |
| 拾取穿戴 | `JustEquipped` `false → true` | `pickup` |
| 清场 | `Cleared` `false → true` | `clear` |
| 命中敌人 | `EnemyHP` 下降，或 `Field.Pack` 两边都存在且存活猎犬总生命下降（波次重生不算受伤） | `hit` |
| 闪避成功 | `Result` 从非 `dodge` 变为 `dodge`（砸地同帧先播 `slam` 再播 `dodge`；`miss` 不额外播放） | `dodge` |
| 权威拒绝 | `Result` 从其它值变为 `denied`（动作被拒绝）或 `far`（距离不足）；相同结果持续不重复 | `deny` |

- 同一 `Result` 变化在 `trial.gd` 中以主角头顶浮字呈现：`dodge → 闪避`、`miss → 未命中`、`denied → 无法执行`（金色）、`far → 距离过远`、`healthy → 无需治疗`；`result_hint(value)` 为静态映射，空值/未知结果不显示。此前 `far`/`healthy` 仅在 `class_fx.gd` 的职业技能更新中显示、`dodge`/`miss` 在 `trial.gd` 显示，现已统一到 `trial.receive` 并在 `sfx_check.gd` 中校验映射覆盖。

- `trial.gd` 在正常、野外、双人、职业、存档等共享试炼入口统一创建 `sfx` 节点，因此既有模式也会获得通用反馈；本轮只在单人野外与基础试炼/双人回归中验证，没有为领主技能或职业专属动作设计独立音源。
- 启动时 `sfx.gd._ready()` 在建立 `SFX` 总线后读取并应用持久化设置（默认 80% 音量、未静音）；设置面板修改会立即写入 `AudioServer` 的 `SFX` 总线并保存，见下节。
- 节点退出场景树时先停止全部声部，等待 80 ms 让音频线程处理混音释放，再解除声部音源引用；避免无头/Dummy 音频驱动下退出时打印播放对象和资源残留错误。
- 观察器加入音效断言：`field_auto_check` 要求自动清场过程中记录到 `swing/hit/fire/hurt/warning/slam/dodge/levelup/loot/pickup/clear` 十一类事件，以及界面音 `tap` 与冷却就绪 `ready`；`field_potion_check` 要求受伤时出现 `hurt`、饮药回血时出现 `heal`；`field_loop_check` 要求清场出现 `clear`；`field_danger_check` 要求危殆流程记录到 `hurt`、`low_life`、`death`。独立的 `sfx_check.gd` 验证 15 个战斗音源与 3 个界面音源的导入长度与 `AudioStreamWAV` 类型、`SFX`/`UI` 总线与声部绑定（45 + 9 个播放器）、轮换与历史上限、`result_hint` 五类结果与空/未知值映射，以及每个事件规则的正反例（首快照静默、回合切换静默、持续挥砍不重复、击杀打断预警不触发 `slam` 但触发 `hit`、波次重生不算受伤、低生命只在跨半血时触发、持续低血不重复、倒地用 `death` 替代 `hurt`、闪避叠加 `dodge` 而 `miss` 静默、权威拒绝 `denied`/`far` 播放 `deny` 且持续相同结果不重复、无 `Field` 的基础精英快照同样工作）。

## 界面音效与 UI 总线

2026-12-17 补充：HUD 本地操作反馈改走独立 `UI` 总线，与战斗快照推导的 `SFX` 音效分开，可分别调音并在同一设置面板中静音；覆盖按钮点击、弹窗关闭、不可用控件的短骨音与当前技能冷却结束的轻提示。

- 新增 [godot/ui_sfx.gd](../../production/art/phase2_preview/godot/ui_sfx.gd)：与 `sfx.gd` 同样在 `_ready()` 确保 `UI` 总线存在并送往 `Master`，读取持久化 UI 音量应用到总线；将 `ui_tap.wav`/`ui_cancel.wav`/`ui_ready.wav` 导入为 `AudioStreamWAV`，每音效 3 个声部（共 9 个播放器），分音效音量 `-10.0` / `-12.0` / `-11.0 dB`。`play(clip)` 轮换声部并截断记录最多 64 条历史；退出时停止声部、等待 80 ms 并解除音源引用。
- [hud.gd](../../production/art/phase2_preview/godot/hud.gd) 为所有 HUD 实例（含预览）创建 `ui_audio` 子节点并加载用户配置；[hud_skin.gd](../../production/art/phase2_preview/godot/hud_skin.gd) 的普通 `button()` 与 HUD 的 `round_button()` 在按下后延迟触发 `tap`（等音量调整生效后按新音量播放），`_close` 除外；`close_modal()` 在弹窗可见时播放一次 `cancel`，覆盖“返回世界”与 `ui_cancel` 关闭路径。触摸命中禁用按钮（如未开放快捷入口、当前不可用技能或 0%/100% 边界的音量键）且未命中任何可用按钮时播放一次 `cancel` 并保持不触发动作；几何命中与禁用判定拆分为 `touch_geometry` / `touch_inside`，失效控件不进入 `_touch_buttons`。世界快照音效仍只由 `sfx.gd` 驱动。
- [combat_bindings.gd](../../production/art/phase2_preview/godot/combat_bindings.gd) 的 `display()` 比较同一回合此前与当前的 `Field.FireCD`：当 `FireCD` 从大于 0 变为 0、且 `Field` 存在、`Respawn == 0`、生命大于 0、未清场且无待拾取掉落时，播放一次 `ready` 轻音；首快照、回合切换与死亡/清场不触发，单一当前技能每帧最多一次，天然合并同次冷却结束。
- 当前操作音仍为本地推断：不可用控件使用通用 `cancel`；服务端权威拒绝改由 `SFX` 总线的 `sfx.deny` 播放（`denied`/`far`），尚无拒绝原因细分、方向/来源提示、其它取消路径骨音或真实听感与移动端延迟验证。

## 音效设置与持久化

2026-12-17 补充：单人试炼左侧“设置”入口启用，可分别调整界面与音效的音量或静音，并切换“降低闪光”与“屏幕震动”无障碍选项，修改即保存到用户配置；界面按钮在本地播放短点击/取消音。不新增服务端消息；预览模式与 live 共用同一真实设置面板，加载用户配置并播放界面音。

![音效设置面板](phase-2/field/settings.png)

- 新增 [godot/audio_settings.gd](../../production/art/phase2_preview/godot/audio_settings.gd)：用 `ConfigFile` 读写 `user://audio.cfg` 的 `[audio]` 段（`sfx_volume`/`ui_volume` 范围 0–1、按 0.05 对齐，`sfx_muted`/`ui_muted` 布尔；缺失、NaN、Inf 或类型不符时回退默认 0.8 / false，旧版仅含 `sfx_*` 的配置自动以默认值补齐 UI 通道）。`apply_to_bus(volume, muted, bus_name := "SFX")` 写入目标总线的 `set_bus_mute(index, muted or volume <= 0.001)` 与 `set_bus_volume_db(index, linear_to_db(max(volume, 0.001)))`；`sfx.gd` 启动时应用 `SFX` 通道，`ui_sfx.gd` 启动时应用 `UI` 通道；`feedback_settings.gd` 独立读写 `user://feedback.cfg` 的 `[feedback] reduce_flash` 与 `screen_shake`。测试可用 `MINI_LEGEND_AUDIO_CONFIG` / `MINI_LEGEND_FEEDBACK_CONFIG` 环境变量指向一次性配置文件（启动器的 `NIGHTFALL_*` 前缀变量会被过滤，因此使用非保留前缀）。
- [godot/hud.gd](../../production/art/phase2_preview/godot/hud.gd) 在共享模态层内新增隐藏的设置面板：340×288 弹窗中两行分别控制音效（`音效 80%` / `已静音`）与界面（`界面 80%` / `已静音`），每行有 `−`、`+`、`静音`/`取消静音` 按钮，第三、四行为 `降低闪光：关闭/开启` 与 `屏幕震动：开启/关闭` 切换按钮，下方说明“音量与无障碍选项 · 修改后立即保存”；底部并排为 `恢复默认` 与 `返回世界` 按钮（各 142×36）。`恢复默认` 调用 `_reset_defaults`，将音效/界面音量恢复为默认 80%、取消静音、降低闪光关闭、屏幕震动开启，同时保存 `audio.cfg` 与 `feedback.cfg`、应用到两条总线与着色器 uniform、刷新标签并取消进行中的音量长按计时；所有控件与底部两个按钮均在弹窗内，触摸路由在模态可见且面板展开时接受六个音频按钮、降低闪光、屏幕震动、恢复默认与关闭按钮。设置面板展开时 `show_modal` 将焦点交给首个控件 `_audio_minus`；`_configure_modal_focus` 为 10 个焦点控件配置左右行内循环、上下列对齐（音效/界面两行 → `降低闪光` → `屏幕震动` → `恢复默认` → `返回世界`，`屏幕震动` 上返 `降低闪光`，底行左右在恢复默认与返回世界间移动）及 Tab `focus_next`/`focus_previous` 环；非设置弹窗仅保留 `_close` 自环焦点。`close_modal()` 隐藏面板并恢复战斗操作；`_scrim`/`_modal` 使用 `z_index 20/21` 覆盖动态猎犬名牌等世界标签。数值按 5% 对齐、步进 10% 并限制在 0–100%，到边界时对应按钮禁用并变灰；静音状态下仍可调音量，但对应总线保持静音，取消静音后恢复当前数值。四个音量 `−`/`+` 按钮支持按住连续步进：`button_down` 启动 0.45 s 单次 Timer，超时后每次步进并改为每 0.12 s 重复，命中 0%/100% 边界、按钮禁用、关闭/重置弹窗或 `button_up` 时停止；长按释放时抑制 `pressed` 的额外一步，普通轻点仍只在释放时步进一次。设置面板对所有 HUD 实例可用：预览模式（`live=false`）也会加载音频/反馈配置、创建 `ui_audio` 播放界面音，并打开真实设置面板而非占位弹窗；`hud.gd` 的 `check_preview`（`make hud-check` 九组）覆盖预览点击“设置”打开面板、标题/内容区/居中位置、`_audio_minus` 初始焦点，以及关闭后焦点回到设置入口。
- [godot/combat_bindings.gd](../../production/art/phase2_preview/godot/combat_bindings.gd) 在 live 试炼启用左侧“设置”快捷入口（此前禁用），点击后 `open_modal("设置")` 刷新设置面板；其它试炼/职业/行囊面板共用同一模态层，未展开时行为不变。降低闪光对危殆暗角的作用见[危殆与受击反馈](PHASE_2_DANGER.md)。
- 观察器 `field_settings_check.gd` 与 `trial.gd --settings-check`、Makefile `field-settings-check`：通过 `MINI_LEGEND_AUDIO_CONFIG` / `MINI_LEGEND_FEEDBACK_CONFIG` 使用一次性配置文件，从首快照开始验证 `SFX`/`UI` 总线均为 0.8 且未静音、`ui_audio` 已创建、`reduce_flash` uniform 为 0；先触摸实时试炼中禁用的“商城”快捷入口，断言只记录 `cancel`、不打开弹窗并清空历史；点“设置”后检查两行、第三/四行与底部 `恢复默认`/`返回世界` 控件均在弹窗内、焦点在 `_audio_minus`、打开设置记录了 `tap`；音效 `−` 到 70% 只改音效、静音/静音下 `+`/取消静音均核对总线 dB 与文件四项值；界面 `−` 到 70% 只改界面、静音/静音下 `+`/取消静音同理并核对至少 8 次 `tap`；触摸切换“降低闪光”开/关核对标签、着色器 uniform 与 `feedback.cfg` 值；随后以 `InputEventKey` 模拟方向键验证焦点链（右到音效 `+`、下到界面 `+`、下到降低闪光、空格切换并核对、再空格关闭、下到屏幕震动、空格关闭/开启并核对 HUD 属性与 `feedback.cfg`、上回降低闪光、上回界面 `+`、左到界面 `−`、左环绕到界面静音），随后验证 `ui_mute` 向下到 `降低闪光`、再到 `屏幕震动`、`恢复默认`、向右到 `返回世界` 的焦点路径，按 Esc（`ui_cancel`）关闭并核对两条总线、`reduce_flash`/`screen_shake` 保持、历史含 `cancel`、焦点回到“设置”入口，再触摸入口重开核对数值保留；将音效改为 70% 且静音、界面改为 70%、降低闪光开启、屏幕震动关闭并核对总线/两份配置后，触摸 `恢复默认` 断言标签、两条总线、uniform 与 `audio.cfg`/`feedback.cfg` 全部回到默认，再触摸“返回世界”关闭、战斗按钮恢复；任何一步消息、总线、uniform、焦点或保存值不符即退出 1。

## 复现与验证

```sh
.venv/bin/python production/art/phase2_preview/build_sound.py
.venv/bin/python production/art/phase2_preview/check-audio.py production/art/phase2_preview/audio.json
make sfx-check
make field-settings-check
make nightfall-assets
```

- 2026-12-17 复测：预览资产单元测试 40 例通过（10 资产清单 + 8 暂存 + 4 运行时暂存 + 5 HUD 插画 + 4 音频 + 9 着色器/VFX）；`check-audio.py` 输出 18 条 `PASS`（15 条 `sfx.*` + 3 条 `ui.*`），最长最大为 `death` 680 ms / 30,032 B，其后 `clear` 650 ms / 28,708 B、`loot` 27,386 B；`sfx.deny` 180 ms / 7,982 B，界面音 `ui.tap` 60 ms / 2,690 B、`ui.cancel` 40 ms / 1,808 B、`ui.ready` 140 ms / 6,218 B。
- `make field-settings-check` 无头 PASS：`PASS audio settings: gear modal, SFX/UI 80% -> 70%, reduced flash, persistence and close`（含触摸禁用“商城”快捷入口只记录 `cancel` 且不打开弹窗）；Xvfb 960×540 Compatibility 低档同检查 PASS 并保存 `settings.png`（两行控件、`降低闪光：关闭`与底部并排的 `恢复默认`/`返回世界` 均在 340×288 弹窗内，显示 `音效 80%`、`界面 70%`、`降低闪光：关闭`与`屏幕震动：开启`，世界标签不覆盖弹窗），配置样本 `[audio]` 写出 `sfx_volume=0.8`、`sfx_muted=false`、`ui_volume=0.8`、`ui_muted=false`、`[feedback] reduce_flash=false`、`screen_shake=true`（每次运行前由目标清理临时文件）。
- `make sfx-check` 无头通过：`PASS sfx: 15 clips on SFX bus, 3 UI clips on UI bus, snapshot event diff and voice rotation`；`build_sound.py` 重生成保持现有 17 个 WAV 字节不变并新增 `sfx_deny.wav`；`stage_project.py` 校验输出 `PASS project files=84 bytes=4391241 validated=34 pruned=0`。
- 端到端回归（Go 1.27.5 `-race`、Godot 4.7.2 headless 60 帧上限）：`field-auto-check` 第 245 Tick PASS 并记录 33 条音效事件（含精英预警 `slam`/`dodge`），同时断言界面历史含 `tap` 与冷却就绪 `ready`；`field-potion-check` 第 119 Tick PASS（64→114，历史含 `hurt`/`heal`）；`field-loop-check` 第 305 Tick PASS（清场音效已记录）；`field-takeover-check` 第 52 Tick PASS；`field-danger-check` 第 200 Tick 倒地 / 第 231 Tick 再战 PASS（19 条音效事件，含 `hurt`/`low_life`/`death`）；`trial-check`、`field-check`、`duo-check` 与 `hud-check` 九组全部 PASS，无 Godot 退出资源残留错误。

## 边界与下一步

- 目前共 18 个候选提示音（15 个战斗 + 3 个界面），仍没有背景音乐、环境循环、领主/职业技能专属音效或语音；界面音覆盖按下 `tap`、关闭设置弹窗 `cancel`、触摸本地禁用控件的 `cancel` 与当前技能冷却结束的 `ready`，战斗音 `sfx.deny` 覆盖 `Result` 进入 `denied`/`far` 的权威拒绝与距离不足，但尚无拒绝原因细分、方向/来源提示、键盘/手柄激活音或其它取消路径的骨音；低生命、倒地与闪避为单次提示（无循环心跳/呼吸），未做响度统一、混音母带、立体声/空间化、距离衰减或循环无缝处理。
- 音源为 22,050 Hz 单声道 16-bit PCM WAV，未验证 Godot 导出压缩/移动端解码开销、实际扬声器/耳机听感、延迟与同屏并发上限；无头与自动观察器只验证资源导入、播放调用、事件路由与退出清理，不等同于人工听感评审或真机音频验证。
- 音频设置覆盖 `UI` 与 `SFX` 两条总线：各 10% 步进音量 0–100% 与静音，持久化到 `user://audio.cfg`；“降低闪光”开关独立持久化到 `user://feedback.cfg` 并即时作用于 HUD 危殆暗角（测试用独立配置路径）。设置弹窗具备方向键网格/行内循环、确认键与取消键、Tab 焦点环（`field_settings_check` 以模拟 `InputEventKey` 验证），但尚无音量滑块、全 HUD 手柄焦点链、实体手柄映射、真机配置读写与多用户隔离验证；音量按住连续步进通过 `field_settings_check` 的触摸按住 0.9 s 验证（释放不额外步进、总线/保存值同步、Timer 停止与恢复 80%），未单独模拟实体手柄/键盘长按或双指同时按住两个音量按钮；预览已启用同一真实面板并由 `hud-check` 验证打开/焦点/关闭，但未在预览中验证修改保存与逐模式入口。事件映射只覆盖当前快照可见状态；双人、职业、领主与存档模式沿用通用规则，尚未逐模式校准，也没有字幕或完整色弱模式等无障碍反馈。运行时 WAV 与其他 `godot/` 文件及 `waygate.glb` 已由 `stage_project.py` 在 `capture.sh` 中统一校验音频/着色器/贴图/GLB 清单并经 `staged_artifacts` 暂存发布；`assets.json` 仍只登记 GLB 组件，未包含音频条目。正式资产目录、授权签收与产品验收仍待。
