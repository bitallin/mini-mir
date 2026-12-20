class_name WorldConnection
extends Node

signal state_changed
signal snapshot_received

enum State {STOPPED, CONNECTING, JOINING, ONLINE, RETRYING, REJECTED}

const PROTOCOL := 1
const INPUT_INTERVAL_MS := 100
const ACTION_INTERVAL_MS := 100
const MONSTER_STATES := ["idle", "chase", "windup", "recover", "return", "dead"]
const EVENT_KINDS := ["swing", "hit", "miss", "denied", "telegraph", "hurt", "dodge", "death", "respawn"]
const HANDSHAKE_LIMIT_MS := 3500
const SNAPSHOT_LIMIT_MS := 4000
const RECONNECT_INTERVAL_MS := 350

var state: State = State.STOPPED
var rejection_code: String = ""
var self_id: String = ""
var instance_id: String = ""
var generation: int = 0
var bounds: Vector2 = Vector2.ZERO
var server_tick: int = -1
var ack_input_seq: int = 0
var checkpoint: Dictionary = {}
var positions: Dictionary[String, Vector2] = {}
var combat_players: Dictionary[String, Dictionary] = {}
var monsters: Dictionary[String, Dictionary] = {}
var events: Array[Dictionary] = []
var has_combat := false
var map_id := ""
var ack_action_seq: int = 0
var move_intent: Vector2 = Vector2.ZERO
var attack_held := false

var _socket: WebSocketPeer
var _url: String
var _content_version: String
var _resume_token: String
var _creation_token: String
var _input_seq: int = 0
var _next_input_at: int
var _action_seq: int = 0
var _next_action_at: int
var _attack_sent_held := false
var _attack_tap := false
var _pending_target := ""
var _target_pending := false
var _deadline: int
var _retry_at: int


func start(url: String, content_version: String) -> void:
	if content_version.is_empty():
		_reject("missing_content")
		return
	_url = url
	_content_version = content_version
	_creation_token = Crypto.new().generate_random_bytes(32).hex_encode()
	if _creation_token.length() != 64:
		_reject("identity_generation_failed")
		return
	_connect(Time.get_ticks_msec())


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if state == State.RETRYING and now >= _retry_at:
		_connect(now)
	if _socket == null:
		return

	_socket.poll()
	var ready := _socket.get_ready_state()
	if ready == WebSocketPeer.STATE_OPEN and state == State.CONNECTING:
		var request := {
			"type": "hello",
			"protocol": PROTOCOL,
			"content_version": _content_version,
		}
		if not _resume_token.is_empty():
			request["resume_token"] = _resume_token
		else:
			request["creation_token"] = _creation_token
		if not _send(request, now):
			return
		_set_state(State.JOINING)

	while _socket != null and _socket.get_available_packet_count() > 0:
		var data := _socket.get_packet()
		var message: Variant = JSON.parse_string(data.get_string_from_utf8())
		if not _socket.was_string_packet() or not message is Dictionary:
			_reject("invalid_server_message")
			return
		_handle_message(message, now)

	if _socket == null:
		return
	if ready == WebSocketPeer.STATE_CLOSED and state == State.JOINING and _socket.get_close_code() == 1008:
		_reject(_socket.get_close_reason())
		return
	if ready == WebSocketPeer.STATE_CLOSED or now >= _deadline:
		_retry(now)
		return
	if ready == WebSocketPeer.STATE_OPEN and state == State.ONLINE:
		if now >= _next_input_at:
			_next_input_at = now + INPUT_INTERVAL_MS
			_input_seq += 1
			if not _send({"type": "move", "input_seq": _input_seq, "dx": move_intent.x, "dz": move_intent.y}, now):
				return
		_pump_action(now)


func _connect(now: int) -> void:
	_socket = WebSocketPeer.new()
	if _socket.connect_to_url(_url) != OK:
		_retry(now)
		return
	_deadline = now + HANDSHAKE_LIMIT_MS
	_set_state(State.CONNECTING)


func _send(message: Dictionary, now: int) -> bool:
	if _socket.send_text(JSON.stringify(message)) == OK:
		return true
	_retry(now)
	return false


func _handle_message(message: Dictionary, now: int) -> void:
	var kind: String = message.get("type", "")
	if state == State.JOINING and kind == "rejected":
		var code := str(message.get("code", "join_rejected"))
		if code in ["session_active", "world_busy", "world_timeout", "world_full", "storage_unavailable"]:
			_retry(now)
		else:
			_reject(code)
		return
	if state == State.JOINING and kind == "welcome":
		var baseline: Dictionary = message.get("baseline", {})
		var extent: Array = message.get("bounds_m", [])
		if message.get("protocol") != PROTOCOL or extent.size() != 2:
			_reject("invalid_welcome")
			return
		self_id = str(message.get("self_id", ""))
		generation = int(message.get("generation", 0))
		instance_id = str(baseline.get("instance_id", ""))
		var token := str(message.get("resume_token", ""))
		if self_id.is_empty() or instance_id.is_empty() or token.is_empty() or generation < 1:
			_reject("invalid_welcome")
			return
		bounds = Vector2(float(extent[0]), float(extent[1]))
		_resume_token = token
		map_id = str(message.get("map_id", ""))
		_input_seq = 0
		_action_seq = 0
		_attack_sent_held = false
		_attack_tap = false
		_pending_target = ""
		_target_pending = false
		_next_input_at = now
		_next_action_at = now
		server_tick = -1
		if not _accept_snapshot(baseline, now):
			_reject("invalid_baseline")
			return
		_set_state(State.ONLINE)
		snapshot_received.emit()
		return
	if state == State.ONLINE and kind == "snapshot":
		if _accept_snapshot(message, now):
			snapshot_received.emit()
		return
	_reject("unexpected_server_message")


func request_attack() -> void:
	if state == State.ONLINE:
		_attack_tap = true


func request_target(target_id: String) -> void:
	if state == State.ONLINE and target_id.length() <= 64:
		_pending_target = target_id
		_target_pending = true


func _send_action(held: bool, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "attack", "held": held}, now)


func _send_target(target_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "target", "target": target_id}, now)


func _pump_action(now: int) -> void:
	if _target_pending:
		var target_id := _pending_target
		if not _send_target(target_id, now):
			return
		_target_pending = false
		_pending_target = ""
	if _attack_tap and not _attack_sent_held:
		_attack_tap = false
		if not _send_action(true, now):
			return
		_attack_sent_held = true
		_next_action_at = now + ACTION_INTERVAL_MS
		return
	_attack_tap = false
	if attack_held:
		if not _attack_sent_held or now >= _next_action_at:
			if not _send_action(true, now):
				return
			_attack_sent_held = true
			_next_action_at = now + ACTION_INTERVAL_MS
	elif _attack_sent_held:
		if not _send_action(false, now):
			return
		_attack_sent_held = false
		_next_action_at = now


func _accept_snapshot(packet: Dictionary, now: int) -> bool:
	var incoming_tick := int(packet.get("server_tick", -1))
	if packet.get("instance_id") != instance_id or incoming_tick <= server_tick:
		return false
	var players: Array = packet.get("players", [])
	var updated: Dictionary[String, Vector2] = {}
	for entry: Dictionary in players:
		var id: String = entry.get("id", "")
		if id.is_empty() or updated.has(id):
			return false
		var x := float(entry.get("x", NAN))
		var z := float(entry.get("z", NAN))
		if not is_finite(x) or not is_finite(z):
			return false
		updated[id] = Vector2(x, z)
	if not updated.has(self_id):
		return false
	var parsed_players: Dictionary[String, Dictionary] = {}
	var parsed_monsters: Dictionary[String, Dictionary] = {}
	var parsed_events: Array[Dictionary] = []
	if packet.has("combat"):
		if not _accept_combat(packet.get("combat"), updated, parsed_players, parsed_monsters, parsed_events):
			return false
	elif has_combat:
		return false
	positions = updated
	combat_players = parsed_players
	monsters = parsed_monsters
	events = parsed_events
	has_combat = packet.has("combat")
	server_tick = incoming_tick
	ack_input_seq = int(packet.get("ack_input_seq", 0))
	ack_action_seq = int(packet.get("ack_action_seq", 0)) if has_combat else 0
	checkpoint = packet.get("checkpoint", {})
	_deadline = now + SNAPSHOT_LIMIT_MS
	return true


func _accept_combat(raw: Variant, positions: Dictionary, parsed_players: Dictionary[String, Dictionary],
		parsed_monsters: Dictionary[String, Dictionary], parsed_events: Array[Dictionary]) -> bool:
	if not raw is Dictionary:
		return false
	var combat: Dictionary = raw
	var raw_players: Variant = combat.get("players")
	if not raw_players is Array or (raw_players as Array).size() != positions.size():
		return false
	for entry: Variant in raw_players:
		if not entry is Dictionary:
			return false
		var record: Dictionary = entry
		var id := str(record.get("id", ""))
		if id.is_empty() or not positions.has(id) or parsed_players.has(id):
			return false
		var maximum := int(record.get("max_hp", 0))
		var hp := int(record.get("hp", -1))
		var target_value: Variant = record.get("target", "")
		if maximum <= 0 or hp < 0 or hp > maximum:
			return false
		if not target_value is String or String(target_value).length() > 64:
			return false
		parsed_players[id] = {
			"id": id, "hp": hp, "max_hp": maximum,
			"alive": bool(record.get("alive", hp > 0)),
			"target": String(target_value),
			"swing": maxi(0, int(record.get("swing", 0))),
			"respawn": maxi(0, int(record.get("respawn", 0))),
			"aim_x": float(record.get("aim_x", 0.0)), "aim_z": float(record.get("aim_z", 0.0)),
		}
	if parsed_players.size() != positions.size():
		return false
	var raw_monsters: Variant = combat.get("monsters", [])
	if not raw_monsters is Array:
		return false
	for entry: Variant in raw_monsters:
		if not entry is Dictionary:
			return false
		var record: Dictionary = entry
		var id := str(record.get("id", ""))
		var template := str(record.get("template", ""))
		var state := str(record.get("state", ""))
		var x := float(record.get("x", NAN))
		var z := float(record.get("z", NAN))
		var maximum := int(record.get("max_hp", 0))
		var hp := int(record.get("hp", -1))
		if id.is_empty() or parsed_monsters.has(id) or template.is_empty() or not MONSTER_STATES.has(state):
			return false
		if not is_finite(x) or not is_finite(z) or maximum <= 0 or hp < 0 or hp > maximum:
			return false
		parsed_monsters[id] = {
			"id": id, "template": template, "x": x, "z": z, "hp": hp, "max_hp": maximum,
			"state": state, "warning": maxi(0, int(record.get("warning", 0))),
			"aim_x": float(record.get("aim_x", 0.0)), "aim_z": float(record.get("aim_z", 0.0)),
			"target": str(record.get("target", "")), "respawn": maxi(0, int(record.get("respawn", 0))),
		}
	var raw_events: Variant = combat.get("events", [])
	if not raw_events is Array:
		return false
	for entry: Variant in raw_events:
		if not entry is Dictionary:
			return false
		var record: Dictionary = entry
		var seq := int(record.get("seq", 0))
		var kind := str(record.get("kind", ""))
		var x := float(record.get("x", NAN))
		var z := float(record.get("z", NAN))
		if seq <= 0 or not EVENT_KINDS.has(kind) or not is_finite(x) or not is_finite(z):
			return false
		parsed_events.append({
			"seq": seq, "tick": int(record.get("tick", 0)), "kind": kind,
			"source": str(record.get("source", "")), "target": str(record.get("target", "")),
			"amount": int(record.get("amount", 0)), "x": x, "z": z,
			"aim_x": float(record.get("aim_x", 0.0)), "aim_z": float(record.get("aim_z", 0.0)),
		})
	return true

func _retry(now: int) -> void:
	_socket = null
	_clear_state()
	_retry_at = now + RECONNECT_INTERVAL_MS
	_set_state(State.RETRYING)


func _reject(code: String) -> void:
	_socket = null
	_clear_state()
	rejection_code = code
	_set_state(State.REJECTED)


func _clear_state() -> void:
	positions.clear()
	combat_players.clear()
	monsters.clear()
	events.clear()
	has_combat = false
	ack_action_seq = 0
	_attack_sent_held = false
	_attack_tap = false
	_pending_target = ""
	_target_pending = false


func _set_state(next: State) -> void:
	if state != next:
		state = next
		state_changed.emit()
