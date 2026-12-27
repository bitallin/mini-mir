extends SceneTree

# Renders a north-up orthographic overhead image of the live Evernight city
# (the real CombatStage: map GLB, kit shaders, lighting, props and glows) to
# feed the big-map and minimap base textures. Driven by
# production/art/evernight/bake_minimap.py:
#   godot --path apps/client --rendering-method gl_compatibility \
#     --resolution 1760x1760 --script res://tests/evernight_map_capture.gd -- \
#     --out=<absolute png path>

const STAGE := preload("res://combat/combat_stage.gd")
const MAPS := "res://generated/maps.json"
const ASSETS := "res://generated/assets.json"
const MAP_ID := "map.embermoon_city"
const SELF_ID := "map-capture"


class CaptureLink extends Node:
	signal snapshot_received
	signal bulletin_received
	signal state_changed
	enum State { CONNECTING, JOINING, WAITING_TICKET, ONLINE, RETRYING, REJECTED }
	var state: int = State.ONLINE
	var self_id := "map-capture"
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
	var instance_id := "map-capture"
	var move_intent := Vector2.ZERO
	var attack_held := false

	func pending_drop_id() -> String:
		return ""


var out_path := ""
var size_px := 1760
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
		elif option.begins_with("--size="):
			size_px = int(option.trim_prefix("--size="))
	if out_path.is_empty():
		_fail("missing --out")
		_finish()
		return
	root.size = Vector2i(size_px, size_px)
	bundle = JSON.parse_string(FileAccess.get_file_as_string(MAPS))
	catalog = JSON.parse_string(FileAccess.get_file_as_string(ASSETS))
	if bundle.is_empty() or catalog.is_empty():
		_fail("generated maps.json/assets.json missing")
		_finish()
		return
	await _run()
	_finish()


func _self_state() -> Dictionary:
	return {
		"id": SELF_ID, "hp": 120, "max_hp": 120, "mp": 60, "max_mp": 60,
		"alive": true, "target": "", "swing": 0, "respawn": 0,
		"aim_x": 0.0, "aim_z": -1.0, "skill": "", "skill_cd": 0, "skill_cds": {},
		"buffs": [], "artifact_cd": 0, "auto": false, "duel": "",
		"growth": {
			"level": 1, "xp": 0, "xp_next": 100, "attack": 20, "defense": 8,
			"bag_capacity": 24, "bag": [], "equipped": "", "equipment": {},
			"currencies": {"gold": 0, "moon_essence": 0}, "skills": {}, "quickbar": ["", "", "", ""],
			"waypoints": ["waypoint.embermoon_city"], "town_bind": MAP_ID, "title": "", "guild": "",
			"pk_mode": "peace", "toggles": {}, "body": "male",
		},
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
	link.player_names[SELF_ID] = "守夜人"
	link.positions[SELF_ID] = Vector2(float(spawn[0]), float(spawn[1]))
	link.combat_players[SELF_ID] = _self_state()
	link.waypoints = ["waypoint.embermoon_city"]
	link.town_bind = MAP_ID
	var empty_bundle := bundle.duplicate()
	empty_bundle["maps"] = {}
	empty_bundle["npcs"] = {}
	empty_bundle["portals"] = {}
	empty_bundle["quests"] = {}
	stage = STAGE.new()
	stage.name = "MapCaptureStage"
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
	if hud != null:
		hud.visible = false
	for material: Variant in stage.get("_cutaway_materials"):
		if material is ShaderMaterial and String((material as ShaderMaterial).resource_name) != "Ground":
			(material as ShaderMaterial).set_shader_parameter("cutout_strength", 0.0)
	for node: Node in stage.find_children("Npc_*", "", true, false):
		(node as Node3D).visible = false
	for entry: Variant in (stage.get("players") as Dictionary).values():
		if entry is Dictionary and entry.get("actor") is Node3D:
			(entry["actor"] as Node3D).visible = false
	for light: Node in stage.find_children("*", "DirectionalLight3D", true, false):
		(light as DirectionalLight3D).directional_shadow_max_distance = 320.0
	var bounds := Vector2(176.0, 176.0)
	var minimap: Dictionary = layout.get("minimap", {})
	if not minimap.is_empty():
		bounds = Vector2(float(minimap.get("width_px", 1760)) * float(minimap.get("meters_per_px", 0.1)),
			float(minimap.get("height_px", 1760)) * float(minimap.get("meters_per_px", 0.1)))
	root.msaa_3d = Viewport.MSAA_2X
	_apply_camera(camera, bounds)
	for frame in 8:
		await process_frame
		_apply_camera(camera, bounds)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		_fail("no viewport image")
		return
	if image.get_width() != size_px or image.get_height() != size_px:
		image.resize(size_px, size_px, Image.INTERPOLATE_LANCZOS)
	var err := image.save_png(out_path)
	if err != OK:
		_fail("failed to save " + out_path)
		return
	print("EVERNIGHT_MAP_CAPTURE ", out_path, " ", image.get_width(), "x", image.get_height())


func _apply_camera(camera: Camera3D, bounds: Vector2) -> void:
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = bounds.y
	camera.near = 0.5
	camera.far = 800.0
	camera.position = Vector3(0.0, 240.0, 0.0)
	camera.look_at(Vector3.ZERO, Vector3(0.0, 0.0, -1.0))
	camera.current = true


func _fail(message: String) -> void:
	errors.append(message)
	push_error(message)


func _finish() -> void:
	if not errors.is_empty():
		for message in errors:
			printerr("EVERNIGHT_MAP_CAPTURE_ERROR ", message)
		quit(1)
		return
	quit(0)
