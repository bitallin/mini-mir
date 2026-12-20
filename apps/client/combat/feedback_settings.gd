extends RefCounted

# Persisted accessibility preferences shared by the trial HUD and tests.
# Tests can point MINI_LEGEND_FEEDBACK_CONFIG at a disposable file.
const DEFAULT_PATH := "user://feedback.cfg"
const SECTION := "feedback"
const REDUCE_FLASH_KEY := "reduce_flash"
const SCREEN_SHAKE_KEY := "screen_shake"
const DEFAULT_REDUCE_FLASH := false
const DEFAULT_SCREEN_SHAKE := true


static func config_path() -> String:
	var override := OS.get_environment("MINI_LEGEND_FEEDBACK_CONFIG")
	return override if not override.is_empty() else DEFAULT_PATH


static func load_values() -> Dictionary:
	var reduce_flash := DEFAULT_REDUCE_FLASH
	var screen_shake := DEFAULT_SCREEN_SHAKE
	var config := ConfigFile.new()
	if config.load(config_path()) == OK:
		var flash_flag: Variant = config.get_value(SECTION, REDUCE_FLASH_KEY, DEFAULT_REDUCE_FLASH)
		if flash_flag is bool:
			reduce_flash = flash_flag
		var shake_flag: Variant = config.get_value(SECTION, SCREEN_SHAKE_KEY, DEFAULT_SCREEN_SHAKE)
		if shake_flag is bool:
			screen_shake = shake_flag
	return {"reduce_flash": reduce_flash, "screen_shake": screen_shake}


static func save_values(reduce_flash: bool, screen_shake: bool) -> bool:
	var config := ConfigFile.new()
	config.set_value(SECTION, REDUCE_FLASH_KEY, reduce_flash)
	config.set_value(SECTION, SCREEN_SHAKE_KEY, screen_shake)
	return config.save(config_path()) == OK
