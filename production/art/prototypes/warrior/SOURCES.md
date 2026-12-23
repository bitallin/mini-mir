# 战士原型来源与授权

2026-12-22 · 本原型用于验证「用开源基础角色替换当前偏僵硬的程序化守门人、并对齐传奇默认挥刀」的可行性。几何材质来源、授权与复现记录如下，所有外部输入均随仓库原始保存并由 `tools/asset_pipeline/test_warrior_prototype.py` 校验哈希。

## 开源角色调研与选择

| 候选 | 授权 | 规模/绑定 | 结论 |
| --- | --- | --- | --- |
| [Quaternius Universal Base Characters (Standard)](https://quaternius.com/packs/universalbasecharacters.html) + [Universal Animation Library (Standard)](https://quaternius.com/packs/universalanimationlibrary.html) | CC0 1.0（站点声明；镜像仓库 `LICENSES.txt` / `ASSETS.md` 交叉确认） | 14,318 三角面、65 骨骼 UE 风格人形骨架、1024 法线/粗糙度/底色贴图；UAL 提供 29 个动作片段（含 `Idle_Loop`、`Jog_Fwd_Loop`、`Hit_Chest`、`Death01`、`Interact`） | **采用**。比例写实、骨架完整、动作库可直接重定向，CC0 无归属/署名义务；原型再叠加原创铠甲、披风、战裙与弯刀 |
| [KayKit Adventurers 1.0](https://github.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventurers-1.0) | CC0 1.0 | 骑士 6,952 三角面、76 个动作，Q 版大头比例 | 备选。动作数量多但与「夜幕」暗黑写实方向及现有角色比例差异过大，本轮未采用 |

原始 itch.io 下载页在构建主机不可达，因此使用 GitHub 镜像 `TM-fez/postapoc3-play` 的未压缩 UBC glTF/bin/tex1k 与 `anims.glb`；镜像 `LICENSES.txt` 声明为 CC0 1.0，并由 `xDi8blox/bloodrite` 的 `ASSETS.md` 佐证。Quaternius 官网两个包的授权说明页已人工核对为 CC0。

### 入库外部文件（`external/quaternius/`，未修改）

| 文件 | 字节 | SHA-256 前缀 | 用途 |
| --- | ---: | --- | --- |
| `ubc/models/char/Superhero_Male_FullBody.gltf` | 24,267 | `15144c3a92bd41fa` | 基础男性角色网格、骨架、肤色/毛发/眼睛材质 |
| `ubc/models/char/Superhero_Male_FullBody.bin` | 720,076 | `459003f9745853ae` | 上述 glTF 几何/蒙皮缓冲 |
| `ubc/models/tex1k/T_Superhero_Male_Dark.jpg` | 59,051 | `64f65956f3f0b754` | 人体底色 |
| `ubc/models/tex1k/T_Superhero_Male_Normal.jpg` | 132,061 | `263342cbe16cb1d1` | 人体法线 |
| `ubc/models/tex1k/T_Superhero_Male_Roughness.jpg` | 137,613 | `93bd6e0191575958` | 人体粗糙度 |
| `ubc/models/tex1k/T_Eye_Brown.png` | 36,087 | `31e18cfa97dd0f9f` | 眼睛贴图 |
| `ual/anims.glb` | 4,958,616 | `1e057869dca34304` | 动画库（`Idle_Loop` / `Jog_Fwd_Loop` / `Hit_Chest` / `Death01` / `Interact` / `A_TPose` 等） |
| `LICENSE_UBC.txt` / `LICENSE_UAL.txt` | 504 / 454 | `049921edc351c803` / `dd0e8f80a48fb87a` | 镜像仓库中的 CC0 声明副本 |

- 完整逐文件哈希与来源链接记录在 [`external/quaternius/SOURCE.json`](external/quaternius/SOURCE.json)；`test_warrior_prototype.py` 会核对全部文件字节数/哈希，并拒绝目录内出现清单外的文件。
- 生成器不修改入库文件：原 glTF 有 3 个未随镜像提供的贴图 URI（备用发型与眼睛法线），仅在临时副本中重写 URI 后导入，并将未使用槽位映射到入库贴图，最终材质重命名为 `WarriorSkin` / `WarriorHair` / `WarriorEyes`。
- 外部动作只做骨架空间旋转增量重定向（`D = R_pose · R_rest⁻¹`），按头顶高度比例缩放骨盆位移到 1.70 m 骨架；新增原创布料骨 `cape_01..03`、`tabard_01..02` 的次级摆动叠加在其上。

## 传奇（Mir2）默认攻击参考

仅参考开源 Mir2 兼容实现的**时序与动作节拍**，不复制任何游戏美术、音频、地图或代码：

- `lzxsz/MIR2`（`GameOfMir/MirClient/Actor.pas`，HA 动作表 `ActHit`）：`start=200`、`frame=6`、`skip=2`、`ftime=85`；Human 八方向，单方向 6 帧 × 85 ms = **510 ms**，命中帧为第 3 帧（**255 ms**）。
- `lzxsz/MIR2`（`GameOfMir/MirClient/ActionSpeedConfig.pas`）与 `makeryangcom/MirForGodot`（`attack.gd`，衣服帧 `frame = 5` 退出攻击态）用于核对攻击状态时长与收招时机。
- 姿态节拍只从公开精灵表观察记录：架势/举刀过顶后仰 → 向前下方劈斩 → 弓步前压命中（躯干前倾、披风后扬）→ 低位随势 → 收刀回架势。

本仓库不包含任何 Mir2 精灵、贴图、声音或反编译资源；`spec.json` 与清单的 `attack_reference` 仅记录上述数值。`attack` 动作为 Mini Legend 原创 30 fps 关键帧（0.5 s，7 个关键姿态位于帧 0/3/5/8/10/13/15），命中关键帧在帧 8 = **266.7 ms**，与 Mir2 255 ms 相差 +11.7 ms；总时长 500 ms 比 Mir2 510 ms 短 10 ms，均在规格容差（命中 ±20 ms、总长 ±30 ms）内。

## 原创部分与权利

- 铠甲、肩甲、翼盔、护腕/胫甲、腰带与大腿甲片、余烬徽记、战裙、破边披风、弯刀及其握把/护手/嵌石/血槽、绑骨与权重：`production/generators/warrior_prototype.py` 程序化生成，Mini Legend 原创。
- 12 张 256² 程序化金属/皮革/布料/刀身/余烬 albedo+ORM 贴图：`spec.json` 参数经 `tools/asset_pipeline/textures.py` 确定性生成，Mini Legend 原创。
- 攻击关键帧、布料次级动作与武器握持偏移：Mini Legend 原创。
- 权利声明写在 `spec.json` 的 `rights` 字段并写入导出清单 `external_sources`。

## 复现

```bash
# 生成、导入 Godot、契约检查、非法参数失败路径与 16 张 960x540 截图
make warrior-prototype GODOT_BIN=/path/to/godot BLENDER_BIN=blender

# 外部来源哈希/授权、规格时序、纹理确定性、重复构建逐字节一致、GLB 契约与失败路径（9 项）
make warrior-prototype-test BLENDER_BIN=blender PYTHON_BIN=.venv/bin/python

# 直接调用生成器
blender --background --factory-startup --python-exit-code 1 \
  --python production/generators/warrior_prototype.py -- \
  production/art/prototypes/warrior/spec.json \
  build/warrior-prototype/assets/warrior_prototype.glb \
  build/warrior-prototype/assets/warrior_prototype.json \
  build/warrior-prototype/assets/textures
```

环境：Blender 4.5.17 LTS（后台工厂启动，30 fps）、Godot 4.7.2（Compatibility 软件渲染，Xvfb 960×540）、Python 3.11 + jsonschema（仅资产清单校验用；Blender 内置 Python 导入 `textures.py` 时延迟加载）。实测数据、截图与缺口见 [战士原型报告](../../../../docs/reports/WARRIOR_PROTOTYPE.md)。
