# Phase 2.2 · 首件资产链评审

2026-12-15 · 角色、装备、环境套件和最小反馈样板已从仓库源参数经程序化纹理与显式 LOD 生成、Blender 导出、清单校验、Godot 导入与回归，保留桌面软件渲染截图和实测。**待制作/技术美术评审与设备验证，不替代 2.3、2.4、2.6 的正式美术和动效签收。**

> 后续进展：2.3 样板把同一流水线扩展为 9 件资产（新增两档月脊武器、三只怪物与守门人 6 动作表），当前实测与证据见 [2.3 样板评审](PHASE_2_3_ASSET_REVIEW.md)；本页保留 2.2 首轮四件资产的记录，链接的资产报告与 Godot 检查已刷新为 9 件版本。

![首件资产链 16:9 实拍](phase-2/assets/first-chain-gameplay.png)

## 交付与资产

| 资产 | 类别 | 实测 / 预算 | 纹理、LOD 与约定 |
| --- | --- | --- | --- |
| `asset.waywatcher` 洛青 · 守门人 | 角色 | 2,214 / 4,000 三角面；LOD1 1,438（64.95% / ≤ 70%）；2 / 2 材质；24 / 40 骨骼；GLB 689,440 / 786,432 字节 | 4 张 256² 贴图（布料/金属的 albedo + ORM，共 278,566 字节）；脚间落地原点（高 1.66 m）；`weapon_r`、`weapon_l`、`back` 三个非变形挂点；`idle` 1.0 s、`attack` 0.8 s 检查动作。GLB SHA-256 前 16 位 `cb4180c2a6186205` |
| `asset.moss_iron_spear` 苔铁叶矛 | 装备 | 488 / 600 三角面；LOD1 316（64.75% / ≤ 70%）；2 / 2 材质；GLB 323,280 / 393,216 字节 | 4 张 256² 贴图（木柄/金属，共 254,853 字节）；原点位于握点（`grip_at_origin`），窄叶刃、分叉铜套与实木柄；通过 `weapon_r` 装配。GLB `106e6c585d943fad` |
| `asset.waygate_arch` 苔门 · 半环石门套件 | 环境 | 464 / 6,000 三角面；LOD1 325（70.04% / ≤ 75%）；3 / 3 材质；GLB 476,044 / 524,288 字节 | 6 张 256² 贴图（石材/金属/布料，共 397,235 字节）；底面中心原点，门柱净宽 1.72 m；显式导出 2 个阻挡代理与 1 个过顶代理，门洞通行净宽 1.72 m（下限 1.60 m）。GLB `46c99fec6d36d86f` |
| `asset.feedback_pickup` 稀有掉落 · 月脉光柱 | 反馈 | 384 / 400 三角面；LOD1 248（64.58% / ≤ 70%）；2 / 2 材质；GLB 310,020 / 327,680 字节 | 4 张 256² 贴图（晶光/金属，共 255,461 字节）；底面中心原点，铜环、月脉晶片与青蓝光柱；脉冲周期 1.6 s、悬浮 0.04 m 由源参数驱动。GLB `fca8916205aa0deb` |

完整指标、哈希、来源、权利、审核状态与导入契约在 [资产报告](phase-2/assets/asset-report.json) 与 `content/assets/` 注册项中。生成来源与授权见 [SOURCES](../../production/art/phase2_assets/SOURCES.md)。

## 程序化纹理

- **源规格。** `production/art/textures/*.json` 由 `shared/schemas/texture-spec.schema.json` 校验，按资产声明材质与贴图：9 个材质共 18 张 256 × 256 贴图，每材质一张 sRGB albedo（cloth / leather / metal / stone / wood / crystal 图案）与一张线性 ORM。ORM 通道固定为 R 环境光遮蔽、G 粗糙度、B 金属度，范围写在规格中，例如木柄金属度为 0，金属材质保留低粗糙度与苔斑。
- **确定性生成。** `tools/asset_pipeline/textures.py` 只用 Python 标准库 zlib 写 8-bit RGB PNG（filter 0、zlib 级别 6），像素由分周期值噪声与图案函数生成，同规格重复渲染逐字节一致；18 张总计 1,186,115 字节，暂存文件哈希记入清单并随发布复制。
- **绑定与嵌入。** Blender 材质将 albedo 接入 Principled Base Color，ORM 以 Non-Color 图像分离 G/B 后接入 Roughness / Metallic；GLB 嵌入 PNG 作为 `baseColorTexture` 与 `metallicRoughnessTexture`，Godot 导入后 roughness/metallic 通道为 G/B（1/2）、factor 为 1.0。源参数 sRGB 顶点色继续作为色板倍乘，预览工程显式开启 `vertex_color_use_as_albedo`；自发光反馈仍由预览覆盖 `PickupGlow` 发光颜色与脉冲。

## 显式 LOD

- **生成。** 四个源的 `lod.decimate_ratio` 为 0.65（角色、叶矛、反馈）和 0.72（石门）；Blender `Decimate COLLAPSE` 三角化后由 bmesh 去重、移除退化面并重算法线，导出第二个命名网格节点 `SM_*_LOD1`。角色 LOD1 与 LOD0 共享同一骨架与蒙皮动作；每份清单记录两级 LOD 的节点名、三角面、顶点、材质数、比例与包围盒，预算固定 `texture_max_px = 256` 与对应的 `lod1_max_ratio`（0.70 / 0.75）。
- **收敛过程。** 初版按 0.50 减面时石门拱环与角色腿部在低档截图出现明显缺面和锯齿；上调到 0.58 仍可见拱顶缺损；最终角色/叶矛/反馈取 0.65、石门取 0.72，低档实拍中拱环轮廓与角色剪影保持完整。更高品质的按部件拆分或手工 LOD 留待 2.3/2.4 正式制作。
- **选择与检查。** 隔离预览在标准档只显示 LOD0、低档只显示对应 `SM_*_LOD1` 并输出 `VISIBLE_LOD_MESHES` 日志；`capture.sh` 对每张截图的日志校验显示节点，标准/低档与面板标准/低档成对保留。Godot 检查逐级核对导入网格节点三角面、表面数、包围盒（容差 0.05 m）、LOD1 比例预算、每级材质贴图尺寸与 ORM 通道，并验证角色 LOD0/LOD1 均为归一化蒙皮顶点。

## 画面

| 用途 | 图像 |
| --- | --- |
| 16:9 标准档（Compatibility，960 × 540，LOD0） | [首件资产链实拍](phase-2/assets/first-chain-gameplay.png) |
| 低档：关闭方向光阴影和 3D MSAA，角色/反馈使用接触影，全部切 LOD1 | [低档实拍](phase-2/assets/first-chain-low.png) |
| 装备面板近景（LOD0）：同一模型、独立正交补光，可辨布料/木纹与金属粗糙度 | [装备面板](phase-2/assets/equipment-panel.png) |
| 装备面板低档近景（LOD1） | [装备面板低档](phase-2/assets/equipment-panel-lod1.png) |
| 挂点极端姿态：`idle` 与 `attack` 中段并排 | [姿态对照](phase-2/assets/attachment-poses.png) |

预览在 `-Z` 正前约定下将实例旋转 180° 朝向镜头；资产本身的朝向由无头检查核对（`weapon_r` 静止位置在角色右前方 `(0.345, 1.0, -0.2)`）。材质色由参数色板顶点色与程序化贴图共同组成，不依赖外部素材。

## 自动化与失败路径

- **清单、纹理与 LOD 契约（17 项，`tools/asset_pipeline/test_catalog.py`）。** 覆盖注册表 Schema、稳定 ID 与文件名一致、重复 ID/模型/清单、来源与使用字段、审核状态、附件必须指向已注册装备且握点匹配、源文件变更或 GLB 哈希过期、预算超限、材质计数与 GLB 不一致、原点约定、门洞净宽、客户端/服务端视图隔离、发布确定性，以及校验失败不覆盖已发布制品；新增纹理规格存在且与注册项一致、色彩空间与 2 的幂尺寸、暂存贴图缺失/哈希不符/记录数量不符、GLB 缺少贴图或嵌入图数不符，以及 LOD 比例预算、比例不一致、GLB 缺失节点、包围盒发散和 LOD0 指标不符等失败路径。
- **程序化纹理（5 项，`tools/asset_pipeline/test_textures.py`）。** 覆盖四个资产 9 个材质的 albedo+ORM 覆盖、PNG 结构与尺寸、重复渲染字节一致、ORM 三通道不越出规格范围（木柄金属度为 0）、18 张贴图两次构建逐字节一致且元数据哈希匹配，以及非 2 的幂、错误色彩空间、重复贴图名、非法图案和强度/范围错误被拒绝。
- **Blender 生成器（3 项，`tools/asset_pipeline/test_generators.py`）。** 角色与武器在独立目录重复生成的 GLB 与清单逐字节一致（含嵌入贴图与 LOD 节点）；超预算、叶片过宽、生成器不匹配、重复 JSON 属性、过紧的 LOD1 比例预算、非法减面比例均以非零退出并保留上一版产物；角色骨骼预算不足时不产生文件。
- **Godot 导入与运行契约（`make phase2-preview`）。** 在隔离项目导入 4 个 GLB，重新计算每级 LOD 的三角面/表面数并与清单核对一致，AABB 与清单差异小于 0.05 m（实拍 LOD0 包围与清单差 < 0.001 m）；每个材质均导入 albedo/ORM 纹理且尺寸与清单一致、ORM 通道为 G/B；角色 24 骨骼、3 挂点、2 个动作、LOD0/LOD1 顶点权重归一通过；`weapon_r` 上 `BoneAttachment3D` 在 6 个 `idle`/`attack` 采样点握点漂移 0.0 m、最大位移 0.542 m；环境碰撞代理计算净宽 1.72 m；非法 `--quality` 与 `--mode` 返回退出码 2。原始结果见 [Godot 检查](phase-2/assets/godot-check.json)。
- **正常客户端入口。** `apps/client/tests/assets_smoke.gd` 在客户端工程内校验编译后的资产目录、GLB 导入、LOD 节点与三角面、每级每材质贴图、角色皮肤/骨架/挂点、动作与附件引用；`make client-check` 原有 4 项与本轮新用例均通过。本轮未改变世界与联机表现入口，正式运行时装配留到 2.5/2.7。
- **本机环境补充。** 主机缺少独立 `ripgrep`，运行 `godot-check.sh` 时用临时 `grep` 兼容脚本替代；仓库依赖与 CI 前提不变。主机没有可用 Vulkan 软件 ICD，本轮未重拍 Mobile 对照。

## 构建耗时与单点改源交接

环境为 AMD EPYC 7542、Linux 3.10.0、Blender 4.5.17 LTS、Godot 4.7.2、Python 3.11、Xvfb 与 Mesa 21.2.6 llvmpipe（OpenGL 4.5 Compatibility）。

| 阶段 | 实测 |
| --- | ---: |
| 18 张程序化纹理生成与 PNG 校验 | 5.31–5.47 s（纯 Python 标准库，约 0.3 s/张） |
| 四件资产 Blender 生成（含 LOD1、贴图材质与 GLB 导出） | 4.22–4.42 s（反馈 0.90–1.02、叶矛 0.85–0.95、石门 0.96–0.97、守门人 1.42–1.50 s） |
| 清单、纹理、LOD、引用与预算校验 | 0.19–0.22 s |
| 暂存发布到客户端与服务端视图 | 0.01–0.02 s |
| Godot 干净导入 | 4.80–4.87 s |
| Godot 无头契约检查 | 0.52–0.54 s |
| 六张 960 × 540 截图（含进程启动与软件渲染） | 每张 1.6–2.2 s |

单点改源从修改参数到引擎复验（`make phase2-change-cycle`，在临时副本中把叶矛 `blade_width_m` 从 0.17 m 改为 0.15 m）：

| 交接步骤 | 耗时 |
| --- | ---: |
| Blender 仅重生成叶矛 GLB 与清单（含 LOD1、复用现有贴图） | 917 ms |
| 校验并重编译客户端/服务端目录，内容版本变化 | 276 ms |
| 刷新隔离预览工程 | 8 ms |
| Godot 重新导入（只变一个 GLB） | 4,975 ms |
| Godot 契约检查确认新包围盒 X 为 ±0.075 m，LOD1 为 316 面 | 465 ms |
| **总计** | **6,641 ms** |

完整重建约 10.1–10.2 s，其中纹理生成约 5.3 s、四件 Blender 生成约 4.2–4.4 s，两者接近并列为当前扩产瓶颈；Godot 无头导入 4.8–5.0 s 仍是单点改源的固定开销。原始记录见 [构建耗时](phase-2/assets/build-timings.json)、[采集耗时](phase-2/assets/capture-timings.json) 与 [改源周期](phase-2/assets/change-cycle.json)。

## 复现

```sh
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-asset-test
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-preview
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-change-cycle
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make client-check
```

`make phase2-assets` 可单独生成并发布资产目录；`tools/asset_pipeline/textures.py --out <dir>` 可单独重建贴图。中间日志、隔离工程与全部截图位于 `build/phase2-preview/`，构建清单与耗时位于 `build/phase2-assets/`。

## 缺口与下一步

- **美术正式度。** 本轮是原创低面数程序化样板：256² 程序化 albedo/ORM 贴图叠加参数色板顶点色，无手绘磨损、法线或自发光贴图；UV 为确定性投影，接缝和纹素密度未经绘制评审。角色面部、披风折叠、石门磨损与材质分层仍需 2.3/2.4 制作评审打磨，不能视为最终美术质量。`idle`/`attack` 仅用于骨架与挂点验证，正式动画在 2.3 制作。
- **材质导入约定。** 预览工程显式启用顶点色作为 albedo 倍乘并覆盖 `PickupGlow` 自发光；Godot GLB 导入后的默认材质配置（包括顶点色开关与发光参数）尚未固化为运行资源，须在 2.5/2.7 正式装配时统一。贴图尚未启用 ETC2/ASTC 压缩、mipmap 策略和纹理流式/图集，移动端显存与包体增量未测。
- **LOD 运行策略。** 当前仅导出 LOD0/LOD1 两个显式节点并在预览低档手动切换，运行时按距离/实体规模切换 LOD 的规则尚未接入；LOD1 为整网格凸包式减面，0.65–0.72 比例下轮廓可接受但局部折线仍较粗，正式资产应按部件或手工制作 LOD。
- **范围最小例。** 环境仅为单个石门模块与盒形碰撞代理，反馈仅为静态自发光光柱与预览脉冲，均不是完整地图套件、粒子/着色器时间轴或音频样板。
- **设备与压力。** 真机帧时/内存/热衰减、Mobile 软件重拍、20/50/100 实体阶梯和安装包体增量均未验证；托管 CI 仍带 Phase 1 遗留失败，待修复后重跑。
- **评审待办。** 请制作/技术美术确认首件资产管线、纹理生成方式、LOD 比例/轮廓和配额是否需要收紧，并圈注 2.3 正式角色组优先修正项；Phase 3 放行仍以 2.7 为准。
