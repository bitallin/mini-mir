# Phase 2.0 产品评审 · 美术方向与横屏 HUD

2026-12-11 · **产品已选定 A「苔门边境」作为 Phase 2 美术方向，新版 HUD 已按产品参考图实现。** 暖石、苔地和海蓝披肩在普通日照下分工清楚，石门可作为返营参照。B「余烬关隘」的红土压缩预警用色，C「霜璃遗境」让青色掉落更接近背景，后两者可以作为后续区域的候选色域。本轮取舍、参考资料与制作规则见 [Art Bible](../design/ART_DIRECTION.md)。

![新版 HUD 在苔门边境的 Godot 实拍](phase-2/hud.png)

沿用此 HUD 与相机的低档、标准档和遮挡走查见 [Phase 2.1 渲染评审](PHASE_2_1_RENDER_REVIEW.md)。

| 证据 | 直接查看 |
| --- | --- |
| 原创概念图 | 从上至下为 A/B/C。用于评审美术意图，插画中细节和对象位置有轻微生成偏差。 [概念对照](phase-2/concept.jpg) |
| Godot 固定对照 | 960 × 540。共享同一 GLB、角色、怪物、奖励、相机、灯光和 HUD。三套只更换环境材质色板。 [三色对照](phase-2/comparison.jpg) · [A 苔门边境](phase-2/mossgate.png) · [B 余烬关隘](phase-2/cinderwatch.png) · [C 霜璃遗境](phase-2/frostglass.png) |
| 新版 HUD | 金边角色面板、精英状态、圆形小地图、两行聊天及四技能轮盘。 [产品参考](phase-2/hud-reference.webp) · [16:9 实拍](phase-2/hud.png) · [弹窗](phase-2/components.png) · [19.5:9 左侧模拟内缩](phase-2/left-safe.png) · [20:9 右侧模拟内缩](phase-2/right-safe.png) · [UI 规范](../design/UI_UX_DESIGN.md) |
| 相机视野 | 16:9 调整前在左、调整后在右。 [实拍对比](phase-2/camera-comparison.jpg) |
| 双渲染器 | 同构图苔门，桌面软件渲染。 [Compatibility](phase-2/mossgate.png) · [Mobile](phase-2/mossgate-mobile.png) |
| 正常联网入口 | 两个 Godot 窗口进真实 Go 地图实例，玩家 1 按 D，玩家 2 实际看到其位移。联机画面来自 Phase 1 技术场景，验证入口和权威位置。 [观察端按键前](phase-2/second-before.png) · [观察端按键后](phase-2/second-after.png) |

## 本轮验证

- **已实测 · 引擎采集。** Godot 4.7.2 + Xvfb。Compatibility 为 OpenGL 4.5、Mesa 21.2.6 llvmpipe；Mobile 为 Vulkan 1.4.363、LLVM 23.1.6 llvmpipe。固定正交纵向跨度 14.0 m，视点 `(9.8, 16.2, 14.0)`，朝 `(-0.35, 0.05, 0.04)`，同一主光、环境光、2× MSAA 请求与 2048 阴影贴图设置。同配置下 Mobile 更暗，浅色泥土、树冠与影区压得更深；2.1 对照人物亮度、地表预警和阴影边缘调档。
- **已实测 · 相机视野。** 960 × 540 下，以 Godot 视口角点投射到水平地面，覆盖由 20.62 × 20.04 m 增为 24.89 × 20.49 m，面积约增加 23%。守门人帽顶至靴底的投影从 67.6 px 降至 51.5 px，16:9 和超宽实拍中仍能辨认角色、精英及掉落标签。 [相机规格](../design/CAMERA_SYSTEM.md)
- **已实测 · 可复现导出与导入。** Blender 4.5.17 LTS，两次独立目录导出 GLB 与分组统计逐字节一致。静态 GLB 3,485,400 字节，SHA-256 `4fde3b32ae68f939f602d6f85e8143f676404d95ca7f8e1e9d3cf8dc5d8ec8d3`。守门人 2,100 面、8 个材质分组，环境 61,062 面。材质分组暂超正式主角 2 材质目标，2.2/2.3 必须收敛并复核。 [网格实测](phase-2/mesh-counts.json) · [源与授权](../../production/art/phase2_preview/SOURCES.md)
- **模拟实测 · HUD。** 用桌面窗口在 960 × 540、1170 × 540、1200 × 540 分别跑无内缩、左 44 px 和右 44 px，检查分组安全边界与圆形动作热区、并行摇杆和药剂操作、触控取消、任务开合、目标显示、模态遮挡和关闭后焦点恢复。真实设备的输入、安全区、字号和可达性待验。
- **本轮实测 · 窗口与资产。** Xvfb 对真实窗口发送鼠标和 Escape，旅途札记折叠、菜单开窗和关闭均通过。五张技能图共 28,094 字节，重切分后哈希一致。Compatibility 软件渲染的 960 × 540 录像包含 39 帧，Godot 记录平均渲染约 119 ms/帧。窗口交互采样峰值 RSS 为 943,124 KiB，包含完整预览场景和软件渲染进程分配。
- **本轮回归。** `make client-check` 通过 Phase 0 场景、正常客户端启动、移动入口及触控烟测。
- **此前实测 · Phase 0/1 回归。** 本地 `make check` 覆盖内容、Godot、Android 资源包、Go 竞态和 vet、双客户端、模拟触摸、PostgreSQL 故障恢复和五档受控弱网。`POSTGRES_IMAGE=postgres:16 make postgres-check` 使用本机 PostgreSQL 16.16，幂等、回滚与备份恢复通过。默认镜像拉取受网络影响，改用已存在的基础镜像和本地 PostgreSQL tag 后通过。
- **已实测 · 托管 CI 状态。** GitHub 首次运行的回归与 Android 作业失败。回归停在 `client-import`，日志缺 Godot 诊断；Android 在下载 Blender 时收到 HTTP 403。 [托管运行](https://github.com/bitallin/mini-mir/actions/runs/48727693016)
- **未验证。** 正式品质样板与人工美术签收、Android/iOS 真机、端到端 WSS、20/50/100 动态实体、包体/热衰减/内存、骨架及音画反馈。3D 候选为静态造型，材质、植被和角色细节仍有概念到引擎的落差。独立 HUD 的战斗、精英生命、任务、聊天和奖励使用模拟数据。正常入口保留真实可用的移动和连接能力。

## 产品评审项

1. **方向决议。** 2026-12-11 产品选定 A「苔门边境」。以暖石、低饱和植被与蓝披肩之间的分工作为后续制作基线。下一轮重点拉近布面和石材细节、减少草丛重复，并保住预警与场景间的明度差。
2. **HUD。** 根据产品提供的参考图，替换旧的 Godot 布局与静态 UI 合成。复拍保留同一苔门 3D 场景。角色属性、战斗、任务、聊天和奖励由本地评审数据驱动，正式业务按既定阶段接入。
3. **进入实施的条件。** 在评审记录确认 HUD 基线与优先调整项。签收后按 [专项计划](../production/PHASE_2_PLAN.md) 先完成渲染和首件生产链。Phase 3 依赖 2.7 产品验收。

## 复现

使用仓库固定的 Blender/Godot 和 Xvfb。设置 `GODOT_BIN`、`BLENDER_BIN` 指向已有可执行文件。需要和桌面证据同字形时，系统安装 Noto Sans/Serif CJK SC。

```sh
CHECK_HUD=1 VIDEO=1 xvfb-run -a -s '-screen 0 1920x1080x24' production/art/phase2_preview/capture.sh
RENDERER=mobile xvfb-run -a -s '-screen 0 1920x1080x24' production/art/phase2_preview/capture.sh build/phase2-review/mobile-pass
xvfb-run -a -s '-screen 0 1280x1200x24' production/art/phase2_preview/capture-online.sh
```

`build/phase2-review/` 包含可编辑 `.blend`、GLB、独立 Godot 工程、图像和日志。录像由 Godot Movie Maker 以 15 FPS 固定时间线导出 39 帧至 `gl_compatibility/hud-replay.avi`。该录像是 HUD 交互重放，音效与角色动作在 2.6 制作。软件 Mobile 需要有效 Vulkan ICD，旧版 Linux loader 可使用 `VK_ICD_FILENAMES` 指定本机驱动。若发生兼容回退，先检查日志中的实际渲染器。

```sh
"$GODOT_BIN" --path build/phase2-review/project --resolution 1170x540 -- mossgate --notch-left
xvfb-run -a "$GODOT_BIN" --path build/phase2-review/project --audio-driver Dummy \
  --resolution 1170x540 -- mossgate --notch-left --check-hud
NETEM_BASE_IMAGE=docker.m.daocloud.io/library/python:3.12-slim-bookworm make check
POSTGRES_IMAGE=postgres:16 make postgres-check
```
