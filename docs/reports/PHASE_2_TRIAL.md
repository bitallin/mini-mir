# 灰烬古道 · 本地试战

2026-12-13 · Phase 2 动作和反馈验证。独立 Go 进程在回环地址运行一次性遭遇，Godot 负责输入和画面。现有联机地图、账号和数据库均不参与。试战结束后进度清空。

[击杀与掉落](phase-2/trial/loot.png) · [穿戴后](phase-2/trial/equipped.png) · [原静态预览](PHASE_2_NIGHTFALL.md)

![蚀骨守林兽蓄力时，守门人的第一次攻击得到确认](phase-2/trial/strike.png)

## 试玩

在有图形桌面的开发机上运行 `make trial-play`。使用仓库[开发环境](../../README.md)中的 Godot、Go 和 Blender。命令生成带独立肢体的试战模型，启动临时服务，随后打开客户端。已运行过 `make trial-build` 时可用下列命令直接重开。

```sh
build/trial/nightfall godot --path build/trial/project -- nightfall --quality=low
```

1. 用屏幕左下摇杆、WASD 或方向键向精英移动。方向跟随屏幕，靠近后按右下普攻或空格，按住可以连续攻击。
2. 精英开始蓄力时锁定扇形朝向。红色扇形持续 0.8 秒，结算前走出范围即可躲避。进攻期间也可以移动，离开近战范围会挥空。
3. 首次胜利后靠近光柱，点“拾取”或再按一次空格，穿戴「失落月脊」。长按普攻不会自动拾取。点“再战”保留已穿戴的装备、恢复生命并重置精英。倒下后也可再战。

## 试验规则与观察

| 条件 | 普通装备 | 换装后 |
| --- | ---: | ---: |
| 精英初始生命 | 240 | 240 |
| 单次攻击力 | 60 | 90 |
| 客户端观察到的有效命中 | 4 | 3 |

[Go 端](../../apps/server/cmd/nightfall/encounter.go)每秒更新 20 次，移动上限 4 m/s，近战距离 1.8 m，攻击间隔 0.9 秒，起手后 0.2 秒再检查距离。精英重击扣 40 点生命。上述数值仅用于试验。客户端只发送方向、动作和序号，试战进程处理移动、冷却、命中、掉落、穿戴和重置。角色首次击杀必掉一件，升级后胜利直接进入再战状态。重复、过期序号不会再次应用，连续 0.3 秒无新输入后停止移动与连打。

[Blender 模型](../../production/art/phase2_preview/build_nightfall.py)将主角四肢和精英头部、前肢分组。[Godot 动作](../../production/art/phase2_preview/godot/trial_motion.gd)依赖关节支点和位移驱动步态、转向、出手、蓄力和倒地。试战正交跨度 9.6 m，静态评审仍为 14 m。试战保留真实血量、伤害与操作提示，未开放的技能、社交及商城入口隐藏。

## 验证与边界

- `make trial-check` 构建 Go 和模型并执行竞态测试、无头双指模拟。两次独立生成的 GLB 哈希均为 `626d7ccf7c0f6dac3a2ea38dbdd02048991b51098d20000d20508baf156017ab`。Godot 4.7.2、Blender 4.5.17 bpy、Go 1.27.5、Linux x86-64。
- [规则测试](../../apps/server/cmd/nightfall/encounter_test.go)覆盖移动边界、旧输入、近战距离、攻击冷却、命中前移开、预警朝向、侧移躲避、同帧击杀取消预警、死亡再战、远距及重复拾取。无头与 Xvfb 中的[模拟双指](../../production/art/phase2_preview/godot/trial_check.gd)均完成两场，观察到 4 次与 3 次有效命中。躲避另由 Go 用例验证。
- 使用 Xvfb、Compatibility 低档和 Mesa llvmpipe 复拍关键帧。
- 限于单人、单个固定位置精英和一段矩形道路。没有完整地图碰撞、寻路、骨骼蒙皮、多人归属、跨局背包和断线续接；后续已接入[程序化音效](PHASE_2_SFX.md)反馈（无音乐、空间音频与各模式专属音源）。连接丢失需要重启本地试战。此样板不构成 Phase 2.7 产品签收或 Phase 3、4 正式功能验收。

```sh
mkdir -p build/trial/frames
xvfb-run -a build/trial/nightfall godot --path build/trial/project --resolution 960x540 \
  --audio-driver Dummy -- nightfall --quality=low --check-trial --trial-frames="$PWD/build/trial/frames"
```
