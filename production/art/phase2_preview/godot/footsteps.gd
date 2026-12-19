extends Node

const AUDIO := preload("res://audio_settings.gd")

# Footstep variants for the three authored surfaces. The shared trials expose
# the flagstone road and its grass verge; wood is kept for camp structures.
const STREAMS := {
	"step_grass_1": preload("res://sfx_step_grass_1.wav"),
	"step_grass_2": preload("res://sfx_step_grass_2.wav"),
	"step_stone_1": preload("res://sfx_step_stone_1.wav"),
	"step_stone_2": preload("res://sfx_step_stone_2.wav"),
	"step_wood_1": preload("res://sfx_step_wood_1.wav"),
	"step_wood_2": preload("res://sfx_step_wood_2.wav"),
}
const SURFACES := {
	"stone": ["step_stone_1", "step_stone_2"],
	"wood": ["step_wood_1", "step_wood_2"],
	"grass": ["step_grass_1", "step_grass_2"],
}
const VOLUME_DB := {
	"step_grass_1": -17.0,
	"step_grass_2": -17.0,
	"step_stone_1": -15.0,
	"step_stone_2": -15.0,
	"step_wood_1": -14.0,
	"step_wood_2": -14.0,
}
# Matches the leg cycle in trial_motion.gd: stride advances 5.4 per metre, so
# half a swing (one footfall) spans 0.58 m.
const STEP_DISTANCE := 0.58
# Mirrors the paved corridor width in scene_parts.landscape.
const PATH_HALF_WIDTH := 1.25
const TELEPORT_DISTANCE := 1.5
const VOICES := 2
const HISTORY_LIMIT := 64
const BUS_NAME := "SFX"

var history: Array[String] = []
var _voices: Dictionary = {}
var _next: Dictionary = {}
var _actors: Dictionary = {}
var _variant: Dictionary = {}
var _last_volume_db := 0.0


func _ready() -> void:
	AUDIO.ensure_bus(BUS_NAME)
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


func reset() -> void:
	_actors.clear()
	_variant.clear()


func play(clip: String, offset_db := 0.0) -> bool:
	if not STREAMS.has(clip):
		push_error("Unknown footstep clip: " + clip)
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
	var db := float(VOLUME_DB.get(clip, 0.0)) + offset_db
	player.volume_db = db
	_last_volume_db = db
	player.stop()
	player.play()
	return true


# Advance one actor's visual position. Each full stride emits the next variant
# for the surface underfoot; teleports reseed without a step and the dead or
# stationary stay silent.
func track(actor: String, position: Vector3, alive: bool, offset_db := 0.0) -> void:
	var flat := Vector3(position.x, 0.0, position.z)
	if not alive:
		_actors[actor] = {"last": flat, "phase": 0.0}
		return
	if not _actors.has(actor):
		_actors[actor] = {"last": flat, "phase": 0.0}
		return
	var state: Dictionary = _actors[actor]
	var last: Vector3 = state["last"]
	var step := flat.distance_to(last)
	state["last"] = flat
	if step > TELEPORT_DISTANCE or step <= 0.0005:
		state["phase"] = 0.0
		return
	var phase := float(state["phase"]) + step
	while phase >= STEP_DISTANCE:
		phase -= STEP_DISTANCE
		_emit(surface_at(flat), offset_db)
	state["phase"] = phase


func _emit(surface: String, offset_db: float) -> void:
	var clips: Array = SURFACES.get(surface, [])
	if clips.is_empty():
		return
	var index := int(_variant.get(surface, 0)) % clips.size()
	_variant[surface] = (index + 1) % clips.size()
	play(str(clips[index]), offset_db)


static func path_center(x: float) -> float:
	# Mirrors scene_parts.path_center used to lay the flagstones and verges.
	return 0.2 + 0.22 * x + 0.66 * sin(0.34 * x)


static func surface_at(position: Vector3) -> String:
	return "stone" if absf(position.z - path_center(position.x)) <= PATH_HALF_WIDTH else "grass"
