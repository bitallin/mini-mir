# 夜幕 · 灰烬古道实拍与复评

2026-12-13 · 暗黑魔幻美术方向的首个独立 Godot 样板，待产品评审。另有独立[可操作试战](PHASE_2_TRIAL.md)。本页静态样板能操作换装预览、目标显示和 HUD。战斗数字、精英预警、掉落、任务、聊天和网络状态均为模拟数据。正常联网入口仍使用技术测试图。

![夜幕横屏样板实拍](phase-2/nightfall/hud.png)

## 评审看点

- **旧月门与灰烬古道**。摄像机保持 16.2 m 高、14 m 正交跨度。对照[原日照版](https://github.com/bitallin/mini-mir/blob/9c5d849114fd54158ffffaad1dd98474d877f4d2/docs/reports/phase-2/hud.png)，观察火光是否能指向返程门洞，右侧枯树是否影响辨别精英。超宽屏边缘场景密度仍偏低。见 [20:9 右侧模拟内缩](phase-2/nightfall/right-safe.png)。
- **换装**。点击下方“模拟换装”在[苔铁叶矛](phase-2/nightfall/common.png)与[失落月脊](phase-2/nightfall/nightfall.png)间切换。两件装备均关闭自发光，观察开环轮廓能否在战斗视野中辨认。守门人沿用旧身体比例，加装面罩、肩甲和衣料细节，成人比例与正式骨骼仍待制作。
- **精英与掉落**。用右下锁定键开关选中状态。预警扇面贴地，保留模型深度遮挡，箭头指向主角。暖金掉落光柱与扇形边缘错开。预警为静态示意，尚无真实判定与计时。另见[角色面板](phase-2/nightfall/components.png)。
- **画质**。对照 [Compatibility 标准](phase-2/nightfall/nightfall.png)、[低档](phase-2/nightfall/low.png)和 [Mobile 标准](phase-2/nightfall/mobile-standard.png)。低档关闭主光阴影、3D MSAA 与四组小烛光的局部照明，保留主火盆、接触影与预警。Mobile 指 Godot 的渲染路径，采集设备为 Linux 主机。

## 实测与缺口

Blender 4.5.17 LTS 的 bpy 环境两次导出相同 GLB，3,781,232 字节，SHA-256 为 `6873e43143907d8cd62c3f78570f6ebe11c844437917a3973f04a3c6333279b0`。12-16 修正穿门遮挡并合并角色/装备/怪物材质后重新导出，场景共 68,898 面；[网格统计](phase-2/nightfall/meshes.json)记载守门人 2,602 面且只使用 `paint`/`glow` 两个材质（普通与高阶装备各 1 个、蚀骨守林兽 2 个、Relic 1 个），地形与建筑 `Set` 保持 18 个材质组。[paint.gdshader](../../production/art/phase2_preview/godot/paint.gdshader) 以 sRGB 顶点色载入调色板颜色、alpha 标记 steel/brass 金属度（金属度 0.2、粗糙度 0.42 / 0.76），`glow` 沿用余烬自发光。正式主角 2 材质目标以顶点色版本达成，贴图合图/ORM 烘焙仍待正式资产阶段。[源与使用记录](../../production/art/phase2_preview/SOURCES.md)

Godot 4.7.2 在 Xvfb 下通过 960 × 540、1170 × 540、1200 × 540 各三种安全区的标准档模拟触控检查，低档另测三组。覆盖换装往返、取消与恢复锁定、双指药剂和摇杆、触摸取消、弹窗焦点。错误场景名、非法画质参数均以 2 退出。真机手感、亮度和可达性待验。

固定 16:9 视口，以 60 Hz 检测五秒路径，使用石材、岩石、树干和树枝的网格射线。旧月门移除右上侧 5 块拱券并将西侧大枯树外移后，穿门与路肩路线的头胸同时被挡和单射线命中均为 0/300，最长遮挡 0 秒；穿门路线末段 13/300 帧头部位于固定 16:9 视口之外，路肩出画 0/300。`occlusion-check.py` 以两条路线的零遮挡、零单射线命中为回归门槛，旧版工程按预期返回 1。此项只测几何和投影，不覆盖 HUD 遮挡或碰撞通行；跟随视野下的回程检查仍待实机。

### 桌面软件渲染样本

Linux x86-64、AMD EPYC 7542（128 逻辑核，无 cgroup 配额）、Mesa 21.2.6 llvmpipe OpenGL（LLVM 12.0.0）、Mesa llvmpipe Vulkan（LLVM 23.1.6）、960 × 540，`LP_NUM_THREADS=5`。每组合一个进程，首次绘制后预热 12 帧，再测 48 个间隔。P95 用最近秩法。本轮主机与 12-14 的 2 vCPU 配额样本环境不同，数值只作当前环境定位开销参考，不能直接比较，也无法据此判断手机帧率或选定默认档。[逐帧样本](phase-2/nightfall/render-samples.json)

| 渲染器与档位 | 首次绘制 ms | 帧间隔 P50 / P95 ms | 峰值 RSS MiB | 绘制调用 / 图元中位数 |
| --- | ---: | ---: | ---: | ---: |
| Compatibility 标准 | 2677 | 227.7 / 281.2 | 1096 | 311 / 200082 |
| Compatibility 低档 | 2254 | 80.0 / 98.7 | 978 | 267 / 101240 |
| Mobile 标准 | 2517 | 127.6 / 140.6 | 874 | 283 / 200082 |
| Mobile 低档 | 4135 | 93.6 / 107.4 | 967 | 267 / 101240 |

`render-baseline.py --breakdown` 另采 `--hide-hud` 与 `--no-lamps`（关闭 6 盏 / 低档 2 盏 OmniLight，保留光晕 Sprite3D）两组变体，各一轮 48 帧，数据见[拆分样本](phase-2/nightfall/render-breakdown.json)：

| 渲染器与档位 | 基线绘制调用 / 图元 | 隐藏 HUD 后绘制调用 / 图元 | 基线 P50 → 隐藏 HUD P50 ms | 基线 P50 → 关闭局部灯 P50 ms |
| --- | ---: | ---: | ---: | ---: |
| Compatibility 标准 | 311 / 200082 | 77 / 167642 | 227.7 → 253.6 | 161.5 |
| Compatibility 低档 | 267 / 101240 | 33 / 68800 | 80.0 → 53.1 | 49.6 |
| Mobile 标准 | 283 / 200082 | 49 / 167642 | 127.6 → 125.9 | 91.7 |
| Mobile 低档 | 267 / 101240 | 33 / 68800 | 93.6 → 77.5 | 82.7 |

优化前 HUD 约占 90–95% 的绘制调用（约 930 次），3D 场景本体仅 45–101 次。2026-12-16 将环形控件改为单次 SDF 着色器（`hud_ring.gdshader`），并把自绘 glyph 与小地图底图改为首次布局后经子视口一次性烘焙为纹理、之后单次贴图绘制：HUD 绘制调用降至 234（约 -75%）；随后把角色、装备与怪物从按 shade 分材质（守门人 9 组、装备 3+3 组、蚀骨守林兽 4 组）合并为共享 `paint`/`glow` 两个材质，场景绘制调用再降至 77（标准）/33（低档）。总绘制调用现为 Compatibility 标准 311、低档 267，Mobile 标准 283、低档 267；图元标准档 200,082、低档 101,240（合并网格使视锥/阴影裁剪粒度略粗，标准档 +622）。HUD 余下 234 次按类型主要为 51 个 Label（填充+描边各 2 次，约 102 次）与 42 个 Panel（约 42 次），其余为 glyph、环、按钮与头顶信息单次绘制；继续压缩需文字描边合并与静态底板合图，之后评估烘焙策略。关闭局部 OmniLight 不改变绘制调用与图元，但降低各档软件帧间隔；软件帧时间随主机负载波动，以上以本轮采样为准，是否削减火光数量留待美术与真机判断。

### 动态实体渲染压力（20 / 50 / 100）

`stress-baseline.py` 在同一 960 × 540 画面采样本地渲染压力阶梯：隐藏预览的原主角、守林兽和接触影，加入 N 个确定性实体——每 3 个中 1 个为带装备守门人（普通/高阶武器交替），其余 2/3 为蚀骨守林兽；按黄金角螺线铺在半径 7.2 m 圆盘，全部实体逐帧做相位正弦位移、起伏和转向循环，共享网格与合并后的 `paint`/`glow` 材质，HUD 保持显示。标准档含主光阴影与 2× MSAA，低档关闭阴影、MSAA 与四组小烛光，沿用前述档位定义。每版单轮 48 帧，[原始样本](phase-2/nightfall/render-stress.json)、[50 实体标准档画面](phase-2/nightfall/stress-50.png)：

| 渲染器与档位 | 实体 | 首次绘制 ms | 帧间隔 P50 / P95 / P99 ms | 峰值 RSS MiB | 绘制调用 / 图元中位数 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Compatibility 标准 | 20 | 2673 | 252.8 / 300.6 / 312.6 | 1108 | 402 / 247100 |
| Compatibility 标准 | 50 | 2977 | 362.5 / 435.8 / 449.5 | 1115 | 560 / 325515 |
| Compatibility 标准 | 100 | 3177 | 567.1 / 625.3 / 716.8 | 1117 | 818 / 453200 |
| Compatibility 低档 | 20 | 2302 | 99.0 / 118.4 / 120.9 | 979 | 314 / 131760 |
| Compatibility 低档 | 50 | 2422 | 85.5 / 93.4 / 99.5 | 992 | 394 / 182630 |
| Compatibility 低档 | 100 | 2225 | 123.7 / 132.6 / 134.3 | 997 | 528 / 267910 |
| Mobile 标准 | 20 | 2828 | 140.0 / 151.8 / 158.3 | 920 | 332 / 247100 |
| Mobile 标准 | 50 | 3040 | 185.5 / 214.1 / 225.8 | 919 | 420 / 325515 |
| Mobile 标准 | 100 | 2816 | 194.0 / 233.5 / 297.9 | 954 | 561 / 453200 |
| Mobile 低档 | 20 | 3876 | 110.2 / 131.1 / 133.8 | 1020 | 314 / 131760 |
| Mobile 低档 | 50 | 3896 | 119.7 / 140.4 / 156.3 | 1018 | 394 / 182630 |
| Mobile 低档 | 100 | 4003 | 144.7 / 161.9 / 165.2 | 1033 | 528 / 267910 |

绘制调用和图元为精确计数，单轮软件帧时间随主机波动（如低档 50 实体 P50 低于 20 实体），只作桌面诊断。50 实体时标准档 420–560 次调用、325,515 图元，低档 394 次调用、182,630 图元，均高于[移动端初始预算](../standards/PERFORMANCE_BUDGET.md)的 160/200k 与 100/120k 首轮阈值；20 实体标准档图元已达 247,100（20 实体低档 131,760；静态样板低档基线 101,240，含 HUD 与主场景），HUD 234 次调用仍占主要部分，每个实体再增加 2–3 次场景调用及阴影通道图元（标准档图元约为低档的 1.7 倍）。峰值 RSS 919–1,117 MiB 为桌面软件渲染进程值，含驱动与共享页，不代表设备内存或 PSS。此阶梯仅测本地克隆实体的渲染与简单循环动作，不含 AI/寻路/战斗、骨骼蒙皮，也不代表真实联机或服务端 Tick 压力；真实联机实体、服务端 20/50/100 阶梯、实机热衰减与正常联机验收仍待补齐。

即使只有静态样板，包含 HUD 和阴影通道的绘制调用仍高于移动端初始预算（低档预算 100），20 实体标准档图元也超过 200k。继续压缩 HUD 需要文字描边合并或底板/按钮结构重做（51 个 Label 各 2 次调用、42 个 Panel、28 个 Button 与 6 个 TextureRect 自身各 1 次，按钮内嵌项另计），属于 UI/美术方案取舍；场景侧需评估环境图元裁剪、远距低复杂度网格和合批策略。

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
xvfb-run -a -s '-screen 0 1280x800x24' python3 production/art/phase2_preview/stress-baseline.py \
  --godot "${GODOT_BIN:-godot}" --project build/nightfall/project --out build/nightfall/stress --repetitions 1
```

```sh
godot --path build/nightfall/project
```

追加 `-- nightfall --common` 从普通装备开始，追加 `-- nightfall --quality=low` 切换低档，追加 `--hide-hud` 隐藏 HUD，追加 `--no-lamps` 关闭局部 OmniLight。省略模式时默认构建夜幕。历史候选只在原提交中保留。`occlusion-check.py` 在无 `DISPLAY` 时自动经 Xvfb 运行，要求两条 300 采样路线零遮挡、零单射线命中并写出 `occlusion.json`。`render-baseline.py --breakdown` 在不带该参数时只产出基线 `render-samples.json`。预览追加 `--stress=N --measure-stress` 输出 `STRESS_SAMPLE`（N 取 1–200，可与 `--quality=`、`--hide-hud` 组合，`--stress=50 --snapshot=...` 可重拍压力画面）；`stress-baseline.py` 默认采两渲染器 × 两档 × `--entities 20,50,100`，每轮 12 帧预热加 48 帧并写出 `render-stress.json`。
