# Mini Legend

Mini Legend 的产品定位是**暗黑魔幻风格的传奇类 MMORPG 手游**，面向 Android 和 iOS，采用横屏、固定斜俯视的 3D 视角。玩家在同服世界里打怪爆装、换装变强，与其他玩家协作或争夺高价值目标。

Phase 0 已验收，Phase 1 已验证双人联机移动和重连。Phase 2 工程交付已完成（[阶段评审](docs/reports/PHASE_2_REVIEW.md)）：已有[「夜幕」暗黑魔幻样板](docs/reports/PHASE_2_NIGHTFALL.md)、[2.2 正式资产链](docs/reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md)、[2.3 角色/三档武器/怪物样板](docs/reports/PHASE_2_3_ASSET_REVIEW.md)与 [2.4 灰烬古道营地与野外地图样板](docs/reports/PHASE_2_4_MAP_REVIEW.md)；真机/iOS 与人工美术/声画/地图签收见[设备与人工验收清单](docs/reports/PHASE_2_DEVICE_CHECKLIST.md)。预览和各试炼统一使用夜幕场景与色板。另有[单人试战](docs/reports/PHASE_2_TRIAL.md)，支持走位、攻击、躲避、击杀拾取、换装和再战。[野外试炼](docs/reports/PHASE_2_FIELD.md)在此基础上加入两波猎犬、地火群攻、升级和再战换装。[双人试炼](docs/reports/PHASE_2_DUO.md)用两个独立客户端验证合击、仇恨和专属掉落。上述入口只保留局内进度。[双人存档版](docs/reports/PHASE_2_CAREER.md)另有独立入口，可保留两人的等级、经验、行囊、穿戴选择和未拾取掉落。[三职业试验](docs/reports/PHASE_2_CLASSES.md)使用独立存档，可选战士、法师或道士。精英结算后可挑战[烬冠领主](docs/reports/PHASE_2_BOSS.md)，体验两阶段双人首领战。清剿猎犬获得金币，接战前或结算后可打开行囊[强化装备、回收备用武器](docs/reports/PHASE_2_FORGE.md)。在[防具与饰品页](docs/reports/PHASE_2_RELICS.md)还可以穿戴头盔、护甲、项链和戒指。三职业试炼的新武器可获得 1 至 3 条[随机词条](docs/reports/PHASE_2_AFFIXES.md)，穿上两件或四件防具与饰品可激活「暮鸦契约」。

**Phase 3 战斗切片规划内范围于 2026-12-19 完成**：正式联机入口（`make server-run` 默认 `map.nightfall_ashroad`）已接入灰烬古道地图、守夜人/怪物正式资产、权威普攻与手动锁定目标（点选怪物/Tab/点目标卡解除）、地面扇形预警与闪避、受击/倒地/营地复活、战斗 HUD（摇杆/普攻/目标蓄力条/锁定环/小地图/倒地遮罩）、四总线音频与断门遮挡渐隐、近战模型避让，以及 PostgreSQL 跨进程检查点保存玩家战斗与地图怪物状态；支持双人共享怪物与断线/进程重启续接。详见 [Phase 3 计划](docs/production/PHASE_3_PLAN.md) 与 [战斗切片评审与实测](docs/reports/PHASE_3_COMBAT.md)（2026-12-19 本地 `make phase3-check` 与 `POSTGRES_IMAGE=postgres:16 make persistence-check` 通过；真机与人工体验按设备清单在外部验收环境采集）。

**Phase 4 成长切片规划内范围于 2026-12-20 完成**：正式联机世界已接入 1–10 级与逐级经验、击杀经验/升级、普通/稀有两档武器与单槽换装、首次引导稀有掉落与限时归属、光柱/品质印/拾取/升级声画反馈、6 格行囊与两步丢弃确认、原子拾取与确认丢失幂等重试，以及 PostgreSQL Schema v3 跨进程保存成长进度与地面掉落；支持双人掉落争夺与断线重试。详见 [Phase 4 计划](docs/production/PHASE_4_PLAN.md) 与 [成长切片评审与实测](docs/reports/PHASE_4_GROWTH.md)（本地 `make growth-check` 与 `make phase4-check` 通过；真机与首次体验者按设备清单在外部验收环境采集）。

**Phase 5 同服在线首个切片规划内范围于 2026-12-20 完成**：新增账号注册/登录/会话撤销、账号归属角色（每区服唯一角色名、每账号 4 角色）、30 s 世界票据与断线/进程重启自动续接、单进程多地图槽位（3 槽位 × 24 人/图）、协议 2 角色名与稀疏战斗增量快照、PostgreSQL Schema v4 账号/角色/槽位存档，以及暗黑魔幻账号/角色入口。`make realm-check` 以一次性 PostgreSQL 16、真实 Go 进程与 Godot 客户端验证 API（含维护拒绝）、双人注册进入/互见/移动/SIGKILL 重启自动恢复/客户端重启重登、64 会话容量与 960×540 两档入口截图；`make phase5-check` 汇总全部本地回归。详见 [Phase 5 计划](docs/production/PHASE_5_PLAN.md) 与 [同服在线评审与实测](docs/reports/PHASE_5_ONLINE.md)（真机、真实网络与人工评审按 [设备清单](docs/reports/PHASE_5_DEVICE_CHECKLIST.md) 在外部验收环境采集）。

**Phase 6 任务和自动化首个切片规划内范围于 2026-12-21 完成**：正式联机世界加入营地 NPC「守夜人·赫克」与「守夜契约」击杀任务、冷却型扇形战技「焰轮斩」、服务端权威自动寻敌/施放/普攻/本人掉落拾取与手动接管及死亡/断线/重启停止策略、任务追踪/NPC 世界牌/技能与自动按钮/交谈对话框 HUD，以及 PostgreSQL Schema v5 任务状态检查点与 Schema v6 多槽位 `pickup_claims` 修复；`make phase6-check` 汇总 Phase 0–6 无设备本地门禁，详见 [Phase 6 计划](docs/production/PHASE_6_PLAN.md) 与 [评审与实测](docs/reports/PHASE_6_AUTOMATION.md)（真机、真实网络、人工体验评审与密集自动堆叠带宽优化按 [设备与人工验收清单](docs/reports/PHASE_6_DEVICE_CHECKLIST.md) 在外部验收/后续处理）。
**Phase 7 地图扩展与对抗规划内范围于 2026-12-21 完成**：新增第二张正式地图 `map.crown_sanctum`、数据驱动双向传送门（Lv≥2 等级门、目标槽位预占、原子地图/位置/检查点与 `settlement_audit(kind="transfer")` 提交、客户端重新取票与中断恢复）、半血狂怒/合作经验/单件无归属史诗竞夺的 Crown Lord BOSS、安全区免伤的 1v1 主动决斗，以及 Schema v7 地图检查点与转图/BOSS/决斗结算审计、每地图样式/小地图/舞台重建、传送门/狂怒/决斗/史诗品质 HUD 呈现；`make phase7-e2e` 以真实 PostgreSQL 16/Go/Godot 与双人探针验证行锁中断恢复、传送/重启/回程与 BOSS/决斗审计，`make phase7-check` 汇总 Phase 0–7 无设备本地门禁。详见 [Phase 7 计划](docs/production/PHASE_7_PLAN.md) 与 [地图扩展与对抗评审](docs/reports/PHASE_7_MAPS_CONFLICT.md)（真机、真实网络、多客户端 BOSS 同屏与双图负载、迁移/备份演练与人工评审按 [设备与人工验收清单](docs/reports/PHASE_7_DEVICE_CHECKLIST.md) 在外部验收环境采集）。

**战斗 HUD 以[「夜幕」统一布局](docs/reports/PHASE_2_HUD.md)为准。** 预览、单精英、野外、双人、存档和三职业均使用 [hud.gd](production/art/phase2_preview/godot/hud.gd)。实战点右上「角色」重选职业，点「背包」打开行囊。接战后锁定职业。

[布局基准](docs/reports/phase-2/nightfall/hud.png) · [三职业实战](docs/reports/phase-2/unified/frost.png) · [美术规范](docs/design/ART_DIRECTION.md)

## 本地运行

Linux 开发基线需要 Git、GNU Make、Bash、GNU coreutils、ripgrep、C 编译器和可用的 Docker 守护进程。安装标准版 Godot 4.7.2、Blender 4.5.17 LTS、Go 1.27.5 与 Python 3.10 或更新版本。Go 旧启动器也可通过工具链下载使用指定版本。Godot 和 Blender 各自解压后可通过绝对路径调用。版本来源见 [ADR](docs/decisions/README.md)。

```sh
python3.11 -m venv .venv
.venv/bin/python -m pip install -r tools/content_pipeline/requirements.txt
make check
```

`GODOT_BIN`、`BLENDER_BIN`、`GO_BIN` 和 `PYTHON_BIN` 支持覆盖。二进制变量填可执行文件名或绝对路径。无桌面的 Linux 主机使用 Xvfb 和支持 OpenGL 3.3 的 Mesa 环境。

| 命令 | 结果 |
| --- | --- |
| `make doctor` | 校验开发工具链 |
| `make classes-play` | 三职业试验，点职业卡出战，接战前按 C 重选，按 Q 施放职业技能，按 B 打开行囊切换武器或防具与饰品，精英结算后按 R 挑战领主。默认由第二客户端自动协助，需 Docker |
| `make classes-manual` | 三职业双窗口，各自手动操作，沿用三职业存档 |
| `make hud-check` | 以三种横屏尺寸和三种安全区逐项比较预览、战斗、行囊及职业界面的公共控件，验证触控、取消与弹窗焦点 |
| `make classes-check` | 在临时库中验证选职、护体、冻结、治疗、精英与领主合击、地面预警、职业技能与领主预警音、重启拾取、强化、回收、多部位穿戴和属性恢复 |
| `make career-play` | 双人存档版，第二席自动协助。点背包或按 B 打开[装备比较](docs/reports/phase-2/career/compare.png)。需 Docker，首次启动创建本机专用 PostgreSQL 容器 |
| `make career-manual` | 打开两个手动窗口，沿用存档版的两个固定角色 |
| `make career-check` | 在单独的临时数据库中检查领取回滚、跨进程恢复、换装和数据库重启 |
| `make duo-play` | 双人试炼，第二个 Godot 客户端自动协助，操控一个角色即可体验。[双人重击实拍](docs/reports/phase-2/duo/slam.png) |
| `make duo-manual` | 同机打开两个独立窗口，分别手动控制。关闭任一窗口结束房间 |
| `make duo-check` | 启动两个无头客户端，模拟触控验证合击、专属拾取和再战 |
| `make field-play` | 启动「灰烬古道」野外试炼。按 Q 施放地火，受伤后点「治疗药剂」，清完两波后挑战精英，拾取装备再战后按 B 切换。[地火群攻实拍](docs/reports/phase-2/field/fire.png) |
| `make field-check` | 重建野外试炼，执行 Go 竞态测试与 Godot 模拟触控，核对击杀、经验、攻击力和换装 |
| `make field-auto-check` | 在野外试炼中点击一次 HUD“自动战斗”，验证自动选敌、走位、闪避精英重击预警、普攻、地火、精英与拾取到 Lv.2 + 50 XP 的完整流程；[自动战斗试验](docs/reports/PHASE_2_AUTO.md) |
| `make field-potion-check` | 在野外试炼中验证 Go 权威治疗药剂：受伤后触摸 HUD 药剂，核对回血、3→2 次数、HUD 计数、冷却锁与重新解锁；[治疗药剂试验](docs/reports/PHASE_2_POTION.md) |
| `make field-loop-check` | 在野外试炼中点击“自动战斗”，核对清场后 3 秒倒计时自动进入第二场、保留等级/装备并补满药剂；[自动战斗试验](docs/reports/PHASE_2_AUTO.md) |
| `make field-takeover-check` | 在自动战斗中拖动摇杆，验证服务端立即关闭自动、HUD 按钮同步为“自动”且松手后停止移动与施法；[自动战斗试验](docs/reports/PHASE_2_AUTO.md) |
| `make field-danger-check` | 在野外试炼中站入猎犬群直至倒地，验证受伤闪红、半血以下低生命暗角、0 血“已倒下”提示与再战清除；[危殆与受击反馈](docs/reports/PHASE_2_DANGER.md) |
| `make field-flash-check` | 以已保存的 `reduce_flash=true` 偏好运行危殆流程，验证关闭受伤闪红与低生命脉冲、保留稳定边缘且 `reduce_flash` uniform 与配置一致；[危殆与受击反馈](docs/reports/PHASE_2_DANGER.md) |
| `make field-shake-check` | 以已保存的 `screen_shake=false` 偏好运行危殆流程，验证受伤与砸地不产生相机偏移；[危殆与受击反馈](docs/reports/PHASE_2_DANGER.md) |
| `make field-settings-check` | 在野外试炼中打开左侧“设置”，验证音效/界面/环境/音乐四行音量 `−`/`+` 步进及按住连续步进、静音切换、`SFX`/`UI`/`Ambience`/`Music` 总线与 `user://audio.cfg`、环境与音乐循环播放及环境战斗避让、降低闪光开关与 `user://feedback.cfg` 持久化、不可用控件取消音、按钮点击音、屏幕震动开关、恢复默认、方向键/空格焦点链及返回战斗；[程序化音效](docs/reports/PHASE_2_SFX.md#音效设置与持久化) |
| `make field-footstep-check` | 在野外试炼中沿石面道路走入草地，验证按显示位移触发并交替播放石面/草地脚步变体、静止时无脚步；[程序化音效](docs/reports/PHASE_2_SFX.md#脚步与地面音频反馈) |
| `make trial-play` | 构建并启动「灰烬古道」本地试战。摇杆或 WASD 走位，普攻键或空格攻击、拾取和再战。[近战命中实拍](docs/reports/phase-2/trial/strike.png) |
| `make trial-check` | 生成试战工程，执行 Go 竞态与 Godot 模拟双指两场战斗验证 |
| `production/art/phase2_preview/capture.sh build/nightfall` | 生成并实拍夜幕样板。无显示器时按[复现说明](docs/reports/PHASE_2_NIGHTFALL.md)使用 Xvfb |
| `godot --path build/nightfall/project` | 打开已生成的夜幕样板，在画面下方切换装备外观 |
| `make asset` | 导出标尺 GLB 并生成预算和 SHA-256 清单 |
| `make sfx-check` | 在构建工程中验证 31 条原创程序化音频（15 战斗 + 3 职业技能 + 2 领主预警 + 6 脚步 + 3 界面 + 1 环境循环 + 1 音乐循环）已导入为 `AudioStreamWAV`、`SFX`/`UI`/`Ambience`/`Music` 总线与声部轮换、职业技能与队友施法、领主预警、脚步地表映射/交替/停步与传送重置、环境循环/战斗避让、音乐循环/关键提示避让及权威快照到音效事件的映射；[程序化音效](docs/reports/PHASE_2_SFX.md) |
| `make nightfall-assets` | 运行 43 个资产/音频/着色器与运行时工程暂存单元负例，以暂存发布重建三模式候选 GLB 与 `waygate.asset.json`，校验来源哈希、预算、GLB 几何/结构、HUD 技能插画、原创音频与着色器/VFX 源清单；[资产清单与校验](docs/reports/PHASE_2_ASSETS.md) · [程序化音效](docs/reports/PHASE_2_SFX.md) · [着色器/VFX 清单](docs/reports/PHASE_2_EFFECTS.md) |
| `make growth-check` | 运行 Phase 4 成长切片回归：9 组 HUD 布局/行囊/拾取按钮、单人首掉/光柱/拾取/换装/升级/拒绝、双人掉落归属争夺、经代理切断验证的确认丢失重试、Xvfb 两档 960×540 截图与绘制/帧时采样；输出 `build/growth/result.json` 与 `build/growth/visual-*/shots/`；`GROWTH_ARGS=--no-visual` 可跳过窗口截图 |
| `make phase6-e2e` | 运行 Phase 6 任务/自动化端到端：一次性 PostgreSQL 16 + 真实 Go + Godot 客户端经 `RealmEntry` 注册建角进入、接取/推进/完成守夜契约、自动战斗/战技/拾取/手动接管、服务 SIGKILL 重启后任务与成长/行囊恢复且自动关闭；另以 `worldload -pattern auto` 采 64 会话 3 槽位密集自动负载与快照字节分解；输出 `build/phase6/result.json` 与七张 960×540 截图 |
| `make phase7-e2e` | 运行 Phase 7 地图扩展与对抗端到端：一次性 PostgreSQL 16 + 真实 Go 两地图进程 + Godot `journey`（正常 UI 注册建角进入、Lv1 传送门等级门、守夜契约/自动升级、行锁阻塞检查点 SIGKILL 中断恢复、正常传送/重启恢复/回程/重进、Crown Lord 呈现与 7 张 960×540 截图）与 `phase7probe` `arena` 双人探针（决斗死亡/认输、合作击杀 Crown Lord、狂怒/竞夺史诗拾取、`settlement_audit` 落库）；输出 `build/phase7/result.json`、摘要、日志与截图；`PHASE7_ARGS=--scenarios journey` 可裁剪场景 |
| `make phase6-check` | 运行 Phase 0–6 无设备本地门禁：`client-check`、39 项内容/测试、Go 竞态+vet、旧双客户端回归、`combat-check`、`growth-check`、`persistence-check`、`realm-check` 与 `phase6-e2e`，日志写入 `build/ci/phase6-check.log`；[评审与证据](docs/reports/PHASE_6_AUTOMATION.md) |
| `make phase7-check` | 运行 Phase 0–7 无设备本地门禁：`client-check`、41 项内容/测试、Go 竞态+vet、旧双客户端回归、`combat-check`、`growth-check`、`persistence-check`、`realm-check`、`phase6-e2e` 与 `phase7-e2e`，日志写入 `build/ci/phase7-check.log`；[评审与证据](docs/reports/PHASE_7_MAPS_CONFLICT.md) |
| `make realm-check` | 运行 Phase 5 同服在线检查：自动启动一次性 PostgreSQL 16 与真实 Go 区服（3 地图槽位），验证区服目录/注册登录/角色/票据/维护拒绝 API，两个 Godot 客户端经 `RealmEntry` 注册建角进入、互见角色名、移动检查点、服务 SIGKILL 后自动票据续接、客户端进程重启重登恢复；`worldload` 驱动 64 账号会话分布于 3 槽位（24/24/16）并采 Tick/带宽/检查点/RSS；Xvfb 960×540 抓取登录与角色选择截图。输出 `build/realm/result.json` 及原始日志/指标/截图；`REALM_ARGS=--scenarios api,online` 可裁剪场景 |
| `make phase5-check` | 运行 Phase 5 无设备本地门禁：`client-check`、36 项内容/测试、Go 竞态+vet、旧双客户端回归、`combat-check`、`growth-check`、`persistence-check`（含 Schema v4 账号/成长集成）与 `realm-check`，日志写入 `build/ci/phase5-check.log`；[评审与证据](docs/reports/PHASE_5_ONLINE.md) |
| `make phase4-check` | 运行 Phase 4 无设备本地门禁：`client-check`、36 项内容/音频测试、Go 竞态+vet、旧双客户端回归、`combat-check`、`growth-check` 与 `persistence-check`，日志写入 `build/ci/phase4-check.log`；[评审与证据](docs/reports/PHASE_4_GROWTH.md) |
| `make combat-check` | 运行 Phase 3 正式世界战斗回归：9 组 HUD 布局/触控/选敌、单人完整循环、双人共享怪物、手动锁定目标、TCP 切断续接、Xvfb 两档 960×540 截图与帧时采样；输出 `build/combat/result.json` 与 `build/combat/visual-*/shots/`；`COMBAT_ARGS=--no-visual` 可跳过窗口截图 |
| `make phase3-check` | 运行 Phase 3 无设备本地门禁：`client-check`、33 项内容/音频测试、Go 竞态+vet、旧双客户端回归、`combat-check`（含 `target` 场景与锁定截图断言），日志写入 `build/ci/phase3-check.log`；[评审与证据](docs/reports/PHASE_3_COMBAT.md) |
| `make phase2-check` | 运行 Phase 2 无真机本地门禁：候选资产/音频/着色器与暂存单测和清单校验、内容/资产管线测试与客户端导入烟测、HUD/试炼/双人/存档/职业/服务端回归，日志写入 `build/ci/phase2-check.log`；[阶段评审与风险台账](docs/reports/PHASE_2_REVIEW.md) |
| `make content` | 生成 9 件夜幕资产与灰烬古道 GLB、校验并编译客户端及服务端地图/资产视图 |
| `make phase2-assets` | 重新生成 9 件夜幕正式感资产（GLB、显式 LOD1、256² 程序化贴图、清单）并暂存发布；[2.2 资产链](docs/reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md) |
| `make phase2-asset-test` | 运行资产管线 28 项测试（清单/失败路径、程序化纹理、Blender 生成器） |
| `make phase2-preview` | 构建并实拍 2.2 首件资产链（960×540 标准/低档、面板、挂点姿态、画质对照）；需 `xvfb-run`；[2.2 评审](docs/reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md) |
| `make phase2-3-preview` | 构建并实拍 2.3 阵容（标准/低档/关发光/灰阶、三档武器、怪物、守门人六动作）并运行 Godot 契约检查；需 `xvfb-run`；[2.3 评审](docs/reports/PHASE_2_3_ASSET_REVIEW.md) |
| `make phase2-4-preview` | 生成灰烬古道地图场景、小地图并实拍/录像/盲测/遮挡指标；需 `xvfb-run`；[2.4 评审](docs/reports/PHASE_2_4_MAP_REVIEW.md) |
| `make phase2-change-cycle` | 在临时副本中改动一个武器参数，测量 Blender 重建→发布→Godot 导入→契约复验耗时；[改源周期](docs/reports/phase-2/assets/change-cycle.json) |
| `make map-scene` | 由 `content/maps/nightfall_ashroad.json` 与风格参数生成灰烬古道单一 GLB 与场景报告 |
| `make client-run` | 导入资源并打开桌面技术预览 |
| `xvfb-run -a make preview` | 输出固定相机 PNG 到 `build/preview/gl_compatibility/` |
| `xvfb-run -a make preview RENDERER=mobile` | 使用支持 Vulkan 的环境生成 Mobile 对照图 |
| `make server-run` | 启动 Go 区服/地图实例，默认监听 `127.0.0.1:8080`，默认地图 `MAP_ID=map.nightfall_ashroad`（灰烬古道战斗与成长切片；`MAP_ID=map.phase0_fixture` 可切回旧测试图）。可追加 `SERVER_ARGS` 或直接运行二进制参数 `-instances N`（1–8 地图槽位）、`-realm-id`、`-realm-name`、`-realm-status open|maintenance`。设置 `DATABASE_URL` 后启用 PostgreSQL Schema v4 持久化，检查点同步保存玩家位置/战斗/成长进度、地面掉落与领取记录，账号/会话/票据与角色归属一并持久化，进程重启后恢复 |
| `make client-online` | 打开同一地图的正式联机窗口（legacy 匿名/续接令牌入口，用于双人共享怪物/掉落归属/断线回归）。左下摇杆或 WASD/方向键移动，右下普攻或空格攻击（点按单次、按住连击、松开停止）；点选怪物、按 Tab 或点目标卡锁定/解除 7.5 m 内目标（再次点已锁定怪物也解除）；靠近掉落后按 F、点拾取按钮或点掉落标记拾取，按 B 打开行囊选择槽位并穿戴或两步确认丢弃 |
| `make client-realm` | 打开 Phase 5 账号/角色入口（`RealmEntry`），先运行 `make server-run`（可设 `DATABASE_URL` 启用 PostgreSQL Schema v4 账号/存档）；注册/登录后创建或选择角色进入世界，支持断线/服务重启自动票据续接与“返回角色”。`REALM_SERVER_URL` 可修改默认 `http://127.0.0.1:8080` |
| `curl --fail http://127.0.0.1:8080/healthz` | 读取进程健康状态 |
| `make multiplayer-check` | 启动一个 Go 进程和两个无头客户端，切断其中一个连接并验证自动重连，日志与数据保存在 `build/multiplayer/` |
| `make multiplayer-touch-check` | 经移动连接页和模拟屏幕触摸运行同一双客户端检查，证据保存在 `build/multiplayer-touch/`；`MULTIPLAYER_ARGS=--windowed` 可运行两个窗口 |
| `make android-pack-check` | 使用 Android 导出预设生成资源包，在独立目录加载并验证连接页和地图数据 |
| `make android-debug` | 生成并检查签名后的 Android arm64 调试 APK；需要下述移动构建依赖 |
| `make persistence-check` | 自动创建临时 PostgreSQL，验证写入受阻和提交响应丢失后的重试、服务崩溃及数据库暂停后的双客户端恢复，以及战斗状态与成长进度/地面掉落跨 Go 进程重启恢复（Schema v3、原子拾取 `pickup_claims`、真实子进程 SIGKILL 与端点重启）。日志与数据保存在 `build/persistence/` |
| `make weak-network-check` | 在隔离的 Linux 容器中用 `tc netem` 注入 40/150/300 ms 往返延迟以及 150 ms 下 1%/5% 丢包，运行双 Godot 客户端断线与重连回归。结果保存在 `build/weak-network/`；`WEAK_NETWORK_ARGS="--samples 3"` 可重复采样 |
| `make postgres-check` | 在临时数据库中复验幂等事务和逻辑备份恢复 |
| `make world-load` | 启动内存模式 Go 世界进程，默认以 24 个回环 WebSocket 会话各 10 Hz 输入采 15 s 负载，输出 Tick、快照、下行与 RSS 到 `build/world-load/world-load.json`；`WORLD_LOAD_ARGS="-sessions 12 -duration 5s"` 可调参；`-instances N -map map.nightfall_ashroad -pattern rotate|route|loop -accounts` 支持多槽位/账号票据/环线移动压测 |
| `make world-load-postgres` | 以一次性 PostgreSQL 16 容器运行同一 24 会话负载，记录检查点队列/保存/总耗时并核对角色与检查点行数，输出 `build/world-load/world-load-postgres-24.json`；`POSTGRES_IMAGE` 可指定镜像；`make worldload-build` 后可运行 `build/bin/worldload` 支持 64 会话、多槽位、`-accounts` 票据与 `-pattern loop` 环线移动（`make realm-check` 已自动覆盖） |
| `make check` | 运行内容、Godot、Go、双客户端、PostgreSQL 故障恢复和弱网回归 |
| `tools/development/ci-check.sh` | 与 CI 相同的全量回归及 PostgreSQL 备份恢复检查，日志保存在 `build/ci/` |

Godot 手动打开前先执行 `make client-import`。发布时从干净检出生成部署产物，版本配对与回滚方式见 [工程结构](docs/architecture/PROJECT_STRUCTURE.md)。

弱网回归需要 Linux Docker 守护进程、容器内 `NET_ADMIN` 能力及可从测试进程访问的 Docker bridge。首次运行构建测试镜像并安装 `iproute2`，可用 `NETEM_BASE_IMAGE` 覆盖默认 Python 基础镜像。延迟和丢包仅应用于一次性容器的回环设备；代理会分段终止 TCP，因此测试能覆盖该中间 TCP 跳上的重传及队首阻塞，不能代替端到端移动网络测量。丢包是随机的，每次的具体丢包和耗时会不同；测试会核对配置、回显延迟和客户端运行期间确有丢包。可用 `WEAK_NETWORK_ARGS="--profile rtt150-loss5 --samples 3"` 单独复跑一档。

GitHub Actions 配置位于 `.github/workflows/phase1.yml`，在 push、pull request 和手动触发时执行全量回归及 Android 调试构建，并上传对应证据。安装工具需要访问 Godot 和 Blender 官方下载站；联机回归还需要 Docker 镜像及容器网络管理能力。仓库已连接 GitHub，首次托管运行在 Godot 导入和 Android 构建环境准备阶段失败，详细记录见 Phase 1 阶段报告；iOS 构建尚未接入。

Android 构建需要 OpenJDK 17、Android SDK Platform 36、Build Tools 36.1.0、Platform Tools，以及 Godot 4.7.2 stable 的 `android_debug.apk`、`android_source.zip` 和 `version.txt` 导出模板。可从官方 `.tpz` 中提取三个文件到同一目录后执行：

```sh
make android-debug GODOT_BIN=/path/to/godot \
  ANDROID_JAVA=/path/to/jdk17 ANDROID_SDK=/path/to/android-sdk \
  ANDROID_TEMPLATES=/path/to/godot-4.7.2-templates
```

产物为 `build/android/mini-legend-debug.apk`，使用仅供调试的本地密钥，不能用于发布。构建使用独立的 `build/android-env/` 编辑器设置及密钥，检查 APK 签名、权限、启动入口和 provider authority；Gradle 首次构建需要下载依赖。网络受限时可用 `GRADLE_ARCHIVE=/path/to/gradle-8.11.1-bin.zip` 提供已下载的发行包，脚本会核对固定 SHA-256。不同构建目录或 CI 运行的调试密钥可能不同，不能假定可覆盖安装。

手动联机时，先在一个终端运行 `make server-run`，再依次打开两个 `make client-online` 窗口。使用 `SERVER_ADDR` 和 `WORLD_URL` 配对修改回环端口。自动验证可用 `xvfb-run -a make multiplayer-check MULTIPLAYER_ARGS=--windowed` 在虚拟显示中跑两个桌面窗口。

移动端启动后进入技术连接页，可输入 `wss://主机/world`；受控开发网络也可输入 `ws://主机:端口/world`。进入地图后拖动左下圆形控件移动，松手、取消触摸或应用失焦时停止输入，右上角可返回连接页。调试包尚未在手机上验证；真实设备必须使用可从设备访问的服务地址，手机上的 `127.0.0.1` 指向手机本身。

正常停止服务可发送 SIGTERM 或 SIGINT：服务冻结世界并最多等待 10 秒以保存最终位置，无法完成时以非零状态退出；强制终止仍可能丢失上次检查点后的移动。

使用持久化联机时，将 `DATABASE_URL` 设置为专用 PostgreSQL 16 开发库的连接字符串后运行 `make server-run`。服务端启动时检查并执行版本化迁移，连接失败时退出。未设置该变量时沿用本地内存模式。自动化测试自建临时容器并在结束后清理，可通过 `POSTGRES_IMAGE` 指定 PostgreSQL 16 镜像。客户端进程持有本地测试续接令牌，重启服务期间保留客户端窗口即可自动恢复。

- [当前状态](docs/PROJECT_STATUS.md) · [Phase 1 阶段评审](docs/reports/PHASE_1_REVIEW.md) · [Phase 0 评审](docs/reports/PHASE_0_REVIEW.md) · [路线图](docs/ROADMAP.md)
- [产品基线](docs/product/PRODUCT_VISION.md) · [玩法设计](docs/design/GAME_DESIGN.md) · [总体架构](docs/architecture/SYSTEM_ARCHITECTURE.md)
- [内容管线](docs/production/CONTENT_PIPELINE.md) · [资产管线](docs/production/ASSET_PIPELINE.md) · [验收标准](docs/standards/QUALITY_GATES.md)

- [Phase 2 实施计划](docs/production/PHASE_2_PLAN.md) · [Phase 2 完整收口计划](docs/production/PHASE_2_COMPLETION_PLAN.md) · [Phase 2 阶段评审与无真机收口](docs/reports/PHASE_2_REVIEW.md) · [设备与人工验收清单](docs/reports/PHASE_2_DEVICE_CHECKLIST.md)
- [Phase 3 战斗切片计划](docs/production/PHASE_3_PLAN.md) · [Phase 3 战斗切片评审与实测](docs/reports/PHASE_3_COMBAT.md) · [实测回执](docs/reports/phase-3/combat-result.json) · [持久化门禁日志](docs/reports/phase-3/persistence-check.log) · [锁定目标截图](docs/reports/phase-3/screenshots/standard/03b_target_lock.png)
- [Phase 4 成长切片计划](docs/production/PHASE_4_PLAN.md) · [Phase 4 成长切片评审与实测](docs/reports/PHASE_4_GROWTH.md) · [设备与人工验收清单](docs/reports/PHASE_4_DEVICE_CHECKLIST.md) · [实测回执](docs/reports/phase-4/growth-result.json) · [门禁日志](docs/reports/phase-4/phase4-check.log) · [成长截图](docs/reports/phase-4/screenshots/standard/02_bag_compare.png)
- [Phase 5 同服在线计划](docs/production/PHASE_5_PLAN.md) · [Phase 5 同服在线评审与实测](docs/reports/PHASE_5_ONLINE.md) · [设备与人工验收清单](docs/reports/PHASE_5_DEVICE_CHECKLIST.md) · [实测回执](docs/reports/phase-5/result.json) · [门禁日志](docs/reports/phase-5/phase5-check.log) · [账号入口截图](docs/reports/phase-5/screenshots/01_realm_login.png)
- [Phase 6 任务和自动化计划](docs/production/PHASE_6_PLAN.md) · [Phase 6 评审与实测](docs/reports/PHASE_6_AUTOMATION.md) · [设备与人工验收清单](docs/reports/PHASE_6_DEVICE_CHECKLIST.md) · [实测回执](docs/reports/phase-6/result.json) · [门禁日志](docs/reports/phase-6/phase6-check.log)
- [Phase 7 地图扩展与对抗计划](docs/production/PHASE_7_PLAN.md) · [评审与实测](docs/reports/PHASE_7_MAPS_CONFLICT.md) · [设备与人工验收清单](docs/reports/PHASE_7_DEVICE_CHECKLIST.md) · [实测回执](docs/reports/phase-7/result.json) · [门禁日志](docs/reports/phase-7/phase7-check.log) · [探索与对抗规则](docs/design/features/exploration/design.md)
- [夜幕场景与渲染复测](docs/reports/PHASE_2_NIGHTFALL.md) · [战斗 HUD 验收](docs/reports/PHASE_2_HUD.md) · [2.2 资产链评审](docs/reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md) · [2.3 资产样板评审](docs/reports/PHASE_2_3_ASSET_REVIEW.md) · [2.4 灰烬古道地图评审](docs/reports/PHASE_2_4_MAP_REVIEW.md)
