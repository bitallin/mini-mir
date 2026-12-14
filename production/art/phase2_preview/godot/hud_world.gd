extends Control

const NIGHT = preload("res://nightfall.gd")
const RELIC := Vector3(1.34, .06, .94)
const PAPER := Color("#fff2d8")
const FIRE := Color("#f19a30")

var live := false
var hero_at := Vector3.ZERO
var enemy_at := Vector3.ZERO
var hero_ratio := 0.
var enemy_ratio := 0.
var enemy_name := ""
var telegraph: MeshInstance3D
var camera: Camera3D
var selected := true:
	set(value):
		selected = value
		if telegraph:
			telegraph.visible = value
var player_offset := Vector3.ZERO
var _hit_scale := 1.0
var _hit_animation: Tween


func _ready() -> void:
	resized.connect(queue_redraw)


func show_hit() -> void:
	if _hit_animation and _hit_animation.is_running():
		_hit_animation.kill()
	_hit_scale = 1.24
	queue_redraw()
	_hit_animation = create_tween()
	_hit_animation.tween_method(update_hit_scale, 1.24, 1.0, .24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func update_hit_scale(amount: float) -> void:
	_hit_scale = amount
	queue_redraw()


func _draw() -> void:
	if camera == null:
		return
	var font := get_theme_default_font()
	if live:
		var here := camera.unproject_position(hero_at+Vector3.UP*2.10)
		title_at(font,here-Vector2(0,10),"守门人",11,PAPER)
		health(here,36,hero_ratio,Color("#82c352"))
		if selected and enemy_ratio>0:
			var there := camera.unproject_position(enemy_at+Vector3.UP*(3.4 if enemy_name=="烬冠领主" else 2.72))
			title_at(font,there-Vector2(0,10),"◆ "+enemy_name,11,Color("#ffb388"))
			health(there,43,enemy_ratio,Color("#d94c37"))
		return
	var player := camera.unproject_position(Vector3(-1.15, 2.28, .62) + player_offset)
	var target := camera.unproject_position(Vector3(2.14, 2.81, -1.22))
	var relic := camera.unproject_position(RELIC + NIGHT.RELIC_OFFSET)
	if selected:
		title_at(font, target + Vector2(0, -10), "◆ 蚀骨守林兽", 11, Color("#ffb388"))
		health(target, 43, .81, Color("#d94c37"))
		title_at(font, target + Vector2(52, 17), "3,286", roundi(17*_hit_scale), Color("#ffbb35"))
	title_at(font, player + Vector2(0, -10), "守门人", 11, PAPER)
	health(player, 36, .93, Color("#82c352"))
	var beam := PackedVector2Array([relic, relic+Vector2(-3,-8), relic+Vector2(0,-58), relic+Vector2(3,-8)])
	draw_colored_polygon(beam, Color("#ffae3155"))
	draw_line(relic-Vector2(0,1), relic-Vector2(0,46), Color("#ffd577a8"), 1.3, true)
	draw_line(relic-Vector2(0,1), relic-Vector2(0,31), Color("#fff2b7bb"), .8, true)
	draw_arc(relic, 5.2, 0, TAU, 36, FIRE, 1.2, true)
	var chip := StyleBoxFlat.new()
	chip.bg_color = Color("#1c1911d9")
	chip.border_color = Color("#a17639bd")
	chip.set_border_width_all(1)
	chip.set_corner_radius_all(6)
	draw_style_box(chip, Rect2(relic + Vector2(7,-4), Vector2(81,15)))
	title_at(font, relic + Vector2(47,4), "〔传奇〕月脉晶", 9, Color("#fff0c4"))


func title_at(font: Font, center: Vector2, caption: String, points: int, tint: Color) -> void:
	var metrics := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, points)
	var origin := center + Vector2(-metrics.x/2, points*.37)
	draw_string_outline(font, origin, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, points, 4, Color("#15100c"))
	draw_string(font, origin, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, points, tint)


func health(center: Vector2, width: float, ratio: float, tint: Color) -> void:
	draw_rect(Rect2(center + Vector2(-width/2, 0), Vector2(width, 5)), Color("#1b190eed"))
	draw_rect(Rect2(center + Vector2(-width/2+1, 1), Vector2((width-2)*ratio, 3)), tint)
