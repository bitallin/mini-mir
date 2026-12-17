# Phase 2.2 · 候选资产清单与校验

2026-12-16 · Phase 2.2 首个可复现切片：把[样板来源记录](../../production/art/phase2_preview/SOURCES.md)中的程序化 GLB 资产、HUD 技能插画、来源、权利与预算变成机器可校验的清单，检查导出 GLB 的二进制几何结构，并为 Nightfall 构建提供暂存、并发锁与失败恢复。当前资产仍为**候选/内部评审**状态；正式资产目录、字体授权和产品/技术美术签收不在本轮范围；原创程序化音效与着色器/VFX 源清单分别见[程序化音效报告](PHASE_2_SFX.md)与[着色器/VFX 源清单](PHASE_2_EFFECTS.md)。

## GLB 清单与模式

[assets.json](../../production/art/phase2_preview/assets.json) 声明三个打包模式与稳定组件 ID：

| 组件 ID | 类别 | 组前缀 | 实测三角面 | 预算 | 实测材质 | 材质预算 |
| --- | --- | --- | --- | --- | --- | --- |
| `asset.nightfall.environment` | environment_kit | `Set` | 64,758 | 70,000 | 18 | 20 |
| `asset.nightfall.waywatcher` | character | `Waywatcher` | 2,602 | 4,000 | 2 | 2 |
| `asset.nightfall.common_weapon` | weapon | `Common` | 116 | 300 | 1 | 1 |
| `asset.nightfall.legendary_weapon` | weapon | `Legendary` | 178 | 300 | 1 | 1 |
| `asset.nightfall.barkkin` | monster | `Barkkin` | 1,168 | 2,000 | 2 | 2 |
| `asset.nightfall.relic` | relic | `Relic` | 76 | 300 | 1 | 1 |
| `asset.nightfall.ash_hound` | monster | `Hound` | 658 | 1,000 | 2 | 2 |

| 模式 | 资产 ID | 生成参数 | 三角面 / 预算 | 顶点 | 网格 | 材质 | GLB 字节 / 预算 | GLB SHA-256 前缀 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `nightfall` | `preview.nightfall` | 无 | 68,898 / 75,000 | 131,089 | 25 / 40 | 20 / 24 | 3,781,232 / 4,194,304 | `6873e4314390` |
| `trial` | `preview.trial` | `--trial` | 68,898 / 75,000 | 131,089 | 31 / 40 | 20 / 24 | 3,784,832 / 4,194,304 | `8b32aab8fb7f` |
| `field` | `preview.field` | `--trial --field` | 69,556 / 75,000 | 132,325 | 35 / 40 | 20 / 24 | 3,830,948 / 4,194,304 | `5a6d7cabc6a6` |

来源文件固定为 `build_nightfall.py`、`scene_parts.py`、`hound.py`、`godot/nightfall.json`，清单记录生成器参数、landscape seed 241 与 ruins seed 713、工具版本（Blender 4.5.17 LTS）以及各来源文件 SHA-256。清单声明原创程序化资产、仅内部候选评审的权利边界。新增清单及几何检查后，三个模式的 GLB 与接入前已有构建逐字节一致。

### 几何完整性

`parse_glb` 解码 GLB 的 JSON 与 BIN chunk（POSITION 浮点、索引、bufferView 偏移/步长），除网格/三角面/材质计数外还校验：

- 每个 primitive 必有 `POSITION` 与 `NORMAL`；`paint` / `glow` 材质必须带 `COLOR_0`（与现有顶点色材质约定一致；当前各模式 `paint`/`glow` primitive 全部带色，`Set` 地面也带色）。
- 所有顶点坐标有限；索引为 0/1/2/4 字节整数且不越界，索引数可被 3 整除；逐三角形叉积面积检查。
- 实测三模式：顶点全部有限，退化三角面 0，包围盒 `min = (-19.6, -1.1243, -19.6)`、`max = (19.6, 7.107, 19.6)`（米）；几何摘要随 `artifact.gltf` 写入 `waygate.asset.json`，并在改磁盘文件复验时与 GLB 逐项比对。

## HUD 技能插画清单

[textures.json](../../production/art/phase2_preview/textures.json) 登记 `pack-skill-art.sh`（ImageMagick 6.9.10-23 Q16）从两张 1254×1254 源图切分/缩放出的五张 HUD 技能插画：

| 输出 ID | 源 | 尺寸 | 字节 | 字节预算 | SHA-256 前缀 |
| --- | --- | --- | --- | --- | --- |
| `preview.hud.sword` | `grid` | 176×176 | 5,026 | 8,192 | `7f1a8431ba01` |
| `preview.hud.slash` | `grid` | 128×128 | 5,164 | 8,192 | `403f30ab60a2` |
| `preview.hud.vortex` | `grid` | 128×128 | 5,032 | 8,192 | `1c750c1db7db` |
| `preview.hud.ice` | `grid` | 128×128 | 7,316 | 8,192 | `d581c813307e` |
| `preview.hud.flare` | `flare` | 128×128 | 5,556 | 8,192 | `f5515eb0a3da` |

- 源图 `source/skill-grid.webp`（343,858 B，SHA-256 `d0601e550ccb…`）与 `source/skill-flare.webp`（263,370 B，`bc834d2e07e4…`）为项目会话内 ImageGen 生成；清单保留“模型版本与种子未提供、仅内部候选评审”的权利说明。
- `texture_manifest.py` 用纯标准库解析 WebP RIFF/VP8/VP8L/VP8X 头尺寸，校验源文件与产物的大小、尺寸、SHA-256、字节预算及相对路径；重新执行 `pack-skill-art.sh` 后五个产物哈希不变、工作区无差异。

## 校验规则

- `scene_parts.export` 在 Blender 中按组收集实际网格、三角面与材质名，调用 `asset_manifest.build_manifest()` 解析新导出的 GLB 并写出 `output/waygate.asset.json`（同目录仍保留 `meshes.json` 与可编辑 `.blend`）；`waygate.asset.json` 通过临时文件原子替换写入。
- `asset_manifest.py` 仅依赖 Python 标准库，可在 Blender 内置 Python 与开发 Python 中运行：
  - 严格读取 JSON，拒绝重复属性与非法/越界来源路径；校验 spec 组件 ID、组前缀、参数与预算字段。
  - 按组名前缀汇总组件（支持 `--trial` 拆分出的 `Waywatcher_ArmL`、`Barkkin_Head`、`Hound_A` 等子组），要求每个组件至少匹配一组、任何组只归属一个组件、不存在未声明组。
  - 检查组件的三角面/材质预算与整包的三角面/网格/材质/字节预算；预算不足时以组件/资产 ID 报错。
  - 校验来源文件 SHA-256、产物字节数/SHA-256、GLB 结构与几何完整性；独立 `check-assets.py` 可对磁盘上的 manifest 与 GLB 复验。
- 负例覆盖：未知组、缺失组件组、组件预算、整包预算、GLB 三角面不匹配、损坏 GLB 头、退化三角面、缺失 NORMAL、paint/glow 缺 COLOR_0、非有限坐标、篡改组件指标、篡改 glTF 摘要、篡改来源哈希、篡改产物字节、缺失来源、错误生成参数、重复 JSON 属性；以及 HUD 插画的尺寸/哈希/字节/预算不匹配、缺失文件、错误源引用、非法路径、坏 WebP 容器与截断 chunk。
- 独立校验 CLI：`check-assets.py`（GLB manifest）与 `check-textures.py`（HUD 插画）；`build_nightfall.py` 直接调用同一校验并在发布前完成。

## 制品暂存、并发与恢复

`asset_staging.py` 为 Nightfall 构建提供按目标隔离的完整制品发布策略；`build_nightfall.py` 把场景搭建、Blender 保存/GLB 导出与清单校验整体放进 `staged_artifacts(target, ("waygate.blend", "waygate.glb", "meshes.json", "waygate.asset.json"))` 上下文：

- 目标父目录使用 `.<target>.lock` 上的 `flock` 互斥锁串行化并发构建；每次构建在目标同级的 `.<target>.staging-*` 临时目录中生成全部制品，只有四个文件齐备且清单/几何校验通过后才发布；目标目录中的其他无关文件保持不变。
- 发布前把目标已有的同名文件移入暂存目录内的 `.backup-*`，再以 `os.replace` 逐个原子替换；发布中途抛出异常时删除已放入的新文件并恢复旧文件。新构建取得锁后会检查遗留暂存目录：发现未完成的 `.backup-*` 时按制品名单恢复上一套完整旧文件（仅移除已经放入目标的新文件；尚未触碰的旧文件保持不动），清理暂存后继续构建。
- 构建体异常、清单/几何校验失败或产物缺失发生在发布前时，目标目录保持上一套产物不变；每次构建使用新的暂存目录，重试不会叠加半成品。锁文件与暂存目录只位于构建目录，不进入源码控制。
- 单元用例（`test_asset_staging.py`，8 个）：完整集合替换且保留无关文件、主体异常不触碰旧目标、缺失制品拒绝整集发布、非法制品名、发布中途异常回滚、并发构建串行且不混合两套文件、崩溃遗留备份恢复、恢复时保留未触碰的旧文件。

## 复现与验证

```sh
make nightfall-assets
.venv/bin/python production/art/phase2_preview/check-assets.py \
  production/art/phase2_preview/assets.json \
  build/assets/phase2/nightfall/waygate.asset.json \
  build/assets/phase2/trial/waygate.asset.json \
  build/assets/phase2/field/waygate.asset.json
.venv/bin/python production/art/phase2_preview/check-textures.py \
  production/art/phase2_preview/textures.json
.venv/bin/python production/art/phase2_preview/check-audio.py \
  production/art/phase2_preview/audio.json
production/art/phase2_preview/pack-skill-art.sh && git status --short production/art/phase2_preview/godot
```

- 2026-12-17 复测：`make nightfall-assets` 通过（着色器清单并入后 36 个单元用例 + 三模式 Blender 暂存重建 + GLB/HUD/音频/着色器四个 CLI 校验）；构建输出目录不残留 `.staging-*`，仅保留隐藏锁文件。
- GLB 输出：`PASS preview.nightfall mode=nightfall triangles=68898 meshes=25 materials=20 bytes=3781232 sha256=6873e4314390`；trial 为 `68898 / 31 / 20 / 3784832 / 8b32aab8fb7f`；field 为 `69556 / 35 / 20 / 3830948 / 5a6d7cabc6a6`。
- HUD 输出：五条 `PASS preview.hud.*`，尺寸与字节预算均通过；重打包后 `git status` 无改动。
- 篡改 `preview.nightfall` 清单的 `metrics.triangles` 后，CLI 以 `Asset manifest failed: preview.nightfall: glTF geometry does not match group metrics` 退出 1。
- 资产清单由 `build_nightfall.py` 在正常 `capture.sh` 构建中自动生成；`nightfall-assets` 使用独立输出目录 `build/assets/phase2/<mode>`，不覆盖现有截图工程。

## 边界与下一步

- 已覆盖 Blender 程序化 GLB 候选资产、HUD 技能插画（源图→打包产物）、[程序化音效](PHASE_2_SFX.md)（音源合成→WAV 校验→客户端事件播放）与[着色器/VFX 源清单](PHASE_2_EFFECTS.md)（10 个源文件及脚本绑定/参数校验）；尚未覆盖 HUD 矢量绘制与字体授权。
- 几何校验覆盖坐标有限、索引合法、退化三角面、NORMAL 与顶点色属性及包围盒；尚未做完全流形/法线朝向、UV/接缝、骨架/权重/极端姿态、自交或实机渲染预算检查；现有截图与无头/窗口回归继续作为视觉证据。
- 暂存/锁/恢复当前只服务于同一主机同一目标目录的 Nightfall 构建，不等同于跨主机或文件系统级事务；其他资产类别尚未复用该暂存策略。正式资产目录审批状态流转、单点改源到引擎复验的制作耗时统计，以及正式资产 ID、字体授权与授权文本需产品/技术美术按 2.2 验收。
