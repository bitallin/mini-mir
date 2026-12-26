extends SceneTree

# Headless acceptance for the unified warrior attack system:
#   * data-driven attack catalog (one overhead slash for basics + every
#     non-displacement attack skill, dedicated gestures only for dash/stances)
#   * Attack Cycle clock (phases, impact tick, replacement, abort, seek)
#   * actor + AnimationTree phase states (raise -> hold -> strike -> recover),
#     pose regression guard for the apex raise / contact cut, single-play lock
#     and impact timing under attack-speed scaling.

const CATALOG = preload("res://combat/combat_attack_catalog.gd")
const CYCLE = preload("res://combat/combat_attack_cycle.gd")
const ACTOR = preload("res://combat/combat_actor.gd")
const ASSETS := "res://generated/assets.json"
const BUNDLE := "res://generated/maps.json"

var _failed := false
var _skill_defs: Dictionary = {}


func _initialize() -> void:
	await process_frame
	var parsed_bundle: Variant = JSON.parse_string(FileAccess.get_file_as_string(BUNDLE))
	if parsed_bundle is Dictionary:
		var character: Variant = (parsed_bundle as Dictionary).get("character", {})
		if character is Dictionary:
			var raw: Variant = (character as Dictionary).get("skills", {})
			if raw is Dictionary:
				_skill_defs = raw
	_check_catalog()
	_check_clock()
	await _check_actor()
	if _failed:
		quit(1)
		return
	print("PASS attack cycle smoke: catalog, clock, AnimationTree phases, pose guard, single-play lock")
	quit(0)


func _require(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)


func _near(a: float, b: float, eps := 1e-4) -> bool:
	return absf(a - b) <= eps


func _check_catalog() -> void:
	_require(not _skill_defs.is_empty(), "character skill table missing from bundle")
	_require(CATALOG.BASIC_ACTION == "attack_overhead", "basic action id changed")
	_require(_near(CATALOG.CLIP_RAISE_END_S, 0.1) and _near(CATALOG.CLIP_STRIKE_START_S, 4.0 / 30.0)
		and _near(CATALOG.CLIP_CONTACT_S, 0.2) and _near(CATALOG.CLIP_RECOVER_END_S, 0.8),
		"clip phase boundaries drifted from the authored beats")
	# Every attack skill reuses the base slash; only dash + stances own gestures.
	for skill_id: String in _skill_defs.keys():
		var skill_def: Dictionary = _skill_defs[skill_id]
		if String(skill_def.get("kind", "active")) == "passive":
			continue
		var effect := String(skill_def.get("effect", "damage"))
		var action := CATALOG.action_for(skill_id)
		if effect == "dash" or effect == "toggle" or effect == "buff":
			_require(action != CATALOG.BASIC_ACTION, "utility/dash skill should own a gesture: " + skill_id)
			_require(action == String(CATALOG.DEDICATED_ACTIONS.get(skill_id, "")),
				"dedicated action missing for " + skill_id)
		else:
			_require(action == CATALOG.BASIC_ACTION, "attack skill must reuse attack_overhead: " + skill_id)
			_require(CATALOG.attaches_to_attack(skill_id, skill_def), "attack skill must attach to attack: " + skill_id)
			_require(not skill_def.has("cast_ticks") and not skill_def.has("impact_ticks"),
				"attack-attached skill must not define own cast timing: " + skill_id)
			var probe: Dictionary = CATALOG.profile_for(skill_id, skill_def, 18, 4, 0)
			_require(int(probe.total_ticks) == 18 and int(probe.impact_ticks) == 4,
				"attack-attached skill must inherit basic swing window: " + skill_id)
			var hasted: Dictionary = CATALOG.profile_for(skill_id, skill_def, 18, 4, 100)
			_require(int(hasted.total_ticks) == 9 and int(hasted.impact_ticks) == 4,
				"attack-attached skill must scale with attack speed: " + skill_id)
	# Attack-speed curve mirrors Go combat.effectiveSwingTicks.
	_require(CATALOG.effective_swing_ticks(18, 0) == 18, "base swing ticks mismatch")
	_require(CATALOG.effective_swing_ticks(18, 100) == 9, "attack speed +100 should halve swing")
	# Non-positive attack speed leaves the base swing untouched (same as Go).
	_require(CATALOG.effective_swing_ticks(24, -25) == 24 and CATALOG.effective_swing_ticks(24, 0) == 24,
		"non-positive attack speed should keep base swing")
	_require(CATALOG.effective_swing_ticks(18, 5000) == CATALOG.MIN_SWING_TICKS, "swing floor violated")
	# Profiles must tile the authoritative window with exact clip coverage.
	var cases: Array = []
	for speed in [-25, 0, 25, 50, 100]:
		cases.append(["", {}, 24, 4, speed, 0, 0])
	for skill_id: String in _skill_defs.keys():
		cases.append([skill_id, _skill_defs[skill_id], 24, 4, 0, 0, 0])
	# Server-provided authoritative fields override local defaults.
	cases.append(["", {}, 24, 4, 100, 9, 6])
	for entry in cases:
		var skill_id := String(entry[0])
		var profile: Dictionary = CATALOG.profile_for(String(entry[0]), entry[1], int(entry[2]), int(entry[3]),
			int(entry[4]), int(entry[5]), int(entry[6]))
		var label := "%s@%s" % [skill_id if not skill_id.is_empty() else "basic", str(entry[4])]
		var cycle_s := float(profile.cycle_s)
		var impact_s := float(profile.impact_s)
		_require(_near(cycle_s, float(profile.total_ticks) * 0.05), label + ": cycle_s not on tick grid")
		_require(_near(impact_s, float(profile.impact_ticks) * 0.05), label + ": impact_s not on tick grid")
		_require(impact_s > 0.0 and impact_s < cycle_s, label + ": impact outside cycle")
		var segments: Array = profile.segments
		_require(not segments.is_empty(), label + ": no segments")
		var cursor := 0.0
		var saw_impact := false
		for segment: Dictionary in segments:
			_require(_near(float(segment.start_s), cursor), label + ": segment gap before " + String(segment.name))
			_require(_near(float(segment.end_s), float(segment.start_s) + float(segment.length_s)),
				label + ": segment end mismatch " + String(segment.name))
			var clip_span := float(segment.clip_end_s) - float(segment.clip_start_s)
			var covered := float(segment.length_s) * float(segment.speed)
			if String(profile.action) == CATALOG.BASIC_ACTION:
				_require(clip_span > 0.0, label + ": negative clip span in " + String(segment.name))
				if String(segment.name) == "recover":
					_require(covered <= clip_span + 1e-4 and float(segment.speed) <= CATALOG.MAX_RECOVERY_SPEED + 1e-4,
						label + ": recovery playback exceeds cap")
				else:
					_require(_near(covered, clip_span, 0.005), label + ": %s speed %.4f does not cover clip span %.4f" % [
						String(segment.name), float(segment.speed), clip_span])
			cursor = float(segment.end_s)
			if String(segment.phase) == "strike":
				saw_impact = true
				_require(_near(float(segment.end_s), impact_s), label + ": strike must end on impact tick")
		_require(_near(cursor, cycle_s), label + ": segments do not tile the cycle")
		if bool(profile.uses_overhead):
			_require(saw_impact, label + ": overhead profile missing strike segment")
			_require(_near(float(profile.strike_time_s) + float(profile.strike_s), impact_s),
				label + ": strike start/end inconsistent")
		else:
			_require(not saw_impact, label + ": dedicated gesture must not fake a strike phase")
	# Server authoritative swing fields drive the cycle when present.
	var authoritative: Dictionary = CATALOG.profile_for("", {}, 24, 4, 0, 14, 6)
	_require(int(authoritative.total_ticks) == 14 and int(authoritative.impact_ticks) == 6,
		"authoritative swing fields were not honoured")
	_require(_near(float(authoritative.cycle_s), 0.7) and _near(float(authoritative.impact_s), 0.3),
		"authoritative tick timing mismatch")
	# Buffered-cancel / buffer windows mirror the server rules.
	_require(CATALOG.in_buffer_window(6) and not CATALOG.in_buffer_window(7) and not CATALOG.in_buffer_window(0),
		"input buffer window mismatch")
	_require(CATALOG.can_cancel_recovery(2, true) and not CATALOG.can_cancel_recovery(2, false)
		and not CATALOG.can_cancel_recovery(3, true), "recovery cancel window mismatch")


func _check_clock() -> void:
	var profile: Dictionary = CATALOG.profile_for("", {}, 24, 4, 0)
	var clock: RefCounted = CYCLE.new()
	var log: Array = []
	clock.phase_changed.connect(func(phase: String) -> void: log.append("phase:" + phase))
	clock.impact_reached.connect(func() -> void: log.append("impact"))
	clock.finished.connect(func() -> void: log.append("finished"))
	clock.aborted.connect(func(reason: String) -> void: log.append("aborted:" + reason))
	clock.start(profile)
	_require(clock.active, "clock did not start")
	_require(clock.phase_at_time(0.0) == "windup", "clock should begin in windup")
	var step := 1.0 / 240.0
	var t := 0.0
	var impact_at := -1.0
	var finish_at := -1.0
	while t < 1.4 and clock.active:
		clock.advance(step)
		t += step
		if impact_at < 0.0 and int(clock.impact_count) > 0:
			impact_at = t
		if finish_at < 0.0 and int(clock.completed_count) > 0:
			finish_at = t
		if t > 0.15 and t < 0.19:
			_require(clock.phase_at_time(t) == "strike", "clock not in strike phase at %.3f" % t)
		if t > 0.3:
			_require(clock.phase_at_time(t) == "recovery", "clock not in recovery at %.3f" % t)
	_require(absf(impact_at - float(profile.impact_s)) <= step * 1.5, "impact tick drifted: %.4f" % impact_at)
	_require(absf(finish_at - float(profile.cycle_s)) <= step * 1.5, "finish tick drifted: %.4f" % finish_at)
	_require(int(clock.impact_count) == 1 and int(clock.started_count) == 1 and int(clock.completed_count) == 1,
		"clock counters wrong after one cycle")
	_require(log.count("impact") == 1 and log.count("finished") == 1, "clock emitted duplicate events")
	# Replacement mid-flight aborts without a stale impact or finish.
	var replaced: RefCounted = CYCLE.new()
	var events: Array = []
	replaced.aborted.connect(func(reason: String) -> void: events.append("abort:" + reason))
	replaced.impact_reached.connect(func() -> void: events.append("impact"))
	replaced.finished.connect(func() -> void: events.append("finished"))
	replaced.start(profile)
	replaced.advance(0.2)
	_require(int(replaced.impact_count) == 1, "first cycle should have landed its impact")
	var fast: Dictionary = CATALOG.profile_for("", {}, 24, 4, 100)
	replaced.start(fast)
	_require(int(replaced.started_count) == 2 and int(replaced.replaced_count) == 1, "replacement counters wrong")
	var t2 := 0.0
	while t2 < float(fast.cycle_s) + 0.1 and replaced.active:
		replaced.advance(1.0 / 240.0)
		t2 += 1.0 / 240.0
	_require(events.count("abort:replaced") == 1, "replacement should abort exactly once")
	_require(events.count("impact") == 2, "replacement should land exactly one more impact")
	_require(events.count("finished") == 1, "replacement should finish exactly once")
	_require(int(replaced.started_count) == 2, "replacement restarted animation")
	# Abort before impact must never emit impact.
	var aborted: RefCounted = CYCLE.new()
	var early: Array = []
	aborted.impact_reached.connect(func() -> void: early.append("impact"))
	aborted.aborted.connect(func(reason: String) -> void: early.append(reason))
	aborted.start(profile)
	aborted.advance(0.08)
	aborted.abort("interrupted")
	_require(early == ["interrupted"], "abort-before-impact emitted unexpected events: %s" % str(early))
	_require(int(aborted.impact_count) == 0 and int(aborted.aborted_count) == 1, "abort counters wrong")
	# seek() is used by slow-motion scrubbing: landing past impact emits it once.
	var sought: RefCounted = CYCLE.new()
	var seeks: Array = []
	sought.impact_reached.connect(func() -> void: seeks.append("impact"))
	sought.phase_changed.connect(func(phase: String) -> void: seeks.append(phase))
	sought.start(profile)
	sought.seek(0.5)
	_require(seeks.count("impact") == 1 and sought.phase_at_time(0.5) == "recovery", "seek did not resolve impact/recovery")


func _model_pose(actor: Variant) -> Dictionary:
	var skeleton := actor.get("_skeleton") as Skeleton3D
	if skeleton == null:
		return {}
	var hand := skeleton.get_bone_global_pose(skeleton.find_bone("hand_r")).origin
	var weapon := skeleton.get_bone_global_pose(skeleton.find_bone("weapon_r"))
	# weapon_r rest axis +Y (Godot) / +Z (Blender) is the blade direction; the
	# weapon mesh extends along it from the grip toward the tip.
	var blade := (weapon.basis * Vector3(0.0, 1.0, 0.0)).normalized()
	return {"hand_y": hand.y, "hand_z": hand.z, "blade": blade}


func _check_weapon_carry(entries: Dictionary, asset: String) -> void:
	var actor := ACTOR.new()
	root.add_child(actor)
	if not actor.build(entries, asset, false, {}):
		_require(false, "could not test weapon carry for " + asset)
		actor.free()
		return
	actor.set_manual_mode(true)
	var last := Vector3.ZERO
	for action in ["idle", "move", "run", "combat_idle"]:
		actor.play_loop(action)
		var low := 1.0
		var high := -1.0
		# Sample a full loop after the transition, including the first frame
		# of each switch in the continuity check.
		for frame in 12 + ceili(actor.action_length(action) * 60.0):
			actor.manual_advance(1.0 / 60.0)
			var blade: Vector3 = _model_pose(actor).blade
			if last != Vector3.ZERO:
				_require(last.angle_to(blade) < deg_to_rad(15.0), asset + " blade snapped in " + action)
			last = blade
			if frame >= 12:
				low = minf(low, blade.y)
				high = maxf(high, blade.y)
		_require(high - low > 0.025, asset + " blade locked in " + action)
		if action in ["idle", "combat_idle"]:
			_require(low > 0.2, asset + " should hold the blade up in " + action)
		else:
			_require(low > -0.3 and high < 0.1, asset + " should carry low in " + action)
	actor.free()


func _check_actor() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ASSETS))
	_require(parsed is Dictionary, "asset catalog missing")
	if not parsed is Dictionary:
		return
	var entries: Dictionary = (parsed as Dictionary).get("assets", {})
	for asset in ["asset.waywatcher", "asset.waywatcher_female"]:
		_check_weapon_carry(entries, asset)
	var actor: Variant = ACTOR.new()
	root.add_child(actor)
	_require(actor.build(entries, "asset.waywatcher", false, {}), "actor build failed")
	if actor.anim_tree == null:
		_require(false, "actor has no AnimationTree")
		actor.queue_free()
		return
	var machine := actor.anim_tree.tree_root as AnimationNodeStateMachine
	_require(machine != null, "AnimationTree root is not a state machine")
	for state in ["AttackRaise", "AttackHold", "AttackStrike", "AttackRecover", "attack_overhead",
			"skill_wild_charge", "skill_iron_vow", "skill_battle_trance", "combat_idle"]:
		_require(machine != null and machine.has_node(state), "AnimationTree state missing: " + state)
	actor.set_manual_mode(true)
	await process_frame
	actor.play_loop("combat_idle", 1.0)
	for _i in 12:
		actor.manual_advance(1.0 / 60.0)
	var idle_pose: Dictionary = _model_pose(actor)
	_require(not idle_pose.is_empty(), "actor skeleton unavailable")

	# 1) Phase states follow the cycle and poses match the authored beats.
	var profile: Dictionary = CATALOG.profile_for("", {}, 24, 4, 0)
	var events: Array = []
	actor.attack_impact.connect(func(action: String) -> void: events.append("impact:" + action))
	actor.attack_finished.connect(func(action: String) -> void: events.append("finished:" + action))
	_require(actor.begin_attack_cycle(profile), "basic cycle refused")
	var raise_s := float(profile.raise_s)
	var hold_end := raise_s + float(profile.hold_s)
	var impact_s := float(profile.impact_s)
	var cycle_s := float(profile.cycle_s)
	var step := 1.0 / 240.0
	var t := 0.0
	var states: Array = []
	var impact_clock := -1.0
	var apex_pose: Dictionary = {}
	var apex_error := step * 0.6
	var contact_pose: Dictionary = {}
	var contact_error := step * 0.6
	while t < cycle_s + 0.1 and actor.attack_active:
		actor.manual_advance(step)
		t += step
		var state := String(actor.current_tree_state())
		if states.is_empty() or states[-1] != state:
			states.append(state)
		if impact_clock < 0.0 and not events.is_empty():
			impact_clock = t
		if apex_pose.is_empty() and absf(t - 0.115) < apex_error:
			apex_error = absf(t - 0.115)
			apex_pose = _model_pose(actor)
		if contact_pose.is_empty() and absf(t - (impact_s + 1.0 / 120.0)) < contact_error:
			contact_error = absf(t - (impact_s + 1.0 / 120.0))
			contact_pose = _model_pose(actor)
		if absf(t - (raise_s + 0.01)) < step * 0.6:
			_require(state == "AttackHold" or state == "AttackStrike", "expected hold/strike after raise, got " + state)
		if absf(t - (hold_end + 0.01)) < step * 0.6:
			_require(state == "AttackStrike", "expected AttackStrike after hold, got " + state)
		if absf(t - (impact_s + 0.02)) < step * 0.6:
			_require(state == "AttackRecover", "expected AttackRecover after impact, got " + state)
	_require(states == ["AttackRaise", "AttackHold", "AttackStrike", "AttackRecover"] or
		(states.size() == 3 and states[0] == "AttackRaise" and states[1] == "AttackStrike" and states[2] == "AttackRecover"),
		"unexpected phase state order: %s" % str(states))
	_require(impact_clock > 0.0 and absf(impact_clock - impact_s) <= step * 1.5,
		"cycle impact drifted: %.4f vs %.4f" % [impact_clock, impact_s])
	_require(events == ["impact:attack_overhead", "finished:attack_overhead"], "cycle events wrong: %s" % str(events))
	_require(not actor.attack_active, "cycle stayed active after finishing")
	_require(int(actor.attack_cycle.started_count) == 1 and int(actor.attack_cycle.impact_count) == 1,
		"single swing started or impacted more than once")
	# Pose regression guard: the apex raises the blade above the helmet and the
	# contact drops it forward/down. Catches custom-timeline/state-speed bugs.
	_require(not apex_pose.is_empty() and not contact_pose.is_empty(), "pose samples missing")
	if not apex_pose.is_empty() and not contact_pose.is_empty():
		_require(float(apex_pose.hand_y) > 1.72, "apex hand not raised overhead: %.2f" % float(apex_pose.hand_y))
		_require(float(contact_pose.hand_y) < 1.6, "contact hand did not drop: %.2f" % float(contact_pose.hand_y))
		_require(float(apex_pose.hand_y) - float(contact_pose.hand_y) > 0.3,
			"raise-to-contact hand travel too small to read")
		# Blade orientation: raised near-vertical at the apex, cutting forward
		# and moderately down at contact (waist height on the target, not a
		# floor sweep), so the one-handed chop keeps its readable arc.
		var apex_blade: Vector3 = apex_pose.blade
		var contact_blade: Vector3 = contact_pose.blade
		_require(apex_blade.y > 0.85, "apex blade not raised overhead: y=%.2f" % apex_blade.y)
		_require(contact_blade.z > 0.7 and contact_blade.y < -0.15 and contact_blade.y > -0.6,
			"contact blade should cut forward-down at waist height: (%.2f, %.2f)" % [contact_blade.y, contact_blade.z])

	# 2) Attack speed scaling keeps the impact on the authoritative tick.
	for speed in [-25, 50, 100]:
		var fast_profile: Dictionary = CATALOG.profile_for("", {}, 24, 4, speed)
		actor.play_loop("combat_idle", 1.0)
		var hits: Array = []
		var clock_box := [0.0]
		var on_impact := func(_action: String) -> void: hits.append(float(clock_box[0]))
		actor.attack_impact.connect(on_impact)
		_require(actor.begin_attack_cycle(fast_profile), "cycle refused at speed %d" % speed)
		var clock := 0.0
		var limit := float(fast_profile.cycle_s) + 0.2
		while clock < limit and actor.attack_active:
			actor.manual_advance(step)
			clock += step
			clock_box[0] = clock
		actor.attack_impact.disconnect(on_impact)
		_require(hits.size() == 1, "speed %d: expected one impact, got %d" % [speed, hits.size()])
		if hits.size() == 1:
			_require(absf(float(hits[0]) - float(fast_profile.impact_s)) <= step * 1.5,
				"speed %d: impact at %.4f != %.4f" % [speed, float(hits[0]), float(fast_profile.impact_s)])
		_require(absf(clock - float(fast_profile.cycle_s)) <= step * 2.5,
			"speed %d: cycle length %.4f != %.4f" % [speed, clock, float(fast_profile.cycle_s)])

	# 3) Deferred hit-stop freezes the pose after impact without delaying it.
	actor.play_loop("combat_idle", 1.0)
	_require(actor.begin_attack_cycle(profile), "cycle refused for hit-stop check")
	actor.freeze_animation_at_impact(0.05)
	t = 0.0
	while t < impact_s + 0.03 and actor.attack_active:
		actor.manual_advance(step)
		t += step
	var frozen_pose: Dictionary = _model_pose(actor)
	for _i in 6:
		actor.manual_advance(step)
	var held_pose: Dictionary = _model_pose(actor)
	_require(absf(float(frozen_pose.get("hand_y", 0.0)) - float(held_pose.get("hand_y", 9.0))) < 0.02,
		"hit-stop did not hold the contact pose")
	while actor.attack_active and t < cycle_s + 0.2:
		actor.manual_advance(step)
		t += step
	_require(not actor.attack_active and t <= cycle_s + 0.1, "hit-stop stalled the authoritative cycle")

	# 3b) Hit-stop requested while the cycle sits a hair before its impact
	# boundary must still wait for that boundary. Freezing there paused the
	# clock just before its own impact, delaying it by the hit-stop duration
	# (real-time chained skills showed 50-66 ms drift).
	actor.play_loop("combat_idle", 1.0)
	_require(actor.begin_attack_cycle(profile), "cycle refused for boundary hit-stop check")
	var boundary_hits: Array = []
	var on_boundary_impact := func(_action: String) -> void: boundary_hits.append(true)
	actor.attack_impact.connect(on_boundary_impact)
	while actor.attack_active and actor.attack_cycle.time_to_impact() > step:
		actor.manual_advance(step)
	var to_boundary: float = actor.attack_cycle.time_to_impact()
	_require(actor.attack_active and to_boundary > 0.00005, "cycle setup for boundary hit-stop check failed")
	actor.manual_advance(maxf(0.0, to_boundary - 0.0001))
	_require(boundary_hits.is_empty() and actor.attack_cycle.impact_pending(),
		"cycle reached impact before the boundary hit-stop check")
	actor.freeze_animation_at_impact(0.05)
	actor.manual_advance(step)
	_require(boundary_hits.size() == 1, "hit-stop requested before the boundary delayed the impact")
	actor.attack_impact.disconnect(on_boundary_impact)
	t = 0.0
	while actor.attack_active and t < cycle_s + 0.2:
		actor.manual_advance(step)
		t += step
	_require(not actor.attack_active and t <= cycle_s + 0.1, "boundary hit-stop stalled the authoritative cycle")

	# 4) Active cycles cannot be pre-empted by locomotion / reactions; a new
	# swing replaces after the impact only, and a flinch cancels cleanly.
	actor.play_loop("combat_idle", 1.0)
	var aborts: Array = []
	actor.attack_aborted.connect(func(action: String, reason: String) -> void: aborts.append(action + ":" + reason))
	_require(actor.begin_attack_cycle(profile), "cycle refused for pre-emption check")
	actor.manual_advance(0.05)
	actor.play_loop("run", 1.0)
	actor.play_action("hit", 1.0)
	_require(actor.attack_active and actor.current_action == "attack_overhead",
		"locomotion/reaction pre-empted the active overhead slash")
	actor.manual_advance(0.2)
	_require(actor.begin_attack_cycle(profile), "replacement cycle refused")
	_require(aborts == ["attack_overhead:replaced"], "replacement abort reason wrong: %s" % str(aborts))
	_require(actor.attack_active, "replacement cycle not active")
	actor.manual_advance(0.05)
	actor.play_oneshot("hit", 1.0, 0.2)
	_require(aborts.size() == 2 and aborts[1] == "attack_overhead:interrupted:hit",
		"play_oneshot did not interrupt the cycle: %s" % str(aborts))
	_require(not actor.attack_active, "interrupted cycle still active")
	actor.cancel_attack("cleanup")
	await process_frame
	actor.queue_free()
