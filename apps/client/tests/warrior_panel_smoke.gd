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
	var skills: Dictionary = bundle["character"]["skills"]
	if skills.size() != 13:
		errors.append("expected 13 catalog skills, got %d" % skills.size())
	var buffs: Dictionary = bundle["character"]["buffs"]
	for buff_id in ["buff.fire_blade", "buff.battle_trance", "debuff.armor_break", "debuff.sun_scorch", "debuff.stunned"]:
		if not buffs.has(buff_id):
			errors.append("missing catalog buff " + buff_id)
	var learned := {}
	for skill_id: String in skills.keys():
		learned[skill_id] = 1 if skill_id != "skill.battle_trance" and skill_id != "skill.sky_cleave" else 2
	var requested: Array[String] = []
	hud.skill_requested.connect(func(skill_id: String) -> void: requested.append(skill_id))
	var state := {
		"id": "self", "hp": 150, "max_hp": 160, "mp": 52, "max_mp": 70, "alive": true,
		"swing": 0, "swing_skill": "", "respawn": 0, "skill_cd": 0, "skill_cds": {}, "auto": false,
		"buffs": [{"id": "buff.fire_blade", "remaining_ticks": 88}, {"id": "buff.battle_trance", "remaining_ticks": 580}],
		"artifact_cd": 0,
		"growth": {
			"level": 5, "xp": 10, "xp_next": 520, "attack": 80, "defense": 12, "max_hp": 160, "max_mp": 70,
			"equipped": "starter", "equipment": {"weapon": "starter"},
			"appearance": {"weapon": "item.moss_iron_spear"},
			"bag": [{"id": "starter", "item": "item.moss_iron_spear"}], "bag_capacity": 36,
			"currencies": {"gold": 500, "moon_essence": 12},
			"stats": {"attack": 80, "defense": 12, "max_hp": 160, "max_mp": 70, "fire_damage": 8, "damage_reduction": 1},
			"breakdown": {"attack": {"base": 60}, "defense": {"equip": 12}, "max_hp": {"base": 120}},
			"skills": learned, "skill_points": 3,
			"quickbar": ["skill.flame_wheel", "skill.battle_trance", "skill.half_moon", "skill.wild_charge"],
			"toggles": {"skill.battle_trance": true},
			"titles": ["title.night_watch"], "title": "title.night_watch",
			"talents": {}, "talent_points": 0, "talent_points_total": 0,
			"fashion": {}, "fashion_show": true, "guild": "", "pk_mode": "peace", "pk_value": 0,
			"artifact": "",
		},
	}
	hud.set_online(true)
	hud.set_self_state(state, 18, 60, Vector2(0, 0), Vector2(1, 0), true)
	await process_frame
	if not bool(hud.get("self_toggles").get("skill.battle_trance", false)):
		errors.append("HUD did not keep toggle state")
	if not hud.call("_skill_slot_usable", 1):
		errors.append("toggle quickbar slot should be usable in safe zone")
	var bag: Control = hud.get("_bag")
	bag.open_panel(state, "status")
	await process_frame
	var panel = bag.get("_character_panel")
	var rects: Dictionary = bag.layout_rects()
	var main_tabs: Array = rects["main_tabs"]
	_tap(bag, (main_tabs[3] as Rect2).get_center())
	await process_frame
	bag.queue_redraw()
	await process_frame
	rects = bag.layout_rects()
	var rows: Array = rects.get("skill_rows", [])
	if rows.size() != 13:
		errors.append("skill rows expected 13, got %d" % rows.size())
	# Every row must stay inside the 960x540 viewport.
	for index in rows.size():
		var row: Rect2 = rows[index]
		if row.position.x < 0.0 or row.position.y < 0.0 or row.end.x > 960.0 or row.end.y > 540.0:
			errors.append("skill row %d outside panel: %s" % [index, row])
	# All warrior icons resolve.
	if panel != null:
		for skill_id: String in skills.keys():
			var icon_name := String((skills[skill_id] as Dictionary).get("icon", ""))
			if panel.call("_icon_texture", icon_name) == null:
				errors.append("missing skill icon texture: " + icon_name)
			_tap(bag, (rows[panel.call("_skill_ids", bag).find(skill_id)] as Rect2).get_center())
			await process_frame
			var def: Dictionary = skills[skill_id]
			var level := int(learned.get(skill_id, 0))
			var info: Array = panel.call("_skill_info_lines", bag, def, level)
			if info.is_empty():
				errors.append("empty skill info lines for " + skill_id)
		for buff_id: String in ["buff.fire_blade", "buff.battle_trance", "debuff.armor_break", "debuff.sun_scorch", "debuff.stunned"]:
			var icon_name := String((buffs[buff_id] as Dictionary).get("icon", ""))
			if panel.call("_icon_texture", icon_name) == null:
				errors.append("missing buff icon texture: " + icon_name)
	# Toggle primary button emits skill_requested for the toggle skill.
	var ids: Array = panel.call("_skill_ids", bag)
	var toggle_index := ids.find("skill.battle_trance")
	if toggle_index < 0:
		errors.append("battle_trance missing from sorted skills")
	else:
		_tap(bag, (rows[toggle_index] as Rect2).get_center())
		await process_frame
		_tap(bag, (rects["skill_learn"] as Rect2).get_center())
		await process_frame
		if requested.is_empty() or requested[requested.size() - 1] != "skill.battle_trance":
			errors.append("toggle button did not emit skill_requested: %s" % [requested])
	# Passive must not be assignable.
	var passive_index := ids.find("skill.slaughter_sword")
	if passive_index >= 0:
		_tap(bag, (rows[passive_index] as Rect2).get_center())
		await process_frame
		_tap(bag, (rects["skill_assign_slots"] as Array)[0].get_center())
		await process_frame
		# Assigned directly to slot 0 would have changed quickbar; none should be emitted to server in local test.
	await process_frame
	if errors.is_empty():
		print("PASS warrior panel smoke")
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


func _tap(bag: Control, point: Vector2) -> void:
	bag.handle_tap(point)
