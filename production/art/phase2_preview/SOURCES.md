# Phase 2.0 样板来源

2026-12-14 · 夜幕内部产品评审。资产 ID 是预览内稳定标识，正式资产目录待 2.2 建立。

| ID | 类型 | 来源及使用记录 |
| --- | --- | --- |
| `preview.waygate` | 静态场景与 3D 样板 | Mini Legend 本轮原创 Blender Python 源 [scene_parts.py](scene_parts.py)，seed 241。包含守门人、月脉晶、门楼、植被及道路；脚本输出可编辑 .blend、+Y-up GLB 和分组统计。预览用。 |
| `preview.classes` | 职业选择与特效 | 2026-12-13。职业选择卡沿用下方 `preview.hud.slash`、`preview.hud.ice`、`preview.hud.vortex`。使用项目原创[地面着色器](godot/class_ring.gdshader)与[护体和法术表现](godot/class_fx.gd)，战士复用地火着色器。角色与武器沿用双人试炼资产。[实拍](../../../docs/reports/PHASE_2_CLASSES.md) |
| `preview.career` | 武器图标和行囊 | 2026-12-13。按已有苔铁叶矛和失落月脊外形，用 [Godot 原创矢量绘制](godot/weapon_icon.gd)与[行囊界面](godot/bag_panel.gd)生成，复用夜幕字体和配色。[窗口实拍](../../../docs/reports/PHASE_2_CAREER.md) |
| `preview.field` | 灰烬猎犬与地火 | 2026-12-13。项目原创 [猎犬模型脚本](hound.py)与[地火着色器](godot/field_fire.gdshader)，用 `--trial --field` 生成。复用夜幕材质和下列地火插画，未引入外部模型或贴图。仅供内部试验。[实拍与复现](../../../docs/reports/PHASE_2_FIELD.md) |
| `preview.trial` | 灰烬古道试战 | 2026-12-13。由下列夜幕源脚本使用 `--trial` 分组生成，沿用项目自制场景和技能图。关节支点、粒子、控件与动作代码原创。[实拍与复现](../../../docs/reports/PHASE_2_TRIAL.md) |
| `preview.nightfall` | 暗黑魔幻独立样板 | 2026-12-13。项目原创 [Blender 生成脚本](build_nightfall.py) 使用[夜幕色板](godot/nightfall.json)。地貌使用 seed 241，枯树与废墟使用 713。Godot 着色器、灯光、HUD 改造由项目编写，技能图沿用下列既有来源。详见[实拍与复现](../../../docs/reports/PHASE_2_NIGHTFALL.md)。 |
| `preview.hud` | HUD 组件及矢量符形 | 以[用户确认的夜幕截图](../../../docs/reports/phase-2/nightfall/hud.png)为基准，使用 Mini Legend 原生 Godot 控件和自绘符形。头像由同一 3D 守门人绘制。Linux 截图使用本机 Noto Sans CJK SC，字体打包授权和字符覆盖留待 2.5 核对。 |
| `preview.hud.sword`、`preview.hud.slash`、`preview.hud.vortex`、`preview.hud.ice` | 技能插画 | 2026-12-11 用会话内置 ImageGen 生成原创四格图，模型版本和种子未提供。 [生成源](source/skill-grid.webp) |
| `preview.hud.flare` | 技能插画 | 同日以单独文字提示生成原创地火图，模型版本和种子未提供。 [生成源](source/skill-flare.webp) |

竞品图片和演示以 [Art Bible 的官方链接](../../../docs/design/ART_DIRECTION.md#外部参考与取舍) 查阅。制作源和引擎场景没有引入竞品图、模型、UI 或声音。

[早期候选的来源、授权与生成记录](https://github.com/bitallin/mini-mir/blob/9c5d849114fd54158ffffaad1dd98474d877f4d2/production/art/phase2_preview/SOURCES.md)随当时版本存档。

## 新版 HUD 插画

四格依次为金剑、金色弧斩、紫色涡流与蓝色冰爆。补充图使用深红背景上的橙白垂直地火，各图均为铺满方形的原画，使用中心轮廓，生成时排除文字、边框和数字。图像全部用于内部预览，发布前核对权利和人工风格审核。

执行 [pack-skill-art.sh](pack-skill-art.sh) 从保留的 WebP 源重新切分，使用 ImageMagick 6.9.10-23。普攻为 176 × 176，四个技能为 128 × 128。五张图共 28,094 字节，重复打包逐字节一致，资产报告确认尺寸。切分图片保持方形，Godot 渲染圆形遮罩、金边和冷却显示。

## 烬冠领主试验

沿用本项目守林兽的程序化网格，按 1.24 倍显示。[领主表现](godot/boss_view.gd)用 Godot 圆环和四棱锥生成悬冠，利用服务端阶段和时钟控制颜色与转动。[落火与火环](godot/danger.gdshader)根据世界半径和预警进度绘制。[行囊图标](godot/weapon_icon.gd)用多边形增加冠饰和红色宝石。均为项目内代码绘制，无新增外部素材。构建和复拍见[试验报告](../../../docs/reports/PHASE_2_BOSS.md)。

## 防具与饰品

[行囊图标](godot/relic_icon.gd)使用 Godot 多边形、圆弧和分面宝石绘制。[角色外显](godot/relic_model.gd)以 SurfaceTool 沿截面生成低多边形头盔、护肩、挂坠和指环，挂接本项目守门人角色及左右臂节点，跟随现有动作。均由本项目代码生成，无外部素材。复拍命令与穿戴效果见[多部位装备报告](../../../docs/reports/PHASE_2_RELICS.md)。

## 随机词条与套装

[品质色与词条文本](godot/loot_style.gd)由项目代码生成，复用既有掉落光柱、武器图标与行囊字体。套装状态栏使用 Godot 控件绘制。未引入外部素材。[实拍与复现方法](../../../docs/reports/PHASE_2_AFFIXES.md)。


## 候选资产清单与校验

2026-12-16：程序化 GLB 资产已登记到 [assets.json](assets.json)，按 `preview.nightfall`、`preview.trial`、`preview.field` 三个模式声明组件 ID、来源、权利与预算。Blender 构建会在输出目录生成 `waygate.asset.json`，记录来源脚本/色板 SHA-256、分组统计、GLB 哈希、顶点/包围盒/退化三角面等几何摘要与校验结果。[textures.json](textures.json) 登记两张 ImageGen 技能源图与五张打包 HUD 插画的尺寸、字节预算、SHA-256 及打包脚本/工具。Nightfall 构建通过 `asset_staging.py` 在独立暂存目录生成 `.blend`/`.glb`/`meshes.json`/`waygate.asset.json`，以每目标锁串行化、失败回滚并在下次构建恢复遗留备份。运行 `make nightfall-assets` 可执行 43 个单元负例（含运行时工程暂存用例）并重建/校验各清单。详见[候选资产清单与校验](../../../docs/reports/PHASE_2_ASSETS.md)。HUD 矢量/字体授权仍待纳入同一清单；程序化音效与着色器/VFX 源已另行登记，见下节。

## 原创程序化音效

2026-12-16 首批 11 个原创程序化音效为灰烬古道试炼加入；2026-12-17 补充低生命、倒地、闪避、权威拒绝（`sfx.deny`，两拍下行低木石拒绝音，权威拒绝/距离不足）与界面操作提示；2026-12-18 加入 4 秒循环环境声 `ambience.gate`（圆形低通噪声与整周期阵风、回卷余烬噼啪，`loop: true`）、8 秒循环音乐 `music.nightfall`（整周期 D 小调低音铺底、4 s 重复低铃与框鼓，`loop: true`）、6 条脚步地面音（草地/石面/木板各 2 个固定参数变体：`sfx.step_grass_1/2`、`sfx.step_stone_1/2`、`sfx.step_wood_1/2`，由平滑噪声刷擦、低频体与按表面区分的敲击/泛音合成）以及 5 条职业技能与领主预警音（`sfx.skill_warrior`/`sfx.skill_mage`/`sfx.skill_taoist` 对应焰轮斩/霜星/回春阵，`sfx.boss_meteor`/`sfx.boss_ring` 对应领主陨火与火环下坠/双低拍预警），均无外部采样，共 31 条：战斗音 `sfx.swing`、`sfx.dodge`、`sfx.deny`、`sfx.hit`、`sfx.fire`、`sfx.warning`、`sfx.slam`、`sfx.hurt`、`sfx.low_life`、`sfx.death`、`sfx.heal`、`sfx.levelup`、`sfx.loot`、`sfx.pickup`、`sfx.clear`，职业技能与领主预警 `sfx.skill_warrior`、`sfx.skill_mage`、`sfx.skill_taoist`、`sfx.boss_meteor`、`sfx.boss_ring`，脚步音 `sfx.step_grass_1`、`sfx.step_grass_2`、`sfx.step_stone_1`、`sfx.step_stone_2`、`sfx.step_wood_1`、`sfx.step_wood_2`，界面音 `ui.tap`、`ui.cancel`、`ui.ready`，环境循环 `ambience.gate`、音乐循环 `music.nightfall`。由 [build_sound.py](build_sound.py) 使用 Python 标准库按固定参数与按名称固定的随机种子合成单声道 16-bit PCM WAV（22,050 Hz），未使用外部采样、第三方音频库或竞品声音。文件位于 [godot/](godot/)（`sfx_*.wav` / `ui_*.wav` / `ambience_gate.wav` / `music_nightfall.wav`），登记在 [audio.json](audio.json)（时长、字节预算、SHA-256、循环声明与内部候选权利说明），由 [audio_manifest.py](audio_manifest.py)/[check-audio.py](check-audio.py) 校验。客户端 [sfx.gd](godot/sfx.gd) 在 `SFX` 总线按权威快照状态差分播放战斗音、职业技能音、领主预警及以 -4.0 dB 偏移播放队友施法，[footsteps.gd](godot/footsteps.gd) 按角色显示位移与道路/草地地表在 `SFX` 总线交替播放脚步变体（木板变体待营地等木结构使用），[ui_sfx.gd](godot/ui_sfx.gd) 在 `UI` 总线播放界面音，[ambience.gd](godot/ambience.gd) 在 `Ambience` 总线循环播放环境声并按战斗状态避让，[music.gd](godot/music.gd) 在 `Music` 总线循环播放音乐并在 `sfx.gd` 的 9 类关键提示上短暂避让。详见[程序化音效报告](../../../docs/reports/PHASE_2_SFX.md)。

## 原创着色器与程序化 VFX 源

2026-12-17：`production/art/phase2_preview/godot/` 下的 10 个原创 `.gdshader` 源登记在 [effects.json](effects.json)，含 `fx.paint`（共享顶点色材质与幻化解色）、`fx.stone` / `fx.night_ground`（环境石料与地表）、`fx.hud_disc` / `fx.hud_ring` / `fx.hud_vignette`（HUD 遮罩与环形控件）以及 `fx.class_ring` / `fx.field_fire` / `fx.danger` / `fx.telegraph`（职业技能、地火、领主危险区与精英预警）。全部为项目内手写 Godot 着色器源码，由 `class_fx.gd`、`boss_view.gd`、`field_view.gd`、`hud_skin.gd`、`hud_ring.gd`、`hud.gd`、`review.gd`、`nightfall.gd` 直接引用（`class_fx.gd` 与 `duo_view.gd` 另通过材质切换/克隆间接复用），未引入外部着色器包、贴图或第三方着色器库。清单记录类型、渲染模式、uniform、字节预算与 SHA-256，由 [effect_manifest.py](effect_manifest.py)/[check-effects.py](check-effects.py) 校验。详见[着色器/VFX 源清单](../../../docs/reports/PHASE_2_EFFECTS.md)。
