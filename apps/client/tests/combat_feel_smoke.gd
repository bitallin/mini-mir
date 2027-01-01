extends SceneTree

# Headless acceptance for the warrior action-combat feel layer: authored clip
# bindings in the formal asset, pure tuning tables, afterimage pose snapshot,
# one-shot flinch lock and the 10-voice spatial audio pool.

const FEEL = preload("res://combat/combat_feel.gd")
const ATTACK_CATALOG = preload("res://combat/combat_attack_catalog.gd")
const AUDIO = preload("res://combat/combat_audio.gd")
const ACTOR = preload("res://combat/combat_actor.gd")
const STAGE = preload("res://combat/combat_stage.gd")
const CATALOG := "res://generated/assets.json"

var _failed := false


func _initialize() -> void:
	await process_frame
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if not parsed is Dictionary:
		_fail("asset catalog missing or invalid")
		quit(1)
		return
	var entries: Dictionary = (parsed as Dictionary).get("assets", {})
	_check_clips(entries)
	_check_tables()
	await _check_actor(entries)
	_check_audio()
	if _failed:
		quit(1)
		return
	print("PASS combat feel smoke: unified clip set, attack cycle, tuning tables, afterimage, flinch lock, spatial audio")
	quit(0)


func _fail(message: String) -> void:
	_failed = true
	push_error(message)


func _require(condition: bool, message: String) -> void:
	if not condition:
		_fail(message)


func _check_clips(entries: Dictionary) -> void:
	_require(entries.has("asset.waywatcher"), "asset.waywatcher missing from catalog")
	if not entries.has("asset.waywatcher"):
		return
	var way: Dictionary = entries["asset.waywatcher"]
	var animations: Array = way.get("animations", [])
	var lengths: Dictionary = way.get("action_lengths_s", {})
	# Unified warrior clip set: one overhead slash shared by basics and every
	# non-displacement attack skill, plus locomotion, reactions and three
	# dedicated gestures (dash + two utility stances).
	var expected := ["idle", "combat_idle", "move", "run", "turn", "attack_overhead", "hit",
		"knockback", "stun", "death", "revive", "interact", "skill_iron_vow",
		"skill_battle_trance", "skill_wild_charge"]
	_require(animations.size() == expected.size(), "catalog animation count changed: %d" % animations.size())
	for action in expected:
		_require(action in animations, "catalog animation missing: " + action)
		_require(float(lengths.get(action, 0.0)) > 0.0, "catalog action length missing: " + action)
	# No combo chain or per-skill attack clips may survive in the formal asset.
	for retired in ["attack_combo_a", "attack_combo_b", "attack_combo_c", "skill_flame_wheel",
			"skill_half_moon", "skill_pierce_thrust", "skill_fire_sword", "skill_sky_cleave",
			"skill_sun_chase", "skill_moon_cleave"]:
		_require(not (retired in animations), "retired clip still authored: " + retired)
	var expected_lengths := {
		"attack_overhead": 0.9, "skill_wild_charge": 0.7, "skill_iron_vow": 0.5,
		"skill_battle_trance": 0.5, "stun": 0.6, "hit": 0.4, "combat_idle": 1.0,
		"run": 0.6, "turn": 0.4, "knockback": 0.4667, "revive": 1.0, "move": 0.8,
		"idle": 2.5, "death": 2.4, "interact": 2.0,
	}
	for action: String in expected_lengths.keys():
		var actual := float(lengths.get(action, 0.0))
		_require(absf(actual - float(expected_lengths[action])) <= 0.035,
			"clip %s length %.3f != %.2f" % [action, actual, expected_lengths[action]])
	# Female variant shares the same clip set and weapon socket contract.
	_require(entries.has("asset.waywatcher_female"), "asset.waywatcher_female missing from catalog")
	if entries.has("asset.waywatcher_female"):
		var female: Dictionary = entries["asset.waywatcher_female"]
		_require(String(female.get("model", "")) != String(way.get("model", "")),
			"female model must use a distinct generated GLB")
		var female_animations: Array = female.get("animations", [])
		for action: String in expected:
			_require(action in female_animations, "female catalog animation missing: " + action)
		var female_lengths: Dictionary = female.get("action_lengths_s", {})
		for action: String in expected_lengths.keys():
			_require(absf(float(female_lengths.get(action, 0.0)) - float(expected_lengths[action])) <= 0.035,
				"female clip %s length mismatch" % action)
		var female_sockets: Array = female.get("sockets", [])
		for socket in ["weapon_r", "weapon_l", "back"]:
			_require(socket in female_sockets, "female socket missing: " + socket)


func _check_tables() -> void:
	_require(FEEL.weapon_family("asset.moss_iron_spear") == "polearm", "spear family mismatch")
	_require(FEEL.weapon_family("asset.gravewarden_axe") == "heavy", "axe family mismatch")
	_require(FEEL.weapon_family("asset.lost_moonspine") == "light", "moonspine family mismatch")
	_require(FEEL.weapon_family("asset.unknown_blade") == "light", "blade keyword mismatch")
	_require(FEEL.weapon_family("asset.plain_stick") == "standard", "fallback family mismatch")
	for skill_id: String in ATTACK_CATALOG.SKILL_LABELS.keys():
		if skill_id.is_empty():
			continue
		var feel := FEEL.skill_feel(skill_id)
		var trail := String(feel.get("trail", ""))
		_require(trail in ["", "arc", "line"], "invalid trail kind for " + skill_id)
		if not trail.is_empty():
			_require(FEEL.SKILL_TRAIL_GEOMETRY.has(skill_id), "missing trail geometry for " + skill_id)
			_require(FEEL.SKILL_TRAIL_COLORS.has(skill_id), "missing trail colors for " + skill_id)
			var geo: Dictionary = FEEL.SKILL_TRAIL_GEOMETRY[skill_id]
			_require(float(geo.get("range", 0.0)) >= 1.0 and float(geo.get("life", 0.0)) > 0.1,
				"degenerate trail geometry for " + skill_id)
	var polearm := FEEL.weapon_profile("asset.moss_iron_spear")
	var heavy := FEEL.weapon_profile("asset.gravewarden_axe")
	var light := FEEL.weapon_profile("asset.lost_moonspine")
	_require(float(polearm.trail_range) > float(heavy.trail_range) and float(heavy.trail_range) > float(light.trail_range),
		"weapon trail reach ordering mismatch")
	var normal := FEEL.hit_feedback("", false, polearm)
	var crit := FEEL.hit_feedback("", true, polearm)
	var sky := FEEL.hit_feedback("skill.sky_cleave", false, polearm)
	_require(float(crit.hitstop) > float(normal.hitstop), "crit hit-stop should exceed normal")
	_require(float(crit.shake) > float(normal.shake), "crit shake should exceed normal")
	_require(float(sky.hitstop) > float(normal.hitstop), "sky_cleave hit-stop should exceed basic")
	_require(int(FEEL.hit_feedback("", true, heavy).sparks) > int(FEEL.hit_feedback("", false, heavy).sparks),
		"crit sparks should exceed normal")
	# The old three-hit finisher table is retired: basics share one swing.
	_require(not FEEL.new().has_method("combo_is_finisher"), "combo finisher API still present")


func _check_actor(entries: Dictionary) -> void:
	var actor = ACTOR.new()
	root.add_child(actor)
	_require(actor.build(entries, "asset.waywatcher", false, {}), "actor build failed")
	if actor.anim == null:
		_fail("actor has no AnimationPlayer")
		actor.queue_free()
		return
	_require(actor.has_action("attack_overhead"), "actor missing unified overhead clip")
	_require(not actor.has_action("attack_combo_a"), "actor still carries retired combo clip")
	for loop_clip in ["idle", "combat_idle", "move", "run"]:
		_require(actor.has_action(loop_clip), "actor missing loop clip: " + loop_clip)
		_require(actor.anim.get_animation(loop_clip).loop_mode == Animation.LOOP_LINEAR,
			"loop clip not set to linear loop: " + loop_clip)
	for one_shot in ["turn", "knockback", "revive"]:
		_require(actor.has_action(one_shot), "actor missing one-shot clip: " + one_shot)
		_require(actor.anim.get_animation(one_shot).loop_mode == Animation.LOOP_NONE,
			"one-shot clip loops unexpectedly: " + one_shot)
	_require(actor.play_oneshot("revive", 1.0), "revive one-shot failed")
	await create_timer(0.12).timeout
	actor.play_death()
	actor.revive()
	_require(actor.has_action("revive"), "revive state lost action")
	# Attack Cycle: a skill attack and a basic share the same overhead clip state.
	actor.set_manual_mode(true)
	var skill_def: Dictionary = {"effect": "damage", "shape": "line"}
	var skill_profile: Dictionary = ATTACK_CATALOG.profile_for("skill.sky_cleave", skill_def, 18, 4)
	_require(bool(skill_profile.get("attaches_to_attack", false)), "sky_cleave must attach to attack")
	_require(int(skill_profile.get("total_ticks", 0)) == 18 and int(skill_profile.get("impact_ticks", 0)) == 4,
		"attack-attached skill must inherit the basic attack window")
	_require(actor.begin_attack_cycle(skill_profile), "skill attack cycle failed to start")
	_require(String(actor.attack_profile.get("action", "")) == "attack_overhead",
		"sky_cleave must reuse attack_overhead")
	_require(actor.current_tree_state() == "AttackRaise", "cycle did not enter AttackRaise")
	var t := 0.0
	var impacted := false
	while t < 0.95:
		actor.manual_advance(1.0 / 120.0)
		t += 1.0 / 120.0
		if actor.attack_cycle.impact_count > 0:
			impacted = true
	_require(impacted, "skill cycle never reached impact")
	_require(int(actor.attack_cycle.impact_count) == 1, "skill cycle impacted more than once")
	_require(actor.attack_cycle.started_count == 1, "skill cycle restarted its animation")
	_require(not actor.attack_active, "skill cycle did not finish on its tick window")
	var basic_profile: Dictionary = ATTACK_CATALOG.profile_for("", {}, 18, 4, 100)
	_require(actor.begin_attack_cycle(basic_profile), "basic attack cycle failed to start")
	actor.manual_advance(1.0 / 120.0)
	# play_loop / play_action must never cut an active attack cycle.
	actor.play_loop("idle")
	actor.play_action("hit", 1.0)
	_require(actor.attack_active and actor.current_tree_state().begins_with("Attack"),
		"locomotion or reaction pre-empted the active attack cycle")
	actor.cancel_attack("test")
	_require(not actor.attack_active, "cancel_attack did not release the cycle")
	actor.set_manual_mode(false)
	# One-shot flinch should hold locomotion and release after its lock.
	_require(actor.play_oneshot("hit", 1.0, 0.18), "hit one-shot failed")
	_require(actor.current_action == "hit" and float(actor.action_lock) > 0.0, "flinch did not lock action")
	actor.play_loop("idle")
	_require(actor.current_action == "hit", "locomotion overrode one-shot lock")
	await create_timer(0.26).timeout
	await process_frame
	_require(float(actor.action_lock) <= 0.0, "one-shot lock did not expire")
	# Afterimage snapshot copies skeleton pose and swaps to the ghost shader.
	var skeleton: Array = actor.model.find_children("*", "Skeleton3D", true, false)
	_require(not skeleton.is_empty(), "actor model has no skeleton")
	if not skeleton.is_empty():
		var source := skeleton[0] as Skeleton3D
		var source_pose := source.get_bone_pose_position(0)
		var made: Dictionary = actor.create_afterimage(Color("#ffe1a8"))
		_require(not made.is_empty(), "afterimage creation failed")
		if not made.is_empty():
			var ghost: Node3D = made["node"]
			var material: ShaderMaterial = made["material"]
			_require(ghost != null and material != null, "afterimage node/material missing")
			root.add_child(ghost)
			var copies := ghost.find_children("*", "Skeleton3D", true, false)
			_require(not copies.is_empty(), "afterimage skeleton missing")
			if not copies.is_empty():
				var copy := copies[0] as Skeleton3D
				_require(copy.get_bone_pose_position(0).is_equal_approx(source_pose),
					"afterimage did not copy skeleton pose")
			_require(ghost.find_children("*", "AnimationPlayer", true, false).is_empty(),
				"afterimage still contains an AnimationPlayer")
			var meshes := ghost.find_children("*", "MeshInstance3D", true, false)
			_require(not meshes.is_empty(), "afterimage meshes missing")
			for child in meshes:
				_require((child as MeshInstance3D).material_override == material,
					"afterimage mesh did not receive ghost material")
			ghost.queue_free()
	var female_actor = ACTOR.new()
	root.add_child(female_actor)
	_require(female_actor.build(entries, "asset.waywatcher_female", false, {}), "female actor build failed")
	if female_actor.anim != null:
		_require(female_actor.has_action("combat_idle") and female_actor.has_action("attack_overhead"),
			"female actor missing retargeted clips")
		_require(female_actor.height_m > 1.0, "female actor height invalid")
	female_actor.queue_free()
	# Stage-level low-quality contract: afterimages are skipped and trails carry
	# the low_quality shader flag; standard quality spawns both.
	var stage = STAGE.new()
	root.add_child(stage)
	stage.set("players", {"self": {"actor": actor, "display": Vector3.ZERO}})
	stage.set("low", true)
	stage.call("_spawn_afterimage", "self", Color("#ffe1a8"))
	_require(int((stage.get("feel_stats") as Dictionary).get("afterimages", 0)) == 0,
		"low quality should skip afterimages")
	stage.call("_launch_trail", {
		"kind": "line", "origin": Vector3.ZERO, "dir": Vector2(1, 0),
		"range": 2.0, "width": 0.4, "life": 0.3, "colors": [Color("#8fe6ff"), Color("#ffffff"), Color("#247dab")],
	})
	var low_trails: Array = stage.get("_trails")
	_require(not low_trails.is_empty(), "low quality trail did not spawn")
	if not low_trails.is_empty():
		var low_mat: ShaderMaterial = (low_trails[0] as Dictionary)["mat"]
		_require(float(low_mat.get_shader_parameter("low_quality")) == 1.0,
			"low quality trail missing shader flag")
	stage.call("_clear_feel_fx")
	stage.set("low", false)
	stage.call("_spawn_afterimage", "self", Color("#ffe1a8"))
	_require(int((stage.get("feel_stats") as Dictionary).get("afterimages", 0)) == 1,
		"standard quality afterimage did not spawn")
	stage.call("_clear_feel_fx")
	stage.queue_free()
	actor.queue_free()
	await process_frame


func _check_audio() -> void:
	var audio = AUDIO.new()
	root.add_child(audio)
	await process_frame
	_require(audio.spatial_voice_count() == 10, "spatial voice pool is not 10")
	_require(audio.play_at("hit", Vector3(3.0, 0.0, -2.0), -2.0), "spatial hit failed")
	_require(audio.play_at("warrior_half_moon", Vector3(-4.0, 0.0, 1.5), -1.0), "spatial skill failed")
	_require("hit" in audio.history and "warrior_half_moon" in audio.history,
		"spatial play did not record shared audio history")
	for cue: String in ["relic", "boss_intro", "boss_enrage", "boss_death"]:
		_require(AUDIO.KEY_CUES.has(cue), "key cue was not protected from music duck reset: " + cue)
		_require(AUDIO.CLIPS.has(cue), "boss feedback clip is missing: " + cue)
	var spatial: Variant = audio.get("_spatial")
	if spatial is Array and (spatial as Array).size() > 0:
		var first := (spatial as Array)[0] as AudioStreamPlayer3D
		_require(first != null and first.position.is_equal_approx(Vector3(3.0, 0.0, -2.0)),
			"spatial player position mismatch")
		_require(first.max_distance >= 20.0 and first.panning_strength > 0.0,
			"spatial falloff/panning not configured")
	_require(audio.play_at("unknown_clip", Vector3.ZERO), "unknown clip fallback path failed")
	audio.queue_free()
	await process_frame
