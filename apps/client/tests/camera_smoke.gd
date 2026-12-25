extends SceneTree

# Headless acceptance for the data-driven gameplay camera, zoom/pinch input,
# HUD compact mode and combat playfield geometry.

const CAMERA := preload("res://combat/combat_camera.gd")
const HUD := preload("res://combat/combat_hud.gd")
const MAPS := "res://generated/maps.json"

var errors: Array[String] = []
var zoom_signals: Array[float] = []
var hud: Control


func _initialize() -> void:
	await process_frame
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAPS))
	if not parsed is Dictionary:
		_fail("maps bundle missing")
		_finish()
		return
	var layout: Dictionary = ((parsed as Dictionary)["maps"]["map.embermoon_city"] as Dictionary)["layout"]
	_check_camera(layout["camera"])
	await _check_hud_and_input(layout)
	_finish()


func _finish() -> void:
	if errors.is_empty():
		print("PASS camera smoke: occupancy, zoom, bounds, aspect, compact HUD, wheel/key/pinch")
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


func _near(a: float, b: float, tolerance := 0.02) -> bool:
	return absf(a - b) <= tolerance


func _check_camera(config: Dictionary) -> void:
	var view := Camera3D.new()
	root.add_child(view)
	var rig := CAMERA.new()
	rig.configure(view, config, Vector2(104.0, 80.0), Vector2(960.0, 540.0))
	_check(_near(rig.azimuth_rad, deg_to_rad(35.0)) and _near(rig.pitch_rad, deg_to_rad(56.0)),
		"camera must keep the fixed 35 degree azimuth and 56 degree pitch")
	_check(_near(rig.follow_span, 12.6) and _near(rig.crowded_span, 14.0), "camera spans mismatch")
	rig.snap(Vector3(0.0, 0.0, 16.0), Vector2(960.0, 540.0))
	var fraction := rig.hero_screen_fraction()
	var px := rig.projected_hero_height_px(540.0)
	_check(fraction >= 0.06 and fraction <= 0.09, "hero screen fraction out of 6-9%% band: %.4f" % fraction)
	_check(_near(px, fraction * 540.0, 0.5), "projected hero pixels mismatch")
	# KEEP_HEIGHT: the vertical span and hero occupancy are identical across
	# landscape aspect ratios while the usable ground width grows.
	for size: Vector2 in [Vector2(960, 540), Vector2(1170, 540), Vector2(1200, 540)]:
		var aspect := size.x / size.y
		rig.update_camera(0.05, Vector3(0.0, 0.0, 16.0), false, Vector2.INF, size, true)
		_check(_near(rig.hero_screen_fraction(), fraction, 0.001),
			"hero occupancy drifted at %.3f:1" % aspect)
		var view_m := rig.ground_view(rig.current_span, aspect)
		_check(_near(view_m.x, rig.current_span * aspect, 0.05), "ground width is not aspect proportional")
		_check(_near(view_m.y, rig.current_span / cos(rig.pitch_rad), 0.05), "ground depth mismatch")
	# Zoom stays inside the 6-9% band and clamps to configured limits.
	rig.zoom_by(0.1)
	_check(_near(rig.zoom_min_span, 10.4), "zoom-in clamp mismatch")
	_check(rig.hero_screen_fraction(1.66, rig.zoom_min_span) <= 0.09,
		"zoom-in breaks the 9% occupancy ceiling")
	rig.zoom_by(10.0)
	_check(_near(rig.zoom_max_span, 14.0), "zoom-out clamp mismatch")
	_check(rig.hero_screen_fraction(1.66, rig.zoom_max_span) >= 0.06,
		"zoom-out breaks the 6% occupancy floor")
	rig.reset_zoom()
	rig.update_camera(0.05, Vector3(0.0, 0.0, 16.0), false, Vector2.INF, Vector2(960, 540), true)
	_check(_near(rig.current_span, rig.follow_span, 0.2), "reset zoom did not return to follow span")
	# Crowded framing widens smoothly to 14 m but remains within the band.
	for _i in 80:
		rig.update_camera(0.05, Vector3(0.0, 0.0, 16.0), true, Vector2.INF, Vector2(960, 540), true)
	_check(_near(rig.current_span, 14.0, 0.05), "crowded framing did not reach crowded span")
	_check(rig.hero_screen_fraction() >= 0.06, "crowded framing dropped below 6% hero occupancy")
	# Boundary clamp keeps the camera inside the map rectangle and relaxes only
	# enough at a corner to keep the hero inside the central 24-76% safe area.
	rig.snap(Vector3(51.0, 0.0, 39.0), Vector2(960, 540))
	_check(absf(rig.target_pos.x) <= 52.01 and absf(rig.target_pos.z) <= 40.01,
		"camera center escaped the map rectangle: %s" % rig.target_pos)
	var edge_offset := rig.screen_offset_fraction(Vector2(51.0, 39.0),
		Vector2(rig.target_pos.x, rig.target_pos.z), rig.current_span, 16.0 / 9.0)
	_check(absf(edge_offset.x) <= 0.261 and absf(edge_offset.y) <= 0.261,
		"hero left the safe viewport rectangle at map edge: %s" % edge_offset)
	rig.snap(Vector3(0.0, 0.0, 16.0), Vector2(960, 540))
	var center_offset := rig.screen_offset_fraction(Vector2(0.0, 16.0),
		Vector2(rig.target_pos.x, rig.target_pos.z), rig.current_span, 16.0 / 9.0)
	_check(absf(center_offset.x) <= 0.261 and absf(center_offset.y) <= 0.261,
		"hero left the safe viewport rectangle in the open field: %s" % center_offset)
	_check(rig.visible_ground_polygon(rig.current_span, 16.0 / 9.0,
		Vector2(rig.target_pos.x, rig.target_pos.z)).size() == 4, "visible ground polygon missing")
	# Follow smoothing is exponential and never teleports to a 4 m move.
	rig.snap(Vector3(0.0, 0.0, 16.0), Vector2(960, 540))
	rig.update_camera(0.05, Vector3(4.0, 0.0, 16.0), false, Vector2.INF, Vector2(960, 540), true)
	var moved := Vector2(rig.target_pos.x, rig.target_pos.z).distance_to(Vector2(0.0, 16.0))
	_check(moved > 0.2 and moved < 3.9, "follow smoothing jumped or ignored input: %.2f" % moved)
	# Debug preset comparison path switches projection parameters deterministically.
	rig.set_debug_view(50.0, 14.8, 14.8, 35.0)
	_check(_near(rad_to_deg(rig.pitch_rad), 50.0) and _near(rig.current_span, 14.8),
		"debug camera preset did not apply")
	rig.clear_debug_view()
	_check(_near(rad_to_deg(rig.pitch_rad), 56.0) and _near(rig.current_span, 12.6),
		"clear debug camera did not restore the map preset")
	view.queue_free()


func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event, true)


func _touch(index: int, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = pressed
	root.push_input(event, true)


func _drag(index: int, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = point
	root.push_input(event, true)


func _check_hud_and_input(layout: Dictionary) -> void:
	for dimensions: Vector2 in [Vector2(960, 540), Vector2(1170, 540), Vector2(1200, 540)]:
		var view := Camera3D.new()
		view.projection = Camera3D.PROJECTION_ORTHOGONAL
		view.keep_aspect = Camera3D.KEEP_HEIGHT
		view.size = 12.6
		root.add_child(view)
		hud = HUD.new()
		hud.set_anchors_preset(Control.PRESET_TOP_LEFT)
		hud.size = dimensions
		root.add_child(hud)
		hud.configure(layout, "余烬月城", null, view)
		hud.zoom_requested.connect(func(factor: float) -> void: zoom_signals.append(factor))
		await process_frame
		var open_rect: Rect2 = hud.combat_playfield()
		camera_pinch_and_keys(open_rect, dimensions)
		hud.queue_free()
		view.queue_free()
		await process_frame


func camera_pinch_and_keys(open_rect: Rect2, dimensions := Vector2(960, 540)) -> void:
	_key(KEY_H)
	_check(hud.compact_active(), "H did not enable compact HUD")
	var compact_rect: Rect2 = hud.combat_playfield()
	_check(compact_rect.get_area() > open_rect.get_area() * 1.2,
		"compact HUD did not expand the combat playfield: %s vs %s" % [compact_rect, open_rect])
	_key(KEY_H)
	_check(not hud.compact_active(), "H did not restore the full HUD")
	# Crowd auto-compact and its dismiss chip.
	hud.set_crowd_count(32)
	_check(hud.compact_active(), "crowd count did not trigger auto compact HUD")
	var chip: Rect2 = hud.compact_toggle_rect()
	_touch(30, chip.get_center(), true)
	_touch(30, chip.get_center(), false)
	_check(not hud.compact_active(), "compact chip did not dismiss auto compact")
	hud.set_crowd_count(0)
	hud.set_crowd_count(32)
	_check(hud.compact_active(), "auto compact did not reset after leaving crowd")
	hud.set_crowd_count(0)
	_check(not hud.compact_active(), "auto compact remained after crowd cleared")
	# Keyboard and wheel zoom emit multiplicative span factors.
	zoom_signals.clear()
	_key(KEY_EQUAL)
	_key(KEY_MINUS)
	_key(KEY_0)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(dimensions.x * 0.5, dimensions.y * 0.5)
	root.push_input(wheel, true)
	_check(zoom_signals.size() == 4, "zoom keys/wheel did not emit four signals: %s" % [zoom_signals])
	if zoom_signals.size() == 4:
		_check(zoom_signals[0] < 1.0 and zoom_signals[1] > 1.0, "zoom in/out key direction mismatch")
		_check(_near(zoom_signals[2], 0.0, 0.001), "zoom reset key did not emit reset")
		_check(zoom_signals[3] < 1.0, "wheel up did not request zoom in")
	# Two-finger pinch on the free playfield zooms in when fingers separate.
	zoom_signals.clear()
	_touch(40, Vector2(400, 300), true)
	_touch(41, Vector2(460, 300), true)
	_drag(41, Vector2(530, 300))
	_touch(41, Vector2(530, 300), false)
	_touch(40, Vector2(400, 300), false)
	_check(not zoom_signals.is_empty() and zoom_signals[0] < 0.9,
		"pinch open did not emit a zoom-in factor: %s" % [zoom_signals])
	_check(hud.get("_pinch_active") == false, "pinch state did not clear after release")


func _process(_delta: float) -> bool:
	return false
