extends "res://trial_check.gd"

const AUDIO = preload("res://audio_settings.gd")
const FEEDBACK = preload("res://feedback_settings.gd")
const AMBIENCE = preload("res://ambience.gd")

var stage := 0
var start_tick := -1
var hold_start_ms := 0
var hold_expected := 0.0


func fail(message: String, state: Dictionary) -> void:
	push_error("%s: %s" % [message, state])
	get_tree().quit(1)


func tap(ui: Control, control: Control) -> void:
	var point: Vector2 = control.get_global_rect().get_center()
	touch(ui, 3, point, true)
	touch(ui, 3, point, false)


func press_key(ui: Control, keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		ui.get_viewport().push_input(event)


func expect_focus(ui: Control, target: Control, state: Dictionary, label: String) -> bool:
	var owner := ui.get_viewport().gui_get_focus_owner()
	if owner != target:
		fail("Focus %s expected %s at %s" % [str(owner), target.tooltip_text, label], state)
		return false
	return true


func expect_bus(volume: float, muted: bool, state: Dictionary, label: String, bus_name := "SFX") -> bool:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		fail("%s bus missing at %s" % [bus_name, label], state)
		return false
	if AudioServer.is_bus_mute(index) != muted:
		fail("%s mute %s expected %s at %s" % [bus_name, str(AudioServer.is_bus_mute(index)), str(muted), label], state)
		return false
	var expected_db := linear_to_db(maxf(volume, 0.001))
	if absf(AudioServer.get_bus_volume_db(index) - expected_db) > 0.05:
		fail("%s bus volume %.2f dB expected %.2f at %s" % [bus_name, AudioServer.get_bus_volume_db(index), expected_db, label], state)
		return false
	return true


func expect_saved(sfx_volume: float, sfx_muted: bool, ui_volume: float, ui_muted: bool,
		ambience_volume: float, ambience_muted: bool, music_volume: float, music_muted: bool,
		state: Dictionary, label: String) -> bool:
	var config := ConfigFile.new()
	if config.load(AUDIO.config_path()) != OK:
		fail("Settings file missing at %s: %s" % [label, AUDIO.config_path()], state)
		return false
	var values := [
		[AUDIO.SFX_VOLUME_KEY, float(config.get_value(AUDIO.SECTION, AUDIO.SFX_VOLUME_KEY, -1.0)), sfx_volume],
		[AUDIO.UI_VOLUME_KEY, float(config.get_value(AUDIO.SECTION, AUDIO.UI_VOLUME_KEY, -1.0)), ui_volume],
		[AUDIO.AMBIENCE_VOLUME_KEY, float(config.get_value(AUDIO.SECTION, AUDIO.AMBIENCE_VOLUME_KEY, -1.0)), ambience_volume],
		[AUDIO.MUSIC_VOLUME_KEY, float(config.get_value(AUDIO.SECTION, AUDIO.MUSIC_VOLUME_KEY, -1.0)), music_volume],
	]
	for entry: Array in values:
		if absf(float(entry[1]) - float(entry[2])) > 0.001:
			fail("Saved %s %.2f expected %.2f at %s" % [entry[0], entry[1], entry[2], label], state)
			return false
	var sfx_flag: Variant = config.get_value(AUDIO.SECTION, AUDIO.SFX_MUTE_KEY, not sfx_muted)
	var ui_flag: Variant = config.get_value(AUDIO.SECTION, AUDIO.UI_MUTE_KEY, not ui_muted)
	var ambience_flag: Variant = config.get_value(AUDIO.SECTION, AUDIO.AMBIENCE_MUTE_KEY, not ambience_muted)
	var music_flag: Variant = config.get_value(AUDIO.SECTION, AUDIO.MUSIC_MUTE_KEY, not music_muted)
	if not (sfx_flag is bool) or sfx_flag != sfx_muted or not (ui_flag is bool) or ui_flag != ui_muted \
			or not (ambience_flag is bool) or ambience_flag != ambience_muted \
			or not (music_flag is bool) or music_flag != music_muted:
		fail("Saved mute flags %s/%s/%s/%s expected %s/%s/%s/%s at %s" %
			[str(sfx_flag), str(ui_flag), str(ambience_flag), str(music_flag),
			str(sfx_muted), str(ui_muted), str(ambience_muted), str(music_muted), label], state)
		return false
	return true


func expect_feedback_saved(reduce_flash: bool, state: Dictionary, label: String, screen_shake := true) -> bool:
	var config := ConfigFile.new()
	if config.load(FEEDBACK.config_path()) != OK:
		fail("Feedback settings file missing at %s: %s" % [label, FEEDBACK.config_path()], state)
		return false
	var flag: Variant = config.get_value(FEEDBACK.SECTION, FEEDBACK.REDUCE_FLASH_KEY, not reduce_flash)
	if not (flag is bool) or flag != reduce_flash:
		fail("Saved reduce_flash %s expected %s at %s" % [str(flag), str(reduce_flash), label], state)
		return false
	var shake_flag: Variant = config.get_value(FEEDBACK.SECTION, FEEDBACK.SCREEN_SHAKE_KEY, not screen_shake)
	if not (shake_flag is bool) or shake_flag != screen_shake:
		fail("Saved screen_shake %s expected %s at %s" % [str(shake_flag), str(screen_shake), label], state)
		return false
	return true


func expect_shake(ui: Control, enabled: bool, state: Dictionary, label: String) -> bool:
	if ui._screen_shake != enabled:
		fail("Screen shake %s expected %s at %s" % [str(ui._screen_shake), str(enabled), label], state)
		return false
	return true


func expect_flash(ui: Control, enabled: bool, state: Dictionary, label: String) -> bool:
	var value := float(ui._vignette.get_shader_parameter("reduce_flash"))
	var expected := 1.0 if enabled else 0.0
	if absf(value - expected) > 0.01:
		fail("Reduce flash uniform %.2f expected %.2f at %s" % [value, expected, label], state)
		return false
	return true


func drive(trial: Node) -> void:
	var ui: Control = trial.ui
	var state: Dictionary = trial.state
	if start_tick < 0:
		start_tick = int(state.Tick)
	if int(state.Tick) - start_tick > 480:
		fail("Settings check timed out at stage %d" % stage, state)
		return
	match stage:
		0:
			var gear: Button = ui.shortcuts["gear"]
			if gear.disabled:
				fail("Settings shortcut is disabled in live HUD", state)
				return
			if ui._modal.visible or ui._audio_panel.visible:
				fail("Settings panel should start hidden", state)
				return
			if ui.ui_audio == null:
				fail("HUD UI audio node was not created", state)
				return
			if trial.ambience == null or trial.ambience.player == null or not trial.ambience.player.playing:
				fail("Ambience loop is not playing in live trial", state)
				return
			if trial.music == null or trial.music.player == null or not trial.music.player.playing:
				fail("Music loop is not playing in live trial", state)
				return
			var shop: Button = ui.shortcuts["shop"]
			if not shop.disabled:
				fail("Shop shortcut should be unavailable in live trial", state)
				return
			ui.ui_audio.clear_history()
			tap(ui, shop)
			if ui._modal.visible or ui.ui_audio.history != ["cancel"]:
				fail("Touching an unavailable control should play cancel only: modal=%s history=%s" %
					[str(ui._modal.visible), str(ui.ui_audio.history)], state)
				return
			ui.ui_audio.clear_history()
			if not expect_bus(AUDIO.DEFAULT_VOLUME, false, state, "startup") or \
					not expect_bus(AUDIO.DEFAULT_UI_VOLUME, false, state, "startup", "UI") or \
					not expect_bus(AUDIO.DEFAULT_AMBIENCE_VOLUME, false, state, "startup", "Ambience") or \
					not expect_bus(AUDIO.DEFAULT_MUSIC_VOLUME, false, state, "startup", "Music") or \
					not expect_flash(ui, false, state, "startup") or \
					not expect_shake(ui, true, state, "startup"):
				return
			tap(ui, gear)
			stage = 1
		1:
			if not ui._modal.visible or not ui._audio_panel.visible:
				fail("Gear did not open settings panel", state)
				return
			if ui._modal_title.text != "设置" or ui._audio_label.text != "音效 80%" or \
					ui._audio_mute.text != "静音" or ui._ui_label.text != "界面 80%" or ui._ui_mute.text != "静音" or \
					ui._ambience_label.text != "环境 80%" or ui._ambience_mute.text != "静音" or \
					ui._music_label.text != "音乐 80%" or ui._music_mute.text != "静音" or \
					ui._flash_toggle.text != "降低闪光：关闭" or ui._shake_toggle.text != "屏幕震动：开启":
				fail("Unexpected settings initial state: %s / %s / %s / %s / %s / %s / %s / %s / %s / %s / %s" %
					[ui._modal_title.text, ui._audio_label.text, ui._audio_mute.text, ui._ui_label.text, ui._ui_mute.text,
					ui._ambience_label.text, ui._ambience_mute.text, ui._music_label.text, ui._music_mute.text,
					ui._flash_toggle.text, ui._shake_toggle.text], state)
				return
			for control: Control in [ui._audio_minus, ui._audio_label, ui._audio_plus, ui._audio_mute,
					ui._ui_minus, ui._ui_label, ui._ui_plus, ui._ui_mute,
					ui._ambience_minus, ui._ambience_label, ui._ambience_plus, ui._ambience_mute,
					ui._music_minus, ui._music_label, ui._music_plus, ui._music_mute,
					ui._flash_toggle, ui._shake_toggle, ui._defaults, ui._close]:
				if not ui._modal.get_global_rect().encloses(control.get_global_rect()):
					fail("Settings control outside modal: %s" % control.tooltip_text, state)
					return
			if not ui.ui_audio.history.has("tap"):
				fail("Opening settings did not play a UI tap: %s" % str(ui.ui_audio.history), state)
				return
			tap(ui, ui._audio_minus)
			stage = 2
		2:
			if ui._audio_label.text != "音效 70%" or ui._ui_label.text != "界面 80%":
				fail("SFX minus did not lower only SFX volume: %s / %s" % [ui._audio_label.text, ui._ui_label.text], state)
				return
			if not expect_bus(0.7, false, state, "sfx minus") or \
					not expect_bus(0.8, false, state, "sfx minus", "UI") or \
					not expect_saved(0.7, false, 0.8, false, 0.8, false, 0.8, false, state, "sfx minus"):
				return
			tap(ui, ui._audio_mute)
			stage = 3
		3:
			if ui._audio_label.text != "已静音" or ui._audio_mute.text != "取消静音" or ui._ui_label.text != "界面 80%":
				fail("SFX mute did not update labels: %s / %s / %s" % [ui._audio_label.text, ui._audio_mute.text, ui._ui_label.text], state)
				return
			if not expect_bus(0.7, true, state, "sfx mute") or \
					not expect_bus(0.8, false, state, "sfx mute", "UI") or \
					not expect_saved(0.7, true, 0.8, false, 0.8, false, 0.8, false, state, "sfx mute"):
				return
			tap(ui, ui._audio_plus)
			stage = 4
		4:
			if ui._audio_label.text != "已静音":
				fail("SFX muted state changed while adjusting volume", state)
				return
			if not expect_bus(0.8, true, state, "sfx muted plus") or \
					not expect_saved(0.8, true, 0.8, false, 0.8, false, 0.8, false, state, "sfx muted plus"):
				return
			tap(ui, ui._audio_mute)
			stage = 5
		5:
			if ui._audio_label.text != "音效 80%" or ui._audio_mute.text != "静音":
				fail("SFX unmute did not restore labels: %s / %s" % [ui._audio_label.text, ui._audio_mute.text], state)
				return
			if not expect_bus(0.8, false, state, "sfx unmute") or \
					not expect_saved(0.8, false, 0.8, false, 0.8, false, 0.8, false, state, "sfx unmute"):
				return
			tap(ui, ui._ui_minus)
			stage = 6
		6:
			if ui._ui_label.text != "界面 70%" or ui._audio_label.text != "音效 80%":
				fail("UI minus did not lower only UI volume: %s / %s" % [ui._ui_label.text, ui._audio_label.text], state)
				return
			if not expect_bus(0.8, false, state, "ui minus") or \
					not expect_bus(0.7, false, state, "ui minus", "UI") or \
					not expect_saved(0.8, false, 0.7, false, 0.8, false, 0.8, false, state, "ui minus"):
				return
			record("settings")
			stage = 60
		60:
			# Let the capture finish before muting the UI row.
			tap(ui, ui._ui_mute)
			stage = 7
		7:
			if ui._ui_label.text != "已静音" or ui._ui_mute.text != "取消静音" or ui._audio_label.text != "音效 80%":
				fail("UI mute did not update labels: %s / %s / %s" % [ui._ui_label.text, ui._ui_mute.text, ui._audio_label.text], state)
				return
			if not expect_bus(0.8, false, state, "ui mute") or \
					not expect_bus(0.7, true, state, "ui mute", "UI") or \
					not expect_saved(0.8, false, 0.7, true, 0.8, false, 0.8, false, state, "ui mute"):
				return
			tap(ui, ui._ui_plus)
			stage = 8
		8:
			if ui._ui_label.text != "已静音":
				fail("UI muted state changed while adjusting volume", state)
				return
			if not expect_bus(0.8, true, state, "ui muted plus", "UI") or \
					not expect_saved(0.8, false, 0.8, true, 0.8, false, 0.8, false, state, "ui muted plus"):
				return
			tap(ui, ui._ui_mute)
			stage = 9
		9:
			if ui._ui_label.text != "界面 80%" or ui._ui_mute.text != "静音":
				fail("UI unmute did not restore labels: %s / %s" % [ui._ui_label.text, ui._ui_mute.text], state)
				return
			if not expect_bus(0.8, false, state, "ui unmute", "UI") or \
					not expect_saved(0.8, false, 0.8, false, 0.8, false, 0.8, false, state, "ui unmute"):
				return
			if ui.ui_audio.history.count("tap") < 8:
				fail("Expected UI taps for each control: %s" % str(ui.ui_audio.history), state)
				return
			if not trial.ambience.in_combat or trial.ambience.player.volume_db >= AMBIENCE.BASE_DB - 1.0:
				fail("Ambience did not duck during field combat: combat=%s db=%.2f" %
					[str(trial.ambience.in_combat), trial.ambience.player.volume_db], state)
				return
			tap(ui, ui._ambience_minus)
			stage = 20
		20:
			if ui._ambience_label.text != "环境 70%" or ui._audio_label.text != "音效 80%" or ui._ui_label.text != "界面 80%":
				fail("Ambience minus did not lower only ambience volume: %s / %s / %s" %
					[ui._ambience_label.text, ui._audio_label.text, ui._ui_label.text], state)
				return
			if not expect_bus(0.8, false, state, "ambience minus") or \
					not expect_bus(0.8, false, state, "ambience minus", "UI") or \
					not expect_bus(0.7, false, state, "ambience minus", "Ambience") or \
					not expect_saved(0.8, false, 0.8, false, 0.7, false, 0.8, false, state, "ambience minus"):
				return
			tap(ui, ui._ambience_mute)
			stage = 21
		21:
			if ui._ambience_label.text != "已静音" or ui._ambience_mute.text != "取消静音" or ui._audio_label.text != "音效 80%":
				fail("Ambience mute did not update labels: %s / %s / %s" %
					[ui._ambience_label.text, ui._ambience_mute.text, ui._audio_label.text], state)
				return
			if not expect_bus(0.7, true, state, "ambience mute", "Ambience") or \
					not expect_saved(0.8, false, 0.8, false, 0.7, true, 0.8, false, state, "ambience mute"):
				return
			tap(ui, ui._ambience_plus)
			stage = 22
		22:
			if ui._ambience_label.text != "已静音":
				fail("Ambience muted state changed while adjusting volume", state)
				return
			if not expect_bus(0.8, true, state, "ambience muted plus", "Ambience") or \
					not expect_saved(0.8, false, 0.8, false, 0.8, true, 0.8, false, state, "ambience muted plus"):
				return
			tap(ui, ui._ambience_mute)
			stage = 23
		23:
			if ui._ambience_label.text != "环境 80%" or ui._ambience_mute.text != "静音":
				fail("Ambience unmute did not restore labels: %s / %s" %
					[ui._ambience_label.text, ui._ambience_mute.text], state)
				return
			if not expect_bus(0.8, false, state, "ambience unmute", "Ambience") or \
					not expect_saved(0.8, false, 0.8, false, 0.8, false, 0.8, false, state, "ambience unmute"):
				return
			tap(ui, ui._music_minus)
			stage = 30
		30:
			if ui._music_label.text != "音乐 70%" or ui._ambience_label.text != "环境 80%" or \
					ui._audio_label.text != "音效 80%" or ui._ui_label.text != "界面 80%":
				fail("Music minus did not lower only music volume: %s / %s / %s / %s" %
					[ui._music_label.text, ui._ambience_label.text, ui._audio_label.text, ui._ui_label.text], state)
				return
			if not expect_bus(0.8, false, state, "music minus") or \
					not expect_bus(0.8, false, state, "music minus", "UI") or \
					not expect_bus(0.8, false, state, "music minus", "Ambience") or \
					not expect_bus(0.7, false, state, "music minus", "Music") or \
					not expect_saved(0.8, false, 0.8, false, 0.8, false, 0.7, false, state, "music minus"):
				return
			tap(ui, ui._music_mute)
			stage = 31
		31:
			if ui._music_label.text != "已静音" or ui._music_mute.text != "取消静音" or ui._ambience_label.text != "环境 80%":
				fail("Music mute did not update labels: %s / %s / %s" %
					[ui._music_label.text, ui._music_mute.text, ui._ambience_label.text], state)
				return
			if not expect_bus(0.7, true, state, "music mute", "Music") or \
					not expect_saved(0.8, false, 0.8, false, 0.8, false, 0.7, true, state, "music mute"):
				return
			tap(ui, ui._music_plus)
			stage = 32
		32:
			if ui._music_label.text != "已静音":
				fail("Music muted state changed while adjusting volume", state)
				return
			if not expect_bus(0.8, true, state, "music muted plus", "Music") or \
					not expect_saved(0.8, false, 0.8, false, 0.8, false, 0.8, true, state, "music muted plus"):
				return
			tap(ui, ui._music_mute)
			stage = 33
		33:
			if ui._music_label.text != "音乐 80%" or ui._music_mute.text != "静音":
				fail("Music unmute did not restore labels: %s / %s" %
					[ui._music_label.text, ui._music_mute.text], state)
				return
			if not expect_bus(0.8, false, state, "music unmute", "Music") or \
					not expect_saved(0.8, false, 0.8, false, 0.8, false, 0.8, false, state, "music unmute"):
				return
			if ui._flash_toggle.text != "降低闪光：关闭" or not expect_flash(ui, false, state, "flash initial"):
				return
			if not expect_focus(ui, ui._audio_minus, state, "opened settings"):
				return
			tap(ui, ui._flash_toggle)
			stage = 91
		91:
			if ui._flash_toggle.text != "降低闪光：开启":
				fail("Reduced flash toggle did not turn on: %s" % ui._flash_toggle.text, state)
				return
			if not expect_flash(ui, true, state, "flash on") or \
					not expect_feedback_saved(true, state, "flash on"):
				return
			tap(ui, ui._flash_toggle)
			stage = 92
		92:
			if ui._flash_toggle.text != "降低闪光：关闭":
				fail("Reduced flash toggle did not turn off: %s" % ui._flash_toggle.text, state)
				return
			if not expect_flash(ui, false, state, "flash off") or \
					not expect_feedback_saved(false, state, "flash off"):
				return
			if not expect_focus(ui, ui._audio_minus, state, "before keys"):
				return
			hold_start_ms = Time.get_ticks_msec()
			touch(ui, 3, ui._ui_minus.get_global_rect().get_center(), true)
			stage = 107
		107:
			if Time.get_ticks_msec() - hold_start_ms < 900:
				return
			hold_expected = ui._ui_volume
			if hold_expected > 0.601 or hold_expected < 0.199:
				fail("Volume hold repeat moved UI volume to %.2f, expected several steps" % hold_expected, state)
				return
			touch(ui, 3, ui._ui_minus.get_global_rect().get_center(), false)
			stage = 108
		108:
			if absf(ui._ui_volume - hold_expected) > 0.001:
				fail("Volume hold release added an extra step: %.2f vs %.2f" % [ui._ui_volume, hold_expected], state)
				return
			if ui._ui_label.text != "界面 %d%%" % roundi(hold_expected * 100):
				fail("Volume hold label mismatch: %s" % ui._ui_label.text, state)
				return
			if not ui._repeat_timer.is_stopped() or ui._repeat_control != null:
				fail("Volume repeat timer did not stop on release", state)
				return
			if not expect_bus(0.8, false, state, "hold") or \
					not expect_bus(hold_expected, false, state, "hold", "UI") or \
					not expect_saved(0.8, false, hold_expected, false, 0.8, false, 0.8, false, state, "hold"):
				return
			var restore_guard := 0
			while ui._ui_volume < 0.799:
				tap(ui, ui._ui_plus)
				restore_guard += 1
				if restore_guard > 10:
					fail("Could not restore UI volume after hold", state)
					return
			if ui._ui_label.text != "界面 80%" or \
					not expect_bus(0.8, false, state, "after hold") or \
					not expect_bus(0.8, false, state, "after hold", "UI") or \
					not expect_saved(0.8, false, 0.8, false, 0.8, false, 0.8, false, state, "after hold"):
				return
			press_key(ui, KEY_RIGHT)
			stage = 93
		93:
			if not expect_focus(ui, ui._audio_plus, state, "right to audio plus"):
				return
			press_key(ui, KEY_DOWN)
			stage = 94
		94:
			if not expect_focus(ui, ui._ui_plus, state, "down to ui plus"):
				return
			press_key(ui, KEY_DOWN)
			stage = 118
		118:
			if not expect_focus(ui, ui._ambience_plus, state, "down to ambience plus"):
				return
			press_key(ui, KEY_DOWN)
			stage = 122
		122:
			if not expect_focus(ui, ui._music_plus, state, "down to music plus"):
				return
			press_key(ui, KEY_DOWN)
			stage = 95
		95:
			if not expect_focus(ui, ui._flash_toggle, state, "down to reduced flash"):
				return
			press_key(ui, KEY_SPACE)
			stage = 96
		96:
			if ui._flash_toggle.text != "降低闪光：开启":
				fail("Keyboard activation did not turn on reduced flash: %s" % ui._flash_toggle.text, state)
				return
			if not expect_flash(ui, true, state, "key flash on") or \
					not expect_feedback_saved(true, state, "key flash on") or \
					not expect_focus(ui, ui._flash_toggle, state, "after space"):
				return
			press_key(ui, KEY_SPACE)
			stage = 97
		97:
			if ui._flash_toggle.text != "降低闪光：关闭":
				fail("Keyboard activation did not turn off reduced flash: %s" % ui._flash_toggle.text, state)
				return
			if not expect_flash(ui, false, state, "key flash off") or \
					not expect_feedback_saved(false, state, "key flash off"):
				return
			press_key(ui, KEY_DOWN)
			stage = 98
		98:
			if not expect_focus(ui, ui._shake_toggle, state, "down to screen shake"):
				return
			press_key(ui, KEY_SPACE)
			stage = 99
		99:
			if ui._shake_toggle.text != "屏幕震动：关闭":
				fail("Keyboard activation did not turn off screen shake: %s" % ui._shake_toggle.text, state)
				return
			if not expect_shake(ui, false, state, "key shake off") or \
					not expect_feedback_saved(false, state, "key shake off", false):
				return
			press_key(ui, KEY_SPACE)
			stage = 100
		100:
			if ui._shake_toggle.text != "屏幕震动：开启":
				fail("Keyboard activation did not turn on screen shake: %s" % ui._shake_toggle.text, state)
				return
			if not expect_shake(ui, true, state, "key shake on") or \
					not expect_feedback_saved(false, state, "key shake on", true):
				return
			press_key(ui, KEY_UP)
			stage = 101
		101:
			if not expect_focus(ui, ui._flash_toggle, state, "up to reduced flash"):
				return
			press_key(ui, KEY_UP)
			stage = 120
		120:
			if not expect_focus(ui, ui._music_plus, state, "up to music plus"):
				return
			press_key(ui, KEY_UP)
			stage = 123
		123:
			if not expect_focus(ui, ui._ambience_plus, state, "up to ambience plus"):
				return
			press_key(ui, KEY_UP)
			stage = 102
		102:
			if not expect_focus(ui, ui._ui_plus, state, "up to ui plus"):
				return
			press_key(ui, KEY_LEFT)
			stage = 103
		103:
			if not expect_focus(ui, ui._ui_minus, state, "left to ui minus"):
				return
			press_key(ui, KEY_LEFT)
			stage = 104
		104:
			if not expect_focus(ui, ui._ui_mute, state, "row wrap to ui mute"):
				return
			press_key(ui, KEY_DOWN)
			stage = 121
		121:
			if not expect_focus(ui, ui._ambience_mute, state, "ui mute down to ambience mute"):
				return
			press_key(ui, KEY_DOWN)
			stage = 124
		124:
			if not expect_focus(ui, ui._music_mute, state, "ambience mute down to music mute"):
				return
			press_key(ui, KEY_DOWN)
			stage = 113
		113:
			if not expect_focus(ui, ui._flash_toggle, state, "music mute down to flash"):
				return
			press_key(ui, KEY_DOWN)
			stage = 114
		114:
			if not expect_focus(ui, ui._shake_toggle, state, "down to screen shake"):
				return
			press_key(ui, KEY_DOWN)
			stage = 115
		115:
			if not expect_focus(ui, ui._defaults, state, "down to reset defaults"):
				return
			press_key(ui, KEY_RIGHT)
			stage = 116
		116:
			if not expect_focus(ui, ui._close, state, "right to close"):
				return
			press_key(ui, KEY_ESCAPE)
			stage = 105
		105:
			if ui._modal.visible or ui._audio_panel.visible:
				fail("ui_cancel did not close settings modal", state)
				return
			if not ui._actions.visible:
				fail("Combat actions did not return after ui_cancel", state)
				return
			var gear: Button = ui.shortcuts["gear"]
			if not expect_bus(0.8, false, state, "ui cancel") or \
					not expect_bus(0.8, false, state, "ui cancel", "UI") or \
					not expect_bus(0.8, false, state, "ui cancel", "Ambience") or \
					not expect_bus(0.8, false, state, "ui cancel", "Music") or \
					not expect_flash(ui, false, state, "ui cancel") or \
					not expect_shake(ui, true, state, "ui cancel") or \
					not expect_feedback_saved(false, state, "ui cancel") or \
					not expect_focus(ui, gear, state, "focus restored"):
				return
			if not ui.ui_audio.history.has("cancel"):
				fail("ui_cancel did not play a UI cancel: %s" % str(ui.ui_audio.history), state)
				return
			tap(ui, gear)
			stage = 106
		106:
			if not ui._modal.visible or not ui._audio_panel.visible:
				fail("Gear did not reopen settings after ui_cancel", state)
				return
			if ui._audio_label.text != "音效 80%" or ui._ui_label.text != "界面 80%" or \
					ui._ambience_label.text != "环境 80%" or ui._ambience_mute.text != "静音" or \
					ui._music_label.text != "音乐 80%" or ui._music_mute.text != "静音" or \
					ui._flash_toggle.text != "降低闪光：关闭" or ui._shake_toggle.text != "屏幕震动：开启" or \
					not expect_focus(ui, ui._audio_minus, state, "reopened"):
				return
			tap(ui, ui._audio_minus)
			tap(ui, ui._ui_minus)
			tap(ui, ui._ambience_minus)
			tap(ui, ui._music_minus)
			tap(ui, ui._audio_mute)
			tap(ui, ui._ambience_mute)
			tap(ui, ui._music_mute)
			tap(ui, ui._flash_toggle)
			tap(ui, ui._shake_toggle)
			stage = 109
		109:
			if ui._audio_label.text != "已静音" or ui._audio_mute.text != "取消静音" or \
					ui._ui_label.text != "界面 70%" or ui._ambience_label.text != "已静音" or \
					ui._ambience_mute.text != "取消静音" or ui._music_label.text != "已静音" or \
					ui._music_mute.text != "取消静音" or ui._flash_toggle.text != "降低闪光：开启" or \
					ui._shake_toggle.text != "屏幕震动：关闭":
				fail("Settings did not enter non-default state before reset: %s / %s / %s / %s / %s / %s / %s / %s / %s" %
					[ui._audio_label.text, ui._audio_mute.text, ui._ui_label.text, ui._ambience_label.text,
					ui._ambience_mute.text, ui._music_label.text, ui._music_mute.text, ui._flash_toggle.text,
					ui._shake_toggle.text], state)
				return
			if not expect_bus(0.7, true, state, "pre-reset") or \
					not expect_bus(0.7, false, state, "pre-reset", "UI") or \
					not expect_bus(0.7, true, state, "pre-reset", "Ambience") or \
					not expect_bus(0.7, true, state, "pre-reset", "Music") or \
					not expect_flash(ui, true, state, "pre-reset") or \
					not expect_shake(ui, false, state, "pre-reset") or \
					not expect_saved(0.7, true, 0.7, false, 0.7, true, 0.7, true, state, "pre-reset") or \
					not expect_feedback_saved(true, state, "pre-reset", false):
				return
			tap(ui, ui._defaults)
			stage = 110
		110:
			if ui._audio_label.text != "音效 80%" or ui._audio_mute.text != "静音" or \
					ui._ui_label.text != "界面 80%" or ui._ui_mute.text != "静音" or \
					ui._ambience_label.text != "环境 80%" or ui._ambience_mute.text != "静音" or \
					ui._music_label.text != "音乐 80%" or ui._music_mute.text != "静音" or \
					ui._flash_toggle.text != "降低闪光：关闭" or ui._shake_toggle.text != "屏幕震动：开启":
				fail("Reset defaults did not restore labels: %s / %s / %s / %s / %s / %s / %s / %s / %s / %s" %
					[ui._audio_label.text, ui._audio_mute.text, ui._ui_label.text, ui._ui_mute.text,
					ui._ambience_label.text, ui._ambience_mute.text, ui._music_label.text, ui._music_mute.text,
					ui._flash_toggle.text, ui._shake_toggle.text], state)
				return
			if not expect_bus(0.8, false, state, "reset") or \
					not expect_bus(0.8, false, state, "reset", "UI") or \
					not expect_bus(0.8, false, state, "reset", "Ambience") or \
					not expect_bus(0.8, false, state, "reset", "Music") or \
					not expect_flash(ui, false, state, "reset") or \
					not expect_shake(ui, true, state, "reset") or \
					not expect_saved(0.8, false, 0.8, false, 0.8, false, 0.8, false, state, "reset") or \
					not expect_feedback_saved(false, state, "reset", true):
				return
			tap(ui, ui._close)
			stage = 10
		10:
			if ui._modal.visible or ui._audio_panel.visible:
				fail("Settings modal did not close", state)
				return
			if not ui._actions.visible:
				fail("Combat actions did not return after closing settings", state)
				return
			if not expect_bus(0.8, false, state, "closed") or \
					not expect_bus(0.8, false, state, "closed", "UI") or \
					not expect_bus(0.8, false, state, "closed", "Ambience") or \
					not expect_bus(0.8, false, state, "closed", "Music") or \
					not expect_flash(ui, false, state, "closed") or \
					not expect_shake(ui, true, state, "closed") or \
					not expect_feedback_saved(false, state, "closed"):
				return
			if not ui.ui_audio.history.has("cancel"):
				fail("Closing settings did not play a UI cancel: %s" % str(ui.ui_audio.history), state)
				return
			print("PASS audio settings: gear modal, SFX/UI/Ambience/Music 80% -> 70%, reduced flash, persistence and close")
			get_tree().quit()
