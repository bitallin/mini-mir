extends RefCounted

# Data-driven attack profiles for the warrior. The server stays authoritative for
# range, damage, cooldowns and swing timing; this table only decides which clip
# realises an action and how the single authored overhead slash is stretched
# across the authoritative Wind-up -> Strike/Impact -> Recovery cycle.
#
# One clip, one gesture:
#   * basic attack + every attack-attached skill (damage / imbue) -> attack_overhead
#     on the same attack-speed-scaled window and impact tick as a basic attack;
#     skills add their damage/effect/VFX on top with no independent windup
#   * utility stances (iron_vow / battle_trance) and the dash (wild_charge)
#     keep their own dedicated gestures and cast_ticks / impact_ticks
# Skill identity lives in skill_defs + VFX/SFX tables, never in extra clips.

const BASIC_ACTION := "attack_overhead"
const DEFAULT_SWING_TICKS := 18
const DEFAULT_IMPACT_TICKS := 4
const TICK_S := 0.05
const MIN_SWING_TICKS := 6
const RECOVERY_CANCEL_TICKS := 2
const ACTION_BUFFER_TICKS := 6

# Canonical attack_overhead clip (27 frames @ 30 fps = 0.90 s).
const CLIP_RAISE_END_S := 3.0 / 30.0        # f3: apex reached
const CLIP_STRIKE_START_S := 4.0 / 30.0     # f4: apex hold ends, strike begins
const CLIP_CONTACT_S := 6.0 / 30.0          # f6: contact / authoritative impact
const CLIP_RECOVER_END_S := 24.0 / 30.0     # f24: nearly home; f27 guard is blend tail
const CLIP_END_S := 27.0 / 30.0

# Phase shaping: the strike itself stays snappy while heavier skills spend longer
# raising and holding the blade overhead. All times still end on the server tick.
const STRIKE_MIN_S := 0.06
const STRIKE_MAX_S := 0.12
const HOLD_RATIO := 0.18
const HOLD_MAX_S := 0.28
const MAX_RECOVERY_SPEED := 2.4

const DEDICATED_ACTIONS := {
	"skill.iron_vow": "skill_iron_vow",
	"skill.battle_trance": "skill_battle_trance",
	"skill.wild_charge": "skill_wild_charge",
}

# Display names for the debug lab and HUD/debug text; ids remain the source of truth.
const SKILL_LABELS := {
	"": "普通攻击",
	"skill.flame_wheel": "焰轮斩",
	"skill.moon_cleave": "月弧斩",
	"skill.half_moon": "半月弯刀",
	"skill.pierce_thrust": "刺杀剑术",
	"skill.sky_cleave": "开天斩",
	"skill.sun_chase": "逐日剑法",
	"skill.fire_sword": "烈火剑法",
	"skill.wild_charge": "野蛮冲撞",
	"skill.iron_vow": "守夜壁垒",
	"skill.battle_trance": "战意",
}

# The ordered attack rotation offered by the standalone debug lab. Utility
# stances are exercised separately so the default list stays combat-focused.
const LAB_ROTATION := [
	"", "skill.flame_wheel", "skill.moon_cleave", "skill.half_moon", "skill.pierce_thrust",
	"skill.fire_sword", "skill.sky_cleave", "skill.sun_chase", "skill.wild_charge",
	"skill.iron_vow", "skill.battle_trance",
]
const STRESS_ROTATION := [
	"", "", "skill.flame_wheel", "", "skill.pierce_thrust", "", "skill.half_moon",
	"", "skill.fire_sword", "", "skill.sky_cleave", "", "skill.moon_cleave",
	"", "skill.sun_chase", "", "skill.wild_charge", "",
]


static func label(skill_id: String) -> String:
	return String(SKILL_LABELS.get(skill_id, skill_id if not skill_id.is_empty() else "普通攻击"))


static func action_for(skill_id: String) -> String:
	return String(DEDICATED_ACTIONS.get(skill_id, BASIC_ACTION))


static func uses_overhead(skill_id: String) -> bool:
	return action_for(skill_id) == BASIC_ACTION


static func effect_of(skill_def: Dictionary) -> String:
	return String(skill_def.get("effect", "damage"))


static func is_utility(skill_id: String, skill_def: Dictionary) -> bool:
	return effect_of(skill_def) in ["toggle", "buff"] or skill_id in ["skill.iron_vow", "skill.battle_trance"]


static func is_displacement(skill_id: String, skill_def: Dictionary) -> bool:
	return effect_of(skill_def) == "dash" or String(skill_def.get("shape", "")) == "dash" or skill_id == "skill.wild_charge"


# Mirrors Go skillAttachesToAttack: active damage/imbue skills ride the normal
# attack swing (base swing window + base impact tick, attack-speed scaled).
static func attaches_to_attack(skill_id: String, skill_def: Dictionary) -> bool:
	if skill_id.is_empty() or action_for(skill_id) != BASIC_ACTION:
		return false
	if String(skill_def.get("kind", "active")) != "active":
		return false
	return effect_of(skill_def) in ["damage", "imbue"]


# Mirrors Go combat.effectiveSwingTicks: attack_speed lowers the basic swing,
# floor 6 ticks. The impact tick stays fixed (measured from cast start).
static func effective_swing_ticks(base_ticks: int, attack_speed: int) -> int:
	if base_ticks <= 0 or attack_speed <= 0:
		return base_ticks
	return maxi(MIN_SWING_TICKS, roundi(float(base_ticks) * 100.0 / float(100 + attack_speed)))


# Builds the complete presentation profile for one authoritative swing.
#   skill_def: entry from generated character skills (or {} for basics)
#   authoritative_total / authoritative_impact: server `swing_total` /
#   `swing_impact` ticks when available (authoritative under attack-speed buffs).
static func profile_for(skill_id: String, skill_def: Dictionary = {},
		base_swing_ticks := DEFAULT_SWING_TICKS, base_impact_ticks := DEFAULT_IMPACT_TICKS,
		attack_speed := 0, authoritative_total := 0, authoritative_impact := 0) -> Dictionary:
	var basic := skill_id.is_empty()
	var attached := attaches_to_attack(skill_id, skill_def)
	var action := action_for(skill_id)
	var total_ticks := 0
	var impact_ticks := 0
	if basic or attached:
		# Attack-attached skills share the basic attack window; dedicated
		# gestures (buff / dash) keep their own cast_ticks / impact_ticks.
		total_ticks = authoritative_total if authoritative_total > 0 else effective_swing_ticks(base_swing_ticks, attack_speed)
		impact_ticks = authoritative_impact if authoritative_impact > 0 else base_impact_ticks
	else:
		total_ticks = authoritative_total if authoritative_total > 0 else int(skill_def.get("cast_ticks", base_swing_ticks))
		impact_ticks = authoritative_impact if authoritative_impact > 0 else int(skill_def.get("impact_ticks", base_impact_ticks))
	total_ticks = maxi(2, total_ticks)
	impact_ticks = clampi(impact_ticks, 1, total_ticks - 1)
	var cycle_s := float(total_ticks) * TICK_S
	var impact_s := float(impact_ticks) * TICK_S
	var recovery_s := maxf(TICK_S, cycle_s - impact_s)
	var kind := "basic" if basic else ("utility" if is_utility(skill_id, skill_def) else (
		"displacement" if is_displacement(skill_id, skill_def) else "attack_skill"))
	var profile := {
		"skill_id": skill_id, "skill_def": skill_def, "action": action, "kind": kind,
		"effect": effect_of(skill_def) if not basic else "basic",
		"shape": String(skill_def.get("shape", "cone")),
		"uses_overhead": action == BASIC_ACTION, "attaches_to_attack": attached,
		"is_utility": kind == "utility", "is_displacement": kind == "displacement",
		"total_ticks": total_ticks, "impact_ticks": impact_ticks,
		"cycle_s": cycle_s, "impact_s": impact_s, "recovery_s": recovery_s,
		"raise_s": 0.0, "hold_s": 0.0, "strike_s": 0.0, "strike_time_s": impact_s,
		"segments": [],
	}
	if action != BASIC_ACTION:
		var clip_len := action_length_hint(action)
		var speed := clip_len / cycle_s
		profile["segments"] = [{
			"name": "clip", "phase": "clip", "state": action,
			"start_s": 0.0, "length_s": cycle_s, "end_s": cycle_s,
			"clip_start_s": 0.0, "clip_end_s": clip_len, "speed": speed,
		}]
		profile["clip_speed"] = speed
		return profile
	# Unified overhead slash: raise -> apex hold -> fast vertical strike -> recovery.
	var strike_s := clampf(impact_s * 0.30, STRIKE_MIN_S, STRIKE_MAX_S)
	var hold_s := clampf(impact_s * HOLD_RATIO, 0.0, HOLD_MAX_S)
	var raise_s := impact_s - hold_s - strike_s
	if raise_s < 0.04:
		# Extremely fast cycles: keep the blade readable, shorten the hold first.
		hold_s = 0.0
		strike_s = minf(strike_s, maxf(0.03, impact_s - 0.04))
		raise_s = maxf(0.02, impact_s - strike_s)
	var strike_time_s := raise_s + hold_s
	if hold_s <= 0.004:
		hold_s = 0.0
		strike_time_s = raise_s
	var segments: Array[Dictionary] = []
	var cursor := 0.0
	# `speed` is clip seconds per real second (AnimationNodeTimeScale scale), so
	# every segment must cover exactly its authored clip span in its window.
	var raise_clip_end := CLIP_RAISE_END_S if hold_s > 0.0 else CLIP_STRIKE_START_S
	var raise_speed := raise_clip_end / maxf(0.01, raise_s)
	if hold_s > 0.0:
		segments.append(_segment("raise", "windup", "AttackRaise", cursor, raise_s,
			0.0, raise_clip_end, raise_speed))
		cursor += raise_s
		var hold_speed := (CLIP_STRIKE_START_S - CLIP_RAISE_END_S) / hold_s
		segments.append(_segment("hold", "windup", "AttackHold", cursor, hold_s,
			CLIP_RAISE_END_S, CLIP_STRIKE_START_S, hold_speed))
		cursor += hold_s
	else:
		segments.append(_segment("raise", "windup", "AttackRaise", cursor, raise_s,
			0.0, raise_clip_end, raise_speed))
		cursor += raise_s
	var strike_speed := (CLIP_CONTACT_S - CLIP_STRIKE_START_S) / maxf(0.01, strike_s)
	segments.append(_segment("strike", "strike", "AttackStrike", cursor, strike_s,
		CLIP_STRIKE_START_S, CLIP_CONTACT_S, strike_speed))
	cursor += strike_s
	var recover_clip_span := CLIP_RECOVER_END_S - CLIP_CONTACT_S
	var recover_speed := minf(recover_clip_span / recovery_s, MAX_RECOVERY_SPEED)
	segments.append(_segment("recover", "recovery", "AttackRecover", cursor, recovery_s,
		CLIP_CONTACT_S, CLIP_RECOVER_END_S, recover_speed))
	profile["raise_s"] = raise_s
	profile["hold_s"] = hold_s
	profile["strike_s"] = strike_s
	profile["strike_time_s"] = strike_time_s
	profile["segments"] = segments
	return profile


static func _segment(name: String, phase: String, state: String, start_s: float, length_s: float,
		clip_start_s: float, clip_end_s: float, speed: float) -> Dictionary:
	return {
		"name": name, "phase": phase, "state": state,
		"start_s": start_s, "length_s": length_s, "end_s": start_s + length_s,
		"clip_start_s": clip_start_s, "clip_end_s": clip_end_s, "speed": maxf(0.01, speed),
	}


# Authored clip length used when a dedicated action is played across a cast.
# Values mirror catalog action_lengths_s; the actor passes its real clip length
# through `profile_for_actor` when available (see actor begin_attack_cycle).
static func action_length_hint(action: String) -> float:
	match action:
		"skill_wild_charge":
			return 21.0 / 30.0
		"skill_iron_vow", "skill_battle_trance":
			return 15.0 / 30.0
		_:
			return CLIP_END_S


# Re-derives the dedicated-action playback speed from the actor's actual clip
# length. Keeps profiles valid if a future asset re-authors a gesture length.
static func with_clip_length(profile: Dictionary, clip_length: float) -> Dictionary:
	if String(profile.get("action", "")) == BASIC_ACTION or profile.get("segments", []).is_empty():
		return profile
	var cycle_s := maxf(TICK_S, float(profile.get("cycle_s", clip_length)))
	var speed := maxf(0.05, clip_length) / cycle_s
	var segment: Dictionary = (profile["segments"] as Array)[0]
	segment["clip_end_s"] = clip_length
	segment["speed"] = speed
	profile["clip_speed"] = speed
	return profile


# Sampled blade-trail window in cycle time, derived from the profile so trails
# always peak on the downward cut and never start before the wind-up.
static func blade_trail_window(profile: Dictionary, weapon: Dictionary = {}) -> Dictionary:
	var impact_s := float(profile.get("impact_s", 0.2))
	var action := String(profile.get("action", BASIC_ACTION))
	if action == BASIC_ACTION:
		var strike_s := float(profile.get("strike_s", 0.066))
		var start_s := maxf(0.0, impact_s - strike_s - 0.015)
		var end_s := impact_s + 0.13
		var base_life := float(weapon.get("trail_life", 0.24))
		return {
			"start_s": start_s, "duration_s": maxf(0.12, end_s - start_s),
			"life_s": minf(0.32, base_life * 1.15 + 0.03), "intensity": 1.32,
		}
	return {
		"start_s": 0.0, "duration_s": maxf(0.12, minf(0.42, impact_s)),
		"life_s": minf(0.28, float(weapon.get("trail_life", 0.24)) * 1.05), "intensity": 1.15,
	}


# Server-style buffering window: a queued input during these final ticks is
# accepted and starts on the next free tick; earlier presses stay rejected.
static func in_buffer_window(remaining_ticks: int) -> bool:
	return remaining_ticks > 0 and remaining_ticks <= ACTION_BUFFER_TICKS


static func can_cancel_recovery(remaining_ticks: int, hit_resolved: bool) -> bool:
	return hit_resolved and remaining_ticks > 0 and remaining_ticks <= RECOVERY_CANCEL_TICKS
