extends RefCounted

# Persisted UI, SFX, ambience and music audio preferences shared by the trial
# HUD, sfx.gd, ui_sfx.gd, ambience.gd and music.gd. Tests can point
# MINI_LEGEND_AUDIO_CONFIG at a disposable file.
const DEFAULT_PATH := "user://audio.cfg"
const SECTION := "audio"
const SFX_VOLUME_KEY := "sfx_volume"
const SFX_MUTE_KEY := "sfx_muted"
const UI_VOLUME_KEY := "ui_volume"
const UI_MUTE_KEY := "ui_muted"
const AMBIENCE_VOLUME_KEY := "ambience_volume"
const AMBIENCE_MUTE_KEY := "ambience_muted"
const MUSIC_VOLUME_KEY := "music_volume"
const MUSIC_MUTE_KEY := "music_muted"
const DEFAULT_VOLUME := 0.8
const DEFAULT_UI_VOLUME := 0.8
const DEFAULT_AMBIENCE_VOLUME := 0.8
const DEFAULT_MUSIC_VOLUME := 0.8
const STEP := 0.1


static func config_path() -> String:
	var override := OS.get_environment("MINI_LEGEND_AUDIO_CONFIG")
	return override if not override.is_empty() else DEFAULT_PATH


static func _volume(value: Variant, fallback: float) -> float:
	if (value is int or value is float) and not is_nan(float(value)) and not is_inf(float(value)):
		return clampf(snappedf(float(value), 0.05), 0.0, 1.0)
	return fallback


static func load_values() -> Dictionary:
	var values := {
		"sfx_volume": DEFAULT_VOLUME,
		"sfx_muted": false,
		"ui_volume": DEFAULT_UI_VOLUME,
		"ui_muted": false,
		"ambience_volume": DEFAULT_AMBIENCE_VOLUME,
		"ambience_muted": false,
		"music_volume": DEFAULT_MUSIC_VOLUME,
		"music_muted": false,
	}
	var config := ConfigFile.new()
	if config.load(config_path()) == OK:
		values["sfx_volume"] = _volume(config.get_value(SECTION, SFX_VOLUME_KEY, DEFAULT_VOLUME), DEFAULT_VOLUME)
		var sfx_flag: Variant = config.get_value(SECTION, SFX_MUTE_KEY, false)
		if sfx_flag is bool:
			values["sfx_muted"] = sfx_flag
		values["ui_volume"] = _volume(config.get_value(SECTION, UI_VOLUME_KEY, DEFAULT_UI_VOLUME), DEFAULT_UI_VOLUME)
		var ui_flag: Variant = config.get_value(SECTION, UI_MUTE_KEY, false)
		if ui_flag is bool:
			values["ui_muted"] = ui_flag
		values["ambience_volume"] = _volume(
			config.get_value(SECTION, AMBIENCE_VOLUME_KEY, DEFAULT_AMBIENCE_VOLUME), DEFAULT_AMBIENCE_VOLUME)
		var ambience_flag: Variant = config.get_value(SECTION, AMBIENCE_MUTE_KEY, false)
		if ambience_flag is bool:
			values["ambience_muted"] = ambience_flag
		values["music_volume"] = _volume(
			config.get_value(SECTION, MUSIC_VOLUME_KEY, DEFAULT_MUSIC_VOLUME), DEFAULT_MUSIC_VOLUME)
		var music_flag: Variant = config.get_value(SECTION, MUSIC_MUTE_KEY, false)
		if music_flag is bool:
			values["music_muted"] = music_flag
	return values


static func save_values(sfx_volume: float, sfx_muted: bool, ui_volume: float, ui_muted: bool,
		ambience_volume: float, ambience_muted: bool, music_volume: float, music_muted: bool) -> bool:
	var config := ConfigFile.new()
	config.set_value(SECTION, SFX_VOLUME_KEY, clampf(snappedf(sfx_volume, 0.05), 0.0, 1.0))
	config.set_value(SECTION, SFX_MUTE_KEY, sfx_muted)
	config.set_value(SECTION, UI_VOLUME_KEY, clampf(snappedf(ui_volume, 0.05), 0.0, 1.0))
	config.set_value(SECTION, UI_MUTE_KEY, ui_muted)
	config.set_value(SECTION, AMBIENCE_VOLUME_KEY, clampf(snappedf(ambience_volume, 0.05), 0.0, 1.0))
	config.set_value(SECTION, AMBIENCE_MUTE_KEY, ambience_muted)
	config.set_value(SECTION, MUSIC_VOLUME_KEY, clampf(snappedf(music_volume, 0.05), 0.0, 1.0))
	config.set_value(SECTION, MUSIC_MUTE_KEY, music_muted)
	return config.save(config_path()) == OK


static func ensure_bus(bus_name := "SFX") -> int:
	var index := AudioServer.get_bus_index(bus_name)
	if index >= 0:
		return index
	index = AudioServer.bus_count
	AudioServer.add_bus(index)
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, "Master")
	return index


static func apply_to_bus(volume: float, muted: bool, bus_name := "SFX") -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	AudioServer.set_bus_mute(index, muted or volume <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.001)))
