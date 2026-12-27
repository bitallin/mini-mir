extends "res://tests/camera_bench.gd"

# This SceneTree is a local visual rehearsal. It never opens a network connection.
const STUDIO = preload("studio.gd")
const DB = preload("library.gd")
const PAVING = preload("paving.gdshader")
var db := DB.new()
var look: Dictionary
var panel := ""
var capture_run := false
var recording := false
var paving_material := ShaderMaterial.new()
var floors := []
var kit := Node3D.new()
var ready_to_play := false
var attack_left := 0.0
var strike_at := -1.0
var home_pos: Vector2
var sound := AudioStreamPlayer.new()
var sound_on_impact := false
var trial_target := "monster.0"


class TrialLink extends PreviewLink:
	var strike: Callable
	func request_attack() -> void:
		strike.call()


func _new_preview_link() -> PreviewLink:
	var value := TrialLink.new()
	value.strike = _swing
	return value


func _initialize() -> void:
	await process_frame
	if not db.open():
		push_error("make art-prepare required")
		quit(1)
		return
	look = db.looks[0].duplicate(true)
	units = 3
	for arg in OS.get_cmdline_user_args():
		var value := arg.substr(arg.find("=")+1)
		if arg.begins_with("--look="):
			var parsed: Variant = JSON.parse_string(value)
			if not db.valid(parsed):
				push_error("Invalid review configuration")
				quit(1)
				return
			look = parsed
		elif arg.begins_with("--preset="):
			look = db.looks[clampi(int(value),0,db.looks.size()-1)].duplicate(true)
		elif arg.begins_with("--units="):
			units = clampi(int(value),3,100)
		elif arg.begins_with("--panel="):
			panel = value
		elif arg.begins_with("--quality="):
			quality = value
		elif arg.begins_with("--out="):
			shots_dir = value
			capture_run = true
		elif arg == "--record":
			recording = true
	root.title = "烬月试场    WASD 移动   空格出招   G 地面   V 特效   B 行囊   Esc 退出"
	map_id = look.map
	bundle = DB.read(MAPS)
	catalog = {"assets":db.entries}
	# Resolve a review weapon through its base item. The item ID and all combat data stay intact.
	if look.weapon and db.rows[look.weapon].has("base"):
		var region: Dictionary = bundle.growth.get(map_id,bundle.growth[MAP_ID])
		for item in region.items.values():
			if item.get("asset") == db.rows[look.weapon].base:
				item.asset = look.weapon
				item.display_name = db.rows[look.weapon].name
	sampler = FrameSampler.new()
	root.add_child(sampler)
	root.add_child(sound)
	if look.sound:
		sound.stream = load(db.rows[look.sound].path)
		sound.volume_db = -8
	# Add the selected opponent to the benchmark's template set without modifying the bundle on disk.
	var template: String = db.rows[look.monster].template
	for area in bundle.combat.values():
		if area.monsters.has(template):
			var target_def: Dictionary = area.monsters[template].duplicate(true)
			target_def.asset = look.monster
			target_def.display_name = db.rows[look.monster].name
			bundle.combat[COMBAT_MAP].monsters[template] = target_def
			break
	if map_id != MAP_ID:
		for anchor in bundle.maps[map_id].layout.anchors:
			if anchor.role == "junction":
				hero_override = Vector2(anchor.position_xz[0],anchor.position_xz[1])
				break
	await _build_stage(units)
	home_pos = link.positions[SELF_ID]
	# Replace the local skill voice instead of layering two skill sounds on one contact.
	var cue := String(preload("res://combat/combat_skill_fx.gd").visual(look.fx).get("impact_sfx","")) if look.fx else ""
	var pool: Array = stage.audio._voices.get(cue,[])
	sound_on_impact = pool.is_empty()
	for voice in pool:
		if sound.stream:
			voice.stream = sound.stream
		else:
			voice.stream = AudioStreamWAV.new()
	if not link.monsters.has(trial_target):
		_fail("missing target")
		_finish()
		return
	# Disable account/inventory mutations, keep local UI exploration, zoom and attacks.
	for sig in hud.get_signal_list():
		var key := String(sig.name)
		if not key.ends_with("_requested") or key == "zoom_requested":
			continue
		for connection in hud.get_signal_connection_list(key):
			if connection.callable.get_object() == stage:
				hud.disconnect(key,connection.callable)
	hud.skill_requested.connect(func(_id): _swing())
	STUDIO.paint(stage.players[SELF_ID].actor,int(look.finish))
	_prepare_floor()
	_apply_floor()
	await _settle(6)
	if units < 30:
		# Keep labels off the target in the close combat review.
		link.drops["drop.epic"].x = home_pos.x+4.6
		link.drops["drop.epic"].z = home_pos.y+3.0
		stage._apply_snapshot(false)
	if look.has("icon"):
		var applied: Dictionary = link.combat_players[SELF_ID].growth.appearance
		if applied.has("weapon"):
			hud._bag.UI._item_icons[applied.weapon.trim_prefix("item.")] = db.texture(db.rows[look.icon])
	root.window_input.connect(_input)
	ready_to_play = true
	if panel:
		_panel(panel)
	if "--controls" in OS.get_cmdline_user_args():
		await _test_controls()
	if recording:
		for i in 90:
			if i in [2,35,68]:
				_swing()
			await process_frame
		# Movie Maker mixes on frame boundaries. Drain playback before teardown.
		for player in stage.audio._all_players():
			player.stop()
		sound.stop()
		await _settle(5)
		quit()
	elif capture_run:
		await _report()


func _add_monster(id: String, template: String, point: Vector2, warning: int, state: String, hp: int) -> void:
	if id == trial_target:
		template = db.rows[look.monster].template
		var separation := 2.45 if db.rows[look.monster].kind == "首领" else 1.70
		point = link.positions[SELF_ID] + Vector2(separation,-1.0)
	super._add_monster(id,template,point,warning,state,hp)


func _fit_point(point: Vector2) -> Vector2:
	# Keep the spiral around this map's anchor, independent of the city benchmark bounds.
	return point


func _self_state() -> Dictionary:
	var state := super._self_state()
	var growth: Dictionary = state.growth
	growth.body = "female" if look.actor.ends_with("female") else "male"
	growth.appearance = {}
	growth.bag = []
	growth.equipment = {}
	growth.quickbar = [look.fx,"","",""]
	growth.skills[look.fx] = 1
	var items: Dictionary = bundle.growth.get(map_id,bundle.growth[MAP_ID]).items
	for key in [look.weapon]+look.gear:
		for id in items:
			if key and items[id].get("asset") == key:
				var slot: String = items[id].slot
				growth.appearance[slot] = id
				growth.equipment[slot] = slot
				growth.bag.append({"id":slot,"item":id,"count":1})
				break
	growth.equipped = "weapon" if look.weapon else ""
	if panel == "ui.hud":
		growth.consumable_bar = []
		for id in items:
			if items[id].get("kind") != "consumable" or not items[id].has("use"):
				continue
			growth.bag.append({"id":"review."+id,"item":id,"count":8})
			growth.consumable_bar.append(id)
			if growth.consumable_bar.size() == 6: break
		while growth.consumable_bar.size() < 6: growth.consumable_bar.append("")
	# Exercise real catalog icons in the local panel review only.
	if panel in ["ui.combat_bag","ui.character_panel"]:
		for id in items:
			if id not in growth.appearance.values():
				growth.bag.append({"id":"review."+id,"item":id,"count":1})
	return state


func _prepare_floor() -> void:
	var img := db.texture(db.rows["candidate.paving"]).get_image()
	img.resize(1024,1024,Image.INTERPOLATE_LANCZOS)
	img.generate_mipmaps()
	paving_material.shader = PAVING
	paving_material.set_shader_parameter("origin",home_pos)
	paving_material.set_shader_parameter("stone",ImageTexture.create_from_image(img))
	paving_material.set_shader_parameter("palette",stage._palette_color("paving"))
	for mesh: MeshInstance3D in stage.map_root.find_children("*","MeshInstance3D",true,false):
		for i in mesh.mesh.get_surface_count():
			var mat := mesh.mesh.surface_get_material(i)
			if mat and mat.resource_name in ["Paving","Ground","Road"]:
				floors.append([mesh,i,mesh.get_active_material(i)])


	stage.add_child(kit)
	var cache := {}
	for pos in [Vector2(-6.5,-0.5),Vector2(1.9,-6.4),Vector2(5.8,1.7),Vector2(-2.8,6.0)]:
		var pillar = preload("res://combat/combat_actor.gd").new()
		kit.add_child(pillar)
		pillar.build(db.entries,"candidate.vigil_spire",stage.low,cache)
		pillar.position = Vector3(home_pos.x+pos.x,0.0,home_pos.y+pos.y)
		pillar.rotation.y = 0.62
		pillar.scale = Vector3.ONE*0.87
		for node in pillar.model.find_children("*","MeshInstance3D",true,false):
			var gold = node.get_active_material(1).duplicate()
			gold.emission_enabled = true
			gold.emission = Color("ff690f")
			gold.emission_energy_multiplier = 0.22
			node.set_surface_override_material(1,gold)
		if not stage.low:
			var fire := OmniLight3D.new()
			pillar.add_child(fire)
			fire.position.y = 2.9
			fire.light_color = Color("ff9340")
			fire.light_energy = 3.4
			fire.omni_range = 4.2


func _apply_floor() -> void:
	kit.visible = look.floor
	for item in floors:
		item[0].set_surface_override_material(item[1],paving_material if look.floor else item[2])


func _panel(key: String) -> void:
	if key in ["ui.combat_bag","ui.character_panel"]:
		hud._toggle_bag("basic" if key == "ui.character_panel" else "bag")
	elif key=="ui.map_panel":
		hud._toggle_map()


func _swing() -> void:
	if not ready_to_play or attack_left>0 or hud.input_blocked():
		return
	var hero = stage.players[SELF_ID].actor
	var origin: Vector3 = hero.position
	var target: Vector3 = stage.monsters[trial_target].actor.position
	var aim := Vector2(target.x-origin.x,target.z-origin.z).normalized()
	if look.fx:
		stage._on_skill_swing(SELF_ID,trial_target,origin,aim,120,look.fx)
	else:
		stage._on_swing(SELF_ID,trial_target,origin,aim)
	hero.snap_facing(aim)
	hero.play_oneshot(look.action)
	attack_left = maxf(0.5,hero.action_length(look.action))
	strike_at = float(db.rows.get(look.fx,{}).get("params",{}).get("impact_ticks",4))*0.05


func _process(delta: float) -> bool:
	if not ready_to_play:
		return false
	attack_left -= delta
	if strike_at >= 0:
		strike_at -= delta
		if strike_at <= 0:
			strike_at = -1
			var target: Vector3 = stage.monsters[trial_target].actor.position
			if stage.players[SELF_ID].actor.position.distance_to(target)<3.3:
				stage._on_hit(SELF_ID,trial_target,87,target,true,look.fx)
			if sound.stream and sound_on_impact:
				sound.play()
	if link.move_intent.length_squared()>0.0001:
		var p: Vector2 = link.positions[SELF_ID] + link.move_intent * minf(delta,0.1)*4.0
		link.positions[SELF_ID] = home_pos+(p-home_pos).limit_length(9.0)
		stage._apply_snapshot(false)
	if link.attack_held or Input.is_key_pressed(KEY_SPACE):
		_swing()
	return false


func _input(event: InputEvent) -> void:
	if not ready_to_play or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE: quit()
		KEY_G:
			look.floor = not look.floor
			_apply_floor()
		KEY_V: stage.set_combat_vfx_enabled(not stage.vfx_enabled)
		KEY_B: hud._toggle_bag()
		KEY_SPACE: _swing()


func _test_controls() -> void:
	var before: bool = look.floor
	for key in [KEY_G,KEY_G,KEY_V,KEY_V,KEY_B,KEY_B]:
		var press := InputEventKey.new()
		press.keycode = key
		press.pressed = true
		Input.parse_input_event(press)
		await _settle(2)
		if key == KEY_G:
			if before == look.floor:
				_fail("floor key")
			before = look.floor
		press.pressed = false
		Input.parse_input_event(press)
		await process_frame
	if hud.bag_open() or not stage.vfx_enabled:
		_fail("toggle restoration")
	Input.action_press("move_right")
	await _settle(4)
	Input.action_release("move_right")
	await _settle(2)
	if home_pos.distance_to(link.positions[SELF_ID]) < 0.01:
		_fail("no input movement")
	link.positions[SELF_ID] = home_pos
	stage._apply_snapshot(false)
	await _settle(5)


func _report() -> void:
	DirAccess.make_dir_recursive_absolute(shots_dir)
	result_path = shots_dir.path_join("result.json")
	mode = "atelier"
	if stage.players[SELF_ID].actor.weapon_asset != look.weapon:
		_fail("weapon mismatch")
	if stage.monsters[trial_target].actor.asset_id != look.monster:
		_fail("monster mismatch")
	if units != stage.players.size()+stage.monsters.size():
		_fail("unexpected crowd size")
	if panel in ["ui.combat_bag","ui.character_panel"] and not hud.bag_open():
		_fail("panel did not open")
	if panel == "ui.map_panel" and not hud.map_open():
		_fail("map did not open")
	notes["look"] = look.duplicate(true)
	notes["floor_surfaces"] = floors.size()
	notes["source"] = "CombatStage / local rehearsal"
	await _sample_and_capture("field")
	if panel=="ui.hud":
		hud.moon.show_page(hud,"菜单")
		await _settle(3)
		await _capture("menu")
		hud.moon.show_page(hud,"")
		hud.party_tab = true
		hud.party = [{"id":SELF_ID,"name":hud.self_name,"hp":226,"max_hp":240}]
		for member in hud.remote_views:
			hud.party.append(member)
			if hud.party.size()==4: break
		await _settle(3)
		await _capture("party")
	if panel=="ui.character_panel":
		for i in range(1,4):
			hud._bag.handle_tap(hud._bag.layout_rects().main_tabs[i].get_center())
			await _settle(4)
			await _capture(["basic","special","fashion","attributes"][i])
	if not panel:
		_swing()
		while strike_at >= 0:
			await process_frame
		await _capture("strike")
		look.floor = not look.floor
		_apply_floor()
		await _settle(10)
		await _capture("alternate")
	_finish()
