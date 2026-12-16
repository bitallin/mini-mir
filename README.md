# Mini Legend

面向 Android 和 iOS 横屏的轻量 3D Mini MMORPG。玩家在紧凑的奇幻地图里打怪、爆装、成长，并与同一个服务端世界中的其他玩家相遇。Phase 0 已验收，Phase 1 核心联机切片已验证。Phase 2.0 已选定 A「苔门边境」作为美术方向，新版 HUD 已按产品参考图在独立 Godot 场景实现，Phase 2.2 首件资产链、Phase 2.3 首批角色/三档武器/怪物样板（含程序化纹理与显式 LOD）与 Phase 2.4 营地到野外地图样板已实现并通过本地回归，待制作/地图评审。

## 本地运行

Linux 开发基线需要 Git、GNU Make、Bash、GNU coreutils、ripgrep、C 编译器和可用的 Docker 守护进程。安装标准版 Godot 4.7.2、Blender 4.5.17 LTS、Go 1.27.5 与 Python 3.10 或更新版本。Go 旧启动器也可通过工具链下载使用指定版本。Godot 和 Blender 各自解压后可通过绝对路径调用。版本来源见 [ADR](docs/decisions/README.md)。

```sh
python3.11 -m venv .venv
.venv/bin/python -m pip install -r tools/content_pipeline/requirements.txt
make check
```

`GODOT_BIN`、`BLENDER_BIN`、`GO_BIN` 和 `PYTHON_BIN` 支持覆盖。二进制变量填可执行文件名或绝对路径。无桌面的 Linux 主机使用 Xvfb 和支持 OpenGL 3.3 的 Mesa 环境。

| 命令 | 结果 |
| --- | --- |
| `make doctor` | 校验开发工具链 |
| `make asset` | 导出标尺 GLB 并生成预算和 SHA-256 清单 |
| `make content` | 校验地图并编译客户端及服务端视图 |
| `make phase2-assets` | 生成 Phase 2.2 程序化纹理并用固定 Blender CLI 生成角色/武器/环境/反馈首件资产（含显式 LOD1），校验清单、贴图、LOD 与预算并发布客户端/服务端资产目录 |
| `make phase2-asset-test` | 运行资产注册、纹理、LOD、清单、引用、失败路径与 Blender 重复构建回归 |
| `make phase2-preview` | 经 Xvfb 生成首件资产并在隔离 Godot 工程检查导入/贴图/LOD/骨架/挂点/碰撞，输出 960 × 540 截图与耗时到 `build/phase2-preview/` |
| `make phase2-3-preview` | 生成 2.3 角色/三档武器/普通·精英·BOSS 怪物，检查导入/动作表/多握点适配，输出阵容、武器近景、动作与关发光截图到 `build/phase2-3-preview/` |
| `make phase2-4-preview` | 生成 2.4 苔门边境地图场景与小地图底图，检查地图元数据/边界/碰撞/小地图方位，采集 960 × 540 与 1200 × 540 截图、路线 AVI、遮挡与盲测指标到 `build/phase2-4-preview/` |
| `make phase2-change-cycle` | 在临时副本中做一次单点改源并测量到 Godot 复验的完整耗时 |
| `make client-run` | 导入资源并打开桌面技术预览 |
| `xvfb-run -a make preview` | 输出固定相机 PNG 到 `build/preview/gl_compatibility/` |
| `xvfb-run -a make preview RENDERER=mobile` | 使用支持 Vulkan 的环境生成 Mobile 对照图 |
| `make server-run` | 启动 Go 地图实例，默认监听 `127.0.0.1:8080`。设置 `DATABASE_URL` 后启用 PostgreSQL 持久化 |
| `make client-online` | 打开同一地图的联机窗口，WASD 或方向键移动，可运行两次 |
| `curl --fail http://127.0.0.1:8080/healthz` | 读取进程健康状态 |
| `make multiplayer-check` | 启动一个 Go 进程和两个无头客户端，切断其中一个连接并验证自动重连，日志与数据保存在 `build/multiplayer/` |
| `make multiplayer-touch-check` | 经移动连接页和模拟屏幕触摸运行同一双客户端检查，证据保存在 `build/multiplayer-touch/`；`MULTIPLAYER_ARGS=--windowed` 可运行两个窗口 |
| `make android-pack-check` | 使用 Android 导出预设生成资源包，在独立目录加载并验证连接页和地图数据 |
| `make android-debug` | 生成并检查签名后的 Android arm64 调试 APK；需要下述移动构建依赖 |
| `make persistence-check` | 自动创建临时 PostgreSQL，验证写入受阻和提交响应丢失后的重试、服务崩溃及数据库暂停后的双客户端恢复。日志与数据保存在 `build/persistence/` |
| `make weak-network-check` | 在隔离的 Linux 容器中用 `tc netem` 注入 40/150/300 ms 往返延迟以及 150 ms 下 1%/5% 丢包，运行双 Godot 客户端断线与重连回归。结果保存在 `build/weak-network/`；`WEAK_NETWORK_ARGS="--samples 3"` 可重复采样 |
| `make postgres-check` | 在临时数据库中复验幂等事务和逻辑备份恢复 |
| `make check` | 运行内容、Godot、Go、双客户端、PostgreSQL 故障恢复和弱网回归 |
| `tools/development/ci-check.sh` | 与 CI 相同的全量回归及 PostgreSQL 备份恢复检查，日志保存在 `build/ci/` |

Godot 手动打开前先执行 `make client-import`。发布时从干净检出生成部署产物，版本配对与回滚方式见 [工程结构](docs/architecture/PROJECT_STRUCTURE.md)。

弱网回归需要 Linux Docker 守护进程、容器内 `NET_ADMIN` 能力及可从测试进程访问的 Docker bridge。首次运行构建测试镜像并安装 `iproute2`，可用 `NETEM_BASE_IMAGE` 覆盖默认 Python 基础镜像。延迟和丢包仅应用于一次性容器的回环设备；代理会分段终止 TCP，因此测试能覆盖该中间 TCP 跳上的重传及队首阻塞，不能代替端到端移动网络测量。丢包是随机的，每次的具体丢包和耗时会不同；测试会核对配置、回显延迟和客户端运行期间确有丢包。可用 `WEAK_NETWORK_ARGS="--profile rtt150-loss5 --samples 3"` 单独复跑一档。

GitHub Actions 配置位于 `.github/workflows/phase1.yml`，在 push、pull request 和手动触发时执行全量回归及 Android 调试构建，并上传对应证据。安装工具需要访问 Godot 和 Blender 官方下载站；联机回归还需要 Docker 镜像及容器网络管理能力。仓库已连接 GitHub，首次托管运行在 Godot 导入和 Android 构建环境准备阶段失败，详细记录见 Phase 1 阶段报告；iOS 构建尚未接入。

Android 构建需要 OpenJDK 17、Android SDK Platform 36、Build Tools 36.1.0、Platform Tools，以及 Godot 4.7.2 stable 的 `android_debug.apk`、`android_source.zip` 和 `version.txt` 导出模板。可从官方 `.tpz` 中提取三个文件到同一目录后执行：

```sh
make android-debug GODOT_BIN=/path/to/godot \
  ANDROID_JAVA=/path/to/jdk17 ANDROID_SDK=/path/to/android-sdk \
  ANDROID_TEMPLATES=/path/to/godot-4.7.2-templates
```

产物为 `build/android/mini-legend-debug.apk`，使用仅供调试的本地密钥，不能用于发布。构建使用独立的 `build/android-env/` 编辑器设置及密钥，检查 APK 签名、权限、启动入口和 provider authority；Gradle 首次构建需要下载依赖。网络受限时可用 `GRADLE_ARCHIVE=/path/to/gradle-8.11.1-bin.zip` 提供已下载的发行包，脚本会核对固定 SHA-256。不同构建目录或 CI 运行的调试密钥可能不同，不能假定可覆盖安装。

手动联机时，先在一个终端运行 `make server-run`，再依次打开两个 `make client-online` 窗口。使用 `SERVER_ADDR` 和 `WORLD_URL` 配对修改回环端口。自动验证可用 `xvfb-run -a make multiplayer-check MULTIPLAYER_ARGS=--windowed` 在虚拟显示中跑两个桌面窗口。

移动端启动后进入技术连接页，可输入 `wss://主机/world`；受控开发网络也可输入 `ws://主机:端口/world`。进入地图后拖动左下圆形控件移动，松手、取消触摸或应用失焦时停止输入，右上角可返回连接页。调试包尚未在手机上验证；真实设备必须使用可从设备访问的服务地址，手机上的 `127.0.0.1` 指向手机本身。

正常停止服务可发送 SIGTERM 或 SIGINT：服务冻结世界并最多等待 10 秒以保存最终位置，无法完成时以非零状态退出；强制终止仍可能丢失上次检查点后的移动。

使用持久化联机时，将 `DATABASE_URL` 设置为专用 PostgreSQL 16 开发库的连接字符串后运行 `make server-run`。服务端启动时检查并执行版本化迁移，连接失败时退出。未设置该变量时沿用本地内存模式。自动化测试自建临时容器并在结束后清理，可通过 `POSTGRES_IMAGE` 指定 PostgreSQL 16 镜像。客户端进程持有本地测试续接令牌，重启服务期间保留客户端窗口即可自动恢复。

- [当前状态](docs/PROJECT_STATUS.md) · [Phase 1 阶段评审](docs/reports/PHASE_1_REVIEW.md) · [Phase 0 评审](docs/reports/PHASE_0_REVIEW.md) · [路线图](docs/ROADMAP.md)
- [产品基线](docs/product/PRODUCT_VISION.md) · [玩法设计](docs/design/GAME_DESIGN.md) · [总体架构](docs/architecture/SYSTEM_ARCHITECTURE.md)
- [内容管线](docs/production/CONTENT_PIPELINE.md) · [资产管线](docs/production/ASSET_PIPELINE.md) · [验收标准](docs/standards/QUALITY_GATES.md)

- [Phase 2 实施计划](docs/production/PHASE_2_PLAN.md) · [Phase 2.0 视觉与 HUD 评审](docs/reports/PHASE_2_0_REVIEW.md) · [Phase 2.1 渲染与遮挡](docs/reports/PHASE_2_1_RENDER_REVIEW.md) · [Phase 2.2 首件资产链](docs/reports/PHASE_2_2_ASSET_CHAIN_REVIEW.md) · [Phase 2.3 角色/武器/怪物样板](docs/reports/PHASE_2_3_ASSET_REVIEW.md) · [Phase 2.4 地图样板](docs/reports/PHASE_2_4_MAP_REVIEW.md)
