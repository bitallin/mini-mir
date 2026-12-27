extends SceneTree

# Multi-resolution visual capture for the inventory panel. Builds the real HUD
# with the compiled content bundle and a representative mid-game bag, opens the
# panel and writes one screenshot at the window resolution given by --size.

const HUD := preload("res://combat/combat_hud.gd")
const MAPS := "res://generated/maps.json"
const ASSETS := "res://generated/assets.json"
const MINIMAP := "res://generated/minimap_nightfall_ashroad.png"
const MAP_ID := "map.nightfall_ashroad"

var hud: Control
var canvas: CanvasLayer
var size := Vector2(960, 540)
var shots_dir := ""
var errors: Array[String] = []


func _initialize() -> void:
	await process_frame
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--size="):
			var parts := option.trim_prefix("--size=").split("x")
			if parts.size() == 2:
				size = Vector2(float(parts[0]), float(parts[1]))
		elif option.begins_with("--shots-dir="):
			shots_dir = option.trim_prefix("--shots-dir=")
	if shots_dir.is_empty():
		_fail("missing --shots-dir")
		_finish()
		return
	DirAccess.make_dir_recursive_absolute(shots_dir)
	var bundle: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MAPS))
	var bundle_assets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ASSETS))
	var assets: Dictionary = bundle_assets.get("assets", {}) if bundle_assets.get("assets") is Dictionary else {}
	var record: Dictionary = bundle["maps"][MAP_ID]
	canvas = CanvasLayer.new()
	root.add_child(canvas)
	hud = HUD.new()
	canvas.add_child(hud)
	hud.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var logical_size := root.get_visible_rect().size
	if logical_size.x < 1.0 or logical_size.y < 1.0:
		logical_size = size
	hud.size = logical_size
	print("VIEWPORT physical=%s logical=%s" % [str(DisplayServer.window_get_size()), str(logical_size)])
	hud.configure(record["layout"], "灰烬古道", load(MINIMAP) as Texture2D, _make_camera())
	hud.configure_growth(bundle.get("growth", {}).get(MAP_ID, {}))
	hud.configure_assets(assets)
	hud.configure_character(bundle.get("character", {}))
	hud.configure_skills(bundle.get("combat", {}).get(MAP_ID, {}))
	hud.configure_quests(bundle.get("quests", {}).get(MAP_ID, []), bundle.get("npcs", {}).get(MAP_ID, []))
	hud.configure_portals(bundle.get("portals", {}).get(MAP_ID, []))
	hud.set_online(true)
	hud.set_self_name("守夜人")
	hud.set_self_state(_state(), 18, 60, Vector2(-4, 18), Vector2(1, 0), false)
	await process_frame
	await process_frame
	if not hud.bag_open():
		hud.call("_toggle_bag")
	await process_frame
	await process_frame
	var bag: Control = hud.get("_bag")
	if bag == null or not bag.is_open():
		_fail("inventory panel did not open")
		_finish()
		return
	bag.call("_select_instance", "kit.7")
	await _capture("inventory")
	bag.handle_tap(bag.layout_rects().more.get_center())
	await _capture("details")
	bag.close_panel()
	hud.call("_pointer_press",hud.layout_rects().nav_slots[2].get_center(),-1,false)
	for index in 4:
		bag.handle_tap(bag.layout_rects().main_tabs[index].get_center())
		await _capture(["basic","special","fashion","attributes"][index])
	_finish()


func _capture(page: String) -> void:
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := shots_dir.path_join("%s_%dx%d.png" % [page, int(size.x), int(size.y)])
	if root.get_texture().get_image().save_png(path) != OK:
		_fail("could not save " + path)
	print("CAPTURE ",path)


func _make_camera() -> Camera3D:
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = 7.0
	camera.position = Vector3(-30.0, 20.0, 35.0)
	root.add_child(camera)
	camera.look_at(Vector3(-30.0, 0.5, 19.0), Vector3.UP)
	camera.current = true
	return camera


func _state() -> Dictionary:
	var bag_entries: Array = [
		{"id": "starter", "item": "item.moss_iron_spear", "count": 1},
		{"id": "kit.1", "item": "item.ashhide_vest", "enhance": 1, "count": 1},
		{"id": "kit.2", "item": "item.ashhide_helm", "count": 1},
		{"id": "kit.3", "item": "item.ashhide_boots", "count": 1},
		{"id": "kit.4", "item": "item.ashhide_belt", "count": 1},
		{"id": "kit.5", "item": "item.ashbead_amulet", "count": 1, "new": true},
		{"id": "kit.6", "item": "item.ashhide_bracer", "count": 1, "new": true},
		{"id": "kit.7", "item": "item.emberforged_bracer", "count": 1, "new": true,
			"affixes": [{"id": "affix.keen", "stat": "attack", "value": 4}]},
		{"id": "kit.8", "item": "item.ashcopper_ring", "count": 1, "new": true},
		{"id": "kit.9", "item": "item.ashcopper_ring", "count": 1, "new": true},
		{"id": "kit.10", "item": "item.emberforged_medal", "count": 1, "new": true, "perfect": true,
			"affixes": [{"id": "affix.butcher", "stat": "attack", "value": 6}]},
		{"id": "bag.1", "item": "item.health_potion", "count": 3, "new": true},
		{"id": "bag.2", "item": "item.greater_potion", "count": 1},
		{"id": "bag.3", "item": "item.ember_dust", "count": 6, "locked": true},
		{"id": "bag.4", "item": "item.night_tome", "count": 2},
		{"id": "bag.5", "item": "item.moon_shard", "count": 2},
	]
	return {
		"id": "self", "hp": 150, "max_hp": 193, "alive": true, "swing": 0, "respawn": 0,
		"growth": {
			"level": 5, "xp": 60, "xp_next": 260, "attack": 61, "defense": 14, "max_hp": 193,
			"equipped": "starter",
			"equipment": {"weapon": "starter", "armor": "kit.1", "helmet": "kit.2",
				"boots": "kit.3", "belt": "kit.4"},
			"currencies": {"gold": 108, "moon_essence": 2}, "bag_capacity": 220,
			"bag": bag_entries,
		},
	}


func _fail(message: String) -> void:
	errors.append(message)


func _finish() -> void:
	if errors.is_empty():
		print("PASS inventory visual")
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)
