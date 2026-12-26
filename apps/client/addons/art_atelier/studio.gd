extends SubViewportContainer

const ACTOR = preload("res://combat/combat_actor.gd")
const FX = preload("res://combat/combat_skill_fx.gd")
const SKILL_SHADER = preload("res://combat/combat_skill_fx.gdshader")
const LIGHTS = [
	["ffe5c3", "8dbafc", 1.30, 0.76],
	["b1d6ff", "6969cb", 1.05, 1.1],
	["ff995b", "ffda8a", 1.45, 0.56]
]

var viewport := SubViewport.new()
var world: Node3D
var camera: Camera3D
var actor
var focus: Vector3
var span := 3.25
var yaw := 0.52
var pitch := 0.22
var zoom := 1.0
var composed := false
var fx_node: MeshInstance3D
var fx_start := 0.0
var fx_life := 0.0
var duration := 1.0
var sound := AudioStreamPlayer.new()
var cue_at := -1.0
var last_time := -1.0


func _ready() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	stretch = true
	viewport.own_world_3d = true
	add_child(viewport)
	add_child(sound)
	sound.volume_db = -8.0
	resized.connect(orbit)


func setup(look: Dictionary, rows: Dictionary, entries: Dictionary, solo := "") -> void:
	if world:
		world.free()
	actor = null
	fx_node = null
	sound.stop()
	cue_at = -1.0
	last_time = -1.0
	duration = 1.0
	world = Node3D.new()
	viewport.add_child(world)
	camera = Camera3D.new()
	world.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("151e29")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("b1c2db")
	env.ambient_light_energy = 0.58
	camera.environment = env
	var lights: Array = LIGHTS[int(look.light)]
	if solo.begins_with("lighting."):
		var style: Dictionary = rows[solo].lighting
		lights = [style.get("sun_color","ffe4c4"),style.get("fill_color","cfe0f0"),
			style.get("sun_energy",0.68),style.get("fill_energy",0.16)]
		env.ambient_light_color = Color(style.get("ambient_color","dce8ef"))
		env.ambient_light_energy = float(style.get("ambient_energy",0.42))
	for i in 2:
		var lamp := DirectionalLight3D.new()
		lamp.light_color = Color(lights[i])
		lamp.light_energy = lights[i+2]
		lamp.rotation_degrees = Vector3(-42, 144, 0) if i == 0 else Vector3(-20, -24, 0)
		lamp.shadow_enabled = i == 0
		world.add_child(lamp)
	composed = solo.is_empty()
	var row: Dictionary = rows[solo if solo else look.actor]
	var host: String = row.get("owner", row.id)
	var is_map := host.begins_with("map.")
	var bound := AABB()
	if entries.has(host):
		actor = ACTOR.new()
		world.add_child(actor)
		var cache := {}
		if not actor.build(entries, host, false, cache):
			return
		if not solo and rows[host].kind == "角色":
			for fit in entries[host].attachments:
				if fit.asset == look.weapon:
					actor.attach_weapon(entries, look.weapon, fit, false, cache)
					break
			actor.set_gear_assets(entries, look.gear, false, cache)
		var action: String = row.get("action", look.action if not solo else "idle")
		if actor.anim and not actor.has_action(action):
			action = "idle"
		if row.kind != "骨骼" and actor.anim and actor.has_action(action):
			actor.anim.play(action, 0.0)
			actor.anim.pause()
			duration = maxf(actor.anim.current_animation_length, 0.01)
		var bounds: Dictionary = entries[host].bounds_m
		var lower := Vector3(bounds.min[0],bounds.min[1],bounds.min[2])
		bound = AABB(lower, Vector3(bounds.max[0],bounds.max[1],bounds.max[2])-lower)
		if row.kind == "骨骼":
			_show_bones(actor._skeleton)
	else:
		var instance: Node
		var path: String = rows[host].path
		if path.begins_with("res://"):
			instance = (load(path) as PackedScene).instantiate()
		else:
			var document := GLTFDocument.new()
			var state := GLTFState.new()
			var file := ProjectSettings.globalize_path("res://").path_join("../../"+path)
			if document.append_from_file(file,state) != OK:
				push_warning("无法读取候选 " + path)
				return
			instance = document.generate_scene(state)
		if not instance:
			return
		world.add_child(instance)
		if is_map:
			var stage = preload("res://combat/combat_stage.gd").new()
			stage.map_id = host
			stage._load_style()
			stage._prepare_map_scene(instance)
			stage.free()
		var first := true
		for mesh: MeshInstance3D in world.find_children("*", "MeshInstance3D", true, false):
			var mat := mesh.mesh.surface_get_material(0)
			if row.has("part") and (not mat or mat.resource_name != row.part):
				mesh.hide()
				continue
			var box := mesh.global_transform * mesh.get_aabb()
			bound = box if first else bound.merge(box)
			first = false
	focus = bound.get_center()
	span = maxf(0.22, bound.size[bound.size.max_axis_index()] * 1.30)
	if not solo and rows[host].kind == "角色":
		focus = Vector3(0,1.04,0)
		span = 3.05
	if not is_map:
		_plinth(bound.position.y - 0.04 if solo else -0.04, span)
		paint(actor, int(look.finish), row.get("name","") if row.kind == "材质" else "")
	if not solo and look.fx and rows.has(look.fx):
		_build_fx(look.fx, rows[look.fx].params)
	if not solo and look.sound and rows.has(look.sound):
		sound.stream = load(rows[look.sound].path)
		cue_at = fx_start if fx_node else 0.0
	orbit()
	seek(0, false)


func _plinth(y: float, width: float) -> void:
	for i in 3:
		var node := MeshInstance3D.new()
		var disc := CylinderMesh.new()
		disc.top_radius = width * (0.43 - i*0.014)
		disc.bottom_radius = disc.top_radius + 0.012
		disc.height = 0.035
		node.mesh = disc
		node.position.y = y - (2-i)*0.034
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(["121923","a98345","202934"][i])
		mat.roughness = 0.76
		node.material_override = mat
		world.add_child(node)


static func paint(target: Node3D, finish: int, isolate := "") -> void:
	if not target or (finish == 0 and isolate.is_empty()):
		return
	for mesh: MeshInstance3D in target.find_children("*","MeshInstance3D",true,false):
		if not mesh.mesh:
			continue
		for slot in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(slot) as StandardMaterial3D
			if not source:
				continue
			var mat := source.duplicate() as StandardMaterial3D
			if isolate and source.resource_name != isolate:
				mat.albedo_color = Color("34383d")
				mat.vertex_color_use_as_albedo = false
				mat.albedo_texture = null
			elif finish:
				mat.albedo_color *= Color("ffd6ab") if finish == 1 else Color("b4dfff")
				mat.roughness = 0.47 if finish == 1 else 0.31
			mesh.set_surface_override_material(slot, mat)


func _show_bones(skeleton: Skeleton3D) -> void:
	if not skeleton:
		return
	var lines := ImmediateMesh.new()
	var node := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	mat.albedo_color = Color("68ffe5")
	mat.render_priority = 120
	node.mesh = lines
	skeleton.add_child(node)
	lines.surface_begin(Mesh.PRIMITIVE_LINES,mat)
	for i in skeleton.get_bone_count():
		var parent := skeleton.get_bone_parent(i)
		if parent >= 0:
			lines.surface_add_vertex(skeleton.get_bone_global_rest(i).origin)
			lines.surface_add_vertex(skeleton.get_bone_global_rest(parent).origin)
	lines.surface_end()


func orbit() -> void:
	if not camera or size.y < 1:
		return
	camera.size = span * zoom * maxf(1.0, size.y / maxf(1.0,size.x))
	if composed:
		camera.size = maxf(camera.size,5.05 * zoom * size.y / maxf(1.0,size.x))
	var dir := Vector3(sin(yaw)*cos(pitch), sin(pitch), -cos(yaw)*cos(pitch))
	var pivot := focus
	if composed:
		pivot += Vector3(cos(yaw),0,sin(yaw))*0.25
	camera.look_at_from_position(pivot + dir * maxf(6.0,span*1.5), pivot, Vector3.UP)


func _build_fx(id: String, data: Dictionary) -> void:
	var style := FX.visual(id)
	fx_start = float(data.get("impact_ticks",0))*0.05
	fx_life = style.life
	var linear := id in ["skill.sky_cleave","skill.sun_chase","skill.wild_charge","skill.pierce_thrust"]
	var burst := id in ["skill.iron_vow","skill.battle_trance","skill.fire_sword"]
	var radius := float(data.get("range_m",1.45))
	var shader := ShaderMaterial.new()
	shader.shader = SKILL_SHADER
	for key in ["tint_a","tint_b","accent","style"]:
		shader.set_shader_parameter(key, style[key])
	shader.set_shader_parameter("mode", FX.MODE_LINE if linear else (FX.MODE_BURST if burst else FX.MODE_ARC))
	shader.set_shader_parameter("half_angle",deg_to_rad(float(data.get("half_angle_deg",70))))
	shader.set_shader_parameter("range_m",radius)
	shader.set_shader_parameter("radius_m",radius)
	shader.set_shader_parameter("length_m",radius)
	shader.set_shader_parameter("width_m",float(data.get("width_m",1.0)))
	fx_node = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE*2.0
	fx_node.mesh = quad
	fx_node.material_override = shader
	fx_node.transform = Transform3D(Basis(Vector3.RIGHT*radius*1.15,Vector3.FORWARD*radius*1.15,Vector3.UP),Vector3.UP*0.08)
	if linear:
		fx_node.position.z -= radius*0.5
	world.add_child(fx_node)


func seek(seconds: float, audible: bool) -> void:
	var t := clampf(seconds,0.0,duration)
	if actor and actor.anim and actor.anim.assigned_animation:
		actor.anim.seek(t,true)
	if fx_node:
		var age := (t-fx_start)/fx_life
		fx_node.visible = age >= 0 and age <= 1
		fx_node.material_override.set_shader_parameter("age",age)
		fx_node.material_override.set_shader_parameter("time",t)
	if audible and cue_at >= 0 and t >= cue_at and (last_time < cue_at or last_time > t):
		sound.play()
	last_time = t
