extends SceneTree


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or args.size() > 2 or (args.size() == 2 and args[1] != "--entry"):
		push_error("Provide an output PNG path and optionally --entry")
		quit(1)
		return
	if args.size() == 2:
		root.add_child((load("res://bootstrap/mobile_entry.tscn") as PackedScene).instantiate())
	else:
		var world: OnlineWorld = (load("res://world/online_world.tscn") as PackedScene).instantiate() as OnlineWorld
		root.add_child(world)
		# This technical preview forces the mobile control on desktop without a server.
		world.touch_move.visible = true
		world.change_server.visible = true
	await create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.save_png(args[0]) != OK:
		push_error("Could not save touch preview")
		quit(1)
		return
	print("Saved %s (%s)" % [args[0], image.get_size()])
	quit()
