extends Control

const BAKE_SCALE := 2

var live := false
var targets: Array[Vector2] = []
var ally := Vector2.ZERO
var paired := false
var baking := false
var _base: Texture2D
var _bake_job: SubViewport


func _ready() -> void:
	if baking:
		return
	resized.connect(_bake)
	_bake()


# The map base never changes. Rasterise it once and redraw the texture on top
# of a handful of dynamic markers instead of repeating every vector call.
func _bake() -> void:
	if baking or _base != null or _bake_job != null:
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
	var source = load("res://hud_minimap.gd").new()
	source.baking = true
	source.live = live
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
		_base = ImageTexture.create_from_image(image)
	_bake_job = null
	job.queue_free()
	queue_redraw()


func marker_offset(entity: Dictionary, hero: Dictionary, yaw: float) -> Vector2:
	var offset := Vector3(entity.X-hero.X,0,entity.Z-hero.Z).rotated(Vector3.UP,-yaw)
	return (Vector2(offset.x,offset.z)*7.).limit_length(40.)


func track(state: Dictionary, enemy: Vector3, yaw: float) -> void:
	targets.clear()
	var pack: Variant = state.get("Field",{}).get("Pack")
	if pack!=null:
		for beast in pack:
			if beast.HP>0:
				targets.append(marker_offset(beast,state,yaw))
	elif state.EnemyHP>0:
		targets.append(marker_offset({"X":enemy.x,"Z":enemy.z},state,yaw))
	paired = state.has("Mate")
	if paired:
		ally = marker_offset(state.Mate,state,yaw)
	queue_redraw()


const ENEMIES := [Vector2(-24,-28), Vector2(-6,-20), Vector2(9,-22), Vector2(14,-8),
	Vector2(-17,-8), Vector2(-19,7), Vector2(23,4), Vector2(6,13), Vector2(16,19), Vector2(-13,28)]
const LANDMARKS := [Vector2(-38,-2), Vector2(-24,29), Vector2(29,-24)]


func _draw() -> void:
	if _base != null:
		draw_texture_rect(_base, Rect2(Vector2.ZERO, size), false)
		if paired or live:
			draw_set_transform(size / 2, 0, Vector2.ONE * size.x / 94)
			if paired:
				draw_circle(ally,2.6,Color("#71f1ed"),true,-1,true)
			if live:
				for point in targets:
					_draw_dot(point)
		return
	_draw_map()


func _draw_dot(point: Vector2) -> void:
	draw_circle(point,2.75,Color("#3a1a17"),true,-1,true)
	draw_circle(point,2.05,Color("#e84d3c"),true,-1,true)
	draw_circle(point+Vector2(-.5,-.6),.68,Color("#ffa188"),true,-1,true)


func _draw_map() -> void:
	draw_set_transform(size / 2, 0, Vector2.ONE * size.x / 94)
	draw_circle(Vector2.ZERO, 47, Color("#131916"), true, -1, true)
	draw_circle(Vector2.ZERO, 44.8, Color("#484049"), true, -1, true)
	patch([Vector2(-44,-8), Vector2(-34,-28), Vector2(-20,-38), Vector2(-4,-41),
		Vector2(4,-33), Vector2(-5,-22), Vector2(-16,-20), Vector2(-15,-12),
		Vector2(-25,-4), Vector2(-38,4)], "#28242e")
	patch([Vector2(5,-43), Vector2(23,-37), Vector2(38,-23), Vector2(43,-9), Vector2(35,-2),
		Vector2(25,-15), Vector2(17,-14), Vector2(13,-30)], "#28242e")
	patch([Vector2(33,9), Vector2(42,12), Vector2(39,21), Vector2(24,36), Vector2(10,41),
		Vector2(11,28), Vector2(23,25), Vector2(25,16)], "#28242e")
	patch([Vector2(-43,8), Vector2(-33,11), Vector2(-28,21), Vector2(-14,23), Vector2(-8,38),
		Vector2(-15,41), Vector2(-33,29), Vector2(-41,18)], "#28242e")
	patch([Vector2(-27,-36), Vector2(-19,-40), Vector2(-16,-29), Vector2(-7,-22),
		Vector2(-7,-13), Vector2(-18,-4), Vector2(-17,2), Vector2(-8,8), Vector2(-8,14),
		Vector2(-18,22), Vector2(-22,34), Vector2(-28,30), Vector2(-25,20), Vector2(-18,10),
		Vector2(-26,2), Vector2(-25,-7), Vector2(-16,-16), Vector2(-24,-26)], "#233847")
	var path := PackedVector2Array([Vector2(-27,32), Vector2(-14,20), Vector2(-5,14),
		Vector2(0,3), Vector2(12,-7), Vector2(18,-16), Vector2(29,-23)])
	draw_polyline(path, Color("#7e7148"), 5.5, true)
	draw_polyline(path, Color("#a88d57"), 2.0, true)
	if paired:
		draw_circle(ally,2.6,Color("#71f1ed"),true,-1,true)
	for point in (targets if live else ENEMIES):
		_draw_dot(point)
	for point in ([] if live else LANDMARKS):
		var gate := PackedVector2Array([point+Vector2(-4,4), point+Vector2(-4,-4),
			point+Vector2.ZERO+Vector2(0,-7), point+Vector2(4,-4), point+Vector2(4,4)])
		draw_polyline(gate, Color("#302314"), 3, true)
		draw_polyline(gate, Color("#ffdb8d"), 1.45, true)
		draw_arc(point + Vector2(0,3),1.9,PI,TAU,10,Color("#e0b56c"),1.25,true)
	draw_colored_polygon(PackedVector2Array([Vector2(0,-8), Vector2(6,5), Vector2(0,3),
		Vector2(-5,5)]), Color("#f8d16b"))
	draw_line(Vector2(0,-8),Vector2(0,3),Color("#fff2b8"),1.15,true)
	draw_arc(Vector2.ZERO,46.2,0,TAU,100,Color("#deb779"),1.25,true)
	draw_arc(Vector2.ZERO,45,-2.8,-.45,60,Color("#fff1b889"),.85,true)


func patch(points: Array, color: String) -> void:
	draw_colored_polygon(PackedVector2Array(points), Color(color))
