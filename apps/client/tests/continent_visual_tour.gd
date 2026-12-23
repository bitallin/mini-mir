extends SceneTree

# Renders one real First Continent gameplay viewpoint through the normal
# account login UI and OnlineWorld stage. The harness seeds a test character on
# a mapped fixture location; everything on screen (map GLB, style lighting,
# minimap, NPCs, portals, monsters, bosses, telegraph rings and HUD) comes from
# the live Go server and published client assets.

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")
const WAIT_MS := 20000


class FrameSampler extends Node:
	var enabled := false
	var samples: Array[float] = []
	var limit := 6000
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
var expect_map := ""
var expect_style := ""
var shot_dir := ""
var shot_name := ""
var result_path := ""
var sample_ms := 1600
var wait_boss := ""
var min_attack_count := 0
var require_telegraph := false

var entry: RealmEntry
var world: OnlineWorld
var link: WorldConnection
var stage: Node3D
var hud: Control
var self_id := ""
var sampler: FrameSampler
var errors: Array[String] = []
var notes: Dictionary = {}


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
		elif option.begins_with("--expect-map="):
			expect_map = option.trim_prefix("--expect-map=")
		elif option.begins_with("--expect-style="):
			expect_style = option.trim_prefix("--expect-style=")
		elif option.begins_with("--shot-dir="):
			shot_dir = option.trim_prefix("--shot-dir=")
		elif option.begins_with("--shot-name="):
			shot_name = option.trim_prefix("--shot-name=")
		elif option.begins_with("--result="):
			result_path = option.trim_prefix("--result=")
		elif option.begins_with("--sample-ms="):
			sample_ms = int(option.trim_prefix("--sample-ms="))
		elif option.begins_with("--wait-boss="):
			wait_boss = option.trim_prefix("--wait-boss=")
		elif option.begins_with("--min-attack-count="):
			min_attack_count = int(option.trim_prefix("--min-attack-count="))
		elif option.begins_with("--require-telegraph="):
			require_telegraph = option.trim_prefix("--require-telegraph=") == "1"
	if server_url.is_empty() or username.is_empty() or shot_dir.is_empty() or shot_name.is_empty():
		_fail("missing required arguments")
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
		print("PASS continent visual tour ", shot_name)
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


func _login_and_enter() -> bool:
	entry = REALM_ENTRY.instantiate() as RealmEntry
	root.add_child(entry)
	current_scene = entry
	await process_frame
	entry.server_url.text = server_url
	entry.username.text = username
	entry.password.text = password
	entry.login_button.pressed.emit()
	if not await _wait(func() -> bool:
		return not entry.busy and (entry.character_panel.visible or not entry.message_label.text.is_empty())
	, "login did not finish", 15000):
		return false
	if not entry.character_panel.visible:
		_fail("login failed: " + entry.message_label.text)
		return false
	var found := false
	for item in entry.characters:
		if item is Dictionary and String(item.get("name", "")) == character_name:
			found = true
	if not found:
		_fail("fixture character not listed: " + character_name)
		return false
	_select_character_button(character_name)
	await process_frame
	entry.enter_button.pressed.emit()
	if not await _wait(func() -> bool:
		var node := root.get_node_or_null("OnlineWorld")
		return node is OnlineWorld
	, "entry did not open OnlineWorld", 15000):
		return false
	world = root.get_node_or_null("OnlineWorld") as OnlineWorld
	link = world.connection
	if not await _wait(func() -> bool: return _ready_for_map(expect_map), "stage did not become ready", 25000):
		_fail("stage timeout map=%s state=%d reject=%s" % [link.map_id, link.state, link.rejection_code])
		return false
	var active := world.combat_stage()
	if active == null:
		_fail("combat stage missing")
		return false
	stage = active
	hud = active.get("hud") as Control
	self_id = link.self_id
	return true


func _telegraph_target() -> Dictionary:
	if wait_boss.is_empty():
		return {}
	for monster in link.monsters.values():
		if monster is Dictionary and String((monster as Dictionary).get("template", "")) == wait_boss:
			var m := monster as Dictionary
			if int(m.get("warning", 0)) > 0 and int(m.get("warning_total", 0)) > 0:
				if min_attack_count > 0 and int(m.get("attack_count", 0)) < min_attack_count:
					continue
				return m
	return {}


func _capture() -> bool:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null:
		_fail("no viewport image")
		return false
	var path := shot_dir.path_join(shot_name + ".png")
	DirAccess.make_dir_recursive_absolute(shot_dir)
	if image.save_png(path) != OK:
		_fail("could not save " + path)
		return false
	notes["shot"] = path
	notes["image_size"] = [image.get_width(), image.get_height()]
	return true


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
	summary["buffer_memory_bytes"] = int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED))
	return summary


func _run() -> void:
	if not await _login_and_enter():
		return
	await process_frame
	await process_frame
	await process_frame
	_check(link.map_id == expect_map, "map mismatch: %s != %s" % [link.map_id, expect_map])
	_check(int(link.positions.get(self_id, Vector2.ZERO).x) != -999, "self position missing")
	if expect_style != "":
		_check(String(stage.get("style").get("id", "")) == expect_style,
			"style mismatch: %s != %s" % [String(stage.get("style").get("id", "")), expect_style])
	_check(hud.get("minimap") != null, "minimap texture missing")
	_check(not String(hud.get("map_name")).is_empty(), "HUD map name missing")
	notes["map_id"] = link.map_id
	notes["map_name"] = String(hud.get("map_name"))
	notes["style_id"] = String(stage.get("style").get("id", ""))
	notes["has_minimap"] = hud.get("minimap") != null
	notes["portals"] = (stage.get("_portal_defs") as Dictionary).keys()
	notes["portal_nodes"] = (stage.get("_portal_nodes") as Dictionary).keys()
	notes["portal_labels"] = (hud.get("portal_views") as Array).duplicate(true) if hud.get("portal_views") is Array else []
	notes["npcs"] = (hud.get("npc_views") as Array).duplicate(true) if hud.get("npc_views") is Array else []
	notes["self_growth"] = (link.combat_players.get(self_id, {}) as Dictionary).get("growth", {})
	notes["monster_entry_count"] = (stage.get("monsters") as Dictionary).size() if stage.get("monsters") is Dictionary else 0

	# Remove any HUD overlays that are not relevant? Keep the real HUD visible
	# as shipped; screenshots are gameplay evidence.
	sampler.enabled = true
	if not wait_boss.is_empty():
		var deadline := Time.get_ticks_msec() + 18000
		var telegraph: Dictionary = {}
		while Time.get_ticks_msec() < deadline:
			telegraph = _telegraph_target()
			if not telegraph.is_empty():
				break
			await process_frame
		if telegraph.is_empty():
			if require_telegraph:
				_fail("telegraph for %s never appeared (min attack count %d)" % [wait_boss, min_attack_count])
		else:
			for _i in 2:
				await process_frame
			await _capture()
			notes["telegraph"] = {
				"id": String(telegraph.get("id", "")),
				"template": String(telegraph.get("template", "")),
				"state": String(telegraph.get("state", "")),
				"shape": String(telegraph.get("shape", "")),
				"radius_m": float(telegraph.get("radius_m", 0.0)),
				"attack_count": int(telegraph.get("attack_count", 0)),
				"warning": int(telegraph.get("warning", 0)),
				"warning_total": int(telegraph.get("warning_total", 0)),
				"ring_material_present": _telegraph_material_present(),
			}
	else:
		var deadline := Time.get_ticks_msec() + sample_ms
		while Time.get_ticks_msec() < deadline:
			await process_frame
		await _capture()
	sampler.enabled = false
	notes["frames"] = _frame_summary()
	notes["monsters"] = []
	for monster in link.monsters.values():
		if monster is Dictionary:
			var m := monster as Dictionary
			notes["monsters"].append({
				"id": String(m.get("id", "")), "template": String(m.get("template", "")),
				"hp": int(m.get("hp", 0)), "max_hp": int(m.get("max_hp", 0)),
				"state": String(m.get("state", "")),
			})


func _telegraph_material_present() -> bool:
	var entries: Variant = stage.get("monsters")
	if not entries is Dictionary:
		return false
	for entry_node in (entries as Dictionary).values():
		if not entry_node is Dictionary:
			continue
		var record := entry_node as Dictionary
		var ring: Variant = record.get("telegraph_ring")
		if ring is MeshInstance3D and (ring as MeshInstance3D).visible:
			var ring_mat: Variant = record.get("telegraph_ring_mat")
			if ring_mat is ShaderMaterial:
				return true
		var cone: Variant = record.get("telegraph")
		if cone is MeshInstance3D and (cone as MeshInstance3D).visible:
			var cone_mat: Variant = record.get("telegraph_mat")
			if cone_mat is ShaderMaterial:
				return true
	return false
