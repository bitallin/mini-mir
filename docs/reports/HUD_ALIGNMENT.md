# 正式 HUD 对齐夜幕基准（2026-12-21）

按 [界面规范](../design/UI_UX_DESIGN.md) 的唯一布局基准 [夜幕横屏截图](phase-2/nightfall/hud.png)（用户提供 `nogit/image.png`，960×540 逻辑画布）重排正式联机 `CombatHud`。Phase 4/6/7/8 的入口与交互保留并绑定到基准槽位，不修改服务端协议、玩法与数值。

## 改动

- `apps/client/combat/combat_hud.gd`：布局与命中改为夜幕基准坐标；身份组、目标卡、顶部导航、圆形小地图组、任务卷轴、左侧导航、摇杆、四技能弧形槽与普攻、底部双行聊天和系统状态行；拾取/交谈/决斗/活动条迁入基准槽位；锁定、切换目标与任务折叠可交互；文字分组延迟批量绘制。
- `apps/client/combat/combat_ui.gd` + `apps/client/combat/combat_hud_painter.gd`：夜幕矢量符形与按钮/面板皮肤启动时烘焙为 512×768 图集，9-slice 面板遮罩、图集标记；保留 headless/首帧直接绘制回退。
- `apps/client/combat/combat_stage.gd`：怪物与目标视图补充 `boss` 字段，驱动目标卡「【首领】」。
- `apps/client/tests/combat_hud_smoke.gd`：9 组尺寸×刘海矩阵改为基准锚点/设计尺寸/圆形间距与新增区域碰撞断言。

## 数据映射

只用服务端真实字段，不伪造数值：头像为项目原创矢量兜帽守夜人胸像（无立绘资产）；属性牌标题为当前武器（稀有/史诗按品质色），2×2 格为 攻击 / 生命 / 活动经验加成 / 行囊件数；蓝条为战技冷却/就绪比例与名称/剩余秒数；状态栏五格为 普攻、战技、自动战斗、营地/野外、活动加成；目标卡「【首领】」来自 `boss` 配置（烬冠领主）；系统状态行显示时间与在线/离线，不显示虚构延迟；未接入的顶部/左侧导航与药剂保持禁用（点击取消音）。

## 实测环境与结果

Linux x86-64，Godot 4.7.2，Mesa llvmpipe / gl_compatibility，Xvfb（`DISPLAY=:97`）。

| 验证 | 结果 |
| --- | --- |
| `combat_hud_smoke.gd` 9 组尺寸×刘海 | 全部 PASS（960×540、1170×540、1200×540 × 无/左/右刘海） |
| 无头烟测 | `phase0_smoke`、`assets_smoke`、`maps_smoke`、`touch_move_smoke`、`mobile_entry_smoke`、`world_connection_smoke`、`realm_entry_smoke` 均 PASS |
| 960×540 空场景 HUD 预览 | 绘制调用 653→70，图元 28,267→2,235（见下方对照） |
| `tools/combat/check.py --modes visual` | PASS：标准档 **118** draw calls / 100,467 primitives（≤160/200k）；低档 **89** / 38,543（≤120/120k）；帧时 P95 61.97 / 33.33 ms |
| `tools/growth/check.py --modes visual` | 重跑 PASS：标准档峰值 **139** draw calls / 122,030 primitives（≤180/200k）；低档 **91**（≤130/120k）；P95 65.43 / 30.46 ms。首轮在等级事件断言处失败（`growth_final.xp=75` 未到 Lv2，日志无 HUD 报错），原样重跑通过 |

## 截图

![夜幕基准（上）与对齐后正式 HUD 预览（下）](hud-alignment/reference_vs_aligned.png)

- 标准档营地出生：[standard_camp_spawn.png](hud-alignment/standard_camp_spawn.png)
- 标准档目标锁定：[standard_target_lock.png](hud-alignment/standard_target_lock.png)
- 低档营地出生：[low_camp_spawn.png](hud-alignment/low_camp_spawn.png)

## 缺口

- 角色头像为项目原创矢量胸像，仍缺正式角色立绘/3D 头像资源。
- 顶部/左侧未接入入口与药剂仅为视觉占位（点击播放取消音），后续扩展到对应玩法时再接入。
- 低档按钮皮肤保留细微烘焙阴影；真机触控、字体覆盖与人工美术评审按设备清单外采。
