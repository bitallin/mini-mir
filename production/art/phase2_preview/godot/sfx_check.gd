extends SceneTree

const SFX := preload("res://sfx.gd")

var failures: Array[String] = []
var sfx: SFX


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
	await process_frame
	_check_clips()
	_check_events()
	_stop_voices()
	for frame in 5:
		await process_frame
	OS.delay_msec(100)
	_release_voices()
	for frame in 5:
		await process_frame
	OS.delay_msec(100)
	if failures.is_empty():
		print("PASS sfx: %d clips on SFX bus, snapshot event diff and voice rotation" % SFX.STREAMS.size())
		quit(0)
	else:
		push_error("SFX check failed: " + str(failures))
		quit(1)


func _check_clips() -> void:
	check(AudioServer.get_bus_index("SFX") >= 0, "SFX bus was not created")
	check(SFX.STREAMS.size() == 14, "expected 14 clips, got %d" % SFX.STREAMS.size())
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


# AudioServer releases playback objects on mix frames, so stop first, give the
# dummy driver frames to drain, then release the streams before freeing the node.
func _stop_voices() -> void:
	for clip: String in SFX.STREAMS:
		for voice: Variant in sfx._voices.get(clip, []):
			var player := voice as AudioStreamPlayer
			if player != null:
				player.stop()


func _release_voices() -> void:
	for clip: String in SFX.STREAMS:
		for voice: Variant in sfx._voices.get(clip, []):
			var player := voice as AudioStreamPlayer
			if player != null:
				player.stream = null
	root.remove_child(sfx)
	sfx.free()
	sfx = null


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

	var next_round := base.duplicate(true)
	next_round["Round"] = 2
	next_round["HP"] = 40
	next_round["Cleared"] = true
	next_round["Loot"] = true
	expect_sounds("round reset is silent", base, next_round, [])
