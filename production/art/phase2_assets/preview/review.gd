extends Node3D

const GROUND := preload("res://ground.gdshader")
const GROUND_EARTH := Color("#4a4d58")
const GROUND_VERGE := Color("#2f3640")

var camera := Camera3D.new()
var character: Node3D
var skeleton: Skeleton3D
var animation_player: AnimationPlayer
var spear: Node3D
var gate: Node3D
var feedback: Node3D
var feedback_spec: Dictionary
var feedback_time := 0.35
var feedback_running := false
var materials: Dictionary[String, Material] = {}


func _ready() -> void:
	var options := OS.get_cmdline_user_args()
	var mode := "gameplay"
	var quality := "standard"
	var pose := "idle"
	var pose_time := 0.5
	var feedback_mode := "inspect"
	for option in options:
		if option.begins_with("--mode="):
			mode = option.trim_prefix("--mode=")
		elif option.begins_with("--quality="):
			quality = option.trim_prefix("--quality=")
		elif option.begins_with("--pose="):
			pose = option.trim_prefix("--pose=")
		elif option.begins_with("--pose-time="):
			pose_time = float(option.trim_prefix("--pose-time="))
		elif option.begins_with("--feedback-time="):
			feedback_time = float(option.trim_prefix("--feedback-time="))
	if quality not in ["low", "standard"]:
		push_error("Expected --quality=low or --quality=standard")
		get_tree().quit(2)
		return
	if mode not in ["gameplay", "panel", "pose"]:
		push_error("Expected --mode=gameplay, panel or pose")
		get_tree().quit(2)
		return
	if pose not in ["idle", "attack"]:
		push_error("Expected --pose=idle or --pose=attack")
		get_tree().quit(2)
		return
	var low := quality == "low"
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X
	feedback_running = "--running" in options
	feedback_spec = JSON.parse_string(FileAccess.get_file_as_string("res://specs/feedback_pickup.json")) as Dictionary
	make_lighting(self, not low)
	add_ground()

	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets.json")) as Dictionary
	var assets: Dictionary = catalog["assets"]
	gate = load(assets["asset.waygate_arch"]["model"]).instantiate() as Node3D
	feedback = load(assets["asset.feedback_pickup"]["model"]).instantiate() as Node3D
	character = load(assets["asset.waywatcher"]["model"]).instantiate() as Node3D
	gate.position = Vector3(-0.62, 0.0, -1.10)
	gate.rotation_degrees = Vector3(0, 180, 0)
	character.position = Vector3(1.48, 0.0, 1.02) if mode == "gameplay" else Vector3(0.0, 0.0, 0.0)
	character.rotation_degrees = Vector3(0, 196, 0) if mode == "gameplay" else Vector3(0, 180, 0)
	feedback.position = Vector3(3.02, 0.0, 0.15)
	add_child(gate)
	add_child(feedback)
	add_child(character)
	prepare_asset_materials(gate)
	prepare_asset_materials(feedback)
	prepare_asset_materials(character)
	select_lod(gate, low)
	select_lod(feedback, low)
	select_lod(character, low)

	skeleton = character.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	animation_player = character.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var attachment := BoneAttachment3D.new()
	skeleton.add_child(attachment)
	attachment.bone_name = "weapon_r"
	var attach_data: Dictionary = assets["asset.waywatcher"]["attachments"][0]
	spear = load(assets[attach_data["asset"]]["model"]).instantiate() as Node3D
	attachment.add_child(spear)
	spear.transform = attachment_transform(attach_data)
	prepare_asset_materials(spear)
	select_lod(spear, low)
	var visible_meshes: Array = []
	for root_node in [gate, feedback, character, spear]:
		for child in root_node.find_children("*", "MeshInstance3D", true, false):
			if (child as MeshInstance3D).visible:
				visible_meshes.append(String(child.name))
	print("VISIBLE_LOD_MESHES ", JSON.stringify(visible_meshes))

	if mode == "panel":
		gate.visible = false
		feedback.visible = false
	elif mode == "pose":
		gate.position = Vector3(-1.70, 0.0, -2.85)
		feedback.position = Vector3(1.35, 0.0, -0.15)
	play_pose(pose, pose_time)

	if low:
		var contact := contact_material()
		add_contact_shadow(character, Vector3(0.0, 0.012, 0.0), Vector2(0.92, 0.78), contact)
		add_contact_shadow(feedback, Vector3(0.0, 0.012, 0.0), Vector2(0.86, 0.86), contact)

	match mode:
		"panel":
			set_camera(camera, self, Vector3(2.45, 2.30, 5.10), Vector3(0.0, 1.05, 0.0), 2.75)
			var fill := DirectionalLight3D.new()
			fill.rotation_degrees = Vector3(-28, 150, 0)
			fill.light_energy = 0.34
			fill.light_color = Color("#dbe8ff")
			fill.shadow_enabled = false
			add_child(fill)
		"pose":
			set_camera(camera, self, Vector3(4.8, 7.3, 8.6), Vector3(0.0, 1.05, 0.0), 4.05)
		_:
			set_camera(camera, self, Vector3(8.2, 12.8, 11.2), Vector3(0.55, 1.05, 0.15), 9.6)
	apply_feedback(feedback_time)

	for option in options:
		if option.begins_with("--snapshot="):
			save_snapshot.call_deferred(option.trim_prefix("--snapshot="))


func _process(delta: float) -> void:
	if feedback_running and feedback != null:
		feedback_time += delta
		apply_feedback(feedback_time)


func attachment_transform(data: Dictionary) -> Transform3D:
	var position: Array = data["position_m"]
	var rotation: Array = data["rotation_deg"]
	var scale_values: Array = data["scale"]
	var basis := Basis.from_euler(Vector3(deg_to_rad(rotation[0]), deg_to_rad(rotation[1]), deg_to_rad(rotation[2])))
	basis = basis.scaled(Vector3(scale_values[0], scale_values[1], scale_values[2]))
	return Transform3D(basis, Vector3(position[0], position[1], position[2]))


func select_lod(root: Node, low: bool) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		var is_lod1 := String(instance.name).ends_with("_LOD1")
		instance.visible = is_lod1 if low else not is_lod1


func play_pose(pose_name: String, time: float) -> void:
	if animation_player == null:
		return
	if pose_name == "idle":
		animation_player.get_animation("idle").loop_mode = Animation.LOOP_LINEAR
	animation_player.play(pose_name)
	animation_player.seek(time, true)
	animation_player.pause()


func apply_feedback(time: float) -> void:
	if feedback == null or feedback_spec.is_empty():
		return
	var pulse: Dictionary = feedback_spec["pulse"]
	var period: float = maxf(0.1, float(pulse["period_s"]))
	var wave := sin(TAU * time / period)
	var lift := float(pulse["hover_m"]) * (0.5 + 0.5 * wave)
	feedback.scale = Vector3(1.0 + 0.025 * wave, float(pulse["beam_scale_y"]) + 0.045 * wave + lift * 0.4, 1.0 + 0.025 * wave)
	for child in feedback.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		for slot in instance.mesh.get_surface_count():
			var material := instance.get_surface_override_material(slot) as StandardMaterial3D
			if material != null and material.resource_name == "PickupGlow":
				material.emission_energy_multiplier = 0.55 + 0.30 * (0.5 + 0.5 * wave)


func prepare_asset_materials(node: Node) -> void:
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
				material.emission_enabled = true
				material.emission = Color("#54cbd8")
				material.emission_energy_multiplier = 0.7
				material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			materials[key] = material
			instance.set_surface_override_material(slot, material)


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
	environment.background_color = Color("#141a22")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#9fb2d8")
	environment.ambient_light_energy = 0.44
	world.environment = environment
	parent.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-49, -38, 0)
	sun.light_energy = 0.86
	sun.light_color = Color("#b8c8ff")
	sun.shadow_enabled = shadows
	sun.shadow_bias = 0.13
	sun.shadow_normal_bias = 1.22
	sun.directional_shadow_max_distance = 38
	parent.add_child(sun)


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
