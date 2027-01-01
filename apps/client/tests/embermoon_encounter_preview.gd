extends "res://tests/camera_bench.gd"

# Render production actors, camera, warning shader and loot HUD against fixed
# snapshots. Combat timing and authoritative hit tests live in ecology_test.go.
const CASES := {
	"map.bonecrypt_4": ["monster.bishop_morgen", Vector2(24, 0), "cross", "item.exclusive_marrow"],
	"map.drowned_mire_4": ["monster.mire_matriarch", Vector2(30, 0), "blight", "item.exclusive_fen"],
	"map.cinder_forge_4": ["monster.forge_tyrant", Vector2(18, 2), "star", "item.exclusive_crucible"],
	"map.frostcrow_keep_3": ["monster.frost_duchess", Vector2(24, 0), "wings", "item.exclusive_rime"],
	"map.abyssal_moonwell_4": ["monster.abyss_moonlord", Vector2(14, 2), "eclipse", "item.exclusive_umbra"],
}


func _save_pose(pattern: String, frame: int) -> void:
	var path := shots_dir.path_join("%s_%02d.png" % [pattern, frame])
	if root.get_texture().get_image().save_png(path) != OK:
		_fail("Could not save " + path)


func _wait(seconds: float) -> void:
	await create_timer(maxf(0.01, seconds)).timeout


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_fail(message)


func _has_banner(fragment: String) -> bool:
	for entry: Dictionary in hud._banners:
		if String(entry.get("text", "")).contains(fragment):
			return true
	return false


func _boss_actor() -> Variant:
	var entry: Dictionary = stage.monsters.get("boss", {})
	return entry.get("actor")


func _rite_phase() -> String:
	var actor: Variant = _boss_actor()
	if actor == null or not is_instance_valid(actor):
		return ""
	var rite: Variant = actor.get("_boss_rite")
	if rite == null or not is_instance_valid(rite):
		return ""
	return String(rite.phase_mode)


func _set_boss(state: String, hp: int, enraged: bool, warning := 0, warning_total := 0) -> void:
	var boss: Dictionary = link.monsters["boss"].duplicate(true)
	boss["state"] = state
	boss["hp"] = hp
	boss["enraged"] = enraged
	boss["warning"] = warning
	boss["warning_total"] = warning_total
	boss["target"] = SELF_ID if warning > 0 else ""
	link.monsters["boss"] = boss
	stage._apply_snapshot(false)


func _presentation_notes() -> Dictionary:
	var actor: Variant = _boss_actor()
	var grades: Array[int] = []
	for view: Dictionary in hud.drop_views:
		grades.append(int(view.get("grade", -1)))
	return {
		"actor_phase": String(actor.get("_boss_phase")) if actor != null and is_instance_valid(actor) else "",
		"rite_phase": _rite_phase(),
		"enraged": bool(actor.get("_boss_enraged")) if actor != null and is_instance_valid(actor) else false,
		"dissolve": snappedf(float(actor.get("_boss_dissolve")), 0.001) if actor != null and is_instance_valid(actor) else 0.0,
		"relic_rites": (stage.get("_relic_rites") as Array).size(),
		"relic_reveals": (hud.get("_relic_reveals") as Array).size(),
		"banners": (hud.get("_banners") as Array).size(),
		"drop_grades": grades,
	}


func _run() -> void:
	if not CASES.has(map_id):
		map_id = "map.cinder_forge_4"
	var scene: Array = CASES[map_id]
	var center: Vector2 = scene[1]
	var aim := Vector2(-0.8, 0.6) if scene[2] == "blight" else Vector2(0.29, 0.957).normalized()
	hero_override = center + aim * 3.0
	bundle.combat[COMBAT_MAP] = bundle.combat[map_id]
	await _build_stage(0)
	link.monsters.clear()
	link.drops.clear()
	_add_monster("boss", scene[0], center, 0, "idle", 0)
	var boss: Dictionary = link.monsters.boss
	var max_hp := int(boss.get("max_hp", 240))
	boss.merge({"aim_x": aim.x, "aim_z": aim.y, "shape": "ring", "warning_total": 0,
		"radius_m": bundle.combat[map_id].monsters[scene[0]].telegraph.nova_radius_m,
		"hp": max_hp, "pattern": scene[2], "enraged": false,
		"offset": 3.0 if scene[2] == "blight" else 0.0}, true)
	link.monsters.boss = boss
	link.combat_players[SELF_ID].target = "boss"
	stage._apply_snapshot(false)
	var record := "--record-boss" in OS.get_cmdline_user_args()

	# 01 — entrance: the boss settles out of its floor sigil behind a named title.
	await _wait(0.62)
	await _capture(scene[2] + "_intro")
	_expect(String(_boss_actor().get("_boss_phase")) == "intro", "Missing boss intro pose")
	_expect(_rite_phase() == "intro", "Missing boss intro rite")
	_expect(_has_banner(String(stage._boss_fight(scene[0]).get("name", ""))), "Missing boss intro banner")
	_expect(String("boss_intro") in stage.audio.history, "Missing boss intro audio cue")
	notes["intro"] = _presentation_notes()
	await _wait(1.18)
	hud.clear_transients()
	await _settle(2)

	# 02 — phase two: a live threshold crossing plays transformation, then leaves
	# a persistent floor sigil, hotter materials and the HUD's enraged affix.
	_set_boss("idle", 70, true)
	await _wait(0.46)
	await _capture(scene[2] + "_enrage")
	_expect(String(_boss_actor().get("_boss_phase")) == "enrage", "Missing boss enrage pose")
	_expect(_rite_phase() == "enrage", "Missing boss enrage rite")
	_expect(bool(_boss_actor().get("_boss_enraged")), "Boss enrage state not applied")
	_expect(_has_banner("第二阶段"), "Missing phase-two banner")
	_expect(String("boss_enrage") in stage.audio.history, "Missing boss enrage audio cue")
	notes["enrage"] = _presentation_notes()
	await _wait(0.96)
	hud.clear_transients()
	await _settle(2)
	await _capture(scene[2] + "_enraged")
	_expect(_rite_phase() == "enraged", "Persistent enraged rite not restored")
	_expect(bool(stage.monsters.boss.state.get("enraged", false)), "Enraged state missing from HUD snapshot")
	notes["enraged"] = _presentation_notes()

	# 03 — authoritative windup and release, kept on the same encounter snapshot
	# path as production play.
	_set_boss("windup", 70, true, 36, 36)
	for tick in range(35, 8, -1):
		await _settle(3)
		if record:
			_save_pose(scene[2], 35 - tick)
		_set_boss("windup", 70, true, tick, 36)
	if not stage.monsters.has("boss") or not stage.monsters.boss.telegraph_ring.visible:
		_fail("Missing boss warning")
		return
	if stage.monsters.boss.actor.current_action != "attack":
		_fail("Missing windup pose")
	await _capture(scene[2])
	for tick in range(8, -1, -1):
		await _settle(3)
		if record:
			_save_pose(scene[2], 35 - tick)
		_set_boss("recover" if tick == 0 else "windup", 70, true, tick, 36)
	await _settle(5)
	if record:
		_save_pose(scene[2], 36)
	if not is_instance_valid(stage.monsters.boss.get("spell")) or stage.monsters.boss.spell.elapsed <= 0.0:
		_fail("Missing boss spell release")
	await _capture(scene[2] + "_strike")
	if record:
		for frame in range(37, 49):
			await _settle(3)
			_save_pose(scene[2], frame)
		if is_instance_valid(stage.monsters.boss.get("spell")):
			_fail("Spell survived its release")

	# 04 — dedicated death: pose collapse, dissolve and a unique farewell line.
	hud.clear_transients()
	_set_boss("dead", 0, false, 0, 0)
	await _wait(1.50)
	var death_actor: Variant = _boss_actor()
	_expect(death_actor != null and is_instance_valid(death_actor), "Boss actor vanished before death capture")
	_expect(String(death_actor.get("_boss_phase")) in ["death", "dead"], "Missing boss death ritual")
	_expect(float(death_actor.get("_boss_dissolve")) > 0.15, "Boss did not begin dissolving")
	_expect(_rite_phase() == "death", "Boss death rite not playing")
	_expect(_has_banner(String(stage._boss_fight(scene[0]).get("death", ""))), "Missing boss death banner")
	_expect(String("boss_death") in stage.audio.history, "Missing boss death audio cue")
	await _capture(scene[2] + "_death")
	notes["death"] = _presentation_notes()
	await _wait(0.98)
	_expect(String(_boss_actor().get("_boss_phase")) == "dead", "Boss death pose did not settle")

	# 05 — relic reveal and chained high-grade drops from the same kill. The
	# exclusive drives the full reveal card while two same-boss perfect items
	# prove that one relic can never suppress the next ritual in the burst.
	var growth: Dictionary = bundle["growth"].get(map_id, {})
	var extra_ids: Array[String] = []
	for item_id: String in growth.get("exchanges", {}).keys():
		var offer: Dictionary = growth["exchanges"][item_id]
		if item_id != String(scene[3]) and String(offer.get("boss", "")) == String(scene[0]) \
				and String(offer.get("rank", "")) in ["perfect", "exclusive"]:
			extra_ids.append(item_id)
	extra_ids.sort()
	_expect(extra_ids.size() >= 2, "Missing same-boss perfect relics for chained drop check")
	if extra_ids.size() > 2:
		extra_ids.resize(2)
	var item_ids: Array[String] = [String(scene[3])]
	item_ids.append_array(extra_ids)
	var positions: Array[Vector2] = [
		hero_override + Vector2(1.9, -1.1),
		hero_override + Vector2(3.42, -0.74),
		hero_override + Vector2(0.54, -0.46),
	]
	link.drops.clear()
	for index in item_ids.size():
		var drop_id := "drop.%d" % (index + 1)
		link.drops[drop_id] = {
			"id": drop_id, "item": item_ids[index], "x": positions[index].x,
			"z": positions[index].y, "owner": SELF_ID,
		}
	stage._apply_snapshot(false)
	for index in item_ids.size():
		stage._on_loot(Vector3(positions[index].x, 0.0, positions[index].y), item_ids[index])
	await _wait(0.42)
	_expect(stage.audio.history.count("relic") >= 3, "Missing chained relic cues")
	_expect(hud.drop_views.size() >= 3, "Missing multi-drop pickups")
	var grade_four := 0
	for view: Dictionary in hud.drop_views:
		if int(view.get("grade", -1)) == 4:
			grade_four += 1
	_expect(grade_four >= 3, "Missing grade-four multi-drop feedback")
	_expect((stage.get("_relic_rites") as Array).size() >= 3, "Missing chained relic rites")
	_expect((hud.get("_relic_reveals") as Array).size() == 1, "Exclusive relic reveal card missing")
	_expect((hud.get("_banners") as Array).size() >= 2, "Chained relic banners missing")
	await _capture(scene[2] + "_loot")
	notes["loot"] = _presentation_notes()
	notes["loot"]["items"] = item_ids

	if map_id == "map.abyssal_moonwell_4":
		hud.clear_transients()
		for rite: Variant in stage.get("_relic_rites"):
			if rite != null and is_instance_valid(rite):
				rite.queue_free()
		(stage.get("_relic_rites") as Array).clear()
		link.drops.clear()
		link.monsters.clear()
		link.combat_players[SELF_ID].target = "rare"
		_add_monster("rare", "monster.star_acolyte", center, 0, "idle", 0)
		_add_monster("elite", "monster.void_crawler", center + Vector2(-3, -2), 0, "idle", 0)
		_add_monster("leader", "monster.moon_priest", center + Vector2(1, -2), 0, "idle", 0)
		link.monsters.rare.rank = "rare"
		link.monsters.elite.rank = "elite"
		stage._apply_snapshot(false)
		await _settle(8)
		if stage.monsters.rare.actor.scale.x < 1.1:
			_fail("Rare silhouette not applied")
		await _capture("formation")
