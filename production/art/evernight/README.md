# 永夜圣域

主地图沿用 `map.embermoon_city`。中央圣坛、内缘摊位、城外道路、桥梁与五座秘境门由 Blender 生成，西路的边关门由客户端按传送配置绘制。边关继续承载野怪、首领和新手任务。

安全区是符文光环围成的中央广场，半径 16 米（占地图约 2.6%）：四座服务摊位位于广场内缘 11.4 米处，月泉传送阵在 (−10.5, 10)，引路人洛恩在 (−7, 10)，回城落点为 (6, 8)。14 座会馆沿 32.5 米环排列——四段 60° 门间各 2 座，东侧 120° 宽段排 6 座——与广场之间留出一圈可自由穿行的林间花园。

## 地形与碰撞

- 可行走区域与画面一致：内岛（到河岸平地边缘）、外岸五块分区陆地（到 87.5 米外缘）、五条石桥走廊（宽 6.2 米，贴合 7.16 米桥面与 ±3.11 米护栏内侧）。下沉河道与河岸陡坡不可行走。
- 实体障碍写入布局 `blockers`：圣坛、四座摊位（遮阳棚、外角与侧柜共 5 个圆，正面保留接近通道）、14 座会馆（每座 2 个圆覆盖屋身、角楼与台阶），以及 `plan.landscape()` 散布的冷杉、苔石与巨石（`plan.landscape_blockers()` 与 `scene.json` 同源，看到什么挡什么；蕨类可从旁穿过）。
- 道路两侧的黄铜嵌线只是铺装边缘，不再限制移动；桥面上由真实护栏阻挡。

## 重建

常规构建运行 `make content`，再运行 `make client-import`。仓库内的 `runtime` 已包含优化模型与贴图，构建无需下载素材。

调整地图时，先修改 `plan.py` 中的道路、驻点、会馆环、河岸线与景观散布或 `tools/content_pipeline/continent_content.py` 中的玩法配置。再按以下顺序同步内容、场景与地图底图（烘焙需要 Pillow 与 Godot）：

```sh
python tools/content_pipeline/generate_first_continent.py
python tools/content_pipeline/generate_atlas_content.py
make map-scene
make content
python production/art/evernight/bake_minimap.py
make client-import
```

`production/generators/evernight.py` 使用 Blender 4.5，生成地形 GLB、实例、灯光数据与 `scene.json`（含广场与圣坛地纹半径，供地面着色器使用）。外岸陆地保持整平以便行走，景观散布直接读取 `plan.landscape()`，与碰撞障碍同源。装饰物以 12 米网格分批实例化。

## 地图底图

大地图与小地图共用 `minimap.png`：`bake_minimap.py` 驱动 `apps/client/tests/evernight_map_capture.gd` 用正式 `CombatStage`（同一 GLB、套件着色器、光照和实例）渲染一张北向正交俯瞰图——范围 176 × 176 米，每米 10 像素（1760 × 1760），北为 −Z，再做亮度/对比/饱和度校正。`tools/content_pipeline/minimap.py` 将底图复制为 `apps/client/generated/minimap_embermoon_city.png`，并以 mipmap + VRAM 压缩导入，供右上角圆形雷达和“月陨舆图”全景缩放显示；NPC、传送门、传送阵和任务标记仍由客户端按数据叠加。

## 来源

- 21 个模型和 5 组 PBR 贴图来自 Poly Haven，使用 CC0 1.0。作者、来源网址和原文件校验值见 [素材清单](evernight_sources.json)。
- `evernight_sources.py` 按清单下载并验证原件至 `build/evernight/sources`。需要重新减面时，在空的 `build/evernight/models` 输出目录中通过 Blender 后台运行 `evernight_models.py`，审核后将 GLB 同步至 `runtime/models`。
- `runtime/moonstone.png` 是为圣坛生成的原创地纹，建筑、祭坛、道路与特效由项目脚本制作。
