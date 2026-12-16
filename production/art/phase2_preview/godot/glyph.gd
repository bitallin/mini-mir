extends Control

const BAKE_SCALE := 2

var symbol: String
var tint := Color("#f4ce83")
var baking := false
var _texture: Texture2D
var _bake_job: SubViewport


func _ready() -> void:
	if baking:
		return
	resized.connect(_bake)
	_bake()


# Rasterise the procedural icon once through a SubViewport so instances draw a
# single textured quad instead of dozens of primitive calls per frame.
func _bake() -> void:
	if baking or _texture != null or _bake_job != null:
		return
	if DisplayServer.get_name() == "headless" or size.x <= 0.0 or size.y <= 0.0:
		return
	var extent := Vector2i(maxi(1, ceili(size.x * BAKE_SCALE)), maxi(1, ceili(size.y * BAKE_SCALE)))
	var job := SubViewport.new()
	job.size = extent
	job.transparent_bg = true
	job.disable_3d = true
	job.gui_disable_input = true
	job.render_target_update_mode = SubViewport.UPDATE_ONCE
	var source = load("res://glyph.gd").new()
	source.baking = true
	source.symbol = symbol
	source.tint = tint
	source.size = Vector2(extent)
	job.add_child(source)
	add_child(job)
	_bake_job = job
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not is_instance_valid(job):
		_bake_job = null
		return
	var image: Image = job.get_texture().get_image()
	if image != null and not image.is_empty():
		_texture = ImageTexture.create_from_image(image)
	_bake_job = null
	job.queue_free()
	queue_redraw()


func _draw() -> void:
	if _texture != null:
		draw_texture_rect(_texture, Rect2(Vector2.ZERO, size), false)
		return
	draw_set_transform(size / 2, 0, Vector2.ONE * (minf(size.x, size.y) / 40))
	var gold := tint
	var light := tint.lightened(.48)
	var shadow := tint.darkened(.55)
	var ink := Color("#221a13")
	match symbol:
		"sword", "auto":
			poly([Vector2(-6, 6), Vector2(8, -13), Vector2(17, -17), Vector2(14, -6),
				Vector2(-2, 9)], shadow)
			poly([Vector2(-5, 4), Vector2(9, -13), Vector2(16, -16), Vector2(12, -7),
				Vector2(-1, 7)], light)
			line([Vector2(-10, 1), Vector2(2, 12)], gold, 3.5)
			line([Vector2(-5, 7), Vector2(-13, 15)], gold, 4)
			if symbol == "auto":
				line([Vector2(-13, -12), Vector2(12, 14)], gold, 3.5)
				line([Vector2(3, 12), Vector2(12, 3)], light, 2.6)
		"shield", "badge":
			var vertices := [Vector2(-15,-11), Vector2(0,-17), Vector2(15,-11), Vector2(12,5),
				Vector2(0,17), Vector2(-12,5)]
			poly(vertices, shadow)
			outline(vertices, light, 2.6)
			line([Vector2(-10,-8), Vector2(0,-12), Vector2(10,-8)], gold, 1.4)
			if symbol == "badge":
				star(Vector2(0,-1), 8, light)
			else:
				poly([Vector2(-9,-7), Vector2(0,-11), Vector2(9,-7), Vector2(7,3),
					Vector2(0,12), Vector2(-7,3)], gold)
				line([Vector2(0,-10), Vector2(0,10)], light, 1.5)
		"elite":
			var crest := [Vector2(0,-17), Vector2(17,0), Vector2(0,17), Vector2(-17,0)]
			poly(crest, ink)
			outline(crest, gold, 1.35)
			line([Vector2(-7,-1), Vector2(-12,-8), Vector2(-13,-13)], light, 2.7)
			line([Vector2(7,-1), Vector2(12,-8), Vector2(13,-13)], light, 2.7)
			poly([Vector2(-9,-4), Vector2(0,-9), Vector2(9,-4), Vector2(9,4),
				Vector2(4,7), Vector2(3,11), Vector2(-3,11), Vector2(-4,7), Vector2(-9,4)], light)
			poly([Vector2(-7,-1), Vector2(-2,1), Vector2(-4,4)], ink)
			poly([Vector2(7,-1), Vector2(2,1), Vector2(4,4)], ink)
			poly([Vector2(0,4), Vector2(2,7), Vector2(-2,7)], shadow)
		"gift":
			rect(Rect2(-15,-7,30,7), light)
			rect(Rect2(-12,1,24,13), gold)
			rect(Rect2(-2,-7,4,22), shadow)
			line([Vector2(0,-9), Vector2(-10,-15), Vector2(-14,-11), Vector2(-4,-8),
				Vector2(11,-15), Vector2(14,-11), Vector2(0,-8)], light, 2.6)
		"banner", "flag":
			poly([Vector2(-11,-13), Vector2(11,-13), Vector2(11,13), Vector2(0,8),
				Vector2(-11,13)], shadow)
			line([Vector2(-11,12), Vector2(-11,-14), Vector2(11,-14), Vector2(11,12)], gold, 2.4)
			line([Vector2(-16,-14), Vector2(16,-14)], light, 2.8)
			star(Vector2(0,-3), 7, light)
		"helm":
			poly([Vector2(-14,9), Vector2(-14,-4), Vector2(-10,-13), Vector2(0,-18),
				Vector2(9,-14), Vector2(14,-5), Vector2(14,9), Vector2(7,16),
				Vector2(4,7), Vector2(4,-2), Vector2(-4,-2), Vector2(-4,7), Vector2(-7,16)], gold)
			line([Vector2(0,-16), Vector2(0,1)], light, 2)
			line([Vector2(-12,-2), Vector2(-4,3), Vector2(4,3), Vector2(12,-2)], ink, 2.4)
		"shop":
			rect(Rect2(-12,-2,24,16), shadow)
			poly([Vector2(-12,-13), Vector2(12,-13), Vector2(17,-3), Vector2(13,1),
				Vector2(8,-1), Vector2(4,1), Vector2(0,-1), Vector2(-4,1), Vector2(-8,-1),
				Vector2(-13,1), Vector2(-17,-3)], light)
			rect(Rect2(-12,10,24,4), gold)
			rect(Rect2(-4,4,8,6), ink)
		"bag":
			draw_arc(Vector2(0,-11), 5, PI, TAU, 16, light, 2.5, true)
			poly([Vector2(-8,-10), Vector2(8,-10), Vector2(14,-3), Vector2(14,10), Vector2(8,15),
				Vector2(-8,15), Vector2(-14,10), Vector2(-14,-3)], gold)
			line([Vector2(-11,-2), Vector2(0,3), Vector2(11,-2)], shadow, 2.1)
			rect(Rect2(-3,1,6,5), light)
		"grid":
			for y in [-12, 2]:
				for x in [-12, 2]:
					rect(Rect2(x,y,10,10), gold)
					rect(Rect2(x,y,10,2), light)
		"book":
			for side in [-1, 1]:
				poly([Vector2.ZERO, Vector2(side*5,-11), Vector2(side*15,-12), Vector2(side*15,11),
					Vector2(side*5,12), Vector2(0,15)], gold)
				for y in [-5, 0, 5]:
					line([Vector2(side*5,y+1), Vector2(side*11,y-1)], shadow, 1.7)
			line([Vector2(0,-4), Vector2(0,14)], ink, 2)
		"horn":
			poly([Vector2(-17,2), Vector2(-5,1), Vector2(8,-11), Vector2(17,5),
				Vector2(0,9), Vector2(-5,15), Vector2(-9,12), Vector2(-7,7), Vector2(-17,8)], gold)
			line([Vector2(8,-11), Vector2(17,5)], light, 3)
		"people":
			for side in [-1, 1]:
				draw_circle(Vector2(side*11,-5), 4, gold, true, -1, true)
				draw_circle(Vector2(side*11,7), 6, gold, true, -1, true)
			draw_circle(Vector2(0,-9), 5.4, light, true, -1, true)
			draw_circle(Vector2(0,7), 7.5, light, true, -1, true)
		"mail":
			rect(Rect2(-15,-10,30,20), gold)
			line([Vector2(-15,-10), Vector2(0,1), Vector2(15,-10)], ink, 1.5)
		"gear":
			star(Vector2.ZERO, 17, gold, 8, .77)
			draw_circle(Vector2.ZERO, 6.2, ink, true, -1, true)
		"plus":
			rect(Rect2(-4,-14,8,28), light)
			rect(Rect2(-14,-4,28,8), light)
		"boot":
			poly([Vector2(3,-15), Vector2(13,-13), Vector2(8,2), Vector2(6,10),
				Vector2(-4,16), Vector2(-15,13), Vector2(-11,6), Vector2(-2,3)], light)
			line([Vector2(-13,-4), Vector2(-6,-4)], gold, 1.8)
			line([Vector2(-11,-9), Vector2(-4,-9)], gold, 1.8)
		"crit":
			star(Vector2.ZERO, 16, light)
		"gem":
			poly([Vector2(0,-17), Vector2(10,-6), Vector2(12,7), Vector2(0,15), Vector2(-11,7),
				Vector2(-9,-6)], tint)
			poly([Vector2(0,-17), Vector2(2,3), Vector2(-11,7), Vector2(-9,-6)], light)
			poly([Vector2(2,3), Vector2(10,-6), Vector2(12,7), Vector2(0,15)], shadow)
		"aim":
			draw_arc(Vector2.ZERO, 11, 0, TAU, 52, light, 1.9, true)
			draw_circle(Vector2.ZERO, 2.8, light, true, -1, true)
			for i in range(4):
				var axis := Vector2.from_angle(PI * i / 2)
				line([axis*10, axis*17], gold, 2)
		"potion":
			var bottle := [Vector2(-5,-15), Vector2(5,-15), Vector2(5,-5), Vector2(12,1),
				Vector2(14,8), Vector2(8,15), Vector2(-8,15), Vector2(-14,8), Vector2(-12,1),
				Vector2(-5,-5)]
			poly(bottle, Color("#54241f"))
			poly([Vector2(-12,2), Vector2(12,2), Vector2(12,8), Vector2(7,13), Vector2(-7,13),
				Vector2(-12,8)], Color("#dc3728"))
			outline(bottle, Color("#ffe5c7"), 1.6)
			rect(Rect2(-6,-18,12,4), gold)
			line([Vector2(-8,3), Vector2(-8,8), Vector2(-4,10)], Color("#ffba98"), 1.6)
		"cycle":
			for direction in [0, PI]:
				draw_arc(Vector2.ZERO,12, direction - 1.6, direction + .35, 24, gold, 2.2, true)
				var tip := Vector2.from_angle(direction + .4)
				poly([tip * 13 + tip.orthogonal() * 4, tip * 17 - tip.orthogonal() * 2,
					tip * 8 - tip.orthogonal() * 2], light)
		"chat":
			draw_circle(Vector2(0,-2), 13, gold, true, -1, true)
			poly([Vector2(-10,4), Vector2(-12,15), Vector2(2,7)], gold)
			for x in [-6, 0, 6]:
				draw_circle(Vector2(x,-1), 1.9, ink, true, -1, true)
		"mic":
			draw_circle(Vector2(0,-7), 6, light, true, -1, true)
			rect(Rect2(-6,-7,12,8), light)
			draw_circle(Vector2(0,1), 6, gold, true, -1, true)
			draw_arc(Vector2(0,1), 9, 0, PI, 24, gold, 2, true)
			line([Vector2(0,10), Vector2(0,16)], gold, 2.4)
			line([Vector2(-6,16), Vector2(6,16)], gold, 2.4)
		"signal":
			for i in range(4):
				rect(Rect2(-14 + 8*i, 10 - 6*(i+1), 4, 6*(i+1)), gold)
		"wifi":
			for radius in [8, 15]:
				draw_arc(Vector2(0,8), radius, -2.4,-.74, 16, gold, 2.6, true)
			draw_circle(Vector2(0,8), 2, gold, true, -1, true)
		"battery":
			outline([Vector2(-16,-8), Vector2(13,-8), Vector2(13,8), Vector2(-16,8)], light, 2)
			rect(Rect2(-13,-5,21,10), gold)
			rect(Rect2(14,-4,3,8), light)
		"chevron":
			line([Vector2(-10,-4), Vector2(0,6), Vector2(10,-4)], gold, 3)
		"diamond":
			poly([Vector2(0,-13), Vector2(13,0), Vector2(0,13), Vector2(-13,0)], gold)
		"stick":
			draw_circle(Vector2.ZERO, 19.5, Color("#15171390"), true, -1, true)
			draw_arc(Vector2.ZERO, 19.5, 0, TAU, 90, Color("#d2aa62cb"), .36, true)
			draw_arc(Vector2.ZERO, 19.5, -2.75,-.43, 48, Color("#ffdfa3"), .36, true)
			for i in range(4):
				var axis := Vector2.from_angle(PI * i / 2)
				poly([axis*17.3, axis*14.8+axis.orthogonal()*2.1,
					axis*14.8-axis.orthogonal()*2.1], Color("#d8ac67bf"))
		"thumb":
			for i in range(8):
				var blend := float(i) / 7
				draw_circle(Vector2.ZERO, 19 - 3.5*blend, Color("#b78749").lerp(Color("#292825"), blend),
					true, -1, true)
			draw_arc(Vector2.ZERO, 18.7, -2.9, -.2, 42, Color("#ffe3aa"), 1.2, true)
			draw_arc(Vector2.ZERO, 16.4, .3, 2.6, 42, Color("#d1a46b"), .65, true)


func poly(points: Array, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array(points), color)


func outline(points: Array, color: Color, width: float) -> void:
	var path := PackedVector2Array(points)
	path.append(path[0])
	draw_polyline(path, color, width, true)


func line(points: Array, color: Color, width: float) -> void:
	draw_polyline(PackedVector2Array(points), color, width, true)


func rect(bounds: Rect2, color: Color) -> void:
	draw_rect(bounds, color)


func star(center: Vector2, radius: float, color: Color, rays := 5, depth := .52) -> void:
	var points := PackedVector2Array()
	for i in range(rays*2):
		var length := radius if i % 2 == 0 else radius * depth
		points.append(center + Vector2.from_angle(i * PI / rays - PI / 2) * length)
	draw_colored_polygon(points, color)
