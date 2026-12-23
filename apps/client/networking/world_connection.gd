class_name WorldConnection
extends Node

signal state_changed
signal snapshot_received
signal bulletin_received
signal ticket_required

enum State {STOPPED, CONNECTING, JOINING, ONLINE, RETRYING, REJECTED, WAITING_TICKET}

const PROTOCOL := 2
const INPUT_INTERVAL_MS := 100
const ACTION_INTERVAL_MS := 100
const MONSTER_STATES := ["idle", "chase", "windup", "recover", "return", "dead"]
const BRIEF_GROWTH_KEYS := ["level", "item", "gear"]
const EVENT_KINDS := ["swing", "hit", "miss", "denied", "telegraph", "hurt", "dodge", "death", "respawn",
	"xp", "loot", "pickup", "equip", "unequip", "discard", "levelup", "skill_swing", "talk", "auto", "enrage", "duel",
	"use", "lock", "seen", "split", "sort", "salvage", "expand", "enhance"]
const EQUIPMENT_SLOTS := ["weapon", "helmet", "armor", "necklace", "bracelet_1", "bracelet_2",
	"ring_1", "ring_2", "belt", "boots", "medal"]
const AFFIX_STATS := ["attack", "defense", "max_hp"]
const QUEST_STATES := ["available", "active", "completed"]
const HANDSHAKE_LIMIT_MS := 3500
const SNAPSHOT_LIMIT_MS := 4000
const RECONNECT_INTERVAL_MS := 350
const PICKUP_TIMEOUT_MS := 8000

var state: State = State.STOPPED
var rejection_code: String = ""
var self_id: String = ""
var character_name: String = ""
var realm_id: String = ""
var instance_id: String = ""
var instance_slot: int = 0
var generation: int = 0
var bounds: Vector2 = Vector2.ZERO
var server_tick: int = -1
var ack_input_seq: int = 0
var checkpoint: Dictionary = {}
var positions: Dictionary[String, Vector2] = {}
var player_names: Dictionary[String, String] = {}
var combat_players: Dictionary[String, Dictionary] = {}
var monsters: Dictionary[String, Dictionary] = {}
var drops: Dictionary[String, Dictionary] = {}
var events: Array[Dictionary] = []
var has_combat := false
var has_growth := false
var map_id := ""
var ack_action_seq: int = 0
var move_intent: Vector2 = Vector2.ZERO
var attack_held := false
var pickup_pending: bool = false
var ticket_mode: bool = false
var transfer_pending: bool = false
var transfer_map_id: String = ""
var auto_active: bool = false
var self_skill: String = ""
var self_skill_cd: int = 0
var quest: Dictionary = {}
var bulletin: Dictionary = {"announcements": [], "events": []}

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
var _pending_equip := ""
var _pending_equip_slot := ""
var _pending_unequip := ""
var _pending_unequip_slot := ""
var _pending_discard := ""
var _pending_discard_count := 0
var _pending_lock := ""
var _pending_lock_value := false
var _pending_seen := ""
var _pending_sort := false
var _pending_inventory: Array[Dictionary] = []
var _inflight_ops: Dictionary = {}
var _pickup_request_id := ""
var _pickup_drop_id := ""
var _pickup_sent := false
var _pickup_deadline := 0
var _deadline: int
var _retry_at: int
var _ticket: String = ""
var _ticket_url: String = ""
var _ticket_deadline: int = 0
var _ticket_waiting: bool = false
var _pending_skill := ""
var _pending_interact := ""
var _pending_auto_set := false
var _pending_auto_enabled := false
var _pending_portal := ""
var _pending_duel := ""
var _duel_pending := false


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


func start_with_ticket(base_url: String, content_version: String) -> void:
	if content_version.is_empty():
		_reject("missing_content")
		return
	if base_url.is_empty():
		_reject("invalid_server_url")
		return
	_url = base_url
	_content_version = content_version
	ticket_mode = true
	_ticket = ""
	_ticket_url = ""
	_ticket_deadline = 0
	_set_state(State.CONNECTING)
	_request_ticket()


func provide_ticket(ticket: String, ws_path: String, expires_in_s: int) -> void:
	if not ticket_mode:
		return
	if ticket.is_empty() or ws_path.is_empty():
		ticket_failed()
		return
	_ticket = ticket
	_ticket_url = _url.trim_suffix("/") + (ws_path if ws_path.begins_with("/") else "/" + ws_path)
	_ticket_deadline = Time.get_ticks_msec() + maxi(1, expires_in_s) * 1000 - 1500
	_ticket_waiting = false
	_connect(Time.get_ticks_msec())


func ticket_failed() -> void:
	if not ticket_mode:
		return
	_ticket_waiting = false
	_socket = null
	_clear_state()
	_retry_at = Time.get_ticks_msec() + RECONNECT_INTERVAL_MS
	_set_state(State.RETRYING)


func reject_with(code: String) -> void:
	_reject(code)


func _request_ticket() -> void:
	if not ticket_mode or _ticket_waiting:
		return
	_ticket = ""
	_ticket_url = ""
	_ticket_waiting = true
	_socket = null
	_clear_state()
	_set_state(State.WAITING_TICKET)
	ticket_required.emit()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if state == State.WAITING_TICKET:
		return
	if state == State.RETRYING and now >= _retry_at:
		if ticket_mode and (_ticket.is_empty() or now >= _ticket_deadline):
			_request_ticket()
		else:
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
		if ticket_mode:
			request["ticket"] = _ticket
		elif not _resume_token.is_empty():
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
	if ready == WebSocketPeer.STATE_CLOSED and state == State.ONLINE and _socket.get_close_code() == 1000 \
			and _socket.get_close_reason() == "transfer":
		# The server commits a transfer checkpoint before closing. Even if the
		# final notice frame is lost with the close, the close reason still
		# tells us to obtain a fresh ticket for the character's persisted map.
		transfer_pending = true
		_pending_portal = ""
		_pending_duel = ""
		_duel_pending = false
		if ticket_mode:
			_ticket = ""
			_ticket_url = ""
			_ticket_waiting = false
			_request_ticket()
		else:
			_retry(now)
		return
	if ready == WebSocketPeer.STATE_CLOSED and state == State.JOINING and _socket.get_close_code() == 1008:
		var close_reason := _socket.get_close_reason()
		if close_reason == "ticket_invalid" and ticket_mode:
			_ticket = ""
			_ticket_url = ""
			_ticket_waiting = false
			_retry(now)
			return
		_reject(close_reason)
		return
	if ready == WebSocketPeer.STATE_CLOSED or now >= _deadline:
		_retry(now)
		return
	if ready == WebSocketPeer.STATE_OPEN and state == State.ONLINE:
		if pickup_pending and _pickup_sent and now >= _pickup_deadline:
			_clear_pickup()
		if now >= _next_input_at:
			_next_input_at = now + INPUT_INTERVAL_MS
			_input_seq += 1
			if not _send({"type": "move", "input_seq": _input_seq, "dx": move_intent.x, "dz": move_intent.y}, now):
				return
		_pump_action(now)


func _connect(now: int) -> void:
	_socket = WebSocketPeer.new()
	var target := _ticket_url if ticket_mode else _url
	if target.is_empty() or _socket.connect_to_url(target) != OK:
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
		if code == "ticket_invalid" and ticket_mode:
			_ticket = ""
			_ticket_url = ""
			_ticket_waiting = false
			_retry(now)
		elif code in ["session_active", "world_busy", "world_timeout", "world_full", "storage_unavailable"]:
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
		if self_id.is_empty() or instance_id.is_empty() or generation < 1:
			_reject("invalid_welcome")
			return
		if not ticket_mode and token.is_empty():
			_reject("invalid_welcome")
			return
		character_name = str(message.get("character_name", ""))
		realm_id = str(message.get("realm_id", ""))
		instance_slot = int(message.get("instance_slot", 0))
		bounds = Vector2(float(extent[0]), float(extent[1]))
		transfer_pending = false
		transfer_map_id = ""
		if not ticket_mode:
			_resume_token = token
		map_id = str(message.get("map_id", ""))
		_input_seq = 0
		_action_seq = 0
		_attack_sent_held = false
		_attack_tap = false
		_pending_target = ""
		_target_pending = false
		_pickup_sent = false
		_pending_skill = ""
		_pending_interact = ""
		_pending_portal = ""
		_pending_duel = ""
		_duel_pending = false
		_pending_auto_set = false
		_pending_inventory.clear()
		for request_id: String in _inflight_ops:
			_pending_inventory.append((_inflight_ops[request_id] as Dictionary).duplicate(true))
		if pickup_pending:
			_pickup_deadline = now + PICKUP_TIMEOUT_MS
		_next_input_at = now
		_next_action_at = now
		server_tick = -1
		if not _accept_snapshot(baseline, now):
			_reject("invalid_baseline")
			return
		if message.has("bulletin"):
			var parsed_bulletin := _parse_bulletin(message.get("bulletin"))
			if parsed_bulletin.is_empty():
				_reject("invalid_bulletin")
				return
			bulletin = parsed_bulletin
		else:
			bulletin = {"announcements": [], "events": []}
		_set_state(State.ONLINE)
		snapshot_received.emit()
		bulletin_received.emit()
		return
	if state == State.ONLINE and kind == "bulletin":
		var parsed_update := _parse_bulletin(message)
		if parsed_update.is_empty():
			_reject("invalid_bulletin")
			return
		bulletin = parsed_update
		bulletin_received.emit()
		return
	if state == State.ONLINE and kind == "snapshot":
		if _accept_snapshot(message, now):
			snapshot_received.emit()
		return
	if state == State.ONLINE and kind == "transfer":
		var target_map: Variant = message.get("map_id", "")
		var portal: Variant = message.get("portal", "")
		if not target_map is String or not portal is String or String(target_map).is_empty() \
				or String(target_map).length() > 64 or String(portal).length() > 64:
			_reject("invalid_transfer")
			return
		transfer_pending = true
		transfer_map_id = String(target_map)
		_pending_portal = ""
		_pending_duel = ""
		_duel_pending = false
		if ticket_mode:
			_ticket = ""
			_ticket_url = ""
			_ticket_waiting = false
			_request_ticket()
		else:
			_retry(now)
		return
	_reject("unexpected_server_message")


func request_attack() -> void:
	if state == State.ONLINE:
		_attack_tap = true


func request_target(target_id: String) -> void:
	if state == State.ONLINE and target_id.length() <= 64:
		_pending_target = target_id
		_target_pending = true


func request_pickup(drop_id: String) -> bool:
	if state != State.ONLINE or pickup_pending or drop_id.is_empty() or drop_id.length() > 64:
		return false
	_pickup_request_id = _new_request_id()
	_pickup_drop_id = drop_id
	_pickup_sent = false
	_pickup_deadline = Time.get_ticks_msec() + PICKUP_TIMEOUT_MS
	pickup_pending = true
	return true


func request_equip(item_id: String, slot := "") -> bool:
	if state != State.ONLINE or item_id.is_empty() or item_id.length() > 64:
		return false
	if slot.length() > 64:
		return false
	_pending_equip = item_id
	_pending_equip_slot = slot
	return true


func request_unequip(item_id: String, slot := "") -> bool:
	if state != State.ONLINE or item_id.is_empty() or item_id.length() > 64:
		return false
	if slot.length() > 64:
		return false
	_pending_unequip = item_id
	_pending_unequip_slot = slot
	return true


func pending_drop_id() -> String:
	return _pickup_drop_id if pickup_pending else ""


func request_discard(item_id: String, count := 0) -> bool:
	if state != State.ONLINE or item_id.is_empty() or item_id.length() > 64:
		return false
	if count < 0 or count > 999:
		return false
	_pending_discard = item_id
	_pending_discard_count = count
	return true


func request_lock(item_id: String, locked: bool) -> bool:
	if state != State.ONLINE or item_id.is_empty() or item_id.length() > 64:
		return false
	_pending_lock = item_id
	_pending_lock_value = locked
	return true


func request_seen(item_id: String) -> bool:
	if state != State.ONLINE or item_id.is_empty() or item_id.length() > 64:
		return false
	_pending_seen = item_id
	return true


func request_sort() -> bool:
	if state != State.ONLINE:
		return false
	_pending_sort = true
	return true


func request_use(item_id: String) -> bool:
	return _queue_inventory_op({"action": "use", "item_id": item_id}, item_id, true)


func request_expand() -> bool:
	return _queue_inventory_op({"action": "expand"}, "", true)


func request_enhance(item_id: String) -> bool:
	return _queue_inventory_op({"action": "enhance", "item_id": item_id}, item_id, true)


func request_split(item_id: String, count: int) -> bool:
	if count < 1 or count > 999:
		return false
	return _queue_inventory_op({"action": "split", "item_id": item_id, "count": count}, item_id, true)


func request_salvage(item_ids: Array, include_perfect := false) -> bool:
	if item_ids.is_empty() or item_ids.size() > 200:
		return false
	var cleaned: Array[String] = []
	var seen: Dictionary = {}
	for value: Variant in item_ids:
		if not value is String:
			return false
		var id := String(value)
		if id.is_empty() or id.length() > 64 or seen.has(id):
			return false
		seen[id] = true
		cleaned.append(id)
	return _queue_inventory_op({
		"action": "salvage", "items": cleaned, "include_perfect": include_perfect,
	}, "", true)


func _inventory_signature(action: Dictionary) -> String:
	var copy := action.duplicate(true)
	copy.erase("request_id")
	return JSON.stringify(copy, "", true)


func _queue_inventory_op(action: Dictionary, item_id: String, needs_request_id: bool) -> bool:
	if state != State.ONLINE or _pending_inventory.size() >= 8 or _inflight_ops.size() >= 16:
		return false
	var signature := _inventory_signature(action)
	for pending in _pending_inventory:
		if _inventory_signature(pending) == signature:
			return false
	for request_id: String in _inflight_ops:
		if _inventory_signature(_inflight_ops[request_id] as Dictionary) == signature:
			return false
	if needs_request_id:
		var request_id := _new_request_id()
		action["request_id"] = request_id
		var pending := action.duplicate(true)
		_inflight_ops[request_id] = pending
	_pending_inventory.append(action)
	return true


func request_skill(skill_id: String) -> bool:
	if state != State.ONLINE or skill_id.is_empty() or skill_id.length() > 64:
		return false
	_pending_skill = skill_id
	return true


func request_interact(npc_id: String) -> bool:
	if state != State.ONLINE or npc_id.is_empty() or npc_id.length() > 64:
		return false
	_pending_interact = npc_id
	return true


func request_auto(enabled: bool) -> bool:
	if state != State.ONLINE:
		return false
	_pending_auto_set = true
	_pending_auto_enabled = enabled
	return true


func request_portal(portal_id: String) -> bool:
	if state != State.ONLINE or portal_id.is_empty() or portal_id.length() > 64:
		return false
	_pending_portal = portal_id
	return true


func request_duel(target_id: String) -> bool:
	if state != State.ONLINE or target_id.length() > 64:
		return false
	_pending_duel = target_id
	_duel_pending = true
	return true


func _new_request_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


func event_request_op(request_id: String) -> String:
	if not _inflight_ops.has(request_id):
		return ""
	return String((_inflight_ops[request_id] as Dictionary).get("action", ""))


func _clear_pickup() -> void:
	pickup_pending = false
	_pickup_sent = false
	_pickup_request_id = ""
	_pickup_drop_id = ""
	_pickup_deadline = 0


func _send_action(held: bool, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "attack", "held": held}, now)


func _send_target(target_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "target", "target": target_id}, now)


func _send_pickup(drop_id: String, request_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "pickup",
		"drop_id": drop_id, "request_id": request_id}, now)


func _send_item_action(action: String, item_id: String, now: int, slot := "") -> bool:
	_action_seq += 1
	var message := {"type": "action", "action_seq": _action_seq, "action": action, "item_id": item_id}
	if not slot.is_empty():
		message["slot"] = slot
	return _send(message, now)


func _send_inventory(action: Dictionary, now: int) -> bool:
	var message: Dictionary = action.duplicate(true)
	_action_seq += 1
	message["type"] = "action"
	message["action_seq"] = _action_seq
	return _send(message, now)


func _send_auto(enabled: bool, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "auto", "enabled": enabled}, now)


func _send_interact(npc_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "interact", "npc_id": npc_id}, now)


func _send_skill(skill_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "skill", "skill_id": skill_id}, now)


func _send_portal(portal_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "portal", "portal_id": portal_id}, now)


func _send_duel(target_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "duel", "target": target_id}, now)


func _pump_action(now: int) -> void:
	if _pending_auto_set:
		if not _send_auto(_pending_auto_enabled, now):
			return
		_pending_auto_set = false
	if not _pending_interact.is_empty():
		if not _send_interact(_pending_interact, now):
			return
		_pending_interact = ""
	if not _pending_skill.is_empty():
		if not _send_skill(_pending_skill, now):
			return
		_pending_skill = ""
	if not _pending_portal.is_empty():
		var portal_id := _pending_portal
		if not _send_portal(portal_id, now):
			return
		_pending_portal = ""
	if _duel_pending:
		var duel_target := _pending_duel
		if not _send_duel(duel_target, now):
			return
		_duel_pending = false
		_pending_duel = ""
	if _target_pending:
		var target_id := _pending_target
		if not _send_target(target_id, now):
			return
		_target_pending = false
		_pending_target = ""
	if pickup_pending and not _pickup_sent and not _pickup_drop_id.is_empty():
		if not _send_pickup(_pickup_drop_id, _pickup_request_id, now):
			return
		_pickup_sent = true
	if not _pending_inventory.is_empty():
		var next_action: Dictionary = _pending_inventory[0]
		if not _send_inventory(next_action, now):
			return
		_pending_inventory.remove_at(0)
	if not _pending_lock.is_empty():
		var lock_id := _pending_lock
		_action_seq += 1
		if not _send({"type": "action", "action_seq": _action_seq, "action": "lock",
				"item_id": lock_id, "locked": _pending_lock_value}, now):
			return
		_pending_lock = ""
	if not _pending_seen.is_empty():
		var seen_id := _pending_seen
		_action_seq += 1
		if not _send({"type": "action", "action_seq": _action_seq, "action": "seen", "item_id": seen_id}, now):
			return
		_pending_seen = ""
	if _pending_sort:
		_action_seq += 1
		if not _send({"type": "action", "action_seq": _action_seq, "action": "sort"}, now):
			return
		_pending_sort = false
	if not _pending_equip.is_empty():
		var equip_id := _pending_equip
		var equip_slot := _pending_equip_slot
		if not _send_item_action("equip", equip_id, now, equip_slot):
			return
		_pending_equip = ""
		_pending_equip_slot = ""
	if not _pending_unequip.is_empty():
		var unequip_id := _pending_unequip
		var unequip_slot := _pending_unequip_slot
		if not _send_item_action("unequip", unequip_id, now, unequip_slot):
			return
		_pending_unequip = ""
		_pending_unequip_slot = ""
	if not _pending_discard.is_empty():
		var discard_id := _pending_discard
		var discard_count := _pending_discard_count
		_action_seq += 1
		var discard_message := {"type": "action", "action_seq": _action_seq, "action": "discard", "item_id": discard_id}
		if discard_count > 0:
			discard_message["count"] = discard_count
		if not _send(discard_message, now):
			return
		_pending_discard = ""
		_pending_discard_count = 0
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
	var names: Dictionary[String, String] = {}
	for entry: Dictionary in players:
		var id: String = entry.get("id", "")
		if id.is_empty() or updated.has(id):
			return false
		var x := float(entry.get("x", NAN))
		var z := float(entry.get("z", NAN))
		if not is_finite(x) or not is_finite(z):
			return false
		var name_value: Variant = entry.get("name", "")
		if not name_value is String or String(name_value).length() > 64:
			return false
		if not String(name_value).is_empty():
			names[id] = String(name_value)
		updated[id] = Vector2(x, z)
	if not updated.has(self_id):
		return false
	var parsed_players: Dictionary[String, Dictionary] = {}
	if has_combat:
		for id: String in updated:
			if combat_players.has(id):
				parsed_players[id] = combat_players[id]
	var parsed_monsters: Dictionary[String, Dictionary] = {}
	var parsed_drops: Dictionary[String, Dictionary] = {}
	var parsed_events: Array[Dictionary] = []
	var parsed_growth := false
	if packet.has("combat"):
		var combat_result := _accept_combat(packet.get("combat"), updated, parsed_players, parsed_monsters,
			parsed_drops, parsed_events, has_growth)
		if combat_result < 0:
			return false
		parsed_growth = combat_result == 1
	elif has_combat:
		return false
	if packet.has("combat") and parsed_players.size() != updated.size():
		return false
	if has_growth and packet.has("combat") and not parsed_growth:
		return false
	positions = updated
	player_names = names
	combat_players = parsed_players
	monsters = parsed_monsters
	drops = parsed_drops
	events = parsed_events
	has_combat = packet.has("combat")
	has_growth = parsed_growth
	for event in parsed_events:
		var kind := String(event.get("kind", ""))
		if (kind == "pickup" or kind == "denied") and pickup_pending and String(event.get("request", "")) == _pickup_request_id:
			_clear_pickup()
		var event_request := String(event.get("request", ""))
		if not event_request.is_empty() and _inflight_ops.has(event_request):
			if kind == "denied" or kind == event_request_op(event_request):
				_inflight_ops.erase(event_request)
			elif kind in ["use", "split", "salvage", "expand", "enhance"]:
				_inflight_ops.erase(event_request)
	server_tick = incoming_tick
	ack_input_seq = int(packet.get("ack_input_seq", 0))
	ack_action_seq = int(packet.get("ack_action_seq", 0)) if has_combat else 0
	checkpoint = packet.get("checkpoint", {})
	var self_state: Dictionary = combat_players.get(self_id, {})
	auto_active = bool(self_state.get("auto", false))
	self_skill = String(self_state.get("skill", ""))
	self_skill_cd = int(self_state.get("skill_cd", 0))
	var raw_quest: Variant = self_state.get("quest", {})
	quest = raw_quest if raw_quest is Dictionary else {}
	_deadline = now + SNAPSHOT_LIMIT_MS
	return true


func _accept_combat(raw: Variant, positions: Dictionary, parsed_players: Dictionary[String, Dictionary],
		parsed_monsters: Dictionary[String, Dictionary], parsed_drops: Dictionary[String, Dictionary],
		parsed_events: Array[Dictionary], prior_has_growth: bool) -> int:
	if not raw is Dictionary:
		return -1
	var combat: Dictionary = raw
	var raw_players: Variant = combat.get("players")
	if not raw_players is Array or (raw_players as Array).size() > positions.size():
		return -1
	var growth_mode := -1
	var seen_updates: Dictionary[String, bool] = {}
	for entry: Variant in raw_players:
		if not entry is Dictionary:
			return -1
		var record: Dictionary = entry
		var id := str(record.get("id", ""))
		if id.is_empty() or not positions.has(id) or seen_updates.has(id):
			return -1
		seen_updates[id] = true
		var maximum := int(record.get("max_hp", 0))
		var hp := int(record.get("hp", -1))
		var target_value: Variant = record.get("target", "")
		if maximum <= 0 or hp < 0 or hp > maximum:
			return -1
		if not target_value is String or String(target_value).length() > 64:
			return -1
		var alive_value: Variant = record.get("alive", hp > 0)
		if not alive_value is bool or bool(alive_value) != (hp > 0):
			return -1
		var skill_value: Variant = record.get("skill", "")
		if not skill_value is String or String(skill_value).length() > 64:
			return -1
		var raw_skill_cd: Variant = record.get("skill_cd", 0)
		if not raw_skill_cd is int and not raw_skill_cd is float:
			return -1
		var skill_cd := int(raw_skill_cd)
		if skill_cd < 0 or skill_cd > 100000:
			return -1
		var auto_value: Variant = record.get("auto", false)
		if not auto_value is bool:
			return -1
		var duel_value: Variant = record.get("duel", "")
		if not duel_value is String or String(duel_value).length() > 64:
			return -1
		var player_state := {
			"id": id, "hp": hp, "max_hp": maximum,
			"alive": bool(alive_value),
			"target": String(target_value),
			"swing": maxi(0, int(record.get("swing", 0))),
			"respawn": maxi(0, int(record.get("respawn", 0))),
			"aim_x": float(record.get("aim_x", 0.0)), "aim_z": float(record.get("aim_z", 0.0)),
			"skill": String(skill_value), "skill_cd": skill_cd, "auto": bool(auto_value),
			"duel": String(duel_value),
		}
		if record.has("quest"):
			var parsed_quest := _accept_quest(record.get("quest"))
			if parsed_quest.is_empty():
				return -1
			player_state["quest"] = parsed_quest
		var has_growth_field := record.has("growth")
		if growth_mode == -1:
			growth_mode = 1 if has_growth_field else 0
		elif growth_mode != (1 if has_growth_field else 0):
			return -1
		if has_growth_field:
			var parsed_growth: Dictionary
			if id == self_id:
				parsed_growth = _accept_growth(record.get("growth"))
			else:
				parsed_growth = _accept_growth_brief(record.get("growth"))
			if parsed_growth.is_empty():
				return -1
			player_state["growth"] = parsed_growth
		parsed_players[id] = player_state
	if parsed_players.size() != positions.size():
		return -1
	var raw_monsters: Variant = combat.get("monsters", [])
	if not raw_monsters is Array:
		return -1
	for entry: Variant in raw_monsters:
		if not entry is Dictionary:
			return -1
		var record: Dictionary = entry
		var id := str(record.get("id", ""))
		var template := str(record.get("template", ""))
		var state := str(record.get("state", ""))
		var x := float(record.get("x", NAN))
		var z := float(record.get("z", NAN))
		var maximum := int(record.get("max_hp", 0))
		var hp := int(record.get("hp", -1))
		if id.is_empty() or parsed_monsters.has(id) or template.is_empty() or not MONSTER_STATES.has(state):
			return -1
		if not is_finite(x) or not is_finite(z) or maximum <= 0 or hp < 0 or hp > maximum:
			return -1
		parsed_monsters[id] = {
			"id": id, "template": template, "x": x, "z": z, "hp": hp, "max_hp": maximum,
			"state": state, "warning": maxi(0, int(record.get("warning", 0))),
			"warning_total": maxi(0, int(record.get("warning_total", 0))),
			"shape": ("ring" if str(record.get("shape", "cone")) == "ring" else "cone"),
			"radius_m": maxf(0.0, float(record.get("radius_m", 0.0))),
			"attack_count": maxi(0, int(record.get("attack_count", 0))),
			"aim_x": float(record.get("aim_x", 0.0)), "aim_z": float(record.get("aim_z", 0.0)),
			"target": str(record.get("target", "")), "respawn": maxi(0, int(record.get("respawn", 0))),
		}
	var raw_drops: Variant = combat.get("drops", [])
	if not raw_drops is Array:
		return -1
	for entry: Variant in raw_drops:
		if not entry is Dictionary:
			return -1
		var record: Dictionary = entry
		var id := str(record.get("id", ""))
		var item := str(record.get("item", ""))
		var x := float(record.get("x", NAN))
		var z := float(record.get("z", NAN))
		var owner_value: Variant = record.get("owner", "")
		if id.is_empty() or id.length() > 64 or item.is_empty() or item.length() > 64 or parsed_drops.has(id):
			return -1
		if not is_finite(x) or not is_finite(z) or not owner_value is String or String(owner_value).length() > 64:
			return -1
		parsed_drops[id] = {"id": id, "item": item, "x": x, "z": z, "owner": String(owner_value)}
	var effective_growth := prior_has_growth
	if growth_mode != -1:
		if prior_has_growth and growth_mode == 0:
			return -1
		effective_growth = growth_mode == 1
	if not effective_growth and not parsed_drops.is_empty():
		return -1
	var raw_events: Variant = combat.get("events", [])
	if not raw_events is Array:
		return -1
	for entry: Variant in raw_events:
		if not entry is Dictionary:
			return -1
		var record: Dictionary = entry
		var seq := int(record.get("seq", 0))
		var kind := str(record.get("kind", ""))
		var x := float(record.get("x", NAN))
		var z := float(record.get("z", NAN))
		if seq <= 0 or not EVENT_KINDS.has(kind) or not is_finite(x) or not is_finite(z):
			return -1
		var parsed := {
			"seq": seq, "tick": int(record.get("tick", 0)), "kind": kind,
			"source": str(record.get("source", "")), "target": str(record.get("target", "")),
			"amount": int(record.get("amount", 0)), "x": x, "z": z,
			"aim_x": float(record.get("aim_x", 0.0)), "aim_z": float(record.get("aim_z", 0.0)),
			"item": str(record.get("item", "")), "drop": str(record.get("drop", "")),
			"request": str(record.get("request", "")), "reason": str(record.get("reason", "")),
			"level": maxi(0, int(record.get("level", 0))),
			"skill": str(record.get("skill", "")), "quest": str(record.get("quest", "")),
			"slot": str(record.get("slot", "")), "items": [],
			"count": maxi(0, int(record.get("count", 0))),
			"gold": maxi(0, int(record.get("gold", 0))),
			"moon_essence": maxi(0, int(record.get("moon_essence", 0))),
			"capacity": maxi(0, int(record.get("capacity", 0))),
			"enhance": maxi(0, int(record.get("enhance", 0))),
		}
		for key in ["item", "drop", "request", "reason", "skill", "quest", "slot"]:
			if String(parsed[key]).length() > 64:
				return -1
		var raw_items: Variant = record.get("items", [])
		if not raw_items is Array or (raw_items as Array).size() > 32:
			return -1
		for value: Variant in raw_items:
			if not value is String or String(value).is_empty() or String(value).length() > 64:
				return -1
			(parsed["items"] as Array).append(String(value))
		parsed_events.append(parsed)
	return 1 if effective_growth else 0


func _parse_bulletin(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var packet: Dictionary = raw
	var raw_announcements: Variant = packet.get("announcements", [])
	var raw_events: Variant = packet.get("events", [])
	if not raw_announcements is Array or not raw_events is Array:
		return {}
	if (raw_announcements as Array).size() > 3 or (raw_events as Array).size() > 4:
		return {}
	var announcements: Array[Dictionary] = []
	var announcement_ids: Dictionary = {}
	for entry: Variant in raw_announcements:
		if not entry is Dictionary:
			return {}
		var record: Dictionary = entry
		var id_value: Variant = record.get("id", "")
		var text_value: Variant = record.get("text", "")
		var kind_value: Variant = record.get("kind", "normal")
		if not id_value is String or not text_value is String or not kind_value is String:
			return {}
		var id := String(id_value)
		var text := String(text_value)
		var kind := String(kind_value)
		if id.is_empty() or id.length() > 64 or announcement_ids.has(id):
			return {}
		if text.is_empty() or text.length() > 120 or not (kind in ["normal", "urgent"]):
			return {}
		announcement_ids[id] = true
		announcements.append({"id": id, "text": text, "kind": kind})
	var events: Array[Dictionary] = []
	var event_ids: Dictionary = {}
	for entry: Variant in raw_events:
		if not entry is Dictionary:
			return {}
		var record: Dictionary = entry
		var id_value: Variant = record.get("id", "")
		var name_value: Variant = record.get("display_name", "")
		var summary_value: Variant = record.get("summary", "")
		var remaining_value: Variant = record.get("remaining_s", -1)
		var bonus_value: Variant = record.get("xp_bonus_percent", 0)
		if not id_value is String or not name_value is String or not summary_value is String:
			return {}
		var id := String(id_value)
		var display_name := String(name_value)
		var summary := String(summary_value)
		if id.is_empty() or id.length() > 64 or event_ids.has(id):
			return {}
		if display_name.is_empty() or display_name.length() > 64 or summary.length() > 120:
			return {}
		if not remaining_value is int and not remaining_value is float:
			return {}
		if not bonus_value is int and not bonus_value is float:
			return {}
		var remaining := int(remaining_value)
		var bonus := int(bonus_value)
		if remaining < 0 or remaining > 86400 or bonus < 1 or bonus > 200:
			return {}
		event_ids[id] = true
		events.append({
			"id": id, "display_name": display_name, "summary": summary,
			"remaining_s": remaining, "xp_bonus_percent": bonus,
		})
	return {"announcements": announcements, "events": events}


func _accept_quest(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var view: Dictionary = raw
	var quest_id := str(view.get("id", ""))
	var status := str(view.get("status", ""))
	if quest_id.is_empty() or quest_id.length() > 64 or not QUEST_STATES.has(status):
		return {}
	var parsed := {"id": quest_id, "status": status}
	if view.has("progress"):
		var raw_progress: Variant = view.get("progress")
		if not raw_progress is Array or (raw_progress as Array).size() > 8:
			return {}
		var progress: Array[int] = []
		for entry: Variant in raw_progress:
			if not entry is int and not entry is float:
				return {}
			var value := int(entry)
			if value < 0 or value > 100000:
				return {}
			progress.append(value)
		if status != "available" and progress.is_empty():
			return {}
		parsed["progress"] = progress
	elif status != "available":
		return {}
	return parsed


func _accept_growth(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var growth: Dictionary = raw
	var level := int(growth.get("level", 0))
	var xp := int(growth.get("xp", -1))
	var xp_next := int(growth.get("xp_next", -1))
	var attack := int(growth.get("attack", 0))
	var defense := int(growth.get("defense", 0))
	var max_hp := int(growth.get("max_hp", 0))
	var equipped_value: Variant = growth.get("equipped", "")
	var raw_bag: Variant = growth.get("bag", [])
	if level < 1 or level > 1000 or xp < 0 or xp_next < 0 or attack < 1 or defense < 0 or max_hp < 0:
		return {}
	if (xp_next == 0 and xp != 0) or (xp_next > 0 and xp >= xp_next):
		return {}
	if not equipped_value is String or String(equipped_value).length() > 64:
		return {}
	if not raw_bag is Array or (raw_bag as Array).is_empty() or (raw_bag as Array).size() > 400:
		return {}
	var bag_capacity := 0
	if growth.has("bag_capacity"):
		var raw_capacity: Variant = growth.get("bag_capacity")
		if not raw_capacity is int and not raw_capacity is float:
			return {}
		bag_capacity = int(raw_capacity)
		if bag_capacity < 1 or bag_capacity > 400 or (raw_bag as Array).size() > bag_capacity:
			return {}
	var currencies: Dictionary = {}
	var raw_currencies: Variant = growth.get("currencies", {})
	if not raw_currencies is Dictionary or (raw_currencies as Dictionary).size() > 4:
		return {}
	for key_value: Variant in (raw_currencies as Dictionary).keys():
		if not key_value is String:
			return {}
		var currency := String(key_value)
		var value: Variant = (raw_currencies as Dictionary).get(key_value)
		if currency.is_empty() or currency.length() > 32 or not (value is int or value is float):
			return {}
		if int(value) < 0 or int(value) > 1000000000:
			return {}
		currencies[currency] = int(value)
	var bag: Array[Dictionary] = []
	var seen: Dictionary = {}
	for entry: Variant in raw_bag:
		if not entry is Dictionary:
			return {}
		var record: Dictionary = entry
		var id := str(record.get("id", ""))
		var item := str(record.get("item", ""))
		if id.is_empty() or id.length() > 64 or item.is_empty() or item.length() > 64 or seen.has(id):
			return {}
		var raw_count: Variant = record.get("count", 1)
		if not raw_count is int and not raw_count is float:
			return {}
		var count := int(raw_count)
		if count < 1 or count > 999:
			return {}
		var raw_locked: Variant = record.get("locked", false)
		var raw_new: Variant = record.get("new", false)
		if not raw_locked is bool or not raw_new is bool:
			return {}
		var raw_enhance: Variant = record.get("enhance", 0)
		if not raw_enhance is int and not raw_enhance is float:
			return {}
		var enhance := int(raw_enhance)
		if enhance < 0 or enhance > 20:
			return {}
		var raw_affixes: Variant = record.get("affixes", [])
		if not raw_affixes is Array or (raw_affixes as Array).size() > 4:
			return {}
		var affixes: Array[Dictionary] = []
		var affix_ids: Dictionary = {}
		for affix_value: Variant in raw_affixes:
			if not affix_value is Dictionary:
				return {}
			var affix: Dictionary = affix_value
			var affix_id := str(affix.get("id", ""))
			var stat := str(affix.get("stat", ""))
			var value := int(affix.get("value", 0))
			if affix_id.is_empty() or affix_id.length() > 64 or affix_ids.has(affix_id):
				return {}
			if not AFFIX_STATS.has(stat) or value < 1 or value > 100:
				return {}
			affix_ids[affix_id] = true
			affixes.append({"id": affix_id, "stat": stat, "value": value})
		var perfect_value: Variant = record.get("perfect", false)
		if not perfect_value is bool:
			return {}
		var perfect := bool(perfect_value)
		if affixes.is_empty() and perfect:
			return {}
		seen[id] = true
		bag.append({
			"id": id, "item": item, "count": count, "affixes": affixes, "perfect": perfect,
			"locked": bool(raw_locked), "new": bool(raw_new), "enhance": enhance,
		})
	var equipped := String(equipped_value)
	if not equipped.is_empty() and not seen.has(equipped):
		return {}
	var equipment: Dictionary = {}
	var raw_equipment: Variant = growth.get("equipment", {})
	if not raw_equipment is Dictionary:
		return {}
	for key_value: Variant in (raw_equipment as Dictionary).keys():
		var key := str(key_value)
		var instance_value: Variant = (raw_equipment as Dictionary).get(key_value)
		if not EQUIPMENT_SLOTS.has(key) or not instance_value is String:
			return {}
		var instance := String(instance_value)
		if instance.is_empty() or instance.length() > 64 or not seen.has(instance):
			return {}
		if equipment.values().has(instance):
			return {}
		equipment[key] = instance
	if equipment.is_empty() and not equipped.is_empty():
		equipment["weapon"] = equipped
	if equipped.is_empty():
		if equipment.has("weapon"):
			return {}
	else:
		if String(equipment.get("weapon", "")) != equipped:
			return {}
	return {
		"level": level, "xp": xp, "xp_next": xp_next, "attack": attack,
		"defense": defense, "max_hp": max_hp, "equipped": equipped,
		"equipment": equipment, "bag": bag, "currencies": currencies,
		"bag_capacity": bag_capacity,
	}


func _accept_growth_brief(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var growth: Dictionary = raw
	var level := int(growth.get("level", 0))
	var item_value: Variant = growth.get("item", "")
	if level < 1 or level > 1000 or not item_value is String:
		return {}
	var item := String(item_value)
	if item.length() > 64:
		return {}
	var gear: Dictionary = {}
	var raw_gear: Variant = growth.get("gear", {})
	if not raw_gear is Dictionary:
		return {}
	for key_value: Variant in (raw_gear as Dictionary).keys():
		var key := str(key_value)
		var value: Variant = (raw_gear as Dictionary).get(key_value)
		if not EQUIPMENT_SLOTS.has(key) or not value is String:
			return {}
		var asset_item := String(value)
		if asset_item.is_empty() or asset_item.length() > 64:
			return {}
		gear[key] = asset_item
	return {"level": level, "item": item, "gear": gear}

func _retry(now: int) -> void:
	_socket = null
	_clear_state()
	_retry_at = now + RECONNECT_INTERVAL_MS
	_set_state(State.RETRYING)


func _reject(code: String) -> void:
	_socket = null
	_ticket_waiting = false
	_clear_state()
	_clear_pickup()
	_pending_equip = ""
	_pending_equip_slot = ""
	_pending_unequip = ""
	_pending_unequip_slot = ""
	_pending_discard = ""
	_pending_discard_count = 0
	_pending_lock = ""
	_pending_seen = ""
	_pending_sort = false
	_pending_inventory.clear()
	_inflight_ops.clear()
	_pending_skill = ""
	_pending_interact = ""
	_pending_portal = ""
	_pending_duel = ""
	_duel_pending = false
	_pending_auto_set = false
	transfer_pending = false
	transfer_map_id = ""
	rejection_code = code
	_set_state(State.REJECTED)


func _clear_state() -> void:
	positions.clear()
	player_names.clear()
	combat_players.clear()
	monsters.clear()
	drops.clear()
	events.clear()
	has_combat = false
	has_growth = false
	auto_active = false
	self_skill = ""
	self_skill_cd = 0
	quest = {}
	bulletin = {"announcements": [], "events": []}
	ack_action_seq = 0
	_attack_sent_held = false
	_attack_tap = false
	_pending_inventory.clear()
	_pending_sort = false
	_pending_lock = ""
	_pending_seen = ""
	_pending_target = ""
	_target_pending = false
	_pending_portal = ""
	_pending_duel = ""
	_duel_pending = false


func _set_state(next: State) -> void:
	if state != next:
		state = next
		state_changed.emit()
