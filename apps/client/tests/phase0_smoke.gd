extends SceneTree

const MAP_BUNDLE := "res://generated/maps.json"
const FIXTURE_ID := "map.phase0_fixture"


func _initialize() -> void:
	await process_frame
	var passed := _check_fixture()
	if passed:
		print("PASS Phase 0 client import, asset binding, dimensions, camera and collision")
	quit(0 if passed else 1)


func _check_fixture() -> bool:
	var bundle_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAP_BUNDLE))
	if not bundle_data is Dictionary:
		return _fail("map bundle is missing or invalid")
	var maps: Dictionary = bundle_data.get("maps", {})
	var map_view: Dictionary = maps.get(FIXTURE_ID, {})
	var model_path: String = map_view.get("preview_asset", "")
	if model_path.is_empty() or not ResourceLoader.exists(model_path, "PackedScene"):
		return _fail("map asset binding is missing or does not resolve")
	if map_view.has("spawn_xz_m") or map_view.has("bounds_m"):
		return _fail("server map fields are present in the client view")

	var entry: String = ProjectSettings.get_setting("application/run/main_scene")
	var scene := load(entry) as PackedScene
	if scene == null:
		return _fail("main scene could not be loaded")
	var preview := scene.instantiate()
	root.add_child(preview)

	var model := preview.get_node("Fixture/Model") as Node3D
	if model.scene_file_path != model_path:
		return _fail("main scene does not exercise the asset bound by the map")
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	if meshes.size() != 1:
		return _fail("expected one imported beacon mesh")
	var mesh_instance := meshes[0] as MeshInstance3D
	if mesh_instance.mesh.get_surface_count() != 3:
		return _fail("expected three imported material surfaces")
	var bounds: AABB = mesh_instance.global_transform * mesh_instance.mesh.get_aabb()
	if not bounds.size.is_equal_approx(Vector3(0.84, 1.4, 0.84)) or not is_zero_approx(bounds.position.y):
		return _fail("unexpected Godot Y-up dimensions or floor contact: %s" % bounds)

	var collision := preview.get_node("Fixture/Collision") as CollisionShape3D
	var box := collision.shape as BoxShape3D
	if collision.disabled or box == null or not box.size.is_equal_approx(bounds.size):
		return _fail("incorrect collision bounds")
	if not collision.global_position.is_equal_approx(bounds.get_center()):
		return _fail("collision center does not match the fixture")
	var camera := root.get_camera_3d()
	if camera == null or camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		return _fail("the orthographic preview camera is not current")
	if camera.is_position_behind(bounds.get_center()) or not camera.is_position_in_frustum(bounds.get_center()):
		return _fail("asset is outside the fixed camera")
	if ProjectSettings.get_setting("display/window/handheld/orientation") != DisplayServer.SCREEN_SENSOR_LANDSCAPE:
		return _fail("client does not use sensor landscape")
	return true


func _fail(message: String) -> bool:
	push_error(message)
	return false
