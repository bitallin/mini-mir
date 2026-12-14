extends "res://trial_check.gd"

var seen_chase := false
var seen_aoe := false
var seen_respawn := false
var seen_level := false
var seen_elite := false
var initial_tick := 0
var last_wave := 0


func tap(ui: Control, control: Control) -> void:
	var point := control.get_global_rect().get_center()
	touch(ui,3,point,true)
	touch(ui,3,point,false)


func drive(trial: Node) -> void:
	var ui: Control = trial.ui
	var state: Dictionary = trial.state
	var f: Dictionary = state.Field
	var stick: Vector2 = ui._stick.get_global_rect().get_center()
	var strike: Vector2 = ui.strike.get_global_rect().get_center()
	var hero := Vector3(state.X,0,state.Z)
	var towards := Vector3(2.14,0,-1.22)-hero
	if state.Tick > 900 or state.HP == 0:
		push_error("Field stopped at stage %d: %s" % [step,state])
		get_tree().quit(1)
		return
	if not checked_layout:
		checked_layout = true
		initial_tick = state.Tick
		for item in [ui.fire,ui.strike,ui._map,ui._target,ui._stick,ui._reward,ui.switch_gear]:
			if not ui.get_rect().encloses(item.get_global_rect()):
				push_error("Field control outside viewport: %s" % item)
				get_tree().quit(1)
				return
		if ui.fire.get_global_rect().intersects(ui.strike.get_global_rect()):
			push_error("Overlapping actions")
			get_tree().quit(1)
			return
	match step:
		0:
			record("patrol")
			if state.Tick >= initial_tick+13:
				var toward := towards.normalized().rotated(Vector3.UP,-trial.camera.rotation.y)
				touch(ui,1,stick+Vector2(toward.x,toward.z)*42,true)
				step=1
		1:
			if towards.length() <= 1.67:
				touch(ui,1,stick,false)
				step=2
		2:
			if f.Pack != null:
				if f.Respawn > 0:
					touch(ui,2,strike,false)
					return
				if f.Wave != last_wave:
					mark = state.Tick
					last_wave = f.Wave
					if last_wave == 2:
						seen_respawn = true
				var close := 0
				var damaged := 0
				for dog in f.Pack:
					if dog.Mode == "chase":
						seen_chase = true
					if dog.HP > 0 and hero.distance_to(Vector3(dog.X,0,dog.Z)) < 2.44:
						close += 1
					if dog.HP < 150:
						damaged += 1
				if state.Tick >= mark+17 and (close == 3 or state.Tick > mark+26):
					if ui.action_id == -1:
						touch(ui,2,strike,true)
					if ui.can_cast and close>0:
						tap(ui,ui.fire)
				if trial.field.ring.visible and damaged>=2:
					seen_aoe = true
					if trial.field.age >= .28:
						record("fire")
				if f.Level > 1:
					seen_level = true
					record("level")
			else:
				if trial.motion.beast.visible:
					seen_elite = true
					record("elite")
				if ui.action_id == -1:
					touch(ui,2,strike,true)
				if ui.can_cast:
					tap(ui,ui.fire)
				if state.Loot:
					touch(ui,2,strike,false)
					mark = state.Tick
					step=3
		3:
			if state.Tick > mark+10:
				tap(ui,ui.strike)
				step=4
		4:
			if state.Cleared and state.Upgraded and f.HasMoon:
				if not (f.Kills==6 and f.Level==2 and f.XP==50 and f.Attack==98 and seen_aoe
						and seen_level and seen_respawn and seen_chase and seen_elite):
					push_error("Incomplete hunt: %s" % f)
					get_tree().quit(1)
					return
				record("reward")
				mark=state.Tick
				step=5
		5:
			if state.Tick > mark+16:
				tap(ui,ui.strike)
				mark = state.Tick
				step=6
		6:
			if state.Round==2 and ui.can_swap and state.Tick>mark+12:
				record("bag")
				mark = state.Tick
				tap(ui,ui.switch_gear)
				step=7
		7:
			if not state.Upgraded and f.HasMoon and f.Attack==68 and state.Tick>mark+12:
				mark = state.Tick
				tap(ui,ui.switch_gear)
				step=8
		8:
			if state.Upgraded and f.Attack==98 and f.Level==2 and f.XP==50 and state.Tick>mark+12:
				print("PASS field: chase, fire, 2 waves, 6 kills, Lv.2 + 50 XP, elite, pickup, rematch, swap 98/68/98")
				get_tree().quit()
