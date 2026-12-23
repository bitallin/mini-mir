# 第一大陆 · 烬月大陆评审与实测

2026-12-22 · 按[产品目标与研发约定](../../AGENTS.md)、[当前状态](../PROJECT_STATUS.md)与[架构决策](../decisions/README.md)交付第一大陆「烬月大陆」：一张主城安全区、一张开放野外、五座独立主题危险共享地图（共 15 层）、25 种新怪物（10 位大陆级 BOSS：5 野外 + 5 副本最终层，及 15 种普通/精英）、20 件新武器、4 位主城功能 NPC、6 段大陆主线任务，以及 48 件原创程序化资产（25 种怪物含 10 BOSS、20 把武器、3 位主城 NPC）与 17 张地图场景。所有玩法规则、地图、怪物、BOSS、掉落与传送仍由既有 Go 20 Hz 权威服务端、协议 2 与 PostgreSQL Schema v8 结算；Godot 只负责输入、同步表现与渲染。

> 结论：本地规划内工程与第一大陆内容已完成并通过 `make continent-check` 全链路验收（真实 PostgreSQL 16 + Go 17 图区服 + `continentprobe` + Godot 4.7.2 真实 UI/触控模拟）。**真机触控/帧时/发热、真实 WSS/移动网络、人工美术/音效签收与产品放行仍属外部验收项**，见文末[缺口与未验证项](#缺口与未验证项)。

## 1. 调研结论与原创世界观

### 1.1 经典玩法与 ARPG 参考

本轮按传奇类手游、Mir2（《热血传奇》）与「我本沉默」类私服/衍生玩法以及轻量 ARPG 的公开资料和既有仓库记录提炼经验，只参考节奏、尺度与结构，不复制任何美术、音频、代码或关卡数据：

- **地图与节奏**：经典大陆通常以紧凑主城 + 相邻野外 + 若干层级副本串联，单图以「一至数屏」为尺度、靠地标与岔路建立方向感。第一大陆取主城 `104 × 80 m`、野外 `144 × 104 m`、副本单层 `80 × 64 m`，玩家步速 4.0 m/s 下主城对角约 30 s、野外长边约 40 s，野外主/侧两条环线约 60–90 s 一圈。
- **怪物密度与交战节奏**：野外遭遇槽 3–4 只、槽间 8–16 m，普通怪 8–28 s 刷新、BOSS 42–60 s 刷新；副本单层 8–16 个怪物槽，房间 3–4 槽递进；普通攻击与技能预警 0.5–1.6 s（20 Hz 下 10–32 Tick），给走位/攻守切换留出可读窗口。
- **操作与可读性**：轻量 ARPG 依赖地面预警形状/半径/剩余时间、受击反馈与锁定目标辨识；BOSS 以基础扇形/环形预警 + 周期性环形新星（nova）+ 半血狂怒形成两段压力；掉落以品质色、光柱与竞夺归属制造重复挑战动机。
- **成长与掉落阶梯**：以攻防/血量阶梯而非复杂数值堆叠驱动地图递进：玩家 1–26 级（每级 +20 生命 / +8 攻击，基础 120/60），武器攻击加成从 +12 递增到 +144；每座副本产出「稀有配对武器」（可经主城行商换为另一把，形成互补选择）+ 最终 BOSS 的专属史诗武器；野外 5 个 BOSS 分别把守 5 条成长带的野外入口。
- **经典模式取舍**：保留安全区补给/传送、野外 BOSS 随机游荡与多人竞夺、抢装冲突、重复刷图与任务引导；不引入离线挂机收益、野外强制 PK/掉装、拍卖行或脚本任务引擎。

### 1.2 原创世界观

「长夜之后，烬月大陆的月泉碎裂为余烬，最后的守夜人固守余烬月城不灭月泉的一眼余温。城外灰烬边关的月门通向五处被星蚀侵蚀的禁地：蚀骸墓窟的亡者军势、沉雾水陵的沼祭、熔脊深坑的熔炉、霜鸦冰堡的寒鸦公爵，以及深渊月井尽头撕开星蚀裂隙的厄里倪斯·深渊月主。」玩家以余烬月城为据点，受守备长埃尔文之托完成六段远征契约，从灰烬林道的猎犬一路追查到月井尽头，并在此过程中以主城治疗/补给、行商配对换装、副本逐层推进与十位 BOSS 的装备掉落构成完整成长闭环。

## 2. 大陆内容与拓扑

### 2.1 地图总表（17 张）

| 地图 ID | 名称 | 规模 (m) | 定位与结构 | 怪物槽 / 刷新数 | 出口传送门 |
| --- | --- | --- | --- | --- | --- |
| `map.embermoon_city` | 余烬月城 · 不灭月泉 | 104 × 80 | 主城安全区：出生点、4 位功能 NPC、6 座传送门、日晷塔/月泉/集市区 | 无怪物（安全区校验拒绝怪物刷新） | 6（野外 + 5 副本入口） |
| `map.embermoon_wilds` | 余烬边关 · 灰烬野外 | 144 × 104 | 开放野外：安全营地、7 块可行走区域（含秘境空地）、主/侧环路与 13 处地标、5 个区域与 5 位游荡 BOSS | 21 槽 / 55 刷（16 普通槽含隐藏 + 5 BOSS） | 6（回城 + 5 副本入口） |
| `map.bonecrypt_1` | 蚀骸墓窟 · 一层 | 80 × 64 | 入口平台→3 间墓室；骨卫/蚀网蛛与蚀骸队长 | 4 槽 / 16 刷 | 2 |
| `map.bonecrypt_2` | 蚀骸墓窟 · 主教寝陵 | 80 × 64 | 最终层 BOSS 寝陵；莫尔根主教 | 3 槽 / 8 刷（含最终 BOSS 槽） | 1 |
| `map.drowned_mire_1` | 沉雾水陵 · 一层 | 80 × 64 | 泥沼巨蟾/沼蔓妖与沼泽祭司分布的水陵回廊 | 4 槽 / 16 刷 | 2 |
| `map.drowned_mire_2` | 沉雾水陵 · 二层 | 80 × 64 | 二层祭潭走廊与祭司守卫 | 3 槽 / 12 刷 | 2 |
| `map.drowned_mire_3` | 沉雾水陵 · 母后祭潭 | 80 × 64 | 最终层 BOSS 祭潭；沼泽母后 | 3 槽 / 8 刷 | 1 |
| `map.cinder_forge_1` | 熔脊深坑 · 一层 | 80 × 64 | 熔岩小鬼/铁铸魔像与熔炉监工 | 4 槽 / 16 刷 | 2 |
| `map.cinder_forge_2` | 熔脊深坑 · 二层 | 80 × 64 | 熔炉回廊与监工守卫 | 4 槽 / 16 刷 | 2 |
| `map.cinder_forge_3` | 熔脊深坑 · 暴君熔炉 | 80 × 64 | 最终层 BOSS 熔炉；卡戎·熔炉暴君 | 3 槽 / 8 刷 | 1 |
| `map.frostcrow_keep_1` | 霜鸦冰堡 · 一层 | 80 × 64 | 霜鸦/霜甲卫士与霜鸦百夫长 | 3 槽 / 12 刷 | 2 |
| `map.frostcrow_keep_2` | 霜鸦冰堡 · 二层 | 80 × 64 | 冰堡回廊与百夫长守卫 | 4 槽 / 16 刷 | 2 |
| `map.frostcrow_keep_3` | 霜鸦冰堡 · 公爵王座 | 80 × 64 | 最终层 BOSS 王座；伊瑟琳·霜鸦公爵 | 3 槽 / 8 刷 | 1 |
| `map.abyssal_moonwell_1` | 深渊月井 · 一层 | 80 × 64 | 星蚀信徒/虚空爬行者与月井祭司 | 4 槽 / 16 刷 | 2 |
| `map.abyssal_moonwell_2` | 深渊月井 · 二层 | 80 × 64 | 月井下层回廊与祭司 | 4 槽 / 16 刷 | 2 |
| `map.abyssal_moonwell_3` | 深渊月井 · 三层 | 80 × 64 | 月井上层祭路 | 3 槽 / 12 刷 | 2 |
| `map.abyssal_moonwell_4` | 深渊月井 · 月主祭坛 | 80 × 64 | 最终层 BOSS 祭坛；厄里倪斯·深渊月主 | 3 槽 / 8 刷 | 1 |

**拓扑与路线**：主城北侧月门广场集中 6 座传送门（野外 Lv1；蚀骸墓窟 Lv3；沉雾水陵 Lv6；熔脊深坑 Lv10；霜鸦冰堡 Lv13；深渊月井 Lv16）。野外自西侧营地经月门进入，`road.main` 与 `road.side` 两条 4–4.2 m 宽环路串联灰烬林地/沉雾沼泽/熔脊熔炉/霜鸦雪原/深渊月井五大区域，并在 5 个区域深处各设一座副本入口；共 16 个普通遭遇槽（15 个区域槽 + 隐藏 `slot.moon_hollow`）与 5 个 BOSS 槽；东侧 `walk.abyss_to_hidden` 支路通往隐藏秘境 `walk.hidden_clearing`、`landmark.hidden_crystal` 与精英槽 `slot.moon_hollow`（星蚀信徒 + 月井祭司 + 2 虚空爬行者）。十三处地标（边关月门、枯冠古树、沉舟残骸、沼眼石祠、古矿熔炉、熔脉裂口、霜鸦哨塔、永冻冰柱、星蚀月门、蚀月碑、秘境星晶、岔路古牌等）构成可辨认的探索锚点。

### 2.2 主城 NPC 与六段远征任务

| NPC | 位置 | 服务/任务 | 行为 |
| --- | --- | --- | --- |
| 守备长 埃尔文·洛恩 (`npc.captain_elowen`) | `(-6, 24)` | 发放并复命 6 段大陆任务链 | `interact` 接取当前可接任务、推进/复命；完成后自动展示下一段可接契约 |
| 治愈者·塞拉 (`npc.healer_sera`) | `(-10, 6)` | `service: heal` | 恢复满生命，`talk` 事件 `reason=healed` 与恢复量 |
| 军需官·布兰 (`npc.quartermaster_bran`) | `(12, -8)` | `service: supply` | 恢复满生命并给出 `supplied` 服务反馈（当前复用满生命效果，见缺口） |
| 行商·伊莉亚 (`npc.merchant_ilya`) | `(24, 8)` | `service: trade` | 将行囊中第一件未装备且配置了 `trade_peer` 的武器换为配对武器（`traded`）；无可用武器时 `trade_unavailable` |

| 任务 ID | 名称 | 目标 | 奖励 XP |
| --- | --- | --- | ---: |
| `quest.embermoon_01_ash_hunt` | 灰烬林道试炼 | 击杀 5 灰烬猎犬、2 树皮妖 | 180 |
| `quest.embermoon_02_crypt_captain` | 蚀骸墓窟的号令 | 4 蚀网蛛、1 蚀骸队长 | 420 |
| `quest.embermoon_03_mire_matron` | 沉雾水陵的低语 | 4 泥沼巨蟾、1 沼泽祭司 | 1,100 |
| `quest.embermoon_04_forge_tyrant` | 熔脊深坑的炉火 | 4 铁铸魔像、1 熔炉监工 | 2,400 |
| `quest.embermoon_05_frost_duchess` | 霜鸦冰堡的寒冠 | 4 霜甲卫士、1 霜鸦百夫长 | 4,800 |
| `quest.embermoon_06_moonlord` | 月井尽头的厄里倪斯 | 1 厄里倪斯·深渊月主 | 9,000 |

任务进度由服务端按击杀事件推进并随 `characters.quest_state` 与位置检查点持久化；跨图携带，复命奖励与完成任务不重复发放；任务完成后指针自动前进到下一段可接契约。

### 2.3 五座危险共享地图与装备阶梯

| 危险地图（层数） | 最低等级（入口 / 逐层） | 主题怪物与精英 | 最终层 BOSS | 稀有配对（攻击） | BOSS 专属史诗（攻击） |
| --- | --- | --- | --- | --- | --- |
| 蚀骸墓窟（2 层） | Lv3 / Lv4 | 蚀网蛛、蚀骸守卫、蚀骸队长 | 莫尔根主教 | 蚀骨长刃 +12 ↔ 守墓战斧 +18 | 莫尔根月镰 +32 |
| 沉雾水陵（3 层） | Lv6 / Lv7, Lv8 | 泥沼巨蟾、沼蔓妖、沼泽祭司 | 沼泽母后 | 沼牙劈刀 +28 ↔ 睡莲收割者 +36 | 瑟拉潮汐权杖 +50 |
| 熔脊深坑（3 层） | Lv10 / Lv11, Lv12 | 熔岩小鬼、铁铸魔像、熔炉监工 | 卡戎·熔炉暴君 | 熔镐重锤 +48 ↔ 余烬烙剑 +58 | 卡戎熔炉锤 +76 |
| 霜鸦冰堡（3 层） | Lv13 / Lv14, Lv15 | 霜羽鸦、霜甲卫士、霜鸦百夫长 | 伊瑟琳·霜鸦公爵 | 霜羽弯刀 +70 ↔ 冰川巨剑 +82 | 伊瑟琳霜镰 +106 |
| 深渊月井（4 层） | Lv16 / Lv17, Lv18, Lv19 | 星蚀信徒、虚空爬行者、月井祭司 | 厄里倪斯·深渊月主 | 虚牙长戟 +98 ↔ 蚀月战刃 +114 | 厄里倪斯月刃 +144 |

每座副本拥有独立地形/结构布局、主题发生器（`continent_map.py` 参数）、怪物家族与配色、专属小地图/场景样式；普通怪与精英按地图成长表掉落两把稀有配对武器，最终 BOSS 必掉 1 件无归属专属史诗并可在 17 m 合作半径内共享经验；各层保留回城传送门与逐层前进门，最终层仅回城门，形成「进—清—下探—BOSS—回城补给」循环。

### 2.4 野外 5 位游荡 BOSS

野外 BOSS 在各自 3 个 `roam_points_xz` 间开局随机落位、受击后追击与栓绳回巢，被击杀后从当前点轮换到另一个游荡点重生；五者分别位于灰烬/沼泽/熔炉/霜原/深渊区域，兼顾探索遭遇与多人争抢：

| 刷新槽 | BOSS | 游荡点 | 专属史诗掉落 |
| --- | --- | --- | --- |
| `actor.boss_ash_alpha.0` | 烬牙首领 | `(-18,-24)` / `(-13,-31)` / `(-26,-18)` | 卡兹噬牙刃 +24 |
| `actor.boss_bog_colossus.0` | 泥沼巨像 | `(-16,28)` / `(-10,22)` / `(-24,22)` | 沼喉巨棒 +42 |
| `actor.boss_magma_colossus.0` | 熔脉巨像 | `(10,26)` / `(18,30)` / `(6,18)` | 熔心战斧 +66 |
| `actor.boss_frost_roc.0` | 霜鸦巨鹏 | `(18,-28)` / `(26,-28)` / `(8,-24)` | 霜鹏利爪 +94 |
| `actor.boss_eclipse_walker.0` | 蚀月行者 | `(54,0)` / `(60,-4)` / `(46,-7)` | 蚀晶巨刃 +128 |

## 3. 十位 BOSS 机制与可读性

所有 BOSS 沿用服务端权威的 20 Hz Tick：进入预警（`windup`）时快照同步形状（`cone` 扇形 / `ring` 全圆）、半径、朝向、剩余与总预警 Tick、`attack_count`；客户端 `combat_stage.gd` 用扇面/环形网格与 `combat_telegraph_ring.gdshader` 着色器按剩余时间与半径绘制地面预警。BOSS 血量降至 40–50% 触发一次 `enrage`（伤害/移速倍率提升），每 2–3 次攻击触发一次带额外预警 Tick 与更高伤害倍率的环形新星（`nova_every_attacks` / `nova_radius_m`）；合作半径内的存活贡献者共享击杀经验，死亡时掉 1 件无归属史诗（`owner=""`），由先到达并发送原子 `pickup` 的玩家取得，其余玩家收到 `denied(drop_gone/drop_claimed/already_claimed)`，贡献、击杀、掉落、胜者与审计写入 `settlement_audit(kind='boss_kill')` 与 `pickup_claims`。

| BOSS | 地图 | 生命 / 伤害 | 基础预警 | 新星（每 N 次 / 半径 / 预警加成） | 狂怒阈值 / 倍率 | 重生 Tick (s) | 掉落 |
| --- | --- | --- | --- | --- | --- | ---: | --- |
| 烬牙首领 `ash_hound_alpha` | 野外 | 1,900 / 26 | 扇形 2.8 m / 46° / 20 Tick | — | 45% / 伤 1.35 / 速 1.35 | 840 (42) | 卡兹噬牙刃 +24 |
| 泥沼巨像 `bog_colossus` | 野外 | 5,200 / 46 | 环形 3.4 m / 30 Tick | 3 / 4.2 m / +8 Tick | 50% / 伤 1.35 / 速 1.15 | 960 (48) | 沼喉巨棒 +42 |
| 熔脉巨像 `magma_colossus` | 野外 | 8,800 / 72 | 扇形 3.5 m / 50° / 30 Tick | 3 / 4.5 m / +6 Tick | 50% / 伤 1.4 / 速 1.2 | 1,020 (51) | 熔心战斧 +66 |
| 霜鸦巨鹏 `frost_roc` | 野外 | 12,600 / 96 | 扇形 3.5 m / 52° / 26 Tick | 3 / 4.6 m / +5 Tick | 45% / 伤 1.4 / 速 1.35 | 1,080 (54) | 霜鹏利爪 +94 |
| 蚀月行者 `eclipse_walker` | 野外 | 19,000 / 120 | 扇形 3.6 m / 46° / 26 Tick | 2 / 4.7 m / +5 Tick | 45% / 伤 1.4 / 速 1.3 | 1,140 (57) | 蚀晶巨刃 +128 |
| 莫尔根主教 `bishop_morgen` | 蚀骸墓窟·主教寝陵 | 2,400 / 28 | 环形 3.2 m / 26 Tick | 2 / 3.8 m / +6 Tick | 45% / 伤 1.3 / 速 1.2 | 900 (45) | 莫尔根月镰 +32 |
| 沼泽母后 `mire_matriarch` | 沉雾水陵·母后祭潭 | 5,600 / 44 | 扇形 3.6 m / 70° / 26 Tick | 3 / 4.4 m / +6 Tick | 50% / 伤 1.3 / 速 1.2 | 1,020 (51) | 瑟拉潮汐权杖 +50 |
| 卡戎·熔炉暴君 `forge_tyrant` | 熔脊深坑·暴君熔炉 | 9,800 / 78 | 环形 3.8 m / 32 Tick | 2 / 4.8 m / +8 Tick | 45% / 伤 1.4 / 速 1.25 | 1,080 (54) | 卡戎熔炉锤 +76 |
| 伊瑟琳·霜鸦公爵 `frost_duchess` | 霜鸦冰堡·公爵王座 | 13,800 / 104 | 扇形 3.7 m / 48° / 28 Tick | 3 / 4.9 m / +8 Tick | 50% / 伤 1.45 / 速 1.25 | 1,140 (57) | 伊瑟琳霜镰 +106 |
| 厄里倪斯·深渊月主 `abyss_moonlord` | 深渊月井·月主祭坛 | 24,000 / 132 | 环形 4.0 m / 32 Tick | 2 / 5.2 m / +9 Tick | 40% / 伤 1.5 / 速 1.25 | 1,200 (60) | 厄里倪斯月刃 +144 |

**差异化身份**：10 位 BOSS 使用独立生成模型、配色与轮廓（如烬牙首领双头犬、泥沼/熔脉巨像石木与熔岩重甲、霜鸦巨鹏展翼、蚀月行者长袍双刃、主教/母后/暴君/公爵/月主的冠冕/法杖/重锤/月镰），基础预警形态呈 4 环形（主教、泥沼巨像、熔炉暴君、深渊月主）与 6 扇形（烬牙首领、沼泽母后、熔脉巨像、霜鸦巨鹏、蚀月行者、霜鸦公爵）分布，并叠加不同新星周期与狂怒阈值；野外 5 位另有随机游荡/换点重生。

## 4. 资产、数据与工程实现

### 4.1 开源素材评估与来源

| 候选 | 授权与特点 | 本轮结论 |
| --- | --- | --- |
| Quaternius Universal Base Characters / Animation Library | CC0 1.0；写实比例基础体与动作库 | 已在独立[战士原型](WARRIOR_PROTOTYPE.md)中采用并完成来源哈希/CC0 记录；原型位于 `production/art/prototypes/`，**未接入**第一大陆运行时资产 |
| KayKit Adventurers | CC0 1.0；Q 版比例、动作齐全 | 原型阶段已评估，因与暗黑写实比例不一致未采用 |
| PolyHaven | 公开目录以 CC0 HDRI/材质/部分模型为主（本轮未下载入库） | 桌面评估：缺少成套暗黑奇幻角色/怪物骨架与武器动作，主要价值在环境 HDRI/材质；第一大陆全部由参数化程序资产自足，未引入外部环境素材 |
| OpenGameArt | 逐条目混有 CC0/CC-BY/CC-BY-SA/GPL，质量与风格离散（本轮未下载入库） | 桌面评估：可作补充灵感/素材池，但需逐件核验授权、署名与传染性条款及风格统一，不满足本轮「零外部许可依赖 + 统一暗黑风格」批量生产目标，因此未采用 |

**实际来源**：第一大陆 48 件新增资产（25 怪物/10 BOSS + 20 武器 + 3 主城 NPC）全部为 Mini Legend 原创参数化生成（`provenance.license = internal-original`、`external_sources: []`、`review.status = pending` 待人工美术评审）。源规格在 `content/assets/*.json`（经 `tools/content_pipeline/generate_first_continent.py` 生成）与 `production/art/assets/*.json`、`production/art/textures/*.json`；生成器为 `production/generators/continent_creature.py`、`continent_weapon.py`、`continent_map.py`，逐件输出 GLB + 清单与 256² albedo/ORM 程序化贴图。由于外网检索工具在本环境不可用，PolyHaven/OpenGameArt 未做在线实时复核，上述为公开授权常识与仓库既有记录的桌面评估，不构成版权法律意见。

### 4.2 资产与场景指标

| 指标 | 实测 |
| --- | ---: |
| 已发布资产总数 / 第一大陆新增 | 57 / 48（25 怪物、20 武器、3 NPC） |
| 新增资产 LOD0 三角面 | 45,384（全库 LOD0 53,382 / LOD1 34,592） |
| 新增资产 GLB 字节 | 23,295,016（全库 GLB 27,755,772） |
| 地图 GLB（第一大陆 17 张） | 10,590,432 B，均值 622,966 B/张 |
| 客户端生成数据（地图/样式/小地图等） | 871,370 B（`apps/client/generated`） |
| 服务端编译内容 | 409,150 B（`build/server-content/maps.json`，20 图，内容版本 `678ef573bb6811a6e549e8897dd928745f117152b0ada74459bbe1a8fa1d08ef`） |
| 资产/地图接触表 | [BOSS](phase-2/assets/continent-bosses.png) · [怪物](phase-2/assets/continent-monsters.png) · [武器](phase-2/assets/continent-weapons.png) · [NPC](phase-2/assets/continent-npcs.png) |

`production/art/maps/*.json` 为唯一风格源；`make content` 依次重建资产、场景 GLB、小地图与 `apps/client/generated/map_style_*.json`，本轮已完整重跑并确认 17 个客户端样式与生产风格文件逐字节一致。

### 4.3 数据驱动与代码改动

- **内容编译**：新增 `continent_content.py` / `generate_first_continent.py` 与 `test_continent_content.py`，用 Schema 与引用校验保护 17 图、37 传送边、25 怪物、20 武器、4 NPC、6 任务及 48 资产规格；`build_maps.py` 生成客户端公开视图（移除服务端规则字段）与服务端规则视图，并编译怪物 `boss` 配置、地图布局类型、传送门 `min_level`、NPC 服务、任务跨图目标、武器 `trade_peer` 与成长掉落表。
- **服务端（Go 20 Hz，权威）**：`combat.go` 加入野外 BOSS 随机初始游荡点、栓绳追击/回巢、死亡轮换游荡点重生、环形新星预警与 `attack_count`/`warning_total`/`shape`/`radius_m` 快照字段、合作贡献/经验与 BOSS 审计；`growth.go` 增加 `trade_peer` 校验与行商配对交换；`quest.go` 增加 NPC `heal`/`supply`/`trade` 服务、任务链自动推进、跨图任务击杀与持久化；`portal.go`/`world.go` 支持非安全区副本传送门（仍要求可行走）与跨图任务/怪物全局索引；安全区拒绝怪物刷新。
- **客户端（Godot 4.7.2）**：`combat_stage.gd` 支持燕尾/环形预警材质、BOSS 预警与 NPC 服务对话/任务台词；`combat_hud.gd` 接入 NPC 服务对话、任务链与交互按钮；`combat_bag.gd` 显示稀有/史诗武器描述；`world_connection.gd` 接收并保留 `warning_total`/`shape`/`radius_m`/`attack_count`；新增 `combat_telegraph_ring.gdshader` 与 `.gdshader.uid`。
- **验收工具**：新增 `apps/server/cmd/continentprobe`、`apps/client/tests/continent_smoke.gd`、`apps/client/tests/continent_visual_tour.gd`、`tools/first_continent/check.py`、`tools/development/continent-check.sh` 与 Makefile 目标 `continentprobe-build`、`continent-e2e`、`continent-check`。

## 5. 可复现启动与游玩路线

环境固定：Linux x86-64、Go 1.27.5（`GOTOOLCHAIN=go1.27.5`）、Python 3.11.15、Blender 4.5.17、Godot 4.7.2 stable、PostgreSQL 16（Docker `postgres:16`）、Xvfb + Mesa llvmpipe（无 GPU 环境）。需要 `rg`、`xvfb-run` 与 Docker 在 PATH 中。

```bash
# 1) 重建并校验内容/资产/地图，导入 Godot，编译服务端与探针
export PATH="<含 rg 的目录>:$PATH"
make client-import server-build continentprobe-build \
  GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64 \
  BLENDER_BIN=/path/to/blender GO_BIN=go PYTHON_BIN=.venv/bin/python

# 2) 一条命令运行第一大陆验收（一次性 PostgreSQL 16 + 真实 Go + Godot）
xvfb-run -a -s '-screen 0 1280x800x24' make continent-e2e \
  GODOT_BIN=/root/.local/share/mini-legend-tools/Godot_v4.7.2-stable_linux.x86_64 \
  BLENDER_BIN=/usr/local/bin/blender GO_BIN=go PYTHON_BIN=.venv/bin/python

# 或运行完整本地无设备门禁（client-check + content-test + server-check + continent-e2e）
make continent-check GODOT_BIN=... BLENDER_BIN=... GO_BIN=go PYTHON_BIN=.venv/bin/python
```

**手动启动与游玩**（与验收脚本使用同一套真实入口）：

```bash
# 终端 A：启动 PostgreSQL 16 后启动 17 图区服（默认主城，全部 17 张大陆地图）
DATABASE_URL='postgres://postgres:...@127.0.0.1:5432/postgres?sslmode=disable' \
build/bin/mini-legend-server -addr 127.0.0.1:8080 -content build/server-content/maps.json \
  -map map.embermoon_city -instances 1 -realm-name '余烬月城' \
  -maps map.embermoon_city,map.embermoon_wilds,map.bonecrypt_1,map.bonecrypt_2,map.drowned_mire_1,map.drowned_mire_2,map.drowned_mire_3,map.cinder_forge_1,map.cinder_forge_2,map.cinder_forge_3,map.frostcrow_keep_1,map.frostcrow_keep_2,map.frostcrow_keep_3,map.abyssal_moonwell_1,map.abyssal_moonwell_2,map.abyssal_moonwell_3,map.abyssal_moonwell_4

# 终端 B：用 Godot 打开正式账号入口
/path/to/Godot --path apps/client    # 入口默认连接 http://127.0.0.1:8080，注册/登录/建角后进入
```

**推荐首通路线**：余烬月城出生 → 与守备长埃尔文接取「灰烬林道试炼」→ 塞拉/布兰了解治疗与补给、找行商了解换装 → 北侧月门出城到余烬边关 → 自动/手动清灰烬林道 5 猎犬 2 树皮妖（首掉稀有武器并装备）→ 回城复命并接「蚀骸墓窟的号令」→ 沿主线等级门槛依次进入蚀骸墓窟（Lv3）→ 沉雾水陵（Lv6）→ 熔脊深坑（Lv10）→ 霜鸦冰堡（Lv13）→ 深渊月井（Lv16，4 层）完成六段契约；途中可沿野外支路挑战 5 位游荡 BOSS、探索东侧隐藏秘境并经由行商把稀有武器换为配对武器，最终在月井尽头讨伐厄里倪斯·深渊月主。

## 6. 验收测试、实测与证据

### 6.1 自动化与命令

| 检查 | 命令 | 结果 |
| --- | --- | --- |
| 内容/音频单测 | `make content-test`（`unittest discover -s tools/content_pipeline` + 音频） | 51 项内容测试 + 7 项音频测试通过（148.2 s + 3.0 s） |
| 服务端单测 | `make server-check`（`go test -race ./...` + `go vet ./...`） | 通过（新增 `continent_test.go` 4 项：安全区拒绝刷怪、游荡 BOSS/环形新星快照、行商换装、跨图任务击杀） |
| 资产管线单测 | `make phase2-asset-test` | 37 项通过（417.6 s，已更新以覆盖 57 件资产/228 张贴图/角色身高，Blender 生成器与战士原型均包含） |
| 客户端无头冒烟 | `make client-check`（Godot `--import` 后 7 个 smoke 脚本） | 通过（phase0/assets/maps/touch_move/mobile_entry/world_connection/realm_entry） |
| 第一大陆端到端 | `make continent-e2e`（`tools/first_continent/check.py`） | 通过，端到端总计 574.64s（fresh+resume 97.05s、portals 4.28s、smoke 90.64s、tour 146.51s、bosses 233.65s） |
| 完整本地门禁 | `make continent-check` | 通过（make continent-check 全量日志 `build/ci/continent-check.log`（2026-12-22T16:46:59Z–17:03:26Z，约 987 s）；e2e result.json 总计 574.64s） |

`check.py` 场景说明：

- `fresh`：Go 探针以真实 HTTP/WebSocket API 注册新账号、创建角色、进入主城；调用治疗/补给/行商/任务链接口；验证安全区免伤与野外等级门；击杀首怪验证首掉限时归属（击杀者 `owner == self`，同行者 `not_owner`）；拾取装备、自动战斗清 5 猎犬 2 树皮妖、回城复命、配对交易、换装攻击力变化、断线重连；随后向服务端发 SIGTERM 验证干净停机，重启后探针 `resume` 验证角色坐标、成长、任务与存活状态，并直接查询 PostgreSQL（Schema ≥8、角色/任务/装备、`pickup_claims`、`settlement_audit`、`position_checkpoints`）。
- `portals`：探针逐一使用第一大陆全部 37 条传送边，断言 `notice == to`、到达坐标在目标出生点 1.2 m 内、耗时 >0、覆盖全部 17 图与等级门。
- `smoke`：Godot 真实 `RealmEntry` 注册/建角进入，模拟触控摇杆走到 4 位 NPC（使用 HUD 交互按钮与对话/服务事件），步行至城市传送门切到野外，自动战斗完成 5 猎犬 2 树皮妖进度、处理倒地复活，拾取并打开行囊穿戴首掉武器（验证攻击力提升与模型/属性变化），沿安全路线避开怪群返回城市、按 E 传送、向队长复命；采集 10 张 960×540 截图、帧时、绘制调用、图元、内存；查询 PostgreSQL 验证地图/等级/装备/任务/领取记录。
- `tour`：按真实玩法登录后在主城、野外、隐藏秘境、15 个副本楼层及 10 个 BOSS 竞技场实拍 24 张截图；玩家/BOSS 位置取实时数据库游荡点；抢在真实预警 `windup` 帧截取并核对 `telegraph` 形状/半径/材质与 `attack_count`（NPC/BOSS 均渲染；记录帧时/draw calls/图元/内存）。
- `bosses`：10 个 BOSS 各由 6 名独立客户端组队实战（尖兵先以安全观察点定位野外游荡初始点，再落位 6 人；战斗/走位/闪避/攻击/闪避环形新星），逐项断言 BOSS 身份/血量/队伍规模、基础预警与新星遥测、狂怒事件、死亡、无归属史诗掉落、两名贡献者并发拾取一成一败（`drop_gone` 或等价拒绝）、胜者行囊实得、烬牙首领被击杀后轮换到不同游荡点重生且 Tick 差在 4 Tick 内；PostgreSQL 断言每个 BOSS 的 `settlement_audit(kind='boss_kill')`（地图/物品/击杀者/贡献者均 >0 且胜者在贡献者中）、`pickup_claims` 唯一归属与恰好 10 条审计。

### 6.2 最终端到端实测（2026-12-22T17:03:26+00:00）

运行环境：Linux x86-64（kernel 3.10.0-1160.95.1.el7.x86_64，128 逻辑核）；Godot 4.7.2.stable.official.ed1daf0bf；Python 3.11.15；Go 1.27.5（GOTOOLCHAIN=go1.27.5）；临时 PostgreSQL 16.16 容器；Xvfb `DISPLAY=:99`；渲染器 Godot gl_compatibility under Xvfb (Mesa llvmpipe software rasterizer)。

- **场景回执**（[result.json](first-continent/result.json)）：
  - `fresh` + `resume`（97.05s）：新账号 `cont_f678fa_a` 注册角色并进入主城；`healed`/`supplied`/`trade_unavailable` 服务事件与等级门 `level_too_low` 正常；首掉 `item.cryptbone_blade` 归属 `self` 且同行者 `not_owner`；自动战斗清 5 猎犬 2 树皮妖并升到 Lv.5（共击杀 11、倒地 0 次），复命事件 `completed` 发放 180 XP 并自动接取下一段 `quest.embermoon_02_crypt_captain`；行商将 `item.cryptbone_blade` 换为 `item.gravewarden_axe`（+18 攻击），换装攻击 `92→110`（+18）；断线重连与 SIGTERM 干净停机/同端口重启后 `resume` 坐标漂移 0.00 m（≤1.2 m），Lv.5 / `drop.1` / 攻击 110 / 任务 `quest.embermoon_02_crypt_captain` / 存活 True 一致。PostgreSQL Schema v8：角色落库 `map.embermoon_city`、Lv.5、装备 `item.gravewarden_axe`、任务状态 `active`、首掉 claim `d51a7608-0ce0-4f0d-9792-cf52088f0c34|map.embermoon_wilds|item.cryptbone_blade`、transfer 审计 `portal.city_to_wild,portal.wild_to_city`、检查点地图 `map.embermoon_city,map.embermoon_wilds`。
  - `portals`（4.28s）：37/37 条大陆传送边逐一提交成功，`notice == to`、到达落点与目标出生点误差均 ≤1.2 m，覆盖 17 图与全部门槛。
  - `smoke`（90.64s）：Godot 真实 `RealmEntry` 新号进入 + 模拟触控走/点/拖：4 位 NPC 服务（healed/supplied/行商空囊 `trade_unavailable`）、接取任务、步行至月门传送野外、自动战斗进度 [5, 2]（Lv.4，倒地 0 次）、首掉 `item.cryptbone_blade` 入包并在行囊穿戴（攻击 84→96，+12）；回程安全路线无额外清怪（0 杀/倒地 0 次/0.3s），按 E 回城、复命（180 XP）并持久化（`map.embermoon_city`、Lv.5、装备 `item.cryptbone_blade`、任务 `completed`、claims 5）；采样 1369 帧，均值 50.40 ms（19.8 FPS），P50/P95/P99/max = 47.90/69.83/81.42/145.39 ms，峰值 166 draw calls / 1111 objects / 137945 primitives，静态/峰值内存 157.6/202.1 MB，渲染器 `gl_compatibility` / opengl3 / llvmpipe (LLVM 12.0.0, 256 bits)，视口 [960.0, 540.0]；10 张截图见 [shots/smoke](first-continent/shots/smoke/)。
  - `tour`（146.51s）：24/24 张 960×540 实拍（主城 2、野外月门/隐藏秘境 2、15 层副本 15、10 个 BOSS 预警 10；其中 10 张 BOSS 截图全部断言 `telegraph.ring_material_present=true` 与对应形状/半径：bonecrypt_2_boss ring 3.8m/2；drowned_mire_3_boss cone 3.6m/1；cinder_forge_3_boss ring 4.8m/2；frostcrow_keep_3_boss cone 3.7m/1；abyssal_moonwell_4_boss ring 5.2m/2；wilds_boss_ash_hound_alpha cone 2.8m/0；wilds_boss_bog_colossus ring 3.4m/1；wilds_boss_magma_colossus cone 3.5m/1；wilds_boss_frost_roc cone 3.5m/1；wilds_boss_eclipse_walker cone 3.6m/1）；帧 P50 范围 42.42–69.78 ms，峰值 draw calls 最大 160，静态内存 158.3–159.8 MB；截图见 [shots/tour](first-continent/shots/tour/)。
  - `bosses`（233.65s）：10/10 BOSS 由 6 人队击杀，全部通过基础扇形/环形预警遥测、新星遥测、狂怒事件、死亡、无归属史诗掉落、两名贡献者并发竞夺（胜者实得、败者 `drop_gone`/等价拒绝）、烬牙首领换点重生 Tick（839 Tick，期望 840±4）与 PostgreSQL `settlement_audit(kind='boss_kill')`（10 条唯一审计、贡献者 5–6 人均 >0、击杀者/地图/物品一致且胜者在贡献者中）与 `pickup_claims` 唯一归属断言；逐 BOSS 明细见下表与 [receipts/bosses.json](first-continent/receipts/bosses.json)。

| BOSS 模板 | 地图 | 生命 | 用时 (s) | 遥测签名数 | 史诗掉落 | 游荡重生 |
| --- | --- | ---: | ---: | ---: | --- | --- |
| `monster.abyss_moonlord` | `map.abyssal_moonwell_4` | 24000 | 36.3 | 2 | item.erinys_moonblade | — |
| `monster.bishop_morgen` | `map.bonecrypt_2` | 2400 | 6.5 | 2 | item.morgen_moonscythe | — |
| `monster.forge_tyrant` | `map.cinder_forge_3` | 9800 | 20.9 | 2 | item.karon_forgehammer | — |
| `monster.mire_matriarch` | `map.drowned_mire_3` | 5600 | 12.1 | 2 | item.serla_tidescepter | — |
| `monster.ash_hound_alpha` | `map.embermoon_wilds` | 1900 | 44.8 | 1 | item.kaz_fangblade | 839 Tick（roam=True, moved=True） |
| `monster.bog_colossus` | `map.embermoon_wilds` | 5200 | 17.2 | 2 | item.bogmaw_greatclub | — |
| `monster.eclipse_walker` | `map.embermoon_wilds` | 19000 | 27.8 | 2 | item.eclipse_shardblade | — |
| `monster.frost_roc` | `map.embermoon_wilds` | 12600 | 22.7 | 2 | item.frostroc_talon | — |
| `monster.magma_colossus` | `map.embermoon_wilds` | 8800 | 19.1 | 2 | item.magma_heart_axe | — |
| `monster.frost_duchess` | `map.frostcrow_keep_3` | 13800 | 20.7 | 2 | item.yselin_frostscythe | — |

- **证据归档**：[shots/smoke](first-continent/shots/smoke/)（10）· [shots/tour](first-continent/shots/tour/)（24）· [receipts](first-continent/receipts/)（fresh/resume/portals/bosses/smoke-summary/tour-summary）· [logs](first-continent/logs/)（continent-check.log、asset-test.log、server*.log、probe 日志）· [content-build.log](first-continent/logs/content-build.log)。渲染均为软件光栅 `llvmpipe (LLVM 12.0.0, 256 bits)`，真机 GPU/触控帧时未测。


### 6.3 画面与人工观察

- 主城与传送门广场：月泉石砌广场、日晷塔与金色门柱/传送门户可读，NPC 世界牌与交互提示清晰；触屏摇杆路径在 4 位 NPC 与传送门间可实际走通。
- 野外与秘境：`wilds_road` 展示边关月门石柱、石板古道与路牌，营地安全区与灰烬林道怪群可辨认；`wilds_hidden` 展示隐藏空地的月井祭司/虚空爬行者战斗与晶簇边界。
- 副本与 BOSS：10 个 BOSS 战斗均出现对应扇形/环形地面预警、血条与蓄力倒计时；新星环形预警通过 `combat_telegraph_ring.gdshader` 清晰覆盖范围；BOSS 独立模型与配色在 5 个主题副本中可区分。
- 触控/UI：10 张 smoke 截图覆盖登录、主城对话、服务反馈、战斗、行囊换装、传送回城与复命；HUD 目标卡、任务卷轴、摇杆、技能/普攻/交互按钮在 960×540 下无重叠。

截图归档见 `docs/reports/first-continent/shots/`（smoke 10 张 + tour 24 张），原始回执与日志见 `receipts/` 与 `logs/`。

## 7. 缺口与未验证项

1. **真机与外部网络未验证**：本轮全部在 Linux 容器 + Xvfb + Mesa llvmpipe 软件渲染下运行，未在 Android/iOS 真机或真实 GPU 上测量触控手感、帧率、发热、内存/显存；未验证真实 WSS/移动弱网、多区服长时容量与生产部署。性能数字仅作本地回归基线。
2. **人工评审未完成**：第一大陆 48 件资产仍为参数化原创低模/程序贴图（`review.status = pending`），尚未经人工美术/声画评审与 5 位首次体验者测试；战士原型与开源角色评估未接入正式角色/怪物资产。
3. **功能深度与重复体验**：主城军需官 `supply` 目前与治疗者同样只是满血恢复（无消耗品/弹药/增益库存）；任务均为击杀型、无日常/支线/随机事件；BOSS 无阶段变身/召唤/多目标机制，装备仅单武器槽，行囊 6 格；副本为共享开放实例（无独立排队/匹配/掉落分配），未做随机词缀或装备强化；这些是可玩闭环之外的后续扩展项。
4. **性能与带宽**：`tour`/`smoke` 的帧时来自软件光栅（llvmpipe），50–90 ms 级别不代表真机；64 会话密集自动 stack 的 Phase 6 下行 P95 ~70 KiB/s 缺口仍按既有记录追踪，第一大陆 17 图多实例长时压力与内存增长未在本轮覆盖。
5. **资产/内容规模**：17 张地图中野外 144×104 m、副本 80×64 m 为紧凑尺度；五座副本复用同一套「入口—三室—BOSS 场」结构语法与若干通用材质参数，靠主题色板/地标/怪物/BOSS 组合区分；后续如需更大世界应评估流式加载/分线而非继续增大单图。
6. **工具环境注意**：本容器默认 PATH 中无 `rg`，执行 Makefile 客户端门禁需将 `rg` 所在目录加入 PATH（见复现命令）；`make continent-check` 依赖 Docker 拉取/运行 `postgres:16`（离线环境需预置镜像）。

## 8. 下一步

1. 以本报告与截图/回执交付产品负责人与美术/音频评审，确认第一大陆视觉、手感与数值曲线后放行或提出整改。
2. 在真机与真实网络环境按现有设备清单采集帧时/内存/触控/弱网与 17 图多人压力数据，针对移动端优化 draw call/贴图/模型 LOD 与 HUD 触控热区。
3. 优先补齐可感知内容缺口：军需官消耗品补给、BOSS 第二阶段/召唤或需走位打断的机制、更多任务类型与隐藏探索奖励，以及野外/副本外的成长支线，再扩展第二大陆并保持内容编译/资产管线复用。
