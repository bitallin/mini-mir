extends SceneTree

const HUD := preload("res://combat/combat_hud.gd")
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
			"stats": {"max_hp": 160, "max_mp": 70, "attack": 72, "defense": 9, "crit_rate": 2, "crit_damage": 150,
				"attack_speed": 1, "skill_damage": 0, "life_steal": 0, "damage_reduction": 8, "move_speed": 4,
				"mana_regen": 2, "cooldown_reduction": 0, "xp_bonus": 0, "fire_damage": 0, "frost_damage": 0,
				"shadow_damage": 0, "fire_resist": 10, "frost_resist": 10, "shadow_resist": 10,
				"pve_damage": 0, "pve_reduction": 6, "pvp_damage": 0, "pvp_reduction": 0},
			"breakdown": {"attack": {"base": 60, "level": 8, "talent": 4}, "max_hp": {"base": 120, "level": 20, "passive": 14, "equip": 6},
				"defense": {"equip": 9}, "fire_resist": {"guild": 10}, "frost_resist": {"guild": 10},
				"shadow_resist": {"guild": 10}, "pve_reduction": {"guild": 5, "passive": 1},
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
	bag.open_panel(state)
	await process_frame
	var rects: Dictionary = bag.layout_rects()
	for key in ["main_tabs", "preview", "preview_inner", "tabs", "slots", "close", "equip"]:
		if not rects.has(key):
			errors.append("missing rect " + key)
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
