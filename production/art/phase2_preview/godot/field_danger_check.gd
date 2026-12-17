extends "res://trial_check.gd"

const FEEDBACK = preload("res://feedback_settings.gd")

var stage := 0
var start_tick := -1
var initial_hp := 0
var last_hp := -1
var saw_hurt := false
var saw_shake := false
var saw_low := false
var saw_banner := false
var down_tick := -1
var retry_tick := -1
var deaths := 0


func failure(message: String, state: Dictionary) -> void:
	push_error("%s: %s" % [message, state])
	get_tree().quit(1)


func drive(trial: Node) -> void:
	var ui: Control = trial.ui
	var state: Dictionary = trial.state
	var f: Dictionary = state.get("Field", {})
	var max_hp := int(f.get("MaxHP", 120))
	var hp := int(state.HP)
	var tick := int(state.Tick)
	var stick: Vector2 = ui._stick.get_global_rect().get_center()
	if start_tick < 0:
		start_tick = tick
		initial_hp = hp
	if ui._vignette == null:
		failure("HUD danger vignette material was not created", state)
		return
	var low_life := float(ui._vignette.get_shader_parameter("low_life"))
	var hurt := float(ui._vignette.get_shader_parameter("hurt"))
	var reduce_flash := float(ui._vignette.get_shader_parameter("reduce_flash"))
	var expected_reduce := 1.0 if bool(FEEDBACK.load_values().get("reduce_flash", false)) else 0.0
	if absf(reduce_flash - expected_reduce) > 0.01:
		failure("Reduced flash uniform %.2f expected %.2f" % [reduce_flash, expected_reduce], state)
		return
	var expected_shake := bool(FEEDBACK.load_values().get("screen_shake", true))
	var shake_offset: float = trial.camera.position.distance_to(trial._camera_base)
	if shake_offset > 0.005:
		saw_shake = true
	if not expected_shake and shake_offset > 0.0001:
		failure("Screen shake should be disabled (offset %.3f)" % shake_offset, state)
		return
	var expected_low := clampf((0.5 - float(hp) / maxf(float(max_hp), 1.0)) / 0.5, 0.0, 1.0)
	if absf(low_life - expected_low) > 0.03:
		failure("Low-life vignette %.3f did not follow hp %d/%d (expected %.3f)" % [low_life, hp, max_hp, expected_low], state)
		return
	var expected_banner := expected_low > 0.001 and hp > 0
	if bool(ui._danger_banner.visible) != expected_banner:
		failure("Low-life banner visible=%s expected=%s at hp %d/%d" % [str(ui._danger_banner.visible), str(expected_banner), hp, max_hp], state)
		return
	if last_hp >= 0 and hp < last_hp:
		if hurt <= 0.5:
			failure("HP drop did not flash hurt (%.3f)" % hurt, state)
			return
		saw_hurt = true
	if hp == 0 and last_hp != 0:
		deaths += 1
	last_hp = hp
	if tick - start_tick > 900:
		failure("Danger check timed out at stage %d" % stage, state)
		return
	if stage == 0:
		if hp != max_hp or low_life > 0.001 or hurt > 0.001:
			failure("Full life should have no danger overlay (hp %d/%d, low %.3f, hurt %.3f)" % [hp, max_hp, low_life, hurt], state)
			return
		var hero := Vector3(state.X, 0, state.Z)
		var target := Vector3(1.0, 0, -0.8)
		if hero.distance_to(target) > 0.35:
			var toward := (target - hero).normalized().rotated(Vector3.UP, -trial.camera.rotation.y)
			touch(ui, 1, stick + Vector2(toward.x, toward.z) * 42, true)
		else:
			touch(ui, 1, stick, false)
			stage = 1
		return
	if stage == 1:
		if hp > 0 and hp * 2 < max_hp and bool(ui._danger_banner.visible):
			saw_banner = true
		if hp > 0 and hp * 2 < max_hp and low_life > 0.02 and not saw_low:
			saw_low = true
			record("danger")
		if hp == 0:
			stage = 2
			down_tick = tick
			if str(ui.instruction.text).find("已倒下") < 0:
				failure("Death hint missing: %s" % ui.instruction.text, state)
				return
			record("down")
		return
	if stage == 2:
		if tick - down_tick < 30:
			return
		if low_life < 0.97:
			failure("Death should hold full danger overlay (%.3f)" % low_life, state)
			return
		if hurt > 0.05:
			failure("Hurt flash did not decay at death (%.3f)" % hurt, state)
			return
		var strike: Vector2 = ui.strike.get_global_rect().get_center()
		touch(ui, 3, strike, true)
		touch(ui, 3, strike, false)
		stage = 3
		retry_tick = tick
		return
	if stage == 3:
		if tick - retry_tick > 40:
			failure("Retry did not start next round", state)
			return
		if int(state.Round) != 2 or hp <= 0:
			return
		if hp != max_hp or low_life > 0.001 or hurt > 0.001:
			failure("Round 2 should clear danger overlay (hp %d/%d, low %.3f, hurt %.3f)" % [hp, max_hp, low_life, hurt], state)
			return
		if not saw_hurt or not saw_low or not saw_banner or deaths != 1:
			failure("Missing feedback evidence hurt=%s low=%s banner=%s deaths=%d" % [str(saw_hurt), str(saw_low), str(saw_banner), deaths], state)
			return
		if expected_shake and not saw_shake:
			failure("Expected screen shake on damage", state)
			return
		var recorded: Array = trial.sfx.history
		var missing: Array[String] = []
		for clip: String in ["hurt", "low_life", "death"]:
			if not recorded.has(clip):
				missing.append(clip)
		if not missing.is_empty():
			failure("Missing danger sound %s" % str(missing), state)
			return
		print("PASS danger field: hurt flash, low-life vignette and banner below half HP, death at tick %d and retry round 2 at tick %d (start hp %d, sfx %d)" % [down_tick, tick, initial_hp, recorded.size()])
		get_tree().quit()
