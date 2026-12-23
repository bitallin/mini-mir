# 背包系统实现与验收

**日期：** 2026-12-23 · **状态：** 规划内工程与端到端验收通过；真机、真实网络与人工美术/体验评审待外部采集；产品负责人验收待确认
[背包设计](../design/features/inventory/design.md) · [ADR-014](../decisions/README.md) · [UI 规范](../design/UI_UX_DESIGN.md) · [装备与成长体系](EQUIPMENT_SYSTEM.md)

## 1. 交付摘要

在既有 Go 1.27.5 权威服务端、协议 2、PostgreSQL 16 Schema v8 与 Godot 4.7.2 管线上，把装备切片的 24 格行囊升级为完整可运行的背包系统：

- **容量与整理**：初始 200 格，5 档金币扩容（步长 20，成本 `[40,100,220,460,900]`，上限 300）；可堆叠物品（余烬尘/月银碎片/药剂/札记）优先合并且锁定堆叠不合并；拆分生成 `bag.N` 新实例；一键整理合并未锁定堆叠并规范排序；满包 `bag_full` 拒绝且保留地面掉落。
- **分类筛选与排序**：全部/装备/材料/消耗/特殊五类；品质（全部/普通/稀有/史诗）、部位（全部+9 类循环）、等级（全部/≤5/6–14/≥15）筛选；品质/等级/部位/获得/名称五种排序；筛选变化回第一页并清除被隐藏的选中项。
- **物品展示**：9×4=36 格分页图标网格（42 px 格、3 px 间距），品质边框/印、数量 `×N`、强化 `+N`、锁定、新获得、可提升 `↑` 角标；默认仅图标，选中后显示详情与并排对比；新物品查看即清标记并持久化。
- **装备对比**：同部位已穿戴或纸娃娃指定目标槽并排对比，基础与强化后属性、词条、套装件数与激活/失效投影、等级与槽位条件、逐项差值、快捷穿戴/卸下与成对槽位选择。
- **装备回收**：单件与批量回收；按品质/等阶快捷勾选（可切换/清空）、实时收益预览（金币、月华、余烬尘、月银碎片）、保护统计；锁定/已穿戴/初始/极品保护，批量自动排除极品，单件极品显式二次确认；两步 3 s 确认；服务端校验全部选中项并模拟材料容量后原子结算。
- **货币系统**：`gold` 金币与 `moon_essence` 月华，独立于行囊格；随成长快照与 PostgreSQL `progress_state` 持久化；回收/扩容/强化均走服务端。
- **物品操作**：使用（药剂回血 60 或 40% 生命上限；守夜札记 +120 经验；满血/满级/锁定拒绝）、穿戴/卸下、锁定/解锁、拆分、丢弃（整堆两步确认；协议保留可选部分数量）、强化（按等阶上限 5–15，成本为金币+材料，只放大非零基础属性 `max(min_gain, round(base*8%))`）、回收、扩容、一键整理、查看。
- **系统联动**：军需补给 → 穿 4 件烬皮套装（防御+3 生命+20）→ 回收得金币/月华/材料 → 扩容 220 → 强化胸甲 +1 → 使用札记升级 Lv.2 → 野外受伤后用药剂回血（堆叠 3→2）→ 拆分/整理/丢弃 → 回城 → SIGTERM 持久化与重启恢复完整闭环；世界角色外显、HUD、3D 预览与货币同步。
- **工程**：服务端权威、配置驱动（`content/items`、`content/growth`、`item/growth` Schema）、定义/实例分离；`use/split/salvage/expand/enhance` 以 `request_id` 幂等并在 `inventory_ops` 保留 32 条同载荷重放（`reason:"duplicate"`）/异载荷冲突；客户端 `WorldConnection` 另拒绝 pending/inflight 同签名动作；协议 2 仅加法扩展；复用 `progress_state` JSONB 无迁移；修复 `copyOwnedItems` 导出丢失堆叠/锁定/新标记/强化字段；Godot 重写 936×516 安全区自适应三栏面板、50 个原创 SVG 图标与 5 条新 UI 音效。

## 2. 主要文件

| 层 | 文件 |
| --- | --- |
| Schema 与内容 | `shared/schemas/item.schema.json`、`shared/schemas/growth.schema.json`、`content/items/{ember_dust,moon_shard,health_potion,greater_potion,night_tome}.json`、`content/items/*.json`（40 件装备，其中 17 件带 `set_id`）、`content/growth/*.json`（货币/扩容/回收/强化/套装/补给） |
| 内容工具 | `tools/content_pipeline/inventory_content.py`、`generate_inventory_content.py`、`build_maps.py`、`test_inventory_content.py`、`test_growth_content.py`、`test_phase7_content.py`、`test_phase8_content.py` |
| 图标与音频 | `apps/client/combat/icons/items/*.svg`（50 个原创矢量图标）、`production/art/audio/audio.json`、`build_sound.py`、`sync_runtime.py`、`apps/client/assets/combat/audio/`（26 条运行时音频）、`apps/client/generated/combat_audio.json` |
| 服务端 | `apps/server/growth.go`、`apps/server/inventory.go`、`apps/server/combat.go`、`apps/server/world_socket.go`、`apps/server/inventory_test.go`、`equipment_test.go`、`combat_test.go`、`accounts_test.go` |
| 客户端 | `apps/client/combat/combat_bag.gd`（重写）、`combat_hud.gd`、`combat_stage.gd`、`combat_ui.gd`、`combat_audio.gd`、`networking/world_connection.gd` |
| 验收工具 | `apps/client/tests/inventory_smoke.gd`（新）、`inventory_visual.gd`（新）、`combat_hud_smoke.gd`、`equipment_smoke.gd`、`combat_smoke.gd`、`continent_smoke.gd`、`tools/inventory/check.py`（新）、`tools/inventory/visual.py`（新）、`tools/growth/check.py`、`tools/equipment/check.py`、`Makefile`（`inventory-e2e`/`inventory-visual`/`inventory-check`） |

## 3. 验收环境与命令

环境：Linux `3.10.0-1160.95.1.el7.x86_64`（128 逻辑 CPU，AMD EPYC 7542），Python 3.11.15，Godot 4.7.2.stable.official.ed1daf0bf（Xvfb + `gl_compatibility` + Mesa llvmpipe LLVM 12.0.0 软件光栅，OpenGL 4.5 Compatibility），Go 1.27.5，PostgreSQL 16.16（`postgres:16` 临时容器）。美术图标与 UI 音效均为仓库内确定性生成，本切片未调用 Blender。

| 命令 | 结果 |
| --- | --- |
| `.venv/bin/python -m unittest discover -s tools/content_pipeline` | **PASS**：58 项（151.914 s），含 `test_inventory_content.py` 4 项；`test_growth_content.py` 3 项 |
| `.venv/bin/python -m unittest discover -s production/art/audio -p 'test_*.py'` | **PASS**：7 项（3.052 s） |
| `cd apps/server && GOTOOLCHAIN=go1.27.5 go vet ./... && go test -race ./... -count=1` | **PASS**：6.128 s，含 `inventory_test.go`（含 `TestInventoryExportPreservesStackFlagsAndDistinctSetPieces`） |
| `test_inventory_content.py`（4 项 0.019 s）+ `test_growth_content.py`（3 项 15.459 s）+ `go test ./... -run 'TestInventory' -count=1` | **PASS** |
| Godot 无头 `phase0_smoke` / `assets_smoke` / `maps_smoke` / `touch_move_smoke` / `mobile_entry_smoke` / `world_connection_smoke` / `realm_entry_smoke` | **全部 PASS**（无 ERROR/SCRIPT ERROR/Parse Error） |
| `xvfb-run -a -s '-screen 0 1280x720x24' .venv/bin/python tools/growth/check.py --godot ... --project apps/client --server build/bin/mini-legend-server --content build/server-content/maps.json --output build/reports/growth-check` | **PASS 全五模式**：`hud` 27.63 s（9 组视口/刘海 + 合成背包用例）、`solo` 24.42 s、`duo` 9.39 s、`retry` 20.63 s、`visual` 57.02 s；标准峰值 260 draw calls / 154,642 图元 / P50 48.61 ms / P95 71.74 ms，低档 212 / 73,246 / 23.33 ms / 31.02 ms（预算 280/225 与 200k/120k）；两档各 4 张截图 |
| `xvfb-run -a -s '-screen 0 1280x720x24' .venv/bin/python tools/equipment/check.py ... --output build/reports/equipment-check` | **PASS 32.08 s**：初始 20.7 s、面板 P95 109.86 ms、峰值 369 draw calls；SIGTERM 后 PostgreSQL 持久化、重启恢复 5.1 s、低档 pass |
| `xvfb-run -a -s '-screen 0 1280x800x24' .venv/bin/python tools/inventory/check.py ... --output build/reports/inventory-check` | **PASS 116.92 s**：初始 56.4 s（P50/P95 49.82/81.28 ms，峰值 615 draw calls）、PostgreSQL 持久化断言、重启恢复 6.1 s、低档 pass、**retry 断线重连边界 PASS**、**fullbag 满包边界 PASS**；标准 21 张 + 低档 2 张 + 满包 3 张截图 |
| `xvfb-run -a -s '-screen 0 2400x1080x24' .venv/bin/python tools/inventory/visual.py ... --output build/reports/inventory-visual` | **PASS**：960×540 140,113 B / 1170×540 141,996 B / 1280×720 236,274 B / 1920×1080 366,938 B / 2400×1080 374,427 B（PNG 尺寸与体积断言通过） |
| `xvfb-run -a -s '-screen 0 1280x800x24' .venv/bin/python tools/first_continent/check.py ... --scenarios smoke` | **PASS 137.78 s**（真实 UI 补给/传送/自动狩猎/拾取/新面板换装/回城交任务与 PostgreSQL 持久化） |

## 4. 背包系统端到端实测（真实 Go + PostgreSQL 16 + Godot）

### 4.1 初始流程与物品操作

- 新角色注册/登录进入 `map.embermoon_city`，与军需官交谈领取 17 件补给（15 个行囊条目：10 件装备 + 初始武器 `starter` + 生命药剂×3 + 强效药剂×1 + 余烬尘×2 合并 + 守夜札记），补给事件 `reason=supplied`、`items` 17 个定义 ID；稀有护腕 `kit.7` 掷 1 条随机词缀。
- 打开行囊面板：初始容量 200、15 条目、11 槽纸娃娃、36 格网格分页、默认选中初始武器；分类/品质/部位/等级筛选与品质/等级/部位/获得/名称排序逐步验证；筛选隐藏选中项时详情清空并回到无选中态；详情与已穿戴对比、词缀行、套装投影（烬皮 0/7→1/7 等）验证通过。
- 穿戴烬皮胸甲/盔/靴/腰带 4 件套：服务端确认后防御/生命上限增加并激活 4 件套 `防御+3 生命+20`，卸下腰带套装即时失效、重穿恢复；世界角色外显与 3D 预览同步。
- 锁定/保护：锁定 `kit.7` 后单件回收与批量均被拒绝（`locked` 事件），解锁后可操作；已穿戴/初始装备与批量保护统计一致。
- 回收：批量回收前展示保护统计与实时收益预览（件数/金币/月华/余烬尘/月银碎片）；稀有装备走 `quality:rare` 批量选择与两步确认，合计金币 +60、月华 +2、余烬尘 ×7、月银碎片 ×2；极品保护分支（批量自动排除、单件 `include_perfect` 二次确认）由合成 HUD 用例与 Go 单测覆盖，此前一次 e2e 随机 roll 出极品也实跑通过。第二批次回收 4 件普通装备得金币 +48、余烬尘 ×4。总金币 108、月华 2。
- 扩容：消耗 40 金币将容量 200→220（事件 `capacity=220`、`gold=40`），面板容量与 PostgreSQL 一致。
- 强化：选中胸甲 `kit.1` 连点两次只产生 1 个 `enhance` 事件与 1 次扣费（金币 −60、余烬尘 −2），`enhance` 0→1，装备属性/生命上限/对比与面板角标同步；材料或金币不足、满级与不可强化有明确拒绝原因。
- 使用：使用守夜札记获得 120 经验升至 Lv.2，条目移除；在满血状态点击生命药剂，服务端返回 `denied.reason=full_hp` 不扣药。
- 拆分/整理/丢弃：拆分余烬尘验证内联 −/+/确认/取消与步进边界；一键整理合并未锁定堆叠并规范排序；拆出的 5 堆两次确认后丢弃（`discard` 事件 `count=5`），最终行囊 9 条目（生命药剂×2、强效×1、余烬尘×6、月银碎片×2 等）。
- 野外联动：经余烬月城传送门进入余烬边关，被真实怪物击伤（本轮 181/193）后撤退并打开面板使用生命药剂：`use` 事件 `amount=12`、生命回复至 193、堆叠 3→2；返回主城后状态一致。音效证据 `tap/cancel/ready/use/lock/split/salvage/enhance` 全部命中历史。
- 音频与反馈：面板事件播放新增 `ui.use/lock/split/salvage/enhance` 与既有 `tap/cancel/ready`；重复重放事件带 `reason="duplicate"` 不重复浮字/音效；toast、浮字、强化/回收/拆分/丢弃/扩容/整理/切换地图反馈均实测。

### 4.2 持久化、重启恢复与低档画质

- 服务端 SIGTERM 优雅停机（退出码 0，日志 `world shutdown completed`）。
- 直接断言 PostgreSQL `characters.progress_state`：`currencies={gold:8,moon_essence:2}`、`bag_capacity=220`、`equipment={weapon:starter,armor:kit.1,helmet:kit.2,boots:kit.3,belt:kit.4}`、`supply_kit_granted=true`；行囊 9 条目且堆叠 `health_potion=2/greater_potion=1/ember_dust=6/moon_shard=2`；胸甲 `enhance=1`；无锁定、无已回收/已使用条目；`inventory_ops` 8 条，覆盖 `use/split/salvage/expand/enhance`，请求键唯一、载荷非空；`bag_next` 与实例引用合法。
- 重启服务端后新 Godot 进程同账号进入：面板恢复 220 容量、货币 8/2、Lv.2、4 件套、胸甲 +1、9 条目与堆叠、对比与详情完整；世界角色外显恢复 4 件装备网格。
- 低档画质（`--quality=low`）恢复流程与截图通过，保留全部信息与角标。

### 4.3 性能与内存（Xvfb 960×540，gl_compatibility，Mesa llvmpipe 软件光栅）

| 阶段 | 帧数 | P50 / P95 / P99 (ms) | 峰值 draw calls | 峰值图元 | 峰值 objects | 静态内存峰值 |
| --- | --- | --- | --- | --- | --- | --- |
| 初始全流程（世界+面板+野外） | 966 | 49.82 / 81.28 / 118.01（均 53.83，最大 142.74） | 615 | 161,058 | 919 | 209,789,418 B（约 200 MiB） |
| 面板交互截图（`draw_calls_by_shot`） | — | — | 227–339（峰值 `07_locked_protection` 339） | 100,264–161,058（面板卡最大 106,572；野外 `16_wilds_potion` 161,058） | 609–799 | — |
| 重启恢复流程（标准） | 52 | 16.67 / 135.82 / 142.83 | 1,050* | 106,780 | 1,211 | 169,451,424 B |
| 重启恢复流程（低档） | 60 | 20.83 / 133.33 / 138.79 | 991* | 68,741 | 1,152 | 169,421,602 B |

\* 恢复/低档运行的峰值出现在面板与 3D SubViewport 预览首次创建帧；稳态面板截图为 227–339 draw calls。`growth visual` 两档独立预算为 280/225 draw calls 与 200k/120k 图元（本轮 260/212 与 154,642/73,246）。所有数据为本地软件光栅基线，非真机/真实 GPU 指标。

### 4.4 截图与视觉复核

- 端到端标准 21 张：`build/reports/inventory-check/shots/`（`00_city_start` … `18_final_panel`、`20_resumed_panel`、`21_resumed_world`）；低档 2 张：`build/reports/inventory-check/shots-low/`；多分辨率 5 张：`build/reports/inventory-visual/shots/inventory_{960x540,1170x540,1280x720,1920x1080,2400x1080}.png`；汇总回执 `build/reports/inventory-check/result.json`、`summary.json`、`build/reports/inventory-visual/result.json`。
- 复核要点：三栏在 960×540 至 2400×1080 均按安全区缩放居中，无重叠/裁切/溢出；批量回收卡与拆分卡不遮挡网格/详情；详情回收收益按 ` · ` 分段换行（如“回收可得：金币 +35 · 月华 +1 / 余烬尘 ×4 · 月银碎片 ×1”）；筛选切换到材料后不再保留被隐藏物品的详情与操作栏；纸娃娃选中、锁定/解锁、强化 +1、套装 4/7、野外受伤用药、断线恢复与低档画面均可读；选中/角标/品质/禁用状态不依赖单一颜色。
- 视觉修复记录：① 首次打开预览 SubViewport 容器尺寸为 0 → 调整 `open_panel` 先创建/布局预览；② 批量/拆分模式普通操作底板与详情图标重叠 → 模式内隐藏常规操作底板与详情图标；③ 材料详情首行改为“强化与制作材料”；④ 批量收益文本截断 → 按宽度适配并分段换行；⑤ 筛选隐藏选中项残留详情 → 过滤后校验可见性并清空隐藏选中；⑥ `inventory_visual.gd` 逻辑尺寸改为 `root.get_visible_rect().size` 并解包 `assets.json` 后预览角色与字体正常；⑦ 多分辨率截图发现回收行拆断“余烬尘/×4” → 按 ` · ` 分隔符打包不拆片段。

### 4.5 边界场景：断线重连与满包（均真实 Go + PostgreSQL 16 + Godot）

- **retry 断线重连（`client-retry` + `ActionCutProxy`）**：新账号经代理注册/登录/补给后，选中守夜札记点击使用；代理转发 `action:"use"`（带 `request_id`）后扣留服务端确认 450 ms 并切断连接（forward→cut 451 ms，恢复间隔 352 ms）。服务端已提交使用（札记消耗、经验 +120 升至 Lv.2、`inventory_ops` 记录）；客户端 `WorldConnection` 保留 inflight 请求与 `request_id`，断线期间 `_inflight_ops` 未丢，重连后连接代次 1→2，自动以上行新序号重发同 `request_id` → 服务端重放 `use` 事件并标记 `reason:"duplicate"`，客户端只收到 1 条确认、札记仅移除 1 次、行囊 14 条、Lv.2/XP 60，未重复加经验或扣物；`combat_stage` 对 `duplicate` 不重复浮字/音效。回执：`summary.retry`，客户端日志 `client-retry.*`。
- **fullbag 满包（`client-fullbag` + 数据驱动测试内容夹具）**：使用同一 Go 服务端/Godot 客户端与独立测试内容副本（仅将余烬月城/边关 `bag_capacity` 设为 16、`bag_expand` 设为不可扩容、边关怪物掉落 100% 烬铜指环且生命/伤害调为 1，便于确定性触发边界；正式内容仍为 200→300 不变）。补给后 15/16，进入余烬边关击杀首怪拾取 `drop.1`（`cryptbone_blade`）达到 **16/16 满包**；击杀第二怪产生 `drop.2`，在 UI 点击拾取 → 服务端返回 `denied.reason=bag_full`，背包 16 条与地面掉落均未变化；打开行囊（容量 16）对余烬尘执行拆分 → 再次返回 `bag_full` 且状态不变；对强效烬月药剂执行两步丢弃释放 1 格（15/16），关闭面板重试拾取 `drop.2` 成功回到 16/16。截图 `30_fullbag_full.png`、`31_fullbag_split_denied.png`、`32_fullbag_recovered.png`；回执 `summary.fullbag`。

## 5. 验收对照

| 需求 | 状态 | 证据 |
| --- | --- | --- |
| 1 背包容量（200 初始、扩容、堆叠、拆分、一键整理、满包） | 完成 | 初始 15 条目/200 格；扩容 220；堆叠合并/锁定独立/拆分/整理/丢弃；`fullbag` e2e 实测 16/16 满包拾取与拆分拒绝 `bag_full`、清理后恢复；Go 测试覆盖满包合并/回滚 |
| 2 分类筛选（五类、品质/部位/等级、排序） | 完成 | `inventory_smoke` 筛选/排序逐项断言 + `combat_hud_smoke` 合成用例；筛选清隐藏选中已修复 |
| 3 物品展示（网格、品质、数量、强化、锁定、新获得、可提升、默认图标、详情） | 完成 | `03_bag_initial`、`04_filter_material`、`06_set_bonus`、`10_enhanced`、`13_sorted_merged` 21 张截图与合成 40 件多页用例 |
| 4 装备对比（并排、差值、词条、套装、条件、快捷换装、多槽位） | 完成 | `05_compare_affix`、`06_set_bonus`、装备/第一大陆回归保持多槽指定与对比 |
| 5 装备回收（单件/批量/品质/等阶/收益预览/保护/防误操作） | 完成 | 稀有与普通两批实测（预览、两步、自动退出）、锁定拒绝、保护统计截图 `07/08`；极品批量排除与单件 `include_perfect` 二次确认由合成 HUD 用例与 Go 单测覆盖（此前一次 e2e 随机 roll 出极品也实跑通过） |
| 6 货币系统（展示、独立、不占格） | 完成 | `currencies` 快照/持久化/回执金币 8 月华 2；HUD 与面板货币条截图 |
| 7 物品操作（使用/穿戴/卸下/锁定/拆分/丢弃等） | 完成 | 使用药剂/札记、穿戴/卸下、锁定/解锁、拆分、两步丢弃、强化、扩容、整理、查看清除 new；`use` 满血拒绝 |
| 8 系统联动与持久化闭环 | 完成 | 补给→穿戴/套装→回收→扩容→强化→升级→野外受伤→药剂→回城→SIGTERM→PostgreSQL 断言→重启/低档恢复全链路通过；另含断线重连在途 `use` 幂等重放与满包拾取/拆分拒绝恢复 |

## 6. 已知缺口与下一步

1. **边界 e2e 已补全**：已新增真实客户端 + TCP 代理断线重连（`use` 在途切断，同 `request_id` 重放仅结算一次）与真实满包流程（数据驱动 16 格夹具：满包拾取 `bag_full`、满包拆分 `bag_full`、丢弃清理后拾取恢复）。尚未做 200/300 格满载压力、提交体积与真实弱网代理矩阵；满包夹具通过调整内容 `bag_capacity` 实现，正式内容仍为 200→300。
2. **内容与系统范围**：交易/拍卖/邮件、账号仓库、自动拾取/自动回收规则、商店买卖、耐久、宝石/符文/洗练、付费背包未做；实例 ID、`locked`、`kind`、`category` 与幂等 `request_id` 已预留复用边界。回收/强化/掉落经济数值为首轮配置，需产品负责人确认节奏。
3. **界面与性能**：分页而非虚拟滚动，超大行囊无独立压缩策略；面板 3D SubViewport 预览使软件光栅 draw calls 高于旧 HUD（独立预算已调整为 280/225），真机 GPU、内存、触控命中、发热与低端机按成本优化需实测；预览台静态待机可加拖拽旋转。`combat_hud_smoke` 800×360 既有非背包 HUD 用例仍不通过（既有遗留，不在本切片范围）。
4. **调研来源**：当前环境 WebSearch 无返回、WebFetch 被网络策略阻断，设计调研基于品类结构归纳与仓库既有设计（已在设计文档注明），未在线抓取原文，不复制外部素材/代码。
5. **外部验收**：真机触控/帧时/发热、真实 WSS/移动网络、人工美术与声画评审、5 位首次体验者与产品负责人验收均待外部采集；本报告仅证明本地可复现工程与端到端行为。

## 7. 证据路径

- 端到端：`build/reports/inventory-check/result.json`、`summary.json`、`client-initial.json/.log`、`client-resume.json/.log`、`client-low.json/.log`、`client-retry.json/.log`、`client-fullbag.json/.log`、`server.log`、`server-fullbag.log`、`shots/`（21）、`shots-low/`（2）、`fullbag/shots/`（3）；归档副本 `docs/reports/inventory/result.json`、`summary.json`、`screenshots/`（21）、`screenshots-low/`（2）、`fullbag/`（3）。
- 多分辨率：`build/reports/inventory-visual/result.json`、`shots/inventory_*.png`（5）；归档副本 `docs/reports/inventory/visual-result.json`、`visual/`（5）。
- 回归：`build/reports/growth-check/result.json`（hud/solo/duo/retry/visual）、`build/reports/equipment-check/result.json`、`build/reports/growth-check/visual-{standard,low}/shots/`、`build/reports/first-continent-smoke/result.json`。
- 设计与决策：`docs/design/features/inventory/design.md`、`docs/decisions/README.md`（ADR-014）、`docs/architecture/NETWORK_ARCHITECTURE.md`。
