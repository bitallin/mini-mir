extends RefCounted

const RELIC_OFFSET := Vector3(-.5, 0, .94)
const TELEGRAPH := preload("res://telegraph.gdshader")
const FIRES := [
	Vector3(-8.03, 1.25, -.74), Vector3(-3.67, 1.25, -.74),
	Vector3(-4.5, .66, 3.9), Vector3(4.7, 1.25, 3.24),
	Vector3(1.45, .65, -4), Vector3(-6.36, .63, -1.76)
]

var common: Array[MeshInstance3D] = []
var legendary: Array[MeshInstance3D] = []


func collect_gear(mesh: MeshInstance3D, player: Node3D) -> void:
	if mesh.name.begins_with("Common_"):
		common.append(mesh)
	elif mesh.name.begins_with("Legendary_"):
		legendary.append(mesh)
	else:
		return
	mesh.reparent(player)


func equip(upgraded: bool) -> void:
	for part in common:
		part.visible = not upgraded
	for part in legendary:
		part.visible = upgraded


static func make_telegraph(parent: Node3D) -> MeshInstance3D:
	var indicator := MeshInstance3D.new()
	var surface := QuadMesh.new()
	surface.size = Vector2(5.6, 5.6)
	indicator.mesh = surface
	var material := ShaderMaterial.new()
	material.shader = TELEGRAPH
	indicator.material_override = material
	indicator.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(indicator)
	indicator.position = Vector3(2.14, .063, -1.22)
	indicator.rotation = Vector3(-PI/2, atan2(3.29, -1.84), 0)
	return indicator


static func light_stage(parent: Node3D, low: bool, lamps := true) -> void:
	var halo := GradientTexture2D.new()
	halo.width = 96
	halo.height = 96
	halo.fill = GradientTexture2D.FILL_RADIAL
	halo.fill_from = Vector2(.5, .5)
	halo.fill_to = Vector2(1., .5)
	halo.gradient = Gradient.new()
	halo.gradient.offsets = PackedFloat32Array([0., .14, .45, 1.])
	halo.gradient.colors = PackedColorArray([Color("#fff3c3ef"), Color("#ff9a3c99"),
		Color("#ff550435"), Color("#ff3a0000")])
	for index in FIRES.size():
		var fire: Vector3 = FIRES[index]
		var large := index < 2
		var glow := Sprite3D.new()
		glow.texture = halo
		glow.position = fire
		glow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		glow.pixel_size = .022 if large else .011
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(glow)
		if lamps and (large or not low):
			var lamp := OmniLight3D.new()
			lamp.position = fire
			lamp.light_color = Color("#ff873a")
			lamp.light_energy = 5.1 if large else 1.5
			lamp.omni_range = 3.8 if large else 1.85
			lamp.omni_attenuation = 1.35
			parent.add_child(lamp)
