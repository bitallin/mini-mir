extends "res://trial_check.gd"

var toggled := false
var started := -1
var auto_on_tick := -1
var hold := false
var released := false
var start_x := 0.0
var start_z := 0.0
var released_tick := -1
var stable_tick := -1
var stop_x := 0.0
var stop_z := 0.0
var casts := 0


func drive(trial: Node) -> void:
	var ui: Control = trial.ui
	var state: Dictionary = trial.state
	var f: Dictionary = state.get("Field", {})
	var stick: Vector2 = ui._stick.get_global_rect().get_center()
	if started < 0:
		started = int(state.Tick)
	if int(state.Tick) - started > 260 or int(state.HP) == 0:
		push_error("Auto takeover check stopped at tick %d: %s" % [int(state.Tick), state])
		get_tree().quit(1)
		return
	if not toggled:
		if ui._auto.disabled:
			return
		toggled = true
		var point: Vector2 = ui._auto.get_global_rect().get_center()
		touch(ui, 3, point, true)
		touch(ui, 3, point, false)
		return
	if auto_on_tick < 0:
		if not f.get("Auto", false):
			return
		auto_on_tick = int(state.Tick)
		if not ui._auto.button_pressed or ui._auto_state.text != "开启":
			push_error("Auto HUD did not sync on: %s" % state)
			get_tree().quit(1)
		return
	if not hold:
		if int(state.Tick) < auto_on_tick + 22:
			return
		start_x = float(state.X)
		start_z = float(state.Z)
		var toward := Vector3(-1, 0, 0).rotated(Vector3.UP, -trial.camera.rotation.y)
		touch(ui, 1, stick + Vector2(toward.x, toward.z) * 42, true)
		hold = true
		return
	if not released:
		if f.get("Auto", false):
			if int(state.Tick) > auto_on_tick + 120:
				push_error("Manual movement did not cancel auto: %s" % state)
				get_tree().quit(1)
			return
		if ui._auto.button_pressed or ui._auto_state.text != "自动":
			push_error("Auto HUD did not sync off: %s" % state)
			get_tree().quit(1)
			return
		if Vector2(float(state.X), float(state.Z)).distance_to(Vector2(start_x, start_z)) < 0.04:
			if int(state.Tick) > auto_on_tick + 120:
				push_error("Manual movement did not move player: %s" % state)
				get_tree().quit(1)
			return
		touch(ui, 1, stick, false)
		released = true
		released_tick = int(state.Tick)
		record("takeover")
		return
	if stable_tick < 0:
		if int(state.Tick) - released_tick < 12:
			return
		stable_tick = int(state.Tick)
		stop_x = float(state.X)
		stop_z = float(state.Z)
		casts = int(f.get("Casts", 0))
		return
	if int(state.Tick) - stable_tick < 15:
		return
	if f.get("Auto", false) or ui._auto.button_pressed or ui._auto_state.text != "自动":
		push_error("Auto did not stay off: %s" % state)
		get_tree().quit(1)
		return
	if Vector2(float(state.X), float(state.Z)).distance_to(Vector2(stop_x, stop_z)) > 0.01:
		push_error("Player moved after manual release: %s" % state)
		get_tree().quit(1)
		return
	if int(f.get("Casts", 0)) != casts:
		push_error("Auto cast after taking over: %s" % state)
		get_tree().quit(1)
		return
	print("PASS auto takeover: manual stick canceled auto, HUD synced off and player stopped at tick %d (auto tick %d, move %.2f → %.2f)" % [int(state.Tick), auto_on_tick, start_x, float(state.X)])
	get_tree().quit()
