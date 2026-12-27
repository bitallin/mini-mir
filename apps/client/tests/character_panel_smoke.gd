extends SceneTree

const HUD := preload("res://combat/combat_hud.gd")
const WORLD = preload("res://networking/world_connection.gd")
const MAPS := "res://generated/maps.json"
const MAP_ID := "map.nightfall_ashroad"

var errors: Array[String] = []


func _initialize() -> void:
	await process_frame
	var bundle: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MAPS))
	var record: Dictionary = bundle["maps"][MAP_ID]
	var canvas := CanvasLayer.new()
	root.add_child(canvas)
	var hud := HUD.new()
	canvas.add_child(hud)
	hud.set_anchors_preset(Control.PRESET_TOP_LEFT)
	hud.size = Vector2(960, 540)
	hud.configure(record["layout"], "灰烬古道", null, null)
	hud.configure_growth(bundle.get("growth", {}).get(MAP_ID, {}))
	hud.configure_skills(bundle.get("combat", {}).get(MAP_ID, {}))
	hud.configure_character(bundle.get("character", {}))
	hud.configure_quests(bundle.get("quests", {}).get(MAP_ID, []), bundle.get("npcs", {}).get(MAP_ID, []))
	hud.configure_portals(bundle.get("portals", {}).get(MAP_ID, []))
	await process_frame
	var items: Dictionary = hud.get("growth_items")
	var starter_id := "starter"
	var def: Dictionary = items.get("item.moss_iron_spear", {})
	var bag_entries: Array = [{"id": starter_id, "item": "item.moss_iron_spear"}]
	var equipment := {"weapon": starter_id}
	var appearance := {"weapon": "item.moss_iron_spear"}
	var slot_index := 0
	for item_id: String in items.keys():
		var item_def: Dictionary = items[item_id]
		if String(item_def.get("kind", "equipment")) != "equipment":
			continue
		if bool(item_def.get("starter", false)):
			continue
		if slot_index >= 4:
			break
		var instance := "smoke.%d" % slot_index
		bag_entries.append({"id": instance, "item": item_id})
		var slot := String(item_def.get("slot", "weapon"))
		if slot == "weapon":
			slot = "weapon"
		if not equipment.has(slot):
			equipment[slot] = instance
			appearance[slot] = item_id
		slot_index += 1
	var state := {
		"id": "self", "hp": 150, "max_hp": 160, "mp": 52, "max_mp": 70, "alive": true,
		"swing": 0, "respawn": 0, "skill": "skill.flame_wheel", "skill_cd": 40,
		"skill_cds": {"skill.flame_wheel": 40}, "auto": false,
		"buffs": [{"id": "buff.moon_blessing", "remaining_ticks": 240}],
		"artifact_cd": 120,
		"growth": {
			"level": 2, "xp": 10, "xp_next": 140, "attack": 72, "defense": 9, "max_hp": 160, "max_mp": 70,
			"equipped": starter_id, "equipment": equipment, "appearance": appearance,
			"bag": bag_entries, "bag_capacity": 36,
			"currencies": {"gold": 180, "moon_essence": 12},
			"stats": {"max_hp": 160, "max_mp": 70, "attack": 72, "defense": 9, "defense_reduction": 8,
				"crit_rate": 2, "crit_damage": 150, "attack_speed": 1, "damage_bonus": 0, "break_power": 0,
				"damage_reduction": 6, "effective_hp": 185, "poise": 5, "life_steal": 0, "move_speed": 4,
				"mana_regen": 2, "cooldown_reduction": 0, "fire_damage": 0, "frost_damage": 0,
				"shadow_damage": 0, "fire_resist": 10, "frost_resist": 10, "shadow_resist": 10,
				"moonlight_max": 100, "moonlight_gain": 0, "moonlight_power": 0},
			"breakdown": {"attack": {"base": 60, "level": 8, "talent": 4}, "max_hp": {"base": 120, "level": 20, "passive": 14, "equip": 6},
				"defense": {"equip": 9}, "fire_resist": {"guild": 10}, "frost_resist": {"guild": 10},
				"shadow_resist": {"guild": 10}, "damage_reduction": {"guild": 5, "passive": 1},
				"poise": {"guild": 5},
				"mana_regen": {"base": 2, "buff": 3}, "crit_rate": {"passive": 2}, "attack_speed": {"passive": 1},
				"move_speed": {"talent": 4}, "max_mp": {"base": 60, "level": 10}, "crit_damage": {"base": 150}},
			"skills": {"skill.flame_wheel": 1, "skill.iron_vow": 1, "skill.ember_heart": 1},
			"skill_points": 1, "quickbar": ["skill.flame_wheel", "skill.iron_vow", "", ""],
			"titles": ["title.night_watch"], "title": "title.night_watch",
			"talents": {"talent.keen_edge": 1}, "talent_points": 1, "talent_points_total": 2,
			"fashion": {"armor": String(items.keys()[0])} if false else {},
			"fashion_show": true, "guild": "guild.nightwatch", "pk_mode": "peace", "pk_value": 0,
			"artifact": "artifact.moon_heart",
		},
	}
	hud.set_online(true)
	hud.set_self_state(state, 18, 60, Vector2(0, 0), Vector2(1, 0), true)
	await process_frame
	var bag: Control = hud.get("_bag")
	var connection := WORLD.new()
	var gear := {}
	for slot in bag.slot_defs:
		gear[slot.key] = "item.test"
	if gear.size() != WORLD.EQUIPMENT_SLOTS.size() or connection._accept_growth_brief({"level":1, "gear":gear}).is_empty():
		errors.append("network slot whitelist differs from compiled equipment slots")
	gear["unknown"] = "item.invalid"
	if not connection._accept_growth_brief({"level":1, "gear":gear}).is_empty():
		errors.append("unknown slot accepted")
	connection.free()
	bag.open_panel(state, "basic")
	await process_frame
	var rects: Dictionary = bag.layout_rects()
	if rects.slot_rows.size() != 12 or rects.main_tabs.size() != 4 or rects.has("slots"):
		errors.append("incorrect character layout")
	for index in 4:
		_tap(bag,rects.main_tabs[index].get_center())
		await process_frame
		if bag.window.section != ["basic","special","fashion","attributes"][index]:
			errors.append("failed character page transition")
		if index == 1:
			var slots: Array = bag.layout_rects().special
			if slots.size() != 21:
				errors.append("wrong number of special slots")
			for i in slots.size():
				var key: String = bag.window.special_slot(i)
				if key != "artifact" and not bag.categories.has(key):
					errors.append("special slot missing from compiled content " + key)
				for j in i:
					if slots[i].intersects(slots[j]):
						errors.append("overlapping special slots")
		if index == 2:
			_tap(bag, bag.layout_rects().categories[1].get_center())
			_tap(bag, bag.layout_rects().fashion_items[1].get_center())
			if not bag._character_panel.fashion_choice_set:
				errors.append("weapon appearance preview did not activate")
		if index == 3:
			_tap(bag, bag.layout_rects().stats[0].get_center())
			if bag.window.unfolded.has("base"):
				errors.append("attribute group failed to collapse")
	bag.close_panel()
	bag.open_panel(state, "status")
	rects = bag.layout_rects()
	var main_tabs: Array = rects["main_tabs"]
	if main_tabs.size() != 5:
		errors.append("main tabs count %d" % main_tabs.size())
	for index in range(1, 5):
		_tap(bag, (main_tabs[index] as Rect2).get_center())
		await process_frame
		bag.queue_redraw()
		await process_frame
		var now_rects: Dictionary = bag.layout_rects()
		var panel: String = bag.get("_character_panel").main_tab
		if index == 1 and not now_rects.has("status_guild_buttons"):
			errors.append("missing status rects")
		if index == 2:
			_tap(bag, (now_rects["stats_groups"] as Array)[2].get_center())
			await process_frame
			_tap(bag, (now_rects["stats_rows"] as Array)[0].get_center())
			await process_frame
		if index == 3:
			_tap(bag, (now_rects["skill_rows"] as Array)[0].get_center())
			await process_frame
		if index == 4:
			var growth_tabs: Array = now_rects["growth_tabs"]
			for sub in 4:
				_tap(bag, (growth_tabs[sub] as Rect2).get_center())
				await process_frame
				bag.call("_layout_preview")
				bag.call("_sync_preview", true)
				bag.queue_redraw()
				await process_frame
		# Return to main tab switch grid.
		main_tabs = bag.layout_rects()["main_tabs"]
		if errors.is_empty():
			print("tab ", index, " ok: ", panel)
	if errors.is_empty():
		print("PASS character panel smoke")
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


func _tap(bag: Control, point: Vector2) -> void:
	bag.handle_tap(point)
