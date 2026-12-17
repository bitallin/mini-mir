extends Node

const AUDIO := preload("res://audio_settings.gd")

# Local HUD click feedback on the UI bus. Clips are original procedural assets
# listed in production/art/phase2_preview/audio.json.
const STREAMS := {
	"tap": preload("res://ui_tap.wav"),
	"cancel": preload("res://ui_cancel.wav"),
	"ready": preload("res://ui_ready.wav"),
}
const VOLUME_DB := {
	"tap": -10.0,
	"cancel": -12.0,
	"ready": -11.0,
}
const VOICES := 3
const HISTORY_LIMIT := 64
const BUS_NAME := "UI"

var history: Array[String] = []
var _voices: Dictionary = {}
var _next: Dictionary = {}


func _ready() -> void:
	_ensure_bus()
	var settings: Dictionary = AUDIO.load_values()
	AUDIO.apply_to_bus(float(settings.get("ui_volume", AUDIO.DEFAULT_UI_VOLUME)),
		bool(settings.get("ui_muted", false)), BUS_NAME)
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


func _ensure_bus() -> void:
	if AudioServer.get_bus_index(BUS_NAME) >= 0:
		return
	var index := AudioServer.bus_count
	AudioServer.add_bus(index)
	AudioServer.set_bus_name(index, BUS_NAME)
	AudioServer.set_bus_send(index, "Master")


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
		push_error("Unknown UI sound: " + clip)
		return false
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
