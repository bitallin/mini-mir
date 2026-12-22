extends SceneTree

# Normal-entry account/realm probe driven through the RealmEntry UI, the online
# world scene and public HUD controls. Modes:
#   pair     register, create character, enter, meet a peer, checkpoint, wait
#            for the harness to restart the server, verify auto-resume
#   resume   log in with an existing account after the client process restarted,
#            select the existing character, enter and verify restored state
#   visual   render the entry screen states for fixed-size evidence capture

const REALM_ENTRY := preload("res://bootstrap/realm_entry.tscn")
const WAIT_MS := 20000

var mode := "pair"
var role := "a"
var server_url := ""
var username := ""
var password := ""
var character_name := ""
var report_dir := ""
var result_path := ""
var shots_dir := ""
var expected_id := ""
var expected_name := ""
var expected_position := Vector2.INF
var errors: Array[String] = []
var notes: Dictionary = {}
var entry: RealmEntry
var world: OnlineWorld
var link: WorldConnection
var stage: Node3D
var hud: Control


func _initialize() -> void:
	await process_frame
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--mode="):
			mode = option.trim_prefix("--mode=")
		elif option.begins_with("--role="):
			role = option.trim_prefix("--role=")
		elif option.begins_with("--server-url="):
			server_url = option.trim_prefix("--server-url=")
		elif option.begins_with("--username="):
			username = option.trim_prefix("--username=")
		elif option.begins_with("--password="):
			password = option.trim_prefix("--password=")
		elif option.begins_with("--character="):
			character_name = option.trim_prefix("--character=")
		elif option.begins_with("--dir="):
			report_dir = option.trim_prefix("--dir=")
		elif option.begins_with("--result="):
			result_path = option.trim_prefix("--result=")
		elif option.begins_with("--shots-dir="):
			shots_dir = option.trim_prefix("--shots-dir=")
		elif option.begins_with("--expected-id="):
			expected_id = option.trim_prefix("--expected-id=")
		elif option.begins_with("--expected-name="):
			expected_name = option.trim_prefix("--expected-name=")
		elif option.begins_with("--expected-x="):
			expected_position.x = float(option.trim_prefix("--expected-x="))
		elif option.begins_with("--expected-z="):
			expected_position.y = float(option.trim_prefix("--expected-z="))
	if server_url.is_empty() or report_dir.is_empty():
		_fail("missing --server-url or --dir")
		_finish()
		return
	match mode:
		"pair":
			await _run_pair()
		"resume":
			await _run_resume()
		"visual":
			await _run_visual()
		_:
			_fail("unknown mode " + mode)
	_finish()


func _finish() -> void:
	if not result_path.is_empty():
		var file := FileAccess.open(result_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({
				"mode": mode, "role": role, "result": "pass" if errors.is_empty() else "fail",
				"errors": errors, "notes": notes,
			}, "  ") + "\n")
			file.close()
	if errors.is_empty():
		print("PASS realm smoke mode=%s role=%s" % [mode, role])
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


func _fail(message: String) -> void:
	errors.append(message)


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_fail(message)
	return condition


func _open_entry() -> bool:
	entry = REALM_ENTRY.instantiate() as RealmEntry
	root.add_child(entry)
	current_scene = entry
	await process_frame
	entry.server_url.text = server_url
	entry.username.text = username
	entry.password.text = password
	return true


func _wait(condition: Callable, detail: String, timeout_ms := WAIT_MS) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await process_frame
	_fail(detail)
	return false


func _enter_and_wait_world(create_character: bool) -> bool:
	if create_character:
		entry.register_button.pressed.emit()
		if not await _wait(func() -> bool: return not entry.busy and (entry.character_panel.visible or not entry.message_label.text.is_empty()),
				"registration did not finish"):
			return false
		if not entry.character_panel.visible:
			_fail("registration failed: " + entry.message_label.text)
			return false
		entry.character_name_input.text = character_name
		entry.create_button.pressed.emit()
		if not await _wait(_has_character, "character was not created: " + entry.message_label.text):
			return false
		_select_character_button(character_name)
		await process_frame
	else:
		entry.login_button.pressed.emit()
		if not await _wait(func() -> bool: return not entry.busy and (entry.character_panel.visible or not entry.message_label.text.is_empty()),
				"login did not finish"):
			return false
		if not entry.character_panel.visible:
			_fail("login failed: " + entry.message_label.text)
			return false
		if not await _wait(_characters_loaded, "existing characters did not load"):
			return false
		var target_name := expected_name if not expected_name.is_empty() else character_name
		var target_id := expected_id
		if target_id.is_empty():
			for item in entry.characters:
				if item is Dictionary and String(item.get("name", "")) == target_name:
					target_id = String(item.get("id", ""))
		var found := false
		for item in entry.characters:
			if item is Dictionary and String(item.get("id", "")) == target_id:
				found = true
		if not _check(found, "resumed account is missing its character"):
			return false
		_select_character_button(target_name)
		await process_frame
	entry.enter_button.pressed.emit()
	if not await _wait(_world_exists, "entry did not open the online world"):
		_fail("message=%s busy=%s selected=%s api=%s chars=%d" % [
			entry.message_label.text, str(entry.busy), entry.selected_character,
			entry.client.api_base, entry.characters.size()])
		return false
	world = root.get_node_or_null("OnlineWorld") as OnlineWorld
	link = world.connection
	if not await _wait(_world_ready, "world stage did not become ready", 25000):
		_fail("reject=%s state=%d" % [link.rejection_code, link.state])
		return false
	stage = world.combat_stage()
	hud = stage.hud
	return true


func _receipt(name: String) -> Dictionary:
	return {
		"role": role, "self_id": link.self_id, "character_name": link.character_name,
		"player_name": String(link.player_names.get(link.self_id, "")),
		"instance_id": link.instance_id, "instance_slot": link.instance_slot,
		"generation": link.generation, "position": [link.positions[link.self_id].x, link.positions[link.self_id].y],
		"checkpoint": link.checkpoint.duplicate(),
		"growth": _self_growth(), "hud_self_name": hud.self_name,
		"peers": _peer_receipts(),
	}


func _self_growth() -> Dictionary:
	var state: Dictionary = link.combat_players.get(link.self_id, {})
	var growth: Variant = state.get("growth", {})
	return growth if growth is Dictionary else {}


func _peer_receipts() -> Array:
	var peers: Array = []
	for id: String in link.positions:
		if id == link.self_id:
			continue
		peers.append({
			"id": id, "name": String(link.player_names.get(id, "")),
			"position": [link.positions[id].x, link.positions[id].y],
		})
	return peers



var other_id := ""
var other_name := ""
var resumed_id := ""
var resumed_name := ""


func _has_character() -> bool:
	if entry.busy:
		return false
	for item in entry.characters:
		if item is Dictionary and String(item.get("name", "")) == character_name:
			return true
	return false


func _characters_loaded() -> bool:
	return not entry.busy and not entry.characters.is_empty()


func _select_character_button(label_text: String) -> void:
	for child in entry.character_list.get_children():
		if child is Button and (label_text.is_empty() or label_text in (child as Button).text):
			var button := child as Button
			button.button_pressed = true
			button.pressed.emit()
			return
	if entry.character_list.get_child_count() > 0 and entry.character_list.get_child(0) is Button:
		var first := entry.character_list.get_child(0) as Button
		first.button_pressed = true
		first.pressed.emit()


func _world_exists() -> bool:
	return root.get_node_or_null("OnlineWorld") is OnlineWorld


func _world_ready() -> bool:
	if world == null:
		return false
	var active := world.combat_stage()
	return link != null and link.state == WorldConnection.State.ONLINE and active != null and active.online \
		and active.players.has(link.self_id) and active.hud != null and active.hud.has_self


func _pair_visible() -> bool:
	return link.positions.size() == 2 and link.player_names.get(other_id, "") == other_name \
		and stage.players.has(other_id)


func _checkpoint_settled() -> bool:
	return int(link.checkpoint.get("revision", 0)) > 0 \
		and absf(float(link.checkpoint.get("x", -999.0)) - link.positions[link.self_id].x) < 0.02 \
		and absf(float(link.checkpoint.get("z", -999.0)) - link.positions[link.self_id].y) < 0.02


func _offline() -> bool:
	return link.state != WorldConnection.State.ONLINE


func _resumed_after_restart(old_instance: String) -> bool:
	return link.state == WorldConnection.State.ONLINE and link.instance_id != old_instance \
		and link.positions.has(link.self_id)


func _peer_resumed_visible() -> bool:
	return link.positions.has(resumed_id) and link.player_names.get(resumed_id, "") == resumed_name

func _write(name: String, data: Dictionary) -> void:
	var target := report_dir.path_join(name + ".json")
	var temporary := target + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		_fail("cannot write receipt " + name)
		return
	file.store_string(JSON.stringify(data, "  ") + "\n")
	file.close()
	DirAccess.rename_absolute(temporary, target)


func _exists(name: String) -> bool:
	return FileAccess.file_exists(report_dir.path_join(name + ".json"))


func _read(name: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(report_dir.path_join(name + ".json")))
	return parsed if parsed is Dictionary else {}


func _wait_file(name: String, timeout_ms := 25000) -> bool:
	return await _wait(func() -> bool: return _exists(name), "timed out waiting for " + name, timeout_ms)


func _run_pair() -> bool:
	if not await _open_entry():
		return false
	if not await _enter_and_wait_world(true):
		return false
	_check(link.self_id != "" and link.character_name == character_name, "welcome character identity mismatch")
	_check(String(link.player_names.get(link.self_id, "")) == character_name, "self name missing from snapshot")
	_check(hud.self_name == character_name, "HUD did not show the character name")
	var growth := _self_growth()
	_check(int(growth.get("level", 0)) == 1 and String(growth.get("equipped", "")) == "starter",
		"starter growth missing from account welcome")
	notes["joined"] = _receipt("joined")
	_write(role + "-joined", notes["joined"])

	var other := "b" if role == "a" else "a"
	if not await _wait_file(other + "-joined"):
		return false
	var other_joined := _read(other + "-joined")
	other_id = str(other_joined.get("self_id", ""))
	other_name = str(other_joined.get("character_name", ""))
	if not await _wait(_pair_visible, "two named players did not become visible"):
		return false
	var remote_seen := false
	for view in stage._remote_views():
		if String(view.get("name", "")) == other_name:
			remote_seen = true
	_check(remote_seen, "remote HUD view did not use the character name")
	notes["pair"] = _receipt("pair")
	_write(role + "-pair", notes["pair"])

	var start: Vector2 = link.positions[link.self_id]
	Input.action_press("move_right")
	var moved := await _wait(func() -> bool: return _self_x() > start.x + 0.9, "character did not move east", 8000)
	Input.action_release("move_right")
	if not moved:
		return false
	if not await _wait(_checkpoint_settled, "settled position was not checkpointed", 8000):
		return false
	notes["moved"] = _receipt("moved")
	_write(role + "-moved", notes["moved"])

	# Wait for the harness to terminate the server and restart it against the
	# same database; the client must obtain a new ticket and resume its character.
	var old_instance := link.instance_id
	if not await _wait(_offline, "client did not notice server restart", 20000):
		return false
	if not await _wait(_resumed_after_restart.bind(old_instance), "client did not resume after server restart", 30000):
		_fail("reconnect reject=%s state=%d" % [link.rejection_code, link.state])
		return false
	stage = world.combat_stage()
	hud = stage.hud
	_check(link.self_id == str(notes["moved"]["self_id"]), "character ID changed across server restart")
	_check(link.character_name == character_name, "character name changed across server restart")
	var saved: Array = notes["moved"]["position"]
	var restored: Vector2 = link.positions[link.self_id]
	_check(restored.distance_to(Vector2(float(saved[0]), float(saved[1]))) < 0.15,
		"restored position diverged from checkpoint: %s vs %s" % [restored, saved])
	notes["restored"] = _receipt("restored")
	_write(role + "-restored", notes["restored"])

	if role == "b":
		if not await _wait_file("resume-done", 30000):
			return false
		# The restarted client process logs in with the same account and returns
		# to the same character, which B can observe by name and ID.
		var resumed := _read("resume-done")
		resumed_id = str(resumed.get("self_id", ""))
		resumed_name = str(resumed.get("character_name", ""))
		if not await _wait(_peer_resumed_visible, "restarted client character did not reappear for peer", 15000):
			return false
		notes["seen_resumed"] = _receipt("seen_resumed")
		_write("b-seen-resume", notes["seen_resumed"])
	return true


func _run_resume() -> bool:
	if not await _open_entry():
		return false
	if not await _enter_and_wait_world(false):
		return false
	_check(link.self_id == expected_id, "resumed character ID changed: %s vs %s" % [link.self_id, expected_id])
	if not expected_name.is_empty():
		_check(link.character_name == expected_name, "resumed character name changed")
		_check(String(link.player_names.get(link.self_id, "")) == expected_name, "self name missing after resume")
	var pos: Vector2 = link.positions[link.self_id]
	if expected_position.is_finite():
		_check(pos.distance_to(expected_position) < 0.15,
			"resumed position was not restored: %s vs %s" % [pos, expected_position])
	notes["resumed"] = _receipt("resumed")
	_write("resume-done", notes["resumed"])
	return true


func _run_visual() -> bool:
	if shots_dir.is_empty():
		_fail("visual mode requires --shots-dir")
		return false
	DirAccess.make_dir_recursive_absolute(shots_dir)
	await _open_entry()
	await create_timer(0.2).timeout
	await _capture("01_realm_login")
	if not username.is_empty():
		entry.username.text = username
		entry.password.text = password
		entry.register_button.pressed.emit()
		await _wait(func() -> bool: return entry.character_panel.visible and not entry.busy, "visual registration failed")
		entry.character_name_input.text = character_name
		entry.create_button.pressed.emit()
		await _wait(_has_character, "visual character creation failed")
		await create_timer(0.15).timeout
		await _capture("02_realm_characters")
	return true


func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null:
		_fail("could not capture " + name)
		return
	var path := shots_dir.path_join(name + ".png")
	if image.save_png(path) != OK:
		_fail("could not save " + path)
		return
	notes.set("shot_" + name, path)


func _self_x() -> float:
	if not link.positions.has(link.self_id):
		return -999.0
	return link.positions[link.self_id].x
