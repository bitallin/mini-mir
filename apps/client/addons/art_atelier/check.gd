extends SceneTree

var ui
var failed := false

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func capture(label: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(ui.db.folder+label+".png")==OK,"capture "+label)


func _initialize() -> void:
	await process_frame
	ui = load("res://addons/art_atelier/workbench.tscn").instantiate()
	root.add_child(ui)
	if not "--test" in OS.get_cmdline_user_args() or not ui.selected:
		quit(1)
		return
	ui._play()
	ui._seek(0.12,false)
	await capture("workbench")
	var form = ui.intake
	form.open()
	form._submit()
	check(not form.worker.is_started(),"reject incomplete source")
	var values := {"source":ui.db.repo.path_join("production/art/atelier/paving.png"),
		"evidence":ui.db.repo.path_join("production/art/atelier/SOURCE.json"),
		"id":"source.test_stone","name":"石板 · 临时校验","author":"Mini Legend",
		"url":"https://example.org/fixture","license":"review-only","usage":"仅供校验","tags":"石 地表"}
	for key in values:
		form.fields[key].text = values[key]
	form._submit()
	while form.worker.is_started():
		await process_frame
	check(form.result.text=="校验通过" and form.dry_run,"intake dry run: "+form.result.text)
	await capture("intake")
	form.hide()
	check(ui.db.search("角色","CC0",false).size()==2,"license search")
	ui._step(1)
	check(is_equal_approx(ui.clock,0.12+1.0/30.0),"frame step")
	ui.note.text = "回访"
	ui._mark(true)
	ui._save()
	var initial: Dictionary = ui.look.duplicate(true)
	ui.db.refresh()
	check(ui.db.search("角色","回访",true)==[initial.actor],"persist marks")
	ui._pin()
	ui.load_look(ui.db.looks[1])
	ui._seek(0.35,false)
	check(ui.compare.visible and ui.compare.actor.weapon_asset == initial.weapon,"comparison")
	await capture("compare")
	ui._restore(1)
	check(ui.look == initial,"history restore")
	ui.compare_toggle.button_pressed = false
	ui.kind.select(2)
	ui._filter()
	for i in 3:
		ui.load_look(ui.db.looks[i])
		ui._seek(0.1,false)
		await capture("look%d"%i)
	ui.select_asset("candidate.vigil_halberd")
	ui._isolate()
	check(ui.view.actor.asset_id=="candidate.vigil_halberd","solo weapon")
	await capture("halberd")
	ui.view.zoom = 0.63
	ui._save()
	ui.load_look(ui.db.looks[1])
	ui._restore(1)
	check(ui.solo == "candidate.vigil_halberd" and is_equal_approx(ui.view.zoom,0.63),"solo framing restore")
	ui._reset()
	ui.select_asset("candidate.cinder_wolf")
	ui._pin()
	ui.select_asset("asset.ash_hound")
	check(ui.compare.visible and ui.compare.actor.asset_id == "candidate.cinder_wolf","solo A/B")
	await capture("beasts")
	ui.compare_toggle.button_pressed = false
	ui.select_asset("asset.gear_ember_plate")
	ui.select_asset("asset.gear_moon_plate")
	check(not "asset.gear_ember_plate" in ui.look.gear,"slot replacement")
	for key in ["asset.ash_hound","asset.magma_colossus","rig.waywatcher","clip.ash_hound.attack","part.embermoon_city.pine","map.embermoon_city","icon.items.moss_iron_spear","candidate.paving","skill.flame_wheel","sfx.hit"]:
		if ui.db.rows.has(key):
			ui.select_asset(key)
			await process_frame
			if key in ["asset.magma_colossus","map.embermoon_city","icon.items.moss_iron_spear"]:
				await capture(key)
	ui.select_asset("icon.items.moss_iron_spear")
	ui._use_icon()
	check(ui.db.valid(ui.look) and ui.look.icon==ui.selected,"icon override")
	ui._resize_image(2)
	check(ui.image_view.texture.get_width()==24,"native pixel test")
	ui._compose()
	ui.kind.select(0)
	ui._filter()
	check(ui.gallery.item_count==ui.db.rows.size(),"browse complete catalog")
	ui.query.text = "巡夜"
	ui._filter()
	check(ui.gallery.item_count>=3,"tag search")
	ui.query.text = ""
	ui.kind.select(2)
	ui._filter()
	var malformed: Dictionary = ui.look.duplicate(true)
	malformed.weapon = "asset.ash_hound"
	check(not ui.db.valid(malformed),"invalid profile")
	root.size = Vector2i(1080,680)
	await capture("compact")
	check(ui.panels.get_combined_minimum_size().x <= root.size.x,"panel overflow")
	print("Art workbench test ", "FAILED" if failed else "PASS")
	quit(1 if failed else 0)
