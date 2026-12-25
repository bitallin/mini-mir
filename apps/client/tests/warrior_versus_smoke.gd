extends SceneTree

# Real two-client warrior battlefield check against the live Go server:
#   scout  joins the wilds at camp, moves once so the server checkpoints the
#          shared map state (used by the harness to locate the roaming boss).
#   boss   two clients (male + female) meet at the field boss, verify both
#          rigs in the real rendered stage, capture the boss telegraph, use
#          野蛮冲撞 to interrupt it, then burst the boss through enrage to death.
#   pvp    two clients (male + female) toggle 纷争 mode, trade a free-PK hit,
#          accept a duel, fight through combo/hit/death and verify respawn.

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")
const WAIT_MS := 20000
const BOSS_TEMPLATE := "monster.ash_hound_alpha"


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
var role := ""
var expect_body := "male"
var expect_asset := "asset.waywatcher"
var report_dir := ""
var shots_dir := ""
var result_path := ""
var shot_prefix := ""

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
var _move_actions: Array[String] = []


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
		elif option.begins_with("--role="):
			role = option.trim_prefix("--role=")
		elif option.begins_with("--expect-body="):
			expect_body = option.trim_prefix("--expect-body=")
		elif option.begins_with("--expect-asset="):
			expect_asset = option.trim_prefix("--expect-asset=")
		elif option.begins_with("--dir="):
			report_dir = option.trim_prefix("--dir=")
		elif option.begins_with("--shots-dir="):
			shots_dir = option.trim_prefix("--shots-dir=")
		elif option.begins_with("--result="):
			result_path = option.trim_prefix("--result=")
		elif option.begins_with("--shot-prefix="):
			shot_prefix = option.trim_prefix("--shot-prefix=")
	if server_url.is_empty() or username.is_empty() or role.is_empty():
		_fail("missing required arguments")
		_finish()
		return
	DirAccess.make_dir_recursive_absolute(shots_dir)
	sampler = FrameSampler.new()
	root.add_child(sampler)
	await _run()
	_finish()


func _finish() -> void:
	_stop_move()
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
	if errors.is_empty():
		print("PASS warrior versus smoke " + role)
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


func _ready_for_map(map_id: String) -> bool:
	if world == null or link == null:
		return false
	var active := world.combat_stage()
	if active == null or link.state != WorldConnection.State.ONLINE:
		return false
	if link.map_id != map_id or String(active.get("map_id")) != map_id:
		return false
	var active_hud: Variant = active.get("hud")
	var active_players: Variant = active.get("players")
	return bool(active.get("online")) and active_hud != null and active_players is Dictionary \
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
	var listed_body := ""
	for item in entry.characters:
		if item is Dictionary and String(item.get("name", "")) == character_name:
			found = true
			listed_body = String((item as Dictionary).get("body", "male"))
	if not found:
		_fail("fixture character not listed: " + character_name)
		return false
	_check(listed_body == expect_body,
		"character list body mismatch: %s != %s" % [listed_body, expect_body])
	_select_character_button(character_name)
	await process_frame
	for child in entry.character_list.get_children():
		if child is Button and (child as Button).button_pressed:
			var expected_tag := "女" if expect_body == "female" else "男"
			_check(expected_tag in (child as Button).text,
				"character list label missing body tag: " + (child as Button).text)
	await process_frame
	entry.enter_button.pressed.emit()
	if not await _wait(func() -> bool:
		var node := root.get_node_or_null("OnlineWorld")
		return node is OnlineWorld
	, "entry did not open OnlineWorld", 15000):
		return false
	world = root.get_node_or_null("OnlineWorld") as OnlineWorld
	link = world.connection
	link.snapshot_received.connect(_on_snapshot_events)
	if not await _wait(func() -> bool: return _ready_for_map("map.embermoon_wilds"), "wilds stage did not become ready", 25000):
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


func _pick(event: Dictionary, keys: Array) -> Dictionary:
	var out := {}
	if event.is_empty():
		return out
	for key in keys:
		out[String(key)] = event.get(key)
	return out


func _wait_event(kind: String, from_index: int, source := "", target := "", extra_key := "",
		extra_value: Variant = null, timeout_ms := 4000) -> Dictionary:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		var found := _find_event(kind, from_index, source, target, extra_key, extra_value)
		if not found.is_empty():
			return found
		await process_frame
	return _find_event(kind, from_index, source, target, extra_key, extra_value)


func _capture(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null:
		_fail("no viewport image for " + name)
		return
	var path := shots_dir.path_join(shot_prefix + name + ".png")
	if image.save_png(path) != OK:
		_fail("could not save " + path)
		return
	if not notes.has("shots"):
		notes["shots"] = []
	(notes["shots"] as Array).append(shot_prefix + name)


func _self_state() -> Dictionary:
	var state: Variant = link.combat_players.get(self_id, {})
	return state if state is Dictionary else {}


func _self_pos() -> Vector2:
	var pos: Variant = link.positions.get(self_id, Vector2.INF)
	return pos if pos is Vector2 else Vector2.INF


func _self_alive() -> bool:
	return bool(_self_state().get("alive", false))


func _screen_dir(world_dir: Vector2) -> Vector2:
	var azimuth := float(stage.get("_azimuth")) if stage != null else deg_to_rad(35.0)
	return Vector2(cos(azimuth) * world_dir.x - sin(azimuth) * world_dir.y,
		sin(azimuth) * world_dir.x + cos(azimuth) * world_dir.y)


func _stop_move() -> void:
	for action in _move_actions:
		Input.action_release(action)
	_move_actions.clear()


func _move_world(world_dir: Vector2) -> void:
	_stop_move()
	if world_dir.length_squared() < 1e-8:
		return
	var screen := _screen_dir(world_dir.normalized())
	if screen.x > 0.28:
		Input.action_press("move_right")
		_move_actions.append("move_right")
	elif screen.x < -0.28:
		Input.action_press("move_left")
		_move_actions.append("move_left")
	if screen.y > 0.28:
		Input.action_press("move_down")
		_move_actions.append("move_down")
	elif screen.y < -0.28:
		Input.action_press("move_up")
		_move_actions.append("move_up")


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
	var average := total / float(samples.size())
	return {
		"count": samples.size(),
		"p50_ms": snappedf(_percentile(samples, 0.5) * 1000.0, 0.01),
		"p95_ms": snappedf(_percentile(samples, 0.95) * 1000.0, 0.01),
		"p99_ms": snappedf(_percentile(samples, 0.99) * 1000.0, 0.01),
		"max_ms": snappedf(float(samples.max()) * 1000.0, 0.01),
		"avg_ms": snappedf(average * 1000.0, 0.01),
		"avg_fps": snappedf(1.0 / maxf(average, 0.0001), 0.1),
		"peak_draw_calls": sampler.peak_draw_calls,
		"peak_primitives": sampler.peak_primitives,
		"peak_objects": sampler.peak_objects,
	}


func _feel() -> Dictionary:
	var stats: Variant = stage.get("feel_stats")
	return (stats as Dictionary).duplicate(true) if stats is Dictionary else {}


func _run() -> void:
	if not await _login_and_enter():
		return
	sampler.enabled = true
	if role == "scout":
		await _run_scout()
	elif role == "boss":
		await _run_boss()
	elif role == "pvp":
		await _run_pvp()
	else:
		_fail("unknown role: " + role)


func _run_scout() -> void:
	notes["map_id"] = link.map_id
	var start := _self_pos()
	_move_world(Vector2(1, 0))
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if _self_pos().distance_to(start) > 0.35:
			break
	_stop_move()
	await _sleep_ms(1300)
	var moved := _self_pos().distance_to(start)
	notes["moved_m"] = snappedf(moved, 0.01)
	_check(moved > 0.2, "scout did not move: %.2f" % moved)
	var checkpoint: Variant = link.checkpoint
	notes["checkpoint"] = checkpoint if checkpoint is Dictionary else {}
	_check(checkpoint is Dictionary and int((checkpoint as Dictionary).get("revision", 0)) > 0,
		"scout did not observe a committed checkpoint")
	notes["server_tick"] = link.server_tick
	notes["frames"] = _frame_summary()


func _actor_info(id: String) -> Dictionary:
	if stage == null:
		return {}
	var players: Variant = stage.get("players")
	if not players is Dictionary or not (players as Dictionary).has(id):
		return {}
	var entry_info: Variant = (players as Dictionary)[id]
	if not entry_info is Dictionary:
		return {}
	var actor: Variant = (entry_info as Dictionary).get("actor")
	if actor == null or not is_instance_valid(actor):
		return {}
	return {
		"asset_id": String((entry_info as Dictionary).get("asset_id", "")),
		"body": String((entry_info as Dictionary).get("body", "")),
		"has_combat_idle": bool(actor.call("has_action", "combat_idle")),
		"has_run": bool(actor.call("has_action", "run")),
		"has_revive": bool(actor.call("has_action", "revive")),
		"height_m": float((actor as Node3D).get("height_m")),
		"current_action": String((actor as Node3D).get("current_action")),
	}


func _wait_two_players(expected_peer_asset: String, expected_peer_body: String) -> String:
	if not await _wait(func() -> bool:
		if link.positions.size() < 2:
			return false
		var self_actor := _actor_info(self_id)
		return not self_actor.is_empty() and bool(self_actor.get("has_combat_idle", false))
	, "self actor did not spawn", 8000):
		return ""
	var peer_id := ""
	for id: Variant in link.positions.keys():
		if String(id) != self_id:
			peer_id = String(id)
			break
	if peer_id.is_empty():
		_fail("peer id missing")
		return ""
	if not await _wait(func() -> bool:
		var peer_actor := _actor_info(peer_id)
		return not peer_actor.is_empty() and bool(peer_actor.get("has_combat_idle", false))
	, "peer actor did not spawn", 10000):
		return ""
	var self_actor := _actor_info(self_id)
	var peer_actor := _actor_info(peer_id)
	_check(String(self_actor.get("asset_id", "")) == expect_asset,
		"self asset mismatch: %s != %s" % [self_actor.get("asset_id"), expect_asset])
	_check(String(self_actor.get("body", "")) == expect_body,
		"self body mismatch: %s != %s" % [self_actor.get("body"), expect_body])
	_check(String(peer_actor.get("asset_id", "")) == expected_peer_asset,
		"peer asset mismatch: %s != %s" % [peer_actor.get("asset_id"), expected_peer_asset])
	_check(String(peer_actor.get("body", "")) == expected_peer_body,
		"peer body mismatch: %s != %s" % [peer_actor.get("body"), expected_peer_body])
	_check(bool(self_actor.get("has_combat_idle")) and bool(self_actor.get("has_run"))
		and bool(self_actor.get("has_revive")), "self actor lacks locomotion clips")
	var growth: Variant = _self_state().get("growth", {})
	if growth is Dictionary:
		_check(String((growth as Dictionary).get("body", "")) == expect_body, "growth body mismatch")
	notes["self_actor"] = self_actor
	notes["peer_actor"] = peer_actor
	notes["peer_id"] = peer_id
	return peer_id


func _boss() -> Dictionary:
	for monster in link.monsters.values():
		if monster is Dictionary and String((monster as Dictionary).get("template", "")) == BOSS_TEMPLATE:
			return monster as Dictionary
	return {}


func _skill_cds() -> Dictionary:
	var raw: Variant = _self_state().get("skill_cds", {})
	return raw if raw is Dictionary else {}


func _move_to(point: Vector2, stop_distance: float, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if not _self_alive():
			_stop_move()
			return false
		var diff := point - _self_pos()
		if diff.length() <= stop_distance:
			_stop_move()
			return true
		_move_world(diff)
		await process_frame
	_stop_move()
	return false


func _run_boss() -> void:
	var expected_peer_asset := "asset.waywatcher_female" if expect_body == "male" else "asset.waywatcher"
	var expected_peer_body := "female" if expect_body == "male" else "male"
	var peer_id := await _wait_two_players(expected_peer_asset, expected_peer_body)
	if peer_id.is_empty():
		return
	if not await _wait(func() -> bool: return not _boss().is_empty(), "boss not visible from fixture", 8000):
		return
	var boss := _boss()
	var boss_id := String(boss.get("id", ""))
	notes["boss"] = {
		"id": boss_id, "template": BOSS_TEMPLATE, "max_hp": int(boss.get("max_hp", 0)),
		"initial_hp": int(boss.get("hp", 0)),
		"start_position": [float(boss.get("x", 0.0)), float(boss.get("z", 0.0))],
	}
	_check(not boss_id.is_empty() and int(boss.get("max_hp", 0)) > 0, "boss identity missing")
	# Each client keeps its own bearing around the boss so the duo flanks
	# instead of stacking on the same point, keeping both labels and swings readable.
	var home_pos := Vector2(float(boss.get("x", 0.0)), float(boss.get("z", 0.0)))
	var bearing := _self_pos() - home_pos
	if bearing.length_squared() < 1e-6:
		bearing = Vector2(1, 0)
	bearing = bearing.normalized()
	notes["flank_bearing"] = [snappedf(bearing.x, 0.01), snappedf(bearing.y, 0.01)]
	await _sleep_ms(350)
	await _capture("boss_start")
	# Close to melee reach while the boss aggros from its home.
	var start_pos := _self_pos()
	var closed := false
	var deadline := Time.get_ticks_msec() + 7000
	while Time.get_ticks_msec() < deadline:
		var now_boss := _boss()
		if now_boss.is_empty() or int(now_boss.get("hp", 0)) <= 0:
			break
		var boss_pos := Vector2(float(now_boss.get("x", 0.0)), float(now_boss.get("z", 0.0)))
		var stand := boss_pos + bearing * 1.55
		var distance := boss_pos.distance_to(_self_pos())
		if distance <= 1.62 or stand.distance_to(_self_pos()) <= 0.25:
			_stop_move()
			closed = true
			break
		_move_world(stand - _self_pos())
		await process_frame
	_stop_move()
	notes["approach"] = {
		"from": [snappedf(start_pos.x, 0.01), snappedf(start_pos.y, 0.01)],
		"to": [snappedf(_self_pos().x, 0.01), snappedf(_self_pos().y, 0.01)],
		"closed": closed,
	}
	# Let the boss telegraph so the real windup warning is captured and then
	# interrupted by 野蛮冲撞 rather than eating an unmitigated hit.
	var telegraph := {}
	var wait_telegraph := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < wait_telegraph:
		var now_boss := _boss()
		if not now_boss.is_empty() and String(now_boss.get("state", "")) == "windup" \
				and int(now_boss.get("warning", 0)) > 0:
			telegraph = now_boss.duplicate(true)
			break
		await process_frame
	_check(not telegraph.is_empty(), "boss never started a telegraph windup")
	if not telegraph.is_empty():
		notes["telegraph"] = {
			"shape": String(telegraph.get("shape", "cone")),
			"radius_m": float(telegraph.get("radius_m", 0.0)),
			"warning": int(telegraph.get("warning", 0)),
			"warning_total": int(telegraph.get("warning_total", 0)),
			"attack_count": int(telegraph.get("attack_count", 0)),
		}
		await _capture("boss_telegraph")
	# Select the boss and interrupt with wild charge.
	link.request_target(boss_id)
	await _sleep_ms(160)
	var event_start := _events.size()
	var cast := link.request_skill("skill.wild_charge")
	notes["interrupt_requested"] = cast
	var swing := await _wait_event("skill_swing", event_start, self_id, "", "skill", "skill.wild_charge", 1800)
	if not swing.is_empty():
		await _sleep_ms(110)
		await _capture("boss_interrupt")
	var stun := await _wait_event("stun", event_start, self_id, boss_id, "skill", "skill.wild_charge", 2500)
	notes["interrupt"] = {
		"swing": _pick(swing, ["tick", "skill", "target", "amount"]),
		"stun": _pick(stun, ["tick", "skill", "target", "duration_ticks"]),
	}
	_check(not swing.is_empty(), "wild charge skill_swing missing")
	_check(not stun.is_empty() and int(stun.get("duration_ticks", 0)) == 20,
		"wild charge did not stun the boss: %s" % str(stun))
	# Burst rotation through enrage and death.
	var burst_start := Time.get_ticks_msec()
	var event_cursor := _events.size()
	var enrage_captured := false
	var death_captured := false
	var last_target_ms := 0
	var last_skill_ms := 0
	var last_attack_ms := 0
	var skills := ["skill.fire_sword", "skill.sun_chase", "skill.sky_cleave",
		"skill.half_moon", "skill.pierce_thrust", "skill.flame_wheel"]
	var cast_order: Array[String] = []
	var hit_events := 0
	var skill_hits := 0
	var enrage_event := {}
	var death_event := {}
	var deadline_burst := Time.get_ticks_msec() + 32000
	while Time.get_ticks_msec() < deadline_burst:
		for index in range(event_cursor, _events.size()):
			var event: Dictionary = _events[index]
			var kind := String(event.get("kind", ""))
			if kind == "hit" and String(event.get("source", "")) == self_id and String(event.get("target", "")) == boss_id:
				hit_events += 1
				if not String(event.get("skill", "")).is_empty():
					skill_hits += 1
			elif kind == "enrage" and String(event.get("source", "")) == boss_id and enrage_event.is_empty():
				enrage_event = event
				if not enrage_captured:
					enrage_captured = true
					await _sleep_ms(80)
					await _capture("boss_enrage")
			elif kind == "death" and String(event.get("source", "")) == boss_id and death_event.is_empty():
				death_event = event
				if not death_captured:
					death_captured = true
					await _sleep_ms(90)
					await _capture("boss_death")
		event_cursor = _events.size()
		if not death_event.is_empty():
			break
		if not _self_alive():
			await _sleep_ms(120)
			continue
		var now_boss := _boss()
		if now_boss.is_empty() or int(now_boss.get("hp", 0)) <= 0:
			await _sleep_ms(80)
			continue
		var boss_pos := Vector2(float(now_boss.get("x", 0.0)), float(now_boss.get("z", 0.0)))
		var stand := boss_pos + bearing * 1.55
		var stand_diff := stand - _self_pos()
		if stand_diff.length() > 0.45 and String(now_boss.get("state", "")) != "windup":
			_move_world(stand_diff)
		else:
			_stop_move()
		var now_ms := Time.get_ticks_msec()
		if now_ms - last_target_ms > 600:
			link.request_target(boss_id)
			last_target_ms = now_ms
		var state := _self_state()
		var swing_left := int(state.get("swing", 0))
		if swing_left == 0 and now_ms - last_skill_ms > 360:
			var cds := _skill_cds()
			var queued := false
			for skill_id in skills:
				if int(cds.get(skill_id, 0)) <= 0:
					if link.request_skill(skill_id):
						cast_order.append(skill_id)
						last_skill_ms = now_ms
						queued = true
					break
			if queued:
				await _sleep_ms(140)
				continue
			if now_ms - last_attack_ms > 420 and int(state.get("mp", 0)) <= 12:
				link.request_attack()
				last_attack_ms = now_ms
		await process_frame
	_stop_move()
	var elapsed_burst := (Time.get_ticks_msec() - burst_start) / 1000.0
	notes["fight"] = {
		"seconds": snappedf(elapsed_burst, 0.01),
		"cast_order": cast_order,
		"own_hits": hit_events,
		"own_skill_hits": skill_hits,
		"enrage": _pick(enrage_event, ["tick", "kind", "source"]),
		"death": _pick(death_event, ["tick", "kind", "source", "target"]),
	}
	_check(not cast_order.is_empty(), "boss fight never cast a skill")
	_check(hit_events > 0, "self landed no hits on the boss")
	_check(not enrage_event.is_empty(), "boss enrage event missing")
	_check(not death_event.is_empty(), "boss death event missing")
	# Both participants must have contributed damage events visible to all.
	var contributors: Array[String] = []
	for event: Dictionary in _events:
		if String(event.get("kind", "")) == "hit" and String(event.get("target", "")) == boss_id:
			var source := String(event.get("source", ""))
			if not source.is_empty() and not contributors.has(source):
				contributors.append(source)
	var contributor_names: Array[String] = []
	for id in contributors:
		contributor_names.append(String(link.player_names.get(id, id)))
	notes["fight"]["contributors"] = contributor_names
	_check(contributors.size() >= 2, "boss was not damaged by both players: " + str(contributors))
	notes["feel"] = _feel()
	notes["frames"] = _frame_summary()


func _run_pvp() -> void:
	var expected_peer_asset := "asset.waywatcher_female" if expect_body == "male" else "asset.waywatcher"
	var expected_peer_body := "female" if expect_body == "male" else "male"
	var peer_id := await _wait_two_players(expected_peer_asset, expected_peer_body)
	if peer_id.is_empty():
		return
	await _sleep_ms(250)
	await _capture("pvp_start")
	# Both sides switch to 纷争 mode (free PK) and wait for the authoritative state.
	link.request_pk(true)
	if not await _wait(func() -> bool:
		var growth: Variant = _self_state().get("growth", {})
		return growth is Dictionary and String((growth as Dictionary).get("pk_mode", "")) == "free"
	, "PK mode did not switch to free", 4000):
		return
	var pk_event := _find_event("pk", 0, self_id, "", "mode", "free")
	_check(not pk_event.is_empty(), "PK free event missing")
	await _sleep_ms(200)
	await _capture("pvp_pk")
	var duel_index := 0
	if role and shot_prefix.begins_with("pvp_a"):
		# Free PK hit before the duel: target + single basic attack on the peer.
		link.request_target(peer_id)
		await _sleep_ms(260)
		var before_events := _events.size()
		var peer_state: Dictionary = link.combat_players.get(peer_id, {})
		var hp_before := int(peer_state.get("hp", 0))
		var attack_deadline := Time.get_ticks_msec() + 3000
		while Time.get_ticks_msec() < attack_deadline:
			if int(_self_state().get("swing", 0)) == 0:
				link.request_attack()
				break
			await process_frame
		var free_hit := await _wait_event("hit", before_events, self_id, peer_id, "", null, 2500)
		_check(not free_hit.is_empty(), "free PK hit missing")
		if not free_hit.is_empty():
			await _sleep_ms(100)
			await _capture("pvp_free_hit")
		peer_state = link.combat_players.get(peer_id, {})
		notes["free_hit"] = {
			"hit": _pick(free_hit, ["tick", "amount", "crit", "source", "target"]),
			"peer_hp_before": hp_before, "peer_hp_after": int(peer_state.get("hp", 0)),
		}
		_check(int(peer_state.get("hp", 0)) < hp_before, "free PK hit did not reduce peer hp")
		# Invite the peer to a duel.
		await _sleep_ms(180)
		duel_index = _events.size()
		link.request_duel(peer_id)
	else:
		var incoming := await _wait_event("hit", 0, peer_id, self_id, "", null, 4000)
		_check(not incoming.is_empty(), "incoming free PK hit missing")
		if not incoming.is_empty():
			await _sleep_ms(80)
			await _capture("pvp_free_hit")
			notes["free_hit_received"] = _pick(incoming, ["tick", "amount", "crit", "source", "target"])
		var requested := await _wait_event("duel", 0, peer_id, self_id, "reason", "requested", 5000)
		_check(not requested.is_empty(), "duel invite not received")
		await _sleep_ms(120)
		duel_index = _events.size()
		link.request_duel(peer_id)
	var started := await _wait_event("duel", duel_index, "", "", "reason", "started", 4500)
	_check(not started.is_empty(), "duel did not start: %s" % str(_events.slice(duel_index)))
	if started.is_empty():
		return
	await _sleep_ms(150)
	await _capture("pvp_duel_start")
	if shot_prefix.begins_with("pvp_a"):
		# Attacker: basic combo until the duel ends in death.
		link.request_target(peer_id)
		var attack_index := _events.size()
		var hits := 0
		var finished := {}
		var death := {}
		var deadline := Time.get_ticks_msec() + 10000
		var captured_hit := false
		while Time.get_ticks_msec() < deadline:
			for raw_event in _events.slice(attack_index):
				var event: Dictionary = raw_event
				var kind := String(event.get("kind", ""))
				if kind == "hit" and String(event.get("source", "")) == self_id and String(event.get("target", "")) == peer_id:
					hits += 1
				elif kind == "duel" and String(event.get("reason", "")) == "finished":
					finished = event
				elif kind == "death" and String(event.get("source", "")) == peer_id:
					death = event
			attack_index = _events.size()
			if not finished.is_empty() and not death.is_empty():
				break
			var state := _self_state()
			if not bool(state.get("alive", false)) or int(state.get("swing", 0)) != 0:
				await process_frame
				continue
			link.request_target(peer_id)
			link.request_attack()
			await _sleep_ms(430)
			for raw_event in _events.slice(attack_index):
				var event: Dictionary = raw_event
				if String(event.get("kind", "")) == "hit" and String(event.get("source", "")) == self_id:
					if not captured_hit:
						captured_hit = true
						await _capture("pvp_hit")
		await _sleep_ms(120)
		await _capture("pvp_duel_finished")
		notes["duel"] = {
			"hits": hits,
			"death": _pick(death, ["tick", "source", "target"]),
			"finished": _pick(finished, ["tick", "source", "target", "reason"]),
		}
		_check(hits >= 1, "attacker landed no duel hits")
		_check(not death.is_empty(), "duel death event missing")
		_check(not finished.is_empty(), "duel finished event missing")
		var peer_state: Dictionary = link.combat_players.get(peer_id, {})
		_check(not bool(peer_state.get("alive", true)), "duel loser still alive")
	else:
		# Defender: observe hit/death, then verify the real respawn + revive clip.
		var wait_index := _events.size()
		var slain := await _wait_event("death", wait_index, self_id, "", "", null, 10000)
		_check(not slain.is_empty(), "defender never died in duel")
		await _sleep_ms(80)
		await _capture("pvp_death")
		var finished := await _wait_event("duel", wait_index, "", "", "reason", "finished", 2500)
		_check(not finished.is_empty(), "duel finished event missing for defender")
		var respawn := await _wait_event("respawn", wait_index, self_id, "", "", null, 8000)
		_check(not respawn.is_empty(), "defender respawn event missing")
		await _sleep_ms(140)
		var actor_info := _actor_info(self_id)
		notes["respawn"] = {
			"respawn": _pick(respawn, ["tick", "source"]),
			"actor": actor_info,
		}
		var respawn_tick := int(respawn.get("tick", 0))
		var death_tick := int(slain.get("tick", 0))
		notes["respawn"]["ticks_dead"] = maxi(0, respawn_tick - death_tick)
		await _capture("pvp_respawn")
		_check(_self_alive(), "defender not alive after respawn event")
		_check(int(notes["respawn"]["ticks_dead"]) >= 20, "respawn happened too quickly: %d" % int(notes["respawn"]["ticks_dead"]))
		_check(bool(actor_info.get("has_revive", false)), "defender actor missing revive clip")
	notes["feel"] = _feel()
	notes["frames"] = _frame_summary()
