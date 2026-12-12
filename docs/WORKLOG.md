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
- `xvfb-run -a production/art/phase2_preview/capture.sh` 采集三套 960×540、两种超宽及模块面板。以 `RENDERER=mobile` 跨 Vulkan 软件路径复拍，旧 Vulkan loader 使用 `VK_ICD_FILENAMES`。Movie Maker 用于固定时间线录像，静态截图改读实际 viewport，以便采集准确的超宽尺寸。两次独立 GLB 重建与网格统计逐字节相同。三比例 × 左右模拟内缩共六组 HUD 测试通过。 [证据和命令](reports/PHASE_2_0_REVIEW.md)
- `capture-online.sh` 进入正常 Go/Godot 联机，保留按 D 前后另一客户端看到的画面。`NETEM_BASE_IMAGE=docker.m.daocloud.io/library/python:3.12-slim-bookworm make check` 通过，五档弱网各一轮。默认镜像超时后使用本机镜像；`POSTGRES_IMAGE=postgres:16 make postgres-check` 通过 PostgreSQL 16.16 幂等、回滚和备份恢复。
- GitHub 托管首跑已确认失败。回归到 `client-import` 退出 1，日志缺原因；Android 下载 Blender HTTP 403。记录为 Phase 1 遗留，相关修复不属于本轮视觉评审。adb 列表为空，尚无真机安全区、性能、音视频体验、压力或人工美术签收。 [托管证据](https://github.com/bitallin/mini-mir/actions/runs/48727693016)
- 下一步由产品确认方向与 HUD，并圈注差距。后续先完成渲染材质/遮挡和首件资产链，双拇指及设备规格在真机验证，按 2.7 证据控制 Phase 3 入口。

## 2026-12-11 · Phase 2.0 美术方向决议

- 产品确认采用 A「苔门边境」。同步 [产品评审](reports/PHASE_2_0_REVIEW.md)、[Art Bible](design/ART_DIRECTION.md) 与阶段状态。HUD 布局继续等待产品确认，签收后推进渲染基线和首件产线。
- 仅更新决议与阶段状态。GDD 严格检查和 `git diff --check` 通过。

## 2026-12-11 · Phase 2.0 按产品图重做 HUD

- 用产品参考图替换 Godot 预览 HUD 和旧静态合成稿。重做左上资源与属性、状态栏、追踪栏、左下方向盘、精英条、右上导航和圆形小地图、右下动作组、聊天及奖励。保留苔门概念原图与 3D 场景源。右下五枚插画保留生成来源和切分脚本。 [视觉评审](reports/PHASE_2_0_REVIEW.md)
- `CHECK_HUD=1 VIDEO=1 xvfb-run -a -s '-screen 0 1920x1080x24' production/art/phase2_preview/capture.sh` 通过，使用 Godot 4.7.2 和 Blender 4.5.17。三种比例各跑无内缩、左内缩与右内缩，共 9 组。覆盖绑定手指、并行按钮、取消、任务开合、目标切换、弹窗与焦点。另以 Xvfb 直接发送鼠标与 Escape 验证窗口交互，Compatibility 与 Mobile 软件渲染均已复拍。
- `make client-check`、GDD 严格检查及技能图尺寸检查通过。五张 WebP 共 28,094 字节，切分重建逐字节一致。960 × 540 的 39 帧软件渲染录像平均约 108 ms/帧。窗口交互采样峰值 RSS 为 943,184 KiB，包含 3D 评审场景。真机字体、双拇指体验与帧时间仍待验证，正式业务按 2.5 及后续阶段接入。

## 2026-12-11 · Phase 2.0 拉高预览相机

- 将场景相机高度从 12.3 m 调至 16.2 m，正交纵向跨度从 11.6 m 调至 14.0 m。960 × 540 下，Godot 投射到平地的覆盖约增加 23%，主角帽顶至靴底约 52 px，姓名、精英血条和掉落标签在实拍中可辨。 [前后对比](reports/phase-2/camera-comparison.jpg)
- 以 Godot 4.7.2 和 Xvfb 运行 `capture.sh`，Compatibility 九组 HUD 检查、真实窗口鼠标与 Escape 验证通过，另用 Mobile 软件路径复拍。两次导出的场景 GLB 与上版字节一致。960 × 540、39 帧软件录制平均渲染约 119 ms/帧，窗口交互采样峰值 RSS 为 943,124 KiB。设备性能与多人标签密度留待真实同屏场景验证。 [证据与复现](reports/PHASE_2_0_REVIEW.md)

## 2026-12-11 · Phase 2.1 渲染与遮挡样板

- 沿用高位镜头和现有 HUD。独立预览增加 `--quality=low`，取消实时方向阴影和 3D MSAA，给角色和精英加接触影。标准档与上一轮 Compatibility 960 × 540 截图逐像素一致。沿用同一 3,485,400 字节 GLB，哈希一致。
- 新增同场景画质采集工具。Godot 4.7.2、Xvfb 和 llvmpipe 下采四个组合各三次、每次 48 帧。Compatibility 帧间隔 P95 从 189.4 ms 降至 87.6 ms，Mobile 从 113.7 ms 降至 99.1 ms。Mobile 低档首帧和进程峰值 RSS 上升。3D 场景检查、两档三个比例 HUD 烟测、非法画质参数错误路径和 `make client-check` 均通过。 [结果、原始数据与命令](reports/PHASE_2_1_RENDER_REVIEW.md)
- 同一镜头回放穿门、路肩两条路线。穿门最长连续遮挡 0.70 秒，头胸同时被挡 87 / 300 采样，路肩绕行该计数为 0。保留并排录像。2.2 首件资产用同一流程复验，正式门洞、触控与多人密度随真实地图和设备验收。
