extends Node

# Drive the same thumb controls as players. All outcomes come from the Go snapshots.
var step := 0
var checked_layout := false
var mark := 0
var saved: Dictionary = {}
var captures := ""
var hits := [0,0]
var previous_hp := 240
var saw_warning := false
var saw_movement := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--trial-frames="):
			captures = arg.trim_prefix("--trial-frames=")


func touch(ui: Control, index: int, point: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = down
	ui._input(event)


func record(tag: String) -> void:
	if captures.is_empty() or saved.has(tag):
		return
	saved[tag] = true
	await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png(captures.path_join(tag+".png"))
	if err != OK:
		push_error("Could not save trial frame " + tag)
		get_tree().quit(1)


func drive(trial: Node) -> void:
	var ui: Control = trial.ui
	var state: Dictionary = trial.state
	if not checked_layout:
		checked_layout = true
		for control in [ui._stick,ui.strike,ui._target,ui._map,ui._reward]:
			if not ui.get_rect().encloses(control.get_global_rect()):
				push_error("Trial control outside viewport: %s" % control)
				get_tree().quit(1)
				return
	var stick: Vector2 = ui._stick.get_global_rect().get_center()
	var strike: Vector2 = ui.strike.get_global_rect().get_center()
	if state.Tick > 460 or state.HP == 0:
		push_error("Trial failed at stage %d, state %s" % [step, state])
		get_tree().quit(1)
		return
	if state.EnemyHP < previous_hp:
		hits[int(state.Round)-1] += 1
	previous_hp = state.EnemyHP
	if trial.motion.warning.visible:
		saw_warning = true
	if absf(trial.motion.left_leg.rotation.x) > .02:
		saw_movement = true
	match step:
		0, 5:
			if state.Round == 1 and state.Tick < 9:
				record("approach")
				return
			if step == 5 and state.Round != 2:
				return
			var toward := Vector3(3.29,0,-1.84).normalized().rotated(Vector3.UP,-trial.camera.rotation.y)
			touch(ui, 1, stick+Vector2(toward.x,toward.z)*44, true)
			touch(ui, 2, strike, true)
			step += 1
		1, 6:
			if state.InRange:
				touch(ui,1,stick,false)
				step += 1
		2, 7:
			if state.Warning > 0 and state.Warning <= 10:
				record("windup")
			if state.EnemyHP <= 180 and state.EnemyHP > 0 and trial.motion.sparks[0].visible:
				record("strike")
			if state.Loot or state.Cleared:
				touch(ui,2,strike,false)
				step += 1
				mark = state.Tick
		3, 4:
			if state.Tick - mark >= 9:
				record("loot" if step == 3 else "equipped")
			if state.Tick - mark >= 18:
				touch(ui,2,strike,true)
				touch(ui,2,strike,false)
				step += 1
				mark = state.Tick
		8:
			if state.Tick - mark < 10:
				return
			if not (state.Cleared and state.Upgraded and not state.Loot and state.Round == 2
					and hits == [4,3] and saw_warning and saw_movement
					and trial.wardrobe.legendary[0].visible and not trial.wardrobe.common[0].visible):
				push_error("Unexpected outcome %s, hits %s" % [state,hits])
				get_tree().quit(1)
				return
			print("PASS trial: movement, windup, damage, pickup, rematch, hits ", hits)
			get_tree().quit()
