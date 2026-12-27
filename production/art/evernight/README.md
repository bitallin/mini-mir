# 永夜圣域

主地图沿用 `map.embermoon_city`。中央圣坛、内缘摊位、城外道路、桥梁与五座秘境门由 Blender 生成，西路的边关门由客户端按传送配置绘制。边关继续承载野怪、首领和新手任务。

## 重建

常规构建运行 `make content`，再运行 `make client-import`。仓库内的 `runtime` 已包含优化模型与贴图，构建无需下载素材。

调整地图时，先修改 `plan.py` 中的道路和驻点或 `tools/content_pipeline/continent_content.py` 中的玩法配置。运行以下命令同步内容和小地图，烘焙小地图需要 Pillow。

```sh
python tools/content_pipeline/generate_first_continent.py
python tools/content_pipeline/generate_atlas_content.py
make map-scene
python production/art/evernight/bake_minimap.py
make content
make client-import
```

`production/generators/evernight.py` 使用 Blender 4.5，生成地形 GLB、实例与灯光数据以及离线制图数据。小地图使用世界坐标，每米 10 像素，北向为 −Z。装饰物以 12 米网格分批实例化。

## 来源

- 21 个模型和 5 组 PBR 贴图来自 Poly Haven，使用 CC0 1.0。作者、来源网址和原文件校验值见 [素材清单](evernight_sources.json)。
- `evernight_sources.py` 按清单下载并验证原件至 `build/evernight/sources`。需要重新减面时，在空的 `build/evernight/models` 输出目录中通过 Blender 后台运行 `evernight_models.py`，审核后将 GLB 同步至 `runtime/models`。
- `runtime/moonstone.png` 是为圣坛生成的原创地纹，建筑、祭坛、道路与特效由项目脚本制作。
