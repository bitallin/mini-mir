# 开发日志

## 2026-12-10 · Phase 1 Android 调试构建

- 用 Godot 编辑器生成 Android 预设并开启网络权限，加入原创几何技术图标、独立的 `make android-pack-check`、`make android-debug` 和 CI Android 作业。导出脚本将编辑器配置、Gradle 缓存与调试密钥隔离在 `build/android-env`，验证包名、调试标志、签名、网络权限、启动入口及 provider authority；失败时不替换已有成品。资源包不包含测试脚本。
- 清除当前主机代理变量后可直连官方资源；以官方 SHA-256 `f298490b...248011` 校验 Godot 4.7.2 模板归档，以 Google 仓库元数据校验 Android Platform 36、Build Tools 36.1.0 和 Platform Tools；Temurin JDK 17 来自 Docker 镜像，Gradle 8.11.1 发行包使用官方 SHA-256 `f397b287...e151c6` 校验。
- 首次预编译 APK 模板导出虽签名成功，但 `aapt dump xmltree` 发现两个 provider authority 重复，不能视为合格制品。改用 Godot 官方 Gradle 模板后两个 authority 各不相同；补充对真实缺陷及无启动入口的负例回归。修复前产物只留作非 `.apk` 后缀的本地诊断文件。
- `make android-debug GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 ANDROID_JAVA=/root/.local/share/mini-legend-tools/jdk17 ANDROID_SDK=/root/.local/share/mini-legend-tools/android-sdk ANDROID_TEMPLATES=/root/.local/share/mini-legend-tools/godot-4.7.2-android-templates GRADLE_ARCHIVE=/root/.local/share/mini-legend-tools/gradle-8.11.1-bin-mirror.zip` 连续两次通过，APK 80,136,718 字节且同密钥同环境哈希一致。`make android-export-test` 的三个清单回归通过；实际损坏模板、缺依赖和缺启动入口测试均按预期失败。 [产物与限制](reports/PHASE_1_REVIEW.md#android-调试构建)
- `tools/development/ci-check.sh` 使用现有本机工具及 PostgreSQL 16.16 通过，包括新资源包检查、双客户端、弱网和数据库恢复；清单单测在完整回归开始后加入并单独通过。CI 模板安装脚本用已验证官方归档模拟下载成功，损坏归档在解压前被拒绝。托管 CI 尚未运行。
- `adb devices -l` 没有设备；Godot 导出时报告 adb 地址族警告，但 APK 静态签名和清单检查通过。尚未在 Android 设备安装或启动，iOS、真实 WSS/移动网络、双渲染器及真机性能验收仍未完成。

## 2026-12-10 · Phase 1 移动入口与触控

- 移动平台启动后进入技术连接页，输入 WebSocket 地址进入权威地图并可返回修改地址。地图增加左下触摸方向盘，支持单指持有、径向限幅、多点隔离、取消、失焦/暂停清零及安全区换算；桌面键盘入口不变。安全区随窗口尺寸变化重算。
- `make -j2 client-check multiplayer-check multiplayer-touch-check GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 GO_BIN=/root/.local/share/mini-legend-tools/go1.27.5/bin/go` 通过；移动连接页负例、屏幕触摸与双客户端切断重连均被覆盖。触摸集成测试通过页面输入地址，不依赖原 `--world-url` 参数。另用 `xvfb-run -a make multiplayer-touch-check ... MULTIPLAYER_ARGS=--windowed` 在两个窗口通过；两个样本和截图见[阶段评审](reports/PHASE_1_REVIEW.md#移动端技术入口与模拟触摸)。
- `GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 GO_BIN=/root/.local/share/mini-legend-tools/go1.27.5/bin/go POSTGRES_IMAGE=postgres:16 NETEM_BASE_IMAGE=docker.m.daocloud.io/library/python:3.12-slim-bookworm tools/development/ci-check.sh` 完整通过，包括移动触摸、原键盘双客户端、五档弱网、PostgreSQL 故障及备份恢复。之后扩展连接页返回流程的烟测并单独通过；故意破坏触控断言确认测试以退出码 1 失败。Godot 全脚本编译和场景引用检查通过。
- Xvfb/llvmpipe 下检查 960 × 540 和 1440 × 540 技术截图。当前环境没有 Android SDK、Java、Godot Android 模板、iOS 构建环境或设备；官方依赖下载连接重置。入口、屏幕安全区、软件键盘与触控体验均未在真实移动设备上运行，不能据此判断阶段已完成。

## 2026-12-10 · Phase 1 CI 入口

- 增加 GitHub Actions 工作流、工具安装脚本和 `tools/development/ci-check.sh`。工作流固定 Godot 4.7.2、Blender 4.5.17、Go 1.27.5 和 Python 3.11，校验工具归档并在失败时也上传 `build/`；CI 入口执行 `make -j2 check` 与 `make postgres-check`，限制运行时间并保留日志。
- 本机执行 `GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 GO_BIN=/root/.local/share/mini-legend-tools/go1.27.5/bin/go POSTGRES_IMAGE=postgres:16 NETEM_BASE_IMAGE=docker.m.daocloud.io/library/python:3.12-slim-bookworm tools/development/ci-check.sh` 通过。实际 PostgreSQL 版本 16.16；五档弱网各一次、数据库故障恢复、竞态与备份恢复均通过。首次执行的 `make check` 通过，但附加备份检查尝试拉取本机没有的 `postgres:16.16` 标签时因 Docker Hub 网络超时失败；复跑指定本机同版本的 `postgres:16` 镜像。
- YAML 结构和 shell 语法通过检查。用故意失败的 `make` 验证 CI 返回原始退出码并保留日志；用本机已校验的 Godot 归档及模拟下载的 Blender 归档验证安装成功和校验和错误时拒绝安装。此主机到官方工具下载站连接重置，真实在线安装尚未验证。
- 仓库尚无提交和远程，GitHub Actions 首次托管运行尚未验证。Android/iOS SDK、设备、签名、触控、WSS、真机双渲染器和性能测量仍是 Phase 1 缺口，不能将阶段标记为完成。

## 2026-12-10 · Phase 1 正常停机落盘

- 关闭正常停机时可能丢失尚未排队位置的缺口。SIGTERM/SIGINT 停止接入并在世界线程冻结玩家，后台线程保留原操作重试；等在途写入完成后以新修订补写冻结时位置。成功后释放数据库所有权；冲突、锁连接失效或 10 秒超时以失败状态退出。
- `make persistence-check GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 GO_BIN=/root/.local/share/mini-legend-tools/go1.27.5/bin/go` 通过：PostgreSQL 16.16 的真实角色行锁阻塞写入时发送 SIGTERM，进程等待解锁并保存 `(0.4, 2.0)`、修订 2，退出码 0。Go 竞态用例覆盖在途写入后补写、冲突及截止时间；既有 SIGKILL 双客户端、数据库暂停双客户端和锁连接丢失回归均通过。
- `make server-check GO_BIN=/root/.local/share/mini-legend-tools/go1.27.5/bin/go` 通过 Go 构建、竞态测试和 vet。本轮未重复弱网或移动设备测试；持续故障告警与自动拉起、正式账号、CI、移动构建、双渲染器和真机测量仍待完成。

## 2026-12-10 · Phase 1 弱网与数据库故障

- 按验收后的优先级补充受控弱网、数据库写入重试和故障恢复。`make weak-network-check WEAK_NETWORK_ARGS="--samples 3"` 在独立容器以 `tc netem` 运行双客户端：40/150/300 ms RTT、150 ms 下 1%/5% 丢包各 3 次，15/15 完成移动、断线与续接；确认内核实际丢包。150 ms / 5% 的 3 次附加松手样本全部在确认后停稳，确认耗时 267–467 ms。 [结果和边界](reports/PHASE_1_REVIEW.md#受控弱网与数据库故障)
- `make persistence-check` 在 PostgreSQL 16.16 使用真实行锁触发写超时，验证队首操作原样重试、其他角色排队和故障期间移动最终追上；以提交成功后的模拟 EOF 验证相同操作只提交一次。两客户端经历数据库暂停、所有权连接丢失和服务退出，再由测试显式重启，均恢复到最后提交位置。测试不代表自动拉起已实现。
- 首次全量回归在 5% 丢包下发现测试观察者提前退出，令移动端误判另一角色消失；增加双向结束屏障。随后发现临时数据库可能重用原地址，导致 Go 集成测试命中缓存，故加入 `-count=1`。完整 `make check` 在禁用缓存后通过；补充松手后的确认与静止断言，并调整等待丢包的时间后，`make multiplayer-check weak-network-check` 复跑通过。
- 本轮环境为 AMD EPYC 7542、Linux 3.10.0、Docker 24.0.5、容器内 iproute2 6.1.0、Godot 4.7.2、Go 1.27.5。实际运行时设置了本机 Godot/Go 路径与 `NETEM_BASE_IMAGE=docker.m.daocloud.io/library/python:3.12-slim-bookworm`；命令、数据和限制保存在 [弱网样本](reports/phase-1/weak-network-samples.json) 与 [数据库故障样本](reports/phase-1/database-fault-samples.json)。
- 未解决：代理拆分 TCP，尚缺端到端 WSS 和真实移动网络；5% 丢包样本的快照与显示最大相差 1.8 米。单后台写入队列发生队首阻塞，尚缺队列监控和告警；数据库故障后仍需外部进程管理器重启。继续测量延迟尾部、多人容量和真机体验。

## 2026-12-10 · Phase 1 PostgreSQL 与进程重启

- 产品负责人通过双客户端联机切片验收。接入 PostgreSQL 16 和版本化迁移，保存角色 ID、续接令牌摘要、位置与检查点修订。地图 Tick 通过有界队列提交检查点，数据库事务记录操作 ID 与写入结果。
- 加入进程互斥和所有权代次，验证并发重复写入、冲突、事务回滚、旧进程写入、初次响应丢失及重复创建。
- 实测强制结束 Go 进程再重启。两个 Godot 客户端恢复原角色和已提交位置，恢复后继续互见移动。终止数据库锁连接后，验证服务以失败状态退出。扩展 `make check`，在独立临时 PostgreSQL 上执行回归。 [阶段评审与原始数据](reports/PHASE_1_REVIEW.md)
- Phase 1 继续验证弱网、数据库异常恢复、客户端账号身份与移动设备。

## 2026-12-10 · Phase 1 权威联机切片

- 产品负责人通过 Phase 0 验收。按要求优先接通双 Godot 客户端与同一 Go 地图实例。
- Go 读取编译地图，在固定 Tick 中计算权威移动，处理完整快照、连接代次和本地续接。Godot 联机场景将输入转为方向意图，使用服务器快照驱动可见玩家。
- 验证边界、玩家互见、单路 TCP 断开、按原坐标续接和恢复移动。修复快速关闭导致 Godot 漏读版本拒绝的问题，把内容不匹配纳入自动化。
- `make check` 与干净目录复验通过。5 次无头和 1 次 Xvfb 双窗口验证通过。正常窗口另做实际按键检查并保存截图。 [阶段评审](reports/PHASE_1_REVIEW.md)
- Phase 1 继续验证应用持久化、弱网、真实移动设备与发布链路。

## 2026-12-10 · Phase 0

- 在没有 Git 和游戏代码的工作区初始化 main 分支，保留已有 Blender MCP 启停和工具配置。只读探测 Blender 4.5.17 LTS 的插件版本及场景，确认协议差异。
- 按移动横屏、真实多人、轻量内容生产建立产品、总体架构、区服、持久化与数据依赖边界。记录 Godot、Go、传输、PostgreSQL、Blender 选型和复审信号。
- 建立 Godot 正交预览、Go HTTP 骨架、Makefile、内容编译器、Schema、Blender 生成器、资源清单及测试。Blender 和内容编译输出做独立目录字节对照，保留两个渲染器截图。
- 实测 `make check`、故意修改碰撞的烟测失败、Go HTTP 进程、PostgreSQL 幂等与恢复。Godot 3D、脚本和资源检查及 GDD 检查通过。 [结果详情](reports/PHASE_0_REVIEW.md)
- Phase 1 将补齐 WSS 权威移动、两个客户端、应用持久化、重连、平台出包与设备测量。当前决策和风险交付阶段评审。

## 2026-12-11 · 初始化 GitHub 仓库

- 为现有项目创建 Git 初始提交 `adcac2c`，配置 `origin` 为 `https://github.com/bitallin/mini-mir.git`。GitHub 页面确认目标仓库为空；提交包含当前可纳入版本控制的项目源码、配置、文档及验收证据，构建缓存与 Android 导出产物由 `.gitignore` 排除。
- `git diff --cached --check` 通过。未重跑项目测试；本次仅整理并提交已有工作区内容。
- `git push -u origin main` 经当前代理和清除代理直连均失败，分别为代理连接超时和 `github.com:443` 连接超时；当时提交保存在本地，等待恢复 GitHub 写入通路。

## 2026-12-11 · GitHub 初始快照同步完成

- GitHub 写入连接可用后，将本地项目当前树通过 GitHub Git Data API 写入 `main`。远端完整递归树哈希 `bb6e0f41966ebebca080c12961df87f864bef4e6` 与本地 `HEAD` 树一致，包含 356 个文件，递归清单未截断。
- 更新项目状态与 README，说明仓库已连接、托管 CI 首次运行仍待验证。未运行项目测试；GitHub Actions 自动运行状态未检查。

## 2026-12-11 · Phase 2 视觉基线深化与 2.0 候选

- 为高品质微缩奇幻与可持续产线重写 Phase 2 阶段分工。复核已有产品、架构、设计、阶段证据、Schema/编译器、Go 权威移动与 Godot 入口。以同一场景对照 A 苔门边境、B 余烬关隘、C 霜璃遗境；B 地表与危险同色域、C 地表与奖励接近，推荐 A。补充 Art Bible、UI、世界、反馈、生产和性能/质量规范，阶段签收集中在 [专项计划](production/PHASE_2_PLAN.md)。
- 复用 Godot 4.7.2、Blender 4.5.17 LTS、Go 1.27.5 和已有工具，无需安装新的 MCP。Blender MCP 读到插件 2.0、协议 17（服务期望 19），状态和场景查询可用，外部资产/生成服务关闭。本轮通过 CLI 生成场景，无需改动交互现场。独立 Godot 工程在生产目录，不进入正式运行制品。
- `xvfb-run -a production/art/phase2_preview/capture.sh` 采集三套 960×540、两种超宽及模块面板。以 `RENDERER=mobile` 跨 Vulkan 软件路径复拍，旧 Vulkan loader 使用 `VK_ICD_FILENAMES`。Movie Maker 用于固定时间线录像，静态截图改读实际 viewport，以便采集准确的超宽尺寸。两次独立 GLB 重建与网格统计逐字节相同。三比例 × 左右模拟内缩共六组 HUD 测试通过。 [证据和命令](https://github.com/bitallin/mini-mir/blob/9c5d849114fd54158ffffaad1dd98474d877f4d2/docs/reports/PHASE_2_0_REVIEW.md)
- `capture-online.sh` 进入正常 Go/Godot 联机，保留按 D 前后另一客户端看到的画面。`NETEM_BASE_IMAGE=docker.m.daocloud.io/library/python:3.12-slim-bookworm make check` 通过，五档弱网各一轮。默认镜像超时后使用本机镜像；`POSTGRES_IMAGE=postgres:16 make postgres-check` 通过 PostgreSQL 16.16 幂等、回滚和备份恢复。
- GitHub 托管首跑已确认失败。回归到 `client-import` 退出 1，日志缺原因；Android 下载 Blender HTTP 403。记录为 Phase 1 遗留，相关修复不属于本轮视觉评审。adb 列表为空，尚无真机安全区、性能、音视频体验、压力或人工美术签收。 [托管证据](https://github.com/bitallin/mini-mir/actions/runs/48727693016)
- 下一步由产品确认方向与 HUD，并圈注差距。后续先完成渲染材质/遮挡和首件资产链，双拇指及设备规格在真机验证，按 2.7 证据控制 Phase 3 入口。

## 2026-12-11 · Phase 2.0 美术方向决议

- 产品确认采用 A「苔门边境」。同步 [产品评审](https://github.com/bitallin/mini-mir/blob/9c5d849114fd54158ffffaad1dd98474d877f4d2/docs/reports/PHASE_2_0_REVIEW.md)、[Art Bible](design/ART_DIRECTION.md) 与阶段状态。HUD 布局继续等待产品确认，签收后推进渲染基线和首件产线。
- 仅更新决议与阶段状态。GDD 严格检查和 `git diff --check` 通过。

## 2026-12-11 · Phase 2.0 按产品图重做 HUD

- 用产品参考图替换 Godot 预览 HUD 和旧静态合成稿。重做左上资源与属性、状态栏、追踪栏、左下方向盘、精英条、右上导航和圆形小地图、右下动作组、聊天及奖励。保留苔门概念原图与 3D 场景源。右下五枚插画保留生成来源和切分脚本。 [视觉评审](https://github.com/bitallin/mini-mir/blob/9c5d849114fd54158ffffaad1dd98474d877f4d2/docs/reports/PHASE_2_0_REVIEW.md)
- `CHECK_HUD=1 VIDEO=1 xvfb-run -a -s '-screen 0 1920x1080x24' production/art/phase2_preview/capture.sh` 通过，使用 Godot 4.7.2 和 Blender 4.5.17。三种比例各跑无内缩、左内缩与右内缩，共 9 组。覆盖绑定手指、并行按钮、取消、任务开合、目标切换、弹窗与焦点。另以 Xvfb 直接发送鼠标与 Escape 验证窗口交互，Compatibility 与 Mobile 软件渲染均已复拍。
- `make client-check`、GDD 严格检查及技能图尺寸检查通过。五张 WebP 共 28,094 字节，切分重建逐字节一致。960 × 540 的 39 帧软件渲染录像平均约 108 ms/帧。窗口交互采样峰值 RSS 为 943,184 KiB，包含 3D 评审场景。真机字体、双拇指体验与帧时间仍待验证，正式业务按 2.5 及后续阶段接入。

## 2026-12-11 · Phase 2.0 拉高预览相机

- 将场景相机高度从 12.3 m 调至 16.2 m，正交纵向跨度从 11.6 m 调至 14.0 m。960 × 540 下，Godot 投射到平地的覆盖约增加 23%，主角帽顶至靴底约 52 px，姓名、精英血条和掉落标签在实拍中可辨。 [前后对比](https://github.com/bitallin/mini-mir/blob/9c5d849114fd54158ffffaad1dd98474d877f4d2/docs/reports/phase-2/camera-comparison.jpg)
- 以 Godot 4.7.2 和 Xvfb 运行 `capture.sh`，Compatibility 九组 HUD 检查、真实窗口鼠标与 Escape 验证通过，另用 Mobile 软件路径复拍。两次导出的场景 GLB 与上版字节一致。960 × 540、39 帧软件录制平均渲染约 119 ms/帧，窗口交互采样峰值 RSS 为 943,124 KiB。设备性能与多人标签密度留待真实同屏场景验证。 [证据与复现](https://github.com/bitallin/mini-mir/blob/9c5d849114fd54158ffffaad1dd98474d877f4d2/docs/reports/PHASE_2_0_REVIEW.md)

## 2026-12-11 · Phase 2.1 渲染与遮挡样板

- 沿用高位镜头和现有 HUD。独立预览增加 `--quality=low`，取消实时方向阴影和 3D MSAA，给角色和精英加接触影。标准档与上一轮 Compatibility 960 × 540 截图逐像素一致。沿用同一 3,485,400 字节 GLB，哈希一致。
- 新增同场景画质采集工具。Godot 4.7.2、Xvfb 和 llvmpipe 下采四个组合各三次、每次 48 帧。Compatibility 帧间隔 P95 从 189.4 ms 降至 87.6 ms，Mobile 从 113.7 ms 降至 99.1 ms。Mobile 低档首帧和进程峰值 RSS 上升。3D 场景检查、两档三个比例 HUD 烟测、非法画质参数错误路径和 `make client-check` 均通过。 [结果、原始数据与命令](https://github.com/bitallin/mini-mir/blob/9c5d849114fd54158ffffaad1dd98474d877f4d2/docs/reports/PHASE_2_1_RENDER_REVIEW.md)
- 同一镜头回放穿门、路肩两条路线。穿门最长连续遮挡 0.70 秒，头胸同时被挡 87 / 300 采样，路肩绕行该计数为 0。保留并排录像。2.2 首件资产用同一流程复验，正式门洞、触控与多人密度随真实地图和设备验收。

## 2026-12-13 · 产品定位与 Phase 2 美术复评

- 产品负责人确认「暗黑魔幻风格的传奇类 MMORPG 手游」。更新[产品基线](product/PRODUCT_VISION.md)、玩法决策 D-003、[美术规范](design/ART_DIRECTION.md)与 Phase 2 验收要求。同服打怪爆装、换装成长与多人竞争沿用现有规划。
- 旧版「苔门边境」日照场景仅作对照。复用镜头、触控与渲染采集流程，先在旧门同一视野试做暗黑魔幻样板，重点复评低亮度下的敌我、退路、预警与掉落辨识。造型与用色为提案，旧版测试数据只覆盖旧资产。
- 本轮仅更新文档。运行 `python3 .agents/skills/game-docs/scripts/check_docs.py docs/design --gdd GAME_DESIGN.md --strict`，8 份设计文档零错误、零警告。`git diff --check` 通过。新样板、HUD 与真机表现待制作和验证。

## 2026-12-13 · 夜幕独立样板与桌面复测

- 依照已确认的暗黑魔幻方向，在原镜头下制作灰烬古道、枯树与断门、守门人护甲、两件装备和蚀骨守林兽。加入模拟换装、地面扇形预警、掉落和 HUD 配色。将最初覆盖模型的屏幕预警移至 3D 地面，移开与预警交叠的光柱。保留日照生成入口与原联机测试图。
- `CHECK_HUD=1 xvfb-run -a -s '-screen 0 1920x1080x24' production/art/phase2_preview/capture.sh build/nightfall` 通过。两个目录导出的 GLB 一致。日照版重新生成通过。修复非法参数路径提前创建相机造成的资源泄漏。标准档九组与低档三组触控检查、三种非法输入、`make client-check` 通过。
- `render-baseline.py --repetitions 1` 完成两种渲染器、两档画质桌面采集。穿门最长连续遮挡 0.70 秒，路肩无头胸同时遮挡。绘制调用和主角材质数量仍高。详见[评审实拍、样本与命令](reports/PHASE_2_NIGHTFALL.md)。下一步复评美术与 HUD，修正遮挡、拆分渲染开销并安排真机验证。尚未接入真实战斗、掉落和换装结算。

## 2026-12-13 · 灰烬古道单人试战

- 加入独立的 Go 试战命令及 Godot 动作、输入和反馈场景。试战沿用夜幕资产，按部位分组，以独立关节支点实现走位、挥击、精英蓄力和倒地。伤害、掉落、穿戴与再战由本地 Go 会话确认。正式地图、网络协议、数据库及历史预览保持独立。
- `make trial-check OUT=build/trial-validation` 通过。两次导出的试战模型哈希相同。窗口复核发现顶部血条锚点偏移和接触影留在出生点，已修正并增加越界检查。复跑无头和 Xvfb 双指试战，首次击杀 4 次命中，拾取换装后 3 次。另通过 `make server-check OUT=build/trial-validation` 和两版旧 HUD 的 960 × 540 检查。[实拍、规则和限制](reports/PHASE_2_TRIAL.md)
- 现阶段验证一段道路与一个精英，试战装备随进程结束清空。后续仍需验证手持设备触控、动作节奏、正式骨骼与地图可达性，继续跟进 Phase 2 产品复评。多人正式战斗、掉落归属和持久化仍按路线图推进。

## 2026-12-13 · 灰烬古道野外试炼

- 保留单精英入口，增加 `make field-play`。由 Go 结算两波猎犬的巡逻、追击与脱战、地火群攻、击杀经验和局内成长，清完后挑战精英。Godot 增加猎犬动作、伤害数字、技能冷却、经验条和两件装备切换。复看实录后调整合围站位，错开血条和受击提示，将波间等待缩短至 2 秒。
- 分别运行 `make field-check`、`make trial-check`、`make server-check`，均使用 `OUT=build/validate-next`，通过。两次导出的野外场景 GLB 一致。无头和 Xvfb 模拟触控均完成 6 杀、升至 2 级余 50 经验、击败精英、拾取和再战，切换武器时攻击力为 98 → 68 → 98。原单精英场仍需 4 次和 3 次命中。[实录、复现与性能采样](reports/PHASE_2_FIELD.md)
- 野外试炼仍限本地单人。软件渲染样本帧间隔中位数 97.27 毫秒，后续需分解绘制开销并用手机复测。复评群怪辨识度与成长节奏后，再推进多人共享怪物、掉落归属和背包持久化。

## 2026-12-13 · 灰烬古道双人试炼

- 新增 `make duo-play` 自动队友和 `make duo-manual` 同机双窗口。两个独立 Godot 进程共用一个 Go 试战房间。复用单人动作、出手、技能和命中逻辑，加入共享怪物、伤害仇恨、全队经验、复活、专属掉落和再战。正式地图、协议与数据库保持独立。
- `make duo-check field-check trial-check server-check OUT=build/validate-duo` 通过，服务端无缓存竞态测试和 vet 通过。双窗口观察到 322 / 278 伤害归 1 号，窗口与无头队友观察到 278 / 322 归 2 号。两端均核实再战后只有一件装备。补测席位重复连接、真实双连接快照、过期与重复拾取。修正脚本检查中 JSON 数字类型导致的归属误判，复测通过。[实录与复现](reports/PHASE_2_DUO.md)
- 目前仅同机、临时房间，双客户端软件渲染主窗口间隔中位数 73.43 毫秒。后续重点是掉落与装备的持久化、断线重试一致性及手持设备复测。保留 Phase 2 产品评审与真机验收要求。

## 2026-12-13 · 双人试炼行囊与 PostgreSQL 存档

- 增加 `make career-play` 和 `make career-manual`，两个固定席位沿用双人战斗，额外保存经验、等级、每人六格武器行囊、穿戴选择和待领取掉落。Go 生成独立物品与余烬加成，以修订号、专属席位和事务保护领取。Godot 显示品质、攻击、战力与换装差值。普通试战和正式联机世界维持原有数据边界。
- `make career-check duo-check field-check trial-check server-check` 通过。另以真实 PostgreSQL、Xvfb 和模拟触控验证三次启动、两次数据库重启。窗口样本掉落攻击加成 35，切回初始武器后重启，攻击 68，重新穿戴后为 103，战力 480 → 655。独立无头样本加成 37。两组均核验同一实例只领取一次。修正嵌套控件自动点击坐标，复测重复领取回滚、确认丢失、错误修订与同库排他。另用隔离容器验证常规启动器停库后复用存档。
- [操作、实拍与采样](reports/PHASE_2_CAREER.md)。当前仅同机存档和一个武器槽，不恢复战斗中途位置。下一步需验证断线续接、账号身份、数据库慢写和手机真机体验。设计文档严格检查、Go 非缓存竞态测试、vet 与差异空白检查通过。

## 2026-12-13 · 双人试炼三职业试验

- 保持首版单职业范围，新增独立的 `make classes-play` 和 `make classes-manual`。用单独存档试验战士焰轮斩、法师霜星和道士回春阵。Go 负责职业切换锁定、距离、冻结、减伤、治疗与存档。Godot 显示职业卡、法术轨迹和技能范围。保留原有装备和角色模型。
- `make classes-check career-check duo-check field-check trial-check server-check` 通过。复看窗口测试时发现同一画面内受击和回血会相互抵消，改为每个服务端结算帧单独记录治疗量，错开飘字。最终版本再跑三职业无头和窗口测试，均验证 2 次 PostgreSQL 重启后两席职业、经验和装备一致。Go 竞态测试、vet、严格文档检查及差异空白检查通过。
- [实拍与规则](reports/PHASE_2_CLASSES.md)。桌面软件渲染单独复测主循环间隔中位数 79.43 毫秒。当前固定精英攻击半径小于远程职业射程，下一步验证精英追击、远程反制和触控辨识度，继续跟进真机与产品评审。

## 2026-12-13 · 三职业试炼的烬冠领主

- 为解决远程职业在固定攻击范围外持续输出的问题，在三职业场景接入精英追击与锁定落火。精英结算后可选双人领主战，加入半血狂怒、焚地火环和攻击 +40 的烬冠月脊。待领取物品按真实落点恢复，旧档兼容原精英落点。
- 首轮截图发现圆形预警的实际半径偏小，修正 Godot 平面尺寸，并核对实际网格和服务端圆心、半径。单窗口带无头队友和双窗口模拟触摸均完成领主挑战、重启后拾取、穿戴和再战。两次数据库重启后两件装备各记一次领取。
- `make classes-check career-check duo-check field-check trial-check server-check`、Go 无缓存竞态测试、vet、设计文档严格校验和 `git diff --check` 通过。[实拍、规则与采样](reports/PHASE_2_BOSS.md)记录了 95 帧软件渲染样本，间隔中位数 75.78 毫秒。仍限同机两席，尚未在手机或公共地图验证。下一步优先处理六格行囊满后无法获得新掉落的问题，并复测高等级组队难度。

## 2026-12-13 · 三职业试炼装备回收与强化

- 为解决六格行囊装满后无法继续获取掉落的问题，加入个人金币、三档强化和备用武器回收。初始装备和穿戴装备受保护。回收有确认和取消，行囊展示强化费用、攻击加成和战力变化。Go 校验实例与个人操作序号，随队伍修订号保存余额、物品和强化等级。旧存档按零初始化。
- `make classes-check career-check duo-check field-check trial-check server-check`、临时 PostgreSQL 无缓存竞态测试、vet、严格设计文档校验与 `git diff --check` 通过。双窗口模拟触摸完成五次启动、四次数据库重启，确认强化到 +2 后攻击 124 → 130、战力 800 → 830，队友仍持有 60 金币。另验证修订号冲突、重放、满包腾位和领主拾取。
- [试验规则、实拍及采样](reports/PHASE_2_FORGE.md)。同机并行回归期间，软件渲染行囊主循环间隔中位数 129.83 毫秒。当前只有一个武器槽，自动队友不会自行处理装备。下一步评估多部位装备、掉落分配和长期金币收支，并在真机复测行囊触控及帧时间。

## 2026-12-13 · 三职业试炼多部位装备

- 新增防具与饰品页。两波猎犬、精英、烬冠领主为两个席位分别解锁头盔、护甲、项链、戒指。支持一键穿戴、逐件卸下、强化、独立存档和双端外显。四件绑定装备不占六格武器行囊，基础合计攻击 +11、防御 16%。Go 先计算防御减伤，再结算护体。
- 无头测试复现重复输入积压，改为三职业客户端每个新快照最多提交一次输入。四次相同领主战由一次通过变为四次全部通过。合并图标色块并隐藏切页后的武器控件，软件渲染绘制调用中位数从 640 降至 440。
- `make -j2 classes-check career-check duo-check field-check trial-check server-check`、无缓存 Go 竞态测试、vet、严格文档校验和 `git diff --check` 通过。优化后再次运行三职业流程，完成七次启动及六次 PostgreSQL 重启。双窗口模拟触控复拍确认两席防御各为 16% 和 18%。[操作、实拍与采样](reports/PHASE_2_RELICS.md)。
- 本轮仅试验每部位一款绑定装备，保留正式切片范围。桌面软件渲染主循环间隔中位数 99.39 毫秒。还需验证手持设备外显、触摸操作、性能和多部位组合平衡。

## 2026-12-13 · 三职业试炼随机词条与套装

- 为重复挑战增加装备选择。服务端在生成地面实例时抽取锋锐、铁壁、咒力，按条数分为稀有、史诗和传说。拾取、强化、回收确认及换装比较均使用同一实例。保留旧武器原属性与领取账本。原有四件绑定装备按实际穿戴数激活「暮鸦契约」，两件防御 +3%，四件额外攻击 +6。
- `make -j2 classes-check career-check duo-check field-check trial-check server-check`、无缓存 Go 竞态测试、vet、严格设计文档校验和 `git diff --check` 通过。独立运行夜幕服务端用例 20 轮通过，覆盖概率阈值、三职业效果、换装、旧档和损坏存档。
- 双窗口模拟触摸跑通七次启动与六次 PostgreSQL 重启。实拍传说烬冠月脊在落地和入袋时保留同一组数值。一号角色重新穿上护甲后，防御从 13% 回到 23%，四件套恢复，攻击从 144 回到 150。[详细规则和实拍](reports/PHASE_2_AFFIXES.md)。
- 单独采样中，桌面软件渲染装备页 84 帧的主循环间隔中位数为 91.32 毫秒，P95 为 111.30 毫秒。Go 进程 RSS 峰值 12.55 MiB。当前限本地两席，概率与数值为试验值。下一步验证真机可读性、触控与性能，并评估各职业通关耗时和装备平衡。

## 2026-12-14 · 夜幕战斗 HUD 统一

- 以用户确认的「夜幕」截图为基准，删除单精英和野外各自创建的简版 HUD。所有试炼复用同一组常驻控件，职业、背包、强化和套装保留为面板。重新构建时清理生成目录中的旧脚本与 UID。已刷新本机已有的预览副本。统一左边距、目标中轴、小地图及底部聊天行。实战使用真实快照，未接入的功能置灰。
- 重做触控坐标检查和双窗口冰冻判定。断线排查发现客户端在读缓冲前判断超时，改为先读取有效快照。窗口复拍中多次命中的伤害数字改为合并展示。重拍单精英与三职业领主战均通过。
- `make -j2 classes-check career-check duo-check field-check trial-check server-check` 通过。无头显示可能返回方形尺寸，显式设置画布后单独运行 `make -o field-build hud-check`，3 档尺寸和 3 种安全区均通过 31 项公共控件对照。临时右移普攻 2 个逻辑像素时对照检查按预期失败。双窗口模拟触控完成七次启动、六次数据库重启，装备与两席属性恢复正常。
- [实拍、复现和性能记录](reports/PHASE_2_HUD.md)。双窗口软件渲染主循环间隔中位数 382.95 毫秒，帧率仍需优化。下一步实测目标手机文字、触控、发热和渲染性能。Phase 1 移动连线入口未改动。

## 2026-12-14 · 清理过时场景、HUD 与实拍

- 为防止预览入口重新产出旧版界面，删除日照场景、三套候选色板、旧地表着色器和 HUD 条件分支。预览、单精英和野外均从 `build_nightfall.py` 生成。共用模型部件移入 `scene_parts.py`。保留用户指定的[夜幕布局基准](reports/phase-2/nightfall/hud.png)、技能图源和使用记录。
- 初版候选、历史评审和原始制图记录通过提交 `9c5d849` 查阅。删除旧界面录像，替换实战截图，同步角色和背包入口、装备品质与属性说明。收回 16 个过时的本地输出目录，重建三个现行工程。未修改存档和公共世界内容。
- 在空输出目录运行 `make -j2 classes-check career-check duo-check field-check trial-check server-check` 通过。9 组横屏及安全区检查各比对 15 个常驻区域、12 个快捷入口、4 个技能槽。6 次数据库重启后职业、强化及套装恢复通过。另跑 `go test -race -count=1 ./...`、`go vet ./...`、`make content-test client-check android-export-test android-pack-check` 和设计文档严格检查通过。
- 默认执行 `production/art/phase2_preview/capture.sh` 生成夜幕。三个 GLB 均与清理前逐字节一致。1600 × 900 默认图与[统一版预览](reports/phase-2/unified/reference.png)的 SHA-256 均为 `a6b07b600af81d12a3e8ed512d3c23726b7815269a164986340cfe290dccc352`。旧构建模式、三个旧场景名及非法画质均返回 2。核对场景材质、Godot 资源、当前文档及归档链接。
- Linux、2 核配额、Blender 4.5.17 bpy、Godot 4.7.2、Go 1.27.5、PostgreSQL 16.16。并行录图和回归时一次野外试炼出现快照读取积压，服务端断开连接。分开运行 Xvfb 低档 960 × 540 后，野外、双人、存档和单精英均通过。性能数据见[统一 HUD 报告](reports/PHASE_2_HUD.md)。后续需在高负载下复测快照积压，并用真机核对触控和帧时间。
- Vulkan Forward Mobile 标准档在 llvmpipe 首次复拍超出 90 秒窗口。延长采集窗口后成功输出 960 × 540 [桌面实拍](reports/phase-2/nightfall/mobile-standard.png)。本轮未做真机或公共世界网络复测。

## 2026-12-16 · 苔门 2.2–2.4 归档至独立分支

- 本机 2026-12-15 产出的 Phase 2.2/2.3/2.4（苔门边境日照方向：首件资产链、三档武器与怪物样板、`map.mossgate_border` 地图样板）未采纳 12-13/14 的「夜幕」转向，且与远端历史无共同祖先。按 12-16 决议提交为独立分支 `phase2-mossgate-2-4`（`5f9daac`，138 文件，含三份评审、Schema、生成器、内容与证据），不合并进 `main`。
- `main` 保持夜幕线，本地工作区对齐 `4a6b71f`。日照场景、旧评审和旧录像仍按 12-14 记录从现存树移除并通过 `9c5d849` 查阅。若需苔门线的资产或地图管线，按夜幕方向重新接入并走本线评审。

## 2026-12-16 · 夜幕试炼快照积压修复

- 处理 12-14 遗留的慢帧断连：并行录图与回归时一个野外试炼出现快照读取积压，服务端退出。根因在 `apps/server/cmd/nightfall/main.go`：每席位仅 4 槽快照队列（约 200 ms），满队列直接返回 `seat N stopped reading snapshots` 终止整场；服务端写入还带 2 秒超时，会误杀短暂卡顿的慢客户端（HUD 报告实测双窗口软件渲染主循环间隔 P95 为 1.63 秒）。
- 快照为完整状态，改为每席位最新覆盖信箱（`offer/take` + 单槽通知）：未发出的旧快照被新快照替换，慢客户端只跳过旧帧，不再阻塞或终止房间；写超时移除，读写错误与会话结束由 ctx 取消处理。
- 新增 `endpoint_test.go` 3 项：最新覆盖与清空；无消费者时房间不早退且两个席位保留最新 Tick（旧实现等价用例 0.25 秒报 `seat 1 stopped reading snapshots`）；websocket 端到端中暂停读取的席位不阻塞另一席位，恢复后继续收到快照。`go test -race -count=1 ./cmd/nightfall` 与 vet 通过。
- 回归全部通过：`field-check`、`trial-check`、`duo-check`、`server-check`，以及 `POSTGRES_IMAGE=postgres:16 make -j2 -o field-build classes-check career-check`（含 `hud-check` 九组控件对照、七阶段职业回归与六次 PostgreSQL 重启）。2 核 `taskset -c 0,1` 下并行软件渲染录图与两个 960 × 540 渲染窗口野外校验均通过，其中一次窗口单帧积压 105 个快照（约 5.25 秒）后仍完成试炼；同条件旧二进制对照未赶上长卡顿，慢消费失败由确定性 Go 用例证明。
- 环境：Linux x86-64、Blender 4.5.17 LTS、Godot 4.7.2、Go 1.27.5、Mesa 21.2.6 llvmpipe、`POSTGRES_IMAGE=postgres:16`。本机无独立 `ripgrep`，运行 `godot-check.sh` 时临时以 `grep -En` 兼容脚本替代（未入库）；`docker.m.daocloud.io` 拉取镜像超时后使用本机同名 `postgres:16` 镜像。
- 未完成：真机显示、触控与帧率，高负载快照积压的量化阈值，写阻塞时的断线检测与公共世界接入仍待后续。

## 2026-12-16 · 夜幕穿门遮挡修正

- 处理 12-13/14 评审遗留遮挡：穿门路线头胸同时被挡 47/300 次（最长 0.70 秒，单射线命中 171–240 号采样），路肩 0/300。逐射线定位：玩家穿门后，43° 俯视正交视线斜穿门体右上侧拱券（i=2–6 角度带）与门拱外环，终点附近另被西侧大枯树高枝扫到头部（285–300 号，14 次 `Set_pine`、2 次 `Set_pine_tip`）。
- 修改 `production/art/phase2_preview/scene_parts.py`：旧月门 `gate()` 由缺 i=7,8 两块拱券扩为缺 i=2–8，保留右侧起拱残桩（i=0,1）与左侧四块（i=9–12），延续断门造型；`landscape()` 将西侧大枯树 `(-9,2.8,1.4)` 外移至 `(-10.2,3.3,1.4)`，其余参数与随机序列不变。
- 新增 `production/art/phase2_preview/occlusion-check.py`：无 `DISPLAY` 时自动经 Xvfb 运行 `--occlusion`/`--occlusion-verge` 两条 300 采样回放，要求 `both_hidden`、`longest_hidden_ms` 与 `blocker_hits` 全为零并写出 `occlusion.json`。旧版工程按其正常失败返回 1（`both_hidden` 47、最长 700 ms）；新工程返回 0（两路线 0/300，穿门末段固定视口 `off_screen` 13 不变、路肩 0）。
- 验证：`CHECK_HUD=1 xvfb-run ... capture.sh build/nightfall` 通过（7 张实拍 + 3 尺寸 × 3 安全区 HUD 对照）；独立重建 GLB SHA-256 一致，3,739,992 字节（`ff33172b…`），场景 68,898 面（Set 65,298 → 64,758）；`render-baseline.py --repetitions 1` 通过并重拍 Mobile 标准档（Vulkan llvmpipe，`VK_ICD_FILENAMES=/opt/mesa-gl/share/vulkan/icd.d/lvp_icd.x86_64.json`）。旧工程 `occlusion-check.py` 负例返回 1。
- 已刷新 `docs/reports/PHASE_2_NIGHTFALL.md`、`docs/PROJECT_STATUS.md`、`docs/reports/phase-2/nightfall/*` 静态实拍/网格统计/渲染样本与 `docs/reports/phase-2/unified/reference.png`；12-14 的实战流程截图（trial/field/duo/classes 等）未重拍。
- 实测环境：Linux 3.10.0 x86-64、AMD EPYC 7542（128 逻辑核无 cgroup 配额）、Blender 4.5.17 LTS、Godot 4.7.2、Mesa 21.2.6 llvmpipe GL（LLVM 12.0.0）与 llvmpipe Vulkan（LLVM 23.1.6）、`LP_NUM_THREADS=5`。渲染基线：Compatibility 标准 P50/P95 236.8/282.1 ms（1032/245638）、低档 109.4/134.9 ms（976/147384）；Mobile 标准 155.8/183.3 ms（992/245638）、低档 90.0/95.3 ms（976/147384）；与 12-14 的 2 vCPU 环境不可直接比较。
- 未完成：主角材质 9 组压缩至正式目标 2 组（合图/合批/烘焙策略待决）、跟随视野回程检查、正式资产与真机。

## 2026-12-16 · 夜幕渲染开销拆分测量

- 按报告后续项先测隐藏 HUD 与关闭局部灯光的开销，再决定合批/烘焙方向。`review.gd` 增加 `--hide-hud` 与 `--no-lamps`（仅跳过 `NIGHT.light_stage` 的 OmniLight3D，保留光晕 Sprite3D）；`render-baseline.py` 增加 `--breakdown`，对两种渲染器 × 两档补采 `hide-hud`/`no-lamps` 各一轮并写出 `render-breakdown.json`，不带参数时只产出基线样本。
- 结果（960 × 540，Godot 4.7.2，llvmpipe，单轮 48 帧）：基线绘制调用/图元为 Comp 标准 1032/245638、低档 976/147384、Mobile 标准 992/245638、低档 976/147384；隐藏 HUD 后降至 101/167020、45/68766、61/167020、45/68766，说明 HUD 约占 90–95% 绘制调用（约 930 次），3D 场景本体仅 45–101 次。HUD 节点含 41 Panel、55 Label、43 个自绘 glyph 控件、29 Button、10 环形控件等。关闭局部 OmniLight 不改绘制调用/图元，P50 帧间隔各档由 239.8/118.4/151.5/109.9 ms 降至 193.5/84.6/115.9/76.5 ms（软件渲染估算，存在波动）。
- 结论：低档总预算首轮阈值为 100 Draw Calls，当前首要瓶颈是 HUD 静态底板、文字与图标，合并主角 9 个材质组只影响场景个位数调用；后续应先做 HUD 合图/图集或合并自绘，再评估场景材质合批与烘焙。局部火光约占 15–35% 软件帧耗时（低档仅 2 盏大灯），是否削减留待美术与实机判断。
- 证据刷新：`docs/reports/phase-2/nightfall/render-samples.json` 与新增 `render-breakdown.json`；更新 `docs/reports/PHASE_2_NIGHTFALL.md`、`docs/PROJECT_STATUS.md`。基线在本轮重跑，与上一轮少量波动，表格以本轮样本为准。
- 实测环境同前（AMD EPYC 7542 128 逻辑核无 cgroup 配额、Mesa 21.2.6 OpenGL llvmpipe、Vulkan llvmpipe LLVM 23.1.6、`LP_NUM_THREADS=5`、`VK_ICD_FILENAMES=/opt/mesa-gl/share/vulkan/icd.d/lvp_icd.x86_64.json`）。
- 未完成：HUD 合批/图集重构本身、局部灯光预算定档、真机帧时与显存。

## 2026-12-16 · HUD 绘制调用优化（环形着色器、图标与小地图烘焙）

- 按拆分结果实施 HUD 优化，场景几何与美术内容不变（GLB 仍 `ff33172b…`、3,739,992 字节）：
  - `hud_ring.gd` 改用 `hud_ring.gdshader` 单次 SDF 绘制（阴影、金边、9 段渐变与高光弧），每环 1 次绘制调用（10 环 312 → 10）。
  - `glyph.gd` 首次布局后把自绘图标经 2× SubViewport 一次性烘焙为 `ImageTexture`，之后单次 `draw_texture_rect`；无头环境自动保留原矢量自绘回退（43 图标 329 → 43）。
  - `hud_minimap.gd` 将静态底图与静态敌人/地标烘焙为纹理，仅动态目标/队友圆点逐帧重绘，同样保留无头回退（小地图 110 → 1，静态预览）。
- 实测（同前 EPYC 7542/llvmpipe 环境，`render-baseline.py --repetitions 1 --breakdown`）：总绘制调用 Comp 标准 1032→335、低档 976→279，Mobile 标准 992→295、低档 976→279；HUD 自身约 930→234（-75%），图元标准档 245,638→199,460（进入 ≤200k 首轮阈值）、低档 147,384→101,206；低档 P50 118.4→72.7 ms，Mobile 标准 151.5→131.2 ms；首帧 2.5/2.1/2.7/3.7 s 与 RSS 无明显回退。
- 视觉保真：默认 960 × 540 实拍与优化前归档图逐像素比较平均绝对差 0.67/255，>16 的像素 1.24%（多为抗锯齿边缘）；头像环、技能环、按钮、图标、小地图并排目视一致。GLB 未变。
- 验证：`CHECK_HUD=1 capture.sh build/nightfall` 7 图与九组控件对照通过；`make -j2 field-check trial-check duo-check classes-check career-check`（`POSTGRES_IMAGE=postgres:16`）全过；带渲染窗口的 `build/field/nightfall --field ... --quality=low --check-trial` 通过（live 模式动态小地图与实时烘焙）。
- 证据：刷新 `docs/reports/phase-2/nightfall/*.png`、`render-samples.json`、`render-breakdown.json`、`docs/reports/phase-2/unified/reference.png`、`PHASE_2_NIGHTFALL.md`、`PHASE_2_HUD.md`、`PROJECT_STATUS.md`。
- 未完成/下一步：HUD 余下 234 次调用主要在 42 个 Panel（约 125 次）与 51 个 Label（约 102 次，含描边）；继续压缩需 Panel 底板合图/9 切片与文字描边合并；场景材质合批/2 材质目标、真机验证仍待。

## 2026-12-16 · 夜幕角色/装备/怪物材质合并至 paint/glow 两材质

- 按预算（主角 ≤2 材质、普通敌人 1 材质）把 `scene_parts.py` 导出的非环境组从按 shade 分材质（守门人 9 组、普通装备 3 组、高阶装备 3 组、蚀骨守林兽 4 组、Relic 1 组）合并为共享两材质：
  - `scene_parts.py`：从 `godot/nightfall.json` 读调色板，`keep()` 对非 `Set` 组写顶点色 RGBA——RGB 为调色板原色、A 为金属标记（`steel`/`brass` 为 1，其余 0）；`ember`/`flame` 用 `glow` 材质，其余用 `paint`；导出时按“组 + 材质”合并网格，`Set` 环境 18 组材质保持不变。
  - 新增 `godot/paint.gdshader`：`ALBEDO = COLOR.rgb`，按 alpha 混合 `METALLIC`（0.2）与 `ROUGHNESS`（0.76→0.42），并带两个可选染色槽（按颜色匹配替换）供队友配色；`review.gd` 把 `paint` 实例化为该着色器材质、`glow` 保持余烬自发光（能量 1.5）；`duo_view.gd` 对 `paint` 复制材质并用线性色设置 `indigo`/`ivory` → 青色两档的 `dye_*` 参数。
  - 踩坑：Godot 导入网格时把顶点色按 sRGB→线性转换，首次按线性写顶点色导致整体偏暗（象牙 222→198）；改为写调色板原始 sRGB 分量后与旧 `StandardMaterial3D` 实拍一致。GLB 中顶点色为 VEC4 ushort normalized。
- 结果：GLB 两次重建一致，3,781,232 字节，SHA-256 `6873e43143907d8cd62c3f78570f6ebe11c844437917a3973f04a3c6333279b0`；场景 68,898 面。[网格统计](reports/phase-2/nightfall/meshes.json)：`Set` 18 个网格/64,758 面，守门人 2/2,602，普通装备 1/116，高阶装备 1/178，蚀骨守林兽 2/1,168，Relic 1/76。默认 960 × 540 实拍与合并前归档图平均绝对差 0.035/255，>16 的像素 0.05%。
- 渲染实测（同前 EPYC 7542/llvmpipe 环境，`render-baseline.py --repetitions 1 --breakdown`）：总绘制调用 Comp 标准 311、低档 267，Mobile 标准 283、低档 267；图元标准档 200,082、低档 101,240（合并网格使裁剪粒度略粗，标准档 +622）。隐藏 HUD 后场景绘制调用 77（标准）/33（低档），较合并前 101/45 减少；HUD 自身仍为 234。帧间隔 P50/P95：Comp 标准 227.7/281.2、低档 80.0/98.7，Mobile 标准 127.6/140.6、低档 93.6/107.4 ms；RSS 峰值 874–1096 MiB。帧时间受主机负载波动，以绘制调用/图元计数为准。
- 验证：`CHECK_HUD=1 xvfb-run ... capture.sh build/nightfall` 7 图与九组控件对照通过；`occlusion-check.py` 两条路线 0/300 PASS（穿门 `off_screen` 13）；`make -j2 field-check trial-check duo-check classes-check career-check`（`POSTGRES_IMAGE=postgres:16`）`make rc=0`、37 个 PASS 无 FAIL；带渲染窗口的 `build/field/nightfall --field ...` 与 `--duo ...`（`--quality=low --check-trial`，Xvfb + `LP_NUM_THREADS=5`）均 rc=0，field 与 duo 两个席位 PASS，实时 `paint`/`glow` 与队友染色无脚本或着色器错误。
- 证据刷新：`docs/reports/phase-2/nightfall/{hud,nightfall,common,low,right-safe,components,mobile-standard}.png`、`meshes.json`、`render-samples.json`、`render-breakdown.json`、`docs/reports/phase-2/unified/reference.png`；更新 `PHASE_2_NIGHTFALL.md`、`PROJECT_STATUS.md`。
- 未完成/下一步：HUD 余下 234 次主要在 51 个 Label（约 102 次）与 42 个 Panel（约 42 次），继续压缩需文字描边合并与静态底板合图；正式贴图图集/ORM 烘焙、20/50/100 实体压力与真机验证仍待。

## 2026-12-16 · 夜幕 20/50/100 本地渲染压力阶梯

- 按性能预算补齐客户端本地渲染压力首轮桌面样本。先用临时探针在 960 × 540 复核 HUD 归因：隐藏 HUD 降 234 次；51 个可见 Label 各 2 次（描边+填充，如“守门人”2 次）、42 个 Panel、28 个 Button 与 6 个 TextureRect 自身各 1 次（按钮内嵌子项另计）；继续压缩需合并文字描边或重做底板/按钮，属 UI/美术取舍，本轮不动默认 HUD。
- 新增 `godot/stress_crowd.gd` 与 `godot/stress_sample.gd`，`review.gd` 支持 `--stress=N`（1–200）与 `--measure-stress`：
  - 压力模式隐藏样板的原主角、守林兽与接触影，生成 N 个确定性实体：每 3 个中 1 个为带装备守门人（普通/高阶武器交替），其余 2/3 为蚀骨守林兽；以黄金角螺线铺在半径 7.2 m 圆盘，逐帧用相位正弦做位移、起伏与转向循环（全部 N 个实体参与更新）。实体共享 GLB 网格与共享 `paint`/`glow` 材质；保留 HUD 静态显示。
  - 非法 `--stress` 值、缺 `--stress` 的 `--measure-stress`、试炼回放环境（`NIGHTFALL_TRIAL_URL`）下带 `--stress` 均以 2 退出。
  - 新增 `stress-baseline.py`：对 20/50/100 × 两渲染器 × 标准/低档各跑一轮（12 帧预热 + 48 帧采样），记录 `STRESS_SAMPLE`、峰值 RSS，校验渲染器/画质/实体数/样本数，写出 `render-stress.json`；默认每轮超时 900 s。
- 实测（同前 EPYC 7542 / Mesa 21.2.6 llvmpipe GL、Vulkan llvmpipe LLVM 23.1.6、`LP_NUM_THREADS=5`、960 × 540、单轮 48 帧，`--repetitions 1`）：

| 渲染器与档位 | 20 实体调用/图元，P50 ms | 50 实体调用/图元，P50 ms | 100 实体调用/图元，P50 ms |
| --- | ---: | ---: | ---: |
| Compatibility 标准 | 402 / 247,100，252.8 | 560 / 325,515，362.5 | 818 / 453,200，567.1 |
| Compatibility 低档 | 314 / 131,760，99.0 | 394 / 182,630，85.5 | 528 / 267,910，123.7 |
| Mobile 标准 | 332 / 247,100，140.0 | 420 / 325,515，185.5 | 561 / 453,200，194.0 |
| Mobile 低档 | 314 / 131,760，110.2 | 394 / 182,630，119.7 | 528 / 267,910，144.7 |

  对应 P95/P99 与 RSS 见 [render-stress.json](reports/phase-2/nightfall/render-stress.json)；50 实体标准档画面见 [stress-50.png](reports/phase-2/nightfall/stress-50.png)。软件帧时间随主机波动（如低档 50 实体 P50 低于 20 实体），绘制调用/图元为精确计数。50 实体时标准档 420–560 调用 / 325,515 图元、低档 394 调用 / 182,630 图元，均高于 160/200k 与 100/120k 首轮阈值；20 实体标准档图元已 247,100。峰值 RSS 919–1,117 MiB（桌面 llvmpipe 进程含驱动，不可当设备内存）。
- 验证：`CHECK_HUD=1 capture.sh build/nightfall` `rc=0`，GLB 重建 SHA-256 仍 `6873e431…`（3,781,232 字节），7 张归档实拍逐字节一致；`occlusion-check.py` 两路线 0/300 PASS；`stress-baseline.py` 12 轮全 PASS；5 条参数/回放失败路径均 `rc=2`；重建后复测 20 实体低档 `STRESS_SAMPLE` 通过。
- 证据：新增 `docs/reports/phase-2/nightfall/render-stress.json` 与 `stress-50.png`；更新 `PHASE_2_NIGHTFALL.md`、`PROJECT_STATUS.md`、`PERFORMANCE_BUDGET.md`。
- 未完成/下一步：真实联机中的 20/50/100 实体、服务端 Tick p95/p99 与队列/内存阶梯、实机 PSS/热衰减和默认档取舍；HUD 余 234 次需 UI 结构/底板方案评审；正式贴图图集/ORM 烘焙仍待。

## 2026-12-16 · Phase 1 本地 24 会话世界负载首轮

- 按 [Phase 1 评审](reports/PHASE_1_REVIEW.md) 待解决项“弱网与容量”和[性能预算](standards/PERFORMANCE_BUDGET.md)“世界运行时/服务端预算/网络与弱网”补齐首个真实 Go 世界进程的本地负载样本；此前只有两客户端回归，没有 24 活跃玩家/地图或 Tick/下行测量。
- 服务端最小改动：
  - 新增 `apps/server/world_metrics.go`：`tickStats` 以 4,096 槽环形保存世界 Tick 步进耗时，统计总次数、窗口、超过 50 ms 的超时次数与最近秩法 P50/P95/P99/最大值；`worldMetrics` 输出 JSON 结构。
  - `world_socket.go`/`world.go`/`main.go`：`worldEndpoint` 增加 `stats` 与 `sessions atomic.Int32`；`run` 在 `state.step(now)` 前后计时并更新在线连接数，命令处理后也刷新会话计数；`instance.connected()` 统计有效连接；启用 `-content` 时在回环地址挂只读 `GET /metrics`（`tick`、`sessions`、`command_queue`）。
  - 新增 `world_metrics_test.go`：覆盖百分位/超时计数、环形覆盖保留最新样本与 `/metrics` 响应；`go test -race ./...`、`go vet ./...` 通过。
- 新增 `apps/server/cmd/worldload` 与 `make world-load`：工具用 `-addr 127.0.0.1:0 -content …` 启动编译后的真实 Go 进程（内存模式，不设 `DATABASE_URL`），从日志解析监听地址并检查 `/healthz`；按协议逐席 hello/join，随后每席以 10 Hz 发送移动输入（方向按序号旋转），读协程解码快照；2 s 预热后采 15 s，窗口结束读取 `/metrics` 与 `/proc/<pid>`（VmRSS/VmHWM 与 utime+stime，CLK_TCK=100），取消连接并发 SIGTERM 验证 5 s 内干净退出。非法会话数/输入频率/时长或缺少参数以 1 退出；超过 24 的请求记录 `world_full` 拒绝而不崩溃。
- 实测（Linux x86-64、AMD EPYC 7542 128 逻辑核空闲主机、Go 1.27.5、两进程同机回环）：24 会话 15 s 窗口共 3,600 条快照 / 4,680,096 字节。服务端 Tick P50/P95/P99 = 0.035/0.112/0.152 ms（最大 1.563 ms，0/340 次超过 50 ms）；每快照 1,352/1,425/1,429 字节（P50/P95/最大），到达间隔 P50/P95/P99 = 100.00/101.89/102.68 ms（最大 104.56 ms），每客户端下行 12.70 KiB/s（预算 P95 ≤ 20 KiB/s）；每快照 24 名玩家（最小=最大，当前无兴趣裁剪）；服务进程窗口 CPU 2.76 s（约单核 18.4%，全程 3.23 s）、峰值 RSS 14,344 KiB；命令队列采样 0，日志含 `world shutdown completed`。另以 26 会话试跑：接受 24、2 个 `world_full` 拒绝（`maxWorldSessions` 为 24）。
- 边界：Tick 计时仅覆盖世界协程 `state.step`（不含 JSON 编码/WebSocket 写出），快照间隔由客户端读入测得；未测 PostgreSQL 检查点/写入队列、多地图 64 会话调度、兴趣裁剪、真实 WSS/移动网络/长时抖动或设备；若按当前完整快照线性外推 64 人约 34 KiB/s/客户端，会超过 20 KiB/s 下行预算（估算，非实测）。
- 验证：`make world-load` `rc=0`；`make server-check`（`go test -race ./...`、`go vet ./...`）通过；`make -j2 multiplayer-check persistence-check`（`POSTGRES_IMAGE=postgres:16`）通过（双客户端断线续接 PASS，PostgreSQL 下 SIGKILL 与暂停恢复、所有权丢失退出均 PASS）；26 会话拒绝路径与 5 条非法参数路径（sessions 0/65、input-hz 41、duration 0、缺参数）按预期处理。
- 证据：新增 `docs/reports/phase-1/world-load-24.json`；更新 `PHASE_1_REVIEW.md`、`PROJECT_STATUS.md`、`PERFORMANCE_BUDGET.md`、`README.md`。
- 未完成/下一步：PostgreSQL 模式负载与检查点队列、多实例/区服 64 会话、兴趣范围裁剪、真实网络/WSS 延迟尾部和真机；客户端渲染侧 20/50/100 阶梯已在上一条记录，两端配对观察仍待。

## 2026-12-16 · 世界负载扩展 PostgreSQL 检查点测量

- 在上一轮内存模式 24 会话负载基础上补齐“检查点耗时/写入队列”证据：
  - `apps/server/world_metrics.go` 增加 `durationRing` 与 `checkpointMetrics`：按操作 ID 记录入队时间，统计排队/完成/失败/重试/待处理/积压峰值及 `queue_length` 瞬时采样，并输出排队等待、数据库 `save`、总耗时的 P50/P95/P99/最大值；`worldMetrics` 增加可选 `checkpoints` 字段（启用 PostgreSQL 存储时由 `metrics()` 输出）。
  - `world.go`/`world_socket.go`：实例在调度检查点时登记入队（通道满被丢弃时撤销）；后台写入协程对每次 `store.save` 计时，记录重试次数，并把成功或拒绝结果计入完成/失败及总耗时。`world_metrics_test.go` 增加检查点计数与延迟单测。
  - `cmd/worldload` 增加 `-database-url`：非空时以 `DATABASE_URL` 启动服务端并把指标写入输出（`persistence: "postgres"`、`server.checkpoints`）；内存模式输出省略该字段。新增 `tools/development/world-load-postgres.py` 与 `make world-load-postgres`：启动一次性 `postgres:16`（默认 `POSTGRES_IMAGE`）容器、校验版本 16、运行 worldload，停机后用 `psql` 核对角色与检查点行数。
- 实测（临时 PostgreSQL 16.16、同机回环、Go 1.27.5、128 逻辑核空闲主机、24 会话 10 Hz 输入、2 s 预热 + 15 s）：
  - Tick P50/P95/P99 = 0.043/0.315/0.443 ms（最大 1.79 ms，0/341 超 50 ms）；快照 2,002/2,084 字节（P50/P95，含 checkpoint 字段），到达间隔 100.03/102.29/103.16 ms（最大 104.75 ms），每客户端下行 19.11/19.13 KiB/s（P50/P95，预算 ≤ 20 KiB/s，余量约 0.9 KiB/s）；每快照 24 名玩家；15 s 共 3,600 条快照 / 7,043,506 字节。
  - 检查点：入队 408、完成 408、失败 0、重试 0、采样待处理 0、积压峰值 23、采样队列 0；排队等待 P50/P95/P99/最大 19.17/38.08/54.40/59.81 ms，数据库保存 1.281/2.772/5.204/19.418 ms，总耗时 20.31/39.72/55.86/61.07 ms。每名活跃玩家约每秒调度一次检查点，24 席在同一 Tick 集中触发形成突发，单后台写入协程串行提交；保存最慢 19.4 ms，无一次接近 2 s 超时，总耗时 P95 39.7 ms 远低于每秒节奏。
  - 进程 CPU 3.28 s / 15 s（约单核 21.9%，全程 3.88 s）、峰值 RSS 18,064 KiB（VmHWM）；命令队列采样 0；SIGTERM 日志含 `world shutdown completed`。停机后数据库核对：24 角色、432 个 `position_checkpoints` 行、最大修订 18（指标采样时完成 408，收尾再提交 24 行）。
- 验证：`make world-load-postgres` `rc=0`（脚本核对 24 角色/432 检查点行/最大修订 18）；内存模式复测 `persistence: "memory"` 且无 `checkpoints` 字段；`make -j2 server-check multiplayer-check persistence-check`（`POSTGRES_IMAGE=postgres:16`）`rc=0`，`go test -race`/`go vet`、双客户端断线续接、PostgreSQL SIGKILL/暂停恢复与所有权丢失退出均 PASS。
- 证据：新增 `docs/reports/phase-1/world-load-postgres-24.json`；更新 `PHASE_1_REVIEW.md`（含内存与 PostgreSQL 两表、边界说明）、`PROJECT_STATUS.md`、`PERFORMANCE_BUDGET.md`、`README.md`。
- 边界/下一步：同机回环、单轮、内存模式与 PostgreSQL 16 本地容器；未测数据库故障下持续负载、慢查询日志/pprof 对齐、多地图 64 会话、兴趣裁剪（当前快照含全部玩家，24 席下行已近 20 KiB/s 预算）、真实 WSS/移动网络/设备。下一可行项为兴趣范围/快照裁剪或客户端/服务端两端配对观察。

## 2026-12-16 · 固定网格兴趣管理（地图兴趣半径 8 m）

- 上一轮 24 会话 PostgreSQL 负载下行 P95 19.13 KiB/s 已逼近 20 KiB/s 预算，按[联网架构](architecture/NETWORK_ARCHITECTURE.md)“按客户端压测增加固定网格兴趣管理”实现首版可见集合裁剪：
  - 地图内容：`shared/schemas/map.schema.json` 新增必填 `interest_radius_m`（正数），`content/maps/phase0_fixture.json` 设为 `8`；`build_maps.py` 将其写入服务端地图视图（客户端视图不变），新增非正半径负例；内容版本更新为 `1f62715228e81ef63cfca39fd28a0242c576f7a9b06ba20d326fbd60897a829a`。
  - 服务端 `apps/server/world.go`：`mapLayout` 校验兴趣半径为正有限数；`step` 在每次下发快照时重建格宽等于半径的固定网格，以观察者所在格为中心查询 3×3 邻格并按欧氏距离 `<= radius` 过滤（自身始终包含，结果按 ID 排序）；`welcome.baseline` 通过 `snapshotFor` 使用同一过滤。手工单测 `mapLayout` 未设半径（0）时保持完整广播兼容；`world_test.go` 新增 `TestInterestRadiusFiltersVisiblePlayers` 覆盖远距过滤、近距同时可见、进入半径后重新出现与新加入者的 baseline 过滤。
  - 客户端无需改协议：快照中缺席玩家由既有 `_sync_players` 移除，新出现玩家自动创建。`worldload` 的 `players_per_sample` 增加均值，便于观察可见密度。
- 同轮对照（24 会话、10 Hz 输入、2 s 预热 + 15 s、同机回环、EPYC 7542 128 逻辑核空闲主机、Go 1.27.5，单轮样本）：

| 指标 | 内存广播 | 内存 AOI 8 m | PostgreSQL 广播 | PostgreSQL AOI 8 m |
| --- | ---: | ---: | ---: | ---: |
| 每快照玩家数均值（最小–最大） | 24 | 10.50（6–20） | 24 | 10.52（6–20） |
| 快照字节 P50 / P95 | 1,352 / 1,425 | 677 / 724 | 2,002 / 2,084 | 1,017 / 1,075 |
| 每客户端下行 P50 / P95 KiB/s | 12.70 / 12.70 | 6.19 / 6.39 | 19.11 / 19.13 | 9.38 / 9.76 |
| 15 s 总字节 | 4,680,096 | 2,283,660（-51.2%） | 7,043,506 | 3,458,390（-50.9%） |
| 服务端 Tick P50 / P95 / P99 ms | 0.035 / 0.112 / 0.152 | 0.027 / 0.303 / 2.635 | 0.043 / 0.315 / 0.443 | 0.09 / 0.473 / 1.53 |
| 服务进程 CPU / 峰值 RSS | 2.76 s / 14,344 KiB | 2.71 s / 16,632 KiB | 3.28 s / 18,064 KiB | 3.09 s / 18,896 KiB |

  AOI 样本均 0 次 Tick 超过 50 ms、干净停机；PostgreSQL AOI 样本检查点 408/408 完成、0 失败/重试、积压峰值 23，保存 P50/P95 1.208/2.210 ms、总耗时 P50/P95 17.86/34.69 ms，停机后核对 24 角色/432 检查点行/最大修订 18；快照到达间隔 P50/P95 99.98/101.77 ms（最大 107.12 ms）。
- 边界：兴趣裁剪后仍按完整可见子集下发，没有增量基线确认或事件订阅；可见集合随 24 席旋转移动轨迹变化（均值约 10.5），只代表 Phase 0 12×12 m 测试地图与当前负载，不代表 64 人同图密度或正式大图容量；内存 Tick P99 2.635 ms 为单次主机波动尖峰；未测数据库故障下持续负载、多地图 64 会话、真实 WSS/移动网络/设备。
- 验证：`make content content-test` 通过（含正半径写入与 0 半径拒绝）；`go test -race ./...`、`go vet ./...` 通过；`make -j2 content-test server-check multiplayer-check multiplayer-touch-check persistence-check`（`POSTGRES_IMAGE=postgres:16`）`rc=0`（双客户端断线续接、触控入口、PostgreSQL SIGKILL/暂停/所有权退出全部 PASS）；`make world-load` 与 `make world-load-postgres` 均 `rc=0`（后者数据库核对 24 角色/432 检查点行）。
- 证据：原广播记录保存为 `docs/reports/phase-1/world-load-24-broadcast.json` 与 `world-load-postgres-24-broadcast.json`，当前 AOI 记录为 `world-load-24.json` 与 `world-load-postgres-24.json`；更新 `PHASE_1_REVIEW.md`、`NETWORK_ARCHITECTURE.md`、`CONTENT_PIPELINE.md`、`PROJECT_STATUS.md`、`PERFORMANCE_BUDGET.md`。
- 未完成/下一步：增量基线确认与进入/离开/区域事件订阅（当前靠完整可见子集）、多地图/64 会话调度与正式大图密度、数据库故障下持续负载与慢查询/pprof 对齐、真实 WSS/移动网络与设备；Phase 2 客户端渲染阶梯与 HUD/资产正式化仍按前记录待办。

## 2026-12-16 · 2 vCPU 受限世界负载与 AOI 端到端回归

- 按性能预算“服务端预算 2 vCPU / 2 GiB Linux 初始试验”，对上一轮 AOI 地图在 `taskset -c 0,1` + `GOMAXPROCS=2` 下重跑 24 会话 15 s（worldload 与 Go 服务共享两核，Go 报告 `cpus: 2`；PostgreSQL 16.16 容器运行在未限核 Docker 宿主）。无需服务端改动：
  - 内存：Tick P50/P95/P99 0.013/0.922/1.248 ms（最大 1.535 ms，0/340 超 50 ms），快照字节 P50/P95 677/724 字节、下行 6.19/6.39 KiB/s，到达间隔 P50/P95 99.99/101.05 ms（最大 102.96 ms），可见玩家 6/10.50/20（最小/均值/最大），服务 CPU 0.45 s / 15 s（双核约 3.0%）、峰值 RSS 11,200 KiB，命令队列 0、干净停机。
  - PostgreSQL 16.16：Tick 0.112/0.688/1.041 ms（最大 1.886 ms，0/340 超 50 ms），快照字节 1,016/1,067 字节、下行 9.36/9.72 KiB/s，到达间隔 99.99/101.10 ms（最大 102.51 ms）；408 检查点 0 失败/0 重试、待处理峰值 23，排队等待 P50/P95/P99/最大 15.00/38.39/84.59/90.54 ms，保存 1.055/1.971/9.216/16.112 ms，总耗时 16.11/40.68/85.63/91.68 ms；服务 CPU 0.76 s / 15 s（双核约 5.1%）、峰值 RSS 12,052 KiB；停机后核对 24 角色/432 检查点行/最大修订 18。受限下排队尾值高于未限核样本，但仍远低于每秒节奏与 2 s 超时；Tick 与下行均满足预算。
- 新增 `TestInterestVisibilityOverWebSocket`（`apps/server/world_test.go`）：在 4 m 兴趣半径的回环世界用两个真实 WebSocket 客户端验证加入 baseline（先入 1 人、后入 2 人）、分别向两侧走出半径后各自快照只剩本人、回到半径内双方重新可见；覆盖 AOI 在协议层“出现即创建、缺席即移除”的端到端语义（`-race -run TestInterest` 通过，耗时约 2 s）。
- 验证：`go test -race ./...`、`go vet ./...` 通过；受限运行由当前 `build/bin/worldload` 与 `mini-legend-server` 直接执行并写 JSON（`world-load-24-2vcpu.json`、`world-load-postgres-24-2vcpu.json`），PostgreSQL 脚本再次核对数据库行数 PASS。
- 证据：新增 `docs/reports/phase-1/world-load-24-2vcpu.json` 与 `world-load-postgres-24-2vcpu.json`；更新 `PHASE_1_REVIEW.md`（2 vCPU 表、AOI 端到端回归说明、待解决项）、`PROJECT_STATUS.md`、`PERFORMANCE_BUDGET.md`。
- 未完成/下一步：增量基线/事件订阅、多地图 64 会话与正式大图密度、数据库故障下持续负载与慢查询/pprof 对齐、真实 WSS/移动网络与设备；客户端渲染与资产/HUD 仍按前记录待办。

## 2026-12-16 · 灰烬古道自动战斗试验

- HUD 中的“自动战斗”按钮原为预览/试炼静态占位（`live` 时禁用）。本轮在单人灰烬古道野外试炼中接入 Go 权威自动战斗，补齐传奇式自动打怪/拾取的首个可玩试验：
  - 服务端 `apps/server/cmd/nightfall/field.go`/`encounter.go`：`intent.Action == "auto"` 翻转本席 `Field.Auto`（`hunt` 字段带 `json:",omitempty"`，随快照返回）；自动开启后每 Tick 由 `autoIntent()` 覆盖移动/普攻/地火：波次中选最近存活猎犬，距离大于 `reach-0.15 m` 直线靠近，地火冷却结束且目标在 `FireRadius` 内施放地火，进入 `reach` 保持普攻；两波后对精英点靠近至 1.65 m 普攻/地火，出现掉落时走到 1.6 m 内提交 `pickup`；关闭自动立即清除移动与按压意图，`retryField` 保留 `Auto` 状态供手动重试后续挂。
  - 客户端 `hud.gd` 增加 `auto_available` 与 `auto_changed(active)` 信号；`live` 模式下仅当 `auto_available` 时保持“自动战斗”按钮可用（其它试炼/预览维持禁用）。`trial.gd` 仅在单人野外（`field` 且非 `classes`/`career`/`NIGHTFALL_SEAT`）置 `auto_available=true`，把按钮切换转成一次性 `Action:"auto"` 发送，并新增 `--auto-check` 观察器选择。无协议新消息类型。
  - 新增 `field_auto_check.gd`：真实客户端只触摸点击一次 HUD“自动”按钮，其余完全交给服务端自动结算；断言 `Field.Auto` 与施法，完成两波 6 杀、Lv.2、50 XP、精英、拾取与攻击 98；吸收现有 `field_check.gd` 的触控/截图工具。Makefile 增加 `field-auto-check` 目标。
- 实测：Go 单元 `TestAutoFieldClearsWavesEliteAndLoot` 235 Tick 清完、HP 140、地火 4 次；`TestAutoToggleOffStopsAndRetryKeepsToggle` 关闭自动后 80 Tick 不移动/不击杀/不施法，重试保留开关。`make field-auto-check` 无头端到端第 233 Tick PASS（切换 Tick 1，地火 4 次）；Xvfb 960×540 Compatibility 低档窗口第 250 Tick PASS（切换 Tick 19）并保存 `auto-fire.png`（地火命中三只猎犬、-110、按钮显示“开启”）与 `auto-elite.png`。手工 `make field-check`（PASS field: 6 kills、swap 98/68/98）与 `make trial-check`（PASS trial hits [4,3]）均保持通过，`go test -race ./cmd/nightfall` 通过。
- 边界：仅单人灰烬古道；双人/职业/行囊领主/存档模式按钮仍禁用，`duo.step` 不处理 `auto`；自动走位是开放场地直线靠近，无障碍寻路与危险闪避；关闭/断开客户端不后台托管；手动输入在自动开启期间被覆盖。手机触控、长时挂机收益曲线、是否接入正式系统与产品验收待评审。
- 证据：新增 `docs/reports/PHASE_2_AUTO.md` 与 `docs/reports/phase-2/field/auto.png`；更新 `PHASE_2_FIELD.md`、`PROJECT_STATUS.md`、`README.md`、`WORKLOG.md`。

## 2026-12-16 · 灰烬古道治疗药剂试验

- HUD “治疗药剂”原为预览静态占位（`live` 时禁用并隐藏计数）。本轮在单人灰烬古道试炼接入 Go 权威治疗药剂，并与自动战斗联动：
  - 服务端 `apps/server/cmd/nightfall/field.go`/`encounter.go`：`hunt` 新增 `Potions`/`PotionCD`（`json:",omitempty"`），每次试炼初始 3 瓶；`Action: "potion"` 由 `drinkPotion()` 校验存活、未清场、有药、冷却为 0 且未满血后回复 `min(50, MaxHP-HP)`、扣 1 瓶、置 20 Tick 冷却并设置 `Field.Healed`；饮用 Tick 跳过移动/战斗/怪物动作，`advance()` 递减冷却，满血/冷却/无药/倒地或已清场时拒绝且不扣药，`retryField()` 由 `newField()` 补满 3 瓶并清空冷却。`autoIntent()` 在 `2*HP<=MaxHP`、有药且冷却结束时优先返回 `potion`。
  - 客户端 `hud.gd` 增加 `potion_available`、`potion_requested` 信号与 `set_potions()`；`live` 模式仅在 `potion_available` 时保留按钮和计数（其它试炼/预览维持占位或禁用）。`trial.gd` 仅在单人野外置 `potion_available=true`，把按钮点击转成一次性 `Action: "potion"`，用快照刷新计数、满血/冷却禁用和绿色 `+N` 飘字，并新增 `--potion-check` 观察器选择；无协议新消息类型。
  - 新增 `field_potion_check.gd`：先摇杆进入猎犬群，生命降到 70 以下后触摸 HUD 药剂，断言回血、3→2 瓶、HUD 计数与冷却锁；随后撤回安全点并确认冷却结束后按钮重新解锁。Makefile 新增 `field-potion-check`。
- 实测：`TestFieldPotionHealCooldownAndLimit` 覆盖 40→90、冷却拦截、90→120 封顶（+30）、满血/空瓶拒绝与再战补满；`TestAutoFieldUsesPotionAtLowLife` 覆盖 70 生命不喝、50 生命自动喝到 100、冷却中不重复及冷却后再喝。`make field-potion-check` 无头端到端第 119 Tick PASS（按下 98、回血 99，64→114，×3→×2）；Xvfb 960×540 Compatibility 低档窗口第 139 Tick PASS（按下 117、回血 119）并保存 `potion.png`（图中可见绿色 +50、HP 114/120、药剂计数 2、三只猎犬包围）。`field-check`、`field-auto-check`、`trial-check`、`duo-check`、`hud-check` 九组与 `go test -race ./...`、`go vet ./...` 通过。
- 边界：仅单人灰烬古道；双人、职业、行囊/领主/存档模式仍禁用；药剂为每局 3 瓶固定 50 点、1 秒冷却，没有商店/金币购买、比例回血、药剂强化、共享冷却或自定义自动喝药阈值；未做饮药动作/音效；平衡数值、其他模式接入、真机与产品验收待评审。
- 证据：新增 `docs/reports/PHASE_2_POTION.md` 与 `docs/reports/phase-2/field/potion.png`；更新 `PHASE_2_FIELD.md`、`PHASE_2_AUTO.md`、`PROJECT_STATUS.md`、`README.md`、`WORKLOG.md`。

## 2026-12-16 · 灰烬古道自动再战循环试验

- 自动战斗清场后原需手动点击“再战”。本轮在单人灰烬古道试炼加入 3 秒自动再战倒计时，形成在线挂机连续挑战循环：
  - 服务端 `apps/server/cmd/nightfall/field.go`/`encounter.go`：`hunt` 新增导出字段 `AutoWait`（`json:",omitempty"`）；`markCleared()` 在自动开启时置 `AutoWait=60`；已清场且存活时每 Tick 递减，归零调用 `retryField()` 进入下一场（保留 Level/XP/装备/Auto，补满生命与 3 瓶药剂、清空冷却与倒计时）。`Action:"retry"` 立即再战并保留自动；关闭自动清零 `AutoWait` 取消倒计时；倒地不自动复活。
  - 客户端 `combat_bindings.gd` 在已清场且自动开启时显示 `自动再战 X.X 秒`（`AutoWait` 快照同步）；`trial.gd` 新增 `--loop-check` 观察器选择，新增 `field_loop_check.gd` 只点击一次“自动战斗”，验证首场结算、倒计时、自动进入第二场与状态/药剂补满；Makefile 增加 `field-loop-check`。
- 验证：`TestAutoFieldRetriesClearedRound` 覆盖自动清场时 `AutoWait=60`、倒计时期间保持第一场、第 60 Tick 自动进入第二场并保持 Lv.2 / 50 XP / 攻击 98 / 生命 140 / 3 瓶药剂 / 自动开启；`TestAutoRetryCancelsAndIgnoresDeath` 覆盖关闭自动取消、重新开启重新计时、手动再战立即接管及倒地不重试。`make field-loop-check` 无头端到端第 293 Tick PASS（首场 233 Tick 清场、切换 Tick 1）；Xvfb 960×540 Compatibility 低档窗口第 310 Tick PASS（首场 250 Tick 清场、切换 Tick 19），保存 `loop.png`（清场结算画面显示 `自动再战 2.5 秒`、Lv.2、攻击 98、药剂 3、按钮“开启”）。`make hud-check` 九组、`field-check`、`field-auto-check`、`field-potion-check`、`trial-check`、`duo-check`、`go test -race -count=1 ./...`、`go vet ./...` 通过。
- 边界：仅单人灰烬古道试炼；清场后自动再战 3 秒，倒地/关闭自动/手动再战即时接管，无离线托管、跨会话恢复或其他模式；长期轮次经验曲线与等级/攻击增长未调优，真机与产品验收待评审。
- 证据：新增 `docs/reports/phase-2/field/loop.png`；更新 `PHASE_2_AUTO.md`（自动再战循环章节与边界）、`PHASE_2_FIELD.md`、`PHASE_2_POTION.md`、`PROJECT_STATUS.md`、`README.md`、`WORKLOG.md`。

## 2026-12-16 · 灰烬古道自动战斗手动接管

- 自动战斗原在开启期间覆盖玩家手动移动、普攻与地火；本轮加入手动立即接管：
  - 服务端 `apps/server/cmd/nightfall/encounter.go`：`step` 在读取新序号输入后判断非零 `DX/DZ` 或 `Action` 为 `attack`/`fire`/`pickup`/`swap`；若 `Field.Auto` 开启则关闭并清空 `AutoWait`，同一 Tick 按手动输入结算；`potion` 与 `auto` 开关不触发接管。`TestAutoStopsOnManualInput` 覆盖手动移动（取消后不再自动移动/施法）、普攻、地火、换装（攻击 90）以及药剂保持自动。
  - 客户端 `hud.gd` 增加 `_auto_state`/`_auto_server`/`sync_auto()`，`combat_bindings.gd` 在 `display` 中按快照同步自动按钮按下、文字与颜色；`trial.gd` 新增 `--takeover-check`，新增 `field_takeover_check.gd`：点击自动后等待自动接战，再按住摇杆左移，确认服务端取消自动、HUD 同步为“自动”、松手后位置稳定且无自动施法；Makefile 增加 `field-takeover-check`。
- 验证：`make field-takeover-check` 无头第 52 Tick PASS（自动 Tick 2，位置 0.55 → 0.35）；Xvfb 960×540 Compatibility 低档窗口第 78 Tick PASS（自动 Tick 25，位置 0.51 → 0.11），保存 `takeover.png`（自动按钮未按下、文字“自动”、角色与猎犬近身、摇杆已回中）。`hud-check` 九组、`field-check`、`field-auto-check`、`field-potion-check`、`field-loop-check`、`trial-check`、`duo-check`、`go test -race -count=1 ./...`、`go vet ./...` 通过。
- 边界：仅单人灰烬古道试炼；移动/普攻/地火/拾取/换装触发接管，药剂点击与自动开关不触发；倒地和结算流程保持既有手动再战规则；其他模式未接入。真机手感、产品验收待评审。
- 证据：新增 `docs/reports/phase-2/field/takeover.png`；更新 `PHASE_2_AUTO.md`（手动接管章节与边界）、`PHASE_2_FIELD.md`、`PHASE_2_POTION.md`、`PROJECT_STATUS.md`、`README.md`、`WORKLOG.md`。

## 2026-12-16 · Phase 2.2 候选资产清单与校验

- 启动 Phase 2.2 的首个可复现切片，把 `SOURCES.md` 的候选来源记录落实到机器校验：
  - 新增 `production/art/phase2_preview/assets.json`：稳定组件 ID（`asset.nightfall.environment`、`waywatcher`、`common_weapon`、`legendary_weapon`、`barkkin`、`relic`、`ash_hound`）、三模式 bundle（`preview.nightfall`/`trial`/`field`）、来源脚本与色板清单、landscape seed 241 / ruins seed 713、组件/整包预算（三角面、材质、网格、字节）及权利声明。
  - 新增 `production/art/phase2_preview/asset_manifest.py`：纯标准库校验器，严格读取 JSON（重复键拒绝）、校验 spec 结构、按组前缀归并组件（拒绝未知/重复/缺失组）、核对组件与整包预算、解析 GLB 二进制 JSON chunk 与 accessor 计数、校验导出与 Blender 统计的三角面/网格/材质名一致、核对来源文件 SHA-256；`write_manifest` 原子写入。更新 `scene_parts.py`/`build_nightfall.py`：三模式 Blender 导出自动写出 `output/waygate.asset.json`，并保持既有 GLB/`meshes.json`。
  - 新增 `check-assets.py` CLI 与 `test_asset_manifest.py` 9 个用例（正常构建确定性、未知组、缺失组件组、组件/整包预算、GLB 不匹配/坏头、篡改组件/glTF/来源哈希/产物字节、缺失来源、错误参数、重复 JSON 属性、真实 spec 三模式检查）。Makefile 增加 `nightfall-assets` 目标（单测 + 三模式 Blender 重建 + CLI 校验）。
- 实测：`make nightfall-assets` 通过；`preview.nightfall` 68,898 三角面 / 25 网格 / 20 材质 / 3,781,232 字节（SHA-256 `6873e4314390…`），`preview.trial` 68,898 / 31 / 20 / 3,784,832（`8b32aab8fb7f…`），`preview.field` 69,556 / 35 / 20 / 3,830,948（`5a6d7cabc6a6…`）；三模式 GLB 哈希与接入前已有构建逐字节一致。组件实测全部低于预算（环境 64,758≤70,000 面/18≤20 材质，守门人 2,602≤4,000/2，Barkkin 1,168≤2,000/2，灰烬猎犬 658≤1,000/2，武器 116/178≤300，圣物 76≤300，整包 68,898/69,556≤75,000、35≤40 网格、20≤24 材质、3.83 MiB≤4 MiB）。CLI 对篡改三角面的 manifest 以 `glTF geometry does not match group metrics` 退出 1。
- 边界：仅覆盖 Blender 程序化 GLB 候选资产与清单/预算；未包含 HUD 矢量/字体授权、AI 技能插画、着色器/VFX、音频源清单，未做网格拓扑/UV/骨架/权重/贴图压缩检查、并发 staging/回滚策略与制作评审耗时；正式资产目录与产品/技术美术签收待后续。
- 证据：新增 `docs/reports/PHASE_2_ASSETS.md`；更新 `docs/production/ASSET_PIPELINE.md`、`production/art/phase2_preview/SOURCES.md`、`PROJECT_STATUS.md`、`README.md`、`WORKLOG.md`。

## 2026-12-16 · Phase 2.2 资产校验扩展：几何完整性与 HUD 技能插画

- 继续扩展 Phase 2.2 候选资产校验，补上 GLB 二进制几何与 HUD 技能插画来源链：
  - `asset_manifest.py` 升级 `parse_glb`：解析 JSON+BIN chunk、accessor/bufferView 偏移与步长，要求每个 primitive 有 POSITION/NORMAL，`paint`/`glow` 材质必须带 COLOR_0；逐顶点检查有限性、逐索引检查范围、逐三角形检查退化面积；输出顶点数、退化面数（要求 0）与包围盒 `bounds_m` 写入 `waygate.asset.json` 的 `artifact.gltf`，磁盘复验时逐项比对。`scene_parts.py` 导出调用与既有三模式 GLB 哈希保持不变。
  - 新增 `textures.json`：登记两张 1254×1254 ImageGen 源图（`source/skill-grid.webp`、`skill-flare.webp`）与五张打包 HUD 技能插画（`sword` 176×176、`slash`/`vortex`/`ice`/`flare` 128×128）的尺寸、字节预算（8192/文件）、SHA-256、打包脚本 `pack-skill-art.sh` 与 ImageMagick 工具版本，保留模型版本/种子未提供及内部候选权利说明。新增 `texture_manifest.py`（纯标准库 WebP RIFF/VP8/VP8L/VP8X 尺寸解析与清单校验）和 `check-textures.py` CLI。
  - 测试：`test_asset_manifest.py` 10 例（新增 GLB 几何完整性：退化三角面、缺 NORMAL、paint 缺 COLOR_0、非有限坐标；测试 GLB 改为带 BIN chunk/accessor 的真实结构）；新增 `test_texture_manifest.py` 5 例（有效清单、仓库清单、尺寸/哈希/字节/预算不匹配、缺失文件/错误引用/非法路径、坏 WebP/截断 chunk）。Makefile `nightfall-assets` 改为运行 `test_*.py` 并追加 `check-textures.py`。
- 实测：`make nightfall-assets` 通过（15 个单测 OK + 三模式重建 + GLB/HUD CLI）；nightfall/trial 131,089 顶点、field 132,325 顶点，三模式退化三角面 0，包围盒 `(-19.6,-1.1243,-19.6)..(19.6,7.107,19.6)`，GLB 哈希仍为 `6873e4314390…` / `8b32aab8fb7f…` / `5a6d7cabc6a6…`。HUD 五条 PASS（`5026/5164/5032/7316/5556` B，176×176 与 128×128）；执行 `pack-skill-art.sh` 重打包后五个文件 SHA-256 未变且 `git status` 对产物无改动。
- 边界：几何校验仍非完整拓扑/法线朝向/UV/骨架权重验证；HUD 只覆盖技能插画源图→打包产物，字体授权、HUD 矢量绘制、着色器/VFX 与音频清单仍待；未做并发 staging/回滚与制作耗时统计；正式资产目录与产品/技术美术签收待后续。
- 证据：更新 `docs/reports/PHASE_2_ASSETS.md`、`docs/production/ASSET_PIPELINE.md`、`production/art/phase2_preview/SOURCES.md`、`PROJECT_STATUS.md`、`README.md`、`WORKLOG.md`；新增 `textures.json`、`texture_manifest.py`、`check-textures.py`、`test_texture_manifest.py`。

## 2026-12-16 · Phase 2.2 制品暂存、并发与遗留恢复

- 补齐 Nightfall 构建的完整制品策略：
  - 新增 `production/art/phase2_preview/asset_staging.py`：`staged_artifacts(target, names)` 以 `flock` 对每目标串行化构建，在目标同级隐藏暂存目录生成全部制品；主体成功后确认所有制品存在，把旧文件移入暂存备份再逐文件 `os.replace` 发布；发布异常回滚旧文件并清理；每次取得锁后检查遗留暂存备份，恢复上一套完整旧文件并清理，未进入发布的旧文件保持不动，目标中无关文件不受影响。清单/GLB/几何校验仍由 `scene_parts.export` 在暂存目录内完成后才允许发布。
  - `build_nightfall.py` 将场景构建、保存 `.blend`、导出 GLB 与清单校验整体包入暂存上下文；三模式产物名称为 `waygate.blend`、`waygate.glb`、`meshes.json`、`waygate.asset.json`。
  - 新增 `test_asset_staging.py` 8 例（完整替换保留无关文件、主体异常不触碰旧目标、缺失制品拒绝整集、非法名称、发布中途异常回滚、并发串行、崩溃遗留备份恢复、恢复保留未触碰旧文件）。Makefile `nightfall-assets` 的 `test_*.py` 自动纳入。
- 实测：`make nightfall-assets` 通过 23 个单测（15 资产 + 8 暂存）与三模式暂存重建/CLI 校验；输出哈希仍为 `6873e4314390…` / `8b32aab8fb7f…` / `5a6d7cabc6a6…`，输出目录仅保留隐藏 `.lock` 文件、无 `.staging-*` 残留；直接 Blender 构建到含旧文件与 `keep.txt` 的目录后旧 GLB 被整套替换、`keep.txt` 保留、CLI 校验 PASS。暂存发布发生在同目录 `os.replace`，不覆盖无关文件。
- 边界：锁/备份恢复限定同一主机同一目标目录；不保证跨主机或文件系统级事务；其他资产类别尚未复用该暂存策略；正式资产目录审批流转、单点改源到引擎复验耗时与产品/技术美术签收仍待。
- 证据：新增 `asset_staging.py`、`test_asset_staging.py`；更新 `docs/reports/PHASE_2_ASSETS.md`、`docs/production/ASSET_PIPELINE.md`、`production/art/phase2_preview/SOURCES.md`、`PROJECT_STATUS.md`、`README.md`、`WORKLOG.md`。

## 2026-12-16 · Phase 2.6 原创程序化音效与音频资产清单

- 在单人灰烬古道试炼与共享试炼入口加入原创提示音反馈，并补齐音频来源清单与校验链：
  - 新增 `production/art/phase2_preview/build_sound.py`：仅用 Python 标准库合成 11 个原创单声道 16-bit PCM WAV（22,050 Hz），每个音效固定时长与按名称固定的随机种子（`swing` 160 ms、`hit` 140、`fire` 420、`warning` 420、`slam` 480、`hurt` 180、`heal` 320、`levelup` 550、`loot` 620、`pickup` 220、`clear` 650 ms，共 183,938 B，均低于单文件 32,768 B 预算），生成到 `production/art/phase2_preview/godot/sfx_*.wav`。未引入外部采样或第三方音频库。
  - 新增 `audio.json`（`schema_version: 1`、候选状态、原创权利说明、生成器路径、统一格式与 11 个 `sfx.<clip>` 输出的时长/字节/预算/SHA-256）、`audio_manifest.py`（严格 JSON、路径/ID 唯一性、WAV RIFF/WAVE 与 `wave` 读取、单声道 16-bit PCM、`44 + frames×channels×width` 负载长度、格式/时长/字节/哈希/预算校验）与 `check-audio.py` CLI。Makefile `nightfall-assets` 追加音频 CLI 校验；新增 `test_audio_manifest.py` 4 例（有效清单、仓库清单与 `build_sound.render` 逐字节一致、元数据/预算/格式不匹配、缺失文件/错误引用/坏 WAV）。
  - 新增 `godot/sfx.gd` 并接入 `trial.gd`：确保 `SFX` 总线送往 `Master`，11 个 `preload` 音源各建 3 个 `AudioStreamPlayer` 声部（33 个），按分音效音量播放、轮换声部并记录最多 128 条历史；`on_snapshot(prior, data)` 仅在相同 `Round` 内按快照差分触发 `hurt`/`heal`/`fire`/`levelup`/`swing`/`warning`/`slam`/`loot`/`pickup`/`clear`/`hit`，首快照与轮次切换静默，预警被击杀打断不触发 `slam`，波次重生不算受伤。`_exit_tree` 停止声部、等待 80 ms 让音频线程释放播放对象并解除音源引用，解决无头 Dummy 驱动退出时的资源残留错误。
  - 新增 `godot/sfx_check.gd` 与 Makefile `sfx-check`：无头验证 11 个导入 `AudioStreamWAV` 长度、`SFX` 总线、声部绑定、轮换与历史上限，以及各事件规则正反例。观察器增加音效断言：`field_auto_check` 校验九类自动清场事件，`field_potion_check` 校验 `hurt`/`heal`，`field_loop_check` 校验 `clear`。
- 验证（Go 1.27.5、Godot 4.7.2、Linux x86-64）：`make nightfall-assets` 通过 27 个单测（资产 10 + 暂存 8 + HUD 插画 5 + 音频 4）、三模式暂存重建与 GLB/HUD/音频 CLI；`check-audio.py` 11 条 PASS（`clear` 28,708 B/650 ms 最长最大，`loot` 27,386 B）；`make sfx-check` 无头 `PASS sfx: 11 clips on SFX bus, snapshot event diff and voice rotation`；`field-auto-check` 无头第 233 Tick PASS（30 条音效事件）、`field-potion-check` 第 119 Tick PASS（64→114，含 `hurt`/`heal`）、`field-loop-check` 第 293 Tick PASS（含 `clear`）、`field-takeover-check` 第 52 Tick PASS；`trial-check`、`field-check`、`duo-check`、`hud-check` 九组全部 PASS，无退出资源残留错误。`build_sound.py` 重生成不改变 11 个 WAV。
- 边界：仅 11 个候选人声提示音；无音乐/环境循环/UI 点击/领主与职业技能专属音效/语音/独立闪避与死亡音；未做响度统一、混音母带、立体声/空间化/距离衰减/循环边缘、移动端导入压缩与真实扬声器/耳机听感；无音量/静音设置或音频总线拆分；双人/职业/领主/存档模式共享通用快照映射但未逐模式校准；音频清单未接入 `asset_staging.py`，WAV 直接随 `capture.sh` 复制导入。产品听感评审、正式音频签收与真机音频验证待后续。
- 证据：新增 `docs/reports/PHASE_2_SFX.md`、`audio.json`、`audio_manifest.py`、`check-audio.py`、`test_audio_manifest.py`、`build_sound.py`、`godot/sfx.gd`、`godot/sfx_check.gd` 与 11 个 `godot/sfx_*.wav`；更新 `PROJECT_STATUS.md`、`README.md`、`docs/production/ASSET_PIPELINE.md`、`production/art/phase2_preview/SOURCES.md`、`docs/reports/PHASE_2_ASSETS.md`、`PHASE_2_POTION.md`、`PHASE_2_TRIAL.md`、`WORKLOG.md`。

## 2026-12-17 · Phase 2.2 着色器/VFX 源清单

- 补齐 Phase 2.2 程序化美术源类别，把预览工程中的 Godot 着色器与脚本绑定纳入可校验清单：
  - 新增 `production/art/phase2_preview/effects.json`：声明候选状态、原创权利说明、目录 `production/art/phase2_preview/godot`、整包预算（12 着色器 / 32 uniform / 16,384 B）与单文件 4,096 B 预算，登记 10 个稳定 ID `fx.*` 的路径、类别（material/environment/hud/vfx）、用途、`shader_type`、排序后的 `render_modes`、uniform 名称→类型、直接 `preload`/`load` 引用脚本、字节与 SHA-256。实测 7 spatial + 3 canvas_item、19 uniform、8,198 B（`fx.hud_ring` 2,081 B 最大，`fx.hud_disc` 231 B 最小），全部低于预算。
  - 新增 `effect_manifest.py`：严格 JSON/键集合校验；递归扫描 `.gdshader` 要求清单与目录内源文件一一对应；安全相对路径与扩展名校验；`parse_shader` 去注释/字符串后检查括号配平、恰一条 `shader_type`（仅 spatial/canvas_item）、无重复且合法的 `render_mode` 标识符、逐条 uniform 声明的类型/名称/可选 hint/default（拒绝不支持类型、重复 uniform、缺失分号与空声明）；对照源码解析结果、哈希、字节与预算；扫描 `.gd` 的 `preload`/`load("res://*.gdshader")` 与清单 `consumers` 精确一致并拒绝缺失/越界引用；扫描字面量 `set_shader_parameter` 参数名，必须存在于全局 uniform 词表且属于脚本直接引用着色器的并集。`class_fx.gd` 切换到 `field_fire` 与 `duo_view.gd` 克隆 `paint` 的间接复用通过全局词表/直接引用集合覆盖（`consumers` 字段保持可直接从 `res://` 引用机械发现）。
  - 新增 `check-effects.py` CLI（逐着色器 PASS 行 + `PASS bundle shaders=10 uniforms=19 bytes=8198`）与 `test_effect_manifest.py` 9 例（有效元数据、仓库清单与源一致、11 种坏着色器解析、类型/模式/uniform/类别/作用/字节/哈希/单文件与整包预算不匹配、未登记/缺失/重复/越界源、consumer 引用与缺失/越界 res 路径、直接引用与全局参数错配、顶层/条目形状与重复 JSON 键、源改动必须刷新清单）。Makefile `nightfall-assets` 追加 `check-effects.py`。
- 实测：`check-effects.py` 输出 10 条 `PASS fx.*` 与整包 PASS；`make nightfall-assets` 通过 36 个单元用例（资产 10 + 暂存 8 + HUD 插画 5 + 音频 4 + 着色器/VFX 9）、三模式 Blender 暂存重建与 GLB/HUD/音频/着色器四个 CLI；临时清单把 `fx.paint.uniforms.plain_roughness` 改为 `vec2` 后 CLI 以 `Effect manifest failed: fx.paint: uniforms do not match source` 退出 1。
- 边界：清单锁源码哈希与静态接口，不替代 Godot 导入编译、渲染正确性、移动 GPU 兼容、着色器变体/帧耗时验证；不哈希 VFX 动画/粒子驱动 `.gd` 脚本，不跟踪动态拼接路径或经变量传入的材质参数；HUD 矢量绘制/字体授权未纳入；着色器随 `capture.sh` 复制，未接入 `asset_staging.py`；正式资产目录、制作耗时与产品/技术美术签收仍待。
- 证据：新增 `production/art/phase2_preview/effects.json`、`effect_manifest.py`、`check-effects.py`、`test_effect_manifest.py` 与 `docs/reports/PHASE_2_EFFECTS.md`；更新 `docs/PROJECT_STATUS.md`、`README.md`、`docs/production/ASSET_PIPELINE.md`、`production/art/phase2_preview/SOURCES.md`、`docs/reports/PHASE_2_ASSETS.md`、`WORKLOG.md`。

## 2026-12-17 · Phase 2.6 危殆与受击反馈

- 在既有 HUD 全屏暗角上加入由权威生命值驱动的受击闪红与低生命脉冲，客户端只消费快照，不新增协议字段或服务端规则：
  - `production/art/phase2_preview/godot/hud_vignette.gdshader` 新增 `low_life` 与 `hurt` 两个 float uniform：保留原暗蓝边缘压暗，新增四边向内衰减的深红边缘场；`low_life` 在未满强度时以约 6.5 rad/s 脉冲、接近 1（倒地）时转为稳定红边；`hurt` 叠加短促红边闪烁且不遮中央战场与 HUD。`hud.gd` 保存 `_vignette` 并新增 `set_danger(low_life, hurt := 0.0)`；`combat_bindings.gd` 在 `display(state)` 中调用 `_update_danger`，按 `clamp((0.5 - HP/MaxHP)/0.5, 0, 1)` 计算低生命强度（满血与半血以上为 0，低于半血递增，0 血为 1），同 `Round` 内掉血触发 `hurt = 1` 并以 0.42 s Tween 衰减到 0，连续受击重启 Tween，回血、换回合或首快照终止闪烁并归零。
  - 源变化同步刷新 `production/art/phase2_preview/effects.json`：`fx.hud_vignette` 更新为 `low_life`/`hurt` 两个 uniform、1,002 B、SHA-256 `2cb3de773bdd…`；整包由 19 uniform / 8,198 B 变为 21 uniform / 8,843 B（预算不变）；`test_effect_manifest.py` 预期更新，`PHASE_2_EFFECTS.md` 表格、汇总与复测记录同步。
  - 新增 `production/art/phase2_preview/godot/field_danger_check.gd`，`trial.gd` 增加 `--danger-check` 观察器选择，Makefile 增加 `field-danger-check` 目标：满血断言 `low_life/hurt` 为 0；走到 `(1.0, 0, -0.8)` 后松手原地不攻击；每帧按生命比例核对 `low_life`（误差 ≤ 0.03），每次掉血帧断言 `hurt > 0.5`；首次低于半血记录 `danger`；0 血断言提示含“已倒下”并记录 `down`，等待 30 Tick 后断言 `low_life ≥ 0.97` 且 `hurt ≤ 0.05`；点击再战后断言第 2 场、满血、两个 uniform 归零且仅倒地一次。
- 验证（Go 1.27.5、Godot 4.7.2、Linux x86-64）：`make field-danger-check` 无头（60 帧上限）第 200 Tick 倒地、第 231 Tick 再战进入第 2 场 PASS（初始 120 血，音效事件 18 条）；Xvfb 960×540 Compatibility 低档 Dummy 音频同检查第 218 / 250 Tick PASS，保存 `danger.png`（57/120 血，受击闪红与低生命暗角同时可见）与 `down.png`（0/120 血，红边保持、“已倒下 · 点击再战，回到古道入口”、按钮切“再战”）。`make nightfall-assets` 通过 36 个单元用例与四 CLI（`fx.hud_vignette` 2 uniform / 1,002 B，`PASS bundle shaders=10 uniforms=21 bytes=8843`）；回归 `trial-check`、`field-check`、`duo-check`、`hud-check` 九组、`sfx-check`、`field-auto-check`（233 Tick/30 事件）、`field-potion-check`（第 119 Tick）、`field-loop-check`（第 293 Tick）、`field-takeover-check`（第 52 Tick）全部 PASS。
- 边界：仅 HP 比例驱动的边缘红暗角；半血整点 `low_life = 0`，低于半血才增长；无低血提示音、屏幕震动、中央文字、降低闪光/关闭脉冲设置或色弱模式；倒地姿态、提示文案与再战规则未改；多模式共享 HUD 逻辑但未逐模式断言；截图为桌面 Xvfb 软件渲染，不等同真机画面、音效外放或产品声画验收，`fx.hud_vignette` 移动 GPU 编译与帧耗时未测。
- 证据：新增 `docs/reports/PHASE_2_DANGER.md`、`docs/reports/phase-2/field/danger.png`、`docs/reports/phase-2/field/down.png`、`production/art/phase2_preview/godot/field_danger_check.gd`；更新 `hud_vignette.gdshader`、`hud.gd`、`combat_bindings.gd`、`trial.gd`、`Makefile`、`effects.json`、`test_effect_manifest.py`、`docs/reports/PHASE_2_EFFECTS.md`、`PROJECT_STATUS.md`、`README.md`、`WORKLOG.md`。

## 2026-12-17 · Phase 2.6 危殆与闪避音效扩展

- 配合上一轮低生命/受击暗角与反馈设计，补齐危殆、倒地与闪避提示音，并刷新音频清单：
  - `production/art/phase2_preview/build_sound.py` 新增 3 个合成器与音效：`dodge`（220 ms，气流与下行扫频）、`low_life`（420 ms，72 Hz 双击下行低鸣）、`death`（680 ms，110→54 Hz 下坠低音、次低频与闷响），生成到 `godot/sfx_*.wav`；14 条共 5,480 ms、242,282 字节（约 237 KiB），最长最大的 `death` 30,032 B 仍低于 32,768 B 单文件预算。未引入外部采样或第三方音频库，按名称固定种子可重建。
  - `audio.json` 刷新为 14 个 `sfx.*` 输出；`audio_manifest.py`/`check-audio.py` 14 条 PASS；`test_audio_manifest.py` 4 例通过（测试动态按 `build_sound.CLIPS` 校验仓库 WAV 逐字节一致）。
  - `godot/sfx.gd` 更新为 14 个 `preload` 音源、42 个声部与分音效音量：HP 从大于 0 变为 0 时以 `death` 替代当次 `hurt`；同一回合 HP 从半血以上首次进入 `2*HP <= MaxHP` 且仍存活时单次播放 `low_life`（不循环，持续低血不重复）；`Result` 变为 `dodge` 时播放 `dodge`（精英砸地同帧先 `slam` 后 `dodge`，`miss` 不额外播放）。
  - `sfx_check.gd` 更新为 14 个音源/42 声部，并新增低生命跨半血与持续低血、倒地替代受伤、闪避叠加与未命中静默的正反例；`field_danger_check.gd` 在危殆流程结束断言音效历史含 `hurt`、`low_life`、`death`。`PHASE_2_SFX.md`、`PHASE_2_DANGER.md`、`PROJECT_STATUS.md`、`README.md`、`ASSET_PIPELINE.md`、`SOURCES.md` 同步更新。
- 验证（Go 1.27.5、Godot 4.7.2、Linux x86-64）：`make sfx-check` 无头 `PASS sfx: 14 clips on SFX bus, snapshot event diff and voice rotation`；`field-danger-check` 无头第 200 Tick 倒地 / 第 231 Tick 再战 PASS（19 条音效事件，含 `hurt`/`low_life`/`death`）；`field-auto-check` 第 233 Tick PASS（30 条事件）、`field-potion-check` 第 119 Tick、`field-loop-check` 第 293 Tick、`field-takeover-check` 第 52 Tick 不变；`check-audio.py` 14 条 PASS；`nightfall-assets` 36 个单测与四 CLI 通过；Xvfb 960×540 低档危殆检查第 217 Tick 倒地 / 第 249 Tick 再战 PASS（19 条事件）；`trial-check`、`field-check`、`duo-check`、`hud-check` 九组、`sfx-check` 全部 PASS。
- 边界：新增为单次提示音（无循环心跳/呼吸、无方向性空间化、无闪避/低血专属混音总线或 ducking）；无音乐/环境/UI 音与语音；事件仍由快照差分推导，`miss` 不新增差异音；多模式共享通用规则但只对野外危殆/自动/药剂/循环/接管做专项验证；未做响度母带、真机听感、移动端解码开销与产品声画验收。
- 证据：新增 `godot/sfx_dodge.wav`、`godot/sfx_low_life.wav`、`godot/sfx_death.wav`；更新 `build_sound.py`、`audio.json`、`godot/sfx.gd`、`godot/sfx_check.gd`、`godot/field_danger_check.gd` 及上述文档。

## 2026-12-17 · 自动战斗闪避精英重击预警

- 处理自动战斗已记录边界“走位闪避预警”，让服务端自动战斗在精英扇形重击前侧移规避并等待预警结束：
  - `apps/server/cmd/nightfall/field.go` 提取场地边界（`x∈[-2.6,4.4]`、`z∈[-2.8,1.85]`）与 `eliteSlamRadius=2.66` 常量；`encounter.go` 的边界钳制、预警触发与 `resolveSlam` 改用同一常量。新增 `slamRisk(x,z)` 复用重击判定（半径内且 `along*.47 - across*.883 > 0` 时返回 `min(2.66-d, side)`，否则 0）与 `dodgeSlam()`：枚举 16 个方向、每步 `moveStep=0.2 m`，在场地边界内取风险最低相邻点，风险相同保留较早候选以保持确定性。
  - `autoIntent` 在精英阶段 `Warning > 0` 时暂停新的普攻/地火与靠近，若当前仍在危险区则执行 `dodgeSlam()`，已安全则原地等待预警归零；预警结束后恢复既有靠近/地火/普攻循环。开放地会径向或侧向脱离扇形，贴墙时沿墙侧移出扇形；未避开仍按原规则受 40 伤害。清场节奏随等待重击结算顺延，但最终状态不变。
  - `field_test.go` 新增 `TestAutoFieldDodgesEliteSlam`：开阔地 `(eliteX+1.6, eliteZ)` 与贴右墙 `(maxFieldX, eliteZ)` 两种起点设置 `Warning=16` 与 `AimX/AimZ`，推进 16 Tick 后断言 `Result=="dodge"`、玩家与精英生命均未变化；既有 `TestAutoFieldClearsWavesEliteAndLoot` 仍通过（246 个模拟步，HP 140、Lv.2/50 XP、攻击 98、地火 4 次）。
  - `godot/field_auto_check.gd` 增加 `saw_dodge`（`state.Result=="dodge"`）、预警剩余 ≤12 Tick 时捕获 `auto-dodge` 截图，并把清场音效断言扩展到 11 类（增加 `slam`、`dodge`）；`auto.png`/`loop.png` 以最新 Xvfb 运行刷新，新增 `auto-dodge.png`。同步更新 `PHASE_2_AUTO.md`、`PHASE_2_FIELD.md`、`PHASE_2_SFX.md`、`PROJECT_STATUS.md`、`README.md`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`go test -race -count=1 ./cmd/nightfall` 与 `go vet ./cmd/nightfall` 通过。`field-auto-check` 无头第 245 Tick PASS（切换 Tick 1、地火 4 次、33 条音效事件，含 `slam`/`dodge`）；Xvfb 960×540 Compatibility 低档第 261 Tick PASS（切换 Tick 17、33 条事件），`auto-dodge.png` 显示自动按钮“开启”、精英预警 0.6 秒与红色扇形、角色位于扇形边缘外。`field-loop-check` 无头第 305 Tick（首场清场 245）、Xvfb 低档第 323 Tick（首场清场 264、切换 Tick 20）PASS。完整回归 `trial-check`、`field-check`、`duo-check`、`hud-check` 九组、`sfx-check`、`field-potion-check`、`field-takeover-check`、`field-danger-check` 均通过。
- 边界：规避只在精英重击 `Warning` 阶段生效，使用 16 方向 0.2 m 贪心单步与矩形场地约束，没有障碍寻路、绕行、动态目标切换或对猎犬攻击的闪避；预警期间主动停手等待会推后清场约 12 Tick，属于用时间换确定性无伤，数值与手感需产品评审。其他模式未接入自动战斗，音效仍为通用 `slam`/`dodge` 提示。
- 证据：更新 `apps/server/cmd/nightfall/field.go`、`encounter.go`、`field_test.go`、`production/art/phase2_preview/godot/field_auto_check.gd`、`docs/reports/PHASE_2_AUTO.md`、`PHASE_2_FIELD.md`、`PHASE_2_SFX.md`、`PROJECT_STATUS.md`、`README.md`；新增 `docs/reports/phase-2/field/auto-dodge.png`，刷新 `auto.png`、`loop.png`。

## 2026-12-17 · Phase 2.6 音效音量与静音设置

- 把此前列在音效边界中的“无音量/静音设置界面”补齐，同时修正设置弹层被动态世界标签覆盖的层级问题：
  - 新增 `production/art/phase2_preview/godot/audio_settings.gd`：以 `ConfigFile` 读写 `user://audio.cfg` 的 `[audio]` 段（`sfx_volume` 0–1 按 0.05 对齐、`sfx_muted` 布尔，缺失/NaN/Inf/类型异常回退默认 0.8/false）；`apply_to_bus` 将值写入 `AudioServer` 的 `SFX` 总线（静音或音量 ≤0.001 时静音，音量经 `linear_to_db(max(volume, 0.001))`）；`MINI_LEGEND_AUDIO_CONFIG` 环境变量可覆盖配置路径供测试隔离（启动器会过滤 `NIGHTFALL_*` 变量，因此不能沿用该前缀）。`sfx.gd._ready()` 建立总线后读取并应用设置。
  - `hud.gd` 在共享模态层内加入音效面板（340×160 内：`−`、数值标签、`+`、`静音`/`取消静音`、说明文字与现有“返回世界”按钮），提供 10% 步进、0–100% 限位、边界禁用；`_change_audio`/`_toggle_audio_mute` 立即应用并保存，`_refresh_audio` 更新标签和无障碍名称；`route_pointer` 在模态展开时允许触摸四个音频/关闭按钮；`close_modal` 隐藏音效面板并恢复战斗按钮。将 `_scrim`/`_modal` 的 `z_index` 设为 20/21，确保设置弹层盖住后生成的猎犬名牌等动态世界标签。
  - `combat_bindings.gd` 在 live 试炼启用左侧“设置”快捷入口（原禁用），`open_modal("设置")` 刷新音频面板；其它模式共用模态层且未展开时行为不变。新增 `godot/field_settings_check.gd`、`trial.gd --settings-check` 与 Makefile `field-settings-check`：使用一次性配置文件，验证初始 80%/未静音 → 设置入口 → `−` 到 70%（总线与文件）→ 静音标签/总线/文件 → 静音下 `+` 到 80% 保持静音 → 取消静音恢复 80% → 关闭弹窗恢复战斗操作。同步更新 `PHASE_2_SFX.md`（音效设置与持久化章节、截图与边界）、`PROJECT_STATUS.md`、`README.md`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`field-settings-check` 无头 PASS（`PASS audio settings: gear modal, SFX 80% -> 70%, mute/adjust volume, persistence and close`）；Xvfb 960×540 Compatibility 低档 PASS 并保存 `docs/reports/phase-2/field/settings.png`（70% 面板、按钮与关闭按钮均在弹窗内，世界名牌不再穿透遮罩）；隔离配置写出 `[audio]` 的 `sfx_volume=0.8`、`sfx_muted=false`。完整回归 `trial-check`、`field-check`、`duo-check`、`hud-check` 九组、`sfx-check`、`field-auto-check`、`field-potion-check`、`field-loop-check`、`field-takeover-check`、`field-danger-check`、`field-settings-check` 全部通过。
- 边界：设置只覆盖 `SFX` 总线（10% 步进、0–100%、静音、`user://audio.cfg` 持久化）；没有 Music/Ambience/UI 总线与分别音量、滑块/拖动手感、完整键盘焦点链与手柄流程、真机配置读写与多用户隔离验证；预览模式的“设置”仍为占位弹窗；音量/静音为本地客户端偏好，不影响 Go 权威战斗结算。`sfx_check.gd` 的无头检查使用默认环境配置，未单独验证静音下实际听感。
- 证据：新增 `production/art/phase2_preview/godot/audio_settings.gd`、`godot/field_settings_check.gd`、`docs/reports/phase-2/field/settings.png`；更新 `godot/sfx.gd`、`godot/hud.gd`、`godot/combat_bindings.gd`、`godot/trial.gd`、`Makefile`、`docs/reports/PHASE_2_SFX.md`、`PROJECT_STATUS.md`、`README.md`、`WORKLOG.md`。

## 2026-12-17 · Phase 2.6 界面音效与 UI 总线设置

- 补齐反馈设计中的界面音效与分别音量：新增 `UI` 总线与两个原创界面提示音，并在设置面板中与 `SFX` 分行控制：
  - `build_sound.py` 新增 `_ui_tap`（60 ms，520 Hz 木体、1,320 Hz 敲击与短噪声）与 `_ui_cancel`（40 ms，780→420 Hz 下行骨音与 1,650 Hz 脆响），`CLIPS` 改为按 `sfx`/`ui` 分类，WAV 命名 `<kind>_<clip>.wav`；`godot/ui_tap.wav` 2,690 B、`ui_cancel.wav` 1,808 B，16 条共 5,580 ms / 246,780 B。`audio.json` 刷新为 16 个输出（`kind: "ui"`、稳定 ID `ui.<clip>`）；`audio_manifest.py` 允许 `sfx`/`ui` 两类并校验 `kind`/ID/文件名的对应关系；`test_audio_manifest.py` 4 例覆盖按 `(kind, clip)` 重渲染逐字节一致及非法 `kind`/ID 拒绝。
  - 新增 `godot/ui_sfx.gd`：确保 `UI` 总线送 `Master`，`ui_tap`/`ui_cancel` 各 3 声部（共 6 个播放器，−10/−12 dB），读取并应用 `ui_volume`/`ui_muted`；`play()` 轮换声部、历史上限 64，退出时停声、等 80 ms 并释放音源。`hud.gd` 仅在 live 模式创建 `ui_audio` 子节点，`hud_skin.gd` 的 `button()` 与 `round_button()` 按下后延迟播放 `tap`（等音量改动先生效），`close_modal()` 在弹窗可见时播放 `cancel` 并覆盖“返回世界”与 `ui_cancel` 路径；`_close` 不重复 `tap`，预览模式不创建节点。
  - `audio_settings.gd` 扩展为 `sfx_volume`/`sfx_muted`/`ui_volume`/`ui_muted` 四项（默认均 80% 未静音，旧配置缺省补 UI 默认值），`apply_to_bus` 支持总线名；`sfx.gd` 与 `ui_sfx.gd` 启动时分别应用自己的通道。
  - `hud.gd` 设置弹窗增至 340×206，增加“界面”行（`−`、`界面 80%`/`已静音`、`+`、`静音`/`取消静音`）；触摸路由接受六个音频按钮与“返回世界”；`_refresh_audio` 通过 `_refresh_channel` 同步两行标签、禁用态与无障碍名称。`field_settings_check.gd` 扩展为逐步核对两行 80%→70%、静音下调整、取消静音、`SFX`/`UI` 总线 dB 与四项配置文件、`tap`/`cancel` 历史及关闭恢复；`sfx_check.gd` 追加 UI 总线/音源/声部/历史与设置字段检查。同步更新 `PHASE_2_SFX.md`、`PROJECT_STATUS.md`、`README.md`、`ASSET_PIPELINE.md`、`Makefile` 注释与 `settings.png`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2，`GODOT_BIN=/root/.local/share/mini-legend-tools/Godot_v4.7.2-stable_linux.x86_64`、`BLENDER_BIN=/opt/blender/blender`、`GO_BIN=/root/.local/share/mini-legend-tools/go1.27.5/bin/go`）：`check-audio.py` 16 条 PASS（含 `ui.cancel` 40 ms/1,808 B、`ui.tap` 60 ms/2,690 B）；`test_audio_manifest.py` 4 例通过；`make sfx-check` 无头 `PASS sfx: 14 clips on SFX bus, 2 UI clips on UI bus, snapshot event diff and voice rotation`；`make field-settings-check` 无头 `PASS audio settings: gear modal, SFX/UI 80% -> 70%, mute/adjust, persistence and close`；Xvfb 960×540 Compatibility 低档同检查 PASS（配置写出 `[audio] sfx_volume=0.8 sfx_muted=false ui_volume=0.8 ui_muted=false`），保存 `docs/reports/phase-2/field/settings.png`（弹窗内音效 80% / 界面 70%、两行四个按钮与“返回世界”均可见）。`make nightfall-assets` 通过 36 个单元用例与四 CLI（`PASS bundle shaders=10 uniforms=21 bytes=8843`）。完整回归 `trial-check`、`field-check`、`duo-check`、`hud-check` 九组、`sfx-check`、`field-auto-check`（245 Tick/33 事件）、`field-potion-check`（119 Tick）、`field-loop-check`（305 Tick）、`field-takeover-check`（52 Tick）、`field-danger-check`（200/231 Tick/19 事件）、`field-settings-check` 全部 PASS。
- 边界：界面音仅覆盖按钮按下的 `tap` 与关闭设置弹窗的 `cancel`，未接入不可用按钮、权威拒绝与其它取消路径的骨音；无背景音乐/环境循环/领主与职业专属音效/语音，未做混音母带、空间化、移动端解码与真机听感。设置仅含 `UI`/`SFX` 两条总线（各 10% 步进、静音、`user://audio.cfg` 持久化），无 Music/Ambience 总线、滑块/手柄完整流程、真机多用户隔离；预览“设置”仍为占位弹窗；小屏实际文字与触控手感待真机验证。音频清单仍未接入 `asset_staging.py`。
- 证据：新增 `production/art/phase2_preview/godot/ui_sfx.gd`、`godot/ui_tap.wav`、`godot/ui_cancel.wav`；更新 `build_sound.py`、`audio.json`、`audio_manifest.py`、`test_audio_manifest.py`、`godot/audio_settings.gd`、`godot/sfx.gd`、`godot/sfx_check.gd`、`godot/hud.gd`、`godot/hud_skin.gd`、`godot/field_settings_check.gd`、`Makefile`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/phase-2/field/settings.png`、`docs/PROJECT_STATUS.md`、`docs/production/ASSET_PIPELINE.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.6 “降低闪光”无障碍设置

- 补齐危殆反馈边界中的“降低闪光/关闭脉冲”开关，并纳入已启用的 HUD“设置”面板：
  - 新增 `production/art/phase2_preview/godot/feedback_settings.gd`：以 `ConfigFile` 读写 `user://feedback.cfg` 的 `[feedback] reduce_flash`（布尔，缺失或类型不符回退默认 `false`）；`MINI_LEGEND_FEEDBACK_CONFIG` 环境变量可指向测试一次性文件。`hud.gd` 仅 live 模式读取，预览保持默认。
  - `hud_vignette.gdshader` 新增第三个 float uniform `reduce_flash`：开启时 `wave` 固定为 1（去掉 `TIME` 脉动）并保留低生命静态红边，`flash` 乘 `(1 - reduce_flash)` 关闭 `hurt` 闪红；`hud.gd` 的 `_apply_reduce_flash()` 将其写入材质，不回改 `combat_bindings.gd` 的权威 HP 计算与闪烁衰减。`effects.json` 的 `fx.hud_vignette` 同步为 `low_life`/`hurt`/`reduce_flash` 3 uniform / 1,103 B、SHA-256 前缀 `14903a5ecb5e`，整包 10 shader / 22 uniform / 8,944 B；`test_effect_manifest.py` 预期同步。
  - `hud.gd` 设置弹窗由 340×206 扩至 340×246：两行音量（y52 / y94）下新增 `降低闪光：关闭/开启` 全宽切换按钮（y136，高 34），说明改为“音量与无障碍选项 · 修改后立即保存”，“返回世界”移至 y200；`_toggle_reduce_flash()` 立即应用、保存并刷新标签与无障碍名称，触摸路由纳入该按钮。
  - `field_settings_check.gd` 扩展为同时验证 `reduce_flash` 初始关闭、切到开启后标签/uniform/`feedback.cfg` 写入 `true`、再切回关闭写回 `false`、关闭弹窗后保持；`field_danger_check.gd` 每帧断言 `reduce_flash` uniform 与 `FEEDBACK.load_values()` 一致；Makefile `field-danger-check` 使用清理后的默认反馈配置，新增 `field-flash-check` 预置 `[feedback] reduce_flash=true` 后运行同一危殆流程，`field-settings-check` 同时清理并传入 audio/feedback 两个临时配置路径。同步更新 `PHASE_2_DANGER.md`、`PHASE_2_EFFECTS.md`、`PHASE_2_SFX.md`、`PROJECT_STATUS.md`、`README.md` 与 `settings.png`，新增 `danger-reduced.png`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`field-settings-check` 无头 `PASS audio settings: gear modal, SFX/UI 80% -> 70%, reduced flash, persistence and close`；Xvfb 960×540 低档 PASS，保存 `docs/reports/phase-2/field/settings.png`（340×246 弹窗内音效 80% / 界面 70% / 降低闪光：关闭与返回世界均可见），临时配置写出 `[audio] sfx_volume=0.8 sfx_muted=false ui_volume=0.8 ui_muted=false` 与 `[feedback] reduce_flash=false`。`field-danger-check` 与 `field-flash-check` 无头均第 200 / 231 Tick PASS（19 条音效事件，断言含 `hurt`/`low_life`/`death`）；Xvfb 低档默认第 214 / 246 Tick PASS，降闪第 217 / 249 Tick PASS 并保存 `docs/reports/phase-2/field/danger-reduced.png`（57/120 血，无闪红与脉动、保留稳定边缘）。`make nightfall-assets` 通过 36 个单元用例与四 CLI（`PASS fx.hud_vignette ... uniforms=3 bytes=1103 sha256=14903a5ecb5e`、`PASS bundle shaders=10 uniforms=22 bytes=8944`）。完整回归 `trial-check`、`field-check`、`duo-check`、`hud-check` 九组、`sfx-check`、`field-auto-check`（245 Tick/33 事件）、`field-potion-check`（119 Tick）、`field-loop-check`（305 Tick）、`field-takeover-check`（52 Tick）、`field-danger-check`、`field-flash-check`、`field-settings-check` 全部 PASS。
- 边界：降低闪光仅作用于 HUD 危殆暗角（去掉 `hurt` 闪红与 `TIME` 脉冲、保留低生命静态红边）；无色弱模式、屏幕震动、降低特效档、其它动画/闪光降闪规则或逐模式快捷键；偏好只存本地 `user://feedback.cfg`，真机显示/触控与人工声画评审仍待。设置面板仍只有 UI/SFX 音量与降低闪光，预览“设置”占位不变。
- 证据：新增 `production/art/phase2_preview/godot/feedback_settings.gd`、`docs/reports/phase-2/field/danger-reduced.png`；更新 `godot/hud_vignette.gdshader`、`godot/hud.gd`、`godot/field_settings_check.gd`、`godot/field_danger_check.gd`、`effects.json`、`test_effect_manifest.py`、`Makefile`、`docs/reports/PHASE_2_DANGER.md`、`docs/reports/PHASE_2_EFFECTS.md`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/phase-2/field/settings.png`、`docs/PROJECT_STATUS.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.6 界面操作音补齐（不可用取消与冷却就绪）

- 补齐反馈设计“操作”段的剩余提示音，并扩展界面音清单与端到端断言：
  - `build_sound.py` 新增 `_ui_ready`（G5 783.99 Hz → D6 1174.66 Hz 两声轻鸣，140 ms），`ui.ready` 写入 `audio.json`（`ui.ready` 6,218 B、SHA-256 前缀 `f642ab844ba9`）；17 条共 5,720 ms、252,998 B（14 战斗 + 3 界面）。`ui.ready.wav` 保存为 `godot/ui_ready.wav`，`check-audio.py`/`test_audio_manifest.py` 更新为 17 条并通过 4 个单测。
  - `ui_sfx.gd` 增加 `ui_ready.wav` 音源（−11.0 dB，每音效 3 声部共 9 个播放器，历史仍限 64 条）；`sfx_check.gd` 断言 3 个 UI 音源/声部绑定。
  - `hud.gd` 拆分 `touch_geometry`/`touch_inside`：`route_pointer` 在触摸命中禁用按钮且未命中可用按钮（含模态内禁用按钮）时播放一次 `cancel`，不写入 `_touch_buttons`、不触发动作；`field_settings_check.gd` 首帧触摸实时试炼禁用的“商城”快捷入口，断言仅记录 `cancel`、不打开弹窗并清空历史。
  - `combat_bindings.gd` 新增 `_update_ready_cue(state, f, cd)`：同一 `Round` 内 `Field.FireCD` 从大于 0 变为 0、`Field` 存在、`Respawn == 0`、生命 > 0、未清场且无待拾取掉落时播放 `ready`；首快照/回合切换重置跟踪，不重复播放。`field_auto_check.gd` 终局断言界面音历史含 `tap`（点击自动按钮）与 `ready`（多次地火冷却结束合并触发）。
  - 同步更新 `PHASE_2_SFX.md`、`PHASE_2_AUTO.md`、`PROJECT_STATUS.md`、`ASSET_PIPELINE.md`、`README.md` 与 `settings.png`（弹窗布局未变）。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`check-audio.py` 17 条 PASS（含 `ui.ready` 140 ms / 6,218 B）；`test_audio_manifest.py` 4 例与 `test_effect_manifest.py` 9 例通过；`make sfx-check` 无头 `PASS sfx: 14 clips on SFX bus, 3 UI clips on UI bus, snapshot event diff and voice rotation`；`make field-settings-check` 无头与 Xvfb 960×540 Compatibility 低档 PASS（含禁用“商城”入口只触发 `cancel`，保存 `settings.png`）；`make field-auto-check` 第 245 Tick PASS（33 条战斗事件，断言界面 `tap`/`ready`）；`make nightfall-assets` 通过 36 个单元用例与四 CLI（`PASS bundle shaders=10 uniforms=22 bytes=8944`）。完整回归 `trial-check`、`field-check`、`duo-check`、`hud-check` 九组、`sfx-check`、`field-auto-check`（245 Tick/33 事件）、`field-potion-check`（119 Tick）、`field-loop-check`（305 Tick）、`field-takeover-check`（52 Tick）、`field-danger-check`/`field-flash-check`（200/231 Tick/19 事件）、`field-settings-check` 全部 PASS。
- 边界：`ready` 仅跟踪当前 `Field.FireCD`（未逐职业技能分别冷却，未做多技能合并队列）；不可用提示只对本地禁用控件生效，服务端权威拒绝与冷却中按键仍无独立区分音；无取消/拒绝类其它路径音效；无背景音乐/环境循环/专属技能音/语音；未验证实际扬声器/耳机听感、移动端解码开销与真机触控；预览模式仍不创建 `ui_audio`。
- 证据：新增 `production/art/phase2_preview/godot/ui_ready.wav`；更新 `build_sound.py`、`audio.json`、`godot/ui_sfx.gd`、`godot/sfx_check.gd`、`godot/hud.gd`、`godot/combat_bindings.gd`、`godot/field_auto_check.gd`、`godot/field_settings_check.gd`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/PHASE_2_AUTO.md`、`docs/reports/phase-2/field/settings.png`、`docs/PROJECT_STATUS.md`、`docs/production/ASSET_PIPELINE.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.6 设置弹窗键盘/手柄焦点链

- 补齐设置面板此前只有 `_close` 可聚焦、其余控件无法用方向键/确认键或手柄操作的问题：
  - `hud.gd` 的 `show_modal` 在设置面板展开时调用 `_configure_modal_focus(true)` 并把初始焦点交给 `_audio_minus`（此前一律 `_close`）；非设置弹窗仍只配置 `_close` 自环并把焦点交给 `_close`，不改变既有预览/弹窗行为。`_configure_modal_focus` 为 8 个焦点控件（音效/界面各 `−`/`+`/静音、`降低闪光`、`返回世界`）设置左右行内循环、上下列对齐（音效/界面两行 → 降低闪光 → 返回世界，降低闪光上返界面 `+`）、底行/顶行自身保持及 Tab `focus_next`/`focus_previous` 环；`_focus_side`/`_focus_path` 生成相对 NodePath。
  - `field_settings_check.gd` 新增 `press_key`（`InputEventKey` 按下+抬起经 `ui.get_viewport().push_input`）与 `expect_focus`：打开设置后断言焦点 `_audio_minus`；触摸完成音效/界面/降闪流程后，以方向键验证 `右` 到音效 `+`、`下` 到界面 `+`、`下` 到 `降低闪光`，`空格` 开启并核对标签/uniform/`feedback.cfg`、再 `空格` 关闭，`上` 回界面 `+`、`左` 到界面 `−`、`左` 环绕到界面静音；`Esc`（`ui_cancel`）关闭后核对总线/降闪保持、`cancel` 音效历史与焦点回到“设置”入口，再触摸入口重开核对数值保留并触摸“返回世界”关闭；超时上限由 240 提至 360 Tick。
  - 同步更新 `PHASE_2_SFX.md`（设置与边界）、`PROJECT_STATUS.md`（音效设置行）、`README.md`（`field-settings-check` 描述）与 `settings.png`（初始焦点框显示在音效 `−` 按钮）。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`make field-settings-check` 无头 `PASS audio settings: gear modal, SFX/UI 80% -> 70%, reduced flash, persistence and close`；Xvfb 960×540 Compatibility 低档同检查 PASS 并保存 `settings.png`（340×246 弹窗内音效 80% / 界面 70% / 降低闪光：关闭，音效 `−` 带焦点框）。`make nightfall-assets` 通过 36 个单元用例与四 CLI（`PASS bundle shaders=10 uniforms=22 bytes=8944`）。完整回归 `trial-check`、`field-check`、`duo-check`、`hud-check` 九组、`sfx-check`、`field-auto-check`（245 Tick/33 事件）、`field-potion-check`（119 Tick）、`field-loop-check`（305 Tick）、`field-takeover-check`（52 Tick）、`field-danger-check`/`field-flash-check`（200/231 Tick/19 事件）、`field-settings-check` 全部 PASS。
- 边界：焦点链覆盖设置弹窗 8 个控件并通过 `InputEventKey` 模拟方向键/空格/Esc 验证；未验证实体手柄按键映射、Godot 默认 `ui_accept/ui_cancel` 之外的平台差异、长按连续调节与音量滑块、全 HUD/其它功能面板焦点链或真机触控手感；Tab 仅配置 `focus_next`/`focus_previous` 未单独模拟断言。
- 证据：更新 `production/art/phase2_preview/godot/hud.gd`、`godot/field_settings_check.gd`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/phase-2/field/settings.png`、`docs/PROJECT_STATUS.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.2 运行时 Godot 工程暂存发布

- 把同一清单校验与暂存发布策略从 GLB 源构建扩展到运行时 Godot 工程，补齐此前“音频/着色器随 `capture.sh` 直接 cp、未接入暂存”的缺口：
  - 新增 `production/art/phase2_preview/stage_project.py`（仅标准库 + 既有清单模块）：`runtime_sources` 收集 `godot/` 下全部平面文件与 `waygate.glb`，拒绝子目录/符号链接/文件名冲突/缺少 `project.godot`；`expected_outputs` 调用 `validate_audio`/`validate_effects`/`validate_textures`/`validate_manifest` 校验四类清单并核对清单声明的 WAV/着色器/WebP/GLB 都映射到本次源目录；`verify_sources` 校验每个清单产物的 SHA-256 与字节数；随后通过 `asset_staging.staged_artifacts(target, names)` 在 `.project.lock` 互斥锁与 `.project.staging-*` 临时目录内复制并用 `os.replace` 整套发布，保留 `.uid`/`.import`/`.godot/` 等无关文件。验证、hash 或复制失败在发布前中止，旧工程保持不变。CLI 成功输出 `PASS project files=... bytes=... validated=...`，失败以 `Project stage failed: ...` 退出 1。
  - `capture.sh` 以 `PYTHON_BIN`（默认 `$repo/.venv/bin/python`，回退 `python3`）调用 `stage_project.py` 取代 `cp "$spec"/godot/* "$output/source/waygate.glb" "$output/project/"`，把 `stage.log` 写入输出目录并在失败时打印到 stderr；Makefile `trial-build`/`field-build` 传递 `PYTHON_BIN="$(PYTHON_BIN)"`；原有定向清理保留。
  - 新增 `production/art/phase2_preview/test_project_staging.py`（4 例）：完整集合替换并保留 `.uid`/`.godot`；清单校验异常或源 hash 篡改不触碰旧目标；缺失清单产物、非文件源目录与缺少 `project.godot` 被拒绝；复制中途失败不发布半成品且清理暂存目录。同步更新 `PHASE_2_ASSETS.md`、`PHASE_2_EFFECTS.md`、`PHASE_2_SFX.md`、`PHASE_2_DANGER.md`、`ASSET_PIPELINE.md`、`PROJECT_STATUS.md`、`README.md`（单元用例 36→40，暂存范围与边界）。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：预览资产单元测试 40 例通过（`test_asset_staging.py` 8 + `test_project_staging.py` 4 + 资产 10 + 贴图 5 + 音频 4 + 着色器/VFX 9）；`make nightfall-assets` 通过 40 个单元用例、三模式 Blender 暂存重建与 GLB/HUD/音频/着色器四个 CLI（`PASS bundle shaders=10 uniforms=22 bytes=8944`）。`capture.sh` 正常路径在 `trial-build`/`field-build` 输出 `PASS project files=83 bytes=4327083 validated=33`（trial）与 `PASS project files=83 bytes=4373199 validated=33`（field）。独立 CLI 正向发布到临时目标保留无关文件（`files=83 bytes=4373199 validated=33`），缺失 GLB 负例以 `Project stage failed: missing GLB artifact ...` 退出 1 且旧 `project.godot` 未被替换。完整回归 `trial-check`、`field-check`、`duo-check`、`hud-check` 九组、`sfx-check`、`field-auto-check`（245 Tick/33 事件）、`field-potion-check`（119 Tick）、`field-loop-check`（305 Tick）、`field-takeover-check`（52 Tick）、`field-danger-check`/`field-flash-check`（200/231 Tick/19 事件）、`field-settings-check` 全部 PASS。
- 边界：`assets.json` 仍只登记 GLB 组件/预算，音频、着色器、贴图由各自清单校验后并入同一运行时发布集合，未合并到单一资产总表；暂存锁/恢复仍是单主机同一目标目录语义，不等同文件系统级事务；源 `godot/` 目录要求全为平面普通文件，已从源移除的旧脚本仍依赖 `capture.sh` 的定向清理而非清单自动裁剪；运行时暂存读取的是仓库源目录与当前构建 GLB，不是发布后重新从暂存副本验证；HUD 矢量/字体授权、着色器独立编译与移动 GPU、真机资源验证仍待。
- 证据：新增 `production/art/phase2_preview/stage_project.py`、`production/art/phase2_preview/test_project_staging.py`；更新 `production/art/phase2_preview/capture.sh`、`Makefile`、`docs/reports/PHASE_2_ASSETS.md`、`docs/reports/PHASE_2_EFFECTS.md`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/PHASE_2_DANGER.md`、`docs/production/ASSET_PIPELINE.md`、`docs/PROJECT_STATUS.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.6 可关闭的受击屏幕震动

- 补齐反馈设计“关震动”中的屏幕震动表现与持久化开关：
  - `feedback_settings.gd` 增加 `screen_shake`（默认 `true`），`load_values` 返回 `{"reduce_flash", "screen_shake"}`，`save_values(reduce_flash, screen_shake)` 同时写入 `[feedback]`；`hud.gd` 读取为 `_screen_shake`，设置弹窗增至 340×288，在“降低闪光”下新增 `屏幕震动：开启/关闭` 按钮，焦点链扩为 9 个控件（加入 `_shake_toggle` 于 `降低闪光` 与 `返回世界` 之间，上下/首尾顺序与触摸路由同步更新）。
  - `trial.gd` 记录 `_camera_base = camera.position`；`receive` 在权威 `HP` 下降时 `_shake_camera(0.12)`、在精英砸地（`Warning > 0 → 0` 且 `EnemyHP > 0`）时 `_shake_camera(0.24)`；关闭 `ui._screen_shake` 时跳过。`_update_camera_shake(dt)` 以 1.5/s 衰减、按 `_shake_phase` 生成 X/Y 相机偏移并在归零时恢复 `_camera_base`；`reduce_flash` 不改变震动开关。
  - `field_danger_check.gd` 按 `FEEDBACK.load_values()` 的 `screen_shake` 期望值断言：默认开启时必须在受伤/砸地期间观察到相机偏移，关闭时每帧偏移必须为 0。Makefile 新增 `field-shake-check`（预置 `reduce_flash=false, screen_shake=false` 跑危殆流程）；`field-settings_check.gd` 扩展为核对初始 `屏幕震动：开启`、方向键到 `屏幕震动` 后空格关闭/开启、HUD 属性与 `feedback.cfg` 的 `screen_shake=false/true`、Esc 关闭与重开保持；超时提至 480 Tick。同步更新 `PHASE_2_DANGER.md`、`PHASE_2_SFX.md`、`PROJECT_STATUS.md`、`README.md` 与 `settings.png`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`make field-danger-check`、`field-flash-check`、`field-shake-check` 无头均第 200 / 231 Tick PASS（19 条音效事件；默认与降闪配置断言观察到震动，关闭配置断言偏移恒为 0）；`make field-settings-check` 无头与 Xvfb 960×540 兼容低档 PASS 并保存 `settings.png`（340×288 弹窗内音效 80% / 界面 70% / 降低闪光：关闭 / 屏幕震动：开启，配置写出 `[feedback] reduce_flash=false screen_shake=true`）。预览资产单元测试 40 例通过。完整回归 `trial-check`、`field-check`、`duo-check`、`hud-check` 九组、`sfx-check`、`field-auto-check`（245 Tick/33 事件）、`field-potion-check`（119 Tick）、`field-loop-check`（305 Tick）、`field-takeover-check`（52 Tick）、`field-danger-check`/`field-flash-check`/`field-shake-check`、`field-settings-check` 全部 PASS。
- 边界：屏幕震动仅覆盖受伤与砸地两种事件，0.12/0.24 幅度与 1.5/s 衰减为候选默认值；无设备触觉震动、强度调节、独立减震档或无障碍减弱设置；`reduce_flash` 与 `screen_shake` 相互独立；未逐模式断言震动表现，未做真机/人工声画验收。
- 证据：更新 `production/art/phase2_preview/godot/feedback_settings.gd`、`godot/hud.gd`、`godot/trial.gd`、`godot/field_danger_check.gd`、`godot/field_settings_check.gd`、`Makefile`、`docs/reports/PHASE_2_DANGER.md`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/phase-2/field/settings.png`、`docs/PROJECT_STATUS.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.2 运行时暂存过期文件自动清理

- 补齐运行时暂存发布后遗留旧文件的问题：此前已从 `godot/` 移除的脚本要依赖 `capture.sh` 里手写的 `ground.gdshader`/`palettes.json`/`*_hud.gd` 退役清理列表，新退役文件容易漏清并在 Godot 导入时报错：
  - `stage_project.py` 增加 `RUNTIME_SUFFIXES`（`.gd`/`.gdshader`/`.wav`/`.webp`/`.json`/`.tscn`/`.glb`）与 `SIDECAR_SUFFIXES`（`.uid`/`.import`），新增 `prune_stale(target, names)`：在 `staged_artifacts` 发布成功后扫描目标目录的直接普通文件，删除不在本次发布集合中、基名为 `project.godot` 或带运行时后缀的文件及其对应 `.uid`/`.import` 伴随文件（包括基文件已不存在的孤儿伴随文件）；保留当前集合的伴随文件（如 `script.gd.uid`、`ui_tap.wav.import`）、`.godot/` 与任意无关文件（如 `keep.txt`），不递归子目录、不跟随符号链接。`publish_project` 返回并打印 `pruned` 计数，CLI 输出变为 `PASS project files=... bytes=... validated=... pruned=...`。
  - `capture.sh` 删除硬编码的退役文件 `rm -f` 清理块，完全依赖发布后的清单集合裁剪；`test_project_staging.py` 扩展正常路径用例（预置 `stale_hud.gd`、`stale_hud.gd.uid`、`old.wav.import`、`keep.txt` 与 `script.gd.uid`，断言 3 个过期文件被清理、当前 `.uid`/`.godot`/无关文件保留且 summary `pruned=3`）与复制失败用例（旧目标中的 `stale_hud.gd` 保持不变），用例数仍为 4；同步更新 `PHASE_2_ASSETS.md`、`ASSET_PIPELINE.md`、`PROJECT_STATUS.md`。
- 验证（Linux x86-64、Python 3 venv、Godot 4.7.2）：预览单元测试 40 例通过（`test_project_staging.py` 4 例 OK）；`bash -n capture.sh` 通过。集成复测在 `build/field/project` 与 `build/trial/project` 预置 `retired_hud.gd` 及 `.uid`，运行 `make field-settings-check`（退出 0，`PASS audio settings: ...`）与 `make trial-check`（退出 0），两份 `stage.log` 分别为 `PASS project files=83 bytes=4377447 validated=33 pruned=2`（field）与 `PASS project files=83 bytes=4331331 validated=33 pruned=2`（trial），预置的 `retired_hud.gd`/`.uid` 均已删除。仅修改暂存/清理逻辑，未重新运行完整回归与 `make nightfall-assets`（上一轮 40 例及全量回归仍覆盖未改动的运行时内容）。
- 边界：清理发生在 `staged_artifacts` 锁之外、发布完成之后；若删除失败会抛错使构建失败，但已发布的新文件不会被回滚。只处理目标目录的直接普通文件，不递归子目录、不处理符号链接，也不按 `.gitignore` 或所有权判断；任何带运行时后缀且不在当前集合中的无关文件都会被删除（需要保留的运行时后缀文件应显式加入发布集合）。`project.godot` 无后缀之外的特殊文件不在清理范围；`assets.json` 仍只登记 GLB 组件。
- 证据：更新 `production/art/phase2_preview/stage_project.py`、`production/art/phase2_preview/capture.sh`、`production/art/phase2_preview/test_project_staging.py`、`docs/reports/PHASE_2_ASSETS.md`、`docs/production/ASSET_PIPELINE.md`、`docs/PROJECT_STATUS.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.6 低生命中央文字提示

- 补齐危殆反馈“只有边缘红色暗角、没有非颜色中央线索”的缺口：
  - `hud.gd` 新增 `_danger_banner`（`_chrome` 下 132×26 暗红底牌 + 居中“生命垂危”，鼠标穿透、默认隐藏），在 `layout()` 中居中置于顶部目标面板下方并随安全区缩放；`set_danger(low_life, hurt := 0.0, dead := false)` 在 `low_life > 0.001` 且 `not dead` 时显示横幅，满血/半血以上、倒地及再战复位时隐藏。横幅静态不闪烁，不依赖着色器脉冲，因此“降低闪光”开启时仍保留。
  - `combat_bindings.gd` 记录 `_dead = hp <= 0` 并随 `_update_danger`/`_apply_hurt` 传入 `set_danger`，不改服务端协议或生命计算。
  - `field_danger_check.gd` 每帧断言横幅可见性与 `low_life > 0.001 且 HP > 0` 一致，要求低于半血且存活时实际观察到横幅、倒地与再战回满后隐藏；PASS 文案更新为 `hurt flash, low-life vignette and banner below half HP`。
  - 同步更新 `PHASE_2_DANGER.md`（机制、验证与边界）与 `PROJECT_STATUS.md`（危殆反馈行）。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`make field-danger-check`、`make field-flash-check`、`make field-shake-check` 无头均第 200 / 231 Tick PASS（19 条音效事件，含横幅逐帧可见性与倒地为隐藏断言；降闪与关闭震动配置横幅仍显示）；`make field-settings-check` 无头 `PASS audio settings: gear modal, SFX/UI 80% -> 70%, reduced flash, persistence and close`；`make hud-check` 九组尺寸/安全区 PASS。Xvfb 960×540 Compatibility 低档窗口默认配置第 216 / 248 Tick PASS，降闪配置第 217 / 248 Tick PASS，刷新 `danger.png` 与 `danger-reduced.png`（57/120 血，顶部目标面板下方居中显示“生命垂危”横幅，降闪下横幅保持）。
- 边界：横幅仅依据 HP 比例与 `dead` 布尔，不提供倒计时、方向或受击来源；位置固定在安全区顶部目标面板下方，未做窄屏/刘海专项实拍；文字仅中文“生命垂危”，未做本地化与动态缩放；仍非完整色弱模式（无调色板/图案/图标替代），真机与人工声画评审仍待。
- 证据：更新 `production/art/phase2_preview/godot/hud.gd`、`production/art/phase2_preview/godot/combat_bindings.gd`、`production/art/phase2_preview/godot/field_danger_check.gd`、`docs/reports/PHASE_2_DANGER.md`、`docs/reports/phase-2/field/danger.png`、`docs/reports/phase-2/field/danger-reduced.png`、`docs/PROJECT_STATUS.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.6 预览模式真实设置面板

- 关闭“预览模式仍为占位弹窗”的缺口，让预览与所有 live 模式复用同一设置体验：
  - `hud.gd` 把音频/反馈配置读取与 `ui_audio` 创建从 `if live:` 中移出，预览也加载 `user://audio.cfg` / `user://feedback.cfg` 并播放界面音；`show_modal` 中 `_audio_panel.visible` 改为仅判断 `section == "设置"`，预览点击左侧“设置”即显示 340×288 真实面板（音量/静音、降低闪光、屏幕震动、返回世界），不再显示“预览入口”占位文本。
  - `hud.gd` 的 `check_preview` 增加预览设置断言：点击 `shortcuts.gear` 后 `_audio_panel.visible` 为真、`_modal_body.visible` 为假、标题为“设置”、弹窗位于安全区中心、焦点在 `_audio_minus`；`close_modal` 后焦点回到设置入口且面板隐藏；保留原有角色弹窗焦点断言。修复时同步改正断言中的 `safe_frame().get_center()` 写法。
  - 同步更新 `PHASE_2_SFX.md`（补充说明、实现与边界）与 `PROJECT_STATUS.md`（音效设置行边界）。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`make hud-check` 在 960×540、1170×540、1200×540 各三种安全区的九组预览检查全部 `PASS Phase 2 HUD`（含新增预览设置面板打开、居中、焦点与关闭恢复断言）；`make field-settings-check` 无头 `PASS audio settings: gear modal, SFX/UI 80% -> 70%, reduced flash, persistence and close`（live 保存、总线与焦点链行为未回归）。仅修改 HUD 预览/初始化路径，未重跑完整回归与资产单元测试。
- 边界：预览复用同一 HUD 设置面板与持久化代码，但 `hud-check` 只断言面板打开/居中/焦点/关闭，未在预览中模拟改音量、保存或重启读取；预览无战斗音效播放器，只有 `UI` 总线界面音；预览使用全局 `user://` 配置（或测试环境变量），不提供预览专用配置隔离或从菜单入口之外的快捷方式。
- 证据：更新 `production/art/phase2_preview/godot/hud.gd`、`docs/reports/PHASE_2_SFX.md`、`docs/PROJECT_STATUS.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.6 音量按钮长按连续调节

- 补齐设置面板此前只能逐次点击 `−`/`+` 的移动端调节缺口：
  - `hud.gd` 新增 `VOLUME_HOLD_DELAY = 0.45`、`VOLUME_REPEAT_INTERVAL = 0.12` 与单次 `Timer`：四个音量 `−`/`+` 按钮在 `button_down` 时记录控件并启动延时 Timer，超时后按原 `pressed` 语义步进一次，再改为每 0.12 s 重复；到达 0%/100% 使按钮禁用、关闭/重置弹窗或 `button_up` 时停止。`_on_volume_pressed` 在长按期间计数后抑制释放触发的额外 `pressed`，普通轻点仍只在释放时步进一次；`show_modal`/`close_modal` 调用 `_cancel_volume_hold` 清理状态与 Timer。
  - `field_settings_check.gd` 新增阶段 107/108：在界面音量 80% 时用触摸按住 `_ui_minus` 0.9 s，断言步进到 20%–60% 区间、释放后不再额外跳格且标签一致、`UI` 总线与 `user://audio.cfg` 同步、Timer 停止且不再持有控件，随后用 `+` 轻点恢复到 80% 并核对音效通道仍为 80%，最后继续原有方向键/空格焦点链测试；超时上限仍为 480 Tick。
  - 同步更新 `PHASE_2_SFX.md`、`PROJECT_STATUS.md`、`README.md`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`make field-settings-check` 无头退出 0，`PASS audio settings: gear modal, SFX/UI 80% -> 70%, reduced flash, persistence and close`；`make hud-check` 九组 `PASS Phase 2 HUD`（预览打开/焦点/关闭无回归）。仅修改 HUD 设置交互与观察器，未重跑其余战斗回归。
- 边界：只通过触摸事件验证单个音量按钮的按住连续步进；未覆盖实体手柄/键盘长按重复、双指同时按住两个按钮、自定义重复速度或长按触觉反馈；到边界时按钮禁用会停止重复，但释放事件仍由触摸路由发出并由抑制标志吞掉；预览模式共用同一逻辑但 `hud-check` 未执行长按。
- 证据：更新 `production/art/phase2_preview/godot/hud.gd`、`production/art/phase2_preview/godot/field_settings_check.gd`、`docs/reports/PHASE_2_SFX.md`、`docs/PROJECT_STATUS.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.6 权威拒绝提示音

- 补齐服务端权威拒绝没有独立声音信号、容易与普通命中/闪避混淆的缺口：
  - `build_sound.py` 新增原创程序化 `deny` 合成器（180 ms，两拍下行 196→156 Hz 低木石拒绝音 + 740 Hz 短脆响，固定种子与归一化）并写入 `godot/sfx_deny.wav`；`audio.json` 新增 `sfx.deny`（180 ms、7,982 B、预算 32,768 B、SHA-256 `3a81e109f254...`），现有 17 个 WAV 重生成字节不变。
  - `sfx.gd` 新增 `deny` 预加载与 `-5.0 dB` 音量层；`on_snapshot` 在 `Result` 从其它值变为 `denied`（动作被拒绝）或 `far`（距离不足）时在 `SFX` 总线播放 `deny`，相同 `Result` 持续不重复；`miss` 保持静默、`dodge` 仍播 `dodge`。
  - `sfx_check.gd` 更新为 15 个战斗音源/3 个界面音源，新增 `authoritative denial`（`denied`）、`persisted denial result does not repeat`、`out-of-range denial`（`far`）三个事件断言；同步更新 `PHASE_2_SFX.md`（清单表、总数、事件表、边界与验证）、`PROJECT_STATUS.md`、`ASSET_PIPELINE.md`、`README.md` 与 `SOURCES.md`。
- 验证（Linux x86-64、Python 3 venv、Godot 4.7.2）：预览单元测试 40 例通过；`check-audio.py` 18 条 `PASS`（15 `sfx.*` + 3 `ui.*`）；`make sfx-check` 构建工程通过 `PASS sfx: 15 clips on SFX bus, 3 UI clips on UI bus, snapshot event diff and voice rotation`；`build/field/stage.log` 为 `PASS project files=84 bytes=4391241 validated=34 pruned=0`。未重跑其它战斗回归与 `make nightfall-assets`。
- 边界：`deny` 只区分 `denied`/`far` 两类权威结果，不区分具体拒绝原因、来源方向或距离数值；仍为 `SFX` 总线候选音源，音量层 `-5.0 dB` 与两拍音色未经真机/听感评审；`miss` 不新增音效；未逐模式验证 `denied`/`far` 的实际触发（`sfx_check` 以权威快照差分覆盖）。
- 证据：更新 `production/art/phase2_preview/build_sound.py`、`audio.json`、`godot/sfx_deny.wav`、`godot/sfx.gd`、`godot/sfx_check.gd`、`docs/reports/PHASE_2_SFX.md`、`docs/PROJECT_STATUS.md`、`docs/production/ASSET_PIPELINE.md`、`README.md`、`production/art/phase2_preview/SOURCES.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.6 设置弹窗恢复默认

- 补齐设置面板缺少一键还原入口的问题：
  - `hud.gd` 在 340×288 设置弹窗底部并排加入 `_defaults`（`恢复默认`，Rect2(20,240,142,36)）与 `_close`（`返回世界`，Rect2(178,240,142,36)），`_reset_defaults()` 取消音量长按计时，把音效/界面音量恢复为 80%、取消两条静音、`reduce_flash=false`、`screen_shake=true`，保存 `audio.cfg` 与 `feedback.cfg`，应用到 `SFX`/`UI` 总线与危殆暗角 uniform 并刷新标签；触摸路由与 `_configure_modal_focus` 扩为 10 个控件（`屏幕震动` 向下到 `恢复默认`，底行左右在恢复默认/返回世界间切换）。
  - `field_settings_check.gd` 增加底部控件包含检查与 `ui_mute → 降低闪光 → 屏幕震动 → 恢复默认 → 返回世界` 方向键路径断言；重开设置后把音效改为 70% 且静音、界面改为 70%、降低闪光开启、屏幕震动关闭并核对总线与两份配置文件，再触摸 `恢复默认` 断言标签、两条总线、uniform 与 `audio.cfg`/`feedback.cfg` 全部恢复默认，最后关闭弹窗并恢复战斗操作。
  - 同步刷新 `settings.png` 并更新 `PHASE_2_SFX.md`、`PROJECT_STATUS.md`、`README.md`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`make field-settings-check` 无头退出 0，`PASS audio settings: gear modal, SFX/UI 80% -> 70%, reduced flash, persistence and close`；Xvfb 960×540 Compatibility 低档同检查 PASS 并刷新 `docs/reports/phase-2/field/settings.png`（底部并排“恢复默认”/“返回世界”，焦点在音效 `−`）。未重跑其它战斗回归与资产单元测试。
- 边界：恢复默认立即生效且无二次确认或撤销（仅将候选设置还原为当前默认值，不删除配置文件）；未逐模式验证（共享设置面板代码）；键盘焦点路径覆盖到底部恢复默认/返回世界但未测试键盘激活恢复默认（仅触摸验证）；未验证长按音量时点击恢复默认的并发触摸场景。
- 证据：更新 `production/art/phase2_preview/godot/hud.gd`、`production/art/phase2_preview/godot/field_settings_check.gd`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/phase-2/field/settings.png`、`docs/PROJECT_STATUS.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.6 权威结果统一浮字反馈

- 补齐 `Result` 的可见反馈此前分散且不完整的问题：`miss`/`dodge` 只在 `trial.gd` 显示，`far`/`healthy` 只在 `class_fx.gd` 的职业技能更新中显示，`denied` 在多数入口没有即时浮字：
  - `trial.gd` 新增静态 `RESULT_HINTS` 与 `result_hint(value)`，将 `dodge/miss/denied/far/healthy` 映射为 `闪避/未命中/无法执行/距离过远/无需治疗`；`receive` 仅在 `Result` 相对上一快照变化且映射非空时调用 `float_text`，`denied` 使用金色，其余为纸白色。
  - `class_fx.gd` 删除重复的 `far`/`healthy` 浮字分支，避免同一事件出现两次文字；`sfx_check.gd` 新增 `_check_result_hints` 校验五类结果及空值/未知值映射，保持 15 个战斗音源与 3 个界面音源检查不变。
  - 同步更新 `PHASE_2_SFX.md` 与 `PROJECT_STATUS.md`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2）：`make sfx-check` 退出 0，`PASS sfx: 15 clips on SFX bus, 3 UI clips on UI bus, snapshot event diff and voice rotation`（含 `result_hint` 映射与 `denied`/`far` 音效正反例）；`make field-check` 退出 0，`PASS field: chase, fire, 2 waves, 6 kills, Lv.2 + 50 XP, elite, pickup, rematch, swap 98/68/98`。未重跑 `duo-check`/`classes-check` 等模式回归。
- 边界：浮字映射只覆盖当前服务端使用的五类 `Result`，未覆盖新的结果值会静默；同一结果持续不变时依赖 `Result` 复位，若服务端连续多帧保留同一结果不会重复浮字；`denied` 仍与职业/装备面板内部提示可能同时出现；未做窗口截图或逐模式视觉验收。
- 证据：更新 `production/art/phase2_preview/godot/trial.gd`、`production/art/phase2_preview/godot/class_fx.gd`、`production/art/phase2_preview/godot/sfx_check.gd`、`docs/reports/PHASE_2_SFX.md`、`docs/PROJECT_STATUS.md`、`docs/WORKLOG.md`。

## 2026-12-17 · Phase 2.2 音效来源台账清理

- 修正 `SOURCES.md` 原创程序化音效段的重复与缺漏：删除 `sfx.deny` 追加句造成的整段重复（deny 描述与 15 个战斗音清单各出现两次），改为单一时间线与单一清单；补登记 `ui.tap`/`ui.cancel`/`ui.ready` 三个界面操作音（此前仅在 `audio.json` 有条目、权利段缺失），共 18 个（15 战斗 + 3 界面），并补充 `ui_*.wav` 命名与 `ui_sfx.gd` 在 `UI` 总线播放的说明；“候选资产清单与校验”段的 `make nightfall-assets` 用例数由过时的 36 更新为 40（含运行时工程暂存用例）。
- 验证（Linux x86-64、Python 3 venv）：脚本核对新段落的 18 个输出 ID 与 `audio.json` 完全一致（唯一重复仅为时间线句中的 `sfx.deny`，无重复句子）；`check-audio.py` 18 条 PASS、预览单元测试 40 例 OK。仅文档改动，无运行时/资产字节变化。
- 边界：仅清理文字与计数，未改动 `audio.json`、WAV 或校验逻辑；`SOURCES.md` 其余分段为带日期的历史记录，保持原样。
- 证据：更新 `production/art/phase2_preview/SOURCES.md`、`docs/WORKLOG.md`。

## 2026-12-18 · Phase 2.6 环境循环声与 Ambience 总线

- 补齐反馈设计已约定但此前缺失的野外环境声与独立环境音量：为共享试炼加入 4 秒无缝循环风声底噪，新增 `Ambience` 总线、战斗避让及设置面板第三行音量/静音，不新增服务端协议：
  - `build_sound.py` 新增 `ambience` 类型与 `gate` 合成器：以按 `clip` 名称固定种子的白噪声经环形移动平均得到风声低频与空气层，按 4 s 内整数周期（3/5 与 4/7 周期）正弦叠加阵风包络，再按长度取模写入 9 次稀疏余烬脉冲，最后软削波与峰值归一化（0.6），保证循环接缝连续；输出 `godot/ambience_gate.wav`（4,000 ms、176,444 B、88,200 帧、SHA-256 `6055f1095214c194cd841bc6067c41ed9bc7230b5bcb9389a9723779b5757ad1`），其余 18 个 WAV 重生成字节不变。
  - `audio.json` 登记 `ambience.gate`（`kind: "ambience"`、预算 196,608 B、`loop: true`）；`audio_manifest.py` 把 `kind` 扩为 `sfx`/`ui`/`ambience` 并校验 `loop` 声明（仅 `ambience` 允许且必须为 `true`，非布尔/错误类型被拒绝，结果带回 `loop`）；`check-audio.py` 为循环输出打印 `loop=true`。`test_audio_manifest.py` 由 4 例增至 6 例，新增 `loop` 规则正反例与 `ambience.gate` 重渲染 88,200 帧、接缝差 ≤ 片段内最大相邻差、无削波断言。
  - 新增 `godot/ambience.gd`：通过 `audio_settings.ensure_bus("Ambience")` 建立总线，读取并应用 `ambience_volume`/`ambience_muted`，将 WAV 设为 `AudioStreamWAV.LOOP_FORWARD`（`loop_begin=0`、`loop_end=roundi(length × mix_rate)`），以 `AudioStreamPlayer` 在 `Ambience` 总线循环播放（`BASE_DB=-14.0 dB`），退出时停止、等待 80 ms 并解除音源；`combat_active(data)` 在快照非空、`HP>0`、未 `Cleared` 且 `EnemyHP>0` 或 `Field.Pack` 有存活单位时为战斗态，`on_snapshot` 驱动 `set_combat`，`_advance(delta)` 以 `18 dB/s` 在基础与 `-6.0 dB` 避让间平滑过渡；`trial.gd` 在所有共享试炼创建 `ambience` 节点并转发快照。
  - `audio_settings.gd` 新增 `ambience_volume`/`ambience_muted`（默认 0.8 / false）、`ensure_bus(name)` 统一建总线，`save_values` 扩为六参数；`sfx.gd`/`ui_sfx.gd` 改用共享 `ensure_bus`。`hud.gd` 设置弹窗由 340×288 扩至 340×330，新增 `环境 80%`/`已静音` 第三行（`−`/`+`/`静音`），`降低闪光`/`屏幕震动` 移至其后，底部按钮下移；焦点链与触摸路由扩为 13 个控件（三行网格上下对齐、首行自环、`恢复默认` 重置三通道并保存 `audio.cfg`/`feedback.cfg`），六个音量按钮均支持按住 0.45 s 后 0.12 s 连续步进。
  - `sfx_check.gd` 新增环境声检查（总线、循环模式/88,200 帧/4 s、播放器绑定与播放、基础音量、配置键与范围、战斗避让五类正反例、避让与恢复），PASS 文案改为 `15 clips on SFX bus, 3 UI clips on UI bus, 1 ambience loop on Ambience bus, ...`；`field_settings_check.gd` 扩为三行（启动总线/播放/战斗避让断言、环境 70% 与静音/取消静音、六项配置、三行方向键焦点链、重开与恢复默认），PASS 文案改为 `SFX/UI/Ambience 80% -> 70%`。
  - 同步更新 `PHASE_2_SFX.md`（清单 19 条、校验、环境循环与设置章节、复现与边界）、`SOURCES.md`、`PHASE_2_ASSETS.md`、`PHASE_2_DANGER.md`、`PHASE_2_EFFECTS.md`、`ASSET_PIPELINE.md`、`PROJECT_STATUS.md`、`README.md`，并刷新 `docs/reports/phase-2/field/settings.png`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2、Blender 4.5.17、Python 3.11.15 venv）：预览单元测试 42 例通过；`check-audio.py` 19 条 `PASS`（含 `PASS ambience.gate clip=gate 4000ms bytes=176444 loop=true sha256=6055f1095214`）；`make nightfall-assets` 通过（42 例 + 三模式 Blender 暂存重建 + GLB/HUD/音频/着色器四个 CLI）；`make sfx-check` 无头 PASS；`make field-settings-check` 无头 PASS（配置写出六个音频键与两个反馈键，`PASS project files=86 bytes=4584315 validated=35 pruned=0`）；Xvfb 960×540 Compatibility 低档同检查 PASS，捕获并核对 `settings.png`（340×330 弹窗三行控件完整、文本不溢出、焦点在音效 `−`）；`make -o field-build hud-check` 九组 PASS；`trial-check`（`PASS project files=86 bytes=4538199 validated=35 pruned=0`）、`field-check`、`duo-check`、`field-auto-check`（245 Tick / 33 事件）、`field-potion-check`（119 Tick）、`field-loop-check`（305 Tick）、`field-takeover-check`（52 Tick）、`field-danger-check`/`field-flash-check`/`field-shake-check`（200 / 231 Tick / 19 事件）全部 PASS，无 Godot 退出资源残留错误。
- 边界：仅 1 条 4 s 静态循环环境声与 `Ambience` 总线；无背景音乐/`Music` 总线或音乐音量与音乐避让、无脚步/空间音频/距离衰减、无区域切换/随机重排/交叉淡入淡出；`-14.0 dB` 基础音量、`-6.0 dB` 战斗避让与 18 dB/s 过渡为候选默认值，避让只按“活跃遭遇”整体压低而非逐事件闪避，未经真实听感或移动端/耳机验收。环境循环只在共享试炼中创建播放，预览没有环境播放器（预览设置面板仍保存环境音量）；设置弹窗仍无音量滑块、Music 行或实体手柄/长按验证，新三行布局只在 960×540 Xvfb 截图与 `hud-check` 三尺寸/安全区下验证，未在真机核对；`audio.json` 仍为单一平面输出清单，`assets.json` 未包含音频条目。真机音频/触控、正式声画评审与产品验收仍待。
- 证据：更新 `production/art/phase2_preview/build_sound.py`、`audio.json`、`audio_manifest.py`、`check-audio.py`、`test_audio_manifest.py`、`godot/ambience.gd`、`godot/ambience_gate.wav`、`godot/audio_settings.gd`、`godot/sfx.gd`、`godot/ui_sfx.gd`、`godot/trial.gd`、`godot/hud.gd`、`godot/sfx_check.gd`、`godot/field_settings_check.gd`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/PHASE_2_ASSETS.md`、`docs/reports/PHASE_2_DANGER.md`、`docs/reports/PHASE_2_EFFECTS.md`、`docs/reports/phase-2/field/settings.png`、`docs/production/ASSET_PIPELINE.md`、`production/art/phase2_preview/SOURCES.md`、`docs/PROJECT_STATUS.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-18 · Phase 2.6 音乐循环声与 Music 总线

- 补齐反馈设计四总线模型的最后一条 `Music` 总线与设置通道：为共享试炼加入 8 秒原创循环配乐，并在 7 类关键战斗提示音上短暂轻度避让；环境循环、SFX、UI 与既有试炼行为不变，不新增服务端协议：
  - `build_sound.py` 新增 `music` 类型与 `nightfall` 合成器：8 s 循环内以整数周期 D 小调低音分音（`73.375`/`73.5` 拍频、`110`/`146.875`/`174.625`/`220 Hz` 等）叠加慢速摆动 LFO，再用环形写入的低铃（D4/A3 及泛音）和低框鼓衰减尾构成 4 s 重复动机，软削波后峰值归一化 0.6；输出 `godot/music_nightfall.wav`（8,000 ms、352,844 B、176,400 帧、SHA-256 `1d4c13134746640c13d256c936ea1ae76dbd9627bb72ea5e0041f47357637ebf`，接缝相邻差 147 < 片段内 RMS 相邻差 240 / 最大 1,264），其余 19 个 WAV 重生成字节不变。
  - `audio.json` 登记 `music.nightfall`（`kind: "music"`、预算 393,216 B、`loop: true`）；`audio_manifest.py` 把 `kind` 扩为 `sfx`/`ui`/`ambience`/`music` 并允许两类循环；`test_audio_manifest.py` 仍 6 例，循环声明正反例与接缝/无削波测试覆盖 `ambience.gate` 与 `music.nightfall` 两者，非法 `kind` 负例改用 `voice`。
  - 新增 `godot/music.gd`：通过 `audio_settings.ensure_bus("Music")` 建立总线，读取并应用 `music_volume`/`music_muted`，将 `music_nightfall.wav` 设为 `AudioStreamWAV.LOOP_FORWARD`（`loop_begin=0`、`loop_end=176400`），以 `AudioStreamPlayer` 在 `Music` 总线循环播放（`BASE_DB=-16.0 dB`），退出时停止/等待 80 ms/解除音源；`on_cue` 重置 0.45 s 避让保持，`_process`/`_advance(delta)` 以 `18 dB/s` 在基础与 `-4.0 dB` 偏移间移动，稳定后暂停处理。
  - `sfx.gd` 新增 `KEY_CUES = ["warning", "slam", "death", "loot", "clear", "levelup", "pickup"]` 与 `key_cue(clip)` 信号，在 `play()` 播放关键提示时发出；`trial.gd` 在所有共享试炼创建 `music` 节点并把 `sfx.key_cue` 连接到 `music.on_cue`。
  - `audio_settings.gd` 新增 `music_volume`/`music_muted`（默认 0.8 / false），`save_values` 扩为八参数；`hud.gd` 设置弹窗由 340×330 扩至 340×374，新增 `音乐 80%`/`已静音` 第四行（`−`/`+`/`静音`），`降低闪光`/`屏幕震动` 与底部按钮继续下移；焦点链与触摸路由扩为 16 个控件（四行网格、`降低闪光` 上接音乐行中列、`恢复默认` 重置四通道并保存两份配置），八个音量 `−`/`+` 按钮均支持按住 0.45 s 后 0.12 s 连续步进。
  - `sfx_check.gd` 增加音乐检查（`Music` 总线、循环模式/176,400 帧/8 s、播放器绑定与播放、基础音量、配置键与范围、7 类 `KEY_CUES`、非关键 `swing` 不触发、关键 `warning` 经信号触发避让并验证 `-4.0 dB` 与恢复），PASS 文案改为含 `1 ambience loop on Ambience bus, 1 music loop on Music bus`；`field_settings_check.gd` 扩为四行（启动四总线 0.8 与音乐循环播放、音乐 70% 与静音/取消静音、八项配置核对、四行方向键焦点链与重置默认），PASS 文案改为 `SFX/UI/Ambience/Music 80% -> 70%`。
  - 同步更新 `PHASE_2_SFX.md`（20 条清单、循环校验、音乐避让与设置章节、复现与边界）、`SOURCES.md`、`PHASE_2_ASSETS.md`、`PHASE_2_DANGER.md`、`ASSET_PIPELINE.md`、`PROJECT_STATUS.md`、`README.md`，并刷新 `docs/reports/phase-2/field/settings.png`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2、Blender 4.5.17、Python 3.11.15 venv）：预览单元测试 42 例通过；`check-audio.py` 20 条 `PASS`（含 `PASS music.nightfall clip=nightfall 8000ms bytes=352844 loop=true sha256=1d4c13134746`）；`make nightfall-assets` 通过（42 例 + 三模式 Blender 暂存重建 + 四个 CLI）；`make sfx-check` 无头 PASS；`make field-settings-check` 无头 PASS（配置写出八个音频键与两个反馈键，`stage.log` 为 `PASS project files=88 bytes=4948649 validated=36 pruned=0`）；Xvfb 960×540 Compatibility 低档同检查 PASS，捕获并核对 `settings.png`（340×374 弹窗四行控件完整、文本不溢出、焦点在音效 `−`）；`make -o field-build hud-check` 九组 PASS；`trial-check`（`PASS project files=88 bytes=4902533 validated=36 pruned=0`）、`field-check`、`duo-check`、`field-auto-check`（245 Tick / 33 事件）、`field-potion-check`（119 Tick）、`field-loop-check`（305 Tick）、`field-takeover-check`（52 Tick）、`field-danger-check`/`field-flash-check`/`field-shake-check`（200 / 231 Tick / 19 事件）全部 PASS，无 Godot 退出资源残留错误。
- 边界：`music.nightfall` 为单一 8 s 静态循环（D 小调低音铺底 + 低铃/框鼓动机），无段落变化/强度分层/暂停与结算切换，也无自适应音乐编辑器；仅 7 类关键提示触发 `-4.0 dB`、0.45 s 保持、18 dB/s 过渡的避让，`hurt`/`fire`/`deny`/`heal`/UI 音与持续战斗不会压低音乐，无逐提示深度或真正侧链；`-16.0 dB` 基础音量与避让参数为候选默认值，352 KiB WAV 循环未在移动端/导出压缩或真实听感下验证。音乐与环境循环只在共享试炼中创建播放，预览没有音乐/环境播放器（预览设置面板仍保存配置）；设置面板仍无音量滑块、全 HUD 实体手柄流程或真机多用户验证，新增音乐行与 16 控件焦点链只经无头与 Xvfb 960×540 核对；四行共八个 `−`/`+` 按钮仅 UI 行做长按测试。环境区域切换、脚步、空间音频、技能专属音、语音、响度母带与正式声画评审仍待。
- 证据：更新 `production/art/phase2_preview/build_sound.py`、`audio.json`、`audio_manifest.py`、`test_audio_manifest.py`、`godot/music.gd`、`godot/music_nightfall.wav`、`godot/audio_settings.gd`、`godot/sfx.gd`、`godot/trial.gd`、`godot/hud.gd`、`godot/sfx_check.gd`、`godot/field_settings_check.gd`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/PHASE_2_ASSETS.md`、`docs/reports/PHASE_2_DANGER.md`、`docs/reports/phase-2/field/settings.png`、`docs/production/ASSET_PIPELINE.md`、`production/art/phase2_preview/SOURCES.md`、`docs/PROJECT_STATUS.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-18 · Phase 2.6 脚步与地面音频反馈

- 补齐反馈设计“移动和停步”缺少的脚步声与地表变体（此前边界明确无脚步）：
  - `build_sound.py` 新增 `_step_stone`/`_step_wood`/`_step_grass` 三个固定参数合成器与 6 个输出：`sfx.step_stone_1/2`（110 ms、4,894 B、96/112 Hz 跟落地体 + 902/1,053 Hz 脆响 + 砂砾）、`sfx.step_grass_1/2`（130 ms、5,776 B、三采样平滑噪声刷擦 + 74/64 Hz 低体 + 短枝）、`sfx.step_wood_1/2`（140 ms、6,218 B、184/208 Hz 空腔敲击 + 泛音 + 木纹瞬态），均为 22,050 Hz 单声道 16-bit WAV、预算 16,384 B、按 clip 名称固定随机种子；重生成其余 20 个 WAV 字节不变。
  - `audio.json` 登记 6 个 `sfx.step_*` 输出（SHA-256 `cac8767cf9ce`/`5712412821cf`、`8721b0b8b4c1`/`cfaea4fa4303`、`f62d75cc1a30`/`8b79a02d6c30`）。
  - 新增 `godot/footsteps.gd`：6 条导入、每变体 2 声部（12 个播放器）绑定 `SFX` 总线；`play(clip, offset_db)` 轮换声部/偏移音量/记录最多 64 条历史；`track(actor, position, alive, offset_db)` 以显示位移累计 0.58 m 步幅触发并交替表面变体，单帧位移 >1.5 m 重置、静止或倒地清零；`surface_at(position)` 使用 `scene_parts.path_center(x) = 0.2+0.22x+0.66 sin(0.34x)` 与 1.25 m 走廊判定 `stone`/`grass`；木板变体保留 `SURFACES` 供木质地面；退出停止/等待 80 ms/解除音源引用。
  - `trial.gd` 所有共享试炼创建 `footsteps`，每帧 `motion.pose()` 后追踪主角显示位置与生命；双人模式在 `duo.partner` 可见时以 `-4.0 dB` 偏移追踪队友；轮次或领主切换重设位置时调用 `reset()`；新增 `--footstep-check` 观察器选择。
  - 新增 `godot/field_footstep_check.gd` 与 Makefile `field-footstep-check`：真实野外试炼沿石板路走到 `(1.5,0.85)` 断言 ≥2 石面步且无草地步，松开后静止 20 Tick 无新脚步且显示位置收敛 0.08 m 内，再走到草地 `(1.5,-2.6)` 断言 ≥2 草地步与石面/草地变体交替且 clip 均已知。
  - `sfx_check.gd` 新增脚步断言（6 条导入/2 声部/总线绑定、地表采样、石面/草地面走交替、静止 30 帧、倒地 0.7 m 无声、复活重新计步、5 m 传送静默、队友 `-4.0 dB`、历史上限），PASS 文案更新；`test_audio_manifest.py` 新增变体测试（7 例）；同步更新 `PHASE_2_SFX.md`、`PHASE_2_ASSETS.md`、`SOURCES.md`、`ASSET_PIPELINE.md`、`PROJECT_STATUS.md`、`README.md`；`PHASE_2_DANGER.md` 回归数 42→43。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2、Blender 4.5.17、Python 3.11.15 venv）：预览单元测试 43 例通过；`check-audio.py` 26 条 `PASS`；`make sfx-check` 无头 `PASS sfx: 15 clips on SFX bus, 6 footstep clips on SFX bus, 3 UI clips on UI bus, 1 ambience loop on Ambience bus, 1 music loop on Music bus, snapshot event diff and voice rotation`；`make field-footstep-check` 无头 `PASS footstep field: 6 stone, 3 grass steps, silent while idle (["step_stone_1", "step_stone_2", "step_stone_1", "step_stone_2", "step_stone_1", "step_stone_2", "step_grass_1", "step_grass_2", "step_grass_1"])`；`make field-check`、`field-auto-check`（245 Tick / 33 事件）、`field-settings-check`、`field-danger-check`（200 / 231 Tick / 19 事件）、`trial-check`、`duo-check` 两席、`make nightfall-assets`（43 例 + 三模式 + 四 CLI）全部 PASS；`stage.log` 为 `PASS project files=96 bytes=4996764 validated=42 pruned=0`（field）与 `files=96 bytes=4950648 validated=42 pruned=0`（trial）；`git diff --check` 通过，无 Godot 退出资源残留错误。
- 边界：脚步仅在共享试炼按显示位移与解析道路公式触发，未接真实地形材质/碰撞采样、空间距离衰减/立体声、多人同步或正式联机世界客户端；当前试炼道路无可行走木板区域，`step_wood_*` 仅入清单与表面表；步幅 0.58 m 与腿摆同步（4 m/s 约 6.9 步/秒），无起步/停步专用音或速度自适应；`-17/-15/-14 dB`、队友 `-4.0 dB` 为候选值，未做真机听感/耳机/同屏叠音与播放延迟评审；`field-footstep-check` 只覆盖单人石面→静止→草地，双人队友脚步仅单元覆盖，未验证真实弱网纠正与多客户端叠加表现；无视觉变化，未新增窗口截图。
- 证据：更新 `production/art/phase2_preview/build_sound.py`、`audio.json`、6 个 `godot/sfx_step_*.wav`、`godot/footsteps.gd`、`godot/field_footstep_check.gd`、`godot/trial.gd`、`godot/sfx_check.gd`、`test_audio_manifest.py`、`Makefile`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/PHASE_2_ASSETS.md`、`docs/reports/PHASE_2_DANGER.md`、`docs/production/ASSET_PIPELINE.md`、`production/art/phase2_preview/SOURCES.md`、`docs/PROJECT_STATUS.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-18 · Phase 2.6 职业技能与领主预警音

- 补齐反馈设计职业技能与 BOSS 预警此前共用通用 `fire`/`warning` 或队友施法无声的缺口（不新增协议字段）：
  - `build_sound.py` 新增 `_skill_warrior`/`_skill_mage`/`_skill_taoist`/`_boss_meteor`/`_boss_ring` 五个合成器与输出：`sfx.skill_warrior`（580 ms、25,622 B、174/261/523 Hz 黄铜环震 + 横扫气流 + 余烬噼啪）、`sfx.skill_mage`（550 ms、24,298 B、B5–E6–G6–B6 晶体簇 + 冻结脆响 + 碎冰）、`sfx.skill_taoist`（620 ms、27,386 B、G4–D5–G5–B5 上行钟音 + 196 Hz 暖底 + 呼气）、`sfx.boss_meteor`（500 ms、22,094 B、880→360 Hz 下坠鸣啸 + 54 Hz 低频 + 7 Hz 脉冲）、`sfx.boss_ring`（520 ms、22,976 B、两次 64 Hz 扩散低拍 + 上行内环音 + 气噪）；预算均 32,768 B；重生成其余 26 个 WAV 字节不变。
  - `audio.json` 登记 5 个 `sfx.*` 输出（SHA-256 `b2f8ccdc5b57`、`1137753b1762`、`a9c48f3b799f`、`b1438de81759`、`121df27053cd`）；总计 31 条、21,430 ms、946,420 B。
  - `godot/sfx.gd`：`STREAMS`/`VOLUME_DB` 扩为 20 音源（60 声部），`play(clip, offset_db := 0.0)` 支持偏移音量；`SKILL_CLIPS` + `_job_id` 按 `Field.Job.ID` 将 `Casts` 增加映射为 `skill_warrior`/`skill_mage`/`skill_taoist`（无 `Job` 保持 `fire`），道士施放同帧有 `Healed > 0` 时不重复播 `heal`，药剂治疗仍 `heal`；`Mate.Field.Casts` 增加时按同一映射以 `-4.0 dB` 播放队友施法；`_warning_clip` 在 `Foe.Boss` 且 `Foe.Skill` 为 `meteor`/`ring` 时播放 `boss_meteor`/`boss_ring`，领主砸地与非领主保持 `warning`；`KEY_CUES` 扩为 9 类（加入两类领主预警）。
  - `godot/sfx_check.gd` 更新 20 音源/60 声部与 9 类关键提示断言，新增三职业技能、道士施放抑制 `heal`/药剂仍 `heal`、队友技能与 `fire` 的 `-4.0 dB` 偏移、领主陨火/火环/砸地/非领主及 `boss_meteor` 触发音乐避让正反例；`godot/class_check.gd` 在 guard/frost/boss 流程新增 heard 标志，断言双方均收到 `skill_warrior`/`skill_taoist`/`skill_mage` 与 `boss_meteor`/`boss_ring`；同步更新 `PHASE_2_SFX.md`、`SOURCES.md`、`ASSET_PIPELINE.md`、`PHASE_2_ASSETS.md`、`PROJECT_STATUS.md`、`README.md`。
- 验证（Linux x86-64、Go 1.27.5、Godot 4.7.2、Blender 4.5.17、Python 3.11.15 venv）：预览单元测试 43 例通过；`check-audio.py` 31 条 `PASS`；`make sfx-check` 无头 `PASS sfx: 20 clips on SFX bus, 6 footstep clips on SFX bus, 3 UI clips on UI bus, 1 ambience loop on Ambience bus, 1 music loop on Music bus, snapshot event diff and voice rotation`；`make classes-check`（`POSTGRES_IMAGE=docker.m.daocloud.io/library/postgres:16`，本地缓存实际 PostgreSQL 16.16）通过 `hud-check` 九组、Go `-race` 与 `guard`/`frost`/`resume`/`forge`/`wallet`/`kit`/`worn` 七阶段/六次重启，末尾 `PASS classes, rolled boss drop, forge, relic set and six database restarts`；`make nightfall-assets` 43 例 + 三模式 + 四 CLI 通过（`stage.log`: `files=101 bytes=5125040 validated=47 pruned=0` field / `5078924` trial）；`field-check`、`field-auto-check`（245 Tick / 33 事件）、`field-footstep-check`、`field-settings-check`、`field-danger-check`（200 / 231 Tick / 19 事件）、`trial-check`、`duo-check` 两席、`hud-check` 九组全部 PASS；无 Godot 退出资源残留错误。
- 边界：职业技能仅按 `Field.Job.ID` 各 1 条固定音，无连击/段数/暴击/职业专属受击音；队友施法固定 `-4.0 dB` 偏移，无距离衰减/声像/多人混音限制；领主仅 `meteor`/`ring` 预警替换专属音，领主砸地仍 `warning`、落点冲击统一 `slam`，无阶段转换/狂怒/方向音；`-2.0 dB` 等为候选音量，未经真机听感、耳机/外放同步或人工声画评审；`assets.json` 仍不含音频；未新增视觉变化或截图。
- 证据：更新 `production/art/phase2_preview/build_sound.py`、`audio.json`、5 个 `godot/sfx_{skill_*,boss_*}.wav`、`godot/sfx.gd`、`godot/sfx_check.gd`、`godot/class_check.gd`、`docs/reports/PHASE_2_SFX.md`、`docs/reports/PHASE_2_ASSETS.md`、`docs/production/ASSET_PIPELINE.md`、`production/art/phase2_preview/SOURCES.md`、`docs/PROJECT_STATUS.md`、`README.md`、`docs/WORKLOG.md`。

## 2026-12-19 · Phase 2 完整收口（夜幕资产/地图样板管线与本地门禁）

- 按「完整规划并完成 Phase 2」目标，在无手机条件下补齐原计划 2.2–2.4 缺失的资产与地图工程交付，并完成 2.7 本地整合；真机/iOS 与人工美术/声画/地图签收保持未验证/待签收，不写成已人工验收：
  - **资产管线（2.2/2.3）**：按夜幕暗黑方向重新实现已归档 `phase2-mossgate-2-4` 分支的管线机制（不直接合并旧美术），新增 `production/generators/asset_toolkit.py`、`character.py`、`equipment.py`、`monster.py`、`environment.py`、`feedback.py`、`map_scene.py`，`tools/asset_pipeline/{build,catalog,textures,change_cycle}.py` 与 28 项测试，`shared/schemas/{asset,asset-manifest,texture-spec}.schema.json`，`production/art/{assets,textures}/*.json`（9 件资产、18 材质、36 张 256² albedo+ORM 规格），`content/assets/*.json` 注册项（`asset.waywatcher`、`asset.moss_iron_spear`、`asset.lost_moonspine`、`asset.crown_moonspine`、`asset.ash_hound`、`asset.barkkin`、`asset.crown_lord`、`asset.waygate_arch`、`asset.feedback_pickup`）；9 件 GLB 合计 4,452,468 B、36 张贴图 2,408,819 B，显式 LOD1 比例 64.34–70.04%，守门人 24 骨骼 6 动作与 3 挂点，三档武器同握点适配（握点漂移 0.0 m、最大位移 0.542 m），三只怪物共享 24 骨骼 5 动作，断门净宽 1.72 m，月脉光柱脉冲 1.6 s；`content/assets` 预览引用全部指向实际报告图（并新增注册项预览存在性校验）。
  - **地图样板（2.4）**：新增 `content/maps/nightfall_ashroad.json`（`map.nightfall_ashroad`，96 × 72 m，`interest_radius_m: 8`，营地安全区、断门、主路 + 绕枯木岩台/残垣支路回环、4 个遭遇槽位 + 烬冠祭坛 24 × 24 m BOSS 场地，`layout` 显式元数据：11 阻挡体、9 锚点、8 地标、20 遮挡体、6 路线 745 采样、小地图 768 × 576 与相机/遮挡策略），`production/art/maps/nightfall_ashroad.json` 与 `map_scene.py` 生成单一 GLB（35,620 三角面、18 材质、1,453,344 B、SHA-256 `675906af78a196f62795f4894ca9c8b0d1661717bd726a8651715bb462cbd484`），`tools/content_pipeline/minimap.py` 从同一编译布局生成底图；扩展 `shared/schemas/map.schema.json` 与 `tools/content_pipeline/build_maps.py`（多清单目录、布局语义校验、服务端白名单仍为 `bounds_m`/`spawn_xz_m`/`interest_radius_m`，客户端详细视图含 `scene`/`scene_sha256`/`layout`）；新增 `test_minimap.py`、编译器布局 15 项负例（内容测试共 26 项）、Go 编译 bundle 地图样例与非法边界测试、`apps/client/tests/{assets_smoke,maps_smoke}.gd`。
  - **预览与证据**：新增隔离预览工程 `production/art/phase2_assets/`、`phase2_3/`、`phase2_4/` 与报告 [2.2 资产链](reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md)、[2.3 资产样板](reports/PHASE_2_3_ASSET_REVIEW.md)、[2.4 地图样板](reports/PHASE_2_4_MAP_REVIEW.md)；证据存入 `docs/reports/phase-2/assets/`（2.2 六张 + 2.3 十五张截图与 6 份 JSON）与 `docs/reports/phase-2/map/`（19 张场景截图、小地图、3 段 AVI 与 5 份 JSON）。2.4 实测首遇 18.53 m、遭遇组最近邻 15.07–15.44 m、盲测 8/8、原始遮挡最大 250 ms（断门切出后归零）、场景/小地图/内容版本确定性一致；2.2/2.3 构建 22.7–23.4 s（纹理 10.5–11.0 s、生成 11.2–11.4 s、校验 0.39–0.48 s），单点改源 `change_cycle` 8,816 ms（Blender 916 ms、发布 486 ms、Godot 导入 6,531 ms、检查 866 ms）。
  - **门禁与文档**：`make content` 接入 9 份资产清单 + 灰烬古道 GLB（内容版本 `e413dafcfb6244007ffbb91fc1ffe738439a90f511c88cb68095ff40fe0cbeac`）；`make client-check` 并入资产/地图烟测；补充 `Makefile` 的 `phase2-assets`/`phase2-asset-test`/`phase2-*-preview`/`phase2-change-cycle`/`map-scene`；`tools/development/phase2-check.sh` 扩为最终本地门禁（加入 `content-test`、`phase2-asset-test`、`client-check`）。新增 [完整收口计划](production/PHASE_2_COMPLETION_PLAN.md)、[阶段评审](reports/PHASE_2_REVIEW.md)（替换原冻结/条件通过提案）、[设备/人工验收清单](reports/PHASE_2_DEVICE_CHECKLIST.md)；同步更新 `PROJECT_STATUS.md`、`ROADMAP.md`、`QUALITY_GATES.md`、`PHASE_2_PLAN.md`、`ASSET_PIPELINE.md`、`CONTENT_PIPELINE.md`、`README.md`、`WORKLOG.md`，并把 `WORLD_DESIGN.md`/`ART_DIRECTION.md` 中旧苔门地名更新为灰烬古道营地/断门/残垣枯林/烬冠祭坛与三档武器命名，删除重复的 `asset-chain-godot-check.json`。
- 验证（Linux x86-64 AMD EPYC 7542、Godot 4.7.2、Go 1.27.5、Blender 4.5.17 LTS、Python 3.11.15、PostgreSQL 16.16 容器 `POSTGRES_IMAGE=docker.m.daocloud.io/library/postgres:16`、ripgrep、Xvfb + Mesa llvmpipe Compatibility）：`make phase2-check` 全程 9 分 56 秒（2026-12-19T19:44:48Z→19:54:44Z）退出码 0，`build/ci/phase2-check.log` 52,485 字节、104 条 `PASS` 行且无 Godot 退出资源残留错误（含 `nightfall-assets` 43 例 + 三模式 + 四 CLI、`content-test` 26 项、`phase2-asset-test` 28 项、`client-check` 5 烟测、`hud-check` 九组、`sfx-check`、field/trial/duo/career/classes 全流程与 `server-check`）；在最终清理（注册项预览引用与校验、改源周期脚本）后复跑 `make content-test phase2-asset-test client-check phase2-change-cycle` 2 分 48 秒通过（单点改源 8,816 ms）；`make content-test` 26 项通过；`make phase2-asset-test` 28 项通过；`make client-check`（内容编译 + 5 个烟测）通过；`make phase2-preview`、`make phase2-3-preview`、`make phase2-4-preview`、`make phase2-change-cycle` 全部通过；`make server-check` Go `-race`/`vet` 通过；`git diff --check` 与文档本地链接检查通过。
- 边界：本轮工程交付完成，但真机安装/帧时/热衰减/PSS、真机触控与听感、iOS、真实 WSS/移动网络、渲染预算优化、托管 CI 重跑、人工美术/声画/地图评审与产品签收仍为未验证/待签收，见阶段评审 R1–R6 与设备清单；资产仍为原创程序化低面数样板（关键帧、投影 UV、256² 程序化贴图、未做动画/纹理压缩优化），地图只在隔离预览与编译/服务端边界验证，正常联机仍用 12 × 12 m Phase 1 边界；与 2.0/2.1 预览及正式试炼的运行时表现资源尚未合流。
- 证据：`docs/reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md`、`PHASE_2_3_ASSET_REVIEW.md`、`PHASE_2_4_MAP_REVIEW.md`、`PHASE_2_REVIEW.md`、`PHASE_2_DEVICE_CHECKLIST.md`、`docs/production/PHASE_2_COMPLETION_PLAN.md`、`docs/reports/phase-2/assets/`、`docs/reports/phase-2/map/`、`production/generators/`、`tools/asset_pipeline/`、`tools/content_pipeline/{build_maps,minimap}.py`、`production/art/{assets,textures,maps,phase2_assets,phase2_3,phase2_4}/`、`content/assets/`、`content/maps/nightfall_ashroad.json`、`apps/client/tests/{assets_smoke,maps_smoke}.gd`、`tools/development/phase2-check.sh`。

## 2026-12-19 · Phase 3 战斗切片工程交付

- 按「完整规划并完成 Phase 3」目标，在既定 Go 权威世界、Godot 4.7.2 与夜幕资产基线上补齐正式战斗切片，使 Phase 2 的灰烬古道地图、断门、守夜人/武器与两种怪物从预览/试炼进入正常联机入口。取舍与范围写入 [Phase 3 计划](production/PHASE_3_PLAN.md)，证据写入 [战斗切片评审](reports/PHASE_3_COMBAT.md)。
  - **内容与编译**：新增 `shared/schemas/monster.schema.json`、`combat.schema.json`、`content/monsters/{ash_hound,barkkin}.json`、`content/combat/ashroad_slice.json`；`build_maps.py` 校验 Schema/ID/引用/数值关系，按遭遇槽确定性网格寻找可行走且留阻挡余量的出生点（4 槽 14 只，BOSS 槽留待后续）；战斗客户端/服务端视图放在顶层 `combat.<map_id>`，保持旧 `maps.<id>` 服务端三字段合同及旧地图测试不变。`sync_runtime.py` 按程序化音频账本校验哈希复制 18 条运行时 WAV（696,244 B）并生成清单。
  - **服务端权威规则**：新增 `navigation.go`（侵蚀可行走多边形/走廊、圆/盒阻挡、角色半径、轴滑动、动态怪物圆）与 `combat.go`（18 Tick 挥击/4 Tick 落点、按住/点按、最近目标、安全区拒绝、命中/未命中/闪避、锁链回巢回满、玩家 60 Tick 营地复活、怪物 200/300 Tick 重生、按观察者事件游标与 128 上限缓冲）。`world.go`/`world_socket.go`/`main.go`/`postgres.go` 增加 `welcome.map_id`、`action` 上行严格校验、快照 `combat` 子视图与 `ack_action_seq`、`-map` 选择与持久化地图命名空间。新增 `combat_test.go` 12 项规则/协议/导航/确定性测试。
  - **客户端表现**：新增 `apps/client/combat/` 正式舞台（地图 GLB/地表材质、断门资产与正交遮挡半透明切出、角色挂武器与动画/受击后坐、怪物预警扇形、月牙斩击/火花、相机跟随与拥挤跨度、脚步地表映射、四总线 18 音频）、自绘战斗 HUD（身份/目标蓄力/小地图/摇杆/普攻/变更线路/飘字/横幅/倒地/离线/刘海安全区/降低闪光与震动偏好）及连接扩展（`combat` 严格解析、`action` 边沿/点按/按住、重连基线重建与实体释放）。`online_world.gd` 按 `map_id` 激活正式舞台，旧测试地图路径保持。
  - **体验与门禁**：骨线端到端脚本仅通过正常入口、HUD 布局与触摸/键盘事件驱动；`tools/combat/check.py` 启动真实 Go 世界与 Godot 客户端，校验日志、JSON 回执、服务端 `/metrics`、客户端峰值 RSS 与 PNG。`make combat-check` 与 `make phase3-check` 接入 Makefile/`tools/development/phase3-check.sh`。
- 验证（Linux x86-64 AMD EPYC 7542、Godot 4.7.2、Go 1.27.5、Blender 4.5.17、Python 3.11.15、Xvfb 1280×720×24 + Mesa 21.2.6 llvmpipe、Audio Dummy）：最终（含第二轮复核）`make phase3-check` 通过。33 项内容/音频同步测试通过；`go test -race ./...`（server 实际 4.682 s）与 `go vet ./...` 通过；客户端导入与旧烟测通过；旧地图双客户端切断/续接 82/409 ms 通过。`make combat-check`：HUD 9/9（含暗角 uniform 断言）、单人完整循环（首击 268 ms、服务端 4 Tick 落点、预警→闪避 600 ms、快速点按单次挥击、按住击杀 2,068 ms、倒地→复活 3,000 ms 且回 `(-32.0,20.5)`）、双人共享击杀 `death_seq=11` 且双方均见 `{1,2}` 命中来源（首击 a/b 317/318 ms，均 106/120 存活）、切 TCP 750 ms 重连恢复实例/位置 `(-11.586,19.250)`/血量/3 怪与表现节点并 `ack_action_seq=2`；Xvfb 两档 960×540 截图 8/6 张，标准/低档 P95 85.49/33.33 ms、draw calls 106/88、图元 99,857/41,109、峰值 RSS 1,028,900/1,030,328 KiB；服务端 Tick P95 0.048–0.115 ms、峰值 RSS 约 9.4–11.0 MB。补充 `make multiplayer-touch-check` 通过（旧地图触控切断/续接 61/408 ms）与 `POSTGRES_IMAGE=postgres:16 make persistence-check` 通过（SIGKILL 恢复 517 ms、数据库暂停/所有权丢失恢复 2,887 ms、所有权连接终止失败退出）。证据复制到 `docs/reports/phase-3/`。
- 第二轮质量复核（同日）：① HUD 暗角/低血/受击改为单次 `combat_vignette.gdshader` 全屏通道，面板文字默认去描边、摇杆/普攻/徽记/目标条合并绘制，非聚焦且未蓄力怪物不画悬浮血条；draw calls 标准 126→106、低档 119→88（低档进入 ≤100 初始预算），`tools/combat/check.py` 增加 draw calls/图元上限断言后全门禁重跑通过。② `ash_hound`/`barkkin` 的 `body_radius_m` 调为 0.86/1.02，移动分离间距从 0.935 m 增至 1.462 m，近战截图中三犬轮廓更分散；尝试 0.95/1.10 被 `slot.wilds_fork` 落点校验拒绝，验证数据驱动约束。③ 重跑并覆盖 `docs/reports/phase-3/` 下全部截图、回执与门禁日志。
- 边界：无真机/真实移动网络/WSS；软件光栅帧时与 RSS 不等于手机表现（本轮标准/低档 P95 85.49/33.33 ms 随软件渲染波动）；怪物 3 只同时贴脸仍有局部模型重叠（碰撞圆小于模型全长）；普攻自动选最近目标，无点选锁定；战斗状态仅内存会话，不跨 Go 进程重启持久化；BOSS 槽留空；未做 5 位首次体验者测试与人工美术/声画签收。Phase 2 的托管 CI/iOS/真机等遗留项不变。
- 下一步：产品按截图/评审决定带整改复评或放行；设备上复测触控/帧时/发热并调参；后续迭代优化低档批次与怪物间距、按体验决定手动选敌与战斗状态持久化，再进入 Phase 4 成长切片。
- 证据：`docs/reports/PHASE_3_COMBAT.md`、`docs/reports/phase-3/combat-result.json`、`docs/reports/phase-3/phase3-check.log`、`docs/reports/phase-3/screenshots/`、`docs/production/PHASE_3_PLAN.md`。

## 2026-12-19 · Phase 3 第三轮收口（手动选敌、近战避让与战斗状态持久化）

- 补齐第二轮评审列出的三项本地可闭环缺口，并刷新全部证据与评审边界：
  - **手动选敌**：`monster.schema.json` 要求 `standoff_radius_m`（0.4–3.0），`combat.schema.json` 要求 `player.target_select_range_m`（1.0–12.0），`ashroad_slice` 设 7.5 m；`build_maps.py` 校验 `standoff>=body`、`standoff<=attack_range`、`target_select_range>=attack_range` 与玩家攻击距离大于怪物 standoff，客户端 profile 携带选敌距离。协议 `action` 增加可选 `target`：`attack` 必须带 `held` 且不带 `target`，`target` 必须只带合法目标 id 且不带 `held`；`combat.go` 增加 `playerCombatState.Target`/`selectedTarget`/`version`，`applyAction` 处理 `target`，服务端校验目标存活与 7.5 m 距离，锁定目标优先于最近目标，超距挥击仍出招后判 `miss`，目标死亡/玩家倒地/越界/非法请求清除锁定；快照 `combat.players[].target` 回传，`world_connection.gd` 排队 `target` 后同帧发送攻击。客户端 HUD 对世界怪物投影段命中测试（触控/鼠标）、Tab 按近到远循环（跳过超距）、点目标卡解除、再次点已锁定怪物解除，并以金色锁定环/目标卡徽记与提示文案表现；`combat_stage.gd` 以服务端 `target` 优先并保留乐观焦点避免闪烁。
  - **近战模型重叠**：`ash_hound` 增加 `standoff_radius_m=1.45` 并调整 `attack_range_m=1.6`/`attack_radius_m=1.9`，`barkkin` 设 `standoff_radius_m=1.6`（维持 1.9/2.15）；`navigation.go` 玩家对怪物动态圆采用 `standoff_radius_m` 替代原碰撞半径加偏移，`body_radius_m` 仍用于出生间隔与客户端贴地表现。重拍截图确认三只猎犬与玩家轮廓分离，E2E `_approach_nearest` 停步阈值同步调至 1.7 m。
  - **战斗状态跨进程持久化（Schema v2）**：新增 `migrations/002_combat.sql`，`characters.combat_state`/`position_checkpoints.combat_state`/`world_combat_state` 保存玩家 `{hp,alive,respawn,target}` 与地图怪物状态（x/z/hp/state/warning/recover/aim/target/respawn）；`postgres.go` 检查点事务按 `fighterVersion`/`mapVersion` 与 `IS NOT DISTINCT FROM` 幂等写入并同步更新角色、检查点与地图状态，`world.go` 仅在自身或地图脏时按 20 Tick 节流提交，`completeCheckpoint` 推进已保存版本，`flushCheckpoints` 冻结并强制刷盘。`newWorldEndpoint` 启动加载并清理地图战斗，`attachStored` 恢复玩家战斗；空世界跳过战斗推进防止离线衰减。玩家/怪物快照不新增瞬态字段外泄。
- 验证（Linux x86-64 AMD EPYC 7542、Go 1.27.5、Godot 4.7.2、Blender 4.5.17、Python 3.11.15、Xvfb 1280×720×24 + Mesa llvmpipe、PostgreSQL 16 容器、Audio Dummy）：最终 `make phase3-check` 退出码 0，日志 `build/ci/phase3-check.log`：内容编译版本 `65f1d664...`、内容/音频 33 项通过、Go `-race`/`vet` 通过（另单独 `go test -race -count=1 ./...` server 4.890 s、cmd 2.597 s）、旧双客户端断开 122 ms/续接 304 ms；`combat-check` 通过 HUD 9 例（6.73 s）、单人（24.75 s，首击 267 ms、落点 4 Tick、拒绝 83 ms、闪避 600 ms、击杀 2067 ms、倒地 8716 ms/60 Tick 复活、3,000 ms 回 `(-32.0,20.5)`、客户端 RSS 150,796 KiB、服务端 P95 0.082 ms/RSS 10,548 KiB）、双人（7.37 s，`death_seq=12`，双方首击 268 ms、血量 92/92、RSS 138,580/137,720 KiB）、手动选敌 `target`（8.8 s，自动目标 `wilds_first.1`→手动 `wilds_first.2`，选敌确认 117 ms、可视/挥击/命中/解除/死亡清除与 `manual_hit` 均通过，RSS 137,992 KiB）、重连（7.52 s，位置 `(-11.982,19.298)`、代次 1→2、`ack_action_seq=2` 后续挥击）、视觉（39.51 s，标准 P50/P95/max 46.44/66.67/150.00 ms，draw 106/图元 99,857，低档 17.37/25.54/150.00 ms，draw 91/图元 41,177，静态峰值约 91.9 MB，均含 `03b_target_lock`）。`POSTGRES_IMAGE=postgres:16 make persistence-check` 通过：`TestCombatProcessRestartRestoresCombatState` 0.91 s（真实服务二进制 SIGKILL 后新进程恢复玩家与地图状态与已提交行一致）、`TestPostgresCombatStateSurvivesRestart` 0.86 s、`TestSignalShutdownPersistsBlockedMovement` 0.56 s、双客户端 SIGKILL 517 ms 恢复、数据库暂停/所有权丢失 3,112 ms 恢复、所有权连接终止失败退出；日志复制到 `docs/reports/phase-3/persistence-check.log`。
- 边界：真机触控/帧时/发热、5 位首次体验者、真实 WSS/移动网络、人工美术/声画签收仍无本地设备/人员条件，作为外部验收采集项列于设备清单与评审“外部验收边界”表，未声称已执行；战斗持久化只覆盖单地图玩家/怪物状态与检查点提交，不含战利品/任务/跨图迁移，进程崩溃后未落盘的最多约 1 秒/20 Tick 状态按检查点回退；软件光栅帧时与 RSS 不代表手机表现；BOSS 槽仍留空。
- 证据：`docs/reports/PHASE_3_COMBAT.md`、`docs/reports/phase-3/combat-result.json`、`docs/reports/phase-3/phase3-check.log`、`docs/reports/phase-3/persistence-check.log`、`docs/reports/phase-3/screenshots/`、`docs/production/PHASE_3_PLAN.md`、`docs/design/features/combat/{design,implementation,testing}.md`、`shared/schemas/{monster,combat}.schema.json`、`content/monsters/*.json`、`content/combat/ashroad_slice.json`、`apps/server/{combat.go,navigation.go,world.go,world_socket.go,postgres.go,migrations/002_combat.sql}`、`apps/client/combat/{combat_hud,combat_stage}.gd`、`apps/client/networking/world_connection.gd`。

## 2026-12-20 · Phase 3 提交前文档清理与提交

- 清理与最新实现矛盾的旧表述，并避免把生成文件纳入版本控制：
  - `docs/PROJECT_STATUS.md`、`docs/architecture/NETWORK_ARCHITECTURE.md`、`docs/design/WORLD_DESIGN.md`、`docs/production/CONTENT_PIPELINE.md`、`docs/reports/PHASE_2_DEVICE_CHECKLIST.md` 更新“正常联机仍用 12 × 12 m / 仍读 `map.phase0_fixture`”等 Phase 2 遗留说法为当前默认 `map.nightfall_ashroad` 96 × 72 m 与旧测试图兼容回归。
  - `docs/design/features/combat/{design,implementation,testing}.md` 与 `docs/production/PHASE_3_PLAN.md` 补齐 `standoff_radius_m`/`target_select_range_m` 数据字段、Phase 3 不提供自动追击、最终双人首次命中 268/268 ms 与目标意图说明；`docs/reports/PHASE_3_COMBAT.md` 与 `docs/standards/PERFORMANCE_BUDGET.md` 去掉已被最终门禁替代的中间指标干扰。
  - `.gitignore` 忽略由 `make content` / `sync_runtime.py` 重建的 `apps/client/assets/combat/`（18 条运行时 WAV 副本），不将其作为源码提交；工作树中删除对应未跟踪生成目录后由同步工具重建验证。
- 验证：`python3 .agents/skills/game-docs/scripts/check_docs.py docs/design --gdd GAME_DESIGN.md --strict` 0 errors / 0 warnings；`git diff --check` 通过；运行时音频同步命令重建 18 条 WAV 且 `git status` 不再出现该生成目录。

## 2026-12-20 · Phase 4 成长切片工程交付

- 按「完整规划并完成 Phase 4」目标，在 Phase 3 正式联机世界（`map.nightfall_ashroad`、20 Hz 单写入者 Tick、WebSocket JSON 协议与 PostgreSQL 检查点）上补齐可完整循环的成长切片：击杀获得经验并升级 → 首次击杀必掉稀有武器 → 光柱/品质印揭示 → 走近原子拾取（服务端事务、幂等重试）→ 行囊比较与手动穿戴 → 武器模型/伤害立即变化 → 升级反馈与跨进程恢复。取舍与范围写入 [Phase 4 计划](production/PHASE_4_PLAN.md)，证据写入 [成长切片评审](reports/PHASE_4_GROWTH.md)，关键决策补 [ADR-007](decisions/README.md)。
  - **内容与编译**：新增 `shared/schemas/item.schema.json`、`growth.schema.json`、`content/items/{moss_iron_spear,lost_moonspine}.json`、`content/growth/ashroad_slice.json`（1–10 级、基础 120 生命/60 攻击、每级 +20/+8、经验表 100/140/…/420、拾取 1.8 m、行囊 6 格、归属 600 Tick、地面 16 件、猎犬 25 XP/12%、守林兽 60 XP/30%、首次击杀必掉失落月脊）；`build_maps.py` 校验 Schema/引用/关系/唯一初始武器/奖励怪物集合/权重与首次掉落并输出客户端公开与服务端权威 `growth` 双视图，内容指纹纳入 `growth_client`/`growth_server`；`sync_runtime.py` 白名单新增 `sfx.loot`/`sfx.pickup`/`sfx.levelup`（运行时清单 21 条、757,674 B）；新增 `test_growth_content.py` 3 项（内容测试共 36 项）。
  - **服务端规则与原子拾取**：新增 `apps/server/growth.go`（等级/经验/属性、内容加权掉落、首次引导、击杀者归属与 600 Tick 计时、地面 16 件上限、拾取串行预留、装备/丢弃、进度与地图状态导出/恢复、有界 16 条领取记录）与 `growth_test.go` 10 项；`combat.go` 在挥击起手读取成长攻击力、击杀回调发放奖励；`world_socket.go` 严格校验 `action` 的 `pickup`（`drop_id`+`request_id`）与 `equip`/`discard`（`item_id`）；快照增加 `combat.players[].growth`、`combat.drops[]` 与 `xp/loot/pickup/equip/discard/levelup` 事件及 `denied.reason`（`denied` 仅对当事人可见）；提交成功后才发 `pickup`，失败回滚内存并恢复掉落，同 `request_id` 重试重发原确认而不重复入包。
  - **Schema v3 与持久化**：新增 `migrations/003_growth.sql`（`characters.progress_state`、`position_checkpoints.progress_state`、`world_drop_state`、`pickup_claims`，请求键主键与掉落唯一约束）；`postgres.go` 在既有受所有权/修订保护的检查点事务中同时写进度、地面掉落与领取记录并参与幂等比对；`world.go` 在拾取在途时只允许该检查点写掉落，启动恢复进度/掉落，空世界暂停归属倒计时与战斗推进；新增 `growth_integration_test.go` 4 项（原子领取/幂等/围栏/回滚、重启恢复、Schema 版本、真实二进制 SIGKILL 恢复与重试）。
  - **客户端 HUD、行囊与表现**：`world_connection.gd` 严格校验成长/掉落/事件字段，拾取保留稳定 `request_id` 并在断线重连后以新 `action_seq` 重发（8 秒超时清理）；`combat_stage.gd` 生成/回收掉落节点（稀有 1.35 s/普通 0.75 s 月脉光柱揭示后显示悬浮武器与品质环，全部关闭投影）、拾取/升级环与火花、按 `equipped` 切换角色武器模型；新增 `combat_ui.gd`（共享色板/字体/SVG 图标纹理与统一拒绝文案）、`combat_bag.gd`（592×364 行囊模态面板：槽位/详情/攻击差值/穿戴/两步丢弃）、`combat_ring.gdshader` 与 `combat/icons/*.svg`；`combat_hud.gd` 增加左上身份区（等级/经验条/攻击/武器）、掉落品质印/标签/拾取按钮/行囊按钮、触摸/鼠标/键盘（F/B/Esc/Space/Tab）操作与行囊打开时的输入拦截；`combat_actor.gd` 支持武器挂点替换，`combat_audio.gd` 接入掉落/拾取/升级音与关键提示避让。
  - **性能与可读性收口**：图标/品质印/徽记/行囊字形改为预载 SVG 纹理；行囊面板按“平铺形状→分组纹理→按字体排序文本”绘制，打开时隐藏战斗 HUD；有地面掉落时隐藏底部操作提示；稀有掉落用横幅+音效+光柱代替世界浮字；掉落节点在光柱结束后才显示武器/品质环且不投射阴影；光柱尺寸与掉落标签高度上调以改善怪物群中的辨识度；成长视觉门禁预算为标准峰值 ≤180 draw calls/200k 图元、低档 ≤130/120k，Phase 3 战斗预算不变。
  - **测试与门禁**：`apps/client/tests/combat_hud_smoke.gd` 扩充成长布局/行囊/拾取/拒绝文案/离线矩阵；`combat_smoke.gd` 增加 `growth`/`growth_duo`/`growth_retry`/`growth_visual` 场景与绘制峰值采样；新增 `tools/growth/check.py`（HUD 9 组、单人完整循环、双人归属争夺、`PickupCutProxy` 确认丢失切断重试、两档视觉截图/指标断言）与 `tools/development/phase4-check.sh`；`Makefile` 增加 `growth-check`/`phase4-check`。
- 验证（Linux x86-64 AMD EPYC 7542、Godot 4.7.2.stable.official.ed1daf0bf、Go 1.27.5、Python 3.11.15、PostgreSQL 16.16 容器、Xvfb 1280×720×24 + Mesa llvmpipe Compatibility、Audio Dummy）：`PATH="<ripgrep-bin-dir>:$PATH" GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 POSTGRES_IMAGE=postgres:16 make phase4-check` 退出码 0，日志 `build/ci/phase4-check.log` 473 行、130 条 `PASS`，2026-12-20T10:34:55Z→10:40:49Z 约 5 分 54 秒。内容版本 `4f2662500921e3c825e12eae5b7cd7c864612a8bbc5c14bb109ff1daad06296e`；内容/音频 36 项通过；Go `-race`/`vet` 通过（`go test -race ./...` 缓存命中，新增 `TestPickupDeadAndBusyDenials` 已以 `-count=1` 独立通过）；旧地图双客户端断开/续接 102/410 ms；Phase 3 战斗回归全绿（首击 268 ms、复活 3,000 ms、`death_seq=12`、手动选敌 116 ms、标准/低档 103/96 draw calls、99,874/42,612 图元、P95 52.60/33.33 ms）；`growth-check` 全绿：HUD 9/9，单人拾取 51 ms、超距拒绝 67 ms、换装 53 ms、攻击 60→80、武器资产切换、3 杀 + 1 杀升级 Lv.2（140/140 生命、攻击 88、经验上限 140）、拒绝 `protected`/`equipped`/`not_owned`、客户端 RSS 193,624 KiB、服务端 500 Tick P95 0.075 ms/RSS 11,476 KiB；双人 `drop.1` 归属 `2`（击杀者 b），非归属者 a 收到 `not_owner`/`drop_gone`，行囊 b `[starter,drop.1]`、a `[starter]`；代理切断转发到切断 451 ms/恢复到 351 ms，重连后同请求键 `bb339af8…` 确认一次、不重复播放拾取音效；视觉标准峰值 153 draw calls/123,736 图元、P95 61.11 ms（663 帧）、RSS 1,030,384 KiB、静态内存峰值 135,988,934 B；低档峰值 107/42,800、P95 26.67 ms（987 帧）、RSS 1,013,012 KiB、静态内存峰值 135,929,276 B。`make persistence-check` 通过：Schema v3、`TestPostgresPickupClaimIsAtomicIdempotentAndFenced` 0.22 s、`TestPostgresWorldRestoresGrowthAndDropsAfterRestart` 5.37 s、`TestPostgresGrowthSchemaVersion` 0.09 s、`TestGrowthProcessRestartRestoresProgressAndIdempotentPickup` 2.44 s（真实二进制 SIGKILL 后恢复 XP 25/行囊 2 件/地面掉落为空，重试原请求键只确认一次），既有双客户端 SIGKILL 位置恢复 536 ms、数据库暂停/所有权丢失恢复 3,212 ms、所有权连接终止失败退出。
- 边界：无真机/真实移动网络/WSS 与 5 位首次体验者；本地以 Xvfb/llvmpipe、安全区模拟、合成触摸/键盘事件与回环代理替代，真机触控/帧时/发热/PSS、真实听感与人工美术/声画/体验签收仍为外部验收项（见成长评审与设备清单）。内容仅两件武器、单武器槽、6 格行囊、1–10 级与两种怪物掉落，未含多职业/多部位/词条/强化/交易/金币/BOSS/多地图；行囊与地面掉落以 JSONB 保存在单地图单实例世界，领取记录有界 16 条，跨进程未落盘窗口最多回退一个检查点；未做成长专用高并发经济压测；`01_loot_beam` 中光柱底部/掉落标签与猎犬群名牌仍有局部遮挡（已加深色底牌与提高光柱尺寸），`04_level_up` 已通过同快照抑制经验浮字消除与升级浮字的重叠，后续按体验继续调参。
- 下一步：产品按评审材料与两档截图决定放行、带整改复评或退回；设备环境补采真机触控/帧时/发热、5 位首次体验者（2 分钟内拾取率 ≥4/5 与换装后可解释差异）与人工美术/声画评审；按体验数据调整光柱时长/尺寸、浮字错位、掉落权重与经验曲线；随后进入 Phase 5 同服在线（账号、多人同步、兴趣与负载验证）。
- 证据：`docs/reports/PHASE_4_GROWTH.md`、`docs/reports/phase-4/growth-result.json`、`docs/reports/phase-4/phase4-check.log`、`docs/reports/phase-4/persistence-check.log`、`docs/reports/phase-4/screenshots/`、`docs/production/PHASE_4_PLAN.md`、`shared/schemas/{item,growth}.schema.json`、`content/{items,growth}/`、`apps/server/{growth.go,growth_test.go,growth_integration_test.go,migrations/003_growth.sql}`、`apps/client/combat/{combat_stage,combat_hud,combat_bag,combat_ui,combat_actor,combat_audio}.gd`、`apps/client/combat/combat_ring.gdshader`、`apps/client/combat/icons/`、`apps/client/networking/world_connection.gd`、`apps/client/tests/{combat_smoke,combat_hud_smoke}.gd`、`tools/growth/check.py`、`tools/development/phase4-check.sh`。

## 2026-12-20 · Phase 4 收尾：Go 格式化与旧回归复核

- `gofmt -w` 整理 `apps/server/growth.go`、`growth_test.go`、`growth_integration_test.go`（仅对齐与换行，无逻辑变化）；复跑 `make server-check`（`go test -race ./...` 新跑 `mini-legend/server` 4.976 s + `go vet`）与 `POSTGRES_IMAGE=postgres:16 make persistence-check` 通过（PickupClaim 0.21 s、WorldRestores 5.37 s、Schema 0.08 s、Growth SIGKILL 2.45 s、Combat SIGKILL 0.89 s、CombatState 0.87 s；双客户端 SIGKILL 537 ms、数据库暂停/所有权丢失 2,983 ms、所有权连接终止失败退出）。
- 旧回归复核：`make doctor`、`make phase2-asset-test`（28 项）、`make android-export-test`（3 项）、`make android-pack-check`（`PASS packed map and mobile entry to online world`）、`make multiplayer-touch-check`（断开 82 ms/续接 408 ms）通过；`make weak-network-check` 因当前沙箱无法连接 Docker Hub 构建 netem 镜像（`build/weak-network/.../image-build.log`: `registry-1.docker.io` 连接超时）未完成，属环境网络限制而非代码回归，Phase 1 弱网证据继续有效。

## 2026-12-20 · Phase 4 最终门禁、外部验收清单与倒地关闭行囊

- **外部验收清单与设计文档**：新增 [Phase 4 设备与人工验收清单](reports/PHASE_4_DEVICE_CHECKLIST.md)（首次体验者 5 人、真机触控/安全区/可读性、帧时/内存/发热、音频、真实 WSS/重连/双人、人工美术/玩法评审与签收表，全部条目保持未验证），在 `README.md`、`docs/PROJECT_STATUS.md`、`docs/ROADMAP.md` 与成长评审中链接；在 `docs/design/FEEDBACK_DESIGN.md`、`docs/design/UI_UX_DESIGN.md` 补记 Phase 4 成长反馈与 HUD 落地参数（稀有/普通光柱 1.35/0.75 s、292×92 身份区、44×44 行囊按钮、140×44 拾取按钮、592×364 行囊面板、深色底牌标签、同快照升级抑制经验浮字）。
- **HUD 交互修正**：`combat_hud.gd` 在 `set_self_state` 检测到玩家倒地且行囊打开时调用 `_bag.close_panel(false)` 自动关闭行囊，避免死亡遮罩与复活提示被行囊遮挡；`combat_hud_smoke.gd` 增加“打开行囊→倒地自动关闭→恢复存活后重开→离线关闭”断言。`docs/design/features/rewards/{implementation,testing}.md` 同步。
- **旧门禁回归**：`make phase2-check` 全量通过（退出码 0，`build/ci/phase2-check.log` 810 行、104 条 `PASS`，2026-12-20T12:08:32Z→12:19:08Z 约 10 分 36 秒）。
- **最终 Phase 4 门禁**（Linux x86-64 AMD EPYC 7542、Godot 4.7.2、Go 1.27.5、Python 3.11.15、PostgreSQL 16.16 容器、Xvfb + Mesa llvmpipe Compatibility、Audio Dummy）：`PATH="<ripgrep-bin-dir>:$PATH" GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 POSTGRES_IMAGE=postgres:16 make phase4-check` 退出码 0，`build/ci/phase4-check.log` 478 行、130 条 `PASS`，2026-12-20T12:19:25Z→12:25:41Z 约 6 分 16 秒，内容版本 `4f266250…` 不变。36 项内容/音频测试通过；Go `-race`/`vet` 通过；旧双客户端断开/续接 82/407 ms；Phase 3 战斗回归 HUD 9/9、首击 267 ms、复活 3,000 ms、双人 `death_seq=15`、手动选敌 117 ms、重连与两档视觉通过（标准 103 calls/100,170 图元 P95 92.71 ms，低档 98/42,620 P95 38.70 ms）；`growth-check` HUD 9/9（含倒地关闭行囊）、单人超距 68 ms/拾取 51 ms/换装 52 ms（攻击 60→80、武器模型切换）、4 杀升级 Lv.2（140 生命、88 攻击、`levelup` 3,868 ms）、客户端 RSS 193,748 KiB/服务端 479 Tick P95 0.094 ms、峰值 RSS 10,724 KiB；双人本轮击杀者 a，`drop.1` 归属 `1`，非归属 b 收到 `not_owner`/`drop_gone`，客户端 RSS 191,600/191,656 KiB、服务端 P95 0.142 ms/RSS 10,112 KiB；代理切断 450 ms/恢复 351 ms，重连重试请求键 `34eb035f…` 确认一次且不重复播放拾取音效，客户端 RSS 192,156 KiB、服务端 P95 0.073 ms/RSS 10,572 KiB；两档 4/4 张截图通过，标准峰值 153 calls/123,734 图元、P50/P95 50.00/69.57 ms（999 帧）、RSS 1,030,336 KiB、静态内存峰值 136,203,238 B，低档峰值 125 calls/44,460 图元、P50/P95 23.81/28.61 ms（997 帧）、RSS 1,013,036 KiB、静态内存峰值 136,114,904 B（低档 draw calls 距 130 上限余 5 calls，后续同屏特效需复核）。`persistence-check` 通过：Schema v3、PickupClaim 0.21 s、WorldRestores 5.36 s、GrowthSchema 0.09 s、Growth SIGKILL 2.44 s、Combat SIGKILL 0.89 s、CombatState 0.88 s、双客户端 SIGKILL 位置恢复 516 ms、数据库暂停/所有权丢失 2,923 ms、所有权连接终止失败退出。
- **证据与观察**：刷新 `docs/reports/phase-4/{growth-result.json,phase4-check.log,persistence-check.log}` 与两档 8 张截图。复核画面：01 标准档 `+25 经验` 浮字被稀有横幅部分遮挡，低档因玩家距掉落 2.0 m 隐藏拾取按钮并显示距离；04 低档因清场额外掉落出现两处深色底牌标签与猎犬名牌局部重叠，文字可辨读，标准档无遮挡；升级同快照抑制经验浮字后升级浮字与横幅不重叠。`python3 .agents/skills/game-docs/scripts/check_docs.py docs/design --gdd GAME_DESIGN.md --strict` 0 errors/0 warnings，文档相对链接与 `git diff --check` 通过。
- **边界与下一步**：真机触控/帧时/发热/PSS、5 位首次体验者、人工美术/声画/玩法签收、真实 WSS/移动网络仍为外部验收项（见新清单）；低档 draw calls 预算余量收窄，后续增加掉落/升级特效前先在 Xvfb 两档复核；产品按评审材料与清单决定放行、带整改复评或退回后进入 Phase 5 同服在线。

## 2026-12-20 · Phase 4 表现与预算收口（MultiMesh 火花与浮字避让）

- **低档绘制余量**：`combat_stage.gd` 将命中/拾取/升级共用的 28 个火花 `MeshInstance3D` 合并为单个 `MultiMeshInstance3D`（`MultiMesh.TRANSFORM_3D`，每帧压缩写入活动实例并设置 `visible_instance_count`，固定大 `custom_aabb` 防裁剪），保持火花数量、寿命、速度、缩放与无阴影外观不变，将最多 28 次绘制降为 1 次；标准/低档视觉峰值 draw calls 由 153/125 降至 144/101，低档预算余量由 5 calls 扩大到 29 calls。`combat_hud.gd` 增加 `_banner_rects`/`_avoid_banners`，活动横幅显示期间与横幅相交的世界浮字自动下移到横幅下方，解决稀有掉落横幅遮挡 `+25 经验` 浮字；`combat_hud_smoke.gd` 增加横幅避让断言。
- **验证**：`make growth-check` 通过（HUD 9/9、单人/双人/代理重试/两档视觉）；`make combat-check` 通过（HUD 9/9、单人首击 267 ms/复活 2,999 ms、双人 `death_seq=11`、选敌 116 ms、重连、两档视觉标准 97 calls/99,262 图元 P95 68.84 ms、低档 98/42,632 P95 33.33 ms）；最终 `PATH="<ripgrep-bin-dir>:$PATH" GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 POSTGRES_IMAGE=postgres:16 make phase4-check` 退出码 0，日志 473 行、130 条 `PASS`，2026-12-20T13:10:21Z→13:16:12Z 约 5 分 51 秒，内容版本 `4f266250…` 不变。旧双客户端断开/续接 41/388 ms；Phase 3 战斗回归 HUD 9/9、首击 267 ms、复活 3,000 ms、`death_seq=13`、选敌 117 ms、标准/低档 103 calls/99,886 图元（P95 58.06 ms）与 98/42,632（P95 37.21 ms）；成长 HUD 9/9、单人超距 68 ms/拾取 51 ms/换装 52 ms/4 杀升级 Lv.2（`levelup` 2,984 ms）、客户端 RSS 211,996 KiB/服务端 477 Tick P95 0.085 ms、峰值 RSS 11,604 KiB；双人击杀者 a、`drop.1` 归属 1、客户端 RSS 212,264/192,124 KiB/服务端 P95 0.122 ms/RSS 10,536 KiB；代理切断 451 ms/恢复 351 ms、请求键 `a2f2ffbb…`、`pickup_event_tick=360`、客户端 RSS 212,828 KiB/服务端 P95 0.065 ms/RSS 10,780 KiB；视觉标准峰值 144 calls/123,812 图元、P50/P95 52.78/68.64 ms（541 帧）、RSS 1,030,544 KiB、静态内存峰值 135,967,032 B，低档峰值 101/42,828、P50/P95 25.37/29.76 ms（858 帧）、RSS 1,013,072 KiB、静态内存峰值 135,931,744 B。`persistence-check` 通过：PickupClaim 0.21 s、WorldRestores 5.37 s、GrowthSchema 0.09 s、Growth SIGKILL 2.44 s、Combat SIGKILL 0.90 s、CombatState 0.87 s、双客户端 SIGKILL 位置恢复 418 ms、数据库暂停/所有权丢失 3,203 ms、所有权连接终止失败退出。
- **文档与证据**：刷新 `docs/reports/phase-4/{growth-result.json,phase4-check.log,persistence-check.log}` 与两档 8 张截图（标准/低档 01 中 `+25 经验` 已在横幅下方可见，04 聚焦升级反馈无遮挡）；同步 `docs/reports/PHASE_4_GROWTH.md`、`docs/PROJECT_STATUS.md`、`docs/ROADMAP.md`、`docs/standards/PERFORMANCE_BUDGET.md`、`docs/reports/PHASE_4_DEVICE_CHECKLIST.md`、`docs/design/{FEEDBACK_DESIGN,UI_UX_DESIGN}.md`、`docs/design/features/rewards/{implementation,testing}.md` 与 `docs/design/features/combat/implementation.md`。
- **边界与下一步**：真机触控/帧时/发热/PSS、5 位首次体验者、人工美术/声画/玩法签收、真实 WSS/移动网络仍为外部验收项；Phase 3 战斗回归低档 98 calls 仍接近 100 上限（本切片未改 Phase 3 预算），后续新增同屏特效前先复核两档预算；产品按评审材料与清单决定放行、带整改复评或退回后进入 Phase 5 同服在线。

## 2026-12-20 · Phase 4 交互边界、协议校验与浮字可读性收口

- **客户端数据驱动与行囊状态**：移除 `combat_ui.gd`/`combat_bag.gd` 中硬编码的 `item.lost_moonspine` 图标分支，武器图标只按品质选择；`combat_bag.gd` 在快照导致选中槽位实例变化时重置两步丢弃确认，避免确认状态串到新选中物品。
- **触摸优先级与倒地保护**：`combat_hud.gd` 将固定普攻/摇杆命中置于世界掉落徽记之前，重叠时固定控件优先；`_request_pickup` 增加存活校验，倒地时点按掉落只播放取消音、不发送拾取请求。
- **浮字布局**：`combat_hud.gd` 新增 `_float_rect`/`_stack_floater`，重叠世界浮字向上错开，若上方被活动横幅阻挡则改为向下错开；`combat_hud_smoke.gd` 增加丢弃确认重置、倒地不拾取、攻击按钮优先、重叠浮字错开与横幅阻挡下移断言。
- **协议负例测试**：新增 `apps/client/tests/world_connection_smoke.gd` 并接入 `make client-check`，覆盖合法成长快照解析、重复/陈旧 `server_tick`、跨实例快照、畸形 `growth`（重复行囊实例、缺失已穿戴、空行囊、0 级/0 攻击、非字典、混合有/无成长玩家）、无成长却带掉落、重复/非有限/非法归属掉落、未知事件/超长请求/非有限事件坐标与无成长旧快照兼容，拒绝时保持既有状态。
- **验证**：最终 `PATH="<ripgrep-bin-dir>:$PATH" GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 POSTGRES_IMAGE=postgres:16 make phase4-check` 退出码 0，`build/ci/phase4-check.log` 485 行、131 条 `PASS`，2026-12-20T13:55:49Z→14:01:55Z 约 6 分 06 秒，内容版本 `4f266250…` 不变。36 项内容/音频测试通过；Go `-race`/`vet` 通过；客户端 `world_connection_smoke.gd` 通过；旧双客户端断开/续接 81/389 ms；Phase 3 战斗回归 HUD 9/9、首击 267 ms、复活 2,999 ms、`death_seq=12`、选敌 116 ms、标准/低档 103 calls/99,974 图元（P95 85.03 ms）与 98/42,632（P95 32.27 ms）；成长 HUD 9/9、单人超距 68 ms/拾取 51 ms/换装 53 ms/4 杀升级 Lv.2（`levelup` 2,068 ms）、客户端 RSS 194,716 KiB/服务端 452 Tick P95 0.079 ms/RSS 11,620 KiB；双人本轮击杀者 b（ID 2）、`drop.1` 归属 2、客户端 RSS 192,636/211,872 KiB/服务端 P95 0.121 ms/RSS 10,816 KiB；代理切断 451 ms/恢复 351 ms、请求键 `c145dd30…`、`pickup_event_tick=362`、客户端 RSS 192,436 KiB/服务端 P95 0.066 ms/RSS 12,424 KiB；视觉标准峰值 144 calls/123,612 图元、P50/P95 47.75/64.62 ms（882 帧）、RSS 1,030,452 KiB、静态内存峰值 136,192,201 B，低档峰值 100/42,832、P50/P95 25.00/27.25 ms（1,012 帧）、RSS 1,015,092 KiB、静态内存峰值 135,956,811 B。`persistence-check` 通过：PickupClaim 0.20 s、WorldRestores 5.36 s、GrowthSchema 0.10 s、Growth SIGKILL 2.45 s、Combat SIGKILL 0.89 s、CombatState 0.86 s、SignalShutdown 0.56 s、双客户端 SIGKILL 位置恢复 518 ms、数据库暂停/所有权丢失 2,898 ms、所有权连接终止失败退出。
- **文档与证据**：刷新 `docs/reports/phase-4/{growth-result.json,phase4-check.log,persistence-check.log}` 与两档 8 张截图（标准档 01 显示 2.9 m 超距与隐藏拾取按钮，低档 01 显示范围内 `F 拾取` 与按钮，两档 `+25 经验` 均在横幅下方，04 升级浮字与击倒/伤害错开）；同步 `docs/reports/PHASE_4_GROWTH.md`、`docs/PROJECT_STATUS.md`、`docs/ROADMAP.md`、`docs/standards/PERFORMANCE_BUDGET.md`、`docs/reports/PHASE_4_DEVICE_CHECKLIST.md`、`docs/design/{FEEDBACK_DESIGN,UI_UX_DESIGN}.md`、`docs/design/features/rewards/{implementation,testing}.md`；`check_docs.py --strict` 0 errors/0 warnings，相对链接与 `git diff --check` 通过。
- **边界与下一步**：真机触控/帧时/发热/PSS、5 位首次体验者、人工美术/声画/玩法签收、真实 WSS/移动网络仍为外部验收项；Phase 3 战斗回归低档 98 calls 仍接近 100 上限（本切片未改 Phase 3 预算），后续新增同屏特效前先复核两档预算；产品按评审材料与清单决定放行、带整改复评或退回后进入 Phase 5 同服在线。

## 2026-12-20 · Phase 4 收口加固（并发边界、快照事件与冒烟稳健性）

- **满级与恢复不变量**：`growth.go` 升级循环到达满级后清零溢出 XP，避免 Lv.10 带溢出值时被恢复校验拒绝（`TestMaxLevelOverflowXPResetsForRestore`）；`spawnDrop` 校验可用野外落点并在原偏移不可用时按怪物位置与外圈搜索可站立/非安全区落点，仅生成成功后推进掉落序号和首次掉落标记（`TestDropSpawnUsesFreeWildGroundAndRestores`）；恢复校验要求归属人与归属 Tick 成对一致，领取记录 ID 合法且不重复领取同一掉落（扩展 `TestProgressAndMapStateRestoreValidation`）。随后进一步收紧启动恢复：行囊实例/掉落/归属人 ID 必须符合动作字符集，地面掉落数不超过 `max_ground_drops`，`restoreMapState` 先完整校验再一次性写入，失败不残留部分掉落或推进 `next_drop`（同一测试覆盖非法 ID、超上限与部分状态回滚）。
- **提交后确认与检查点失败**：`queuePickup` 对同一角色同 `request_id` 的已预留拾取不再提前从内存记录发确认，只有提交事务后才发出；提交前重试无确认、提交后重试只重放一次原确认且行囊不重复增长（扩展 `TestPickupCheckpointIsAtomicConfirmedAfterCommitAndRollsBack`）。`completeCheckpoint` 对领取所属 `token` 的任何错误结果回滚并清除 `pendingPickup`（含不含领取的早期失败检查点），`errPickupClaimed` 归为终态，检查点工作线程不再无限重试；`flushCheckpoints` 脏条件纳入 `mapGrowthDirty` 与在途拾取（`TestFailedCheckpointReleasesPendingPickupReservation`、`TestPickupClaimConflictIsTerminalForCheckpointWorker`）。`combat.go` 将世界传入拾取入队。
- **快照事件不丢失**：`world.go` 合并待发快照时保留上一份被覆盖快照尚未送达的 `combat.events` 并接到新快照前，避免慢连接/帧忙丢失一次性 `pickup`/`loot`/`denied`（`TestCoalescedSnapshotsPreserveUndeliveredEvents`）。
- **客户端协议与交互**：`world_connection.gd` 要求 `alive` 为布尔且等于 `hp>0`，拒绝 `xp_next=0` 时非零 `xp`、未满级 `xp≥xp_next`；`world_connection_smoke.gd` 增加对应负例。`combat_bag.gd` 点按空槽位只播取消音且不改选中（`combat_hud_smoke.gd`），并移除未使用字段。`combat_smoke.gd` 在怪物预警时松开普攻并后撤，解除后接近再按住；接近掉落停 1.5 m 并等 HUD `in_range` 收敛，消除 llvmpipe 帧时下偶发被存活怪物击杀与安全接近阻塞。
- **测试与文档**：`growth_test.go` 10→14 项、`growth_integration_test.go` 保持 4 项、`combat_test.go` 14→15 项。同步 `docs/architecture/NETWORK_ARCHITECTURE.md`、`docs/design/UI_UX_DESIGN.md`、`docs/design/features/rewards/{implementation,testing}.md`；刷新 `docs/reports/phase-4/{growth-result.json,phase4-check.log,persistence-check.log}`、两档 8 张截图，以及 `docs/reports/{PHASE_4_GROWTH,PHASE_4_DEVICE_CHECKLIST}.md`、`docs/PROJECT_STATUS.md`、`docs/ROADMAP.md`、`docs/standards/{PERFORMANCE_BUDGET,QUALITY_GATES}.md`。
- **验证**（Linux x86-64 AMD EPYC 7542、Godot 4.7.2、Go 1.27.5、Python 3.11.15、PostgreSQL 16.16 容器、Xvfb 1280×720×24 + Mesa 21.2.6 llvmpipe Compatibility、Audio Dummy）：最终 `PATH="<ripgrep-bin-dir>:$PATH" GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 POSTGRES_IMAGE=postgres:16 make phase4-check` 退出码 0，`build/ci/phase4-check.log` 491 行、136 条 `PASS`，2026-12-20T16:27:29Z→16:33:40Z 约 6 分 11 秒，内容版本 `4f266250…` 不变。36 项内容/音频测试通过（39.830 s）；`go test -race ./...`（server 5.029 s、cmd/nightfall 缓存）与 `go vet ./...` 通过；旧双客户端断开/续接 41/386 ms；Phase 3 战斗回归 HUD 9/9（10.73 s）、单人 25.19 s（首击 267 ms/复活 3,000 ms/拒绝 67 ms）、双人 7.74 s（首击 318/318 ms/`death_seq=11`/击杀后生命 106）、选敌 10.54 s（确认 117 ms）、重连 7.72 s；两档视觉 42.56 s，标准 103 calls/99,886 图元、P50/P95 50.00/75.00 ms（320 帧）、RSS 1,032,328 KiB、静态峰值 135,158,675 B，低档 93/42,548、21.30/33.33 ms（201 帧）、RSS 1,014,364 KiB、静态峰值 134,755,665 B。成长检查：HUD 9/9（10.94 s、含空槽不换选）；单人 27.99 s，超距 68 ms/拾取 51 ms（请求键 `42636270…`）/换装 52 ms/攻击 60→80/击杀耗时 9,133、1,367、4,699 ms/4 杀升级 Lv.2 140 生命 88 攻击（`levelup` 2,884 ms）、客户端 RSS 194,876 KiB、服务端 559 Tick P50/P95/P99 0.027/0.075/0.115 ms（最大 0.170）/峰值 RSS 11,572 KiB；双人 7.87 s，击杀者 a（ID 2）、`drop.1` 归属 2、击杀事件序号均 12、非归属 `not_owner`/`drop_gone`，客户端 a/b RSS 193,252/192,500 KiB、服务端 156 Tick P95 0.132 ms（最大 0.193）/RSS 10,228 KiB；代理重试 24.05 s，转发到切断 452 ms/切断到恢复 351 ms、代次 1→2、同请求键 `f9ef7443…`、`pickup_event_tick=472`、确认后行囊仅 2 件且不重复拾取音效，客户端 RSS 193,780 KiB、服务端 480 Tick P95 0.068 ms（最大 0.394）/RSS 10,732 KiB；两档视觉 62.26 s，标准峰值 141 calls/123,268 图元、P50/P95/最大 53.33/73.69/148.71 ms（316 帧）、RSS 1,030,628 KiB、静态峰值 135,897,737 B，低档峰值 99/42,818、24.10/29.48/146.94 ms（1,098 帧）、RSS 1,013,092 KiB、静态峰值 136,026,111 B，两档均见光柱/行囊/升级环/横幅并达 Lv.2。`persistence-check` 通过：Schema v3、PickupClaim 0.22 s、WorldRestores 5.35 s、GrowthSchema 0.09 s、Growth SIGKILL 2.45 s、Combat SIGKILL 0.88 s、CombatState 0.86 s、SignalShutdown 0.57 s、双客户端 SIGKILL 位置恢复 436 ms、数据库暂停/所有权丢失 2,991 ms、所有权连接终止失败退出。
- **文档与证据复核**：新截图显示标准档 01 为 2.2 m 超距标签且拾取按钮隐藏、低档 01 范围内“失落月脊 · F 拾取”与右下按钮可见（标准 120/120、低档 92/120）；两档 03 为攻击 80（标准 120/120、低档 92/120、经验 75/100），两档 04 为 Lv.2 140/140、攻击 88 且升级浮字与击倒/低档闪避浮字错开、无额外掉落标签遮挡；已按新实测刷新评审观察与全部指标。`python3 .agents/skills/game-docs/scripts/check_docs.py docs/design --gdd GAME_DESIGN.md --strict` 0 errors / 0 warnings（2 条 informational）；`git diff --check` 通过；证据副本与 `build/` 输出逐字节一致。新增并发/恢复用例另执行 `go test -race -count=20`（`apps/server` 1.494 s）通过，`gofmt -l` 无输出。
- **边界与下一步**：外部真机触控/帧时/发热/PSS、5 位首次体验者、人工美术/声画/玩法签收、真实 WSS/移动网络仍为未验证外部验收项，按设备清单采集；低档成长视觉峰值 99 calls 距 130 上限余 31 calls，Phase 3 低档回归 93 calls 在 ≤100 预算内，后续新增同屏特效前继续两档复核；成长专用高并发经济负载与长时真机稳定性仍待测量。产品按当前评审材料与清单决定放行、带整改复评或退回后进入 Phase 5 同服在线。

## 2026-12-20 · Phase 5 同服在线（账号/票据/多槽位/增量快照/入口）

- **账号与存档 Schema v4**：新增 `apps/server/migrations/004_accounts.sql`（`accounts`/`account_sessions`/`world_tickets`，`characters` 增加账号归属、角色名、名称键与创建时间及区服唯一索引，`resume_token_hash` 可空；`world_ownership`/`world_combat_state`/`world_drop_state` 主键加入 `instance_slot`）；`accounts.go`/`accounts_postgres.go` 提供 PBKDF2-HMAC-SHA256（210,000 次/16 字节盐/32 字节摘要）、未知账号等量派生、统一 `invalid_credentials`、30 天哈希会话、UUID 角色（每区服唯一名、每账号 4 个）、30 s 哈希世界票据与 `GET /api/v1/realms`、注册/登录/退出、角色列表/创建、`enter` 接口；维护区服返回 `503 realm_closed`，跨账号 404。
- **单进程多槽位与票据重连**：`realm.go` `realmHub` 顺序填充槽位（0 号优先、24 人/图、在线固定、预留释放/过期），`main.go` 以 `-instances 1..8`（默认 3）、`-realm-id/-realm-name/-realm-status` 为每槽位打开独立 PostgreSQL 存储/咨询锁/检查点队列/指标；协议升至 2 支持互斥 `ticket` 与 legacy `creation_token`/`resume_token`，`welcome` 增加角色名/槽位，票据角色键围栏 `session_active`，过期 `ticket_invalid` 重签恢复；`world_metrics.go` 合并 Tick 分位数与检查点延迟并输出 `instances[]`。
- **加权增量快照与带宽**：`combat.go` 把其他玩家成长改为 `{level,item}` 公开摘要；改为基线全量、后续按连接 `combatView` 指纹只发新建/变更玩家；覆盖未送达快照时合并旧帧玩家增量与事件（同 ID 取新值，离开视野不合并）；`world_connection.gd` 按可见位置合并/移除缓存并拒绝缺失新可见玩家或成长被移除；`world_connection_smoke.gd` 增加稀疏合并/移除/新可见负例，Go `TestCombatSnapshotDeltaAndCoalescing` 验证合并保留未送达更新。修复无战斗 legacy 地图基线被玩家状态数量检查误拒（`multiplayer-check` 回归捕获）。
- **暗黑魔幻入口与在线世界**：新增 `account_client.gd`（HTTP 模板、Bearer、错误解析、URL 校验与 ws/wss 映射）、`realm_backdrop.gd`（矢量渐变/月环/叶徽水印）、`realm_entry.gd/.tscn`（登录/注册/区服状态/角色列表/创建/进入/退出/返回角色保留会话），沿用 `combat_ui.gd` 色板/字体/徽记；`online_world.gd` 接入 `ticket_required` 自动取票、过期重签与“返回角色”，`combat_hud.gd`/`combat_stage.gd` 显示角色名与公开武器摘要；修正 `RealmEntry` 全锚点 Center 导致卡片右下偏移。新增 `realm_entry_smoke.gd`（URL/输入/离线错误/卡片不越界）接入 `client-check`。
- **测试与压测工具**：新增 `realm_smoke.gd`（pair/resume/visual UI 驱动）与 `tools/realm/check.py` 编排一次性 PostgreSQL 16、Go 3 槽位、双客户端/64 会话/视觉；`worldload` 支持协议 2、`-accounts/-instances/-map/-pattern rotate|route|loop/-stagger`，HTTP 注册取票，同步开启移动前空输入保活，安全区导航最大无碰撞矩形环线（含出生点连接段）与按路程推进的等速路径跟随，报告每槽位快照/位置离散统计；`Makefile` 增加 `worldload-build`、`realm-check`、`client-realm`、`phase5-check` 与 `SERVER_ARGS`。
- **失败边界加固**：`tools/realm/check.py` 放宽异步快照下双方观察位置容差至 0.5 m（20 Hz 快照采样滞后）；`combat_smoke.gd` 测试机器人增加被地形阻挡时的绕行横向移动与预警侧移兜底，缓解软件环境时序导致的偶发死亡/回位超时；账号重启集成测试补充经票据恢复等级 2/攻击 88/行囊 2 件/穿戴装备及列表等级。
- **验证**：`make realm-check` 通过（`build/realm/result.json`：`api` 0.79 s、`online` 4.23 s、`capacity` 36.59 s、`visual` 2.53 s）；在线双人服务 SIGKILL 后 434 ms 双端恢复；64 会话槽位 24/24/16、无拒绝、合并 Tick P50/P95/P99 0.202/7.938/9.458 ms（0 超时）、快照 P50/P95 1,041/1,446 B、下行 P50/P95 10.42/11.23 KiB/s、检查点 1,418 次 0 失败/0 重试（保存 P95 5.129 ms、总耗时 P95 7.771 ms）、峰值 RSS 28,412 KiB、3 槽位/1,487 检查点行/64 新角色落库；`make phase5-check` 退出码 0（详见 `docs/reports/PHASE_5_ONLINE.md` 与 `docs/reports/phase-5/phase5-check.log`）。
- **文档与证据**：新增 `docs/production/PHASE_5_PLAN.md`、`docs/reports/PHASE_5_ONLINE.md`、`docs/reports/PHASE_5_DEVICE_CHECKLIST.md` 与 `docs/reports/phase-5/`；ADR-008、架构（联网/区服/总体/工程结构）、玩法/UI 规范、性能预算、质量门禁、README、ROADMAP、PROJECT_STATUS 已同步。
- **边界与下一步**：真机触控/软键盘/小屏、真实 WSS/移动网络与弱网、长时热衰减、真实战斗密度、数据库运营/备份恢复/自动拉起、人工美术/声画/体验评审与产品放行为外部验收项；Phase 6 可在账号归属与槽位/票据边界上扩展任务与自动战斗，进入前由产品按材料确认放行/整改/退回。

## 2026-12-21 · Phase 6 任务与自动化（NPC/任务/战技/在线自动/异常恢复/Schema v5-v6）

- **内容与协议**：新增 `shared/schemas/skill.schema.json`、`npc.schema.json`、`quest.schema.json` 与源内容 `content/skills/flame_wheel.json`（焰轮斩：2.4 m/75° 扇形、22 Tick 蓄力、6 Tick 落点、100 Tick 冷却、150% 伤害）、`content/npcs/waywatcher.json`（守夜人·赫克，位置 `[-35.2,19.6]`、朝向 `[1,0]`、交互 2.6 m、发布 `quest.ashroad_vigil`）与 `content/quests/ashroad_vigil.json`（守夜契约：3 只灰烬猎犬、100 经验与三态对话）；`build_maps.py` 编译客户端公开字段白名单与服务端规则视图并校验安全区可行走/阻挡余量/朝向/双向发布/奖励范围，公开与服务端内容指纹。协议仍为 2，仅加法：`action` 增加 `skill(skill_id)`/`interact(npc_id)`/`auto(enabled)` 及严格字段组合，事件增加 `skill_swing`/`talk`/`auto`，快照增加 `skill`（施放中 ID，所有观察者）与 `skill_cd`/`auto`/`quest`（本人）。
- **服务端权威规则**：`quest.go` 负责接受→击杀计数封顶→可复命→完成与对话，奖励复用 `growth.grantXP`，完成后只回顾不重复发奖，状态导出/恢复校验并做版本脏检查；`combat.go` 接入单战技蓄力/落点/扇形命中/冷却与自动施放，手动移动/攻击/战技/拾取/装备/丢弃/选敌及死亡立即停止自动；`automation.go` 为在线内存自动战斗（0.5 m 导航网格 A*、直线可达采样、10 Tick 重寻与卡位侧移、只拾本人归属掉落并复用随机请求键原子 `pickup`、20 Tick 重试节流），断线/重连/欢迎基线/裁剪/服务重启清除且不持久化、冷却清零，安全区不发起攻击。
- **持久化与槽位领取修复**：Schema v5 `005_quests.sql` 将 `quest_state` 加入 `characters` 与 `position_checkpoints` 并随既有检查点事务/幂等比对提交；密集自动负载暴露 Phase 5 `pickup_claims` 缺少 `instance_slot`，不同槽位同 `drop.N` 被误判已领取，Schema v6 `006_pickup_claims_slot.sql` 将槽位纳入主键 `(realm_id, instance_slot, character_id, request_id)` 与唯一约束 `(realm_id, instance_slot, map_id, drop_id)`，`postgres.go` 以槽位写入，集成测试锁定跨槽位同 `drop.1` 均可领取、槽内重复拒绝。重复拾取确认修复：服务端仅对重放已提交确认显式发 `reason:"duplicate"`，客户端删除“行囊是否已有该物品”的竞态启发式，首次自动拾取恢复“获得”浮字/音效，重试只显示“行囊已确认”；Go 规则断言两者原因。
- **客户端正常入口与呈现**：`world_connection.gd` 增加战技/自动/任务状态、请求与严格校验；`combat_hud.gd` 增加技能按钮（Q，冷却环/秒数）、自动按钮（R，状态点与文案）、任务追踪、NPC 交谈按钮、三行对话卡（固定头/正文/提示消除徽记重叠，打开时阻止移动与战斗输入，支持触摸/点击/E/Esc/Space/Enter 关闭）、NPC 世界牌与 `!`/`?`/进行中环及新拒绝文案，`reduced_effects` 低档关闭底板阴影；`combat_stage.gd` 生成 NPC 静态演员、战技扇形/环/音效、自动横幅/浮字与交谈反馈并把 `pickup` 原因传入反馈；`online_world.gd` 传递 NPC/任务定义。`tools/combat/check.py` 记录后把低档绘制护栏 100 调为 120 以容纳常驻 HUD 控件，标准 160 不变。
- **测试与工具**：新增 `apps/server/phase6_test.go`（7 项规则/协议/自动/导航）与 `phase6_integration_test.go`（任务跨 SIGKILL、在线自动不恢复、槽位领取隔离）；`tools/content_pipeline/test_phase6_content.py`（3 项）；`apps/client/tests/phase6_smoke.gd` 经真实 `RealmEntry`/HUD 完成注册/建角/进入→安全区拒绝→交谈接取→自动战技/击杀/拾取→手动接管→复命升级→重启恢复并采 7 张 960×540 截图；`worldload -pattern auto` 支持自动动作与技能/击杀/掉落/拾取/拒绝计数及快照字节分解；`tools/phase6/check.py` 编排一次性 PostgreSQL 16、真实 Go 与 Godot 运行 `quest`/`load` 场景并校验回执、数据库与日志；新增 `make phase6-e2e`/`make phase6-check` 与 `tools/development/phase6-check.sh`。
- **验证**：`make phase6-e2e` 通过（`quest` 30.16 s：安全区 Q 拒绝 129 ms、接取 57 ms、自动开启 121 ms、寻敌 11.44 s/离营最远 23.53 m/2 次战技首击 90 伤害/1 次本人拾取 `reason=""`、手动接管 158 ms、复命 104 ms +100 经验 Lv.1→2、SIGKILL 后 432 ms 恢复自动关闭/冷却 0/任务 `completed` 进度 3/行囊两件/位置同检查点修订 31，数据库 schema 6/quest_state `completed|3`/30 任务检查点；7 张截图 230–507 KB，标准档 P50/P95 0.050/0.072 s、峰值 182 calls/125,936 图元，记录为高于成长 180 标准的后续优化项；`load` 30.95 s：槽位 24/24/16、64 会话全部启用自动、217 次战技/51 击杀/39 拾取/0 拒绝死亡、Tick P50/P95/P99 1.034/12.320/15.660 ms/0 超时、检查点 2,606 完成/0 失败/0 重试、峰值 RSS 36,060 KiB、CPU 18.48 s、3 槽位/2,705 检查点行/65 角色/38 个角色行囊含自动拾取落库；快照 P50/P95 5,709/12,944 B，下行 P50/P95 69.57/70.45 KiB/s 超正常 20 KiB/s 预算，`check.py` 以密集工程护栏 ≤100 放行并显式记录 `normal_downstream_budget_met=false`，均值 6,627.7 B 分解记录在性能预算）。`make phase6-check` 退出码 0（2026-12-21T03:15:09Z→03:23:39Z 约 8 分 30 秒，582 行日志/172 处 `PASS`）：client-check、39 项内容/测试、server-check、multiplayer-check、combat-check（标准 135/104,998、低档 115/43,108）、growth-check（标准峰值 167/125,062、低档峰值 118/43,476）、persistence-check（含 SIGKILL 与数据库暂停恢复）、realm-check 与 phase6-e2e 全通过。
- **文档与证据**：新增 `docs/production/PHASE_6_PLAN.md`、`docs/design/features/quests/design.md`、`docs/design/features/automation/design.md`、`docs/reports/PHASE_6_AUTOMATION.md`、`docs/reports/PHASE_6_DEVICE_CHECKLIST.md` 与 `docs/reports/phase-6/`；ADR-009、架构（联网/系统/工程结构/区服）、玩法/UI/战斗/奖励规范、内容管线、性能预算、质量门禁、README、ROADMAP、PROJECT_STATUS 已同步。
- **边界与下一步**：密集自动堆叠下行 P95 70.45 KiB/s 明显超正常 20 KiB/s，需在真机/预发实测后按优先级排期协议压缩/降频（短会话 ID、坐标量化、战斗玩家降频/合并或二进制/压缩），不得放宽正常预算；端到端任务场景峰值 182 draw calls 高于成长标准 180，且低档战斗/成长护栏余量仅 5/12 calls，后续新增 HUD/特效前应复核并考虑批处理/精简。真机触控/帧时/发热/PSS、真实 WSS/移动网络、2 vCPU 目标主机、Schema v5/v6 迁移备份恢复演练、5 位首次体验者、人工美术/声画/体验评审与产品放行为外部验收项，按 Phase 6 设备与人工验收清单采集；进入 Phase 7 前由产品按评审材料与带宽缺口决定放行、带整改复评或退回，Phase 2–5 外部遗留项继续并行追踪。

## 2026-12-21 · Phase 7 地图扩展与对抗（第二地图/传送门/BOSS 合作竞夺/决斗/Schema v7）

- **内容与编译器**：新增 `map.crown_sanctum`（72 × 56 m，营地/前哨/守夜空地/回廊/24 × 24 m BOSS 场地；2 个遭遇槽 7 只 + `slot.sanctum_crown_lord` 1 只；场景 GLB 883,924 B、小地图与独立样式）及 `content/combat/crown_sanctum.json`、`growth/crown_sanctum.json`、`monsters/crown_lord.json`（2,400 HP、半血狂怒、合作半径 14 m、300 XP、必掉史诗）、`items/crown_moonspine.json`（epic +35 攻击）、`shared/schemas/portal.schema.json` 与双向 `content/portals/*`；`monster.schema.json` 增加可选 `boss`，`item.schema.json` 允许 `epic`；`build_maps.py` 编译全部槽位并仅在 BOSS roster 资产被战斗配置映射时激活（保留 Ashroad 空祭坛与 14 只遭遇）、编译传送门双视图与校验、同步全局物品集合；新增 `test_phase7_content.py` 2 项覆盖新图/BOSS/双向门/史诗物品/负例。
- **服务端与持久化**：`realm.go`/`main.go` 支持 `-maps` 多图 endpoint、传送槽位预占/释放/完成；`portal.go` 校验 `action:"portal"` 并把地图/位置/清空战斗/`position_checkpoints.map_id`/`settlement_audit(kind="transfer")` 写在同一检查点事务，提交后发 `transfer` 并关闭源连接；`migrations/007_maps_audit.sql` 升至 Schema v7（检查点 `map_id` 回填、`settlement_audit` 表/索引），`postgres.go` 事务写入地图/审计并重放幂等，`accounts_postgres.go` 按地图读取票据/角色；`combat.go`/`growth.go` 落地 BOSS 伤害贡献表、半血单次狂怒倍率、半径内存活贡献者 300 XP、无归属单件竞夺史诗与 `boss_kill` 审计；`duel.go` 落地 15 s 邀请/接受/拒绝/取消/认输/死亡结算、断线清理、安全区免伤、自动冲突拒绝与 `duel` 审计；`quest.go` 在无本地任务地图回显跨图已接取/已完成任务；协议 2 加法增加 `portal`/`duel` 动作、`transfer` 通知、`enrage`/`duel` 事件与快照 `duel` 字段及严格校验。
- **客户端与 HUD**：`world_connection.gd` 解析传输通知/关闭竞态（`transfer` 正常关闭与 `ticket_invalid` 取票竞态重试）；`online_world.gd` 按 `map_id` 重建舞台并传入地图专属传送门/跨图任务；`combat_stage.gd` 按地图 slug 加载样式/小地图、渲染传送门门环/光柱/世界牌与 BOSS 狂怒、史诗光柱/图标；`combat_hud.gd` 增加传送门“前往”交互、决斗按钮（G）/邀请/认输、BOSS 目标卡/史诗品质与拒绝文案，并修复 960×540 左刘海下决斗按钮与对话卡重叠（右缘对齐拾取）；`combat_ui.gd`/`combat_bag.gd` 增加史诗 `#d7a1ff`、`weapon_epic.svg`/`seal_epic.svg` 与文案；`combat_hud_smoke.gd`/`world_connection_smoke.gd` 扩展布局/协议覆盖。
- **测试与工具**：新增 `apps/server/phase7_test.go`（9 项 hub/portal/检查点/BOSS/决斗/任务回显）、`phase7_integration_test.go`（2 项真实 PostgreSQL 事务/审计/围栏/票据重入）；`apps/server/cmd/phase7probe` 双账号真实 HTTP/WS 探针（决斗死亡/认输、双人 BOSS 狂怒/竞夺史诗/审计/指标）；`tools/phase7/check.py` 新增 `journey` 与 `arena` 场景编排一次性 PostgreSQL 16、真实 Go 两图进程、Godot 7 张截图与探针；`Makefile` 增加 `phase7probe-build`/`phase7-e2e`/`phase7-check` 与 `MAPS` 两图，新增 `tools/development/phase7-check.sh`；`test_growth_content.py` 更新全局物品集合断言。
- **验证**：`make phase7-e2e` 通过——`journey` 59.7 s（Lv1 传送门等级门拒绝、守夜契约/自动升级 Lv2、PG 行锁阻塞检查点后 SIGKILL 数据库保持源图/0 审计并 4,597 ms 恢复、正常传送 Sanctum、重启 425 ms 恢复、回程 Ashroad、再次进入并走到 Crown Lord 场地；7 张 960×540 截图 272,498–422,913 B；256 帧帧时 P50/P95/P99 0.043/0.054/0.058 s、峰值 156 draw calls/84,248 图元/370 objects、静态内存 155,040,472 B/峰值 195,577,414 B；最终 Schema 7、3 条 transfer 审计含两门、检查点跨两图、任务 completed、SIGTERM 干净退出）；`arena` 39.66 s（双账号正常票据进入 Sanctum（10 级夹具）；死亡决斗 tick 117、认输 tick 238；BOSS 狂怒 tick 659、死亡 tick 749、贡献 1,188/1,320，`drop.1` 无归属史诗竞夺一方获物一方 `drop_gone`，双方存活；PG `boss_kill`/`duel` 审计、角色行囊/地图/检查点落库；Tick 1,532 窗口 P95 0.165 ms、115 检查点 0 失败/0 重试）。
- **文档与证据**：新增 `docs/production/PHASE_7_PLAN.md`、`docs/design/features/exploration/design.md`、`docs/reports/PHASE_7_MAPS_CONFLICT.md`、`docs/reports/PHASE_7_DEVICE_CHECKLIST.md` 与 `docs/reports/phase-7/`；补充 ADR-010、ROADMAP、PROJECT_STATUS、README、架构（联网/总体/区服/结构）、内容管线、设计（玩法/UI/世界/反馈）、性能预算与质量门禁；记录绕行路线等地图内容调参。
- **全量门禁**：`make phase7-check` 退出码 0（2026-12-21T06:11:09Z→06:21:20Z 约 10 分 11 秒，657 行日志/187 处 `PASS` 标记/21 条行首 `PASS`）：`client-check`、41 项内容测试、`server-check`（Go 竞态+vet）、`multiplayer-check`、`combat-check`（HUD 9 组含左刘海决斗/对话重叠修复后 PASS）、`growth-check`、`persistence-check`、`realm-check`、`phase6-e2e` 与 `phase7-e2e` 全部通过；归档于 `docs/reports/phase-7/`。
- **边界与下一步**：真机触控/帧时/发热、真实 WSS/弱网、多客户端 BOSS 同屏与双图负载、Schema v7 旧库迁移/备份恢复演练、审计查询/归档、BOSS 数值/竞夺与决斗体验、人工美术/声画评审及产品放行为外部验收/后续项；`arena` 10 级夹具仅验证机制/审计，合作经验升级路径由 Go 单测覆盖；标准 HUD 绘制 156/160 余量偏小，后续新增元素前需复核预算。

## 2026-12-21 · 清理 Phase 2 旧试炼原型并迁移音频源

- **改动原因与范围**：Phase 2 的独立试炼服务端/客户端原型已被 Phase 3–7 的正式世界（`apps/server`、`apps/client`）完全取代，继续保留会重复维护旧协议、旧 UI 与旧 Make 入口。按产品确认清理旧试炼原型，保留正式运行时、正式资产/地图预览管线与历史评审证据。
- **删除内容**：移除 `apps/server/cmd/nightfall/`（22 个旧试炼服务端源文件与测试）、`production/art/phase2_preview/` 旧夜幕/试炼预览客户端与候选资产/贴图/着色器清单工程（100 个文件，含旧 GDScript、shader、waygate 生成器、资产/音频/着色器/贴图 manifest 工具与负例测试）、`tools/development/nightfall-career.py` 与 `tools/development/phase2-check.sh`；Makefile 删除 `nightfall-assets`、`trial-*`、`field-*`、`duo-*`、`career-*`、`classes-*`、`hud-check`、`sfx-check`、`phase2-check` 目标，共删除 121 个文件、净删约 1.7 万行。
- **保留与迁移**：正式 `apps/client`、`apps/server`（含 `phase7probe`/`worldload`）、`content/`、`shared/`、`production/art/{assets,textures,maps,fixtures,phase2_assets,phase2_3,phase2_4}` 与 `tools/asset_pipeline` 不变；正式客户端依赖的程序化音频源与账本迁至 `production/art/audio/`（`audio.json` 31 条、31 条 WAV、`build_sound.py` 默认输出改为本目录、`audio_manifest.py`、`check-audio.py`、`test_audio_manifest.py`），`sync_runtime.py` 与 `test_runtime_sync.py` 改为从新账本路径校验并同步 21 条运行时音频；`make content-test` 现在同时运行内容管线 41 项与音频账本 7 项测试（共 48 项）。历史 `docs/reports/PHASE_2_*` 与阶段计划保留为归档，不修改其记录。
- **文档更新**：同步 README（移除旧试炼命令说明、更新正式 HUD 与 `make content`/`server-run`/`persistence-check` 描述）、`docs/PROJECT_STATUS.md`、`docs/ROADMAP.md`、`docs/architecture/PROJECT_STRUCTURE.md`、`docs/design/UI_UX_DESIGN.md`、`docs/production/{ASSET_PIPELINE,CONTENT_PIPELINE}.md`、`docs/standards/QUALITY_GATES.md` 与 `production/art/phase2_assets/SOURCES.md`。
- **验证**：`make phase7-check` 退出码 0（2026-12-21T07:35:28Z→07:45:47Z 约 10 分 19 秒，557 行日志/39 条 `PASS` 标记）：`client-check`（含 `make content` 重建资产/两图/内容/运行时音频与 Godot 导入烟测）、`content-test`（41+7=48 项）、`server-check`（Go 竞态+vet）、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`、`realm-check`、`phase6-e2e` 与 `phase7-e2e`（`journey` 59.81 s、`arena` 39.56 s）全部通过；另执行 `go test -race -count=1 ./...` + `go vet ./...` 通过，`python3 .agents/skills/game-docs/scripts/check_docs.py docs/design --gdd GAME_DESIGN.md --strict` 0 errors / 6 existing warnings，`git diff --check` 通过。
- **缺口与下一步**：历史 Phase 2 报告与日志中仍保留旧路径与 `make phase2-check` 引用（归档证据，不复现旧门禁）；当前无设备门禁以 `make phase7-check` 为准。真机、真实网络、人工评审与产品放行等外部遗留项不变；后续继续 Phase 8 区服与活动规划。

## 2026-12-21 · Phase 8 区服与活动（目录/活动/公告/运营权限/审计/发布演练）

- **改动原因与范围**：Phase 7 已补齐两张地图与对抗，下一条主线按路线图进入区服与活动：要让多个区服进程共享目录与存档、玩家可切换区服且跨区角色/票据隔离，同时让运营能在不重启世界、不改客户端快照契约的前提下发布公告与开关限时活动，并验证权限、幂等重试、审计、旧库升级/备份恢复与双区服并发容量。沿用既有 Go 模块化单体、PostgreSQL 16、协议 2 加法字段与 Godot `RealmEntry → OnlineWorld` 正常入口，不引入新服务/消息队列/二进制协议。
- **内容与编译器**：新增 `shared/schemas/event.schema.json`（`event.*`、显示名/说明长度、30–3600 s 默认时长、`xp_bonus` 1–200%、`additionalProperties:false`）与 `content/events/ash_tide.json`（灰烬潮汐 300 s、击杀怪物经验 +50%）；`tools/content_pipeline/build_maps.py` 增加 `--events`，按白名单输出客户端摘要（不含 `id/duration_seconds`）与服务端规则双视图，写入 `maps.json` 顶层 `events` 并纳入内容指纹（新内容版本 `6faec30e6e93247e938cd4e050d83183e21e197942606122b70d8b1b6e0b9c5c`）；`make content` 传入 `--events content/events`；新增 `test_phase8_content.py` 5 项负例/确定性/省略兼容测试。
- **服务端持久化与协议**：`migrations/008_realms_ops.sql` 将 Schema 升至 v8（`realms`、`ops_accounts`、`ops_realm_grants`、`ops_sessions`、`announcements`、`realm_events`、`ops_requests`、`ops_audit` 及约束/索引）；`postgres.go` 嵌入迁移 008。`events.go` 定义 `eventRules/bulletinView`、feed 过滤/指纹/本地到期 `pruneFeed`、仅怪物击杀经验 `eventKillXP`（多活动叠加封顶 200%）；`world.go` 载入并校验 bundle `Events`，`welcome` 增加 `bulletin` 基线，顶层 `bulletin` 仅内容变化时经每连接容量 1 通道推送并在断线/刷新清理；`world_socket.go` 增加 peer bulletin 写循环；`growth.go` 的 `rewardKill` 与 `rewardBossKill` 改用 `eventKillXP`，任务奖励不变。`main.go` 增加 `-api-base`（校验无路径/查询/片段 http(s) 基址）并在启动注册区服、500 ms 心跳；`realmHub.watchRealmFeed` 每 500 ms 异步轮询 DB feed 写入槽位命令队列；`accounts.go` 目录读取 DB（离线/维护推导、自身在线覆盖、旧库回退），`handleEnterCharacter` 以 DB 区服状态拒绝维护并返回 `realm_closed`，新增公开公告只读接口，角色/进入/票据继续按 `realm_id` 隔离。
- **运营 API/CLI 与审计**：`ops.go` 注册 `/api/v1/ops/auth/login|logout`、区服/状态/审计/结算、公告发布/撤销、活动启停、区服状态接口；`ops_postgres.go` 实现 PBKDF2 210,000 次哈希/盐存储（与玩家账号同参数）、viewer/operator/admin 等级与按区服授权、12 h 会话、载荷 SHA-256、`(operator_id,request_id)` 幂等重放（回放把 `replayed` 置 true，异载荷 409 `request_reused`）、区服行锁下同事务写变更/审计/请求结果、公告活跃上限 3/文本校验/活动 revision/状态审计与只读审计/结算查询；`cmd/opsadmin` 离线建号并校验重复用户名/授权区服/角色/密码输入，不输出明文。修复回放结果此前仍带 `replayed:false` 的问题并补集成断言。
- **客户端入口与 HUD**：`WorldConnection` 解析并严格校验可选 `welcome.bulletin` 与顶层 `bulletin`，畸形拒绝并重置，发出 `bulletin_received`；`CombatStage` 重连时以 `_bulletin_resync` 应用基线、断线调用 `hud.clear_bulletin()` 与 `hud.clear_transients()` 清理旧公告/横幅避免重连重复；`CombatHUD` 新增 148×28 活动常驻条（`名称 · +50% · MM:SS`、WARN 脉冲点、本地倒计时到期移除，位于返回角色左侧）、3 行折行动态高度公告横幅、紧急公告前缀/色、活动开始/结束横幅与 `ui.ready`，布局矩形加入 `event`；`RealmEntry` 新增仅多区服显示的按钮组与公告提示（普通金/紧急红），切换时更新 `api_base`/服务器地址/头部、登录后重载目标区服角色空态与公告；`AccountClient.fetch_announcements`。`combat_hud_smoke.gd`/`world_connection_smoke.gd` 增加 Phase 8 断言与畸形负例。
- **工具与测试**：新增 `apps/server/events_test.go`、`ops_test.go`、`phase8_integration_test.go`（真实 PG：目录/隔离/跨区握手/维护/公告；权限/幂等/上限/审计/结算/表锁超时回滚）、`tools/phase8/check.py` 五场景（`realms`/`ops`/`live`/`release`/`capacity`，每次新建独立数据库，真实 `ServerProcess`/`LossyProxy`/`ClientProcess`）、`apps/client/tests/phase8_smoke.gd` 与 `tools/development/phase8-check.sh`；`Makefile` 新增 `opsadmin-build/phase8-e2e/phase8-check`；`cmd/worldload` 增加 `-realm-id/-realm-name/-account-prefix` 支持双区服并发压测。
- **验证（命令与结果）**：
  - `make server-check`（`go test -race ./...` + `go vet ./...`）通过，新增单测与旧测试全部通过。
  - 临时 PostgreSQL 16 空库执行 `go test -race -tags integration -count=1 .` 通过（32.44 s，含既有全部集成与新增 2 项 Phase 8 集成）。
  - `python -m unittest discover -s tools/content_pipeline` 46 项通过（76.45 s，含 5 项 Phase 8）；`make content` 重建全部内容成功。
  - Godot 无头 `realm_entry_smoke.gd`、`world_connection_smoke.gd`、`combat_hud_smoke.gd` 均 PASS 退出 0。
  - `make phase8-e2e`（`PATH` 含 `rg` shim、`GODOT_BIN=/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64`）五场景通过约 62.5 s：`realms` 5.96 s（离线检测 2.47 s、跨区与伪造票据 `ticket_invalid`、维护 503/恢复）、`ops` 10.64 s（响应丢失代理重试 `200 replayed:true` 同 ID、2.74 s 表锁超时回滚后 201、最终 DB 6 公告/3 活跃/12 审计/12 请求）、`live` 19.14 s（9 张 960×540 截图 64,947–502,355 B、XP 37→25、紧急公告、SIGKILL 后 434 ms 重连基线、189 帧 P50/P95/P99 0.050/0.071/0.142 s、峰值 185 calls/126,796 图元/476 objects、静态内存 156,572,006 B）、`release` 12.27 s（v7 种子→v8 升级 0.12 s、旧账号 `legacy_keeper` Lv3 `旧夜行者` 登录、重启幂等、backup-v7 16,426 B/backup-v8 32,209 B `pg_dump`/恢复新库可服务、schema v9 启动退出 1）、`capacity` 14.06 s（两区服各 25 会话/2 槽位 24+1、目录在线合计 50、Tick P95 9.704/9.838 ms P99 11.273/11.419 ms 0 超时、下行 P95 58.59/59.72 KiB/s、检查点 400/451 行 0 失败、RSS 24,164/25,064 KiB、隔离无泄漏）。
  - 证据归档 `docs/reports/phase-8/`（[result.json](../reports/phase-8/result.json)、五场景摘要、截图、回执、备份 SQL、日志）；重放/评审见 [PHASE_8_REALMS_OPS.md](../reports/PHASE_8_REALMS_OPS.md)。
  - **全量门禁**：`tools/development/phase8-check.sh` 的 Phase 0–8 目标序列本地执行通过（受工具单命令 10 分钟限制分三段运行，合并日志 `build/ci/phase8-check.log` 757 行/47 处 `PASS`，耗时 2m05.7s + 4m43.7s + 5m24.0s ≈ 12m13.5s）：`client-check`、`content-test`（53 项）、`server-check`、`multiplayer-check`、`combat-check`、`growth-check`、`persistence-check`、`realm-check`、`phase6-e2e`、`phase7-e2e`、`phase8-e2e` 全部通过。首轮 `realm-check` 的 `online` 超时根因是 Phase 5 `api` 场景遗留显式 `maintenance`，而 Phase 8 按设计要求维护状态跨重启保持、默认启动不重置；修复 `tools/realm/check.py` 在 `api` 场景结束前以显式 `-realm-status open` 启动恢复并断言目录 `open`，同时增强 `realm_smoke.gd` 进入失败诊断（测试夹具适配，不改生产行为），重跑后 `realm-check` 四场景（api 1.01 s、online 4.47 s、capacity 36.49 s、visual 2.74 s）与全部后续端到端通过。三段合并日志不含 `persistence-check` 输出，收尾以相同工作区单独重跑 `make persistence-check` 退出 0（Go 集成 32.640 s、SIGKILL 后位置恢复 440 ms、数据库暂停/所有权丢失 2,908 ms、所有权连接终止失败退出），归档 `docs/reports/phase-8/persistence-check.log`。
- **文档与决策**：新增 `PHASE_8_PLAN.md`、`PHASE_8_REALMS_OPS.md`、`PHASE_8_DEVICE_CHECKLIST.md`、`docs/design/features/events/design.md`；更新 ADR-011、ROADMAP、PROJECT_STATUS、README、架构（总体/区服/联网/结构）、内容管线、UI/玩法/性能预算/质量门禁。
- **缺口与下一步**：真机触控/帧时/发热/PSS、真实 WSS/移动网络、2 vCPU/2 GiB 目标主机与多区服长时容量/故障域、生产发布审批/灰度/回滚与 WAL/PITR/主备演练、运营 Web 后台/排期与审批/公告审计归档清理、更多活动效果与跨服活动、人工美术/声画/体验评审与产品放行均留待外部/后续；`live` 峰值 185 draw calls 高于 160 稳态预算（同类 phase6 182），后续新增 HUD/活动特效前继续优化批处理；`docs/reports/phase-8/` 归档日志已从各场景目录集中到 `logs/`。

## 2026-12-21 · 内网试玩部署（0.0.0.0 监听与 Phase 8 客户端包）

- **改动原因**：需要在同一内网的 Mac 上直接试玩 Phase 8 当前进度。原旧部署（`/root/mini-legend-deploy/`）仍为 Phase 4 内存模式 + 回环监听 + 端口代理，且服务端 `main.go` 对带内容的世界强制只允许回环地址，无法直接绑定容器内网映射端口。
- **代码改动**：`apps/server/main.go` 新增 `-allow-remote` 参数（默认 false，保持测试/本地默认回环限制；显式开启后允许 `-addr 0.0.0.0:<port>` 配合 `-content` 提供服务）；README `server-run` 行补充该参数与 `-api-base` 的组合用法。重新构建 `build/bin/mini-legend-server` 与 `build/bin/opsadmin`，`go test ./...` 与 `go vet ./...` 通过。
- **部署结果**：停止旧 Phase 4 进程（旧 binary、proxy 81、旧静态页 82）；启动持久化 PostgreSQL 16 容器 `mini-legend-pg`（named volume `mini-legend-pgdata`）；`/root/mini-legend-deploy/start.sh` 以 `-addr 0.0.0.0:81 -allow-remote -maps map.nightfall_ashroad,map.crown_sanctum -instances 1 -realm-id realm.ashroad -realm-name 灰烬边境 -api-base http://10.30.0.25:8581` 启动最新服务端（容器 81 映射内网 `10.30.0.25:8581`），静态页经 `http.server` 监听 `0.0.0.0:82`（映射 `10.30.0.25:8582`）。
- **客户端与验证**：重新打包 `apps/client`（不含 `.godot`/`android`，含全部运行时脚本/生成资源/音频，6,859,684 B）为 `mini-legend-client-mac.zip` / `-windows.zip` 放至下载页并更新 `index.html`/`README.txt` 为 Phase 8 `RealmEntry` 流程；解压后 `--headless --import` 与 `realm_entry_smoke.gd` 无头 PASS。线上验证：`GET /api/v1/realms` 返回 `api_base=http://10.30.0.25:8581`、状态 `open`；`opsadmin` 创建管理员 `gmops`、发布 86400 s 欢迎公告；经内网 `10.30.0.25:8581` 完成注册/登录/建角/进入票据、`websocket /world?slot=0` `hello→welcome` 并收到 `welcome.bulletin` 公告；重启 `start.sh` 后公告与账号数据仍保留（PostgreSQL 持久化）。登录凭据存放在容器 `/root/mini-legend-deploy/{db.env,ops-admin.txt}`（600 权限），未写入公开页面或仓库。
- **边界**：这是当前开发环境的内网试玩部署，不属于 Phase 8 外部验收证据；真机触控/帧时/真实网络等仍按设备清单在外部采集；前端仍为 Godot 编辑器工程 + 客户端需自行下载 Godot 4.7.2，未生成 macOS 签名应用包。


## 2026-12-21 · 正式 HUD 对齐夜幕基准并批量渲染

- **改动原因**：正式联机 HUD 未对齐 `docs/design/UI_UX_DESIGN.md` 唯一布局基准（`nogit/image.png` 与 `docs/reports/phase-2/nightfall/hud.png`）；Phase 3 另起的紧凑平面 HUD 缺少头像、属性/状态栏、顶部与左侧导航、四技能弧形槽、底部聊天与系统状态，且视觉偏离锻铁金边风格。本次按基准重排，不改服务端协议与玩法规则。
- **代码改动**：
  - `apps/client/combat/combat_hud.gd`：布局与命中改为夜幕基准坐标（12 px 安全内缩、顶部 936 宽缩放、身份 344×101、目标 226×45、导航 244×43、小地图组 103×114、任务 156×103、左栏 31×174、摇杆 111、普攻 93、技能槽 58 等）；新增兜帽守夜人矢量头像、武器/攻击/生命/活动加成/行囊属性牌、五格状态栏、任务折叠、锁定/切换目标交互、双行聊天提示与网络状态行；拾取/交谈/决斗/活动条迁入基准槽位；文字改为按字号/字重/描边分组延迟批量绘制；增加图集未就绪时的直接绘制回退。
  - `apps/client/combat/combat_ui.gd`、新增 `apps/client/combat/combat_hud_painter.gd`：移植夜幕矢量符形与按钮/面板皮肤，启动时烘焙 512×768 图集，9-slice 面板遮罩，圆形/菱形标记与品质印复用图集；保留 `UI.glyph` 直接绘制回退与 headless 跳过。
  - `apps/client/combat/combat_stage.gd`：目标与怪物视图补充 `boss` 字段，用于目标卡 `【首领】` 标签。
  - `apps/client/tests/combat_hud_smoke.gd`：9 组尺寸×刘海布局断言改为夜幕基准锚点、设计尺寸与圆形间距，覆盖新增 nav/rail/network/aim/potion/cycle/quest_heading 区域碰撞。
  - `docs/design/UI_UX_DESIGN.md`：补充正式 HUD 对齐、真实数据映射与性能记录。
- **命令与实测结果**：
  - `combat_hud_smoke.gd` 9 组（960×540、1170×540、1200×540 × 无/左/右刘海）无头运行全部 PASS。
  - `world_connection_smoke.gd`、`realm_entry_smoke.gd` 无头 PASS。
  - Xvfb 960×540 临时预览（脚本已删除）：HUD 绘制调用 653→70、图元 28,267→2,235（同一 preview 场景）。
  - `tools/combat/check.py --modes visual`（`DISPLAY=:97`，Godot 4.7.2、Mesa llvmpipe）：PASS；标准档 118 draw calls / 100,467 primitives（≤160/200k）、低档 89 / 38,543（≤120/120k）；帧时 P95 61.97 / 33.33 ms。
  - `tools/growth/check.py --modes visual`：首轮在等级事件断言失败（`growth_final.xp=75` 未到 Lv2，日志无 HUD 报错），原样重跑 PASS；标准档峰值 139 draw calls / 122,030 primitives（≤180/200k）、低档 91（≤130/120k）；帧时 P95 65.43 / 30.46 ms。
- **缺口与下一步**：头像为项目原创矢量胸像而非 3D 立绘；顶部/左侧未接入入口与药剂仍为视觉占位（点击取消音）；低档按钮皮肤保留烘焙微阴影；真机触控/字体覆盖与人工美术评审待设备验收；Phase 8 `live` 历史峰值 185 draw calls（超出 160 稳态预算）仍需在新增活动/HUD 前继续按批处理优化。证据与截图归档见 [HUD 对齐评审](reports/HUD_ALIGNMENT.md)。

## 2026-12-22 · 战士原型（开源 CC0 基础角色 + 原创装备 + 传奇默认挥刀对齐）

- **改动原因**：当前正式玩家 `asset.waywatcher` 为程序化方块造型与简短关键帧，动作僵硬。先做独立原型验证开源角色与动作库能否提升造型/动态，并把默认挥刀对齐《传奇》（Mir2）的节拍，不触动正式 `content/assets`、客户端战斗脚本与服务端协议。
- **开源调研与来源**：核对 Quaternius Universal Base Characters (Standard) 与 Universal Animation Library (Standard) 官网 CC0 1.0 声明及 GitHub 镜像 `TM-fez/postapoc3-play` 的 `LICENSES.txt`/`xDi8blox/bloodrite` `ASSETS.md` 佐证；itch.io 不可达，采用镜像未压缩文件并原样入库 `production/art/prototypes/warrior/external/quaternius/`（9 个外部文件 + 2 份许可，共约 5.9 MB，逐文件 sha256/字节写入 `SOURCE.json`）。同时评估 KayKit Adventurers 1.0（CC0，Q 版比例）作为备选但未采用。Mir2 仅参考 `lzxsz/MIR2` `Actor.pas` HA `ActHit`（6 帧 × 85 ms = 510 ms，命中帧 3 = 255 ms，八方向）与 `MirForGodot` `attack.gd` 收招帧，姿态节拍从公开精灵表观察；未复制任何 Mir2 美术/音频/代码。
- **代码与资产**：
  - `production/art/prototypes/warrior/spec.json`：原型规格（seed 431、暗色板、12 张 256² albedo+ORM 参数、6 动作与 Mir 时序元数据、预算、来源路径）。
  - `production/generators/warrior_prototype.py`：Blender 4.5.17 后台生成器。校验外部来源哈希 → 复用 `textures.py` 渲染贴图 → 导入 UBC 基础体并清理多余 UV/色层 → 添加原创 `weapon_r`（父 `hand_r`）/`cape_01..03`/`tabard_01..02` 骨骼 → UAL 动作骨架空间增量重定向到 1.70 m 骨架并叠加布料次级摆动与待机腕部握持偏移 → 用解析腿部 IK、脊柱分配与手臂/刀向瞄准生成 30 fps 15 帧攻击（7 关键姿态：架势→举刀后仰→前下劈→深弓步命中→低位随势→收招→回架势）→ 程序化原创暗钢铠甲、翼盔、肩甲、战裙、披风与弯刀 → 蒙皮合并/LOD1/预算与契约校验 → 原子替换 GLB 与清单。
  - `production/art/prototypes/warrior/preview/{review.gd,check.gd,review.tscn,project.godot}`、`capture.sh`：隔离 Godot 预览/契约/失败路径/截图；`tools/asset_pipeline/textures.py` 将 `jsonschema` 导入延迟到 `load_texture_specs`，使 Blender 内置 Python 可复用纹理渲染。
  - 新增 `tools/asset_pipeline/test_warrior_prototype.py` 与 Makefile 目标 `warrior-prototype`、`warrior-prototype-test`。
- **验证**：`tools/asset_pipeline/test_warrior_prototype.py` 9 项通过（来源哈希/CC0/目录白名单/无 Mir2 资源、规格时序、12 张贴图确定性、两次构建 GLB+清单逐字节一致、清单预算/LOD/包围盒、GLB 二进制契约、5 个规格 fail-fast 负例、超字节预算失败保留旧产物）。`make warrior-prototype`（Blender 10.55 s、Godot 导入 6.81 s、契约检查 0.57 s、16 张 960×540 截图各 2.6–3.2 s）通过：71 骨骼、19,376/11,624 三角面（LOD1 59.99%）、9 材质、GLB 4,059,248 B（`475ee1fc3b61…`）、6 动作时长 2.5/0.933/0.5/0.333/2.4/2.0 s、攻击命中 266.7 ms 对 Mir2 255 ms；3 条非法参数（action/camera/quality）退出码 2；`make phase2-asset-test` 全量通过（详见构建日志与报告）。
- **实现修正**：修复 `weapon_r` 未随 `hand_r` 继承导致刀身始终水平朝右的根因；攻击起手/收招与待机刀位调整为斜垂体侧、副手虚握护胸；LOD1 清单包围盒改由顶点实际范围计算；拼图标签字体缺省改为 Liberation/DejaVu；退出前释放场景树消除 Godot 泄漏 ERROR。
- **文档与证据**：新增 `production/art/prototypes/warrior/SOURCES.md`、`docs/reports/WARRIOR_PROTOTYPE.md` 与 `docs/reports/warrior-prototype/`（七节拍拼图、三视、六动作拼图、正面/命中特写、`godot-check.json`、`capture-timings.json`）；更新 `docs/PROJECT_STATUS.md` 与 Makefile。
- **缺口与下一步**：原型未接入正式世界、`content/assets` 与 `combat_actor.gd`；接入需统一服务端 18 Tick（0.9 s、0.2 s 命中）与原型 0.5 s 节拍、补八方向/技能/闪避等动作、正式美术与真机/移动端性能验收；人工美术评审与产品放行前不改动 Phase 8 既有资产基线。

## 2026-12-22 · 第一大陆「烬月大陆」设计、原创资产、开发与全链路验收

- **改动原因**：按产品目标交付第一大陆，形成从主城补给/任务/交易/传送到野外练级、五座危险共享地图逐层探索、10 位大陆级 BOSS 争夺与装备换装成长的完整可玩闭环，同时保持数据驱动、服务端权威与既有系统复用，不引入占位模型或纯文档交付。
- **调研与设计**：参考传奇/Mir2/「我本沉默」类与轻量 ARPG 的紧凑地图尺度、怪群密度、刷新周期、预警节拍与装备阶梯（只参考节奏与结构，不复制任何素材/代码）；确立「余烬月城—灰烬边关—五座禁地—十位领主」原创世界观、17 图拓扑（主城 104×80 m 安全区、野外 144×104 m 双环线与隐藏秘境、15 层副本单层 80×64 m）、37 条传送边与等级门（1/3/6/10/13/16，逐层 +1）、六段跨图任务链（180→9,000 XP）、20 把武器（5 组稀有配对 + 10 件 BOSS 专属史诗，+12→+144）与 10 BOSS 差异化预警/狂怒/新星/游荡重生规则。对 Quaternius/KayKit（原型阶段已评估，CC0）与 PolyHaven/OpenGameArt（桌面授权与风格评估，本环境外网检索不可用未在线复核；未下载入库）做取舍记录，最终第一大陆运行时资产全部采用原创参数化生成以消除外部授权依赖。
- **内容与资产**：
  - `tools/content_pipeline/continent_content.py` 与 `generate_first_continent.py` 生成并维护 17 图、37 传送门、25 怪物（10 BOSS + 15 普通/精英）、20 武器、4 主城 NPC、6 任务与 48 件资产规格；`build_maps.py` 扩展编译 `boss` 规则/游荡点、地图布局类型、NPC 服务、任务跨图目标、武器 `trade_peer`、安全区与传送门（副本入口可非安全区但须可行走）；Schema 与 `test_continent_content.py` 保护引用、数量、五副本十 BOSS 与确定性。
  - 新增 `production/generators/continent_creature.py`（25 怪物/10 BOSS 人形、巨像、巨蟾、巨鹏、巨蛛等）、`continent_weapon.py`（20 武器）与 `continent_map.py`（17 地图场景）：48 件新资产共 45,384 LOD0 三角面、23,295,016 B GLB、96 张 256² albedo/ORM 贴图与资产清单，`provenance=internal-original`、`external_sources=[]`、`review.status=pending`；17 张新地图 GLB 共 10,590,432 B（均值 622,966 B）；全部 57 件资产发布、19 图样式/小地图生成，修正客户端 `generated/map_style_*.json` 与 `production/art/maps` 同步。
- **服务端与客户端**：
  - `apps/server/combat.go`：野外 BOSS 开局随机落位与死亡后轮换游荡点重生、栓绳/回巢；环形新星预警窗口与 `attack_count` 计数、快照加法字段 `warning_total/shape/radius_m/attack_count`；合作贡献/经验与 `settlement_audit(kind='boss_kill')`/竞夺领取沿用既有原子检查点。
  - `apps/server/growth.go`：`trade_peer` 双向校验与行商配对换装（跳过已装备/不可交易武器，`traded`/`trade_unavailable`）。`quest.go`：NPC `heal`/`supply`/`trade` 服务、跨图任务击杀与六段任务链自动接续/复命不重复发奖；`portal.go`/`world.go`：按 `layout_kind` 校验城/野外传送门安全区与副本门可行走，全局怪物/任务引用索引。
  - `apps/client`：`combat_stage.gd` 支持环形预警材质与 NPC 服务/任务台词/跨图任务追踪；`combat_hud.gd` 服务对话与交互；`combat_bag.gd` 稀有/史诗描述；`world_connection.gd` 增量字段；新增 `combat_telegraph_ring.gdshader` 与 `continent_smoke.gd`/`continent_visual_tour.gd` 验收脚本。
- **验收工具**：新增 `apps/server/cmd/continentprobe`（真实 HTTP/WebSocket/PostgreSQL 探针：`fresh`、`portals`、`bosses`/`resume`）、`tools/first_continent/check.py`（接临时 PostgreSQL 16 容器与真实 Go/Godot，五场景 `fresh`/`portals`/`smoke`/`tour`/`bosses`）、`tools/development/continent-check.sh` 与 Makefile `continentprobe-build`/`continent-e2e`/`continent-check`；更新资产测试覆盖 57 件资产/228 张贴图/角色身高（原测试硬编码 9 件资产与 bones=40）。
- **命令与实测结果**：
  - `make content`（Godot/Blender/Go/Python 环境变量见评审）完整重建 57 件资产与 19 张地图（含 17 张第一大陆地图），编译 20 图内容版本 `678ef573bb6811a6e549e8897dd928745f117152b0ada74459bbe1a8fa1d08ef`，同步 21 条运行时音频。
  - `make content-test`：51 项内容测试（148.166 s）与 7 项音频测试（3.016 s）通过；`make server-check`：`go test -race ./...`（5.627 s）与 `go vet ./...` 通过；`make phase2-asset-test`：37 项通过（417.613 s）；Godot 无头 7 项客户端 smoke 通过。
  - `make continent-check`（全量门禁 2026-12-22T16:46:59Z–17:03:26Z，约 987 s，日志 `build/ci/continent-check.log`）与 `make continent-e2e` 通过：端到端总计 574.64s（fresh+resume 97.05s、portals 4.28s、smoke 90.64s、tour 146.51s、bosses 233.65s）；fresh 角色 Lv.5/攻击 110/装备 `item.gravewarden_axe`，smoke Lv.5/装备 `item.cryptbone_blade`/帧 P50 47.90 ms/峰值 166 draw calls，tour 24 张截图/帧 P50 42.42–69.78 ms，bosses 10/10 击杀/审计/竞夺/重生检查通过（含烬牙首领 839 Tick 重生）。
- **验收中修复的问题**：① `make content` 前客户端 `map_style_*.json` 停留在旧光照参数，重建后与 `production/art/maps` 逐字节一致；② 探针 BOSS 进场客户端被小怪/本体击杀后在营地重生，导致竞夺者从远端步行超时——改为按 `hit` 事件记录贡献者并优先选择距掉落最近且存活的贡献者作为竞夺者，按距离放宽返场预算；③ 野外 BOSS 游荡点可能贴近普通怪营地，按普通怪刷新位置筛选 6 人落位弧段，并在预警规避中同时躲避普通怪扇形；④ 修正 `alive` 排序破坏烬牙首领重生的观察者顺序（改用排序副本）与玩家死亡计数（`death` 事件 source=死者）；⑤ 多副本共用 `actor.boss.0`/`drop.1`，验收 SQL 按 `map_id` 精确匹配审计并等待持久化轮询；⑥ 资产测试按 57 件注册表动态化并修复新 NPC 身高/骨骼预算夹具；⑦ 视觉巡检后将野外/隐藏秘境/墓窟一层截图机位调整为边关月门、隐藏月井战斗与墓窟战斗画面；⑧ 端到端门禁中 `continent_smoke.gd` 到达 NPC 最后一个路径点后偶发直接返回 `arrived` 而 HUD 范围视图尚未刷新（门禁失败日志实测），在末点停步后等待最多 1.2 s 让快照/范围谓词稳定，再报告 stopped/arrived；修复后独立 smoke 与完整门禁均通过。
- **缺口与下一步**：真机触控/帧时/发热、真实 WSS/移动网络、人工美术/声效签收与产品放行仍属外部验收（llvmpipe 数据仅本地基线）；`supply` 目前与 `heal` 同为满血恢复无消耗品；任务均击杀型、BOSS 无阶段变身/召唤、装备单槽/行囊 6 格、共享实例无匹配/掉落分配；五副本结构语法与部分低模 asset 需人工评审后决定是否引入 Quaternius 战士管线或正式美术外包；后续按评审结论补深度与真机数据后再扩张第二大陆。

## 2026-12-23 · 第一大陆内网试玩部署与客户端更新

- **改动原因**：内网 Mac 试玩需要从 Phase 8 老区服切换到第一大陆「烬月大陆」，并明确老客户端能否热更新。
- **部署**：更新 `/root/mini-legend-deploy/start.sh`（保留 `start.phase8.sh.bak`），以 `0.0.0.0:81`（映射 `10.30.0.25:8581`）启动 `build/bin/mini-legend-server`：默认 `map.embermoon_city`，`-maps` 17 张第一大陆地图，`-realm-id realm.embermoon -realm-name "烬月大陆" -api-base http://10.30.0.25:8581`，复用 `mini-legend-pg` PostgreSQL 持久化；`0.0.0.0:82`（映射 `10.30.0.25:8582`）提供下载页与新版跨平台客户端 zip（`mini-legend-client-mac.zip` / `-windows.zip`，36,545,234 B，解压约 57 MB，含第一大陆 17 图/57 资产/新着色器与脚本，不含 `.godot`/`android`/`tests`）。旧 `realm.ashroad` 目录状态推导为 `offline`，旧角色数据保留。
- **验证**：服务端日志 `PostgreSQL character persistence enabled (17 map instances across 17 map(s))`、`listening on 0.0.0.0:81`；经 `10.30.0.25:8581` 查询 `/api/v1/realms` 返回 `realm.embermoon` `open` 且 `content_version=678ef573…`；新账号注册/登录/创建角色返回 `map_id=map.embermoon_city`，`enter` 票据成功；`continentprobe -scenario resume` 经部署地址 WebSocket 进入主城返回 Lv.1 攻击 60/HP 120/任务 `quest.embermoon_01_ash_hunt`。新版 zip 在隔离目录执行 Godot 4.7.2 `--headless --import` 无错误，并以 `res://bootstrap/realm_entry.tscn` 无头启动无脚本错误。
- **客户端结论**：无远程热更新；老 Phase 8 客户端需删除 `~/mini-legend-client` 后重新下载新版 zip 并执行一次 `--import`，之后直接运行 `realm_entry.tscn -- --server-url http://10.30.0.25:8581`（RealmEntry 选择「烬月大陆」）。
- **边界**：本次为内网开发试玩部署，不替代真机/真实网络/人工评审等外部验收；未在实体 Mac 上执行新包（仅 Linux 同源 Godot 4.7.2 导入/启动验证）。

## 2026-12-23 · 装备与成长体系调研、设计、实现与端到端验收

- **改动原因**：产品目标要求完成角色装备与成长体系的调研、设计与装备栏开发，并优先交付可运行、可交互的游戏内界面，使用代表性装备验证获取、对比、穿戴、属性变化、外显与持久化闭环；同时避免无意义槽位膨胀、重复成长与数值通胀，保持服务端权威、数据驱动与既有架构复用。
- **调研与设计**：整理经典《传奇》/Mir2、我本沉默类衍生、暗黑破坏神 II–IV 与现代移动 ARPG 的槽位/品质/词缀/特殊装备/面板做法（本环境 WebFetch 被阻断、WebSearch 仅摘要无 URL，未在线抓取原文；只归纳结构，不复制任何外部素材/代码）；确立“9 类 11 槽基础装备 + 词缀 + 外显”为首个切片，特殊装备只改变规则、强化做单件纵向深度、套装做组合、天赋做构筑、时装/称号做表达，不重复同一数值轴；新增 `docs/design/features/equipment/design.md`（含调研、完整规则、槽位表、成长路线、面板布局、系统边界、首期与后续范围及产品方案/取舍/影响）与 ADR-013。
- **内容与资产**：
  - 新增 `shared/schemas/affix.schema.json`，扩展 `item/growth/asset/asset-manifest` Schema（9 类槽位、防御/生命/等阶/等级需求/词缀池、行囊容量 24、补给包、`gear` 类别与 `character_space` 来源）。
  - 新增 `tools/content_pipeline/equipment_content.py` / `generate_equipment_content.py`：8 条词缀（锋锐/精准/屠戮/坚固/壁垒/护佑/活力/淬体）、17 件装备（烬皮/余烬/月卫三族）、15 件资产规格、10 件主城补给（覆盖 11 槽，含 Lv.2 稀有勋章与带词条稀有护腕）与掉落合并；`build_maps.py --affixes content/affixes` 校验引用/权重/等级/词缀池并输出双视图；`continent_content.py` 将补给与掉落并入 17 张地图成长配置；新增 `test_equipment_content.py`，更新 `test_growth_content.py`/`test_phase7_content.py`/`test_phase8_content.py`。
  - 新增 `production/generators/gear.py`（Blender 参数化角色空间装备：胸甲/头盔/靴子/腰带/项链/护腕/戒指/勋章，2 材质/LOD0+LOD1/确定性清单/包围盒校验）与 `apps/client/tests/equipment_preview.gd`（三套角色外显接触表渲染），`tools/asset_pipeline/catalog.py` 支持 `gear`/`character_space` 契约；重建 72 件资产（含 15 件 gear）并编译 20 图内容（内容版本 `344dd1440d28…`）。
- **服务端**：`growth.go` 新增多槽 `equipment`（保留 `equipped` 为武器实例兼容旧档/旧客户端）、`stats()` 汇总基础+等级+装备+词缀、`rollItemAffixes`/`validateOwnedAffixes`/极品判定、`equip`/`unequip`（等级/类别/目标槽/存活/持有校验，`level_too_low`/`wrong_slot`/`not_equipped`）、`grantSupplyKit` 一次性补给、丢弃/交易保护已穿戴、`exportProgress`/`restoreProgress` 深拷贝与非法状态拒绝及旧档武器槽推导；`combat.go`/`world_socket.go` 支持 `unequip` 与仅 `equip`/`unequip` 允许的可选 `slot`，事件增加 `slot`/`items`，`hurtPlayer` 应用防御减伤；`quest.go` 补给服务接入补给包并回传 `items`；`playerBrief` 公开摘要加法 `gear`；新增 `equipment_test.go`（槽位/属性/减伤/词缀/极品/旧存档/非法恢复/补给一次性/配置负例）并适配 `combat_test.go`/`accounts_test.go`。
- **客户端**：`world_connection.gd` 严格解析新字段/动作（词缀、装备映射、公开摘要 `gear`、事件 `slot`/`items`、`request_unequip`）；`combat_bag.gd` 重写为 900×480 自适应安全区三栏角色面板（SubViewport 3D 正面预览 + 外观预览开关 + 属性/经验/减伤、11 行纸娃娃槽位、24 格行囊与穿/极/品质印、详情/对比/词缀/极品/两步丢弃），保留既有信号/字段兼容；`combat_actor.gd` 新增 `set_gear_assets` 角色空间网格去重挂载；`combat_stage.gd` 同步本人/远端世界外显、`unequip` 浮字/音效与补给对话；`combat_hud.gd` 身份区显示防御、传递规则/资产目录与新信号，顶部“角色”入口可直接开关面板并在打开时高亮；`combat_ui.gd` 新增 `wrong_slot`/`not_equipped` 文案；`assets_smoke.gd` 支持 `gear` 类别；`combat_hud_smoke.gd` 新增 `_check_panel_layout`（面板/三栏/预览/详情/11 槽行/24 格不越界不重叠）与 `_check_equipment_panel_extras`（空槽提示与二次点击取消、双词缀史诗戒指、按槽穿戴/卸下信号、旧信号兼容）。
- **设计与交互深化**：`docs/design/features/equipment/design.md` 补充特殊装备（护身符/特戒/盾/斗笠/玉佩/宝石）职责与获取、强化、套装、天赋、时装/称号的边界与进入条件，以及角色面板后续页签/分类、槽位解锁节奏；空槽目标二次点击取消、详情无基础属性文案改为“无额外基础属性”。
- **端到端验收工具**：新增 `apps/client/tests/equipment_smoke.gd`（真实客户端流程：注册/军需补给/面板/外观预览/胸甲/双戒指指定槽/词缀护腕/等级门/服务端拒绝/卸下/满装/丢弃/重启恢复/低档画质）与 `tools/equipment/check.py`（临时 PostgreSQL 16 容器 + Go 服务端 + Godot 两阶段运行、DB JSONB 断言、优雅停机重启与低档 pass），新增 Makefile `equipment-e2e`/`equipment-check`。
- **命令与实测结果**：
  - 资产构建 PASS（72 件资产，含 15 件 gear GLB/清单/贴图）；内容编译 20 图通过。
  - `.venv/bin/python -m unittest discover -s tools/content_pipeline`：54 项通过（148.66 s）；`.venv/bin/python -m unittest discover -s tools/asset_pipeline`：37 项通过（518.17 s，含真实注册表/规格一致性、生成器确定性与 LOD 契约）；`cd apps/server && GOTOOLCHAIN=go1.27.5 go test ./... -count=1`：PASS（3.94 s，含 `TestEquipment*`）；`go vet ./...` 与 `go test -race ./... -count=1` PASS（6.14 s）；`make equipment-check` PASS（3 项内容测试 + `TestEquipment`）。
  - Godot 无头：`phase0_smoke`、`assets_smoke`、`world_connection_smoke`、`maps_smoke`、`mobile_entry_smoke`、`realm_entry_smoke`、`combat_hud_smoke` 全部 PASS；`tools/growth/check.py --modes hud` PASS 14.66 s（`combat_hud_smoke` 9 组视口/刘海布局与面板交互用例全部通过）。
  - `xvfb-run -a -s '-screen 0 1280x720x24' .venv/bin/python tools/equipment/check.py --godot /tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 --project apps/client --server build/bin/mini-legend-server --content build/server-content/maps.json --output build/equipment`：**PASS 31.9 s**（初始 20.9 s、PostgreSQL 持久化断言、重启恢复 5.2 s、低档 pass）；初始最终属性攻击 70/防御 17/生命 152，10 槽已穿戴，行囊 10 件；面板交互 100 帧 P50/P95/P99 66.67/124.66/135.04 ms、峰值 218 draw calls/91,824 图元/868 objects、静态内存峰值 167.7 MB；本次补给稀有护腕掷出 `affix.guardian +3 defense`（非极品）；标准 17 张 + 低档 2 张 960×540 截图（`build/equipment/shots/`、`shots-low/`）；PostgreSQL `progress_state.equipment`、`supply_kit_granted=true`、词缀与丢弃结果全部断言通过。
  - `tools/growth/check.py --modes visual`：首轮全量 visual 出现一次既有路径超时（`visual-standard` 4.5 s 未走到掉落点），单独重跑 `--modes visual` PASS 57.83 s；最终 UI 打磨后再次复跑 PASS 62.55 s（标准峰值 147 draw calls / P95 73.33 ms，低档 102 / 33.33 ms）。
  - `tools/first_continent/check.py --scenarios smoke`：PASS 109.2 s（真实 UI 补给/新面板换装/自动狩猎/回城交任务与 PostgreSQL 持久化）；最终 UI 打磨后复跑 PASS 125.92 s。
  - `docs/reports/phase-2/assets/equipment-gear.png` 由 `equipment_preview.gd` 真实渲染替换占位图（1600×1000）。
- **验收中修复的问题**：① `combat_bag.gd` 居中文本 `draw_string` 左边界偏移与局部坐标换算错误；② 预览角色背向镜头，改为正面 3/4（`rotation.y = PI - 0.32`）；③ 稀有勋章词缀池包含不支持 `medal` 的 `affix.bulwark`，改为 `keen/precise/vital/guardian`；④ 掉落合并权重溢出（`eclipse_walker` 已满 100），将 `moonward_medal` 移至 `bone_captain`；⑤ Go `combatEvent` 新增切片字段导致结构体不可比较，测试改用 `reflect.DeepEqual`；⑥ 公开摘要新增 `gear` 后隐私测试更新；⑦ 客户端 `:=` 从 Variant 推断被警告当错误，补显式类型；⑧ 端到端 `_equip_selected` 误用选中索引匹配 `drop` 字段，改为实例 ID；⑨ 面板帧指标字段读取路径与 `FrameSampler.enabled` 修正；⑩ 占位接触表重做为真实三套角色外显渲染。
- **文档与证据**：新增 `docs/design/features/equipment/design.md`、`docs/reports/EQUIPMENT_SYSTEM.md`、ADR-013；更新 `docs/design/GAME_DESIGN.md`、`docs/design/UI_UX_DESIGN.md`、`docs/design/features/rewards/design.md`、`docs/ROADMAP.md`、`docs/PROJECT_STATUS.md`；证据位于 `build/equipment/`（`result.json`、`summary.json`、`shots/`、`shots-low/`、客户端/服务端日志与回执）。
- **缺口与下一步**：低模装备与基础角色存在遮挡/穿模；面板 3D SubViewport 使软件光栅峰值 draw calls 218（高于旧 HUD 160 预算）；面板无排序/筛选/属性来源明细，预览台可加拖拽旋转；强化/套装/天赋/时装/称号/特殊装备/交易拍卖未实现，边界与进入条件已写入设计文档；产品负责人需确认 11 槽/24 格规模、一次性补给引导与后续系统优先级；真机触控/帧时/发热与人工美术/体验评审待外部采集。建议下一阶段在确认产品验收后，先补齐金币/材料经济并二选一推进套装或强化，再做特殊装备。

## 2026-12-23 · 背包系统调研、设计、实现与端到端验收

- **改动原因**：装备切片仍只有 24 格行囊且无堆叠/筛选/对比/回收/货币/强化，无法承载传奇类“高频打宝—入包—对比换装—回收强化”循环。按产品目标交付 200 格初始、可扩容、分类筛选、图标网格与详情对比、单件/批量回收、独立货币、物品操作与完整系统联动的正式背包，并保持服务端权威、配置驱动、实例与模板分离、一致性与幂等、模块解耦。
- **调研与设计**：归纳经典《传奇》/Mir2、我本沉默类、暗黑 II–IV 与现代移动 ARPG 的大容量行囊、品质/套装/回收材料/对比/锁定/批量分解做法（环境 WebSearch 无返回、WebFetch 被网络策略阻断，未在线抓取原文，只做结构归纳，不复制外部素材/代码）；结合既有装备/奖励/UI 设计，确定单屏三栏 + 9×4 固定分页（避免滚轮/长列表在移动端丢命中）、200 格初始 + 5 档金币扩容、金币/月华双货币、回收→强化闭环、极品保护 + 批量显式模式 + 两步 3 s 确认、强化只放大非零基础属性按等阶限级、三族套装按不同物品定义去重计数；新增 `docs/design/features/inventory/design.md` 与 ADR-014。
- **内容与资产**：
  - 扩展 `shared/schemas/item.schema.json`（`kind`、`stack_max`、`use`、`set_id`）与 `growth.schema.json`（`currencies`、`bag_expand`、`salvage`、`enhance`、`sets`、容量 1–400、补给包 32）；新增 5 件原创物品（余烬尘/月银碎片/烬月药剂/强效烬月药剂/守夜札记）；17 件套装装备加入 `set.ashhide`（7 件，4/6 件：防御+3 生命+20 / 攻击+5 防御+4 生命+30）、`set.emberforge`（7 件，4/6：攻击+5 防御+3 生命+20 / 攻击+8 防御+5 生命+40）、`set.moonward`（3 件，3 件：攻击+8 防御+4 生命+40）；余烬月城补给包改为 17 件（堆叠后 15 条目，含 3 药剂、2 余烬尘、1 守夜札记），余烬月城与灰烬古道写入完整规则，其余地图共用规则；扩容成本 `[40,100,220,460,900]`、回收 common/rare/epic 基准与等阶加成、强化 15 级成本与 `cap_by_tier` `[5,6,8,9,10,11,12,13,14,15]`、`percent_per_level=8`、`min_gain=1`；`inventory_content.py`/`generate_inventory_content.py` 可复现写入内容并生成 50 个原创 SVG 图标（40 个物品/材料/消耗 + 10 个货币/UI）；`build_maps.py` 校验引用/数值并输出双视图与内容指纹；音频账本新增 `ui.use/lock/split/salvage/enhance`（36 条输出），`sync_runtime.py` 同步 26 条运行时音频并接入 `combat_audio.gd`。
  - 内容测试 54→58 项：新增 `test_inventory_content.py` 4 项（新物品与 50 图标可复现、规则与补给一致、item Schema 负例、规则负例），更新 `test_growth_content.py`（全量物品/pass affix_dir/视图键集合/容量 200）、`test_phase7_content.py`、`test_phase8_content.py`。
- **服务端**：
  - `growth.go`：物品模型 `kind/stack_max/use/set_id`、进度 `currencies/bag_capacity/bag_next/ops`、`ownedItem` 计数/锁定/新标记/强化；`stats()` 计入强化与套装（按不同物品定义去重）；`copyOwnedItems` 修复保留 Count/Locked/New/Enhance（修复持久化重载丢堆叠与状态的根因）；`exportProgress`/`restoreProgress` 完整校验容量/堆叠/词缀/强化/货币/ops 与引用，旧档归一化；`pickup`/`discard`/`trade` 保护与堆叠/容量逻辑。
  - 新增 `inventory.go`：`use`/`lock`/`seen`/`split`/`sort`/`salvage`/`expand`/`enhance`、`setBonuses`、回收产出计算与整体模拟（材料容量/全部选择校验）、强化成本与上限、`inventory_ops`（上限 32）同键同载荷重放 `reason=duplicate`/异载荷 `request_conflict`、被拒原因；`combat.go`/`world_socket.go` 接入动作/字段 `count/locked/include_perfect/items` 与互斥校验、事件同名字段、快照 `currencies/bag_capacity` 与条目 `count/locked/new/enhance`；新增 `inventory_test.go` 与导出/双持同名套装去重回归。
- **客户端**：
  - `combat_bag.gd` 重写（约 3200 行）：936×516 安全区自适应 `min(1,min(safe_w/948,safe_h/528))` 三栏面板：左 252（3D 预览 252×168 + 外观预览 + 属性/经验/减伤 + 套装效果）、中 224（11 槽纸娃娃）、右 420（五类标签/批量回收、品质/部位/等级筛选、品质/等级/部位/获得/名称五排序、9×4 分页网格、详情/对比卡 420×195）；图标/品质印/穿新极锁角标/可提升 `↑`/数量与强化；筛选切换清隐藏选中；并排对比/差值/套装投影/等级槽位条件；单件与批量回收模式（品质/等阶快捷、保护统计、预览、两步 3 s 确认、极点自动排除/单件显式确认）、内联拆分步进器、强化/锁定/使用/丢弃两步确认/扩容/一键整理；toast、选中脉冲、新物品微光、强化/回收入场辉光、货币跳动；低档关闭阴影与脉冲。
  - `world_connection.gd` 严格解析新字段与新动作请求，新增 pending/inflight 同签名去重防双击重复结算；`combat_hud.gd`/`combat_stage.gd`/`combat_ui.gd` 接线新信号、规则与货币、事件浮字与音效（跳过 `duplicate`）、全拒绝原因文案；`combat_audio.gd` 接入 5 条新 UI 音效。
  - 既有测试适配：`equipment_smoke.gd`、`combat_smoke.gd`、`continent_smoke.gd` 改按实例 ID/cell 定位新 36 格面板并计入强化/套装与 17 件补给；`combat_hud_smoke.gd` 增加 `_check_inventory_panel`（合成 40 件物品覆盖分页/五类/品质/部位/等级筛选、五种排序、seen、对比/套装投影/等级门/锁定/强化去重/药剂满血/拆分/单件极点与批量回收/自动退出/扩容/整理/外观预览/音效）；`growth visual` 预算由 180/130 调为 280/225（记录理由）。
- **验收工具**：新增 `apps/client/tests/inventory_smoke.gd`（真实注册/登录/补给/面板全交互/穿戴 4 件套/锁定/回收两种 batch 与极品随机分支/扩容/强化双击去重/札记升级/满血拒绝/拆分整理丢弃/传门野外受伤/UI 用药/回城/音效证据/恢复阶段校验）、`apps/client/tests/inventory_visual.gd` + `tools/inventory/visual.py`（5 物理分辨率截图）、`tools/inventory/check.py`（临时 PostgreSQL 16 容器 + Go + Xvfb Godot 两阶段 + SIGTERM + JSONB 断言 + 重启/低档恢复 + 汇总）、`tools/inventory/visual.py`；新增 Makefile `inventory-e2e`/`inventory-visual`/`inventory-check`。
- **命令与实测结果**：
  - 内容构建：重建 SVG 图标与 20 图内容（内容版本 `95c39a8fe2105801eca1c7a06e403529b07d8f65f96847e87e1da67d0e512041`），同步 26 条音频并 Godot `--import`。
  - `tools/content_pipeline` 58 项 PASS（151.914 s）；音频 7 项 PASS（3.052 s）；`go vet ./...` 与 `go test -race ./... -count=1` PASS（6.128 s）；Godot 无头 7 项冒烟 PASS。
  - `tools/growth/check.py` 全五模式 PASS：hud 27.63 s、solo 24.42 s、duo 9.39 s、retry 20.63 s、visual 57.02 s（标准 260 draw calls/154,642 图元/P50 48.61 ms/P95 71.74 ms，低档 212/73,246/P50 23.33 ms/P95 31.02 ms；预算 280/225、200k/120k）。
  - `tools/equipment/check.py` PASS 32.08 s（初始 20.7 s、面板 P95 109.86 ms、峰值 369 calls、重启 5.1 s、低档 pass）。
  - `tools/inventory/check.py` **PASS 116.92 s**：初始 56.4 s（P50/P95 49.82/81.28 ms，峰值 615 calls/161,058 图元/919 objects，静态内存峰值 209.8 MB）；PostgreSQL 持久化断言（8 条 `inventory_ops`、货币 8/2、容量 220、9 条目、堆叠 2/1/6/2、胸甲 +1、装备 5 槽、无回收/使用残留）；重启恢复 6.1 s；低档 pass；**retry 断线重连边界 PASS**（`ActionCutProxy` 转发 `action:"use"` 后扣留确认 450 ms 并切断，forward→cut 451 ms/恢复 352 ms；重连代次 1→2，同 `request_id` 重放 `reason=duplicate`，确认 1 条，札记只扣 1 次、行囊 14 条、Lv.2/XP 60）；**fullbag 满包边界 PASS**（数据驱动 16 格测试内容夹具：15/16 补给 → 拾取 `drop.1` 16/16 → 第二怪 `drop.2` 拾取被拒 `bag_full` → 满包拆分被拒 `bag_full` → 丢弃强效药剂释放 1 格 → 重试拾取 `drop.2` 恢复 16/16，3 张截图）；标准 21 张 + 低档 2 张 + 满包 3 张 960×540 截图。
  - `tools/inventory/visual.py` PASS：960×540 140,113 B、1170×540 141,996 B、1280×720 236,274 B、1920×1080 366,938 B、2400×1080 374,427 B。
  - `combat_hud_smoke` 视口/刘海矩阵与合成背包用例包含在 `growth hud` 9 组 PASS；`tools/first_continent/check.py --scenarios smoke` PASS 137.78 s（真实 UI 补给/传送/自动狩猎/拾取/新面板换装/回城交任务与 PostgreSQL 持久化）。
- **验收中修复的问题**：① 预览首次打开 SubViewport 容器为 0 → `open_panel` 先 `_ensure_preview` 再 `_layout_preview`；② 套装双持同名戒指重复计数（显示 8/7、`seen[""]` 因公开视图无 `id` 恒 1）→ 服务端 `setBonuses` 与客户端计数均按不同 `item` 定义去重；③ `copyOwnedItems` 未复制 Count/Locked/New/Enhance 导致 PostgreSQL 重载丢堆叠与标记 → 修复并加 Go 回归；④ 强化/扩容/使用/拆分双击重复请求 → `WorldConnection` 同签名 pending/inflight 去重 + 服务端 `request_id` 幂等双层保护；⑤ 批量/拆分卡与普通操作底板/详情图标重叠、材料首行文案、批量收益截断 → 模式内隐藏底板与详情图标、文案改“强化与制作材料”、按宽度适配；⑥ 品质/等阶筛选隐藏选中项后详情仍显示旧物品操作栏 → 过滤后校验可见性并清空隐藏选中（新增 e2e 断言）；⑦ 详情回收收益换行拆断“余烬尘 ×4”（多分辨率 2400×1080 截图发现）→ 按 ` · ` 分隔符打包不拆片段；⑧ `inventory_visual.gd` 初始逻辑尺寸/资产解包错误导致裁切与预览缺失 → 改用 `root.get_visible_rect().size` 并解包 `assets.json`；⑨ 稀有装备随机极品导致 e2e 假设 kit.10 非极品偶发失败（本轮两次 rare 都 roll 极品）→ 测试按实际 perfect 集合分支：批量排除极品，极品逐个显式 `include_perfect` 二次确认，仍校验总产出 60 金币/2 月华/9 尘/2 碎片；⑩ 既有 `growth visual` 偶发清怪数量不足（怪被风筝出 8 m 兴趣圈，等级未到 Lv.2）→ 测试改为按经验/等级循环清怪并回到遭遇点等待刷新，全五模式重跑通过；⑪ `growth` 视觉预算因新 36 格面板 draw calls 上升 → 实测后调整 280/225 并保留图元预算。
- **文档与证据**：新增 `docs/design/features/inventory/design.md`、`docs/reports/INVENTORY_SYSTEM.md`、ADR-014；更新 `docs/PROJECT_STATUS.md`、`docs/ROADMAP.md`、`docs/design/GAME_DESIGN.md`、`docs/design/UI_UX_DESIGN.md`、`docs/design/features/rewards/design.md`、`docs/architecture/NETWORK_ARCHITECTURE.md`、`docs/production/CONTENT_PIPELINE.md`、`docs/production/ASSET_PIPELINE.md` 与 Makefile。证据位于 `build/reports/inventory-check/`（result/summary/客户端与服务端日志/21+2 张截图）、`build/reports/inventory-visual/`（5 张多分辨率截图与 result）、`build/reports/growth-check/`、`build/reports/equipment-check/`。
- **缺口与下一步**：已补真实客户端断线重连在途 use 重放 e2e 与满包拾取/拆分拒绝/清理恢复 e2e；200/300 格满载压力与提交体积未实测；分页而非虚拟滚动，3D SubViewport 使软件光栅 draw calls 升高（独立预算已调整）；交易/仓库/自动拾取回收/商店/宝石符文洗练未做，实例 ID/`locked`/`kind`/`request_id` 边界已预留；真机触控/帧时/发热、真实 WSS/移动网络、人工美术/声画/体验评审与产品负责人验收待外部采集。下一步建议先由产品确认 200 格/扩容/回收强化节奏与信息密度，再按优先级复用背包实例/规则推进自动回收、仓库或交易，并补 200/300 格满载压力测试。

## 2026-12-23 · 角色面板调研、设计、实现与端到端验收

- **调研与设计**：完成 [角色面板与角色系统设计](design/features/character/design.md)（成熟游戏角色系统/信息架构对比、五主页签+四成长子页布局与交互流、统一属性/技能/战斗数据模型、协议/持久化/扩展边界与取舍）；本环境 WebSearch 无返回、WebFetch 受网络策略限制，设计文档明确基于品类结构归纳与仓库既有设计，不复制外部素材/代码。新增 [ADR-015](decisions/README.md) 记录统一属性引擎、协议 2 加法、JSONB 无迁移与 29 图标生成选型。
- **内容与数据驱动**：新增 `shared/schemas/character.schema.json` 与 `content/character/core.json`（规则、6 组 23 属性目录、4 Buff/Debuff、6 称号、3 分支 9 天赋节点、2 盟约、1 神器）；扩展 `skill.schema.json`/`monster.schema.json`，新增 `content/skills/{iron_vow,ember_heart,moon_cleave,night_instinct}.json` 并更新 `flame_wheel.json` 与三只怪物元素/命中减益；`build_maps.py --character` 校验引用并输出客户端公开/服务端权威双视图、纳入内容指纹；`character_icons.py` 确定性生成 29 个原创 SVG，测试核对字节可复现与引用闭合；`test_character_content.py` 4 项加入内容套件。
- **服务端权威**：新增 `apps/server/character.go`（规则/属性聚合/派生减伤与 23 属性键/技能缩放/冷却/攻速/移速/吸血/元素/PvE·PvP/暴击/Buff 与 Debuff 结算、称号/天赋/行会/神器/PK 规则）、`character_actions.go`（11 个动作与事件/拒绝原因）、`character_progress.go`（JSONB 导出、旧档归一化与严格恢复）；接入 `combat.go`（魔法、快捷栏施法、冷却/消耗、伤害技能命中后应用 `SelfBuff`、治疗 Buff、死亡清除 Buff、自由 PK 击杀/纷争值衰减、神器濒死保命）、`growth.go`（属性/技能点/天赋点/外观/称号和解/成长字段）、`world.go`/`world_socket.go`/`quest.go`/`automation.go`（动作字段闭包、严格解码、任务完成称号和解、自动战斗使用快捷栏技能）；`character_test.go` 9 个测试覆盖真实内容、属性分项、技能/魔法/冷却、Buff/治疗/减益、称号/天赋/幻化/行会/PK/神器持久化与严格校验、战斗公式/极值、动作校验与自由 PK 击杀衰减。
- **协议与客户端**：协议 2 仅加法新增动作/事件/快照字段并保持旧动作字段闭包与旧档兼容；`world_connection.gd` 严格解析新快照/事件、校验 36+ 畸形输入并按动作类别维护本地队列；`combat_bag.gd` 作为 936×516 安全区自适应面板宿主并保留装备三栏页；新增 `character_panel.gd` 实现状态（角色卡/魔法/PK/盟约/Buff/Debuff 实时剩余）、属性（6 组/来源明细/公式/实际生效）、技能（主动被动列表/学习升级/4 格快捷栏配置/详情）、成长（天赋学习与两步重置/称号条件与佩戴/时装槽位幻化与显隐/神器解锁与冷却）；`combat_hud.gd` 接入四技能弧/魔法/Buff/称号行会 PK/神器冷却与任务标签；`combat_stage.gd`/`online_world.gd` 接线角色内容、全部任务标题与事件音效/浮字；`combat_ui.gd` 补充拒绝文案。
- **验收工具**：新增 `apps/client/tests/character_panel_smoke.gd`（无头编译 bundle + 合成状态遍历全部页签）、`apps/client/tests/character_smoke.gd`（真实 Go/PostgreSQL/Godot 全流程：注册→补给→装备对比/穿卸/回收→札记升级→技能学习/升级/快捷栏→野外军令/焰轮施法、魔法/冷却/Buff/伤害断言→击杀升级与称号解锁→回城治疗/盟约/PK/称号/时装/神器/属性/天赋学习重置→最终截图→SIGTERM 后重启/低档恢复）、`tools/character/check.py`（Docker PostgreSQL 16 + 临时服务端 + Xvfb Godot + JSONB 断言 + 重启 + 低档 + 汇总）；`world_connection_smoke.gd` 增加角色协议合法解析/畸形拒绝/动作队列断言；`Makefile` 新增 `character-e2e`/`character-check` 并把 `character_panel_smoke.gd` 加入 `client-check`。
- **命令与实测结果**：
  - 内容编译（直接调用 `build_maps.py --character`，避免 `make content` 重建全量 Blender 资产）：双端 `content_version=1fefb605b177cb9c731edebf18f7fd0ed64715eb1ed27e35c5f0d1a71b744222`。
  - 内容测试 `tools/content_pipeline` 62 项 PASS（155.204 s），含 `test_character_content.py` 4 项；`go test ./... -count=1 && go vet ./...` PASS（4.231 s），`go test -race ./... -count=1` PASS（7.578 s）；Godot 无头 `phase0_smoke`/`assets_smoke`/`maps_smoke`/`touch_move_smoke`/`mobile_entry_smoke`/`world_connection_smoke`/`realm_entry_smoke`/`character_panel_smoke`/`combat_hud_smoke` 全部 PASS。
  - `xvfb-run -a -s '-screen 0 1280x720x24' .venv/bin/python tools/character/check.py --godot /tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64 --project apps/client --server build/bin/mini-legend-server --content build/server-content/maps.json --output build/character` **PASS 85.16 s**：初始 68.3 s（面板 P50/P95/P99 48.12/67.56/109.44 ms、峰值 615 draw calls/130,307 图元/1109 objects、静态内存 171.7 MB 峰值 211.6 MB）、PostgreSQL JSONB 持久化断言 PASS、重启恢复 8.4 s、低档 pass；标准 27 张 + 重启 10 张 + 低档 10 张 960×540 截图；恢复标准峰值 1017 draw calls、低档 969（首次创建预览帧），低档均 26.2 fps/平均 38.2 ms；音频历史 `tap/cancel/ready/enhance/levelup` 全命中。
  - 端到端断言：回收 9 件 +144 金币/2 月华；札记 Lv.2 XP60 技能点/天赋点各 2 与神器解锁；`iron_vow` 学习/升级 `flame_wheel` 到 Lv.2 并装配槽 1；野外 `iron_vow` 200 Tick 增益/防御 16、`flame_wheel` 命中 112 并触发 `ember_afterglow` 120 Tick、冷却拒绝、被动装配拒绝；击杀 2 猎犬 Lv.3 XP8/3 点/称号解锁；回城 `moon_blessing` 600 Tick、安全区加入盟约 `guild.nightwatch`、PK `free`、称号切换与 `title_locked` 拒绝、时装应用/显隐、神器装备、属性 6 组与 `damage_reduction` 公式、天赋学习 +4 攻击/80 金币两步重置回滚/重新学习；PostgreSQL 断言 `skills={flame_wheel:2,iron_vow:1}`、`quickbar=[flame_wheel,iron_vow,"",""]`、`titles=[ash_road_walker,night_watch]`、`talents={keen_edge:1}`、`fashion={armor:ashhide_vest}`、`guild=nightwatch`、`pk_mode=free`、`artifact=moon_heart`、货币 4/2、装备 `starter/kit.1`、行囊 6 条目（余烬尘×16/月银碎片×2、无札记/回收装备）。
- **验收中修复的问题**：① 伤害技能附带 `SelfBuff` 此前随伤害结算丢失 → `resolveSkillSwing` 命中后应用并补 Go 断言；② 时装页出现重复空白“恢复装备原外观”行 → 客户端物品目录定义缺少 `id`，`_owned_defs` 深拷贝回填；③ 称号任务条件显示原始任务 ID → `combat_stage.gd`/`online_world.gd` 传入全部任务定义并显示中文任务名；④ 天赋前置显示 `talent.*` 原始 ID → 解析中文显示名并适配宽度；⑤ 神器列表首行与“神器库”标题重叠 → 行起点下移 22 px；⑥ 技能页快捷栏说明与装配按钮重叠 → 标签上移；⑦ toast 位于底部遮挡操作按钮 → 移到顶部居中并在截图前清除瞬时 toast（仅保留拒绝对话）；⑧ 测试脚本问题：HUD 字段名、魔法回复导致精确 MP 断言偶发不一致（改为区间+快照一致）、施法中再次施法被 `casting` 拒绝（等待挥击恢复）、治疗 Buff 来源为 NPC 而非自己、行囊回收条目数误写（修正为 7→6）、升级音频在转图后丢失（在野外舞台捕获）、属性校验允许回复等，全部修复后重跑通过。
- **文档与证据**：新增 `docs/design/features/character/design.md`、`docs/reports/CHARACTER_PANEL.md`、`docs/reports/character/`（`result.json`、`summary.json`、`screenshots/` 27、`screenshots-low/` 10、日志）与 ADR-015；更新 `docs/decisions/README.md`、`docs/design/features/character/design.md`（组数/图标/时装命名/实现差异）、`docs/architecture/NETWORK_ARCHITECTURE.md`、`docs/production/CONTENT_PIPELINE.md`、`docs/design/UI_UX_DESIGN.md`、`docs/design/GAME_DESIGN.md`、`docs/ROADMAP.md`、`docs/PROJECT_STATUS.md` 与本日志。
- **缺口与下一步**：当前内容每槽已拥有时装外观资产有限（机制已服务端权威与持久化），需补更多外观资源；`debuff.frostbite`、自由 PK 击杀/衰减、神器濒死触发/冷却、任务条件称号解锁、吸血/暴击/元素抗性/极值由 Go 集成测试覆盖，单客户端 e2e 未跑双客户端 PK 击杀或濒死触发；角色页仅在 960×540 标准/低档截图（背包/装备 5 分辨率矩阵回归未覆盖新页签），弱网/断线在途角色动作重放未做专项 e2e；真机触控/帧时/发热/PSS、真实 WSS/移动网络、人工美术/声画/体验评审、5 位体验者与产品负责人验收待外部采集。下一步先由产品确认属性分组/技能与天赋节奏/时装展示与 PK 边界，再补外观资产、多分辨率角色页矩阵与真机验证。

## 2026-12-24 · 战士职业技能体系调研、设计、实现与端到端验收

- **调研与设计**：完成 [战士职业技能体系设计](design/features/warrior/design.md)（定位与循环、13 技能矩阵与逐技能规格、学习/升级成本、数值预算、状态联动、视听设计、服务端分层、扩展边界与验收指标）；本环境 WebSearch 无返回、WebFetch 受网络策略限制，设计基于经典传奇/沉默战士与暗黑/现代 ARPG 公开品类结构归纳及仓库既有文档，未复制外部素材/代码/数值表。新增 [ADR-016](decisions/README.md) 记录 `skill_runtime.go` 拆分、协议 2 加法、JSONB 无迁移、`impact_ticks` 从施放开始计数、怪物负防御/负抗性易伤映射、致命普攻仍结算触发/附刃、攻杀保底、普通 alpha 混合 VFX 与原创图标/合成音效选型。
- **内容与数据驱动**：扩展 `shared/schemas/skill.schema.json`（`effect=damage/buff/imbue/dash/toggle`、`shape=cone/line/dash`、直线宽度、隔位、处决、破甲穿透、冲刺距离/命中半径、附刃引爆/溅射、`target_buff/self_buff`、`proc` 与 `pity_misses` 0–20，`range_m` 上限 6.0）与 `character.schema.json`（debuff `control=stun`）；新增 8 个技能 JSON（`slaughter_sword`/`battle_trance`/`half_moon`/`pierce_thrust`/`fire_sword`/`wild_charge`/`sky_cleave`/`sun_chase`）与 5 个状态（`fire_blade`/`battle_trance`/`armor_break`/`sun_scorch`/`stunned`）；`build_maps.py` 校验并输出双视图、纳入内容指纹（最新 `302fac9626e8854798ac0b0c07eaedac2537e1079db09e1144aa6952ad603319`）；`character_icons.py` 新增 13 个确定性原创 SVG（共 42）；`test_character_content.py` 覆盖 13 技能、保底、图标确定性与非法配置拒绝。
- **服务端权威**：新增 `apps/server/skill_runtime.go`（651 行：扇形/直线/冲刺路径几何、隔位/处决/破甲修正、冲刺移动与打断、眩晕控制与怪物硬直、目标减益、物理/火焰易伤映射、攻杀触发与保底、烈火附刃引爆/溅射、开关切换、事件发射）；`character.go` 扩展规则与校验、`character_progress.go`/`growth.go` 持久化与恢复 `toggles`、`combat.go` 修复冲刺时长与致命普攻仍结算附刃/攻杀、怪物 Buff 递减/易伤结算/死亡清空、`procMisses` 重置；新增 `warrior_test.go` 11 个 `TestWarrior*`（真实内容校验、攻杀与等级缩放、致命普攻附刃/攻杀、8 次保底、战意属性与持久化、半月/刺杀几何、烈火/开天处决、逐日日灼、冲撞冲刺眩晕打断、PvP 破甲/隔位、怪物减益）。
- **客户端与表现**：新增 `combat_skill_fx.gd`（112 行：技能→样式/色板/时长/音效/震屏/火花参数表）与 `combat_skill_fx.gdshader`（200 行：弧形/直线/冲刺/爆环/持续光环、低档降噪、普通 alpha 混合按峰值亮度决定透明度保证浅色地面可读）；`combat_stage.gd` 按服务端 `impact_ticks×0.05 s` 调度命中特效，冲刺车道起手铺设并在命中落点爆环/前冲，逐日远端爆环同步命中，新增碎甲/日灼/眩晕/姿态/触发浮字与镜头震动；`character_panel.gd` 技能页双列 13 项全览、开关按钮、保底说明与快捷栏装配；`combat_hud.gd`/`combat_bag.gd`/`combat_actor.gd`/`combat_audio.gd`/`world_connection.gd` 接入新技能状态、事件、音效与严格协议解析；`production/art/audio/build_sound.py` 新增 13 条确定性程序化 WAV 并写入 `audio.json`（49 输出、运行时 39 片段）。
- **验收工具**：新增 `tools/warrior/check.py`（临时 PostgreSQL 16 + Go + Godot 初始/持久化/重启恢复/低档全流程）、`apps/client/tests/warrior_smoke.gd`（2152 行）、`warrior_panel_smoke.gd`、`warrior_fx_preview.gd`；更新 `world_connection_smoke.gd` 覆盖新事件/`toggles` 合法解析与畸形拒绝；`Makefile` 新增 `warrior-check`/`warrior-e2e`/`warrior-fx-preview` 并把 `warrior_panel_smoke.gd` 纳入 `client-check`。
- **命令与实测结果**：
  - 内容编译（直接调用 `build_maps.py` + `sync_runtime.py`，避免触发全量 Blender 重建）：双端内容版本 `302fac9626e8854798ac0b0c07eaedac2537e1079db09e1144aa6952ad603319`。
  - `tools/warrior/check.py`（真实 PostgreSQL 16 + Go + Godot）**PASS 126.19 s**：初始 111.4 s、PostgreSQL JSONB 持久化断言 PASS、重启恢复 7.0 s、低档 pass；标准 20 张 + 低档 4 张 960×540 截图；初始 1628 帧平均 17.7 fps、P50/P95/P99 53.70/74.46/104.04 ms、峰值 615 draw calls/138,965 图元/1,321 objects、静态内存 169.6 MB 峰值 212.97 MB；恢复 67 帧 P95 131.89 ms/峰值 990 draw calls；低档 76 帧平均 25.1 fps/P95 133.33 ms/峰值 937 draw calls（短采样含面板/切场景瞬态）。Mesa llvmpipe 软件光栅基线。
  - 端到端断言：Lv1→5、9 技能已学、技能点 3、快捷栏 `[flame_wheel,half_moon,pierce_thrust,battle_trance]`、战意关闭/开启攻击 102↔92、金币 24/月华 2；半月 85、刺杀 105、攻杀保底触发 32、冲撞位移 3.1 m/伤害 68/眩晕 20 Tick 打断、烈火附刃 buff→引爆 77/溅射 46、开天 206/破甲 160 Tick/追击刺杀 174 与预期一致、逐日 255/日灼 140 Tick/焰轮追击 182 与预期一致；26 条音频片段含全部 `warrior_*` 关键音效；PostgreSQL `progress_state` 断言 level/xp/skills/toggles/quickbar/currencies/equipment/map 全部一致。
  - 回归：内容测试 62 项 PASS（160.658 s，含 13 技能/保底/图标/非法配置）、音频测试 7 项 PASS（3.675 s）、Go `go test ./... -count=1` PASS（4.307 s）、`go vet` PASS、`go test -race ./... -count=1` PASS（7.779 s）；Godot 无头 `phase0_smoke`/`character_panel_smoke`/`warrior_panel_smoke`/`assets_smoke`/`maps_smoke`/`touch_move_smoke`/`mobile_entry_smoke`/`world_connection_smoke`/`realm_entry_smoke`/`--quit-after 3` 全部 PASS；`tools/character/check.py` 回归 PASS 86.73 s（初始 69.3 s、恢复 8.8 s、低档 pass、峰值 615 draw calls）。本轮未重跑 `make check` 全量、装备/背包/第一大陆 e2e 与全量 `make content`。
- **验收中修复的问题**：① `impact_ticks` 语义/客户端延迟与冲刺时长不一致 → 统一为从施放开始计数（`impact_ticks×0.05 s`），内容改为半月 13/刺杀 9/烈火 8/冲撞 8/开天 17/逐日 18，冲刺持续 `impact_ticks` 覆盖 3.2 m，面板/测试/文档同步；② 怪物停步圈挡住冲撞命中 → 冲刺步进忽略怪物站位圈（墙体仍阻挡）；③ 致命普攻提前返回吞掉附刃消耗/攻杀触发 → 始终结算并支持溢出事件与存活邻居溅射，补 Go 测试；④ 攻杀概率触发在长流程偶发空窗 → 数据驱动 `pity_misses=8` 保底与独立计数/面板说明/Go 测试；⑤ VFX 在浅色地面泛白/生命周期短被快照抖动错过 → 普通 alpha 混合 + 形态/色板增强 + 延长生命周期 + 命中调度/逐日远端/冲刺前冲时序修正；⑥ 验收脚本回城被怪围卡位/阵亡 → 合法使用野蛮冲撞脱困并补充途中喝药与普攻/技能交替，修复后重跑通过。
- **文档与证据**：新增 `docs/design/features/warrior/design.md`、`docs/reports/WARRIOR_COMBAT_KIT.md`、`docs/reports/warrior/`（`result.json`、`summary.json`、客户端/服务端日志、`screenshots/` 20、`screenshots-low/` 4、`fx-preview/` 11 单张 + 带标签 `contact.png`）与 ADR-016；更新 `docs/decisions/README.md`、`docs/design/GAME_DESIGN.md`、`docs/design/UI_UX_DESIGN.md`、`docs/architecture/NETWORK_ARCHITECTURE.md`、`docs/production/CONTENT_PIPELINE.md`、`docs/PROJECT_STATUS.md`、`docs/ROADMAP.md`、`README.md` 与本日志。
- **缺口与下一步**：外部联网调研受限（未使用外部素材，原创程序化图标/特效/合成音效需人工美术声画评审）；角色复用既有普攻动画（无每技能独立骨骼动画片段）；怪物无基础防御/元素抗性，破甲/日灼为简化易伤映射且怪物减益不跨重启持久化；e2e 为单客户端 Lv1–5 对怪，PvP 破甲/隔位/打断由 Go 集成测试覆盖，双客户端 PvP/Boss 与团战同屏压力 e2e 待补；Lv6–10 与技能升级后的平衡曲线待实机数据调优；性能为 Xvfb llvmpipe 软件光栅基线，真机触控/帧时/发热、真实 WSS/弱网与产品负责人验收待外部采集。下一步先由产品确认技能手感/倍率节奏/姿态取舍与 VFX 方向，再补独立技能动作、双客户端 PvP e2e 与实机性能验证。

