class_name WorldConnection
extends Node

signal state_changed
signal snapshot_received

enum State {STOPPED, CONNECTING, JOINING, ONLINE, RETRYING, REJECTED}

const PROTOCOL := 1
const INPUT_INTERVAL_MS := 100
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
var move_intent: Vector2 = Vector2.ZERO

var _socket: WebSocketPeer
var _url: String
var _content_version: String
var _resume_token: String
var _creation_token: String
var _input_seq: int = 0
var _next_input_at: int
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
	if ready == WebSocketPeer.STATE_OPEN and state == State.ONLINE and now >= _next_input_at:
		_next_input_at = now + INPUT_INTERVAL_MS
		_input_seq += 1
		_send({"type": "move", "input_seq": _input_seq, "dx": move_intent.x, "dz": move_intent.y}, now)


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
		_input_seq = 0
		_next_input_at = now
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
		updated[id] = Vector2(float(entry["x"]), float(entry["z"]))
	if not updated.has(self_id):
		return false
	positions = updated
	server_tick = incoming_tick
	ack_input_seq = int(packet.get("ack_input_seq", 0))
	checkpoint = packet.get("checkpoint", {})
	_deadline = now + SNAPSHOT_LIMIT_MS
	return true


func _retry(now: int) -> void:
	_socket = null
	positions.clear()
	_retry_at = now + RECONNECT_INTERVAL_MS
	_set_state(State.RETRYING)


func _reject(code: String) -> void:
	_socket = null
	positions.clear()
	rejection_code = code
	_set_state(State.REJECTED)


func _set_state(next: State) -> void:
	if state != next:
		state = next
		state_changed.emit()
