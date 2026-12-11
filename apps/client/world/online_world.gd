class_name OnlineWorld
extends Node3D

const BUNDLE := "res://generated/maps.json"
const PLAYER_HEIGHT := 1.4

@export var endpoint_override: String = ""

@onready var connection: WorldConnection = %WorldConnection
@onready var ground: MeshInstance3D = %Ground
@onready var camera: Camera3D = %Camera
@onready var status: Label = %Status
@onready var touch_move: TouchMove = %TouchMove
@onready var change_server: Button = %ChangeServer

var _avatars: Dictionary[String, Node3D] = {}


func _ready() -> void:
	touch_move.safe_area_changed.connect(_layout_status)
	change_server.visible = OS.has_feature("mobile")
	change_server.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://bootstrap/mobile_entry.tscn"))
	_layout_status(touch_move.safe_area)
	connection.state_changed.connect(_update_status)
	connection.snapshot_received.connect(_sync_players)
	var options := OS.get_cmdline_user_args()
	var url := endpoint_override if not endpoint_override.is_empty() else "ws://127.0.0.1:8080/world"
	var option := options.find("--world-url")
	if option >= 0 and option + 1 < options.size():
		url = options[option + 1]
	var bundle: Variant = JSON.parse_string(FileAccess.get_file_as_string(BUNDLE))
	var version := ""
	if bundle is Dictionary:
		version = str(bundle.get("content_version", ""))
	connection.start(url, version)


func _process(delta: float) -> void:
	var keyboard := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	connection.move_intent = touch_move.direction if touch_move.direction != Vector2.ZERO else keyboard
	var blend := 1.0 - exp(-18.0 * delta)
	for id: String in _avatars:
		var avatar: Node3D = _avatars[id]
		var point: Vector2 = connection.positions.get(id, Vector2(avatar.position.x, avatar.position.z))
		avatar.position = avatar.position.lerp(Vector3(point.x, 0.0, point.y), blend)


func avatar_position(id: String) -> Vector3:
	if _avatars.has(id):
		return _avatars[id].position
	return Vector3.INF


func _update_status() -> void:
	match connection.state:
		WorldConnection.State.ONLINE:
			var bounds := connection.bounds
			ground.scale = Vector3(bounds.x, 1.0, bounds.y)
			camera.size = maxf(bounds.x * 0.75, bounds.y * 0.85) + 2.0
		WorldConnection.State.REJECTED:
			_clear_players()
			status.text = "Join rejected · %s" % connection.rejection_code
		_:
			_clear_players()
			status.text = "Reconnecting…" if connection.generation > 0 else "Connecting…"


func _sync_players() -> void:
	for id: String in _avatars.keys():
		if not connection.positions.has(id):
			_avatars[id].queue_free()
			_avatars.erase(id)
	for id: String in connection.positions:
		if not _avatars.has(id):
			var point: Vector2 = connection.positions[id]
			_avatars[id] = _spawn_avatar(id, point)
	var hint := "Drag the circle to move" if OS.has_feature("mobile") else "WASD / Arrows to move"
	status.text = "Player %s · %d online\n%s" % [connection.self_id, _avatars.size(), hint]


func _layout_status(area: Rect2) -> void:
	status.position = area.position + Vector2(18, 15)
	change_server.position = Vector2(area.end.x - change_server.size.x - 18, area.position.y + 12)


func _clear_players() -> void:
	for avatar: Node3D in _avatars.values():
		avatar.queue_free()
	_avatars.clear()


func _spawn_avatar(id: String, point: Vector2) -> Node3D:
	var own_player := id == connection.self_id
	var avatar := Node3D.new()
	avatar.position = Vector3(point.x, 0.0, point.y)
	var mesh := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.30
	capsule.height = PLAYER_HEIGHT
	capsule.radial_segments = 12
	capsule.rings = 4
	mesh.mesh = capsule
	mesh.position.y = PLAYER_HEIGHT * 0.5
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#5ac7b1") if own_player else Color("#e3a15a")
	mesh.material_override = material
	avatar.add_child(mesh)

	var badge := Label3D.new()
	badge.text = "You · %s" % id if own_player else "Player %s" % id
	badge.position.y = PLAYER_HEIGHT + 0.22
	badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	badge.font_size = 42
	avatar.add_child(badge)
	add_child(avatar)
	return avatar
