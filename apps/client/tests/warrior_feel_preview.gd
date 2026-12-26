extends SceneTree

# Art-review capture for the warrior action-combat feel layer. Renders the
# real trail/impact shaders, the formal actor pose and the skeleton-snapshot
# afterimage on a neutral stage so geometry and alpha can be judged in isolation.

const ACTOR = preload("res://combat/combat_actor.gd")
const STAGE = preload("res://combat/combat_stage.gd")
const FEEL = preload("res://combat/combat_feel.gd")
const ATTACK_CATALOG = preload("res://combat/combat_attack_catalog.gd")
const ASSETS := "res://generated/assets.json"

var _out_dir := "/tmp/warrior_feel_preview"
var _world: Node3D
var _camera: Camera3D
var _actor
var _stage
var _entries: Dictionary


func _initialize() -> void:
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--out="):
			_out_dir = option.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ASSETS))
	if not parsed is Dictionary:
		_fail("asset catalog missing")
		return
	_entries = (parsed as Dictionary).get("assets", {})
	_world = Node3D.new()
	root.add_child(_world)
	_build_stage()
	_build_actor()
	await process_frame
	await process_frame

	await _capture_arc_trail()
	await _capture_line_trail()
	await _capture_impact()
	await _capture_afterimage()
	quit(0)


func _build_stage() -> void:
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#2c3442")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#b3c2d6")
	environment.ambient_light_energy = 0.62
	env.environment = environment
	_world.add_child(env)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(18, 18)
	ground.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#6b655a")
	material.roughness = 0.95
	ground.material_override = material
	_world.add_child(ground)
	_camera = Camera3D.new()
	_camera.fov = 38.0
	_camera.position = Vector3(2.2, 2.5, -5.0)
	_camera.look_at_from_position(_camera.position, Vector3(0.9, 0.95, 0.0), Vector3.UP)
	_world.add_child(_camera)
	_camera.current = true
	var key := DirectionalLight3D.new()
	key.light_color = Color("#ffe4c2")
	key.light_energy = 1.7
	key.rotation_degrees = Vector3(-46.0, 32.0, 0.0)
	_world.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("#8eb0e6")
	fill.light_energy = 0.55
	fill.rotation_degrees = Vector3(-20.0, -140.0, 0.0)
	_world.add_child(fill)
	_stage = STAGE.new()
	_stage.set("low", false)
	_stage.set("camera", _camera)
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_stage.set("_impact_mesh", quad)
	_world.add_child(_stage)


func _build_actor() -> void:
	_actor = ACTOR.new()
	_world.add_child(_actor)
	if not _actor.build(_entries, "asset.waywatcher", false, {}):
		_fail("actor build failed")
		return
	_actor.rotation.y = -PI / 2.0
	for fit in _entries["asset.waywatcher"].get("attachments", []):
		if String(fit.get("asset", "")) == "asset.moss_iron_spear":
			_actor.attach_weapon(_entries, "asset.moss_iron_spear", fit, false, {})
			break


# Poses the actor on the unified overhead slash at `fraction` of the authored
# clip (0..1). Every attack skill shares this clip; only the VFX differ.
func _pose(fraction: float) -> void:
	_actor.set_manual_mode(true)
	var profile: Dictionary = ATTACK_CATALOG.profile_for("", {}, 24, 4, 0)
	_actor.begin_attack_cycle(profile)
	var target := clampf(fraction, 0.0, 1.0) * ATTACK_CATALOG.CLIP_END_S
	var elapsed := 0.0
	while elapsed < target:
		var step := minf(1.0 / 120.0, target - elapsed)
		_actor.manual_advance(step)
		elapsed += step
	await process_frame
	await process_frame


func _capture_arc_trail() -> void:
	await _pose(0.58)
	var colors := [Color("#6fd2ff"), Color("#f2fbff"), Color("#1f6c9f")]
	_stage.call("_launch_trail", {
		"kind": "arc", "origin": _actor.position, "dir": Vector2(1, 0),
		"half_angle": 2.02, "range": 2.36, "width": 0.62, "life": 0.44,
		"tilt": 0.20, "flip": 0.0, "colors": colors, "intensity": 1.08, "height": 1.10,
	})
	_set_latest_age(0.30)
	await _save("trail_arc")
	_stage.call("_clear_feel_fx")


func _capture_line_trail() -> void:
	await _pose(0.55)
	var colors := [Color("#8fe6ff"), Color("#ffffff"), Color("#247dab")]
	_stage.call("_launch_trail", {
		"kind": "line", "origin": _actor.position, "dir": Vector2(1, 0),
		"half_angle": 0.18, "range": 3.28, "width": 0.42, "life": 0.30,
		"colors": colors, "intensity": 1.08, "height": 1.10,
	})
	_set_latest_age(0.30)
	await _save("trail_line")
	_stage.call("_clear_feel_fx")


func _capture_impact() -> void:
	await _pose(0.30)
	var colors := [Color("#ffb066"), Color("#fff3d2"), Color("#b8451c")]
	_stage.call("_spawn_impact_flash", Vector3(1.35, 1.15, 0.0), colors, 1.15, 0.22, 1.3, 0.6)
	var impacts: Array = _stage.get("_impacts")
	if not impacts.is_empty():
		var entry: Dictionary = impacts[impacts.size() - 1]
		var node: MeshInstance3D = entry["node"]
		node.scale = Vector3.ONE * float(entry["size"]) * 1.05
		(entry["mat"] as ShaderMaterial).set_shader_parameter("age", 0.22)
	await _save("impact_crit")
	_stage.call("_clear_feel_fx")


func _capture_afterimage() -> void:
	await _pose(0.55)
	var made: Dictionary = _actor.create_afterimage(Color("#ffe1a8"))
	if made.is_empty():
		_fail("afterimage missing")
		return
	var ghost: Node3D = made["node"]
	_world.add_child(ghost)
	ghost.global_transform = _actor.model.global_transform
	ghost.position += Vector3(-0.8, 0.0, 0.15)
	(made["material"] as ShaderMaterial).set_shader_parameter("alpha", 0.58)
	await _save("afterimage")
	ghost.queue_free()


func _set_latest_age(age: float) -> void:
	var trails: Array = _stage.get("_trails")
	if trails.is_empty():
		return
	var entry: Dictionary = trails[trails.size() - 1]
	(entry["mat"] as ShaderMaterial).set_shader_parameter("age", age)
	entry["age"] = age


func _save(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null:
		_fail("no viewport image for " + name)
		return
	image.save_png(_out_dir.path_join(name + ".png"))
	print("saved ", name)


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
