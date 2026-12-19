extends SceneTree

const MAP_ID := "map.nightfall_ashroad"
const FIXTURE_ID := "map.phase0_fixture"
const SERVER_KEYS := ["bounds_m", "interest_radius_m", "spawn_xz_m"]
const REQUIRED_MATERIALS := [
	"Ground", "Paving", "Stone", "StoneLight", "Rock", "RockLight", "Wood", "Root",
	"Pine", "PineTip", "OrchardLeaf", "Moss", "Cloth", "Brass", "Flame", "Ember",
	"WarnGround", "Soil",
]

var failures := 0
var report := {}


func _initialize() -> void:
	await process_frame
	var ok := await _run()
	if ok:
		print("MAP_CHECK " + JSON.stringify(report))
		print("PASS Phase 2.4 map metadata, scene import, collision boundary and minimap anchors")
	quit(0 if ok else 1)


func _check(condition: bool, message: String) -> bool:
	if not condition:
		failures += 1
		push_error(message)
		return false
	return true


func _json(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return null
	return JSON.parse_string(text)


func _point_in_polygon(x: float, z: float, polygon: Array) -> bool:
	var inside := false
	var count := polygon.size()
	for index in range(count):
		var a: Array = polygon[index]
		var b: Array = polygon[(index + 1) % count]
		var x1 := float(a[0])
		var z1 := float(a[1])
		var x2 := float(b[0])
		var z2 := float(b[1])
		if (z1 > z) != (z2 > z):
			var cross := x1 + (z - z1) * (x2 - x1) / (z2 - z1)
			if x < cross:
				inside = not inside
	return inside


func _sample_polyline(points: Array, step := 0.5) -> Array:
	var samples := []
	for index in range(points.size() - 1):
		var a: Array = points[index]
		var b: Array = points[index + 1]
		var ax := float(a[0])
		var az := float(a[1])
		var bx := float(b[0])
		var bz := float(b[1])
		var length := Vector2(bx - ax, bz - az).length()
		var count := maxi(1, int(ceil(length / step)))
		for sample in range(count):
			var t := float(sample) / float(count)
			samples.append(Vector2(ax + (bx - ax) * t, az + (bz - az) * t))
	samples.append(Vector2(float(points[-1][0]), float(points[-1][1])))
	return samples


func _run() -> bool:
	var maps: Variant = _json("res://maps.json")
	var server_maps: Variant = _json("res://server-maps.json")
	var assets_catalog: Variant = _json("res://assets.json")
	var scene_report: Variant = _json("res://map_scene_report.json")
	if maps == null or server_maps == null or assets_catalog == null or scene_report == null:
		return _check(false, "map review inputs are missing")
	if not _check(maps["content_version"] == server_maps["content_version"], "client and server map bundles have different content versions"):
		return false
	if not _check(maps["maps"].has(MAP_ID) and server_maps["maps"].has(MAP_ID), "map bundle is missing " + MAP_ID):
		return false
	if not _check(maps["maps"].has(FIXTURE_ID) and server_maps["maps"].has(FIXTURE_ID), "map bundle lost the phase 0 fixture"):
		return false
	var fixture_client: Dictionary = maps["maps"][FIXTURE_ID]
	if not _check(fixture_client.keys().size() == 2 and fixture_client.has("display_name") and fixture_client.has("preview_asset"),
			"phase 0 fixture client view changed shape"):
		return false
	for map_id in [FIXTURE_ID, MAP_ID]:
		var server_view: Dictionary = server_maps["maps"][map_id]
		if not _check(server_view.size() == 3 and server_view.has("bounds_m") and server_view.has("spawn_xz_m") and server_view.has("interest_radius_m"),
				"server view for %s must expose only bounds_m, spawn_xz_m and interest_radius_m" % map_id):
			return false
		for key in server_view.keys():
			if not _check(SERVER_KEYS.has(String(key)), "server view leaks field %s" % key):
				return false

	var record: Dictionary = maps["maps"][MAP_ID]
	for forbidden in SERVER_KEYS:
		if not _check(not record.has(forbidden), "client map view must not contain server field " + String(forbidden)):
			return false
	for required in ["display_name", "preview_asset", "scene", "scene_sha256", "layout"]:
		if not _check(record.has(required), "client map view is missing " + required):
			return false
	var layout: Dictionary = record["layout"]
	var bounds: Array = server_maps["maps"][MAP_ID]["bounds_m"]
	var spawn: Array = server_maps["maps"][MAP_ID]["spawn_xz_m"]
	if not _check(is_equal_approx(float(bounds[0]), 96.0) and is_equal_approx(float(bounds[1]), 72.0), "map bounds must be 96 x 72 m"):
		return false
	if not _check(layout["minimap"]["width_px"] == 768 and layout["minimap"]["height_px"] == 576, "minimap base must be 768 x 576"):
		return false

	var identifiers := {}
	for collection in ["walkable_areas", "blockers", "anchors", "landmarks", "roads", "slots", "occluders", "routes"]:
		for entry in layout[collection]:
			var identifier := String(entry["id"])
			if not _check(not identifiers.has(identifier), "duplicate logical ID " + identifier):
				return false
			identifiers[identifier] = collection

	var spawn_anchor := {}
	for anchor in layout["anchors"]:
		if String(anchor["role"]) == "spawn":
			spawn_anchor = anchor
	if not _check(not spawn_anchor.is_empty(), "layout has no spawn anchor"):
		return false
	var spawn_anchor_xz: Array = spawn_anchor["position_xz"]
	if not _check(absf(float(spawn_anchor_xz[0]) - float(spawn[0])) < 0.01 and absf(float(spawn_anchor_xz[1]) - float(spawn[1])) < 0.01,
			"spawn anchor and server spawn disagree"):
		return false
	if not _check(_point_in_polygon(float(spawn[0]), float(spawn[1]), layout["safe_zone"]["polygon_xz"]),
			"spawn lies outside the camp safe zone"):
		return false

	var assets: Dictionary = assets_catalog["assets"]
	for landmark in layout["landmarks"]:
		if landmark.has("asset"):
			if not _check(assets.has(landmark["asset"]), "landmark references unknown asset " + String(landmark["asset"])):
				return false
	var encounter_slots := []
	var boss_slots := []
	var first_slot := {}
	for slot in layout["slots"]:
		var total := 0
		for entry in slot["roster"]:
			if not _check(assets.has(entry["asset"]), "slot references unknown asset " + String(entry["asset"])):
				return false
			total += int(entry["count"])
		if String(slot["kind"]) == "encounter":
			if not _check(total >= 3 and total <= 5, "%s group size must be 3-5" % slot["id"]):
				return false
			encounter_slots.append(slot)
			if slot.get("first_encounter", false):
				first_slot = slot
		else:
			if not _check(total == 1, "boss slot must hold one boss"):
				return false
			boss_slots.append(slot)
	if not _check(not first_slot.is_empty() and boss_slots.size() == 1, "layout needs one first encounter slot and one boss slot"):
		return false
	var gate_landmark := {}
	for landmark in layout["landmarks"]:
		if String(landmark["kind"]) == "gate":
			gate_landmark = landmark
			break
	if not _check(not gate_landmark.is_empty(), "layout has no gate landmark"):
		return false
	var first_distance := Vector2(float(first_slot["position_xz"][0]), float(first_slot["position_xz"][1])).distance_to(
		Vector2(float(gate_landmark["position_xz"][0]), float(gate_landmark["position_xz"][1])))
	if not _check(first_distance >= 18.0 and first_distance <= 24.0, "first encounter must be 18-24 m from the gate"):
		return false
	for slot in encounter_slots:
		var nearest := INF
		for other in encounter_slots:
			if other != slot:
				nearest = minf(nearest, Vector2(float(slot["position_xz"][0]), float(slot["position_xz"][1])).distance_to(
					Vector2(float(other["position_xz"][0]), float(other["position_xz"][1]))))
		if not _check(nearest >= 12.0 and nearest <= 18.0, "%s group spacing must be 12-18 m" % slot["id"]):
			return false
	var arena: Dictionary = layout["boss_arena"]
	if not _check(is_equal_approx(float(arena["size_m"][0]), 24.0) and is_equal_approx(float(arena["size_m"][1]), 24.0),
			"boss arena must be 24 x 24 m"):
		return false

	# Minimap base image and four bearing anchors must agree with layout coordinates.
	var minimap_image := Image.load_from_file("res://minimap_base.png")
	if not _check(minimap_image != null and minimap_image.get_width() == 768 and minimap_image.get_height() == 576,
			"minimap_base.png is missing or wrong size"):
		return false
	var minimap: Dictionary = layout["minimap"]
	var origin: Array = minimap["origin_px"]
	var meters_per_px := float(minimap["meters_per_px"])
	var background := Color("#1c2420")
	var anchors_checked := 0
	for name in ["north", "south", "west", "east"]:
		var anchor: Dictionary = minimap["bearing_anchors"][name]
		var world: Array = anchor["world_xz"]
		var expected_px := Vector2(float(origin[0]) + float(world[0]) / meters_per_px, float(origin[1]) + float(world[1]) / meters_per_px)
		var declared_px := Vector2(float(anchor["px"][0]), float(anchor["px"][1]))
		if not _check(expected_px.distance_to(declared_px) <= 0.05, "minimap %s anchor px disagrees with world transform" % name):
			return false
		var probe := Vector2i(clampi(roundi(declared_px.x), 3, 764), clampi(roundi(declared_px.y), 3, 572))
		if name == "north":
			probe = Vector2i(384, 6)
		elif name == "south":
			probe = Vector2i(384, 569)
		elif name == "west":
			probe = Vector2i(6, 288)
		else:
			probe = Vector2i(761, 288)
		var marker_color := minimap_image.get_pixelv(probe)
		if not _check(marker_color.get_luminance() > 0.45, "minimap %s bearing marker is missing from the base image" % name):
			return false
		anchors_checked += 1
	var spawn_px := Vector2i(roundi(float(origin[0]) + float(spawn[0]) / meters_per_px), roundi(float(origin[1]) + float(spawn[1]) / meters_per_px))
	if not _check(minimap_image.get_pixelv(spawn_px).get_luminance() > 0.12, "minimap base has no camp road at spawn"):
		return false

	# Map scene GLB: checksum, single mesh set, bounds and material coverage.
	var scene_path := String(record["scene"])
	var scene_relative := scene_path.trim_prefix("res://")
	if not _check(scene_path.begins_with("res://assets/generated/") and ResourceLoader.exists(scene_path),
			"map scene GLB is missing: " + scene_path):
		return false
	var digest := FileAccess.get_sha256(scene_path)
	if not _check(digest == String(record["scene_sha256"]), "map scene GLB does not match scene_sha256"):
		return false
	var packed := load(scene_path) as PackedScene
	if not _check(packed != null, "map scene GLB cannot be loaded as a PackedScene"):
		return false
	var holder := Node3D.new()
	root.add_child(holder)
	var scene_root := packed.instantiate() as Node3D
	holder.add_child(scene_root)
	var mesh_count := 0
	var triangles := 0
	var materials := {}
	var bounds_min := Vector3(INF, INF, INF)
	var bounds_max := Vector3(-INF, -INF, -INF)
	var map_mesh_found := 0
	for child in scene_root.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance.mesh == null:
			continue
		mesh_count += 1
		if String(instance.name).begins_with("Map_"):
			map_mesh_found += 1
		var aabb := instance.global_transform * instance.mesh.get_aabb()
		bounds_min = bounds_min.min(aabb.position)
		bounds_max = bounds_max.max(aabb.position + aabb.size)
		for slot in instance.mesh.get_surface_count():
			var material := instance.mesh.surface_get_material(slot)
			if material != null:
				materials[material.resource_name] = true
			var arrays := instance.mesh.surface_get_arrays(slot)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			triangles += indices.size() / 3 if indices.size() > 0 else vertices.size() / 3
	if not _check(mesh_count == 18 and map_mesh_found == 18, "expected 18 joined map material meshes, got %d (%d Map_*)" % [mesh_count, map_mesh_found]):
		return false
	if not _check(triangles == int(scene_report["triangles"]), "imported triangle count does not match scene report"):
		return false
	for material_name in REQUIRED_MATERIALS:
		if not _check(materials.has(material_name), "map scene lacks material " + material_name):
			return false
	if not _check(bounds_min.x <= -47.5 and bounds_min.x >= -48.2 and bounds_max.x >= 47.5 and bounds_max.x <= 49.5,
			"map scene X extent does not cover the 96 m bounds: " + str(bounds_min) + " " + str(bounds_max)):
		return false
	if not _check(bounds_min.z <= -35.5 and bounds_min.z >= -36.2 and bounds_max.z >= 35.5 and bounds_max.z <= 37.5,
			"map scene Z extent does not cover the 72 m bounds: " + str(bounds_min) + " " + str(bounds_max)):
		return false
	if not _check(bounds_min.y >= -0.25 and bounds_max.y <= 7.0, "map scene height range is unexpected: " + str(bounds_min.y) + " .. " + str(bounds_max.y)):
		return false

	# Logical collision: route samples, anchors and approaches clear a character
	# sphere; blockers reject intrusion at the terrace and gate posts.
	var blocker_root := Node3D.new()
	holder.add_child(blocker_root)
	var blocker_count := 0
	for blocker in layout["blockers"]:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		var center: Array = blocker["center_xz"]
		var height := float(blocker["height_m"])
		if String(blocker["kind"]) == "circle":
			var cylinder := CylinderShape3D.new()
			cylinder.radius = float(blocker["radius_m"])
			cylinder.height = maxf(height, 0.2)
			shape.shape = cylinder
		else:
			var box := BoxShape3D.new()
			var size: Array = blocker["size_xz"]
			box.size = Vector3(float(size[0]), height, float(size[1]))
			shape.shape = box
		shape.position = Vector3(0, height * 0.5, 0)
		body.position = Vector3(float(center[0]), 0, float(center[1]))
		body.add_child(shape)
		blocker_root.add_child(body)
		blocker_count += 1
	await physics_frame
	await physics_frame
	var space := holder.get_world_3d().direct_space_state
	var sphere := SphereShape3D.new()
	sphere.radius = float(layout["character_radius_m"])
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.collision_mask = 1
	query.collide_with_bodies = true
	query.collide_with_areas = false

	var route_samples_checked := 0
	for route in layout["routes"]:
		for sample in _sample_polyline(route["points_xz"]):
			query.transform = Transform3D(Basis(), Vector3(sample.x, 0.8, sample.y))
			var hits := space.intersect_shape(query, 1)
			route_samples_checked += 1
			if not _check(hits.is_empty(), "character sphere at %s on %s overlaps a blocker" % [sample, route["id"]]):
				return false
	for anchor in layout["anchors"]:
		var point: Array = anchor["position_xz"]
		query.transform = Transform3D(Basis(), Vector3(float(point[0]), 0.8, float(point[1])))
		if not _check(space.intersect_shape(query, 1).is_empty(), "anchor %s is blocked" % anchor["id"]):
			return false
	for landmark in layout["landmarks"]:
		var point: Array = landmark["approach_xz"]
		query.transform = Transform3D(Basis(), Vector3(float(point[0]), 0.8, float(point[1])))
		if not _check(space.intersect_shape(query, 1).is_empty(), "landmark approach %s is blocked" % landmark["id"]):
			return false
	for slot in layout["slots"]:
		var point: Array = slot["position_xz"]
		query.transform = Transform3D(Basis(), Vector3(float(point[0]), 0.8, float(point[1])))
		if not _check(space.intersect_shape(query, 1).is_empty(), "slot %s is blocked" % slot["id"]):
			return false
	query.transform = Transform3D(Basis(), Vector3(float(spawn[0]), 0.8, float(spawn[1])))
	if not _check(space.intersect_shape(query, 1).is_empty(), "spawn is blocked at character radius"):
		return false
	query.transform = Transform3D(Basis(), Vector3(-27.0, 0.8, 20.0))
	if not _check(space.intersect_shape(query, 1).is_empty(), "gate passage does not clear the character sphere"):
		return false
	query.transform = Transform3D(Basis(), Vector3(12.0, 1.2, 17.5))
	if not _check(not space.intersect_shape(query, 1).is_empty(), "terrace blocker does not block a character"):
		return false
	query.transform = Transform3D(Basis(), Vector3(-27.0, 0.8, 21.22))
	if not _check(not space.intersect_shape(query, 1).is_empty(), "gate post blocker does not block a character"):
		return false

	report = {
		"map_id": MAP_ID,
		"content_version": maps["content_version"],
		"bounds_m": bounds,
		"spawn_xz_m": spawn,
		"first_encounter_distance_m": snappedf(first_distance, 0.01),
		"encounter_groups": encounter_slots.size(),
		"boss_arena_m": arena["size_m"],
		"walkable_areas": layout["walkable_areas"].size(),
		"blockers": blocker_count,
		"anchors": layout["anchors"].size(),
		"landmarks": layout["landmarks"].size(),
		"occluders": layout["occluders"].size(),
		"routes": layout["routes"].size(),
		"route_samples_checked": route_samples_checked,
		"minimap_px": [minimap_image.get_width(), minimap_image.get_height()],
		"minimap_anchors_checked": anchors_checked,
		"scene_meshes": mesh_count,
		"scene_triangles": triangles,
		"scene_bounds_min": [snappedf(bounds_min.x, 0.01), snappedf(bounds_min.y, 0.01), snappedf(bounds_min.z, 0.01)],
		"scene_bounds_max": [snappedf(bounds_max.x, 0.01), snappedf(bounds_max.y, 0.01), snappedf(bounds_max.z, 0.01)],
		"scene_sha256": digest,
		"server_view_keys": server_maps["maps"][MAP_ID].keys(),
	}
	return true
