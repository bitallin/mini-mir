# Phase 2.2 · 着色器与程序化 VFX 源清单

2026-12-17 · Phase 2.2 补齐剩余程序化美术源类别：把 `production/art/phase2_preview/godot/` 下 10 个原创 `.gdshader` 的入口、类型、渲染模式、uniform 声明、直接引用脚本、字节预算与 SHA-256 纳入可机器校验的 [effects.json](../../production/art/phase2_preview/effects.json)。当前仍为**候选/内部评审**状态；着色器均为项目内手写源码，未引入外部着色器包、贴图或第三方着色器库。HUD 矢量/字体授权与正式签收仍待后续。

## 清单与实测

`effects.json` 声明 `schema_version: 1`、候选状态、原创权利说明、源码目录 `production/art/phase2_preview/godot`、整包预算（12 个着色器 / 32 个 uniform / 16,384 B）以及 10 个稳定 ID `fx.<name>` 的条目；每条含相对路径、类别、用途、`shader_type`、`render_modes`、`uniforms`（名称→类型）、直接引用脚本、字节数、SHA-256 与单文件 4,096 B 预算。

| ID | 类别 | 类型 / 渲染模式 | uniform | 字节 / 预算 | SHA-256 前缀 | 直接引用 |
| --- | --- | --- | --- | --- | --- | --- |
| `fx.class_ring` | vfx | spatial / `blend_add,cull_disabled,depth_draw_never,unshaded` | `age: float`、`healing: bool` | 828 / 4,096 | `6cef63378ec8` | `class_fx.gd` |
| `fx.danger` | vfx | spatial / `blend_mix,cull_disabled,depth_draw_never,unshaded` | `radius`、`inner`、`progress`: float | 821 / 4,096 | `34577746edbc` | `boss_view.gd` |
| `fx.field_fire` | vfx | spatial / `blend_add,cull_disabled,depth_draw_never,unshaded` | `age: float` | 775 / 4,096 | `866e8d6b22c5` | `field_view.gd` |
| `fx.hud_disc` | hud | canvas_item / — | — | 231 / 4,096 | `8d80af9e6ac8` | `hud_skin.gd` |
| `fx.hud_ring` | hud | canvas_item / — | `rect_size: vec2`、`primary: float` | 2,081 / 4,096 | `20c2fa566937` | `hud_ring.gd` |
| `fx.hud_vignette` | hud | canvas_item / — | `low_life`、`hurt`、`reduce_flash`: float | 1,103 / 4,096 | `14903a5ecb5e` | `hud.gd` |
| `fx.night_ground` | environment | spatial / — | `earth`、`verge`: vec4 | 940 / 4,096 | `55aa7b7e5b94` | `review.gd` |
| `fx.paint` | material | spatial / — | `plain_roughness`、`metal_roughness`、`metal_amount`: float；`dye_enabled: bool`；`dye_from_a/b`、`dye_to_a/b`: vec4 | 817 / 4,096 | `0263e0de8fe1` | `review.gd` |
| `fx.stone` | environment | spatial / — | `stone_tint: vec4` | 539 / 4,096 | `2f74a21ad317` | `review.gd` |
| `fx.telegraph` | vfx | spatial / `blend_mix,cull_disabled,depth_draw_never,unshaded` | — | 809 / 4,096 | `cef694e5296d` | `nightfall.gd` |

- 合计 10 个着色器（7 个 spatial、3 个 canvas_item）、22 个 uniform、8,944 字节，均低于单文件 4,096 B 与整包 12 / 32 / 16,384 预算。2026-12-17 为 `fx.hud_vignette` 增加 `low_life`/`hurt` 与无障碍 `reduce_flash` 三个 uniform 后同步刷新清单、哈希与整包统计（见[危殆与受击反馈](PHASE_2_DANGER.md)）。
- 渲染模式按源码声明收集后排序写入清单；无 `render_mode` 行的着色器（`fx.stone`、`fx.night_ground`、`fx.paint`、三个 HUD 着色器）记录为空列表，使用 Godot 默认值。
- 除直接 `preload`/`load` 外，还有两处间接复用不在 `consumers` 字段内：`class_fx.gd` 在战士施放地火时把技能环材质切换到 `trial.field.FIRE`（`fx.field_fire`），道士时在 `fx.class_ring` 上设置 `healing`；`duo_view.gd` 克隆 `review.gd` 生成的 `paint` 材质并设置 `dye_*`。清单的直接引用字段保持可由源码机械发现，间接参数调用由下方参数校验覆盖。

## 校验规则

- `effect_manifest.py` 仅依赖 Python 标准库：
  - 严格读取 JSON（拒绝重复属性），校验顶层与每条着色器的键集合、schema、状态、权利、安全相对路径、ID/类别/作用、排序去重的 `render_modes`/`consumers`、合法 uniform 类型、字节/哈希/预算字段；拒绝未知字段与重复路径。
  - 扫描源码目录递归收集所有 `.gdshader` 与 `.gd`：清单必须与目录内着色器集合一一对应（新源未登记或登记缺失均失败）；脚本中的 `res://` 着色器引用必须存在且不得越出目录；`consumers` 必须与脚本中 `preload`/`load` 到的直接引用脚本集合完全一致。
  - `parse_shader` 去除注释/字符串后检查 `{}`、`()`、`[]` 配平；要求且仅允许一条 `shader_type`，仅接受 `spatial` / `canvas_item`；解析 `render_mode` 标识符并要求无重复；逐条解析 `uniform` 声明的类型、名称、可选 hint/default，拒绝不支持的类型、重复 uniform、缺失分号或空声明；返回的类型/模式/uniform 表必须与清单完全一致。
  - 校验每个着色器的磁盘字节数、SHA-256 与单文件预算，并汇总整包 `shaders` / `uniforms` / `bytes` 预算。
  - 扫描所有 `.gd` 中的字面量 `set_shader_parameter("...")`：每个参数名必须存在于至少一个已登记着色器；若脚本直接引用着色器，则还必须属于其直接引用着色器的 uniform 并集（可发现拼写错误或设置到错误材质）。动态拼接路径或经变量传递的材质不在静态跟踪范围内，间接克隆调用的 `dye_*` 由全局词表覆盖。
- `check-effects.py` 输出每个着色器的 `PASS` 行（类型、模式数、uniform 数、字节、SHA-256 前缀、直接引用）以及整包摘要；失败以 `Effect manifest failed: ...` 退出 1。
- `test_effect_manifest.py`（9 例）：有效清单元数据；仓库 `effects.json` 与 Godot 源码/汇总一致；保留注释的正常解析与 11 种坏着色器（空文件、缺/重复/不支持类型、缺分号、非法或重复渲染模式、无分号/不支持类型/重复 uniform、括号不配平）；类型/模式/uniform/类别/作用/字节/哈希/单文件与整包预算不匹配；未登记源、缺失源、重复路径、越界路径；未登记直接引用脚本、缺失/越界引用、缺失 consumer；直接引用脚本设置其他着色器参数、全局未知参数与间接脚本未知参数；顶层/条目形状、重复 JSON 属性；源码改动后必须同步刷新清单。

## 复现与验证

```sh
.venv/bin/python production/art/phase2_preview/check-effects.py \
  production/art/phase2_preview/effects.json
.venv/bin/python -m unittest discover -s production/art/phase2_preview -p 'test_*.py'
make nightfall-assets
```

- 2026-12-17 复测：`check-effects.py` 输出 10 条 `PASS fx.*` 与 `PASS bundle shaders=10 uniforms=22 bytes=8944`；`make nightfall-assets` 通过 40 个单元用例（10 资产 + 8 暂存 + 4 运行时暂存 + 5 HUD 插画 + 4 音频 + 9 着色器/VFX）+ 三模式 Blender 暂存重建 + GLB/HUD/音频/着色器四个 CLI 校验。
- 负例演示：把临时清单中 `fx.paint.uniforms.plain_roughness` 改为 `vec2` 后，`check-effects.py` 退出 1 并报告 `Effect manifest failed: fx.paint: uniforms do not match source`；未修改仓库清单。

## 边界与下一步

- 本清单锁定着色器源文件内容与静态接口，不替代 Godot 导入/编译：渲染正确性、移动 GPU 兼容、变体数量、draw call/帧耗时仍由既有预览、无头回归与性能证据负责；未接独立 GLSL 语法/类型检查或着色器单元测试。
- 已覆盖 10 个 `.gdshader` 源码及其脚本绑定；不包含 HUD 矢量绘制脚本、字体授权、动画/粒子驱动脚本的内容哈希与运行时随机行为验证；着色器与脚本现随 `capture.sh` 经 `stage_project.py` 校验清单后由同一暂存集合发布（不再直接 `cp`），但 `assets.json` 仍只登记 GLB 组件。
- 正式资产目录审批状态、单点改源到引擎复验耗时、字体/矢量来源以及产品/技术美术签收仍待后续。
