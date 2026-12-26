extends SceneTree

# Scoped to this client process. Only the visual catalog changes, never the Go bundle.
const WORLD = preload("res://world/online_world.tscn")
const DB = preload("library.gd")
const STUDIO = preload("studio.gd")
var db := DB.new()
var world: OnlineWorld


func _initialize() -> void:
	await process_frame
	if not db.open():
		quit(1)
		return
	var look: Dictionary = db.looks[0]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--look="):
			var value: Variant = JSON.parse_string(arg.trim_prefix("--look="))
			if not db.valid(value):
				quit(1)
				return
			look = value
	world = WORLD.instantiate()
	root.add_child(world)
	var entries: Dictionary = world._assets_catalog.assets
	entries["asset.waywatcher"] = db.entries[look.actor].duplicate(true)
	if look.weapon:
		entries["asset.moss_iron_spear"] = db.entries[look.weapon]
	if db.rows[look.monster].has("base"):
		entries[db.rows[look.monster].base] = db.entries[look.monster]
	var limit := Time.get_ticks_msec()+20000
	while world.combat_stage()==null or not world.combat_stage().players.has(world.connection.self_id):
		if Time.get_ticks_msec()>limit:
			push_error("Go trial failed to join")
			quit(1)
			return
		await process_frame
	var stage = world.combat_stage()
	var hero = stage.players[world.connection.self_id].actor
	STUDIO.paint(hero,int(look.finish))
	if look.sound and db.rows[look.sound].kind == "音效":
		for player in stage.audio._voices.hit:
			player.stream = load(db.rows[look.sound].path)
	root.title = "烬月边关    /    本地 Go 试装    /    "+look.name
	if "--check" in OS.get_cmdline_user_args():
		var start := world.connection.server_tick
		world.connection.request_auto(true)
		var swings := 0
		var hits := 0
		limit = Time.get_ticks_msec()+35000
		while Time.get_ticks_msec()<limit:
			await process_frame
			for event in stage._debug_events:
				if event.get("source") == world.connection.self_id:
					if event.kind in ["swing","skill_swing"]:
						swings += 1
					if event.kind == "hit":
						hits += 1
			if hits and swings:
				break
		await RenderingServer.frame_post_draw
		var path := db.folder+"online.png"
		var ok := root.get_texture().get_image().save_png(path)==OK
		ok = ok and hits>0 and swings>0 and world.connection.server_tick>start
		ok = ok and hero._weapon_model.scene_file_path==db.entries[look.weapon].model
		print("Go review ",ok," ticks ",start,"..",world.connection.server_tick," weapon ",hero._weapon_model.scene_file_path)
		quit(0 if ok else 1)
