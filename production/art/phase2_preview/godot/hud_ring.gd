extends Control

const SHADER := preload("res://hud_ring.gdshader")
const MARGIN := 2.0

var primary := false:
	set(value):
		primary = value
		_sync()

var _material: ShaderMaterial


func _ready() -> void:
	resized.connect(_sync)
	_sync()


func _sync() -> void:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		material = _material
	_material.set_shader_parameter("rect_size", size)
	_material.set_shader_parameter("primary", 1.0 if primary else 0.0)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ONE * -MARGIN, size + Vector2.ONE * MARGIN * 2.0), Color.WHITE)
