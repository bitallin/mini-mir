# 角色面板与角色系统设计（装备 · 状态 · 属性 · 技能 · 成长）

**Status:** implemented（工程完成，产品负责人验收待确认） · **Updated:** 2026-12-28
[GDD](../../GAME_DESIGN.md) · [UI 规范](../../UI_UX_DESIGN.md) · [装备设计](../equipment/design.md) · [背包设计](../inventory/design.md) · [ADR-015](../../../decisions/README.md)

## 1. 目标与边界

角色与背包各自从 HUD 打开。装备、外观与属性均以服务端状态为准。

1. **角色入口**：底部切换基础、特殊、外观、属性。状态、技能与成长从「菜单」进入。
2. **装备**：基础页只展示实时 3D 角色和左右各 6 个装备位，第 12 位为玉佩。特殊页设异戒 2、神兵传承 1、神器 1、世界印章 1、魂骨 6、命兽 3、文明遗器 3、古代铭文 4（两两分组）。神器沿用独立成长数据。
3. **状态（Status）**：角色基础信息（角色名、等级、经验、生命、魔法）、当前称号、行会（盟约）及福利、位置与 PK 状态（和平/纷争、PK 值、安全区/野外/决斗/阵亡）、增益与减益效果列表（名称、类别、剩余时间、效果说明）。
4. **属性（Stats）**：按 `根基 / 攻伐 / 守御 / 流转 / 元素 / 月辉` 六组展示全部属性有效值（含只读派生：防御减伤、有效生命）；选中任一属性查看来源明细（基础/等级/装备/强化/词缀/套装/被动/天赋/增益/行会）与公式/实际生效说明。
5. **技能（Skills）**：主动与被动技能列表、技能等级、学习与升级（技能点 + 金币）、效果/冷却/魔法消耗/元素与范围；4 格快捷技能栏配置与服务端权威校验；HUD 四技能弧直接渲染快捷栏并实时显示冷却/魔法是否足够。
6. **成长（Growth，扩展体系入口）**：二级页签 `天赋 / 称号 / 时装 / 神器`。区分“装备=数值+外显主体”“时装=只改变外显的幻化层”“独立养成=天赋（构筑）、称号（表达）、神器（改变规则）”，为后续特殊装备/宝石等扩展保留稳定边界。
7. **统一属性来源**：服务端 `character.go` 作为唯一属性聚合与结算入口，输出 `attack/defense/max_hp/max_mp/stats/breakdown`，战斗、面板、HUD、对比与测试共用同一结果，禁止客户端自行推算权威数值。

**非目标（本切片不做）**：完整行会管理（创建/审批/聊天/排名/领地）、玩家交易/拍卖/邮件、宝石镶嵌/洗练/重铸、装备耐久、多职业技能树/转职、多职业 PK 惩罚（红名爆装）、离线挂机、付费时装商城、跨服/赛季。上述扩展在 [第 9 节](#9-扩展边界与后续) 划定进入条件与职责边界。

## 2. 调研依据与行业术语

> 说明：本环境 WebSearch 未返回可引用结果、WebFetch 受网络策略限制（与 [装备设计](../equipment/design.md)、[背包设计](../inventory/design.md) 记录一致），未在线抓取原文；下表为对成熟品类公开常识结构与项目既有设计的归纳，不复制任何外部素材、代码或文本。

| 来源类型 | 成熟做法 | 采用 | 规避 |
| --- | --- | --- | --- |
| 《热血传奇》/ Mir2 类 | 角色/包裹（C 键）分离又互跳：纸娃娃装备栏按部位直观展示；属性页列出攻击/防御/魔御/敏捷/准确/幸运等；技能页（F 键）按职业显示已学/可学与熟练度；等级、经验、PK 模式（和平/善恶/全体）、行会与称号身份；数值呈“平面可读”而非复杂公式 | 装备页保留纸娃娃+行囊联动；状态页独立展示等级/经验/生命/魔法/称号/行会/PK；技能页显示主动/被动与等级；术语使用“纸娃娃、词条、极品、快捷栏、行会、PK 模式” | 不让核心成长全部依赖随机掉落；不做无上限强化与红名爆装惩罚 |
| 我本沉默 / 沉默衍生 | 低倍率长线养成；特戒/护身符等改变规则的特殊装备；行会/阵营归属感；称号与声望身份 | 神器作为改变规则（月相护心：濒死保命）独立于基础槽位；行会以“盟约”提供小型属性和身份标签 | 首期不铺开十几个特殊槽；行会不做无意义的空壳按钮 |
| 《暗黑破坏神》II–IV | Character Sheet 把属性分成核心、进攻、防御、资源等组并支持展开明细；纸娃娃与物品比较（Tooltip + 差值）；词缀/套装/传奇特效分层；技能树按等级解锁并消耗点数；按点重置；幻化（Transmog）只改外观 | 属性分组与来源展开；详情对比与差值；技能学习/升级/重置；装备=数值、外观=幻化、天赋=构筑；品质颜色+文字+形状三重编码 | 不做海量词缀表与数值表式 UI；不把技能树做成首期不可读的 60 点巨型树 |
| 《传奇4》/ MIR4 | 移动端横屏单入口：角色窗口分 Equipment/Stats/Skills/Class 等页签；强化与灵兽/精灵等独立养成入口；自动战斗与技能轮盘联动；清晰的战力/属性摘要 | 横屏多页签统一入口；属性摘要+分组列表；4 格快捷技能栏与 HUD 技能弧一一对应；成长入口用二级页签收纳扩展系统 | 不堆砌首期无内容的“赛季/商城/精灵”空入口；不引入付费战力 |
| 现代移动 ARPG / 放置 RPG | 单面板“角色预览 + 槽位 + 背包 + 详情”；触控大按钮、固定分页、即时对比与差值；红点/新标记克制使用；清晰的禁用原因与空态引导 | 960×540 基准等比安全区缩放；最小触控 32–42 px；所有操作面板内完成；重复点击/状态变化解除二次确认 | 隐藏操作、遮挡网格的巨幅弹窗、粒子与动画堆砌 |

**通用术语（面板与文档统一使用）**

| 术语 | 英文 | 本项目定义 |
| --- | --- | --- |
| 角色面板 | Character Panel | 统一多页签角色界面（装备/状态/属性/技能/成长） |
| 纸娃娃 | Paper Doll | 按槽位排列的角色装备可视化布局 |
| 属性来源明细 | Stat Breakdown | 某一属性由基础/等级/装备/词缀/强化/套装/被动/天赋/增益/行会分项相加的结果 |
| 有效值 | Effective Value | 计入上限截断、减伤公式、攻速/冷却换算后的实际生效结果 |
| 增益 / 减益 | Buff / Debuff | 限时改动属性的状态效果，带来源、剩余时间与效果说明 |
| 快捷技能栏 | Quickbar | 4 格主动技能槽，HUD 四技能弧直接读取并施放 |
| 技能等级 | Skill Rank | 已学技能 1..N 级，影响伤害百分比或被动加成 |
| 天赋 | Talent | 独立于掉落的构筑加点（3 分支 9 节点，点数来自等级） |
| 称号 | Title | 成就/任务/等级解锁的身份展示，默认不提供战斗属性 |
| 外观 / 幻化 | Fashion / Transmog | 使用已拥有的装备外观覆盖当前穿戴外显，不影响属性与槽位 |
| 神器 | Artifact | 独立槽位、改变规则而非叠加基础数值的稀有装备 |
| 行会 / 盟约 | Guild / Order | 身份归属与小型福利（本切片为加入制盟约，玩家创建行会后续） |
| PK 模式 / PK 值 | PK Mode / PK Value | 和平（默认）或纷争；纷争模式下可野外攻击同模式玩家，击杀累积 PK 值并随时间衰减 |

**结论**：保留传奇式“打怪爆装→即爆即穿→属性直观变化”的爽感与身份表达，用暗黑式来源透明、构筑与幻化提升长期深度；以单页签工作流、统一属性源与明确禁用原因控制移动端认知负担；首期每个入口都对应可验证的真实规则，不做占位按钮。

## 3. 信息架构与入口

```
角色 → 基础 / 特殊 / 外观 / 属性
背包（B）→ 6×4 行囊 · 物品详情与比较 · 整理与回收
菜单 → 角色管理
├─ 状态 Status    ── 角色信息（名字/等级/经验/生命/魔法/位置）· 当前称号 · 行会与福利 · PK 状态
│                    · 增益/减益状态列表（剩余秒数 + 效果说明）
├─ 属性 Stats     ── 分组导航 · 属性列表（有效值 + 来源摘要）· 选中详情（来源明细 + 公式/生效）
├─ 技能 Skills    ── 快捷栏 4 格 · 主动技能 · 被动技能 · 详情（等级/消耗/冷却/效果）
│                    · 学习 / 升级 / 配置快捷栏
└─ 成长 Growth    ── 二级页签
     ├─ 天赋 Talents  ── 3 分支 9 节点 · 加点/前置/等级门 · 点数 · 金币重置（两步确认）
     ├─ 称号 Titles   ── 已解锁/未解锁（解锁条件与进度）· 佩戴/卸下
     ├─ 时装 Fashion  ── 按槽位从已拥有装备外观选择幻化 · 显示时装/显示装备开关 · 清除
     └─ 神器 Artifact ── 月相之心（Lv.2 解锁）· 装备/卸下 · 冷却状态与保命规则说明
```

**层级与职责边界**

| 层级 | 系统 | 唯一职责 | 数值/外显 | 持久化位置 |
| --- | --- | --- | --- | --- |
| 装备主体 | 基础装备、词缀、强化、套装、消耗/材料 | 掉落与成长主循环；提供基础数值与外显 | 攻击/防御/生命 + 词缀 + 强化 + 套装 | `progress_state` JSONB |
| 外观表达 | 时装（幻化）、称号 | 只改变外显/身份，不改变任何战斗数值 | 无战斗数值（称号默认不加属性） | `progress_state.fashion/title` |
| 独立养成 | 天赋、技能等级 | 不依赖掉落的构筑选择；消耗等级点 | 多组属性/机制（有来源明细） | `progress_state.talents/skills` |
| 规则型装备 | 神器 | 独立槽位改变规则（濒死保命），不叠加基础三属性 | 机制（冷却）+ 无平面属性 | `progress_state.artifact` + 冷却于战斗状态 |
| 社会与对抗 | 行会盟约、PK 模式 | 身份归属、小型福利、PVP 开关与 PK 值 | 小型属性来源 + 规则 | `progress_state.guild/pk_mode/pk_value` |
| 战斗瞬时 | 魔法值、技能冷却、Buff/Debuff、神器冷却 | 战斗内资源与限时状态 | 通过统一属性源参与结算 | `combat_state`（检查点原子保存） |

## 4. 界面与交互设计（960×540 横屏基准）

### 4.1 面板框架与适配

- 右侧浮窗以 444×534 为设计基准，在安全区内等比缩放，宽度不超过 43.5%，高度不超过 86.4%。保留左侧摇杆移动，拦截战斗操作。
- 角色与背包采用月夜山关、暗金细边和青玉选中态。详细管理页沿用居中布局。

### 4.2 装备（Equipment）

- 基础页只展示实时 3D 角色和左右各 6 个装备位，第 12 位为玉佩。特殊页设异戒 2、神兵传承 1、神器 1、世界印章 1、魂骨 6、命兽 3、文明遗器 3、古代铭文 4（两两分组）。神器沿用独立成长数据。
- 外观页按部位分页展示已拥有装备，可试穿、应用或恢复默认。预览不改变人物属性。
- 交互与安全边界沿用 [背包设计](../inventory/design.md)：筛选/排序/分页、详情/对比/套装投影、强化/锁定/拆分/丢弃/单件与批量回收（两步 3 s 确认、极品显式确认）、扩容、一键整理、新标记 `seen`；所有经济动作 `request_id` 幂等、客户端同样拒绝 pending/inflight 同签名动作。

### 4.3 状态（Status）

- **左栏 288×456**：
  - 顶部角色卡：3D 预览台复用（288×188）+ 名字/当前称号/行会标签 + `Lv.N`；
  - 资源条：生命（红）`当前/上限`、魔法（蓝）`当前/上限`（实时随快照变化）、经验（暗金）`xp/xp_next` 与百分比、等级；
  - 位置与生存状态：`安全区/野外`、`存活/倒地`、`决斗中/无`、PK 模式摘要。
- **中栏 300×456**：
  - `角色信息` 列表：角色名、等级、经验、生命、魔法、称号（当前）、行会（当前 + 福利说明）、所在区域、PK 状态；
  - `行会` 区：当前盟约名称/描述/福利；下方两个盟约按钮（守夜盟约 / 余烬商会）点击加入/切换；已加入时显示「退出盟约」；操作需在安全区（服务端校验，原因 `not_in_safe_zone`）；按钮选中态、禁用态与提示清晰。
  - `PK` 区：当前模式 `和平 / 纷争` 切换开关（点击发送 `pk` 动作）、PK 值 `N` 与说明文字（纷争模式可攻击同模式野外玩家；击杀 +10 PK 值；每 60 s 自然衰减 1 点）。
- **右栏 324×456**：
  - `增益与减益` 区：逐行显示当前 Buff/Debuff（图标 + 名称 + 类别文字「增益/减益」+ 剩余秒数 `x.xs` + 效果说明最多两行）；持续时每帧由最新快照剩余 Tick 刷新；空态显示「暂无状态效果」与获取提示（施放战技、接受月泉祭司祝福或受到霜蚀攻击）。增益使用青绿/金，减益使用橙红，同时用「增益/减益」文字与图标轮廓区分，不只靠颜色。
- 状态页所有数据来自服务端快照（`growth`、`buffs`、`mp/max_mp`、`title`、`guild`、`pk_mode/pk_value`），不本地推算。

### 4.4 属性（Stats）

- **左栏 196×456**：属性分组纵向列表（`根基 / 攻伐 / 守御 / 流转 / 元素 / 月辉`），每组显示名称、属性项数量与已有非零来源的概要；选中组以金边高亮。
- **右栏 704×456** 分上下两区：
  - 上区（280 高）为当前组属性卡两列排布（每行高 52）：左侧属性名 + 格式标签（数值/百分比），右侧有效值（大号纸白，非零属性金/品质色提示），下方一行来源摘要（如 `装备 +12 · 天赋 +4 · 增益 +6`）；选中行纸白描边+脉冲。
  - 下区（164 高）为选中属性详情：名称、有效值、说明文字、来源明细表（按 基础/等级/装备/词缀/强化/套装/被动/天赋/增益/行会 列出非零项与数值，正绿负红），以及实际生效说明（由内容目录 `effective_hint` 给出，如防御减伤公式、攻速折算挥击 Tick、冷却缩减后的实际冷却、魔法回复每秒点数、上限截断说明）。
- 属性值全部来自服务端 `growth.attack/defense/max_hp/max_mp/stats/breakdown`；派生项 `defense_reduction`（`100×防御/(100+防御)`，1 位小数）与 `effective_hp`（`max_hp/((1-防御减伤)×(1-免伤))`）由服务端计算并随 `stats` 下发，客户端仅在缺省快照时按同公式兜底显示。

### 4.5 技能（Skills）

- **左栏 232×456**：
  - 顶部 `技能点 N`、`金币` 摘要与规则提示；
  - `快捷栏` 4 槽纵向排列（每槽 208×58，显示键位 `Q / 1 / 2 / 3`、技能图标、名称、冷却/就绪、魔法消耗；选中目标槽金边高亮）；
  - 提示文案：选中已学主动技能后点击槽位或「配置到快捷栏」；点击已配置槽位选中该技能；「移除」按钮清空当前槽位。
- **中栏 300×456**：`主动技能` 列表（icon + 名称 + `Lv.n/max` + 元素/类型 + 冷却与魔法消耗摘要）与 `被动技能` 列表（icon + 名称 + `Lv.n/max` + 加成摘要）；未学显示「未学习」灰态与等级门；点击选中并由右侧显示详情。
- **右栏 356×456**：技能详情卡：
  - 图标、名称、`主动/被动 · 元素 · Lv.n/max`、描述（按当前等级换算后的伤害/加成数值）；
  - 数值表：伤害百分比（当前→下一级）、冷却（含冷却缩减后的有效 Tick/秒）、魔法消耗、施放/落点时间、范围/角度、自增益效果、被动每级加成；
  - 操作按钮：`学习`（未学且满足等级与资源）、`升级`（已学且未满级）、`配置到快捷栏`（主动且已学）、`移除快捷栏`（当前选中槽位已配置该技能）。禁用时显示明确原因（等级不足 / 技能点不足 / 金币不足 / 已满级 / 已掌握 / 被动不可配置）。
- **联动 HUD**：HUD 右下技能弧 4 个圆形按钮直接读取 `growth.quickbar` 与技能定义；空槽暗显，已配置显示图标/名称/冷却环与剩余秒数；点击或 `Q`（槽 0）/`1`/`2`/`3` 发送 `skill` 动作；魔法不足或冷却中由服务端拒绝并给出 `not_enough_mana`/`cooldown` 浮字与 `cancel` 音；面板内学习/升级/配置由服务端事件确认后即时同步快捷栏与战斗数值。

### 4.6 成长（Growth：天赋 / 称号 / 时装 / 神器）

- 二级页签位于内容区顶部（4 项，每项 96×28）：`天赋 / 称号 / 时装 / 神器`；下方为各子页内容。
- **天赋**：
  - 左/中（约 520 宽）三列分支（攻势/守御/机变），每列标题+说明，3 个节点卡片（140×96）：名称、`n/max` 层级点、效果摘要、前置未满足/点数不足/已满级状态；点击选中。
  - 右侧 340 详情卡：节点名、分支/层级、当前/最高等级、前置条件、每级效果与累计效果、`学习/提升`（消耗 1 点）、`重置天赋`（金币 80，两步确认，重置返还全部点数）。顶部显示 `可用点数 / 总点数（等级 × 1）`。
- **称号**：
  - 左侧列表（已解锁按解锁顺序 + 未解锁灰态，显示条件描述与进度如 `Lv.2/3`、`守夜契约 未完成/已完成`）；选中显示详情；右侧详情卡显示称号名、来源/条件、描述与 `佩戴`/`已佩戴` 状态。佩戴后世界名牌、HUD 身份区与状态页同步。
- **时装**：
  - 左侧 11 槽选择（复用纸娃娃样式，显示当前幻化/穿戴来源）；中间为选中槽位可用的已拥有外观列表（图标、装备名、品质，来自行囊与已穿戴的装备定义，按品质排序），含「默认（显示当前穿戴）」项；右侧详情与操作：`应用幻化` / `清除幻化`，以及 `显示时装 / 显示装备` 开关（`fashion_show`）。
  - 应用后角色 3D 预览与世界外显（含他人视角）立即更新；属性不变。
- **神器**：
  - 单槽卡片：月相之心图标/名称/解锁条件 `Lv.2`（未解锁灰态显示进度）、效果说明「濒死时保留 1 点生命，不消耗本次伤害（冷却 90 秒）」、当前冷却剩余时间（来自战斗状态 `artifact_cd`）、`装备/卸下` 按钮；装备后受击触发时浮字「月相护心」与横幅，事件同步。
- **反馈**：所有页签操作复用既有 `tap / cancel / ready / use / lock / split / salvage / enhance` UI 音效；学习/升级/天赋/佩戴使用 `ready` 或 `enhance`，拒绝使用 `cancel`；面板 toast 显示成功/拒绝原因；持续状态（冷却、Buff 时间）逐帧刷新。

### 4.7 异常与边界交互

| 场景 | 表现 |
| --- | --- |
| 操作中死亡/离线/转图 | 面板自动关闭（既有行为），所有状态由服务端快照恢复 |
| 技能点/金币不足、等级不足、未学/已满级 | 按钮禁用 + 原因文案 + 服务端二次拒绝（`insufficient_points`/`insufficient_gold`/`level_too_low`/`not_learned`/`max_level` 等） |
| 快捷栏配置空/非法/被动 | 客户端仅允许主动已学技能；服务端校验 `unknown_skill`/`passive_skill`/`not_learned`/`invalid_slot` |
| 魔法不足/冷却中/安全区施法 | 服务端 `not_enough_mana`/`cooldown`/`casting`/`dead`/`no reason`（安全区）拒绝，浮字提示，不扣魔法不进入冷却 |
| 天赋前置未满足/点数不足/重置金币不足 | 明确原因 `prerequisite`/`insufficient_points`/`insufficient_gold`；重置两步确认 |
| 行会操作非安全区 | 服务端 `not_in_safe_zone` 拒绝 |
| 纷争模式在安全区攻击 | 安全区仍免伤，攻击被拒（与既有规则一致） |
| 幻化物品未拥有/槽位不符 | 服务端 `not_owned`/`wrong_slot` 拒绝，不改变外观 |
| 神器未解锁/未装备 | `level_too_low`/`not_owned` 拒绝 |
| 重复点击/请求丢失 | 客户端 pending/inflight 去重；状态变更均走快照确认；重连后以检查点为准（魔法、Buff、冷却、神器冷却随战斗状态恢复） |

## 5. 数据模型与统一属性源

### 5.1 属性目录与分组（`content/character/core.json`）

六组：`根基 / 攻伐 / 守御 / 流转 / 元素 / 月辉`。24 条可加属性 + 2 条只读派生（`defense_reduction` 防御减伤、`effective_hp` 有效生命）；`xp_bonus` 为元属性，保留在服务端可加集合与上限表但不进入战斗属性目录与快照 `stats`。

| 组 | 键 | 中文 | 格式 | 说明 | 上限 | 主要来源 |
| --- | --- | --- | --- | --- | --- | --- |
| 根基 | `max_hp` | 生命上限 | 数值 | 角色的最大生命值，决定倒地前可承受的伤害。 | — | 等级+装备 |
| 根基 | `max_mp` | 魔法上限 | 数值 | 施放主动战技所需的魔法资源上限。 | — | 等级 |
| 根基 | `attack` | 攻击力 | 数值 | 普通攻击、战技与月辉解放的基础伤害来源。 | — | 等级、武器 |
| 根基 | `defense` | 防御力 | 数值 | 按 100/(100+防御) 比例降低所受伤害（最低 1 点）。 | — | 防具 |
| 根基 | `defense_reduction` | 防御减伤 | 百分比(1位) | 由防御力换算的实际减伤比例（只读派生）。 | — | 派生（只读） |
| 攻伐 | `crit_rate` | 暴击率 | 百分比 | 攻击命中时造成暴击的概率，暴击由服务端统一判定。 | 100% | 词缀、天赋、被动 |
| 攻伐 | `crit_damage` | 暴击伤害 | 百分比 | 暴击时的伤害倍率，基础为 150%。 | 400% | 词缀、天赋 |
| 攻伐 | `attack_speed` | 攻击速度 | 百分比 | 提高普通攻击频率，缩短挥击周期。 | 100% | 词缀、天赋 |
| 攻伐 | `damage_bonus` | 增伤 | 百分比 | 提高造成的全部直接伤害（普攻、战技与持续伤害）。 | 100% | 盟约、天赋 |
| 攻伐 | `break_power` | 破势 | 百分比 | 提高命中时对目标破势条的累积效率。 | 100% | 词缀、天赋、武器 |
| 守御 | `damage_reduction` | 免伤 | 百分比 | 按比例降低受到的全部伤害（怪物与玩家通用）。 | 75% | 天赋、套装、防具词缀 |
| 守御 | `effective_hp` | 有效生命 | 数值 | 计入防御减伤与免伤后可承受的直接物理伤害总量（只读派生）。 | — | 派生（只读） |
| 守御 | `poise` | 定力 | 百分比 | 稳固架势：降低受到的控制时长与破势累积。 | 60% | 防具词缀、天赋、盟约 |
| 守御 | `life_steal` | 生命偷取 | 百分比 | 对怪物造成伤害后按比例回复自身生命。 | 50% | 词缀、天赋 |
| 守御 | `mana_regen` | 魔法回复 | 数值 | 每秒自动回复的魔法值。 | 30% | 天赋、增益 |
| 流转 | `cooldown_reduction` | 冷却缩减 | 百分比 | 缩短主动战技的冷却时间（上限 60%）。 | 60% | 天赋、饰品 |
| 流转 | `move_speed` | 移动速度 | 百分比 | 提高或降低角色的移动速度（最低 -50%，上限 50%）。 | 50% | 天赋、增益 |
| 元素 | `fire_damage` | 火焰伤害 | 百分比 | 提升火焰属性战技的伤害（余烬之力）。 | 100% | 词缀、天赋、盟约 |
| 元素 | `frost_damage` | 冰霜伤害 | 百分比 | 提升冰霜属性战技的伤害。 | 100% | 词缀、天赋 |
| 元素 | `shadow_damage` | 暗影伤害 | 百分比 | 提升暗影属性战技的伤害。 | 100% | 词缀、天赋 |
| 元素 | `fire_resist` | 火焰抗性 | 百分比 | 减少受到的火焰属性伤害（上限 75%）。 | 75% | 盟约、防具词缀 |
| 元素 | `frost_resist` | 冰霜抗性 | 百分比 | 减少受到的冰霜属性伤害（上限 75%）。 | 75% | 盟约、防具词缀 |
| 元素 | `shadow_resist` | 暗影抗性 | 百分比 | 减少受到的暗影属性伤害（上限 75%）。 | 75% | 盟约、防具词缀 |
| 月辉 | `moonlight_max` | 月辉上限 | 数值 | 月辉槽的容量，基础 100。 | 200% | 天赋、饰品、盟约 |
| 月辉 | `moonlight_gain` | 月辉获取 | 百分比 | 提高战斗行为获取的月辉值。 | 100% | 词缀、天赋 |
| 月辉 | `moonlight_power` | 月辉增伤 | 百分比 | 提高月辉解放的爆发伤害。 | 100% | 饰品、天赋、特殊装备 |

- 规则常量（`rules`）：`pvp_damage_coefficient=60`（PvP 最终伤害 ×60%，替代 PvE/PvP 四属性）；破势：`basic_attack_break=4`、`break_vulnerability_percent=20`、`monster_poise_normal=40`、`monster_poise_boss=180`、`monster_stagger_ticks=50`、`boss_stagger_ticks=40`、`player_poise_max=100`、`player_stagger_ticks=20`、`player_break_immunity_ticks=160`、`break_decay_delay_ticks=60`、`break_decay_step_ticks=20`、`break_decay_amount=10`；月辉：`base_moonlight_max=100`、`moonlight_gain_attack=3`、`moonlight_gain_skill=5`、`moonlight_gain_break=20`、`moonlight_gain_kill=10`、`moonlight_gain_dodge=10`、`moonlight_cost_min=50`、`moonlight_burst_percent=200`、`moonlight_burst_radius_m=2.2`、`moonlight_decay_delay_ticks=160`、`moonlight_decay_step_ticks=20`、`moonlight_decay_amount=5`。
- 技能可声明 `break_value`（0..100，普攻取 `basic_attack_break`）：焰轮斩/月弧斩/半月弯刀 8、刺杀剑术 12、逐日剑法 20、烈火引爆 25、开天斩 30、野蛮冲撞 40、攻杀 proc 8；怪物可选 `poise_max` 覆盖默认值。

### 5.2 统一结算模型（`character.go`）

```
playerStats = character.calculate(playerProgress, fighterBuffState, level, combatRules)

Sources:
  base      基础规则（character.rules / growth.player；含 base_moonlight_max）
  level     (level-1) × per_level
  equip     已穿戴装备基础属性
  enhance   强化带来的增量（只放大非零基础属性）
  affix     已穿戴装备词缀
  set       已穿戴套装奖励
  passive   已学被动技能：passive_bonus[stat] × skill_level
  talent    已加点天赋：node.bonuses[stat] × rank
  buff      当前增益/减益 + 姿态开关合计（可为负）
  guild     所属盟约福利

final[stat] = clamp(sum(sources), caps[stat])
defense_reduction = round(100 × defense / (100 + defense))
effective_hp = round(max_hp / ((1 - defense_reduction/100) × (1 - damage_reduction/100)))
max_mp = rules.base_mana + (level-1) × rules.mana_per_level + bonus(max_mp)
```

- `breakdown` 下发所有非零来源分项；`stats` 下发 24 条可加属性（`xp_bonus` 除外）的最终值与 2 条派生值；顶层兼容字段 `attack/defense/max_hp/max_mp` 保持一致。
- 伤害管线（服务端唯一）：
  1. 基础伤害：普攻 `attack`；技能 `max(1, attack × (damage_percent + (level-1)×damage_per_level) / 100)`。
  2. 暴击：若 `crit_rate > 0` 且服务端 RNG 命中，`damage = max(1, round(damage × crit_damage / 100))`，事件带 `crit=true`。
  3. 增伤桶：`× (1 + damage_bonus/100)`；伤害战技另乘 `(1 + 对应元素伤害/100)`；对失衡目标再 ×`(1 + break_vulnerability_percent/100)`。
  4. 对玩家：上述结果 × `pvp_damage_coefficient/100`（60%）。
  5. 受击：防御减伤 `100/(100+def)`（可被技能破甲削减）→ 对应元素抗性 → 通用免伤 `damage_reduction` → 最低 1 点；若已装备神器且冷却为 0 且此次伤害将导致死亡，则保留 1 点生命并触发神器冷却。
  6. 生命偷取在命中怪物后按实际伤害回复（不超过生命上限）。
  7. 月辉解放：`攻击力 × (消耗月辉/100 × moonlight_burst_percent/100) × (1 + moonlight_power/100)`，无视防御/元素抗性、不暴击、不吃增伤/元素/破绽；对玩家 × PvP 系数；仅再乘目标免伤。
  8. 控制时长与受破势累积 ×`(100 - poise)/100`。
- 默认所有新属性为 0（暴击伤害 150、魔法回复 2、月辉上限 100）。

### 5.3 技能、魔法与快捷栏

- **魔法值**：`max_mp = base_mana(60) + (level-1)×mana_per_level(10) + 加成`；当前 `mp` 保存在 `fighter` 与战斗检查点（`playerCombatState.mp`），初始/升级/复活/治疗回满；按 `mana_regen` 累积回复；施放主动伤害/增益技能先校验并扣除 `mana_cost`，不足拒绝 `not_enough_mana`。
- **技能定义**（`shared/schemas/skill.schema.json` 扩展，向后兼容）：
  - 公共：`kind`（active/passive，默认 active）、`icon`、`element`（physical/fire/frost/shadow）、`level_req`、`max_level`、`learn_cost{points,gold}`、`upgrade_costs[]`（长度 `max_level-1`）。
  - 主动：`effect`（damage/buff，默认 damage）、`range_m/half_angle_deg/cast_ticks/impact_ticks/cooldown_ticks`、`mana_cost`、`damage_percent`（damage 型 100..300）、`damage_per_level`、`self_buff`（命中时施加的 buff，可空）。
  - 被动：`passive_bonus{stat: per_level}`（无几何/伤害字段）。
- **内容**：
  - `skill.flame_wheel` 焰轮斩：主动·火焰·Lv1·5 级·伤害 150%+15%/级·冷却 100 Tick·魔法 12·命中施加 `buff.ember_afterglow`。
  - `skill.moon_cleave` 月弧斩：主动·暗影·Lv2·5 级·伤害 115%+12%/级·冷却 60 Tick·魔法 8。
  - `skill.iron_vow` 守夜壁垒：主动·增益·Lv2·1 级·冷却 300 Tick·魔法 15·施加 `buff.iron_vow`。
  - `skill.ember_heart` 余烬之心（被动）：每级 `max_hp +14`、`pve_reduction +1%`。
  - `skill.night_instinct` 守夜直觉（被动）：每级 `crit_rate +2%`、`attack_speed +1%`。
- **成长状态**（`progress_state`）：`skills{id: level}`、`skill_points`、`quickbar[4]`（字符串，空槽 `""`）。初始：已学 `skill.flame_wheel` 1 级、快捷栏 `[flame_wheel, "", "", ""]`、技能点 1。升级/学习消耗技能点（与金币），技能点每级 +1（`skill_points_per_level`）。
- **冷却**：`fighter.skillCD` 改为按技能 ID 的映射；快照本人 `skill_cd` 保留为主槽技能冷却（兼容旧客户端/HUD），新增 `skill_cds{id: ticks}`。冷却缩减只影响有效冷却。
- **动作**：`skill`（施放，校验已学/冷却/魔法/存活/安全区/读条），`learn_skill`、`upgrade_skill`（技能成长），`assign_skill`（`slot` "0".."3" + `skill_id`，空串清空）。事件 `skill_learn`/`skill_upgrade`/`skill_assign`（`skill`、`slot`、`level`、`points`、`gold`、`reason=duplicate` 等）。

### 5.4 增益与减益（Buff / Debuff）

- 内容定义：`id`、`display_name`、`description`、`kind`（buff/debuff）、`duration_ticks`（1..1200）、`icon`、`effects{stat: 有符号整数}`（仅可加属性）。效果按同名刷新持续时间（不叠加层数，避免无限堆叠）；`control:"stun"` 的眩晕时长对玩家按 定力 缩减（`max(1, round(duration×(100-定力)/100))`），事件 `duration_ticks` 同步为缩减后的值。
- 来源：技能命中（`self_buff`）、主城治疗 NPC 服务（月泉祝福：治疗同时回满魔法并施加 `buff.moon_blessing` 30 s）、怪物命中（`monster.on_hit_buff`，霜羽鸦命中施加 `debuff.frostbite` 5 s）。
- 运行态：`fighter.buffs map[string]buffState{id, remaining}`；每 Tick 递减，归零移除并发出过期事件；变化时触发生命上限调整；持久化在 `playerCombatState.buffs`（剩余 Tick 校验 ≤ 定义上限、ID 合法、不重复）。玩家死亡/复活清除减益与增益？死亡时清空增益与减益（保持复活干净）；重连保留（检查点/内存）。
- 同步：快照本人 `buffs[{id, remaining_ticks}]`；事件 `buff`（`buff`、`target/source`、`reason=applied/expired`、`duration`、`amount`?）；客户端 HUD 浮字、状态页实时列表与音效。
- 属性参与：增益/减益效果汇总为 `breakdown` 的 `buff` 来源（可能为负）。

### 5.5 称号

- 内容：`id`、`display_name`、`description`、`condition{kind: "level"|"quest"|"always", level?, quest?}`（客户端展示条件文本；服务端权威判定）。
- 初始解锁 `title.night_watch`；提供 `title.ash_road_walker`（Lv.3）、`title.vigil_keeper`（完成 `quest.ashroad_vigil`）、`title.ember_vanguard`（完成 `quest.embermoon_01_ash_hunt`）、`title.crypt_warden`（完成 `quest.embermoon_02_crypt_captain`）、`title.moon_warden`（Lv.10）。
- 解锁刷新：等级变化（`grantXP` 升级）与任务完成（`questSystem` 调用 growth 钩子）时检查；解锁写入 `progress_state.titles`（稳定 ID 列表），`title` 为当前佩戴（必须已解锁，默认 night_watch）。称号默认不加任何战斗属性。
- 动作 `select_title`（`title_id`），事件 `title`（`title`、`reason=selected/unlocked/locked`）；快照本人 `titles[]` 与 `title`，公开摘要 `title`；世界名牌与 HUD 身份区显示佩戴称号。
- 持久化：`progress_state.titles/title`；恢复校验 ID 合法、去重、当前称号在已解锁集合内（旧档缺省为 night_watch）。

### 5.6 天赋

- 内容 `talents.branches[3]` 与 `talents.nodes[9]`：`id`、`branch`、`tier`(1..3)、`display_name`、`description`、`max_rank`(1..5)、`requires[]`（前置节点需至少 1 级）、`level_req`、`bonuses{stat: 每级值}`；每级消耗 1 点。
- 点数：总点数 = `level × talent_points_per_level`（1/级）；可用 = 总点数 − Σ(已加点数)；初始 Lv1 有 1 点。重置消耗 `talent_reset_gold`（80 金币），返还全部点数（保持已学技能不变）。
- 动作：`learn_talent`（`talent_id`，+1 级，校验节点/前置/等级/点数）、`reset_talent`。事件 `talent`（`talent`、`rank`、`points`、`reason`）；快照本人 `talents{id: rank}`、`talent_points`、`talent_points_total`。持久化 `progress_state.talents`（校验 ID、等级上限、前置、重算点数非负）。
- 属性效果经统一属性源进入 `breakdown.talent`，即时影响战斗结算与 HUD/面板。

### 5.7 时装（幻化）

- 模型：`progress_state.fashion{slot: item_definition_id}` 与 `fashion_show`（默认 true）。幻化只能选择**已拥有**的装备定义（行囊中或已穿戴）且槽位类别匹配（如 `bracelet` 可幻化到 `bracelet_1`/`bracelet_2`）；只能覆盖外观，不影响 `equipment` 与任何属性。
- 动作：`fashion`（`slot` 必填、`item_id` 为定义 ID，空串清除该槽幻化）、`fashion_show`（`enabled` 布尔）。事件 `fashion`（`slot`、`item`、`reason=applied/cleared`）与 `fashion_show`（`enabled`）。
- 外显投影：服务端计算 `appearance`（槽位→物品定义 ID）：当 `fashion_show` 且该槽有有效幻化时用幻化定义，否则用穿戴定义；本人 `growth.appearance` 与远端摘要 `gear` 均使用 `appearance`，从而本人预览、世界模型与他人视角一致；3D 预览在编辑“外观预览”时临时覆盖选中物品。
- 持久化校验：槽位存在、定义存在、已拥有、类别匹配；失效条目恢复时拒绝或按旧档清理（严格校验）。

### 5.8 行会（盟约）

- 内容 `guilds`：`id`、`display_name`、`motto`、`description`、`perk` 说明与 `bonuses{stat: 值}`、图标键。
  - `guild.nightwatch` 守夜盟约：`damage_reduction +3`、`frost_resist +10`、`shadow_resist +10`、`poise +5`。
  - `guild.emberforge` 余烬商会：`damage_bonus +5`、`fire_damage +5`、`fire_resist +10`。
- 动作 `guild`（`guild_id`，空串退出）：校验盟约存在、玩家存活且在安全区（`not_in_safe_zone`）；加入/切换/退出写入 `progress_state.guild`（空串为无）。事件 `guild`（`guild`、`reason=joined/left/unknown_guild`）；快照本人 `guild`，公开摘要 `guild`；属性来源 `breakdown.guild`。
- 取舍：本切片不做玩家自建行会/审批/行会聊天/排行/领地；内容驱动的“盟约”已具备真实身份标签、福利与持久化，后续可把玩家行会作为同一 `guild` 字段的第二种来源扩展而不改面板结构。

### 5.9 PK 状态与纷争模式

- 状态：`progress_state.pk_mode`（`peace` 默认 / `free`）、`pk_value`（0..10000）；`combat_state.pk_decay` 计数（0..DECAY）。安全区始终免伤并禁止一切 PvP 命中。
- 动作 `pk`（`enabled` true→free false→peace）：任何存活状态可切换（安全区/野外）；切换清除自动战斗；事件 `pk`（`reason=peace/free`、`amount=pk_value`）。
- 规则：`free` 模式且双方均在安全区外、攻击者与目标均为 `free` 时，普攻与战技可命中附近/扇形内其他 `free` 玩家（优先决斗对手，其次选中怪物；无决斗/无怪物时自动指向范围内最近的 `free` 玩家）；击杀 `free` 玩家使攻击者 `pk_value += rules.pk_kill_value(10)` 并发出事件；每 `pk_decay_ticks(1200)` Tick 衰减 1 点；不爆装、不扣经验、不禁止进城（与既有安全区规则和 ADR-010 不惩罚方向一致，保持轻量）。
- 快照：本人 `pk_mode`/`pk_value`（在 growth 中）与 `pk_decay`（战斗状态持久化）；公开摘要可含 `pk_mode` 用于他人识别（可选）。状态页实时展示安全区/野外/决斗/阵亡、模式开关、PK 值及说明。

### 5.10 神器（规则型独立槽位）

- 内容 `artifacts`：`id`（`artifact.moon_heart` 月相之心）、`display_name`、`description`、`unlock_level`（2）、`cooldown_ticks`（1800 = 90 s）、`effect: "lethal_guard"`、`icon`。不带任何平面属性。
- 状态：`progress_state.artifact`（当前装备 ID 或空）；`playerCombatState.artifact_cd`（剩余 Tick）。
- 动作 `artifact`（`artifact_id`，空串卸下）：校验存在、未锁定等级（`level_too_low`）、存活；事件 `artifact`（`artifact`、`reason=equipped/unequipped`/`triggered`/`cooldown`）。快照本人 growth `artifact` + 战斗状态 `artifact_cd`。
- 触发：`hurtPlayer` 计算最终伤害后若 `hp - damage <= 0`、已装备神器且 `artifact_cd == 0`，则 `hp = 1`、`artifact_cd = cooldown_ticks`，事件 `artifact(reason=triggered)` 并浮字「月相护心」；本次伤害不击杀。冷却随检查点持久化，重连/重启保留。

### 5.11 持久化模型

- `characters.progress_state` JSONB（Schema v8，无新迁移），复用既有检查点事务/所有权/修订/幂等：
  - 既有：`level/xp/bag/equipped/equipment/first_drop_granted/supply_kit_granted/pickups/currencies/bag_capacity/bag_next/inventory_ops`
  - 新增可选：`skills`、`skill_points`、`quickbar`、`titles`、`title`、`talents`、`fashion`、`fashion_show`、`guild`、`pk_mode`、`pk_value`、`artifact`。
  - 旧档缺失时归一化为初始值（已学焰轮斩 1 级、快捷栏主槽、默认称号、天赋空、无幻化、无行会、和平、无神器），严格校验非法值（未知 ID/等级越界/前置不满足/重复/槽位不符/幻化未拥有）拒绝恢复。
- `characters.combat_state` 与 `position_checkpoints.combat_state` JSONB：新增 `mp`、`buffs[{id, remaining}]`、`skill_cds{id: ticks}`、`artifact_cd`、`pk_decay`、`moonlight/moonlight_idle`、`poise/poise_decay_idle/poise_immune`（恢复时按属性上限截断）；旧档缺失时 `mp` 恢复为 `max_mp`、其余为空/0；校验范围与引用。
- 所有新动作在既有单写入者 20 Tick 中执行，随版本号脏检查进入检查点；瞬时演出（冷却/Buff 剩余/魔法回复）不单独触发持久化直到变化阈值或既有检查点调度。

### 5.12 破势与失衡（`break_moon.go`）

- **怪物破势条**：上限取怪物 `poise_max`，未声明时领主 `monster_poise_boss=180`、其余 `monster_poise_normal=40`。命中累积 `round(基础破势 × (1+破势%/100))`；`break_decay_delay_ticks` 内未再受破势则每 `break_decay_step_ticks` 衰减 `break_decay_amount`。
- **失衡**：破势条满 → 打断前摇/恢复并进入 `broken`（普通 50 Tick、领主 40 Tick），期间不行动、不再累积破势，所受伤害 ×`(1+break_vulnerability_percent/100)`（破绽 +20%）；结束时发出 `break(reason=recovered)`。`monsterState` 快照携带 `poise/poise_max/broken`，随地图检查点持久化并在重生时清零。
- **玩家破势条**：上限 `player_poise_max=100`。受怪物命中按 `round(实际伤害/生命上限×100)` 累积，受玩家命中按招式 `break_value` 累积，均乘 `(1+攻击方破势%)×(1-定力%)`；满值触发硬直 `player_stagger_ticks=20` 并获得 `player_break_immunity_ticks=160` 的免疫（期间不再累积），事件 `break(reason=broken, duration_ticks)`。
- **定力**：缩短玩家受控时长与受破势累积（上限 60%）。
- **月辉联动**：造成任意目标失衡 +`moonlight_gain_break`。

### 5.13 月辉（`break_moon.go` + 战斗快照）

- **月辉槽**：`0..月辉上限`（`base_moonlight_max=100`，受属性加成），随玩家战斗检查点持久化（`moonlight/moonlight_idle`），倒地与重生清零；脱战 `moonlight_decay_delay_ticks=160` 后每 `moonlight_decay_step_ticks=20` 衰减 `moonlight_decay_amount=5`。
- **获取**：普攻命中 +`moonlight_gain_attack`、战技/触发技/溅射命中 +`moonlight_gain_skill`、造成失衡 +`moonlight_gain_break`、击杀 +`moonlight_gain_kill`、被锁定攻击被走位闪避（`dodge` 事件）+`moonlight_gain_dodge`，均 ×`(1+月辉获取%/100)` 并截断在上限。
- **月辉解放**（动作 `"moonlight"`，键位 `V`，自动战斗在 ≥80 时自动施放）：要求存活、未眩晕、非安全区且月辉 ≥ `moonlight_cost_min=50`（否则 `denied not_enough_moonlight`）；消耗全部月辉，对半径 `moonlight_burst_radius_m=2.2` 内怪物与可命中玩家造成月辉伤害，发出事件 `moonlight(amount=消耗月辉)` 与 `hit(reason=moonlight)`；无视防御/元素抗性/暴击/增伤，仅受 `moonlight_power`、目标免伤与 PvP 系数影响。
- **快照**：本人 `combat.players[i]` 携带 `moonlight/moonlight_max/poise/poise_max/break_stun`；HUD 底部显示月辉条与 `[V]` 提示，目标框与怪物名牌显示破势条与「失衡」。

## 6. 服务端技术方案（Go 权威）

- **新增 `apps/server/character.go`**：
  - 内容规则结构：`characterRules`（rules、groups、stats、buffs、titles、talents、guilds、artifacts）与校验 `validateCharacterRules`；`skillGrowthRules`（扩展 `skillRules`：Kind/Effect/Element/Icon/LevelReq/MaxLevel/ManaCost/DamagePerLevel/SelfBuff/PassiveBonus/LearnCost/UpgradeCosts/Costs）。
  - 属性引擎：`character.calculate(p, f)` 返回 `characterStats`（`Attack/Defense/MaxHP/MaxMP/Values map`、`Breakdown map[string]map[string]int`）；`growth.stats(p)` 改为调用统一引擎并保留兼容签名。
  - 成长子模块：`skills.go`（初始化/校验/学习/升级/配置/有效冷却与伤害缩放/被动汇总）、`buffs.go`（Buff 状态/Tick/应用/过期/汇总/持久化校验）、`progression.go`（称号/天赋/神器/行会/幻化/PK 的状态读写、校验、动作与事件）。
- **`growth.go`**：`progressState` 扩展字段与归一化；`exportProgress`/`restoreProgress` 深拷贝与严格校验；`stats` 委托统一引擎；`grantXP` 接入经验加成与升级时技能/天赋点/称号解锁/回满魔法；`equip/unequip/change` 调整最大生命/魔法；`playerSnapshot` 新增 `max_mp/stats/breakdown/appearance/skills/skill_points/quickbar/titles/title/talents/talent_points/talent_points_total/fashion/fashion_show/guild/pk_mode/pk_value/artifact`；`playerBrief` 的 `gear` 使用 `appearance` 并新增 `title/guild/pk_mode`。
- **`combat.go`**：
  - `fighter` 新增 `mp/maxMP/buffs map/artifactCD/pkDecay`，`skillCD` 改为 `map[string]int`（保留 `legacySkillCD` 或辅助方法输出主槽冷却）。
  - 合并技能规则：`character` 技能优先，`combatProfile.Skills` 作为旧测试/旧内容回退（无 character 时允许任意 profile 技能且不检查学习/魔法，保持既有单元测试语义）。
  - 施法：学习校验、魔法消耗、有效冷却（冷却缩减）、技能等级伤害缩放、元素/战技增伤、施放/命中时施加 `self_buff`（effect=buff 在落点施加）。普攻/技能命中接入暴击、PvE/PvP、元素、吸取；受击接入减伤、抗性、PvE/PvP 减伤、神器保命；移动步长接入移速；逐步 Tick 更新 Buff/魔法回复/PK 衰减/神器冷却。
  - 快照：`combatPlayerState` 新增 `MP/MaxMP`（公共）、`Buffs/SkillCDs/ArtifactCD`（本人）；`combatEvent` 新增 `Crit/Title/Talent/Rank/Buff/Duration/Points/Guild/Artifact/Mode/PKValue/Points` 等加法字段（严格白名单，省略为零值）。
  - 持久化：`exportPlayerCombat`/`restorePlayerCombat` 扩展并校验新字段。
- **`quest.go`**：治疗服务回满生命与魔法并施加 `buff.moon_blessing`；任务完成调用 `growth.onQuestCompleted` 刷新称号解锁（并发出事件）。
- **`world.go`/`loader`**：`loadWorldConfigs` 读取顶层 `character` 并挂到 `mapLayout.Character`；`newInstance` 将 character 规则挂到 `combat`/`growth`（兼容缺省 nil）。
- **`world_socket.go`**：`actionMessage`/`actionInput` 新增 `title_id/talent_id/artifact_id/guild_id`；`validAction` 为 `learn_skill/upgrade_skill/assign_skill/select_title/learn_talent/reset_talent/fashion/fashion_show/guild/pk/artifact` 添加严格互斥校验；`applyAction` 分发；协议保持 2，仅加法。
- **内容加载**：`build_maps.py --character content/character` 校验并输出 `client["character"]`（公开目录/描述/展示用技能数值）与 `server["character"]`（权威数值/条件/效果）；`character` 纳入 `content_version` 指纹。`monster.schema.json` 新增可选 `stats.element` 与 `on_hit_buff`，编译进服务端怪物规则（`combat.monsterRules`）并校验 Buff 引用。

## 7. 客户端技术方案（Godot 4.7.2）

- **`world_connection.gd`**：
  - `EVENT_KINDS` 新增 `skill_learn/skill_upgrade/skill_assign/title/talent/fashion/fashion_show/guild/pk/artifact/buff`；事件严格解析并校验新字段长度/范围（未知/畸形整包拒绝且不污染状态）。
  - `_accept_combat` 解析 `mp/max_mp`（缺省回落 `hp/max_hp` 或 0）、本人 `buffs`（数组、ID/剩余 Tick 校验）、`skill_cds`（ID→非负 int）、`artifact_cd`；`_accept_growth` 严格解析所有新字段（技能等级表、快捷栏 4 槽合法 ID/空串、称号数组与当前称号、天赋、点数、幻化映射、行会、PK、神器、`stats`/`breakdown` 非负/有符号整数、`appearance`）；缺省字段按旧档默认补齐；非法（未知快捷栏长度、点数与加点不符、互相矛盾、越界）拒绝。
  - 新请求发送器：`request_learn_skill/request_upgrade_skill/request_assign_skill/request_select_title/request_learn_talent/request_reset_talent/request_fashion/request_fashion_show/request_guild/request_pk/request_artifact`；`_pump_action` 以 100 ms 节奏排队发送（与现有 pending 字段一致模式）；`request_skill` 保持。
- **`combat_bag.gd`（角色面板）**：
  - 新增 `active_tab`（`equipment/status/stats/skills/growth`）与 `growth_tab`（`talents/titles/fashion/artifact`）；`configure_character(character: Dictionary, skills: Dictionary, combat_player: Dictionary)` 注入内容与展示规则；`set_state(state)` 更新 Buff/魔法等战斗瞬时状态；`layout_rects()` 在保留装备页全部既有键的前提下追加一级页签、各页签矩形与子页签矩形。
  - 界面沿用自绘 `draw_*` + `UI.text` 批处理与暗黑锻铁/暗金/骨白视觉语言；各页签独立 `_draw_status/_draw_stats/_draw_skills/_draw_growth_*` 与 `handle_tap` 分支；装备页几何与交互保持不动以保证既有端到端用例兼容；3D 预览容器在装备/状态页复用，在其它页隐藏并停更渲染目标以省性能。
  - 信号：新增 `learn_skill_requested / upgrade_skill_requested / assign_skill_requested / select_title_requested / learn_talent_requested / reset_talent_requested / fashion_requested / fashion_show_requested / guild_requested / pk_requested / artifact_requested`。
  - 音效复用 `sound_requested(clip)`：`tap/cancel/ready/use/enhance` 等；低档关闭脉冲/发光但对齐全部信息。
- **`combat_hud.gd`**：
  - 新增 `configure_character(character: Dictionary)` 与 `set_character_rules`；`_apply_growth` 读取 `quickbar/skills/title/guild/max_mp/stats` 等；`set_self_state` 读取 `mp/max_mp/buffs/skill_cds/artifact_cd`。
  - HUD 联动：身份区蓝条改为魔法条（`魔法 当前/上限`，空蓝警示），状态格“战技”显示主槽冷却；右下 4 个 `SKILL_SLOTS` 圆钮全部接入快捷栏（图标/名称/冷却环/剩余秒数/禁用态），点击或 `Q/1/2/3` 施放对应技能；`skill_id/skill_name/self_skill_cd` 保留为主槽值以兼容既有测试；名牌/身份区显示称号，Buff/Debuff 触发浮字与日志；`denied` 新增拒绝文案（`not_enough_mana`/`insufficient_points`/`insufficient_gold`/`not_learned`/`max_level`/`passive_skill`/`invalid_slot`/`prerequisite`/`not_in_safe_zone`/`unknown_talent`/`unknown_title`/`unknown_guild`/`unknown_artifact`/`locked_title` 等）。
  - 将新信号转发给 stage/connection；面板打开时拦截输入逻辑保持不变。
- **`combat_stage.gd`**：
  - `setup` 读取 bundle 顶层 `character` 并 `hud.configure_character`；
  - `_sync_player_gear` 优先使用 `growth.appearance`（本人）与远端 `gear`（已由服务端按幻化投影）驱动外显；
  - 事件处理补充新事件（技能学习/升级/配置、称号、天赋、幻化、行会、PK、神器、Buff）浮字/横幅/音效；魔法/冷却/神器冷却/状态由快照驱动 HUD/bag；
  - 世界名牌显示称号前缀（若有）与行会标签。
- **`online_world.gd`**：将 `bundle["character"]` 传入 stage（如接口变化）。
- **`combat_audio.gd`**：复用既有 26 条运行时音频；为新事件映射已有 UI/战斗音效（`ready/enhance/tap/cancel/use` 等），不新增外部采样。

## 8. 内容与数据驱动

- **新增 Schema**：`shared/schemas/character.schema.json`（`rules/groups/stats/buffs/titles/talents/guilds/artifacts` 全量校验与引用/数值约束）；扩展 `skill.schema.json`（主动/被动、效果类型、成长成本、被动加成、可选字段兼容旧校验）与 `monster.schema.json`（`stats.element`、`on_hit_buff`）。
- **新增内容**：`content/character/core.json`（单文件角色核心内容：规则、属性目录、4 个 Buff/Debuff、6 个称号、3 分支 9 天赋节点、2 个盟约、1 件神器）；`content/skills/` 新增 4 个技能并更新 `flame_wheel.json`；`continent_content.py` 为 `monster.frost_raven` 写入 `on_hit_buff: debuff.frostbite` 与 `element: frost`，为 `magma_imp`/`void_crawler` 写入元素（经生成器重建内容文件）。
- **编译**：`tools/content_pipeline/build_maps.py --character content/character` 校验 Schema、引用（技能/ Buff/ 称号任务/ 神器/ 盟约）、数值上限与成本单调性；输出：
  - 客户端公开 `character`：`rules`（展示所需）、`groups`、`stats`（含 label/format/description/effective_hint）、`skills`（展示与客户端换算所需字段，不含服务端 RNG/内部时序细节之外都公开）、`buffs`（名称/说明/类别/时长/图标/effects 供显示）、`titles`（含条件与说明）、`talents`、`guilds`、`artifacts`。
  - 服务端权威 `character`：全部数值、技能规则（含 impact/cast/cooldown/damage/mana/passive/effects/costs）、Buff 效果/时长、称号条件、天赋前置/加成、行会加成、神器冷却/解锁、PK/点数/魔法规则与所有上限。
  - 新旧 `combat.<map>.skills` 白名单视图保持不变以兼容既有测试与旧地图内容。
- **图标**：新增 `tools/content_pipeline/character_icons.py` 与生成脚本，输出原创确定性 SVG 到 `apps/client/combat/icons/character/`（共 29 个：技能 5、Buff/Debuff 4、天赋分支 3、天赋节点 9、盟约 2、神器 1、主页签/状态图标 5；称号使用面板内文字徽记不加图标），不引入外部素材；测试校验可复现与内容引用闭合。
- **音频**：复用既有 26 条运行时程序化音效（`ui.tap/cancel/ready/use/lock/split/salvage/enhance` 等），不新增外部采样。

## 9. 扩展边界与后续

| 系统 | 本切片状态 | 边界与进入条件 |
| --- | --- | --- |
| 特殊装备（特戒/护身符/盾/斗笠/玉佩/宝石） | 未实现（神器作为首个“规则型装备”验证职责） | 每件必须有独立槽位/触发条件/冷却与可见反馈，不重复基础三属性；不与神器抢同一职责 |
| 宝石/符文/洗练/重铸 | 未实现 | 与强化不同轴（微调构筑而非单件放大）；先完成经济与词缀平衡数据 |
| 玩家自建行会/聊天/排行/领地 | 未实现（现有“盟约”已提供身份+福利+持久化） | `progress_state.guild` 保持稳定 ID；扩展到玩家行会时新增行会实体表与新迁移，不改变面板接口 |
| 战令/赛季/商城/付费外观 | 未实现 | 需产品专项评审；时装系统保持“仅表达、不加战力” |
| 更多职业/技能树/重置 | 未实现 | 技能内容与被动统计已数据驱动，新增职业只需内容 + HUD 图标；暂不引入多资源体系 |
| 多 Buff 叠层/驱散/周期性伤害 | 未实现 | 当前同名刷新、最多列表 16 个；出现真实战斗需求再加叠层/驱散规则 |
| 200/300 格、真机触控/帧时/发热、人工美术评审 | 外部验收 | 参见 [角色面板验收报告](../../../reports/CHARACTER_PANEL.md) 与设备清单 |

## 10. 产品方案、取舍与影响

- **方案**：以既有装备/背包面板为“装备”页签，向上统一为五页签角色面板；新增统一属性引擎与 `stats/breakdown` 透传；补齐魔法资源、主动/被动技能成长与 4 格快捷栏、限时 Buff/Debuff、天赋、称号、幻化、盟约、PK 模式与神器，使每个页签与入口都具备真实可验证的规则与持久化。
- **取舍**：
  - 属性不扩张到力量/敏捷/智力等二次换算主属性，而是直接以 23 个可读战斗属性分组并全部接入真实伤害/受击/冷却/移速/经验结算，避免“面板数字不生效”。
  - 新属性仅由技能被动/天赋/增益/行会提供，不修改既有 17 件装备/词缀与补给包，保证旧存档、旧端到端断言与数值基线不漂移；装备仍以攻击/防御/生命+词缀+强化+套装为主体。
  - 行会以内容驱动盟约实现真实身份/福利/持久化，玩家自建行会延后并预留同一字段；PK 采用轻量纷争模式（不爆装、不扣经验），避免破坏既有安全区与决斗公平性。
  - 复用 `progress_state`/`combat_state` JSONB，不新增 SQL 迁移与表；扩展严格校验并兼容旧档；协议 2 仅加法。
  - 神器只做“改变规则”的 1 件保命示例，不铺开多个特殊槽与属性膨胀。
- **影响**：
  - 快照本人增长字段增加 `stats/breakdown` 等（变化时随稀疏增量发送，单次约数百字节至 1–2 KB）；战斗中 Buff 剩余时间导致本人条目在持续期间每帧变化（短时 5–30 s，估计 +0.2–0.5 KiB/10 Hz 帧）；他人摘要仅新增 `title/guild/pk_mode` 短字段。需在性能验收中记录实测下行与面板帧时/draw calls。
  - HUD 技能弧由 1 个可用槽扩展为 4 个真实快捷槽，仍保持既有 `skill/skill_id/skill_name/self_skill_cd` 兼容字段与布局矩形。
  - 既有角色（旧存档）恢复时自动归一化为初始技能/称号/天赋/和平模式，不丢装备与背包数据。
- **验收指标**：`make character-e2e`（或等价直接调用 `tools/character/check.py`）真实 PostgreSQL 16 + Go + Godot 全流程通过；各页签逐页 960×540 标准/低档截图与既有背包多分辨率矩阵回归；属性明细与服务端快照一致；技能学习/升级/快捷栏配置后实际战斗伤害/冷却/魔法消耗与服务端公式一致；Buff/Debuff 时间与效果生效；天赋/称号/幻化/盟约/PK/神器真实联动；重启恢复；异常路径与畸形协议拒绝；面板性能基线记录。
- **实现与设计差异记录**：成长二级页签的“外观”在界面与内容命名中统一显示为“时装”；面板沿用 936×516 安全区自适应宿主并在其内承载各页签；带 `SelfBuff` 的伤害技能在命中结算后应用自身增益（确保 `flame_wheel` 命中后保留 `buff.ember_afterglow`）；称号任务条件通过全部任务定义映射为中文任务名；瞬时 toast 采用面板顶部居中并在连续截图前清除（仅拒绝对话保留）；完整设计对照、执行命令、指标与截图见 [角色面板验收报告](../../../reports/CHARACTER_PANEL.md)。
