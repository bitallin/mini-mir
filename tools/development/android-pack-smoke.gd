extends SceneTree


func _initialize() -> void:
	await process_frame
	var maps: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://generated/maps.json"))
	if not maps is Dictionary or not maps.has("content_version"):
		push_error("Missing or invalid packed map")
		quit(1)
		return
	if ResourceLoader.exists("res://tests/touch_move_smoke.gd"):
		push_error("Test scripts must not be included in the Android pack")
		quit(1)
		return
	for path in ["res://addons/art_atelier/workbench.tscn", "res://addons/art_atelier/generated/vigil_halberd.glb"]:
		if ResourceLoader.exists(path):
			push_error("Art review asset leaked into Android pack: " + path)
			quit(1)
			return
	var packed := load("res://bootstrap/mobile_entry.tscn") as PackedScene
	if packed == null:
		push_error("Missing packed mobile entry")
		quit(1)
		return
	var entry := packed.instantiate()
	root.add_child(entry)
	entry.address.text = "ws://127.0.0.1:1/world"
	entry.get_node("Panel/Connect").emit_signal("pressed")
	if current_scene == null or current_scene.name != "OnlineWorld":
		push_error("Packed mobile entry could not open the world")
		quit(1)
		return
	print("PASS packed map and mobile entry to online world")
	quit(0)
