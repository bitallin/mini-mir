# Phase 2.0 样板来源

2026-12-11 · 内部产品评审。候选 ID 是预览内稳定标识，正式资产目录待 2.2 建立。

| ID | 类型 | 来源及使用记录 |
| --- | --- | --- |
| `preview.waygate` | 静态场景与 3D 样板 | Mini Legend 本轮原创 Blender Python 源 [build_scene.py](build_scene.py)，seed 241。包含守门人、棘角守林兽、月脉碎晶、门楼、植被及道路；脚本输出可编辑 .blend、+Y-up GLB 和分组统计。预览用。 |
| `preview.hud` | HUD 组件及矢量符形 | Mini Legend 原生 Godot 控件和自绘符形。头像由同一 3D 守门人绘制。Linux 截图使用本机 Noto Sans CJK SC，字体打包授权和字符覆盖留待 2.5 核对。 |
| `preview.hud.reference` | 产品参考 | 2026-12-11 产品提交 1672 × 941 的 PNG，SHA-256 `fb68e66d314abecb7091931975abb90550dd863f09183e3c83cf9cb353fe52dc`。WebP 副本用于评审对照。 [布局参考](../../../docs/reports/phase-2/hud-reference.webp) |
| `preview.hud.sword`、`preview.hud.slash`、`preview.hud.vortex`、`preview.hud.ice` | 技能插画 | 2026-12-11 用会话内置 ImageGen 生成原创四格图，模型版本和种子未提供。 [生成源](source/skill-grid.webp) |
| `preview.hud.flare` | 技能插画 | 同日以单独文字提示生成原创地火图，模型版本和种子未提供。 [生成源](source/skill-flare.webp) |
| `preview.variant_mossgate`、`preview.variant_cinderwatch`、`preview.variant_frostglass` | 材质候选 | 采用 [色板](godot/palettes.json)，角色、奖励和 HUD 共用颜色。素材评审使用桌面 Godot 4.7.2，生产导出使用 Blender 4.5.17 LTS。 |
| `concept.waygate_triptych` | 候选概念 | 2026-12-11 通过会话内置 ImageGen 文生图，服务未返回模型版本和 seed，无参考附件。原始 PNG 保存在会话，仓库 JPEG 为评审副本。未作为 3D 贴图或游戏资产导入。发布权利及人工风格审查待正式资产入库时确认。 [评审图](../../../docs/reports/phase-2/concept.jpg) |

竞品图片和演示以 [Art Bible 的官方链接](../../../docs/design/ART_DIRECTION.md#外部参考与取舍) 查阅。制作源和引擎场景没有引入竞品图、模型、UI 或声音。

## 概念图生成提示

> Create a professional original art direction comparison sheet for Mini Legend, an isometric landscape mobile miniature fantasy MMORPG. Landscape board, three equal wide 16:9 game-frame panels stacked vertically, edge to edge, razor clear, no HUD, no labels, no text, no fonts, no borders. The three panels must show exactly the SAME in-game orthographic 3D camera and crop, same scale, objects and composition: a weathered stone roofless waygate in the upper-left third, dirt and flagstone fork diagonally from lower left into the upper right, short terrace wall at right, a cluster of conifers and old broadleaf trees around edges, a recurring blue-mantled bronze-trimmed Waywatcher with ivory hood and leaf spear at center-left, a squat bark-and-antler creature on center-right, and a small fallen luminous faceted relic near it. The central walkable ground is clean with low-contrast details. Only art treatment changes. Panel 1 “Mossgate” warm honey sandstone, quiet fog-green foliage, mineral-blue cloth and copper, stylized hand-painted carved diorama, refined warm daylight. Panel 2 “Cinderwatch” matte slate, oxidized iron, rust red awnings, volcanic muted wine-brown earth and blue-cloaked protagonist, blocky carved relief, dry dramatic chiaroscuro. Panel 3 “Frostglass” cool soft celadon and silver-blue rock, midnight pine, teal basin, ivory inlays, jade-green ancient fantasy, crystalline accents only on props. Sophisticated scaled-down figures about 5.5 heads tall, the depth of a high-end production 3D game, painted textures and fabricated details, purposeful readable silhouettes, appealing tactile material separation, zero logos, zero text. Reference games are not to be copied, the architecture, characters and costume are original. Same ambient and sun direction for all three panels.

## 新版 HUD 插画

四格依次为金剑、金色弧斩、紫色涡流与蓝色冰爆。补充图使用深红背景上的橙白垂直地火，各图均为铺满方形的原画，使用中心轮廓，生成时排除文字、边框和数字。图像全部用于内部预览，发布前核对权利和人工风格审核。

执行 [pack-skill-art.sh](pack-skill-art.sh) 从保留的 WebP 源重新切分，使用 ImageMagick 6.9.10-23。普攻为 176 × 176，四个技能为 128 × 128。五张图共 28,094 字节，重复打包逐字节一致，资产报告确认尺寸。切分图片保持方形，Godot 渲染圆形遮罩、金边和冷却显示。
