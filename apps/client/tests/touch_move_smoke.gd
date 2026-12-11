extends SceneTree

var failures := 0
var stick: TouchMove


func _initialize() -> void:
	await process_frame
	stick = TouchMove.new()
	root.add_child(stick)
	stick.visible = true
	await process_frame
	_check(stick.radius > 0.0 and stick.safe_area.has_area(), "layout has a usable joystick")
	var midpoint := stick.center
	_touch(1, midpoint, true)
	_drag(1, midpoint + Vector2(stick.radius * 2.0, 0.0))
	_check(stick.direction.is_equal_approx(Vector2.RIGHT), "drag clamps at unit length")
	_touch(2, midpoint, true)
	_drag(2, midpoint + Vector2.UP * stick.radius)
	_touch(2, midpoint, false)
	_check(stick.direction.is_equal_approx(Vector2.RIGHT), "other fingers cannot steal or release movement")
	_touch(1, midpoint, false)
	_check(stick.direction == Vector2.ZERO, "release clears movement")
	_touch(3, midpoint + Vector2(stick.radius * 3.0, 0), true)
	_drag(3, midpoint + Vector2.LEFT * stick.radius)
	_check(stick.direction == Vector2.ZERO, "touch outside control is ignored")
	_touch(4, midpoint, true)
	_drag(4, midpoint + Vector2.UP * stick.radius)
	stick.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(stick.direction == Vector2.ZERO, "focus loss clears movement")
	_touch(6, midpoint, true)
	_drag(6, midpoint + Vector2.UP * stick.radius)
	var cancel := InputEventScreenTouch.new()
	cancel.index = 6
	cancel.canceled = true
	root.push_input(cancel, true)
	_check(stick.direction == Vector2.ZERO, "touch cancellation clears movement")
	_touch(5, midpoint, true)
	_drag(5, midpoint + Vector2.LEFT * stick.radius)
	stick.visible = false
	_check(stick.direction == Vector2.ZERO, "hiding control clears movement")
	var safe := TouchMove.logical_safe_area(Vector2(960, 540), Vector2(2400, 1080), Rect2(100, 0, 2200, 1080))
	_check(safe.is_equal_approx(Rect2(40, 0, 880, 540)), "safe area maps to the stretched viewport")
	_check(TouchMove.logical_safe_area(Vector2(960, 540), Vector2.ZERO, Rect2()) == Rect2(0, 0, 960, 540), "invalid display geometry uses the viewport")
	stick.queue_free()
	if failures == 0:
		print("PASS touch movement, cancellation and safe-area mapping")
	quit(0 if failures == 0 else 1)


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


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("Touch smoke: " + message)
