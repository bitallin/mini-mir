# Phase 0 评审

2026-12-10 · 工程与生产基线已交付，供产品负责人验收。交付范围包括产品定位、初始规模、系统边界、生产与验收规范，以及最小工程运行验证。

## 架构与决策

- Godot 4.7.2 与静态 GDScript，启动场景为横屏正交技术预览。Compatibility 为当前默认配置，Mobile 保留真机对照。
- Go 1.27.5 Linux 模块化单体，以区服和地图实例形成状态所有权。实时接入先选 WSS + JSON。PostgreSQL 16 负责后续角色、库存、奖励、幂等与恢复。
- Blender 4.5.17 LTS 无头批处理生成 GLB，MCP 用于交互检查。JSON Schema、资产哈希及字段白名单连接原始内容、公开视图和服务端制品。
- 产品假设为一处营地和一张野外、单职业原型、近战起步及单武器槽，先验证打怪、拾取、换装和变强。同世界的权威移动与多客户端互见排在视觉样板之前。初始试验以 24 位活跃玩家/地图和 64 会话/区服衡量架构候选。

[产品基线](../product/PRODUCT_VISION.md) · [系统架构](../architecture/SYSTEM_ARCHITECTURE.md) · [技术决策](../decisions/README.md)

## 验证结果

| 检查 | 实际结果 | 证据或命令 |
| --- | --- | --- |
| 工具 | Linux x86-64。Godot 4.7.2 官方版、Blender 4.5.17 LTS、Go 1.27.5、Python 3.11.15、jsonschema 4.26.0 | `make doctor`。下载的 Godot 和 Go 制品 SHA-256 已与发布方元数据匹配 |
| Blender MCP | 能读取 Blender 插件状态和已有未保存场景。插件协议 17，当前服务期望 19 | `get_addon_status` 与 `get_scene_info`。批处理通过本地 CLI 跑完 |
| 资产及可重复性 | 108 三角面、3 材质、8,288 字节。Blender Z-up 尺寸 0.84 × 0.84 × 1.40 m。独立目录从源重建的 GLB、资产清单与两个配置包逐字节一致 | `make asset`、`make content` 与清洁工作区构建。 [资产清单](phase-0/asset-report.json) |
| 内容 | 8 项通过。覆盖 Schema、非法 ID、重复 JSON 字段、重复 ContentID、越界、缺失引用、陈旧 GLB、两端数据分离与确定性 | `make content-test` |
| Godot | 无头导入和正式启动通过，烟测确认 GLB 绑定、三材质、Y-up 尺寸、碰撞和相机。独立目录故意改错碰撞盒后退出码为 1 | `make client-check`。附加场景、脚本编译和资源引用检查无错误 |
| 渲染预览 | 两种渲染器均输出 960 × 540 PNG。对照检查标尺轮廓、三段材质、贴地与阴影。Mobile 帧的整体明度较低 | `xvfb-run -a make preview` 及 `RENDERER=mobile`。 [Compatibility](phase-0/compatibility.png) · [Mobile](phase-0/mobile.png) |
| 服务端 | Go 竞态检测、vet 与 Linux 构建通过。实际执行构建二进制，健康端点返回 HTTP 200 和预期 JSON | `make server-check`，随后请求构建产物提供的 `/healthz` |
| 数据库 | 临时 PostgreSQL 16.16 中，同一操作重试只更新一次，另一笔事务回滚。逻辑备份及恢复后余额 7、操作记录 1 | `POSTGRES_IMAGE=postgres:16 make postgres-check`，使用本机 16.16 镜像 |
| 文档与构建复验 | 从没有 Godot 导入缓存和生成物的目录跑 `make check` 通过。GDD 检查 0 错误、0 警告 | `make check` 和 GDD 严格校验 |

桌面渲染分别使用 OpenGL Mesa 21.2.6 llvmpipe 与 Vulkan 1.4.363 软件驱动。旧版 X11/xkbcommon 报符号兼容提示，Compatibility 软件驱动也提示无法切换 VSync，两组均写出完整截图。这里的截图用于验证导入与构图，帧时间预算由目标手机验证。

## 自查与剩余风险

| 风险 | 处理与复核条件 |
| --- | --- |
| 过早增加运维复杂度 | 单体与数据库足以验证首个地图实例。用故障域、负载和区服需求决定拆分时间。跨服只定义归属与结算边界 |
| 客户端预测与服务端移动规则耦合 | 离线共用逻辑地图数据，WSS 用命令与结果传输。一旦引入坡面和阻挡，比较两端轨迹并检查服务端校正 |
| TCP 积压影响战斗响应 | Phase 1 确认 WSS 的带宽、确认延迟与旧快照积压，由实测决定是否试用 ENet 或二进制协议 |
| 内容与资产版本漂移 | 测试模式验证哈希与可重复性。Phase 1 加入启动时内容指纹、CI 和平台导出。正式发布须使用原子切换的完整版本目录 |
| 画质与资源预算未经实机确认 | 保留同场景双渲染器和目标设备矩阵，分别测包体、热衰减、帧耗时、内存和安全区。技术标尺只证明管线可用，正式美术、地图与 HUD 进入 Phase 2 评审 |
| 持久化与运维准备不足 | 整合真实游戏事务、角色会话重连、备份策略与恢复演练。临时库实验仅覆盖 SQL 幂等、回滚和逻辑备份 |
| Blender MCP 协议差 | 工具链使用 CLI。交互生产开始前安排兼容升级和复验，保留当前 Blender 会话 |
| 容量与玩法假设 | 真实同服压力、弱网、iOS/Android 出包、正式战斗、掉落、挂机及跨服均进入后续阶段的对应验收 |

## 下一阶段建议

Phase 1 优先接通两个客户端和同一个 Go 地图实例，验证权威移动、互见、断线重连及过期会话。并行建立目标设备的双渲染器测量与内部构建入口。用最小角色持久化测试补齐游戏进程到数据库的事务边界。交付门槛与执行顺序见 [Phase 1 方案](../ROADMAP.md#phase-1-实施顺序)。
