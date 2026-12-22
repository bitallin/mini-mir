# 测试与验收

| 层级 | 可重复证据 | 边界 |
| --- | --- | --- |
| 工具与基础 | `make check`、`make postgres-check` 以及构建日志 | 版本、Schema、引用、生成、导入、进程和数据库工具验证 |
| 规则与回归 | 表驱动的 Go 规则用例、固定 RNG、命令顺序与逐 Tick 状态 | 属性、伤害、掉落、能力边界、重复请求与临界条件 |
| 集成 | 干净数据库迁移与恢复、单机多客户端、断线/服务器重启 | 旧数据、请求重放、唯一写入者、错误指令、区服隔离和经济一致性 |
| 视觉 | 同版本同参数的固定相机与灯光截图、设备录屏、人工评审 | 资源导入、边缘、HUD 安全区、危险辨识、色彩、反馈时序及画质 |
| 性能 | [预算矩阵](PERFORMANCE_BUDGET.md)、模拟玩家、弱网轨迹和设备 profiler | 帧时间、内存、GPU/CPU、Tick、带宽、异常恢复 |
| 构建发布 | 配对版本、签名、本地与预发构建、数据迁移与可恢复性报告 | 版本回滚、上线内容可追溯、凭据路径与权限 |

每个阶段从干净工作区运行对应命令，失败需要明确退出。未经验证的产物、假设和预案标注实际状态。图片与视频保留源版本、脚本命令、设备与渲染器。只用像素差异做简单回归提示，风格、构图、人物辨识度与动作反馈由人工复核。真实游戏行为需要通过正常入口验证。交付表至少包含直接证据、已知缺口、决定者及下一阶段条件。

## Phase 0 验收

- 有产品定位、世界/玩法/美术/HUD/反馈设计、测试机型、初始规模和质量标准。
- 有完整状态归属、区服隔离、关键技术决策、网络与事务失效边界，以及可演进的内容与部署路径。
- 命令可重复生成测试 GLB 与内容包，客户端可导入、启动并产出固定视角预览，Go 健康端点可运行。
- 工程技术预览确认材质面、边界、落地与位置。进入高品质视觉切片需要新的真实角色与地图评审。
- 评审记录工具实测、取舍、风险及 Phase 1 的运行与联网计划，并提供仓库恢复入口。

## Phase 2 证据与签收

| 关口 | 证据 | 人工签收 |
| --- | --- | --- |
| 2.0 暗黑魔幻样板与 HUD | 通过 Git 历史保留首轮三候选与参考资料，补旧门同镜头新旧画面、模拟预警与掉落同屏、关特效换装、开合面板、超宽与模拟安全区 | 产品复评氛围、装备差异和 HUD 层级。评审者在实际画面中指出归途、精英朝向、安全落点与稀有掉落，记录误判场景。低亮度实机复核留存设备证据 |
| 2.1–2.2 渲染及可复现 | 固定 Profile 双渲染器、导入/失败用例，重复生成的哈希与结构对照；有授权、源文件和运行配置 | 技术美术确认模型、配额与限制；画质默认值以设备证据为准 |
| 2.3–2.6 样板 | 独立和正常视野截图与录像，装备无发光及灰度对照，地图出入，触控取消和焦点，动作与音效逐帧 | 美术评审缩读、细节与一致性；产品/体验评审地标、操作及节奏 |
| 2.7 整合 | 正常入口联机前后截图、行为回归、20/50/100 实体及设备实测；记录温度、热衰减、内存、包体；保留完整日志与关键录像 | 产品对照设计、多人正常入口和基准设备现场评审，决定通过、带明确整改复评或退回 |

统一状态使用 **已实测**、**设计目标**、**模拟实测**、**未验证** 和 **已人工验收**。截图的合格条件包括内容、相机和质量档可复现且经人工对照。不同 GPU 或渲染器以语义和可见差异做评审，精确像素比较仅用于同环境的重复采集。

2026-12-19 收口口径：[Phase 2 阶段评审](../reports/PHASE_2_REVIEW.md)汇总无手机条件下的本地门禁 `make phase2-check`、2.2–2.4 资产/地图样板证据与风险台账。[设备/人工验收清单](../reports/PHASE_2_DEVICE_CHECKLIST.md)给出真机与人工评审步骤。桌面软件渲染、Xvfb、模拟安全区、静态 APK 检查、桌面 RSS 与回环负载只作模拟实测或工程证据，不替代真机实测与人工签收；真机安装/帧时/热衰减/听感、iOS、人工美术/声画/地图评审、渲染预算和托管 CI 保持**未验证/待签收**，作为阶段放行与 Phase 3 入口条件，不记为已通过。2026-12-21：Phase 2 独立试炼原型与 `make phase2-check` 已移除，历史门禁证据保留在上述评审与日志中；当前无设备门禁为 `make phase7-check`（含 `make content-test` 的 48 项内容/音频测试）。

采集固定相机、灯光、分辨率、画质档、渲染器、资产/内容指纹与冻结时间线。保留 PNG 及固定帧率录像，动作证据含事件时间码、输入序列和音频。单独在正常入口记录登录、移动、互见、离线和重连；用同视野确认仅出现有真实能力支持的 HUD。真实设备留设备名、OS、显示/刷新设置、读字与拇指操作录像。产品评审记录评审人、日期、版本、决议和待复评项。通过测试、模拟输入或软件渲染只为各自范围提供证据。

## Phase 3 战斗切片证据与签收

| 关口 | 可重复证据 | 边界与人工签收 |
| --- | --- | --- |
| 内容与规则 | `make content-test`（33 项，含战斗 Schema/编译/落点/`target_select_range_m`/`standoff_radius_m` 关系与运行时音频篡改/缺失负例）；`make server-check`（Go 竞态规则/协议/导航/确定性 + vet，`combat_test.go` 15 项含手动选敌、状态导出恢复与快照合并保留未送达事件） | 规则数据来自 `content/monsters` 与 `content/combat`；数值与冷却为首轮手调，不含 5 位首次体验者或人工评审 |
| 正常入口循环 | `make combat-check`：真实 Go 世界 + Godot 客户端经 `online_world.tscn` 与 HUD 触摸/键盘驱动；单人安全区拒绝/走位/预警闪避/首击/点按单次/按住击杀/倒地/复活；手动点击选敌/目标卡解除/击杀清锁；双人共享击杀事件；TCP 切断 750 ms 续接；原始 JSON/日志/指标在 `build/combat/` 与 `docs/reports/phase-3/` | 无头回环验证逻辑与合成输入；不能替代真实移动网络/WSS 与设备触控 |
| 持久化与重启 | `POSTGRES_IMAGE=postgres:16 make persistence-check`：Schema v2 迁移、幂等/冲突/未来版本拒绝、真实 Go 子进程 SIGKILL 恢复玩家与地图战斗状态、双客户端位置恢复、数据库暂停/所有权丢失与服务退出；日志 `build/ci/persistence-check.log` | 不覆盖网络分区外的大脑分裂裁决或自动拉起；数据库仍由外部进程管理器重启 |
| HUD 与视觉 | 9 组尺寸×刘海布局/输入/暗角偏好/怪物命中测试/目标卡与 Tab 检查；Xvfb + llvmpipe 960×540 两档各一次 PNG（9/7 张含 `03b_target_lock`）与帧时/图元/draw calls/静态内存/峰值 RSS；`combat-check` 断言标准 ≤160 draw calls/200k 图元、低档 ≤100/120k（实测 106/91、99,857/41,177） | 软件渲染截图只证明内容/状态/可读性相对趋势，不代表真机 FPS/发热/内存；人工美术/声画/体验签收按设备清单在发布环境采集 |
| 本地门禁 | `make phase3-check`（`client-check`、`content-test`、`server-check`、旧 `multiplayer-check`、`combat-check`）与 `make persistence-check`，日志 `build/ci/phase3-check.log`、`build/ci/persistence-check.log` | 无设备条件下工程完成；真机、人工体验与产品放行作为外部采集项记录，不因本地门禁通过改写为人工签收 |

## Phase 4 成长切片证据与签收

| 关口 | 可重复证据 | 边界与人工签收 |
| --- | --- | --- |
| 内容与规则 | `make content-test`（36 项，含 `item`/`growth` Schema、双视图公开字段与指纹、非法引用/关系负例、运行时音频 21 条同步及篡改/缺项负例）；`make server-check`（Go 竞态 + vet，`growth_test.go` 14 项覆盖经验/升级/满级溢出清零/掉落/归属/行囊/装备/丢弃/原子检查点提交后确认与回滚/失败检查点释放待拾取槽/领取冲突终态/合法野地落点/状态恢复校验/动作校验/倒地与并发拾取拒绝） | 数值、经验表、拾取/归属/行囊限制与掉落权重来自 `content/growth` 与 `content/items`；首轮手调，不含 5 位首次体验者或人工评审 |
| 正常入口成长循环 | `make growth-check`：HUD 9 组尺寸×安全区；单人经 `online_world.tscn` 与 HUD 触摸/键盘驱动完成首杀必掉稀有、光柱揭示、超距拒绝、拾取、行囊比较/穿戴、攻击 60→80、模型切换、丢弃保护/两步确认、4 杀升级到 Lv.2（140 生命/88 攻击/140 经验上限）与升级反馈；双人验证击杀者归属、非归属者 `not_owner`/`drop_gone` 与行囊隔离；`PickupCutProxy` 抑制确认并切断连接后重连重发同一 `request_id`，仅一件入包且不重复播放拾取音效；原始 JSON/日志/指标在 `build/growth/` 与 `docs/reports/phase-4/` | 无头回环验证逻辑与合成输入；不能替代真机触控、真实移动网络/WSS 与 5 位首次体验者 |
| 原子拾取与持久化 | `POSTGRES_IMAGE=postgres:16 make persistence-check`：Schema v3 迁移；`pickup_claims` 原子/幂等/所有权围栏/唯一约束；事务失败回滚进度/掉落/领取记录；真实 Go 子进程 SIGKILL 后恢复等级/经验/行囊/已穿戴/地面掉落，重试原请求键只确认一次；日志 `build/ci/persistence-check.log` | 不覆盖多实例地图或跨区服经济；领取记录有界 16 条；数据库仍由外部进程管理器重启 |
| HUD 与视觉/性能 | 9 组 HUD 布局与行囊打开/输入拦截/槽位/两步丢弃/拒绝文案矩阵；Xvfb + llvmpipe 960×540 两档各 4 张 PNG（光柱、行囊比较、换装世界、升级）与帧时/图元/draw calls/静态内存/峰值 RSS；`growth-check` 断言标准峰值 ≤180 draw calls/200k 图元、低档 ≤130/120k，Phase 3 战斗预算（≤160/200k、≤100/120k）保持通过 | 软件渲染截图只证明内容/状态/可读性相对趋势，不代表真机 FPS/发热/内存；人工美术/声画/体验签收按设备清单在发布环境采集 |
| 本地门禁 | `make phase4-check`（`client-check`、`content-test`、`server-check`、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`），日志 `build/ci/phase4-check.log` | 无设备条件下工程完成；真机、5 位首次体验者、人工签收与产品放行作为外部采集项记录，不因本地门禁通过改写为人工签收 |

## Phase 5 同服在线切片证据与签收

| 关口 | 可重复证据 | 边界与人工签收 |
| --- | --- | --- |
| 账号、角色与票据规则 | `make server-check`（Go 竞态 + vet；`accounts_test.go` 覆盖用户名/密码/角色名校验、PBKDF2/SHA-256 摘要、UUID、hub 顺序填充/预留释放/过期/在线固定、票据/成长摘要与稀疏快照合并）；`make persistence-check`（Schema v4 迁移、账号/会话/票据持久化、跨账号 404、角色上限/重名、过期票据、会话撤销、`session_active`、SIGKILL 后同一角色恢复位置/等级/攻击/行囊/装备、清理旧路径回归） | 凭证为本地技术验证；不含设备绑定、找回密码、验证码、封禁审计或公网 TLS 认证 |
| 正常入口与重连 | `make realm-check`：一次性 PostgreSQL 16.16 + 真实 Go 进程（`-instances 3`）+ 两个 Godot 客户端经 `RealmEntry` 注册/建角/进入、互见角色名、移动与检查点；服务端 SIGKILL 后客户端自动取新票据恢复同一角色、实例重建与检查点位置（双端恢复 434 ms）；终止一个客户端进程后重新登录选择同一角色，恢复 ID/角色名/位置/成长，另一客户端再次看到该角色名；`api` 场景验证目录、注册/登录/重复/错误密码、角色列表/重名/无效名/跨账号、票据签发/过期、退出撤销与维护区服 `503 realm_closed` | 合成输入与回环；不能替代真机触控/软键盘、真实移动网络/WSS 与人工视觉/体验评审 |
| 多槽位容量与带宽 | `make realm-check` 的 `capacity` 场景：`worldload -accounts -sessions 64 -instances 3 -map map.nightfall_ashroad -pattern loop`，64 账号经 API 注册/建角/取票进入，槽位 24/24/16（无拒绝/无溢出）；合并 Tick p50/p95/p99 0.202/7.938/9.458 ms（0 超时，最大 13.299 ms）；快照 p50/p95 1,041/1,446 B、下行 p95 11.23 KiB/s（预算 ≤20）；检查点 1,418 完成/0 失败/0 重试，保存 p95 5.129 ms、总耗时 p95 7.771 ms；峰值 RSS 28,412 KiB；干净 SIGTERM 后 3 槽位所有权、1,487 检查点行与 64 新角色落库 | 128 核容器内单进程回环、环线移动、无真实战斗/跨机数据库；不能替代真实负载、热衰减或设备实测 |
| 客户端入口与呈现 | `client-check` 含 `realm_entry_smoke.gd`（URL 校验、登录/注册输入校验、离线错误、卡片不越界）与 `world_connection_smoke.gd`（稀疏战斗增量合并/移除/新可见拒绝、畸形 growth/drops/events、legacy 无战斗基线）；`realm-check visual` 在 Xvfb 960×540、Compatibility/llvmpipe 抓取登录与角色选择两张 PNG；`combat-check`/`growth-check` 回归 HUD/舞台/成长 | 软件渲染与静态截图只证明布局、配色与状态可读性，不替代手机小屏/刘海/软键盘与人工美术评审 |
| 全量本地回归 | `make phase5-check`：`client-check`、36 项内容/测试、`server-check`、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`、`realm-check`，日志 `build/ci/phase5-check.log` | 无设备条件下工程完成；真机、真实网络/数据库运营、人工美术/体验与产品放行按外部清单采集，不因本地门禁通过改写为人工签收 |

## Phase 6 任务和自动化切片证据与签收

| 关口 | 可重复证据 | 边界与人工签收 |
| --- | --- | --- |
| 内容与规则 | `make content-test`（39 项，含 `skill`/`npc`/`quest` Schema、客户端公开字段白名单/服务端规则视图拆分与指纹、非法引用/安全区/发布双向关系/奖励负例、源内容可选不泄漏旧形状）；`make server-check`（Go 竞态 + vet；`phase6_test.go` 7 项覆盖扇形/冷却/事件线协议、任务接受→击杀计数封顶→复命 100 经验→恢复与重复交互不重复发奖、NPC/任务非法内容校验、自动寻敌/施法/本人掉落拾取/手动/死亡停止、断线重连清除、导航绕障、动作字段互斥校验；`growth_test.go` 补充新拾取 `reason==""` 与重试 `reason=="duplicate"`） | 内容仅 1 个 NPC、1 个击杀任务、1 个战技；数值与任务节奏首轮手调，不含 5 位首次体验者、任务链/组队共享/分支/日常或平衡结论 |
| 正常入口任务闭环与恢复 | `make phase6-e2e` 的 `quest` 场景：真实 PostgreSQL 16.16 + 真实 Go 进程 + Godot 客户端经 `RealmEntry` 注册/建角/进入，HUD Q 安全区拒绝、走位交谈接受、对话框输入拦截、自动开启/寻敌/战技/击杀/本人掉落拾取、摇杆手动接管、返回复命升级、完成与回顾对话、服务 SIGKILL 后同端口重启自动重连恢复（受控采样 30.16 s）；原始回执 `build/phase6/quest/summary.json` 与 7 张 960×540 截图归档到 `docs/reports/phase-6/` | 合成输入与回环验证逻辑/状态/反馈；不能替代真机触控、真实移动网络/WSS、长时运行/热衰减与人工体验评审 |
| 任务与槽位持久化 | `POSTGRES_IMAGE=postgres:16 make persistence-check`：Schema v5 `quest_state` 脏版本/非法恢复校验、SIGKILL 后任务完成进度 3/等级 2/行囊/位置恢复且自动关闭冷却清零；Schema v6 `pickup_claims.instance_slot` 主键/唯一约束测试验证槽位 0/1 同 `drop.1` 均可领取、槽内重复仍拒绝；旧账号/战斗/成长/票据/所有权路径回归 | 未覆盖真实备份恢复 RPO/RTO、迁移窗口锁表影响或跨机数据库；数据库仍由外部进程管理器拉起 |
| 自动战斗规则与公平性 | 服务端在线内存 `autoHunt` 规则：自动寻敌、接近、普攻、战技冷却就绪施放、只拾本人归属掉落（沿用原子请求键与行囊规则）、不自动换装/丢弃、安全区不发起攻击；手动非零移动/按住攻击/战技/拾取/装备/丢弃/选目标与死亡立即停止；断线/重连/欢迎基线/裁剪/重启清除且不持久化 | 寻路仅覆盖既有小地图静态网格，不承诺复杂动态障碍或拥堵最优；无离线收益/自动复活；手动与自动均衡及公平性需 5 位体验者与产品评审 |
| 客户端 HUD 与回归视觉 | `client-check` 含 `world_connection_smoke.gd`/`combat_hud_smoke.gd` 新字段、事件、任务追踪/技能冷却/自动/交谈/三行对话布局与输入拦截、NPC 标记、拒绝文案；`combat-check` 战斗标准 135 calls/104,998 图元/P95 59.28 ms、低档 115/43,108/24.70 ms（标准 ≤160/200k；低档护栏由 100 调为 120 以容纳常驻新控件，已记录原因）；`growth-check` 标准峰值 167/125,062/P95 66.67 ms、低档峰值 118/43,476/30.00 ms（≤180/200k、≤130/120k）；Phase 6 端到端标准档峰值 182/125,936 记录为超出成长标准 180 的后续优化项 | Xvfb + llvmpipe 软件渲染只证明布局/状态可读性与相对趋势，不代表真机 FPS/发热/内存；真机小屏/刘海/软键盘、触控与人工美术/声画/体验签收按设备清单采集 |
| 密集自动负载与带宽 | `make phase6-e2e` 的 `load` 场景：`worldload -accounts -pattern auto -sessions 64 -instances 3 -warmup 10s -duration 15s`；槽位 24/24/16，64 会话全部启用自动（217 次战技/51 击杀/39 拾取、0 拒绝/死亡），合并 Tick p50/p95/p99 1.034/12.320/15.660 ms（0 超时）、检查点 2,606 完成/0 失败/0 重试、峰值 RSS 36,060 KiB、SIGTERM 后 3 槽位/2,705 检查点行/65 角色/38 个角色行囊含自动拾取；快照 P50/P95 5,709/12,944 B、下行 P50/P95 69.57/70.45 KiB/s；`check.py` 以密集压力工程护栏 ≤100 KiB/s 放行并显式记录 `normal_downstream_budget_met=false` | 单进程同机回环与一次性 PostgreSQL；密集自动下行超正常 ≤20 KiB/s 预算，未掩盖或放宽正常预算，协议压缩/降频优化需按真机/预发实测排期 |
| 全量本地回归 | `make phase6-check`：`client-check`、39 项内容/测试、`server-check`、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`、`realm-check`、`phase6-e2e`，2026-12-21 退出码 0，日志 582 行，`build/ci/phase6-check.log` | 无设备条件下工程完成；真机、真实网络、数据库迁移/备份恢复演练、人工体验/美术/声画与产品放行，以及密集下行优化按外部清单采集，不因本地门禁通过改写为人工签收 |

## Phase 7 地图扩展与对抗切片证据与签收

| 关口 | 可重复证据 | 边界与人工签收 |
| --- | --- | --- |
| 内容与迁移规则 | `make content-test`（41 项，含 `portal` Schema、`monster.boss`、`item epic`、双视图白名单/未知目标图/非安全区传送门/不安全出生点/阻挡/半径/成长一致性负例与 Ashroad 空祭坛保留）；`make server-check`（`phase7_test.go` 9 项与 `phase7_integration_test.go` 2 项真实 PostgreSQL 事务/审计/围栏/票据重入）；Go 竞态与 vet | 未覆盖真实生产迁移窗口/锁表回滚/审计归档；数据库仍外部运行 |
| 正常入口、传送与中断恢复 | `make phase7-e2e` `journey`：真实 PostgreSQL 16.16 + 真实 Go 两地图进程 + Godot `RealmEntry` 注册/建角/进入、Lv1 等级门拒绝、守夜契约/自动升级 Lv2、PG 行锁阻塞检查点后 SIGKILL（DB 源图、0 审计、4,597 ms 源图恢复）、正常传送/重启 425 ms 恢复/回程/重进/Crown Lord 呈现；7 张 960×540 截图；最终 schema 7、3 条 transfer 审计含两门、`position_checkpoints.map_id` 跨两图、任务 completed、SIGTERM 干净退出 | Xvfb+llvmpipe 只证布局/状态/流程；真机触控/刘海/软键盘、真实 WSS/弱网、多设备与长时间运行按设备清单采集 |
| BOSS 合作/竞夺与决斗 | `make phase7-e2e` `arena`：双账号正常票据进入 Sanctum（10 级夹具明示）、死亡/认输两场决斗事件与 PG `duel` 审计、Crown Lord 2,400 HP 狂怒/死亡事件、贡献 1,188/1,320、无归属 `drop.1` `item.crown_moonspine` 双人竞夺一方 `drop_gone`、双方存活、PG `boss_kill`/角色行囊/地图/检查点落库、`/metrics` P95 0.165 ms/115 检查点 0 失败 | 仅 2 客户端与固定 10 级夹具；多客户端 BOSS 同屏、合作经验升级真实路径（单元测试覆盖）、平衡与体验评审未验证 |
| 客户端 HUD 与协议 | `client-check`：`world_connection_smoke.gd` 新事件/字段/畸形拒绝/transfer 重取票；`combat_hud_smoke.gd` 9 组尺寸×刘海布局/命中/拒绝/史诗图标（960×540 左刘海对话与决斗重叠已修复）；`journey` 7 张截图；`arena` 探针帧；视觉峰值 156 calls/84,248 图元/370 objects、P95 0.054 s、静态内存 155 MB | 软件渲染非真机 FPS/发热/内存；标准 calls 余量小，后续 HUD/特效需复核；人工美术/声画/体验签收待验 |
| 全量本地回归 | `make phase7-check`：`client-check`、41 项内容/测试、`server-check`、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`、`realm-check`、`phase6-e2e`、`phase7-e2e`，日志 `build/ci/phase7-check.log`（2026-12-21T06:11:09Z→06:21:20Z 约 10 分 11 秒，657 行日志/187 处 `PASS` 标记/21 条行首 `PASS`） | 无设备条件下工程完成；真机、真实网络、多客户端 BOSS 同屏/双图压力、Schema v7 迁移/备份演练、人工体验与产品放行按外部清单采集，不因本地门禁通过改写为人工签收 |


## Phase 8 区服、活动与运营切片证据与签收

| 关口 | 可重复证据 | 边界与人工签收 |
| --- | --- | --- |
| 内容与规则 | `make content-test` 46 项（含 5 项 `test_phase8_content.py`：活动双视图、确定性/指纹、非法/空目录/未配置省略）；Go 单测 `events_test.go`/`ops_test.go`（规则校验、feed 过滤/过期、奖励仅怪物、叠加封顶、匿名/畸形公告、RBAC/请求 ID/载荷哈希/文本/API base/错误/limit/目录离线容量） | 内容只支持 `xp_bonus`，活动窗口由运营显式写入 DB，无日程/脚本引擎；文本/ID 约束是首个切片范围，不含本地化/富文本 |
| 隔离与持久化 | `make server-check`（Go 竞态+vet）与空库全量 `go test -race -tags integration`（32.4 s，含 2 项 Phase 8 真实 PostgreSQL 测试：目录/角色/跨区票据握手/维护/公告与权限/幂等/审计/表锁回滚）；`make phase8-e2e` `realms` 场景（跨区 WS `ticket_invalid`、离线 2.47 s、维护重启保持） | 本机回环/单数据库容器验证；真实多主机网络分区、心跳误判、长时多区服负载与主备切换未测 |
| 运营事故演练 | `make phase8-e2e` `ops`：`opsadmin` 建号/负例、viewer/operator/admin 矩阵、维护阻断真实 `/enter`、验证/上限/冲突、审计/结算；代理丢弃已提交响应后同 `request_id` 返回 `200 replayed:true` 且仅一行；2.74 s 表锁令请求超时后 DB 无残留并可重试成功 | 运营 API/CLI 覆盖；无 Web 后台、审批/双人复核、网关限流与审计归档；真实反向代理/网络与数据库故障注入需预发演练 |
| 正常入口与活动公告 | `make phase8-e2e` `live`：真实 UI 两区服选择/切换/跨区空角色、欢迎活动条与公告、`+37`→`+25` 经验、紧急公告实时推送、结束横幅、SIGKILL/重启 434 ms 重连基线、9 张 960×540 截图、189 帧帧时 P50/P95/P99 0.050/0.071/0.142 s、峰值 185 calls/126,796 图元、静态内存 156,572,006 B；`client-check` 的入口/连接/HUD 烟测 | 软件渲染不代表真机帧时/发热/触控；峰值 185 draw calls 高于 160 稳态目标，列为后续优化；真机/小屏/刘海/软键盘、真实 WSS 与 5 位体验者按外部清单采集 |
| 发布恢复与容量 | `make phase8-e2e` `release`：v7 种子→v8 自动迁移 0.12 s、旧账号/角色/审计保留、重启幂等、`pg_dump` v7/v8 恢复后继续服务、schema v9 拒绝启动；`capacity`：两区服并发 25+25 会话/2 槽位共享 DB，Tick P95 9.704/9.838 ms、P99 11.273/11.419 ms、0 超时、下行 P95 58.59/59.72 KiB/s、RSS 24,164/25,064 KiB、隔离无泄漏 | 一次性本地 PostgreSQL 容器 + `pg_dump/psql` 演练，不替代生产 RPO/RTO、WAL/PITR、主备、灰度与 2 vCPU 目标主机容量；发布审批与回滚流程需运营演练 |
| 回归与归档 | 归档 `docs/reports/phase-8/`（`result.json`、五场景摘要、截图、回执、备份 SQL、原始日志、`phase8-check.log`）；`tools/development/phase8-check.sh` 汇总 Phase 0–8 无设备门禁 | 本地全量目标序列（`client-check`、`content-test`、`server-check`、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`、`realm-check`、`phase6-e2e`、`phase7-e2e`、`phase8-e2e`）分三段执行通过（约 12m13.5s，757 行日志/47 处 PASS；修复 Phase 5 realm-check 夹具维护状态重置以适配 Phase 8 持久维护语义；`persistence-check` 另以相同工作区重跑通过并归档独立日志：Go 集成 32.640 s、SIGKILL 恢复 440 ms、DB 暂停/所有权丢失 2,908 ms）；外部设备/运营/美术/产品签收见 [Phase 8 设备与人工验收清单](../reports/PHASE_8_DEVICE_CHECKLIST.md) |
