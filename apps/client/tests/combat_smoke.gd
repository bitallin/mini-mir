extends SceneTree

# End-to-end combat probe driven only through normal touch/keyboard input,
# the online world scene and the public HUD layout. Modes:
#   solo      one player completes entry, denial, dodge, first hit, kill, death and respawn
#   duo       two players share a monster; both observe the same authoritative events
#   target    tap/Tab target selection overrides auto-nearest, releases, and clears on death
#   reconnect one player loses TCP mid-encounter and resumes from the same world
#   visual    windowed evidence capture and frame-time sampling

const WORLD := preload("res://world/online_world.tscn")
const AZIMUTH_DEG := 35.0
const RETURN_ANCHOR := Vector2(-32.0, 20.5)
const ENCOUNTER_STAGE := Vector2(-12.0, 19.3)


class FrameSampler extends Node:
	var enabled := false
	var samples: Array[float] = []
	var limit := 6000

	func _process(delta: float) -> void:
		if enabled and samples.size() < limit:
			samples.append(delta)


var mode := "solo"
var role := "a"
var url := ""
var result_path := ""
var shared_dir := ""
var shots_dir := ""
var brief := false
var quality := "standard"
var world: OnlineWorld
var link: WorldConnection
var stage: Node3D
var hud: Control
var self_id := ""
var sampler: FrameSampler
var errors: Array[String] = []
var notes: Dictionary = {}

var _events: Array[Dictionary] = []
var _seen_seqs: Dictionary = {}
var _touch_serial := 100
var _stick_index := -1
var _stick_center := Vector2.ZERO
var _stick_last := Vector2.ZERO
var _attack_hold_index := -1


func _initialize() -> void:
	await process_frame
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--mode="):
			mode = option.trim_prefix("--mode=")
		elif option.begins_with("--url="):
			url = option.trim_prefix("--url=")
		elif option.begins_with("--result="):
			result_path = option.trim_prefix("--result=")
		elif option.begins_with("--dir="):
			shared_dir = option.trim_prefix("--dir=")
		elif option.begins_with("--shots-dir="):
			shots_dir = option.trim_prefix("--shots-dir=")
		elif option.begins_with("--role="):
			role = option.trim_prefix("--role=")
		elif option.begins_with("--quality="):
			quality = option.trim_prefix("--quality=")
		elif option == "--brief":
			brief = true
	if url.is_empty():
		_fail("missing --url")
		_finish()
		return
	world = WORLD.instantiate() as OnlineWorld
	world.endpoint_override = url
	root.add_child(world)
	link = world.connection
	sampler = FrameSampler.new()
	root.add_child(sampler)
	if not await _wait_ready(12000):
		_fail("stage did not become ready: state=%d code=%s" % [link.state, link.rejection_code])
		_finish()
		return
	stage = world.combat_stage()
	hud = stage.hud
	self_id = link.self_id
	link.snapshot_received.connect(_on_snapshot_events)
	notes["self_id"] = self_id
	notes["instance_id"] = link.instance_id
	notes["map_id"] = link.map_id
	match mode:
		"solo":
			await _run_solo()
		"duo":
			await _run_duo()
		"target":
			await _run_target()
		"reconnect":
			await _run_reconnect()
		"visual":
			await _run_visual()
		_:
			_fail("unknown mode " + mode)
	_finish()


func _finish() -> void:
	_stick_end()
	_release_attack()
	if not result_path.is_empty():
		var result := {
			"mode": mode, "role": role, "quality": quality,
			"result": "pass" if errors.is_empty() else "fail",
			"errors": errors, "notes": notes,
		}
		if mode == "visual":
			result["renderer"] = {
				"method": RenderingServer.get_current_rendering_method(),
				"driver": RenderingServer.get_current_rendering_driver_name(),
				"adapter": RenderingServer.get_video_adapter_name(),
				"viewport": [root.get_visible_rect().size.x, root.get_visible_rect().size.y],
			}
		var file := FileAccess.open(result_path, FileAccess.WRITE)
		if file == null:
			push_error("Could not write result to " + result_path)
		else:
			file.store_string(JSON.stringify(result, "  ") + "\n")
			file.close()
	if errors.is_empty():
		print("PASS combat smoke mode=%s role=%s" % [mode, role])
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


func _wait_ready(timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var active_stage := world.combat_stage()
		if link.state == WorldConnection.State.ONLINE and active_stage != null and active_stage.online \
				and active_stage.players.has(link.self_id) and active_stage.hud != null \
				and active_stage.hud.has_self:
			return true
	return false


func _on_snapshot_events() -> void:
	for event in link.events:
		var seq := int(event.get("seq", 0))
		if _seen_seqs.has(seq):
			continue
		_seen_seqs[seq] = true
		var copy: Dictionary = event.duplicate(true)
		copy["arrival_ms"] = Time.get_ticks_msec()
		_events.append(copy)


func _event_from(event: Dictionary) -> bool:
	return not event.is_empty()


func _find_event(kind: String, from_index: int, source := "", target := "", extra_key := "", extra_value: Variant = null) -> Dictionary:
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


func _wait_event(kind: String, from_index: int, source := "", target := "", timeout_ms := 3000, stop := Callable()) -> Dictionary:
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < timeout_ms:
		var found := _find_event(kind, from_index, source, target)
		if not found.is_empty():
			return found
		if stop.is_valid() and stop.call():
			break
		await process_frame
	return _find_event(kind, from_index, source, target)


func _count_events(kind: String, from_index: int, source := "", target := "") -> int:
	var count := 0
	for index in range(from_index, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) != kind:
			continue
		if not source.is_empty() and String(event.get("source", "")) != source:
			continue
		if not target.is_empty() and String(event.get("target", "")) != target:
			continue
		count += 1
	return count


func _events_since(from_index: int) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for index in range(from_index, _events.size()):
		items.append(_events[index])
	return items


func _self_state() -> Dictionary:
	return link.combat_players.get(self_id, {})


func _self_pos() -> Vector2:
	return link.positions.get(self_id, Vector2.INF)


func _self_alive() -> bool:
	return bool(_self_state().get("alive", true))


func _nearest_monster(max_distance := INF) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := max_distance
	var origin := _self_pos()
	if not origin.is_finite():
		return best
	for id: String in link.monsters:
		var monster: Dictionary = link.monsters[id]
		if int(monster.get("hp", 0)) <= 0:
			continue
		var distance := origin.distance_to(Vector2(float(monster.get("x", 0.0)), float(monster.get("z", 0.0))))
		if distance < best_distance:
			best_distance = distance
			best = {"id": id, "distance": distance, "monster": monster}
	if not best.is_empty():
		best["distance"] = best_distance
	return best


func _rects() -> Dictionary:
	return hud.layout_rects()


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
	var rects := _rects()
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


func _attack_center() -> Vector2:
	var rects := _rects()
	return rects["attack_center"]


func _attack_press(index := 50) -> int:
	var moment := Time.get_ticks_msec()
	_push_touch(index, true, _attack_center())
	return moment


func _attack_release(index := 50) -> void:
	_push_touch(index, false, _attack_center())


func _tap_attack() -> int:
	_touch_serial += 1
	var index := _touch_serial
	var moment := _attack_press(index)
	await process_frame
	await process_frame
	_attack_release(index)
	return moment


func _hold_attack() -> int:
	if _attack_hold_index == -1:
		_attack_hold_index = 50
		return _attack_press(_attack_hold_index)
	return Time.get_ticks_msec()


func _release_attack() -> void:
	if _attack_hold_index != -1:
		_attack_release(_attack_hold_index)
		_attack_hold_index = -1


func _walk(waypoints: Array, timeout_ms: int, stop_cond := Callable()) -> String:
	var deadline := Time.get_ticks_msec() + timeout_ms
	_stick_begin()
	for waypoint in waypoints:
		var target: Vector2 = waypoint
		while true:
			await process_frame
			if not _self_alive():
				_stick_end()
				return "dead"
			if stop_cond.is_valid() and stop_cond.call():
				_stick_end()
				return "stopped"
			if Time.get_ticks_msec() >= deadline:
				_stick_end()
				return "timeout"
			var position := _self_pos()
			if position.is_finite():
				var diff := target - position
				if diff.length() < 0.3:
					break
				_stick_to_world(diff)
			if link.state != WorldConnection.State.ONLINE:
				await _wait_ready(10000)
	_stick_end()
	await process_frame
	return "arrived"


func _walk_encounter_path(timeout_ms: int) -> String:
	return await _walk([Vector2(-29.3, 20.0), Vector2(-24.4, 20.0), Vector2(-14.0, 19.5), ENCOUNTER_STAGE], timeout_ms)


func _approach_nearest(timeout_ms: int, stop_distance := 1.7) -> String:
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
			return "none"
		if float(nearest["distance"]) <= stop_distance:
			_stick_end()
			await process_frame
			return "arrived"
		var monster: Dictionary = nearest["monster"]
		var position := _self_pos()
		var target := Vector2(float(monster.get("x", 0.0)), float(monster.get("z", 0.0)))
		_stick_to_world(target - position)
	_stick_end()
	return "timeout"


func _wait_until(condition: Callable, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await process_frame
	return bool(condition.call())


func _history_has(clip: String) -> bool:
	return stage.audio.history.has(clip)


func _floater_has(fragment: String) -> bool:
	for entry in hud.floaters:
		if String(entry.get("text", "")).contains(fragment):
			return true
	return false


func _banner_count() -> int:
	return hud.get("_banners").size()


func _percentile(values: Array[float], fraction: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var index := clampi(int(floor((sorted.size() - 1) * fraction)), 0, sorted.size() - 1)
	return float(sorted[index])


func _sample_summary(values: Array[float]) -> Dictionary:
	if values.is_empty():
		return {"count": 0}
	var total := 0.0
	for value in values:
		total += value
	return {
		"count": values.size(),
		"avg_ms": snappedf(total / values.size() * 1000.0, 0.01),
		"p50_ms": snappedf(_percentile(values, 0.5) * 1000.0, 0.01),
		"p95_ms": snappedf(_percentile(values, 0.95) * 1000.0, 0.01),
		"max_ms": snappedf(_percentile(values, 1.0) * 1000.0, 0.01),
	}


func _memory_snapshot() -> Dictionary:
	var result := {
		"static_bytes": OS.get_static_memory_usage(),
		"peak_static_bytes": OS.get_static_memory_peak_usage(),
		"static_monitor": Performance.get_monitor(Performance.MEMORY_STATIC),
		"static_max_monitor": Performance.get_monitor(Performance.MEMORY_STATIC_MAX),
	}
	return result


func _capture(name: String) -> bool:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null:
		_fail("no viewport image for " + name)
		return false
	var directory := DirAccess.open("res://")
	if directory != null:
		directory.make_dir_recursive_absolute(shots_dir)
	var path := shots_dir.path_join(name + ".png")
	var error := image.save_png(path)
	if error != OK:
		_fail("could not save %s: %s" % [name, error_string(error)])
		return false
	return true


func _any_windup() -> bool:
	for id: String in link.monsters:
		var monster: Dictionary = link.monsters[id]
		if String(monster.get("state", "")) == "windup" and int(monster.get("warning", 0)) > 0:
			return true
	return false


func _windup_monster() -> Dictionary:
	for id: String in link.monsters:
		var monster: Dictionary = link.monsters[id]
		if String(monster.get("state", "")) == "windup" and int(monster.get("warning", 0)) > 0:
			return {"id": id, "monster": monster}
	return {}


func _sleep_ms(duration_ms: int) -> void:
	var deadline := Time.get_ticks_msec() + duration_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame


func _resume_ready() -> bool:
	return link.state == WorldConnection.State.ONLINE and stage.online \
		and link.positions.has(self_id) and stage.players.has(self_id) \
		and hud.has_self and not world.combat_stage() == null


func _actors_restored() -> bool:
	return stage.monsters.size() == link.monsters.size() and link.monsters.size() > 0 \
		and stage.players.has(self_id) and hud.has_self


func _run_solo() -> void:
	notes["spawn"] = [_self_pos().x, _self_pos().y]
	_check(link.map_id == "map.nightfall_ashroad", "unexpected map id " + link.map_id)
	_check(stage.map_root != null, "formal map scene is not loaded")
	_check(stage.gate_node != null, "formal gate asset is not placed")
	_check(stage.players[self_id]["actor"].model != null, "player actor has no imported model")
	_check(hud.minimap != null, "HUD minimap texture is missing")
	_check(hud.has_map, "HUD has no layout")
	# 1. Safe-zone denial is authoritative and gives immediate local feedback.
	var denial_from := _events.size()
	var denial_at := await _tap_attack()
	var denied := await _wait_event("denied", denial_from, self_id, "", 1500)
	_check(not denied.is_empty(), "safe-zone attack was not denied")
	if not denied.is_empty():
		notes["denial_latency_ms"] = int(denied["arrival_ms"]) - denial_at
	await process_frame
	await process_frame
	_check(_history_has("deny"), "deny cue did not play")
	_check(_floater_has("营地内无法战斗"), "safe-zone denial float text is missing")
	_check(_count_events("swing", denial_from, self_id) == 0, "denied attack still started a swing")
	# 2. Walk through the gate to the first encounter using the touch joystick.
	var path_result := await _walk_encounter_path(14000)
	_check(path_result == "arrived", "could not walk to the first encounter: " + path_result)
	_check(_history_has("step_stone"), "stone footsteps did not play on the road")
	_check(hud.monster_views.size() > 0, "HUD has no monster views at the encounter")
	# 3. Wait for the first telegraph, verify readability signals, then dodge out of it.
	var telegraph_from := _events.size()
	var windup_seen := await _wait_until(_any_windup, 6000)
	_check(windup_seen, "no monster started a telegraph at the first encounter")
	var telegraph_visible := false
	var warning_ticks := 0
	var telegraph_aim := Vector2.ZERO
	if windup_seen:
		await process_frame
		var windup := _windup_monster()
		if not windup.is_empty():
			var id := String(windup["id"])
			var monster: Dictionary = windup["monster"]
			var entry: Dictionary = stage.monsters.get(id, {})
			if not entry.is_empty():
				var indicator: MeshInstance3D = entry["telegraph"]
				telegraph_visible = indicator.visible
			warning_ticks = int(monster.get("warning", 0))
			telegraph_aim = Vector2(float(monster.get("aim_x", 0.0)), float(monster.get("aim_z", 0.0)))
	if telegraph_aim.length_squared() < 0.01:
		telegraph_aim = Vector2(1, 0)
	var telegraph_event := _find_event("telegraph", telegraph_from, "", self_id)
	if telegraph_event.is_empty():
		telegraph_event = await _wait_event("telegraph", telegraph_from, "", self_id, 600)
	_check(not telegraph_event.is_empty(), "telegraph event was not delivered to the targeted player")
	_check(telegraph_visible, "telegraph cone indicator is not visible during windup")
	_check(warning_ticks > 0, "windup warning ticks are missing")
	_check(_history_has("warning"), "telegraph warning cue did not play")
	_check(hud.target_id != "", "HUD has no focus target while threatened")
	var dodge_from := _events.size()
	_stick_begin()
	var dodge_deadline := Time.get_ticks_msec() + 1300
	var dodge_event: Dictionary = {}
	while Time.get_ticks_msec() < dodge_deadline:
		_stick_to_world(telegraph_aim)
		await process_frame
		dodge_event = _find_event("dodge", dodge_from, "", self_id)
		if not dodge_event.is_empty():
			break
	_stick_end()
	await process_frame
	if dodge_event.is_empty():
		dodge_event = await _wait_event("dodge", dodge_from, "", self_id, 400)
	_check(not dodge_event.is_empty(), "moving out of the locked cone did not produce a dodge")
	notes["telegraph"] = {
		"warning_ticks_observed": warning_ticks,
		"indicator_visible": telegraph_visible,
		"event_tick": int(telegraph_event.get("tick", 0)),
		"dodge": not dodge_event.is_empty(),
		"dodge_latency_ms": int(dodge_event.get("arrival_ms", 0)) - int(telegraph_event.get("arrival_ms", 0)) if not dodge_event.is_empty() else null,
		"dodge_audio": _history_has("dodge"),
	}
	# 4. One quick tap produces exactly one swing, then the hit lands after impact delay.
	var approach := await _approach_nearest(4000, 1.7)
	_check(approach == "arrived", "could not approach a monster: " + approach)
	var tap_from := _events.size()
	var tap_at := await _tap_attack()
	var swing_event := await _wait_event("swing", tap_from, self_id, "", 2000)
	_check(not swing_event.is_empty(), "tap did not start a swing")
	var hit_event := await _wait_event("hit", tap_from, self_id, "", 2000)
	_check(not hit_event.is_empty(), "first swing did not land")
	if not hit_event.is_empty():
		_check(int(hit_event.get("amount", 0)) == 60, "unexpected first hit amount")
		notes["first_effective_attack"] = {
			"press_to_swing_ms": int(swing_event.get("arrival_ms", 0)) - tap_at if not swing_event.is_empty() else null,
			"press_to_hit_ms": int(hit_event["arrival_ms"]) - tap_at,
			"swing_to_hit_ms": int(hit_event["arrival_ms"]) - int(swing_event.get("arrival_ms", 0)) if not swing_event.is_empty() else null,
			"server_ticks_swing_to_hit": int(hit_event.get("tick", 0)) - int(swing_event.get("tick", 0)) if not swing_event.is_empty() else null,
			"amount": int(hit_event.get("amount", 0)),
			"target": String(hit_event.get("target", "")),
		}
	await process_frame
	await process_frame
	_check(_history_has("swing") and _history_has("hit"), "swing/hit audio cue missing")
	_check(_floater_has("-60"), "damage float text missing")
	# Kite away while the swing completes so a held input would reveal a repeat.
	var kite_deadline := Time.get_ticks_msec() + 1050
	_stick_begin()
	while Time.get_ticks_msec() < kite_deadline:
		var nearest := _nearest_monster()
		if nearest.is_empty():
			break
		var monster: Dictionary = nearest["monster"]
		var target := Vector2(float(monster.get("x", 0.0)), float(monster.get("z", 0.0)))
		_stick_to_world(_self_pos() - target)
		await process_frame
	_stick_end()
	await process_frame
	_check(_count_events("swing", tap_from, self_id) == 1, "quick tap repeated swings")
	notes["tap_single_swing"] = _count_events("swing", tap_from, self_id) == 1
	# 5. Hold the attack button through a kill.
	approach = await _approach_nearest(4500, 1.7)
	_check(approach == "arrived", "could not re-approach for the kill: " + approach)
	var kill_from := _events.size()
	var kill_at := _hold_attack()
	var saw_slash := false
	var hold_deadline := Time.get_ticks_msec() + 7000
	var death_event: Dictionary = {}
	while Time.get_ticks_msec() < hold_deadline:
		await process_frame
		if stage.get("_slashes").size() > 0:
			saw_slash = true
		death_event = _monster_death_event(kill_from)
		if not death_event.is_empty():
			break
		if not _self_alive():
			break
	_release_attack()
	await process_frame
	_check(not death_event.is_empty(), "holding attack did not kill a monster")
	_check(saw_slash, "slash effect never appeared while attacking")
	_check(_history_has("death"), "monster death cue missing")
	await process_frame
	_check(_floater_has("击倒"), "monster defeat float text missing")
	var killed_id := String(death_event.get("source", ""))
	if not killed_id.is_empty():
		_check(int(link.monsters.get(killed_id, {}).get("hp", -1)) <= 0, "dead monster is not at zero HP")
		var killed_entry: Dictionary = stage.monsters.get(killed_id, {})
		if not killed_entry.is_empty():
			_check(bool(killed_entry["actor"].dead), "monster death animation did not start")
	notes["kill"] = {
		"hold_to_death_ms": int(death_event["arrival_ms"]) - kill_at if not death_event.is_empty() else null,
		"hits_landed": _count_events("hit", kill_from, self_id),
		"swings_started": _count_events("swing", kill_from, self_id),
		"monster": killed_id,
		"slash_seen": saw_slash,
		"death_audio": _history_has("death"),
		"music_duck_after_death": stage.audio.music_hold() > 0.0,
		"hp_after_kill": int(_self_state().get("hp", 0)),
	}
	await _wait_until(func() -> bool: return int(_self_state().get("swing", 0)) == 0, 1500)
	# 6. Re-engage the remaining monsters, then stand still until they kill the player.
	_check(_self_alive(), "player died during the first kill")
	if _self_alive():
		await _approach_nearest(5000, 2.0)
	var hurt_before := _events.size()
	var death_from := _events.size()
	var death_wait_start := Time.get_ticks_msec()
	var died := await _wait_until(func() -> bool: return not _self_alive(), 28000)
	_check(died, "standing near monsters did not kill the player")
	var self_death := _find_event("death", death_from, self_id)
	if self_death.is_empty():
		self_death = await _wait_event("death", death_from, self_id, "", 800)
	_check(not self_death.is_empty(), "player death event missing")
	var banner_seen := false
	if died:
		await process_frame
		await process_frame
		_check(not hud.self_alive, "HUD still shows the player alive")
		_check(hud.self_respawn > 0, "HUD respawn countdown missing")
		notes["low_life_before_death"] = _history_has("low_life")
		_check(_history_has("low_life"), "low-life cue did not play before death")
		notes["death"] = {
			"wait_to_death_ms": Time.get_ticks_msec() - death_wait_start,
			"hurt_events": _count_events("hurt", hurt_before, "", self_id),
			"hud_respawn_ticks": hud.self_respawn,
			"hud_alive": hud.self_alive,
			"death_audio": _history_has("death"),
			"hurt_audio": _history_has("hurt"),
		}
		# Input while dead is locked out.
		var dead_position := _self_pos()
		var dead_tap_from := _events.size()
		_stick_begin()
		_stick_to_world(Vector2(1, 0))
		await process_frame
		await process_frame
		_check(not hud.attack_down, "attack button active while dead")
		_push_touch(77, true, _attack_center())
		await _sleep_ms(250)
		_push_touch(77, false, _attack_center())
		_stick_end()
		_check(_self_pos().distance_to(dead_position) < 0.05, "dead player moved")
		_check(_count_events("swing", dead_tap_from, self_id) == 0, "dead player started a swing")
		# Respawn.
		var respawn_from := _events.size()
		var respawn_deadline := Time.get_ticks_msec() + 8000
		var respawn_event: Dictionary = {}
		while Time.get_ticks_msec() < respawn_deadline:
			if _banner_count() > 0:
				banner_seen = true
			respawn_event = _find_event("respawn", respawn_from, self_id)
			if not respawn_event.is_empty():
				break
			await process_frame
		if _banner_count() > 0:
			banner_seen = true
		_check(not respawn_event.is_empty(), "respawn event missing")
		if not respawn_event.is_empty():
			await process_frame
			await process_frame
			await process_frame
			_check(_self_alive() and int(_self_state().get("hp", 0)) == 120, "respawn did not restore health")
			var respawn_pos := _self_pos()
			_check(respawn_pos.distance_to(RETURN_ANCHOR) < 0.08, "respawn position %s is not the camp return anchor" % respawn_pos)
			_check(_history_has("clear"), "respawn clear cue did not play")
			_check(banner_seen, "respawn banner did not appear")
			_check(hud.online and hud.has_self and hud.self_alive, "HUD not restored after respawn")
			var actor_pos: Vector3 = stage.actor_position(self_id)
			_check(actor_pos.distance_to(Vector3(RETURN_ANCHOR.x, 0.0, RETURN_ANCHOR.y)) < 0.25, "respawn actor did not snap to camp")
			notes["respawn"] = {
				"death_to_respawn_ms": int(respawn_event["arrival_ms"]) - int(self_death["arrival_ms"]),
				"position": [respawn_pos.x, respawn_pos.y],
				"hp": int(_self_state().get("hp", 0)),
				"banner_seen": banner_seen,
				"clear_audio": _history_has("clear"),
			}
			# Movement works again after respawn.
			var before_move := _self_pos()
			_stick_begin()
			var moved := false
			var deadline := Time.get_ticks_msec() + 900
			while Time.get_ticks_msec() < deadline and not moved:
				_stick_to_world(Vector2(1, 0.1))
				await process_frame
				moved = _self_pos().distance_to(before_move) > 0.25
			_stick_end()
			_check(moved, "movement input did not resume after respawn")
	notes["audio_history"] = stage.audio.history.duplicate()


func _monster_death_event(from_index: int) -> Dictionary:
	for index in range(from_index, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) == "death" and link.monsters.has(String(event.get("source", ""))):
			return event
	return {}


func _run_duo() -> void:
	var other := "b" if role == "a" else "a"
	var ready_file := shared_dir.path_join("ready-%s.flag" % role)
	var other_file := shared_dir.path_join("ready-%s.flag" % other)
	var result := await _walk_encounter_path(14000)
	_check(result == "arrived", "duo player %s could not reach the encounter: %s" % [role, result])
	var file := FileAccess.open(ready_file, FileAccess.WRITE)
	file.store_string(self_id)
	file.close()
	_check(await _wait_until(func() -> bool: return FileAccess.file_exists(other_file), 15000), "other player never became ready")
	var other_id := FileAccess.get_file_as_string(other_file).strip_edges()
	notes["other_id"] = other_id
	await _wait_until(func() -> bool: return link.positions.has(other_id), 5000)
	_check(link.positions.has(other_id), "teammate is not visible in the interest range")
	_check(stage.players.has(other_id), "teammate actor was not spawned")
	var other_actor_seen := await _wait_until(func() -> bool: return stage.players.has(other_id) and hud.remote_views.size() > 0, 3000)
	_check(other_actor_seen, "teammate actor/HUD badge missing")
	notes["teammate_actor_seen"] = other_actor_seen
	notes["teammate_remote_view"] = hud.remote_views.size()
	# Approach the same nearest monster and attack together.
	var approach := await _approach_nearest(4500, 1.7)
	_check(approach == "arrived", "duo approach failed: " + approach)
	var own_flag := shared_dir.path_join("approach-%s.flag" % role)
	var other_flag := shared_dir.path_join("approach-%s.flag" % other)
	var go_file := FileAccess.open(own_flag, FileAccess.WRITE)
	go_file.store_string(str(Time.get_ticks_msec()))
	go_file.close()
	_check(await _wait_until(func() -> bool: return FileAccess.file_exists(other_flag), 6000), "teammate never finished approach")
	var fight_from := _events.size()
	var press_at := _hold_attack()
	var deadline := Time.get_ticks_msec() + 7000
	var death_event: Dictionary = {}
	while Time.get_ticks_msec() < deadline:
		await process_frame
		death_event = _monster_death_event(fight_from)
		if not death_event.is_empty() or not _self_alive():
			break
	_release_attack()
	await process_frame
	_check(not death_event.is_empty(), "team did not kill a monster")
	var first_hit := _find_event("hit", fight_from, self_id)
	if first_hit.is_empty():
		first_hit = await _wait_event("hit", fight_from, self_id, "", 300)
	var hit_sources: Array[String] = []
	for index in range(fight_from, _events.size()):
		var event: Dictionary = _events[index]
		if String(event.get("kind", "")) == "hit":
			var source := String(event.get("source", ""))
			if not hit_sources.has(source):
				hit_sources.append(source)
	notes["hit_sources"] = hit_sources
	notes["both_players_hit"] = hit_sources.has(self_id) and hit_sources.has(other_id)
	notes["first_effective_attack"] = {
		"press_to_hit_ms": int(first_hit["arrival_ms"]) - press_at if not first_hit.is_empty() else null,
	}
	notes["kill"] = {
		"death_seq": int(death_event.get("seq", 0)) if not death_event.is_empty() else null,
		"death_source": String(death_event.get("source", "")) if not death_event.is_empty() else "",
		"death_target": String(death_event.get("target", "")) if not death_event.is_empty() else "",
		"monster_id": String(death_event.get("source", "")) if not death_event.is_empty() else "",
	}
	var killed := String(death_event.get("source", ""))
	if not killed.is_empty() and link.monsters.has(killed):
		_check(int(link.monsters[killed].get("hp", -1)) == 0, "shared monster is not dead")
	notes["self_hp"] = int(_self_state().get("hp", 0))
	notes["self_alive"] = _self_alive()
	notes["audio_cues"] = stage.audio.history.duplicate()
	await _sleep_ms(150)


func _living_monster_ids_within(max_distance: float) -> Array[String]:
	var ids: Array[String] = []
	var origin := _self_pos()
	if not origin.is_finite():
		return ids
	for id: String in link.monsters:
		var monster: Dictionary = link.monsters[id]
		if int(monster.get("hp", 0)) <= 0:
			continue
		var distance := origin.distance_to(Vector2(float(monster.get("x", 0.0)), float(monster.get("z", 0.0))))
		if distance <= max_distance:
			ids.append(id)
	return ids


func _monster_screen_point(id: String) -> Vector2:
	if stage.camera == null:
		return Vector2.INF
	for view in hud.monster_views:
		if String(view.get("id", "")) == id:
			var position: Vector3 = view["world_pos"]
			var height := float(view.get("height_m", 1.5))
			return stage.camera.unproject_position(position + Vector3.UP * height * 0.45)
	return Vector2.INF


func _tap_world_point(point: Vector2) -> void:
	_touch_serial += 1
	var index := _touch_serial
	_push_touch(index, true, point)
	_push_touch(index, false, point)


func _server_target() -> String:
	return String(_self_state().get("target", ""))


func _run_target() -> void:
	var walk := await _walk_encounter_path(14000)
	_check(walk == "arrived", "target probe could not reach encounter: " + walk)
	var melee_ready := await _wait_until(func() -> bool:
		return _self_alive() and hud.target_id != "" \
			and _living_monster_ids_within(1.78).size() >= 2 \
			and hud.monster_views.size() >= 2
	, 7000)
	notes["melee_ready"] = melee_ready
	if not melee_ready:
		melee_ready = await _wait_until(func() -> bool:
			return _self_alive() and hud.target_id != "" and _living_monster_ids_within(7.5).size() >= 2 \
				and hud.monster_views.size() >= 2
		, 3000)
		_check(melee_ready, "two monsters never entered target selection range")
	if not melee_ready:
		return
	var auto_target: String = String(hud.target_id)
	var candidates := _living_monster_ids_within(1.78)
	var chosen := ""
	for id in candidates:
		if id != auto_target:
			chosen = id
			break
	if chosen.is_empty():
		for id in _living_monster_ids_within(7.5):
			if id != auto_target:
				chosen = id
				break
	_check(not chosen.is_empty() and chosen != auto_target, "no manual target different from auto focus")
	if chosen.is_empty():
		return
	notes["auto_target"] = auto_target
	notes["selected_target"] = chosen
	var point := _monster_screen_point(chosen)
	_check(point != Vector2.INF, "could not project the selected monster")
	if point == Vector2.INF:
		return
	var select_at := Time.get_ticks_msec()
	_tap_world_point(point)
	var selected := await _wait_until(func() -> bool: return _server_target() == chosen, 2000)
	_check(selected, "server did not accept the tapped target: %s" % _server_target())
	if not selected:
		return
	await process_frame
	notes["selection_latency_ms"] = Time.get_ticks_msec() - select_at
	notes["selection_visible"] = hud.target_id == chosen and bool(hud.target_view.get("selected", false))
	_check(hud.target_id == chosen, "HUD focus did not follow the manual target")
	_check(bool(hud.target_view.get("selected", false)), "HUD target card did not mark the manual lock")
	# The next attack must commit to the chosen target instead of auto-nearest.
	var attack_from := _events.size()
	await _tap_attack()
	var swing := await _wait_event("swing", attack_from, self_id, "", 2000)
	_check(not swing.is_empty(), "manual target attack did not swing")
	_check(String(swing.get("target", "")) == chosen, "swing ignored the manual target: %s" % swing.get("target", ""))
	var hit := await _wait_event("hit", attack_from, self_id, chosen, 1800)
	notes["swing_target"] = String(swing.get("target", ""))
	notes["hit_target"] = String(hit.get("target", ""))
	notes["manual_hit"] = not hit.is_empty()
	_check(not hit.is_empty(), "manual attack did not land on the chosen target")
	# Tapping the locked target card releases the manual selection.
	var target_rect: Rect2 = _rects()["target"]
	_tap_world_point(target_rect.get_center())
	var released := await _wait_until(func() -> bool:
		return _server_target() == "" and not bool(hud.target_view.get("selected", false))
	, 2000)
	notes["release_cleared"] = released
	_check(released, "target card tap did not clear the manual selection")
	# Select again and kill the target; death must clear the server lock.
	await _wait_until(func() -> bool: return _server_target() == "" and hud.target_id != "", 1500)
	point = _monster_screen_point(chosen)
	if point != Vector2.INF and int(link.monsters.get(chosen, {}).get("hp", 0)) > 0:
		_tap_world_point(point)
		var reselected := await _wait_until(func() -> bool: return _server_target() == chosen, 2000)
		_check(reselected, "could not reselect the target for the kill")
		if reselected:
			var kill_from := _events.size()
			var kill_at := _hold_attack()
			var death_event: Dictionary = {}
			var deadline := Time.get_ticks_msec() + 6000
			while Time.get_ticks_msec() < deadline:
				await process_frame
				for index in range(kill_from, _events.size()):
					var event: Dictionary = _events[index]
					if String(event.get("kind", "")) == "death" and String(event.get("source", "")) == chosen:
						death_event = event
						break
				if not death_event.is_empty() or not _self_alive():
					break
			_release_attack()
			await process_frame
			_check(not death_event.is_empty(), "manual target was not killed")
			var cleared := await _wait_until(func() -> bool: return _server_target() == "", 1500)
			notes["death_cleared"] = cleared
			notes["kill_hold_ms"] = int(death_event.get("arrival_ms", 0)) - kill_at if not death_event.is_empty() else null
			_check(cleared, "dead target stayed locked on the server")
	await _sleep_ms(120)


func _run_reconnect() -> void:
	var start_generation := link.generation
	var start_instance := link.instance_id
	var start_id := link.self_id
	var walk := await _walk_encounter_path(14000)
	_check(walk == "arrived", "reconnect probe could not reach encounter: " + walk)
	var engaged := await _wait_until(func() -> bool: return link.monsters.size() > 0 and hud.monster_views.size() > 0, 4000)
	_check(engaged, "no monsters visible before reconnect")
	await _sleep_ms(300)
	var before_pos := _self_pos()
	var before_hp := int(_self_state().get("hp", 0))
	var before_monsters := link.monsters.size()
	var before_actors: int = stage.monsters.size()
	notes["before"] = {
		"position": [before_pos.x, before_pos.y], "hp": before_hp,
		"monsters": before_monsters, "actors": before_actors,
		"generation": start_generation,
	}
	var cut_file := FileAccess.open(shared_dir.path_join("cut.flag"), FileAccess.WRITE)
	cut_file.store_string(str(Time.get_ticks_msec()))
	cut_file.close()
	var dropped := await _wait_until(func() -> bool: return link.state != WorldConnection.State.ONLINE, 5000)
	_check(dropped, "connection did not drop after proxy cut")
	if dropped:
		await process_frame
		await process_frame
		_check(not hud.online, "HUD stayed online while disconnected")
		_check(stage.players.is_empty() and stage.monsters.is_empty(), "combat actors were not cleared while offline")
		_check(not hud.attack_down and hud.move_vector() == Vector2.ZERO, "HUD inputs were not cleared while offline")
	var resumed := await _wait_until(_resume_ready, 9000)
	_check(resumed, "client did not resume after reconnect")
	if not resumed:
		return
	_check(link.generation > start_generation, "generation did not advance")
	_check(link.instance_id == start_instance and link.self_id == start_id, "resume changed player or instance")
	var restored := await _wait_until(_actors_restored, 4000)
	_check(restored, "actors were not restored from the baseline snapshot")
	var after_pos := _self_pos()
	await process_frame
	await process_frame
	_check(after_pos.distance_to(before_pos) < 0.2, "position drifted across resume: %s -> %s" % [before_pos, after_pos])
	_check(int(_self_state().get("hp", 0)) == before_hp, "health changed across resume")
	_check(hud.online and hud.has_self and hud.self_alive, "HUD offline state persisted after resume")
	_check(stage.audio != null, "audio node missing after resume")
	# A fresh action after resume must be acknowledged and produce a new swing.
	var resume_from := _events.size()
	await _tap_attack()
	var swing_event := await _wait_event("swing", resume_from, self_id, "", 4000)
	_check(not swing_event.is_empty(), "attack did not work after resume")
	var acked := await _wait_until(func() -> bool: return link.ack_action_seq > 0, 1500)
	_check(acked, "action sequence was not acknowledged after resume")
	await process_frame
	notes["after"] = {
		"position": [after_pos.x, after_pos.y], "hp": int(_self_state().get("hp", 0)),
		"generation": link.generation, "instance_same": link.instance_id == start_instance,
		"monsters": link.monsters.size(), "actors": stage.monsters.size(),
		"ack_action_seq": link.ack_action_seq,
		"swing_after_resume": not swing_event.is_empty(),
		"hud_online": hud.online, "hud_has_self": hud.has_self,
	}


func _run_visual() -> void:
	notes["shots"] = []
	await _sleep_ms(150)
	var shot := "01_camp_spawn"
	if await _capture(shot):
		notes["shots"].append(shot)
	# Walk toward the gate and capture while passing beneath it.
	var gate_walk := await _walk([Vector2(-29.6, 20.0)], 6000)
	if gate_walk == "arrived":
		_stick_begin()
		var gate_deadline := Time.get_ticks_msec() + 3000
		while Time.get_ticks_msec() < gate_deadline and _self_pos().x < -27.5:
			_stick_to_world(Vector2(1, 0.05))
			await process_frame
		_stick_end()
		await process_frame
	shot = "02_gate_arch"
	if await _capture(shot):
		notes["shots"].append(shot)
	var walk_result := await _walk([Vector2(-24.4, 20.0), Vector2(-14.0, 19.5), ENCOUNTER_STAGE], 14000)
	if walk_result == "arrived":
		pass
	sampler.enabled = true
	var windup_seen := await _wait_until(_any_windup, 7000)
	var telegraph_ready := false
	var telegraph_aim := Vector2(1, 0)
	if windup_seen:
		await process_frame
		var windup := _windup_monster()
		if not windup.is_empty():
			var id := String(windup["id"])
			var monster: Dictionary = windup["monster"]
			var indicator: MeshInstance3D = stage.monsters[id]["telegraph"]
			telegraph_ready = indicator.visible
			telegraph_aim = Vector2(float(monster.get("aim_x", 1.0)), float(monster.get("aim_z", 0.0)))
	shot = "03_telegraph"
	if await _capture(shot):
		notes["shots"].append(shot)
	# Escape the locked cone to stay healthy.
	var dodge_from := _events.size()
	_stick_begin()
	var dodge_deadline := Time.get_ticks_msec() + 1200
	while Time.get_ticks_msec() < dodge_deadline:
		_stick_to_world(telegraph_aim)
		await process_frame
		if not _find_event("dodge", dodge_from, "", self_id).is_empty():
			break
	_stick_end()
	await _sleep_ms(150)
	await _approach_nearest(4000, 1.7)
	# Lock the next in-range monster with Tab, capture, then release via the card.
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	root.push_input(tab, true)
	var locked := await _wait_until(func() -> bool: return _server_target() != "", 1500)
	notes["target_lock"] = locked
	if locked:
		await process_frame
		shot = "03b_target_lock"
		if await _capture(shot):
			notes["shots"].append(shot)
		var target_rect: Rect2 = _rects()["target"]
		_tap_world_point(target_rect.get_center())
		await _wait_until(func() -> bool: return _server_target() == "", 1500)
	var tap_from := _events.size()
	await _tap_attack()
	await _wait_event("swing", tap_from, self_id, "", 2500)
	await process_frame
	shot = "04_slash"
	if await _capture(shot):
		notes["shots"].append(shot)
	await _wait_event("hit", tap_from, self_id, "", 2500)
	await process_frame
	shot = "04_first_hit"
	if await _capture(shot):
		notes["shots"].append(shot)
	# Hold through the kill and capture the defeat feedback.
	var kill_from := _events.size()
	_hold_attack()
	var kill_deadline := Time.get_ticks_msec() + 7000
	var death_event: Dictionary = {}
	while Time.get_ticks_msec() < kill_deadline:
		await process_frame
		death_event = _monster_death_event(kill_from)
		if not death_event.is_empty() or not _self_alive():
			break
	_release_attack()
	await _sleep_ms(360)
	shot = "05_defeat"
	if await _capture(shot):
		notes["shots"].append(shot)
	if not brief:
		if _self_alive():
			await _approach_nearest(4500, 2.0)
		var died := await _wait_until(func() -> bool: return not _self_alive(), 28000)
		if died:
			await process_frame
			await process_frame
			shot = "06_death_overlay"
			if await _capture(shot):
				notes["shots"].append(shot)
			await _wait_until(func() -> bool: return _self_alive(), 8000)
			await _sleep_ms(360)
			shot = "07_respawn_banner"
			if await _capture(shot):
				notes["shots"].append(shot)
	sampler.enabled = false
	notes["frame_time"] = _sample_summary(sampler.samples)
	notes["memory"] = _memory_snapshot()
	notes["draw_calls"] = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	notes["primitives"] = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	notes["objects"] = int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	notes["telegraph_visible"] = telegraph_ready
	notes["monsters_remaining"] = link.monsters.size()
	notes["audio_history"] = stage.audio.history.duplicate()
	_check(not (notes["shots"] as Array).is_empty(), "no visual screenshots were captured")
