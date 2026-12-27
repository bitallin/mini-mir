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
	if not bag.layout_rects().has("slots") or bag.window.expanded or (bag.filter_slot!="all" and bag._cell_of_entry(instance_id)<0):
		bag.open_panel(bag.self_state)
	var cell := int(bag.call("_cell_of_entry", instance_id))
	if cell < 0:
		# Equipped gear is only reachable through its paper-doll slot.
		var equipped_slot := String(bag.call("_equipped_slot_of", instance_id))
		var order := ["weapon", "helmet", "armor", "necklace", "bracelet_1", "bracelet_2",
			"ring_1", "ring_2", "belt", "boots", "medal"]
		var slot_index := order.find(equipped_slot)
		if slot_index < 0:
			_fail("instance %s is not visible on the current bag page" % instance_id)
			return
		bag.open_panel(bag.self_state,"basic")
		_tap_rect(bag.layout_rects().slot_rows[slot_index])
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


func _run() -> void:
	if not await _enter_and_wait_world():
		return
	if phase == "resume":
		await _run_resume()
		return
	sampler.reset()
	var growth := _self_growth()
	_check(int(growth.get("level", 0)) == 1, "fresh character level is not 1")
	_check(int(growth.get("attack", 0)) == BASE_ATTACK, "fresh attack is not %d" % BASE_ATTACK)
	_check(int(growth.get("defense", -1)) == 0, "fresh defense is not 0")
	_check(int(growth.get("max_hp", 0)) == BASE_MAX_HP, "fresh max_hp is not %d" % BASE_MAX_HP)
	_check(String(growth.get("equipped", "")) == "starter", "fresh starter weapon not equipped")
	_check(_equipment().get("weapon", "") == "starter", "fresh equipment map lacks weapon")
	_check(_bag_items().size() == 1, "fresh bag should hold only starter: %d" % _bag_items().size())
	_check(hud.get("has_growth") == true and int(hud.get("self_attack")) == BASE_ATTACK,
		"HUD identity did not show fresh growth")
	var actor := _world_actor()
	_check(actor != null and String(actor.get("weapon_asset")) == "asset.moss_iron_spear",
		"starter weapon mesh not attached to world actor")
	_check(_actor_gear_count(actor) == 0, "fresh character should have no gear meshes")
	await _capture("00_city_start")

	# Quartermaster Bran grants the one-time supply kit covering base slots.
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
	_check(dialogue_text.contains("军需补给") and dialogue_text.contains("已入行囊"),
		"supply dialogue missing kit copy: " + dialogue_text)
	await _sleep_ms(180)
	await _capture("01_supply_dialogue")
	await _close_dialogue()
	_check(await _wait_until(func() -> bool: return _bag_items().size() == 15, 2500),
		"supply kit did not add stacked items to bag: %d" % _bag_items().size())
	_check(_bag_index_of_instance("kit.1") >= 0 and _bag_index_of_instance("kit.10") >= 0,
		"supply kit instance ids missing")
	var rare_bracer := _entry_by_id("kit.7")
	var bracer_affixes: Array = rare_bracer.get("affixes", []) if rare_bracer.get("affixes", []) is Array else []
	_check(rare_bracer.get("item", "") == "item.emberforged_bracer" and bracer_affixes.size() == 1,
		"rare bracer did not roll one affix: %s" % str(rare_bracer))
	_check_stats_match("after supply")
	notes["supply"] = {
		"event": supply_event,
		"dialogue_text": dialogue_text,
		"bag_size": _bag_items().size(),
		"kit_instances": [_bag_index_of_instance("kit.1"), _bag_index_of_instance("kit.10")],
		"rare_bracer": rare_bracer.duplicate(true),
	}

	# Open the character panel and inspect layout and preview.
	sampler.reset()
	_check(await _open_panel(), "bag panel did not open with B")
	await _sleep_ms(200)
	var bag := _bag()
	var panel_rects: Dictionary = bag.layout_rects()
	var panel: Rect2 = panel_rects["panel"]
	_check(panel.position.x >= 0.0 and panel.position.y >= 0.0 \
		and panel.end.x <= 960.5 and panel.end.y <= 540.5,
		"panel is outside the 960x540 viewport: %s" % str(panel))
	_check(not panel_rects.has("slot_rows"), "unexpected paper doll")
	_check((panel_rects["slots"] as Array).size() == 24, "bag grid slot count is not 24")
	_check(String(bag.get("selected_id")) != "starter" and int(bag.call("_cell_of_entry", "starter")) < 0,
		"panel should list carried gear instead of the equipped starter weapon")
	bag.open_panel(bag.self_state,"basic")
	var preview_actor := _preview_actor()
	_check(preview_actor != null, "3D preview actor missing")
	_check(preview_actor != null and String(preview_actor.get("weapon_asset")) == "asset.moss_iron_spear",
		"preview actor lacks starter weapon")
	_check(_actor_gear_count(preview_actor) == 0, "preview actor should start without gear meshes")
	await _capture("02_panel_initial")

	# Select armor: compare card and appearance preview.
	var vest_index := _bag_index_of_instance("kit.1")
	_tap_instance(bag, panel_rects, "kit.1")
	await process_frame
	_check(int(bag.get("selected")) == vest_index, "tapping armor slot did not select it")
	_check(bool(bag.can_equip()), "armor should be equippable at level 1")
	_check(String(bag.call("_primary_action")) == "equip", "primary action should be equip")
	bag.open_panel(bag.self_state,"basic")
	_tap_rect(bag.layout_rects().main_tabs[2])
	var choices:Array=bag.window.collection(bag)
	for i in choices.size():
		if choices[i].id=="item.ashhide_vest":
			_tap_rect(bag.layout_rects().fashion_items[i])
	await _sleep_ms(220)
	_check(bag._character_panel.fashion_choice_set, "appearance preview toggle did not turn on")
	_check(_actor_gear_count(preview_actor) == 1 \
		and _actor_gear_signature(preview_actor).contains("asset.gear_ash_vest"),
		"appearance preview did not show selected armor: " + _actor_gear_signature(preview_actor))
	await _capture("03_preview_armor")
	_tap_instance(bag,panel_rects,"kit.1")

	# Equip armor and verify authoritative stats and exterior.
	var equip_event := await _equip_selected("armor", "item.ashhide_vest", "equip armor")
	_check(await _wait_until(func() -> bool:
		return String(_equipment().get("armor", "")) == "kit.1" \
			and int(_self_growth().get("defense", 0)) == 4 \
			and int(_self_growth().get("max_hp", 0)) == 132
	, 2500), "server state did not apply armor stats: %s" % str(_self_growth()))
	_check_stats_match("after armor")
	_check(_actor_gear_count(actor) == 1 and _actor_gear_signature(actor).contains("asset.gear_ash_vest"),
		"world actor did not show equipped armor exterior: " + _actor_gear_signature(actor))
	_check(_actor_gear_count(preview_actor) == 1, "preview actor lost armor after equip")
	_check(_floater_has("已穿戴 · 烬皮胸甲"), "equip float text missing")
	await _sleep_ms(140)
	await _capture("04_equipped_armor_panel")

	# Target the empty left ring slot from the paper doll, then equip both rings.
	bag.open_panel(bag.self_state,"basic")
	var slot_rows: Array = bag.layout_rects()["slot_rows"]
	_tap_rect((slot_rows as Array)[6])
	await process_frame
	_check(String(bag.get("selected_slot")) == "ring_1", "tapping left ring slot did not target ring_1")
	_check(int(bag.get("selected")) == -1, "empty slot target should clear bag selection")
	await _sleep_ms(80)
	await _capture("05_empty_slot_target")
	var ring_one_index := _bag_index_of_instance("kit.8")
	_tap_instance(bag, panel_rects, "kit.8")
	await process_frame
	_check(int(bag.get("selected")) == ring_one_index and String(bag.get("selected_slot")) == "ring_1",
		"ring selection did not keep the targeted slot")
	var ring_event_one := await _equip_selected("ring_1", "item.ashcopper_ring", "equip ring_1")
	_check(await _wait_until(func() -> bool: return String(_equipment().get("ring_1", "")) == "kit.8", 2500),
		"ring_1 equip did not apply")
	_check_stats_match("after ring_1")
	bag.open_panel(bag.self_state,"basic")
	_tap_rect((slot_rows as Array)[7])
	await process_frame
	_check(String(bag.get("selected_slot")) == "ring_2", "tapping right ring slot did not target ring_2")
	var ring_two_index := _bag_index_of_instance("kit.9")
	_tap_instance(bag, panel_rects, "kit.9")
	await process_frame
	_check(String(bag.get("selected_slot")) == "ring_2", "second ring lost targeted ring_2 slot")
	var ring_event_two := await _equip_selected("ring_2", "item.ashcopper_ring", "equip ring_2")
	_check(await _wait_until(func() -> bool: return String(_equipment().get("ring_2", "")) == "kit.9", 2500),
		"ring_2 equip did not apply")
	_check_stats_match("after dual rings")
	await _sleep_ms(120)
	await _capture("06_dual_rings")

	# Rare bracer with rolled affix: detail card shows affix, equip applies it.
	var bracer_index := _bag_index_of_instance("kit.7")
	_tap_instance(bag, panel_rects, "kit.7")
	await process_frame
	_check(int(bag.get("selected")) == bracer_index and String(bag.get("selected_slot")) == "",
		"rare bracer selection did not clear incompatible slot target")
	await _sleep_ms(100)
	await _capture("07_affix_detail")
	var bracer_event := await _equip_selected("bracelet_1", "item.emberforged_bracer", "equip rare bracer")
	_check(await _wait_until(func() -> bool: return String(_equipment().get("bracelet_1", "")) == "kit.7", 2500),
		"rare bracer equip did not apply")
	_check_stats_match("after rare bracer")
	var equipped_bracer := _entry_by_id("kit.7")
	var equipped_affixes: Array = equipped_bracer.get("affixes", []) if equipped_bracer.get("affixes", []) is Array else []
	_check(equipped_affixes.size() == 1, "equipped bracer lost its rolled affix")
	_check(_actor_gear_signature(actor).contains("asset.gear_ash_bracer"),
		"world actor missing bracer exterior: " + _actor_gear_signature(actor))
	await _sleep_ms(120)
	await _capture("08_affix_equipped")

	# Level-gated rare medal: UI blocks equip and server denies direct action.
	var medal_index := _bag_index_of_instance("kit.10")
	_tap_instance(bag, panel_rects, "kit.10")
	await process_frame
	_check(int(bag.get("selected")) == medal_index, "medal selection failed")
	_check(not bool(bag.can_equip()), "level-gated medal should not be equippable at level 1")
	_check(String(bag.call("_primary_action")) == "disabled", "medal primary action should be disabled")
	var gate_from := _events.size()
	_tap_rect(bag.layout_rects()["equip"])
	await _sleep_ms(240)
	_check(_find_event("equip", gate_from, self_id).is_empty(), "disabled level-gate equip emitted a request")
	await _capture("09_level_gate")
	_check(await _close_panel(), "panel did not close with Escape")
	var deny_from := _events.size()
	link.request_equip("kit.10")
	var level_denial := await _wait_event("denied", deny_from, self_id, "", "reason", "level_too_low", 2500)
	_check(not level_denial.is_empty() and String(level_denial.get("drop", "")) == "kit.10",
		"server did not deny level-gated equip: " + str(level_denial))
	_check(_floater_has("等级不足"), "level_too_low float text missing")
	var wrong_from := _events.size()
	link.request_equip("kit.1", "ring_1")
	var wrong_denial := await _wait_event("denied", wrong_from, self_id, "", "reason", "wrong_slot", 2500)
	_check(not wrong_denial.is_empty(), "server did not deny mismatched preferred slot")
	var unequip_deny_from := _events.size()
	link.request_unequip("kit.10")
	var not_equipped := await _wait_event("denied", unequip_deny_from, self_id, "", "reason", "not_equipped", 2500)
	_check(not not_equipped.is_empty(), "server did not deny unequip of unequipped item")

	# Unequip armor from the paper doll, verify stats and exterior revert.
	_check(await _open_panel(), "panel did not reopen")
	await _sleep_ms(120)
	panel_rects = bag.layout_rects()
	bag.open_panel(bag.self_state,"basic")
	slot_rows = bag.layout_rects()["slot_rows"]
	_tap_rect((slot_rows as Array)[2])
	await process_frame
	_check(String(bag.get("selected_slot")) == "armor" and int(bag.get("selected")) == _bag_index_of_instance("kit.1"),
		"tapping equipped armor slot did not select the item")
	_check(String(bag.call("_primary_action")) == "unequip", "equipped item primary action should be unequip")
	await _capture("10_equipped_selected")
	var unequip_from := _events.size()
	_tap_rect(bag.layout_rects()["equip"])
	var unequip_event := await _wait_event("unequip", unequip_from, self_id, "", "drop", "kit.1", 2500)
	_check(not unequip_event.is_empty() and String(unequip_event.get("slot", "")) == "armor" \
		and String(unequip_event.get("item", "")) == "item.ashhide_vest",
		"unequip event mismatch: " + str(unequip_event))
	_check(await _wait_until(func() -> bool: return not _equipment().has("armor"), 2500),
		"unequip did not clear armor slot")
	_check_stats_match("after unequip armor")
	_check(not _actor_gear_signature(actor).contains("asset.gear_ash_vest"),
		"world actor still shows unequipped armor: " + _actor_gear_signature(actor))
	_check(_floater_has("已卸下 · 烬皮胸甲"), "unequip float text missing")
	await _sleep_ms(120)
	await _capture("11_after_unequip")

	# Re-equip armor and fill remaining base slots for the full-loadout capture.
	var armor_index := _bag_index_of_instance("kit.1")
	_tap_instance(bag, panel_rects, "kit.1")
	await process_frame
	await _equip_selected("armor", "item.ashhide_vest", "re-equip armor")
	_check(await _wait_until(func() -> bool: return String(_equipment().get("armor", "")) == "kit.1", 2500),
		"armor re-equip did not apply")
	var fill_steps: Array = [
		["kit.2", "helmet", "item.ashhide_helm"],
		["kit.3", "boots", "item.ashhide_boots"],
		["kit.4", "belt", "item.ashhide_belt"],
		["kit.5", "necklace", "item.ashbead_amulet"],
		["kit.6", "bracelet_2", "item.ashhide_bracer"],
	]
	var fill_events: Array[Dictionary] = []
	for step in fill_steps:
		var step_instance := String(step[0])
		var step_slot := String(step[1])
		var step_item := String(step[2])
		var index := _bag_index_of_instance(step_instance)
		_check(index >= 0, "fill step missing instance " + step_instance)
		_tap_instance(bag, panel_rects, step_instance)
		await process_frame
		var step_event := await _equip_selected(step_slot, step_item, "equip " + step_slot)
		fill_events.append(step_event)
		_check(await _wait_until(func() -> bool: return String(_equipment().get(step_slot, "")) == step_instance, 2500),
			"fill step did not apply: " + step_slot)
	_check_stats_match("full loadout")
	await _sleep_ms(200)
	await _capture("12_full_loadout_panel")
	notes["panel_frames"] = _frame_summary()
	var equipment_before_discard := _equipment().duplicate(true)
	var full_growth := _self_growth().duplicate(true)
	var full_gear_signature := _actor_gear_signature(actor)
	var full_gear_count := _actor_gear_count(actor)
	var full_preview_count := _actor_gear_count(preview_actor)
	_check(full_gear_count >= 7, "full loadout world gear mesh count low: %d" % full_gear_count)
	_check(full_preview_count >= 7, "full loadout preview gear mesh count low: %d" % full_preview_count)

	# Discard protections and confirmed discard of the level-gated medal.
	var starter_index := _bag_index_of_instance("starter")
	_tap_instance(bag, panel_rects, "starter")
	await process_frame
	var protected_from := _events.size()
	if not bag.window.expanded:
		_tap_rect(bag.layout_rects().more)
	_tap_rect(bag.layout_rects()["discard"])
	await _sleep_ms(160)
	_check(not bool(bag.get("confirm_discard")) and _find_event("discard", protected_from, self_id).is_empty(),
		"starter weapon discard was armed or sent")
	var equipped_ring_index := _bag_index_of_instance("kit.8")
	_tap_instance(bag, panel_rects, "kit.8")
	await process_frame
	var equipped_discard_from := _events.size()
	if not bag.window.expanded:
		_tap_rect(bag.layout_rects().more)
	_tap_rect(bag.layout_rects()["discard"])
	await _sleep_ms(160)
	_check(not bool(bag.get("confirm_discard")) and _find_event("discard", equipped_discard_from, self_id).is_empty(),
		"equipped ring discard was armed or sent")
	var medal_index_now := _bag_index_of_instance("kit.10")
	_tap_instance(bag, panel_rects, "kit.10")
	await process_frame
	var discard_from := _events.size()
	if not bag.window.expanded:
		_tap_rect(bag.layout_rects().more)
	_tap_rect(bag.layout_rects()["discard"])
	await process_frame
	_check(bool(bag.get("confirm_discard")), "first discard tap did not arm confirmation")
	await _capture("14_discard_confirm")
	if not bag.window.expanded:
		_tap_rect(bag.layout_rects().more)
	_tap_rect(bag.layout_rects()["discard"])
	var discard_event := await _wait_event("discard", discard_from, self_id, "", "drop", "kit.10", 2500)
	_check(not discard_event.is_empty() and String(discard_event.get("item", "")) == "item.emberforged_medal",
		"discard event mismatch: " + str(discard_event))
	_check(await _wait_until(func() -> bool: return _bag_items().size() == 14, 2500),
		"discard did not shrink the bag to 14 items")
	_check(_bag_index_of_instance("kit.10") == -1, "discarded medal still in bag")
	_check(await _close_panel(), "panel did not close after discard")
	await _sleep_ms(180)
	await _capture("13_world_full_loadout")
	_check_stats_match("final")
	var equipment_unchanged := _equipment().size() == equipment_before_discard.size()
	if equipment_unchanged:
		for slot in equipment_before_discard.keys():
			if String(_equipment().get(slot, "")) != String(equipment_before_discard[slot]):
				equipment_unchanged = false
				break
	_check(equipment_unchanged, "discard mutated equipment map")
	_check(_actor_gear_signature(actor) == full_gear_signature, "world exterior changed after discard")
	notes["initial"] = {
		"growth": _self_growth().duplicate(true),
		"equipment": _equipment().duplicate(true),
		"bag": _bag_items().duplicate(true),
		"world_gear_signature": _actor_gear_signature(actor),
		"world_gear_count": _actor_gear_count(actor),
		"preview_gear_count": _actor_gear_count(preview_actor),
		"events": {
			"armor": equip_event,
			"ring_1": ring_event_one,
			"ring_2": ring_event_two,
			"bracer": bracer_event,
			"unequip": unequip_event,
			"discard": discard_event,
			"level_denial": level_denial,
			"wrong_slot": wrong_denial,
			"not_equipped": not_equipped,
		},
		"fill_events": fill_events,
		"supply": notes.get("supply", {}),
		"full_growth": full_growth,
		"world_frames": _frame_summary(),
		"audio": {
			"equip_ready": _history_has("ready"),
			"unequip_cancel": _history_has("cancel"),
			"discard_tap": _history_has("tap"),
		},
	}
	_write("initial_receipt", notes["initial"])


func _run_resume() -> void:
	await process_frame
	await process_frame
	_check(await _wait_until(func() -> bool:
		return not _self_growth().is_empty() and int(_self_growth().get("defense", -1)) >= 0
	, 4000), "resumed growth state missing")
	var growth := _self_growth()
	var equipment := _equipment()
	var items := _bag_items()
	_check(int(growth.get("level", 0)) == 1, "resumed level mismatch")
	_check(int(growth.get("attack", 0)) > BASE_ATTACK,
		"resumed attack missing equipped bonuses: %d" % int(growth.get("attack", 0)))
	_check(_check_expected_resume(growth, equipment, items),
		"resumed stats/equipment mismatch: %s equipment=%s bag=%d" % [str(growth), str(equipment), items.size()])
	_check(String(growth.get("equipped", "")) == "starter", "resumed weapon slot mismatch")
	_check(items.size() == 14, "resumed bag size should be 14: %d" % items.size())
	_check(_bag_index_of_instance("kit.10") == -1, "discarded medal reappeared after restart")
	_check(String(equipment.get("armor", "")) == "kit.1" and String(equipment.get("ring_1", "")) == "kit.8" \
		and String(equipment.get("ring_2", "")) == "kit.9" and String(equipment.get("bracelet_1", "")) == "kit.7",
		"resumed equipment map mismatch: " + str(equipment))
	var bracer := _entry_by_id("kit.7")
	var affixes: Array = bracer.get("affixes", []) if bracer.get("affixes", []) is Array else []
	_check(affixes.size() == 1, "resumed bracer affix missing")
	var actor := _world_actor()
	_check(actor != null, "resumed world actor missing")
	_check(_actor_gear_count(actor) >= 7, "resumed world actor gear meshes missing: %d" % _actor_gear_count(actor))
	var gear_signature := _actor_gear_signature(actor)
	_check(gear_signature.contains("asset.gear_ash_vest") and gear_signature.contains("asset.gear_ash_bracer") \
		and gear_signature.contains("asset.gear_ash_helm"),
		"resumed world exterior mismatch: " + gear_signature)
	_check_stats_match("resume")
	await _capture("21_resumed_world")
	_check(await _open_panel(), "resumed panel did not open")
	await _sleep_ms(240)
	var bag := _bag()
	var rects: Dictionary = bag.layout_rects()
	bag.open_panel(bag.self_state,"basic")
	var preview_actor := _preview_actor()
	_check(preview_actor != null, "resumed preview actor missing")
	_check(_actor_gear_count(preview_actor) >= 7,
		"resumed preview gear meshes missing: %d" % _actor_gear_count(preview_actor))
	_check(_actor_gear_signature(preview_actor).contains("asset.gear_ash_vest"),
		"resumed preview signature mismatch: " + _actor_gear_signature(preview_actor))
	# Equipped armor slot resolves to kit.1; selecting the slot highlights it.
	var slot_rows: Array = bag.layout_rects()["slot_rows"]
	_tap_rect((slot_rows as Array)[2])
	await process_frame
	_check(String(bag.get("selected_slot")) == "armor" and int(bag.get("selected")) == _bag_index_of_instance("kit.1"),
		"resumed equipped slot selection failed")
	await _capture("20_resumed_panel")
	notes["resume"] = {
		"growth": growth.duplicate(true),
		"equipment": equipment.duplicate(true),
		"bag": items.duplicate(true),
		"world_gear_signature": gear_signature,
		"world_gear_count": _actor_gear_count(actor),
		"preview_gear_signature": _actor_gear_signature(preview_actor),
		"preview_gear_count": _actor_gear_count(preview_actor),
		"frames": _frame_summary(),
	}
	_write("resume_receipt", notes["resume"])


func _check_expected_resume(growth: Dictionary, equipment: Dictionary, items: Array) -> bool:
	var attack := BASE_ATTACK
	var defense := 0
	var max_hp := BASE_MAX_HP
	for slot in equipment.keys():
		var instance := String(equipment[slot])
		var found := {}
		for entry_item in items:
			if entry_item is Dictionary and String((entry_item as Dictionary).get("id", "")) == instance:
				found = entry_item
				break
		if found.is_empty():
			return false
		var definition := _item_def(String(found.get("item", "")))
		if definition.is_empty():
			return false
		var totals := _entry_contributions(found, definition)
		attack += totals[0]
		defense += totals[1]
		max_hp += totals[2]
	var set_totals := _set_bonus_totals(equipment, items)
	attack += set_totals[0]
	defense += set_totals[1]
	max_hp += set_totals[2]
	return int(growth.get("attack", -1)) == attack and int(growth.get("defense", -1)) == defense \
		and int(growth.get("max_hp", -1)) == max_hp
