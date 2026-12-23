extends SceneTree

# Renders the equipment exterior review sheet from the published GLB catalog:
# three waywatcher loadouts (ash leather, ember forged, moon oath) wearing the
# character-space gear meshes. Run windowed under xvfb:
#   godot --path apps/client --rendering-method gl_compatibility --audio-driver Dummy \
#     --resolution 1600x1000 --script res://tests/equipment_preview.gd

const ACTOR = preload("res://combat/combat_actor.gd")
const LOADOUTS := [
	{
		"label": "ASH · LEATHER",
		"x": -1.8,
		"weapon": "asset.moss_iron_spear",
		"gear": [
			"asset.gear_ash_vest", "asset.gear_ash_helm", "asset.gear_ash_boots",
			"asset.gear_ash_belt", "asset.gear_ash_amulet", "asset.gear_ash_bracer",
			"asset.gear_ash_ring",
		],
	},
	{
		"label": "EMBER · PLATE",
		"x": 0.0,
		"weapon": "asset.cryptbone_blade",
		"gear": [
			"asset.gear_ember_plate", "asset.gear_ember_helm", "asset.gear_ember_boots",
			"asset.gear_ember_ring", "asset.gear_ember_medal",
		],
	},
	{
		"label": "MOON · OATH",
		"x": 1.8,
		"weapon": "asset.erinys_moonblade",
		"gear": [
			"asset.gear_moon_plate", "asset.gear_moon_ring", "asset.gear_moon_medal",
			"asset.gear_ash_boots",
		],
	},
]


func _initialize() -> void:
	await process_frame
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://generated/assets.json"))
	var assets: Dictionary = catalog.get("assets", {})
	var stage := Node3D.new()
	root.add_child(stage)
	_build_environment(stage)
	var material_cache: Dictionary = {}
	var ok := true
	for entry in LOADOUTS:
		var actor: Node3D = ACTOR.new()
		if not actor.build(assets, "asset.waywatcher", false, material_cache, null):
			push_error("could not build preview actor")
			ok = false
			actor.queue_free()
			continue
		var weapon := String(entry["weapon"])
		var fit := _weapon_fit(assets, weapon)
		if assets.has(weapon):
			actor.attach_weapon(assets, weapon, fit, false, material_cache)
		actor.set_gear_assets(assets, entry["gear"], false, material_cache)
		actor.position = Vector3(float(entry["x"]), 0.0, 0.0)
		actor.rotation.y = PI - 0.28
		stage.add_child(actor)
		var anim: Variant = actor.get("anim")
		if anim is AnimationPlayer:
			var player := anim as AnimationPlayer
			if player.has_animation("idle"):
				player.play("idle")
				player.seek(0.45, true)
				player.pause()
		var label := Label3D.new()
		label.text = String(entry["label"])
		label.font_size = 38
		label.pixel_size = 0.0026
		label.outline_size = 12
		label.outline_modulate = Color(0.05, 0.06, 0.08, 0.95)
		label.modulate = Color("#f3cd7c")
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.position = Vector3(float(entry["x"]), 2.16, 0.0)
		stage.add_child(label)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12.0, 8.0)
	ground.mesh = plane
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color("#262b35")
	ground_material.roughness = 0.94
	ground.material_override = ground_material
	stage.add_child(ground)
	var camera := Camera3D.new()
	camera.fov = 28.0
	camera.near = 0.1
	camera.far = 60.0
	camera.position = Vector3(0.0, 1.42, 8.1)
	stage.add_child(camera)
	camera.look_at(Vector3(0.0, 1.12, 0.0), Vector3.UP)
	camera.current = true
	for _frame in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var output := ProjectSettings.globalize_path("res://../../docs/reports/phase-2/assets/equipment-gear.png")
	if image.save_png(output) != OK:
		push_error("save failed for " + output)
		ok = false
	else:
		print("PREVIEW equipment-gear ", image.get_width(), "x", image.get_height(), " -> ", output)
	quit(0 if ok else 1)


func _weapon_fit(assets: Dictionary, weapon: String) -> Dictionary:
	var template: Dictionary = assets.get("asset.waywatcher", {})
	for fit in template.get("attachments", []):
		if fit is Dictionary and String(fit.get("asset", "")) == weapon:
			return fit
	return {"socket": "weapon_r", "position_m": [0, 0, 0], "rotation_deg": [0, 0, 0], "scale": [1, 1, 1]}


func _build_environment(stage: Node3D) -> void:
	var environment_node := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#171b24")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#cfd8e8")
	environment.ambient_light_energy = 0.82
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment_node.environment = environment
	stage.add_child(environment_node)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-42, -30, 0)
	key.light_color = Color("#ffe4bd")
	key.light_energy = 1.45
	key.shadow_enabled = true
	stage.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-22, 148, 0)
	fill.light_color = Color("#8fb6ff")
	fill.light_energy = 0.65
	stage.add_child(fill)
