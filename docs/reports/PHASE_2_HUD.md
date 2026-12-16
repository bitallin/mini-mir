# 夜幕 · 统一战斗 HUD

2026-12-14 · [夜幕设计稿](phase-2/nightfall/hud.png)是战斗界面的唯一布局基准。预览和五个试炼入口共用常驻控件，差异由玩法状态和可用操作决定。试炼报告统一引用新版界面，后续制作与验收以本页和[界面规范](../design/UI_UX_DESIGN.md)为准。

## 同分辨率对照

同为 1600 × 900。预览使用原构图和展示数据，单精英试战保留原有的近景相机，显示真实生命、重击倒计时和伤害。对照时以屏幕边缘和中心线定位 UI。默认预览通过 `production/art/phase2_preview/capture.sh` 生成，输出到 `build/nightfall`。

![预览，夜幕参考布局](phase-2/unified/reference.png)

![实战，单精英重击预警](phase-2/unified/windup.png)

## 三职业双人实战

![法师冻结猎犬，右上队友信息避开小地图](phase-2/unified/frost.png)

- 头像旁红条为角色生命，蓝条显示技能就绪进度，金条为经验。当前服务端没有法力消耗，单精英场用蓝条显示普攻间隔。状态栏由左至右为普攻间隔、护体剩余时间、攻击距离、技能冷却和防御比例。
- 顶部显示当前波次的击杀数或精英、领主的真实生命。战场上方的头顶信息和小地图跟随角色与敌人的位置。小地图使用原插画底图，红点为存活敌人，青点为队友。
- 右上「角色」在接战前打开职业卡，接战后查看属性。「背包」打开武器与装备面板。单人野外和无存档双人模式解锁第二件武器后，点「背包」直接切换武器。
- 右下保留四个技能位置和普攻。当前职业的可用技能点亮，冷却由服务器驱动。拾取和再战沿用普攻位置。未接入的商城、活动、药剂、自动战斗等入口置灰。聊天区域展示当前试炼与装备信息，尚未接入玩家聊天。

## 开发边界

| 职责 | 唯一落点 |
| --- | --- |
| 常驻控件和安全区 | [hud.gd](../../production/art/phase2_preview/godot/hud.gd) 构建一次，统一布局、缩放和命中。头像、状态栏、任务、左侧导航共用左边距。精英栏、提示与聊天按安全区居中，小地图与线路条共用中轴。 |
| 数据与输入 | [combat_bindings.gd](../../production/art/phase2_preview/godot/combat_bindings.gd) 将 Go 快照映射到同一批控件。战斗输入按全局坐标命中，打开面板时清理按住的操作。 |
| 玩法面板 | [行囊](../../production/art/phase2_preview/godot/bag_panel.gd)、[强化](../../production/art/phase2_preview/godot/forge_panel.gd)、[套装](../../production/art/phase2_preview/godot/relic_panel.gd)及[职业](../../production/art/phase2_preview/godot/class_panel.gd)依次扩展。新增功能沿用对应槽位或独立弹层。 |
| 回归检查 | [控件对照](../../production/art/phase2_preview/godot/hud_parity.gd)检查基础战斗、行囊及三职业三个可玩界面与预览的 15 个常驻区域及控件、12 个导航入口、4 个技能槽的全局矩形。 |

## 复现

```sh
make -j2 classes-check career-check duo-check field-check trial-check server-check
make -o field-build hud-check
mkdir -p build/unified/single
xvfb-run -a -s '-screen 0 1920x1080x24' python3 tools/development/nightfall-career.py \
  build/field --classes --manual --check --frames build/unified/final
xvfb-run -a -s '-screen 0 1920x1080x24' build/trial/nightfall godot \
  --path build/trial/project --resolution 1600x900 --audio-driver Dummy -- nightfall \
  --quality=low --check-trial --trial-frames=build/unified/single
```

首次构建直接运行 `make hud-check`。上面的 `-o field-build` 仅用于已有最新构建时单独复测。无头显示驱动可能报告方形窗口，测试显式指定逻辑画布。960 × 540、1170 × 540、1200 × 540 各验证无内缩、左侧内缩和右侧内缩。九组全部通过。在临时副本里将实战普攻按钮右移 2 个逻辑像素，三个可玩入口均报出 strike 几何偏移，进程按预期返回 1。对照还检查中心线、左边界、摇杆和技能尺寸、圆形按键相交、触控取消及弹窗焦点。实际试炼首帧独立核对生命值和布局。

单精英、野外、双人、存档和三职业回归通过。最终在两个实际窗口模拟触控，七次启动、六次 PostgreSQL 重启完成，核对了[领主武器入袋](phase-2/unified/crown.png)和[套装穿戴](phase-2/unified/loadout.png)。检查覆盖双指移动攻击、换装、战士护体、法师冻结、道士治疗、领主阶段、强化、取消回收和四件套穿脱。初次双窗口运行中，冰冻短时状态可能落在两帧之间，测试改为在每条服务器快照中识别命中。窗口采集中曾遇到断线，发现客户端在读取已排队快照前就检查超时。现改为先读取有效快照，沿用 3 秒无消息超时。相邻伤害数字在前一条淡出前合并，避开角色名和目标名。

## 实测环境与限制

[战士护体](phase-2/unified/ward.png) · [挑战入口](phase-2/unified/challenge.png) · [领主火环](phase-2/unified/ring.png) · [领主掉落](phase-2/unified/reward.png)

Linux x86-64，2 核 CPU 限额，Godot 4.7.2、Go 1.27.5、PostgreSQL 16.16、Blender 4.5.17 bpy。使用 Xvfb、Compatibility 和 Mesa llvmpipe。单精英与野外场景 GLB 分别为 3,774,172 和 3,812,320 字节，HUD 复用原有图标和纹理。

两个 960 × 540 低画质窗口同时运行，在临时工程中记录法师从首次清剿到领主掉落的一号窗口主循环间隔，剔除最初两帧。80 帧中位数 382.95 毫秒，P95 为 1,626.56 毫秒，绘制调用中位数 935.5。该次运行包括截图写盘，日志有着色器缓存未命中，软件渲染明显卡顿。该阶段 46.31 秒内 Go 进程用时 0.94 CPU 秒，RSS 峰值 16.33 MiB。约每 50 毫秒采样，两个客户端 RSS 总和峰值 923.63 MiB，包含重复计算的共享页。

布局与功能通过不代表帧率已达标。下一步在目标手机上检查文字与技能触控，分开测量场景与 HUD 开销。Phase 1 的移动连线技术入口和正式公共世界接入范围维持不变。

2026-12-16 补充：服务端每席位快照由 4 槽队列改为最新覆盖信箱，慢客户端只跳过旧快照，不再因积压终止房间。`go test -race -count=1 ./cmd/nightfall` 新增 3 项覆盖；2 核 `taskset -c 0,1` 限制下并行软件渲染录图与两个 960 × 540 渲染窗口野外校验全部通过，其中一次窗口单帧积压 105 个快照（约 5.25 秒）后仍完成试炼。同轮修正夜幕旧月门与枯树遮挡并重拍静态预览图（含本页 `reference.png`），并把环形控件改为单次 SDF 着色器、自绘图标与小地图底图一次性烘焙，HUD 绘制调用约 930→234，见[夜幕报告](PHASE_2_NIGHTFALL.md)与[开发日志](../WORKLOG.md)。
