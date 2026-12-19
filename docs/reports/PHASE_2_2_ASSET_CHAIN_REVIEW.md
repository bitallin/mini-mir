# Phase 2.2 · 首件资产链评审（夜幕线）

2026-12-19 · 在「夜幕」暗黑魔幻方向上补齐可复现的 Phase 2.2 资产生产与校验链：源参数、确定性程序化 256² albedo/ORM 贴图、显式 LOD1、GLB 清单与预算校验、暂存发布和 Godot 导入契约。**当前为项目原创程序化样板，待制作/技术美术评审、真机与正式资产量产签收；不替代 2.3、2.4、2.6 的正式美术和动效签收。**

![首件资产链 960 × 540 标准档](phase-2/assets/gameplay.png)

## 交付与资产

管线现覆盖 9 件夜幕样板资产（2.3 扩展后的完整阵容与数据见 [2.3 资产评审](PHASE_2_3_ASSET_REVIEW.md)）；2.2 首件链的四个资产类别：

| 资产 | 类别 | 实测 / 预算 | 纹理、LOD 与约定 |
| --- | --- | --- | --- |
| `asset.waywatcher` 守门人 | 角色 | 2,214 / 4,000 三角面；LOD1 1,438（64.95% / ≤ 70%）；2 / 2 材质；24 / 40 骨骼；GLB 825,528 / 1,048,576 字节 | 4 张 256² 贴图（布料/金属 albedo + ORM，共 278,566 字节）；脚间落地原点（高 1.66 m）；`weapon_r`、`weapon_l`、`back` 三个非变形挂点；`idle`/`attack` 起即提供，2.3 扩为六动作表（30 Hz：1.0 / 0.8 / 0.8 / 0.4 / 1.0 / 0.8 s）；GLB `38aa11e82c00114b` |
| `asset.moss_iron_spear` 苔铁叶矛 | 装备 | 488 / 600 三角面；LOD1 316（64.75% / ≤ 70%）；2 / 2 材质；GLB 323,280 / 393,216 字节 | 4 张 256² 贴图（暗木柄/冷钢，共 254,853 字节）；原点位于握点（`grip_at_origin`）；经 `weapon_r` 装配；GLB `142e8bcf327df343` |
| `asset.waygate_arch` 断门 · 半环石门套件 | 环境 | 464 / 6,000 三角面；LOD1 325（70.04% / ≤ 75%）；3 / 3 材质；GLB 476,044 / 524,288 字节 | 6 张 256² 贴图（灰石/暗铜/绯旗，共 397,235 字节）；底面中心原点，门柱净宽 1.72 m；显式导出 2 个阻挡代理与 1 个过顶代理，门洞通行净宽 1.72 m（下限 1.60 m）；GLB `bffcaa25cc9c7aec` |
| `asset.feedback_pickup` 稀有掉落 · 月脉光柱 | 反馈 | 384 / 400 三角面；LOD1 248（64.58% / ≤ 70%）；2 / 2 材质；GLB 310,020 / 327,680 字节 | 4 张 256² 贴图（晶光/暗铜，共 255,461 字节）；底面中心原点，铜环、月脉晶片与暖金光柱；脉冲周期 1.6 s、悬浮 0.04 m 由源参数驱动；GLB `13c75347ea23c19c` |

完整指标、哈希、来源、权利、审核状态与导入契约在 [资产报告](phase-2/assets/asset-report.json) 与 `content/assets/` 注册项中。生成来源与授权见 [SOURCES](../../production/art/phase2_assets/SOURCES.md)。当前 9 件资产合计 18 材质、36 张 256² 贴图（2,408,819 字节）、9 个 GLB 合计 4,452,468 字节，整包内容版本 `c7a70e5885b6eda6ff3d9c198afe4f2a15d97bcfbf6fc801d9f74ab25bf97c23`。

## 程序化纹理与 LOD

- **源规格。** `production/art/textures/*.json` 由 `shared/schemas/texture-spec.schema.json` 校验，按资产声明材质与贴图：9 个资产 18 材质共 36 张 256 × 256 8-bit RGB 贴图，每材质一张 sRGB albedo（cloth / leather / metal / stone / wood / crystal 图案）与一张线性 ORM（R 遮蔽、G 粗糙度、B 金属度）。色板全部取自「夜幕」暗黑魔幻方向（`production/art/phase2_preview/godot/nightfall.json` 与夜色系扩展），无外部贴图或 AI 生成纹理。
- **确定性生成。** `tools/asset_pipeline/textures.py` 仅用 Python 标准库 zlib/struct 生成 PNG；同一规格重复生成字节一致，GLB 内嵌 `baseColorTexture` 与 `metallicRoughnessTexture`，预览以顶点色 `COLOR_0` 乘 albedo 并覆盖反馈自发光。
- **显式 LOD1。** 每个资产生成 LOD0 与 `SM_*_LOD1`：角色、装备、怪物与反馈 `decimate_ratio` 0.65，断门 0.72；Blender Decimate 经 bmesh 清理重复/退化面并重算法线；LOD1 比例 64.34%–70.04%，均低于各自 0.70 / 0.75 预算；角色/怪物 LOD1 共享骨架、蒙皮与动作。标准档仅显示 LOD0，低档仅显示 LOD1，由 `capture.sh` 的 `VISIBLE_LOD_MESHES` 日志断言。
- **碰撞与挂点。** 断门套件导出 `post_l`、`post_r`（blocking）与 `arch_overhead`（overhead）三个显式碰撞代理，清单计算 `passage_clearance_m = 1.72 m`；守门人导出 24 骨骼与三个挂点，三档武器共享 `weapon_r` 局部变换（握点漂移 0.0 m）。

## 画面

| 用途 | 图像 |
| --- | --- |
| 2.2 标准档首件链（Compatibility，960 × 540，LOD0） | [gameplay](phase-2/assets/gameplay.png) |
| 低档（关阴影/MSAA、接触影、全部 LOD1） | [low](phase-2/assets/low.png) |
| 装备面板标准档 / 低档 LOD1 对照 | [panel](phase-2/assets/panel.png) · [panel-lod1](phase-2/assets/panel-lod1.png) · [equipment-panel-lod-pair](phase-2/assets/equipment-panel-lod-pair.png) |
| 挂点姿态（idle / attack） | [attachment-poses](phase-2/assets/attachment-poses.png) |
| 画质对照 | [quality-pair](phase-2/assets/quality-pair.png) |

2.3 阵容标准/低档/关发光/灰阶、三档武器、近景与六动作拼图见 [2.3 评审](PHASE_2_3_ASSET_REVIEW.md)。

## 自动化与失败路径

- **资产清单/纹理/LOD 契约（`tools/asset_pipeline/test_catalog.py`，19 项）。** 覆盖注册项 Schema、源文件/纹理规格引用、附件契约（每插槽唯一默认项、重复项拒绝）、角色/怪物动作时长与清单一致、清单与 GLB 哈希/字节/材质/纹理/LOD/包围/原点、预算与碰撞代理；负例含源改动未重建、未知组、缺失文件、预算/纹理/动画/LOD 篡改与越界路径。
- **程序化纹理（`test_textures.py`，5 项）。** 9 个资产、18 材质 albedo+ORM 覆盖、36 张贴图确定性重建、ORM 通道范围、非法规格与负例。
- **Blender 生成器（`test_generators.py`，4 项）。** 守门人与叶矛重复构建逐字节一致；超预算/过宽/生成器不匹配/LOD 比例/重复 JSON 属性失败且保留旧产物；月脊武器与三只怪物生成及共享 24 骨骼；角色骨骼预算失败不产出。
- **Godot 导入与运行契约（`production/art/phase2_assets/preview/check.gd`）。** 重算 9 个 GLB 的每级 LOD 三角面/表面数、包围盒、贴图尺寸与 ORM 通道；守门人 6 动作、24 骨骼、3 挂点与 LOD0/LOD1 归一化权重；三档武器分别在 10 个跨动作采样点检查握点漂移（均为 0.0 m，最大位移 0.542 m）；三只怪物 5 动作、24 骨骼、共享骨架与朝向；断门净宽 1.72 m；反馈周期/悬浮与 4 条非法参数（quality/mode/pose/weapon）退出码 2。
- **正常客户端入口。** `apps/client/tests/assets_smoke.gd` 校验 9 个注册资产、LOD 节点与贴图、守门人 6 动作与三档武器默认适配、怪物 5 动作与双 LOD 蒙皮；`make client-check` 全部通过。
- **回归结果（2026-12-19）。** `make content-test` 26 项通过；`make phase2-asset-test` 28 项通过；`make client-check` 通过；`make phase2-preview` 与 `make phase2-3-preview` 通过（Godot 4.7.2、Blender 4.5.17、Xvfb、llvmpipe Compatibility）。

## 构建耗时与单点改源交接

环境为 AMD EPYC 7542、Linux x86-64、Blender 4.5.17 LTS、Godot 4.7.2、Python 3.11.15、Xvfb 与 Mesa llvmpipe（OpenGL 4.5 Compatibility）。

| 阶段 | 实测（9 件资产） |
| --- | ---: |
| 36 张程序化纹理生成与 PNG 校验 | 10.5–11.0 s |
| 9 件 Blender 生成（含 LOD1、贴图、动作与 GLB 导出） | 11.2–11.4 s（守门人 1.92、蚀骨守林兽/烬冠领主 1.64、灰烬猎犬 1.56、两月脊 0.90–0.92、其余 0.92–0.99 s） |
| 清单、纹理、LOD、动作、引用与预算校验 | 0.39–0.48 s |
| 暂存发布 | 0.03–0.04 s |
| Godot 干净导入 9 个 GLB | 5.57–6.08 s |
| Godot 无头契约检查（含 3 握点 × 10 采样） | 0.92–1.06 s |
| 2.2 六张 960 × 540 截图（含进程启动与软件渲染） | 每张 1.7–2.7 s |
| 2.3 十五张 960 × 540 截图 | 每张 1.8–2.4 s |

单点改源从修改参数到引擎复验（`make phase2-change-cycle`，在临时副本中把叶矛 `blade_width_m` 从 0.17 m 改为 0.15 m）：

| 交接步骤 | 耗时 |
| --- | ---: |
| Blender 仅重生成叶矛 GLB 与清单 | 916 ms |
| 校验并重编译客户端/服务端目录，内容版本变化 | 486 ms |
| 刷新隔离预览工程 | 17 ms |
| Godot 重新导入（只变一个 GLB） | 6,531 ms |
| Godot 契约检查确认新包围盒 X 为 ±0.075 m，LOD1 仍为 316 面 | 866 ms |
| **总计** | **8,816 ms** |

完整构建约 22.7–23.4 s，单点改源约 8.4 s；原始记录见 [构建耗时](phase-2/assets/timings.json)、[2.2 采集耗时](phase-2/assets/capture-timings.json)、[2.3 采集耗时](phase-2/assets/phase23-capture-timings.json) 与 [改源周期](phase-2/assets/change-cycle.json)。

## 复现

```sh
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-asset-test
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-preview
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-3-preview
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-change-cycle
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make client-check
```

`make phase2-assets` 生成全部 9 件资产并发布目录；`build/phase2-preview/` 保留 2.2 隔离工程、日志、单帧与拼图，`build/phase2-assets/` 保留清单与耗时。

## 缺口与下一步

- **美术正式度。** 仍为原创低面数程序化样板：造型由放样/体块/骨板拼装，面部与次级动作有限；动作是确定性程序化关键帧；纹理为 256² 程序化 albedo/ORM，无手绘、法线、自发光贴图，UV 为投影映射。正式角色/怪物/武器与动作的美术评审、扩产与手绘打磨仍待人工签收（见[阶段评审](PHASE_2_REVIEW.md)风险台账与[设备/人工清单](PHASE_2_DEVICE_CHECKLIST.md)）。
- **性能与包体。** 9 件 GLB 合计 4.45 MB，动画未做尺寸优化；完整构建约 23 s（纹理 10.5–11.0 s、生成 11.2–11.4 s），单点改源 8.4 s（Godot 导入 6.1 s 为固定开销）。尚未启用 ETC2/ASTC 压缩、mipmap/图集与移动端显存测量；运行时材质导入配置仍由预览覆盖，未固化为资源。
- **资产与玩法接入。** 现有 2.0/2.1 Nightfall 场景、2.5/2.6 试炼与反馈仍使用 `phase2_preview` 的候选合并网格；本管线产出为独立正式样板与预览/客户端资产目录。把两者合并为同一运行时表现资源属于 Phase 3 整合项（R3/R6）。
- **设备与压力。** 真机帧时/内存/热衰减、20/50/100 实体现身阶梯、Mobile 软件重拍、安装包体增量与托管 CI 重跑仍待设备与环境（见[真机清单](PHASE_2_DEVICE_CHECKLIST.md)）。
