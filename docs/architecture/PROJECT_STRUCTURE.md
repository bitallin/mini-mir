# 工程结构与制品边界

| 工作区 | 所有者与依赖 | Phase 0 文件 |
| --- | --- | --- |
| `apps/client/` | Godot 入口和输入、网络、世界、表现及 UI。依赖公开契约、公开配置和 GLB | `project.godot`、`bootstrap/`（含 `realm_entry` 账号/角色入口）、`networking/`（`account_client`/`world_connection`）、`combat/`、`bootstrap/realm_entry` 多区服选择/公告提示、`tests/`（含 `phase8_smoke.gd`） |
| `apps/server/` | Go 模块与会话、区服、世界、玩法及持久化。依赖公开协议与服务端内容 | `main.go`、`accounts*.go`、`realm.go`、`world*.go`、`combat.go`、`growth.go`、`quest.go`、`portal.go`、`duel.go`、`automation.go`、`migrations/001–008`、`events.go`、`ops.go`、`ops_postgres.go`、`cmd/opsadmin`、`cmd/worldload`、`cmd/phase7probe` |
| `shared/` | 供两端使用的协议、配置 Schema 和跨端契约测试样例 | `schemas/map.schema.json`、`schemas/{combat,monster,skill,npc,quest,portal,event}.schema.json` |
| `content/` | 策划维护的内容源定义，工具从这里编译两个视图 | `maps/`、`combat/`、`monsters/`、`skills/`、`npcs/`、`quests/`、`items/`、`growth/`、`portals/`、`events/` |
| `production/` | 美术参数、源场景、音频源与账本、生成脚本、导出和预览 | `art/fixtures/`、`art/audio/`、`art/assets/`、`art/maps/`、`generators/` |
| `tools/` | 工具链、校验与模拟 CLI，读取源数据并写制品 | `development/`、`content_pipeline/`、`realm/check.py`、`phase6/check.py`、`phase7/check.py`、`phase8/check.py`、`combat/`、`growth/`、`multiplayer/`；Go 探针见 `apps/server/cmd/phase7probe` |
| `scripts/blender-mcp/` | 既有本地 Blender/MCP 启动脚本 | 保留既有入口 |
| `docs/` | 文档、ADR、评审、状态和历史 | [项目状态](../PROJECT_STATUS.md) |

运行时代码只引用所属工作区内部模块及明确定义的共享接口。客户端制品包括 Godot 运行资源、GLB 和公开配置，服务器制品包括 Go 构建产物和权威内容。完整内容源、Blender 工程和生成脚本仅供生产工作区使用。碰撞、可行走区域和地图定位经离线工具校验并输出为逻辑数据。两端使用共享业务词汇与契约，规则由服务端执行。后续运营后台经独立鉴权接口访问服务端。

`apps/client/assets/generated/`、`apps/client/generated/` 和 `build/` 保存可重建制品，源参数、工具脚本及引擎导入配置在 Git 管理。精选评审图和数据摘要进入 `docs/reports/`。局部生成覆盖前验证内容，输出文件逐个原子替换。正式发布使用单次构建的完整版本目录或不可变制品，从干净检出构建并校验配对指纹，再切换到新目录或部署修订。

Linux 开发使用仓库根目录的 Makefile。服务端发布包括二进制、服务端数据与配置，运行时注入凭据和启动参数。客户端通过与编辑器同版的模板生成平台制品。Android 使用内部测试构建，iOS 在 macOS/Xcode 完成签名与设备安装。服务端和数据库迁移、客户端协议兼容和内容版本须先经预发验证。二进制及内容包保留上一个可用版本，数据库用兼容迁移或已演练的恢复计划。Phase 1 新增平台导出、容器和 CI 入口，并为实机与签名环境留证。 [Makefile](../../Makefile)
