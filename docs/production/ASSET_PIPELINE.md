# 美术资产生产与交付

2026-12-15 · Phase 2.2 首件资产链与 Phase 2.3 首批角色/三档武器/怪物样板（含程序化纹理与显式 LOD）已实现并通过本地回归，待制作/技术美术评审。美术指导确定样板，技术美术管理材质、骨架和导出，Godot 侧验收显示与反馈，Go 消费独立编译的逻辑数据。沿用 [工作区职责](../architecture/PROJECT_STRUCTURE.md) 和 [内容编译](CONTENT_PIPELINE.md)。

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

## Phase 2.2 首件资产链

- **源与注册。** 生成参数保存在 `production/art/assets/*.json`，纹理规格在 `production/art/textures/*.json`，注册项在 `content/assets/*.json`，由 `shared/schemas/asset.schema.json`、`asset-manifest.schema.json` 与 `texture-spec.schema.json` 约束。角色、装备、环境与反馈各一件，角色注册项声明 `weapon_r` 附件及其局部变换；环境碰撞代理随生成清单发布到服务端视图。
- **纹理与 LOD。** `tools/asset_pipeline/textures.py` 按规格确定性生成 9 个材质共 18 张 256² PNG（sRGB albedo 与线性 ORM，R 遮蔽/G 粗糙度/B 金属度），由 Blender 接入材质并嵌入 GLB 的 `baseColorTexture`/`metallicRoughnessTexture`。每个资产再用固定 Blender `Decimate COLLAPSE` 与 bmesh 清理生成 `SM_*_LOD1`，清单记录两级 LOD 的节点、三角面、材质数、比例与包围盒；角色 LOD1 共享骨架与动作。预算新增 `texture_max_px` 与 `lod1_max_ratio`。
- **生成与发布。** `make phase2-assets` 调用 `tools/asset_pipeline/build.py`，先生成贴图再以固定 Blender CLI 生成到暂存目录，校验 Schema、ID、来源哈希、纹理哈希/尺寸/色彩空间、LOD 比例/包围、引用、预算、原点、网格/UV/权重和 GLB 哈希后，原子发布 GLB、清单、贴图、`apps/client/generated/assets.json` 与服务端 `build/phase2-assets/server-assets.json`。客户端视图携带 LOD 与纹理摘要，失败不替换上一版制品。
- **回归与证据。** `make phase2-asset-test` 覆盖清单/纹理/LOD/引用/预算/隔离/失败路径和 Blender 重复构建；`make phase2-preview` 在隔离 Godot 工程导入，逐级检查网格/材质贴图与 ORM 通道、骨架/挂点/动作、LOD 选择与碰撞，拍摄 16:9 标准/低档、装备面板 LOD0/LOD1 与挂点姿态截图；`make phase2-change-cycle` 实测单点改源到引擎复验耗时。记录见 [首件资产链评审](../reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md)，来源见 [SOURCES](../../production/art/phase2_assets/SOURCES.md)。
- **当前边界。** 贴图为程序化 256² albedo/ORM，无手绘/法线/自发光贴图与 ETC2/ASTC 压缩；顶点色继续作为色板倍乘，预览显式开启顶点色 albedo 与反馈自发光，运行时导入配置待 2.5/2.7 固化。LOD 为整网格减面，运行时距离切换待接入；`idle`/`attack` 为挂点检查动作，正式动画、正式美术与运行入口装配留到 2.3–2.7。

## Phase 2.3 首批角色、武器与怪物样板

- **资产范围。** 在首件链上新增守门人 `move/hit/death/interact` 检查动作（共 6 动作，30 Hz；时长写入清单与客户端目录）；`equipment.py` 支持 `leaf_spear` 与 `moon_glaive` 风格，新增稀有「失落月脊」与高阶「蚀月脊刃」（共享握点原点和 `weapon_r` 适配，默认适配通过 `attachments[].default` 显式声明）；`monster.py` 生成普通/精英/BOSS 三档怪物，共享同一套 24 骨骼命名集合与 5 个动作，体型/鹿角/牙/骨板/前爪/肩峰由源规格驱动。流水线合计 9 件资产、18 材质、36 张 256² 贴图。
- **契约与检查。** Schema 支持 `monster` 类别与 `metrics.action_lengths_s`；目录校验唯一默认武器适配、动作时长与动画列表一致、共享骨架与 LOD/纹理预算；Godot 共用 `check.gd` 检查全部 9 个 GLB 的网格/贴图/LOD、角色与怪物动作时长、三档武器跨 10 个动作采样握点漂移、怪物共享骨架与朝向、碰撞与非法参数。`production/art/phase2_3/capture.sh` 采标准/低档/关发光/灰阶阵容、武器并排与近景、怪物阵容/攻击及守门人六动作拼图。记录见 [2.3 样板评审](../reports/PHASE_2_3_ASSET_REVIEW.md)，来源见 [2.3 SOURCES](../../production/art/phase2_3/SOURCES.md)。
- **当前边界。** 三档武器已共享握点与动作表但运行时换装、图标/品质声光未接入；怪物动作与守门人新增动作为程序化检查动作；9 件 GLB 动画未做体积优化；完整构建约 22.6–23.3 s、单点改源复验 8.26 s；正式美术/动作、纹理压缩、动画优化与设备验证留待 2.3 后续与 2.4–2.7。

### 既有样例

现有 [Phase 0 标尺](../../production/art/fixtures/beacon.json) 与 [生成器](../../production/generators/beacon.py) 可重复生成导入、落点、朝向、碰撞与清单证据。Phase 2.0 的 [独立预览源](../../production/art/phase2_preview/) 输出可编辑场景、GLB 和固定渲染；其中的静态网格、材质分面与辅助 HUD 属于候选评审材料。2.2/2.3 已用角色/武器/环境/反馈与怪物样板验证骨架、多握点适配、动作表、程序化纹理材质、显式 LOD、生成清单与暂存发布；压缩纹理、动画/体积优化、运行时 LOD/换装与正式美术仍需进入 2.4–2.7 验证。

## Phase 2.4 地图场景套件

- **布局到场景。** `content/maps/mossgate_border.json` 的 `layout` 是地图空间逻辑唯一来源（可行走区、阻挡体、地标、道路、槽位、遮挡体与策略、路线、小地图与相机参数）；`production/art/maps/mossgate_border.json` 只放色板与生成参数（seed 2041）。`production/generators/map_scene.py` 用 Blender 4.5.17 LTS 固定 CLI 按布局生成单一 GLB（约 3.56 万三角面、18 个材质、约 1.45 MB），按材质合并网格，地面顶点色编码道路权重/变化/铺装权重，由 `production/art/phase2_4/preview/map_ground.gdshader` 着色。未使用外部模型或贴图，来源见 [2.4 SOURCES](../../production/art/phase2_4/SOURCES.md)。
- **遮挡策略与顺序。** 遮挡处理顺序固定为构图摆位 → 相机高度 → 局部切出：果园树冠与石台等按布局直接放在主交互线之外；仅旧月门 `occ.gate_arch` 标为 `fade_candidate`，预览中在阻挡聚焦角色时淡出门楼材质（alpha 0.22），原始遮挡仍单独保留在指标中。预约仅先以 XZ 与单加载单元验证，不新增服务端碰撞/寻路语义。
- **检查与采集。** `map_check.gd` 无头校验编译客户端/服务端视图边界、场景导入网格/三角面/材质/包围、小地图 PNG 尺寸与四方位锚点，并以布局阻挡体建立第一层碰撞体、以角色半径 0.4 m 检查全部路线采样、锚点、地标接近点与槽位无阻挡且石台/门柱可命中；`review.gd` 提供标准/低档、16:9/20:9、跟随/拥挤/评审跨度、多人、路线、遮挡、盲测与小地图模式，`capture.sh` 产出截图、路线 AVI 与指标 JSON。记录见 [地图评审](../reports/PHASE_2_4_MAP_REVIEW.md)。
- **当前边界。** 场景为原创低面数样板，只有单一地面高度与 XZ 平面移动；预览门楼局部淡出尚未接入正式渲染入口；正常联机仍使用 Phase 1 Go 测试边界，地图样板尚未接入正常入口；移动端/真机、正式动画与大规模性能仍待后续。
