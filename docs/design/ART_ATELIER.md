# 烬月美术工坊 · 设计与制作规范

2026-12-26 · ADR-020/021 的增量工具，方案待产品选择。沿用固定镜头、权威事件与现有预算。

## 证据与选型

[Blizzard 的环境制作复盘](https://news.blizzard.com/en-gb/article/23788294/diablo-iv-quarterly-updatemarch-2022)把地域历史、组件复用和游戏镜头下的细节密度放在一起评估。[Riot 的着色与可读性](https://www.riotgames.com/en/news/valorant-shaders-and-gameplay-clarity)把角色、武器、环境和特效分别定标。这里采用统一光棚选形，再进同一张图看遮挡、地面与轮廓对比，最后群战降档。只借鉴流程和视觉层次。

[Godot 编辑器插件](https://docs.godotengine.org/en/stable/tutorials/plugins/editor/making_main_screen_plugins.html)提供原生入口，独立游戏进程隔离编辑器世界、音频总线和调试快照。沿用 [glTF 导入](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_3d_scenes/available_formats.html) 与 Blender 批处理。借鉴 [Blender 资产目录](https://docs.blender.org/manual/en/latest/files/asset_libraries/catalogs.html)将稳定身份与浏览分类分离。暂不引入独立 DAM、联网服务或第二套模型注册表，代价是个人评审历史在本机，共享版本走 Git。

|获取渠道|取舍与入库门槛|
|---|---|
|[Quaternius](https://quaternius.com/packs/universalbasecharacters.html)|优先复用库内 CC0 UBC 与 UAL，已有重定向、哈希和两体型验证。原包保持只读。|
|[Poly Haven](https://polyhaven.com/license)、[ambientCG](https://docs.ambientcg.com/license/)|CC0 原始材质适合石、锈、皮革。只取资产本体，先做低频/平铺验证再缩纹理。首轮下载未取得可核验文件。|
|[Kenney](https://kenney.nl/support)、[Game-icons](https://game-icons.net/about.html)|前者 CC0 适合工具图标，后者须核对作者与 BY 署名。两者与当前笔触有差异，优先现有 SVG。|
|[OpenGameArt](https://opengameart.org/content/faq)、[itch.io](https://itch.io/game-assets/free/tag-cc0)、[Freesound](https://freesound.org/help/faq/)|逐包/逐条核对商用、改编、源文件再分发和署名，搜索标签不足以放行。避开 NC、授权冲突和来源不明的提取物。保留已有程序化音频。|

[首轮现场](../reports/atelier/explore.png)在 960×540 下地表整片均色，线缝和掉落环比装备醒目。73 条注册全 pending，预览字段存在跨资产共用旧截图，地图/着色/声音/图标分散，装备按旧体型穿戴。初查 94 个 GLB 无字节重复，296 张模型 PNG 仅 286 种字节，129 个战斗 SVG 仅 126 种。重复不等于可删除，独立槽位保留 ID。20 张地图网格、逻辑地图与小地图分开计数。现有镜头压测、动作抓帧、装备预览和实服回归继续复用。

## Art Bible · 候选「余火巡夜」

* 造型以残月缺口、尖拱、分叉冠和磨损黄铜压边为重复语言。战士约七头身、2.03 m 含盔，肩横向展开，披风收尖，刃尖离躯干有负空间。猎犬低弓背、四足前倾，精英重复一次角冠，领主用第二层冠或宽翼与常规怪区分。禁止仅用色相区分威胁。
* 主色炭青 #202932、氧化铁 #455467、石灰 #8D8981，次色旧金 #CEA362，点色余烬 #FF813B、冰魄 #79D4EA。暗部保留冷漫反射，暖主光、冷边光。钢粗糙度 0.3–0.5、布石 0.7–0.95，绣线和亮刃集中在朝上面。地表中低对比，足下接触阴影，边缘布置高竖物，遮挡走既有 cutaway。
* 正交 KEEP_HEIGHT，方位 35°、俯角 56°、常态 12.6 m、拥挤 14 m。960×540 主体约高 40 px，先读阵营、朝向、武器和预警，再读细纹。看 16:9 和超宽、单人/50/100 单位，24 起削减非焦点反馈，28 起紧凑 HUD。禁止为截图改战斗距离。
* 动作先蓄力、在命中 Tick 破形再收势。30 fps 原地片段，三连第 6 帧，技能按 impact_ticks × 0.05 s。亮芯细、外焰软，刃迹随挂点，受击短停，死亡落地后淡出，掉落用窄竖线与品质形状。敌方预警优先于己方残光。切换静音/低档也能读招。干声在接触点，环境低于命中，检查叠音和削波。
* HUD 黑褐底、细金线、暖白正文，红血蓝法，冷色指引。图标单一主形，内缩约 10%，在 24/48/原尺寸验边；颜色同时配纹章或字形。重要触控区约 48 逻辑像素，避让世界标签和安全区。

## 数据边界与生产合同

1. 先按词、类别、标签、摘要与反向引用检索。复用优先。新素材放 production/art，记录作者、原始地址、许可文本、取得日期、原始 SHA-256、修改步骤和用途。AI 另存提示、工具、原图与权利待核标志。候选不能冒充已审。
2. 现有 content/assets、地图样式、音频清单和内容表各自唯一。稳定点分小写 ID，路径与中文名可变。源→参数/生成器→构建清单→运行时→评审索引。动作、骨架、材质为 GLB 子资源，依赖边指向宿主或实际贴图，使用点标明文件与行号。字节摘要区分修订，逻辑版本显式递增。
3. Blender 米制 Z 向上，应用旋转与缩放，角色脚底居中、武器握点原点，导出 GLB +Y up。保持 65 骨基底与 12 扩展骨、weapon_r/weapon_l/back，左右配件分骨。验证休止姿态、根位移、脚滑、穿模与 AABB。沿用 character.py 的 UAL 映射与 PoseKit，动作小写蛇形。碰撞/可走区走 content，装饰不添加物理体。
4. LOD0 战士目标 7k 三角、3 材质、6×256²，LOD1 约 3k。武器按各规格上限，英雄手持目标 1600 面、2 材质。色图 sRGB、ORM 线性。地表实验单张 1k，测包体、内存、帧时、调用与图元，真机目标 30 FPS（33.3 ms），软件渲染只做相对回归。
5. 工作台只操作组合和个人记录，预览替换按槽校验，A/B 同镜头同时间。现场复用 CombatStage 与合成快照，不写账号、存档或服务端数值。正式发布由负责人选定，登记 review、版本和引用，跑完整构建/导入/回归，再提交源与证据。发布回滚用 Git 恢复对应源版本后重建。个人历史恢复需区分组合快照与源文件版本。
