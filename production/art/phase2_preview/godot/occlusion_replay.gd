extends Node

signal player_moved(offset: Vector3)

const ORIGIN := Vector3(-1.15, 0, .62)
const GATE_PATH := [
	ORIGIN, Vector3(-3.55, .0, .1), Vector3(-5.85, .17, -.22),
	Vector3(-5.85, .16, -2.25), Vector3(-7.35, .02, -3.65), Vector3(-9.45, .08, -4.4),
]
const VERGE_PATH := [
	ORIGIN, Vector3(-2.6, 0, .82), Vector3(-4.15, 0, .92),
	Vector3(-5.45, 0, 1.45), Vector3(-6.5, .04, 2.6), Vector3(-7.1, .1, 3.4),
]
const SECONDS_PER_SEGMENT := 1.0
const OCCLUDERS := ["Set_stone", "Set_stone_light", "Set_rock", "Set_rock_light",
	"Set_pine", "Set_pine_tip", "Set_wood"]

var player: Node3D
var stage: Node3D
var camera: Camera3D
var use_verge := false
var _path: Array
var _sample_count := 0
var _both_hidden := 0
var _samples := 0
var _hidden_run := 0
var _longest_run := 0
var _off_screen := 0
var _hits: Dictionary[String, int] = {}
var _live_names: Dictionary[int, String] = {}


func _ready() -> void:
	_path = VERGE_PATH if use_verge else GATE_PATH
	_sample_count = roundi(SECONDS_PER_SEGMENT * (_path.size()-1) * Engine.physics_ticks_per_second)
	for name_in_stage in OCCLUDERS:
		var mesh := stage.find_child(name_in_stage, true, false) as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			push_error("Missing occlusion geometry: " + name_in_stage)
			set_physics_process(false)
			get_tree().quit(2)
			return
		add_occluder(mesh)


func add_occluder(mesh: MeshInstance3D) -> void:
	var body := StaticBody3D.new()
	body.name = "OcclusionProbe"
	var shape := CollisionShape3D.new()
	shape.shape = mesh.mesh.create_trimesh_shape()
	body.add_child(shape)
	mesh.add_child(body)
	_live_names[body.get_instance_id()] = mesh.name


func _physics_process(_delta: float) -> void:
	var cursor := float(_samples) * (_path.size()-1) / (_sample_count-1)
	var segment := mini(floori(cursor), _path.size() - 2)
	var position: Vector3 = _path[segment].lerp(_path[segment+1], cursor-segment)
	player.position = position - ORIGIN
	player_moved.emit(player.position)
	sample(position)
	if _samples >= _sample_count:
		print("OCCLUSION_SAMPLE ", JSON.stringify({
			"route": "verge" if use_verge else "gate",
			"physics_hz": Engine.physics_ticks_per_second,
			"samples": _samples, "both_hidden": _both_hidden, "off_screen": _off_screen,
			"longest_hidden_ms": roundi(1000.0 * _longest_run / Engine.physics_ticks_per_second),
			"blocker_hits": _hits,
		}))
		get_tree().quit()


func sample(position: Vector3) -> void:
	_samples += 1
	var head := position + Vector3.UP * 1.55
	var chest := position + Vector3.UP * 1.1
	if not camera.get_viewport().get_visible_rect().has_point(camera.unproject_position(head)):
		_off_screen += 1
	var head_hit := blocker_at(head)
	var chest_hit := blocker_at(chest)
	if not head_hit.is_empty() and not chest_hit.is_empty():
		_both_hidden += 1
		_hidden_run += 1
		_longest_run = maxi(_longest_run, _hidden_run)
	else:
		_hidden_run = 0
	for name_hit in [head_hit, chest_hit]:
		if not name_hit.is_empty():
			_hits[name_hit] = _hits.get(name_hit, 0) + 1


func blocker_at(point: Vector3) -> String:
	var screen_point := camera.unproject_position(point)
	var ray := PhysicsRayQueryParameters3D.create(camera.project_ray_origin(screen_point), point)
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(ray)
	return _live_names.get(hit.get("collider_id", 0), "")
