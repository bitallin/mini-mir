extends "res://trial_check.gd"

var toggled := false
var started := -1
var toggle_tick := -1
var saw_auto := false
var saw_fire := false
var saw_dodge := false


func drive(trial: Node) -> void:
	var ui: Control = trial.ui
	var state: Dictionary = trial.state
	var f: Dictionary = state.Field
	if started < 0:
		started = state.Tick
	if state.Tick - started > 500 or state.HP == 0:
		push_error("Auto field stopped at tick %d: %s" % [state.Tick, state])
		get_tree().quit(1)
		return
	if not toggled:
		if ui._auto.disabled:
			return
		toggled = true
		toggle_tick = state.Tick
		var point: Vector2 = ui._auto.get_global_rect().get_center()
		touch(ui, 3, point, true)
		touch(ui, 3, point, false)
		return
	if f.get("Auto", false):
		saw_auto = true
	if f.get("Casts", 0) > 0:
		saw_fire = true
		if f.Pack != null:
			record("auto-fire")
	if f.Pack == null and trial.motion.beast.visible:
		record("auto-elite")
	if str(state.get("Result", "")) == "dodge":
		saw_dodge = true
	if f.Pack == null and int(state.Warning) > 0 and int(state.Warning) <= 12:
		record("auto-dodge")
	if not state.Cleared:
		return
	var recorded: Array = trial.sfx.history
	var missing: Array[String] = []
	for clip: String in ["swing", "hit", "fire", "hurt", "warning", "slam", "dodge", "levelup", "loot", "pickup", "clear"]:
		if not recorded.has(clip):
			missing.append(clip)
	var ui_recorded: Array = ui.ui_audio.history
	var ui_missing: Array[String] = []
	for clip: String in ["tap", "ready"]:
		if not ui_recorded.has(clip):
			ui_missing.append(clip)
	if state.Upgraded and f.get("HasMoon", false) and not state.Loot and f.get("Auto", false) \
			and f.get("Kills", 0) == 6 and f.get("Level", 0) == 2 and f.get("XP", 0) == 50 \
			and f.get("Attack", 0) == 98 and saw_fire and saw_auto and saw_dodge and state.Round == 1 \
			and missing.is_empty() and ui_missing.is_empty():
		print("PASS auto field: auto toggle, waves dodge and clear, fire, elite, loot, Lv.2 + 50 XP at tick %d (toggle tick %d, casts %d, sfx %d)" % [state.Tick, toggle_tick, f.get("Casts", 0), recorded.size()])
		get_tree().quit()
	else:
		push_error("Auto field incomplete (missing sfx %s, ui %s, dodge %s): %s" % [str(missing), str(ui_missing), str(saw_dodge), state])
		get_tree().quit(1)
