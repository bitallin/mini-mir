extends Node3D

const GROUND := preload("res://ground.gdshader")
const GROUND_EARTH := Color("#92714c")
const GROUND_VERGE := Color("#61734b")
const GUARD_ACTIONS := ["idle", "move", "attack", "hit", "death", "interact"]
const MONSTER_ACTIONS := ["idle", "move", "attack", "hit", "death"]
const MONSTER_IDS := ["asset.thornhorn_stalker", "asset.thornhorn_elder", "asset.mirebone_colossus"]
const WEAPON_TIERS := ["asset.moss_iron_spear", "asset.lost_moonspine", "asset.eclipse_moonspine"]

var assets: Dictionary
var camera := Camera3D.new()
var feedback: Node3D
var feedback_spec: Dictionary
var feedback_time := 0.35
var no_emission := false
var materials: Dictionary[String, Material] = {}


func _ready() -> void:
	var options := OS.get_cmdline_user_args()
	var mode := "gameplay"
	var quality := "standard"
	var pose := "idle"
	var pose_time := 0.5
	var weapon := ""
	for option in options:
		if option.begins_with("--mode="):
			mode = option.trim_prefix("--mode=")
		elif option.begins_with("--quality="):
			quality = option.trim_prefix("--quality=")
		elif option.begins_with("--pose="):
			pose = option.trim_prefix("--pose=")
		elif option.begins_with("--pose-time="):
			pose_time = float(option.trim_prefix("--pose-time="))
		elif option.begins_with("--weapon="):
			weapon = option.trim_prefix("--weapon=")
		elif option.begins_with("--feedback-time="):
			feedback_time = float(option.trim_prefix("--feedback-time="))
		elif option == "--no-emission":
			no_emission = true
	if quality not in ["low", "standard"]:
		push_error("Expected --quality=low or --quality=standard")
		get_tree().quit(2)
		return
	if mode not in ["gameplay", "weapon", "weapon-closeup", "monsters", "pose"]:
		push_error("Expected --mode=gameplay, weapon, weapon-closeup, monsters or pose")
		get_tree().quit(2)
		return
	if mode == "monsters":
		if pose not in MONSTER_ACTIONS:
			push_error("Expected monster --pose in %s" % [MONSTER_ACTIONS])
			get_tree().quit(2)
			return
	elif pose not in GUARD_ACTIONS:
		push_error("Expected guard --pose in %s" % [GUARD_ACTIONS])
		get_tree().quit(2)
		return
	if weapon != "" and not WEAPON_TIERS.has(weapon):
		push_error("Unknown --weapon=%s" % weapon)
		get_tree().quit(2)
		return
	var low := quality == "low"
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X
	feedback_spec = JSON.parse_string(FileAccess.get_file_as_string("res://specs/feedback_pickup.json")) as Dictionary
	assets = JSON.parse_string(FileAccess.get_file_as_string("res://assets.json"))["assets"] as Dictionary
	make_lighting(self, not low)
	add_ground()
	feedback = _instance("asset.feedback_pickup", low)
	feedback.name = "FeedbackReview"
	add_child(feedback)
	_place_feedback(Vector3(10.0, 0.0, 10.0))

	match mode:
		"gameplay":
			_setup_gameplay(low, pose, pose_time)
		"weapon":
			_setup_weapon_lineup(low, pose_time)
		"weapon-closeup":
			_setup_weapon_closeup(low, weapon if weapon != "" else WEAPON_TIERS[0], pose, pose_time)
		"monsters":
			_setup_monsters(low, pose, pose_time)
		"pose":
			_setup_guard_pose(low, weapon if weapon != "" else _default_weapon(), pose, pose_time)
	_apply_feedback(feedback_time)

	for option in options:
		if option.begins_with("--snapshot="):
			save_snapshot.call_deferred(option.trim_prefix("--snapshot="))


func _default_weapon() -> String:
	for fit in assets["asset.waywatcher"]["attachments"]:
		if fit.get("default", false):
			return fit["asset"]
	return assets["asset.waywatcher"]["attachments"][0]["asset"]


func _fit_for(asset_id: String) -> Dictionary:
	for fit in assets["asset.waywatcher"]["attachments"]:
		if fit["asset"] == asset_id:
			return fit
	push_error("No fit for weapon %s" % asset_id)
	return {}


func _instance(asset_id: String, low: bool) -> Node3D:
	var entry: Dictionary = assets[asset_id]
	var node := (load(entry["model"]) as PackedScene).instantiate() as Node3D
	_prepare_asset_materials(node)
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		var is_lod1 := String(instance.name).ends_with("_LOD1")
		instance.visible = is_lod1 if low else not is_lod1
	return node


func _make_guard(low: bool, weapon_id: String) -> Dictionary:
	var guard := _instance("asset.waywatcher", low)
	var skeleton := guard.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player := guard.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var fit := _fit_for(weapon_id)
	var weapon := _instance(weapon_id, low)
	var attachment := BoneAttachment3D.new()
	skeleton.add_child(attachment)
	attachment.bone_name = fit["socket"]
	attachment.add_child(weapon)
	weapon.transform = _attachment_transform(fit)
	return {"node": guard, "player": player, "weapon": weapon}


func _pose_guard(guard: Dictionary, pose: String, pose_time: float) -> void:
	var player := guard["player"] as AnimationPlayer
	if not player.has_animation(pose):
		return
	if pose == "idle" or pose == "move":
		player.get_animation(pose).loop_mode = Animation.LOOP_LINEAR
	else:
		player.get_animation(pose).loop_mode = Animation.LOOP_NONE
	player.play(pose)
	player.seek(pose_time, true)
	player.pause()


func _pose_monster(node: Node3D, pose: String, pose_time: float) -> void:
	var players := node.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	var player := players[0] as AnimationPlayer
	if not player.has_animation(pose):
		return
	if pose == "idle" or pose == "move":
		player.get_animation(pose).loop_mode = Animation.LOOP_LINEAR
	else:
		player.get_animation(pose).loop_mode = Animation.LOOP_NONE
	player.play(pose)
	player.seek(pose_time, true)
	player.pause()


func _setup_gameplay(low: bool, pose: String, pose_time: float) -> void:
	var gate := _instance("asset.waygate_arch", low)
	gate.position = Vector3(-2.45, 0.0, -2.05)
	gate.rotation_degrees = Vector3(0, 180, 0)
	add_child(gate)
	_place_feedback(Vector3(2.75, 0.0, 0.25))

	var guard := _make_guard(low, _default_weapon())
	var guard_node := guard["node"] as Node3D
	guard_node.position = Vector3(1.1, 0.0, 1.1)
	guard_node.rotation_degrees = Vector3(0, 196, 0)
	add_child(guard_node)
	_pose_guard(guard, pose, pose_time)

	var placements := [
		["asset.thornhorn_stalker", Vector3(-0.55, 0.0, 0.55), 205.0],
		["asset.thornhorn_elder", Vector3(-0.45, 0.0, -1.2), 172.0],
		["asset.mirebone_colossus", Vector3(2.85, 0.0, -1.85), 168.0],
	]
	var index := 0
	for placement in placements:
		var monster := _instance(placement[0], low)
		monster.position = placement[1]
		monster.rotation_degrees = Vector3(0, placement[2], 0)
		add_child(monster)
		_pose_monster(monster, pose, pose_time)
		if low:
			_add_monster_contact(monster, index)
		index += 1
	if low:
		add_contact_shadow(self, Vector3(1.1, 0.012, 1.1), Vector2(0.92, 0.78), contact_material())
	set_camera(camera, self, Vector3(8.3, 12.8, 11.5), Vector3(0.45, 1.35, -0.05), 10.1)


func _add_monster_contact(monster: Node3D, index: int) -> void:
	var footprints := [Vector2(1.35, 2.0), Vector2(1.7, 2.45), Vector2(2.9, 3.6)]
	var footprint: Vector2 = footprints[clamp(index, 0, 2)]
	var decal := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = footprint
	decal.mesh = quad
	decal.material_override = contact_material()
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	decal.position = monster.position + Vector3(0.0, 0.012, 0.0)
	decal.rotation.x = -PI / 2.0
	add_child(decal)


func _setup_weapon_lineup(low: bool, pose_time: float) -> void:
	var positions := [-1.35, 0.0, 1.35]
	for index in range(WEAPON_TIERS.size()):
		var guard := _make_guard(low, WEAPON_TIERS[index])
		var node := guard["node"] as Node3D
		node.position = Vector3(positions[index], 0.0, 0.0)
		node.rotation_degrees = Vector3(0, 180, 0)
		add_child(node)
		_pose_guard(guard, "idle", pose_time)
		if low:
			add_contact_shadow(self, node.position + Vector3(0.0, 0.012, 0.0), Vector2(0.92, 0.78), contact_material())
	set_camera(camera, self, Vector3(0.0, 1.85, 5.6), Vector3(0.0, 1.02, 0.0), 3.1)
	_add_panel_fill()


func _setup_weapon_closeup(low: bool, weapon_id: String, pose: String, pose_time: float) -> void:
	var guard := _make_guard(low, weapon_id)
	var node := guard["node"] as Node3D
	node.rotation_degrees = Vector3(0, 180, 0)
	add_child(node)
	_pose_guard(guard, pose, pose_time)
	if low:
		add_contact_shadow(self, Vector3(0.0, 0.012, 0.0), Vector2(0.92, 0.78), contact_material())
	set_camera(camera, self, Vector3(1.15, 2.0, 5.2), Vector3(0.0, 1.08, 0.0), 2.5)
	_add_panel_fill()


func _setup_monsters(low: bool, pose: String, pose_time: float) -> void:
	var placements := [
		["asset.thornhorn_stalker", Vector3(-2.35, 0.0, 0.25), 192.0],
		["asset.thornhorn_elder", Vector3(-0.15, 0.0, -0.15), 175.0],
		["asset.mirebone_colossus", Vector3(2.55, 0.0, -0.45), 184.0],
	]
	for index in range(placements.size()):
		var placement: Array = placements[index]
		var monster := _instance(placement[0], low)
		monster.position = placement[1]
		monster.rotation_degrees = Vector3(0, placement[2], 0)
		add_child(monster)
		_pose_monster(monster, pose, pose_time)
		if low:
			_add_monster_contact(monster, index)
	set_camera(camera, self, Vector3(3.2, 4.9, 9.4), Vector3(0.35, 1.55, -0.1), 5.35)
	_add_panel_fill()


func _setup_guard_pose(low: bool, weapon_id: String, pose: String, pose_time: float) -> void:
	var guard := _make_guard(low, weapon_id)
	var node := guard["node"] as Node3D
	node.rotation_degrees = Vector3(0, 180, 0)
	add_child(node)
	_pose_guard(guard, pose, pose_time)
	if low:
		add_contact_shadow(self, Vector3(0.0, 0.012, 0.0), Vector2(0.92, 0.78), contact_material())
	set_camera(camera, self, Vector3(2.9, 2.7, 5.4), Vector3(0.0, 0.92, 0.0), 3.05)
	_add_panel_fill()


func _place_feedback(position: Vector3) -> void:
	feedback.position = position


func _apply_feedback(time: float) -> void:
	if feedback == null or feedback_spec.is_empty():
		return
	var pulse: Dictionary = feedback_spec["pulse"]
	var period: float = maxf(0.1, float(pulse["period_s"]))
	var wave := sin(TAU * time / period)
	var lift := float(pulse["hover_m"]) * (0.5 + 0.5 * wave)
	var scale_y := float(pulse["beam_scale_y"]) + 0.045 * wave + lift * 0.4
	if feedback.position.x < 9.0:
		feedback.scale = Vector3(1.0 + 0.025 * wave, scale_y, 1.0 + 0.025 * wave)
	if no_emission:
		return
	for child in feedback.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		for slot in instance.mesh.get_surface_count():
			var material := instance.get_surface_override_material(slot) as StandardMaterial3D
			if material != null and material.resource_name == "PickupGlow":
				material.emission_energy_multiplier = 0.55 + 0.30 * (0.5 + 0.5 * wave)


func _prepare_asset_materials(node: Node) -> void:
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		for slot in instance.mesh.get_surface_count():
			var imported := instance.mesh.surface_get_material(slot) as StandardMaterial3D
			if imported == null:
				continue
			var key := imported.resource_name
			if materials.has(key):
				instance.set_surface_override_material(slot, materials[key])
				continue
			var material := imported.duplicate() as StandardMaterial3D
			material.vertex_color_use_as_albedo = true
			material.cull_mode = BaseMaterial3D.CULL_BACK
			if key == "PickupGlow":
				material.emission_enabled = not no_emission
				material.emission = Color("#54cbd8")
				material.emission_energy_multiplier = 0.7
				material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			materials[key] = material
			instance.set_surface_override_material(slot, material)


func _add_panel_fill() -> void:
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-28, 150, 0)
	fill.light_energy = 0.34
	fill.light_color = Color("#dbe8ff")
	fill.shadow_enabled = false
	add_child(fill)


func _attachment_transform(data: Dictionary) -> Transform3D:
	var position: Array = data["position_m"]
	var rotation: Array = data["rotation_deg"]
	var scale_values: Array = data["scale"]
	var basis := Basis.from_euler(Vector3(deg_to_rad(rotation[0]), deg_to_rad(rotation[1]), deg_to_rad(rotation[2])))
	basis = basis.scaled(Vector3(scale_values[0], scale_values[1], scale_values[2]))
	return Transform3D(basis, Vector3(position[0], position[1], position[2]))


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
	environment.ambient_light_energy = 0.52
	world.environment = environment
	parent.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-49, -38, 0)
	sun.light_energy = 0.78
	sun.light_color = Color("#ffe6c8")
	sun.shadow_enabled = shadows
	sun.shadow_bias = 0.13
	sun.shadow_normal_bias = 1.22
	sun.directional_shadow_max_distance = 38
	parent.add_child(sun)


func add_ground() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(34.0, 34.0)
	ground.mesh = plane
	var mesh_data := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var half := 17.0
	var step := 0.5
	var grid := int(half * 2.0 / step)
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for row in range(grid + 1):
		for column in range(grid + 1):
			var x := -half + column * step
			var z := -half + row * step
			vertices.append(Vector3(x, 0.0, z))
			var path_distance := absf(x - 0.3 * sin(z * 0.45))
			var path := clampf((path_distance - 1.15 + 0.24 * sin(z * 0.9)) / 1.25, 0.0, 1.0)
			var fleck := 0.96 + 0.04 * cos(x * 1.5 + z)
			colors.append(Color(path, fleck, 0.5, 1.0))
	for row in range(grid):
		for column in range(grid):
			var a := row * (grid + 1) + column
			indices.append_array([a, a + 1, a + grid + 1, a + 1, a + grid + 2, a + grid + 1])
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh_data.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = GROUND
	material.set_shader_parameter("earth", GROUND_EARTH)
	material.set_shader_parameter("verge", GROUND_VERGE)
	mesh_data.surface_set_material(0, material)
	ground.mesh = mesh_data
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)


func contact_material() -> StandardMaterial3D:
	var edge := Color("#1d190e00")
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	gradient.colors = PackedColorArray([Color("#1d190e88"), Color("#1d190e69"), edge])
	var mask := GradientTexture2D.new()
	mask.width = 64
	mask.height = 64
	mask.gradient = gradient
	mask.fill = GradientTexture2D.FILL_RADIAL
	mask.fill_from = Vector2(0.5, 0.5)
	mask.fill_to = Vector2(1.0, 0.5)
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
