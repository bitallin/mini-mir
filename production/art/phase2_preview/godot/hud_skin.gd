extends Control

const GLYPH = preload("res://glyph.gd")
const DISC = preload("res://hud_disc.gdshader")

const PAPER := Color("#fff2d8")
const GOLD := Color("#f5cf81")
const BRASS := Color("#a3814d")
const DARK := Color("#171915e9")
const RED := Color("#bc202e")
const BLUE := Color("#2864a0")
const XP_TINT := Color("#937245")
const JADE := Color("#20bba7")
const GREEN := Color("#bff48c")

var _fonts: Dictionary[int, SystemFont] = {}
var ui_audio: Node


func build_theme() -> void:
	for weight in [500, 700]:
		var font := SystemFont.new()
		font.font_names = PackedStringArray(["Noto Sans CJK SC", "PingFang SC", "Microsoft YaHei"])
		font.font_weight = weight
		_fonts[weight] = font
	theme = Theme.new()
	theme.default_font = _fonts[500]
	theme.default_font_size = 12
	theme.set_color("font_color", "Button", PAPER)
	theme.set_color("font_hover_color", "Button", GOLD)
	theme.set_stylebox("normal", "Button", box(DARK, BRASS, 6))
	theme.set_stylebox("hover", "Button", box(Color("#3b3020ee"), GOLD, 6))
	theme.set_stylebox("pressed", "Button", box(Color("#4e3820f2"), GOLD, 6))
	theme.set_stylebox("focus", "Button", box(Color.TRANSPARENT, PAPER, 6, 2))


func box(fill: Color, edge: Color, radius: int, border := 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	if fill.a > .52 and fill.v < .4:
		fill = Color("#14141def") if fill != DARK else Color("#13131bf5")
		if radius <= 12:
			radius = mini(radius, 3)
		style.shadow_color = Color("#06070a80")
		style.shadow_size = 2
		style.shadow_offset = Vector2(0, 1)
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(border)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(0)
	style.corner_detail = 14
	return style


func place(parent: Control, element: Control, bounds: Rect2) -> void:
	element.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(element)
	element.position = bounds.position
	element.size = bounds.size


func group(parent: Control, extent: Vector2) -> Control:
	var section := Control.new()
	place(parent, section, Rect2(Vector2.ZERO, extent))
	return section


func plate(parent: Control, bounds: Rect2, fill := DARK, edge := BRASS, radius := 6) -> Panel:
	var surface := Panel.new()
	surface.add_theme_stylebox_override("panel", box(fill, edge, radius))
	place(parent, surface, bounds)
	return surface


func label(parent: Control, bounds: Rect2, value: String, points: int, tint := PAPER,
		align := HORIZONTAL_ALIGNMENT_LEFT, bold := false, outline := 3) -> Label:
	var text := Label.new()
	text.text = value
	text.add_theme_font_size_override("font_size", points)
	text.add_theme_color_override("font_color", tint)
	text.add_theme_color_override("font_outline_color", Color("#0e0e0c"))
	text.add_theme_constant_override("outline_size", outline)
	if bold:
		text.add_theme_font_override("font", _fonts[700])
	text.horizontal_alignment = align
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	place(parent, text, bounds)
	return text


func symbol(parent: Control, bounds: Rect2, kind: String, tint := GOLD) -> Control:
	var glyph := GLYPH.new()
	glyph.symbol = kind
	glyph.tint = tint
	place(parent, glyph, bounds)
	return glyph


func round_art(parent: Control, bounds: Rect2, texture: Texture2D) -> TextureRect:
	var art := TextureRect.new()
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.texture = texture
	var mask := ShaderMaterial.new()
	mask.shader = DISC
	art.material = mask
	place(parent, art, bounds)
	return art


func button(parent: Control, bounds: Rect2, caption: String, transparent := false) -> Button:
	var control := Button.new()
	control.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	control.tooltip_text = caption
	control.accessibility_name = caption
	if transparent:
		control.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		control.add_theme_stylebox_override("hover", box(Color("#e9b45422"), Color("#bd95547c"), 5))
		control.add_theme_stylebox_override("pressed", box(Color("#e9b45444"), GOLD, 5))
	place(parent, control, bounds)
	control.mouse_filter = MOUSE_FILTER_STOP
	control.pressed.connect(handle_ui_press.bind(control))
	return control


# HUD subclasses own the optional UI sound node; defer so volume controls are
# heard at their new level once every pressed handler has run.
func handle_ui_press(_control: Button) -> void:
	if ui_audio != null:
		ui_audio.call_deferred("play", "tap")


func gauge(parent: Control, bounds: Rect2, ratio: float, tint: Color, value := "",
		align := HORIZONTAL_ALIGNMENT_CENTER, points := 10) -> HudMeter:
	var frame := HudMeter.new()
	frame.add_theme_stylebox_override("panel",box(Color("#151613f5"),Color("#95794f"),int(bounds.size.y/2)))
	place(parent,frame,bounds)
	frame.fill = plate(frame,Rect2(1,1,0,bounds.size.y-2),tint,tint.lightened(.28),int(bounds.size.y/2))
	frame.shine = plate(frame,Rect2(3,2,0,(bounds.size.y-3)*.36),Color(tint.lightened(.45),.55),Color.TRANSPARENT,4)
	frame.caption = label(frame,Rect2(6,-1,bounds.size.x-12,bounds.size.y+2),value,points,PAPER,align)
	frame.update_value(ratio,1.,value)
	return frame


class HudMeter extends Panel:
	var fill: Panel
	var shine: Panel
	var caption: Label
	var ratio := 0.

	func update_value(amount: float, limit: float, text: String) -> void:
		ratio = clampf(amount/maxf(limit,1.),0.,1.)
		var width := (size.x-2.)*ratio
		fill.visible = width>0
		shine.visible = width>4
		fill.size.x = width
		shine.size.x = maxf(0,width-4)
		caption.text = text
