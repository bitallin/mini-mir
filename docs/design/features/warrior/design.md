# 战士职业技能与动作战斗设计（Warrior Class Combat Kit & Action Combat）

**Status:** implemented（工程与端到端验收完成，产品负责人验收与外部评审待采集） · **Updated:** 2026-12-24

> **2026-12-27 更新（ADR-023）**：本文「20/25 条动作片段 + 普攻三连击 a/b/c + 每技能独立片段」的描述已被统一攻击循环取代——普攻与全部非位移攻击技能共用唯一 `attack_overhead`（27 帧，右手单手纵劈 + 前跨弓步），仅保留 `skill_wild_charge`/`skill_iron_vow`/`skill_battle_trance` 专属手势；`combat_feel.gd` 的 `COMBO_ACTIONS` 与 `combat_skill_fx.gd` 的技能动画表已删除，技能差异只留在 VFX/SFX/受击反馈。下文 §8.4 及更早章节中关于三连击、独立技能片段与 25 条动作集的描述为 2026-12-24/25 的历史记录，已失效；现行设计见 [warrior_attack_cycle.md](../combat/warrior_attack_cycle.md) 与 [验收报告](../../../reports/warrior-attack-system/REPORT.md)。
[GDD](../../GAME_DESIGN.md) · [UI 规范](../../UI_UX_DESIGN.md) · [角色系统](../character/design.md) · [战斗切片](../combat/design.md) · [技能套件验收](../../../reports/WARRIOR_COMBAT_KIT.md) · [动作战斗验收](../../../reports/WARRIOR_ACTION_COMBAT.md) · [双体型与 Boss/PvP 验收](../../../reports/WARRIOR_RIGS_AND_VERSUS.md) · [ADR-016](../../../decisions/README.md) · [ADR-017](../../../decisions/README.md) · [ADR-018](../../../decisions/README.md)

## 1. 目标与边界

目标：在既有 Go 20 Hz 权威服务端、协议 2、PostgreSQL 16（当前 Schema v9）与 Godot 4.7.2 管线上，把“单一起手技能 + 通用扇形伤害”升级为一套**暗黑奇幻风格、可扩展、具备实际可玩性的战士职业技能体系（Warrior Class Combat Kit）**：

1. **保留沉默/传奇战士的操作精髓**：近战压迫感、走位博弈、隔位刺杀、普攻强化、蓄力爆发、技能衔接、野蛮冲撞打断与眩晕窗口。
2. **形成完整技能矩阵**：主动伤害、主动增益、主动蓄力（触发）、主动位移控制、开关姿态、被动触发、被动属性；每个技能有清晰定位、可读的触发/范围/时序与真实战斗收益，不做无意义技能堆砌。
3. **数据驱动与职责解耦**：技能配置（`content/skills/*.json` + `content/character/core.json`）、命中几何（`skill_runtime.go`）、伤害结算（`character.go`/`combat.go`）、状态效果（Buff/Debuff/姿态）、网络同步（协议 2 加法字段）与视听表现（`combat_skill_fx.gd` + 原创 SVG/程序化音效）分层实现。
4. **服务端权威**：学习/升级/快捷栏/姿态开关/施法/冷却/魔法/位移/命中/眩晕/破甲/蓄力引爆/伤害与死亡奖励全部由 Go 服务端判定；客户端只做输入、预测性表现与权威快照渲染。
5. **完整接入正式流程**：角色面板技能页（13 技能双列列表 + 详情 + 学习/升级/开关/快捷栏）、HUD 四技能弧、世界战斗、怪物/Boss 交互、持久化与重连恢复、自动化验收与视觉证据。
6. **动作战斗与打击感（2026-12-24 扩展）**：正式角色资产 20 条动作片段（三连击 + 10 个主动技能 + 基础 locomotion/受击/眩晕等），普攻三连击 a→b→c 衔接与各技能独立起手/命中姿态；服务端权威 **6 Tick 最后输入缓冲 + 2 Tick 后摇取消**；客户端 3D 武器拖尾、命中闪光、残影、hit-stop、镜头轻推、暴击浮字与 10 声部空间音效；低档画质降级与可复现动作/特效预览、无头冒烟和端到端断言。
7. **双体型、完整动作状态机与 Boss/PvP 实战（2026-12-24 扩展）**：男/女双正式骨架（同一 24 骨骼挂点契约，女性由规范源骨架真实姿态增量重定向）、25 条动作片段（补 `combat_idle/run/turn/knockback/revive`）与客户端 locomotion 状态机；角色创建可选体型并持久化（Schema v9 `characters.body`）；双客户端 Boss 与 PvP 实机端到端验收。

**非目标（本切片不做）**：多职业/转职、独立女性骨架（当前为同拓扑双体型 + 真实重定向，非独立骨骼拓扑）、Quaternius 71 骨骼原型接入正式世界、技能树分支、符文/铭文、连招输入指令（搓招）、自由连段取消到闪避/移动、根运动、逐武器独立动作集、蓄力长按读条、多段浮空/击飞物理、独立怪物受击硬直动作集、团队光环、装备技能词缀、PVP 红名爆装。上述扩展在 [第 10 节](#10-扩展边界与后续) 划定进入条件。

## 2. 调研记录与品类依据

> **联网调研记录（如实说明）**：本环境 `WebSearch` 对“热血传奇 战士 技能 机制”与“classic Mir2 warrior skills design”均返回空结果；`WebFetch` 访问外部站点被网络策略阻断（`Unable to verify if domain ... is safe to fetch`）。因此未能在线抓取原文或引用外部链接；以下为对经典传奇/沉默版本、暗黑系列与现代 ARPG 公开品类结构的归纳，以及仓库既有 [游戏设计](../../GAME_DESIGN.md)、[角色系统](../character/design.md)、[战斗切片](../combat/design.md)、[第一大陆评审](../../../reports/FIRST_CONTINENT.md) 与 [美术方向](../../ART_DIRECTION.md) 的延续。**未复制任何外部素材、代码、数值表或文本**；所有图标、音效与特效均为仓库内原创/程序化生成。

| 来源类型 | 经典做法 | 本作采用 | 明确规避 |
| --- | --- | --- | --- |
| 《热血传奇》/ Mir2 战士 | 攻杀剑术（普攻概率追加伤害）、刺杀剑术（隔位直线穿刺、无视部分防御）、半月弯刀（大范围横扫清怪）、烈火剑法（蓄力附刃，下一击爆发）、野蛮冲撞（位移撞击/眩晕/打断）、开天斩（重斩爆发）、逐日剑法（远程火焰剑气） | 保留七个标志性技能的**功能原型与操作记忆点**：普攻触发、直线隔位、宽弧清群、附刃蓄力、冲撞控制、重斩处决、远程火浪；用现代数据驱动与可读前摇/命中时序重新实现 | 不照搬“技能等级靠熟练度刷”、不复制像素素材/原版数值、不做无上限数值膨胀与必中秒杀 |
| 我本沉默 / 沉默衍生 | 低倍率长线养成、走位与卡位、隔位刺杀、卡烈火、野蛮冲撞抢位/打断、战士靠操作与装备积累形成压迫 | 低倍率但每招有明确用途；隔位刺杀需保持 1.8 m 外距离拿额外伤害；烈火可预蓄后接开天/逐日；冲撞可打断 Boss 预警；姿态开关提供攻防取舍 | 不做“无脑一键连招”、不让单一技能在所有场景最优 |
| 《暗黑破坏神》II–IV 近战 | 资源管理、冷却/充能、位移+控制、易伤/破甲窗口、技能联动与清晰命中反馈；动作前摇/命中帧/后摇可读 | 统一 MP 资源 + 冷却 + 前摇/命中/后摇；破甲/日灼/眩晕制造爆发窗口；烈火附刃作为“下一次命中”触发；命中时序与 VFX 对齐 | 不做海量词缀/技能符文组合；不把技能做成纯数值倍率表 |
| 现代移动 ARPG / MMO | 4 格快捷栏、清晰禁用原因、触控大按钮、低档画质保留信息、多人同屏可读性 | 沿用 4 格快捷栏与 HUD 四技能弧；技能页双列全览 + 详情；每个技能独立图标/音效/地面特效；低档关闭次级粒子但保留范围与命中提示 | 不做技能轮盘/多页快捷栏；不做遮挡视野的巨型粒子与屏幕闪白 |

**设计结论**：以“**普攻与攻杀维持节奏 → 走位刺杀/半月清群 → 烈火蓄力 → 开天/逐日释放 → 冲撞打断与创造窗口 → 姿态与壁垒取舍**”构成战士核心战斗循环；13 个技能（9 个主动 + 1 个开关 + 3 个被动，其中 1 个被动为触发型）覆盖 PvE 刷怪、Boss 战、PvP 单挑与多人团战，且每个技能都能在正式流程中学习、升级、配置与实战。

## 3. 职业定位与核心战斗循环

### 3.1 职业定位

- **身份**：余烬月城守夜军团的近战先锋（烬刃战魂）。以剑为轴，靠贴身压迫、位置判断与爆发窗口取胜。
- **优势**：高单体爆发（烈火附刃 + 开天斩/逐日剑法）、强清群（半月弯刀/焰轮斩/逐日剑法）、唯一硬控与打断（野蛮冲撞）、可切换攻防姿态、处决残血目标。
- **代价**：技能均需近身或直线站位；MP 池有限（Lv1 60 / 每级 +10，基础回复 2/s）；重招冷却较长（开天斩 11 s、逐日剑法 16 s）且耗蓝高，需要规划释放时机；无远程持续输出与团队治疗。
- **PvE**：清群用半月/焰轮；精英/Boss 用烈火→开天/逐日爆发，冲撞打断预警；攻杀与刺杀补足普攻循环。
- **Boss**：观察预警前摇，用野蛮冲撞打断（将怪物打入恢复/硬直）或侧移躲避；破甲/日灼窗口内衔接烈火附刃与高倍率技能打出爆发；残血用开天斩处决。
- **PvP 单挑**：刺杀剑术 50% 破甲与隔位 +25% 伤害惩罚贴脸；野蛮冲撞 1 s 眩晕打断对手施法/挥击；烈火附刃后接开天斩/逐日剑法打爆发；战意姿态提高压制但降低防御，需权衡。
- **多人团战**：半月/逐日直线穿透多人；冲撞打断关键目标并制造集火窗口；开天斩破甲放大队友物理伤害；自身用守夜壁垒与战意姿态选择前排承伤或侧翼切入。

### 3.2 核心战斗循环

```
普攻（攻杀剑术概率触发） ── 回复/维持 MP ──┐
      │                                    │
      ├─ 走位保持 1.8m+ → 刺杀剑术（隔位 +25%，50% 破甲）
      ├─ 被围/清群 → 半月弯刀（230° 宽弧） / 焰轮斩（150° 火弧 + 余温）
      ├─ 预蓄 → 烈火剑法（烈焰附刃 5s） → 下一次命中引爆
      │         └─ 开天斩（处决 + 破甲） / 逐日剑法（远程火浪 + 日灼） / 普攻收尾
      ├─ 敌人预警/贴近 → 野蛮冲撞（位移 + 1s 眩晕 + 打断怪物前摇）
      └─ 生存/取舍 → 守夜壁垒（防御/减伤） / 战意姿态（攻速/攻击/移速换防御）
```

### 3.3 操作策略与技巧上限

1. **隔位刺杀**：刺杀剑术为 3.2 m 窄直线（半宽 0.9 m），目标距离 ≥1.8 m 时额外 +25% 伤害并 50% 无视防御；贴脸释放仍可命中但失去距离加成，鼓励后撤半步或利用怪物停步距离。
2. **卡烈火**：烈火剑法随普攻同步挥砍（造成一次正常攻击伤害）并施加 5 s `buff.fire_blade`；下一次任意伤害命中（普攻/主动伤害/冲撞）都会引爆额外火焰伤害并溅射 1.8 m。可在开天斩/逐日剑法前接烈火，形成爆发窗口；附刃期间若未命中会自然过期。
3. **冲撞打断**：野蛮冲撞沿朝向冲刺至多 3.2 m，命中路径附近目标造成伤害并施加 1 s 眩晕；对怪物会打断其预警前摇并使其进入 1 s 恢复硬直；对玩家会打断其当前挥击/施法并禁止移动/普攻/施法 1 s。
4. **破甲与日灼窗口**：开天斩对命中玩家施加 8 s 破甲（防御 -10）；逐日剑法施加 7 s 日灼（防御 -4、火焰抗性 -15%）；两者与烈火附刃/刺杀破甲叠加，形成 PvP 击杀窗口。
5. **处决**：开天斩对生命 ≤35% 的目标额外 +35% 伤害，适合收尾；对 Boss 残血阶段收益显著。
6. **姿态取舍**：战意姿态为开关技能，开启后攻击 +10、攻速 +8%、移速 +4%，但防御 -4、受怪减伤 -5%；可随时关闭，死亡/复活后姿态保留（持久化于角色进度），由玩家主动管理。
7. **资源节奏**：Lv5 MP 100、回复 2/s；重招（开天 20、逐日 24、烈火 14）需要规划；半月（8）与刺杀（9）低耗，配合普攻与攻杀维持循环；守夜壁垒 15 用于承伤窗口。
8. **攻击附加与输入缓冲**：伤害/附刃类主动技能为**攻击附加技能**，没有独立的 `cast_ticks / impact_ticks` 前摇，直接使用普通攻击的攻速缩放总时长与基础命中 Tick（默认 18/4，受攻速压缩），在普攻或另一个攻击附加技能挥击期间任意时刻按下都会被记住并在下一次挥击生效；独立施放类技能（守夜壁垒、野蛮冲撞）与开关技能保留各自前摇/手势，仍仅在剩余 ≤6 Tick 时缓冲，过早按键返回 `denied reason=casting`。当前命中已结算后，缓冲技能可在最后 2 Tick 后摇（0.1 s）内提前起手；死亡/眩晕/断线/复活/恢复会清空缓冲，防止控制结束后自动释放。

## 4. 技能矩阵

### 4.1 总览（13 技能）

| # | 技能 ID | 名称 | 类型 | 解锁 | 上限 | 定位 | 核心机制 | 主要场景 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | `skill.flame_wheel` | 焰轮斩 | 主动·伤害 | Lv1（初始） | 5 | 起手火弧清群 | 150° 扇形 2.4 m，150%+15%/级 火焰，命中后 6 s 余温（攻击 +6、火伤 +10%） | PvE 清群、起手 |
| 2 | `skill.moon_cleave` | 月弧斩 | 主动·伤害 | Lv2 | 5 | 快速低耗补刀 | 130° 扇形 2.0 m，115%+12%/级 暗影，随普攻同步出手 | 补刀、走位穿插 |
| 3 | `skill.iron_vow` | 守夜壁垒 | 主动·增益 | Lv2 | 1 | 防御爆发 | 10 s 防御 +12、受怪减伤 +10%，CD 15 s | 承伤、Boss 重击 |
| 4 | `skill.ember_heart` | 余烬之心 | 被动·属性 | Lv1 | 5 | 生存被动 | 每级生命上限 +14、受怪减伤 +1% | 全场景 |
| 5 | `skill.night_instinct` | 守夜直觉 | 被动·属性 | Lv1 | 5 | 输出被动 | 每级暴击率 +2%、攻速 +1% | 全场景 |
| 6 | `skill.slaughter_sword` | 攻杀剑术 | 被动·触发 | Lv1 | 5 | 普攻强化 | 普攻命中 20%+4%/级 触发攻杀：额外 35%+7%/级 物理伤害；连续 8 次未触发后下次必触发（保底） | 全场景普攻循环 |
| 7 | `skill.battle_trance` | 战意 | 主动·开关 | Lv2 | 1 | 攻防取舍姿态 | 开启：攻击 +10、攻速 +8%、移速 +4%、防御 -4、受怪减伤 -5%；可随时开关 | 压制、追击、刷怪 |
| 8 | `skill.half_moon` | 半月弯刀 | 主动·伤害 | Lv2 | 5 | 宽弧清群 | 230° 扇形 2.2 m，110%+10%/级 物理，CD 2 s，MP 8 | PvE 群怪、团战 |
| 9 | `skill.pierce_thrust` | 刺杀剑术 | 主动·伤害 | Lv2 | 5 | 隔位穿刺 | 3.2 m 窄直线（半宽 0.9 m），135%+12%/级 物理，50% 破甲，≥1.8 m 额外 +25% | PvP、精英、走位 |
| 10 | `skill.fire_sword` | 烈火剑法 | 主动·攻击附加 | Lv3 | 5 | 挥砍附刃 | 随普攻挥砍并施加 5 s 烈焰附刃，下一次命中引爆 90%+15%/级 火焰伤害并 1.8 m 溅射 60% | Boss、PvP 爆发 |
| 11 | `skill.wild_charge` | 野蛮冲撞 | 主动·位移控制 | Lv3 | 5 | 位移/眩晕/打断 | 冲刺至多 3.2 m，80%+8%/级 物理，命中 1.3 m 内目标并眩晕 1 s；打断怪物前摇 | PvP、Boss 打断、追击 |
| 12 | `skill.sky_cleave` | 开天斩 | 主动·伤害 | Lv4 | 5 | 重斩处决 | 3.2 m 直线（半宽 1.3 m），220%+18%/级 物理，≤35% 生命额外 +35%，施加 8 s 破甲 | Boss、PvP 收尾 |
| 13 | `skill.sun_chase` | 逐日剑法 | 主动·伤害 | Lv5 | 5 | 终极火焰剑气 | 5.0 m 直线（半宽 1.2 m），250%+20%/级 火焰，施加 7 s 日灼（防御 -4、火抗 -15%） | Boss、团战、清群 |

> 类型说明：`kind` 仍为 `active`/`passive`；`effect` 扩展为 `damage / buff / imbue / dash / toggle`；被动可携带 `proc` 触发配置。开关技能在面板/HUD 显示为“开关”，触发型被动显示为“被动·触发”。
>
> **攻击附加规则（2026-12-27）**：所有 active `damage` / `imbue` 技能（焰轮斩、月弧斩、半月弯刀、刺杀剑术、烈火剑法、开天斩、逐日剑法）定义中不再携带 `cast_ticks / impact_ticks`，运行时直接复用普通攻击的挥击窗口（`effective_swing_ticks(swing_ticks, attack_speed)` 与基础 `impact_ticks`），目标选取也与普攻一致；技能范围/倍率/附加效果在该次攻击命中时结算。只有 `buff`（守夜壁垒）与 `dash`（野蛮冲撞）保留独立前摇。

### 4.2 学习与成长体系

- **技能点**：沿用 `skill_points_initial=1`、每级 +1；升级消耗技能点 + 金币。金币学习新战技、技能点用于被动/开关与升级，使玩家在 Lv5 前即可体验完整主动循环，同时保留构筑取舍。
- **学习/升级成本**（金币与技能点）：

| 技能 | 学习 | Lv1→2 | Lv2→3 | Lv3→4 | Lv4→5 |
| --- | --- | --- | --- | --- | --- |
| 攻杀剑术 | 1 点 · 10 金 | 1 点 · 25 金 | 1 点 · 40 金 | 2 点 · 70 金 | 2 点 · 100 金 |
| 战意 | 1 点 · 10 金 | —（1 级满） | — | — | — |
| 半月弯刀 | 10 金 | 1 点 · 30 金 | 1 点 · 50 金 | 2 点 · 80 金 | 2 点 · 120 金 |
| 刺杀剑术 | 15 金 | 1 点 · 35 金 | 1 点 · 55 金 | 2 点 · 85 金 | 2 点 · 125 金 |
| 烈火剑法 | 15 金 | 1 点 · 45 金 | 1 点 · 65 金 | 2 点 · 95 金 | 2 点 · 135 金 |
| 野蛮冲撞 | 15 金 | 1 点 · 45 金 | 1 点 · 65 金 | 2 点 · 95 金 | 2 点 · 135 金 |
| 开天斩 | 20 金 | 1 点 · 70 金 | 2 点 · 100 金 | 2 点 · 140 金 | 3 点 · 180 金 |
| 逐日剑法 | 25 金 | 1 点 · 90 金 | 2 点 · 120 金 | 2 点 · 160 金 | 3 点 · 220 金 |

- **既有技能保持不变**：`flame_wheel`（初始 Lv1，学习 1 点/20 金，升级 1/30、1/50、2/80、2/120）、`moon_cleave`（Lv2，1 点/30 金）、`iron_vow`（Lv2，1 点/30 金）、`ember_heart`/`night_instinct`（Lv1，1 点/20 金），保证旧存档、旧端到端断言与数值基线不漂移。
- **成长曲线**：伤害/效果每级线性成长（`damage_per_level` / `imbue_bonus_per_level` / `proc.damage_per_level` / `proc.chance_per_level`），最高 5 级；不设随机升级失败。
- **快捷栏**：4 格（`Q / 1 / 2 / 3`），主动/开关技能可装配，被动不可装配；重复装配自动从原槽移除；服务端校验已学/槽位/类型。4 格迫使玩家在清群、单体、控制、蓄力、姿态之间做负载选择，面板详情给出定位提示。

## 5. 技能详细规格

> 通用约定：1 Tick = 0.05 s（20 Hz）。`cast_ticks` / `impact_ticks` 仅用于独立施放类技能（守夜壁垒、野蛮冲撞），分别表示施放总时长与命中发生在开始后多少 Tick；攻击附加技能（`damage` / `imbue`）不定义这两个字段，直接使用普攻的 `effective_swing_ticks(swing_ticks, attack_speed)` 总时长与基础 `impact_ticks`（默认 18/4），命中后剩余 `(总时长 - impact_ticks)` Tick 为后摇。冷却受冷却缩减影响：`max(10, round(base × (100 - CDR)/100))`。伤害基础 = `攻击力 × (damage_percent + (等级-1) × damage_per_level) / 100`（烈火剑法挥砍按 100% 普攻伤害），再进入统一伤害管线（暴击、战技增伤、元素增伤、PvE/PvP 增伤、目标防御/抗性/减伤）。所有主动技能在安全区外施放；开关技能允许在安全区切换；眩晕状态禁止移动/普攻/施法。

### 5.1 攻杀剑术 `skill.slaughter_sword`

- **类型**：被动·触发（`kind=passive`, `proc.trigger=basic_attack`）。
- **触发条件**：普攻命中怪物、决斗对手或纷争模式敌对玩家时，按服务端 RNG 掷 `20% + (等级-1)×4%`（Lv5 36%）判定一次；每次普攻最多触发一次。即使基础普攻本身击杀了怪物，仍进行触发判定并上报溢出 `skill_proc` 事件（不再重复扣减已归零生命，保证反馈与触发统计一致）。每个触发型被动独立记录连续未触发次数：配置 `pity_misses=8` 后，连续 8 次未触发时第 9 次普攻必定触发（触发即清零；死亡/复活重置），避免长串空窗，让普攻节奏反馈稳定。
- **目标选择**：当前普攻命中的主目标。
- **伤害公式**：额外伤害 = `攻击力 × (35 + (等级-1)×7) / 100`（Lv1 35% → Lv5 63%），物理；独立进入暴击/PvE/PvP 结算，不重复吃战技增伤（保持普攻定位）。
- **资源/冷却/时序**：无消耗、无冷却、无独立前摇；随普攻命中瞬间触发。
- **联动**：触发时若存在烈焰附刃，会先/后独立结算（两者均消耗一次命中事件，附刃只消耗一次）；触发伤害计入生命偷取（若已学习天赋）。
- **PvE/PvP**：对怪物与玩家均生效；PvP 受目标防御与 PvP 减伤影响。
- **反馈**：`skill_proc` 事件（`skill=skill.slaughter_sword`、`amount`、`crit`），目标处红金快速剑弧 + 火花 + 独立音效 `warrior_slaughter`，浮字「攻杀 -X」。

### 5.2 战意 `skill.battle_trance`

- **类型**：主动·开关（`effect=toggle`），`self_buff=buff.battle_trance`。
- **触发条件**：已学习且存活；可在安全区/野外切换；眩晕时不可切换。再次施放关闭。
- **效果**：开启期间通过统一属性引擎（来源 `buff`）提供：攻击 +10、攻击速度 +8%、移动速度 +4%、防御 -4、受怪减伤 -5%。不消耗魔法、无冷却、无前摇；切换即时生效并同步最大生命/魔法。
- **持久化**：开启状态写入 `progress_state.toggles`（JSONB，无迁移），重连/重启/跨图保留；死亡不清除姿态（与限时 Buff 区分）。
- **PvE/PvP**：攻速缩短普攻挥击 Tick；移速影响走位；防御/减伤降低承伤能力，形成明确取舍。
- **反馈**：`skill_toggle` 事件（`skill`、`enabled`、`reason=on/off`），自身金色战意环 + 上升火花 + 音效 `warrior_trance`，浮字「战意·开启/关闭」；面板/HUD 快捷栏显示开启态。

### 5.3 半月弯刀 `skill.half_moon`

- **类型**：主动·伤害（`effect=damage`, `shape=cone`）。
- **目标选择**：以施放时朝向（选中目标/最近怪物/最后移动方向）为中心的 230° 扇形（`half_angle_deg=115`），半径 2.2 m，命中范围内全部怪物与合法 PvP 目标。
- **伤害公式**：`110% + (等级-1)×10%` 物理（Lv1 110% → Lv5 150%）。
- **资源/冷却/时序**：MP 8；CD 40 Tick（2 s）；攻击附加，随普攻同步出手（基础 18 Tick / 命中 4 Tick，受攻速缩放），无独立前摇。
- **打断/衔接**：攻击附加技能可在普攻/攻击附加挥击期间任意时刻排队（无 `casting` 拒绝），缓冲技能在当前挥击最后 2 Tick 后摇内提前起手；命中后无自增益；可接普攻或刺杀。
- **PvE/PvP**：宽弧清群主力；PvP 中可同时扫中多名纷争/决斗目标，但单体倍率低于刺杀/开天。
- **反馈**：230° 青蓝新月宽弧刀光（深蓝刀体、亮青刀缘与内层回响，普通 alpha 混合保证浅色地面可读）+ 落点银白冲击爆环 + 火花 + 音效 `warrior_half_moon`。

### 5.4 刺杀剑术 `skill.pierce_thrust`

- **类型**：主动·伤害（`effect=damage`, `shape=line`, `line_width_m=0.9`, `min_range_m=0`）。
- **目标选择**：沿朝向的 3.2 m 直线，命中投影距离 `0 ≤ t ≤ 3.2` 且垂距 ≤0.9 m 的全部目标（穿透，不因首个目标停止）。
- **伤害公式**：`135% + (等级-1)×12%` 物理（Lv1 135% → Lv5 183%）；目标距离 ≥1.8 m 时额外 ×1.25（隔位加成）；对玩家目标 50% 无视防御（`armor_pen_percent=50`，有效防御 = 防御 × 0.5 后计算减伤）。
- **资源/冷却/时序**：MP 9；CD 45 Tick（2.25 s）；攻击附加，随普攻同步出手（基础 18 Tick / 命中 4 Tick，受攻速缩放），无独立前摇。
- **PvE/PvP**：对怪物为直线穿透清列；对玩家破甲与隔位加成显著，惩罚贴脸。
- **反馈**：青白细长枪刺/剑芒直线（3.2 m × 0.9 m 半宽）+ 尖端爆点 + 音效 `warrior_pierce`。

### 5.5 烈火剑法 `skill.fire_sword`

- **类型**：主动·攻击附加（`effect=imbue`，`self_buff=buff.fire_blade`）。
- **触发条件**：已学习、存活、安全区外、MP 足够、冷却完成；可随时在普攻/攻击附加挥击期间排队。
- **效果**：随普攻同步挥砍一次（正常攻击伤害），命中时对自身施加 `buff.fire_blade`（持续 100 Tick = 5 s，火焰伤害 +8%）；下一次任意伤害命中（普攻/伤害技能/冲撞）消耗该 Buff 并引爆：
  - 主目标额外火焰伤害 = `攻击力 × (90 + (等级-1)×15) / 100`（Lv1 90% → Lv5 150%），进入暴击/战技增伤/火伤/PvE/PvP 结算；
  - 主目标周围 1.8 m 内其他合法敌人受到该额外伤害的 60% 溅射（同样结算）。
- **资源/冷却/时序**：MP 14；CD 160 Tick（8 s）；攻击附加，随普攻同步出手（基础 18 Tick / 命中 4 Tick，受攻速缩放），无独立前摇；挥砍本身按普攻结算，随后附刃。
- **联动**：可与开天斩/逐日剑法/普攻/冲撞衔接；同名刷新持续时间；未命中不消耗；死亡清除；Buff 状态持久化于 `combat_state.buffs`。若触发这次引爆的命中本身已击杀主目标，附刃仍被消耗、上报引爆溢出事件并对 1.8 m 内存活的其他敌人结算溅射。
- **PvE/PvP**：Boss/PvP 爆发核心；溅射在群怪中可同时引爆多个目标。
- **反馈**：施放时自身火焰环 + 起手火焰爆发 + 音效 `warrior_fire_sword`；附刃期间角色脚下持续火焰环，引爆时 `skill_proc` 事件（`reason=fire_blade`）+ 火焰爆环 + 火花 + 音效 `warrior_fire_burst` + 浮字「烈焰引爆 -X / 烈焰暴击 -X」，溅射命中浮字「溅射 -X」。

### 5.6 野蛮冲撞 `skill.wild_charge`

- **类型**：主动·位移控制（`effect=dash`, `shape=dash`, `dash_distance_m=3.2`, `dash_hit_radius_m=1.3`, `target_buff=debuff.stunned`）。
- **目标选择**：施放时确定朝向（优先选中怪物/决斗对手/最近合法目标，否则最后移动方向）；冲刺阶段沿朝向每 Tick 用导航碰撞推进，最多 3.2 m；命中判定为冲刺路径线段（起点到当前落点）1.3 m 内的全部合法目标。
- **伤害公式**：`80% + (等级-1)×8%` 物理（Lv1 80% → Lv5 112%）。
- **控制效果**：命中玩家施加 `debuff.stunned`（1 s，`control=stun`）：立即打断其当前挥击/施法，期间禁止移动/普攻/施法；命中怪物则打断其预警前摇并使其进入 1 s 恢复硬直（`recover`），同时发出 `stun` 事件（目标须存活；已死亡目标不再触发控制事件）。
- **资源/冷却/时序**：MP 10；CD 180 Tick（9 s）；施放 14 Tick（0.7 s），命中延迟 8 Tick（0.4 s），冲刺持续 8 Tick（0.4 s，约 8 m/s），后摇 6 Tick（0.3 s）。
- **边界**：安全区不可施放；冲刺沿导航碰撞推进，被墙体/地形阻挡时在可达位置结算，但冲刺步进忽略怪物站位圈（怪物停步半径 1.45–1.6 m 大于命中半径 1.3 m，否则冲撞会在命中前被站位圈挡住）；死亡/眩晕会中断冲刺；对怪物不施加玩家 Buff 表，仅进入硬直。
- **PvE/PvP**：Boss 预警打断、PvP 先手/反手控制、追击与脱离。
- **反馈**：冲刺车道拖影（暗尘底、亮橙人字纹与双轨）+ 落点火焰冲击环 + 前冲动作 + 眩晕星环 + 音效 `warrior_charge` / `warrior_stun`，镜头轻震；目标浮字「眩晕」。

### 5.7 开天斩 `skill.sky_cleave`

- **类型**：主动·伤害（`effect=damage`, `shape=line`, `line_width_m=1.3`, `target_buff=debuff.armor_break`）。
- **目标选择**：沿朝向 3.2 m 直线、半宽 1.3 m 内全部目标（穿透）。
- **伤害公式**：`220% + (等级-1)×18%` 物理（Lv1 220% → Lv5 292%）；目标当前生命 ≤35% 最大生命时额外 ×1.35（处决）；命中玩家施加 `debuff.armor_break`（8 s，防御 -10）；命中怪物时记录同源破甲（8 s），按“防御 -10”映射为受到所有伤害 +10%。
- **资源/冷却/时序**：MP 20；CD 220 Tick（11 s）；攻击附加，随普攻同步出手（基础 18 Tick / 命中 4 Tick，受攻速缩放），无独立前摇。
- **联动**：与烈火附刃叠加时先结算开天斩主伤害，再引爆附刃额外伤害（破甲已在后续命中处生效）；破甲放大后续物理/刺杀/普攻以及火焰伤害（对怪物为统一易伤 +10%）。
- **PvE/PvP**：Boss 残血处决、PvP 破甲窗口；冷却较长且耗蓝高，需把握释放时机。
- **反馈**：巨型金白直线斩击（3.2 m × 1.3 m 半宽）+ 冲击波环 + 重击火花 + 镜头震动 + 音效 `warrior_sky_cleave`；破甲浮字「破甲」。

### 5.8 逐日剑法 `skill.sun_chase`

- **类型**：主动·伤害（`effect=damage`, `shape=line`, `line_width_m=1.2`, `target_buff=debuff.sun_scorch`）。
- **目标选择**：沿朝向 5.0 m 直线、半宽 1.2 m 内全部目标（穿透）。
- **伤害公式**：`250% + (等级-1)×20%` 火焰（Lv1 250% → Lv5 330%）；命中玩家施加 `debuff.sun_scorch`（7 s，防御 -4、火焰抗性 -15%）；命中怪物时记录同源日灼（7 s），映射为受到所有伤害 +4%、受到火焰伤害 +15%（合计火焰易伤 +19%）。
- **资源/冷却/时序**：MP 24；CD 320 Tick（16 s）；攻击附加，随普攻同步出手（基础 18 Tick / 命中 4 Tick，受攻速缩放），无独立前摇。
- **联动**：与烈火附刃叠加形成最高单体爆发；日灼降低火抗放大后续火焰伤害（焰轮斩/烈火附刃/逐日剑法）；对怪物同样按抗性减益放大火焰伤害。
- **PvE/PvP**：远程清线、Boss 爆发、团战穿透多人；冷却与高蓝耗是主要限制。
- **反馈**：5 m 火焰剑气长浪（噪声火焰，前 30% 生命周期推进至全长）+ 远端火焰爆环 + 火花 + 镜头震动 + 音效 `warrior_sun_chase`；日灼浮字「日灼」。

### 5.9 既有技能规格（保留并接入新体系）

- **焰轮斩 `skill.flame_wheel`**：主动·伤害·火焰；150° 扇形 2.4 m；150%+15%/级；MP12；CD100 Tick；攻击附加随普攻同步出手；命中后施加 `buff.ember_afterglow`（6 s，攻击 +6、火伤 +10%）；初始技能，快捷栏槽 0。
- **月弧斩 `skill.moon_cleave`**：主动·伤害·暗影；130° 扇形 2.0 m；115%+12%/级；MP8；CD60 Tick；攻击附加随普攻同步命中。
- **守夜壁垒 `skill.iron_vow`**：主动·增益；施放10/命中4；MP15；CD300 Tick；施加 `buff.iron_vow`（10 s，防御 +12、受怪减伤 +10%）。
- **余烬之心 `skill.ember_heart`**：被动；每级生命上限 +14、受怪减伤 +1%。
- **守夜直觉 `skill.night_instinct`**：被动；每级暴击率 +2%、攻击速度 +1%。

## 6. 状态效果与联动

| Buff/Debuff | 类型 | 时长 | 效果 | 来源 | 说明 |
| --- | --- | --- | --- | --- | --- |
| `buff.fire_blade` 烈焰附刃 | Buff | 100 Tick (5 s) | 火焰伤害 +8%；下一次命中引爆 | 烈火剑法 | 同名刷新；命中消耗；死亡清除 |
| `buff.battle_trance` 战意 | Buff（姿态） | 持久开关 | 攻击 +10、攻速 +8%、移速 +4%、防御 -4、受怪减伤 -5% | 战意 | 通过 `progress_state.toggles` 持久化，不占限时 Buff 槽 |
| `debuff.armor_break` 破甲 | Debuff | 160 Tick (8 s) | 防御 -10 | 开天斩 | 玩家：防御 -10；怪物：负防御映射为受到所有伤害 +10%（`monsterVulnerability`） |
| `debuff.sun_scorch` 日灼 | Debuff | 140 Tick (7 s) | 防御 -4、火焰抗性 -15% | 逐日剑法 | 玩家：防御 -4、火抗 -15%；怪物：受伤 +4%、火焰受伤 +15% |
| `debuff.stunned` 眩晕 | Debuff（控制） | 20 Tick (1 s) | 禁止移动/普攻/施法，打断当前动作 | 野蛮冲撞 | `control=stun`；对怪物转为 1 s 恢复硬直并取消预警 |
| `buff.ember_afterglow` 焰轮余温 | Buff | 120 Tick (6 s) | 攻击 +6、火焰伤害 +10% | 焰轮斩 | 既有 |
| `buff.iron_vow` 守夜壁垒 | Buff | 200 Tick (10 s) | 防御 +12、受怪减伤 +10% | 守夜壁垒 | 既有 |
| `buff.moon_blessing` 月泉祝福 | Buff | 600 Tick (30 s) | 魔法回复 +3、受怪减伤 +5% | 治疗师 | 既有 |
| `debuff.frostbite` 霜蚀 | Debuff | 100 Tick (5 s) | 防御 -6、移速 -10% | 霜羽鸦 | 既有 |

**联动矩阵**：

| 起手 | 衔接 | 效果 |
| --- | --- | --- |
| 烈火剑法 | 开天斩 / 逐日剑法 / 普攻 / 野蛮冲撞 | 下一次命中引爆 90%+15%/级 火焰伤害 + 1.8 m 溅射 |
| 野蛮冲撞 | 烈火剑法 → 开天斩 / 逐日剑法 | 1 s 眩晕/硬直窗口内稳定接出附刃与高倍率重招 |
| 刺杀剑术（隔位） | 开天斩（破甲） | 50% 破甲 + 破甲 Debuff 叠加，PvP 物理爆发 |
| 逐日剑法（日灼） | 焰轮斩 / 烈火附刃 | 火抗 -15% 放大后续火焰伤害 |
| 半月弯刀 / 焰轮斩 | 攻杀剑术普攻 | 清群后以普攻回蓝并触发攻杀 |
| 战意姿态 | 普攻/刺杀/半月 | 攻速 +8% 提升攻杀触发频率与普攻节奏，但承伤上升 |

## 7. 数值平衡与 PvE/PvP 差异

### 7.1 基准与预算

- 基准攻击：Lv1 60、Lv5 92、Lv10 132（每级 +8）；MP：Lv1 60、Lv5 100、Lv10 150（每级 +10）；MP 回复 2/s。
- 单体每 MP 伤害（Lv1 基准，不含暴击/增伤）：刺杀 81/9=9.0（隔位 10.1）、开天 132/20=6.6（处决 8.9）、逐日 150/24=6.25、焰轮 90/12=7.5、月弧 69/8=8.6、半月 66/8=8.25（多目标）、冲撞 48/10=4.8（含 1 s 控制）、烈火附刃 54/14=3.9（可溅射且不占出手）。
- 冷却与爆发：开天 11 s、逐日 16 s、烈火 8 s、冲撞 9 s、守夜壁垒 15 s；半月 2 s、刺杀 2.25 s、月弧 3 s、焰轮 5 s。重招空窗期由低耗技能与普攻填充。
- 攻杀期望：无保底时 Lv1 20%×35%=7%、Lv5 36%×63%=22.7%；带 8 次未触发保底后 Lv1 期望约 23.1%（期望 4.33 次普攻触发一次，增伤约 8.1%）、Lv5 约 36.7%，保底只削平长空窗，不改变倍率与主体定位。
- 姿态取舍：战意 +10 攻击（约 Lv5 攻击 92 的 10.9%）+8% 攻速（挥击 18→17 Tick）换 -4 防御与 -5% 受怪减伤，适合压制/刷怪，Boss 重击前可关闭。
- 防御减伤沿用 `100/(100+防御)`；破甲/日灼只降低防御/火抗，不改变公式；50% 破甲对高防玩家收益更高，对低防目标收益收敛。

### 7.2 PvE 与 PvP 差异

| 维度 | PvE（怪物/Boss） | PvP（决斗/纷争） |
| --- | --- | --- |
| 目标选择 | 选中怪物/扇形/直线/冲刺路径内怪物 | 决斗对手优先；纷争模式野外同模式玩家；安全区免伤且禁止施放 |
| 刺杀破甲 | 怪物无防御属性，50% 破甲不改变 PvE 减伤；靠隔位 +25% 与直线穿透 | 50% 无视防御，对高防目标显著 |
| 开天斩 | 处决 ≤35% 生命 +35%；破甲使怪物受到所有伤害 +10%（8 s） | 处决 + 破甲（防御 -10，8 s） |
| 逐日剑法 | 高倍率火焰直线清群；日灼使怪物受伤 +4%、火焰受伤 +15%（7 s） | 日灼（防御 -4、火抗 -15%，7 s） |
| 野蛮冲撞 | 打断怪物预警前摇并使其硬直 1 s | 眩晕 1 s，打断挥击/施法并禁止行动 |
| 烈火附刃 | 对 Boss/精英爆发；溅射清群 | 对玩家爆发；溅射命中其他合法 PvP 目标 |
| 攻杀剑术 | 普攻概率追加，受 PvE 增伤 | 受 PvP 增伤/目标 PvP 减伤 |
| 安全区 | 不可施放攻击附加/控制/冲撞；可切换战意 | 同左；决斗在安全区外进行 |

## 8. 视听与打击反馈设计

### 8.1 图标（原创确定性 SVG）

- 新增 8 个技能图标：`skill_slaughter_sword`、`skill_battle_trance`、`skill_half_moon`、`skill_pierce_thrust`、`skill_fire_sword`、`skill_wild_charge`、`skill_sky_cleave`、`skill_sun_chase`。
- 新增 5 个状态图标：`fire_blade`、`battle_trance`、`armor_break`、`sun_scorch`、`stunned`。
- 全部由 `tools/content_pipeline/character_icons.py` 以矢量图元确定性生成（64×64，暗金描边 + 暗黑底 + 元素色），与既有 29 个图标风格统一；测试校验字节可复现与内容引用闭合（共 42 个）。

### 8.2 动作与特效（VFX）

- **通用原则**：特效范围/方向/时序与服务端判定一致；`skill_swing` 事件触发共享 `attack_overhead` 挥击与技能拖尾，命中延迟 = 权威 `swing_impact × 0.05 s`（攻击附加技能与普攻同步）后播放命中范围特效与音效；冲刺拖影在 `skill_swing` 起手即铺设，冲刺持续 `impact_ticks` Tick 并在命中时于落点爆环/震屏/前冲，逐日剑法火浪在生命周期前 30% 推进到全长、远端爆环随命中同步出现；命中/暴击/击杀/破甲/眩晕/触发均有独立浮字与粒子；低档画质关闭次级粒子/噪声但保留核心范围与颜色编码。
- **着色器与参数表**：新增 `combat_skill_fx.gdshader`（地面技能特效：弧形刀光、直线剑芒、火焰波、冲击环、冲刺拖影、持续光环；普通 alpha 混合而非纯加色，避免在浅色沙地上泛白丢失色相；`low_quality` 关闭噪声细节），与既有 `combat_slash.gdshader`（普攻/轻击）、`combat_ring.gdshader`（地面环）、`combat_telegraph*.gdshader`（怪物预警）协同；`combat_skill_fx.gd` 独立维护技能→样式/色板/时长/音效/震屏/火花数量表与 `visual()` 查询；`combat_stage.gd` 按服务端事件与 `impact_ticks×0.05 s` 延迟调度四边形/爆发/持续光环实例。
- **逐技能表现**：

| 技能 | 攻击附加/前摇 | 命中/爆发 | 颜色/形状 | 音效 |
| --- | --- | --- | --- | --- |
| 焰轮斩 | 角色旋身 | 150° 火焰宽弧 + 落点火环 + 余温浮字 | 橙红/金 | `warrior_flame_wheel` |
| 月弧斩 | 快速侧斩 | 130° 暗影月弧 + 落点爆环 | 蓝紫/银 | `warrior_moon_cleave` |
| 守夜壁垒 | 举盾/立誓 | 金色护盾爆环 + 增益浮字 | 金/青 | `warrior_iron_vow` |
| 攻杀剑术 | — | 目标处红金快速剑弧 + 火花 | 红/金 | `warrior_slaughter` |
| 战意 | — | 金色脉冲环 + 常驻战意光环 + 火花 | 金/橙 | `warrior_trance` |
| 半月弯刀 | 大旋身 | 230° 双层青蓝新月宽弧（亮缘+回响）+ 落点冲击环 + 火花 | 青蓝/白 | `warrior_half_moon` |
| 刺杀剑术 | 突刺蓄势 | 3.2 m 青蓝直线剑芒 + 亮芯与尖端爆点 + 落点爆环 | 青蓝/白 | `warrior_pierce` |
| 烈火剑法 | 随普攻挥砍 + 火焰刃拖尾 + 火焰环与附刃爆发 | 附刃期间脚下常驻火焰环；引爆：火焰爆环 + 1.8 m 溅射火环 + 火花 + 镜头轻震 | 橙红/金 | `warrior_fire_sword` / `warrior_fire_burst` |
| 野蛮冲撞 | 冲刺拖影（0.78 s 冲刺车道：暗尘底、亮橙人字纹与双轨 + 地表火花） | 落点火焰冲击环 + 前冲动作 + 目标眩晕星环 + 镜头震动 | 橙金/暗红/白 | `warrior_charge` / `warrior_stun` |
| 开天斩 | 随普攻纵劈 + 金白刃拖尾 | 3.2 m 金白巨斩（锯齿宽刃、裂纹、冲击波环）+ 地面金环 + 火花 + 镜头震动 | 金白/暗红 | `warrior_sky_cleave` |
| 逐日剑法 | 聚焰 | 5 m 火焰长浪（前 30% 生命周期推进到全长）+ 远端火焰爆环 + 火花 + 镜头震动 | 橙红/金 | `warrior_sun_chase` |

- **角色动作**：正式 `asset.waywatcher` 在 8.4 切片为 20 条动画片段，8.5 扩至 25 条（新增 `combat_idle/run/turn/knockback/revive`）；基础普攻在 1.65 s 连击窗口内按 a→b→c 切换（终结式更大前冲/拖尾），每个主动技能播放独立片段（`skill_*`，片段时长 = `cast_ticks × 0.05 s`，正常速度 1.0），未映射技能回退 `attack`；技能前摇叠加程序化前倾/突进（`combat_actor.gd` 的 `lunge`，冲刺在命中时刻前冲）；命中时 `kick_recoil` 受击反馈；冲刺位移由服务端快照驱动，客户端叠加拖影与朝向锁定。详见 8.4。
- **打击感**：重招（开天/逐日/冲撞）触发镜头震动与更强火花；暴击/处决/烈火引爆使用更大浮字与音效偏移；低档保留范围提示与命中数字；3D 拖尾/命中闪光/残影/定格详见 8.4。

### 8.3 音效（原创程序化合成）

- 新增 13 条原创程序化 WAV（`production/art/audio/build_sound.py` 确定性合成，22.05 kHz 单声道 16-bit，无外部采样），写入 `audio.json` 账本并经 `sync_runtime.py` 同步到客户端：`sfx.warrior_slaughter`、`sfx.warrior_trance`、`sfx.warrior_half_moon`、`sfx.warrior_pierce`、`sfx.warrior_fire_sword`、`sfx.warrior_fire_burst`、`sfx.warrior_charge`、`sfx.warrior_sky_cleave`、`sfx.warrior_sun_chase`、`sfx.warrior_stun`、`sfx.warrior_flame_wheel`、`sfx.warrior_moon_cleave`、`sfx.warrior_iron_vow`。
- 每条音效按技能质感设计（金属锐响、火焰轰鸣、重斩低频、冲刺风声、眩晕闷响、姿态低鸣），并映射到 `combat_audio.gd` 的 `CLIPS`/`VOLUME_DB`；`combat_skill_fx.gd` 在施放/命中/触发时播放，保持多人同屏音量衰减（非自身 -7 dB）。

### 8.4 动作战斗与打击感（2026-12-24 扩展）

- **正式角色动作集**：（已废弃，见文首 2026-12-27 更新）`production/generators/character.py` 与 `production/art/assets/waywatcher.json` 扩展为 20 条原创程序化片段（8.5 进一步扩至 25 条；30 fps，沿用既有 24 骨骼正式角色与 `weapon_r` 握点，无新增外部素材）：基础 `idle/move/attack/hit/stun/death/interact` + `attack_combo_a/b/c`（各 27 帧/0.9 s）+ `skill_flame_wheel`(33f/1.1 s)、`skill_moon_cleave`(24f/0.8 s)、`skill_iron_vow`(15f/0.5 s)、`skill_battle_trance`(15f/0.5 s)、`skill_half_moon`(27f/0.9 s)、`skill_pierce_thrust`(21f/0.7 s)、`skill_fire_sword`(21f/0.7 s)、`skill_wild_charge`(21f/0.7 s)、`skill_sky_cleave`(39f/1.3 s)、`skill_sun_chase`(42f/1.4 s)。片段长度与服务端 `cast_ticks × 0.05 s` 对齐，播放速度 1.0；导出启用 `export_optimize_animation_size` 保持正式 GLB 792,360 B（<1 MiB 预算）。`warrior_animation_preview.gd` 以真实导入 GLB/AnimationPlayer 渲染每个片段 3 个关键帧供美术审阅。
- **三连击（已废弃，见文首 2026-12-27 更新：`COMBO_ACTIONS` 与连击切换已删除）**：`combat_feel.gd` 维护 `COMBO_ACTIONS = [attack_combo_a, attack_combo_b, attack_combo_c]`；舞台按进入挥击状态的 `_elapsed` 与上次普攻窗口（1.65 s）递增连击序号，终结式（c）放大 3D 拖尾/地面刀光/前冲距离并追加残影与火花。连击仅改变表现，服务端普攻挥击/落点/命中和攻杀触发保持权威；连续输入由服务端攻击状态机与客户端快照驱动，不新增动作类型。
- **输入缓冲与后摇取消**：服务端 `combat.go` 为 fighter 增加 transient 字段 `swingHit` 与 `bufferedSkill`。施放/普攻命中结算时置 `swingHit=true`；`startPlayerSkill` 在 `swing > 0` 且剩余 ≤6 Tick 时记录 `bufferedSkill`（不立即扣蓝/冷却/发 `skill_swing`），剩余 >6 Tick 仍 `denied reason=casting`；每个 Tick 在命中已结算且 `swing <= 2` 时取消剩余后摇并在同一 Tick 启动缓冲技能（消耗魔法/冷却/发事件与新 `skill_swing`）。死亡、眩晕/控制打断、断线、复活与恢复检查点清空 `swingHit/bufferedSkill`；不改变既有无缓冲施放、伤害或持久化字段，无协议/数据库迁移。
- **打击感层**：`combat_feel.gd` 为纯调参表：按武器资产关键词划分 `polearm/heavy/light/standard` 四族（拖尾弧角/长度/寿命/宽/倾斜/色板/震屏/定格/火花/后坐/变焦），并为每个技能给 `skill_feel`（轨迹 arc/line、提前量、hit-stop、残影数、闪光权重）、轨迹色板与几何。`combat_stage.gd` 在权威 `swing`/`skill_swing`/`hit`/`skill_proc`/`hurt`/`stun` 事件驱动下生成：
  - **3D 武器拖尾**（`combat_weapon_trail.gdshader`）：弧扫（以角色为中心的倾斜新月带，半径/角度/寿命按武器与技能）与直线突刺（沿朝向的竖直渐尖光带，亮芯/外鞘/尖端）；延迟按 `impact_ticks × 0.05 s` 对齐命中前一瞬，普通 alpha 混合保留色相。
  - **命中闪光**（`combat_impact.gdshader`）：面向相机的放射星芒+压环，按命中/暴击/技能放大，18 个上限复用池。
  - **残影**（`combat_afterimage.gdshader`）：复制正式角色模型、拷贝当前 Skeleton3D 骨骼姿势并替换全部材质为轮廓着色器；野蛮冲撞冲刺期间每 0.085 s 生成、半月/开天/逐日命中在源角色身后生成、终结普攻追加 1 个；0.26–0.34 s 淡出。
  - **Hit-stop 与镜头反馈**：命中/受击触发本地 `_hitstop` 最短 0.02–0.08 s（上限 0.12 s），仅将实体/掉落/特效/拖尾动画的 `motion_delta` 降为 `delta×0.05`，输入泵、网络、镜头和计时仍用真实 `delta`；重招与暴击叠加方向性镜头轻推、轻微变焦和更大幅度震屏（尊重“屏幕震动”设置）。暴击/处决/溅射浮字带弹出缩放与更粗描边。
  - **空间音频**：`combat_audio.gd` 维持既有 2D 音效池并新增 10 声部 `AudioStreamPlayer3D`（`unit_size=4.5`、`max_distance=26`、反距离衰减、`panning_strength=0.85`、SFX 总线）；他人施法/命中/受击/死亡/眩晕等按世界坐标 `play_at` 播放并共享历史账本，未知 clip 回退 2D 路径。
- **低档画质**：`--quality=low` 时关闭残影生成、降低命中/冲击火花波数与噪声细节、命中闪光强度 ×0.85、hit-stop ×0.75，保留范围/方向/色调编码。
- **可复现验证**：`combat_feel_smoke.gd`（无头）验证动作数与 10 技能映射/时长、武器族与反馈排序、连击索引、角色播放/一次性受击锁、残影骨骼姿势复制与材质替换、低档跳过残影与 shader 标记、空间声部/坐标/共享历史；`warrior_feel_preview.gd` 渲染弧/线拖尾、命中闪光、残影审阅图；`tools/warrior/check.py` 端到端新增三连击、真实输入路径缓冲取消（节省 Tick 与双技能片段记录）、`feel_stats` 断言与新截图。

### 8.5 双体型、locomotion 与 Boss/PvP 实战（2026-12-24 扩展）

- **双正式骨架**：`asset.waywatcher`（守门人，男性）与 `asset.waywatcher_female`（守月人，女性）共享 24 骨骼命名/父子关系与 `weapon_r`/`weapon_l`/`back` 挂点及全部装备附件映射；女性使用 `silhouette`（躯干 0.86 / 髋 0.99 / 肩甲 0.84）、肩宽 0.220、靴距 0.122、青黛披风/发辫/侧发几何与独立纹理色板。男性 GLB 832,448 B（SHA-256 `5e5824ff…`，2,214/1,438 三角面），女性 GLB 893,048 B（SHA-256 `6df1bb62…`，2,422/1,574 三角面），均 25 条 30 fps 片段，资产总数 73。
- **动作重定向**：`production/generators/character.py` 的 `_create_retargeted_actions` 由 `RETARGET_BASE_GEOMETRY` 构造规范源骨架，逐帧以真实 Blender 姿态矩阵计算骨架空间增量 `D = R_src_pose · R_src_rest⁻¹`，对目标静止姿态施加 `R_tgt_pose = D · R_tgt_rest`，由父级世界矩阵反解局部 `rotation_euler`，髋位移按骨盆高度比缩放；导出前逐帧数值回检（最大元素误差 ≤2e-3），失败即中止；源骨架回检后删除。女性资产要求 `rig_variant=female` 与 `retarget_source=asset.waywatcher`。
- **25 条片段与客户端状态机**：新增 `combat_idle`(30f/1.0 s 循环)、`run`(18f/0.6 s 循环)、`turn`(12f/0.4 s)、`knockback`(14f/0.4667 s)、`revive`(30f/1.0 s)。`combat_actor.gd` 循环模式含 `idle/combat_idle/move/run`；`combat_stage.gd` 玩家移动先 `move`、≥0.22 s 转 `run`，有目标/近期动作/受击时待机 `combat_idle`，原地大幅转向 `turn`，受击伤害 ≥15% 最大生命播 `knockback` 否则 `hit`，`alive` 假→真播 `revive`；怪物非前摇且 `action_lock ≤0.05` 受击播 `hit`。`turn`/`knockback`/`revive` 均为表现层，不改变服务端时序与碰撞。
- **体型持久化（Schema v9）**：迁移 `009_bodies.sql` 增加 `characters.body TEXT NOT NULL DEFAULT 'male' CHECK (body IN ('male','female'))`；`POST /characters` 可选 `body`，非法 400 `invalid_body`；角色列表、`/enter`、`welcome`、快照 `player`、完整/精简 `growth` 均携带；`WorldConnection` 严格解析可选 `body`（缺省男性、非法拒绝）；入口新增「男 · 守门人 / 女 · 守月人」选择与列表男/女标记，舞台/角色面板按 `growth.body` 选用模型与预览。
- **双客户端 Boss/PvP 验收**：`tools/warrior/versus_check.py`（`make warrior-versus-e2e`）与 `warrior_versus_smoke.gd` 使用临时 PostgreSQL 16 + 真实 Go 全 17 图 + 两个渲染客户端；侦察触发地图检查点后定位随机 Boss 巢，双人侧翼保持方位、等待预警锥、`wild_charge` 打断（眩晕 20 Tick）、按六技能轮转并验证半血狂怒/贡献/击杀；PvP 在营地外走廊验证纷争自由 PK、决斗邀请/接受、死亡与 60 Tick 复活及 `revive` 片段。实测 PASS 34.81 s、22 张 960×540 截图，详见 [双体型与 Boss/PvP 验收](../../../reports/WARRIOR_RIGS_AND_VERSUS.md)。
- **预览与证据**：`make warrior-animation-preview` 分别渲染男/女 20 个采样片段 × 3 关键帧共 60×2 张；归档对比/接触表 `warrior-battlefield/animation/`（`rig_compare`、locomotion/combat/skills 四类 × 性别）。

### 8.6 角色美术与近战战斗动画系统重构（2026-12-25 扩展）

- **调研与来源**：评估 Quaternius Universal Base Characters（Standard，65 骨骼写实基底）与 Universal Animation Library（Standard，idle/move/run/death/interact 等循环/一次性动作），均为 CC0-1.0；逐文件哈希与授权记录于 `production/art/external/quaternius/SOURCE.json`，并在资产注册表 `provenance.external_sources` 与 manifest `external_sources` 登记。攻击/技能/受击/死亡/复活/交互与全部铠甲/纹理为原创程序化生成，未复制 Mir2 资源，仅参考《传奇》Mir2 `Actor.pas` HA `ActHit`（6 帧 × 85 ms = 510 ms，命中帧 3）的竖劈节拍与命中帧位置。
- **造型与材质**：写实人体基底（男性 2.031 m、女性 2.029 m）+ 原创暗钢/鎏金/余烬铠甲：宽尖刺肩甲、翼盔（女三银月大翼）、高领战袍、暗红/青黛披风、双层战裙、护腿铁靴与余烬发光；女性窄肩细腰、长辫与银翼形成独立剪影。材质从 4 材质/8 贴图合并为 3 材质（Body/Metal/Ember）与 6 张 256² albedo+ORM 贴图；LOD0 0.36 减面（6,779/6,853 三角面）、LOD1 0.42（2,823/2,851），77 骨骼（五指保留 + `weapon_r/weapon_l/back`、`cape_01..03`、`tabard_01..02`、`tasset_l/r`、`plume_01..02`），GLB 2,805,644/2,818,296 B。
- **动作与状态机**：`production/generators/character.py` 的 PoseKit 以解析二骨腿 IK 固定脚底/驱动重心与脚跟抬升、髋/脊柱扭转与肩臂链协同生成连续竖劈（举刀后仰→髋肩驱动下劈→前倾接触→低位随势→回中），披风/战袍/护裙/羽饰以阻尼跟随躯干；三连击 a/b/c 于 0.9 s 节拍变化斩向与幅度（终结式过肩重劈），10 个主动技能片段时长严格等于 `cast_ticks×0.05 s` 且命中帧对齐 `impact_ticks`，`hit` 为 12 帧（0.4 s）快速受击（后仰/抬头/双臂甩开/回弹），其余 `idle/move/run/death/interact` 由 UAL 重定向；8 方向由同一动作配合角色朝向表达（服务端朝向/瞄准不变）。
- **采样拖尾与同步反馈**：`combat_blade_trail.gd` 从武器 GLB 真实 AABB 推导刃尖/刃根（刃根 = 刃尖 × 0.64，覆盖外侧约 36% 刃长），在武器挂点真实世界变换下每帧采样（26 样本上限/低档 10、速度阈值 2.4 m/s），普通攻击寿命 `min(0.26 s, trail_life×0.85 + 终结式 0.03 s)`、技能寿命 0.18–0.24 s，转回本地空间绘制 ImmediateMesh 带并沿刃向/样本年龄衰减；生成窗口与 `impact_delay` 对齐（普通攻击提前 0.08 s 起、接触后 0.16 s 止），接触瞬间达到峰值。`set_combat_vfx_enabled(false)` 跳过拖尾/刀光/火花/冲击闪光/技能面片/残影，保留动作、受击、定格、镜头和音频，作为“关特效仍可读”的验收开关。`combat_stage.gd` 在权威 `hit` 到达时冻结攻击者动画 `hitstop`（0.02–0.08 s）、`_on_hurt` 冻结受击者 0.05 s，与受击/击倒片段、浮字、镜头轻推和空间音效同帧；普通普攻只保留克制拖尾与少量火花，技能 VFX 保留既有分层并压低拖尾寿命避免遮挡动作。
- **装备适配与数据契约**：`combat_actor.gd` 的 `GEAR_RULES` 将旧 1.66 m 角色空间外显资产刚性绑定到新骨架（头/胸/腰/饰→`Head`/`spine_03`/`spine_01`；靴/护腕按三角形质心左右分割→`foot_r/l`/`lowerarm_r/l`；戒指→`hand_l`），统一暗钢色（albedo × 0.60/0.64/0.76、metallic 0.45、roughness 0.62）并缓存材质，不重做旧装备资产。`content/assets/waywatcher*.json` 升 version 2 并登记外部来源/授权；`shared/schemas/asset-manifest.schema.json` 增补可选 `loop_actions`/`attack_reference`/`external_sources`；catalog 继续校验 LOD 比例、材质/贴图数、骨骼/挂点、动作时长与脚底原点，`make phase2-assets` 重建 73 件资产、内容版本 `c75e14dbe75b…`。
- **展示与证据**：`make warrior-showcase`（`tools/warrior/showcase.py`、`apps/client/tests/warrior_showcase.gd`）在真实 PostgreSQL 16 + Go 服务端上以真实注册/登录/触控驱动 8 方向普攻（VFX 开/关，全部命中朝向校验）、连续点击三连击、城市传送、三武器（苔铁叶矛/失落月脊/冰川巨剑）连击与半月/焰轮技能、野外群战（半月/焰轮/开天/刺杀、击倒/破甲/击退）与返回，Godot Movie Maker 以分阶段固定 FPS 录制 960×540 MJPEG AVI，`tools/warrior/encode_clip.py` 经 Blender VSE 转 H.264 MP4 并按帧标记裁剪，`tools/warrior/extract_frames.py` 抽帧帧检；报告与视频见 `docs/reports/warrior-rebuild/`。

## 9. 技术架构与数据模型

### 9.1 数据与 Schema

- **`shared/schemas/skill.schema.json`（向后兼容扩展）**：
  - `effect` 扩展为 `damage / buff / imbue / dash / toggle`；`shape` 为 `cone / line / dash`（默认 cone）。
  - 新增可选字段：`line_width_m`、`min_range_m`、`armor_pen_percent`、`far_bonus_percent`、`far_distance_m`、`execute_threshold_percent`、`execute_bonus_percent`、`dash_distance_m`、`dash_hit_radius_m`、`imbue_bonus_percent`、`imbue_bonus_per_level`、`imbue_radius_m`、`imbue_splash_percent`、`target_buff`；被动新增 `proc{trigger, chance_percent, chance_per_level, damage_percent, damage_per_level, pity_misses, element}`（`pity_misses` 可选 0–20，连续未触发次数达到后下次必定触发）。
  - 主动几何校验按 `effect` 分支：`damage` 需要范围/角度或线宽/伤害；`buff` 保持既有几何；`imbue` 需要施放/命中/冷却/自 Buff/引爆参数；`dash` 需要范围/冲刺距离/命中半径/伤害/施放/命中/冷却；`toggle` 仅需自 Buff 与成本。
  - `range_m` 上限由 4.0 放宽至 6.0（逐日剑法 5.0 m）；`damage_percent` 上限保持 300。
- **`shared/schemas/character.schema.json`**：Buff 新增可选 `control`（仅 `stun`，仅限 debuff）；其余结构不变。
- **内容**：`content/skills/` 新增 8 个技能 JSON；`content/character/core.json` 新增 5 个 Buff/Debuff；`build_maps.py` 校验引用、数值、成本与字段并输出客户端公开/服务端权威双视图，纳入 `content_version` 指纹；`character_icons.py` 新增 13 个图标。
- **数据库**：`apps/server/migrations/009_bodies.sql` 为 `characters` 增加 `body`（`male`/`female`，默认 `male`，CHECK 约束），Schema 版本 9；资产注册新增 `content/assets/waywatcher_female.json`、规格 `production/art/assets/waywatcher_female.json` 与纹理规格 `production/art/textures/waywatcher_female.json`。
- **服务端规则结构**（`character.go`）：`characterSkillRules` 扩展上述字段与 `Proc *characterSkillProcRules`；`characterBuffRules` 增加 `Control`；`validateCharacterRules` 校验新字段、引用与互斥关系（toggle/imbue/dash/proc 约束、target_buff 必须为 debuff、imbue 自 Buff 唯一映射等）。

### 9.2 服务端执行分层

| 模块 | 职责 |
| --- | --- |
| `character.go` | 内容规则/校验、统一属性聚合（含姿态 `toggles` 来源）、技能等级缩放、冷却/攻速/移速/伤害/受击公式、Buff 状态与持久化辅助、怪物减益易伤映射 |
| `skill_runtime.go`（新增） | 技能几何命中（cone/line/dash 线段）、目标筛选、逐目标伤害修正（隔位/处决/破甲）、冲刺移动与打断（忽略怪物站位圈）、眩晕控制判定与怪物硬直、目标减益（破甲/日灼/眩晕）、攻杀触发、烈火附刃引爆与溅射、开关切换、事件发射 |
| `combat.go` | 20 Hz 主循环、输入/动作分发、施放状态机（前摇/命中/后摇/6 Tick 输入缓冲 + 命中后 2 Tick 后摇取消）、普攻/技能结算编排、怪物 AI/受击/死亡/奖励、怪物 Buff 计时与易伤结算、快照与检查点 |
| `character_actions.go` | 学习/升级/快捷栏/称号/天赋/时装/行会/PK/神器动作（既有） |
| `character_progress.go` / `growth.go` | `progress_state` 新增 `toggles` 导出/严格恢复；快照新增 `toggles`；旧档兼容 |
| `world_socket.go` | 协议 2 严格字段闭包（`skill` 动作复用，无新动作类型）；新事件类型与字段白名单 |

**关键流程**：

1. **施放**：`startPlayerSkill` 校验已学/类型/魔法/冷却/施放中/安全区/眩晕；`toggle` 直接切换 `progress.toggles` 并同步属性/事件；`damage` / `imbue` 为攻击附加，复用普攻攻速缩放窗口与基础命中 Tick、目标选取同普攻，命中时按 `shape` 结算伤害（`imbue` 先按普攻结算挥砍再施加/刷新 `self_buff`）；`buff` 与 `dash` 使用各自 `cast_ticks / impact_ticks`。
2. **命中**：`resolveSkillSwing` 按几何收集怪物/决斗/纷争目标；逐目标计算基础伤害 × 隔位/处决修正 → `outgoingMonsterDamage`/`outgoingPlayerDamage`（暴击/战技/元素/PvE/PvP）→ `applyMonsterDamage`/`hurtPlayerWithArmorPen`（防御/破甲/抗性/减伤/神器保命）→ 目标 Buff（破甲/日灼/眩晕）→ 烈火附刃引爆 → 攻杀触发（仅普攻）→ 事件。
3. **控制与怪物减益**：`debuff.stunned` 带 `control=stun`；`isStunned` 检查 Buff 表；移动/普攻/施法入口拒绝 `stunned`；施加时打断当前挥击/冲刺；命中怪物时进入 1 s `recover` 硬直并取消预警、发出 `stun` 事件。非控制类 `target_buff` 写入 `combatMonster.buffs` 并按 20 Hz 递减，怪物死亡/重生清空；`monsterVulnerability` 将 `defense` / `<element>_resist` 负值换算为对应增伤倍率，在 `applyMonsterDamageEvent` 扣除生命前应用。
4. **持久化**：`progress_state.toggles`（姿态）、`combat_state.buffs`（限时 Buff/Debuff）、`combat_state.skill_cds`（冷却）随既有检查点原子保存；旧档缺失 `toggles` 归一化为空；严格校验未知/未学/非开关技能。

### 9.3 协议与客户端

- **协议 2 仅加法**：复用 `skill` 动作（`skill_id`）施放所有主动/开关技能；快照本人 `growth.toggles`（`map[string]bool`，仅 true 项）；新增事件 `skill_proc`（`skill`、`target`、`amount`、`crit`、`reason`）、`skill_toggle`（`skill`、`enabled`、`reason`）、`stun`（`target`、`skill`、`duration_ticks`）。客户端 `WorldConnection` 严格解析并拒绝畸形字段；旧事件字段闭包不变。
- **角色面板**：技能页改为双列紧凑列表（13 项一屏全览，按主动→被动、等级、ID 排序），详情卡展示类型/元素/等级/描述/数值（伤害倍率、冷却、魔法、施放/命中、范围/角度或直线宽度、隔位/处决/破甲/引爆/触发概率与保底/姿态效果）、学习/升级/开关按钮与快捷栏装配；开关技能主按钮切换为「开启/关闭」；被动不可装配；禁用原因明确。
- **HUD**：四技能弧读取快捷栏；开关技能显示开启态（金色描边/“开”角标）；冷却环、MP 不足/冷却/眩晕拒绝浮字；Buff/Debuff 状态与剩余时间；技能触发/眩晕/姿态事件浮字与横幅。
- **舞台**：`combat_skill_fx.gd` 独立管理技能特效与粒子；`combat_feel.gd` 维护武器/技能/连击/反馈纯表（无状态）；`combat_stage.gd` 按事件调用并处理 3D 拖尾/命中闪光/残影/镜头反馈/浮字/音效；`combat_actor.gd` 播片段、一次性动作锁与残影快照；`combat_audio.gd` 10 声部 3D 空间池；`combat_weapon_trail.gdshader`/`combat_impact.gdshader`/`combat_afterimage.gdshader` 与既有技能地面 VFX 协同；低档画质关闭残影并降级粒子/噪声/闪光。输入缓冲由 `combat.go` 权威判定，无新增协议字段。
- **角色体型字段**：创建请求/角色列表/`/enter` `character`/`welcome`/快照 `player`/完整与精简 `growth` 增加可选 `body`（`male`/`female`，缺省 `male`），协议 2 加法且严格校验；服务端迁移 009 持久化；入口画面体型切换、角色列表男/女标记与舞台/面板模型选择按 `body` 生效。

## 10. 扩展边界与后续

| 方向 | 本切片状态 | 进入条件与边界 |
| --- | --- | --- |
| 多职业技能/转职 | 未实现 | 技能规则已按 `character.skills` 数据驱动；新增职业需内容、图标、HUD 与平衡预算，不改变协议 |
| 技能树/符文/铭文 | 未实现 | 先有稳定技能使用数据与构筑需求；不重复叠加同轴数值 |
| 长按蓄力/自由多段连招 | 未实现（2026-12-24 已实现普攻三连击动画、10 技能独立动作与 6 Tick 输入缓冲/2 Tick 后摇取消；烈火附刃作为“预蓄—释放”） | 自由连段/取消到闪避/移动、长按蓄力需要输入协议扩展、服务端动作窗口与新动画资源；不破坏服务端权威 |
| 动作战斗与打击感 | 已实现（2026-12-24）：25 条正式角色片段（含 combat_idle/run/turn/knockback/revive）、三连击、输入缓冲/后摇取消、3D 拖尾/命中闪光/残影/hit-stop/镜头轻推/暴击浮字/空间音频与低档降级 | 无头预览与 E2E 证据见 [动作战斗验收](../../../reports/WARRIOR_ACTION_COMBAT.md) 与 [双体型/Boss/PvP 验收](../../../reports/WARRIOR_RIGS_AND_VERSUS.md) |
| 双体型与 Boss/PvP 实机 | 已实现（2026-12-24）：同拓扑男女 24 骨骼 + 真实动作重定向、25 片段、locomotion 状态机、`characters.body` Schema v9 与入口选择、双客户端 Boss/PvP e2e | 证据见 [双体型与 Boss/PvP 验收](../../../reports/WARRIOR_RIGS_AND_VERSUS.md) |
| 独立女性骨架与 Quaternius 原型接入 | 未实现：女性为同拓扑重定向；`production/art/prototypes/warrior` 71 骨骼 CC0 原型保持独立，未替换正式资产 | 需要独立骨骼拓扑/比例、统一装备挂点、动作重定向与服务端 `swing_ticks` 对齐，属后续资产切片；不得破坏现网装备/怪物/回归基线 |
| 怪物防御/抗性精细模型 | 已实现简化映射：破甲/日灼对怪物按负防御/负抗性折算易伤（+10% / +4%·+15% 火）；怪物本身无基础防御与元素抗性 | 若引入怪物基础防御/抗性，需统一属性公式、减伤展示与全部怪物数值回归 |
| 击飞/浮空/硬直动画 | 未实现（冲撞为眩晕+怪物恢复硬直） | 需要物理/动画资源与同步方案 |
| 团队光环/战吼 | 未实现 | 需明确多人叠加规则与性能预算 |
| 真机触控/帧时/发热、真实网络、多人团战/低档野外持续战斗、人工美术/声画/视频评审 | 外部验收 | 见 [双体型/Boss/PvP 验收](../../../reports/WARRIOR_RIGS_AND_VERSUS.md) 与设备清单 |

## 11. 验收指标

1. 内容：13 技能 + 9 Buff/Debuff + 42 图标通过 Schema/引用/确定性测试；内容编译双端一致并纳入指纹。
2. 服务端：Go 单元/集成测试覆盖全部新技能（攻杀触发与 8 次未触发保底、姿态属性与持久化、半月宽弧、刺杀直线/隔位/破甲、烈火附刃引爆与溅射、冲撞位移/眩晕/打断、开天处决/破甲、逐日直线/日灼、冷却/魔法/安全区/眩晕拒绝、旧档兼容与严格恢复）。
3. 客户端：无头冒烟覆盖技能页 13 项双列布局/开关/装配/详情；`world_connection_smoke` 覆盖新事件/`toggles` 合法解析与畸形拒绝。
4. 端到端：真实 PostgreSQL 16 + Go + Godot 运行 `tools/warrior/check.py`，逐一学习/施放/验证全部新技能（含真实战斗命中、Buff/Debuff、眩晕、打断、姿态、持久化与重启恢复），输出标准/低档截图与性能基线。
5. 回归：既有 `character`/`inventory`/`equipment`/`growth`/`first_continent` 相关 Go 与客户端冒烟通过；`make warrior-check` 与 `make warrior-e2e` 入口可用。
6. 文档：GDD、ADR-016/017、验收报告、PROJECT_STATUS、ROADMAP、WORKLOG、GAME_DESIGN、UI_UX_DESIGN、NETWORK_ARCHITECTURE、CONTENT_PIPELINE 更新。
7. 动作战斗（2026-12-24）：正式资产 20 片段/10 技能映射与时长测试通过；服务端 `TestWarriorSkillBufferCancelsRecoveryAfterImpact` 与 `RejectEarlyPressAndInterrupt` 通过；无头 `combat_feel_smoke.gd` 覆盖片段/表/残影/低档/空间音频；`tools/warrior/check.py` 断言三连击 a/b/c、缓冲后摇取消节省 Tick 与双技能动画、拖尾/命中闪光/残影/hit-stop/空间音频计数、`feel` 截图（实际字段 `feel`）；`warrior_animation_preview.gd`/`warrior_feel_preview.gd` 可复现动作与特效审阅图。
8. 双体型与 Boss/PvP（2026-12-24）：男/女 25 片段、挂点与重定向回检通过；`world_connection_smoke.gd`/`realm_entry_smoke.gd` 覆盖 `body` 解析/默认/非法拒绝与体型切换；Go 体型测试与 `accounts` 集成通过；`tools/warrior/versus_check.py` 在真实 PostgreSQL 16 + Go + 双渲染客户端上验证 Boss 预警/打断/狂怒/贡献/击杀与 PvP 自由 PK/决斗/复活/`revive`，退出码 0 与 22 张截图；`tools/warrior/check.py` PASS 136.2 s；资产/内容/Go/客户端/角色回归通过；证据见 [双体型与 Boss/PvP 验收](../../../reports/WARRIOR_RIGS_AND_VERSUS.md)。
9. 角色美术与动画重构（2026-12-25）：男女正式资产 77 骨骼/25 动作/3 材质/6 贴图/0.36 LOD0 + 0.42 LOD1 通过目录与确定性生成测试；无头冒烟验证动作/拖尾/VFX 开关/受击与定格；真实 PostgreSQL/Go/Godot 主流程 e2e 与展示录像通过；8 方向普攻在 VFX 开/关下均命中并可由动作读出举刀-下劈-接触-收势，连击 a/b/c、三武器与野外群战视频/截图归档，报告含前后对比、许可来源与性能实测。
