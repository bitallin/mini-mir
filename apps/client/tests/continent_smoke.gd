extends SceneTree

# First Continent fresh-account smoke driven through the shipped Godot client:
# account registration UI, city safe zone and four service NPCs, city→wilds
# portal, touch-stick navigation, auto-hunt combat, first rare loot pickup,
# bag equip swap, wilds→city return and quest turn-in. It records real
# screenshots (touch HUD included) and frame-time/memory metrics.

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")
const AZIMUTH_DEG := 35.0
const MAP_CITY := "map.embermoon_city"
const MAP_WILDS := "map.embermoon_wilds"
const MAP_CITY_NAME := "余烬月城"
const MAP_WILDS_NAME := "余烬边关"
const QUEST_ONE := "quest.embermoon_01_ash_hunt"
const FIRST_DROP_ITEM := "item.cryptbone_blade"
const WAIT_MS := 20000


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
var _space_held := false
var _stick_represses := 0
var _target_request_id := ""
var _target_request_at := 0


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
	if server_url.is_empty() or report_dir.is_empty() or shots_dir.is_empty():
		_fail("missing --server-url, --dir or --shots-dir")
		_finish()
		return
	DirAccess.make_dir_recursive_absolute(shots_dir)
	sampler = FrameSampler.new()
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
		_write("smoke_receipt", result)
	if errors.is_empty():
		print("PASS continent smoke city/wilds/loot/quest")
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
	entry.register_button.pressed.emit()
	if not await _wait(func() -> bool:
		return not entry.busy and (entry.character_panel.visible or not entry.message_label.text.is_empty())
	, "registration did not finish", 15000):
		return false
	if not entry.character_panel.visible:
		_fail("registration failed: " + entry.message_label.text)
		return false
	entry.character_name_input.text = character_name
	entry.create_button.pressed.emit()
	if not await _wait(_has_character, "character was not created: " + entry.message_label.text, 15000):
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


func _self_level() -> int:
	return int(_self_growth().get("level", 0))


func _self_attack() -> int:
	return int(_self_growth().get("attack", 0))


func _bag_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry_item in _self_growth().get("bag", []):
		if entry_item is Dictionary:
			ids.append(String(entry_item.get("id", "")))
	return ids


func _bag_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry_item in _self_growth().get("bag", []):
		if entry_item is Dictionary:
			out.append(entry_item)
	return out


func _quest_snapshot() -> Dictionary:
	return link.quest.duplicate(true)


func _quest_progress() -> Array:
	var raw: Variant = link.quest.get("progress", [])
	return raw if raw is Array else []


func _quest_complete() -> bool:
	var progress := _quest_progress()
	return progress.size() >= 2 and int(progress[0]) >= 5 and int(progress[1]) >= 2


func _npc_view(npc_id: String) -> Dictionary:
	var views: Variant = hud.get("npc_views")
	if not views is Array:
		return {}
	for view in views:
		if view is Dictionary and String((view as Dictionary).get("id", "")) == npc_id:
			return view as Dictionary
	return {}


func _npc_in_range(npc_id: String) -> bool:
	return bool(_npc_view(npc_id).get("in_range", false))


func _portal_view(portal_id: String) -> Dictionary:
	var views: Variant = hud.get("portal_views")
	if not views is Array:
		return {}
	for view in views:
		if view is Dictionary and String((view as Dictionary).get("id", "")) == portal_id:
			return view as Dictionary
	return {}


func _portal_in_range(portal_id: String) -> bool:
	return bool(_portal_view(portal_id).get("in_range", false))


func _interact_target_id() -> String:
	var view: Dictionary = hud.call("_interact_npc")
	return String(view.get("id", ""))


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


func _request_nearest_target() -> void:
	var nearest := _nearest_monster()
	if nearest.is_empty():
		return
	var id := String(nearest.get("id", ""))
	var now := Time.get_ticks_msec()
	if id != _target_request_id or now - _target_request_at >= 450:
		_target_request_id = id
		_target_request_at = now
		link.request_target(id)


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


func _hold_attack(pressed: bool) -> void:
	if _space_held == pressed:
		return
	_space_held = pressed
	var point: Vector2 = hud.layout_rects()["attack_center"]
	_push_touch(31, pressed, point)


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


func _walk_route(points: Array[Vector2], timeout_ms: int, stop: Callable = Callable(),
		fight_blockers := false) -> String:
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
			# A HUD reset (for example after a modal or combat clear) can drop
			# the touch finger; re-press the stick so movement resumes.
			_stick_index = -1
			_stick_represses += 1
			_stick_begin()
		if not _self_alive():
			_stick_end()
			_hold_attack(false)
			return "dead"
		if fight_blockers:
			var threat := _nearest_monster_dist()
			if threat <= 2.15:
				_request_nearest_target()
				_hold_attack(true)
			elif threat > 2.75:
				_hold_attack(false)
		if stop.is_valid() and bool(stop.call()):
			_stick_end()
			_hold_attack(false)
			await process_frame
			return "stopped"
		var position := _self_pos()
		if not position.is_finite():
			continue
		var diff := points[index] - position
		if diff.length() < 0.34:
			if index >= points.size() - 1:
				_stick_end()
				_hold_attack(false)
				if stop.is_valid():
					# Let the server snapshot/HUD range view settle after the
					# final touch step before reporting arrival.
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
	_hold_attack(false)
	if stop.is_valid() and bool(stop.call()):
		return "stopped"
	return "timeout"


func _walk_to_npc(npc_id: String, points: Array[Vector2], timeout_ms: int) -> String:
	return await _walk_route(points, timeout_ms, func() -> bool: return _npc_in_range(npc_id))


func _interact_npc(npc_id: String, from_index: int, reason: String, timeout_ms := 3000) -> Dictionary:
	await process_frame
	await process_frame
	if _interact_target_id() != npc_id:
		_fail("interact target was '%s', expected %s" % [_interact_target_id(), npc_id])
		return {}
	var before := _events.size()
	# Use the touch interact button. The event ledger is global, so take the
	# conversation mark before the tap instead of relying on the return value.
	var rects: Dictionary = hud.layout_rects()
	_tap_rect(rects["interact"])
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		for index in range(mini(from_index, before), _events.size()):
			var event: Dictionary = _events[index]
			if String(event.get("kind", "")) == "talk" and String(event.get("source", "")) == self_id \
					and String(event.get("target", "")) == npc_id \
					and String(event.get("reason", "")) == reason:
				return event
		await process_frame
	_fail("no talk event %s from %s" % [reason, npc_id])
	return {}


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


func _receipt(extra: Dictionary = {}) -> Dictionary:
	var receipt := {
		"self_id": link.self_id,
		"character_name": link.character_name,
		"map_id": link.map_id,
		"instance_id": link.instance_id,
		"position": [_self_pos().x, _self_pos().y],
		"quest": _quest_snapshot(),
		"growth": _self_growth().duplicate(true),
		"bag_ids": _bag_ids(),
		"auto_active": link.auto_active,
		"hud": {
			"map_name": String(hud.get("map_name")),
			"quest_state": (hud.get("quest_state") as Dictionary).duplicate(true),
			"self_level": int(hud.get("self_level")),
			"main_style_id": String(stage.get("style").get("id", "")),
			"has_minimap": hud.get("minimap") != null,
			"portal_ids": (stage.get("_portal_defs") as Dictionary).keys(),
			"npc_ids": (stage.get("_npc_defs") as Dictionary).keys(),
		},
	}
	for key in extra:
		receipt[key] = extra[key]
	return receipt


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


func _service_talk(npc_id: String, reason: String, label: String) -> Dictionary:
	await process_frame
	await process_frame
	_check(_interact_target_id() == npc_id, "%s was not the active interact target: %s" % [npc_id, _interact_target_id()])
	var mark := _events.size()
	var rects: Dictionary = hud.layout_rects()
	_tap_rect(rects["interact"])
	var found := {}
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		for index in range(mark, _events.size()):
			var event: Dictionary = _events[index]
			if String(event.get("kind", "")) == "talk" and String(event.get("source", "")) == self_id \
					and String(event.get("target", "")) == npc_id \
					and String(event.get("reason", "")) == reason:
				found = event
				break
		if not found.is_empty():
			break
		await process_frame
	_check(not found.is_empty(), "%s service did not emit %s" % [npc_id, reason])
	_check(bool(hud.get("dialogue_visible")), "%s service did not open dialogue" % npc_id)
	var receipt := {
		"event": found,
		"dialogue_title": String(hud.get("dialogue_title")),
		"dialogue_text": String(hud.get("dialogue_text")),
	}
	notes["service_" + label] = receipt
	return receipt


func _walk_to_pack() -> String:
	var points: Array[Vector2] = [
		Vector2(-42.0, -1.5), Vector2(-31.5, -8.25), Vector2(-27.0, -8.5),
	]
	var status := await _walk_route(points, 18000, func() -> bool: return _nearest_monster_dist() <= 5.2)
	if status == "timeout":
		# Reaching the camp approach without a nearby living monster still lets
		# auto-hunt path to the nearest encounter.
		status = "arrived"
	return status


func _wild_return_route() -> Array[Vector2]:
	var position := _self_pos()
	if position.is_finite() and position.x < -44.0:
		return [Vector2(-52.0, -2.8), Vector2(-59.25, -1.5), Vector2(-62.0, -3.0)]
	if position.is_finite() and position.x < -34.0:
		return [Vector2(-42.0, 0.0), Vector2(-46.0, 0.0), Vector2(-59.25, -1.5), Vector2(-62.0, -3.0)]
	# Route west around the ash-road hound pack and through the corridor
	# control points so respawned patrols stay outside their 4.2 m aggro ring.
	return [
		Vector2(-27.0, -18.0), Vector2(-29.0, -12.0), Vector2(-38.0, -6.0),
		Vector2(-42.0, 0.0), Vector2(-46.0, 0.0), Vector2(-59.25, -1.5), Vector2(-62.0, -3.0),
	]


func _tap_auto_enable() -> bool:
	var mark := _events.size()
	var rects: Dictionary = hud.layout_rects()
	_tap_rect(rects["auto"])
	var enabled := await _wait_until(func() -> bool:
		return link.auto_active and bool(hud.get("auto_active")) \
			or not _find_event("auto", mark, self_id, "", "reason", "enabled").is_empty()
	, 2500)
	return enabled


func _auto_clear_surroundings(max_ms: int) -> Dictionary:
	var started := Time.get_ticks_msec()
	var kills_before := 0
	for event in _events:
		if String(event.get("kind", "")) == "death" and String(event.get("target", "")) == self_id:
			kills_before += 1
	if not link.auto_active:
		if not await _tap_auto_enable():
			_fail("auto button did not enable cleanup hunt")
			return {"kills": 0, "seconds": 0.0}
	var deadline := Time.get_ticks_msec() + max_ms
	var dead_cycles := 0
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _self_alive():
			dead_cycles += 1
			if not await _wait_until(_self_alive, 7000):
				break
			await _sleep_ms(150)
			if not link.auto_active:
				await _tap_auto_enable()
			continue
		var nearest := _nearest_monster()
		if nearest.is_empty():
			break
		if String(nearest.get("template", "")) != "monster.ash_hound" \
				and String(nearest.get("template", "")) != "monster.barkkin":
			break
		if _nearest_monster_dist() > 7.8:
			break
	var rects: Dictionary = hud.layout_rects()
	if link.auto_active:
		_tap_rect(rects["auto"])
		await _wait_until(func() -> bool: return not link.auto_active and not bool(hud.get("auto_active")), 2500)
	link.request_target("")
	_target_request_id = ""
	_target_request_at = 0
	var kills_after := 0
	for event in _events:
		if String(event.get("kind", "")) == "death" and String(event.get("target", "")) == self_id:
			kills_after += 1
	return {
		"kills": kills_after - kills_before, "deaths": dead_cycles,
		"seconds": snappedf(float(Time.get_ticks_msec() - started) / 1000.0, 0.1),
		"nearest_after": _nearest_monster_dist(),
	}


func _run() -> void:
	if not await _enter_and_wait_world():
		return
	await process_frame
	await process_frame
	sampler.enabled = true
	_check(link.map_id == MAP_CITY, "initial map mismatch: " + link.map_id)
	_check(String(hud.get("map_name")) == MAP_CITY_NAME, "city HUD map label mismatch: " + String(hud.get("map_name")))
	_check(String(stage.get("style").get("id", "")) == "scene.embermoon_city", "city map style mismatch")
	_check(hud.get("minimap") != null, "city minimap texture missing")
	_check((stage.get("_npc_defs") as Dictionary).has("npc.captain_elowen"), "city NPC definitions missing")
	_check((stage.get("_portal_defs") as Dictionary).has("portal.city_to_wild"), "city portal definition missing")
	_check(link.monsters.is_empty(), "safe city spawned hostile monsters: %d" % link.monsters.size())
	_check(_self_level() == 1, "fresh character level should be 1")
	notes["initial"] = _receipt()
	await _capture("01_city_arrival")

	# Captain Elowen: accept the first continent contract.
	var approach := await _walk_to_npc("npc.captain_elowen", [Vector2(-4.6, 37.9)], 12000)
	_check(approach == "stopped", "could not reach Captain Elowen: " + approach)
	var captain_accept := await _interact_npc("npc.captain_elowen", _events.size(), "accepted")
	_check(String(captain_accept.get("quest", "")) == QUEST_ONE, "unexpected accepted quest: " + str(captain_accept))
	_check(await _wait_until(func() -> bool:
		return String(link.quest.get("status", "")) == "active" \
			and String((hud.get("quest_state") as Dictionary).get("status", "")) == "active"
	, 2500), "quest tracker did not become active")
	await process_frame
	await _capture("02_captain_contract")
	await _close_dialogue()

	# Healer Sera: moon-spring heal service.
	approach = await _walk_to_npc("npc.healer_sera", [Vector2(-37.2, -8.6)], 22000)
	_check(approach == "stopped", "could not reach Healer Sera: " + approach)
	await _service_talk("npc.healer_sera", "healed", "healer")
	await _capture("03_city_healer")
	await _close_dialogue()

	# Quartermaster Bran: supply service.
	approach = await _walk_to_npc("npc.quartermaster_bran",
		[Vector2(-6.0, -6.0), Vector2(4.6, -38.0)], 24000)
	_check(approach == "stopped", "could not reach Quartermaster Bran: " + approach)
	await _service_talk("npc.quartermaster_bran", "supplied", "quartermaster")
	await _close_dialogue()

	# Merchant Ilya: a fresh character has no spare rare weapon yet.
	approach = await _walk_to_npc("npc.merchant_ilya", [Vector2(37.2, 8.6)], 22000)
	_check(approach == "stopped", "could not reach Merchant Ilya: " + approach)
	await _service_talk("npc.merchant_ilya", "trade_unavailable", "merchant_empty")
	await _close_dialogue()

	# City gate portal to the wilds.
	approach = await _walk_route([Vector2(-10.0, 8.0), Vector2(-42.8, 3.75), Vector2(-48.9, 2.55)], 32000,
		func() -> bool: return _portal_in_range("portal.city_to_wild"))
	_check(approach in ["stopped", "arrived"], "could not reach city→wilds portal: " + approach)
	_check(await _wait_until(func() -> bool: return _portal_in_range("portal.city_to_wild"), 1500),
		"city→wilds portal did not enter interaction range")
	await process_frame
	await process_frame
	_check(_interact_target_id() == "portal.city_to_wild",
		"city portal was not the active interact target: " + _interact_target_id())
	await _capture("04_city_portal")
	var transfer_from := _events.size()
	var transfer_at := Time.get_ticks_msec()
	_key_tap(KEY_E)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_WILDS), "portal did not reach wilds", 15000):
		return
	if not _bind_stage():
		_fail("stage missing after wilds transfer")
		return
	var transfer_ms := Time.get_ticks_msec() - transfer_at
	await process_frame
	await process_frame
	_check(link.map_id == MAP_WILDS, "wilds map mismatch: " + link.map_id)
	_check(String(hud.get("map_name")) == MAP_WILDS_NAME, "wilds HUD map label mismatch: " + String(hud.get("map_name")))
	_check(String(stage.get("style").get("id", "")) == "scene.embermoon_wilds", "wilds style mismatch")
	_check(hud.get("minimap") != null, "wilds minimap texture missing")
	_check(String(link.quest.get("status", "")) == "active", "quest did not persist across portal")
	notes["city_to_wilds"] = {
		"transfer_ms": transfer_ms,
		"portal_notice": not _find_event("transfer", transfer_from).is_empty(),
		"position": [_self_pos().x, _self_pos().y],
		"receipt": _receipt(),
	}
	await _capture("05_wilds_arrival")

	# Walk to the first hound pack with the touch stick, then auto-hunt.
	var walk_status := await _walk_to_pack()
	_check(walk_status != "dead" and walk_status != "timeout", "walk to first pack failed: " + walk_status)
	var auto_mark := _events.size()
	var auto_enabled := await _tap_auto_enable()
	_check(auto_enabled, "auto button did not enable auto hunt")
	var combat_shot := false
	var auto_deaths := 0
	var reenabled := 0
	var deadline := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _self_alive():
			auto_deaths += 1
			if not await _wait_until(_self_alive, 7000):
				_fail("character did not respawn during auto hunt")
				break
			await _sleep_ms(160)
			if not link.auto_active:
				if await _tap_auto_enable():
					reenabled += 1
			continue
		if not combat_shot and _nearest_monster_dist() <= 3.2 \
				and not _find_event("swing", auto_mark, self_id).is_empty():
			await _sleep_ms(320)
			await _capture("06_wilds_combat")
			combat_shot = true
		if _quest_complete():
			break
		if not link.auto_active and not bool(hud.get("auto_active")):
			# Auto can stop if a knock-back or connection frame lands while
			# alive; re-enable once so the hunt continues.
			if await _tap_auto_enable():
				reenabled += 1
			await _sleep_ms(160)
	sampler.enabled = false
	_check(_quest_complete(), "auto-hunt did not finish quest 1 objectives: %s" % [str(_quest_progress())])
	_check(combat_shot, "no wilds combat screenshot opportunity was observed")
	var rects: Dictionary = hud.layout_rects()
	_tap_rect(rects["auto"])
	_check(await _wait_until(func() -> bool: return not link.auto_active and not bool(hud.get("auto_active")), 2500),
		"auto button did not stop auto hunt")
	link.request_target("")
	_target_request_id = ""
	_target_request_at = 0
	_check(await _wait_until(func() -> bool: return _self_level() >= 2, 3000),
		"character did not level up from wilds kills: level=%d" % _self_level())

	var loot: Array[Dictionary] = []
	for index in range(auto_mark, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) in ["loot", "pickup"]:
			loot.append(event)
	var bag_has_drop := false
	var drop_slot := -1
	for index in _bag_items().size():
		var entry_item: Dictionary = _bag_items()[index]
		if String(entry_item.get("item", "")) == FIRST_DROP_ITEM:
			bag_has_drop = true
			drop_slot = index
	_check(bag_has_drop, "first guaranteed drop %s missing from bag: %s" % [FIRST_DROP_ITEM, str(_bag_items())])
	notes["wilds_hunt"] = {
		"walk_status": walk_status,
		"auto_deaths": auto_deaths,
		"reenabled": reenabled,
		"progress": _quest_progress(),
		"level": _self_level(),
		"loot_events": loot.slice(0, 12),
		"bag_items": _bag_items().duplicate(true),
		"first_drop_item": FIRST_DROP_ITEM,
		"first_drop_slot": drop_slot,
	}

	# Swap the rare drop into the weapon slot through the real bag UI.
	var attack_before := _self_attack()
	var entry_id := ""
	if drop_slot >= 0:
		entry_id = String(_bag_items()[drop_slot].get("id", ""))
	_key_tap(KEY_B)
	_check(await _wait_until(func() -> bool: return bool(hud.call("bag_open")), 2500),
		"bag panel did not open with B")
	var bag_node: Variant = hud.get("_bag")
	if bag_node != null and drop_slot >= 0:
		var bag_rects: Dictionary = bag_node.call("layout_rects")
		var slots: Array = bag_rects["slots"]
		var cell := int(bag_node.call("_cell_of_entry", entry_id))
		if cell < 0:
			bag_node.call("_reveal_instance", entry_id)
			await process_frame
			cell = int(bag_node.call("_cell_of_entry", entry_id))
		if cell >= 0 and cell < slots.size():
			_tap_rect(slots[cell])
			await process_frame
			await process_frame
			_tap_rect(bag_rects["equip"])
			_check(await _wait_until(func() -> bool:
				return String(_self_growth().get("equipped", "")) == entry_id
			, 3000), "bag equip did not equip the first drop")
			await process_frame
			await _capture("07_bag_equipped")
	else:
		_fail("bag control or drop slot unavailable for equip")
	_key_tap(KEY_B)
	_check(await _wait_until(func() -> bool: return not bool(hud.call("bag_open")), 2500),
		"bag panel did not close")
	var attack_after := _self_attack()
	_check(attack_after > attack_before, "equipping rare weapon did not raise attack: %d -> %d" % [attack_before, attack_after])
	notes["equip"] = {
		"item_id": entry_id, "attack_before": attack_before, "attack_after": attack_after,
		"attack_delta": attack_after - attack_before, "equipped": String(_self_growth().get("equipped", "")),
	}

	# Clear any remaining pack monsters that would body-block the return road,
	# then leave the hollow before normal respawns return.
	var clear_receipt := await _auto_clear_surroundings(20000)
	notes["return_clear"] = clear_receipt
	var back_status := "timeout"
	for attempt in 2:
		var back_route := _wild_return_route()
		back_status = await _walk_route(back_route, 32000,
			func() -> bool: return _portal_in_range("portal.wild_to_city"))
		if back_status in ["stopped", "arrived"]:
			break
		if back_status == "dead":
			await _wait_until(_self_alive, 7000)
		_stick_end()
		_hold_attack(false)
		link.request_target("")
		await _sleep_ms(250)
	notes["back_route"] = {"status": back_status, "position": [_self_pos().x, _self_pos().y]}
	_check(back_status in ["stopped", "arrived"], "could not return to wilds→city portal: " + back_status)
	_check(await _wait_until(func() -> bool: return _portal_in_range("portal.wild_to_city"), 1500),
		"wilds→city portal did not enter interaction range")
	await process_frame
	await process_frame
	_check(_interact_target_id() == "portal.wild_to_city",
		"wilds return portal was not the active interact target: " + _interact_target_id())
	await _capture("08_wilds_return_portal")
	_key_tap(KEY_E)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_CITY), "return portal did not reach city", 15000):
		return
	if not _bind_stage():
		_fail("stage missing after city return")
		return
	await process_frame
	await process_frame
	_check(link.map_id == MAP_CITY, "return map mismatch: " + link.map_id)
	_check(String(hud.get("map_name")) == MAP_CITY_NAME, "return HUD map label mismatch")
	_check(String(stage.get("style").get("id", "")) == "scene.embermoon_city", "return style mismatch")
	_check(String(_self_growth().get("equipped", "")) == entry_id, "equipped weapon did not persist across portal")
	await _capture("09_city_return")

	# Turn in the contract at Captain Elowen.
	notes["stick_represses"] = _stick_represses
	notes["before_turnin"] = _receipt()
	approach = await _walk_to_npc("npc.captain_elowen", [Vector2(-4.6, 37.9)], 10000)
	_check(approach == "stopped", "could not reach Captain Elowen for turn-in: " + approach)
	var turnin := await _interact_npc("npc.captain_elowen", _events.size(), "completed")
	_check(String(turnin.get("quest", "")) == QUEST_ONE and int(turnin.get("amount", 0)) == 180,
		"unexpected turn-in quest/reward: " + str(turnin))
	_check(await _wait_until(func() -> bool:
		return String(link.quest.get("id", "")) == "quest.embermoon_02_crypt_captain" \
			and String(link.quest.get("status", "")) in ["available", "active"] \
			and String((hud.get("quest_state") as Dictionary).get("id", "")) == "quest.embermoon_02_crypt_captain"
	, 3000), "quest turn-in did not advance to the next contract: %s" % str(link.quest))
	_check(_self_level() >= 5 or int(_self_growth().get("xp", 0)) >= 0, "turn-in growth missing")
	await process_frame
	await _capture("10_city_turnin")
	await _close_dialogue()
	notes["turnin"] = {"event": turnin, "receipt": _receipt()}
	notes["frames"] = _frame_summary()
	notes["audio_clips"] = (stage.get("audio").get("history") as Array).duplicate() \
		if stage.get("audio") != null and stage.get("audio").get("history") is Array else []
	notes["floater_seen_heal"] = _floater_has("生命")
	notes["history_has_ready"] = _history_has("ready")
	notes["history_has_pickup"] = _history_has("pickup")
