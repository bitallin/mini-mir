# Combat: testing

**Updated:** 2026-12-19 · [Design](design.md) · [Implementation](implementation.md)

## Acceptance criteria

- [x] 普攻在服务端按 18 Tick 周期结算，起手后第 4 Tick 落点；攻击距离/目标存活在落点复核，安全区拒绝且不产生挥击。 *(Go `apps/server/combat_test.go` › `TestPlayerAttackLifecycleKillsAndRespawnsMonster`, `TestAttackOutOfRangeIsMissAndSafeZoneDenies`; 正常入口 `apps/client/tests/combat_smoke.gd` › solo)*
- [x] 点按只触发一次挥击，按住连续攻击，松开停止；`action_seq` 重放被忽略、重连重置。 *(Go `TestHeldAttackRepeatsAndReleaseStops`, `TestActionSequenceRejectsReplayAndResetsOnReconnect`; 客户端 solo `tap_single_swing` 与 `kill`)*
- [x] 手动选敌：点击/触摸屏幕上的怪物或按 Tab 可将服务端目标切到非最近怪物，挥击与命中作用于所选目标；点击目标卡或再点已锁定怪物解除；目标死亡、离开 7.5 m 或无效 ID 时服务端清除。 *(Go `TestManualTargetSelectionOverridesNearestAndClears`, `TestCombatProtocolOverWebSocket` 目标设置/解除；HUD `_check_targeting`；正常入口 `combat_smoke.gd` › target 场景：自动锁定 `actor.wilds_first.1` 后触摸选择 `actor.wilds_first.2`，命中目标一致，目标卡解除与击杀清锁均通过)*
- [x] 战斗状态跨进程持久化：PostgreSQL 在角色检查点内保存血量/倒地倒计时/复活状态/锁定目标，并以地图聚合表保存怪物位置/血量/阶段/蓄力/计时/目标；SIGKILL 后新 Go 进程从最后提交检查点恢复，恢复前无玩家时怪物状态暂停推进。 *(`TestPostgresCombatStateSurvivesRestart` 与真实子进程 SIGKILL `TestCombatProcessRestartRestoresCombatState`；`POSTGRES_IMAGE=postgres:16 make persistence-check`)*
- [x] 怪物进入仇恨/蓄力/恢复/回巢/死亡状态机；锁定扇形预警产生可躲避窗口，移出后收到 `dodge` 且不掉血；锁链外回巢回满；玩家死亡 60 Tick 后营地满血复活且倒地时输入锁定。 *(Go `TestMonsterAggroTelegraphHurtAndDodge`, `TestMonsterLeashesReturnsAndHeals`, `TestPlayerDeathRespawnAndOfflineReturn`; 客户端 solo `telegraph`/`death`/`respawn`)*
- [x] 两名客户端共享同一权威怪物；双方都收到双方命中来源与同一 `death_seq`，看到彼此角色与 HUD 队友标记。 *(客户端 duo 场景经 `tools/combat/check.py` 对比 a/b 回执)*
- [x] 战斗中断开 TCP 并在 750 ms 后恢复：实例/玩家/位置/血量保持、代次递增、怪物与表现节点重建、新动作被确认。 *(客户端 reconnect 场景 + `tools/combat/check.py` 可切断代理)*
- [x] 战斗 HUD 在 960×540、1170×540、1200×540 与无/左/右内缩下 9 组布局不重叠且不出安全区；双指并行、拖出取消、死亡/离线复位、按钮状态、怪物屏幕命中测试、目标卡解除、再次点击切换与 Tab 循环正确。 *(`make combat-check` › hud 矩阵，`combat_hud_smoke.gd`)*
- [x] 正式地图、断门切出渐隐、预警扇形/月牙/飘字/锁定目标环/倒地/复活横幅在标准与低档 960×540 软件渲染下可见，事件时间与声音历史对应；标准/低档 draw calls 与图元不超过预算（门禁值见战斗评审与 `combat-result.json`）。 *(`combat-check` › visual，证据 `docs/reports/phase-3/screenshots/`)*
- [ ] 真机触控、帧率、发热与真实移动网络时延。 *(本地无 Android/iOS 设备与无线网络条件；本地以 Xvfb/llvmpipe、安全区内缩模拟、合成触控事件和本地回环替代，数据见战斗评审)*
- [ ] 5 位首次体验者在 30 秒内完成有效攻击及危险误判率。 *(本地无真人受试者；正常入口自动回环量测按下到首次命中，仅作为人因测试前的工程基线)*

## Playtest checks

1. 桌面双人：`make server-run` 启动正式地图，另开两个终端各运行 `make client-online`；一人用左摇杆/方向键穿过断门，观察第一组猎犬蓄力扇形并走出，确认出现闪避而非扣血；点击一只猎犬或按 Tab 锁定后按住右下普攻/空格完成击杀，再站定被击倒至回营地满血。
2. 视觉/听力复核：对照 `docs/reports/phase-3/screenshots/standard` 与 `low` 检查预警、目标血条、锁定环、斩击、击杀与倒地遮罩；真实设备上复核音量、避让与双拇指舒适度。
3. 性能：在目标 Android/iOS 设备用标准/低档各采至少 3 分钟稳态帧时、峰值内存与发热，并对照 draw calls/图元记录决定是否降低低档批次。
4. 持久化：`POSTGRES_IMAGE=postgres:16 make persistence-check` 用一次性 PostgreSQL 16 跑迁移、并发幂等、SIGKILL 进程重启、数据库暂停/所有权丢失与战斗状态恢复；若只跑 Go 层，可设置 `MINI_LEGEND_TEST_DATABASE_URL` 后执行 `go test -race -tags=integration ./...`。

## Metrics to watch

- 首次有效攻击时间（触控按下到命中，内部回环单人 267 ms、双人 268/268 ms；设计目标为真人 30 秒内完成首次可识别有效攻击）。
- 手动目标选择延迟（触摸按下到服务端快照确认锁定约 117 ms），预警开始到闪避/受击的时延差、蓄力窗口内误判率、多怪堆叠时的目标辨识。
- 真机帧时 P50/P95、峰值内存/发热、低档 draw calls；服务端 Tick 与兴趣范围下下行字节；PostgreSQL 检查点延迟与进程重启恢复时间。
