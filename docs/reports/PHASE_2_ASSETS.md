# Phase 2.2 · 候选资产清单与校验

2026-12-16 · 落地 Phase 2.2 的首个可复现切片：把[样板来源记录](../../production/art/phase2_preview/SOURCES.md)中的程序化 GLB 资产、来源、权利与预算变成机器可校验的清单。当前资产仍为**候选/内部评审**状态；正式资产目录、HUD/字体/音频/VFX 源清单和产品/技术美术签收不在本轮范围。

## 清单与模式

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

| 模式 | 资产 ID | 生成参数 | 整包三角面 / 预算 | 网格 | 材质 | GLB 字节 / 预算 | GLB SHA-256 前缀 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `nightfall` | `preview.nightfall` | 无 | 68,898 / 75,000 | 25 / 40 | 20 / 24 | 3,781,232 / 4,194,304 | `6873e4314390` |
| `trial` | `preview.trial` | `--trial` | 68,898 / 75,000 | 31 / 40 | 20 / 24 | 3,784,832 / 4,194,304 | `8b32aab8fb7f` |
| `field` | `preview.field` | `--trial --field` | 69,556 / 75,000 | 35 / 40 | 20 / 24 | 3,830,948 / 4,194,304 | `5a6d7cabc6a6` |

来源文件固定为 `build_nightfall.py`、`scene_parts.py`、`hound.py`、`godot/nightfall.json`，清单记录生成器参数、landscape seed 241 与 ruins seed 713、工具版本（Blender 4.5.17 LTS）以及各来源文件 SHA-256。清单声明原创程序化资产、仅内部候选评审的权利边界。新增清单后三个模式的 GLB 与接入前已有构建逐字节一致。

## 校验规则

- `scene_parts.export` 在 Blender 中按组收集实际网格、三角面与材质名，调用 `asset_manifest.build_manifest()` 解析新导出的 GLB 并写出 `output/waygate.asset.json`（同目录仍保留 `meshes.json` 与可编辑 `.blend`）；`waygate.asset.json` 通过临时文件原子替换写入。
- `asset_manifest.py` 仅依赖 Python 标准库，可在 Blender 内置 Python 与开发 Python 中运行：
  - 严格读取 JSON，拒绝重复属性与非法/越界来源路径；校验 spec 组件 ID、组前缀、参数与预算字段。
  - 按组名前缀汇总组件（支持 `--trial` 拆分出的 `Waywatcher_ArmL`、`Barkkin_Head`、`Hound_A` 等子组），要求每个组件至少匹配一组、任何组只归属一个组件、不存在未声明组。
  - 检查组件的三角面/材质预算与整包的三角面/网格/材质/字节预算；预算不足时以组件/资产 ID 报错。
  - 解析 GLB 头、JSON chunk、accessor 计数与材质名：所有 primitive 必须为三角形模式，导出的总三角面、网格数、材质数及材质名必须与 Blender 分组统计/清单一致，且每个网格恰有一个 primitive。
  - 校验来源文件 SHA-256、产物字节数/SHA-256；独立 `check-assets.py` 可对磁盘上的 manifest 与 GLB 复验。
- 负例覆盖：未知组、缺失组件组、组件预算、整包预算、GLB 三角面不匹配、损坏 GLB 头、篡改组件指标、篡改 glTF 摘要、篡改来源哈希、篡改产物字节、缺失来源、错误生成参数、重复 JSON 属性。

## 复现与验证

```sh
make nightfall-assets
# 或单独验证已有产物
.venv/bin/python production/art/phase2_preview/check-assets.py \
  production/art/phase2_preview/assets.json \
  build/assets/phase2/nightfall/waygate.asset.json \
  build/assets/phase2/trial/waygate.asset.json \
  build/assets/phase2/field/waygate.asset.json
```

- 2026-12-16 实测：`make nightfall-assets` 通过（9 个单元用例 + 三模式 Blender 重建 + CLI 校验）。
- 输出：`PASS preview.nightfall mode=nightfall triangles=68898 meshes=25 materials=20 bytes=3781232 sha256=6873e4314390`；trial 为 `68898 / 31 / 20 / 3784832 / 8b32aab8fb7f`；field 为 `69556 / 35 / 20 / 3830948 / 5a6d7cabc6a6`。
- 篡改 `preview.nightfall` 清单的 `metrics.triangles` 后，CLI 以 `Asset manifest failed: preview.nightfall: glTF geometry does not match group metrics` 退出 1。
- 资产清单由 `build_nightfall.py` 在正常 `capture.sh` 构建中自动生成；`nightfall-assets` 使用独立输出目录 `build/assets/phase2/<mode>`，不覆盖现有截图工程。

## 边界与下一步

- 仅覆盖 Blender 程序化 GLB 候选资产及其来源/预算/结构一致性；未覆盖 HUD 矢量绘制与字体授权、AI 技能插画来源链、着色器/VFX 与音频源清单。
- 未做网格拓扑（闭合/流形/法线）、UV、骨架/权重/极端姿态、贴图压缩或实机渲染预算检查；现有截图与无头/窗口回归继续作为视觉证据。
- 未实现正式资产目录的审批状态流转、并发 staging/回滚策略与单点改源到引擎复验的制作耗时统计；正式资产 ID 与授权文本需产品/技术美术按 2.2 验收。
