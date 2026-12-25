class_name OnlineWorld
extends Node3D

const BUNDLE := "res://generated/maps.json"
const ASSETS := "res://generated/assets.json"
const STAGE := preload("res://combat/combat_stage.gd")
const ACCOUNT := preload("res://networking/account_client.gd")
const PLAYER_HEIGHT := 1.4

@export var endpoint_override: String = ""
var account_join: Dictionary = {}

@onready var connection: WorldConnection = %WorldConnection
@onready var ground: MeshInstance3D = %Ground
@onready var camera: Camera3D = %Camera
@onready var status: Label = %Status
@onready var touch_move: TouchMove = %TouchMove
@onready var change_server: Button = %ChangeServer

var _avatars: Dictionary[String, Node3D] = {}
var _bundle: Dictionary = {}
var _stage: Node3D
var _stage_map_id := ""
var _assets_catalog: Dictionary = {}
var _account_mode := false
var _account_client: AccountClient
var _ticket_busy := false
var _ticket_character_id := ""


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
		_bundle = bundle
		version = str(bundle.get("content_version", ""))
	var assets: Variant = JSON.parse_string(FileAccess.get_file_as_string(ASSETS))
	if assets is Dictionary:
		_assets_catalog = assets
	if not account_join.is_empty():
		_account_mode = true
		_account_client = ACCOUNT.new()
		_account_client.name = "AccountClient"
		add_child(_account_client)
		var base_url := str(account_join.get("base_url", ""))
		_account_client.configure(base_url)
		_account_client.session_token = str(account_join.get("session_token", ""))
		var character: Variant = account_join.get("character", {})
		if character is Dictionary:
			_ticket_character_id = str(character.get("id", ""))
			change_server.visible = true
		connection.ticket_required.connect(_on_ticket_required)
		connection.start_with_ticket(_account_client.ws_base_url(), version)
	else:
		connection.start(url, version)


func _process(delta: float) -> void:
	if _stage != null:
		return
	var keyboard := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	connection.move_intent = touch_move.direction if touch_move.direction != Vector2.ZERO else keyboard
	var blend := 1.0 - exp(-18.0 * delta)
	for id: String in _avatars:
		var avatar: Node3D = _avatars[id]
		var point: Vector2 = connection.positions.get(id, Vector2(avatar.position.x, avatar.position.z))
		avatar.position = avatar.position.lerp(Vector3(point.x, 0.0, point.y), blend)


func avatar_position(id: String) -> Vector3:
	if _stage != null:
		return _stage.actor_position(id)
	if _avatars.has(id):
		return _avatars[id].position
	return Vector3.INF


func combat_stage() -> Node3D:
	return _stage


func _update_status() -> void:
	if connection.state == WorldConnection.State.ONLINE:
		if connection.map_id != _stage_map_id:
			if _activate_formal_stage():
				return
		elif _stage != null:
			return
	if _stage != null:
		return
	if connection.state == WorldConnection.State.ONLINE and _activate_formal_stage():
		return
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


func _activate_formal_stage() -> bool:
	var map_id := connection.map_id
	if map_id.is_empty() or map_id == _stage_map_id:
		return _stage != null
	var maps: Dictionary = _bundle.get("maps", {})
	var combat_profiles: Dictionary = _bundle.get("combat", {})
	var growth_profiles: Dictionary = _bundle.get("growth", {})
	var npc_profiles: Dictionary = _bundle.get("npcs", {}) if _bundle.get("npcs") is Dictionary else {}
	var quest_profiles: Dictionary = _bundle.get("quests", {}) if _bundle.get("quests") is Dictionary else {}
	if not maps.has(map_id) or not combat_profiles.has(map_id):
		return false
	var record: Dictionary = maps[map_id]
	if String(record.get("scene", "")).is_empty():
		return false
	if _stage != null:
		if _stage.has_method("detach"):
			_stage.detach()
		remove_child(_stage)
		_stage.queue_free()
		_stage = null
	_clear_players()
	_hide_legacy_world()
	_stage = STAGE.new()
	_stage.name = "CombatStage"
	_stage_map_id = map_id
	add_child(_stage)
	var portal_profiles: Dictionary = _bundle.get("portals", {}) if _bundle.get("portals") is Dictionary else {}
	var npc_defs: Array = npc_profiles.get(map_id, []) if npc_profiles.get(map_id, []) is Array else []
	var portal_defs: Array = portal_profiles.get(map_id, []) if portal_profiles.get(map_id, []) is Array else []
	var quest_defs: Array = []
	for definition_map in quest_profiles:
		if quest_profiles.get(definition_map) is Array:
			quest_defs.append_array(quest_profiles[definition_map])
	var character_profiles: Dictionary = _bundle.get("character", {}) if _bundle.get("character") is Dictionary else {}
	var all_quest_defs: Array = []
	var quest_groups: Variant = _bundle.get("quests", {})
	if quest_groups is Dictionary:
		for quest_group: Variant in (quest_groups as Dictionary).values():
			if quest_group is Array:
				all_quest_defs.append_array(quest_group)
	_stage.setup(self, connection, map_id, record, combat_profiles[map_id], _assets_catalog,
		growth_profiles.get(map_id, {}), npc_defs, quest_defs, portal_defs, character_profiles, all_quest_defs, _bundle)
	_stage.hud.change_server_available = OS.has_feature("mobile") or _account_mode
	_stage.hud.change_server_label = "返回角色" if _account_mode else "更换线路"
	_stage.change_server_requested.connect(_return_to_server)
	return true


func _hide_legacy_world() -> void:
	ground.visible = false
	camera.current = false
	var legacy_hud := get_node_or_null("HUD") as CanvasLayer
	if legacy_hud != null:
		legacy_hud.visible = false
	var environment := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if environment != null:
		environment.environment = null
	var light := get_node_or_null("Light") as Light3D
	if light != null:
		light.visible = false


func _on_ticket_required() -> void:
	if _account_client == null or _ticket_character_id.is_empty():
		connection.reject_with("missing_character")
		return
	if _ticket_busy:
		return
	_ticket_busy = true
	var result := await _account_client.enter_character(_ticket_character_id)
	_ticket_busy = false
	if bool(result.get("ok", false)):
		var data: Dictionary = result.get("data", {})
		connection.provide_ticket(str(data.get("ticket", "")), str(data.get("ws_path", "")),
			int(data.get("expires_in_s", 30)))
		return
	var code := str(result.get("code", "network_error"))
	if code in ["network_error", "realm_full", "storage_unavailable", "storage_conflict", "realm_unavailable"]:
		connection.ticket_failed()
	else:
		connection.reject_with(code)


func _return_to_server() -> void:
	if _account_mode:
		RealmEntry.pending_return = {
			"base_url": _account_client.api_base if _account_client != null else "",
			"session_token": _account_client.session_token if _account_client != null else "",
			"username": str(account_join.get("username", "")),
		}
		get_tree().change_scene_to_file("res://bootstrap/realm_entry.tscn")
		return
	get_tree().change_scene_to_file("res://bootstrap/mobile_entry.tscn")


func _sync_players() -> void:
	if _stage != null:
		return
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
	var display_name: String = str(connection.player_names.get(id, ""))
	if display_name.is_empty():
		display_name = ("You · %s" % id) if own_player else ("Player %s" % id)
	badge.text = display_name
	badge.position.y = PLAYER_HEIGHT + 0.22
	badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	badge.font_size = 42
	avatar.add_child(badge)
	add_child(avatar)
	return avatar
