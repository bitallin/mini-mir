extends Control

# Static atmospheric backdrop for the realm entry screen: dusk forest bands,
# a faint moon-ring and the leaf crest, all vector-drawn to stay one canvas.

const UI = preload("res://combat/combat_ui.gd")
const CREST_PATH := "res://combat/icons/crest_leaf.svg"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


func _draw() -> void:
	var size := get_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var bands := 28
	var top := Color("#0a1013")
	var bottom := Color("#182528")
	for index in bands:
		var t := float(index) / float(bands - 1)
		var tint := top.lerp(bottom, t)
		draw_rect(Rect2(0.0, size.y * t, size.x, size.y / float(bands) + 1.0), tint)
	var glow := size * Vector2(0.78, 0.36)
	for radius in range(300, 60, -30):
		var alpha := 0.010 + float(300 - radius) * 0.00012
		draw_circle(glow, float(radius), Color(0.38, 0.72, 0.68, alpha))
	draw_arc(glow, 148.0, 0.0, TAU, 96, Color(0.56, 0.84, 0.76, 0.10), 2.0, true)
	draw_arc(glow, 174.0, -0.7, 0.9, 64, Color(0.95, 0.80, 0.49, 0.16), 1.5, true)
	var crest := load(CREST_PATH) as Texture2D
	if crest != null:
		var side := minf(size.y * 0.72, 360.0)
		draw_texture_rect(crest, Rect2(Vector2(size.x - side * 0.72, size.y * 0.5 - side * 0.5), Vector2(side, side)),
			false, Color(0.95, 0.80, 0.49, 0.08))
	for index in 5:
		var y := size.y * (0.2 + 0.62 * float(index) / 4.0)
		draw_line(Vector2(0, y), Vector2(size.x, y + 26.0), Color(0.6, 0.52, 0.36, 0.035), 1.0)
	draw_line(Vector2(48.0, size.y - 46.0), Vector2(size.x - 48.0, size.y - 46.0),
		UI.alpha(UI.BRASS, 0.24), 1.0)
