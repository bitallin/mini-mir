extends RefCounted

# Persisted SFX preference shared by the trial HUD and sfx.gd. Tests can point
# MINI_LEGEND_AUDIO_CONFIG at a disposable file.
const DEFAULT_PATH := "user://audio.cfg"
const SECTION := "audio"
const VOLUME_KEY := "sfx_volume"
const MUTE_KEY := "sfx_muted"
const DEFAULT_VOLUME := 0.8
const STEP := 0.1


static func config_path() -> String:
	var override := OS.get_environment("MINI_LEGEND_AUDIO_CONFIG")
	return override if not override.is_empty() else DEFAULT_PATH


static func load_values() -> Dictionary:
	var volume := DEFAULT_VOLUME
	var muted := false
	var config := ConfigFile.new()
	if config.load(config_path()) == OK:
		var raw: Variant = config.get_value(SECTION, VOLUME_KEY, DEFAULT_VOLUME)
		if (raw is int or raw is float) and not is_nan(float(raw)) and not is_inf(float(raw)):
			volume = clampf(snappedf(float(raw), 0.05), 0.0, 1.0)
		var flag: Variant = config.get_value(SECTION, MUTE_KEY, false)
		if flag is bool:
			muted = flag
	return {"volume": volume, "muted": muted}


static func save_values(volume: float, muted: bool) -> bool:
	var config := ConfigFile.new()
	config.set_value(SECTION, VOLUME_KEY, clampf(snappedf(volume, 0.05), 0.0, 1.0))
	config.set_value(SECTION, MUTE_KEY, muted)
	return config.save(config_path()) == OK


static func apply_to_bus(volume: float, muted: bool, bus_name := "SFX") -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	AudioServer.set_bus_mute(index, muted or volume <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.001)))
