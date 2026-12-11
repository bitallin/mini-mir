extends SceneTree


func _initialize() -> void:
	await process_frame
	var valid := ["wss://example.com/world", "ws://127.0.0.1:8080/world", "ws://[::1]:8080/world"]
	var invalid := ["", "https://example.com/world", "ws://", "ws://user@host/world", "ws://host:0/world", "ws://host:65536/world", "ws://host/path with spaces"]
	for value: String in valid:
		if not MobileEntry.valid_url(value):
			push_error("Valid server address rejected: " + value)
			quit(1)
			return
	for value: String in invalid:
		if MobileEntry.valid_url(value):
			push_error("Invalid server address accepted: " + value)
			quit(1)
			return
	var entry := (load("res://bootstrap/mobile_entry.tscn") as PackedScene).instantiate() as MobileEntry
	root.add_child(entry)
	entry.address.text = "https://example.com"
	(entry.get_node("Panel/Connect") as Button).pressed.emit()
	if entry.is_queued_for_deletion() or entry.message.text.is_empty():
		push_error("Invalid address did not keep the entry open with an error")
		quit(1)
		return
	entry.address.text = "ws://127.0.0.1:1/world"
	(entry.get_node("Panel/Connect") as Button).pressed.emit()
	var world := current_scene as OnlineWorld
	if world == null or world.endpoint_override != "ws://127.0.0.1:1/world":
		push_error("Valid address was not passed to the online world")
		quit(1)
		return
	world.change_server.pressed.emit()
	await process_frame
	await process_frame
	if not current_scene is MobileEntry:
		push_error("Change server did not return to the entry page")
		quit(1)
		return
	print("PASS mobile entry validation, connection and return")
	quit()
