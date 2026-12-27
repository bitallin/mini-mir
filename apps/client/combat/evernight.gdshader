// 烬月大陆地图套件 · 地面三层混合（裸地 / 道路 / 铺装）
// 读取 Map_Ground 顶点色：R=道路权重，B=铺装权重（与 continent_map.py / map_scene.py 一致）。
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#define EVERNIGHT
uniform sampler2D moonstone : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float plaza_radius = 44.41;
uniform float mosaic_radius = 9.145;
#include "res://combat/map_kit_ground.gdshaderinc"
