extends SceneTree

const WORLD := preload("res://world/online_world.tscn")
const WAIT_MS := 15000

var world: OnlineWorld
var link: WorldConnection
var report_dir: String


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var role_index := args.find("--probe-role")
	var path_index := args.find("--probe-dir")
	if role_index < 0 or path_index < 0 or role_index + 1 >= args.size() or path_index + 1 >= args.size():
		quit(1)
		return
	report_dir = args[path_index + 1]
	world = WORLD.instantiate() as OnlineWorld
	root.add_child(world)
	link = world.connection
	var success := false
	if args[role_index + 1] == "mover":
		success = await _mover()
	elif args[role_index + 1] == "observer":
		success = await _observer()
	quit(0 if success else 1)


func _mover() -> bool:
	if not await _until(func() -> bool: return _two_visible(), "mover sees both characters"):
		return false
	var id := link.self_id
	var instance := link.instance_id
	var edge := link.bounds.x / 2.0
	Input.action_press("move_right")
	if not await _until(func() -> bool: return _at_x(id, edge), "mover reaches boundary"):
		Input.action_release("move_right")
		return false
	Input.action_release("move_right")
	if not await _until(func() -> bool: return _saved_at(edge), "boundary position committed"):
		return false
	if not _record("mover-saved", _receipt(id)):
		return false
	if not await _until(func() -> bool: return _exists("begin-unsaved"), "harness permits unsaved movement"):
		return false

	Input.action_press("move_left")
	if not await _until(func() -> bool: return _at_most_x(id, edge - 0.4), "mover advances past last checkpoint"):
		Input.action_release("move_left")
		return false
	if not _verify(_saved_at(edge), "last committed checkpoint is still at boundary"):
		return false
	if not _record("mover-unsaved", _receipt(id)):
		return false
	if not await _until(func() -> bool: return link.state != WorldConnection.State.ONLINE, "mover detects killed server"):
		Input.action_release("move_left")
		return false
	Input.action_release("move_left")
	if not _record("mover-down", {"id": id}):
		return false
	if not await _until(func() -> bool: return _two_visible() and link.instance_id != instance, "mover reconnects to new instance"):
		return false
	if not _verify(link.self_id == id and _at_x(id, edge) and _saved_at(edge), "mover restored ID and last committed position"):
		return false
	if not _record("mover-restored", _receipt(id)):
		return false
	if not await _until(func() -> bool: return _exists("observer-restored"), "observer confirms restored character"):
		return false
	Input.action_press("move_left")
	var moved := await _until(func() -> bool: return _at_most_x(id, edge - 0.8), "mover moves after restart")
	Input.action_release("move_left")
	if not moved or not _record("mover-done", _receipt(id)):
		return false
	return await _until(func() -> bool: return _exists("observer-done"), "observer confirms new movement")


func _observer() -> bool:
	if not await _until(func() -> bool: return _two_visible(), "observer sees both characters"):
		return false
	var id := link.self_id
	var instance := link.instance_id
	var own: Vector2 = link.positions[id]
	if not await _until(func() -> bool: return _exists("mover-saved"), "mover checkpoint recorded"):
		return false
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(report_dir.path_join("mover-saved.json")))
	var mover := str(saved["id"])
	var edge := float(saved["position"][0])
	if not await _until(func() -> bool: return _at_x(mover, edge), "observer sees committed boundary"):
		return false
	if not _record("observer-saved", _receipt(mover)):
		return false
	if not await _until(func() -> bool: return link.state != WorldConnection.State.ONLINE, "observer detects killed server"):
		return false
	if not _record("observer-down", {"id": id}):
		return false
	if not await _until(func() -> bool: return _two_visible() and link.instance_id != instance, "observer reconnects to new instance"):
		return false
	if not _verify(link.self_id == id and link.positions[id].is_equal_approx(own), "observer restored its own character and position"):
		return false
	if not await _until(func() -> bool: return _at_x(mover, edge), "observer sees restored mover"):
		return false
	if not _record("observer-restored", _receipt(mover)):
		return false
	if not await _until(func() -> bool: return _at_most_x(mover, edge - 0.7), "observer sees movement after restart"):
		return false
	return _record("observer-done", _receipt(mover))


func _two_visible() -> bool:
	if link.state != WorldConnection.State.ONLINE or link.positions.size() != 2:
		return false
	for id: String in link.positions:
		if not world.avatar_position(id).is_finite():
			return false
	return true


func _saved_at(x: float) -> bool:
	return not link.checkpoint.is_empty() and int(link.checkpoint.get("revision", 0)) > 0 and absf(float(link.checkpoint.get("x", INF)) - x) < 0.001


func _at_x(id: String, x: float) -> bool:
	return link.positions.has(id) and absf(link.positions[id].x - x) < 0.001


func _at_most_x(id: String, x: float) -> bool:
	return link.positions.has(id) and link.positions[id].x <= x


func _receipt(id: String) -> Dictionary:
	var point: Vector2 = link.positions[id]
	return {
		"id": id,
		"self_id": link.self_id,
		"instance_id": link.instance_id,
		"position": [point.x, point.y],
		"checkpoint": link.checkpoint.duplicate(),
		"tick": link.server_tick,
	}


func _record(name: String, data: Dictionary) -> bool:
	var target := report_dir.path_join(name + ".json")
	var temporary := target + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return _verify(false, "open receipt " + name)
	file.store_string(JSON.stringify(data))
	file.close()
	return _verify(DirAccess.rename_absolute(temporary, target) == OK, "write receipt " + name)


func _exists(name: String) -> bool:
	return FileAccess.file_exists(report_dir.path_join(name + ".json"))


func _until(predicate: Callable, detail: String) -> bool:
	var deadline := Time.get_ticks_msec() + WAIT_MS
	while Time.get_ticks_msec() < deadline:
		if predicate.call():
			return true
		if link.state == WorldConnection.State.REJECTED:
			break
		await process_frame
	return _verify(false, detail)


func _verify(result: bool, detail: String) -> bool:
	if not result:
		push_error("Persistence smoke: %s (state=%s rejection=%s checkpoint=%s)" % [detail, link.state, link.rejection_code, link.checkpoint])
	return result
