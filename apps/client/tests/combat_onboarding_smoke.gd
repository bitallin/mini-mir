extends SceneTree

const ONBOARDING := preload("res://combat/combat_onboarding.gd")
const SAVE_PATH := "user://combat_onboarding_smoke.cfg"

var errors: Array[String] = []


func _initialize() -> void:
	await process_frame
	ONBOARDING.save_path_override = SAVE_PATH
	_remove_save()
	_check_full_journey()
	_check_snapshot_enrage_path()
	_check_dismiss_restart_and_isolation()
	_remove_save()
	ONBOARDING.save_path_override = ""
	if errors.is_empty():
		print("PASS combat onboarding")
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)


func _remove_save() -> void:
	var absolute := ProjectSettings.globalize_path(SAVE_PATH)
	if FileAccess.file_exists(SAVE_PATH) or FileAccess.file_exists(absolute):
		DirAccess.remove_absolute(absolute)


func _context(character_id: String) -> Dictionary:
	return {"self_id": character_id}


func _complete_through_roles(o, character_id: String) -> void:
	o.observe_context({"self_id": character_id, "moving": true, "selected_target": "monster.1"})
	o.observe({"kind": "hit", "source": character_id, "skill": ""}, _context(character_id))
	o.observe({"kind": "telegraph", "source": "monster.1"}, _context(character_id))
	o.observe({"kind": "dodge", "target": character_id}, _context(character_id))
	o.observe({"kind": "use", "source": character_id, "reason": "used"}, _context(character_id))
	o.observe({"kind": "pickup", "source": character_id}, _context(character_id))
	o.observe({"kind": "equip", "source": character_id}, _context(character_id))
	o.observe({"kind": "break", "source": character_id, "reason": "broken"}, _context(character_id))
	o.observe({"kind": "skill_learn", "source": character_id}, _context(character_id))
	o.observe({"kind": "skill_assign", "source": character_id, "skill": "skill.iron_vow"}, _context(character_id))
	o.observe({"kind": "moonlight", "source": character_id, "reason": "burst"}, _context(character_id))
	o.observe({}, {"self_id": character_id, "seen_roles": ["guard", "hunter", "caster", "captain"]})


func _check_full_journey() -> void:
	var o = ONBOARDING.new()
	o.configure("alpha")
	_check(o.active() and o.step_index == 0 and o.progress_label() == "1/10", "onboarding did not start at step 1")
	_check(String(o.current_step().get("id", "")) == "move_engage", "unexpected first onboarding step")
	o.observe_context({"self_id": "alpha", "moving": false, "selected_target": ""})
	_check(o.step_index == 0, "idle context advanced movement step")
	o.observe_context({"self_id": "alpha", "moving": true})
	_check(o.step_index == 0, "moving alone advanced before engaging a target")
	o.observe_context({"self_id": "alpha", "selected_target": "monster.1"})
	_check(o.step_index == 1, "move/engage did not advance to basic attack")
	o.observe({"kind": "hit", "source": "monster.1", "skill": ""}, _context("alpha"))
	_check(o.step_index == 1, "enemy hit counted as the player's basic attack")
	o.observe({"kind": "hit", "source": "alpha", "skill": "skill.iron_vow"}, _context("alpha"))
	_check(o.step_index == 1, "skill hit counted as a basic attack")
	o.observe({"kind": "hit", "source": "alpha", "skill": ""}, _context("alpha"))
	_check(o.step_index == 2, "basic attack did not advance")
	o.observe({"kind": "telegraph", "source": "monster.1"}, _context("alpha"))
	_check(o.step_index == 2, "telegraph alone advanced without a dodge")
	o.observe({"kind": "dodge", "target": "alpha"}, _context("alpha"))
	_check(o.step_index == 3, "telegraph then dodge did not advance")
	o.observe({"kind": "use", "source": "alpha", "reason": "duplicate"}, _context("alpha"))
	_check(o.step_index == 3, "duplicate potion acknowledgement advanced")
	o.observe({"kind": "use", "source": "alpha", "reason": "used"}, _context("alpha"))
	_check(o.step_index == 4, "potion use did not advance")
	o.observe({"kind": "pickup", "source": "alpha"}, _context("alpha"))
	_check(o.step_index == 4, "pickup alone advanced before equipping")
	o.observe({"kind": "equip", "source": "alpha"}, _context("alpha"))
	_check(o.step_index == 5, "pickup and equip did not advance")
	o.observe({"kind": "break", "source": "alpha", "reason": "recovered"}, _context("alpha"))
	_check(o.step_index == 5, "poise recovery counted as a break")
	o.observe({"kind": "break", "source": "alpha", "reason": "broken"}, _context("alpha"))
	_check(o.step_index == 6, "poise break did not advance")
	o.observe({"kind": "skill_learn", "source": "alpha"}, _context("alpha"))
	_check(o.step_index == 6, "learning alone advanced before assigning")
	o.observe({"kind": "skill_assign", "source": "alpha", "skill": ""}, _context("alpha"))
	_check(o.step_index == 6, "empty skill assignment advanced")
	o.observe({"kind": "skill_assign", "source": "alpha", "skill": "skill.iron_vow"}, _context("alpha"))
	_check(o.step_index == 7, "learn and assign did not advance")
	o.observe({"kind": "moonlight", "source": "alpha", "reason": "gain"}, _context("alpha"))
	_check(o.step_index == 7, "moonlight gain counted as liberation")
	o.observe({"kind": "moonlight", "source": "alpha", "reason": "burst"}, _context("alpha"))
	_check(o.step_index == 8, "moonlight liberation did not advance")
	o.observe({}, {"self_id": "alpha", "seen_roles": ["guard", "hunter", "caster"]})
	_check(o.step_index == 8, "three of four ecology roles advanced")
	o.observe({}, {"self_id": "alpha", "seen_roles": ["captain"]})
	_check(o.step_index == 9, "four ecology roles did not advance")
	o.observe({"kind": "enrage", "source": "monster.boss"}, _context("alpha"))
	_check(o.completed and not o.active() and o.step_index == 10 and o.progress_label() == "10/10",
		"boss enrage event did not complete onboarding")


func _check_snapshot_enrage_path() -> void:
	var o = ONBOARDING.new()
	o.configure("context_hero")
	_complete_through_roles(o, "context_hero")
	_check(o.step_index == 9 and o.active(), "helper did not reach boss enrage step")
	o.observe_context({"self_id": "context_hero", "boss_enraged": false})
	_check(o.step_index == 9 and o.active(), "false enraged context advanced boss step")
	o.observe_context({"self_id": "context_hero", "boss_enraged": true})
	_check(o.completed and not o.active(), "enraged snapshot context did not complete onboarding")


func _check_dismiss_restart_and_isolation() -> void:
	var d = ONBOARDING.new()
	d.configure("dismiss_hero")
	d.dismiss()
	_check(not d.active() and d.dismissed and d.current_step().is_empty(), "dismiss did not hide onboarding")
	d.observe_context({"moving": true, "selected_target": "monster.1"})
	_check(d.step_index == 0, "dismissed onboarding kept collecting progress")
	var reloaded = ONBOARDING.new()
	reloaded.configure("dismiss_hero")
	_check(reloaded.dismissed and not reloaded.active(), "dismissed state did not persist")
	reloaded.restart()
	_check(reloaded.active() and reloaded.step_index == 0 and not reloaded.dismissed and not reloaded.completed,
		"restart did not restore onboarding")
	var restarted = ONBOARDING.new()
	restarted.configure("dismiss_hero")
	_check(restarted.active() and restarted.step_index == 0 and not restarted.dismissed,
		"restarted state did not persist")

	var beta = ONBOARDING.new()
	beta.configure("beta")
	_check(beta.active() and beta.step_index == 0, "second character inherited first character's progress")
	beta.observe_context({"self_id": "beta", "moving": true, "selected_target": "monster.1"})
	_check(beta.step_index == 1, "second character did not save its own step")
	var beta_reloaded = ONBOARDING.new()
	beta_reloaded.configure("beta")
	_check(beta_reloaded.step_index == 1 and beta_reloaded.active(), "new instance did not restore per-character step")
	var alpha_reloaded = ONBOARDING.new()
	alpha_reloaded.configure("alpha")
	_check(alpha_reloaded.completed and alpha_reloaded.step_index == 10 and not alpha_reloaded.active(),
		"completed progress was overwritten by another character")
