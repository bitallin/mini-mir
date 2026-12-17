extends "res://trial_check.gd"

const AUDIO = preload("res://audio_settings.gd")

var stage := 0
var start_tick := -1


func fail(message: String, state: Dictionary) -> void:
	push_error("%s: %s" % [message, state])
	get_tree().quit(1)


func tap(ui: Control, control: Control) -> void:
	var point: Vector2 = control.get_global_rect().get_center()
	touch(ui, 3, point, true)
	touch(ui, 3, point, false)


func expect_bus(volume: float, muted: bool, state: Dictionary, label: String) -> bool:
	var index := AudioServer.get_bus_index("SFX")
	if index < 0:
		fail("SFX bus missing at " + label, state)
		return false
	if AudioServer.is_bus_mute(index) != muted:
		fail("SFX mute %s expected %s at %s" % [str(AudioServer.is_bus_mute(index)), str(muted), label], state)
		return false
	var expected_db := linear_to_db(maxf(volume, 0.001))
	if absf(AudioServer.get_bus_volume_db(index) - expected_db) > 0.05:
		fail("SFX bus volume %.2f dB expected %.2f at %s" % [AudioServer.get_bus_volume_db(index), expected_db, label], state)
		return false
	return true


func expect_saved(volume: float, muted: bool, state: Dictionary, label: String) -> bool:
	var config := ConfigFile.new()
	if config.load(AUDIO.config_path()) != OK:
		fail("Settings file missing at %s: %s" % [label, AUDIO.config_path()], state)
		return false
	var saved_volume := float(config.get_value(AUDIO.SECTION, AUDIO.VOLUME_KEY, -1.0))
	var saved_muted := bool(config.get_value(AUDIO.SECTION, AUDIO.MUTE_KEY, not muted))
	if absf(saved_volume - volume) > 0.001 or saved_muted != muted:
		fail("Saved settings %.2f/%s expected %.2f/%s at %s" %
			[saved_volume, str(saved_muted), volume, str(muted), label], state)
		return false
	return true


func drive(trial: Node) -> void:
	var ui: Control = trial.ui
	var state: Dictionary = trial.state
	if start_tick < 0:
		start_tick = int(state.Tick)
	if int(state.Tick) - start_tick > 240:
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
			if not expect_bus(AUDIO.DEFAULT_VOLUME, false, state, "startup"):
				return
			tap(ui, gear)
			stage = 1
		1:
			if not ui._modal.visible or not ui._audio_panel.visible:
				fail("Gear did not open settings panel", state)
				return
			if ui._modal_title.text != "设置" or ui._audio_label.text != "音效 80%" or ui._audio_mute.text != "静音":
				fail("Unexpected settings initial state: %s / %s / %s" % [ui._modal_title.text, ui._audio_label.text, ui._audio_mute.text], state)
				return
			for control: Control in [ui._audio_minus, ui._audio_label, ui._audio_plus, ui._audio_mute]:
				if not ui._modal.get_global_rect().encloses(control.get_global_rect()):
					fail("Settings control outside modal: %s" % control.tooltip_text, state)
					return
			record("settings")
			tap(ui, ui._audio_minus)
			stage = 2
		2:
			if ui._audio_label.text != "音效 70%":
				fail("Minus did not lower SFX volume: %s" % ui._audio_label.text, state)
				return
			if not expect_bus(0.7, false, state, "minus") or not expect_saved(0.7, false, state, "minus"):
				return
			tap(ui, ui._audio_mute)
			stage = 3
		3:
			if ui._audio_label.text != "已静音" or ui._audio_mute.text != "取消静音":
				fail("Mute did not update labels: %s / %s" % [ui._audio_label.text, ui._audio_mute.text], state)
				return
			if not expect_bus(0.7, true, state, "mute") or not expect_saved(0.7, true, state, "mute"):
				return
			tap(ui, ui._audio_plus)
			stage = 4
		4:
			if ui._audio_label.text != "已静音":
				fail("Muted state changed while adjusting volume", state)
				return
			if not expect_bus(0.8, true, state, "muted plus") or not expect_saved(0.8, true, state, "muted plus"):
				return
			tap(ui, ui._audio_mute)
			stage = 5
		5:
			if ui._audio_label.text != "音效 80%" or ui._audio_mute.text != "静音":
				fail("Unmute did not restore labels: %s / %s" % [ui._audio_label.text, ui._audio_mute.text], state)
				return
			if not expect_bus(0.8, false, state, "unmute") or not expect_saved(0.8, false, state, "unmute"):
				return
			tap(ui, ui._close)
			stage = 6
		6:
			if ui._modal.visible or ui._audio_panel.visible:
				fail("Settings modal did not close", state)
				return
			if not ui._actions.visible:
				fail("Combat actions did not return after closing settings", state)
				return
			if not expect_bus(0.8, false, state, "closed"):
				return
			print("PASS audio settings: gear modal, SFX 80% -> 70%, mute/adjust volume, persistence and close")
			get_tree().quit()
