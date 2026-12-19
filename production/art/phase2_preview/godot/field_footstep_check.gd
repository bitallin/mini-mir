extends "res://trial_check.gd"

const FOOTSTEPS := preload("res://footsteps.gd")
const STONE_TARGET := Vector3(1.5, 0.0, 0.85)
const GRASS_TARGET := Vector3(1.5, 0.0, -2.6)

var stage := 0
var start_tick := -1
var stage_tick := 0
var idle_count := 0


func fail(message: String, state: Dictionary) -> void:
	push_error(message + ": " + str(state))
	get_tree().quit(1)


func count_prefix(history: Array, prefix: String) -> int:
	var total := 0
	for clip: String in history:
		if clip.begins_with(prefix):
			total += 1
	return total


func alternates(history: Array, prefix: String) -> bool:
	var previous := ""
	for clip: String in history:
		if not clip.begins_with(prefix):
			continue
		if clip == previous:
			return false
		previous = clip
	return true


func drive(trial: Node) -> void:
	var ui: Control = trial.ui
	var state: Dictionary = trial.state
	var tick := int(state.Tick)
	if start_tick < 0:
		start_tick = tick
		if trial.footsteps == null:
			fail("Footsteps node was not created", state)
			return
		if trial.footsteps.STREAMS.size() != FOOTSTEPS.STREAMS.size():
			fail("Expected %d footstep clips, got %d" %
				[FOOTSTEPS.STREAMS.size(), trial.footsteps.STREAMS.size()], state)
			return
	if tick - start_tick > 360 or int(state.HP) == 0:
		fail("Footstep check stopped at stage %d" % stage, state)
		return
	var stick: Vector2 = ui._stick.get_global_rect().get_center()
	match stage:
		0:
			var hero := Vector3(state.X, 0.0, state.Z)
			var offset := STONE_TARGET - hero
			if offset.length() <= 0.22:
				touch(ui, 1, stick, false)
				var stones := count_prefix(trial.footsteps.history, "step_stone_")
				var grass := count_prefix(trial.footsteps.history, "step_grass_")
				if stones < 2 or grass != 0:
					fail("Road walk expected >=2 stone steps and no grass, got %d stone, %d grass (%s)" %
						[stones, grass, str(trial.footsteps.history)], state)
					return
				stage_tick = tick
				stage = 1
				return
			var toward := offset.normalized().rotated(Vector3.UP, -trial.camera.rotation.y)
			touch(ui, 1, stick + Vector2(toward.x, toward.z) * 42, true)
		1:
			if tick - stage_tick < 8:
				return
			idle_count = trial.footsteps.history.size()
			stage_tick = tick
			stage = 2
		2:
			if tick - stage_tick < 20:
				return
			if trial.footsteps.history.size() != idle_count:
				fail("Stationary hero emitted footsteps: %s" %
					str(trial.footsteps.history.slice(idle_count)), state)
				return
			if trial.motion.hero.position.distance_to(Vector3(state.X, 0.0, state.Z)) > 0.08:
				fail("Hero did not settle while idle: %s vs %s/%s" %
					[str(trial.motion.hero.position), str(state.X), str(state.Z)], state)
				return
			stage_tick = tick
			stage = 3
		3:
			var hero := Vector3(state.X, 0.0, state.Z)
			var offset := GRASS_TARGET - hero
			if offset.length() <= 0.25:
				touch(ui, 1, stick, false)
				var stones := count_prefix(trial.footsteps.history, "step_stone_")
				var grass := count_prefix(trial.footsteps.history, "step_grass_")
				if grass < 2 or stones < 2:
					fail("Verge walk expected stone and grass steps, got %d stone, %d grass (%s)" %
						[stones, grass, str(trial.footsteps.history)], state)
					return
				if not alternates(trial.footsteps.history, "step_stone_") or \
						not alternates(trial.footsteps.history, "step_grass_"):
					fail("Footstep variants did not alternate: %s" % str(trial.footsteps.history), state)
					return
				for clip: String in trial.footsteps.history:
					if not FOOTSTEPS.STREAMS.has(clip):
						fail("Unexpected footstep clip %s" % clip, state)
						return
				print("PASS footstep field: %d stone, %d grass steps, silent while idle (%s)" %
					[stones, grass, str(trial.footsteps.history)])
				get_tree().quit()
				return
			var toward := offset.normalized().rotated(Vector3.UP, -trial.camera.rotation.y)
			touch(ui, 1, stick + Vector2(toward.x, toward.z) * 42, true)
