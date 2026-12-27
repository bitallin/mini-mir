# 第一大陆地图套件 · 余火巡夜（方案 A 落地 + 地标造型升级）

2026-12-27 · 负责人选定候选 A「余火巡夜」后分两步落地：① 第一大陆 17 张地图接入 PBR 地表套件（7 个分区主题）并把主城/野外光照改为选定方案；② 在同一套件上重做地标与陈设造型（余烬月城、余烬边关、五系副本共用地标，以及树皮/树根材质）。旧地图（灰烬古道、烬冠圣所、凛风哨站）保持原有纯色材质。结论：本地内容与客户端测试全部通过，17 张地图在 RTX 4070 SUPER 上 960×540 实机渲染均为 60 FPS；移动端真机帧时与显存未采集。

![17 张第一大陆地图实机总览](map_kit/overview.png)

![余烬月城出生点改造前后](map_kit/before_after.png)

![地标造型（正式 GLB + 正式材质，自由机位 35°/56° 检视）](map_kit/landmarks.png)

## 1. 选型结果

| 项 | 内容 |
| --- | --- |
| 选定方案 | **A 余火巡夜**（对比板见 [map_candidates/board.png](map_candidates/board.png)） |
| 主色 | 炭青玄武岩、石灰勾缝、旧铜、余烬橙；冷底暖点 |
| 造型语言 | 缺月（断环/残月/月牙徽记）、尖拱门楣、分叉枯冠、旧铜箍与余烬火盆 |
| 地纹 | 月泉广场（余烬月城 `[0, 0]`）与野外营地（余烬边关 `[-56, 0]`）：旧铜「缺月双环 + 十二刻度」 |
| 光照 | 城市/野外改用 `background #0f1420 · ambient #8fa8cc ×0.56 · sun #ffd8ae ×0.92 · fill #7c9ac8 ×0.24 · env 饱和 1.0 / 对比 1.04`；五个副本分区沿用各自原光照 |
| 素材 | 10 套 1K PBR 贴图（diffuse / normal / arm = 30 张），全部 [Poly Haven](https://polyhaven.com) CC0 1.0，作者、原址、许可、SHA-256 记录在 `production/art/kits/embermoon/kit.json` 与各贴图目录 `SOURCE.json` |

## 2. 套件与分区主题

源：`production/art/kits/embermoon/kit.json`（贴图清单 + 7 个主题的表面参数与地纹）。每张地图样式 `production/art/maps/<slug>.json` 新增 `"kit": {"id": "embermoon", "theme": "<biome>"}`。

| 主题（地图） | 地表（裸地 / 道路 / 铺装） | 墙石 / 岩 / 木 / 瓦 | 调色来源 |
| --- | --- | --- | --- |
| `city` 余烬月城 | 灰烬土 `burned_ground_01` / 石道 `cobblestone_floor_02` / 玄武岩小方石 `cobblestone_floor_06` | 叠石墙 `castle_wall_slates` / 暗岩 `dark_rock` / 暗木板 `dark_wooden_planks` / 陶瓦 `clay_roof_tiles_03` | 候选 A 原参数 |
| `wild` 余烬边关 | 同城市（野外营地铺装 + 古道 + 灰烬土），地纹移至营地中心 | 同城市 | 候选 A 原参数 |
| `crypt` 蚀骸墓窟 | 龟裂土 `dry_ground_01` / 切石 `medieval_blocks_05` / 石道 `cobblestone_floor_02` | 同左，冷青灰调 | 原 crypt 调色板 |
| `mire` 沉雾水陵 | 灰烬土 / 切石 / 石道，苔绿暗调 | 橄榄苔绿调 | 原 mire 调色板 |
| `forge` 熔脊深坑 | 龟裂土 / 切石 / 玄武岩小方石，焦褐暗调 | 焦褐熔岩调 | 原 forge 调色板 |
| `frost` 霜鸦冰堡 | 龟裂土 / 石道 / 切石，冰蓝浅调 | 冰蓝调 | 原 frost 调色板 |
| `abyss` 深渊月井 | 灰烬土 / 切石 / 玄武岩小方石，深紫调 | 深紫调 | 原 abyss 调色板 |

七个主题统一新增 `bark` 表面（树皮 `tree_bark_03`，三向投影，色调取各主题调色板新增的 `bark` 色号），运行时同时服务 `Bark`（树干/大枝）与 `Root`（树根/次级枝）。`city/wild` 另补 `deep_stone`（暗石 ×0.72）。五个副本主题的色调乘色直接取原调色板对应材质色号，亮度按贴图均值与目标线性亮度自动校准（`brightness = target / luma(graded) / luma(tint)`），保证换贴图后各分区明度与原设计一致。

## 3. 运行时实现

- **着色器**：`apps/client/combat/map_kit_ground.gdshader`（地面三层混合：读取 `Map_Ground` 顶点色 R=道路、B=铺装；正常贴图 + 宏观明暗变化 + 粗糙度/AO）与 `map_kit_surface.gdshader`（`projection=0` 世界 XZ 平铺 + 可选地纹；`projection=1` 三向投影，结构件按世界坐标贴图，无需 UV）。共用 `map_kit_common.gdshaderinc`（sRGB 解码、调色、地纹图案、遮挡剖切）。
- **接入 `combat_stage.gd`**：`_map_material(key)` 优先按 `style.kit` 查找 `res://generated/map_kits.json` 的主题并生成套件材质（`Ground / Paving / Road / Stone / StoneLight / DarkStone / DeepStone / Rock / RockLight / Wood / Roof / Bark / Root`），未覆盖的材质（Cloth、ClothDark、Flame、Ember、Water、Lava、Rune、Star、Brass、Ice、Snow、Bone、Pine 等）与无套件样式继续走原纯色/原剖切/发光材质。结构件套件材质登记进 `_cutaway_materials`，复用既有主角视线剖切参数。`_make_lighting` 新增可选 `env_saturation / env_contrast`。
- **贴图发布**：`tools/content_pipeline/sync_map_kits.py`（已接入 `make content`）校验套件（CC0、SHA-256、主题/表面/地纹结构），把贴图复制到 `apps/client/assets/generated/map_kit/` 并写 `apps/client/generated/map_kits.json`；为每张贴图写入导入参数：**512² 上限、mipmap、VRAM 压缩（S3TC/ETC2 双格式）、法线贴图按普通 RGB 压缩**（着色器直接读 xyz）。30 张贴图导入后 S3TC + mipmap 约 5.2 MB。
- **色域约定**：套件色调/地纹颜色由 `_kit_color` 先转线性再传给不带 `source_color` 的着色器 uniform（Compatibility 渲染器实测 `source_color` 不会在脚本传参时自动转换，直接传 sRGB 会整体偏亮约 22%）。

## 4. 地标造型升级

新模块 `production/generators/embermoon_landmarks.py`：在 `map_scene` 的基础图元上补充共用图元（定向箱体、环形井壁、扁环/圆盘、竖直与平放月牙、尖拱门楣、悬旗、火盆、灯柱、垛口列、台阶、火舌簇），并按地图布局（`landmarks / blockers / occluders / safe_zone`）重建全部地标与陈设。`continent_map.py` 只保留地表、铺装、散点与场地件（芦苇、熔岩脊、晶树、骨堆、竞技场环、废墟件），其余改为调用 `lm.*`。

**余烬月城**

| 地标 | 造型 |
| --- | --- |
| 不灭月泉（广场中心 `[0,0]`） | 16 边三级石台 + 中空环形井壁（已修复旧写法顶盖封死水面的问题）+ 池水与两圈符文环 + 十边石座 + 旧铜月牙与平放月牙托起余烬焰心/星芒 + 四角灯柱 |
| 守夜堡（`[-43,-8]`） | 收分主堡 + 檐口与城垛走道 + 四角八边圆塔（陶瓦锥顶、铜箍、角旗）+ 中央望楼（四坡尖顶、铜质残月屋脊徽记、檐口垛墙）+ 面向广场（+X）的尖拱门楼（双塔小尖顶、深石门洞、木板双门与铜钉、台阶、火盆、悬旗）+ 侧墙扶壁 |
| 东市（`[41,7]`） | 三座斜棚摊棚：红/暗红条纹棚布 + 垂边、木柱横梁、木柜台与布面、罐/箱/麻袋/铜饰、地面木桶、悬挂铜灯、旗杆；广场侧灯柱与告示板；靠墙木桶与叠箱 |
| 界门广场（`[0,-24]`） | 28 边石台（中空金边 + 铺装面）+ 同心符文/旧铜/星芒三环 + 六座符文独石（与六座传送门错开 30°）+ 六座火盆 + 六座尖拱门（石柱、铜箍、符文拱心石） |
| 余烬月城城墙 | 沿安全区八边形的偏移外沿：石基 + 主体 + 浅色压顶 + 连续垛口 + 外挑扶壁；八座角楼（城垛、火盆、隔座角旗）；南北两座城门开口（`|x|<4.3`，为运行时界门拱门留位）与四座门塔（悬旗 + 火盆）；城内四角改为灯柱 + 铜月徽 |
| 城内散点 | 针叶树改用 `Bark` 树干、树根用 `Root`；墓碑加基座与残骨装饰 |

**余烬边关与副本共用地标**

| 地标 | 出现 | 造型 |
| --- | --- | --- |
| 枯冠古树 `tree_giant` | 边关 | 鼓根岩座、扭曲十边 `Bark` 主干、八条盘根 `Root`、七根分叉大枝与次枝、枝梢干苔、悬挂红/暗红符布与铜坠、树洞余烬、低枝铜灯 |
| 余烬灯祠 / 石祠 `shrine` | 边关、水陵 | 三级石台、四柱铜箍、歇山尖顶 + 屋脊 + 翘角铜饰 + 月牙脊饰、深石壁龛 + 铜盆发光焰心、两侧供石与布条 |
| 寝陵 `mausoleum/crypt` | 墓窟、水陵、霜堡、月井 | 台阶基座、扶壁石室、檐口与山墙、双坡陶瓦顶 + 屋脊铜饰、尖拱门洞与发光拱心石、木板双门、骷髅与叉骨饰、门前双火盆；霜堡主题在檐下挂冰凌 |
| 沉舟残骸 `shipwreck` | 边关 | 龙骨、九道肋骨架、残舷板、断桅与横桁、破帆布条、艉楼甲板与铜灯、散落木板与破桶 |
| 熔炉 `furnace` | 熔脊、边关 | 十二边鼓腹炉体 + 石箍铜箍、烟囱与顶部余焰、带铜框的炉口与熔光、炉前熔渣、侧石台、熔流管、炭堆与双火盆 |
| 蚀月古门 `moongate` | 边关 | 椭圆三级石台、十二楔石残环（右上缺一块）、缺口浮石与星芒、环内符文门面、台面符文环、两侧火盆石墩；环面朝向镜头方位（35°）保证俯视可读 |
| 霜鸦哨塔 `watchtower` | 边关 | 九边收分塔身 + 石箍铜箍 + 箭窗、木廊与栏板、上层塔室、冰锥顶 + 铜顶饰 + 长旗、门洞木门、悬旗、火盆 |
| 霜晶 / 冰晶簇 `ice_spire` | 霜堡、边关、月井 blocker | 七片冰晶主次错落 + 冷光晶核 + 收小的积雪底座 |
| 方尖碑 `obelisk` | 月井、边关 | 两级菱方基座、收分碑身、断角碑顶、铜箍、四面符文刻痕与晶饰 |
| 深渊晶簇 `crystal_cluster` | 月井、边关 | 岩座 + 六片主次晶柱 + 发光晶核 |
| 熔岩裂口 `lava_vent` | 熔脊、边关 | 双色熔池 + 环绕岩块与余烬 |
| 营帐 `tent` · 路牌 `signpost` | 营地、边关 | 脊线 + 暗红下摆 + 木杆横梁 + 锅灶；歪斜路牌 + 三块木牌 + 铜灯 + 石堆 |
| 野外营地陈设 | 边关 | 四角火盆 + 两处补给堆（叠箱、木桶、柴堆、麻袋） |

**修复的实现问题**：旧版 `add_fountain` / `add_portal_court` 用带顶盖的 `add_loft` 叠出池体与台面，顶盖会把水面、符文环与铺装面整个盖住（在方案 A 的亮色石材下表现为一块金色实心圆盘）；本轮改为中空环形井壁 `add_ring_wall` 与环形边框，池水、符文环、地纹全部可见。所有建模保持确定性（`random.Random(style.seed)`），清理死代码后重建 GLB 字节一致。

## 5. 改动清单

| 文件 | 说明 |
| --- | --- |
| `production/art/kits/embermoon/kit.json` + `textures/*` | 套件源（10 套 CC0 贴图 1K 原件 + 逐件 `SOURCE.json` + 7 主题参数，新增 `bark` 表面与 `tree_bark_03` 贴图） |
| `production/generators/embermoon_landmarks.py` | 新增：地标/陈设造型库与共用图元 |
| `production/generators/continent_map.py` | 地标分派全部改走造型库；新增城墙与营地陈设调用；`Bark/Root` 树木与墓碑改用新造型 |
| `tools/content_pipeline/sync_map_kits.py`、`test_map_kits.py`、Makefile `content` | 套件校验（含 `bark` 表面、30 张贴图）、客户端发布、导入参数与 3 项单测 |
| `tools/content_pipeline/continent_content.py` | `STYLE_LIGHTING` 城市/野外改为 A 方案（含 env 调整），7 主题调色板新增 `bark`，`make_map_style` 写入 `kit` 引用 |
| `production/art/maps/*.json`（17 张） | 由 `generate_first_continent.py` 重新生成（光照、`kit` 引用、`bark` 调色） |
| `production/art/maps/frostfall_outpost.json` | 调色板补 `bark`（仍无 `kit`，纯色观感不变，使用新地标造型） |
| `apps/client/combat/map_kit_{common.gdshaderinc,ground.gdshader,surface.gdshader}`、`combat_stage.gd` | 正式着色器与接入、`Bark/Root` 映射、剖切、光照调整 |
| `apps/client/tests/map_kit_smoke.gd`、Makefile `client-check` | 清单/贴图导入/17 张样式引用/`bark` 表面/旧地图回退校验 |
| `.gitattributes` | `production/art/kits/** -text` 保护贴图字节免受行尾转换 |
| `docs/reports/map_kit/`、`docs/reports/map_candidates/` | 17 张实机截图与总览、改造前后对比、地标检视板；选型对比板与候选实拍（保留作选型记录） |

## 6. 验证

| 检查 | 结果 |
| --- | --- |
| 内容管线单测 `unittest discover -s tools/content_pipeline` | 72 项通过（131 s，含套件校验 3 项） |
| 客户端无头冒烟（15 个脚本，含 `map_kit_smoke.gd`） | 全部通过 |
| 17 张第一大陆地图实机渲染（Windows 11 / RTX 4070 SUPER / OpenGL 3.3 Compatibility / 960×540，正式 `CombatStage` + 正式 GLB + HUD，`camera_bench --mode=explore --units=1`） | 全部 PASS，60 FPS；见 [map_kit/shots](map_kit/shots) 与 [overview.png](map_kit/overview.png) |
| 地图 GLB 规模（升级前 → 升级后） | 余烬月城 27,028 → 50,359 三角面（1.09 → 2.29 MB）；余烬边关 53,020 → 66,366（1.84 → 2.52 MB）；15 张副本 13.3–18.5k → 16.4–23.2k（0.39–0.66 → 0.55–0.90 MB）；`frostfall_outpost` 25,903 / 1.21 MB；旧地图两件未变 |
| 视口开销（同基准，展示机位） | 60 FPS；峰值 draw calls 97–171（月城 147 / 边关 171），峰值三角面 34.6k–173k（月城 160k / 边关 173k，含阴影级联重绘；升级前月城 67.7k） |
| 多人同屏基准（`camera_bench`，月城） | crowd 50：60 FPS，峰值 486 draw calls / 228,315 三角面；team 100：60 FPS，740 / 291,996 |
| 剖切 | `embermoon_city` 守夜堡处（hero `-49,-9`）开启剖切后屋顶与墙体正确镂空露出主角，关闭时被遮挡；新地标结构件复用套件剖切材质 |
| 构建确定性 | 清理死代码后重建 `embermoon_city`、`bonecrypt_1`，GLB 与重建前逐字节一致 |

## 7. 未完成 / 风险

1. **移动端未验证**：纹理已压到 512² VRAM 压缩（约 5.2 MB）并带 mipmap，但移动端 GPU 帧时、显存峰值与发热未采集；主城/野外 GLB 体积与三角面较升级前增加约一倍，视口三角面（含阴影）月城 160k、边关 173k，中低端机型需实测后决定是否精简垛口/火舌/散点树。
2. **部分材质仍为纯色**：树冠（`Pine/PineTip/Moss/OrchardLeaf`）、冰与雪（`Ice/IceLight/Snow`）、布与发光件按套件边界保持原纯色；针叶树在暗色地表上偏"低模锥体"，后续若继续加码可补植被贴图或换成带枝干层次的树冠。
3. **整链门禁未在本机重跑**：本轮重建了 20 张地图 GLB（含旧地图两件，输出未变）、执行 `godot --import` 与 17 张实机截图；`make check`（Linux/xvfb 依赖）、`make continent-e2e`、真实服务端联机与 `make camera-check` 未重跑。
4. **旧地图保持纯色**：灰烬古道、烬冠圣所、凛风哨站不接入套件；`frostfall_outpost` 虽用同一生成器获得新地标造型，但仍为纯色材质。
