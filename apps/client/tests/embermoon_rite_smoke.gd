extends "res://tests/camera_bench.gd"

# Focused presentation-state regression: intro, cinematic enrage, reconnect
# restoration, death dissolve, relic ritual chaining and VFX-off fallback.
const FIGHT_MAP := "map.cinder_forge_4"
const BOSS_TEMPLATE := "monster.forge_tyrant"
const RELIC_ITEM := "item.exclusive_crucible"


func _has_banner(fragment: String) -> bool:
	for entry in hud.get("_banners"):
		if fragment in String(entry.get("text", "")):
			return true
	return false


func _run() -> void:
	map_id = FIGHT_MAP
	bundle.combat[COMBAT_MAP] = bundle.combat[FIGHT_MAP]
	var center := Vector2(18, 2)
	hero_override = center + Vector2(-2.6, 3.4)
	await _build_stage(0)
	link.monsters.clear()
	link.drops.clear()
	link.events.clear()
	hud.clear_transients()
	var intro_cues_before: int = stage.audio.history.count("boss_intro")
	var enrage_cues_before: int = stage.audio.history.count("boss_enrage")
	var death_cues_before: int = stage.audio.history.count("boss_death")

	_add_monster("boss", BOSS_TEMPLATE, center, 0, "idle", 0)
	link.combat_players[SELF_ID].target = "boss"
	stage._apply_snapshot(false)
	if not stage.monsters.has("boss"):
		_fail("boss actor was not spawned")
		return
	var entry: Dictionary = stage.monsters.boss
	var actor: Variant = entry.actor
	if String(actor.get("_boss_phase")) != "intro":
		_fail("boss intro did not start on first observation")
	if not is_instance_valid(actor.get("_boss_rite")):
		_fail("boss intro rite node missing")
	elif String(actor.get("_boss_rite").phase_mode) != "intro":
		_fail("boss intro shader state mismatch")
	if not _has_banner("熔炉暴君"):
		_fail("boss intro banner missing")
	if stage.audio.history.count("boss_intro") != intro_cues_before + 1:
		_fail("boss intro audio cue missing or duplicated")

	# A fresh phase-two snapshot observed after the boss was already known must
	# play exactly one transformation cinematic.
	link.monsters.boss["enraged"] = true
	link.monsters.boss["hp"] = 70
	stage._apply_snapshot(false)
	if String(actor.get("_boss_phase")) != "enrage":
		_fail("boss enrage cinematic did not start")
	var elapsed_before := float(actor.get("_boss_phase_elapsed"))
	await _settle(3)
	stage._apply_snapshot(false)
	if float(actor.get("_boss_phase_elapsed")) < elapsed_before:
		_fail("duplicate snapshot restarted boss enrage")
	if not _has_banner("第二阶段"):
		_fail("boss enrage phase banner missing")
	if float(actor.get("_boss_fury")) <= 0.0:
		_fail("boss material fury was not driven")
	if not is_instance_valid(actor.get("_boss_rite")) or String(actor.get("_boss_rite").phase_mode) != "enrage":
		_fail("boss enrage shader state mismatch")
	if stage.audio.history.count("boss_enrage") != enrage_cues_before + 1:
		_fail("boss enrage audio cue missing or duplicated")

	# First observation already in phase two (reconnect / late arrival) restores
	# persistent heat and floor sigil without replaying the transformation.
	var banner_count_before: int = hud.get("_banners").size()
	_add_monster("reconnected", BOSS_TEMPLATE, center + Vector2(3.0, 0.0), 0, "idle", 0)
	link.monsters.reconnected["enraged"] = true
	link.monsters.reconnected["hp"] = 60
	stage._apply_snapshot(false)
	var restored: Dictionary = stage.monsters.reconnected
	var restored_actor: Variant = restored.actor
	if not bool(restored_actor.get("_boss_enraged")):
		_fail("reconnect did not restore enraged material state")
	if String(restored_actor.get("_boss_phase")) != "":
		_fail("reconnect replayed cinematic enrage")
	if not is_instance_valid(restored_actor.get("_boss_rite")) \
			or String(restored_actor.get("_boss_rite").phase_mode) != "enraged":
		_fail("reconnect did not restore persistent enrage sigil")
	if hud.get("_banners").size() != banner_count_before:
		_fail("reconnect spammed a cinematic enrage banner")
	if stage.audio.history.count("boss_intro") != intro_cues_before + 1 \
			or stage.audio.history.count("boss_enrage") != enrage_cues_before + 1:
		_fail("reconnect replayed boss cinematic audio")

	# Death starts the bespoke dissolve ritual once, even when the death event
	# arrives after the authoritative dead snapshot.
	link.monsters.boss["state"] = "dead"
	link.monsters.boss["hp"] = 0
	link.monsters.boss["warning"] = 0
	link.monsters.boss["enraged"] = false
	stage._apply_snapshot(false)
	stage._on_death("boss", "")
	if String(actor.get("_boss_phase")) != "death":
		_fail("boss death ritual did not start")
	if String(actor.current_action) != "death":
		_fail("boss death clip was not played")
	var death_banners := 0
	for banner in hud.get("_banners"):
		if "暴政熄火" in String(banner.get("text", "")):
			death_banners += 1
	if death_banners != 1:
		_fail("boss death banner duplicated or missing: %d" % death_banners)
	if stage.audio.history.count("boss_death") != death_cues_before + 1:
		_fail("boss death audio cue missing or duplicated")
	actor._advance(1.25)
	if float(actor.get("_boss_dissolve")) <= 0.0:
		_fail("boss death dissolve did not advance")

	# Two simultaneous exclusive drops: the first gets the full relic card,
	# both retain world rites/audio, and the second adds a readable banner.
	var loot_point := Vector3(center.x + 1.0, 0.0, center.y - 1.0)
	stage._on_loot(loot_point, RELIC_ITEM)
	stage._on_loot(loot_point, RELIC_ITEM)
	if hud.get("_relic_reveals").size() != 1:
		_fail("relic burst queued duplicate full-screen reveal")
	if stage.get("_relic_rites").size() != 2:
		_fail("chained relic drop lost its world ritual")
	if stage.audio.history.count("relic") < 2:
		_fail("chained relic drop lost its relic audio cue")
	var reveal: Dictionary = hud.get("_relic_reveals")[0]
	if String(reveal.get("item_id", "")) != RELIC_ITEM \
			or String(reveal.get("effect_description", "")).is_empty():
		_fail("relic reveal payload is incomplete")

	# Turning world VFX off removes rite nodes but keeps phase state/material
	# heat alive, so accessibility/performance settings cannot erase the tell.
	stage.set_combat_vfx_enabled(false)
	if restored_actor.get("_boss_rite") != null:
		_fail("VFX-off kept orphaned boss rite")
	if not bool(restored_actor.get("_boss_enraged")):
		_fail("VFX-off erased enraged phase state")
	stage.set_combat_vfx_enabled(true)
	if not is_instance_valid(restored_actor.get("_boss_rite")) \
			or String(restored_actor.get("_boss_rite").phase_mode) != "enraged":
		_fail("VFX-on did not restore persistent enrage rite")
	notes["rite_smoke"] = {"relic_reveals": hud.get("_relic_reveals").size(), "relic_rites": stage.get("_relic_rites").size()}
