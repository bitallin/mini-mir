# 战士双体型骨架、动作扩展与 Boss/PvP 实战验收报告（Warrior Rigs, Locomotion & Versus）

**日期：** 2026-12-24 · **状态：** 规划内工程完成（产品负责人验收、真机与人工美术/声画/视频评审待外部采集）
[战士设计](../design/features/warrior/design.md) · [技能套件报告](WARRIOR_COMBAT_KIT.md) · [动作战斗报告](WARRIOR_ACTION_COMBAT.md) · [ADR-018](../decisions/README.md) · [主流程 E2E 回执](warrior-battlefield/e2e/result.json) · [Boss/PvP 回执](warrior-battlefield/versus/result.json)

## 1. 交付摘要

本切片在既有 13 技能与动作战斗/打击感之上，补齐上一轮报告明确记录的女性角色、locomotion 动作状态机、角色体型持久化与双客户端 Boss/PvP 实机验收缺口：

1. **女性正式骨架与动作重定向**：新增 `asset.waywatcher_female`（守月人）与 `production/art/assets/waywatcher_female.json`、纹理规格及内容注册；沿用同一 24 骨骼挂点契约（`weapon_r`/`weapon_l`/`back`）与全部武器外观，独立体型/轮廓（肩宽 0.220、靴距 0.122、躯干/髋/肩甲轮廓系数 0.86/0.99/0.84）、青黛披风与发辫/侧发几何及独立极光色板。生成器在 Blender 中构造规范男性源骨架，按帧求源姿态矩阵，以骨架空间增量 `D = R_src_pose · R_src_rest⁻¹` 驱动目标 `R_tgt_pose = D · R_tgt_rest`，由父级世界矩阵反解局部 `rotation_euler`，髋位移按骨盆高度比缩放；每条片段导出前做数值往返回检（最大元素误差阈值 `2e-3`），未通过即失败。
2. **正式动作集扩至 25 条**：新增 `combat_idle`（30f/1.0 s 循环）、`run`（18f/0.6 s 循环）、`turn`（12f/0.4 s）、`knockback`（14f/0.4667 s）、`revive`（30f/1.0 s）；男/女资产同为 24 骨骼、25 片段。客户端舞台接入玩家 locomotion 状态机：移动先 `move`、持续 ≥0.22 s 转 `run`，进战/近期动作/受击/有目标时待机播 `combat_idle`，原地大幅转向播 `turn`，重击（≥15% 最大生命）播 `knockback` 否则 `hit`，复活播 `revive`；怪物非前摇受击播放 `hit` 片段。
3. **角色体型持久化与创建流程（Schema v9）**：PostgreSQL 迁移 `009_bodies.sql` 为 `characters` 增加 `body TEXT NOT NULL DEFAULT 'male' CHECK (body IN ('male','female'))`；`/characters` 创建可选 `body`，缺省 `male`，非法值返回 `400 invalid_body`；角色列表、进入世界 `character`、`welcome`、`player`、完整/精简 `growth` 全链路携带并严格解析 `body`。入口画面新增「男 · 守门人 / 女 · 守月人」体型选择与列表男/女标记；世界舞台按 `growth.body` 选择女/男 GLB、武器挂点与角色面板预览，旧客户端/旧档缺省男性兼容。
4. **双客户端 Boss 与 PvP 实机验收**：新增 `tools/warrior/versus_check.py`（`make warrior-versus-e2e`）与 `apps/client/tests/warrior_versus_smoke.gd`，在临时 PostgreSQL 16 + 真实 Go 全 17 图 + 两个带渲染 Godot 客户端上完成：① 侦察客户端触发地图检查点，读取 `world_combat_state` 定位随机化的灰烬猎犬首领巢；② Boss 双人队（男性 `asset.waywatcher` + 女性 `asset.waywatcher_female`）侧翼保持方位、等首领预警锥、以 `wild_charge` 打断（眩晕 20 Tick）、按 `fire_sword→sun_chase→sky_cleave→half_moon→pierce_thrust→flame_wheel` 轮转并接普攻，覆盖半血狂怒、合作贡献与击杀；③ PvP 两人在营地安全区外走廊开启纷争、落实开放 PK 命中、邀请/接受决斗、普攻击杀与约 60 Tick 后复活（实测 `ticks_dead=59`），确认 `duel finished`、`respawn` 与复活瞬间播放 `revive` 片段。
5. **实测结果**：主流程 `tools/warrior/check.py` **PASS 136.2 s**（初始 121.8 s、重启恢复 7.2 s、低档 pass；21 张标准 + 4 张低档 960×540 截图）；Boss/PvP `tools/warrior/versus_check.py` **PASS 34.81 s**（侦察 6.0 s、Boss 双人 14.4 s、PvP 12.4 s；22 张 960×540 截图）。证据归档于 [warrior-battlefield/](warrior-battlefield/)。

## 2. 范围、取舍与 ADR-018

详见 [ADR-018](../decisions/README.md) 与 [设计 8.5 节](../design/features/warrior/design.md)：

- **同拓扑双体型 + 真实重定向，而非两套独立骨架**：女性沿用 24 骨骼命名/父子关系/挂点契约，因此全部装备、怪物、战斗与动作同步逻辑无需分叉；差异来自生成器几何/轮廓/发型/色板与同拓扑重定向。Quaternius CC0 71 骨骼原型仍保持独立原型资产，不接入正式世界。
- **体型是账号角色属性而非本地外观开关**：`characters.body` 由服务端持久化并随角色/快照合法裁剪，客户端只读显示；默认 `male` 保证旧档/旧客户端兼容。迁移通过既有编号迁移链执行，Schema 版本升至 v9。
- **新动作仍为服务端权威表现层**：`combat_idle/run/turn/knockback/revive` 只改变客户端播放，不改服务端移动速度、挥击 Tick、命中或碰撞；是否 `turn`/重击/复活由快照与既有事件（移动/挥击/受击/`respawn`）驱动。服务端无新增协议动作/事件类型（仅 `body` 加法字段）。
- **双客户端验收走真实 UI/渲染**：两个客户端均经 `RealmEntry` 注册/建角/选择体型并进入同一真实世界；测试不直接改数据库或跳过网络。为定位随机 Boss 巢，侦察客户端实际移动触发地图检查点，测试端只读 `world_combat_state` 做坐标发现。
- **测试脚本稳定性修正不放宽产品断言**：主线 `_walk_route` 在阻挡怪物站位圈前由短促左右横移改为持续 1 秒横移 + 0.55 秒前探，并保持进度检查节奏，解决卡在灰烬路猎犬与主城喷泉边缘的偶发超时；所有技能、伤害、持久化与 `feel` 断言保持原强度。

## 3. 女性骨架与重定向规格

### 3.1 资产与指标

| 项目 | 男性 `asset.waywatcher` | 女性 `asset.waywatcher_female` |
| --- | --- | --- |
| 显示名 | 守门人 | 守月人 |
| 骨骼 / 挂点 | 24 骨骼；`weapon_r`/`weapon_l`/`back` | 同左，同一挂点契约 |
| 动作片段 | 25 条（30 fps） | 25 条，名称与客户目标完全一致 |
| GLB 大小 / SHA-256 | 832,448 B · `5e5824ff…a57c9da` | 893,048 B · `6df1bb62…6aa099420c` |
| LOD0 / LOD1 三角面 | 2,214 / 1,438 | 2,422 / 1,574 |
| 材质 / 贴图 | 2 材质，4 张纹理图 | 2 材质，4 张独立纹理图 |
| 外观差异 | 暗红披风、宽肩甲 | 青黛披风、发辫与侧发、较窄肩/躯干、独立青蓝/象牙色板 |

资产管线 `make phase2-assets` 重建发布 **73 件资产**，内容版本 `e1be5eec12a4b65806fef0ac173b8bb39fdc81bab6d3def733027bcd45f2faa9`；`content/assets/waywatcher_female.json` 复用全部武器附件映射与预览来源，新增纹理规格 `production/art/textures/waywatcher_female.json`；`test_catalog.py`/`test_textures.py` 断言男女挂点集合、动作集合、2 级 LOD、4 纹理与产物存在。

### 3.2 重定向实现（`production/generators/character.py`）

- `RETARGET_BASE_GEOMETRY` 定义规范源骨架几何；`_create_retargeted_actions(target_armature, target_bones, spec)` 创建临时源骨架 `RetargetSource`。
- 对每条源片段逐帧求真实 Blender 姿态矩阵；以骨架空间增量 `D = R_src_pose · R_src_rest⁻¹` 作用到目标静止姿态 `R_tgt_pose = D · R_tgt_rest`，由父级世界矩阵恢复局部旋转基并写入目标 `rotation_euler` 轨道；髋位移按骨盆高度比缩放。循环片段边界与时长继承源片段。
- 写入后逐帧重采样目标骨架并与期望矩阵比较，最大元素误差超过 `2e-3` 即中止构建；回检通过后删除临时源骨架，最终 GLB 不含源骨架。
- 女性配置要求 `rig_variant: "female"` 且 `retarget_source: "asset.waywatcher"`；男性资产保持 1.0 轮廓系数与原有几何，仅新增 5 条动作。

### 3.3 可复现预览

- 男女对比与动作接触表（真实导入 GLB + AnimationPlayer，960×540）：[rig_compare.png](warrior-battlefield/animation/rig_compare.png)、[male_locomotion.png](warrior-battlefield/animation/male_locomotion.png)、[female_locomotion.png](warrior-battlefield/animation/female_locomotion.png)、[male_combat.png](warrior-battlefield/animation/male_combat.png)、[female_combat.png](warrior-battlefield/animation/female_combat.png)、[male_skills_a.png](warrior-battlefield/animation/male_skills_a.png)、[female_skills_a.png](warrior-battlefield/animation/female_skills_a.png)、[male_skills_b.png](warrior-battlefield/animation/male_skills_b.png)、[female_skills_b.png](warrior-battlefield/animation/female_skills_b.png)。
- 生成脚本：`make warrior-animation-preview`（`apps/client/tests/warrior_animation_preview.gd`，`--asset=asset.waywatcher_female --prefix=female_`）。

## 4. 25 条动作与客户端 locomotion 状态机

### 4.1 新增片段（男/女共有）

| 片段 | 帧数 / 时长 | 模式 | 用途 |
| --- | --- | --- | --- |
| `combat_idle` | 30f / 1.0 s | 循环 | 战斗/目标/近期动作/受击待机 |
| `run` | 18f / 0.6 s | 循环 | 持续移动 ≥0.22 s 的奔跑 |
| `turn` | 12f / 0.4 s | 一次性 | 原地大幅转向 |
| `knockback` | 14f / 0.4667 s | 一次性 | 重击受击（伤害 ≥15% 最大生命） |
| `revive` | 30f / 1.0 s | 一次性 | 复活瞬间 |

既有 20 条（`idle/move/attack/attack_combo_a/b/c/hit/stun/death/interact` 与 10 个 `skill_*`）保持时长与关键帧对齐规则。

### 4.2 舞台播放规则（`combat_stage.gd` / `combat_actor.gd`）

- **循环模式**：`idle`、`combat_idle`、`move`、`run` 循环；其余一次性，默认受 `action_lock` 或动作完成回落到待机/战斗待机。
- **玩家移动**：有位移输入/位移时先播 `move`，连续移动计时 ≥0.22 s 切 `run`；停止后按是否存在目标/战斗计时/近期动作/受击计时选择 `combat_idle` 或 `idle`；原地且瞄准方向变化超过阈值时播 `turn`。
- **受击**：`hurt` 按伤害占最大生命比例选择 `knockback`（≥15%）或 `hit`（否则），记录受击/动作时间驱动 `combat_idle` 回落；眩晕仍优先 `stun`，死亡 `death`。
- **复活**：`_update_player_transition` 检测 `alive` 由假转真时触发 `revive` 一次性片段。
- **怪物受击**：非前摇且 `action_lock ≤0.05` 的怪物受击调用 `play_oneshot("hit", 1.0, 0.22)`，不覆盖怪物预警/攻击前摇。
- **体型选择**：`_spawn_player_node` / `_apply_snapshot` 读取 `growth.body` 选用 `asset.waywatcher_female` 或 `asset.waywatcher`（未知值回退男性），并沿用同一武器附件挂点；角色面板/行囊 3D 预览使用同一体型规则。

## 5. 角色体型选择、Schema v9 与接口

| 层 | 改动 |
| --- | --- |
| PostgreSQL 迁移 | `apps/server/migrations/009_bodies.sql`：新增 `characters.body TEXT NOT NULL DEFAULT 'male'` 与 `CHECK (body IN ('male','female'))`；`databaseSchemaVersion = 9`，旧档/旧行默认男性 |
| 账号/角色 API | `POST /characters` 接受可选 `body`（缺省 `male`）；非法值 `400 invalid_body`；角色列表、`/enter` 的 `character`、`welcome`、快照 `player`、完整/精简 `growth` 均返回 `body` |
| 服务端校验/持久化 | `character.go` `validBody`/`normalizeBody`；`accounts_postgres.go` 创建/读取列；`world.go`/`growth.go` 下发；旧创建路径补默认 `male` |
| 客户端连接 | `account_client.gd create_character(name, body := "male")` 提交 `body`；`world_connection.gd` 严格解析完整/精简 growth 的可选 `body`（缺省男性，非法拒绝） |
| 入口 UI | `realm_entry.tscn/.gd` 新增 `BodyRow`：「男 · 守门人」（默认）与「女 · 守月人」切换组；忙碌时禁用；角色列表显示男/女；`invalid_body` 有明确错误文案 |
| 舞台/面板 | `combat_stage.gd` 按体型选模型与附件；`combat_bag.gd` 角色面板预览沿用同一体型 |
| 测试 | Go `body_test.go`、`accounts_integration_test.go`、`accounts_test.go`；无头 `world_connection_smoke.gd`、`realm_entry_smoke.gd`、`combat_feel_smoke.gd`；真实 PostgreSQL 由 `versus_check.py` 迁移并验证女性角色落库与双客户端互见 |

## 6. Boss 与 PvP 双客户端实机验收（`make warrior-versus-e2e`）

环境：临时 PostgreSQL 16.16 + 真实 Go 服务端（全 17 图内容）+ 两个 Xvfb 共享显示、Mesa llvmpipe 渲染客户端；结果 **PASS 34.81 s**，22 张 960×540 截图归档 [warrior-battlefield/versus/](warrior-battlefield/versus/)。

### 6.1 场景与夹具

- 两角色由 `RealmEntry` 通过真实 HTTP/WS 注册、建角（男/女）、进入 `map.embermoon_wilds`；夹具写入 Lv5、全部编译技能 Lv1、初始长矛、快捷栏与 `night_watch` 称号。
- 侦察客户端移动触发地图检查点；测试读取 `world_combat_state` 找到 `actor.boss_ash_alpha.0` 的随机化巢穴（本次 `-18,-24`）。
- Boss 两人分别在巢穴固定偏移 A `(-15.47, -20.4)` 与 B `(-17.27, -19.6)` 附近侧翼接近，保持环绕方位（`flank_bearing` 记录方位角）；随后按预警与技能轮转协同作战。
- PvP 两人位于营地外侧走廊 `(-42, 0)` / `(-40.7, 0.6)`；双方切换纷争开启自由 PK，完成自由命中后发起/接受决斗。

### 6.2 实测断言

| 项目 | 实测 |
| --- | --- |
| 体型与资产 | 双客户端互见 `body` 男/女；Boss 与 PvP 场景中 `asset.waywatcher` 与 `asset.waywatcher_female` 各自带有 `run/combat_idle/revive` 动作且高度 1.66 m；截图双角色/标签/青黛披风可辨 |
| Boss 预警与打断 | 观测到预警锥（半径 2.8 m、warning 20 Tick）；两客户端 `wild_charge` 均命中 73 并施加 `stun duration_ticks=20`（A Tick 258 / B Tick 299），打断首领施法 |
| Boss 轮转与阶段 | 日志记录施放顺序 `fire_sword → sun_chase → sky_cleave → half_moon → pierce_thrust → flame_wheel`；本人命中 A 5/技能 5、B 3/技能 3；半血 `enrage` Tick 343、`death` Tick 397；两名玩家均进入 `contributors` |
| Boss 打击感 | 客户端 `feel`：hitstop 11/9、trails 12/12、impacts 12/12、afterimages 14/12、spatial_audio 18/24；trails 延迟记录 12 条/客户端 |
| Boss 渲染帧时（共享 Xvfb llvmpipe） | A：123 帧，avg 14.0 fps，P50/P95/P99 67.55/103.50/141.67 ms，峰值 557 draw calls / 142,054 图元 / 1,085 objects；B：132 帧，avg 15.3 fps，P50/P95/P99 60.41/94.13/141.49 ms，峰值 555 calls / 140,752 图元 / 1,069 objects |
| PvP 自由 PK | 双方切换纷争；开放 PK 命中 92（非暴击），目标 HP 214→90，受击方观察到同 Tick/来源事件 |
| PvP 决斗 | `duel` 邀请/接受成功；普攻击杀（`death` Tick 597），`finished` 事件 `reason="finished"`、来源为胜者、目标为败者；PvP 两人 `feel` 记录 combo_actions `attack_combo_a`、trails 2、hitstop 2/3、impacts 3、spatial_audio 4/5 |
| 复活与 `revive` | 败者 `ticks_dead=59`，Tick 656 `respawn`；复活后快照/动作校验 `current_action="revive"`、`asset_id="asset.waywatcher_female"`（或对方男/女角色对应值） |
| PvP 渲染帧时（共享 Xvfb llvmpipe） | A：64 帧 avg 14.6 fps，P50/P95/P99 57.77/140.93/146.13 ms，峰值 545 calls/130,220 图元；B：115 帧 avg 16.7 fps，P50/P95/P99 51.75/128.83/143.61 ms，峰值 548 calls/130,896 图元 |
| 证据 | 22 张 960×540 截图：Boss 每客户端 5 张（start/telegraph/interrupt/enrage/death），PvP A 6 张（start/pk/free_hit/duel_start/hit/duel_finished），PvP B 6 张（start/pk/free_hit/duel_start/death/respawn），见 [versus/shots/](warrior-battlefield/versus/shots/) |

## 7. 主流程端到端回归（`tools/warrior/check.py`）

**PASS 136.2 s**：初始 121.8 s、PostgreSQL JSONB 持久化断言 PASS、SIGTERM 重启恢复 7.2 s、低档画质 pass；21 张标准（17 初始 + 4 恢复）+ 4 张低档 960×540 截图，记录于 [warrior-battlefield/e2e/](warrior-battlefield/e2e/)。

- **既有技能/成长断言保持**：Lv5、XP 118、金币 24、月华 2、技能点 3、9 技能已学、战意攻击 92↔102；半月 85、刺杀 105、攻杀触发 35、冲撞 73/眩晕 20 Tick/打断、烈火引爆 77/溅射 46、开天 220/破甲 160 Tick/追击 174=预期、逐日 255/日灼 140 Tick/焰轮追击 182=预期；真实网络缓冲：半月起手 Tick 671、命中 684、缓冲刺杀起手 687（命中+3 Tick，节省 2 Tick）；三连击记录 `attack_combo_a/b/c`。
- **打击感计数**：`hitstop=68`、`trails=40`、`impacts=42`、`afterimages=23`、`spatial_audio=19`、`combo_actions` 含 a/b/c、`skill_actions` 覆盖 10 主动技能；25 条音频历史含全部 `warrior_*`。
- **性能（Mesa llvmpipe 软件光栅，非真机）**：初始世界 1,820 帧，平均 18.4 fps，P50/P95/P99 **51.52/72.22/107.80 ms**，峰值 **615 draw calls / 141,957 图元 / 1,238 objects**；静态内存 172,409,962 B，峰值 213,953,801 B；纹理/视频内存 36,680,528 / 46,647,732 B。恢复短采样 65 帧 P50/P95 50.11/131.53 ms（峰值 990 calls，受面板/切场景瞬态影响）；低档短采样 85 帧平均 30.4 fps、P50/P95/P99 22.22/117.92/133.95 ms、峰值 521 calls（仅恢复/城市短采样，非野外持续战斗结论）。

## 8. 回归测试结果

| 套件 | 命令 / 范围 | 结果 |
| --- | --- | --- |
| 资产构建与发布 | `make phase2-assets` | **PASS**（73 assets，内容 `e1be5eec12a4`，textures 77,247 ms / generate 107,038 ms / validate 3,123 ms） |
| 资产管线测试 | `make phase2-asset-test`（`unittest discover -s tools/asset_pipeline`，37 项） | **PASS**（530.255 s；首轮发现测试代码自身 `character` 未定义与 staging 路径错误，修复后全量重跑通过） |
| 内容/音频管线 | `make content-test` | **PASS**（内容 62 项 161.367 s + 音频 7 项 3.594 s） |
| Go 全量 / `vet` / `-race` | `make server-check`；另 `go test ./... -count=1`（4.272 s）与 `go test -race ./... -count=1`（7.702 s） | **PASS** |
| Go 体型专项 | `go test ./... -run 'TestBody'` / `accounts` 集成 | **PASS**（非法 `invalid_body` 400、创建/列表/进入/欢迎/成长 female 持久化） |
| 客户端无头冒烟 | `phase0`、`character_panel`、`warrior_panel`、`combat_feel`、`assets`、`maps`、`touch_move`、`mobile_entry`、`world_connection`、`realm_entry`、`combat_hud` | **全部 PASS**（含女性 GLB/25 片段、体型选择默认/切换/错误文案、远程 female 简版/完整 growth 解析与非法拒绝） |
| 主流程 E2E | `tools/warrior/check.py`（真实 PostgreSQL 16 + Go + Godot） | **PASS 136.2 s**（见第 7 节） |
| Boss/PvP 双客户端 E2E | `tools/warrior/versus_check.py`（`make warrior-versus-e2e`） | **PASS 34.81 s**（见第 6 节） |
| 角色系统回归 | `tools/character/check.py`（真实 PostgreSQL 16 + Go + Godot） | **PASS 93.47 s**（初始 75.6 s、PostgreSQL 持久化断言、重启恢复 8.9 s、低档 pass；面板 P95 79.17 ms、峰值 615 draw calls；验证默认男性/入口/面板预览不受 `body` 迁移影响） |
| 战士专项入口 | `make warrior-check` | **PASS**（角色内容 4 项、Go `TestWarrior*`、无头 `combat_feel_smoke`；本机缺 `rg`，临时 PATH `grep -En` shim 运行 `godot-check.sh`） |

**本轮未重跑**：`make check` 全量门禁、装备/背包/第一大陆 e2e、64 会话世界负载、真机/真实网络与音视频人工评审；低档野外持续战斗帧时与大团战动作密度压力测试仍待补。

## 9. 验收中修复的问题

1. **女性动作重定向初始误差**：直接复制源旋转在比例不同的骨盆/躯干上会产生位置漂移 → 改为骨架空间增量 + 父级世界矩阵反解局部旋转并缩放髋位移，加入逐片段数值回检，超 `2e-3` 失败。
2. **GDScript 类型推断**：`var heavy := ...` 与字典推导在 Godot 4.7 解析失败 → 显式 `var heavy: bool`、以 `_pick` 辅助替换，两个客户端脚本均可无错运行。
3. **主线 E2E 路线卡死**：`_walk_route` 在灰烬路猎犬站位圈和主城喷泉边缘以 0.42 s 交替左右横移导致原地往返、14 s 超时并连带击杀太阳追击目标失败 → 改为 1 s 持续侧移 + 0.55 s 前探、每 0.5 s 独立进度检查，既解开站位圈又防止绕喷泉打转；同时修复进度分支未重置 `progress_check` 导致每 0.5 s 触发侧移的问题。未放宽任何产品断言。
4. **测试夹具错误**：`test_catalog.py` 引用未定义 `character` 并把字典 `client` 当路径；修正为男性条目与 `staging/glb` 路径后全量通过。
5. **Versus 复活断言**：在 PvP 复活等待后补充快照 `current_action == "revive"` 断言，重跑通过。

## 10. 完成定义（DoD）对照与缺口

| 要求 | 状态 | 证据 |
| --- | --- | --- |
| 女性骨架接入正式资产/世界，保留装备挂点与外显 | 完成（同拓扑双体型） | `asset.waywatcher_female`、25 片段、挂点/附件契约测试、双客户端截图与预览 |
| 动作重定向 | 完成 | Blender 姿态矩阵增量重定向 + 回检、男/女 25 片段接触表 |
| 完整 locomotion/动作状态机（idle/combat_idle/walk/run/turn/attack/cast/hit/knockback/stun/death/revive） | 完成（客户端表现层） | 25 片段与循环/一次性模式、`combat_stage.gd` 状态机、`combat_feel_smoke.gd`、E2E `revive`/连击/技能动作断言 |
| 角色创建体型选择与持久化 | 完成 | Schema v9 迁移、`body` API/快照严格解析、入口 UI、Go/客户端/真实 PostgreSQL 测试 |
| 单怪/群怪/Boss/PvP 真实玩法验收 | 完成（Boss 双人 + PvP 双客户端 + 主流程群怪/单体） | 第 6/7 节 E2E 回执与截图 |
| 打击感表现与低档降级 | 维持完成 | 第 6/7 节 `feel` 计数、击打特效预览、低档 pass |
| 回归与证据归档 | 完成（见第 8 节） | 内容/音频/Go/无头冒烟/资产/角色回归、`warrior-battlefield/` |

**仍未完成 / 外部验收：**

- **独立女性骨架与 Quaternius 71 骨骼原型**：女性仍为同拓扑 24 骨骼 + 真实重定向，不是独立女性骨架；CC0 Quaternius 原型仍未接入正式世界。
- **动作深度**：无根运动、自由连段取消到闪避/移动、长按蓄力、逐武器独立动作集、IK/AnimationTree；拖尾仍为参数化几何而非逐骨骼武器轨迹采样；怪物没有独立受击/硬直动作集（仅 `hit` 片段复用）。
- **场景覆盖**：Boss 验收为双人 ash_hound_alpha，不是 6–24 人团战/全部 10 个 Boss 的动作密度压力；PvP 为 1v1 走廊开放 PK + 决斗，不含大规模红名混战；低档野外持续战斗帧时、真实 WSS/移动网络延迟与掉包、真机触控/帧时/发热/PSS 待外部采集。
- **人工评审**：动作质量、男女比例/美术风格统一、音频空间听感、视频录制与产品负责人验收待外部评审。

## 11. 复现命令

```sh
cd /data/nlp/ligen/mini-legend
# 资产/内容重建与导入（约 3 min）
make phase2-assets
/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 --headless --path apps/client --import
# 服务端编译（Schema v9 由启动时迁移执行）
make server-build
# 战士专项与无头契约
GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 make warrior-check
# 主流程 E2E（约 136 s）
xvfb-run -a -s '-screen 0 1280x720x24' .venv/bin/python tools/warrior/check.py \
  --godot /tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 --project apps/client \
  --server build/bin/mini-legend-server --content build/server-content/maps.json --output build/warrior-action
# 双客户端 Boss / PvP E2E（约 35 s）
GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 make warrior-versus-e2e
# 男女动作审阅图
GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 make warrior-animation-preview
# 回归
make phase2-asset-test content-test server-check
tools/character/check.py --godot /tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 \
  --project apps/client --server build/bin/mini-legend-server \
  --content build/server-content/maps.json --output build/character-e2e-body
```

注：本机没有独立 `rg`，`godot-check.sh` 的回归通过临时 PATH 的 `grep -En` 兼容 shim 运行，未改包装脚本。
