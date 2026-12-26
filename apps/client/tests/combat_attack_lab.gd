extends Node3D

# Standalone Warrior Unified Attack Lab (actual game camera 35 deg / 56 deg).
#
# Independent of Go/PostgreSQL: uses the real waywatcher GLB, AnimationTree,
# unified Attack Cycle, sampled blade trail, combat shaders and skill tables.
# Supports interactive controls, deterministic captures, scripted movies and a
# headless 30-second mixed-attack stress run that asserts single-play / timing /
# facing / uniform-animation invariants.
#
# Run:
#   godot --path apps/client --resolution 960x540 --rendering-method gl_compatibility \
#     res://tests/combat_attack_lab.tscn
# Automated:
#   ... res://tests/combat_attack_lab.tscn -- --stress=1 --result=path.json
#   ... res://tests/combat_attack_lab.tscn -- --capture=DIR
#   ... res://tests/combat_attack_lab.tscn -- --demo=combo_mix --duration=30 --vfx=1

const ACTOR = preload("res://combat/combat_actor.gd")
const SIM = preload("res://combat/combat_debug_sim.gd")
const LAB_FX = preload("res://combat/combat_lab_fx.gd")
const CATALOG = preload("res://combat/combat_attack_catalog.gd")
const FEEL = preload("res://combat/combat_feel.gd")
const SKILL_FX = preload("res://combat/combat_skill_fx.gd")
const UI = preload("res://combat/combat_ui.gd")
const ASSETS := "res://generated/assets.json"
const BUNDLE := "res://generated/maps.json"
const TICK_S := 0.05
const DIR_NAMES := ["正北", "东北", "正东", "东南", "正南", "西南", "正西", "西北"]
const DIR_VECTORS := [
	Vector2(0.0, -1.0), Vector2(0.70710678, -0.70710678), Vector2(1.0, 0.0), Vector2(0.70710678, 0.70710678),
	Vector2(0.0, 1.0), Vector2(-0.70710678, 0.70710678), Vector2(-1.0, 0.0), Vector2(-0.70710678, -0.70710678),
]
const ATTACK_ROTATION := [
	"", "", "skill.flame_wheel", "", "skill.pierce_thrust", "", "skill.half_moon",
	"", "skill.fire_sword", "", "skill.sky_cleave", "", "skill.moon_cleave",
	"", "skill.sun_chase", "", "skill.wild_charge", "",
]
const SPEED_OPTIONS := [-25, 0, 25, 50, 100]
const SLOW_OPTIONS := [1.0, 0.5, 0.25, 0.1]
const WEAPON_DEFAULT := "asset.lost_moonspine"
const TARGET_DUMMY := "asset.bone_guard"
const TARGET_DISTANCE := 2.15
# Real game backdrop (same map GLB, palette, ground shader, cutaway and lighting
# defaults as combat_stage.gd) so captures and recordings judge the slash under
# the actual game look. Pass --map=none for the neutral synthetic studio arena.
const DEFAULT_MAP := "map.embermoon_city"
const DEFAULT_MAP_AT := Vector2(-11.0, 2.0)
const GROUND_SHADER := preload("res://combat/combat_ground.gdshader")
const CUTAWAY_SHADER := preload("res://combat/map_cutaway.gdshader")
const EXCLUDED_SHADOWS := ["Map_Ground", "Map_Paving", "Map_Soil", "Map_WarnGround", "Map_Flame", "Map_Ember", "Map_Water", "Map_Lava", "Map_Rune", "Map_Star"]
const NON_CUTAWAY_KEYS := ["Cloth", "WarnGround", "Soil", "Water", "Lava", "Rune", "Mist", "Flame", "Ember", "Star", "Brass"]
const EMISSIVE_KEYS := {"Flame": 0.95, "Ember": 0.5, "Rune": 0.45, "Star": 0.6}

var entries: Dictionary = {}
var skills: Dictionary = {}
var base_swing_ticks := 18
var base_impact_ticks := 4
var weapon_asset := WEAPON_DEFAULT
var map_id := DEFAULT_MAP
var map_focus_arg := Vector2(INF, INF)
var _map_at_set := false
var map_focus := Vector2.ZERO
var _palette: Dictionary = {}
var _lighting: Dictionary = {}
var _map_materials: Dictionary = {}
var _cutaway_materials: Array[ShaderMaterial] = []

var player_actor: Variant
var dummy_actor: Variant
var fx: Variant
var sim: Variant
var camera: Camera3D
var camera_rig: Node3D
var ui_layer: CanvasLayer
var ui_root: Control
var status_label: Label
var phase_bar: ProgressBar
var timeline_label: Label
var sync_label: Label
var vfx_badge: Label
var skill_buttons: Dictionary = {}
var option_buttons: Dictionary = {}

# Lab-facing state
var selected_skill := ""
var facing_index := 2
var target_enabled := true
var attack_speed := 0
var slow_scale := 1.0
var paused := false
var vfx_on := true
var auto_attack := false
var close_camera := false
var show_ui := true
var manual_clock := false
var sim_time := 0.0
var _last_viewport := Vector2(960, 540)
var _step_ms := 8.333
var _swing_max_step_ms := 0.0
var _perf_samples: Array[Dictionary] = []
var _perf_window_s := 0.0
var _perf_window_frames := 0
var _camera_kick := 0.0
var _camera_shake := 0.0
var _hitstop_left := 0.0
var _active_weapon_profile: Dictionary = {}

# Results / diagnostics
var cycles_started := 0
var cycles_completed := 0
var cycles_replaced := 0
var cycles_replaced_after_impact := 0
var cycles_aborted_before_impact := 0
var duplicate_starts := 0
var actions_by_skill: Dictionary = {}
var impact_errors_ms: Array[float] = []
var impact_errors_detail: Array[Dictionary] = []
var aim_drift_max_deg := 0.0
var violations: Array[String] = []
var _current_swing: Dictionary = {}
var _cycle_swing: Dictionary = {}
var _awaiting_cycle_impact := false
var _auth_impact_clock := -1.0
var _last_impact_error_ms := 0.0
var _expected_impact_clock := -1.0
var _active_locked_yaw := 0.0
var _action_log: Array[String] = []

# Modes
var stress_mode := false
var result_path := ""
var capture_dir := ""
var demo_name := ""
var demo_duration := 30.0
var demo_exit_on_finish := false
var demo_active := false
var demo_finish_requested := false
var demo_start_clock := 0.0
var demo_seq_index := 0
var demo_pending_skill := ""
var demo_request_at := -1.0
var demo_request_done := true
var demo_facing_counter := 0
var _stress_mode := false
var _stress_input_accepted := true
var _stress_pending_skill := ""
var _stress_next_change_at := 0.0
var _stress_speed_index := 0
var _stress_facing_index := 0
var _stress_seq_index := 0
var _stress_started_by_skill: Dictionary = {}


func _ready() -> void:
	_parse_args()
	demo_exit_on_finish = not demo_name.is_empty()
	_load_data()
	_build_environment()
	_build_camera()
	_build_fx()
	_build_actors()
	# The debug simulator exists before the UI so option widgets can query idle
	# state while they are being constructed.
	sim = SIM.new()
	sim.configure(skills, base_swing_ticks, base_impact_ticks)
	sim.swing_started.connect(_on_swing_started)
	sim.impact.connect(_on_sim_impact)
	sim.swing_finished.connect(_on_swing_finished)
	sim.denied.connect(_on_sim_denied)
	sim.proc.connect(_on_sim_proc)
	if show_ui:
		_build_ui()
	if stress_mode:
		await get_tree().process_frame
		await _run_stress()
		return
	if not capture_dir.is_empty():
		await _run_capture()
		return
	_set_facing(facing_index)
	_set_target_enabled(target_enabled)
	_set_attack_speed(attack_speed)
	_set_slow_scale(slow_scale)
	_sync_target_pose()
	if not demo_name.is_empty():
		_start_demo(demo_name, demo_duration)
	elif show_ui:
		_update_ui(true)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--stress" or arg.begins_with("--stress="):
			stress_mode = true
		elif arg.begins_with("--result="):
			result_path = arg.trim_prefix("--result=")
		elif arg.begins_with("--capture="):
			capture_dir = arg.trim_prefix("--capture=")
		elif arg.begins_with("--demo="):
			demo_name = arg.trim_prefix("--demo=")
		elif arg.begins_with("--duration="):
			demo_duration = float(arg.trim_prefix("--duration="))
		elif arg.begins_with("--speed="):
			attack_speed = int(arg.trim_prefix("--speed="))
		elif arg.begins_with("--slow="):
			slow_scale = float(arg.trim_prefix("--slow="))
		elif arg.begins_with("--facing="):
			facing_index = posmod(int(arg.trim_prefix("--facing=")), 8)
		elif arg.begins_with("--vfx="):
			vfx_on = arg.trim_prefix("--vfx=") != "0"
		elif arg.begins_with("--ui="):
			show_ui = arg.trim_prefix("--ui=") != "0"
		elif arg.begins_with("--camera="):
			close_camera = arg.trim_prefix("--camera=") == "close"
		elif arg.begins_with("--weapon="):
			weapon_asset = arg.trim_prefix("--weapon=")
		elif arg.begins_with("--target="):
			target_enabled = arg.trim_prefix("--target=") != "0"
		elif arg == "--cam-close":
			close_camera = true
		elif arg.begins_with("--map="):
			map_id = arg.trim_prefix("--map=")
		elif arg.begins_with("--map-at="):
			var parts := arg.trim_prefix("--map-at=").split(",")
			if parts.size() == 2:
				map_focus_arg = Vector2(float(parts[0]), float(parts[1]))
				_map_at_set = true
	# Automated modes default to a clean game view (no debug overlay).
	if (stress_mode or not capture_dir.is_empty() or not demo_name.is_empty()) and not _has_arg("--ui="):
		show_ui = false


func _has_arg(prefix: String) -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return true
	return false


func _load_data() -> void:
	var parsed_assets: Variant = JSON.parse_string(FileAccess.get_file_as_string(ASSETS))
	if parsed_assets is Dictionary:
		entries = (parsed_assets as Dictionary).get("assets", {})
	var parsed_bundle: Variant = JSON.parse_string(FileAccess.get_file_as_string(BUNDLE))
	if parsed_bundle is Dictionary:
		var bundle: Dictionary = parsed_bundle
		var character: Variant = bundle.get("character", {})
		var character_dict: Dictionary = character if character is Dictionary else {}
		var raw_skills: Variant = character_dict.get("skills", {})
		skills = raw_skills if raw_skills is Dictionary else {}
		var combat: Variant = bundle.get("combat", {})
		if combat is Dictionary:
			var player_rules: Variant = (combat as Dictionary).get("player", {})
			if player_rules is Dictionary:
				base_swing_ticks = int((player_rules as Dictionary).get("swing_ticks", 18))
				base_impact_ticks = int((player_rules as Dictionary).get("impact_ticks", 4))


# --- scene construction -----------------------------------------------------

func _build_environment() -> void:
	var real_map := _build_real_map()
	if real_map:
		_build_lighting(true)
	else:
		_build_lighting(false)
		_build_studio_arena()


func _lighting_color(key: String, fallback: String) -> Color:
	var value := String(_lighting.get(key, fallback))
	return Color(value if value.begins_with("#") else "#" + value)


func _build_lighting(real_map: bool) -> void:
	var env_node := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_energy = float(_lighting.get("ambient_energy", 0.42 if real_map else 0.5))
	env_node.environment = environment
	add_child(env_node)
	var key := DirectionalLight3D.new()
	var fill := DirectionalLight3D.new()
	fill.shadow_enabled = false
	if real_map:
		# Same fallbacks as combat_stage._make_lighting so the lab matches the game.
		environment.background_color = _lighting_color("background", "1d2a2d")
		environment.ambient_light_color = _lighting_color("ambient_color", "dce8ef")
		key.rotation_degrees = Vector3(-49.0, -38.0, 0.0)
		key.light_energy = float(_lighting.get("sun_energy", 0.68))
		key.light_color = _lighting_color("sun_color", "ffe4c4")
		key.shadow_bias = 0.13
		key.shadow_normal_bias = 1.2
		key.directional_shadow_max_distance = 70.0
		fill.rotation_degrees = Vector3(-28.0, 150.0, 0.0)
		fill.light_energy = float(_lighting.get("fill_energy", 0.16))
		fill.light_color = _lighting_color("fill_color", "cfe0f0")
	else:
		environment.background_color = Color("#15181e")
		environment.ambient_light_color = Color("#a9bdd8")
		key.rotation_degrees = Vector3(-48.0, 34.0, 0.0)
		key.light_energy = 0.92
		key.light_color = Color("#ffe0bd")
		key.directional_shadow_max_distance = 26.0
		fill.rotation_degrees = Vector3(-30.0, -142.0, 0.0)
		fill.light_energy = 0.3
		fill.light_color = Color("#779fe6")
	key.shadow_enabled = true
	add_child(key)
	add_child(fill)


# Neutral studio arena (used when --map=none or the map asset is unavailable).
func _build_studio_arena() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(70.0, 70.0)
	ground.mesh = plane
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color("#1d1a17")
	ground_mat.roughness = 0.98
	ground.material_override = ground_mat
	add_child(ground)

	var arena := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 6.2
	disc.bottom_radius = 6.5
	disc.height = 0.05
	disc.radial_segments = 48
	arena.mesh = disc
	var arena_mat := StandardMaterial3D.new()
	arena_mat.albedo_color = Color("#2f2a24")
	arena_mat.roughness = 0.94
	arena.position = Vector3(0.0, 0.0, 0.0)
	arena.material_override = arena_mat
	add_child(arena)

	for ring_radius in [3.25, 5.9]:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = ring_radius - 0.03
		torus.outer_radius = ring_radius + 0.03
		torus.rings = 64
		torus.ring_segments = 6
		ring.mesh = torus
		var ring_mat := StandardMaterial3D.new()
		ring_mat.albedo_color = Color("#4a3d2a")
		ring_mat.metallic = 0.55
		ring_mat.roughness = 0.5
		ring.material_override = ring_mat
		ring.position = Vector3(0.0, 0.035, 0.0)
		add_child(ring)

	for spot in [Vector3(-4.4, 0.0, -3.6), Vector3(4.7, 0.0, -3.9), Vector3(-5.0, 0.0, 3.8), Vector3(5.1, 0.0, 3.5)]:
		var pillar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.55, 1.8 + 0.3 * float(int(absf(spot.x)) % 2), 0.55)
		pillar.mesh = box
		var stone := StandardMaterial3D.new()
		stone.albedo_color = Color("#22262d")
		stone.roughness = 0.9
		pillar.material_override = stone
		pillar.position = spot + Vector3(0.0, box.size.y * 0.5, 0.0)
		pillar.rotation.y = 0.35
		add_child(pillar)


# --- real map backdrop ------------------------------------------------------

func _palette_key(key: String) -> String:
	var result := ""
	for index in key.length():
		var character := key.substr(index, 1)
		if character == character.to_upper() and character != character.to_lower() and index > 0:
			result += "_"
		result += character.to_lower()
	return result


func _palette_color(key: String) -> Color:
	var value := String(_palette.get(_palette_key(key), "6c6a70"))
	return Color(value if value.begins_with("#") else "#" + value)


func _map_material(key: String) -> Material:
	if _map_materials.has(key):
		return _map_materials[key]
	if key == "Ground":
		var surface := ShaderMaterial.new()
		surface.shader = GROUND_SHADER
		surface.set_shader_parameter("earth", _palette_color("earth"))
		surface.set_shader_parameter("verge", _palette_color("verge"))
		surface.set_shader_parameter("road", _palette_color("road"))
		surface.set_shader_parameter("paving", _palette_color("paving"))
		_map_materials[key] = surface
		return surface
	if not key in NON_CUTAWAY_KEYS:
		var occluder := ShaderMaterial.new()
		occluder.shader = CUTAWAY_SHADER
		occluder.set_shader_parameter("tint", _palette_color(key))
		occluder.set_shader_parameter("roughness", 0.32 if key == "Crystal" else 0.86)
		# Hero stays at world origin; camera direction is fixed in the lab.
		var azimuth := deg_to_rad(35.0)
		var pitch := deg_to_rad(56.0)
		occluder.set_shader_parameter("focus_xz", Vector2.ZERO)
		occluder.set_shader_parameter("camera_dir_xz", Vector2(sin(azimuth), cos(azimuth)))
		occluder.set_shader_parameter("hero_height_m", 1.86)
		occluder.set_shader_parameter("camera_tan", tan(pitch))
		occluder.set_shader_parameter("cutout_radius_m", 1.8)
		occluder.set_shader_parameter("cutout_cone", 0.14)
		occluder.set_shader_parameter("cutout_reach_m", 12.0)
		occluder.set_shader_parameter("cutout_strength", 1.0)
		_cutaway_materials.append(occluder)
		_map_materials[key] = occluder
		return occluder
	var painted := StandardMaterial3D.new()
	painted.resource_name = key
	painted.albedo_color = _palette_color(key)
	painted.roughness = 0.86
	if key in ["Cloth", "WarnGround", "Soil", "Water", "Lava", "Rune", "Mist"]:
		painted.cull_mode = BaseMaterial3D.CULL_DISABLED
	if key == "Brass":
		painted.metallic = 0.3
		painted.roughness = 0.45
	if EMISSIVE_KEYS.has(key):
		painted.emission_enabled = true
		painted.emission = painted.albedo_color
		painted.emission_energy_multiplier = float(EMISSIVE_KEYS[key])
		painted.roughness = 0.3
		painted.cull_mode = BaseMaterial3D.CULL_DISABLED
	_map_materials[key] = painted
	return painted


func _build_real_map() -> bool:
	if map_id.is_empty() or map_id == "none" or map_id == "studio":
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(BUNDLE))
	if not parsed is Dictionary:
		return false
	var maps: Variant = (parsed as Dictionary).get("maps", {})
	if not maps is Dictionary or not (maps as Dictionary).has(map_id):
		push_warning("attack lab: unknown map %s, using studio arena" % map_id)
		return false
	var record: Dictionary = (maps as Dictionary)[map_id]
	var scene_path := String(record.get("scene", ""))
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		push_warning("attack lab: map scene missing for %s, using studio arena" % map_id)
		return false
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return false
	var slug := map_id.get_slice(".", 1) if map_id.contains(".") else map_id
	var style_text := FileAccess.get_file_as_string("res://generated/map_style_%s.json" % slug)
	if style_text.is_empty():
		style_text = FileAccess.get_file_as_string("res://generated/map_style.json")
	var style: Variant = JSON.parse_string(style_text) if not style_text.is_empty() else null
	if style is Dictionary:
		var palette_raw: Variant = (style as Dictionary).get("palette", {})
		if palette_raw is Dictionary:
			_palette = palette_raw
		var lighting_raw: Variant = (style as Dictionary).get("lighting", {})
		if lighting_raw is Dictionary:
			_lighting = lighting_raw
	var layout: Dictionary = record.get("layout", {})
	var focus := map_focus_arg if _map_at_set else (DEFAULT_MAP_AT if map_id == DEFAULT_MAP else Vector2(INF, INF))
	if not focus.is_finite():
		for role in ["junction", "arena_entry", "spawn"]:
			for anchor in layout.get("anchors", []):
				if String(anchor.get("role", "")) == role:
					var point: Array = anchor.get("position_xz", [0.0, 0.0])
					focus = Vector2(float(point[0]), float(point[1]))
					break
			if focus.is_finite():
				break
	if not focus.is_finite():
		focus = Vector2.ZERO
	map_focus = focus
	var map_root := packed.instantiate() as Node3D
	map_root.name = "RealMap"
	map_root.position = Vector3(-focus.x, 0.0, -focus.y)
	add_child(map_root)
	for child in map_root.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance.mesh == null:
			continue
		for slot in instance.mesh.get_surface_count():
			var imported := instance.mesh.surface_get_material(slot)
			var key := "Ground" if String(instance.name) == "Map_Ground" else ""
			if imported != null and not imported.resource_name.is_empty():
				key = imported.resource_name
			instance.set_surface_override_material(slot, _map_material(key))
		if String(instance.name) in EXCLUDED_SHADOWS or String(instance.name) in ["Map_Flame", "Map_Ember"]:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return true


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.near = 0.1
	camera.far = 160.0
	add_child(camera)
	camera.current = true
	camera_rig = Node3D.new()
	add_child(camera_rig)
	_apply_camera()


# Matches combat/combat_camera.gd defaults: azimuth 35, pitch 56, span 12.6 m.
func _apply_camera() -> void:
	var azimuth := deg_to_rad(35.0)
	var pitch := deg_to_rad(56.0)
	var span := 6.4 if close_camera else 12.6
	var dir := _current_dir()
	var center_xz := dir * 0.35 if close_camera else dir * 0.62
	var target := Vector3(center_xz.x, 0.0, center_xz.y)
	var offset := Vector3(sin(azimuth) * cos(pitch), sin(pitch), cos(azimuth) * cos(pitch)) * 34.0
	camera.position = target + offset
	camera.look_at(target, Vector3.UP)
	camera.size = span


func _build_fx() -> void:
	fx = LAB_FX.new()
	add_child(fx)
	fx.camera = camera
	fx.set_enabled(vfx_on)


func _build_actors() -> void:
	var cache: Dictionary = {}
	player_actor = ACTOR.new()
	add_child(player_actor)
	player_actor.build(entries, "asset.waywatcher", false, cache)
	_attach_weapon(player_actor, weapon_asset, cache)
	player_actor.position = Vector3.ZERO
	player_actor.set_manual_mode(true)
	player_actor.attack_started.connect(_on_actor_attack_started)
	player_actor.attack_impact.connect(_on_actor_attack_impact)
	player_actor.attack_finished.connect(_on_actor_attack_finished)
	player_actor.attack_aborted.connect(_on_actor_attack_aborted)

	dummy_actor = ACTOR.new()
	add_child(dummy_actor)
	dummy_actor.build(entries, TARGET_DUMMY, false, cache)
	dummy_actor.set_manual_mode(true)
	dummy_actor.play_loop("idle", 1.0)
	_sync_target_pose()


func _attach_weapon(actor: Variant, asset: String, cache: Dictionary) -> void:
	for fit in entries.get("asset.waywatcher", {}).get("attachments", []):
		if String(fit.get("asset", "")) == asset:
			actor.attach_weapon(entries, asset, fit, false, cache)
			return
	if not entries.has(asset):
		weapon_asset = "asset.moss_iron_spear"
		for fit in entries.get("asset.waywatcher", {}).get("attachments", []):
			if String(fit.get("asset", "")) == weapon_asset:
				actor.attach_weapon(entries, weapon_asset, fit, false, cache)
				return


# --- target / facing / options ---------------------------------------------

func _current_dir() -> Vector2:
	return DIR_VECTORS[posmod(facing_index, DIR_VECTORS.size())]


func _sync_target_pose() -> void:
	var dir := _current_dir()
	if dummy_actor != null and is_instance_valid(dummy_actor):
		var pos := Vector3(dir.x, 0.0, dir.y) * TARGET_DISTANCE
		dummy_actor.position = pos
		dummy_actor.snap_facing(-dir)
		dummy_actor.visible = target_enabled
	if sim != null:
		sim.aim = dir
		sim.target_enabled = target_enabled


func _set_facing(index: int) -> void:
	facing_index = posmod(index, DIR_VECTORS.size())
	if option_buttons.has("facing"):
		(option_buttons["facing"] as OptionButton).select(facing_index)
	_sync_target_pose()
	_apply_camera()
	if not player_actor.attack_active:
		player_actor.snap_facing(_current_dir())


func _set_target_enabled(enabled: bool) -> void:
	target_enabled = enabled
	if option_buttons.has("target"):
		(option_buttons["target"] as OptionButton).select(0 if enabled else 1)
	_sync_target_pose()


func _set_attack_speed(value: int) -> void:
	attack_speed = value
	if sim != null:
		sim.set_attack_speed(value)
	if option_buttons.has("speed"):
		var index := SPEED_OPTIONS.find(value)
		if index >= 0:
			(option_buttons["speed"] as OptionButton).select(index)


func _set_slow_scale(value: float) -> void:
	slow_scale = clampf(value, 0.01, 4.0) if value > 0.0 else 1.0
	if option_buttons.has("slow"):
		var index := SLOW_OPTIONS.find(value)
		if index >= 0:
			(option_buttons["slow"] as OptionButton).select(index)


func _set_vfx(enabled: bool) -> void:
	vfx_on = enabled
	if fx != null:
		fx.set_enabled(enabled)
	if player_actor != null and is_instance_valid(player_actor):
		if not enabled:
			player_actor.clear_blade_trail()
	if ui_root != null and vfx_badge != null:
		vfx_badge.text = "VFX: ON" if enabled else "VFX: OFF（仅动作验收）"
		vfx_badge.modulate = Color("#b9e3c6") if enabled else Color("#ffbf7a")
	if option_buttons.has("vfx"):
		(option_buttons["vfx"] as CheckButton).set_pressed_no_signal(enabled)


func _set_camera_close(close: bool) -> void:
	close_camera = close
	_apply_camera()


func _select_skill(skill_id: String) -> void:
	selected_skill = skill_id
	if skill_buttons.has(skill_id):
		for key: Variant in skill_buttons.keys():
			(skill_buttons[key] as Button).set_pressed_no_signal(String(key) == skill_id)
	if ui_root != null:
		_update_ui(true)


func _cycle_skill(delta: int) -> void:
	var order: Array = CATALOG.LAB_ROTATION
	var index := order.find(selected_skill)
	if index < 0:
		index = 0
	_select_skill(String(order[posmod(index + delta, order.size())]))


func _reset_state() -> void:
	demo_active = false
	demo_finish_requested = false
	sim.reset()
	sim.set_meta("battle_trance", false)
	sim.set_attack_speed(attack_speed)
	sim.aim = _current_dir()
	sim.target_enabled = target_enabled
	sim_time = 0.0
	sim.time = 0.0
	_swing_max_step_ms = _step_ms
	if player_actor != null and is_instance_valid(player_actor):
		player_actor.cancel_attack("reset")
		player_actor.revive()
		player_actor.clear_blade_trail()
		player_actor.snap_facing(_current_dir())
		player_actor.lunge(0.0, 0.1)
		player_actor.play_loop("combat_idle", 1.0)
	if dummy_actor != null and is_instance_valid(dummy_actor):
		dummy_actor.revive()
		dummy_actor.play_loop("idle", 1.0)
	if fx != null:
		fx.clear()
		fx.sim_time = 0.0
		fx.set_aura("fire_blade", false, SKILL_FX.AURA_FIRE, 0.95, SKILL_FX.visual("skill.fire_sword"))
		fx.set_aura("battle_trance", false, SKILL_FX.AURA_TRANCE, 1.25, SKILL_FX.visual("skill.battle_trance"))
	cycles_started = 0
	cycles_completed = 0
	cycles_replaced = 0
	cycles_replaced_after_impact = 0
	cycles_aborted_before_impact = 0
	duplicate_starts = 0
	actions_by_skill.clear()
	impact_errors_ms.clear()
	impact_errors_detail.clear()
	aim_drift_max_deg = 0.0
	violations.clear()
	_current_swing = {}
	_cycle_swing = {}
	_awaiting_cycle_impact = false
	_auth_impact_clock = -1.0
	_last_impact_error_ms = 0.0
	_expected_impact_clock = -1.0
	_hitstop_left = 0.0
	_camera_kick = 0.0
	_camera_shake = 0.0
	_action_log.clear()
	if sim != null:
		if not sim.swing_started.is_connected(_on_swing_started):
			sim.swing_started.connect(_on_swing_started)
	_sync_target_pose()


func _violation(message: String) -> void:
	if violations.size() < 24:
		violations.append(message)
	if not _stress_mode:
		push_warning("AttackLab: " + message)


# --- simulation loop --------------------------------------------------------

func _process(delta: float) -> void:
	_last_viewport = get_viewport().get_visible_rect().size
	if capture_dir.is_empty() and not stress_mode and not manual_clock and delta > 0.0:
		_sample_perf(delta)
	if capture_dir.is_empty() and not stress_mode:
		if not paused:
			var dt := delta * slow_scale
			if dt > 0.0:
				_simulate(dt)
		_advance_camera_feedback(delta)
		if demo_active:
			_demo_tick()
	if ui_root != null:
		_update_ui(false)


# Real-time frame / render load sampling (windowed interactive and demo runs).
func _sample_perf(delta: float) -> void:
	_perf_window_s += delta
	_perf_window_frames += 1
	if _perf_window_s < 0.5:
		return
	_perf_samples.append({
		"fps": float(_perf_window_frames) / _perf_window_s,
		"draw_calls": float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)),
		"objects": float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)),
		"static_mb": float(OS.get_static_memory_usage()) / 1048576.0,
	})
	_perf_window_s = 0.0
	_perf_window_frames = 0


func _perf_summary() -> Dictionary:
	if _perf_samples.is_empty():
		return {}
	var fps_total := 0.0
	var fps_min := INF
	var draws := 0.0
	var prims := 0.0
	var objects := 0.0
	var mem_max := 0.0
	for sample in _perf_samples:
		fps_total += float(sample["fps"])
		fps_min = minf(fps_min, float(sample["fps"]))
		draws += float(sample["draw_calls"])
		prims += float(sample["primitives"])
		objects += float(sample["objects"])
		mem_max = maxf(mem_max, float(sample["static_mb"]))
	var count := float(_perf_samples.size())
	return {
		"samples": _perf_samples.size(),
		"fps_avg": snappedf(fps_total / count, 0.1), "fps_min": snappedf(fps_min, 0.1),
		"draw_calls_avg": snappedf(draws / count, 0.1), "primitives_avg": snappedf(prims / count, 1.0),
		"objects_avg": snappedf(objects / count, 0.1), "static_memory_peak_mb": snappedf(mem_max, 0.1),
		"adapter": RenderingServer.get_video_adapter_name(), "os": OS.get_name(),
		"window": "%dx%d" % [int(_last_viewport.x), int(_last_viewport.y)],
		"vsync_mode": DisplayServer.window_get_vsync_mode(),
	}


func _simulate(dt: float) -> void:
	_step_ms = dt * 1000.0
	_swing_max_step_ms = maxf(_swing_max_step_ms, _step_ms)
	sim_time += dt
	# 1) authoritative local server clock (20 Hz -> events -> Attack Cycle starts)
	sim.advance(dt)
	# 2) deterministic presentation clock (AnimationTree + Attack Cycle + trail)
	player_actor.manual_advance(dt)
	dummy_actor.manual_advance(dt)
	if dummy_actor.action_lock <= 0.0 and dummy_actor.current_action != "idle" and not dummy_actor.attack_active:
		dummy_actor.play_loop("idle", 1.0)
	if sim.is_idle() and not player_actor.attack_active and player_actor.action_lock <= 0.0:
		player_actor.play_loop("combat_idle", 1.0)
	# 3) VFX layer on the same clock
	if fx != null:
		fx.advance(dt, sim_time)
	_verify_step(dt)


func _step_fixed(step: float) -> void:
	if capture_dir.is_empty() and not stress_mode:
		_simulate(step)
		_update_ui(true)


func _verify_step(_dt: float) -> void:
	# Facing lock invariant: the actor may not rotate between cast start and end.
	if player_actor != null and player_actor.attack_active and player_actor.attack_cycle != null \
			and player_actor.attack_cycle.active:
		var drift := absf(angle_difference(player_actor.rotation.y, _active_locked_yaw))
		aim_drift_max_deg = maxf(aim_drift_max_deg, rad_to_deg(drift))
		if rad_to_deg(drift) > 0.5 and violations.size() < 24:
			_violation("facing drifted %.2f deg during cycle" % rad_to_deg(drift))


func _on_swing_started(info: Dictionary) -> void:
	var profile: Dictionary = info["profile"]
	var skill_id := String(info.get("skill_id", ""))
	var dir: Vector2 = info.get("aim", _current_dir())
	if not _stress_mode and fx != null and String(profile.get("effect", "")) == "dash":
		fx.on_cast_start(profile, Vector3.ZERO, dir, SKILL_FX.visual(skill_id))
	# Any preempted cycle must already have landed its impact; pre-impact
	# takeover means two animations fought over one cut.
	if player_actor.attack_active and player_actor.attack_cycle != null and player_actor.attack_cycle.active:
		var prev_cycle: Variant = player_actor.attack_cycle
		if int(prev_cycle.impact_count) == 0:
			cycles_aborted_before_impact += 1
			_violation("cycle replaced before impact (seq %s -> %s)" % [str(_cycle_swing.get("seq", "?")), str(info.get("seq", "?"))])
		else:
			cycles_replaced += 1
			cycles_replaced_after_impact += 1
	_active_locked_yaw = atan2(-dir.x, -dir.y)
	player_actor.snap_facing(dir)
	var started_before := int(player_actor.attack_cycle.started_count) if player_actor.attack_cycle != null else 0
	if not player_actor.begin_attack_cycle(profile):
		_violation("actor rejected begin_attack_cycle for " + skill_id)
		return
	cycles_started += 1
	if int(player_actor.attack_cycle.started_count) != started_before + 1:
		duplicate_starts += 1
		_violation("unexpected started_count for " + skill_id)
	_current_swing = info.duplicate(true)
	_cycle_swing = info.duplicate(true)
	_expected_impact_clock = sim_time + float(profile.get("impact_s", 0.2))
	_auth_impact_clock = -1.0
	_awaiting_cycle_impact = true
	_swing_max_step_ms = _step_ms
	_apply_lunge(profile)
	if not _stress_mode:
		_begin_swing_trail(profile, skill_id)
		_update_auras()
	# Log action actually used by the actor vs. the data-driven catalogue.
	var action_used := String(player_actor.attack_profile.get("action", ""))
	var expected_action := CATALOG.action_for(skill_id)
	if action_used != expected_action:
		_violation("action mismatch for %s: %s != %s" % [skill_id, action_used, expected_action])
	if not actions_by_skill.has(skill_id):
		actions_by_skill[skill_id] = {}
	(actions_by_skill[skill_id] as Dictionary)[action_used] = int((actions_by_skill[skill_id] as Dictionary).get(action_used, 0)) + 1
	_action_log.append(skill_id)
	if _action_log.size() > 32:
		_action_log.pop_front()
	if _stress_mode:
		_stress_started_by_skill[skill_id] = int(_stress_started_by_skill.get(skill_id, 0)) + 1
		_stress_seq_index += 1
		_stress_pending_skill = String(ATTACK_ROTATION[_stress_seq_index % ATTACK_ROTATION.size()])
		_stress_input_accepted = false
	if demo_active and not demo_finish_requested:
		demo_seq_index += 1
		demo_pending_skill = String(ATTACK_ROTATION[demo_seq_index % ATTACK_ROTATION.size()])
		demo_request_at = sim_time + float(profile.get("cycle_s", 0.9)) - 0.18
		demo_request_done = false


func _apply_lunge(profile: Dictionary) -> void:
	if not bool(profile.get("uses_overhead", false)):
		return
	var skill_id := String(profile.get("skill_id", ""))
	if skill_id == "skill.fire_sword":
		return
	var distance_m := 0.10
	if String(profile.get("shape", "cone")) == "line":
		distance_m = 0.18
	if skill_id == "skill.sky_cleave":
		distance_m = 0.24
	elif skill_id == "skill.sun_chase":
		distance_m = 0.18
	var impact_s := float(profile.get("impact_s", 0.2))
	var recovery_s := float(profile.get("recovery_s", 0.5))
	player_actor.lunge(distance_m, impact_s + clampf(recovery_s * 0.42, 0.12, 0.45), impact_s)


func _begin_swing_trail(profile: Dictionary, skill_id: String) -> void:
	if not vfx_on:
		return
	if not bool(profile.get("uses_overhead", false)):
		return
	var weapon := FEEL.weapon_profile(weapon_asset)
	var window := CATALOG.blade_trail_window(profile, weapon)
	var colors: Array
	if skill_id.is_empty():
		colors = [weapon.get("tint_a", Color("#ffb066")), weapon.get("tint_b", Color("#fff2cc")), weapon.get("accent", Color("#b8451c"))]
		if sim.fire_blade:
			colors = [Color("#ff8a2e"), Color("#ffe6a0"), Color("#b2330f")]
	else:
		var visual := SKILL_FX.visual(skill_id)
		if FEEL.SKILL_TRAIL_COLORS.has(skill_id):
			var raw: Array = FEEL.SKILL_TRAIL_COLORS[skill_id]
			colors = [raw[0], raw[1], raw[2]]
		else:
			colors = [visual.get("tint_a", Color("#ffb066")), visual.get("tint_b", Color("#fff0c8")), visual.get("accent", Color("#b8451c"))]
	var intensity := float(window.get("intensity", 1.0))
	if not skill_id.is_empty():
		intensity += 0.08
	player_actor.begin_blade_trail(colors, float(window["duration_s"]), intensity, float(window["life_s"]), float(window["start_s"]))


func _on_actor_attack_started(_action: String) -> void:
	pass


func _on_actor_attack_impact(_action: String) -> void:
	if not _awaiting_cycle_impact:
		return
	_awaiting_cycle_impact = false
	var err_ms := (sim_time - _expected_impact_clock) * 1000.0
	_last_impact_error_ms = err_ms
	impact_errors_ms.append(err_ms)
	var detail := {"seq": int(_cycle_swing.get("seq", 0)), "skill": String(_cycle_swing.get("skill_id", "")), "error_ms": snappedf(err_ms, 0.01)}
	impact_errors_detail.append(detail)
	# The swing starts on a 20 Hz tick inside a frame and the cycle lands on a
	# later frame, so real-time playback quantizes the observed impact by the
	# frame steps around it. A single OS hitch anywhere between the start tick
	# and the impact frame shows up as one late frame, so the real-time
	# tolerance follows the largest frame step seen since the swing started.
	# Fixed-step runs (stress, Movie Maker) stay at 32 ms.
	var tolerance := maxf(32.0, maxf(_step_ms, _swing_max_step_ms) * 2.2 + 2.0)
	if absf(err_ms) > tolerance:
		_violation("impact timing drift %.1f ms for %s (step %.1f ms, swing max step %.1f ms)" % [
			err_ms, String(_cycle_swing.get("skill_id", "")), _step_ms, _swing_max_step_ms])


func _on_actor_attack_finished(_action: String) -> void:
	cycles_completed += 1


func _on_actor_attack_aborted(_action: String, reason: String) -> void:
	if reason == "replaced":
		# counted in _on_swing_started; replacement count itself lives on the cycle
		pass


func _on_sim_impact(info: Dictionary) -> void:
	_auth_impact_clock = sim.time
	var profile: Dictionary = info["profile"]
	var skill_id := String(info.get("skill_id", ""))
	var dir: Vector2 = info.get("aim", _current_dir())
	var origin := Vector3.ZERO
	var hit := bool(info.get("hit", false))
	var imbued := bool(info.get("fire_blade_proc", false))
	var effect := String(profile.get("effect", "damage"))
	var damaging := skill_id.is_empty() or effect == "damage" or effect == "dash"
	if _stress_mode:
		if hit and damaging and not bool(profile.get("is_utility", false)) and skill_id != "skill.fire_sword":
			var fb := FEEL.hit_feedback(skill_id, false, FEEL.weapon_profile(weapon_asset))
			player_actor.freeze_animation_at_impact(float(fb.hitstop))
		return
	if hit and damaging and not bool(profile.get("is_utility", false)) and skill_id != "skill.fire_sword":
		var fb := FEEL.hit_feedback(skill_id, false, FEEL.weapon_profile(weapon_asset))
		player_actor.freeze_animation_at_impact(float(fb.hitstop))
		_hitstop_left = maxf(_hitstop_left, float(fb.hitstop))
		_camera_shake = maxf(_camera_shake, float(fb.shake) * 0.8)
		_camera_kick = maxf(_camera_kick, float(fb.zoom) * 1.8)
		dummy_actor.kick_recoil(float(fb.recoil))
		if dummy_actor.has_action("hit"):
			dummy_actor.play_oneshot("hit", 1.0, 0.22)
	fx.on_impact(profile, origin, dir, player_actor, hit, imbued)
	_update_auras()


func _on_sim_proc(info: Dictionary) -> void:
	if _stress_mode or not vfx_on:
		return
	var dir: Vector2 = _current_dir()
	fx.on_fire_blade_proc(info, Vector3.ZERO, Vector3(dir.x, 0.0, dir.y) * TARGET_DISTANCE, player_actor)
	_update_auras()


func _on_swing_finished(_info: Dictionary) -> void:
	pass


func _on_sim_denied(_skill_id: String, _reason: String) -> void:
	pass


func _update_auras() -> void:
	if fx == null:
		return
	var fire_visual := SKILL_FX.visual("skill.fire_sword")
	var trance_visual := SKILL_FX.visual("skill.battle_trance")
	var fire_active: bool = bool(sim.fire_blade)
	fx.set_aura("fire_blade", fire_active and vfx_on, SKILL_FX.AURA_FIRE, 0.95, fire_visual)
	fx.place_aura("fire_blade", Vector3.ZERO)
	var trance_on := bool(sim.get_meta("battle_trance", false))
	fx.set_aura("battle_trance", trance_on and vfx_on, SKILL_FX.AURA_TRANCE, 1.25, trance_visual)
	fx.place_aura("battle_trance", Vector3.ZERO)


func _advance_camera_feedback(delta: float) -> void:
	_camera_kick = move_toward(_camera_kick, 0.0, delta * 0.35)
	_camera_shake = move_toward(_camera_shake, 0.0, delta * 0.4)
	_hitstop_left = maxf(0.0, _hitstop_left - delta)
	if camera_rig != null:
		camera_rig.position = Vector3(sin(sim_time * 61.0) * _camera_shake, 0.0, cos(sim_time * 47.0) * _camera_shake * 0.7) * 0.18
		camera_rig.position.y = -_camera_kick * 0.12


# --- interactive commands ---------------------------------------------------

func _request_selected() -> void:
	if player_actor == null or sim == null:
		return
	_sync_target_pose()
	if selected_skill == "skill.battle_trance":
		var enabled := not bool(sim.get_meta("battle_trance", false))
		sim.set_meta("battle_trance", enabled)
		if fx != null:
			fx.spawn_burst(Vector3.ZERO, SKILL_FX.BURST_WARD, 1.4, 0.5, SKILL_FX.visual("skill.battle_trance"))
		if enabled and not player_actor.attack_active:
			player_actor.play_oneshot("skill_battle_trance", 1.0, 0.5)
		_update_auras()
		return
	sim.request_skill(selected_skill)


func _request_basic() -> void:
	_sync_target_pose()
	sim.request_skill("")


func _set_auto_attack(enabled: bool) -> void:
	auto_attack = enabled
	_sync_target_pose()
	sim.set_held(enabled)


func _on_pause_toggled(enabled: bool) -> void:
	paused = enabled


func _start_live_stress() -> void:
	_reset_state()
	_start_demo("combo_mix", 30.0)


# --- demo / movie mode ------------------------------------------------------

func _start_demo(name: String, duration: float) -> void:
	_reset_state()
	demo_name = name
	demo_duration = maxf(1.0, duration)
	demo_active = true
	demo_finish_requested = false
	demo_start_clock = sim_time
	demo_seq_index = 0
	demo_request_done = true
	demo_facing_counter = 0
	if name == "skill_tour":
		_stress_pending_skill = ""
	_select_skill("")
	_set_facing(facing_index)
	_sync_target_pose()
	sim.request_skill("")


func _demo_tick() -> void:
	if not demo_active:
		return
	var elapsed := sim_time - demo_start_clock
	if not demo_finish_requested and not demo_request_done and demo_request_at >= 0.0 and sim_time >= demo_request_at:
		# Change aim between casts to prove facing follows the target hand-off.
		if demo_facing_counter % 2 == 0:
			var next_index := posmod(facing_index + 1 + (demo_seq_index / 2) % 2, DIR_VECTORS.size())
			_set_facing(next_index)
			_sync_target_pose()
		demo_facing_counter += 1
		if sim.request_skill(demo_pending_skill):
			demo_request_done = true
		else:
			demo_request_at = sim_time + 0.04
	if elapsed >= demo_duration and not demo_finish_requested:
		demo_finish_requested = true
		demo_request_done = true
		demo_request_at = -1.0
		sim.clear_input()
	if demo_finish_requested and sim.is_idle() and not player_actor.attack_active:
		demo_active = false
		_write_result(_collect_result("pass" if violations.is_empty() else "fail"))
		print("LAB demo %s finished: cycles=%d completed=%d replaced=%d violations=%d" % [demo_name, cycles_started, cycles_completed, cycles_replaced, violations.size()])
		if demo_exit_on_finish:
			get_tree().quit(0 if violations.is_empty() else 1)
		else:
			# Interactive run (UI button): keep the lab open, hand control back.
			demo_finish_requested = false
			sim.clear_input()
			_sync_target_pose()
			if option_buttons.has("auto"):
				(option_buttons["auto"] as CheckButton).set_pressed_no_signal(false)
			auto_attack = false
			_update_ui(true)


# --- 30s headless stress ----------------------------------------------------

func _run_stress() -> void:
	_stress_mode = true
	show_ui = false
	_reset_state()
	_stress_mode = true
	var total_s := maxf(demo_duration, 30.0) if demo_name.is_empty() else maxf(demo_duration, 30.0)
	if _has_arg("--duration="):
		total_s = demo_duration
	var step := 1.0 / 120.0
	_stress_seq_index = 0
	_stress_pending_skill = String(ATTACK_ROTATION[0])
	_stress_input_accepted = true
	_stress_speed_index = 0
	_stress_facing_index = 2
	_stress_next_change_at = 1.7
	_set_attack_speed(SPEED_OPTIONS[0])
	sim.set_meta("battle_trance", false)
	sim.aim = _current_dir()
	sim.target_enabled = true
	sim.set_held(false)
	# open with a basic attack, then let the automated input driver chain.
	sim.request_skill("")
	var sim_seconds := 0.0
	var step_count := 0
	var max_deg := 0.0
	while sim_seconds < total_s:
		if sim_time >= _stress_next_change_at:
			_stress_speed_index = (_stress_speed_index + 1) % SPEED_OPTIONS.size()
			_set_attack_speed(SPEED_OPTIONS[_stress_speed_index])
			_stress_facing_index = (_stress_facing_index + 1 + _stress_speed_index % 2) % DIR_VECTORS.size()
			sim.aim = DIR_VECTORS[_stress_facing_index]
			sim.target_enabled = true
			_stress_next_change_at += 1.7
		if not _stress_input_accepted:
			if sim.request_skill(_stress_pending_skill):
				_stress_input_accepted = true
		_simulate(step)
		sim_seconds += step
		step_count += 1
	# Let the last buffered cast and any hit-stop settle (no new inputs).
	_stress_input_accepted = true
	var settle := 0.0
	while settle < 2.2:
		_simulate(step)
		settle += step
		if sim.is_idle() and not player_actor.attack_active:
			break
	# Final consistency checks.
	if _awaiting_cycle_impact:
		_violation("cycle impact never fired for seq %s" % str(_cycle_swing.get("seq", "?")))
	if cycles_started != int(sim.cast_sequence):
		violation("started cycles %d != authoritative swings %d" % [cycles_started, sim.cast_sequence])
	if player_actor.attack_cycle != null and cycles_started != int(player_actor.attack_cycle.started_count):
		violation("started count mismatch: lab %d actor %d" % [cycles_started, player_actor.attack_cycle.started_count])
	for skill_id: Variant in actions_by_skill.keys():
		var used: Dictionary = actions_by_skill[skill_id]
		var expected := CATALOG.action_for(String(skill_id))
		for action: Variant in used.keys():
			if String(action) != expected:
				violation("skill %s used unexpected action %s" % [String(skill_id), String(action)])
	var result := _collect_result("pass" if violations.is_empty() else "fail")
	result["mode"] = "stress"
	result["sim_seconds"] = snappedf(sim_seconds, 0.001)
	result["steps"] = step_count
	result["sim_ticks"] = sim.tick
	result["started_by_skill"] = _stress_started_by_skill
	result["aim_drift_max_deg"] = snappedf(aim_drift_max_deg, 0.0001)
	_write_result(result)
	if violations.is_empty():
		print("PASS attack lab stress: %.0fs, %d cycles (%d basic / %d skills), replays=%d, final_tick=%d, impact_err_max=%.2fms, aim_drift=%.4fdeg" % [
			sim_seconds, cycles_started, int(_stress_started_by_skill.get("", 0)),
			cycles_started - int(_stress_started_by_skill.get("", 0)), duplicate_starts, sim.tick,
			impact_error_max_abs(), aim_drift_max_deg])
		get_tree().quit(0)
	else:
		print("FAIL attack lab stress: %d violations: %s" % [violations.size(), "; ".join(violations)])
		get_tree().quit(1)


func impact_error_max_abs() -> float:
	var worst := 0.0
	for value in impact_errors_ms:
		worst = maxf(worst, absf(value))
	return worst


func violation(message: String) -> void:
	_violation(message)


func _collect_result(outcome: String) -> Dictionary:
	var max_abs := impact_error_max_abs()
	return {
		"result": outcome, "violations": violations.duplicate(),
		"cycles_started": cycles_started, "cycles_completed": cycles_completed,
		"cycles_replaced": cycles_replaced, "cycles_replaced_after_impact": cycles_replaced_after_impact,
		"cycles_aborted_before_impact": cycles_aborted_before_impact,
		"duplicate_starts": duplicate_starts,
		"actions_by_skill": actions_by_skill.duplicate(true),
		"impact_error_max_abs_ms": snappedf(max_abs, 0.01),
		"impact_error_mean_ms": snappedf(_mean_abs(impact_errors_ms), 0.01),
		"aim_drift_max_deg": snappedf(aim_drift_max_deg, 0.0001),
		"attack_speed": attack_speed, "vfx": vfx_on, "weapon": weapon_asset,
		"sample_impact_errors": impact_errors_detail.slice(maxi(0, impact_errors_detail.size() - 12)),
		"action_log_tail": _action_log.slice(maxi(0, _action_log.size() - 18)),
		"perf": _perf_summary(),
	}


func _mean_abs(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for value in values:
		total += absf(value)
	return total / float(values.size())


func _write_result(data: Dictionary) -> void:
	if result_path.is_empty():
		return
	var file := FileAccess.open(result_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "  ") + "\n")
		file.close()


# --- capture mode -----------------------------------------------------------

func _run_capture() -> void:
	if capture_dir.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(capture_dir)
	manual_clock = true
	paused = true
	show_ui = false
	await get_tree().process_frame
	await get_tree().process_frame
	# 1) Overhead slash: 8 directions x VFX on/off x key beats, actual game camera.
	for v in [true, false]:
		_set_vfx(v)
		for dir_index in 8:
			_reset_state()
			_set_target_enabled(true)
			_set_facing(dir_index)
			_sync_target_pose()
			await _render_idle()
			sim.request_skill("")
			var profile: Dictionary = _current_swing_profile()
			var impact_s := float(profile.get("impact_s", 0.2))
			var strike_s := float(profile.get("strike_s", 0.06))
			var recovery_s := float(profile.get("recovery_s", 0.7))
			var beats := [
				["01_windup", float(profile.get("raise_s", 0.1)) * 0.9],
				["02_apex", impact_s - strike_s - 0.006],
				["03_strike", impact_s - 0.012],
				["04_impact", impact_s + 0.016],
				["05_follow", impact_s + minf(0.14, recovery_s * 0.35)],
				["06_recover", impact_s + recovery_s * 0.72],
			]
			for beat in beats:
				await _capture_at(float(beat[1]))
				await _save_png("overhead_vfx%s_dir%d_%s.png" % ["on" if v else "off", dir_index, String(beat[0])])
	# 2) Close-up apex/contact for documentation (VFX off).
	_set_vfx(false)
	_set_camera_close(true)
	_reset_state()
	_set_facing(2)
	_sync_target_pose()
	await _render_idle()
	sim.request_skill("")
	var basic_profile: Dictionary = _current_swing_profile()
	var basic_impact := float(basic_profile.get("impact_s", 0.2))
	var basic_strike := float(basic_profile.get("strike_s", 0.06))
	await _capture_at(basic_impact - basic_strike - 0.006)
	await _save_png("studio_vfx_off_apex.png")
	await _capture_at(basic_impact + 0.016)
	await _save_png("studio_vfx_off_impact.png")
	_set_camera_close(false)
	# 3) Skill VFX sheet: every attack skill on a dummy, game camera, VFX on.
	_set_vfx(true)
	var capture_skills := [
		"skill.flame_wheel", "skill.moon_cleave", "skill.half_moon", "skill.pierce_thrust",
		"skill.fire_sword", "skill.sky_cleave", "skill.sun_chase", "skill.wild_charge", "skill.iron_vow",
	]
	for skill_id in capture_skills:
		_reset_state()
		_set_facing(2)
		_set_target_enabled(true)
		_sync_target_pose()
		await _render_idle()
		sim.request_skill(skill_id)
		var profile: Dictionary = _current_swing_profile()
		var impact_s := float(profile.get("impact_s", 0.2))
		var windup_at := maxf(0.05, impact_s * 0.45)
		var beats2 := []
		if bool(profile.get("uses_overhead", false)):
			var strike_s := float(profile.get("strike_s", 0.06))
			beats2 = [
				["01_windup", impact_s - strike_s - 0.006],
				["02_strike", impact_s - 0.012],
				["03_impact", impact_s + 0.035],
				["04_follow", impact_s + 0.16],
			]
		else:
			beats2 = [
				["01_windup", windup_at],
				["02_impact", impact_s + 0.035],
				["03_follow", impact_s + 0.18],
			]
		var slug: String = String(skill_id).replace("skill.", "")
		for beat in beats2:
			await _capture_at(float(beat[1]))
			await _save_png("skill_%s_%s.png" % [slug, String(beat[0])])
		# fire-blade release follows on the next basic hit for documentation
		if skill_id == "skill.fire_sword":
			await _capture_at(impact_s + 0.35)
			sim.request_skill("")
			var next_profile: Dictionary = _current_swing_profile()
			var next_impact := float(next_profile.get("impact_s", 0.2))
			var base_clock := sim_time
			await _capture_at(base_clock + next_impact + 0.035)
			await _save_png("skill_fire_sword_04_release.png")
	var meta := {
		"result": "pass", "images": 8 * 2 * 6 + 2 + 7 * 4 + 2 * 3 + 1, "camera": "35deg azimuth / 56deg pitch / span 12.6m (studio 6.4m)",
		"map": map_id, "map_focus": [map_focus.x, map_focus.y],
	}
	_write_result(meta)
	print("PASS attack lab capture -> %s" % capture_dir)
	get_tree().quit(0)


func _current_swing_profile() -> Dictionary:
	if _current_swing.has("profile"):
		return _current_swing["profile"]
	if not sim.active_info().is_empty():
		return sim.active_info().get("profile", {})
	return {}


func _render_idle() -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw


func _capture_at(clock_time: float) -> void:
	var guard := 0
	while sim_time < clock_time - 1e-6 and guard < 6000:
		var dt := minf(1.0 / 120.0, clock_time - sim_time)
		_simulate(dt)
		guard += 1
	await _render_idle()


func _save_png(filename: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image == null:
		_violation("viewport image unavailable for " + filename)
		return
	image.save_png(capture_dir.path_join(filename))


# --- UI ---------------------------------------------------------------------

func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	add_child(ui_layer)
	ui_root = Control.new()
	ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(ui_root)
	var bold: Font = UI.fonts()[700]
	var regular: Font = UI.fonts()[500]

	# Left control panel
	var panel := PanelContainer.new()
	panel.position = Vector2(10, 10)
	panel.custom_minimum_size = Vector2(292, 0)
	panel.add_theme_stylebox_override("panel", UI.box(Color(0.045, 0.055, 0.075, 0.9), Color("#8a6a3a"), 8, 1, true))
	ui_root.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	panel.add_child(vbox)
	var title := Label.new()
	title.text = "战士统一攻击 · 战斗调试台"
	title.add_theme_font_override("font", bold)
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color("#f1d8a8"))
	vbox.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "同一下劈 · 技能仅换特效 · 20Hz 权威时序"
	subtitle.add_theme_font_override("font", regular)
	subtitle.add_theme_font_size_override("font_size", 11)
	subtitle.add_theme_color_override("font_color", Color("#9aa7b8"))
	vbox.add_child(subtitle)

	var skill_grid := GridContainer.new()
	skill_grid.columns = 2
	skill_grid.add_theme_constant_override("h_separation", 4)
	skill_grid.add_theme_constant_override("v_separation", 4)
	vbox.add_child(skill_grid)
	var group := ButtonGroup.new()
	for skill_id: Variant in CATALOG.LAB_ROTATION:
		var id := String(skill_id)
		var button := Button.new()
		button.text = CATALOG.label(id)
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size = Vector2(132, 25)
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_override("font", regular)
		button.add_theme_font_size_override("font_size", 12)
		button.add_theme_color_override("font_color", Color("#d7dde6"))
		button.add_theme_color_override("font_pressed_color", Color("#1c150c"))
		button.add_theme_stylebox_override("normal", UI.box(Color(0.11, 0.13, 0.17, 0.92), Color(0.32, 0.36, 0.43, 0.9), 5, 1, false))
		button.add_theme_stylebox_override("hover", UI.box(Color(0.17, 0.19, 0.25, 0.96), Color("#c3924f"), 5, 1, false))
		button.add_theme_stylebox_override("pressed", UI.box(Color("#d9a85c"), Color("#ffe2a8"), 5, 1, false))
		button.pressed.connect(_select_skill.bind(id))
		skill_grid.add_child(button)
		skill_buttons[id] = button
	skill_buttons[""] .set_pressed_no_signal(true)

	_add_option_row(vbox, bold, regular, "攻速", "speed", ["-25%", "0%", "+25%", "+50%", "+100%"], SPEED_OPTIONS.find(attack_speed), _on_speed_selected)
	_add_option_row(vbox, bold, regular, "目标", "target", ["木桩", "空挥"], 0, _on_target_selected)
	_add_option_row(vbox, bold, regular, "朝向", "facing", DIR_NAMES, facing_index, _on_facing_selected)
	_add_option_row(vbox, bold, regular, "播放", "slow", ["1.0x", "0.5x", "0.25x", "0.1x"], SLOW_OPTIONS.find(slow_scale) if SLOW_OPTIONS.has(slow_scale) else 0, _on_slow_selected)
	_add_option_row(vbox, bold, regular, "镜头", "camera", ["游戏镜头 12.6m", "近景检查 6.4m"], 0, _on_camera_selected)
	_add_option_row(vbox, bold, regular, "武器", "weapon", ["失落月脊", "苔铁叶矛", "冰川巨剑"], 0, _on_weapon_selected)

	var toggles := HBoxContainer.new()
	toggles.add_theme_constant_override("separation", 6)
	vbox.add_child(toggles)
	var vfx_toggle := CheckButton.new()
	vfx_toggle.text = "特效 VFX"
	vfx_toggle.button_pressed = vfx_on
	vfx_toggle.focus_mode = Control.FOCUS_NONE
	vfx_toggle.add_theme_font_override("font", regular)
	vfx_toggle.add_theme_font_size_override("font_size", 12)
	vfx_toggle.toggled.connect(_set_vfx)
	toggles.add_child(vfx_toggle)
	option_buttons["vfx"] = vfx_toggle
	var auto_toggle := CheckButton.new()
	auto_toggle.text = "自动连击"
	auto_toggle.focus_mode = Control.FOCUS_NONE
	auto_toggle.add_theme_font_override("font", regular)
	auto_toggle.add_theme_font_size_override("font_size", 12)
	auto_toggle.toggled.connect(_set_auto_attack)
	toggles.add_child(auto_toggle)
	option_buttons["auto"] = auto_toggle
	var pause_toggle := CheckButton.new()
	pause_toggle.text = "暂停"
	pause_toggle.focus_mode = Control.FOCUS_NONE
	pause_toggle.add_theme_font_override("font", regular)
	pause_toggle.add_theme_font_size_override("font_size", 12)
	pause_toggle.toggled.connect(_on_pause_toggled)
	toggles.add_child(pause_toggle)
	option_buttons["pause"] = pause_toggle

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 5)
	vbox.add_child(actions)
	actions.add_child(_small_button("出招 [空格]", bold, regular, _request_basic, 92))
	actions.add_child(_small_button("单步 1/60s", bold, regular, func() -> void: _step_fixed(1.0 / 60.0), 92))
	actions.add_child(_small_button("重置", bold, regular, _reset_state, 80))

	var actions2 := HBoxContainer.new()
	actions2.add_theme_constant_override("separation", 5)
	vbox.add_child(actions2)
	actions2.add_child(_small_button("选定技能 [Enter]", bold, regular, _request_selected, 144))
	actions2.add_child(_small_button("30秒混战演示", bold, regular, _start_live_stress, 130))

	# Right telemetry panel
	var right := PanelContainer.new()
	right.anchor_left = 1.0
	right.anchor_right = 1.0
	right.offset_left = -316
	right.offset_right = -10
	right.offset_top = 10
	right.add_theme_stylebox_override("panel", UI.box(Color(0.045, 0.055, 0.075, 0.9), Color("#5d6b82"), 8, 1, true))
	ui_root.add_child(right)
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 4)
	right.add_child(rbox)
	var rtitle := Label.new()
	rtitle.text = "Attack Cycle 遥测"
	rtitle.add_theme_font_override("font", bold)
	rtitle.add_theme_font_size_override("font_size", 15)
	rtitle.add_theme_color_override("font_color", Color("#cfe0f5"))
	rbox.add_child(rtitle)
	status_label = Label.new()
	status_label.add_theme_font_override("font", regular)
	status_label.add_theme_font_size_override("font_size", 12)
	status_label.add_theme_color_override("font_color", Color("#e1e7ef"))
	rbox.add_child(status_label)
	phase_bar = ProgressBar.new()
	phase_bar.custom_minimum_size = Vector2(286, 14)
	phase_bar.show_percentage = false
	phase_bar.min_value = 0.0
	phase_bar.max_value = 100.0
	phase_bar.add_theme_stylebox_override("background", UI.box(Color(0.08, 0.09, 0.12, 0.95), Color(0.25, 0.29, 0.36, 0.9), 4, 1, false))
	phase_bar.add_theme_stylebox_override("fill", UI.box(Color("#d39a4f"), Color("#ffd895"), 4, 0, false))
	rbox.add_child(phase_bar)
	timeline_label = Label.new()
	timeline_label.add_theme_font_override("font", regular)
	timeline_label.add_theme_font_size_override("font_size", 11)
	timeline_label.add_theme_color_override("font_color", Color("#b7c3d3"))
	rbox.add_child(timeline_label)
	sync_label = Label.new()
	sync_label.add_theme_font_override("font", regular)
	sync_label.add_theme_font_size_override("font_size", 11)
	sync_label.add_theme_color_override("font_color", Color("#b7c3d3"))
	rbox.add_child(sync_label)
	vfx_badge = Label.new()
	vfx_badge.add_theme_font_override("font", bold)
	vfx_badge.add_theme_font_size_override("font_size", 12)
	rbox.add_child(vfx_badge)
	_set_vfx(vfx_on)

	var hint := Label.new()
	hint.text = "空格 普攻/选定技能   Enter 选定技能   [ ] 切换技能   V 特效   P 暂停   F 单步   R 重置"
	hint.add_theme_font_override("font", regular)
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.86, 0.9, 0.96, 0.82))
	hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	hint.add_theme_constant_override("shadow_offset_x", 1)
	hint.add_theme_constant_override("shadow_offset_y", 1)
	hint.anchor_left = 0.5
	hint.anchor_right = 0.5
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_left = -300
	hint.offset_right = 300
	hint.offset_top = -24
	hint.offset_bottom = -6
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_root.add_child(hint)
	_update_ui(true)


func _small_button(text: String, bold: Font, regular: Font, callback: Callable, width: float) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(width, 27)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", regular)
	button.add_theme_font_size_override("font_size", 12)
	button.add_theme_color_override("font_color", Color("#f0e2c6"))
	button.add_theme_stylebox_override("normal", UI.box(Color(0.16, 0.14, 0.12, 0.94), Color("#8a6a3a"), 5, 1, false))
	button.add_theme_stylebox_override("hover", UI.box(Color(0.27, 0.22, 0.16, 0.98), Color("#e3b26b"), 5, 1, false))
	button.add_theme_stylebox_override("pressed", UI.box(Color("#d9a85c"), Color("#ffe2a8"), 5, 1, false))
	button.pressed.connect(callback)
	return button


func _add_option_row(parent: VBoxContainer, bold: Font, regular: Font, label_text: String, key: String,
		items: Array, selected: int, callback: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(40, 24)
	label.add_theme_font_override("font", bold)
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color("#c8b58f"))
	row.add_child(label)
	var option := OptionButton.new()
	option.custom_minimum_size = Vector2(242, 25)
	option.focus_mode = Control.FOCUS_NONE
	option.add_theme_font_override("font", regular)
	option.add_theme_font_size_override("font_size", 12)
	for item: Variant in items:
		option.add_item(String(item))
	option.select(clampi(selected, 0, maxi(0, items.size() - 1)))
	option.item_selected.connect(callback)
	row.add_child(option)
	option_buttons[key] = option


func _on_speed_selected(index: int) -> void:
	_set_attack_speed(int(SPEED_OPTIONS[clampi(index, 0, SPEED_OPTIONS.size() - 1)]))


func _on_target_selected(index: int) -> void:
	_set_target_enabled(index == 0)


func _on_facing_selected(index: int) -> void:
	_set_facing(index)


func _on_slow_selected(index: int) -> void:
	_set_slow_scale(float(SLOW_OPTIONS[clampi(index, 0, SLOW_OPTIONS.size() - 1)]))


func _on_camera_selected(index: int) -> void:
	_set_camera_close(index == 1)


func _on_weapon_selected(index: int) -> void:
	var ids := [WEAPON_DEFAULT, "asset.moss_iron_spear", "asset.glacier_greatsword"]
	if index < 0 or index >= ids.size():
		return
	weapon_asset = String(ids[index])
	var cache: Dictionary = {}
	_attach_weapon(player_actor, weapon_asset, cache)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key := (event as InputEventKey).keycode
		match key:
			KEY_SPACE:
				if selected_skill.is_empty():
					_request_basic()
				else:
					_request_selected()
				get_viewport().set_input_as_handled()
			KEY_ENTER, KEY_KP_ENTER:
				_request_selected()
			KEY_BRACKETLEFT:
				_cycle_skill(-1)
			KEY_BRACKETRIGHT:
				_cycle_skill(1)
			KEY_V:
				_set_vfx(not vfx_on)
			KEY_P:
				paused = not paused
				if option_buttons.has("pause"):
					(option_buttons["pause"] as CheckButton).set_pressed_no_signal(paused)
			KEY_F:
				paused = true
				if option_buttons.has("pause"):
					(option_buttons["pause"] as CheckButton).set_pressed_no_signal(true)
				_step_fixed(1.0 / 60.0)
			KEY_R:
				_reset_state()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
				var order_indices := [2, 3, 4, 5, 6, 7, 8, 9, 10]
				var order: Array = CATALOG.LAB_ROTATION
				var order_index := int(order_indices[key - KEY_1])
				if order_index < order.size():
					_select_skill(String(order[order_index]))


func _update_ui(force: bool) -> void:
	if ui_root == null or status_label == null or sim == null:
		return
	if not force and Engine.get_process_frames() % 2 == 1:
		return
	var active: bool = player_actor.attack_active or not sim.is_idle()
	var phase_text := "待机"
	var phase_color := Color("#9fb0c6")
	var progress := 0.0
	var detail := ""
	if player_actor.attack_cycle != null and active:
		var cycle: Variant = player_actor.attack_cycle
		var profile: Dictionary = player_actor.attack_profile
		phase_text = {"windup": "前摇 WIND-UP", "strike": "挥砍 STRIKE", "recovery": "后摇 RECOVERY"}.get(cycle.phase, "待机")
		phase_color = {"windup": Color("#8fc6ff"), "strike": Color("#ffd37a"), "recovery": Color("#a5dcae")}.get(cycle.phase, Color("#9fb0c6"))
		progress = cycle.progress() * 100.0
		detail = "动作 %s · %s\n总时长 %.2fs (%d Tick) · 命中 %.2fs (%d Tick)\n前摇 %.3fs · 挥砍 %.3fs · 后摇 %.3fs" % [
			CATALOG.label(String(profile.get("skill_id", ""))), String(profile.get("action", "")),
			float(profile.get("cycle_s", 0.0)), int(profile.get("total_ticks", 0)),
			float(profile.get("impact_s", 0.0)), int(profile.get("impact_ticks", 0)),
			float(profile.get("strike_time_s", 0.0)), float(profile.get("impact_s", 0.0)) - float(profile.get("strike_time_s", 0.0)),
			float(profile.get("recovery_s", 0.0))]
		if String(profile.get("action", "")) == CATALOG.BASIC_ACTION:
			detail += "\n时间映射 举 %.2fx / 劈 %.2fx / 收 %.2fx" % [
				_segment_speed(profile, 0), _segment_speed(profile, 2), _segment_speed(profile, 3)]
	status_label.text = "阶段：%s\n%s" % [phase_text, detail if detail != "" else "等待出招…"]
	status_label.add_theme_color_override("font_color", phase_color)
	phase_bar.value = progress
	timeline_label.text = "同步：Cycle 命中 %.2fs  vs  权威 %.2fs  (误差 %+.1f ms)\n朝向：%s %s · 锁定偏航 %.1f°  目标：%s" % [
		_expected_impact_clock, _auth_impact_clock if _auth_impact_clock >= 0.0 else _expected_impact_clock,
		_last_impact_error_ms, DIR_NAMES[facing_index], "木桩" if target_enabled else "空挥",
		rad_to_deg(_active_locked_yaw), "在场" if target_enabled else "无"]
	sync_label.text = "出刀 %d · 完成 %d · 后摇覆盖 %d · 误抢占 %d\n违规 %d · 最大命中误差 %.1f ms · 攻速 %+d%% · 步进 %s" % [
		cycles_started, cycles_completed, cycles_replaced_after_impact, cycles_aborted_before_impact,
		violations.size(), impact_error_max_abs(), attack_speed, "暂停" if paused else "运行"]
	if not violations.is_empty():
		sync_label.add_theme_color_override("font_color", Color("#ff9a7a"))
	else:
		sync_label.add_theme_color_override("font_color", Color("#b7c3d3"))


func _segment_speed(profile: Dictionary, index: int) -> float:
	var segments: Array = profile.get("segments", [])
	if index >= 0 and index < segments.size():
		return float(segments[index].get("speed", 1.0))
	return 1.0
