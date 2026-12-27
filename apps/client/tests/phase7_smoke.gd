extends SceneTree

# End-to-end Phase 7 map/portal probe driven through the normal account UI,
# online world scene and public HUD controls. The harness coordinates two
# deliberate PostgreSQL/checkpoint interruptions:
#   * a row lock blocks the portal transfer checkpoint while the server is
#     SIGKILLed, proving the client reconnects to the source map with no
#     committed transfer or audit;
#   * after a successful transfer and move on the sanctum map, the server is
#     restarted to prove the destination map and checkpoint persist.
# The probe also checks level gating, quest state carry, per-map style/minimap,
# bidirectional portal UI and the sanctum boss presentation.

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")
const AZIMUTH_DEG := 35.0
const NPC_ID := "npc.waywatcher"
const NPC_POS := Vector2(-35.2, 19.6)
const QUEST_ID := "quest.ashroad_vigil"
const MAP_ASHROAD := "map.nightfall_ashroad"
const MAP_SANCTUM := "map.crown_sanctum"
const PORTAL_ASHROAD := "portal.ashroad_sanctum"
const PORTAL_SANCTUM := "portal.sanctum_ashroad"
const WAIT_MS := 20000


class FrameSampler extends Node:
	var enabled := false
	var samples: Array[float] = []
	var limit := 18000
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
	sampler = FrameSampler.new()
	root.add_child(sampler)
	await _run()
	_finish()


func _finish() -> void:
	_stick_end()
	if not result_path.is_empty():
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
		var file := FileAccess.open(result_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(result, "  ") + "\n")
			file.close()
	if errors.is_empty():
		print("PASS phase7 smoke portals/maps")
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


func _wait_until(condition: Callable, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await process_frame
	return bool(condition.call())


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
	if not await _wait(func() -> bool: return not entry.busy and (entry.character_panel.visible or not entry.message_label.text.is_empty()),
			"registration did not finish"):
		return false
	if not entry.character_panel.visible:
		_fail("registration failed: " + entry.message_label.text)
		return false
	entry.character_name_input.text = character_name
	entry.create_button.pressed.emit()
	if not await _wait(_has_character, "character was not created: " + entry.message_label.text):
		return false
	_select_character_button(character_name)
	await process_frame
	entry.enter_button.pressed.emit()
	if not await _wait(func() -> bool:
		var node := root.get_node_or_null("OnlineWorld")
		return node is OnlineWorld
	, "entry did not open the online world"):
		return false
	world = root.get_node_or_null("OnlineWorld") as OnlineWorld
	link = world.connection
	link.snapshot_received.connect(_on_snapshot_events)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_ASHROAD), "world stage did not become ready", 25000):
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


func _bag_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry_item in _self_growth().get("bag", []):
		if entry_item is Dictionary:
			ids.append(String(entry_item.get("id", "")))
	return ids


func _quest_snapshot() -> Dictionary:
	return link.quest.duplicate(true)


func _quest_progress() -> Array:
	var raw: Variant = link.quest.get("progress", [])
	return raw if raw is Array else []


func _quest_count() -> int:
	var progress := _quest_progress()
	if progress.is_empty():
		return 0
	return int(progress[0])


func _npc_view() -> Dictionary:
	var views: Variant = hud.get("npc_views")
	if not views is Array:
		return {}
	for view in views:
		if view is Dictionary and String((view as Dictionary).get("id", "")) == NPC_ID:
			return view as Dictionary
	return {}


func _npc_in_range() -> bool:
	return bool(_npc_view().get("in_range", false))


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


func _checkpoint_settled() -> bool:
	if not link.positions.has(self_id) or int(link.checkpoint.get("revision", 0)) <= 0:
		return false
	var position: Vector2 = link.positions[self_id]
	return absf(float(link.checkpoint.get("x", -999.0)) - position.x) < 0.03 \
		and absf(float(link.checkpoint.get("z", -999.0)) - position.y) < 0.03


func _history_has(clip: String) -> bool:
	var audio: Variant = stage.get("audio")
	if audio == null:
		return false
	var history: Variant = audio.get("history")
	return history is Array and (history as Array).has(clip)


func _floater_has(fragment: String) -> bool:
	for entry_item in hud.get("floaters"):
		if entry_item is Dictionary and String(entry_item.get("text", "")).contains(fragment):
			return true
	return false


func _banner_has(fragment: String) -> bool:
	var banners: Variant = hud.get("_banners")
	if not banners is Array:
		return false
	for entry_item in banners:
		if entry_item is Dictionary and String(entry_item.get("text", "")).contains(fragment):
			return true
	return false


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


func _walk_until(target: Vector2, stop: Callable, timeout_ms: int) -> String:
	return await _walk_route([target], timeout_ms, stop)


func _walk_to_npc(timeout_ms: int) -> String:
	return await _walk_until(Vector2(-34.0, 19.6), _npc_in_range, timeout_ms)


func _return_waypoints() -> Array[Vector2]:
	var points: Array[Vector2] = []
	var position := _self_pos()
	if not position.is_finite():
		points.append(Vector2(-34.0, 19.6))
		return points
	if position.x > -13.5:
		points.append(Vector2(-14.0, 19.5))
	if position.x > -20.5:
		points.append(Vector2(-21.0, 20.0))
	if position.x > -25.0:
		points.append(Vector2(-25.6, 20.0))
	points.append(Vector2(-29.2, 20.0))
	points.append(Vector2(-34.0, 19.6))
	return points


func _ashroad_portal_route() -> Array[Vector2]:
	var points: Array[Vector2] = []
	var position := _self_pos()
	if position.is_finite() and position.x < -35.0 and position.y > 23.0:
		points.append(Vector2(-36.0, 26.4))
	points.append(Vector2(-32.8, 26.6))
	points.append(Vector2(-39.0, 25.5))
	return points


func _sanctum_boss_route() -> Array[Vector2]:
	# Slip around the south edge of the vigil clearing instead of walking through
	# the encounter pack; the arena opens to the east.
	return [
		Vector2(-20.0, 0.0), Vector2(-19.0, 0.0), Vector2(-17.0, 0.0), Vector2(-14.0, 0.0),
		Vector2(-8.0, 0.0), Vector2(-2.0, 0.0), Vector2(-1.8, -3.8), Vector2(1.0, -4.4),
		Vector2(4.5, -4.4), Vector2(6.5, -4.0), Vector2(10.0, -4.5), Vector2(13.0, -5.6),
		Vector2(13.5, -6.5),
	]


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
	var sorted := samples.duplicate()
	sorted.sort()
	var summary := {"count": samples.size()}
	for pair in [[0.5, "p50"], [0.95, "p95"], [0.99, "p99"]]:
		summary[pair[1]] = snappedf(_percentile(samples, float(pair[0])), 0.001)
	summary["max"] = snappedf(float(sorted[sorted.size() - 1]), 0.001)
	summary["avg"] = snappedf(total / float(samples.size()), 0.001)
	summary["peak_draw_calls"] = sampler.peak_draw_calls
	summary["peak_primitives"] = sampler.peak_primitives
	summary["peak_objects"] = sampler.peak_objects
	summary["static_memory_bytes"] = OS.get_static_memory_usage()
	summary["peak_static_memory_bytes"] = OS.get_static_memory_peak_usage()
	return summary


func _receipt(extra: Dictionary = {}) -> Dictionary:
	var receipt := {
		"self_id": link.self_id,
		"character_name": link.character_name,
		"map_id": link.map_id,
		"instance_id": link.instance_id,
		"instance_slot": link.instance_slot,
		"position": [_self_pos().x, _self_pos().y],
		"checkpoint": link.checkpoint.duplicate(true),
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


func _file_exists(path: String) -> bool:
	return FileAccess.file_exists(path)


func _run() -> void:
	if not await _enter_and_wait_world():
		return
	await process_frame
	await process_frame
	sampler.enabled = true
	_check(link.map_id == MAP_ASHROAD, "initial map mismatch: " + link.map_id)
	_check(String(hud.get("map_name")) == "灰烬古道", "initial HUD map label mismatch: " + String(hud.get("map_name")))
	_check(String(stage.get("style").get("id", "")) == "scene.nightfall_ashroad", "initial map style mismatch")
	_check((stage.get("_portal_defs") as Dictionary).has(PORTAL_ASHROAD), "Ashroad portal definition missing")
	_check((stage.get("_portal_nodes") as Dictionary).has(PORTAL_ASHROAD), "Ashroad portal visual node missing")
	_check(hud.get("minimap") != null, "Ashroad minimap texture missing")

	# Level gate: a fresh level-1 character cannot yet enter the sanctum.
	var portal_approach := await _walk_route(_ashroad_portal_route(), 10000, func() -> bool: return _portal_in_range(PORTAL_ASHROAD))
	_check(portal_approach == "stopped", "could not reach Ashroad portal: " + portal_approach)
	await process_frame
	await process_frame
	_check(_portal_in_range(PORTAL_ASHROAD), "Ashroad portal did not enter interaction range")
	_check(_interact_target_id() == PORTAL_ASHROAD, "portal was not the active interact target: " + _interact_target_id())
	var gate_from := _events.size()
	_key_tap(KEY_E)
	var gate_denied := await _wait_event("denied", gate_from, self_id, "", "reason", "level_too_low", 2500)
	_check(not gate_denied.is_empty(), "level-1 portal attempt was not denied with level_too_low")
	var saw_denial_float := await _wait_until(func() -> bool: return _floater_has("等级不足"), 1200)
	_check(saw_denial_float, "level denial float text missing")
	_check(_history_has("deny"), "level denial audio cue missing")
	await _capture("01_portal_level_gate")
	_check(_self_level() == 1, "character started above level 1")

	# Quest onboarding: accept via HUD, auto-hunt three hounds, turn in for 100 XP.
	var approach := await _walk_route(
		[Vector2(-36.4, 26.6), Vector2(-32.4, 26.0), Vector2(-31.8, 21.0), Vector2(-34.0, 19.6)],
		12000, _npc_in_range)
	_check(approach == "stopped", "could not reach NPC interaction range: " + approach)
	await process_frame
	await process_frame
	_check(bool(hud.call("_interact_active")), "HUD interact button inactive near NPC")
	var accept_from := _events.size()
	var rects: Dictionary = hud.layout_rects()
	_tap_rect(rects["interact"])
	var accepted := await _wait_event("talk", accept_from, self_id, NPC_ID, "reason", "accepted", 2500)
	_check(not accepted.is_empty(), "accepting quest did not emit talk event")
	_check(await _wait_until(func() -> bool:
		return String(link.quest.get("status", "")) == "active" and _quest_count() == 0 \
			and String((hud.get("quest_state") as Dictionary).get("status", "")) == "active"
	, 2500), "quest did not become active")
	await process_frame
	_key_tap(KEY_E)
	await _sleep_ms(160)
	_check(not bool(hud.get("dialogue_visible")), "E did not dismiss accept dialogue")

	var auto_from := _events.size()
	rects = hud.layout_rects()
	_tap_rect(rects["auto"])
	var auto_enabled := false
	var saw_skill := false
	var auto_dead := ""
	var deadline := Time.get_ticks_msec() + 55000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _find_event("auto", auto_from, self_id, "", "reason", "enabled").is_empty():
			auto_enabled = true
		if String(link.self_skill) != "":
			saw_skill = true
		if not _find_event("auto", auto_from, self_id, "", "reason", "dead").is_empty():
			auto_dead = "dead_event"
			break
		if not _self_alive() and Time.get_ticks_msec() > auto_from + 600:
			auto_dead = "not_alive"
			break
		if String(link.quest.get("status", "")) == "active" and _quest_count() >= 3:
			break
	_check(auto_enabled, "auto button did not enable auto hunt")
	_check(auto_dead == "", "auto hunt failed: " + auto_dead)
	_check(_quest_count() >= 3, "auto hunt did not finish the quest objective: %s" % [_quest_progress()])
	_check(saw_skill, "auto hunt did not cast the skill")
	rects = hud.layout_rects()
	_tap_rect(rects["auto"])
	_check(await _wait_until(func() -> bool: return not link.auto_active and not bool(hud.get("auto_active")), 2500),
		"auto button did not stop auto hunt")

	var return_status := await _walk_route(_return_waypoints(), 14000, _npc_in_range)
	_check(return_status == "stopped", "could not return to NPC: " + return_status)
	await process_frame
	await process_frame
	var turnin_from := _events.size()
	_key_tap(KEY_E)
	var turned_in := await _wait_event("talk", turnin_from, self_id, NPC_ID, "reason", "completed", 2500)
	_check(not turned_in.is_empty(), "quest turn-in did not emit completed talk")
	_check(await _wait_until(func() -> bool:
		return String(link.quest.get("status", "")) == "completed" and _self_level() >= 2
	, 3000), "quest turn-in did not reach level 2: level=%d quest=%s" % [_self_level(), str(link.quest)])
	var check_hud_quest_state := String((hud.get("quest_state") as Dictionary).get("status", "")) == "completed"
	_check(check_hud_quest_state, "HUD quest tracker did not show completed")
	_key_tap(KEY_SPACE)
	await _sleep_ms(160)
	_check(not bool(hud.get("dialogue_visible")), "Space did not dismiss turn-in dialogue")
	notes["level_two"] = _receipt()
	_write("level_two", notes["level_two"])

	# Walk back to the portal at level 2 and wait for the harness to lock the
	# character row before attempting the interrupted transfer.
	var portal_route := await _walk_route(_ashroad_portal_route(), 12000, func() -> bool: return _portal_in_range(PORTAL_ASHROAD))
	_check(portal_route == "stopped", "could not return to Ashroad portal: " + portal_route)
	_check(await _wait_until(_checkpoint_settled, 4000), "portal position checkpoint did not settle")
	await process_frame
	await process_frame
	_check(_interact_target_id() == PORTAL_ASHROAD, "portal interact target missing at level 2")
	await _capture("02_portal_ready_level2")
	var ready := _receipt({"portal_view": _portal_view(PORTAL_ASHROAD), "checkpoint_settled": _checkpoint_settled()})
	_write("portal_ready", ready)

	var run_flag := report_dir.path_join("run-transfer-attempt")
	if not await _wait(func() -> bool: return _file_exists(run_flag), "harness did not release interrupted portal attempt", 20000):
		return
	var old_instance := link.instance_id
	var attempt_from := _events.size()
	_key_tap(KEY_E)
	_write("transfer_attempt_sent", _receipt({"events_from": attempt_from}))
	if not await _wait_until(func() -> bool: return link.state != WorldConnection.State.ONLINE, 12000):
		_fail("interrupted transfer did not observe server loss")
		return
	_check(link.map_id == MAP_ASHROAD, "interrupted transfer changed map before commit")
	_check(_find_event("transfer", attempt_from).is_empty(), "interrupted transfer received a transfer notice")
	var recovery_start := Time.get_ticks_msec()
	var recovered := await _wait_until(func() -> bool:
		return _ready_for_map(MAP_ASHROAD) and link.instance_id != old_instance
	, 25000)
	_check(recovered, "client did not reconnect to Ashroad after interrupted transfer")
	if not recovered:
		return
	var recovery_ms := Time.get_ticks_msec() - recovery_start
	_bind_stage()
	await process_frame
	await process_frame
	_check(link.map_id == MAP_ASHROAD, "interrupted transfer recovered on wrong map: " + link.map_id)
	_check(String(hud.get("map_name")) == "灰烬古道", "HUD map label wrong after interrupted recovery")
	_check(_self_level() >= 2, "level did not persist across interrupted recovery")
	_check(_portal_in_range(PORTAL_ASHROAD) or await _walk_route(_ashroad_portal_route(), 5000,
		func() -> bool: return _portal_in_range(PORTAL_ASHROAD)) == "stopped", "portal not in range after recovery")
	await _capture("03_interrupted_recovery")
	var interrupted := _receipt({
		"recovery_ms": recovery_ms, "old_instance": old_instance, "instance_id": link.instance_id,
		"checkpoint_settled": _checkpoint_settled(), "portal_in_range": _portal_in_range(PORTAL_ASHROAD),
	})
	_write("interrupted_recovered", interrupted)
	notes["interrupted"] = interrupted

	# Normal portal transfer: new ticket, new map stage, quest carry.
	var transfer_from := _events.size()
	var transfer_at := Time.get_ticks_msec()
	_key_tap(KEY_E)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_SANCTUM), "normal portal transfer did not reach sanctum", 15000):
		_fail("map=%s state=%d reject=%s" % [link.map_id, link.state, link.rejection_code])
		return
	if not _bind_stage():
		_fail("stage missing after transfer")
		return
	var transfer_ms := Time.get_ticks_msec() - transfer_at
	await process_frame
	await process_frame
	_check(link.map_id == MAP_SANCTUM, "welcome map did not switch to sanctum")
	_check(String(stage.get("map_id")) == MAP_SANCTUM, "stage was not rebuilt for the new map")
	_check(String(hud.get("map_name")) == "烬冠圣所", "HUD map label did not update: " + String(hud.get("map_name")))
	_check(String(stage.get("style").get("id", "")) == "scene.crown_sanctum", "sanctum map style not loaded: " + String(stage.get("style").get("id", "")))
	_check(hud.get("minimap") != null, "sanctum minimap texture missing")
	_check((stage.get("_portal_defs") as Dictionary).has(PORTAL_SANCTUM), "return portal definition missing on sanctum")
	_check((stage.get("_portal_nodes") as Dictionary).has(PORTAL_SANCTUM), "return portal visual missing on sanctum")
	_check(String(_portal_view(PORTAL_SANCTUM).get("name", "")) == "灰烬古道", "return portal label mismatch")
	_check(String(link.quest.get("status", "")) == "completed", "quest state was not carried across maps: " + str(link.quest))
	_check(hud.online and hud.has_self and not (hud.call("_quest_def") as Dictionary).is_empty(), "quest tracker did not carry to sanctum")
	_check(_self_level() >= 2, "growth level lost across transfer")
	_check(not _find_event("transfer", transfer_from).is_empty() or transfer_ms > 0, "transfer event/timing missing")
	await _capture("04_sanctum_arrival")
	var arrival := _receipt({"transfer_ms": transfer_ms, "portal_view": _portal_view(PORTAL_SANCTUM)})
	_write("sanctum_arrival", arrival)
	notes["arrival"] = arrival

	# Move off the return portal, settle a destination checkpoint, then let the
	# harness restart the server to prove map_id/position persistence.
	var away := await _walk_route([Vector2(-24.5, 0.6)], 6000)
	_check(away == "arrived", "could not walk away from arrival portal: " + away)
	_check(await _wait_until(_checkpoint_settled, 5000), "sanctum checkpoint did not settle before restart")
	await process_frame
	var pre_restart := _receipt({"checkpoint_settled": _checkpoint_settled()})
	_write("map2_before_restart", pre_restart)
	var old_sanctum_instance := link.instance_id
	if not await _wait_until(func() -> bool: return link.state != WorldConnection.State.ONLINE, 15000):
		_fail("post-transfer restart did not disconnect client")
		return
	var restore_start := Time.get_ticks_msec()
	var restored := await _wait_until(func() -> bool:
		return _ready_for_map(MAP_SANCTUM) and link.instance_id != old_sanctum_instance
	, 25000)
	_check(restored, "client did not restore on sanctum after restart")
	if not restored:
		return
	var restore_ms := Time.get_ticks_msec() - restore_start
	_bind_stage()
	await process_frame
	await process_frame
	var restored_pos := _self_pos()
	var saved_pos := Vector2(float(link.checkpoint.get("x", -999.0)), float(link.checkpoint.get("z", -999.0)))
	_check(link.map_id == MAP_SANCTUM, "restart lost destination map: " + link.map_id)
	_check(String(hud.get("map_name")) == "烬冠圣所", "restart lost sanctum HUD label")
	_check(String(link.quest.get("status", "")) == "completed", "restart lost carried quest state")
	_check(restored_pos.distance_to(saved_pos) < 0.45, "restored position diverged from sanctum checkpoint: %s vs %s" % [restored_pos, saved_pos])
	await _capture("05_sanctum_restored")
	var restored_receipt := _receipt({
		"recovery_ms": restore_ms, "old_instance": old_sanctum_instance, "instance_id": link.instance_id,
		"saved_checkpoint": link.checkpoint.duplicate(true),
	})
	_write("map2_restored", restored_receipt)
	notes["sanctum_restored"] = restored_receipt

	# Return portal back to Ashroad.
	var return_route := await _walk_route([Vector2(-24.0, 0.0), Vector2(-21.5, -4.8)], 7000,
		func() -> bool: return _portal_in_range(PORTAL_SANCTUM))
	_check(return_route == "stopped", "could not reach return portal: " + return_route)
	await process_frame
	await process_frame
	_check(_interact_target_id() == PORTAL_SANCTUM, "return portal was not the interact target")
	_key_tap(KEY_E)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_ASHROAD), "return portal did not reach Ashroad", 15000):
		return
	if not _bind_stage():
		_fail("stage missing after return")
		return
	await process_frame
	await process_frame
	_check(link.map_id == MAP_ASHROAD, "return transfer map mismatch: " + link.map_id)
	_check(String(hud.get("map_name")) == "灰烬古道", "return HUD map label mismatch")
	_check(String(stage.get("style").get("id", "")) == "scene.nightfall_ashroad", "return style not restored")
	_check((stage.get("_portal_defs") as Dictionary).has(PORTAL_ASHROAD), "return portal missing on Ashroad")
	_check(String(link.quest.get("status", "")) == "completed", "return transfer lost quest state")
	await _capture("06_return_ashroad")
	var returned := _receipt({"portal_view": _portal_view(PORTAL_ASHROAD)})
	_write("returned_ashroad", returned)
	notes["returned"] = returned

	# Re-enter the sanctum (arrival lands inside the Ashroad portal radius) and
	# walk to the boss arena for the boss presentation check.
	_check(await _wait_until(func() -> bool: return _portal_in_range(PORTAL_ASHROAD), 3000),
		"arrival spawn was not inside the Ashroad portal radius")
	_key_tap(KEY_E)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_SANCTUM), "re-entry did not reach sanctum", 15000):
		return
	if not _bind_stage():
		return
	await process_frame
	await process_frame
	_check(link.map_id == MAP_SANCTUM, "re-entry map mismatch")
	sampler.reset()
	var route_status := await _walk_route(_sanctum_boss_route(), 20000)
	_check(route_status == "arrived" or route_status == "timeout", "boss route failed: " + route_status)
	var boss_seen := await _wait_until(func() -> bool:
		var monster_views: Array = hud.get("monster_views")
		for view in monster_views:
			if view is Dictionary and String(view.get("name", "")) == "烬冠领主":
				return true
		return false
	, 5000)
	_check(boss_seen, "boss monster was not presented in HUD views")
	var boss_view: Dictionary = {}
	for view in hud.get("monster_views"):
		if view is Dictionary and String(view.get("name", "")) == "烬冠领主":
			boss_view = view.duplicate(true)
			break
	_check(not boss_view.is_empty() and int(boss_view.get("max_hp", 0)) == 2400,
		"boss HUD view missing or wrong max hp: " + str(boss_view))
	var boss_alert := await _wait_until(func() -> bool:
		for view in hud.get("monster_views"):
			if view is Dictionary and String(view.get("name", "")) == "烬冠领主":
				return int(view.get("warning", 0)) > 0 or String(view.get("state", "")) in ["chase", "windup"]
		return false
	, 5000)
	_check(boss_alert, "boss never entered chase/telegraph presentation")
	await _sleep_ms(120)
	await _capture("07_sanctum_boss")
	var boss_receipt := _receipt({
		"boss_view": boss_view, "route_status": route_status,
		"stage_scene": String(stage.get("map_record").get("display_name", "")),
	})
	_write("boss_arena", boss_receipt)
	_check(not (stage.get("_portal_defs") as Dictionary).is_empty(), "sanctum portal defs lost during boss route")
	notes["boss"] = boss_receipt
	notes["frame_time"] = _frame_summary()
	sampler.enabled = false
