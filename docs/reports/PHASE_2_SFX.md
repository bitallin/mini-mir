# Phase 2.6 · 原创程序化音效与音频资产清单

2026-12-17 · Phase 2.6 反馈样板：为灰烬古道试炼接入 14 个原创程序化音效（2026-12-16 首批 11 个，随后补充低生命、倒地与闪避提示），客户端从服务端权威快照的可见变化推导播放事件，并把音源生成参数、时长、字节预算与哈希纳入可校验的音频清单。音源由仓库内 Python 标准库合成，不引入外部采样、音频库或竞品声音；当前仍为**候选/内部评审**状态，产品听感与正式资产签收不在本轮范围。

## 音效清单

[audio.json](../../production/art/phase2_preview/audio.json) 声明 `schema_version: 1`、候选状态、原创合成权利说明、生成器 `production/art/phase2_preview/build_sound.py`、统一格式（22,050 Hz、单声道、16-bit PCM WAV）与 14 个输出；每个输出含稳定 ID `sfx.<clip>`、`clip`、相对路径、`kind: "sfx"`、`duration_ms`、`bytes`、`sha256` 与单文件 32,768 字节预算。

| 输出 ID | 时长 | 字节 / 预算 | SHA-256 前缀 | 合成内容 |
| --- | --- | --- | --- | --- |
| `sfx.swing` | 160 ms | 7,100 / 32,768 | `77d17ca951d6` | 带随机气流的升频扫频 |
| `sfx.dodge` | 220 ms | 9,746 / 32,768 | `a738a65b2b8a` | 短促气流与下行扫频闪避提示 |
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

- 14 条共 5,480 ms、242,282 字节（约 237 KiB），单文件均低于 32 KiB 预算（最长最大为 `death` 680 ms / 30,032 B，余量 2,736 B）；同一输出 ID 的哈希与 `build_sound.py` 重渲染逐字节一致。
- 合成器使用固定时长、按 `clip` 名称固定随机种子的噪声源、包络、软削波与峰值归一化（0.75），不使用第三方音频库或外部采样。`build_sound.py --output <dir>` 可独立重建全部 WAV，默认输出到 `production/art/phase2_preview/godot/`。

## 音频清单校验

- `audio_manifest.py` 仅依赖 Python 标准库：严格读取 JSON（拒绝重复键）、校验 schema/状态/权利/生成器路径/统一格式与输出字段，校验相对路径安全、`clip` 与路径唯一且文件名必须为 `sfx_<clip>.wav`。
- `wav_info` 校验 RIFF/WAVE 容器与 `wave` 可读性，要求单声道 16-bit PCM、有效采样率与帧数，且实际字节数必须等于 `44 + frames × channels × width`；`validate_audio` 再核对采样率/声道/位宽与清单统一格式、字节数、时长、SHA-256 与单文件预算，并确认生成器文件存在。
- 独立 CLI `check-audio.py` 输出每条 `PASS sfx.* clip=... duration bytes sha256`；Makefile 的 `nightfall-assets` 已追加该 CLI 校验。
- `test_audio_manifest.py`（4 例）：有效清单返回 WAV 元数据；仓库内 `audio.json` 通过校验且 `build_sound.render(clip)` 与已跟踪 WAV 逐字节一致；时长/哈希/字节/预算/格式不匹配被拒绝；缺失生成器或输出、非法/重复路径、非 RIFF、负载长度不符、非单声道被拒绝。

## 客户端播放与事件映射

[sfx.gd](../../production/art/phase2_preview/godot/sfx.gd) 是独立的 Godot 表现节点，由 [trial.gd](../../production/art/phase2_preview/godot/trial.gd) 在试炼启动时挂载，并在每次收到快照、更新本地状态之前调用 `on_snapshot(prior, data)`。服务端不新增协议字段；音效完全由相邻快照中已经权威结算的状态变化推导。

- 启动时确保存在 `SFX` 总线并送往 `Master`；14 个音源以 `preload` 导入为 `AudioStreamWAV`，每个音效建立 3 个 `AudioStreamPlayer` 声部（共 42 个），分配到 `SFX` 总线并设置分音效音量（−8.0 至 −1.0 dB）。`play(clip)` 轮换声部、从头重播并截断记录到最多 128 条的历史；未知 `clip` 返回失败而不播放。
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

- `trial.gd` 在正常、野外、双人、职业、存档等共享试炼入口统一创建 `sfx` 节点，因此既有模式也会获得通用反馈；本轮只在单人野外与基础试炼/双人回归中验证，没有为领主技能或职业专属动作设计独立音源。
- 启动时 `sfx.gd._ready()` 在建立 `SFX` 总线后读取并应用持久化设置（默认 80% 音量、未静音）；设置面板修改会立即写入 `AudioServer` 的 `SFX` 总线并保存，见下节。
- 节点退出场景树时先停止全部声部，等待 80 ms 让音频线程处理混音释放，再解除声部音源引用；避免无头/Dummy 音频驱动下退出时打印播放对象和资源残留错误。
- 观察器加入音效断言：`field_auto_check` 要求自动清场过程中记录到 `swing/hit/fire/hurt/warning/slam/dodge/levelup/loot/pickup/clear` 十一类事件；`field_potion_check` 要求受伤时出现 `hurt`、饮药回血时出现 `heal`；`field_loop_check` 要求清场出现 `clear`；`field_danger_check` 要求危殆流程记录到 `hurt`、`low_life`、`death`。独立的 `sfx_check.gd` 验证 14 个导入音源的长度与 `AudioStreamWAV` 类型、`SFX` 总线、42 个声部的总线/音源绑定、轮换与历史上限，以及每个事件规则的正反例（首快照静默、回合切换静默、持续挥砍不重复、击杀打断预警不触发 `slam` 但触发 `hit`、波次重生不算受伤、低生命只在跨半血时触发、持续低血不重复、倒地用 `death` 替代 `hurt`、闪避叠加 `dodge` 而 `miss` 静默、无 `Field` 的基础精英快照同样工作）。

## 音效设置与持久化

2026-12-17 补充：单人试炼左侧“设置”入口启用，可调整 `SFX` 音量或静音，并保存到用户配置；不新增服务端消息，预览模式仍保留占位弹窗。

![音效设置面板](phase-2/field/settings.png)

- 新增 [godot/audio_settings.gd](../../production/art/phase2_preview/godot/audio_settings.gd)：用 `ConfigFile` 读写 `user://audio.cfg` 的 `[audio]` 段（`sfx_volume` 范围 0–1、按 0.05 对齐，`sfx_muted` 布尔；缺失、NaN、Inf 或类型不符时回退默认 0.8 / false）。`apply_to_bus(volume, muted)` 写入 `AudioServer` 的 `SFX` 总线：`set_bus_mute(index, muted or volume <= 0.001)`；`set_bus_volume_db(index, linear_to_db(max(volume, 0.001)))`。`sfx.gd._ready()` 在确保总线存在后应用已保存值；测试可用 `MINI_LEGEND_AUDIO_CONFIG` 环境变量指向独立配置文件（启动器的 `NIGHTFALL_*` 前缀变量会被过滤，因此使用非保留前缀）。
- [godot/hud.gd](../../production/art/phase2_preview/godot/hud.gd) 在共享模态层内新增隐藏的音效面板：`−`、数值标签（`音效 80%` / `已静音`）、`+`、`静音`/`取消静音` 按钮与“音效音量 · 修改后立即保存”说明；所有控件位于 340×160 弹窗内，触摸路由在模态可见且面板展开时接受四个音频/关闭按钮。`close_modal()` 隐藏面板并恢复战斗操作；`_scrim`/`_modal` 使用 `z_index 20/21` 覆盖动态猎犬名牌等世界标签。数值按 5% 对齐、步进 10% 并限制在 0–100%，到边界时对应按钮禁用并变灰；静音状态下仍可调音量，但总线保持静音，取消静音后恢复当前数值。
- [godot/combat_bindings.gd](../../production/art/phase2_preview/godot/combat_bindings.gd) 在 live 试炼启用左侧“设置”快捷入口（此前禁用），点击后 `open_modal("设置")` 刷新音频面板；其它试炼/职业/行囊面板共用同一模态层，未展开时行为不变。
- 观察器 `field_settings_check.gd` 与 `trial.gd --settings-check`、Makefile `field-settings-check`：通过 `MINI_LEGEND_AUDIO_CONFIG` 使用一次性配置文件，从首快照开始验证初始总线为 0.8 且未静音；点“设置”后检查面板控件都在弹窗内；点 `−` 到 70% 并核对总线 dB 与文件值；点静音检查标签、静音总线与持久化；静音下点 `+` 到 80% 仍保持静音；取消静音恢复 80% 与总线 dB；点“返回世界”检查弹窗/面板隐藏、战斗按钮恢复；任何一步消息、总线或保存值不符即退出 1。

## 复现与验证

```sh
.venv/bin/python production/art/phase2_preview/build_sound.py
.venv/bin/python production/art/phase2_preview/check-audio.py production/art/phase2_preview/audio.json
make sfx-check
make nightfall-assets
```

- 2026-12-17 复测：`make nightfall-assets` 通过 36 个单元用例（10 资产清单 + 8 暂存 + 5 HUD 插画 + 4 音频 + 9 着色器/VFX）、三模式 Blender 暂存重建与 GLB/HUD/音频/着色器四个 CLI；`check-audio.py` 输出 14 条 `PASS sfx.*`，最长最大为 `death` 680 ms / 30,032 B，其后 `clear` 650 ms / 28,708 B、`loot` 27,386 B。
- `make field-settings-check` 无头 PASS：`PASS audio settings: gear modal, SFX 80% -> 70%, mute/adjust volume, persistence and close`；Xvfb 960×540 Compatibility 低档同检查 PASS 并保存 `settings.png`（弹窗内 70% 数值、`−`/`+`/`静音`/`返回世界` 清晰，世界标签不再覆盖弹窗），配置样本 `[audio]` 写出 `sfx_volume=0.8`、`sfx_muted=false`（每次运行前由目标清理临时文件）。
- `make sfx-check` 无头通过：`PASS sfx: 14 clips on SFX bus, snapshot event diff and voice rotation`；`build_sound.py` 重生成不改变 14 个已跟踪 WAV。
- 端到端回归（Go 1.27.5 `-race`、Godot 4.7.2 headless 60 帧上限）：`field-auto-check` 第 245 Tick PASS 并记录 33 条音效事件（含精英预警 `slam`/`dodge`）；`field-potion-check` 第 119 Tick PASS（64→114，历史含 `hurt`/`heal`）；`field-loop-check` 第 305 Tick PASS（清场音效已记录）；`field-takeover-check` 第 52 Tick PASS；`field-danger-check` 第 200 Tick 倒地 / 第 231 Tick 再战 PASS（19 条音效事件，含 `hurt`/`low_life`/`death`）；`trial-check`、`field-check`、`duo-check` 与 `hud-check` 九组全部 PASS，无 Godot 退出资源残留错误。

## 边界与下一步

- 目前只有 14 个候选人声提示音，没有背景音乐、环境循环、UI 点击音、领主/职业技能专属音效或语音；低生命、倒地与闪避为单次提示（无循环心跳/呼吸），未做响度统一、混音母带、立体声/空间化、距离衰减或循环无缝处理。
- 音源为 22,050 Hz 单声道 16-bit PCM WAV，未验证 Godot 导出压缩/移动端解码开销、实际扬声器/耳机听感、延迟与同屏并发上限；无头与自动观察器只验证资源导入、播放调用、事件路由与退出清理，不等同于人工听感评审或真机音频验证。
- 音频设置仅覆盖 `SFX` 总线：10% 步进音量 0–100% 与静音，持久化到 `user://audio.cfg`（测试用独立配置路径）；尚无 Music/Ambience/UI 总线与分别音量、滑块/手柄键盘全流程、真机配置读写与多用户隔离验证；预览模式仍为占位弹窗。事件映射只覆盖当前快照可见状态；双人、职业、领主与存档模式沿用通用规则，尚未逐模式校准，也没有字幕/震动等无障碍反馈。音频清单未接入 `asset_staging.py` 与 `assets.json` 的暂存发布流程（WAV 直接随 `capture.sh` 复制并导入），正式资产目录、授权签收与产品验收仍待。
