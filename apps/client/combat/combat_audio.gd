extends Node

const AUDIO = preload("res://combat/audio_settings.gd")

# Runtime feedback for the authoritative shared-world combat slice. Every clip
# is copied byte-for-byte from the procedural ledger by tools/content_pipeline/
# sync_runtime.py; there are no external samples.
const CLIPS := {
	"swing": preload("res://assets/combat/audio/sfx_swing.wav"),
	"hit": preload("res://assets/combat/audio/sfx_hit.wav"),
	"dodge": preload("res://assets/combat/audio/sfx_dodge.wav"),
	"deny": preload("res://assets/combat/audio/sfx_deny.wav"),
	"warning": preload("res://assets/combat/audio/sfx_warning.wav"),
	"hurt": preload("res://assets/combat/audio/sfx_hurt.wav"),
	"low_life": preload("res://assets/combat/audio/sfx_low_life.wav"),
	"death": preload("res://assets/combat/audio/sfx_death.wav"),
	"clear": preload("res://assets/combat/audio/sfx_clear.wav"),
	"tap": preload("res://assets/combat/audio/ui_tap.wav"),
	"cancel": preload("res://assets/combat/audio/ui_cancel.wav"),
	"ready": preload("res://assets/combat/audio/ui_ready.wav"),
	"use": preload("res://assets/combat/audio/ui_use.wav"),
	"lock": preload("res://assets/combat/audio/ui_lock.wav"),
	"split": preload("res://assets/combat/audio/ui_split.wav"),
	"salvage": preload("res://assets/combat/audio/ui_salvage.wav"),
	"enhance": preload("res://assets/combat/audio/ui_enhance.wav"),
	"map_open": preload("res://assets/combat/audio/ui_map_open.wav"),
	"map_close": preload("res://assets/combat/audio/ui_map_close.wav"),
	"map_tab": preload("res://assets/combat/audio/ui_map_tab.wav"),
	"map_pin": preload("res://assets/combat/audio/ui_map_pin.wav"),
	"travel_cast": preload("res://assets/combat/audio/ui_travel_cast.wav"),
	"travel_arrive": preload("res://assets/combat/audio/ui_travel_arrive.wav"),
	"waypoint_unlock": preload("res://assets/combat/audio/ui_waypoint_unlock.wav"),
	"nav_start": preload("res://assets/combat/audio/ui_nav_start.wav"),
	"nav_arrive": preload("res://assets/combat/audio/ui_nav_arrive.wav"),
	"nav_cancel": preload("res://assets/combat/audio/ui_nav_cancel.wav"),
	"relic": preload("res://assets/combat/audio/sfx_relic.wav"),
	"boss_intro": preload("res://assets/combat/audio/sfx_boss_intro.wav"),
	"boss_enrage": preload("res://assets/combat/audio/sfx_boss_enrage.wav"),
	"boss_death": preload("res://assets/combat/audio/sfx_boss_death.wav"),
	"loot": preload("res://assets/combat/audio/sfx_loot.wav"),
	"pickup": preload("res://assets/combat/audio/sfx_pickup.wav"),
	"levelup": preload("res://assets/combat/audio/sfx_levelup.wav"),
	"warrior_slaughter": preload("res://assets/combat/audio/sfx_warrior_slaughter.wav"),
	"warrior_trance": preload("res://assets/combat/audio/sfx_warrior_trance.wav"),
	"warrior_half_moon": preload("res://assets/combat/audio/sfx_warrior_half_moon.wav"),
	"warrior_pierce": preload("res://assets/combat/audio/sfx_warrior_pierce.wav"),
	"warrior_fire_sword": preload("res://assets/combat/audio/sfx_warrior_fire_sword.wav"),
	"warrior_fire_burst": preload("res://assets/combat/audio/sfx_warrior_fire_burst.wav"),
	"warrior_charge": preload("res://assets/combat/audio/sfx_warrior_charge.wav"),
	"warrior_sky_cleave": preload("res://assets/combat/audio/sfx_warrior_sky_cleave.wav"),
	"warrior_sun_chase": preload("res://assets/combat/audio/sfx_warrior_sun_chase.wav"),
	"warrior_stun": preload("res://assets/combat/audio/sfx_warrior_stun.wav"),
	"warrior_flame_wheel": preload("res://assets/combat/audio/sfx_warrior_flame_wheel.wav"),
	"warrior_moon_cleave": preload("res://assets/combat/audio/sfx_warrior_moon_cleave.wav"),
	"warrior_iron_vow": preload("res://assets/combat/audio/sfx_warrior_iron_vow.wav"),
}
const STEP_CLIPS := {
	"stone": [preload("res://assets/combat/audio/sfx_step_stone_1.wav"), preload("res://assets/combat/audio/sfx_step_stone_2.wav")],
	"grass": [preload("res://assets/combat/audio/sfx_step_grass_1.wav"), preload("res://assets/combat/audio/sfx_step_grass_2.wav")],
}
const AMBIENCE_STREAM = preload("res://assets/combat/audio/ambience_gate.wav")
const MUSIC_STREAM = preload("res://assets/combat/audio/music_nightfall.wav")
const VOLUME_DB := {
	"swing": -8.0, "hit": -3.0, "dodge": -7.0, "deny": -5.0, "warning": -3.0,
	"hurt": -2.0, "low_life": -4.0, "death": -1.0, "clear": -1.0,
	"step_stone": -15.0, "step_grass": -17.0,
	"tap": -10.0, "cancel": -12.0, "ready": -11.0,
	"use": -8.0, "lock": -10.0, "split": -10.0, "salvage": -7.0, "enhance": -6.0,
	"map_open": -8.0, "map_close": -10.0, "map_tab": -11.0, "map_pin": -9.0,
	"travel_cast": -4.0, "travel_arrive": -5.0, "waypoint_unlock": -3.0,
	"nav_start": -10.0, "nav_arrive": -7.0, "nav_cancel": -12.0,
	"relic": -3.0, "loot": -4.0, "pickup": -3.0, "levelup": -1.0,
	"boss_intro": -2.5, "boss_enrage": -1.0, "boss_death": -1.0,
	"warrior_slaughter": -5.0, "warrior_trance": -2.0, "warrior_half_moon": -3.0,
	"warrior_pierce": -3.0, "warrior_fire_sword": -2.0, "warrior_fire_burst": -1.0,
	"warrior_charge": -2.0, "warrior_sky_cleave": -1.0, "warrior_sun_chase": -1.0,
	"warrior_stun": -3.0, "warrior_flame_wheel": -3.0, "warrior_moon_cleave": -4.0,
	"warrior_iron_vow": -3.0,
}
const KEY_CUES := ["boss_intro", "boss_enrage", "boss_death", "warning", "death", "clear", "loot", "relic", "pickup", "levelup"]
const VOICES := 3
const STEP_VOICES := 2
const SPATIAL_VOICES := 10
const HISTORY_LIMIT := 192
const STEP_DISTANCE := 0.58
const TELEPORT_DISTANCE := 1.5
const AMBIENCE_BASE_DB := -14.0
const AMBIENCE_COMBAT_DB := -6.0
const MUSIC_BASE_DB := -16.0
const MUSIC_DUCK_DB := -4.0
const MUSIC_DUCK_HOLD := 0.45
const DUCK_RATE := 18.0

var history: Array[String] = []
var in_combat := false
var _voices: Dictionary = {}
var _next: Dictionary = {}
var _step_voices: Dictionary = {}
var _step_next: Dictionary = {}
var _step_phase: Dictionary = {}
var _step_last: Dictionary = {}
var _spatial: Array[AudioStreamPlayer3D] = []
var _spatial_next := 0
var _ambience: AudioStreamPlayer
var _music: AudioStreamPlayer
var _ambience_offset := 0.0
var _music_offset := 0.0
var _music_hold := 0.0
var _safe_polygon: Array = []
var _roads: Array = []


func _ready() -> void:
	_setup_bus("SFX", "sfx_volume", "sfx_muted", AUDIO.DEFAULT_VOLUME)
	_setup_bus("UI", "ui_volume", "ui_muted", AUDIO.DEFAULT_UI_VOLUME)
	_setup_bus("Ambience", "ambience_volume", "ambience_muted", AUDIO.DEFAULT_AMBIENCE_VOLUME)
	_setup_bus("Music", "music_volume", "music_muted", AUDIO.DEFAULT_MUSIC_VOLUME)
	for clip: String in CLIPS:
		_voices[clip] = _make_pool(CLIPS[clip], VOLUME_DB.get(clip, 0.0), "SFX", VOICES, clip)
		_next[clip] = 0
	for surface: String in STEP_CLIPS:
		for variant in STEP_CLIPS[surface].size():
			var key := "%s_%d" % [surface, variant]
			_step_voices[key] = _make_pool(STEP_CLIPS[surface][variant], VOLUME_DB["step_" + surface], "SFX", STEP_VOICES, key)
			_step_next[key] = 0
	for index in SPATIAL_VOICES:
		var spatial := AudioStreamPlayer3D.new()
		spatial.name = "Spatial_%d" % index
		spatial.bus = "SFX"
		spatial.unit_size = 4.5
		spatial.max_distance = 26.0
		spatial.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		spatial.panning_strength = 0.85
		add_child(spatial)
		_spatial.append(spatial)
	_ambience = _make_loop(AMBIENCE_STREAM, "Ambience", AMBIENCE_BASE_DB, "GateAmbience")
	_music = _make_loop(MUSIC_STREAM, "Music", MUSIC_BASE_DB, "NightfallMusic")


func _setup_bus(bus_name: String, volume_key: String, mute_key: String, default_volume: float) -> void:
	AUDIO.ensure_bus(bus_name)
	var settings: Dictionary = AUDIO.load_values()
	AUDIO.apply_to_bus(float(settings.get(volume_key, default_volume)), bool(settings.get(mute_key, false)), bus_name)


func _make_pool(stream: AudioStream, volume_db: float, bus: String, count: int, key: String) -> Array:
	var pool: Array = []
	for index in count:
		var player := AudioStreamPlayer.new()
		player.name = "%s_%d" % [key, index]
		player.stream = stream
		player.bus = bus
		player.volume_db = volume_db
		add_child(player)
		pool.append(player)
	return pool


func _make_loop(stream: AudioStream, bus: String, volume_db: float, node_name: String) -> AudioStreamPlayer:
	var wav := stream as AudioStreamWAV
	if wav != null:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = roundi(wav.get_length() * wav.mix_rate)
	var player := AudioStreamPlayer.new()
	player.name = node_name
	player.stream = stream
	player.bus = bus
	player.volume_db = volume_db
	add_child(player)
	if wav != null:
		player.play()
	return player


func _exit_tree() -> void:
	for player in _all_players():
		if player != null:
			player.stop()
	for player in _spatial:
		if player != null:
			player.stop()
	OS.delay_msec(80)
	for player in _all_players():
		if player != null:
			player.stream = null
	for player in _spatial:
		if player != null:
			player.stream = null


func _all_players() -> Array[AudioStreamPlayer]:
	var players: Array[AudioStreamPlayer] = []
	for pool: Array in _voices.values():
		for player: Variant in pool:
			players.append(player as AudioStreamPlayer)
	for pool: Array in _step_voices.values():
		for player: Variant in pool:
			players.append(player as AudioStreamPlayer)
	if _ambience != null:
		players.append(_ambience)
	if _music != null:
		players.append(_music)
	return players


func configure_surfaces(layout: Dictionary) -> void:
	_safe_polygon = layout.get("safe_zone", {}).get("polygon_xz", [])
	_roads = layout.get("roads", [])
	_step_phase.clear()
	_step_last.clear()


func clear_history() -> void:
	history.clear()


func reset_footsteps() -> void:
	_step_phase.clear()
	_step_last.clear()


func _remember(clip: String) -> void:
	history.append(clip)
	while history.size() > HISTORY_LIMIT:
		history.pop_front()


func play(clip: String, offset_db := 0.0) -> bool:
	if not _voices.has(clip):
		push_error("Unknown combat sound: " + clip)
		return false
	if clip in KEY_CUES:
		_music_hold = MUSIC_DUCK_HOLD
	_remember(clip)
	var pool: Array = _voices.get(clip, [])
	if pool.is_empty():
		return false
	var index := int(_next.get(clip, 0)) % pool.size()
	_next[clip] = (index + 1) % pool.size()
	var player := pool[index] as AudioStreamPlayer
	if player == null:
		return false
	player.volume_db = float(VOLUME_DB.get(clip, 0.0)) + offset_db
	player.stop()
	player.play()
	return true


# Positional variant for other players' swings, skills, hits and monster
# reactions. Keeps the same clip ledger and history as the 2D feedback pools so
# audio assertions stay comparable, while the 10-voice 3D pool follows the
# active camera/listener and pans by world position.
func play_at(clip: String, world_pos: Vector3, offset_db := 0.0) -> bool:
	if not CLIPS.has(clip) or _spatial.is_empty():
		return play(clip, offset_db)
	if clip in KEY_CUES:
		_music_hold = MUSIC_DUCK_HOLD
	_remember(clip)
	var player := _spatial[_spatial_next % _spatial.size()]
	_spatial_next = (_spatial_next + 1) % _spatial.size()
	if player == null:
		return false
	player.stream = CLIPS[clip]
	player.position = world_pos
	player.volume_db = float(VOLUME_DB.get(clip, 0.0)) + offset_db
	player.stop()
	player.play()
	return true


func spatial_voice_count() -> int:
	return _spatial.size()


func play_step(surface: String, offset_db := 0.0) -> bool:
	var clips: Array = STEP_CLIPS.get(surface, [])
	if clips.is_empty():
		return false
	var variant := int(_step_next.get(surface, 0)) % clips.size()
	_step_next[surface] = (variant + 1) % clips.size()
	var key := "%s_%d" % [surface, variant]
	var pool: Array = _step_voices.get(key, [])
	if pool.is_empty():
		return false
	_remember("step_" + surface)
	var index := int(_step_next.get(key, 0)) % pool.size()
	_step_next[key] = (index + 1) % pool.size()
	var player := pool[index] as AudioStreamPlayer
	if player == null:
		return false
	player.volume_db = float(VOLUME_DB.get("step_" + surface, -15.0)) + offset_db
	player.stop()
	player.play()
	return true


func surface_at(x: float, z: float) -> String:
	if _point_in_polygon(x, z, _safe_polygon):
		return "stone"
	for road in _roads:
		var points: Array = road.get("points_xz", [])
		if points.size() < 2:
			continue
		if _polyline_distance(x, z, points) <= float(road.get("width_m", 0.0)) * 0.5:
			return "stone"
	return "grass"


func track(actor: String, position: Vector3, alive: bool, offset_db := 0.0) -> void:
	var flat := Vector3(position.x, 0.0, position.z)
	if not alive or not _step_last.has(actor):
		_step_last[actor] = flat
		_step_phase[actor] = 0.0
		return
	var last: Vector3 = _step_last[actor]
	_step_last[actor] = flat
	var step := flat.distance_to(last)
	if step > TELEPORT_DISTANCE or step <= 0.0005:
		_step_phase[actor] = 0.0
		return
	var phase := float(_step_phase.get(actor, 0.0)) + step
	while phase >= STEP_DISTANCE:
		phase -= STEP_DISTANCE
		play_step(surface_at(flat.x, flat.z), offset_db)
	_step_phase[actor] = phase


func set_combat(active: bool) -> void:
	in_combat = active


func _process(delta: float) -> void:
	if _ambience != null:
		var target := -AMBIENCE_COMBAT_DB if in_combat else 0.0
		_ambience_offset = move_toward(_ambience_offset, target, DUCK_RATE * delta)
		_ambience.volume_db = AMBIENCE_BASE_DB + _ambience_offset
	if _music != null:
		_music_hold = maxf(0.0, _music_hold - delta)
		var target := -MUSIC_DUCK_DB if _music_hold > 0.0 else 0.0
		_music_offset = move_toward(_music_offset, target, DUCK_RATE * delta)
		_music.volume_db = MUSIC_BASE_DB + _music_offset


func ambience_db() -> float:
	return _ambience.volume_db if _ambience != null else 0.0


func music_db() -> float:
	return _music.volume_db if _music != null else 0.0


func music_hold() -> float:
	return _music_hold


static func _point_in_polygon(x: float, z: float, polygon: Array) -> bool:
	var inside := false
	var count := polygon.size()
	if count < 3:
		return false
	for index in count:
		var a: Array = polygon[index]
		var b: Array = polygon[(index + 1) % count]
		var ax := float(a[0])
		var az := float(a[1])
		var bx := float(b[0])
		var bz := float(b[1])
		if (az > z) != (bz > z):
			var cross := ax + (z - az) * (bx - ax) / (bz - az)
			if x < cross:
				inside = not inside
	return inside


static func _segment_distance(px: float, pz: float, ax: float, az: float, bx: float, bz: float) -> float:
	var dx := bx - ax
	var dz := bz - az
	var length_sq := dx * dx + dz * dz
	if length_sq <= 1e-12:
		return Vector2(px - ax, pz - az).length()
	var t := clampf(((px - ax) * dx + (pz - az) * dz) / length_sq, 0.0, 1.0)
	return Vector2(px - (ax + dx * t), pz - (az + dz * t)).length()


static func _polyline_distance(x: float, z: float, points: Array) -> float:
	var best := INF
	for index in points.size() - 1:
		var a: Array = points[index]
		var b: Array = points[index + 1]
		best = minf(best, _segment_distance(x, z, float(a[0]), float(a[1]), float(b[0]), float(b[1])))
	return best
