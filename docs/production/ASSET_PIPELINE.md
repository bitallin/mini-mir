# 美术资产生产与交付

2026-12-19 · Phase 2.2–2.3 已交付[夜幕正式资产管线](../reports/PHASE_2_3_ASSET_REVIEW.md)（9 件资产、程序化 256² albedo+ORM、显式 LOD1、24 骨骼与动作表、挂点、显式碰撞代理、来源/预算/导入校验与单点改源周期），并保留 [原创程序化音效与音频源](audio/audio.json)（见[程序化音效评审](../reports/PHASE_2_SFX.md)）。Phase 2 的独立试炼原型、候选 GLB/HUD 技能插画/着色器清单与 `make nightfall-assets` 已随原型移除，历史证据保留在 [候选资产清单与校验](../reports/PHASE_2_ASSETS.md) 与 [着色器/VFX 源清单](../reports/PHASE_2_EFFECTS.md)。字体/HUD 矢量源清单、手绘/法线/自发光贴图、动画优化与正式美术/制作签收仍待。美术指导确定样板，技术美术管理材质、骨架和导出，Godot 侧验收显示与反馈，Go 消费独立编译的逻辑数据。沿用 [工作区职责](../architecture/PROJECT_STRUCTURE.md) 和 [内容编译](CONTENT_PIPELINE.md)。

| 类别 | 源和运行交付 | 关键检查 |
| --- | --- | --- |
| 角色、NPC、怪物、装备 | Blender 可编辑源、绑定与装备接口 → GLB / Godot 贴图与配置 | 源尺寸、骨骼、权重归一、顶点无未绑、极端姿态、挂点对照、导入后的可读性 |
| 建筑、道路、植被、地形 | 坐标、拼接源、原始地块与材质 → GLB / Godot 场景；显式逻辑代理 → Schema 校验 | 接缝、遮挡、落点、导航标注、分面、图集、减面后轮廓 |
| 动画 | Blender action、约束和标记 → 烘焙动画与事件标记 | 帧率、首末帧接缝、脚落点、速度、根锁、事件时标 |
| 材质和纹理 | 调色板、手绘或烘焙 PBR 源 → Godot 材质与原生 import 配置 | 色彩空间、法线正负、UV 与接缝、通道和压缩、mipmap、透明层、渲染器对照 |
| VFX | Godot 场景、shader、贴图源与曲线 → 可预热可复用的场景 | 粒子数、同屏上限、排序、距离裁剪及低档预警保留 |
| 音频 | 录音及授权或合成参数、剪辑源 → Godot 音源、总线与事件 | 循环边缘、播放延迟、外放和耳机、同类并发、导入压缩 |
| UI | 字体授权、图标可编辑源、布局和 Token → Theme、Control 组件与纹理 | 字符覆盖、状态对比、触控尺寸、图标缩读、纹理 alpha 及体积 |

## 统一接口

- Blender 设为 Metric、1 单位 1 m、+Z 向上、+Y 为作者正前；GLB 导入 Godot 验证 +Y 上、−Z 正前、XZ 平面，并提供带箭头的方向标尺用例。应用缩放并规避骨架非均匀缩放。人形以两脚间落地为原点，场景件以底面拼接点或中心，武器以实际握点。
- Phase 2.3 先校准单一守门人骨架和一套怪物。命名用小写英文骨骼及一致的 `.l/.r` DCC 后缀，显式映射 `weapon_r`、`weapon_l`、`back` 到 Godot 骨骼附着点。装备经过至少两种握持与极端姿态，锁定握点局部变换及导出绑定姿势。动作命名参照 `idle`、`move`、`attack`、`hit`、`death`、`interact`，采样率初值 30 Hz。角色根平移留给服务端坐标；评审位移可烘焙为独立标记或合成定位。
- 不透明材质优先。底色使用 sRGB，法线和 ORM 数据使用线性；手机压缩以已有 ETC2/ASTC 导入路径分别实测。目标纹理密度按主角、背景和实际取景定标。碰撞代理用独立集合，发布时导出局部坐标、代理类型和用途，参考 [地图设计](../design/WORLD_DESIGN.md)。模型视觉网格和渲染遮挡体各有明确职责。

## 可复现交付

1. 从美术批准的同族样板出发。每条清单包含稳定 `asset.<slug>`、类别、源文件/参数版本及 seed、工具版本、依赖、来源作者、使用权和限制、审核记录、预览链接、导出/导入配置、单位原点、预算和实测。AI 图保存完整提示词、产品、版本可见信息、日期、输入权利、人工改动和发布前审查状态；外部源保存许可证及归属文本。
2. Blender MCP 交互制作用于造型与检查；批量使用固定 Blender `--background --factory-startup --python-exit-code 1`。地图和资源输出到 staging；导出并校验可读、引用存在、重复 ID、网格有效、边界、预算、数据和哈希。运行时资源采用明确导入配置；相同工具和源重复构建比较内容指纹和几何统计。版本导致非语义字节差异时保留可解释的结构基线。复用当前 `make asset`、内容编译与暂存交付方式。
3. Godot CLI 在干净目录导入并加载代表场景。固定拍摄脚本记录渲染器、镜头、灯光、分辨率和画质，再通过正常入口复验。人工确认后按同族小批生成，发现偏差在 DCC 源或设计规范上纠正。资源缺失或超预算时构建失败；正式制品由完整通过的 staging 版本提供，复用上一版制品回滚。 [验收](../standards/QUALITY_GATES.md)
4. `production/` 保管作者输入，`content/` 引用已注册 ID，`shared/` 持有跨端契约，`apps/` 仅消费对应视图，`tools/` 继续提供 CLI。首次先打通角色、一件武器、一个环境套件和一个 HUD/反馈样板，审视一次源改动到引擎可用的实际耗时。扩产前先查工具瓶颈。 [初始限额](../standards/PERFORMANCE_BUDGET.md)

现有 [Phase 0 标尺](../../production/art/fixtures/beacon.json) 与 [生成器](../../production/generators/beacon.py) 可重复生成导入、落点、朝向、碰撞与清单证据。Phase 2 的独立试炼预览工程已移除，正式资产与地图审阅继续使用 `production/art/phase2_assets/`、`production/art/phase2_3/`、`production/art/phase2_4/` 隔离预览工程与 `make phase2-*-preview`。

## Phase 2.2–2.3 资产管线（夜幕线）

- **输入与契约。** `production/art/assets/*.json` 保存 9 件资产的源参数与预算，`production/art/textures/*.json` 保存 18 个材质的 36 张 256² albedo+ORM 规格；`shared/schemas/asset.schema.json`、`asset-manifest.schema.json`、`texture-spec.schema.json` 约束注册项与产物。`content/assets/*.json` 注册稳定 ID、显示名、类别、来源、权利与导入契约（`asset.waywatcher`、`asset.moss_iron_spear`、`asset.lost_moonspine`、`asset.crown_moonspine`、`asset.ash_hound`、`asset.barkkin`、`asset.crown_lord`、`asset.waygate_arch`、`asset.feedback_pickup`）。
- **生成。** `production/generators/` 下 `asset_toolkit.py`、`character.py`、`equipment.py`、`monster.py`、`environment.py`、`feedback.py`、`map_scene.py` 由固定 Blender CLI 运行；`tools/asset_pipeline/build.py` 重新生成程序化纹理、GLB、显式 `SM_*_LOD1`、碰撞代理与清单，校验后以暂存方式发布 `build/phase2-assets/` 与 `apps/client/assets/generated/assets/`、`apps/client/generated/assets.json`；服务端目录只保留类别、版本、原点、包围与碰撞代理。`make content` 将 9 份清单与 Phase 0 标尺清单合并编译地图引用。
- **校验与预览。** `tools/asset_pipeline/{catalog,textures,change_cycle}.py` 与 `test_*.py` 覆盖清单、纹理、LOD、预算、动作表、挂点与失败路径；`production/art/phase2_assets/` 与 `production/art/phase2_3/` 为隔离 Godot 预览工程，`capture.sh` 执行导入、无头契约检查（显示面数/LOD、贴图与 ORM、骨骼/动作/握点漂移、碰撞净宽）与固定画面采集。`make phase2-asset-test` 28 项、`make phase2-preview`、`make phase2-3-preview`、`make phase2-change-cycle` 均已通过，结果见图 [2.2 评审](../reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md) 与 [2.3 评审](../reports/PHASE_2_3_ASSET_REVIEW.md)。
- **已知边界。** 仍为原创低面数程序化造型与关键帧、投影 UV、256² 程序化贴图；未启用 ETC2/ASTC/mipmap、无手绘法线/自发光贴图、动画未做尺寸优化，与 2.0/2.1 预览及正式联机表现资源尚未合流；正式美术/制作签收与真机性能待完成。

## 音频源与运行时同步

[audio.json](../../production/art/audio/audio.json) 登记 31 条原创程序化音频（15 个 `sfx.*` 战斗提示音 + 3 个 `sfx.skill_*` 职业技能音 + 2 个 `sfx.boss_*` 领主预警音 + 6 个 `sfx.step_*` 脚步地面音（草地/石面/木板各 2 个变体） + 3 个 `ui.*` 界面操作音 + 1 个 4 s 循环 `ambience.gate` + 1 个 8 s 循环 `music.nightfall`；`sfx.deny` 覆盖权威拒绝/距离不足）的 `kind` 类型、生成器、格式、时长、字节预算、SHA-256 与循环 `loop` 声明；`build_sound.py` 用标准库重建单声道 16-bit PCM WAV（环境/音乐循环以圆形平滑、整周期分音/LFO 与回卷衰减保持接缝连续，脚步按表面使用独立合成器与固定变体参数），`audio_manifest.py`/`check-audio.py` 校验 `<kind>_<clip>.wav` 命名、ID、WAV 头、负载长度、格式、哈希、预算与循环声明。`make content` 通过 [sync_runtime.py](../../tools/content_pipeline/sync_runtime.py) 从账本选取 21 条运行时白名单（环境、音乐、战斗/技能/领主/脚步/界面）校验来源字节与 SHA-256 后复制到生成目录 `apps/client/assets/combat/audio/` 并写入 `apps/client/generated/combat_audio.json`；正式客户端由 [combat_audio.gd](../../apps/client/combat/combat_audio.gd) 等脚本按权威快照差分播放 `SFX`/`UI`/`Ambience`/`Music` 四条总线并按关键提示避让。`make content-test` 同时运行账本/生成器可复现测试与运行时同步测试。详见[程序化音效](../reports/PHASE_2_SFX.md)。

下一步：把同一清单与暂存发布方式扩展到 HUD 矢量/字体制品，并补字体授权与手绘/法线/自发光贴图；评估动画导出优化、纹理压缩/mipmap 与移动 GPU 实测；完成人工美术/制作签收与正式运行时资源扩展。

## 角色空间装备资产（gear / character_space，2026-12-23）

- **契约**：`asset.schema.json`/`asset-manifest.schema.json` 类别新增 `gear`、来源新增 `character_space`；`catalog.py` 校验 `gear` 必须 `attachment_socket="character_space"`、`slot` 为 8 类防具/饰品之一、包围盒位于角色空间（y −0.05..2.2、x/z ±1）、2 材质与 LOD0/LOD1 预算。
- **生成器**：`production/generators/gear.py` 按 `production/art/assets/gear_*.json` 参数化生成 15 件原创角色空间网格（胸甲 3 风格、头盔、靴子、腰带、项链、护腕、戒指、勋章），使用 `asset_toolkit` 构建、显式 `_LOD1` 减面与确定性清单；`content/assets/gear_*.json` 注册稳定 ID/来源/权利/预览，`docs/reports/phase-2/assets/equipment-gear.png` 由 `apps/client/tests/equipment_preview.gd` 渲染三套角色外显接触表（1600×1000）。
- **验证**：资产构建发布 72 件资产（含 15 件 gear）通过；`assets_smoke.gd` 增加 `gear` 类别无骨骼/≤2 材质检查；资产管线 37 项测试通过（518.17 s）；客户端 `combat_actor.gd` 以 `set_gear_assets` 按排序去重签名增量挂载，标准/低档分别使用 LOD0/LOD1。

## 背包图标与 UI 音效（2026-12-23）

- **原创矢量图标**：`tools/content_pipeline/inventory_content.py` 维护 40 个物品/材料/消耗图形与 10 个货币/UI 图标规格，`generate_inventory_content.py` 确定性生成 `apps/client/combat/icons/items/<slug>.svg`（无外部素材/授权依赖）；`tools/content_pipeline/test_inventory_content.py` 校验重复生成逐字节一致、文件集合与物品 `icon`/货币 `icon` 引用一致。
- **程序化 UI 音效**：`production/art/audio/audio.json` 增加 `ui.use`（-8 dB）/`ui.lock`（-10 dB）/`ui.split`（-10 dB）/`ui.salvage`（-7 dB）/`ui.enhance`（-6 dB），`build_sound.py` 生成 WAV 与账本，`sync_runtime.py` 同步 26 条运行时音频及清单，`combat_audio.gd` 在 `UI` 总线按音量表播放；`production/art/audio` 7 项测试与 `make content-test` 通过。

## 第一大陆地图套件（2026-12-27）

- **源与归属**：每块大陆一套地图套件，源在 `production/art/kits/<kit>/kit.json`：贴图清单（1K CC0 PBR diffuse/normal/arm，逐件记录作者、原址、许可与 SHA-256）+ 按分区主题（`city/wild/crypt/mire/forge/frost/abyss`）给出的地表三层（`earth/road/paving`）、结构件（`paving/road/stone/stone_light/dark_stone/deep_stone/rock/wood/roof/bark`）参数与地纹（`inlay`）。第一套为 `embermoon`「余火巡夜」。地图样式 `production/art/maps/<slug>.json` 通过 `kit: {id, theme}` 引用，样式与调色板仍是唯一来源。
- **发布**：`tools/content_pipeline/sync_map_kits.py`（`make content` 调用）校验主题、表面与 CC0/哈希后，把贴图复制到 `apps/client/assets/generated/map_kit/`（512² 上限、mipmap、VRAM 压缩 S3TC/ETC2、法线按普通 RGB 压缩，30 张合计约 5.2 MB），并写 `apps/client/generated/map_kits.json`；同时为新贴图写入 `.import` 参数。`test_map_kits.py` 覆盖正常同步、篡改、未知贴图、投影、许可、颜色、地纹与越界路径。
- **运行时**：`combat_stage.gd` 的 `_map_material` 先按 `style.kit` 生成 `combat/map_kit_ground.gdshader`（顶点色 R=道路 / B=铺装三层混合）或 `combat/map_kit_surface.gdshader`（地表 XZ 平铺 + 地纹；结构件三向投影并登记到 `_cutaway_materials` 参与主角视线剖切），未覆盖的材质与无 `kit` 的旧地图继续用原纯色/原剖切/发光材质；世界空间投影不需要地图 GLB 提供 UV。色调与地纹色在线性空间传入（不带 `source_color`）。`map_kit_smoke.gd` 校验清单、贴图导入、17 张地图样式与旧地图回退。
- **地标造型**：`production/generators/embermoon_landmarks.py` 是同一套件的造型库（共用图元 + 余烬月城/边关/副本地标与陈设），`continent_map.py` 负责地表、铺装、散点并调用造型库；`Bark/Root` 材质走套件 `bark` 表面。旧地图 `nightfall_ashroad`、`crown_sanctum` 仍用 `map_scene.py`，`frostfall_outpost` 用 `continent_map.py` 但无 `kit`（纯色 + 新造型）。
- **验收与边界**：17 张第一大陆地图实机渲染见 [地图套件 · 余火巡夜](../reports/MAP_KIT_EMBERMOON.md)；树冠与冰/雪仍为纯色材质，移动端真机帧时未采集。
