extends SceneTree

const Bag = preload("res://combat/combat_bag.gd")

var failures: Array[String] = []
var bag: Control
var salvage_requests: Array = []
var auto_requests: Array = []


func _initialize() -> void:
	bag = Bag.new()
	root.add_child(bag)
	await process_frame
	bag.size = Vector2(960, 540)
	bag.set_safe_area(Rect2(Vector2.ZERO, Vector2(960, 540)))
	bag.configure(_catalog(), 20, [], {}, {"common": 0, "rare": 1, "epic": 1}, _rules())
	bag.salvage_requested.connect(func(ids: Array, perfect: bool) -> void:
		salvage_requests.append([ids, perfect]))
	bag.auto_salvage_requested.connect(func(enabled: bool, rarities: Array, slots: Array) -> void:
		auto_requests.append([enabled, rarities, slots]))
	bag.open_panel(_state(), "bag")
	await process_frame
	bag.configure_assets({})
	var capture_path := ""
	for argument in OS.get_cmdline_user_args():
		if String(argument).begins_with("--capture="):
			capture_path = String(argument).trim_prefix("--capture=")
	if not capture_path.is_empty():
		await _capture_views(capture_path)
		quit(0)
		return
	await _verify_review()
	bag.open_panel(_state(), "bag")
	await _verify_manual_box()
	await _verify_auto_rules()
	await _verify_layouts()
	if failures.is_empty():
		print("recycle_box_smoke: PASS")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _capture_views(capture_path: String) -> void:
	if FileAccess.file_exists("res://generated/maps.json"):
		var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://generated/maps.json"))
		var g: Dictionary = catalog.growth["map.embermoon_city"]
		bag.configure(g.items, g.bag_capacity, g.slots, g.affixes, g.affix_counts, g)
		var state := _state()
		state.growth.bag = []
		state.growth.bag_capacity = g.bag_capacity
		state.growth.level = 26
		state.growth.equipment = {}
		state.growth.equipped = ""
		for id in g.items:
			if state.growth.bag.size() == 22:
				break
			state.growth.bag.append({"id": id, "item": id, "locked": state.growth.bag.size() == 4})
		bag.open_panel(state, "bag")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(capture_path + "_bag.png")
	_tap(bag.layout_rects().more)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(capture_path + "_detail.png")
	_tap(bag.layout_rects().more)
	_tap(bag.layout_rects()["action_salvage"] as Rect2)
	await process_frame
	await process_frame
	_tap(bag.layout_rects().salvage_all)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(capture_path + "_box.png")
	_tap(bag.layout_rects()["salvage_auto"] as Rect2)
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(capture_path + "_rules.png")


func _tap(rect: Rect2) -> void:
	bag.handle_tap(rect.get_center())


func _verify_review() -> void:
	var state := _state()
	state.growth.bag_capacity = 60
	for i in 27:
		state.growth.bag.append({"id": "extra%d" % i, "item": "item.weapon", "enhance": 1 if i == 0 else 0})
	bag.open_panel(state, "bag")
	_tap(bag.layout_rects().more)
	var r: Dictionary = bag.layout_rects()
	_check(r.slots.size() == 24 and not r.slots.back().intersects(r.card), "expanded grid is hidden")
	_tap(r.quality_chips[1])
	_check(bag.filter_quality == "common" and bag._view_cache.size() == 30, "quality filter failed")
	_tap(r.salvage_toggle)
	r = bag.layout_rects()
	_tap(r.salvage_all)
	_check(bag.salvage_selection.size() == 31, "all pages were not selected")
	var seventh: String = bag.salvage_selection.keys()[6]
	_tap(r.review_next)
	_tap(r.review_rows[0])
	_check(not bag.salvage_selection.has(seventh), "review removed the wrong item")
	_tap(r.salvage_safe)
	_check(bag.salvage_selection.size() == 28 and not bag.salvage_selection.has("extra0"),
		"ordinary selection included enhanced or valuable gear")
	_tap(r.salvage_confirm)
	bag.set_state(state.duplicate(true))
	_check(bag.salvage_confirm_armed, "identical snapshot broke confirmation")
	state.growth.bag[1].locked = true
	bag.set_state(state)
	_check(not bag.salvage_confirm_armed and not bag.salvage_selection.has("weapon.common"),
		"newly locked item stayed selected")
	_tap(r.salvage_toggle)
	_check(bag.window.expanded and bag.filter_quality == "common", "bag context was lost")
	_tap(bag.layout_rects().reset_filters)
	_check(bag.filter_quality == "all", "reset failed")
	await process_frame


func _verify_manual_box() -> void:
	_tap(bag.layout_rects()["action_salvage"] as Rect2)
	await process_frame
	_check(bool(bag.get("salvage_mode")), "recycle action did not open the recycle box")
	var rects: Dictionary = bag.layout_rects()
	_check(rects.has("salvage_type") and rects.has("salvage_quality") and rects.has("salvage_auto"),
		"recycle box controls are incomplete")
	_tap(rects["salvage_all"] as Rect2)
	await process_frame
	var selected: Dictionary = bag.get("salvage_selection")
	_check(selected.has("weapon.common") and selected.has("armor.perfect") and selected.has("boots.epic"),
		"select-filtered omitted recyclable equipment: %s" % str(selected))
	_check(not selected.has("armor.locked") and not selected.has("starter") and not selected.has("material.dust"),
		"protected or non-equipment items entered the selection: %s" % str(selected))
	_tap(rects["salvage_clear"] as Rect2)
	_tap(rects["salvage_type"] as Rect2)
	await process_frame
	_check(String(bag.get("filter_slot")) == "weapon", "equipment type filter did not advance")
	_tap((bag.layout_rects()["slots"] as Array)[int(bag.call("_cell_of_entry", "weapon.common"))] as Rect2)
	await process_frame
	_tap((bag.layout_rects()["salvage_type"] as Rect2))
	await process_frame
	_check((bag.get("salvage_selection") as Dictionary).is_empty(),
		"selection survived a filter that hides the selected item")
	_tap(bag.layout_rects()["salvage_type"] as Rect2)
	await process_frame
	_tap(bag.layout_rects()["salvage_all"] as Rect2)
	_tap(bag.layout_rects()["salvage_confirm"] as Rect2)
	await process_frame
	_check(salvage_requests.is_empty() and bool(bag.get("salvage_confirm_armed")),
		"manual recycle did not require a second confirmation")
	_tap(bag.layout_rects()["salvage_confirm"] as Rect2)
	await process_frame
	_check(salvage_requests.size() == 1 and salvage_requests[0][1] == true,
		"manual recycle did not include the explicit perfect flag: %s" % str(salvage_requests))
	_check((salvage_requests[0][0] as Array).size() == 2, "manual selection count changed before submit")


func _verify_auto_rules() -> void:
	var rects: Dictionary = bag.layout_rects()
	_tap(rects["salvage_auto"] as Rect2)
	await process_frame
	_check(bool(bag.get("salvage_rules_open")), "auto recycle row did not open rule settings")
	rects = bag.layout_rects()
	_tap(rects["rules_toggle"] as Rect2)
	_tap((rects["auto_rarity_chips"] as Array)[0] as Rect2)
	_tap((rects["auto_rarity_chips"] as Array)[1] as Rect2)
	_tap((rects["auto_slot_chips"] as Array)[0] as Rect2)
	_tap((rects["auto_slot_chips"] as Array)[1] as Rect2)
	_tap(rects["rules_save"] as Rect2)
	await process_frame
	_check(auto_requests.size() == 1 and auto_requests[0][0] == true
		and (auto_requests[0][1] as Array).has("rare") and not (auto_requests[0][1] as Array).has("common")
		and not (auto_requests[0][2] as Array).has("weapon") and (auto_requests[0][2] as Array).has("helmet"),
		"auto rule save did not emit the edited policy: %s" % str(auto_requests))
	_check(not bool(bag.get("salvage_rules_open")), "rule sheet did not close after save")
	_check(bool((bag.get("auto_salvage_rules") as Dictionary).get("enabled", false)),
		"auto rule state did not update optimistically")


func _verify_layouts() -> void:
	for viewport_size: Vector2 in [Vector2(960, 540), Vector2(1170, 540), Vector2(1280, 720)]:
		bag.size = viewport_size
		bag.set_safe_area(Rect2(Vector2.ZERO, viewport_size))
		bag.queue_redraw()
		await process_frame
		var screen := Rect2(Vector2.ZERO, viewport_size)
		for key in ["panel", "salvage_toggle", "salvage_type", "salvage_quality", "salvage_level",
				"salvage_sort", "salvage_auto", "salvage_confirm", "salvage_prev", "salvage_next",
				"review_prev", "review_next", "salvage_safe", "salvage_all", "salvage_clear"]:
			var rect: Rect2 = bag.layout_rects()[key]
			_check(screen.encloses(rect), "%s leaves %s viewport" % [key, viewport_size])
		var slots: Array = bag.layout_rects()["slots"]
		_check((slots.front() as Rect2).position.y > (bag.layout_rects()["salvage_type"] as Rect2).end.y,
			"filters overlap the recycle grid")
		_check((slots.back() as Rect2).end.y < (bag.layout_rects()["salvage_auto"] as Rect2).position.y,
			"recycle grid overlaps the auto rule action")


func _catalog() -> Dictionary:
	return {
		"item.starter": {"id": "item.starter", "display_name": "初始剑", "kind": "equipment",
			"slot": "weapon", "rarity": "common", "starter": true},
		"item.weapon": {"id": "item.weapon", "display_name": "普通剑", "kind": "equipment",
			"slot": "weapon", "rarity": "common", "tier": 1, "level_req": 1},
		"item.armor": {"id": "item.armor", "display_name": "普通甲", "kind": "equipment",
			"slot": "armor", "rarity": "common", "tier": 1, "level_req": 1},
		"item.perfect": {"id": "item.perfect", "display_name": "极品甲", "kind": "equipment",
			"slot": "armor", "rarity": "rare", "tier": 2, "level_req": 1},
		"item.locked": {"id": "item.locked", "display_name": "锁定戒", "kind": "equipment",
			"slot": "ring", "rarity": "rare", "tier": 1, "level_req": 1},
		"item.boots": {"id": "item.boots", "display_name": "史诗靴", "kind": "equipment",
			"slot": "boots", "rarity": "epic", "tier": 3, "level_req": 1},
		"item.dust": {"id": "item.dust", "display_name": "余烬尘", "kind": "material",
			"rarity": "common", "stack_max": 20},
	}


func _rules() -> Dictionary:
	return {
		"currencies": [{"id": "gold", "display_name": "金币", "icon": "coin"}],
		"salvage": {
			"common": {"gold": 10, "tier_gold": 2, "items": [{"item": "item.dust", "count": 1}]},
			"rare": {"gold": 25, "items": [{"item": "item.dust", "count": 2}]},
			"epic": {"gold": 60, "currencies": {"moon_essence": 3}, "items": [{"item": "item.dust", "count": 4}]},
		},
	}


func _state() -> Dictionary:
	return {
		"id": "self", "hp": 100, "max_hp": 100, "alive": true,
		"growth": {
			"level": 5, "xp": 0, "xp_next": 100, "attack": 60, "defense": 10, "max_hp": 100,
			"equipped": "starter", "equipment": {"weapon": "starter"},
			"currencies": {"gold": 100, "moon_essence": 0}, "bag_capacity": 20,
			"auto_salvage": {"enabled": false, "rarities": ["common"], "slots": ["weapon"]},
			"bag": [
				{"id": "starter", "item": "item.starter"},
				{"id": "weapon.common", "item": "item.weapon"},
				{"id": "armor.common", "item": "item.armor"},
				{"id": "armor.perfect", "item": "item.perfect", "perfect": true,
					"affixes": [{"id": "affix.keen", "stat": "attack", "value": 5}]},
				{"id": "armor.locked", "item": "item.locked", "locked": true},
				{"id": "boots.epic", "item": "item.boots"},
				{"id": "material.dust", "item": "item.dust", "count": 3},
			],
		},
	}
