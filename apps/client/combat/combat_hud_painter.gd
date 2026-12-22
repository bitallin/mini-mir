extends Control

const UI = preload("res://combat/combat_ui.gd")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	UI.paint_atlas(self)
