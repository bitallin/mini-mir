extends Node3D


func _ready() -> void:
	if OS.has_feature("mobile"):
		get_tree().call_deferred("change_scene_to_file", "res://bootstrap/mobile_entry.tscn")
