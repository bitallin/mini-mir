extends SceneTree

# Developer/art review capture: renders the formal Waywatcher asset playing
# every warrior combo and skill clip with its equipped weapon, three key beats
# per clip. Uses the real imported GLB and AnimationPlayer (no mock rig).

const ACTOR = preload("res://combat/combat_actor.gd")
const ASSETS := "res://generated/assets.json"

const SAMPLES := {
	"combat_idle": [0.2, 0.5, 0.8],
	"run": [0.15, 0.4, 0.65],
	"turn": [0.25, 0.5, 0.8],
	"knockback": [0.2, 0.45, 0.75],
	"revive": [0.15, 0.45, 0.8],
	"attack_combo_a": [0.15, 0.24, 0.52],
	"attack_combo_b": [0.15, 0.24, 0.52],
	"attack_combo_c": [0.18, 0.24, 0.48],
	"hit": [0.25, 0.42, 0.75],
	"stun": [0.2, 0.45, 0.75],
	"skill_flame_wheel": [0.15, 0.30, 0.55],
	"skill_moon_cleave": [0.12, 0.27, 0.48],
	"skill_iron_vow": [0.27, 0.43, 0.72],
	"skill_battle_trance": [0.22, 0.42, 0.72],
	"skill_half_moon": [0.40, 0.74, 0.88],
	"skill_pierce_thrust": [0.35, 0.67, 0.85],
	"skill_fire_sword": [0.32, 0.60, 0.80],
	"skill_wild_charge": [0.25, 0.55, 0.80],
	"skill_sky_cleave": [0.40, 0.67, 0.84],
	"skill_sun_chase": [0.38, 0.65, 0.84],
}

var _out_dir := "/tmp/warrior_animation_preview"
var _asset_id := "asset.waywatcher"
var _prefix := ""


func _initialize() -> void:
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--out="):
			_out_dir = option.trim_prefix("--out=")
		elif option.begins_with("--asset="):
			_asset_id = option.trim_prefix("--asset=")
		elif option.begins_with("--prefix="):
			_prefix = option.trim_prefix("--prefix=")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var text := FileAccess.get_file_as_string(ASSETS)
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		_fail("asset catalog missing")
		return
	var entries: Dictionary = (parsed as Dictionary).get("assets", {})
	if not entries.has(_asset_id):
		_fail(_asset_id + " missing")
		return
	var world := Node3D.new()
	root.add_child(world)
	_build_environment(world)
	var actor := ACTOR.new()
	var cache: Dictionary = {}
	if not actor.build(entries, _asset_id, false, cache):
		_fail("actor build failed")
		return
	world.add_child(actor)
	actor.position = Vector3(0.0, 0.0, 0.0)
	actor.rotation.y = deg_to_rad(18.0)
	for fit in entries[_asset_id].get("attachments", []):
		if String(fit.get("asset", "")) == "asset.moss_iron_spear":
			actor.attach_weapon(entries, "asset.moss_iron_spear", fit, false, cache)
			break
	await process_frame
	await process_frame
	var camera := Camera3D.new()
	camera.fov = 34.0
	camera.position = Vector3(2.15, 2.05, -3.35)
	camera.look_at_from_position(camera.position, Vector3(0.0, 0.98, 0.0), Vector3.UP)
	world.add_child(camera)
	camera.current = true
	# Directional key + cool rim; unshadowed so every beat is readable.
	var key := DirectionalLight3D.new()
	key.light_color = Color("#ffe1bd")
	key.light_energy = 1.75
	key.rotation_degrees = Vector3(-48.0, 34.0, 0.0)
	world.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("#83a7de")
	fill.light_energy = 0.55
	fill.rotation_degrees = Vector3(-22.0, -140.0, 0.0)
	world.add_child(fill)
	var names: Array[String] = []
	for name: String in SAMPLES.keys():
		names.append(name)
	names.sort()
	for name in names:
		if not actor.has_action(name):
			_fail("missing action " + name)
			continue
		for index in (SAMPLES[name] as Array).size():
			var fraction := float((SAMPLES[name] as Array)[index])
			actor.play_action(name, 1.0, true)
			if actor.anim != null:
				var length := actor.anim.get_animation(name).length
				actor.anim.seek(clampf(fraction * length, 0.0, maxf(0.0, length - 0.001)), true)
			await process_frame
			await process_frame
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			if image == null:
				_fail("viewport texture unavailable for " + name)
				continue
			var path := _out_dir.path_join("%s%s_%d.png" % [_prefix, name, index])
			image.save_png(path)
			print("saved ", path)
	quit(0)


func _build_environment(world: Node3D) -> void:
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#232b38")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#9fb2c9")
	environment.ambient_light_energy = 0.55
	env.environment = environment
	world.add_child(env)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(16.0, 16.0)
	ground.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#665f55")
	material.roughness = 0.95
	ground.material_override = material
	world.add_child(ground)
	var ring := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2.6, 2.6)
	ring.mesh = quad
	var ring_material := StandardMaterial3D.new()
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_material.albedo_color = Color(0.25, 0.23, 0.20, 0.55)
	ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = ring_material
	ring.rotation.x = -PI / 2.0
	ring.position = Vector3(0.0, 0.012, 0.0)
	world.add_child(ring)


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
