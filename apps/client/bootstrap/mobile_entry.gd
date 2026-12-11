class_name MobileEntry
extends Control

const WORLD := preload("res://world/online_world.tscn")

@onready var address: LineEdit = %Address
@onready var message: Label = %Message
@onready var panel: VBoxContainer = %Panel


func _ready() -> void:
	%Connect.pressed.connect(_join)
	address.text_submitted.connect(func(_text: String) -> void: _join())
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var viewport_size := get_viewport_rect().size
	var area := Rect2(Vector2.ZERO, viewport_size)
	if OS.has_feature("mobile"):
		area = TouchMove.logical_safe_area(viewport_size, Vector2(DisplayServer.window_get_size()), Rect2(DisplayServer.get_display_safe_area()))
	panel.size = Vector2(minf(560.0, area.size.x - 32.0), panel.get_combined_minimum_size().y)
	panel.position = area.position + (area.size - panel.size) * 0.5


func _join() -> void:
	var url := address.text.strip_edges()
	if not valid_url(url):
		message.text = "Enter a WebSocket address, for example wss://example.com/world."
		return
	var world := WORLD.instantiate() as OnlineWorld
	world.endpoint_override = url
	get_tree().root.add_child(world)
	get_tree().current_scene = world
	queue_free()


static func valid_url(url: String) -> bool:
	if url.length() > 2048:
		return false
	var regex := RegEx.new()
	regex.compile("^wss?://(?:\\[[0-9A-Fa-f:.]+\\]|[A-Za-z0-9.-]+)(?::([0-9]{1,5}))?(?:/[^\\s#]*)?$")
	var match_result := regex.search(url)
	if match_result == null:
		return false
	var port := match_result.get_string(1)
	return port.is_empty() or (port.to_int() > 0 and port.to_int() <= 65535)
