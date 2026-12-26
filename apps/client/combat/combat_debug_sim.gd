extends RefCounted

# Tiny local combat clock for the standalone attack debug lab. It mirrors the
# Go server's 20 Hz swing state machine (start -> impact_ticks -> recovery,
# 6-tick skill buffer, 2-tick recovery cancel when a buffered skill is waiting,
# attack-speed scaled basic swings, fire-blade consumption) so the lab can be
# driven, paused, stepped and stress-tested without a server or database.
# It is NOT used in the online game; multiplayer always uses Go + protocol 2.

const CATALOG = preload("res://combat/combat_attack_catalog.gd")
const TICK_S := 0.05

signal swing_started(info: Dictionary)
signal impact(info: Dictionary)
signal swing_finished(info: Dictionary)
signal denied(skill_id: String, reason: String)
signal proc(info: Dictionary)

var skills: Dictionary = {}
var base_swing_ticks := 18
var base_impact_ticks := 4
var attack_speed := 0
var aim := Vector2(1.0, 0.0)
var target_enabled := true
var fire_blade := false

var tick := 0
var time := 0.0
var _accum := 0.0
var active: Dictionary = {}
var buffered_skill := ""
var attack_pending := false
var attack_held := false
var cast_sequence := 0


func configure(skill_defs: Dictionary, swing_ticks := 18, impact_ticks := 4) -> void:
	skills = skill_defs
	base_swing_ticks = swing_ticks
	base_impact_ticks = impact_ticks


func reset() -> void:
	tick = 0
	time = 0.0
	_accum = 0.0
	active = {}
	buffered_skill = ""
	attack_pending = false
	attack_held = false
	fire_blade = false
	cast_sequence = 0


func set_attack_speed(value: int) -> void:
	attack_speed = maxi(-50, value)


func is_idle() -> bool:
	return active.is_empty()


func remaining_ticks() -> int:
	return int(active.get("remaining", 0))


func remaining_s() -> float:
	return float(remaining_ticks()) * TICK_S


func active_info() -> Dictionary:
	return active.get("info", {})


func hit_resolved() -> bool:
	return bool(active.get("hit_resolved", false))


func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	time += delta
	_accum += delta
	var guard := 16
	while _accum >= TICK_S - 1e-9 and guard > 0:
		_accum -= TICK_S
		guard -= 1
		_step_tick()


# Mirrors the Go input path: basic presses queue until the current swing ends;
# skills pressed in the last 6 ticks are buffered, earlier ones are denied.
func request_skill(skill_id: String) -> bool:
	if not skill_id.is_empty() and not skills.has(skill_id):
		denied.emit(skill_id, "unknown_skill")
		return false
	if active.is_empty():
		_start(skill_id)
		return true
	if skill_id.is_empty():
		attack_pending = true
		return true
	if int(active.remaining) <= CATALOG.ACTION_BUFFER_TICKS:
		buffered_skill = skill_id
		return true
	denied.emit(skill_id, "casting")
	return false


func set_held(enabled: bool) -> void:
	attack_held = enabled
	if enabled and active.is_empty():
		_start("")


# Drops queued input (used when a scripted demo stops accepting presses so a
# pending/buffered request cannot launch one more swing after the last tick).
func clear_input() -> void:
	attack_held = false
	attack_pending = false
	buffered_skill = ""


func _start(skill_id: String) -> void:
	var skill_def: Dictionary = {} if skill_id.is_empty() else (skills.get(skill_id, {}) as Dictionary)
	var profile: Dictionary = CATALOG.profile_for(skill_id, skill_def, base_swing_ticks, base_impact_ticks, attack_speed)
	cast_sequence += 1
	var info := {
		"seq": cast_sequence, "tick": tick, "time": time, "skill_id": skill_id,
		"profile": profile, "total_ticks": int(profile.total_ticks), "impact_ticks": int(profile.impact_ticks),
		"aim": aim.normalized() if aim.length_squared() > 1e-6 else Vector2(1.0, 0.0),
		"hit": target_enabled, "fire_blade": false, "start": true,
	}
	active = {
		"info": info, "remaining": int(profile.total_ticks), "total": int(profile.total_ticks),
		"impact": int(profile.impact_ticks), "hit_resolved": false,
	}
	swing_started.emit(info)


func _step_tick() -> void:
	tick += 1
	if not active.is_empty():
		active["remaining"] = int(active["remaining"]) - 1
		if int(active["remaining"]) == int(active["total"]) - int(active["impact"]) and not bool(active["hit_resolved"]):
			active["hit_resolved"] = true
			_resolve_impact()
		if int(active["remaining"]) <= 0:
			var done: Dictionary = (active["info"] as Dictionary).duplicate(true)
			done["cancelled"] = false
			active = {}
			swing_finished.emit(done)
	# A buffered skill cuts the final 2 recovery ticks once the hit has resolved.
	if not buffered_skill.is_empty() and not active.is_empty() and bool(active["hit_resolved"]) \
			and int(active["remaining"]) <= CATALOG.RECOVERY_CANCEL_TICKS:
		var cut: Dictionary = (active["info"] as Dictionary).duplicate(true)
		cut["cancelled"] = true
		cut["cancel_remaining"] = int(active["remaining"])
		active = {}
		swing_finished.emit(cut)
	if not buffered_skill.is_empty() and active.is_empty():
		var next_skill := buffered_skill
		buffered_skill = ""
		_start(next_skill)
	if active.is_empty() and (attack_pending or attack_held):
		attack_pending = false
		_start("")


func _resolve_impact() -> void:
	var info: Dictionary = (active["info"] as Dictionary).duplicate(true)
	var skill_id := String(info.get("skill_id", ""))
	info["hit"] = bool(info.get("hit", false))
	if skill_id == "skill.fire_sword":
		fire_blade = true
		info["imbue_applied"] = true
		impact.emit(info)
		return
	var effect := String((info.get("profile", {}) as Dictionary).get("effect", "damage"))
	var damaging := skill_id.is_empty() or effect == "damage" or effect == "dash"
	var imbued := false
	if damaging and bool(info.get("hit", false)) and fire_blade:
		fire_blade = false
		imbued = true
	info["fire_blade_proc"] = imbued
	impact.emit(info)
	if imbued:
		proc.emit({"reason": "fire_blade", "skill_id": skill_id, "seq": int(info.get("seq", 0))})
