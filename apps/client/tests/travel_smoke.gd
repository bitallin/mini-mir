extends SceneTree

# Map, navigation and travel end-to-end smoke driven through the shipped
# Godot client against the real Go world server and PostgreSQL:
# minimap, big map layers/filters/POI details/pins/zoom/pan/keypad, wayfinder
# kit, quartermaster supply salvage funding, fixed-point waypoint travel,
# cooldown and level-gate denials, cross-map portal auto-navigation with
# continuation, manual interruption, stop-navigation, unreachable feedback,
# random scroll travel from the bag, safe-zone/combat-lock/boss-arena denials,
# town return, cross-continent waypoint travel, outpost portal linkage and
# multiplayer teammate markers.

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")
const MAP_CITY := "map.embermoon_city"
const MAP_WILDS := "map.embermoon_wilds"
const MAP_BONECRYPT_2 := "map.bonecrypt_2"
const MAP_OUTPOST := "map.frostfall_outpost"
const NPC_WAYFINDER := "npc.wayfinder"
const NPC_QUARTERMASTER := "npc.quartermaster_bran"
const WAIT_MS := 20000


class FrameSampler extends Node:
	var enabled := false
	var samples: Array[float] = []
	var limit := 60000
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
var expect_map := ""
var stop_file := ""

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
var _audio_seen: Dictionary = {}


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
		elif option.begins_with("--expect-map="):
			expect_map = option.trim_prefix("--expect-map=")
		elif option.begins_with("--stop-file="):
			stop_file = option.trim_prefix("--stop-file=")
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
		print("PASS travel smoke " + phase)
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


func _wait_until(condition: Callable, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await process_frame
	return bool(condition.call())


func _sleep_ms(duration_ms: int) -> void:
	var deadline := Time.get_ticks_msec() + duration_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame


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


func _audio_snapshot() -> Array:
	if stage == null:
		return []
	var raw: Variant = stage.get("audio")
	if raw == null:
		return []
	var history: Variant = (raw as Object).get("history")
	if history is Array:
		return (history as Array).duplicate()
	return []


func _audio_has(clip: String) -> bool:
	var raw: Variant = stage.get("audio")
	if raw == null:
		return false
	var history: Variant = (raw as Object).get("history")
	return history is Array and (history as Array).has(clip)


func _track_audio() -> void:
	for clip: Variant in _audio_snapshot():
		_audio_seen[String(clip)] = true


func _capture(name: String) -> void:
	if notes.get("shots") == null:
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
	var shots: Array = notes["shots"]
	shots.append(name)
	if notes.get("draw_calls_by_shot") == null:
		notes["draw_calls_by_shot"] = {}
	(notes["draw_calls_by_shot"] as Dictionary)[name] = {
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
	}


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


func _tap_point(point: Vector2) -> void:
	_touch_serial += 1
	var index := _touch_serial
	_push_touch(index, true, point)
	_push_touch(index, false, point)


func _tap_rect(target: Variant) -> void:
	if target is Rect2:
		_tap_point((target as Rect2).get_center())
	else:
		_tap_point(target as Vector2)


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
	var azimuth := deg_to_rad(35.0)
	var direction := Vector2(cos(azimuth) * world_dir.x - sin(azimuth) * world_dir.y,
		sin(azimuth) * world_dir.x + cos(azimuth) * world_dir.y)
	_stick_last = _stick_center + direction.normalized() * 44.0
	_push_drag(_stick_index, _stick_last)


func _stick_end() -> void:
	if _stick_index == -1:
		return
	_push_touch(_stick_index, false, _stick_last)
	_stick_index = -1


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


func _wait_event_any(kind: String, from_index: int, reasons: Array, timeout_ms := 5000) -> Dictionary:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		for index in range(from_index, _events.size()):
			var event: Dictionary = _events[index]
			if String(event.get("kind", "")) != kind or String(event.get("source", "")) != self_id:
				continue
			if reasons.is_empty() or reasons.has(String(event.get("reason", ""))):
				return event
		await process_frame
	for index in range(from_index, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) == kind and String(event.get("source", "")) == self_id:
			if reasons.is_empty() or reasons.has(String(event.get("reason", ""))):
				return event
	return {}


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
		and bool(active.get("_configured")) and (active_hud as Control).get("has_self") == true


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


func _enter_and_wait_world(map_id: String) -> bool:
	await _open_entry()
	if phase == "resume" or phase == "low":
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
	if phase != "resume" and phase != "low":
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
	if not await _wait(func() -> bool: return _ready_for_map(map_id), "world stage did not become ready for %s" % map_id, 25000):
		_fail("reject=%s state=%d map=%s stage=%s" % [link.rejection_code, link.state, link.map_id,
			str(world.combat_stage().get("map_id") if world.combat_stage() != null else "")])
		return false
	if not _bind_stage():
		_fail("stage or HUD missing after world entry")
		return false
	return true


func _wait_map_ready(map_id: String, timeout_ms: int) -> bool:
	if not await _wait_until(func() -> bool: return _ready_for_map(map_id), timeout_ms):
		_fail("map %s did not become ready: current=%s state=%d reject=%s" % [map_id, link.map_id, link.state, link.rejection_code])
		return false
	if not _bind_stage():
		_fail("stage or HUD missing after map transition to " + map_id)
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


func _bag_entry_by_item(item_id: String) -> Dictionary:
	for entry_item in _bag_items():
		if String(entry_item.get("item", "")) == item_id:
			return entry_item
	return {}


func _bag_count_item(item_id: String) -> int:
	var total := 0
	for entry_item in _bag_items():
		if String(entry_item.get("item", "")) == item_id:
			total += maxi(1, int(entry_item.get("count", 1)))
	return total


func _currency(currency_id: String) -> int:
	var raw: Variant = _self_growth().get("currencies", {})
	if raw is Dictionary:
		return int((raw as Dictionary).get(currency_id, 0))
	return 0


func _has_waypoint(waypoint_id: String) -> bool:
	var raw: Variant = _self_growth().get("waypoints", [])
	return raw is Array and (raw as Array).has(waypoint_id)


func _growth_waypoints() -> Array:
	var raw: Variant = _self_growth().get("waypoints", [])
	return (raw as Array).duplicate() if raw is Array else []


func _town_bind() -> String:
	return String(_self_growth().get("town_bind", ""))


func _remote_count() -> int:
	var remotes: Variant = hud.get("minimap_state")
	if remotes is Dictionary:
		var raw: Variant = (remotes as Dictionary).get("remotes", [])
		return (raw as Array).size() if raw is Array else 0
	return 0


func _minimap_state() -> Dictionary:
	var raw: Variant = hud.get("minimap_state")
	return raw if raw is Dictionary else {}


func _banner_texts() -> Array:
	var out: Array = []
	for entry_item in hud.get("_banners"):
		if entry_item is Dictionary:
			out.append(String((entry_item as Dictionary).get("text", "")))
	return out


func _banner_has(fragment: String) -> bool:
	for text: Variant in _banner_texts():
		if String(text).contains(fragment):
			return true
	return false


func _floater_has(fragment: String) -> bool:
	for entry_item in hud.get("floaters"):
		if entry_item is Dictionary and String((entry_item as Dictionary).get("text", "")).contains(fragment):
			return true
	return false


func _hud_rects() -> Dictionary:
	return hud.layout_rects()


func _panel() -> Control:
	return hud.get("_map_panel") as Control


func _panel_rects() -> Dictionary:
	return _panel().layout_rects()


func _toast_text() -> String:
	return String(_panel().get("_toast_text"))


func _open_map_via_minimap() -> bool:
	if hud.map_open():
		return true
	var rects := _hud_rects()
	_tap_rect(rects["minimap"] as Rect2)
	await process_frame
	await process_frame
	if not hud.map_open():
		return false
	await _sleep_ms(200)
	return true


func _close_map_via_button() -> bool:
	if not hud.map_open():
		return true
	var rects := _panel_rects()
	_tap_rect(rects["close"] as Rect2)
	await process_frame
	await process_frame
	return not hud.map_open()


func _map_open_with_key() -> bool:
	if hud.map_open():
		return true
	_key_tap(KEY_M)
	await process_frame
	await process_frame
	await _sleep_ms(180)
	return hud.map_open()


func _close_map_with_key() -> bool:
	if not hud.map_open():
		return true
	_key_tap(KEY_ESCAPE)
	await _sleep_ms(120)
	return not hud.map_open()


func _tap_tab(index: int) -> void:
	var rects := _panel_rects()
	var tabs: Array = rects["tabs"]
	_tap_rect(tabs[index] as Rect2)
	await process_frame
	await process_frame


func _find_chip(rects: Dictionary, key: String) -> Rect2:
	for chip: Dictionary in rects["filter_chips"]:
		if String(chip["key"]) == key:
			return chip["rect"] as Rect2
	return Rect2()


func _keypad_key_rect(rects: Dictionary, key: String) -> Rect2:
	for entry_item: Dictionary in rects["keypad_keys"]:
		if String(entry_item["key"]) == key:
			return entry_item["rect"] as Rect2
	return Rect2()


func _set_waypoint_list(wanted: bool) -> bool:
	if bool(_panel().get("list_mode") == "waypoints") == wanted:
		return true
	var rects := _panel_rects()
	_tap_rect(rects["waypoint_list"] as Rect2)
	await process_frame
	await process_frame
	return bool(_panel().get("list_mode") == "waypoints") == wanted


func _list_select(target_id: String) -> bool:
	var panel := _panel()
	if panel.call("_quick_menu"):
		_tap_rect(_panel_rects()["browse"] as Rect2)
		await process_frame
	for attempt in 32:
		var entries: Array = panel.call("_list_entries")
		var found := -1
		for index in entries.size():
			if String((entries[index] as Dictionary).get("id", "")) == target_id:
				found = index
				break
		if found < 0:
			return false
		var page := int(panel.get("list_page"))
		var rects := _panel_rects()
		if found < page:
			_tap_rect(rects["list_up"] as Rect2)
			await _sleep_ms(45)
			continue
		if found >= page + 5:
			_tap_rect(rects["list_down"] as Rect2)
			await _sleep_ms(45)
			continue
		_tap_rect((rects["list_rows"] as Array)[found - page] as Rect2)
		await process_frame
		await process_frame
		await _sleep_ms(30)
		return String(panel.get("selected_id")) == target_id
	return false


func _panel_action(index: int) -> void:
	var rects := _panel_rects()
	_tap_rect(rects["action_%d" % (index + 1)] as Rect2)
	await process_frame
	await process_frame


func _double_panel_action(index: int) -> void:
	var rects := _panel_rects()
	var rect := rects["action_%d" % (index + 1)] as Rect2
	_tap_rect(rect)
	await _sleep_ms(140)
	_tap_rect(rect)
	await process_frame
	await process_frame


func _toolbar_tap(key: String, double := false) -> void:
	var rect := _panel_rects()[key] as Rect2
	_tap_rect(rect)
	await process_frame
	if double:
		await _sleep_ms(140)
		_tap_rect(rect)
		await process_frame
	await process_frame


func _keypad_open() -> bool:
	var rects := _panel_rects()
	_tap_rect(rects["query"] as Rect2)
	await process_frame
	await process_frame
	return bool(_panel().get("keypad_open"))


func _keypad_confirm(x_text: String, z_text: String, real_keys := false) -> bool:
	if not await _keypad_open():
		_fail("query button did not open coordinate keypad")
		return false
	if real_keys:
		var rects := _panel_rects()
		_tap_rect(_keypad_key_rect(rects, "clear").get_center())
		await process_frame
		for index in x_text.length():
			var ch := x_text.substr(index, 1)
			_tap_rect(_keypad_key_rect(rects, ch).get_center())
			await process_frame
		_tap_rect(_keypad_key_rect(rects, "switch").get_center())
		await process_frame
		_tap_rect(_keypad_key_rect(rects, "clear").get_center())
		await process_frame
		for index in z_text.length():
			var ch := z_text.substr(index, 1)
			_tap_rect(_keypad_key_rect(rects, ch).get_center())
			await process_frame
	else:
		_panel().set_query_fields(x_text, z_text)
		await process_frame
	var rects_now := _panel_rects()
	_tap_rect(_keypad_key_rect(rects_now, "confirm").get_center())
	await process_frame
	await process_frame
	return not bool(_panel().get("keypad_open"))


func _keypad_close() -> void:
	if bool(_panel().get("keypad_open")):
		_tap_rect(_panel_rects()["keypad_close"] as Rect2)
		await process_frame
		await process_frame


func _keypad_set_cursor(x_text: String, z_text: String, real_keys := false) -> bool:
	if not await _keypad_confirm(x_text, z_text, real_keys):
		return false
	return String(_panel().get("selected_id")) == "cursor" \
		and bool(_panel().get("cursor_active"))


func _open_bag() -> bool:
	if hud.map_open():
		await _close_map_with_key()
	if not hud.bag_open():
		_key_tap(KEY_B)
	await process_frame
	await process_frame
	if not hud.bag_open():
		return false
	await _sleep_ms(220)
	return true


func _close_bag() -> bool:
	if hud.bag_open():
		_key_tap(KEY_ESCAPE)
		await _sleep_ms(150)
	return not hud.bag_open()


func _bag() -> Control:
	return hud.get("_bag") as Control


func _bag_select_item(item_id: String) -> String:
	var entry_item := _bag_entry_by_item(item_id)
	if entry_item.is_empty():
		return ""
	var instance := String(entry_item.get("id", ""))
	var bag := _bag()
	var cell := int(bag.call("_cell_of_entry", instance))
	if cell < 0:
		bag.call("_reveal_instance", instance)
		await process_frame
		await process_frame
		cell = int(bag.call("_cell_of_entry", instance))
	if cell < 0:
		var equipped_slot := String(bag.call("_equipped_slot_of", instance))
		var order := ["weapon", "helmet", "armor", "necklace", "bracelet_1", "bracelet_2",
			"ring_1", "ring_2", "belt", "boots", "medal"]
		var slot_index := order.find(equipped_slot)
		if slot_index < 0:
			_fail("bag entry %s is not visible on the current page" % instance)
			return ""
		bag.open_panel(bag.self_state,"basic")
		var slot_rows: Array = bag.layout_rects()["slot_rows"]
		_tap_rect(slot_rows[slot_index] as Rect2)
		await process_frame
		await process_frame
		if String(bag.get("selected_id")) != instance:
			_fail("bag selection did not land on %s (got %s)" % [instance, str(bag.get("selected_id"))])
			return ""
		return instance
	var rects: Dictionary = bag.layout_rects()
	_tap_rect((rects["slots"] as Array)[cell] as Rect2)
	await process_frame
	await process_frame
	if String(bag.get("selected_id")) != instance:
		_fail("bag selection did not land on %s (got %s)" % [instance, str(bag.get("selected_id"))])
		return ""
	return instance


func _bag_use_selected() -> bool:
	var bag := _bag()
	var rects: Dictionary = bag.layout_rects()
	_tap_rect(rects["action_primary"] as Rect2)
	await process_frame
	await process_frame
	return true


func _wait_navigate(from_index: int, reason: String, timeout_ms := 8000) -> Dictionary:
	return await _wait_event("navigate", from_index, self_id, "", "reason", reason, timeout_ms)


func _navigate_via_keypad(x_text: String, z_text: String, real_keys := false) -> Dictionary:
	var from_index := _events.size()
	if not hud.map_open():
		if not await _open_map_via_minimap():
			return {}
	if not await _keypad_set_cursor(x_text, z_text, real_keys):
		_fail("coordinate keypad did not accept (%s, %s) toast=%s" % [x_text, z_text, _toast_text()])
		return {}
	await _panel_action(0)
	var started := await _wait_navigate(from_index, "started", 3000)
	if started.is_empty():
		_fail("navigate to (%s, %s) did not start in time" % [x_text, z_text])
	return started


func _wait_self_near(target: Vector2, tolerance := 0.7, timeout_ms := 15000) -> bool:
	return await _wait_until(func() -> bool:
		var pos := _self_pos()
		return pos.is_finite() and pos.distance_to(target) <= tolerance, timeout_ms)


func _interact_target_id() -> String:
	var view: Dictionary = hud.call("_interact_npc")
	return String(view.get("id", ""))


func _close_dialogue() -> void:
	if bool(hud.get("dialogue_visible")):
		_key_tap(KEY_E)
		await _sleep_ms(140)
	_check(not bool(hud.get("dialogue_visible")), "dialogue did not close")


func _interact_and_wait(reason: String, npc_id: String, timeout_ms := 3000) -> Dictionary:
	var from_index := _events.size()
	var rects := _hud_rects()
	_tap_rect(rects["interact"] as Rect2)
	return await _wait_event("talk", from_index, self_id, npc_id, "reason", reason, timeout_ms)


func _count_kind(kind: String) -> int:
	var total := 0
	for event in _events:
		if String(event.get("kind", "")) == kind:
			total += 1
	return total


func _run() -> void:
	match phase:
		"peer":
			await _run_peer()
		"initial":
			await _run_initial()
		"resume":
			await _run_resume()
		"low":
			await _run_low()
		_:
			_fail("unknown phase " + phase)


func _run_peer() -> void:
	notes["phase"] = "peer"
	if not await _enter_and_wait_world(MAP_CITY):
		return
	var from_index := _events.size()
	_check(link.request_navigate("", 5.0, 12.0), "peer navigate request rejected locally")
	var started := await _wait_navigate(from_index, "started", 3000)
	var arrived := await _wait_navigate(from_index, "arrived", 10000)
	_check(not started.is_empty() and not arrived.is_empty(), "peer did not walk to the marker spot")
	await _wait_self_near(Vector2(5.0, 12.0), 0.6, 3000)
	notes["peer"] = {
		"character": character_name, "self_id": self_id,
		"pos": [_self_pos().x, _self_pos().y],
		"arrived": not arrived.is_empty(),
	}
	_write("peer_ready", {"character": character_name, "pos": [_self_pos().x, _self_pos().y]})
	var started_ms := Time.get_ticks_msec()
	var deadline := started_ms + 180000
	while Time.get_ticks_msec() < deadline:
		if not stop_file.is_empty() and FileAccess.file_exists(stop_file):
			break
		await process_frame
	notes["held_ms"] = Time.get_ticks_msec() - started_ms
	notes["frames"] = _frame_summary()
	await _capture("peer_hold")


func _run_initial() -> void:
	sampler.reset()
	notes["phase"] = "initial"
	if not await _enter_and_wait_world(MAP_CITY):
		return
	_check(await _wait_until(func() -> bool: return _remote_count() >= 1, 8000),
		"peer remote player did not appear in the city")
	_check(await _wait_until(func() -> bool: return _has_waypoint("waypoint.embermoon_city"), 3000),
		"initial city waypoint was not unlocked")
	await _sleep_ms(350)
	var remotes_raw: Array = _minimap_state().get("remotes", [])
	var fresh := {
		"level": int(_self_growth().get("level", 0)),
		"map_id": link.map_id,
		"pos": [_self_pos().x, _self_pos().y],
		"waypoints": _growth_waypoints(),
		"town_bind": _town_bind(),
		"gold": _currency("gold"),
		"travel_cd": int(link.self_travel_cd),
		"return_scrolls": _bag_count_item("item.return_scroll"),
		"random_scrolls": _bag_count_item("item.random_scroll"),
		"remotes": remotes_raw.size(),
	}
	_check(int(fresh["level"]) == 1, "fresh character should be level 1")
	_check(_growth_waypoints().size() == 1 and _has_waypoint("waypoint.embermoon_city"),
		"fresh waypoints mismatch: %s" % str(_growth_waypoints()))
	_check(String(fresh["town_bind"]) == MAP_CITY, "fresh town bind mismatch: %s" % str(fresh["town_bind"]))
	_check(int(fresh["gold"]) == 0 and int(fresh["return_scrolls"]) == 0 and int(fresh["random_scrolls"]) == 0,
		"fresh inventory should have no gold or scrolls")
	await _capture("00_city_minimap_peer")

	# --- Big map opened by tapping the minimap; teammate marker ------------
	_check(await _open_map_via_minimap(), "tapping the minimap did not open the big map")
	await _sleep_ms(200)
	var rects := _panel_rects()
	var panel_rect: Rect2 = rects["panel"]
	_check(Rect2(0, 0, 960, 540).grow(1.0).encloses(panel_rect), "map panel outside viewport: %s" % str(panel_rect))
	await _capture("01_map_city")
	var teammate_marker := {}
	for marker: Variant in _panel().call("_markers"):
		if marker is Dictionary and String((marker as Dictionary).get("kind", "")) == "teammate":
			teammate_marker = marker
			break
	_check(not teammate_marker.is_empty(), "teammate marker missing on city big map")
	var teammate_selected := false
	if not teammate_marker.is_empty():
		var geo: Dictionary = _panel().call("_layer_geometry", "map")
		var screen: Vector2 = _panel().call("_map_world_to_screen", geo, MAP_CITY,
			float(teammate_marker.get("x", 0.0)), float(teammate_marker.get("z", 0.0)))
		var view: Rect2 = rects["map_view"]
		if view.grow(-8.0).has_point(screen):
			_tap_point(screen)
			await process_frame
			await process_frame
			var sel: Dictionary = _panel().call("_selection")
			teammate_selected = String(sel.get("kind", "")) == "teammate"
			if teammate_selected:
				var line_text := ""
				for line: Variant in sel.get("lines", []):
					if line is Dictionary:
						line_text += String((line as Dictionary).get("text", ""))
				_check(line_text.contains("同行者"), "teammate details should explain the teammate marker")
	_check(teammate_selected, "tapping the teammate marker did not select it")
	await _sleep_ms(120)
	await _capture("02_map_city_teammate")

	# --- Category filters -----------------------------------------------------
	rects = _panel_rects()
	var filters_map: Dictionary = _panel().get("filters")
	_tap_rect(_find_chip(rects, "npc").get_center())
	await process_frame
	await process_frame
	var npc_leaked := false
	for marker: Variant in _panel().call("_markers"):
		if marker is Dictionary and String((marker as Dictionary).get("kind", "")) == "npc":
			npc_leaked = true
	_check(not bool(filters_map.get("npc", true)) and not npc_leaked, "npc filter chip did not hide NPC markers")
	_tap_rect(_find_chip(rects, "all").get_center())
	await process_frame
	await process_frame
	_check(bool(filters_map.get("npc", false)), "all filter chip did not restore NPC markers")

	# --- POI list selection & NPC details -------------------------------------
	_check(await _list_select("poi.npc.wayfinder"), "could not select the wayfinder NPC from the POI list")
	var npc_sel: Dictionary = _panel().call("_selection")
	_check(String(npc_sel.get("kind", "")) == "npc" and String(npc_sel.get("title", "")).contains("引路人"),
		"wayfinder selection mismatch: %s" % str(npc_sel))
	var npc_actions: Array = npc_sel.get("actions", [])
	_check(npc_actions.size() >= 2 and String((npc_actions[0] as Dictionary).get("key", "")) == "navigate",
		"NPC selection should expose navigate and pin actions")
	await _sleep_ms(150)
	await _capture("03_map_city_npc_details")

	# --- Continent / world layers, locked continent, outpost preview ----------
	await _tap_tab(1)
	_check(String(_panel().get("layer")) == "continent", "continent tab did not switch layer")
	await _sleep_ms(180)
	await _capture("04_map_continent_embermoon")
	await _tap_tab(2)
	_check(String(_panel().get("layer")) == "world", "world tab did not switch layer")
	await _sleep_ms(180)
	await _capture("05_map_world")
	_check(await _list_select("continent:continent.drowned"), "drowned continent row missing in world list")
	var drowned_sel: Dictionary = _panel().call("_selection")
	var drowned_actions: Array = drowned_sel.get("actions", [])
	_check(drowned_actions.size() == 1 and not bool((drowned_actions[0] as Dictionary).get("enabled", true)),
		"drowned continent should be locked")
	var drowned_toast_before := _toast_text()
	await _panel_action(0)
	_check(String(_toast_text()) != drowned_toast_before or String(_toast_text()).length() > 0,
		"locked continent action should show a toast")
	_check(await _list_select("continent:continent.frostfall"), "frostfall continent row missing in world list")
	await _panel_action(0)
	_check(String(_panel().get("layer")) == "continent"
		and String(_panel().get("selected_continent_id")) == "continent.frostfall",
		"enter continent action did not open frostfall")
	_check(await _list_select("map:" + MAP_OUTPOST), "outpost row missing in frostfall continent list")
	var outpost_map_sel: Dictionary = _panel().call("_selection")
	_check(String(outpost_map_sel.get("kind", "")) == "map", "outpost map row did not select map")
	await _panel_action(0)
	await process_frame
	await process_frame
	_check(String(_panel().get("layer")) == "map" and String(_panel().get("selected_map_id")) == MAP_OUTPOST,
		"view-map action did not open the outpost preview")
	await _sleep_ms(220)
	await _capture("06_map_outpost_preview")
	var preview_kinds: Dictionary = {}
	for marker: Variant in _panel().call("_markers"):
		if marker is Dictionary:
			preview_kinds[String((marker as Dictionary).get("kind", ""))] = true
	_check(preview_kinds.has("waypoint") and preview_kinds.has("npc") and preview_kinds.has("portal"),
		"outpost preview markers incomplete: %s" % str(preview_kinds.keys()))
	_check(await _list_select("poi.waypoint.frostfall_outpost"), "outpost waypoint row missing in preview")
	var preview_wp_sel: Dictionary = _panel().call("_selection")
	var preview_wp_actions: Array = preview_wp_sel.get("actions", [])
	_check(preview_wp_actions.size() == 3 and not bool((preview_wp_actions[1] as Dictionary).get("enabled", true)),
		"outpost waypoint should be locked at level 1")
	await _sleep_ms(150)
	await _capture("07_map_outpost_waypoint_locked")
	await _toolbar_tap("locate")
	_check(String(_panel().get("layer")) == "map" and String(_panel().get("selected_map_id")) == MAP_CITY,
		"locate button did not return to the current city map")

	# --- Zoom, drag pan, coordinate keypad, cursor & pins ----------------------
	rects = _panel_rects()
	var zoom_map: Dictionary = _panel().get("_zoom")
	var old_zoom := float(zoom_map.get("map", 1.0))
	await _toolbar_tap("zoom_in")
	_check(float(zoom_map.get("map", 1.0)) > old_zoom, "zoom-in button did not change zoom")
	await _toolbar_tap("zoom_out")
	await _toolbar_tap("locate")
	rects = _panel_rects()
	var view: Rect2 = rects["map_view"]
	var pan_map: Dictionary = _panel().get("_pan")
	var drag_index := 701
	_push_touch(drag_index, true, view.get_center())
	_push_drag(drag_index, view.get_center() + Vector2(60, 40))
	_push_drag(drag_index, view.get_center() + Vector2(120, 80))
	_push_touch(drag_index, false, view.get_center() + Vector2(120, 80))
	await process_frame
	var pan_after: Vector2 = pan_map.get("map", Vector2.ZERO)
	_check(pan_after.length() > 5.0, "touch drag did not pan the map: %s" % pan_after)
	await _toolbar_tap("locate")
	_check(await _keypad_open(), "query button did not open the coordinate keypad")
	rects = _panel_rects()
	_tap_rect(_keypad_key_rect(rects, "clear").get_center())
	await process_frame
	_tap_rect(_keypad_key_rect(rects, "1").get_center())
	await process_frame
	_tap_rect(_keypad_key_rect(rects, "switch").get_center())
	await process_frame
	_tap_rect(_keypad_key_rect(rects, "clear").get_center())
	await process_frame
	_tap_rect(_keypad_key_rect(rects, "2").get_center())
	await process_frame
	_check(String(_panel().get("keypad_x_text")) == "1" and String(_panel().get("keypad_z_text")) == "2",
		"keypad digit taps failed: %s,%s" % [str(_panel().get("keypad_x_text")), str(_panel().get("keypad_z_text"))])
	_panel().set_query_fields("a", "2")
	await process_frame
	_tap_rect(_keypad_key_rect(_panel_rects(), "confirm").get_center())
	await process_frame
	await process_frame
	_check(bool(_panel().get("keypad_open")) and _toast_text().contains("有效坐标"),
		"invalid keypad text should toast: " + _toast_text())
	_panel().set_query_fields("999", "0")
	await process_frame
	_tap_rect(_keypad_key_rect(_panel_rects(), "confirm").get_center())
	await process_frame
	await process_frame
	_check(bool(_panel().get("keypad_open")) and _toast_text().contains("超出"),
		"out-of-bounds keypad coordinate should toast: " + _toast_text())
	await _capture("08_map_keypad_invalid")
	await _keypad_close()
	_check(await _keypad_set_cursor("-14", "14"), "keypad did not select the typed coordinate")
	await _sleep_ms(150)
	await _capture("09_map_cursor_keypad")
	var cursor_sel: Dictionary = _panel().call("_selection")
	_check(String(cursor_sel.get("kind", "")) == "cursor", "coordinate query did not select the cursor")
	await _panel_action(1)
	_check(_panel().pins_snapshot().size() == 1, "pin action did not add a map pin")
	var pins: Array = _panel().pins_snapshot()
	var pin_id := String((pins[0] as Dictionary).get("id", ""))
	await _sleep_ms(150)
	await _capture("10_map_pin")
	_check(await _list_select(pin_id), "map pin row missing from the list")
	var pin_sel: Dictionary = _panel().call("_selection")
	_check(String(pin_sel.get("kind", "")) == "pin", "pin row did not select the pin")
	await _panel_action(1)
	_check(_panel().pins_snapshot().is_empty(), "remove-pin action failed")
	_check(await _close_map_with_key(), "ESC did not close the big map")

	# --- Wayfinder kit: coordinate navigation, dialogue, one-time claim --------
	var wayfinder_target := Vector2(-6.0, 8.5)
	var wayfinder_arrived_pos := Vector2.INF
	var wf_from := _events.size()
	var wf_started := await _navigate_via_keypad("-6", "8.5")
	if not wf_started.is_empty():
		await _sleep_ms(160)
		await _capture("11_minimap_nav_route")
		var wf_arrived := await _wait_navigate(wf_from, "arrived", 15000)
		_check(not wf_arrived.is_empty(), "coordinate navigation to the wayfinder did not arrive")
		_check(await _wait_self_near(wayfinder_target, 0.75, 3000),
			"wayfinder navigation position mismatch: %s" % _self_pos())
		wayfinder_arrived_pos = _self_pos()
		_check(link.nav_path.is_empty() and not bool(_minimap_state().get("nav_active", true)),
			"same-map navigation should clear its path on arrival")
	await _sleep_ms(160)
	_check(_interact_target_id() == NPC_WAYFINDER, "wayfinder was not the interaction target: " + _interact_target_id())
	var talk := await _interact_and_wait("wayfarer", NPC_WAYFINDER)
	_check(not talk.is_empty(), "wayfarer kit talk event missing")
	_check(bool(hud.get("dialogue_visible")), "wayfarer dialogue did not open")
	await _sleep_ms(160)
	await _capture("12_wayfinder_kit_dialogue")
	await _close_dialogue()
	_check(await _wait_until(func() -> bool:
		return _bag_count_item("item.return_scroll") == 2 and _bag_count_item("item.random_scroll") == 2, 2500),
		"wayfarer kit scrolls missing: return=%d random=%d" % [_bag_count_item("item.return_scroll"), _bag_count_item("item.random_scroll")])
	var done_talk := await _interact_and_wait("wayfarer_done", NPC_WAYFINDER)
	_check(not done_talk.is_empty(), "second wayfarer talk should report the kit as already claimed")
	await _close_dialogue()
	await _sleep_ms(150)
	_check(_bag_count_item("item.return_scroll") == 2 and _bag_count_item("item.random_scroll") == 2,
		"wayfarer kit was granted twice")
	_check(int(_self_growth().get("level", 0)) == 1 and _currency("gold") == 0,
		"wayfarer kit should not change level or gold")

	# --- Quartermaster supply kit & salvage funding ----------------------------
	var qm_target := Vector2(1.2, -9.7)
	var qm_from := _events.size()
	var qm_started := await _navigate_via_keypad("1.2", "-9.7")
	if not qm_started.is_empty():
		var qm_arrived := await _wait_navigate(qm_from, "arrived", 30000)
		_check(not qm_arrived.is_empty(), "navigation to the quartermaster did not arrive")
		_check(await _wait_self_near(qm_target, 0.8, 3000), "quartermaster navigation position mismatch: %s" % _self_pos())
	await _sleep_ms(160)
	_check(_interact_target_id() == NPC_QUARTERMASTER, "quartermaster was not the interaction target: " + _interact_target_id())
	var supply_talk := await _interact_and_wait("supplied", NPC_QUARTERMASTER)
	_check(not supply_talk.is_empty(), "quartermaster supply talk event missing")
	await _close_dialogue()
	_check(await _wait_until(func() -> bool: return _bag_entry_by_item("item.night_tome").size() > 0, 2500),
		"supply kit did not fill the bag")
	await _sleep_ms(150)
	var bag_before_salvage := _bag_items().size()
	var salvage_ids: Array[String] = []
	for index in range(2, 11):
		salvage_ids.append("kit.%d" % index)
	var salvage_from := _events.size()
	_check(link.request_salvage(salvage_ids, true), "salvage request rejected locally")
	var salvage_ev := await _wait_event("salvage", salvage_from, self_id, "", "count", 9, 4000)
	_check(not salvage_ev.is_empty() and int(salvage_ev.get("gold", 0)) == 144,
		"salvage event mismatch: " + str(salvage_ev))
	_check(await _wait_until(func() -> bool:
		return _currency("gold") == 144 and _bag_items().size() == 9, 3500),
		"salvage state mismatch: gold=%d bag=%d before=%d" % [_currency("gold"), _bag_items().size(), bag_before_salvage])

	# --- Fixed-point waypoint travel, cost & cooldown ---------------------------
	_check(await _open_map_via_minimap(), "could not open the map for waypoint travel")
	await _toolbar_tap("random")
	_check(_toast_text().contains("无法使用") or _toast_text().contains("此处无法"), "random travel in city should toast: " + _toast_text())
	var city_random_toast := _toast_text()
	_check(await _set_waypoint_list(true), "waypoint list button did not switch list mode")
	_check(await _list_select("poi.waypoint.bonecrypt"), "bonecrypt waypoint row missing")
	var locked_sel: Dictionary = _panel().call("_selection")
	var locked_actions: Array = locked_sel.get("actions", [])
	_check(locked_actions.size() == 3 and not bool((locked_actions[1] as Dictionary).get("enabled", true)),
		"bonecrypt waypoint should be locked")
	await _panel_action(1)
	var locked_wp_toast := _toast_text()
	_check(locked_wp_toast.length() > 0, "locked waypoint action should toast")
	_check(await _list_select("poi.waypoint.embermoon_city"), "city waypoint row missing")
	var wp_sel: Dictionary = _panel().call("_selection")
	var wp_actions: Array = wp_sel.get("actions", [])
	_check(wp_actions.size() == 3 and String((wp_actions[1] as Dictionary).get("key", "")) == "travel"
		and bool((wp_actions[1] as Dictionary).get("enabled", false)),
		"city waypoint travel action should be enabled")
	await _sleep_ms(160)
	await _capture("13_map_waypoint_selected")
	var gold_before_wp := _currency("gold")
	var wp_from := _events.size()
	await _double_panel_action(1)
	var wp_travel_ev := await _wait_event("travel", wp_from, self_id, "", "reason", "waypoint", 3500)
	_check(not wp_travel_ev.is_empty() and int(wp_travel_ev.get("gold", 0)) == 20
		and String(wp_travel_ev.get("waypoint", "")) == "waypoint.embermoon_city",
		"waypoint travel event mismatch: " + str(wp_travel_ev))
	_check(await _wait_until(func() -> bool:
		return _self_pos().distance_to(Vector2(-10.5, 10.0)) <= 0.9 \
			and _currency("gold") == gold_before_wp - 20 and link.self_travel_cd > 0, 3500),
		"waypoint travel state mismatch: pos=%s gold=%d cd=%d" % [str(_self_pos()), _currency("gold"), link.self_travel_cd])
	var cd_after_wp := int(link.self_travel_cd)
	var wp_pos_after := _self_pos()
	_track_audio()
	await _sleep_ms(160)
	await _capture("14_city_waypoint_arrived")

	# Cooldown: local toolbar guard plus authoritative server denial.
	_check(await _open_map_via_minimap(), "could not reopen the map for cooldown denial")
	var travels_before_cd := _count_kind("travel")
	await _toolbar_tap("town")
	_check(_count_kind("travel") == travels_before_cd, "town travel emitted during cooldown")
	var cooldown_toast := _toast_text()
	_check(cooldown_toast.contains("冷却"), "cooldown toast missing: " + cooldown_toast)
	var cd_from := _events.size()
	_check(link.request_travel("town", ""), "direct cooldown travel request rejected locally")
	var cd_denied := await _wait_event("denied", cd_from, self_id, "", "reason", "travel_cooldown", 2500)
	_check(not cd_denied.is_empty(), "server did not deny travel_cooldown")
	await _sleep_ms(120)
	await _capture("15_map_cooldown_denial")
	_check(await _close_map_via_button(), "close button did not close the cooldown map")

	# --- Cross-map navigation through the city portal ---------------------------
	_check(await _open_map_via_minimap(), "could not open the map for portal navigation")
	_check(await _list_select("poi.portal.city_to_wild"), "city_to_wild portal POI missing from the list")
	var portal_sel: Dictionary = _panel().call("_selection")
	var portal_actions: Array = portal_sel.get("actions", [])
	_check(portal_actions.size() == 3 and String((portal_actions[0] as Dictionary).get("key", "")) == "navigate"
		and bool((portal_actions[0] as Dictionary).get("enabled", false)),
		"portal navigate action missing: %s" % str(portal_actions))
	_check(String((portal_actions[0] as Dictionary).get("label", "")).contains("前往"),
		"portal primary action should lead to the destination map")
	await _sleep_ms(160)
	await _capture("16_map_portal_details")
	var route_from := _events.size()
	await _panel_action(0)
	var cross_started := await _wait_event("navigate", route_from, self_id, "", "reason", "started", 3000)
	_check(not cross_started.is_empty(), "cross-map navigate did not start")
	var route_path := link.nav_path.duplicate(true)
	_check(not route_path.is_empty() and String(route_path.get("target_map", "")) == MAP_WILDS,
		"cross-map nav_path target mismatch: " + str(route_path))
	var route_hops: Array = route_path.get("route", [])
	_check(route_hops.size() >= 1 and String((route_hops[0] as Dictionary).get("portal", "")) == "portal.city_to_wild",
		"cross-map nav_path route mismatch: " + str(route_hops))
	_check(not link.self_nav.is_empty() and String(link.self_nav.get("target_map", "")) == MAP_WILDS,
		"server nav state mismatch during cross-map navigation")
	_check(await _wait_until(func() -> bool: return _banner_has("开始寻路") or _floater_has("开始寻路"), 1500),
		"navigation start feedback missing")
	await _sleep_ms(220)
	await _capture("17_minimap_crossmap_arrow")
	_check(await _map_open_with_key(), "M key did not open the map during navigation")
	await _sleep_ms(180)
	await _capture("18_map_crossmap_route")
	_check(await _close_map_via_button(), "close map during navigation failed")
	_check(await _wait_map_ready(MAP_WILDS, 25000), "portal did not transfer to the wilds")
	var arrival_banners := _banner_texts()
	_track_audio()
	var wild_arrived := await _wait_event("navigate", route_from, self_id, "", "reason", "arrived", 16000)
	_check(not wild_arrived.is_empty(), "cross-map navigation did not resume and arrive in the wilds")
	_check(await _wait_until(func() -> bool: return _has_waypoint("waypoint.embermoon_wilds"), 3000),
		"wilds waypoint did not unlock on visit")
	var wp_unlock_ev := await _wait_event("waypoint", route_from, self_id, "", "waypoint", "waypoint.embermoon_wilds", 3000)
	_check(not wp_unlock_ev.is_empty() and String(wp_unlock_ev.get("reason", "")) == "unlocked",
		"wilds waypoint unlock event missing")
	_check(await _wait_self_near(Vector2(-52.0, 5.0), 0.75, 3000),
		"wilds waypoint arrival position mismatch: %s" % _self_pos())
	var wild_arrived_pos := _self_pos()
	_check(link.nav_path.is_empty() and not bool(_minimap_state().get("nav_active", true)),
		"navigation path should clear after cross-map arrival")
	await _sleep_ms(160)
	await _capture("19_wilds_waypoint_unlocked")
	_track_audio()

	# --- Manual interruption -----------------------------------------------------
	var manual_result: Dictionary = {}
	var manual_from := _events.size()
	var manual_started := await _navigate_via_keypad("-58", "2")
	if not manual_started.is_empty():
		await _sleep_ms(140)
		_stick_begin()
		_stick_to_world(Vector2(0, 1))
		var manual_ev := await _wait_event("navigate", manual_from, self_id, "", "reason", "manual", 3000)
		_stick_to_world(Vector2(0, 0))
		_stick_end()
		_check(not manual_ev.is_empty(), "manual stick input did not interrupt navigation")
		_check(await _wait_until(func() -> bool: return link.self_nav.is_empty() and link.nav_path.is_empty(), 2500),
			"navigation state did not clear after manual interruption")
		manual_result = {"started": manual_started, "event": manual_ev,
			"cleared": link.self_nav.is_empty() and link.nav_path.is_empty()}

	# --- Stop navigation from the map toolbar -----------------------------------
	var stop_result: Dictionary = {}
	var stop_from := _events.size()
	var stop_started := await _navigate_via_keypad("-60", "-4")
	if not stop_started.is_empty():
		await _sleep_ms(220)
		_check(await _map_open_with_key(), "M key did not open the map during navigation")
		await _sleep_ms(180)
		await _capture("20_map_nav_route_stop")
		await _toolbar_tap("stop_nav")
		var cancelled_ev := await _wait_event("navigate", stop_from, self_id, "", "reason", "cancelled", 3000)
		_check(not cancelled_ev.is_empty(), "stop navigation button did not cancel navigation")
		_check(await _wait_until(func() -> bool: return link.self_nav.is_empty() and link.nav_path.is_empty(), 2500),
			"navigation state did not clear on stop")
		_check(await _close_map_via_button(), "close map after stopping navigation failed")
		stop_result = {"started": stop_started, "event": cancelled_ev,
			"cleared": link.self_nav.is_empty() and link.nav_path.is_empty()}

	# --- Unreachable coordinate feedback ----------------------------------------
	_check(await _open_map_via_minimap(), "could not open the map for unreachable coordinate")
	var unreach_from := _events.size()
	_check(await _keypad_confirm("68", "-48"), "unreachable test coordinate was rejected by the keypad")
	_check(String(_panel().get("selected_id")) == "cursor", "unreachable test coordinate did not set cursor")
	await _panel_action(0)
	var unreach_denied := await _wait_event("denied", unreach_from, self_id, "", "reason", "unreachable", 3000)
	_check(not unreach_denied.is_empty(), "server did not deny the unreachable coordinate")
	await _sleep_ms(120)
	var unreachable_feedback_seen := _floater_has("无法抵达") or _toast_text().contains("无法抵达")
	_check(unreachable_feedback_seen,
		"unreachable feedback missing: float=%s toast=%s" % [str(_floater_has("无法抵达")), _toast_text()])
	_check(await _wait_until(func() -> bool: return link.self_nav.is_empty() and link.nav_goal.is_empty(), 2000),
		"unreachable denial left a navigation goal active")
	await _capture("21_wilds_unreachable_feedback")

	# --- Level gate: local panel guard and server authoritative denial ----------
	_check(await _open_map_via_minimap(), "could not open the map for level gate")
	await _tap_tab(1)
	_check(await _list_select("map:map.bonecrypt_1"), "bonecrypt map row missing in continent list")
	var bc_sel: Dictionary = _panel().call("_selection")
	var bc_actions: Array = bc_sel.get("actions", [])
	_check(bc_actions.size() >= 2 and not bool((bc_actions[1] as Dictionary).get("enabled", true)),
		"bonecrypt navigate should be disabled at level 1")
	var level_disabled_text := String((bc_actions[1] as Dictionary).get("disabled_text", ""))
	_check(level_disabled_text.contains("等级不足"), "level gate disabled text mismatch: " + level_disabled_text)
	await _panel_action(1)
	var level_toast := _toast_text()
	_check(level_toast.contains("等级不足"), "level gate panel toast missing: " + level_toast)
	var gate_from := _events.size()
	_check(link.request_navigate("map.bonecrypt_1", -30.5, 0.0), "direct level-gated navigate rejected locally")
	var gate_denied := await _wait_event("denied", gate_from, self_id, "", "reason", "level_too_low", 2500)
	_check(not gate_denied.is_empty(), "server did not deny level_too_low navigation")
	_check(await _wait_until(func() -> bool: return link.self_nav.is_empty() and link.nav_goal.is_empty(), 2000),
		"level gate denial left a navigation goal active")
	await _sleep_ms(120)
	await _capture("22_map_level_gate_toast")
	_check(await _close_map_via_button(), "close map after level gate failed")

	# --- Settle back at the wilds waypoint for the restart handoff --------------
	_check(await _open_map_via_minimap(), "could not open map for the final waypoint return")
	_check(await _set_waypoint_list(true), "waypoint list did not open for the final return")
	_check(await _list_select("poi.waypoint.embermoon_wilds"), "wilds waypoint missing for the final return")
	var settle_from := _events.size()
	await _panel_action(0)
	var settle_arrived := await _wait_event("navigate", settle_from, self_id, "", "reason", "arrived", 12000)
	_check(not settle_arrived.is_empty(), "final navigation back to the wilds waypoint failed")
	_check(await _wait_self_near(Vector2(-52.0, 5.0), 0.9, 3000),
		"final waypoint return position mismatch: %s" % _self_pos())

	# --- Final state & settlement evidence --------------------------------------
	_check(_self_alive(), "character should be alive at the end of the initial phase")
	await _sleep_ms(140)
	await _capture("23_wilds_initial_final")
	var initial_final_pos := _self_pos()
	_track_audio()
	var audio_checks: Dictionary = {}
	for clip in ["map_open", "map_close", "map_tab", "map_pin", "nav_start", "nav_arrive", "nav_cancel",
			"travel_cast", "travel_arrive", "waypoint_unlock"]:
		audio_checks[clip] = bool(_audio_seen.get(clip, false))
	_check(bool(audio_checks["map_open"]) and bool(audio_checks["map_close"]) and bool(audio_checks["map_tab"]),
		"map UI audio feedback missing: " + str(audio_checks))
	_check(bool(audio_checks["nav_start"]) and bool(audio_checks["nav_arrive"]) and bool(audio_checks["nav_cancel"]),
		"navigation audio feedback missing: " + str(audio_checks))
	_check(bool(audio_checks["travel_cast"]) and bool(audio_checks["travel_arrive"]) and bool(audio_checks["waypoint_unlock"]),
		"travel audio feedback missing: " + str(audio_checks))
	notes["initial"] = {
		"fresh": fresh,
		"teammate_selected": teammate_selected,
		"wayfinder_nav": {"target": [wayfinder_target.x, wayfinder_target.y],
			"pos": [wayfinder_arrived_pos.x, wayfinder_arrived_pos.y]},
		"kit": {"return_scrolls": _bag_count_item("item.return_scroll"), "random_scrolls": _bag_count_item("item.random_scroll"),
			"done_talk": not done_talk.is_empty()},
		"salvage": {"count": int(salvage_ev.get("count", 0)), "gold": int(salvage_ev.get("gold", 0)),
			"bag_after": _bag_items().size()},
		"waypoint_travel": {
			"event": wp_travel_ev, "pos": [wp_pos_after.x, wp_pos_after.y],
			"gold_before": gold_before_wp, "gold_after": _currency("gold"), "cooldown_ticks": cd_after_wp,
		},
		"denials": {
			"city_random_toast": city_random_toast, "locked_waypoint_toast": locked_wp_toast,
			"cooldown_toast": cooldown_toast, "cooldown_event": cd_denied,
			"unreachable_event": unreach_denied, "unreachable_float": unreachable_feedback_seen,
			"level_panel_toast": level_toast, "level_disabled_text": level_disabled_text,
			"level_denial_event": gate_denied,
		},
		"cross_map": {
			"nav_path": route_path, "started": cross_started, "arrived": wild_arrived,
			"waypoint_event": wp_unlock_ev, "banners": arrival_banners,
			"map_id": link.map_id, "pos": [wild_arrived_pos.x, wild_arrived_pos.y],
			"waypoints": _growth_waypoints(), "town_bind": _town_bind(), "gold": _currency("gold"),
			"return_scrolls": _bag_count_item("item.return_scroll"),
			"random_scrolls": _bag_count_item("item.random_scroll"),
		},
		"manual_interrupt": manual_result,
		"stop_nav": stop_result,
		"final_pos": [initial_final_pos.x, initial_final_pos.y],
		"audio": audio_checks,
		"frames": _frame_summary(),
		"renderer": {
			"method": RenderingServer.get_current_rendering_method(),
			"adapter": RenderingServer.get_video_adapter_name(),
		},
	}


func _run_resume() -> void:
	sampler.reset()
	notes["phase"] = "resume"
	if not await _enter_and_wait_world(MAP_WILDS):
		return
	_check(await _wait_until(func() -> bool:
		return _has_waypoint("waypoint.embermoon_wilds") and _has_waypoint("waypoint.frostfall_outpost"), 5000),
		"persisted or level-granted waypoints missing: %s" % str(_growth_waypoints()))
	await _sleep_ms(350)
	var restored := {
		"level": int(_self_growth().get("level", 0)),
		"map_id": link.map_id,
		"pos": [_self_pos().x, _self_pos().y],
		"waypoints": _growth_waypoints(),
		"town_bind": _town_bind(),
		"gold": _currency("gold"),
		"travel_cd": int(link.self_travel_cd),
		"return_scrolls": _bag_count_item("item.return_scroll"),
		"random_scrolls": _bag_count_item("item.random_scroll"),
	}
	_check(int(restored["level"]) == 26, "fixture level mismatch: %d" % int(restored["level"]))
	_check(String(restored["map_id"]) == MAP_WILDS, "persisted map mismatch: " + String(restored["map_id"]))
	_check(_self_pos().distance_to(Vector2(-52.0, 5.0)) <= 1.5, "persisted position mismatch: %s" % _self_pos())
	_check(_has_waypoint("waypoint.embermoon_city") and _has_waypoint("waypoint.embermoon_wilds")
		and _has_waypoint("waypoint.frostfall_outpost"), "persisted waypoints mismatch: %s" % str(_growth_waypoints()))
	_check(String(restored["town_bind"]) == MAP_CITY, "persisted town bind mismatch: " + String(restored["town_bind"]))
	_check(int(restored["gold"]) == 124, "persisted gold mismatch: %d" % int(restored["gold"]))
	_check(int(restored["return_scrolls"]) == 2 and int(restored["random_scrolls"]) == 2,
		"persisted wayfinder scrolls mismatch: %d/%d" % [int(restored["return_scrolls"]), int(restored["random_scrolls"])])
	_check(int(restored["travel_cd"]) == 0, "travel cooldown should have expired before resume")
	await _capture("20_resumed_wilds_minimap")

	# --- Combat lock: engage monsters, verify panel & server both refuse travel --
	_check(await _open_map_via_minimap(), "could not open the map for combat lock")
	_track_audio()
	_check(await _list_select("poi.monster.ash_road"), "ash_road monster POI missing in wilds list")
	var monster_sel: Dictionary = _panel().call("_selection")
	_check(String(monster_sel.get("kind", "")) == "monster", "ash_road row did not select a monster POI")
	await _sleep_ms(160)
	await _capture("21_map_wilds_monster_selected")
	var hurt_from := _events.size()
	await _panel_action(0)
	var hurt_ev := await _wait_event("hurt", hurt_from, "", self_id, "", null, 12000)
	_check(not hurt_ev.is_empty(), "monster group did not damage the player for the combat lock test")
	_check(await _wait_until(func() -> bool: return bool(_minimap_state().get("in_combat_lock", false)), 1500),
		"client combat lock did not engage after taking damage")
	_check(await _map_open_with_key(), "M key did not open the map during combat lock")
	await _sleep_ms(160)
	var travels_before_combat := _count_kind("travel")
	await _toolbar_tap("random")
	var combat_toast := _toast_text()
	_check(combat_toast.contains("战斗"), "combat lock toast missing: " + combat_toast)
	_check(_count_kind("travel") == travels_before_combat, "random travel emitted during combat lock")
	await _sleep_ms(120)
	await _capture("22_map_combat_lock_toast")
	var combat_from := _events.size()
	_check(link.request_travel("random", ""), "direct combat-lock travel rejected locally")
	var combat_denied := await _wait_event("denied", combat_from, self_id, "", "reason", "in_combat", 2500)
	_check(not combat_denied.is_empty(), "server did not deny travel in_combat")
	# Escape to the wilds waypoint safe camp.
	_check(await _set_waypoint_list(true), "waypoint list did not open during combat lock")
	_check(await _list_select("poi.waypoint.embermoon_wilds"), "wilds waypoint row missing during escape")
	var escape_from := _events.size()
	await _panel_action(0)
	var escape_arrived := await _wait_event("navigate", escape_from, self_id, "", "reason", "arrived", 28000)
	_check(not escape_arrived.is_empty() and _self_alive(), "escape navigation to the wilds waypoint failed")
	_check(await _wait_self_near(Vector2(-52.0, 5.0), 1.0, 4000), "escape position mismatch: %s" % _self_pos())
	_check(await _wait_until(func() -> bool:
		return int(link.self_travel_cd) == 0 and not bool(_minimap_state().get("in_combat_lock", false)), 12000),
		"travel cooldown or combat lock should clear before the random scroll test")

	# --- Safe-zone random travel denied by the server ---------------------------
	_check(await _open_map_via_minimap(), "could not open the map for safe-zone denial")
	var safe_from := _events.size()
	var travels_before_safe := _count_kind("travel")
	await _toolbar_tap("random", true)
	var safe_denied := await _wait_event("denied", safe_from, self_id, "", "reason", "forbid_safe_zone", 3000)
	_check(not safe_denied.is_empty(), "server did not deny random travel in the safe zone")
	_check(_count_kind("travel") == travels_before_safe, "safe-zone denial should not emit travel")
	await _sleep_ms(160)
	var safe_float_shown := _floater_has("安全区") or _toast_text().contains("安全区")
	_check(safe_float_shown,
		"safe-zone denial feedback missing: float=%s toast=%s" % [str(_floater_has("安全区")), _toast_text()])
	_check(_bag_count_item("item.random_scroll") == 2, "safe-zone denial consumed a random scroll")
	await _capture("23_wilds_safezone_denial")

	# --- Random scroll travel from the bag outside the safe zone ---------------
	var outside_target := Vector2(-40.0, -2.5)
	var out_from := _events.size()
	var out_started := await _navigate_via_keypad("-40", "-2.5")
	if not out_started.is_empty():
		var out_arrived := await _wait_navigate(out_from, "arrived", 14000)
		_check(not out_arrived.is_empty(), "navigation outside the safe camp did not arrive")
		_check(await _wait_self_near(outside_target, 0.9, 4000), "outside-camp position mismatch: %s" % _self_pos())
	await _sleep_ms(140)
	await _capture("24_wilds_outside_camp")
	_check(await _open_bag(), "bag did not open")
	var scroll_instance := await _bag_select_item("item.random_scroll")
	_check(not scroll_instance.is_empty(), "random scroll could not be selected in the bag")
	_check(String(_bag().call("_primary_action")) == "use", "random scroll primary action should be use")
	await _sleep_ms(140)
	await _capture("25_bag_random_scroll_selected")
	var use_from := _events.size()
	var gold_before_random := _currency("gold")
	var pos_before_random := _self_pos()
	var random_hurt_from := _events.size()
	_check(await _bag_use_selected(), "bag use tap failed")
	var use_ev := await _wait_event("use", use_from, self_id, "", "item", "item.random_scroll", 3000)
	var random_ev := await _wait_event("travel", use_from, self_id, "", "reason", "random", 3000)
	_check(not random_ev.is_empty() and int(random_ev.get("gold", 0)) == 0,
		"random travel event missing: " + str(random_ev))
	_check(await _close_bag(), "bag did not close after using the random scroll")
	_check(await _wait_until(func() -> bool:
		var pos := _self_pos()
		return pos.is_finite() and pos.distance_to(pos_before_random) >= 17.2 and link.self_travel_cd > 0 \
			and _bag_count_item("item.random_scroll") == 1, 4500),
		"random travel landing mismatch: pos=%s moved=%.1f cd=%d scrolls=%d" % [str(_self_pos()),
			_self_pos().distance_to(pos_before_random), link.self_travel_cd, _bag_count_item("item.random_scroll")])
	var random_land_pos := _self_pos()
	var random_cd := int(link.self_travel_cd)
	var random_gold_after := _currency("gold")
	_track_audio()
	await _sleep_ms(140)
	await _capture("26_wilds_random_landed")
	# The landing is server-picked away from monster packs; prove the player can
	# safely wait out the cooldown (no damage taken) and inspect the map.
	random_hurt_from = _events.size()
	_check(await _open_map_via_minimap(), "could not open the map after random landing")
	await _sleep_ms(200)
	await _capture("27_map_wilds_after_random")
	_check(bool(_panel().pins_snapshot().is_empty()), "unexpected map pins before final capture")
	_check(await _close_map_with_key(), "ESC did not close the map after random landing")
	_check(await _wait_until(func() -> bool:
		return int(link.self_travel_cd) == 0 and _self_alive(), 36000),
		"travel cooldown did not expire after random travel: %d" % link.self_travel_cd)
	var random_hurt := 0
	for index in range(random_hurt_from, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) == "hurt" and String(event.get("target", "")) == self_id:
			random_hurt += 1
	_check(random_hurt == 0, "random travel landing was not safe: took %d hits while waiting" % random_hurt)
	_check(_self_pos().distance_to(random_land_pos) <= 0.6, "player drifted while waiting at the random landing")
	_track_audio()
	await _capture("28_wilds_random_safe_wait")

	# --- Town return with a return scroll from the bag -------------------------
	_check(await _open_map_via_minimap(), "could not open the map for town return")
	var town_from := _events.size()
	var return_before := _bag_count_item("item.return_scroll")
	await _toolbar_tap("town", true)
	_check(await _wait_map_ready(MAP_CITY, 20000), "town return did not transfer to the city")
	var town_banners := _banner_texts()
	_track_audio()
	await _sleep_ms(220)
	_check(_self_pos().distance_to(Vector2(0.0, 16.0)) <= 1.0, "town return spawn mismatch: %s" % _self_pos())
	_check(_bag_count_item("item.return_scroll") == return_before - 1, "return scroll count mismatch: %d" % _bag_count_item("item.return_scroll"))
	_check(_currency("gold") == gold_before_random, "town return with scroll should not spend gold")
	_check(int(link.self_travel_cd) > 0, "town return should start the travel cooldown")
	_check(_banner_has("抵达") or _banner_has("传送"), "town return feedback missing: " + str(town_banners))
	var town_pos_after := _self_pos()
	var town_scrolls_after := _bag_count_item("item.return_scroll")
	var town_gold_after := _currency("gold")
	await _capture("29_city_town_return_arrived")

	# --- Multi-hop cross-map navigation: city -> bonecrypt_1 -> bonecrypt_2 ------
	_check(await _open_map_via_minimap(), "could not open the map for multi-hop navigation")
	await _tap_tab(1)
	_track_audio()
	_check(await _list_select("map:" + MAP_BONECRYPT_2), "bonecrypt_2 row missing in continent list")
	var bc2_sel: Dictionary = _panel().call("_selection")
	var bc2_actions: Array = bc2_sel.get("actions", [])
	_check(bc2_actions.size() >= 2 and bool((bc2_actions[1] as Dictionary).get("enabled", false)),
		"bonecrypt_2 navigate action should be enabled at level 26: " + str(bc2_actions))
	var multi_from := _events.size()
	await _panel_action(1)
	var multi_started := await _wait_event("navigate", multi_from, self_id, "", "reason", "started", 3000)
	_check(not multi_started.is_empty(), "multi-hop navigate did not start")
	var multi_path := link.nav_path.duplicate(true)
	var multi_hops: Array = multi_path.get("route", [])
	_check(multi_hops.size() == 2 and String(multi_path.get("target_map", "")) == MAP_BONECRYPT_2,
		"multi-hop route mismatch: " + str(multi_path))
	await _sleep_ms(220)
	await _capture("30_minimap_multihop_arrow")
	_check(await _wait_map_ready("map.bonecrypt_1", 25000), "multihop navigation did not transfer to bonecrypt_1")
	_check(await _wait_map_ready(MAP_BONECRYPT_2, 45000), "multihop navigation did not transfer to bonecrypt_2")
	var multi_arrived := await _wait_event("navigate", multi_from, self_id, "", "reason", "arrived", 20000)
	_check(not multi_arrived.is_empty(), "multi-hop navigation did not arrive at bonecrypt_2 spawn")
	_check(await _wait_self_near(Vector2(-34.0, 0.0), 1.0, 4000), "bonecrypt_2 arrival position mismatch: %s" % _self_pos())
	var multi_pos_after := _self_pos()
	_check(link.nav_path.is_empty(), "nav path should clear after multi-hop arrival")
	await _sleep_ms(140)
	await _capture("31_bonecrypt2_arrived")

	# --- Boss arena no-teleport zone -------------------------------------------
	var arena_from := _events.size()
	var arena_started := await _navigate_via_keypad("18", "6")
	if not arena_started.is_empty():
		var arena_arrived := await _wait_navigate(arena_from, "arrived", 26000)
		_check(not arena_arrived.is_empty(), "navigation into the boss arena did not arrive")
		_check(await _wait_self_near(Vector2(18.0, 6.0), 1.0, 5000), "boss arena position mismatch: %s" % _self_pos())
	_check(await _open_map_via_minimap(), "could not open the map inside the boss arena")
	await _sleep_ms(160)
	var no_tp_travels := _count_kind("travel")
	await _toolbar_tap("town")
	var no_tp_toast := _toast_text()
	_check(no_tp_toast.contains("禁传"), "boss arena town travel should be blocked locally: " + no_tp_toast)
	_check(_count_kind("travel") == no_tp_travels, "town travel emitted inside the no-teleport zone")
	await _sleep_ms(120)
	await _capture("32_map_boss_arena_no_teleport")
	var no_tp_from := _events.size()
	_check(link.request_travel("town", ""), "direct no-teleport travel rejected locally")
	var no_tp_denied := await _wait_event("denied", no_tp_from, self_id, "", "reason", "no_teleport_zone", 2500)
	_check(not no_tp_denied.is_empty(), "server did not deny no_teleport_zone")
	_check(await _close_map_via_button(), "close map in boss arena failed")
	_check(_self_alive(), "character should be alive inside the boss arena")
	var exit_from := _events.size()
	var exit_started := await _navigate_via_keypad("-34", "0")
	if not exit_started.is_empty():
		var exit_arrived := await _wait_navigate(exit_from, "arrived", 30000)
		_check(not exit_arrived.is_empty() and _self_alive(), "could not navigate out of the boss arena")
		_check(await _wait_self_near(Vector2(-34.0, 0.0), 1.2, 5000), "arena exit position mismatch: %s" % _self_pos())
	_check(await _wait_until(func() -> bool:
		return int(link.self_travel_cd) == 0 and not bool(_minimap_state().get("in_combat_lock", false)), 12000),
		"travel cooldown or combat lock did not clear before the outpost waypoint: cd=%d" % link.self_travel_cd)

	# --- Cross-continent waypoint travel to the frostfall outpost --------------
	_check(await _open_map_via_minimap(), "could not open the map for outpost waypoint")
	_check(await _set_waypoint_list(true), "waypoint list did not open for outpost travel")
	_check(await _list_select("poi.waypoint.frostfall_outpost"), "outpost waypoint row missing")
	var outpost_wp_sel: Dictionary = _panel().call("_selection")
	var outpost_actions: Array = outpost_wp_sel.get("actions", [])
	_check(outpost_actions.size() == 3 and bool((outpost_actions[1] as Dictionary).get("enabled", false)),
		"outpost waypoint travel should be enabled: " + str(outpost_actions))
	var outpost_lines := ""
	for line: Variant in outpost_wp_sel.get("lines", []):
		if line is Dictionary:
			outpost_lines += String((line as Dictionary).get("text", "")) + "|"
	_check(outpost_lines.contains("跨大陆"), "outpost waypoint should show the cross-continent hint: " + outpost_lines)
	await _sleep_ms(160)
	await _capture("33_map_outpost_waypoint")
	var gold_before_outpost := _currency("gold")
	await _double_panel_action(1)
	_check(await _wait_map_ready(MAP_OUTPOST, 20000), "cross-continent waypoint travel did not transfer to outpost")
	_check(await _wait_until(func() -> bool:
		return _currency("gold") == gold_before_outpost - 45 and _self_pos().distance_to(Vector2(-10.0, 4.0)) <= 1.1 \
			and _town_bind() == MAP_OUTPOST and int(link.self_travel_cd) > 0, 3500),
		"outpost waypoint state mismatch: gold=%d pos=%s bind=%s cd=%d" % [_currency("gold"), str(_self_pos()), _town_bind(), link.self_travel_cd])
	var outpost_banners := _banner_texts()
	_check(_banner_has("抵达") or _banner_has("传送"), "outpost arrival feedback missing: " + str(outpost_banners))
	var outpost_gold_after := _currency("gold")
	var outpost_town_bind := _town_bind()
	_track_audio()
	await _sleep_ms(160)
	await _capture("34_outpost_arrived")
	_check(await _open_map_via_minimap(), "could not open the outpost map")
	await _sleep_ms(220)
	await _capture("35_map_outpost_current")
	var outpost_kinds: Dictionary = {}
	for marker: Variant in _panel().call("_markers"):
		if marker is Dictionary:
			outpost_kinds[String((marker as Dictionary).get("kind", ""))] = true
	_check(outpost_kinds.has("waypoint") and outpost_kinds.has("npc") and outpost_kinds.has("portal"),
		"outpost live markers incomplete: " + str(outpost_kinds.keys()))

	# --- Outpost portal auto-navigation back to the city -----------------------
	_check(await _list_select("poi.portal.outpost_to_city"), "outpost portal POI missing")
	var op_sel: Dictionary = _panel().call("_selection")
	var op_actions: Array = op_sel.get("actions", [])
	_check(op_actions.size() == 3 and bool((op_actions[0] as Dictionary).get("enabled", false)),
		"outpost portal navigate action should be enabled")
	await _sleep_ms(150)
	await _capture("36_map_outpost_portal_details")
	var return_from := _events.size()
	await _panel_action(0)
	var return_started := await _wait_event("navigate", return_from, self_id, "", "reason", "started", 3000)
	_check(not return_started.is_empty(), "outpost portal navigation did not start")
	_check(await _wait_map_ready(MAP_CITY, 25000), "outpost portal did not transfer to city")
	_track_audio()
	var return_arrived := await _wait_event("navigate", return_from, self_id, "", "reason", "arrived", 20000)
	_check(not return_arrived.is_empty(), "outpost portal navigation did not resume to the city waypoint")
	_check(await _wait_self_near(Vector2(-10.5, 10.0), 1.0, 4000),
		"city waypoint arrival mismatch after outpost portal: %s" % _self_pos())
	var return_pos_after := _self_pos()
	await _sleep_ms(160)
	await _capture("37_city_via_outpost_portal")

	# --- Final cross-continent waypoint travel to the outpost ------------------
	_check(await _wait_until(func() -> bool: return int(link.self_travel_cd) == 0, 15000),
		"travel cooldown did not clear before the final outpost travel")
	_check(await _open_map_via_minimap(), "could not open the map for the final outpost travel")
	_check(await _set_waypoint_list(true), "waypoint list did not open for the final outpost travel")
	_check(await _list_select("poi.waypoint.frostfall_outpost"), "outpost waypoint row missing for the final travel")
	var final_gold_before := _currency("gold")
	await _double_panel_action(1)
	_check(await _wait_map_ready(MAP_OUTPOST, 20000), "final cross-continent waypoint travel did not transfer to outpost")
	_check(await _wait_until(func() -> bool:
		return _currency("gold") == final_gold_before - 45 and _self_pos().distance_to(Vector2(-10.0, 4.0)) <= 1.1 \
			and _town_bind() == MAP_OUTPOST and int(link.self_travel_cd) > 0, 3500),
		"final outpost state mismatch: gold=%d pos=%s bind=%s cd=%d" % [_currency("gold"), str(_self_pos()), _town_bind(), link.self_travel_cd])
	_track_audio()
	await _sleep_ms(180)
	await _capture("38_outpost_final")
	_check(_self_alive(), "character should be alive at the end of the resume phase")
	var audio_checks: Dictionary = {}
	for clip in ["map_open", "map_close", "map_tab", "travel_cast", "travel_arrive", "waypoint_unlock", "nav_start", "nav_arrive"]:
		audio_checks[clip] = bool(_audio_seen.get(clip, false))
	notes["resume"] = {
		"restored": restored,
		"combat_lock": {
			"hurt_received": not hurt_ev.is_empty(), "panel_toast": combat_toast,
			"server_denial": combat_denied, "escaped": not escape_arrived.is_empty(),
		},
		"random": {
			"use_event": use_ev, "travel_event": random_ev,
			"pos_before": [pos_before_random.x, pos_before_random.y],
			"pos_after": [random_land_pos.x, random_land_pos.y],
			"moved_m": random_land_pos.distance_to(pos_before_random),
			"cooldown_ticks": random_cd, "gold": random_gold_after,
			"random_scrolls": _bag_count_item("item.random_scroll"),
			"safe_wait_hurt": random_hurt,
		},
		"safe_zone_denial": {"event": safe_denied, "float_shown": safe_float_shown},
		"town_return": {
			"banners": town_banners, "pos": [town_pos_after.x, town_pos_after.y],
			"return_scrolls": town_scrolls_after, "gold": town_gold_after,
		},
		"multihop": {
			"nav_path": multi_path, "hops": multi_hops, "event": multi_arrived,
			"pos": [multi_pos_after.x, multi_pos_after.y],
		},
		"no_teleport": {
			"panel_toast": no_tp_toast, "server_denial": no_tp_denied,
		},
		"outpost_travel": {
			"lines": outpost_lines, "gold_before": gold_before_outpost, "gold_after": outpost_gold_after,
			"banners": outpost_banners, "town_bind": outpost_town_bind,
		},
		"outpost_portal_return": {
			"started": return_started, "arrived": return_arrived,
			"pos": [return_pos_after.x, return_pos_after.y],
		},
		"final": {
			"map_id": link.map_id, "pos": [_self_pos().x, _self_pos().y],
			"gold": _currency("gold"), "town_bind": _town_bind(),
			"waypoints": _growth_waypoints(), "travel_cd": int(link.self_travel_cd),
			"return_scrolls": _bag_count_item("item.return_scroll"),
			"random_scrolls": _bag_count_item("item.random_scroll"),
		},
		"audio": audio_checks,
		"frames": _frame_summary(),
		"renderer": {
			"method": RenderingServer.get_current_rendering_method(),
			"adapter": RenderingServer.get_video_adapter_name(),
		},
	}


func _run_low() -> void:
	sampler.reset()
	notes["phase"] = "low"
	if not await _enter_and_wait_world(MAP_OUTPOST):
		return
	_check(await _wait_until(func() -> bool: return _has_waypoint("waypoint.frostfall_outpost"), 4000),
		"low-quality resume lost the outpost waypoint")
	await _sleep_ms(320)
	var restored := {
		"level": int(_self_growth().get("level", 0)),
		"map_id": link.map_id,
		"pos": [_self_pos().x, _self_pos().y],
		"waypoints": _growth_waypoints(),
		"town_bind": _town_bind(),
		"gold": _currency("gold"),
		"return_scrolls": _bag_count_item("item.return_scroll"),
		"random_scrolls": _bag_count_item("item.random_scroll"),
	}
	_check(String(restored["map_id"]) == MAP_OUTPOST, "low-quality map mismatch: " + String(restored["map_id"]))
	_check(String(restored["town_bind"]) == MAP_OUTPOST, "low-quality town bind mismatch: " + String(restored["town_bind"]))
	_check(int(restored["gold"]) == 34, "low-quality gold mismatch: %d" % int(restored["gold"]))
	_check(int(restored["return_scrolls"]) == 1 and int(restored["random_scrolls"]) == 1,
		"low-quality scrolls mismatch: %d/%d" % [int(restored["return_scrolls"]), int(restored["random_scrolls"])])
	_check(await _map_open_with_key(), "M key did not open the map in low quality")
	await _sleep_ms(200)
	await _capture("40_low_outpost_map")
	await _tap_tab(1)
	_check(String(_panel().get("layer")) == "continent", "low-quality continent tab failed")
	await _sleep_ms(150)
	await _capture("41_low_continent")
	await _tap_tab(2)
	_check(String(_panel().get("layer")) == "world", "low-quality world tab failed")
	await _sleep_ms(150)
	await _capture("42_low_world")
	await _tap_tab(0)
	await _sleep_ms(120)
	_check(await _close_map_via_button(), "close map failed in low quality")
	await _sleep_ms(150)
	await _capture("43_low_outpost_world")
	notes["low"] = {
		"restored": restored,
		"frames": _frame_summary(),
		"renderer": {
			"method": RenderingServer.get_current_rendering_method(),
			"adapter": RenderingServer.get_video_adapter_name(),
		},
	}
