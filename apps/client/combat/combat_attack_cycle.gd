extends RefCounted

# Deterministic, presentation-agnostic Attack Cycle clock.
#
#   Wind-up (raise + apex hold) -> Strike/Impact (downward cut) -> Recovery
#
# One cycle == one authoritative swing. It never loops, never starts itself and
# never queues extra swings: the actor starts it on a confirmed server swing
# event/snapshot transition and aborts it on hit/stun/death/override. Timing is
# driven in real presentation seconds; phase boundaries come from the profile, so
# the cut lands on impact_ticks * 0.05 s and recovery ends on total_ticks * 0.05 s.

signal segment_started(index: int, segment: Dictionary)
signal phase_changed(phase: String)
signal impact_reached()
signal finished()
signal aborted(reason: String)

const PHASE_IDLE := "idle"
const PHASE_WINDUP := "windup"
const PHASE_STRIKE := "strike"
const PHASE_RECOVERY := "recovery"

var profile: Dictionary = {}
var active := false
var time := 0.0
var segment_index := -1
var phase := PHASE_IDLE
var _impact_emitted := false
var _cycle_s := 0.0
var _impact_s := 0.0
var _strike_time_s := 0.0

# Diagnostics (used by the lab and tests to prove single-play / no duplicates).
var started_count := 0
var completed_count := 0
var aborted_count := 0
var impact_count := 0
var replaced_count := 0


func start(next_profile: Dictionary) -> void:
	if active:
		replaced_count += 1
		abort("replaced")
	profile = next_profile
	_cycle_s = maxf(0.05, float(profile.get("cycle_s", 0.9)))
	_impact_s = clampf(float(profile.get("impact_s", 0.2)), 0.0, _cycle_s)
	_strike_time_s = clampf(float(profile.get("strike_time_s", _impact_s)), 0.0, _impact_s)
	active = true
	time = 0.0
	segment_index = -1
	phase = PHASE_WINDUP
	_impact_emitted = false
	started_count += 1
	phase_changed.emit(phase)
	_enter_segment(0)


func advance(delta: float) -> void:
	if not active or delta <= 0.0:
		return
	time = minf(_cycle_s, time + delta)
	var segments: Array = profile.get("segments", [])
	# Cross any number of segment boundaries in order (low FPS / frame stepping).
	while segment_index + 1 < segments.size() and time >= float(segments[segment_index + 1].get("start_s", 0.0)) - 1e-6:
		_enter_segment(segment_index + 1)
	var next_phase := phase_at_time(time)
	if next_phase != phase:
		phase = next_phase
		phase_changed.emit(phase)
	if not _impact_emitted and time >= _impact_s - 1e-6:
		_impact_emitted = true
		impact_count += 1
		impact_reached.emit()
	if time >= _cycle_s - 1e-6:
		active = false
		completed_count += 1
		var ended_phase := phase
		phase = PHASE_IDLE
		if ended_phase != PHASE_IDLE:
			phase_changed.emit(phase)
		finished.emit()


func abort(reason: String) -> void:
	if not active:
		return
	active = false
	var was_phase := phase
	phase = PHASE_IDLE
	segment_index = -1
	aborted_count += 1
	if was_phase != PHASE_IDLE:
		phase_changed.emit(phase)
	aborted.emit(reason)


# Forces the clock to a given cycle time (used for deterministic frame capture
# and step inspection). Emits the same phase/impact signals as normal playback.
func seek(next_time: float) -> void:
	if profile.is_empty():
		return
	if not active:
		active = true
	time = clampf(next_time, 0.0, _cycle_s)
	var segments: Array = profile.get("segments", [])
	var target_index := 0
	for index in range(segments.size()):
		if time >= float(segments[index].get("start_s", 0.0)) - 1e-6:
			target_index = index
	if target_index != segment_index:
		_enter_segment(target_index)
	var next_phase := phase_at_time(time)
	if next_phase != phase:
		phase = next_phase
		phase_changed.emit(phase)
	if not _impact_emitted and time >= _impact_s - 1e-6 and time < _cycle_s - 1e-6:
		_impact_emitted = true
		impact_count += 1
		impact_reached.emit()
	if time >= _cycle_s - 1e-6:
		active = false
		completed_count += 1
		phase = PHASE_IDLE
		finished.emit()


func _enter_segment(index: int) -> void:
	var segments: Array = profile.get("segments", [])
	if index < 0 or index >= segments.size():
		return
	segment_index = index
	segment_started.emit(index, segments[index])


func phase_at_time(t: float) -> String:
	if t < _strike_time_s - 1e-6:
		return PHASE_WINDUP
	if t < _impact_s - 1e-6:
		return PHASE_STRIKE
	return PHASE_RECOVERY


func elapsed() -> float:
	return time


func cycle_length() -> float:
	return _cycle_s


func impact_time() -> float:
	return _impact_s


func recovery_time() -> float:
	return maxf(0.0, _cycle_s - _impact_s)


func time_to_impact() -> float:
	return maxf(0.0, _impact_s - time)


# True from start until the impact boundary has actually been emitted. A cycle
# sitting a hair before the boundary (floating-point remainder of the last
# advance) still counts as pending, so callers must not treat it as past.
func impact_pending() -> bool:
	return active and not _impact_emitted


func progress() -> float:
	return clampf(time / maxf(0.001, _cycle_s), 0.0, 1.0)


func current_segment() -> Dictionary:
	var segments: Array = profile.get("segments", [])
	if segment_index < 0 or segment_index >= segments.size():
		return {}
	return segments[segment_index]


func phase_progress() -> float:
	if active == false:
		return 0.0
	match phase:
		PHASE_WINDUP:
			return clampf(time / maxf(0.001, _strike_time_s), 0.0, 1.0)
		PHASE_STRIKE:
			return clampf((time - _strike_time_s) / maxf(0.001, _impact_s - _strike_time_s), 0.0, 1.0)
		PHASE_RECOVERY:
			return clampf((time - _impact_s) / maxf(0.001, _cycle_s - _impact_s), 0.0, 1.0)
	return 0.0
