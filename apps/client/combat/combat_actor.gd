extends Node3D

# One articulated actor in the shared world: formal GLB, optional bone socket
# attachment, imported animations, sampled blade trail, bone-attached gear and
# lightweight procedural hit recoil.

const AFTERIMAGE_SHADER = preload("res://combat/combat_afterimage.gdshader")
const BLADE_TRAIL = preload("res://combat/combat_blade_trail.gd")
const ATTACK_CATALOG = preload("res://combat/combat_attack_catalog.gd")
const ATTACK_CYCLE = preload("res://combat/combat_attack_cycle.gd")
const BOSS_PRESENTATION = preload("res://combat/boss_presentation.gd")
const LOCOMOTION := ["idle", "combat_idle", "move", "run"]
const VISUAL_FLIP := Basis(Vector3(0.0, 1.0, 0.0), PI)

# Emitted by the unified Attack Cycle. The stage uses these for HUD/debug
# diagnostics; hit-stop and damage still follow authoritative server events.
signal attack_started(action: String)
signal attack_phase_changed(phase: String)
signal attack_impact(action: String)
signal attack_finished(action: String)
signal attack_aborted(action: String, reason: String)

# Equipped gear is authored in the legacy 1.66 m character space. Each style
# maps rigidly onto a production bone (split pairs attach per side) with a
# rest-space fit that matches the 2.03 m body and the new armour volume.
const GEAR_RULES := {
	"helm": {"bone": "Head", "scale": Vector3(1.04, 1.04, 1.02), "offset": Vector3(0.0, 0.085, 0.012)},
	"vest": {"bone": "spine_03", "scale": Vector3(1.03, 1.03, 0.88), "offset": Vector3(0.0, 0.04, 0.012)},
	"plate": {"bone": "spine_03", "scale": Vector3(1.03, 1.03, 0.88), "offset": Vector3(0.0, 0.04, 0.012)},
	"belt": {"bone": "spine_01", "scale": Vector3(1.0, 1.0, 0.82), "offset": Vector3(0.0, 0.115, 0.02)},
	"amulet": {"bone": "spine_03", "scale": Vector3(1.05, 1.05, 1.0), "offset": Vector3(0.0, 0.02, -0.02)},
	"medal": {"bone": "spine_03", "scale": Vector3(1.05, 1.05, 1.0), "offset": Vector3(0.0, 0.02, -0.035)},
	"ring": {"bone": "hand_l", "scale": 1.1, "target_offset": Vector3(-0.07, 0.0, 0.02),
		"source_center": Vector3(-0.33, 0.924, -0.06)},
	"boots": {"split": true, "scale": 1.0, "offset_y": 0.0, "offset_z": 0.0, "source_x": 0.135},
	"bracer": {"split": true, "scale": 1.10, "source_center": Vector3(0.335, 1.0, -0.055)},
}
const GEAR_TINT := Color(0.6, 0.64, 0.76, 1.0)

var asset_id := ""
var model: Node3D
var anim: AnimationPlayer
var anim_tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback
var _state_speeds: Dictionary = {}
var attack_cycle: RefCounted
var attack_profile: Dictionary = {}
var attack_active := false
var manual_mode := false
var height_m := 1.6
var current_action := ""
var current_speed := 1.0
var dead := false
var recoil := 0.0
var lunge_distance := 0.0
var lunge_elapsed := 0.0
var lunge_duration := 0.0
var lunge_peak_s := -1.0
var action_lock := 0.0
var action_lengths: Dictionary = {}
var weapon_asset := ""
var weapon_attachment: BoneAttachment3D
var gear_nodes: Array[Node3D] = []
var gear_signature := ""
var blade_trail: MeshInstance3D
var _weapon_model: Node3D
var _weapon_tip_local := Vector3(0.0, 1.0, 0.0)
var _weapon_base_local := Vector3(0.0, 0.3, 0.0)
var _skeleton: Skeleton3D
var _gear_attachments: Dictionary = {}
var _lod0_nodes: Array[MeshInstance3D] = []
var _lod1_nodes: Array[MeshInstance3D] = []
var _far_lod := false
var _shadow_on := true
var _freeze_left := 0.0
var _frozen := false
var _freeze_state := ""
var _freeze_prev_speed := 1.0
var _deferred_freeze_s := 0.0
var _boss_template := ""
var _boss_low_quality := false
var _boss_vfx_enabled := true
var _boss_rite
var _boss_materials: Array[Material] = []
var _boss_rest_position := Vector3.ZERO
var _boss_rest_rotation := Vector3.ZERO
var _boss_rest_scale := Vector3.ONE
var _boss_phase := ""
var _boss_phase_elapsed := 0.0
var _boss_phase_duration := 0.0
var _boss_clock := 0.0
var _boss_enraged := false
var _boss_dead_ritual := false
var _boss_fury := 0.0
var _boss_dissolve := 0.0
var _boss_impact := 0.0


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
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	if not skeletons.is_empty():
		_skeleton = skeletons[0] as Skeleton3D
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		anim = players[0] as AnimationPlayer
		if anim != null:
			anim.playback_default_blend_time = 0.08
			for name in anim.get_animation_list():
				if anim.has_animation(name):
					var mode := Animation.LOOP_LINEAR if name in LOCOMOTION else Animation.LOOP_NONE
					anim.get_animation(name).loop_mode = mode
			_build_animation_tree()
	blade_trail = BLADE_TRAIL.new()
	blade_trail.process_priority = 20
	blade_trail.name = "BladeTrail"
	add_child(blade_trail)
	if low and shadow_material != null:
		add_contact_shadow(self, Vector3(0, 0.025, 0), shadow_footprint, shadow_material)
	return true


func attach_weapon(entries: Dictionary, weapon_asset: String, fit: Dictionary, low: bool,
		material_cache: Dictionary) -> void:
	if model == null or not entries.has(weapon_asset):
		return
	if _skeleton == null:
		var skeletons := model.find_children("*", "Skeleton3D", true, false)
		if skeletons.is_empty():
			return
		_skeleton = skeletons[0] as Skeleton3D
	var skeleton := _skeleton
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
	_weapon_model = weapon
	var blade := _weapon_blade_points(weapon)
	_weapon_tip_local = blade["tip"]
	_weapon_base_local = blade["base"]
	if blade_trail != null:
		blade_trail.configure(weapon, _weapon_tip_local, _weapon_base_local, low)


# Blade tip / base in weapon-root space from the actual mesh bounds, so the
# sampled trail follows whatever weapon is equipped (sword, greatsword, axe,
# polearm or crescent staff).
func _weapon_blade_points(weapon: Node3D) -> Dictionary:
	var box := AABB()
	var has_box := false
	for child in weapon.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance == null or instance.mesh == null or String(instance.name).ends_with("_LOD1"):
			continue
		var local := Transform3D.IDENTITY
		var node: Node = instance
		while node != null and node != weapon:
			if node is Node3D:
				local = (node as Node3D).transform * local
			node = node.get_parent()
		var part: AABB = local * instance.mesh.get_aabb()
		if not has_box:
			box = part
			has_box = true
		else:
			box = box.merge(part)
	if not has_box:
		return {"tip": Vector3(0.0, 1.0, 0.0), "base": Vector3(0.0, 0.3, 0.0)}
	var min_y := box.position.y + box.size.y * 0.42
	var best := Vector3(box.get_center().x, box.end.y, box.get_center().z)
	var best_len := -1.0
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var corner := Vector3(
					box.end.x if ix == 1 else box.position.x,
					box.end.y if iy == 1 else box.position.y,
					box.end.z if iz == 1 else box.position.z)
				if corner.y < min_y:
					continue
				var length := corner.length()
				if length > best_len:
					best_len = length
					best = corner
	var tip := best * 0.98
	# Ribbon spans the outer ~36% of the weapon so the trail reads as a sharp
	# edge sweep, not a sheet, on every weapon length.
	return {"tip": tip, "base": tip * 0.64}


# Starts the sampled blade trail for the active clip. Returns false when no
# weapon or trail is available so callers can fall back.
func begin_blade_trail(colors: Array, duration: float, intensity := 1.0, sample_life := 0.2,
		delay := 0.0) -> bool:
	if blade_trail == null or _weapon_model == null or not is_instance_valid(_weapon_model):
		return false
	blade_trail.configure(_weapon_model, _weapon_tip_local, _weapon_base_local, _far_lod)
	blade_trail.begin(colors, duration, intensity, sample_life, delay)
	return blade_trail.is_emitting()


func clear_blade_trail() -> void:
	if blade_trail != null:
		blade_trail.clear()


# Freezes the animation briefly on confirmed contact (presentation hit-stop).
# Implemented by zeroing only the active AnimationTree state's TimeScale so the
# state machine never resets and resumes at its exact planned speed.
func freeze_animation(seconds: float) -> void:
	if seconds <= 0.0 or anim == null:
		return
	_freeze_left = maxf(_freeze_left, seconds)
	if _frozen:
		return
	_frozen = true
	_freeze_state = _current_state
	_freeze_prev_speed = float(_state_speeds.get(_freeze_state, 1.0))
	_apply_state_speed(_freeze_state, 0.0)


func _release_freeze() -> void:
	if _frozen and not _freeze_state.is_empty() and anim_tree != null and _current_state == _freeze_state:
		_apply_state_speed(_freeze_state, _freeze_prev_speed)
	_frozen = false
	_freeze_left = 0.0
	_freeze_state = ""
	_deferred_freeze_s = 0.0


# Hit-stop requested at authoritative impact: if the Attack Cycle has not
# emitted its impact boundary yet, freeze exactly on that boundary.
func freeze_animation_at_impact(seconds: float) -> void:
	if seconds <= 0.0:
		return
	if attack_active and attack_cycle != null and attack_cycle.active and attack_cycle.impact_pending():
		_deferred_freeze_s = maxf(_deferred_freeze_s, seconds)
		return
	freeze_animation(seconds)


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
	_weapon_model = null
	clear_blade_trail()
	if next_asset.is_empty():
		return
	attach_weapon(entries, next_asset, fit, low, material_cache)


# Attaches character-space gear meshes (armor, helm, boots, trinkets) to the
# production skeleton. Single pieces ride their bone rigidly; paired pieces
# (boots, bracers) are split left/right so each half follows its limb.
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
			_lod0_nodes.erase(node as MeshInstance3D)
			_lod1_nodes.erase(node as MeshInstance3D)
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.queue_free()
	gear_nodes.clear()
	if model == null:
		return
	if _skeleton == null:
		var skeletons := model.find_children("*", "Skeleton3D", true, false)
		if skeletons.is_empty():
			return
		_skeleton = skeletons[0] as Skeleton3D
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
		_prepare_gear_materials(gear, material_cache, low)
		_attach_gear(gear, asset_id)
		gear.queue_free()
	_apply_lod_visibility()


# Legacy gear materials were tuned bright for the 1.66 m prototype; tint them
# toward the production steel/blue palette while keeping their set accents.
static func _prepare_gear_materials(node: Node, cache: Dictionary, low: bool) -> void:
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
			var key := "gear_tint:" + imported.resource_name
			if cache.has(key):
				instance.set_surface_override_material(slot, cache[key])
				continue
			var painted := imported.duplicate() as StandardMaterial3D
			painted.vertex_color_use_as_albedo = true
			painted.cull_mode = BaseMaterial3D.CULL_BACK
			painted.albedo_color = GEAR_TINT
			painted.metallic = 0.45
			painted.roughness = 0.62
			cache[key] = painted
			instance.set_surface_override_material(slot, painted)


func _gear_rule(asset_id: String) -> Dictionary:
	var key := asset_id.to_lower()
	for token: String in ["helm", "greathelm", "amulet", "medal", "bracer", "ring", "boots", "belt", "vest", "plate", "cuirass"]:
		if key.ends_with("_" + token) or key.contains("_" + token + "_"):
			if token == "greathelm":
				return GEAR_RULES["helm"]
			if token == "cuirass":
				return GEAR_RULES["plate"]
			return GEAR_RULES[token]
	return GEAR_RULES["vest"]


func _gear_attachment(bone_name: String) -> BoneAttachment3D:
	if _gear_attachments.has(bone_name):
		var cached: Variant = _gear_attachments[bone_name]
		if cached != null and is_instance_valid(cached):
			return cached as BoneAttachment3D
	var attachment := BoneAttachment3D.new()
	_skeleton.add_child(attachment)
	attachment.bone_name = bone_name
	_gear_attachments[bone_name] = attachment
	return attachment


func _bone_rest(skeleton: Skeleton3D, bone_name: String) -> Transform3D:
	var index := skeleton.find_bone(bone_name)
	if index < 0:
		return Transform3D.IDENTITY
	return skeleton.get_bone_global_rest(index)


# Visual-space fit -> attachment-local transform. `fit` maps gear-space points
# (front -Z, feet y=0) onto the rest pose; the skeleton sits under the 180°
# model root so visual space is rotated back into skeleton space.
func _attach_transform(skeleton: Skeleton3D, bone_name: String, fit: Transform3D) -> Transform3D:
	var rest := _bone_rest(skeleton, bone_name)
	return rest.affine_inverse() * Transform3D(VISUAL_FLIP.inverse(), Vector3.ZERO) * fit


func _gear_scale(rule: Dictionary) -> Vector3:
	var value: Variant = rule.get("scale", 1.0)
	if value is Vector3:
		return value
	return Vector3.ONE * float(value)


func _gear_fit(rule: Dictionary, side: float) -> Transform3D:
	var scale_value := _gear_scale(rule)
	var scalar := scale_value.x
	if bool(rule.get("split", false)):
		if rule.has("source_center"):
			# Bracer: wrap the forearm, rotating the vertical legacy wrap onto
			# the horizontal rest arm (right = -X, left = +X in visual space).
			var source: Vector3 = rule["source_center"]
			source.x *= side
			var target_map := {
				"r": Vector3(0.585, 1.4555, 0.069),
				"l": Vector3(-0.585, 1.4555, 0.069),
			}
			var target: Vector3 = target_map["r" if side > 0.0 else "l"]
			var angle := -PI * 0.5 if side > 0.0 else PI * 0.5
			var rotation := Basis(Vector3(0.0, 0.0, 1.0), angle)
			var basis := Basis.IDENTITY.scaled(scale_value) * rotation
			var origin := target - basis * source
			return Transform3D(basis, origin)
		# Boots: uniform scale around the origin, then nudge each boot onto
		# the production foot centre.
		var source_x := float(rule.get("source_x", 0.135))
		var offset := Vector3(side * (0.114 - source_x * scalar),
				float(rule.get("offset_y", 0.0)), float(rule.get("offset_z", 0.0)))
		return Transform3D(Basis.IDENTITY.scaled(scale_value), offset)
	if rule.has("target_offset"):
		var bone_name := String(rule["bone"])
		var hand_rest := _bone_rest(_skeleton, bone_name)
		var hand_visual := VISUAL_FLIP * hand_rest.origin
		var target := hand_visual + (rule["target_offset"] as Vector3)
		var source_box: Vector3 = rule.get("source_center", Vector3.ZERO)
		var fit_basis := Basis.IDENTITY.scaled(scale_value)
		return Transform3D(fit_basis, target - fit_basis * source_box)
	return Transform3D(Basis.IDENTITY.scaled(scale_value), rule.get("offset", Vector3.ZERO))


func _attach_gear(gear: Node3D, asset_id: String) -> void:
	var rule := _gear_rule(asset_id)
	var split := bool(rule.get("split", false))
	var pieces: Array[Dictionary] = []
	for child in gear.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		pieces.append({"instance": instance, "lod1": String(instance.name).ends_with("_LOD1")})
	if pieces.is_empty():
		return
	if not split:
		var bone_name := String(rule.get("bone", "spine_03"))
		var attachment := _gear_attachment(bone_name)
		var local := _attach_transform(_skeleton, bone_name, _gear_fit(rule, 1.0))
		var tag := asset_id.get_slice(".", 1) if asset_id.contains(".") else asset_id
		for item in pieces:
			var source: MeshInstance3D = item["instance"]
			var lod1: bool = item["lod1"]
			var instance := _clone_instance(source, source.mesh, lod1, tag + ("_LOD1" if lod1 else ""))
			for surface in source.mesh.get_surface_count():
				var override := source.get_surface_override_material(surface)
				if override != null:
					instance.set_surface_override_material(surface, override)
				elif source.mesh.surface_get_material(surface) != null:
					instance.set_surface_override_material(surface, source.mesh.surface_get_material(surface))
			instance.transform = local
			attachment.add_child(instance)
			_register_gear_node(instance, lod1)
		return
	# Paired pieces: right side (gear x > 0, visual +X) -> *_r bones.
	for side in [1.0, -1.0]:
		var suffix := "r" if side > 0.0 else "l"
		var bone_name := "foot_" + suffix if rule.has("source_x") else "lowerarm_" + suffix
		var attachment := _gear_attachment(bone_name)
		var local := _attach_transform(_skeleton, bone_name, _gear_fit(rule, side))
		var tag := asset_id.get_slice(".", 1) if asset_id.contains(".") else asset_id
		for item in pieces:
			var source: MeshInstance3D = item["instance"]
			var lod1: bool = item["lod1"]
			var split_mesh := _split_mesh_half(source.mesh, side)
			if split_mesh == null:
				continue
			var instance := _clone_instance(source, split_mesh, lod1,
				"%s_%s%s" % [tag, suffix.to_upper(), "_LOD1" if lod1 else ""])
			for surface in split_mesh.get_surface_count():
				var source_surface := int(split_mesh.get_meta("source_surface_%d" % surface)) if split_mesh.has_meta("source_surface_%d" % surface) else surface
				var override := source.get_surface_override_material(source_surface)
				if override != null:
					instance.set_surface_override_material(surface, override)
				elif source.mesh.surface_get_material(source_surface) != null:
					instance.set_surface_override_material(surface, source.mesh.surface_get_material(source_surface))
			instance.transform = local
			attachment.add_child(instance)
			_register_gear_node(instance, lod1)


func _clone_instance(source: MeshInstance3D, mesh: Mesh, lod1: bool, node_name: String) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.visible = lod1 if _far_lod else not lod1
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _shadow_on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


func _register_gear_node(instance: MeshInstance3D, lod1: bool) -> void:
	gear_nodes.append(instance)
	if lod1:
		_lod1_nodes.append(instance)
	else:
		_lod0_nodes.append(instance)


# Builds one half of a paired gear mesh by keeping triangles whose centroid
# lies on `side` of x=0. Vertex buffers are shared; only the index list is
# filtered, and per-surface source indices are recorded for material copying.
func _split_mesh_half(source: Mesh, side: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		if arrays.is_empty():
			continue
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var source_indices: PackedInt32Array = PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] != null:
			source_indices = arrays[Mesh.ARRAY_INDEX]
		else:
			for i in vertices.size():
				source_indices.append(i)
		var kept := PackedInt32Array()
		for i in range(0, source_indices.size(), 3):
			if i + 2 >= source_indices.size():
				break
			var a := vertices[source_indices[i]]
			var b := vertices[source_indices[i + 1]]
			var c := vertices[source_indices[i + 2]]
			if (a.x + b.x + c.x) * side > 0.0:
				kept.append(source_indices[i])
				kept.append(source_indices[i + 1])
				kept.append(source_indices[i + 2])
		if kept.is_empty():
			continue
		var copy: Array = arrays.duplicate()
		copy[Mesh.ARRAY_INDEX] = kept
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, copy)
		out.set_meta("source_surface_%d" % (out.get_surface_count() - 1), surface)
	return out if out.get_surface_count() > 0 else null


const REGALIA := preload("res://combat/boss_regalia.gdshader")
const BOSS_EDGE := {
	"MorgenArmor": Color("b7f4de"), "MireMatriarchHide": Color("d5fa9a"),
	"ForgeTyrantIron": Color("ffc091"), "FrostDuchessRobe": Color("afedff"),
	"MoonlordPlate": Color("f9baff"),
}
const BOSS_LIGHT := {
	"MorgenCloth": Color("30fdd8"), "MireMatriarchCrown": Color("ff2685"),
	"ForgeTyrantMagma": Color("ff510d"), "FrostDuchessPlate": Color("30beff"),
	"MoonlordVoid": Color("b34aff"),
}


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
			if BOSS_LIGHT.has(key):
				painted.emission_enabled = true
				painted.emission = BOSS_LIGHT[key]
				painted.albedo_color = BOSS_LIGHT[key]
				painted.emission_energy_multiplier = 1.65
			elif BOSS_EDGE.has(key):
				var regalia := ShaderMaterial.new()
				regalia.shader = REGALIA
				regalia.set_shader_parameter("grain", imported.albedo_texture)
				regalia.set_shader_parameter("edge", BOSS_EDGE[key])
				regalia.set_shader_parameter("metal", 0.05 if key == "MireMatriarchHide" else 0.4)
				cache[key] = regalia
				instance.set_surface_override_material(slot, regalia)
				continue
			cache[key] = painted
			instance.set_surface_override_material(slot, painted)


func configure_boss(template_id: String, low_quality: bool) -> void:
	if model == null or not BOSS_PRESENTATION.FIGHTS.has(template_id):
		return
	_boss_template = template_id
	_boss_low_quality = low_quality
	_boss_vfx_enabled = true
	_boss_rest_position = model.position
	_boss_rest_rotation = model.rotation
	_boss_rest_scale = model.scale
	_boss_phase = ""
	_boss_phase_elapsed = 0.0
	_boss_phase_duration = 0.0
	_boss_clock = 0.0
	_boss_enraged = false
	_boss_dead_ritual = false
	_boss_fury = 0.0
	_boss_dissolve = 0.0
	_boss_impact = 0.0
	_boss_materials.clear()
	# prepare_asset_materials() intentionally shares cached materials across actors.
	# Bosses need per-instance copies so one enraged or dissolving actor cannot
	# mutate another player's view of the same creature.
	var copies: Dictionary = {}
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		for slot in instance.mesh.get_surface_count():
			var imported := instance.mesh.surface_get_material(slot) as StandardMaterial3D
			if imported == null:
				continue
			var key := imported.resource_name
			if not BOSS_EDGE.has(key) and not BOSS_LIGHT.has(key):
				continue
			var current: Material = instance.get_surface_override_material(slot)
			if current == null:
				current = imported
			if not copies.has(current):
				var copy := current.duplicate() as Material
				if copy == null:
					continue
				copy.resource_name = key
				if copy is ShaderMaterial:
					var regalia := copy as ShaderMaterial
					regalia.set_shader_parameter("fury", 0.0)
					regalia.set_shader_parameter("dissolve", 0.0)
				elif copy is StandardMaterial3D:
					var light := copy as StandardMaterial3D
					light.set_meta("boss_base_color", light.albedo_color)
					light.set_meta("boss_base_emission", light.emission_energy_multiplier)
				copies[current] = copy
				_boss_materials.append(copy)
			instance.set_surface_override_material(slot, copies[current])
	_ensure_boss_rite()
	_apply_boss_materials()


func _ensure_boss_rite() -> void:
	if not _boss_vfx_enabled or _boss_template.is_empty():
		return
	if _boss_rite != null and is_instance_valid(_boss_rite):
		return
	_boss_rite = BOSS_PRESENTATION.new()
	_boss_rite.name = "BossPresentation"
	add_child(_boss_rite)
	_boss_rite.attach(self, _boss_template, _boss_low_quality)


func _stop_boss_rite() -> void:
	if _boss_rite != null and is_instance_valid(_boss_rite):
		_boss_rite.stop()
	_boss_rite = null


func start_boss_intro(seconds := 1.65) -> void:
	if _boss_template.is_empty() or dead:
		return
	_boss_phase = "intro"
	_boss_phase_elapsed = 0.0
	_boss_phase_duration = maxf(0.4, seconds)
	_boss_enraged = false
	_boss_dead_ritual = false
	_boss_fury = 0.0
	_boss_dissolve = 0.0
	_boss_impact = 0.0
	_ensure_boss_rite()
	if _boss_rite != null and is_instance_valid(_boss_rite):
		_boss_rite.start_intro(_boss_phase_duration)
	_apply_boss_materials()


# `animate` is true only when a live client witnesses the threshold crossing.
# Initial/reconnected snapshots restore the persistent phase without replaying
# the full transformation over authoritative telegraphs.
func set_boss_enraged(value: bool, animate := true) -> void:
	if _boss_template.is_empty() or dead:
		return
	if value == _boss_enraged and not animate:
		return
	_boss_enraged = value
	if value:
		if animate:
			_boss_fury = 0.0
			_boss_phase = "enrage"
			_boss_phase_elapsed = 0.0
			_boss_phase_duration = 1.28
			_boss_impact = 1.0
			_ensure_boss_rite()
			if _boss_rite != null and is_instance_valid(_boss_rite):
				_boss_rite.start_enrage(_boss_phase_duration)
		else:
			_boss_fury = 1.0
			if _boss_phase != "death" and _boss_phase != "dead":
				_boss_phase = ""
			_ensure_boss_rite()
			if _boss_rite != null and is_instance_valid(_boss_rite):
				_boss_rite.restore_enraged()
	else:
		if _boss_phase == "enrage":
			_boss_phase = ""
		if _boss_rite != null and is_instance_valid(_boss_rite) and String(_boss_rite.phase_mode) in ["enrage", "enraged"]:
			_stop_boss_rite()
	_apply_boss_materials()


func start_boss_death(seconds := 2.4) -> void:
	if _boss_template.is_empty():
		return
	_boss_phase = "death"
	_boss_phase_elapsed = 0.0
	_boss_phase_duration = maxf(1.0, seconds)
	_boss_dead_ritual = true
	_boss_enraged = false
	_boss_impact = 0.82
	_ensure_boss_rite()
	if _boss_rite != null and is_instance_valid(_boss_rite):
		_boss_rite.start_death(minf(2.25, _boss_phase_duration))
	_apply_boss_materials()


func set_boss_vfx_enabled(enabled: bool) -> void:
	if _boss_template.is_empty() or enabled == _boss_vfx_enabled:
		return
	_boss_vfx_enabled = enabled
	if not enabled:
		_stop_boss_rite()
		return
	_ensure_boss_rite()
	if not dead or _boss_dead_ritual:
		match _boss_phase:
			"intro":
				if _boss_rite != null and is_instance_valid(_boss_rite):
					_boss_rite.start_intro(maxf(0.15, _boss_phase_duration - _boss_phase_elapsed))
			"enrage":
				if _boss_rite != null and is_instance_valid(_boss_rite):
					_boss_rite.start_enrage(maxf(0.15, _boss_phase_duration - _boss_phase_elapsed))
			"death":
				if _boss_rite != null and is_instance_valid(_boss_rite):
					_boss_rite.start_death(maxf(0.2, _boss_phase_duration - _boss_phase_elapsed))
			_:
				if _boss_enraged and _boss_rite != null and is_instance_valid(_boss_rite):
					_boss_rite.restore_enraged()


func _reset_boss_phase() -> void:
	if _boss_template.is_empty():
		return
	_boss_phase = ""
	_boss_phase_elapsed = 0.0
	_boss_phase_duration = 0.0
	_boss_enraged = false
	_boss_dead_ritual = false
	_boss_fury = 0.0
	_boss_dissolve = 0.0
	_boss_impact = 0.0
	if model != null:
		model.position = _boss_rest_position
		model.rotation = _boss_rest_rotation
		model.scale = _boss_rest_scale
	_stop_boss_rite()
	_apply_boss_materials()
	if _boss_vfx_enabled:
		_ensure_boss_rite()


func clear_boss_presentation() -> void:
	_stop_boss_rite()
	_boss_materials.clear()
	_boss_template = ""
	_boss_phase = ""
	_boss_enraged = false
	_boss_dead_ritual = false
	_boss_fury = 0.0
	_boss_dissolve = 0.0


func _apply_boss_materials() -> void:
	for material in _boss_materials:
		if material == null:
			continue
		if material is ShaderMaterial:
			var regalia := material as ShaderMaterial
			regalia.set_shader_parameter("fury", _boss_fury)
			regalia.set_shader_parameter("dissolve", _boss_dissolve)
		elif material is StandardMaterial3D:
			var light := material as StandardMaterial3D
			var base: Color = light.get_meta("boss_base_color", light.albedo_color)
			var base_energy := float(light.get_meta("boss_base_emission", light.emission_energy_multiplier))
			var fade := 1.0 - smoothstep(0.18, 0.96, _boss_dissolve)
			light.albedo_color = Color(base.r, base.g, base.b, base.a * fade)
			light.emission_energy_multiplier = base_energy * (1.0 + 0.42 * _boss_fury) * (0.18 + 0.82 * fade)
			light.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED if _boss_dissolve <= 0.001 else BaseMaterial3D.TRANSPARENCY_ALPHA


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


# --- Unified animation control (AnimationTree + Attack Cycle) ---------------
# Every clip lives in one AnimationTree state machine. Locomotion, reactions and
# utility/dash gestures are states wrapped in a TimeScale node; the unified
# overhead slash is split into four phase states that reference sub-ranges of the
# same authored clip, so the Attack Cycle can stretch Wind-up / Recovery onto the
# authoritative tick window without restarting or duplicating the action.

func _clip_state(action: String, start_s: float, length_s: float) -> AnimationNodeBlendTree:
	var blend := AnimationNodeBlendTree.new()
	var clip := AnimationNodeAnimation.new()
	clip.animation = action
	if length_s > 0.0:
		clip.use_custom_timeline = true
		# Godot stretches the whole source clip onto timeline_length when
		# stretch_time_scale is on (its default); keep the authored frame rate
		# and play only the [start_offset, start_offset + timeline_length] range.
		clip.stretch_time_scale = false
		clip.start_offset = start_s
		clip.timeline_length = length_s
	var speed := AnimationNodeTimeScale.new()
	blend.add_node("clip", clip, Vector2(0, 0))
	blend.add_node("speed", speed, Vector2(220, 0))
	blend.connect_node("speed", 0, "clip")
	blend.connect_node("output", 0, "speed")
	return blend


func _build_animation_tree() -> void:
	if anim == null:
		return
	anim_tree = AnimationTree.new()
	anim_tree.name = "AttackTree"
	# Run after the actor advances its Attack Cycle so state changes take effect
	# in the same frame as their authoritative tick.
	anim_tree.process_priority = 10
	add_child(anim_tree)
	# AnimationTree resolves anim_player relative to itself, not to the actor.
	anim_tree.anim_player = anim_tree.get_path_to(anim)
	var machine := AnimationNodeStateMachine.new()
	for action in anim.get_animation_list():
		machine.add_node(action, _clip_state(action, 0.0, 0.0))
	# Let the sword settle between high and low carry. Attack phases still
	# start immediately so a blend never delays contact.
	if machine.has_node("combat_idle"):
		for source in LOCOMOTION:
			for target in LOCOMOTION:
				if source != target and machine.has_node(source) and machine.has_node(target):
					var transition := AnimationNodeStateMachineTransition.new()
					transition.xfade_time = 0.14
					machine.add_transition(source, target, transition)
	if anim.has_animation(ATTACK_CATALOG.BASIC_ACTION):
		machine.add_node("AttackRaise", _clip_state(ATTACK_CATALOG.BASIC_ACTION,
			0.0, ATTACK_CATALOG.CLIP_RAISE_END_S))
		machine.add_node("AttackHold", _clip_state(ATTACK_CATALOG.BASIC_ACTION,
			ATTACK_CATALOG.CLIP_RAISE_END_S, ATTACK_CATALOG.CLIP_STRIKE_START_S - ATTACK_CATALOG.CLIP_RAISE_END_S))
		machine.add_node("AttackStrike", _clip_state(ATTACK_CATALOG.BASIC_ACTION,
			ATTACK_CATALOG.CLIP_STRIKE_START_S, ATTACK_CATALOG.CLIP_CONTACT_S - ATTACK_CATALOG.CLIP_STRIKE_START_S))
		machine.add_node("AttackRecover", _clip_state(ATTACK_CATALOG.BASIC_ACTION,
			ATTACK_CATALOG.CLIP_CONTACT_S, ATTACK_CATALOG.CLIP_RECOVER_END_S - ATTACK_CATALOG.CLIP_CONTACT_S))
	anim_tree.tree_root = machine
	anim_tree.active = true
	_playback = anim_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	attack_cycle = ATTACK_CYCLE.new()
	attack_cycle.segment_started.connect(_on_attack_segment)
	attack_cycle.phase_changed.connect(_on_attack_phase)
	attack_cycle.impact_reached.connect(_on_attack_impact)
	attack_cycle.finished.connect(_on_attack_finished)
	attack_cycle.aborted.connect(_on_attack_aborted)
	var initial := "idle" if anim.has_animation("idle") else String(anim.get_animation_list()[0])
	_current_state = initial
	_playback.start(initial)
	_apply_state_speed(initial, 1.0)


func _apply_state_speed(state: String, speed: float) -> void:
	if anim_tree == null or state.is_empty():
		return
	_state_speeds[state] = speed
	anim_tree.set("parameters/%s/speed/scale" % state, speed)


func _start_state(state: String, speed: float, restart := true) -> void:
	if _playback == null or state.is_empty():
		return
	speed = maxf(0.01, speed)
	if not restart and _current_state == state:
		if not _frozen:
			_apply_state_speed(state, speed)
		return
	var machine := anim_tree.tree_root as AnimationNodeStateMachine
	if machine.has_transition(_current_state, state):
		_playback.travel(state)
	else:
		_playback.start(state)
	_current_state = state
	_apply_state_speed(state, speed)


var _current_state := ""


func current_tree_state() -> String:
	return _current_state


func set_manual_mode(enabled: bool) -> void:
	manual_mode = enabled
	set_process(not enabled)
	if anim_tree != null:
		anim_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if enabled else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	if blade_trail != null:
		blade_trail.set_manual(enabled)


# Manual stepping entry point for the standalone debug lab (paused/slow-mo).
func manual_advance(delta: float) -> void:
	_advance(delta)


func action_length(action: String) -> float:
	return maxf(0.1, float(action_lengths.get(action, 0.8)))


func has_action(action: String) -> bool:
	return anim != null and anim.has_animation(action)


# Starts the one authoritative swing animation. `profile` comes from
# combat_attack_catalog.profile_for() and already encodes the server timing.
func begin_attack_cycle(profile: Dictionary) -> bool:
	if anim == null or dead or profile.is_empty():
		return false
	var prepared: Dictionary = profile.duplicate(true)
	var action := String(prepared.get("action", ATTACK_CATALOG.BASIC_ACTION))
	if not has_action(action):
		action = ATTACK_CATALOG.BASIC_ACTION
		if not has_action(action):
			return false
		prepared["action"] = action
	prepared = ATTACK_CATALOG.with_clip_length(prepared, action_length(action))
	_release_freeze()
	action_lock = 0.0
	attack_profile = prepared
	attack_active = true
	current_action = action
	current_speed = 1.0
	# attack_cycle.start() emits aborted("replaced") for an in-flight cycle and
	# then segment_started for the new one. Re-assert attack_active afterwards so
	# the replacement's abort signal cannot leave the fresh cycle un-driven.
	attack_cycle.start(prepared)
	attack_active = true
	attack_started.emit(action)
	return true


func cancel_attack(reason := "cancelled") -> void:
	if attack_active or (attack_cycle != null and attack_cycle.active):
		attack_cycle.abort(reason)


func _on_attack_segment(_index: int, segment: Dictionary) -> void:
	var state := String(segment.get("state", ""))
	if state.is_empty():
		return
	_start_state(state, float(segment.get("speed", 1.0)), true)


func _on_attack_phase(phase: String) -> void:
	attack_phase_changed.emit(phase)


func _on_attack_impact() -> void:
	# Hit-stop is applied exactly when the downward cut reaches the impact tick,
	# so it freezes the contact pose/recovery instead of delaying the impact.
	var deferred := _deferred_freeze_s
	_deferred_freeze_s = 0.0
	if deferred > 0.0:
		freeze_animation(deferred)
	attack_impact.emit(String(attack_profile.get("action", current_action)))


func _on_attack_finished() -> void:
	attack_active = false
	attack_finished.emit(String(attack_profile.get("action", current_action)))


func _on_attack_aborted(reason: String) -> void:
	attack_active = false
	_deferred_freeze_s = 0.0
	attack_aborted.emit(String(attack_profile.get("action", current_action)), reason)


func play_loop(action: String, speed_scale := 1.0) -> void:
	if anim == null or dead or action_lock > 0.0:
		return
	# An active Attack Cycle owns the pose; locomotion/idle cannot steal it.
	if attack_active:
		return
	if not has_action(action):
		return
	if _current_state == action:
		if _frozen:
			_state_speeds[action] = maxf(0.01, speed_scale)
			current_speed = speed_scale
		else:
			_apply_state_speed(action, maxf(0.01, speed_scale))
		return
	_release_freeze()
	_start_state(action, speed_scale, true)
	current_action = action
	current_speed = speed_scale


func play_action(action: String, speed_scale := 1.0, restart := true, interrupt_attack := false) -> void:
	if anim == null or dead:
		return
	if attack_active and not interrupt_attack:
		return
	if attack_active:
		cancel_attack("play_action")
	if not has_action(action):
		return
	action_lock = 0.0
	_release_freeze()
	var eff := maxf(0.01, speed_scale)
	if not restart and _current_state == action and (anim_tree != null):
		_apply_state_speed(action, eff)
		current_action = action
		current_speed = eff
		return
	_current_state = action
	_start_state(action, eff, true)
	current_action = action
	current_speed = eff


# Short one-shot reaction (toggle stance, stun, flinch) that holds the idle /
# move state machine for `hold_s` before locomotion resumes. Reactions abort an
# in-flight Attack Cycle (authoritative hit-stun/death wins over the attack).
func play_oneshot(action: String, speed_scale := 1.0, hold_s := -1.0) -> bool:
	if anim == null or dead or not has_action(action):
		return false
	if attack_active:
		cancel_attack("interrupted:" + action)
	var length := anim.get_animation(action).length / maxf(0.05, speed_scale)
	_release_freeze()
	var eff := maxf(0.05, speed_scale)
	_start_state(action, eff, true)
	current_action = action
	current_speed = eff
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
	lunge_peak_s = -1.0
	action_lock = 0.0
	if attack_active:
		cancel_attack("death")
	_release_freeze()
	clear_blade_trail()
	if anim != null and anim.has_animation("death"):
		_start_state("death", 1.0, true)
		current_action = "death"
		current_speed = 1.0
	if not _boss_template.is_empty():
		start_boss_death()


func revive() -> void:
	dead = false
	recoil = 0.0
	lunge_distance = 0.0
	lunge_elapsed = 0.0
	lunge_duration = 0.0
	lunge_peak_s = -1.0
	action_lock = 0.0
	current_action = ""
	if attack_active:
		cancel_attack("revive")
	_release_freeze()
	if not _boss_template.is_empty():
		_reset_boss_phase()
	elif model != null:
		model.rotation = Vector3.ZERO
		model.position = Vector3.ZERO
	play_loop("idle")


func kick_recoil(amount := 1.0) -> void:
	recoil = maxf(recoil, amount)


# Forward weight shift. With `peak_s <= 0` keeps the legacy ease-out/ease-back
# envelope; an explicit peak_s reaches full stride on the authoritative impact
# tick and recovers smoothly afterwards (used by the unified Attack Cycle).
func lunge(distance_m: float, duration: float, peak_s := -1.0) -> void:
	lunge_distance = maxf(0.0, distance_m)
	lunge_duration = maxf(0.05, duration)
	lunge_elapsed = 0.0
	lunge_peak_s = peak_s if peak_s > 0.0 else -1.0


func snap_facing(direction: Vector2) -> void:
	if direction.length_squared() > 1e-6:
		rotation.y = atan2(-direction.x, -direction.y)


func face(direction: Vector2, delta: float, rate := 16.0) -> void:
	if direction.length_squared() > 1e-6:
		rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.y), 1.0 - exp(-rate * delta))


func _process(delta: float) -> void:
	if manual_mode:
		return
	_advance(delta)


func _advance(delta: float) -> void:
	if _frozen:
		_freeze_left -= delta
		if _freeze_left <= 0.0:
			_release_freeze()
	if action_lock > 0.0:
		action_lock = maxf(0.0, action_lock - delta)
		if action_lock <= 0.0 and not dead and not attack_active:
			current_action = ""
	# Advance the Attack Cycle first so a phase change starts its AnimationTree
	# state before the tree samples this step (normal mode: tree priority 10).
	if attack_active and attack_cycle != null and attack_cycle.active and not _frozen:
		attack_cycle.advance(delta)
	if manual_mode:
		if anim_tree != null:
			anim_tree.advance(delta)
		if blade_trail != null:
			blade_trail.advance_trail(delta)
	_advance_boss(delta)
	_advance_motion(delta)


func _advance_boss(delta: float) -> void:
	if _boss_template.is_empty():
		return
	_boss_clock += delta
	if _boss_phase in ["intro", "enrage", "death"]:
		_boss_phase_elapsed += delta
		if _boss_phase_elapsed >= _boss_phase_duration:
			if _boss_phase == "death":
				_boss_phase = "dead"
				_boss_phase_elapsed = _boss_phase_duration
			elif _boss_phase == "enrage":
				_boss_phase = ""
			else:
				_boss_phase = ""
	if _boss_impact > 0.0:
		_boss_impact = maxf(0.0, _boss_impact - delta * 3.6)
	var fury_target := 1.0 if _boss_enraged and not _boss_dead_ritual else 0.0
	_boss_fury = move_toward(_boss_fury, fury_target, delta * 2.8)
	if _boss_dead_ritual:
		var t := clampf(_boss_phase_elapsed / maxf(0.1, _boss_phase_duration), 0.0, 1.0)
		_boss_dissolve = smoothstep(0.26, 1.0, t)
	elif _boss_dissolve > 0.0:
		_boss_dissolve = move_toward(_boss_dissolve, 0.0, delta * 4.0)
	_apply_boss_materials()


func _advance_motion(delta: float) -> void:
	var had_recoil := recoil > 0.0
	if had_recoil:
		recoil = move_toward(recoil, 0.0, delta * 5.5)
	var lunge_progress := 0.0
	if lunge_duration > 0.0:
		lunge_elapsed += delta
		var t := clampf(lunge_elapsed / lunge_duration, 0.0, 1.0)
		if lunge_peak_s > 0.0:
			var peak := clampf(lunge_peak_s / lunge_duration, 0.05, 0.9)
			if t <= peak:
				lunge_progress = 1.0 - pow(1.0 - t / peak, 2.0)
			else:
				lunge_progress = 1.0 - smoothstep(peak, 1.0, t)
		else:
			var out := 1.0 - pow(1.0 - clampf(t / 0.35, 0.0, 1.0), 2.0)
			var back := 1.0 - smoothstep(0.55, 1.0, t)
			lunge_progress = out * back
		if t >= 1.0:
			lunge_duration = 0.0
			lunge_progress = 0.0
			lunge_peak_s = -1.0
	if model == null:
		return
	var target_rot := -0.10 * recoil + 0.16 * lunge_progress
	var target_z := 0.055 * recoil - lunge_distance * lunge_progress
	var blend := 1.0 - exp(-delta * 18.0)
	if _boss_template.is_empty():
		if not had_recoil and lunge_duration <= 0.0:
			if recoil <= 0.001 and (absf(model.rotation.x) > 0.0001 or absf(model.position.z) > 0.0001):
				model.rotation.x = 0.0
				model.position.z = 0.0
			return
		model.rotation.x = lerpf(model.rotation.x, target_rot, blend)
		model.position.z = lerpf(model.position.z, target_z, blend)
		if recoil <= 0.001 and lunge_duration <= 0.0:
			model.rotation.x = 0.0
			model.position.z = 0.0
		return
	# Boss posing lives on the imported model root so CombatStage can keep
	# owning actor.scale for rare/elite/boss crowd readability.
	var rot := _boss_rest_rotation
	var pos := _boss_rest_position
	var scale_value := _boss_rest_scale
	rot.x += target_rot
	pos.z += target_z
	var p := clampf(_boss_phase_elapsed / maxf(0.05, _boss_phase_duration), 0.0, 1.0)
	match _boss_phase:
		"intro":
			var settle := 1.0 - pow(1.0 - p, 3.0)
			var swell := sin(p * PI)
			pos.y -= 0.16 * (1.0 - settle)
			rot.x += -0.22 * (1.0 - settle) - 0.045 * swell
			rot.y += 0.09 * sin(p * TAU) * (1.0 - p)
			var intro_scale := lerpf(0.88, 1.0, settle)
			scale_value *= Vector3(intro_scale, lerpf(0.78, 1.0, settle), intro_scale)
		"enrage":
			var pulse := sin(pow(p, 0.62) * PI)
			var shudder := (1.0 - p) * (0.7 + 0.3 * sin(_boss_phase_elapsed * 38.0))
			pos.y += 0.085 * pulse
			rot.x += -0.13 * sin(p * PI)
			rot.y += 0.07 * sin(p * TAU)
			rot.z += sin(_boss_phase_elapsed * 51.0) * 0.04 * shudder + 0.035 * _boss_impact
			scale_value *= Vector3.ONE * (1.0 + 0.075 * pulse)
		"death", "dead":
			var collapse := smoothstep(0.08, 0.86, p)
			var tremor := (1.0 - p) * 0.032
			pos.y -= 0.1 * collapse
			rot.x += -0.16 * sin(p * PI) + 0.16 * collapse
			rot.y += 0.055 * sin(p * PI)
			rot.z += 0.085 * collapse + sin(_boss_phase_elapsed * 44.0) * tremor
			scale_value *= Vector3(1.0 - 0.055 * collapse, 1.0 - 0.115 * collapse, 1.0 - 0.055 * collapse)
		_:
			if _boss_enraged:
				var breathe := sin(_boss_clock * 5.2)
				pos.y += 0.012 * breathe
				rot.x += -0.018 + 0.012 * breathe
				scale_value *= Vector3.ONE * (1.0 + 0.012 * breathe)
	model.position = pos
	model.rotation = rot
	model.scale = scale_value
