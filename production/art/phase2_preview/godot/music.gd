extends Node

const AUDIO := preload("res://audio_settings.gd")

# Looping original music bed for the shared trial scenes. Key combat cues ask
# for a brief, light dip so warnings and rewards stay readable.
const STREAM := preload("res://music_nightfall.wav")
const CLIP := "music.nightfall"
const BUS_NAME := "Music"
const BASE_DB := -16.0
const DUCK_DB := -4.0
const DUCK_HOLD := 0.45
const DUCK_RATE := 18.0

var player: AudioStreamPlayer
var _duck_hold := 0.0
var _offset_db := 0.0


func _ready() -> void:
	AUDIO.ensure_bus(BUS_NAME)
	var settings: Dictionary = AUDIO.load_values()
	AUDIO.apply_to_bus(float(settings.get("music_volume", AUDIO.DEFAULT_MUSIC_VOLUME)),
		bool(settings.get("music_muted", false)), BUS_NAME)
	var stream := STREAM as AudioStreamWAV
	if stream != null:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	player = AudioStreamPlayer.new()
	player.name = "NightfallLoop"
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


func on_cue(_clip: String = "") -> void:
	_duck_hold = DUCK_HOLD
	set_process(player != null)


func _process(delta: float) -> void:
	_advance(delta)
	if player != null and _duck_hold <= 0.0 and absf(_offset_db) < 0.01:
		player.volume_db = BASE_DB
		set_process(false)


func _advance(delta: float) -> void:
	if player == null:
		return
	_duck_hold = maxf(0.0, _duck_hold - delta)
	var target := DUCK_DB if _duck_hold > 0.0 else 0.0
	_offset_db = move_toward(_offset_db, target, DUCK_RATE * delta)
	player.volume_db = BASE_DB + _offset_db
