extends Control

signal closed
signal sound_requested(clip: String)
signal navigate_requested(target_map: String, x: float, z: float)
signal nav_cancel_requested
signal travel_requested(mode: String, waypoint_id: String)

const UI = preload("res://combat/combat_ui.gd")
const MAP_DATA = preload("res://map/map_data.gd")
const MAP_MARKERS = preload("res://map/map_markers.gd")

const PANEL_DESIGN := Vector2(936, 516)
const ICON_ROOT := "res://combat/icons/map/"
const LAYERS := [["map", "地图"], ["continent", "大陆"], ["world", "世界"]]
const FILTER_KEYS := ["all", "npc", "boss", "portal", "monster", "waypoint", "landmark"]
const FILTER_LABELS := {
	"all": "全部", "npc": "NPC", "boss": "首领", "portal": "入口",
	"monster": "怪物", "waypoint": "传送阵", "landmark": "地标",
}
const CONFIRM_MS := 3000
const TOAST_MS := 2400
const LIVE_REFRESH_MS := 90
const LIST_ROWS := 5
const ROW_HEIGHT := 28.0
const MAP_ZOOM_MAX := 6.0
const ART_ZOOM_MAX := 2.6
const MAX_PINS := 24
const KEYPAD_KEYS := [
	["1", "1"], ["2", "2"], ["3", "3"], ["back", "退格"],
	["4", "4"], ["5", "5"], ["6", "6"], ["clear", "清空"],
	["7", "7"], ["8", "8"], ["9", "9"], ["switch", "切换"],
	["-", "-"], ["0", "0"], [".", "."], ["confirm", "确认"],
]
const WARN := Color("#ffb45c")
const SERVICE_LABELS := {
	"heal": "治疗", "supply": "补给", "trade": "置换", "travel": "传送向导",
}
const DETAIL_KIND_LABELS := {
	"city": "王城", "shrine": "神龛", "camp": "营地", "ruin": "遗迹",
	"gate": "城门", "bridge": "石桥", "tree": "古树", "statue": "雕像",
	"altar": "祭坛", "anvil": "铁砧", "banner": "战旗", "bone_pile": "骸骨堆",
	"crypt": "地宫", "crystal": "晶簇", "fountain": "月泉", "furnace": "熔炉",
	"hearth": "炉火", "ice_spire": "冰柱", "keep": "主堡", "lava_vent": "熔岩裂口",
	"market": "集市", "mausoleum": "陵寝", "moongate": "月门", "obelisk": "方尖碑",
	"orchard": "果园", "portal_court": "传送庭", "shipwreck": "沉船", "signpost": "路牌",
	"terrace": "露台", "tree_giant": "巨树", "watchtower": "哨塔",
	"giant_ribs": "巨骸龙骨", "chasm": "深渊裂口", "chasm_ruin": "断桥遗骸", "sanctum": "巨骸圣所",
}

static var _shared_pins: Array = []
static var _shared_icons: Dictionary = {}
static var _pin_counter: int = 0

var map_data: RefCounted
var safe_area := Rect2()
var state: Dictionary = {}
var layer := "map"
var selected_map_id := ""
var selected_continent_id := ""
var selected_id := ""
var cursor_active := false
var cursor_xz := Vector2.ZERO
var cursor_map_id := ""
var filters: Dictionary = MAP_MARKERS.default_filters()
var list_mode := "default"
var list_page := 0
var keypad_open := false
var keypad_field := "x"
var keypad_x_text := ""
var keypad_z_text := ""
var keypad_map_id := ""

var _zoom := {"map": 1.0, "continent": 1.0, "world": 1.0}
var _pan := {"map": Vector2.ZERO, "continent": Vector2.ZERO, "world": Vector2.ZERO}
var _layout_scale := 1.0
var _layout_origin := Vector2.ZERO
var _view_rect := Rect2()
var _map_clip: Control
var _terrain := TextureRect.new()
var _rim := ColorRect.new()
var _steel := GradientTexture2D.new()
var _terrain_map := ""
var _floor_uv := Rect2(0, 0, 1, 1)
var _armed_action := ""
var _armed_until_ms := 0
var _toast_text := ""
var _toast_tint := UI.PAPER
var _toast_until_ms := 0
var _next_live_refresh := 0
var _last_signature := ""
var _drag_index := -2
var _drag_start := Vector2.ZERO
var _drag_last := Vector2.ZERO
var _drag_moved := false
var _touches: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	z_index = 20
	_map_clip = Control.new()
	_map_clip.name = "MapCanvas"
	_map_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_clip.clip_contents = true
	add_child(_map_clip)
	_terrain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_terrain.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_terrain.show_behind_parent = true
	_terrain.material = ShaderMaterial.new()
	_terrain.material.shader = preload("res://combat/map_terrain.gdshader")
	_map_clip.add_child(_terrain)
	_rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rim.show_behind_parent = true
	_rim.material = ShaderMaterial.new()
	_rim.material.shader = preload("res://combat/map_rim.gdshader")
	_map_clip.add_child(_rim)
	_rim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_steel.width = 4
	_steel.height = 64
	_steel.fill_to = Vector2.DOWN
	_steel.gradient = Gradient.new()
	_steel.gradient.offsets = PackedFloat32Array([0, 0.08, 0.46, 0.5, 0.91, 1])
	_steel.gradient.colors = PackedColorArray([Color("#718397"), Color("#3b5064"), Color("#2e4255"),
		Color("#1d2c3a"), Color("#283947"), Color("#10141a")])
	_map_clip.draw.connect(_draw_map_canvas)
	set_process(true)


func configure(data: RefCounted) -> void:
	if map_data != data:
		_terrain_map = ""
	map_data = data
	_redraw()


func set_safe_area(area: Rect2) -> void:
	if safe_area == area:
		return
	safe_area = area
	if visible and _map_clip != null:
		_sync_clip()
		_redraw()


func is_open() -> bool:
	return visible


func open_panel(new_state: Dictionary) -> void:
	state = new_state.duplicate(true)
	var current_map := _current_map()
	layer = "map"
	selected_map_id = current_map
	selected_continent_id = map_continent_of(current_map)
	selected_id = ""
	cursor_active = false
	cursor_map_id = current_map
	list_mode = "default"
	list_page = 0
	keypad_open = false
	_armed_action = ""
	_armed_until_ms = 0
	_toast_text = ""
	_toast_until_ms = 0
	for key in _zoom.keys():
		_zoom[key] = 1.0
		_pan[key] = Vector2.ZERO
	_drag_index = -2
	_drag_moved = false
	_touches.clear()
	_last_signature = ""
	visible = true
	_sync_clip()
	_redraw()


func close_panel(play_sound := true) -> void:
	if not visible:
		return
	visible = false
	keypad_open = false
	_armed_action = ""
	_toast_text = ""
	_toast_until_ms = 0
	_drag_index = -2
	_touches.clear()
	if play_sound:
		sound_requested.emit("map_close")
	closed.emit()
	queue_redraw()


func set_state(new_state: Dictionary) -> void:
	state = new_state.duplicate(true)


func show_toast(text: String, tint := UI.PAPER) -> void:
	_toast_text = text
	_toast_tint = tint
	_toast_until_ms = Time.get_ticks_msec() + TOAST_MS
	_redraw()


func clear_pins() -> void:
	_shared_pins.clear()
	_pin_counter = 0
	_redraw()


func pins_snapshot() -> Array:
	return _shared_pins.duplicate(true)


func set_query_fields(x_text: String, z_text: String) -> void:
	keypad_x_text = x_text
	keypad_z_text = z_text
	_redraw()


func select_poi_id(poi_id: String) -> void:
	if map_data == null or map_data.poi(poi_id).is_empty():
		return
	var poi: Dictionary = map_data.poi(poi_id)
	var map_id := String(poi.get("map", selected_map_id))
	var pos: Array = poi.get("position_xz", [0.0, 0.0])
	layer = "map"
	selected_map_id = map_id
	selected_continent_id = map_continent_of(map_id)
	cursor_active = false
	cursor_map_id = map_id
	selected_id = poi_id
	_focus_map_point(map_id, float(pos[0]), float(pos[1]), 1.6)
	_ensure_selected_visible()
	_redraw()


func _process(_delta: float) -> void:
	if not visible:
		return
	var now := Time.get_ticks_msec()
	var needs_redraw := false
	if _armed_action != "" and now > _armed_until_ms:
		_armed_action = ""
		needs_redraw = true
	if _toast_until_ms > 0 and now >= _toast_until_ms:
		_toast_until_ms = 0
		_toast_text = ""
		needs_redraw = true
	_sync_clip()
	if now >= _next_live_refresh:
		_next_live_refresh = now + LIVE_REFRESH_MS
		var signature := _live_signature()
		if signature != _last_signature:
			_last_signature = signature
			needs_redraw = true
		elif _nav_active() or _travel_cd() > 0 or _any_quest_target():
			# Keep pulse/cooldown readouts alive while something is moving.
			needs_redraw = true
	if needs_redraw:
		_redraw()


func _sync_clip() -> void:
	var rects := layout_rects()
	var view: Rect2 = rects["map_view"]
	_view_rect = view
	if _map_clip != null:
		if _map_clip.position != view.position or _map_clip.size != view.size:
			_map_clip.position = view.position
			_map_clip.size = view.size
		if keypad_open:
			_map_clip.queue_redraw()


func _redraw() -> void:
	queue_redraw()
	if _map_clip != null:
		_map_clip.queue_redraw()


func _layout_metrics() -> Dictionary:
	var area := safe_area
	if area.size.x <= 1.0 or area.size.y <= 1.0:
		area = Rect2(Vector2.ZERO, size)
	if area.size.x <= 1.0 or area.size.y <= 1.0:
		area = Rect2(Vector2.ZERO, Vector2(960, 540))
	var scale := minf(1.0, minf(area.size.x / 948.0, area.size.y / 528.0))
	if scale <= 0.05:
		scale = 1.0
	var origin := area.position + (area.size - PANEL_DESIGN * scale) * 0.5
	return {"scale": scale, "origin": origin.floor()}


func _pt(x: float, y: float) -> Vector2:
	return _layout_origin + Vector2(x, y) * _layout_scale


func _fs(value: int) -> int:
	return maxi(8, int(round(float(value) * _layout_scale)))


func _local(rect: Rect2) -> Rect2:
	return Rect2(_pt(rect.position.x, rect.position.y), rect.size * _layout_scale)


func _keypad_layout(keypad: Rect2) -> Dictionary:
	var s := _layout_scale
	var field_x := Rect2(keypad.position + Vector2(16, 38) * s, Vector2(126, 36) * s)
	var field_z := Rect2(keypad.position + Vector2(154, 38) * s, Vector2(126, 36) * s)
	var keys: Array[Dictionary] = []
	for index in KEYPAD_KEYS.size():
		var column := index % 4
		var row := int(index / 4)
		var key_rect := Rect2(keypad.position + Vector2(16 + column * 68, 112 + row * 56) * s,
			Vector2(62, 50) * s)
		keys.append({"key": String(KEYPAD_KEYS[index][0]), "label": String(KEYPAD_KEYS[index][1]), "rect": key_rect})
	return {
		"field_x": field_x, "field_z": field_z, "keys": keys,
		"close": Rect2(keypad.position + Vector2(262, 8) * s, Vector2(28, 24) * s),
	}


func _quick_menu() -> bool:
	return layer == "map" and selected_id.is_empty() and list_mode == "default"


func layout_rects() -> Dictionary:
	var metrics := _layout_metrics()
	_layout_scale = float(metrics["scale"])
	_layout_origin = metrics["origin"]
	var scale := _layout_scale
	var local := func(x: float, y: float, width: float, height: float) -> Rect2:
		return Rect2(_layout_origin + Vector2(x, y) * scale, Vector2(width, height) * scale)
	var tabs: Array[Rect2] = []
	for index in LAYERS.size():
		tabs.append(local.call(146 + index * 82, 6, 78, 35))
	var quick := _quick_menu()
	var filter_chips: Array[Dictionary] = []
	for index in FILTER_KEYS.size():
		var chip: Rect2 = local.call(718 + index * 29, 54, 29, 46)
		if quick:
			var start := 728 if index < 4 else 751
			chip = local.call(start + (index % 4) * 46, 114 if index < 4 else 164, 46, 46)
		filter_chips.append({"key": FILTER_KEYS[index], "rect": chip})
	var list_rows: Array[Rect2] = []
	for index in LIST_ROWS:
		list_rows.append(local.call(720, 146.0 + index * ROW_HEIGHT, 200, ROW_HEIGHT - 2.0))
	var keypad_rect: Rect2 = local.call(318.0, 76.0, 300.0, 356.0)
	var keypad := _keypad_layout(keypad_rect)
	var result := {
		"panel": local.call(0.0, 0.0, 936.0, 516.0),
		"close": local.call(878, 6, 46, 35),
		"tabs": tabs,
		"query": local.call(536, 6, 102, 35),
		"map_view": local.call(12, 48, 696, 458),
		"toolbar": local.call(400, 6, 132, 35),
		"coords": local.call(716, 6, 154, 35),
		"zoom_out": local.call(400, 6, 41, 35),
		"zoom_in": local.call(445, 6, 41, 35),
		"locate": local.call(490, 6, 41, 35),
		"stop_nav": local.call(830, 6, 40, 35),
		"town": local.call(716, 466, 66, 40),
		"random": local.call(786, 466, 66, 40),
		"waypoint_list": local.call(856, 466, 68, 40),
		"nav_status": local.call(716, 6, 110, 35),
		"sidebar": local.call(716, 48, 208, 458),
		"filters_panel": local.call(716, 48, 208, 65),
		"filter_chips": filter_chips,
		"list_panel": local.call(716, 117, 208, 172),
		"list_up": local.call(846, 119, 34, 25),
		"list_down": local.call(884, 119, 34, 25),
		"list_rows": list_rows,
		"details_panel": local.call(716, 293, 208, 169),
		"action_1": local.call(720, 421, 64, 35),
		"action_2": local.call(788, 421, 64, 35),
		"action_3": local.call(856, 421, 64, 35),
		"keypad": keypad_rect,
		"keypad_fields": [keypad["field_x"], keypad["field_z"]],
		"keypad_keys": keypad["keys"],
		"keypad_close": keypad["close"],
	}
	result["browse"] = local.call(726, 230, 188, 57)
	result["collapse"] = local.call(644, 6, 64, 35)
	if quick:
		result["filters_panel"] = local.call(720, 110, 200, 106)
		result["town"] = local.call(726, 298, 188, 57)
		result["random"] = local.call(726, 366, 188, 57)
		result["waypoint_list"] = local.call(726, 434, 188, 57)
	return result


func _current_map() -> String:
	return String(state.get("map_id", ""))


func _self_pos() -> Vector2:
	return Vector2(float(state.get("x", 0.0)), float(state.get("z", 0.0)))


func _self_facing() -> Vector2:
	var raw: Variant = state.get("facing", Vector2(1, 0))
	if raw is Vector2:
		var dir: Vector2 = raw
		return dir.normalized() if dir.length_squared() > 0.001 else Vector2(1, 0)
	return Vector2(1, 0)


func _level() -> int:
	return int(state.get("level", 1))


func _alive() -> bool:
	return bool(state.get("alive", true))


func _bag() -> Array:
	var raw: Variant = state.get("bag", [])
	return raw if raw is Array else []


func _currencies() -> Dictionary:
	var raw: Variant = state.get("currencies", {})
	return raw if raw is Dictionary else {}


func _gold() -> int:
	return int(_currencies().get("gold", 0))


func _waypoints_unlocked() -> Array:
	var raw: Variant = state.get("waypoints", [])
	return raw if raw is Array else []


func _travel_cd() -> int:
	return int(state.get("travel_cd", 0))


func _in_combat_lock() -> bool:
	return bool(state.get("in_combat_lock", false))


func _nav_active() -> bool:
	var raw: Variant = state.get("nav", {})
	return raw is Dictionary and not (raw as Dictionary).is_empty()


func _any_quest_target() -> bool:
	var raw: Variant = state.get("quest_targets", [])
	return raw is Array and not (raw as Array).is_empty()


func _nav_path() -> Dictionary:
	var raw: Variant = state.get("nav_path", {})
	return raw if raw is Dictionary else {}


func _pins_state() -> Dictionary:
	var copy := state.duplicate()
	copy["pins"] = _shared_pins.duplicate(true)
	return copy


func _map_continent_of(map_id: String) -> String:
	if map_data == null:
		return ""
	return map_data.map_continent(map_id)


func map_continent_of(map_id: String) -> String:
	return _map_continent_of(map_id)


func _layer_art_size(layer_key: String) -> Vector2:
	if map_data == null:
		return Vector2(640, 512)
	match layer_key:
		"map":
			_prepare_terrain(map_data.map_category(selected_map_id) == "dungeon")
			return map_data.map_art_size(selected_map_id)
		"continent":
			if selected_continent_id.is_empty():
				return MAP_DATA.CONTINENT_ART_SIZE
			return map_data.continent_art_size(selected_continent_id)
		_:
			return map_data.world_art_size()


func _layer_zoom_max(layer_key: String) -> float:
	return MAP_ZOOM_MAX if layer_key == "map" else ART_ZOOM_MAX


func _calc_geometry(view: Rect2, art_size: Vector2, zoom: float, pan: Vector2) -> Dictionary:
	var safe_art := Vector2(maxf(1.0, art_size.x), maxf(1.0, art_size.y))
	var fit := minf(view.size.x / safe_art.x, view.size.y / safe_art.y) * 0.96
	var floor_uv := Rect2(0, 0, 1, 1)
	if layer == "map" and _terrain_map == selected_map_id and _floor_uv != floor_uv:
		floor_uv = _floor_uv
		var floor_size := safe_art * floor_uv.size
		var room := view.size - Vector2(56, 52) * _layout_scale
		fit = minf(room.x / floor_size.x, room.y / floor_size.y)
	var base := safe_art * fit
	var size := base * zoom
	var allowed := ((size * floor_uv.size - view.size) * 0.5).max(Vector2.ZERO)
	var clamped := Vector2(clampf(pan.x, -allowed.x, allowed.x), clampf(pan.y, -allowed.y, allowed.y))
	return {
		"rect": Rect2(view.get_center() - size * floor_uv.get_center() + clamped, size),
		"origin_uv": floor_uv.get_center(),
		"base": base, "fit": fit, "zoom": zoom, "pan": clamped,
	}


func _layer_geometry(layer_key: String) -> Dictionary:
	var view := _view_rect
	if view.size.x <= 1.0:
		view = layout_rects()["map_view"]
		_view_rect = view
	var geo := _calc_geometry(view, _layer_art_size(layer_key), float(_zoom.get(layer_key, 1.0)),
		_pan.get(layer_key, Vector2.ZERO))
	_pan[layer_key] = geo["pan"]
	return geo


func _zoom_layer(layer_key: String, requested_zoom: float, anchor: Vector2) -> void:
	var view := _view_rect
	if view.size.x <= 1.0:
		view = layout_rects()["map_view"]
		_view_rect = view
	var art := _layer_art_size(layer_key)
	var old_zoom := float(_zoom.get(layer_key, 1.0))
	var new_zoom := clampf(requested_zoom, 1.0, _layer_zoom_max(layer_key))
	if absf(new_zoom - old_zoom) < 0.001:
		return
	var old_geo := _calc_geometry(view, art, old_zoom, _pan.get(layer_key, Vector2.ZERO))
	var ratio := new_zoom / old_zoom
	var base: Vector2 = old_geo["base"]
	var d: Vector2 = anchor - (old_geo["rect"] as Rect2).position
	var pan: Vector2 = old_geo["pan"]
	var new_pan := pan + base * (new_zoom - old_zoom) * (old_geo["origin_uv"] as Vector2) + d * (1.0 - ratio)
	var geo := _calc_geometry(view, art, new_zoom, new_pan)
	_zoom[layer_key] = new_zoom
	_pan[layer_key] = geo["pan"]


func _pan_layer_by(delta: Vector2) -> void:
	var layer_key := layer
	var view := _view_rect
	if view.size.x <= 1.0:
		view = layout_rects()["map_view"]
		_view_rect = view
	var art := _layer_art_size(layer_key)
	var geo := _calc_geometry(view, art, float(_zoom.get(layer_key, 1.0)),
		_pan.get(layer_key, Vector2.ZERO) + delta)
	_pan[layer_key] = geo["pan"]


func _zoom_step(direction: int) -> void:
	var view := _view_rect
	if view.size.x <= 1.0:
		view = layout_rects()["map_view"]
		_view_rect = view
	var current := float(_zoom.get(layer, 1.0))
	var factor := 1.25 if direction > 0 else 0.8
	_zoom_layer(layer, current * factor, view.get_center())
	sound_requested.emit("tap")
	_redraw()


func _focus_map_point(map_id: String, x: float, z: float, min_zoom: float) -> void:
	if map_data == null or map_id.is_empty():
		return
	if selected_map_id != map_id:
		selected_map_id = map_id
		_zoom["map"] = 1.0
		_pan["map"] = Vector2.ZERO
	layer = "map"
	selected_continent_id = map_continent_of(map_id)
	cursor_map_id = map_id
	var view := _view_rect
	if view.size.x <= 1.0:
		view = layout_rects()["map_view"]
		_view_rect = view
	var art := _layer_art_size("map")
	var target_zoom := minf(maxf(float(_zoom["map"]), min_zoom), MAP_ZOOM_MAX)
	var base_geo := _calc_geometry(view, art, target_zoom, Vector2.ZERO)
	var uv: Vector2 = map_data.world_to_map_uv(map_id, x, z)
	var rect: Rect2 = base_geo["rect"]
	var point := rect.position + Vector2(uv.x * rect.size.x, uv.y * rect.size.y)
	_zoom["map"] = target_zoom
	_pan["map"] = view.get_center() - point
	var geo := _calc_geometry(view, art, target_zoom, _pan["map"])
	_pan["map"] = geo["pan"]
	_sync_clip()


func _locate_self() -> void:
	if map_data == null or _current_map().is_empty():
		return
	if layer != "map" or selected_map_id != _current_map():
		selected_map_id = _current_map()
		selected_continent_id = map_continent_of(selected_map_id)
		layer = "map"
		_zoom["map"] = 1.0
		_pan["map"] = Vector2.ZERO
		list_mode = "default"
		list_page = 0
	selected_id = ""
	cursor_active = false
	var pos := _self_pos()
	_focus_map_point(_current_map(), pos.x, pos.y, 2.0)
	sound_requested.emit("tap")
	_redraw()


func _set_layer(next_layer: String) -> void:
	keypad_open = false
	_armed_action = ""
	if next_layer == layer:
		sound_requested.emit("tap")
		return
	layer = next_layer
	selected_id = ""
	cursor_active = false
	list_mode = "default"
	list_page = 0
	if layer == "map":
		selected_map_id = _current_map()
		selected_continent_id = map_continent_of(selected_map_id)
	elif layer == "continent":
		if selected_continent_id.is_empty():
			selected_continent_id = map_continent_of(_current_map())
			if selected_continent_id.is_empty() and map_data != null:
				var open_list: Array[Dictionary] = map_data.continents_in_order(true)
				if not open_list.is_empty():
					selected_continent_id = String(open_list[0].get("id", ""))
	sound_requested.emit("map_tab")
	_ensure_selected_visible()
	_redraw()


func _map_world_to_screen(geo: Dictionary, map_id: String, x: float, z: float) -> Vector2:
	if map_data == null:
		return Vector2.ZERO
	var uv: Vector2 = map_data.world_to_map_uv(map_id, x, z)
	var rect: Rect2 = geo["rect"]
	return rect.position + Vector2(uv.x * rect.size.x, uv.y * rect.size.y)


func _uv_to_screen(geo: Dictionary, uv: Vector2) -> Vector2:
	var rect: Rect2 = geo["rect"]
	return rect.position + Vector2(uv.x * rect.size.x, uv.y * rect.size.y)


func _map_node_screen(geo: Dictionary, map_id: String) -> Vector2:
	if map_data == null:
		return Vector2.ZERO
	var rect: Array = map_data.map_rect(map_id)
	return _uv_to_screen(geo, Vector2(float(rect[0]) + float(rect[2]) * 0.5, float(rect[1]) + float(rect[3]) * 0.5))


func _continent_node_screen(geo: Dictionary, continent_id: String) -> Vector2:
	if map_data == null:
		return Vector2.ZERO
	return _uv_to_screen(geo, map_data.continent_center_uv(continent_id))


func _markers() -> Array[Dictionary]:
	if map_data == null or selected_map_id.is_empty():
		return []
	var live := selected_map_id == _current_map()
	return MAP_MARKERS.build_markers(map_data, selected_map_id, _pins_state(), filters, live)


func _all_markers() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if map_data == null:
		return result
	result = MAP_MARKERS.build_markers(map_data, selected_map_id, _pins_state(), filters, selected_map_id == _current_map())
	return result


func _action(key: String, label: String, args: Dictionary, enabled := true, disabled_text := "",
		confirm := false, tone := "secondary", arm_id := "") -> Dictionary:
	var resolved_arm := arm_id
	if resolved_arm.is_empty():
		resolved_arm = key + ":" + str(args)
	return {
		"key": key, "label": label, "args": args, "enabled": enabled,
		"disabled_text": disabled_text, "confirm": confirm, "tone": tone, "arm_id": resolved_arm,
	}


func _navigate_action(map_id: String, x: float, z: float, label := "", override_ok := true) -> Dictionary:
	var target_map := map_id if not map_id.is_empty() else _current_map()
	var enabled := _alive() and override_ok
	var dis := ""
	if not _alive():
		dis = UI.denial_text("dead")
	elif target_map != _current_map() and map_data != null:
		var plan: Dictionary = map_data.plan_route(_current_map(), target_map, _level())
		if not bool(plan.get("ok", false)):
			enabled = false
			var reason := String(plan.get("reason", "unreachable"))
			if reason == "level_too_low":
				dis = UI.denial_text("level_too_low")
			elif reason == "unreachable":
				dis = UI.denial_text("unreachable")
			else:
				dis = UI.denial_text("portal_unavailable")
	var text := label
	if text.is_empty():
		text = "寻路" if target_map == _current_map() else "寻路前往"
	return _action("navigate", text, {"map_id": target_map, "x": x, "z": z}, enabled, dis, false, "primary",
		"navigate:%s:%.1f:%.1f" % [target_map, x, z])


func _pin_action(map_id: String, x: float, z: float, label: String, summary: String) -> Dictionary:
	var enabled := _shared_pins.size() < MAX_PINS
	return _action("pin", "标记", {"map_id": map_id, "x": x, "z": z, "label": label, "summary": summary},
		enabled, "标记数量已达上限", false, "secondary", "pin:%s:%.1f:%.1f" % [map_id, x, z])


func _travel_reason(mode: String, waypoint_id: String, cross: bool) -> String:
	if map_data == null:
		return "travel_unavailable"
	if not _alive():
		return "dead"
	if mode == "waypoint":
		if waypoint_id.is_empty() or map_data.waypoint(waypoint_id).is_empty():
			return "unknown_waypoint"
		if not map_data.waypoint_is_unlocked(waypoint_id, _waypoints_unlocked()):
			return "waypoint_locked"
		if not map_data.waypoint_level_ok(waypoint_id, _level()):
			return "level_too_low"
	var pos := _self_pos()
	return String(map_data.travel_block_reason(mode, cross, _bag(), _currencies(), _travel_cd(),
		_in_combat_lock(), _current_map(), pos.x, pos.y))


func _travel_action(mode: String, waypoint_id: String, cross: bool, label: String) -> Dictionary:
	var reason := _travel_reason(mode, waypoint_id, cross)
	var enabled := reason.is_empty()
	var dis_text := ""
	if not enabled:
		match reason:
			"level_too_low":
				if mode == "waypoint":
					var wp: Dictionary = map_data.waypoint(waypoint_id)
					var unlock: Dictionary = wp.get("unlock", {}) if wp.get("unlock", {}) is Dictionary else {}
					dis_text = "需要 Lv.%d" % int(unlock.get("level", 1))
				else:
					dis_text = UI.denial_text(reason)
			"waypoint_locked":
				dis_text = map_data.waypoint_unlock_hint(waypoint_id)
			"travel_cooldown":
				dis_text = "%s（%d 秒）" % [UI.denial_text(reason), int(ceil(float(_travel_cd()) * 0.05))]
			_:
				dis_text = UI.denial_text(reason)
	var arm_id := "travel:%s:%s:%s" % [mode, waypoint_id, "cross" if cross else "local"]
	return _action("travel", label, {"mode": mode, "waypoint_id": waypoint_id}, enabled, dis_text, true, "travel", arm_id)


func _map_waypoint_pos(map_id: String) -> Vector2:
	if map_data == null:
		return Vector2.ZERO
	var wp: Dictionary = map_data.waypoint_for_map(map_id)
	var pos: Array = wp.get("position_xz", [0.0, 0.0]) if not wp.is_empty() else map_data.map_spawn(map_id)
	if pos.size() >= 2:
		return Vector2(float(pos[0]), float(pos[1]))
	return Vector2.ZERO


func _coords_text(map_id: String, x: float, z: float) -> String:
	return "%s · (%d, %d)" % [map_data.map_name(map_id), roundi(x), roundi(z)]


func _poi_selection(poi: Dictionary, map_id: String) -> Dictionary:
	var kind := String(poi.get("kind", "landmark"))
	var details: Dictionary = poi.get("details", {}) if poi.get("details", {}) is Dictionary else {}
	var pos: Array = poi.get("position_xz", [0.0, 0.0])
	var x := float(pos[0]) if pos.size() >= 2 else 0.0
	var z := float(pos[1]) if pos.size() >= 2 else 0.0
	var title := String(poi.get("display_name", MAP_MARKERS.label_for(kind)))
	var subtitle := String(poi.get("subtitle", ""))
	var summary := String(poi.get("summary", ""))
	var lines: Array[Dictionary] = []
	var actions: Array[Dictionary] = []
	var is_current := map_id == _current_map()
	match kind:
		"npc":
			var service := String(details.get("service", ""))
			if not service.is_empty():
				lines.append({"text": "职能：" + String(SERVICE_LABELS.get(service, service)), "tint": UI.TEAL})
			var raw_quests: Variant = details.get("quests", [])
			if raw_quests is Array and not (raw_quests as Array).is_empty():
				lines.append({"text": "发布契约 ×%d" % (raw_quests as Array).size(), "tint": UI.GOLD})
			lines.append({"text": _coords_text(map_id, x, z), "tint": UI.MUTED})
			actions.append(_navigate_action(map_id, x, z, "寻路" if is_current else "寻路前往"))
			actions.append(_pin_action(map_id, x, z, title, summary))
		"waypoint":
			var wp_id := String(details.get("waypoint_id", ""))
			var unlocked: bool = map_data.waypoint_is_unlocked(wp_id, _waypoints_unlocked())
			var hint: String = map_data.waypoint_unlock_hint(wp_id)
			subtitle = "地图传送阵"
			lines.append({"text": "状态：" + ("已点亮" if unlocked else "未点亮 · " + hint), "tint": UI.TEAL if unlocked else UI.WARN})
			var cross: bool = map_data.map_continent(map_id) != map_data.map_continent(_current_map())
			var cost: Dictionary = map_data.travel_cost_preview("waypoint", cross, _bag(), _currencies())
			lines.append({"text": "传送消耗：" + String(cost.get("text", "—")), "tint": UI.GOLD})
			if cross:
				lines.append({"text": "跨大陆传送阵", "tint": UI.RARE})
			lines.append({"text": _coords_text(map_id, x, z), "tint": UI.MUTED})
			actions.append(_navigate_action(map_id, x, z, "寻路" if is_current else "寻路前往"))
			actions.append(_travel_action("waypoint", wp_id, cross, "定点传送"))
			actions.append(_pin_action(map_id, x, z, title, summary))
		"portal":
			var target_map := String(details.get("target_map", ""))
			var target_name := String(details.get("target_name", map_data.map_name(target_map)))
			var min_level := int(details.get("min_level", 1))
			subtitle = "地图入口"
			lines.append({"text": "通往：%s" % target_name, "tint": UI.TEAL})
			lines.append({"text": "需求等级 Lv.%d%s" % [min_level, "" if _level() >= min_level else "（当前不足）"],
				"tint": UI.GOLD if _level() >= min_level else UI.WARN})
			if is_current and not target_map.is_empty() and target_map != _current_map():
				var route: Dictionary = map_data.plan_route(_current_map(), target_map, _level())
				if bool(route.get("ok", false)):
					var hops: Array = route.get("hops", [])
					lines.append({"text": "路线：%d 段传送门" % hops.size(), "tint": UI.MUTED})
				else:
					var route_reason := String(route.get("reason", "unreachable"))
					lines.append({"text": "路线：" + ("等级不足" if route_reason == "level_too_low" else "无法抵达"),
						"tint": UI.WARN})
			lines.append({"text": _coords_text(map_id, x, z), "tint": UI.MUTED})
			if is_current and not target_map.is_empty():
				var goal := _map_waypoint_pos(target_map)
				var nav_label := "前往" + target_name
				var nav_ok := target_map != _current_map()
				var nav_dis := ""
				if target_map == _current_map():
					nav_dis = "入口通向当前地图"
				else:
					var nav_plan: Dictionary = map_data.plan_route(_current_map(), target_map, _level())
					if not bool(nav_plan.get("ok", false)):
						nav_ok = false
						var nreason := String(nav_plan.get("reason", "unreachable"))
						if nreason == "level_too_low":
							nav_dis = UI.denial_text("level_too_low")
						elif nreason == "unreachable":
							nav_dis = UI.denial_text("portal_unavailable")
						else:
							nav_dis = UI.denial_text("portal_unavailable")
				if not _alive():
					nav_ok = false
					nav_dis = UI.denial_text("dead")
				actions.append(_action("navigate", nav_label, {"map_id": target_map, "x": goal.x, "z": goal.y},
					nav_ok, nav_dis, false, "primary", "navigate:%s:%.1f:%.1f" % [target_map, goal.x, goal.y]))
				actions.append(_navigate_action(map_id, x, z, "寻路入口"))
				actions.append(_pin_action(map_id, x, z, title, summary))
			else:
				actions.append(_navigate_action(map_id, x, z, "寻路前往" if not is_current else "寻路"))
				actions.append(_pin_action(map_id, x, z, title, summary))
		"boss", "monster":
			var raw_monsters: Variant = details.get("monsters", [])
			if raw_monsters is Array and not (raw_monsters as Array).is_empty():
				var names: Array[String] = []
				for entry: Variant in raw_monsters:
					if entry is Dictionary:
						var monster_name := String((entry as Dictionary).get("name", (entry as Dictionary).get("monster", "")))
						var count := int((entry as Dictionary).get("count", 1))
						if not monster_name.is_empty():
							names.append(monster_name if count <= 1 else "%s×%d" % [monster_name, count])
				if not names.is_empty():
					lines.append({"text": "出没：" + "、".join(names), "tint": UI.RED_LIGHT if kind == "boss" else UI.ASH})
			if kind == "boss" and map_data.in_forbid_region(map_id, x, z, "town"):
				lines.append({"text": "首领区域 · 禁传区域", "tint": UI.WARN})
			lines.append({"text": _coords_text(map_id, x, z), "tint": UI.MUTED})
			actions.append(_navigate_action(map_id, x, z, "寻路" if is_current else "寻路前往"))
			actions.append(_pin_action(map_id, x, z, title, summary))
		_:
			var landmark_kind := String(details.get("kind", ""))
			if not landmark_kind.is_empty():
				subtitle = String(DETAIL_KIND_LABELS.get(landmark_kind, landmark_kind))
			lines.append({"text": _coords_text(map_id, x, z), "tint": UI.MUTED})
			actions.append(_navigate_action(map_id, x, z, "寻路" if is_current else "寻路前往"))
			actions.append(_pin_action(map_id, x, z, title, summary))
	return {
		"kind": kind, "icon": MAP_MARKERS.icon_name(kind), "tint": MAP_MARKERS.color_for(kind),
		"title": title, "subtitle": subtitle, "summary": summary, "lines": lines, "actions": actions,
	}


func _pin_selection(pin: Dictionary) -> Dictionary:
	var pin_id := String(pin.get("id", ""))
	var map_id := String(pin.get("map_id", ""))
	var x := float(pin.get("x", 0.0))
	var z := float(pin.get("z", 0.0))
	var title := String(pin.get("label", "标记"))
	var summary := String(pin.get("summary", ""))
	var lines: Array[Dictionary] = []
	lines.append({"text": _coords_text(map_id, x, z), "tint": UI.MUTED})
	var actions: Array[Dictionary] = []
	actions.append(_navigate_action(map_id, x, z, "寻路" if map_id == _current_map() else "寻路前往"))
	actions.append(_action("remove_pin", "删除标记", {"pin_id": pin_id}, true, "", false, "danger", "remove_pin:" + pin_id))
	return {
		"kind": "pin", "icon": "pin", "tint": MAP_MARKERS.color_for("pin"),
		"title": title, "subtitle": "地图标记", "summary": summary, "lines": lines, "actions": actions,
	}


func _cursor_selection() -> Dictionary:
	var x := cursor_xz.x
	var z := cursor_xz.y
	var map_id := cursor_map_id if not cursor_map_id.is_empty() else selected_map_id
	var lines: Array[Dictionary] = []
	var region: String = map_data.region_name(map_id, x, z)
	if not region.is_empty():
		lines.append({"text": "区域：" + region, "tint": UI.TEAL})
	lines.append({"text": _coords_text(map_id, x, z), "tint": UI.MUTED})
	var actions: Array[Dictionary] = []
	actions.append(_navigate_action(map_id, x, z, "寻路到此"))
	actions.append(_pin_action(map_id, x, z, "标记", ""))
	return {
		"kind": "cursor", "icon": "pin", "tint": UI.PAPER,
		"title": "坐标点", "subtitle": "(%d, %d)" % [roundi(x), roundi(z)],
		"summary": "点击地图或坐标查询选取的地点。", "lines": lines, "actions": actions,
	}


func _map_selection(map_id: String) -> Dictionary:
	if map_data == null or not map_data.map_exists(map_id):
		return _empty_selection()
	var meta: Dictionary = map_data.map_meta(map_id)
	var category := String(meta.get("category", "wild"))
	var level_range: Array = map_data.map_level_range(map_id)
	var lines: Array[Dictionary] = []
	var actions: Array[Dictionary] = []
	var is_current := map_id == _current_map()
	if is_current:
		lines.append({"text": "当前所在区域", "tint": UI.TEAL})
	lines.append({"text": "大陆：" + map_data.continent_name(map_data.map_continent(map_id)), "tint": UI.MUTED})
	var wp: Dictionary = map_data.waypoint_for_map(map_id)
	if not wp.is_empty():
		var wp_id := String(wp.get("id", ""))
		var unlocked: bool = map_data.waypoint_is_unlocked(wp_id, _waypoints_unlocked())
		lines.append({"text": "传送阵：" + ("已点亮" if unlocked else "未点亮 · " + map_data.waypoint_unlock_hint(wp_id)),
			"tint": UI.TEAL if unlocked else UI.WARN})
	if not is_current:
		var plan: Dictionary = map_data.plan_route(_current_map(), map_id, _level())
		if bool(plan.get("ok", false)):
			lines.append({"text": "路线：%d 段传送门" % (plan.get("hops", []) as Array).size(), "tint": UI.MUTED})
		else:
			var reason := String(plan.get("reason", "unreachable"))
			lines.append({"text": "路线：" + ("需提升等级" if reason == "level_too_low" else "无法抵达"), "tint": UI.WARN})
	actions.append(_action("switch_map", "查看地图", {"map_id": map_id}, true, "", false, "primary", "switch_map:" + map_id))
	var goal := _map_waypoint_pos(map_id)
	if is_current:
		actions.append(_action("navigate", "寻路前往", {"map_id": map_id, "x": goal.x, "z": goal.y}, false,
			"已在当前地图", false, "secondary", "navigate:" + map_id))
	else:
		actions.append(_navigate_action(map_id, goal.x, goal.y, "寻路前往"))
	if not wp.is_empty():
		var wp_id := String(wp.get("id", ""))
		var cross: bool = map_data.map_continent(map_id) != map_data.map_continent(_current_map())
		actions.append(_travel_action("waypoint", wp_id, cross, "定点传送"))
	return {
		"kind": "map", "icon": MAP_MARKERS.icon_name("waypoint" if String(meta.get("category", "")) in ["city", "outpost"] else "landmark"),
		"tint": map_data.category_color(category),
		"title": map_data.map_name(map_id),
		"subtitle": "%s · 推荐等级 Lv.%d-%d" % [map_data.category_label(category), int(level_range[0]), int(level_range[1])],
		"summary": map_data.map_summary(map_id), "lines": lines, "actions": actions,
	}


func _continent_selection(continent_id: String) -> Dictionary:
	if map_data == null:
		return _empty_selection()
	var cont: Dictionary = map_data.continent(continent_id)
	if cont.is_empty():
		return _empty_selection()
	var is_open := String(cont.get("status", "open")) == "open"
	var maps: Array[String] = map_data.continent_maps(continent_id)
	var lines: Array[Dictionary] = []
	lines.append({"text": "状态：" + ("已开启" if is_open else "尚未开启"), "tint": UI.TEAL if is_open else UI.WARN})
	var names: Array[String] = []
	for map_id in maps:
		names.append(map_data.map_name(map_id))
	if not names.is_empty():
		lines.append({"text": "区域：" + "、".join(names), "tint": UI.MUTED})
	var actions: Array[Dictionary] = []
	actions.append(_action("enter_continent", "进入大陆", {"continent_id": continent_id}, is_open,
		"大陆尚未开启", false, "primary", "enter_continent:" + continent_id))
	var accent := Color.from_string(String(cont.get("accent", "#f3cd7c")), UI.GOLD)
	return {
		"kind": "continent", "icon": "layer_continent", "tint": accent,
		"title": String(cont.get("display_name", continent_id)),
		"subtitle": "大陆 · %d 个区域" % maps.size(),
		"summary": String(cont.get("summary", "")), "lines": lines, "actions": actions,
	}


func _live_selection(marker: Dictionary) -> Dictionary:
	var kind := String(marker.get("kind", "monster"))
	var lines: Array[Dictionary] = []
	var actions: Array[Dictionary] = []
	var x := float(marker.get("x", 0.0))
	var z := float(marker.get("z", 0.0))
	var summary := String(marker.get("summary", ""))
	if kind == "teammate":
		lines.append({"text": "同行者 · 同图在线玩家（暂无组队系统）", "tint": UI.MUTED})
	elif kind == "quest":
		lines.append({"text": "当前追踪的任务目标", "tint": UI.GOLD})
	else:
		lines.append({"text": "活动目标 · 实时位置", "tint": UI.RED_LIGHT})
	lines.append({"text": _coords_text(_current_map(), x, z), "tint": UI.MUTED})
	actions.append(_navigate_action(_current_map(), x, z, "寻路"))
	actions.append(_pin_action(_current_map(), x, z, String(marker.get("label", "目标")), summary))
	return {
		"kind": kind, "icon": MAP_MARKERS.icon_name(kind), "tint": MAP_MARKERS.color_for(kind),
		"title": String(marker.get("label", "目标")), "subtitle": String(marker.get("subtitle", "")),
		"summary": summary, "lines": lines, "actions": actions,
	}


func _empty_selection() -> Dictionary:
	return {"kind": "none", "icon": "compass", "tint": UI.MUTED, "title": "选择地点", "subtitle": "", "summary": "", "lines": [], "actions": []}


func _selection() -> Dictionary:
	if map_data == null or selected_id.is_empty():
		return _empty_selection()
	if layer == "world":
		if selected_id.begins_with("continent:"):
			return _continent_selection(selected_id.trim_prefix("continent:"))
		return _empty_selection()
	if layer == "continent":
		if selected_id.begins_with("map:"):
			return _map_selection(selected_id.trim_prefix("map:"))
		return _empty_selection()
	if selected_id == "cursor":
		return _cursor_selection()
	if selected_id.begins_with("poi."):
		var poi: Dictionary = map_data.poi(selected_id)
		if poi.is_empty():
			return _empty_selection()
		var poi_map := String(poi.get("map", selected_map_id))
		return _poi_selection(poi, poi_map)
	if selected_id.begins_with("pin."):
		for pin: Variant in _shared_pins:
			if pin is Dictionary and String((pin as Dictionary).get("id", "")) == selected_id:
				return _pin_selection(pin)
		return _empty_selection()
	for marker in _all_markers():
		if String(marker.get("id", "")) == selected_id:
			return _live_selection(marker)
	return _empty_selection()


func _list_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if map_data == null:
		return entries
	if layer == "world":
		for cont in map_data.continents_in_order(true):
			var cont_id := String(cont.get("id", ""))
			var is_open := String(cont.get("status", "open")) == "open"
			var accent := Color.from_string(String(cont.get("accent", "#f3cd7c")), UI.GOLD)
			entries.append({
				"type": "continent_row", "id": "continent:" + cont_id,
				"label": String(cont.get("display_name", cont_id)),
				"meta": "已开启" if is_open else "未开启",
				"tint": accent if is_open else UI.MUTED,
				"continent_id": cont_id, "selected": selected_id == "continent:" + cont_id,
			})
		return entries
	if layer == "continent":
		for map_id in map_data.continent_maps(selected_continent_id):
			var level_range: Array = map_data.map_level_range(map_id)
			var meta := "Lv.%d-%d" % [int(level_range[0]), int(level_range[1])]
			if map_id == _current_map():
				meta = "当前 · " + meta
			entries.append({
				"type": "map_row", "id": "map:" + map_id, "label": map_data.map_name(map_id),
				"meta": meta, "tint": map_data.category_color(map_data.map_category(map_id)),
				"map_id": map_id, "selected": selected_id == "map:" + map_id,
			})
		return entries
	if list_mode == "waypoints":
		for wp: Dictionary in map_data.waypoints:
			var wp_id := String(wp.get("id", ""))
			var wp_map := String(wp.get("map", ""))
			var unlocked: bool = map_data.waypoint_is_unlocked(wp_id, _waypoints_unlocked())
			var poi_id := "poi.waypoint." + wp_id.trim_prefix("waypoint.")
			var pos: Array = wp.get("position_xz", [0.0, 0.0])
			entries.append({
				"type": "waypoint_row", "id": poi_id, "label": String(wp.get("display_name", wp_id)),
				"meta": map_data.map_name(wp_map) if unlocked else "未点亮",
				"tint": UI.TEAL if unlocked else UI.MUTED,
				"map_id": wp_map, "x": float(pos[0]), "z": float(pos[1]),
				"selected": selected_id == poi_id,
			})
		return entries
	if selected_map_id.is_empty():
		return entries
	for pin: Variant in _shared_pins:
		if pin is Dictionary and String((pin as Dictionary).get("map_id", "")) == selected_map_id:
			entries.append({
				"type": "pin_row", "id": String((pin as Dictionary).get("id", "")),
				"label": String((pin as Dictionary).get("label", "标记")), "meta": "标记",
				"tint": UI.RARE, "map_id": selected_map_id,
				"x": float((pin as Dictionary).get("x", 0.0)), "z": float((pin as Dictionary).get("z", 0.0)),
				"selected": selected_id == String((pin as Dictionary).get("id", "")),
			})
	if selected_map_id == _current_map():
		var self_pos := _self_pos()
		for entry: Variant in state.get("quest_targets", []):
			if not entry is Dictionary:
				continue
			var target: Dictionary = entry
			var target_pos := Vector2(float(target.get("x", 0.0)), float(target.get("z", 0.0)))
			entries.append({
				"type": "quest_row", "id": String(target.get("id", "quest")),
				"label": String(target.get("label", "任务目标")),
				"meta": "%dm" % roundi(target_pos.distance_to(self_pos)), "tint": MAP_MARKERS.color_for("quest"),
				"map_id": selected_map_id, "x": target_pos.x, "z": target_pos.y,
				"selected": selected_id == String(target.get("id", "quest")),
			})
	for poi: Dictionary in MAP_MARKERS.filtered_pois(map_data, selected_map_id, filters):
		var kind := String(poi.get("kind", "landmark"))
		var pos: Array = poi.get("position_xz", [0.0, 0.0])
		var px := float(pos[0]) if pos.size() >= 2 else 0.0
		var pz := float(pos[1]) if pos.size() >= 2 else 0.0
		var meta := String(poi.get("subtitle", ""))
		if selected_map_id == _current_map():
			meta = "%dm" % roundi(Vector2(px, pz).distance_to(_self_pos()))
		var poi_id := String(poi.get("id", ""))
		entries.append({
			"type": "poi_row", "id": poi_id, "label": String(poi.get("display_name", "")),
			"meta": meta, "tint": MAP_MARKERS.color_for(kind),
			"map_id": selected_map_id, "x": px, "z": pz, "selected": selected_id == poi_id,
		})
	return entries


func _list_scroll(delta: int) -> void:
	var entries := _list_entries()
	var max_page := maxi(0, entries.size() - LIST_ROWS)
	var next_page := clampi(list_page + delta, 0, max_page)
	if next_page == list_page:
		sound_requested.emit("cancel")
	else:
		list_page = next_page
		sound_requested.emit("tap")
	_redraw()


func _ensure_selected_visible() -> void:
	var entries := _list_entries()
	var found := -1
	for index in entries.size():
		if bool(entries[index].get("selected", false)):
			found = index
			break
	if found >= 0:
		if found < list_page:
			list_page = found
		elif found >= list_page + LIST_ROWS:
			list_page = found - LIST_ROWS + 1
	list_page = clampi(list_page, 0, maxi(0, entries.size() - LIST_ROWS))


func _select_list_entry(entry: Dictionary, _index: int) -> void:
	var type := String(entry.get("type", ""))
	sound_requested.emit("tap")
	match type:
		"pin_row":
			layer = "map"
			selected_id = String(entry.get("id", ""))
			cursor_active = false
			_ensure_selected_visible()
			_redraw()
		"waypoint_row", "poi_row", "quest_row":
			var map_id := String(entry.get("map_id", selected_map_id))
			var x := float(entry.get("x", 0.0))
			var z := float(entry.get("z", 0.0))
			var target_id := String(entry.get("id", ""))
			layer = "map"
			selected_id = target_id
			cursor_active = false
			_focus_map_point(map_id, x, z, 1.7)
			selected_id = target_id
			_ensure_selected_visible()
			_redraw()
		"map_row":
			selected_map_id = String(entry.get("map_id", selected_map_id))
			selected_id = String(entry.get("id", ""))
			cursor_active = false
			_ensure_selected_visible()
			_redraw()
		"continent_row":
			selected_continent_id = String(entry.get("continent_id", selected_continent_id))
			selected_id = String(entry.get("id", ""))
			cursor_active = false
			_ensure_selected_visible()
			_redraw()


func _open_keypad() -> void:
	if map_data == null:
		return
	keypad_open = true
	keypad_field = "x"
	keypad_map_id = selected_map_id if layer == "map" and not selected_map_id.is_empty() else _current_map()
	if keypad_map_id == _current_map():
		var pos := _self_pos()
		keypad_x_text = str(roundi(pos.x))
		keypad_z_text = str(roundi(pos.y))
	else:
		keypad_x_text = ""
		keypad_z_text = ""
	_sync_clip()
	sound_requested.emit("tap")
	_redraw()


func _keypad_press_key(key: String) -> void:
	if key == "confirm":
		_confirm_keypad()
		return
	if key == "switch":
		keypad_field = "z" if keypad_field == "x" else "x"
		sound_requested.emit("tap")
		_redraw()
		return
	var active := keypad_x_text if keypad_field == "x" else keypad_z_text
	match key:
		"back":
			if not active.is_empty():
				active = active.substr(0, active.length() - 1)
		"clear":
			active = ""
		_:
			if active.length() >= 8:
				sound_requested.emit("cancel")
				return
			if key == "-":
				if not active.is_empty():
					sound_requested.emit("cancel")
					return
			elif key == ".":
				if active.contains("."):
					sound_requested.emit("cancel")
					return
			active += key
	if keypad_field == "x":
		keypad_x_text = active
	else:
		keypad_z_text = active
	sound_requested.emit("tap")
	_redraw()


func _confirm_keypad() -> void:
	if not keypad_x_text.is_valid_float() or not keypad_z_text.is_valid_float():
		show_toast("请输入有效坐标", UI.WARN)
		sound_requested.emit("cancel")
		return
	var x := float(keypad_x_text)
	var z := float(keypad_z_text)
	var bounds: Rect2 = map_data.map_bounds(keypad_map_id)
	if not bounds.grow(0.5).has_point(Vector2(x, z)):
		show_toast("坐标超出地图范围", UI.WARN)
		sound_requested.emit("cancel")
		return
	keypad_open = false
	layer = "map"
	if selected_map_id != keypad_map_id:
		selected_map_id = keypad_map_id
		_zoom["map"] = 1.0
		_pan["map"] = Vector2.ZERO
	cursor_active = true
	cursor_map_id = keypad_map_id
	cursor_xz = Vector2(x, z)
	selected_id = "cursor"
	list_mode = "default"
	_focus_map_point(keypad_map_id, x, z, 1.8)
	selected_id = "cursor"
	_ensure_selected_visible()
	sound_requested.emit("map_pin")
	_redraw()


func _handle_keypad_tap(point: Vector2, rects: Dictionary) -> bool:
	var keypad_rect: Rect2 = rects["keypad"]
	var kp := _keypad_layout(keypad_rect)
	if (kp["close"] as Rect2).has_point(point):
		keypad_open = false
		sound_requested.emit("cancel")
		_redraw()
		return true
	if (kp["field_x"] as Rect2).has_point(point):
		keypad_field = "x"
		sound_requested.emit("tap")
		_redraw()
		return true
	if (kp["field_z"] as Rect2).has_point(point):
		keypad_field = "z"
		sound_requested.emit("tap")
		_redraw()
		return true
	for entry: Dictionary in kp["keys"]:
		if (entry["rect"] as Rect2).has_point(point):
			_keypad_press_key(String(entry["key"]))
			return true
	return true


func _press_toolbar_travel(mode: String) -> void:
	var reason := _travel_reason(mode, "", false)
	if not reason.is_empty():
		var text := UI.denial_text(reason)
		if reason == "mode_forbidden":
			text = "此处无法使用该传送"
		show_toast(text, UI.WARN)
		sound_requested.emit("cancel")
		return
	var arm_id := "toolbar_travel:" + mode
	var now := Time.get_ticks_msec()
	if _armed_action == arm_id and now <= _armed_until_ms:
		_armed_action = ""
		sound_requested.emit("tap")
		travel_requested.emit(mode, "")
		return
	_armed_action = arm_id
	_armed_until_ms = now + CONFIRM_MS
	var rule_text: String = map_data.travel_rule_preview(mode, false)
	show_toast("再次点击确认 · %s" % rule_text, UI.GOLD)
	_redraw()


func _toggle_waypoint_list() -> void:
	_armed_action = ""
	if list_mode == "waypoints":
		list_mode = "default"
	else:
		layer = "map"
		selected_map_id = _current_map()
		selected_continent_id = map_continent_of(selected_map_id)
		selected_id = ""
		cursor_active = false
		list_mode = "waypoints"
		list_page = 0
	sound_requested.emit("map_tab")
	_ensure_selected_visible()
	_redraw()


func _ui_press(point: Vector2) -> bool:
	var rects := layout_rects()
	if (rects["close"] as Rect2).has_point(point):
		close_panel(true)
		return true
	if _quick_menu() and rects["browse"].has_point(point):
		_armed_action = ""
		list_mode = "places"
		sound_requested.emit("map_tab")
		_redraw()
		return true
	if layer == "map" and not _quick_menu() and rects["collapse"].has_point(point):
		selected_id = ""
		list_mode = "default"
		list_page = 0
		cursor_active = false
		_armed_action = ""
		sound_requested.emit("map_tab")
		_redraw()
		return true
	if (rects["query"] as Rect2).has_point(point):
		_open_keypad()
		return true
	var tabs: Array = rects["tabs"]
	for index in tabs.size():
		if (tabs[index] as Rect2).has_point(point):
			_set_layer(String(LAYERS[index][0]))
			return true
	if (rects["zoom_out"] as Rect2).has_point(point):
		_zoom_step(-1)
		return true
	if (rects["zoom_in"] as Rect2).has_point(point):
		_zoom_step(1)
		return true
	if (rects["locate"] as Rect2).has_point(point):
		_locate_self()
		return true
	if _can_stop_nav() and (rects["stop_nav"] as Rect2).has_point(point):
		sound_requested.emit("cancel")
		nav_cancel_requested.emit()
		return true
	if (rects["town"] as Rect2).has_point(point):
		_press_toolbar_travel("town")
		return true
	if (rects["random"] as Rect2).has_point(point):
		_press_toolbar_travel("random")
		return true
	if (rects["waypoint_list"] as Rect2).has_point(point):
		_toggle_waypoint_list()
		return true
	if layer == "map":
		for chip: Dictionary in rects["filter_chips"]:
			if (chip["rect"] as Rect2).has_point(point):
				var key := String(chip["key"])
				if key == "all":
					for kind in MAP_MARKERS.FILTER_ORDER:
						filters[kind] = true
				else:
					filters[key] = not bool(filters.get(key, true))
					show_toast(FILTER_LABELS[key] + ("已显示" if filters[key] else "已隐藏"))
				list_page = 0
				_ensure_selected_visible()
				sound_requested.emit("tap")
				_redraw()
				return true
	if _quick_menu():
		return false
	if (rects["list_up"] as Rect2).has_point(point):
		_list_scroll(-LIST_ROWS)
		return true
	if (rects["list_down"] as Rect2).has_point(point):
		_list_scroll(LIST_ROWS)
		return true
	var rows: Array = rects["list_rows"]
	for index in rows.size():
		if (rows[index] as Rect2).has_point(point):
			var entries := _list_entries()
			var entry_index := list_page + index
			if entry_index >= 0 and entry_index < entries.size():
				_select_list_entry(entries[entry_index], entry_index)
				return true
			return true
	var selection := _selection()
	var actions: Array = selection.get("actions", [])
	for index in 3:
		var action_rect: Rect2 = rects["action_%d" % (index + 1)]
		if action_rect.has_point(point):
			if index < actions.size():
				_trigger_action(actions[index])
			else:
				sound_requested.emit("cancel")
			return true
	return false


func _trigger_action(action: Dictionary) -> void:
	if not bool(action.get("enabled", true)):
		show_toast(String(action.get("disabled_text", "无法执行")), UI.WARN)
		sound_requested.emit("cancel")
		return
	var key := String(action.get("key", ""))
	var arm_id := String(action.get("arm_id", key))
	var now := Time.get_ticks_msec()
	if bool(action.get("confirm", false)):
		if _armed_action == arm_id and now <= _armed_until_ms:
			_armed_action = ""
			_execute_action(action)
		else:
			_armed_action = arm_id
			_armed_until_ms = now + CONFIRM_MS
			sound_requested.emit("tap")
			_redraw()
		return
	_armed_action = ""
	_execute_action(action)


func _execute_action(action: Dictionary) -> void:
	var key := String(action.get("key", ""))
	var args: Dictionary = action.get("args", {}) if action.get("args", {}) is Dictionary else {}
	match key:
		"navigate":
			sound_requested.emit("tap")
			navigate_requested.emit(String(args.get("map_id", _current_map())),
				float(args.get("x", 0.0)), float(args.get("z", 0.0)))
		"travel":
			sound_requested.emit("tap")
			travel_requested.emit(String(args.get("mode", "town")), String(args.get("waypoint_id", "")))
		"pin":
			_add_pin(String(args.get("map_id", selected_map_id)), float(args.get("x", 0.0)),
				float(args.get("z", 0.0)), String(args.get("label", "标记")), String(args.get("summary", "")))
		"remove_pin":
			_remove_pin(String(args.get("pin_id", "")))
		"switch_map":
			layer = "map"
			selected_map_id = String(args.get("map_id", selected_map_id))
			selected_continent_id = map_continent_of(selected_map_id)
			selected_id = ""
			cursor_active = false
			cursor_map_id = selected_map_id
			list_mode = "default"
			list_page = 0
			_zoom["map"] = 1.0
			_pan["map"] = Vector2.ZERO
			sound_requested.emit("map_tab")
			_redraw()
		"enter_continent":
			layer = "continent"
			selected_continent_id = String(args.get("continent_id", selected_continent_id))
			selected_id = ""
			cursor_active = false
			list_mode = "default"
			list_page = 0
			_zoom["continent"] = 1.0
			_pan["continent"] = Vector2.ZERO
			sound_requested.emit("map_tab")
			_redraw()


func _add_pin(map_id: String, x: float, z: float, label: String, summary := "") -> String:
	if map_id.is_empty() or map_data == null:
		return ""
	if _shared_pins.size() >= MAX_PINS:
		show_toast("标记数量已达上限", UI.WARN)
		sound_requested.emit("cancel")
		return ""
	_pin_counter += 1
	var pin := {
		"id": "pin.%d" % _pin_counter, "map_id": map_id, "x": x, "z": z,
		"label": label if not label.is_empty() else "标记", "summary": summary,
	}
	_shared_pins.append(pin)
	sound_requested.emit("map_pin")
	_ensure_selected_visible()
	_redraw()
	return String(pin["id"])


func _remove_pin(pin_id: String) -> void:
	if pin_id.is_empty():
		return
	var kept: Array = []
	var removed := false
	for pin: Variant in _shared_pins:
		if pin is Dictionary and String((pin as Dictionary).get("id", "")) == pin_id:
			removed = true
			continue
		kept.append(pin)
	_shared_pins = kept
	if selected_id == pin_id:
		selected_id = ""
	if removed:
		sound_requested.emit("cancel")
		_ensure_selected_visible()
		_redraw()


func _select_marker(marker_id: String) -> void:
	if marker_id.is_empty():
		return
	selected_id = marker_id
	cursor_active = false
	if list_mode == "waypoints" and not marker_id.begins_with("poi.waypoint."):
		list_mode = "default"
		list_page = 0
	_ensure_selected_visible()
	sound_requested.emit("map_pin")
	_redraw()


func _select_map_node(map_id: String) -> void:
	if map_id.is_empty():
		return
	selected_map_id = map_id
	selected_continent_id = map_continent_of(map_id)
	selected_id = "map:" + map_id
	cursor_active = false
	_ensure_selected_visible()
	sound_requested.emit("map_pin")
	_redraw()


func _select_continent_node(continent_id: String) -> void:
	if continent_id.is_empty():
		return
	selected_continent_id = continent_id
	selected_id = "continent:" + continent_id
	cursor_active = false
	_ensure_selected_visible()
	sound_requested.emit("map_pin")
	_redraw()


func _hit_marker_at(view: Rect2, point: Vector2) -> String:
	if map_data == null:
		return ""
	var geo := _layer_geometry("map")
	var best := ""
	var best_dist := 20.0 * _layout_scale
	for marker in _markers():
		var pos := _map_world_to_screen(geo, selected_map_id, float(marker.get("x", 0.0)), float(marker.get("z", 0.0)))
		if not view.grow(8.0).has_point(pos):
			continue
		var radius := 18.0 * _layout_scale
		if bool(marker.get("live", false)) and String(marker.get("kind", "")) in ["monster", "boss"]:
			radius = 13.0 * _layout_scale
		if bool(marker.get("live", false)) and String(marker.get("kind", "")) == "teammate":
			radius = 16.0 * _layout_scale
		var dist := pos.distance_to(point)
		if dist <= radius and dist <= best_dist:
			best = String(marker.get("id", ""))
			best_dist = dist
	return best


func _hit_map_node_at(view: Rect2, point: Vector2) -> String:
	if map_data == null:
		return ""
	var geo := _layer_geometry("continent")
	var maps: Array[String] = map_data.continent_maps(selected_continent_id)
	for map_id in maps:
		if _map_node_screen(geo, map_id).distance_to(point) <= 24.0 * _layout_scale:
			return map_id
	var rect_hit := ""
	var rect_hit_area := INF
	var geo_rect: Rect2 = geo["rect"]
	for map_id in maps:
		var rect_def: Array = map_data.map_rect(map_id)
		var screen_rect := Rect2(
			geo_rect.position + Vector2(float(rect_def[0]), float(rect_def[1])) * geo_rect.size,
			Vector2(float(rect_def[2]), float(rect_def[3])) * geo_rect.size)
		if screen_rect.grow(4.0 * _layout_scale).has_point(point) and view.grow(4.0).has_point(point):
			var area := screen_rect.size.x * screen_rect.size.y
			if area < rect_hit_area:
				rect_hit = map_id
				rect_hit_area = area
	return rect_hit


func _hit_continent_at(view: Rect2, point: Vector2) -> String:
	if map_data == null:
		return ""
	var geo := _layer_geometry("world")
	var rect_hit := ""
	var rect_hit_area := INF
	var geo_rect: Rect2 = geo["rect"]
	for cont in map_data.continents_in_order(true):
		var cont_id := String(cont.get("id", ""))
		if _continent_node_screen(geo, cont_id).distance_to(point) <= 30.0 * _layout_scale:
			return cont_id
		var rect_def: Array = map_data.continent_rect(cont_id)
		var screen_rect := Rect2(
			geo_rect.position + Vector2(float(rect_def[0]), float(rect_def[1])) * geo_rect.size,
			Vector2(float(rect_def[2]), float(rect_def[3])) * geo_rect.size)
		if screen_rect.grow(4.0 * _layout_scale).has_point(point) and view.grow(4.0).has_point(point):
			var area := screen_rect.size.x * screen_rect.size.y
			if area < rect_hit_area:
				rect_hit = cont_id
				rect_hit_area = area
	return rect_hit


func _handle_map_tap(point: Vector2, rects: Dictionary) -> void:
	if map_data == null:
		return
	if layer == "map":
		var view: Rect2 = rects["map_view"]
		if not view.has_point(point):
			return
		var hit := _hit_marker_at(view, point)
		if not hit.is_empty():
			_select_marker(hit)
			return
		var geo := _layer_geometry("map")
		var geo_rect: Rect2 = geo["rect"]
		var uv := (point - geo_rect.position) / geo_rect.size
		if uv.x < -0.005 or uv.x > 1.005 or uv.y < -0.005 or uv.y > 1.005:
			return
		uv = Vector2(clampf(uv.x, 0.0, 1.0), clampf(uv.y, 0.0, 1.0))
		var world: Vector2 = map_data.map_uv_to_world(selected_map_id, uv)
		cursor_active = true
		cursor_map_id = selected_map_id
		cursor_xz = world
		selected_id = "cursor"
		sound_requested.emit("tap")
		_redraw()
	elif layer == "continent":
		var hit := _hit_map_node_at(rects["map_view"], point)
		if not hit.is_empty():
			_select_map_node(hit)
	else:
		var hit := _hit_continent_at(rects["map_view"], point)
		if not hit.is_empty():
			_select_continent_node(hit)


func handle_press(point: Vector2, index: int) -> bool:
	if not visible:
		return false
	if keypad_open:
		_handle_keypad_tap(point, layout_rects())
		return true
	if _ui_press(point):
		return true
	var rects := layout_rects()
	if (rects["map_view"] as Rect2).has_point(point):
		_drag_index = index
		_drag_start = point
		_drag_last = point
		_drag_moved = false
		if not _touches.has(index):
			_touches[index] = point
	return true


func handle_drag(point: Vector2, index: int) -> void:
	if not visible or keypad_open:
		return
	if not _touches.has(index):
		return
	var previous: Vector2 = _touches[index]
	_touches[index] = point
	if _touches.size() >= 2:
		var other_index := -1
		for key: Variant in _touches.keys():
			if int(key) != index:
				other_index = int(key)
				break
		if other_index < 0:
			return
		var other: Vector2 = _touches[other_index]
		var old_center := (previous + other) * 0.5
		var new_center := (point + other) * 0.5
		var old_dist := previous.distance_to(other)
		var new_dist := point.distance_to(other)
		if old_dist > 8.0 and new_dist > 8.0:
			var current_zoom := float(_zoom.get(layer, 1.0))
			_zoom_layer(layer, current_zoom * (new_dist / old_dist), new_center)
			_pan_layer_by(new_center - old_center)
			_drag_moved = true
			_redraw()
		return
	if index == _drag_index:
		var delta := point - _drag_last
		if not _drag_moved and point.distance_to(_drag_start) > 6.0 * _layout_scale:
			_drag_moved = true
		_drag_last = point
		if _drag_moved:
			_pan_layer_by(delta)
			_redraw()


func handle_release(point: Vector2, index: int) -> void:
	if not visible or keypad_open:
		_touches.erase(index)
		return
	_touches.erase(index)
	if index == _drag_index:
		var was_tap := not _drag_moved
		_drag_index = -2
		_drag_moved = false
		if was_tap:
			var rects := layout_rects()
			if (rects["map_view"] as Rect2).has_point(point):
				_handle_map_tap(point, rects)


func handle_tap(point: Vector2) -> bool:
	if not visible:
		return false
	var rects := layout_rects()
	if keypad_open:
		return _handle_keypad_tap(point, rects)
	if _ui_press(point):
		return true
	if (rects["map_view"] as Rect2).has_point(point):
		_handle_map_tap(point, rects)
		return true
	return true


func cancel_pointer(index: int) -> void:
	_touches.erase(index)
	if _drag_index == index:
		_drag_index = -2
		_drag_moved = false


func handle_wheel(point: Vector2, button_index: int) -> bool:
	if not visible or keypad_open:
		return false
	var current := float(_zoom.get(layer, 1.0))
	if button_index == MOUSE_BUTTON_WHEEL_UP:
		_zoom_layer(layer, current * 1.18, point)
	elif button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_zoom_layer(layer, current / 1.18, point)
	else:
		return false
	_redraw()
	return true


func _live_signature() -> String:
	var self_pos := _self_pos()
	var monster_sum := 0.0
	for entry: Variant in state.get("monsters", []):
		if entry is Dictionary:
			var pos: Vector3 = (entry as Dictionary).get("world_pos", Vector3.ZERO)
			monster_sum += pos.x + pos.z * 1.37
	var remote_sum := 0.0
	for entry: Variant in state.get("remotes", []):
		if entry is Dictionary:
			var pos: Vector3 = (entry as Dictionary).get("world_pos", Vector3.ZERO)
			remote_sum += pos.x + pos.z * 1.37
	var quest_sum := 0.0
	for entry: Variant in state.get("quest_targets", []):
		if entry is Dictionary:
			quest_sum += float((entry as Dictionary).get("x", 0.0)) + float((entry as Dictionary).get("z", 0.0))
	var parts: Array[String] = [
		layer, selected_map_id, selected_continent_id, selected_id, cursor_map_id,
		str(cursor_active), str(roundi(cursor_xz.x * 2.0)), str(roundi(cursor_xz.y * 2.0)),
		list_mode, str(list_page), str(keypad_open), keypad_field, keypad_x_text, keypad_z_text,
		str(filters), str(_shared_pins.size()), str(int(ceil(float(_travel_cd()) * 0.05))),
		str(_nav_active()), str(state.get("nav_active", false)), str(_nav_path().get("seq", 0)),
		str(roundi(self_pos.x * 2.0)), str(roundi(self_pos.y * 2.0)),
		str(roundi(_self_facing().x * 4.0)), str(roundi(_self_facing().y * 4.0)),
		str(_level()), str(_waypoints_unlocked().size()), str(_gold()), str(_bag().size()),
		str(_alive()), str(state.get("in_combat_lock", false)),
		str(roundi(monster_sum * 2.0)), str(roundi(remote_sum * 2.0)), str(roundi(quest_sum * 2.0)),
		str(roundf(float(_zoom.get(layer, 1.0)) * 20.0)), str(_pan.get(layer, Vector2.ZERO)),
		_armed_action,
	]
	return "|".join(parts)


# --- drawing: parent chrome --------------------------------------------------

func _text(canvas: CanvasItem, font_size: int, pos: Vector2, value: String, tint: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, bold := false, outline := 0) -> void:
	UI.text(canvas, _fs(font_size), pos, value, tint, align, width, bold, outline)


func _icon_tex(name: String) -> Texture2D:
	if name.is_empty():
		return null
	if _shared_icons.has(name):
		return _shared_icons[name] as Texture2D
	var path := ICON_ROOT + name + ".svg"
	var texture: Texture2D = null
	if ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	_shared_icons[name] = texture
	return texture


func _draw_icon(canvas: CanvasItem, name: String, rect: Rect2, tint := Color.WHITE) -> void:
	var texture := _icon_tex(name)
	if texture != null:
		canvas.draw_texture_rect(texture, rect, false, tint)
	else:
		var center := rect.get_center()
		var radius := minf(rect.size.x, rect.size.y) * 0.4
		canvas.draw_colored_polygon(PackedVector2Array([
			center + Vector2(0, -radius), center + Vector2(radius, 0),
			center + Vector2(0, radius), center + Vector2(-radius, 0),
		]), tint)


func _text_units(text: String) -> int:
	var units := 0
	for index in text.length():
		units += 2 if text.substr(index, 1).unicode_at(0) > 0x2e7f else 1
	return units


func _fit_text(text: String, max_units: int) -> String:
	var units := 0
	for index in text.length():
		var ch := text.substr(index, 1)
		var cost := 2 if ch.unicode_at(0) > 0x2e7f else 1
		if units + cost > max_units:
			return text.substr(0, maxi(0, index - 1)) + "…"
		units += cost
	return text


func _wrap_text(text: String, max_units: int) -> Array[String]:
	var lines: Array[String] = []
	for paragraph in text.split("\n"):
		if paragraph.is_empty():
			lines.append("")
			continue
		var current := ""
		var units := 0
		for index in paragraph.length():
			var ch := paragraph.substr(index, 1)
			var cost := 2 if ch.unicode_at(0) > 0x2e7f else 1
			if units + cost > max_units and not current.is_empty():
				lines.append(current)
				current = ""
				units = 0
			current += ch
			units += cost
		if not current.is_empty():
			lines.append(current)
	return lines


# Fit the playable floor, leaving room for gates and labels. Retain the original
# coordinate system for picking, routes, zoom and pan.
func _prepare_terrain(dungeon: bool) -> void:
	if _terrain_map == selected_map_id:
		return
	_terrain_map = selected_map_id
	_floor_uv = Rect2(0, 0, 1, 1)
	var mask: Image = null
	if dungeon:
		var layout: Dictionary = map_data.map_layout(selected_map_id)
		if not layout.is_empty():
			var bounds: Rect2 = map_data.map_bounds(selected_map_id)
			mask = preload("res://map/dungeon_mask.gd").build(layout, bounds)
			var low := bounds.end
			var high := bounds.position
			for area: Dictionary in layout["walkable_areas"]:
				var radius := Vector2.ONE * float(area.get("width_m", 0.0)) * 0.5
				for point: Array in area.get("polygon_xz", area.get("points_xz", [])):
					var pos := Vector2(point[0], point[1])
					low = low.min(pos - radius)
					high = high.max(pos + radius)
			if high.x > low.x and high.y > low.y:
				_floor_uv = Rect2((low - bounds.position) / bounds.size, (high - low) / bounds.size)
	_terrain.texture = ImageTexture.create_from_image(mask) if mask != null else map_data.texture_for_path(map_data.map_texture_path(selected_map_id))
	_terrain.material.set_shader_parameter("dungeon", mask != null)
	_terrain.material.set_shader_parameter("rendered_city", selected_map_id == "map.embermoon_city")


func _draw() -> void:
	if not visible:
		return
	var rects := layout_rects()
	var scale := _layout_scale
	var now := Time.get_ticks_msec()
	draw_rect(Rect2(Vector2.ZERO, size), Color("#06060ad4"))
	var panel: Rect2 = rects["panel"]
	UI.plate(self, panel, Color("#14131a"), UI.BRASS, 10, 2, false)
	draw_rect(Rect2(_pt(6, 6), Vector2(924, 504) * scale), UI.alpha(UI.BRASS, 0.22), false, maxf(1.0, scale))
	var dungeon: bool = layer == "map" and map_data != null and map_data.map_category(selected_map_id) == "dungeon"
	UI.plate(self, rects["map_view"], Color("#060609") if dungeon else Color("#0a0f15"), Color("#55422f"), 6, 1, false)
	_rim.visible = dungeon
	_terrain.visible = layer == "map" and map_data != null and not selected_map_id.is_empty()
	if _terrain.visible:
		var art: Rect2 = _layer_geometry("map")["rect"]
		_terrain.position = art.position - _map_clip.position
		_terrain.size = art.size
	draw_texture_rect(_steel, Rect2(_pt(5, 4), Vector2(926, 40) * scale), false, Color("#bec2c9"))
	_draw_header(rects)
	_draw_toolbar(rects)
	_draw_filters(rects)
	_draw_sidebar_actions(rects, now)
	if not _quick_menu():
		_draw_list(rects)
		_draw_details(rects, now)


func _draw_header(rects: Dictionary) -> void:
	var scale := _layout_scale
	_draw_icon(self, "compass", Rect2(_pt(16, 7), Vector2(32, 32) * scale))
	_text(self, 18, _pt(54, 30), "月陨舆图", UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1.0, true, 2)
	var tabs: Array = rects["tabs"]
	var icons := ["layer_map", "layer_continent", "layer_world"]
	for index in tabs.size():
		var tab_rect: Rect2 = tabs[index]
		var active := String(LAYERS[index][0]) == layer
		if active:
			UI.plate(self, tab_rect.grow(-2 * scale), Color("#15181d"), UI.BRASS, 3, 1, false)
			draw_line(tab_rect.position + Vector2(7, 32) * scale, tab_rect.end - Vector2(7, 3) * scale, UI.GOLD, scale)
		_draw_icon(self, icons[index], Rect2(tab_rect.position + Vector2(9, 7) * scale, Vector2(21, 21) * scale),
			UI.GOLD if active else UI.PAPER)
		_text(self, 13, tab_rect.position + Vector2(36, 23) * scale, String(LAYERS[index][1]),
			UI.GOLD if active else UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, -1.0, active)
	if layer == "map" and not _quick_menu():
		var back: Rect2 = rects["collapse"]
		UI.plate(self, back, Color("#261e15"), UI.BRASS, 4, 1, false)
		_text(self, 13, back.position + Vector2(0, 23) * scale, "收起", UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER, back.size.x)
	var query_rect: Rect2 = rects["query"]
	UI.plate(self, query_rect, Color("#2a2116") if keypad_open else Color("#1b1c22"),
		UI.GOLD if keypad_open else UI.alpha(UI.BRASS, 0.85), 6, 1, false)
	_draw_icon(self, "compass", Rect2(query_rect.position + Vector2(8, 7) * scale, Vector2(21, 21) * scale),
		UI.GOLD if keypad_open else UI.ASH)
	_text(self, 12, query_rect.position + Vector2(35, 23) * scale, "坐标查询", UI.PAPER if keypad_open else UI.ASH)
	var close_rect: Rect2 = rects["close"]
	UI.plate(self, close_rect, Color("#461e20"), UI.BRASS, 10, 1, false)
	_draw_icon(self, "close", Rect2(close_rect.get_center() - Vector2(12, 12) * scale, Vector2(24, 24) * scale), UI.PAPER)
	draw_rect(Rect2(_pt(12, 43), Vector2(912, 1) * scale), Color("#725737"))


func _can_stop_nav() -> bool:
	return _nav_active() or bool(state.get("nav_active", false)) or not _nav_path().is_empty()


func _draw_toolbar(rects: Dictionary) -> void:
	var scale := _layout_scale
	if not _can_stop_nav() and _travel_cd() <= 0:
		var self_pos := _self_pos()
		var coords_rect: Rect2 = rects["coords"]
		UI.plate(self, coords_rect, Color("#100f16"), Color("#55422f"), 5, 1, false)
		_text(self, 12, coords_rect.position + Vector2(10, 15) * scale,
			"坐标  %d, %d" % [roundi(self_pos.x), roundi(self_pos.y)], UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, -1.0, true)
		var region := ""
		if map_data != null and not _current_map().is_empty():
			region = map_data.region_name(_current_map(), self_pos.x, self_pos.y)
			if region.is_empty():
				region = map_data.map_name(_current_map())
		if region.is_empty():
			region = "未知区域"
		_text(self, 10, coords_rect.position + Vector2(10, 30) * scale, _fit_text(region, 16), UI.TEAL,
			HORIZONTAL_ALIGNMENT_LEFT, -1.0)

	var icon_buttons := {"zoom_out": "zoom_out", "zoom_in": "zoom_in", "locate": "locate"}
	if _can_stop_nav():
		icon_buttons["stop_nav"] = "nav_stop"
	for key: String in icon_buttons:
		var rect: Rect2 = rects[key]
		var active := key == "stop_nav"
		if active:
			UI.plate(self, rect, Color("#24201a"), WARN, 4, 1, false)
		_draw_icon(self, icon_buttons[key], Rect2(rect.get_center() - Vector2.ONE * 12 * scale,
			Vector2.ONE * 24 * scale), UI.GOLD if active else UI.PAPER)

	var nav_rect: Rect2 = rects["nav_status"]
	var nav_text := ""
	var nav_tint := UI.ASH
	var nav_active := _can_stop_nav()
	if nav_active:
		nav_tint = UI.TEAL
		var nav_target_map := String(_nav_path().get("target_map", ""))
		var nav: Variant = state.get("nav", {})
		if nav_target_map.is_empty() and nav is Dictionary:
			nav_target_map = String(nav.get("target_map", ""))
		if nav_target_map.is_empty() or nav_target_map == _current_map():
			nav_text = "寻路中"
		else:
			nav_text = "寻路 · " + map_data.map_name(nav_target_map)
	elif _travel_cd() > 0:
		nav_tint = UI.WARN
		nav_text = "传送冷却 %ds" % int(ceil(float(_travel_cd()) * 0.05))
	_text(self, 11, nav_rect.position + Vector2(0, 22) * scale, _fit_text(nav_text, 18), nav_tint,
		HORIZONTAL_ALIGNMENT_CENTER, nav_rect.size.x, true)


func _draw_filters(rects: Dictionary) -> void:
	var panel: Rect2 = rects["filters_panel"]
	var scale := _layout_scale
	var quick := _quick_menu()
	if quick:
		UI.plate(self, rects["sidebar"], Color("#101116"), Color("#504334"), 3, 1, false)
	else:
		UI.plate(self, panel, Color("#100f16"), Color("#55422f"), 6, 1, false)
	if layer != "map":
		var title := "世界概览"
		var subtitle := ""
		if layer == "continent" and map_data != null:
			var cont: Dictionary = map_data.continent(selected_continent_id)
			title = String(cont.get("display_name", "大陆"))
			subtitle = "已开启" if String(cont.get("status", "open")) == "open" else "尚未开启"
			subtitle += " · %d 个区域" % map_data.continent_maps(selected_continent_id).size()
		elif map_data != null:
			title = String(map_data.world.get("display_name", "世界"))
			subtitle = "点击大陆节点或列表查看区域"
		_text(self, 10, panel.position + Vector2(10, 21) * scale, _fit_text(title, 16), UI.GOLD,
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, true)
		_text(self, 8, panel.position + Vector2(10, 37) * scale, _fit_text(subtitle, 30), UI.MUTED)
		return
	for chip: Dictionary in rects["filter_chips"]:
		var key := String(chip["key"])
		var chip_rect: Rect2 = chip["rect"]
		var active := not filters.values().has(false) if key == "all" else bool(filters.get(key, true))
		var symbol := "filter" if key == "all" else MAP_MARKERS.icon_name(key)
		var half := (19.0 if quick else 14.0) * scale
		_draw_icon(self, symbol, Rect2(chip_rect.get_center() - Vector2.ONE * half, Vector2.ONE * half * 2),
			Color.WHITE if active else Color("#656369"))
		if active:
			draw_line(chip_rect.get_center() + Vector2(-8, 19) * scale,
				chip_rect.get_center() + Vector2(8, 19) * scale, UI.BRASS, 2 * scale)


func _draw_quick_title(rects: Dictionary) -> void:
	var s := _layout_scale
	var side: Rect2 = rects["sidebar"]
	var center := side.get_center().x
	var name_text: String = map_data.map_name(selected_map_id) if map_data != null else ""
	var meta: Dictionary = map_data.map_meta(selected_map_id) if map_data != null else {}
	if int(meta.get("layers", 1)) > 1:
		name_text += " · 第%d层" % int(meta["layer"])
	_text(self, 18, _pt(716, 83), name_text, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER, side.size.x, true, 2)
	for sign_x in [-1, 1]:
		draw_line(Vector2(center + sign_x * 9 * s, _pt(0, 99).y),
			Vector2(center + sign_x * 90 * s, _pt(0, 99).y), UI.BRASS, s)
	UI.glyph(self, "diamond", Rect2(_pt(811, 90), Vector2(18, 18) * s), UI.GOLD)


func _draw_sidebar_actions(rects: Dictionary, now: int) -> void:
	var s := _layout_scale
	var quick := _quick_menu()
	if quick:
		_draw_quick_title(rects)
	for entry in [["browse", "layer_map", "地点"], ["town", "travel_town", "回城"],
			["random", "travel_random", "随机"], ["waypoint_list", "waypoint", "传送"]]:
		if not quick and entry[0] == "browse":
			continue
		var key := String(entry[0])
		var rect: Rect2 = rects[key]
		var ready_now := key not in ["town", "random"] or _travel_reason(key, "", false).is_empty()
		var armed := ready_now and _armed_action == "toolbar_travel:" + key and now <= _armed_until_ms
		var highlight := armed or (key == "waypoint_list" and list_mode == "waypoints")
		var edge := UI.GOLD if highlight else (UI.BRASS if ready_now else Color("#544a43"))
		var label := "确认" if armed else String(entry[2])
		var tint := UI.GOLD if highlight else (UI.PAPER if ready_now else UI.MUTED)
		if not quick:
			UI.plate(self, rect, Color("#302419") if highlight else Color("#141a22"), edge, 4, 1, false)
			_draw_icon(self, entry[1], Rect2(rect.position + Vector2(4, 9) * s, Vector2(22, 22) * s), tint)
			_text(self, 12, rect.position + Vector2(30, 25) * s, label, tint)
			continue
		UI.plate(self, rect, Color("#392916") if armed else Color("#141a22"), edge, 3, 1, false)
		var metal := Color("#ffce88") if armed else (Color.WHITE if ready_now else Color("#727278"))
		draw_texture_rect(_steel, rect.grow(-3 * s), false, metal)
		draw_rect(rect.grow(-3 * s), UI.alpha(edge, 0.66), false, s)
		draw_line(rect.position + Vector2(57, 9) * s, rect.position + Vector2(57, 48) * s, UI.alpha(edge, 0.56), s)
		_draw_icon(self, entry[1], Rect2(rect.position + Vector2(11, 7) * s, Vector2(43, 43) * s),
			Color.WHITE if ready_now else UI.MUTED)
		_text(self, 19, rect.position + Vector2(53, 36) * s, label[0] + "   " + label[1],
			tint, HORIZONTAL_ALIGNMENT_CENTER, 117 * s, true, 2)


func _draw_list(rects: Dictionary) -> void:
	var panel: Rect2 = rects["list_panel"]
	var scale := _layout_scale
	UI.plate(self, panel, Color("#100f16"), Color("#55422f"), 6, 1, false)
	var entries := _list_entries()
	var title := "地点列表"
	if layer == "world":
		title = "大陆"
	elif layer == "continent":
		title = "区域地图"
	elif list_mode == "waypoints":
		title = "传送阵"
	_text(self, 12, panel.position + Vector2(10, 20) * scale, title, UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1.0, true)
	var max_page := maxi(0, entries.size() - LIST_ROWS)
	if entries.size() > LIST_ROWS:
		_text(self, 10, panel.position + Vector2(61, 19) * scale, "%d-%d / %d" % [
			mini(list_page + 1, entries.size()), mini(list_page + LIST_ROWS, entries.size()), entries.size()],
			UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 63.0 * scale)
	var up_rect: Rect2 = rects["list_up"]
	var down_rect: Rect2 = rects["list_down"]
	UI.plate(self, up_rect, Color("#1b1c22"), Color("#55422f") if list_page > 0 else Color("#343038"), 4, 1, false)
	UI.glyph(self, "chevron", up_rect.grow(-4.0 * scale), UI.GOLD if list_page > 0 else UI.MUTED, PI)
	UI.plate(self, down_rect, Color("#1b1c22"), Color("#55422f") if list_page < max_page else Color("#343038"), 4, 1, false)
	UI.glyph(self, "chevron", down_rect.grow(-4.0 * scale), UI.GOLD if list_page < max_page else UI.MUTED, 0.0)
	var rows: Array = rects["list_rows"]
	if entries.is_empty():
		_text(self, 9, panel.position + Vector2(10, 98) * scale, "当前筛选无地点", UI.MUTED,
			HORIZONTAL_ALIGNMENT_CENTER, (panel.size.x - 20.0 * scale))
		return
	for row_index in rows.size():
		var entry_index := list_page + row_index
		if entry_index >= entries.size():
			break
		var entry: Dictionary = entries[entry_index]
		var row_rect: Rect2 = rows[row_index]
		var selected := bool(entry.get("selected", false))
		var tint: Color = entry.get("tint", UI.ASH)
		UI.plate(self, row_rect, Color("#2a2116") if selected else Color("#15151c"),
			UI.GOLD if selected else Color("#2b2830"), 4, 1, false)
		if selected:
			draw_rect(Rect2(row_rect.position + Vector2(0, 4) * scale,
				Vector2(2.5 * scale, row_rect.size.y - 8.0 * scale)), UI.GOLD)
		draw_circle(row_rect.position + Vector2(12, row_rect.size.y * 0.5 / scale) * scale, 4.0 * scale, Color("#0b0c0d"))
		draw_circle(row_rect.position + Vector2(12, row_rect.size.y * 0.5 / scale) * scale, 2.8 * scale, tint)
		var meta := _fit_text(String(entry.get("meta", "")), 10)
		var label_width := row_rect.size.x - 30.0 * scale
		if not meta.is_empty():
			_text(self, 10, row_rect.position + Vector2(row_rect.size.x - 60.0 * scale, 17.0 * scale), meta, UI.MUTED,
				HORIZONTAL_ALIGNMENT_RIGHT, 54.0 * scale)
			label_width -= 56.0 * scale
		_text(self, 11, row_rect.position + Vector2(22, 18) * scale, _fit_text(String(entry.get("label", "")), 20),
			UI.PAPER if selected else UI.ASH, HORIZONTAL_ALIGNMENT_LEFT, label_width, selected)


func _draw_details(rects: Dictionary, now: int) -> void:
	var panel: Rect2 = rects["details_panel"]
	var scale := _layout_scale
	UI.plate(self, panel, Color("#100f16"), Color("#55422f"), 6, 1, false)
	var selection := _selection()
	if selection["kind"] == "none":
		return
	var icon_rect := Rect2(panel.position + Vector2(10, 10) * scale, Vector2(36, 36) * scale)
	UI.plate(self, icon_rect, Color("#16141c"), UI.alpha(selection.get("tint", UI.MUTED), 0.75), 6, 1, false)
	var icon_size := 26.0 * scale
	_draw_icon(self, String(selection.get("icon", "compass")),
		Rect2(icon_rect.get_center() - Vector2(icon_size, icon_size) * 0.5, Vector2(icon_size, icon_size)),
		Color(1, 1, 1, 0.95))
	var title := String(selection.get("title", "选择地点"))
	var subtitle := String(selection.get("subtitle", ""))
	var summary := String(selection.get("summary", ""))
	_text(self, 13, panel.position + Vector2(54, 24) * scale, _fit_text(title, 20), UI.PAPER,
		HORIZONTAL_ALIGNMENT_LEFT, 146.0 * scale, true)
	_text(self, 10, panel.position + Vector2(54, 41) * scale, _fit_text(subtitle, 26),
		Color(selection.get("tint", UI.MUTED)), HORIZONTAL_ALIGNMENT_LEFT, 146.0 * scale)
	draw_rect(Rect2(panel.position + Vector2(10, 52) * scale, Vector2(188, 1) * scale), Color("#3c353a"))
	var lines: Array[Dictionary] = []
	if not summary.is_empty():
		lines.append({"text": summary, "tint": UI.ASH})
	for entry: Variant in selection.get("lines", []):
		if entry is Dictionary:
			lines.append(entry)
	var wrapped: Array[Dictionary] = []
	for entry: Dictionary in lines:
		var text_value := String(entry.get("text", ""))
		var tint: Color = entry.get("tint", UI.ASH)
		for piece in _wrap_text(text_value, 35):
			wrapped.append({"text": piece, "tint": tint})
	var max_lines := 7
	var compact: bool = wrapped.size() > 5 and not selection.get("actions", []).is_empty()
	var cursor_y := panel.position.y + (63.0 if compact else 66.0) * scale
	var line_height := (10.0 if compact else 14.0) * scale
	for index in range(mini(wrapped.size(), max_lines)):
		var entry: Dictionary = wrapped[index]
		var text_value := String(entry.get("text", ""))
		if index == max_lines - 1 and wrapped.size() > max_lines:
			text_value = _fit_text(text_value, 32) + "…"
		_text(self, 9 if compact else 10, Vector2(panel.position.x + 12.0 * scale, cursor_y), text_value,
			entry.get("tint", UI.ASH), HORIZONTAL_ALIGNMENT_LEFT, 184.0 * scale)
		cursor_y += line_height
	var actions: Array = selection.get("actions", [])
	if actions.is_empty():
		return
	for index in 3:
		var action_rect: Rect2 = rects["action_%d" % (index + 1)]
		if index >= actions.size():
			continue
		var action: Dictionary = actions[index]
		var enabled := bool(action.get("enabled", true))
		var tone := String(action.get("tone", "secondary"))
		var label := String(action.get("label", "操作"))
		var armed := bool(action.get("confirm", false)) and _armed_action == String(action.get("arm_id", "")) and now <= _armed_until_ms
		if armed:
			label = "确认" + label.substr(0, 2)
		var fill := Color("#1b1c22")
		var edge := UI.alpha(UI.BRASS, 0.8)
		var text_tint := UI.ASH
		if not enabled:
			fill = Color("#191a20")
			edge = Color("#3c3a40")
			text_tint = UI.MUTED
		elif armed:
			fill = Color("#3a2a16")
			edge = WARN
			text_tint = UI.PAPER
		elif tone == "primary":
			fill = Color("#2a2116")
			edge = UI.GOLD
			text_tint = UI.GOLD
		elif tone == "travel":
			fill = Color("#1c2420")
			edge = UI.alpha(UI.TEAL, 0.75)
			text_tint = UI.TEAL
		elif tone == "danger":
			fill = Color("#2a1718")
			edge = UI.alpha(UI.RED_LIGHT, 0.75)
			text_tint = UI.RED_LIGHT
		UI.plate(self, action_rect, fill, edge, 6, 1, false)
		_text(self, 12 if label.length() <= 3 else 11, action_rect.position + Vector2(0, action_rect.size.y * 0.5 + 4.0 * scale),
			label, text_tint, HORIZONTAL_ALIGNMENT_CENTER, action_rect.size.x, enabled)


# --- drawing: clipped map canvas -------------------------------------------

func _draw_map_canvas() -> void:
	if not visible or _map_clip == null or map_data == null:
		return
	var rects := layout_rects()
	var view: Rect2 = rects["map_view"]
	_view_rect = view
	var canvas := _map_clip
	canvas.draw_set_transform(-view.position, 0.0, Vector2.ONE)
	var now := Time.get_ticks_msec()
	if layer != "map":
		canvas.draw_rect(view, Color("#0a0f15"))
	match layer:
		"map":
			_draw_map_layer(canvas, rects, view, now)
		"continent":
			_draw_continent_layer(canvas, rects, view, now)
		_:
			_draw_world_layer(canvas, rects, view, now)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var scale := _layout_scale
	canvas.draw_rect(Rect2(Vector2.ZERO, view.size), Color("#55422f"), false, maxf(1.0, 1.5 * scale))
	var corner := 14.0 * scale
	var inset := 3.0 * scale
	var edges := [
		[Vector2(inset, inset), Vector2(inset + corner, inset), Vector2(inset, inset + corner)],
		[Vector2(view.size.x - inset, inset), Vector2(view.size.x - inset - corner, inset), Vector2(view.size.x - inset, inset + corner)],
		[Vector2(inset, view.size.y - inset), Vector2(inset + corner, view.size.y - inset), Vector2(inset, view.size.y - inset - corner)],
		[Vector2(view.size.x - inset, view.size.y - inset), Vector2(view.size.x - inset - corner, view.size.y - inset), Vector2(view.size.x - inset, view.size.y - inset - corner)],
	]
	for edge in edges:
		canvas.draw_line(edge[0], edge[1], UI.alpha(UI.GOLD, 0.75), 1.6 * scale, true)
		canvas.draw_line(edge[0], edge[2], UI.alpha(UI.GOLD, 0.75), 1.6 * scale, true)
	# Keypad and toast share the screen-space coordinate system used by the
	# header/list rects; translate them into the clipped canvas local space.
	canvas.draw_set_transform(-view.position, 0.0, Vector2.ONE)
	if keypad_open:
		_draw_keypad(canvas, rects, view, now)
	_draw_toast(canvas, view, now)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _clip_segment(a: Vector2, b: Vector2, rect: Rect2) -> Array:
	var dx := b.x - a.x
	var dz := b.y - a.y
	var p := [-dx, dx, -dz, dz]
	var q := [a.x - rect.position.x, rect.end.x - a.x, a.y - rect.position.y, rect.end.y - a.y]
	var t0 := 0.0
	var t1 := 1.0
	for index in 4:
		var pi: float = p[index]
		var qi: float = q[index]
		if absf(pi) < 1e-9:
			if qi < 0.0:
				return []
			continue
		var t := qi / pi
		if pi < 0.0:
			if t > t1:
				return []
			if t > t0:
				t0 = t
		else:
			if t < t0:
				return []
			if t < t1:
				t1 = t
	return [a + Vector2(dx, dz) * t0, a + Vector2(dx, dz) * t1]


func _draw_map_fallback(canvas: CanvasItem, rect: Rect2, map_id: String) -> void:
	canvas.draw_rect(rect, Color("#131820"))
	var layout: Dictionary = map_data.map_layout(map_id)
	var bounds: Rect2 = map_data.map_bounds(map_id)
	var px_per_m := rect.size.x / maxf(1.0, bounds.size.x)
	var to_screen := func(x: float, z: float) -> Vector2:
		var uv: Vector2 = map_data.world_to_map_uv(map_id, x, z)
		return rect.position + Vector2(uv.x * rect.size.x, uv.y * rect.size.y)
	for area: Variant in layout.get("walkable_areas", []):
		if not area is Dictionary:
			continue
		var kind := String((area as Dictionary).get("kind", ""))
		var raw_points: Variant = (area as Dictionary).get("polygon_xz", (area as Dictionary).get("points_xz", []))
		if not raw_points is Array:
			continue
		var points := PackedVector2Array()
		for point: Variant in raw_points:
			if point is Array and (point as Array).size() >= 2:
				points.append(to_screen.call(float((point as Array)[0]), float((point as Array)[1])))
		if points.size() < 2:
			continue
		if kind == "corridor":
			var width := maxf(3.0, float((area as Dictionary).get("width_m", 3.0)) * px_per_m)
			canvas.draw_polyline(points, Color("#2a2620"), width, true)
		else:
			if points.size() >= 3:
				var closed := PackedVector2Array(points)
				closed.append(points[0])
				canvas.draw_colored_polygon(points, Color("#2b2721"))
				canvas.draw_polyline(closed, Color("#4a3f2e"), 1.2 * _layout_scale, true)
	for road: Variant in layout.get("roads", []):
		if not road is Dictionary:
			continue
		var raw: Variant = (road as Dictionary).get("points_xz", [])
		if not raw is Array or (raw as Array).size() < 2:
			continue
		var points := PackedVector2Array()
		for point: Variant in raw:
			if point is Array and (point as Array).size() >= 2:
				points.append(to_screen.call(float((point as Array)[0]), float((point as Array)[1])))
		if points.size() >= 2:
			canvas.draw_polyline(points, Color("#5a4a34"), maxf(2.0, 1.4 * px_per_m), true)


func _draw_map_regions(canvas: CanvasItem, geo: Dictionary) -> void:
	var regions: Variant = map_data.map_meta(selected_map_id).get("regions", [])
	if not regions is Array:
		return
	var ms := _layout_scale
	for region: Variant in regions:
		if not region is Dictionary:
			continue
		var polygon: Variant = (region as Dictionary).get("polygon_xz", [])
		if not polygon is Array or (polygon as Array).size() < 3:
			continue
		var region_id := String((region as Dictionary).get("id", ""))
		var forbid: Variant = (region as Dictionary).get("forbid", [])
		var is_forbid := forbid is Array and not (forbid as Array).is_empty()
		var is_safe := region_id.ends_with("_safe") or region_id.contains("safe")
		if not is_forbid and not is_safe:
			continue
		var points := PackedVector2Array()
		for point: Variant in polygon:
			if point is Array and (point as Array).size() >= 2:
				var uv: Vector2 = map_data.world_to_map_uv(selected_map_id, float((point as Array)[0]), float((point as Array)[1]))
				points.append(_uv_to_screen(geo, uv))
		if points.size() < 3:
			continue
		var closed := PackedVector2Array(points)
		closed.append(points[0])
		if is_forbid:
			canvas.draw_colored_polygon(points, Color(0.78, 0.18, 0.16, 0.16))
			canvas.draw_polyline(closed, Color(0.95, 0.35, 0.28, 0.62), 1.4 * ms, true)
		else:
			canvas.draw_colored_polygon(points, Color(0.96, 0.82, 0.5, 0.05))
			canvas.draw_polyline(closed, Color(0.96, 0.82, 0.5, 0.34), 1.0 * ms, true)


func _draw_nav_path(canvas: CanvasItem, geo: Dictionary, view: Rect2, now: int) -> void:
	var path_info := _nav_path()
	if not bool(state.get("nav_active", _nav_active())):
		return
	if path_info.is_empty() or String(path_info.get("map_id", "")) != selected_map_id:
		return
	var raw_path: Variant = path_info.get("path", [])
	if not raw_path is Array:
		return
	var ms := _layout_scale
	var points: Array[Vector2] = []
	if selected_map_id == _current_map():
		points.append(_map_world_to_screen(geo, selected_map_id, _self_pos().x, _self_pos().y))
	for entry: Variant in raw_path:
		if entry is Vector2:
			points.append(_map_world_to_screen(geo, selected_map_id, (entry as Vector2).x, (entry as Vector2).y))
	if points.size() < 2:
		return
	var clip_rect := view.grow(-4.0 * ms)
	var segments: Array = []
	for index in range(points.size() - 1):
		var clipped := _clip_segment(points[index], points[index + 1], clip_rect)
		if clipped.size() == 2:
			segments.append(clipped)
	for seg: Array in segments:
		canvas.draw_line(seg[0], seg[1], Color("#071013cc"), 5.0 * ms, true)
	for seg: Array in segments:
		canvas.draw_line(seg[0], seg[1], Color("#7fe7d4"), 2.2 * ms, true)
	for index in range(1, points.size() - 1):
		var point := points[index]
		if clip_rect.has_point(point):
			canvas.draw_circle(point, 3.0 * ms, Color("#071013"))
			canvas.draw_circle(point, 2.0 * ms, Color("#f3e3bd"))
	var target_map := String(path_info.get("target_map", ""))
	if target_map == selected_map_id:
		var goal_uv: Vector2 = map_data.world_to_map_uv(selected_map_id, float(path_info.get("x", 0.0)), float(path_info.get("z", 0.0)))
		var goal := _uv_to_screen(geo, goal_uv)
		if view.grow(-6.0).has_point(goal):
			var pulse := fmod(float(now) * 0.001, 1.0)
			canvas.draw_arc(goal, (7.0 + pulse * 8.0) * ms, 0.0, TAU, 24, Color(0.5, 0.9, 0.83, (1.0 - pulse) * 0.8), 1.8 * ms, true)
			canvas.draw_arc(goal, 7.0 * ms, 0.0, TAU, 24, UI.GOLD, 2.0 * ms, true)


func _draw_compass(canvas: CanvasItem, center: Vector2, radius: float) -> void:
	var ms := _layout_scale
	canvas.draw_circle(center, radius, Color("#0b1014cc"))
	canvas.draw_arc(center, radius, 0.0, TAU, 28, UI.alpha(UI.BRASS, 0.85), 1.3 * ms, true)
	for index in 4:
		var angle := float(index) * PI * 0.5
		var dir := Vector2(cos(angle), sin(angle))
		canvas.draw_line(center + dir * radius * 0.18, center + dir * radius * 0.72, UI.alpha(UI.BRASS, 0.8), 1.0 * ms, true)
	canvas.draw_line(center, center + Vector2(0, -radius * 0.68), UI.GOLD, 1.8 * ms, true)
	canvas.draw_colored_polygon(PackedVector2Array([
		center + Vector2(0, -radius * 0.86), center + Vector2(-radius * 0.15, -radius * 0.52),
		center + Vector2(radius * 0.15, -radius * 0.52),
	]), UI.GOLD)
	_text(canvas, 8, center + Vector2(-radius, -radius * 0.9), "北", UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, true, 2)


func _draw_map_title(canvas: CanvasItem, view: Rect2, ms: float) -> void:
	if map_data == null:
		return
	var meta: Dictionary = map_data.map_meta(selected_map_id)
	var category := String(meta.get("category", "wild"))
	var level_range: Array = map_data.map_level_range(selected_map_id)
	var preview := selected_map_id != _current_map()
	var title := "%s · %s · Lv.%d-%d" % [map_data.map_name(selected_map_id),
		map_data.category_label(category), int(level_range[0]), int(level_range[1])]
	var pill := Rect2(view.position + Vector2(10, 10) * ms, Vector2(230, 30) * ms)
	if preview:
		pill.size.x = 264.0 * ms
	UI.plate(canvas, pill, Color("#0d1014e6"), UI.RARE if preview else UI.alpha(UI.BRASS, 0.9), 5, 1, false)
	canvas.draw_circle(pill.position + Vector2(12, 15) * ms, 3.6 * ms, map_data.category_color(category))
	var label_width := pill.size.x - 30.0 * ms
	if preview:
		label_width -= 30.0 * ms
		_text(canvas, 8, pill.position + Vector2(pill.size.x - 34.0 * ms, 17.0 * ms), "预览", UI.RARE,
			HORIZONTAL_ALIGNMENT_RIGHT, 28.0 * ms, true)
	_text(canvas, 11, pill.position + Vector2(22, 20) * ms, _fit_text(title, 33), UI.PAPER,
		HORIZONTAL_ALIGNMENT_LEFT, label_width, true)


# Try the other side of the symbol before dropping a crowded label.
func _place_label(view: Rect2, pos: Vector2, gap: float, extent: Vector2,
		labels: Array[Rect2], icons: Array[Rect2]) -> Rect2:
	for direction in [Vector2.DOWN, Vector2.UP, Vector2.RIGHT, Vector2.LEFT]:
		var center: Vector2 = pos + direction * (extent * 0.5 + Vector2.ONE * gap)
		var box := Rect2(center - extent * 0.5, extent)
		if direction.x == 0.0:
			box.position.x = clampf(box.position.x, view.position.x + 6 * _layout_scale,
				view.end.x - extent.x - 6 * _layout_scale)
		if not view.encloses(box):
			continue
		var clear := true
		for obstacle in icons:
			if box.intersects(obstacle):
				clear = false
				break
		if clear:
			for label in labels:
				if box.intersects(label.grow(_layout_scale)):
					clear = false
					break
		if clear:
			labels.append(box)
			return box
	return Rect2()


func _draw_gate(canvas: CanvasItem, pos: Vector2, ms: float) -> void:
	canvas.draw_set_transform(pos - _view_rect.position, 0, Vector2(ms, ms * 0.42))
	canvas.draw_circle(Vector2(0, 14), 12, Color("#1a1009"))
	canvas.draw_arc(Vector2(0, 14), 10, 0, TAU, 24, UI.GOLD, 2.5, true)
	canvas.draw_set_transform(-_view_rect.position, 0, Vector2.ONE)
	for i in 2:
		var tip := pos + Vector2.DOWN * (4 - i * 6) * ms
		var chevron := PackedVector2Array([tip + Vector2(-7, -6) * ms, tip, tip + Vector2(7, -6) * ms])
		canvas.draw_polyline(chevron, Color("#251401"), 6 * ms, true)
		canvas.draw_polyline(chevron, Color("#ffd560") if i == 0 else Color("#ee9f29"), 3 * ms, true)


func _draw_marker(canvas: CanvasItem, geo: Dictionary, view: Rect2, marker: Dictionary, now: int,
		selected: bool, placed_labels: Array[Rect2], placed_icons: Array[Rect2]) -> void:
	var ms := _layout_scale
	var kind := String(marker.get("kind", "landmark"))
	var pos := _map_world_to_screen(geo, selected_map_id, float(marker.get("x", 0.0)), float(marker.get("z", 0.0)))
	if not view.grow(28.0 * ms).has_point(pos):
		return
	var live := bool(marker.get("live", false))
	var pulse := 0.5 + 0.5 * sin(float(now) * 0.006)
	if live and kind in ["monster", "boss"]:
		var radius := (6.0 if kind == "boss" else 3.8) * ms
		canvas.draw_circle(pos, radius + 1.3 * ms, Color("#0b0c0d"))
		canvas.draw_circle(pos, radius, MAP_MARKERS.color_for(kind))
		if kind == "boss":
			canvas.draw_arc(pos, radius + 2.6 * ms, 0.0, TAU, 18, UI.GOLD if selected else UI.alpha(UI.GOLD, 0.6), 1.2 * ms, true)
		return
	if kind == "teammate":
		canvas.draw_circle(pos, 7.0 * ms, Color("#0b0c0d"))
		canvas.draw_circle(pos, 5.0 * ms, MAP_MARKERS.color_for("teammate"))
		canvas.draw_arc(pos, 7.6 * ms, 0.0, TAU, 18, UI.alpha(UI.PAPER, 0.7), 1.0 * ms, true)
		_text(canvas, 8, pos + Vector2(-50.0 * ms, 18.0 * ms), _fit_text(String(marker.get("label", "同行者")), 10),
			UI.RARE, HORIZONTAL_ALIGNMENT_CENTER, 100.0 * ms, false, 2)
		return
	var zoom := float(_zoom.get("map", 1.0))
	var icon_size := (25.0 if kind == "portal" else 21.0) * ms
	if kind == "landmark" and zoom < 1.35 and not selected:
		icon_size = 17.0 * ms
	var tint := Color.WHITE
	if kind == "waypoint":
		var wp_id := String(marker.get("waypoint_id", ""))
		if not map_data.waypoint_is_unlocked(wp_id, _waypoints_unlocked()):
			tint = Color(0.62, 0.64, 0.7, 0.72)
	elif kind == "pin":
		tint = Color(0.85, 0.95, 1.0, 1.0)
	if selected:
		canvas.draw_arc(pos, icon_size * 0.72 + 2.0 * ms, 0.0, TAU, 28, UI.alpha(UI.GOLD, 0.55 + 0.35 * pulse),
			(1.8 + 0.8 * pulse) * ms, true)
	if kind == "quest":
		canvas.draw_arc(pos, icon_size * 0.74 + (2.0 + pulse * 3.0) * ms, 0.0, TAU, 24,
			UI.alpha(MAP_MARKERS.color_for("quest"), 0.35 + 0.4 * (1.0 - pulse)), 1.6 * ms, true)
	if kind == "portal":
		_draw_gate(canvas, pos, ms)
	else:
		_draw_icon(canvas, MAP_MARKERS.icon_name(kind),
			Rect2(pos - Vector2(icon_size, icon_size) * 0.5, Vector2(icon_size, icon_size)), tint)
	if not selected and zoom < 2.25 and kind not in ["waypoint", "portal", "boss", "quest", "pin"]:
		return
	var fitted := _fit_text(String(marker.get("label", "")), 22)
	if fitted.is_empty():
		return
	var extent := Vector2(_text_units(fitted) * 6 + 8, 16) * ms
	var box := _place_label(view, pos, icon_size * 0.5 + 2 * ms, extent, placed_labels, placed_icons)
	if box.has_area():
		var tint_text := UI.GOLD if selected or kind == "portal" else UI.PAPER
		_text(canvas, 11, box.position + Vector2(0, 12) * ms, fitted, tint_text,
			HORIZONTAL_ALIGNMENT_CENTER, box.size.x, true, 3)


func _draw_self_arrow(canvas: CanvasItem, geo: Dictionary, view: Rect2, now: int,
		labels: Array[Rect2], icons: Array[Rect2]) -> void:
	if selected_map_id != _current_map():
		return
	var ms := _layout_scale
	var pos := _map_world_to_screen(geo, selected_map_id, _self_pos().x, _self_pos().y)
	if not view.has_point(pos):
		return
	var pulse := 0.5 + 0.5 * sin(float(now) * 0.005)
	if _alive():
		for ring in range(5, 0, -1):
			canvas.draw_circle(pos, (6 + ring * 3) * ms, Color(0.1, 1.0, 0.68, 0.09))
		canvas.draw_circle(pos, 10 * ms, Color("#081e21ed"))
		canvas.draw_arc(pos, (13.0 + pulse * 2.5) * ms, 0.0, TAU, 24, UI.alpha(UI.TEAL, 0.68 + 0.2 * (1.0 - pulse)),
			1.4 * ms, true)
	var dir := _self_facing()
	var side := Vector2(-dir.y, dir.x)
	var outer := PackedVector2Array([
		pos + dir * 11.0 * ms, pos - dir * 6.5 * ms + side * 6.5 * ms,
		pos - dir * 2.5 * ms, pos - dir * 6.5 * ms - side * 6.5 * ms,
	])
	canvas.draw_colored_polygon(outer, Color("#0a1114"))
	var inner := PackedVector2Array([
		pos + dir * 8.6 * ms, pos - dir * 4.8 * ms + side * 4.8 * ms,
		pos - dir * 1.2 * ms, pos - dir * 4.8 * ms - side * 4.8 * ms,
	])
	canvas.draw_colored_polygon(inner, Color("#a4ffdf"))
	if selected_id.is_empty():
		var coords := "(%d, %d)" % [roundi(_self_pos().x), roundi(_self_pos().y)]
		var box := _place_label(view, pos, 16 * ms, Vector2(coords.length() * 7 + 10, 18) * ms, labels, icons)
		if box.has_area():
			_text(canvas, 12, box.position + Vector2(0, 14) * ms, coords, Color("#80ffd0"),
				HORIZONTAL_ALIGNMENT_CENTER, box.size.x, true, 3)


func _draw_cursor_marker(canvas: CanvasItem, geo: Dictionary, view: Rect2, now: int) -> void:
	if not cursor_active or cursor_map_id != selected_map_id:
		return
	var ms := _layout_scale
	var pos := _map_world_to_screen(geo, selected_map_id, cursor_xz.x, cursor_xz.y)
	if not view.grow(16.0 * ms).has_point(pos):
		return
	var selected := selected_id == "cursor"
	var tint := UI.GOLD if selected else UI.PAPER
	canvas.draw_line(pos + Vector2(-9, 0) * ms, pos + Vector2(9, 0) * ms, Color("#0b0c0d"), 3.4 * ms, true)
	canvas.draw_line(pos + Vector2(0, -9) * ms, pos + Vector2(0, 9) * ms, Color("#0b0c0d"), 3.4 * ms, true)
	canvas.draw_line(pos + Vector2(-8, 0) * ms, pos + Vector2(8, 0) * ms, tint, 1.5 * ms, true)
	canvas.draw_line(pos + Vector2(0, -8) * ms, pos + Vector2(0, 8) * ms, tint, 1.5 * ms, true)
	canvas.draw_arc(pos, 6.5 * ms, 0.0, TAU, 20, tint, 1.5 * ms, true)
	if selected:
		var pulse := fmod(float(now) * 0.001, 1.0)
		canvas.draw_arc(pos, (10.0 + pulse * 7.0) * ms, 0.0, TAU, 24, UI.alpha(UI.GOLD, (1.0 - pulse) * 0.8),
			1.6 * ms, true)
	var label := "%d, %d" % [roundi(cursor_xz.x), roundi(cursor_xz.y)]
	var plate := Rect2(pos + Vector2(12, -26) * ms, Vector2(70, 20) * ms)
	if plate.end.x > view.end.x - 6.0 * ms:
		plate.position.x = pos.x - 82.0 * ms
	UI.plate(canvas, plate, Color("#0d1014e6"), UI.alpha(tint, 0.85), 4, 1, false)
	_text(canvas, 8, plate.position + Vector2(0, 14) * ms, label, tint, HORIZONTAL_ALIGNMENT_CENTER, plate.size.x, true)


func _draw_map_layer(canvas: CanvasItem, rects: Dictionary, view: Rect2, now: int) -> void:
	if selected_map_id.is_empty():
		return
	var geo := _layer_geometry("map")
	var rect: Rect2 = geo["rect"]
	var ms := _layout_scale
	if _terrain.texture == null:
		_draw_map_fallback(canvas, rect, selected_map_id)
	_draw_map_regions(canvas, geo)
	_draw_nav_path(canvas, geo, view, now)
	var markers := _markers()
	var placed_labels: Array[Rect2] = []
	var placed_icons: Array[Rect2] = []
	for marker in markers:
		var marker_pos := _map_world_to_screen(geo, selected_map_id, float(marker.get("x", 0.0)), float(marker.get("z", 0.0)))
		placed_icons.append(Rect2(marker_pos - Vector2(8.0, 8.0) * ms, Vector2(16.0, 16.0) * ms))
	if not _quick_menu() or selected_map_id != _current_map():
		placed_icons.append(Rect2(view.position, Vector2(274, 40) * ms))
	placed_icons.append(Rect2(view.end.x - 60 * ms, view.position.y, 60 * ms, 60 * ms))
	if selected_map_id == _current_map():
		var player := _map_world_to_screen(geo, selected_map_id, _self_pos().x, _self_pos().y)
		placed_icons.append(Rect2(player - Vector2.ONE * 15 * ms, Vector2.ONE * 30 * ms))
	var selected_marker: Dictionary = {}
	var gates: Array[Dictionary] = []
	for marker in markers:
		if String(marker.get("id", "")) == selected_id:
			selected_marker = marker
		elif marker.get("kind") == "portal":
			gates.append(marker)
		else:
			_draw_marker(canvas, geo, view, marker, now, false, placed_labels, placed_icons)
	for gate in gates:
		_draw_marker(canvas, geo, view, gate, now, false, placed_labels, placed_icons)
	_draw_cursor_marker(canvas, geo, view, now)
	if not selected_marker.is_empty():
		_draw_marker(canvas, geo, view, selected_marker, now, true, placed_labels, placed_icons)
	_draw_self_arrow(canvas, geo, view, now, placed_labels, placed_icons)
	if not _quick_menu() or selected_map_id != _current_map():
		_draw_map_title(canvas, view, ms)
	_draw_compass(canvas, Vector2(view.end.x - 34.0 * ms, view.position.y + 34.0 * ms), 21.0 * ms)
	# Subtle zoom readout bottom-right.
	var zoom_value := float(_zoom.get("map", 1.0))
	if zoom_value > 1.01:
		_text(canvas, 8, Vector2(view.end.x - 86.0 * ms, view.end.y - 12.0 * ms), "×%.1f" % zoom_value, UI.MUTED,
			HORIZONTAL_ALIGNMENT_RIGHT, 74.0 * ms, false, 2)


func _screen_rect_from_uv(geo: Dictionary, rect_def: Array) -> Rect2:
	var geo_rect: Rect2 = geo["rect"]
	return Rect2(
		geo_rect.position + Vector2(float(rect_def[0]), float(rect_def[1])) * geo_rect.size,
		Vector2(float(rect_def[2]), float(rect_def[3])) * geo_rect.size)


func _draw_continent_layer(canvas: CanvasItem, rects: Dictionary, view: Rect2, now: int) -> void:
	var cont_id := selected_continent_id
	if cont_id.is_empty() or map_data.continent(cont_id).is_empty():
		_text(canvas, 11, view.get_center(), "尚未选择大陆", UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, view.size.x)
		return
	var geo := _layer_geometry("continent")
	var rect: Rect2 = geo["rect"]
	var ms := _layout_scale
	var cont: Dictionary = map_data.continent(cont_id)
	var is_open := String(cont.get("status", "open")) == "open"
	var accent := Color.from_string(String(cont.get("accent", "#f3cd7c")), UI.GOLD)
	var texture: Texture2D = map_data.texture_for_path(map_data.continent_art_path(cont_id))
	if texture != null:
		canvas.draw_texture_rect(texture, rect, false, Color(1, 1, 1, 1) if is_open else Color(0.55, 0.6, 0.68, 1))
	else:
		canvas.draw_rect(rect, Color("#1a2028"))
		canvas.draw_rect(rect.grow(-12.0 * ms), Color("#2b2a22"))
	canvas.draw_rect(rect, Color(0.02, 0.03, 0.05, 0.10 if is_open else 0.28))
	for map_id in map_data.continent_maps(cont_id):
		var meta: Dictionary = map_data.map_meta(map_id)
		var category := String(meta.get("category", "wild"))
		var cat_color: Color = map_data.category_color(category)
		var screen_rect := _screen_rect_from_uv(geo, map_data.map_rect(map_id))
		var center := _map_node_screen(geo, map_id)
		var is_current: bool = map_id == _current_map()
		var selected: bool = selected_id == "map:" + map_id
		var pulse := 0.5 + 0.5 * sin(float(now) * 0.005)
		UI.plate(canvas, screen_rect, Color(accent.r, accent.g, accent.b, 0.05 if not selected else 0.14),
			UI.GOLD if selected else UI.alpha(cat_color, 0.55), 4, 1, false)
		canvas.draw_circle(center, 16.0 * ms, Color("#0b0c0d"))
		canvas.draw_circle(center, 14.0 * ms, Color("#1b1716"))
		canvas.draw_arc(center, 14.0 * ms, 0.0, TAU, 24, UI.GOLD if selected else cat_color, 2.2 * ms, true)
		var node_icon := "waypoint" if category in ["city", "outpost"] else (
			"boss" if category == "dungeon" else ("monster" if category == "wild" else "layer_map"))
		var icon_size := 18.0 * ms
		_draw_icon(canvas, node_icon, Rect2(center - Vector2(icon_size, icon_size) * 0.5, Vector2(icon_size, icon_size)))
		if selected:
			canvas.draw_arc(center, (19.0 + pulse * 4.0) * ms, 0.0, TAU, 28, UI.alpha(UI.GOLD, 0.5 + 0.4 * pulse),
				1.8 * ms, true)
		if is_current:
			canvas.draw_circle(center + Vector2(12, -12) * ms, 4.5 * ms, Color("#0b0c0d"))
			canvas.draw_circle(center + Vector2(12, -12) * ms, 3.0 * ms, UI.TEAL)
		var wp: Dictionary = map_data.waypoint_for_map(map_id)
		if not wp.is_empty() and map_data.waypoint_is_unlocked(String(wp.get("id", "")), _waypoints_unlocked()):
			canvas.draw_circle(center + Vector2(-12, -12) * ms, 3.4 * ms, Color("#0b0c0d"))
			canvas.draw_circle(center + Vector2(-12, -12) * ms, 2.2 * ms, UI.GOLD)
		var level_range: Array = map_data.map_level_range(map_id)
		var label_y := maxf(center.y + 28.0 * ms, screen_rect.position.y + screen_rect.size.y - 16.0 * ms)
		if screen_rect.has_point(center):
			label_y = screen_rect.end.y - 10.0 * ms
		_text(canvas, 9, Vector2(center.x - 60.0 * ms, label_y), _fit_text(map_data.map_name(map_id), 12),
			UI.GOLD if selected else UI.PAPER, HORIZONTAL_ALIGNMENT_CENTER, 120.0 * ms, true, 2)
		_text(canvas, 8, Vector2(center.x - 60.0 * ms, label_y + 12.0 * ms),
			"Lv.%d-%d" % [int(level_range[0]), int(level_range[1])], UI.ASH,
			HORIZONTAL_ALIGNMENT_CENTER, 120.0 * ms, false, 2)
	if not is_open:
		_draw_icon(canvas, "lock", Rect2(view.get_center() - Vector2(24, 24) * ms, Vector2(48, 48) * ms),
			Color(1, 1, 1, 0.85))
		_text(canvas, 12, view.get_center() + Vector2(-120.0 * ms, 54.0 * ms), "尚未开启", UI.WARN,
			HORIZONTAL_ALIGNMENT_CENTER, 240.0 * ms, true, 2)
	var pill := Rect2(view.position + Vector2(10, 10) * ms, Vector2(216, 26) * ms)
	UI.plate(canvas, pill, Color("#0d1014e6"), UI.alpha(accent, 0.9), 5, 1, false)
	_text(canvas, 9, pill.position + Vector2(10, 18) * ms,
		_fit_text("%s · %s" % [String(cont.get("display_name", cont_id)), "已开启" if is_open else "未开启"], 20),
		UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 196.0 * ms, true)
	_draw_compass(canvas, Vector2(view.end.x - 34.0 * ms, view.position.y + 34.0 * ms), 21.0 * ms)


func _draw_world_layer(canvas: CanvasItem, rects: Dictionary, view: Rect2, now: int) -> void:
	var geo := _layer_geometry("world")
	var rect: Rect2 = geo["rect"]
	var ms := _layout_scale
	var texture: Texture2D = map_data.texture_for_path(map_data.world_art_path())
	if texture != null:
		canvas.draw_texture_rect(texture, rect, false, Color(1, 1, 1, 1))
	else:
		canvas.draw_rect(rect, Color("#0e1720"))
	canvas.draw_rect(rect, Color(0.02, 0.03, 0.05, 0.12))
	var link_targets: Dictionary = {}
	for entry: Variant in map_data.world_links():
		if not entry is Dictionary:
			continue
		var link: Dictionary = entry
		var from_id := String(link.get("from", ""))
		var to_id := String(link.get("to", ""))
		if map_data.continent(from_id).is_empty() or map_data.continent(to_id).is_empty():
			continue
		var from_center := _continent_node_screen(geo, from_id)
		var to_center := _continent_node_screen(geo, to_id)
		var target_open := String(map_data.continent(to_id).get("status", "open")) == "open"
		var link_color := Color(0.55, 0.78, 0.86, 0.5) if target_open else Color(0.55, 0.55, 0.6, 0.32)
		canvas.draw_dashed_line(from_center, to_center, link_color, 1.6 * ms, 6.0 * ms, true, true)
		var mid := (from_center + to_center) * 0.5
		var label := _fit_text(String(link.get("label", "")), 16)
		if not label.is_empty():
			var label_rect := Rect2(mid + Vector2(-54, -22) * ms, Vector2(108, 18) * ms)
			UI.plate(canvas, label_rect, Color("#0d1014d9"), UI.alpha(UI.BRASS, 0.6), 4, 1, false)
			_text(canvas, 8, label_rect.position + Vector2(0, 13) * ms, label, UI.ASH, HORIZONTAL_ALIGNMENT_CENTER,
				label_rect.size.x, false, 2)
		link_targets[to_id] = true
	var current_continent: String = map_data.map_continent(_current_map())
	for cont in map_data.continents_in_order(true):
		var cont_id := String(cont.get("id", ""))
		var is_open := String(cont.get("status", "open")) == "open"
		var accent := Color.from_string(String(cont.get("accent", "#f3cd7c")), UI.GOLD)
		var center := _continent_node_screen(geo, cont_id)
		var selected := selected_id == "continent:" + cont_id
		var pulse := 0.5 + 0.5 * sin(float(now) * 0.005)
		var screen_rect := _screen_rect_from_uv(geo, map_data.continent_rect(cont_id))
		UI.plate(canvas, screen_rect, Color(accent.r, accent.g, accent.b, 0.04 if is_open else 0.02),
			UI.GOLD if selected else UI.alpha(accent, 0.55 if is_open else 0.3), 6, 1, false)
		var node_tint := accent if is_open else Color(0.55, 0.57, 0.62, 0.85)
		canvas.draw_circle(center, 20.0 * ms, Color("#0b0c0d"))
		canvas.draw_circle(center, 17.5 * ms, Color("#1b1716"))
		canvas.draw_arc(center, 17.5 * ms, 0.0, TAU, 26, UI.GOLD if selected else node_tint, 2.4 * ms, true)
		var icon_size := 22.0 * ms
		_draw_icon(canvas, "lock" if not is_open else "layer_continent",
			Rect2(center - Vector2(icon_size, icon_size) * 0.5, Vector2(icon_size, icon_size)), node_tint)
		if selected:
			canvas.draw_arc(center, (23.0 + pulse * 4.0) * ms, 0.0, TAU, 28, UI.alpha(UI.GOLD, 0.5 + 0.4 * pulse),
				1.8 * ms, true)
		if cont_id == current_continent:
			canvas.draw_circle(center + Vector2(15, -15) * ms, 4.8 * ms, Color("#0b0c0d"))
			canvas.draw_circle(center + Vector2(15, -15) * ms, 3.2 * ms, UI.TEAL)
		_text(canvas, 10, Vector2(center.x - 80.0 * ms, center.y + 38.0 * ms), _fit_text(String(cont.get("display_name", cont_id)), 14),
			UI.GOLD if selected else (UI.PAPER if is_open else UI.MUTED), HORIZONTAL_ALIGNMENT_CENTER, 160.0 * ms, true, 2)
		_text(canvas, 8, Vector2(center.x - 80.0 * ms, center.y + 51.0 * ms),
			"已开启" if is_open else "尚未开启", UI.TEAL if is_open else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, 160.0 * ms,
			false, 2)
	var pill := Rect2(view.position + Vector2(10, 10) * ms, Vector2(226, 26) * ms)
	UI.plate(canvas, pill, Color("#0d1014e6"), UI.alpha(UI.BRASS, 0.9), 5, 1, false)
	_text(canvas, 9, pill.position + Vector2(10, 18) * ms,
		_fit_text(String(map_data.world.get("display_name", "世界")) + " · 世界舆图", 22), UI.PAPER,
		HORIZONTAL_ALIGNMENT_LEFT, 206.0 * ms, true)
	_draw_compass(canvas, Vector2(view.end.x - 34.0 * ms, view.position.y + 34.0 * ms), 21.0 * ms)


func _draw_keypad(canvas: CanvasItem, rects: Dictionary, view: Rect2, now: int) -> void:
	var ms := _layout_scale
	canvas.draw_rect(Rect2(view.position, view.size), Color("#05070ad9"))
	var keypad_rect: Rect2 = rects["keypad"]
	UI.plate(canvas, keypad_rect, Color("#17151c"), UI.BRASS, 8, 2, false)
	var kp := _keypad_layout(keypad_rect)
	var title: String = "坐标查询 · " + map_data.map_name(keypad_map_id)
	_text(canvas, 10, keypad_rect.position + Vector2(16, 24) * ms, _fit_text(title, 20), UI.GOLD,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, true)
	var close_rect: Rect2 = kp["close"]
	UI.plate(canvas, close_rect, Color("#1b1c22"), UI.alpha(UI.BRASS, 0.75), 5, 1, false)
	_draw_icon(canvas, "close", close_rect.grow(-4.0 * ms), UI.PAPER)
	var field_x: Rect2 = kp["field_x"]
	var field_z: Rect2 = kp["field_z"]
	_draw_keypad_field(canvas, field_x, "X", keypad_x_text, keypad_field == "x")
	_draw_keypad_field(canvas, field_z, "Z", keypad_z_text, keypad_field == "z")
	_text(canvas, 8, keypad_rect.position + Vector2(16, 100) * ms, "输入坐标后确认，将定位并选中该点", UI.MUTED)
	for entry: Dictionary in kp["keys"]:
		var key := String(entry["key"])
		var key_rect: Rect2 = entry["rect"]
		var fill := Color("#15151c")
		var edge := Color("#3c353a")
		var tint := UI.PAPER
		if key == "confirm":
			fill = Color("#1c2420")
			edge = UI.alpha(UI.TEAL, 0.85)
			tint = UI.TEAL
		elif key in ["back", "clear", "switch"]:
			fill = Color("#1b1c22")
			edge = UI.alpha(UI.BRASS, 0.75)
			tint = UI.ASH
		UI.plate(canvas, key_rect, fill, edge, 5, 1, false)
		var label := String(entry["label"])
		var font := 13 if key.length() == 1 else 9
		_text(canvas, font, key_rect.position + Vector2(0, key_rect.size.y * 0.5 + 4.5 * ms), label, tint,
			HORIZONTAL_ALIGNMENT_CENTER, key_rect.size.x, key in ["confirm"] or key.length() == 1)


func _draw_keypad_field(canvas: CanvasItem, rect: Rect2, label: String, value: String, active: bool) -> void:
	var ms := _layout_scale
	UI.plate(canvas, rect, Color("#0f1118"), UI.GOLD if active else Color("#55422f"), 5, 2 if active else 1, false)
	_text(canvas, 9, rect.position + Vector2(9, rect.size.y * 0.5 + 3.0 * ms), label, UI.GOLD if active else UI.MUTED,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, true)
	var shown := value if not value.is_empty() else "—"
	_text(canvas, 13, rect.position + Vector2(24, rect.size.y * 0.5 + 5.0 * ms), _fit_text(shown, 10),
		UI.PAPER if active else UI.ASH, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 30.0 * ms, true)


func _draw_toast(canvas: CanvasItem, view: Rect2, now: int) -> void:
	if _toast_text.is_empty() or now > _toast_until_ms:
		return
	var ms := _layout_scale
	var units := _text_units(_toast_text)
	var width := clampf((float(units) * 5.2 + 26.0) * ms, 110.0 * ms, view.size.x - 24.0 * ms)
	var rect := Rect2(Vector2(view.get_center().x - width * 0.5, view.end.y - 34.0 * ms), Vector2(width, 24.0 * ms))
	UI.plate(canvas, rect, Color("#0b0d12f0"), UI.alpha(_toast_tint, 0.85), 5, 1, false)
	_text(canvas, 9, Vector2(rect.position.x, rect.position.y + 16.0 * ms), _fit_text(_toast_text, 44), _toast_tint,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true)
