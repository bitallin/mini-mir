# 角色面板与角色系统实现与验收

**日期：** 2026-12-23 · **状态：** 规划内工程与端到端验收通过；真机、真实网络与人工美术/体验评审待外部采集；产品负责人验收待确认
[角色设计](../design/features/character/design.md) · [ADR-015](../decisions/README.md) · [UI 规范](../design/UI_UX_DESIGN.md) · [背包实现与验收](INVENTORY_SYSTEM.md) · [装备实现与验收](EQUIPMENT_SYSTEM.md)

## 1. 交付摘要

在既有 Go 1.27.5 权威服务端、协议 2、PostgreSQL 16 Schema v8 与 Godot 4.7.2 管线上，把单页“行囊 · 角色”升级为统一多页签 **Character Panel（角色面板）**，并补齐角色系统闭环：

- **统一入口与五页签**：`装备 / 状态 / 属性 / 技能 / 成长`，成长内再分 `天赋 / 称号 / 时装 / 神器`；共享标题“角 色”、主/二级页签、货币/容量条、扩与关闭按钮，桌面 `B`/顶部导航与移动触控均可进入；打开时拦截移动与战斗输入。
- **装备**：保留既有三栏工作流（3D SubViewport 实时预览、外显预览、11 槽纸娃娃、9×4 分页行囊、详情/并排对比/词缀/强化/套装/回收/拆分/丢弃），并让时装幻化在预览与世界外显中真实生效。
- **状态**：角色名/等级/经验/生命/魔法、称号、盟约行会（身份+福利来源）、位置与 PK 状态（和平/纷争、PK 值、安全区/野外/决斗/阵亡）、Buff/Debuff 列表（图标、类别文字、剩余秒数实时刷新、效果说明、空态提示）。
- **属性**：6 组（基础/攻击/生存/特殊/元素/对抗 PvE·PvP）覆盖 23 个有效属性键；派生 `damage_reduction = round(100 × 防御 / (100 + 防御))`；选中任意属性查看按来源分项（基础/等级/装备/强化/词缀/套装/被动/天赋/增益/行会）、实际生效值与公式说明；服务端 `character.go` 为唯一聚合与结算入口，战斗、面板、HUD 与测试共用。
- **技能**：主动/被动列表、等级、学习与升级（技能点+金币）、效果/冷却/魔法消耗/元素/范围、4 格快捷栏配置；HUD 四技能弧直接读取快捷栏并显示图标/名称/冷却/魔法，`Q / 1 / 2 / 3` 与点击施放均由服务端校验；被动不能装配、未学习/冷却/蓝不足/已冷却等拒绝明确。
- **成长**：
  - **天赋**：3 分支 9 节点、前置依赖、等级对应天赋点（每级 1 点）、花费 80 金币两步重置并清空，再次学习即时回写属性。
  - **称号**：6 个称号，条件 `always / level / quest` 数据驱动；升级与任务完成时服务端和解并发送解锁事件，`select_title` 切换，锁定称号拒绝 `title_locked`。
  - **时装**：按槽位用已拥有的装备定义覆盖外观（不改属性），`fashion` 应用/清除、`fashion_show` 显示时装或装备，服务端解析外观后同步到本人/远端外显与预览。
  - **神器**：`artifact.moon_heart`（Lv.2 解锁，90 s 冷却）绝境保命：致命伤害时保留 1 点生命，冷却持久化；面板显示解锁进度、效果与剩余冷却。
- **战斗与系统联动**：魔法资源与回复（每 20 Tick +2）、冷却缩减（最低 10 Tick）、攻速缩短挥击、移速、吸血、经验加成、PvE/PvP 增伤与减伤、元素抗性、暴击、Buff/Debuff 持续 Tick（同名刷新、死亡清除、治疗师祝福、怪物命中减益）、PK 模式与纷争值（非决斗击杀 +10、按 Tick 衰减）、行会加入/退出（安全区校验与加成生效）。
- **服务端与持久化**：全部新动作 `learn_skill / upgrade_skill / assign_skill / select_title / learn_talent / reset_talent / fashion / fashion_show / guild / pk / artifact` 使用严格字段闭包校验，非法形态整包拒绝；新状态写入既有 `characters.progress_state` / `combat_state` JSONB（无 SQL 迁移），严格恢复并兼容旧档；断线/重启后技能、快捷栏、称号、天赋、时装、行会、PK、神器、货币与装备完整恢复。
- **内容与表现**：新增 `character.schema.json`、`content/character/core.json`、4 个技能与 4 个 Buff/Debuff、6 称号、9 天赋节点、2 盟约、1 神器；怪物补充元素与 `on_hit_buff`；`build_maps.py --character` 输出客户端公开/服务端权威双视图并纳入内容指纹；确定性生成 29 个原创 SVG 图标；复用既有 26 条程序化运行音频并按事件映射。

## 2. 主要文件

| 层 | 文件 |
| --- | --- |
| Schema 与内容 | `shared/schemas/character.schema.json`、`shared/schemas/skill.schema.json`、`shared/schemas/monster.schema.json`、`content/character/core.json`、`content/skills/{flame_wheel,iron_vow,ember_heart,moon_cleave,night_instinct}.json`、`content/monsters/{frost_raven,magma_imp,void_crawler}.json` |
| 内容工具 | `tools/content_pipeline/build_maps.py`（`--character` 双视图与指纹）、`continent_content.py`、`character_icons.py`（29 个确定性 SVG）、`test_character_content.py`（4 项）、`apps/client/combat/icons/character/*.svg` |
| 服务端 | `apps/server/character.go`（规则/属性/技能/Buff/称号/天赋/公式）、`character_actions.go`、`character_progress.go`、`combat.go`、`growth.go`、`world.go`、`world_socket.go`、`quest.go`、`automation.go`、`character_test.go`（9 个测试函数） |
| 客户端 | `apps/client/combat/character_panel.gd`（各页签）、`combat_bag.gd`（面板宿主/装备页）、`combat_hud.gd`（快捷栏/魔法/Buff/称号行会 PK/神器冷却）、`combat_stage.gd`、`combat_ui.gd`、`world/online_world.gd`、`networking/world_connection.gd` |
| 验收工具 | `apps/client/tests/character_smoke.gd`（真实端到端）、`character_panel_smoke.gd`（无头全页签）、`world_connection_smoke.gd`（协议严格校验）、`tools/character/check.py`（PostgreSQL + Go + Godot + 重启/低档）、`Makefile`（`character-e2e` / `character-check`） |

## 3. 验收环境与命令

环境：Linux `3.10.0-1160.95.1.el7.x86_64`（128 逻辑 CPU），Python 3.11.15，Godot 4.7.2.stable.official.ed1daf0bf（Xvfb `:99` + `gl_compatibility` + OpenGL 4.5 Compatibility，Mesa llvmpipe LLVM 12.0.0 软件光栅），Go 1.27.5，PostgreSQL 16.16（`postgres:16` 临时容器）；客户端逻辑分辨率 960×540。本切片未调用 Blender，图标均为仓库内确定性 SVG。

| 命令 | 结果 |
| --- | --- |
| `.venv/bin/python tools/content_pipeline/build_maps.py shared/schemas/map.schema.json content/maps build/content-manifests apps/client/assets/generated apps/client/generated/maps.json build/server-content/maps.json --combat content/combat --monsters content/monsters --items content/items --growth content/growth --affixes content/affixes --skills content/skills --npcs content/npcs --quests content/quests --portals content/portals --events content/events --character content/character` | **PASS**：双端内容版本 `1fefb605b177cb9c731edebf18f7fd0ed64715eb1ed27e35c5f0d1a71b744222`，客户端/服务端 `maps.json` 一致（直接调用编译器，避免 `make content` 触发全量 Blender 资产重建） |
| `.venv/bin/python -m unittest discover -s tools/content_pipeline` | **PASS**：62 项（155.204 s），含 `test_character_content.py` 4 项（目录确定性/完整性、29 图标可复现与引用闭合、怪物元素/命中减益、非法技能与引用拒绝） |
| `cd apps/server && GOTOOLCHAIN=go1.27.5 go test ./... -count=1 && go vet ./...` | **PASS**（4.231 s）；`go test -race ./... -count=1` 另跑 **PASS**（7.578 s）；`-run 'TestCharacter'` 9 个测试通过 |
| Godot 无头 `phase0_smoke` / `assets_smoke` / `maps_smoke` / `touch_move_smoke` / `mobile_entry_smoke` / `world_connection_smoke` / `realm_entry_smoke` / `character_panel_smoke` / `combat_hud_smoke` | **全部 PASS**；`world_connection_smoke` 覆盖新增快照/14 类事件合法解析、约 36 组畸形输入拒绝与本地动作队列校验；`character_panel_smoke` 加载真实编译 bundle，遍历 5 主页签与 4 成长子页 |
| `rm -rf build/character && mkdir -p build/character && xvfb-run -a -s '-screen 0 1280x720x24' .venv/bin/python tools/character/check.py --godot /tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 --project apps/client --server build/bin/mini-legend-server --content build/server-content/maps.json --output build/character` | **PASS 85.16 s**：初始流程 68.3 s（面板帧 P95 67.56 ms、峰值 615 draw calls）、PostgreSQL 持久化断言 PASS、SIGTERM 重启恢复 8.4 s、低档画质恢复 PASS；标准 27 张 + 恢复 10 张 + 低档 10 张 960×540 截图 |

> 说明：`make character-e2e` 入口依赖 `client-import`→`content`，会触发全量 Blender 资产管线，故本轮用与脚本参数等价的直接命令取得证据；`make character-check` 组合角色内容测试与 Go `TestCharacter` 用例。

## 4. 端到端实测（真实 Go + PostgreSQL 16 + Godot）

### 4.1 初始流程：装备、背包联动、技能与战斗

1. 新账号注册/登录进入 `map.embermoon_city`，校验初始角色：Lv.1、XP 0、HP 120、MP 60、攻击 60、初始技能 `flame_wheel Lv.1`、初始称号 `title.night_watch`、快捷栏 `[flame_wheel, "", "", ""]`、初始武器 `starter`、和平模式、无行会/天赋/时装/神器。
2. 与军需官交谈领取补给（15 个行囊条目），打开角色面板进入装备页：选中胸甲与已穿戴武器对比，穿戴 `kit.1` 烬皮胸甲后预览与世界外显、生命/防御与属性明细同步，卸下再复查；通过 `request_salvage` 回收 `kit.2..kit.10` 共 9 件，得到金币 144、月华 2、余烬尘与月银碎片，行囊剩 7 条目（使用札记前）。
3. 使用守夜札记升至 Lv.2（XP 60/100）：`growth` 事件 `level=2`、最大魔法 70、技能点 2、天赋点 2、神器 `artifact.moon_heart` 解锁事件；重新穿戴胸甲后最大生命 152。
4. 技能页：学习被动 `iron_vow`（30 金币）、升级 `flame_wheel` 到 Lv.2（30 金币）、把 `iron_vow` 装配到快捷栏槽 1；尝试把被动放入快捷栏被服务端拒绝并出现 toast。配置后快捷栏为 `[flame_wheel, iron_vow, "", ""]`。
5. 经传送门进入野外，在安全区外尝试加入盟约被拒绝 `not_in_safe_zone`。锁定最近怪物后按 `1` 施放 `iron_vow`：收到 `buff` 事件 `buff.iron_vow` 200 Tick、魔法下降、防御 16（含增益分项）；等待本次挥击恢复结束后按 `Q` 施放 `flame_wheel`：`skill_swing` 与 `hit` 均为 112、触发 `buff.ember_afterglow` 120 Tick、魔法下降、冷却写入 `skill_cds`、HUD `self_skill_cds/self_mp` 同步；冷却期间再次请求被服务端拒绝 `cooldown`。
6. 击杀 2 只灰烬猎犬升至 Lv.3（XP 8/150）：获得 3 个天赋点、称号 `title.ash_road_walker` 解锁事件、最大魔法 80；野外阶段捕获 `levelup` 音频历史。

### 4.2 回城：状态、成长与属性闭环

1. 野外受伤后回到余烬月城找治疗师 Sera 治疗：收到 `heal` 与 `buff` 事件 `buff.moon_blessing` 600 Tick（`source=NPC_HEALER`、`target=自己`）；状态页显示剩余秒数、效果说明与增益样式。
2. 状态页在安全区加入盟约 `guild.nightwatch`（`guild` 事件 `joined`，属性明细出现行会分项：霜抗/影抗 +10、PvE 减伤 +5 等），切换 PK 模式为 `free`（`pk` 事件，`mode=free`、`pk_value=0`），并抓取 Buff/盟约/PK 同屏截图。
3. 成长-称号：选择已解锁的 `ash_road_walker`（`title` 事件 `selected`，HUD 称号同步）；尝试选择未解锁的 `moon_warden` 被拒绝 `title_locked`（保留拒绝对话 toast 截图）。
4. 成长-时装：为 `armor` 槽应用已拥有外观 `item.ashhide_vest`（`fashion` 事件 `applied`），切换显示时装/显示装备（`fashion_show` `enabled=false/true`），预览与快照外观同步。
5. 成长-神器：装备 `artifact.moon_heart`（`artifact` 事件 `equipped`）。
6. 属性页：遍历 6 个分组；选中派生 `damage_reduction` 与元素分组截图；断言服务端快照 `stats`、客户端镜像、`breakdown` 各项和与 `damage_reduction` 公式一致（防御 4 → 减伤 4%）。
7. 成长-天赋：学习 `talent.keen_edge`（`talent` 事件 `rank=1`、点数 3→2、攻击 +4）；两步确认重置天赋（`talent` 事件 `reason=reset`、扣 80 金币、点数回到 3、攻击回滚）；重新学习并持久化。
8. 最终截图覆盖技能、状态与世界 HUD；面板/战斗事件期间的 `tap/cancel/ready/enhance/levelup` 音频历史全部命中。

### 4.3 持久化、重启恢复与低档画质

- 服务端 SIGTERM 优雅停机，直接断言 PostgreSQL `characters.progress_state` 与 `combat_state` JSONB：

| 字段 | 断言值 |
| --- | --- |
| 等级 / 经验 | `level=3`, `xp=8` |
| 技能 / 技能点 | `skills={flame_wheel:2, iron_vow:1}`, `skill_points=1` |
| 快捷栏 | `[skill.flame_wheel, skill.iron_vow, "", ""]` |
| 称号 | `titles=[title.ash_road_walker, title.night_watch]`, `title=title.ash_road_walker` |
| 天赋 | `talents={talent.keen_edge:1}`, 点数 2 / 累计 3 |
| 时装 | `fashion={armor: item.ashhide_vest}`, `fashion_show=true` |
| 行会 / PK | `guild=guild.nightwatch`, `pk_mode=free`, `pk_value=0` |
| 神器 | `artifact=artifact.moon_heart` |
| 货币 / 装备 | `currencies={gold:4, moon_essence:2}`, `equipment={weapon:starter, armor:kit.1}` |
| 行囊 | 6 条目；余烬尘 ×16、月银碎片 ×2、药剂/强效药剂保留；守夜札记与回收装备已移除 |
| 补给标记 | `supply_kit_granted=true` |

- 重启服务端后新 Godot 进程同账号进入：恢复野外入口/城市与世界外显（`asset.gear_ash_vest`），依次打开装备/状态/属性/技能/天赋/称号/时装/神器 8 个页签并截图（`31`–`38`），快捷栏、Buff、称号、行会、PK、神器冷却、货币、装备与行囊均与数据库一致；关闭面板回到世界（`39`）。
- 低档画质（`--quality=low`）恢复同一状态并通过截图校验，信息与角标完整。

### 4.4 性能与内存（Xvfb 960×540，gl_compatibility，Mesa llvmpipe 软件光栅）

| 阶段 | 帧数 | P50 / P95 / P99 (ms) | 峰值 draw calls | 峰值图元 | 峰值 objects | 静态内存峰值 |
| --- | --- | --- | --- | --- | --- | --- |
| 初始全流程（世界+面板+野外） | 1262 | 48.12 / 67.56 / 109.44（均 50.39，最大 149.47，均 19.8 fps） | 615 | 130,307 | 1109 | 211,621,534 B（约 202 MiB） |
| 重启恢复（标准） | 87 | 56.62 / 123.27 / 143.78（均 55.43，最大 146.45，均 18.0 fps） | 1017* | 105,838 | 1193 | 172,278,956 B |
| 重启恢复（低档） | 109 | 27.84 / 126.38 / 143.29（均 38.2，最大 145.25，均 26.2 fps） | 969* | 68,765 | 1145 | 172,255,414 B |

\* 恢复/低档峰值出现在面板与 3D SubViewport 预览首次创建帧；稳态截图的 draw calls：装备页 294–327、技能页 179–181、状态/属性/称号/时装/天赋/神器页 133–192、野外战斗 156/174、城市世界 132–134。初始全程静态内存 171.7 MB、纹理 34.2 MB、显存 43.4 MB（低档纹理 25.3 MB/显存 34.5 MB）。以上为本地软件光栅基线，非真机/真实 GPU 指标。

### 4.5 截图与视觉复核

- 标准初始 27 张：`docs/reports/character/screenshots/`（`00_city_start`、`01_supply_dialogue`、`02_equipment_panel`、`03_equipment_compare`、`04_equipment_equipped`、`05_equipment_after_salvage`、`06_skills_initial`、`07_skill_iron_vow_detail`、`08_skill_iron_vow_learned`、`09_skills_configured`、`10_world_equipped`、`11_wilds_skills_combat`、`12_wilds_after_combat`、`13_status_buff_guild_pk`、`14_title_equipped`、`15_title_locked_denial`、`16_fashion_applied`、`17_artifact_equipped`、`18_stats_base`、`19_stats_damage_reduction`、`20_stats_elements`、`21_talents_learned`、`22_talent_reset_confirm`、`23_talents_final`、`24_skills_final`、`25_status_final`、`26_world_final`）。
- 重启恢复 10 张：`30_resumed_world` … `39_resumed_world_closed`；低档 10 张：`docs/reports/character/screenshots-low/`；回执 `docs/reports/character/{result.json,summary.json}` 及客户端/服务端日志（原始输出位于 `build/character/`）。
- 逐页视觉复核与迭代修复：
  1. 时装页出现重复空白“恢复装备原外观”行 → 客户端物品目录按 ID 为键且定义未内嵌 `id`，`_owned_defs` 改为深拷贝并回填 `id`。
  2. 称号条件暴露原始任务 ID → `combat_stage.gd`/`online_world.gd` 将全部任务定义传入面板，显示中文任务名；详情仍保留进度。
  3. 天赋前置条件显示原始 `talent.*` ID → 解析为中文显示名并按 36 单位宽度适配。
  4. 神器列表首行与“神器库”标题重叠 → 行起点由 y=104 下移至 y=126。
  5. 技能页快捷栏配置说明与装配按钮/冷却文本重叠 → 标签移至按钮上方合适基线。
  6. 底部 toast 遮挡详情操作按钮且截图杂乱 → 改为面板顶部居中（局部 294,38，348×24）并在除拒绝对话截图外的所有截图前清除瞬时 toast；`15_title_locked_denial` 保留以记录反馈。
  7. 前夕检查修复：火焰轮等伤害技能附带的自 buff 在命中后不再丢失（`resolveSkillSwing` 结算伤害后应用 `SelfBuff`，并补 Go 断言）。
- 复核结论：标准与低档、恢复状态下 5 主页签与 4 成长子页均无裁切/重叠/溢出；品质/类别/禁用/选中状态不只靠颜色；快捷栏图标、冷却与魔法条、状态 Buff 剩余秒数、属性来源明细、称号/天赋中文条件、时装幻化行与神器库均清晰可读。

## 5. 验收对照

| 需求 | 状态 | 证据 |
| --- | --- | --- |
| 统一入口与五页签 + 成长四子页 | 完成 | `character_panel_smoke` 全页签遍历；e2e 初始/恢复各页签截图；共享标题/页签/货币/容量条/关闭适配 |
| 装备（3D 预览、11 槽、外显、品质、强化、套装、穿卸、对比、联动背包） | 完成 | 复用并保留装备/背包 e2e；本轮 `02`–`05` 对比/穿戴/回收，恢复 `31` 装备页，世界外显 `asset.gear_ash_vest` |
| 状态（基础信息、等级经验、生命魔法、称号、行会、PK、Buff/Debuff 时长与说明） | 完成 | `13`/`25` 状态页含 `moon_blessing` 600 Tick 与盟约/PK；`14` 称号切换；`15` 锁定拒绝；持久化字段断言 |
| 属性（6 组 23 键、派生减伤、来源明细、实际生效） | 完成 | `18`/`19`/`20` 属性分组与减伤/元素明细；e2e 逐项校验快照、分项和、公式与战斗/天赋/行会/Buff 生效；Go `TestCharacterStatsBreakdownEquipmentAndPassive` 等 |
| 技能（主动/被动、学习升级、效果/冷却/消耗、快捷栏、联动 HUD） | 完成 | `06`–`09`/`24` 技能页；`11` 野外 HUD 快捷栏/冷却/魔法；`iron_vow` 200 Tick 增益、`flame_wheel` 112 伤害与 `ember_afterglow` 120 Tick、冷却拒绝与 `cooldown` 拒绝均已断言 |
| 成长扩展（天赋/称号/时装/神器层级、区分装备/外观/独立养成） | 完成 | `21`–`23` 天赋学习/两步重置/回写；`14`/`15` 称号；`16` 时装幻化与显隐；`17` 神器；恢复 `35`–`38` 全量持久化 |
| 服务端权威、数据驱动、解耦、单一来源 | 完成 | `character.go` 唯一属性聚合/公式入口；新内容 Schema/引用校验与双视图；协议 2 加法严格校验 |
| 异常路径与持久化/重连恢复 | 完成 | 服务端拒绝：被动装配、冷却中、安全区外入会、锁定称号；畸形快照/事件/动作 36+ 负例；SIGTERM→PostgreSQL JSONB 断言→重启完整恢复→低档恢复 |
| 移动适配、性能与音频 | 部分完成 | 960×540 标准/低档安全区适配、帧时/内存/draw calls 记录；`tap/cancel/ready/enhance/levelup` 音频命中；真机触控/发热与多分辨率矩阵属外部验收/后续 |
| 运行应用截图审查并迭代 | 完成 | 37 张标准/恢复 + 10 张低档截图，逐轮修复 7 项视觉/交互问题（见 4.5） |

## 6. 已知缺口与下一步

1. **外部验收**：真机触控命中/帧时/发热/PSS、真实 WSS/移动网络、人工美术与声画评审、5 位首次体验者与产品负责人验收待外部采集；本报告仅证明本地可复现工程与端到端行为。角色页当前仅在 960×540 标准与低档下截图核对（背包/装备既有 5 分辨率矩阵不覆盖新增页签），多分辨率视觉矩阵可作为后续补测。
2. **时装外观资源**：机制（按槽位覆盖定义、不影响属性、服务端解析后同步本人/远端/预览、`fashion_show`）已完整实现与持久化，但当前内容每槽已拥有外观多为同一装备资产，实际视觉变化有限；需补充更多外观资产后做美术与体验评审。
3. **经典服/高级规则覆盖边界**：`debuff.frostbite`（霜鸦命中）、自由 PK 击杀 +10 纷争值与衰减、神器绝境保命触发与 90 s 冷却、任务条件称号解锁、吸血/暴击/元素抗性/冷却缩减极值等由 Go 集成测试与内容校验覆盖；单客户端 e2e 只验证了状态切换/装备/持久化与可见部分，未做双客户端 PK 击杀或濒死触发 e2e。
4. **调研来源**：本环境 WebSearch 无返回、WebFetch 被网络策略阻断，设计调研基于品类结构归纳与仓库既有设计并在设计文档注明，未在线抓取原文，不复制外部素材/代码。
5. **范围外后续**：玩家自建行会/聊天/排行/领地、交易/仓库/拍卖、宝石/符文/洗练、更多职业与技能树、时装商城与付费外观、多 Buff 叠层/驱散/周期伤害按设计第 9 节边界延后；Weak network/网络抖动专项与 200/300 格满载压力仍待补。

## 7. 证据路径

- 端到端：`build/character/result.json`、`summary.json`、`client-initial.json/.log`、`client-resume.json/.log`、`client-low.json/.log`、`server.log`、`initial/`、`resume/`、`low/`、`shots/`（27）、`shots-low/`（10）；归档副本 `docs/reports/character/result.json`、`summary.json`、`screenshots/`（27）、`screenshots-low/`（10）、客户端与服务端日志。
- 设计与决策：`docs/design/features/character/design.md`、`docs/decisions/README.md`（ADR-015）、`docs/architecture/NETWORK_ARCHITECTURE.md`、`docs/production/CONTENT_PIPELINE.md`、`docs/design/UI_UX_DESIGN.md`。
