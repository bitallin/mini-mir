extends Node3D

# One articulated actor in the shared world: formal GLB, optional bone socket
# attachment, imported animations and lightweight procedural hit recoil.

const AFTERIMAGE_SHADER = preload("res://combat/combat_afterimage.gdshader")

var asset_id := ""
var model: Node3D
var anim: AnimationPlayer
var height_m := 1.6
var current_action := ""
var current_speed := 1.0
var dead := false
var recoil := 0.0
var lunge_distance := 0.0
var lunge_elapsed := 0.0
var lunge_duration := 0.0
var action_lock := 0.0
var action_lengths: Dictionary = {}
var weapon_asset := ""
var weapon_attachment: BoneAttachment3D
var gear_nodes: Array[Node3D] = []
var gear_signature := ""
var _lod0_nodes: Array[MeshInstance3D] = []
var _lod1_nodes: Array[MeshInstance3D] = []
var _far_lod := false
var _shadow_on := true


func _collect_lod_nodes(root: Node) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh == null:
			continue
		if String(mesh.name).ends_with("_LOD1"):
			if not _lod1_nodes.has(mesh):
				_lod1_nodes.append(mesh)
		else:
			if not _lod0_nodes.has(mesh):
				_lod0_nodes.append(mesh)
	_apply_lod_visibility()


# Screen-space crowd LOD: MeshInstance visibility follows the camera's
# projected hero height and shadow casting is budgeted around the hero/target.
func set_crowd_lod(far: bool, cast_shadow: bool) -> void:
	if far == _far_lod and cast_shadow == _shadow_on:
		return
	_far_lod = far
	_shadow_on = cast_shadow
	_apply_lod_visibility()


func _apply_lod_visibility() -> void:
	var keep_lod0: Array[MeshInstance3D] = []
	for node in _lod0_nodes:
		if is_instance_valid(node):
			node.visible = not _far_lod
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _shadow_on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			keep_lod0.append(node)
	_lod0_nodes = keep_lod0
	var keep_lod1: Array[MeshInstance3D] = []
	for node in _lod1_nodes:
		if is_instance_valid(node):
			node.visible = _far_lod
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _shadow_on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			keep_lod1.append(node)
	_lod1_nodes = keep_lod1


func build(entries: Dictionary, asset: String, low: bool, material_cache: Dictionary,
		shadow_material: Material = null, shadow_footprint := Vector2(0.95, 0.85)) -> bool:
	asset_id = asset
	if not entries.has(asset):
		push_error("Combat asset is missing from catalog: " + asset)
		return false
	var entry: Dictionary = entries[asset]
	height_m = float(entry.get("bounds_m", {}).get("max", [0, 1.6, 0])[1])
	action_lengths = entry.get("action_lengths_s", {})
	var scene := load(String(entry["model"])) as PackedScene
	if scene == null:
		push_error("Combat asset did not load: " + String(entry["model"]))
		return false
	model = scene.instantiate() as Node3D
	prepare_asset_materials(model, material_cache, low)
	add_child(model)
	_far_lod = low
	_shadow_on = not low
	_collect_lod_nodes(model)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		anim = players[0] as AnimationPlayer
		if anim != null:
			anim.playback_default_blend_time = 0.08
			for name in anim.get_animation_list():
				if anim.has_animation(name):
					var mode := Animation.LOOP_LINEAR if name in ["idle", "combat_idle", "move", "run"] else Animation.LOOP_NONE
					anim.get_animation(name).loop_mode = mode
	if low and shadow_material != null:
		add_contact_shadow(self, Vector3(0, 0.025, 0), shadow_footprint, shadow_material)
	return true


func attach_weapon(entries: Dictionary, weapon_asset: String, fit: Dictionary, low: bool,
		material_cache: Dictionary) -> void:
	if model == null or not entries.has(weapon_asset):
		return
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		return
	var skeleton := skeletons[0] as Skeleton3D
	var scene := load(String(entries[weapon_asset]["model"])) as PackedScene
	if skeleton == null or scene == null:
		return
	var weapon := scene.instantiate() as Node3D
	prepare_asset_materials(weapon, material_cache, low)
	var attachment := BoneAttachment3D.new()
	skeleton.add_child(attachment)
	attachment.bone_name = String(fit.get("socket", "weapon_r"))
	attachment.add_child(weapon)
	_collect_lod_nodes(weapon)
	var position_m: Array = fit.get("position_m", [0, 0, 0])
	var rotation_deg: Array = fit.get("rotation_deg", [0, 0, 0])
	var scale_values: Array = fit.get("scale", [1, 1, 1])
	var basis := Basis.from_euler(Vector3(deg_to_rad(float(rotation_deg[0])),
		deg_to_rad(float(rotation_deg[1])), deg_to_rad(float(rotation_deg[2]))))
	basis = basis.scaled(Vector3(float(scale_values[0]), float(scale_values[1]), float(scale_values[2])))
	weapon.transform = Transform3D(basis, Vector3(float(position_m[0]), float(position_m[1]), float(position_m[2])))
	weapon_attachment = attachment
	self.weapon_asset = weapon_asset


# Swaps the visible weapon mesh in place. The authoritative equipped item drives
# this; calling it with the already-attached asset is a no-op.
func set_weapon(entries: Dictionary, next_asset: String, fit: Dictionary, low: bool,
		material_cache: Dictionary) -> void:
	if next_asset == weapon_asset and (weapon_attachment != null and is_instance_valid(weapon_attachment)):
		return
	if weapon_attachment != null and is_instance_valid(weapon_attachment):
		var parent := weapon_attachment.get_parent()
		if parent != null:
			parent.remove_child(weapon_attachment)
		weapon_attachment.queue_free()
	weapon_attachment = null
	weapon_asset = ""
	if next_asset.is_empty():
		return
	attach_weapon(entries, next_asset, fit, low, material_cache)


# Attaches character-space gear meshes (armor, helm, boots, trinkets) as model
# children so the authoritative equipped set drives the visible silhouette.
func set_gear_assets(entries: Dictionary, asset_ids: Array, low: bool, material_cache: Dictionary) -> void:
	var sorted_ids: Array[String] = []
	for value in asset_ids:
		var asset_id := String(value)
		if not asset_id.is_empty() and not sorted_ids.has(asset_id):
			sorted_ids.append(asset_id)
	sorted_ids.sort()
	var signature := "|".join(sorted_ids)
	if signature == gear_signature:
		return
	gear_signature = signature
	for node in gear_nodes:
		if node != null and is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.queue_free()
	gear_nodes.clear()
	if model == null:
		return
	for asset_id in sorted_ids:
		if not entries.has(asset_id):
			continue
		var entry: Dictionary = entries[asset_id]
		if String(entry.get("category", "")) != "gear":
			continue
		var scene := load(String(entry.get("model", ""))) as PackedScene
		if scene == null:
			continue
		var gear := scene.instantiate() as Node3D
		prepare_asset_materials(gear, material_cache, low)
		model.add_child(gear)
		_collect_lod_nodes(gear)
		gear_nodes.append(gear)


static func prepare_asset_materials(node: Node, cache: Dictionary, low: bool) -> void:
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		var is_lod1 := String(instance.name).ends_with("_LOD1")
		instance.visible = is_lod1 if low else not is_lod1
		if instance.mesh == null:
			continue
		for slot in instance.mesh.get_surface_count():
			var imported := instance.mesh.surface_get_material(slot) as StandardMaterial3D
			if imported == null:
				continue
			var key := imported.resource_name
			if cache.has(key):
				instance.set_surface_override_material(slot, cache[key])
				continue
			var painted := imported.duplicate() as StandardMaterial3D
			painted.vertex_color_use_as_albedo = true
			painted.cull_mode = BaseMaterial3D.CULL_BACK
			cache[key] = painted
			instance.set_surface_override_material(slot, painted)


static func add_contact_shadow(parent: Node3D, center: Vector3, footprint: Vector2, material: Material) -> void:
	var decal := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = footprint
	decal.mesh = quad
	decal.material_override = material
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	decal.position = center
	decal.rotation.x = -PI / 2.0
	parent.add_child(decal)


func action_length(action: String) -> float:
	return maxf(0.1, float(action_lengths.get(action, 0.8)))


func has_action(action: String) -> bool:
	return anim != null and anim.has_animation(action)


func play_loop(action: String, speed_scale := 1.0) -> void:
	if anim == null or dead or action_lock > 0.0:
		return
	if not anim.has_animation(action):
		return
	if current_action == action and anim.is_playing():
		anim.speed_scale = speed_scale
		return
	current_action = action
	current_speed = speed_scale
	anim.play(action)
	anim.speed_scale = speed_scale


func play_action(action: String, speed_scale := 1.0, restart := true) -> void:
	if anim == null or dead:
		return
	if not anim.has_animation(action):
		return
	action_lock = 0.0
	if not restart and current_action == action and anim.is_playing():
		return
	current_action = action
	current_speed = speed_scale
	anim.play(action)
	anim.seek(0.0, true)
	anim.speed_scale = speed_scale


# Short one-shot reaction (toggle stance, stun, flinch) that holds the idle /
# move state machine for `hold_s` before locomotion resumes.
func play_oneshot(action: String, speed_scale := 1.0, hold_s := -1.0) -> bool:
	if anim == null or dead or not anim.has_animation(action):
		return false
	var length := anim.get_animation(action).length / maxf(0.05, speed_scale)
	current_action = action
	current_speed = speed_scale
	anim.play(action)
	anim.seek(0.0, true)
	anim.speed_scale = speed_scale
	action_lock = maxf(0.05, length if hold_s <= 0.0 else hold_s)
	return true


# Builds a translucent snapshot of the current skinned pose for dash / heavy
# skill afterimages. The caller adds it to the stage and fades `material.alpha`.
func create_afterimage(tint: Color) -> Dictionary:
	if model == null or anim == null or dead:
		return {}
	var ghost := model.duplicate() as Node3D
	if ghost == null:
		return {}
	var sources := model.find_children("*", "Skeleton3D", true, false)
	var copies := ghost.find_children("*", "Skeleton3D", true, false)
	for index in mini(sources.size(), copies.size()):
		var source := sources[index] as Skeleton3D
		var copy := copies[index] as Skeleton3D
		if source == null or copy == null:
			continue
		for bone in mini(source.get_bone_count(), copy.get_bone_count()):
			copy.set_bone_pose_position(bone, source.get_bone_pose_position(bone))
			copy.set_bone_pose_rotation(bone, source.get_bone_pose_rotation(bone))
			copy.set_bone_pose_scale(bone, source.get_bone_pose_scale(bone))
	for child in ghost.find_children("*", "AnimationPlayer", true, false):
		var player := child as AnimationPlayer
		if player == null:
			continue
		player.stop()
		var parent := player.get_parent()
		if parent != null:
			parent.remove_child(player)
		player.queue_free()
	var material := ShaderMaterial.new()
	material.shader = AFTERIMAGE_SHADER
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("alpha", 0.5)
	for child in ghost.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh == null:
			continue
		mesh.material_override = material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return {"node": ghost, "material": material}


func play_death() -> void:
	if dead:
		return
	dead = true
	recoil = 0.0
	lunge_distance = 0.0
	lunge_elapsed = 0.0
	lunge_duration = 0.0
	action_lock = 0.0
	current_action = ""
	if anim != null and anim.has_animation("death"):
		anim.play("death")
		anim.seek(0.0, true)
		anim.speed_scale = 1.0
		current_action = "death"


func revive() -> void:
	dead = false
	recoil = 0.0
	lunge_distance = 0.0
	lunge_elapsed = 0.0
	lunge_duration = 0.0
	action_lock = 0.0
	current_action = ""
	if model != null:
		model.rotation = Vector3.ZERO
		model.position = Vector3.ZERO
	play_loop("idle")


func kick_recoil(amount := 1.0) -> void:
	recoil = maxf(recoil, amount)


func lunge(distance_m: float, duration: float) -> void:
	lunge_distance = maxf(0.0, distance_m)
	lunge_duration = maxf(0.05, duration)
	lunge_elapsed = 0.0


func snap_facing(direction: Vector2) -> void:
	if direction.length_squared() > 1e-6:
		rotation.y = atan2(-direction.x, -direction.y)


func face(direction: Vector2, delta: float, rate := 16.0) -> void:
	if direction.length_squared() > 1e-6:
		rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.y), 1.0 - exp(-rate * delta))


func _process(delta: float) -> void:
	if action_lock > 0.0:
		action_lock = maxf(0.0, action_lock - delta)
		if action_lock <= 0.0 and not dead:
			current_action = ""
	var had_recoil := recoil > 0.0
	if had_recoil:
		recoil = move_toward(recoil, 0.0, delta * 5.5)
	var lunge_progress := 0.0
	if lunge_duration > 0.0:
		lunge_elapsed += delta
		var t := clampf(lunge_elapsed / lunge_duration, 0.0, 1.0)
		var out := 1.0 - pow(1.0 - clampf(t / 0.35, 0.0, 1.0), 2.0)
		var back := 1.0 - smoothstep(0.55, 1.0, t)
		lunge_progress = out * back
		if t >= 1.0:
			lunge_duration = 0.0
			lunge_progress = 0.0
	if not had_recoil and lunge_duration <= 0.0:
		if recoil <= 0.001 and model != null and (absf(model.rotation.x) > 0.0001 or absf(model.position.z) > 0.0001):
			model.rotation.x = 0.0
			model.position.z = 0.0
		return
	if model != null:
		var blend := 1.0 - exp(-delta * 18.0)
		var target_rot := -0.10 * recoil + 0.16 * lunge_progress
		var target_z := 0.055 * recoil - lunge_distance * lunge_progress
		model.rotation.x = lerpf(model.rotation.x, target_rot, blend)
		model.position.z = lerpf(model.position.z, target_z, blend)
		if recoil <= 0.001 and lunge_duration <= 0.0:
			model.rotation.x = 0.0
			model.position.z = 0.0
