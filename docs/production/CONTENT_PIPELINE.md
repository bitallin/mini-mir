# 内容生产

策划写原始内容定义，程序维护 Schema、游戏机制和编译器，技术美术交付资产注册信息，QA 回归实例及客户端表现。发布负责人审核同版本的两端内容视图与回滚方案。

1. 为每类配置分配 `<kind>.<slug>` 类型化 ContentID。使用英文小写与下划线，显示文案独立，已持久化 ID 不复用。地图、怪物、装备、技能、NPC、任务、活动、地区及区服使用各自的命名空间。
2. 在 `content/` 编写结构化源数据，适用的 JSON Schema 放入 `shared/schemas/`。怪物定义引用属性、AI 类型、掉落表和表现资源。任务配置指定 NPC、区域与奖励，大陆配置指定地图和进入门槛。机制通过已有代码接口扩展。
3. 编译器校验 Schema、重复 ID、引用目标、数据范围、坐标和可达性。装备槽位、属性单位、掉落权重和任务依赖图随着对应领域进入生产时添加具体校验。变更影响现有角色的字段时给出兼容读取和迁移脚本。
4. 将人工定义按白名单输出公开表现数据和权威规则，三方依赖版本进入构建记录。客户端接收显示名、图标、实体呈现 ID 等需要公开的数据。服务器加载出生点、区域边界、数值、掉落表及活动规则。上线迁移与运行兼容通过协议和内容版本握手协调。
5. 预发校验内容版本、脚本迁移与包体。正式切换使用完整的不可变制品。活动窗口、灰度区服、回滚版本和审批记录跟随发布清单。

## Phase 0 可执行样例

`make content` 生成 [标尺资产](../../production/art/fixtures/beacon.json)，校验 [地图定义](../../content/maps/phase0_fixture.json) 和 [Schema](../../shared/schemas/map.schema.json)。编译检查地图 ID 唯一、出生点位于地图中心坐标系内、`interest_radius_m` 为正数、资产引用存在及 GLB 的 SHA-256 匹配。客户端视图进入 `apps/client/generated/maps.json`，服务端视图进入 `build/server-content/maps.json`。内容指纹由两个有序视图及资产哈希计算。测试核对重复 ID、越界、过期清单、权限字段分离与确定性。Godot 烟测通过资产引用对照实际预览，Go 运行时接入编译数据排在 Phase 1。

Schema 版本描述结构兼容性，内容指纹描述同结构中具体内容差异，协议版本描述网络语义。首版地图示例只有单个导出资产注册项。新增资产家族会扩展为经验证的资产目录，并保持客户端绑定格式。

## Phase 2.2–2.4 资产与地图样板（夜幕线）

- 资产：`content/assets/*.json` 注册 9 件夜幕样板（守门人、苔铁叶矛、失落月脊、烬冠月脊、灰烬猎犬、蚀骨守林兽、烬冠领主、断门套件、月脉光柱），由 `shared/schemas/asset.schema.json` 与 `asset-manifest.schema.json` 约束；`production/art/assets/*.json` 保存源参数，`production/art/textures/*.json` 保存 256² albedo+ORM 纹理规格。`tools/asset_pipeline/build.py` 以暂存方式生成、校验并发布 GLB、清单与客户端目录 `apps/client/generated/assets.json`；服务端目录仅保留类别、版本、原点、包围与碰撞代理。
- 地图：`content/maps/nightfall_ashroad.json` 使用 [Schema](../../shared/schemas/map.schema.json) 的可选 `layout` 扩展声明 96 × 72 m 营地到灰烬古道布局（可行走区、阻挡体、锚点、地标、道路、遭遇/BOSS 槽位、遮挡体、路线、小地图、相机策略）与 `scene_glb`；`production/generators/map_scene.py` 从同一布局和 `production/art/maps/nightfall_ashroad.json` 风格参数生成单一 GLB。`tools/content_pipeline/minimap.py` 从编译布局生成同源小地图 PNG。
- 编译：`make content` 从多份资产清单（`build/content-manifests/`）解析引用并校验 SHA-256；客户端视图保留展示字段、`scene`/`scene_sha256` 与 `layout`，服务端视图严格只输出 `bounds_m`、`spawn_xz_m`、`interest_radius_m`。Phase 2 基线使用 `map.phase0_fixture`；Phase 3 起正常联机默认读取 `map.nightfall_ashroad`（`MAP_ID` 可切回 `map.phase0_fixture`），并附带顶层 `combat` 双视图。内容测试共 33 项（含地图布局/小地图与 Phase 3 战斗/音频同步），Go 测试验证编译 bundle 兼容与非法边界拒绝。

## Phase 3 战斗内容与运行时音频（2026-12-19）

- **Schema**：`shared/schemas/monster.schema.json`（怪物 ID `monster.*`、表现资产引用、`stats` 含 `body_radius_m`/`standoff_radius_m` 与 `timings`，无额外属性）与 `shared/schemas/combat.schema.json`（`combat.*`、所在 `map`、玩家切片数值含 `target_select_range_m`、`monster_assets` 资产→怪物 ID 映射）。
- **源数据**：`content/monsters/ash_hound.json`（150 HP / 14 伤害 / 2.25 m/s / 攻击触发 1.6 m / 扇形半径 1.9 m / 玩家避让 1.45 m / 预警 12 Tick / 恢复 14 Tick / 重生 200 Tick）与 `content/monsters/barkkin.json`（300 HP / 26 伤害 / 1.55 m/s / 1.9 m / 2.15 m / 1.6 m / 预警 18 Tick / 恢复 20 Tick / 重生 300 Tick）；`content/combat/ashroad_slice.json`（`combat.ashroad_slice` 绑定 `map.nightfall_ashroad`，玩家 120 HP / 60 伤害 / 1.8 m 距离 / 7.5 m 选择范围 / 18 Tick 挥击 / 4 Tick 落点 / 60 Tick 复活）。
- **编译校验**：`build_maps.py --combat content/combat --monsters content/monsters` 校验 Schema、文件名/ID、重复定义、资产引用、锁链半径 > 仇恨半径、攻击半径 ≥ 触发距离、攻击距离 > 身体半径、`body_radius_m ≤ standoff_radius_m ≤ attack_range_m`、玩家攻击距离 > 怪物 `standoff_radius_m`、`target_select_range_m ≥ attack_range_m`、每地图一份配置、遭遇槽位与资产映射存在、落点可行走/阻挡余量/怪间距，并以固定网格与黄金角优先点确定性放置出生点（4 个遭遇槽 14 只；BOSS 槽未映射资产故不生成）。任一失败中止编译。
- **双视图分层**：`maps.<id>.layout` 保留客户端表现/布局数据；服务端 `maps.<id>` 仍严格三字段。战斗放顶层 `combat.<map_id>`：客户端仅 `{id, player:{max_hp,target_select_range_m,swing_ticks,respawn_ticks}, monsters:{display_name,asset,telegraph}}`；服务端包含 `navigation`（角色半径、返还点、安全区、可行走多边形/走廊、阻挡体）、`player`、`monsters`（显示名、`stats`、`timings`）与 `spawns[{id,monster,slot,x,z}]`。客户端 `telegraph.radius_m` 随攻击半径更新（猎犬 1.9 m、守林兽 2.15 m）。内容指纹仅在提供战斗目录时加入 `combat_client`/`combat_server`，旧地图指纹不变。
- **运行时音频**：`tools/content_pipeline/sync_runtime.py` 从 `production/art/audio/audio.json` 账本按白名单（环境、音乐、攻击/命中/闪避/拒绝/预警/受击/低血/死亡/清场、石面/草地脚步、3 个 UI 音）校验来源字节与 SHA-256 后复制到生成目录 `apps/client/assets/combat/audio/`（不提交，由 `make content` 重建），并原子写入 `apps/client/generated/combat_audio.json`（当前共 21 条、757,674 B）。篡改源或缺失条目使同步失败。
- **测试**：`tools/content_pipeline/test_combat_content.py`（视图分离/确定性/版本变化、出生点覆盖与可行性、Schema/映射/关系/阻挡负例、可选战斗包形状）与 `test_runtime_sync.py`（白名单/清单/确定性、篡改与缺失失败）合计 7 项，纳入 `make content-test`（当前 33 项）。
- **生成入口**：`make content` 在资产/地图编译后运行 `build_maps.py --combat --monsters`、`minimap.py`（产出 `apps/client/generated/minimap_nightfall_ashroad.png`）、复制 `map_style.json` 并运行 `sync_runtime.py`。生成文件由参数/工具重建，不手工编辑。

## Phase 4 成长内容与掉落规则（2026-12-20）

- **Schema**：`shared/schemas/item.schema.json`（`item.*`、显示名、资产引用、`slot: weapon`、品质 `common/rare`、`attack_bonus 0–200`、`starter`）与 `shared/schemas/growth.schema.json`（`growth.*` 绑定地图、玩家基础/成长生命与攻击、等级上限 1–50、逐级经验表、拾取距离 0.5–4 m、行囊格位 1–6、归属 Tick 20–12000、地面掉落上限 1–64、初始武器、首次掉落、每怪物经验与掉落权重）。
- **源数据**：`content/items/moss_iron_spear.json`（普通初始，+0）、`content/items/lost_moonspine.json`（稀有，+20）与 `content/growth/ashroad_slice.json`（`growth.ashroad_slice` 绑定 `map.nightfall_ashroad`；1 级 120 生命/60 攻击，每级 +20 生命/+8 攻击，1–10 级经验表 `[100,140,180,220,260,300,340,380,420]`，拾取 1.8 m、行囊 6 格、归属 600 Tick、地面 16 件；灰烬猎犬 25 经验/12% 失落月脊，蚀骨守林兽 60 经验/30%，首次击杀必掉失落月脊）。
- **编译校验**：`build_maps.py --combat --monsters --items content/items --growth content/growth` 校验 Schema、文件名/ID、重复定义、资产引用与 GLB 哈希、唯一初始武器、成长基础生命/攻击与战斗配置一致、等级上限与经验表长度、奖励怪物集合与战斗地图怪物一致、掉落引用/权重总和≤100/重复条目、首次掉落非初始武器；物品与成长目录必须成对提供且依赖战斗内容。任一失败中止编译。
- **双视图分层**：顶层 `growth.<map_id>` 的客户端视图只包含 `id`、`items`（显示名/资产/品质/攻击加成/初始标记）、`pickup_range_m` 与 `bag_capacity`；服务端视图包含完整玩家规则、物品表、首次掉落与每怪物经验/掉落权重。内容指纹在提供物品/成长目录时加入 `growth_client`/`growth_server`，旧地图与仅战斗内容指纹不变。
- **运行时音频**：`sync_runtime.py` 白名单新增 `sfx.loot`（27,386 B）、`sfx.pickup`（9,746 B）、`sfx.levelup`（24,298 B），运行时清单共 21 条、757,674 B，仍按来源账本校验字节与 SHA-256 后复制；篡改源或缺失条目使同步失败。
- **测试**：`tools/content_pipeline/test_growth_content.py` 3 项（双视图公开字段/确定性/版本变化、非法引用与关系负例、成长必须配对物品与战斗内容），纳入 `make content-test`（当前 36 项）。`growth_test.go` 另校验编译 bundle 加载与非法成长配置拒绝。
- **生成入口**：`make content` 调用 `build_maps.py --combat --monsters --items content/items --growth content/growth` 并运行 `sync_runtime.py` 生成运行时音频与清单；客户端读取 `apps/client/generated/maps.json` 的 `growth` 公开视图，服务端读取 `build/server-content/maps.json` 的权威视图。

## Phase 6 任务、NPC 与战技内容（2026-12-21）

- **Schema**：`shared/schemas/skill.schema.json`（`skill.*`、范围/半角/施放/落点/冷却/伤害百分比、中文名与说明）、`shared/schemas/npc.schema.json`（`npc.*` 地图/显示名/称号/资产/位置/朝向/交互半径/发布任务列表）与 `shared/schemas/quest.schema.json`（`quest.*` 地图/发布 NPC/标题/摘要/1–4 个击杀目标/XP 奖励/客户端三条对话）；`combat.schema.json` 增加可选 `skills` 唯一引用列表。
- **源数据**：`content/skills/flame_wheel.json`（焰轮斩 2.4 m / 75° / 22 Tick 施放 / 6 Tick 落点 / 100 Tick 冷却 / 150% 伤害）、`content/npcs/waywatcher.json`（守夜人·赫克，营地 `[-35.2, 19.6]` 朝东、交互 2.6 m、发布 `quest.ashroad_vigil`）、`content/quests/ashroad_vigil.json`（守夜契约：击杀 3 只灰烬猎犬、100 XP 与中文接受/进行/完成对话）及 `content/combat/ashroad_slice.json` 的 `skills` 引用。
- **编译校验**：`build_maps.py --skills content/skills --npcs content/npcs --quests content/quests` 校验 Schema、文件名/ID 与重复、技能引用存在、NPC 引用资产存在且位于地图边界内/可行走安全区/避开阻挡余量、朝向非零、交互半径 0.8–6 m、任务地图/战斗怪物目标存在/计数 1–99/奖励 1–100000 XP、任务与 NPC 发布列表双向一致且每任务仅被一个 NPC 发布；技能内容客户端只输出 `display_name/description/range_m/half_angle_deg/cast_ticks/cooldown_ticks`，服务端保留 `impact_ticks/damage_percent` 与完整规则；NPC/任务客户端视图保留展示与对话字段，服务端只保留位置/交互半径/任务目标/奖励。内容包顶层按地图输出 `skills`（并入 `combat` 双视图与指纹）、`npcs`/`quests` 双视图与独立指纹分节。
- **测试与入口**：`tools/content_pipeline/test_phase6_content.py` 3 项覆盖双视图白名单/确定性/版本变化、非法 NPC/任务/技能引用与关系负例、内容可选来源与打包拆分；`make content` 传入新增目录，客户端读取 `apps/client/generated/maps.json` 的 `combat.<map>.skills`、`npcs.<map>`、`quests.<map>`，服务端读取 `build/server-content/maps.json` 权威视图。当前 `make content-test` 共 39 项。

## Phase 7 地图、传送门、BOSS 与史诗物品内容（2026-12-21）

- **Schema**：新增 `shared/schemas/portal.schema.json`（`portal.*` 源地图/显示名/位置/半径 1–4 m/目标地图/目标出生点/等级门槛 1–50）；`monster.schema.json` 增加可选 `boss` 块（`enrage_hp_percent` 1–99、`enrage_move_speed_multiplier` 1–2、`enrage_damage_multiplier` 1–3、`coop_radius_m` 4–24）；`item.schema.json` 品质扩展为 `common/rare/epic`。
- **源数据**：`content/maps/crown_sanctum.json`（72 × 56 m，营地安全区/前哨路/守夜空地/回廊/24 × 24 m BOSS 场地，2 个遭遇槽共 7 只 + 1 个 BOSS 槽 1 只）；`content/combat/crown_sanctum.json` 映射灰烬猎犬/蚀骨守林兽/烬冠领主；`content/growth/crown_sanctum.json` 绑定新图、复用 1–10 级成长曲线，领主 300 经验、必掉 `item.crown_moonspine`（权重 100）；`content/monsters/crown_lord.json`（2,400 HP、34 伤害、1.75 m/s、aggro 6.5/leash 10 m、attack_range 2.8/radius 3.4/半角 42°、telegraph 26/recover 28/respawn 600 Tick、boss 半血狂怒/合作半径 14 m）；`content/items/crown_moonspine.json`（史诗 +35 攻击）；`content/portals/ashroad_sanctum.json`（`[-39.0,25.5]` 半径 2.4、Lv≥2 → `map.crown_sanctum` `[-21.5,-3.5]`）与 `sanctum_ashroad.json`（`[-21.5,-4.8]` 半径 2.4、Lv≥1 → `map.nightfall_ashroad` `[-39.0,24.0]`）；`production/art/maps/crown_sanctum.json` 驱动同源场景 GLB/小地图/样式（`map_style_crown_sanctum.json`、`minimap_crown_sanctum.png`），`Makefile` 的 `MAPS` 默认含两图并逐图生成小地图与样式，同时保留旧单图样式回退。
- **编译器与校验**：`build_maps.py --portals content/portals` 校验 portal Schema/文件名/ID/唯一性、源位置位于地图内可行走安全区且避开阻挡、目标出生点位于目标地图可行走安全区且避开阻挡；客户端只输出 `id/display_name/position_xz/radius_m`，服务端输出目标图/出生点/等级门槛。槽位生成扩展至全部 `slots`：遭遇槽仍要求 3–5 只且 roster 全部映射；BOSS 槽要求 1 只并优先落在槽位中心；若 BOSS 槽 roster 全部未映射则视为保留空场跳过（Ashroad 空置祭坛保持 14 只遭遇不变），任一映射则必须全部可解析。地图布局校验继续覆盖新图路线/锚点/相机/遮挡与阻挡距离；`crown_sanctum` 扩宽 `walk.vigil_clearing` 并移动 `slot.sanctum_vigil`/`slot.sanctum_choir` 形成可通行绕行路线。
- **测试与入口**：`tools/content_pipeline/test_phase7_content.py` 2 项覆盖真实源内容编译（新图/BOSS 出生点/双向门双视图/史诗物品/成长权重/Ashroad 空祭坛）、确定性/指纹，以及战斗映射缺失成长一致性、未知目标图、非安全区传送门、不安全目标出生点、阻挡重叠与半径越界负例；`make content-test` 41 项通过，`make content` 重建两图场景/小地图与样式、编译版本与运行时同步。


## Phase 8 活动规则内容（2026-12-21）

- **Schema**：`shared/schemas/event.schema.json` 约束 `event.<slug>`（ID 正则 `^event\.[a-z][a-z0-9_]{0,63}$`、显示名 1–24、短说明 1–120、默认 `duration_seconds` 30–3600、效果 `{kind:"xp_bonus", percent:1–200}`，`additionalProperties:false`）。
- **源数据**：`content/events/ash_tide.json` 定义 `event.ash_tide` 灰烬潮汐（300 秒、击杀怪物经验 +50%，说明用于客户端公开展示）。
- **编译与双视图**：`build_maps.py --events content/events` 校验活动 Schema/文件名与 ID/唯一性/范围；客户端公开视图只保留 `display_name/summary/xp_bonus_percent`，服务端规则视图保留 `id/display_name/summary/duration_seconds/xp_bonus_percent`，写入 `maps.json` 顶层 `events` 并参与内容指纹与版本；未传 `--events` 时保持旧内容兼容（无 `events` 键）；空活动目录或非法内容使编译失败。运行时窗口由运营 API 写入数据库，内容不硬编码日程。
- **测试**：`tools/content_pipeline/test_phase8_content.py` 5 项覆盖编译双视图白名单、确定性/版本变化、非法 Schema/范围/ID 负例、空目录拒绝与未配置省略；纳入 `make content-test`（当前 46 项）。

## 装备、词缀与补给内容（2026-12-23）

- **Schema**：新增 `shared/schemas/affix.schema.json`（`affix.*`、`stat` ∈ `attack/defense/max_hp`、`min/max` 1–100、`slots` 类别白名单、`weight` 1–100）；`item.schema.json` 槽位扩展为 9 类、可选 `defense_bonus`/`max_hp_bonus`/`tier`/`level_req`/`affix_pool`；`growth.schema.json` 行囊容量上限 24、`player.supply_kit`（≤16）、顶层 `affix_counts`（common/rare/epic 0–4）。
- **生成与编译**：`tools/content_pipeline/equipment_content.py` 维护 8 条词缀、17 件装备（烬皮/余烬/月卫三族）、15 件 `gear` 资产规格、10 件主城补给（覆盖 11 槽，含 Lv.2 稀有勋章与带词条稀有护腕）与怪物掉落合并（权重预算 ≤100）；`generate_equipment_content.py` 写出 `content/affixes`、`content/items`、`content/assets` 与 `production/art/{assets,textures}` 规格；`build_maps.py --affixes content/affixes` 校验物品/词缀/槽位/等级/补给/掉落引用并编译客户端公开视图（`slots/affix_counts/affixes/items`）与服务端规则视图（`player.supply_kit/items.affix_pool/affixes/slots`）；`continent_content.py` 将补给与装备掉落并入 17 张地图成长配置并更新 `Makefile` 编译参数。
- **测试**：`test_equipment_content.py` 覆盖确定性、词缀池类别合法性、掉落权重预算与生成器规格契约；`test_growth_content.py`/`test_phase7_content.py`/`test_phase8_content.py` 已适配新字段与词缀目录；当前内容管线测试 54 项通过（见 [装备评审](../reports/EQUIPMENT_SYSTEM.md)）。

## 背包系统内容、货币与规则（2026-12-23）

- **Schema**：`shared/schemas/item.schema.json` 扩展 `kind`（`equipment/consumable/material/special`，缺省 `equipment` 兼容旧内容）、`stack_max`（1–999）、`use`（`heal_hp`/`heal_pct`/`xp` 非负且互斥/范围校验）、`set_id`；`shared/schemas/growth.schema.json` 增加 `currencies`（稳定 ID/显示名/图标）、`bag_expand`（`step` 1–100、`max_capacity` ≤400、递增金币 `costs`）、`salvage`（common/rare/epic 基础金币、`tier_gold`、货币、材料与 `tier_count`）、`enhance`（`cap_by_tier` 1–15、`percent_per_level`、`min_gain`、逐级金币/材料成本）、`sets`（显示名与件数/攻击/防御/生命条款），行囊容量范围 1–400、`supply_kit` 上限 32。
- **源数据**：新物品 `content/items/{ember_dust,moon_shard,health_potion,greater_potion,night_tome}.json`（材料/消耗/特殊，堆叠 999/999/99/99/20）；17 件套装装备注册 `set.ashhide`（7 件，4/6 件效果）、`set.emberforge`（7 件，4/6）、`set.moonward`（3 件，3 件效果）；主城补给包更新为 17 件物品（11 件原有装备+2 件稀有+3 药剂+2 余烬尘+1 守夜札记，堆叠后 15 行囊条目），其余奖励并入第一大陆掉落；`content/growth/*.json` 统一写入扩容/回收/强化/货币/套装规则（余烬月城与灰烬古道含 3 套，其余按共用规则）。
- **生成与图标**：`tools/content_pipeline/inventory_content.py` 定义规则与原创图标规格；`generate_inventory_content.py` 确定性写入 5 件新物品并重建全部 50 个原创 SVG 图标（40 装备/材料/消耗 + 10 货币/UI）到 `apps/client/combat/icons/items/`；编译 `build_maps.py` 校验 `kind`/堆叠/使用效果/套装件数与引用/回收材料/强化成本长度与上限/扩容成本/货币图标并输出客户端公开与服务端权威双视图，纳入内容指纹。所有权重与引用（套装 `set_id`、回收/强化材料 `item.*`、图标键）不合法即失败。
- **音频**：`production/art/audio/audio.json` 账本新增 `ui.use`/`ui.lock`/`ui.split`/`ui.salvage`/`ui.enhance`（36 条输出），由 `build_sound.py` 可复现生成并经 `sync_runtime.py` 同步为 26 条运行时音频（`apps/client/assets/combat/audio` + `generated/combat_audio.json`）。
- **测试与入口**：`tools/content_pipeline/test_inventory_content.py` 4 项（新物品与 50 个 SVG 图标可复现性、三族套装/回收/强化/扩容规则与主城 supply kit 一致性、item Schema 负例、`validate_inventory_rules` 负例）；`test_growth_content.py`/`test_phase7_content.py`/`test_phase8_content.py` 同步为全量物品与清单键集合（54→58 项内容测试通过）。`make inventory-check` 运行内容/Go 背包测试；`make inventory-e2e`/`make inventory-visual` 分别运行真实 PostgreSQL+Go+Godot 端到端与多分辨率截图。详见 [背包设计](../design/features/inventory/design.md) 与 [背包实现验收](../reports/INVENTORY_SYSTEM.md)。

## 角色系统内容、图标与双视图（2026-12-23）

- **Schema**：新增 `shared/schemas/character.schema.json`（`rules/groups/stats/buffs/titles/talents/guilds/artifacts`：显示名、格式、分组、效果类型、加成数值上限、称号条件 `always/level/quest`、天赋分支/层级/前置/每级加成、盟约福利、神器解锁/冷却/触发规则与引用约束）；`skill.schema.json` 扩展主动/被动、效果类型、等级缩放、冷却/魔法消耗、成长成本、被动属性加成与兼容可选字段；`monster.schema.json` 增加 `stats.element` 与 `on_hit_buff` 引用校验。
- **源数据**：`content/character/core.json` 单文件承载规则（属性点/技能点/天赋点、80 金币重置、PK 纷争值 +10 与衰减、魔法回复、神器冷却等）、6 组属性目录与 23 键描述/公式、4 个 Buff/Debuff（如 `buff.iron_vow`、`buff.ember_afterglow`、`buff.moon_blessing`、`debuff.frostbite`）、6 个称号、3 分支 9 天赋节点、2 个盟约与 1 件神器 `artifact.moon_heart`；`content/skills/` 新增 `iron_vow`、`ember_heart`、`moon_cleave`、`night_instinct` 并更新 `flame_wheel`；生成器为 `content/monsters/{frost_raven,magma_imp,void_crawler}.json` 写入元素与 `on_hit_buff`（霜鸦命中施加霜蚀）。
- **编译与双视图**：`build_maps.py --character content/character` 校验 Schema、文件名/ID、引用（技能/ Buff/ 任务称号/ 神器/ 盟约/ 怪物命中减益）、数值上限与成本单调性；输出顶层 `character` 双视图——客户端公开 `rules`（展示所需）、`groups`、`stats`（含 label/format/description/effective_hint）、`skills` 展示/换算字段、`buffs`、`titles`（含条件与说明）、`talents`、`guilds`、`artifacts`；服务端权威视图保留全部数值、技能规则（impact/cast/cooldown/damage/mana/passive/effects/costs）、Buff 效果/时长、称号条件、天赋前置/加成、行会加成、神器冷却/解锁与 PK/点数/魔法规则及上限。新旧 `combat.<map>.skills` 白名单视图保持不变兼容旧内容与测试；`character` 双视图纳入内容指纹与 `content_version`（当前 `1fefb605b177cb9c731edebf18f7fd0ed64715eb1ed27e35c5f0d1a71b744222`），未传 `--character` 时保持旧内容兼容。
- **图标**：`tools/content_pipeline/character_icons.py` 确定性生成 29 个原创 SVG 到 `apps/client/combat/icons/character/`（技能 5、Buff/Debuff 4、天赋分支 3、天赋节点 9、盟约 2、神器 1、UI 页签/状态 5；称号用面板文字徽记），无外部素材；测试校验字节可复现并与内容引用闭合，Godot `--import` 生成 `.import`。
- **测试与入口**：`tools/content_pipeline/test_character_content.py` 4 项（目录确定性与完整性、29 图标可复现与引用闭合、怪物元素/命中减益与角色目录一致、非法技能数值/引用拒绝）；全量内容管线测试 62 项通过（155.204 s）。`Makefile` 的 `content` 参数已加入 `--character content/character`；`make character-check` 运行角色内容测试与 Go `TestCharacter` 用例，`make character-e2e` 运行真实 PostgreSQL 16 + Go + Godot 端到端（本轮因避免全量 Blender 重建而直接调用等价编译与验收命令，详见 [角色面板验收](../reports/CHARACTER_PANEL.md)）。

## 战士职业技能体系内容、图标与音频（2026-12-24）

- **Schema**：`shared/schemas/skill.schema.json` 向后兼容扩展 `effect`（`damage/buff/imbue/dash/toggle`）、`shape`（`cone/line/dash`）及可选字段 `line_width_m`、`min_range_m`、`armor_pen_percent`、`far_bonus_percent`、`far_distance_m`、`execute_threshold_percent`、`execute_bonus_percent`、`dash_distance_m`、`dash_hit_radius_m`、`imbue_bonus_percent`、`imbue_bonus_per_level`、`imbue_radius_m`、`imbue_splash_percent`、`target_buff` 与被动 `proc{trigger,chance_percent,chance_per_level,damage_percent,damage_per_level,pity_misses,element}`（`pity_misses` 0–20 表示连续未触发多少次后保底必触发）；主动几何按效果分支校验，`range_m` 上限放宽至 6.0、`damage_percent` 上限 300。`shared/schemas/character.schema.json` 的 Buff 新增可选 `control`（仅 debuff 且仅 `stun`）。
- **源数据**：`content/skills/` 新增 8 个技能 JSON：`slaughter_sword`（攻杀剑术，触发被动）、`battle_trance`（战意，开关姿态）、`half_moon`（半月弯刀，230° 锥形）、`pierce_thrust`（刺杀剑术，直线隔位/破甲）、`fire_sword`（烈火剑法，附刃引爆）、`wild_charge`（野蛮冲撞，冲刺+眩晕）、`sky_cleave`（开天斩，处决+破甲）、`sun_chase`（逐日剑法，5 m 火浪+日灼）；`content/character/core.json` 新增 5 个 Buff/Debuff：`buff.fire_blade`、`buff.battle_trance`、`debuff.armor_break`、`debuff.sun_scorch`、`debuff.stunned`。合计 13 技能、9 Buff/Debuff。
- **编译与双视图**：`build_maps.py --character content/character --skills content/skills` 校验技能/Buff 引用、等级/成本单调性、效果与几何约束、`target_buff` 必须为 debuff、开关/附刃/冲刺/触发的字段边界；客户端视图输出面板/表现所需字段（含 `effect/shape`、几何、倍率、成本、描述、图标），服务端权威视图输出完整规则与 `proc`/目标 Buff/数值；两者纳入内容指纹（当前 `e3441cb5627681511049b04507c2298e715ef12f1ddee3e9b58ca4719ef7f343`）。
- **图标**：`tools/content_pipeline/character_icons.py` 确定性新增 8 技能 + 5 状态共 13 个原创 SVG（暗金描边 + 元素色），经 Godot `--import` 生成 `.import`；图标总数 29→42，全部字节可复现并与内容引用闭合。
- **程序化音效**：`production/art/audio/build_sound.py` 新增 13 条确定性合成音效（`sfx.warrior_{slaughter,trance,half_moon,pierce,fire_sword,fire_burst,charge,sky_cleave,sun_chase,stun,flame_wheel,moon_cleave,iron_vow}`，22.05 kHz 单声道 16-bit WAV），写入 `audio.json` 账本（49 条输出）并校验字节/SHA-256；`sync_runtime.py` 白名单与 `combat_audio.gd` 同步 13 条运行时音频（39 条，清单与体积校验）。
- **测试与入口**：`test_character_content.py` 更新为 13 技能/9 Buff/42 图标并增加非法新字段负例；`sync_runtime.py` 测试 2 项、音频测试 7 项通过；`make warrior-check` 运行 `test_character_content.py` 与 Go `TestWarrior`，`make warrior-e2e` 运行真实 PostgreSQL 16 + Go + Godot 端到端，`make warrior-fx-preview` 渲染特效预览样例。步骤与结果见 [战士实现验收](../reports/WARRIOR_COMBAT_KIT.md)。

## 战士动作片段扩展（2026-12-24，历史：三连击与技能独立片段已于 2026-12-27 废弃）

- **源规格与生成器**：`production/art/assets/waywatcher.json` 的 `animations` 扩至 20 条（`idle/move/attack/hit/stun/death/interact`、`attack_combo_a/b/c`、`skill_*` 10 个主动技能），全部为仓库内原创程序化姿态与次级披风/战裙运动（24 骨骼，无外部素材/授权变化）；`production/generators/character.py` 新增三连击与技能轨迹构建器，帧数按 `cast_ticks × 1.5`（30 fps）使片段时长等于服务端 `cast_ticks × 0.05 s`，命中关键帧按 `impact_ticks × 1.5` 对齐；导出开启 `export_optimize_animation_size=True` 保持 GLB 792,360 B（预算 1 MiB）并保持重复构建逐字节一致。
- **产物与目录**：`tools/asset_pipeline/build.py --blender blender --out build/phase2-assets --client apps/client` 重建并发布 72 件资产、`apps/client/generated/assets.json`（waywatcher 20 动画与 `action_lengths_s`）及 Godot 导入文件；清单记录 24 骨骼、LOD0 2,214 / LOD1 1,438 三角面、2 材质、3 挂点、SHA-256 `86cd0c16…`。
- **测试与预览**：`test_catalog.py` 19 项（含 rigged action lengths/目录契约）、`test_generators.py -k repeated_builds` 与 `-k character` 校验确定性/预算/角色动作；`make warrior-animation-preview` 渲染 15 片段 × 3 关键帧接触表到 `build/anim-preview/`，`make warrior-feel-preview` 渲染弧/线拖尾、命中闪光与残影到 `build/feel-preview/`；`combat_feel_smoke.gd` 校验 20 片段与 10 技能映射及片段时长（0.9/1.1/0.7/1.3/1.4/0.5 s 等）。步骤与结果见 [动作战斗验收](../reports/WARRIOR_ACTION_COMBAT.md)。
## 战士女性骨架、25 动作与重定向（2026-12-24，历史：动作集已于 2026-12-27 收敛为 15 条）

- **源规格**：新增 `production/art/assets/waywatcher_female.json`（seed 331、`rig_variant: "female"`、`retarget_source: "asset.waywatcher"`、`silhouette` 躯干 0.86/髋 0.99/肩甲 0.84、肩宽 0.220、靴距 0.122、青黛/象牙色板）与 `production/art/textures/waywatcher_female.json`（4 张独立纹理：`waywatcher_female_cloth/metal _albedo/_orm`）；`production/art/assets/waywatcher.json` 与女性规格的 `animations` 同步扩至 25 条（新增 `combat_idle` 30f、`run` 18f、`turn` 12f、`knockback` 14f、`revive` 30f，30 fps）。
- **生成器**：`production/generators/character.py` 支持 `silhouette` 轮廓缩放、女性发辫/侧发几何、`rig_variant` 与 `retarget_source` 校验；`_create_retargeted_actions` 构造规范源骨架 `RETARGET_BASE_GEOMETRY`，按帧姿态矩阵增量 `D = R_src_pose · R_src_rest⁻¹` 驱动目标静止姿态 `R_tgt_pose = D · R_tgt_rest`，父级世界矩阵反解局部旋转并缩放髋位移，逐片段回检最大元素误差 ≤2e-3，成功后删除临时源骨架。男性保持原几何路径。
- **产物与目录**：`content/assets/waywatcher_female.json` 注册 `asset.waywatcher_female`（显示名 守月人，复用全部武器附件映射与预览）；`make phase2-assets` 重建发布 73 件资产，内容版本 `e1be5eec12a4b65806fef0ac173b8bb39fdc81bab6d3def733027bcd45f2faa9`；男性 GLB 832,448 B（SHA-256 `5e5824ff…`，2,214/1,438 三角面）、女性 GLB 893,048 B（SHA-256 `6df1bb62…`，2,422/1,574 三角面），均 24 骨骼、25 片段、2 材质、4 纹理。
- **测试与预览**：`tools/asset_pipeline/test_catalog.py` 增加女性条目（category、模型名、挂点集合与男性一致、附件默认武器、2 级 LOD、4 纹理、动作集合一致、staging GLB 存在）断言；`test_textures.py` 覆盖女性 4 张纹理规格；`make warrior-animation-preview` 分别以 `asset.waywatcher` 与 `asset.waywatcher_female` 渲染 20 采样片段 × 3 关键帧到 `build/anim-preview/male` 与 `female`；归档接触表见 [双体型与 Boss/PvP 验收](../reports/WARRIOR_RIGS_AND_VERSUS.md) 与 `docs/reports/warrior-battlefield/animation/`。

## 地图、导航与传送内容（2026-12-25）

- **atlas 源与派生**：`content/atlas/atlas.json`（`shared/schemas/atlas.schema.json` 校验）保存世界/大陆/地图层级/区域禁传区/传送阵/旅行模式；可手工维护或运行 `python tools/content_pipeline/generate_atlas_content.py` 从 `content/maps`、`content/portals`、战斗/成长源与 `MAP_HINTS`/`WAYPOINTS`/`TRAVEL` 确定性派生。区域由 BOSS 场地（默认 `forbid=["town","random","waypoint"]`）、安全区与地标圆形区自动生成。
- **编译校验**：`build_maps.py --atlas content/atlas` 校验 Schema、atlas 地图集合与已编译地图一致、同 group 层数一致且从 1 连续、rect 与 region 多边形在地图内、传送阵位于安全区可行走地面且不压阻挡/传送门/NPC/出生点 1.5 m、卷轴物品存在于成长表、模式成本/冷却/跨大陆金币/随机类别与距离范围；输出客户端公开（`atlas.world/maps/waypoints/travel/pois`）与服务端规则（`atlas.continents/maps/waypoints/travel`）双视图并纳入内容指纹。POI 由 NPC、传送门（含目标图/等级门）、传送阵、战斗槽（BOSS 游荡点/怪物名单）、地标生成，地标副标题由 `LANDMARK_KIND_LABELS` 编译为中文。
- **美术/音频生成**：`tools/content_pipeline/atlas_art.py` 确定性生成 4 张大陆/世界 PNG 到 `apps/client/generated/atlas_art/`（1,614,024 B）；`atlas_icons.py` 确定性生成 27 个地图 SVG（`apps/client/combat/icons/map/`，32,652 B）与回城/随机卷轴图标；`production/art/audio/build_sound.py` + `audio.json` 新增 10 条 UI 音效（119,068 B）并由 `sync_runtime.py` 同步运行时清单（59 条）。
- **新图接入**：`content/maps|combat|growth/npcs/portals` + `content/atlas` 登记（或 `MAP_HINTS`/`WAYPOINTS`）+ `production/art/maps/<slug>.json` 后运行 `make content`/`make client-import`；无需逐图代码。完整步骤见 [地图设计第 10 节](../design/features/travel/design.md)。
- **测试与入口**：`test_atlas_content.py` 7 项（双视图白名单/确定性/引用/区域/传送阵/规则负例、POI 与中文副标题、图标/底图确定性）纳入 `make content-test`（69 项）；`make travel-check` 聚合 atlas 测试、Go 寻路/传送规则测试与 `map_smoke.gd`；`make travel-e2e` 运行真实 PostgreSQL 16 + Go 18 图 + 双 Godot 端到端（当前内容版本 `c1c1f2a265e13f197748917bde3f17cdc0054f71ff20914ba16cc994293d8d1a`）。

## 战士统一攻击动作（2026-12-27）

- **源规格与生成器**：`production/art/assets/waywatcher*.json` 的 `animations` 收敛为 15 条（`idle/combat_idle/move/run/turn/attack_overhead/hit/knockback/stun/death/revive/interact/skill_iron_vow/skill_battle_trance/skill_wild_charge`），删除 `attack_combo_a/b/c` 与 7 条技能专属攻击片段；`production/generators/character.py` 以 `overhead_slash_keys(27 帧/0.90 s)` 生成唯一下劈片段（右手单手纵劈 + 前跨弓步），`guard()`/`combat_idle_keys()` 同步为右手单手预备站姿；资产 v3，`content/assets/waywatcher*.json` 与 `production/art/atelier/looks.json`（`action` 改为 `attack_overhead`）同步。复用既有 77 骨骼双体型、贴图与 LOD，无新增外部素材或授权变化。
- **产物与目录**：`tools/asset_pipeline/build.py --blender blender --out build/phase2-assets --client apps/client` → `PASS Phase 2 assets: 73 assets, content 960c9952af0f…`；男性 LOD0 6,779 / LOD1 2,823 面、女性 6,853 / 2,851 面不变，GLB 内嵌动作减少；`godot --headless --path apps/client --import` 无错误。
- **运行时与验证**：`combat_attack_catalog.gd`（数据驱动档案/拖尾窗口/攻速曲线）、`combat_attack_cycle.gd`（纯时钟）、`combat_actor.gd`（AnimationTree 四相位状态机）、`combat_stage.gd`（单一入口，VFX/SFX 仅表现）；Go 快照新增 `swing_total/swing_impact`。`attack_cycle_smoke.gd` 校验目录不变量、时钟、四相位状态、姿态回归守卫（apex 举刀/contact 落点/刀身朝向）、攻速下命中对齐、延迟 hit-stop 与单次播放锁；`combat_feel_smoke.gd`/`assets_smoke.gd`/`world_connection_smoke.gd` 同步更新；`combat_attack_lab.tscn` 提供 `--stress`/`--capture`/`--demo` 验收，证据归档 `docs/reports/warrior-attack-system/`，设计见 `docs/design/features/combat/warrior_attack_cycle.md`、决策见 ADR-023。
