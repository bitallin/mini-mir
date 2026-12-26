extends Node3D

# Standalone visual-effects layer for the attack debug lab. It uses the same
# shaders and data tables as the online CombatStage (skill_fx / weapon_trail /
# impact / ring / afterimage / sampled blade trail) but runs entirely on the
# lab's manual simulation clock so slow-motion, pause and frame stepping stay
# deterministic. It never touches gameplay rules; the lab drives it from
# DebugCombatSim events and Attack Cycle phases.

const SKILL_FX = preload("res://combat/combat_skill_fx.gd")
const FEEL = preload("res://combat/combat_feel.gd")
const ATTACK_CATALOG = preload("res://combat/combat_attack_catalog.gd")
const SKILL_SHADER = preload("res://combat/combat_skill_fx.gdshader")
const TRAIL_SHADER = preload("res://combat/combat_weapon_trail.gdshader")
const IMPACT_SHADER = preload("res://combat/combat_impact.gdshader")
const RING_SHADER = preload("res://combat/combat_ring.gdshader")

var enabled := true
var sim_time := 0.0
var camera: Camera3D
var _quad_mesh: QuadMesh
var _impact_mesh: QuadMesh
var _spark_mesh: BoxMesh
var _trail_meshes: Dictionary = {}
var _quads: Array[Dictionary] = []
var _trails: Array[Dictionary] = []
var _pending_trails: Array[Dictionary] = []
var _impacts: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _ghosts: Array[Dictionary] = []
var _sparks: Array[Dictionary] = []
var _floats: Array[Dictionary] = []
var _auras: Dictionary = {}
var _seed := 0
var _font: SystemFont
var _float_count := 0


func _ready() -> void:
	_quad_mesh = QuadMesh.new()
	_quad_mesh.size = Vector2(2.0, 2.0)
	_impact_mesh = QuadMesh.new()
	_impact_mesh.size = Vector2(2.0, 2.0)
	_spark_mesh = BoxMesh.new()
	_spark_mesh.size = Vector3(0.07, 0.07, 0.27)
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "WenQuanYi Micro Hei", "sans-serif"])
	_font.font_weight = 700


func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		for node in _transient_nodes():
			if is_instance_valid(node):
				node.queue_free()
		_quads.clear()
		_trails.clear()
		_pending_trails.clear()
		_impacts.clear()
		_rings.clear()
		_ghosts.clear()
		_sparks.clear()
		_floats.clear()
	for key: Variant in _auras.keys():
		var node: Node3D = _auras[key]["node"]
		if is_instance_valid(node):
			node.visible = false


func _transient_nodes() -> Array[Node]:
	var nodes: Array[Node] = []
	for entry in _quads:
		nodes.append(entry["node"])
	for entry in _trails:
		nodes.append(entry["node"])
	for entry in _impacts:
		nodes.append(entry["node"])
	for entry in _rings:
		nodes.append(entry["node"])
	for entry in _ghosts:
		nodes.append(entry["node"])
	for entry in _sparks:
		nodes.append(entry["node"])
	for entry in _floats:
		nodes.append(entry["node"])
	return nodes


func clear() -> void:
	for node in _transient_nodes():
		if is_instance_valid(node):
			node.queue_free()
	_quads.clear()
	_trails.clear()
	_pending_trails.clear()
	_impacts.clear()
	_rings.clear()
	_ghosts.clear()
	_sparks.clear()
	_floats.clear()


# --- public primitives ------------------------------------------------------

func set_aura(id: String, active: bool, style: int, radius: float, visual: Dictionary) -> void:
	if active and not _auras.has(id):
		var node := MeshInstance3D.new()
		node.mesh = _quad_mesh
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material := ShaderMaterial.new()
		material.shader = SKILL_SHADER
		var seed_value := float(_seed % 97) * 0.37 + 0.21
		_seed += 1
		material.set_shader_parameter("mode", SKILL_FX.MODE_AURA)
		material.set_shader_parameter("style", style)
		material.set_shader_parameter("age", 0.0)
		material.set_shader_parameter("time", sim_time)
		material.set_shader_parameter("seed", seed_value)
		material.set_shader_parameter("radius_m", radius)
		material.set_shader_parameter("tint_a", visual.get("tint_a", Color("#ff8a2a")))
		material.set_shader_parameter("tint_b", visual.get("tint_b", Color("#fff0b0")))
		material.set_shader_parameter("accent", visual.get("accent", Color("#c9310d")))
		if style == SKILL_FX.AURA_TRANCE:
			material.set_shader_parameter("tint_a", Color("#ff5f3a"))
			material.set_shader_parameter("tint_b", Color("#ffd27a"))
			material.set_shader_parameter("accent", Color("#701c0e"))
		node.material_override = material
		var extent := radius * 1.18
		var basis := Basis()
		basis.x = Vector3(0.0, 0.0, 1.0) * extent
		basis.y = Vector3(1.0, 0.0, 0.0) * extent
		basis.z = Vector3(0.0, 1.0, 0.0)
		node.transform = Transform3D(basis, Vector3(0.0, 0.078, 0.0))
		add_child(node)
		_auras[id] = {"node": node, "mat": material, "seed": seed_value}
	if _auras.has(id):
		var aura: Dictionary = _auras[id]
		var aura_node: MeshInstance3D = aura["node"]
		if is_instance_valid(aura_node):
			aura_node.visible = active and enabled


func place_aura(id: String, position: Vector3) -> void:
	if not _auras.has(id):
		return
	var node: MeshInstance3D = _auras[id]["node"]
	if is_instance_valid(node):
		node.position = Vector3(position.x, 0.078, position.z)


func spawn_skill_quad(mode: int, style: int, center: Vector3, dir: Vector2, half_w: float, half_len: float,
		params: Dictionary, life: float, delay: float, visual: Dictionary) -> void:
	if not enabled:
		return
	var node := MeshInstance3D.new()
	node.mesh = _quad_mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = SKILL_SHADER
	var seed_value := float(_seed % 97) * 0.37 + 0.13
	_seed += 1
	material.set_shader_parameter("mode", mode)
	material.set_shader_parameter("style", style)
	material.set_shader_parameter("age", 0.0)
	material.set_shader_parameter("time", sim_time)
	material.set_shader_parameter("seed", seed_value)
	material.set_shader_parameter("intensity", 1.0)
	material.set_shader_parameter("tint_a", visual.get("tint_a", Color("#ffb066")))
	material.set_shader_parameter("tint_b", visual.get("tint_b", Color("#fff0c8")))
	material.set_shader_parameter("accent", visual.get("accent", Color("#b8451c")))
	for key: Variant in params.keys():
		material.set_shader_parameter(String(key), params[key])
	node.material_override = material
	var d := dir.normalized() if dir.length_squared() > 0.001 else Vector2(1.0, 0.0)
	var basis := Basis()
	basis.x = Vector3(-d.y, 0.0, d.x) * half_w
	basis.y = Vector3(d.x, 0.0, d.y) * half_len
	basis.z = Vector3(0.0, 1.0, 0.0)
	var height := 0.075 + 0.006 * float(_quads.size() % 4)
	node.transform = Transform3D(basis, Vector3(center.x, height, center.z))
	node.visible = delay <= 0.0001
	add_child(node)
	_quads.append({"node": node, "mat": material, "age": 0.0, "life": maxf(0.05, life),
		"delay": maxf(0.0, delay), "seed": seed_value, "mode": mode})


func spawn_burst(center: Vector3, style: int, radius: float, life: float, visual: Dictionary) -> void:
	var safe_radius := maxf(0.2, radius)
	spawn_skill_quad(SKILL_FX.MODE_BURST, style, Vector3(center.x, 0.0, center.z), Vector2(1.0, 0.0),
		safe_radius * 1.16, safe_radius * 1.16, {"radius_m": safe_radius, "inner_ratio": 0.2}, life, 0.0, visual)


func _trail_mesh(kind: String, half_angle_rad: float) -> ArrayMesh:
	var key := "%s_%d" % [kind, roundi(rad_to_deg(half_angle_rad) * 2.0)]
	if _trail_meshes.has(key):
		return _trail_meshes[key] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if kind == "line":
		var segments := 16
		for i in range(segments + 1):
			var t := float(i) / float(segments)
			var taper := pow(sin(t * PI), 0.65)
			for edge in 2:
				st.set_uv(Vector2(t, float(edge)))
				st.add_vertex(Vector3((float(edge) - 0.5) * taper, t, 0.0))
		for i in segments:
			var a := i * 2
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + 2)
			st.add_index(a + 1)
			st.add_index(a + 3)
			st.add_index(a + 2)
	else:
		var segments := 30
		var inner := 0.62
		for i in range(segments + 1):
			var t := float(i) / float(segments)
			var angle := lerpf(-half_angle_rad, half_angle_rad, t)
			for edge in 2:
				var r := inner if edge == 0 else 1.0
				var z := (0.14 if edge == 1 else -0.04) * sin(angle) + (0.04 if edge == 1 else 0.0)
				st.set_uv(Vector2(t, float(edge)))
				st.add_vertex(Vector3(sin(angle) * r, cos(angle) * r, z))
		for i in segments:
			var a := i * 2
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + 2)
			st.add_index(a + 1)
			st.add_index(a + 3)
			st.add_index(a + 2)
	st.generate_normals()
	var mesh := st.commit() as ArrayMesh
	_trail_meshes[key] = mesh
	return mesh


func spawn_trail(params: Dictionary) -> void:
	if not enabled:
		return
	var copy := params.duplicate()
	copy["delay"] = maxf(0.0, float(copy.get("delay", 0.0)))
	if float(copy["delay"]) > 0.012:
		_pending_trails.append(copy)
	else:
		_launch_trail(copy)


func _launch_trail(params: Dictionary) -> void:
	if not enabled:
		return
	var kind := String(params.get("kind", "arc"))
	var dir: Vector2 = params.get("dir", Vector2(1, 0))
	if dir.length_squared() < 0.0001:
		dir = Vector2(1, 0)
	dir = dir.normalized()
	var origin_xz: Vector3 = params.get("origin", Vector3.ZERO)
	var half_angle := maxf(0.08, float(params.get("half_angle", 1.1)))
	var range_m := maxf(0.6, float(params.get("range", 1.9)))
	var width_m := maxf(0.2, float(params.get("width", 0.5)))
	var life := maxf(0.08, float(params.get("life", 0.26)))
	var height := float(params.get("height", 1.02))
	var node := MeshInstance3D.new()
	node.mesh = _trail_mesh(kind, half_angle)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = TRAIL_SHADER
	material.set_shader_parameter("shape", 1.0 if kind == "line" else 0.0)
	material.set_shader_parameter("age", 0.0)
	material.set_shader_parameter("flip", float(params.get("flip", 0.0)))
	material.set_shader_parameter("intensity", float(params.get("intensity", 1.0)))
	var colors: Array = params.get("colors", [Color("#ffb066"), Color("#fff2cc"), Color("#b8451c")])
	material.set_shader_parameter("tint_a", colors[0])
	material.set_shader_parameter("tint_b", colors[1])
	material.set_shader_parameter("accent", colors[2])
	node.material_override = material
	var forward := Vector3(dir.x, 0.0, dir.y)
	var lateral := Vector3(-dir.y, 0.0, dir.x)
	var origin := Vector3(origin_xz.x, 0.0, origin_xz.z) + Vector3.UP * height + forward * 0.08
	var basis := Basis()
	if kind == "line":
		basis.x = Vector3.UP * (0.55 + width_m * 0.75)
		basis.y = forward * range_m
		basis.z = lateral * range_m
	else:
		var tilt := float(params.get("tilt", 0.2))
		basis.x = lateral * range_m + Vector3.UP * (tilt * range_m)
		basis.y = forward * range_m
		basis.z = Vector3.UP * range_m
	node.transform = Transform3D(basis, origin)
	add_child(node)
	_trails.append({"node": node, "mat": material, "age": 0.0, "life": life})


func spawn_impact(point: Vector3, colors: Array, size := 0.9, life := 0.22, intensity := 1.0) -> void:
	if not enabled or _impact_mesh == null:
		return
	var node := MeshInstance3D.new()
	node.mesh = _impact_mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = IMPACT_SHADER
	material.set_shader_parameter("tint_a", colors[0])
	material.set_shader_parameter("tint_b", colors[1])
	material.set_shader_parameter("accent", colors[2])
	material.set_shader_parameter("age", 0.0)
	material.set_shader_parameter("seed", float(_seed) * 1.37)
	material.set_shader_parameter("intensity", intensity)
	node.material_override = material
	add_child(node)
	var basis := Basis.IDENTITY
	if camera != null and is_instance_valid(camera):
		basis = camera.global_transform.basis.orthonormalized()
	node.global_transform = Transform3D(basis, point)
	_impacts.append({"node": node, "mat": material, "age": 0.0, "life": life, "size": size})


func spawn_ring(world_pos: Vector3, tint: Color, start_scale: float, end_scale: float, life: float,
		with_pulse := true, fill := 0.0) -> void:
	if not enabled:
		return
	var material := ShaderMaterial.new()
	material.shader = RING_SHADER
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("radius", 0.38)
	material.set_shader_parameter("width", 0.05)
	material.set_shader_parameter("pulse", 0.0)
	material.set_shader_parameter("fill", fill)
	material.set_shader_parameter("opacity", 1.0)
	var node := MeshInstance3D.new()
	node.mesh = _quad_mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = Vector3(world_pos.x, 0.078, world_pos.z)
	node.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	node.scale = Vector3.ONE * start_scale
	add_child(node)
	_rings.append({"node": node, "mat": material, "age": 0.0, "life": maxf(0.05, life),
		"start_scale": start_scale, "end_scale": end_scale, "pulse": with_pulse})


func spawn_ghost(actor: Variant, tint: Color, life := 0.3, offset_world := Vector3.ZERO) -> void:
	if not enabled or actor == null or not is_instance_valid(actor):
		return
	var made: Dictionary = actor.create_afterimage(tint)
	if made.is_empty():
		return
	var node: Node3D = made["node"]
	var material: ShaderMaterial = made["material"]
	add_child(node)
	var model: Node3D = actor.model
	if model != null and is_instance_valid(model):
		node.global_transform = model.global_transform
	else:
		node.global_transform = (actor as Node3D).global_transform
	node.position += offset_world
	material.set_shader_parameter("alpha", 0.55)
	_ghosts.append({"node": node, "mat": material, "age": 0.0, "life": maxf(0.08, life)})


func spawn_sparks(point: Vector3, count := 7) -> void:
	if not enabled:
		return
	for _i in count:
		_seed += 1
		var angle := float(_seed) * 2.39996
		var vertical := 0.45 + float(_seed % 5) * 0.22
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color("#ffd27a").lerp(Color("#fff7df"), float(_seed % 3) * 0.33)
		material.emission_enabled = true
		material.emission = material.albedo_color
		material.emission_energy_multiplier = 3.4
		var node := MeshInstance3D.new()
		node.mesh = _spark_mesh
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.position = point
		node.rotation = Vector3(0.4 * float(_seed % 5), angle, 0.5 * float(_seed % 3))
		add_child(node)
		_sparks.append({
			"node": node, "age": 0.0, "life": 0.26 + 0.05 * float(_seed % 3),
			"velocity": Vector3(cos(angle) * (1.4 + float(_seed % 3) * 0.3), vertical, sin(angle) * (1.4 + float(_seed % 4) * 0.25)),
		})


func spawn_float(world_pos: Vector3, text: String, tint: Color, big := false) -> void:
	if not enabled:
		return
	_float_count += 1
	var node := Label3D.new()
	node.font = _font
	node.text = text
	node.font_size = 72 if big else 56
	node.pixel_size = 0.0058
	node.modulate = tint
	node.outline_size = 14
	node.outline_modulate = Color(0.06, 0.04, 0.03, 0.95)
	node.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	node.no_depth_test = true
	node.fixed_size = false
	node.position = world_pos + Vector3(0.28 * float(_float_count % 2), 0.0, 0.0)
	add_child(node)
	_floats.append({"node": node, "age": 0.0, "life": 0.85, "base": node.position})


# --- high-level skill / hit staging ----------------------------------------

func _colors_for(skill_id: String, visual: Dictionary) -> Array:
	if FEEL.SKILL_TRAIL_COLORS.has(skill_id):
		var raw: Array = FEEL.SKILL_TRAIL_COLORS[skill_id]
		return [raw[0], raw[1], raw[2]]
	return [visual.get("tint_a", Color("#ffb066")), visual.get("tint_b", Color("#fff0c8")),
		visual.get("accent", Color("#b8451c"))]


func on_cast_start(profile: Dictionary, origin: Vector3, dir: Vector2, visual: Dictionary) -> void:
	if not enabled:
		return
	var skill_id := String(profile.get("skill_id", ""))
	var skill_def: Dictionary = profile.get("skill_def", {})
	if String(profile.get("effect", "")) == "dash":
		var dash_dist := float(skill_def.get("dash_distance_m", 3.2))
		var dash_width := maxf(0.8, float(skill_def.get("dash_hit_radius_m", 1.3)) * 0.9)
		var center := origin + Vector3(dir.x, 0.0, dir.y) * dash_dist * 0.5
		spawn_skill_quad(SKILL_FX.MODE_LINE, SKILL_FX.LINE_DASH, center, dir, dash_width, dash_dist * 0.5,
			{"length_m": dash_dist, "width_m": dash_width}, 0.78, 0.0, visual)
		spawn_sparks(origin + Vector3(dir.x, 0.0, dir.y) * 1.0 + Vector3.UP * 0.7, 6)
	if skill_id == "skill.fire_sword":
		spawn_ring(origin, Color("#ff9b4a"), 0.6, 2.4, 0.4, true, 0.08)


func on_impact(profile: Dictionary, origin: Vector3, dir: Vector2, actor: Variant, hit: bool,
		imbued := false) -> void:
	if not enabled:
		return
	var skill_id := String(profile.get("skill_id", ""))
	var skill_def: Dictionary = profile.get("skill_def", {})
	var visual := SKILL_FX.visual(skill_id)
	var colors := _colors_for(skill_id, visual)
	var forward := Vector3(dir.x, 0.0, dir.y)
	var target_point := origin + forward * 1.85
	if profile.get("is_utility", false):
		spawn_burst(origin, SKILL_FX.BURST_WARD, float(visual.get("burst_radius", 1.35)), 0.55, visual)
		spawn_ring(origin, Color("#ffd27a"), 0.7, 3.4, 0.5, true, 0.15)
		spawn_float(origin + Vector3.UP * 2.35, "守夜壁垒", Color("#ffd27a"), true)
		return
	if skill_id.is_empty():
		if imbued:
			spawn_burst(origin, SKILL_FX.BURST_FIRE, 1.8, 0.5, SKILL_FX.visual("skill.fire_sword"))
			spawn_ring(origin, Color("#ff9a3c"), 0.8, 4.2, 0.45, true, 0.18)
			spawn_sparks(target_point + Vector3.UP * 1.0, 10)
			spawn_float(target_point + Vector3.UP * 2.15, "烈火引爆", Color("#ffb066"), true)
		if hit:
			var wcol := [Color("#ffc078"), Color("#fff3d4"), Color("#b55a22")]
			spawn_impact(target_point + Vector3.UP * 1.1, wcol, 1.05, 0.24, 1.3)
			spawn_sparks(target_point + Vector3.UP * 0.9, 9)
			spawn_float(target_point + Vector3.UP * 1.95, "-128", Color("#f3cd7c"))
		return
	match skill_id:
		"skill.fire_sword":
			spawn_burst(origin, SKILL_FX.BURST_FIRE, 1.0, 0.45, visual)
			spawn_float(origin + Vector3.UP * 2.3, "烈火附刃", Color("#ff9b54"), true)
		"skill.flame_wheel":
			var params := {"range_m": float(skill_def.get("range_m", 2.4)), "half_angle": deg_to_rad(float(skill_def.get("half_angle_deg", 75.0))), "inner_ratio": 0.24}
			spawn_skill_quad(SKILL_FX.MODE_ARC, int(visual.get("style", SKILL_FX.ARC_FLAME)), origin, dir,
				float(params.range_m) * 1.08, float(params.range_m) * 1.08, params, float(visual.get("life", 0.46)), 0.0, visual)
			spawn_burst(origin, SKILL_FX.BURST_FIRE, 1.15, 0.4, visual)
			spawn_ring(origin, Color("#ff9a3c"), 0.7, 3.8, 0.42, true, 0.16)
			spawn_sparks(target_point + Vector3.UP * 0.9, 7)
		"skill.moon_cleave":
			var params := {"range_m": float(skill_def.get("range_m", 2.0)), "half_angle": deg_to_rad(float(skill_def.get("half_angle_deg", 65.0))), "inner_ratio": 0.26}
			spawn_skill_quad(SKILL_FX.MODE_ARC, int(visual.get("style", SKILL_FX.ARC_SHADOW)), origin, dir,
				float(params.range_m) * 1.1, float(params.range_m) * 1.1, params, float(visual.get("life", 0.3)), 0.0, visual)
			spawn_burst(origin, SKILL_FX.BURST_WARD, 0.9, 0.3, visual)
			spawn_sparks(target_point + Vector3.UP * 0.9, 5)
		"skill.half_moon":
			var params := {"range_m": float(skill_def.get("range_m", 2.2)), "half_angle": deg_to_rad(float(skill_def.get("half_angle_deg", 115.0))), "inner_ratio": 0.24}
			spawn_skill_quad(SKILL_FX.MODE_ARC, int(visual.get("style", SKILL_FX.ARC_HALF_MOON)), origin, dir,
				float(params.range_m) * 1.1, float(params.range_m) * 1.1, params, float(visual.get("life", 0.56)), 0.0, visual)
			spawn_ring(origin, Color("#6fd2ff"), 0.8, 4.3, 0.45, true, 0.14)
			spawn_sparks(target_point + Vector3.UP * 0.9, 7)
			spawn_ghost(actor, colors[1].lerp(colors[0], 0.4), 0.32, -forward * 0.5)
		"skill.pierce_thrust":
			var range_m := float(skill_def.get("range_m", 3.2))
			var width := float(skill_def.get("line_width_m", 0.9))
			var center := origin + forward * range_m * 0.5
			spawn_skill_quad(SKILL_FX.MODE_LINE, int(visual.get("style", SKILL_FX.LINE_PIERCE)), center, dir,
				width * 1.3, range_m * 0.5, {"length_m": range_m, "width_m": width}, float(visual.get("life", 0.52)), 0.0, visual)
			spawn_burst(origin, SKILL_FX.BURST_WARD, 0.85, 0.28, visual)
			spawn_sparks(origin + forward * range_m * 0.75 + Vector3.UP * 0.8, 6)
		"skill.sky_cleave":
			var range_m := float(skill_def.get("range_m", 3.2))
			var width := float(skill_def.get("line_width_m", 1.3))
			var center := origin + forward * range_m * 0.5
			spawn_skill_quad(SKILL_FX.MODE_LINE, int(visual.get("style", SKILL_FX.LINE_SKY)), center, dir,
				width * 1.35, range_m * 0.5, {"length_m": range_m, "width_m": width}, float(visual.get("life", 0.72)), 0.0, visual)
			# Strong vertical gold-white cleave ribbon: the signature "open sky" cut.
			spawn_trail({"kind": "line", "origin": origin, "dir": dir, "half_angle": 0.12,
				"range": range_m, "width": width * 1.12, "life": 0.42, "colors": colors,
				"intensity": 1.6, "height": 0.06})
			spawn_burst(origin, SKILL_FX.BURST_WARD, float(visual.get("burst_radius", 1.7)), 0.55, visual)
			spawn_ring(origin, Color("#ffd58a"), 0.7, 4.4, 0.45, true, 0.16)
			spawn_sparks(origin + forward * range_m * 0.45 + Vector3.UP * 1.0, 14)
			spawn_ghost(actor, Color("#ffe2a6"), 0.34, -forward * 0.6)
		"skill.sun_chase":
			var range_m := float(skill_def.get("range_m", 5.0))
			var width := float(skill_def.get("line_width_m", 1.2))
			var center := origin + forward * range_m * 0.5
			spawn_skill_quad(SKILL_FX.MODE_LINE, int(visual.get("style", SKILL_FX.LINE_SUN)), center, dir,
				width * 1.35, range_m * 0.5, {"length_m": range_m, "width_m": width}, float(visual.get("life", 0.86)), 0.0, visual)
			# Forward sword-qi lane: a tapered flame ribbon that runs the full
			# server range along the aim axis, so the wave reads as linear travel.
			spawn_trail({"kind": "line", "origin": origin, "dir": dir, "half_angle": 0.10,
				"range": range_m, "width": width * 0.9, "life": 0.52, "colors": colors,
				"intensity": 1.5, "height": 0.05})
			var far := origin + forward * range_m * 0.92
			var far_radius := float(visual.get("burst_radius", 1.5))
			spawn_burst(far, SKILL_FX.BURST_FIRE, far_radius * 0.62, 0.62, visual)
			spawn_sparks(origin + forward * range_m * 0.8 + Vector3.UP * 0.8, 12)
			spawn_ghost(actor, Color("#ffbf80"), 0.34, -forward * 0.6)
		"skill.wild_charge":
			spawn_burst(origin, SKILL_FX.BURST_FIRE, float(visual.get("burst_radius", 1.5)), 0.56, visual)
			spawn_ring(origin, Color("#ffb066"), 0.6, 3.6, 0.52, true, 0.12)
			spawn_sparks(target_point + Vector3.UP * 0.9, 9)
			spawn_float(target_point + Vector3.UP * 2.5, "眩晕", Color("#ffe08a"), true)
		_:
			spawn_impact(target_point + Vector3.UP * 1.1, colors, 0.85, 0.22, 1.0)
	if hit and skill_id != "skill.fire_sword":
		spawn_impact(target_point + Vector3.UP * 1.1, colors, 0.8, 0.22, 1.05)
		spawn_ghost(actor, colors[1].lerp(colors[0], 0.35), 0.24, -forward * 0.35)


func on_fire_blade_proc(info: Dictionary, origin: Vector3, target: Vector3, actor: Variant) -> void:
	if not enabled:
		return
	var fire := SKILL_FX.visual("skill.fire_sword")
	spawn_burst(target, SKILL_FX.BURST_FIRE, 1.8, 0.5, fire)
	spawn_ring(target, Color("#ff9a3c"), 0.8, 4.2, 0.48, true, 0.18)
	spawn_sparks(target + Vector3.UP * 1.0, 10)
	spawn_float(target + Vector3.UP * 2.2, "烈火引爆", Color("#ffb066"), true)
	var forward := target - origin
	forward.y = 0.0
	spawn_ghost(actor, Color("#ffb066"), 0.28, -forward.normalized() * 0.45 if forward.length_squared() > 0.01 else Vector3.ZERO)


# --- manual clock -----------------------------------------------------------

func advance(delta: float, time_now: float) -> void:
	sim_time = time_now
	if not _pending_trails.is_empty():
		var waiting: Array[Dictionary] = []
		for entry in _pending_trails:
			entry["delay"] = float(entry["delay"]) - delta
			if float(entry["delay"]) <= 0.0:
				_launch_trail(entry)
			else:
				waiting.append(entry)
		_pending_trails = waiting
	if delta > 0.0:
		var kept_quads: Array[Dictionary] = []
		for entry in _quads:
			if float(entry["delay"]) > 0.0:
				entry["delay"] = float(entry["delay"]) - delta
				if float(entry["delay"]) <= 0.0:
					(entry["node"] as Node3D).visible = true
				kept_quads.append(entry)
				continue
			var age := float(entry["age"]) + delta / float(entry["life"])
			entry["age"] = age
			var node: MeshInstance3D = entry["node"]
			if age >= 1.0:
				if is_instance_valid(node):
					node.queue_free()
				continue
			if is_instance_valid(node):
				var mat: ShaderMaterial = entry["mat"]
				mat.set_shader_parameter("age", clampf(age, 0.0, 1.0))
				mat.set_shader_parameter("time", time_now + float(entry["seed"]))
			kept_quads.append(entry)
		_quads = kept_quads
		var kept_trails: Array[Dictionary] = []
		for entry in _trails:
			var age := float(entry["age"]) + delta / float(entry["life"])
			entry["age"] = age
			var node: MeshInstance3D = entry["node"]
			if age >= 1.0:
				if is_instance_valid(node):
					node.queue_free()
				continue
			if is_instance_valid(node):
				(entry["mat"] as ShaderMaterial).set_shader_parameter("age", clampf(age, 0.0, 1.0))
			kept_trails.append(entry)
		_trails = kept_trails
		var kept_impacts: Array[Dictionary] = []
		for entry in _impacts:
			var age := float(entry["age"]) + delta / float(entry["life"])
			entry["age"] = age
			var node: MeshInstance3D = entry["node"]
			if age >= 1.0:
				if is_instance_valid(node):
					node.queue_free()
				continue
			if is_instance_valid(node):
				var t := clampf(age, 0.0, 1.0)
				var pop := 0.72 + 0.58 * (1.0 - pow(1.0 - minf(1.0, t / 0.45), 2.0))
				node.scale = Vector3.ONE * (float(entry["size"]) * pop)
				(entry["mat"] as ShaderMaterial).set_shader_parameter("age", t)
			kept_impacts.append(entry)
		_impacts = kept_impacts
		var kept_rings: Array[Dictionary] = []
		for entry in _rings:
			var age := float(entry["age"]) + delta / float(entry["life"])
			entry["age"] = age
			var node: MeshInstance3D = entry["node"]
			if age >= 1.0:
				if is_instance_valid(node):
					node.queue_free()
				continue
			if is_instance_valid(node):
				var t := clampf(age, 0.0, 1.0)
				var eased := 1.0 - pow(1.0 - t, 2.2)
				var scale_value := lerpf(float(entry["start_scale"]), float(entry["end_scale"]), eased)
				node.scale = Vector3(scale_value, scale_value, scale_value)
				var mat: ShaderMaterial = entry["mat"]
				mat.set_shader_parameter("pulse", t if bool(entry["pulse"]) else 0.0)
				mat.set_shader_parameter("opacity", 1.0 - smoothstep(0.55, 1.0, t))
			kept_rings.append(entry)
		_rings = kept_rings
		var kept_ghosts: Array[Dictionary] = []
		for entry in _ghosts:
			var age := float(entry["age"]) + delta / float(entry["life"])
			entry["age"] = age
			var node: Node3D = entry["node"]
			if age >= 1.0:
				if is_instance_valid(node):
					node.queue_free()
				continue
			if is_instance_valid(node):
				(entry["mat"] as ShaderMaterial).set_shader_parameter("alpha", 0.55 * pow(1.0 - clampf(age, 0.0, 1.0), 1.35))
			kept_ghosts.append(entry)
		_ghosts = kept_ghosts
		var kept_sparks: Array[Dictionary] = []
		for entry in _sparks:
			var age := float(entry["age"]) + delta
			entry["age"] = age
			var node: MeshInstance3D = entry["node"]
			if age >= float(entry["life"]):
				if is_instance_valid(node):
					node.queue_free()
				continue
			var velocity: Vector3 = entry["velocity"]
			velocity.y -= 4.5 * delta
			entry["velocity"] = velocity
			if is_instance_valid(node):
				node.position += velocity * delta
				node.rotation = node.rotation + Vector3(3.0, 4.5, 2.0) * delta
				var scale_value := maxf(0.05, 1.0 - age / float(entry["life"]))
				node.scale = Vector3.ONE * scale_value
			kept_sparks.append(entry)
		_sparks = kept_sparks
		var kept_floats: Array[Dictionary] = []
		for entry in _floats:
			var age := float(entry["age"]) + delta
			entry["age"] = age
			var node: Label3D = entry["node"]
			if age >= float(entry["life"]):
				if is_instance_valid(node):
					node.queue_free()
				continue
			if is_instance_valid(node):
				var t := clampf(age / float(entry["life"]), 0.0, 1.0)
				node.position = (entry["base"] as Vector3) + Vector3.UP * (0.55 * (1.0 - pow(1.0 - t, 2.0)))
				node.modulate.a = 1.0 - smoothstep(0.65, 1.0, t)
				var pop := 1.0 + 0.28 * (1.0 - smoothstep(0.0, 0.22, t))
				node.scale = Vector3.ONE * pop
			kept_floats.append(entry)
		_floats = kept_floats
	for key: Variant in _auras.keys():
		var aura: Dictionary = _auras[key]
		var mat: ShaderMaterial = aura["mat"]
		mat.set_shader_parameter("time", time_now + float(aura["seed"]))
		mat.set_shader_parameter("intensity", 0.86 + 0.14 * sin(time_now * 4.2 + float(aura["seed"])))
