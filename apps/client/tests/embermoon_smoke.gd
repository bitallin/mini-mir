extends SceneTree

const Bag = preload("res://combat/combat_bag.gd")
var sent: Array[String] = []
var tracked: Array[String] = []
var failed := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func run() -> void:
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://generated/maps.json"))
	var g: Dictionary = catalog.growth["map.embermoon_city"]
	var bag := Bag.new()
	root.add_child(bag)
	bag.configure(g.items, g.bag_capacity, g.slots, g.affixes, g.affix_counts, g)
	bag.exchange_requested.connect(func(id: String) -> void: sent.append(id))
	bag.hunt_target_requested.connect(func(id: String) -> void: tracked.append(id))
	var funds := {"gold": 50000, "moon_essence": 500}
	for rule: Dictionary in g.exchanges.values():
		funds[rule.seal] = 100
	bag.open_panel({"alive": true, "growth": {"level": 26, "bag": [], "equipment": {}, "currencies": funds}})
	await process_frame
	var w = bag.window
	bag.handle_tap(w.box(12, 6, 88, 36).get_center())
	check(w.hunting, "opening hunt")
	for tab in 4:
		bag.handle_tap(w.box(15 + tab * 105, 52, 99, 40).get_center())
		check(w.hunt_tab == tab, "tab")
		if tab != 3:
			bag.handle_tap(w.box(344, 6, 88, 36).get_center())
			check(w.hunt_details, "set details")
			await process_frame
			bag.handle_tap(w.box(344, 6, 88, 36).get_center())
		for rank in (1 if tab == 3 else 4):
			bag.handle_tap(w.box(15 + rank * 105, 100, 99, 38).get_center())
			check(w.hunt_choices(bag).size() == (5 if tab == 3 else 9), "catalog size")
			if tab != 3:
				check(bag._set_totals[w.HUNT_SETS[tab]] == 9, "set totals")
				check(not bag._set_bonus_summary(w.HUNT_SETS[tab], 8).is_empty(), "set summary")
			var confirm: Vector2 = w.box(36, 450, 372, 47).get_center()
			var before := sent.size()
			bag.handle_tap(confirm)
			check(sent.size() == before, "confirmation")
			bag.handle_tap(confirm)
			check(sent.size() == before + int(rank == 0), "upgrade gate")
			await process_frame
	check(sent.size() == 4, "exchange count")
	check(not bag._slot_compatible({"item": "item.exclusive_crucible"}, "ring_2"), "secondary ring")
	# Tracking is an explicit toggle: choosing an item locks it, and tapping the
	# locked target again restores automatic recommendations.
	bag.handle_tap(w.box(15, 52, 99, 40).get_center())
	bag.handle_tap(w.box(15, 100, 99, 38).get_center())
	bag.handle_tap(w.hunt_cell(0).get_center())
	var choice: String = w.hunt_choices(bag)[0]
	bag.self_state["growth"]["hunt"] = {"target": "", "auto": true}
	check(w.hunt_track_label(bag, choice) == "追踪此目标", "untracked label")
	bag.handle_tap(w.hunt_track_button().get_center())
	check(tracked == [choice], "track request")
	bag.self_state["growth"]["hunt"] = {"target": choice, "auto": true}
	check(w.hunt_track_label(bag, choice) == "锁定此目标", "automatic target label")
	bag.self_state["growth"]["hunt"] = {"target": choice, "auto": false}
	check(w.hunt_track_label(bag, choice) == "恢复自动追踪", "locked target label")
	bag.handle_tap(w.hunt_track_button().get_center())
	check(tracked == [choice, ""], "auto restore request")
	bag.handle_tap(w.box(12, 6, 88, 36).get_center())
	check(not w.hunting, "return to bag")
	bag.queue_free()
	await process_frame
	print("Embermoon smoke ", "FAIL" if failed else "PASS")
	quit(int(failed))
