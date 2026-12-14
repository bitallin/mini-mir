extends RefCounted

# Instantiate the actual playable layers under the same viewport. A second
# layout can be internally consistent and still drift away from the reference.
const PLAYABLE := [
	preload("res://combat_bindings.gd"),
	preload("res://bag_panel.gd"),
	preload("res://class_panel.gd")
]


static func check(reference: Control) -> Array[String]:
	var failures: Array[String] = []
	for layer in PLAYABLE:
		var ui: Control = layer.new()
		ui.notch_left = reference.notch_left
		ui.notch_right = reference.notch_right
		ui.portrait = reference.portrait
		reference.get_parent().add_child(ui)
		ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
		ui.size = reference.size
		ui.layout()
		failures.append_array(ui.layout_errors())
		for key in ["_identity","hero_hp","experience","_target","elite_hp","_journal","_rail",
				"_map","radar","_nav","_chat","_network","_stick","strike","_actions"]:
			compare(key,reference[key],ui[key],failures)
		for key in reference.shortcuts:
			compare(key,reference.shortcuts[key],ui.shortcuts[key],failures)
		for key in reference._skill_state:
			compare(key,reference._skill_state[key].button,ui._skill_state[key].button,failures)
		ui.free()
	return failures


static func compare(key: String, original: Control, current: Control, failures: Array[String]) -> void:
	if not original.get_global_rect().is_equal_approx(current.get_global_rect()):
		failures.append("Nightfall geometry mismatch: "+key)
