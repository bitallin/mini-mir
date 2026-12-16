# 内容生产

策划写原始内容定义，程序维护 Schema、游戏机制和编译器，技术美术交付资产注册信息，QA 回归实例及客户端表现。发布负责人审核同版本的两端内容视图与回滚方案。

1. 为每类配置分配 `<kind>.<slug>` 类型化 ContentID。使用英文小写与下划线，显示文案独立，已持久化 ID 不复用。地图、怪物、装备、技能、NPC、任务、活动、地区及区服使用各自的命名空间。
2. 在 `content/` 编写结构化源数据，适用的 JSON Schema 放入 `shared/schemas/`。怪物定义引用属性、AI 类型、掉落表和表现资源。任务配置指定 NPC、区域与奖励，大陆配置指定地图和进入门槛。机制通过已有代码接口扩展。
3. 编译器校验 Schema、重复 ID、引用目标、数据范围、坐标和可达性。装备槽位、属性单位、掉落权重和任务依赖图随着对应领域进入生产时添加具体校验。变更影响现有角色的字段时给出兼容读取和迁移脚本。
4. 将人工定义按白名单输出公开表现数据和权威规则，三方依赖版本进入构建记录。客户端接收显示名、图标、实体呈现 ID 等需要公开的数据。服务器加载出生点、区域边界、数值、掉落表及活动规则。上线迁移与运行兼容通过协议和内容版本握手协调。
5. 预发校验内容版本、脚本迁移与包体。正式切换使用完整的不可变制品。活动窗口、灰度区服、回滚版本和审批记录跟随发布清单。

## Phase 0 可执行样例

`make content` 生成 [标尺资产](../../production/art/fixtures/beacon.json)，校验 [地图定义](../../content/maps/phase0_fixture.json) 和 [Schema](../../shared/schemas/map.schema.json)。编译检查地图 ID 唯一、出生点位于地图中心坐标系内、资产引用存在及 GLB 的 SHA-256 匹配。客户端视图进入 `apps/client/generated/maps.json`，服务端视图进入 `build/server-content/maps.json`。内容指纹由两个有序视图及资产哈希计算。测试核对重复 ID、越界、过期清单、权限字段分离与确定性。Godot 烟测通过资产引用对照实际预览，Go 运行时接入编译数据排在 Phase 1。

Schema 版本描述结构兼容性，内容指纹描述同结构中具体内容差异，协议版本描述网络语义。首版地图示例只有单个导出资产注册项。新增资产家族会扩展为经验证的资产目录，并保持客户端绑定格式。

## Phase 2.2 资产注册与目录

`content/assets/*.json` 注册外观资产的稳定 ID、类别（角色/怪物/装备/环境/反馈）、版本、生成器、源参数路径、纹理规格路径、模型/清单文件名、原点、导入配置、来源权利、审核状态、预览和角色附件契约（`attachments` 支持同插槽多件武器适配，每个插槽必须恰有一个 `default: true`）。`tools/asset_pipeline/build.py` 用 `shared/schemas/asset.schema.json`、`asset-manifest.schema.json` 与 `texture-spec.schema.json` 校验纹理规格、贴图哈希/尺寸/色彩空间、LOD 比例与包围、动作时长、生成清单、引用、预算和 GLB 哈希，再输出隔离视图：客户端目录 `apps/client/generated/assets.json` 只含展示名、类别、版本、模型路径、包围、LOD 摘要、纹理摘要、角色/怪物动作与时长、角色附件契约；服务端目录 `build/phase2-assets/server-assets.json` 只含类别、版本、包围与环境碰撞代理。两份视图共享内容指纹，失败路径与视图隔离由 `tools/asset_pipeline/test_catalog.py` 回归。

## Phase 2.4 地图元数据、小地图与营地野外样板

地图 Schema v1 保持 Phase 0 示例兼容，新增可选 `scene_glb` 与可选 `layout`。`content/maps/mossgate_border.json` 用 `layout` 显式描述 96 × 72 m 范围内的坐标约定、角色碰撞半径（0.4 m）、营地安全区、可行走区域（走廊/多边形）、阻挡体（圆/盒）、锚点（出生/回营/门/路岔/竞技场入口/退路）、地标与观察接近点、营地/主/侧道路、遭遇与 BOSS 槽位及怪物编组、遮挡体（含 `policy`：`reposition_first` 与 `fade_candidate`）、六条验证路线、小地图分辨率/原点/四个方位锚点，以及相机方位角/俯仰角/跟随·拥挤·评审跨度和遮挡处理顺序（构图摆位 → 压低相机 → 局部切出）。

`tools/content_pipeline/build_maps.py` 在 Schema 校验后做语义校验：集合内逻辑 ID 唯一、边界与出生点/安全区一致、锚点角色/数量/可行走、道路种类与路岔/入口回环、路线采样（0.5 m）位于可行走区且避开按角色半径膨胀的阻挡体、遮挡体标签引用、地标接近点可行走且无阻挡、石门与祭坛必备、遭遇组 3–5 只且首遇距门 18–24 m、最近邻间距 12–18 m、BOSS 场地约 24 × 24 m 且至少两个入口锚点、恰好一个 BOSS 槽位、小地图四方位锚点与分辨率/原点一致、相机策略顺序固定；并以 0.25 m 网格 BFS 检查出生点到锚点、地标接近点、遭遇与 BOSS 槽位的可达性。客户端视图保留展示名、预览资产、`scene` / `scene_sha256` 与 `layout`，服务端视图仍只输出白名单 `bounds_m` 与 `spawn_xz_m`；`scene_glb` 哈希计入内容版本。多个资产清单目录可一起传入编译入口。

`tools/content_pipeline/minimap.py` 用纯 Python 标准库从同一编译布局确定性输出 768 × 576 小地图底图（可行走区、安全区、道路、阻挡体/矮墙、石台/果园/树丛/岩石、地标符号与方位锚点边缘标记），与主场景共用世界坐标。`tools/content_pipeline/test_build_maps.py`（23 项）与 `test_minimap.py`（3 项）覆盖客户端/服务端视图分离、确定性、布局改动更新内容版本、缺场景、路线穿阻挡、首遇距离/编组/间距、BOSS 场地、地标接近受阻、出生点越出安全区、小地图锚点漂移、未知编组资产、重复逻辑 ID、未知入口锚点与相机策略顺序。`make content` 现同时构建资产清单与地图场景；`apps/client/tests/maps_smoke.gd` 核验编译客户端视图保留 Phase 0 示例并绑定地图场景/布局；Go 测试 `TestLoadWorldConfigAcceptsCompiledBundleWithMapSample` / `TestLoadWorldConfigRejectsInvalidSampleBoundary` 核验服务端边界加载与拒绝路径。
