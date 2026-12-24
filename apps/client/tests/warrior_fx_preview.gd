extends SceneTree

# Developer preview: renders the procedural warrior VFX shader samples to PNG
# so shader compilation and palette readability can be reviewed without a server.

const SHADER = preload("res://combat/combat_skill_fx.gdshader")
const FX = preload("res://combat/combat_skill_fx.gd")

var _out_dir := "/tmp/warrior_fx_preview"


func _initialize() -> void:
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--out="):
			_out_dir = option.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#6f6a5e")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#c9c0ae")
	environment.ambient_light_energy = 0.8
	env.environment = environment
	world.add_child(env)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30, 30)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#9d947d")
	mat.roughness = 1.0
	ground.material_override = mat
	world.add_child(ground)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 8.0
	world.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 8.5, 5.5), Vector3(0.0, 0.0, 0.5), Vector3.UP)
	camera.current = true
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var cases := [
		["flame_wheel", "skill.flame_wheel", FX.MODE_ARC, FX.ARC_FLAME, {"range_m": 2.4, "half_angle": deg_to_rad(75.0)}, Vector2(2.4 * 1.1, 2.4 * 1.1), Vector3.ZERO, 0.35, 0.45],
		["half_moon", "skill.half_moon", FX.MODE_ARC, FX.ARC_HALF_MOON, {"range_m": 2.2, "half_angle": deg_to_rad(115.0)}, Vector2(2.2 * 1.1, 2.2 * 1.1), Vector3.ZERO, 0.32, 0.36],
		["moon_cleave", "skill.moon_cleave", FX.MODE_ARC, FX.ARC_SHADOW, {"range_m": 2.0, "half_angle": deg_to_rad(65.0)}, Vector2(2.0 * 1.1, 2.0 * 1.1), Vector3.ZERO, 0.30, 0.28],
		["pierce_thrust", "skill.pierce_thrust", FX.MODE_LINE, FX.LINE_PIERCE, {"length_m": 3.2, "width_m": 0.9}, Vector2(0.9 * 1.35, 1.6), Vector3(1.6, 0, 0), 0.30, 0.25],
		["sky_cleave", "skill.sky_cleave", FX.MODE_LINE, FX.LINE_SKY, {"length_m": 3.2, "width_m": 1.3}, Vector2(1.3 * 1.35, 1.6), Vector3(1.6, 0, 0), 0.38, 0.5],
		["sun_chase", "skill.sun_chase", FX.MODE_LINE, FX.LINE_SUN, {"length_m": 5.0, "width_m": 1.2}, Vector2(1.2 * 1.35, 2.5), Vector3(2.5, 0, 0), 0.42, 0.58],
		["wild_charge", "skill.wild_charge", FX.MODE_LINE, FX.LINE_DASH, {"length_m": 3.2, "width_m": 1.17}, Vector2(1.17 * 1.35, 1.6), Vector3(1.6, 0, 0), 0.35, 0.44],
		["fire_burst", "skill.fire_sword", FX.MODE_BURST, FX.BURST_FIRE, {"radius_m": 1.8}, Vector2(1.8 * 1.16, 1.8 * 1.16), Vector3.ZERO, 0.34, 0.55],
		["ward_burst", "skill.iron_vow", FX.MODE_BURST, FX.BURST_WARD, {"radius_m": 1.35}, Vector2(1.35 * 1.16, 1.35 * 1.16), Vector3.ZERO, 0.36, 0.5],
		["aura_fire", "skill.fire_sword", FX.MODE_AURA, FX.AURA_FIRE, {"radius_m": 0.95}, Vector2(0.95 * 1.18, 0.95 * 1.18), Vector3.ZERO, 0.5, 0.0],
		["aura_trance", "skill.battle_trance", FX.MODE_AURA, FX.AURA_TRANCE, {"radius_m": 1.25}, Vector2(1.25 * 1.18, 1.25 * 1.18), Vector3.ZERO, 0.5, 0.0],
	]
	for entry in cases:
		var name := String(entry[0])
		var skill_id := String(entry[1])
		var visual := FX.visual(skill_id)
		var node := MeshInstance3D.new()
		node.mesh = quad
		var material := ShaderMaterial.new()
		material.shader = SHADER
		material.set_shader_parameter("mode", entry[2])
		material.set_shader_parameter("style", entry[3])
		material.set_shader_parameter("age", entry[7])
		material.set_shader_parameter("time", 1.3)
		material.set_shader_parameter("seed", 0.6)
		material.set_shader_parameter("tint_a", visual.get("tint_a", Color("#ffb066")))
		material.set_shader_parameter("tint_b", visual.get("tint_b", Color("#fff0c8")))
		material.set_shader_parameter("accent", visual.get("accent", Color("#b8451c")))
		material.set_shader_parameter("intensity", 1.0)
		for key: Variant in (entry[4] as Dictionary).keys():
			material.set_shader_parameter(String(key), (entry[4] as Dictionary)[key])
		node.material_override = material
		var dir := Vector2(1, 0)
		var basis := Basis()
		basis.x = Vector3(-dir.y, 0.0, dir.x) * (entry[5] as Vector2).x
		basis.y = Vector3(dir.x, 0.0, dir.y) * (entry[5] as Vector2).y
		basis.z = Vector3(0.0, 1.0, 0.0)
		var center := Vector3(0.0, 0.08, 0.0)
		if int(entry[2]) == FX.MODE_LINE:
			var length_m := float((entry[4] as Dictionary).get("length_m", 3.2))
			center = Vector3(length_m * 0.5, 0.08, 0.0)
		node.transform = Transform3D(basis, center)
		world.add_child(node)
		await process_frame
		await RenderingServer.frame_post_draw
		await process_frame
		var image := root.get_texture().get_image()
		if image != null:
			image.save_png(_out_dir.path_join(name + ".png"))
			print("saved ", name)
		node.queue_free()
		await process_frame
	quit(0)
