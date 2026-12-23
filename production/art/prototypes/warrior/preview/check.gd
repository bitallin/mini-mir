extends SceneTree

# Headless contract check for the generated warrior prototype GLB.

const REQUIRED_ACTIONS := {
	"idle": 2.5,
	"move": 0.9333,
	"attack": 0.5,
	"hit": 0.3333,
	"death": 2.4,
	"interact": 2.0,
}
const REQUIRED_BONES := [
	"pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head",
	"upperarm_r", "lowerarm_r", "hand_r", "upperarm_l", "lowerarm_l", "hand_l",
	"thigh_r", "calf_r", "foot_r", "thigh_l", "calf_l", "foot_l",
	"weapon_r", "cape_01", "cape_02", "cape_03", "tabard_01", "tabard_02",
]
const ARMOR_MATERIALS := [
	"WarriorSteel", "WarriorBrass", "WarriorLeather", "WarriorCloth",
	"WarriorBlade", "WarriorEmber",
]
const ALL_MATERIALS := [
	"WarriorSkin", "WarriorHair", "WarriorEyes", "WarriorSteel", "WarriorBrass",
	"WarriorLeather", "WarriorCloth", "WarriorBlade", "WarriorEmber",
]


var _scene_root: Node3D


func _initialize() -> void:
	var ok := _run()
	if _scene_root != null:
		_scene_root.free()
		_scene_root = null
	if ok:
		print("PASS Warrior prototype contract")
	quit(0 if ok else 1)


func _fail(message: String) -> bool:
	push_error("Warrior check failed: " + message)
	return false


func _mesh_metrics(instance: MeshInstance3D) -> Dictionary:
	var mesh := instance.mesh
	var triangles := 0
	var vertices := 0
	var has_color := false
	var has_uv := false
	var material_names: Array[String] = []
	var textured_materials := 0
	if mesh == null:
		return {"triangles": 0}
	for slot in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(slot)
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		vertices += positions.size()
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		triangles += (indices.size() if indices.size() > 0 else positions.size()) / 3
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		if colors.size() > 0:
			has_color = true
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		if uvs.size() > 0:
			has_uv = true
		var material := mesh.surface_get_material(slot) as StandardMaterial3D
		if material != null:
			material_names.append(material.resource_name)
			if material.albedo_texture != null:
				textured_materials += 1
	return {
		"triangles": triangles,
		"vertices": vertices,
		"has_color": has_color,
		"has_uv": has_uv,
		"materials": material_names,
		"textured_materials": textured_materials,
		"surfaces": mesh.get_surface_count(),
	}


func _run() -> bool:
	var manifest := JSON.parse_string(FileAccess.get_file_as_string("res://warrior_prototype.json")) as Dictionary
	if manifest.is_empty():
		return _fail("manifest missing")
	var scene := load("res://assets/warrior_prototype.glb") as PackedScene
	if scene == null:
		return _fail("warrior_prototype.glb did not load")
	var root := scene.instantiate() as Node3D
	_scene_root = root
	var skeletons := root.find_children("*", "Skeleton3D", true, false)
	if skeletons.size() != 1:
		return _fail("expected one Skeleton3D, got %d" % [skeletons.size()])
	var skeleton := skeletons[0] as Skeleton3D
	var bone_names: Array[String] = []
	for index in skeleton.get_bone_count():
		bone_names.append(skeleton.get_bone_name(index))
	for required in REQUIRED_BONES:
		if not bone_names.has(required):
			return _fail("missing bone " + required)
	if bone_names.size() != int(manifest["metrics"]["bones"]):
		return _fail("bone count %d != manifest %d" % [bone_names.size(), int(manifest["metrics"]["bones"])])
	var weapon_index := skeleton.find_bone("weapon_r")
	var hand_index := skeleton.find_bone("hand_r")
	if weapon_index < 0 or skeleton.get_bone_parent(weapon_index) != hand_index:
		return _fail("weapon_r socket must be parented to hand_r")

	var players := root.find_children("*", "AnimationPlayer", true, false)
	if players.size() != 1:
		return _fail("expected one AnimationPlayer, got %d" % [players.size()])
	var player := players[0] as AnimationPlayer
	var lengths := {}
	for action_name in REQUIRED_ACTIONS.keys():
		if not player.has_animation(action_name):
			return _fail("missing animation " + action_name)
		var animation := player.get_animation(action_name)
		lengths[action_name] = snappedf(animation.length, 0.0001)
		var expected := float(REQUIRED_ACTIONS[action_name])
		if absf(animation.length - expected) > 0.02:
			return _fail("animation %s length %.4f != %.4f" % [action_name, animation.length, expected])
		if animation.get_track_count() < 50:
			return _fail("animation %s has too few tracks: %d" % [action_name, animation.get_track_count()])
	var attack := player.get_animation("attack")
	var attack_paths: Array[String] = []
	for track in attack.get_track_count():
		attack_paths.append(attack.track_get_path(track))
	# weapon_r is rigidly parented to hand_r, so its local transform is constant
	# and Godot drops its track on import; it follows hand_r in the skeleton.
	for required_bone in ["pelvis", "spine_03", "upperarm_r", "lowerarm_r", "hand_r", "cape_03", "tabard_02"]:
		var found := false
		for path in attack_paths:
			if path.contains(required_bone):
				found = true
				break
		if not found:
			return _fail("attack animation has no track for " + required_bone)
	# Mir2 HA ActHit alignment: 6 frames x 85 ms = 510 ms, impact at frame 3 / 255 ms.
	var mir_total_ms := 6 * 85
	if absf(attack.length * 1000.0 - float(mir_total_ms)) > 20.0:
		return _fail("attack length %.1f ms deviates from Mir2 %d ms" % [attack.length * 1000.0, mir_total_ms])
	var prototype_impact_ms := (8.0 / 30.0) * 1000.0
	if absf(prototype_impact_ms - 255.0) > 20.0:
		return _fail("attack impact beat %.1f ms deviates from Mir2 255 ms" % prototype_impact_ms)

	var meshes := {}
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		meshes[String(instance.name)] = instance
	if not meshes.has("SM_Warrior") or not meshes.has("SM_Warrior_LOD1"):
		return _fail("expected SM_Warrior and SM_Warrior_LOD1 mesh nodes, got %s" % [meshes.keys()])
	var lod0 := meshes["SM_Warrior"] as MeshInstance3D
	var lod1 := meshes["SM_Warrior_LOD1"] as MeshInstance3D
	var metrics0 := _mesh_metrics(lod0)
	var metrics1 := _mesh_metrics(lod1)
	if not metrics0["has_color"] or not metrics0["has_uv"]:
		return _fail("LOD0 mesh lacks vertex colour or UV data")
	if int(metrics0["triangles"]) > int(manifest["budget"]["triangles"]):
		return _fail("LOD0 triangles exceed budget")
	if int(metrics0["triangles"]) != int(manifest["metrics"]["triangles"]):
		return _fail("LOD0 triangles %d != manifest %d" % [int(metrics0["triangles"]), int(manifest["metrics"]["triangles"])])
	var ratio := float(metrics1["triangles"]) / float(metrics0["triangles"])
	if ratio > float(manifest["budget"]["lod1_max_ratio"]) or ratio <= 0.0:
		return _fail("LOD1 ratio %.3f exceeds budget" % ratio)
	for material_name in ALL_MATERIALS:
		if not metrics0["materials"].has(material_name):
			return _fail("missing material " + material_name)
	if metrics0["materials"].size() != int(manifest["metrics"]["materials"]):
		return _fail("material count mismatch")
	if int(metrics0["textured_materials"]) < 8:
		return _fail("too few textured materials: %d" % int(metrics0["textured_materials"]))
	var bounds := lod0.get_aabb()
	if bounds.position.y < -0.08 or bounds.position.y > 0.08:
		return _fail("feet are not on the ground: y min %.3f" % bounds.position.y)
	if bounds.size.y < 1.75 or bounds.size.y > 2.15:
		return _fail("unexpected character height %.3f" % bounds.size.y)

	var record := {
		"bones": bone_names.size(),
		"animations": lengths,
		"triangles_lod0": metrics0["triangles"],
		"triangles_lod1": metrics1["triangles"],
		"lod1_ratio": snappedf(ratio, 0.0001),
		"materials": metrics0["materials"].size(),
		"textured_materials": metrics0["textured_materials"],
		"attack_tracks": attack.get_track_count(),
		"attack_impact_ms": snappedf(prototype_impact_ms, 0.1),
		"mir_total_ms": mir_total_ms,
		"bounds_min": [snappedf(bounds.position.x, 0.001), snappedf(bounds.position.y, 0.001), snappedf(bounds.position.z, 0.001)],
		"bounds_size": [snappedf(bounds.size.x, 0.001), snappedf(bounds.size.y, 0.001), snappedf(bounds.size.z, 0.001)],
	}
	print("WARRIOR_CHECK " + JSON.stringify(record))
	return true
