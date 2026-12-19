# Phase 2.2 首件资产链来源

2026-12-19 · 所有源参数、纹理规格、生成器与注册记录均在仓库内。未使用外部模型、贴图、扫描资产或 AI 生成内容。色板按「夜幕」暗黑魔幻方向（`production/art/phase2_preview/godot/nightfall.json`）重新配置；管线机制参考已归档的 `phase2-mossgate-2-4` 分支并重新实现到夜幕线。

| ID | 类别 | 源参数、纹理规格与生成器 | 权利与使用 | 评审状态 |
| --- | --- | --- | --- | --- |
| `asset.waywatcher` | 角色 | `production/art/assets/waywatcher.json`，seed 241，`production/generators/character.py`；`production/art/textures/waywatcher.json` | Mini Legend 原创程序化几何与 4 张程序化贴图（绯红布料/冷钢金属 albedo + ORM）；用于运行时、预览与制作评审 | 待制作评审（2.3 角色、骨架与贴图） |
| `asset.moss_iron_spear` | 装备 | `production/art/assets/moss_iron_spear.json`，seed 17，`production/generators/equipment.py`；`production/art/textures/moss_iron_spear.json` | Mini Legend 原创程序化几何与 4 张程序化贴图（暗木柄/冷钢刃 albedo + ORM）；用于运行时、预览与制作评审 | 待制作评审（2.3 装备与动作） |
| `asset.waygate_arch` | 环境套件 | `production/art/assets/waygate_arch.json`，seed 241，`production/generators/environment.py`；`production/art/textures/waygate_arch.json` | Mini Legend 原创程序化几何与 6 张程序化贴图（灰石/暗铜/绯旗 albedo + ORM）；显式碰撞代理随清单发布 | 待制作评审（2.4 地图样板） |
| `asset.feedback_pickup` | 反馈样板 | `production/art/assets/feedback_pickup.json`，seed 5，`production/generators/feedback.py`；`production/art/textures/feedback_pickup.json` | Mini Legend 原创程序化几何与 4 张程序化贴图（月脉晶金/暗铜 albedo + ORM）；脉冲参数保存在源参数与预览工程 | 待制作评审（2.6 反馈样板） |

## 生成与约定

- 固定工具：Blender 4.5.17 LTS `--background --factory-startup --python-exit-code 1`，Godot 4.7.2，Python 3.11 与 jsonschema 4.26.0；PNG 由 Python 标准库 zlib 确定生成。
- 坐标系：Blender Metric、+Z 向上、+Y 为作者正前；GLB 经 +Y 向上导出，Godot 中为 +Y 上、−Z 正前、X 向右。角色原点位于两脚之间地面，武器原点位于握点，环境与反馈原点位于底面中心。
- 颜色来自源参数中的 sRGB 色板，写入顶点色 `COLOR_0`，并与程序化 albedo 贴图相乘；每个资产按预算收敛为两类材质（环境套件三类）。UV 层由确定性投影生成，供程序化 `albedo` 与 `ORM` 贴图使用；ORM 约定 R 遮蔽、G 粗糙度、B 金属度，albedo 为 sRGB、ORM 为线性。
- 纹理规格位于 `production/art/textures/*.json`，由 `shared/schemas/texture-spec.schema.json` 约束；`tools/asset_pipeline/textures.py` 生成 256 × 256 8-bit RGB PNG 并嵌入 GLB（`baseColorTexture` 与 `metallicRoughnessTexture`）。预览工程显式启用顶点色作为 albedo 倍乘并覆盖反馈自发光。
- 每个资产显式生成 LOD0 与 `SM_*_LOD1`：`lod.decimate_ratio` 为 0.65（角色、装备、怪物、反馈）和 0.72（断门），由 Blender Decimate 加 bmesh 清理生成并在清单记录节点、指标、比例与包围盒；角色 LOD1 共享骨架、蒙皮与检查动作。
- 重复构建逐字节一致：同一工具和源参数生成的 GLB、贴图与清单哈希相同。注册记录位于 `content/assets/`，由 `shared/schemas/asset.schema.json` 与 `shared/schemas/asset-manifest.schema.json` 约束。
- `asset.waywatcher` 的 `idle` 与 `attack` 是 2.2 起就有的检查动作，2.3 扩展为六动作表；`asset.moss_iron_spear` 通过 `weapon_r` 挂点装配，局部变换记录在角色注册项中。
