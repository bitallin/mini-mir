# Phase 2.4 地图样板来源

2026-12-19 · 地图样板的逻辑布局、生成参数、生成器与预览代码均在仓库内，全部为 Mini Legend 原创程序化内容。未使用外部模型、贴图、扫描资产、AI 生成内容或第三方地图数据。角色、武器与怪物实例来自 Phase 2.2/2.3 同一流水线，来源分别见 [首件资产链 SOURCES](../phase2_assets/SOURCES.md) 与 [2.3 SOURCES](../phase2_3/SOURCES.md)。场景与预览按「夜幕」暗黑魔幻方向重新配置色板与光照。

| 产物 | 源与生成器 | 权利与用途 | 评审状态 |
| --- | --- | --- | --- |
| `content/maps/nightfall_ashroad.json` | 原创地图逻辑布局：96 × 72 m 边界、`interest_radius_m: 8`、营地安全区、行走区域、阻挡体、锚点、地标、主/侧道路、遭遇与 BOSS 槽位、遮挡体、路线、小地图与小地图方位锚点、相机与遮挡策略 | Mini Legend 原创地图设计；作为显式地图元数据与客户端/服务端编译输入 | 待地图评审 |
| `production/art/maps/nightfall_ashroad.json` | 场景生成风格规格：seed 2041、夜幕暗色板、地面网格/道路衰减/铺装参数、树与岩石分段参数 | Mini Legend 原创场景参数；仅供 `map_scene.py` 与预览着色器使用 | 待地图评审 |
| `production/generators/map_scene.py` → `apps/client/assets/generated/maps/nightfall_ashroad.glb` | Blender 4.5.17 LTS 固定 CLI 读取地图布局与风格规格，生成合并网格（18 个材质）并导出单一 GLB 与场景报告 | Mini Legend 原创程序化几何与顶点色；用于地图预览、碰撞/遮挡查询与场景评审 | 待地图评审 |
| `tools/content_pipeline/minimap.py` → `minimap_base.png` | 纯 Python 标准库确定性 PNG 渲染器，直接读取编译后的地图布局绘制可行走区域、道路、阻挡体、地标与四个方位锚点 | Mini Legend 原创小地图底图；用于小地图坐标/方位校验与评审 | 待地图评审 |
| 预览场景 `production/art/phase2_4/preview/` | Godot 4.7.2 隔离评审工程：地图材质映射、地面顶点色着色器 `map_ground.gdshader`、第三人称正交跟随相机、门楼局部淡出、盲测与遮挡采样脚本 | Mini Legend 原创预览代码；不进入正式运行入口 | 待地图评审 |

## 生成与约定

- 坐标与单位：米、+Y 向上、XZ 平面为地面；Blender 侧用 `godot_to_blender(x, y, z) = (x, -z, y)` 导出，使 GLB 在 Godot 中与逻辑 XZ 坐标一致。地图中心为原点，边界 X ±48 m、Z ±36 m；小地图北向为 `-z`。
- 地面为 97 × 73 顶点的网格，顶点色通道分别编码道路权重（R）、随机明暗/变化（G）与安全区铺装权重（B），由预览 `map_ground.gdshader` 混合泥土、路肩、道路与铺装颜色；所有颜色来自风格规格色板。
- 场景中的营地设施、断门占位、枯木岩台、残垣枯林与树冠、烬冠祭坛、警示地环、石墙、树丛与岩石均按布局条目位置与 seed 2041 确定性放置；`count == 1` 的遮挡体（门楼、路牌、岩台、祭坛、残垣树冠等）使用精确位置，集群在避开可行走区、阻挡体、地标与边界留边后布点。
- 小地图底图与分辨率（768 × 576，0.125 m/px，原点 [384, 288]）由编译结果直接生成，四个方位锚点世界坐标/像素映射由编译器和 Godot 地图检查共同核对；预览小地图标记由同一布局叠加。
- 重复执行 `map_scene.py` 生成同一 GLB 哈希，`minimap.py` 生成同一 PNG 字节；哈希与引用关系由 `tools/content_pipeline/test_build_maps.py`、`test_minimap.py`、`map_check.gd` 与 `maps_smoke.gd` 保护。
