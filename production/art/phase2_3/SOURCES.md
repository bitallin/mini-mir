# Phase 2.3 角色、武器与怪物样板来源

2026-12-15 · 所有源参数、纹理规格、生成器与注册记录均在仓库内。未使用外部模型、贴图、扫描资产或 AI 生成内容。Phase 2.2 的既有四件资产来源见 [首件资产链 SOURCES](../phase2_assets/SOURCES.md)。

| ID | 类别 | 源参数、纹理规格与生成器 | 权利与使用 | 评审状态 |
| --- | --- | --- | --- | --- |
| `asset.waywatcher`（扩展） | 角色 | `production/art/assets/waywatcher.json`，seed 241，`production/generators/character.py`；`production/art/textures/waywatcher.json` | Mini Legend 原创程序化几何与 4 张程序化贴图；新增 `move/hit/death/interact` 检查动作与三档武器适配 | 待制作评审（2.3 角色、动作与挂点） |
| `asset.lost_moonspine` | 装备（稀有） | `production/art/assets/lost_moonspine.json`，seed 53，`production/generators/equipment.py`（`moon_glaive` 风格）；`production/art/textures/lost_moonspine.json` | Mini Legend 原创程序化几何与 4 张程序化贴图（金属/缠绕材质 albedo + ORM）；用于运行时、预览与制作评审 | 待制作评审（2.3 装备与品质外显） |
| `asset.eclipse_moonspine` | 装备（高阶） | `production/art/assets/eclipse_moonspine.json`，seed 59，`production/generators/equipment.py`（`moon_glaive` 风格）；`production/art/textures/eclipse_moonspine.json` | Mini Legend 原创程序化几何与 4 张程序化贴图（金属/骨质材质 albedo + ORM）；用于运行时、预览与制作评审 | 待制作评审（2.3 装备与品质外显） |
| `asset.thornhorn_stalker` | 怪物（普通） | `production/art/assets/thornhorn_stalker.json`，seed 61，`production/generators/monster.py`；`production/art/textures/thornhorn_stalker.json` | Mini Legend 原创程序化几何与 2 张程序化贴图；共享 24 骨骼野兽骨架与 5 个检查动作 | 待制作评审（2.3 怪物骨架与动作） |
| `asset.thornhorn_elder` | 怪物（精英） | `production/art/assets/thornhorn_elder.json`，seed 67，`production/generators/monster.py`；`production/art/textures/thornhorn_elder.json` | Mini Legend 原创程序化几何与 4 张程序化贴图；分叉鹿角、背脊骨板与抬爪姿态 | 待制作评审（2.3 怪物骨架与动作） |
| `asset.mirebone_colossus` | 怪物（BOSS） | `production/art/assets/mirebone_colossus.json`，seed 79，`production/generators/monster.py`；`production/art/textures/mirebone_colossus.json` | Mini Legend 原创程序化几何与 4 张程序化贴图；BOSS 尺度大体块与共用野兽骨架 | 待制作评审（2.3 怪物骨架与动作） |

## 生成与约定

- 固定工具：Blender 4.5.17 LTS `--background --factory-startup --python-exit-code 1`，Godot 4.7.2，Python 3.11 与 jsonschema 4.26.0；PNG 由 Python 标准库 zlib 确定性生成。
- 守门人原点位于两脚之间地面，三档武器原点位于握点（`grip_at_origin`），怪物原点位于脚间地面；全部沿用 +Y 向上导出与 Godot 中 −Z 正前的约定（怪物与守门人朝向由无头导入检查核对）。
- 三档武器共享 `weapon_r` 适配契约，局部变换与默认项记录在 `content/assets/waywatcher.json` 的 `attachments`；三只怪物共享同一 24 骨骼命名集合与同一动作集合，由 `test_generators.py` 与 Godot `check.gd` 核对。
- 颜色来自源参数 sRGB 色板顶点色与程序化 albedo 贴图倍乘；ORM 约定 R 遮蔽 / G 粗糙度 / B 金属度，albedo sRGB、ORM 线性；每个资产显式生成 LOD0 与 `SM_*_LOD1`，预算包含 `texture_max_px` 与 `lod1_max_ratio`。
- 重复构建逐字节一致；源文件、纹理规格、内容注册与生成输出之间的哈希/引用关系由 `tools/asset_pipeline/catalog.py` 与 `test_catalog.py` 保护。
