extends Node3D

# Presentation-only boss rites. This node never owns hit tests, invulnerability
# or input locks: every phase beat is layered over the authoritative server
# tick, so a transformation can never desynchronise an incoming telegraph.
const RITE_SHADER = preload("res://combat/boss_rite.gdshader")
const APPARITION_SHADER = preload("res://combat/boss_apparition.gdshader")
const UP := Vector3.UP

const FIGHTS := {
	"monster.bishop_morgen": {
		"name": "莫尔根主教", "epithet": "守夜军首席主教",
		"intro": "钟声为叛誓者而鸣", "phase": "圣骸狂祷",
		"death": "圣辉散尽 · 伪誓归灰", "relic": "圣骸遗印",
		"tint": Color("52fbd8"), "hot": Color("ecfff5"), "deep": Color("0b595b"),
		"motif": 0, "radius": 2.65, "scale": 1.14, "audio": "boss_morgen",
	},
	"monster.mire_matriarch": {
		"name": "沼泽母后", "epithet": "蚀骨深渊的育巢者",
		"intro": "深沼吐息，群卵同鸣", "phase": "万卵沸潮",
		"death": "瘴息溃散 · 泥冠沉眠", "relic": "沉沼遗珠",
		"tint": Color("ff4588"), "hot": Color("ffe4a3"), "deep": Color("54305e"),
		"motif": 1, "radius": 2.9, "scale": 1.18, "audio": "boss_matriarch",
	},
	"monster.forge_tyrant": {
		"name": "卡戎·熔炉暴君", "epithet": "熔脊深坑的铸炉之主",
		"intro": "炉门再启，铁砧为鼓", "phase": "过载熔心",
		"death": "炉心崩裂 · 暴政熄火", "relic": "炉心遗火",
		"tint": Color("ff6820"), "hot": Color("fff0bd"), "deep": Color("7b2415"),
		"motif": 2, "radius": 3.0, "scale": 1.24, "audio": "boss_tyrant",
	},
	"monster.frost_duchess": {
		"name": "伊瑟琳·霜鸦公爵", "epithet": "霜鸦冰堡的永夜贵胄",
		"intro": "寒羽覆城，鸦鸣封誓", "phase": "霜鸦折翼",
		"death": "冰誓碎裂 · 鸦羽长眠", "relic": "冰誓遗羽",
		"tint": Color("62d9ff"), "hot": Color("f1fbff"), "deep": Color("264d9a"),
		"motif": 3, "radius": 2.85, "scale": 1.16, "audio": "boss_duchess",
	},
	"monster.abyss_moonlord": {
		"name": "厄里倪斯·深渊月主", "epithet": "日蚀圣殿的坠月执掌者",
		"intro": "月轮倒悬，星蚀成冠", "phase": "无光月蚀",
		"death": "月轮破碎 · 长夜退潮", "relic": "坠月遗辉",
		"tint": Color("c66cff"), "hot": Color("fff0cc"), "deep": Color("4b287d"),
		"motif": 4, "radius": 3.1, "scale": 1.25, "audio": "boss_moonlord",
	},
}

var template := ""
var low := false
var anchor: Node3D
var fight: Dictionary = {}
var tint := Color.WHITE
var hot := Color.WHITE
var phase_mode := "idle"
var elapsed := 0.0
var duration := 1.0
var radius := 2.8
var persistent := false
var finished := false
var sigil: MeshInstance3D
var sigil_material: ShaderMaterial
var crown: MeshInstance3D
var crown_material: ShaderMaterial
var _clock := 0.0
var _last_anchor_position := Vector3.ZERO


func attach(anchor_node: Node3D, template_id: String, low_quality: bool) -> void:
	anchor = anchor_node
	template = template_id
	low = low_quality
	fight = FIGHTS.get(template, {})
	tint = fight.get("tint", Color("8ee6d1"))
	hot = fight.get("hot", Color.WHITE)
	radius = float(fight.get("radius", 2.8))
	top_level = true
	name = "BossRite_" + template.get_slice(".", 1)
	_build_nodes()
	if anchor != null and is_instance_valid(anchor):
		_last_anchor_position = anchor.global_position
		global_position = Vector3(_last_anchor_position.x, 0.0, _last_anchor_position.z)
		rotation.y = anchor.global_rotation.y
	process_priority = 12
	set_process(true)
	visible = false
	phase_mode = "idle"
	persistent = false
	finished = false


func attach_relic(point: Vector3, tint_color: Color, low_quality: bool, seconds := 2.35) -> void:
	anchor = null
	template = "relic"
	low = low_quality
	fight = {}
	tint = tint_color
	hot = Color("#fff4d2")
	radius = 1.52
	top_level = true
	name = "RelicRite"
	_build_nodes()
	sigil_material.set_shader_parameter("mode", 1)
	crown.visible = false
	global_position = Vector3(point.x, 0.0, point.z)
	rotation.y = 0.0
	process_priority = 12
	set_process(true)
	start_relic(seconds)


func _build_nodes() -> void:
	sigil_material = ShaderMaterial.new()
	sigil_material.shader = RITE_SHADER
	sigil_material.set_shader_parameter("tint", tint)
	sigil_material.set_shader_parameter("hot", hot)
	sigil_material.set_shader_parameter("motif", int(fight.get("motif", 0)))
	sigil_material.set_shader_parameter("mode", 0)
	sigil = MeshInstance3D.new()
	sigil.name = "RiteSigil"
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	sigil.mesh = quad
	sigil.material_override = sigil_material
	sigil.rotation.x = -PI * 0.5
	sigil.position.y = 0.072
	sigil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sigil.extra_cull_margin = 8.0
	add_child(sigil)
	crown_material = ShaderMaterial.new()
	crown_material.shader = APPARITION_SHADER
	crown_material.set_shader_parameter("tint", tint)
	crown_material.set_shader_parameter("opacity", 0.0)
	crown_material.set_shader_parameter("heat", 0.4)
	crown = MeshInstance3D.new()
	crown.name = "RiteManifestation"
	crown.mesh = _build_manifestation(int(fight.get("motif", 0)), template)
	crown.material_override = crown_material
	crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	crown.extra_cull_margin = 5.0
	add_child(crown)


func start_intro(seconds := 1.65) -> void:
	phase_mode = "intro"
	elapsed = 0.0
	duration = maxf(0.5, seconds)
	persistent = false
	finished = false
	visible = true
	sigil.visible = true
	crown.visible = true
	sigil_material.set_shader_parameter("mode", 0)
	_apply_pose(0.0)


func start_enrage(seconds := 1.28) -> void:
	phase_mode = "enrage"
	elapsed = 0.0
	duration = maxf(0.5, seconds)
	persistent = true
	finished = false
	visible = true
	sigil.visible = true
	crown.visible = true
	sigil_material.set_shader_parameter("mode", 0)
	_apply_pose(0.0)


func start_death(seconds := 2.25) -> void:
	phase_mode = "death"
	elapsed = 0.0
	duration = maxf(0.65, seconds)
	persistent = false
	finished = false
	visible = true
	sigil.visible = true
	crown.visible = true
	sigil_material.set_shader_parameter("mode", 0)
	_apply_pose(0.0)


func start_relic(seconds := 2.35) -> void:
	phase_mode = "relic"
	elapsed = 0.0
	duration = maxf(0.7, seconds)
	persistent = false
	finished = false
	visible = true
	sigil.visible = true
	crown.visible = false
	sigil_material.set_shader_parameter("mode", 1)
	_apply_pose(0.0)


func restore_enraged() -> void:
	phase_mode = "enraged"
	elapsed = 0.0
	persistent = true
	finished = false
	visible = true
	sigil.visible = true
	crown.visible = true
	sigil_material.set_shader_parameter("mode", 0)
	_apply_enraged_persistent()


func stop() -> void:
	persistent = false
	finished = true
	visible = false
	queue_free()


func _process(delta: float) -> void:
	if finished or not visible:
		return
	_clock += delta
	elapsed += delta
	if anchor != null and is_instance_valid(anchor):
		_last_anchor_position = anchor.global_position
		global_position = Vector3(_last_anchor_position.x, 0.0, _last_anchor_position.z)
		rotation.y = anchor.global_rotation.y
	if phase_mode == "enraged":
		_apply_enraged_persistent()
		return
	if phase_mode == "idle":
		return
	var t := clampf(elapsed / maxf(0.01, duration), 0.0, 1.0)
	_apply_pose(t)
	if elapsed >= duration:
		if phase_mode == "enrage" and persistent:
			phase_mode = "enraged"
			_apply_enraged_persistent()
		else:
			finished = true
			visible = false
			queue_free()


func _apply_pose(t: float) -> void:
	if sigil == null or sigil_material == null or crown == null or crown_material == null:
		return
	var ease_out := 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)
	var bell := sin(clampf(t, 0.0, 1.0) * PI)
	sigil_material.set_shader_parameter("time", _clock)
	crown_material.set_shader_parameter("opacity", 0.0)
	match phase_mode:
		"relic":
			sigil.scale = Vector3.ONE * radius * (lerpf(0.66, 1.12, ease_out) + 0.045 * bell)
			sigil_material.set_shader_parameter("mode", 1)
			sigil_material.set_shader_parameter("reveal", lerpf(0.22, 1.02, smoothstep(0.0, 0.24, t)))
			sigil_material.set_shader_parameter("energy", 1.18 * (1.0 - smoothstep(0.72, 1.0, t) * 0.9))
			sigil_material.set_shader_parameter("spin", 0.62 - 0.18 * t)
			sigil_material.set_shader_parameter("fracture", 0.0)
		"intro":
			var grow := smoothstep(0.0, 0.64, t)
			sigil.scale = Vector3.ONE * radius * lerpf(0.24, 1.02, ease_out)
			sigil_material.set_shader_parameter("reveal", lerpf(0.06, 1.02, grow))
			sigil_material.set_shader_parameter("energy", sin(clampf(t / 0.9, 0.0, 1.0) * PI) * 1.12)
			sigil_material.set_shader_parameter("spin", 0.42)
			sigil_material.set_shader_parameter("fracture", 0.0)
			var manifest := smoothstep(0.05, 0.32, t)
			var settle := 1.0 - smoothstep(0.78, 1.0, t)
			crown.scale = Vector3(lerpf(0.62, 1.04, ease_out), lerpf(0.04, 1.0, ease_out), lerpf(0.62, 1.04, ease_out))
			crown.position.y = lerpf(-0.45, 0.04, ease_out)
			crown.rotation.y = lerpf(-0.34, 0.08, ease_out)
			crown_material.set_shader_parameter("opacity", manifest * settle * (0.58 if low else 0.86))
		"enrage":
			sigil.scale = Vector3.ONE * radius * (1.0 + 0.22 * ease_out + 0.06 * bell)
			sigil_material.set_shader_parameter("reveal", 1.02)
			sigil_material.set_shader_parameter("energy", (1.22 - t * 0.55) * (1.0 - smoothstep(0.82, 1.0, t) * 0.55))
			sigil_material.set_shader_parameter("spin", 0.95 - t * 0.55)
			sigil_material.set_shader_parameter("fracture", 0.12 + 0.52 * bell)
			crown.scale = Vector3.ONE * (1.0 + 0.2 * bell) * Vector3(1.0, 1.0 + 0.14 * bell, 1.0)
			crown.position = Vector3(sin(_clock * 47.0) * 0.045 * (1.0 - t), 0.04, cos(_clock * 39.0) * 0.035 * (1.0 - t))
			crown.rotation.y = 0.08 + sin(t * PI) * 0.1
			crown_material.set_shader_parameter("heat", 0.55)
			crown_material.set_shader_parameter("opacity", (0.88 - t * 0.57) * bell + 0.11)
		"death":
			sigil.scale = Vector3.ONE * radius * (1.0 + 0.32 * ease_out)
			sigil_material.set_shader_parameter("reveal", 1.02 + 0.08 * t)
			sigil_material.set_shader_parameter("energy", (1.2 - t * 0.9) * smoothstep(0.0, 0.12, t))
			sigil_material.set_shader_parameter("spin", 0.36 * (1.0 - t * 0.72))
			sigil_material.set_shader_parameter("fracture", 0.18 + 0.66 * t)
			crown.scale = Vector3(1.0 + 0.14 * t, maxf(0.28, 1.0 - 0.66 * smoothstep(0.2, 1.0, t)), 1.0 + 0.14 * t)
			crown.position = Vector3(0.0, 0.04 - 0.28 * t, 0.0)
			crown.rotation.y = 0.08 + 0.36 * t
			crown_material.set_shader_parameter("heat", 0.25)
			crown_material.set_shader_parameter("opacity", (1.0 - smoothstep(0.2, 1.0, t)) * 0.82)


func _apply_enraged_persistent() -> void:
	if sigil == null or sigil_material == null or crown == null or crown_material == null:
		return
	var breathe := 0.5 + 0.5 * sin(_clock * 2.7)
	sigil.visible = true
	sigil.scale = Vector3.ONE * radius * (0.9 + 0.025 * breathe)
	sigil_material.set_shader_parameter("time", _clock)
	sigil_material.set_shader_parameter("reveal", 1.0)
	sigil_material.set_shader_parameter("energy", 0.26 + 0.07 * breathe)
	sigil_material.set_shader_parameter("spin", -0.14)
	sigil_material.set_shader_parameter("fracture", 0.32)
	crown.scale = Vector3.ONE
	crown.position = Vector3(0.0, 0.04, 0.0)
	crown.rotation.y = 0.08
	crown_material.set_shader_parameter("opacity", 0.11 + 0.025 * breathe)


func _build_manifestation(kind: int, template_id: String) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := Color(tint, 0.74)
	var crest := Color(hot, 0.92)
	var arc_segments := 8 if low else 14
	match kind:
		0:
			_arc(st, Vector3(0, 0.55, 0), 1.46, 0, TAU, 0.055, UP, base, crest, arc_segments)
			_arc(st, Vector3(0, 2.32, 0), 0.94, -0.5, TAU - 0.5, 0.06, UP, base, crest, arc_segments)
			_arc(st, Vector3(0, 2.38, 0), 0.7, 0.3, TAU - 0.3, 0.032, UP, crest, base, arc_segments)
			for i in (6 if low else 10):
				var a := TAU * float(i) / float(6 if low else 10)
				var p := Vector3(cos(a), 0, sin(a)) * 1.36
				var h := 1.95 + 0.24 * float(i % 3)
				_blade(st, p + Vector3(0, 0.12, 0), p * 0.92 + Vector3(0, h, 0), 0.13, base, crest, Vector3(-sin(a), 0, cos(a)))
				_blade(st, p + Vector3(0, 0.48, 0), p * 1.05 + Vector3(0, 1.42, 0), 0.21, base, crest, Vector3(-sin(a), 0, cos(a)))
			# Suspended reliquary key facing local +Z.
			_arc(st, Vector3(0.0, 2.08, 0.02), 0.45, 0.2, 2.9, 0.048, Vector3(0, 0, 1), base, crest, 8)
			_arc(st, Vector3(0.0, 2.08, 0.025), 0.45, 3.35, 6.0, 0.048, Vector3(0, 0, 1), base, crest, 8)
			_blade(st, Vector3(0, 1.1, 0.04), Vector3(0, 2.86, 0.04), 0.09, base, crest, Vector3(0, 0, 1))
		1:
			var petals := 10 if low else 16
			_arc(st, Vector3(0, 0.3, 0), 1.5, 0, TAU, 0.075, UP, base, crest, arc_segments)
			for i in petals:
				var a := TAU * float(i) / float(petals)
				var radial := Vector3(cos(a), 0, sin(a))
				var side := Vector3(-sin(a), 0, cos(a))
				var root := radial * 1.26 + Vector3(0, 0.08, 0)
				var knuckle := radial * 1.76 + Vector3(0, 0.56 + 0.12 * float(i % 2), 0)
				var tip := radial * 1.24 + Vector3(0, 1.85 + 0.4 * float((i * 3) % 4) / 3.0, 0)
				_blade(st, root, knuckle, 0.19, base, crest, side)
				_blade(st, knuckle, tip, 0.2, crest, base, side)
				_blade(st, radial * 1.28 + Vector3(0, 0.38, 0) + side * 0.11, radial * 1.55 + Vector3(0, 1.05, 0) + side * 0.05,
					0.1, base, crest, side)
			for i in 6:
				var a := TAU * float(i) / 6.0 + 0.28
				var radial := Vector3(cos(a), 0, sin(a))
				_blade(st, radial * 1.78 + Vector3(0, 0.1, 0), radial * 1.54 + Vector3(0, 2.8 + 0.28 * float(i % 2), 0),
					0.24, base, crest, Vector3(-sin(a), 0, cos(a)))
		2:
			var pylon_count := 6 if low else 8
			_arc(st, Vector3(0, 0.32, 0), 1.55, 0.16, TAU - 0.16, 0.18, UP, base, crest, arc_segments)
			for i in pylon_count:
				var a := TAU * float(i) / float(pylon_count)
				var radial := Vector3(cos(a), 0, sin(a))
				var tangent := Vector3(-sin(a), 0, cos(a))
				var p := radial * 1.5
				_blade(st, p + Vector3(0, 0.05, 0), p + Vector3(0, 1.15, 0), 0.3, base, crest, tangent)
				_blade(st, p + Vector3(0, 0.75, 0), p * 1.03 + Vector3(0, 2.15, 0), 0.43, base, crest, tangent)
				_blade(st, p + Vector3(0, 1.05, 0) - tangent * 0.27, p + Vector3(0, 1.14, 0) + tangent * 0.27,
					0.31, crest, base, radial)
			for i in 4:
				var a := PI * 0.25 + PI * 0.5 * float(i)
				var radial := Vector3(cos(a), 0, sin(a))
				_blade(st, radial * 0.7 + Vector3(0, 0.08, 0), radial * 1.6 + Vector3(0, 0.78, 0),
					0.22, base, crest, Vector3(-sin(a), 0, cos(a)))
			_arc(st, Vector3(0, 1.45, 0), 0.52, 0, TAU, 0.14, Vector3(0, 0, 1), base, crest, 8)
		3:
			var feathers := 5 if low else 8
			for side in [-1.0, 1.0]:
				for i in feathers:
					var f := float(i) / float(maxi(1, feathers - 1))
					var root := Vector3(side * (0.34 + 0.12 * f), 1.1 + 0.62 * f, -0.12 - 0.08 * f)
					var tip := Vector3(side * (2.2 + 0.46 * f), 1.02 + 1.62 * f, -0.5 - 0.34 * f)
					_blade(st, root, tip, 0.2 + 0.08 * f, base, crest, Vector3(0, 0.25, 1))
					var vane := root.lerp(tip, 0.56)
					_blade(st, root, vane + Vector3(side * 0.12, -0.22, 0.04), 0.16 + 0.07 * f, base, crest, Vector3(0, 0.2, 1))
			for i in 5:
				var spread := (float(i) - 2.0) * 0.32
				_blade(st, Vector3(spread * 0.25, 0.5, -0.28), Vector3(spread * 1.6, 2.56 - absf(spread) * 0.55, -0.56),
					0.17, base, crest, Vector3(0, 0.1, 1))
			_arc(st, Vector3(0, 0.32, 0), 1.56, 0.2, TAU - 0.2, 0.055, UP, base, crest, arc_segments)
			_arc(st, Vector3(0, 0.36, 0), 1.18, 0.94, 4.5, 0.04, UP, crest, base, arc_segments)
		4:
			_arc(st, Vector3(0, 0.44, 0), 1.68, 0.42, 3.75, 0.16, UP, base, crest, arc_segments)
			_arc(st, Vector3(0, 0.46, 0), 1.68, 4.35, 8.0, 0.11, UP, crest, base, arc_segments)
			_arc(st, Vector3(0, 1.55, 0), 1.2, -0.2, 2.25, 0.1, Vector3(0, 0, 1), base, crest, 8)
			_arc(st, Vector3(0, 1.55, 0), 1.2, 2.82, 5.25, 0.075, Vector3(0, 0, 1), crest, base, 8)
			var blades := 6 if low else 10
			for i in blades:
				var a := TAU * float(i) / float(blades)
				var radial := Vector3(cos(a), 0, sin(a))
				var y := 0.54 + 0.16 * float(i % 4)
				var side := Vector3(-sin(a), 0, cos(a))
				_blade(st, radial * 1.16 + Vector3(0, y, 0), radial * 1.92 + Vector3(0, y + 1.38 + 0.2 * float(i % 3), 0),
					0.17, base, crest, side)
			for i in 4:
				var a := PI * 0.25 + PI * 0.5 * float(i)
				var radial := Vector3(cos(a), 0, sin(a))
				_blade(st, radial * 0.35 + Vector3(0, 0.18, 0), radial * 1.32 + Vector3(0, 2.92, 0),
					0.14, base, crest, Vector3(-sin(a), 0, cos(a)))
	var mesh := st.commit()
	if mesh != null:
		mesh.surface_set_material(0, null)
	return mesh


func _blade(st: SurfaceTool, start: Vector3, tip: Vector3, width: float, base: Color,
		crest: Color, normal: Vector3) -> void:
	var axis := tip - start
	if axis.length_squared() < 0.0001:
		return
	var across := axis.cross(normal).normalized() * width
	if across.length_squared() < 0.0001:
		across = axis.cross(Vector3.RIGHT).normalized() * width
	var mid := start + axis * 0.34
	var a := start
	var b := mid + across
	var c := mid - across
	var d := tip
	var ca := Color(base, base.a * 0.42)
	var cb := Color(crest, crest.a * 0.92)
	var cc := Color(base, base.a * 0.88)
	var cd := Color(crest, crest.a * 0.08)
	for vertex: Array in [[a, ca], [b, cb], [c, cc], [a, ca], [c, cc], [b, cb],
			[c, cc], [d, cd], [b, cb]]:
		st.set_color(vertex[1])
		st.add_vertex(vertex[0])


func _arc(st: SurfaceTool, center: Vector3, arc_radius: float, start_angle: float, end_angle: float,
		width: float, normal: Vector3, base: Color, crest: Color, segments: int) -> void:
	var u := Vector3.RIGHT
	if absf(normal.dot(u)) > 0.9:
		u = Vector3.FORWARD
	u = normal.cross(u).normalized()
	var v := normal.cross(u).normalized()
	var steps := maxi(3, segments)
	for i in steps:
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		var a0 := lerpf(start_angle, end_angle, t0)
		var a1 := lerpf(start_angle, end_angle, t1)
		var dir0 := u * cos(a0) + v * sin(a0)
		var dir1 := u * cos(a1) + v * sin(a1)
		var w := width
		var p0 := center + dir0 * (arc_radius - w)
		var p1 := center + dir0 * (arc_radius + w)
		var p2 := center + dir1 * (arc_radius - w)
		var p3 := center + dir1 * (arc_radius + w)
		var fade0 := 0.32 + 0.68 * sin(t0 * PI)
		var fade1 := 0.32 + 0.68 * sin(t1 * PI)
		var c0 := Color(base.lerp(crest, t0 * 0.4), base.a * fade0)
		var c1 := Color(base.lerp(crest, t1 * 0.4), base.a * fade1)
		for vertex: Array in [[p0, c0], [p1, c0], [p2, c1], [p1, c0], [p3, c1], [p2, c1]]:
			st.set_color(vertex[1])
			st.add_vertex(vertex[0])
