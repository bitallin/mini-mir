class_name TouchMove
extends Control

signal safe_area_changed(area: Rect2)

const MAX_RADIUS := 72.0
const MARGIN := 20.0

var direction: Vector2 = Vector2.ZERO
var safe_area: Rect2 = Rect2()
var center: Vector2 = Vector2.ZERO
var radius: float = MAX_RADIUS
var _finger: int = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = OS.has_feature("mobile")
	get_viewport().size_changed.connect(_update_layout)
	_update_layout()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_reset()
	elif what == NOTIFICATION_APPLICATION_RESUMED and is_inside_tree():
		_reset()
		_update_layout()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not visible:
		_reset()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.canceled and touch.index == _finger:
			_reset()
		elif touch.pressed and _finger == -1 and touch.position.distance_to(center) <= radius * 1.3:
			_finger = touch.index
			_set_direction(touch.position)
		elif not touch.pressed and touch.index == _finger:
			_reset()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _finger:
			_set_direction(drag.position)


func _draw() -> void:
	if not visible:
		return
	draw_circle(center, radius, Color(0.05, 0.10, 0.12, 0.5))
	draw_arc(center, radius, 0.0, TAU, 48, Color(0.80, 0.94, 0.91, 0.75), 2.0, true)
	draw_circle(center + direction * radius, radius * 0.30, Color(0.55, 0.90, 0.83, 0.9))


func _set_direction(point: Vector2) -> void:
	direction = ((point - center) / radius).limit_length(1.0)
	if direction.length() < 0.12:
		direction = Vector2.ZERO
	queue_redraw()


func _reset() -> void:
	_finger = -1
	direction = Vector2.ZERO
	queue_redraw()


func _update_layout() -> void:
	var viewport_size := get_viewport_rect().size
	var area := Rect2(Vector2.ZERO, viewport_size)
	if OS.has_feature("mobile"):
		area = logical_safe_area(viewport_size, Vector2(DisplayServer.window_get_size()), Rect2(DisplayServer.get_display_safe_area()))
	safe_area = area
	radius = minf(MAX_RADIUS, minf(area.size.x, area.size.y) * 0.18)
	var margin := minf(MARGIN, minf(area.size.x, area.size.y) * 0.1)
	center = Vector2(area.position.x + margin + radius, area.end.y - margin - radius)
	_reset()
	safe_area_changed.emit(safe_area)


static func logical_safe_area(viewport_size: Vector2, window_size: Vector2, pixels: Rect2) -> Rect2:
	var fallback := Rect2(Vector2.ZERO, viewport_size)
	if window_size.x <= 0.0 or window_size.y <= 0.0 or not pixels.has_area():
		return fallback
	var scale := viewport_size / window_size
	var area := Rect2(pixels.position * scale, pixels.size * scale).intersection(fallback)
	return area if area.has_area() else fallback
