# 战士原型与传奇默认挥刀对齐评审

2026-12-22 · 针对「当前角色太呆滞」的反馈，先用开源 CC0 基础角色 + 原创暗黑魔幻装备制作可复现的战士原型，并把默认攻击对齐《传奇》（Mir2）HA 动作表的时序与姿态节拍。**本原型独立于正式世界与 `content/assets` 注册表**，不替换 `asset.waywatcher`，待产品/美术确认方向后再决定是否接入正式管线。

![战士原型三视](warrior-prototype/hero-views.png)

## 调研与取舍

| 方案 | 授权 | 结论 |
| --- | --- | --- |
| Quaternius Universal Base Characters (Standard) + Universal Animation Library (Standard) | CC0 1.0 | 采用。14,318 三角面写实比例男性基础体、65 骨骼 UE 风格骨架、1K 底色/法线/粗糙度贴图；动画库含 `Idle_Loop`/`Jog_Fwd_Loop`/`Hit_Chest`/`Death01`/`Interact` 及 `A_TPose`，可直接做骨架空间增量重定向 |
| KayKit Adventurers 1.0 | CC0 1.0 | 备选。76 个动作但为 Q 版比例，与「夜幕」暗黑写实方向不符，未采用 |

外部输入逐文件入库并校验哈希/字节，来源、授权与复现记录见 [SOURCES](../../production/art/prototypes/warrior/SOURCES.md) 与 [`external/quaternius/SOURCE.json`](../../production/art/prototypes/warrior/external/quaternius/SOURCE.json)。原始 itch.io 页面不可达，使用 GitHub 镜像的未压缩文件；官网与镜像 `LICENSES.txt` 均确认 CC0 1.0，且不修改入库文件（仅在临时副本中修补缺失的备用贴图 URI）。

## 交付内容

- **源规格**：`production/art/prototypes/warrior/spec.json`（色板、几何尺度、12 张程序化贴图参数、6 个动作与 Mir2 时序元数据、预算、来源路径）。
- **生成器**：`production/generators/warrior_prototype.py`（Blender 4.5.17 后台）：校验外部来源哈希 → 生成贴图 → 导入 UBC 基础体 → 添加 `weapon_r` / `cape_01..03` / `tabard_01..02` 共 6 根原创骨骼 → 重定向 UAL 动作并叠加布料次级摆动与武器握持偏移 → 程序化生成铠甲/弯刀/披风并蒙皮绑定 → 合并网格与 LOD1 → 逐字节原子导出 GLB 与清单。
- **原创造型**：暗钢胸甲（龙骨脊、余烬宝石、腹甲叠片）、护颈与绯红围巾、翼盔（黄铜眉带/护颊/护鼻/翼饰/绯红冠羽）、右大左小的层叠尖刺肩甲、铜箍护腕与手甲、腰带/带扣/余烬坠、层叠大腿甲片、绯红尖摆战裙与徽记、破边长披风与铜扣、单刃弯刀（缠柄、柄头流苏、黄铜护手、余烬石与刃身血槽嵌条）。全部几何/权重/贴图由参数生成，属 Mini Legend 原创。
- **预览与契约**：`production/art/prototypes/warrior/preview/{review.gd,check.gd,review.tscn,project.godot}` 与 `capture.sh`；预览工程在 `build/warrior-prototype/project` 隔离暂存，输出到 `build/warrior-prototype/`（已被 `.gitignore` 忽略）。
- **自动化**：`tools/asset_pipeline/test_warrior_prototype.py`（9 项）；新增 `make warrior-prototype` 与 `make warrior-prototype-test`。

| 指标 | 实测 | 预算 |
| --- | ---: | ---: |
| 三角面 LOD0 / LOD1 | 19,376 / 11,624（59.99%） | 30,000 / LOD1 ≤ 70% |
| 顶点 LOD0 / LOD1 | 11,206 / 7,030 | — |
| 材质 / 带贴图材质 | 9 / 8 | 12 |
| 骨骼 / 挂点 | 71 / `weapon_r`（父级 `hand_r`） | 80 |
| 动作 | 6（`idle` 2.5 s 循环、`move` 0.933 s 循环、`attack` 0.5 s、`hit` 0.333 s、`death` 2.4 s、`interact` 2.0 s） | 6 |
| 贴图 | 12 张原创 256² albedo+ORM（803,091 B）+ 4 张基础体 1K 贴图 | ≤ 1024² |
| GLB | 4,059,248 B，SHA-256 `475ee1fc3b615216afc37eba83089eb6f5ef2d2c94b3a8d3453d92c08ff991de` | 4,200,000 B |
| 包围盒（Godot，T 姿势含刀） | 高 1.995 m（盔顶 1.90 m），脚底 y=-0.0095 m | 脚间落地原点 |
| 顶点数据 | 每网格 1 套 UV + `COLOR_0` 白色倍乘 | 无冗余属性（原 UBC 4 UV/2 色层已清理） |

## 传奇（Mir2）默认挥刀对齐

参考 `lzxsz/MIR2` `Actor.pas` 的 HA 动作表 `ActHit`：`start=200`、`frame=6`、`skip=2`、`ftime=85`，八方向；单方向 6 帧 × 85 ms = **510 ms**，命中在第 3 帧（**255 ms**）。`MirForGodot` 的 `attack.gd` 用于交叉核对收招帧。只参考时序与节拍，不复制任何 Mir2 资源。

| Mir2 节拍 | Mir2 时间 | 原型关键帧（30 fps） | 原型时间 | 姿态 |
| --- | ---: | ---: | ---: | --- |
| f0 起手 | 0 ms | f0 | 0 ms | 左脚在前、右手持刀斜垂于体侧、左手虚握护在胸前 |
| f1 举刀 | 85 ms | f3 | 100 ms | 重心后移、躯干右拧后仰、弯刀举过头顶、左手前伸平衡 |
| f2 劈出 | 170 ms | f5 | 167 ms | 髋部前送、躯干展开、刀身向前下方扫出 |
| f3 **命中** | **255 ms** | f8 | **267 ms**（+11.7 ms） | 深弓步前压、躯干前倾、刀锋前伸斜下、披风后扬 |
| f4 随势 | 340 ms | f10 | 333 ms | 低位蹲身、刀收至前下方、披风余势 |
| f5 收招 | 425 ms | f13 | 433 ms | 起身回撤、刀回体侧、左手回护 |
| （结束） | 510 ms | f15 | 500 ms（-10 ms） | 精确回到 f0 架势，便于衔接循环或下一击 |

- 腿部用解析双骨 IK 固定双脚位置并抬起后脚跟，骨盆位移/俯仰/扭转贯穿脊柱三节，披风/战裙用独立骨随动作甩动；握持手 `weapon_r` 刚性继承 `hand_r` 旋转，刃向由 7 个姿态的绝对方向驱动。非攻击片段给 `weapon_r` 固定腕部偏移，使待机/移动时弯刀斜垂在右腿侧而非竖直挡在身前。
- 单方向动画由角色根节点旋转覆盖八方向；与正式服务端 `swing_ticks=18`（0.9 s）的差异在接入阶段处理（见缺口）。
- 时序元数据同时写入 `spec.json`、导出清单 `metrics.attack_reference`，并在 Godot `check.gd` 与 Python 单测中校验（510 ms ±20 ms、命中 267 ms 对 255 ms ±20 ms）。

![传奇节拍对齐七帧 + 低档 LOD1 命中帧](warrior-prototype/attack-mir-beats.png)

## 画面

| 用途 | 图像 |
| --- | --- |
| 待机三视（前/侧/后，Compatibility，960×540） | [hero-views.png](warrior-prototype/hero-views.png) |
| 正面近景（翼盔、肩甲、胸甲余烬、战裙、弯刀） | [hero-front.png](warrior-prototype/hero-front.png) |
| 游戏视角命中帧特写（弓步、披风、刀锋） | [attack-3-impact.png](warrior-prototype/attack-3-impact.png) |
| 六动作拼图（idle / move / hit / interact / death） | [clip-overview.png](warrior-prototype/clip-overview.png) |
| 攻击节拍拼图（f0/f3/f5/f8/f10/f13/f15 + 低档 LOD1 命中） | [attack-mir-beats.png](warrior-prototype/attack-mir-beats.png) |

预览灯光为暗色地面 + 冷环境光 + 暖主光 + 轮廓光，标准档开 MSAA 2x 与阴影；`--quality=low` 切换为 LOD1、关 MSAA/阴影。截图由 `capture.sh` 在 Xvfb + Compatibility 软件渲染下采集，原始单帧与日志保留在 `build/warrior-prototype/gl_compatibility/`。

## 自动化与失败路径

- **Godot 契约检查（`check.gd`，无头）**：重新计算 LOD0/LOD1 三角面、9 个材质与 8 个带贴图材质、顶点色/UV、包围盒与落地高度；核对 71 骨骼（含 `weapon_r` 父级 `hand_r`、披风/战裙骨）、6 动作长度、每动作 ≥50 轨、攻击关键骨骼轨与 Mir2 时序；`PASS Warrior prototype contract`，结果见 [godot-check.json](warrior-prototype/godot-check.json)。
- **失败路径**：`capture.sh` 对 `--action=fly`、`--camera=under`、`--quality=ultra` 逐个运行并断言退出码 2；正式导入/检查/截图由 `run_checked` 拦截任何 `ERROR:`/`SCRIPT ERROR`。生成器在构建前校验规格（生成器名、动作集合、Mir 时序一致性/容差、关键帧、预算与 LOD 比例），构建结束前校验预算、动作集合、贴图数、落地与挂点，并以临时文件原子替换已有 GLB/清单。
- **Python 单测（`test_warrior_prototype.py`，9 项，42 s）**：外部来源哈希/CC0 声明/目录白名单与「无 Mir2 资源入库」；规格 Mir 时序断言；12 张贴图确定性重建与 PNG 校验；两次完整构建 GLB 与清单逐字节一致；清单预算/来源/纹理/LOD/包围盒；GLB 二进制契约（节点/皮肤关节/材质/属性集/三角面/动画时长/攻击轨道）；5 个规格非法负例 fail-fast；超字节预算的晚期失败保留旧产物。
- **实现过程中修复的问题**：① `weapon_r` 若未写入世界旋转增量会被反向抵消回 T 姿势方向，导致挥刀期间刀身始终水平指右——现改为刚性继承 `hand_r`，七帧刀向按设计生效；② 攻击开头/收招从刀身挡在身前改为斜垂体侧、副手抬至胸前，待机/移动增加腕部偏移让刀斜垂右腿侧；③ UBC 基础体多余 UV/色层导致 GLB 超预算，清理为单 UV + 白色顶点色后降至 4.06 MB；④ `textures.py` 的 `jsonschema` 改为延迟导入，使 Blender 内置 Python 可复用纹理渲染；⑤ 修复 Godot 退出泄漏报错与拼图缺字体（优先 Liberation/DejaVu）；⑥ LOD1 清单包围盒改用顶点实际范围（`obj.bound_box` 在 decimate 后未刷新）。
- **回归**：`make phase2-asset-test`（含新 9 项）通过；`make warrior-prototype` 通过并产出 16 张截图与三张拼图。

## 耗时与环境

Linux x86-64、AMD EPYC 7542、Blender 4.5.17 LTS（后台工厂启动）、Godot 4.7.2、Python 3.11.15、Xvfb 960×540、Mesa llvmpipe（OpenGL Compatibility）。

| 阶段 | 实测 |
| --- | ---: |
| Blender 构建（贴图 + 导入 + 重定向 + 装备建模 + 网格合并 + LOD + 导出） | 10.55 s |
| Godot 干净导入 | 6.81 s |
| Godot 无头契约检查 | 0.57 s |
| 16 张 960×540 截图（含进程启动与软件渲染） | 每张 2.6–3.2 s |

机器可读耗时见 [capture-timings.json](warrior-prototype/capture-timings.json)。

## 缺口与下一步

1. **未接入正式游戏**：`content/assets` 与 `apps/client/combat/` 仍使用 `asset.waywatcher`；正式客户端评审后需决定是否把该 71 骨骼角色/动作注册为正式资产，并适配 `combat_actor.gd` 的骨架查找、武器挂点与动画混合。
2. **时序适配**：服务端 `content/combat/*.json` 为 `swing_ticks=18`（0.9 s）、`impact_ticks=4`（0.2 s）；当前原型攻击为 0.5 s、命中 0.267 s。接入时需统一服务端节拍或增加客户端播放倍率映射，并补 8 方向（或根旋转）验证。
3. **动作覆盖**：目前只有默认普攻与 UAL 提供的待机/慢跑/受击/死亡/交互；缺少冲刺、闪避、格挡、技能（如焰轮斩）、骑乘与转身过渡；攻击只有单方向、无位移根运动（命中靠骨盆前移在片段内完成）。
4. **美术与性能**：256² 装备贴图与程序化几何属原型精度，弯刀握持滚转、副手细节、披风穿插与 LOD1 轮廓仍需人工美术评审；未测真实 GPU/移动端帧时、显存与 draw call（9 材质、19,376 面在桌面软件渲染下仅供看形）。
5. **管线收口**：正式接入前需补 `content/assets` 注册/Schema 与目录校验、`tools/asset_pipeline` 构建入口、设备与人工验收清单；当前原型产物与证据独立保存，不改变 Phase 8 及既有资产状态。
