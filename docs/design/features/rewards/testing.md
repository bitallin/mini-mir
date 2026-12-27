# Rewards: testing

**Updated:** 2026-12-20 · [Design](design.md) · [Implementation](implementation.md)

## Acceptance criteria

- [x] 击杀怪物获得经验，升级提升生命上限/攻击并回满生命；达到等级上限后丢弃溢出经验并保持 `xp=0` 可恢复；首次击杀必掉失落月脊，后续按内容权重掉落；掉落点始终位于可站立野外地面。 *(Go `apps/server/growth_test.go` › `TestKillRewardsXPFirstDropAndPickupEquipFlow`, `TestLevelUpAttributesAndMaxLevel`, `TestMaxLevelOverflowXPResetsForRestore`, `TestDropSpawnUsesFreeWildGroundAndRestores`; 正常入口 `combat_smoke.gd --mode=growth`)*
- [x] 首次掉落直接显示物品小图标和名称；拾取/升级/掉落触发对应程序化音频与音乐避让；HUD 身份区显示等级/经验条/攻击/武器名，打开行囊时拦截移动与攻击。 *(客户端 `growth`/`growth_visual` 场景，`docs/reports/phase-4/screenshots/`)*
- [x] 拾取校验存活、掉落存在、1.8 m 距离、击杀者归属、行囊 6 格容量；拒绝原因 `too_far`/`not_owner`/`bag_full`/`drop_gone`/`dead`/`busy`/`request_conflict` 以统一文案与浮字显示且不移除掉落。 *(Go `TestPickupDenialsOwnershipBagFullEquipAndDiscard`、`TestPickupDeadAndBusyDenials`; 客户端 `growth` 的 `too_far` 与 `growth_duo` 的 `not_owner`/`drop_gone`)*
- [x] 行囊装备/丢弃：穿戴后快照 `attack` 立即变化并切换角色武器模型，拒绝未持有/初始武器/已穿戴丢弃；客户端两步确认丢弃。 *(Go 同上；客户端 `growth` 的 `bag_equip`/`denials` 与 HUD 烟测)*
- [x] 武器差异可观察：苔铁叶矛 +0 攻击 60，失落月脊 +20 攻击 80；同目标受击伤害与击杀击数变化（猎犬 3→2 击、守林兽 5→4 击），2 级持稀有武器攻击 88。 *(客户端 `weapon_difference`；Go `TestKillRewardsXPFirstDropAndPickupEquipFlow`)*
- [x] 双人竞争同一掉落：只有击杀者获得归属；非归属者拾取收到 `not_owner` 且掉落保留，归属者拾取后掉落移除、非归属者重试收到 `drop_gone`；双方行囊互不污染。 *(客户端 `growth_duo` 经 `tools/growth/check.py` 对比 a/b 回执)*
- [x] 归属倒计时到期释放、存在时长到期消失、地面掉落上限淘汰最旧掉落、空世界暂停计时。 *(Go `TestOwnershipExpiryAndDropCap`、`TestDropLifetimeExpiry`)*
- [x] 原子拾取与幂等重试：拾取预留、行囊写入、地面掉落移除与 `pickup_claims` 在同一 PostgreSQL 事务提交；提交前（含在途同键重试）不发 `pickup` 事件；事务失败或该角色更早在途检查点终态失败均回滚内存、释放串行预留并恢复掉落；同 `request_id` 重试只回原确认，不同 `drop_id` 复用请求键被拒绝，另一角色/地图重复领取同一掉落被唯一约束拒绝且按终态错误停止重试；单连接快照被覆盖时保留未送达事件。 *(Go `TestPickupCheckpointIsAtomicConfirmedAfterCommitAndRollsBack`、`TestFailedCheckpointReleasesPendingPickupReservation`、`TestPickupClaimConflictIsTerminalForCheckpointWorker`、`TestPostgresPickupClaimIsAtomicIdempotentAndFenced`、`TestCoalescedSnapshotsPreserveUndeliveredEvents`、`TestActionValidationForGrowthActions`)*
- [x] 真实网络确认丢失重试：代理转发 `pickup` 后抑制服务端确认 0.45 s 并切断连接，客户端保留待确认请求与 `request_id`，重连后重发并收到匹配确认，行囊仅一件、不重复播放拾取音效。 *(客户端 `growth_retry` + `tools/growth/check.py` `PickupCutProxy`)*
- [x] 跨进程恢复：PostgreSQL Schema v3 迁移与恢复校验（拒绝非法行囊实例/掉落/归属人 ID、超上限地面掉落与失效归属 Tick 组合，失败不残留部分状态）；真实 Go 子进程 SIGKILL 后恢复等级/经验/行囊/已穿戴/首次掉落标记/地面掉落/下一掉落序号，重试原请求键返回原确认且不重复发放。 *(Go `TestPostgresWorldRestoresGrowthAndDropsAfterRestart`、`TestPostgresGrowthSchemaVersion`、`TestGrowthProcessRestartRestoresProgressAndIdempotentPickup`、`TestProgressAndMapStateRestoreValidation`；`POSTGRES_IMAGE=postgres:16 make persistence-check`)*
- [x] 内容与协议：`item`/`growth` Schema 与编译负例、双视图分离、指纹纳入成长视图；`action` 严格字段组合与非法 ID 拒绝；客户端拒绝畸形 `growth`/`drops`/事件（含 `alive` 与 `hp` 不一致、`xp_next=0` 时非零 `xp`、未满级 `xp≥xp_next`）并清理状态。 *(`test_growth_content.py`、`TestGrowthProfileValidationAndBundleLoading`、`TestActionValidationForGrowthActions`、`world_connection_smoke.gd`、HUD 烟测)*
- [x] HUD 布局：960×540、1170×540、1200×540 × 无/左/右内缩 9 组中身份区、行囊按钮、拾取按钮、小地图、摇杆与普攻不重叠且不出安全区；触摸/键盘打开关闭行囊，触摸选择槽位（空槽位不改变选中）、装备请求、两步丢弃确认、快照切换选中槽位重置丢弃确认、倒地自动关闭行囊与不发送拾取、固定攻击控件优先于重叠掉落徽记、浮字避让活动横幅与重叠浮字向上错开、离线清理。 *(`make growth-check` › hud)*
- [x] 视觉与性能预算：两档 960×540 截图包含掉落标签、行囊比较、换装后世界与升级；标准 ≤180 draw calls/200k 图元，低档 ≤130/120k；Phase 3 战斗回归预算保持通过。 *(`make growth-check` › visual，`make combat-check`)*
- [ ] 5 位首次体验者在 2 分钟内拾取一件装备，4/5 能在换装后解释可观测差异。 *(本地无真人受试者；正常入口自动回环与换装伤害/击杀击数差异仅作为工程基线)*
- [ ] 真机触控/帧时/发热与真实移动网络/WSS。 *(本地以 Xvfb/llvmpipe、安全区模拟、合成触摸事件与本地回环替代)*

## Playtest checks

1. 单人正常入口：`make server-run` 启动正式地图，再运行 `make client-online`；穿过断门击杀第一只猎犬，确认物品小图标、名称与音效；走近后按 F 或点拾取按钮/掉落标记拾取，按 B 打开行囊比较并穿戴失落月脊，确认角色武器模型、HUD 攻击 80 与对同一目标伤害 80；继续击杀 4 只猎犬升至 2 级，确认升级横幅、环、回满 140 生命与攻击 88。
2. 双人与拒绝路径：另开一个 `make client-online`，一人击杀后另一人尝试拾取确认“归属他人”且掉落保留；验证超距、行囊满、丢弃初始/已穿戴武器与两步确认丢弃。
3. 视觉/听力复核：对照 `docs/reports/phase-4/screenshots/standard` 与 `low` 检查地面物品图标、名称与品质色、行囊槽位/差值/按钮可读性、拾取与升级反馈；真实设备复核音量、避让与双拇指舒适度。
4. 持久化与重试：`POSTGRES_IMAGE=postgres:16 make persistence-check` 与 `make growth-check`（含 `growth_retry` 代理切断）复现原子拾取、确认丢失重试、SIGKILL 恢复；若只跑 Go 集成层，设置 `MINI_LEGEND_TEST_DATABASE_URL` 后执行 `go test -race -tags=integration ./...`。

## Metrics to watch

- 首次击杀到掉落可见时间、点按拾取到服务端确认延迟（本地回环基准见成长评审），首次拾取与首次穿戴所需操作步数。
- 换装前后同目标伤害（60→80）与击杀击数（猎犬 3→2、守林兽 5→4），升级所需击杀（4 只猎犬到 2 级）与升级确认延迟。
- 两档 960×540 软件渲染 draw calls/图元峰值与帧时 P50/P95；行囊打开与关闭时的绘制差异；客户端/服务端峰值 RSS 与 Tick P95。
- 真实设备上的触控命中率、帧时/发热/内存与 5 位首次体验者完成时间、误解反馈原因。
