extends SceneTree

# Equipment panel end-to-end smoke driven through the shipped Godot client:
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
var _attack_hold_index := -1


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
		print("PASS equipment smoke " + phase)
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


func _count_events(kind: String, from_index: int, source := "", target := "") -> int:
	var total := 0
	for index in range(from_index, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) != kind:
			continue
		if not source.is_empty() and String(event.get("source", "")) != source:
			continue
		if not target.is_empty() and String(event.get("target", "")) != target:
			continue
		total += 1
	return total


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


func _accumulate_yields(bag: Control, instance_ids: Array[String], totals: Dictionary) -> void:
	for instance_id in instance_ids:
		var yields: Dictionary = bag.call("_salvage_yield", _item_def(_def_id_for(instance_id)))
		totals["gold"] = int(totals.get("gold", 0)) + int(yields.get("gold", 0))
		totals["moon"] = int(totals.get("moon", 0)) + int((yields.get("currencies", {}) as Dictionary).get("moon_essence", 0))
		totals["dust"] = int(totals.get("dust", 0)) + int((yields.get("items", {}) as Dictionary).get("item.ember_dust", 0))
		totals["shard"] = int(totals.get("shard", 0)) + int((yields.get("items", {}) as Dictionary).get("item.moon_shard", 0))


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
			else:
				sidestep_attempt += 1
				var side := diff.normalized().rotated(PI * 0.5)
				if sidestep_attempt % 2 == 0:
					side = -side
				sidestep_vector = side
				sidestep_until = now + 420
			progress_check = now + 500
		if now < sidestep_until:
			_stick_to_world(sidestep_vector)
		else:
			_stick_to_world(diff)
	_stick_end()
	if stop.is_valid() and bool(stop.call()):
		return "stopped"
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
const NPC_QUARTERMASTER_NAME := "npc.quartermaster_bran"

var _space_held := false


func _currency(growth: Dictionary, currency_id: String) -> int:
	var raw: Variant = growth.get("currencies", {})
	if raw is Dictionary:
		return int((raw as Dictionary).get(currency_id, 0))
	return 0


func _self_hp() -> int:
	return int(_self_state().get("hp", 0))


func _self_max_hp() -> int:
	return maxi(1, int(_self_state().get("max_hp", 1)))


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


func _take_wilds_hit(timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	_stick_begin()
	while Time.get_ticks_msec() < deadline:
		if not _self_alive():
			_stick_end()
			return false
		if _self_hp() < _self_max_hp():
			_stick_end()
			return true
		var nearest := _nearest_monster()
		if not nearest.is_empty():
			var diff := Vector2(float(nearest.get("x", 0.0)), float(nearest.get("z", 0.0))) - _self_pos()
			if diff.length() > 0.35:
				_stick_to_world(diff)
			else:
				_stick_to_world(Vector2.ZERO)
		await process_frame
	_stick_end()
	return _self_alive() and _self_hp() < _self_max_hp()


func _retreat_from_monsters(duration_ms: int) -> void:
	var deadline := Time.get_ticks_msec() + duration_ms
	_stick_begin()
	while Time.get_ticks_msec() < deadline and _self_alive():
		var nearest := _nearest_monster()
		if not nearest.is_empty():
			var away := _self_pos() - Vector2(float(nearest.get("x", 0.0)), float(nearest.get("z", 0.0)))
			if away.length_squared() > 0.01:
				_stick_to_world(away.normalized())
		await process_frame
	_stick_end()


func _nearest_monster_dist() -> float:
	var nearest := _nearest_monster()
	if nearest.is_empty():
		return INF
	var position := _self_pos()
	return Vector2(float(nearest.get("x", 0.0)), float(nearest.get("z", 0.0))).distance_to(position)


func _reset_panel_view(bag: Control) -> void:
	bag.set("filter_kind", "all")
	bag.set("filter_quality", "all")
	bag.set("filter_slot", "all")
	bag.set("filter_level", "all")
	bag.set("sort_key", "quality")
	bag.set("page", 0)
	bag.call("_refresh_view")


func _select_panel_item(bag: Control, instance_id: String) -> bool:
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
	if bag.window.expanded:
		_tap_rect(bag.layout_rects().more)
	var slots: Array = bag.layout_rects()["slots"]
	_tap_rect(slots[cell] as Rect2)
	_tap_rect(bag.layout_rects().more)
	await process_frame
	await process_frame
	return String(bag.get("selected_id")) == instance_id


func _quick_rect(bag: Control, key: String) -> Rect2:
	var quick: Variant = bag.layout_rects().get("salvage_quick", [])
	if quick is Array:
		for item in quick:
			if item is Dictionary and String((item as Dictionary).get("key", "")) == key:
				return (item as Dictionary)["rect"] as Rect2
	return Rect2()


func _def_id_for(instance_id: String) -> String:
	return String(_entry_by_id(instance_id).get("item", ""))


func _equip_instance(bag: Control, panel_rects: Dictionary, instance_id: String, slot: String, item_id: String, label: String) -> Dictionary:
	if not await _select_panel_item(bag, instance_id):
		return {}
	_check(bool(bag.can_equip()), "%s: UI says not equippable" % label)
	var event := await _equip_selected(slot, item_id, label)
	if not event.is_empty():
		_check(await _wait_until(func() -> bool:
			return String(_equipment().get(slot, "")) == instance_id
		, 2500), "%s: equipment did not apply" % label)
	return event


func _open_bag_for_ui() -> Control:
	if not await _open_panel():
		_fail("inventory panel did not open")
		return null
	var bag := _bag()
	if bag == null or not bag.is_open():
		_fail("inventory panel node missing or closed")
		return null
	return bag


func _run() -> void:
	if not await _enter_and_wait_world():
		return
	if phase == "resume":
		await _run_resume()
		return
	if phase == "retry":
		await _run_retry_use()
		return
	if phase == "fullbag":
		await _run_fullbag()
		return
	sampler.reset()
	var growth := _self_growth()
	_check(int(growth.get("level", 0)) == 1, "fresh character level is not 1")
	_check(int(growth.get("bag_capacity", 0)) == 200, "fresh bag capacity is not 200: %d" % int(growth.get("bag_capacity", 0)))
	_check(_currency(growth, "gold") == 0 and _currency(growth, "moon_essence") == 0,
		"fresh currencies should be zero: %s" % str(growth.get("currencies", {})))
	_check(_bag_items().size() == 1 and String(_bag_items()[0].get("id", "")) == "starter",
		"fresh bag should hold only the starter")
	await _capture("00_city_start")

	# Quartermaster Bran: one-time supply kit with stacked consumables/materials.
	var approach := await _walk_route([Vector2(-2.0, -4.0), Vector2(1.19, -9.73)], 24000,
		func() -> bool: return _npc_in_range(NPC_QUARTERMASTER))
	_check(approach in ["stopped", "arrived"], "could not reach quartermaster: " + approach)
	_check(_interact_target_id() == NPC_QUARTERMASTER,
		"quartermaster was not the active interact target: " + _interact_target_id())
	var supply_from := _events.size()
	var hud_rects: Dictionary = hud.layout_rects()
	_tap_rect(hud_rects["interact"])
	var supply_event := await _wait_event("talk", supply_from, self_id, NPC_QUARTERMASTER, "reason", "supplied", 3000)
	_check(not supply_event.is_empty(), "supply talk event missing")
	var supplied_items: Array = supply_event.get("items", []) if supply_event.get("items", []) is Array else []
	_check(supplied_items.size() == 17, "supply kit event should list 17 items: %d" % supplied_items.size())
	_check(bool(hud.get("dialogue_visible")), "supply dialogue did not open")
	var dialogue_text := String(hud.get("dialogue_text"))
	_check(dialogue_text.contains("军需补给") and dialogue_text.contains("已入行囊") and dialogue_text.contains("17 件补给"),
		"supply dialogue missing kit copy: " + dialogue_text)
	await _sleep_ms(160)
	await _capture("01_supply_dialogue")
	await _close_dialogue()
	_check(await _wait_until(func() -> bool: return _bag_items().size() == 15, 2500),
		"supply kit did not stack into 15 bag entries: %d" % _bag_items().size())
	var stacked_counts: Dictionary = {}
	for entry_item in _bag_items():
		var item_id := String(entry_item.get("item", ""))
		if item_id in ["item.health_potion", "item.greater_potion", "item.ember_dust", "item.night_tome"]:
			stacked_counts[item_id] = int(entry_item.get("count", 1))
	_check(stacked_counts == {
		"item.health_potion": 3, "item.greater_potion": 1,
		"item.ember_dust": 2, "item.night_tome": 1,
	}, "supply stack counts mismatch: %s" % str(stacked_counts))
	for index in range(1, 11):
		var kit_entry := _entry_by_id("kit.%d" % index)
		_check(not kit_entry.is_empty() and bool(kit_entry.get("new", false)),
			"supply entry kit.%d missing or not marked new" % index)
	_check(int(_self_growth().get("bag_capacity", 0)) == 200, "capacity changed after supply")
	_check(_currency(_self_growth(), "gold") == 0, "supply granted unearned gold")
	notes["supply"] = {
		"event": supply_event,
		"dialogue_text": dialogue_text,
		"bag_size": _bag_items().size(),
		"stacked_counts": stacked_counts,
		"kit_entries": [_bag_index_of_instance("kit.1"), _bag_index_of_instance("kit.10")],
		"rare_bracer": _entry_by_id("kit.7").duplicate(true),
	}
	await _capture("02_supplied_world")

	# Open the inventory panel and validate layout/filters/sorting.
	var bag := await _open_bag_for_ui()
	if bag == null:
		return
	await _sleep_ms(180)
	var rects: Dictionary = bag.layout_rects()
	var panel: Rect2 = rects["panel"]
	_check(panel.position.x >= 0.0 and panel.position.y >= 0.0 \
		and panel.end.x <= 960.5 and panel.end.y <= 540.5,
		"panel outside the 960x540 viewport: %s" % str(panel))
	_check((rects["slots"] as Array).size() == 24, "bag grid should expose 24 cells per page")
	_check(not rects.has("slot_rows"), "paper doll leaked into inventory")
	_check((rects["tabs"] as Array).size() == 5, "category tabs missing")
	_check(int(bag.get("capacity")) == 200, "panel capacity is not 200")
	var carried := _bag_items().size() - _equipment().size()
	_check(int((bag.get("_view_cache") as Array).size()) == carried,
		"initial all-tab view should list only carried items: %d vs %d" % [int((bag.get("_view_cache") as Array).size()), carried])
	_check(int(bag.call("_cell_of_entry", "starter")) < 0, "equipped starter weapon is listed in the bag")
	await _capture("03_bag_initial")
	# Category filters.
	var tabs: Array = rects["tabs"]
	_tap_rect(tabs[2] as Rect2)
	await process_frame
	_check(String(bag.get("filter_kind")) == "material" and int((bag.get("_view_cache") as Array).size()) == 1,
		"material tab mismatch")
	_check(String(bag.get("selected_id")) == "", "filter kept a hidden selection in the detail card")
	await _capture("04_filter_material")
	_tap_rect(tabs[3] as Rect2)
	await process_frame
	_check(int((bag.get("_view_cache") as Array).size()) == 2, "consumable tab mismatch")
	_tap_rect(tabs[4] as Rect2)
	await process_frame
	_check(int((bag.get("_view_cache") as Array).size()) == 1, "special tab mismatch")
	_tap_rect(tabs[1] as Rect2)
	await process_frame
	_check(int((bag.get("_view_cache") as Array).size()) == carried - 4, "equipment tab mismatch")
	_tap_rect(rects.more)
	rects = bag.layout_rects()
	var quality_chips: Array = rects["quality_chips"]
	_tap_rect(quality_chips[2] as Rect2) # rare
	await process_frame
	_check(String(bag.get("filter_quality")) == "rare" and int((bag.get("_view_cache") as Array).size()) == 2,
		"rare quality filter mismatch")
	_tap_rect(quality_chips[0] as Rect2) # all qualities
	_tap_rect(tabs[0] as Rect2)
	await process_frame
	_check(String(bag.get("filter_quality")) == "all" and int((bag.get("_view_cache") as Array).size()) == carried,
		"filter reset mismatch")
	# Sorting cycles.
	var sort_rect: Rect2 = rects["sort_button"]
	for expected_key in ["level", "slot", "recent", "name", "quality"]:
		_tap_rect(sort_rect)
		await process_frame
		_check(String(bag.get("sort_key")) == expected_key,
			"sort key mismatch: %s != %s" % [String(bag.get("sort_key")), expected_key])
		if expected_key == "slot":
			var previous_slot_rank := -1
			for view_entry: Variant in bag.get("_view_cache"):
				var rank := int(bag.call("_slot_sort_rank", bag.call("_item_def", view_entry)))
				_check(rank >= previous_slot_rank, "slot sort order broke at rank %d after %d" % [rank, previous_slot_rank])
				previous_slot_rank = rank

	# Compare rare bracer with rolled affix against an empty bracelet slot.
	if not await _select_panel_item(bag, "kit.7"):
		return
	var bracer_entry := _entry_by_id("kit.7")
	var bracer_def := _item_def(String(bracer_entry.get("item", "")))
	var compare: Dictionary = bag.call("_compare_info", bracer_entry, bracer_def)
	var bracer_totals := _entry_contributions(bracer_entry, bracer_def)
	var delta: Array = compare.get("delta", [0, 0, 0])
	_check(int(delta[0]) == int(bracer_totals[0]) and int(delta[1]) == int(bracer_totals[1]),
		"affix compare delta mismatch: %s vs %s" % [str(delta), str(bracer_totals)])
	_check(String(compare.get("target_slot", "")) == "bracelet_1" and int(compare.get("set_after", 0)) == 1,
		"bracelet set projection mismatch: %s" % str(compare))
	_check(bool(bag.can_equip()) and String(bag.call("_primary_action")) == "equip",
		"bracer should be equippable")
	await _sleep_ms(120)
	await _capture("05_compare_affix")

	# Equip four ashhide set pieces through the paper-doll UI.
	var set_steps: Array = [
		["kit.1", "armor", "item.ashhide_vest"],
		["kit.2", "helmet", "item.ashhide_helm"],
		["kit.3", "boots", "item.ashhide_boots"],
		["kit.4", "belt", "item.ashhide_belt"],
	]
	var set_equips: Array[Dictionary] = []
	for step in set_steps:
		var equip_event := await _equip_instance(bag, rects, String(step[0]), String(step[1]), String(step[2]), "equip " + String(step[1]))
		set_equips.append(equip_event)
	_check(int(_bag().call("_set_equipped_count", "set.ashhide")) == 4, "ashhide set count did not reach 4")
	_check_stats_match("after 4-piece set")
	var actor := _world_actor()
	_check(actor != null and _actor_gear_count(actor) >= 4, "world actor gear meshes missing after 4 pieces")
	await _sleep_ms(140)
	await _capture("06_set_bonus")
	# Unequip belt through paper-doll slot row, confirm 4-piece bonus drops, then restore.
	bag.open_panel(bag.self_state,"basic")
	var slot_rows: Array = bag.layout_rects()["slot_rows"]
	_tap_rect(slot_rows[8] as Rect2) # belt
	await process_frame
	_check(String(bag.get("selected_slot")) == "belt" and String(bag.get("selected_id")) == "kit.4",
		"tapping equipped belt slot did not select it")
	var unequip_from := _events.size()
	_tap_rect(rects["equip"] as Rect2)
	var unequip_event := await _wait_event("unequip", unequip_from, self_id, "", "drop", "kit.4", 2500)
	_check(not unequip_event.is_empty(), "belt unequip event missing")
	_check(await _wait_until(func() -> bool: return not _equipment().has("belt"), 2500),
		"belt unequip did not apply")
	_check_stats_match("after belt unequip")
	var defense_without_belt := int(_self_growth().get("defense", 0))
	await _equip_instance(bag, rects, "kit.4", "belt", "item.ashhide_belt", "re-equip belt")
	_check_stats_match("after belt restore")
	_check(int(_self_growth().get("defense", 0)) > defense_without_belt,
		"set bonus did not restore after re-equipping belt")

	# Lock protection: locked item cannot be salvaged, then unlock.
	if not await _select_panel_item(bag, "kit.7"):
		return
	var lock_from := _events.size()
	_tap_rect(rects["action_lock"] as Rect2)
	var lock_event := await _wait_event("lock", lock_from, self_id, "", "reason", "locked", 2500)
	_check(not lock_event.is_empty() and String(lock_event.get("drop", "")) == "kit.7",
		"lock event mismatch: " + str(lock_event))
	_check(await _wait_until(func() -> bool: return bool(_entry_by_id("kit.7").get("locked", false)), 2500),
		"snapshot did not apply lock state")
	var blocked_from := _events.size()
	_tap_rect(rects["action_salvage"] as Rect2)
	await process_frame
	_tap_rect(rects["action_salvage"] as Rect2)
	await _sleep_ms(180)
	_check(_find_event("salvage", blocked_from, self_id).is_empty() and not bool(bag.get("confirm_salvage")),
		"locked item was salvageable from the UI")
	await _capture("07_locked_protection")
	var unlock_from := _events.size()
	_tap_rect(rects["action_lock"] as Rect2)
	var unlock_event := await _wait_event("lock", unlock_from, self_id, "", "reason", "unlocked", 2500)
	_check(not unlock_event.is_empty(), "unlock event missing")
	_check(await _wait_until(func() -> bool: return not bool(_entry_by_id("kit.7").get("locked", true)), 2500),
		"snapshot did not clear lock state")

	# Batch salvage: rare quick-select excludes perfect items. Both rare roll
	# affixes, so either may independently land perfect and need the explicit
	# per-item confirmation instead of batch selection.
	var rare_ids: Array[String] = ["kit.7", "kit.10"]
	var perfect_rare: Array[String] = []
	for rare_id in rare_ids:
		if bool(_entry_by_id(rare_id).get("perfect", false)):
			perfect_rare.append(rare_id)
	var expected_batch: Array[String] = []
	for rare_id in rare_ids:
		if not perfect_rare.has(rare_id):
			expected_batch.append(rare_id)
	_tap_rect(rects["salvage_toggle"] as Rect2)
	await process_frame
	_check(bool(bag.get("salvage_mode")), "batch salvage mode did not open")
	_tap_rect(_quick_rect(bag, "quality:rare"))
	await process_frame
	var rare_selection: Dictionary = bag.get("salvage_selection")
	var selection_matches := rare_selection.size() == expected_batch.size()
	if selection_matches:
		for rare_id in expected_batch:
			if not rare_selection.has(rare_id):
				selection_matches = false
	_check(selection_matches,
		"rare quick-select mismatch perfect=%s: %s" % [str(perfect_rare), rare_selection])
	var rare_totals := {"gold": 0, "moon": 0, "dust": 0, "shard": 0}
	_accumulate_yields(bag, expected_batch, rare_totals)
	var preview: Dictionary = bag.call("_salvage_preview")
	var confirm_rect: Rect2 = bag.layout_rects()["salvage_confirm"]
	if expected_batch.is_empty():
		_check(int(preview.get("count", 0)) == 0,
			"empty rare batch preview should be zero: %s" % str(preview))
		_tap_rect(confirm_rect)
		await process_frame
		_check(not bool(bag.get("salvage_confirm_armed")),
			"batch confirm armed with no selected items")
		await _sleep_ms(100)
		await _capture("08_batch_salvage")
	else:
		_check(int(preview.get("count", 0)) == expected_batch.size() \
			and int(preview.get("gold", 0)) == int(rare_totals["gold"]) \
			and int((preview.get("currencies", {}) as Dictionary).get("moon_essence", 0)) == int(rare_totals["moon"]) \
			and int((preview.get("items", {}) as Dictionary).get("item.ember_dust", 0)) == int(rare_totals["dust"]) \
			and int((preview.get("items", {}) as Dictionary).get("item.moon_shard", 0)) == int(rare_totals["shard"]),
			"rare batch preview mismatch: %s vs %s" % [str(preview), str(rare_totals)])
		await _sleep_ms(100)
		await _capture("08_batch_salvage")
		var rare_salvage_from := _events.size()
		_tap_rect(confirm_rect)
		await process_frame
		_check(bool(bag.get("salvage_confirm_armed")), "batch confirm did not arm first step")
		_tap_rect(confirm_rect)
		var rare_salvage := await _wait_event("salvage", rare_salvage_from, self_id, "", "count", expected_batch.size(), 2500)
		_check(not rare_salvage.is_empty() and int(rare_salvage.get("gold", 0)) == int(rare_totals["gold"]) \
			and int(rare_salvage.get("moon_essence", 0)) == int(rare_totals["moon"]),
			"rare salvage event mismatch: " + str(rare_salvage))
		_check(await _wait_until(func() -> bool:
			for rare_id in expected_batch:
				if _bag_index_of_instance(rare_id) >= 0:
					return false
			return _currency(_self_growth(), "gold") == int(rare_totals["gold"]) \
				and _currency(_self_growth(), "moon_essence") == int(rare_totals["moon"])
		, 2500), "rare salvage snapshot mismatch: %s" % str(_self_growth().get("currencies", {})))
		_check(await _wait_until(func() -> bool: return not bool(bag.get("salvage_mode")), 1500),
			"batch mode did not exit after rare salvage settled")
	for perfect_id in perfect_rare:
		if bool(bag.get("salvage_mode")):
			_tap_rect(bag.layout_rects()["salvage_toggle"] as Rect2)
			await process_frame
		_reset_panel_view(bag)
		if not await _select_panel_item(bag, perfect_id):
			return
		var single_totals := rare_totals.duplicate()
		var single_ids: Array[String] = [perfect_id]
		_accumulate_yields(bag, single_ids, single_totals)
		var single_gold := int(single_totals["gold"]) - int(rare_totals["gold"])
		var single_moon := int(single_totals["moon"]) - int(rare_totals["moon"])
		_tap_rect(bag.layout_rects()["action_salvage"] as Rect2)
		await process_frame
		_check(bool(bag.get("confirm_salvage")), "perfect salvage did not arm confirmation: " + perfect_id)
		var perfect_from := _events.size()
		_tap_rect(bag.layout_rects()["action_salvage"] as Rect2)
		var perfect_salvage := await _wait_event("salvage", perfect_from, self_id, "", "count", 1, 2500)
		_check(not perfect_salvage.is_empty() and int(perfect_salvage.get("count", 0)) == 1 \
			and int(perfect_salvage.get("gold", 0)) == single_gold \
			and int(perfect_salvage.get("moon_essence", 0)) == single_moon,
			"perfect salvage event mismatch: " + str(perfect_salvage))
		_check(await _wait_until(func() -> bool:
			return _bag_index_of_instance(perfect_id) < 0 \
				and _currency(_self_growth(), "gold") == int(single_totals["gold"]) \
				and _currency(_self_growth(), "moon_essence") == int(single_totals["moon"])
		, 2500), "perfect salvage snapshot mismatch: %s" % str(_self_growth().get("currencies", {})))
		rare_totals = single_totals
	_check(int(rare_totals["gold"]) == 60 and int(rare_totals["moon"]) == 2,
		"rare salvage yield total mismatch: %s" % str(rare_totals))
	_check(_currency(_self_growth(), "gold") == 60 and _currency(_self_growth(), "moon_essence") == 2,
		"rare salvage currency total mismatch: %s" % str(_self_growth().get("currencies", {})))
	_check(_stacked_count("item.ember_dust") == 9 and _stacked_count("item.moon_shard") == 2,
		"materials after rare salvage mismatch: %s" % str(_bag_items()))
	notes["perfect_rare"] = perfect_rare
	# Second batch: common unequipped pieces (amulet, bracer, two rings).
	_reset_panel_view(bag)
	if not bag.window.expanded:
		_tap_rect(bag.layout_rects().more)
	_tap_rect(bag.layout_rects()["salvage_toggle"] as Rect2)
	await process_frame
	_tap_rect(_quick_rect(bag, "quality:common"))
	await process_frame
	_check((bag.get("salvage_selection") as Dictionary).size() == 4,
		"common quick-select should skip 4 equipped pieces and pick 4: %s" % str(bag.get("salvage_selection")))
	var common_preview: Dictionary = bag.call("_salvage_preview")
	_check(int(common_preview.get("gold", 0)) == 48 and int(common_preview.get("count", 0)) == 4,
		"common batch preview mismatch: %s" % str(common_preview))
	var common_salvage_from := _events.size()
	confirm_rect = bag.layout_rects()["salvage_confirm"]
	_tap_rect(confirm_rect)
	await process_frame
	_tap_rect(confirm_rect)
	var common_salvage := await _wait_event("salvage", common_salvage_from, self_id, "", "count", 4, 2500)
	_check(not common_salvage.is_empty() and int(common_salvage.get("gold", 0)) == 48,
		"common salvage event mismatch: " + str(common_salvage))
	_check(await _wait_until(func() -> bool:
		return _bag_items().size() == 10 and _currency(_self_growth(), "gold") == 108 \
			and _stacked_count("item.ember_dust") == 13
	, 2500), "common salvage snapshot mismatch: bag=%d currencies=%s" % [_bag_items().size(), str(_self_growth().get("currencies", {}))])
	_check(await _wait_until(func() -> bool: return not bool(bag.get("salvage_mode")), 1500),
		"batch mode did not exit after common salvage settled")
	_reset_panel_view(bag)

	# Expand bag capacity (gold 108 -> 68, capacity 220).
	var expand_from := _events.size()
	if not bag.window.expanded:
		_tap_rect(bag.layout_rects().more)
	_tap_rect(bag.layout_rects()["expand"] as Rect2)
	var expand_event := await _wait_event("expand", expand_from, self_id, "", "capacity", 220, 2500)
	_check(not expand_event.is_empty() and int(expand_event.get("gold", 0)) == 40,
		"expand event mismatch: " + str(expand_event))
	_check(await _wait_until(func() -> bool:
		return int(_self_growth().get("bag_capacity", 0)) == 220 and _currency(_self_growth(), "gold") == 68
	, 2500), "expand snapshot mismatch: cap=%d gold=%d" % [int(_self_growth().get("bag_capacity", 0)), _currency(_self_growth(), "gold")])
	_check(int(bag.get("capacity")) == 220, "panel capacity did not follow expansion")
	await _sleep_ms(100)
	await _capture("09_expanded")

	# Enhance armor +1 with double-tap dedupe (one event, one deduction).
	if not await _select_panel_item(bag, "kit.1"):
		return
	var armor_before := _entry_by_id("kit.1").duplicate(true)
	var max_hp_before := int(_self_growth().get("max_hp", 0))
	var enhance_rect: Rect2 = bag.layout_rects()["action_enhance"]
	var enhance_from := _events.size()
	_tap_rect(enhance_rect)
	_tap_rect(enhance_rect)
	var enhance_event := await _wait_event("enhance", enhance_from, self_id, "", "drop", "kit.1", 2500)
	_check(not enhance_event.is_empty() and int(enhance_event.get("enhance", 0)) == 1 \
		and int(enhance_event.get("gold", 0)) == 60, "enhance event mismatch: " + str(enhance_event))
	await _sleep_ms(260)
	var enhance_events := 0
	for index in range(enhance_from, _events.size()):
		if String((_events[index] as Dictionary).get("kind", "")) == "enhance":
			enhance_events += 1
	_check(enhance_events == 1, "double-tap enhance sent multiple events: %d" % enhance_events)
	_check(await _wait_until(func() -> bool:
		return int(_entry_by_id("kit.1").get("enhance", 0)) == 1 \
			and _currency(_self_growth(), "gold") == 8 \
			and _stacked_count("item.ember_dust") == 11
	, 2500), "enhance snapshot mismatch: entry=%s currencies=%s" % [str(_entry_by_id("kit.1")), str(_self_growth().get("currencies", {}))])
	_check_stats_match("after enhance")
	_check(int(_self_growth().get("max_hp", 0)) > max_hp_before, "enhance did not raise max_hp")
	await _sleep_ms(100)
	await _capture("10_enhanced")

	# Use special tome for XP at full health (level 1 -> 2).
	var tome_entry := _bag_entry_by_item("item.night_tome")
	var tome_id := String(tome_entry.get("id", ""))
	if not await _select_panel_item(bag, tome_id):
		return
	_check(String(bag.call("_primary_action")) == "use", "night tome should be usable")
	var tome_from := _events.size()
	_tap_rect(bag.layout_rects()["action_primary"] as Rect2)
	var tome_event := await _wait_event("use", tome_from, self_id, "", "item", "item.night_tome", 2500)
	_check(not tome_event.is_empty() and int(tome_event.get("amount", 0)) == 120,
		"night tome use event mismatch: " + str(tome_event))
	_check(await _wait_until(func() -> bool:
		return _bag_entry_by_item("item.night_tome").is_empty() and int(_self_growth().get("level", 0)) >= 2
	, 2500), "tome use did not grant xp/level: " + str(_self_growth()))
	_check_stats_match("after tome level up")
	await _sleep_ms(100)
	await _capture("11_after_tome")

	# Full-health potion use is denied by the server and shows the denial copy.
	var potion_entry := _bag_entry_by_item("item.health_potion")
	var potion_id := String(potion_entry.get("id", ""))
	var full_from := _events.size()
	link.request_use(potion_id)
	var full_denial := await _wait_event("denied", full_from, self_id, "", "reason", "full_hp", 2500)
	_check(not full_denial.is_empty(), "full_hp potion use was not denied")
	await process_frame
	await process_frame
	_check(_floater_has("生命已满"), "full_hp denial float text missing")

	# Split -> sort merges stacks -> split -> discard partial stack.
	var dust_entry := _bag_entry_by_item("item.ember_dust")
	var dust_id := String(dust_entry.get("id", ""))
	if not await _select_panel_item(bag, dust_id):
		return
	var split_from := _events.size()
	_tap_rect(bag.layout_rects()["action_split"] as Rect2)
	await process_frame
	_check(bool(bag.get("split_mode")), "split mode did not open")
	_tap_rect(bag.layout_rects()["split_plus"] as Rect2)
	await process_frame
	_check(int(bag.get("split_count")) == 6, "split stepper plus mismatch: %d" % int(bag.get("split_count")))
	await _sleep_ms(80)
	await _capture("12_split_mode")
	_tap_rect(bag.layout_rects()["split_confirm"] as Rect2)
	var split_event := await _wait_event("split", split_from, self_id, "", "count", 6, 2500)
	_check(not split_event.is_empty() and String(split_event.get("drop", "")) == dust_id,
		"split event mismatch: " + str(split_event))
	_check(await _wait_until(func() -> bool:
		return _bag_items().size() == 10 and _stacked_count("item.ember_dust") == 11 \
			and int(_entry_by_id(dust_id).get("count", 0)) == 5
	, 2500), "split snapshot mismatch: %s" % str(_bag_items()))
	# Sort merges the two unlocked dust stacks back into one.
	var sort_from := _events.size()
	_tap_rect(bag.layout_rects()["sort_all"] as Rect2)
	var sort_event := await _wait_event("sort", sort_from, self_id, "", "", null, 2500)
	_check(not sort_event.is_empty(), "sort event missing")
	_check(await _wait_until(func() -> bool:
		var dust_stacks := 0
		for entry_item in _bag_items():
			if String(entry_item.get("item", "")) == "item.ember_dust":
				dust_stacks += 1
		return _bag_items().size() == 9 and dust_stacks == 1 and _stacked_count("item.ember_dust") == 11
	, 2500), "sort did not merge unlocked stacks: %s" % str(_bag_items()))
	_check(String((_bag_items()[0] as Dictionary).get("item", "")) != "item.ember_dust",
		"sort did not order equipment before materials")
	_check_stats_match("after sort")
	await _sleep_ms(100)
	await _capture("13_sorted_merged")
	# Split again and discard the 5-stack with two-step confirmation.
	_reset_panel_view(bag)
	dust_entry = _bag_entry_by_item("item.ember_dust")
	dust_id = String(dust_entry.get("id", ""))
	if not await _select_panel_item(bag, dust_id):
		return
	_tap_rect(bag.layout_rects()["action_split"] as Rect2)
	await process_frame
	_check(int(bag.get("split_count")) == 5, "split default count mismatch: %d" % int(bag.get("split_count")))
	var split_two_from := _events.size()
	_tap_rect(bag.layout_rects()["split_confirm"] as Rect2)
	var split_two := await _wait_event("split", split_two_from, self_id, "", "count", 5, 2500)
	_check(not split_two.is_empty(), "second split event missing")
	_check(await _wait_until(func() -> bool: return _bag_items().size() == 10, 2500),
		"second split did not add a stack")
	var partial_id := ""
	for entry_item in _bag_items():
		if String(entry_item.get("item", "")) == "item.ember_dust" and int(entry_item.get("count", 0)) == 5:
			partial_id = String(entry_item.get("id", ""))
	_check(not partial_id.is_empty(), "split-off dust stack missing")
	if not await _select_panel_item(bag, partial_id):
		return
	var discard_rect: Rect2 = bag.layout_rects()["action_discard"]
	_tap_rect(discard_rect)
	await process_frame
	_check(bool(bag.get("confirm_discard")), "first discard tap did not arm confirmation")
	await _sleep_ms(80)
	await _capture("14_discard_confirm")
	var discard_from := _events.size()
	_tap_rect(discard_rect)
	var discard_event := await _wait_event("discard", discard_from, self_id, "", "drop", partial_id, 2500)
	_check(not discard_event.is_empty() and int(discard_event.get("count", 0)) == 5,
		"partial discard event mismatch: " + str(discard_event))
	_check(await _wait_until(func() -> bool:
		return _bag_index_of_instance(partial_id) < 0 and _bag_items().size() == 9 \
			and _stacked_count("item.ember_dust") == 6
	, 2500), "discard snapshot mismatch: " + str(_bag_items()))
	_check_stats_match("after discard")
	var saved_equipment := _equipment().duplicate(true)
	var saved_bag := _bag_items().duplicate(true)
	var saved_growth := _self_growth().duplicate(true)
	var saved_actor_gear := _actor_gear_count(_world_actor())
	notes["audio_cues"] = {
		"enhance": _history_has("enhance"),
		"salvage": _history_has("salvage"),
		"use": _history_has("use"),
		"split": _history_has("split"),
		"lock": _history_has("lock"),
		"tap": _history_has("tap"),
		"cancel": _history_has("cancel"),
		"ready": _history_has("ready"),
	}
	_check(await _close_panel(), "panel did not close before leaving the city")
	await _capture("15_city_panel_closed")

	# Walk to the wilds, take real damage, then heal with a potion through the UI.
	var portal_route := await _walk_route([Vector2(-8.0, 5.0), Vector2(-15.0, 2.2), Vector2(-19.8, 1.5)], 32000,
		func() -> bool: return _portal_in_range("portal.city_to_wild"))
	_check(portal_route in ["stopped", "arrived"], "could not reach city wilds portal: " + portal_route)
	_check(await _wait_until(func() -> bool: return _portal_in_range("portal.city_to_wild"), 1500),
		"city portal did not enter interaction range")
	_check(_interact_target_id() == "portal.city_to_wild", "city portal not active interact target")
	var transfer_from := _events.size()
	_key_tap(KEY_E)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_WILDS), "portal did not reach wilds", 15000):
		return
	if not _bind_stage():
		_fail("stage missing after wilds transfer")
		return
	await process_frame
	await process_frame
	_check(link.map_id == MAP_WILDS, "wilds map mismatch: " + link.map_id)
	notes["wilds_transfer"] = {
		"transfer_ms": int(_events[-1].get("arrival_ms", 0)) if not _events.is_empty() else 0,
		"events": _events.size(),
		"from": transfer_from,
	}
	var pack_points: Array[Vector2] = [Vector2(-42.0, -1.5), Vector2(-31.5, -8.25), Vector2(-27.0, -8.5)]
	var pack_status := await _walk_route(pack_points, 18000,
		func() -> bool: return _nearest_monster_dist() <= 5.2)
	_check(pack_status != "dead" and pack_status != "timeout", "walk to wilds pack failed: " + pack_status)
	var hurt_ok := await _take_wilds_hit(12000)
	_check(hurt_ok, "wilds monster never damaged the character: hp=%d/%d" % [_self_hp(), _self_max_hp()])
	await _retreat_from_monsters(1600)
	var hurt_hp := _self_hp()
	_check(await _open_panel(), "panel did not open in the wilds")
	bag = _bag()
	await process_frame
	_reset_panel_view(bag)
	potion_entry = _bag_entry_by_item("item.health_potion")
	potion_id = String(potion_entry.get("id", ""))
	if not await _select_panel_item(bag, potion_id):
		return
	var potion_before := int(_entry_by_id(potion_id).get("count", 0))
	_check(String(bag.call("_primary_action")) == "use", "health potion should be usable while hurt")
	var potion_from := _events.size()
	_tap_rect(bag.layout_rects()["action_primary"] as Rect2)
	var potion_event := await _wait_event("use", potion_from, self_id, "", "drop", potion_id, 2500)
	_check(not potion_event.is_empty() and int(potion_event.get("amount", 0)) > 0,
		"potion use event mismatch: " + str(potion_event))
	var healed_hp := hurt_hp
	var heal_deadline := Time.get_ticks_msec() + 2500
	while Time.get_ticks_msec() < heal_deadline:
		if _self_hp() > hurt_hp and int(_entry_by_id(potion_id).get("count", 1)) == potion_before - 1:
			healed_hp = _self_hp()
			break
		await process_frame
	_check(healed_hp > hurt_hp, "potion did not heal or decrement stack: hp=%d was=%d entry=%s" % [_self_hp(), hurt_hp, str(_entry_by_id(potion_id))])
	await _sleep_ms(100)
	await _capture("16_wilds_potion")
	notes["potion_use"] = {
		"event": potion_event, "hurt_hp": hurt_hp, "healed_hp": healed_hp,
		"stack_before": potion_before, "stack_after": int(_entry_by_id(potion_id).get("count", 0)),
	}
	_check(await _close_panel(), "panel did not close in wilds")

	# Walk back to the city portal and return safely for the persisted checkpoint.
	var return_points: Array[Vector2] = [
		Vector2(-42.0, 0.0), Vector2(-46.0, 0.0), Vector2(-59.25, -1.5), Vector2(-62.0, -3.0),
	]
	var back_status := await _walk_route(return_points, 30000,
		func() -> bool: return _portal_in_range("portal.wild_to_city"))
	_check(back_status in ["stopped", "arrived"], "could not return to wilds portal: " + back_status)
	_check(await _wait_until(func() -> bool: return _portal_in_range("portal.wild_to_city"), 1500),
		"wilds portal did not enter interaction range")
	_key_tap(KEY_E)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_CITY), "return portal did not reach city", 15000):
		return
	if not _bind_stage():
		_fail("stage missing after city return")
		return
	await process_frame
	await process_frame
	_check(link.map_id == MAP_CITY, "return map mismatch: " + link.map_id)
	_check_stats_match("after return")
	var final_growth := _self_growth()
	_check(_currency(final_growth, "gold") == 8 and _currency(final_growth, "moon_essence") == 2,
		"final currencies mismatch: %s" % str(final_growth.get("currencies", {})))
	_check(int(final_growth.get("bag_capacity", 0)) == 220, "final capacity mismatch")
	_check(int(_entry_by_id("kit.1").get("enhance", 0)) == 1, "enhanced armor state lost after travel")
	_check(_bag_items().size() == 9, "final bag entry count mismatch: %d" % _bag_items().size())
	await _capture("17_city_return")
	await _open_panel()
	await _sleep_ms(120)
	await _capture("18_final_panel")
	await _close_panel()
	notes["initial"] = {
		"growth": final_growth.duplicate(true),
		"currencies": final_growth.get("currencies", {}),
		"bag_capacity": int(final_growth.get("bag_capacity", 0)),
		"equipment": _equipment().duplicate(true),
		"bag": _bag_items().duplicate(true),
		"set_equips": set_equips,
		"world_gear_count": _actor_gear_count(_world_actor()),
		"wilds_potion": notes.get("potion_use", {}),
		"world_frames": _frame_summary(),
		"audio": notes.get("audio_cues", {}),
		"saved_equipment": saved_equipment,
		"saved_bag": saved_bag,
		"saved_growth": saved_growth,
		"saved_actor_gear": saved_actor_gear,
	}
	_write("initial_receipt", notes["initial"])



func _stacked_count(item_id: String) -> int:
	var total := 0
	for entry_item in _bag_items():
		if String(entry_item.get("item", "")) == item_id:
			total += int(entry_item.get("count", 1))
	return total



func _claim_supply() -> bool:
	var approach := await _walk_route([Vector2(-2.0, -4.0), Vector2(1.19, -9.73)], 24000,
		func() -> bool: return _npc_in_range(NPC_QUARTERMASTER))
	if approach not in ["stopped", "arrived"]:
		_fail("could not reach quartermaster: " + approach)
		return false
	if _interact_target_id() != NPC_QUARTERMASTER:
		_fail("quartermaster was not the active interact target: " + _interact_target_id())
		return false
	var supply_from := _events.size()
	_tap_rect((hud.layout_rects()["interact"] as Rect2))
	var supply_event := await _wait_event("talk", supply_from, self_id, NPC_QUARTERMASTER, "reason", "supplied", 3000)
	if not _check(not supply_event.is_empty(), "supply talk event missing"):
		return false
	await _close_dialogue()
	return _check(await _wait_until(func() -> bool: return _bag_items().size() == 15, 2500),
		"supply kit did not stack into 15 bag entries: %d" % _bag_items().size())


func _tap_world_point(point: Vector2) -> void:
	_touch_serial += 1
	var index := _touch_serial
	_push_touch(index, true, point)
	_push_touch(index, false, point)


func _hud_drop_view(drop_id: String) -> Dictionary:
	for view in hud.drop_views:
		if String(view.get("id", "")) == drop_id:
			return view
	return {}


func _wait_drop_ready(drop_id: String, timeout_ms := 3000) -> bool:
	return await _wait_until(func() -> bool:
		return link.drops.has(drop_id) and not _hud_drop_view(drop_id).is_empty()
	, timeout_ms)


func _tap_drop_badge(drop_id: String) -> bool:
	var view := _hud_drop_view(drop_id)
	if view.is_empty():
		return false
	var anchor: Vector2 = hud.drop_anchor(view)
	if anchor == Vector2.INF:
		return false
	_tap_world_point(anchor)
	return true


func _walk_to_drop(drop_id: String, stop_distance: float, timeout_ms: int) -> String:
	var deadline := Time.get_ticks_msec() + timeout_ms
	_stick_begin()
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _self_alive():
			_stick_end()
			return "dead"
		if not link.drops.has(drop_id):
			_stick_end()
			return "gone"
		var drop: Dictionary = link.drops[drop_id]
		var position := _self_pos()
		var target := Vector2(float(drop.get("x", 0.0)), float(drop.get("z", 0.0)))
		var diff := target - position
		if diff.length() <= stop_distance:
			_stick_end()
			var settle := Time.get_ticks_msec() + 400
			while Time.get_ticks_msec() < settle and _self_alive() and link.drops.has(drop_id) \
					and not bool(_hud_drop_view(drop_id).get("in_range", false)):
				await process_frame
			await process_frame
			return "arrived"
		_stick_to_world(diff)
	_stick_end()
	return "timeout"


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


func _fight_monster(from_index: int, timeout_ms: int) -> Dictionary:
	var deadline := Time.get_ticks_msec() + timeout_ms
	_attack_hold_index = 61
	_attack_press(_attack_hold_index)
	_stick_begin()
	var death: Dictionary = {}
	while Time.get_ticks_msec() < deadline:
		await process_frame
		for index in range(from_index, _events.size()):
			var event: Dictionary = _events[index]
			var source := String(event.get("source", ""))
			if String(event.get("kind", "")) == "death" and not source.is_empty() \
					and not link.positions.has(source) and source != self_id:
				death = event
				break
		if not death.is_empty() or not _self_alive():
			break
		var nearest := _nearest_monster()
		if nearest.is_empty():
			break
		var position := _self_pos()
		var target := Vector2(float(nearest.get("x", 0.0)), float(nearest.get("z", 0.0)))
		if target.distance_to(position) > 1.35:
			_stick_to_world(target - position)
		else:
			_stick_to_world(Vector2.ZERO)
	_stick_end()
	_release_attack_hold()
	await process_frame
	return death


func _run_retry_use() -> void:
	sampler.reset()
	if not await _claim_supply():
		return
	var bag := await _open_bag_for_ui()
	if bag == null:
		return
	await process_frame
	_reset_panel_view(bag)
	var tome := _bag_entry_by_item("item.night_tome")
	var tome_id := String(tome.get("id", ""))
	if not await _select_panel_item(bag, tome_id):
		return
	_check(String(bag.call("_primary_action")) == "use", "tome primary action is not use")
	var generation_before := link.generation
	var use_from := _events.size()
	_tap_rect(bag.layout_rects()["action_primary"] as Rect2)
	var armed := await _wait_until(func() -> bool:
		return not (link.get("_inflight_ops") as Dictionary).is_empty()
	, 2500)
	_check(armed, "use request was not inflight before the cut")
	var inflight: Dictionary = link.get("_inflight_ops")
	var request_id := String(inflight.keys()[0]) if inflight.size() == 1 else ""
	_check(request_id != "", "unexpected inflight inventory ops: %s" % str(inflight.keys()))
	var cut_seen := await _wait_until(func() -> bool: return link.state != WorldConnection.State.ONLINE, 5000)
	_check(cut_seen, "proxy did not cut the connection after the use action")
	var pending_offline := (link.get("_inflight_ops") as Dictionary).has(request_id)
	var resumed := await _wait_until(func() -> bool:
		return link.state == WorldConnection.State.ONLINE and link.generation > generation_before
	, 12000)
	_check(resumed, "client did not reconnect after the inventory cut")
	var use_event := await _wait_event("use", use_from, self_id, "", "request", request_id, 6000)
	_check(not use_event.is_empty(), "replayed use confirmation missing for " + request_id)
	_check(String(use_event.get("reason", "")) == "duplicate",
		"retry confirmation was not marked duplicate: " + str(use_event))
	var settled := await _wait_until(func() -> bool:
		return _bag_index_of_instance(tome_id) < 0 and _bag_items().size() == 14 \
			and int(_self_growth().get("level", 0)) == 2 and int(_self_growth().get("xp", 0)) == 60
	, 3000)
	_check(settled, "tome use duplicated or lost across reconnect: %s" % str(_self_growth()))
	var confirmations: int = _count_events("use", use_from, self_id)
	_check(confirmations == 1, "expected one replayed use confirmation: %d" % confirmations)
	_check(not (link.get("_inflight_ops") as Dictionary).has(request_id), "inflight op stayed pending after replay")
	notes["retry"] = {
		"request_id": request_id, "generation_before": generation_before, "generation_after": link.generation,
		"pending_while_offline": pending_offline, "duplicate_confirmation": String(use_event.get("reason", "")) == "duplicate",
		"bag_size": _bag_items().size(), "level": int(_self_growth().get("level", 0)),
		"xp": int(_self_growth().get("xp", 0)), "confirmations": confirmations,
		"tome_removed": _bag_index_of_instance(tome_id) < 0,
		"use_event_tick": int(use_event.get("tick", 0)),
	}


func _run_fullbag() -> void:
	sampler.reset()
	var capacity := int(_self_growth().get("bag_capacity", 0))
	_check(capacity == 16, "fullbag scenario fixture capacity mismatch: %d" % capacity)
	if not await _claim_supply():
		return
	_check(_bag_items().size() == 15, "fullbag supply should fill 15/16 entries: %d" % _bag_items().size())
	var portal_route := await _walk_route([Vector2(-8.0, 5.0), Vector2(-15.0, 2.2), Vector2(-19.8, 1.5)], 32000,
		func() -> bool: return _portal_in_range("portal.city_to_wild"))
	_check(portal_route in ["stopped", "arrived"], "fullbag could not reach city portal: " + portal_route)
	_check(await _wait_until(func() -> bool: return _portal_in_range("portal.city_to_wild"), 1500),
		"fullbag city portal not in range")
	_key_tap(KEY_E)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_WILDS), "fullbag portal did not reach wilds", 15000):
		return
	if not _bind_stage():
		_fail("fullbag stage missing after wilds transfer")
		return
	await process_frame
	await process_frame
	_check(link.map_id == MAP_WILDS, "fullbag map mismatch: " + link.map_id)
	var pack_points: Array[Vector2] = [Vector2(-42.0, -1.5), Vector2(-31.5, -8.25), Vector2(-27.0, -8.5)]
	var pack_status := await _walk_route(pack_points, 18000,
		func() -> bool: return _nearest_monster_dist() <= 4.8)
	_check(pack_status != "dead" and pack_status != "timeout", "fullbag walk to pack failed: " + pack_status)
	var first_from := _events.size()
	var first_death := await _fight_monster(first_from, 18000)
	_check(not first_death.is_empty(), "fullbag first monster kill failed")
	var first_loot := _find_event("loot", first_from, "", self_id)
	if first_loot.is_empty():
		first_loot = await _wait_event("loot", first_from, "", self_id, "", null, 3000)
	var drop_one := String(first_loot.get("drop", ""))
	_check(drop_one != "" and await _wait_drop_ready(drop_one, 3000), "fullbag first drop missing")
	var arrived_one := await _walk_to_drop(drop_one, 1.5, 7000)
	_check(arrived_one == "arrived", "fullbag could not reach first drop: " + arrived_one)
	var pick_one_from := _events.size()
	_check(_tap_drop_badge(drop_one), "fullbag could not tap first drop")
	var pick_one := await _wait_event("pickup", pick_one_from, self_id, "", "drop", drop_one, 3000)
	_check(not pick_one.is_empty(), "fullbag first pickup failed")
	_check(await _wait_until(func() -> bool: return _bag_items().size() == 16, 2500),
		"fullbag bag did not reach 16/16: %d" % _bag_items().size())
	await _sleep_ms(100)
	await _capture("30_fullbag_full")
	var second_from := _events.size()
	var second_death := await _fight_monster(second_from, 18000)
	_check(not second_death.is_empty(), "fullbag second monster kill failed")
	var second_loot := _find_event("loot", second_from, "", self_id)
	if second_loot.is_empty():
		second_loot = await _wait_event("loot", second_from, "", self_id, "", null, 3000)
	var drop_two := String(second_loot.get("drop", ""))
	if drop_two == drop_one or drop_two.is_empty():
		for loot_event in _events:
			if String(loot_event.get("kind", "")) == "loot" and int(loot_event.get("seq", 0)) > int(second_from) \
					and String(loot_event.get("drop", "")) != drop_one:
				drop_two = String(loot_event.get("drop", ""))
				break
	_check(drop_two != "" and drop_two != drop_one and await _wait_drop_ready(drop_two, 3000),
		"fullbag second drop missing: " + drop_two)
	var arrived_two := await _walk_to_drop(drop_two, 1.5, 7000)
	_check(arrived_two == "arrived", "fullbag could not reach second drop: " + arrived_two)
	var denied_from := _events.size()
	_check(_tap_drop_badge(drop_two), "fullbag could not tap second drop")
	var denied := await _wait_event("denied", denied_from, self_id, "", "reason", "bag_full", 3000)
	_check(not denied.is_empty(), "fullbag pickup was not denied with bag_full")
	_check(link.drops.has(drop_two) and _bag_items().size() == 16,
		"fullbag denied pickup mutated the bag or drop")
	var bag := await _open_bag_for_ui()
	if bag == null:
		return
	await process_frame
	_reset_panel_view(bag)
	_check(int(bag.get("capacity")) == 16, "fullbag panel capacity mismatch")
	var dust := _bag_entry_by_item("item.ember_dust")
	var dust_id := String(dust.get("id", ""))
	if not await _select_panel_item(bag, dust_id):
		return
	_tap_rect(bag.layout_rects()["action_split"] as Rect2)
	await process_frame
	_check(bool(bag.get("split_mode")), "fullbag split mode did not open")
	var split_from := _events.size()
	_tap_rect(bag.layout_rects()["split_confirm"] as Rect2)
	var split_denied := await _wait_event("denied", split_from, self_id, "", "reason", "bag_full", 3000)
	_check(not split_denied.is_empty(), "fullbag split was not denied with bag_full")
	_check(_bag_items().size() == 16, "fullbag denied split mutated the bag")
	await _sleep_ms(100)
	await _capture("31_fullbag_split_denied")
	_reset_panel_view(bag)
	var greater := _bag_entry_by_item("item.greater_potion")
	var greater_id := String(greater.get("id", ""))
	if not await _select_panel_item(bag, greater_id):
		return
	var discard_rect: Rect2 = bag.layout_rects()["action_discard"]
	var discard_from := _events.size()
	_tap_rect(discard_rect)
	await process_frame
	_check(bool(bag.get("confirm_discard")), "fullbag discard did not arm confirmation")
	_tap_rect(discard_rect)
	var discard_event := await _wait_event("discard", discard_from, self_id, "", "drop", greater_id, 3000)
	_check(not discard_event.is_empty(), "fullbag discard failed")
	_check(await _wait_until(func() -> bool: return _bag_items().size() == 15, 2500),
		"fullbag discard did not free a slot")
	_check(await _close_panel(), "fullbag panel did not close")
	var recover_from := _events.size()
	_check(_tap_drop_badge(drop_two), "fullbag could not retry the denied drop")
	var picked := await _wait_event("pickup", recover_from, self_id, "", "drop", drop_two, 3000)
	_check(not picked.is_empty(), "fullbag pickup did not succeed after cleanup")
	_check(await _wait_until(func() -> bool:
		return _bag_items().size() == 16 and not link.drops.has(drop_two)
	, 2500), "fullbag recovery state mismatch")
	await _sleep_ms(100)
	await _capture("32_fullbag_recovered")
	var recovered_items: Array[String] = []
	for entry_item in _bag_items():
		recovered_items.append(String(entry_item.get("item", "")))
	notes["fullbag"] = {
		"capacity": capacity, "supply_entries": 15, "full_entries": 16,
		"first_drop": drop_one, "denied_drop": drop_two, "denied_reason": "bag_full",
		"split_denied_reason": "bag_full", "discarded_item": "item.greater_potion",
		"recovered_entries": _bag_items().size(), "recovered_items": recovered_items,
	}


func _run_resume() -> void:
	await process_frame
	await process_frame
	_check(await _wait_until(func() -> bool:
		return not _self_growth().is_empty() and int(_self_growth().get("defense", -1)) >= 0
	, 5000), "resumed growth state missing")
	var growth := _self_growth()
	var equipment := _equipment()
	var items := _bag_items()
	_check(int(growth.get("bag_capacity", 0)) == 220, "resumed bag capacity mismatch: %d" % int(growth.get("bag_capacity", 0)))
	_check(_currency(growth, "gold") == 8 and _currency(growth, "moon_essence") == 2,
		"resumed currencies mismatch: %s" % str(growth.get("currencies", {})))
	_check(int(growth.get("level", 0)) >= 2, "resumed level did not keep tome xp: %d" % int(growth.get("level", 0)))
	_check(String(equipment.get("armor", "")) == "kit.1" and String(equipment.get("helmet", "")) == "kit.2" \
		and String(equipment.get("boots", "")) == "kit.3" and String(equipment.get("belt", "")) == "kit.4",
		"resumed equipment mismatch: " + str(equipment))
	_check(int(_entry_by_id("kit.1").get("enhance", 0)) == 1, "resumed enhanced armor missing")
	_check(_bag_items().size() == 9, "resumed bag size mismatch: %d" % _bag_items().size())
	_check(_stacked_count("item.ember_dust") == 6 and _stacked_count("item.health_potion") == 2 \
		and _stacked_count("item.greater_potion") == 1 and _stacked_count("item.moon_shard") == 2,
		"resumed stack counts mismatch: %s" % str(_bag_items()))
	_check(_bag_entry_by_item("item.night_tome").is_empty(), "used tome reappeared after restart")
	_check(_bag_index_of_instance("kit.7") < 0 and _bag_index_of_instance("kit.10") < 0,
		"salvaged equipment reappeared after restart")
	_check_stats_match("resume")
	var actor := _world_actor()
	_check(actor != null and _actor_gear_count(actor) >= 4, "resumed world actor gear meshes missing")
	var bag := await _open_bag_for_ui()
	if bag == null:
		return
	await _sleep_ms(180)
	_check(int(bag.get("capacity")) == 220, "resumed panel capacity mismatch")
	var rects: Dictionary = bag.layout_rects()
	_check((rects["slots"] as Array).size() == 24, "resumed panel layout mismatch")
	if not await _select_panel_item(bag, "kit.1"):
		return
	var armor_entry := _entry_by_id("kit.1")
	var armor_def := _item_def("item.ashhide_vest")
	var compare: Dictionary = bag.call("_compare_info", armor_entry, armor_def)
	_check(String(compare.get("equipped_slot", "")) == "armor",
		"resumed armor compare did not resolve equipped slot: " + str(compare))
	await _sleep_ms(120)
	await _capture("20_resumed_panel")
	_check(await _close_panel(), "resumed panel did not close")
	await _sleep_ms(140)
	await _capture("21_resumed_world")
	notes["resume"] = {
		"growth": growth.duplicate(true),
		"equipment": equipment.duplicate(true),
		"bag": items.duplicate(true),
		"world_gear_count": _actor_gear_count(actor),
		"frames": _frame_summary(),
	}
	_write("resume_receipt", notes["resume"])
