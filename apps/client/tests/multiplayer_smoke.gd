extends SceneTree

const WORLD := preload("res://world/online_world.tscn")
const MOBILE_ENTRY := preload("res://bootstrap/mobile_entry.tscn")
const WAIT_MS := 12000

var world: OnlineWorld
var link: WorldConnection
var report_dir: String
var followed: String = ""
var last_position: Vector2 = Vector2.ZERO
var last_tick: int = -1
var peak_speed: float = 0.0
var speed_violation: bool = false
var peak_snapshot_avatar_gap: float = 0.0
var peak_unacknowledged_inputs: int = 0
var use_touch: bool = false


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	use_touch = args.has("--touch-move")
	var role_index := args.find("--probe-role")
	var path_index := args.find("--probe-dir")
	if role_index < 0 or path_index < 0 or role_index + 1 >= args.size() or path_index + 1 >= args.size():
		push_error("Provide --probe-role and --probe-dir")
		quit(1)
		return
	report_dir = args[path_index + 1]
	if use_touch:
		var url_index := args.find("--entry-url")
		if url_index < 0 or url_index + 1 >= args.size():
			push_error("Touch probe requires --entry-url")
			quit(1)
			return
		var entry := MOBILE_ENTRY.instantiate() as MobileEntry
		root.add_child(entry)
		entry.address.text = args[url_index + 1]
		(entry.get_node("Panel/Connect") as Button).pressed.emit()
		world = root.get_node_or_null("OnlineWorld") as OnlineWorld
		if world == null:
			push_error("Mobile entry did not open the online world")
			quit(1)
			return
		world.touch_move.visible = true
	else:
		world = WORLD.instantiate() as OnlineWorld
		root.add_child(world)
	link = world.connection
	link.snapshot_received.connect(_check_speed)
	var passed := false
	if args[role_index + 1] == "mover":
		passed = await _mover()
	elif args[role_index + 1] == "observer":
		passed = await _observer()
	elif args[role_index + 1] == "mismatch":
		passed = await _content_mismatch()
	quit(0 if passed else 1)


func _content_mismatch() -> bool:
	if not await _until(func() -> bool: return link.state == WorldConnection.State.REJECTED, "client receives terminal join rejection"):
		return false
	return _verify(link.rejection_code == "content_mismatch" and link.positions.is_empty(), "client rejects mismatched content before spawning")


func _mover() -> bool:
	if not await _until(func() -> bool: return _two_visible(), "mover sees two avatars"):
		return false
	followed = link.self_id
	var start: Vector2 = link.positions[followed]
	var start_instance := link.instance_id
	var start_generation := link.generation
	var edge := link.bounds.x / 2.0
	if not _record("mover-start", {"id": followed, "position": [start.x, start.y]}):
		return false

	var pressed_at := Time.get_ticks_msec()
	_start_move(Vector2.RIGHT)
	var first_motion := await _until(
		func() -> bool: return link.positions.has(followed) and link.positions[followed].x > start.x and link.ack_input_seq > 0,
		"server acknowledges rightward movement")
	if not first_motion:
		_stop_move(Vector2.RIGHT)
		return false
	if not _record("mover-first-motion", {"press_to_snapshot_ms": Time.get_ticks_msec() - pressed_at, "server_tick": link.server_tick, "ack_input_seq": link.ack_input_seq}):
		_stop_move(Vector2.RIGHT)
		return false
	var reached := await _until(func() -> bool: return _at_x(followed, edge), "mover reaches authority-clamped map edge")
	_stop_move(Vector2.RIGHT)
	if not reached or not _verify(link.ack_input_seq > 0 and not speed_violation, "input is acknowledged within the movement budget"):
		return false
	if not _record("mover-edge", _receipt(followed)):
		return false
	if not await _until(func() -> bool: return link.state != WorldConnection.State.ONLINE, "mover observes transport loss", 40000):
		return false
	if not await _until(func() -> bool: return link.generation > start_generation and _two_visible(), "mover rejoins automatically"):
		return false
	if not _verify(link.self_id == followed and link.instance_id == start_instance, "resume keeps player and instance IDs"):
		return false
	if not _verify(_at_x(followed, edge) and absf(link.positions[followed].y - start.y) < 0.001, "resume preserves authoritative position"):
		return false
	if not _record("mover-resumed", _receipt(followed)):
		return false
	if not await _until(func() -> bool: return FileAccess.file_exists(report_dir.path_join("observer-resumed.json")), "observer confirms resume before movement"):
		return false

	_start_move(Vector2.LEFT)
	var moved := await _until(func() -> bool: return _moved_back(followed, edge), "resumed mover supplies valid input")
	var released_at := Time.get_ticks_msec()
	var position_at_release: Vector2 = link.positions.get(followed, Vector2.INF)
	_stop_move(Vector2.LEFT)
	if not moved or not await _until(func() -> bool: return link.move_intent == Vector2.ZERO, "release clears local movement intent"):
		return false
	# The next sequence is sent after the local movement intent becomes zero.
	var stop_seq := int(link.get("_input_seq")) + 1
	var stop_generation := link.generation
	if not await _until(func() -> bool: return link.ack_input_seq >= stop_seq and link.positions.has(followed), "server acknowledges released movement"):
		return false
	var acknowledged_at := Time.get_ticks_msec()
	var stopped: Vector2 = link.positions[followed]
	var stopped_tick := link.server_tick
	if not await _until(func() -> bool: return link.server_tick >= stopped_tick + 6, "observe movement after release acknowledgement"):
		return false
	if not _verify(link.generation == stop_generation and link.positions.has(followed) and link.positions[followed].distance_to(stopped) < 0.001, "acknowledged release keeps the player stopped"):
		return false
	if not _record("mover-stop", {
		"release_to_ack_ms": acknowledged_at - released_at,
		"observed_motion_from_release_to_ack_m": snappedf(position_at_release.distance_to(stopped), 0.001),
		"stopped_position": [stopped.x, stopped.y],
		"stop_seq": stop_seq,
	}):
		return false
	if not _verify(not speed_violation, "mover remains speed-limited") or not _record("mover-done", _receipt(followed)):
		return false
	return await _until(func() -> bool: return FileAccess.file_exists(report_dir.path_join("observer-done.json")), "observer confirms post-resume movement")


func _start_move(direction: Vector2) -> void:
	if not use_touch:
		Input.action_press("move_right" if direction.x > 0 else "move_left")
		return
	var touch := InputEventScreenTouch.new()
	touch.index = 17
	touch.pressed = true
	touch.position = world.touch_move.center
	root.push_input(touch, true)
	var drag := InputEventScreenDrag.new()
	drag.index = touch.index
	drag.position = touch.position + direction * world.touch_move.radius
	root.push_input(drag, true)


func _stop_move(direction: Vector2) -> void:
	if not use_touch:
		Input.action_release("move_right" if direction.x > 0 else "move_left")
		return
	var touch := InputEventScreenTouch.new()
	touch.index = 17
	touch.pressed = false
	touch.position = world.touch_move.center
	root.push_input(touch, true)


func _observer() -> bool:
	if not await _until(func() -> bool: return _two_visible(), "observer sees two avatars"):
		return false
	if not await _until(func() -> bool: return FileAccess.file_exists(report_dir.path_join("mover-start.json")), "mover reported identity"):
		return false
	var mover: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(report_dir.path_join("mover-start.json")))
	followed = str(mover["id"])
	var own_position: Vector2 = link.positions[link.self_id]
	if not _verify(followed != link.self_id and link.positions.has(followed), "distinct local and remote player IDs"):
		return false
	var edge := link.bounds.x / 2.0
	if not await _until(func() -> bool: return _at_x(followed, edge), "observer sees mover's clamped position"):
		return false
	if not _record("observer-edge", _receipt(followed)):
		return false
	if not await _until(func() -> bool: return not link.positions.has(followed) and not world.avatar_position(followed).is_finite(), "observer removes disconnected avatar", 40000):
		return false
	if not _record("observer-offline", {"server_tick": link.server_tick, "player_count": link.positions.size()}):
		return false
	if not await _until(func() -> bool: return _at_x(followed, edge), "same remote avatar reappears at edge"):
		return false
	if not _record("observer-resumed", _receipt(followed)):
		return false
	if not await _until(func() -> bool: return _moved_back(followed, edge), "observer sees post-resume input"):
		return false
	if not _verify(link.positions[link.self_id].is_equal_approx(own_position) and not speed_violation, "observer stays still while remote input moves"):
		return false
	if not _record("observer-done", _receipt(followed)):
		return false
	return await _until(func() -> bool: return FileAccess.file_exists(report_dir.path_join("mover-done.json")), "mover confirms post-resume movement")


func _two_visible() -> bool:
	if link.state != WorldConnection.State.ONLINE or link.positions.size() != 2:
		return false
	for id: String in link.positions:
		if not world.avatar_position(id).is_finite():
			return false
	return true


func _at_x(id: String, x: float) -> bool:
	return link.positions.has(id) and absf(link.positions[id].x - x) < 0.001 and absf(world.avatar_position(id).x - x) < 0.06


func _moved_back(id: String, edge: float) -> bool:
	return link.positions.has(id) and link.positions[id].x <= edge - 0.8 and world.avatar_position(id).x <= edge - 0.7


func _check_speed() -> void:
	if followed.is_empty() or not link.positions.has(followed):
		last_tick = -1
		return
	var current: Vector2 = link.positions[followed]
	var avatar := world.avatar_position(followed)
	if avatar.is_finite():
		peak_snapshot_avatar_gap = maxf(peak_snapshot_avatar_gap, current.distance_to(Vector2(avatar.x, avatar.z)))
	peak_unacknowledged_inputs = maxi(peak_unacknowledged_inputs, int(link.get("_input_seq")) - link.ack_input_seq)
	var tick_delta := link.server_tick - last_tick
	if last_tick >= 0 and tick_delta > 0:
		var speed := current.distance_to(last_position) / (tick_delta * 0.05)
		peak_speed = maxf(peak_speed, speed)
		speed_violation = speed_violation or speed > 4.01
	last_position = current
	last_tick = link.server_tick


func _receipt(id: String) -> Dictionary:
	var point: Vector2 = link.positions[id]
	var avatar := world.avatar_position(id)
	return {
		"client_id": link.self_id,
		"player_id": id,
		"instance_id": link.instance_id,
		"generation": link.generation,
		"server_tick": link.server_tick,
		"ack_input_seq": link.ack_input_seq,
		"player_count": link.positions.size(),
		"position": [point.x, point.y],
		"avatar": [avatar.x, avatar.z],
		"peak_observed_speed_mps": snappedf(peak_speed, 0.001),
		"peak_snapshot_avatar_gap_m": snappedf(peak_snapshot_avatar_gap, 0.001),
		"peak_unacknowledged_input_sequences": peak_unacknowledged_inputs,
	}


func _record(name: String, data: Dictionary) -> bool:
	var path := report_dir.path_join(name + ".json")
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return _verify(false, "open receipt " + name)
	file.store_string(JSON.stringify(data))
	file.close()
	return _verify(DirAccess.rename_absolute(temporary, path) == OK, "write receipt " + name)


func _until(predicate: Callable, detail: String, timeout_ms: int = WAIT_MS) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if predicate.call():
			return true
		if link.state == WorldConnection.State.REJECTED:
			break
		await process_frame
	return _verify(false, detail)


func _verify(result: bool, detail: String) -> bool:
	if not result:
		push_error("Multiplayer smoke: %s (state=%s tick=%d rejection=%s)" % [detail, link.state, link.server_tick, link.rejection_code])
	return result
