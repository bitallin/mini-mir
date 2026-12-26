extends SceneTree

const CATALOG := "res://generated/assets.json"
const EXPECTED := [
	"asset.waywatcher", "asset.moss_iron_spear", "asset.lost_moonspine",
	"asset.crown_moonspine", "asset.waygate_arch", "asset.feedback_pickup",
	"asset.ash_hound", "asset.barkkin", "asset.crown_lord",
]


func _initialize() -> void:
	await process_frame
	var passed := await _check_assets()
	if passed:
		print("PASS Phase 2.2/2.3 client asset catalog, imported models, rigs, actions and sockets")
	quit(0 if passed else 1)


func _fail(message: String) -> bool:
	push_error(message)
	return false


func _check_assets() -> bool:
	var text := FileAccess.get_file_as_string(CATALOG)
	if text.is_empty():
		return _fail("compiled asset catalog is missing")
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		return _fail("compiled asset catalog is not valid JSON")
	var catalog: Dictionary = parsed
	if int(catalog.get("schema_version", 0)) != 1 or String(catalog.get("content_version", "")).length() != 64:
		return _fail("asset catalog header is invalid")
	var assets: Dictionary = catalog.get("assets", {})
	if assets.size() < EXPECTED.size():
		return _fail("expected at least nine registered Phase 2.2/2.3 assets")
	for asset_id in EXPECTED:
		if not assets.has(asset_id):
			return _fail("asset catalog is missing " + asset_id)
		var entry: Dictionary = assets[asset_id]
		if entry.has("collision") or entry.has("passage_clearance_m") or entry.has("review"):
			return _fail("server-only or build-only fields leaked into " + asset_id)
		var model_path := String(entry.get("model", ""))
		if not model_path.begins_with("res://assets/generated/") or not model_path.ends_with(".glb"):
			return _fail("invalid model binding for " + asset_id)
		if not ResourceLoader.exists(model_path, "PackedScene"):
			return _fail("model does not resolve for " + asset_id)
		var scene := load(model_path) as PackedScene
		if scene == null:
			return _fail("model could not load for " + asset_id)
		var node := scene.instantiate() as Node3D
		root.add_child(node)
		await process_frame
		var lods: Array = entry.get("lods", [])
		if lods.size() < 2:
			return _fail(asset_id + " catalog lacks explicit LODs")
		var texture_contract: Array = entry.get("textures", [])
		if texture_contract.is_empty():
			return _fail(asset_id + " catalog lacks texture records")
		var albedo_sizes := {}
		var orm_sizes := {}
		for record in texture_contract:
			var key := "%dx%d" % [int(record["width"]), int(record["height"])]
			if record["map"] == "albedo":
				albedo_sizes[key] = true
			else:
				orm_sizes[key] = true
		var meshes := node.find_children("*", "MeshInstance3D", true, false)
		if meshes.size() != lods.size():
			return _fail(asset_id + " should import one mesh per LOD")
		var by_name := {}
		for child in meshes:
			by_name[String(child.name)] = child
		for lod in lods:
			var lod_name := String(lod["node"])
			if not by_name.has(lod_name):
				return _fail("%s is missing LOD node %s" % [asset_id, lod_name])
			var lod_mesh := by_name[lod_name] as MeshInstance3D
			if _mesh_triangles(lod_mesh.mesh) != int(lod["triangles"]):
				return _fail("%s LOD node %s triangle mismatch" % [asset_id, lod_name])
			if lod_mesh.mesh.get_surface_count() < 1:
				return _fail("%s LOD node %s has no surfaces" % [asset_id, lod_name])
			for slot in lod_mesh.mesh.get_surface_count():
				var material := lod_mesh.mesh.surface_get_material(slot) as StandardMaterial3D
				if material == null or material.albedo_texture == null or material.roughness_texture == null \
						or material.metallic_texture == null:
					return _fail("%s LOD node %s lacks imported textures" % [asset_id, lod_name])
				var albedo_size := material.albedo_texture.get_size()
				var albedo_key := "%dx%d" % [int(albedo_size.x), int(albedo_size.y)]
				if not albedo_sizes.has(albedo_key):
					return _fail("%s texture size is not declared in the catalog" % asset_id)
				var orm_size := material.roughness_texture.get_size()
				var orm_key := "%dx%d" % [int(orm_size.x), int(orm_size.y)]
				if not orm_sizes.has(orm_key):
					return _fail("%s ORM texture size is not declared in the catalog" % asset_id)
		if int(lods[1]["triangles"]) >= int(lods[0]["triangles"]):
			return _fail(asset_id + " LOD1 must reduce triangles")
		var instance := by_name[String(lods[0]["node"])] as MeshInstance3D
		var triangles := _mesh_triangles(instance.mesh)
		if triangles <= 0:
			return _fail(asset_id + " imported no triangles")
		match String(entry["category"]):
			"character":
				if instance.mesh.get_surface_count() > 3 or not instance.skin is Skin:
					return _fail("character exceeds three materials or lacks a skin")
				for lod in lods:
					var skinned := by_name[String(lod["node"])] as MeshInstance3D
					if not skinned.skin is Skin:
						return _fail("character LOD lacks a skin")
				var skeletons := node.find_children("*", "Skeleton3D", true, false)
				if skeletons.size() != 1:
					return _fail("character lacks a Skeleton3D")
				var skeleton := skeletons[0] as Skeleton3D
				for socket in ["weapon_r", "weapon_l", "back"]:
					if skeleton.find_bone(socket) == -1:
						return _fail("character is missing socket " + socket)
				var players := node.find_children("*", "AnimationPlayer", true, false)
				if players.size() != 1:
					return _fail("character lacks an AnimationPlayer")
				var player := players[0] as AnimationPlayer
				for action in ["idle", "combat_idle", "move", "run", "turn", "attack_overhead", "hit",
						"knockback", "stun", "death", "revive", "interact", "skill_iron_vow",
						"skill_battle_trance", "skill_wild_charge"]:
					if not player.has_animation(action):
						return _fail("character is missing action " + action)
					if not entry["action_lengths_s"].has(action):
						return _fail("character catalog lacks action length " + action)
				var attachments: Array = entry.get("attachments", [])
				if attachments.size() < 2:
					return _fail("character attachment contract lacks weapon tier fits")
				var defaults := 0
				for fit in attachments:
					if fit["socket"] != "weapon_r":
						return _fail("character attachment socket must be weapon_r")
					if fit.get("default", false):
						defaults += 1
					if not assets.has(fit["asset"]):
						return _fail("character attachment target is missing from the catalog")
				if defaults != 1:
					return _fail("character needs exactly one default weapon fit")
			"monster":
				if instance.mesh.get_surface_count() > 2 or not instance.skin is Skin:
					return _fail("monster exceeds two materials or lacks a skin")
				for lod in lods:
					var skinned := by_name[String(lod["node"])] as MeshInstance3D
					if not skinned.skin is Skin:
						return _fail("monster LOD lacks a skin")
				if entry.has("attachments"):
					return _fail("monster should not expose attachments")
				var skeletons := node.find_children("*", "Skeleton3D", true, false)
				if skeletons.size() != 1:
					return _fail("monster lacks a Skeleton3D")
				var players := node.find_children("*", "AnimationPlayer", true, false)
				if players.size() != 1:
					return _fail("monster lacks an AnimationPlayer")
				var player := players[0] as AnimationPlayer
				for action in ["idle", "move", "attack", "hit", "death"]:
					if not player.has_animation(action):
						return _fail("monster is missing action " + action)
					if not entry["action_lengths_s"].has(action):
						return _fail("monster catalog lacks action length " + action)
				if not entry.has("sockets"):
					return _fail("monster catalog lacks socket list")
			"equipment":
				if instance.mesh.get_surface_count() > 2:
					return _fail("equipment exceeds two materials")
				if not node.find_children("*", "Skeleton3D", true, false).is_empty():
					return _fail("equipment should not contain a skeleton")
			"gear":
				if instance.mesh.get_surface_count() > 2:
					return _fail("gear exceeds two materials")
				if not node.find_children("*", "Skeleton3D", true, false).is_empty():
					return _fail("gear should not contain a skeleton")
			"environment":
				if instance.mesh.get_surface_count() > 3:
					return _fail("environment kit exceeds three materials")
			"feedback":
				if instance.mesh.get_surface_count() > 2:
					return _fail("feedback sample exceeds two materials")
			_:
				return _fail("unknown category for " + asset_id)
		node.queue_free()
	await process_frame
	for asset_id in assets.keys():
		if asset_id in EXPECTED:
			continue
		var entry: Dictionary = assets[asset_id]
		if entry.has("collision") or entry.has("passage_clearance_m") or entry.has("review"):
			return _fail("server-only or build-only fields leaked into " + String(asset_id))
		var model_path := String(entry.get("model", ""))
		if not ResourceLoader.exists(model_path, "PackedScene"):
			return _fail("model does not resolve for " + String(asset_id))
		var scene := load(model_path) as PackedScene
		if scene == null:
			return _fail("model could not load for " + String(asset_id))
		var node := scene.instantiate() as Node3D
		root.add_child(node)
		await process_frame
		var lods: Array = entry.get("lods", [])
		if lods.size() < 2 or int(lods[1]["triangles"]) >= int(lods[0]["triangles"]):
			return _fail(String(asset_id) + " lacks a valid LOD pair")
		if (entry.get("textures", []) as Array).is_empty():
			return _fail(String(asset_id) + " lacks texture records")
		var category := String(entry.get("category", ""))
		if category in ["character", "monster"]:
			var players := node.find_children("*", "AnimationPlayer", true, false)
			if players.size() != 1:
				return _fail(String(asset_id) + " lacks an AnimationPlayer")
			var player := players[0] as AnimationPlayer
			var required_clips: Array = ["idle", "move", "hit", "death"]
			var unified_warrior := String(asset_id) in ["asset.waywatcher", "asset.waywatcher_female"]
			required_clips.append("attack_overhead" if unified_warrior else "attack")
			for action: String in required_clips:
				if not player.has_animation(action):
					return _fail(String(asset_id) + " is missing action " + action)
				if not entry.get("action_lengths_s", {}).has(action):
					return _fail(String(asset_id) + " catalog lacks action length " + action)
			if node.find_children("*", "Skeleton3D", true, false).size() != 1:
				return _fail(String(asset_id) + " lacks a Skeleton3D")
		node.queue_free()
		await process_frame
	return true


func _mesh_triangles(mesh: Mesh) -> int:
	var total := 0
	for slot in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(slot)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if indices.size() > 0:
			total += indices.size() / 3
		else:
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			total += vertices.size() / 3
	return total
