extends SceneTree

# Close-up studio capture for the sampled blade trail across repeated beats of
# the unified overhead slash. Uses the real imported GLB, AnimationTree and combat_actor
# blade-trail node; intended for Godot Movie Maker:
#   --write-movie out/movie.avi --fixed-fps 30 --script res://tests/warrior_trail_preview.gd

const ACTOR = preload("res://combat/combat_actor.gd")
const ATTACK_CATALOG = preload("res://combat/combat_attack_catalog.gd")
const ASSETS := "res://generated/assets.json"
const WEAPON := "asset.lost_moonspine"
const TINT := [Color("#b9dcff"), Color("#ffffff"), Color("#4d7fb5")]

var actor: Variant
var frame := 0


func _initialize() -> void:
	var entries: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string(ASSETS)) as Dictionary)["assets"]
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#1c2129")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#a4b9da")
	environment.ambient_light_energy = 0.45
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = environment
	world.add_child(env)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(14.0, 14.0)
	ground.mesh = plane
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color("#3d342c")
	ground_material.roughness = 0.95
	ground.material_override = ground_material
	world.add_child(ground)
	var key := DirectionalLight3D.new()
	key.light_color = Color("#ffe6ca")
	key.light_energy = 1.25
	key.rotation_degrees = Vector3(-48.0, 34.0, 0.0)
	key.shadow_enabled = true
	world.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.light_color = Color("#8fb0ff")
	rim.light_energy = 0.55
	rim.rotation_degrees = Vector3(-22.0, -140.0, 0.0)
	world.add_child(rim)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 3.6
	world.add_child(camera)
	var az := deg_to_rad(35.0)
	var pitch := deg_to_rad(56.0)
	camera.look_at_from_position(Vector3(sin(az) * cos(pitch), sin(pitch), cos(az) * cos(pitch)) * 20.0,
		Vector3(0.0, 1.05, 0.0), Vector3.UP)
	camera.current = true
	actor = ACTOR.new()
	world.add_child(actor)
	var cache: Dictionary = {}
	actor.build(entries, "asset.waywatcher", false, cache)
	for fit in entries["asset.waywatcher"]["attachments"]:
		if String(fit["asset"]) == WEAPON:
			actor.attach_weapon(entries, WEAPON, fit, false, cache)
			break
	actor.rotation.y = PI - 0.35
	actor.play_loop("combat_idle")
	await process_frame
	await process_frame
	_swing(1.0)


func _process(_delta: float) -> bool:
	frame += 1
	match frame:
		40:
			_swing(1.0)
		80:
			_swing(1.16)
		124:
			quit(0)
	return false


func _swing(intensity: float) -> void:
	var profile: Dictionary = ATTACK_CATALOG.profile_for("", {}, 24, 4, 0)
	actor.begin_attack_cycle(profile)
	var window: Dictionary = ATTACK_CATALOG.blade_trail_window(profile, {})
	actor.begin_blade_trail(TINT, float(window["duration_s"]), intensity, float(window["life_s"]), float(window["start_s"]))
