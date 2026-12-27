extends SceneTree

# Real-client / real-server showcase capture for the rebuilt warrior art and
# action combat. Drives the shipped RealmEntry -> OnlineWorld -> CombatStage
# stack through real touch input and records segment frame markers so the
# driver can cut deterministic video/PNG evidence around:
#   solo    8-direction basic attacks (VFX on + VFX off), continuous A/B/C combo
#   wilds   portal travel + multi-monster group combat with active skills
#   weapons continuous combo + skill with the equipped weapon from the server

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")
const AZIMUTH_DEG := 35.0
const MAP_CITY := "map.embermoon_city"
const MAP_WILDS := "map.embermoon_wilds"
const WAIT_MS := 20000
const SHOWCASE_SKILLS := ["skill.half_moon", "skill.flame_wheel", "skill.sky_cleave",
	"skill.pierce_thrust"]

var server_url := ""
var username := ""
var password := ""
var character_name := ""
var report_dir := ""
var shots_dir := ""
var result_path := ""
var phase := "solo"

var entry: RealmEntry
var world: OnlineWorld
var link: WorldConnection
var stage: Node3D
var hud: Control
var self_id := ""

var errors: Array[String] = []
var notes: Dictionary = {}
var _events: Array[Dictionary] = []
var _seen_events: Dictionary = {}
var _touch_serial := 200
var _stick_index := -1
var _stick_center := Vector2.ZERO
var _stick_last := Vector2.ZERO
var _attack_hold_index := -1
var _samples: Array[float] = []
var _peak_draw_calls := 0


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
	if server_url.is_empty() or report_dir.is_empty():
		_fail("missing --server-url or --dir")
		_finish()
		return
	DirAccess.make_dir_recursive_absolute(report_dir)
	if not shots_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(shots_dir)
	await _run()
	await _finish()


func _process(delta: float) -> bool:
	if link != null:
		_samples.append(delta)
		_peak_draw_calls = maxi(_peak_draw_calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	return false


func _finish() -> void:
	_stick_end()
	_release_attack_hold()
	notes["frames"] = Engine.get_process_frames()
	if link != null and link.snapshot_received.is_connected(_on_snapshot_events):
		link.snapshot_received.disconnect(_on_snapshot_events)
	if world != null and is_instance_valid(world):
		world.queue_free()
	if entry != null and is_instance_valid(entry):
		entry.queue_free()
	await process_frame
	await process_frame
	notes["avg_fps"] = snappedf(1.0 / maxf(0.0001, _average(_samples)), 0.1)
	notes["peak_draw_calls"] = _peak_draw_calls
	var result := {
		"result": "pass" if errors.is_empty() else "fail",
		"errors": errors,
		"notes": notes,
		"phase": phase,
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
	if errors.is_empty():
		print("PASS warrior showcase " + phase)
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


func _average(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for value in values:
		total += value
	return total / float(values.size())


func _fail(message: String) -> void:
	errors.append(message)
	push_error(message)


func _marker(name: String) -> void:
	if not notes.has("markers"):
		notes["markers"] = {}
	(notes["markers"] as Dictionary)[name] = Engine.get_process_frames()


func _notch(name: String, value: Variant) -> void:
	notes[name] = value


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
		_events.append(copy)


func _find_event(kind: String, from_index: int, source := "", extra_key := "",
		extra_value: Variant = null) -> Dictionary:
	for index in range(from_index, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) != kind:
			continue
		if not source.is_empty() and String(event.get("source", "")) != source:
			continue
		if not extra_key.is_empty() and event.get(extra_key) != extra_value:
			continue
		return event
	return {}


func _wait_event(kind: String, from_index: int, source := "", extra_key := "",
		extra_value: Variant = null, timeout_ms := 2500) -> Dictionary:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		var found := _find_event(kind, from_index, source, extra_key, extra_value)
		if not found.is_empty():
			return found
		await process_frame
	return _find_event(kind, from_index, source, extra_key, extra_value)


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
		if item is Dictionary and String((item as Dictionary).get("name", "")) == character_name:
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
	if phase == "solo":
		entry.register_button.pressed.emit()
	else:
		entry.login_button.pressed.emit()
	if not await _wait_until(func() -> bool:
		return not entry.busy and (entry.character_panel.visible or not entry.message_label.text.is_empty())
	, 15000):
		_fail("authentication did not finish")
		return false
	if not entry.character_panel.visible:
		_fail("authentication failed: " + entry.message_label.text)
		return false
	if phase == "solo":
		entry.character_name_input.text = character_name
		entry.create_button.pressed.emit()
		if not await _wait_until(_has_character, 15000):
			_fail("character was not created: " + entry.message_label.text)
			return false
	elif not await _wait_until(_has_character, 15000):
		_fail("resumed character missing: " + entry.message_label.text)
		return false
	_select_character_button(character_name)
	await process_frame
	entry.enter_button.pressed.emit()
	if not await _wait_until(func() -> bool:
		var node := root.get_node_or_null("OnlineWorld")
		return node is OnlineWorld
	, 15000):
		_fail("entry did not open the online world")
		return false
	world = root.get_node_or_null("OnlineWorld") as OnlineWorld
	link = world.connection
	link.snapshot_received.connect(_on_snapshot_events)
	if not await _wait_until(func() -> bool: return _ready_for_map(MAP_CITY) or _ready_for_map(MAP_WILDS), 25000):
		_fail("world stage did not become ready: reject=%s state=%d map=%s" % [link.rejection_code, link.state, link.map_id])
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


func _self_hp() -> int:
	return int(_self_state().get("hp", 0))


func _self_max_hp() -> int:
	return maxi(1, int(_self_state().get("max_hp", 1)))


func _self_growth() -> Dictionary:
	var growth: Variant = _self_state().get("growth", {})
	return growth if growth is Dictionary else {}


func _notch_swing_idle(timeout_ms := 2500) -> bool:
	return await _wait_until(func() -> bool: return int(_self_state().get("swing", 0)) == 0, timeout_ms)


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
		_stick_neutral()
		return
	var direction := _screen_dir(world_dir.normalized())
	_stick_last = _stick_center + direction * 44.0
	_push_drag(_stick_index, _stick_last)


func _stick_neutral() -> void:
	if _stick_index == -1:
		return
	_stick_last = _stick_center
	_push_drag(_stick_index, _stick_last)


func _stick_end() -> void:
	if _stick_index == -1:
		return
	_push_touch(_stick_index, false, _stick_last)
	_stick_index = -1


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


func _capture(name: String) -> void:
	if shots_dir.is_empty():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image != null:
		image.save_png(shots_dir.path_join(name + ".png"))


func _basic_attack(direction: Vector2, follow_s: float) -> Dictionary:
	var from := _events.size()
	_stick_begin()
	_stick_to_world(direction)
	await _sleep_ms(150)
	_stick_end()
	await _sleep_ms(90)
	_touch_serial += 1
	var index := _touch_serial
	_attack_press(index)
	await _sleep_ms(45)
	_attack_release(index)
	var swing := await _wait_event("swing", from, self_id, "", null, 1500)
	await _sleep_ms(int(follow_s * 1000.0))
	await _notch_swing_idle(1500)
	return {
		"dir": [direction.x, direction.y],
		"swing": not swing.is_empty(),
		"aim_x": float(swing.get("aim_x", 0.0)),
		"aim_z": float(swing.get("aim_z", 0.0)),
	}


func _combo_taps(taps: int) -> Array:
	var from := _events.size()
	var before := _events.size()
	for tap in taps:
		_touch_serial += 1
		var index := _touch_serial
		_attack_press(index)
		await _sleep_ms(45)
		_attack_release(index)
		await _wait_event("swing", before, self_id, "", null, 1200)
		before = _events.size()
		await _notch_swing_idle(1600)
		await _sleep_ms(60)
	await _notch_swing_idle(1500)
	await _sleep_ms(200)
	var swings: Array = []
	for index in range(from, _events.size()):
		if String(_events[index].get("kind", "")) == "swing" and String(_events[index].get("source", "")) == self_id:
			swings.append({"tick": int(_events[index].get("tick", 0)),
				"aim_x": float(_events[index].get("aim_x", 0.0)),
				"aim_z": float(_events[index].get("aim_z", 0.0))})
	return swings


func _weapon_asset() -> String:
	var players: Variant = stage.get("players")
	if players is Dictionary and (players as Dictionary).has(self_id):
		return String(((players as Dictionary)[self_id] as Dictionary).get("weapon_asset", ""))
	return ""


const WILDS_YARD := Vector2(-40.2, -2.6)
const CITY_YARD := Vector2(7.0, 31.2)


# The wilds yard sits on the camp-to-ash corridor just outside the camp safe
# zone (attacks allowed) and ~17 m from the nearest hound pack (no aggro),
# where the camera can still centre the hero. The city fallback is the strip
# just north of the city safe zone (the camera clamps at the map edge there).
func _reach_attack_yard() -> bool:
	if link.map_id == MAP_WILDS:
		var yard := WILDS_YARD
		if _self_pos().distance_to(yard) <= 2.4:
			return true
		var route: Array[Vector2] = []
		var pos := _self_pos()
		if pos.x > -35.0:
			route = [Vector2(-27.0, -12.0), Vector2(-38.0, -6.0), yard]
		elif pos.x < -46.0:
			route = [Vector2(-46.0, 0.0), Vector2(-42.0, 0.0), yard]
		else:
			route = [yard]
		var status := await _walk_route(route, 20000)
		if status == "dead":
			_fail("died walking to wilds attack yard")
			return false
		if _self_pos().distance_to(yard) > 2.2:
			_fail("did not reach wilds attack yard: %s at %s" % [status, str(_self_pos())])
			return false
		return true
	var city_yard := CITY_YARD
	var city_route: Array[Vector2] = []
	if _self_pos().distance_to(city_yard) > 2.4:
		if _self_pos().y > 12.0:
			city_route = [Vector2(4.0, 24.0), city_yard]
		elif _self_pos().y > -25.0:
			city_route = [Vector2(3.0, 1.5), Vector2(6.0, 20.0), city_yard]
		else:
			city_route = [Vector2(0.0, -18.2), Vector2(3.0, 1.5), Vector2(6.0, 20.0), city_yard]
	if city_route.is_empty():
		return true
	var city_status := await _walk_route(city_route, 20000)
	if city_status == "dead":
		_fail("died walking to attack yard")
		return false
	if _self_pos().distance_to(city_yard) > 2.2:
		_fail("did not reach attack yard: %s at %s" % [city_status, str(_self_pos())])
		return false
	return true


func _travel_city_to_wilds() -> bool:
	var portal_route := await _walk_route([Vector2(-10.0, 8.0), Vector2(-42.8, 3.75), Vector2(-48.9, 2.55)], 32000,
		func() -> bool: return _portal_in_range("portal.city_to_wild"))
	if portal_route == "dead":
		_fail("died walking to city portal")
		return false
	if not await _wait_until(func() -> bool: return _portal_in_range("portal.city_to_wild"), 1500):
		_fail("city portal not in range: " + portal_route)
		return false
	_key_tap(KEY_E)
	if not await _wait_until(func() -> bool: return _ready_for_map(MAP_WILDS), 15000):
		_fail("portal did not reach wilds")
		return false
	if not _bind_stage():
		_fail("stage missing after wilds transfer")
		return false
	await _sleep_ms(250)
	return true


func _run_solo() -> void:
	_marker("solo_start")
	await _sleep_ms(500)
	await _capture("solo_city_start")
	_marker("portal_start")
	if not await _travel_city_to_wilds():
		return
	_marker("portal_end")
	if not await _reach_attack_yard():
		return
	await _sleep_ms(200)
	var directions: Array[Vector2] = [
		Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(-1, 1),
		Vector2(-1, 0), Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1),
	]
	_marker("directions_start")
	var results: Array = []
	for direction in directions:
		results.append(await _basic_attack(direction, 0.95))
	_marker("directions_end")
	_notch("directions", results)
	var missing_dirs := 0
	for result in results:
		if not bool((result as Dictionary).get("swing", false)):
			missing_dirs += 1
	if missing_dirs > 0:
		_fail("basic attack swing missing for %d directions" % missing_dirs)
	# Same eight facings with every attack VFX switched off.
	stage.call("set_combat_vfx_enabled", false)
	await _sleep_ms(250)
	_marker("vfx_off_start")
	for direction in directions:
		await _basic_attack(direction, 0.95)
	_marker("vfx_off_end")
	stage.call("set_combat_vfx_enabled", true)
	await _sleep_ms(250)
	_marker("combo_start")
	var combo_swings := await _combo_taps(4)
	_marker("combo_end")
	_notch("combo_swings", combo_swings)
	var feel: Dictionary = (stage.get("feel_stats") as Dictionary).duplicate(true)
	_notch("combo_actions", (feel.get("combo_actions", []) as Array).duplicate())
	_notch("feel", {"hitstop": feel.get("hitstop", 0), "trails": feel.get("trails", 0),
		"impacts": feel.get("impacts", 0), "afterimages": feel.get("afterimages", 0)})
	_notch("weapon_asset", _weapon_asset())
	await _capture("solo_combo_end")


func _run_weapons() -> void:
	_marker("weapons_start")
	await _sleep_ms(500)
	if not await _reach_attack_yard():
		return
	await _sleep_ms(200)
	_notch("weapon_asset", _weapon_asset())
	await _capture("weapon_idle")
	_marker("combo_start")
	var combo_swings := await _combo_taps(4)
	_marker("combo_end")
	_notch("combo_swings", combo_swings)
	var feel: Dictionary = (stage.get("feel_stats") as Dictionary).duplicate(true)
	_notch("combo_actions", (feel.get("combo_actions", []) as Array).duplicate())
	await _sleep_ms(350)
	_marker("skill_start")
	for skill_id: String in ["skill.half_moon", "skill.flame_wheel"]:
		var from := _events.size()
		if link.request_skill(skill_id):
			var swing := await _wait_event("skill_swing", from, self_id, "skill", skill_id, 2500)
			await _sleep_ms(int(1.15 * 1000.0))
			await _notch_swing_idle(1500)
			_notch("skill_" + skill_id.get_slice(".", 1), not swing.is_empty())
	_marker("skill_end")
	_notch("feel", {"hitstop": feel.get("hitstop", 0), "trails": feel.get("trails", 0)})
	await _capture("weapon_combo_end")


func _portal_in_range(portal_id: String) -> bool:
	var views: Variant = hud.get("portal_views")
	if views is Array:
		for view in views:
			if view is Dictionary and String((view as Dictionary).get("id", "")) == portal_id:
				return bool((view as Dictionary).get("in_range", false))
	return false


func _walk_route(points: Array[Vector2], timeout_ms: int, stop: Callable = Callable()) -> String:
	_stick_begin()
	var deadline := Time.get_ticks_msec() + timeout_ms
	var index := 0
	var resyncs := 0
	while index < points.size() and Time.get_ticks_msec() < deadline:
		await process_frame
		if _stick_index == -1 or int(hud.get("_stick_finger")) != _stick_index:
			resyncs += 1
			_stick_resync()
			if resyncs <= 3 or resyncs % 60 == 0:
				_debug_stick("resync#%d" % resyncs)
		if not _self_alive():
			_stick_end()
			return "dead"
		if _self_hp() * 100 <= _self_max_hp() * 60:
			await _heal_if_low(72)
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
				await _sleep_ms(200)
				return "arrived"
			index += 1
			continue
		_stick_to_world(diff)
	_stick_end()
	if stop.is_valid() and bool(stop.call()):
		return "stopped"
	_debug_stick("timeout")
	return "timeout"


# Drop any stale HUD touch state (leftover stick finger or pinch points) before
# starting a fresh stick gesture, so a missed release cannot wedge movement.
func _stick_resync() -> void:
	var finger := int(hud.get("_stick_finger"))
	if _stick_index != -1 and _stick_index != finger:
		_stick_end()
	elif _stick_index == finger and finger != -1:
		_push_touch(finger, false, _stick_last)
		_stick_index = -1
	if finger != -1:
		_push_touch(finger, false, _stick_center)
	var points: Variant = hud.get("_pinch_points")
	if points is Dictionary:
		for key in (points as Dictionary).keys():
			_push_touch(int(key), false, _stick_center)
	_stick_index = -1
	_stick_begin()


func _debug_stick(tag: String) -> void:
	print("DBG stick %s finger=%s script=%s pinch=%s alive=%s blocked=%s vec=%s pos=%s" % [
		tag, str(hud.get("_stick_finger")), str(_stick_index), str(hud.get("_pinch_active")),
		str(hud.get("self_alive")), str(hud.input_blocked()), str(hud.get("_stick_vector")),
		str(_self_pos())])


func _bag_entry_by_item(item_id: String) -> Dictionary:
	for entry_item in _self_growth().get("bag", []):
		if entry_item is Dictionary and String((entry_item as Dictionary).get("item", "")) == item_id:
			return entry_item as Dictionary
	return {}


func _heal_if_low(threshold_percent := 70) -> bool:
	if not _self_alive():
		return false
	var hp := _self_hp()
	var max_hp := _self_max_hp()
	if hp * 100 > max_hp * threshold_percent:
		return false
	var potion := _bag_entry_by_item("item.greater_potion")
	if potion.is_empty() or int(potion.get("count", 1)) <= 0:
		potion = _bag_entry_by_item("item.health_potion")
	if potion.is_empty() or int(potion.get("count", 1)) <= 0:
		return false
	link.request_use(String(potion.get("id", "")))
	await _sleep_ms(420)
	return true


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


func _group_fight(duration_ms: int) -> void:
	var from := _events.size()
	var skill_cursor := 0
	var next_skill_ms := Time.get_ticks_msec() + 1000
	var next_tap_ms := Time.get_ticks_msec() + 250
	_stick_begin()
	var deadline := Time.get_ticks_msec() + duration_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _self_alive():
			break
		if _self_hp() * 100 <= _self_max_hp() * 68:
			await _heal_if_low(75)
		var nearest := _nearest_monster()
		if nearest.is_empty():
			_stick_neutral()
			continue
		var target := Vector2(float(nearest.get("x", 0.0)), float(nearest.get("z", 0.0)))
		var diff := target - _self_pos()
		if diff.length() > 1.45:
			_stick_to_world(diff)
		else:
			_stick_neutral()
		var now := Time.get_ticks_msec()
		if now >= next_skill_ms:
			# Step up to a monster, cast one skill from the quickbar rotation,
			# then resume rhythmic attack taps.
			_stick_neutral()
			await _wait_until(func() -> bool: return int(_self_state().get("swing", 0)) == 0, 1400)
			var skill_id: String = SHOWCASE_SKILLS[skill_cursor % SHOWCASE_SKILLS.size()]
			var skill_from := _events.size()
			if link.request_skill(skill_id):
				var cast := await _wait_event("skill_swing", skill_from, self_id, "skill", skill_id, 1600)
				if not cast.is_empty():
					skill_cursor += 1
				await _sleep_ms(360)
			next_skill_ms = Time.get_ticks_msec() + 1400
			next_tap_ms = Time.get_ticks_msec() + 520
			continue
		if now >= next_tap_ms:
			_touch_serial += 1
			var index := _touch_serial
			_attack_press(index)
			await _sleep_ms(45)
			_attack_release(index)
			next_tap_ms = Time.get_ticks_msec() + 860
	_stick_end()
	await _notch_swing_idle(2000)
	await _sleep_ms(250)
	var swings := 0
	var hits := 0
	var skills: Array[String] = []
	for index in range(from, _events.size()):
		var event: Dictionary = _events[index]
		match String(event.get("kind", "")):
			"swing":
				if String(event.get("source", "")) == self_id:
					swings += 1
			"hit":
				if String(event.get("source", "")) == self_id:
					hits += 1
			"skill_swing":
				if String(event.get("source", "")) == self_id:
					skills.append(String(event.get("skill", "")))
	_notch("group", {"swings": swings, "hits": hits, "skills": skills})

func _run_wilds() -> void:
	await _sleep_ms(400)
	if not await _reach_attack_yard():
		return
	await _sleep_ms(200)
	_marker("pack_start")
	var pack_points: Array[Vector2] = [Vector2(-42.0, -1.5), Vector2(-31.5, -8.25), Vector2(-27.0, -8.5)]
	var pack_status := await _walk_route(pack_points, 18000,
		func() -> bool: return not _nearest_monster().is_empty() \
			and _self_pos().distance_to(Vector2(-27.0, -8.5)) <= 5.5)
	_notch("pack_walk", pack_status)
	await _capture("wilds_pack_arrived")
	_marker("group_start")
	await _group_fight(12000)
	_marker("group_end")
	await _capture("wilds_group_end")
	_notch("weapon_asset", _weapon_asset())
	var feel: Dictionary = (stage.get("feel_stats") as Dictionary).duplicate(true)
	_notch("feel", {"hitstop": feel.get("hitstop", 0), "trails": feel.get("trails", 0),
		"impacts": feel.get("impacts", 0), "afterimages": feel.get("afterimages", 0),
		"combo_actions": (feel.get("combo_actions", []) as Array).duplicate(),
		"skill_actions": (feel.get("skill_actions", []) as Array).duplicate()})
	_marker("return_start")
	await _heal_if_low(85)
	var back_points: Array[Vector2] = [Vector2(-27.0, -12.0), Vector2(-38.0, -6.0), WILDS_YARD]
	if _self_pos().x < -35.0:
		back_points = [Vector2(-38.0, -6.0), WILDS_YARD]
	var back := await _walk_route(back_points, 22000,
		func() -> bool: return _self_pos().distance_to(WILDS_YARD) <= 2.2)
	_notch("return_walk", back)
	await _sleep_ms(800)
	await _capture("wilds_return_yard")
	_marker("return_end")

func _run() -> void:
	if not await _enter_and_wait_world():
		return
	match phase:
		"solo":
			await _run_solo()
		"wilds":
			await _run_wilds()
		"weapons":
			await _run_weapons()
		_:
			_fail("unknown phase " + phase)
