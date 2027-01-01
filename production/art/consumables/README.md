# 消耗品栏图标（原创 Blender 程序化渲染）

HUD 底部 6 格消耗品栏与物品图标的正式美术资产，采用负责人确认的「余烬暖金」灯光
（暖橙主光 + 余烬轮廓光，贴合余烬月城火光环境）。全部几何、材质、徽记与灯光都由
[`render_icons.py`](render_icons.py) 在 Blender 4.5.17 LTS 中程序化构建并经 Cycles 渲染，
不引用任何外部模型、贴图、字体或第三方图标，版权与项目其他原创资产一致。

## 文件

| 路径 | 说明 |
| --- | --- |
| `render_icons.py` | 生成器：7 件道具模型 + 相机/灯光/合成器 |
| `../../../apps/client/combat/icons/consumables/*.png` | 正式图标，256 × 256 RGBA、8 bit、已启用 mipmap 导入 |

图标 7 件：`health_potion`（烬月药剂·圆腹红瓶）、`greater_potion`（强效烬月药剂·六棱金瓶）、
`return_scroll`（回城石·八角符文石 + 青绿月牙徽记 + 暖金月星）、`random_scroll`（随机传送石·暗紫符文石 +
碎裂星环）、以及面向未来消耗品的内容兜底 `fallback_travel`（符文界石）、`fallback_potion`（青蓝药瓶）、
`fallback_consumable`（封印圣球）。未来新增消耗品只需 `kind=consumable` 且有 `use` 规则；有同名 PNG
时直接使用，没有时按效果族落到兜底图标（传送→符文界石，治疗→药瓶，其余→圣球）。

## 复现

```powershell
blender -b --factory-startup --python production/art/consumables/render_icons.py -- `
  --out apps/client/combat/icons/consumables --items all --samples 192 --size 256
```

`render_icons.py` 使用 OptiX/CUDA（不可用时回退 CPU）、固定随机种子 7、Standard 视图变换、透明胶片与
Fog Glow 辉光合成节点；整套 7 件在 RTX 4070 SUPER 上约 4 秒。单件预览默认 320 px / 96 采样。

## 正式图标 SHA-256（256 × 256）

| 文件 | SHA-256 |
| --- | --- |
| `health_potion.png` | `b78e9ec41b6c2d62b5bdb63407418eb3022f2a5d8cf0a08e8f808e3843126133` |
| `greater_potion.png` | `29bc897a4ba092c2abff1d0aec44fa0fbb6035656f1069f25f455f11a2455d61` |
| `return_scroll.png` | `7ba5d4a0316aba3f8ea08d8c0723e4824064bf9f29a4a08d26537da505243e7b` |
| `random_scroll.png` | `61c333d2ca90d913cc111f9ee9e1dc3c18203d9b250aa9d654d308b332470abc` |
| `fallback_travel.png` | `9521d2d8021f823052e5f862cd071038517ad2e3df40ed9eaba04b0b14f3fa4b` |
| `fallback_potion.png` | `5e5ae336c1e81ba707e1749262684fb7fe957c2d0b4247a71bbcb9cbd9a521ef` |
| `fallback_consumable.png` | `60460b43842da808080d494019b6ddbee4a9492979457a42cf9fe81fd319f23b` |

全部 7 件合计约 392 KB。渲染带降噪与 GPU 采样，重渲染可能产生像素级差异；正式文件以上表哈希为准。

## 外部素材调研记录

已检索 CC0 暗黑奇幻 RPG 图标包（`designclarity/rpg-icon-mega-pack`、`pixelartvfx` 128 px 图标包、
Summer Engine Accessories & Consumables Icons、`game-icons.net` CC BY 3.0 等）。候选均为像素风、
扁平线稿或风格不统一的单件图标，无法与本作暗黑写实 + 余烬/月辉色板的 HUD 保持一致，且部分为
AI 批量产出、授权说明不完整，因此没有引入外部素材，改为程序化原创建模渲染。
