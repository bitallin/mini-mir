class_name WorldConnection
extends Node

signal state_changed
signal snapshot_received
signal social_received(message: Dictionary)
var party: Array = []
signal bulletin_received
signal ticket_required
signal nav_path_received

enum State {STOPPED, CONNECTING, JOINING, ONLINE, RETRYING, REJECTED, WAITING_TICKET}

const PROTOCOL := 2
const INPUT_INTERVAL_MS := 100
const ACTION_INTERVAL_MS := 100
const MONSTER_STATES := ["idle", "chase", "windup", "recover", "return", "dead"]
const BRIEF_GROWTH_KEYS := ["level", "item", "gear", "title", "guild", "pk_mode"]
const EVENT_KINDS := ["swing", "hit", "miss", "denied", "telegraph", "hurt", "dodge", "death", "respawn",
	"xp", "loot", "pickup", "equip", "unequip", "discard", "levelup", "skill_swing", "talk", "auto", "enrage", "duel",
	"use", "lock", "seen", "split", "sort", "salvage", "expand", "exchange", "enhance", "buff", "heal",
	"skill_learn", "skill_upgrade", "skill_assign", "skill_toggle", "skill_proc", "stun",
	"title", "talent", "fashion", "fashion_show", "guild", "pk", "artifact",
	"navigate", "travel", "waypoint", "consumable_assign", "break", "moonlight", "hunt_target", "ward"]
const CHARACTER_STAT_KEYS := ["max_hp", "max_mp", "attack", "defense", "defense_reduction",
	"crit_rate", "crit_damage", "attack_speed", "damage_bonus", "break_power",
	"damage_reduction", "effective_hp", "poise", "life_steal", "mana_regen",
	"cooldown_reduction", "move_speed",
	"fire_damage", "frost_damage", "shadow_damage",
	"fire_resist", "frost_resist", "shadow_resist",
	"moonlight_max", "moonlight_gain", "moonlight_power"]
const BREAKDOWN_SOURCES := ["base", "level", "equip", "enhance", "affix", "set", "passive", "talent", "buff", "guild"]
const EQUIPMENT_SLOTS := ["weapon", "helmet", "armor", "necklace", "bracelet_1", "bracelet_2",
	"ring_1", "ring_2", "belt", "boots", "medal", "pendant",
	"special_ring_1", "special_ring_2", "legacy_1", "seal_1",
	"soul_bone_1", "soul_bone_2", "soul_bone_3", "soul_bone_4", "soul_bone_5", "soul_bone_6",
	"beast_1", "beast_2", "beast_3", "relic_1", "relic_2", "relic_3",
	"rune_1", "rune_2", "rune_3", "rune_4"]
const AFFIX_STATS := ["attack", "defense", "max_hp", "max_mp",
	"crit_rate", "crit_damage", "attack_speed", "damage_bonus", "break_power",
	"damage_reduction", "poise", "life_steal", "mana_regen", "cooldown_reduction",
	"move_speed", "fire_damage", "frost_damage", "shadow_damage",
	"fire_resist", "frost_resist", "shadow_resist",
	"moonlight_max", "moonlight_gain", "moonlight_power"]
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
var self_mp: int = 0
var self_max_mp: int = 0
var self_skill_cds: Dictionary = {}
var self_buffs: Array = []
var self_artifact_cd: int = 0
var quest: Dictionary = {}
var bulletin: Dictionary = {"announcements": [], "events": []}
var self_nav: Dictionary = {}
var self_travel_cd: int = 0
var waypoints: Array[String] = []
var town_bind: String = ""
var nav_path: Dictionary = {}
var nav_path_seq: int = 0
var nav_goal: Dictionary = {}
var transfer_notice: Dictionary = {}
var transfer_arrival_pending: bool = false
var pending_travel: Dictionary = {}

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
var _pending_character: Array[Dictionary] = []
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
var _pending_moonlight := false
var _pending_interact := ""
var _pending_auto_set := false
var _pending_auto_enabled := false
var _pending_hunt_target := ""
var _pending_hunt_target_set := false
var _pending_portal := ""
var _pending_duel := ""
var _duel_pending := false
var _pending_nav: Array[Dictionary] = []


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


func request_social(action: String, value: String) -> void:
	if state == State.ONLINE:
		_send({"type":"social","action":action,"value":value}, Time.get_ticks_msec())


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
		if transfer_pending:
			transfer_arrival_pending = true
		transfer_pending = false
		transfer_map_id = ""
		self_nav = {}
		self_travel_cd = 0
		nav_path = {}
		nav_path_seq = 0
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
		_pending_moonlight = false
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
	if state == State.ONLINE and kind == "social":
		social_received.emit(message)
		return
	if state == State.ONLINE and kind == "snapshot":
		if _accept_snapshot(message, now):
			snapshot_received.emit()
		return
	if state == State.ONLINE and kind == "nav_path":
		var parsed_nav := _parse_nav_path(message)
		if parsed_nav.is_empty():
			_reject("invalid_nav_path")
			return
		if int(parsed_nav.get("seq", 0)) > nav_path_seq:
			nav_path = parsed_nav
			nav_path_seq = int(parsed_nav.get("seq", 0))
			nav_path_received.emit()
		return
	if state == State.ONLINE and kind == "transfer":
		var target_map: Variant = message.get("map_id", "")
		var portal: Variant = message.get("portal", "")
		var transfer_mode: Variant = message.get("mode", "")
		var transfer_waypoint: Variant = message.get("waypoint", "")
		if not target_map is String or not portal is String or String(target_map).is_empty() \
				or String(target_map).length() > 64 or String(portal).length() > 64 \
				or not transfer_mode is String or String(transfer_mode).length() > 16 \
				or not transfer_waypoint is String or String(transfer_waypoint).length() > 64:
			_reject("invalid_transfer")
			return
		transfer_pending = true
		transfer_map_id = String(target_map)
		transfer_notice = {
			"map_id": String(target_map), "portal": String(portal),
			"mode": String(transfer_mode), "waypoint": String(transfer_waypoint),
		}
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


func request_exchange(item_id: String) -> bool:
	return _queue_inventory_op({"action": "exchange", "item_id": item_id}, item_id, true)


func request_hunt_target(target_id: String = "") -> bool:
	if state != State.ONLINE:
		return false
	if not target_id.is_empty() and not _valid_identifier(target_id):
		return false
	_pending_hunt_target = target_id
	_pending_hunt_target_set = true
	return true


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


func request_auto_salvage(enabled: bool, rarities: Array, slots: Array) -> bool:
	if rarities.size() > 3 or slots.size() > 16:
		return false
	var clean_rarities: Array[String] = []
	var seen_rarities: Dictionary = {}
	for value: Variant in rarities:
		if not value is String:
			return false
		var rarity := String(value)
		if not rarity in ["common", "rare", "epic"] or seen_rarities.has(rarity):
			return false
		seen_rarities[rarity] = true
		clean_rarities.append(rarity)
	var clean_slots: Array[String] = []
	var seen_slots: Dictionary = {}
	for value: Variant in slots:
		if not value is String:
			return false
		var slot := String(value)
		if slot.is_empty() or slot.length() > 32 or seen_slots.has(slot):
			return false
		seen_slots[slot] = true
		clean_slots.append(slot)
	if enabled and (clean_rarities.is_empty() or clean_slots.is_empty()):
		return false
	return _queue_inventory_op({
		"action": "auto_salvage", "enabled": enabled,
		"rarities": clean_rarities, "slots": clean_slots,
	}, "", false)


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

func request_moonlight() -> bool:
	if state != State.ONLINE:
		return false
	_pending_moonlight = true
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


func _queue_character_action(action: Dictionary) -> bool:
	if state != State.ONLINE or _pending_character.size() >= 8:
		return false
	var signature := JSON.stringify(action)
	for pending in _pending_character:
		if JSON.stringify(pending) == signature:
			return false
	_pending_character.append(action)
	return true


func request_learn_skill(skill_id: String) -> bool:
	if skill_id.is_empty() or skill_id.length() > 64:
		return false
	return _queue_character_action({"action": "learn_skill", "skill_id": skill_id})


func request_upgrade_skill(skill_id: String) -> bool:
	if skill_id.is_empty() or skill_id.length() > 64:
		return false
	return _queue_character_action({"action": "upgrade_skill", "skill_id": skill_id})


func request_assign_skill(slot: String, skill_id: String) -> bool:
	if slot.is_empty() or slot.length() > 8 or skill_id.length() > 64:
		return false
	return _queue_character_action({"action": "assign_skill", "slot": slot, "skill_id": skill_id})


func request_assign_consumable(slot: String, item_id: String) -> bool:
	if slot.is_empty() or slot.length() > 8 or item_id.length() > 64:
		return false
	if not item_id.is_empty() and not item_id.begins_with("item."):
		return false
	return _queue_character_action({"action": "assign_consumable", "slot": slot, "item_id": item_id})


func request_select_title(title_id: String) -> bool:
	if title_id.is_empty() or title_id.length() > 64:
		return false
	return _queue_character_action({"action": "select_title", "title_id": title_id})


func request_learn_talent(talent_id: String) -> bool:
	if talent_id.is_empty() or talent_id.length() > 64:
		return false
	return _queue_character_action({"action": "learn_talent", "talent_id": talent_id})


func request_reset_talent() -> bool:
	return _queue_character_action({"action": "reset_talent"})


func request_fashion(slot: String, item_id: String) -> bool:
	if slot.is_empty() or slot.length() > 32 or item_id.length() > 64:
		return false
	return _queue_character_action({"action": "fashion", "slot": slot, "item_id": item_id})


func request_fashion_show(enabled: bool) -> bool:
	return _queue_character_action({"action": "fashion_show", "enabled": enabled})


func request_guild(guild_id: String) -> bool:
	if guild_id.length() > 64:
		return false
	return _queue_character_action({"action": "guild", "guild_id": guild_id})


func request_pk(enabled: bool) -> bool:
	return _queue_character_action({"action": "pk", "enabled": enabled})


func request_artifact(artifact_id: String) -> bool:
	if artifact_id.length() > 64:
		return false
	return _queue_character_action({"action": "artifact", "artifact_id": artifact_id})


func request_navigate(target_map: String, x: float, z: float) -> bool:
	if state != State.ONLINE or not is_finite(x) or not is_finite(z) or absf(x) > 1000.0 or absf(z) > 1000.0:
		return false
	if target_map.length() > 64 or (not target_map.is_empty() and not _valid_identifier(target_map)):
		return false
	if _pending_nav.size() >= 8:
		_pending_nav.pop_front()
	var action := {"action": "navigate", "x": x, "z": z}
	var goal_map := target_map if not target_map.is_empty() else map_id
	if not target_map.is_empty():
		action["target_map"] = target_map
	nav_goal = {"target_map": goal_map, "x": x, "z": z}
	pending_travel = {}
	_pending_nav.append(action)
	return true


func request_nav_cancel() -> bool:
	if state != State.ONLINE:
		return false
	nav_goal = {}
	if _pending_nav.size() >= 8:
		_pending_nav.pop_front()
	_pending_nav.append({"action": "nav_cancel"})
	return true


func request_travel(mode: String, waypoint_id: String = "") -> bool:
	if state != State.ONLINE or not (mode in ["waypoint", "town", "random"]):
		return false
	if mode == "waypoint":
		if waypoint_id.is_empty() or waypoint_id.length() > 64 or not _valid_identifier(waypoint_id):
			return false
	elif not waypoint_id.is_empty():
		return false
	nav_goal = {}
	pending_travel = {"mode": mode, "waypoint_id": waypoint_id}
	if _pending_nav.size() >= 8:
		_pending_nav.pop_front()
	var action := {"action": "travel", "mode": mode}
	if mode == "waypoint":
		action["waypoint_id"] = waypoint_id
	_pending_nav.append(action)
	return true


func clear_nav_goal() -> void:
	nav_goal = {}


func clear_nav_path() -> void:
	nav_path = {}


func take_transfer_notice() -> Dictionary:
	var notice := transfer_notice.duplicate(true)
	transfer_notice = {}
	return notice


func take_transfer_arrival() -> bool:
	if not transfer_arrival_pending:
		return false
	transfer_arrival_pending = false
	return true


func take_pending_travel() -> Dictionary:
	var pending := pending_travel.duplicate(true)
	pending_travel = {}
	return pending


func clear_pending_travel() -> void:
	pending_travel = {}


func _valid_identifier(value: String) -> bool:
	if value.is_empty() or value.length() > 64:
		return false
	for index in value.length():
		var code := value.unicode_at(index)
		var allowed := (code >= 97 and code <= 122) or (code >= 65 and code <= 90) \
			or (code >= 48 and code <= 57) or code == 46 or code == 95 or code == 45 or code == 58
		if not allowed:
			return false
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


func _send_hunt_target(target_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "hunt_target",
		"target": target_id}, now)


func _send_interact(npc_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "interact", "npc_id": npc_id}, now)


func _send_skill(skill_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "skill", "skill_id": skill_id}, now)

func _send_moonlight(now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "moonlight"}, now)


func _send_portal(portal_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "portal", "portal_id": portal_id}, now)


func _send_duel(target_id: String, now: int) -> bool:
	_action_seq += 1
	return _send({"type": "action", "action_seq": _action_seq, "action": "duel", "target": target_id}, now)


func _pump_action(now: int) -> void:
	while not _pending_nav.is_empty():
		var nav_action: Dictionary = _pending_nav[0]
		_action_seq += 1
		nav_action["type"] = "action"
		nav_action["action_seq"] = _action_seq
		if not _send(nav_action, now):
			return
		_pending_nav.remove_at(0)
	if _pending_auto_set:
		if not _send_auto(_pending_auto_enabled, now):
			return
		_pending_auto_set = false
	if _pending_hunt_target_set:
		if not _send_hunt_target(_pending_hunt_target, now):
			return
		_pending_hunt_target_set = false
	if not _pending_interact.is_empty():
		if not _send_interact(_pending_interact, now):
			return
		_pending_interact = ""
	if _pending_moonlight:
		if not _send_moonlight(now):
			return
		_pending_moonlight = false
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
	if not _pending_character.is_empty():
		var character_action: Dictionary = _pending_character[0]
		if not _send_inventory(character_action, now):
			return
		_pending_character.remove_at(0)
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
	for id: String in updated:
		if not names.has(id) and player_names.has(id):
			names[id] = player_names[id]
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
	party = packet.get("party", [])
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
			elif kind in ["use", "split", "salvage", "expand", "exchange", "enhance"]:
				_inflight_ops.erase(event_request)
	server_tick = incoming_tick
	ack_input_seq = int(packet.get("ack_input_seq", 0))
	ack_action_seq = int(packet.get("ack_action_seq", 0)) if has_combat else 0
	checkpoint = packet.get("checkpoint", {})
	var self_state: Dictionary = combat_players.get(self_id, {})
	auto_active = bool(self_state.get("auto", false))
	self_skill = String(self_state.get("skill", ""))
	self_skill_cd = int(self_state.get("skill_cd", 0))
	self_mp = int(self_state.get("mp", 0))
	self_max_mp = int(self_state.get("max_mp", 0))
	self_skill_cds = self_state.get("skill_cds", {}) if self_state.get("skill_cds") is Dictionary else {}
	self_buffs = self_state.get("buffs", []) if self_state.get("buffs") is Array else []
	self_artifact_cd = int(self_state.get("artifact_cd", 0))
	var raw_quest: Variant = self_state.get("quest", {})
	quest = raw_quest if raw_quest is Dictionary else {}
	self_travel_cd = int(self_state.get("travel_cd", 0))
	var raw_self_nav: Variant = self_state.get("nav", {})
	self_nav = (raw_self_nav as Dictionary).duplicate(true) if raw_self_nav is Dictionary else {}
	var raw_self_growth: Variant = self_state.get("growth", {})
	if raw_self_growth is Dictionary:
		var raw_waypoints: Variant = (raw_self_growth as Dictionary).get("waypoints", [])
		waypoints.clear()
		if raw_waypoints is Array:
			for value: Variant in raw_waypoints:
				waypoints.append(String(value))
		town_bind = String((raw_self_growth as Dictionary).get("town_bind", ""))
	else:
		waypoints.clear()
		town_bind = ""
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
		# Additive protocol fields: exact authoritative swing length/impact in
		# 20 Hz ticks (needed to time the Attack Cycle under attack-speed buffs).
		var swing_ticks := maxi(0, int(record.get("swing", 0)))
		var swing_total := 0
		var swing_impact := 0
		if record.has("swing_total") or record.has("swing_impact"):
			var raw_total: Variant = record.get("swing_total")
			var raw_impact: Variant = record.get("swing_impact")
			if (not raw_total is int and not raw_total is float) or (not raw_impact is int and not raw_impact is float):
				return -1
			swing_total = int(raw_total)
			swing_impact = int(raw_impact)
			if swing_total < 1 or swing_total > 120 or swing_impact < 1 or swing_impact >= swing_total:
				return -1
			if swing_ticks > 0 and swing_ticks > swing_total:
				return -1
		var raw_skill_cd: Variant = record.get("skill_cd", 0)
		if not raw_skill_cd is int and not raw_skill_cd is float:
			return -1
		var skill_cd := int(raw_skill_cd)
		if skill_cd < 0 or skill_cd > 100000:
			return -1
		var mp := 0
		var max_mp := 0
		if record.has("max_mp"):
			var raw_max_mp: Variant = record.get("max_mp")
			if not raw_max_mp is int and not raw_max_mp is float:
				return -1
			max_mp = int(raw_max_mp)
			if max_mp < 1 or max_mp > 100000:
				return -1
			var raw_mp: Variant = record.get("mp", 0)
			if not raw_mp is int and not raw_mp is float:
				return -1
			mp = int(raw_mp)
			if mp < 0 or mp > max_mp:
				return -1
		elif record.has("mp"):
			return -1
		var skill_cds: Dictionary = {}
		if record.has("skill_cds"):
			var raw_cds: Variant = record.get("skill_cds")
			if not raw_cds is Dictionary or (raw_cds as Dictionary).size() > 16:
				return -1
			for cd_key: Variant in (raw_cds as Dictionary).keys():
				if not cd_key is String:
					return -1
				var cd_skill := String(cd_key)
				if cd_skill.is_empty() or cd_skill.length() > 64:
					return -1
				var cd_value: Variant = (raw_cds as Dictionary)[cd_key]
				if not cd_value is int and not cd_value is float:
					return -1
				var cd_ticks := int(cd_value)
				if cd_ticks < 0 or cd_ticks > 100000:
					return -1
				skill_cds[cd_skill] = cd_ticks
		var buffs: Array[Dictionary] = []
		if record.has("buffs"):
			var raw_buffs: Variant = record.get("buffs")
			if not raw_buffs is Array or (raw_buffs as Array).size() > 16:
				return -1
			for buff_entry: Variant in raw_buffs:
				if not buff_entry is Dictionary:
					return -1
				var buff_id_value: Variant = (buff_entry as Dictionary).get("id")
				var remaining_value: Variant = (buff_entry as Dictionary).get("remaining_ticks")
				if not buff_id_value is String or String(buff_id_value).is_empty() or String(buff_id_value).length() > 70:
					return -1
				if not remaining_value is int and not remaining_value is float:
					return -1
				var remaining := int(remaining_value)
				if remaining < 1 or remaining > 100000:
					return -1
				buffs.append({"id": String(buff_id_value), "remaining_ticks": remaining})
		var artifact_cd := 0
		if record.has("artifact_cd"):
			var raw_artifact_cd: Variant = record.get("artifact_cd")
			if not raw_artifact_cd is int and not raw_artifact_cd is float:
				return -1
			artifact_cd = int(raw_artifact_cd)
			if artifact_cd < 0 or artifact_cd > 100000:
				return -1
		var auto_value: Variant = record.get("auto", false)
		if not auto_value is bool:
			return -1
		var duel_value: Variant = record.get("duel", "")
		if not duel_value is String or String(duel_value).length() > 64:
			return -1
		var travel_cd := 0
		if record.has("travel_cd"):
			var raw_travel_cd: Variant = record.get("travel_cd")
			if not raw_travel_cd is int and not raw_travel_cd is float:
				return -1
			travel_cd = int(raw_travel_cd)
			if travel_cd < 0 or travel_cd > 12000:
				return -1
		var nav_view: Dictionary = {}
		if record.has("nav"):
			var raw_nav: Variant = record.get("nav")
			if not raw_nav is Dictionary:
				return -1
			var nav_record: Dictionary = raw_nav
			var nav_target_value: Variant = nav_record.get("target_map", "")
			if not nav_target_value is String or String(nav_target_value).length() > 64:
				return -1
			var nav_x_value: Variant = nav_record.get("x", NAN)
			var nav_z_value: Variant = nav_record.get("z", NAN)
			if not nav_x_value is int and not nav_x_value is float:
				return -1
			if not nav_z_value is int and not nav_z_value is float:
				return -1
			var nav_x := float(nav_x_value)
			var nav_z := float(nav_z_value)
			if not is_finite(nav_x) or not is_finite(nav_z) or absf(nav_x) > 1000.0 or absf(nav_z) > 1000.0:
				return -1
			if not String(nav_target_value).is_empty() and not _valid_identifier(String(nav_target_value)):
				return -1
			nav_view = {"target_map": String(nav_target_value), "x": nav_x, "z": nav_z}
		var moonlight := 0
		if record.has("moonlight"):
			var raw_moonlight: Variant = record.get("moonlight")
			if not raw_moonlight is int and not raw_moonlight is float:
				return -1
			moonlight = int(raw_moonlight)
			if moonlight < 0 or moonlight > 100000:
				return -1
		var moonlight_max := 0
		if record.has("moonlight_max"):
			var raw_moonlight_max: Variant = record.get("moonlight_max")
			if not raw_moonlight_max is int and not raw_moonlight_max is float:
				return -1
			moonlight_max = int(raw_moonlight_max)
			if moonlight_max < 0 or moonlight_max > 100000:
				return -1
		var poise := 0
		if record.has("poise"):
			var raw_poise: Variant = record.get("poise")
			if not raw_poise is int and not raw_poise is float:
				return -1
			poise = int(raw_poise)
			if poise < 0 or poise > 100000:
				return -1
		var poise_max := 0
		if record.has("poise_max"):
			var raw_poise_max: Variant = record.get("poise_max")
			if not raw_poise_max is int and not raw_poise_max is float:
				return -1
			poise_max = int(raw_poise_max)
			if poise_max < 0 or poise_max > 100000:
				return -1
		var break_stun := 0
		if record.has("break_stun"):
			var raw_break_stun: Variant = record.get("break_stun")
			if not raw_break_stun is int and not raw_break_stun is float:
				return -1
			break_stun = int(raw_break_stun)
			if break_stun < 0 or break_stun > 100000:
				return -1
		var transient_limits := {
			"crit_streak": [0, 10], "crit_streak_max": [0, 10],
			"retort_stacks": [0, 10], "retort_stacks_max": [0, 10],
			"tide_ticks": [0, 400], "tide_ticks_max": [0, 400], "tide_haste": [0, 300],
			"vow_ward": [0, 100000], "vow_ward_max": [0, 100000],
		}
		var transient_state: Dictionary = {}
		for transient_key: String in transient_limits:
			var limits: Array = transient_limits[transient_key]
			var transient_value := 0
			if record.has(transient_key):
				var raw_transient: Variant = record.get(transient_key)
				if not raw_transient is int and not raw_transient is float:
					return -1
				transient_value = int(raw_transient)
				if transient_value < int(limits[0]) or transient_value > int(limits[1]):
					return -1
			transient_state[transient_key] = transient_value
		if int(transient_state["crit_streak"]) > int(transient_state["crit_streak_max"]):
			return -1
		if int(transient_state["retort_stacks"]) > int(transient_state["retort_stacks_max"]):
			return -1
		if int(transient_state["tide_ticks"]) > int(transient_state["tide_ticks_max"]):
			return -1
		if int(transient_state["vow_ward"]) > int(transient_state["vow_ward_max"]):
			return -1
		var player_state := {
			"id": id, "hp": hp, "max_hp": maximum, "mp": mp, "max_mp": max_mp,
			"alive": bool(alive_value),
			"moonlight": moonlight, "moonlight_max": moonlight_max,
			"poise": poise, "poise_max": poise_max, "break_stun": break_stun,
			"crit_streak": int(transient_state["crit_streak"]),
			"crit_streak_max": int(transient_state["crit_streak_max"]),
			"retort_stacks": int(transient_state["retort_stacks"]),
			"retort_stacks_max": int(transient_state["retort_stacks_max"]),
			"tide_ticks": int(transient_state["tide_ticks"]),
			"tide_ticks_max": int(transient_state["tide_ticks_max"]),
			"tide_haste": int(transient_state["tide_haste"]),
			"vow_ward": int(transient_state["vow_ward"]),
			"vow_ward_max": int(transient_state["vow_ward_max"]),
			"target": String(target_value),
			"swing": swing_ticks, "swing_total": swing_total, "swing_impact": swing_impact,
			"respawn": maxi(0, int(record.get("respawn", 0))),
			"aim_x": float(record.get("aim_x", 0.0)), "aim_z": float(record.get("aim_z", 0.0)),
			"skill": String(skill_value), "skill_cd": skill_cd, "skill_cds": skill_cds,
			"buffs": buffs, "artifact_cd": artifact_cd, "auto": bool(auto_value),
			"duel": String(duel_value),
		}
		if travel_cd > 0:
			player_state["travel_cd"] = travel_cd
		if not nav_view.is_empty():
			player_state["nav"] = nav_view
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
		if record.has("enraged") and not record.get("enraged") is bool:
			return -1
		parsed_monsters[id] = {
			"id": id, "template": template, "x": x, "z": z, "hp": hp, "max_hp": maximum,
			"state": state, "warning": maxi(0, int(record.get("warning", 0))),
			"warning_total": maxi(0, int(record.get("warning_total", 0))),
			"rank": str(record.get("rank", "")), "pattern": str(record.get("pattern", "")),
			"offset": clampf(float(record.get("offset", 0.0)), 0.0, 10.0),
			"shape": ("ring" if str(record.get("shape", "cone")) == "ring" else "cone"),
			"radius_m": maxf(0.0, float(record.get("radius_m", 0.0))),
			"attack_count": maxi(0, int(record.get("attack_count", 0))),
			"aim_x": float(record.get("aim_x", 0.0)), "aim_z": float(record.get("aim_z", 0.0)),
			"target": str(record.get("target", "")), "respawn": maxi(0, int(record.get("respawn", 0))),
			"poise": maxi(0, int(record.get("poise", 0))),
			"poise_max": maxi(0, int(record.get("poise_max", 0))),
			"broken": maxi(0, int(record.get("broken", 0))),
			"enraged": bool(record.get("enraged", false)),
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
			"crit": false, "title": "", "talent": "", "rank": 0, "buff": "",
			"duration_ticks": 0, "points": 0, "guild": "", "artifact": "", "mode": "",
			"waypoint": "", "pk_value": 0, "enabled": false,
		}
		for key in ["item", "drop", "request", "reason", "skill", "quest", "slot"]:
			if String(parsed[key]).length() > 64:
				return -1
		if record.has("crit"):
			if not record.get("crit") is bool:
				return -1
			parsed["crit"] = bool(record.get("crit"))
		if record.has("enabled"):
			if not record.get("enabled") is bool:
				return -1
			parsed["enabled"] = bool(record.get("enabled"))
		if record.has("auto"):
			if not record.get("auto") is bool:
				return -1
			parsed["auto"] = bool(record.get("auto"))
		for field_spec: Variant in [["title", 64], ["talent", 64], ["buff", 70], ["guild", 64],
				["artifact", 64], ["mode", 16], ["waypoint", 64]]:
			var spec: Array = field_spec
			var field_name := String(spec[0])
			if record.has(field_name):
				var field_value: Variant = record.get(field_name)
				if not field_value is String or String(field_value).length() > int(spec[1]):
					return -1
				parsed[field_name] = String(field_value)
		for int_spec: Variant in [["rank", 0, 100], ["duration_ticks", 0, 100000], ["points", 0, 100000],
				["pk_value", 0, 1000000]]:
			var ispec: Array = int_spec
			var int_name := String(ispec[0])
			if record.has(int_name):
				var int_value: Variant = record.get(int_name)
				if not int_value is int and not int_value is float:
					return -1
				var parsed_int := int(int_value)
				if parsed_int < int(ispec[1]) or parsed_int > int(ispec[2]):
					return -1
				parsed[int_name] = parsed_int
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


func _hunt_int(record: Dictionary, key: String, minimum: int, maximum: int) -> Variant:
	if not record.has(key):
		return null
	var raw: Variant = record.get(key)
	if not raw is int and not raw is float:
		return null
	var value := int(raw)
	if value < minimum or value > maximum:
		return null
	return value


func _hunt_text(record: Dictionary, key: String, maximum: int, required: bool = true) -> Variant:
	var raw: Variant = record.get(key, "")
	if not raw is String:
		return null
	var value := String(raw)
	if value.length() > maximum or (required and value.is_empty()):
		return null
	return value


func _accept_hunt(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var source_view: Dictionary = raw
	var target_value: Variant = _hunt_text(source_view, "target", 64)
	if target_value == null or not _valid_identifier(String(target_value)):
		return {}
	var parsed: Dictionary = {"target": String(target_value)}
	for spec: Variant in [
		["name", 96, true], ["set_id", 64, true], ["set_name", 96, true],
		["boss", 64, true], ["boss_name", 96, true], ["map", 64, true],
		["location", 96, true], ["source", 128, false], ["seal", 32, true],
		["seal_name", 64, true], ["rank", 24, true], ["rank_label", 32, true],
		["slot", 32, false], ["slot_label", 32, true],
		["next", 64, false], ["next_name", 96, false],
		["prerequisite", 64, false], ["prerequisite_name", 96, false],
	]:
		var key := String(spec[0])
		var value: Variant = _hunt_text(source_view, key, int(spec[1]), bool(spec[2]))
		if value == null:
			return {}
		parsed[key] = String(value)
	if not String(parsed["next"]).is_empty() and not _valid_identifier(String(parsed["next"])):
		return {}
	if not String(parsed["prerequisite"]).is_empty() \
			and not _valid_identifier(String(parsed["prerequisite"])):
		return {}
	for spec: Variant in [
		["marks", 0, 1000000000], ["need", 0, 1000000000], ["kills_left", 0, 1000000000],
		["level_req", 0, 1000],
	]:
		var key := String(spec[0])
		var value: Variant = _hunt_int(source_view, key, int(spec[1]), int(spec[2]))
		if value == null:
			return {}
		parsed[key] = int(value)
	for key: String in ["auto", "unlocked", "complete", "can_exchange", "drop_eligible", "direct_drop"]:
		if not source_view.has(key) or not source_view.get(key) is bool:
			return {}
		parsed[key] = bool(source_view.get(key))
	var raw_chain: Variant = source_view.get("chain")
	if not raw_chain is Array or (raw_chain as Array).is_empty() or (raw_chain as Array).size() > 8:
		return {}
	var chain: Array[Dictionary] = []
	var seen: Dictionary = {}
	for entry: Variant in raw_chain:
		if not entry is Dictionary:
			return {}
		var step: Dictionary = entry
		var step_id_value: Variant = _hunt_text(step, "id", 64)
		if step_id_value == null or not _valid_identifier(String(step_id_value)) \
				or seen.has(String(step_id_value)):
			return {}
		seen[String(step_id_value)] = true
		var parsed_step: Dictionary = {"id": String(step_id_value)}
		for spec: Variant in [
			["name", 96, true], ["rank", 24, true], ["rank_label", 32, true],
			["slot", 32, false], ["slot_label", 32, true],
		]:
			var step_key := String(spec[0])
			var step_value: Variant = _hunt_text(step, step_key, int(spec[1]), bool(spec[2]))
			if step_value == null:
				return {}
			parsed_step[step_key] = String(step_value)
		for spec: Variant in [
			["level_req", 0, 1000], ["marks_need", 0, 1000000000],
			["marks_have", 0, 1000000000], ["kills_left", 0, 1000000000],
			["gold", 0, 1000000000], ["moon", 0, 1000000000], ["chance", 0, 100],
		]:
			var step_key := String(spec[0])
			var step_value: Variant = _hunt_int(step, step_key, int(spec[1]), int(spec[2]))
			if step_value == null:
				return {}
			parsed_step[step_key] = int(step_value)
		for step_key: String in ["owned", "equipped", "locked", "unlocked", "can_exchange", "drop_eligible"]:
			if not step.has(step_key) or not step.get(step_key) is bool:
				return {}
			parsed_step[step_key] = bool(step.get(step_key))
		var current_value: Variant = step.get("current", false)
		if not current_value is bool:
			return {}
		parsed_step["current"] = bool(current_value)
		chain.append(parsed_step)
	if int(parsed["need"]) <= 0 or int(parsed["level_req"]) <= 0:
		return {}
	parsed["chain"] = chain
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
	if not raw_currencies is Dictionary or (raw_currencies as Dictionary).size() > 7:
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
	var max_mp := 0
	if growth.has("max_mp"):
		var raw_max_mp: Variant = growth.get("max_mp")
		if not raw_max_mp is int and not raw_max_mp is float:
			return {}
		max_mp = int(raw_max_mp)
		if max_mp < 1 or max_mp > 100000:
			return {}
	var stats: Dictionary = {}
	if growth.has("stats"):
		var parsed_stats: Variant = _parse_int_map_strict(growth.get("stats"), CHARACTER_STAT_KEYS,
			CHARACTER_STAT_KEYS.size(), -1000000, 1000000)
		if not parsed_stats is Dictionary:
			return {}
		stats = parsed_stats
	var breakdown: Dictionary = {}
	if growth.has("breakdown"):
		var raw_breakdown: Variant = growth.get("breakdown")
		if not raw_breakdown is Dictionary or (raw_breakdown as Dictionary).size() > CHARACTER_STAT_KEYS.size():
			return {}
		for stat_key: Variant in (raw_breakdown as Dictionary).keys():
			if not stat_key is String or not CHARACTER_STAT_KEYS.has(String(stat_key)):
				return {}
			var raw_sources: Variant = (raw_breakdown as Dictionary)[stat_key]
			if not raw_sources is Dictionary or (raw_sources as Dictionary).size() > BREAKDOWN_SOURCES.size():
				return {}
			var sources: Dictionary = {}
			for source_key: Variant in (raw_sources as Dictionary).keys():
				if not source_key is String or not BREAKDOWN_SOURCES.has(String(source_key)):
					return {}
				var source_value: Variant = (raw_sources as Dictionary)[source_key]
				if not source_value is int and not source_value is float:
					return {}
				var source_int := int(source_value)
				if source_int < -1000000 or source_int > 1000000:
					return {}
				sources[String(source_key)] = source_int
			breakdown[String(stat_key)] = sources
	var appearance: Dictionary = {}
	if growth.has("appearance"):
		var parsed_appearance: Variant = _parse_string_map_strict(growth.get("appearance"),
			EQUIPMENT_SLOTS, EQUIPMENT_SLOTS.size(), 64, false)
		if not parsed_appearance is Dictionary:
			return {}
		appearance = parsed_appearance
	var learned_skills: Dictionary = {}
	if growth.has("skills"):
		var parsed_skills: Variant = _parse_int_map_strict(growth.get("skills"), [], 64, 1, 100)
		if not parsed_skills is Dictionary:
			return {}
		learned_skills = parsed_skills
	var skill_points := 0
	if growth.has("skill_points"):
		var raw_skill_points: Variant = growth.get("skill_points")
		if not raw_skill_points is int and not raw_skill_points is float:
			return {}
		skill_points = int(raw_skill_points)
		if skill_points < 0 or skill_points > 10000:
			return {}
	var quickbar: Array = []
	if growth.has("quickbar"):
		var parsed_quickbar: Variant = _parse_string_array_strict(growth.get("quickbar"), 8, 64, true)
		if not parsed_quickbar is Array:
			return {}
		quickbar = parsed_quickbar
	var titles: Array = []
	if growth.has("titles"):
		var parsed_titles: Variant = _parse_string_array_strict(growth.get("titles"), 64, 64, false)
		if not parsed_titles is Array:
			return {}
		titles = parsed_titles
	var title := ""
	if growth.has("title"):
		var raw_title: Variant = growth.get("title")
		if not raw_title is String or String(raw_title).length() > 64:
			return {}
		title = String(raw_title)
	var talents: Dictionary = {}
	if growth.has("talents"):
		var parsed_talents: Variant = _parse_int_map_strict(growth.get("talents"), [], 64, 1, 100)
		if not parsed_talents is Dictionary:
			return {}
		talents = parsed_talents
	var talent_points := 0
	if growth.has("talent_points"):
		var raw_talent_points: Variant = growth.get("talent_points")
		if not raw_talent_points is int and not raw_talent_points is float:
			return {}
		talent_points = int(raw_talent_points)
		if talent_points < 0 or talent_points > 10000:
			return {}
	var talent_points_total := 0
	if growth.has("talent_points_total"):
		var raw_talent_total: Variant = growth.get("talent_points_total")
		if not raw_talent_total is int and not raw_talent_total is float:
			return {}
		talent_points_total = int(raw_talent_total)
		if talent_points_total < 0 or talent_points_total > 10000:
			return {}
	var fashion: Dictionary = {}
	if growth.has("fashion"):
		var parsed_fashion: Variant = _parse_string_map_strict(growth.get("fashion"),
			EQUIPMENT_SLOTS, EQUIPMENT_SLOTS.size(), 64, false)
		if not parsed_fashion is Dictionary:
			return {}
		fashion = parsed_fashion
	var fashion_show := true
	if growth.has("fashion_show"):
		var raw_fashion_show: Variant = growth.get("fashion_show")
		if not raw_fashion_show is bool:
			return {}
		fashion_show = bool(raw_fashion_show)
	var guild := ""
	if growth.has("guild"):
		var raw_guild: Variant = growth.get("guild")
		if not raw_guild is String or String(raw_guild).length() > 64:
			return {}
		guild = String(raw_guild)
	var pk_mode := "peace"
	if growth.has("pk_mode"):
		var raw_pk_mode: Variant = growth.get("pk_mode")
		if not raw_pk_mode is String or not (String(raw_pk_mode) in ["peace", "free"]):
			return {}
		pk_mode = String(raw_pk_mode)
	var pk_value := 0
	if growth.has("pk_value"):
		var raw_pk_value: Variant = growth.get("pk_value")
		if not raw_pk_value is int and not raw_pk_value is float:
			return {}
		pk_value = int(raw_pk_value)
		if pk_value < 0 or pk_value > 1000000:
			return {}
	var artifact := ""
	if growth.has("artifact"):
		var raw_artifact: Variant = growth.get("artifact")
		if not raw_artifact is String or String(raw_artifact).length() > 64:
			return {}
		artifact = String(raw_artifact)
	var toggles: Dictionary = {}
	if growth.has("toggles"):
		var raw_toggles: Variant = growth.get("toggles")
		if not raw_toggles is Dictionary or (raw_toggles as Dictionary).size() > 16:
			return {}
		for toggle_key: Variant in (raw_toggles as Dictionary).keys():
			if not toggle_key is String:
				return {}
			var toggle_id := String(toggle_key)
			var toggle_value: Variant = (raw_toggles as Dictionary)[toggle_key]
			if toggle_id.is_empty() or toggle_id.length() > 64 or not toggle_value is bool:
				return {}
			if bool(toggle_value):
				toggles[toggle_id] = true
	var body := "male"
	if growth.has("body"):
		var raw_body: Variant = growth.get("body")
		if not raw_body is String or not (String(raw_body) in ["male", "female"]):
			return {}
		body = String(raw_body)
	var growth_waypoints: Array = []
	if growth.has("waypoints"):
		var parsed_waypoints: Variant = _parse_string_array_strict(growth.get("waypoints"), 32, 64, false)
		if not parsed_waypoints is Array:
			return {}
		for waypoint_id: Variant in parsed_waypoints:
			if not String(waypoint_id).begins_with("waypoint."):
				return {}
			growth_waypoints.append(String(waypoint_id))
	var town_bind := ""
	if growth.has("town_bind"):
		var raw_town_bind: Variant = growth.get("town_bind")
		if not raw_town_bind is String or String(raw_town_bind).length() > 64:
			return {}
		if not String(raw_town_bind).is_empty() and not String(raw_town_bind).begins_with("map."):
			return {}
		town_bind = String(raw_town_bind)
	var consumable_bar: Array = []
	if growth.has("consumable_bar"):
		var raw_bar: Variant = growth.get("consumable_bar")
		if not raw_bar is Array or (raw_bar as Array).size() != 6:
			return {}
		var seen_bar: Dictionary = {}
		for entry: Variant in raw_bar:
			if not entry is String or String(entry).length() > 64:
				return {}
			var bound := String(entry)
			if not bound.is_empty():
				if not bound.begins_with("item.") or seen_bar.has(bound):
					return {}
				seen_bar[bound] = true
			consumable_bar.append(bound)
	var hunt: Dictionary = {}
	if growth.has("hunt"):
		var parsed_hunt: Variant = _accept_hunt(growth.get("hunt"))
		if not parsed_hunt is Dictionary or (parsed_hunt as Dictionary).is_empty():
			return {}
		hunt = parsed_hunt
	var auto_salvage: Dictionary = {"enabled": false, "rarities": [], "slots": []}
	if growth.has("auto_salvage"):
		var raw_auto: Variant = growth.get("auto_salvage")
		if not raw_auto is Dictionary:
			return {}
		var auto_view: Dictionary = raw_auto
		var raw_enabled: Variant = auto_view.get("enabled", false)
		if not raw_enabled is bool:
			return {}
		var auto_rarities: Array = []
		var raw_rarities: Variant = auto_view.get("rarities", [])
		if not raw_rarities is Array or (raw_rarities as Array).size() > 3:
			return {}
		for rarity_value: Variant in raw_rarities:
			if not rarity_value is String or not String(rarity_value) in ["common", "rare", "epic"] \
					or auto_rarities.has(String(rarity_value)):
				return {}
			auto_rarities.append(String(rarity_value))
		var auto_slots: Array = []
		var raw_slots: Variant = auto_view.get("slots", [])
		if not raw_slots is Array or (raw_slots as Array).size() > 16:
			return {}
		for slot_value: Variant in raw_slots:
			if not slot_value is String:
				return {}
			var auto_slot := String(slot_value)
			if auto_slot.is_empty() or auto_slot.length() > 32 or auto_slots.has(auto_slot):
				return {}
			auto_slots.append(auto_slot)
		if bool(raw_enabled) and (auto_rarities.is_empty() or auto_slots.is_empty()):
			return {}
		auto_salvage = {
			"enabled": bool(raw_enabled), "rarities": auto_rarities, "slots": auto_slots,
		}
	return {
		"level": level, "xp": xp, "xp_next": xp_next, "attack": attack,
		"defense": defense, "max_hp": max_hp, "max_mp": max_mp, "equipped": equipped,
		"equipment": equipment, "appearance": appearance, "bag": bag, "currencies": currencies,
		"bag_capacity": bag_capacity, "stats": stats, "breakdown": breakdown,
		"skills": learned_skills, "skill_points": skill_points, "quickbar": quickbar,
		"titles": titles, "title": title, "talents": talents,
		"talent_points": talent_points, "talent_points_total": talent_points_total,
		"fashion": fashion, "fashion_show": fashion_show, "guild": guild,
		"pk_mode": pk_mode, "pk_value": pk_value, "artifact": artifact, "toggles": toggles,
		"body": body, "waypoints": growth_waypoints, "town_bind": town_bind,
		"consumable_bar": consumable_bar, "hunt": hunt, "auto_salvage": auto_salvage,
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
	var title := ""
	if growth.has("title"):
		var raw_title: Variant = growth.get("title")
		if not raw_title is String or String(raw_title).length() > 64:
			return {}
		title = String(raw_title)
	var guild := ""
	if growth.has("guild"):
		var raw_guild: Variant = growth.get("guild")
		if not raw_guild is String or String(raw_guild).length() > 64:
			return {}
		guild = String(raw_guild)
	var pk_mode := "peace"
	if growth.has("pk_mode"):
		var raw_pk_mode: Variant = growth.get("pk_mode")
		if not raw_pk_mode is String or not (String(raw_pk_mode) in ["peace", "free"]):
			return {}
		pk_mode = String(raw_pk_mode)
	var body := "male"
	if growth.has("body"):
		var raw_body: Variant = growth.get("body")
		if not raw_body is String or not (String(raw_body) in ["male", "female"]):
			return {}
		body = String(raw_body)
	return {"level": level, "item": item, "gear": gear, "title": title, "guild": guild, "pk_mode": pk_mode, "body": body}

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
	_pending_character.clear()
	_inflight_ops.clear()
	_pending_skill = ""
	_pending_moonlight = false
	_pending_interact = ""
	_pending_portal = ""
	_pending_duel = ""
	_duel_pending = false
	_pending_auto_set = false
	_pending_hunt_target_set = false
	_pending_hunt_target = ""
	_pending_nav.clear()
	nav_goal = {}
	transfer_notice = {}
	transfer_arrival_pending = false
	pending_travel = {}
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
	self_mp = 0
	self_max_mp = 0
	self_skill_cds = {}
	self_buffs = []
	self_artifact_cd = 0
	quest = {}
	bulletin = {"announcements": [], "events": []}
	self_nav = {}
	self_travel_cd = 0
	waypoints.clear()
	town_bind = ""
	nav_path = {}
	nav_path_seq = 0
	_pending_nav.clear()
	ack_action_seq = 0
	_attack_sent_held = false
	_attack_tap = false
	_pending_inventory.clear()
	_pending_character.clear()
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


func _parse_nav_path(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var packet: Dictionary = raw
	if String(packet.get("type", "")) != "nav_path":
		return {}
	var seq_value: Variant = packet.get("seq", 0)
	if not seq_value is int and not seq_value is float:
		return {}
	var seq := int(seq_value)
	if seq < 1:
		return {}
	var map_value: Variant = packet.get("map_id", "")
	var target_value: Variant = packet.get("target_map", "")
	if not map_value is String or String(map_value).is_empty() or String(map_value).length() > 64:
		return {}
	if not target_value is String or String(target_value).length() > 64:
		return {}
	if not String(target_value).is_empty() and not _valid_identifier(String(target_value)):
		return {}
	var x_value: Variant = packet.get("x", NAN)
	var z_value: Variant = packet.get("z", NAN)
	if (not x_value is int and not x_value is float) or (not z_value is int and not z_value is float):
		return {}
	var x := float(x_value)
	var z := float(z_value)
	if not is_finite(x) or not is_finite(z) or absf(x) > 1000.0 or absf(z) > 1000.0:
		return {}
	var raw_path: Variant = packet.get("path", [])
	if not raw_path is Array or (raw_path as Array).size() > 512:
		return {}
	var path: Array[Vector2] = []
	for entry: Variant in raw_path:
		if not entry is Array or (entry as Array).size() != 2:
			return {}
		var point_x: Variant = (entry as Array)[0]
		var point_z: Variant = (entry as Array)[1]
		if (not point_x is int and not point_x is float) or (not point_z is int and not point_z is float):
			return {}
		var px := float(point_x)
		var pz := float(point_z)
		if not is_finite(px) or not is_finite(pz) or absf(px) > 1000.0 or absf(pz) > 1000.0:
			return {}
		path.append(Vector2(px, pz))
	var raw_route: Variant = packet.get("route", [])
	if not raw_route is Array or (raw_route as Array).size() > 16:
		return {}
	var route: Array[Dictionary] = []
	for entry: Variant in raw_route:
		if not entry is Dictionary:
			return {}
		var hop: Dictionary = entry
		var hop_map: Variant = hop.get("map", "")
		var hop_portal: Variant = hop.get("portal", "")
		var hop_target: Variant = hop.get("target_map", "")
		if not hop_map is String or not hop_portal is String or not hop_target is String:
			return {}
		if String(hop_map).is_empty() or String(hop_map).length() > 64 or not _valid_identifier(String(hop_map)):
			return {}
		if String(hop_portal).is_empty() or String(hop_portal).length() > 64 or not _valid_identifier(String(hop_portal)):
			return {}
		if String(hop_target).is_empty() or String(hop_target).length() > 64 or not _valid_identifier(String(hop_target)):
			return {}
		route.append({"map": String(hop_map), "portal": String(hop_portal), "target_map": String(hop_target)})
	var reason_value: Variant = packet.get("reason", "")
	if not reason_value is String or String(reason_value).length() > 16:
		return {}
	return {
		"seq": seq, "map_id": String(map_value), "target_map": String(target_value),
		"x": x, "z": z, "path": path, "route": route, "reason": String(reason_value),
	}


func _parse_int_map_strict(raw: Variant, allowed: Array, max_size: int, min_value: int, max_value: int) -> Variant:
	if not raw is Dictionary or (raw as Dictionary).size() > max_size:
		return null
	var out: Dictionary = {}
	for key: Variant in (raw as Dictionary).keys():
		if not key is String:
			return null
		var key_text := String(key)
		if key_text.is_empty() or key_text.length() > 64:
			return null
		if not allowed.is_empty() and not allowed.has(key_text):
			return null
		var value: Variant = (raw as Dictionary)[key]
		if not value is int and not value is float:
			return null
		var ivalue := int(value)
		if ivalue < min_value or ivalue > max_value:
			return null
		out[key_text] = ivalue
	return out


func _parse_string_map_strict(raw: Variant, allowed: Array, max_size: int, max_length: int, allow_empty: bool) -> Variant:
	if not raw is Dictionary or (raw as Dictionary).size() > max_size:
		return null
	var out: Dictionary = {}
	for key: Variant in (raw as Dictionary).keys():
		if not key is String:
			return null
		var key_text := String(key)
		if key_text.is_empty() or key_text.length() > 64:
			return null
		if not allowed.is_empty() and not allowed.has(key_text):
			return null
		var value: Variant = (raw as Dictionary)[key]
		if not value is String:
			return null
		var text := String(value)
		if (not allow_empty and text.is_empty()) or text.length() > max_length:
			return null
		out[key_text] = text
	return out


func _parse_string_array_strict(raw: Variant, max_size: int, max_length: int, allow_empty: bool) -> Variant:
	if not raw is Array or (raw as Array).size() > max_size:
		return null
	var out: Array[String] = []
	for entry: Variant in raw:
		if not entry is String:
			return null
		var text := String(entry)
		if (not allow_empty and text.is_empty()) or text.length() > max_length:
			return null
		out.append(text)
	return out
