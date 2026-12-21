extends SceneTree

# End-to-end Phase 6 quest/automation probe driven through the normal account
# UI, online world scene and public HUD controls. Mode:
#   run   register/create/enter through RealmEntry; deny a safe-zone skill with
#         Q; walk to the NPC and accept the quest through the HUD; read the
#         progress dialogue; enable auto hunt and observe server pathing, skill
#         casts, kills and own-drop pickup; take over manually with movement;
#         return and complete the quest; re-enable auto before the harness
#         SIGKILLs and restarts the server; verify quest/growth/bag persist and
#         auto is reset online-only.

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")
const AZIMUTH_DEG := 35.0
const NPC_ID := "npc.waywatcher"
const NPC_POS := Vector2(-35.2, 19.6)
const QUEST_ID := "quest.ashroad_vigil"
const SKILL_ID := "skill.flame_wheel"
const WAIT_MS := 20000


class FrameSampler extends Node:
	var enabled := false
	var samples: Array[float] = []
	var limit := 12000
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
var _touch_serial := 120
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
		print("PASS phase6 smoke quest/automation")
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


func _fail(message: String) -> void:
	errors.append(message)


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


func _count_events(kind: String, from_index: int, source := "") -> int:
	var count := 0
	for index in range(from_index, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) != kind:
			continue
		if not source.is_empty() and String(event.get("source", "")) != source:
			continue
		count += 1
	return count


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


func _world_ready() -> bool:
	if world == null or link == null:
		return false
	var active := world.combat_stage()
	if active == null:
		return false
	var active_hud: Variant = active.get("hud")
	return link.state == WorldConnection.State.ONLINE and active.online \
		and active.players.has(link.self_id) and active_hud != null \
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
	if not await _wait(_world_ready, "world stage did not become ready", 25000):
		_fail("reject=%s state=%d" % [link.rejection_code, link.state])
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


func _checkpoint_settled() -> bool:
	if not link.positions.has(self_id) or int(link.checkpoint.get("revision", 0)) <= 0:
		return false
	var position: Vector2 = link.positions[self_id]
	return absf(float(link.checkpoint.get("x", -999.0)) - position.x) < 0.02 \
		and absf(float(link.checkpoint.get("z", -999.0)) - position.y) < 0.02


func _history_has(clip: String) -> bool:
	var audio: Variant = stage.get("audio")
	if audio == null:
		return false
	var history: Variant = audio.get("history")
	return history is Array and (history as Array).has(clip)


func _banner_count() -> int:
	var banners: Variant = hud.get("_banners")
	return (banners as Array).size() if banners is Array else 0


func _floater_has(fragment: String) -> bool:
	for entry_item in hud.get("floaters"):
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


func _tap_point(point: Vector2) -> void:
	_touch_serial += 1
	var index := _touch_serial
	_push_touch(index, true, point)
	_push_touch(index, false, point)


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


func _walk_until(target: Vector2, stop: Callable, timeout_ms: int, sidestep := false) -> String:
	var deadline := Time.get_ticks_msec() + timeout_ms
	var best_distance := INF
	var progress_check := Time.get_ticks_msec() + 500
	var sidestep_until := 0
	var sidestep_vector := Vector2.ZERO
	var sidestep_attempt := 0
	_stick_begin()
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _self_alive():
			_stick_end()
			return "dead"
		if stop.is_valid() and stop.call():
			_stick_end()
			await process_frame
			return "stopped"
		var position := _self_pos()
		if not position.is_finite():
			continue
		var diff := target - position
		if diff.length() < 0.28:
			_stick_end()
			await process_frame
			return "arrived"
		var now := Time.get_ticks_msec()
		if sidestep and now >= progress_check:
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
		if sidestep and now < sidestep_until:
			_stick_to_world(sidestep_vector)
		else:
			_stick_to_world(diff)
	_stick_end()
	return "timeout"


func _walk_to_npc(timeout_ms: int) -> String:
	return await _walk_until(Vector2(-34.0, 19.6), _npc_in_range, timeout_ms, true)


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


func _walk_route(points: Array[Vector2], timeout_ms: int) -> String:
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
		if index >= points.size() - 1 and _npc_in_range():
			_stick_end()
			await process_frame
			return "arrived"
		var position := _self_pos()
		if not position.is_finite():
			continue
		var diff := points[index] - position
		if diff.length() < 0.36 and index < points.size() - 1:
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
	if _npc_in_range():
		return "arrived"
	return "timeout"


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
		"instance_id": link.instance_id,
		"instance_slot": link.instance_slot,
		"position": [_self_pos().x, _self_pos().y],
		"checkpoint": link.checkpoint.duplicate(true),
		"quest": _quest_snapshot(),
		"growth": _self_growth().duplicate(true),
		"bag_ids": _bag_ids(),
		"auto_active": link.auto_active,
		"self_skill": link.self_skill,
		"self_skill_cd": link.self_skill_cd,
		"hud": {
			"skill_id": String(hud.get("skill_id")),
			"skill_name": String(hud.get("skill_name")),
			"self_skill_cd": int(hud.get("self_skill_cd")),
			"auto_active": bool(hud.get("auto_active")),
			"quest_state": (hud.get("quest_state") as Dictionary).duplicate(true),
			"dialogue_visible": bool(hud.get("dialogue_visible")),
			"quest_marker": String(hud.call("quest_marker_for", NPC_ID)),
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


func _run() -> void:
	if not await _enter_and_wait_world():
		return
	await process_frame
	await process_frame

	# Initial state: skill, quest tracker, NPC actor and world marker.
	_check(link.self_id != "" and link.character_name == character_name, "welcome identity mismatch")
	_check(link.self_skill == "", "initial cast skill should be empty until a cast starts: " + link.self_skill)
	_check(String(link.quest.get("status", "")) == "available", "initial quest status is wrong")
	_check(String(hud.get("skill_id")) == SKILL_ID and String(hud.get("skill_name")) == "焰轮斩",
		"HUD skill was not configured from content")
	_check(int(hud.get("self_skill_cd")) == 0, "skill started on cooldown")
	_check(not link.auto_active and not bool(hud.get("auto_active")), "auto hunt started enabled")
	_check(String(link.quest.get("id", "")) == QUEST_ID and String(link.quest.get("status", "")) == "available",
		"initial quest state is not available: %s" % [link.quest])
	var hud_quest: Dictionary = hud.get("quest_state")
	_check(String(hud_quest.get("id", "")) == QUEST_ID and String(hud_quest.get("status", "")) == "available",
		"HUD quest state did not follow the available quest")
	_check(String(hud.call("quest_marker_for", NPC_ID)) == "available", "available quest marker missing on giver")
	_check(String(hud.call("quest_marker_for", "npc.other")) == "", "unrelated NPC received the quest marker")
	var npc_nodes: Dictionary = stage.get("_npc_nodes")
	_check(npc_nodes.has(NPC_ID), "NPC actor node was not spawned")
	if npc_nodes.has(NPC_ID):
		var npc_entry: Dictionary = npc_nodes[NPC_ID]
		var npc_actor: Node3D = npc_entry.get("actor")
		_check(npc_actor != null and is_instance_valid(npc_actor), "NPC actor is invalid")
		if npc_actor != null:
			_check(npc_actor.position.distance_to(Vector3(NPC_POS.x, 0.0, NPC_POS.y)) < 0.05,
				"NPC actor position diverged from content: %s" % [npc_actor.position])
			var model: Variant = npc_actor.get("model")
			_check(model != null and is_instance_valid(model), "NPC actor has no imported model")
	var npc_view := _npc_view()
	_check(not npc_view.is_empty(), "HUD has no NPC view")
	_check(String(npc_view.get("id", "")) == NPC_ID and String(npc_view.get("marker", "")) == "available",
		"NPC view marker mismatch: %s" % [npc_view])
	_check(String(npc_view.get("name", "")) == "守夜人·赫克", "NPC display name mismatch")
	_check(not _npc_in_range(), "player should start outside NPC interaction range")
	notes["initial"] = _receipt()
	_write("initial", notes["initial"])

	# Safe-zone skill denial goes through the real Q key and server action.
	var denial_from := _events.size()
	var denial_at := Time.get_ticks_msec()
	await process_frame
	_key_tap(KEY_Q)
	var denied := await _wait_event("denied", denial_from, self_id, "", "reason", "", 2500)
	_check(not denied.is_empty(), "safe-zone skill request was not denied")
	if not denied.is_empty():
		_check(String(denied.get("reason", "")) == "", "safe-zone skill denial carried an unexpected reason")
		notes["skill_denial"] = {
			"latency_ms": int(denied.get("arrival_ms", 0)) - denial_at,
			"reason": String(denied.get("reason", "")),
		}
	await process_frame
	await process_frame
	_check(_floater_has("营地内无法战斗"), "safe-zone denial float text is missing")
	_check(_history_has("deny"), "safe-zone denial audio cue is missing")
	_check(int(link.self_skill_cd) == 0, "denied skill started cooldown")
	_check(_count_events("skill_swing", denial_from, self_id) == 0, "denied skill emitted skill_swing")

	# Walk into interaction range and accept the quest via the HUD button.
	var approach := await _walk_to_npc(8000)
	_check(approach == "stopped", "could not reach the NPC interaction range: " + approach)
	await process_frame
	await process_frame
	_check(_npc_in_range(), "NPC view did not enter interaction range")
	_check(bool(hud.call("_interact_active")), "HUD interact button is not active near the NPC")
	await _sleep_ms(120)
	await _capture("01_quest_npc_available")
	var accept_from := _events.size()
	var accept_at := Time.get_ticks_msec()
	var rects: Dictionary = hud.layout_rects()
	_tap_rect(rects["interact"])
	var accepted := await _wait_event("talk", accept_from, self_id, NPC_ID, "reason", "accepted", 2500)
	_check(not accepted.is_empty(), "accepting the quest did not emit the accepted talk event")
	if not accepted.is_empty():
		_check(String(accepted.get("quest", "")) == QUEST_ID, "accepted talk quest id mismatch")
		notes["accept"] = {
			"latency_ms": int(accepted.get("arrival_ms", 0)) - accept_at,
			"quest": String(accepted.get("quest", "")),
			"npc": String(accepted.get("target", "")),
			"reason": String(accepted.get("reason", "")),
		}
	var activated := await _wait_until(func() -> bool:
		return String(link.quest.get("status", "")) == "active" and _quest_count() == 0 \
			and String((hud.get("quest_state") as Dictionary).get("status", "")) == "active"
	, 2500)
	_check(activated, "quest did not become active with zero progress after accept")
	await process_frame
	await process_frame
	_check(bool(hud.get("dialogue_visible")), "accepted quest dialogue did not open")
	_check(String(hud.get("dialogue_title")).contains("守夜人"), "dialogue heading is missing the NPC name")
	_check(String(hud.get("dialogue_text")).contains("断门外"), "dialogue text did not use the accept line")
	_check(String(hud.call("quest_marker_for", NPC_ID)) == "active", "active quest marker did not replace available marker")
	_check(_banner_count() > 0, "accept banner is missing")
	_check(_history_has("ready"), "accept audio cue is missing")
	# Movement input is blocked while dialogue is visible.
	var before_block := _self_pos()
	Input.action_press("move_right")
	await _sleep_ms(220)
	Input.action_release("move_right")
	_check(_self_pos().distance_to(before_block) < 0.05, "movement was not blocked while dialogue was visible")
	_check(bool(hud.get("dialogue_visible")), "keyboard movement dismissed the dialogue")
	await _sleep_ms(80)
	await _capture("02_quest_accept_dialogue")
	# E closes the dialogue without issuing a second interact.
	var close_from := _events.size()
	_key_tap(KEY_E)
	await _sleep_ms(180)
	_check(not bool(hud.get("dialogue_visible")), "E key did not dismiss the dialogue")
	_check(_count_events("talk", close_from, self_id) == 0, "dismissing the dialogue sent a spurious interact")
	# E again near an active quest requests the progress line from the server.
	var progress_from := _events.size()
	_key_tap(KEY_E)
	var progress_talk := await _wait_event("talk", progress_from, self_id, NPC_ID, "reason", "progress", 2500)
	_check(not progress_talk.is_empty(), "active quest interact did not report progress")
	await process_frame
	await process_frame
	_check(bool(hud.get("dialogue_visible")), "progress dialogue did not open")
	_check(String(hud.get("dialogue_text")).contains("猎犬"), "progress dialogue did not use the progress line")
	_check(String(link.quest.get("status", "")) == "active" and _quest_count() == 0,
		"progress dialogue mutated quest progress")
	_key_tap(KEY_SPACE)
	await _sleep_ms(160)
	_check(not bool(hud.get("dialogue_visible")), "Space key did not dismiss the progress dialogue")

	# Auto hunt: server paths out of camp, casts the skill, kills three hounds
	# and picks up its own guaranteed drop.
	var auto_from := _events.size()
	var auto_at := Time.get_ticks_msec()
	var auto_enabled := false
	var auto_enabled_latency_ms := -1
	var saw_self_skill_cast := false
	var seen_auto_events: Dictionary = {}
	var pickup_drop_id := ""
	var pickup_item := ""
	var pickup_request := ""
	var pickup_reason := ""
	var pickup_seen_at := 0
	var skill_first: Dictionary = {}
	var skill_swing_count_before_done := 0
	var max_self_cd := 0
	var saw_hud_cd := false
	var saw_fx := false
	var saw_auto_battle_capture := false
	var saw_auto_pickup_capture := false
	var pickup_bag_seen := false
	var pickup_capture_seen := false
	var pickup_wait_frames := 0
	var auto_left_camp := false
	var max_distance_from_spawn := 0.0
	var spawn := _self_pos()
	var auto_dead_reason := ""
	var saw_partial_progress := false
	sampler.samples.clear()
	sampler.peak_draw_calls = 0
	sampler.peak_primitives = 0
	sampler.peak_objects = 0
	sampler.enabled = true
	rects = hud.layout_rects()
	_tap_rect(rects["auto"])
	var deadline := Time.get_ticks_msec() + 65000
	var done_at := 0
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var auto_enabled_events := _find_event("auto", auto_from, self_id, "", "reason", "enabled")
		if not auto_enabled_events.is_empty():
			if not auto_enabled:
				auto_enabled_latency_ms = int(auto_enabled_events.get("arrival_ms", 0)) - auto_at
			auto_enabled = true
			seen_auto_events["enabled"] = true
		if String(link.self_skill) == SKILL_ID:
			saw_self_skill_cast = true
		var dead_event := _find_event("auto", auto_from, self_id, "", "reason", "dead")
		if not dead_event.is_empty():
			auto_dead_reason = "dead"
			break
		if not _self_alive() and Time.get_ticks_msec() > auto_at + 600:
			auto_dead_reason = "not_alive"
			break
		var position := _self_pos()
		if position.is_finite():
			var travel := position.distance_to(spawn)
			max_distance_from_spawn = maxf(max_distance_from_spawn, travel)
			if travel > 3.0:
				auto_left_camp = true
		max_self_cd = maxi(max_self_cd, int(link.self_skill_cd))
		if int(hud.get("self_skill_cd")) > 0:
			saw_hud_cd = true
		if skill_first.is_empty():
			skill_first = _find_event("skill_swing", auto_from, self_id, "", "skill", SKILL_ID)
			if not skill_first.is_empty():
				if stage.get("_slashes") is Array and (stage.get("_slashes") as Array).size() > 0:
					saw_fx = true
				if stage.get("_rings") is Array and (stage.get("_rings") as Array).size() > 0:
					saw_fx = true
				if not saw_auto_battle_capture:
					saw_auto_battle_capture = true
					await _capture("03_auto_skill_battle")
		if pickup_drop_id.is_empty():
			var pickup_event := _find_event("pickup", auto_from, self_id)
			if not pickup_event.is_empty():
				pickup_drop_id = String(pickup_event.get("drop", ""))
				pickup_item = String(pickup_event.get("item", ""))
				pickup_request = String(pickup_event.get("request", ""))
				pickup_reason = String(pickup_event.get("reason", ""))
				pickup_seen_at = int(pickup_event.get("arrival_ms", 0))
				pickup_wait_frames = 0
		if not pickup_drop_id.is_empty() and not pickup_seen_at == 0:
			pickup_wait_frames += 1
			var bag_now := _bag_ids()
			if bag_now.has(pickup_drop_id) and bag_now.size() >= 2:
				pickup_bag_seen = true
			if not saw_auto_pickup_capture and pickup_wait_frames >= 2:
				saw_auto_pickup_capture = true
				pickup_capture_seen = true
				await _capture("04_auto_pickup")
		if _quest_count() > 0 and _quest_count() < 3:
			saw_partial_progress = true
		if String(link.quest.get("status", "")) == "active" and _quest_count() >= 3:
			done_at = Time.get_ticks_msec()
			break
	var hunt_seconds := float(maxi(0, done_at - auto_at)) / 1000.0 if done_at > 0 else 0.0
	sampler.enabled = false
	skill_swing_count_before_done = _count_events("skill_swing", auto_from, self_id)
	_check(auto_enabled, "auto button did not emit/enable auto hunt")
	_check(auto_dead_reason == "", "auto hunt stopped unexpectedly: " + auto_dead_reason)
	if done_at == 0:
		_fail("auto hunt did not reach 3/3 kills within 65s: alive=%s auto=%s pos=%s progress=%s" % [
			str(_self_alive()), str(link.auto_active), str(_self_pos()), str(_quest_progress())])
		notes["auto_hunt"] = {
			"done": false, "position": [_self_pos().x, _self_pos().y], "progress": _quest_progress(),
			"auto_active": link.auto_active, "skill_swings": skill_swing_count_before_done,
		}
		return
	await process_frame
	await process_frame
	_check(_quest_count() == 3, "quest progress did not reach 3/3")
	_check(bool(hud.call("_quest_ready")), "HUD quest tracker did not show ready to turn in")
	_check(String(hud.call("quest_marker_for", NPC_ID)) == "ready", "ready marker missing on giver")
	_check(auto_left_camp, "auto hunt never moved away from the spawn/camp")
	_check(not skill_first.is_empty(), "auto hunt never cast the skill")
	_check(saw_self_skill_cast, "snapshot never carried the active cast skill id")
	if not skill_first.is_empty():
		_check(String(skill_first.get("skill", "")) == SKILL_ID, "skill_swing event missing skill id")
		_check(int(skill_first.get("amount", 0)) >= 90, "skill swing damage did not scale above base attack")
		_check(String(skill_first.get("target", "")) != "", "auto skill swing had no target")
	_check(max_self_cd > 0 and saw_hud_cd, "skill cooldown was not observed on self/HUD after casting")
	_check(_count_events("skill_swing", auto_from, self_id) >= 1, "no skill_swing events recorded")
	_check(_history_has("swing"), "skill swing audio cue did not play")
	_check(pickup_drop_id != "", "auto hunt did not pick up its own guaranteed drop")
	if pickup_drop_id != "":
		_check(pickup_item == "item.lost_moonspine", "auto pickup item mismatch: " + pickup_item)
		_check(pickup_request != "", "auto pickup confirmation has no request id")
		_check(pickup_reason == "", "first auto pickup confirmation was marked duplicate")
		_check(pickup_bag_seen, "auto pickup did not add the drop instance to the bag: %s" % [_bag_ids()])
		_check(_bag_ids().has(pickup_drop_id), "picked drop instance missing from bag")
		_check(not link.drops.has(pickup_drop_id), "picked auto drop is still in snapshot drops")
		_check(_history_has("pickup"), "auto pickup audio cue did not play")
	notes["auto_hunt"] = {
		"done": true,
		"hunt_seconds": snappedf(hunt_seconds, 0.01),
		"auto_enabled_latency_ms": auto_enabled_latency_ms,
		"saw_self_skill_cast": saw_self_skill_cast,
		"position": [_self_pos().x, _self_pos().y],
		"max_distance_from_spawn_m": snappedf(max_distance_from_spawn, 0.01),
		"left_camp": auto_left_camp,
		"skill_swings": skill_swing_count_before_done,
		"saw_partial_progress": saw_partial_progress,
		"skill_first": skill_first.duplicate(true),
		"max_self_skill_cd": max_self_cd,
		"saw_hud_cooldown": saw_hud_cd,
		"saw_fx_during_first_swing": saw_fx,
		"pickup": {
			"drop_id": pickup_drop_id, "item": pickup_item, "request_id": pickup_request, "reason": pickup_reason,
			"bag_ids_after": _bag_ids(),
			"bag_seen": pickup_bag_seen,
		},
		"growth_at_done": _self_growth().duplicate(true),
		"frame_time": _frame_summary(),
	}
	_check(saw_auto_battle_capture, "auto battle screenshot was not captured")
	_check(saw_auto_pickup_capture, "auto pickup screenshot was not captured")

	# Manual movement takes over and stops auto hunt.
	_check(link.auto_active and bool(hud.get("auto_active")), "auto hunt was not active before manual takeover")
	var takeover_from := _events.size()
	var before_takeover := _self_pos()
	var takeover_at := Time.get_ticks_msec()
	_stick_begin()
	_stick_to_world(Vector2(-1, 0))
	var manual_event := await _wait_event("auto", takeover_from, self_id, "", "reason", "manual", 2500)
	_check(not manual_event.is_empty(), "manual movement did not stop auto hunt")
	await _sleep_ms(320)
	_stick_end()
	await process_frame
	await _sleep_ms(200)
	var takeover_moved := _self_pos().distance_to(before_takeover)
	_check(takeover_moved > 0.25, "manual takeover movement was not applied: %.2f" % takeover_moved)
	_check(not link.auto_active and not bool(hud.get("auto_active")), "auto flag stayed active after takeover")
	_check(_banner_count() > 0, "manual takeover banner is missing")
	_check(_history_has("tap"), "manual takeover audio cue is missing")
	var stopped_pos := _self_pos()
	await _sleep_ms(350)
	_check(_self_pos().distance_to(stopped_pos) < 0.12, "character kept moving after releasing the stick")
	notes["takeover"] = {
		"latency_ms": int(manual_event.get("arrival_ms", 0)) - takeover_at if not manual_event.is_empty() else null,
		"moved_m": snappedf(takeover_moved, 0.01),
		"auto_active": link.auto_active,
		"hud_auto_active": bool(hud.get("auto_active")),
	}
	_check(_quest_count() == 3 and String(link.quest.get("status", "")) == "active",
		"manual takeover did not preserve ready quest state")

	# Walk back to the giver through the camp gate.
	var return_waypoints := _return_waypoints()
	var returned := await _walk_route(return_waypoints, 24000)
	if returned == "dead":
		# If a straggler killed the character while returning, wait for the
		# camp respawn and finish the return.
		await _wait_until(_self_alive, 8000)
		returned = await _walk_route(_return_waypoints(), 16000)
	_check(returned == "arrived", "could not return to the NPC: " + returned)
	await process_frame
	await process_frame
	_check(_npc_in_range(), "NPC is not in range after returning")
	_check(bool(hud.call("_interact_active")), "interact button is inactive after returning")
	_check(String(hud.call("quest_marker_for", NPC_ID)) == "ready", "ready marker missing after returning")
	await _sleep_ms(140)
	await _capture("05_quest_ready_npc")

	# Settle the arrival checkpoint before measuring the turn-in write.
	await _wait_until(_checkpoint_settled, 5000)
	var revision_before_turnin := int(link.checkpoint.get("revision", 0))
	var growth_before_turnin := _self_growth().duplicate(true)
	var turnin_from := _events.size()
	var turnin_at := Time.get_ticks_msec()
	_key_tap(KEY_E)
	var completed_talk := await _wait_event("talk", turnin_from, self_id, NPC_ID, "reason", "completed", 2500)
	_check(not completed_talk.is_empty(), "turn-in did not emit the completed talk event")
	if not completed_talk.is_empty():
		_check(String(completed_talk.get("quest", "")) == QUEST_ID, "completed talk quest id mismatch")
		_check(int(completed_talk.get("amount", 0)) == 100, "turn-in reward amount is not 100 XP")
	notes["turnin"] = {
		"latency_ms": int(completed_talk.get("arrival_ms", 0)) - turnin_at if not completed_talk.is_empty() else null,
		"amount": int(completed_talk.get("amount", 0)),
	}
	var completed_state := await _wait_until(func() -> bool:
		return String(link.quest.get("status", "")) == "completed" and _quest_count() == 3 \
			and String((hud.get("quest_state") as Dictionary).get("status", "")) == "completed"
	, 2500)
	_check(completed_state, "quest did not become completed after turn-in")
	await process_frame
	await process_frame
	_check(bool(hud.get("dialogue_visible")), "completion dialogue did not open")
	_check(String(hud.get("dialogue_text")).contains("契约已了"), "completion dialogue did not use the completed line")
	_check(String(hud.call("quest_marker_for", NPC_ID)) == "", "completed quest kept the NPC marker")
	_check(_banner_count() > 0, "completion banner is missing")
	_check(_history_has("ready"), "completion audio cue is missing")
	var growth_after_turnin := _self_growth().duplicate(true)
	var turnin_xp := _xp_events_total(turnin_from)
	_check(turnin_xp == 100, "turn-in did not emit exactly 100 XP: %d" % turnin_xp)
	var before_level := int(growth_before_turnin.get("level", 0))
	var before_xp := int(growth_before_turnin.get("xp", 0))
	var after_level := int(growth_after_turnin.get("level", 0))
	var after_xp := int(growth_after_turnin.get("xp", 0))
	if after_level == before_level:
		_check(after_xp - before_xp == 100, "turn-in did not add 100 XP at the same level: %d -> %d" % [before_xp, after_xp])
	else:
		_check(after_level > before_level,
			"turn-in level did not increase: Lv.%d/%d -> Lv.%d/%d" % [before_level, before_xp, after_level, after_xp])
	notes["turnin"]["growth_before"] = growth_before_turnin
	notes["turnin"]["growth_after"] = growth_after_turnin
	notes["turnin"]["xp_events_total"] = turnin_xp
	notes["turnin"]["levelup_events"] = _count_events("levelup", turnin_from, self_id)
	await _sleep_ms(90)
	await _capture("06_quest_completed")
	# Click anywhere dismisses the dialogue; a completed quest only reviews.
	var click_from := _events.size()
	var hud_size := hud.call("view_size") as Vector2
	_tap_point(hud_size * 0.5)
	await _sleep_ms(180)
	_check(not bool(hud.get("dialogue_visible")), "tapping did not dismiss the completion dialogue")
	_key_tap(KEY_E)
	var done_talk := await _wait_event("talk", click_from, self_id, NPC_ID, "reason", "done", 2500)
	_check(not done_talk.is_empty(), "completed quest interact did not return the done line")
	_check(int(done_talk.get("amount", 0)) == 0, "done dialogue repeated a reward amount")
	await process_frame
	await process_frame
	_check(bool(hud.get("dialogue_visible")), "done dialogue did not open")
	_key_tap(KEY_ESCAPE)
	await _sleep_ms(160)
	_check(not bool(hud.get("dialogue_visible")), "Escape did not dismiss the done dialogue")
	var growth_after_done := _self_growth().duplicate(true)
	_check(_xp_events_total(click_from) == 0, "done dialogue emitted XP")
	_check(int(growth_after_done.get("level", 0)) == after_level and int(growth_after_done.get("xp", 0)) == after_xp,
		"done dialogue changed growth")

	# Wait for the turn-in checkpoint transaction, then enable auto and hand the
	# process to the harness which SIGKILLs and restarts the server.
	var saved_turnin := await _wait_until(func() -> bool:
		return int(link.checkpoint.get("revision", 0)) > revision_before_turnin and _checkpoint_settled()
	, 6000)
	_check(saved_turnin, "turn-in checkpoint did not commit before restart")
	if not saved_turnin:
		return
	var growth_before_restart := _self_growth().duplicate(true)
	var bag_before_restart := _bag_ids()
	var saved_checkpoint: Dictionary = link.checkpoint.duplicate(true)
	var old_instance := link.instance_id
	var old_self_id := link.self_id
	var growth_before_reset := int(growth_before_restart.get("level", 0))
	_check(growth_before_reset >= 1, "growth level missing before restart")
	await _sleep_ms(120)
	var restart_auto_from := _events.size()
	_key_tap(KEY_R)
	var reenabled := await _wait_until(func() -> bool:
		return not _find_event("auto", restart_auto_from, self_id, "", "reason", "enabled").is_empty() \
			and link.auto_active
	, 2500)
	_check(reenabled, "auto hunt could not be re-enabled before the restart fault")
	notes["ready_restart"] = _receipt({"growth_before_restart": growth_before_restart, "bag_before_restart": bag_before_restart})
	_write("ready-restart", notes["ready_restart"])

	# Abnormal server stop: client notices the drop and auto-resumes with a new
	# ticket after the harness restarts the process on the same database.
	if not await _wait_until(func() -> bool: return link.state != WorldConnection.State.ONLINE, 20000):
		_fail("client did not notice the server kill")
		return
	var offline_at := Time.get_ticks_msec()
	var resumed := await _wait_until(func() -> bool:
		var ready := link.state == WorldConnection.State.ONLINE and link.instance_id != old_instance \
			and link.instance_id != "" and link.positions.has(link.self_id) and _world_ready()
		if ready and _bind_stage():
			return true
		return false
	, 30000)
	if not resumed:
		_fail("client did not resume after server restart: state=%d reject=%s" % [link.state, link.rejection_code])
		return
	var recovery_ms := Time.get_ticks_msec() - offline_at
	await _wait_until(func() -> bool:
		return hud != null and hud.has_self and stage != null and stage.players.has(link.self_id) \
			and bool(hud.get("online"))
	, 5000)
	await process_frame
	await process_frame
	_check(link.self_id == old_self_id, "character ID changed across server restart")
	_check(link.character_name == character_name, "character name changed across server restart")
	_check(link.instance_id != old_instance, "restart did not create a fresh map instance")
	_check(not link.auto_active and not bool(hud.get("auto_active")), "auto hunt persisted across server restart")
	_check(int(link.self_skill_cd) == 0 and int(hud.get("self_skill_cd")) == 0,
		"skill cooldown persisted across restart")
	_check(String(link.quest.get("id", "")) == QUEST_ID and String(link.quest.get("status", "")) == "completed"
		and _quest_count() == 3, "completed quest did not persist across restart: %s" % [link.quest])
	_check(String((hud.get("quest_state") as Dictionary).get("status", "")) == "completed",
		"HUD did not restore the completed quest tracker")
	_check(String(hud.call("quest_marker_for", NPC_ID)) == "", "completed quest marker returned after restart")
	_check(String(hud.get("skill_id")) == SKILL_ID and String(hud.get("skill_name")) == "焰轮斩",
		"skill config missing after restart")
	_check(stage.get("_npc_nodes").has(NPC_ID), "NPC actor was not restored with the new stage")
	var growth_after_restart := _self_growth().duplicate(true)
	for key in ["level", "xp", "xp_next", "attack", "equipped"]:
		_check(int(growth_after_restart.get(key, -1)) == int(growth_before_restart.get(key, -2)),
			"growth field %s changed across restart: %s vs %s" % [key, str(growth_after_restart.get(key)), str(growth_before_restart.get(key))])
	_check(_bag_ids() == bag_before_restart, "bag changed across restart: %s vs %s" % [str(_bag_ids()), str(bag_before_restart)])
	_check(_bag_ids().size() >= 2 and _bag_ids().has(pickup_drop_id), "auto pickup instance lost across restart")
	var restored_pos := _self_pos()
	_check(restored_pos.distance_to(Vector2(float(saved_checkpoint.get("x", -999.0)), float(saved_checkpoint.get("z", -999.0)))) < 0.16,
		"restored position diverged from committed checkpoint: %s vs %s" % [str(restored_pos), str(saved_checkpoint)])
	await _wait_until(func() -> bool: return _npc_in_range() and _npc_view().size() > 0, 2000)
	_check(_npc_in_range(), "restored position is no longer near the NPC")
	_check(bool(hud.call("_interact_active")), "interact button is inactive after reconnect near the NPC")
	_check(not bool(hud.get("dialogue_visible")), "stale dialogue opened after reconnect")
	await _sleep_ms(140)
	await _capture("07_reconnected_completed")
	notes["restored"] = _receipt({
		"recovery_ms": recovery_ms,
		"old_instance": old_instance,
		"saved_checkpoint": saved_checkpoint,
		"growth_before_restart": growth_before_restart,
		"quest_after_restart": _quest_snapshot(),
		"bag_after_restart": _bag_ids(),
	})
	_write("restored", notes["restored"])
	notes["frame_time"] = {
		"auto_hunt": notes["auto_hunt"].get("frame_time", {}),
	}
	notes["screenshots"] = notes.get("shots", []).duplicate()
	_check((notes.get("shots", []) as Array).size() >= 7, "expected seven Phase 6 screenshots")


func _xp_events_total(from_index: int) -> int:
	var total := 0
	for index in range(from_index, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) != "xp" or String(event.get("source", "")) != self_id:
			continue
		total += int(event.get("amount", 0))
	return total
