extends SceneTree

# End-to-end Phase 8 realm/events/announcements probe driven through the normal
# account UI, online world scene and HUD. The harness runs two realm servers
# over one shared PostgreSQL database and coordinates live operations through
# receipt files:
#   * landing shows both realms and the selected realm's announcement notice;
#   * switching realms changes the API base and shows realm-scoped characters;
#   * entering the event realm receives the welcome bulletin (event chip and
#     announcement banner), auto-hunt kill XP is boosted while the event runs;
#   * a new urgent announcement is pushed live without a snapshot;
#   * stopping the event shows the end banner and restores base kill XP;
#   * SIGKILL/restart of the realm server reconnects and restores the bulletin
#     baseline from PostgreSQL.

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")
const MAP_ASHROAD := "map.nightfall_ashroad"
const WAIT_MS := 25000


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


var server_a_url := ""
var server_b_url := ""
var username := ""
var password := ""
var character_name := ""
var notice_a := ""
var notice_b := ""
var urgent_notice := ""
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
var _realm_by_base: Dictionary = {}


func _initialize() -> void:
	await process_frame
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--server-a-url="):
			server_a_url = option.trim_prefix("--server-a-url=")
		elif option.begins_with("--server-b-url="):
			server_b_url = option.trim_prefix("--server-b-url=")
		elif option.begins_with("--username="):
			username = option.trim_prefix("--username=")
		elif option.begins_with("--password="):
			password = option.trim_prefix("--password=")
		elif option.begins_with("--character="):
			character_name = option.trim_prefix("--character=")
		elif option.begins_with("--notice-a="):
			notice_a = option.trim_prefix("--notice-a=")
		elif option.begins_with("--notice-b="):
			notice_b = option.trim_prefix("--notice-b=")
		elif option.begins_with("--urgent-notice="):
			urgent_notice = option.trim_prefix("--urgent-notice=")
		elif option.begins_with("--dir="):
			report_dir = option.trim_prefix("--dir=")
		elif option.begins_with("--shots-dir="):
			shots_dir = option.trim_prefix("--shots-dir=")
		elif option.begins_with("--result="):
			result_path = option.trim_prefix("--result=")
	if server_a_url.is_empty() or server_b_url.is_empty() or report_dir.is_empty() or shots_dir.is_empty():
		_fail("missing --server-a-url, --server-b-url, --dir or --shots-dir")
		_finish()
		return
	sampler = FrameSampler.new()
	root.add_child(sampler)
	await _run()
	_finish()


func _finish() -> void:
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
		print("PASS phase8 smoke realms/events")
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


func _xp_events(from_index := 0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for index in range(from_index, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) == "xp" and String(event.get("source", "")) == self_id \
				and int(event.get("amount", 0)) > 0:
			result.append(event)
	return result


func _open_entry() -> bool:
	entry = REALM_ENTRY.instantiate() as RealmEntry
	root.add_child(entry)
	current_scene = entry
	await process_frame
	entry.server_url.text = server_a_url
	entry.username.text = username
	entry.password.text = password
	while entry._realm_loading:
		await process_frame
	if entry.client.api_base.trim_suffix("/") != server_a_url.trim_suffix("/"):
		entry.client.configure(server_a_url)
		entry._reset_catalog()
		entry._load_realm(true)
	elif entry.realms.size() != 2:
		entry._load_realm(true)
	return true


func _realm_button_for_base(base_url: String) -> Button:
	if entry == null or entry.realms.is_empty():
		return null
	var target := base_url.trim_suffix("/")
	for record: Variant in entry.realms:
		if not record is Dictionary:
			continue
		if String((record as Dictionary).get("api_base", "")).trim_suffix("/") != target:
			continue
		var id := String((record as Dictionary).get("id", ""))
		var button: Variant = entry.realm_buttons.get(id)
		if button is Button:
			return button as Button
	return null


func _realm_id_for_base(base_url: String) -> String:
	var target := base_url.trim_suffix("/")
	if _realm_by_base.has(target):
		return String(_realm_by_base[target])
	if entry == null or not is_instance_valid(entry):
		return ""
	for record: Variant in entry.realms:
		if record is Dictionary and String((record as Dictionary).get("api_base", "")).trim_suffix("/") == target:
			var id := String((record as Dictionary).get("id", ""))
			_realm_by_base[target] = id
			return id
	return ""


func _realm_name(realm_id: String) -> String:
	if entry == null:
		return ""
	var record: Dictionary = entry._find_realm(realm_id)
	return String(record.get("display_name", ""))


func _select_realm_button(base_url: String) -> bool:
	var button := _realm_button_for_base(base_url)
	if button == null:
		_fail("realm button not found for " + base_url)
		return false
	button.pressed.emit()
	return true


func _wait_selected_realm(base_url: String, notice: String, detail: String) -> bool:
	var id := _realm_id_for_base(base_url)
	var normalized := base_url.trim_suffix("/")
	var display_name := _realm_name(id)
	return await _wait(func() -> bool:
		return entry.selected_realm_id == id and entry.client.api_base.trim_suffix("/") == normalized \
			and entry.server_url.text.trim_suffix("/") == normalized and not entry.busy \
			and entry.current_realm.get("display_name", "") == display_name \
			and entry.realm_label.text.contains(display_name) \
			and entry.realm_notice.visible and entry.realm_notice.text.contains(notice)
	, detail, 8000)


func _has_character() -> bool:
	if entry == null or entry.busy:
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


func _hud_bulletin() -> Dictionary:
	if hud == null:
		return {}
	var value: Variant = hud.get("bulletin")
	return value if value is Dictionary else {}


func _bulletin_announcements() -> Array:
	var raw: Variant = _hud_bulletin().get("announcements", [])
	return raw if raw is Array else []


func _announcement_texts() -> Array[String]:
	var texts: Array[String] = []
	for item: Variant in _bulletin_announcements():
		if item is Dictionary:
			texts.append(String((item as Dictionary).get("text", "")))
	return texts


func _event_views() -> Array:
	var raw: Variant = hud.get("event_views")
	return raw if raw is Array else []


func _banner_has(fragment: String) -> bool:
	var banners: Variant = hud.get("_banners")
	if not banners is Array:
		return false
	for item in banners:
		if item is Dictionary and String((item as Dictionary).get("text", "")).contains(fragment):
			return true
	return false


func _self_state() -> Dictionary:
	return link.combat_players.get(self_id, {})


func _self_growth() -> Dictionary:
	var growth: Variant = _self_state().get("growth", {})
	return growth if growth is Dictionary else {}


func _self_pos() -> Vector2:
	return link.positions.get(self_id, Vector2.INF)


func _push_touch(index: int, pressed: bool, position: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	event.position = position
	root.push_input(event, true)


func _tap_rect(rect: Rect2) -> void:
	_touch_serial += 1
	var index := _touch_serial
	_push_touch(index, true, rect.get_center())
	_push_touch(index, false, rect.get_center())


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
		"realm_id": link.realm_id,
		"map_id": link.map_id,
		"instance_id": link.instance_id,
		"instance_slot": link.instance_slot,
		"position": [_self_pos().x, _self_pos().y],
		"level": int(_self_growth().get("level", 0)),
		"xp": int(_self_growth().get("xp", 0)),
		"auto_active": link.auto_active,
		"bulletin": _hud_bulletin().duplicate(true),
		"announcement_texts": _announcement_texts(),
		"event_views": _event_views().duplicate(true),
		"hud": {
			"map_name": String(hud.get("map_name")),
			"event_views": _event_views().size(),
			"banner_texts": _banner_texts(),
			"auto_active": bool(hud.get("auto_active")),
		},
	}
	for key in extra:
		receipt[key] = extra[key]
	return receipt


func _banner_texts() -> Array[String]:
	var texts: Array[String] = []
	var banners: Variant = hud.get("_banners")
	if banners is Array:
		for item in banners:
			if item is Dictionary:
				texts.append(String((item as Dictionary).get("text", "")))
	return texts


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


func _wait_live_bulletin() -> bool:
	return await _wait(func() -> bool:
		return _hud_bulletin().has("announcements") and not _event_views().is_empty() \
			and _announcement_texts().has(notice_a)
	, "live bulletin with announcement and event did not arrive", 12000)


func _enter_world() -> bool:
	if not await _open_entry():
		return false
	if not await _wait_catalog():
		return false
	_check(entry.realm_row.visible, "multi-realm selector row not visible with two realms")
	_check(entry.realm_buttons.size() == 2, "realm button count mismatch: %d" % entry.realm_buttons.size())
	var id_a := _realm_id_for_base(server_a_url)
	var id_b := _realm_id_for_base(server_b_url)
	if not _check(not id_a.is_empty() and not id_b.is_empty() and id_a != id_b,
			"catalog did not expose both realm API bases: %s" % str(entry.realms)):
		return false
	_check(entry.selected_realm_id == id_a, "realm A was not selected initially: " + entry.selected_realm_id)
	_check(entry.realm_notice.visible and entry.realm_notice.text.contains(notice_a),
		"realm A landing notice missing: " + entry.realm_notice.text)
	_check((entry.realm_buttons[id_b] as Button).size.x > 0.0, "realm selector buttons not laid out")

	# Switch to realm B: client base URL, header, and notice follow the catalog.
	await _capture("01_realm_select")
	if not _select_realm_button(server_b_url):
		return false
	if not await _wait_selected_realm(server_b_url, notice_b, "switching to realm B did not update selection/notice"):
		return false
	_check(entry.realm_notice.text.begins_with("公告 · "), "normal announcement prefix missing: " + entry.realm_notice.text)
	await _capture("02_realm_switch_notice")

	# Switch back to A, register the global account and create realm A's character.
	if not _select_realm_button(server_a_url):
		return false
	if not await _wait_selected_realm(server_a_url, notice_a, "switching back to realm A failed"):
		return false
	entry.username.text = username
	entry.password.text = password
	entry.register_button.pressed.emit()
	if not await _wait(func() -> bool: return not entry.busy and entry.character_panel.visible,
			"registration did not open character panel: " + entry.message_label.text, 15000):
		return false
	entry.character_name_input.text = character_name
	entry.create_button.pressed.emit()
	if not await _wait(_has_character, "character creation failed: " + entry.message_label.text, 10000):
		return false
	_check(entry.selected_character == String(entry.characters[0].get("id", "")), "new character was not selected")

	# While logged in, switch to B: the character list is realm-scoped and empty.
	if not _select_realm_button(server_b_url):
		return false
	if not await _wait(func() -> bool:
		return entry.selected_realm_id == id_b and entry.client.api_base.trim_suffix("/") == server_b_url.trim_suffix("/") \
			and not entry.busy and entry.characters.is_empty() and entry.selected_character.is_empty() \
			and entry.enter_button.disabled and entry.character_list.get_child_count() == 1 \
			and entry.realm_notice.text.contains(notice_b)
	, "realm B should show an empty character list for the shared account", 10000):
		return false
	await _capture("03_cross_realm_characters")

	# Back to A: the created character is listed and can enter.
	if not _select_realm_button(server_a_url):
		return false
	if not await _wait_selected_realm(server_a_url, notice_a, "returning to realm A with a session failed"):
		return false
	if not await _wait(_has_character, "realm A character missing after returning", 8000):
		return false
	if entry.selected_character.is_empty():
		_select_character_button(character_name)
	await process_frame
	entry.enter_button.pressed.emit()
	if not await _wait(func() -> bool:
		var node := root.get_node_or_null("OnlineWorld")
		return node is OnlineWorld
	, "enter did not open the online world: " + entry.message_label.text):
		return false
	world = root.get_node_or_null("OnlineWorld") as OnlineWorld
	link = world.connection
	link.snapshot_received.connect(_on_snapshot_events)
	if not await _wait(func() -> bool: return _ready_for_map(MAP_ASHROAD), "world did not become ready", 25000):
		_fail("state=%d map=%s reject=%s" % [link.state, link.map_id, link.rejection_code])
		return false
	if not _bind_stage():
		_fail("stage or HUD missing after world entry")
		return false
	return true


func _wait_catalog() -> bool:
	return await _wait(func() -> bool:
		return entry != null and not entry.busy and entry.realms.size() == 2 \
			and entry.realm_buttons.size() == 2 and entry.realm_row.visible \
			and entry.realm_notice.visible and entry.realm_notice.text.contains(notice_a)
	, "realm catalog did not load two realms and the realm A notice", 8000)


func _run() -> void:
	if not await _enter_world():
		return
	await process_frame
	await process_frame
	sampler.enabled = true
	_check(link.realm_id == _realm_id_for_base(server_a_url), "world realm mismatch: " + link.realm_id)
	_check(link.map_id == MAP_ASHROAD, "world map mismatch: " + link.map_id)
	_check(String(hud.get("map_name")) == "灰烬古道", "HUD map label mismatch: " + String(hud.get("map_name")))
	if not await _wait_live_bulletin():
		return
	var active_view: Dictionary = _event_views()[0]
	_check(String(active_view.get("id", "")) == "event.ash_tide", "wrong active event: " + str(active_view))
	_check(int(active_view.get("xp_bonus_percent", 0)) == 50, "event bonus percent mismatch: " + str(active_view))
	_check(float(active_view.get("remaining_s", 0.0)) > 0.0, "event remaining time not positive: " + str(active_view))
	_check(_announcement_texts().has(notice_a), "welcome bulletin missing realm A announcement")
	_check(_banner_has(notice_a), "announcement banner was not presented on entry: " + str(_banner_texts()))
	await _capture("04_world_event_banner")
	var entered := _receipt({"active_event": active_view.duplicate(true), "banner_texts": _banner_texts()})
	_write("entered_world", entered)
	notes["entered"] = entered

	# Auto hunt: the first monster kill while the event is active must use the
	# boosted XP amount (base 25/60 for Ashroad monsters, +50% -> 37/90).
	var rects: Dictionary = hud.layout_rects()
	_tap_rect(rects["auto"])
	if not await _wait(func() -> bool: return link.auto_active and bool(hud.get("auto_active")), "auto hunt did not start", 4000):
		return
	if not await _wait(func() -> bool: return not _xp_events().is_empty(), "no kill XP event arrived during auto hunt", 30000):
		return
	var first_xp: Dictionary = _xp_events()[0]
	var first_amount := int(first_xp.get("amount", 0))
	_check(first_amount in [37, 90], "event active kill XP was not boosted: %d" % first_amount)
	await _capture("05_event_hunt_bonus")
	var active_amounts: Array[int] = []
	for event in _xp_events():
		active_amounts.append(int(event.get("amount", 0)))
	var active_receipt := _receipt({
		"first_xp_amount": first_amount,
		"active_xp_amounts": active_amounts,
		"active_event": _event_views().duplicate(true),
	})
	_write("event_active", active_receipt)
	notes["event_active"] = active_receipt

	# Harness publishes an urgent announcement; the client must receive it via
	# the bulletin push without disconnecting or losing the active event.
	if not await _wait(func() -> bool:
		return _announcement_texts().has(urgent_notice) and _banner_has("紧急公告 · ")
	, "urgent announcement push did not present a banner", 12000):
		return
	await _capture("06_urgent_announcement")
	var urgent_receipt := _receipt({
		"urgent_text": urgent_notice, "banner_texts": _banner_texts(),
		"announcement_texts": _announcement_texts(),
		"active_event": _event_views().duplicate(true),
	})
	_write("urgent_received", urgent_receipt)
	notes["urgent"] = urgent_receipt

	# Harness stops the event. The end banner appears and the next kill XP
	# returns to the authored base amount.
	if not await _wait(func() -> bool:
		return _banner_has("活动结束 · ") and _event_views().is_empty()
	, "event end banner or chip removal did not arrive", 12000):
		return
	var active_end_index := _events.size()
	await _capture("07_event_ended")
	var ended_receipt := _receipt({"banner_texts": _banner_texts()})
	_write("event_ended", ended_receipt)
	if not await _wait(func() -> bool: return not _xp_events(active_end_index).is_empty(),
			"no unboosted kill XP arrived after the event ended", 30000):
		return
	var stopped_xp: Dictionary = _xp_events(active_end_index)[0]
	var stopped_amount := int(stopped_xp.get("amount", 0))
	_check(stopped_amount in [25, 60], "post-event kill XP remained boosted: %d" % stopped_amount)
	await _capture("08_after_stop_hunt")
	if link.auto_active:
		_tap_rect(hud.layout_rects()["auto"])
		await _wait(func() -> bool: return not link.auto_active, "auto hunt did not stop", 3000)
	var stopped_receipt := _receipt({
		"stopped_xp_amount": stopped_amount,
		"post_stop_xp_amounts": _xp_events(active_end_index).map(func(event: Dictionary) -> int:
			return int(event.get("amount", 0))),
		"banner_texts": _banner_texts(),
	})
	_write("event_stopped", stopped_receipt)
	notes["stopped"] = stopped_receipt

	# Harness SIGKILLs and restarts realm A's server. The client reconnects and
	# receives the persistent announcement bulletin with no active events.
	var old_instance := link.instance_id
	if not await _wait(func() -> bool: return link.state != WorldConnection.State.ONLINE,
			"server restart did not disconnect the client", 15000):
		return
	var recovery_start := Time.get_ticks_msec()
	if not await _wait(func() -> bool:
		return _ready_for_map(MAP_ASHROAD) and link.instance_id != old_instance
	, "client did not reconnect after server restart", 30000):
		return
	var recovery_ms := Time.get_ticks_msec() - recovery_start
	if not _bind_stage():
		_fail("stage missing after reconnect")
		return
	await process_frame
	await process_frame
	if not await _wait(func() -> bool:
		return _event_views().is_empty() and _announcement_texts().has(urgent_notice) \
			and _announcement_texts().has(notice_a) and _announcement_texts().size() == 2
	, "reconnect baseline did not restore the two announcements: " + str(_announcement_texts()), 10000):
		return
	_check(_banner_has("紧急公告 · "), "reconnect baseline did not present newest announcement banner")
	_check(link.realm_id == _realm_id_for_base(server_a_url), "reconnect changed realm: " + link.realm_id)
	await _capture("09_reconnected_baseline")
	var reconnected := _receipt({
		"recovery_ms": recovery_ms, "old_instance": old_instance, "instance_id": link.instance_id,
		"banner_texts": _banner_texts(),
	})
	_write("reconnected", reconnected)
	notes["reconnected"] = reconnected
	notes["frame_time"] = _frame_summary()
	sampler.enabled = false
