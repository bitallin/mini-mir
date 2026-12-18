extends Node

const AUDIO := preload("res://audio_settings.gd")

# Looping original ambience bed for the shared trial scenes. The WAV is built
# with circular filtering and whole-cycle gusts so the loop point is seamless.
const STREAM := preload("res://ambience_gate.wav")
const CLIP := "ambience.gate"
const BUS_NAME := "Ambience"
const BASE_DB := -14.0
const COMBAT_DB := -6.0
const DUCK_RATE := 18.0

var player: AudioStreamPlayer
var in_combat := false
var _duck_db := 0.0


func _ready() -> void:
	AUDIO.ensure_bus(BUS_NAME)
	var settings: Dictionary = AUDIO.load_values()
	AUDIO.apply_to_bus(float(settings.get("ambience_volume", AUDIO.DEFAULT_AMBIENCE_VOLUME)),
		bool(settings.get("ambience_muted", false)), BUS_NAME)
	var stream := STREAM as AudioStreamWAV
	if stream != null:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	player = AudioStreamPlayer.new()
	player.name = "GateLoop"
	player.stream = stream
	player.bus = BUS_NAME
	player.volume_db = BASE_DB
	add_child(player)
	if stream != null:
		player.play()
	set_process(false)


# Give the audio thread a mix window to release the looping playback before
# the engine tears down the resource cache.
func _exit_tree() -> void:
	if player != null:
		player.stop()
	OS.delay_msec(80)
	if player != null:
		player.stream = null


func target_db() -> float:
	return BASE_DB + (COMBAT_DB if in_combat else 0.0)


func set_combat(active: bool) -> void:
	if active == in_combat:
		return
	in_combat = active
	set_process(player != null)


func on_snapshot(data: Dictionary) -> void:
	set_combat(combat_active(data))


func _process(delta: float) -> void:
	_advance(delta)
	if player != null and absf(player.volume_db - target_db()) < 0.01:
		set_process(false)


func _advance(delta: float) -> void:
	if player == null:
		return
	_duck_db = move_toward(_duck_db, COMBAT_DB if in_combat else 0.0, DUCK_RATE * delta)
	player.volume_db = BASE_DB + _duck_db


static func combat_active(data: Dictionary) -> bool:
	if data.is_empty() or int(data.get("HP", 0)) <= 0 or bool(data.get("Cleared", false)):
		return false
	if int(data.get("EnemyHP", 0)) > 0:
		return true
	var field: Variant = data.get("Field")
	if field is Dictionary:
		var pack: Variant = field.get("Pack")
		if pack is Array:
			for unit: Variant in pack:
				if unit is Dictionary and int(unit.get("HP", 0)) > 0:
					return true
	return false
