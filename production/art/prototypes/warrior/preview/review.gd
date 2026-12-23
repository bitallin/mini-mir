extends Node3D

# Isolated review scene for the open-source warrior prototype. It loads the
# generated GLB, hides LOD1 unless --quality=low and poses the chosen clip at
# an explicit time so the Mir-aligned attack beats can be captured headlessly.

const ACTIONS := ["idle", "move", "attack", "hit", "death", "interact"]
const CAMERAS := ["game", "front", "back", "side"]

var camera := Camera3D.new()
var actor: Node3D
var player: AnimationPlayer
var materials: Dictionary[String, Material] = {}


func _ready() -> void:
	var action := "idle"
	var pose_time := 0.5
	var quality := "standard"
	var camera_mode := "game"
	var snapshot := ""
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--action="):
			action = option.trim_prefix("--action=")
		elif option.begins_with("--time="):
			pose_time = float(option.trim_prefix("--time="))
		elif option.begins_with("--quality="):
			quality = option.trim_prefix("--quality=")
		elif option.begins_with("--camera="):
			camera_mode = option.trim_prefix("--camera=")
		elif option.begins_with("--snapshot="):
			snapshot = option.trim_prefix("--snapshot=")
	if action not in ACTIONS:
		push_error("Expected --action in %s" % [ACTIONS])
		get_tree().quit(2)
		return
	if quality not in ["low", "standard"]:
		push_error("Expected --quality=low or --quality=standard")
		get_tree().quit(2)
		return
	if camera_mode not in CAMERAS:
		push_error("Expected --camera in %s" % [CAMERAS])
		get_tree().quit(2)
		return
	if not is_finite(pose_time) or pose_time < 0.0:
		push_error("Expected non-negative --time")
		get_tree().quit(2)
		return
	var low := quality == "low"
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X
	_make_lighting(not low)
	_make_ground()
	_spawn_actor(low)
	_pose(action, pose_time)
	_set_camera(camera_mode)
	if snapshot != "":
		_save_snapshot.call_deferred(snapshot)


func _spawn_actor(low: bool) -> void:
	var scene := load("res://assets/warrior_prototype.glb") as PackedScene
	if scene == null:
		push_error("Could not load warrior_prototype.glb")
		get_tree().quit(1)
		return
	actor = scene.instantiate() as Node3D
	_prepare_materials(actor)
	for child in actor.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		var is_lod1 := String(instance.name).ends_with("_LOD1")
		instance.visible = is_lod1 if low else not is_lod1
	add_child(actor)
	var players := actor.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		push_error("Warrior GLB has no AnimationPlayer")
		get_tree().quit(1)
		return
	player = players[0] as AnimationPlayer
	player.playback_default_blend_time = 0.0
	for name in ["idle", "move"]:
		if player.has_animation(name):
			player.get_animation(name).loop_mode = Animation.LOOP_LINEAR
	for name in ["attack", "hit", "death", "interact"]:
		if player.has_animation(name):
			player.get_animation(name).loop_mode = Animation.LOOP_NONE


func _prepare_materials(node: Node) -> void:
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance.mesh == null:
			continue
		for slot in instance.mesh.get_surface_count():
			var imported := instance.mesh.surface_get_material(slot) as StandardMaterial3D
			if imported == null:
				continue
			var key := imported.resource_name
			if materials.has(key):
				instance.set_surface_override_material(slot, materials[key])
				continue
			var painted := imported.duplicate() as StandardMaterial3D
			# Skin/eye/hair COLOR_0 is white so this is safe for every slot.
			painted.vertex_color_use_as_albedo = true
			painted.cull_mode = BaseMaterial3D.CULL_BACK
			materials[key] = painted
			instance.set_surface_override_material(slot, painted)


func _pose(action: String, pose_time: float) -> void:
	if player == null or not player.has_animation(action):
		push_error("Missing animation %s" % action)
		get_tree().quit(1)
		return
	var animation := player.get_animation(action)
	player.play(action)
	player.seek(minf(pose_time, animation.length), true)
	player.pause()


func _set_camera(mode: String) -> void:
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	match mode:
		"front":
			camera.position = Vector3(-2.5, 2.4, 4.8)
			camera.size = 2.45
		"back":
			camera.position = Vector3(-2.1, 2.65, -4.9)
			camera.size = 2.5
		"side":
			camera.position = Vector3(-4.8, 2.1, 0.7)
			camera.size = 2.45
		_:
			camera.position = Vector3(-4.0, 5.6, 5.2)
			camera.size = 3.15
	camera.look_at(Vector3(0.0, 1.0, 0.0))
	camera.current = true


func _make_lighting(shadows: bool) -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#05070c")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#a9bce0")
	environment.ambient_light_energy = 0.72
	world.environment = environment
	add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50, -36, 0)
	key.light_energy = 1.65
	key.light_color = Color("#ffe3c4")
	key.shadow_enabled = shadows
	key.shadow_bias = 0.08
	key.shadow_normal_bias = 1.0
	key.directional_shadow_max_distance = 20.0
	add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-28, 155, 0)
	rim.light_energy = 0.9
	rim.light_color = Color("#8eaaff")
	rim.shadow_enabled = false
	add_child(rim)


func _make_ground() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(20.0, 20.0)
	ground.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#1a1f29")
	material.roughness = 0.94
	ground.material_override = material
	ground.position = Vector3(0.0, -0.01, 0.0)
	add_child(ground)


func _save_snapshot(path: String) -> void:
	for frame in range(4):
		await RenderingServer.frame_post_draw
	var result := get_viewport().get_texture().get_image().save_png(path)
	if result != OK:
		push_error("Could not save review frame to %s: %s" % [path, error_string(result)])
	get_tree().quit(0 if result == OK else 1)
