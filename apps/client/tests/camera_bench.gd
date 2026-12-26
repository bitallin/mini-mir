extends SceneTree

# Deterministic rendered camera / crowd / HUD benchmark using the real
# CombatStage, city map, formal assets, HUD and camera rig with an in-process
# preview link. Used for presets, exploration, 50-unit and 100-unit scenes and
# aspect-ratio evidence; real server multiplayer is covered by camera_smoke
# online phases in tools/camera/check.py.

const STAGE := preload("res://combat/combat_stage.gd")
const MAPS := "res://generated/maps.json"
const ASSETS := "res://generated/assets.json"
const MAP_ID := "map.embermoon_city"
const COMBAT_MAP := "map.embermoon_wilds"
const SELF_ID := "preview-self"


class PreviewLink extends Node:
	signal snapshot_received
	signal bulletin_received
	signal state_changed
	enum State { CONNECTING, JOINING, WAITING_TICKET, ONLINE, RETRYING, REJECTED }
	var state: int = State.ONLINE
	var self_id := "preview-self"
	var player_names: Dictionary = {}
	var positions: Dictionary = {}
	var combat_players: Dictionary = {}
	var monsters: Dictionary = {}
	var drops: Dictionary = {}
	var events: Array = []
	var quest: Dictionary = {}
	var pickup_pending := false
	var waypoints: Array = []
	var town_bind := ""
	var self_nav: Dictionary = {}
	var nav_goal: Dictionary = {}
	var nav_path: Dictionary = {}
	var bulletin: Dictionary = {"announcements": [], "events": []}
	var transfer_pending := false
	var instance_id := "preview"
	var move_intent := Vector2.ZERO
	var attack_held := false
	func pending_drop_id() -> String:
		return ""


class FrameSampler extends Node:
	var enabled := false
	var samples: Array[float] = []
	var peak_draw_calls := 0
	var peak_primitives := 0
	var peak_objects := 0
	func begin() -> void:
		samples.clear()
		peak_draw_calls = 0
		peak_primitives = 0
		peak_objects = 0
		enabled = true
	func end() -> void:
		enabled = false
	func _process(delta: float) -> void:
		if not enabled:
			return
		samples.append(delta)
		peak_draw_calls = maxi(peak_draw_calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		peak_primitives = maxi(peak_primitives, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
		peak_objects = maxi(peak_objects, int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))


var mode := "explore"
var units := 1
var shots_dir := ""
var result_path := ""
var sample_frames := 24
var quality := "standard"
var map_id := "map.embermoon_city"
var hero_override := Vector2.INF
var fire_events := false
var cutaway_enabled := true
var zoom_mode := ""
var bundle: Dictionary = {}
var catalog: Dictionary = {}
var stage: Node3D
var link: PreviewLink
var hud: Control
var sampler: FrameSampler
var errors: Array[String] = []
var notes: Dictionary = {}


func _initialize() -> void:
	await process_frame
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--mode="):
			mode = option.trim_prefix("--mode=")
		elif option.begins_with("--units="):
			units = int(option.trim_prefix("--units="))
		elif option.begins_with("--shots-dir="):
			shots_dir = option.trim_prefix("--shots-dir=")
		elif option.begins_with("--result="):
			result_path = option.trim_prefix("--result=")
		elif option.begins_with("--sample-frames="):
			sample_frames = int(option.trim_prefix("--sample-frames="))
		elif option.begins_with("--quality="):
			quality = option.trim_prefix("--quality=")
		elif option.begins_with("--map="):
			map_id = option.trim_prefix("--map=")
		elif option == "--events=1":
			fire_events = true
		elif option == "--cutaway=0":
			cutaway_enabled = false
		elif option.begins_with("--zoom="):
			zoom_mode = option.trim_prefix("--zoom=")
		elif option.begins_with("--hero="):
			var parts := option.trim_prefix("--hero=").split(",")
			if parts.size() == 2:
				hero_override = Vector2(float(parts[0]), float(parts[1]))
	bundle = JSON.parse_string(FileAccess.get_file_as_string(MAPS))
	catalog = JSON.parse_string(FileAccess.get_file_as_string(ASSETS))
	if bundle.is_empty() or catalog.is_empty():
		_fail("runtime bundles missing")
		_finish()
		return
	var parsed_shots := DirAccess.make_dir_recursive_absolute(shots_dir)
	if parsed_shots != OK and parsed_shots != ERR_ALREADY_EXISTS:
		_fail("could not create shots dir")
	sampler = FrameSampler.new()
	root.add_child(sampler)
	await _run()
	_finish()


func _run() -> void:
	await _build_stage(units)
	if zoom_mode == "in":
		stage.zoom_camera(0.1)
	elif zoom_mode == "out":
		stage.zoom_camera(10.0)
	elif zoom_mode == "reset":
		stage.reset_camera_zoom()
	await _settle(16 if not zoom_mode.is_empty() else 8)
	if mode == "presets":
		await _run_presets()
	else:
		await _sample_and_capture(mode)


func _new_preview_link() -> PreviewLink:
	return PreviewLink.new()


func _build_stage(crowd_units: int) -> void:
	link = _new_preview_link()
	link.self_id = SELF_ID
	link.name = "PreviewLink"
	root.add_child(link)
	var record: Dictionary = bundle["maps"][map_id]
	var combat_def: Dictionary = bundle["combat"][COMBAT_MAP]
	var growth_def: Dictionary = bundle["growth"].get(map_id, bundle["growth"][MAP_ID])
	var city_quests: Array = bundle["quests"].get(map_id, [])
	var city_npcs: Array = bundle["npcs"].get(map_id, [])
	var city_portals: Array = bundle["portals"].get(map_id, [])
	var all_quests: Array = []
	for group: Variant in bundle["quests"].values():
		if group is Array:
			all_quests.append_array(group)
	var anchors: Array = record["layout"].get("anchors", [])
	var spawn: Array = anchors[0]["position_xz"] if not anchors.is_empty() else [0.0, 0.0]
	for anchor: Variant in anchors:
		if anchor is Dictionary and String(anchor.get("role", "")) in ["spawn", "spawn_outpost"]:
			spawn = anchor["position_xz"]
			break
	var self_pos := Vector2(float(spawn[0]), float(spawn[1]))
	if hero_override != Vector2.INF:
		self_pos = hero_override
	link.player_names[SELF_ID] = "守夜人·洛青"
	link.positions[SELF_ID] = self_pos
	link.combat_players[SELF_ID] = _self_state()
	link.quest = {"id": "quest.embermoon_01_ash_hunt", "status": "active", "progress": [2, 0]}
	link.waypoints = ["waypoint.embermoon_city"]
	link.town_bind = map_id

	var peer_count := 0
	if crowd_units >= 100:
		peer_count = 9
	elif crowd_units >= 30:
		peer_count = 4
	elif crowd_units >= 2:
		peer_count = 1
	var templates: Array[String] = []
	for key: String in combat_def.get("monsters", {}).keys():
		var t: Dictionary = combat_def["monsters"][key]
		if bool(t.get("boss", false)):
			continue
		templates.append(key)
	templates.sort()
	var monster_count := maxi(0, crowd_units - 1 - peer_count)
	if crowd_units >= 30 and not templates.is_empty():
		monster_count = maxi(0, monster_count - 1)  # one boss slot
	var occupied: Array[Vector2] = [self_pos]
	# Peer ring.
	for index in peer_count:
		var angle := -PI * 0.5 + (float(index) / maxf(1.0, float(peer_count))) * TAU + 0.35
		var radius := 4.2 + 1.3 * float(index % 2)
		var point := _fit_point(self_pos + Vector2(cos(angle), sin(angle)) * radius)
		occupied.append(point)
		var pid := "preview-peer-%d" % index
		link.player_names[pid] = ["同行甲", "同行乙", "同行丙", "同行丁", "同行戊", "同行己", "同行庚", "同行辛", "同行壬"][index % 9]
		link.positions[pid] = point
		link.combat_players[pid] = {
			"id": pid, "hp": 210 - index * 7, "max_hp": 240, "mp": 40, "max_mp": 60,
			"alive": true, "target": "", "swing": 0, "respawn": 0, "aim_x": 1.0, "aim_z": 0.0,
			"skill": "", "skill_cd": 0, "skill_cds": {}, "buffs": [], "artifact_cd": 0,
			"auto": false, "duel": "",
			"growth": {"body": "female" if index % 2 == 0 else "male",
				"item": "item.moss_iron_spear", "title": "title.night_watch" if index == 0 else "",
				"guild": "guild.nightwatch" if index < 2 else "", "pk_mode": "free" if index == 2 else "peace"},
		}
	# Boss and regular monsters on a golden-angle spiral that fits the wide frame.
	var boss_pos := _fit_point(self_pos + Vector2(0.8, -6.0))
	if crowd_units >= 30 and not templates.is_empty():
		occupied.append(boss_pos)
		_add_monster("monster.boss", "monster.magma_colossus", boss_pos, 0, "idle", 0)
	var focus_target := ""
	var spiral_index := 0
	var placed := 0
	while placed < monster_count:
		var angle := float(spiral_index) * 2.399963 + 0.4
		var max_radius := 10.6 if crowd_units >= 100 else 9.4
		var radius := 1.9 + (max_radius - 1.9) * sqrt((float(spiral_index) + 0.5) / float(maxi(1, monster_count)))
		spiral_index += 1
		var point := self_pos + Vector2(cos(angle), sin(angle)) * radius
		point = _fit_point(point)
		var too_close := false
		for other in occupied:
			if other.distance_to(point) < 1.35:
				too_close = true
				break
		if too_close:
			if spiral_index > monster_count * 12:
				break
			continue
		occupied.append(point)
		var template := templates[placed % templates.size()]
		var warning := 12 if placed in [1, 4, 7] and crowd_units >= 30 else 0
		var hp := 0
		var state := "windup" if warning > 0 else ("chase" if placed < 12 else "idle")
		_add_monster("monster.%d" % placed, template, point, warning, state, hp)
		if placed == 0:
			focus_target = "monster.%d" % placed
		placed += 1
	# Target one damaged nearby monster so the focus/target HUD and label priority are visible.
	if not focus_target.is_empty():
		var state: Dictionary = link.combat_players[SELF_ID]
		state["target"] = focus_target
		state["aim_x"] = 0.2
		state["aim_z"] = -0.98
	link.drops["drop.epic"] = {"id": "drop.epic", "item": "item.crown_moonspine", "x": self_pos.x + 3.0, "z": self_pos.y - 2.3, "owner": ""}
	link.drops["drop.rare"] = {"id": "drop.rare", "item": "item.lost_moonspine", "x": self_pos.x - 3.4, "z": self_pos.y - 2.8, "owner": ""}

	stage = STAGE.new()
	stage.name = "CameraBenchStage"
	root.add_child(stage)
	stage.setup(link, link, map_id, record, combat_def, catalog, growth_def,
		city_npcs, city_quests, city_portals, bundle.get("character", {}), all_quests, bundle)
	hud = stage.get("hud") as Control
	if hud == null or stage.get("camera_rig") == null:
		_fail("stage failed to initialize hud or camera rig")
		return
	stage._focus_id = focus_target
	var rig = stage.get("camera_rig")
	if not cutaway_enabled and rig != null:
		rig.cutaway_strength = 0.0
	await process_frame
	# Initial drive happens in stage _process; refresh HUD once for first frame.
	stage.call("_apply_snapshot", false)


func _fire_combat_events() -> void:
	if not link.monsters.has("monster.0"):
		return
	var self_pos: Vector2 = link.positions[SELF_ID]
	var target_state: Dictionary = link.monsters["monster.0"]
	var tpos := Vector2(float(target_state["x"]), float(target_state["z"]))
	var aim := (tpos - self_pos)
	if aim.length_squared() < 0.01:
		aim = Vector2(0.2, -0.98)
	aim = aim.normalized()
	var self_state: Dictionary = link.combat_players[SELF_ID]
	self_state["aim_x"] = aim.x
	self_state["aim_z"] = aim.y
	self_state["target"] = "monster.0"
	target_state["hp"] = 42
	link.events = [
		{"seq": 1, "tick": 10, "kind": "skill_swing", "source": SELF_ID, "target": "monster.0",
			"x": self_pos.x, "z": self_pos.y, "aim_x": aim.x, "aim_z": aim.y,
			"skill": "skill.flame_wheel", "amount": 120},
		{"seq": 2, "tick": 10, "kind": "hit", "source": SELF_ID, "target": "monster.0",
			"x": tpos.x, "z": tpos.y, "amount": 87, "crit": true, "skill": "skill.flame_wheel"},
	]
	stage.call("_apply_snapshot", false)


func _fit_point(point: Vector2) -> Vector2:
	return Vector2(clampf(point.x, -12.0, 12.0), clampf(point.y, 5.5, 27.0))


func _self_state() -> Dictionary:
	return {
		"id": SELF_ID, "hp": 226, "max_hp": 240, "mp": 52, "max_mp": 60,
		"alive": true, "target": "", "swing": 0, "respawn": 0,
		"aim_x": 0.2, "aim_z": -0.98, "skill": "", "skill_cd": 0, "skill_cds": {},
		"buffs": [], "artifact_cd": 0, "auto": false, "duel": "",
		"growth": {
			"level": 5, "xp": 42, "xp_next": 225, "attack": 92, "defense": 20,
			"bag_capacity": 200,
			"bag": [{"id": "starter", "item": "item.moss_iron_spear", "count": 1}],
			"equipped": "starter", "equipment": {"weapon": "starter"},
			"currencies": {"gold": 124, "moon_essence": 3},
			"skills": {}, "quickbar": ["skill.flame_wheel", "", "", ""],
			"waypoints": ["waypoint.embermoon_city"], "town_bind": MAP_ID,
			"title": "title.night_watch", "guild": "guild.nightwatch", "pk_mode": "peace",
			"toggles": {}, "body": "male",
		},
	}


func _add_monster(id: String, template: String, point: Vector2, warning: int, state: String, _hp: int) -> void:
	var config: Dictionary = ((bundle["combat"][COMBAT_MAP] as Dictionary).get("monsters", {}) as Dictionary).get(template, {})
	var max_hp := 180 + (60 if config.has("boss") else 0)
	var hp := max_hp
	if id == "monster.0":
		hp = max_hp - 64
	var aim := (Vector2(0.0, 16.0) - point).normalized() if point.distance_to(Vector2(0.0, 16.0)) > 0.1 else Vector2(1, 0)
	link.monsters[id] = {
		"id": id, "template": template, "x": point.x, "z": point.y,
		"hp": hp, "max_hp": max_hp, "state": state,
		"warning": warning, "warning_total": 18 if warning > 0 else 0,
		"shape": "cone", "radius_m": 2.8 if warning > 0 else 0.0, "attack_count": 0,
		"aim_x": aim.x, "aim_z": aim.y, "target": SELF_ID if warning > 0 else "",
	}


func _settle(frames: int) -> void:
	for _i in frames:
		await process_frame


func _run_presets() -> void:
	var presets := [
		["00_legacy_42deg_7m", 42.0, 7.0],
		["01_candidateA_50deg_14.8m", 50.0, 14.8],
		["02_candidateB_56deg_12.6m", 56.0, 12.6],
		["03_candidateC_62deg_11.2m", 62.0, 11.2],
		["04_final_56deg_12.6m", -1.0, -1.0],
	]
	notes["presets"] = []
	for entry: Array in presets:
		if float(entry[1]) < 0.0:
			stage.clear_camera_preset()
		else:
			stage.set_camera_preset(float(entry[1]), float(entry[2]), float(entry[2]), 35.0)
		await _settle(4)
		var shot_name := String(entry[0])
		await _capture(shot_name)
		var snap: Dictionary = stage.camera_snapshot()
		snap["shot"] = shot_name
		snap["preset"] = "final" if float(entry[1]) < 0.0 else "%s deg / %s m" % [str(entry[1]), str(entry[2])]
		snap["label_stats"] = (hud.get("label_stats") as Dictionary).duplicate(true)
		snap["draw_calls"] = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		snap["primitives"] = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		(notes["presets"] as Array).append(snap)


func _sample_and_capture(label: String) -> void:
	for _i in 3:
		await process_frame
	sampler.begin()
	for _i in maxi(1, sample_frames):
		await process_frame
	sampler.end()
	notes["performance"] = _frame_summary()
	if fire_events:
		_fire_combat_events()
		await _settle(2)
	await _capture(label)
	notes["camera"] = stage.camera_snapshot()
	notes["zoom_mode"] = zoom_mode
	notes["label_stats"] = (hud.get("label_stats") as Dictionary).duplicate(true)
	notes["hud"] = {
		"compact": bool(hud.compact_active()),
		"playfield": _rect_array(hud.combat_playfield()),
		"crowd_count": int(stage.get("_crowd_count")),
		"far_lod": bool(stage.get("_far_lod_active")),
	}
	notes["lod"] = _lod_counts()
	var self_actor = stage.players.get(SELF_ID, {}).get("actor")
	if self_actor != null:
		var proj: Vector2 = (stage.get("camera") as Camera3D).unproject_position(self_actor.global_position + Vector3.UP * 0.8)
		notes["hero_debug"] = {
			"actor_pos": [self_actor.global_position.x, self_actor.global_position.y, self_actor.global_position.z],
			"actor_visible": self_actor.visible,
			"mesh_visible": self_actor.get("_lod0_nodes").size(),
			"projected": [proj.x, proj.y],
		}
	notes["visible_units"] = {
		"players": stage.players.size(), "monsters": stage.monsters.size(),
		"total": stage.players.size() + stage.monsters.size(),
		"npcs": (stage.get("_npc_nodes") as Dictionary).size(),
		"drops": hud.drop_views.size(),
	}


func _capture(name: String) -> void:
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
	if notes.get("shots") == null:
		notes["shots"] = []
	(notes["shots"] as Array).append(name)


func _rect_array(rect: Rect2) -> Array:
	return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]


func _frame_summary() -> Dictionary:
	var values := sampler.samples.duplicate()
	values.sort()
	if values.is_empty():
		return {}
	var total := 0.0
	for value: float in values:
		total += value
	var idx := clampi(int(floor((values.size() - 1) * 0.95)), 0, values.size() - 1)
	var average := total / float(values.size())
	return {
		"frames": values.size(),
		"p50_ms": snappedf(float(values[int(values.size() * 0.5)]) * 1000.0, 0.01),
		"p95_ms": snappedf(float(values[idx]) * 1000.0, 0.01),
		"avg_ms": snappedf(average * 1000.0, 0.01),
		"avg_fps": snappedf(1.0 / maxf(average, 0.0001), 0.1),
		"peak_draw_calls": sampler.peak_draw_calls,
		"peak_primitives": sampler.peak_primitives,
		"peak_objects": sampler.peak_objects,
		"static_memory_bytes": OS.get_static_memory_usage(),
		"peak_static_memory_bytes": OS.get_static_memory_peak_usage(),
	}


func _lod_counts() -> Dictionary:
	var lod1 := 0
	var lod0 := 0
	var shadow_meshes := 0
	var actor_count := 0
	var actors: Array = []
	for id: String in stage.players:
		actors.append(stage.players[id]["actor"])
	for id: String in stage.monsters:
		actors.append(stage.monsters[id]["actor"])
	for id: String in stage.get("_npc_nodes"):
		actors.append(stage._npc_nodes[id]["actor"])
	for actor in actors:
		if actor == null or not is_instance_valid(actor):
			continue
		actor_count += 1
		if bool(actor.get("_far_lod")):
			lod1 += 1
		else:
			lod0 += 1
		for mesh in actor.get("_lod0_nodes"):
			if is_instance_valid(mesh) and mesh.visible and mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_meshes += 1
		for mesh in actor.get("_lod1_nodes"):
			if is_instance_valid(mesh) and mesh.visible and mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_meshes += 1
	return {"actors": actor_count, "lod0_actors": lod0, "lod1_actors": lod1, "shadow_casters": shadow_meshes}


func _fail(message: String) -> void:
	errors.append(message)
	push_error(message)


func _finish() -> void:
	var renderer := {
		"method": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"adapter": RenderingServer.get_video_adapter_name(),
		"viewport": [root.get_visible_rect().size.x, root.get_visible_rect().size.y],
	}
	var result := {
		"result": "pass" if errors.is_empty() else "fail",
		"errors": errors, "mode": mode, "units_requested": units, "quality": quality, "map_id": map_id,
		"renderer": renderer, "notes": notes,
	}
	if not result_path.is_empty():
		var file := FileAccess.open(result_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(result, "  ") + "\n")
			file.close()
	if errors.is_empty():
		print("PASS camera bench mode=%s units=%d" % [mode, units])
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)
