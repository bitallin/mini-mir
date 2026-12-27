# Warrior combat kit end-to-end smoke driven through the shipped Godot client:
# learn all eight new warrior skills through the character panel, toggle 战意 on
# the quickbar, verify cast/hit/VFX samples for 半月弯刀, 刺杀剑术, 野蛮冲撞,
# 烈火剑法 (imbue + detonation + splash), 开天斩 (破甲), 逐日剑法 (日灼) and
# 攻杀剑术 procs against real Embermoon Wilds monsters, then persist and resume.

extends SceneTree

# Character panel end-to-end smoke driven through the shipped Godot client:
# quartermaster supply kit acquisition, 3D exterior preview, paper-doll slot
# targeting, detail/compare, equip/unequip, stat recomputation, affix rolls,
# level gate, discard confirmation, world gear exterior and reconnect
# persistence. Captures real screenshots and frame/draw-call metrics.

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")
const AZIMUTH_DEG := 35.0
const MAP_CITY := "map.embermoon_city"
const NPC_QUARTERMASTER := "npc.quartermaster_bran"
const WAIT_MS := 20000
const BASE_ATTACK := 60
const BASE_MAX_HP := 120
const ATTACK_PER_LEVEL := 8
const MAX_HP_PER_LEVEL := 20


class FrameSampler extends Node:
	var enabled := false
	var samples: Array[float] = []
	var limit := 30000
	var peak_draw_calls := 0
	var peak_primitives := 0
	var peak_objects := 0
	var _counter := 0

	func _process(delta: float) -> void:
		if not enabled:
			return
		if samples.size() < limit:
			samples.append(delta)
		_counter += 1
		if _counter % 2 == 0:
			peak_draw_calls = maxi(peak_draw_calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			peak_primitives = maxi(peak_primitives, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
			peak_objects = maxi(peak_objects, int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))

	func reset() -> void:
		samples.clear()
		peak_draw_calls = 0
		peak_primitives = 0
		peak_objects = 0
		_counter = 0


var server_url := ""
var username := ""
var password := ""
var character_name := ""
var report_dir := ""
var shots_dir := ""
var result_path := ""
var phase := "initial"

var entry: RealmEntry
var world: OnlineWorld
var link: WorldConnection
var stage: Node3D
var hud: Control
var self_id := ""
var sampler: FrameSampler

var errors: Array[String] = []
var notes: Dictionary = {}
var _events: Array[Dictionary] = []
var _seen_events: Dictionary = {}
var _touch_serial := 200
var _stick_index := -1
var _stick_center := Vector2.ZERO
var _stick_last := Vector2.ZERO
var _stick_represses := 0


func _initialize() -> void:
	await process_frame
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--server-url="):
			server_url = option.trim_prefix("--server-url=")
		elif option.begins_with("--username="):
			username = option.trim_prefix("--username=")
		elif option.begins_with("--password="):
			password = option.trim_prefix("--password=")
		elif option.begins_with("--character="):
			character_name = option.trim_prefix("--character=")
		elif option.begins_with("--dir="):
			report_dir = option.trim_prefix("--dir=")
		elif option.begins_with("--shots-dir="):
			shots_dir = option.trim_prefix("--shots-dir=")
		elif option.begins_with("--result="):
			result_path = option.trim_prefix("--result=")
		elif option.begins_with("--phase="):
			phase = option.trim_prefix("--phase=")
	if server_url.is_empty() or report_dir.is_empty() or shots_dir.is_empty():
		_fail("missing --server-url, --dir or --shots-dir")
		_finish()
		return
	DirAccess.make_dir_recursive_absolute(shots_dir)
	sampler = FrameSampler.new()
	sampler.enabled = true
	root.add_child(sampler)
	await _run()
	_finish()


func _finish() -> void:
	_stick_end()
	var result := {
		"result": "pass" if errors.is_empty() else "fail",
		"errors": errors,
		"notes": notes,
		"renderer": {
			"method": RenderingServer.get_current_rendering_method(),
			"driver": RenderingServer.get_current_rendering_driver_name(),
			"adapter": RenderingServer.get_video_adapter_name(),
			"viewport": [root.get_visible_rect().size.x, root.get_visible_rect().size.y],
		},
	}
	if not result_path.is_empty():
		var file := FileAccess.open(result_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(result, "  ") + "\n")
			file.close()
	if not report_dir.is_empty():
		_write(phase + "_receipt", result)
	if errors.is_empty():
		print("PASS warrior smoke " + phase)
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


func _fail(message: String) -> void:
	errors.append(message)
	push_error(message)


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_fail(message)
	return condition


func _wait(condition: Callable, detail: String, timeout_ms := WAIT_MS) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await process_frame
	_fail(detail)
	return false


func _sleep_ms(duration_ms: int) -> void:
	var deadline := Time.get_ticks_msec() + duration_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame


func _wait_until(condition: Callable, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await process_frame
	return bool(condition.call())


func _on_snapshot_events() -> void:
	var instance_id := link.instance_id
	for event in link.events:
		var key := "%s:%d" % [instance_id, int(event.get("seq", 0))]
		if _seen_events.has(key):
			continue
		_seen_events[key] = true
		var copy: Dictionary = event.duplicate(true)
		copy["arrival_ms"] = Time.get_ticks_msec()
		copy["instance"] = instance_id
		_events.append(copy)


func _find_event(kind: String, from_index: int, source := "", target := "", extra_key := "",
		extra_value: Variant = null) -> Dictionary:
	for index in range(from_index, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) != kind:
			continue
		if not source.is_empty() and String(event.get("source", "")) != source:
			continue
		if not target.is_empty() and String(event.get("target", "")) != target:
			continue
		if not extra_key.is_empty() and event.get(extra_key) != extra_value:
			continue
		return event
	return {}


func _wait_event(kind: String, from_index: int, source := "", target := "", extra_key := "",
		extra_value: Variant = null, timeout_ms := 3000) -> Dictionary:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		var found := _find_event(kind, from_index, source, target, extra_key, extra_value)
		if not found.is_empty():
			return found
		await process_frame
	return _find_event(kind, from_index, source, target, extra_key, extra_value)


func _open_entry() -> void:
	entry = REALM_ENTRY.instantiate() as RealmEntry
	root.add_child(entry)
	current_scene = entry
	await process_frame
	entry.server_url.text = server_url
	entry.username.text = username
	entry.password.text = password


func _has_character() -> bool:
	if entry.busy:
		return false
	for item in entry.characters:
		if item is Dictionary and String(item.get("name", "")) == character_name:
			return true
	return false


func _select_character_button(label_text: String) -> void:
	for child in entry.character_list.get_children():
		if child is Button and (label_text.is_empty() or label_text in (child as Button).text):
			var button := child as Button
			button.button_pressed = true
			button.pressed.emit()
			return
	if entry.character_list.get_child_count() > 0 and entry.character_list.get_child(0) is Button:
		var first := entry.character_list.get_child(0) as Button
		first.button_pressed = true
		first.pressed.emit()


func _ready_for_map(map_id: String) -> bool:
	if world == null or link == null:
		return false
	var active := world.combat_stage()
	if active == null or link.state != WorldConnection.State.ONLINE:
		return false
	if link.map_id != map_id or String(active.get("map_id")) != map_id:
		return false
	var active_hud: Variant = active.get("hud")
	if active_hud == null:
		return false
	var active_players: Variant = active.get("players")
	return bool(active.get("online")) and active_players is Dictionary \
		and (active_players as Dictionary).has(link.self_id) \
		and (active_hud as Control).get("has_self") == true


func _bind_stage() -> bool:
	var active := world.combat_stage()
	if active == null:
		return false
	var active_hud: Variant = active.get("hud")
	if active_hud == null:
		return false
	stage = active
	hud = active_hud as Control
	self_id = link.self_id
	return true


func _enter_and_wait_world() -> bool:
	await _open_entry()
	if phase == "resume":
		entry.login_button.pressed.emit()
	else:
		entry.register_button.pressed.emit()
	if not await _wait(func() -> bool:
		return not entry.busy and (entry.character_panel.visible or not entry.message_label.text.is_empty())
	, "authentication did not finish", 15000):
		return false
	if not entry.character_panel.visible:
		_fail("authentication failed: " + entry.message_label.text)
		return false
	if phase != "resume":
		entry.character_name_input.text = character_name
		entry.create_button.pressed.emit()
		if not await _wait(_has_character, "character was not created: " + entry.message_label.text, 15000):
			return false
	else:
		if not await _wait(_has_character, "resumed character missing: " + entry.message_label.text, 15000):
			return false
	_select_character_button(character_name)
	await process_frame
	entry.enter_button.pressed.emit()
	if not await _wait(func() -> bool:
		var node := root.get_node_or_null("OnlineWorld")
		return node is OnlineWorld
	, "entry did not open the online world", 15000):
		return false
	world = root.get_node_or_null("OnlineWorld") as OnlineWorld
	link = world.connection
	link.snapshot_received.connect(_on_snapshot_events)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_CITY), "world stage did not become ready", 25000):
		_fail("reject=%s state=%d map=%s" % [link.rejection_code, link.state, link.map_id])
		return false
	if not _bind_stage():
		_fail("stage or HUD missing after world entry")
		return false
	return true


func _self_state() -> Dictionary:
	return link.combat_players.get(self_id, {})


func _self_pos() -> Vector2:
	return link.positions.get(self_id, Vector2.INF)


func _self_alive() -> bool:
	return bool(_self_state().get("alive", true))


func _self_growth() -> Dictionary:
	var growth: Variant = _self_state().get("growth", {})
	return growth if growth is Dictionary else {}


func _bag_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry_item in _self_growth().get("bag", []):
		if entry_item is Dictionary:
			out.append(entry_item)
	return out


func _bag() -> Control:
	return hud.get("_bag") as Control


func _entry_by_id(instance_id: String) -> Dictionary:
	for entry_item in _bag_items():
		if String(entry_item.get("id", "")) == instance_id:
			return entry_item
	return {}


func _bag_index_of_instance(instance_id: String) -> int:
	var items := _bag_items()
	for index in items.size():
		if String(items[index].get("id", "")) == instance_id:
			return index
	return -1


func _bag_index_of_item(item_id: String) -> int:
	var items := _bag_items()
	for index in items.size():
		if String(items[index].get("item", "")) == item_id:
			return index
	return -1


func _tap_instance(bag: Control, panel_rects: Dictionary, instance_id: String) -> void:
	var cell := int(bag.call("_cell_of_entry", instance_id))
	if cell < 0:
		_fail("instance %s is not visible on the current bag page" % instance_id)
		return
	_tap_rect((panel_rects["slots"] as Array)[cell])


func _item_def(item_id: String) -> Dictionary:
	var raw: Variant = hud.get("growth_items")
	if not raw is Dictionary:
		return {}
	var definition: Variant = (raw as Dictionary).get(item_id, {})
	return definition if definition is Dictionary else {}


func _equipment() -> Dictionary:
	var raw: Variant = _self_growth().get("equipment", {})
	return raw if raw is Dictionary else {}


func _enhance_gain(base: int) -> int:
	if base <= 0:
		return 0
	var bag := _bag()
	var rules: Dictionary = {}
	if bag != null and bag.get("rules_enhance") is Dictionary:
		rules = bag.get("rules_enhance")
	var percent := int(rules.get("percent_per_level", 8))
	var min_gain := int(rules.get("min_gain", 1))
	var step := int(floor(float(base * percent) / 100.0 + 0.5))
	return maxi(min_gain, step)


func _entry_contributions(entry_item: Dictionary, definition: Dictionary) -> Array[int]:
	var enhance := int(entry_item.get("enhance", 0))
	var attack := int(definition.get("attack_bonus", 0))
	var defense := int(definition.get("defense_bonus", 0))
	var max_hp := int(definition.get("max_hp_bonus", 0))
	if enhance > 0:
		if attack > 0:
			attack += _enhance_gain(int(definition.get("attack_bonus", 0))) * enhance
		if defense > 0:
			defense += _enhance_gain(int(definition.get("defense_bonus", 0))) * enhance
		if max_hp > 0:
			max_hp += _enhance_gain(int(definition.get("max_hp_bonus", 0))) * enhance
	var affixes: Variant = entry_item.get("affixes", [])
	if affixes is Array:
		for affix in affixes:
			if not affix is Dictionary:
				continue
			var stat := String((affix as Dictionary).get("stat", ""))
			var value := int((affix as Dictionary).get("value", 0))
			if stat == "attack":
				attack += value
			elif stat == "defense":
				defense += value
			elif stat == "max_hp":
				max_hp += value
	return [attack, defense, max_hp]


func _set_bonus_totals(equipment: Dictionary, items: Array) -> Array[int]:
	var bag := _bag()
	var rules_sets: Dictionary = {}
	if bag != null and bag.get("rules_sets") is Dictionary:
		rules_sets = bag.get("rules_sets")
	var counts: Dictionary = {}
	for slot in equipment.keys():
		var instance := String(equipment[slot])
		var found := {}
		for entry_item in items:
			if entry_item is Dictionary and String((entry_item as Dictionary).get("id", "")) == instance:
				found = entry_item
				break
		if found.is_empty():
			continue
		var definition := _item_def(String(found.get("item", "")))
		var set_id := String(definition.get("set_id", ""))
		if not set_id.is_empty():
			var pieces: Dictionary = counts.get(set_id, {})
			pieces[String(definition.get("id", found.get("item", "")))] = true
			counts[set_id] = pieces
	var totals: Array[int] = [0, 0, 0]
	for set_id: Variant in counts.keys():
		var rule: Variant = rules_sets.get(set_id, {})
		if not rule is Dictionary:
			continue
		var bonuses: Variant = (rule as Dictionary).get("bonuses", [])
		if not bonuses is Array:
			continue
		for bonus: Variant in bonuses:
			if not bonus is Dictionary:
				continue
			var pieces_map: Dictionary = counts[set_id] if counts[set_id] is Dictionary else {}
			if pieces_map.size() >= int((bonus as Dictionary).get("pieces", 0)):
				totals[0] += int((bonus as Dictionary).get("attack", 0))
				totals[1] += int((bonus as Dictionary).get("defense", 0))
				totals[2] += int((bonus as Dictionary).get("max_hp", 0))
	return totals


func _expected_stats() -> Dictionary:
	var growth := _self_growth()
	var level := int(growth.get("level", 1))
	var attack := BASE_ATTACK + (level - 1) * ATTACK_PER_LEVEL
	var max_hp := BASE_MAX_HP + (level - 1) * MAX_HP_PER_LEVEL
	var defense := 0
	var equipment := _equipment()
	var items := _bag_items()
	for slot in equipment.keys():
		var entry_item := _entry_by_id(String(equipment[slot]))
		if entry_item.is_empty():
			continue
		var definition := _item_def(String(entry_item.get("item", "")))
		var totals := _entry_contributions(entry_item, definition)
		attack += totals[0]
		defense += totals[1]
		max_hp += totals[2]
	var set_totals := _set_bonus_totals(equipment, items)
	attack += set_totals[0]
	defense += set_totals[1]
	max_hp += set_totals[2]
	return {"attack": attack, "defense": defense, "max_hp": max_hp}


func _check_stats_match(label: String) -> void:
	var expected := _expected_stats()
	var growth := _self_growth()
	var state := _self_state()
	_check(int(growth.get("attack", -1)) == int(expected["attack"]),
		"%s attack mismatch: server=%d expected=%d" % [label, int(growth.get("attack", -1)), int(expected["attack"])])
	_check(int(growth.get("defense", -1)) == int(expected["defense"]),
		"%s defense mismatch: server=%d expected=%d" % [label, int(growth.get("defense", -1)), int(expected["defense"])])
	_check(int(growth.get("max_hp", -1)) == int(expected["max_hp"]),
		"%s max_hp mismatch: server=%d expected=%d" % [label, int(growth.get("max_hp", -1)), int(expected["max_hp"])])
	_check(int(state.get("max_hp", -1)) == int(expected["max_hp"]),
		"%s snapshot max_hp mismatch: %d vs %d" % [label, int(state.get("max_hp", -1)), int(expected["max_hp"])])
	_check(int(hud.get("self_attack")) == int(expected["attack"]) \
		and int(hud.get("self_defense")) == int(expected["defense"]),
		"%s HUD stats did not follow: attack=%d defense=%d" % [label, int(hud.get("self_attack")), int(hud.get("self_defense"))])


func _world_actor() -> Node3D:
	if stage == null or not stage.has_method("get"):
		return null
	var players: Variant = stage.get("players")
	if not players is Dictionary:
		return null
	var entry_data: Variant = (players as Dictionary).get(self_id)
	if not entry_data is Dictionary:
		return null
	var actor: Variant = (entry_data as Dictionary).get("actor")
	return actor as Node3D if actor is Node3D else null


func _actor_gear_count(actor: Node3D) -> int:
	if actor == null:
		return 0
	var nodes: Variant = actor.get("gear_nodes")
	return (nodes as Array).size() if nodes is Array else 0


func _actor_gear_signature(actor: Node3D) -> String:
	if actor == null:
		return ""
	return String(actor.get("gear_signature"))


func _preview_actor() -> Node3D:
	var bag := _bag()
	if bag == null:
		return null
	var actor: Variant = bag.get("_preview_actor")
	return actor as Node3D if actor is Node3D else null


func _floater_has(fragment: String) -> bool:
	for entry_item in hud.get("floaters"):
		if entry_item is Dictionary and String(entry_item.get("text", "")).contains(fragment):
			return true
	return false


func _history_has(clip: String) -> bool:
	var audio: Variant = stage.get("audio")
	if audio == null:
		return false
	var history: Variant = audio.get("history")
	return history is Array and (history as Array).has(clip)


func _screen_dir(world_dir: Vector2) -> Vector2:
	var azimuth := deg_to_rad(AZIMUTH_DEG)
	return Vector2(cos(azimuth) * world_dir.x - sin(azimuth) * world_dir.y,
		sin(azimuth) * world_dir.x + cos(azimuth) * world_dir.y)


func _push_touch(index: int, pressed: bool, position: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	event.position = position
	root.push_input(event, true)


func _push_drag(index: int, position: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = position
	root.push_input(event, true)


func _stick_begin() -> void:
	if _stick_index != -1:
		return
	_stick_index = 21
	var rects: Dictionary = hud.layout_rects()
	_stick_center = rects["stick_center"]
	_stick_last = _stick_center
	_push_touch(_stick_index, true, _stick_center)


func _stick_to_world(world_dir: Vector2) -> void:
	if _stick_index == -1:
		_stick_begin()
	if world_dir.length_squared() < 1e-8:
		return
	var direction := _screen_dir(world_dir.normalized())
	_stick_last = _stick_center + direction * 44.0
	_push_drag(_stick_index, _stick_last)


func _stick_end() -> void:
	if _stick_index == -1:
		return
	_push_touch(_stick_index, false, _stick_last)
	_stick_index = -1


func _tap_rect(rect: Rect2) -> void:
	_touch_serial += 1
	var index := _touch_serial
	_push_touch(index, true, rect.get_center())
	_push_touch(index, false, rect.get_center())


func _key_tap(code: int) -> void:
	var press := InputEventKey.new()
	press.keycode = code
	press.physical_keycode = code
	press.pressed = true
	root.push_input(press, true)
	var release := InputEventKey.new()
	release.keycode = code
	release.physical_keycode = code
	release.pressed = false
	root.push_input(release, true)


func _capture(name: String) -> void:
	if not notes.has("shots"):
		notes["shots"] = []
	if name != "15_title_locked_denial" and _bag() != null and _bag().is_open():
		_bag().call("toast_clear")
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null:
		_fail("no viewport image for " + name)
		return
	var path := shots_dir.path_join(name + ".png")
	if image.save_png(path) != OK:
		_fail("could not save " + path)
		return
	(notes["shots"] as Array).append(name)
	(notes["shots"] as Array).sort()
	if not notes.has("draw_calls_by_shot"):
		notes["draw_calls_by_shot"] = {}
	(notes["draw_calls_by_shot"] as Dictionary)[name] = {
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
	}


func _walk_route(points: Array[Vector2], timeout_ms: int, stop: Callable = Callable()) -> String:
	_stick_begin()
	var deadline := Time.get_ticks_msec() + timeout_ms
	var index := 0
	var best_distance := INF
	var progress_check := Time.get_ticks_msec() + 500
	var sidestep_until := 0
	var sidestep_vector := Vector2.ZERO
	var sidestep_attempt := 0
	while index < points.size() and Time.get_ticks_msec() < deadline:
		await process_frame
		if _stick_index != -1 and int(hud.get("_stick_finger")) != _stick_index:
			_stick_index = -1
			_stick_represses += 1
			_stick_begin()
		if not _self_alive():
			_stick_end()
			return "dead"
		if _self_hp() * 100 <= _self_max_hp() * 58:
			await _heal_if_low(70)
		if stop.is_valid() and bool(stop.call()):
			_stick_end()
			await process_frame
			return "stopped"
		var position := _self_pos()
		if not position.is_finite():
			continue
		var diff := points[index] - position
		if diff.length() < 0.34:
			if index >= points.size() - 1:
				_stick_end()
				if stop.is_valid():
					var settle_until := Time.get_ticks_msec() + 1200
					while Time.get_ticks_msec() < settle_until:
						await process_frame
						if bool(stop.call()):
							return "stopped"
				return "arrived"
			index += 1
			best_distance = INF
			progress_check = Time.get_ticks_msec() + 500
			continue
		var now := Time.get_ticks_msec()
		if now >= progress_check:
			var distance := diff.length()
			if distance < best_distance - 0.08:
				best_distance = distance
				sidestep_attempt = 0
				progress_check = now + 500
			else:
				sidestep_attempt += 1
				var side := diff.normalized().rotated(PI * 0.5)
				if sidestep_attempt % 2 == 0:
					side = -side
				sidestep_vector = side
				sidestep_until = now + 1000
				# Give the lateral detour a full second, then a forward probe
				# before deciding it failed; short alternating nudges only
				# oscillate in front of a blocking monster standoff circle.
				progress_check = sidestep_until + 550
		if now < sidestep_until:
			_stick_to_world(sidestep_vector)
		else:
			_stick_to_world(diff)
	_stick_end()
	if stop.is_valid() and bool(stop.call()):
		return "stopped"
	print("route timeout pos=", _self_pos(), " waypoint=", index, "/", points.size(),
		" alive=", _self_alive(), " hp=", _self_hp(), "/", _self_max_hp(), " map=", link.map_id)
	return "timeout"


func _npc_in_range(npc_id: String) -> bool:
	var views: Variant = hud.get("npc_views")
	if not views is Array:
		return false
	for view in views:
		if view is Dictionary and String((view as Dictionary).get("id", "")) == npc_id:
			return bool((view as Dictionary).get("in_range", false))
	return false


func _interact_target_id() -> String:
	var view: Dictionary = hud.call("_interact_npc")
	return String(view.get("id", ""))


func _close_dialogue() -> void:
	if bool(hud.get("dialogue_visible")):
		_key_tap(KEY_E)
		await _sleep_ms(140)
	_check(not bool(hud.get("dialogue_visible")), "dialogue did not close")


func _percentile(values: Array[float], fraction: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var index := clampi(int(floor((sorted.size() - 1) * fraction)), 0, sorted.size() - 1)
	return float(sorted[index])


func _frame_summary() -> Dictionary:
	var samples: Array[float] = sampler.samples
	if samples.is_empty():
		return {"count": 0}
	var total := 0.0
	for value in samples:
		total += value
	var summary := {"count": samples.size()}
	summary["p50_ms"] = snappedf(_percentile(samples, 0.5) * 1000.0, 0.01)
	summary["p95_ms"] = snappedf(_percentile(samples, 0.95) * 1000.0, 0.01)
	summary["p99_ms"] = snappedf(_percentile(samples, 0.99) * 1000.0, 0.01)
	summary["max_ms"] = snappedf(float(samples.max()) * 1000.0, 0.01)
	var average := total / float(samples.size())
	summary["avg_ms"] = snappedf(average * 1000.0, 0.01)
	summary["avg_fps"] = snappedf(1.0 / maxf(average, 0.0001), 0.1)
	summary["peak_draw_calls"] = sampler.peak_draw_calls
	summary["peak_primitives"] = sampler.peak_primitives
	summary["peak_objects"] = sampler.peak_objects
	summary["static_memory_bytes"] = OS.get_static_memory_usage()
	summary["peak_static_memory_bytes"] = OS.get_static_memory_peak_usage()
	summary["video_memory_bytes"] = int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	summary["texture_memory_bytes"] = int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
	return summary


func _write(name: String, data: Dictionary) -> void:
	var target := report_dir.path_join(name + ".json")
	var temporary := target + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		_fail("cannot write receipt " + name)
		return
	file.store_string(JSON.stringify(data, "  ") + "\n")
	file.close()
	DirAccess.rename_absolute(temporary, target)


func _open_panel() -> bool:
	if not hud.bag_open():
		_key_tap(KEY_B)
	await process_frame
	await process_frame
	return hud.bag_open()


func _close_panel() -> bool:
	if hud.bag_open():
		_key_tap(KEY_ESCAPE)
		await _sleep_ms(120)
	return not hud.bag_open()


func _equip_selected(expect_slot: String, expect_item: String, label: String) -> Dictionary:
	var bag := _bag()
	var rects: Dictionary = bag.layout_rects()
	var selected_index := int(bag.get("selected"))
	var selected_instance := ""
	var items := _bag_items()
	if selected_index >= 0 and selected_index < items.size():
		selected_instance = String(items[selected_index].get("id", ""))
	var from_index := _events.size()
	var equip_at := Time.get_ticks_msec()
	_tap_rect(rects["equip"])
	var event := await _wait_event("equip", from_index, self_id, "", "drop", selected_instance, 2500)
	if event.is_empty():
		# Fall back to matching item when the selected instance moved in the bag.
		event = await _wait_event("equip", from_index, self_id, "", "item", expect_item, 2500)
	_check(not event.is_empty(), "%s: equip event missing" % label)
	if not event.is_empty():
		_check(String(event.get("item", "")) == expect_item,
			"%s: equip item mismatch %s" % [label, String(event.get("item", ""))])
		_check(String(event.get("slot", "")) == expect_slot,
			"%s: equip slot mismatch %s (expected %s)" % [label, String(event.get("slot", "")), expect_slot])
		event["latency_ms"] = int(event.get("arrival_ms", 0)) - equip_at
	return event


const MAP_WILDS := "map.embermoon_wilds"
const NPC_HEALER := "npc.healer_sera"
const MAIN_KEYS := ["equipment", "status", "stats", "skills", "growth"]
const GROWTH_KEYS := ["talents", "titles", "fashion", "artifact"]

var _attack_hold_index := -1


func _currency(growth: Dictionary, currency_id: String) -> int:
	var raw: Variant = growth.get("currencies", {})
	if raw is Dictionary:
		return int((raw as Dictionary).get(currency_id, 0))
	return 0


func _self_hp() -> int:
	return int(_self_state().get("hp", 0))


func _self_max_hp() -> int:
	return maxi(1, int(_self_state().get("max_hp", 1)))


func _self_mp() -> int:
	return int(_self_state().get("mp", 0))


func _self_max_mp() -> int:
	return maxi(1, int(_self_state().get("max_mp", 1)))


func _shadow_panel() -> Variant:
	var bag := _bag()
	if bag == null:
		return null
	return bag.get("_character_panel")


func _bag_entry_by_item(item_id: String) -> Dictionary:
	for entry_item in _bag_items():
		if String(entry_item.get("item", "")) == item_id:
			return entry_item
	return {}


func _portal_view(portal_id: String) -> Dictionary:
	var views: Variant = hud.get("portal_views")
	if views is Array:
		for view in views:
			if view is Dictionary and String((view as Dictionary).get("id", "")) == portal_id:
				return view as Dictionary
	return {}


func _portal_in_range(portal_id: String) -> bool:
	return bool(_portal_view(portal_id).get("in_range", false))


func _nearest_monster() -> Dictionary:
	var position := _self_pos()
	if not position.is_finite():
		return {}
	var best := INF
	var found := {}
	for monster in link.monsters.values():
		if not monster is Dictionary:
			continue
		var record := monster as Dictionary
		if int(record.get("hp", 0)) <= 0 or String(record.get("state", "")) == "dead":
			continue
		var spot := Vector2(float(record.get("x", 0.0)), float(record.get("z", 0.0)))
		var distance := spot.distance_to(position)
		if distance < best:
			best = distance
			found = record
	return found


func _nearest_monster_dist() -> float:
	var nearest := _nearest_monster()
	if nearest.is_empty():
		return INF
	var position := _self_pos()
	return Vector2(float(nearest.get("x", 0.0)), float(nearest.get("z", 0.0))).distance_to(position)


func _approach_nearest(stop_distance: float, timeout_ms: int) -> String:
	var deadline := Time.get_ticks_msec() + timeout_ms
	_stick_begin()
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _self_alive():
			_stick_end()
			return "dead"
		var nearest := _nearest_monster()
		if nearest.is_empty():
			_stick_end()
			return "gone"
		var target := Vector2(float(nearest.get("x", 0.0)), float(nearest.get("z", 0.0)))
		var diff := target - _self_pos()
		if diff.length() <= stop_distance:
			_stick_end()
			await process_frame
			return "arrived"
		_stick_to_world(diff)
	_stick_end()
	return "timeout"


func _tap_world_point(point: Vector2) -> void:
	_touch_serial += 1
	var index := _touch_serial
	_push_touch(index, true, point)
	_push_touch(index, false, point)


func _attack_press(index: int) -> void:
	var center: Vector2 = hud.layout_rects()["attack_center"]
	_push_touch(index, true, center)


func _attack_release(index: int) -> void:
	var center: Vector2 = hud.layout_rects()["attack_center"]
	_push_touch(index, false, center)


func _release_attack_hold() -> void:
	if _attack_hold_index != -1:
		_attack_release(_attack_hold_index)
		_attack_hold_index = -1


func _fight_until(from_index: int, deaths_needed: int, timeout_ms: int) -> Array:
	var deaths: Array = []
	_attack_hold_index = 61
	_attack_press(_attack_hold_index)
	_stick_begin()
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		deaths.clear()
		for index in range(from_index, _events.size()):
			var event: Dictionary = _events[index]
			if String(event.get("kind", "")) != "death":
				continue
			var source := String(event.get("source", ""))
			if source.is_empty() or link.positions.has(source) or source == self_id:
				continue
			var seen := false
			for existing in deaths:
				if String((existing as Dictionary).get("source", "")) == source:
					seen = true
					break
			if not seen:
				deaths.append(event)
		if deaths.size() >= deaths_needed:
			break
		if not _self_alive():
			break
		var nearest := _nearest_monster()
		if nearest.is_empty():
			break
		var target := Vector2(float(nearest.get("x", 0.0)), float(nearest.get("z", 0.0)))
		var diff := target - _self_pos()
		if diff.length() > 1.35:
			_stick_to_world(diff)
		else:
			_stick_to_world(Vector2.ZERO)
	_stick_end()
	_release_attack_hold()
	await process_frame
	return deaths


func _reset_panel_view(bag: Control) -> void:
	bag.set("filter_kind", "all")
	bag.set("filter_quality", "all")
	bag.set("filter_slot", "all")
	bag.set("filter_level", "all")
	bag.set("sort_key", "quality")
	bag.set("page", 0)
	bag.call("_refresh_view")


func _select_panel_item(bag: Control, instance_id: String) -> bool:
	if not bag.layout_rects().has("slots") or bag.window.expanded:
		bag.open_panel(bag.self_state)
	var cell := int(bag.call("_cell_of_entry", instance_id))
	if cell < 0:
		bag.call("_reveal_instance", instance_id)
		await process_frame
		cell = int(bag.call("_cell_of_entry", instance_id))
	if cell < 0:
		# Equipped gear is only reachable through its paper-doll slot.
		var equipped_slot := String(bag.call("_equipped_slot_of", instance_id))
		var order := ["weapon", "helmet", "armor", "necklace", "bracelet_1", "bracelet_2",
			"ring_1", "ring_2", "belt", "boots", "medal"]
		var slot_index := order.find(equipped_slot)
		if slot_index < 0:
			_fail("instance %s is not visible in the bag" % instance_id)
			return false
		bag.open_panel(bag.self_state,"basic")
		var slot_rows: Array = bag.layout_rects()["slot_rows"]
		_tap_rect(slot_rows[slot_index] as Rect2)
		await process_frame
		await process_frame
		return String(bag.get("selected_id")) == instance_id
	var slots: Array = bag.layout_rects()["slots"]
	_tap_rect(slots[cell] as Rect2)
	await process_frame
	await process_frame
	return String(bag.get("selected_id")) == instance_id


func _panel_rects() -> Dictionary:
	return _bag().layout_rects()


func _tap_main_tab(key: String) -> bool:
	var index := MAIN_KEYS.find(key)
	if index < 0:
		return false
	if _bag()._character_panel.main_tab=="equipment":
		_bag().open_panel(_bag().self_state,"status")
	var rects := _panel_rects()
	var tabs: Array = rects["main_tabs"]
	_tap_rect(tabs[index] as Rect2)
	await process_frame
	await process_frame
	var panel: Variant = _shadow_panel()
	return panel != null and String(panel.get("main_tab")) == key


func _tap_growth_tab(key: String) -> bool:
	var index := GROWTH_KEYS.find(key)
	if index < 0:
		return false
	var rects := _panel_rects()
	var tabs: Array = rects["growth_tabs"]
	_tap_rect(tabs[index] as Rect2)
	await process_frame
	await process_frame
	var panel: Variant = _shadow_panel()
	return panel != null and String(panel.get("growth_subtab")) == key


func _entry_rect(entries: Array, field: String, value: String) -> Rect2:
	for entry in entries:
		if entry is Dictionary and String((entry as Dictionary).get(field, "")) == value:
			return (entry as Dictionary)["rect"] as Rect2
	return Rect2()


func _skill_index(bag: Control, skill_id: String) -> int:
	var panel: Variant = _shadow_panel()
	if panel == null:
		return -1
	var ids: Array = panel.call("_skill_ids", bag)
	for index in ids.size():
		if String(ids[index]) == skill_id:
			return index
	return -1


func _stat_group_index(bag: Control, group_key: String) -> int:
	var catalog: Dictionary = bag.get("character_catalog")
	var groups: Array = catalog.get("groups", [])
	for index in groups.size():
		if groups[index] is Dictionary and String((groups[index] as Dictionary).get("key", "")) == group_key:
			return index
	return -1


func _stat_row_index(bag: Control, group_key: String, stat_key: String) -> int:
	var catalog: Dictionary = bag.get("character_catalog")
	var stats_raw: Array = catalog.get("stats", [])
	var row := 0
	for entry in stats_raw:
		if not entry is Dictionary:
			continue
		if String((entry as Dictionary).get("group", "")) != group_key:
			continue
		if String((entry as Dictionary).get("key", "")) == stat_key:
			return row
		row += 1
	return -1


func _check_stats_consistent(label: String) -> bool:
	var growth := _self_growth()
	var stats_raw: Variant = growth.get("stats", {})
	if not stats_raw is Dictionary or (stats_raw as Dictionary).is_empty():
		_fail("%s: growth stats missing" % label)
		return false
	var stats: Dictionary = stats_raw
	for key in ["attack", "defense", "max_hp", "max_mp"]:
		if int(stats.get(key, 0)) != int(growth.get(key, 0)):
			_fail("%s: stats.%s=%d differs from growth.%s=%d" % [label, key, int(stats.get(key, 0)), key, int(growth.get(key, 0))])
			return false
	if int(growth.get("defense", 0)) != int(stats.get("defense", 0)):
		_fail("%s: defense mirror mismatch" % label)
		return false
	var breakdown_raw: Variant = growth.get("breakdown", {})
	if not breakdown_raw is Dictionary:
		_fail("%s: breakdown missing" % label)
		return false
	var breakdown: Dictionary = breakdown_raw
	var keys := ["attack", "max_hp", "max_mp", "defense", "crit_damage", "mana_regen", "damage_reduction",
		"damage_bonus", "break_power", "poise", "frost_resist", "shadow_resist", "fire_resist", "fire_damage",
		"frost_damage", "shadow_damage", "life_steal", "move_speed", "attack_speed",
		"cooldown_reduction", "crit_rate", "moonlight_max", "moonlight_gain", "moonlight_power"]
	for key in keys:
		var sources: Variant = breakdown.get(key, {})
		if not sources is Dictionary:
			continue
		var total := 0
		for source_key: Variant in (sources as Dictionary).keys():
			total += int((sources as Dictionary)[source_key])
		if total != int(stats.get(key, 0)):
			# Negative totals clamp at zero for most stats (e.g. 战意 damage_reduction -5 with no bonus).
			if total < 0 and int(stats.get(key, 0)) == 0:
				continue
			_fail("%s: breakdown %s total=%d but stats=%d (%s)" % [label, key, total, int(stats.get(key, 0)), str(sources)])
			return false
	var defense := int(stats.get("defense", 0))
	var expected_reduction := int(round(100.0 * float(defense) / float(100 + maxi(0, defense))))
	if int(stats.get("defense_reduction", 0)) != expected_reduction:
		_fail("%s: defense_reduction=%d expected %d" % [label, int(stats.get("defense_reduction", 0)), expected_reduction])
		return false
	return true


func _buff_ids() -> Array:
	var out: Array = []
	var raw: Variant = _self_state().get("buffs", [])
	if raw is Array:
		for entry in raw:
			if entry is Dictionary:
				out.append(String((entry as Dictionary).get("id", "")))
	return out


func _wait_growth(condition: Callable, detail: String, timeout_ms := 3000) -> bool:
	return await _wait(condition, detail, timeout_ms)


func _skill_level(skill_id: String) -> int:
	var raw: Variant = _self_growth().get("skills", {})
	if raw is Dictionary:
		return int((raw as Dictionary).get(skill_id, 0))
	return 0


func _event_log(from_index: int, kinds: Array) -> Array:
	var out: Array = []
	for index in range(from_index, _events.size()):
		var event: Dictionary = _events[index]
		if kinds.has(String(event.get("kind", ""))):
			out.append(event.duplicate(true))
	return out




# --- warrior kit scenario helpers --------------------------------------------

var _audio_seen: Dictionary = {}


func _record_audio() -> void:
	if stage == null or not stage.has_method("get"):
		return
	var audio: Variant = stage.get("audio")
	if audio == null:
		return
	var history: Variant = audio.get("history")
	if history is Array:
		for clip in history:
			_audio_seen[String(clip)] = true


func _heal_if_low(threshold_percent := 70) -> bool:
	if not _self_alive():
		return false
	var hp := _self_hp()
	var max_hp := _self_max_hp()
	if hp * 100 > max_hp * threshold_percent:
		return false
	var missing := max_hp - hp
	var first := "item.greater_potion" if missing > 68 else "item.health_potion"
	var second := "item.health_potion" if first == "item.greater_potion" else "item.greater_potion"
	var potion := _bag_entry_by_item(first)
	if potion.is_empty() or int(potion.get("count", 1)) <= 0:
		potion = _bag_entry_by_item(second)
	if potion.is_empty() or int(potion.get("count", 1)) <= 0:
		return false
	link.request_use(String(potion.get("id", "")))
	await _sleep_ms(420)
	return true


func _living_monsters() -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	for key: Variant in link.monsters.keys():
		var raw: Variant = link.monsters[key]
		if not raw is Dictionary:
			continue
		var record: Dictionary = raw
		if int(record.get("hp", 0)) <= 0 or String(record.get("state", "")) == "dead":
			continue
		records.append(record)
	return records


func _find_template(template: String, max_dist: float, min_hp := 0) -> Dictionary:
	var position := _self_pos()
	var best := {}
	var best_distance := INF
	for record in _living_monsters():
		if String(record.get("template", "")) != template:
			continue
		if int(record.get("hp", 0)) < min_hp:
			continue
		var spot := Vector2(float(record.get("x", 0.0)), float(record.get("z", 0.0)))
		var distance := spot.distance_to(position)
		if distance > max_dist:
			continue
		if distance < best_distance:
			best_distance = distance
			best = record
	return best


func _monster_by_id(monster_id: String) -> Dictionary:
	var raw: Variant = link.monsters.get(monster_id, {})
	return raw if raw is Dictionary else {}


func _escape_dash(direction: Vector2) -> bool:
	if direction.length_squared() < 0.001 or not _self_alive():
		return false
	var definition: Dictionary = hud.call("_skill_definition", "skill.wild_charge")
	if definition.is_empty() or _skill_level("skill.wild_charge") < 1:
		return false
	var state := _self_state()
	if int(state.get("swing", 0)) != 0:
		return false
	var cds: Variant = state.get("skill_cds", {})
	if cds is Dictionary and int((cds as Dictionary).get("skill.wild_charge", 0)) > 0:
		return false
	if _self_mp() < int(definition.get("mana_cost", 0)):
		return false
	_stick_begin()
	_stick_to_world(direction)
	await _sleep_ms(160)
	_stick_end()
	await process_frame
	var from_index := _events.size()
	if not link.request_skill("skill.wild_charge"):
		return false
	var swing := await _wait_event("skill_swing", from_index, self_id, "", "skill", "skill.wild_charge", 1500)
	return not swing.is_empty()


func _acquire_target(max_dist: float, min_dist := 0.0, template := "", min_hp := 0, timeout_ms := 9000) -> Dictionary:
	var deadline := Time.get_ticks_msec() + timeout_ms
	_stick_begin()
	var chosen := {}
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _self_alive():
			break
		if _self_hp() * 100 <= _self_max_hp() * 60:
			await _heal_if_low(70)
		var target := _nearest_monster()
		if not template.is_empty():
			target = _find_template(template, 30.0, min_hp)
		if target.is_empty():
			_stick_to_world(Vector2.ZERO)
			if template.is_empty():
				await _sleep_ms(80)
			continue
		var position := _self_pos()
		var target_pos := Vector2(float(target.get("x", 0.0)), float(target.get("z", 0.0)))
		var diff := target_pos - position
		var distance := diff.length()
		if distance > max_dist:
			_stick_to_world(diff)
		elif min_dist > 0.0 and distance < min_dist and distance > 0.05:
			_stick_to_world(-diff.normalized())
		else:
			chosen = target
			break
	_stick_end()
	if chosen.is_empty():
		return {}
	var target_id := String(chosen.get("id", ""))
	link.request_target(target_id)
	await _wait_until(func() -> bool: return String(_self_state().get("target", "")) == target_id, 1500)
	var fresh := _monster_by_id(target_id)
	return fresh if not fresh.is_empty() else chosen


func _acquire_cluster_target(max_dist: float) -> Dictionary:
	var position := _self_pos()
	var records := _living_monsters()
	var best := {}
	var best_distance := INF
	for candidate in records:
		var spot := Vector2(float(candidate.get("x", 0.0)), float(candidate.get("z", 0.0)))
		var distance := spot.distance_to(position)
		if distance > max_dist:
			continue
		var has_neighbor := false
		for other in records:
			if other == candidate:
				continue
			var other_pos := Vector2(float(other.get("x", 0.0)), float(other.get("z", 0.0)))
			if spot.distance_to(other_pos) <= 1.75:
				has_neighbor = true
				break
		if has_neighbor and distance < best_distance:
			best_distance = distance
			best = candidate
	if best.is_empty() or best_distance > 2.5:
		return await _acquire_target(max_dist)
	var target_id := String(best.get("id", ""))
	link.request_target(target_id)
	await _wait_until(func() -> bool: return String(_self_state().get("target", "")) == target_id, 1500)
	var fresh := _monster_by_id(target_id)
	return fresh if not fresh.is_empty() else best


func _acquire_cluster_near(anchor: Vector2, max_dist: float, template: String, timeout_ms := 18000) -> Dictionary:
	var deadline := Time.get_ticks_msec() + timeout_ms
	_stick_begin()
	var chosen := {}
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _self_alive():
			break
		if _self_hp() * 100 <= _self_max_hp() * 70:
			await _heal_if_low()
		var position := _self_pos()
		var to_anchor := anchor - position
		if to_anchor.length() > 1.2:
			_stick_to_world(to_anchor)
		else:
			_stick_to_world(Vector2.ZERO)
		var records: Array[Dictionary] = []
		for record in _living_monsters():
			if String(record.get("template", "")) != template:
				continue
			var spot := Vector2(float(record.get("x", 0.0)), float(record.get("z", 0.0)))
			if spot.distance_to(anchor) > 6.5:
				continue
			records.append(record)
		var best := {}
		var best_distance := INF
		for candidate in records:
			var spot := Vector2(float(candidate.get("x", 0.0)), float(candidate.get("z", 0.0)))
			var distance := spot.distance_to(position)
			if distance > max_dist:
				continue
			var has_neighbor := false
			for other in records:
				if other == candidate:
					continue
				var other_pos := Vector2(float(other.get("x", 0.0)), float(other.get("z", 0.0)))
				if spot.distance_to(other_pos) <= 1.75:
					has_neighbor = true
					break
			if has_neighbor and distance < best_distance:
				best_distance = distance
				best = candidate
		if not best.is_empty():
			chosen = best
			break
		await _sleep_ms(50)
	_stick_end()
	if chosen.is_empty():
		return {}
	var target_id := String(chosen.get("id", ""))
	link.request_target(target_id)
	await _wait_until(func() -> bool: return String(_self_state().get("target", "")) == target_id, 1500)
	var fresh := _monster_by_id(target_id)
	return fresh if not fresh.is_empty() else chosen


func _acquire_surviving_barkkin(percent: int, min_dist := 1.4, max_dist := 3.0) -> Dictionary:
	var attack := int(_self_growth().get("attack", 0))
	var need := int(attack * percent / 100) + 1
	var target := _find_template("monster.barkkin", 8.5, need)
	if target.is_empty():
		# The ash-ridge barkkin home is (-17.25, -11.25). Wait at (-12.7, -6.4):
		# 6.65 m away, inside the 8 m interest radius (so the fixed respawn
		# arrives in the snapshot), 5.6 m from the nearest ash-ridge hound home
		# (> 4.2 m aggro) and ~10 m from the ash-road pack (> 8.8 m leash +
		# attack range), so standing here does not pull aggro.
		var route: Array[Vector2] = [Vector2(-12.7, -6.4)]
		await _walk_route(route, 14000, func() -> bool:
			return not _find_template("monster.barkkin", 8.5, need).is_empty())
		var deadline := Time.get_ticks_msec() + 26000
		var watch := Vector2(-12.7, -6.4)
		_stick_begin()
		while Time.get_ticks_msec() < deadline:
			await process_frame
			if not _self_alive():
				break
			if _self_hp() * 100 <= _self_max_hp() * 70:
				if await _heal_if_low(75):
					continue
			var to_watch := watch - _self_pos()
			if to_watch.length() > 0.5:
				_stick_to_world(to_watch)
			else:
				_stick_to_world(Vector2.ZERO)
			target = _find_template("monster.barkkin", 8.5, need)
			if not target.is_empty():
				break
		_stick_end()
	if target.is_empty():
		return {}
	# Approach the ash-ridge barkkin from due north (z+): the two hound homes
	# sit south and east of it, so a 3.0 m northern stand-off stays outside
	# both 4.2 m aggro radii and only pulls the barkkin itself.
	var bark_x := float(target.get("x", -17.25))
	var bark_z := float(target.get("z", -11.25))
	var approach: Array[Vector2] = [
		Vector2(bark_x, bark_z + 4.7), Vector2(bark_x, bark_z + 3.0),
	]
	if _self_pos().distance_to(approach[1]) > 0.6:
		await _walk_route(approach, 14000)
	target = _find_template("monster.barkkin", 8.5, need)
	if target.is_empty():
		return {}
	return await _acquire_target(max_dist, min_dist, "monster.barkkin", need, 15000)

func _wait_swing_idle(timeout_ms := 4000) -> bool:
	return await _wait_until(func() -> bool: return int(_self_state().get("swing", 0)) == 0, timeout_ms)


func _cast_skill(skill_id: String, from_index: int, cd_timeout_ms := 2500) -> Dictionary:
	var definition: Dictionary = hud.call("_skill_definition", skill_id)
	var mp_cost := int(definition.get("mana_cost", 0))
	var deadline := Time.get_ticks_msec() + maxi(1200, cd_timeout_ms)
	while Time.get_ticks_msec() < deadline:
		var state := _self_state()
		var cds: Variant = state.get("skill_cds", {})
		var cd := int((cds as Dictionary).get(skill_id, 0)) if cds is Dictionary else 0
		if int(state.get("swing", 0)) == 0 and cd == 0 and _self_mp() >= mp_cost:
			break
		await process_frame
	_check(link.request_skill(skill_id), "cast request rejected locally: " + skill_id)
	var swing := await _wait_event("skill_swing", from_index, self_id, "", "skill", skill_id, 3000)
	_record_audio()
	return swing


func _find_skill_proc(skill_id: String, reason: String) -> Dictionary:
	for event in _events:
		if String(event.get("kind", "")) != "skill_proc":
			continue
		if String(event.get("skill", "")) != skill_id:
			continue
		if not reason.is_empty() and String(event.get("reason", "")) != reason:
			continue
		return event
	return {}


func _farm_to_level(target_level: int, timeout_ms: int, anchor := Vector2(-24.0, -8.0)) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	_stick_begin()
	var next_attack_ms := 0
	var next_skill_ms := 0
	var next_target_ms := 0
	var prefer_basic := false
	var learned: Dictionary = _self_growth().get("skills", {})
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _self_alive():
			break
		if int(_self_growth().get("level", 1)) >= target_level:
			break
		if _self_hp() * 100 < _self_max_hp() * 55:
			if await _heal_if_low(65):
				continue
		var state := _self_state()
		var position := _self_pos()
		# Hunt hounds around the chosen encounter slot only; wait for respawns
		# instead of wandering into the barkkin camps needed for later probes.
		var nearest := {}
		var nearest_distance := INF
		for record in _living_monsters():
			if String(record.get("template", "")) != "monster.ash_hound":
				continue
			var spot := Vector2(float(record.get("x", 0.0)), float(record.get("z", 0.0)))
			if spot.distance_to(anchor) > 5.8:
				continue
			var distance := spot.distance_to(position)
			if distance < nearest_distance:
				nearest_distance = distance
				nearest = record
		if nearest.is_empty():
			var to_anchor := anchor - position
			if to_anchor.length() > 1.2:
				_stick_to_world(to_anchor)
			else:
				_stick_to_world(Vector2.ZERO)
			await _sleep_ms(80)
			continue
		var target_id := String(nearest.get("id", ""))
		var target_pos := Vector2(float(nearest.get("x", 0.0)), float(nearest.get("z", 0.0)))
		var diff := target_pos - position
		var distance := diff.length()
		if distance > 1.32:
			_stick_to_world(diff)
		else:
			_stick_to_world(Vector2.ZERO)
		var now := Time.get_ticks_msec()
		if now >= next_target_ms and String(state.get("target", "")) != target_id and distance <= 7.5:
			link.request_target(target_id)
			next_target_ms = now + 700
		if int(state.get("swing", 0)) == 0:
			var acted := false
			var casted := false
			if prefer_basic and now >= next_attack_ms and distance <= 2.1:
				link.request_attack()
				next_attack_ms = now + 160
				prefer_basic = false
				acted = true
			if not acted and now >= next_skill_ms:
				var cds: Variant = state.get("skill_cds", {})
				var cd_map: Dictionary = cds if cds is Dictionary else {}
				for sid in ["skill.fire_sword", "skill.half_moon", "skill.pierce_thrust", "skill.flame_wheel"]:
					if not learned.has(sid):
						continue
					if int(cd_map.get(sid, 0)) > 0:
						continue
					var definition: Dictionary = hud.call("_skill_definition", sid)
					var effect := String(definition.get("effect", "damage"))
					if effect == "imbue":
						if _buff_ids().has("buff.fire_blade"):
							continue
					elif distance > float(definition.get("range_m", 2.2)) + 0.35:
						continue
					if _self_mp() < int(definition.get("mana_cost", 0)):
						continue
					if link.request_skill(sid):
						casted = true
						prefer_basic = true
						next_skill_ms = now + 330
						learned = _self_growth().get("skills", {})
					break
			if not acted and not casted and now >= next_attack_ms:
				link.request_attack()
				next_attack_ms = now + 160
				prefer_basic = false
	_stick_end()
	await process_frame
	return int(_self_growth().get("level", 1)) >= target_level


func _farm_until_proc(from_index: int, timeout_ms: int) -> void:
	var deadline := Time.get_ticks_msec() + timeout_ms
	_stick_begin()
	var next_attack_ms := 0
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _self_alive():
			break
		if not _find_event("skill_proc", from_index, self_id, "", "skill", "skill.slaughter_sword").is_empty():
			break
		var state := _self_state()
		var nearest := _nearest_monster()
		if nearest.is_empty():
			_stick_to_world(Vector2.ZERO)
			continue
		var diff := Vector2(float(nearest.get("x", 0.0)), float(nearest.get("z", 0.0))) - _self_pos()
		if diff.length() > 1.3:
			_stick_to_world(diff)
		else:
			_stick_to_world(Vector2.ZERO)
		var target_id := String(nearest.get("id", ""))
		if String(state.get("target", "")) != target_id:
			link.request_target(target_id)
		if int(state.get("swing", 0)) == 0 and Time.get_ticks_msec() >= next_attack_ms:
			link.request_attack()
			next_attack_ms = Time.get_ticks_msec() + 160
	_stick_end()
	await process_frame


func _learn_skill_via_panel(skill_id: String) -> Dictionary:
	if not _bag().is_open():
		if not await _open_panel():
			_fail("panel did not open for learning " + skill_id)
			return {}
	if not await _tap_main_tab("skills"):
		_fail("skills tab failed before learning " + skill_id)
		return {}
	await process_frame
	var panel = _shadow_panel()
	if panel == null:
		return {}
	var ids: Array = panel.call("_skill_ids", _bag())
	var index := ids.find(skill_id)
	if index < 0:
		_fail("skill row missing: " + skill_id)
		return {}
	var rects: Dictionary = _bag().layout_rects()
	_tap_rect((rects["skill_rows"] as Array)[index] as Rect2)
	await process_frame
	rects = _bag().layout_rects()
	var from_index := _events.size()
	_tap_rect(rects["skill_learn"] as Rect2)
	var event := await _wait_event("skill_learn", from_index, self_id, "", "skill", skill_id, 3000)
	await process_frame
	return event


func _learn_skill_direct(skill_id: String) -> Dictionary:
	var from_index := _events.size()
	_check(link.request_learn_skill(skill_id), "learn request rejected: " + skill_id)
	var event := await _wait_event("skill_learn", from_index, self_id, "", "skill", skill_id, 2500)
	_check(await _wait_until(func() -> bool: return _skill_level(skill_id) >= 1, 2000),
		"learn state missing: " + skill_id)
	await process_frame
	return event



func _count_basic_hits() -> int:
	var count := 0
	for event in _events:
		if String(event.get("kind", "")) == "hit" and String(event.get("source", "")) == self_id \
				and String(event.get("skill", "")) == "":
			count += 1
	return count


func _run() -> void:
	if not await _enter_and_wait_world():
		return
	if phase == "resume":
		await _run_resume()
		return
	sampler.reset()
	notes["phase"] = "initial"
	_audio_seen.clear()
	var combo_swings: Array = []
	var combo_actions: Array = []
	var buffer_first: Dictionary = {}
	var buffer_hit: Dictionary = {}
	var buffer_second: Dictionary = {}
	var buffer_saved := 0
	var buffer_actions: Array = []
	var fresh := _self_growth().duplicate(true)
	_check(int(fresh.get("level", 0)) == 1, "fresh level is not 1")
	_check(_skill_level("skill.flame_wheel") == 1, "fresh character lacks starting skill")
	await _capture("00_city_start")

	# Claim the quartermaster supply kit.
	var approach := await _walk_route([Vector2(-2.0, -4.0), Vector2(1.19, -9.73)], 24000,
		func() -> bool: return _npc_in_range(NPC_QUARTERMASTER))
	_check(approach in ["stopped", "arrived"], "could not reach quartermaster: " + approach)
	_check(_interact_target_id() == NPC_QUARTERMASTER, "quartermaster was not active target")
	var supply_from := _events.size()
	_tap_rect(hud.layout_rects()["interact"] as Rect2)
	var supply_event := await _wait_event("talk", supply_from, self_id, NPC_QUARTERMASTER, "reason", "supplied", 3000)
	_check(not supply_event.is_empty(), "supply talk event missing")
	await _sleep_ms(140)
	await _close_dialogue()
	_check(await _wait_until(func() -> bool:
		return not _bag_entry_by_item("item.night_tome").is_empty() and not _bag_entry_by_item("item.ashhide_vest").is_empty()
	, 2500), "supply kit items missing")

	# Salvage spare gear and consume the Night Tome to reach level 2.
	var salvage_ids: Array[String] = []
	for index in range(2, 11):
		salvage_ids.append("kit.%d" % index)
	var salvage_from := _events.size()
	_check(link.request_salvage(salvage_ids, true), "salvage request rejected")
	var salvage_event := await _wait_event("salvage", salvage_from, self_id, "", "count", 9, 4000)
	_check(not salvage_event.is_empty() and int(salvage_event.get("gold", 0)) == 144,
		"salvage mismatch: " + str(salvage_event))
	_check(await _wait_until(func() -> bool:
		return _currency(_self_growth(), "gold") == 144 and _currency(_self_growth(), "moon_essence") == 2
	, 3500), "salvage currencies missing: " + str(_self_growth().get("currencies")))
	var tome_entry := _bag_entry_by_item("item.night_tome")
	_check(not tome_entry.is_empty(), "night tome missing")
	var use_from := _events.size()
	_check(link.request_use(String(tome_entry.get("id", ""))), "tome use rejected")
	var tome_event := await _wait_event("use", use_from, self_id, "", "item", "item.night_tome", 3000)
	_check(not tome_event.is_empty() and int(tome_event.get("amount", 0)) == 120, "tome event mismatch")
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		return int(growth.get("level", 0)) == 2 and int(growth.get("skill_points", -1)) == 2 \
			and _currency(growth, "gold") == 144
	, 3000), "level 2 state mismatch: " + str(_self_growth()))

	# Equip armor and learn the level-2 warrior kit through the panel.
	_check(await _open_panel(), "character panel did not open")
	await _sleep_ms(120)
	_check(await _select_panel_item(_bag(), "kit.1"), "could not select kit.1 armor")
	await _equip_selected("armor", "item.ashhide_vest", "equip armor")
	_check(await _wait_until(func() -> bool: return String(_equipment().get("armor", "")) == "kit.1", 2500),
		"armor not equipped")
	if not await _tap_main_tab("skills"):
		_fail("skills tab failed")
		return
	await _sleep_ms(140)
	await _capture("01_skills_initial")
	var learn_plan := [
		["skill.slaughter_sword", 134], ["skill.battle_trance", 124],
		["skill.half_moon", 114], ["skill.pierce_thrust", 99],
	]
	for plan in learn_plan:
		var skill_id := String(plan[0])
		var expected_gold := int(plan[1])
		var learn_event := await _learn_skill_via_panel(skill_id)
		_check(not learn_event.is_empty() and String(learn_event.get("skill", "")) == skill_id,
			"learn event missing for " + skill_id)
		_check(await _wait_until(func() -> bool:
			return _skill_level(skill_id) == 1 and _currency(_self_growth(), "gold") == expected_gold
		, 2500), "learn state mismatch for %s: %s" % [skill_id, str(_self_growth())])
	_check(int(_self_growth().get("skill_points", -1)) == 0,
		"skill points not spent: %d" % int(_self_growth().get("skill_points", -1)))
	var panel = _shadow_panel()
	var ids: Array = panel.call("_skill_ids", _bag())
	var trance_index := ids.find("skill.battle_trance")
	_tap_rect(((_bag().layout_rects()["skill_rows"] as Array)[trance_index]) as Rect2)
	await process_frame
	await _sleep_ms(100)
	await _capture("02_skill_toggle_detail")
	var fire_index := ids.find("skill.fire_sword")
	_tap_rect(((_bag().layout_rects()["skill_rows"] as Array)[fire_index]) as Rect2)
	await process_frame
	await _sleep_ms(100)
	await _capture("03_skill_fire_sword_locked")
	for slot_def in [["1", "skill.half_moon"], ["2", "skill.pierce_thrust"], ["3", "skill.battle_trance"]]:
		var assign_from := _events.size()
		_check(link.request_assign_skill(String(slot_def[0]), String(slot_def[1])),
			"assign rejected: " + String(slot_def[1]))
		var assign_event := await _wait_event("skill_assign", assign_from, self_id, "", "skill", String(slot_def[1]), 2500)
		_check(not assign_event.is_empty(), "assign event missing: " + String(slot_def[1]))
	_check(await _wait_until(func() -> bool:
		var bar: Variant = _self_growth().get("quickbar", [])
		return bar is Array and (bar as Array).size() == 4 \
			and String((bar as Array)[0]) == "skill.flame_wheel" \
			and String((bar as Array)[1]) == "skill.half_moon" \
			and String((bar as Array)[2]) == "skill.pierce_thrust" \
			and String((bar as Array)[3]) == "skill.battle_trance"
	, 2500), "quickbar mismatch: " + str(_self_growth().get("quickbar")))
	await _sleep_ms(120)
	await _capture("04_skills_learned_quickbar")
	_check(await _close_panel(), "panel did not close before travel")

	# Travel to Embermoon Wilds.
	var portal_route := await _walk_route([Vector2(-8.0, 5.0), Vector2(-15.0, 2.2), Vector2(-19.8, 1.5)], 32000,
		func() -> bool: return _portal_in_range("portal.city_to_wild"))
	_check(portal_route in ["stopped", "arrived"], "could not reach city portal: " + portal_route)
	_check(await _wait_until(func() -> bool: return _portal_in_range("portal.city_to_wild"), 1500),
		"city portal not in range")
	_key_tap(KEY_E)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_WILDS), "portal did not reach wilds", 15000):
		return
	if not _bind_stage():
		_fail("stage missing after wilds transfer")
		return
	await process_frame
	await process_frame
	_check(link.map_id == MAP_WILDS, "wilds map mismatch: " + link.map_id)
	var pack_points: Array[Vector2] = [Vector2(-42.0, -1.5), Vector2(-31.5, -8.25), Vector2(-27.0, -8.5)]
	var pack_status := await _walk_route(pack_points, 18000,
		func() -> bool: return _nearest_monster_dist() <= 5.2)
	_check(pack_status != "dead" and pack_status != "timeout", "walk to wilds pack failed: " + pack_status)

	# Battle Trance: quickbar toggle on, off, on; verify stats + growth state.
	var attack_before := int(_self_growth().get("attack", 0))
	var toggle_from := _events.size()
	_key_tap(KEY_3)
	var toggle_on := await _wait_event("skill_toggle", toggle_from, self_id, "", "skill", "skill.battle_trance", 2500)
	_check(not toggle_on.is_empty() and bool(toggle_on.get("enabled", false)) and String(toggle_on.get("reason", "")) == "on",
		"battle trance toggle on missing: " + str(toggle_on))
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		var toggles: Variant = growth.get("toggles", {})
		return toggles is Dictionary and bool((toggles as Dictionary).get("skill.battle_trance", false)) \
			and int(growth.get("attack", 0)) == attack_before + 10 \
			and bool((hud.get("self_toggles") as Dictionary).get("skill.battle_trance", false))
	, 2500), "battle trance on state mismatch: attack=%d before=%d" % [int(_self_growth().get("attack", 0)), attack_before])
	_check(_check_stats_consistent("battle trance on"), "stats inconsistent under battle trance")
	await _sleep_ms(220)
	await _capture("05_trance_on")
	var off_from := _events.size()
	_key_tap(KEY_3)
	var toggle_off := await _wait_event("skill_toggle", off_from, self_id, "", "enabled", false, 2500)
	_check(not toggle_off.is_empty(), "battle trance toggle off missing")
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		var toggles: Variant = growth.get("toggles", {})
		return (not toggles is Dictionary or (toggles as Dictionary).is_empty()) \
			and int(growth.get("attack", 0)) == attack_before
	, 2500), "battle trance off state mismatch")
	await _sleep_ms(140)
	var on2_from := _events.size()
	_key_tap(KEY_3)
	var toggle_on2 := await _wait_event("skill_toggle", on2_from, self_id, "", "enabled", true, 2500)
	_check(not toggle_on2.is_empty(), "battle trance re-enable missing")
	_check(await _wait_until(func() -> bool: return int(_self_growth().get("attack", 0)) == attack_before + 10, 2500),
		"battle trance re-enable state mismatch")

	# Half Moon via quickbar slot 1, then Pierce Thrust pressed inside the
	# final six ticks of the cast: the server buffers it, cuts the last two
	# recovery ticks after impact and starts the follow-up early.
	await _heal_if_low()
	var hm_target := await _acquire_target(2.0)
	_check(not hm_target.is_empty(), "no wilds target for half moon")
	var attack_now := int(_self_growth().get("attack", 0))
	var hm_from := _events.size()
	var swing_hm := await _cast_skill("skill.half_moon", hm_from)
	_check(not swing_hm.is_empty(), "half_moon swing missing")
	_check(int(swing_hm.get("amount", 0)) == int(attack_now * 110 / 100),
		"half_moon swing amount mismatch: %d vs %d" % [int(swing_hm.get("amount", 0)), int(attack_now * 110 / 100)])
	var buffer_deadline := Time.get_ticks_msec() + 2500
	var buffer_window_seen := false
	while Time.get_ticks_msec() < buffer_deadline:
		var window_state := _self_state()
		var window_swing := int(window_state.get("swing", 0))
		if window_swing > 0 and window_swing <= 6 and String(window_state.get("skill", "")) == "skill.half_moon":
			buffer_window_seen = true
			break
		await process_frame
	_check(buffer_window_seen, "never observed half_moon buffer window")
	_check(link.request_skill("skill.pierce_thrust"), "buffered pierce request rejected")
	var hit_hm := await _wait_event("hit", hm_from, self_id, "", "skill", "skill.half_moon", 3000)
	_check(not hit_hm.is_empty(), "half_moon hit missing")
	await _sleep_ms(20)
	await _capture("06_half_moon_vfx")
	buffer_first = swing_hm
	buffer_hit = hit_hm
	buffer_second = await _wait_event("skill_swing", hm_from, self_id, "", "skill",
		"skill.pierce_thrust", 2500)
	_check(not buffer_second.is_empty(), "buffered pierce did not start")
	var buffer_first_tick := int(buffer_first.get("tick", 0))
	var buffer_second_tick := int(buffer_second.get("tick", 0))
	var buffer_hit_tick := int(buffer_hit.get("tick", 0))
	buffer_saved = buffer_first_tick + 18 - buffer_second_tick
	_check(buffer_saved >= 1 and buffer_second_tick >= buffer_hit_tick + 3,
		"buffered follow-up timing mismatch: first=%d hit=%d second=%d" % [buffer_first_tick, buffer_hit_tick, buffer_second_tick])
	_check(int(buffer_second.get("amount", 0)) == int(attack_now * 135 / 100),
		"pierce swing amount mismatch: %d vs %d" % [int(buffer_second.get("amount", 0)), int(attack_now * 135 / 100)])
	var hit_pt := await _wait_event("hit", hm_from, self_id, "", "skill", "skill.pierce_thrust", 3000)
	_check(not hit_pt.is_empty(), "pierce hit missing")
	await _sleep_ms(90)
	await _capture("07_pierce_vfx")
	await _wait_swing_idle()
	_record_audio()
	buffer_actions = ((stage.get("feel_stats") as Dictionary).get("skill_actions", []) as Array).duplicate()
	_check(buffer_actions.count("attack_overhead") >= 2,
		"buffered attack skills must reuse attack_overhead: " + str(buffer_actions))

	# Farm to level 3. 攻杀剑术 rolls on every basic hit; with a 20% chance per
	# hit we collect the proc receipt over the whole playthrough instead of
	# stalling the progression route for an unlucky streak.
	var farm3 := await _farm_to_level(3, 120000)
	_check(farm3 and int(_self_growth().get("level", 0)) >= 3, "failed to reach level 3: " + str(_self_growth()))
	await _heal_if_low()
	var slaughter_proc := _find_skill_proc("skill.slaughter_sword", "proc")
	await _heal_if_low()

	# Level 3: learn Fire Sword and Wild Charge through the authoritative action.
	for sid in ["skill.fire_sword", "skill.wild_charge"]:
		var lv3_ev := await _learn_skill_direct(sid)
		_check(not lv3_ev.is_empty(), "learn event missing: " + sid)
	_check(await _wait_until(func() -> bool:
		return _skill_level("skill.fire_sword") == 1 and _skill_level("skill.wild_charge") == 1 \
			and _currency(_self_growth(), "gold") == 69 \
			and int(_self_growth().get("skill_points", -1)) == 1
	, 2500), "level 3 learn state mismatch: " + str(_self_growth()))
	await _heal_if_low()

	# Wild Charge: dash + stun on a fresh ash-road hound (150 HP survives even a
	# critical charge hit for 136).  Damaged hounds are ignored until a respawn.
	await _heal_if_low(85)
	var wc_target := await _acquire_target(3.2, 0.0, "monster.ash_hound", 141, 15000)
	var wc_id := String(wc_target.get("id", ""))
	_check(not wc_id.is_empty(), "no target for wild charge")
	var wc_from := _events.size()
	var wc_start := _self_pos()
	var swing_wc := await _cast_skill("skill.wild_charge", wc_from)
	_check(not swing_wc.is_empty(), "wild_charge swing missing")
	await _sleep_ms(180)
	await _capture("08_wild_charge_dash")
	var hit_wc := await _wait_event("hit", wc_from, self_id, "", "skill", "skill.wild_charge", 3000)
	_check(not hit_wc.is_empty(), "wild_charge hit missing")
	await _sleep_ms(110)
	await _capture("09_wild_charge_impact")
	var stun_event := await _wait_event("stun", wc_from, self_id, wc_id, "duration_ticks", 20, 3000)
	_check(not stun_event.is_empty(), "wild_charge stun event missing: " + str(stun_event))
	await _wait_swing_idle()
	var wc_end := _self_pos()
	_check(wc_start.distance_to(wc_end) >= 0.8,
		"wild_charge dash did not move far enough: %.2f -> %.2f" % [wc_start.x, wc_end.x])
	_record_audio()
	await _heal_if_low(85)

	# Fire Sword: ignite, aura, next hit detonates + splashes to nearby hounds.
	var hound_cluster := await _acquire_cluster_near(Vector2(-24.0, -8.0), 2.35, "monster.ash_hound", 20000)
	_check(not hound_cluster.is_empty(), "no hound cluster for fire sword")
	var det_id := String(hound_cluster.get("id", ""))
	var fs_from := _events.size()
	var swing_fs := await _cast_skill("skill.fire_sword", fs_from)
	_check(not swing_fs.is_empty(), "fire_sword swing missing")
	var fire_buff := await _wait_event("buff", fs_from, self_id, self_id, "buff", "buff.fire_blade", 2500)
	_check(not fire_buff.is_empty(), "fire_blade buff missing")
	_check(await _wait_until(func() -> bool: return _buff_ids().has("buff.fire_blade"), 2000),
		"fire_blade missing in snapshot")
	await _sleep_ms(180)
	await _capture("10_fire_blade_aura")
	await _wait_swing_idle()
	_record_audio()
	_check(not _monster_by_id(det_id).is_empty(), "detonation target missing before half_moon")
	link.request_target(det_id)
	await process_frame
	var det_from := _events.size()
	var det_half_from := _events.size()
	var swing_det := await _cast_skill("skill.half_moon", det_half_from, 5000)
	_check(not swing_det.is_empty(), "detonation half_moon cast missing")
	var proc_fire := await _wait_event("skill_proc", det_from, self_id, "", "reason", "fire_blade", 3000)
	_check(not proc_fire.is_empty(), "fire_blade detonation proc missing")
	await _sleep_ms(40)
	await _capture("11_fire_blade_burst")
	var consumed := await _wait_event("buff", det_from, self_id, self_id, "reason", "consumed", 2500)
	_check(not consumed.is_empty() and String(consumed.get("buff", "")) == "buff.fire_blade",
		"fire_blade consumed event missing")
	var splash_event := _find_event("hit", det_from, self_id, "", "reason", "splash")
	_check(not splash_event.is_empty(), "fire_blade splash hit missing")
	_check(await _wait_until(func() -> bool: return not _buff_ids().has("buff.fire_blade"), 2500),
		"fire_blade buff still active after detonation")
	await _wait_swing_idle()
	_record_audio()

	# Farm to level 4 and learn Sky Cleave.
	var farm4 := await _farm_to_level(4, 180000, Vector2(-24.0, -8.0))
	_check(farm4 and int(_self_growth().get("level", 0)) >= 4, "failed to reach level 4: " + str(_self_growth()))
	await _heal_if_low(80)
	var lv4_ev := await _learn_skill_direct("skill.sky_cleave")
	_check(not lv4_ev.is_empty(), "sky_cleave learn event missing")
	_check(await _wait_until(func() -> bool:
		return _skill_level("skill.sky_cleave") == 1 and _currency(_self_growth(), "gold") == 49 \
			and int(_self_growth().get("skill_points", -1)) == 2
	, 2500), "level 4 learn state mismatch: " + str(_self_growth()))
	await _heal_if_low(85)

	# Sky Cleave: heavy line hit + armor_break on a target that survives, then amplified follow-up.
	var sky_target := await _acquire_surviving_barkkin(220)
	var sky_id := String(sky_target.get("id", ""))
	_check(not sky_id.is_empty(), "no surviving barkkin for sky cleave")
	var sky_from := _events.size()
	var swing_sky := await _cast_skill("skill.sky_cleave", sky_from)
	_check(not swing_sky.is_empty(), "sky_cleave swing missing")
	var hit_sky := await _wait_event("hit", sky_from, self_id, "", "skill", "skill.sky_cleave", 3000)
	_check(not hit_sky.is_empty(), "sky_cleave hit missing")
	await _sleep_ms(120)
	await _capture("12_sky_cleave_vfx")
	var armor_event := await _wait_event("buff", sky_from, self_id, sky_id, "buff", "debuff.armor_break", 2500)
	_check(not armor_event.is_empty() and int(armor_event.get("duration_ticks", 0)) == 160,
		"armor_break event missing: " + str(armor_event))
	await _wait_swing_idle()
	_record_audio()
	# Follow-up Pierce Thrust while armor_break is active: +10% PvE vulnerability.
	var follow_from := _events.size()
	link.request_target(sky_id)
	await process_frame
	var attack_lv4 := int(_self_growth().get("attack", 0))
	var swing_follow := await _cast_skill("skill.pierce_thrust", follow_from, 5000)
	_check(not swing_follow.is_empty(), "armor_break follow-up cast missing")
	var hit_follow := await _wait_event("hit", follow_from, self_id, sky_id, "skill", "skill.pierce_thrust", 2500)
	var pierce_base := int(attack_lv4 * 135 / 100)
	var pierce_amp := int(round(float(pierce_base) * 1.10))
	var pierce_far_base := int(round(float(pierce_base) * 1.25))
	var pierce_far_amp := int(round(float(pierce_far_base) * 1.10))
	var follow_amount := int(hit_follow.get("amount", 0)) if not hit_follow.is_empty() else 0
	_check(follow_amount == pierce_amp or follow_amount == pierce_far_amp,
		"armor_break follow-up mismatch: expected %d or %d got %s" % [pierce_amp, pierce_far_amp, str(hit_follow)])
	if follow_amount == pierce_far_amp:
		pierce_amp = pierce_far_amp
	await _wait_swing_idle()
	await _heal_if_low(85)
	var sky_escape := Vector2(-24.0, -8.0) - _self_pos()
	if sky_escape.length() > 0.1:
		await _escape_dash(sky_escape.normalized())
	# Hound standoff rings around the ash-road pack can hold the player just
	# outside 2 m at software-raster frame rates; 3 m still counts as back at
	# the ash-road anchor and the farm loop re-engages from there.
	var sky_return := await _walk_route([Vector2(-24.0, -8.0)], 18000,
		func() -> bool: return _self_pos().distance_to(Vector2(-24.0, -8.0)) <= 3.0)
	_check(sky_return in ["arrived", "stopped"], "could not return to ash road after sky cleave: " + sky_return)
	await _heal_if_low(80)

	# Farm to level 5 and learn Sun Chase.
	var farm5 := await _farm_to_level(5, 420000, Vector2(-24.0, -8.0))
	_check(farm5 and int(_self_growth().get("level", 0)) >= 5, "failed to reach level 5: " + str(_self_growth()))
	await _heal_if_low(80)
	var lv5_ev := await _learn_skill_direct("skill.sun_chase")
	_check(not lv5_ev.is_empty(), "sun_chase learn event missing")
	_check(await _wait_until(func() -> bool:
		return _skill_level("skill.sun_chase") == 1 and _currency(_self_growth(), "gold") == 24 \
			and int(_self_growth().get("skill_points", -1)) == 3
	, 2500), "level 5 learn state mismatch: " + str(_self_growth()))
	await _heal_if_low(85)
	if slaughter_proc.is_empty():
		await _farm_until_proc(0, 15000)
		slaughter_proc = _find_skill_proc("skill.slaughter_sword", "proc")
	_check(not slaughter_proc.is_empty(), "slaughter_sword proc never observed")

	# Sun Chase: line wave + sun_scorch on a surviving barkkin, then amplified fire hit.
	var sun_target := await _acquire_surviving_barkkin(250)
	var sun_id := String(sun_target.get("id", ""))
	_check(not sun_id.is_empty(), "no surviving barkkin for sun chase")
	var sun_from := _events.size()
	var swing_sun := await _cast_skill("skill.sun_chase", sun_from)
	_check(not swing_sun.is_empty(), "sun_chase swing missing")
	var hit_sun := await _wait_event("hit", sun_from, self_id, "", "skill", "skill.sun_chase", 3000)
	_check(not hit_sun.is_empty(), "sun_chase hit missing")
	await _sleep_ms(120)
	await _capture("13_sun_chase_vfx")
	var scorch_event := await _wait_event("buff", sun_from, self_id, sun_id, "buff", "debuff.sun_scorch", 2500)
	_check(not scorch_event.is_empty() and int(scorch_event.get("duration_ticks", 0)) == 140,
		"sun_scorch event missing: " + str(scorch_event))
	await _wait_swing_idle()
	_record_audio()
	var fire_from := _events.size()
	link.request_target(sun_id)
	await process_frame
	var attack_lv5 := int(_self_growth().get("attack", 0))
	var swing_fire := await _cast_skill("skill.flame_wheel", fire_from, 7000)
	_check(not swing_fire.is_empty(), "sun_scorch follow-up flame_wheel cast missing")
	var hit_fire := await _wait_event("hit", fire_from, self_id, sun_id, "skill", "skill.flame_wheel", 2500)
	var flame_base := int(attack_lv5 * 150 / 100)
	var flame_amp := int(round(float(flame_base) * 1.19))
	_check(not hit_fire.is_empty() and int(hit_fire.get("amount", 0)) == flame_amp,
		"sun_scorch follow-up mismatch: expected %d got %s" % [flame_amp, str(hit_fire)])
	_record_audio()
	await _wait_swing_idle()
	await _heal_if_low(85)

	# Basic attack chain at the end of the wilds route: three presses inside
	# the combo window cycle the authored clips (a -> b -> c) and capture the
	# finisher trail/afterimage without disturbing the earlier encounter slots.
	var combo_target := await _acquire_target(1.9, 0.0, "", 0, 15000)
	_check(not combo_target.is_empty(), "no target for basic combo")
	for combo_index in 3:
		await _wait_swing_idle()
		var combo_from := _events.size()
		link.request_attack()
		var combo_swing := await _wait_event("swing", combo_from, self_id, "", "", null, 2500)
		_check(not combo_swing.is_empty(), "basic combo swing missing: %d" % combo_index)
		combo_swings.append(combo_swing)
		if combo_index == 2:
			await _sleep_ms(130)
			await _capture("13b_combo_finisher")
		_check(await _wait_until(func() -> bool: return int(_self_state().get("swing", 0)) > 0, 1200),
			"basic combo swing never active: %d" % combo_index)
		await _wait_swing_idle()
	combo_actions = ((stage.get("feel_stats") as Dictionary).get("combo_actions", []) as Array).duplicate()
	_check(combo_actions.size() == 3 and combo_actions.all(func(action: Variant) -> bool: return String(action) == "attack_overhead"),
		"three basic swings must all play attack_overhead: " + str(combo_actions))
	await _heal_if_low(80)
	var sun_escape := Vector2(-27.0, -12.0) - _self_pos()
	if sun_escape.length() > 0.1:
		await _escape_dash(sun_escape.normalized())
	var feel_snapshot: Dictionary = (stage.get("feel_stats") as Dictionary).duplicate(true)
	notes["initial"] = {
		"fresh": fresh,
		"learned": (_self_growth().get("skills", {}) as Dictionary).duplicate(true),
		"toggles": (_self_growth().get("toggles", {}) as Dictionary).duplicate(true),
		"quickbar": ((_self_growth().get("quickbar", []) as Array).duplicate()),
		"level": int(_self_growth().get("level", 0)),
		"xp": int(_self_growth().get("xp", 0)),
		"gold": _currency(_self_growth(), "gold"),
		"moon_essence": _currency(_self_growth(), "moon_essence"),
		"skill_points": int(_self_growth().get("skill_points", -1)),
		"half_moon": {"swing": swing_hm, "hit": hit_hm},
		"pierce": {"swing": buffer_second, "hit": hit_pt},
		"slaughter_proc": slaughter_proc,
		"wild_charge": {"swing": swing_wc, "hit": hit_wc, "stun": stun_event,
			"from": [wc_start.x, wc_start.y], "to": [wc_end.x, wc_end.y]},
		"fire_blade": {"buff": fire_buff, "proc": proc_fire, "consumed": consumed, "splash": splash_event},
		"sky_cleave": {"swing": swing_sky, "hit": hit_sky, "armor_break": armor_event,
			"follow_up": hit_follow, "follow_up_expected": pierce_amp},
		"sun_chase": {"swing": swing_sun, "hit": hit_sun, "scorch": scorch_event,
			"follow_up": hit_fire, "follow_up_expected": flame_amp},
		"basic_hits": _count_basic_hits(),
		"audio_clips": _audio_seen.keys(),
		"world_frames": _frame_summary(),
		"combo": {"swings": combo_swings, "actions": combo_actions},
		"buffer_follow_up": {
			"first": buffer_first, "hit": buffer_hit, "second": buffer_second,
			"saved_ticks": buffer_saved, "actions": buffer_actions,
		},
		"feel": feel_snapshot,
	}
	_write("initial_receipt", notes["initial"])

	# Return to the city so the resumed phase runs in the safe zone.
	var return_points: Array[Vector2] = [
		Vector2(-27.0, -12.0), Vector2(-38.0, -6.0), Vector2(-42.0, 0.0), Vector2(-46.0, 0.0),
		Vector2(-59.25, -1.5), Vector2(-62.0, -3.0),
	]
	if _self_pos().x < -40.0:
		# Respawned at the wilds camp: first follow the camp exit corridor so
		# the straight line to (-27, -12) does not cut across a blocker.
		return_points.insert(0, Vector2(-38.0, -6.0))
		return_points.insert(0, Vector2(-42.0, -1.5))
	var back_status := await _walk_route(return_points, 35000,
		func() -> bool: return _portal_in_range("portal.wild_to_city"))
	_check(back_status in ["stopped", "arrived"], "could not return to wilds portal: " + back_status)
	_check(await _wait_until(func() -> bool: return _portal_in_range("portal.wild_to_city"), 1500),
		"wilds return portal not in range")
	_key_tap(KEY_E)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_CITY), "return portal did not reach city", 15000):
		return
	if not _bind_stage():
		_fail("stage missing after city return")
		return
	await process_frame
	await process_frame
	_check(link.map_id == MAP_CITY, "return map mismatch: " + link.map_id)
	_check(_check_stats_consistent("city return"), "stats inconsistent after city return")
	_check(await _open_panel(), "panel did not open after city return")
	if await _tap_main_tab("skills"):
		await _sleep_ms(140)
		var city_bag := _bag()
		var city_sun := _skill_index(city_bag, "skill.sun_chase")
		if city_sun >= 0:
			_tap_rect(((city_bag.layout_rects()["skill_rows"] as Array)[city_sun]) as Rect2)
			await process_frame
		await _sleep_ms(140)
		await _capture("14_city_skills_final")
		await _close_panel()
	await _sleep_ms(200)
	await _capture("15_city_final")


func _run_resume() -> void:
	await process_frame
	await process_frame
	_check(await _wait_until(func() -> bool:
		return not _self_growth().is_empty() and int(_self_growth().get("level", 0)) >= 5
	, 6000), "resumed growth state missing")
	var growth := _self_growth()
	_check(int(growth.get("level", 0)) == 5, "resumed level mismatch: %d" % int(growth.get("level", 0)))
	for sid in ["skill.slaughter_sword", "skill.battle_trance", "skill.half_moon", "skill.pierce_thrust",
			"skill.fire_sword", "skill.wild_charge", "skill.sky_cleave", "skill.sun_chase", "skill.flame_wheel"]:
		_check(_skill_level(sid) >= 1, "resumed missing skill " + sid)
	var toggles: Variant = growth.get("toggles", {})
	_check(toggles is Dictionary and bool((toggles as Dictionary).get("skill.battle_trance", false)),
		"resumed toggles mismatch: " + str(toggles))
	_check(_currency(growth, "gold") == 24, "resumed gold mismatch: %d" % _currency(growth, "gold"))
	_check(int(growth.get("skill_points", -1)) == 3, "resumed skill points mismatch: %d" % int(growth.get("skill_points", -1)))
	var bar: Array = growth.get("quickbar", [])
	_check(bar.size() == 4 and String(bar[0]) == "skill.flame_wheel" and String(bar[1]) == "skill.half_moon" \
		and String(bar[2]) == "skill.pierce_thrust" and String(bar[3]) == "skill.battle_trance",
		"resumed quickbar mismatch: " + str(bar))
	_check(bool((hud.get("self_toggles") as Dictionary).get("skill.battle_trance", false)),
		"resumed HUD toggle missing")
	_check(_check_stats_consistent("resume"), "resumed stats inconsistent")
	var attack_on := int(growth.get("attack", 0))
	var breakdown: Variant = growth.get("breakdown", {})
	var attack_breakdown: Variant = breakdown.get("attack", {}) if breakdown is Dictionary else {}
	_check(attack_breakdown is Dictionary and int((attack_breakdown as Dictionary).get("buff", 0)) >= 10,
		"resumed battle trance attack breakdown missing: " + str(attack_breakdown))
	await _capture("30_resumed_world")
	_check(await _open_panel(), "resumed panel did not open")
	if not await _tap_main_tab("skills"):
		_fail("resumed skills tab failed")
		return
	await _sleep_ms(160)
	var bag := _bag()
	var rows: Array = bag.layout_rects()["skill_rows"]
	_check(rows.size() == 13, "resumed skill rows mismatch: %d" % rows.size())
	for sid in ["skill.sun_chase", "skill.battle_trance"]:
		var idx := _skill_index(bag, sid)
		_check(idx >= 0, "resumed row missing " + sid)
		if idx >= 0:
			_tap_rect(rows[idx] as Rect2)
			await process_frame
	await _sleep_ms(120)
	await _capture("31_resumed_skills")
	_check(await _close_panel(), "resumed panel did not close")
	var off_from := _events.size()
	_key_tap(KEY_3)
	var off_ev := await _wait_event("skill_toggle", off_from, self_id, "", "enabled", false, 2500)
	_check(not off_ev.is_empty(), "resumed toggle off event missing")
	_check(await _wait_until(func() -> bool:
		var t: Variant = _self_growth().get("toggles", {})
		return (not t is Dictionary or (t as Dictionary).is_empty()) \
			and int(_self_growth().get("attack", 0)) == attack_on - 10 \
			and not bool((hud.get("self_toggles") as Dictionary).get("skill.battle_trance", false))
	, 2500), "resumed toggle off state mismatch")
	await _sleep_ms(180)
	await _capture("32_resumed_toggle_off")
	var on_from := _events.size()
	_key_tap(KEY_3)
	var on_ev := await _wait_event("skill_toggle", on_from, self_id, "", "enabled", true, 2500)
	_check(not on_ev.is_empty(), "resumed toggle on event missing")
	_check(await _wait_until(func() -> bool:
		var t: Variant = _self_growth().get("toggles", {})
		return t is Dictionary and bool((t as Dictionary).get("skill.battle_trance", false)) \
			and int(_self_growth().get("attack", 0)) == attack_on \
			and bool((hud.get("self_toggles") as Dictionary).get("skill.battle_trance", false))
	, 2500), "resumed toggle on state mismatch")
	await _sleep_ms(200)
	await _capture("33_resumed_toggle_on")
	notes["resume"] = {
		"growth": _self_growth().duplicate(true),
		"skills": (_self_growth().get("skills", {}) as Dictionary).duplicate(true),
		"toggles": (_self_growth().get("toggles", {}) as Dictionary).duplicate(true),
		"quickbar": ((_self_growth().get("quickbar", []) as Array).duplicate()),
		"attack_on": attack_on,
		"attack_off": attack_on - 10,
		"low_quality": bool(stage.get("low")),
		"frames": _frame_summary(),
	}
	_write("resume_receipt", notes["resume"])
