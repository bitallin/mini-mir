extends RefCounted

# Data-driven orthographic gameplay camera. All framing, smoothing, zoom,
# bounds clamping and local-occlusion parameters come from the map layout's
# `camera` block (validated by tools/content_pipeline/build_maps.py). The rig
# owns only presentation state; authoritative positions stay on the server.

const HERO_REFERENCE_HEIGHT_M := 1.66
const CAMERA_DISTANCE_M := 34.0
const DEFAULT_CONFIG := {
	"azimuth_deg": 35.0,
	"pitch_deg": 56.0,
	"follow_span_m": 12.6,
	"crowded_span_m": 14.0,
	"zoom_min_span_m": 10.4,
	"zoom_max_span_m": 14.0,
	"zoom_step": 1.1,
	"review_span_m": 22.0,
	"follow_damping": 10.0,
	"dead_zone_m": 0.25,
	"look_ahead_m": 1.0,
	"target_bias": 0.10,
	"max_target_bias_m": 2.0,
	"bounds_margin_m": 0.0,
	"lod0_min_pixel_height": 40.0,
	"cutaway_radius_m": 1.8,
	"cutaway_cone": 0.14,
	"cutaway_reach_m": 12.0,
	"cutaway_strength": 1.0,
}

var camera: Camera3D
var config: Dictionary = {}
var bounds := Vector2(96, 72)
var viewport_aspect := 16.0 / 9.0
var azimuth_rad := deg_to_rad(35.0)
var pitch_rad := deg_to_rad(56.0)
var follow_span := 12.6
var crowded_span := 14.0
var zoom_min_span := 10.4
var zoom_max_span := 14.0
var zoom_step := 1.1
var follow_damping := 10.0
var dead_zone := 0.25
var look_ahead := 1.0
var target_bias := 0.10
var max_target_bias := 2.0
var bounds_margin := 0.0
var lod0_min_pixel_height := 40.0
var cutaway_radius := 1.8
var cutaway_cone := 0.14
var cutaway_reach := 12.0
var cutaway_strength := 1.0

var target_pos := Vector3.ZERO
var current_span := 12.6
var auto_crowded := false
var explicit_zoom_span := -1.0
var _anchor_set := false
var _dead_anchor := Vector2.ZERO
var _shake := 0.0
var _shake_phase := 0.0
var _dir_kick := Vector3.ZERO
var _zoom_kick := 0.0
var _debug_follow_span := -1.0
var _debug_crowded_span := -1.0
var _debug_pitch_deg := -1.0
var _debug_azimuth_deg := -1.0


func configure(view_camera: Camera3D, camera_config: Dictionary, map_bounds: Vector2,
		viewport_size := Vector2(960, 540)) -> void:
	camera = view_camera
	config = DEFAULT_CONFIG.duplicate(true)
	for key: Variant in camera_config.keys():
		config[key] = camera_config[key]
	bounds = map_bounds
	_parse_debug_args()
	_apply_config()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.near = 0.1
	camera.far = 160.0
	viewport_aspect = _viewport_aspect(viewport_size)
	current_span = follow_span
	_snap_axis(viewport_size)


func _parse_debug_args() -> void:
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--camera-pitch="):
			_debug_pitch_deg = float(option.trim_prefix("--camera-pitch="))
		elif option.begins_with("--camera-span="):
			_debug_follow_span = float(option.trim_prefix("--camera-span="))
			_debug_crowded_span = _debug_follow_span
		elif option.begins_with("--camera-azimuth="):
			_debug_azimuth_deg = float(option.trim_prefix("--camera-azimuth="))


func _apply_config() -> void:
	var pitch_deg := float(config.get("pitch_deg", 56.0))
	var azimuth_deg := float(config.get("azimuth_deg", 35.0))
	follow_span = float(config.get("follow_span_m", 12.6))
	crowded_span = float(config.get("crowded_span_m", 14.0))
	zoom_min_span = float(config.get("zoom_min_span_m", 10.4))
	zoom_max_span = float(config.get("zoom_max_span_m", 14.0))
	zoom_step = float(config.get("zoom_step", 1.1))
	follow_damping = float(config.get("follow_damping", 10.0))
	dead_zone = float(config.get("dead_zone_m", 0.25))
	look_ahead = float(config.get("look_ahead_m", 1.0))
	target_bias = float(config.get("target_bias", 0.10))
	max_target_bias = float(config.get("max_target_bias_m", 2.0))
	bounds_margin = float(config.get("bounds_margin_m", 0.0))
	lod0_min_pixel_height = float(config.get("lod0_min_pixel_height", 40.0))
	cutaway_radius = float(config.get("cutaway_radius_m", 1.8))
	cutaway_cone = float(config.get("cutaway_cone", 0.14))
	cutaway_reach = float(config.get("cutaway_reach_m", 12.0))
	cutaway_strength = float(config.get("cutaway_strength", 1.0))
	if _debug_pitch_deg > 0.0:
		pitch_deg = _debug_pitch_deg
	if _debug_azimuth_deg >= 0.0:
		azimuth_deg = _debug_azimuth_deg
	if _debug_follow_span > 0.0:
		follow_span = _debug_follow_span
		crowded_span = maxf(crowded_span, follow_span) if _debug_crowded_span < 0.0 else _debug_crowded_span
		zoom_min_span = minf(zoom_min_span, follow_span)
		zoom_max_span = maxf(zoom_max_span, follow_span)
	azimuth_rad = deg_to_rad(azimuth_deg)
	pitch_rad = deg_to_rad(pitch_deg)


# Test/research hook: switch between camera presets at runtime without
# touching content. `-1` keeps the map's validated value.
func set_debug_view(pitch_deg := -1.0, follow_span_m := -1.0, crowded_span_m := -1.0,
		azimuth_deg := -1.0) -> void:
	_debug_pitch_deg = pitch_deg
	_debug_follow_span = follow_span_m
	_debug_crowded_span = crowded_span_m
	_debug_azimuth_deg = azimuth_deg
	_apply_config()
	explicit_zoom_span = -1.0
	current_span = _auto_span()
	_apply_camera()


func clear_debug_view() -> void:
	_debug_pitch_deg = -1.0
	_debug_follow_span = -1.0
	_debug_crowded_span = -1.0
	_debug_azimuth_deg = -1.0
	_apply_config()
	explicit_zoom_span = -1.0
	current_span = _auto_span()
	_apply_camera()


func snap(focus: Vector3, viewport_size := Vector2(960, 540)) -> void:
	current_span = follow_span if explicit_zoom_span <= 0.0 else explicit_zoom_span
	target_pos = Vector3(focus.x, 0.0, focus.z)
	_anchor_set = true
	_dead_anchor = Vector2(focus.x, focus.z)
	_snap_axis(viewport_size)
	_apply_camera()


func _snap_axis(_viewport_size: Vector2) -> void:
	var aspect := _viewport_aspect(_viewport_size)
	var hero_xz := _dead_anchor
	target_pos = _clamped_goal(Vector2(target_pos.x, target_pos.z), current_span, aspect, hero_xz)


func _viewport_aspect(viewport_size: Vector2) -> float:
	if viewport_size.y > 0.5 and viewport_size.x > 0.5:
		return viewport_size.x / viewport_size.y
	return 16.0 / 9.0


func _auto_span() -> float:
	return crowded_span if auto_crowded else follow_span


func _zoom_factor_limits() -> Vector2:
	return Vector2(zoom_min_span, zoom_max_span)


func zoom_by(factor: float) -> float:
	var base := explicit_zoom_span
	if base <= 0.0:
		base = current_span
	explicit_zoom_span = clampf(base * factor, zoom_min_span, zoom_max_span)
	return explicit_zoom_span


func reset_zoom() -> void:
	explicit_zoom_span = -1.0


func zoom_supported() -> bool:
	return zoom_max_span > zoom_min_span + 0.01


func is_manual_zoom() -> bool:
	return explicit_zoom_span > 0.0


func _camera_offset() -> Vector3:
	return Vector3(sin(azimuth_rad) * cos(pitch_rad), sin(pitch_rad), cos(azimuth_rad) * cos(pitch_rad)) * CAMERA_DISTANCE_M


func _screen_right_ground() -> Vector2:
	return Vector2(cos(azimuth_rad), -sin(azimuth_rad))


func _screen_up_ground() -> Vector2:
	return Vector2(-sin(azimuth_rad), -cos(azimuth_rad))


func ground_extent(span: float, aspect: float) -> Vector2:
	var half_width := span * aspect * 0.5
	var half_up := span * 0.5 / maxf(0.2, cos(pitch_rad))
	var c := absf(cos(azimuth_rad))
	var s := absf(sin(azimuth_rad))
	return Vector2(half_width * c + half_up * s, half_width * s + half_up * c)


# Keep the hero inside the central 52% of the viewport when the map edge
# would otherwise push them under the HUD or off screen. The viewport still
# clamps to the map rectangle first; only this much edge margin can be exposed.
const HERO_SAFE_FRACTION := 0.24

func clamp_target(point: Vector2, span: float, aspect: float,
		hero_xz := Vector2.INF) -> Vector2:
	var extent := ground_extent(span, aspect) + Vector2(bounds_margin, bounds_margin)
	var limit := Vector2(bounds.x * 0.5 - extent.x, bounds.y * 0.5 - extent.y)
	if limit.x < 0.0:
		limit.x = 0.0
	if limit.y < 0.0:
		limit.y = 0.0
	var clamped := Vector2(clampf(point.x, -limit.x, limit.x), clampf(point.y, -limit.y, limit.y))
	if hero_xz == Vector2.INF:
		return clamped
	var right := _screen_right_ground()
	var up := _screen_up_ground()
	var delta := hero_xz - clamped
	# 0.26 of viewport width/height each side leaves the hero in [24%, 76%].
	var allow_right := span * aspect * (0.5 - HERO_SAFE_FRACTION)
	var sin_pitch := maxf(0.2, sin(pitch_rad))
	var allow_up := span * (0.5 - HERO_SAFE_FRACTION) / sin_pitch
	var dr := delta.dot(right)
	if absf(dr) > allow_right:
		clamped += right * (dr - signf(dr) * allow_right)
	var du := delta.dot(up)
	if absf(du) > allow_up:
		clamped += up * (du - signf(du) * allow_up)
	# The camera center never leaves the map rectangle itself.
	clamped.x = clampf(clamped.x, -bounds.x * 0.5, bounds.x * 0.5)
	clamped.y = clampf(clamped.y, -bounds.y * 0.5, bounds.y * 0.5)
	return clamped


func _clamped_goal(point: Vector2, span: float, aspect: float,
		hero_xz := Vector2.INF) -> Vector3:
	var clamped := clamp_target(point, span, aspect, hero_xz)
	return Vector3(clamped.x, 0.0, clamped.y)


func screen_offset_fraction(point_xz: Vector2, center_xz: Vector2, span: float,
		aspect: float) -> Vector2:
	var delta := point_xz - center_xz
	return Vector2(
		delta.dot(_screen_right_ground()) / maxf(0.1, span * aspect),
		delta.dot(_screen_up_ground()) * sin(pitch_rad) / maxf(0.1, span))


func ground_view(span: float, aspect: float) -> Vector2:
	return Vector2(span * aspect, span / maxf(0.2, cos(pitch_rad)))


func visible_ground_polygon(span: float, aspect: float, center_xz: Vector2) -> PackedVector2Array:
	# Ground projection of the four viewport corners for the orthographic frustum.
	var half_width := span * aspect * 0.5
	var half_up := span * 0.5 / maxf(0.2, cos(pitch_rad))
	var right := _screen_right_ground()
	var up := _screen_up_ground()
	var corners := [Vector2(-half_width, -half_up), Vector2(half_width, -half_up),
		Vector2(half_width, half_up), Vector2(-half_width, half_up)]
	var polygon := PackedVector2Array()
	for corner: Vector2 in corners:
		polygon.append(center_xz + right * corner.x + up * corner.y)
	return polygon


func hero_screen_fraction(hero_height_m := HERO_REFERENCE_HEIGHT_M, span := -1.0) -> float:
	var active_span := span if span > 0.0 else current_span
	return hero_height_m * cos(pitch_rad) / maxf(0.1, active_span)


func projected_hero_height_px(viewport_height: float, span := -1.0) -> float:
	return hero_screen_fraction(HERO_REFERENCE_HEIGHT_M, span) * viewport_height


func update_camera(delta: float, focus: Vector3, crowded: bool, target_point: Variant,
		viewport_size: Vector2, allow_shake := true) -> void:
	if camera == null:
		return
	auto_crowded = crowded
	var aspect := _viewport_aspect(viewport_size)
	viewport_aspect = aspect
	var focus_xz := Vector2(focus.x, focus.z)
	if not _anchor_set:
		_anchor_set = true
		_dead_anchor = focus_xz
	var offset := focus_xz - _dead_anchor
	var offset_len := offset.length()
	if offset_len > dead_zone:
		_dead_anchor += offset / maxf(offset_len, 1e-5) * (offset_len - dead_zone)
	var goal_xz := _dead_anchor + _screen_up_ground() * look_ahead
	if target_point is Vector2 and target_point != Vector2.INF and target_bias > 0.0:
		var target_vec: Vector2 = target_point
		var bias: Vector2 = target_vec - _dead_anchor
		if bias.length() > 0.05:
			goal_xz += bias.limit_length(max_target_bias) * target_bias
	var clamped := clamp_target(goal_xz, current_span, aspect, focus_xz)
	var blend := 1.0 - exp(-follow_damping * clampf(delta, 0.0, 0.1))
	target_pos = Vector3(
		lerpf(target_pos.x, clamped.x, blend), 0.0,
		lerpf(target_pos.z, clamped.y, blend))
	var want_span := explicit_zoom_span if explicit_zoom_span > 0.0 else _auto_span()
	# Follow the framing change gently; manual zoom uses a slightly snappier curve.
	var span_rate := 7.0 if explicit_zoom_span > 0.0 else 4.0
	current_span = lerpf(current_span, want_span, 1.0 - exp(-span_rate * clampf(delta, 0.0, 0.1)))
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 1.5)
		_shake_phase += delta * 55.0
	if not allow_shake:
		_shake = 0.0
	_dir_kick = _dir_kick.lerp(Vector3.ZERO, 1.0 - exp(-15.0 * delta))
	_zoom_kick = lerpf(_zoom_kick, 0.0, 1.0 - exp(-12.0 * delta))
	_apply_camera()


func apply_now() -> void:
	_apply_camera()


func _apply_camera() -> void:
	if camera == null:
		return
	var shake_offset := Vector3.ZERO
	if _shake > 0.0:
		shake_offset = Vector3(sin(_shake_phase) * _shake, 0.0, cos(_shake_phase * 1.7) * _shake * 0.7)
	camera.position = target_pos + _camera_offset() + shake_offset + _dir_kick
	camera.look_at(target_pos, Vector3.UP)
	camera.size = maxf(2.0, current_span - _zoom_kick)


func add_shake(amount: float) -> void:
	if amount <= 0.0:
		return
	_shake = minf(0.35, maxf(_shake, amount))
	_shake_phase = 0.0


func add_kick(direction: Vector2, strength: float, zoom := 0.0) -> void:
	if strength > 0.0 and direction.length_squared() > 0.0001:
		_dir_kick = (_dir_kick + Vector3(direction.x, 0.0, direction.y).normalized() * strength).limit_length(0.24)
	if zoom > 0.0:
		_zoom_kick = maxf(_zoom_kick, zoom)


func clear_kicks() -> void:
	_shake = 0.0
	_dir_kick = Vector3.ZERO
	_zoom_kick = 0.0


func cutaway_focus_ready() -> bool:
	return cutaway_strength > 0.0


func state() -> Dictionary:
	var aspect := viewport_aspect
	return {
		"pitch_deg": rad_to_deg(pitch_rad),
		"azimuth_deg": rad_to_deg(azimuth_rad),
		"span_m": current_span,
		"follow_span_m": follow_span,
		"crowded_span_m": crowded_span,
		"zoom_min_span_m": zoom_min_span,
		"zoom_max_span_m": zoom_max_span,
		"manual_zoom": is_manual_zoom(),
		"crowded": auto_crowded,
		"target_xz": [target_pos.x, target_pos.z],
		"hero_fraction": hero_screen_fraction(HERO_REFERENCE_HEIGHT_M, current_span),
		"ground_view_m": [ground_view(current_span, aspect).x, ground_view(current_span, aspect).y],
		"bounds_m": [bounds.x, bounds.y],
	}
