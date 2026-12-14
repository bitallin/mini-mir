# 灰烬古道 · 双人试炼

2026-12-13 · Phase 2 独立体验验证。两个 Godot 进程通过各自的 WebSocket 连接进入本机同一个 Go 房间，打两波灰烬猎犬，再合击蚀骨守林兽。每个视角中，自己穿红披风，队友穿青披风。右上角显示队友生命和两人的精英伤害。

[双人地火](phase-2/duo/pack.png) · [掉落与伤害](phase-2/duo/loot.png) · [单人野外试炼](PHASE_2_FIELD.md)

![双人重击预警。红色扇形内的两名角色都可能受伤](phase-2/duo/slam.png)

## 试玩

按 [README](../../README.md) 配置 Go、Godot 和 Blender。运行 `make duo-play` 启动一个游戏窗口和一个自动操作的无头客户端。用摇杆、方向键或 WASD 靠近猎犬，队友会跟进。按住普攻或空格，按 Q 使用地火。注意屏幕下方的锁定提示，离开红色扇形。

需要分别手动操作时，运行 `make duo-manual`。两个窗口各有独立的输入与视角，键鼠操作由当前焦点窗口接收。关闭任一窗口会结束整个练习房间。已经执行 `make duo-check` 或 `make field-build` 后，可直接使用以下启动命令，双窗口模式将 `--assist` 换为 `--duo`。

```sh
build/field/nightfall --assist godot --path build/field/project -- nightfall --quality=low
```

## 本轮试验规则

- [房间](../../apps/server/cmd/nightfall/duo.go)以 20 Hz 结算。两人看到相同的怪物、血量、波次和预警。普攻、地火、角色生命与装备各自独立。每只猎犬死亡时两人各得 25 经验，清完 6 只都升到 2 级，余 50 经验。
- 猎犬按各自受到的有效伤害选择仇恨目标，同伤害时优先近处玩家。撕咬蓄力时锁定原目标。精英生命为 600，优先瞄准攻击范围内累计伤害较高的存活玩家。重击蓄力 0.8 秒，扇形朝向固定，命中时对区域内每个角色分别结算。
- 单人倒下后，队友存活则约 4 秒后在入口复活。进入精英阶段全队恢复。全员倒下或结算完成后，任一方点再战即可重开。再战保留局内成长。
- 每次精英胜利最多掉落一件「失落月脊」。优先给尚未持有且对精英造成有效伤害较高的队员。平局给先命中者。同一刻按席位顺序结算，超出剩余生命的伤害不计贡献。若仅一人尚未持有，则归该队员，即使其未造成伤害。双方均已拥有时直接结算。
- 所属玩家走到 1.8 米内，点拾取或按空格穿戴。服务端核对席位、存活状态、距离、输入序号和掉落实例，成功后立即消耗该实例。未获得装备的一方可以再战争取下一件。当前没有超时转移，手动模式需等待所属玩家拾取。

## 实测

| 验证场景 | 1 号伤害 | 2 号伤害 | 双方确认的拾取者 |
| --- | ---: | ---: | --- |
| Xvfb 双窗口，每个 800 × 450 | 322 | 278 | 1 号 |
| Xvfb 主窗口 960 × 540 与无头队友 | 278 | 322 | 2 号 |

两组均使用[模拟触控](../../production/art/phase2_preview/godot/duo_check.gd)。两端看到的伤害合计均为 600，且各自验证了再战后仅所属玩家持有新装备。[规则测试](../../apps/server/cmd/nightfall/duo_test.go)覆盖双人同时群攻、仇恨转移、独立命中、死亡复活、同时拾取、错归属、过期实例、越距、重复请求和再战。[连接测试](../../apps/server/cmd/nightfall/room_test.go)通过真实回环 WebSocket 验证重复席位被拒绝及双方快照一致。

```sh
make duo-check field-check trial-check server-check
mkdir -p build/duo/frames
xvfb-run -a -s '-screen 0 960x540x24' build/field/nightfall --assist godot \
  --path build/field/project --position 0,0 --resolution 960x540 --audio-driver Dummy -- \
  nightfall --quality=low --check-trial --trial-frames="$PWD/build/duo/frames"
```

环境为 Linux x86-64、Go 1.27.5、Blender 4.5.17 bpy、Godot 4.7.2，2 核 CPU 限额。复用野外场景 GLB，文件哈希与[单人报告](PHASE_2_FIELD.md)一致。青色披风使用已有守门人模型，在客户端独立着色。

另在临时工程以同一低画质、Mesa llvmpipe 软件渲染主窗口和无头队友采样。跳过开头 10 帧后共 153 个间隔，主循环间隔中位数 73.43 毫秒，P95 为 89.94 毫秒，绘制调用中位数 289。13.65 秒内每 50 毫秒读取一次 Linux 进程数据，Go 进程使用约 0.13 CPU 秒，常驻内存采样峰值 9.67 MiB。单次桌面数据无法推断手机帧率或多人容量。

## 限制与下一步

只支持同机临时两人房间。连接丢失需要重开，关闭后清空进度。正式联机地图与 PostgreSQL 账号、角色数据保持原状。双人共享结算和防重复拾取仅在当前进程内有效。掉落与装备持久化见[双人存档版](PHASE_2_CAREER.md)。公共世界的断线续接、结算重试及真机触控仍待验证。阶段验收状态不变。
