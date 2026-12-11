# 架构决策

2026-12-10 · Phase 0 基线。选型由明确的小地图、少量初期玩家、移动端覆盖、单体部署与自动化验收需求推导。设备、传输容量与运维预算按下表触发复审。

| ADR | 决定与理由 | 备选方案与复审条件 |
| --- | --- | --- |
| ADR-001 · 引擎与渲染 | 使用 Godot **4.7.2 stable** 标准版，客户端以静态 GDScript 为主。固定正交开局，Compatibility 作为可运行基线。4.7.2 是本轮核对的稳定补丁版。脚本、场景及 CLI 适合复现和面向移动的精简资源。 | Mobile 保留并行候选，使用相同构图/资源在设备矩阵实测帧时间、耗电趋势及光照表现后确定默认档。透视在正交明显影响纵深、目标辨识或取景时再试验。 [Godot 官方版本](https://godotengine.org/download/archive/4.7.2-stable/) · [渲染器特性](https://docs.godotengine.org/en/4.7/tutorials/rendering/renderers.html) |
| ADR-002 · 权威服务端 | Linux Go **1.27.5** 模块化单体。标准库实现进程与 HTTP，引入网络模块时使用每实例单写入者、固定 Tick 和有界队列。Go 有可独立构建的运行单元、竞态测试和性能工具，地图逻辑可以独立于引擎测量。 | Godot headless 可复用更多引擎碰撞和 RPC，代价是引擎运行时与客户端资产边界更难维持。Nakama 自带权威 Match 与账号、社交能力，当前单地图仍需自定义世界、归属和经济协议。后续复杂地形、社交/运营范围或团队维护成本发生实质变化时复审。 [Go 发布政策](https://go.dev/doc/devel/release) · [Godot 高级多人](https://docs.godotengine.org/en/4.7/tutorials/networking/high_level_multiplayer.html) · [Nakama 权威模式](https://heroiclabs.com/docs/nakama/concepts/multiplayer/authoritative/) |
| ADR-003 · 接入与实时消息 | HTTPS 接入、WSS + 版本化 JSON 实时协议作为 Phase 1 首选。原生 Godot WebSocketPeer 和 Go 库减少传输入门成本，便于记录数据量和重放命令。经济命令的操作键独立于传输连接。 | ENet 的不可靠状态通道在快照频率上升、弱网队首阻塞持续时有价值，需额外评估移动网络连通性、认证、加密及负载运维。按联网验收量化决策。序列化或带宽成为瓶颈时评估二进制编码。 [联网验收](../architecture/NETWORK_ARCHITECTURE.md) · [RFC 6455](https://www.rfc-editor.org/rfc/rfc6455) |
| ADR-004 · 持久化与部署 | PostgreSQL **16** 在支持期内，初始验证 **16.16**。事务、约束、备份和 WAL 有成熟工具。单游戏进程与同版本数据库作为起始 Linux 部署单元，数据库保持私网。 | SQLite 适合作为独立开发试验，采用 PostgreSQL 保持开发与区服数据一致性。按指标反馈决定是否拆区服进程，出现真实跨服交付再评估消息中间件。 [版本策略](https://www.postgresql.org/support/versioning/) · [WAL 与时间点恢复](https://www.postgresql.org/docs/16/continuous-archiving.html) |
| ADR-005 · 资产与内容管线 | Blender **4.5.17 LTS** + Blender Python + GLB，Godot 负责导入、装配与预览。生成代码和源参数进入仓库，生产产物可复现。JSON Schema 和显式白名单拆分客户端/服务端视图。MCP 服务交互预览，日志与验收脚本使用无头 CLI。 | FBX 保留给个别 DCC 交换场景，Godot 运行资源统一验证 GLB。表格、批量资产、几何压缩在具体作者或体积成本出现后接入。 [Blender CLI](https://docs.blender.org/manual/en/4.5/advanced/command_line/arguments.html) · [Godot 3D 导入](https://docs.godotengine.org/en/4.7/tutorials/assets_pipeline/importing_3d_scenes/index.html) · [glTF 2.0](https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html) |
