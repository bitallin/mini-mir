extends SceneTree

# Real-renderer capture of the HUD consumable belt on the live Embermoon city
# stage (CombatStage + formal HUD + generated maps.json), used for in-engine
# review boards and visual evidence:
#   godot --path apps/client --rendering-method gl_compatibility \
#     --resolution 960x540 --script res://tests/consumable_belt_capture.gd -- \
#     --out=<absolute png path> [--state=idle|hover|picker|cooldown|low]
# Without --state it writes every state as <name>_<state>.png.

const STAGE := preload("res://combat/combat_stage.gd")
const MAPS := "res://generated/maps.json"
const ASSETS := "res://generated/assets.json"
const MAP_ID := "map.embermoon_city"
const SELF_ID := "belt-capture"

const BAR: Array = ["item.health_potion", "item.greater_potion", "item.return_scroll", "item.random_scroll", "", ""]


class CaptureLink extends Node:
	signal snapshot_received
	signal bulletin_received
	signal state_changed
	enum State { CONNECTING, JOINING, WAITING_TICKET, ONLINE, RETRYING, REJECTED }
	var state: int = State.ONLINE
	var self_id := "belt-capture"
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
	var instance_id := "belt-capture"
	var move_intent := Vector2.ZERO
	var attack_held := false

	func pending_drop_id() -> String:
		return ""


var out_path := ""
var state_filter := ""
var size_px := Vector2i(960, 540)
var bundle: Dictionary = {}
var catalog: Dictionary = {}
var stage: Node3D
var link: CaptureLink
var errors: Array[String] = []


func _initialize() -> void:
	await process_frame
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--out="):
			out_path = option.trim_prefix("--out=")
		elif option.begins_with("--state="):
			state_filter = option.trim_prefix("--state=")
		elif option.begins_with("--size="):
			var parts := option.trim_prefix("--size=").split("x")
			if parts.size() == 2:
				size_px = Vector2i(int(parts[0]), int(parts[1]))
	if out_path.is_empty():
		_fail("missing --out")
		_finish()
		return
	root.size = size_px
	bundle = JSON.parse_string(FileAccess.get_file_as_string(MAPS))
	catalog = JSON.parse_string(FileAccess.get_file_as_string(ASSETS))
	if bundle.is_empty() or catalog.is_empty():
		_fail("generated maps.json/assets.json missing")
		_finish()
		return
	await _run()
	_finish()


func _growth() -> Dictionary:
	var bag := [
		{"id": "starter", "item": "item.moss_iron_spear", "count": 1, "affixes": [], "perfect": false,
			"locked": false, "new": false, "enhance": 0},
		{"id": "potion.1", "item": "item.health_potion", "count": 3, "affixes": [], "perfect": false,
			"locked": false, "new": false, "enhance": 0},
		{"id": "potion.2", "item": "item.greater_potion", "count": 1, "affixes": [], "perfect": false,
			"locked": false, "new": false, "enhance": 0},
		{"id": "scroll.1", "item": "item.return_scroll", "count": 2, "affixes": [], "perfect": false,
			"locked": false, "new": false, "enhance": 0},
		{"id": "scroll.2", "item": "item.random_scroll", "count": 1, "affixes": [], "perfect": false,
			"locked": false, "new": false, "enhance": 0},
		{"id": "dust.1", "item": "item.ember_dust", "count": 4, "affixes": [], "perfect": false,
			"locked": false, "new": false, "enhance": 0},
	]
	return {
		"level": 2, "xp": 40, "xp_next": 140, "attack": 68, "defense": 8, "max_hp": 140, "max_mp": 80,
		"equipped": "starter", "equipment": {"weapon": "starter"}, "appearance": {},
		"bag": bag, "bag_capacity": 200, "currencies": {"gold": 120, "moon_essence": 0},
		"stats": {}, "breakdown": {}, "skills": {"skill.flame_wheel": 1}, "skill_points": 1,
		"quickbar": ["skill.flame_wheel", "", "", ""], "titles": ["title.night_watch"],
		"title": "title.night_watch", "talents": {}, "talent_points": 2, "talent_points_total": 2,
		"fashion": {}, "fashion_show": true, "guild": "", "pk_mode": "peace", "pk_value": 0,
		"artifact": "", "toggles": {}, "body": "male", "waypoints": ["waypoint.embermoon_city"],
		"town_bind": MAP_ID, "consumable_bar": BAR.duplicate(),
	}


func _self_state(travel_cd: int, hp: int, alive: bool) -> Dictionary:
	return {
		"id": SELF_ID, "hp": hp, "max_hp": 140, "mp": 60, "max_mp": 80,
		"alive": alive, "target": "", "swing": 0, "respawn": 0,
		"aim_x": 0.0, "aim_z": -1.0, "skill": "", "skill_cd": 0, "skill_cds": {},
		"buffs": [], "artifact_cd": 0, "auto": false, "duel": "", "travel_cd": travel_cd,
		"growth": _growth(),
	}


func _run() -> void:
	var record: Dictionary = (bundle["maps"][MAP_ID] as Dictionary).duplicate(true)
	var layout: Dictionary = record["layout"]
	var spawn := [-2.905, 2.913]
	for anchor: Variant in layout.get("anchors", []):
		if anchor is Dictionary and String((anchor as Dictionary).get("role", "")) == "spawn":
			spawn = (anchor as Dictionary)["position_xz"]
			break
	link = CaptureLink.new()
	link.self_id = SELF_ID
	link.name = "CaptureLink"
	root.add_child(link)
	link.player_names[SELF_ID] = "守夜人·洛青"
	link.positions[SELF_ID] = Vector2(float(spawn[0]) + 2.5, float(spawn[1]) + 1.2)
	link.combat_players[SELF_ID] = _self_state(0, 92, true)
	link.waypoints = ["waypoint.embermoon_city"]
	link.town_bind = MAP_ID
	var empty_bundle := bundle.duplicate()
	empty_bundle["maps"] = {}
	empty_bundle["npcs"] = {}
	empty_bundle["portals"] = {}
	empty_bundle["quests"] = {}
	stage = STAGE.new()
	stage.name = "BeltCaptureStage"
	root.add_child(stage)
	stage.setup(link, link, MAP_ID, record, bundle["combat"][MAP_ID], catalog, bundle["growth"][MAP_ID],
		bundle["npcs"][MAP_ID], [], bundle["portals"][MAP_ID], bundle["character"], [], empty_bundle)
	var camera: Camera3D = stage.get("camera") as Camera3D
	if camera == null:
		_fail("stage failed to initialise the camera")
		return
	stage.set_process(false)
	stage.call("_apply_snapshot", false)
	var hud: Control = stage.get("hud") as Control
	if hud == null:
		_fail("stage has no HUD")
		return
	hud.set_meta("capture_stage", stage)
	for frame in 14:
		await process_frame
	var states: Array[String] = ["idle", "hover", "picker", "cooldown", "low", "bag"]
	if not state_filter.is_empty():
		states = [state_filter]
	for state_name in states:
		await _capture_state(hud, state_name)


func _capture_state(hud: Control, state_name: String) -> void:
	var bar: Control = hud.get("_consumables")
	if bar == null:
		_fail("HUD consumables component missing")
		return
	# Reset the day-to-day state first.
	bar.call("reset_interaction")
	hud.call("set_self_state", _self_state(0, 92, true), 18, 60, Vector2(0, 0), Vector2(1, 0), false)
	# The player stands in the city safe zone; random travel is explained there.
	await process_frame
	await process_frame
	var rects: Dictionary = hud.call("layout_rects")
	var slot_hover: Rect2 = bar.call("slot_rect", 1)
	var slot_empty: Rect2 = bar.call("slot_rect", 4)
	match state_name:
		"hover":
			var motion := InputEventMouseMotion.new()
			motion.position = slot_hover.get_center()
			root.push_input(motion, true)
			# Keep the intro card pinned for the capture even if the desktop cursor moves.
			bar.set("_info_slot", 1)
			bar.set("_info_until", Time.get_ticks_msec() + 8000)
		"picker":
			var press := InputEventMouseButton.new()
			press.button_index = MOUSE_BUTTON_LEFT
			press.pressed = true
			press.position = slot_empty.get_center()
			root.push_input(press, true)
			var release := InputEventMouseButton.new()
			release.button_index = MOUSE_BUTTON_LEFT
			release.pressed = false
			release.position = slot_empty.get_center()
			root.push_input(release, true)
		"cooldown":
			hud.call("set_self_state", _self_state(400, 92, true), 18, 60, Vector2(0, 0), Vector2(1, 0), false)
			var motion := InputEventMouseMotion.new()
			motion.position = (bar.call("slot_rect", 2) as Rect2).get_center()
			root.push_input(motion, true)
		"low":
			hud.set("reduced_effects", true)
			bar.call("reset_interaction")
			hud.call("set_self_state", _self_state(0, 92, true), 18, 60, Vector2(0, 0), Vector2(1, 0), false)
		"bag":
			var key := InputEventKey.new()
			key.keycode = KEY_B
			key.pressed = true
			root.push_input(key, true)
	for frame in 12:
		await process_frame
	if state_name == "hover":
		bar.set("hover_slot", 1)
		bar.set("_info_slot", 1)
		bar.set("_info_until", Time.get_ticks_msec() + 8000)
		await process_frame
		await process_frame
	if state_name == "bag":
		var bag_open_control: Control = hud.get("_bag")
		if bag_open_control != null and not bool(bag_open_control.call("is_open")):
			hud.call("_toggle_bag")
			for frame in 6:
				await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		_fail("no viewport image for " + state_name)
		return
	var path := out_path
	if state_filter.is_empty():
		path = out_path.get_basename() + "_" + state_name + "." + out_path.get_extension()
	if image.get_size() != size_px:
		image.resize(size_px.x, size_px.y, Image.INTERPOLATE_LANCZOS)
	var err := image.save_png(path)
	if err != OK:
		_fail("failed to save " + path)
		return
	print("CONSUMABLE_BELT_CAPTURE ", state_name, " -> ", path, " ", image.get_width(), "x", image.get_height())


func _fail(message: String) -> void:
	errors.append(message)
	push_error(message)


func _finish() -> void:
	if not errors.is_empty():
		for message in errors:
			printerr("CONSUMABLE_BELT_CAPTURE_ERROR ", message)
		quit(1)
		return
	quit(0)
