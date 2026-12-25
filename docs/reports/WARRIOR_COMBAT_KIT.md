# 战士职业技能体系（Warrior Class Combat Kit）实现与验收报告

> 2026-12-24 后续归档：本报告第 8/11 节记录的角色复用普攻动画、无每技能独立动作/输入缓冲/3D 拖尾与残影等缺口，已由 [战士动作战斗与打击感实施与验收](WARRIOR_ACTION_COMBAT.md)、[双体型与 Boss/PvP 验收](WARRIOR_RIGS_AND_VERSUS.md)、[ADR-017](../decisions/README.md) 与 [ADR-018](../decisions/README.md) 补齐；对技能数值、协议与既有验收结论不变。

**日期：** 2026-12-24 · **状态：** 规划内工程与本地端到端验收完成；产品负责人验收、真机与人工美术/声画评审待外部采集
**设计：** [战士职业技能体系设计](../design/features/warrior/design.md) · **ADR：** [ADR-016](../decisions/README.md) · **证据目录：** [docs/reports/warrior/](warrior/)

## 1. 交付摘要

在既有 Go 20 Hz 权威服务端、协议 2、PostgreSQL 16 Schema v8 与 Godot 4.7.2 客户端上交付一套可学习、可升级、可配置、可实战的战士战斗套件（13 技能 / 9 状态 / 原创图标 / 程序化技能特效与音效），并保留经典传奇战士的操作记忆点：普攻触发、隔位刺杀、宽弧清群、烈火附刃、冲撞打断、开天重斩与逐日剑气。

- **8 个新增技能**（全部接入正式内容、角色面板、快捷栏、HUD、战斗、持久化）：攻杀剑术、战意、半月弯刀、刺杀剑术、烈火剑法、野蛮冲撞、开天斩、逐日剑法。
- **5 个既有技能**保持数值与旧档兼容并接入统一技能运行时：焰轮斩、月弧斩、守夜壁垒、余烬之心、守夜直觉。
- **13 个新图标**（8 技能 + 5 状态），确定性 SVG，图标总数 42；**13 条新原创程序化 WAV**，音频账本 49 条输出、运行时 39 条片段。
- **服务端权威**：新增 `apps/server/skill_runtime.go` 承载技能几何（扇形/直线/冲刺路径）、隔位/处决/破甲修正、冲刺移动与打断、怪物减益易伤映射、眩晕控制、攻杀触发（含 8 次未触发保底）、烈火附刃引爆与溅射、姿态切换；全部由 Go 判定并随既有 JSONB 检查点持久化（无 SQL 迁移）。
- **客户端表现**：新增 `combat_skill_fx.gd` + `combat_skill_fx.gdshader`（弧形刀光、直线剑芒/火焰波、冲刺车道、爆环、持续光环；普通 alpha 混合保证浅色地面可读）；`combat_stage.gd` 按服务端 `impact_ticks × 0.05 s` 调度命中特效与音效，冲刺/开天/逐日时序与真实判定一致；角色面板技能页双列 13 项全览、开关与快捷栏装配。
- **验收**：`tools/warrior/check.py` 真实 PostgreSQL 16 + Go + Godot 全流程 **PASS 126.19 s**；内容 62 项、音频 7 项、Go 全套 + `vet` + `-race`、客户端 9 项无头冒烟与角色端到端回归全部通过。

## 2. 调研与设计记录

- 本环境 `WebSearch` 对传奇/ Mir2 战士技能与暗黑近战设计查询均返回空结果，`WebFetch` 外部页面被网络策略阻断；未在线抓取原文或引用外部链接。设计依据为经典传奇/沉默版本、暗黑系列与现代 ARPG 的公开品类结构归纳，以及仓库既有设计文档；**未复制任何外部素材、代码、数值表或文本**。
- 设计文档：`docs/design/features/warrior/design.md`（344 行），覆盖定位与循环、13 技能矩阵与逐技能规格、学习/升级成本、数值预算、Buff/Debuff 与联动、视听设计、技术分层、扩展边界与验收指标。
- 架构决策：[ADR-016](../decisions/README.md) 记录数据驱动双视图、`skill_runtime.go` 拆分、协议 2 仅加法、JSONB 无迁移、`impact_ticks` 从施放开始计数、怪物负防御/负抗性映射、普攻致命命中仍触发攻杀/附刃溢出、攻杀保底、程序化图标/音效/特效等选择与取舍。

## 3. 技能矩阵

| 技能 | 类型 | 解锁 | 核心机制（Lv1；每级成长见内容 JSON） | 主要场景 |
| --- | --- | --- | --- | --- |
| 焰轮斩 | 主动·伤害 | Lv1 初始 | 150° 2.4 m 火弧 150%（+15%/级），命中施加余温（攻击 +6、火伤 +10%，6 s） | 清群、起手 |
| 月弧斩 | 主动·伤害 | Lv2 | 130° 2.0 m 暗影弧 115%（+12%/级），16 Tick 快出手 | 补刀 |
| 守夜壁垒 | 主动·增益 | Lv2 | 10 s 防御 +12、受怪减伤 +10%，CD 15 s | 承伤 |
| 余烬之心 | 被动·属性 | Lv1 | 每级生命上限 +14、受怪减伤 +1% | 全场景 |
| 守夜直觉 | 被动·属性 | Lv1 | 每级暴击率 +2%、攻速 +1% | 全场景 |
| 攻杀剑术 | 被动·触发 | Lv1 | 普攻 20%+4%/级 触发额外 35%+7%/级 物理；`pity_misses=8`（连续 8 次未触发后第 9 次必触发） | 普攻循环 |
| 战意 | 主动·开关 | Lv2 | 攻击 +10、攻速 +8%、移速 +4%、防御 -4、受怪减伤 -5%；可随时开关并持久化 | 压制、刷怪 |
| 半月弯刀 | 主动·伤害 | Lv2 | 230° 2.2 m 宽弧 110%+10%/级，MP 8，CD 2 s，施放 18/命中 13 Tick | 清群、团战 |
| 刺杀剑术 | 主动·伤害 | Lv2 | 3.2 m 窄直线 135%+12%/级，50% 破甲，距离 ≥1.8 m 额外 +25%（隔位） | PvP、精英 |
| 烈火剑法 | 主动·蓄力触发 | Lv3 | 5 s 烈焰附刃（火伤 +8%），下一次命中引爆 90%+15%/级 火焰伤害并 1.8 m 60% 溅射 | 爆发窗口 |
| 野蛮冲撞 | 主动·位移控制 | Lv3 | 冲刺至多 3.2 m，80%+8%/级，命中 1.3 m 内目标眩晕 1 s 并打断怪物前摇 | 打断、追击、脱困 |
| 开天斩 | 主动·伤害 | Lv4 | 3.2 m 直线半宽 1.3 m，220%+18%/级，目标 ≤35% 生命额外 +35%，施加 8 s 破甲 | 处决、爆发 |
| 逐日剑法 | 主动·伤害 | Lv5 | 5.0 m 直线半宽 1.2 m，250%+20%/级 火焰，施加 7 s 日灼（防御 -4、火抗 -15%） | 清线、Boss、团战 |

**关键时序约定**：1 Tick = 0.05 s；`impact_ticks` 表示命中发生在施放开始后多少 Tick（不是结束前剩余 Tick），命中延迟 = `impact_ticks × 0.05 s`，剩余 `cast_ticks - impact_ticks` 为后摇。新技能实际配置：半月 18/13、刺杀 14/9、烈火 14/8、冲撞 14/8、开天 26/17、逐日 28/18；冲刺持续 `impact_ticks`（0.4 s，约 8 m/s）以覆盖完整 3.2 m 距离并在终点结算。客户端延迟与面板显示已统一为该约定。

**状态与联动**

| 状态 | 效果 | 来源 |
| --- | --- | --- |
| `buff.fire_blade` | 5 s 火伤 +8%；下一次命中引爆 90%+15%/级 火伤 + 60% 溅射；同名刷新，死亡清除，持久化于 `combat_state.buffs` | 烈火剑法 |
| `buff.battle_trance` | 姿态属性（见上表）；开启态写入 `progress_state.toggles`，跨重启/重连/跨图保留 | 战意 |
| `debuff.armor_break` | 8 s：玩家防御 -10；怪物按负防御映射为受到所有伤害 +10% | 开天斩 |
| `debuff.sun_scorch` | 7 s：玩家防御 -4、火抗 -15%；怪物受到所有伤害 +4%、受到火焰伤害 +15%（合计火伤 +19%） | 逐日剑法 |
| `debuff.stunned` | 1 s：禁止移动/普攻/施法并打断当前挥击/冲刺；怪物转为 1 s 恢复硬直并取消预警，发出 `stun` 事件 | 野蛮冲撞 |

**设计上特别处理的边界**

- 冲刺步进忽略怪物站位圈（`movePlayerAlong` 传入 `nil` 额外圆），否则怪物 1.45–1.6 m 的停步半径会挡住 1.3 m 命中半径；墙体/地形仍阻挡冲刺。
- 普攻基础命中击杀主目标时仍结算攻杀触发与烈火附刃：附刃被消耗并上报溢出 `skill_proc`，仍对 1.8 m 内其他存活敌人溅射；攻杀同样可上报溢出触发事件。
- 攻杀剑术保底：每个触发型被动独立记录连续未触发次数（`fighter.procMisses`，死亡/复活/恢复重置）；连续 8 次未触发后第 9 次必触发并清零，仅削平长空窗，不改变倍率。
- 怪物减益存储于 `combatMonster.buffs`，按 20 Hz 递减，死亡/重生清空；属于战斗实例内存状态，不跨重启持久化（玩家限时 Buff/冷却仍随检查点持久化）。

## 4. 工程改动清单

| 层 | 文件 | 内容 |
| --- | --- | --- |
| Schema/内容 | `shared/schemas/skill.schema.json`、`character.schema.json` | 扩展 `effect`（damage/buff/imbue/dash/toggle）、`shape`（cone/line/dash）、直线/隔位/处决/冲刺/引爆/触发字段与 `proc.pity_misses`（0–20）；`control=stun` 仅限 debuff；`range_m` 上限放宽至 6.0 |
| 内容 | `content/skills/*.json`（新增 8 个）、`content/character/core.json` | 8 个新技能 + 5 个新状态定义；修正新技能 `impact_ticks`；`slaughter_sword` 配置 `pity_misses=8` |
| 内容管线 | `tools/content_pipeline/build_maps.py`、`character_icons.py`、`sync_runtime.py`、`test_character_content.py` | 校验新字段/引用并编译客户端公开 + 服务端权威双视图，纳入内容指纹；确定性生成 13 个新 SVG；同步 13 条运行时音频；测试覆盖 13 技能、保底、图标确定性与非法配置拒绝 |
| 服务端 | `apps/server/skill_runtime.go`（新增，651 行） | 技能几何命中、目标筛选、伤害修正、冲刺/打断、控制、目标减益、攻杀触发与保底、附刃引爆/溅射、姿态切换与事件 |
| 服务端 | `apps/server/character.go`、`character_progress.go`、`combat.go`、`growth.go` | 规则结构与校验、`toggles` 导出/严格恢复、施放状态机与冲刺时长、普攻致命命中仍触发效果、怪物 Buff 递减/易伤结算/清理、`procMisses` 重置 |
| 服务端测试 | `apps/server/warrior_test.go`（811 行） | 11 个 `TestWarrior*`：真实内容校验、攻杀触发与等级缩放、致命普攻附刃/攻杀、8 次保底、战意属性与持久化、半月/刺杀几何、烈火/开天处决、逐日日灼、冲撞冲刺眩晕打断、PvP 破甲/隔位、怪物减益 |
| 客户端表现 | `apps/client/combat/combat_skill_fx.gd`（112 行）、`combat_skill_fx.gdshader`（200 行） | 技能→样式/色板/时长/音效/震屏/火花表；弧形/直线/冲刺/爆环/光环着色器；`low_quality` 关闭噪声细节；小时长与捕获节奏匹配 |
| 客户端舞台/面板/HUD | `combat_stage.gd`、`combat_actor.gd`、`combat_hud.gd`、`combat_bag.gd`、`character_panel.gd`、`combat_audio.gd`、`world_connection.gd` | 按 `impact_ticks×0.05 s` 延迟调度、冲刺车道/前冲、逐日远端爆环、角色前冲/受击后坐、面板双列 13 技能与开关/保底显示、快捷栏开关态、新事件/`toggles` 严格解析与音效映射 |
| 音频 | `production/art/audio/build_sound.py`、`audio.json` + 13 WAV；`apps/client/assets/combat/audio/` | 13 条确定性合成音效并入账本（49 输出）与运行时（39 片段） |
| 验收工具 | `tools/warrior/check.py`（515 行）、`apps/client/tests/warrior_smoke.gd`（2152 行）、`warrior_panel_smoke.gd`（135 行）、`warrior_fx_preview.gd`（98 行）、`world_connection_smoke.gd`、`Makefile` | 全流程 e2e、面板无头冒烟、特效接触表、协议负例回归；`make warrior-check` / `warrior-e2e` / `warrior-fx-preview` 入口 |
| 文档 | `docs/design/features/warrior/design.md`、ADR-016、GAME_DESIGN、UI_UX_DESIGN、NETWORK_ARCHITECTURE、CONTENT_PIPELINE、README、PROJECT_STATUS、ROADMAP、WORKLOG | 设计、协议、内容管线、操作与验收记录 |

## 5. 环境与运行命令

- 环境：Linux 7 内核 3.10.0，128 CPU；Python 3.11.15（`.venv`）；Go 1.27.5（`GOTOOLCHAIN=go1.27.5`）；Godot 4.7.2.stable.official.ed1d0afbf；临时 PostgreSQL 16.16 Docker 容器；渲染为 Xvfb + `gl_compatibility` + Mesa llvmpipe 软件光栅（960×540 截图）。
- 内容编译（最新内容指纹 `302fac9626e8854798ac0b0c07eaedac2537e1079db09e1144aa6952ad603319`）：

```bash
.venv/bin/python tools/content_pipeline/build_maps.py \
  shared/schemas/map.schema.json content/maps build/content-manifests apps/client/assets/generated \
  apps/client/generated/maps.json build/server-content/maps.json \
  --combat content/combat --monsters content/monsters --items content/items --growth content/growth \
  --affixes content/affixes --skills content/skills --npcs content/npcs --quests content/quests \
  --portals content/portals --events content/events --character content/character
.venv/bin/python tools/content_pipeline/sync_runtime.py --repo-root . \
  --target apps/client/assets/combat/audio --manifest apps/client/generated/combat_audio.json
```

- 服务端构建：`cd apps/server && CGO_ENABLED=0 GOTOOLCHAIN=go1.27.5 go build -trimpath -o ../../build/bin/mini-legend-server .`
- 端到端验收（直接调用脚本，复用已编译内容与二进制；完整 `make warrior-e2e` 会先触发全量 `content`/Blender 重建）：

```bash
xvfb-run -a -s '-screen 0 1280x720x24' .venv/bin/python tools/warrior/check.py \
  --godot /tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 \
  --project apps/client --server build/bin/mini-legend-server \
  --content build/server-content/maps.json --output build/warrior
```

- 回归命令：`make warrior-check`（内容 + `TestWarrior*`）、`make warrior-fx-preview`、`go test ./...`/`go vet`/`go test -race ./...`、`.venv/bin/python -m unittest discover -s tools/content_pipeline`、`.venv/bin/python -m unittest discover -s production/art/audio -p 'test_*.py'`、Godot 无头冒烟脚本、`tools/character/check.py` 回归。

## 6. 端到端验收结果

**结果：PASS（126.19 s）**，证据：[result.json](warrior/result.json) / [summary.json](warrior/summary.json)。

| 阶段 | 结果 | 说明 |
| --- | --- | --- |
| 初始流程 | PASS 111.4 s | 真实 UI：领补给 → 回收 9 件得 144 金/2 月华 → 使用守夜札记升至 Lv2 → 面板学习攻杀/战意/半月/刺杀并装配 Q/1/2/3 → 余烬边关野外依次施放战意、半月、刺杀、攻杀（带保底）、冲撞、烈火、开天、逐日 → 回城 |
| PostgreSQL 持久化断言 | PASS | `level=5`、`xp=70`、9 个已学技能、`skill_points=3`、快捷栏 `[flame_wheel, half_moon, pierce_thrust, battle_trance]`、`toggles={battle_trance:true}`、`gold=24`、`moon_essence=2`、装备 `armor=kit.1/weapon=starter`、`map_id=map.embermoon_city`，与数据库 `progress_state` JSONB 一致 |
| 恢复阶段 | PASS 7.0 s | SIGTERM 后重启服务端并重新登录：技能/快捷栏/金币/月华/等级恢复；战意关闭后攻击 102→92、开启后 92→102；截图 30–33 |
| 低档画质 | PASS | `--quality=low`：技能面板与战意开关正常、截图 30–33（`shots-low/`） |

**初始流程逐技能数值回执**（攻击力随等级/战意变化，均与公式一致）：

| 验证项 | 服务端事件回执 |
| --- | --- |
| 战意开关 | 事件 `skill_toggle` 开启/关闭/再开启；面板与快照 `toggles` 同步；攻击值 +10/-10 精确匹配 |
| 半月弯刀 | `swing amount=85`、`hit amount=85`（Lv2 攻击 78 × 110%），命中目标 `actor.ash_road.1` |
| 刺杀剑术 | `swing amount=105`、`hit amount=105`（78 × 135%） |
| 攻杀剑术 | 普通流程 9 次普攻内触发 `skill_proc reason=proc skill=skill.slaughter_sword amount=32` |
| 野蛮冲撞 | 起点 `(-26.34,-8.14)` → 终点 `(-23.16,-8.43)`（位移 ≥3.1 m）；`hit=68`（Lv3 攻击 86 × 80%）；`stun duration_ticks=20` 事件与目标 `actor.ash_road.0` 一致 |
| 烈火剑法 | `buff` 事件与快照出现 `buff.fire_blade`；下一击触发 `skill_proc reason=fire_blade amount=77`（86 × 90%）、`buff consumed`、`hit reason=splash amount=46`（77 × 60%） |
| 开天斩 | `hit amount=206`（Lv4 攻击 94 × 220%）；`buff debuff.armor_break duration_ticks=160`；破甲窗口内追击刺杀 `amount=174` 与预期一致的隔位+破甲增伤（`follow_up_expected=174`） |
| 逐日剑法 | `hit amount=255`（Lv5 攻击 102 × 250%）；`buff debuff.sun_scorch duration_ticks=140`；日灼窗口内焰轮斩 `amount=182` 与预期 `round(102×150%×1.19)=182` 一致 |

**音频触发历史（初始阶段 26 条）**：`step_stone, step_grass, tap, warrior_trance, warning, swing, hurt, hit, warrior_half_moon, death, loot, warrior_pierce, levelup, ready, warrior_charge, warrior_stun, use, warrior_fire_sword, warrior_fire_burst, deny, warrior_sky_cleave, dodge, warrior_flame_wheel, low_life, warrior_slaughter, warrior_sun_chase`。覆盖全部新增技能施放/命中/触发/控制/姿态音效；`check.py` 同时断言关键 `warrior_*` 片段命中。

**性能与资源（Mesa llvmpipe 软件光栅，960×540，非真机基线）**：

| 样本 | 帧数/均值 | P50 / P95 / P99 | 峰值 draw calls / 图元 / objects | 静态内存（峰值） | 纹理 / 视频内存 |
| --- | --- | --- | --- | --- | --- |
| 初始世界全流程 | 1628 帧 / 17.7 fps（平均 56.56 ms，最大 150 ms） | 53.70 / 74.46 / 104.04 ms | 615 / 138,965 / 1,321 | 169,641,291 B（峰值 212,972,241 B） | 35,496,784 / 45,325,672 B |
| 恢复短采样（含面板打开/关闭） | 67 帧 / 19.7 fps（平均 50.82 ms） | 52.58 / 131.89 / 140.18 ms | 990 / 102,074 / 1,179 | 171,044,641 B（峰值 173,394,070 B） | 33,027,074 / 42,190,306 B |
| 低档短采样 | 76 帧 / 25.1 fps（平均 39.80 ms） | 32.88 / 133.33 / 145.41 ms | 937 / 65,263 / 1,126 | 171,019,239 B（峰值 173,368,668 B） | 24,732,674 / 33,896,526 B |

说明：恢复/低档为 67–76 帧的短采样，包含首次面板打开与场景切换瞬间，P95/峰值不代表稳定战斗帧时；初始世界全流程 1628 帧为连续战斗/行走基线，峰值 615 draw calls 与角色面板阶段基线一致，新增技能特效未推高 draw calls 峰值（复用同一地面四边形网格与共享着色器材质）。软件光栅下的绝对帧率不作为真机性能结论。

## 7. 视觉验收证据与评审

**标准截图 20 张（960×540）**：[docs/reports/warrior/screenshots/](warrior/screenshots/)；**低档 4 张**：[screenshots-low/](warrior/screenshots-low/)；**特效接触表 11 例**：[fx-preview/contact.png](warrior/fx-preview/contact.png)（另含单张 PNG）。

| 证据 | 人工检查结论 |
| --- | --- |
| `00_city_start`、`15_city_final`、`30_resumed_world` | 角色/武器/城市与 HUD 正常；战意开启态在角色脚下显示金色光环，恢复后保持 |
| `01_skills_initial` | 技能页 13 项双列一屏全览，未学习/可学习状态、详情数值与消耗、快捷栏 Q/1/2/3 清晰；初始仅 Q 装配焰轮斩 |
| `02_skill_toggle_detail` | 战意详情展示开关类型、姿态效果与「开启姿态」按钮 |
| `03_skill_fire_sword_locked` | 烈火剑法未学习时明确显示「等级不足：需要 Lv.3」与资源红字，无歧义 |
| `04_skills_learned_quickbar` | 4 项已学习技能与 Q/1/2/3 快捷栏装配完成（焰轮、半月、刺杀、战意） |
| `05_trance_on` | 野外开启战意：攻击 78、金色脉冲与脚下光环、浮字「战意·开启」 |
| `06_half_moon_vfx` | 青蓝 230° 新月弧光可辨（从身后延伸至身前），浮字 `-85`；颜色在浅色沙地上可读，较金色/火焰重招更克制 |
| `07_pierce_vfx` | 3.2 m 青蓝直线剑芒由角色指向目标并带亮芯/尖端，浮字 `-105`，击杀反馈与掉落可见 |
| `08_wild_charge_dash` | 冲刺起手沿朝向铺出橙红车道与地表火花，角色处于冲刺中 |
| `09_wild_charge_impact` | 落点橙色冲击爆环、目标「眩晕」浮字与 `-68`，与 1 s 硬直一致 |
| `10_fire_blade_aura` | 附刃期间角色脚下常驻火焰环、增益浮字「获得增益·烈焰附刃」可见 |
| `11_fire_blade_burst` | 半月引爆烈火：火焰爆环 + 青色半月弧叠加，`溅射 -46` 与引爆浮字同时出现 |
| `12_sky_cleave_vfx` | 开天斩金白宽刃光束贯穿目标并带金色落点爆环/火花，目标浮字「破甲」与 `-206` |
| `13_sun_chase_vfx` | 逐日剑法橙色火浪从角色推进至远端爆环，目标浮字「日灼」与 `-255` |
| `14_city_skills_final` | 回城技能页展示已学习的开天斩/逐日剑法、升级所需技能点/金币与「金币不足」禁用原因 |
| `31_resumed_skills`、`32_resumed_toggle_off`、`33_resumed_toggle_on` | 重启恢复后技能/快捷栏/战意开启态保留；关闭战意光环消失并显示「战意·解除」，再开启恢复光环与「战意·开启」 |
| 低档 30–33 | 低档画质下技能面板、战意光环与浮字仍可读，粒子/噪声降级 |

**如实说明**：所有图标为仓库内原创确定性 SVG，音效为 `build_sound.py` 程序化合成（无外部采样/第三方音频库），特效为仓库内原创着色器（未引入外部贴图/粒子资源）；未进行人工美术/音频听感签收与真机截图，接触表与实机截图仅作为技术验收证据。

## 8. 验收中修复的问题

1. **`impact_ticks` 语义不一致**：初版客户端按 `(cast_ticks - impact_ticks) × 0.05` 延迟，服务端按施放后 Tick 结算，且冲刺长度被错误截短；统一为 `impact_ticks × 0.05 s`，修正 6 个新技能内容值与冲刺时长，客户端/Go 测试/设计文档同步。
2. **冲刺被怪物停步圈挡住**：怪物 1.45–1.6 m 停步半径大于冲撞 1.3 m 命中半径，命中前被圆碰撞阻挡 → 冲刺步进忽略怪物站位圈（墙体仍碰撞）。
3. **致命普攻吞掉附刃/攻杀**：基础普攻击杀主目标后提前返回，导致不消耗附刃、不触发攻杀 → 改为始终结算触发，支持溢出事件与对存活邻居溅射，补 Go 测试。
4. **攻杀触发不稳定且测试出现长空窗**：概率触发在验收中多次未出现 → 新增数据驱动 `proc.pity_misses`（攻杀=8）与独立保底计数、面板/详情说明与 Go 测试。
5. **特效在浅色地面泛白/缺失**：加色混合在沙地上过曝、部分特效生命周期过短被快照抖动错过 → 改为亮度驱动透明度的普通 alpha 混合，增强半月/刺杀/逐日/开天/冲撞形态与色板，延长生命周期并修正命中调度与逐日远端爆环延迟、冲刺前冲时序。
6. **验收脚本边界**：回城途中被怪群包围卡位/阵亡 → 测试脚本使用合法技能「野蛮冲撞」脱困（配合治疗与路径点），并补充途中低血喝药、普攻/技能交替与保底流程；所有修复后重跑端到端通过。

## 9. 回归测试结果

| 套件 | 命令/范围 | 结果 |
| --- | --- | --- |
| 内容管线 | `.venv/bin/python -m unittest discover -s tools/content_pipeline` | **62 项 PASS**（160.658 s，含 13 技能/保底/图标确定性/非法配置负例） |
| 音频账本/生成器 | `.venv/bin/python -m unittest discover -s production/art/audio -p 'test_*.py'` | **7 项 PASS**（3.675 s） |
| Go 全量单元/集成 | `cd apps/server && GOTOOLCHAIN=go1.27.5 go test ./... -count=1` | **PASS**（4.307 s；含 11 个 `TestWarrior*` 与全部既有测试） |
| Go `vet` | `GOTOOLCHAIN=go1.27.5 go vet ./...` | **PASS** |
| Go 竞态 | `GOTOOLCHAIN=go1.27.5 go test -race ./... -count=1` | **PASS**（7.779 s） |
| 客户端无头冒烟 | `phase0_smoke`、`character_panel_smoke`、`warrior_panel_smoke`、`assets_smoke`、`maps_smoke`、`touch_move_smoke`、`mobile_entry_smoke`、`world_connection_smoke`、`realm_entry_smoke`、`--quit-after 3` | **全部 PASS** |
| 角色系统端到端回归 | `tools/character/check.py`（真实 PostgreSQL 16 + Go + Godot） | **PASS 86.73 s**（初始 69.3 s、P95 75.52 ms、峰值 615 draw calls、PostgreSQL 断言、恢复 8.8 s、低档 pass） |
| 战士专项 | `make warrior-check` 等价内容测试 + `TestWarrior*` | **PASS** |
| 战士端到端 | `tools/warrior/check.py` | **PASS 126.19 s** |

**本轮未重跑的范围（如实说明）**：未运行 `make check` 全量门禁、`tools/equipment/check.py`、`tools/inventory/check.py`、`tools/first_continent/check.py` 等完整 e2e；未触发全量 `make content`（含 Blender 重建 17 图）。角色面板/行囊/装备共用文件已通过全部 Go 测试、客户端无头冒烟、内容测试与 `character` e2e 回归验证。

## 10. 完成定义（DoD）对照

| 要求 | 状态 | 证据 |
| --- | --- | --- |
| 完整 GDD 先于实现并更新仓库 | 完成 | `docs/design/features/warrior/design.md`、ADR-016、GAME_DESIGN 1.3 节、UI_UX_DESIGN、NETWORK_ARCHITECTURE、CONTENT_PIPELINE |
| 数值与内容配置落地、数据驱动可扩展 | 完成 | 13 `content/skills/*.json` + 9 状态；Schema 校验；双视图 + 指纹；62 项内容测试 |
| 全部技能在正式流程可学习/可用/可成长 | 完成 | 面板学习/升级配置/开关/快捷栏；e2e 学习并实战 Lv1–5 全部 8 新技能；等级缩放与升级成本测试；状态/姿态/快捷栏持久化 |
| 每个技能有区分度高的图标与完整战斗视听反馈 | 完成（工程） | 13 新 SVG；11 例特效接触表；13 条原创 WAV；真实截图 06–13、30–33 与低档；人工美术/听感签收待外部 |
| 范围/方向/时序与权威判定一致 | 完成 | 几何与 `impact_ticks` 对齐；冲刺 3.2 m/0.4 s；破甲/日灼/眩晕/溅射/保底均有 e2e 或 Go 断言 |
| 服务端权威、协议 2 仅加法、无硬编码重复系统 | 完成 | Go 结算全部伤害/状态/位移/触发；复用 `skill` 动作与既有检查点；客户端仅表现与输入 |
| 策略性与组合空间 | 完成 | 隔位刺杀、卡烈火、冲撞打断、破甲/日灼窗口、姿态取舍；联动矩阵与数值预算见设计第 3/6/7 节 |
| 实机运行、自动化与回归无已知阻断 | 完成（本地） | e2e PASS 126.19 s；Go/内容/音频/客户端/角色 e2e 回归通过；未发现阻断缺陷 |
| 证据归档与文档更新 | 完成 | `docs/reports/warrior/`（结果、日志、20 标准 + 4 低档截图、特效接触表）；PROJECT_STATUS/ROADMAP/WORKLOG/README 更新 |
| 真机/人工/产品验收 | 待外部采集 | 见第 11 节缺口 |

## 11. 缺口、限制与下一步

- **外部调研受限**：WebSearch 无返回、WebFetch 被拦截，设计基于品类结构归纳与仓库文档；未使用外部素材，来源与权利记录见设计文档与 `production/art/audio/audio.json`。
- **技能动作资源**：角色复用既有 `attack` 动画（按 `cast_ticks` 调速）叠加程序化前冲/后坐与地面技能特效，未制作每技能独立骨骼动画片段。
- **PvE 怪物数值模型简化**：怪物无基础防御/元素抗性，破甲/日灼映射为易伤百分比；怪物减益不作为持久状态跨重启保存。
- **PvP 覆盖**：破甲/隔位/眩晕打断/玩家防御结算由 Go 集成测试（`TestWarriorPvPArmorBreakAndPierce` 等）覆盖；本轮 e2e 为单客户端对怪物，未跑双客户端 PvP 实机流程。
- **成长上限与平衡**：端到端验证到 Lv5（全部技能 Lv1），技能升级倍率/成本由内容与 Go 测试覆盖；Lv6–10 与多职业对照、Boss 长时战斗数值曲线待实际游玩数据调优。
- **性能与环境**：帧时/内存/draw calls 均为 Xvfb + Mesa llvmpipe 软件光栅基线，非真机/真实 WSS/移动网络；低档短采样包含面板/切场景瞬态。多人团战同屏技能密度与长时内存待后续负载测试。
- **视听人工评审**：图标/特效/程序化合成音效为原创候选，需人工美术/声画评审与真机听感/触控验收；低档下噪声细节关闭但核心范围/颜色保留。
- **下一步**：收集产品负责人验收与真机体验反馈 → 依据实机帧时与战斗数据调优技能倍率/冷却/ MP 与姿态取舍 → 补每技能动作或受击硬直动画、双客户端 PvP/Boss 专项 e2e、更多技能升级配装构筑与平衡验证。

## 12. 如何游玩

1. 启动本地服务端与客户端（参见 [README](../../README.md)）；进入余烬月城后完成军需官补给、回收备用装备并使用守夜札记升至 Lv2。
2. 打开角色面板 →「技能」页：用金币/技能点学习 攻杀剑术、战意、半月弯刀、刺杀剑术（Lv3 解锁烈火剑法/野蛮冲撞，Lv4 开天斩，Lv5 逐日剑法），点击技能查看详情并在下方装配到 Q / 1 / 2 / 3 快捷栏。
3. 出城到余烬边关（传送门）后：`Q/1/2/3` 施放快捷栏战技，普攻攒MP并触发攻杀；被围用半月/焰轮；与精英保持 1.8 m 以上用刺杀，或贴身用开天斩/逐日打爆发；敌人预警时用野蛮冲撞打断并接烈火附刃→开天斩；需要承伤时关闭战意或使用守夜壁垒。
4. 鼠标/触控点击怪物或目标卡锁定目标；摇杆移动与普攻按钮保持原有操作。
5. 复现验收：按第 5 节命令运行 `tools/warrior/check.py` 或 `make warrior-check`、`make warrior-fx-preview`。
