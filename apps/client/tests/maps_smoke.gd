extends SceneTree

const MAP_BUNDLE := "res://generated/maps.json"
const DETAIL_ID := "map.nightfall_ashroad"
const FIXTURE_ID := "map.phase0_fixture"


func _initialize() -> void:
	await process_frame
	var ok := _check_maps()
	if ok:
		print("PASS Phase 2.4 client map bundle keeps fixture, scene binding and server field separation")
	quit(0 if ok else 1)


func _check_maps() -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAP_BUNDLE))
	if not data is Dictionary:
		return _fail("map bundle is missing or invalid")
	var maps: Dictionary = data.get("maps", {})
	if not maps.has(FIXTURE_ID) or not maps.has(DETAIL_ID):
		return _fail("map bundle is missing the fixture or map sample")
	var detail: Dictionary = maps[DETAIL_ID]
	for required in ["display_name", "preview_asset", "scene", "scene_sha256", "layout"]:
		if not detail.has(required):
			return _fail("detailed map client view is missing " + required)
	if detail.has("bounds_m") or detail.has("spawn_xz_m") or detail.has("interest_radius_m"):
		return _fail("server map fields leaked into the detailed client view")
	var scene_path := String(detail["scene"])
	if not scene_path.begins_with("res://assets/generated/maps/") or not ResourceLoader.exists(scene_path, "PackedScene"):
		return _fail("map sample scene is not imported: " + scene_path)
	var layout: Dictionary = detail["layout"]
	if layout.get("walkable_areas", []).is_empty() or layout.get("landmarks", []).size() < 2:
		return _fail("map sample layout lacks walkable areas or landmarks")
	if layout.get("minimap", {}).get("bearing_anchors", {}).size() != 4:
		return _fail("map sample minimap lacks four bearing anchors")
	var preview_asset := String(detail["preview_asset"])
	if not preview_asset.begins_with("res://assets/generated/") or not ResourceLoader.exists(preview_asset, "PackedScene"):
		return _fail("map sample preview asset does not resolve: " + preview_asset)
	return true


func _fail(message: String) -> bool:
	push_error(message)
	return false
