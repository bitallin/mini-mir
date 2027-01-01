extends MeshInstance3D

# One batch per cast. Local +Z follows the locked aim, X is its perpendicular.
const TINT := {
	"monster.bishop_morgen": Color("52fbd8"), "monster.mire_matriarch": Color("ff4283"),
	"monster.forge_tyrant": Color("ff621d"), "monster.frost_duchess": Color("56d8ff"),
	"monster.abyss_moonlord": Color("c56aff"),
}
var elapsed := -1.0
var orbit := false
var surface := SurfaceTool.new()
var ink: Color


func cast(template: String, state: Dictionary, low: bool) -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var aim := Vector3(float(state.get("aim_x", 1)), 0, float(state.get("aim_z", 0))).normalized()
	global_position = Vector3(state.x, 0.08, state.z) + aim * float(state.get("offset", 0))
	rotation.y = atan2(aim.x, aim.z)
	var radius := float(state.get("radius_m", 2))
	var pattern := String(state.get("pattern", ""))
	ink = TINT[template]
	orbit = template == "monster.abyss_moonlord" and state.get("shape", "") == "ring"
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var arms := 8 if pattern == "star" else 4
	var count := 3 if low else 5
	match pattern:
		"lane", "cross", "star":
			if pattern == "lane":
				arms = 1
			for arm in arms:
				var axis := Vector3.BACK.rotated(Vector3.UP, TAU * arm / arms)
				if template == "monster.forge_tyrant":
					var prev := axis * 0.54
					for i in 9:
						var next := axis * radius * (0.21 + 0.094 * i) + axis.cross(Vector3.UP) * (0.14 if i % 2 else -0.14)
						_splinter(prev, next - prev, 0.13 - i * 0.009)
						prev = next
				for j in count:
					var p := axis * radius * (0.28 + 0.64 * j / (count - 1))
					if template == "monster.bishop_morgen":
						# Reliquary spires with a suspended transverse bar.
						_splinter(p, Vector3.UP * (1.1 + j * 0.18), 0.087)
						_splinter(p + Vector3.UP * 0.73 - Vector3.RIGHT * 0.21, Vector3.RIGHT * 0.42, 0.046)
					elif template == "monster.forge_tyrant":
						_splinter(p, axis * 0.27 + Vector3.UP * (0.95 + 0.7 * (j % 2)), 0.22)
						_splinter(p + Vector3.UP * 1.5, Vector3.UP * 0.25, 0.052)
					else:
						_splinter(p, axis * 0.35 + Vector3.UP * 1.4, 0.125)
		"wings":
			for side in [-1, 1]:
				for j in count * 2:
					var angle := lerpf(-1.13, 1.13, float(j) / (count * 2 - 1))
					var axis := Vector3(side * cos(angle), 0, sin(angle))
					var p := axis * radius * 0.7
					for i in 3:
						_splinter(p + axis * i * 0.23, axis * 0.43 + Vector3.UP * (1.7 - 0.45 * i), 0.094)
		_:
			var ring: bool = state.get("shape", "") == "ring"
			var moon := template == "monster.abyss_moonlord"
			var n := count * (4 if ring else 2)
			for j in n:
				var angle := TAU * j / n if ring else lerpf(-0.34, 0.34, float(j) / (n-1))
				var axis := Vector3.BACK.rotated(Vector3.UP, angle)
				var p := axis * radius * (0.41 if pattern == "pool" else 0.84)
				if moon:
					# Broken arcs sweep around the outer rim, leaving the inner lane open.
					if ring and j % 2 == 0:
						var prev := p
						for k in range(1, 7):
							var t := float(k) / 6.0
							var next := p.rotated(Vector3.UP, t * 1.86 * TAU / n) + Vector3.UP * t * t * 1.27
							_splinter(prev, next - prev, 0.185 - 0.15 * t)
							prev = next
					elif not ring:
						_splinter(p, Vector3.UP * 1.16, 0.14)
				elif template == "monster.mire_matriarch":
					_splinter(p, -axis * 0.32 + Vector3.UP * (0.65 + 0.51 * (j % 2)), 0.18)
					_splinter(p + Vector3.UP * 1.23, Vector3.UP * 0.28, 0.11)
				else:
					_splinter(p, Vector3.UP * 1.1, 0.13)
				if pattern in ["blight", "eclipse"] and j % 3 == 0:
					_splinter(axis * radius * 0.2, Vector3.UP * 0.82, 0.11)
	mesh = surface.commit()
	surface.clear()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = mat
	charge(state)


func _splinter(p: Vector3, delta: Vector3, width: float) -> void:
	var axis := delta.normalized()
	var across := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.RIGHT).normalized() * width
	var mid := p + delta * 0.29
	var light := ink.lerp(Color.WHITE, 0.64)
	for j in 4:
		var a := mid + across.rotated(axis, j * PI / 2)
		var b := mid + across.rotated(axis, (j + 1) * PI / 2)
		for v in [p, a, b, a, b, p + delta]:
			surface.set_color(light if v == p else (ink if v == a or v == b else Color(ink, 0.04)))
			surface.add_vertex(v)


func charge(state: Dictionary) -> void:
	var t := 1.0 - float(state.get("warning", 0)) / maxf(1.0, float(state.get("warning_total", 1)))
	scale.y = 0.035 + 0.2 * t * t
	material_override.albedo_color.a = 0.24 + t * 0.32


func strike() -> void:
	elapsed = 0.0


func _process(delta: float) -> void:
	if elapsed < 0.0:
		return
	elapsed += delta
	var t := minf(1.0, elapsed / 0.43)
	if orbit:
		rotation.y += delta * 1.65
	scale.y = 0.23 + 0.93 * sin(minf(1.0, t * 2.7) * PI / 2)
	material_override.albedo_color.a = 1.0 - smoothstep(0.18, 1.0, t)
	if t >= 1.0:
		queue_free()
