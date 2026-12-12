# Phase 2.1 · 渲染与遮挡样板

2026-12-11 · 已完成桌面软件渲染对照和固定路线回放，待技术美术与设备验收。使用「苔门边境」的原生 HUD、16.2 m 相机高度和 14.0 m 正交跨度。现有标准档为独立预览的默认档。

## 画质与取景

| 档位 | 主场景设置 | 观察结果 |
| --- | --- | --- |
| 标准 | 单方向实时阴影、2048 阴影贴图请求、2× 3D MSAA 请求 | Compatibility 标准档 960 × 540 与 Phase 2.0 像素一致。阴影能看出树冠与石门深度。 |
| 低档 | 关闭方向光阴影与 3D MSAA，用两张共用材质的接触影承托角色和精英 | 名字、血条、掉落和地面目标圈可辨。草叶和石门边缘锯齿更明显，树冠层次变平。 |

使用同一场景、灯光、相机、HUD、分辨率和 GLB。GLB 3,485,400 字节，SHA-256 为 `4fde3b32ae68f939f602d6f85e8143f676404d95ca7f8e1e9d3cf8dc5d8ec8d3`。上排为 Compatibility，下排为 Mobile。左侧标准档，右侧低档。

![苔门边境双渲染器画质对照](phase-2/render/quality-matrix.jpg)

## 可见性

| 16:9 路线 | 头与胸同时被挡 | 最长连续遮挡 | 头部出画 |
| --- | --- | --- | --- |
| 穿门楼再靠近树冠 | 87 / 300 物理采样 | 0.70 秒 | 13 / 300 |
| 石门前沿路肩绕行 | 0 / 300 物理采样 | 0 秒 | 0 / 300 |

每条路线 5 秒、60 Hz 采样，使用实际导入的石材、岩石、树冠与树干网格作射线相交检查。绕行从门前进入路肩，头、胸和名字在关键帧可读。穿门路线在石门柱和树冠后仍会失去角色视线。正式地图若要求穿门，须调整门洞或前景摆位后再复拍。采样只覆盖这两条预览路线的头和胸，动画、移动碰撞及多人名称的可读性仍待正式样板。

左侧穿门，右侧绕行。 [并排回放](phase-2/render/occlusion-replay.webp)

![门楼遮挡与路肩绕行关键帧](phase-2/render/occlusion-contrast.jpg)

## 冷启动与稳态样本

环境为 Godot 4.7.2、Linux x86-64、AMD EPYC 7542、Xvfb。Compatibility 使用 Mesa 21.2.6 OpenGL llvmpipe，Mobile 使用 Vulkan 1.4.363 llvmpipe。以 `--disable-vsync` 启动，OpenGL 软件驱动报告无法切换 VSync。`LP_NUM_THREADS=8`。每档启动三个新进程，各弃用首帧和随后的 12 帧，再采 48 个帧间隔。着色器磁盘缓存沿用主机状态。

| 路径 | 首次绘制中位数（ms） | 帧间隔 P50 / P95（ms） | 峰值 RSS（MiB） | 绘制调用 / 图元 |
| --- | ---: | ---: | ---: | ---: |
| Compatibility 标准 | 2018 | 161.9 / 189.4 | 924 | 1,040 / 246,365 |
| Compatibility 低档 | 1797 | 73.8 / 87.6 | 810 | 981 / 140,231 |
| Mobile 标准 | 1942 | 95.5 / 113.7 | 672 | 1,001 / 246,365 |
| Mobile 低档 | 2972 | 77.1 / 99.1 | 761 | 981 / 140,231 |

首帧和帧间隔汇总同档三次样本，绘制调用与图元取中位数，内存取三次中最大值。低档同时切换阴影和 MSAA，帧间隔 P95 在 Compatibility 下降约 54%，在 Mobile 下降约 13%。本轮 Mobile 低档的首次绘制和 RSS 上升，需在设备上重测方能决定默认档。

原始逐帧计数与时间保留在 [采样 JSON](phase-2/render/render-samples.json)。帧间隔包含软件渲染、引擎和进程调度，绘制调用及图元是引擎总计并包含 HUD 和阴影通道。RSS 是 Linux 窗口进程的采样峰值。桌面样本只用于同环境对比，Android/iOS 帧时、热衰减、动态实体和容量留待样板进入设备及联机入口。

## 复现

先生成并导入现有苔门评审工程，再运行对照工具。软件 Mobile 可按本机条件设置 `VK_ICD_FILENAMES`。工具发现渲染器回退、错误日志、样本缺失或超时时会返回失败。

```sh
xvfb-run -a -s '-screen 0 1920x1080x24' production/art/phase2_preview/capture.sh build/phase2-render
LP_NUM_THREADS=8 xvfb-run -a -s '-screen 0 1280x800x24' \
  python3 production/art/phase2_preview/render-baseline.py --godot "$GODOT_BIN" \
  --project build/phase2-render/project --out build/phase2-render/matrix
```

回放分别使用 `--occlusion` 或 `--occlusion-verge`。输出为 Godot Movie Maker 的 12 FPS PNG 序列，日志打印对应遮挡计数。

```sh
mkdir -p build/phase2-render/route
xvfb-run -a "$GODOT_BIN" --path build/phase2-render/project --resolution 960x540 \
  --audio-driver Dummy --fixed-fps 12 --write-movie "$PWD/build/phase2-render/route/frame.png" \
  -- mossgate --occlusion
```

两档各通过 16:9、19.5:9 左安全区及 20:9 右安全区 HUD 烟测，非法画质参数退出码为 2。现有 `make client-check` 通过。正式画质档和默认渲染器继续由设备对照决定。后续用 2.2 的首件资产复跑此矩阵。
