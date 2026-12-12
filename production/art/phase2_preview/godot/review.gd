extends Node3D

const HUD = preload("res://hud.gd")
const GROUND = preload("res://ground.gdshader")
const STONE = preload("res://stone.gdshader")
const WAYGATE = preload("res://waygate.glb")
const OCCLUSION_REPLAY = preload("res://occlusion_replay.gd")
const RENDER_SAMPLE = preload("res://render_sample.gd")

var camera := Camera3D.new()
var materials: Dictionary[String, Material] = {}


func _ready() -> void:
	var options := OS.get_cmdline_user_args()
	var candidate := options[0] if not options.is_empty() else "mossgate"
	var quality := "standard"
	for option in options:
		if option.begins_with("--quality="):
			quality = option.trim_prefix("--quality=")
	if quality not in ["low", "standard"]:
		push_error("Expected --quality=low or --quality=standard")
		get_tree().quit(2)
		return
	var low := quality == "low"
	var occlusion_replay := "--occlusion" in options or "--occlusion-verge" in options
	var palettes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://palettes.json"))
	if not palettes.has(candidate) or candidate == "shared":
		push_error("Expected mossgate, cinderwatch or frostglass")
		get_tree().quit(2)
		return
	var colors: Dictionary = palettes[candidate].merged(palettes.shared)
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X
	make_lighting(self, not low)
	var stage := WAYGATE.instantiate()
	add_child(stage)
	var portrait_world := SubViewport.new()
	portrait_world.own_world_3d = true
	portrait_world.size = Vector2i(152, 152)
	portrait_world.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(portrait_world)
	make_lighting(portrait_world, false)
	var player := Node3D.new()
	player.name = "PreviewPlayer"
	add_child(player)

	for node in stage.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		for slot in instance.mesh.get_surface_count():
			var imported := instance.mesh.surface_get_material(slot)
			instance.set_surface_override_material(slot, palette_material(imported, colors))
			if imported.resource_name == "ground":
				instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if String(instance.name).begins_with("Waywatcher_"):
			var copy := instance.duplicate() as MeshInstance3D
			portrait_world.add_child(copy)
			copy.transform = instance.global_transform
			instance.reparent(player)

	if low:
		var contact := contact_material()
		add_contact_shadow(player, Vector3(-1.15, .025, .62), Vector2(.98, .81), contact)
		add_contact_shadow(stage, Vector3(2.14, .025, -1.22), Vector2(1.67, 1.43), contact)

	set_camera(camera, self, Vector3(9.8, 16.2, 14.0), Vector3(-.35, .05, .04), 14.0)
	set_camera(Camera3D.new(), portrait_world, Vector3(-.62, 1.72, 2.14), Vector3(-1.15, 1.32, .62), .78)
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var hud := HUD.new()
	hud.hold_sample = occlusion_replay or "--measure-render" in options \
		or Array(options).any(func(option: String) -> bool: return option.begins_with("--snapshot="))
	hud.camera = camera
	hud.portrait = portrait_world.get_texture()
	hud.notch_left = "--notch-left" in options
	hud.notch_right = "--notch-right" in options
	hud.show_components = "--components" in options
	canvas.add_child(hud)
	if "--replay" in options:
		hud.replay.call_deferred()
	if "--check-hud" in options:
		hud.check_preview.call_deferred()
	if "--measure-render" in options:
		var sample := RENDER_SAMPLE.new()
		add_child(sample)
		sample.collect.call_deferred(quality, candidate)
	if occlusion_replay:
		var route := OCCLUSION_REPLAY.new()
		route.camera = camera
		route.player = player
		route.stage = stage
		route.use_verge = "--occlusion-verge" in options
		route.player_moved.connect(hud.move_preview_player)
		add_child(route)

	for option in options:
		if option.begins_with("--snapshot="):
			save_snapshot.call_deferred(option.trim_prefix("--snapshot="))


func save_snapshot(path: String) -> void:
	for frame in range(4):
		await RenderingServer.frame_post_draw
	var result := get_viewport().get_texture().get_image().save_png(path)
	if result != OK:
		push_error("Could not save review frame to %s: %s" % [path, error_string(result)])
	get_tree().quit(0 if result == OK else 1)


func set_camera(view: Camera3D, parent: Node, eye: Vector3, target: Vector3, span: float) -> void:
	parent.add_child(view)
	view.position = eye
	view.look_at(target)
	view.projection = Camera3D.PROJECTION_ORTHOGONAL
	view.keep_aspect = Camera3D.KEEP_HEIGHT
	view.size = span
	view.far = 70
	view.current = true


func make_lighting(parent: Node, shadows: bool) -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#202d32")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#e5edf4")
	environment.ambient_light_energy = .52
	world.environment = environment
	parent.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-49, -38, 0)
	sun.light_energy = .78
	sun.light_color = Color("#ffe6c8")
	sun.shadow_enabled = shadows
	sun.shadow_bias = .13
	sun.shadow_normal_bias = 1.22
	sun.directional_shadow_max_distance = 38
	parent.add_child(sun)


func contact_material() -> StandardMaterial3D:
	var edge := Color("#1d190e00")
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, .5, 1.0])
	gradient.colors = PackedColorArray([Color("#1d190e88"), Color("#1d190e69"), edge])
	var mask := GradientTexture2D.new()
	mask.width = 64
	mask.height = 64
	mask.gradient = gradient
	mask.fill = GradientTexture2D.FILL_RADIAL
	mask.fill_from = Vector2(.5, .5)
	mask.fill_to = Vector2(1, .5)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = mask
	return material


func add_contact_shadow(parent: Node3D, center: Vector3, footprint: Vector2, material: Material) -> void:
	var decal := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = footprint
	decal.mesh = quad
	decal.material_override = material
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	decal.position = center
	decal.rotation.x = -PI / 2
	parent.add_child(decal)


func palette_material(imported: Material, colors: Dictionary) -> Material:
	var key := imported.resource_name
	if materials.has(key):
		return materials[key]
	if key == "ground":
		var surface := ShaderMaterial.new()
		surface.shader = GROUND
		surface.set_shader_parameter("earth", Color(colors.ground[0]))
		surface.set_shader_parameter("verge", Color(colors.ground[1]))
		materials[key] = surface
		return surface
	if key.begins_with("stone") or key.begins_with("paver") or key.begins_with("rock"):
		var masonry := ShaderMaterial.new()
		masonry.shader = STONE
		masonry.set_shader_parameter("stone_tint", Color(colors[key]))
		materials[key] = masonry
		return masonry
	var painted := StandardMaterial3D.new()
	painted.albedo_color = Color(colors.get(key, "ff00ff"))
	painted.roughness = 0.76
	painted.cull_mode = BaseMaterial3D.CULL_DISABLED if key == "banner" else BaseMaterial3D.CULL_BACK
	if key in ["crystal", "flame"]:
		painted.emission_enabled = true
		painted.emission = painted.albedo_color
		painted.emission_energy_multiplier = .45
		painted.roughness = .28
	elif key in ["steel", "brass"]:
		painted.metallic = .2
		painted.roughness = .42
	materials[key] = painted
	return painted
