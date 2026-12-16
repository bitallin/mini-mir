# Phase 2.3 · 角色、三档武器与怪物样板评审

2026-12-15 · 在 Phase 2.2 首件资产链上扩展出 2.3 首批角色/武器/怪物样板：守门人六动作表、同一握点三档武器（普通/稀有/高阶）与普通/精英/BOSS 三档怪物剪影（共用一套 24 骨骼野兽骨架）。全部由仓库源参数、纹理规格经固定 Blender CLI 与 Godot 导入回归生成。**待角色/装备/怪物美术评审与设备验证，不替代 2.4/2.6/2.7 的正式地图、反馈与整体验收。**

![2.3 阵容标准档实拍](phase-2/assets/phase23-cast-gameplay.png)

## 交付与资产

| 资产 | 类别 | 实测 / 预算 | 纹理、LOD、动作与约定 |
| --- | --- | --- | --- |
| `asset.waywatcher` 洛青 · 守门人 | 角色 | 2,214 / 4,000 三角面；LOD1 1,438（64.95% / ≤ 70%）；2 / 2 材质；24 / 40 骨骼；GLB 825,528 / 1,048,576 字节 | 4 张 256² 贴图（278,566 字节）；脚间落地原点（高 1.66 m）；`idle` 1.0 s、`move` 0.8 s、`attack` 0.8 s、`hit` 0.4 s、`death` 1.0 s、`interact` 0.8 s；`weapon_r` 三个武器适配（默认 `asset.moss_iron_spear`，备选 `asset.lost_moonspine`、`asset.eclipse_moonspine`），`weapon_l`/`back` 挂点。GLB `ee200cfaa11c` |
| `asset.moss_iron_spear` 苔铁叶矛 | 装备（普通） | 488 / 600 三角面；LOD1 316（64.75%）；2 / 2 材质；GLB 323,280 / 393,216 字节 | 4 张 256² 贴图（254,853 字节）；握点原点；窄叶刃与分叉铜套。GLB `106e6c585d94` |
| `asset.lost_moonspine` 失落月脊 | 装备（稀有） | 700 / 900 三角面；LOD1 454（64.86% / ≤ 70%）；2 / 2 材质；GLB 371,676 / 393,216 字节 | 4 张 256² 贴图（271,589 字节）；握点原点；带缺口的开环月刃、深青嵌片与铜箍，负形清晰。GLB `ac1cbba8b50d` |
| `asset.eclipse_moonspine` 蚀月脊刃 | 装备（高阶） | 832 / 1,150 三角面；LOD1 539（64.78% / ≤ 70%）；2 / 2 材质；GLB 400,316 / 458,752 字节 | 4 张 256² 贴图（280,994 字节）；握点原点；更大蚀环、月相缺口、悬骨与铜箍。GLB `7f792dddbcc2` |
| `asset.thornhorn_stalker` 棘角守林兽 | 怪物（普通） | 868 / 1,800 三角面；LOD1 562（64.75% / ≤ 70%）；1 / 1 材质；24 / 28 骨骼；GLB 474,236 / 589,824 字节 | 2 张 256² 贴图（134,430 字节）；脚间原点，修剪为 1.42 m 的紧凑四足体态；`idle` 1.0 s、`move` 1.0 s、`attack` 0.8 s、`hit` 0.4 s、`death` 1.0 s。GLB `56658511d419` |
| `asset.thornhorn_elder` 棘角长老 | 怪物（精英） | 1,072 / 2,800 三角面；LOD1 696（64.93% / ≤ 70%）；2 / 2 材质；24 / 28 骨骼；GLB 652,464 / 786,432 字节 | 4 张 256² 贴图（274,659 字节）；1.88 m 体态，双侧分叉鹿角、3 片背脊骨板与抬起的左前爪剪影；5 个共享动作。GLB `60b5266d8fd8` |
| `asset.mirebone_colossus` 苔骨巨像 | 怪物（BOSS） | 976 / 5,000 三角面；LOD1 628（64.34% / ≤ 70%）；2 / 2 材质；24 / 28 骨骼；GLB 619,088 / 655,360 字节 | 4 张 256² 贴图（261,032 字节）；3.10 m 大体块、肩峰隆起、粗长前肢、前伸象牙与 4 片背鳍，低伏头部与胸腔留出负空间；5 个共享动作。GLB `19c07c85c62a` |

既有 `asset.waygate_arch`（464 / 325 三角面、476,044 字节）与 `asset.feedback_pickup`（384 / 248 三角面、310,020 字节）继续通过同一流水线。当前流水线合计 9 件资产、18 个材质、36 张 256² 贴图（2,408,819 字节）；9 个 GLB 合计 4,452,652 字节。完整数据见 [资产报告](phase-2/assets/asset-report.json)、[Godot 检查](phase-2/assets/godot-check.json) 与 `content/assets/`。来源与授权见 [2.3 SOURCES](../../production/art/phase2_3/SOURCES.md)。

## 骨架、动作与握点

- **守门人动作表。** 同一 24 骨骼骨架新增 `move`、`hit`、`death`、`interact`，与既有 `idle`、`attack` 组成 6 个检查动作（30 Hz）；`death` 终点保持倒地姿态，`move` 循环。动作帧数与循环标记写入源规格，导出时长记入清单与客户端目录，导入检查逐项对照 1.0 / 0.8 / 0.8 / 0.4 / 1.0 / 0.8 s。
- **同一握点三档武器。** 三件武器均以握点为原点、声明 `weapon_r`，由守门人注册项的 `attachments` 显式列出适配与唯一 `default`。`lost_moonspine` / `eclipse_moonspine` 由 `equipment.py` 的 `moon_glaive` 风格生成：开环月刃按规格角度留缺口，内嵌青色带，稀有档以皮质缠绕握柄，高阶档加入悬骨与更大蚀环；两者共享原 `weapon_r` 局部变换，不改变握持姿态。缺省适配保持 `asset.moss_iron_spear`。
- **一套怪物骨架。** 普通、精英、BOSS 均由 `monster.py` 生成，共享同一 24 骨骼命名集合（`root/hips/spine/chest/neck/head/jaw/tail_1/tail_2`、前肢/后肢各 3 节 ×4、`horn.l/r`、`crest`）和同一套 `idle/move/attack/hit/death` 动作逻辑；体型、鹿角/象牙、背脊骨板、前爪姿态与肩峰由源参数驱动。生成器回归与 Godot 导入检查均验证三只怪物骨骼名称集合一致，且头部朝前。
- **纹理与 LOD。** 新资产沿用确定性 256² albedo/ORM 纹理规格与显式 `SM_*_LOD1`；LOD1 比例 64.34%–64.95%，均满足对应 0.70 预算。纹理颜色由源参数色板顶点色倍乘程序化贴图。

## 画面

| 用途 | 图像 |
| --- | --- |
| 2.3 标准档阵容（Compatibility，960 × 540，LOD0，一实时方向光） | [阵容实拍](phase-2/assets/phase23-cast-gameplay.png) |
| 低档阵容（关阴影/MSAA、接触影、全部 LOD1） | [低档实拍](phase-2/assets/phase23-cast-low.png) |
| 关发光对照（`--no-emission`，保留青色滴落实体但关闭 `PickupGlow` 自发光） | [关发光](phase-2/assets/phase23-cast-no-emission.png) |
| 灰阶对照（标准阵容转灰度，检查形状/明度分组） | [灰阶](phase-2/assets/phase23-cast-grayscale.png) |
| 三档武器并排（同一守门人、同一握点与动作） | [武器分档](phase-2/assets/phase23-weapon-tiers.png) |
| 三档武器近景拼图（普通叶矛 / 稀有月脊 / 高阶蚀月） | [武器近景](phase-2/assets/phase23-weapon-closeups.png) |
| 普通 / 精英 / BOSS 相对尺度剪影 | [怪物阵容](phase-2/assets/phase23-monster-lineup.png) |
| 怪物攻击中段（抬爪/前扑） | [怪物攻击](phase-2/assets/phase23-monster-attack.png) |
| 守门人六动作拼图（上排 idle/move/attack，下排 hit/death/interact） | [动作拼图](phase-2/assets/phase23-guard-actions.png) |

预览工程位于 `production/art/phase2_3/preview/`，复用同一套 256² 贴图、顶点色 albedo 与 `PickupGlow` 自发光覆盖；关发光由 `--no-emission` 显式关闭。两张拼图与灰阶图由 ImageMagick 从单帧生成，原始单帧保留在 `build/phase2-3-preview/gl_compatibility/`。

## 自动化与失败路径

- **资产清单/纹理/LOD 契约（19 项，`tools/asset_pipeline/test_catalog.py`）。** 在原有资产、纹理、LOD 与发布失败用例上，新增武器适配必须每插槽有唯一默认项、拒绝重复适配、校验角色/怪物动作时长与清单动画列表一致等负例；注册表与 Schema 现支持 `monster` 类别、`attachments[].default` 与 `metrics.action_lengths_s`。
- **程序化纹理（5 项，`tools/asset_pipeline/test_textures.py`）。** 覆盖 9 个资产、18 个材质的 albedo+ORM 覆盖、36 张贴图确定性重建、ORM 通道范围与非法规格拒绝。
- **Blender 生成器（4 项，`tools/asset_pipeline/test_generators.py`）。** 原角色/武器重复构建与失败路径保持通过；新增月脊武器与三只怪物生成校验，验证三只怪物共享 24 骨骼命名集合、动作时长、材质数与 LOD 预算。
- **Godot 导入与运行契约（`check.gd`，2.2/2.3 预览共用）。** 重新计算 9 个 GLB 的每级 LOD 三角面/表面数、包围盒、贴图尺寸与 ORM 通道；守门人 6 动作时长、24 骨骼、3 挂点与 LOD0/LOD1 归一化权重通过；3 个武器适配分别在 10 个跨动作采样点检查握点漂移（均为 0.0 m）与最大位移 0.542 m；三只怪物 5 动作、24 骨骼、共享骨架集合与朝向检查通过；环境碰撞净宽 1.72 m、反馈脉冲与 4 条非法参数（quality/mode/pose/weapon）退出码 2 通过。
- **正常客户端入口。** `apps/client/tests/assets_smoke.gd` 扩展为校验 9 个注册资产、LOD 节点与贴图、守门人 6 动作与三档武器默认适配、怪物 5 动作与双 LOD 蒙皮；`make client-check` 全部通过（主机缺 `ripgrep`，沿用临时 grep 兼容脚本）。
- **回归结果。** `make phase2-asset-test` 28 项通过；`make content-test` 通过；`make client-check` 通过；`make phase2-preview` 与 `make phase2-3-preview` 通过。

## 构建耗时与单点改源交接

环境为 AMD EPYC 7542、Linux 3.10.0、Blender 4.5.17 LTS、Godot 4.7.2、Python 3.11、Xvfb 与 Mesa 21.2.6 llvmpipe（OpenGL 4.5 Compatibility）。

| 阶段 | 实测（9 件资产） |
| --- | ---: |
| 36 张程序化纹理生成与 PNG 校验 | 10.57–10.87 s |
| 9 件 Blender 生成（含 LOD1、贴图、动作与 GLB 导出） | 11.17–11.75 s（守门人 1.84–1.88、长老 1.68–1.77、巨像 1.61–1.85、守林兽 1.47–1.59、两月脊 0.84–0.97、其余 0.80–0.99 s） |
| 清单、纹理、LOD、动作、引用与预算校验 | 0.39–0.50 s |
| 暂存发布 | 0.03–0.04 s |
| Godot 干净导入 9 个 GLB | 5.45–5.83 s |
| Godot 无头契约检查（含 3 握点 × 10 采样） | 0.87–1.02 s |
| 2.3 十五张 960 × 540 截图（含进程启动与软件渲染） | 每张 1.9–2.6 s |

单点改源从修改参数到引擎复验（`make phase2-change-cycle`，在临时副本中把叶矛 `blade_width_m` 从 0.17 m 改为 0.15 m）：

| 交接步骤 | 耗时 |
| --- | ---: |
| Blender 仅重生成叶矛 GLB 与清单 | 917 ms |
| 校验并重编译客户端/服务端目录，内容版本变化 | 490 ms |
| 刷新隔离预览工程 | 13 ms |
| Godot 重新导入（只变一个 GLB） | 5,828 ms |
| Godot 契约检查确认新包围盒 X 为 ±0.075 m，LOD1 仍为 316 面 | 1,017 ms |
| **总计** | **8,265 ms** |

相比 2.2 首件链（改动前 4 件），完整构建从约 10 s 增至 22.6–23.3 s，主要来自纹理（10.6 s）与生成器（11.2 s）；单点改源从 6.64 s 增至 8.26 s（Godot 导入与检查覆盖 9 个资产、60 个握点采样）。原始记录见 [构建耗时](phase-2/assets/build-timings.json)、[2.2 采集耗时](phase-2/assets/capture-timings.json)、[2.3 采集耗时](phase-2/assets/phase23-capture-timings.json) 与 [改源周期](phase-2/assets/change-cycle.json)。

## 复现

```sh
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-asset-test
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-preview
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-3-preview
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make phase2-change-cycle
GODOT_BIN=/path/to/godot BLENDER_BIN=/path/to/blender make client-check
```

`make phase2-assets` 生成全部 9 件资产并发布目录；`build/phase2-3-preview/` 保留 2.3 隔离工程、日志、单帧与拼图，`build/phase2-assets/` 保留清单与耗时。

## 缺口与下一步

- **美术正式度。** 仍为原创低面数程序化样板：怪物由基本体块、放样与骨板拼装，面部/口腔/蹄爪细节和次级动作有限；守门人动作与怪物 5 个动作是确定性程序化关键帧，不是最终动作打磨；纹理为 256² 程序化 albedo/ORM，无手绘、法线、自发光贴图，UV 为投影映射。正式角色、怪物与动作评审在 2.3 后续制作中打磨。
- **武器外显与交互。** 三档武器已共享握点、局部变换与动作表，并暴露默认适配；运行时切换装备、图标/品质印、落地物、声光与取消/受击换装尚未接入（属于 2.5/2.6 与战斗/成长阶段）。稀有/高阶的关发光与灰阶对照目前以阵容灰阶和近景展示，后续补单件关发光与多视角正交图。
- **性能与包体。** 9 件 GLB 已 4.45 MB，其中动画未做尺寸优化；完整构建 23 s 中纹理 10.6 s、生成 11.2 s，仍高于 2.2 首轮。扩产前应评估动画导出优化、纹理生成批量化/降分辨率策略与是否需要更轻的导入检查入口；尚未启用 ETC2/ASTC 压缩、mipmap/图集与移动端显存测量；运行时材质导入配置仍由预览覆盖，未固化为资源。
- **场景摆位与遮挡。** 阵容实拍中守林兽/长老与守门人、石门存在局部重叠，仅用于 2.3 资产对照，不是正式战斗构图；2.4 地图样板与 2.5 正常入口需重新布置并验证多人遮挡。
- **设备与压力。** 真机帧时/内存/热衰减、20/50/100 实体现身阶梯、Mobile 软件重拍（本机无 Vulkan ICD）、安装包体增量与托管 CI 重跑均未验证。
- **评审待办。** 请角色/装备/怪物美术确认三档武器造型与品质可读性、守门人 6 动作命名/时长、怪物三档剪影与共享骨架方案、动作/贴图配额与优先修正项；Phase 3 放行仍以 2.7 为准。
