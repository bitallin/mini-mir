extends SceneTree

const MAP_DATA = preload("res://map/map_data.gd")
const MAP_MARKERS = preload("res://map/map_markers.gd")
const MAP_PANEL = preload("res://combat/map_panel.gd")
const HUD = preload("res://combat/combat_hud.gd")
const CONNECTION = preload("res://networking/world_connection.gd")

var errors: Array[String] = []
var bundle: Dictionary = {}
var map_data: RefCounted


func _initialize() -> void:
	await process_frame
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://generated/maps.json"))
	if not parsed is Dictionary:
		_fail("maps.json could not be parsed")
		_finish()
		return
	bundle = parsed
	map_data = MAP_DATA.new()
	if not map_data.load_bundle(bundle):
		_fail("atlas bundle did not load")
		_finish()
		return
	_check_map_data()
	_check_dungeon_masks()
	_check_route_and_travel_rules()
	_check_markers()
	await _check_panel_layouts()
	await _check_panel_interactions()
	await _check_hud_map_integration()
	_check_connection_protocol()
	_finish()


func _finish() -> void:
	if errors.is_empty():
		print("PASS map, navigation and travel smoke")
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


func _fail(message: String) -> void:
	errors.append(message)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_fail(message)


func _panel_state(map_id: String, extras: Dictionary = {}) -> Dictionary:
	var state := {
		"map_id": map_id, "x": 0.0, "z": 20.0, "facing": Vector2(0, -1),
		"alive": true, "level": 1,
		"town_bind": map_id,
		"travel_cd": 0, "in_combat_lock": false,
		"bag": [{"id": "starter", "item": "item.moss_iron_spear"}],
		"currencies": {"gold": 100},
		"nav": {}, "nav_path": {}, "nav_active": false,
		"quest_targets": [],
		"monsters": [{"id": "m1", "name": "灰烬猎犬", "hp": 10, "max_hp": 10, "world_pos": Vector3(5, 0, 12), "boss": false}],
		"remotes": [{"id": "2", "name": "同行者 2", "world_pos": Vector3(-4, 0, 18)}],
	}
	for key: Variant in extras.keys():
		state[key] = extras[key]
	return state


func _check_map_data() -> void:
	_check(map_data.available(), "map data should be available")
	_check(map_data.continents.size() == 3, "expected three continents")
	_check(not map_data.atlas.has("waypoints"), "atlas should no longer carry waypoint data")
	_check(map_data.TRAVEL_MODES == ["direct", "town", "random"], "travel modes should be direct/town/random")
	_check(map_data.map_exists("map.frostfall_outpost"), "outpost map missing from atlas")
	_check(String(map_data.map_continent("map.frostfall_outpost")) == "continent.frostfall", "outpost continent mismatch")
	_check(map_data.map_category("map.frostfall_outpost") == "outpost", "outpost category mismatch")
	_check(map_data.category_label("city") == "主城", "category label mismatch")
	_check(int(map_data.map_level_range("map.frostfall_outpost")[0]) == 5, "outpost recommended level mismatch")
	for poi_map: String in map_data.pois_by_map.keys():
		for poi_entry: Variant in map_data.pois_by_map[poi_map]:
			if poi_entry is Dictionary:
				_check(String((poi_entry as Dictionary).get("kind", "")) != "waypoint", "waypoint POI should be removed")
	_check(map_data.portals_for_map("map.embermoon_wilds").size() >= 6, "wilds portals missing")
	_check(not map_data.portal("portal.outpost_to_city").is_empty(), "outpost portal missing")
	_check(String(map_data.portal_target_map("portal.outpost_to_city")) == "map.embermoon_city", "outpost portal target mismatch")
	_check(map_data.pois_for_map("map.embermoon_city").size() >= 13, "city POIs incomplete")
	var city_bounds: Rect2 = map_data.map_bounds("map.embermoon_city")
	_check(is_equal_approx(city_bounds.size.x, 176.0) and is_equal_approx(city_bounds.size.y, 176.0), "city bounds mismatch: %s" % city_bounds)
	var outpost_bounds: Rect2 = map_data.map_bounds("map.frostfall_outpost")
	_check(is_equal_approx(outpost_bounds.size.x, 72.0) and is_equal_approx(outpost_bounds.size.y, 56.0), "outpost bounds mismatch: %s" % outpost_bounds)
	var bonecrypt_spawn: Array = map_data.map_spawn("map.bonecrypt_2")
	_check(is_equal_approx(float(bonecrypt_spawn[0]), -34.0) and is_equal_approx(float(bonecrypt_spawn[1]), 0.0),
		"bonecrypt_2 spawn fallback mismatch: %s" % str(bonecrypt_spawn))
	_check(String(map_data.poi("poi.landmark.frost_spring").get("subtitle", "")) == "月泉",
		"landmark subtitle should be localized")
	_check(String(map_data.poi("poi.landmark.warden_arch").get("subtitle", "")) == "传送庭",
		"landmark subtitle localization mismatch for portal court")
	var point := Vector2(12.5, -7.25)
	var uv: Vector2 = map_data.world_to_map_uv("map.embermoon_city", point.x, point.y)
	var back: Vector2 = map_data.map_uv_to_world("map.embermoon_city", uv)
	_check(back.distance_to(point) < 0.001, "map uv roundtrip drifted: %s" % back)
	var continent_uv: Vector2 = map_data.continent_uv("map.embermoon_city", point.x, point.y)
	var rect: Array = map_data.map_rect("map.embermoon_city")
	_check(continent_uv.x >= float(rect[0]) - 0.001 and continent_uv.x <= float(rect[0]) + float(rect[2]) + 0.001,
		"continent uv out of map rect: %s" % continent_uv)
	var world_uv: Vector2 = map_data.map_world_uv("map.embermoon_city", point.x, point.y)
	_check(world_uv.x > 0.0 and world_uv.x < 1.0 and world_uv.y > 0.0 and world_uv.y < 1.0, "world uv invalid: %s" % world_uv)
	_check(not map_data.region_name("map.embermoon_city", 0.0, 8.0).is_empty(), "city region lookup failed")
	_check(map_data.in_forbid_region("map.crown_sanctum", 18.0, -10.0, "town"), "boss arena should forbid town travel")
	_check(not map_data.in_forbid_region("map.crown_sanctum", 0.0, 0.0, "town"), "non-arena point should allow town travel")
	_check(map_data.map_name("map.frostfall_outpost") == "凛风哨站", "outpost short name mismatch: %s" % map_data.map_name("map.frostfall_outpost"))
	_check(not map_data.map_texture_path("map.frostfall_outpost").is_empty(), "map texture path empty")
	_check(map_data.texture_for_path(map_data.map_texture_path("map.frostfall_outpost")) != null, "outpost minimap texture missing")
	_check(map_data.texture_for_path(map_data.world_art_path()) != null, "world atlas art missing")
	_check(map_data.texture_for_path(map_data.continent_art_path("continent.embermoon")) != null, "continent art missing")
	_check(map_data.travel_rule("direct").size() > 0, "direct travel rule missing")
	_check(map_data.item_name("item.return_scroll") == "回城卷轴", "return scroll item name mismatch")
	_check(map_data.item_name("item.random_scroll") == "随机传送卷轴", "random scroll item name mismatch")


func _check_route_and_travel_rules() -> void:
	var legion: Dictionary = map_data.plan_route("map.embermoon_city", "map.bonecrypt_4", 4)
	_check(bool(legion.get("ok", false)) and (legion.get("hops", []) as Array).size() == 4,
		"city -> Watch Legion should cross all four floors: %s" % legion)
	var chasm: Dictionary = map_data.plan_route("map.embermoon_city", "map.drowned_mire_4", 9)
	_check(bool(chasm.get("ok", false)) and (chasm.get("hops", []) as Array).size() == 4,
		"city -> Bone Chasm should cross all four floors: %s" % chasm)
	var chasm_gate: Dictionary = map_data.plan_route("map.embermoon_city", "map.drowned_mire_4", 5)
	_check(not bool(chasm_gate.get("ok", true)) and String(chasm_gate.get("reason", "")) == "level_too_low",
		"city -> Bone Chasm should be level gated below 6: %s" % chasm_gate)
	var forge: Dictionary = map_data.plan_route("map.embermoon_city", "map.cinder_forge_4", 13)
	_check(bool(forge.get("ok", false)) and (forge.get("hops", []) as Array).size() == 4,
		"city -> Cinder Forge should cross all four floors: %s" % forge)
	var forge_gate: Dictionary = map_data.plan_route("map.embermoon_city", "map.cinder_forge_4", 12)
	_check(not bool(forge_gate.get("ok", true)) and String(forge_gate.get("reason", "")) == "level_too_low",
		"city -> Cinder Forge should be level gated below 13: %s" % forge_gate)
	var frost: Dictionary = map_data.plan_route("map.embermoon_city", "map.frostcrow_keep_4", 16)
	_check(bool(frost.get("ok", false)) and (frost.get("hops", []) as Array).size() == 4,
		"city -> Frostcrow Keep should cross all four floors: %s" % frost)
	var frost_gate: Dictionary = map_data.plan_route("map.embermoon_city", "map.frostcrow_keep_4", 15)
	_check(not bool(frost_gate.get("ok", true)) and String(frost_gate.get("reason", "")) == "level_too_low",
		"city -> Frostcrow Keep should be level gated below 16: %s" % frost_gate)
	var eclipse: Dictionary = map_data.plan_route("map.embermoon_city", "map.abyssal_moonwell_4", 19)
	_check(bool(eclipse.get("ok", false)) and (eclipse.get("hops", []) as Array).size() == 4,
		"city -> Eclipse Mausoleum should cross all four floors: %s" % eclipse)
	var eclipse_gate: Dictionary = map_data.plan_route("map.embermoon_city", "map.abyssal_moonwell_4", 18)
	_check(not bool(eclipse_gate.get("ok", true)) and String(eclipse_gate.get("reason", "")) == "level_too_low",
		"city -> Eclipse Mausoleum should be level gated below 19: %s" % eclipse_gate)
	var route: Dictionary = map_data.plan_route("map.embermoon_wilds", "map.bonecrypt_2", 4)
	_check(bool(route.get("ok", false)) and (route.get("hops", []) as Array).size() == 2,
		"wilds -> bonecrypt_2 should be two hops at level 4: %s" % route)
	var blocked: Dictionary = map_data.plan_route("map.embermoon_wilds", "map.bonecrypt_2", 1)
	_check(not bool(blocked.get("ok", true)) and String(blocked.get("reason", "")) == "level_too_low",
		"wilds -> bonecrypt_2 should be level gated at level 1: %s" % blocked)
	_check(bool(map_data.plan_route("map.embermoon_city", "map.embermoon_city", 1).get("ok", false)), "same map route should succeed")
	_check(String(map_data.plan_route("map.embermoon_city", "map.ghost", 1).get("reason", "")) == "unreachable", "unknown route should be unreachable")
	var outpost_route: Dictionary = map_data.plan_route("map.frostfall_outpost", "map.embermoon_city", 5)
	_check(bool(outpost_route.get("ok", false)) and (outpost_route.get("hops", []) as Array).size() == 1,
		"outpost -> city should be one portal hop: %s" % outpost_route)
	_check(not bool(map_data.plan_route("map.frostfall_outpost", "map.embermoon_city", 1).get("ok", true)),
		"outpost portal should be level gated at level 1")

	var bag_with_scrolls := [{"id": "s1", "item": "item.return_scroll", "count": 2}]
	var town_scroll: Dictionary = map_data.travel_cost_preview("town", false, bag_with_scrolls, {"gold": 100})
	_check(bool(town_scroll.get("has_item", false)) and String(town_scroll.get("item", "")) == "item.return_scroll",
		"town travel should prefer return scroll: %s" % town_scroll)
	var town_gold: Dictionary = map_data.travel_cost_preview("town", false, [], {"gold": 100})
	_check(not bool(town_gold.get("has_item", true)) and int(town_gold.get("gold", 0)) == 25,
		"town travel without scroll should cost 25 gold: %s" % town_gold)
	var direct_local: Dictionary = map_data.travel_cost_preview("direct", false, [], {"gold": 100})
	_check(int(direct_local.get("gold", 0)) == 20, "local direct travel cost should be 20")
	var direct_cross: Dictionary = map_data.travel_cost_preview("direct", true, [], {"gold": 100})
	_check(int(direct_cross.get("gold", 0)) == 45, "cross-continent direct travel cost should be 45")
	_check(map_data.travel_block_reason("random", false, [], {"gold": 100}, 0, false, "map.embermoon_city", 0.0, 20.0) == "mode_forbidden",
		"random travel in city should be forbidden")
	_check(map_data.travel_block_reason("town", false, [], {"gold": 0}, 0, false, "map.embermoon_city", 0.0, 20.0) == "travel_cost",
		"empty purse should block town travel")
	_check(map_data.travel_block_reason("town", false, [], {"gold": 100}, 120, false, "map.embermoon_city", 0.0, 20.0) == "travel_cooldown",
		"cooldown should block travel")
	_check(map_data.travel_block_reason("town", false, [], {"gold": 100}, 0, true, "map.embermoon_city", 0.0, 20.0) == "in_combat",
		"combat lock should block travel")
	_check(map_data.travel_block_reason("town", false, [], {"gold": 100}, 0, false, "map.crown_sanctum", 18.0, -10.0) == "no_teleport_zone",
		"boss arena should block travel")
	_check(map_data.travel_block_reason("direct", false, [], {"gold": 100}, 0, false, "map.crown_sanctum", 18.0, -10.0) == "no_teleport_zone",
		"boss arena should block direct travel")
	_check(map_data.travel_block_reason("direct", true, [], {"gold": 30}, 0, false, "map.embermoon_city", 0.0, 20.0) == "travel_cost",
		"cross-continent direct travel should require 45 gold")
	_check(map_data.travel_block_reason("direct", true, [], {"gold": 45}, 0, false, "map.embermoon_city", 0.0, 20.0) == "",
		"cross-continent direct travel should be available with 45 gold")
	_check(map_data.travel_block_reason("random", false, [], {"gold": 100}, 0, false, "map.embermoon_wilds", -24.0, -8.0) == "",
		"wild random travel should be available")


func _check_markers() -> void:
	var filters: Dictionary = MAP_MARKERS.default_filters()
	var all_pois: Array[Dictionary] = MAP_MARKERS.filtered_pois(map_data, "map.embermoon_city", filters)
	_check(all_pois.size() >= 13, "filtered city POIs incomplete")
	filters["npc"] = false
	var no_npc: Array[Dictionary] = MAP_MARKERS.filtered_pois(map_data, "map.embermoon_city", filters)
	_check(no_npc.size() == all_pois.size() - 5, "NPC filter did not hide five NPCs")
	for poi in no_npc:
		_check(String(poi.get("kind", "")) != "npc", "NPC POI leaked through filter")
	var state := _panel_state("map.embermoon_city", {"pins": [
		{"id": "pin.1", "map_id": "map.embermoon_city", "x": 3.0, "z": 4.0, "label": "标记", "summary": ""},
	]})
	var markers: Array[Dictionary] = MAP_MARKERS.build_markers(map_data, "map.embermoon_city", state, MAP_MARKERS.default_filters(), true)
	var kinds: Dictionary = {}
	for marker in markers:
		kinds[String(marker.get("kind", ""))] = true
	for expected in ["npc", "portal", "monster", "landmark", "pin", "teammate"]:
		_check(kinds.has(expected), "marker kinds missing " + expected)
	_check(not kinds.has("waypoint"), "waypoint markers should be removed")
	var sanctum_state := _panel_state("map.crown_sanctum", {"pins": []})
	var sanctum_markers: Array[Dictionary] = MAP_MARKERS.build_markers(map_data, "map.crown_sanctum", sanctum_state, MAP_MARKERS.default_filters(), false)
	var sanctum_has_boss := false
	for marker in sanctum_markers:
		if String(marker.get("kind", "")) == "boss":
			sanctum_has_boss = true
	_check(sanctum_has_boss, "boss marker missing on crown sanctum")
	var preview_markers: Array[Dictionary] = MAP_MARKERS.build_markers(map_data, "map.frostfall_outpost", state, MAP_MARKERS.default_filters(), false)
	var preview_has_pin := false
	for marker in preview_markers:
		if String(marker.get("kind", "")) == "pin":
			preview_has_pin = true
	_check(not preview_has_pin, "pin from another map leaked into preview")


func _check_dungeon_masks() -> void:
	for id: String in map_data.maps_meta:
		if map_data.map_category(id) != "dungeon":
			continue
		var layout: Dictionary = map_data.map_layout(id)
		var bounds: Rect2 = map_data.map_bounds(id)
		var mask := preload("res://map/dungeon_mask.gd").build(layout, bounds)
		_check(mask != null, "missing dungeon floor " + id)
		if mask == null:
			continue
		if id == "map.cinder_forge_2":
			# The 8 m wide entrance corridor has a 0.4 m body clearance on both sides.
			for z in [0.0, 3.2, 3.9, -6.0]:
				var uv: Vector2 = map_data.world_to_map_uv(id, -18.0, z)
				var visible_floor := mask.get_pixelv(Vector2i(uv * Vector2(mask.get_size()))).r > 0.5
				_check(visible_floor == (absf(z) < 3.6), "wrong entrance clearance at z=%s" % z)
		for obstacle: Dictionary in layout["blockers"]:
			var pos: Array = obstacle["center_xz"]
			var uv: Vector2 = map_data.world_to_map_uv(id, pos[0], pos[1])
			if Rect2(0, 0, 1, 1).has_point(uv):
				_check(mask.get_pixelv(Vector2i(uv * Vector2(mask.get_size()))).r < 0.5, "exposed obstacle " + id)
		for anchor: Dictionary in layout["anchors"]:
			if anchor["role"] == "spawn":
				var pos: Array = anchor["position_xz"]
				var uv: Vector2 = map_data.world_to_map_uv(id, pos[0], pos[1])
				_check(mask.get_pixelv(Vector2i(uv * Vector2(mask.get_size()))).r > 0.5, "hidden spawn " + id)


func _check_panel_layouts(map_id: String = "map.embermoon_city") -> void:
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var panel: Control = MAP_PANEL.new()
	layer.add_child(panel)
	panel.configure(map_data)
	panel.clear_pins()
	var matrices := [
		{"size": Vector2(960, 540), "area": Rect2(0, 0, 960, 540)},
		{"size": Vector2(844, 390), "area": Rect2(0, 0, 844, 390)},
		{"size": Vector2(1280, 720), "area": Rect2(0, 0, 1280, 720)},
		{"size": Vector2(1024, 768), "area": Rect2(44, 0, 980, 768)},
		{"size": Vector2(740, 360), "area": Rect2(0, 0, 740, 360)},
	]
	for matrix in matrices:
		var area: Rect2 = matrix["area"]
		panel.size = area.size
		panel.set_safe_area(area)
		panel.open_panel(_panel_state(map_id))
		await process_frame
		var rects: Dictionary = panel.layout_rects()
		var quick_view: Rect2 = rects["map_view"]
		var side: Rect2 = rects["sidebar"]
		_check(quick_view.size.x >= 3.0 * side.size.x and is_equal_approx(quick_view.size.y, side.size.y),
			"map should occupy the full height and at least three quarters of the content width")
		var header: Array[Rect2] = [rects["toolbar"], rects["query"], rects["collapse"], rects["coords"], rects["close"]]
		header.append_array(rects["tabs"])
		for i in header.size():
			_check(header[i].end.y <= quick_view.position.y, "header overlaps map")
			for j in range(i):
				_check(not header[i].intersects(header[j]), "overlapping map header controls")
		for chip: Dictionary in rects["filter_chips"]:
			_check(rects["filters_panel"].encloses(chip["rect"]), "filter outside quick menu")
		var quick_parts: Array[Rect2] = [rects["filters_panel"]]
		for key in ["browse", "town", "random", "destinations"]:
			var button: Rect2 = rects[key]
			_check((rects["sidebar"] as Rect2).grow(0.1).encloses(button), key + " outside quick menu")
			for other in quick_parts:
				_check(not button.intersects(other), key + " overlaps quick menu")
			quick_parts.append(button)
		panel.handle_tap(rects["browse"].get_center())
		rects = panel.layout_rects()
		_check(rects["map_view"] == quick_view, "opening places must not move the map")
		var panel_rect: Rect2 = rects["panel"]
		if not area.grow(1.0).encloses(panel_rect):
			_fail("panel %s leaves area %s at %s" % [panel_rect, area, matrix["size"]])
		var parts := ["close", "query", "map_view", "toolbar", "coords", "zoom_out", "zoom_in", "locate",
			"stop_nav", "town", "random", "destinations", "nav_status", "filters_panel", "list_panel",
			"details_panel", "action_1", "action_2", "action_3"]
		for key in parts:
			if not panel_rect.grow(1.0).encloses(rects[key]):
				_fail("layout part %s outside panel at %s" % [key, matrix["size"]])
		for row_rect: Rect2 in rects["list_rows"]:
			if not (rects["list_panel"] as Rect2).grow(1.0).encloses(row_rect):
				_fail("list row outside list panel at %s" % matrix["size"])
		for action_key in ["action_1", "action_2", "action_3"]:
			if not (rects["details_panel"] as Rect2).grow(1.0).encloses(rects[action_key]):
				_fail("%s outside details panel at %s" % [action_key, matrix["size"]])
		var occupied: Array[Rect2] = [rects["filters_panel"], rects["list_panel"], rects["details_panel"]]
		for key in ["town", "random", "destinations"]:
			var button: Rect2 = rects[key]
			_check((rects["sidebar"] as Rect2).grow(0.1).encloses(button), key + " outside sidebar")
			for other in occupied:
				_check(not button.intersects(other), key + " overlaps sidebar content")
			occupied.append(button)
		var view: Rect2 = rects["map_view"]
		var labels: Array[Rect2] = []
		var icons: Array[Rect2] = [Rect2(view.get_center() + Vector2(-10, 12), Vector2(20, 20))]
		var label: Rect2 = panel._place_label(view, view.get_center(), 12, Vector2(90, 16), labels, icons)
		_check(label.has_area() and view.encloses(label) and not label.intersects(icons[0]),
			"map label should move away from a nearby icon")
		if (rects["tabs"] as Array).size() != 3:
			_fail("expected three layer tabs")
		if (rects["filter_chips"] as Array).size() != 6:
			_fail("expected six filter chips")
		if (rects["list_rows"] as Array).size() != 5:
			_fail("expected five list rows")
		_check_floor_framing(panel, quick_view)
		panel.close_panel(false)
	await process_frame
	layer.queue_free()


func _check_floor_framing(panel: Control, view: Rect2) -> void:
	# The forge is asymmetric. Fitting around the world origin leaves a large empty band.
	var id := "map.cinder_forge_2"
	panel.open_panel(_panel_state(id))
	var geo: Dictionary = panel._layer_geometry("map")
	var west: Vector2 = panel._map_world_to_screen(geo, id, -43.5, 0)
	var east: Vector2 = panel._map_world_to_screen(geo, id, 70.5, 0)
	_check(view.has_point(west) and view.has_point(east), "forge edges clipped")
	_check(east.x - west.x > view.size.x * 0.9, "forge has excessive horizontal margins")
	_check(absf((east.x + west.x) * 0.5 - view.get_center().x) < 1, "forge floor not centered")
	var anchor: Vector2 = panel._map_world_to_screen(geo, id, -6, 0)
	panel._zoom_layer("map", 2.0, anchor)
	var after: Vector2 = panel._map_world_to_screen(panel._layer_geometry("map"), id, -6, 0)
	_check(anchor.distance_to(after) < 1, "zoom drifted from the touch position")


func _find_chip(rects: Dictionary, key: String) -> Rect2:
	for chip: Dictionary in rects["filter_chips"]:
		if String(chip["key"]) == key:
			return chip["rect"]
	return Rect2()


func _find_action_rect(rects: Dictionary, index: int) -> Rect2:
	return rects["action_%d" % (index + 1)]


func _check_panel_interactions() -> void:
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var panel: Control = MAP_PANEL.new()
	layer.add_child(panel)
	panel.size = Vector2(960, 540)
	panel.set_safe_area(Rect2(0, 0, 960, 540))
	panel.configure(map_data)
	panel.clear_pins()
	var nav_signals: Array[Array] = []
	var travel_signals: Array[Array] = []
	var cancel_count := [0]
	panel.navigate_requested.connect(func(target_map: String, x: float, z: float) -> void:
		nav_signals.append([target_map, x, z]))
	panel.travel_requested.connect(func(mode: String, target_map: String) -> void:
		travel_signals.append([mode, target_map]))
	panel.nav_cancel_requested.connect(func() -> void:
		cancel_count[0] += 1)
	panel.open_panel(_panel_state("map.embermoon_city"))
	await process_frame
	var rects: Dictionary = panel.layout_rects()

	# Category filters.
	var boss_chip := _find_chip(rects, "boss")
	panel.handle_tap(boss_chip.get_center())
	_check(not bool(panel.filters.get("boss", true)), "boss filter chip did not toggle off")
	panel.handle_tap(boss_chip.get_center())
	_check(bool(panel.filters.get("boss", true)), "boss filter chip did not toggle on")
	for key in ["npc", "portal"]:
		panel.handle_tap(_find_chip(rects, key).get_center())
	panel.handle_tap(_find_chip(rects, "all").get_center())
	for key in MAP_MARKERS.FILTER_ORDER:
		_check(bool(panel.filters.get(key, false)), "all filter did not restore " + key)

	# POI list selection and navigation.
	_check(panel._quick_menu(), "map should start with the quick menu")
	panel.handle_tap(rects["browse"].get_center())
	_check(not panel._quick_menu(), "places should reveal the list")
	panel.handle_tap(rects["collapse"].get_center())
	_check(panel._quick_menu(), "collapse should restore the quick menu")
	panel.handle_tap(rects["browse"].get_center())
	rects = panel.layout_rects()
	panel.set("list_page", 0)
	var entries: Array = panel.call("_list_entries")
	_check(entries.size() > 3, "city list entries missing")
	var npc_index := -1
	for index in entries.size():
		if String(entries[index].get("id", "")).begins_with("poi.npc."):
			npc_index = index
			break
	_check(npc_index >= 0, "npc entry missing from list")
	if npc_index >= 0 and npc_index < 5:
		panel.handle_tap((rects["list_rows"][npc_index] as Rect2).get_center())
		var selection: Dictionary = panel.call("_selection")
		_check(String(selection.get("kind", "")) == "npc", "list tap did not select NPC")
		var actions: Array = selection.get("actions", [])
		_check(actions.size() >= 1 and String(actions[0].get("key", "")) == "navigate", "NPC actions missing navigate")
		panel.handle_tap(_find_action_rect(rects, 0).get_center())
		_check(nav_signals.size() == 1, "NPC navigate did not emit once")
		if nav_signals.size() == 1:
			_check(String(nav_signals[0][0]) == "map.embermoon_city", "same-map navigate should target current map")
			var npc_poi: Dictionary = map_data.poi(String(entries[npc_index].get("id", "")))
			var npc_pos: Array = npc_poi.get("position_xz", [0.0, 0.0])
			_check(absf(float(nav_signals[0][1]) - float(npc_pos[0])) < 0.01 and absf(float(nav_signals[0][2]) - float(npc_pos[1])) < 0.01,
				"NPC navigate coordinates mismatch")
		nav_signals.clear()

	# Portal POI: cross-map primary route and local entrance path.
	panel.select_poi_id("poi.portal.city_to_wild")
	var portal_selection: Dictionary = panel.call("_selection")
	var portal_actions: Array = portal_selection.get("actions", [])
	_check(portal_actions.size() == 3, "portal selection should expose three actions")
	if portal_actions.size() >= 2:
		panel.handle_tap(_find_action_rect(rects, 0).get_center())
		_check(nav_signals.size() == 1 and String(nav_signals[0][0]) == "map.embermoon_wilds",
			"portal primary action should navigate to target map: %s" % [nav_signals])
		var wild_spawn: Array = map_data.map_spawn("map.embermoon_wilds")
		if nav_signals.size() == 1:
			_check(absf(float(nav_signals[0][1]) - float(wild_spawn[0])) < 0.01 and absf(float(nav_signals[0][2]) - float(wild_spawn[1])) < 0.01,
				"portal target should use destination spawn position")
		nav_signals.clear()
		panel.handle_tap(_find_action_rect(rects, 1).get_center())
		_check(nav_signals.size() == 1 and String(nav_signals[0][0]) == "map.embermoon_city",
			"portal entrance action should target current map")
		nav_signals.clear()

	# Direct map selection needs a confirmation tap; hidden and level-gated maps are denied.
	_check(panel.call("_travel_reason", "direct", "map.phase0_fixture", false) == "unknown_map",
		"hidden map should be rejected for direct travel")
	_check(panel.call("_travel_reason", "direct", "map.frostfall_outpost", true) == "level_too_low",
		"level-gated map should be rejected for direct travel")
	panel.handle_tap((rects["destinations"] as Rect2).get_center())
	_check(String(panel.list_mode) == "destinations", "destinations button did not open the destination list")
	rects = panel.layout_rects()
	panel.set("list_page", 0)
	var destination_entries: Array = panel.call("_list_entries")
	_check(destination_entries.size() == 25, "destination list should expose every visible map, got %d" % destination_entries.size())
	var locked_index := -1
	for index in destination_entries.size():
		if String(destination_entries[index].get("id", "")) == "map:map.bonecrypt_1":
			locked_index = index
			break
	_check(locked_index >= 0, "bonecrypt destination missing from destination list")
	if locked_index >= 0:
		if locked_index >= 5:
			panel.set("list_page", locked_index - 4)
		panel.handle_tap((rects["list_rows"][locked_index - int(panel.list_page)] as Rect2).get_center())
		var locked_selection: Dictionary = panel.call("_selection")
		_check(String(locked_selection.get("kind", "")) == "map", "destination row did not select the map")
		var locked_actions: Array = locked_selection.get("actions", [])
		if locked_actions.size() >= 3:
			_check(String(locked_actions[2].get("key", "")) == "travel", "map selection should expose direct travel action")
			_check(not bool(locked_actions[2].get("enabled", true)), "level-gated destination should disable direct travel")
		panel.handle_tap(_find_action_rect(rects, 2).get_center())
		_check(travel_signals.is_empty(), "disabled direct travel action emitted travel")
		_check(String(panel.get("_toast_text")).length() > 0, "disabled direct travel action should toast")
	panel.open_panel(_panel_state("map.embermoon_city"))
	await process_frame
	rects = panel.layout_rects()
	panel.handle_tap((rects["destinations"] as Rect2).get_center())
	rects = panel.layout_rects()
	panel.set("list_page", 0)
	destination_entries = panel.call("_list_entries")
	var wilds_index := -1
	for index in destination_entries.size():
		if String(destination_entries[index].get("id", "")) == "map:map.embermoon_wilds":
			wilds_index = index
			break
	_check(wilds_index >= 0, "wilds destination missing from destination list")
	if wilds_index >= 0:
		if wilds_index >= 5:
			panel.set("list_page", wilds_index - 4)
		panel.handle_tap((rects["list_rows"][wilds_index - int(panel.list_page)] as Rect2).get_center())
		var direct_selection: Dictionary = panel.call("_selection")
		var direct_actions: Array = direct_selection.get("actions", [])
		_check(direct_actions.size() == 3 and String(direct_actions[2].get("key", "")) == "travel",
			"map selection should expose direct travel action")
		if direct_actions.size() == 3:
			_check(bool(direct_actions[2].get("enabled", false)), "level-appropriate map should be teleportable")
			_check(String(direct_actions[2].get("label", "")) == "传送到此处", "direct travel action label mismatch")
		panel.handle_tap(_find_action_rect(rects, 2).get_center())
		_check(travel_signals.is_empty(), "direct travel should not fire on the first confirmation tap")
		_check(String(panel.get("_armed_action")) != "", "direct travel button did not arm")
		panel.handle_tap(_find_action_rect(rects, 2).get_center())
		_check(travel_signals.size() == 1 and String(travel_signals[0][0]) == "direct" \
			and String(travel_signals[0][1]) == "map.embermoon_wilds", "direct travel signal mismatch: %s" % [travel_signals])
		travel_signals.clear()
	panel.handle_tap((rects["destinations"] as Rect2).get_center())
	_check(String(panel.list_mode) == "destinations", "destinations button did not reopen the destination list")
	panel.handle_tap((rects["destinations"] as Rect2).get_center())
	_check(String(panel.list_mode) == "default", "destinations button did not toggle off")

	# Toolbar travel buttons and their local guards.
	panel.open_panel(_panel_state("map.embermoon_city"))
	await process_frame
	rects = panel.layout_rects()
	panel.handle_tap((rects["town"] as Rect2).get_center())
	_check(travel_signals.is_empty(), "town travel fired before confirmation")
	panel.handle_tap((rects["town"] as Rect2).get_center())
	_check(travel_signals.size() == 1 and String(travel_signals[0][0]) == "town", "town travel did not emit")
	travel_signals.clear()
	panel.handle_tap((rects["random"] as Rect2).get_center())
	_check(travel_signals.is_empty(), "random travel in city should be blocked")
	_check(String(panel.get("_toast_text")).length() > 0, "random travel in city should toast")
	panel.set_state(_panel_state("map.embermoon_city", {"travel_cd": 600}))
	panel.handle_tap((rects["town"] as Rect2).get_center())
	_check(travel_signals.is_empty(), "cooldown should block town travel")
	panel.set_state(_panel_state("map.embermoon_wilds", {"x": -24.0, "z": -8.0, "town_bind": "map.embermoon_city"}))
	panel.open_panel(_panel_state("map.embermoon_wilds", {"x": -24.0, "z": -8.0, "town_bind": "map.embermoon_city"}))
	await process_frame
	rects = panel.layout_rects()
	panel.handle_tap((rects["random"] as Rect2).get_center())
	panel.handle_tap((rects["random"] as Rect2).get_center())
	_check(travel_signals.size() == 1 and String(travel_signals[0][0]) == "random", "random travel in wilds did not emit")
	travel_signals.clear()

	# Layer switching: continent -> map preview -> world -> continent.
	panel.open_panel(_panel_state("map.embermoon_city"))
	await process_frame
	rects = panel.layout_rects()
	panel.handle_tap((rects["tabs"][1] as Rect2).get_center())
	_check(String(panel.layer) == "continent", "continent tab did not switch layer")
	var continent_entries: Array = panel.call("_list_entries")
	_check(continent_entries.size() >= 6, "embermoon continent should list its regions")
	panel.set("list_page", 0)
	var wild_row := -1
	for index in continent_entries.size():
		if String(continent_entries[index].get("id", "")) == "map:map.embermoon_wilds":
			wild_row = index
			break
	_check(wild_row >= 0, "wilds row missing in continent list")
	if wild_row >= 0:
		if wild_row >= 5:
			panel.set("list_page", wild_row - 4)
		panel.handle_tap((rects["list_rows"][wild_row - int(panel.list_page)] as Rect2).get_center())
		_check(String(panel.selected_id) == "map:map.embermoon_wilds", "continent map row did not select map")
		var map_selection: Dictionary = panel.call("_selection")
		var map_actions: Array = map_selection.get("actions", [])
		_check(map_actions.size() >= 2, "map selection actions missing")
		panel.handle_tap(_find_action_rect(rects, 0).get_center())
		_check(String(panel.layer) == "map" and String(panel.selected_map_id) == "map.embermoon_wilds",
			"view-map action did not open preview map")
		_check((panel.call("_markers") as Array).size() > 0, "preview map markers missing")
	panel.handle_tap((rects["tabs"][1] as Rect2).get_center())
	await process_frame
	rects = panel.layout_rects()
	panel.set("list_page", 0)
	continent_entries = panel.call("_list_entries")
	var forge_row := -1
	for index in continent_entries.size():
		if String(continent_entries[index].get("id", "")) == "map:map.cinder_forge_1":
			forge_row = index
			break
	_check(forge_row >= 0, "cinder forge row missing")
	if forge_row >= 0:
		if forge_row >= 5:
			panel.set("list_page", forge_row - 4)
		panel.handle_tap((rects["list_rows"][forge_row - int(panel.list_page)] as Rect2).get_center())
		var forge_selection: Dictionary = panel.call("_selection")
		var forge_actions: Array = forge_selection.get("actions", [])
		if forge_actions.size() >= 2:
			_check(not bool(forge_actions[1].get("enabled", true)), "level-gated map navigate should be disabled")
		panel.handle_tap(_find_action_rect(rects, 1).get_center())
		_check(nav_signals.is_empty(), "disabled map navigate emitted")
		_check(String(panel.get("_toast_text")).contains("等级不足"), "level-gated map should toast level too low")
	panel.handle_tap((rects["tabs"][2] as Rect2).get_center())
	_check(String(panel.layer) == "world", "world tab did not switch layer")
	var world_entries: Array = panel.call("_list_entries")
	_check(world_entries.size() == 3, "world should list three continents")
	panel.set("list_page", 0)
	var frost_row := -1
	for index in world_entries.size():
		if String(world_entries[index].get("id", "")) == "continent:continent.frostfall":
			frost_row = index
			break
	_check(frost_row >= 0, "frostfall row missing in world list")
	if frost_row >= 0:
		panel.handle_tap((rects["list_rows"][frost_row] as Rect2).get_center())
		var cont_selection: Dictionary = panel.call("_selection")
		var cont_actions: Array = cont_selection.get("actions", [])
		_check(cont_actions.size() == 1 and bool(cont_actions[0].get("enabled", false)), "frostfall continent should be enterable")
		panel.handle_tap(_find_action_rect(rects, 0).get_center())
		_check(String(panel.layer) == "continent" and String(panel.selected_continent_id) == "continent.frostfall",
			"enter continent action failed")
		var frost_entries: Array = panel.call("_list_entries")
		_check(frost_entries.size() == 1 and String(frost_entries[0].get("id", "")) == "map:map.frostfall_outpost",
			"frostfall continent should list outpost")
	panel.handle_tap((rects["tabs"][2] as Rect2).get_center())
	await process_frame
	rects = panel.layout_rects()
	panel.set("list_page", 0)
	var drowned_row := -1
	for index in world_entries.size():
		if String(world_entries[index].get("id", "")) == "continent:continent.drowned":
			drowned_row = index
			break
	if drowned_row >= 0:
		panel.handle_tap((rects["list_rows"][drowned_row] as Rect2).get_center())
		panel.handle_tap(_find_action_rect(rects, 0).get_center())
		_check(String(panel.layer) == "world", "locked continent should not be entered")
		_check(String(panel.get("_toast_text")).length() > 0, "locked continent should toast")

	# Cross-continent direct travel from the destination list.
	panel.open_panel(_panel_state("map.embermoon_city", {"level": 5}))
	await process_frame
	rects = panel.layout_rects()
	panel.handle_tap((rects["destinations"] as Rect2).get_center())
	rects = panel.layout_rects()
	panel.set("list_page", 0)
	var cross_entries: Array = panel.call("_list_entries")
	var outpost_index := -1
	for index in cross_entries.size():
		if String(cross_entries[index].get("id", "")) == "map:map.frostfall_outpost":
			outpost_index = index
			break
	_check(outpost_index >= 0, "outpost destination missing from destination list")
	if outpost_index >= 0:
		panel.set("list_page", maxi(0, outpost_index - 4))
		panel.handle_tap((rects["list_rows"][outpost_index - int(panel.list_page)] as Rect2).get_center())
		var cross_selection: Dictionary = panel.call("_selection")
		var cross_actions: Array = cross_selection.get("actions", [])
		var cross_lines: Array = cross_selection.get("lines", [])
		var cross_hint := false
		for line: Variant in cross_lines:
			if line is Dictionary and String((line as Dictionary).get("text", "")).contains("跨大陆"):
				cross_hint = true
		_check(cross_hint, "cross-continent map selection should show the cross-continent hint")
		if cross_actions.size() >= 3:
			_check(bool(cross_actions[2].get("enabled", false)), "level-qualified cross-continent map should be available")
			_check(String(cross_actions[2].get("label", "")) == "传送到此处", "direct travel action label mismatch")
		panel.handle_tap(_find_action_rect(rects, 2).get_center())
		panel.handle_tap(_find_action_rect(rects, 2).get_center())
		_check(travel_signals.size() == 1 and String(travel_signals[0][0]) == "direct" \
			and String(travel_signals[0][1]) == "map.frostfall_outpost", "cross-continent direct travel signal mismatch")
		travel_signals.clear()

	# Cursor point, pins, zoom, pan, locate and stop navigation.
	panel.open_panel(_panel_state("map.embermoon_city"))
	await process_frame
	rects = panel.layout_rects()
	var view: Rect2 = rects["map_view"]
	panel.handle_tap(view.position + view.size * Vector2(0.59, 0.61))
	var cursor_selection: Dictionary = panel.call("_selection")
	_check(String(cursor_selection.get("kind", "")) == "cursor", "tap on empty map should place cursor")
	var cursor_actions: Array = cursor_selection.get("actions", [])
	_check(cursor_actions.size() == 2, "cursor actions should include navigate and pin")
	panel.handle_tap(_find_action_rect(rects, 1).get_center())
	_check(panel.pins_snapshot().size() == 1, "pin action did not add a pin")
	panel.set("list_page", 0)
	var with_pin_entries: Array = panel.call("_list_entries")
	_check(String(with_pin_entries[0].get("type", "")) == "pin_row", "pin should be first list row")
	panel.handle_tap((rects["list_rows"][0] as Rect2).get_center())
	var pin_selection: Dictionary = panel.call("_selection")
	_check(String(pin_selection.get("kind", "")) == "pin", "pin row did not select pin")
	panel.handle_tap(_find_action_rect(rects, 1).get_center())
	_check(panel.pins_snapshot().is_empty(), "remove pin action failed")
	panel.handle_tap(view.position + view.size * Vector2(0.59, 0.61))
	panel.handle_tap(_find_action_rect(rects, 0).get_center())
	_check(nav_signals.size() == 1, "cursor navigate did not emit")
	nav_signals.clear()

	var old_zoom := float(panel.get("_zoom").get("map", 1.0))
	panel.handle_tap((rects["zoom_in"] as Rect2).get_center())
	_check(float(panel.get("_zoom").get("map", 1.0)) > old_zoom, "zoom-in button did not zoom")
	panel.handle_wheel(view.get_center(), MOUSE_BUTTON_WHEEL_DOWN)
	_check(float(panel.get("_zoom").get("map", 1.0)) > old_zoom, "wheel zoom out returned past initial zoom")
	panel.handle_press(view.get_center(), 1)
	panel.handle_drag(view.get_center() + Vector2(50, 30), 1)
	panel.handle_release(view.get_center() + Vector2(50, 30), 1)
	_check(((panel.get("_pan") as Dictionary).get("map", Vector2.ZERO) as Vector2).length() > 0.5, "drag did not pan the map")
	panel.handle_tap((rects["locate"] as Rect2).get_center())
	_check(String(panel.selected_map_id) == "map.embermoon_city" and String(panel.selected_id) == "",
		"locate did not return to the current map")
	_check(absf(float(panel.get("_zoom").get("map", 1.0)) - 2.0) < 0.01, "locate should zoom to the player")

	# Coordinate keypad.
	panel.open_panel(_panel_state("map.embermoon_city"))
	await process_frame
	rects = panel.layout_rects()
	panel.handle_tap((rects["query"] as Rect2).get_center())
	_check(bool(panel.keypad_open), "query button did not open keypad")
	panel.set_query_fields("10", "8")
	var confirm_rect := Rect2()
	for entry: Dictionary in rects["keypad_keys"]:
		if String(entry["key"]) == "confirm":
			confirm_rect = entry["rect"]
	_check(confirm_rect.size.x > 0.0, "keypad confirm key missing")
	panel.handle_tap(confirm_rect.get_center())
	_check(not bool(panel.keypad_open), "valid coordinate did not close keypad")
	_check(bool(panel.cursor_active) and panel.cursor_xz.distance_to(Vector2(10, 8)) < 0.01, "coordinate query did not set cursor")
	_check(String(panel.selected_id) == "cursor", "coordinate query did not select cursor")
	panel.handle_tap((rects["query"] as Rect2).get_center())
	panel.set_query_fields("999", "0")
	panel.handle_tap(confirm_rect.get_center())
	_check(bool(panel.keypad_open), "out-of-bounds coordinate should keep keypad open")
	_check(String(panel.get("_toast_text")).contains("坐标超出"), "out-of-bounds coordinate should toast")
	panel.handle_tap((rects["keypad_close"] as Rect2).get_center())
	_check(not bool(panel.keypad_open), "keypad close button failed")
	# Keypad digit taps.
	panel.handle_tap((rects["query"] as Rect2).get_center())
	panel.set_query_fields("", "")
	var key_rects: Dictionary = {}
	for entry: Dictionary in rects["keypad_keys"]:
		key_rects[String(entry["key"])] = entry["rect"]
	panel.handle_tap((key_rects["1"] as Rect2).get_center())
	panel.handle_tap((key_rects["switch"] as Rect2).get_center())
	panel.handle_tap((key_rects["2"] as Rect2).get_center())
	_check(String(panel.keypad_x_text) == "1" and String(panel.keypad_z_text) == "2", "keypad key taps failed: %s,%s" % [panel.keypad_x_text, panel.keypad_z_text])
	panel.handle_tap((rects["keypad_close"] as Rect2).get_center())

	# Stop navigation signal.
	var nav_state := _panel_state("map.embermoon_city", {
		"nav": {"target_map": "map.embermoon_wilds", "x": -52.0, "z": 5.0},
		"nav_path": {
			"seq": 1, "map_id": "map.embermoon_city", "target_map": "map.embermoon_wilds",
			"x": -52.0, "z": 5.0,
			"path": [Vector2(0, 19.6)], "route": [{"map": "map.embermoon_city", "portal": "portal.city_to_wild", "target_map": "map.embermoon_wilds"}],
			"reason": "start",
		},
		"nav_active": true,
	})
	panel.set_state(nav_state)
	panel.handle_tap((rects["stop_nav"] as Rect2).get_center())
	_check(cancel_count[0] == 1, "stop navigation button did not emit cancel")
	panel.close_panel(false)
	await process_frame
	layer.queue_free()
	await process_frame


func _check_hud_map_integration() -> void:
	var canvas := CanvasLayer.new()
	root.add_child(canvas)
	var hud: Control = HUD.new()
	canvas.add_child(hud)
	hud.size = Vector2(960, 540)
	hud.configure(bundle["maps"]["map.embermoon_city"]["layout"],
		"余烬月城", load("res://generated/minimap_embermoon_city.png") as Texture2D, null)
	hud.configure_map(map_data)
	hud.set_online(true)
	hud.set_self_state({
		"id": "1", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"travel_cd": 120,
	}, 18, 60, Vector2(0, 20), Vector2(1, 0), true)
	hud.set_map_state(_panel_state("map.embermoon_city", {
		"nav": {"target_map": "map.embermoon_wilds", "x": -52.0, "z": 5.0},
		"nav_path": {
			"seq": 1, "map_id": "map.embermoon_city", "target_map": "map.embermoon_wilds",
			"x": -52.0, "z": 5.0,
			"path": [Vector2(0, 19.6)], "route": [{"map": "map.embermoon_city", "portal": "portal.city_to_wild", "target_map": "map.embermoon_wilds"}],
			"reason": "start",
		},
		"nav_active": true,
	}))
	await process_frame
	await process_frame
	var rects: Dictionary = hud.layout_rects()
	var minimap: Rect2 = rects["minimap"]
	var changed := [false]
	hud.change_server_requested.connect(func() -> void: changed[0] = true)
	hud.change_server_available = true
	var change_rect: Rect2 = rects["change_server"]
	_push_touch(change_rect.get_center(), 10, true)
	_push_touch(change_rect.get_center(), 10, false)
	await process_frame
	_check(changed[0], "change-server bar lost its tap target")
	_check(not hud.map_open(), "change-server tap should not open the map")
	changed[0] = false
	hud.change_server_available = false
	_push_touch(minimap.get_center(), 11, true)
	_push_touch(minimap.get_center(), 11, false)
	await process_frame
	_check(hud.map_open(), "tapping the minimap did not open the big map")
	_check(hud.input_blocked(), "open map should block gameplay input")
	await process_frame
	var panel: Control = hud.get("_map_panel")
	var panel_rects: Dictionary = panel.layout_rects()
	var close_rect: Rect2 = panel_rects["close"]
	_push_touch(close_rect.get_center(), 12, true)
	_push_touch(close_rect.get_center(), 12, false)
	await process_frame
	_check(not hud.map_open(), "map close button did not close the panel")
	var city_spawn: Array = map_data.map_spawn("map.embermoon_city")
	var spawn_xz := Vector2(float(city_spawn[0]), float(city_spawn[1]))
	hud.set_self_state({
		"id": "1", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"travel_cd": 0,
	}, 18, 60, spawn_xz + Vector2(2.0, 0.0), Vector2(1, 0), true)
	await process_frame
	_push_touch(minimap.get_center(), 19, true)
	_push_touch(minimap.get_center(), 19, false)
	await process_frame
	var minimap_selection: Dictionary = panel.call("_selection")
	_check(hud.map_open() and String(minimap_selection.get("kind", "")) == "none",
		"minimap tap should only open the map: %s" % str(minimap_selection))
	panel.close_panel(false)
	hud.set_self_state({
		"id": "1", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"travel_cd": 120,
	}, 18, 60, Vector2(0, 20), Vector2(1, 0), true)
	await process_frame
	# Keyboard M toggles the map; ESC closes it.
	_key(KEY_M, true)
	_key(KEY_M, false)
	await process_frame
	_check(hud.map_open(), "M key did not open the map")
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	await process_frame
	_check(not hud.map_open(), "ESC did not close the map")
	_key(KEY_M, true)
	_key(KEY_M, false)
	await process_frame
	_check(hud.map_open(), "M key did not reopen the map")
	# Navigation request forwarding through the panel.
	var navigated: Array[Array] = []
	hud.navigate_requested.connect(func(target_map: String, x: float, z: float) -> void:
		navigated.append([target_map, x, z]))
	panel.select_poi_id("poi.npc.healer_sera")
	await process_frame
	panel_rects = panel.layout_rects()
	_push_touch((panel_rects["action_1"] as Rect2).get_center(), 13, true)
	_push_touch((panel_rects["action_1"] as Rect2).get_center(), 13, false)
	await process_frame
	_check(navigated.size() == 1 and String(navigated[0][0]) == "map.embermoon_city",
		"HUD did not forward panel navigation: %s" % [navigated])
	_check(not hud.map_open(), "navigate request should close the map panel")
	# Travel request forwarding with confirmation.
	var travelled: Array[Array] = []
	hud.travel_requested.connect(func(mode: String, target_map: String) -> void:
		travelled.append([mode, target_map]))
	_key(KEY_M, true)
	_key(KEY_M, false)
	await process_frame
	panel_rects = panel.layout_rects()
	_push_touch((panel_rects["destinations"] as Rect2).get_center(), 14, true)
	_push_touch((panel_rects["destinations"] as Rect2).get_center(), 14, false)
	await process_frame
	_check(String(panel.get("list_mode")) == "destinations", "quick destinations button did not open the destination list")
	panel_rects = panel.layout_rects()
	var destination_rows: Array = panel_rects["list_rows"]
	var destination_entries: Array = panel.call("_list_entries")
	var wilds_row := -1
	for index in destination_entries.size():
		if String(destination_entries[index].get("id", "")) == "map:map.embermoon_wilds":
			wilds_row = index
			break
	_check(wilds_row >= 0, "wilds destination missing from HUD destination list")
	if wilds_row >= 0:
		if wilds_row >= 5:
			panel.set("list_page", wilds_row - 4)
		_push_touch((destination_rows[wilds_row - int(panel.list_page)] as Rect2).get_center(), 15, true)
		_push_touch((destination_rows[wilds_row - int(panel.list_page)] as Rect2).get_center(), 15, false)
	await process_frame
	panel_rects = panel.layout_rects()
	_check(String(panel.get("selected_id")) == "map:map.embermoon_wilds",
		"destination row tap did not select the wilds map")
	_push_touch((panel_rects["action_3"] as Rect2).get_center(), 16, true)
	_push_touch((panel_rects["action_3"] as Rect2).get_center(), 16, false)
	await process_frame
	_check(hud.map_open(), "first travel confirmation should keep the panel open")
	_push_touch((panel_rects["action_3"] as Rect2).get_center(), 17, true)
	_push_touch((panel_rects["action_3"] as Rect2).get_center(), 17, false)
	await process_frame
	_check(travelled.size() == 1 and String(travelled[0][0]) == "direct" \
		and String(travelled[0][1]) == "map.embermoon_wilds", "HUD did not forward panel travel: %s" % [travelled])
	_check(not hud.map_open(), "travel request should close the map panel")
	# Panel notifications and offline cleanup.
	hud.set_online(false, "重新连接中…")
	await process_frame
	_check(not hud.map_open(), "offline transition left map panel open")
	canvas.queue_free()
	await process_frame


func _push_touch(point: Vector2, index: int, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	event.position = point
	root.push_input(event, true)


func _key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	root.push_input(event, true)


func _check_connection_protocol() -> void:
	var link = CONNECTION.new()
	link.instance_id = "inst"
	link.self_id = "1"
	link.server_tick = 0
	var growth := {
		"level": 5, "xp": 0, "xp_next": 100, "attack": 60, "equipped": "starter",
		"bag": [{"id": "starter", "item": "item.moss_iron_spear"}],
		"town_bind": "map.embermoon_city",
	}
	var snapshot := {
		"type": "snapshot", "instance_id": "inst", "server_tick": 1,
		"players": [{"id": "1", "x": 1.0, "z": 2.0}],
		"combat": {
			"players": [{
				"id": "1", "hp": 120, "max_hp": 120, "alive": true, "target": "",
				"travel_cd": 120, "nav": {"target_map": "map.embermoon_wilds", "x": -14.0, "z": 14.0},
				"growth": growth,
			}],
			"monsters": [], "drops": [],
			"events": [
				{"seq": 1, "tick": 1, "kind": "navigate", "source": "1", "reason": "started", "x": -14.0, "z": 14.0},
				{"seq": 2, "tick": 1, "kind": "travel", "source": "1", "reason": "direct",
					"target_map": "map.embermoon_wilds", "x": -14.0, "z": 14.0, "gold": 20},
			],
		},
	}
	if not bool(link.call("_accept_snapshot", snapshot, 0)):
		_fail("snapshot with navigation and travel fields was rejected")
	else:
		_check(link.self_travel_cd == 120, "travel cooldown was not parsed")
		_check(String(link.self_nav.get("target_map", "")) == "map.embermoon_wilds", "self nav target was not parsed")
		_check(link.get("waypoints") == null, "connection should no longer expose waypoints")
		_check(link.town_bind == "map.embermoon_city", "town bind was not parsed")
		_check(link.events.size() == 2 and String(link.events[1].get("target_map", "")) == "map.embermoon_wilds",
			"travel event target map was not parsed: %s" % [link.events])
		_check(not link.events[1].has("waypoint"), "travel event should not carry waypoint: %s" % [link.events])
	# Malformed travel fields are rejected without mutating state.
	for label in ["bad_nav_target", "bad_nav_coord", "bad_travel_cd", "bad_town_bind", "unknown_event"]:
		var bad = CONNECTION.new()
		bad.instance_id = "inst"
		bad.self_id = "1"
		bad.server_tick = 0
		bad.call("_accept_snapshot", snapshot, 0)
		var packet: Dictionary = snapshot.duplicate(true)
		packet["server_tick"] = 2
		packet["combat"]["events"] = []
		if label == "bad_nav_target":
			packet["combat"]["players"][0]["nav"] = {"target_map": "map.bad map", "x": 0.0, "z": 0.0}
		elif label == "bad_nav_coord":
			packet["combat"]["players"][0]["nav"] = {"target_map": "map.embermoon_wilds", "x": 5000.0, "z": 0.0}
		elif label == "bad_travel_cd":
			packet["combat"]["players"][0]["travel_cd"] = 99999
		elif label == "bad_town_bind":
			packet["combat"]["players"][0]["growth"]["town_bind"] = "city"
		else:
			packet["combat"]["events"] = [{"seq": 1, "tick": 1, "kind": "fly", "x": 0.0, "z": 0.0}]
		if bool(bad.call("_accept_snapshot", packet, 0)):
			_fail("malformed navigation/travel snapshot accepted: " + label)
		bad.free()
	link.free()

	# nav_path message parsing and strict validation.
	var nav_link = CONNECTION.new()
	nav_link.instance_id = "inst"
	nav_link.self_id = "1"
	nav_link.server_tick = 0
	nav_link.state = CONNECTION.State.ONLINE
	var received := [0]
	nav_link.nav_path_received.connect(func() -> void: received[0] += 1)
	nav_link.call("_handle_message", {
		"type": "nav_path", "seq": 3, "map_id": "map.embermoon_wilds", "target_map": "map.bonecrypt_2",
		"x": -20.0, "z": 14.0,
		"path": [[-28.5, 6.0], [-30.5, 0.0]],
		"route": [
			{"map": "map.embermoon_wilds", "portal": "portal.wild_to_bonecrypt", "target_map": "map.bonecrypt_1"},
			{"map": "map.bonecrypt_1", "portal": "portal.bonecrypt_depth", "target_map": "map.bonecrypt_2"},
		],
		"reason": "start",
	}, 0)
	if nav_link.state != CONNECTION.State.ONLINE:
		_fail("valid nav_path was rejected: %s" % nav_link.rejection_code)
	else:
		_check(received[0] == 1 and int(nav_link.nav_path_seq) == 3, "nav_path message did not emit")
		_check((nav_link.nav_path.get("path", []) as Array).size() == 2, "nav_path points not parsed")
		_check((nav_link.nav_path.get("route", []) as Array).size() == 2, "nav_path route not parsed")
		_check(nav_link.nav_path["path"][0] is Vector2, "nav_path points should be Vector2")
	# Stale seq is ignored.
	nav_link.call("_handle_message", {
		"type": "nav_path", "seq": 2, "map_id": "map.embermoon_wilds", "target_map": "",
		"x": 0.0, "z": 0.0, "path": [], "reason": "repath",
	}, 0)
	_check(int(nav_link.nav_path_seq) == 3 and received[0] == 1, "stale nav_path seq was applied")
	nav_link.free()
	var bad_patches: Array[Dictionary] = [
		{"path": [[1.0]]},
		{"path": [[5000.0, 0.0]]},
		{"route": [{"map": "map.x", "portal": "portal.x"}]},
		{"seq": 0},
		{"map_id": ""},
	]
	for patch: Dictionary in bad_patches:
		var bad_nav = CONNECTION.new()
		bad_nav.state = CONNECTION.State.ONLINE
		var packet := {
			"type": "nav_path", "seq": 1, "map_id": "map.embermoon_wilds", "target_map": "map.bonecrypt_2",
			"x": 0.0, "z": 0.0, "path": [[1.0, 2.0]], "route": [], "reason": "start",
		}
		for key: Variant in patch.keys():
			packet[key] = patch[key]
		bad_nav.call("_handle_message", packet, 0)
		if bad_nav.state != CONNECTION.State.REJECTED:
			_fail("malformed nav_path was accepted")
		bad_nav.free()

	# transfer notice carries travel metadata.
	var transfer_link = CONNECTION.new()
	transfer_link.state = CONNECTION.State.ONLINE
	transfer_link.call("_handle_message", {
		"type": "transfer", "map_id": "map.embermoon_city", "portal": "travel.direct",
		"mode": "direct",
	}, 0)
	_check(transfer_link.transfer_pending and String(transfer_link.transfer_map_id) == "map.embermoon_city",
		"transfer notice did not mark pending")
	var notice: Dictionary = transfer_link.take_transfer_notice()
	_check(String(notice.get("mode", "")) == "direct" and not notice.has("waypoint"),
		"transfer notice metadata mismatch: %s" % notice)
	_check(transfer_link.take_transfer_notice().is_empty(), "transfer notice was not consumed")
	transfer_link.free()

	# Request builders validate inputs and queue actions.
	var request_link = CONNECTION.new()
	request_link.state = CONNECTION.State.ONLINE
	request_link.map_id = "map.embermoon_city"
	_check(request_link.request_navigate("", -14.0, 14.0), "same-map navigate request rejected")
	_check(String(request_link.nav_goal.get("target_map", "")) == "map.embermoon_city", "same-map nav goal not resolved")
	_check(not request_link.request_navigate("map.bad map", 0.0, 0.0), "invalid target map accepted")
	_check(not request_link.request_navigate("", 2000.0, 0.0), "out-of-range coordinate accepted")
	_check(not request_link.request_travel("direct", ""), "direct travel without target map accepted")
	_check(not request_link.request_travel("direct", "bad id"), "invalid direct travel target accepted")
	_check(not request_link.request_travel("fly", ""), "unknown travel mode accepted")
	_check(not request_link.request_travel("town", "map.embermoon_city"), "town travel with target map accepted")
	_check(request_link.request_travel("town", ""), "town travel request rejected")
	_check(request_link.request_travel("direct", "map.embermoon_wilds"), "direct travel request rejected")
	var pending_travel: Dictionary = request_link.take_pending_travel()
	_check(String(pending_travel.get("mode", "")) == "direct"
		and String(pending_travel.get("target_map", "")) == "map.embermoon_wilds",
		"pending travel intent mismatch: %s" % str(pending_travel))
	_check(request_link.take_pending_travel().is_empty(), "pending travel intent was not consumed")
	_check(request_link.request_navigate("", 0.0, 0.0), "navigate after travel rejected")
	_check(request_link.get("pending_travel").is_empty(), "navigate request did not clear pending travel intent")
	_check(request_link.request_nav_cancel(), "nav cancel request rejected")
	_check(request_link.nav_goal.is_empty(), "cancel did not clear nav goal")
	var queued: Array = request_link.get("_pending_nav")
	_check(queued.size() == 5, "pending navigation queue mismatch: %d" % queued.size())
	if queued.size() == 5:
		_check(String(queued[0].get("action", "")) == "navigate" and not queued[0].has("target_map"),
			"same-map navigate message should omit target_map")
		_check(String(queued[1].get("action", "")) == "travel" and String(queued[1].get("mode", "")) == "town" \
			and not queued[1].has("target_map"),
			"town travel action queued incorrectly")
		_check(String(queued[2].get("action", "")) == "travel" and String(queued[2].get("mode", "")) == "direct" \
			and String(queued[2].get("target_map", "")) == "map.embermoon_wilds", "direct travel action queued incorrectly")
		_check(String(queued[3].get("action", "")) == "navigate" and String(queued[3].get("target_map", "")) == "",
			"post-travel navigate message queued incorrectly")
		_check(String(queued[4].get("action", "")) == "nav_cancel", "nav cancel action queued incorrectly")
	request_link.free()
