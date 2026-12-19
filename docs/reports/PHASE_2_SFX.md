# Phase 2.6 · 原创程序化音效与音频资产清单

2026-12-18 · Phase 2.6 反馈样板：为灰烬古道试炼接入 31 个原创程序化音频输出：20 个战斗与技能提示音（含三职业技能与领主预警）、6 个脚步地面音（草地/石面/木板各 2 个变体）、3 个界面操作音、1 个 4 秒环境循环声与 1 个 8 秒音乐循环声（2026-12-16 首批 11 个，随后补充低生命、倒地、闪避、权威拒绝、界面操作提示，2026-12-18 补充环境循环、音乐循环、脚步地面音与职业技能/领主预警音）。客户端从服务端权威快照的可见变化推导战斗、职业技能与领主预警播放事件，双人模式按偏移音量播放队友施法，在本地 HUD 按钮与技能冷却结束时播放界面音，按角色显示位移与脚下地表循环触发脚步音，并在试炼中循环播放带战斗避让的环境底噪与会避让关键提示的音乐底噪，把音源生成参数、时长、字节预算与哈希纳入可校验的音频清单。音源由仓库内 Python 标准库合成，不引入外部采样、音频库或竞品声音；当前仍为**候选/内部评审**状态，产品听感与正式资产签收不在本轮范围。

## 音效清单

[audio.json](../../production/art/phase2_preview/audio.json) 声明 `schema_version: 1`、候选状态、原创合成权利说明、生成器 `production/art/phase2_preview/build_sound.py`、统一格式（22,050 Hz、单声道、16-bit PCM WAV）与 31 个输出；每个输出含稳定 ID `<kind>.<clip>`、`clip`、相对路径、`kind`（`sfx`、`ui`、`ambience` 或 `music`）、`duration_ms`、`bytes`、`sha256` 与字节预算（提示音单文件 32,768 B，脚步单文件 16,384 B，环境循环 196,608 B，音乐循环 393,216 B）；循环输出另声明 `loop: true`。

| 输出 ID | 时长 | 字节 / 预算 | SHA-256 前缀 | 合成内容 |
| --- | --- | --- | --- | --- |
| `ambience.gate` | 4,000 ms | 176,444 / 196,608 | `6055f1095214` | 循环风声底噪（圆形低通噪声与整周期阵风）+ 回卷的零星余烬噼啪 |
| `music.nightfall` | 8,000 ms | 352,844 / 393,216 | `1d4c13134746` | 循环 D 小调低音铺底 + 4 s 重复低铃与框鼓脉冲 |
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
| `sfx.skill_warrior` | 580 ms | 25,622 / 32,768 | `b2f8ccdc5b57` | 焰轮斩：174/261/523 Hz 黄铜环震、320→460 Hz 横扫气流与余烬噼啪 |
| `sfx.skill_mage` | 550 ms | 24,298 / 32,768 | `1137753b1762` | 霜星：B5–E6–G6–B6 晶体簇、冻结脆响与碎冰 |
| `sfx.skill_taoist` | 620 ms | 27,386 / 32,768 | `a9c48f3b799f` | 回春阵：G4–D5–G5–B5 上行钟音、196 Hz 暖底与呼气 |
| `sfx.boss_meteor` | 500 ms | 22,094 / 32,768 | `b1438de81759` | 领主陨火预警：880→360 Hz 下坠鸣啸、54 Hz 低频与 7 Hz 脉冲 |
| `sfx.boss_ring` | 520 ms | 22,976 / 32,768 | `121df27053cd` | 领主火环预警：两次 64 Hz 扩散低拍、上行内环音与气噪 |
| `sfx.step_grass_1` | 130 ms | 5,776 / 16,384 | `cac8767cf9ce` | 草地脚步变体 1：三采样平滑噪声刷擦、74 Hz 低体与短枝脆响 |
| `sfx.step_grass_2` | 130 ms | 5,776 / 16,384 | `5712412821cf` | 草地脚步变体 2：64 Hz 低体与不同随机噪声纹理 |
| `sfx.step_stone_1` | 110 ms | 4,894 / 16,384 | `8721b0b8b4c1` | 石面脚步变体 1：96 Hz 跟落地体、902 Hz 脆响与砂砾擦响 |
| `sfx.step_stone_2` | 110 ms | 4,894 / 16,384 | `cfaea4fa4303` | 石面脚步变体 2：112 Hz 跟落地体、1,053 Hz 脆响与砂砾擦响 |
| `sfx.step_wood_1` | 140 ms | 6,218 / 16,384 | `f62d75cc1a30` | 木板脚步变体 1：184 Hz 空腔敲击、482 Hz 泛音与木纹瞬态 |
| `sfx.step_wood_2` | 140 ms | 6,218 / 16,384 | `8b79a02d6c30` | 木板脚步变体 2：208 Hz 空腔敲击与不同泛音/木纹瞬态 |
| `ui.tap` | 60 ms | 2,690 / 32,768 | `6ca588965e0f` | 低量级木骨“嗒”：520 Hz 木体、1,320 Hz 敲击与短噪声 |
| `ui.cancel` | 40 ms | 1,808 / 32,768 | `17ef00511283` | 更短下行骨音：780→420 Hz 滑降与 1,650 Hz 脆响 |
| `ui.ready` | 140 ms | 6,218 / 32,768 | `f642ab844ba9` | G5→D6 两声轻鸣（技能冷却结束） |

- 共 31 条、21,430 ms、946,420 字节（约 924 KiB）：20 个战斗/技能/领主提示音共 8,430 ms、372,640 字节，单文件均低于 32 KiB 预算（最长最大为 `death` 680 ms / 30,032 B，余量 2,736 B）；6 条脚步音共 760 ms、33,776 字节，单条 4,894–6,218 字节，均低于 16 KiB 预算；3 条界面音共 240 ms、10,716 字节；`ambience.gate` 为 4,000 ms / 176,444 B（预算 196,608 B，余量 20,164 B）；`music.nightfall` 为 8,000 ms / 352,844 B（预算 393,216 B，余量 40,372 B）。战斗与脚步音效保存为 `sfx_<clip>.wav`，界面音保存为 `ui_<clip>.wav`，环境循环保存为 `ambience_gate.wav`，音乐循环保存为 `music_nightfall.wav`，同一输出 ID 的哈希与 `build_sound.py` 重渲染逐字节一致。
- 提示音合成器使用固定时长、按 `clip` 名称固定随机种子的噪声源、包络、软削波与峰值归一化（0.75）；脚步音按草地、石面、木板三类表面各用独立合成器与两种固定音高/软度参数，同一随机种子保证两个变体字节不同且可重现；职业技能与领主预警音使用独立合成器（焰轮斩黄铜环震与横扫气流、霜星高音晶体簇与冻结脆响、回春阵上行钟音与暖底、陨火下坠鸣啸与低频脉冲、火环双低拍与上行内环音）；环境循环用环形移动平均噪声、在 4 s 内完成整数周期的阵风 LFO 以及按长度取模写入的余烬脉冲生成，峰值归一化 0.6（接缝相邻差 317，低于片段内 RMS 相邻差 618 与最大相邻差 12,837）；音乐循环用 8 s 内完成整数周期的 D 小调低音分音与慢速摆动 LFO 叠回卷写入的低铃/框鼓衰减尾，峰值归一化 0.6（接缝相邻差 147，低于片段内 RMS 相邻差 240 与最大相邻差 1,264）。不使用第三方音频库或外部采样。`build_sound.py --output <dir>` 可独立重建全部 WAV，默认输出到 `production/art/phase2_preview/godot/`；脚步以 `-17.0`（草地）/ `-15.0`（石面）/ `-14.0 dB`（木板）播放，职业技能与领主预警音以 -2.0 dB 播放（`warning` 为 -3.0 dB、`slam` 为 -1.0 dB），界面操作音以较低的音量层（`-10.0` / `-12.0` / `-11.0 dB`）避免盖过战斗提示，环境循环以 `-14.0 dB` 基础音量播放并在战斗时再压低 6 dB，音乐循环以 `-16.0 dB` 基础音量播放并在关键提示音上短暂压低 4 dB。

## 音频清单校验

- `audio_manifest.py` 仅依赖 Python 标准库：严格读取 JSON（拒绝重复键）、校验 schema/状态/权利/生成器路径/统一格式与输出字段，校验相对路径安全、`clip` 与路径唯一、`kind` 仅允许 `sfx`/`ui`/`ambience`/`music`、输出 ID 必须为 `<kind>.<clip>` 且文件名必须为 `<kind>_<clip>.wav`。输出可声明布尔 `loop`：仅 `ambience`/`music` 类型允许且必须为 `true`，提示音声明 `loop: true` 或循环类型缺失/非布尔 `loop` 均被拒绝，结果元数据带回 `loop` 标志。
- `wav_info` 校验 RIFF/WAVE 容器与 `wave` 可读性，要求单声道 16-bit PCM、有效采样率与帧数，且实际字节数必须等于 `44 + frames × channels × width`；`validate_audio` 再核对采样率/声道/位宽与清单统一格式、字节数、时长、SHA-256 与单文件预算，并确认生成器文件存在。
- 独立 CLI `check-audio.py` 输出每条 `PASS sfx.*`/`PASS ui.*`/`PASS ambience.*`/`PASS music.*` 的 `clip=... duration bytes sha256`（循环输出附 `loop=true`）；Makefile 的 `nightfall-assets` 已追加该 CLI 校验。
- 当前共 26 条 `sfx.*` 音效（15 条原战斗提示音 + 3 条职业技能音 + 2 条领主预警音 + 6 条脚步地面音）、3 条 `ui.*` 操作音效（`ui.cancel`/`ui.ready`/`ui.tap`）、1 条 `ambience.*` 环境循环（`ambience.gate`）与 1 条 `music.*` 音乐循环（`music.nightfall`）。
- `test_audio_manifest.py`（7 例）：有效清单返回 WAV 元数据；仓库内 `audio.json` 通过校验且按 `(kind, clip)` 重渲染与已跟踪 WAV 逐字节一致（含 `loop` 标志）；新增脚步校验确认草地/石面/木板各含 2 个不同变体、时长 100–150 ms、单条 ≤16 KiB 且无削波；时长/哈希/字节/预算/格式及 `kind`/ID 不匹配被拒绝；缺失生成器或输出、非法/重复路径、非 RIFF、负载长度不符、非单声道被拒绝；`ambience`/`music` 的 `loop` 声明规则与非法/缺失/非循环类型被拒绝；重渲染 `ambience.gate` 88,200 帧与 `music.nightfall` 176,400 帧均循环接缝小于片段内最大相邻差、无削波。

## 客户端播放与事件映射

[sfx.gd](../../production/art/phase2_preview/godot/sfx.gd) 是独立的 Godot 表现节点，由 [trial.gd](../../production/art/phase2_preview/godot/trial.gd) 在试炼启动时挂载，并在每次收到快照、更新本地状态之前调用 `on_snapshot(prior, data)`。服务端不新增协议字段；音效完全由相邻快照中已经权威结算的状态变化推导。

- 启动时确保存在 `SFX` 总线并送往 `Master`；20 个音源以 `preload` 导入为 `AudioStreamWAV`，每个音效建立 3 个 `AudioStreamPlayer` 声部（共 60 个），分配到 `SFX` 总线并设置分音效音量（−8.0 至 −1.0 dB）。`play(clip, offset_db := 0.0)` 轮换声部、按基础音量加偏移设置播放器并从 0 重播、截断记录到最多 128 条的历史；未知 `clip` 返回失败而不播放。`sfx.gd` 另声明 9 类 `KEY_CUES`（`warning`/`slam`/`death`/`loot`/`clear`/`levelup`/`pickup`/`boss_meteor`/`boss_ring`）与 `key_cue(clip)` 信号，在 `play()` 播放这些关键提示时发出，供音乐节点做短暂避让。`SKILL_CLIPS` 将 `Field.Job.ID`（`warrior`/`mage`/`taoist`）映射到 `skill_warrior`/`skill_mage`/`skill_taoist`，无 `Job` 时保持 `fire`；同一快照 `Mate.Field.Casts` 增加时以同一映射播放队友施法并施加 `-4.0 dB` 偏移；`_warning_clip(data)` 在 `Foe.Boss` 为真且 `Foe.Skill` 为 `meteor`/`ring` 时选择 `boss_meteor`/`boss_ring`，其余仍为 `warning`。
- 首个快照与轮次切换（`Round` 变化）保持静音，避免重试/再战瞬间误触发。同一回合的事件规则：

| 事件 | 触发条件 | 音效 |
| --- | --- | --- |
| 玩家受伤 | `HP` 下降且未倒地 | `hurt` |
| 倒地 | `HP` 从大于 0 变为 0（替代当次 `hurt`） | `death` |
| 低生命警告 | 同一回合 `HP` 从半血以上首次进入 `2*HP <= MaxHP`（`HP > 0`，仅触发一次，不循环） | `low_life` |
| 药剂治疗 | `Field.Healed > 0` | `heal` |
| 地火施放 | `Field.Casts` 增加且无职业技能映射（`Field.Job` 为空） | `fire` |
| 职业技能施放 | 同回合 `Field.Casts` 增加且 `Field.Job.ID` 为 `warrior`/`mage`/`taoist` | `skill_warrior` / `skill_mage` / `skill_taoist`（替代 `fire`；道士施放同帧不重复播放 `heal`） |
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
| 队友施法 | 同回合 `Mate.Field.Casts` 增加，按 `Mate.Field.Job.ID` 选技能，无 `Job` 为 `fire` | 对应技能或 `fire`，播放音量 -4.0 dB 偏移 |
| 领主预警 | `Warning` 从 0 变为大于 0；`Foe.Boss` 为真且 `Foe.Skill` 为 `meteor`/`ring` | `boss_meteor` / `boss_ring`（其余含领主砸地与非领主为 `warning`） |

- 职业施放仅在 `Casts` 增加时播放；道士施放若同时带来自身 `Field.Healed > 0`，只播 `skill_taoist` 不叠加 `heal`；药剂治疗不增加 `Casts`，仍播 `heal`。队友施法通过 `Mate.Field.Casts` 差分触发，不重复触发自己的 `heal` 逻辑。
- 同一 `Result` 变化在 `trial.gd` 中以主角头顶浮字呈现：`dodge → 闪避`、`miss → 未命中`、`denied → 无法执行`（金色）、`far → 距离过远`、`healthy → 无需治疗`；`result_hint(value)` 为静态映射，空值/未知结果不显示。此前 `far`/`healthy` 仅在 `class_fx.gd` 的职业技能更新中显示、`dodge`/`miss` 在 `trial.gd` 显示，现已统一到 `trial.receive` 并在 `sfx_check.gd` 中校验映射覆盖。

- `trial.gd` 在正常、野外、双人、职业、存档等共享试炼入口统一创建 `sfx` 节点，因此既有模式也会获得通用反馈；本轮只在单人野外与基础试炼/双人回归中验证，没有为领主技能或职业专属动作设计独立音源。
- 启动时 `sfx.gd._ready()` 在建立 `SFX` 总线后读取并应用持久化设置（默认 80% 音量、未静音）；设置面板修改会立即写入 `AudioServer` 的 `SFX` 总线并保存，见下节。
- 节点退出场景树时先停止全部声部，等待 80 ms 让音频线程处理混音释放，再解除声部音源引用；避免无头/Dummy 音频驱动下退出时打印播放对象和资源残留错误。
- 观察器加入音效断言：`field_auto_check` 要求自动清场过程中记录到 `swing/hit/fire/hurt/warning/slam/dodge/levelup/loot/pickup/clear` 十一类事件，以及界面音 `tap` 与冷却就绪 `ready`；`field_potion_check` 要求受伤时出现 `hurt`、饮药回血时出现 `heal`；`field_loop_check` 要求清场出现 `clear`；`field_danger_check` 要求危殆流程记录到 `hurt`、`low_life`、`death`。独立的 `sfx_check.gd` 验证 20 个战斗/技能/领主音源、6 个脚步音源与 3 个界面音源的导入长度与 `AudioStreamWAV` 类型、`SFX`/`UI` 总线与声部绑定（60 + 12 + 9 个播放器）、轮换与历史上限、`result_hint` 五类结果与空/未知值映射，以及每个事件规则的正反例（首快照静默、回合切换静默、持续挥砍不重复、击杀打断预警不触发 `slam` 但触发 `hit`、波次重生不算受伤、低生命只在跨半血时触发、持续低血不重复、倒地用 `death` 替代 `hurt`、闪避叠加 `dodge` 而 `miss` 静默、权威拒绝 `denied`/`far` 播放 `deny` 且持续相同结果不重复、无 `Field` 的基础精英快照同样工作）；新增职业技能（三职业与无 `Job` 回退 `fire`、道士施放抑制重复 `heal`、药剂仍播 `heal`）、队友施法（`skill_mage`/`fire` 与 -4.0 dB 音量偏移）、领主陨火/火环预警及砸地/非领主保持 `warning` 的正反例，并校验 `boss_meteor` 触发音乐避让；`class_check.gd` 在选职/领主流程中额外断言双方均收到 `skill_warrior`/`skill_taoist`/`skill_mage` 与 `boss_meteor`/`boss_ring`。

## 脚步与地面音频反馈

2026-12-18 补充：试炼按角色显示位移与脚下地表触发循环脚步音，落在 `SFX` 总线并受音效音量/静音控制；石面与草地由场景道路公式判定，木板变体已入清单但当前开放道路没有可行走木板区域。

- 新增 [godot/footsteps.gd](../../production/art/phase2_preview/godot/footsteps.gd)：6 个脚步 WAV 预加载为 `AudioStreamWAV`，每变体 2 个声部（共 12 个 `AudioStreamPlayer`）绑定 `SFX` 总线，分表面音量 `-17.0`（草地）/ `-15.0`（石面）/ `-14.0 dB`（木板）；`play(clip, offset_db := 0.0)` 轮换声部、写入临时偏移音量并截断记录最多 64 条历史，`reset()` 清空演员相位与变体轮换，`_exit_tree()` 停止声部、等待 80 ms 后解除音源引用。
- `track(actor, position, alive, offset_db := 0.0)` 只读取角色显示位置（XZ 平面距离），每累计 `0.58 m` 步幅触发一步（与 `trial_motion.gd` 的步态 `stride += move.length() * 5.4` 半周期匹配，4 m/s 时约 6.9 步/秒），同表面两个变体交替；单帧位移大于 1.5 m 视为传送只重置相位不发声；单帧位移不超过 0.5 mm 或 `alive == false` 时清零相位，停步、倒地与复活不补发脚步；`surface_at(position)` 按 `scene_parts.path_center(x) = 0.2 + 0.22x + 0.66 sin(0.34x)` 计算路面中线，距中线不超过 1.25 m 为 `stone`，否则为 `grass`（对齐 `scene_parts.landscape` 的石板走廊宽度）；木板变体保留在 `SURFACES` 供营地等木结构使用。
- `trial.gd` 在共享试炼中创建 `footsteps` 节点，在每帧 `motion.pose()` 之后追踪本地主角的 `motion.hero.position`；双人模式在 `duo.partner` 可见时以 `-4.0 dB` 偏移追踪队友显示位置，队友倒地静音；轮次切换或领主切换重设角色位置时调用 `reset()` 清空演员相位与变体轮换。脚步只依赖视觉插值位置，不读取额外协议字段；正常移动、停步、倒地/复活与传送重置都由此覆盖（未改服务端逻辑）。
- 观察器 `sfx_check.gd` 新增 `_check_footsteps()`：验证 6 条导入与 2 声部/总线绑定、3 个表面各 2 变体、路面/草地采样位置映射、12 次 0.1 m 步进沿石面产生 `step_stone_1/2` 交替、静止 30 帧不发声、草地走产生 `step_grass_1/2` 交替、倒地 0.7 m 静止无声且复活后从当前位置重新计步、5 m 传送静默并重新计步、队友 `-4.0 dB` 偏移音量与 64 条历史上限；无头 PASS 文案更新为 `PASS sfx: 20 clips on SFX bus, 6 footstep clips on SFX bus, 3 UI clips on UI bus, 1 ambience loop on Ambience bus, 1 music loop on Music bus, snapshot event diff and voice rotation`。
- 新增端到端观察器 [field_footstep_check.gd](../../production/art/phase2_preview/godot/field_footstep_check.gd) 与 `make field-footstep-check`（`--footstep-check`）：在真实野外试炼中先持摇杆沿石板路走到 `(1.5, 0.85)`，断言至少 2 次石面脚步且 0 次草地脚步；松开 8 Tick 后记录计数并静止 20 Tick，断言无新脚步且显示位置收敛到权威位置 0.08 m 内；再走到草地 `(1.5, -2.6)`，断言至少 2 次石面与 2 次草地脚步、各表面变体交替且全部为清单中已知 clip。

## 界面音效与 UI 总线

2026-12-17 补充：HUD 本地操作反馈改走独立 `UI` 总线，与战斗快照推导的 `SFX` 音效分开，可分别调音并在同一设置面板中静音；覆盖按钮点击、弹窗关闭、不可用控件的短骨音与当前技能冷却结束的轻提示。

- 新增 [godot/ui_sfx.gd](../../production/art/phase2_preview/godot/ui_sfx.gd)：与 `sfx.gd` 同样在 `_ready()` 确保 `UI` 总线存在并送往 `Master`，读取持久化 UI 音量应用到总线；将 `ui_tap.wav`/`ui_cancel.wav`/`ui_ready.wav` 导入为 `AudioStreamWAV`，每音效 3 个声部（共 9 个播放器），分音效音量 `-10.0` / `-12.0` / `-11.0 dB`。`play(clip)` 轮换声部并截断记录最多 64 条历史；退出时停止声部、等待 80 ms 并解除音源引用。
- [hud.gd](../../production/art/phase2_preview/godot/hud.gd) 为所有 HUD 实例（含预览）创建 `ui_audio` 子节点并加载用户配置；[hud_skin.gd](../../production/art/phase2_preview/godot/hud_skin.gd) 的普通 `button()` 与 HUD 的 `round_button()` 在按下后延迟触发 `tap`（等音量调整生效后按新音量播放），`_close` 除外；`close_modal()` 在弹窗可见时播放一次 `cancel`，覆盖“返回世界”与 `ui_cancel` 关闭路径。触摸命中禁用按钮（如未开放快捷入口、当前不可用技能或 0%/100% 边界的音量键）且未命中任何可用按钮时播放一次 `cancel` 并保持不触发动作；几何命中与禁用判定拆分为 `touch_geometry` / `touch_inside`，失效控件不进入 `_touch_buttons`。世界快照音效仍只由 `sfx.gd` 驱动。
- [combat_bindings.gd](../../production/art/phase2_preview/godot/combat_bindings.gd) 的 `display()` 比较同一回合此前与当前的 `Field.FireCD`：当 `FireCD` 从大于 0 变为 0、且 `Field` 存在、`Respawn == 0`、生命大于 0、未清场且无待拾取掉落时，播放一次 `ready` 轻音；首快照、回合切换与死亡/清场不触发，单一当前技能每帧最多一次，天然合并同次冷却结束。
- 当前操作音仍为本地推断：不可用控件使用通用 `cancel`；服务端权威拒绝改由 `SFX` 总线的 `sfx.deny` 播放（`denied`/`far`），尚无拒绝原因细分、方向/来源提示、其它取消路径骨音或真实听感与移动端延迟验证。

## 环境与音乐循环声与 Ambience / Music 总线

2026-12-18 补充：试炼加入原创 4 秒环境循环声与 8 秒音乐循环声，分别走独立 `Ambience`、`Music` 总线，并可在设置面板单独调节或静音；战斗进行时自动压低环境音量，清场、倒地或空快照时恢复，让精英预警与掉落提示更清晰；音乐底噪在关键战斗提示音上短暂轻度避让。

- 新增 [godot/ambience.gd](../../production/art/phase2_preview/godot/ambience.gd)：在 `_ready()` 调用 `audio_settings.ensure_bus("Ambience")`（`SFX`/`UI`/`Ambience` 现在共用同一建总线助手），读取 `audio_settings` 的 `ambience_volume`/`ambience_muted` 并应用到 `Ambience` 总线；把 `ambience_gate.wav` 预加载为 `AudioStreamWAV`，运行时设置 `loop_mode = LOOP_FORWARD`、`loop_begin = 0`、`loop_end = roundi(length × mix_rate)`（准确 88,200 帧 / 4.0 s），创建一个送往 `Ambience` 总线的 `AudioStreamPlayer` 并以 `BASE_DB = -14.0 dB` 循环播放。退出场景树时停止播放、等待 80 ms 并解除音源引用，沿用既有防退出资源残留处理。
- 战斗避让：`ambience.on_snapshot(data)` 调用静态 `combat_active(data)` 判断——快照非空、玩家 `HP > 0`、未 `Cleared`，且 `EnemyHP > 0` 或 `Field.Pack` 中存在存活单位时为战斗态；清场、倒地、空快照或仅剩已死亡猎犬/精英时回到基础音量。`set_combat(active)` 更新目标，`_process(delta)` 以 `18 dB/s` 将播放器 `volume_db` 平滑移向 `BASE_DB`（非战斗）或 `BASE_DB - 6.0 dB`（战斗），到达目标后暂停处理。战斗判定只依赖既有权威快照字段，不新增协议或服务端规则；`trial.gd` 在共享试炼中与 `sfx` 一起创建 `ambience` 节点并在 `receive()` 转发快照，所有共享试炼（单人、野外、双人、职业、存档）因此获得环境底噪。
- 新增 [godot/music.gd](../../production/art/phase2_preview/godot/music.gd)：在 `_ready()` 调用 `audio_settings.ensure_bus("Music")`，读取 `music_volume`/`music_muted` 应用到 `Music` 总线；把 `music_nightfall.wav` 设置为 `LOOP_FORWARD`（`loop_begin = 0`、`loop_end = roundi(length × mix_rate)`，准确 176,400 帧 / 8.0 s），创建送往 `Music` 总线的 `AudioStreamPlayer` 并以 `BASE_DB = -16.0 dB` 循环播放；退出时同样停止、等待 80 ms 并解除音源。
- 音乐避让：`sfx.gd` 的 `key_cue(clip)` 信号在 `trial.gd` 中连接到 `music.on_cue`；收到关键提示时 `music.on_cue` 重置 `_duck_hold = 0.45 s`，`_process(delta)`/`_advance(delta)` 递减保持时间，并在保持期间以 `DUCK_RATE = 18 dB/s` 将偏移移向 `DUCK_DB = -4.0 dB`（否则移回 0），播放器 `volume_db = BASE_DB + _offset_db`，稳定后暂停处理。只有 `KEY_CUES` 中的 9 类关键提示（含 `boss_meteor`/`boss_ring`）触发避让，普通攻击/受伤/职业或地火施放/界面音等不压低音乐；`trial.gd` 在共享试炼中同时创建 `music` 节点并连接信号。
- `sfx_check.gd` 增加环境声与音乐断言：`Ambience`/`Music` 总线存在，循环 WAV 的 `loop_mode == LOOP_FORWARD`、`loop_begin == 0`、环境 `loop_end == 88200`/约 4.0 s、音乐 `loop_end == 176400`/约 8.0 s，播放器绑定对应总线并正在播放、基础音量分别为 `-14.0 dB`/`-16.0 dB`，配置含 `ambience_volume`/`ambience_muted`/`music_volume`/`music_muted` 且音量为 0–1；`combat_active` 正反例覆盖活跃野外、已清场、倒地、仅剩存活猎犬、仅剩死亡猎犬与空快照；`on_snapshot` 加 `_advance(1.0)` 验证战斗时比基础低 6 dB、清场后恢复基础音量；校验 `KEY_CUES` 为预期 9 类，非关键 `swing` 不请求音乐避让，关键 `warning` 经 `key_cue` 信号触发保持并经 `_advance(0.3/0.2/0.1)` 验证压低到 `BASE_DB - 4.0 dB` 后恢复基础音量，`boss_meteor` 同样触发避让。无头 PASS 文案更新为 `PASS sfx: 20 clips on SFX bus, 6 footstep clips on SFX bus, 3 UI clips on UI bus, 1 ambience loop on Ambience bus, 1 music loop on Music bus, snapshot event diff and voice rotation`。

## 音效设置与持久化

2026-12-17 补充、2026-12-18 扩展：单人试炼左侧“设置”入口启用，可分别调整音效、界面、环境与音乐四条总线的音量或静音，并切换“降低闪光”与“屏幕震动”无障碍选项，修改即保存到用户配置；界面按钮在本地播放短点击/取消音。不新增服务端消息；预览模式与 live 共用同一真实设置面板，加载用户配置并播放界面音。

![音效设置面板](phase-2/field/settings.png)

- 新增 [godot/audio_settings.gd](../../production/art/phase2_preview/godot/audio_settings.gd)：用 `ConfigFile` 读写 `user://audio.cfg` 的 `[audio]` 段（`sfx_volume`/`ui_volume`/`ambience_volume`/`music_volume` 范围 0–1、按 0.05 对齐，`sfx_muted`/`ui_muted`/`ambience_muted`/`music_muted` 布尔；缺失、NaN、Inf 或类型不符时回退默认 0.8 / false，旧版缺少通道的配置自动以默认值补齐）。`ensure_bus(name)` 统一创建送往 `Master` 的总线；`apply_to_bus(volume, muted, bus_name := "SFX")` 写入目标总线的 `set_bus_mute(index, muted or volume <= 0.001)` 与 `set_bus_volume_db(index, linear_to_db(max(volume, 0.001)))`；`sfx.gd`、`ui_sfx.gd`、`ambience.gd`、`music.gd` 启动时分别应用 `SFX`/`UI`/`Ambience`/`Music` 通道；`feedback_settings.gd` 独立读写 `user://feedback.cfg` 的 `[feedback] reduce_flash` 与 `screen_shake`。测试可用 `MINI_LEGEND_AUDIO_CONFIG` / `MINI_LEGEND_FEEDBACK_CONFIG` 环境变量指向一次性配置文件（启动器的 `NIGHTFALL_*` 前缀变量会被过滤，因此使用非保留前缀）。
- [godot/hud.gd](../../production/art/phase2_preview/godot/hud.gd) 在共享模态层内新增隐藏的设置面板：340×374 弹窗中四行分别控制音效（`音效 80%` / `已静音`）、界面（`界面 80%` / `已静音`）、环境（`环境 80%` / `已静音`）与音乐（`音乐 80%` / `已静音`），每行有 `−`、`+`、`静音`/`取消静音` 按钮，随后两行为 `降低闪光：关闭/开启` 与 `屏幕震动：开启/关闭` 切换按钮，下方说明“音量与无障碍选项 · 修改后立即保存”；底部并排为 `恢复默认` 与 `返回世界` 按钮（各 142×36）。`恢复默认` 调用 `_reset_defaults`，将音效/界面/环境/音乐音量恢复为默认 80%、取消静音、降低闪光关闭、屏幕震动开启，同时保存 `audio.cfg` 与 `feedback.cfg`、应用到四条总线与着色器 uniform、刷新标签并取消进行中的音量长按计时；所有控件与底部两个按钮均在弹窗内，触摸路由在模态可见且面板展开时接受十二个音量/静音按钮、降低闪光、屏幕震动、恢复默认与关闭按钮。设置面板展开时 `show_modal` 将焦点交给首个控件 `_audio_minus`；`_configure_modal_focus` 为 16 个焦点控件配置左右行内循环、上下列对齐（音效 → 界面 → 环境 → 音乐四行 → `降低闪光` → `屏幕震动` → `恢复默认` → `返回世界`，首行上下自环，`屏幕震动` 上返 `降低闪光`，底行左右在恢复默认与返回世界间移动）及 Tab `focus_next`/`focus_previous` 环；非设置弹窗仅保留 `_close` 自环焦点。`close_modal()` 隐藏面板并恢复战斗操作；`_scrim`/`_modal` 使用 `z_index 20/21` 覆盖动态猎犬名牌等世界标签。数值按 5% 对齐、步进 10% 并限制在 0–100%，到边界时对应按钮禁用并变灰；静音状态下仍可调音量，但对应总线保持静音，取消静音后恢复当前数值。八个音量 `−`/`+` 按钮支持按住连续步进：`button_down` 启动 0.45 s 单次 Timer，超时后每次步进并改为每 0.12 s 重复，命中 0%/100% 边界、按钮禁用、关闭/重置弹窗或 `button_up` 时停止；长按释放时抑制 `pressed` 的额外一步，普通轻点仍只在释放时步进一次。设置面板对所有 HUD 实例可用：预览模式（`live=false`）也会加载音频/反馈配置、创建 `ui_audio` 播放界面音，并打开真实设置面板而非占位弹窗；`hud.gd` 的 `check_preview`（`make hud-check` 九组）覆盖预览点击“设置”打开面板、标题/内容区/居中位置、`_audio_minus` 初始焦点，以及关闭后焦点回到设置入口。
- [godot/combat_bindings.gd](../../production/art/phase2_preview/godot/combat_bindings.gd) 在 live 试炼启用左侧“设置”快捷入口（此前禁用），点击后 `open_modal("设置")` 刷新设置面板；其它试炼/职业/行囊面板共用同一模态层，未展开时行为不变。降低闪光对危殆暗角的作用见[危殆与受击反馈](PHASE_2_DANGER.md)。
- 观察器 `field_settings_check.gd` 与 `trial.gd --settings-check`、Makefile `field-settings-check`：通过 `MINI_LEGEND_AUDIO_CONFIG` / `MINI_LEGEND_FEEDBACK_CONFIG` 使用一次性配置文件，从首快照开始验证 `SFX`/`UI`/`Ambience`/`Music` 总线均为 0.8 且未静音、`ui_audio` 已创建、环境与音乐循环正在播放且环境在战斗中已压低到至少低于基础 1 dB、`reduce_flash` uniform 为 0；先触摸实时试炼中禁用的“商城”快捷入口，断言只记录 `cancel`、不打开弹窗并清空历史；点“设置”后检查四行、后两行开关与底部 `恢复默认`/`返回世界` 控件均在弹窗内、焦点在 `_audio_minus`、打开设置记录了 `tap`；音效 `−` 到 70% 只改音效、静音/静音下 `+`/取消静音均核对总线 dB 与文件八项值；界面 `−` 到 70% 只改界面、静音/静音下 `+`/取消静音同理并核对至少 8 次 `tap`；环境与音乐分别 `−` 到 70% 只改对应总线、静音/静音下 `+`/取消静音核对 `Ambience`/`Music` 总线与配置文件；触摸切换“降低闪光”开/关核对标签、着色器 uniform 与 `feedback.cfg` 值；随后以 `InputEventKey` 模拟方向键验证焦点链（右到音效 `+`、下到界面 `+`、下到环境 `+`、下到音乐 `+`、下到降低闪光、空格切换并核对、再空格关闭、下到屏幕震动、空格关闭/开启并核对 HUD 属性与 `feedback.cfg`、上回降低闪光、上回音乐 `+`、上回环境 `+`、上回界面 `+`、左到界面 `−`、左环绕到界面静音、下到环境静音、下到音乐静音），随后验证 `音乐静音` 向下到 `降低闪光`、再到 `屏幕震动`、`恢复默认`、向右到 `返回世界` 的焦点路径，按 Esc（`ui_cancel`）关闭并核对四条总线、`reduce_flash`/`screen_shake` 保持、历史含 `cancel`、焦点回到“设置”入口，再触摸入口重开核对数值保留；将音效改为 70% 且静音、界面改为 70%、环境改为 70% 且静音、音乐改为 70% 且静音、降低闪光开启、屏幕震动关闭并核对总线/两份配置后，触摸 `恢复默认` 断言标签、四条总线、uniform 与 `audio.cfg`/`feedback.cfg` 全部回到默认，再触摸“返回世界”关闭、战斗按钮恢复；任何一步消息、总线、uniform、焦点或保存值不符即退出 1。

## 复现与验证

```sh
.venv/bin/python production/art/phase2_preview/build_sound.py
.venv/bin/python production/art/phase2_preview/check-audio.py production/art/phase2_preview/audio.json
make sfx-check
make field-footstep-check
make field-settings-check
make nightfall-assets
```

- 2026-12-18 复测（Linux x86-64、Go 1.27.5、Godot 4.7.2、Python 3.11 venv）：预览资产单元测试 43 例通过（10 资产清单 + 8 暂存 + 4 运行时暂存 + 5 HUD 插画 + 7 音频 + 9 着色器/VFX）；`check-audio.py` 输出 31 条 `PASS`（26 条 `sfx.*`、3 条 `ui.*`、1 条带 `loop=true` 的 `ambience.gate` 与 1 条带 `loop=true` 的 `music.nightfall`），`ambience.gate` 4,000 ms / 176,444 B / 预算 196,608 B / SHA-256 `6055f1095214`，`music.nightfall` 8,000 ms / 352,844 B / 预算 393,216 B / SHA-256 `1d4c13134746`；6 条脚步为 110–140 ms、4,894–6,218 B、SHA-256 `cac8767cf9ce`/`5712412821cf`（草地）、`8721b0b8b4c1`/`cfaea4fa4303`（石面）、`f62d75cc1a30`/`8b79a02d6c30`（木板）；5 条职业技能/领主预警为 500–620 ms、22,094–27,386 B、SHA-256 `b2f8ccdc5b57`/`1137753b1762`/`a9c48f3b799f`/`b1438de81759`/`121df27053cd`；`build_sound.py` 重生成保持既有 26 个 WAV 字节不变并新增 5 个职业技能/领主预警 WAV。
- `make sfx-check` 无头通过：`PASS sfx: 20 clips on SFX bus, 6 footstep clips on SFX bus, 3 UI clips on UI bus, 1 ambience loop on Ambience bus, 1 music loop on Music bus, snapshot event diff and voice rotation`；`stage_project.py` 校验输出 `PASS project files=101 bytes=5125040 validated=47 pruned=0`（field）与 `files=101 bytes=5078924 validated=47 pruned=0`（trial）。
- `make classes-check`（`POSTGRES_IMAGE=docker.m.daocloud.io/library/postgres:16`，本地缓存实际为 PostgreSQL 16.16；默认远程标签拉取不可用）通过 `hud-check` 九组、`go test -race` 与 `guard`/`frost`/`resume`/`forge`/`wallet`/`kit`/`worn` 七个阶段及六次数据库重启，末尾 `PASS classes, rolled boss drop, forge, relic set and six database restarts`；`class_check.gd` 断言职业技能与领主陨火/火环预警音均已听到。
- `make field-footstep-check` 无头 PASS：`PASS footstep field: 6 stone, 3 grass steps, silent while idle (["step_stone_1", "step_stone_2", "step_stone_1", "step_stone_2", "step_stone_1", "step_stone_2", "step_grass_1", "step_grass_2", "step_grass_1"])`，覆盖石面道路、静止与草地过渡及变体交替。
- `make field-settings-check` 无头 PASS：`PASS audio settings: gear modal, SFX/UI/Ambience/Music 80% -> 70%, reduced flash, persistence and close`（含触摸禁用“商城”快捷入口只记录 `cancel`、环境/音乐行步进/静音/取消静音、四行键盘焦点链与重置默认）；Xvfb 960×540 Compatibility 低档同检查此前通过并保存 `settings.png`。
- 端到端回归（Go 1.27.5 `-race`、Godot 4.7.2 headless 60 帧上限，本次技能/领主音改动后）：`classes-check`（见上）、`field-check`、`field-auto-check`（第 245 Tick，33 条音效事件含 `slam`/`dodge` 及界面 `tap`/`ready`）、`field-footstep-check`、`field-settings-check`、`field-danger-check`（第 200 / 231 Tick，19 条事件含 `hurt`/`low_life`/`death`）、`trial-check`、`duo-check` 两席与 `hud-check` 九组全部 PASS；`make nightfall-assets` 43 例与四个 CLI 通过，无 Godot 退出资源残留错误。

## 边界与下一步

- 目前共 31 条候选音频（20 个战斗/技能/领主提示音 + 6 个脚步地面音 + 3 个界面操作音 + 1 个 4 s 环境循环 + 1 个 8 s 音乐循环），仍没有空间/距离声或语音；界面音覆盖按下 `tap`、关闭设置弹窗 `cancel`、触摸本地禁用控件的 `cancel` 与当前技能冷却结束的 `ready`，战斗音 `sfx.deny` 覆盖 `Result` 进入 `denied`/`far` 的权威拒绝与距离不足，但尚无拒绝原因细分、方向/来源提示、键盘/手柄激活音或其它取消路径的骨音；低生命、倒地与闪避为单次提示（无循环心跳/呼吸），未做响度统一、混音母带、立体声/空间化、距离衰减或环境区域切换。
- 职业技能与领主预警音由既有快照差分触发：三职业技能各 1 条固定音（`skill_warrior`/`skill_mage`/`skill_taoist`），无段数/连击/暴击变体；`skill_taoist` 同帧替代自身 `heal`，队友受疗仍由自身 `Field.Healed` 触发 `heal`；队友施法固定 `-4.0 dB` 偏移，无距离衰减或声像；领主仅 `meteor`/`ring` 预警使用专属音，领主砸地保持 `warning`、落点冲击保持统一 `slam`，无 BOSS 阶段转换/狂怒专属音；`KEY_CUES` 扩为 9 类（加入 `boss_meteor`/`boss_ring`）；`-2.0 dB` 为候选音量，未经真机较远/同屏叠音与人工声画评审。
- 脚步只在共享试炼中按角色显示位置触发：地表由与场景道路一致的解析公式判定（石板路走廊 1.25 m 内为 `stone`，其余为 `grass`），未接入真实地形碰撞/材质查询或过渡混合；木板 `step_wood_1/2` 已生成、登记并可由 `SURFACES` 播放，但当前开放道路没有可行走木板区域，未在实机场景触发；脚步间隔固定 0.58 m（4 m/s 时约 6.9 步/秒，与腿摆半周期匹配），停步/减速时的残余插值可能补出最后一步，未做起步/停步专用音或速度自适应；`-17.0`/`-15.0`/`-14.0 dB` 基础音量、队友固定 `-4.0 dB` 偏移、不参与音乐避让均为候选值，未经真机扬声器/耳机听感、多人同屏叠音或延迟评审；`field_footstep_check` 只覆盖单人野外石面→静止→草地，未逐模式验证（双人队友脚步仅单元追踪覆盖），也未验证弱网纠正导致的大位移或真实联机世界客户端。
- `ambience.gate` 用圆形平滑噪声、整周期阵风与回卷余烬脉冲保证 4 s 循环接缝连续，但只在共享试炼中原地循环，不随地图区域/离营距离/战斗强度混合，也没有淡入淡出或随机重排；战斗避让仅在活跃遭遇（未清场、存活且 `EnemyHP > 0` 或存在存活猎犬）时整体压低 6 dB，清场/倒地/空快照恢复，非逐事件/逐来源闪避，`-14.0 dB` 基础音量、`-6.0 dB` 避让与 18 dB/s 过渡为候选默认值，未经真实听感调音。环境循环的 176 KiB WAV 与运行时 `loop_mode` 设置未在移动端/导出压缩下验证。
- `music.nightfall` 由整周期 D 小调低音铺底与回卷写入的低铃/框鼓构成 8 s 循环，接缝连续但只有固定循环，没有段落变化/强度分层/暂停与结算切换；仅 `KEY_CUES`（`warning`/`slam`/`death`/`loot`/`clear`/`levelup`/`pickup`/`boss_meteor`/`boss_ring`）触发 `-4.0 dB`、0.45 s 保持、18 dB/s 过渡的轻度避让，`hurt`/`fire`/`deny`/`heal`/界面音与持续战斗不会压低音乐，没有逐提示深度、侧链或响度统一；`-16.0 dB` 基础音量与避让参数为候选默认值，352 KiB WAV 循环未在移动端/导出压缩或真实听感下验证。
- 音源为 22,050 Hz 单声道 16-bit PCM WAV，未验证 Godot 导出压缩/移动端解码开销、实际扬声器/耳机听感、延迟与同屏并发上限；无头与自动观察器只验证资源导入、播放调用、事件路由与退出清理，不等同于人工听感评审或真机音频验证。
- 音频设置覆盖 `UI`、`SFX`、`Ambience` 与 `Music` 四条总线：各 10% 步进音量 0–100% 与静音，持久化到 `user://audio.cfg`；“降低闪光”开关独立持久化到 `user://feedback.cfg` 并即时作用于 HUD 危殆暗角（测试用独立配置路径）。设置弹窗具备方向键网格/行内循环、确认键与取消键、Tab 焦点环（`field_settings_check` 以模拟 `InputEventKey` 验证），但尚无音量滑块、全 HUD 手柄焦点链、实体手柄映射、真机配置读写与多用户隔离验证；音量按住连续步进通过 `field_settings_check` 的触摸按住 0.9 s 验证 UI 行（释放不额外步进、总线/保存值同步、Timer 停止与恢复 80%），其余七列 `−`/`+` 按钮共用同一逻辑但未逐一做长按验证，也未模拟实体手柄/键盘长按或双指同时按住两个音量按钮；预览已启用同一真实面板并由 `hud-check` 验证打开/焦点/关闭，但未在预览中验证修改保存与逐模式入口。事件映射只覆盖当前快照可见状态；双人、职业、领主与存档模式沿用通用规则，职业技能/领主预警与双人队友施法已有无头与 `classes-check` 回归，存档/行囊/领主其它动作未逐项独立调音，也没有字幕或完整色弱模式等无障碍反馈。运行时 WAV 与其他 `godot/` 文件及 `waygate.glb` 已由 `stage_project.py` 在 `capture.sh` 中统一校验音频/着色器/贴图/GLB 清单并经 `staged_artifacts` 暂存发布；`assets.json` 仍只登记 GLB 组件，未包含音频条目。正式资产目录、授权签收与产品验收仍待。
