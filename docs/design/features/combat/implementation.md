# Combat: implementation

**Updated:** 2026-12-19 · [Design](design.md) · [Testing](testing.md)

## Approach

战斗由 Go 地图实例在既有 20 Hz 单写入者 Tick 内结算（[ADR-006](../../../decisions/README.md)）：玩家移动按内容编译的可行走区/阻挡体轴滑动，挥击与怪物状态机由 `combat.go` 按 Tick 推进，结果写入权威快照的 `combat` 子视图与按观察者游标裁剪的事件。Godot 只发送移动、按住攻击与锁定/解除目标意图并渲染快照与事件，不预测命中、血量、目标或 AI。数值、时序、预警几何与出生点来自 `content/monsters/*.json` 与 `content/combat/*.json`，经 `build_maps.py` 编译为客户端公开视图与服务端权威视图。未采用独立战斗服务或客户端判定，理由见 Phase 3 计划。

## Code map

| File / module | Role in this feature |
| --- | --- |
| `apps/server/combat.go` | 玩家挥击/命中/安全区拒绝、怪物状态机与 AI、受击/闪避/死亡/复活、事件缓冲与观察者视图 |
| `apps/server/navigation.go` | 可行走多边形/走廊侵蚀、圆/盒阻挡、角色半径膨胀、轴滑动、动态角色圆 |
| `apps/server/world.go`、`world_socket.go`、`main.go`、`postgres.go`、`migrations/002_combat.sql` | 世界 Tick 接入、`action` 读取、`map_id`/`combat`/`ack_action_seq`、`-map` 选择、角色与地图战斗检查点持久化及启动恢复 |
| `tools/content_pipeline/build_maps.py` | Schema/引用/关系校验、遭遇槽出生点放置、`combat` 双视图与内容指纹 |
| `tools/content_pipeline/sync_runtime.py` | 从程序化音频账本校验哈希并复制 18 条运行时 WAV |
| `apps/client/combat/combat_stage.gd` | 正式地图舞台、角色/怪物动画节点、预警/斩击/火花、相机、断门切出、事件到音频/HUD 表现 |
| `apps/client/combat/combat_hud.gd` | 自绘战斗 HUD、安全区布局、触摸/键盘输入状态机、怪物命中测试与目标锁定/解除、死亡/离线遮罩 |
| `apps/client/combat/combat_actor.gd`、`combat_audio.gd` | 正式 GLB/LOD/武器挂点与动画；四总线声音池、脚步与避让 |
| `apps/client/networking/world_connection.gd`、`world/online_world.gd` | 严格战斗快照解析、`action` 边沿/点按发包、重连重置；按 `map_id` 切换旧测试图/正式舞台 |

## Data and config

- `content/monsters/ash_hound.json`、`content/monsters/barkkin.json` 保存 `stats` 与 `timings`；`content/combat/ashroad_slice.json` 保存玩家数值/时序和资产→怪物映射。`stats` 的 `standoff_radius_m` 不再阻挡玩家穿行；`player.target_select_range_m`（7.5 m）同时编译到客户端只读视图，按键/触摸与服务器校验共用同一范围。
- 服务端 `combat.go` 以 Tick 为时间单位，快照 10 Hz、模拟 20 Hz（`tickPeriod = 50ms`）；客户端只从编译后的 `maps.json` 读取玩家基础值、怪物显示名/资产与预警形态，不保存服务端 AI/伤害公式。
- 运行时音频清单 `apps/client/generated/combat_audio.json` 由同步工具生成。
- PostgreSQL Schema v2（`002_combat.sql`）：`characters.combat_state` 保存玩家 `{hp,alive,respawn,target}`；`world_combat_state` 保存按地图聚合的怪物持久状态（位置/血量/阶段/蓄力/恢复/重生/锁定目标/朝向）；`position_checkpoints.combat_state` 参与操作幂等比对。检查点在同一所有权事务中写入角色位置、玩家战斗与地图怪物状态；角色 `fighter.version` 与 `combat.mapVersion` 驱动脏检查，非活动角色首次变更立即排队，活动移动按 20 Tick 节流，地图状态由单个检查点搭载写入并节流。干净停机冻结世界并刷写所有脏状态；SIGKILL 恢复到最后提交检查点。启动时在开始启动 Tick 循环前读取地图怪物状态；在世界尚无玩家的空档跳过战斗推进，避免恢复后的限时阶段在无人观察时流失。Phase 4 在同一事务边界上追加 Schema v3 的成长进度与地面掉落（见 [Rewards 实现](../rewards/implementation.md)）。

## Flow

1. 输入：HUD/键盘 → `world_connection.gd` 10 Hz `move` 与边沿/100 ms 重发 `action`（连接内 `action_seq`）：`action:"attack",held:bool` 或 `action:"target",target:string`；目标选择与攻击共用序号并在同一帧先发选择再发攻击。HUD 将怪物身体投影线段做屏幕命中测试，点击怪物锁定/再次点击解除，点击目标卡解除或锁定当前聚焦目标，Tab 在范围内按距离循环；`monster_at`/`select_range_m` 与布局测试可注入相机。
2. Tick（`world.go step`）：复活/死亡 → 玩家移动（`movePlayer` 可穿越怪物，但被其他存活在线玩家以 2× 角色半径间距阻挡）→ 玩家挥击起手/落点（`stepPlayers`）→ 怪物状态机/命中/闪避（`stepMonsters`）。`applyAction("target")`/`stepPlayers` 校验目标存活且距离 ≤ `target_select_range_m`，失效或死亡即清除；起手时若存在锁定目标则无条件朝它挥击（超距则在落点 `miss`，不回退到最近怪），否则自动选 1.8 m 内最近存活怪物。`snapshot.combat.players[]` 新增 `target` 供客户端显示锁定状态。
3. 持久化：`step` 以怪物指纹判断地图脏状态；`scheduleCheckpoints` 组合位置/玩家战斗/地图战斗脏标记与活跃节流，在同一条检查点消息中快照 `fighter` 与全部怪物；`completeCheckpoint` 以检查点携带版本推进已保存版本，避免保存期间的新变化被误清；`flushCheckpoints` 冻结世界后循环刷写直至无脏状态。`restoreMapCombat`/`restorePlayerCombat` 清洗非法位置、血量、阶段与倒计时，只恢复持久字段，瞬态挥击与输入状态归零。
4. 表现：全量玩家位置 `players` 与严格对应的 `combat.players`；8 m 兴趣范围内 `combat.monsters`；按观察者 `eventSeq` 的 `combat.events`（基线无事件，上限 128 保留最新 64）。
5. 客户端：`combat_stage.gd` 建/删表现节点、按事件驱动音频/飘字/暗角/横幅，以服务端 `target` 强制锁定聚焦（无锁定时回退最近威胁），目标卡与世界标记显示金色选中环；`combat_hud.gd` 同步生命/蓄力/倒计时并锁定死亡或离线输入。

## Deviations from design

- 设计稿的“右键点击”在移动端与桌面统一为触摸/左键点击怪物、目标卡与 Tab 循环；不引入右键专属路径或客户端预测选中，锁定由服务端确认并在快照回传。
- 设计稿的 0.8 s 精英预警在本切片体现为普通怪 0.6 s/0.9 s（猎犬 12 Tick/守林兽 18 Tick）；首领预警机制留待后续阶段。
- 猎犬触发距离/扇形半径因模型体长从 1.35/1.6 m 调为 1.6/1.9 m，并引入 1.45/1.6 m 玩家避让半径（后续已改为玩家可穿过怪物）；其余数值与设计假设的差异以 `design.md` 的 Phase 3 实现记录为准。

## Performance

- HUD 暗角/低血/受伤反馈改为单次全屏 canvas shader（`combat_vignette.gdshader`），面板文字去掉多余描边，摇杆/普攻/标题栏合并绘制命令，非聚焦且未蓄力怪物只在需要时绘制血条；Xvfb/llvmpipe 960×540 实测标准档 draw calls 106、低档 88；加入手动锁定环后最终门禁标准 106 / 低档 91，均低于 160/100 上限，视觉门禁继续断言标准/低档 draw calls 与图元上限。命中/拾取/升级火花池改为单个 `MultiMeshInstance3D` 绘制；软件渲染帧时只作趋势证据。
- 怪物 `body_radius_m` 为 0.86/1.02 用于出生点间距；实际贴身防重叠由 `standoff_radius_m`（1.45/1.6）与猎犬攻击触发距离 1.6 m 承担；三犬同时接敌时中心间距与扇形同屏可读，锁定环与目标血条保持独立。若继续增大 `body_radius_m` 仍受 `slot.wilds_fork` 放置校验约束。

## Known limits

- 仅两种怪物、一名近战职业与 4 个遭遇槽；BOSS 祭坛留空。数值与体验调参需要真机与真人试玩，本地环境以自动化回环、软件光栅帧时与截图作为工程证据。
- 玩家移动不被怪物阻挡（大量怪物同屏时保证可穿行）；其他存活在线玩家构成碰撞圆（中心间距 2 × 角色半径 0.8 m），已重叠时（如重合出生点）忽略该圆以便走出；无推挤位移；怪物相互避让使用圆间距（0.85 × 身体半径和），极端卡位只影响移动，不改变命中/伤害结算。
- 战斗事件仍随 10 Hz 快照下发并保留 128 条（超出留最新 64），没有独立事件流或跨进程事件重放；跨重启以新基线恢复。
