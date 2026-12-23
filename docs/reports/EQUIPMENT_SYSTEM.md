# 角色装备与成长体系 · 首个装备栏切片实现与验收

**日期：** 2026-12-23 · **状态：** 本地工程与端到端验收通过；真机与人工美术/体验评审待外部采集；产品负责人验收待确认
[装备设计](../design/features/equipment/design.md) · [ADR-013](../decisions/README.md) · [UI 规范](../design/UI_UX_DESIGN.md) · [第一大陆评审](FIRST_CONTINENT.md)

> 2026-12-23 后续：背包系统切片已将 24 格行囊升级为 200 格初始容量（可扩容至 300）的正式背包（堆叠/筛选/排序/对比/批量回收/货币/强化/套装），并重写行囊面板；本报告保留装备切片当时的 24 格历史验收记录，最新实现与实测见 [背包系统实现与验收](INVENTORY_SYSTEM.md)。

## 1. 交付摘要

在既有 Go 1.27.5 权威服务端、协议 2、PostgreSQL 16 Schema v8 与 Godot 4.7.2 / Blender 4.5.17 管线上，完成首个装备栏切片：

- **基础装备**：9 类 11 槽（武器、头盔、衣服、项链、手镯×2、戒指×2、腰带、靴子、勋章）+ 24 格行囊；17 件新装备定义（烬皮/余烬/月卫三族）与 15 件原创角色空间外显 GLB（`category=gear`、`origin=character_space`）。
- **词条与极品**：8 条词缀（攻击/防御/生命），按品质 `common=0 / rare=1 / epic=2` 加权不放回掷出；全部词缀数值取满时标记“极品”。
- **属性与减伤**：攻击/防御/生命上限由服务端按等级 + 已穿戴基础属性 + 词缀实时汇总；防御按 `100/(100+防御)` 减伤并保证最低 1 点伤害；面板同步显示减伤百分比。
- **获取路径**：主城军需官一次性补给 10 件（覆盖全部 11 槽、含 1 枚 Lv.2 稀有勋章与 1 件带词条稀有护腕），其余装备并入第一大陆怪物掉落表（权重预算 ≤100）；重复交互不重复发放，`supply_kit_granted` 持久化。
- **服务端权威**：多槽 `equipment` 映射（保留 `equipped` 武器实例兼容旧档/旧客户端）、`equip`/`unequip` 可选 `slot` 严格校验、`level_too_low`/`wrong_slot`/`not_equipped` 拒绝、丢弃/交易保护已穿戴、旧存档从 `equipped` 推导武器槽；持久化复用 `progress_state` JSONB，无新迁移。
- **角色面板与 3D 外显**：`combat_bag.gd` 重写为 900×480 自适应安全区三栏面板（3D SubViewport 角色预览 + 外观预览开关 + 属性面板 / 11 行纸娃娃槽位 / 24 格行囊 + 详情对比卡）；`combat_actor.gd` 支持角色空间装备网格增量挂载；本人与远端玩家世界角色外显随权威装备同步。
- **协议**：仅加法扩展；`world_connection.gd` 严格校验词缀/槽位映射/公开摘要 `gear`/事件 `slot` 与 `items`；`equip_slot_requested`/`unequip_requested` 新信号保留既有测试兼容入口。
- **文档**：新增设计文档、ADR-013 与本报告，更新 GDD、UI 规范、奖励设计、路线图、项目状态与开发日志。

## 2. 主要文件

| 层 | 文件 |
| --- | --- |
| Schema | `shared/schemas/item.schema.json`、`shared/schemas/affix.schema.json`（新）、`shared/schemas/growth.schema.json`、`shared/schemas/asset.schema.json`、`shared/schemas/asset-manifest.schema.json` |
| 内容与工具 | `tools/content_pipeline/equipment_content.py`（新）、`generate_equipment_content.py`（新）、`test_equipment_content.py`（新）、`build_maps.py`、`continent_content.py`、`test_growth_content.py`、`test_phase7_content.py`、`test_phase8_content.py` |
| 内容数据 | `content/affixes/*.json`（8）、`content/items/*.json`（17 新）、`content/assets/gear_*.json`（15）、`production/art/assets/gear_*.json`、`production/art/textures/gear_*.json`、`content/growth/*.json`（17 文件容量 24、主城补给、掉落合并） |
| 资产生成 | `production/generators/gear.py`（新）、`tools/asset_pipeline/catalog.py`、`apps/client/tests/equipment_preview.gd`（新）、`docs/reports/phase-2/assets/equipment-gear.png` |
| 服务端 | `apps/server/growth.go`、`combat.go`、`world_socket.go`、`quest.go`、`equipment_test.go`（新）、`combat_test.go`、`accounts_test.go` |
| 客户端 | `apps/client/networking/world_connection.gd`、`combat/combat_bag.gd`（重写）、`combat/combat_actor.gd`、`combat/combat_stage.gd`、`combat/combat_hud.gd`、`combat/combat_ui.gd`、`tests/assets_smoke.gd` |
| 端到端验收 | `apps/client/tests/equipment_smoke.gd`（新）、`tools/equipment/check.py`（新）、`Makefile`（`equipment-e2e`、`equipment-check`） |

## 3. 验收命令与结果

环境：Linux 3.10.0-1160.95.1.el7.x86_64，128 CPU，Python 3.11.15，Godot 4.7.2.stable.official.ed1daf0bf（Xvfb + gl_compatibility + Mesa llvmpipe 软件光栅），Go 1.27.5，Blender 4.5.17，PostgreSQL 16.16 临时容器。

| 命令 | 结果 |
| --- | --- |
| `BLENDER_BIN=blender .venv/bin/python tools/asset_pipeline/build.py --blender blender --out build/phase2-assets --client apps/client` | PASS：72 件资产（含 15 件 gear GLB、清单与贴图）发布到客户端与内容清单 |
| `build_maps.py ... --affixes content/affixes` | 编译 20 张地图，内容版本 `344dd1440d28d29ed8a7051ed03b5dd2811b5bf4067ce1dd63e6d1dff6e684bc` |
| `.venv/bin/python -m unittest discover -s tools/content_pipeline` | 54 项通过（148.66 s），含 `test_equipment_content.py` |
| `cd apps/server && GOTOOLCHAIN=go1.27.5 go test ./... -count=1` | PASS：`mini-legend/server`（含 `equipment_test.go` 槽位/属性/减伤/词缀/极品/旧存档/非法恢复/补给一次性/配置负例） |
| Godot 无头冒烟 `assets_smoke` / `world_connection_smoke` / `maps_smoke` / `mobile_entry_smoke` / `combat_hud_smoke` | 全部 PASS（含新增 `gear` 资产类别与面板兼容交互；`combat_hud_smoke` 新增面板几何布局断言与装备面板交互用例） |
| `xvfb-run ... .venv/bin/python tools/growth/check.py ... --modes hud` | PASS 14.66 s：`combat_hud_smoke` 在 960×540、1170×540、1200×540 × 无/左/右刘海共 9 组视口下全部通过（含面板各区域不越界/不重叠、11 槽行与 24 格行囊布局、双词缀史诗戒指、空槽二次点击取消、顶部“角色”入口开关与槽位信号） |
| `xvfb-run ... .venv/bin/python tools/equipment/check.py --godot ... --project apps/client --server build/bin/mini-legend-server --content build/server-content/maps.json --output build/equipment` | **PASS 31.9 s**（initial 20.9 s + PostgreSQL 持久化断言 + 重启后 resume 5.2 s + 低档画质 pass；结果 `build/equipment/result.json`） |
| `xvfb-run ... .venv/bin/python tools/growth/check.py ... --modes visual` | PASS 62.55 s（标准峰值 147 draw calls / P95 73.33 ms，低档 102 / 33.33 ms；标准/低档各 4 张截图，确认既有成长流程在新面板下回归通过；首轮全量 visual 曾出现一次路径超时，单独重跑通过） |
| `xvfb-run ... .venv/bin/python tools/first_continent/check.py ... --scenarios smoke` | PASS 125.92 s（真实 UI 注册/补给/传送/自动狩猎/拾取/新面板换装/回城交任务与 PostgreSQL 持久化） |
| `.venv/bin/python -m unittest discover -s tools/asset_pipeline` | 37 项通过（518.17 s，含真实注册表/规格一致性、生成器确定性、预算/失败路径与 LOD 契约；`equipment-gear.png` 预览已由真实 Godot 渲染替换占位图） |

## 4. 端到端实测证据（`build/equipment/result.json`）

### 4.1 初始流程（真实 Go + PostgreSQL 16 + Godot）

- 新角色进入 `map.embermoon_city`：Lv.1、攻击 60、防御 0、生命 120，行囊仅 `starter`，世界角色挂 `asset.moss_iron_spear` 且无装备网格。
- 与军需官布兰交谈：`talk` 事件 `reason=supplied`、`items` 10 件；对话文本「军需补给已备齐：烬皮胸甲、烬皮盔、烬皮靴 等 10 件装备已入行囊，状态已经补满。」；行囊 11 件；稀有护腕 `kit.7` 掷出 1 条词缀（本次实测 `affix.guardian +3 defense`，非极品；极品判定由 Go 单元测试与 HUD 注入用例覆盖）。
- 面板布局：`slot_rows=11`、`slots=24`，面板在 960×540 视口内；初始选中武器，预览角色仅挂初始武器。
- 外观预览：选择烬皮胸甲 → 开启“外观预览” → 预览角色装备签名出现 `asset.gear_ash_vest`（1 个装备网格），权威状态未变。
- 穿戴烬皮胸甲（`equip` 事件 slot=`armor`，延迟 66 ms）：防御 0→4、生命上限 120→132，面板/HUD/世界角色外显同步，浮字「已穿戴 · 烬皮胸甲」，`ui.ready` 音效触发。
- 纸娃娃指定 `ring_1` 空槽 → 选择烬铜指环穿戴（slot=`ring_1`，62 ms）→ 指定 `ring_2` 穿戴第二枚（slot=`ring_2`，69 ms）；双戒指均落库并各 +2 攻击。
- 稀有护腕（`kit.7`，1 条随机词缀）详情显示词缀；穿戴到 `bracelet_1`（72 ms），客户端按“基础 60 + 等级 + 装备基础 + 词缀”独立计算的期望属性与服务端 `attack/defense/max_hp` 完全一致。
- 等级门：稀有勋章 `kit.10`（`level_req=2`）在面板中主按钮禁用为「等级不足 · 需 Lv.2」，点击不发请求；关闭面板后直接发送 `request_equip("kit.10")` 收到 `denied reason=level_too_low` 与浮字「等级不足」；`request_equip("kit.1","ring_1")` 收到 `wrong_slot`；`request_unequip("kit.10")` 收到 `not_equipped`。
- 纸娃娃选择已穿戴胸甲 → 主按钮「卸 下」→ `unequip` 事件 slot=`armor`，防御/生命上限回落，世界角色移除 `asset.gear_ash_vest`，浮字「已卸下 · 烬皮胸甲」。
- 重新穿戴胸甲并补齐全槽（头盔/靴子/腰带/项链/第二护腕）；最终 10 槽已穿戴（勋章留空），属性 **攻击 70 / 防御 17 / 生命上限 152**（基础 60/0/120 + 装备与词缀），与客户端独立汇总一致；世界角色与预览角色各 ≥7 个装备网格。
- 丢弃保护：初始武器与已穿戴戒指点击丢弃均不进入确认、不发请求；未穿戴勋章两步确认后丢弃（`discard` 事件 drop=`kit.10`），行囊 11→10，装备映射与世界外显不变。
- 音频历史：`ready`（穿戴）、`cancel`（卸下/拒绝）、`tap`（选择/确认）。

### 4.2 持久化与重启恢复

- 服务端 SIGTERM 优雅停机（退出码 0，日志含 `world shutdown completed`）。
- 直接查询 PostgreSQL `characters.progress_state`：`equipment` 与预期 10 槽完全一致（`weapon=starter`、`armor=kit.1`、`helmet=kit.2`、`boots=kit.3`、`belt=kit.4`、`necklace=kit.5`、`bracelet_1=kit.7`、`bracelet_2=kit.6`、`ring_1=kit.8`、`ring_2=kit.9`）；`equipped=starter`；`supply_kit_granted=true`；行囊 10 件（`starter` + `kit.1..kit.9`，已丢弃 `kit.10`）；稀有护腕词缀 `affix.guardian +3 defense`（`perfect=false`）与停机前一致；地图 `map.embermoon_city`。
- 重启服务端后新 Godot 进程以同账号登录并进入角色：成长攻击 70/防御 17/生命 152、装备映射与行囊一致；世界角色外显与预览台均恢复 8 个装备网格（含 `asset.gear_ash_vest`/`asset.gear_ash_bracer`/`asset.gear_ash_helm`）；打开面板选择胸甲槽高亮正确；截图 `20_resumed_panel.png`、`21_resumed_world.png`。
- 低档画质（`--quality=low`）同账号恢复通过，产出 `shots-low/20_resumed_panel.png`、`shots-low/21_resumed_world.png`。

### 4.3 性能与内存（Xvfb 960×540，gl_compatibility，Mesa llvmpipe 软件光栅）

| 阶段 | 帧数 | P50 / P95 / P99 (ms) | 峰值 draw calls | 峰值图元 | 峰值 objects | 静态内存峰值 |
| --- | --- | --- | --- | --- | --- | --- |
| 世界（补给/行走） | 123 | 66.67 / 111.82 / 133.01 | 218 | 91,860 | 891 | 167.7 MB |
| 角色面板交互（标准） | 100 | 66.67 / 124.66 / 135.04 | 218 | 91,824 | 868 | 167.7 MB |
| 恢复后流程（标准） | 41 | 16.67 / 135.32 / 136.41 | 634* | 91,520 | 867 | 166.5 MB |
| 恢复后流程（低档） | 44 | 16.67 / 133.33 / 138.91 | 580* | 53,529 | 787 | 166.6 MB |

\* 恢复/低档运行的峰值出现在场景与预览首次创建帧；稳态面板截图 draw calls 为 142（初始）→216（10 槽满装 + 双角色外显）。截图级 draw calls 明细见 `result.json` `draw_calls_by_shot`。软件光栅（llvmpipe）帧时间仅作本地基线，不代表真机 GPU；面板新增 3D SubViewport 与外显网格使峰值 draw calls 高于战斗 HUD 160 的旧预算，记录为后续优化项（可合并装备材质/降低预览渲染频率/仅在可见时更新 SubViewport）。

### 4.4 截图审查（`build/equipment/shots/`，960×540）

| 截图 | 字节 | 审查要点 |
| --- | --- | --- |
| `00_city_start.png` | 173,212 | 主城初始角色与 HUD |
| `01_supply_dialogue.png` | 198,793 | 军需补给对话折行、横幅与浮字，HUD 行囊 11/24 |
| `02_panel_initial.png` | 103,150 | 三栏布局、正面 3/4 预览、属性 60/0/120、11 槽、24 格行囊（含“穿/极/品质印”） |
| `03_preview_armor.png` | 103,068 | 外观预览开启，预览角色叠加胸甲，详情对比“防御 +4 · 生命 +12” |
| `04_equipped_armor_panel.png` | 105,845 | 穿戴后防御 4/生命 132、减伤 3.8%、装备 2/11、主按钮“卸下” |
| `05_empty_slot_target.png` | 102,203 | 空槽位目标提示“从行囊选择一件戒指装备” |
| `06_dual_rings.png` | 107,417 | 双戒指已穿戴、攻击提升、纸娃娃与行囊状态一致 |
| `07_affix_detail.png` | 108,335 | 稀有护腕详情：基础属性、词缀行「护佑 +3 防御」、对比空槽、品质印 |
| `08_affix_equipped.png` | 111,692 | 词缀生效后的属性与槽位状态 |
| `09_level_gate.png` | 113,282 | 勋章 `需 Lv.2` 红字、对比“等级不足”、主按钮禁用“等级不足 · 需 Lv.2” |
| `10_equipped_selected.png` | 111,304 | 纸娃娃选中已穿戴胸甲，主按钮“卸 下” |
| `11_after_unequip.png` | 110,203 | 卸下后属性与槽位回退，装备 10/11 |
| `12_full_loadout_panel.png` | 119,285 | 10 槽满装（攻击 70/防御 17/生命 152），预览角色显示胸甲/盔/靴/腰带/项链/护腕/戒指/勋章外观 |
| `13_world_full_loadout.png` | 198,559 | 关闭面板后的世界角色外显与 HUD 属性 70/17/152、行囊 10/24 |
| `14_discard_confirm.png` | 123,692 | 两步丢弃确认红按钮“确认丢弃？再次点击” |
| `20_resumed_panel.png` | 119,154 | 重启恢复后角色面板完整恢复（10 槽满装、词缀与属性一致） |
| `21_resumed_world.png` | 198,218 | 重启恢复后的世界角色外显 |
| `shots-low/20_resumed_panel.png` | 115,805 | 低档画质面板可读性与 LOD1 外观 |
| `shots-low/21_resumed_world.png` | 166,855 | 低档画质世界外显 |

资产接触表：`docs/reports/phase-2/assets/equipment-gear.png`（1600×1000，烬皮/余烬/月卫三套角色外显 + 武器）。

**视觉迭代记录**：① 初版预览角色背向镜头，调整为正面 3/4 朝向并校正主/轮廓光，胸甲/头盔/护腕/靴子外观可辨；② 预览台/详情卡初版居中文本偏移修正为左边界 + 宽度居中；③ 占位接触表替换为真实三套角色外显渲染（`equipment_preview.gd`）；④ 面板缩放适配 960×540/1170×540/1200×540 与左右刘海安全区（`layout_rects` 统一缩放命中与字号）；⑤ 顶部导航“角色”入口可直接开关面板并在打开时高亮，空槽目标二次点击可取消，详情卡无基础属性文案改为“无额外基础属性”，并新增 `combat_hud_smoke` 面板布局/装备交互用例覆盖上述行为。

## 5. 已知缺口与后续

1. **美术**：15 件装备网格为原创低模参数化生成，胸甲/头盔与 `waywatcher` 基础披风/肩甲存在遮挡与穿模；后续可升级为骨骼挂点/蒙皮或更高精度造型，并做人工美术评审。
2. **性能**：面板 3D SubViewport 与多件装备材质使软件光栅峰值 draw calls 218（满装截图 216）；后续可合并装备材质图集、预览仅在可见时更新、限制同时显示网格 LOD，并采集真机帧时/发热/内存。
3. **体验**：面板暂无排序/筛选/锁定/属性来源明细；对比卡目前按目标槽当前装备对比基础+词缀净值；预览台静态待机可进一步加缓慢转台或拖拽旋转；触控在真实手机上的字号/命中需设备验收。
4. **系统深度**：强化、套装、天赋、时装、称号、特殊装备、宝石、交易/拍卖未实现，边界与进入条件见设计文档第 5/8 节；首个切片数值（17 件物品/8 词缀/掉落权重）为首轮手调，待首次体验者与长期留存数据调整。
5. **测试**：`tools/asset_pipeline` 37 项测试全部通过（518.17 s），新增 gear 类别同时经资产构建、`assets_smoke` 与实际渲染验证；完整 `make phase2-asset-test` 可在收口时重跑。首次 `growth-check` 全量 visual 出现一次路径超时，单独重跑通过，需关注低帧率软件渲染下既有路径测试稳定性。
6. **产品验收**：11 槽/24 格规模、一次性补给引导、等级门示例与面板信息密度需产品负责人确认后进入下一装备系统（建议先做套装或强化经济，再扩展特殊装备）。
