extends SceneTree

# Renders review contact sheets for the First Continent asset families from the
# published GLB catalog. Run windowed under xvfb:
#   godot --path apps/client --rendering-method gl_compatibility --audio-driver Dummy \
#     --resolution 1600x1000 --script res://tests/continent_asset_preview.gd

const GROUPS := {
	"continent-monsters": {
		"assets": [
			"asset.bone_guard", "asset.crypt_spider", "asset.bone_captain",
			"asset.mire_toad", "asset.mire_vine", "asset.mire_priest",
			"asset.magma_imp", "asset.iron_golem", "asset.forge_overseer",
			"asset.frost_raven", "asset.ice_guard", "asset.frost_centurion",
			"asset.star_acolyte", "asset.void_crawler", "asset.moon_priest",
		],
		"columns": 5, "spacing": Vector2(3.5, 7.0), "ortho": 13.0, "yaw": 180.0, "fit": Vector2(2.5, 2.5), "label_size": 38,
		"camera": Vector3(0.0, 12.2, 14.2), "look": Vector3(0.0, 1.1, 0.0), "floor": Vector2(20.0, 23.0),
		"background": Color("#202a31"), "ambient": Color("#dfeaf0"), "key": Color("#fff0d8"), "ambient_energy": 0.92, "key_energy": 1.55, "fill_energy": 0.7,
	},
	"continent-bosses": {
		"assets": [
			"asset.bishop_morgen", "asset.mire_matriarch", "asset.bog_colossus",
			"asset.forge_tyrant", "asset.magma_colossus", "asset.frost_duchess",
			"asset.frost_roc", "asset.abyss_moonlord", "asset.eclipse_walker",
			"asset.ash_hound_alpha",
		],
		"columns": 5, "spacing": Vector2(5.0, 10.0), "ortho": 17.0, "yaw": 180.0, "fit": Vector2(4.4, 3.1), "label_size": 40,
		"camera": Vector3(0.0, 16.8, 15.8), "look": Vector3(0.0, 1.5, 0.0), "floor": Vector2(30.0, 22.0),
		"background": Color("#2a2124"), "ambient": Color("#eedfd7"), "key": Color("#ffe2c4"), "ambient_energy": 0.95, "key_energy": 1.55, "fill_energy": 0.7,
	},
	"continent-npcs": {
		"assets": ["asset.healer_sera", "asset.quartermaster_bran", "asset.merchant_ilya"],
		"columns": 3, "spacing": Vector2(2.5, 2.6), "ortho": 5.2, "yaw": 168.0, "fit": Vector2(2.1, 2.1), "label_size": 30,
		"camera": Vector3(0.0, 3.6, 8.5), "look": Vector3(0.0, 1.0, 0.0), "floor": Vector2(10.0, 9.0),
		"background": Color("#27252e"), "ambient": Color("#efe5da"), "key": Color("#ffe9c8"), "ambient_energy": 0.95, "key_energy": 1.5, "fill_energy": 0.7,
	},
	"continent-weapons": {
		"assets": [
			"asset.cryptbone_blade", "asset.gravewarden_axe", "asset.kaz_fangblade", "asset.morgen_moonscythe",
			"asset.bogfang_cleaver", "asset.lily_reaper", "asset.bogmaw_greatclub", "asset.serla_tidescepter",
			"asset.cinderpick_maul", "asset.emberbrand_sword", "asset.magma_heart_axe", "asset.karon_forgehammer",
			"asset.frostfeather_saber", "asset.glacier_greatsword", "asset.frostroc_talon", "asset.yselin_frostscythe",
			"asset.voidfang_glaive", "asset.eclipse_warblade", "asset.eclipse_shardblade", "asset.erinys_moonblade",
		],
		"columns": 10, "spacing": Vector2(1.9, 4.6), "ortho": 13.0, "yaw": 18.0, "fit": Vector2(1.6, 0.0), "label_size": 22,
		"camera": Vector3(0.0, 10.0, 10.6), "look": Vector3(0.0, 0.95, 0.0), "floor": Vector2(22.0, 13.0),
		"background": Color("#1c222d"), "ambient": Color("#e1e8f4"), "key": Color("#fff4e2"), "ambient_energy": 1.0, "key_energy": 1.55, "fill_energy": 0.75,
	},
}


func _initialize() -> void:
	await process_frame
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://generated/assets.json"))
	var assets: Dictionary = catalog.get("assets", {})
	var ok := true
	for group_name in GROUPS.keys():
		var config: Dictionary = GROUPS[group_name]
		var stage := Node3D.new()
		root.add_child(stage)
		_build_environment(stage, config)
		var material_cache: Dictionary = {}
		var ids: Array = config["assets"]
		var columns := int(config["columns"])
		var spacing: Vector2 = config["spacing"]
		var rows := int(ceil(float(ids.size()) / float(columns)))
		var placed: Array[Node3D] = []
		for index in ids.size():
			var asset_id := String(ids[index])
			var entry: Dictionary = assets.get(asset_id, {})
			if entry.is_empty():
				push_error("missing asset in catalog: " + asset_id)
				ok = false
				continue
			var packed := load(String(entry["model"])) as PackedScene
			if packed == null:
				push_error("could not load " + asset_id)
				ok = false
				continue
			var node := packed.instantiate() as Node3D
			stage.add_child(node)
			for mesh_child in node.find_children("*", "MeshInstance3D", true, false):
				var instance := mesh_child as MeshInstance3D
				if bool(instance.name.ends_with("_LOD1")):
					instance.visible = false
				if instance.mesh == null:
					continue
				for surface in instance.mesh.get_surface_count():
					var imported := instance.mesh.surface_get_material(surface) as StandardMaterial3D
					if imported == null:
						continue
					var key := imported.resource_name
					if not material_cache.has(key):
						var painted := imported.duplicate() as StandardMaterial3D
						painted.vertex_color_use_as_albedo = true
						painted.cull_mode = BaseMaterial3D.CULL_BACK
						material_cache[key] = painted
					instance.set_surface_override_material(surface, material_cache[key])
			var column := index % columns
			var row := index / columns
			var x := (float(column) - float(columns - 1) * 0.5) * spacing.x
			var z := (float(row) - float(rows - 1) * 0.5) * spacing.y
			var bounds: Dictionary = entry.get("bounds_m", {})
			var fit: Vector2 = config.get("fit", Vector2.ZERO)
			var fit_scale := 1.0
			if fit != Vector2.ZERO and not bounds.is_empty():
				var bmin: Array = bounds["min"]
				var bmax: Array = bounds["max"]
				var width := float(bmax[0]) - float(bmin[0])
				var height := float(bmax[1]) - float(bmin[1])
				if fit.x > 0.0 and width > fit.x:
					fit_scale = min(fit_scale, fit.x / width)
				if fit.y > 0.0 and height > fit.y:
					fit_scale = min(fit_scale, fit.y / height)
			node.scale = Vector3.ONE * fit_scale
			node.position = Vector3(x, 0.0, z)
			node.rotation_degrees = Vector3(0, float(config.get("yaw", 180.0)), 0)
			if not bounds.is_empty():
				var label := Label3D.new()
				label.text = asset_id.trim_prefix("asset.")
				label.font_size = int(config.get("label_size", 38))
				label.pixel_size = 0.0046
				label.outline_size = 10
				label.outline_modulate = Color(0.05, 0.06, 0.08, 0.95)
				label.modulate = Color(0.93, 0.95, 0.98)
				label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				label.no_depth_test = true
				var label_y := float(bounds["max"][1]) * fit_scale + 0.32
				if float(bounds["min"][1]) < -0.2:
					label_y = float(bounds["min"][1]) * fit_scale - 0.34
				label.position = Vector3(x, label_y, z)
				stage.add_child(label)
			var players := node.find_children("*", "AnimationPlayer", true, false)
			for child in players:
				var player := child as AnimationPlayer
				if player.has_animation("idle"):
					player.play("idle")
					player.seek(0.45, true)
					player.pause()
			placed.append(node)
		var ground := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = config.get("floor", Vector2(columns * spacing.x + 4.0, rows * spacing.y + 4.0))
		ground.mesh = plane
		var ground_material := StandardMaterial3D.new()
		ground_material.albedo_color = Color("#2e343d")
		ground_material.roughness = 0.94
		ground.material_override = ground_material
		stage.add_child(ground)
		var camera := Camera3D.new()
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = float(config["ortho"])
		camera.near = 0.1
		camera.far = 80.0
		camera.position = config.get("camera", Vector3(0.0, 4.6, 12.5))
		stage.add_child(camera)
		camera.look_at(config.get("look", Vector3(0, 1.2, 0)), Vector3.UP)
		camera.current = true
		for _frame in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var output := ProjectSettings.globalize_path("res://../../docs/reports/phase-2/assets/%s.png" % group_name)
		var error := image.save_png(output)
		if error != OK:
			push_error("save failed for " + output)
			ok = false
		else:
			print("PREVIEW ", group_name, " ", image.get_width(), "x", image.get_height(), " -> ", output)
		stage.queue_free()
		await process_frame
	quit(0 if ok else 1)


func _build_environment(stage: Node3D, config: Dictionary) -> void:
	var environment_node := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = config["background"]
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = config["ambient"]
	environment.ambient_light_energy = float(config.get("ambient_energy", 0.52))
	environment_node.environment = environment
	stage.add_child(environment_node)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-46, -34, 0)
	key.light_color = config["key"]
	key.light_energy = float(config.get("key_energy", 1.15))
	key.shadow_enabled = true
	stage.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-24, 150, 0)
	fill.light_color = Color("#9fb8d6")
	fill.light_energy = float(config.get("fill_energy", 0.38))
	stage.add_child(fill)
	var front := DirectionalLight3D.new()
	front.rotation_degrees = Vector3(-16, 0, 0)
	front.light_color = Color("#fff3e2")
	front.light_energy = 0.85
	stage.add_child(front)
