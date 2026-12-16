# 夜幕 · 灰烬古道实拍与复评

2026-12-13 · 暗黑魔幻美术方向的首个独立 Godot 样板，待产品评审。另有独立[可操作试战](PHASE_2_TRIAL.md)。本页静态样板能操作换装预览、目标显示和 HUD。战斗数字、精英预警、掉落、任务、聊天和网络状态均为模拟数据。正常联网入口仍使用技术测试图。

![夜幕横屏样板实拍](phase-2/nightfall/hud.png)

## 评审看点

- **旧月门与灰烬古道**。摄像机保持 16.2 m 高、14 m 正交跨度。对照[原日照版](https://github.com/bitallin/mini-mir/blob/9c5d849114fd54158ffffaad1dd98474d877f4d2/docs/reports/phase-2/hud.png)，观察火光是否能指向返程门洞，右侧枯树是否影响辨别精英。超宽屏边缘场景密度仍偏低。见 [20:9 右侧模拟内缩](phase-2/nightfall/right-safe.png)。
- **换装**。点击下方“模拟换装”在[苔铁叶矛](phase-2/nightfall/common.png)与[失落月脊](phase-2/nightfall/nightfall.png)间切换。两件装备均关闭自发光，观察开环轮廓能否在战斗视野中辨认。守门人沿用旧身体比例，加装面罩、肩甲和衣料细节，成人比例与正式骨骼仍待制作。
- **精英与掉落**。用右下锁定键开关选中状态。预警扇面贴地，保留模型深度遮挡，箭头指向主角。暖金掉落光柱与扇形边缘错开。预警为静态示意，尚无真实判定与计时。另见[角色面板](phase-2/nightfall/components.png)。
- **画质**。对照 [Compatibility 标准](phase-2/nightfall/nightfall.png)、[低档](phase-2/nightfall/low.png)和 [Mobile 标准](phase-2/nightfall/mobile-standard.png)。低档关闭主光阴影、3D MSAA 与四组小烛光的局部照明，保留主火盆、接触影与预警。Mobile 指 Godot 的渲染路径，采集设备为 Linux 主机。

## 实测与缺口

Blender 4.5.17 LTS 的 bpy 环境两次导出相同 GLB，3,739,992 字节，SHA-256 为 `ff33172bf6a91df7ce6179eacfd0d3fccc3f88296d4dcc4f9329c691a20e682e`。12-16 修正穿门遮挡后重新导出，场景共 68,898 面，其中[网格统计](phase-2/nightfall/meshes.json)记载守门人 2,602 面、9 个材质分组，装备另占 3 组。正式主角目标为 2 个材质，需合图、合批和复测。[源与使用记录](../../production/art/phase2_preview/SOURCES.md)

Godot 4.7.2 在 Xvfb 下通过 960 × 540、1170 × 540、1200 × 540 各三种安全区的标准档模拟触控检查，低档另测三组。覆盖换装往返、取消与恢复锁定、双指药剂和摇杆、触摸取消、弹窗焦点。错误场景名、非法画质参数均以 2 退出。真机手感、亮度和可达性待验。

固定 16:9 视口，以 60 Hz 检测五秒路径，使用石材、岩石、树干和树枝的网格射线。旧月门移除右上侧 5 块拱券并将西侧大枯树外移后，穿门与路肩路线的头胸同时被挡和单射线命中均为 0/300，最长遮挡 0 秒；穿门路线末段 13/300 帧头部位于固定 16:9 视口之外，路肩出画 0/300。`occlusion-check.py` 以两条路线的零遮挡、零单射线命中为回归门槛，旧版工程按预期返回 1。此项只测几何和投影，不覆盖 HUD 遮挡或碰撞通行；跟随视野下的回程检查仍待实机。

### 桌面软件渲染样本

Linux x86-64、AMD EPYC 7542（128 逻辑核，无 cgroup 配额）、Mesa 21.2.6 llvmpipe OpenGL（LLVM 12.0.0）、Mesa llvmpipe Vulkan（LLVM 23.1.6）、960 × 540，`LP_NUM_THREADS=5`。每组合一个进程，首次绘制后预热 12 帧，再测 48 个间隔。P95 用最近秩法。本轮主机与 12-14 的 2 vCPU 配额样本环境不同，数值只作当前环境定位开销参考，不能直接比较，也无法据此判断手机帧率或选定默认档。[逐帧样本](phase-2/nightfall/render-samples.json)

| 渲染器与档位 | 首次绘制 ms | 帧间隔 P50 / P95 ms | 峰值 RSS MiB | 绘制调用 / 图元中位数 |
| --- | ---: | ---: | ---: | ---: |
| Compatibility 标准 | 2584 | 227.7 / 249.2 | 991 | 335 / 199460 |
| Compatibility 低档 | 2097 | 72.7 / 81.6 | 874 | 279 / 101206 |
| Mobile 标准 | 2674 | 131.2 / 145.9 | 846 | 295 / 199460 |
| Mobile 低档 | 3742 | 88.8 / 98.0 | 915 | 279 / 101206 |

`render-baseline.py --breakdown` 另采 `--hide-hud` 与 `--no-lamps`（关闭 6 盏 / 低档 2 盏 OmniLight，保留光晕 Sprite3D）两组变体，各一轮 48 帧，数据见[拆分样本](phase-2/nightfall/render-breakdown.json)：

| 渲染器与档位 | 基线绘制调用 / 图元 | 隐藏 HUD 后绘制调用 / 图元 | 基线 P50 → 隐藏 HUD P50 ms | 基线 P50 → 关闭局部灯 P50 ms |
| --- | ---: | ---: | ---: | ---: |
| Compatibility 标准 | 335 / 199460 | 101 / 167020 | 227.7 → 224.1 | 182.0 |
| Compatibility 低档 | 279 / 101206 | 45 / 68766 | 72.7 → 65.6 | 70.4 |
| Mobile 标准 | 295 / 199460 | 61 / 167020 | 131.2 → 112.3 | 100.7 |
| Mobile 低档 | 279 / 101206 | 45 / 68766 | 88.8 → 76.1 | 69.7 |

优化前 HUD 约占 90–95% 的绘制调用（约 930 次），3D 场景本体仅 45–101 次。2026-12-16 将环形控件改为单次 SDF 着色器（`hud_ring.gdshader`），并把自绘 glyph 与小地图底图改为首次布局后经子视口一次性烘焙为纹理、之后单次贴图绘制：HUD 绘制调用降至 234（约 -75%），总图元标准档 245,638 → 199,460、低档 147,384 → 101,206，低档帧间隔 P50 118.4 → 72.7 ms，首帧耗时无可见增加。HUD 剩余 234 次主要来自 42 个 Panel（约 125 次，含边框、阴影与圆角）与 51 个 Label（约 102 次，含描边），其余在 glyph、环与按钮；继续压缩需 Panel 底板合图/9 切片与文字描边合并，之后评估场景材质合批与烘焙。关闭局部 OmniLight 不改变绘制调用与图元，但降低各档软件帧间隔；是否削减火光数量留待美术与真机判断。

即使只有静态样板，包含 HUD 和阴影通道的绘制调用仍高于[移动端初始预算](../standards/PERFORMANCE_BUDGET.md)（低档预算 100），下一步优先压缩 HUD 静态底板与文字描边。20/50/100 实体、实机温升和正常联机验收仍待补齐。

## 复现

在仓库根目录运行。需要项目固定版本的 Blender、Godot 和可用图形驱动。无界面采集用 Xvfb。最后的交互命令在有桌面的环境中单独执行。

```sh
export LP_NUM_THREADS=5
CHECK_HUD=1 xvfb-run -a -s '-screen 0 1920x1080x24' \
  production/art/phase2_preview/capture.sh build/nightfall
xvfb-run -a -s '-screen 0 1280x800x24' python3 production/art/phase2_preview/render-baseline.py \
  --godot "${GODOT_BIN:-godot}" --project build/nightfall/project --out build/nightfall/matrix --repetitions 1 --breakdown
python3 production/art/phase2_preview/occlusion-check.py --godot "${GODOT_BIN:-godot}" \
  --project build/nightfall/project --out build/nightfall/occlusion
```

```sh
godot --path build/nightfall/project
```

追加 `-- nightfall --common` 从普通装备开始，追加 `-- nightfall --quality=low` 切换低档，追加 `--hide-hud` 隐藏 HUD，追加 `--no-lamps` 关闭局部 OmniLight。省略模式时默认构建夜幕。历史候选只在原提交中保留。`occlusion-check.py` 在无 `DISPLAY` 时自动经 Xvfb 运行，要求两条 300 采样路线零遮挡、零单射线命中并写出 `occlusion.json`。`render-baseline.py --breakdown` 在不带该参数时只产出基线 `render-samples.json`。
