extends SceneTree

const STUDIO = preload("studio.gd")

func _initialize() -> void:
	await process_frame
	var folder := ProjectSettings.globalize_path("res://").path_join("../../build/atelier/")
	DirAccess.make_dir_recursive_absolute(folder+"thumbs")
	var library: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder+"library.json"))
	var entries: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://generated/assets.json")).assets
	entries.merge(library.additions)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	var view := STUDIO.new()
	root.add_child(view)
	view.size = Vector2(156,156)
	var count := 0
	for row: Dictionary in library.rows.values():
		if not row.path.ends_with(".glb") or row.has("owner"):
			continue
		var file: String = folder+"thumbs/"+row.sha+".png"
		if FileAccess.file_exists(file) and not "--force" in OS.get_cmdline_user_args():
			continue
		view.pitch = 0.97 if row.kind == "地图" else 0.19
		view.yaw = -1.25 if row.kind == "武器" else -0.48
		var look: Dictionary = library.looks[0].duplicate()
		look.finish = 0
		view.setup(look,library.rows,entries,row.id)
		await process_frame
		await RenderingServer.frame_post_draw
		if view.viewport.get_texture().get_image().save_png(file) != OK:
			quit(1)
			return
		count += 1
	print("Rendered ",count," asset thumbnails")
	quit()
