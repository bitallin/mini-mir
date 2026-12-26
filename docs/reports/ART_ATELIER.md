# 烬月美术工坊 · 使用与实测

2026-12-26 · 工程可用，三套外观待产品选择。详见 [Art Bible 与调研](../design/ART_ATELIER.md)、[ADR-022](../decisions/README.md)、[改动前现场](atelier/explore.png) 和实录短片 [A 烬誓骑士](atelier/trial.mp4) · [B 霜羽卫士](atelier/B/trial.mp4) · [C 蚀月行刑者](atelier/C/trial.mp4)。

![角色、游戏镜头命中帧和三套配色](atelier/board.png)

## 从这里开始

在仓库根目录执行 `make art-open`。首次启动会构建缺失的内容、运行 Blender、导入 Godot 并绘制缩略图。使用项目的 Python 虚拟环境、Blender 4.5.17、Godot 4.7.2、ripgrep、Xvfb 和中文字体。本次在 Linux 桌面工具链验证。非默认路径可传 `GODOT_BIN` 和 `BLENDER_BIN`。编辑器用户先执行 `make art-prepare`，打开 apps/client，在「项目 → 工具 → 烬月美术工坊」启动独立窗口。若编辑器已在运行，重新载入项目使已启用的插件生效。

![工作台](atelier/workbench.png)

1. 选分类再输入多个关键词，例如 `CC0`、`巡夜`、`主视觉`、`weapon_r`、`待评审`。空格表示同时匹配。左下角星标、备注与历史写入本机 `user://atelier/`。右侧可选中复制来源、授权、三角面、同字节项和引用位置。右下角统计覆盖整个工作台进程。
2. 选角色，再点武器、防具和动作。防具同槽替换，再点卸下。右栏可单独调整招式、声音、对手与地图。点「单件」查几何和材质，点「组合」回到穿戴状态。拖动旋转、滚轮缩放，切换暖光棚、冷月光或炉火和三种表面处理，按 30 fps 步进或 0.25–2 倍速播放。选怪物动作可单独检查起手、受击和死亡。
3. 点「固定 A」再换方案，左右同灯光、角度、缩放和秒数，右侧发声。单件模型也可[等比例对比](atelier/beasts.png)。选图片可看原尺寸、24 或 48 px。物品图标可临时用作武器图标后进背包。截图保存在 `build/atelier/review-*.png`。[角色对比](atelier/compare.png) · [单件武器](atelier/halberd.png) · [小窗口](atelier/compact.png) · [地图](atelier/map.embermoon_city.png) · [图标](atelier/icon.items.moss_iron_spear.png)
4. 给组合命名并「保存版本」，从「恢复历史」取回。保存组合、单件、镜头角度、缩放、播放位置与摘要。底层文件换版时显示提示，缺失或槽位冲突的旧记录不会加载。源文件按版本保留，团队基准配方在 [looks.json](../../production/art/atelier/looks.json)，提交前按 [Schema](../../shared/schemas/art-look.schema.json) 验证。恢复旧二进制效果需从对应 Git 修订重建。
5. 「进入实景」启动原有 CombatStage、相机、地图灯光、战斗 HUD 和特效。WASD 或摇杆在出生点周围 9 m 内观察，空格出招，G 在原地面与石板灯塔之间切换，V 切换战斗特效，B 打开行囊，Esc 退出。试场用本地快照演练，靶子固定，伤害数字为演示值。界面分类直接进入 [行囊](atelier/combat_bag.png)、[角色](atelier/character_panel.png)、[地图](atelier/map_panel.png)。[原地面](atelier/A/alternate.png) 与 [候选地面](atelier/A/field.png) 可同机位比较。
6. 运行 `make server-build` 后选「联机」或执行 `make art-live`。启动独占的本地内存 Go 野外服和正式 OnlineWorld 客户端，退出后关闭该进程。试装覆盖默认体型外观、初始武器、候选怪物的同源模型和命中音。其他装备、技能、移动、掉落按服务器实况。离线脚本里指定的地图、地面、靶子和整套配装不会强制写入联机世界。[联机截图](atelier/online.png)

## 候选选择

|组合|实景和取舍|
|---|---|
|[A 烬誓骑士](atelier/A/strike.png)|推荐先评这一套。巡夜双月戟的双钩和灯塔尖冠呼应，橙色刃芯在冷灰地面上连续可见。余烬胸甲、战靴、焰轮斩、负甲兽和近战音效同场。暖色暴击字与技能容易叠在一起，需在真机确认。|
|[B 霜羽卫士](atelier/B/strike.png)|女战士、凝冰巨剑、月卫装备、半月弯刀与霜羽巨鸟。羽状护手延续头冠，剑刃冷白大轮廓容易辨认。雪地与冷色技能可能削弱边线。|
|[C 蚀月行刑者](atelier/C/strike.png)|冠棘镰、护腕腰带、月弧与巨型首领。弯刃负空间最突出，深色刃背在暗环境易丢失，巨型敌人会压住近身反馈。|

上图下排刻意展示各自地图和对手。隔离单一变量时先固定 A，只改一个槽位，保持相同地图、朝向、时刻、技能和画质。三套新武器分别为 800/439、704/379、900/486 面，负甲兽 2,392/1,308 面、五段动画，灯塔 1,100/600 面。见 [两级 LOD、边界与 SHA-256](atelier/kit-metrics.json)。角色、现有穿戴、技能、音频和 B/C 对手复用项目库。作品仍保留明显的低多边形面和旧装备刚性挂装，曲面、穿插、群战遮挡、真实设备听感仍需人工判定。

## 生产与回退

1. 检索稳定 ID 和引用，核对同字节组，复用原库。索引有 1,366 条，含 99 个 GLB 宿主、159 项材质、210 段动作、34 套骨架记录、296 张纹理、20 张可渲染地图及其分件、49 条声音等。主视觉、通用、参考与研究表示评审优先级，是否签收单独记录。GLB 子项共享宿主缩略图，音频用波形，脚本等无图项用通用纹章。脚本引用按静态字符串和依赖边定位，动态拼接需结合实景确认。
2. 新外部素材先核对商用、修改、再分发、署名和原始证据。在工坊左上角点「[素材入库](atelier/intake.png)」，选择原件和 UTF-8 许可文本，填小写 `source.名称`（名称用英文字母、数字和下划线）、作者、HTTPS 来源、版本、授权与使用范围。点「校验并入库」后会在后台更新索引、定位新版本。源文件与许可证据分别计算 SHA-256。多个窗口同时提交时按顺序校验。截图为临时目录中的校验用例。也可从命令行操作，以下变量应指向已核对的真实文件与许可。工具按 ID 和版本新建只读约定目录，拒绝重用版本、同批重复摘要、空证据、路径越界、类型错配和带外部引用的 GLB。入库只成为候选。BLEND 作为制作源留档，预览需导出自包含 GLB。字体源另行核验嵌入权。

   ```sh
   .venv/bin/python tools/atelier/intake.py "$ORIGINAL" "$LICENSE_TXT" \
     --id source.basalt --version 1 --kind 素材源 --name 玄武岩 \
     --author "$AUTHOR" --url "$ORIGIN_URL" --license "$LICENSE_ID" \
     --usage "$PERMITTED_USE" --tags 地表 石
   make art-index
   ```
3. 按 [制作合同](../design/ART_ATELIER.md) 加工。候选 [Blender 生成器](../../production/generators/atelier.py) 从 [参数](../../production/art/atelier/kit.json) 和既有贴图派生 GLB、权重、动作、边界和 LOD 报告。沿用正式角色生成器完成 UAL 重定向。自有候选地表保留 [AI 来源](../../production/art/atelier/SOURCE.json) 与 [图像检查](atelier/asset-report.json)，1254² 原图只在试场生成 1024² mipmaps。发布前仍须核权。
4. 正式源有变先 `make content`，再 `make art-prepare art-check`。只改素材入库记录或配方可 `make art-index` 后重新打开。生成目录和个人收藏不提交。视觉改动执行 `make art-bench art-video`，保留旧图、同机位新图、短片和指标。CI 已接入构建与工坊回归。发布须有负责人选定、实机帧时/发热和视听评审。再按现有 content/assets、地图、技能或音频清单提交正式来源、版本、引用及 review，执行完整构建与对应场景回归。撤回时恢复同一修订的源、参数与清单后重建。工作台不改发布表。

## 验收记录

Linux x86_64，Godot 4.7.2 Compatibility，Mesa 21.2.6 llvmpipe，Xvfb，960×540。实景稳定后每组取 24 帧，表内静态内存是 Godot 进程峰值。单位数为玩家和怪物之和，地图 NPC 另计。标准档和低档负载不同，不能直接推断人数与性能的关系。

|实景|平均 FPS|P95 ms|峰值调用|峰值图元|静态 MiB|
|---|---:|---:|---:|---:|---:|
|[A · 3](atelier/A/result.json)|9.2|119.39|226|97,252|190.7|
|[B · 3](atelier/B/result.json)|12.4|87.05|208|66,647|187.9|
|[C · 3](atelier/C/result.json)|12.3|83.33|203|84,805|189.3|
|[50 标准档](atelier/crowd/result.json) · [图](atelier/crowd/strike.png)|7.5|141.67|516|161,190|196.0|
|[100 低档](atelier/low/result.json) · [图](atelier/low/strike.png)|11.2|95.47|654|154,865|201.1|

- 两次 Blender 生成的五件模型摘要与指标一致。9 项 Python 测试覆盖确定性、实体文件覆盖、来源与引用、错槽、缺失动作/依赖、非法配置、损坏、入库版本、索引更新与许可篡改。工作台渲染回归覆盖搜索、组合、逐帧、A/B、收藏、恢复、武器、怪物、骨架、地图、图标与窄窗。13 项原有客户端冒烟、3 项 Android 导出单测通过。独立导出 PCK 后读包验证移动入口和候选排除通过。
- `xvfb-run -a make art-live ART_LIVE_ARGS=--check` 验证联机 Tick 推进、自动战斗的出手和命中以及武器实际场景路径。实测 Tick 45 到 240。独立 [Go 负载记录](atelier/load.json) 使用 Go 1.27.5、24 个内存会话、同一野外地图、2 秒预热和 15 秒自动战斗。3,600 份快照、48 次施放、9 次击杀和拾取，Tick P95 11.218 ms，峰值 RSS 24,304 KiB，1 次超时。下行 P95 **64.81 KiB/s**，超出项目 20 KiB/s 参考预算。该密集自动战斗场景与旧容量基线负载不同，需独立排查快照分项，客户端美术资源未在协议中传输。
- 三段录像各 103 帧，960×540，固定 24 fps 采集并经 Blender 编码。默认录制 A，用 `make art-video ART_PRESET=1 ART_CLIP=B` 和 `make art-video ART_PRESET=2 ART_CLIP=C` 生成另两套。软件渲染数据仅供回归。尚无 Android/iOS 真机 30 FPS、GPU 内存、热衰减、外放听感和人工审美签收。50/100 单位来自本地舞台，未声称达到同等真实网络在线人数。
