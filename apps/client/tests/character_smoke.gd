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
		print("PASS character smoke " + phase)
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
			_fail("%s: breakdown %s total=%d but stats=%d (%s)" % [label, key, total, int(stats.get(key, 0)), str(sources)])
			return false
	var defense := int(stats.get("defense", 0))
	var expected_reduction := int(round(100.0 * float(defense) / float(100 + maxi(0, defense))))
	if int(stats.get("defense_reduction", 0)) != expected_reduction:
		_fail("%s: defense_reduction=%d expected %d" % [label, int(stats.get("defense_reduction", 0)), expected_reduction])
		return false
	var max_hp := int(stats.get("max_hp", 0))
	var reduction := clampi(int(stats.get("damage_reduction", 0)), 0, 90)
	var expected_hp := int(round(float(max_hp) / maxf(0.01, (1.0 - float(expected_reduction) / 100.0) * (1.0 - float(reduction) / 100.0))))
	if absi(int(stats.get("effective_hp", 0)) - expected_hp) > 1:
		_fail("%s: effective_hp=%d expected ~%d" % [label, int(stats.get("effective_hp", 0)), expected_hp])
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


func _run() -> void:
	if not await _enter_and_wait_world():
		return
	if phase == "resume":
		await _run_resume()
		return
	sampler.reset()
	notes["phase"] = "initial"
	var fresh := _self_growth().duplicate(true)
	_check(int(fresh.get("level", 0)) == 1, "fresh level is not 1")
	_check(int(fresh.get("attack", 0)) == BASE_ATTACK, "fresh attack is not %d" % BASE_ATTACK)
	_check(int(fresh.get("defense", -1)) == 0, "fresh defense is not 0")
	_check(int(fresh.get("max_hp", 0)) == BASE_MAX_HP, "fresh max_hp is not %d" % BASE_MAX_HP)
	_check(int(fresh.get("max_mp", 0)) == 60, "fresh max_mp is not 60: %d" % int(fresh.get("max_mp", 0)))
	_check(_skill_level("skill.flame_wheel") == 1, "fresh character lacks starting skill")
	_check(int(fresh.get("skill_points", -1)) == 1, "fresh skill points mismatch")
	_check((fresh.get("quickbar", []) as Array).size() == 4 and String((fresh.get("quickbar", []) as Array)[0]) == "skill.flame_wheel",
		"fresh quickbar mismatch: %s" % str(fresh.get("quickbar")))
	_check((fresh.get("titles", []) as Array).has("title.night_watch") and String(fresh.get("title", "")) == "title.night_watch",
		"fresh title mismatch")
	_check(bool(fresh.get("fashion_show", false)), "fresh fashion_show should default true")
	_check(String(fresh.get("pk_mode", "")) == "peace" and int(fresh.get("pk_value", -1)) == 0,
		"fresh PK state mismatch")
	_check(int(fresh.get("talent_points", -1)) == 1 and int(fresh.get("talent_points_total", -1)) == 1,
		"fresh talent points mismatch: %s" % str(fresh))
	_check(_check_stats_consistent("fresh"), "fresh stats inconsistent")
	_check(String(hud.get("self_title")) == "title.night_watch", "HUD title did not follow fresh growth")
	await _capture("00_city_start")

	# Claim the supply kit (same real entry as the equipment slice).
	var approach := await _walk_route([Vector2(-2.0, -4.0), Vector2(1.19, -9.73)], 24000,
		func() -> bool: return _npc_in_range(NPC_QUARTERMASTER))
	_check(approach in ["stopped", "arrived"], "could not reach quartermaster: " + approach)
	_check(_interact_target_id() == NPC_QUARTERMASTER, "quartermaster was not the active target: " + _interact_target_id())
	var supply_from := _events.size()
	var hud_rects: Dictionary = hud.layout_rects()
	_tap_rect(hud_rects["interact"])
	var supply_event := await _wait_event("talk", supply_from, self_id, NPC_QUARTERMASTER, "reason", "supplied", 3000)
	_check(not supply_event.is_empty(), "supply talk event missing")
	_check(bool(hud.get("dialogue_visible")), "supply dialogue did not open")
	await _sleep_ms(140)
	await _capture("01_supply_dialogue")
	await _close_dialogue()
	_check(await _wait_until(func() -> bool: return _bag_items().size() == 15, 2500),
		"supply kit did not fill bag to 15 entries: %d" % _bag_items().size())

	# Open character panel: verify the two separate entry points.
	_check(await _open_panel(), "character panel did not open")
	await _sleep_ms(180)
	var bag := _bag()
	var rects: Dictionary = bag.layout_rects()
	var panel_rect: Rect2 = rects["panel"]
	_check(panel_rect.position.x >= 0.0 and panel_rect.position.y >= 0.0 \
		and panel_rect.end.x <= 960.5 and panel_rect.end.y <= 540.5,
		"panel outside viewport: %s" % str(panel_rect))
	_check(rects.slots.size()==24 and not rects.has("main_tabs"),"incorrect inventory layout")
	bag.open_panel(bag.self_state,"basic")
	rects = bag.layout_rects()
	_check(rects.main_tabs.size()==4 and rects.slot_rows.size()==12,"incorrect paper doll")
	_check(_preview_actor() != null, "3D preview actor missing")
	await _capture("02_equipment_panel")

	# Select armor, inspect compare card, equip and verify authoritative stats/exterior.
	var armor_index := _bag_index_of_instance("kit.1")
	if not await _select_panel_item(bag, "kit.1"):
		return
	_check(int(bag.get("selected")) == armor_index or String(bag.get("selected_id")) == "kit.1", "armor selection mismatch")
	var armor_entry := _entry_by_id("kit.1")
	var armor_def := _item_def("item.ashhide_vest")
	var compare: Dictionary = bag.call("_compare_info", armor_entry, armor_def)
	_check(String(compare.get("equipped_slot", "")) == "", "empty armor slot compare mismatch: %s" % str(compare))
	await _sleep_ms(100)
	await _capture("03_equipment_compare")
	var equip_from := _events.size()
	var equip_event := await _equip_selected("armor", "item.ashhide_vest", "equip armor")
	_check(await _wait_until(func() -> bool:
		return String(_equipment().get("armor", "")) == "kit.1" \
			and int(_self_growth().get("defense", 0)) == 4 and int(_self_growth().get("max_hp", 0)) == 132
	, 2500), "server state did not apply armor stats: %s" % str(_self_growth()))
	_check(_check_stats_consistent("equipped armor"), "stats inconsistent after equip")
	var actor := _world_actor()
	_check(actor != null and _actor_gear_signature(actor).contains("asset.gear_ash_vest"),
		"world exterior missing armor: " + _actor_gear_signature(actor))
	var preview_actor := _preview_actor()
	_check(preview_actor != null and _actor_gear_count(preview_actor) >= 1, "preview exterior missing armor")
	_check(_floater_has("已穿戴"), "equip float missing")
	await _sleep_ms(120)
	await _capture("04_equipment_equipped")

	# Unequip via paper doll to prove realtime stats rollback and exterior restore.
	bag.open_panel(bag.self_state,"basic")
	rects = bag.layout_rects()
	_tap_rect((rects["slot_rows"] as Array)[2])
	rects = bag.layout_rects()
	await process_frame
	_check(String(bag.get("selected_slot")) == "armor", "paper doll armor slot not targeted")
	_check(String(bag.call("_primary_action")) == "unequip", "equipped armor action should be unequip")
	var unequip_from := _events.size()
	_tap_rect(rects["equip"])
	var unequip_event := await _wait_event("unequip", unequip_from, self_id, "", "drop", "kit.1", 2500)
	_check(not unequip_event.is_empty() and String(unequip_event.get("slot", "")) == "armor",
		"unequip event mismatch: " + str(unequip_event))
	_check(await _wait_until(func() -> bool:
		return not _equipment().has("armor") and int(_self_growth().get("defense", -1)) == 0 \
			and int(_self_growth().get("max_hp", 0)) == 120
	, 2500), "unequip did not restore base stats")
	_check(_check_stats_consistent("unequipped armor"), "stats inconsistent after unequip")
	_check(not _actor_gear_signature(actor).contains("asset.gear_ash_vest"), "world actor kept armor after unequip")

	# Salvage spare gear through the real protocol to fund the character systems
	# (2 rares + 7 commons = 144 gold; armor kit.1 and starter weapon remain).
	var salvage_ids: Array[String] = []
	for index in range(2, 11):
		salvage_ids.append("kit.%d" % index)
	var salvage_from := _events.size()
	_check(link.request_salvage(salvage_ids, true), "salvage request was rejected locally")
	var salvage_event := await _wait_event("salvage", salvage_from, self_id, "", "count", 9, 4000)
	_check(not salvage_event.is_empty() and int(salvage_event.get("gold", 0)) == 144 \
		and int(salvage_event.get("moon_essence", 0)) == 2,
		"salvage event mismatch: " + str(salvage_event))
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		return _currency(growth, "gold") == 144 and _currency(growth, "moon_essence") == 2 \
			and _bag_items().size() == 7 and _bag_index_of_instance("kit.7") < 0
	, 3500), "salvage snapshot mismatch: bag=%d currencies=%s" % [_bag_items().size(), str(_self_growth().get("currencies"))])
	await _sleep_ms(80)
	await _capture("05_equipment_after_salvage")

	# Use Night Tome to reach level 2: unlock artifact, skill/talent points, MP growth.
	var tome_entry := _bag_entry_by_item("item.night_tome")
	_check(not tome_entry.is_empty(), "night tome missing before use")
	var tome_instance := String(tome_entry.get("id", ""))
	var use_from := _events.size()
	_check(link.request_use(tome_instance), "tome use request rejected")
	var tome_event := await _wait_event("use", use_from, self_id, "", "item", "item.night_tome", 3000)
	_check(not tome_event.is_empty() and int(tome_event.get("amount", 0)) == 120,
		"tome use event mismatch: " + str(tome_event))
	var artifact_unlock := await _wait_event("artifact", use_from, self_id, "", "reason", "unlocked", 2500)
	_check(not artifact_unlock.is_empty() and String(artifact_unlock.get("artifact", "")) == "artifact.moon_heart",
		"artifact unlock event missing: " + str(artifact_unlock))
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		return int(growth.get("level", 0)) == 2 and int(growth.get("xp", -1)) == 60 \
			and int(growth.get("xp_next", 0)) == 100 and int(growth.get("max_mp", 0)) == 70 \
			and int(growth.get("skill_points", -1)) == 2 and int(growth.get("talent_points", 0)) == 2 \
			and _bag_entry_by_item("item.night_tome").is_empty()
	, 3000), "level 2 state mismatch: %s" % str(_self_growth()))
	_check(_self_max_mp() == 70 and int(_self_state().get("hp", 0)) == _self_max_hp(),
		"fight state did not follow level 2: %s" % str(_self_state()))
	_check(_check_stats_consistent("level 2"), "stats inconsistent at level 2")

	# Re-equip armor after level 2 and verify HUD growth mirror.
	if not await _select_panel_item(bag, "kit.1"):
		return
	var reequip_event := await _equip_selected("armor", "item.ashhide_vest", "re-equip armor")
	_check(await _wait_until(func() -> bool:
		return String(_equipment().get("armor", "")) == "kit.1" and int(_self_growth().get("max_hp", 0)) == 152
	, 2500), "re-equip armor stats mismatch: %s" % str(_self_growth()))
	_check(_check_stats_consistent("re-equipped armor at level 2"), "stats inconsistent after re-equip")
	_check(int(hud.get("self_attack")) == int(_self_growth().get("attack", 0)) \
		and int(hud.get("self_max_mp")) == 70, "HUD did not mirror growth")

	# Skills tab: learn, upgrade, assign quickbar, passive denial.
	if not await _tap_main_tab("skills"):
		_fail("could not switch to skills tab")
		return
	await _sleep_ms(100)
	await _capture("06_skills_initial")
	rects = bag.layout_rects()
	var iron_index := _skill_index(bag, "skill.iron_vow")
	_check(iron_index >= 0 and iron_index < (rects["skill_rows"] as Array).size(), "iron_vow row missing: %d" % iron_index)
	_tap_rect((rects["skill_rows"] as Array)[iron_index])
	await process_frame
	var panel: Variant = _shadow_panel()
	_check(panel != null and String(panel.get("skills_selected")) == "skill.iron_vow", "iron_vow not selected")
	await _sleep_ms(80)
	await _capture("07_skill_iron_vow_detail")
	var learn_from := _events.size()
	_tap_rect(rects["skill_learn"])
	var learn_event := await _wait_event("skill_learn", learn_from, self_id, "", "skill", "skill.iron_vow", 3000)
	_check(not learn_event.is_empty() and int(learn_event.get("level", 0)) == 1 \
		and int(learn_event.get("points", -1)) == 1 and int(learn_event.get("gold", 0)) == 30,
		"learn iron_vow event mismatch: " + str(learn_event))
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		return _skill_level("skill.iron_vow") == 1 and int(growth.get("skill_points", -1)) == 1 \
			and _currency(growth, "gold") == 114
	, 2500), "learn skill state mismatch: %s" % str(_self_growth()))
	await _sleep_ms(80)
	await _capture("08_skill_iron_vow_learned")

	# Upgrade flame wheel to level 2.
	rects = bag.layout_rects()
	var flame_index := _skill_index(bag, "skill.flame_wheel")
	_tap_rect((rects["skill_rows"] as Array)[flame_index])
	await process_frame
	var upgrade_from := _events.size()
	_tap_rect(rects["skill_learn"])
	var upgrade_event := await _wait_event("skill_upgrade", upgrade_from, self_id, "", "skill", "skill.flame_wheel", 3000)
	_check(not upgrade_event.is_empty() and int(upgrade_event.get("level", 0)) == 2 \
		and int(upgrade_event.get("points", -1)) == 0 and int(upgrade_event.get("gold", 0)) == 30,
		"upgrade flame_wheel event mismatch: " + str(upgrade_event))
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		return _skill_level("skill.flame_wheel") == 2 and int(growth.get("skill_points", -1)) == 0 \
			and _currency(growth, "gold") == 84
	, 2500), "upgrade skill state mismatch: %s" % str(_self_growth()))

	# Assign iron_vow to quickbar slot 1 and test passive assignment denial.
	rects = bag.layout_rects()
	_tap_rect((rects["skill_rows"] as Array)[iron_index])
	await process_frame
	var assign_from := _events.size()
	_tap_rect((rects["skill_assign_slots"] as Array)[1])
	var assign_event := await _wait_event("skill_assign", assign_from, self_id, "", "skill", "skill.iron_vow", 3000)
	_check(not assign_event.is_empty() and String(assign_event.get("slot", "")) == "1" \
		and String(assign_event.get("reason", "")) == "assigned",
		"assign skill event mismatch: " + str(assign_event))
	_check(await _wait_until(func() -> bool:
		var bar: Variant = _self_growth().get("quickbar", [])
		return bar is Array and (bar as Array).size() == 4 \
			and String((bar as Array)[0]) == "skill.flame_wheel" and String((bar as Array)[1]) == "skill.iron_vow"
	, 2500), "quickbar state mismatch: %s" % str(_self_growth().get("quickbar")))
	var passive_index := _skill_index(bag, "skill.ember_heart")
	rects = bag.layout_rects()
	_tap_rect((rects["skill_rows"] as Array)[passive_index])
	await process_frame
	var passive_from := _events.size()
	var passive_rects: Dictionary = bag.layout_rects()
	_tap_rect((passive_rects["skill_assign_slots"] as Array)[2])
	await process_frame
	await _sleep_ms(120)
	_check(_find_event("skill_assign", passive_from, self_id).is_empty(), "passive skill assignment sent a request")
	_check(String(bag.get("_toast_text")).contains("被动"), "passive assignment toast missing: " + String(bag.get("_toast_text")))
	# Re-select iron_vow for the configured screenshot.
	rects = bag.layout_rects()
	_tap_rect((rects["skill_rows"] as Array)[iron_index])
	await process_frame
	_check(String(hud.call("_quickbar_skill_id", 0)) == "skill.flame_wheel" \
		and String(hud.call("_quickbar_skill_id", 1)) == "skill.iron_vow", "HUD quickbar mismatch")
	await _sleep_ms(100)
	await _capture("09_skills_configured")
	_check(await _close_panel(), "panel did not close before leaving city")
	await _sleep_ms(120)
	await _capture("10_world_equipped")

	# Travel to Embermoon Wilds and verify skills in real combat.
	var portal_route := await _walk_route([Vector2(-8.0, 5.0), Vector2(-15.0, 2.2), Vector2(-19.8, 1.5)], 32000,
		func() -> bool: return _portal_in_range("portal.city_to_wild"))
	_check(portal_route in ["stopped", "arrived"], "could not reach city wilds portal: " + portal_route)
	_check(await _wait_until(func() -> bool: return _portal_in_range("portal.city_to_wild"), 1500),
		"city portal did not enter range")
	_check(_interact_target_id() == "portal.city_to_wild", "city portal not active target")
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

	# Guild join is denied outside the safe zone.
	var guild_deny_from := _events.size()
	_check(link.request_guild("guild.nightwatch"), "guild request rejected locally")
	var guild_deny := await _wait_event("denied", guild_deny_from, self_id, "", "reason", "not_in_safe_zone", 2500)
	_check(not guild_deny.is_empty(), "guild join outside safe zone was not denied")

	var close_status := await _approach_nearest(1.75, 7000)
	_check(close_status == "arrived" or close_status == "gone", "could not approach pack: " + close_status)
	var nearest := _nearest_monster()
	_check(not nearest.is_empty(), "no wilds monster near pack")
	var target_id := String(nearest.get("id", ""))
	link.request_target(target_id)
	_check(await _wait_until(func() -> bool: return String(_self_state().get("target", "")) == target_id, 2000),
		"target selection did not settle: " + target_id)

	# Iron Vow via quickbar slot 1: buff, mana cost, defense/pve stats.
	var mana_before_iron := _self_mp()
	var buff_from := _events.size()
	_key_tap(KEY_1)
	var iron_swing := await _wait_event("skill_swing", buff_from, self_id, "", "skill", "skill.iron_vow", 2500)
	_check(not iron_swing.is_empty(), "iron_vow skill_swing event missing")
	var iron_buff_event := await _wait_event("buff", buff_from, self_id, self_id, "buff", "buff.iron_vow", 2500)
	_check(not iron_buff_event.is_empty() and int(iron_buff_event.get("duration_ticks", 0)) == 200,
		"iron_vow buff event missing: " + str(iron_buff_event))
	_check(await _wait_until(func() -> bool:
		return _buff_ids().has("buff.iron_vow") and _self_mp() <= mana_before_iron - 7 \
			and int(_self_growth().get("defense", 0)) == 16
	, 2500), "iron_vow state mismatch: mp=%d before=%d buffs=%s" % [_self_mp(), mana_before_iron, str(_buff_ids())])
	_check(int(((_self_growth().get("breakdown", {}) as Dictionary).get("defense", {}) as Dictionary).get("buff", 0)) == 12,
		"iron_vow defense breakdown missing")
	_check(_check_stats_consistent("iron_vow buff"), "stats inconsistent under iron_vow")
	_check(await _wait_until(func() -> bool: return int(_self_state().get("swing", 0)) == 0, 2500),
		"iron_vow cast recovery did not finish")

	# Flame Wheel via Q: level-2 scaling, mana, cooldown, hit, lingering buff.
	var mana_before_flame := _self_mp()
	var skill_from := _events.size()
	_key_tap(KEY_Q)
	var flame_swing := await _wait_event("skill_swing", skill_from, self_id, "", "skill", "skill.flame_wheel", 2500)
	_check(not flame_swing.is_empty() and int(flame_swing.get("amount", 0)) == 112,
		"flame_wheel skill_swing mismatch: " + str(flame_swing))
	var flame_hit := await _wait_event("hit", skill_from, self_id, target_id, "", null, 2500)
	_check(not flame_hit.is_empty() and int(flame_hit.get("amount", 0)) > 0,
		"flame_wheel hit missing/missed: " + str(flame_hit))
	var ember_event := await _wait_event("buff", skill_from, self_id, self_id, "buff", "buff.ember_afterglow", 2500)
	_check(not ember_event.is_empty() and int(ember_event.get("duration_ticks", 0)) == 120,
		"flame_wheel lingering buff missing: " + str(ember_event))
	_check(await _wait_until(func() -> bool:
		return _buff_ids().has("buff.ember_afterglow") and _self_mp() <= mana_before_flame - 5 \
			and int((_self_state().get("skill_cds", {}) as Dictionary).get("skill.flame_wheel", 0)) > 0
	, 2500), "flame_wheel state mismatch: mp=%d before=%d cds=%s" % [_self_mp(), mana_before_flame, str(_self_state().get("skill_cds"))])
	_check(int((hud.get("self_skill_cds") as Dictionary).get("skill.flame_wheel", 0)) > 0 \
		and int(hud.get("self_mp")) == _self_mp(), "HUD quickbar cooldown/mana did not follow cast")
	_check(await _wait_until(func() -> bool: return int(_self_state().get("swing", 0)) == 0, 2500),
		"flame_wheel cast recovery did not finish")
	# Direct cast during cooldown is denied by the server; UI HUD already gates locally.
	var cd_from := _events.size()
	_check(link.request_skill("skill.flame_wheel"), "cooldown skill request rejected locally")
	var cd_denial := await _wait_event("denied", cd_from, self_id, "", "reason", "cooldown", 2000)
	_check(not cd_denial.is_empty(), "cooldown denial missing")
	await _sleep_ms(120)
	await _capture("11_wilds_skills_combat")

	# Kill two ash hounds: level 3, title unlock, 3rd skill/talent points.
	var fight_from := _events.size()
	var deaths := await _fight_until(fight_from, 2, 30000)
	_check(deaths.size() >= 2, "did not defeat two wilds monsters: %d" % deaths.size())
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		return int(growth.get("level", 0)) >= 3 and int(growth.get("talent_points_total", 0)) >= 3 \
			and int(growth.get("skill_points", -1)) >= 1 \
			and (growth.get("titles", []) as Array).has("title.ash_road_walker")
	, 3500), "level 3 state mismatch: %s" % str(_self_growth()))
	var title_unlock := _find_event("title", fight_from, self_id, "", "title", "title.ash_road_walker")
	if title_unlock.is_empty():
		title_unlock = _find_event("title", 0, self_id, "", "reason", "unlocked")
	_check(not title_unlock.is_empty() and String(title_unlock.get("reason", "")) == "unlocked" \
		and String(title_unlock.get("title", "")) == "title.ash_road_walker",
		"title unlock event missing: " + str(title_unlock))
	_check(int(_self_growth().get("max_mp", 0)) == 80, "level 3 max_mp mismatch")
	_check(_check_stats_consistent("level 3"), "stats inconsistent at level 3")
	# Capture the level-up cue on the wilds stage before the map transfer swaps audio nodes.
	var wilds_levelup_audio := _history_has("levelup")
	await _sleep_ms(120)
	await _capture("12_wilds_after_combat")

	# Return to city via portal.
	var return_points: Array[Vector2] = [
		Vector2(-42.0, 0.0), Vector2(-46.0, 0.0), Vector2(-59.25, -1.5), Vector2(-62.0, -3.0),
	]
	var back_status := await _walk_route(return_points, 30000,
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

	# Healer Sera: real heal + Moon Blessing buff.
	var heal_route := await _walk_route([Vector2(3.0, 1.5), Vector2(-8.2, 5.0)], 20000,
		func() -> bool: return _npc_in_range(NPC_HEALER))
	_check(heal_route in ["stopped", "arrived"], "could not reach healer: " + heal_route)
	_check(_interact_target_id() == NPC_HEALER, "healer was not active target: " + _interact_target_id())
	var heal_from := _events.size()
	var heal_rects: Dictionary = hud.layout_rects()
	_tap_rect(heal_rects["interact"])
	var heal_talk := await _wait_event("talk", heal_from, self_id, NPC_HEALER, "reason", "healed", 3000)
	_check(not heal_talk.is_empty(), "heal talk event missing")
	var moon_buff := await _wait_event("buff", heal_from, NPC_HEALER, self_id, "buff", "buff.moon_blessing", 2500)
	_check(not moon_buff.is_empty() and int(moon_buff.get("duration_ticks", 0)) == 600,
		"moon blessing buff missing: " + str(moon_buff))
	_check(await _wait_until(func() -> bool: return _buff_ids().has("buff.moon_blessing"), 2000),
		"moon blessing not in snapshot buffs")
	await _close_dialogue()
	_check(_check_stats_consistent("healer buff"), "stats inconsistent under moon blessing")

	# Open panel and verify buffs/guild/PK on the status page.
	_check(await _open_panel(), "panel did not reopen in city")
	await _sleep_ms(140)
	bag = _bag()
	if not await _tap_main_tab("status"):
		_fail("could not switch to status tab")
		return
	rects = bag.layout_rects()
	var guild_entries: Array = rects.get("status_guild_buttons", [])
	var nightwatch_rect := Rect2()
	for entry in guild_entries:
		if entry is Dictionary and String((entry as Dictionary).get("guild_id", "")) == "guild.nightwatch":
			nightwatch_rect = ((entry as Dictionary)["button"] as Rect2)
			break
	_check(nightwatch_rect.size.x > 0.0, "guild join button missing")
	var guild_from := _events.size()
	_tap_rect(nightwatch_rect)
	var guild_event := await _wait_event("guild", guild_from, self_id, "", "guild", "guild.nightwatch", 3000)
	_check(not guild_event.is_empty() and String(guild_event.get("reason", "")) == "joined",
		"guild join event missing: " + str(guild_event))
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		return String(growth.get("guild", "")) == "guild.nightwatch" \
			and int((growth.get("stats", {}) as Dictionary).get("frost_resist", 0)) == 10 \
			and int((growth.get("stats", {}) as Dictionary).get("shadow_resist", 0)) == 10
	, 2500), "guild state mismatch: %s" % str(_self_growth().get("stats")))
	_check(int(((_self_growth().get("breakdown", {}) as Dictionary).get("frost_resist", {}) as Dictionary).get("guild", 0)) == 10,
		"guild frost resist breakdown missing")
	rects = bag.layout_rects()
	var pk_from := _events.size()
	_tap_rect(rects["status_pk_free"])
	var pk_event := await _wait_event("pk", pk_from, self_id, "", "mode", "free", 3000)
	_check(not pk_event.is_empty() and String(pk_event.get("reason", "")) == "free",
		"PK free event missing: " + str(pk_event))
	_check(await _wait_until(func() -> bool: return String(_self_growth().get("pk_mode", "")) == "free", 2500),
		"PK mode snapshot mismatch")
	_check(_check_stats_consistent("guild and buff"), "stats inconsistent under guild/buff")
	await _sleep_ms(140)
	await _capture("13_status_buff_guild_pk")

	# Titles: unlocked title selected, locked title denied with toast.
	if not await _tap_main_tab("growth"):
		_fail("could not switch to growth tab")
		return
	if not await _tap_growth_tab("titles"):
		_fail("could not switch to titles subtab")
		return
	rects = bag.layout_rects()
	var title_rows: Array = rects.get("title_rows", [])
	_check(title_rows.size() == 6, "title row count mismatch: %d" % title_rows.size())
	var road_rect := _entry_rect(title_rows, "id", "title.ash_road_walker")
	_check(road_rect.size.x > 0.0, "ash road walker title row missing")
	_tap_rect(road_rect)
	await process_frame
	panel = _shadow_panel()
	_check(panel != null and String(panel.get("title_selected")) == "title.ash_road_walker", "title selection failed")
	var title_from := _events.size()
	_tap_rect(rects["title_equip"])
	var title_event := await _wait_event("title", title_from, self_id, "", "title", "title.ash_road_walker", 3000)
	_check(not title_event.is_empty() and String(title_event.get("reason", "")) == "selected",
		"title select event missing: " + str(title_event))
	_check(await _wait_until(func() -> bool: return String(_self_growth().get("title", "")) == "title.ash_road_walker", 2500),
		"title snapshot mismatch")
	_check(await _wait_until(func() -> bool: return String(hud.get("self_title")) == "title.ash_road_walker", 1500),
		"HUD title did not follow title selection")
	await _sleep_ms(120)
	await _capture("14_title_equipped")
	rects = bag.layout_rects()
	var locked_rect := _entry_rect(rects.get("title_rows", []), "id", "title.moon_warden")
	_check(locked_rect.size.x > 0.0, "locked moon warden row missing")
	_tap_rect(locked_rect)
	await process_frame
	var lock_from := _events.size()
	_tap_rect(rects["title_equip"])
	var lock_denial := await _wait_event("denied", lock_from, self_id, "", "reason", "title_locked", 2500)
	_check(not lock_denial.is_empty(), "locked title was not denied by server")
	_check(await _wait_until(func() -> bool: return String(bag.get("_toast_text")).contains("称号尚未解锁"), 1500),
		"locked title toast missing: " + String(bag.get("_toast_text")))
	await _capture("15_title_locked_denial")

	# Fashion: apply owned armor appearance, verify preview/appearance, toggle show twice.
	if not await _tap_growth_tab("fashion"):
		_fail("could not switch to fashion subtab")
		return
	rects = bag.layout_rects()
	var fashion_items: Array = rects.get("fashion_items", [])
	var armor_fashion_rect := _entry_rect(fashion_items, "item", "item.ashhide_vest")
	_check(armor_fashion_rect.size.x > 0.0, "owned armor fashion item missing")
	_tap_rect(armor_fashion_rect)
	await process_frame
	panel = _shadow_panel()
	_check(panel != null and String(panel.get("fashion_choice")) == "item.ashhide_vest", "fashion item selection failed")
	var fashion_from := _events.size()
	_tap_rect(rects["fashion_apply"])
	var fashion_event := await _wait_event("fashion", fashion_from, self_id, "", "slot", "armor", 3000)
	_check(not fashion_event.is_empty() and String(fashion_event.get("item", "")) == "item.ashhide_vest" \
		and String(fashion_event.get("reason", "")) == "applied",
		"fashion apply event mismatch: " + str(fashion_event))
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		var fashion: Variant = growth.get("fashion", {})
		var appearance: Variant = growth.get("appearance", {})
		return fashion is Dictionary and String((fashion as Dictionary).get("armor", "")) == "item.ashhide_vest" \
			and appearance is Dictionary and String((appearance as Dictionary).get("armor", "")) == "item.ashhide_vest"
	, 2500), "fashion state/appearance mismatch: %s" % str(_self_growth().get("fashion")))
	rects = bag.layout_rects()
	var hide_from := _events.size()
	_tap_rect(rects["fashion_toggle"])
	var hide_event := await _wait_event("fashion_show", hide_from, self_id, "", "enabled", false, 3000)
	_check(not hide_event.is_empty() and String(hide_event.get("reason", "")) == "hidden",
		"fashion_show hide event mismatch: " + str(hide_event))
	_check(await _wait_until(func() -> bool: return not bool(_self_growth().get("fashion_show", true)), 2500),
		"fashion_show false snapshot mismatch")
	rects = bag.layout_rects()
	var show_from := _events.size()
	_tap_rect(rects["fashion_toggle"])
	var show_event := await _wait_event("fashion_show", show_from, self_id, "", "enabled", true, 3000)
	_check(not show_event.is_empty() and String(show_event.get("reason", "")) == "shown",
		"fashion_show show event mismatch: " + str(show_event))
	_check(await _wait_until(func() -> bool: return bool(_self_growth().get("fashion_show", false)), 2500),
		"fashion_show true snapshot mismatch")
	_check(_preview_actor() != null and _actor_gear_count(_preview_actor()) >= 1, "fashion preview lost armor")
	await _sleep_ms(140)
	await _capture("16_fashion_applied")

	# Artifact: equipped at level 2+, persisted, shown in status detail.
	if not await _tap_growth_tab("artifact"):
		_fail("could not switch to artifact subtab")
		return
	rects = bag.layout_rects()
	var artifact_rows: Array = rects.get("artifact_rows", [])
	var artifact_rect := _entry_rect(artifact_rows, "id", "artifact.moon_heart")
	_check(artifact_rect.size.x > 0.0, "moon heart artifact row missing")
	_tap_rect(artifact_rect)
	await process_frame
	var artifact_from := _events.size()
	_tap_rect(rects["artifact_toggle"])
	var artifact_event := await _wait_event("artifact", artifact_from, self_id, "", "reason", "equipped", 3000)
	_check(not artifact_event.is_empty() and String(artifact_event.get("artifact", "")) == "artifact.moon_heart",
		"artifact equip event mismatch: " + str(artifact_event))
	_check(await _wait_until(func() -> bool: return String(_self_growth().get("artifact", "")) == "artifact.moon_heart", 2500),
		"artifact snapshot mismatch")
	await _sleep_ms(120)
	await _capture("17_artifact_equipped")

	# Stats: iterate every group; capture base, survival reduction, elements.
	if not await _tap_main_tab("stats"):
		_fail("could not switch to stats tab")
		return
	await _sleep_ms(100)
	await _capture("18_stats_base")
	for group_index in 6:
		rects = bag.layout_rects()
		_tap_rect((rects["stats_groups"] as Array)[group_index])
		await process_frame
		await process_frame
		rects = bag.layout_rects()
		_check((rects["stats_rows"] as Array).size() > 0, "stats group %d has no rows" % group_index)
		_tap_rect((rects["stats_rows"] as Array)[0])
		await process_frame
	panel = _shadow_panel()
	# Select base -> defense_reduction (derived).
	rects = bag.layout_rects()
	var base_index := _stat_group_index(bag, "base")
	_tap_rect((rects["stats_groups"] as Array)[base_index])
	await process_frame
	await process_frame
	rects = bag.layout_rects()
	var reduction_row := _stat_row_index(bag, "base", "defense_reduction")
	_check(reduction_row >= 0 and reduction_row < (rects["stats_rows"] as Array).size(), "defense reduction row missing")
	_tap_rect((rects["stats_rows"] as Array)[reduction_row])
	await process_frame
	_check(panel != null and String(panel.get("stats_selected")) == "defense_reduction", "defense reduction not selected")
	await _sleep_ms(100)
	await _capture("19_stats_defense_reduction")
	rects = bag.layout_rects()
	var elements_index := _stat_group_index(bag, "elements")
	_tap_rect((rects["stats_groups"] as Array)[elements_index])
	await process_frame
	await process_frame
	await _sleep_ms(80)
	await _capture("20_stats_elements")

	# Talents: learn, reset (two-step confirm, gold cost), learn again to persist.
	if not await _tap_main_tab("growth"):
		_fail("could not switch back to growth tab")
		return
	if not await _tap_growth_tab("talents"):
		_fail("could not switch to talents subtab")
		return
	rects = bag.layout_rects()
	var card_rect := _entry_rect(rects.get("talent_cards", []), "id", "talent.keen_edge")
	_check(card_rect.size.x > 0.0, "keen_edge talent card missing")
	_tap_rect(card_rect)
	await process_frame
	var attack_before := int((_self_growth().get("stats", {}) as Dictionary).get("attack", 0))
	var talent_from := _events.size()
	_tap_rect(rects["talent_learn"])
	var talent_event := await _wait_event("talent", talent_from, self_id, "", "talent", "talent.keen_edge", 3000)
	_check(not talent_event.is_empty() and int(talent_event.get("rank", 0)) == 1 \
		and String(talent_event.get("reason", "")) == "learned",
		"talent learn event mismatch: " + str(talent_event))
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		var talents: Variant = growth.get("talents", {})
		return talents is Dictionary and int((talents as Dictionary).get("talent.keen_edge", 0)) == 1 \
			and int(growth.get("talent_points", -1)) == 2 \
			and int((growth.get("stats", {}) as Dictionary).get("attack", 0)) == attack_before + 4
	, 2500), "talent state mismatch: %s" % str(_self_growth()))
	_check(_check_stats_consistent("talent learned"), "stats inconsistent after talent")
	await _sleep_ms(100)
	await _capture("21_talents_learned")
	rects = bag.layout_rects()
	_tap_rect(rects["talent_reset"])
	await process_frame
	panel = _shadow_panel()
	_check(panel != null and bool(panel.get("reset_armed")), "talent reset did not arm confirmation")
	await _sleep_ms(80)
	await _capture("22_talent_reset_confirm")
	var reset_from := _events.size()
	_tap_rect(rects["talent_reset"])
	var reset_event := await _wait_event("talent", reset_from, self_id, "", "reason", "reset", 3000)
	_check(not reset_event.is_empty() and int(reset_event.get("gold", 0)) == 80 \
		and int(reset_event.get("points", -1)) == 3,
		"talent reset event mismatch: " + str(reset_event))
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		var talents: Variant = growth.get("talents", {})
		return talents is Dictionary and (talents as Dictionary).is_empty() \
			and int(growth.get("talent_points", -1)) == 3 and _currency(growth, "gold") == 4 \
			and int((growth.get("stats", {}) as Dictionary).get("attack", 0)) == attack_before
	, 2500), "talent reset state mismatch: %s" % str(_self_growth()))
	# Learn keen_edge again so a talent stays persisted.
	rects = bag.layout_rects()
	_tap_rect(rects["talent_learn"])
	var relearn_from := _events.size()
	var relearn_event := await _wait_event("talent", relearn_from, self_id, "", "talent", "talent.keen_edge", 3000)
	_check(not relearn_event.is_empty() and int(relearn_event.get("rank", 0)) == 1
		and int(relearn_event.get("points", -1)) == 2,
		"talent re-learn event mismatch: " + str(relearn_event))
	_check(await _wait_until(func() -> bool:
		var growth := _self_growth()
		var talents: Variant = growth.get("talents", {})
		return talents is Dictionary and int((talents as Dictionary).get("talent.keen_edge", 0)) == 1 \
			and int(growth.get("talent_points", -1)) == 2 \
			and int((growth.get("stats", {}) as Dictionary).get("attack", 0)) == attack_before + 4
	, 2500), "talent re-learn state mismatch")
	_check(_check_stats_consistent("talent final"), "stats inconsistent after final talent")
	await _sleep_ms(100)
	await _capture("23_talents_final")

	# Final skills tab and final status page.
	if not await _tap_main_tab("skills"):
		_fail("could not switch to final skills tab")
		return
	await _sleep_ms(100)
	await _capture("24_skills_final")
	if not await _tap_main_tab("status"):
		_fail("could not switch to final status tab")
		return
	await _sleep_ms(140)
	await _capture("25_status_final")
	_check(String(hud.get("self_guild")) == "guild.nightwatch" and String(hud.get("self_pk_mode")) == "free",
		"HUD guild/PK state mismatch")
	_check(await _close_panel(), "panel did not close at end")
	await _sleep_ms(160)
	await _capture("26_world_final")

	var final_growth := _self_growth().duplicate(true)
	_check(int(final_growth.get("level", 0)) >= 3, "final level below 3")
	_check(_skill_level("skill.flame_wheel") == 2 and _skill_level("skill.iron_vow") == 1,
		"final skills mismatch: %s" % str(final_growth.get("skills")))
	_check(int(final_growth.get("skill_points", -1)) >= 1, "final skill points mismatch")
	_check(_currency(final_growth, "gold") == 4 and _currency(final_growth, "moon_essence") == 2,
		"final currencies mismatch: %s" % str(final_growth.get("currencies")))
	_check(String(final_growth.get("title", "")) == "title.ash_road_walker", "final title mismatch")
	_check(String(final_growth.get("guild", "")) == "guild.nightwatch", "final guild mismatch")
	_check(String(final_growth.get("pk_mode", "")) == "free", "final pk mismatch")
	_check(String(final_growth.get("artifact", "")) == "artifact.moon_heart", "final artifact mismatch")
	_check(String(final_growth.get("fashion", {}).get("armor", "")) == "item.ashhide_vest", "final fashion mismatch")
	_check(int((final_growth.get("talents", {}) as Dictionary).get("talent.keen_edge", 0)) == 1, "final talent mismatch")
	_check(String(_equipment().get("armor", "")) == "kit.1", "final armor mismatch")
	_check(_bag_items().size() == 6, "final bag entry count mismatch: %d" % _bag_items().size())
	var final_actor := _world_actor()
	_check(final_actor != null and _actor_gear_signature(final_actor).contains("asset.gear_ash_vest"),
		"final world exterior missing armor")
	notes["panel_frames"] = _frame_summary()
	notes["world_frames"] = _frame_summary()
	notes["initial"] = {
		"fresh": fresh,
		"supply": supply_event,
		"equip": equip_event,
		"reequip": reequip_event,
		"unequip": unequip_event,
		"compare": compare,
		"salvage": salvage_event,
		"tome": tome_event,
		"artifact_unlock": artifact_unlock,
		"learn": learn_event,
		"upgrade": upgrade_event,
		"assign": assign_event,
		"iron_swing": iron_swing,
		"iron_buff": iron_buff_event,
		"mana_before_iron": mana_before_iron,
		"mana_before_flame": mana_before_flame,
		"flame_swing": flame_swing,
		"flame_hit": flame_hit,
		"ember_buff": ember_event,
		"cooldown_denial": cd_denial,
		"guild_denial": guild_deny,
		"deaths": deaths,
		"title_unlock": title_unlock,
		"heal": heal_talk,
		"moon_buff": moon_buff,
		"guild": guild_event,
		"pk": pk_event,
		"title": title_event,
		"locked_title_denial": lock_denial,
		"fashion": fashion_event,
		"fashion_hide": hide_event,
		"fashion_show": show_event,
		"artifact": artifact_event,
		"talent": talent_event,
		"talent_reset": reset_event,
		"talent_relearn": relearn_event,
		"final_growth": final_growth,
		"bag": _bag_items().duplicate(true),
		"world_gear_signature": _actor_gear_signature(final_actor),
		"preview_gear_count": _actor_gear_count(_preview_actor()),
		"world_frames": _frame_summary(),
		"audio": {
			"ready": _history_has("ready"),
			"enhance": _history_has("enhance"),
			"cancel": _history_has("cancel"),
			"tap": _history_has("tap"),
			"levelup": wilds_levelup_audio,
		},
		"draw_calls_by_shot": notes.get("draw_calls_by_shot", {}),
	}
	_write("initial_receipt", notes["initial"])


func _run_resume() -> void:
	await process_frame
	await process_frame
	_check(await _wait_until(func() -> bool:
		return not _self_growth().is_empty() and int(_self_growth().get("level", 0)) >= 3
	, 5000), "resumed growth state missing")
	var growth := _self_growth()
	var items := _bag_items()
	_check(int(growth.get("level", 0)) == 3 and int(growth.get("xp", -1)) == 8,
		"resumed level/xp mismatch: level=%d xp=%d" % [int(growth.get("level", 0)), int(growth.get("xp", -1))])
	_check(int(growth.get("skill_points", -1)) == 1, "resumed skill_points mismatch: %d" % int(growth.get("skill_points", -1)))
	_check(_skill_level("skill.flame_wheel") == 2 and _skill_level("skill.iron_vow") == 1,
		"resumed skills mismatch: %s" % str(growth.get("skills")))
	var bar: Array = growth.get("quickbar", [])
	_check(bar.size() == 4 and String(bar[0]) == "skill.flame_wheel" and String(bar[1]) == "skill.iron_vow"
		and String(bar[2]).is_empty() and String(bar[3]).is_empty(), "resumed quickbar mismatch: %s" % str(bar))
	var titles: Array = growth.get("titles", [])
	_check(titles.has("title.night_watch") and titles.has("title.ash_road_walker"),
		"resumed titles mismatch: %s" % str(titles))
	_check(String(growth.get("title", "")) == "title.ash_road_walker", "resumed title mismatch")
	_check(int((growth.get("talents", {}) as Dictionary).get("talent.keen_edge", 0)) == 1
		and int(growth.get("talent_points", -1)) == 2 and int(growth.get("talent_points_total", -1)) == 3,
		"resumed talents mismatch: %s" % str(growth.get("talents")))
	_check(String(growth.get("guild", "")) == "guild.nightwatch", "resumed guild mismatch")
	_check(String(growth.get("pk_mode", "")) == "free", "resumed pk_mode mismatch")
	_check(String(growth.get("artifact", "")) == "artifact.moon_heart", "resumed artifact mismatch")
	_check(bool(growth.get("fashion_show", false)), "resumed fashion_show mismatch")
	_check(String((growth.get("fashion", {}) as Dictionary).get("armor", "")) == "item.ashhide_vest",
		"resumed fashion mismatch: %s" % str(growth.get("fashion")))
	_check(String((growth.get("appearance", {}) as Dictionary).get("armor", "")) == "item.ashhide_vest",
		"resumed appearance mismatch: %s" % str(growth.get("appearance")))
	_check(_currency(growth, "gold") == 4 and _currency(growth, "moon_essence") == 2,
		"resumed currencies mismatch: %s" % str(growth.get("currencies")))
	_check(_check_stats_consistent("resume"), "resumed stats inconsistent")
	_check(String(_equipment().get("armor", "")) == "kit.1", "resumed equipment mismatch: %s" % str(_equipment()))
	_check(items.size() == 6, "resumed bag entry count mismatch: %d" % items.size())
	_check(_bag_index_of_instance("kit.7") < 0 and _bag_index_of_instance("kit.10") < 0,
		"salvaged equipment reappeared after restart")
	_check(_bag_entry_by_item("item.night_tome").is_empty(), "used tome reappeared after restart")
	_check(int(_bag_entry_by_item("item.ember_dust").get("count", 0)) == 16, "resumed dust stack mismatch")
	_check(int(_bag_entry_by_item("item.moon_shard").get("count", 0)) == 2, "resumed moon shard stack mismatch")
	_check(String(hud.get("self_title")) == "title.ash_road_walker" and String(hud.get("self_guild")) == "guild.nightwatch"
		and String(hud.get("self_pk_mode")) == "free", "resumed HUD identity mismatch")
	_check(int(hud.get("self_max_mp")) == 80 and String(hud.call("_quickbar_skill_id", 1)) == "skill.iron_vow",
		"resumed HUD MP/quickbar mismatch")
	var actor := _world_actor()
	_check(actor != null and _actor_gear_signature(actor).contains("asset.gear_ash_vest"),
		"resumed world exterior missing armor: " + _actor_gear_signature(actor))
	await _capture("30_resumed_world")
	_check(await _open_panel(), "resumed panel did not open")
	await _sleep_ms(200)
	var bag := _bag()
	bag.open_panel(bag.self_state,"basic")
	var rects: Dictionary = bag.layout_rects()
	_check((rects["main_tabs"] as Array).size() == 4, "resumed main tab count mismatch")
	_check(_preview_actor() != null and _actor_gear_count(_preview_actor()) >= 1,
		"resumed preview missing armor")
	await _capture("31_resumed_equipment")
	if not await _tap_main_tab("status"):
		_fail("resumed status tab failed")
		return
	await _sleep_ms(140)
	await _capture("32_resumed_status")
	if not await _tap_main_tab("stats"):
		_fail("resumed stats tab failed")
		return
	await _sleep_ms(100)
	await _capture("33_resumed_stats")
	if not await _tap_main_tab("skills"):
		_fail("resumed skills tab failed")
		return
	await _sleep_ms(100)
	await _capture("34_resumed_skills")
	if not await _tap_main_tab("growth"):
		_fail("resumed growth tab failed")
		return
	if not await _tap_growth_tab("talents"):
		_fail("resumed talents subtab failed")
		return
	await _sleep_ms(100)
	await _capture("35_resumed_talents")
	if not await _tap_growth_tab("titles"):
		_fail("resumed titles subtab failed")
		return
	await _sleep_ms(100)
	await _capture("36_resumed_titles")
	if not await _tap_growth_tab("fashion"):
		_fail("resumed fashion subtab failed")
		return
	await _sleep_ms(100)
	await _capture("37_resumed_fashion")
	if not await _tap_growth_tab("artifact"):
		_fail("resumed artifact subtab failed")
		return
	await _sleep_ms(100)
	await _capture("38_resumed_artifact")
	_check(await _close_panel(), "resumed panel did not close")
	await _sleep_ms(120)
	await _capture("39_resumed_world_closed")
	notes["resume"] = {
		"growth": growth.duplicate(true),
		"equipment": _equipment().duplicate(true),
		"bag": items.duplicate(true),
		"world_gear_signature": _actor_gear_signature(actor),
		"preview_gear_count": _actor_gear_count(_preview_actor()),
		"frames": _frame_summary(),
	}
	_write("resume_receipt", notes["resume"])
