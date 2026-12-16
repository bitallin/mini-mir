extends Node3D

const GROUND_SHADER := preload("res://map_ground.gdshader")
const MAP_ID := "map.mossgate_border"
const LAYER_MOVE := 1
const LAYER_OCCLUDE := 2
const SPEED_MPS := 4.0
const SAMPLE_HZ := 60.0
const ASPECTS := {"16:9": 16.0 / 9.0, "20:9": 20.0 / 9.0}
const EXCLUDED_OCCLUDERS := ["Map_Ground", "Map_Paving", "Map_Soil", "Map_WarnGround", "Map_Flame", "Map_Ember"]
const MODES := ["overview", "slots", "scene", "multiplayer", "route", "occlusion", "blind", "minimap"]
const SPANS := ["follow", "crowded", "review"]
const GUARD_ACTIONS := ["idle", "move", "attack", "hit", "death", "interact"]
const MONSTER_ACTIONS := ["idle", "move", "attack", "hit", "death"]

var layout: Dictionary
var map_record: Dictionary
var maps_bundle: Dictionary
var assets: Dictionary
var style: Dictionary
var palette: Dictionary
var camera_config: Dictionary
var camera := Camera3D.new()
var mode := "scene"
var low := false
var span_name := "follow"
var span_override := 0.0
var snapshot_path := ""
var anchor_id := "anchor.spawn_camp"
var at_override := Vector2.INF
var at_invalid := false
var spot := "gate"
var route_id := ""
var monsters_enabled := false
var no_cutaway := false
var cutaway_enabled := true
var gate_node: Node3D
var gate_materials: Array = []
var gate_alpha := 1.0
var cutaway_ids: Dictionary[int, bool] = {}
var focus_guard_node: Node3D
var pose := "idle"
var pose_time := 0.5

var map_scene: Node3D
var map_materials: Dictionary = {}
var asset_materials: Dictionary = {}
var occluder_names: Dictionary[int, String] = {}
var blocker_bodies: Array = []
var guards: Array = []
var monsters: Array = []

var player: Node3D
var player_anim: AnimationPlayer
var route_points: Array[Vector2] = []
var route_length := 0.0
var route_traveled := 0.0
var route_running := false
var route_hold := -1.0
var route_span := 7.0


class MinimapOverlay extends Control:
	var layout_data: Dictionary

	func _draw() -> void:
		if layout_data.is_empty():
			return
		var mm: Dictionary = layout_data["minimap"]
		var origin: Array = mm["origin_px"]
		var scale: float = float(mm["meters_per_px"])
		var font := get_theme_default_font()
		var gold := Color("#f4de9f")
		draw_string_outline(font, Vector2(18, 34), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 4, Color("#18201b"))
		draw_string(font, Vector2(18, 34), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, gold)
		draw_line(Vector2(24, 76), Vector2(24, 46), gold, 2.5)
		draw_colored_polygon(PackedVector2Array([Vector2(24, 38), Vector2(16, 55), Vector2(32, 55)]), gold)
		for anchor in layout_data["anchors"]:
			var pos: Array = anchor["position_xz"]
			var px := Vector2(float(origin[0]) + float(pos[0]) / scale, float(origin[1]) + float(pos[1]) / scale)
			if anchor["role"] == "spawn":
				draw_circle(px, 7.0, Color("#1e1a12"))
				draw_circle(px, 4.6, Color("#fff0bc"))
				draw_colored_polygon(PackedVector2Array([px + Vector2(0, -11), px + Vector2(6, -3), px + Vector2(-6, -3)]), Color("#fff0bc"))
		var label_offsets := {
			"forge_anvil": Vector2(4, 26),
			"camp_banner": Vector2(-28, -18),
			"camp_hearth": Vector2(-42, 32),
			"old_moon_gate": Vector2(-22, -16),
			"fork_sign": Vector2(10, 20),
			"rock_terrace": Vector2(-46, -26),
			"orchard_wall": Vector2(10, -16),
			"root_crown_altar": Vector2(12, -8),
		}
		for landmark in layout_data["landmarks"]:
			var pos: Array = landmark["position_xz"]
			var px := Vector2(float(origin[0]) + float(pos[0]) / scale, float(origin[1]) + float(pos[1]) / scale)
			var suffix := String(landmark["id"]).trim_prefix("landmark.")
			var label := suffix.to_upper()
			var offset: Vector2 = label_offsets.get(suffix, Vector2(10, -8))
			draw_string_outline(font, px + offset, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color("#18201b"))
			draw_string(font, px + offset, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#fff0c8"))


func _ready() -> void:
	var options := OS.get_cmdline_user_args()
	for option in options:
		if option.begins_with("--mode="):
			mode = option.trim_prefix("--mode=")
		elif option.begins_with("--quality="):
			pass
		elif option.begins_with("--span="):
			span_name = option.trim_prefix("--span=")
		elif option.begins_with("--span-m="):
			span_override = float(option.trim_prefix("--span-m="))
		elif option.begins_with("--snapshot="):
			snapshot_path = option.trim_prefix("--snapshot=")
		elif option.begins_with("--anchor="):
			anchor_id = option.trim_prefix("--anchor=")
		elif option.begins_with("--at="):
			var parts := option.trim_prefix("--at=").split(",")
			if parts.size() != 2 or not parts[0].is_valid_float() or not parts[1].is_valid_float():
				at_invalid = true
			else:
				at_override = Vector2(float(parts[0]), float(parts[1]))
		elif option.begins_with("--spot="):
			spot = option.trim_prefix("--spot=")
		elif option.begins_with("--route="):
			route_id = option.trim_prefix("--route=")
		elif option == "--monsters":
			monsters_enabled = true
		elif option == "--no-cutaway":
			no_cutaway = true
		elif option.begins_with("--pose="):
			pose = option.trim_prefix("--pose=")
		elif option.begins_with("--pose-time="):
			pose_time = float(option.trim_prefix("--pose-time="))
	var quality := "standard"
	for option in options:
		if option.begins_with("--quality="):
			quality = option.trim_prefix("--quality=")
	if quality not in ["low", "standard"]:
		push_error("Expected --quality=low or --quality=standard")
		get_tree().quit(2)
		return
	if not MODES.has(mode):
		push_error("Expected --mode in %s" % [MODES])
		get_tree().quit(2)
		return
	if not SPANS.has(span_name) and span_override <= 0.0 and mode != "overview" and mode != "slots":
		push_error("Expected --span in %s or --span-m=<number>" % [SPANS])
		get_tree().quit(2)
		return
	if pose not in MONSTER_ACTIONS:
		push_error("Expected --pose in %s" % [MONSTER_ACTIONS])
		get_tree().quit(2)
		return
	low = quality == "low"
	if not _load_data():
		get_tree().quit(2)
		return
	cutaway_enabled = not no_cutaway
	if cutaway_enabled:
		cutaway_enabled = false
		for occluder in layout["occluders"]:
			if String(occluder["kind"]) == "gate" and String(occluder["policy"]) == "fade_candidate":
				cutaway_enabled = true
	if mode == "minimap":
		_setup_minimap()
		if not snapshot_path.is_empty():
			save_snapshot.call_deferred(snapshot_path)
		return
	if mode == "scene" and at_invalid:
		push_error("Expected --at=x,z with two numbers")
		get_tree().quit(2)
		return
	if mode == "scene" and at_override.x == INF and not _has_anchor(anchor_id):
		push_error("Unknown --anchor=%s" % anchor_id)
		get_tree().quit(2)
		return
	if mode == "multiplayer" and spot not in ["gate", "orchard", "arena"]:
		push_error("Expected --spot=gate, orchard or arena")
		get_tree().quit(2)
		return
	if mode in ["route", "occlusion"] and not route_id.is_empty() and _route_by_id(route_id).is_empty():
		push_error("Unknown --route=%s" % route_id)
		get_tree().quit(2)
		return
	if mode == "occlusion" and route_id.is_empty():
		route_id = "all"
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X
	make_lighting(self, not low)
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.far = 140.0
	_setup_world()
	match mode:
		"overview":
			_place_guard_at_anchor("anchor.spawn_camp", pose, pose_time)
			_set_overview_camera(88.0)
		"slots":
			_place_guard_at_anchor("anchor.spawn_camp", pose, pose_time)
			_place_all_rosters()
			_set_overview_camera(88.0)
		"scene":
			_setup_scene_mode()
		"multiplayer":
			_setup_multiplayer_mode()
		"route":
			_setup_route_mode()
		"occlusion":
			_run_occlusion.call_deferred()
		"blind":
			_run_blind.call_deferred()
	if mode != "route" and mode != "occlusion" and mode != "blind" and not snapshot_path.is_empty():
		save_snapshot.call_deferred(snapshot_path)


func _load_data() -> bool:
	var maps_text := FileAccess.get_file_as_string("res://maps.json")
	var assets_text := FileAccess.get_file_as_string("res://assets.json")
	var style_text := FileAccess.get_file_as_string("res://map_style.json")
	if maps_text.is_empty() or assets_text.is_empty() or style_text.is_empty():
		push_error("Map review inputs are missing")
		return false
	maps_bundle = JSON.parse_string(maps_text) as Dictionary
	assets = (JSON.parse_string(assets_text) as Dictionary)["assets"] as Dictionary
	style = JSON.parse_string(style_text) as Dictionary
	palette = style["palette"] as Dictionary
	var maps: Dictionary = maps_bundle.get("maps", {})
	if not maps.has(MAP_ID):
		push_error("Map bundle lacks %s" % MAP_ID)
		return false
	map_record = maps[MAP_ID] as Dictionary
	layout = map_record["layout"] as Dictionary
	camera_config = layout["camera"] as Dictionary
	return true


func _palette_key(key: String) -> String:
	var result := ""
	for index in range(key.length()):
		var character := key.substr(index, 1)
		if character == character.to_upper() and character != character.to_lower() and index > 0:
			result += "_"
		result += character.to_lower()
	return result


func _palette_color(key: String) -> Color:
	var value := String(palette.get(_palette_key(key), "ff00ff"))
	if value.begins_with("#"):
		return Color(value)
	return Color("#" + value)


func _map_material(key: String) -> Material:
	if map_materials.has(key):
		return map_materials[key]
	if key == "Ground":
		var surface := ShaderMaterial.new()
		surface.shader = GROUND_SHADER
		surface.set_shader_parameter("earth", _palette_color("earth"))
		surface.set_shader_parameter("verge", _palette_color("verge"))
		surface.set_shader_parameter("road", _palette_color("road"))
		surface.set_shader_parameter("paving", _palette_color("paving"))
		map_materials[key] = surface
		return surface
	var painted := StandardMaterial3D.new()
	painted.resource_name = key
	painted.albedo_color = _palette_color(key)
	painted.roughness = 0.86
	if key in ["Cloth", "WarnGround", "Soil"]:
		painted.cull_mode = BaseMaterial3D.CULL_DISABLED
	if key == "Brass":
		painted.metallic = 0.25
		painted.roughness = 0.45
	if key in ["Flame", "Ember"]:
		painted.emission_enabled = true
		painted.emission = painted.albedo_color
		painted.emission_energy_multiplier = 0.95 if key == "Flame" else 0.5
		painted.roughness = 0.3
		painted.cull_mode = BaseMaterial3D.CULL_DISABLED
	map_materials[key] = painted
	return painted


func _prepare_map_scene(node: Node) -> void:
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		for slot in instance.mesh.get_surface_count():
			var imported := instance.mesh.surface_get_material(slot)
			var key := "Ground" if String(instance.name) == "Map_Ground" else ""
			if imported != null and not imported.resource_name.is_empty():
				key = imported.resource_name
			instance.set_surface_override_material(slot, _map_material(key))
		if EXCLUDED_OCCLUDERS.has(String(instance.name)) or String(instance.name) in ["Map_Flame", "Map_Ember"]:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _prepare_asset_materials(node: Node) -> void:
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		for slot in instance.mesh.get_surface_count():
			var imported := instance.mesh.surface_get_material(slot) as StandardMaterial3D
			if imported == null:
				continue
			var key := imported.resource_name
			if asset_materials.has(key):
				instance.set_surface_override_material(slot, asset_materials[key])
				continue
			var material := imported.duplicate() as StandardMaterial3D
			material.vertex_color_use_as_albedo = true
			material.cull_mode = BaseMaterial3D.CULL_BACK
			asset_materials[key] = material
			instance.set_surface_override_material(slot, material)


func _instance(asset_id: String, low_quality: bool) -> Node3D:
	var entry: Dictionary = assets[asset_id]
	var scene := load(entry["model"]) as PackedScene
	var node := scene.instantiate() as Node3D
	_prepare_asset_materials(node)
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		var is_lod1 := String(instance.name).ends_with("_LOD1")
		instance.visible = is_lod1 if low_quality else not is_lod1
	return node


func _default_weapon() -> String:
	for fit in assets["asset.waywatcher"]["attachments"]:
		if fit.get("default", false):
			return fit["asset"]
	return assets["asset.waywatcher"]["attachments"][0]["asset"]


func _fit_for(asset_id: String) -> Dictionary:
	for fit in assets["asset.waywatcher"]["attachments"]:
		if fit["asset"] == asset_id:
			return fit
	return {}


func _attachment_transform(data: Dictionary) -> Transform3D:
	var position: Array = data["position_m"]
	var rotation: Array = data["rotation_deg"]
	var scale_values: Array = data["scale"]
	var basis := Basis.from_euler(Vector3(deg_to_rad(rotation[0]), deg_to_rad(rotation[1]), deg_to_rad(rotation[2])))
	basis = basis.scaled(Vector3(scale_values[0], scale_values[1], scale_values[2]))
	return Transform3D(basis, Vector3(position[0], position[1], position[2]))


func _make_guard(weapon_id: String) -> Dictionary:
	var guard := _instance("asset.waywatcher", low)
	var skeleton := guard.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player_node := guard.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var fit := _fit_for(weapon_id)
	var weapon := _instance(weapon_id, low)
	var attachment := BoneAttachment3D.new()
	skeleton.add_child(attachment)
	attachment.bone_name = fit["socket"]
	attachment.add_child(weapon)
	weapon.transform = _attachment_transform(fit)
	return {"node": guard, "player": player_node, "weapon": weapon}


func _pose_guard(guard: Dictionary, action: String, time: float) -> void:
	var player_node := guard["player"] as AnimationPlayer
	if not player_node.has_animation(action):
		return
	if action in ["idle", "move"]:
		player_node.get_animation(action).loop_mode = Animation.LOOP_LINEAR
	else:
		player_node.get_animation(action).loop_mode = Animation.LOOP_NONE
	player_node.play(action)
	player_node.seek(time, true)
	player_node.pause()


func _pose_monster(node: Node3D, action: String, time: float) -> void:
	var players := node.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	var player_node := players[0] as AnimationPlayer
	if not player_node.has_animation(action):
		return
	if action in ["idle", "move"]:
		player_node.get_animation(action).loop_mode = Animation.LOOP_LINEAR
	else:
		player_node.get_animation(action).loop_mode = Animation.LOOP_NONE
	player_node.play(action)
	player_node.seek(time, true)
	player_node.pause()


func _facing_yaw(direction: Vector2) -> float:
	if direction.length() < 0.0001:
		return 180.0
	return rad_to_deg(atan2(-direction.x, -direction.y))


func _place_guard_at_anchor(identifier: String, action: String, time: float) -> Dictionary:
	var anchor := _anchor_by_id(identifier)
	var position_xz := Vector2(float(anchor["position_xz"][0]), float(anchor["position_xz"][1]))
	var facing := Vector2(0.0, 1.0)
	if anchor.has("facing_xz"):
		facing = Vector2(float(anchor["facing_xz"][0]), float(anchor["facing_xz"][1]))
	return _place_guard_at(position_xz, facing, action, time)


func _place_guard_at(position_xz: Vector2, facing: Vector2, action: String, time: float) -> Dictionary:
	var guard := _make_guard(_default_weapon())
	var node := guard["node"] as Node3D
	node.position = Vector3(position_xz.x, 0.0, position_xz.y)
	node.rotation_degrees = Vector3(0, _facing_yaw(facing), 0)
	add_child(node)
	_pose_guard(guard, action, time)
	if low:
		add_contact_shadow(self, node.position + Vector3(0, 0.02, 0), Vector2(0.96, 0.82), contact_material())
	guards.append(guard)
	if focus_guard_node == null:
		focus_guard_node = node
	return guard


func _place_monster(asset_id: String, position: Vector3, yaw_deg: float, action: String, time: float) -> Node3D:
	var monster := _instance(asset_id, low)
	monster.position = position
	monster.rotation_degrees = Vector3(0, yaw_deg, 0)
	add_child(monster)
	_pose_monster(monster, action, time)
	if low:
		var footprint := Vector2(1.3, 1.9)
		if asset_id == "asset.thornhorn_elder":
			footprint = Vector2(1.65, 2.4)
		elif asset_id == "asset.mirebone_colossus":
			footprint = Vector2(2.8, 3.5)
		add_contact_shadow(self, monster.position + Vector3(0, 0.02, 0), footprint, contact_material())
	monsters.append(monster)
	return monster


func _place_all_rosters() -> void:
	for slot in layout["slots"]:
		var roster_ids: Array[String] = []
		for entry in slot["roster"]:
			for index in range(int(entry["count"])):
				roster_ids.append(String(entry["asset"]))
		var cx := float(slot["position_xz"][0])
		var cz := float(slot["position_xz"][1])
		var is_boss: bool = String(slot["kind"]) == "boss"
		for index in range(roster_ids.size()):
			var position := Vector3(cx, 0.0, cz)
			var yaw := 180.0
			if not is_boss:
				var angle := index * 2.39996 + cx * 0.7 + cz * 0.3
				var radius := float(slot["group_radius_m"]) * (0.62 if index % 2 == 0 else 0.4)
				var offset := Vector2(cos(angle), sin(angle)) * radius
				position = Vector3(cx + offset.x, 0.0, cz + offset.y)
				yaw = _facing_yaw(-offset)
			_place_monster(roster_ids[index], position, yaw, "idle", 0.5)


func _add_occlusion_body(instance: MeshInstance3D) -> void:
	if instance.mesh == null:
		return
	var body := StaticBody3D.new()
	body.name = "Occ_" + String(instance.name)
	body.collision_layer = LAYER_OCCLUDE
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = instance.mesh.create_trimesh_shape()
	body.add_child(shape)
	instance.add_child(body)
	occluder_names[body.get_instance_id()] = String(instance.name)


func _setup_world() -> void:
	var scene_path := String(map_record["scene"])
	var packed := load(scene_path) as PackedScene
	map_scene = packed.instantiate() as Node3D
	map_scene.name = "MapScene"
	add_child(map_scene)
	_prepare_map_scene(map_scene)
	for child in map_scene.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if EXCLUDED_OCCLUDERS.has(String(instance.name)):
			continue
		_add_occlusion_body(instance)

	var gate_landmark := {}
	for landmark in layout["landmarks"]:
		if String(landmark["kind"]) == "gate":
			gate_landmark = landmark
			break
	if not gate_landmark.is_empty():
		var gate_position: Array = gate_landmark["position_xz"]
		var gate := _instance("asset.waygate_arch", low)
		gate.position = Vector3(float(gate_position[0]), 0.0, float(gate_position[1]))
		gate.rotation_degrees = Vector3(0, -90, 0)
		add_child(gate)
		gate_node = gate
		for child in gate.find_children("*", "MeshInstance3D", true, false):
			var instance := child as MeshInstance3D
			if cutaway_enabled:
				for slot in instance.mesh.get_surface_count():
					var source := instance.get_surface_override_material(slot) as StandardMaterial3D
					if source == null:
						continue
					var copy := source.duplicate() as StandardMaterial3D
					copy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					instance.set_surface_override_material(slot, copy)
					gate_materials.append(copy)
			if String(instance.name).ends_with("_LOD1"):
				continue
			_add_occlusion_body(instance)
			if cutaway_enabled:
				var last_body := instance.get_node("Occ_" + String(instance.name)) as StaticBody3D
				if last_body != null:
					cutaway_ids[last_body.get_instance_id()] = true

	for blocker in layout["blockers"]:
		var body := StaticBody3D.new()
		body.name = "Blocker_" + String(blocker["id"])
		body.collision_layer = LAYER_MOVE
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		var center: Array = blocker["center_xz"]
		var height := float(blocker["height_m"])
		if String(blocker["kind"]) == "circle":
			var cylinder := CylinderShape3D.new()
			cylinder.radius = float(blocker["radius_m"])
			cylinder.height = maxf(height, 0.4)
			shape.shape = cylinder
		else:
			var box := BoxShape3D.new()
			var size: Array = blocker["size_xz"]
			box.size = Vector3(float(size[0]), height, float(size[1]))
			shape.shape = box
		shape.position = Vector3(0, height * 0.5, 0)
		body.position = Vector3(float(center[0]), 0.0, float(center[1]))
		body.add_child(shape)
		add_child(body)
		blocker_bodies.append(body)


func _resolve_span(name: String) -> float:
	if span_override > 0.0:
		return span_override
	match name:
		"follow":
			return float(camera_config["follow_span_m"])
		"crowded":
			return float(camera_config["crowded_span_m"])
		"review":
			return float(camera_config["review_span_m"])
	return float(camera_config["follow_span_m"])


func _camera_offset() -> Vector3:
	var azimuth := deg_to_rad(float(camera_config["azimuth_deg"]))
	var pitch := deg_to_rad(float(camera_config["pitch_deg"]))
	var distance := 28.0
	return Vector3(sin(azimuth) * cos(pitch), sin(pitch), cos(azimuth) * cos(pitch)) * distance


func _apply_follow_camera(position_xz: Vector2, span: float) -> void:
	var target := Vector3(position_xz.x, 0.55, position_xz.y)
	camera.global_position = target + _camera_offset()
	camera.look_at(target, Vector3.UP)
	camera.size = span
	camera.current = true


func _set_overview_camera(span: float) -> void:
	var target := Vector3(0.0, 0.6, 0.0)
	camera.global_position = target + _camera_offset()
	camera.look_at(target, Vector3.UP)
	camera.size = span
	camera.current = true


func _ensure_camera_for(point: Vector2, span: float) -> void:
	_apply_follow_camera(point, span)


func _anchor_by_id(identifier: String) -> Dictionary:
	for anchor in layout["anchors"]:
		if String(anchor["id"]) == identifier:
			return anchor
	return {}


func _has_anchor(identifier: String) -> bool:
	return not _anchor_by_id(identifier).is_empty()


func _anchor_position(identifier: String) -> Vector2:
	var anchor := _anchor_by_id(identifier)
	if anchor.is_empty():
		return Vector2.ZERO
	return Vector2(float(anchor["position_xz"][0]), float(anchor["position_xz"][1]))


func _setup_scene_mode() -> void:
	var position_xz := Vector2.ZERO
	var facing := Vector2(0.0, 1.0)
	if at_override.x != INF:
		position_xz = at_override
	else:
		var anchor := _anchor_by_id(anchor_id)
		position_xz = Vector2(float(anchor["position_xz"][0]), float(anchor["position_xz"][1]))
		if anchor.has("facing_xz"):
			facing = Vector2(float(anchor["facing_xz"][0]), float(anchor["facing_xz"][1]))
	_place_guard_at(position_xz, facing, pose, pose_time)
	if monsters_enabled:
		_place_all_rosters()
	_ensure_camera_for(position_xz, _resolve_span(span_name))


func _setup_multiplayer_mode() -> void:
	var focus := Vector2(27.0, 25.5)
	var focus_facing := Vector2(0.6, -0.8)
	if spot == "gate":
		focus = Vector2(-25.6, 20.0)
		focus_facing = Vector2(-1.0, 0.0)
		_place_guard_at(focus, focus_facing, "idle", 0.5)
		_place_guard_at(Vector2(-24.9, 21.1), Vector2(-1.0, -0.2), "idle", 0.5)
		_place_guard_at(Vector2(-26.0, 19.0), Vector2(-0.8, 0.5), "idle", 0.5)
		_place_monster("asset.thornhorn_stalker", Vector3(-24.6, 0.0, 19.4), 250.0, "idle", 0.5)
	elif spot == "orchard":
		focus = Vector2(27.0, 25.5)
		focus_facing = Vector2(0.6, -0.8)
		_place_guard_at(focus, focus_facing, "idle", 0.5)
		_place_guard_at(Vector2(28.6, 26.6), Vector2(-0.5, -0.8), "idle", 0.5)
		_place_guard_at(Vector2(25.8, 27.1), Vector2(0.8, -0.4), "idle", 0.5)
		_place_monster("asset.thornhorn_elder", Vector3(29.9, 0.0, 22.6), 235.0, "idle", 0.5)
		_place_monster("asset.thornhorn_stalker", Vector3(28.6, 0.0, 21.7), 220.0, "idle", 0.5)
		_place_monster("asset.thornhorn_stalker", Vector3(31.1, 0.0, 21.2), 205.0, "idle", 0.5)
	else:
		focus = Vector2(28.0, -7.5)
		focus_facing = Vector2(0.25, -1.0)
		_place_guard_at(focus, focus_facing, "idle", 0.5)
		_place_guard_at(Vector2(30.4, -9.0), Vector2(0.0, -1.0), "idle", 0.5)
		_place_guard_at(Vector2(26.2, -9.4), Vector2(0.5, -0.8), "idle", 0.5)
		_place_monster("asset.mirebone_colossus", Vector3(30.0, 0.0, -12.0), 180.0, "idle", 0.5)
		_place_monster("asset.thornhorn_elder", Vector3(32.4, 0.0, -10.5), 195.0, "idle", 0.5)
		_place_monster("asset.thornhorn_stalker", Vector3(27.0, 0.0, -12.5), 170.0, "idle", 0.5)
	_ensure_camera_for(focus, _resolve_span(span_name))


func _route_by_id(identifier: String) -> Dictionary:
	for route in layout["routes"]:
		if String(route["id"]) == identifier:
			return route
	return {}


func _setup_route_mode() -> void:
	route_span = _resolve_span(span_name)
	var route := _route_by_id(route_id)
	route_points.clear()
	for point in route["points_xz"]:
		route_points.append(Vector2(float(point[0]), float(point[1])))
	route_length = 0.0
	for index in range(route_points.size() - 1):
		route_length += route_points[index].distance_to(route_points[index + 1])
	route_traveled = 0.0
	var sample := _route_sample(0.0)
	var guard := _place_guard_at(sample[0], sample[1], "move", 0.0)
	player = guard["node"] as Node3D
	player_anim = guard["player"] as AnimationPlayer
	if player_anim.has_animation("move"):
		player_anim.get_animation("move").loop_mode = Animation.LOOP_LINEAR
		player_anim.play("move")
	_apply_follow_camera(sample[0], route_span)
	route_running = true


func _route_sample(distance: float) -> Array:
	if route_points.is_empty():
		return [Vector2.ZERO, Vector2(0, 1)]
	var remaining := clampf(distance, 0.0, route_length)
	for index in range(route_points.size() - 1):
		var segment := route_points[index].distance_to(route_points[index + 1])
		if remaining <= segment or index == route_points.size() - 2:
			var direction := (route_points[index + 1] - route_points[index]).normalized()
			if segment <= 0.0001:
				return [route_points[index], direction]
			return [route_points[index].lerp(route_points[index + 1], clampf(remaining / segment, 0.0, 1.0)), direction]
		remaining -= segment
	return [route_points[-1], Vector2(0, 1)]


func _physics_process(delta: float) -> void:
	if mode != "route":
		return
	if route_running:
		route_traveled = minf(route_length, route_traveled + SPEED_MPS * delta)
		var sample := _route_sample(route_traveled)
		if player != null:
			player.position = Vector3(sample[0].x, 0.0, sample[0].y)
			player.rotation.y = atan2(-sample[1].x, -sample[1].y)
		_apply_follow_camera(sample[0], route_span)
		if route_traveled >= route_length:
			route_running = false
			route_hold = 0.35
	elif route_hold >= 0.0:
		route_hold -= delta
		if route_hold <= 0.0:
			get_tree().quit(0)


func _is_cutaway_hit(hit: Dictionary) -> bool:
	if not cutaway_enabled or hit.is_empty():
		return false
	return cutaway_ids.has(int(hit.get("collider_id", 0)))


func _mitigated_hit(hit: Dictionary) -> Dictionary:
	if _is_cutaway_hit(hit):
		return {}
	return hit


func _set_gate_alpha(alpha: float) -> void:
	if is_equal_approx(alpha, gate_alpha):
		return
	gate_alpha = alpha
	for material in gate_materials:
		var painted := material as StandardMaterial3D
		if painted == null:
			continue
		var color := painted.albedo_color
		color.a = alpha
		painted.albedo_color = color
		painted.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED if alpha >= 0.999 else BaseMaterial3D.TRANSPARENCY_ALPHA
	if gate_node != null:
		for child in gate_node.find_children("*", "MeshInstance3D", true, false):
			var instance := child as MeshInstance3D
			if alpha < 0.999:
				instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			else:
				instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _process(_delta: float) -> void:
	if mode not in ["route", "scene", "multiplayer"] or not cutaway_enabled or focus_guard_node == null or gate_node == null:
		return
	if camera == null or not camera.current:
		return
	var position := focus_guard_node.global_position
	var occluded := false
	for height in [1.55, 1.1]:
		var hit := _ortho_ray_hit(Vector3(position.x, height, position.z))
		if _is_cutaway_hit(hit):
			occluded = true
	_set_gate_alpha(0.22 if occluded else 1.0)


func _ortho_ray_hit(world_point: Vector3) -> Dictionary:
	var local := camera.global_transform.affine_inverse() * world_point
	var basis := camera.global_transform.basis
	var origin := camera.global_position + basis.x * local.x + basis.y * local.y
	var query := PhysicsRayQueryParameters3D.create(origin, world_point, LAYER_OCCLUDE)
	return get_world_3d().direct_space_state.intersect_ray(query)


func _sample_path(points: Array[Vector2], length: float, distance: float) -> Array:
	var remaining := clampf(distance, 0.0, length)
	for index in range(points.size() - 1):
		var segment := points[index].distance_to(points[index + 1])
		if remaining <= segment or index == points.size() - 2:
			var direction := (points[index + 1] - points[index]).normalized()
			return [points[index].lerp(points[index + 1], clampf(remaining / maxf(segment, 0.0001), 0.0, 1.0)), direction]
		remaining -= segment
	return [points[-1], Vector2(0, 1)]


func _hit_label(hit: Dictionary) -> String:
	if hit.is_empty():
		return ""
	var collider_id: int = hit["collider_id"]
	return occluder_names.get(collider_id, "unknown")


func _sample_route_occlusion(route: Dictionary) -> Dictionary:
	var points: Array[Vector2] = []
	for point in route["points_xz"]:
		points.append(Vector2(float(point[0]), float(point[1])))
	var length := 0.0
	for index in range(points.size() - 1):
		length += points[index].distance_to(points[index + 1])
	var step := SPEED_MPS / SAMPLE_HZ
	var sample_count := int(floor(length / step)) + 1
	var span := float(camera_config["follow_span_m"])
	var modes := ["raw", "mitigated"]
	var hidden_by_mode := {}
	var hit_counts := {}
	var run_state := {}
	for mode_name in modes:
		hidden_by_mode[mode_name] = {"head_hidden": 0, "chest_hidden": 0, "both_hidden": 0,
			"longest": 0, "runs": []}
		hit_counts[mode_name] = {}
		run_state[mode_name] = {"run": 0, "start": 0.0}
	var aspect_stats := {}
	for aspect_name in ASPECTS:
		aspect_stats[aspect_name] = {}
		for mode_name in modes:
			aspect_stats[aspect_name][mode_name] = {
				"off_screen": 0, "retreat_offscreen": 0, "retreat_occluded": 0,
				"retreat_longest_occluded_ms": 0, "first_retreat_occluded_xz": null,
				"_retreat_run": 0, "_retreat_longest": 0,
			}
	var landmark_stats := {}
	for landmark in layout["landmarks"]:
		landmark_stats[String(landmark["id"])] = {
			"id": landmark["id"], "radius_m": landmark["radius_m"], "samples": 0,
			"both_hidden_samples": 0, "both_hidden_ms": 0,
			"mitigated_both_hidden_samples": 0, "mitigated_both_hidden_ms": 0,
		}

	for index in range(sample_count):
		var distance := minf(length, index * step)
		var sample: Array = _sample_path(points, length, distance)
		var position: Vector2 = sample[0]
		_apply_follow_camera(position, span)
		var frame := camera.global_transform
		var head_world := Vector3(position.x, 1.55, position.y)
		var chest_world := Vector3(position.x, 1.1, position.y)
		var head_hit_raw := _ortho_ray_hit(head_world)
		var chest_hit_raw := _ortho_ray_hit(chest_world)
		var head_local := frame.affine_inverse() * head_world
		var retreat_sample: Array = _sample_path(points, length, maxf(0.0, distance - 3.0))
		var retreat_world := Vector3(retreat_sample[0].x, 1.0, retreat_sample[0].y)
		var retreat_local := frame.affine_inverse() * retreat_world
		var retreat_hit_raw := _ortho_ray_hit(retreat_world)
		var both_flags := {}
		for mode_name in modes:
			var head_hit: Dictionary = head_hit_raw if mode_name == "raw" else _mitigated_hit(head_hit_raw)
			var chest_hit: Dictionary = chest_hit_raw if mode_name == "raw" else _mitigated_hit(chest_hit_raw)
			var retreat_hit: Dictionary = retreat_hit_raw if mode_name == "raw" else _mitigated_hit(retreat_hit_raw)
			var hidden: Dictionary = hidden_by_mode[mode_name]
			var both_hidden := not head_hit.is_empty() and not chest_hit.is_empty()
			both_flags[mode_name] = both_hidden
			if not head_hit.is_empty():
				hidden["head_hidden"] = int(hidden["head_hidden"]) + 1
				var label := _hit_label(head_hit)
				hit_counts[mode_name][label] = int(hit_counts[mode_name].get(label, 0)) + 1
			if not chest_hit.is_empty():
				hidden["chest_hidden"] = int(hidden["chest_hidden"]) + 1
				var label := _hit_label(chest_hit)
				hit_counts[mode_name][label] = int(hit_counts[mode_name].get(label, 0)) + 1
			var state: Dictionary = run_state[mode_name]
			if both_hidden:
				hidden["both_hidden"] = int(hidden["both_hidden"]) + 1
				if int(state["run"]) == 0:
					state["start"] = distance
				state["run"] = int(state["run"]) + 1
				hidden["longest"] = maxi(int(hidden["longest"]), int(state["run"]))
			elif int(state["run"]) > 0:
				var run_count := int(state["run"])
				var run_start := float(state["start"])
				var start_sample: Array = _sample_path(points, length, run_start)
				var end_sample: Array = _sample_path(points, length, maxf(0.0, distance - step))
				hidden["runs"].append({
					"start_s": snappedf(run_start / SPEED_MPS, 0.01),
					"duration_ms": roundi(1000.0 * run_count / SAMPLE_HZ),
					"start_xz": [snappedf(start_sample[0].x, 0.01), snappedf(start_sample[0].y, 0.01)],
					"end_xz": [snappedf(end_sample[0].x, 0.01), snappedf(end_sample[0].y, 0.01)],
				})
				state["run"] = 0
			for aspect_name in ASPECTS:
				var aspect: float = ASPECTS[aspect_name]
				var stats: Dictionary = aspect_stats[aspect_name][mode_name]
				if absf(head_local.x) > span * aspect * 0.5 or absf(head_local.y) > span * 0.5 or head_local.z >= 0.0:
					stats["off_screen"] = int(stats["off_screen"]) + 1
				var retreat_on_screen := absf(retreat_local.x) <= span * aspect * 0.5 and absf(retreat_local.y) <= span * 0.5 and retreat_local.z < 0.0
				if not retreat_on_screen:
					stats["retreat_offscreen"] = int(stats["retreat_offscreen"]) + 1
					stats["_retreat_run"] = 0
				elif not retreat_hit.is_empty():
					stats["retreat_occluded"] = int(stats["retreat_occluded"]) + 1
					stats["_retreat_run"] = int(stats["_retreat_run"]) + 1
					stats["_retreat_longest"] = maxi(int(stats["_retreat_longest"]), int(stats["_retreat_run"]))
					if stats["first_retreat_occluded_xz"] == null:
						stats["first_retreat_occluded_xz"] = [snappedf(position.x, 0.01), snappedf(position.y, 0.01)]
				else:
					stats["_retreat_run"] = 0
		for landmark in layout["landmarks"]:
			var lx := float(landmark["position_xz"][0])
			var lz := float(landmark["position_xz"][1])
			if position.distance_to(Vector2(lx, lz)) <= float(landmark["radius_m"]) + 1.2:
				var entry: Dictionary = landmark_stats[String(landmark["id"])]
				entry["samples"] = int(entry["samples"]) + 1
				if both_flags["raw"]:
					entry["both_hidden_samples"] = int(entry["both_hidden_samples"]) + 1
				if both_flags["mitigated"]:
					entry["mitigated_both_hidden_samples"] = int(entry["mitigated_both_hidden_samples"]) + 1

	for mode_name in modes:
		var hidden: Dictionary = hidden_by_mode[mode_name]
		var state: Dictionary = run_state[mode_name]
		if int(state["run"]) > 0:
			var run_count := int(state["run"])
			var run_start := float(state["start"])
			var start_sample: Array = _sample_path(points, length, run_start)
			var end_sample: Array = _sample_path(points, length, length)
			hidden["runs"].append({
				"start_s": snappedf(run_start / SPEED_MPS, 0.01),
				"duration_ms": roundi(1000.0 * run_count / SAMPLE_HZ),
				"start_xz": [snappedf(start_sample[0].x, 0.01), snappedf(start_sample[0].y, 0.01)],
				"end_xz": [snappedf(end_sample[0].x, 0.01), snappedf(end_sample[0].y, 0.01)],
			})
		for aspect_name in ASPECTS:
			var stats: Dictionary = aspect_stats[aspect_name][mode_name]
			stats["head_hidden"] = hidden["head_hidden"]
			stats["chest_hidden"] = hidden["chest_hidden"]
			stats["both_hidden"] = hidden["both_hidden"]
			stats["longest_hidden_ms"] = roundi(1000.0 * int(hidden["longest"]) / SAMPLE_HZ)
			stats["hidden_runs"] = hidden["runs"]
			stats["blocker_hits"] = hit_counts[mode_name]
			stats["retreat_longest_occluded_ms"] = roundi(1000.0 * int(stats["_retreat_longest"]) / SAMPLE_HZ)
			stats.erase("_retreat_run")
			stats.erase("_retreat_longest")
	for key in landmark_stats:
		var entry: Dictionary = landmark_stats[key]
		entry["both_hidden_ms"] = roundi(1000.0 * int(entry["both_hidden_samples"]) / SAMPLE_HZ)
		entry["mitigated_both_hidden_ms"] = roundi(1000.0 * int(entry["mitigated_both_hidden_samples"]) / SAMPLE_HZ)
	var relevant_landmarks := []
	for key in landmark_stats:
		if int(landmark_stats[key]["samples"]) > 0:
			relevant_landmarks.append(landmark_stats[key])
	return {
		"route": route["id"], "kind": route["kind"], "length_m": snappedf(length, 0.01),
		"duration_s": snappedf(length / SPEED_MPS, 0.01), "samples": sample_count,
		"span_m": span, "cutaway_occluders": cutaway_ids.size() if cutaway_enabled else 0,
		"aspects": aspect_stats, "landmarks_crossed": relevant_landmarks,
	}


func _run_occlusion() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var report := {
		"map_id": MAP_ID,
		"content_version": maps_bundle.get("content_version", ""),
		"sample_hz": SAMPLE_HZ, "speed_mps": SPEED_MPS,
		"span_m": camera_config["follow_span_m"],
		"routes": [],
	}
	for route in layout["routes"]:
		if route_id != "all" and String(route["id"]) != route_id:
			continue
		report["routes"].append(_sample_route_occlusion(route))
	print("OCCLUSION_REPORT " + JSON.stringify(report))
	get_tree().quit(0)


func _visible_at(position_xz: Vector2, span: float, aspect: float, target_world: Vector3) -> Dictionary:
	_apply_follow_camera(position_xz, span)
	var local := camera.global_transform.affine_inverse() * target_world
	var on_screen := absf(local.x) <= span * aspect * 0.5 and absf(local.y) <= span * 0.5 and local.z < 0.0
	if not on_screen:
		return {"on_screen": false, "visible": false, "occluder": ""}
	var hit := _ortho_ray_hit(target_world)
	if hit.is_empty():
		return {"on_screen": true, "visible": true, "occluder": ""}
	var hit_position: Vector3 = hit.get("position", Vector3.INF)
	if hit_position.distance_to(target_world) <= 0.4:
		return {"on_screen": true, "visible": true, "occluder": ""}
	return {"on_screen": true, "visible": false, "occluder": _hit_label(hit)}


func _run_blind() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var aspect: float = ASPECTS["16:9"]
	var probes := [
		{
			"id": "first_target_at_spawn", "kind": "spawn_look",
			"anchor": "anchor.spawn_camp", "position_xz": [-31.5, 19.5], "span": "follow",
			"expect_visible": ["landmark.old_moon_gate", "landmark.camp_hearth"],
			"expect_points": [],
		},
		{
			"id": "lookback_at_gate_wilds_follow", "kind": "wilds_lookback",
			"position_xz": [-25.6, 20.0], "span": "follow",
			"expect_visible": ["landmark.old_moon_gate"],
			"expect_points": [],
		},
		{
			"id": "lookback_at_gate_wilds_review", "kind": "wilds_lookback",
			"position_xz": [-25.6, 20.0], "span": "review",
			"expect_visible": ["landmark.old_moon_gate", "landmark.camp_banner"],
			"expect_points": [],
		},
		{
			"id": "fork_cue_follow", "kind": "fork_cue",
			"position_xz": [-3.0, 18.0], "span": "follow",
			"expect_visible": ["landmark.fork_sign"],
			"expect_points": [],
		},
		{
			"id": "fork_overview", "kind": "fork_cue",
			"position_xz": [-3.0, 18.0], "span": "review",
			"expect_visible": ["landmark.fork_sign"],
			"expect_points": [],
		},
		{
			"id": "side_loop_terrace_cue", "kind": "landmark_cue",
			"position_xz": [11.0, 30.0], "span": "review",
			"expect_visible": ["landmark.rock_terrace"],
			"expect_points": [],
		},
		{
			"id": "side_loop_orchard_cue", "kind": "landmark_cue",
			"position_xz": [19.0, 29.0], "span": "review",
			"expect_visible": ["landmark.orchard_wall"],
			"expect_points": [],
		},
		{
			"id": "arena_two_exits", "kind": "boss_retreat",
			"position_xz": [30.0, -12.0], "span": "review",
			"expect_visible": ["landmark.root_crown_altar"],
			"expect_points": ["anchor.altar_entry_main", "anchor.altar_entry_side"],
		},
	]
	var report := {
		"map_id": MAP_ID, "content_version": maps_bundle.get("content_version", ""),
		"aspect": "16:9", "method": "rule_proxy_camera_visibility", "uses_cutaway": false,
		"note": "Automated cue visibility proxy; human blind-navigation review stays pending.",
		"probes": [], "passed": true,
	}
	for definition in probes:
		var position_xz := Vector2(float(definition["position_xz"][0]), float(definition["position_xz"][1]))
		if definition.has("anchor"):
			position_xz = _anchor_position(String(definition["anchor"]))
		var span := _resolve_span(String(definition["span"]))
		var visible_landmarks: Array[String] = []
		var occluded_landmarks := {}
		var offscreen_landmarks: Array[String] = []
		for landmark in layout["landmarks"]:
			var lx := float(landmark["position_xz"][0])
			var lz := float(landmark["position_xz"][1])
			var body_height := float(landmark["height_m"])
			var height := body_height + (0.35 if body_height >= 3.0 else 0.15)
			var target := Vector3(lx, height, lz)
			var result := _visible_at(position_xz, span, aspect, target)
			if result["visible"]:
				visible_landmarks.append(String(landmark["id"]))
			elif result["on_screen"]:
				occluded_landmarks[String(landmark["id"])] = result["occluder"]
			else:
				offscreen_landmarks.append(String(landmark["id"]))
		var visible_points: Array[String] = []
		for point_id in definition["expect_points"]:
			var point := _anchor_position(String(point_id))
			var result := _visible_at(position_xz, span, aspect, Vector3(point.x, 1.0, point.y))
			if result["visible"]:
				visible_points.append(String(point_id))
		var expected_ok := true
		for landmark_id in definition["expect_visible"]:
			if not visible_landmarks.has(String(landmark_id)):
				expected_ok = false
		for point_id in definition["expect_points"]:
			if not visible_points.has(String(point_id)):
				expected_ok = false
		if not expected_ok:
			report["passed"] = false
		report["probes"].append({
			"id": definition["id"], "kind": definition["kind"],
			"position_xz": definition["position_xz"], "span": definition["span"], "span_m": span,
			"visible_landmarks": visible_landmarks,
			"occluded_landmarks": occluded_landmarks,
			"offscreen_landmarks": offscreen_landmarks,
			"visible_points": visible_points,
			"expect_visible": definition["expect_visible"],
			"expect_points": definition["expect_points"],
			"passed": expected_ok,
		})
	print("BLIND_REPORT " + JSON.stringify(report))
	get_tree().quit(0 if report["passed"] else 1)


func _setup_minimap() -> void:
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	add_child(camera)
	var image := Image.load_from_file("res://minimap_base.png")
	if image == null:
		push_error("minimap_base.png is missing")
		get_tree().quit(1)
		return
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var texture_rect := TextureRect.new()
	texture_rect.texture = ImageTexture.create_from_image(image)
	texture_rect.size = Vector2(float(layout["minimap"]["width_px"]), float(layout["minimap"]["height_px"]))
	texture_rect.stretch_mode = TextureRect.STRETCH_KEEP
	canvas.add_child(texture_rect)
	var overlay := MinimapOverlay.new()
	overlay.layout_data = layout
	overlay.size = texture_rect.size
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(overlay)


func add_contact_shadow(parent: Node3D, center: Vector3, footprint: Vector2, material: Material) -> void:
	var decal := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = footprint
	decal.mesh = quad
	decal.material_override = material
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	decal.position = center
	decal.rotation.x = -PI / 2.0
	parent.add_child(decal)


func contact_material() -> StandardMaterial3D:
	var edge := Color("#1d190e00")
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	gradient.colors = PackedColorArray([Color("#1d190e88"), Color("#1d190e69"), edge])
	var mask := GradientTexture2D.new()
	mask.width = 64
	mask.height = 64
	mask.gradient = gradient
	mask.fill = GradientTexture2D.FILL_RADIAL
	mask.fill_from = Vector2(0.5, 0.5)
	mask.fill_to = Vector2(1.0, 0.5)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = mask
	return material


func make_lighting(parent: Node3D, shadows: bool) -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#1d2a2d")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#dce8ef")
	environment.ambient_light_energy = 0.42
	world.environment = environment
	parent.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-49, -38, 0)
	sun.light_energy = 0.68
	sun.light_color = Color("#ffe4c4")
	sun.shadow_enabled = shadows
	sun.shadow_bias = 0.13
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_max_distance = 70
	parent.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-28, 150, 0)
	fill.light_energy = 0.16
	fill.light_color = Color("#cfe0f0")
	fill.shadow_enabled = false
	parent.add_child(fill)


func save_snapshot(path: String) -> void:
	for frame in range(4):
		await RenderingServer.frame_post_draw
	var result := get_viewport().get_texture().get_image().save_png(path)
	if result != OK:
		push_error("Could not save review frame to %s: %s" % [path, error_string(result)])
	get_tree().quit(0 if result == OK else 1)
