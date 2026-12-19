# 内容生产

策划写原始内容定义，程序维护 Schema、游戏机制和编译器，技术美术交付资产注册信息，QA 回归实例及客户端表现。发布负责人审核同版本的两端内容视图与回滚方案。

1. 为每类配置分配 `<kind>.<slug>` 类型化 ContentID。使用英文小写与下划线，显示文案独立，已持久化 ID 不复用。地图、怪物、装备、技能、NPC、任务、活动、地区及区服使用各自的命名空间。
2. 在 `content/` 编写结构化源数据，适用的 JSON Schema 放入 `shared/schemas/`。怪物定义引用属性、AI 类型、掉落表和表现资源。任务配置指定 NPC、区域与奖励，大陆配置指定地图和进入门槛。机制通过已有代码接口扩展。
3. 编译器校验 Schema、重复 ID、引用目标、数据范围、坐标和可达性。装备槽位、属性单位、掉落权重和任务依赖图随着对应领域进入生产时添加具体校验。变更影响现有角色的字段时给出兼容读取和迁移脚本。
4. 将人工定义按白名单输出公开表现数据和权威规则，三方依赖版本进入构建记录。客户端接收显示名、图标、实体呈现 ID 等需要公开的数据。服务器加载出生点、区域边界、数值、掉落表及活动规则。上线迁移与运行兼容通过协议和内容版本握手协调。
5. 预发校验内容版本、脚本迁移与包体。正式切换使用完整的不可变制品。活动窗口、灰度区服、回滚版本和审批记录跟随发布清单。

## Phase 0 可执行样例

`make content` 生成 [标尺资产](../../production/art/fixtures/beacon.json)，校验 [地图定义](../../content/maps/phase0_fixture.json) 和 [Schema](../../shared/schemas/map.schema.json)。编译检查地图 ID 唯一、出生点位于地图中心坐标系内、`interest_radius_m` 为正数、资产引用存在及 GLB 的 SHA-256 匹配。客户端视图进入 `apps/client/generated/maps.json`，服务端视图进入 `build/server-content/maps.json`。内容指纹由两个有序视图及资产哈希计算。测试核对重复 ID、越界、过期清单、权限字段分离与确定性。Godot 烟测通过资产引用对照实际预览，Go 运行时接入编译数据排在 Phase 1。

Schema 版本描述结构兼容性，内容指纹描述同结构中具体内容差异，协议版本描述网络语义。首版地图示例只有单个导出资产注册项。新增资产家族会扩展为经验证的资产目录，并保持客户端绑定格式。

## Phase 2.2–2.4 资产与地图样板（夜幕线）

- 资产：`content/assets/*.json` 注册 9 件夜幕样板（守门人、苔铁叶矛、失落月脊、烬冠月脊、灰烬猎犬、蚀骨守林兽、烬冠领主、断门套件、月脉光柱），由 `shared/schemas/asset.schema.json` 与 `asset-manifest.schema.json` 约束；`production/art/assets/*.json` 保存源参数，`production/art/textures/*.json` 保存 256² albedo+ORM 纹理规格。`tools/asset_pipeline/build.py` 以暂存方式生成、校验并发布 GLB、清单与客户端目录 `apps/client/generated/assets.json`；服务端目录仅保留类别、版本、原点、包围与碰撞代理。
- 地图：`content/maps/nightfall_ashroad.json` 使用 [Schema](../../shared/schemas/map.schema.json) 的可选 `layout` 扩展声明 96 × 72 m 营地到灰烬古道布局（可行走区、阻挡体、锚点、地标、道路、遭遇/BOSS 槽位、遮挡体、路线、小地图、相机策略）与 `scene_glb`；`production/generators/map_scene.py` 从同一布局和 `production/art/maps/nightfall_ashroad.json` 风格参数生成单一 GLB。`tools/content_pipeline/minimap.py` 从编译布局生成同源小地图 PNG。
- 编译：`make content` 从多份资产清单（`build/content-manifests/`）解析引用并校验 SHA-256；客户端视图保留展示字段、`scene`/`scene_sha256` 与 `layout`，服务端视图严格只输出 `bounds_m`、`spawn_xz_m`、`interest_radius_m`，正常联机仍读取 `map.phase0_fixture`。`tools/content_pipeline/test_build_maps.py` 与 `test_minimap.py` 共 26 项覆盖布局语义、可达性、小地图锚点与失败路径；Go 测试验证编译 bundle 兼容与非法边界拒绝。
