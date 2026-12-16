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

## 2026-12-15 · Phase 2.2 首件资产链

- 新增 Phase 2.2 首件资产链：源码参数位于 `production/art/assets/`，注册项位于 `content/assets/`，新增 `shared/schemas/asset.schema.json` 与 `asset-manifest.schema.json`。四个首件为守门人角色（24 骨骼、2 材质、2,214 三角面、`weapon_r/weapon_l/back` 挂点、`idle`/`attack` 检查动作）、苔铁叶矛（握点原点、488 面）、苔门半环石门套件（2 个阻挡 + 1 个过顶碰撞代理、净宽 1.72 m）与月脉光柱反馈最小例（384 面）。颜色来自源参数与顶点色，UV 已生成但未接贴图。
- 新增共享 Blender 工具 `production/generators/asset_toolkit.py`、四个生成器与 `tools/asset_pipeline/build.py`：固定 CLI 生成到暂存，校验源哈希、清单 Schema、引用、预算、顶点权重、UV、原点与 GLB 哈希后原子发布；客户端目录只含展示与附件契约，服务端目录只含包围与碰撞代理。`make phase2-assets`、`make phase2-asset-test`、`make phase2-preview`、`make phase2-change-cycle` 接入 Makefile；`client-import` 依赖新资产生成，`client-check` 新增 `res://tests/assets_smoke.gd`。
- `make phase2-asset-test` 通过：13 项清单/目录/失败路径测试与 3 项 Blender 测试（角色与武器重复构建逐字节一致；超预算、过宽、生成器不匹配、重复属性失败且保留旧产物；角色骨骼预算失败不产出）。`make content-test client-check` 通过（Phase 0、资产、触控与移动入口烟测）。本机缺少独立 `ripgrep`，运行 `godot-check.sh` 时用临时 grep 兼容脚本替代。
- `RENDERER=gl_compatibility make phase2-preview` 通过（Godot 4.7.2、Blender 4.5.17 LTS、Xvfb、Mesa 21.2.6 llvmpipe）：隔离工程导入 4 个 GLB，Godot 重测三角面/表面与清单一致，包围差异小于 0.001 m；`weapon_r` 挂点在 6 个姿态采样握点漂移 0.0 m、最大位移 0.542 m；非法 `--quality`/`--mode` 退出码 2。采 960 × 540 标准/低档/面板/姿态截图，证据在 [首件资产链评审](reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md)。
- 实测耗时：四件生成 3.90 s、清单校验 0.12 s、发布 0.01 s、Godot 清理导入 4.60 s、检查 0.53 s，单张截图 1.9–2.2 s。`make phase2-change-cycle` 在临时副本将叶矛刃宽 0.17→0.15 m：Blender 重生成 0.92 s、校验发布 0.22 s、刷新 0.004 s、Godot 导入 4.67 s、检查 0.52 s，合计 6.34 s；Godot 观察到新包围盒 ±0.075 m。Godot 导入固定开销是扩产前需关注的瓶颈。
- 未完成：正式制作/技术美术评审、贴图与 LOD/压缩、正式动画、完整地图套件、VFX/音频时间轴、运行入口装配、真机与 20/50/100 阶梯；本机无 Vulkan ICD 未重拍 Mobile；托管 CI 仍未重跑。下一步先做 2.2 制作评审，再按意见推进 2.3 正式角色/装备组与 2.4/2.6 样板。

## 2026-12-15 · Phase 2.2 程序化纹理与显式 LOD

- 在首件资产链上补齐程序化纹理：新增 `production/art/textures/*.json` 与 `shared/schemas/texture-spec.schema.json`，`tools/asset_pipeline/textures.py` 用纯 Python 标准库确定性生成 9 个材质共 18 张 256 × 256 8-bit RGB PNG（albedo sRGB + ORM 线性，R 遮蔽/G 粗糙度/B 金属度）；Blender 材质接入 `baseColorTexture`/`metallicRoughnessTexture` 嵌入 GLB，注册项新增 `texture_spec`，清单与客户端目录携带纹理记录，预算增加 `texture_max_px`。
- 为四件资产新增显式 `SM_*_LOD1`：Blender `Decimate COLLAPSE` 经 bmesh 清理退化/重复面后导出命名节点，角色 LOD1 共享骨架/蒙皮/动作；清单记录两级 LOD 的节点、三角面、顶点、材质数、比例与包围盒，预算增加 `lod1_max_ratio`。初版 0.50 减面导致石门拱环与角色腿部在低档截图明显破面，0.58 仍有拱顶缺损，最终取 0.65（角色/叶矛/反馈）与 0.72（石门），实测 LOD1 比例 64.6–70.0%，低档实拍轮廓保持完整。
- 更新 `build.py`、`catalog.py`、`asset_toolkit.py` 与四个生成器：暂存贴图、校验贴图规格/哈希/尺寸/通道、GLB 嵌入图数与材质贴图、LOD 节点/比例/包围/材质数；`validate_staging` 前先校验附件契约。`capture.sh` 新增 `panel-lod1` 低档近景并校验 `VISIBLE_LOD_MESHES` 日志（标准档仅 LOD0、低档仅 LOD1）。`review.gd` 按画质选择 LOD；`check.gd` 逐级核对导入网格、贴图尺寸与 ORM 通道、LOD1 比例预算与角色两级蒙皮权重。`apps/client/tests/assets_smoke.gd` 增加 LOD 节点/三角面与每级每材质贴图检查。
- 回归：新增 `tools/asset_pipeline/test_textures.py`（5 项），扩展 `test_catalog.py` 至 17 项、`test_generators.py` 至 3 项；`make phase2-asset-test` 共 25 项通过。`make content-test` 通过。`make phase2-preview` 通过（Godot 4.7.2、Blender 4.5.17 LTS、Xvfb、llvmpipe Compatibility）：六张 960 × 540 截图（标准/低档/面板/面板 LOD1/两姿态），贴图、LOD 与既有挂点/碰撞/权重/失败路径检查全部通过，`make client-check` 全部烟测通过（主机缺 ripgrep，沿用临时 grep 兼容脚本）。
- 实测：18 张纹理 5.31–5.47 s、四件 Blender 生成（含 LOD1 与贴图）4.22–4.42 s、校验 0.19–0.22 s、发布 0.01–0.02 s；Godot 干净导入 4.80–4.87 s、检查 0.52–0.54 s、单张截图 1.6–2.2 s。`make phase2-change-cycle` 将叶矛刃宽 0.17→0.15 m：重生成 917 ms、校验发布 276 ms、刷新 8 ms、Godot 导入 4,975 ms、检查 465 ms，合计 6.64 s，Godot 确认新包围盒 ±0.075 m 与 LOD1 316 面。证据刷新至 [首件资产链评审](reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md) 与 `reports/phase-2/assets/`。
- 未完成：256² 程序化贴图无手绘/法线/自发光、未启用 ETC2/ASTC 压缩与移动端显存测量；预览显式开启顶点色作为 albedo 倍乘与反馈自发光，运行时导入配置待 2.5/2.7 固化；LOD 仅低档手动选择，距离切换未接入且整网格减面仍粗；正式美术/动画、完整地图套件、真机性能、Mobile 重拍与托管 CI 重跑仍未完成。下一步先做 2.2 制作评审，重点确认纹理生成/压缩、LOD 比例与导入配置，再推进 2.3。

## 2026-12-15 · Phase 2.3 首批角色、三档武器与怪物样板

- 扩展资产契约：`asset.schema.json` 与 `asset-manifest.schema.json` 新增 `monster` 类别、`attachments[].default` 与 `metrics.action_lengths_s`；`catalog.py` 校验每插槽唯一默认适配、重复适配、角色/怪物动作时长与导出动画一致，客户端目录携带动作时长，怪物不暴露附件。新增 `production/generators/monster.py` 与 `production/art/phase2_3/preview/`、`capture.sh`。
- 守门人角色在 `character.py` 中新增确定性 `move/hit/death/interact` 动作（与既有 `idle/attack` 共 6 动作），`equipment.py` 支持 `moon_glaive` 风格：新增稀有「失落月脊」（开环月刃缺口、青色嵌片）与高阶「蚀月脊刃」（更大蚀环、悬骨），三件武器共享握点原点与 `weapon_r` 局部变换，默认适配仍为苔铁叶矛。新增普通「棘角守林兽」、精英「棘角长老」（鹿角分叉、背脊骨板、抬爪）与 BOSS「苔骨巨像」（3.10 m、肩峰、长前肢、象牙与背鳍），三者共享 24 骨骼命名集合与 5 个动作。新增 5 个纹理规格，流水线现为 9 件资产、18 材质、36 张 256² 贴图（2,408,819 字节），9 个 GLB 合计 4,452,652 字节。
- 测试：`test_catalog.py` 19 项（新增默认适配、重复适配、动作时长与动画集合负例）、`test_textures.py` 5 项（9 资产 18 材质 36 贴图）、`test_generators.py` 4 项（新增月脊武器与三只怪物，核对共享 24 骨骼集合、动作时长、材质与 LOD 预算），`make phase2-asset-test` 28 项通过；`make content-test` 通过；`make client-check` 更新 `assets_smoke.gd` 至 9 资产/多适配/动作表后通过。
- Godot 共用的 `check.gd` 校验 9 个 GLB 的 LOD/贴图/ORM 通道、守门人 6 动作时长、三档武器各 10 个跨动作采样（漂移均 0.0 m、最大位移 0.542 m）、三只怪物共享骨架与 5 动作、碰撞与 4 个非法参数退出码 2；`make phase2-preview` 与 `make phase2-3-preview` 通过。2.3 采集标准/低档/关发光/灰阶阵容、三档武器并排与近景拼图、怪物阵容/攻击、守门人六动作拼图共 15 个单帧与 4 个合成图，证据刷新至 [2.3 样板评审](reports/PHASE_2_3_ASSET_REVIEW.md) 与 `reports/phase-2/assets/phase23-*`。
- 实测：36 张纹理 10.57–10.87 s、9 件生成 11.17–11.75 s、校验 0.39–0.50 s、发布 0.03–0.04 s；完整构建 22.6–23.3 s；Godot 导入 5.45–5.83 s、检查 0.87–1.02 s；15 张截图每张 1.9–2.6 s。`make phase2-change-cycle` 将叶矛刃宽 0.17→0.15 m：重生成 917 ms、校验发布 490 ms、刷新 13 ms、Godot 导入 5,828 ms、检查 1,017 ms，合计 8.26 s。
- 未完成：正式美术与动作打磨、运行时换装/图标/品质声光、动画导出体积优化、纹理压缩/图集/显存测量、运行时材质导入配置固化、Mobile 重拍（本机无 Vulkan ICD）、真机性能与压力阶梯、托管 CI 重跑。下一步先做 2.3 角色/怪物/武器制作评审，再按意见推进 2.4 地图样板与 2.6 反馈样板。

## 2026-12-15 · Phase 2.4 营地与野外地图样板

- 新增地图样板 `map.mossgate_border`：`content/maps/mossgate_border.json` 以可选 `layout` 扩展 v1 地图 Schema（保持 Phase 0 fixture 兼容），显式描述 96 × 72 m 边界、0.4 m 角色半径、营地安全区、5 个可行走区、11 个阻挡体、9 个锚点、8 个地标、营地/主/侧道路、4 个遭遇槽位（3–5 只，最近邻 15.07–15.44 m，首遇距旧门 18.53 m）与 1 个 BOSS 槽位、20 个遮挡体及处理策略、6 条验证路线、小地图参数与方位锚点、35°/42° 相机跨度与策略顺序。`production/art/maps/mossgate_border.json` 提供 seed 2041、原创色板与地面参数；`production/generators/map_scene.py` 用 Blender 4.5.17 LTS 固定 CLI 从布局生成单一 GLB（18 材质、35,620 三角面、1,453,372 字节，SHA-256 `535c09804877…`），无外部模型/贴图/AI 内容，来源见 `production/art/phase2_4/SOURCES.md`。
- 新增 `tools/content_pipeline/minimap.py`（纯 Python 标准库确定性输出 768 × 576、0.125 m/px、原点 `[384,288]`、北向 `-z` 底图及四方位锚点）与 `tools/content_pipeline/test_minimap.py`（3 项）；扩展 `build_maps.py` 语义校验、0.25 m 网格 BFS 可达性、多清单目录加载与 `scene_glb` 哈希入内容版本，客户端视图新增 `scene`/`scene_sha256`/`layout`，服务端视图仍严格白名单 `bounds_m`/`spawn_xz_m`。`test_build_maps.py` 由 8 项扩至 23 项（15 项布局正反例）。Go 新增 `TestLoadWorldConfigAcceptsCompiledBundleWithMapSample` 与 `TestLoadWorldConfigRejectsInvalidSampleBoundary`，未改 Go 运行逻辑；正常联机仍使用 12 × 12 m Phase 1 测试边界，地图样板仅在隔离预览运行。沿用 ADR-005，无新增架构选型。
- 新增 Godot 隔离预览 `production/art/phase2_4/preview/`（`review.gd`、`map_check.gd`、`map_ground.gdshader`）与 `production/art/phase2_4/capture.sh`，Makefile 新增 `map-scene`、`phase2-4-preview`，`content` 现构建 Phase 0 标尺、9 件资产清单与地图场景，`client-check` 新增 `maps_smoke.gd`。预览支持标准/低档、16:9/20:9、跟随 7.0/拥挤 8.2/评审 14.0 m、`scene/slots/overview/multiplayer/route/occlusion/blind/minimap` 模式与非法参数退出码 2；旧月门作为唯一 `fade_candidate` 在遮挡聚焦角色时于预览中淡出（alpha 0.22）。按 构图摆位 → 相机高度 → 局部切出 顺序，先将果园树冠放入院内并调整岩台位置/外形，使主路与支路原始遮挡归零；仅旧门穿越仍有原始 250 ms 头胸同时遮挡与 333–350 ms 退路遮挡，局部淡出后全部路线与地标穿越遮挡、退路遮挡均归零，16:9/20:9 结果一致。
- 验证：`content-test` 26 项通过（13.0 s）；`phase2-asset-test` 28 项通过（80.4 s）；`server-check` 含 `-race` 与 `vet` 通过（1.13 s）；`client-check` 导入 9 件资产与地图场景，Phase 0、2.2/2.3 资产、2.4 地图、触控与移动入口烟测全部通过（日志 `build/phase2-4-regression.log`）。`production/art/phase2_4/capture.sh build/phase2-4-preview`（Compatibility/llvmpipe）通过：`map_check.gd` 校验 18 网格/35,620 面/18 材质、场景哈希与包围、小地图四方位锚点、745 个路线采样无阻挡且岩台/门柱可命中；6 个非法参数均退出 2；盲测代理 8 探针全部通过（不使用切出）；6 条路线 × 2 画幅 × 原始/处理遮挡与退路指标写入 `occlusion-metrics.json`。
- 实测耗时：资产重建 22.93 s、地图场景生成 1.19 s、内容编译含小地图 5.06 s、Godot 导入 6.00 s、`map_check` 0.41 s、遮挡采样 0.67 s（5,267 个 60 Hz 采样）、盲测 0.60 s；20 张截图单张 1.45–3.09 s（合计 52.4 s）；3 段 12 FPS AVI（出营 16:9 74 帧 7.02 s、支路回环 16:9 238 帧 16.09 s、支路回环 20:9 238 帧 15.93 s；llvmpipe 下约 37.9–40.2 ms CPU 渲染/帧）。证据与报告见 [地图评审](reports/PHASE_2_4_MAP_REVIEW.md) 与 `docs/reports/phase-2/map/`（20 张截图、2 张拼图、小地图底图、3 段 AVI、5 份 JSON，约 38 MB）。
- 未完成：地图/技术美术人工评审、人工动线盲测（第一目标、首次错误转向、退路遮挡位置、跨地标遮挡时长）、AVI 人工播放复核与转码（本机缺 ffmpeg 解码器，保留 MJPEG AVI）、多角色/怪物叠层与预警优先级量化；地图与 96 × 72 m 边界尚未接入正常联机 Go/Godot 入口；门楼切出仅预览材质，未固化正式配置；单平面 XZ 样板无高度差/水体/室内/复杂寻路，正式美术与 2.5/2.6 HUD/反馈待推进；真机、Mobile 重拍、帧时间/内存长跑、20/50/100 实体与托管 CI 重跑仍未验证。下一步先做 2.4 地图评审与人工盲测，按意见修正后推进正常入口边界整合与 2.5/2.6。
