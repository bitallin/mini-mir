extends "res://trial_check.gd"

var toggled := false
var started := -1
var toggle_tick := -1
var clear_tick := -1
var saw_wait := false


func drive(trial: Node) -> void:
	var ui: Control = trial.ui
	var state: Dictionary = trial.state
	var f: Dictionary = state.get("Field", {})
	if started < 0:
		started = int(state.Tick)
	if int(state.Tick) - started > 600 or int(state.HP) == 0:
		push_error("Auto loop check stopped at tick %d: %s" % [int(state.Tick), state])
		get_tree().quit(1)
		return
	if not toggled:
		if ui._auto.disabled:
			return
		toggled = true
		toggle_tick = int(state.Tick)
		var point: Vector2 = ui._auto.get_global_rect().get_center()
		touch(ui, 3, point, true)
		touch(ui, 3, point, false)
		return
	if state.Cleared and int(state.Round) == 1:
		if clear_tick < 0:
			clear_tick = int(state.Tick)
		if not (state.Upgraded and f.get("HasMoon", false) and f.get("Auto", false)
				and int(f.get("Kills", 0)) == 6 and int(f.get("Level", 0)) == 2
				and int(f.get("XP", 0)) == 50 and int(f.get("Attack", 0)) == 98):
			push_error("Auto loop first clear invalid: %s" % state)
			get_tree().quit(1)
			return
		var wait := int(f.get("AutoWait", 0))
		if wait > 0:
			saw_wait = true
			if wait < 50:
				record("loop-wait")
			if int(state.Tick) > clear_tick + 80:
				push_error("Auto loop did not retry within 80 ticks: %s" % state)
				get_tree().quit(1)
				return
		return
	if clear_tick < 0:
		return
	if int(state.Round) == 2:
		var reasons: Array[String] = []
		if int(state.Tick) - clear_tick < 55:
			reasons.append("retried too early")
		if not saw_wait:
			reasons.append("no countdown seen")
		if not f.get("Auto", false):
			reasons.append("auto off")
		if not state.Upgraded or not f.get("HasMoon", false):
			reasons.append("gear not kept")
		if f.get("Pack") == null:
			reasons.append("no next wave")
		if int(f.get("Kills", 0)) != 0 or int(f.get("Level", 0)) != 2 or int(f.get("XP", 0)) != 50 or int(f.get("Attack", 0)) != 98:
			reasons.append("round 2 progress")
		if int(f.get("MaxHP", 0)) != 140 or int(state.HP) != 140 or int(f.get("Potions", 0)) != 3:
			reasons.append("refill")
		if int(f.get("AutoWait", 0)) != 0:
			reasons.append("stale countdown")
		if ui._potion_count.text != "3":
			reasons.append("HUD potion count")
		if not trial.sfx.history.has("clear"):
			reasons.append("no clear sound")
		if not reasons.is_empty():
			push_error("Auto loop round 2 invalid %s: %s" % [str(reasons), state])
			get_tree().quit(1)
			return
		print("PASS auto loop field: 60-tick retry countdown, Round 2 ready at tick %d (clear tick %d, toggle tick %d, auto %s)" % [int(state.Tick), clear_tick, toggle_tick, str(f.get("Auto"))])
		get_tree().quit()
