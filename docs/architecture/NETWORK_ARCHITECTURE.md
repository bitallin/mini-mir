# 联网与同步

Phase 1 的本地地图通过 `GET /world` 升级到 WebSocket。Godot 使用 WebSocketPeer，Go 使用 `github.com/coder/websocket` 1.8.15。协议使用带版本的 JSON 文本帧。本地进程监听回环地址，远程接入计划通过 HTTPS 认证和区服目录签发世界票据，再使用 WSS 连接。 [Godot WebSocketPeer](https://docs.godotengine.org/en/4.7/classes/class_websocketpeer.html) · [Coder WebSocket 1.8.15](https://github.com/coder/websocket/releases/tag/v1.8.15)

## 本地验证协议（Phase 1–4 基线）

Phase 5 起当前协议版本为 **2**，账号票据、角色名与稀疏战斗增量见下节；下表保留 Phase 1–4 的基线行为说明（其中 `protocol: 1` 为历史值，legacy 匿名令牌路径仍兼容）。

| 消息 | 已实现行为 |
| --- | --- |
| `hello` | 客户端提交 `protocol: 1`、由内容包读取的 `content_version`。首次创建附带随机 `creation_token`，未收到首次响应时沿用该令牌重试。连接成功后使用 `resume_token` |
| `welcome` | 返回 `realm_id`、`map_id`、`self_id`、`generation`、`bounds_m`、续接令牌和 `baseline`（本人及兴趣范围内玩家；正式地图基线包含战斗子视图、本人成长与兴趣范围内地面掉落但不含事件） |
| `move` | 连接代次内递增 `input_seq` 和 XZ 方向 `dx/dz`。Go 归一化斜向，以 4 m/s、20 Hz 更新，按内容地图的可行走区/阻挡体/动态怪物圆做轴滑动。最后收到的移动输入超过 300 ms 后失效 |
| `action` | 连接内递增 `action_seq`；`action:"attack"` 携带 `held` 布尔（`true` 置待发/按住，`false` 停止连击），`action:"target"` 携带 `target` 字符串（最多 64 字符，空串解除锁定）；Phase 4 增加 `action:"pickup"`（`drop_id` + `request_id`）与 `action:"equip"`/`"discard"`（`item_id` 行囊实例 ID）。字段组合严格校验，ID 限 64 字符的字母数字与 `._:-`。非单调序号忽略，未知动作/字段或非严格 JSON 拒绝连接 |
| `snapshot` | 10 Hz 状态包含实例 ID、Tick、已消费移动序列、当前可见玩家 ID 及位置（固定网格兴趣半径由地图内容 `interest_radius_m` 决定），以及正式地图的 `combat` 子视图与 `ack_action_seq`。PostgreSQL 模式额外提供本人已提交的 `checkpoint` 坐标和修订号 |
| `rejected` | 拒绝内容或协议不匹配、过期续接令牌等。旧连接尚活跃时返回 `session_active`，客户端等待后自动重试 |

Go 单写入者维护地图和会话。连接各有一格待发送快照，只保留最新完整状态；覆盖尚未发送的快照时，把其中未送达的事件合并进新快照，避免合并省流丢失确认或反馈。断开后观察者从下一次完整快照移除该玩家。原 Godot 进程持有续接令牌，进程内重连复用角色并递增连接代次。PostgreSQL 模式在服务进程重启或内存会话过期后读取角色和最后提交的位置，新实例从自己的连接代次重新计数。内存模式保留位置 30 秒。输入序列在每次连接后重置，由当前连接独占写入权。每帧消息上限 1 KiB，移动读入上限为每秒 40 条，地图等待队列有界。Godot 以服务器快照创建和移除角色，画面内对位置做平滑。旧测试地图的权威校验覆盖地图矩形边界；正式地图 `map.nightfall_ashroad` 校验编译的可行走区/阻挡体、动态怪物圆与 96 × 72 m 边界。

PostgreSQL 保存角色 ID 和续接令牌 SHA-256 摘要，并在同一检查点事务中保存角色战斗状态、成长进度与按地图聚合的怪物/地面掉落状态（Schema v3，含 `pickup_claims` 领取唯一约束）。活跃角色按检查点间隔排队写入，战斗/成长/掉落变化使用版本号标脏并按 20 Tick 节流，停止或断线时尽快排队。保存成功后客户端看到对应的 `checkpoint` 修订号。数据库写入短暂失败且持锁连接仍有效时，队列保留待写入请求并重试，角色继续移动/战斗时最新状态保持在内存中；拾取在途时其他检查点暂不覆盖地面掉落，失败回滚内存预留并恢复掉落，该角色更早在途检查点终态失败时也释放预留（`pickup_claims` 约束冲突按终态拒绝而非重试）。持锁连接失效时，服务停止世界运行。服务进程中止后从最后提交的检查点恢复角色位置、战斗状态、成长进度与地面掉落，地图无玩家时暂停战斗推进与归属倒计时直到重新接入；启动恢复拒绝非法行囊实例/掉落/归属人 ID、超过上限的地面掉落、失效归属 Tick 组合与重复领取记录，并在全部校验通过后才写入掉落状态。当前令牌属于本机技术验证，客户端进程重启后的身份恢复由后续账号系统处理。

收到 SIGTERM 或 SIGINT 时，服务停止接入并冻结世界，取消现有连接；检查点线程继续完成在途操作，再保存冻结时的最新位置。成功提交后才释放数据库所有权并以成功状态退出。遇到不可恢复的写入冲突、所有权丢失或 10 秒停机期限，服务以失败状态退出，无法保证未提交位置落盘；SIGKILL 或崩溃仍恢复到最后提交的检查点。

后台写入目前只有一个消费者：队首写入反复失败时，其他角色的写入也必须等待，故障解除后才会追上最新位置。数据库整体不可用导致所有权连接失效时，进程会退出，必须由外部进程管理器或操作者在数据库恢复后重新启动；尚未提供自动拉起、队列指标和告警。受控网络与数据库故障试验的方法、样本和边界见 [Phase 1 评审](../reports/PHASE_1_REVIEW.md#受控弱网与数据库故障)。

## Phase 3 战斗切片协议（2026-12-19）

战斗沿用同一条 WebSocket、同一世界实例和同一 20 Hz Tick，不新增并行状态服务或事件通道：

- `welcome.map_id` 让客户端选择正式地图舞台；旧测试地图无 `combat` 字段时保持原路径。
- 上行 `action` 表达按住状态、目标选择与顺序，不携带伤害或坐标：`action:"attack"` 必带 `held` 且不带 `target`，`action:"target"` 必带 `target` 且不带 `held`。服务端校验目标存活且在 7.5 m `target_select_range_m` 内，否则清空并随快照回传；`target` 在 `combat.players[]` 出现。服务端按连接重置 `action_seq`；重连重绑角色时清除按住/待发攻击，保留有效锁定目标。
- 下行 `snapshot.combat` 为观察者裁剪后的视图：`players` 与 `players` 位置集合一一对应，字段为 `id/hp/max_hp/alive/target/swing/aim_x/aim_z/respawn`；`monsters` 为 8 m 兴趣半径内的 `id/template/x/z/hp/max_hp/state/warning/aim_x/aim_z/target/respawn`（离开视野即从数组移除，客户端释放节点）；`events` 只包含该观察者游标之后且与兴趣范围相关的事件（源/目标为本人或在半径内），基线不含事件。
- 事件字段 `seq/tick/kind/source/target/amount/x/z/aim_x/aim_z`，`kind` 属于 `swing, hit, miss, denied, telegraph, hurt, dodge, death, respawn`。`seq` 在实例内单调递增，缓冲上限 128（超出保留最新 64）；客户端按 `seq` 去重并重置游标仅发生在基线重建。
- 客户端严格校验战斗视图：可见位置必须全部有战斗状态、血量范围合法、怪物状态属于 `idle/chase/windup/recover/return/dead`、事件序号为正且坐标有限；`combat` 出现后的后续快照缺失该字段视为无效帧。`welcome.baseline` 无效则拒绝加入。
- 已知边界：战斗事件寄宿在快照内随 10 Hz 发送，尚无独立 `event` 消息、增量基线确认或事件重放；跨进程重启以新基线恢复已提交生命/目标/怪物状态，不重放旧事件。客户端自身位置仍不做预测回滚，只平滑权威快照。

## Phase 4 成长切片协议（2026-12-20）

成长沿用同一条 WebSocket、同一地图实例与 `combat` 子视图，不新增消息类型或并行状态服务：

- 上行 `action` 扩展：`action:"pickup"` 必带 `drop_id` 与客户端生成的 32 位十六进制 `request_id`，不带 `held`/`target`/`item_id`；`action:"equip"` 与 `action:"discard"` 必带 `item_id`（行囊实例 ID，如 `starter` 或 `drop.1`），不带其他动作字段。服务端按连接重置 `action_seq`；重连后客户端以新序号重发未确认的同一 `request_id`。
- 下行快照：`combat.players[]` 与可见位置玩家一一对应，每人新增 `growth:{level,xp,xp_next,attack,equipped,bag:[{id,item}]}`（等级上限时 `xp_next=0` 且 `xp=0`，未满级时 `xp<xp_next`）；`combat.drops[]` 仅包含观察者 8 m 兴趣半径内掉落 `{id,item,x,z,owner?}`，按 ID 排序，归属到期后省略 `owner`。基线同样包含成长与掉落。
- 事件扩展：新增 `kind` `xp`（`amount`）、`loot`（`source` 怪物、`target` 击杀者、`item`、`drop`）、`pickup`（`source` 玩家、`item`、`drop`、`request`）、`equip`（`item`、`drop` 实例 ID）、`discard`、`levelup`（`level`）；`denied` 增加 `reason` 与对应 `drop`/`request`。`denied` 仅发送给当事玩家；其余事件沿用源/目标为本人或 8 m 兴趣范围内（±1 m）的裁剪与 `seq` 游标去重。
- 拾取语义：同一 `request_id` 已提交时重发原 `pickup` 确认而不重复入包；该请求仍在途未提交时同键重试不提前确认，仅在提交后发一次；同键不同 `drop_id` 返回 `denied.reason=request_conflict`；玩家已有在途拾取时不同请求返回 `busy`。校验失败返回 `too_far`/`not_owner`/`bag_full`/`drop_gone`/`dead`；装备/丢弃失败返回 `not_owned`/`protected`/`equipped`/`dead`。`pickup` 事件只在 PostgreSQL 事务提交后发出（内存模式在预留成功同 Tick 发出）；提交失败或该角色更早在途检查点终态失败均回滚预留并恢复掉落；客户端以 `request` 匹配并清除待确认状态，8 秒无响应自动清理。
- 客户端严格校验成长与掉落：`level 1–1000`、`xp/xp_next ≥ 0`、`attack ≥ 1`、`xp_next=0` 时 `xp=0`、未满级时 `xp<xp_next`、`equipped` 必须属于 `bag`、`bag` 1–64 项且每项 ID/物品非空不重复（长度 ≤64）、同一快照所有玩家要么都带 `growth` 要么都不带；玩家 `alive` 必须为布尔且与 `hp>0` 一致；`drops` 仅在有成长字段时允许，ID/物品非空且 ID 唯一、坐标有限、`owner` 为 ≤64 字符字符串；事件 `kind` 必须属于 15 种已知类型，`item/drop/request/reason` 长度 ≤64；非法基线或快照拒绝连接/断开。单连接快照被覆盖时保留未送达事件。
- 已知边界：经济操作仅支持当前单地图单角色；`pickup` 确认与 `equip`/`discard` 结果仍随 10 Hz 快照事件下发，无独立经济回执查询接口（领取记录只保留最近 16 条）；快照合并保留未送达事件，但跨进程重启或断线重连仍以新基线恢复进度与掉落，不重放旧事件。

## Phase 5 同服在线协议（2026-12-20）

账号归属与多实例路由仍复用同一条 WebSocket 与版本化 JSON，不新增实时消息类型：

- **HTTP 接入与票据**：`GET /api/v1/realms`、`POST /api/v1/accounts`、`POST /api/v1/auth/login`、`POST /api/v1/auth/logout`、`GET/POST /api/v1/characters`、`POST /api/v1/characters/{id}/enter`。除注册/登录/目录外需要 `Authorization: Bearer <session>`；错误体统一为 `{"error":{"code","message"}}`。`enter` 在区服 `open`、归属有效、容量可用时签发 30 s 世界票据并返回 `ticket`、`expires_at`、`expires_in_s`、`realm_id`、`map_id`、`instance_slot`、`ws_path:"/world?slot=N"` 与 `character` 摘要；维护区服返回 `503 realm_closed`，容量满返回 `503 realm_full`，跨账号角色返回 `404 character_not_found`。
- **`hello`（协议 2）**：`ticket` 与 `creation_token`/`resume_token` 互斥；票据模式提交服务端签发的短期票据明文，服务端按 SHA-256 校验区服/地图/槽位/过期时间并加载账号角色；legacy 匿名创建/续接仍用于旧地图与回归。协议或内容版本不匹配、票据无效/过期分别返回 `protocol_mismatch`/`content_mismatch`/`ticket_invalid`；同一角色已有活跃连接返回 `session_active`。
- **`welcome`（协议 2）**：增加可选 `character_name`、`instance_slot`；票据模式不返回 `resume_token`（为空省略），`realm_id` 来自服务端配置，`baseline` 为该连接首帧完整快照（含全部可见玩家状态、兴趣内怪物/掉落、本人完整成长，不含事件）。
- **快照与增量**：`players[]` 位置条目增加可选 `name`；`combat.players[]` 在基线和玩家首次进入观察者视野时给出完整战斗状态，本人 `growth` 为完整成长对象，其他玩家只给公开摘要 `{"level":1,"item":"..."}`；后续常规快照只携带新建或状态指纹变化的玩家条目（`combat.players` 可为空数组），客户端按当前可见位置合并并移除离开视野玩家。`monsters`/`drops` 仍为当前兴趣范围完整列表；`events` 仍为观察者游标后的增量事件。连接待发快照被新快照覆盖时，服务端把旧快照的玩家增量与事件合并进新快照（同 ID 取新值，已离开视野的旧增量不合并），保证合并省流不丢反馈或战斗状态。
- **槽位与指标**：`/world?slot=N` 选择同一区服进程内的地图槽位；`/metrics` 返回合并后的 Tick 分位数、检查点队列/保存/总耗时与 `instances[]` 每槽位会话数/Tick/检查点。服务器以 `-instances`、`-realm-id`、`-realm-name`、`-realm-status` 配置区服和槽位数。
- **客户端行为**：`WorldConnection` 以 `WAITING_TICKET`/`ticket_required` 请求票据；`OnlineWorld` 调 `enter_character` 刷新 30 s 票据并注入 `provide_ticket`，过期/拒绝时重签，`session_active`/容量/时延错误自动重试，客户端重启后重新登录同一账号角色恢复位置、等级、行囊与装备。
- **持久化 Schema v4**：`accounts`/`account_sessions`/`world_tickets` 保存哈希凭证/会话/票据；`characters` 增加 `account_id`、`name`、`name_key`、`created_at` 与区服内名称唯一索引；`world_ownership`/`world_combat_state`/`world_drop_state` 主键加入 `instance_slot`。检查点事务、所有权代次与修订号规则不变。
- **边界**：票据是可复用短期承载令牌，数据库只存哈希；尚未接入 WSS 强制/设备绑定/票据轮换速率限制、跨区服或独立认证服务。增量快照依赖当前连接内的基线缓存，重连/重启通过新基线恢复，不重放旧事件；不支持客户端确认序列或事件重放游标跨连接延续。

## Phase 6 任务与自动化协议（2026-12-21）

任务、NPC 交互、战技与自动战斗继续复用同一条 WebSocket、同一协议版本 **2**、同一地图实例与 `combat` 子视图，只增加可选字段，不新增消息类型或并行状态服务：

- **上行 `action` 加法字段**：`action:"skill"` 必带 `skill_id`；`action:"interact"` 必带 `npc_id`；`action:"auto"` 必带 `enabled` 布尔。三者与既有动作严格互斥字段（`skill`/`interact`/`auto` 不得混带 `held`/`target`/`item_id`/`drop_id`/`request_id`，既有动作也不得携带新字段）；ID 限 ≤64 字符的字母数字与 `._:-`；按连接单调 `action_seq`，`auto` 重复开关幂等，未知动作/字段组合拒绝连接。自动开关为在线会话状态，重连/重启后基线始终关闭。
- **下行快照**：`combat.players[]` 增加可选 `skill`（当前施放中的战技 ID，所有观察者可见，未施放省略）；本人条目额外携带 `skill_cd`（当前冷却 Tick，0–100000）、`auto`（在线自动开关布尔）与 `quest:{id,status,progress?}`（`status` 为 `available/active/completed`；`progress` 1–8 个非负整数数组，`available` 不携带，进行中/完成必携带）；他人条目沿用稀疏增量与公开 `{level,item}` 摘要。客户端严格校验这些字段类型/范围/长度及 `quest` 状态-进度组合；WELCOME/重启基线 `auto=false`、`skill_cd=0`、施放中 `skill` 清空。
- **事件扩展**：`combat.events` 新增 `skill_swing`（`skill` 战技 ID、`amount` 为伤害、`target` 可为空或自动锁定怪物，沿 `seq` 游标与兴趣裁剪）、`talk`（`source` 玩家、`target` NPC、`quest`、`reason=accepted/progress/completed/done`、`amount` 仅 `completed` 携带 XP 奖励）、`auto`（`source` 玩家、`reason=enabled/disabled/manual/dead`）；现有事件字段 `reason/skill/quest` 限长 ≤64。安全区战技拒绝沿用空 `reason`（客户端文案“营地内无法战斗”），其余拒绝原因新增 `cooldown`/`casting`/`unknown_skill`/`unknown_npc` 与既有 `dead`/`too_far`。
- **拾取重复确认**：既有 `pickup` 事件在相同 `request_id` 已提交后的重试确认上显式携带 `reason:"duplicate"`，首次确认省略 `reason`；客户端据此只显示“行囊已确认”与 `ui.tap`，不因首次确认前快照已包含入包物品而误判。
- **持久化与语义**：Schema v5 在 `characters` 与 `position_checkpoints` 增加 `quest_state JSONB`，随既有受所有权/修订/幂等保护的事务原子提交；Schema v6 为 `pickup_claims` 增加 `instance_slot` 并重铸 `(realm, instance_slot, character_id, request_id)` 主键与 `(realm, instance_slot, map_id, drop_id)` 唯一约束，修复多槽位同 `drop.N` 碰撞。自动战斗不持久化，死亡/手动动作/断线/重启后关闭；客户端 `WorldConnection` 增加技能/交互/自动动作请求与待发送队列、快照/事件严格解析，`CombatStage` 从内容加载 NPC/任务并驱动对话、任务追踪、战技与自动反馈。
- **资源观测与边界**：64 账号会话×3 槽位密集自动堆叠（每图 16–24 人全部自动战斗，观察者平均可见 22 名活跃玩家）实测快照均值 6,627.7 B/10 Hz 帧、下行 P50/P95 约 69.6/70.5 KiB/s，超过正常兴趣 20 KiB/s 目标；快照均值分解为顶层玩家位置约 2,460 B、稀疏 `combat.players` 约 2,746 B、怪物约 649 B、事件约 520 B、掉落约 12 B、其它约 242 B。`worldload` 已输出该分解与自动事件计数供后续评估短会话 ID、坐标/朝向量化、位置/状态降频或合并、二进制/压缩协议；Phase 5 环线正常密度门禁继续断言 ≤20 KiB/s，不因密集压力放宽。

## Phase 7 地图扩展与对抗协议（2026-12-21）

继续使用协议版本 **2**、同一 WebSocket 与 `combat` 子视图，仅以可选字段加法扩展；所有新字段沿用严格解码与客户端长度/类型/枚举校验，畸形输入关闭连接。

- **传送**：上行 `action:"portal"` 必带 `portal_id`（`portal.*`，≤64，允许字符 `._:-`），与其他动作字段互斥；服务端校验存活、未知门、距离/半径、施法/拾取/决斗中、等级门槛、安全区/地图槽位可用（`denied.reason` 覆盖 `unknown_portal`、`level_too_low`、`too_far`、`casting`、`duel_active`、`busy`、`world_full`/`realm_full`、`portal_unavailable`）。提交成功后服务端发送顶层 `{"type":"transfer","map_id":"map.…","portal":"portal.…"}` 并以正常关闭原因 `transfer` 断开源连接；客户端清除旧票据/待发动作，以账号 `/enter` 新票据重连（`ws_path` 含 `map=`）。提交前中断无通知，新票据仍指回源图，客户端按源图恢复；`ticket_invalid` 在取票竞态中回到重试。
- **决斗**：上行 `action:"duel"` 必带 `target`（在线角色 ID 或空串表示取消/拒绝/认输，≤64），与 `portal`/`skill`/`auto` 等字段互斥；服务端校验自我邀请、目标离线/倒地、决斗中、安全区等并回 `denied.reason`（`invalid_target`、`duel_active`、`safe_zone`、`dead` 等）。`combat.events` 增加 `kind:"duel"`（`source`/`target` 与 `reason=requested/started/declined/cancelled/finished`）；`combat.players[]` 增加可选 `duel` 对手角色 ID（无决斗省略），对观察者可见；安全区内对手免疫 PvP 命中。
- **事件与快照**：`combat.events` 增加 `kind:"enrage"`（`source` 为 BOSS 实体 ID，生命首次跨过半血阈值发出一次）；既有 `death`/`loot`/`pickup`/`denied` 复用；`monsters[]` 沿用既有字段（含 `template`/`state`/`warning`）；史诗掉落通过既有 `drops[]` 的 `item` 与空 `owner` 暴露给所有观察者。客户端不因新增事件/字段改变基线+增量合并语义。
- **持久化与审计**：Schema v7（`migrations/007_maps_audit.sql`）为 `position_checkpoints` 增加可空 `map_id` 并回填，新增 `settlement_audit` 表保存 `transfer`/`boss_kill`/`duel` 结算（`kind`、主体/目标、胜败者、掉落/物品、`detail JSONB`、地图/槽位、时间）；转图时检查点事务更新角色地图/位置、清空源图 `combat_state` 并在同一事务写审计，提交后旧源图围栏拒绝继续写入。角色票据读取按 `map_id` 定位，保证重启/重连从目标地图槽位恢复。
- **观测**：`GET /metrics` 维度不变，仍按地图槽位/会话/检查点统计；`tools/phase7/check.py` 的 `journey`/`arena` 记录实际快照字节、会话、Tick 与检查点指标；本地两地图 2 客户端 BOSS/决斗 39.6 s 场景未替代多客户端同屏或双图压力测试。

## Phase 8 区服目录、公告与活动协议（2026-12-21）

- **区服目录**：`GET /api/v1/realms` 返回 `id/display_name/status/players_online/max_players_per_map/map_instances/capacity_sessions/api_base/map_id/content_version/max_characters_per_account`；`status` 由心跳与运营状态推导 `open|maintenance|offline`；无库本地模式返回合成目录。`GET /api/v1/realms/{realm}/announcements` 公开只读返回活跃公告。
- **欢迎基线 `bulletin`（协议 2 加法）**：`welcome` 增加可选 `bulletin:{announcements:[{id,text,kind}],events:[{id,display_name,summary,remaining_s,xp_bonus_percent}]}`，最多 3 条公告/4 个活动；旧服务端无字段按空基类处理。`remaining_s` 为整数秒（0–86400，服务端向上取整），活动加成 1–200；客户端 `_parse_bulletin` 严格拒绝畸形/重复/超长/越界并发出 `bulletin_received`，网络拒绝重置状态。
- **在线推送**：服务端仅在欢迎基线与内容变化时发送顶层 `{"type":"bulletin","announcements":[...],"events":[...]}`（不携带 `bulletin` 包裹键）；内容来自 500 ms 异步 DB feed 轮询，经每槽位命令队列在实例线程应用并按指纹去重；活动本地到期在 Tick 内移除并广播；公告/活动不进 `snapshot` 与 10 Hz 字节预算。无离线推送/已读回执/跨区广播。
- **运营 HTTP API**：`/api/v1/ops/auth/login|logout`（Bearer 会话 12 h）、`/api/v1/ops/realms`、`GET /api/v1/ops/realms/{realm}/state|audit|settlements`、`POST /api/v1/ops/realms/{realm}/announcements`、`POST .../announcements/{id}/revoke`、`POST .../events/{event}/start|stop`、`POST .../status`。请求 JSON 带 `request_id`（8–64 安全字符）、公告 `text/kind/duration_s`、活动 `duration_s`、状态 `status`；响应包含 `replayed` 布尔值；错误统一 `{"error":{"code","message"}}`，区分 400 校验、401 会话、403 角色/区服授权、404 资源、409 冲突（`announcement_limit/event_active/event_inactive/announcement_revoked/request_reused`）、503 存储不可用。
- **持久化**：Schema v8（`migrations/008_realms_ops.sql`）新增多区服与运营/公告/活动/幂等/审计表；运营变更事务锁区服行，同事务写 `ops_requests` 结果与 `ops_audit`，失败/超时回滚可重试；审计查询倒序支持 limit 1–200；结算查询按 kind 过滤。协议仍为 2，仅增加上述加法字段。

## 后续协议与演进

| 消息 | 初始化字段与职责 |
| --- | --- |
| `hello` / `join` | 协议主版本、内容版本、服务端签发的短期世界票据。响应返回区服、实例、会话代次及完整基线 |
| `move` | 会话内递增 `input_seq` 与归一化二维方向。服务端按自身 Tick、速度、碰撞、状态更新坐标 |
| `action` | 序列号、实体目标与经济变更的 `request_id`。Phase 3 已实现连接内 `action_seq`、`attack` 按住状态与 `target` 锁定；Phase 4 已接入 `pickup`（`drop_id`+`request_id`）、`equip`/`discard`（`item_id`）与幂等领取记录。服务端从已认证会话读取操作人 |
| `snapshot` | `instance_id`、`server_tick`、快照序列、基线序列、已处理输入/动作序列、权威状态及 Phase 3/4 观察者裁剪战斗子视图（含成长与地面掉落） |
| `event` | 实例内单调事件序列与唯一事件 ID。Phase 3 暂将事件随快照 `combat.events` 下发，按观察者游标增量；拆分为独立消息/订阅留待带宽或可靠性需要时评估 |
| `resume` | 新票据和客户端已消费位置。重新绑定后发送完整快照，持久化命令按原操作键查询或重试 |

初始假设为 20 Hz 权威 Tick、10 Hz 快照，本人插值缓冲从 100 ms 开始测量。接入写入有界命令队列，实例处理当前代次的输入。服务端序列化状态后由连接写协程发送，Tick 的数据路径避开磁盘 I/O 和套接字阻塞。快照在发送前仅保留最新可用完整状态或基于已知基线的增量。可靠事件使用有限队列、有序序列与接收方去重。慢连接发生积压时记录指标并断开，重连用新基线恢复。重要经济结果可按操作键查询，退休实例的旧表现事件由客户端丢弃。

首个技术试验先实现小场景完整快照。然后按客户端压测增加固定网格兴趣管理、附近关键实体与区域重要事件订阅。增量依赖客户端明确确认的基线。进入订阅时发创建及状态，离开时发移除。客户端用本地预测和输入重放修正自身位置，其他角色插值并限制外推时间。连接中断超过移动输入有效期时服务端保持角色停止。重连签发新代次，旧连接及延迟异步响应不能继续控制该角色。

2026-12-16 起测试世界按地图内容 `interest_radius_m`（旧测试地图与正式地图均为 8 m）过滤可见集合：格宽等于半径的固定网格在每次快照时重建，查询 3×3 邻格并按欧氏距离筛选，`welcome.baseline` 与周期快照相同；进入/离开视野依靠子集快照中玩家人数的出现与缺席，客户端现有创建/移除逻辑无需改协议。当前玩家可见集合仍按完整子集下发；Phase 3 起正式地图在同一快照中附带按观察者裁剪的 `combat` 子视图与增量事件游标，Phase 4 在同一子视图内增加 `growth` 与 `drops`，尚未实现玩家位置/掉落的增量基线或独立事件订阅。

边界要求覆盖版本不匹配、消息超限、过期会话、非法目标、跨区服请求、重复与乱序输入、断线后错误预测。接入层限制连接、消息尺寸和命令率。服务端验证字段、身份、范围、所有权和冷却。客户端遇到未知协议主版本走更新提示。

WebSocket 的 TCP 有序交付在丢包时会延迟后续状态。用同一套命令轨迹在 RTT 量级 40、150、300 ms，丢包 0、1%、3% 时测量输入确认、p95 延迟、位置修正与队列水位。若代表性弱网在合并快照、降流量及插值调优后仍持续超出 [预算](../standards/PERFORMANCE_BUDGET.md)，用相同场景试验 ENet 或其他支持不可靠状态通道的传输，业务命令与状态接口保持稳定。

## 多槽装备与词缀协议扩展（协议 2 加法，2026-12-23）

- **成长快照（本人）**：`combat.players[].growth` 在既有 `level/xp/xp_next/attack/equipped/bag` 上增加 `defense`、`max_hp`（旧服务端缺省按 0 兼容）与 `equipment:{slot:instance_id}`（11 槽键：`weapon/helmet/armor/necklace/bracelet_1/bracelet_2/ring_1/ring_2/belt/boots/medal`）；`equipped` 继续表示武器槽实例 ID，旧存档/旧快照无 `equipment` 时由客户端按 `weapon=equipped` 推导，服务端恢复旧档同理。`bag[]` 实例增加可选 `affixes:[{id,stat,value}]`（≤4、stat ∈ `attack/defense/max_hp`、value 1–100、同实例 id 不重复）与 `perfect:bool`（无词缀时不得为 true）。
- **公开摘要（他人）**：`growth` 保持 `{level,item,gear?}`；`item` 为武器定义 ID，`gear` 为槽位→物品定义 ID 映射（≤64 字符/项），仍不包含行囊、详细属性、词缀或经验。
- **动作**：`equip`/`unequip` 支持可选 `slot`（仅这两个动作允许，其他动作带 `slot` 整包拒绝）；`equip` 校验等级（`level_too_low`）、槽位类别（`wrong_slot`）、持有（`not_owned`）；`unequip` 校验持有与已穿戴（`not_equipped`）。丢弃/交易保护已穿戴实例（`equipped`）。
- **事件**：`equip`/`unequip` 增加 `slot`；`talk`（`reason="supplied"`）增加 `items:[item_id...]`（补给定义 ID 列表，≤16）。`denied` 新增 `wrong_slot`/`not_equipped` 文案。
- **校验与兼容**：客户端 `world_connection.gd` 对槽位键/实例唯一性/`weapon==equipped`/词缀范围与重复/摘要 gear 键值严格校验，失败整包拒绝且不污染状态；旧协议快照与旧单武器存档继续可用。

## 背包系统协议扩展（协议 2 加法，2026-12-23）

复用既有 WebSocket、协议版本 2、20 Hz 权威 Tick 与 `combat` 子视图；所有新字段可选并经严格解码/互斥校验，畸形输入关闭连接。经济写入仍随 PostgreSQL 检查点事务提交（Schema v8 无迁移，状态在 `progress_state` JSONB）。

- **成长快照（本人）**：`combat.players[].growth` 新增 `currencies`（当前配置货币，`gold`/`moon_essence`，缺省按 0 归一化）与 `bag_capacity`（200–400 范围校验）；`bag[]` 实例子段 `count`（1..`stack_max`，装备为 1）、`locked`、`new`、`enhance`（0..15）沿用加法、缺省时客户端归一化为 `false/0/1`；容量与条目数严格校验，旧快照缺失时按初始 200/旧默认值兼容。
- **动作（`action` + `action_seq`）**：
  - `use`：`item_id` + `request_id`，互斥其他字段；消耗品/特殊物品按定义回血或加经验，满血/满级/锁定/不可使用拒绝，扣减所在堆叠并记录 ops。
  - `lock`：`item_id` + `locked` 布尔；`seen`：`item_id`（清除 `new`）；`sort`：无附加字段（一键整理合并未锁定堆叠并规范排序）；三者不入幂等 ops。
  - `split`：`item_id` + `request_id` + `count`（1–999，且 `< 当前数量`）；生成 `bag.N` 新实例并记录 ops。
  - `salvage`：`request_id` + `items`（1–200 个互不重复合法实例 ID）+ 可选 `include_perfect` 布尔；单件/批量同一动作，极点保护默认拒绝并要求显式确认。
  - `expand`：`request_id`，按配置 `bag_expand` 扣金币并增加容量（步长 20，上限 300）。
  - `enhance`：`item_id` + `request_id`，按等阶上限与配置成本扣金币/材料并提升 `enhance`，只放大非零基础属性。
  - `discard`：既有动作扩展可选 `count`（1–999）；缺省丢弃整堆，UI 当前整堆两步确认（部分丢弃先拆分）。
- **幂等与重放**：`use/split/salvage/expand/enhance` 的 `request_id` 与操作载荷哈希写入 `progress_state.inventory_ops`（上限 32 条，记录 `op/item/drop/count/gold/moon_essence/capacity/enhance/items`）；同键同载荷重放原结果事件并带 `reason:"duplicate"`（客户端不重复播放浮字/音效），同键异载荷返回 `denied.reason:"request_conflict"`。客户端 `WorldConnection` 的 pending/inflight 同签名动作（动作 + 实例 + 条数 + 选中项等）在本地即拒绝，防双击/连点重复发送。
- **事件**：`combat.events` 新增 `use/lock/seen/split/sort/salvage/expand/enhance`，沿用 `seq` 游标与观察者裁剪，并加法携带 `count/gold/moon_essence/capacity/enhance/items/drop/item` 与 `reason`（`locked/unlocked/duplicate` 等）；`denied.reason` 扩展 `full_hp/locked/not_equipment/not_stackable/invalid_count/invalid_items/invalid_request/perfect_protected/not_enhanceable/enhance_cap/insufficient_gold/insufficient_currency/insufficient_items/max_capacity/max_level/salvage_unavailable/not_consumable`。
- **权威校验与兼容**：回收校验存活/持有/非初始/未穿戴/未锁定/极品策略、产出与模拟材料入包容量，任一失败整体拒绝不改状态；使用/拆分/整理/扩容/强化同样先校验再原子更新进度并记录 ops；`exportProgress`/`restoreProgress` 校验容量、堆叠数量、词缀/极品、强化、货币、ops 日志与引用，并修复导出深拷贝保留堆叠/锁定/新标记/强化字段。旧档缺失字段归一化兼容，旧快照/旧客户端保持可解析；真机触控与既有首屏帧时预算见评审证据。

## 角色系统协议扩展（协议 2 加法，2026-12-23）

复用既有 WebSocket、协议版本 2、20 Hz 权威 Tick 与 `combat` 子视图；所有新字段均可选并经严格类型/范围/引用校验，畸形快照、事件或动作整包拒绝并关闭连接；旧动作携带新增动作字段同样整包拒绝。角色进度写入仍随 PostgreSQL 检查点事务提交（Schema v8 无迁移，状态在 `characters.progress_state` / `combat_state` JSONB）。

- **成长快照（本人）**：`combat.players[].growth` 新增或扩展 `stats`（全部有效属性键，含派生 `damage_reduction`，缺省按规则归一化）、`breakdown`（`stat → 来源 → 数值`，来源为 `base/level/equip/enhance/affix/set/passive/talent/buff/guild`）、`appearance`（槽位→最终外显定义，已应用幻化与显示开关）、`skills`（`skill_id → 等级`，1..max）、`skill_points`、`quickbar`（固定 4 槽，空串或已学习主动技能，不重复）、`titles`（已解锁集合）与 `title`（当前佩戴）、`talents`（`talent_id → 层级`）、`talent_points` / `talent_points_total`、`fashion`（槽位→已拥有装备定义 ID）与 `fashion_show`、`guild`、`pk_mode`（`peace/free`）/`pk_value`、`artifact`、`max_mp`；`attack/defense/max_hp` 继续透传统一属性结果。客户端严格校验映射键值、长度与条目数。
- **战斗快照**：`combat.players[]` 新增 `mp` / `max_mp`、`skill_cds`（技能 ID→剩余 Tick）、`buffs`（列表，每项含 ID/名称/类别/描述/图标/剩余与总 Tick，列表长度与唯一性校验）、`artifact_cd`（神器中冷却剩余 Tick）；保留既有 `skill/skill_id/skill_name/self_skill_cd` 兼容字段。观察者裁剪不变，他人 `growth` 摘要仅新增 `title/guild/pk_mode`，`gear` 使用服务端解析后的 `appearance`（幻化后外显，不泄露行囊与详细属性）。
- **动作（`action` + `action_seq`）**：
  - `learn_skill` / `upgrade_skill`：`skill_id`，学习消耗 1 技能点（部分技能需金币）并检查等级门；升级按内容成本递增并检查等级/金币/点数上限。
  - `assign_skill`：`skill_id`（空串清空目标槽）+ `slot`（`"0"`–`"3"`）；禁止装配被动、未学习技能或重复配置，清空/移动由服务端规范化。
  - `select_title`：`title_id`；必须已解锁且存在。`learn_talent`：`talent_id`，检查前置节点与可用点数。`reset_talent`：无附加字段，金币 80 两步确认后清空全部天赋并返还点数。
  - `fashion`：`slot` + `item_id`（空串清除该槽幻化），要求物品定义存在、已拥有且类别匹配槽位；`fashion_show`：`enabled` 布尔。
  - `guild`：`guild_id`（空串退出），加入需位于安全区且盟约存在，退出不受限。`pk`：`enabled` 布尔（`true` 自由纷争 / `false` 和平）；`artifact`：`artifact_id`（空串卸下），需满足解锁条件。
- **事件**：`combat.events` 新增 `buff`（`buff`、`duration_ticks`、`reason`）、`heal`（`amount`、`source`、`target`）、`skill_learn`/`skill_upgrade`（`skill`、`level`、`reason`）、`skill_assign`（`skill`、`slot`、`reason`）、`title`（`title`、`reason`：`unlocked/selected`）、`talent`（`talent`、`rank`、`points`、`gold`、`reason`：`learned/reset`）、`fashion`（`slot`、`item`、`reason`：`applied/cleared`）、`fashion_show`（`enabled`）、`guild`（`guild`、`item` 旧盟约、`reason`：`joined/left`）、`pk`（`mode`、`pk_value`、`reason`）、`artifact`（`artifact`、`reason`：`equipped/unequipped`）；既有 `hit`/`skill_swing` 等沿用并按需携带 `crit`。全部事件继续沿用 `seq` 游标、观察者裁剪与客户端去重。
- **拒绝与边界**：`denied.reason` 扩展 `dead/unknown_skill/already_learned/level_too_low/insufficient_points/insufficient_gold/not_learned/max_level/invalid_slot/passive_skill/casting/cooldown/not_enough_mana/unknown_title/title_locked/unknown_talent/prerequisite/no_talents/unknown_guild/not_in_safe_zone/unknown_artifact/not_owned/wrong_slot/unknown_action` 等；动作校验在实例单写入者 Tick 内原子执行，任何失败不改技能、点数、金币或装备状态。
- **权威结算与持久化**：服务端 `character.go` 是唯一属性/公式来源：攻击/防御/生命/魔法/23 属性键、`damage_reduction = round(100×防御/(100+防御))`、暴击、元素抗性、PvE/PvP 增减伤、冷却缩减（最低 10 Tick）、攻速挥击 Tick、移速、吸血与经验加成均在 Tick 与伤害结算中生效；魔法每 20 Tick +2，Buff/Debuff 每 Tick 递减并按同名刷新/死亡清除。`progress_state` 保存技能/快捷栏/称号/天赋/时装/行会/PK/神器，`combat_state` 保存当前魔法、Buff 剩余 Tick、神器冷却与技能冷却；恢复时 `restoreCharacterState` 严格校验范围、引用、前置与解锁条件并静默归一化旧档缺失字段；在线升级/任务完成时和解称号并在新解锁时广播 `title` 事件。`WorldConnection` 对快照/事件严格校验并按动作类别维护本地队列（拒绝 pending 同签名重复提交），断线重连或进程重启后以服务端完整快照恢复面板与 HUD 状态。详见 [角色设计](../design/features/character/design.md)、[ADR-015](../decisions/README.md) 与 [角色面板验收](../reports/CHARACTER_PANEL.md)。

## 战士职业技能体系协议扩展（协议 2 加法，2026-12-24）

复用既有 WebSocket、协议版本 2、20 Hz 权威 Tick、10 Hz 快照与 `combat` 子视图；不新增动作类型与数据库表/迁移。所有新字段可选并经严格类型/范围/引用校验，畸形快照、事件或动作整包拒绝并关闭连接。

- **动作**：主动/开关/增益/附刃/冲撞技能全部复用既有 `skill` 动作（`skill_id`），沿用服务端已学/冷却/魔法/安全区/眩晕/施放中拒绝；开关技能可在安全区切换，不消耗魔法、无冷却。
- **成长快照（本人）**：`combat.players[].growth` 增加 `toggles`（对象，最多 16 项，键为已学习开关技能 ID 且长度 `1..64`，值为布尔，仅保留 `true` 项；旧快照缺省为空对象）；客户端 `WorldConnection._accept_growth` 对非 Dictionary、超 16 项、空/超长键、非 bool 值整包拒绝（`world_connection_smoke.gd` 覆盖 6 类畸形）。开关状态写入 `progress_state.toggles`，离线/重启/跨图保留；限时 Buff（含烈焰附刃/眩晕）继续随 `combat_state.buffs` 持久化，姿态与限时 Buff 在统一属性聚合中叠加。
- **事件**：
  - `skill_toggle`：`skill`、`enabled` 布尔、`reason` 为 `on/off`，`source` 为切换者。
  - `skill_proc`：`skill`、`target`、`amount`、`crit`、`reason`（`proc`=攻杀剑术；`fire_blade`=烈火附刃引爆；既有来源保持）。
  - `stun`：`target`、`skill`、`duration_ticks`（野蛮冲撞对存活怪物施加硬直时发出；对玩家以 `buff` 事件下发 `debuff.stunned`）。
  - `buff`：扩展支持怪物目标（`target` 为怪物 ID，`buff` 为 `debuff.armor_break`/`debuff.sun_scorch`，`duration_ticks` 为 160/140），以及玩家附刃消耗 `reason:"consumed"`。
  - `hit`：`reason` 增加 `splash`（烈火附刃 60% 溅射），`skill` 记录来源技能；事件字段闭包继续严格校验。
- **权威结算与同步**：技能几何（cone/line/dash）、伤害修正（隔位/处决/破甲穿透）、冲刺位移、眩晕/打断、怪物硬直与减益、附刃引爆/溅射、攻杀触发全部在 Go 服务端 Tick 结算；客户端只提交 `skill` 动作并依据事件与快照表现。VFX 依据 `skill_swing` 事件与客户端技能表 `impact_ticks × 0.05 s` 延迟对齐命中，命中/触发/眩晕浮字与粒子由权威事件驱动；冲刺拖影按 `dash_distance_m` 与冲刺方向表现，范围与判定一致。怪物限时减益保存在战斗实例内存（`combatMonster.buffs`），不写入持久化，死亡/重生/服务重启后清空；玩家姿态与 Buff 仍按既有检查点持久化。
- **边界与验证**：`world_connection_smoke.gd` 校验合法新事件/toggles 与畸形 toggles 拒绝；Go `warrior_test.go` 覆盖命中几何、修正、冲刺与打断、眩晕、怪物硬直/易伤、附刃引爆/溅射、攻杀触发、姿态与持久化；`tools/warrior/check.py` 以真实 PostgreSQL 16 + Go + Godot 校验事件、快照、JSONB 落库与重启恢复。

## 战士动作战斗（2026-12-24，无协议变更）

- **不新增动作/事件/快照字段与数据库迁移**：输入缓冲与后摇取消完全在服务端 `combat.go` 的 fighter transient 状态内（`swingHit`/`bufferedSkill`，6 Tick 缓冲窗口、命中后 2 Tick 后摇取消），客户端继续只发送既有 `skill`/`attack` 动作并从既有 `swing`/`skill_swing`/`hit`/`skill_proc`/`stun`/`hurt` 事件与快照 `swing`/`skill` 状态观察；过早按键仍返回既有 `denied.reason="casting"`。
- **客户端表现与权威边界**：2026-12-27 起（ADR-023）普攻与全部非位移攻击技能共用唯一 `attack_overhead` 与 Attack Cycle（`combat_attack_catalog.gd` 数据驱动档案 + `combat_attack_cycle.gd` 纯时钟 + `combat_actor.gd` 单棵 AnimationTree 四相位状态机，删除了三连击 a/b/c 与每技能独立片段），技能差异只存在于 VFX/SFX/受击反馈；快照加法字段 `swing_total/swing_impact` 驱动攻速下的动作窗口。3D 拖尾采样真实刃口、命中闪光、残影、hit-stop、镜头轻推、暴击浮字均由客户端根据权威快照/事件驱动；命中定格只冻结当前动作的 AnimationTree 状态并暂停其 Attack Cycle 时钟（延迟到命中边界生效，`combat_actor.freeze_animation_at_impact`），网络、输入与镜头仍用真实 `delta`，不改变服务端 Tick/命中/伤害/冷却/魔法结算。10 声部 `AudioStreamPlayer3D` 空间池仅用于客户端本地声像，服务器不传输音频事件之外的新字段。
- **验证**：Go `action_buffer_test.go` 校验缓冲起手 Tick、资源/冷却、早期拒绝与眩晕打断清空；`world_connection_smoke.gd`/既有协议校验测试与 `tools/warrior/check.py` 确认旧消息闭包不变；详见 [ADR-017](../decisions/README.md) 与 [动作战斗验收](../reports/WARRIOR_ACTION_COMBAT.md)。
## 战士双体型与 locomotion（2026-12-24，协议 2 加法 + Schema v9）

- **角色体型字段**：`POST /characters` 请求增加可选 `body`（`male`/`female`，缺省 `male`）；非法值返回 HTTP 400 `invalid_body`。角色列表条目、`/enter` 响应 `character`、世界 `welcome`、权限裁剪后的快照 `player`、完整与精简 `growth` 均增加 `body`（枚举），客户端 `WorldConnection` 对缺失值归一化为 `male`、对非法值拒绝；不新增 WebSocket 动作类型或事件字段。
- **持久化**：数据库迁移 `009_bodies.sql` 为 `characters` 增加 `body TEXT NOT NULL DEFAULT 'male' CHECK (body IN ('male','female'))`，`databaseSchemaVersion = 9`；旧行与旧档默认男性，PostgreSQL 读写路径与角色创建事务原子保存。
- **客户端表现**：`RealmEntry` 提供男女切换并显示角色列表男/女标记；`CombatStage` 依据本/远端 `growth.body` 选择 `asset.waywatcher` / `asset.waywatcher_female` 及同一武器附件，动作状态机播放 `combat_idle/run/turn/knockback/revive`；均为本地表现，服务端移动/冲击/命中/时序不变。
- **验证**：`world_connection_smoke.gd` 与 `realm_entry_smoke.gd` 覆盖默认/女性/非法解析；Go `body_test.go` 与 `accounts_integration_test.go` 覆盖非法 400 与落库/读取；`tools/warrior/versus_check.py` 经真实 PostgreSQL 16 迁移、真实 HTTP/WS 与双渲染客户端验证男女同屏与 Boss/PvP 流程，详见 [ADR-018](../decisions/README.md) 与 [双体型/Boss/PvP 验收](../reports/WARRIOR_RIGS_AND_VERSUS.md)。

## 地图、导航与传送协议扩展（协议 2 加法，2026-12-25）

复用既有 WebSocket、协议版本 2、20 Hz 权威 Tick、10 Hz 快照与 `combat` 子视图；不新增数据库迁移（Schema v9 复用 `progress_state`/`combat_state`/`position_checkpoints`/`settlement_audit`）。新增字段可选并经严格类型/范围/互斥校验，畸形消息拒绝连接。

- **动作（`action` + `action_seq`）**：
  - `navigate`：`x`、`z`（有限坐标），可选 `target_map`（合法地图 ID）；互斥其他字段。同图 A* 寻路；跨图用传送门等级门 BFS 规划并自动进入首段传送门。
  - `nav_cancel`：无附加字段，停止当前寻路（`navigate reason=cancelled`）。
  - `travel`：`mode ∈ waypoint/town/random`；`waypoint` 必带 `waypoint_id`，`town/random` 禁止带；互斥其他字段。
- **顶层服务端消息 `nav_path`**：`{"type":"nav_path","seq","map_id","target_map","x","z","path":[[x,z]...],"route":[{"map","portal","target_map"}],"reason":"start|repath"}`；`seq` 单调，客户端只接受更大序号并严格校验路径点数/坐标范围/route 结构。
- **transfer 元数据**：既有 `transfer` 通知增加可选 `mode`（`waypoint/town/random`）与 `waypoint`（传送阵 ID）；服务端在写入通知后等待 35 ms 再关闭源连接（避免 Godot 同轮询丢文本帧）；客户端在 `welcome` 紧随 `transfer_pending` 时置 `transfer_arrival_pending`，并用本地 `pending_travel` 在通知帧丢失时回退显示传送/抵达反馈。
- **快照**：本人 `combat.players[]` 增加 `nav:{target_map?,x,z}` 与 `travel_cd`（剩余 Tick）；本人 `growth` 增加 `waypoints[]`（已解锁传送阵，≤32、`waypoint.` 前缀、去重）与 `town_bind`（地图 ID）。他人摘要不含寻路/冷却。
- **事件**：`navigate`（`reason=started/arrived/cancelled/manual/dead/stunned/unreachable/repath`、`x/z`）、`travel`（`reason=mode`、`waypoint`、`x/z`、`gold`、`item`、`count`）、`waypoint`（`reason=unlocked`、`waypoint`、`x/z`）；拒绝 `denied.reason` 扩展 `travel_unavailable/in_combat/travel_cooldown/unknown_waypoint/no_teleport_zone/waypoint_locked/level_too_low/travel_cost/missing_item/mode_forbidden/forbid_safe_zone/no_landing/unknown_travel_mode/busy/duel_active/unreachable/portal_unavailable`；`forbid_safe_zone` 独立于决斗安全区的 `safe_zone`。
- **卷轴使用**：物品定义 `use.travel="town"|"random"`；`use` 动作经幂等 `inventory_ops` 扣除卷轴后走 `viaItem` 传送校验，不额外扣金币；失败不扣卷轴。
- **校验与边界**：服务端 `validateAtlasRules` 启动校验 atlas；寻路仅在线内存、不持久化，手动移动/动作/死亡/眩晕/传送/断线/转移清空；跨图沿既有槽位预占与检查点事务（`settlement_audit(kind="transfer")` 附 `mode/waypoint`）；同图传送写 `kind="travel"` 审计；持久化 `progress_state` 增加 `waypoints/town_bind/travel_ready_at_ms/travel_kit_claimed` 并严格恢复兼容旧档。


## 镜头升级后的 AOI 与快照压缩（2026-12-25 / ADR-020）

- 地图 `interest_radius_m` 统一为 **20 m**：覆盖 20:9、14 m 最大缩放跨度下主角到屏幕地面四角的最远约 19.97 m；`build_maps.py` 编译校验 `interest_radius_m >= hypot(zoom_max*20/9/2, zoom_max/cos(pitch)/2)`（`phase0_fixture` 保留 8 m）。玩家、怪物、掉落与事件继续共用该圆形兴趣半径，协议 2 与 20 Hz Tick / 10 Hz 快照频率不变。
- 为在 24 活跃玩家/实例下保持既有预算，非基线 snapshot 的 `players` 位置条目做三点无损/低损压缩：远端玩家 `name` 仅在首次可见或改名时下发（自我名称与基线始终携带；客户端 `WorldConnection` 按当前可见 ID 继承上一条快照名字）；坐标按毫米（3 位小数）量化；`checkpoint` 坐标同精度。服务端权威位置、碰撞与战斗判定仍用完整浮点。
- 远端 `combat.players` 的完整状态/精简单页与 JSON 指纹在每次 10 Hz 广播 Tick 内只计算一次并供所有观察者复用（`combat.beginRemoteSnapshotCache/endRemoteSnapshotCache`），仅本人成长/任务/寻路/冷却等私有字段逐观察者构建。稀疏增量语义（仅变化条目下发、未被替换快照保留事件与变化合并）保持不变。
- 实测（临时 PostgreSQL 16 + Go + worldload，64 会话 / 3 槽 24/24/16，`--scenarios capacity`，10 s 采样）：下行 p95 **19.22–19.23 KiB/s**（预算 ≤20），地图 Tick p95 **8.88–9.15 ms**（预算 ≤25），p99 9.6–10.2 ms，峰值 RSS 30–32 MiB；旧 8 m AOI 对照 19.21 KiB/s / 23.69 ms，未压缩 20 m AOI 为 26.57 KiB/s / 25.37 ms。基本交互单测与真实双客户端 e2e 全部通过（名字跨快照保留、毫米精度、断线重连与检查点）。
