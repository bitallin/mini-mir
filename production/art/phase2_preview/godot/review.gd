extends Node3D

const HUD = preload("res://hud.gd")
const STONE = preload("res://stone.gdshader")
const WAYGATE = preload("res://waygate.glb")
const OCCLUSION_REPLAY = preload("res://occlusion_replay.gd")
const RENDER_SAMPLE = preload("res://render_sample.gd")
const STRESS_SAMPLE = preload("res://stress_sample.gd")
const STRESS_CROWD = preload("res://stress_crowd.gd")

const NIGHT = preload("res://nightfall.gd")
const NIGHT_GROUND = preload("res://night_ground.gdshader")
const PAINT = preload("res://paint.gdshader")

var wardrobe := NIGHT.new()
var camera: Camera3D
var hero_shadow: MeshInstance3D
var beast_shadow: MeshInstance3D
var materials: Dictionary[String, Material] = {}


func _ready() -> void:
	var options := OS.get_cmdline_user_args()
	if not options.is_empty() and not options[0].begins_with("--") and options[0] != "nightfall":
		push_error("Expected nightfall")
		get_tree().quit(2)
		return
	var quality := "standard"
	for option in options:
		if option.begins_with("--quality="):
			quality = option.trim_prefix("--quality=")
	if quality not in ["low", "standard"]:
		push_error("Expected --quality=low or --quality=standard")
		get_tree().quit(2)
		return
	var low := quality == "low"
	var stress := 0
	for option in options:
		if option.begins_with("--stress="):
			var raw := option.trim_prefix("--stress=")
			if not raw.is_valid_int() or int(raw) < 1 or int(raw) > 200:
				push_error("Expected --stress=N with N from 1 to 200")
				get_tree().quit(2)
				return
			stress = int(raw)
	if "--measure-stress" in options and stress == 0:
		push_error("--measure-stress requires --stress=N")
		get_tree().quit(2)
		return
	var occlusion_replay := "--occlusion" in options or "--occlusion-verge" in options
	var hide_hud := "--hide-hud" in options
	var no_lamps := "--no-lamps" in options
	var colors: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://nightfall.json"))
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
		wardrobe.collect_gear(instance, player)
		if instance.name.begins_with("Relic_"):
			instance.global_position += NIGHT.RELIC_OFFSET
		if String(instance.name).begins_with("Waywatcher_"):
			var copy := instance.duplicate() as MeshInstance3D
			portrait_world.add_child(copy)
			copy.transform = instance.global_transform
			instance.reparent(player)

	if wardrobe.common.is_empty() or wardrobe.legendary.is_empty():
		push_error("Missing equipment in nightfall GLB")
		get_tree().quit(2)
		return
	NIGHT.light_stage(self, low, not no_lamps)
	var contact := contact_material()
	hero_shadow = add_contact_shadow(player, Vector3(-1.15, .025, .62), Vector2(.98, .81), contact)
	beast_shadow = add_contact_shadow(stage, Vector3(2.14, .025, -1.22), Vector2(1.67, 1.43), contact)
	if stress > 0:
		var crowd := STRESS_CROWD.new()
		add_child(crowd)
		if not crowd.build(player, stage, stress):
			push_error("Missing stress crowd sources in nightfall GLB")
			get_tree().quit(2)
			return
		hero_shadow.visible = false
		beast_shadow.visible = false

	camera = Camera3D.new()
	set_camera(camera, self, Vector3(9.8, 16.2, 14.0), Vector3(-.35, .05, .04), 14.0)
	set_camera(Camera3D.new(), portrait_world, Vector3(-.62, 1.72, 2.14), Vector3(-1.15, 1.32, .62), .78)
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var url := OS.get_environment("NIGHTFALL_TRIAL_URL")
	if not url.is_empty():
		if stress > 0:
			push_error("--stress is not supported in trial replay")
			get_tree().quit(2)
			return
		var trial := preload("res://trial.gd").new()
		add_child(trial)
		trial.start(camera, player, stage, canvas, wardrobe, portrait_world.get_texture(), url)
		hero_shadow.reparent(trial.motion.hero)
		beast_shadow.reparent(trial.motion.beast)
		return
	var hud := HUD.new()
	hud.hold_sample = occlusion_replay or "--measure-render" in options or stress > 0 \
		or Array(options).any(func(option: String) -> bool: return option.begins_with("--snapshot="))
	hud.camera = camera
	hud.telegraph = NIGHT.make_telegraph(self)
	hud.upgraded = "--common" not in options
	hud.gear_changed.connect(wardrobe.equip)
	hud.portrait = portrait_world.get_texture()
	hud.notch_left = "--notch-left" in options
	hud.notch_right = "--notch-right" in options
	hud.show_components = "--components" in options
	canvas.add_child(hud)
	hud.visible = not hide_hud
	if "--replay" in options:
		hud.replay.call_deferred()
	if "--check-hud" in options:
		# The headless display can report a square dummy window regardless of --resolution.
		for option in options:
			if option.begins_with("--hud-size="):
				var extent := option.trim_prefix("--hud-size=").split("x")
				hud.set_anchors_preset(Control.PRESET_TOP_LEFT)
				hud.size = Vector2(int(extent[0]),int(extent[1]))
				hud.layout()
		var errors := preload("res://hud_parity.gd").check(hud)
		if not errors.is_empty():
			push_error(str(errors))
			get_tree().quit(1)
			return
		hud.check_preview.call_deferred()
	if "--measure-render" in options:
		var sample := RENDER_SAMPLE.new()
		add_child(sample)
		sample.collect.call_deferred(quality, "nightfall")
	if "--measure-stress" in options:
		var stress_sample := STRESS_SAMPLE.new()
		add_child(stress_sample)
		stress_sample.collect.call_deferred(quality, stress)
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
	environment.ambient_light_color = Color("#abbde9")
	environment.ambient_light_energy = .42
	world.environment = environment
	parent.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#a4cbff")
	sun.light_energy = .99
	sun.rotation_degrees = Vector3(-48, 137, 0)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-17, 18, 0)
	fill.light_energy = .27
	fill.light_color = Color("#ffdbb5")
	parent.add_child(fill)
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


func add_contact_shadow(parent: Node3D, center: Vector3, footprint: Vector2, material: Material) -> MeshInstance3D:
	var decal := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = footprint
	decal.mesh = quad
	decal.material_override = material
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	decal.position = center
	decal.rotation.x = -PI / 2
	parent.add_child(decal)
	return decal


func palette_material(imported: Material, colors: Dictionary) -> Material:
	var key := imported.resource_name
	if materials.has(key):
		return materials[key]
	if key == "ground":
		var surface := ShaderMaterial.new()
		surface.shader = NIGHT_GROUND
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
	if key == "paint":
		var brush := ShaderMaterial.new()
		brush.shader = PAINT
		materials[key] = brush
		return brush
	if key == "glow":
		var ember := StandardMaterial3D.new()
		ember.albedo_color = Color(colors["ember"])
		ember.roughness = .28
		ember.emission_enabled = true
		ember.emission = ember.albedo_color
		ember.emission_energy_multiplier = 1.5
		materials[key] = ember
		return ember
	var painted := StandardMaterial3D.new()
	painted.albedo_color = Color(colors.get(key, "ff00ff"))
	painted.roughness = 0.76
	painted.cull_mode = BaseMaterial3D.CULL_DISABLED if key == "banner" else BaseMaterial3D.CULL_BACK
	if key in ["flame", "ember"]:
		painted.emission_enabled = true
		painted.emission = painted.albedo_color
		painted.emission_energy_multiplier = 1.5
		painted.roughness = .28
	elif key in ["steel", "brass"]:
		painted.metallic = .2
		painted.roughness = .42
	materials[key] = painted
	return painted
