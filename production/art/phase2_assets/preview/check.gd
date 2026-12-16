extends SceneTree

const CLIENT_CATALOG := "res://assets.json"
const SERVER_CATALOG := "res://server-assets.json"
const FEEDBACK_SPEC := "res://specs/feedback_pickup.json"
const EXPECTED_ASSETS := [
	"asset.waywatcher", "asset.moss_iron_spear", "asset.lost_moonspine",
	"asset.eclipse_moonspine", "asset.waygate_arch", "asset.feedback_pickup",
	"asset.thornhorn_stalker", "asset.thornhorn_elder", "asset.mirebone_colossus",
]
const MONSTER_ASSETS := ["asset.thornhorn_stalker", "asset.thornhorn_elder", "asset.mirebone_colossus"]
const GUARD_ACTIONS := ["idle", "move", "attack", "hit", "death", "interact"]
const MONSTER_ACTIONS := ["idle", "move", "attack", "hit", "death"]

var failures := 0
var report := {"assets": {}}


func _initialize() -> void:
	await process_frame
	var ok := await _run()
	if ok:
		print("ASSET_CHECK " + JSON.stringify(report))
		print("PASS Phase 2.2/2.3 asset import, textures, LODs, rigs, action tables, grip fits, collision proxies and budgets")
	quit(0 if ok else 1)


func _fail(message: String) -> bool:
	failures += 1
	push_error(message)
	return false


func _check(condition: bool, message: String) -> bool:
	if not condition:
		return _fail(message)
	return true


func _json(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return null
	return JSON.parse_string(text)


func _vec3(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))


func _load_manifests() -> Dictionary:
	var manifests := {}
	var directory := DirAccess.open("res://manifests")
	if directory == null:
		return manifests
	for file in directory.get_files():
		if not file.ends_with(".json"):
			continue
		var manifest: Variant = _json("res://manifests/" + file)
		if manifest is Dictionary:
			manifests[manifest["id"]] = manifest
	return manifests


func _run() -> bool:
	var client: Variant = _json(CLIENT_CATALOG)
	var server: Variant = _json(SERVER_CATALOG)
	if client == null or server == null:
		return _fail("compiled asset catalogs are missing")
	if not _check(client["content_version"] == server["content_version"],
			"client and server asset catalogs have different content versions"):
		return false
	if not _check(client["assets"].size() == EXPECTED_ASSETS.size() and server["assets"].size() == EXPECTED_ASSETS.size(),
			"expected %d registered Phase 2.2/2.3 assets" % EXPECTED_ASSETS.size()):
		return false

	for asset_id in EXPECTED_ASSETS:
		if not client["assets"].has(asset_id) or not server["assets"].has(asset_id):
			return _fail("catalog is missing " + asset_id)
	var client_env: Dictionary = client["assets"]["asset.waygate_arch"]
	var server_env: Dictionary = server["assets"]["asset.waygate_arch"]
	if not _check(not client_env.has("collision") and not client_env.has("passage_clearance_m"),
			"server collision proxies leaked into the client catalog"):
		return false
	if not _check(server_env.has("collision") and server_env.has("passage_clearance_m"),
			"server catalog is missing environment collision proxies"):
		return false
	for asset_id in client["assets"]:
		var entry: Dictionary = client["assets"][asset_id]
		if not _check(not entry.has("provenance") and not entry.has("review") and not entry.has("source"),
				"build metadata leaked into the client catalog"):
			return false
		if not _check(entry.has("lods") and entry.has("textures"),
				"client catalog lacks LOD or texture contract"):
			return false
		if entry["category"] in ["character", "monster"]:
			if not _check(entry.has("animations") and entry.has("action_lengths_s"),
					asset_id + " client catalog lacks action table"):
				return false
		if entry["category"] == "monster" and entry.has("attachments"):
			return _fail("monster should not expose attachment contracts: " + asset_id)
	for asset_id in server["assets"]:
		var entry: Dictionary = server["assets"][asset_id]
		if not _check(not entry.has("display_name") and not entry.has("model") and not entry.has("attachments")
				and not entry.has("animations") and not entry.has("lods"),
				"presentation fields leaked into the server catalog"):
			return false
	if not _check(client["assets"]["asset.waywatcher"].has("attachments")
			and not server["assets"]["asset.waywatcher"].has("attachments"),
			"character attachment contract must only appear in the client view"):
		return false

	var manifests := _load_manifests()
	if not _check(manifests.size() == EXPECTED_ASSETS.size(),
			"expected %d manifests, found %d" % [EXPECTED_ASSETS.size(), manifests.size()]):
		return false
	var loaded := {}
	for asset_id in EXPECTED_ASSETS:
		if not manifests.has(asset_id):
			return _fail("manifest missing for " + asset_id)
		var manifest: Dictionary = manifests[asset_id]
		var entry: Dictionary = client["assets"][asset_id]
		var scene := load(entry["model"]) as PackedScene
		if scene == null:
			return _fail("could not load imported model for " + asset_id)
		var node := scene.instantiate() as Node3D
		root.add_child(node)
		await process_frame
		var measured := _measure_node(node, manifest)
		if measured.is_empty():
			return false
		report["assets"][asset_id] = measured
		loaded[asset_id] = {"node": node, "manifest": manifest, "entry": entry, "served": server["assets"][asset_id]}

	var character: Dictionary = loaded["asset.waywatcher"]
	if not _check_character(character):
		return false
	if not await _check_attachments(character, loaded):
		return false
	var monster_bones: Array = []
	for asset_id in MONSTER_ASSETS:
		var bones: Dictionary = _check_monster(loaded[asset_id], asset_id)
		if bones.is_empty():
			return false
		monster_bones.append(bones)
	for index in range(1, monster_bones.size()):
		if not _check(monster_bones[index] == monster_bones[0],
				"monsters do not share one beast skeleton"):
			return false
	report["monster_skeleton"] = {"bones": monster_bones[0]["bones"], "names_count": monster_bones[0]["bone_names_count"],
		"actions": monster_bones[0]["actions"]}
	if not _check_environment(loaded["asset.waygate_arch"]):
		return false
	if not _check_feedback(loaded["asset.feedback_pickup"]):
		return false
	return failures == 0


func _measure_node(node: Node3D, manifest: Dictionary) -> Dictionary:
	var asset_id: String = manifest["id"]
	var budget: Dictionary = manifest["budget"]
	var by_name := {}
	for child in node.find_children("*", "MeshInstance3D", true, false):
		by_name[String(child.name)] = child
	var texture_records := {}
	for item in manifest["textures"]:
		if not texture_records.has(item["material"]):
			texture_records[item["material"]] = {}
		texture_records[item["material"]][item["map"]] = item
	var lods_report: Array = []
	var primary_bounds := {}
	for lod in manifest["lods"]:
		var node_name: String = lod["node"]
		if not _check(by_name.has(node_name), "%s: imported node %s is missing" % [asset_id, node_name]):
			return {}
		var instance := by_name[node_name] as MeshInstance3D
		var mesh := instance.mesh
		var triangles := _mesh_triangles(mesh)
		var surfaces := mesh.get_surface_count()
		if not _check(triangles == lod["triangles"],
				"%s %s: imported triangles %d != manifest %d" % [asset_id, node_name, triangles, lod["triangles"]]):
			return {}
		if not _check(surfaces == lod["materials"],
				"%s %s: imported surfaces %d != manifest %d" % [asset_id, node_name, surfaces, lod["materials"]]):
			return {}
		var box: AABB = instance.global_transform * mesh.get_aabb()
		var expected = lod["bounds_m"]
		var expected_min := _vec3(expected["min"])
		var expected_max := _vec3(expected["max"])
		if not _check(box.position.distance_to(expected_min) <= 0.05
				and box.end.distance_to(expected_max) <= 0.05,
				"%s %s: imported bounds %s do not match manifest %s..%s" % [
					asset_id, node_name, box, expected_min, expected_max]):
			return {}
		if int(lod["level"]) == 0:
			primary_bounds = {
				"bounds_min": [box.position.x, box.position.y, box.position.z],
				"bounds_max": [box.end.x, box.end.y, box.end.z],
			}
		for slot in surfaces:
			var arrays := mesh.surface_get_arrays(slot)
			var colors = arrays[Mesh.ARRAY_COLOR]
			if not _check(colors != null and colors.size() > 0,
					"%s %s: surface has no vertex colours" % [asset_id, node_name]):
				return {}
			var material := mesh.surface_get_material(slot) as StandardMaterial3D
			if not _check(material != null,
					"%s %s: imported surface is not a StandardMaterial3D" % [asset_id, node_name]):
				return {}
			var material_name := String(material.resource_name)
			if not _check(texture_records.has(material_name) and texture_records[material_name].has("albedo")
					and texture_records[material_name].has("orm"),
					"%s: material %s lacks manifest textures" % [asset_id, material_name]):
				return {}
			var albedo_record: Dictionary = texture_records[material_name]["albedo"]
			var orm_record: Dictionary = texture_records[material_name]["orm"]
			if not _check(material.albedo_texture != null and material.roughness_texture != null
					and material.metallic_texture != null,
					"%s: material %s did not import albedo/ORM textures" % [asset_id, material_name]):
				return {}
			var albedo_size := material.albedo_texture.get_size()
			if not _check(int(albedo_size.x) == albedo_record["width"]
					and int(albedo_size.y) == albedo_record["height"],
					"%s: material %s albedo texture size %s != %s" % [
						asset_id, material_name, albedo_size, albedo_record]):
				return {}
			var orm_size := material.roughness_texture.get_size()
			if not _check(int(orm_size.x) == orm_record["width"] and int(orm_size.y) == orm_record["height"],
					"%s: material %s ORM texture size %s != %s" % [
						asset_id, material_name, orm_size, orm_record]):
				return {}
			if not _check(material.roughness_texture_channel == 1 and material.metallic_texture_channel == 2,
					"%s: material %s ORM channel order is not G/B" % [asset_id, material_name]):
				return {}
			if max(int(albedo_record["width"]), int(albedo_record["height"])) > int(budget["texture_max_px"]):
				_fail("%s: texture exceeds texture_max_px budget" % asset_id)
				return {}
		lods_report.append({
			"level": int(lod["level"]), "node": node_name, "triangles": triangles,
			"materials": surfaces, "ratio": lod["ratio"],
		})
	if not _check(lods_report.size() >= 2, "%s: expected LOD0 and LOD1 nodes" % asset_id):
		return {}
	var ratio := float(lods_report[1]["triangles"]) / float(lods_report[0]["triangles"])
	if not _check(ratio <= float(budget["lod1_max_ratio"]) and lods_report[1]["triangles"] < lods_report[0]["triangles"],
			"%s: LOD1 ratio %.3f exceeds budget %s" % [asset_id, ratio, budget["lod1_max_ratio"]]):
		return {}
	var result := {
		"triangles": lods_report[0]["triangles"],
		"materials": lods_report[0]["materials"],
		"lods": lods_report,
		"textures": manifest["textures"].size(),
		"budget": budget,
	}
	result.merge(primary_bounds)
	return result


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


func _mesh_nodes(node: Node3D) -> Dictionary:
	var result := {}
	for child in node.find_children("*", "MeshInstance3D", true, false):
		result[String(child.name)] = child
	return result


func _check_skin_weights(instance: MeshInstance3D, label: String) -> bool:
	for slot in instance.mesh.get_surface_count():
		var arrays := instance.mesh.surface_get_arrays(slot)
		var bone_indices: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		if not _check(bone_indices.size() > 0 and weights.size() == bone_indices.size(),
				label + ": skinned surface lacks bone influences"):
			return false
		if not _check(weights.size() % 4 == 0, label + ": expected four influences per vertex"):
			return false
		for i in range(0, weights.size(), 4):
			var total := weights[i] + weights[i + 1] + weights[i + 2] + weights[i + 3]
			if not _check(absf(total - 1.0) <= 0.01 and bone_indices[i] >= 0,
					label + ": imported vertex weights are not normalized"):
				return false
	return true


func _check_rigged(loaded: Dictionary, required_actions: Array, label: String) -> Dictionary:
	var node := loaded["node"] as Node3D
	var manifest: Dictionary = loaded["manifest"]
	var metrics: Dictionary = manifest["metrics"]
	var skeletons := node.find_children("*", "Skeleton3D", true, false)
	if not _check(skeletons.size() == 1, label + " needs exactly one Skeleton3D"):
		return {}
	var skeleton := skeletons[0] as Skeleton3D
	if not _check(skeleton.get_bone_count() == metrics["bones"],
			"%s bone count %d != manifest %d" % [label, skeleton.get_bone_count(), metrics["bones"]]):
		return {}
	if not _check(skeleton.get_bone_count() <= int(manifest["budget"]["bones"]),
			label + " bones exceed budget"):
		return {}
	var names: Array = []
	for index in skeleton.get_bone_count():
		names.append(skeleton.get_bone_name(index))
	names.sort()
	var expected: Array = metrics["bone_names"].duplicate()
	expected.sort()
	if not _check(names == expected, label + " imported bone names do not match the manifest"):
		return {}
	for socket in metrics.get("sockets", []):
		if not _check(skeleton.find_bone(socket) != -1, label + " missing socket bone " + socket):
			return {}

	var players := node.find_children("*", "AnimationPlayer", true, false)
	if not _check(players.size() == 1, label + " needs one AnimationPlayer"):
		return {}
	var player := players[0] as AnimationPlayer
	for action in required_actions:
		if not _check(player.has_animation(action), "%s is missing action %s" % [label, action]):
			return {}
	var lengths := {}
	for action in metrics["animations"]:
		if not _check(player.has_animation(action), "%s is missing exported action %s" % [label, action]):
			return {}
		var length := player.get_animation(action).length
		var expected_length := float(metrics["action_lengths_s"][action])
		if not _check(absf(length - expected_length) <= 0.03,
				"%s action %s length %.3f != manifest %.3f" % [label, action, length, expected_length]):
			return {}
		lengths[action] = length

	var by_name := _mesh_nodes(node)
	for lod in manifest["lods"]:
		var mesh_name: String = lod["node"]
		if not _check(by_name.has(mesh_name), "%s is missing mesh %s" % [label, mesh_name]):
			return {}
		var instance := by_name[mesh_name] as MeshInstance3D
		if not _check(instance.skin != null and instance.skin.get_bind_count() == skeleton.get_bone_count(),
				mesh_name + ": skin bind count does not match skeleton"):
			return {}
		if not _check_skin_weights(instance, mesh_name):
			return {}
	return {"bones": skeleton.get_bone_count(), "bone_names_count": names.size(),
		"bone_names": names, "actions": lengths}


func _check_character(character: Dictionary) -> bool:
	var node := character["node"] as Node3D
	var rig := _check_rigged(character, GUARD_ACTIONS, "character")
	if rig.is_empty():
		return false
	var skeleton := node.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for socket in ["weapon_r", "weapon_l", "back"]:
		if not _check(skeleton.find_bone(socket) != -1, "missing socket bone " + socket):
			return false
	var right_index := skeleton.find_bone("weapon_r")
	var right_rest := skeleton.global_transform * skeleton.get_bone_global_rest(right_index)
	if not _check(right_rest.origin.x > 0.2 and right_rest.origin.z < -0.1
			and right_rest.origin.y > 0.8 and right_rest.origin.y < 1.2,
			"weapon_r rest position does not show right-hand forward (-Z) authoring convention: %s" % right_rest.origin):
		return false
	report["character_rig"] = {
		"bones": rig["bones"],
		"actions": rig["actions"],
		"weapon_r_rest": [right_rest.origin.x, right_rest.origin.y, right_rest.origin.z],
	}
	return true


func _check_monster(monster: Dictionary, asset_id: String) -> Dictionary:
	var rig := _check_rigged(monster, MONSTER_ACTIONS, asset_id)
	if rig.is_empty():
		return {}
	var chain: Array = monster["node"].find_children("*", "Skeleton3D", true, false)
	var skeleton := chain[0] as Skeleton3D
	var chest_index := skeleton.find_bone("chest")
	var head_index := skeleton.find_bone("head")
	if not _check(chest_index != -1 and head_index != -1, asset_id + " lacks chest/head bones"):
		return {}
	var chest := skeleton.global_transform * skeleton.get_bone_global_rest(chest_index)
	var head := skeleton.global_transform * skeleton.get_bone_global_rest(head_index)
	if not _check(head.origin.z < chest.origin.z, asset_id + " head must face forward (-Z)"):
		return {}
	report["assets"][asset_id]["rig"] = {"bones": rig["bones"], "actions": rig["actions"]}
	return rig


func _attachment_transform(data: Dictionary) -> Transform3D:
	var position: Array = data["position_m"]
	var rotation: Array = data["rotation_deg"]
	var scale_values: Array = data["scale"]
	var basis := Basis.from_euler(Vector3(deg_to_rad(rotation[0]), deg_to_rad(rotation[1]), deg_to_rad(rotation[2])))
	basis = basis.scaled(Vector3(scale_values[0], scale_values[1], scale_values[2]))
	return Transform3D(basis, Vector3(position[0], position[1], position[2]))


func _check_attachments(character: Dictionary, loaded: Dictionary) -> bool:
	var node := character["node"] as Node3D
	var skeleton := node.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player := node.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var fits: Array = character["entry"]["attachments"]
	var reports: Array = []
	for fit in fits:
		var target_id: String = fit["asset"]
		if not _check(loaded.has(target_id), "attachment target missing " + target_id):
			return false
		var target: Dictionary = loaded[target_id]
		var scene := load(target["entry"]["model"]) as PackedScene
		var weapon := scene.instantiate() as Node3D
		var attachment := BoneAttachment3D.new()
		skeleton.add_child(attachment)
		attachment.bone_name = fit["socket"]
		attachment.add_child(weapon)
		var expected_local := _attachment_transform(fit)
		weapon.transform = expected_local
		await process_frame

		var bone_index := skeleton.find_bone(fit["socket"])
		var samples := [["idle", 0.0], ["idle", 0.5], ["move", 0.25], ["attack", 0.0],
			["attack", 0.2], ["attack", 0.4], ["attack", 0.6], ["hit", 0.15],
			["interact", 0.4], ["death", 0.5]]
		var maximum_drift := 0.0
		var positions: Array[Vector3] = []
		for sample in samples:
			player.play(sample[0])
			player.seek(sample[1], true)
			player.pause()
			await process_frame
			await process_frame
			var socket_pose := skeleton.global_transform * skeleton.get_bone_global_pose(bone_index)
			var expected_world := socket_pose * expected_local
			var drift := weapon.global_transform.origin.distance_to(expected_world.origin)
			maximum_drift = maxf(maximum_drift, drift)
			if not _check(drift <= 0.003,
					"%s grip drifted %.4f m from socket %s@%s:%.2f" % [
						target_id, drift, fit["socket"], sample[0], sample[1]]):
				return false
			if not _check(weapon.global_transform.basis.x.is_finite() and weapon.global_transform.origin.is_finite(),
					target_id + " weapon transform became non-finite"):
				return false
			var rotation_error := weapon.global_transform.basis.z.dot(expected_world.basis.z)
			if not _check(rotation_error > 0.999, target_id + " weapon rotation does not follow socket"):
				return false
			positions.append(weapon.global_transform.origin)
		var maximum_travel := 0.0
		for first in positions:
			for second in positions:
				maximum_travel = maxf(maximum_travel, first.distance_to(second))
		if not _check(maximum_travel > 0.15,
				target_id + " action table did not move the grip enough (%.3f m)" % maximum_travel):
			return false
		reports.append({
			"socket": fit["socket"], "asset": target_id, "default": bool(fit.get("default", false)),
			"max_grip_drift_m": maximum_drift, "max_grip_travel_m": maximum_travel, "samples": samples.size(),
		})
		attachment.queue_free()
		await process_frame
	var defaults := 0
	for entry in reports:
		if entry["default"]:
			defaults += 1
	if not _check(defaults == 1, "weapon_r must have exactly one default fit"):
		return false
	report["attachments"] = reports
	for entry in reports:
		if entry["default"]:
			report["attachment"] = entry
	return true


func _check_environment(environment: Dictionary) -> bool:
	var served: Dictionary = environment["served"]
	var collision: Array = served.get("collision", [])
	if not _check(collision.size() >= 3, "environment server view is missing collision proxies"):
		return false
	var blocking: Array = []
	for proxy in collision:
		if proxy["purpose"] == "blocking":
			blocking.append(proxy)
	if not _check(blocking.size() >= 2, "environment needs at least two blocking proxies"):
		return false
	var right_inner := INF
	var left_inner := -INF
	for proxy in blocking:
		var center := _vec3(proxy["center_m"])
		var size := _vec3(proxy["size_m"])
		if not _check(size.x > 0 and size.y > 0 and size.z > 0, "collision proxy has non-positive size"):
			return false
		if center.x > 0:
			right_inner = minf(right_inner, center.x - size.x * 0.5)
		else:
			left_inner = maxf(left_inner, center.x + size.x * 0.5)
	var gap := right_inner - left_inner
	if not _check(absf(gap - float(served["passage_clearance_m"])) <= 0.01 and gap >= 1.6,
			"environment passage clearance mismatch: %.3f m" % gap):
		return false
	for proxy in collision:
		if proxy["purpose"] == "overhead":
			var center := _vec3(proxy["center_m"])
			var size := _vec3(proxy["size_m"])
			if not _check(center.y - size.y * 0.5 >= 1.88, "overhead collision proxy blocks headroom"):
				return false
	report["environment"] = {
		"proxies": collision.size(),
		"blocking": blocking.size(),
		"passage_clearance_m": gap,
	}
	return true


func _check_feedback(feedback: Dictionary) -> bool:
	var spec: Variant = _json(FEEDBACK_SPEC)
	if not _check(spec is Dictionary and spec.has("pulse"), "feedback pulse specification is missing"):
		return false
	var pulse: Dictionary = spec["pulse"]
	if not _check(float(pulse["period_s"]) >= 0.4 and float(pulse["period_s"]) <= 4.0,
			"feedback pulse period is outside the authored range"):
		return false
	var node := feedback["node"] as Node3D
	node.scale = Vector3(1.0, float(pulse["beam_scale_y"]) + 0.05, 1.0)
	if not _check(node.scale.is_finite() and float(pulse["hover_m"]) <= 0.2,
			"feedback pulse produces invalid transform"):
		return false
	report["feedback"] = {"period_s": pulse["period_s"], "hover_m": pulse["hover_m"]}
	return true
