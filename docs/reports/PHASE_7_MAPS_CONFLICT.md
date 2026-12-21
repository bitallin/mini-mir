# Phase 7 地图扩展与对抗评审与实测

2026-12-21 · 结论：**Phase 7 规划内工程、玩法与本地无设备门禁已完成**。在既有 Go 模块化单体、PostgreSQL 16、协议 2 与 `RealmEntry → OnlineWorld` 正常入口上，新增第二张正式地图 `map.crown_sanctum`、数据驱动双向传送门、半血狂怒/合作经验/单件无归属史诗竞夺的 Crown Lord BOSS、安全区免伤的 1v1 主动决斗，以及 Schema v7 地图检查点与结算审计。`make phase7-e2e` 与 `make phase7-check` 通过；真机、真实网络/WSS、多客户端 BOSS 同屏与双图负载、迁移/备份演练、人工美术/体验评审与产品放行按 [Phase 7 设备与人工验收清单](PHASE_7_DEVICE_CHECKLIST.md) 在外部验收环境采集。

## 交付范围

| 关注面 | 实际交付 | 边界与证据 |
| --- | --- | --- |
| 新地图与内容 | `content/maps/crown_sanctum.json`（72 × 56 m；营地安全区、前哨路、守夜空地、回廊、24 × 24 m BOSS 场地；`slot.sanctum_vigil` 4 只、`slot.sanctum_choir` 3 只、`slot.sanctum_crown_lord` 1 只）；`content/combat/crown_sanctum.json`、`content/growth/crown_sanctum.json`、`content/monsters/crown_lord.json`（2,400 HP、34 伤害、半血狂怒 ×1.25 移速/×1.35 伤害、合作半径 14 m、300 经验、必掉竞夺史诗）、`content/items/crown_moonspine.json`（烬冠月脊，`epic`，+35 攻击）；`production/art/maps/crown_sanctum.json` 由既有 `map_scene.py` 生成 `crown_sanctum.glb`（883,924 B）与 `minimap_crown_sanctum.png`/`map_style_crown_sanctum.json`（6,937/994 B） | `build_maps.py` 的 BOSS 槽规则与传送门/资产/成长一致性校验；Ashroad 保留 14 只遭遇与空置 `slot.boss_altar`；旧内容指纹因新增地图与全局史诗物品变化。为形成可通行绕行路线，扩宽 `walk.vigil_clearing` 至 `[-3.5,6.5] × [-6,4]` 并把两个遭遇槽位移至 `[3.5,1.5]`/`[16,10]`（单图调参，不改变怪物数值） |
| 传送门与迁移 | `shared/schemas/portal.schema.json`、`content/portals/ashroad_sanctum.json`（`[-39,25.5]`，Lv≥2 → Sanctum `[-21.5,-3.5]`）与 `sanctum_ashroad.json`（`[-21.5,-4.8]`，Lv≥1 → Ashroad `[-39,24]`）；`action:"portal"`、目标槽位预占、原子地图/位置/清空战斗/检查点 `map_id`/`transfer` 审计事务、`transfer` 通知与客户端重取票 | 覆盖过远/等级不足/未知门/施法/决斗/拾取/目标满/不可用拒绝；行锁阻塞检查点后 SIGKILL 保持源图与 0 审计，客户端 4,597 ms 恢复；正常传送/重启/回程/再次进入；客户端 `transfer` 关闭与 `ticket_invalid` 竞态重试；Schema v7 落库 |
| BOSS 合作与竞夺 | `monster.schema.json` 可选 `boss` 块；`combat.go` 伤害贡献表、半血单次 `enrage`、狂怒倍率、`growth.rewardBossKill` 给半径内存活贡献者 300 经验并生成无归属单件史诗、`boss_kill` 审计；`pendingAudits` 随下一检查点事务幂等落库 | 单元测试覆盖两人贡献合作经验、死亡/范围外/满级不发、竞夺首占与重复/容量/距离/死亡/归属拒绝、狂怒单次与倍率边界；`phase7probe` 真实内容双人击杀与 PostgreSQL 审计贡献值 1,188/1,320 |
| 主动决斗 PK | `duel.go` 邀请（300 Tick=15 s）/接受/拒绝/取消/过期/认输/死亡结算、断线清理、自动战斗冲突 `denied.reason="duel"`、安全区免伤、攻击/战技自动瞄准对手；协议 `action:"duel"`、`duel` 事件、快照 `combat.players[].duel` 与 `duel` 审计 | 单元测试覆盖邀请/接受/攻击/死亡/认输/拒绝/取消/断线/安全区/自动冲突/倍率；`phase7probe` 在圣所安全区外完成死亡（tick 117）与认输（tick 238）两场决斗并核对 `settlement_audit` 胜败者 |
| 持久化与审计 | Schema v7 `apps/server/migrations/007_maps_audit.sql`：`position_checkpoints.map_id` 回填与 `settlement_audit(realm_id, settlement_id, map_id, instance_slot, kind, subject_id, target_id, winner_id, loser_id, drop_id, item_id, detail JSONB, created_at)` 主键/索引；`postgres.go` 检查点事务写入地图、战斗/掉落、拾取与多条审计，`accounts_postgres.go` 按 `map_id` 读取角色 | 真实 PostgreSQL 16 集成测试 2 项：检查点+transfer/boss_kill/duel 审计同事务、重放幂等、源图围栏；真实 HTTP 账号/角色/票据/WebSocket 传图通知→重取票→目标图欢迎位置与 PG 地图/审计 |
| 客户端与 HUD | 每地图样式/小地图加载与切图重建舞台；传送门演员/门环/光柱/世界牌/小地图标记/“前往 · 目的地 [E]”与拒绝浮字；BOSS 目标卡/血条/狂怒横幅与音效；史诗品质 `#d7a1ff` 色、`weapon_epic.svg`/`seal_epic.svg`、掉落柱与行囊；决斗按钮/G/接受/拒绝/认输/对手标识；跨图任务追踪保留 | `combat_hud_smoke` 在 960/1170/1200×540 与三种刘海安全区断言布局/命中/文案；`world_connection_smoke` 断言 `duel`/`enrage`/`duel` 事件、畸形字段拒绝、portal/duel 请求校验与 transfer/重取票；`phase7_smoke.gd` 7 张 960×540 截图与帧时/绘制/内存采样 |
| 工具、测试与文档 | [phase7_test.go](../../apps/server/phase7_test.go)（9 项）、[phase7_integration_test.go](../../apps/server/phase7_integration_test.go)（2 项）、[test_phase7_content.py](../../tools/content_pipeline/test_phase7_content.py)（2 项）、[phase7probe](../../apps/server/cmd/phase7probe/main.go)、[phase7_smoke.gd](../../apps/client/tests/phase7_smoke.gd)、[tools/phase7/check.py](../../tools/phase7/check.py)、[phase7-check.sh](../../tools/development/phase7-check.sh)、[Makefile](../../Makefile) `phase7probe-build`/`phase7-e2e`/`phase7-check` | 计划、规则设计、ADR-010、协议/架构/内容/UI/性能/质量门禁与设备清单同步；`journey`/`arena` 场景日志、回执、截图与汇总归档到 `docs/reports/phase-7/` |

## 运行方式

```bash
# 单次端到端（一次性 PostgreSQL 16 + 真实 Go + Godot Xvfb + 双人 WS 探针）
make phase7-e2e

# 只跑某个场景
make phase7-e2e PHASE7_ARGS="--scenarios journey"
make phase7-e2e PHASE7_ARGS="--scenarios arena"

# 本地无设备全量门禁（Phase 0–7）
make phase7-check
```

环境：Linux x86-64（128 CPU 报告，软件渲染）、Go 1.27.5、Godot 4.7.2.stable、Python 3.11.15、PostgreSQL 16.16（一次性 Docker 容器）、Xvfb 960×540 / Compatibility / llvmpipe / Audio Dummy。

`make phase7-e2e` 写出 `build/phase7/result.json`、`build/phase7/journey/summary.json`、`build/phase7/arena/summary.json` 及原始日志/回执/截图。归档证据：
[result.json](phase-7/result.json) · [journey 摘要](phase-7/journey/summary.json) · [七张截图](phase-7/journey/shots/) · [arena 摘要](phase-7/arena/summary.json) · [探针日志](phase-7/arena/probe.log) · [本地全量门禁日志](phase-7/phase7-check.log)。

## 本地验证结果

| 验证面 | 结果 | 关键实测 |
| --- | --- | --- |
| Go 单元/竞态/vet | **通过** | `make server-check`：`go test -race ./...` 与 `go vet ./...`；新增 9 项 Phase 7 规则/协议测试通过（hub 多图预占/释放、portal 校验拒绝、检查点原子与失败回滚、BOSS 狂怒/合作/竞夺、决斗全路径、任务跨图回显）；旧 Phase 0–6 测试保持通过 |
| 内容编译与负例 | **通过** | `make content-test` 41 项（39 旧 + 2 Phase 7）：编译 3 张地图（`nightfall_ashroad`/`crown_sanctum`/`phase0_fixture`），内容版本 `226f79d06f7c9459c74bcbd2ae52f2ec5c7e2fceeb4d86ff3e4d17d031804693`；确认 Sanctum BOSS 出生点 `actor.sanctum_crown_lord.0` @ `(18,-10)`、Ashroad 14 只且无 `slot.boss_altar` 生成、双视图传送门白名单、史诗物品/300 经验/100 权重；未知目标图/非安全区门/不安全目标出生点/阻挡重叠/半径越界/成长与战斗怪物不一致均拒绝 |
| PostgreSQL 集成 | **通过** | 真实 PG 16.16：Schema v7 列/版本；transfer/boss_kill/duel 审计同检查点事务、重复保存不重复审计、源图围栏 `errWorldFenced`；真实 HTTP/WS 传送后重新取票 map 路径 → destination welcome @ `[4,0]`、DB 地图/审计 1 行 |
| `journey` 端到端（Godot） | **通过**（59.7 s） | 真实 `RealmEntry` 注册/建角/进入：Lv1 在 Ashroad 传送门被 `level_too_low` 拒绝并显示“等级不足”；完成 `quest.ashroad_vigil` 并自动狩猎至 Lv2（攻击 68、行囊 starter+drop.1、检查点 rev 36）；行锁阻塞检查点后服务 SIGKILL——DB 地图仍 `map.nightfall_ashroad`、transfer 审计 0，客户端重连新实例恢复源图 4,597 ms 且等级保留；正常传送至 `map.crown_sanctum` @ `[-21.5,-3.5]`，HUD 地图名“烬冠圣所”、风格 `scene.crown_sanctum`、小地图、回程门“灰烬古道”、已完成任务跨图保留；移走后检查点落库 DB 地图/检查点 `map.crown_sanctum` 且 transfer 审计≥1；SIGKILL/重启 425 ms 恢复同图/位置修订 47/成长字段/任务；回程 `map.nightfall_ashroad` 恢复 Ashroad 风格与门标签；再次进入 Sanctum 并走到 BOSS 场地，HUD 显示“烬冠领主”最大生命 2,400、追击目标；最终 schema 7、transfer 审计 3 条含两扇门、`position_checkpoints.map_id` 跨两图、最终地图 `map.crown_sanctum`、任务 `completed`；服务 SIGTERM 退出 0 且“world shutdown completed”；客户端日志无 Godot 错误 |
| `journey` 截图与性能 | **通过** | 7 张 Xvfb 960×540 PNG（272,498–422,913 B）：`01_portal_level_gate` 141 calls/103,242 图元/356 objects、`02_portal_ready_level2` 142/103,406/353、`03_interrupted_recovery` 138/101,786/339、`04_sanctum_arrival` 135/66,672/330、`05_sanctum_restored` 129/65,798/320、`06_return_ashroad` 146/103,932/357、`07_sanctum_boss` 139/78,246/355；256 帧采样帧时 P50/P95/P99 **0.043/0.054/0.058 s**（最大 0.073 s），峰值 **156 draw calls / 84,248 图元 / 370 objects**，Godot 静态内存 155,040,472 B/峰值 195,577,414 B；峰值低于标准 160 calls/200k 图元护栏但接近 calls 预算 |
| `arena` 端到端（Go 探针） | **通过**（39.66 s） | 两个真实账号/角色经 `/enter` 票据进入 Sanctum（测试夹具仅以 SQL 注入地图 `map.crown_sanctum`、位置 `[-23,-1]`、10 级与初始武器，避开正常升级耗时，已在回执 `fixture` 明示）；决斗 1：A 邀请/B 接受、快照 `duel` 对手双端可见、A 攻击致死（tick 117）；决斗 2：B 邀请/A 接受/A 认输（tick 238）；两场均发 `duel` 事件；BOSS：双人接近并锁定 `actor.sanctum_crown_lord.0`，`enrage` tick 659、`death` tick 749（击杀者 B），双方存活（HP 72/140，HP 上限 300）；贡献伤害 1,188/1,320；生成 `drop.1` `item.crown_moonspine` `owner=""`；双人同时 `pickup` 竞夺，B 获物、A 得到 `denied.reason="drop_gone"`；回执 bag A=[moss_iron_spear]、B=[crown_moonspine, moss_iron_spear]；PG `settlement_audit`：`boss_kill` 1 行（drop/item/map 匹配、contributors 两人）、`duel` 2 行（`death:A:B`、`forfeit:B:A`）、审计 map 均 `map.crown_sanctum`；两角色地图/等级/行囊/检查点落库且双方 `position_checkpoints` ≥1；服务端 `/metrics`：Tick 1,532 窗口 P50/P95/P99 0.010/0.165/0.226 ms、0 超时，检查点 115 入队/115 完成/0 失败/0 重试（保存 P95 4.525 ms、总耗时 P95 6.012 ms），会话 2；探针对每个客户端 382 帧快照共 309,962/289,443 B；SIGTERM 干净退出 |
| 本地全量门禁 | **通过** | `make phase7-check` 退出码 0（`tools/development/phase7-check.sh`，日志 `build/ci/phase7-check.log`）：`client-check`、41 项内容测试、`server-check`、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`、`realm-check`、`phase6-e2e`、`phase7-e2e` 全部通过；2026-12-21T06:11:09Z→06:21:20Z 约 10 分 11 秒，日志 657 行（187 处 `PASS` 标记/21 条行首 `PASS`）；归档日志见 [phase7-check.log](phase-7/phase7-check.log) |

## 验收与缺口

- 已满足本地可复现门槛：双图数据驱动、等级门与拒绝、迁移原子性/中断恢复/重启恢复/回程、BOSS 狂怒/合作贡献/单件竞夺与审计、决斗死亡/认输与审计、协议严格校验、HUD 布局与 7 张截图、真实 PostgreSQL 落库和干净停机。
- **未验证/后续项**：真机触控与刘海/软键盘（决斗 G/E/触摸组合、传送交互）、帧时/FPS/发热/PSS、真实 WSS/移动网络弱网、多客户端（>2）BOSS 同屏与双图同时负载、BOSS 数值与 5 位首次体验者平衡、人工美术/声画/体验评审、Schema v7 在生产备份/恢复库的迁移窗口/回滚/审计归档策略。竞夺史诗采用“首占即得”，不提供队伍分配或个人保底，需产品按体验数据决定是否调整。
- `arena` 以 10 级夹具验证机制；合作经验发放/死亡与满级跳过在 Go 单元测试验证，`arena` 端到端以伤害贡献审计和拾取/行囊落库为主，未在真实升级路径上观察 Lv7 升级（避免夹具/数值干扰）；`journey` 的真实升级/任务闭环在 Ashroad 已完成验证。上述边界不改变本地门禁结论，但进入 Phase 8 前应由产品按 [Phase 7 设备与人工验收清单](PHASE_7_DEVICE_CHECKLIST.md) 决定放行、整改复评或退回。
