extends SceneTree

const SFX := preload("res://sfx.gd")
const UI_SFX := preload("res://ui_sfx.gd")
const AMBIENCE := preload("res://ambience.gd")
const MUSIC := preload("res://music.gd")
const FOOTSTEPS := preload("res://footsteps.gd")
const AUDIO := preload("res://audio_settings.gd")
const TRIAL := preload("res://trial.gd")

var failures: Array[String] = []
var sfx: SFX
var ui_sfx: UI_SFX
var ambience: AMBIENCE
var music: MUSIC
var footsteps: FOOTSTEPS


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func base_field() -> Dictionary:
	return {
		"Round": 1,
		"HP": 120,
		"EnemyHP": 240,
		"Loot": false,
		"Cleared": false,
		"JustEquipped": false,
		"Upgraded": false,
		"Swing": 0,
		"Warning": 0,
		"Field": {
			"Level": 1,
			"Casts": 0,
			"Healed": 0,
			"Pack": [{"HP": 150}, {"HP": 150}, {"HP": 150}],
		},
	}


func base_elite() -> Dictionary:
	var state := base_field()
	state.erase("Field")
	return state


func expect_sounds(label: String, prior: Dictionary, data: Dictionary, expected: Array) -> void:
	sfx.clear_history()
	sfx.on_snapshot(prior, data)
	var got: Array[String] = sfx.history.duplicate()
	check(got == expected, "%s: expected %s, got %s" % [label, str(expected), str(got)])


func _initialize() -> void:
	await process_frame
	sfx = SFX.new()
	sfx.name = "SfxCheck"
	root.add_child(sfx)
	ui_sfx = UI_SFX.new()
	ui_sfx.name = "UiSfxCheck"
	root.add_child(ui_sfx)
	ambience = AMBIENCE.new()
	ambience.name = "AmbienceCheck"
	root.add_child(ambience)
	music = MUSIC.new()
	music.name = "MusicCheck"
	root.add_child(music)
	footsteps = FOOTSTEPS.new()
	footsteps.name = "FootstepsCheck"
	root.add_child(footsteps)
	await process_frame
	_check_clips()
	_check_footsteps()
	_check_ui_clips()
	_check_ambience()
	_check_music()
	_check_events()
	_check_result_hints()
	_stop_voices()
	for frame in 5:
		await process_frame
	OS.delay_msec(100)
	_release_voices()
	for frame in 5:
		await process_frame
	OS.delay_msec(100)
	if failures.is_empty():
		print("PASS sfx: %d clips on SFX bus, %d footstep clips on SFX bus, %d UI clips on UI bus, 1 ambience loop on Ambience bus, 1 music loop on Music bus, snapshot event diff and voice rotation" %
			[SFX.STREAMS.size(), FOOTSTEPS.STREAMS.size(), UI_SFX.STREAMS.size()])
		quit(0)
	else:
		push_error("SFX check failed: " + str(failures))
		quit(1)


func _check_clips() -> void:
	check(AudioServer.get_bus_index("SFX") >= 0, "SFX bus was not created")
	check(SFX.STREAMS.size() == 20, "expected 20 clips, got %d" % SFX.STREAMS.size())
	for clip: String in SFX.STREAMS:
		var stream := SFX.STREAMS[clip] as AudioStream
		check(stream is AudioStreamWAV, "%s is not an imported WAV stream" % clip)
		if stream != null:
			check(stream.get_length() > 0.05, "%s has implausible length %.3f" % [clip, stream.get_length()])
		sfx.clear_history()
		check(sfx.play(clip), "play(%s) failed" % clip)
		check(sfx.history == [clip], "history after play(%s) is %s" % [clip, str(sfx.history)])
		var pool: Array = sfx._voices.get(clip, [])
		check(pool.size() == SFX.VOICES, "%s pool size %d" % [clip, pool.size()])
		for voice: Variant in pool:
			var player := voice as AudioStreamPlayer
			check(player != null and player.bus == "SFX" and player.stream == stream,
				"%s voice is not bound to the SFX bus stream" % clip)
		var first := pool[0] as AudioStreamPlayer
		if first != null:
			check(first.playing, "%s did not start playing" % clip)
	sfx.clear_history()
	for index in 5:
		sfx.play("hit")
	check(sfx.history.size() == 5, "five hit plays were not recorded")
	# The clip sweep above used voice 0 once; five more plays land on 1, 2, 0, 1, 2.
	check(int(sfx._next.get("hit", -1)) == 0, "voice rotation did not wrap to 0")
	var last := (sfx._voices["hit"] as Array)[2] as AudioStreamPlayer
	if last != null:
		check(last.playing, "rotated hit voice was not playing")
	sfx.clear_history()
	for index in SFX.HISTORY_LIMIT + 12:
		sfx.play("swing")
	check(sfx.history.size() == SFX.HISTORY_LIMIT, "history was not bounded to %d" % SFX.HISTORY_LIMIT)


func _check_footsteps() -> void:
	check(AudioServer.get_bus_index("SFX") >= 0, "SFX bus missing for footsteps")
	check(FOOTSTEPS.STREAMS.size() == 6, "expected 6 footstep clips, got %d" % FOOTSTEPS.STREAMS.size())
	for clip: String in FOOTSTEPS.STREAMS:
		var stream := FOOTSTEPS.STREAMS[clip] as AudioStream
		check(stream is AudioStreamWAV, "footstep %s is not an imported WAV stream" % clip)
		if stream != null:
			check(stream.get_length() > 0.09, "footstep %s has implausible length %.3f" % [clip, stream.get_length()])
			check(stream.get_length() < 0.16, "footstep %s is too long %.3f" % [clip, stream.get_length()])
		footsteps.clear_history()
		check(footsteps.play(clip), "footsteps.play(%s) failed" % clip)
		check(footsteps.history == [clip], "footstep history after play(%s) is %s" % [clip, str(footsteps.history)])
		var pool: Array = footsteps._voices.get(clip, [])
		check(pool.size() == FOOTSTEPS.VOICES, "footstep %s pool size %d" % [clip, pool.size()])
		for voice: Variant in pool:
			var player := voice as AudioStreamPlayer
			check(player != null and player.bus == "SFX" and player.stream == stream,
				"footstep %s voice is not bound to the SFX bus stream" % clip)
		var first := pool[0] as AudioStreamPlayer
		if first != null:
			check(first.playing, "footstep %s did not start playing" % clip)
	check(FOOTSTEPS.surface_at(Vector3(-1.15, 0, 0.62)) == "stone", "spawn should be on the stone road")
	check(FOOTSTEPS.surface_at(Vector3(1.5, 0, 0.85)) == "stone", "road midpoint should be stone")
	check(FOOTSTEPS.surface_at(Vector3(-2.5, 0, 1.8)) == "grass", "north-west verge should be grass")
	check(FOOTSTEPS.surface_at(Vector3(1.5, 0, -2.6)) == "grass", "south verge should be grass")
	for surface: String in ["stone", "wood", "grass"]:
		check((FOOTSTEPS.SURFACES.get(surface, []) as Array).size() == 2,
			"%s surface should have two variants" % surface)
	# Walking the road emits alternating stone variants and stops when idle.
	footsteps.clear_history()
	footsteps.reset()
	footsteps.track("hero", Vector3(-1.15, 0, 0.62), true)
	for i in 12:
		footsteps.track("hero", Vector3(-1.15 + 0.1 * (i + 1), 0, 0.62), true)
	check(footsteps.history == ["step_stone_1", "step_stone_2"],
		"stone walk should emit alternating variants: " + str(footsteps.history))
	var still := footsteps.history.size()
	for i in 30:
		footsteps.track("hero", Vector3(0.05, 0, 0.62), true)
	check(footsteps.history.size() == still, "stationary tracker emitted a step")
	# Stepping onto grass emits the grass pair.
	footsteps.clear_history()
	footsteps.reset()
	footsteps.track("hero", Vector3(-2.0, 0, 1.3), true)
	for i in 12:
		footsteps.track("hero", Vector3(-2.0 + 0.1 * (i + 1), 0, 1.3), true)
	check(footsteps.history == ["step_grass_1", "step_grass_2"],
		"grass walk should emit alternating variants: " + str(footsteps.history))
	# Death silences steps; tracking resumes from the revived position without a jump step.
	footsteps.clear_history()
	footsteps.reset()
	footsteps.track("hero", Vector3(-1.15, 0, 0.62), true)
	for i in 7:
		footsteps.track("hero", Vector3(-1.15 + 0.1 * (i + 1), 0, 0.62), false)
	check(footsteps.history.is_empty(), "dead hero emitted footsteps")
	footsteps.track("hero", Vector3(-0.45, 0, 0.62), true)
	for i in 6:
		footsteps.track("hero", Vector3(-0.45 + 0.1 * (i + 1), 0, 0.62), true)
	check(footsteps.history == ["step_stone_1"], "revived walk did not emit one stone step: " + str(footsteps.history))
	# A teleport reseeds the stride without playing a step.
	footsteps.clear_history()
	footsteps.reset()
	footsteps.track("hero", Vector3(-1.15, 0, 0.62), true)
	footsteps.track("hero", Vector3(4.0, 0, -2.6), true)
	check(footsteps.history.is_empty(), "teleport emitted a footstep")
	for i in 6:
		footsteps.track("hero", Vector3(4.0, 0, -2.6 - 0.1 * (i + 1)), true)
	check(footsteps.history == ["step_grass_1"], "walk after teleport did not emit one grass step: " + str(footsteps.history))
	# Remote actors use an offset volume on the same SFX bus.
	footsteps.clear_history()
	footsteps.reset()
	footsteps.track("mate", Vector3(-2.0, 0, 1.3), true, -4.0)
	for i in 6:
		footsteps.track("mate", Vector3(-2.0 + 0.1 * (i + 1), 0, 1.3), true, -4.0)
	check(footsteps.history == ["step_grass_1"], "mate walk did not emit one step: " + str(footsteps.history))
	check(absf(footsteps._last_volume_db - (float(FOOTSTEPS.VOLUME_DB["step_grass_1"]) - 4.0)) < 0.01,
		"mate footstep volume %.2f" % footsteps._last_volume_db)
	footsteps.clear_history()
	for index in FOOTSTEPS.HISTORY_LIMIT + 4:
		footsteps.play("step_wood_1")
	check(footsteps.history.size() == FOOTSTEPS.HISTORY_LIMIT,
		"footstep history was not bounded to %d" % FOOTSTEPS.HISTORY_LIMIT)


func _check_result_hints() -> void:
	var expected := {
		"dodge": "闪避",
		"miss": "未命中",
		"denied": "无法执行",
		"far": "距离过远",
		"healthy": "无需治疗",
		"": "",
		"unknown": "",
	}
	for result: String in expected:
		check(TRIAL.result_hint(result) == expected[result],
			"result hint %s expected %s got %s" % [result, expected[result], TRIAL.result_hint(result)])


func _check_ambience() -> void:
	check(AudioServer.get_bus_index("Ambience") >= 0, "Ambience bus was not created")
	check(ambience.player != null, "ambience player was not created")
	if ambience.player == null:
		return
	var stream := ambience.STREAM as AudioStream
	check(stream is AudioStreamWAV, "ambience clip is not an imported WAV stream")
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		check(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD, "ambience loop mode is not forward")
		check(wav.loop_begin == 0, "ambience loop begins at %d" % wav.loop_begin)
		check(wav.loop_end == 88200, "ambience loop end is %d, expected 88200" % wav.loop_end)
		check(absf(wav.get_length() - 4.0) < 0.01, "ambience length %.3f" % wav.get_length())
	check(ambience.player.bus == "Ambience", "ambience player bus is %s" % ambience.player.bus)
	check(ambience.player.stream == stream, "ambience stream is not bound to the player")
	check(ambience.player.playing, "ambience loop is not playing")
	check(absf(ambience.player.volume_db - AMBIENCE.BASE_DB) < 0.01,
		"ambience base volume %.2f" % ambience.player.volume_db)
	var settings := AUDIO.load_values()
	for key: String in ["ambience_volume", "ambience_muted"]:
		check(settings.has(key), "audio settings missing %s" % key)
	check(float(settings.get("ambience_volume", -1.0)) >= 0.0 and float(settings.get("ambience_volume", 2.0)) <= 1.0,
		"ambience volume out of range: %s" % str(settings.get("ambience_volume")))
	var active := base_field()
	check(AMBIENCE.combat_active(active), "active field should duck ambience")
	var cleared := active.duplicate(true)
	cleared["Cleared"] = true
	check(not AMBIENCE.combat_active(cleared), "cleared field should not duck ambience")
	var dead := active.duplicate(true)
	dead["HP"] = 0
	check(not AMBIENCE.combat_active(dead), "dead player should not duck ambience")
	var pack_only := active.duplicate(true)
	pack_only["EnemyHP"] = 0
	pack_only["Field"]["Pack"] = [{"HP": 0}, {"HP": 150}, {"HP": 0}]
	check(AMBIENCE.combat_active(pack_only), "living hound should duck ambience")
	pack_only["Field"]["Pack"] = [{"HP": 0}, {"HP": 0}, {"HP": 0}]
	check(not AMBIENCE.combat_active(pack_only), "idle field should not duck ambience")
	check(not AMBIENCE.combat_active({}), "empty snapshot should not duck ambience")
	ambience.on_snapshot(active)
	ambience._advance(1.0)
	check(absf(ambience.player.volume_db - (AMBIENCE.BASE_DB + AMBIENCE.COMBAT_DB)) < 0.05,
		"combat duck volume %.2f" % ambience.player.volume_db)
	ambience.on_snapshot(cleared)
	ambience._advance(1.0)
	check(absf(ambience.player.volume_db - AMBIENCE.BASE_DB) < 0.05,
		"ambience did not recover after clear: %.2f" % ambience.player.volume_db)


func _check_music() -> void:
	check(AudioServer.get_bus_index("Music") >= 0, "Music bus was not created")
	check(music.player != null, "music player was not created")
	if music.player == null:
		return
	var stream := music.STREAM as AudioStream
	check(stream is AudioStreamWAV, "music clip is not an imported WAV stream")
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		check(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD, "music loop mode is not forward")
		check(wav.loop_begin == 0, "music loop begins at %d" % wav.loop_begin)
		check(wav.loop_end == 176400, "music loop end is %d, expected 176400" % wav.loop_end)
		check(absf(wav.get_length() - 8.0) < 0.01, "music length %.3f" % wav.get_length())
	check(music.player.bus == "Music", "music player bus is %s" % music.player.bus)
	check(music.player.stream == stream, "music stream is not bound to the player")
	check(music.player.playing, "music loop is not playing")
	check(absf(music.player.volume_db - MUSIC.BASE_DB) < 0.01,
		"music base volume %.2f" % music.player.volume_db)
	var settings := AUDIO.load_values()
	for key: String in ["music_volume", "music_muted"]:
		check(settings.has(key), "audio settings missing %s" % key)
	check(float(settings.get("music_volume", -1.0)) >= 0.0 and float(settings.get("music_volume", 2.0)) <= 1.0,
		"music volume out of range: %s" % str(settings.get("music_volume")))
	var expected_cues := ["warning", "slam", "death", "loot", "clear", "levelup", "pickup",
		"boss_meteor", "boss_ring"]
	check(SFX.KEY_CUES.size() == expected_cues.size(), "unexpected key cue count %d" % SFX.KEY_CUES.size())
	for clip: String in expected_cues:
		check(SFX.KEY_CUES.has(clip), "missing music duck cue %s" % clip)
	sfx.key_cue.connect(music.on_cue)
	music._duck_hold = 0.0
	music._offset_db = 0.0
	music.player.volume_db = MUSIC.BASE_DB
	sfx.play("swing")
	check(absf(music._duck_hold) < 0.001, "non-key clip ducked the music")
	sfx.play("warning")
	check(absf(music._duck_hold - MUSIC.DUCK_HOLD) < 0.001,
		"key cue did not request a music duck: %.2f" % music._duck_hold)
	music._advance(0.3)
	check(absf(music.player.volume_db - (MUSIC.BASE_DB + MUSIC.DUCK_DB)) < 0.05,
		"music duck volume %.2f" % music.player.volume_db)
	music._advance(0.2)
	music._advance(0.1)
	check(absf(music.player.volume_db - MUSIC.BASE_DB) < 0.05,
		"music did not recover after duck: %.2f" % music.player.volume_db)
	music._duck_hold = 0.0
	sfx.play("boss_meteor")
	check(absf(music._duck_hold - MUSIC.DUCK_HOLD) < 0.001,
		"boss warning cue did not request a music duck: %.2f" % music._duck_hold)


func _check_ui_clips() -> void:
	check(AudioServer.get_bus_index("UI") >= 0, "UI bus was not created")
	check(UI_SFX.STREAMS.size() == 3, "expected 3 UI clips, got %d" % UI_SFX.STREAMS.size())
	var settings := AUDIO.load_values()
	for key: String in ["sfx_volume", "sfx_muted", "ui_volume", "ui_muted"]:
		check(settings.has(key), "audio settings missing %s" % key)
	check(float(settings.get("ui_volume", -1.0)) >= 0.0 and float(settings.get("ui_volume", 2.0)) <= 1.0,
		"UI volume out of range: %s" % str(settings.get("ui_volume")))
	for clip: String in UI_SFX.STREAMS:
		var stream := UI_SFX.STREAMS[clip] as AudioStream
		check(stream is AudioStreamWAV, "ui %s is not an imported WAV stream" % clip)
		if stream != null:
			check(stream.get_length() > 0.02, "ui %s has implausible length %.3f" % [clip, stream.get_length()])
		ui_sfx.clear_history()
		check(ui_sfx.play(clip), "play_ui(%s) failed" % clip)
		check(ui_sfx.history == [clip], "ui history after play(%s) is %s" % [clip, str(ui_sfx.history)])
		var pool: Array = ui_sfx._voices.get(clip, [])
		check(pool.size() == UI_SFX.VOICES, "ui %s pool size %d" % [clip, pool.size()])
		for voice: Variant in pool:
			var player := voice as AudioStreamPlayer
			check(player != null and player.bus == "UI" and player.stream == stream,
				"ui %s voice is not bound to the UI bus stream" % clip)
		var first := pool[0] as AudioStreamPlayer
		if first != null:
			check(first.playing, "ui %s did not start playing" % clip)
	ui_sfx.clear_history()
	for index in UI_SFX.HISTORY_LIMIT + 4:
		ui_sfx.play("tap")
	check(ui_sfx.history.size() == UI_SFX.HISTORY_LIMIT,
		"ui history was not bounded to %d" % UI_SFX.HISTORY_LIMIT)


# AudioServer releases playback objects on mix frames, so stop first, give the
# dummy driver frames to drain, then release the streams before freeing the node.
func _stop_voices() -> void:
	for clip: String in SFX.STREAMS:
		for voice: Variant in sfx._voices.get(clip, []):
			var player := voice as AudioStreamPlayer
			if player != null:
				player.stop()
	for clip: String in FOOTSTEPS.STREAMS:
		for voice: Variant in footsteps._voices.get(clip, []):
			var player := voice as AudioStreamPlayer
			if player != null:
				player.stop()
	for clip: String in UI_SFX.STREAMS:
		for voice: Variant in ui_sfx._voices.get(clip, []):
			var player := voice as AudioStreamPlayer
			if player != null:
				player.stop()
	if ambience != null and ambience.player != null:
		ambience.player.stop()
	if music != null and music.player != null:
		music.player.stop()


func _release_voices() -> void:
	for clip: String in SFX.STREAMS:
		for voice: Variant in sfx._voices.get(clip, []):
			var player := voice as AudioStreamPlayer
			if player != null:
				player.stream = null
	for clip: String in FOOTSTEPS.STREAMS:
		for voice: Variant in footsteps._voices.get(clip, []):
			var player := voice as AudioStreamPlayer
			if player != null:
				player.stream = null
	for clip: String in UI_SFX.STREAMS:
		for voice: Variant in ui_sfx._voices.get(clip, []):
			var player := voice as AudioStreamPlayer
			if player != null:
				player.stream = null
	if ambience != null and ambience.player != null:
		ambience.player.stream = null
	if music != null and music.player != null:
		music.player.stream = null
	root.remove_child(sfx)
	sfx.free()
	sfx = null
	root.remove_child(ui_sfx)
	ui_sfx.free()
	ui_sfx = null
	if ambience != null:
		root.remove_child(ambience)
		ambience.free()
		ambience = null
	if music != null:
		root.remove_child(music)
		music.free()
		music = null
	if footsteps != null:
		root.remove_child(footsteps)
		footsteps.free()
		footsteps = null


func _check_events() -> void:
	var base := base_field()
	expect_sounds("first snapshot", {}, base, [])
	expect_sounds("unchanged", base, base.duplicate(true), [])

	var hurt := base.duplicate(true)
	hurt["HP"] = 113
	expect_sounds("hurt", base, hurt, ["hurt"])

	var dying := base.duplicate(true)
	dying["HP"] = 70
	var low := dying.duplicate(true)
	low["HP"] = 57
	expect_sounds("low-life crossing", dying, low, ["hurt", "low_life"])
	var staying_low := low.duplicate(true)
	staying_low["HP"] = 50
	expect_sounds("staying low does not repeat warning", low, staying_low, ["hurt"])
	var dead := low.duplicate(true)
	dead["HP"] = 0
	expect_sounds("death replaces hurt", low, dead, ["death"])

	var heal := hurt.duplicate(true)
	heal["Field"]["Healed"] = 50
	heal["HP"] = 120
	expect_sounds("heal", hurt, heal, ["heal"])

	var cast := base.duplicate(true)
	cast["Field"]["Casts"] = 1
	cast["Field"]["Pack"][0]["HP"] = 0
	expect_sounds("fire with hound damage", base, cast, ["fire", "hit"])

	var swing := base.duplicate(true)
	swing["Swing"] = 18
	expect_sounds("swing start", base, swing, ["swing"])
	var swinging := swing.duplicate(true)
	swinging["Swing"] = 17
	expect_sounds("swing continue", swing, swinging, [])

	var warned := base.duplicate(true)
	warned["Warning"] = 16
	expect_sounds("telegraph start", base, warned, ["warning"])
	var slammed := warned.duplicate(true)
	slammed["Warning"] = 0
	expect_sounds("telegraph slam", warned, slammed, ["slam"])
	var dodged := warned.duplicate(true)
	dodged["Warning"] = 0
	dodged["Result"] = "dodge"
	expect_sounds("telegraph dodge", warned, dodged, ["slam", "dodge"])
	var missed := base.duplicate(true)
	missed["Result"] = "miss"
	expect_sounds("miss has no extra clip", base, missed, [])
	var denied := base.duplicate(true)
	denied["Result"] = "denied"
	expect_sounds("authoritative denial", base, denied, ["deny"])
	var denied_again := denied.duplicate(true)
	expect_sounds("persisted denial result does not repeat", denied, denied_again, [])
	var far := base.duplicate(true)
	far["Result"] = "far"
	expect_sounds("out-of-range denial", base, far, ["deny"])
	var interrupted := warned.duplicate(true)
	interrupted["Warning"] = 0
	interrupted["EnemyHP"] = 0
	expect_sounds("telegraph interrupted by kill", warned, interrupted, ["hit"])

	var leveled := base.duplicate(true)
	leveled["Field"]["Level"] = 2
	expect_sounds("level up", base, leveled, ["levelup"])

	var looted := base.duplicate(true)
	looted["Loot"] = true
	expect_sounds("loot drop", base, looted, ["loot"])
	var picked := looted.duplicate(true)
	picked["Loot"] = false
	picked["JustEquipped"] = true
	picked["Cleared"] = true
	expect_sounds("pickup and clear", looted, picked, ["pickup", "clear"])

	var respawn := base.duplicate(true)
	respawn["Field"]["Pack"] = [{"HP": 150}, {"HP": 150}, {"HP": 150}]
	var dead_pack := base.duplicate(true)
	dead_pack["Field"]["Pack"] = [{"HP": 0}, {"HP": 0}, {"HP": 0}]
	expect_sounds("wave respawn is not damage", dead_pack, respawn, [])

	var elite := base_elite()
	expect_sounds("elite first snapshot", {}, elite, [])
	var elite_hit := elite.duplicate(true)
	elite_hit["EnemyHP"] = 180
	elite_hit["Swing"] = 0
	expect_sounds("elite hit", elite, elite_hit, ["hit"])
	var elite_hurt := elite.duplicate(true)
	elite_hurt["HP"] = 80
	elite_hurt["Warning"] = 16
	expect_sounds("elite hurt with warning", elite, elite_hurt, ["hurt", "warning"])

	var class_base := base.duplicate(true)
	class_base["Field"]["Job"] = {"ID": "warrior"}
	var warrior_cast := class_base.duplicate(true)
	warrior_cast["Field"]["Casts"] = 1
	expect_sounds("warrior skill cast", class_base, warrior_cast, ["skill_warrior"])
	var mage_base := class_base.duplicate(true)
	mage_base["Field"]["Job"] = {"ID": "mage"}
	var mage_cast := mage_base.duplicate(true)
	mage_cast["Field"]["Casts"] = 1
	expect_sounds("mage skill cast", mage_base, mage_cast, ["skill_mage"])
	var taoist_base := class_base.duplicate(true)
	taoist_base["Field"]["Job"] = {"ID": "taoist"}
	var taoist_cast := taoist_base.duplicate(true)
	taoist_cast["Field"]["Casts"] = 1
	taoist_cast["Field"]["Healed"] = 42
	expect_sounds("taoist skill cast replaces generic heal", taoist_base, taoist_cast, ["skill_taoist"])
	var taoist_potion := taoist_base.duplicate(true)
	taoist_potion["Field"]["Healed"] = 42
	expect_sounds("taoist potion heal keeps heal clip", taoist_base, taoist_potion, ["heal"])

	var duo_base := base.duplicate(true)
	duo_base["Mate"] = {"Field": {"Level": 1, "Casts": 0, "Healed": 0,
		"Job": {"ID": "mage"}, "Pack": [{"HP": 150}, {"HP": 150}, {"HP": 150}]}}
	var mate_cast := duo_base.duplicate(true)
	mate_cast["Mate"]["Field"]["Casts"] = 1
	expect_sounds("mate class cast", duo_base, mate_cast, ["skill_mage"])
	check(absf(sfx._last_volume_db - (float(SFX.VOLUME_DB["skill_mage"]) - 4.0)) < 0.01,
		"mate class cast volume %.2f" % sfx._last_volume_db)
	var mate_plain := base.duplicate(true)
	mate_plain["Mate"] = {"Field": {"Level": 1, "Casts": 0, "Healed": 0}}
	var mate_plain_cast := mate_plain.duplicate(true)
	mate_plain_cast["Mate"]["Field"]["Casts"] = 1
	expect_sounds("mate non-class cast", mate_plain, mate_plain_cast, ["fire"])
	check(absf(sfx._last_volume_db - (float(SFX.VOLUME_DB["fire"]) - 4.0)) < 0.01,
		"mate fire volume %.2f" % sfx._last_volume_db)

	var boss_meteor_base := base_elite()
	boss_meteor_base["Foe"] = {"Boss": true, "Phase": 1, "Skill": "meteor", "Total": 20}
	var boss_meteor := boss_meteor_base.duplicate(true)
	boss_meteor["Warning"] = 15
	expect_sounds("boss meteor warning", boss_meteor_base, boss_meteor, ["boss_meteor"])
	var boss_meteor_end := boss_meteor.duplicate(true)
	boss_meteor_end["Warning"] = 0
	expect_sounds("boss warning resolves to slam", boss_meteor, boss_meteor_end, ["slam"])
	var boss_ring_base := base_elite()
	boss_ring_base["Foe"] = {"Boss": true, "Phase": 2, "Skill": "ring", "Total": 22}
	var boss_ring := boss_ring_base.duplicate(true)
	boss_ring["Warning"] = 15
	expect_sounds("boss fire ring warning", boss_ring_base, boss_ring, ["boss_ring"])
	var boss_slam_base := base_elite()
	boss_slam_base["Foe"] = {"Boss": true, "Phase": 1, "Skill": "slam", "Total": 16}
	var boss_slam := boss_slam_base.duplicate(true)
	boss_slam["Warning"] = 15
	expect_sounds("boss slam keeps warning cue", boss_slam_base, boss_slam, ["warning"])
	var elite_meteor_base := base_elite()
	elite_meteor_base["Foe"] = {"Boss": false, "Skill": "meteor"}
	var elite_meteor := elite_meteor_base.duplicate(true)
	elite_meteor["Warning"] = 15
	expect_sounds("non-boss keeps warning cue", elite_meteor_base, elite_meteor, ["warning"])

	var next_round := base.duplicate(true)
	next_round["Round"] = 2
	next_round["HP"] = 40
	next_round["Cleared"] = true
	next_round["Loot"] = true
	expect_sounds("round reset is silent", base, next_round, [])
