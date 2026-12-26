# Mini Legend 研发约定

开始前阅读 [当前状态](docs/PROJECT_STATUS.md)、[路线图](docs/ROADMAP.md) 和任务相关的 [架构决策](docs/decisions/README.md)。检查 Git 状态、实现与现有用例。以仓库记录和可复现结果恢复工作。

- 寻根并保持简单。处理输入、失败、重试和并发边界。模块按真实职责演进，避免巨型 Manager、全局游戏状态和通用平台抽象。
- 维护可读性和品味。世界可读性、交互响应、动作反馈、美术质量与代码质量共同验收。
- 让状态归属明确。Go 服务端结算移动、战斗和奖励。Godot 管输入、同步表现与渲染。生产工具输出运行时所需的显式数据。
- 保持数据驱动。内容 ID 稳定。以 Schema 和引用校验保护内容。生成文件由参数和工具重建。AI 或外部源资产保留来源、使用权和复现记录。
- 美术改动先查[工坊](docs/reports/ART_ATELIER.md)中的同类、摘要和使用位置，优先复用或扩展。新增来源登记授权与修订，按[制作规范](docs/design/ART_ATELIER.md)重建并运行 `make art-prepare art-check`。视觉变更留同机位截图、录像与性能数据，负责人选定前保持候选隔离。
- 验证正常入口和关键失败路径。测量资产、帧时间、内存及服务端负载并记录环境。技术截图、真机体验和人工评审各自保留证据。
- 工作结束更新 [当前状态](docs/PROJECT_STATUS.md) 与 [开发日志](docs/WORKLOG.md)。记录改动原因、命令、实测结果、缺口和下一步。改变阶段边界更新路线图，改变关键技术选型补 ADR。
- 产品定位、核心玩法、美术方向、重大架构或成本变化、不可逆数据迁移及阶段目标变更需形成方案、取舍与影响，交由产品负责人验收。
- 游戏开发任务先加载 `router` 技能（`.claude/skills/router/SKILL.md`），再按它路由读取对应技能；技能集来源与更新见 [scripts/agent-skills/README.md](scripts/agent-skills/README.md)（`make skills-sync` / `make skills-check`）。外部技能仅作参考，不覆盖本文件与项目评审/验收约定。
