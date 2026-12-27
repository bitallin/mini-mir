# HUD 消耗品栏（六格行旅匣）

**日期：** 2026-12-27 · **状态：** 已实现并通过客户端无头 / 真实渲染 / Go 协议验证；持久化数据库 e2e 与真机未在本机重跑；图标采用负责人确认的「余烬暖金」

## 1. 目标与结果

试玩反馈要求：屏幕下方增加 6 格消耗品栏，只能放消耗品（回城、随机传送及未来的大陆/记忆传送石、药剂等），
不要文字标签，尽量用画面提升视觉与审美体验，点击或悬浮时给出简单介绍。

本次交付：

- 底部中央（聊天条正上方）新增 6 格消耗品栏：**324×56** 的锻铁底板 + 6 枚 44 px 圆角药龛；
  每格只显示**渲染图标 + 右下角数量角标**（空槽为暗金 “+”），无任何名称文案。
- 槽位只能绑定 `kind = consumable` 且带 `use` 规则的定义；装配/解除由服务端权威校验并持久化，
  客户端篡改快照会降级为“仅可装配消耗品”，不可使用。
- 悬停、按下或点击后出现简洁介绍卡（图标 + 名称 + 效果一句话 + 状态：持有数量 / 冷却 / 生命已满 / 安全区 / 未持有等）；
  服务端拒绝时同一张卡会抖动、描红并显示具体原因。
- 点按已装配且可用的槽位立即使用（沿用既有 `use` 请求与幂等链路）；点按空槽、未持有槽或长按 / 右键任意槽位
  打开装配弹窗，只列出行囊里的消耗品（图标、名称、效果、数量），可选中替换或“移除该槽”。
- 原先右下角只会播放取消音的圆形“药剂”占位按钮已移除；拾取条与交谈/前往条顺次上移到消耗品栏上方。
- 图标为原创 Blender 程序化建模 + Cycles 渲染的 256² PNG（7 件），首次应用于消耗品，并让背包、掉落预览、
  目标掉落卡、升级提示等共用 `UI.item_texture` 的界面自动换用高精度渲染图标。

## 2. 布局与交互

| 项目 | 规格 / 行为 |
| --- | --- |
| 位置 | 安全区水平居中、聊天条正上方 7 px；`pickup` 在栏上方 6 px，`interact` 再上方 8 px；`dialogue` 位置不变 |
| 尺寸 | 栏 324×56；6 格 44×44，间距 8，内边距 10 / 6；命中区各向外扩 2 px |
| 角标 | 仅右下角小药丸数字（持有可用数量，含 0 状态），不显示物品名 |
| 可用的视觉 | 家族色内发光 + 呼吸描边（低档画质改为静态） |
| 不可用状态 | 冷却：暗罩 + 弧形冷却环 + 秒数（共享传送冷却按 600 Tick 计）；未持有：去饱和半透明 + ×0；战斗中/安全区/生命已满：压暗并在介绍卡说明 |
| 悬停（桌面） | 槽位抬升 1.8 px + 金色外圈，介绍卡指向该格 |
| 点按（触控/鼠标） | 可用 → 使用并触发扩散光环 + 介绍卡停留 2.4 s；空槽 / 未持有 → 打开装配弹窗；被阻止 → 抖动 + 本地拒绝原因与 `cancel` 音 |
| 长按 460 ms / 右键 | 打开装配弹窗（含“移除该槽”） |
| 装配弹窗 | 仅列出 `kind=consumable` 且有 `use` 的行囊定义（图标 + 名称 + 效果 + 数量），超过 6 行自动分页；点击行发出 `assign_consumable`；`Esc` 或点击外部关闭 |
| 服务端拒绝 | 仅当 `denied` 事件指向已绑定的消耗品堆叠时反馈到栏（避免技能/拾取等无关拒绝干扰）；显示 `UI.denial_text` 原因 1.5 s |
| 模态与状态 | 行囊/地图面板打开、对话卡显示、倒地、离线时隐藏并清空弹窗与按压状态；复活后恢复 |
| 输入转发 | `CombatHud._input` 把触控按下/抬起/拖动/取消、鼠标左键、右键与移动转发给栏；弹窗打开时吞掉外部点击与滚轮缩放外的操作 |

坐标系与测试方式沿用 HUD 现有约定：组件是一个全屏 `Control` 子节点，`layout_rects()["consumables"]` 给出栏矩形，
所有命中与绘制都在 HUD 坐标系内完成，便于 9 组视口×刘海矩阵与自动化点按测试。

## 3. 视觉设计

- **底板**：延续 HUD 锻铁底 + 暗金描边的语言；外层深铁底板圆角 13、内层凹面、顶部拉丝高光、两端菱形铜钉、槽间小菱形铆钉。
- **药龛**：每格双层（外部锻铁边框 + 内部家族色凹井），按消耗品效果分色：
  - 回城（青绿 `#7fe9d6`）、随机传送（紫晶 `#c59bff`）、其他传送（月蓝 `#8fd0ff`）
  - 治疗（余烬红 `#ff8a6a`）、经验/其他（暖金 `#f3cd7c`）
- **图标**：原创 3D 渲染（圆腹红药瓶、六棱金药瓶、象牙回城卷轴、暗紫随机卷轴、符文界石、青蓝药瓶、封印圣球），
  透明底、负责人确认的「余烬暖金」灯光（暖橙主光 + 余烬轮廓光），带柔和辉光；在 256² 原始尺寸与 34 px 实际尺寸均可辨识。
  背板、掉落条、背包网格共用。
- **反馈动效**：可用呼吸描边（约 1.5 s 周期）；点按成功 620 ms 扩散光环；装配变更金色脉冲；拒绝横向抖动 + 泛红；冷却弧带。
- **介绍卡**：214 px 宽、家族色描边、左侧小图标、名称（家族色提亮 + 粗描边）、效果行（骨白）、状态行（绿=可用 / 橙=被阻止 / 灰=未持有），
  底部菱形指针贴住卡片下缘并指向槽位；卡片始终限制在安全区内。
- **低档画质**（`reduced_effects`）：关闭阴影、呼吸与弹跳持续时间不变，保留全部图标、数量、冷却与文字。

## 4. 数据与协议（仅加法）

| 层 | 变更 |
| --- | --- |
| 内容 | 无改动。物品清单/`use` 规则已由既有 `maps.json` 下发，图标按 `item.<slug>` 自动匹配 |
| 服务端状态 | `progress_state` JSONB 新增 `consumable_bar`（6 个定义 ID 或空串，自动去重、同物品移槽）；Schema v9 无迁移 |
| 默认值 | 新角色与旧档缺省为 `["item.health_potion", "item.return_scroll", "item.random_scroll", "", "", ""]`（按档案中实际存在的消耗品顺延） |
| 动作 | 新增 `assign_consumable { slot: "0".."5", item_id: "" | "item.…" }`；严格字段闭包；仅接受 `kind=consumable` 且 `use` 合法的定义；死亡/越界/非消耗品分别回 `dead` / `invalid_slot` / `not_consumable` |
| 事件 | 新增 `consumable_assign { slot, item, reason: assigned|cleared }` |
| 快照 | `combat.players[].growth.consumable_bar`（仅本人完整成长对象，6 项字符串） |
| 客户端 | `WorldConnection._accept_growth` 严格解析（必须 6 项、`item.` 前缀、不重复，否则拒绝整帧快照）；新增 `request_assign_consumable`；`EVENT_KINDS` 增加 `consumable_assign` |
| HUD | 新组件 [combat_consumables.gd](../../apps/client/combat/combat_consumables.gd)；HUD 新增 `assign_consumable_requested` 信号、`notify_consumable_used/denied`；`CombatStage` 转发事件并显示浮字 |
| 使用链路 | 复用既有 `use { item_id: <行囊实例 ID>, request_id }` → 服务端幂等扣除、治疗/传送、拒绝原因与审计，不新增第二条使用通道 |

**为什么用定义 ID 而不是行囊实例 ID**：堆叠会被用完、重新获得会生成新实例；绑定定义 ID 让槽位在补充药剂或卷轴后自动恢复可用，
同时同一物品不会重复占两格（与技能快捷栏一致）。

**扩展方式**：未来新增「大陆传送石 / 记忆传送石」等，只需在 `content/items` 声明 `kind: consumable` 与 `use` 规则
（以及服务端对应效果分支），客户端装配弹窗、图标匹配、冷却/状态判断会自动覆盖；没有专属 PNG 时按效果族使用兜底图标。

## 5. 验证

| 项 | 结果 |
| --- | --- |
| `go vet ./...` + `go test ./... -count=1` | 通过（含新增 `consumable_bar_test.go` 4 项：默认/装配/移槽/清空/非消耗品/越界/死亡；动作严格校验；导出/恢复与旧档默认、损坏存档拒绝；真实 WebSocket 握手→默认栏→装配事件与快照→非消耗品拒绝） |
| `combat_hud_smoke.gd` 9 组视口×刘海矩阵（960×540 / 1170×540 / 1200×540 × 无/左/右刘海） | 全部 PASS；矩阵纳入 `consumables` 矩形与碰撞对；新增 `_check_consumables` 覆盖悬停介绍、点按使用（实例 ID）、传送冷却、生命已满、安全区随机传送、锁定堆叠、服务端拒绝反馈、装配弹窗（仅列消耗品）、行/行悬停、清空、右键、长按、Esc、篡改非消耗品、背板隐藏/恢复等 40+ 断言 |
| 客户端无头冒烟 14 项（phase0 / character_panel / warrior_panel / combat_feel / attack_cycle / camera / map / assets / maps / map_kit / touch_move / mobile_entry / world_connection / realm_entry） | 全部 PASS；`world_connection_smoke.gd` 新增 `consumable_bar` 严格解析与 `consumable_assign` 事件正反例 |
| 真实渲染采集 `apps/client/tests/consumable_belt_capture.gd`（CombatStage + 正式 HUD + `map.embermoon_city`，OpenGL 兼容渲染，960×540） | 6 个状态截图（待机/悬停/装配/冷却/低档/背包）；无脚本错误 |
| 未运行 | 依赖 Docker 的 `make inventory-e2e` / `travel-e2e` / 其它真实 PostgreSQL 端到端（本机无 Docker，未改为本地 PG 变通）；真机触控/帧时/发热；与新栏相关的实机帧绘制调用对比 |

## 6. 证据

- 实机截图（960×540）：[待机](consumables/screenshots/01_belt_idle.png) · [悬停介绍](consumables/screenshots/02_belt_hover_intro.png) ·
  [装配弹窗](consumables/screenshots/03_belt_picker.png) · [传送冷却](consumables/screenshots/04_belt_cooldown.png) ·
  [低档画质](consumables/screenshots/05_belt_low.png) · [背包内新图标](consumables/screenshots/06_bag_rendered_icons.png)
- 图标总览：[余烬暖金七件](consumables/icons_ember.png)
- 资产来源与复现：[production/art/consumables/README.md](../../production/art/consumables/README.md)

## 7. 取舍与后续

- **点按即用**：移动端快捷栏的惯例是点按立即生效，同时在栏上方停留 2.4 s 的介绍卡，兼顾“点了就能看到介绍”；如果负责人希望
  首次点按只看介绍、再次点按才使用，可在 `_activate_slot` 增加一次确认状态，成本很小。
- **无独立药剂冷却**：服务端当前只对传送施加共享冷却（`travel_cd`），药剂没有冷却字段；栏位只展示服务端真实存在的冷却，
  不伪造倒计时。若后续加入药剂冷却，只需快照新增字段并在 `_slot_info` 读取。
- **装配方式**：不含拖拽；触控为“点空槽/长按”，桌面为“点空槽/右键”。拖拽从背包到栏位可作为后续增强。
- **图标选型**：负责人已确认采用「余烬暖金」，其余灯光候选与对比板已按决策清理。
