extends Control

signal change_server_requested
signal target_requested(target_id: String)

const TOUCH_MOVE = preload("res://world/touch_move.gd")
const FEEDBACK = preload("res://combat/feedback_settings.gd")
const VIGNETTE_SHADER = preload("res://combat/combat_vignette.gdshader")

const PAPER := Color("#fff1d6")
const GOLD := Color("#f3cd7c")
const BRASS := Color("#a98550")
const ASH := Color("#c8b79b")
const MUTED := Color("#8e8578")
const RED := Color("#b72532")
const RED_LIGHT := Color("#f06a55")
const TEAL := Color("#8ee6d1")
const DARK := Color("#11161ae8")
const DARK_DEEP := Color("#0c1014f2")
const WARN := Color("#ffb45c")
const OUTLINE := Color("#0b0c0d")

const IGNORE := Control.MOUSE_FILTER_IGNORE
const IDENTITY_SIZE := Vector2(292, 66)
const TARGET_SIZE := Vector2(268, 48)
const MINIMAP_SIZE := Vector2(132, 132)
const STICK_RADIUS := 52.0
const ATTACK_RADIUS := 46.0
const MARGIN := 16.0
const EDGE_BANDS := 10
const EDGE_DEPTH := 42.0
const MINIMAP_PX_PER_M := 8.3

var camera: Camera3D
var layout: Dictionary = {}
var map_name := "灰烬古道"
var minimap: Texture2D
var safe_area_override := Rect2()
var notch_left := false
var notch_right := false
var reduce_flash := false
var screen_shake := true
var ui_audio: Node

var online := false
var status_text := "连接中…"
var has_self := false
var has_map := false
var self_id := ""
var self_hp := 0
var self_max_hp := 1
var self_alive := true
var self_swing := 0
var swing_ticks := 18
var self_respawn := 0
var respawn_ticks := 60
var self_world_xz := Vector2.ZERO
var self_facing := Vector2(1, 0)
var in_safe_zone := false
var select_range_m := 7.5
var target_id := ""
var hurt := 0.0
var target_view: Dictionary = {}
var monster_views: Array[Dictionary] = []
var remote_views: Array[Dictionary] = []
var floaters: Array[Dictionary] = []

var attack_down := false
var attack_press_count := 0
var change_server_available := false
var _change_server_rect := Rect2()
var _attack_finger := -1
var _stick_finger := -1
var _mouse_attack := false
var _mouse_stick := false
var _stick_vector := Vector2.ZERO
var _fonts: Dictionary = {}
var _styles: Dictionary = {}
var _banners: Array[Dictionary] = []
var _vignette: ColorRect
var _vignette_material: ShaderMaterial


func _ready() -> void:
	mouse_filter = IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_setup_fonts()
	_build_vignette()
	var feedback: Dictionary = FEEDBACK.load_values()
	reduce_flash = bool(feedback.get("reduce_flash", false))
	screen_shake = bool(feedback.get("screen_shake", true))
	var args := OS.get_cmdline_user_args()
	notch_left = "--notch-left" in args
	notch_right = "--notch-right" in args
	resized.connect(queue_redraw)
	resized.connect(_update_vignette)
	set_process(true)


func _build_vignette() -> void:
	_vignette = ColorRect.new()
	_vignette.name = "Vignette"
	_vignette.color = Color.WHITE
	_vignette.mouse_filter = IGNORE
	_vignette.show_behind_parent = true
	_vignette_material = ShaderMaterial.new()
	_vignette_material.shader = VIGNETTE_SHADER
	_vignette.material = _vignette_material
	add_child(_vignette)
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette.offset_left = 0.0
	_vignette.offset_top = 0.0
	_vignette.offset_right = 0.0
	_vignette.offset_bottom = 0.0
	_update_vignette()


func _update_vignette() -> void:
	if _vignette_material == null:
		return
	var low := 0.0
	if has_self and self_alive and self_hp > 0 and self_max_hp > 0:
		low = clampf((0.5 - float(self_hp) / float(self_max_hp)) / 0.5, 0.0, 1.0)
	_vignette_material.set_shader_parameter("low_life", low)
	_vignette_material.set_shader_parameter("hurt", clampf(hurt, 0.0, 1.0))
	_vignette_material.set_shader_parameter("reduce_flash", 1.0 if reduce_flash else 0.0)
	_vignette_material.set_shader_parameter("view_size", view_size())


func _setup_fonts() -> void:
	for weight in [500, 700]:
		var font := SystemFont.new()
		font.font_names = PackedStringArray(["Noto Sans CJK SC", "PingFang SC", "Microsoft YaHei", "WenQuanYi Micro Hei"])
		font.font_weight = weight
		font.allow_system_fallback = true
		_fonts[weight] = font


func configure(layout_data: Dictionary, map_label: String, texture: Texture2D, view_camera: Camera3D) -> void:
	layout = layout_data
	map_name = map_label
	minimap = texture
	camera = view_camera
	has_map = not layout.is_empty()
	queue_redraw()


func set_online(value: bool, text := "") -> void:
	online = value
	if not text.is_empty():
		status_text = text
	if not online:
		_reset_inputs()
		has_self = false
		self_alive = true
		monster_views.clear()
		remote_views.clear()
		target_view = {}
		self_swing = 0
	queue_redraw()


func set_self_state(state: Dictionary, max_swing: int, max_respawn: int,
		world_xz: Vector2, facing: Vector2, safe: bool) -> void:
	swing_ticks = maxi(1, max_swing)
	respawn_ticks = maxi(1, max_respawn)
	if state.is_empty():
		has_self = false
		target_view = {}
		_reset_inputs()
		queue_redraw()
		return
	has_self = true
	self_id = String(state.get("id", self_id))
	self_hp = int(state.get("hp", 0))
	self_max_hp = maxi(1, int(state.get("max_hp", 1)))
	var was_alive := self_alive
	self_alive = bool(state.get("alive", self_hp > 0))
	self_swing = int(state.get("swing", 0))
	self_respawn = int(state.get("respawn", 0))
	self_world_xz = world_xz
	if facing.length_squared() > 1e-6:
		self_facing = facing.normalized()
	in_safe_zone = safe
	if not self_alive or not online:
		if attack_down:
			_set_attack(false)
		if _stick_finger != -1 or _mouse_stick:
			_reset_stick()
	elif not was_alive:
		_reset_inputs()
	queue_redraw()


func set_entities(monsters: Array[Dictionary], remotes: Array[Dictionary]) -> void:
	monster_views = monsters
	remote_views = remotes
	queue_redraw()


func set_target(view: Dictionary, focus_id: String) -> void:
	target_view = view
	target_id = focus_id
	queue_redraw()


func note_hurt() -> void:
	hurt = 1.0
	queue_redraw()


func add_float(world_pos: Vector3, text: String, color: Color, big := false) -> void:
	floaters.append({
		"world_pos": world_pos, "text": text, "color": color,
		"age": 0.0, "duration": 0.82, "big": big,
	})
	if floaters.size() > 24:
		floaters.pop_front()


func add_banner(text: String, tint := GOLD, duration := 1.6) -> void:
	_banners.append({"text": text, "color": tint, "age": 0.0, "duration": duration})
	if _banners.size() > 3:
		_banners.pop_front()


func clear_transients() -> void:
	floaters.clear()
	_banners.clear()
	hurt = 0.0


func move_vector() -> Vector2:
	if not online or (has_self and not self_alive):
		return Vector2.ZERO
	return _stick_vector


func view_size() -> Vector2:
	if size.x > 0.5 and size.y > 0.5:
		return size
	return get_viewport_rect().size


func _safe_area() -> Rect2:
	if safe_area_override.has_area():
		return safe_area_override
	var base := view_size()
	var area := Rect2(Vector2.ZERO, base)
	if OS.has_feature("mobile"):
		var logical := TOUCH_MOVE.logical_safe_area(base,
			Vector2(DisplayServer.window_get_size()), Rect2(DisplayServer.get_display_safe_area()))
		if logical.has_area() and (safe_area_override.has_area() or base.is_equal_approx(get_viewport_rect().size)):
			area = logical
	if notch_left:
		area.position.x += 44.0
		area.size.x -= 44.0
	elif notch_right:
		area.size.x -= 44.0
	return area


func layout_rects() -> Dictionary:
	var area := _safe_area()
	var identity := Rect2(area.position + Vector2(MARGIN, 14.0), IDENTITY_SIZE)
	var minimap_rect := Rect2(Vector2(area.end.x - MARGIN - MINIMAP_SIZE.x, area.position.y + 14.0), MINIMAP_SIZE)
	var target := Rect2(Vector2(area.get_center().x - TARGET_SIZE.x * 0.5, area.position.y + 14.0), TARGET_SIZE)
	var stick_center := Vector2(area.position.x + MARGIN + STICK_RADIUS, area.end.y - MARGIN - STICK_RADIUS)
	var attack_center := Vector2(area.end.x - MARGIN - ATTACK_RADIUS, area.end.y - MARGIN - ATTACK_RADIUS)
	var stick := Rect2(stick_center - Vector2(STICK_RADIUS, STICK_RADIUS), Vector2(STICK_RADIUS * 2.0, STICK_RADIUS * 2.0))
	var attack := Rect2(attack_center - Vector2(ATTACK_RADIUS, ATTACK_RADIUS), Vector2(ATTACK_RADIUS * 2.0, ATTACK_RADIUS * 2.0))
	var hint := Rect2(Vector2(area.position.x + MARGIN, stick.position.y - 52.0), Vector2(268.0, 42.0))
	var change_server := Rect2(Vector2(minimap_rect.end.x - 92.0, minimap_rect.end.y + 8.0), Vector2(92.0, 28.0))
	return {
		"area": area, "identity": identity, "target": target, "minimap": minimap_rect,
		"stick": stick, "stick_center": stick_center, "attack": attack, "attack_center": attack_center,
		"hint": hint, "change_server": change_server,
	}


func attack_center() -> Vector2:
	return layout_rects()["attack_center"]


func stick_center() -> Vector2:
	return layout_rects()["stick_center"]


func _process(delta: float) -> void:
	if hurt > 0.0:
		hurt = maxf(0.0, hurt - delta * 2.6)
	_update_vignette()
	var keep: Array[Dictionary] = []
	for entry in floaters:
		entry["age"] = float(entry["age"]) + delta
		if float(entry["age"]) < float(entry["duration"]):
			keep.append(entry)
	floaters = keep
	var kept_banners: Array[Dictionary] = []
	for entry in _banners:
		entry["age"] = float(entry["age"]) + delta
		if float(entry["age"]) < float(entry["duration"]):
			kept_banners.append(entry)
	_banners = kept_banners
	if visible:
		queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible or not is_inside_tree():
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.keycode == KEY_SPACE or key.physical_keycode == KEY_SPACE:
			if not key.pressed:
				_set_attack(false)
				get_viewport().set_input_as_handled()
			elif not key.echo:
				if _can_attack():
					_set_attack(true)
					get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_TAB or key.physical_keycode == KEY_TAB:
			if key.pressed and not key.echo and _can_select():
				_cycle_target()
				get_viewport().set_input_as_handled()
			return
		return
	var rects := layout_rects()
	_change_server_rect = rects["change_server"]
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.canceled:
			_release_pointer(touch.index)
			get_viewport().set_input_as_handled()
			return
		if touch.pressed:
			if change_server_available and _change_server_rect.has_point(touch.position):
				if ui_audio != null:
					ui_audio.play("tap")
				change_server_requested.emit()
				get_viewport().set_input_as_handled()
				return
			if _can_select() and _tap_target_card(touch.position, rects):
				get_viewport().set_input_as_handled()
				return
			if _can_attack() and touch.position.distance_to(attack_center()) <= ATTACK_RADIUS * 1.15:
				_attack_finger = touch.index
				_set_attack(true)
				get_viewport().set_input_as_handled()
				return
			if online and (not has_self or self_alive) and _stick_finger == -1 \
					and touch.position.distance_to(stick_center()) <= STICK_RADIUS * 1.45:
				_stick_finger = touch.index
				_update_stick(touch.position)
				get_viewport().set_input_as_handled()
				return
			if _can_select() and _tap_monster(touch.position):
				get_viewport().set_input_as_handled()
		else:
			_release_pointer(touch.index)
			if _attack_finger == -1 and _stick_finger == -1:
				return
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _stick_finger:
			_update_stick(drag.position)
			get_viewport().set_input_as_handled()
		elif drag.index == _attack_finger and drag.position.distance_to(attack_center()) > ATTACK_RADIUS * 1.45:
			_attack_finger = -1
			_set_attack(false)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		if button.pressed:
			if change_server_available and _change_server_rect.has_point(button.position):
				if ui_audio != null:
					ui_audio.play("tap")
				change_server_requested.emit()
				get_viewport().set_input_as_handled()
			elif _can_select() and _tap_target_card(button.position, rects):
				get_viewport().set_input_as_handled()
			elif _can_attack() and button.position.distance_to(attack_center()) <= ATTACK_RADIUS * 1.15:
				_mouse_attack = true
				_set_attack(true)
				get_viewport().set_input_as_handled()
			elif online and (not has_self or self_alive) \
					and button.position.distance_to(stick_center()) <= STICK_RADIUS * 1.45:
				_mouse_stick = true
				_update_stick(button.position)
				get_viewport().set_input_as_handled()
			elif _can_select() and _tap_monster(button.position):
				get_viewport().set_input_as_handled()
		else:
			if _mouse_attack:
				_mouse_attack = false
				_attack_finger = -1
				_set_attack(false)
				get_viewport().set_input_as_handled()
			if _mouse_stick:
				_mouse_stick = false
				_stick_finger = -1
				_reset_stick()
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _mouse_stick:
		var motion := event as InputEventMouseMotion
		_update_stick(motion.position)


func _can_select() -> bool:
	return online and has_self and self_alive


func _monster_distance(view: Dictionary) -> float:
	var position: Vector3 = view["world_pos"]
	return Vector2(position.x - self_world_xz.x, position.z - self_world_xz.y).length()


func _target_before(a: Dictionary, b: Dictionary) -> bool:
	var da := float(a.get("distance", 0.0))
	var db := float(b.get("distance", 0.0))
	if absf(da - db) > 1e-6:
		return da < db
	return String(a.get("id", "")) < String(b.get("id", ""))


func _selectable_monsters() -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	if not _can_select():
		return candidates
	for view in monster_views:
		if int(view.get("hp", 0)) <= 0:
			continue
		var distance := _monster_distance(view)
		if distance > select_range_m + 1e-6:
			continue
		candidates.append({"id": String(view.get("id", "")), "distance": distance})
	candidates.sort_custom(Callable(self, "_target_before"))
	return candidates


static func _segment_distance(point: Vector2, a: Vector2, b: Vector2) -> float:
	var edge := b - a
	var length_squared := edge.length_squared()
	if length_squared < 1e-6:
		return point.distance_to(a)
	var t := clampf((point - a).dot(edge) / length_squared, 0.0, 1.0)
	return point.distance_to(a + edge * t)


func monster_at(point: Vector2) -> String:
	if not _can_select():
		return ""
	var best_id := ""
	var best_screen := INF
	var best_world := INF
	for view in monster_views:
		if int(view.get("hp", 0)) <= 0:
			continue
		var distance := _monster_distance(view)
		if distance > select_range_m + 1e-6:
			continue
		var base: Vector3 = view["world_pos"]
		var foot := _project(base)
		var head := _project(base + Vector3.UP * (float(view.get("height_m", 1.6)) + 0.25))
		if foot == Vector2.INF or head == Vector2.INF:
			continue
		var screen_distance := _segment_distance(point, foot, head)
		if screen_distance > 34.0:
			continue
		if screen_distance < best_screen - 0.01 \
				or (absf(screen_distance - best_screen) <= 0.01 and distance < best_world):
			best_id = String(view.get("id", ""))
			best_screen = screen_distance
			best_world = distance
	return best_id


func _request_target(target: String) -> void:
	if ui_audio != null:
		ui_audio.play("tap" if not target.is_empty() else "cancel")
	target_requested.emit(target)
	queue_redraw()


func _tap_target_card(point: Vector2, rects: Dictionary) -> bool:
	if target_view.is_empty():
		return false
	var rect: Rect2 = rects["target"]
	if not rect.has_point(point):
		return false
	if bool(target_view.get("selected", false)):
		_request_target("")
	elif not target_id.is_empty():
		_request_target(target_id)
	return true


func _tap_monster(point: Vector2) -> bool:
	var picked := monster_at(point)
	if picked.is_empty():
		return false
	var next := picked
	if picked == target_id and bool(target_view.get("selected", false)):
		next = ""
	_request_target(next)
	return true


func _cycle_target() -> void:
	var candidates := _selectable_monsters()
	if candidates.is_empty():
		return
	var next := String(candidates[0].get("id", ""))
	for index in range(candidates.size()):
		if String(candidates[index].get("id", "")) == target_id:
			next = String(candidates[(index + 1) % candidates.size()].get("id", ""))
			break
	if next == target_id:
		next = ""
	_request_target(next)


func _release_pointer(index: int) -> void:
	if index == _attack_finger:
		_attack_finger = -1
		_set_attack(false)
	if index == _stick_finger:
		_stick_finger = -1
		_reset_stick()


func _update_stick(point: Vector2) -> void:
	_stick_vector = ((point - stick_center()) / (STICK_RADIUS * 0.58)).limit_length(1.0)
	if _stick_vector.length() < 0.12:
		_stick_vector = Vector2.ZERO


func _reset_stick() -> void:
	_stick_finger = -1
	_mouse_stick = false
	_stick_vector = Vector2.ZERO


func _reset_inputs() -> void:
	_reset_stick()
	_attack_finger = -1
	_mouse_attack = false
	_set_attack(false)


func _can_attack() -> bool:
	return online and has_self and self_alive


func _set_attack(pressed: bool) -> void:
	if pressed and not _can_attack():
		pressed = false
	if attack_down == pressed:
		return
	attack_down = pressed
	if pressed:
		attack_press_count += 1
	queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT,
			NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_VISIBILITY_CHANGED]:
		if not is_visible_in_tree() or what != NOTIFICATION_VISIBILITY_CHANGED:
			_reset_inputs()


func _style(fill: Color, edge: Color, radius := 7, border := 1, shadow := true) -> StyleBoxFlat:
	var key := "%s|%s|%d|%d|%s" % [fill.to_html(), edge.to_html(), radius, border, shadow]
	if _styles.has(key):
		return _styles[key]
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(border)
	style.set_corner_radius_all(radius)
	style.corner_detail = 10
	if shadow:
		style.shadow_color = Color("#04060888")
		style.shadow_size = 3
		style.shadow_offset = Vector2(0, 2)
	_styles[key] = style
	return style


func _plate(rect: Rect2, fill: Color, edge: Color, radius := 7, border := 1, shadow := true) -> void:
	draw_style_box(_style(fill, edge, radius, border, shadow), rect)


func _text(font_size: int, pos: Vector2, text: String, tint: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, bold := false, outline := 0) -> void:
	if text.is_empty():
		return
	var font: Font = _fonts[700 if bold else 500]
	if outline > 0:
		draw_string_outline(font, pos, text, align, width, font_size, outline, Color(OUTLINE, 0.88))
	draw_string(font, pos, text, align, width, font_size, tint)


func _src_color(base: Color, alpha: float) -> Color:
	return Color(base.r, base.g, base.b, alpha)


func _draw() -> void:
	var rects := layout_rects()
	var area: Rect2 = rects["area"]
	if camera != null and is_instance_valid(camera) and has_self:
		_draw_world_badges(area)
	_draw_identity(rects["identity"], area)
	if not target_view.is_empty():
		_draw_target(rects["target"])
	_draw_minimap(rects["minimap"])
	_draw_hint(rects["hint"])
	_draw_stick(rects["stick_center"])
	_draw_attack(rects["attack_center"])
	if change_server_available:
		_draw_change_server(rects["change_server"])
	if camera != null and is_instance_valid(camera):
		_draw_floaters(area)
	_draw_banners(area)
	if has_self and not self_alive:
		_draw_death(area)
	elif not online:
		_draw_offline(area)




func _project(world_pos: Vector3) -> Vector2:
	if camera == null or not is_instance_valid(camera):
		return Vector2.INF
	return camera.unproject_position(world_pos)


func _draw_world_badges(area: Rect2) -> void:
	var allowed := area.grow(56.0)
	for view in remote_views:
		var position := _project(view["world_pos"] + Vector3.UP * float(view["height_m"]) + Vector3.UP * 0.2)
		if position == Vector2.INF or not allowed.has_point(position):
			continue
		var ratio := clampf(float(view["hp"]) / maxf(1.0, float(view["max_hp"])), 0.0, 1.0)
		_text(10, position + Vector2(-34, 0), String(view["name"]), TEAL, HORIZONTAL_ALIGNMENT_CENTER, 68.0, true, 3)
		var bar := Rect2(position + Vector2(-22, 4), Vector2(44, 4))
		draw_rect(bar.grow(1.0), Color("#0b0d0fe6"))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("#58b9a6"))
	for view in monster_views:
		var point := _project(view["world_pos"] + Vector3.UP * float(view["height_m"]) + Vector3.UP * 0.22)
		if point == Vector2.INF or not allowed.has_point(point):
			continue
		var monster_id := String(view.get("id", ""))
		var focused := monster_id == target_id
		var warning := int(view.get("warning", 0))
		if not focused and warning <= 0:
			continue
		if focused:
			_text(11, point + Vector2(-38, 0), String(view.get("name", "")), WARN if warning > 0 else GOLD,
				HORIZONTAL_ALIGNMENT_CENTER, 76.0, true, 3)
		var bar := Rect2(point + Vector2(-28, 5), Vector2(56, 5))
		var ratio := clampf(float(view.get("hp", 0)) / maxf(1.0, float(view.get("max_hp", 1))), 0.0, 1.0)
		draw_rect(bar.grow(1.5), Color("#0b0d0ff2"))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), RED_LIGHT if focused else RED)
		if warning > 0:
			var total := maxi(1, int(view.get("telegraph_ticks", 1)))
			var remaining := clampf(float(warning) / float(total), 0.0, 1.0)
			draw_rect(bar.grow(2.5), WARN, false, 1.5)
			draw_rect(Rect2(bar.position + Vector2(0, 7.5), Vector2(bar.size.x * (1.0 - remaining), 2.0)), WARN)
		if focused:
			var diamond := PackedVector2Array([
				point + Vector2(0, -15), point + Vector2(4.5, -10.5),
				point + Vector2(0, -6), point + Vector2(-4.5, -10.5),
			])
			draw_colored_polygon(diamond, GOLD)
			if bool(target_view.get("selected", false)):
				var ring := PackedVector2Array([
					point + Vector2(0, -20), point + Vector2(7.5, -11.5),
					point + Vector2(0, -3), point + Vector2(-7.5, -11.5),
					point + Vector2(0, -20),
				])
				draw_polyline(ring, GOLD, 1.4, true)


func _draw_identity(rect: Rect2, _area: Rect2) -> void:
	_plate(rect, DARK, _src_color(BRASS, 0.9), 8, 1)
	var emblem := rect.position + Vector2(34, 33)
	draw_circle(emblem, 23.5, Color("#1a2024f5"))
	draw_arc(emblem, 23.5, 0.0, TAU, 36, _src_color(GOLD, 0.9), 2.0, true)
	# Stylised leaf-blade crest (original mini-legend motif).
	draw_colored_polygon(PackedVector2Array([
		emblem + Vector2(-1, -15), emblem + Vector2(9, -2), emblem + Vector2(2, 13),
		emblem + Vector2(-7, 2), emblem + Vector2(-6, -8),
	]), _src_color(GOLD, 0.95))
	var x := rect.position.x + 68.0
	var top := rect.position.y
	_text(16, Vector2(x, top + 21.0), "守夜人", PAPER, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	_text(10, Vector2(x + 64.0, top + 20.0), map_name + " · 巡逻", ASH)
	var bar := Rect2(x, top + 29.0, 206.0, 15.0)
	draw_rect(bar.grow(1.5), Color("#090b0df2"))
	draw_rect(bar, Color("#211418"))
	if has_self:
		var ratio := clampf(float(self_hp) / maxf(1.0, float(self_max_hp)), 0.0, 1.0)
		if ratio > 0.0:
			var fill := Rect2(bar.position + Vector2(1, 1), Vector2((bar.size.x - 2.0) * ratio, bar.size.y - 2.0))
			draw_rect(fill, RED if ratio > 0.3 else Color("#d0443d"))
		_text(11, Vector2(bar.position.x, bar.position.y + 11.5), "%d / %d" % [self_hp, self_max_hp],
			PAPER, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, true)
	else:
		_text(11, Vector2(bar.position.x, bar.position.y + 11.5), "— / —",
			MUTED, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, false)
	var status := "营地安全区 · 休整"
	var status_tint := Color("#a9d68d")
	if not online:
		status = status_text
		status_tint = WARN
	elif has_self and not self_alive:
		status = "魂归营地 · 等待重生"
		status_tint = RED_LIGHT
	elif has_self and not in_safe_zone:
		status = "灰烬古道 · 野外警戒"
		status_tint = GOLD
	draw_circle(Vector2(x + 4.0, top + 55.5), 3.0, status_tint)
	_text(10, Vector2(x + 12.0, top + 59.0), status, status_tint, HORIZONTAL_ALIGNMENT_LEFT, -1, false)


func _draw_target(rect: Rect2) -> void:
	_plate(rect, DARK, _src_color(Color("#c57a52"), 0.9), 8, 1)
	var focused_warning := int(target_view.get("warning", 0))
	var crest := rect.position + Vector2(21, 24)
	if bool(target_view.get("selected", false)):
		var halo := PackedVector2Array([
			crest + Vector2(0, -12.5), crest + Vector2(10.5, 0),
			crest + Vector2(0, 12.5), crest + Vector2(-10.5, 0), crest + Vector2(0, -12.5),
		])
		draw_polyline(halo, GOLD, 1.4, true)
	draw_colored_polygon(PackedVector2Array([
		crest + Vector2(0, -10), crest + Vector2(8, 0), crest + Vector2(0, 10), crest + Vector2(-8, 0),
	]), _src_color(WARN if focused_warning > 0 else RED_LIGHT, 0.95))
	draw_colored_polygon(PackedVector2Array([
		crest + Vector2(0, -5), crest + Vector2(4, 0), crest + Vector2(0, 5), crest + Vector2(-4, 0),
	]), Color("#2a1114"))
	var x := rect.position.x + 38.0
	_text(14, Vector2(x, rect.position.y + 19.0), String(target_view.get("name", "敌人")),
		WARN if focused_warning > 0 else PAPER, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var detail := "距离 %.1f m" % float(target_view.get("distance", 0.0))
	var detail_tint := ASH
	if focused_warning > 0:
		detail = "蓄力 %.1fs" % (float(focused_warning) * 0.05)
		detail_tint = WARN
	_text(10, Vector2(rect.position.x, rect.position.y + 18.0), detail, detail_tint,
		HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 12.0, focused_warning > 0)
	var bar := Rect2(x, rect.position.y + 26.0, rect.size.x - x - 12.0 + rect.position.x, 13.0)
	draw_rect(bar.grow(1.2), Color("#090b0df2"))
	draw_rect(bar, Color("#211418"))
	var ratio := clampf(float(target_view.get("hp", 0)) / maxf(1.0, float(target_view.get("max_hp", 1))), 0.0, 1.0)
	if ratio > 0.0:
		var fill := Rect2(bar.position + Vector2(1, 1), Vector2((bar.size.x - 2.0) * ratio, bar.size.y - 2.0))
		draw_rect(fill, RED)
	if focused_warning > 0:
		draw_rect(bar.grow(2.0), WARN, false, 1.5)
	_text(10, Vector2(bar.position.x, bar.position.y + 10.5),
		"%d / %d" % [int(target_view.get("hp", 0)), int(target_view.get("max_hp", 1))],
		PAPER, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, true)


func _draw_minimap(rect: Rect2) -> void:
	_plate(rect, DARK, _src_color(BRASS, 0.95), 10, 1)
	var inner := rect.grow(-5.0)
	draw_style_box(_style(Color("#121b1bd9"), Color("#3d3830"), 7, 1, false), inner)
	if minimap != null and has_self and not layout.is_empty():
		var mm: Dictionary = layout.get("minimap", {})
		var origin: Array = mm.get("origin_px", [384.0, 288.0])
		var meters_per_px := float(mm.get("meters_per_px", 0.125))
		var source_half := Vector2(inner.size.x, inner.size.y) * 0.5 / MINIMAP_PX_PER_M / meters_per_px
		var center_px := Vector2(float(origin[0]) + self_world_xz.x / meters_per_px,
			float(origin[1]) + self_world_xz.y / meters_per_px)
		var src := Rect2(center_px - source_half, source_half * 2.0)
		draw_texture_rect_region(minimap, inner, src, Color(0.92, 0.96, 0.95, 0.92), false, true)
		for view in monster_views:
			var pos_xz: Vector3 = view["world_pos"]
			if int(view.get("hp", 0)) <= 0:
				continue
			var delta := Vector2(pos_xz.x - self_world_xz.x, pos_xz.z - self_world_xz.y) * MINIMAP_PX_PER_M
			var point := inner.get_center() + delta
			if not inner.grow(-3.0).has_point(point):
				continue
			var focused := String(view.get("id", "")) == target_id
			draw_circle(point, 3.2 if focused else 2.6, GOLD if focused else Color("#ff5b46"))
		var center := inner.get_center()
		var dir := self_facing.normalized()
		if dir.length_squared() < 0.5:
			dir = Vector2(0, -1)
		var side := Vector2(-dir.y, dir.x)
		var arrow := PackedVector2Array([
			center + dir * 6.2, center - dir * 3.6 + side * 3.6, center - dir * 1.4, center - dir * 3.6 - side * 3.6,
		])
		draw_colored_polygon(arrow, Color("#0a1114"))
		draw_polyline(PackedVector2Array([arrow[0], arrow[1], arrow[2], arrow[3], arrow[0]]), TEAL, 1.6, true)
		_text(9, inner.position + Vector2(6, 14), "北", GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true, 2)
	else:
		_text(10, inner.position + Vector2(0, inner.size.y * 0.5 + 4.0), "灰烬古道",
			MUTED, HORIZONTAL_ALIGNMENT_CENTER, inner.size.x)


func _draw_hint(rect: Rect2) -> void:
	_plate(rect, Color("#101518d9"), _src_color(BRASS, 0.55), 7, 1)
	draw_rect(Rect2(rect.position + Vector2(0, 7), Vector2(3, rect.size.y - 14)), _src_color(GOLD, 0.9))
	var hint := "沿石路前进，点击怪物或按 Tab 锁定目标"
	if not online:
		hint = status_text
	elif not has_self:
		hint = "正在读取角色状态"
	elif not self_alive:
		hint = "倒下后将在营地余烬旁重生"
	elif in_safe_zone:
		hint = "穿过断门进入古道，营火旁不会受袭"
	elif not target_view.is_empty():
		if bool(target_view.get("selected", false)):
			hint = "已锁定目标 · 点目标条解除 · 按住普攻"
		else:
			hint = "按住普攻连击 · 点击怪物锁定目标"
	_text(12, rect.position + Vector2(12, 17), "灰烬古道 · 清剿魔物", GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	_text(10, rect.position + Vector2(12, 34), hint, ASH, HORIZONTAL_ALIGNMENT_LEFT, -1, false)


func _draw_stick(center: Vector2) -> void:
	var active := _stick_finger != -1 or _mouse_stick
	draw_circle(center, STICK_RADIUS, Color("#0d1317c8"))
	draw_arc(center, STICK_RADIUS, 0.0, TAU, 48, _src_color(GOLD if active else BRASS, 0.85), 2.2, true)
	var ticks := PackedVector2Array()
	for index in 4:
		var angle := float(index) * PI * 0.5
		var direction := Vector2(cos(angle), sin(angle))
		ticks.append(center + direction * (STICK_RADIUS - 8.0))
		ticks.append(center + direction * (STICK_RADIUS - 3.0))
	draw_multiline(ticks, _src_color(BRASS, 0.65), 2.0, true)
	var knob := center + _stick_vector * (STICK_RADIUS * 0.56)
	draw_circle(knob + Vector2(0, 1.5), 21.0, Color(0.01, 0.02, 0.025, 0.35))
	draw_circle(knob, 20.0, Color("#233033f2") if not active else Color("#304348f7"))
	draw_arc(knob, 20.0, 0.0, TAU, 32, _src_color(GOLD if active else ASH, 0.9), 2.0, true)


func _draw_attack(center: Vector2) -> void:
	var available := _can_attack()
	var ratio := clampf(float(self_swing) / float(maxi(1, swing_ticks)), 0.0, 1.0)
	draw_circle(center + Vector2(0, 3.0), ATTACK_RADIUS + 4.0, Color(0.01, 0.02, 0.025, 0.36))
	var fill := Color("#4e171f") if available else Color("#24282b")
	if attack_down and available:
		fill = Color("#7e252b")
	draw_circle(center, ATTACK_RADIUS, fill)
	draw_arc(center, ATTACK_RADIUS, 0.0, TAU, 48, _src_color(GOLD if available else MUTED, 0.92), 3.0, true)
	if ratio > 0.0:
		draw_arc(center, ATTACK_RADIUS + 4.0, -PI * 0.5, -PI * 0.5 + TAU * ratio, 40,
			_src_color(GOLD, 0.85), 2.6, true)
	# Leaf-spear glyph.
	var ink := PAPER if available else Color("#77736e")
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(15, -24), center + Vector2(21, -16), center + Vector2(2, -1),
		center + Vector2(-5, -6),
	]), ink)
	draw_line(center + Vector2(-6, -5), center + Vector2(-17, 7), ink, 3.0, true)
	_text(15, Vector2(center.x - ATTACK_RADIUS, center.y + 25.0), "普攻",
		ink, HORIZONTAL_ALIGNMENT_CENTER, ATTACK_RADIUS * 2.0, true)
	if ratio > 0.0:
		_text(10, Vector2(center.x, center.y + ATTACK_RADIUS + 18.0),
			"%.1fs" % (float(self_swing) * 0.05), GOLD, HORIZONTAL_ALIGNMENT_CENTER, 0.0, true)


func _draw_change_server(rect: Rect2) -> void:
	_plate(rect, Color("#141a1de6"), _src_color(BRASS, 0.8), 6, 1)
	_text(10, Vector2(rect.position.x, rect.position.y + 19.0), "更换线路", PAPER,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)


func _draw_floaters(area: Rect2) -> void:
	var allowed := area.grow(120.0)
	for entry in floaters:
		var progress := clampf(float(entry["age"]) / float(entry["duration"]), 0.0, 1.0)
		var point := _project(entry["world_pos"])
		if point == Vector2.INF or not allowed.has_point(point):
			continue
		point.y -= 30.0 * progress
		var alpha := 1.0 - smoothstep(0.62, 1.0, progress)
		var tint: Color = entry["color"]
		tint.a = alpha
		var font_size := 20 if bool(entry["big"]) else 16
		_text(font_size, point + Vector2(-90, 0), String(entry["text"]), tint,
			HORIZONTAL_ALIGNMENT_CENTER, 180.0, true, 4)


func _draw_banners(area: Rect2) -> void:
	if _banners.is_empty():
		return
	var width := 300.0
	var height := 38.0
	var y := area.position.y + 76.0
	for entry in _banners:
		var progress := clampf(float(entry["age"]) / float(entry["duration"]), 0.0, 1.0)
		var alpha := 1.0 - smoothstep(0.72, 1.0, progress)
		var rect := Rect2(area.get_center().x - width * 0.5, y, width, height)
		_plate(rect, Color(0.055, 0.07, 0.08, 0.88 * alpha), _src_color(GOLD, 0.75 * alpha), 8, 1)
		var tint: Color = entry["color"]
		tint.a = alpha
		_text(14, Vector2(rect.position.x, rect.position.y + 24.0), String(entry["text"]), tint,
			HORIZONTAL_ALIGNMENT_CENTER, width, true)
		y += height + 6.0


func _draw_death(area: Rect2) -> void:
	var size := view_size()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.025, 0.02, 0.025, 0.56))
	var panel := Rect2(area.get_center() - Vector2(170, 64), Vector2(340, 128))
	_plate(panel, DARK_DEEP, _src_color(Color("#b35245"), 0.9), 10, 1)
	var center_x := panel.position.x + panel.size.x * 0.5
	draw_colored_polygon(PackedVector2Array([
		Vector2(center_x, panel.position.y + 15), Vector2(center_x + 8, panel.position.y + 23),
		Vector2(center_x, panel.position.y + 31), Vector2(center_x - 8, panel.position.y + 23),
	]), Color("#d95f50"))
	_text(22, Vector2(panel.position.x, panel.position.y + 60.0), "魂归营地", GOLD,
		HORIZONTAL_ALIGNMENT_CENTER, panel.size.x, true)
	var bar := Rect2(panel.position.x + 48.0, panel.position.y + 77.0, panel.size.x - 96.0, 8.0)
	draw_rect(bar.grow(1.2), Color("#090b0df2"))
	draw_rect(bar, Color("#231417"))
	var progress := 1.0 - clampf(float(self_respawn) / float(maxi(1, respawn_ticks)), 0.0, 1.0)
	if progress > 0.0:
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * progress, bar.size.y)), RED_LIGHT)
	var seconds := float(self_respawn) * 0.05
	var caption := "余烬重燃  %.1f 秒" % seconds if self_respawn > 0 else "正在返回营地…"
	_text(12, Vector2(panel.position.x, panel.position.y + 109.0), caption, PAPER,
		HORIZONTAL_ALIGNMENT_CENTER, panel.size.x, false)


func _draw_offline(area: Rect2) -> void:
	var size := view_size()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.025, 0.03, 0.38))
	var panel := Rect2(area.get_center() - Vector2(140, 30), Vector2(280, 60))
	_plate(panel, DARK_DEEP, _src_color(BRASS, 0.85), 10, 1)
	_text(15, Vector2(panel.position.x, panel.position.y + 36.0), status_text, GOLD,
		HORIZONTAL_ALIGNMENT_CENTER, panel.size.x, true)
