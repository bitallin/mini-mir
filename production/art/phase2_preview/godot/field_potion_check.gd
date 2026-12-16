extends "res://trial_check.gd"

var stage := 0
var start_tick := -1
var initial_hp := 0
var hurt_hp := 0
var healed_hp := 0
var press_tick := -1
var heal_tick := -1
var captured := false


func drive(trial: Node) -> void:
	var ui: Control = trial.ui
	var state: Dictionary = trial.state
	var f: Dictionary = state.get("Field", {})
	var max_hp := int(f.get("MaxHP", 120))
	var hp := int(state.HP)
	var pots := int(f.get("Potions", 0))
	var stick: Vector2 = ui._stick.get_global_rect().get_center()
	if start_tick < 0:
		start_tick = int(state.Tick)
		initial_hp = hp
	if int(state.Tick) - start_tick > 700 or hp == 0:
		push_error("Potion check stopped at stage %d, tick %d: %s" % [stage, int(state.Tick), state])
		get_tree().quit(1)
		return
	if int(f.get("Healed", 0)) > 0 and not captured:
		captured = true
		record("potion")
	match stage:
		0:
			if pots != 3 or ui._potion_count.text != "3":
				push_error("Potion HUD did not start at x3: %s" % state)
				get_tree().quit(1)
				return
			if not ui.get_rect().encloses(ui._potion.get_global_rect()):
				push_error("Potion control outside viewport")
				get_tree().quit(1)
				return
			if not ui._potion.disabled:
				push_error("Full life should not allow drinking")
				get_tree().quit(1)
				return
			stage = 1
		1:
			var hero := Vector3(state.X, 0, state.Z)
			var target := Vector3(1.0, 0, -0.8)
			if hero.distance_to(target) > 0.35 and hp == initial_hp:
				var toward := (target - hero).normalized().rotated(Vector3.UP, -trial.camera.rotation.y)
				touch(ui, 1, stick + Vector2(toward.x, toward.z) * 42, true)
			else:
				touch(ui, 1, stick, false)
				stage = 2
		2:
			if hp > 70:
				return
			if pots != 3:
				push_error("Unexpected potion count before use: %d" % pots)
				get_tree().quit(1)
				return
			if ui._potion.disabled:
				push_error("Damaged player cannot drink potion: hp=%d" % hp)
				get_tree().quit(1)
				return
			if not trial.sfx.history.has("hurt"):
				push_error("Damage did not trigger hurt sound: %s" % str(trial.sfx.history))
				get_tree().quit(1)
				return
			hurt_hp = hp
			press_tick = int(state.Tick)
			var point: Vector2 = ui._potion.get_global_rect().get_center()
			touch(ui, 3, point, true)
			touch(ui, 3, point, false)
			stage = 3
		3:
			if int(state.Tick) > press_tick + 30:
				push_error("Potion request was not applied: %s" % state)
				get_tree().quit(1)
				return
			if pots == 3:
				return
			if pots != 2:
				push_error("Potion count after use: %d" % pots)
				get_tree().quit(1)
				return
			if hp <= hurt_hp:
				push_error("Potion did not heal: hp=%d before=%d" % [hp, hurt_hp])
				get_tree().quit(1)
				return
			if ui._potion_count.text != "2":
				push_error("HUD count did not follow snapshot: %s" % ui._potion_count.text)
				get_tree().quit(1)
				return
			if not trial.sfx.history.has("heal"):
				push_error("Potion did not trigger heal sound: %s" % str(trial.sfx.history))
				get_tree().quit(1)
				return
			if not captured:
				captured = true
				record("potion")
			healed_hp = hp
			heal_tick = int(state.Tick)
			if int(f.get("PotionCD", 0)) <= 0 or not ui._potion.disabled:
				push_error("Cooldown did not lock potion: %s" % state)
				get_tree().quit(1)
				return
			stage = 4
		4:
			var hero := Vector3(state.X, 0, state.Z)
			var safe := Vector3(-2.4, 0, 1.4)
			if hero.distance_to(safe) > 0.25:
				var toward := (safe - hero).normalized().rotated(Vector3.UP, -trial.camera.rotation.y)
				touch(ui, 1, stick + Vector2(toward.x, toward.z) * 42, true)
			else:
				touch(ui, 1, stick, false)
			if int(f.get("PotionCD", 0)) > 0:
				return
			if pots != 2 or ui._potion_count.text != "2":
				push_error("Potion count changed after cooldown: %s" % state)
				get_tree().quit(1)
				return
			if hp >= max_hp:
				push_error("Unexpected full life during cooldown check: %d / %d" % [hp, max_hp])
				get_tree().quit(1)
				return
			if ui._potion.disabled:
				push_error("Potion did not unlock after cooldown: %s" % state)
				get_tree().quit(1)
				return
			print("PASS potion field: hp %d → %d, ×3 → ×%d, HUD count + 20-tick cooldown lock at tick %d (press tick %d, heal tick %d, sfx %s)" % [hurt_hp, healed_hp, pots, int(state.Tick), press_tick, heal_tick, str(trial.sfx.history.slice(-3))])
			get_tree().quit()
