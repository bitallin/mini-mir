# Phase 2 完整收口计划（夜幕线，无真机条件）

2026-12-19 · 目标：在无手机条件下**完整规划并完成 Phase 2** 的全部工程交付，补齐 2.3/2.4 此前缺失的正式感资产与地图样板，并在 2.7 汇总整合、预算、构建成本与设备入口条件。美术/声画人工评审和真机实测仍按 [质量门](../standards/QUALITY_GATES.md) 保持**未验证/待签收**，不伪造人工签收或真机数据。**W1–W6 工程交付已完成**，结果与签收状态见 [Phase 2 阶段评审](../reports/PHASE_2_REVIEW.md)、[2.2 资产链评审](../reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md)、[2.3 资产评审](../reports/PHASE_2_3_ASSET_REVIEW.md)、[2.4 地图评审](../reports/PHASE_2_4_MAP_REVIEW.md) 与 [设备/人工验收清单](../reports/PHASE_2_DEVICE_CHECKLIST.md)。

## 范围与依据

- 工程范围：`docs/reports/PHASE_2_REVIEW.md`（2026-12-19）。
- 参考实现：Git 分支 `phase2-mossgate-2-4`（`5f9daac`）已验证 2.2/2.3/2.4 的资产/地图管线架构（程序化纹理与 ORM、显式 LOD1、24 骨骼蒙皮与动作表、挂点、环境碰撞代理、显式地图 layout、小地图、盲测与遮挡指标）。该分支为旧「苔门边境」日照美术方向，**不直接合并**；按夜幕暗黑魔幻方向重新配置色板、资产命名、地图命名与预览光照后接入 main。

## 工作包与验收

| 工作包 | 内容 | 验收 / 证据 | 状态 |
| --- | --- | --- | --- |
| W1 资产管线骨架 | 引入 `production/generators/asset_toolkit.py`、生成器（character/equipment/monster/environment/feedback/map_scene）、`tools/asset_pipeline/`（build/catalog/textures/change_cycle）、`shared/schemas/asset*.json` 与 `texture-spec.schema.json` | `make phase2-asset-test`：28 项（清单/失败路径 19、程序化纹理 5、Blender 生成器 4）通过；`make phase2-change-cycle` 单点改源到引擎复验 8,816 ms | 已完成 |
| W2 夜幕 2.3 资产样板 | 9 件资产：守门人（6 动作、24 骨骼、3 挂点）、苔铁叶矛/失落月脊/烬冠月脊（同握点三档）、灰烬猎犬/蚀骨守林兽/烬冠领主（共享 24 骨骼 5 动作）、断门套件、月脉光柱；程序化 256² albedo+ORM、LOD1、显式碰撞代理；夜幕暗色板与命名 | `make phase2-assets`（9 GLB 4,452,468 B、36 贴图 2,408,819 B）、`make phase2-preview`、`make phase2-3-preview`（Godot 导入、骨骼/动作/握点漂移 0.0 m、LOD/贴图/碰撞检查与截图）、[2.2 评审](../reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md)、[2.3 评审](../reports/PHASE_2_3_ASSET_REVIEW.md) | 已完成 |
| W3 夜幕 2.4 地图样板 | `map.nightfall_ashroad` 96×72 m 营地→灰烬古道→烬冠祭坛，路岔/回环/地标/遭遇槽位/BOSS 场地，`layout` 元数据、确定性 Blender 单 GLB、纯 Python 小地图、编译器 Schema 扩展、Go 边界测试、客户端 map smoke、隔离预览、8 探针盲测、6 路线遮挡指标与 AVI 录像 | `make content-test`（26 项）、`make phase2-4-preview`（场景 35,620 三角面、18 材质、1,453,344 B；盲测 8/8；切出后遮挡归零）、`make client-check`、`make server-check`；[2.4 评审](../reports/PHASE_2_4_MAP_REVIEW.md) | 已完成 |
| W4 整合与回归 | 主 `content`/`client-import` 接入新资产与地图编译；`make check`/Phase 2 门禁并入新测试；保持 Phase 1 联机、存档、弱网与 2.5/2.6 试炼回归全部通过；正常联机仍只用已验证的 Go 白名单边界 | `make content-test`、`make phase2-asset-test`、`make client-check`、`make server-check`、`make phase2-check` 通过；无回归（详见阶段评审「复现与实测」） | 已完成 |
| W5 验收与成本 | 测量构建/预览/改源耗时，记录资产规模、GLB/贴图字节、渲染样本、已知缺口；写回 `PROJECT_STATUS.md`、`ROADMAP.md`、`WORKLOG.md`、README 与阶段评审 | 报告、原始 JSON、复现命令与日志 | 已完成 |
| W6 设备替代与入口 | 产出可执行的设备验收清单（adb 安装、帧时/热衰减/PSS/触控/听感/字体/包体），明确本地替代证据与真机待验项，不伪造已验收 | [设备/人工清单](../reports/PHASE_2_DEVICE_CHECKLIST.md)，状态仍按质量门口径标注 | 已完成（清单可执行；真机条目均未验证） |

## 约束与取舍

- 不直接采用旧分支的苔门美术；所有色板、显示名、地图主题与预览光照改为夜幕暗黑魔幻方向，保留其经过测试的管线机制。
- 不改变正式联机入口的权威边界（仍为 12×12 m Phase 1 fixture 与既有 Go 白名单）；新地图只在隔离预览与编译视图/服务端边界验证，符合 2.4「正常入口适配仅接项目已支持并验证的 Go 边界」。
- 现有 2.0/2.1 Nightfall 预览与 2.5/2.6 试炼/反馈链路保持独立并通过回归；正式资产/地图作为独立可复现样板接入 Phase 2 证据链。
- 无手机条件下不宣称真机帧率、热衰减、触控手感、听感与人工美术签收；以桌面软件渲染、无头/模拟输入、静态构建与设备清单作替代并保持未验证标记。
