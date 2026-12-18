extends Node

signal key_cue(clip: String)

const AUDIO := preload("res://audio_settings.gd")

# Client-side feedback for events the server authoritatively settles. All clips
# are original procedural assets listed in production/art/phase2_preview/audio.json.
const STREAMS := {
	"swing": preload("res://sfx_swing.wav"),
	"dodge": preload("res://sfx_dodge.wav"),
	"deny": preload("res://sfx_deny.wav"),
	"hit": preload("res://sfx_hit.wav"),
	"fire": preload("res://sfx_fire.wav"),
	"warning": preload("res://sfx_warning.wav"),
	"slam": preload("res://sfx_slam.wav"),
	"hurt": preload("res://sfx_hurt.wav"),
	"low_life": preload("res://sfx_low_life.wav"),
	"death": preload("res://sfx_death.wav"),
	"heal": preload("res://sfx_heal.wav"),
	"levelup": preload("res://sfx_levelup.wav"),
	"loot": preload("res://sfx_loot.wav"),
	"pickup": preload("res://sfx_pickup.wav"),
	"clear": preload("res://sfx_clear.wav"),
}
const VOLUME_DB := {
	"swing": -8.0,
	"dodge": -7.0,
	"deny": -5.0,
	"hit": -3.0,
	"fire": -2.0,
	"warning": -3.0,
	"slam": -1.0,
	"hurt": -2.0,
	"low_life": -4.0,
	"death": -1.0,
	"heal": -2.0,
	"levelup": -1.0,
	"loot": -2.0,
	"pickup": -4.0,
	"clear": -1.0,
}
# Cues that make the music dip briefly so warnings and rewards stay readable.
const KEY_CUES := ["warning", "slam", "death", "loot", "clear", "levelup", "pickup"]
const VOICES := 3
const HISTORY_LIMIT := 128
const BUS_NAME := "SFX"

var history: Array[String] = []
var _voices: Dictionary = {}
var _next: Dictionary = {}


func _ready() -> void:
	AUDIO.ensure_bus(BUS_NAME)
	var settings: Dictionary = AUDIO.load_values()
	AUDIO.apply_to_bus(float(settings.get("sfx_volume", AUDIO.DEFAULT_VOLUME)),
		bool(settings.get("sfx_muted", false)))
	for clip: String in STREAMS:
		var stream := STREAMS[clip] as AudioStream
		var pool: Array = []
		for index in VOICES:
			var player := AudioStreamPlayer.new()
			player.name = "%s_%d" % [clip, index]
			player.stream = stream
			player.bus = BUS_NAME
			player.volume_db = float(VOLUME_DB.get(clip, 0.0))
			add_child(player)
			pool.append(player)
		_voices[clip] = pool
		_next[clip] = 0


# Give the audio thread a mix window to release stopped playbacks before the
# engine tears down the resource cache; otherwise debug builds report leaks.
func _exit_tree() -> void:
	for clip: String in _voices:
		for voice: Variant in _voices[clip]:
			var player := voice as AudioStreamPlayer
			if player != null:
				player.stop()
	OS.delay_msec(80)
	for clip: String in _voices:
		for voice: Variant in _voices[clip]:
			var player := voice as AudioStreamPlayer
			if player != null:
				player.stream = null


func clear_history() -> void:
	history.clear()


func play(clip: String) -> bool:
	if not STREAMS.has(clip):
		push_error("Unknown SFX clip: " + clip)
		return false
	if clip in KEY_CUES:
		key_cue.emit(clip)
	history.append(clip)
	while history.size() > HISTORY_LIMIT:
		history.pop_front()
	var pool: Array = _voices.get(clip, [])
	if pool.is_empty():
		return false
	var index := int(_next.get(clip, 0)) % pool.size()
	_next[clip] = (index + 1) % pool.size()
	var player := pool[index] as AudioStreamPlayer
	if player == null:
		return false
	player.stop()
	player.play()
	return true


# Map an authoritative snapshot transition to feedback. The first snapshot and
# round resets are silent; every other sound is derived from visible state.
func on_snapshot(prior: Dictionary, data: Dictionary) -> void:
	if prior.is_empty() or int(data.get("Round", 0)) != int(prior.get("Round", 0)):
		return
	var hp := int(data.get("HP", 0))
	var old_hp := int(prior.get("HP", 0))
	if hp < old_hp:
		if hp == 0:
			play("death")
		else:
			play("hurt")
	var field: Dictionary = data.get("Field", {})
	var old_field: Dictionary = prior.get("Field", {})
	var max_hp := int(field.get("MaxHP", 120))
	if hp > 0 and old_hp * 2 > max_hp and hp * 2 <= max_hp:
		play("low_life")
	if int(field.get("Healed", 0)) > 0:
		play("heal")
	if int(field.get("Casts", 0)) > int(old_field.get("Casts", 0)):
		play("fire")
	if int(field.get("Level", 0)) > int(old_field.get("Level", 0)):
		play("levelup")
	var swing := int(data.get("Swing", 0))
	if swing > 0 and int(prior.get("Swing", 0)) == 0:
		play("swing")
	var warning := int(data.get("Warning", 0))
	var old_warning := int(prior.get("Warning", 0))
	if warning > 0 and old_warning == 0:
		play("warning")
	elif old_warning > 0 and warning == 0 and int(data.get("EnemyHP", 0)) > 0:
		play("slam")
	if not bool(prior.get("Loot", false)) and bool(data.get("Loot", false)):
		play("loot")
	if not bool(prior.get("JustEquipped", false)) and bool(data.get("JustEquipped", false)):
		play("pickup")
	if not bool(prior.get("Cleared", false)) and bool(data.get("Cleared", false)):
		play("clear")
	if _enemy_hurt(prior, data):
		play("hit")
	var result := str(data.get("Result", ""))
	var old_result := str(prior.get("Result", ""))
	if result == "dodge" and old_result != "dodge":
		play("dodge")
	elif result in ["denied", "far"] and result != old_result:
		play("deny")


func _enemy_hurt(prior: Dictionary, data: Dictionary) -> bool:
	if int(data.get("EnemyHP", 0)) < int(prior.get("EnemyHP", 0)):
		return true
	var before := _pack_hp(prior)
	var after := _pack_hp(data)
	return before >= 0 and after >= 0 and after < before


func _pack_hp(state: Dictionary) -> int:
	var field: Variant = state.get("Field")
	if not field is Dictionary:
		return -1
	var pack: Variant = field.get("Pack")
	if not pack is Array:
		return -1
	var total := 0
	for unit: Variant in pack:
		if unit is Dictionary:
			total += int(unit.get("HP", 0))
	return total
