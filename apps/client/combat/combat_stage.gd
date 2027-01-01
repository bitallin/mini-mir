extends Node3D

signal change_server_requested

const ACTOR = preload("res://combat/combat_actor.gd")
const CAMERA_RIG = preload("res://combat/combat_camera.gd")
const HUD = preload("res://combat/combat_hud.gd")
const AUDIO = preload("res://combat/combat_audio.gd")
const FEEDBACK = preload("res://combat/feedback_settings.gd")
const BOSS_PRESENTATION = preload("res://combat/boss_presentation.gd")
const GROUND_SHADER = preload("res://combat/combat_ground.gdshader")
const CUTAWAY_SHADER = preload("res://combat/map_cutaway.gdshader")
const KIT_GROUND_SHADER = preload("res://combat/map_kit_ground.gdshader")
const KIT_SURFACE_SHADER = preload("res://combat/map_kit_surface.gdshader")
const KIT_MANIFEST_PATH := "res://generated/map_kits.json"
const KIT_TEXTURE_PATH := "res://assets/generated/map_kit/"
const BOSS_SPELL := preload("res://combat/boss_spell.gd")
const PATTERNS := ["", "lane", "cross", "star", "pool", "blight", "wings", "hollow", "eclipse"]
const DODGE_HINTS := {
	"lane": "侧移避锋", "cross": "斜向走位", "star": "避开八道熔痕",
	"pool": "离开落点", "blight": "移入净环", "wings": "退入双翼间",
	"hollow": "贴近月心", "eclipse": "移入月环",
}
const TELEGRAPH_SHADER = preload("res://combat/combat_telegraph.gdshader")
const RING_TELEGRAPH_SHADER = preload("res://combat/combat_telegraph_ring.gdshader")
const SLASH_SHADER = preload("res://combat/combat_slash.gdshader")
const RING_SHADER = preload("res://combat/combat_ring.gdshader")
const SKILL_FX = preload("res://combat/combat_skill_fx.gd")
const SKILL_FX_SHADER = preload("res://combat/combat_skill_fx.gdshader")
const FEEL = preload("res://combat/combat_feel.gd")
const ATTACK_CATALOG = preload("res://combat/combat_attack_catalog.gd")
const TRAIL_SHADER = preload("res://combat/combat_weapon_trail.gdshader")
const IMPACT_SHADER = preload("res://combat/combat_impact.gdshader")
const UI = preload("res://combat/combat_ui.gd")
const MAP_DATA = preload("res://map/map_data.gd")
const MAP_MARKERS = preload("res://map/map_markers.gd")
const LEGACY_STYLE_PATH := "res://generated/map_style.json"
const LEGACY_MINIMAP_PATH := "res://generated/minimap_nightfall_ashroad.png"

const EXCLUDED_SHADOWS := ["Map_Ground", "Map_Paving", "Map_Soil", "Map_WarnGround", "Map_Flame", "Map_Ember", "Map_Water", "Map_Lava", "Map_Rune", "Map_Star"]
const NON_CUTAWAY_KEYS := [
	"Cloth", "WarnGround", "Soil", "Water", "Lava", "Rune", "Mist",
	"Flame", "Ember", "Star", "Brass",
]
const PLAYER_ANIM := "attack_overhead"
const SPARK_POOL := 28
const SLASH_LIFE := 0.24
const RARE := Color("#82cdff")
const EPIC := Color("#d7a1ff")
const REALM_GRADE := {
	# Per-encounter ground grading keeps warnings and boss silhouettes legible.
	"bonecrypt_4": {"ground": 0.68, "tint": "e4cfb2", "lantern_gain": 2.55, "lantern": [1.0, 0.62, 0.30]},
	"drowned_mire_4": {"ground": 0.53, "tint": "aecbc1", "lantern_gain": 2.40, "lantern": [1.0, 0.67, 0.32]},
	"cinder_forge_4": {"ground": 0.70, "tint": "efd8c6", "lantern_gain": 2.35, "lantern": [1.0, 0.48, 0.20]},
	"frostcrow_keep_4": {"ground": 0.78, "tint": "bdd9ea", "lantern_gain": 2.15, "lantern": [0.42, 0.76, 1.0]},
	"abyssal_moonwell_4": {"ground": 0.47, "tint": "9ea9d8", "lantern_gain": 1.95, "lantern": [0.46, 0.72, 1.0]},
}
const REALM_COLORS := {
	# The default snow albedo clipped to white under the cold sun; muted ice
	# keeps the raven reliquary and cyan attack cues clearly separated.
	"frostcrow_keep_4": {"snow": "a9c4d8", "ice": "79b6d8", "crystal": "67d4ff"},
}

var world: Node
var connection: Node
var map_id := ""
var map_record: Dictionary = {}
var combat_def: Dictionary = {}
var growth_def: Dictionary = {}
var character_def: Dictionary = {}
var all_character_quests: Array = []
var npcs: Array = []
var quests: Array = []
var portals: Array = []
var layout: Dictionary = {}
var entries: Dictionary = {}
var _quest_defs: Dictionary = {}
var _npc_defs: Dictionary = {}
var _npc_nodes: Dictionary = {}
var _portal_defs: Dictionary = {}
var _portal_nodes: Dictionary = {}
var _portal_rings: Array[Dictionary] = []
var _waypoint_nodes: Array[Dictionary] = []
var map_data: RefCounted
var _last_combat_ms := -100000
var style: Dictionary = {}
var palette: Dictionary = {}
var _lighting: Dictionary = {}

var low := false
var camera: Camera3D
var camera_rig: RefCounted
var map_root: Node3D
var gate_node: Node3D
var gate_materials: Array[StandardMaterial3D] = []
var gate_alpha := 1.0
var _map_materials: Dictionary = {}
var _kit_materials: Dictionary = {}
var _kit_textures: Dictionary = {}
var _asset_materials: Dictionary = {}
var _shadow_material: StandardMaterial3D

var hud: Control
var audio: Node
var _layer: CanvasLayer
var _configured := false
var online := false
var self_id := ""
var _needs_resync := false
var _bulletin_resync := false
var _last_event_seq := 0
var _last_attack_press := 0
var _focus_id := ""
var _self_prev: Dictionary = {}
var _self_hp_prev := -1
var _combat_active := false

var players: Dictionary = {}
var monsters: Dictionary = {}
var _rings: Array[Dictionary] = []
var _ring_mesh: QuadMesh

var _cutaway_materials: Array[ShaderMaterial] = []
var _cutaway_focus := Vector2.ZERO
var _gate_position := Vector2.ZERO
var _gate_yaw_deg := -90.0
var _has_gate := false
var _azimuth := 0.0
var _sparks: Array[Dictionary] = []
var _slashes: Array[Dictionary] = []
var _pending_fx: Array[Dictionary] = []
var _skill_fx: Array[Dictionary] = []
var _trails: Array[Dictionary] = []
var _pending_trails: Array[Dictionary] = []
var _impacts: Array[Dictionary] = []
var _afterimages: Array[Dictionary] = []
var _trail_meshes: Dictionary = {}
var _impact_mesh: QuadMesh
var _hitstop := 0.0
var feel_stats: Dictionary = {
	"hitstop": 0, "trails": 0, "afterimages": 0, "impacts": 0,
	"combo_actions": [], "skill_actions": [], "spatial_audio": 0, "trail_delays": [],
	"attack_cycles": 0, "cycle_replacements": 0, "overhead_skills": 0,
}
var _self_auras: Dictionary = {}
var _fx_counter := 0
var _spark_mesh: BoxMesh
var _spark_material: StandardMaterial3D
var _spark_multimesh: MultiMesh
var _slash_mesh: QuadMesh
var _skill_fx_mesh: QuadMesh
var _elapsed := 0.0
var _safe_polygon: Array = []
var _debug_events: Array[Dictionary] = []
var _visibility_timer := 0.0
var _crowd_count := 0
var _far_lod_active := false
# When false all attack VFX (trails, slashes, sparks, flashes, skill quads and
# afterimages) are skipped; animation, hit-stop, camera kick and audio remain.
var vfx_enabled := true
var _loot_cue_until := 0
var _loot_cue_grade := 0
var _relic_burst_until := 0
var _relic_rites: Array[Node3D] = []


func setup(owner_world: Node, link: Node, target_map: String, record: Dictionary,
		combat: Dictionary, catalog: Dictionary, growth: Dictionary = {},
		npc_defs: Array = [], quest_defs: Array = [], portal_defs: Array = [],
		character_data: Dictionary = {}, all_quest_defs: Array = [], bundle: Dictionary = {}) -> void:
	world = owner_world
	connection = link
	map_id = target_map
	map_record = record
	combat_def = combat
	growth_def = growth
	character_def = character_data
	all_character_quests = all_quest_defs
	npcs = npc_defs
	quests = quest_defs
	portals = portal_defs
	_quest_defs.clear()
	_npc_defs.clear()
	_portal_defs.clear()
	for quest in quests:
		if quest is Dictionary:
			_quest_defs[String(quest.get("id", ""))] = quest
	for npc in npcs:
		if npc is Dictionary:
			_npc_defs[String(npc.get("id", ""))] = npc
	for portal in portals:
		if portal is Dictionary:
			_portal_defs[String(portal.get("id", ""))] = portal
	layout = record.get("layout", {})
	entries = catalog.get("assets", {})
	map_data = MAP_DATA.new()
	var bundle_source: Dictionary = bundle
	if bundle_source.is_empty():
		var parsed_bundle: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://generated/maps.json"))
		if parsed_bundle is Dictionary:
			bundle_source = parsed_bundle
	if not bundle_source.is_empty():
		map_data.load_bundle(bundle_source)
	_load_style()
	_resolve_quality()
	self_id = String(connection.self_id)
	online = connection.state == connection.State.ONLINE
	_build_world()
	_build_fx()
	_spawn_portal_nodes()
	if _map_slug() == "embermoon_city":
		var sanctuary := preload("res://combat/evernight.gd").new()
		add_child(sanctuary)
		sanctuary.setup(self, low)
	_spawn_waypoint_nodes()
	_build_audio_and_hud()
	connection.snapshot_received.connect(_on_snapshot)
	connection.bulletin_received.connect(_on_bulletin)
	connection.state_changed.connect(_on_connection_state)
	_last_attack_press = hud.attack_press_count
	if online:
		_apply_snapshot(true)
		_apply_bulletin(true)
	_configured = true
	if online:
		_handle_transfer_arrival()
		_resume_pending_nav()


func _map_slug() -> String:
	if map_id.contains("."):
		return map_id.get_slice(".", 1)
	return map_id


func _load_style() -> void:
	var path := "res://generated/map_style_%s.json" % _map_slug()
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		text = FileAccess.get_file_as_string(LEGACY_STYLE_PATH)
	if not text.is_empty():
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Dictionary:
			style = parsed
			palette = style.get("palette", {})
			var raw_lighting: Variant = style.get("lighting", {})
			_lighting = raw_lighting if raw_lighting is Dictionary else {}
	if layout.has("camera"):
		_azimuth = deg_to_rad(float(layout["camera"].get("azimuth_deg", 35.0)))
	_find_gate_position()


func _find_gate_position() -> void:
	if _map_slug() == "embermoon_city":
		return
	_has_gate = false
	for landmark in layout.get("landmarks", []):
		if String(landmark.get("kind", "")) == "gate":
			var point: Array = landmark.get("position_xz", [-27.0, 20.0])
			var approach: Array = landmark.get("approach_xz", point)
			var dx := float(approach[0]) - float(point[0])
			var dz := float(approach[1]) - float(point[1])
			_gate_position = Vector2(float(point[0]), float(point[1]))
			_gate_yaw_deg = -90.0 if absf(dx) >= absf(dz) else 0.0
			_has_gate = true
			return


func _find_anchor(role: String) -> Array:
	for anchor in layout.get("anchors", []):
		if String(anchor.get("role", "")) == role:
			return anchor.get("position_xz", [0.0, 0.0])
	return [0.0, 0.0]


func _map_bounds() -> Vector2:
	var mm: Dictionary = layout.get("minimap", {})
	var width := float(mm.get("width_px", 768.0)) * float(mm.get("meters_per_px", 0.125))
	var height := float(mm.get("height_px", 576.0)) * float(mm.get("meters_per_px", 0.125))
	if width <= 0.0 or height <= 0.0:
		return Vector2(96.0, 72.0)
	return Vector2(width, height)


func _viewport_size() -> Vector2:
	var viewport := get_viewport()
	if viewport == null:
		return Vector2(960, 540)
	var size := viewport.get_visible_rect().size
	if size.x < 1.0 or size.y < 1.0:
		return Vector2(960, 540)
	return size


func _resolve_quality() -> void:
	var quality := "low" if OS.has_feature("mobile") else "standard"
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--quality="):
			quality = option.trim_prefix("--quality=")
	low = quality == "low"
	var viewport := get_viewport()
	if viewport != null:
		viewport.msaa_3d = Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X


func _palette_key(key: String) -> String:
	var result := ""
	for index in key.length():
		var character := key.substr(index, 1)
		if character == character.to_upper() and character != character.to_lower() and index > 0:
			result += "_"
		result += character.to_lower()
	return result


func _palette_color(key: String) -> Color:
	var palette_key := _palette_key(key)
	var overrides: Dictionary = REALM_COLORS.get(_map_slug(), {})
	var value := String(overrides.get(palette_key, palette.get(palette_key, "6c6a70")))
	if value.begins_with("#"):
		return Color(value)
	return Color("#" + value)


static var _kit_manifest: Dictionary = {}
static var _kit_manifest_ready := false


func _kit_theme() -> Dictionary:
	var ref: Variant = style.get("kit")
	if not ref is Dictionary:
		return {}
	var kit_id := String(ref.get("id", ""))
	var theme_id := String(ref.get("theme", ""))
	if kit_id.is_empty() or theme_id.is_empty():
		return {}
	if not _kit_manifest_ready:
		_kit_manifest_ready = true
		var text := FileAccess.get_file_as_string(KIT_MANIFEST_PATH)
		if not text.is_empty():
			var parsed: Variant = JSON.parse_string(text)
			if parsed is Dictionary:
				_kit_manifest = parsed
	return _kit_manifest.get("kits", {}).get(kit_id, {}).get("themes", {}).get(theme_id, {})


func _kit_texture(tex_id: String, kind: String) -> Texture2D:
	var key := "%s_%s" % [tex_id, kind]
	if _kit_textures.has(key):
		return _kit_textures[key]
	var resource := "%s%s.jpg" % [KIT_TEXTURE_PATH, key]
	var texture: Texture2D = load(resource) if ResourceLoader.exists(resource) else null
	_kit_textures[key] = texture
	return texture


func _kit_color(value: Variant) -> Color:
	# 着色器直接乘色调，这里先转线性，与 Art Bible 的 sRGB 色号保持一致观感。
	var text := String(value) if value != null else "ffffff"
	return Color("#" + text.trim_prefix("#")).srgb_to_linear()


func _kit_surface(def: Dictionary, key: String, inlay: Dictionary = {}) -> ShaderMaterial:
	if def.is_empty() or not def.has("tex"):
		return null
	var tex_id := String(def["tex"])
	var diffuse := _kit_texture(tex_id, "diffuse")
	var normal := _kit_texture(tex_id, "normal")
	var arm := _kit_texture(tex_id, "arm")
	if diffuse == null or normal == null or arm == null:
		return null
	var material := ShaderMaterial.new()
	material.resource_name = key
	material.shader = KIT_SURFACE_SHADER
	material.set_shader_parameter("albedo_tex", diffuse)
	material.set_shader_parameter("normal_tex", normal)
	material.set_shader_parameter("arm_tex", arm)
	material.set_shader_parameter("tint", _kit_color(def.get("tint")))
	material.set_shader_parameter("brightness", float(def.get("brightness", 1.0)))
	material.set_shader_parameter("saturation", float(def.get("saturation", 1.0)))
	material.set_shader_parameter("contrast", float(def.get("contrast", 1.0)))
	material.set_shader_parameter("tile_m", float(def.get("tile", 4.0)))
	material.set_shader_parameter("normal_strength", float(def.get("normal", 0.7)))
	material.set_shader_parameter("projection", int(def.get("projection", 0)))
	material.set_shader_parameter("macro_strength", float(def.get("macro", 0.12)))
	material.set_shader_parameter("roughness_scale", float(def.get("roughness_scale", 1.0)))
	material.set_shader_parameter("roughness_min", float(def.get("roughness_min", 0.58)))
	material.set_shader_parameter("ao_strength", float(def.get("ao", 1.0)))
	material.set_shader_parameter("metallic_scale", float(def.get("metallic", 0.0)))
	material.set_shader_parameter("cutout_strength", 0.0)
	if not inlay.is_empty() and int(inlay.get("mode", 0)) > 0:
		var center: Array = inlay.get("center", [0.0, 0.0])
		material.set_shader_parameter("inlay_mode", int(inlay.get("mode", 0)))
		material.set_shader_parameter("inlay_center", Vector2(float(center[0]), float(center[1])))
		material.set_shader_parameter("inlay_color", _kit_color(inlay.get("color")))
		material.set_shader_parameter("inlay_opacity", float(inlay.get("opacity", 0.8)))
		material.set_shader_parameter("inlay_emit", float(inlay.get("emit", 0.0)))
	return material


func _kit_ground_material(def: Dictionary) -> ShaderMaterial:
	if def.is_empty():
		return null
	var resolved := {}
	for layer_name in ["earth", "road", "paving"]:
		var layer: Dictionary = def.get(layer_name, {})
		if layer.is_empty() or not layer.has("tex"):
			return null
		var tex_id := String(layer["tex"])
		var diffuse := _kit_texture(tex_id, "diffuse")
		var normal := _kit_texture(tex_id, "normal")
		var arm := _kit_texture(tex_id, "arm")
		if diffuse == null or normal == null or arm == null:
			return null
		resolved[layer_name] = [diffuse, normal, arm]
	var material := ShaderMaterial.new()
	material.resource_name = "Ground"
	material.shader = preload("res://combat/evernight.gdshader") if _map_slug() == "embermoon_city" else KIT_GROUND_SHADER
	if style.get("biome") == "crypt":
		material.set_shader_parameter("lantern_gain", 2.35)
	elif style.get("biome") == "chasm":
		material.set_shader_parameter("lantern_gain", 2.0)
		material.set_shader_parameter("lantern_color", Vector3(1.0, 0.72, 0.38))
	elif style.get("biome") == "eclipse":
		material.set_shader_parameter("lantern_gain", 2.1)
		material.set_shader_parameter("lantern_color", Vector3(1.0, 0.74, 0.40))
	elif style.get("biome") == "frost":
		material.set_shader_parameter("lantern_gain", 2.15)
		material.set_shader_parameter("lantern_color", Vector3(0.95, 0.73, 0.46))
	elif style.get("biome") == "forge":
		material.set_shader_parameter("lantern_gain", 2.35)
		material.set_shader_parameter("lantern_color", Vector3(1.0, 0.56, 0.28))
	for layer_name: String in resolved:
		var layer: Dictionary = def[layer_name]
		var sets: Array = resolved[layer_name]
		material.set_shader_parameter(layer_name + "_albedo", sets[0])
		material.set_shader_parameter(layer_name + "_normal", sets[1])
		material.set_shader_parameter(layer_name + "_arm", sets[2])
		material.set_shader_parameter(layer_name + "_tint", _kit_color(layer.get("tint")))
		material.set_shader_parameter(layer_name + "_brightness", float(layer.get("brightness", 1.0)))
		material.set_shader_parameter(layer_name + "_tile", float(layer.get("tile", 5.0)))
		material.set_shader_parameter(layer_name + "_normal_strength", float(layer.get("normal", 0.8)))
		material.set_shader_parameter(layer_name + "_saturation", float(layer.get("saturation", 0.85)))
		material.set_shader_parameter(layer_name + "_contrast", float(layer.get("contrast", 1.0)))
	material.set_shader_parameter("macro_strength", float(def.get("macro", 0.12)))
	material.set_shader_parameter("roughness_min", float(def.get("roughness_min", 0.6)))
	var grade: Dictionary = REALM_GRADE.get(_map_slug(), {})
	if not grade.is_empty():
		var grade_tint := Color("#" + String(grade.get("tint", "ffffff"))).srgb_to_linear()
		for layer_name in ["earth", "road", "paving"]:
			var layer: Dictionary = def[layer_name]
			var tinted: Color = _kit_color(layer.get("tint")) * grade_tint
			material.set_shader_parameter(layer_name + "_tint", tinted)
			material.set_shader_parameter(layer_name + "_brightness",
				float(layer.get("brightness", 1.0)) * float(grade.get("ground", 1.0)))
		var lantern: Array = grade.get("lantern", [1.0, 0.39, 0.075])
		material.set_shader_parameter("lantern_color",
			Vector3(float(lantern[0]), float(lantern[1]), float(lantern[2])))
		material.set_shader_parameter("lantern_gain", float(grade.get("lantern_gain", 2.0)))
	return material


func _kit_material(key: String) -> Material:
	if _kit_materials.has(key):
		return _kit_materials[key]
	var theme := _kit_theme()
	if theme.is_empty():
		return null
	var surfaces: Dictionary = theme.get("surfaces", {})
	var material: Material = null
	if key == "Ground":
		material = _kit_ground_material(surfaces.get("ground", {}))
	else:
		var def: Dictionary = {}
		match key:
			"Paving":
				def = surfaces.get("paving", {})
			"Road":
				def = surfaces.get("road", {})
			"Brass":
				if style.get("biome") in ["crypt", "chasm", "eclipse", "forge", "frost"]:
					# The brass follows the same joints as the underlying flagstones.
					def = surfaces.ground.paving.duplicate()
					def.merge({"tint": palette.brass, "brightness": 4.3, "saturation": 0.06,
						"contrast": 0.68, "projection": 1, "roughness_scale": 0.62,
						"roughness_min": 0.37}, true)
			"Stone":
				def = surfaces.get("stone", {})
			"StoneLight":
				def = surfaces.get("stone_light", {})
			"DarkStone":
				def = surfaces.get("dark_stone", {})
			"DeepStone":
				def = surfaces.get("deep_stone", {})
			"Rock":
				def = surfaces.get("rock", {})
			"RockLight":
				def = (surfaces.get("rock", {}) as Dictionary).duplicate()
				def["brightness"] = float(def.get("brightness", 1.0)) * 1.2
			"Wood":
				def = surfaces.get("wood", {})
			"Roof":
				def = surfaces.get("roof", {})
			"Bark", "Root":
				def = surfaces.get("bark", {})
		if not def.is_empty():
			var inlay: Dictionary = theme.get("inlay", {}) if key in ["Paving", "Road"] else {}
			var kit := _kit_surface(def, key, inlay)
			if kit != null:
				if key != "Paving" and key != "Road" and not key in NON_CUTAWAY_KEYS:
					_cutaway_materials.append(kit)
				material = kit
	if material != null:
		_kit_materials[key] = material
	return material


func _map_material(key: String) -> Material:
	if _map_materials.has(key):
		return _map_materials[key]
	var kit_material := _kit_material(key)
	if kit_material != null:
		_map_materials[key] = kit_material
		return kit_material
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
		# Tall palette geometry (stone, timber, rock, trees, ice, crystal)
		# casts the local dither cutaway around the hero sight line.
		var occluder := ShaderMaterial.new()
		occluder.resource_name = key
		occluder.shader = CUTAWAY_SHADER
		occluder.set_shader_parameter("tint", _palette_color(key))
		occluder.set_shader_parameter("roughness", 0.32 if key == "Crystal" else 0.86)
		_cutaway_materials.append(occluder)
		_map_materials[key] = occluder
		return occluder
	var painted := StandardMaterial3D.new()
	painted.resource_name = key
	painted.albedo_color = _palette_color(key)
	painted.roughness = 0.86
	if key in ["Cloth", "WarnGround", "Soil", "Water", "Lava", "Rune", "Mist"]:
		painted.cull_mode = BaseMaterial3D.CULL_DISABLED
	if key in ["Brass", "Crystal"]:
		painted.metallic = 0.3 if key == "Brass" else 0.15
		painted.roughness = 0.45 if key == "Brass" else 0.32
	if key in ["Flame", "Ember", "Rune", "Star"]:
		painted.emission_enabled = true
		painted.emission = painted.albedo_color
		painted.emission_energy_multiplier = {
			"Flame": 0.95, "Ember": 0.5, "Rune": 0.45, "Star": 0.6,
		}.get(key, 0.5)
		painted.roughness = 0.3
		painted.cull_mode = BaseMaterial3D.CULL_DISABLED
	_map_materials[key] = painted
	return painted


func _prepare_map_scene(node: Node) -> void:
	for child in node.find_children("*", "MeshInstance3D", true, false):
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


func _lighting_color(key: String, fallback: String) -> Color:
	var value := String(_lighting.get(key, fallback))
	if value.begins_with("#"):
		return Color(value)
	return Color("#" + value)


func _make_lighting() -> void:
	var environment_node := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = _lighting_color("background", "1d2a2d")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = _lighting_color("ambient_color", "dce8ef")
	environment.ambient_light_energy = float(_lighting.get("ambient_energy", 0.42))
	if _lighting.has("env_saturation") or _lighting.has("env_contrast"):
		environment.adjustment_enabled = true
		environment.adjustment_saturation = float(_lighting.get("env_saturation", 1.0))
		environment.adjustment_contrast = float(_lighting.get("env_contrast", 1.0))
	environment_node.environment = environment
	add_child(environment_node)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-49, -38, 0)
	sun.light_energy = float(_lighting.get("sun_energy", 0.68))
	sun.light_color = _lighting_color("sun_color", "ffe4c4")
	sun.shadow_enabled = not low
	sun.shadow_bias = 0.13
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_max_distance = 70.0
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-28, 150, 0)
	fill.light_energy = float(_lighting.get("fill_energy", 0.16))
	fill.light_color = _lighting_color("fill_color", "cfe0f0")
	fill.shadow_enabled = false
	add_child(fill)


func _make_shadow_material() -> StandardMaterial3D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	gradient.colors = PackedColorArray([Color("#1d190e88"), Color("#1d190e69"), Color("#1d190e00")])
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


func _instance_asset(asset_id: String) -> Node3D:
	if not entries.has(asset_id):
		return null
	var entry: Dictionary = entries[asset_id]
	var scene := load(String(entry["model"])) as PackedScene
	if scene == null:
		return null
	var node := scene.instantiate() as Node3D
	ACTOR.prepare_asset_materials(node, _asset_materials, low)
	return node


func _build_world() -> void:
	_make_lighting()
	_shadow_material = _make_shadow_material()
	var scene_path := String(map_record.get("scene", ""))
	if not scene_path.is_empty() and ResourceLoader.exists(scene_path):
		var packed := load(scene_path) as PackedScene
		if packed != null:
			map_root = packed.instantiate() as Node3D
			add_child(map_root)
			_prepare_map_scene(map_root)
	# The formal gate asset carries the authored half-ring and banners.
	var gate: Node3D = _instance_asset("asset.waygate_arch") if _has_gate else null
	if gate != null:
		gate.position = Vector3(_gate_position.x, 0.0, _gate_position.y)
		gate.rotation_degrees = Vector3(0, _gate_yaw_deg, 0)
		add_child(gate)
		gate_node = gate
		for child in gate.find_children("*", "MeshInstance3D", true, false):
			var instance := child as MeshInstance3D
			for slot in instance.mesh.get_surface_count():
				var source := instance.get_surface_override_material(slot) as StandardMaterial3D
				if source == null:
					continue
				var copy := source.duplicate() as StandardMaterial3D
				copy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				instance.set_surface_override_material(slot, copy)
				gate_materials.append(copy)
	# Map scene renders both LODs; environment asset LODs follow quality above.
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.far = 160.0
	camera.current = true
	add_child(camera)
	camera_rig = CAMERA_RIG.new()
	camera_rig.configure(camera, layout.get("camera", {}), _map_bounds(), _viewport_size())
	var spawn := _find_anchor("spawn")
	camera_rig.snap(Vector3(float(spawn[0]), 0.0, float(spawn[1])), _viewport_size())
	_azimuth = camera_rig.azimuth_rad
	_apply_camera()
	_safe_polygon = layout.get("safe_zone", {}).get("polygon_xz", [])
	_spawn_npc_nodes()


func _spawn_npc_nodes() -> void:
	for id: String in _npc_nodes:
		var existing: Node3D = _npc_nodes[id].get("actor")
		if existing != null and is_instance_valid(existing):
			existing.queue_free()
	_npc_nodes.clear()
	for id: String in _npc_defs:
		var definition: Dictionary = _npc_defs[id]
		var asset := String(definition.get("asset", "asset.waywatcher"))
		if not entries.has(asset):
			continue
		var actor := ACTOR.new()
		if not actor.build(entries, asset, low, _asset_materials,
				_shadow_material if low else null, Vector2(0.96, 0.82)):
			actor.queue_free()
			continue
		for fit in entries[asset].get("attachments", []):
			if bool(fit.get("default", false)):
				actor.attach_weapon(entries, String(fit.get("asset", "")), fit, low, _asset_materials)
				break
		var point: Array = definition.get("position_xz", [0.0, 0.0])
		actor.name = "Npc_" + id
		actor.position = Vector3(float(point[0]), 0.0, float(point[1]))
		var facing: Array = definition.get("facing_xz", [1.0, 0.0])
		actor.snap_facing(Vector2(float(facing[0]), float(facing[1])))
		add_child(actor)
		actor.play_loop("idle")
		_npc_nodes[id] = {"actor": actor, "definition": definition, "height_m": actor.height_m}


func _spawn_portal_nodes() -> void:
	for id: String in _portal_nodes:
		var existing: Node3D = _portal_nodes[id]
		if existing != null and is_instance_valid(existing):
			existing.queue_free()
	_portal_nodes.clear()
	_portal_rings.clear()
	for id: String in _portal_defs:
		if _map_slug() == "embermoon_city" and id != "portal.city_to_wild":
			continue # Evernight's five dungeon portals are built into the terrain.
		var definition: Dictionary = _portal_defs[id]
		var point: Array = definition.get("position_xz", [0.0, 0.0])
		var radius := maxf(1.0, float(definition.get("radius_m", 2.4)))
		var root := Node3D.new()
		root.name = "Portal_" + id
		root.position = Vector3(float(point[0]), 0.0, float(point[1]))
		add_child(root)
		var quad := QuadMesh.new()
		quad.size = Vector2(2.0, 2.0)
		for layer in 2:
			var material := ShaderMaterial.new()
			material.shader = RING_SHADER
			material.set_shader_parameter("tint", Color("#f3b56b") if layer == 0 else Color("#ffe1a8"))
			material.set_shader_parameter("radius", 0.86 if layer == 0 else 0.62)
			material.set_shader_parameter("width", 0.032 if layer == 0 else 0.022)
			material.set_shader_parameter("pulse", 0.0)
			material.set_shader_parameter("fill", 0.12 if layer == 0 else 0.04)
			material.set_shader_parameter("opacity", 0.82 if layer == 0 else 0.68)
			var ring := MeshInstance3D.new()
			ring.mesh = quad
			ring.material_override = material
			ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ring.position = Vector3(0.0, 0.072 + layer * 0.004, 0.0)
			ring.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
			var ring_scale := radius / 0.86 * (0.98 if layer == 0 else 0.72)
			ring.scale = Vector3(ring_scale, ring_scale, ring_scale)
			root.add_child(ring)
			_portal_rings.append({"mat": material, "phase": float(_portal_rings.size()) * 0.41})
		if entries.has("asset.feedback_pickup"):
			var beam := _instance_asset("asset.feedback_pickup")
			if beam != null:
				beam.position = Vector3(0.0, 0.02, 0.0)
				beam.scale = Vector3.ONE * 1.8
				root.add_child(beam)
		for child in root.find_children("*", "MeshInstance3D", true, false):
			(child as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_portal_nodes[id] = root


func _spawn_waypoint_nodes() -> void:
	for entry in _waypoint_nodes:
		var existing: Node3D = entry.get("node")
		if existing != null and is_instance_valid(existing):
			existing.queue_free()
	_waypoint_nodes.clear()
	if map_data == null or not map_data.available():
		return
	for wp: Dictionary in map_data.waypoints:
		if String(wp.get("map", "")) != map_id:
			continue
		var pos: Array = wp.get("position_xz", [0.0, 0.0])
		var radius := clampf(float(wp.get("radius_m", 2.0)), 1.2, 3.2)
		var root := Node3D.new()
		root.name = "Waypoint_" + String(wp.get("id", ""))
		root.position = Vector3(float(pos[0]), 0.0, float(pos[1]))
		add_child(root)
		var quad := QuadMesh.new()
		quad.size = Vector2(2.0, 2.0)
		var mats: Array = []
		for layer in 2:
			var material := ShaderMaterial.new()
			material.shader = RING_SHADER
			material.set_shader_parameter("tint", Color("#7fd4b4") if layer == 0 else Color("#f3e3bd"))
			material.set_shader_parameter("radius", 0.86 if layer == 0 else 0.58)
			material.set_shader_parameter("width", 0.026 if layer == 0 else 0.014)
			material.set_shader_parameter("pulse", 0.0)
			material.set_shader_parameter("fill", 0.10 if layer == 0 else 0.03)
			material.set_shader_parameter("opacity", 0.75 if layer == 0 else 0.58)
			var ring := MeshInstance3D.new()
			ring.mesh = quad
			ring.material_override = material
			ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ring.position = Vector3(0.0, 0.07 + layer * 0.004, 0.0)
			ring.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
			var ring_scale := radius / 0.86 * (0.96 if layer == 0 else 0.68)
			ring.scale = Vector3(ring_scale, ring_scale, ring_scale)
			root.add_child(ring)
			mats.append(material)
		_waypoint_nodes.append({
			"node": root, "mats": mats, "waypoint_id": String(wp.get("id", "")),
			"phase": float(_waypoint_nodes.size()) * 0.37,
		})


func _animate_waypoints() -> void:
	var unlocked_ids: Array = []
	if connection != null:
		var raw: Variant = connection.get("waypoints")
		if raw is Array:
			unlocked_ids = raw
	for entry in _waypoint_nodes:
		var wp_id := String(entry.get("waypoint_id", ""))
		var unlocked := unlocked_ids.has(wp_id)
		var phase := float(entry.get("phase", 0.0))
		var mats: Array = entry.get("mats", [])
		for index in mats.size():
			var material: ShaderMaterial = mats[index]
			var tint := (Color("#7fd4b4") if index == 0 else Color("#f3e3bd")) if unlocked else (
				Color("#7a7468") if index == 0 else Color("#a39a88"))
			material.set_shader_parameter("tint", tint)
			material.set_shader_parameter("pulse", fmod(_elapsed * (0.42 if unlocked else 0.16) + phase, 1.0))
			material.set_shader_parameter("opacity",
				(0.74 if unlocked else 0.4) + (0.16 if unlocked else 0.06) * sin(_elapsed * (2.6 if unlocked else 1.2) + phase))


func _animate_portals() -> void:
	for entry in _portal_rings:
		var material: ShaderMaterial = entry["mat"]
		var phase := float(entry["phase"])
		material.set_shader_parameter("pulse", fmod(_elapsed * 0.42 + phase, 1.0))
		material.set_shader_parameter("opacity", 0.72 + 0.18 * sin(_elapsed * 2.6 + phase))


func _apply_camera() -> void:
	if camera_rig != null:
		camera_rig.apply_now()


func camera_snapshot() -> Dictionary:
	if camera_rig == null:
		return {}
	return camera_rig.state()


func set_camera_preset(pitch_deg := -1.0, follow_span_m := -1.0, crowded_span_m := -1.0,
		azimuth_deg := -1.0) -> void:
	if camera_rig == null:
		return
	camera_rig.set_debug_view(pitch_deg, follow_span_m, crowded_span_m, azimuth_deg)
	_azimuth = camera_rig.azimuth_rad
	var focus := _actor_world(self_id)
	camera_rig.snap(Vector3(focus.x, 0.0, focus.z), _viewport_size())


func clear_camera_preset() -> void:
	if camera_rig == null:
		return
	camera_rig.clear_debug_view()
	_azimuth = camera_rig.azimuth_rad
	var focus := _actor_world(self_id)
	camera_rig.snap(Vector3(focus.x, 0.0, focus.z), _viewport_size())


func zoom_camera(factor: float) -> void:
	if camera_rig != null:
		camera_rig.zoom_by(factor)


func reset_camera_zoom() -> void:
	if camera_rig != null:
		camera_rig.reset_zoom()


func _on_zoom_requested(factor: float) -> void:
	if camera_rig == null:
		return
	if factor <= 0.0:
		camera_rig.reset_zoom()
	else:
		camera_rig.zoom_by(factor)
	if hud != null:
		hud.queue_redraw()


func _build_fx() -> void:
	_spark_mesh = BoxMesh.new()
	_spark_mesh.size = Vector3(0.022, 0.20, 0.026)
	_spark_material = StandardMaterial3D.new()
	_spark_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_material.albedo_color = Color("#ffd57a")
	_spark_multimesh = MultiMesh.new()
	_spark_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_spark_multimesh.mesh = _spark_mesh
	_spark_multimesh.instance_count = SPARK_POOL
	_spark_multimesh.visible_instance_count = 0
	var spark_node := MultiMeshInstance3D.new()
	spark_node.multimesh = _spark_multimesh
	spark_node.material_override = _spark_material
	spark_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spark_node.custom_aabb = AABB(Vector3(-120, -10, -120), Vector3(240, 40, 240))
	add_child(spark_node)
	for index in SPARK_POOL:
		_sparks.append({
			"active": false, "position": Vector3.ZERO, "rotation": Vector3.ZERO,
			"velocity": Vector3.ZERO, "age": 1.0, "life": 0.2, "scale": 0.0,
		})
	_slash_mesh = QuadMesh.new()
	_slash_mesh.size = Vector2(2.0, 2.0)
	_ring_mesh = QuadMesh.new()
	_ring_mesh.size = Vector2(2.0, 2.0)
	_skill_fx_mesh = QuadMesh.new()
	_skill_fx_mesh.size = Vector2(2.0, 2.0)
	_impact_mesh = QuadMesh.new()
	_impact_mesh.size = Vector2(2.0, 2.0)


func _build_audio_and_hud() -> void:
	audio = AUDIO.new()
	audio.name = "CombatAudio"
	add_child(audio)
	if not layout.is_empty():
		audio.configure_surfaces(layout)
	_layer = CanvasLayer.new()
	_layer.layer = 10
	add_child(_layer)
	hud = HUD.new()
	hud.name = "CombatHud"
	hud.reduced_effects = low
	_layer.add_child(hud)
	var map_label := String(map_record.get("display_name", "灰烬古道")).split("·")
	var radar_name := map_label[0].strip_edges()
	if style.get("biome") in ["crypt", "chasm", "eclipse", "forge", "frost"] and map_label.size() > 1:
		radar_name = map_label[1].strip_edges()
	hud.configure(layout, radar_name, _load_minimap(), camera)
	hud.configure_growth(growth_def)
	hud.configure_assets(entries)
	hud.configure_skills(combat_def)
	hud.configure_character(character_def)
	hud.configure_quests(quests, npcs)
	if not all_character_quests.is_empty():
		hud.configure_quest_labels(all_character_quests)
	hud.configure_portals(portals)
	hud.configure_map(map_data)
	hud.set_self_name(str(connection.player_names.get(self_id, "守夜人")))
	hud.ui_audio = audio
	hud.select_range_m = float(combat_def.get("player", {}).get("target_select_range_m", 7.5))
	hud.change_server_available = OS.has_feature("mobile")
	hud.change_server_requested.connect(func() -> void: change_server_requested.emit())
	hud.target_requested.connect(_on_target_requested)
	hud.pickup_requested.connect(_on_pickup_requested)
	hud.equip_requested.connect(_on_equip_requested)
	hud.equip_slot_requested.connect(_on_equip_slot_requested)
	hud.unequip_requested.connect(_on_unequip_requested)
	hud.discard_requested.connect(_on_discard_requested)
	hud.use_requested.connect(_on_use_requested)
	hud.lock_requested.connect(_on_lock_requested)
	hud.split_requested.connect(_on_split_requested)
	hud.sort_requested.connect(_on_sort_requested)
	hud.salvage_requested.connect(_on_salvage_requested)
	hud.auto_salvage_requested.connect(_on_auto_salvage_requested)
	hud.expand_requested.connect(_on_expand_requested)
	hud.exchange_requested.connect(_on_exchange_requested)
	hud.hunt_target_requested.connect(func(target_id: String) -> void:
		if connection != null and connection.has_method("request_hunt_target"):
			connection.request_hunt_target(target_id))
	hud.enhance_requested.connect(_on_enhance_requested)
	hud.seen_requested.connect(_on_seen_requested)
	hud.skill_requested.connect(_on_skill_requested)
	hud.moonlight_requested.connect(_on_moonlight_requested)
	hud.auto_requested.connect(_on_auto_requested)
	hud.interact_requested.connect(_on_interact_requested)
	hud.duel_requested.connect(_on_duel_requested)
	hud.learn_skill_requested.connect(_on_learn_skill_requested)
	hud.upgrade_skill_requested.connect(_on_upgrade_skill_requested)
	hud.assign_skill_requested.connect(_on_assign_skill_requested)
	hud.assign_consumable_requested.connect(_on_assign_consumable_requested)
	hud.select_title_requested.connect(_on_select_title_requested)
	hud.learn_talent_requested.connect(_on_learn_talent_requested)
	hud.reset_talent_requested.connect(_on_reset_talent_requested)
	hud.fashion_requested.connect(_on_fashion_requested)
	hud.fashion_show_requested.connect(_on_fashion_show_requested)
	hud.guild_requested.connect(_on_guild_requested)
	if connection.has_signal("social_received"):
		connection.social_received.connect(hud.receive_social)
		hud.social_requested.connect(connection.request_social)
	hud.pk_requested.connect(_on_pk_requested)
	hud.artifact_requested.connect(_on_artifact_requested)
	hud.navigate_requested.connect(_on_navigate_requested)
	hud.nav_cancel_requested.connect(_on_nav_cancel_requested)
	hud.travel_requested.connect(_on_travel_requested)
	hud.zoom_requested.connect(_on_zoom_requested)
	hud.zoom_step = camera_rig.zoom_step if camera_rig != null else 1.1
	hud.set_online(online, "正在连接世界…" if not online else "")


func _on_pickup_requested(drop_id: String) -> void:
	if not online or connection == null:
		return
	connection.request_pickup(drop_id)


func _on_equip_requested(item_id: String) -> void:
	if not online or connection == null:
		return
	connection.request_equip(item_id)


func _on_equip_slot_requested(item_id: String, slot: String) -> void:
	if not online or connection == null:
		return
	connection.request_equip(item_id, slot)


func _on_unequip_requested(item_id: String, slot: String) -> void:
	if not online or connection == null:
		return
	connection.request_unequip(item_id, slot)


func _on_discard_requested(item_id: String, count: int) -> void:
	if not online or connection == null:
		return
	connection.request_discard(item_id, count)


func _on_use_requested(item_id: String) -> void:
	if not online or connection == null:
		return
	connection.request_use(item_id)


func _on_lock_requested(item_id: String, locked: bool) -> void:
	if not online or connection == null:
		return
	connection.request_lock(item_id, locked)


func _on_split_requested(item_id: String, count: int) -> void:
	if not online or connection == null:
		return
	connection.request_split(item_id, count)


func _on_sort_requested() -> void:
	if not online or connection == null:
		return
	connection.request_sort()


func _on_salvage_requested(item_ids: Array, include_perfect: bool) -> void:
	if not online or connection == null:
		return
	connection.request_salvage(item_ids, include_perfect)


func _on_auto_salvage_requested(enabled: bool, rarities: Array, slots: Array) -> void:
	if not online or connection == null:
		return
	connection.request_auto_salvage(enabled, rarities, slots)


func _on_expand_requested() -> void:
	if not online or connection == null:
		return
	connection.request_expand()


func _on_exchange_requested(item_id: String) -> void:
	if online and connection != null:
		connection.request_exchange(item_id)


func _on_enhance_requested(item_id: String) -> void:
	if not online or connection == null:
		return
	connection.request_enhance(item_id)


func _on_seen_requested(item_id: String) -> void:
	if not online or connection == null:
		return
	connection.request_seen(item_id)


func _on_skill_requested(skill_id: String) -> void:
	if not online or connection == null:
		return
	connection.request_skill(skill_id)


func _on_moonlight_requested() -> void:
	if not online or connection == null:
		return
	connection.request_moonlight()


func _on_auto_requested(enabled: bool) -> void:
	if not online or connection == null:
		return
	connection.request_auto(enabled)


func _on_interact_requested(target_id: String) -> void:
	if not online or connection == null:
		return
	if _portal_defs.has(target_id):
		connection.request_portal(target_id)
		return
	connection.request_interact(target_id)


func _on_duel_requested(target_id: String) -> void:
	if not online or connection == null:
		return
	connection.request_duel(target_id)


func _on_learn_skill_requested(skill_id: String) -> void:
	if online and connection != null:
		connection.request_learn_skill(skill_id)


func _on_upgrade_skill_requested(skill_id: String) -> void:
	if online and connection != null:
		connection.request_upgrade_skill(skill_id)


func _on_assign_skill_requested(slot: String, skill_id: String) -> void:
	if online and connection != null:
		connection.request_assign_skill(slot, skill_id)


func _on_assign_consumable_requested(slot: String, item_id: String) -> void:
	if online and connection != null:
		connection.request_assign_consumable(slot, item_id)


func _on_select_title_requested(title_id: String) -> void:
	if online and connection != null:
		connection.request_select_title(title_id)


func _on_learn_talent_requested(talent_id: String) -> void:
	if online and connection != null:
		connection.request_learn_talent(talent_id)


func _on_reset_talent_requested() -> void:
	if online and connection != null:
		connection.request_reset_talent()


func _on_fashion_requested(slot: String, item_id: String) -> void:
	if online and connection != null:
		connection.request_fashion(slot, item_id)


func _on_fashion_show_requested(enabled: bool) -> void:
	if online and connection != null:
		connection.request_fashion_show(enabled)


func _on_guild_requested(guild_id: String) -> void:
	if online and connection != null:
		connection.request_guild(guild_id)


func _on_pk_requested(enabled: bool) -> void:
	if online and connection != null:
		connection.request_pk(enabled)


func _on_artifact_requested(artifact_id: String) -> void:
	if online and connection != null:
		connection.request_artifact(artifact_id)


func _on_navigate_requested(target_map: String, x: float, z: float) -> void:
	if not online or connection == null:
		return
	var goal_map := target_map if not target_map.is_empty() else map_id
	var request_map := target_map if not target_map.is_empty() and target_map != map_id else ""
	if not connection.request_navigate(request_map, x, z):
		_character_notice("无法发起寻路", Color("#ffb45c"))
		return
	if goal_map == map_id:
		# request_navigate resolves an empty target map to the current instance.
		pass


func _on_nav_cancel_requested() -> void:
	if online and connection != null:
		connection.request_nav_cancel()


func _on_travel_requested(mode: String, waypoint_id: String) -> void:
	if not online or connection == null:
		return
	if not connection.request_travel(mode, waypoint_id):
		_character_notice("传送请求无效", Color("#ffb45c"))


func _handle_transfer_arrival() -> void:
	if connection == null or not connection.has_method("take_transfer_notice"):
		return
	if not connection.take_transfer_arrival():
		return
	var notice: Dictionary = connection.take_transfer_notice()
	var mode := String(notice.get("mode", ""))
	var waypoint_id := String(notice.get("waypoint", ""))
	if not notice.is_empty():
		connection.clear_pending_travel()
	elif connection.has_method("take_pending_travel"):
		# The transfer notice frame can be lost with the closing socket; fall
		# back to the locally requested travel mode for cost feedback.
		var pending: Dictionary = connection.take_pending_travel()
		mode = String(pending.get("mode", ""))
		waypoint_id = String(pending.get("waypoint_id", ""))
	var place := map_id
	if map_data != null and map_data.available():
		place = map_data.map_name(map_id)
	if mode == "waypoint" or mode == "town":
		var detail := "定点传送" if mode == "waypoint" else "回城"
		if mode == "waypoint" and map_data != null and map_data.available():
			var waypoint: Dictionary = map_data.waypoint(waypoint_id)
			if not waypoint.is_empty() and not String(waypoint.get("display_name", "")).is_empty():
				detail += " · " + String(waypoint.get("display_name", ""))
		hud.add_banner("传送 · " + detail, Color("#8ee6d1"), 1.9)
		audio.play("travel_cast", -2.0)
	hud.add_banner("抵达 · " + place, Color("#8ee6d1"), 1.8)
	var self_display := _actor_world(self_id)
	if self_display != Vector3.INF:
		hud.add_float(self_display + Vector3.UP * 2.25, "抵达 · " + place, Color("#8ee6d1"))
	audio.play("travel_arrive", -2.0)


func _town_bind_safe() -> String:
	if connection == null:
		return ""
	return String(connection.town_bind)


func _resume_pending_nav() -> void:
	if not online or connection == null or connection.nav_goal.is_empty():
		return
	var goal: Dictionary = connection.nav_goal
	var goal_map := String(goal.get("target_map", ""))
	var gx := float(goal.get("x", 0.0))
	var gz := float(goal.get("z", 0.0))
	if goal_map.is_empty():
		connection.clear_nav_goal()
		return
	if goal_map == map_id:
		var self_display := _actor_world(self_id)
		if self_display != Vector3.INF and Vector2(self_display.x - gx, self_display.z - gz).length() <= 0.45:
			connection.clear_nav_goal()
			return
		if not connection.self_nav.is_empty():
			return
		connection.request_navigate("", gx, gz)
	else:
		if not connection.self_nav.is_empty():
			return
		connection.request_navigate(goal_map, gx, gz)


func _character_skill(skill_id: String) -> Dictionary:
	var raw_map: Variant = character_def.get("skills", {})
	if raw_map is Dictionary and (raw_map as Dictionary).get(skill_id) is Dictionary:
		return (raw_map as Dictionary)[skill_id]
	return {}


func _character_title_name(title_id: String) -> String:
	if title_id.is_empty():
		return ""
	var raw: Variant = character_def.get("titles", [])
	if raw is Array:
		for entry in raw:
			if entry is Dictionary and String((entry as Dictionary).get("id", "")) == title_id:
				return String((entry as Dictionary).get("display_name", title_id))
	if raw is Dictionary and (raw as Dictionary).get(title_id) is Dictionary:
		return String(((raw as Dictionary)[title_id] as Dictionary).get("display_name", title_id))
	return title_id


func _character_talent_name(talent_id: String) -> String:
	var talents: Variant = character_def.get("talents", {})
	if talents is Dictionary:
		var nodes: Variant = (talents as Dictionary).get("nodes", [])
		if nodes is Array:
			for entry in nodes:
				if entry is Dictionary and String((entry as Dictionary).get("id", "")) == talent_id:
					return String((entry as Dictionary).get("display_name", talent_id))
		elif nodes is Dictionary and (nodes as Dictionary).get(talent_id) is Dictionary:
			return String(((nodes as Dictionary)[talent_id] as Dictionary).get("display_name", talent_id))
	return talent_id


func _character_guild_name(guild_id: String) -> String:
	var raw: Variant = character_def.get("guilds", {})
	if raw is Dictionary and (raw as Dictionary).get(guild_id) is Dictionary:
		return String(((raw as Dictionary)[guild_id] as Dictionary).get("display_name", guild_id))
	return guild_id


func _character_artifact_name(artifact_id: String) -> String:
	var raw: Variant = character_def.get("artifacts", {})
	if raw is Dictionary and (raw as Dictionary).get(artifact_id) is Dictionary:
		return String(((raw as Dictionary)[artifact_id] as Dictionary).get("display_name", artifact_id))
	return artifact_id


func _character_notice(text: String, tint: Color, banner := false) -> void:
	if hud == null or text.is_empty():
		return
	if hud.map_open():
		hud.notify_map(text, tint)
	elif hud.bag_open():
		hud.notify_bag(text, tint)
	elif banner:
		hud.add_banner(text, tint, 2.0)
	else:
		var display := _actor_world(self_id)
		hud.add_float(display + Vector3.UP * 2.25, text, tint, true)


func _on_buff_event(source: String, target: String, event: Dictionary) -> void:
	var buff_id := String(event.get("buff", ""))
	var reason := String(event.get("reason", ""))
	if reason == "consumed":
		# The fire-blade detonation is rendered by skill_proc(reason=fire_blade).
		return
	var buffs: Variant = character_def.get("buffs", {})
	var definition: Dictionary = {}
	if buffs is Dictionary and (buffs as Dictionary).get(buff_id) is Dictionary:
		definition = (buffs as Dictionary)[buff_id]
	var buff_name := String(definition.get("display_name", buff_id))
	var kind := String(definition.get("kind", "buff"))
	var accent := Color("#f06a55") if kind == "debuff" else Color("#8ee6d1")
	if target == self_id:
		var display := _actor_world(self_id)
		if reason == "expired" or reason == "cleared":
			if reason == "expired":
				hud.add_float(display + Vector3.UP * 2.25, "%s 结束" % buff_name, Color("#c8b79b"))
		else:
			var text := "%s · %s" % ["受到减益" if kind == "debuff" else "获得增益", buff_name]
			hud.add_float(display + Vector3.UP * 2.25, text, accent, kind != "debuff")
			if hud.bag_open():
				hud.notify_bag(text, accent)
			if buff_id == "buff.fire_blade":
				_spawn_skill_burst(display, SKILL_FX.BURST_FIRE, 1.1, 0.48, SKILL_FX.visual("skill.fire_sword"), 6)
				audio.play("warrior_fire_sword", -2.0)
			elif buff_id == "buff.iron_vow":
				_spawn_skill_burst(display, SKILL_FX.BURST_WARD, 1.35, 0.52, SKILL_FX.visual("skill.iron_vow"), 6)
				audio.play("warrior_iron_vow", -2.0)
	elif not target.is_empty() and monsters.has(target) and reason != "expired" and reason != "cleared":
		var display := _actor_world(target)
		var height := float(monsters[target]["actor"].height_m)
		hud.add_float(display + Vector3.UP * (height + 0.45), buff_name, accent)
		var debuff_visual := {"tint_a": accent, "tint_b": Color("#ffe0c8"), "accent": accent}
		_spawn_skill_burst(display, SKILL_FX.BURST_WARD, 0.9, 0.34, debuff_visual, 0)
	elif not target.is_empty() and players.has(target) and reason != "expired" and reason != "cleared":
		var display := _actor_world(target)
		hud.add_float(display + Vector3.UP * 2.1, buff_name, accent)


func _on_skill_learn_event(source: String, skill_id: String, level: int, upgrade: bool) -> void:
	if source != self_id:
		return
	var definition := _character_skill(skill_id)
	var skill_name := String(definition.get("display_name", skill_id))
	if upgrade:
		_character_notice("技能升级 · %s Lv.%d" % [skill_name, level], Color("#f3cd7c"))
		audio.play("enhance", -4.0)
	else:
		_character_notice("学会技能 · %s" % skill_name, Color("#f3cd7c"), true)
		audio.play("ready", -3.0)


func detach() -> void:
	set_process(false)
	if connection == null:
		return
	if connection.snapshot_received.is_connected(_on_snapshot):
		connection.snapshot_received.disconnect(_on_snapshot)
	if connection.bulletin_received.is_connected(_on_bulletin):
		connection.bulletin_received.disconnect(_on_bulletin)
	if connection.state_changed.is_connected(_on_connection_state):
		connection.state_changed.disconnect(_on_connection_state)


func _on_target_requested(target_id: String) -> void:
	if not online or connection == null:
		return
	connection.request_target(target_id)
	if not target_id.is_empty() and monsters.has(target_id):
		_focus_id = target_id
	elif target_id.is_empty():
		_focus_id = ""


func _load_minimap() -> Texture2D:
	var path := "res://generated/minimap_%s.png" % _map_slug()
	if not ResourceLoader.exists(path):
		if not ResourceLoader.exists(LEGACY_MINIMAP_PATH):
			return null
		path = LEGACY_MINIMAP_PATH
	return load(path) as Texture2D


func _on_connection_state() -> void:
	var state: int = connection.state
	if state == connection.State.ONLINE:
		online = true
		self_id = String(connection.self_id)
		_needs_resync = true
		_bulletin_resync = true
		hud.set_online(true)
		return
	online = false
	_needs_resync = false
	_bulletin_resync = false
	_clear_entities()
	connection.move_intent = Vector2.ZERO
	connection.attack_held = false
	audio.set_combat(false)
	match state:
		connection.State.RETRYING:
			hud.set_online(false, "正在恢复传送…" if bool(connection.transfer_pending) else "重新连接中…")
		connection.State.WAITING_TICKET:
			hud.set_online(false, "正在传送 · 切换地图…" if bool(connection.transfer_pending) else "正在验证账号…")
		connection.State.REJECTED:
			hud.set_online(false, "无法加入 · %s" % connection.rejection_code)
		connection.State.CONNECTING, connection.State.JOINING:
			hud.set_online(false, "正在传送 · 切换地图…" if bool(connection.transfer_pending) else "正在连接世界…")
		_:
			hud.set_online(false, "连接已断开")


func _on_snapshot() -> void:
	if not _configured or not online:
		return
	if _needs_resync:
		_needs_resync = false
		_last_event_seq = 0
		_apply_snapshot(true)
	else:
		_apply_snapshot(false)


func _apply_bulletin(first: bool) -> void:
	if hud == null or connection == null:
		return
	hud.set_bulletin(connection.bulletin, first)


func _on_bulletin() -> void:
	if not _configured or hud == null or connection == null or not online:
		return
	var initial := _bulletin_resync
	_bulletin_resync = false
	hud.set_bulletin(connection.bulletin, initial)


func _clear_entities() -> void:
	for entry in players.values():
		var actor: Node3D = entry["actor"]
		if is_instance_valid(actor):
			actor.queue_free()
	players.clear()
	for entry in monsters.values():
		var actor: Node3D = entry["actor"]
		if is_instance_valid(actor):
			actor.queue_free()
		var indicator: MeshInstance3D = entry["telegraph"]
		if is_instance_valid(indicator):
			indicator.queue_free()
		var ring_indicator: MeshInstance3D = entry.get("telegraph_ring")
		if ring_indicator != null and is_instance_valid(ring_indicator):
			ring_indicator.queue_free()
	monsters.clear()
	for ring in _rings:
		var ring_node: MeshInstance3D = ring["node"]
		if is_instance_valid(ring_node):
			ring_node.queue_free()
	_rings.clear()
	for rite in _relic_rites:
		if is_instance_valid(rite):
			rite.queue_free()
	_relic_rites.clear()
	_relic_burst_until = 0
	_loot_cue_until = 0
	_loot_cue_grade = 0
	_clear_skill_fx()
	_clear_feel_fx()
	_focus_id = ""
	_self_prev = {}
	_self_hp_prev = -1
	hud.clear_bulletin()
	hud.clear_transients()
	hud.set_self_state({}, 18, 60, Vector2.ZERO, Vector2(1, 0), false)
	hud.set_pickup_pending(false)
	hud.close_dialogue()
	var no_monsters: Array[Dictionary] = []
	var no_remotes: Array[Dictionary] = []
	var no_drops: Array[Dictionary] = []
	hud.set_entities(no_monsters, no_remotes)
	hud.set_drops(no_drops)
	hud.set_target({}, "")
	audio.reset_footsteps()


func _player_asset_for(body: String) -> String:
	if body == "female" and entries.has("asset.waywatcher_female"):
		return "asset.waywatcher_female"
	return "asset.waywatcher"


func _spawn_player_node(id: String, point: Vector2, body := "male") -> Dictionary:
	var asset_id := _player_asset_for(body)
	if not entries.has(asset_id):
		asset_id = "asset.waywatcher"
	var actor := ACTOR.new()
	if not actor.build(entries, asset_id, low, _asset_materials,
			_shadow_material if low else null, Vector2(0.96, 0.82)):
		actor.queue_free()
		return {}
	var template: Dictionary = entries.get(asset_id, {})
	var weapon := ""
	for fit in template.get("attachments", []):
		if bool(fit.get("default", false)):
			weapon = String(fit.get("asset", ""))
			break
	if not weapon.is_empty():
		for fit in template.get("attachments", []):
			if String(fit.get("asset", "")) == weapon:
				actor.attach_weapon(entries, weapon, fit, low, _asset_materials)
				break
	actor.name = "Player_" + id
	actor.position = Vector3(point.x, 0.0, point.y)
	var facing: Array = [0.98, 0.2]
	for anchor in layout.get("anchors", []):
		if String(anchor.get("role", "")) == "spawn" and anchor.has("facing_xz"):
			facing = anchor["facing_xz"]
			break
	actor.snap_facing(Vector2(float(facing[0]), float(facing[1])))
	add_child(actor)
	return {
		"actor": actor, "state": {}, "prev": {}, "target": point, "display": Vector3(point.x, 0.0, point.y),
		"facing": Vector2(float(facing[0]), float(facing[1])), "alive": true, "first": true, "prev_display": Vector3(point.x, 0.0, point.y),
		"weapon_asset": weapon, "asset_id": asset_id, "body": body,
	}


func _spawn_monster_node(id: String, state: Dictionary) -> Dictionary:
	var template := String(state.get("template", ""))
	var config: Dictionary = combat_def.get("monsters", {}).get(template, {})
	var asset_id := String(config.get("asset", ""))
	var actor := ACTOR.new()
	var footprint := Vector2(1.3, 1.9) if template == "monster.barkkin" else Vector2(1.3, 1.6)
	if not actor.build(entries, asset_id, low, _asset_materials,
			_shadow_material if low else null, footprint):
		actor.queue_free()
		return {}
	var point := Vector3(float(state.get("x", 0.0)), 0.0, float(state.get("z", 0.0)))
	actor.name = "Monster_" + id
	actor.position = point
	add_child(actor)
	if BOSS_PRESENTATION.FIGHTS.has(template) and actor.has_method("configure_boss"):
		actor.configure_boss(template, low)
	var quad := MeshInstance3D.new()
	quad.mesh = _make_plane_mesh()
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var telegraph_shader := ShaderMaterial.new()
	telegraph_shader.shader = TELEGRAPH_SHADER
	var telegraph_data: Dictionary = config.get("telegraph", {})
	telegraph_shader.set_shader_parameter("radius_m", float(telegraph_data.get("radius_m", 1.6)))
	telegraph_shader.set_shader_parameter("half_angle_rad", deg_to_rad(float(telegraph_data.get("half_angle_deg", 32.0))))
	quad.material_override = telegraph_shader
	quad.position = point + Vector3(0.0, 0.065, 0.0)
	quad.visible = false
	add_child(quad)
	var ring_quad := MeshInstance3D.new()
	ring_quad.mesh = _make_plane_mesh()
	ring_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ring_shader := ShaderMaterial.new()
	ring_shader.shader = RING_TELEGRAPH_SHADER
	ring_shader.set_shader_parameter("radius_m", float(telegraph_data.get("radius_m", 2.4)))
	ring_shader.set_shader_parameter("nova", 1.0 if telegraph_data.has("nova_every_attacks") else 0.0)
	ring_quad.material_override = ring_shader
	ring_quad.position = point + Vector3(0.0, 0.062, 0.0)
	ring_quad.visible = false
	add_child(ring_quad)
	return {
		"actor": actor, "telegraph": quad, "telegraph_mat": telegraph_shader,
		"telegraph_ring": ring_quad, "telegraph_ring_mat": ring_shader, "config": config,
		"template": template, "state": {}, "prev": {}, "target": Vector2(point.x, point.z),
		"display": point, "facing": Vector2.ZERO, "first": true, "prev_display": point,
		"telegraph_ticks": maxi(1, int(telegraph_data.get("ticks", 12))),
	}


func _make_plane_mesh() -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	return quad


# ---------------------------------------------------------------------------
# Warrior action feel: 3D weapon trails, hit-stop, impact flashes, afterimages
# and directional camera kicks. All geometry is built procedurally and driven
# only by confirmed server events / snapshot timing.
# ---------------------------------------------------------------------------

func set_combat_vfx_enabled(enabled: bool) -> void:
	vfx_enabled = enabled
	for monster in monsters.values():
		var actor: Variant = monster.get("actor")
		if actor != null and is_instance_valid(actor) and actor.has_method("set_boss_vfx_enabled"):
			actor.set_boss_vfx_enabled(enabled)
	for rite in _relic_rites:
		if is_instance_valid(rite):
			rite.queue_free()
	_relic_rites.clear()
	if not enabled:
		_clear_feel_fx()
		for monster in monsters.values():
			if is_instance_valid(monster.get("spell")):
				monster.spell.queue_free()
				monster.erase("spell")
		for entry in _skill_fx:
			if is_instance_valid(entry["node"]):
				entry["node"].queue_free()
		_skill_fx.clear()
		for entry in _slashes:
			if is_instance_valid(entry["node"]):
				entry["node"].queue_free()
		_slashes.clear()
		for entry in _rings:
			if is_instance_valid(entry["node"]):
				entry["node"].queue_free()
		_rings.clear()
		for player: Variant in players.values():
			if player is Dictionary and (player as Dictionary).get("actor") != null:
				var actor: Variant = (player as Dictionary)["actor"]
				if actor != null and is_instance_valid(actor) and actor.has_method("clear_blade_trail"):
					actor.clear_blade_trail()


func actor_action_length(entry: Dictionary, fallback: float) -> float:
	var actor: Variant = entry.get("actor")
	if actor != null and is_instance_valid(actor) and actor.has_method("action_length"):
		return float(actor.action_length(String(actor.get("current_action"))))
	return fallback


# Sampled blade trail for a player action. Falls back to the parameterized
# trail only if the actor has no weapon or trail node.
func _player_blade_trail(entry: Dictionary, colors: Array, duration: float, intensity: float,
		life: float, log_delay: float, start_delay := 0.0) -> bool:
	var delays: Array = feel_stats["trail_delays"]
	delays.append(snappedf(log_delay, 0.01))
	if delays.size() > 32:
		delays.pop_front()
	if not vfx_enabled:
		return true
	var actor: Variant = entry.get("actor")
	if actor != null and is_instance_valid(actor) and actor.has_method("begin_blade_trail"):
		if bool(actor.begin_blade_trail(colors, duration, intensity, life, start_delay)):
			feel_stats["trails"] = int(feel_stats["trails"]) + 1
			return true
	return false


func _trail_mesh(kind: String, half_angle_rad: float) -> ArrayMesh:
	var key := "%s_%d" % [kind, roundi(rad_to_deg(half_angle_rad) * 2.0)]
	if _trail_meshes.has(key):
		return _trail_meshes[key] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if kind == "line":
		# Local X is the vertical ribbon height, local Y is forward distance.
		# A tapered blade-wave (zero width at both ends) keeps thrust trails
		# reading as a bright streak instead of a flat plank over targets.
		var segments := 16
		for i in range(segments + 1):
			var t := float(i) / float(segments)
			var taper := pow(sin(t * PI), 0.65)
			for edge in 2:
				st.set_uv(Vector2(t, float(edge)))
				st.add_vertex(Vector3((float(edge) - 0.5) * taper, t, 0.0))
		for i in segments:
			var a := i * 2
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + 2)
			st.add_index(a + 1)
			st.add_index(a + 3)
			st.add_index(a + 2)
	else:
		var segments := 30
		var inner := 0.62
		for i in range(segments + 1):
			var t := float(i) / float(segments)
			var angle := lerpf(-half_angle_rad, half_angle_rad, t)
			for edge in 2:
				var r := inner if edge == 0 else 1.0
				# Lift the outer rim into a slanted crescent around the torso so
				# the ribbon reads as a blade path, separate from ground decals.
				var z := (0.14 if edge == 1 else -0.04) * sin(angle) + (0.04 if edge == 1 else 0.0)
				st.set_uv(Vector2(t, float(edge)))
				st.add_vertex(Vector3(sin(angle) * r, cos(angle) * r, z))
		for i in segments:
			var a := i * 2
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + 2)
			st.add_index(a + 1)
			st.add_index(a + 3)
			st.add_index(a + 2)
	st.generate_normals()
	var mesh := st.commit() as ArrayMesh
	_trail_meshes[key] = mesh
	return mesh


func _weapon_profile_for(source: String) -> Dictionary:
	if players.has(source):
		return FEEL.weapon_profile(String(players[source].get("weapon_asset", "")))
	return FEEL.weapon_profile("")


func _skill_trail_colors(skill_id: String) -> Array:
	if FEEL.SKILL_TRAIL_COLORS.has(skill_id):
		var raw: Array = FEEL.SKILL_TRAIL_COLORS[skill_id]
		return [raw[0], raw[1], raw[2]]
	var visual := SKILL_FX.visual(skill_id)
	return [visual.get("tint_a", Color("#ffb066")), visual.get("tint_b", Color("#fff2cc")),
		visual.get("accent", Color("#b8451c"))]


func _schedule_trail(params: Dictionary) -> void:
	var copy := params.duplicate()
	copy["delay"] = maxf(0.0, float(copy.get("delay", 0.0)))
	var delays: Array = feel_stats["trail_delays"]
	delays.append(snappedf(float(copy["delay"]), 0.01))
	if delays.size() > 32:
		delays.pop_front()
	if float(copy["delay"]) > 0.012:
		_pending_trails.append(copy)
	else:
		_launch_trail(copy)


func _fx_crowded() -> bool:
	return players.size() + monsters.size() >= 24


func _effect_cap(normal_cap: int, crowded_cap: int) -> int:
	return crowded_cap if _fx_crowded() else normal_cap


func _evict_oldest_fx(entries: Array[Dictionary], cap: int) -> void:
	while entries.size() >= cap:
		var oldest: Dictionary = entries.pop_front()
		var node: Variant = oldest.get("node")
		if node != null and is_instance_valid(node):
			(node as Node).queue_free()


func _launch_trail(params: Dictionary) -> void:
	if not vfx_enabled:
		return
	var kind := String(params.get("kind", "arc"))
	var dir: Vector2 = params.get("dir", Vector2(1, 0))
	if dir.length_squared() < 0.0001:
		dir = Vector2(1, 0)
	dir = dir.normalized()
	var origin_xz: Vector3 = params.get("origin", Vector3.ZERO)
	var half_angle := maxf(0.08, float(params.get("half_angle", 1.1)))
	var range_m := maxf(0.6, float(params.get("range", 1.9)))
	var width_m := maxf(0.2, float(params.get("width", 0.5)))
	var life := maxf(0.08, float(params.get("life", 0.26)))
	var height := float(params.get("height", 1.02))
	var node := MeshInstance3D.new()
	node.mesh = _trail_mesh(kind, half_angle)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = TRAIL_SHADER
	material.set_shader_parameter("shape", 1.0 if kind == "line" else 0.0)
	material.set_shader_parameter("age", 0.0)
	material.set_shader_parameter("flip", float(params.get("flip", 0.0)))
	var trail_intensity := float(params.get("intensity", 1.0))
	if _fx_crowded() and origin_xz.distance_to(_actor_world(self_id)) > 8.0:
		trail_intensity *= 0.62
	material.set_shader_parameter("intensity", trail_intensity)
	material.set_shader_parameter("low_quality", 1.0 if low else 0.0)
	var colors: Array = params.get("colors", [Color("#ffb066"), Color("#fff2cc"), Color("#b8451c")])
	material.set_shader_parameter("tint_a", colors[0])
	material.set_shader_parameter("tint_b", colors[1])
	material.set_shader_parameter("accent", colors[2])
	node.material_override = material
	_evict_oldest_fx(_trails, _effect_cap(28, 14))
	var forward := Vector3(dir.x, 0.0, dir.y)
	var lateral := Vector3(-dir.y, 0.0, dir.x)
	var origin := Vector3(origin_xz.x, 0.0, origin_xz.z) + Vector3.UP * height + forward * 0.08
	var basis := Basis()
	if kind == "line":
		basis.x = Vector3.UP * (0.55 + width_m * 0.75)
		basis.y = forward * range_m
		basis.z = lateral * range_m
		origin = Vector3(origin_xz.x, 0.0, origin_xz.z) + Vector3.UP * height + forward * 0.08
	else:
		var tilt := float(params.get("tilt", 0.2))
		basis.x = lateral * range_m + Vector3.UP * (tilt * range_m)
		basis.y = forward * range_m
		basis.z = Vector3.UP * range_m
	node.transform = Transform3D(basis, origin)
	add_child(node)
	_trails.append({"node": node, "mat": material, "age": 0.0, "life": life})
	feel_stats["trails"] = int(feel_stats["trails"]) + 1


func _spawn_afterimage(source: String, tint: Color, life := 0.30, offset_world := Vector3.ZERO) -> void:
	if not vfx_enabled or low or not players.has(source):
		return
	if _fx_crowded() and source != self_id:
		return
	var entry: Dictionary = players[source]
	var actor = entry["actor"]
	if actor == null or not is_instance_valid(actor):
		return
	var made: Dictionary = actor.create_afterimage(tint)
	if made.is_empty():
		return
	var node: Node3D = made["node"]
	var material: ShaderMaterial = made["material"]
	add_child(node)
	var model: Node3D = actor.model
	if model != null and is_instance_valid(model):
		node.global_transform = model.global_transform
	else:
		node.global_transform = (actor as Node3D).global_transform
	node.position += offset_world
	material.set_shader_parameter("alpha", 0.58)
	_afterimages.append({"node": node, "mat": material, "age": 0.0, "life": maxf(0.08, life)})
	feel_stats["afterimages"] = int(feel_stats["afterimages"]) + 1


func _spawn_impact_flash(point: Vector3, colors: Array, size := 0.85, life := 0.22,
		intensity := 1.0, seed_value := 0.0) -> void:
	if not vfx_enabled or _impact_mesh == null:
		return
	var node := MeshInstance3D.new()
	node.mesh = _impact_mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = IMPACT_SHADER
	material.set_shader_parameter("tint_a", colors[0])
	material.set_shader_parameter("tint_b", colors[1])
	material.set_shader_parameter("accent", colors[2])
	material.set_shader_parameter("age", 0.0)
	material.set_shader_parameter("seed", seed_value)
	var flash_intensity := intensity * (0.85 if low else 1.0)
	if _fx_crowded():
		var self_pos := _actor_world(self_id)
		if Vector2(point.x - self_pos.x, point.z - self_pos.z).length() > 8.0:
			flash_intensity *= 0.62
	material.set_shader_parameter("intensity", flash_intensity)
	material.set_shader_parameter("low_quality", 1.0 if low else 0.0)
	node.material_override = material
	add_child(node)
	var basis := Basis.IDENTITY
	if camera != null and is_instance_valid(camera):
		basis = camera.global_transform.basis.orthonormalized()
	node.global_transform = Transform3D(basis, point)
	_evict_oldest_fx(_impacts, _effect_cap(18, 10))
	_impacts.append({
		"node": node, "mat": material, "age": 0.0, "life": maxf(0.08, life),
		"size": maxf(0.2, size), "seed": seed_value,
	})
	feel_stats["impacts"] = int(feel_stats["impacts"]) + 1


func _hitstop_request(seconds: float) -> void:
	if seconds <= 0.0:
		return
	if low:
		seconds *= 0.75
	_hitstop = maxf(_hitstop, minf(0.12, seconds))
	feel_stats["hitstop"] = int(feel_stats["hitstop"]) + 1


func _kick_camera(dir: Vector2, strength: float, zoom := 0.0) -> void:
	if strength <= 0.0 and zoom <= 0.0:
		return
	if hud == null or not hud.screen_shake or camera_rig == null:
		return
	camera_rig.add_kick(dir, strength, zoom)


func _canonical_weapon_dirs(source: String) -> Vector2:
	if players.has(source):
		return players[source].get("facing", Vector2(1, 0))
	return Vector2(1, 0)


func _clear_feel_fx() -> void:
	for entry in _trails:
		if is_instance_valid(entry["node"]):
			entry["node"].queue_free()
	_trails.clear()
	_pending_trails.clear()
	for entry in _impacts:
		if is_instance_valid(entry["node"]):
			entry["node"].queue_free()
	_impacts.clear()
	for entry in _afterimages:
		if is_instance_valid(entry["node"]):
			entry["node"].queue_free()
	_afterimages.clear()
	_hitstop = 0.0
	if camera_rig != null:
		camera_rig.clear_kicks()


func _animate_feel_fx(delta: float, motion_delta: float) -> void:
	if not _pending_trails.is_empty():
		var waiting: Array[Dictionary] = []
		for entry in _pending_trails:
			entry["delay"] = float(entry["delay"]) - delta
			if float(entry["delay"]) <= 0.0:
				_launch_trail(entry)
			else:
				waiting.append(entry)
		_pending_trails = waiting
	var kept_trails: Array[Dictionary] = []
	for entry in _trails:
		var age := float(entry["age"]) + motion_delta / float(entry["life"])
		entry["age"] = age
		var node: MeshInstance3D = entry["node"]
		if age >= 1.0:
			if is_instance_valid(node):
				node.queue_free()
			continue
		if is_instance_valid(node):
			(entry["mat"] as ShaderMaterial).set_shader_parameter("age", clampf(age, 0.0, 1.0))
		kept_trails.append(entry)
	_trails = kept_trails
	var kept_impacts: Array[Dictionary] = []
	for entry in _impacts:
		var age := float(entry["age"]) + motion_delta / float(entry["life"])
		entry["age"] = age
		var node: MeshInstance3D = entry["node"]
		if age >= 1.0:
			if is_instance_valid(node):
				node.queue_free()
			continue
		if is_instance_valid(node):
			var t := clampf(age, 0.0, 1.0)
			var pop := 0.72 + 0.58 * (1.0 - pow(1.0 - minf(1.0, t / 0.45), 2.0))
			node.scale = Vector3.ONE * (float(entry["size"]) * pop)
			(entry["mat"] as ShaderMaterial).set_shader_parameter("age", t)
		kept_impacts.append(entry)
	_impacts = kept_impacts
	var kept_ghosts: Array[Dictionary] = []
	for entry in _afterimages:
		var age := float(entry["age"]) + delta / float(entry["life"])
		entry["age"] = age
		var node: Node3D = entry["node"]
		if age >= 1.0:
			if is_instance_valid(node):
				node.queue_free()
			continue
		if is_instance_valid(node):
			(entry["mat"] as ShaderMaterial).set_shader_parameter("alpha", 0.58 * pow(1.0 - clampf(age, 0.0, 1.0), 1.35))
		kept_ghosts.append(entry)
	_afterimages = kept_ghosts


func _apply_snapshot(first: bool) -> void:
	if connection.has_signal("social_received"):
		hud.party = connection.party
	var positions: Dictionary = connection.positions
	var combat_players: Dictionary = connection.combat_players
	var monster_states: Dictionary = connection.monsters
	# Remove actors no longer in the viewer's authoritative subset.
	for id: String in players.keys():
		if not positions.has(id) or not combat_players.has(id):
			var old_actor: Node3D = players[id]["actor"]
			if is_instance_valid(old_actor):
				old_actor.queue_free()
			players.erase(id)
	for id: String in positions:
		if not combat_players.has(id):
			continue
		if not players.has(id):
			var spawn_body := "male"
			var spawn_state: Variant = combat_players[id].get("growth", {})
			if spawn_state is Dictionary:
				spawn_body = String((spawn_state as Dictionary).get("body", "male"))
			var created := _spawn_player_node(id, positions[id], spawn_body)
			if created.is_empty():
				continue
			players[id] = created
		var entry: Dictionary = players[id]
		entry["prev"] = entry["state"]
		entry["state"] = combat_players[id]
		entry["target"] = positions[id]
		if first or bool(entry["first"]):
			entry["first"] = false
			var point: Vector2 = positions[id]
			entry["display"] = Vector3(point.x, 0.0, point.y)
			entry["prev_display"] = entry["display"]
			var actor: Node3D = entry["actor"]
			actor.position = entry["display"]
		_update_player_transition(id, entry, first)
		_sync_player_gear(entry)
	for id: String in monsters.keys():
		if not monster_states.has(id):
			var old_actor: Node3D = monsters[id]["actor"]
			if is_instance_valid(old_actor):
				old_actor.queue_free()
			var old_tele: MeshInstance3D = monsters[id]["telegraph"]
			if is_instance_valid(old_tele):
				old_tele.queue_free()
			var old_ring: MeshInstance3D = monsters[id].get("telegraph_ring")
			if old_ring != null and is_instance_valid(old_ring):
				old_ring.queue_free()
			monsters.erase(id)
	for id: String in monster_states:
		if not monsters.has(id):
			var created := _spawn_monster_node(id, monster_states[id])
			if created.is_empty():
				continue
			monsters[id] = created
		var entry: Dictionary = monsters[id]
		entry["prev"] = entry["state"]
		entry["state"] = monster_states[id]
		entry["target"] = Vector2(float(entry["state"].get("x", 0.0)), float(entry["state"].get("z", 0.0)))
		if first or bool(entry["first"]):
			entry["first"] = false
			entry["display"] = Vector3(entry["target"].x, 0.0, entry["target"].y)
			entry["prev_display"] = entry["display"]
			var actor: Node3D = entry["actor"]
			actor.position = entry["display"]
		_update_monster_transition(entry, first)
	var self_state: Dictionary = combat_players.get(self_id, {})
	if self_state.is_empty():
		return
	if not first:
		_update_self_cues(self_state)
		_handle_events()
	_self_prev = self_state.duplicate(true)
	_self_hp_prev = int(self_state.get("hp", 0))
	var facing_vec := Vector2(float(self_state.get("aim_x", 1.0)), float(self_state.get("aim_z", 0.0)))
	if players.has(self_id):
		facing_vec = players[self_id]["facing"]
	var self_swing_max := _self_swing_max_for(self_state)
	hud.set_self_state(self_state, self_swing_max,
		int(combat_def.get("player", {}).get("respawn_ticks", 60)),
		_self_world_xz(), facing_vec, _point_in_polygon(_self_world_xz().x, _self_world_xz().y, _safe_polygon))
	_sync_self_auras(self_state)


func _update_player_transition(id: String, entry: Dictionary, first: bool) -> void:
	var state: Dictionary = entry["state"]
	var prev: Dictionary = entry["prev"]
	var actor = entry["actor"]
	var alive: bool = bool(state.get("alive", true))
	if first or prev.is_empty():
		entry["alive"] = alive
		if not alive:
			actor.play_death()
		return
	var was_alive := bool(entry.get("alive", true))
	var swing := int(state.get("swing", 0))
	var prev_swing := int(prev.get("swing", 0))
	var skill_now := String(state.get("skill", ""))
	var skill_before := String(prev.get("skill", ""))
	# A cast can restart while the previous swing counter is still non-zero:
	# holding basic attacks chains on the same tick a swing ends, and a buffered
	# skill cancels the final recovery ticks and replaces the cast in place.
	var started_cast := prev_swing == 0 or swing > prev_swing or skill_now != skill_before
	if was_alive and not alive:
		actor.play_death()
	elif not was_alive and alive:
		var point: Vector2 = entry["target"]
		entry["display"] = Vector3(point.x, 0.0, point.y)
		entry["prev_display"] = entry["display"]
		actor.position = entry["display"]
		actor.revive()
		entry["move_time"] = 0.0
		entry["combat_until"] = _elapsed + 2.0
		if actor.has_action("revive"):
			actor.play_oneshot("revive", 1.0, actor.action_length("revive"))
	elif alive and swing > 0 and started_cast:
		entry["action_at"] = _elapsed
		entry["combat_until"] = _elapsed + 2.5
		var aim := Vector2(float(state.get("aim_x", 0.0)), float(state.get("aim_z", 0.0)))
		if aim.length_squared() > 0.01:
			entry["facing"] = aim.normalized()
			# Aim is locked for the whole cycle; later state updates cannot twist
			# an in-flight cut toward a different target.
			entry["locked_facing"] = entry["facing"]
			actor.snap_facing(entry["facing"])
		var profile := _attack_profile_for(entry, state, skill_now)
		entry["attack_profile"] = profile
		entry["attack_skill"] = skill_now
		entry["attack_started_at"] = _elapsed
		var replacements_before := 0
		if actor.attack_cycle != null:
			replacements_before = int(actor.attack_cycle.replaced_count)
		if actor.begin_attack_cycle(profile):
			feel_stats["attack_cycles"] = int(feel_stats["attack_cycles"]) + 1
			if skill_now.is_empty():
				_log_action("combo_actions", String(profile.get("action", PLAYER_ANIM)))
			else:
				_log_action("skill_actions", String(profile.get("action", PLAYER_ANIM)))
				if bool(profile.get("uses_overhead", false)):
					feel_stats["overhead_skills"] = int(feel_stats["overhead_skills"]) + 1
			_apply_attack_lunge(actor, profile)
		else:
			actor.play_action(PLAYER_ANIM, 1.0)
			_log_action("combo_actions" if skill_now.is_empty() else "skill_actions", PLAYER_ANIM)
		if actor.attack_cycle != null:
			feel_stats["cycle_replacements"] = int(feel_stats["cycle_replacements"]) \
				+ maxi(0, int(actor.attack_cycle.replaced_count) - replacements_before)
	if id == self_id and not alive:
		_focus_id = ""
	entry["alive"] = alive


func _log_action(key: String, action: String) -> void:
	var logged: Array = feel_stats[key]
	logged.append(action)
	if logged.size() > 48:
		logged.pop_front()


func _self_swing_max_for(state: Dictionary) -> int:
	var max_swing := int(state.get("swing_total", 0))
	if max_swing > 0:
		return max_swing
	max_swing = int(combat_def.get("player", {}).get("swing_ticks", 18))
	var skill_id := String(state.get("skill", ""))
	var skill_def := _character_skill(skill_id)
	if not skill_def.is_empty() and not ATTACK_CATALOG.attaches_to_attack(skill_id, skill_def):
		max_swing = maxi(1, int(skill_def.get("cast_ticks", max_swing)))
	return max_swing


func _attack_profile_for(_entry: Dictionary, state: Dictionary, skill_id: String) -> Dictionary:
	var skill_def: Dictionary = {} if skill_id.is_empty() else _character_skill(skill_id)
	var player_rules: Dictionary = combat_def.get("player", {})
	var base_swing := int(player_rules.get("swing_ticks", 18))
	var base_impact := int(player_rules.get("impact_ticks", 4))
	var speed := 0
	var growth: Variant = state.get("growth", {})
	if growth is Dictionary:
		var stats: Variant = (growth as Dictionary).get("stats", {})
		if stats is Dictionary:
			speed = maxi(0, int((stats as Dictionary).get("attack_speed", 0)))
	var auth_total := int(state.get("swing_total", 0))
	var auth_impact := int(state.get("swing_impact", 0))
	return ATTACK_CATALOG.profile_for(skill_id, skill_def, base_swing, base_impact, speed, auth_total, auth_impact)


func _apply_attack_lunge(actor: Variant, profile: Dictionary) -> void:
	if actor == null or not is_instance_valid(actor) or not actor.has_method("lunge"):
		return
	if not bool(profile.get("uses_overhead", false)):
		return
	var skill_id := String(profile.get("skill_id", ""))
	if skill_id == "skill.fire_sword":
		return
	var distance_m := 0.10
	var shape := String(profile.get("shape", "cone"))
	if shape == "line":
		distance_m = 0.18
	if skill_id == "skill.sky_cleave":
		distance_m = 0.24
	elif skill_id == "skill.sun_chase":
		distance_m = 0.18
	var impact_s := float(profile.get("impact_s", 0.2))
	var recovery_s := float(profile.get("recovery_s", 0.5))
	var total_s := impact_s + clampf(recovery_s * 0.42, 0.12, 0.45)
	actor.lunge(distance_m, total_s, impact_s)


func _growth_items() -> Dictionary:
	var items: Variant = growth_def.get("items", {})
	return items if items is Dictionary else {}


func _item_def(item_id: String) -> Dictionary:
	var definition: Variant = _growth_items().get(item_id, {})
	return definition if definition is Dictionary else {}


func _weapon_fit(asset: String) -> Dictionary:
	var template: Dictionary = entries.get("asset.waywatcher", {})
	for fit in template.get("attachments", []):
		if String(fit.get("asset", "")) == asset:
			return fit
	return {"socket": "weapon_r", "position_m": [0, 0, 0], "rotation_deg": [0, 0, 0], "scale": [1, 1, 1]}


func _sync_player_gear(entry: Dictionary) -> void:
	if growth_def.is_empty():
		return
	var state: Dictionary = entry.get("state", {})
	var growth: Variant = state.get("growth", {})
	if not growth is Dictionary or (growth as Dictionary).is_empty():
		return
	var actor: Node3D = entry.get("actor")
	if actor == null or not is_instance_valid(actor):
		return
	var growth_dict: Dictionary = growth
	var weapon_item := ""
	var gear_items: Array[String] = []
	var has_appearance := growth_dict.get("appearance") is Dictionary and not (growth_dict.get("appearance") as Dictionary).is_empty()
	if growth_dict.has("bag") and growth_dict.get("bag", []) is Array:
		if has_appearance:
			# The server already resolved fashion overrides into appearance.
			for slot: Variant in (growth_dict.get("appearance") as Dictionary).keys():
				var appearance_item := String((growth_dict.get("appearance") as Dictionary)[slot])
				if appearance_item.is_empty():
					continue
				if String(slot) == "weapon":
					weapon_item = appearance_item
				else:
					gear_items.append(appearance_item)
		else:
			# Detailed self snapshot: equipment map resolves bag instances.
			var equipment: Dictionary = {}
			var raw_equipment: Variant = growth_dict.get("equipment", {})
			if raw_equipment is Dictionary:
				equipment = (raw_equipment as Dictionary).duplicate()
			if equipment.is_empty():
				var equipped_id := String(growth_dict.get("equipped", ""))
				if not equipped_id.is_empty():
					equipment = {"weapon": equipped_id}
			var bag: Array = growth_dict.get("bag", [])
			for slot: Variant in equipment.keys():
				var instance_id := String(equipment[slot])
				var owned_item := ""
				for owned in bag:
					if owned is Dictionary and String(owned.get("id", "")) == instance_id:
						owned_item = String(owned.get("item", ""))
						break
				if owned_item.is_empty():
					continue
				if String(slot) == "weapon":
					weapon_item = owned_item
				else:
					gear_items.append(owned_item)
	else:
		# Public brief for remote players: weapon item id plus slot -> item def map.
		weapon_item = String(growth_dict.get("item", ""))
		var raw_gear: Variant = growth_dict.get("gear", {})
		if raw_gear is Dictionary:
			for slot: Variant in (raw_gear as Dictionary).keys():
				if String(slot) == "weapon":
					continue
				var item_id := String((raw_gear as Dictionary).get(slot, ""))
				if not item_id.is_empty():
					gear_items.append(item_id)
	var weapon_asset := ""
	if not weapon_item.is_empty():
		weapon_asset = String(_item_def(weapon_item).get("asset", ""))
	if String(entry.get("weapon_asset", "")) != weapon_asset:
		actor.set_weapon(entries, weapon_asset, _weapon_fit(weapon_asset), low, _asset_materials)
		entry["weapon_asset"] = weapon_asset
	var gear_assets: Array[String] = []
	for item_id in gear_items:
		var asset := String(_item_def(item_id).get("asset", ""))
		if asset.is_empty() or gear_assets.has(asset):
			continue
		var asset_entry: Variant = entries.get(asset, {})
		if asset_entry is Dictionary and String((asset_entry as Dictionary).get("category", "")) == "gear":
			gear_assets.append(asset)
	actor.set_gear_assets(entries, gear_assets, low, _asset_materials)


func _spawn_ring(world_pos: Vector3, tint: Color, start_scale: float, end_scale: float,
		life: float, with_pulse := true, fill := 0.0) -> void:
	if not vfx_enabled or _ring_mesh == null:
		return
	var material := ShaderMaterial.new()
	material.shader = RING_SHADER
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("radius", 0.38)
	material.set_shader_parameter("width", 0.05)
	material.set_shader_parameter("pulse", 0.0)
	material.set_shader_parameter("fill", fill)
	material.set_shader_parameter("opacity", 1.0)
	var node := MeshInstance3D.new()
	node.mesh = _ring_mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = Vector3(world_pos.x, 0.078, world_pos.z)
	node.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
	node.scale = Vector3.ONE * start_scale
	add_child(node)
	_evict_oldest_fx(_rings, _effect_cap(28, 14))
	_rings.append({
		"node": node, "mat": material, "age": 0.0, "life": maxf(0.05, life),
		"start_scale": start_scale, "end_scale": end_scale, "pulse": with_pulse,
	})


func _update_monster_transition(entry: Dictionary, first: bool) -> void:
	var state: Dictionary = entry["state"]
	var prev: Dictionary = entry["prev"]
	var actor = entry["actor"]
	var monster_state := String(state.get("state", "idle"))
	var prev_state := String(prev.get("state", "")) if not first and not prev.is_empty() else ""
	var was_dead := prev_state == "dead"
	var rank := String(state.get("rank", ""))
	actor.scale = Vector3.ONE * (1.16 if rank == "rare" else (1.09 if rank == "elite" else 1.0))
	var is_boss: bool = BOSS_PRESENTATION.FIGHTS.has(entry.template) and actor.has_method("start_boss_intro")
	if BOSS_SPELL.TINT.has(entry.template):
		if is_instance_valid(entry.get("spell")):
			var spell: BOSS_SPELL = entry.spell
			if not vfx_enabled or monster_state not in ["windup", "recover"]:
				spell.queue_free()
				entry.erase("spell")
			elif monster_state == "windup":
				spell.charge(state)
			elif prev_state == "windup":
				spell.strike()
		if monster_state == "windup" and prev_state != "windup" and vfx_enabled:
			var spell := BOSS_SPELL.new()
			actor.add_child(spell)
			spell.cast(entry.template, state, low)
			entry.spell = spell
	if monster_state == "dead":
		if prev_state == "":
			if int(state.get("hp", 0)) <= 0:
				if is_boss:
					_begin_boss_death(entry, not first and bool(entry.get("boss_observed", false)))
				else:
					actor.play_death()
		elif not was_dead:
			if is_boss:
				_begin_boss_death(entry, true)
			else:
				actor.play_death()
		return
	if was_dead:
		var target: Vector2 = entry["target"]
		entry["display"] = Vector3(target.x, 0.0, target.y)
		entry["prev_display"] = entry["display"]
		actor.position = entry["display"]
		actor.revive()
		entry["death_presented"] = false
		entry["enraged_applied"] = false
		entry["enrage_played"] = false
		entry["enrage_feedback_pending"] = false
		entry["boss_observed"] = false
	if is_boss:
		_update_boss_phase_visuals(entry, first)
	if monster_state == "windup" and prev_state != "windup":
		var timing := maxf(0.1, float(state.get("warning_total", entry["telegraph_ticks"])) * 0.05)
		if BOSS_SPELL.TINT.has(entry.template):
			# Embermoon strikes connect on frame 18 of 24. Preserve the follow-through.
			timing = maxf(0.1, float(state.get("warning", timing * 20.0)) * 0.05)
			actor.play_oneshot("attack", actor.action_length("attack") * 0.75 / timing)
		else:
			actor.play_action("attack", actor.action_length("attack") / timing)
		var aim := Vector2(float(state.get("aim_x", 1.0)), float(state.get("aim_z", 0.0)))
		if aim.length_squared() > 0.01:
			entry["facing"] = aim.normalized()
			actor.snap_facing(entry["facing"])


func _update_boss_phase_visuals(entry: Dictionary, first: bool) -> void:
	var state: Dictionary = entry["state"]
	var actor: Variant = entry["actor"]
	var enraged := bool(state.get("enraged", false)) and int(state.get("hp", 0)) > 0
	if not bool(entry.get("boss_observed", false)):
		entry["boss_observed"] = true
		if enraged:
			# A first snapshot or reconnect already inside phase two restores the
			# persistent floor sigil and material heat without replaying a
			# transformation animation over an incoming telegraph.
			entry["enraged_applied"] = true
			entry["enrage_played"] = true
			actor.set_boss_enraged(true, false)
		else:
			entry["enraged_applied"] = false
			entry["enrage_played"] = false
			actor.start_boss_intro()
			_play_boss_intro_feedback(entry)
		return
	if enraged and not bool(entry.get("enraged_applied", false)):
		entry["enraged_applied"] = true
		var animate := not first
		actor.set_boss_enraged(true, animate)
		if animate:
			_play_boss_enrage_feedback(entry)
		else:
			entry["enrage_played"] = true
	elif not enraged and bool(entry.get("enraged_applied", false)):
		entry["enraged_applied"] = false
		entry["enrage_played"] = false
		actor.set_boss_enraged(false, false)


func _boss_fight(template_id: String) -> Dictionary:
	return BOSS_PRESENTATION.FIGHTS.get(template_id, {})


func _play_boss_intro_feedback(entry: Dictionary) -> void:
	var fight := _boss_fight(String(entry.get("template", "")))
	if fight.is_empty():
		return
	var display: Vector3 = entry["display"]
	var tint: Color = fight.get("tint", Color("#f3cd7c"))
	var title := "%s · %s" % [String(fight.get("name", "首领")), String(fight.get("epithet", ""))]
	hud.add_banner(title, tint, 2.35)
	hud.add_float(display + Vector3.UP * 2.65, String(fight.get("intro", "首领降临")),
		fight.get("hot", Color("#fff1d6")), true)
	_spawn_ring(display, tint, 0.55, float(fight.get("radius", 2.8)) * 1.28, 0.82, true, 0.22)
	if int(fight.get("motif", 0)) % 2 == 0:
		_spawn_ring(display, fight.get("hot", Color.WHITE), 0.3, float(fight.get("radius", 2.8)) * 0.9, 0.62, false, 0.1)
	_spawn_sparks(display + Vector3.UP * 1.25)
	if display.distance_to(_actor_world(self_id)) < 15.0:
		_shake_camera(0.22)
	if audio != null:
		audio.play("boss_intro")


func _play_boss_enrage_feedback(entry: Dictionary) -> void:
	if bool(entry.get("enrage_played", false)):
		return
	entry["enrage_played"] = true
	var fight := _boss_fight(String(entry.get("template", "")))
	var display: Vector3 = entry["display"]
	var tint: Color = fight.get("tint", Color("#f06a55"))
	var hot: Color = fight.get("hot", Color("#fff1d6"))
	var boss_name := String(entry.get("config", {}).get("display_name", fight.get("name", "首领")))
	var phase := String(fight.get("phase", "狂怒"))
	hud.add_banner("%s · 第二阶段「%s」" % [boss_name, phase], tint, 2.6)
	hud.add_float(display + Vector3.UP * 2.65, "狂暴 · %s" % phase, hot, true)
	_spawn_ring(display, tint, 0.5, float(fight.get("radius", 2.8)) * 1.42, 0.9, true, 0.25)
	_spawn_ring(display, hot, 1.45, 0.22, 0.62, false, 0.12)
	_spawn_sparks(display + Vector3.UP * 1.0)
	if display.distance_to(_actor_world(self_id)) < 15.0:
		_shake_camera(0.34)
	if audio != null:
		audio.play("boss_enrage")


func _begin_boss_death(entry: Dictionary, celebrate := true) -> void:
	if bool(entry.get("death_presented", false)):
		return
	entry["death_presented"] = true
	var actor: Variant = entry["actor"]
	actor.play_death()
	if not celebrate:
		return
	var fight := _boss_fight(String(entry.get("template", "")))
	var display: Vector3 = entry["display"]
	var tint: Color = fight.get("tint", Color("#f3cd7c"))
	var hot: Color = fight.get("hot", Color("#fff1d6"))
	hud.add_banner(String(fight.get("death", "首领陨落")), hot, 2.55)
	hud.add_float(display + Vector3.UP * 2.55, "%s · 首领陨落" % String(fight.get("name", "首领")), hot, true)
	_spawn_ring(display, tint, 1.35, float(fight.get("radius", 2.8)) * 1.55, 0.95, true, 0.18)
	_spawn_ring(display, hot, 0.34, 0.18, 0.72, false, 0.1)
	_spawn_sparks(display + Vector3.UP * 0.85)
	if display.distance_to(_actor_world(self_id)) < 17.0:
		_shake_camera(0.46)
	if audio != null:
		audio.play_at("boss_death", display + Vector3.UP * 0.65, 0.0)
		feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1


func _update_self_cues(state: Dictionary) -> void:
	var hp := int(state.get("hp", 0))
	var alive: bool = bool(state.get("alive", true))
	if alive and _self_hp_prev > 0 and hp > 0 and _self_hp_prev * 2 > _max_hp_for_self() and hp * 2 <= _max_hp_for_self():
		audio.play("low_life")
	if not alive and _self_hp_prev > 0:
		_shake_camera(0.16)
	var previous_tide := int(_self_prev.get("tide_ticks", 0)) if not _self_prev.is_empty() else 0
	var current_tide := int(state.get("tide_ticks", 0))
	if previous_tide == 0 and current_tide > 0:
		var display := _actor_world(self_id)
		var haste := int(state.get("tide_haste", 0))
		hud.add_banner("潮汐涌起 · 技能冷却加速 +%d%%" % haste, Color("#7ce3dc"), 2.0)
		hud.add_float(display + Vector3.UP * 2.35, "潮汐涌起", Color("#7ce3dc"), true)
		audio.play("ready", -2.0)


func _max_hp_for_self() -> int:
	var state: Dictionary = connection.combat_players.get(self_id, {})
	if state.has("max_hp"):
		return maxi(1, int(state.get("max_hp", 1)))
	var maximum := int(combat_def.get("player", {}).get("max_hp", 120))
	return maxi(1, maximum)


func _self_world_xz() -> Vector2:
	if players.has(self_id):
		var display: Vector3 = players[self_id]["display"]
		return Vector2(display.x, display.z)
	var position: Vector2 = connection.positions.get(self_id, Vector2.ZERO)
	return position


func _handle_events() -> void:
	var self_levelup := false
	for event in connection.events:
		var is_self_levelup := String(event.get("kind", "")) == "levelup" and String(event.get("source", "")) == self_id
		if int(event.get("seq", 0)) > _last_event_seq and is_self_levelup:
			self_levelup = true
	for event in connection.events:
		var seq := int(event.get("seq", 0))
		if seq <= _last_event_seq:
			continue
		_last_event_seq = seq
		_debug_events.append(event)
		if _debug_events.size() > 64:
			_debug_events.pop_front()
		if hud != null and hud.has_method("observe_onboarding_event"):
			hud.observe_onboarding_event(event)
		var kind := String(event.get("kind", ""))
		var source := String(event.get("source", ""))
		var target := String(event.get("target", ""))
		var amount := int(event.get("amount", 0))
		var point := Vector3(float(event.get("x", 0.0)), 0.0, float(event.get("z", 0.0)))
		var aim := Vector2(float(event.get("aim_x", 0.0)), float(event.get("aim_z", 0.0)))
		if kind in ["hit", "hurt", "skill_proc"] and (source == self_id or target == self_id):
			_last_combat_ms = Time.get_ticks_msec()
		match kind:
			"swing":
				_on_swing(source, target, point, aim)
			"hit":
				_on_hit(source, target, amount, point, bool(event.get("crit", false)),
					String(event.get("skill", "")), String(event.get("reason", "")))
			"miss":
				if source == self_id:
					var self_display := _actor_world(self_id)
					hud.add_float(self_display + Vector3.UP * 2.25, "未命中", Color("#e4d9c2"))
			"denied":
				if source == self_id:
					var self_display := _actor_world(self_id)
					var reason := String(event.get("reason", ""))
					if connection != null and reason in [
							"travel_cooldown", "in_combat", "travel_cost", "missing_item",
							"forbid_safe_zone", "no_teleport_zone", "mode_forbidden", "no_landing",
							"waypoint_locked", "unknown_waypoint", "unknown_travel_mode", "travel_unavailable"]:
						connection.clear_pending_travel()
					if connection != null and connection.self_nav.is_empty() and reason in [
							"unreachable", "level_too_low", "portal_unavailable", "travel_unavailable",
							"dead", "busy", "casting", "stunned", "duel_active"]:
						connection.clear_nav_goal()
						connection.clear_nav_path()
					var denial := UI.denial_text(reason)
					hud.notify_consumable_denied(reason, String(event.get("drop", "")))
					if hud.map_open():
						hud.notify_map(denial, Color("#ffb45c"))
					elif hud.bag_open():
						hud.notify_bag(denial, Color("#ffb45c"))
					else:
						hud.add_float(self_display + Vector3.UP * 2.25, denial, Color("#f3cd7c"))
					audio.play("deny")
			"telegraph":
				var distance := _actor_world(self_id).distance_to(Vector3(point.x, 0.0, point.z))
				audio.play("warning", 0.0 if distance < 4.5 else -6.0)
			"hurt":
				_on_hurt(target, amount)
			"dodge":
				if players.has(target):
					var display: Vector3 = players[target]["display"]
					var height: float = players[target]["actor"].height_m
					hud.add_float(display + Vector3.UP * (height + 0.55), "闪避", Color("#8ee6d1"))
				if target == self_id:
					audio.play("dodge")
			"death":
				_on_death(source, target)
			"respawn":
				_on_respawn(source)
			"xp":
				if source == self_id and not self_levelup:
					var self_display := _actor_world(self_id)
					hud.add_float(self_display + Vector3.UP * 2.5, "+%d 经验" % amount, Color("#f3cd7c"))
			"loot":
				if target == self_id:
					_on_loot(point, String(event.get("item", "")))
			"pickup":
				if source == self_id:
					_on_pickup(point, String(event.get("item", "")), String(event.get("drop", "")),
						String(event.get("reason", "")))
			"equip":
				_on_equip(source, String(event.get("item", "")))
			"unequip":
				_on_unequip(source, String(event.get("item", "")), String(event.get("slot", "")))
			"discard":
				if source == self_id:
					var definition := _item_def(String(event.get("item", "")))
					var self_display := _actor_world(self_id)
					var discard_count := int(event.get("count", 0))
					var discard_name := String(definition.get("display_name", "物品"))
					if discard_count > 1:
						discard_name += " ×%d" % discard_count
					hud.add_float(self_display + Vector3.UP * 2.25, "已丢弃 · %s" % discard_name, Color("#c8b79b"))
					audio.play("cancel")
			"use":
				if source == self_id and String(event.get("reason", "")) != "duplicate":
					var definition := _item_def(String(event.get("item", "")))
					var self_display := _actor_world(self_id)
					var use_text := "使用 · %s" % String(definition.get("display_name", "物品"))
					var use_amount := int(event.get("amount", 0))
					if use_amount > 0:
						use_text += " +%d" % use_amount
					hud.add_float(self_display + Vector3.UP * 2.25, use_text, Color("#8ee6d1"))
					hud.notify_consumable_used(String(event.get("item", "")))
					audio.play("use", -4.0)
			"lock":
				if source == self_id and String(event.get("reason", "")) != "duplicate":
					var definition := _item_def(String(event.get("item", "")))
					var self_display := _actor_world(self_id)
					var locked_event := String(event.get("reason", "")) == "locked"
					var lock_text := ("已锁定 · %s" if locked_event else "已解锁 · %s") % String(definition.get("display_name", "物品"))
					hud.add_float(self_display + Vector3.UP * 2.25, lock_text, Color("#f3cd7c") if locked_event else Color("#c8b79b"))
					audio.play("lock", -4.0)
			"seen":
				pass
			"split":
				if source == self_id and String(event.get("reason", "")) != "duplicate":
					var definition := _item_def(String(event.get("item", "")))
					var self_display := _actor_world(self_id)
					hud.add_float(self_display + Vector3.UP * 2.25,
						"拆分 · %s ×%d" % [String(definition.get("display_name", "物品")), int(event.get("count", 0))], Color("#c8b79b"))
					audio.play("split", -4.0)
			"sort":
				if source == self_id and String(event.get("reason", "")) != "duplicate":
					var self_display := _actor_world(self_id)
					hud.add_float(self_display + Vector3.UP * 2.25, "行囊已整理", Color("#c8b79b"))
					audio.play("tap", -4.0)
			"salvage":
				if source == self_id and String(event.get("reason", "")) != "duplicate":
					var self_display := _actor_world(self_id)
					var salvage_parts: Array[String] = []
					if int(event.get("gold", 0)) > 0:
						salvage_parts.append("金币 +%d" % int(event.get("gold", 0)))
					if int(event.get("moon_essence", 0)) > 0:
						salvage_parts.append("月华 +%d" % int(event.get("moon_essence", 0)))
					var salvage_text := (
						"背包将满 · 自动回收 %d 件" if bool(event.get("auto", false))
						else "回收 %d 件"
					) % int(event.get("count", 0))
					if not salvage_parts.is_empty():
						salvage_text += " · " + " ".join(salvage_parts)
					hud.add_float(self_display + Vector3.UP * 2.25, salvage_text, Color("#f3cd7c"))
					audio.play("salvage", -3.0)
			"expand":
				if source == self_id and String(event.get("reason", "")) != "duplicate":
					var self_display := _actor_world(self_id)
					hud.add_float(self_display + Vector3.UP * 2.25, "行囊扩容 · %d 格" % int(event.get("capacity", 0)), Color("#82cdff"))
					audio.play("ready", -4.0)
			"exchange":
				if source == self_id and String(event.get("reason", "")) != "duplicate":
					var definition := _item_def(String(event.get("item", "")))
					var message := "铸成 · " + String(definition.get("display_name", "装备"))
					if hud.bag_open():
						hud.notify_bag(message, Color("#f3cd7c"))
					else:
						hud.add_float(_actor_world(self_id) + Vector3.UP * 2.25, message, Color("#f3cd7c"), true)
					audio.play("enhance", -3.0)
			"enhance":
				if source == self_id and String(event.get("reason", "")) != "duplicate":
					var definition := _item_def(String(event.get("item", "")))
					var self_display := _actor_world(self_id)
					hud.add_float(self_display + Vector3.UP * 2.25,
						"强化 +%d · %s" % [int(event.get("enhance", 0)), String(definition.get("display_name", "装备"))], Color("#f3cd7c"), true)
					audio.play("enhance", -3.0)
			"levelup":
				_on_levelup(source, int(event.get("level", 0)))
			"skill_swing":
				_on_skill_swing(source, target, point, aim, amount, String(event.get("skill", "")))
			"skill_proc":
				_on_skill_proc(source, target, amount, point,
					bool(event.get("crit", false)), String(event.get("skill", "")), String(event.get("reason", "")))
			"skill_toggle":
				_on_skill_toggle(source, String(event.get("skill", "")), bool(event.get("enabled", false)), point)
			"stun":
				_on_stun_event(source, target, point, String(event.get("skill", "")), int(event.get("duration_ticks", 0)))
			"break":
				_on_break_event(source, target, point, String(event.get("reason", "")), int(event.get("duration_ticks", 0)))
			"moonlight":
				_on_moonlight_event(source, amount, point)
			"auto":
				_on_auto_event(source, String(event.get("reason", "")))
			"talk":
				if source == self_id:
					_on_talk_event(target, String(event.get("quest", "")), String(event.get("reason", "")),
						String(event.get("item", "")), amount, event.get("items", []))
			"enrage":
				_on_enrage_event(source)
			"duel":
				_on_duel_event(source, target, String(event.get("reason", "")))
			"buff":
				_on_buff_event(source, target, event)
			"ward":
				if source == self_id:
					var ward_reason := String(event.get("reason", ""))
					var ward_display := _actor_world(self_id)
					if ward_reason == "overflow":
						hud.add_float(ward_display + Vector3.UP * 2.35,
							"守誓护盾 +%d" % amount, Color("#9bdff5"), true)
						audio.play("ready", -9.0)
					elif ward_reason == "absorbed":
						hud.add_float(ward_display + Vector3.UP * 2.2,
							"守誓护盾吸收 %d" % amount, Color("#8fd9ef"))
						audio.play("hit", -8.0)
			"heal":
				if monsters.has(target) and String(event.get("reason", "")) == "miasma":
					hud.add_float(point + Vector3.UP * 2.2, "汲血 +%d" % amount, Color("#ef91c4"))
				if target == self_id:
					var heal_display := _actor_world(self_id)
					if String(event.get("reason", "")) == "night_retort":
						hud.add_float(heal_display + Vector3.UP * 2.25,
							"守誓回生 +%d" % amount, Color("#9bdff5"), true)
					else:
						hud.add_float(heal_display + Vector3.UP * 2.25, "+%d 生命" % amount, Color("#9bd68a"))
			"skill_learn":
				_on_skill_learn_event(source, String(event.get("skill", "")), int(event.get("level", 1)), false)
			"skill_upgrade":
				_on_skill_learn_event(source, String(event.get("skill", "")), int(event.get("level", 1)), true)
			"skill_assign":
				if source == self_id:
					var assign_skill := String(event.get("skill", ""))
					var assign_text := "快捷栏已清空"
					if not assign_skill.is_empty():
						assign_text = "快捷栏已装配 · %s" % String(_character_skill(assign_skill).get("display_name", assign_skill))
					_character_notice(assign_text, Color("#8ee6d1"))
					audio.play("tap", -5.0)
			"consumable_assign":
				if source == self_id:
					var bound_item := String(event.get("item", ""))
					if String(event.get("reason", "")) == "cleared" or bound_item.is_empty():
						_character_notice("已移除消耗品栏位", Color("#c8b79b"))
					else:
						var bound_def := _item_def(bound_item)
						_character_notice("消耗品已装配 · %s" % String(bound_def.get("display_name", "消耗品")), Color("#8ee6d1"))
					audio.play("tap", -5.0)
			"title":
				if source == self_id:
					var title_name := _character_title_name(String(event.get("title", "")))
					var title_reason := String(event.get("reason", ""))
					if title_reason == "unlocked":
						_character_notice("称号解锁 · %s" % title_name, Color("#f3cd7c"), true)
						audio.play("ready", -3.0)
					elif title_reason == "selected":
						_character_notice("已佩戴称号 · %s" % title_name, Color("#f3cd7c"))
						audio.play("ready", -5.0)
			"talent":
				if source == self_id:
					var talent_reason := String(event.get("reason", ""))
					if talent_reason == "reset":
						_character_notice("天赋已重置 · 返还全部天赋点", Color("#8ee6d1"), true)
						audio.play("ready", -3.0)
					else:
						var talent_name := _character_talent_name(String(event.get("talent", "")))
						_character_notice("天赋提升 · %s Lv.%d" % [talent_name, int(event.get("rank", 1))], Color("#f3cd7c"))
						audio.play("enhance", -4.0)
			"fashion":
				if source == self_id:
					if String(event.get("reason", "")) == "cleared":
						_character_notice("已恢复装备原外观", Color("#c8b79b"))
					else:
						var fashion_name := String(_item_def(String(event.get("item", ""))).get("display_name", "外观"))
						_character_notice("时装外观已更新 · %s" % fashion_name, Color("#d7a1ff"))
					audio.play("ready", -5.0)
			"fashion_show":
				if source == self_id:
					var shown := bool(event.get("enabled", true))
					_character_notice("时装外观 · %s" % ("显示" if shown else "隐藏"), Color("#8ee6d1"))
					audio.play("tap", -4.0)
			"guild":
				if source == self_id:
					var guild_id := String(event.get("guild", ""))
					if String(event.get("reason", "")) == "left":
						_character_notice("已退出行会", Color("#c8b79b"), true)
					else:
						_character_notice("加入行会 · %s" % _character_guild_name(guild_id), Color("#f3cd7c"), true)
					audio.play("ready", -3.0)
			"pk":
				if String(event.get("reason", "")) == "kill" and source == self_id:
					_character_notice("纷争击杀 · 纷争值 %d" % int(event.get("pk_value", 0)), Color("#f06a55"), true)
					audio.play("warning", -4.0)
				elif source == self_id and String(event.get("reason", "")) in ["peace", "free"]:
					var mode := String(event.get("mode", "peace"))
					_character_notice("PK 模式 · %s" % ("纷争" if mode == "free" else "和平"),
						Color("#f06a55") if mode == "free" else Color("#82cdff"))
					audio.play("tap", -4.0)
			"navigate":
				_on_navigate_event(source, String(event.get("reason", "")), point)
			"travel":
				_on_travel_event(event, source, point)
			"waypoint":
				_on_waypoint_event(source, String(event.get("waypoint", "")), point)
			"artifact":
				if source == self_id:
					var artifact_reason := String(event.get("reason", ""))
					var artifact_name := _character_artifact_name(String(event.get("artifact", "")))
					if artifact_reason == "triggered":
						_character_notice("神器触发 · %s 守护致命伤害" % artifact_name, Color("#d7a1ff"), true)
						audio.play("ready", -1.0)
					elif artifact_reason == "equipped":
						_character_notice("已装备神器 · %s" % artifact_name, Color("#d7a1ff"))
						audio.play("enhance", -4.0)
					elif artifact_reason == "unequipped":
						_character_notice("已卸下神器", Color("#c8b79b"))
						audio.play("cancel", -5.0)
					elif artifact_reason == "ready":
						_character_notice("神器冷却已就绪 · %s" % artifact_name, Color("#8ee6d1"))
						audio.play("ready", -6.0)
					elif artifact_reason == "unlocked":
						_character_notice("神器解锁 · %s" % artifact_name, Color("#d7a1ff"), true)
						audio.play("ready", -3.0)


func _on_navigate_event(source: String, reason: String, point: Vector3) -> void:
	if source != self_id:
		return
	var self_display := _actor_world(self_id)
	match reason:
		"started":
			if self_display != Vector3.INF:
				hud.add_float(self_display + Vector3.UP * 2.25, "开始寻路", Color("#8ee6d1"))
			audio.play("nav_start", -2.0)
		"arrived":
			if connection != null:
				connection.clear_nav_goal()
				connection.clear_nav_path()
			if self_display != Vector3.INF:
				hud.add_float(self_display + Vector3.UP * 2.25, "已抵达目的地", Color("#8ee6d1"))
			audio.play("nav_arrive", -2.0)
		"cancelled":
			if connection != null:
				connection.clear_nav_goal()
				connection.clear_nav_path()
			if self_display != Vector3.INF:
				hud.add_float(self_display + Vector3.UP * 2.25, "已停止寻路", Color("#c8b79b"))
			audio.play("nav_cancel", -2.0)
		"manual":
			if connection != null:
				connection.clear_nav_goal()
				connection.clear_nav_path()
			if self_display != Vector3.INF:
				hud.add_float(self_display + Vector3.UP * 2.25, "手动接管", Color("#c8b79b"))
			audio.play("nav_cancel", -4.0)
		"dead", "stunned":
			if connection != null:
				connection.clear_nav_goal()
				connection.clear_nav_path()
			audio.play("cancel", -5.0)
		"unreachable":
			if connection != null:
				connection.clear_nav_goal()
				connection.clear_nav_path()


func _on_travel_event(event: Dictionary, source: String, point: Vector3) -> void:
	if source != self_id:
		return
	if connection != null:
		connection.clear_nav_goal()
		connection.clear_nav_path()
	var mode := String(event.get("reason", ""))
	if connection != null and mode in ["waypoint", "town", "random"]:
		var same_map := mode == "random"
		if mode == "waypoint" and map_data != null and map_data.available():
			var wp: Dictionary = map_data.waypoint(String(event.get("waypoint", "")))
			same_map = wp.is_empty() or String(wp.get("map", "")) == map_id
		elif mode == "town":
			same_map = _town_bind_safe() == map_id
		if same_map:
			connection.clear_pending_travel()
	var item_id := String(event.get("item", ""))
	var gold := int(event.get("gold", 0))
	var count := int(event.get("count", 0))
	var label := "回城"
	if mode == "random":
		label = "随机传送"
	elif mode == "waypoint":
		label = "定点传送"
	var detail := label
	if not item_id.is_empty():
		var item_name: String = map_data.item_name(item_id) if map_data != null and map_data.available() else item_id
		detail += " · " + item_name + ("×%d" % count if count > 0 else "")
	elif gold > 0:
		detail += " · %d 金币" % gold
	hud.add_banner("传送 · " + detail, Color("#8ee6d1"), 1.9)
	var self_display := _actor_world(self_id)
	if self_display != Vector3.INF:
		hud.add_float(self_display + Vector3.UP * 2.25, label, Color("#8ee6d1"), true)
	audio.play("travel_cast", -1.0)
	_spawn_ring(point, Color("#7fd4b4"), 0.8, 3.4, 0.6, true, 0.12)
	_spawn_sparks(point + Vector3.UP * 0.6)


func _on_waypoint_event(source: String, waypoint_id: String, point: Vector3) -> void:
	if source != self_id:
		return
	var waypoint_name := "传送阵"
	var waypoint_map := ""
	if map_data != null and map_data.available():
		var waypoint: Dictionary = map_data.waypoint(waypoint_id)
		if not waypoint.is_empty():
			waypoint_name = String(waypoint.get("display_name", waypoint_name))
			waypoint_map = String(waypoint.get("map", ""))
	hud.add_banner("传送阵点亮 · " + waypoint_name, Color("#f3cd7c"), 2.2)
	var self_display := _actor_world(self_id)
	if self_display != Vector3.INF:
		hud.add_float(self_display + Vector3.UP * 2.45, "传送阵点亮", Color("#f3cd7c"), true)
	audio.play("waypoint_unlock", -1.0)
	if waypoint_map.is_empty() or waypoint_map == map_id:
		_spawn_ring(point, Color("#f3cd7c"), 0.8, 4.0, 0.75, true, 0.14)
		_spawn_sparks(point + Vector3.UP * 0.6)


func _compute_quest_targets() -> Array[Dictionary]:
	var targets: Array[Dictionary] = []
	if not online or connection == null or map_data == null or not map_data.available():
		return targets
	var quest_view: Dictionary = connection.quest
	if quest_view.is_empty():
		return targets
	var quest_id := String(quest_view.get("id", ""))
	var definition: Dictionary = _quest_defs.get(quest_id, {})
	if definition.is_empty():
		return targets
	var status := String(quest_view.get("status", ""))
	var giver := String(definition.get("giver_npc", ""))
	var title := String(definition.get("title", "契约"))
	if status == "available" or status == "completed":
		if _npc_defs.has(giver):
			var giver_def: Dictionary = _npc_defs[giver]
			var pos: Array = giver_def.get("position_xz", [0.0, 0.0])
			targets.append({
				"id": "quest:%s:giver" % quest_id,
				"label": ("接取契约" if status == "available" else "交付契约") + " · " + title,
				"x": float(pos[0]), "z": float(pos[1]),
				"summary": String(definition.get("summary", "")),
			})
		return targets
	if status != "active":
		return targets
	var objectives: Array = definition.get("objectives", [])
	var progress: Array = quest_view.get("progress", [])
	var ready := true
	var self_pos := _actor_world(self_id)
	for index in objectives.size():
		var objective: Dictionary = objectives[index]
		var have := int(progress[index]) if index < progress.size() else 0
		var need := maxi(1, int(objective.get("count", 1)))
		if have >= need:
			continue
		ready = false
		if String(objective.get("kind", "")) != "kill":
			continue
		var template := String(objective.get("monster", ""))
		if template.is_empty():
			continue
		var best_pos := Vector3.INF
		var best_dist := INF
		for monster_id: String in monsters:
			var entry: Dictionary = monsters[monster_id]
			if int(entry["state"].get("hp", 0)) <= 0:
				continue
			if String(entry.get("template", "")) != template:
				continue
			var display: Vector3 = entry["display"]
			var distance := display.distance_to(self_pos) if self_pos != Vector3.INF else 0.0
			if distance < best_dist:
				best_dist = distance
				best_pos = display
		if best_pos != Vector3.INF:
			targets.append({
				"id": "quest:%s:%d" % [quest_id, index],
				"label": String(objective.get("label", "任务目标")),
				"x": best_pos.x, "z": best_pos.z,
				"summary": "%s · %d/%d" % [title, have, need],
			})
	if ready and _npc_defs.has(giver):
		var giver_def: Dictionary = _npc_defs[giver]
		var pos: Array = giver_def.get("position_xz", [0.0, 0.0])
		targets.append({
			"id": "quest:%s:giver" % quest_id,
			"label": "交付契约 · " + title,
			"x": float(pos[0]), "z": float(pos[1]),
			"summary": String(definition.get("summary", "")),
		})
	return targets


func _player_display_name(player_id: String) -> String:
	var display_name := String(connection.player_names.get(player_id, ""))
	if display_name.is_empty():
		display_name = "同行者 " + player_id
	return display_name


func _on_enrage_event(monster_id: String) -> void:
	if not monsters.has(monster_id):
		return
	var entry: Dictionary = monsters[monster_id]
	var fight := _boss_fight(String(entry.get("template", "")))
	if not fight.is_empty() and entry.get("actor") != null and entry.actor.has_method("set_boss_enraged"):
		if bool(entry.get("enrage_played", false)):
			return
		# The authoritative snapshot usually crosses the threshold one frame
		# before this event and already starts the cinematic. This branch is
		# retained for event-only compatibility and replays neither aura nor
		# sound when both arrive together.
		if not bool(entry.get("enraged_applied", false)):
			entry["enraged_applied"] = true
			entry.actor.set_boss_enraged(true, true)
		_play_boss_enrage_feedback(entry)
		return
	var display: Vector3 = entry["display"]
	var config: Dictionary = entry["config"]
	var boss_name := String(config.get("display_name", "首领"))
	hud.add_banner("%s · 狂怒" % boss_name, Color("#f06a55"), 2.2)
	hud.add_float(display + Vector3.UP * 2.4, "狂怒", Color("#f06a55"), true)
	_spawn_ring(display, Color("#f06a55"), 1.2, 4.2, 0.55, true, 0.18)
	_spawn_sparks(display + Vector3.UP * 1.2)
	if display.distance_to(_actor_world(self_id)) < 12.0:
		_shake_camera(0.14)
	audio.play("warning")


func _on_duel_event(source: String, target: String, reason: String) -> void:
	var involves_self := source == self_id or target == self_id
	var source_name := _player_display_name(source)
	var target_name := _player_display_name(target)
	var self_display := _actor_world(self_id)
	match reason:
		"requested":
			if target == self_id:
				hud.set_duel_invite(source, source_name)
				hud.add_banner("决斗邀请 · %s" % source_name, Color("#ffb45c"), 1.9)
				audio.play("warning", -5.0)
			elif source == self_id:
				hud.add_float(self_display + Vector3.UP * 2.25, "决斗邀请已发出", Color("#f3cd7c"))
				audio.play("tap", -4.0)
		"started":
			if involves_self:
				hud.set_duel_invite("", "")
				hud.add_banner("决斗开始 · %s 对 %s" % [source_name, target_name], Color("#f3cd7c"), 1.9)
				audio.play("ready", -2.0)
		"declined":
			if involves_self:
				hud.set_duel_invite("", "")
				hud.add_float(self_display + Vector3.UP * 2.25, "对方拒绝决斗", Color("#c8b79b"))
				audio.play("cancel", -4.0)
		"cancelled":
			if involves_self:
				hud.set_duel_invite("", "")
				hud.add_float(self_display + Vector3.UP * 2.25,
					"决斗邀请已撤回" if target == self_id else "决斗邀请已取消", Color("#c8b79b"))
				audio.play("cancel", -5.0)
		"finished":
			if involves_self:
				hud.set_duel_invite("", "")
				if source == self_id:
					hud.add_banner("决斗胜利", Color("#f3cd7c"), 2.2)
					hud.add_float(self_display + Vector3.UP * 2.25, "决斗胜利", Color("#f3cd7c"), true)
					audio.play("levelup", -4.0)
				else:
					hud.add_banner("决斗落败", Color("#f06a55"), 2.2)
					hud.add_float(self_display + Vector3.UP * 2.25, "决斗落败", Color("#f06a55"))
					audio.play("deny")
		_:
			pass


func _quest_definition(quest_id: String) -> Dictionary:
	var definition: Variant = _quest_defs.get(quest_id, {})
	return definition if definition is Dictionary else {}


func _on_talk_event(npc_id: String, quest_id: String, reason: String, item_id: String = "", amount: int = 0,
		items: Variant = []) -> void:
	var raw_service_npc: Variant = _npc_defs.get(npc_id, {})
	var service_npc: Dictionary = raw_service_npc if raw_service_npc is Dictionary else {}
	if quest_id.is_empty() or reason in ["healed", "supplied", "traded", "trade_unavailable", "wayfarer", "wayfarer_done"]:
		var service_speaker := String(service_npc.get("display_name", "城中居民"))
		var service_title := String(service_npc.get("title", ""))
		var service_heading := service_speaker if service_title.is_empty() else "%s · %s" % [service_speaker, service_title]
		var self_display := _actor_world(self_id)
		match reason:
			"healed":
				var healed_line := "月泉的祝福已至，你的伤势尽复。"
				if amount > 0:
					healed_line = "月泉的祝福已至，恢复 %d 点生命。" % amount
				hud.show_dialogue(service_heading, healed_line)
				hud.add_float(self_display + Vector3.UP * 2.25, "+%d 生命" % amount, Color("#8ee6d1"))
				audio.play("ready", -4.0)
			"supplied":
				var item_count := 0
				var item_names: Array[String] = []
				if items is Array:
					for value in items:
						var supplied_item := String(value)
						if supplied_item.is_empty():
							continue
						item_count += 1
						if item_names.size() < 3:
							var supplied_def := _item_def(supplied_item)
							item_names.append(String(supplied_def.get("display_name", supplied_item)))
				var supplied_line := "军需补给已备齐，状态已经补满。"
				if item_count > 0:
					var names_text := "、".join(item_names)
					if item_count > item_names.size():
						names_text += " 等 %d 件补给" % item_count
					supplied_line = "军需补给已备齐：%s已入行囊" % names_text
					supplied_line += ("，恢复 %d 点生命。" % amount) if amount > 0 else "，状态已经补满。"
				elif amount > 0:
					supplied_line = "军需补给已备齐，恢复 %d 点生命。" % amount
				hud.show_dialogue(service_heading, supplied_line)
				if item_count > 0:
					hud.add_float(self_display + Vector3.UP * 2.25, "补给 · %d 件物品" % item_count, Color("#f3cd7c"))
					hud.add_banner("军需补给 · 获得 %d 件物品" % item_count, Color("#f3cd7c"), 1.9)
				else:
					hud.add_float(self_display + Vector3.UP * 2.25, "补给完成", Color("#f3cd7c"))
				audio.play("tap", -4.0)
			"traded":
				var traded_definition := _item_def(item_id)
				var traded_name := String(traded_definition.get("display_name", "武器"))
				hud.show_dialogue(service_heading, "成交。这件%s已经放进你的行囊。" % traded_name)
				hud.add_float(self_display + Vector3.UP * 2.25, "置换 · %s" % traded_name, Color("#82cdff"))
				audio.play("pickup", -4.0)
			"trade_unavailable":
				hud.show_dialogue(service_heading, "行囊里没有未穿戴、可置换的同域稀有武器。")
				hud.add_float(self_display + Vector3.UP * 2.25, "暂无可置换武器", Color("#c8b79b"))
				audio.play("cancel", -4.0)
			"wayfarer":
				hud.show_dialogue(service_heading,
					"行路辛苦。收下这份行囊：回城卷轴与随机传送卷轴各两张。点开右上角舆图即可寻路、定点传送或查看传送阵；带着卷轴时传送会优先消耗卷轴。")
				hud.add_banner("引路人赠礼 · 传送卷轴", Color("#f3cd7c"), 2.0)
				hud.add_float(self_display + Vector3.UP * 2.25, "获得 · 传送卷轴 ×4", Color("#8ee6d1"), true)
				audio.play("pickup", -3.0)
			"wayfarer_done":
				hud.show_dialogue(service_heading, "传送阵已与你结契。前路迢迢，愿月脉照你往返。")
				audio.play("tap", -4.0)
		return
	var definition := _quest_definition(quest_id)
	var raw_dialogue: Variant = definition.get("dialogue", {})
	var dialogue: Dictionary = raw_dialogue if raw_dialogue is Dictionary else {}
	var line_key := "progress"
	if reason == "accepted":
		line_key = "accepted"
	elif reason == "completed" or reason == "done":
		line_key = "completed"
	var line := String(dialogue.get(line_key, ""))
	var raw_npc: Variant = _npc_defs.get(npc_id, {})
	var npc: Dictionary = raw_npc if raw_npc is Dictionary else {}
	var speaker := String(npc.get("display_name", "守夜人"))
	var npc_title := String(npc.get("title", ""))
	if not line.is_empty():
		var heading := speaker if npc_title.is_empty() else "%s · %s" % [speaker, npc_title]
		hud.show_dialogue(heading, line)
	var quest_title := String(definition.get("title", "守夜契约"))
	if reason == "accepted":
		hud.add_banner("接受契约 · %s" % quest_title, Color("#f3cd7c"), 1.8)
		audio.play("ready", -4.0)
	elif reason == "completed":
		hud.add_banner("契约完成 · %s" % quest_title, Color("#f3cd7c"), 2.2)
		audio.play("ready", -2.0)
	else:
		audio.play("tap", -4.0)


func _on_auto_event(source: String, reason: String) -> void:
	if source != self_id:
		return
	var self_display := _actor_world(self_id)
	match reason:
		"manual":
			hud.add_banner("手动接管 · 自动战斗停止", Color("#ffb45c"), 1.6)
			audio.play("tap", -4.0)
		"enabled":
			hud.add_float(self_display + Vector3.UP * 2.25, "自动战斗", Color("#8ee6d1"))
			audio.play("tap", -5.0)
		"disabled":
			hud.add_float(self_display + Vector3.UP * 2.25, "已停止自动", Color("#c8b79b"))
			audio.play("tap", -5.0)


func _on_skill_swing(source: String, target: String, point: Vector3, aim: Vector2, _amount: int,
		skill_id: String) -> void:
	if not players.has(source):
		return
	if source == self_id and not target.is_empty() and monsters.has(target):
		_focus_id = target
	var entry: Dictionary = players[source]
	var display: Vector3 = entry["display"]
	var dir := aim
	if dir.length_squared() < 0.01:
		dir = entry.get("facing", Vector2(1, 0))
	if dir.length_squared() > 0.01:
		dir = dir.normalized()
		if not entry.has("locked_facing"):
			entry["locked_facing"] = dir
			entry["facing"] = dir
			var actor_ref: Variant = entry.get("actor")
			if actor_ref != null and is_instance_valid(actor_ref) and not actor_ref.attack_active:
				actor_ref.snap_facing(dir)
	else:
		dir = Vector2(1, 0)
	# The animation is owned by the snapshot transition -> Attack Cycle. This
	# handler only stages the skill's distinct VFX/SFX on that shared timeline.
	var skill_def := _character_skill(skill_id)
	var visual := SKILL_FX.visual(skill_id)
	var effect := String(skill_def.get("effect", "damage"))
	var profile: Dictionary = entry.get("attack_profile", {})
	if profile.is_empty() or String(profile.get("skill_id", "")) != skill_id:
		var rules: Dictionary = combat_def.get("player", {})
		var state: Dictionary = entry.get("state", {})
		profile = ATTACK_CATALOG.profile_for(skill_id, skill_def, int(rules.get("swing_ticks", 18)),
			int(rules.get("impact_ticks", 4)), 0, int(state.get("swing_total", 0)), int(state.get("swing_impact", 0)))
	# Server convention: impact_ticks counts ticks from cast start to the hit;
	# the remaining cast ticks are recovery. The profile already carries it.
	var delay := clampf(float(profile.get("impact_s", float(maxi(0, int(skill_def.get("impact_ticks", 6)))) * 0.05)), 0.0, 3.0)
	var origin := Vector3(display.x, 0.0, display.z)
	if point.distance_to(origin) <= 4.0:
		origin = Vector3(point.x, 0.0, point.z)
	var self_cast := source == self_id
	var cast_sfx := String(visual.get("cast_sfx", ""))
	var play_volume := 0.0 if self_cast else -7.0
	if cast_sfx.is_empty() and (effect == "damage" or effect == "dash"):
		cast_sfx = "swing"
		play_volume -= 4.0
	if not cast_sfx.is_empty():
		if self_cast:
			audio.play(cast_sfx, play_volume)
		else:
			audio.play_at(cast_sfx, origin + Vector3.UP * 1.05, play_volume)
			feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1
	var feel := FEEL.skill_feel(skill_id)
	var trail_kind := String(feel.get("trail", ""))
	if bool(profile.get("uses_overhead", false)):
		# Every non-displacement attack skill reuses the shared overhead slash.
		# Its VFX layer adds a skill-coloured sampled blade trail on the same cut,
		# peaking at impact; no separate skill swing animation exists.
		var weapon := _weapon_profile_for(source)
		var window := ATTACK_CATALOG.blade_trail_window(profile, weapon)
		var skill_trail_colors := _skill_trail_colors(skill_id)
		var trailed := _player_blade_trail(entry, skill_trail_colors, float(window["duration_s"]),
			float(window["intensity"]) + 0.08, float(window["life_s"]), delay, float(window["start_s"]))
		if not trailed:
			var geo: Dictionary = FEEL.SKILL_TRAIL_GEOMETRY.get(skill_id, {})
			var shape := String(skill_def.get("shape", "cone"))
			var kind := trail_kind if not trail_kind.is_empty() else ("line" if shape == "line" else "arc")
			_schedule_trail({
				"kind": kind, "origin": origin, "dir": dir,
				"half_angle": deg_to_rad(float(skill_def.get("half_angle_deg", 70.0))) if shape != "line" else float(geo.get("half_angle", 0.2)),
				"range": float(skill_def.get("range_m", geo.get("range", 2.2))),
				"width": float(skill_def.get("line_width_m", geo.get("width", 0.5))),
				"life": float(geo.get("life", 0.36)),
				"tilt": float(geo.get("tilt", 0.2)),
				"flip": 0.0, "colors": skill_trail_colors,
				"intensity": 1.08, "delay": float(window["start_s"]), "height": 1.10,
			})
	if effect == "dash":
		# The rush lane is laid down at cast start while the server advances the
		# dash; the burst and hit feedback follow at impact.
		var dash_dist := float(skill_def.get("dash_distance_m", 3.2))
		var dash_width := maxf(0.8, float(skill_def.get("dash_hit_radius_m", 1.3)) * 0.9)
		var center := origin + Vector3(dir.x, 0.0, dir.y) * dash_dist * 0.5
		_spawn_skill_quad(SKILL_FX.MODE_LINE, SKILL_FX.LINE_DASH, center, dir, dash_width, dash_dist * 0.5,
			{"length_m": dash_dist, "width_m": dash_width}, 0.78, 0.0, visual)
		_spawn_fx_sparks_along(origin, dir, dash_dist * 0.7, 5)
	if effect == "toggle" or effect == "buff" or effect == "imbue":
		return
	var pending := {
		"delay": delay, "source": source, "origin": origin, "aim": dir,
		"skill_id": skill_id, "target": target, "self_cast": self_cast, "visual": visual,
	}
	if delay <= 0.001:
		_launch_skill_impact(pending)
	else:
		_pending_fx.append(pending)


func _launch_skill_impact(pending: Dictionary) -> void:
	var source := String(pending.get("source", ""))
	var skill_id := String(pending.get("skill_id", ""))
	var skill_def := _character_skill(skill_id)
	var visual: Dictionary = pending.get("visual", {})
	var dir: Vector2 = pending.get("aim", Vector2(1, 0))
	var origin: Vector3 = pending.get("origin", Vector3.ZERO)
	if players.has(source):
		var display: Vector3 = players[source]["display"]
		origin = Vector3(display.x, 0.0, display.z)
	var effect := String(skill_def.get("effect", "damage"))
	var shape := String(skill_def.get("shape", "cone"))
	var life := float(visual.get("life", 0.32))
	var self_cast := bool(pending.get("self_cast", false))
	var forward := Vector3(dir.x, 0.0, dir.y)
	if effect == "damage" and shape == "line":
		var range_m := float(skill_def.get("range_m", 3.0))
		var width := float(skill_def.get("line_width_m", 0.9))
		var style := int(visual.get("style", SKILL_FX.LINE_PIERCE))
		var center := origin + forward * range_m * 0.5
		var params := {"length_m": range_m, "width_m": width}
		_spawn_skill_quad(SKILL_FX.MODE_LINE, style, center, dir, width * 1.35, range_m * 0.5, params, life, 0.0, visual)
		if skill_id == "skill.sky_cleave":
			# A tall vertical gold-white cleave ribbon rises from the same aim
			# axis and length the server hit test uses; layered over the shared
			# overhead slash, never replacing it.
			var sky_colors := _skill_trail_colors(skill_id)
			_launch_trail({
				"kind": "line", "origin": origin, "dir": dir,
				"half_angle": 0.12, "range": range_m, "width": width * 1.12,
				"life": 0.42, "tilt": 0.0, "flip": 0.0, "colors": sky_colors,
				"intensity": 1.6, "height": 0.06,
			})
			_spawn_skill_burst(origin, SKILL_FX.BURST_WARD, float(visual.get("burst_radius", 1.6)), 0.55, visual, 0)
			_spawn_fx_sparks_along(origin, dir, range_m * 0.6, int(visual.get("sparks", 8)) + 4)
			_spawn_ring(origin, Color("#ffd58a"), 0.7, 3.8, 0.42, true, 0.16)
		elif skill_id == "skill.sun_chase":
			# Forward linear sword-qi lane along the full server range.
			_launch_trail({
				"kind": "line", "origin": origin, "dir": dir,
				"half_angle": 0.10, "range": range_m, "width": width * 0.9,
				"life": 0.52, "tilt": 0.0, "flip": 0.0, "colors": _skill_trail_colors(skill_id),
				"intensity": 1.5, "height": 0.05,
			})
			var far := origin + forward * range_m * 0.92
			var far_radius := float(visual.get("burst_radius", 1.5))
			_spawn_skill_quad(SKILL_FX.MODE_BURST, SKILL_FX.BURST_FIRE, far, dir, far_radius * 0.78, far_radius * 0.78,
				{"radius_m": far_radius * 0.62, "inner_ratio": 0.2}, 0.62, 0.0, visual)
			_spawn_fx_sparks_along(origin, dir, range_m * 0.85, int(visual.get("sparks", 8)) + 4)
		else:
			_spawn_fx_sparks_along(origin, dir, range_m * 0.75, int(visual.get("sparks", 5)))
			_spawn_skill_burst(origin, SKILL_FX.BURST_WARD, 0.85, 0.28,
				{"tint_a": visual.get("tint_a", Color("#9fd8ff")), "tint_b": visual.get("tint_b", Color("#ffffff")), "accent": visual.get("accent", Color("#3577b8"))}, 0)
	elif effect == "damage":
		var range_m := float(skill_def.get("range_m", 2.2))
		var half_angle_deg := float(skill_def.get("half_angle_deg", 70.0))
		var style := int(visual.get("style", SKILL_FX.ARC_SWEEP))
		var extent := range_m * 1.10
		var params := {"range_m": range_m, "half_angle": deg_to_rad(half_angle_deg), "inner_ratio": 0.28}
		_spawn_skill_quad(SKILL_FX.MODE_ARC, style, origin, dir, extent, extent, params, life, 0.0, visual)
		var burst_style := SKILL_FX.BURST_FIRE if skill_id == "skill.flame_wheel" else SKILL_FX.BURST_WARD
		var burst_radius := float(visual.get("burst_radius", 1.05))
		_spawn_skill_burst(origin, burst_style, burst_radius, 0.34, visual, 0)
		_spawn_fx_sparks_along(origin, dir, range_m * 0.72, int(visual.get("sparks", 5)))
	elif effect == "dash":
		var radius := float(visual.get("burst_radius", 1.5))
		_spawn_skill_burst(origin, SKILL_FX.BURST_FIRE, radius, 0.56, visual, 0)
		_spawn_ring(origin, Color("#ffb066"), 0.6, radius * 2.4, 0.52, true, 0.12)
		_spawn_fx_sparks_along(origin, dir, 1.2, int(visual.get("sparks", 8)))
		if players.has(source) and is_instance_valid(players[source].get("actor")):
			(players[source]["actor"] as Node3D).call("lunge", 1.7, 0.2)
	var feel := FEEL.skill_feel(skill_id)
	var ghost_count := int(feel.get("ghosts", 0))
	if ghost_count > 0 and skill_id != "skill.wild_charge" and players.has(source):
		var ghost_colors := _skill_trail_colors(skill_id)
		for index in ghost_count:
			var back := -dir * (0.55 + 0.62 * float(index))
			_spawn_afterimage(source, ghost_colors[1].lerp(ghost_colors[0], 0.45),
				0.34 - 0.04 * float(index), Vector3(back.x, 0.0, back.y))
	var impact_sfx := String(visual.get("impact_sfx", ""))
	if not impact_sfx.is_empty():
		if self_cast:
			audio.play(impact_sfx)
		else:
			audio.play_at(impact_sfx, origin + Vector3.UP * 1.0, -7.0)
			feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1
	var shake := float(visual.get("shake", 0.0))
	if shake > 0.0 and self_cast:
		_shake_camera(shake)
		_kick_camera(dir, minf(0.10, shake * 0.42), maxf(0.0, shake * 0.22))


func _on_skill_proc(source: String, target: String, amount: int, point: Vector3, crit: bool,
		skill_id: String, reason: String) -> void:
	var visual := SKILL_FX.visual(skill_id)
	var display := point
	var height := 1.2
	var direction := Vector2(1, 0)
	if players.has(source) and (monsters.has(target) or players.has(target)):
		var origin := _actor_world(source)
		var target_pos := _actor_world(target)
		var delta := Vector2(target_pos.x - origin.x, target_pos.z - origin.z)
		if delta.length_squared() > 0.01:
			direction = delta.normalized()
	if monsters.has(target):
		var entry: Dictionary = monsters[target]
		display = entry["display"]
		height = float(entry["actor"].height_m)
		entry["actor"].kick_recoil(1.7 if reason == "fire_blade" else 1.35)
	elif players.has(target):
		var target_entry: Dictionary = players[target]
		display = target_entry["display"]
		height = float(target_entry["actor"].height_m)
		target_entry["actor"].kick_recoil(1.45 if reason == "fire_blade" else 1.2)
	else:
		display = _actor_world(target)
	var self_cast := source == self_id
	var proc_feel := FEEL.skill_feel(skill_id)
	var proc_colors := _skill_trail_colors(skill_id)
	var proc_heavy := reason == "fire_blade"
	if self_cast:
		_hitstop_request(float(proc_feel.get("hitstop", 0.04)) * 0.85 + (0.015 if crit else 0.0))
		_kick_camera(direction, 0.075 if proc_heavy else 0.045, 0.045 if proc_heavy else 0.03)
	_spawn_impact_flash(Vector3(display.x, height * 0.62, display.z), proc_colors,
		0.95 + (0.22 if proc_heavy else 0.0) + (0.18 if crit else 0.0),
		0.25 if proc_heavy else 0.20, 1.2 if proc_heavy else 1.0, _elapsed * 3.7)
	if reason == "fire_blade":
		var radius := 1.8
		var fire_src := _character_skill("skill.fire_sword")
		if not fire_src.is_empty():
			radius = float(fire_src.get("imbue_radius_m", 1.8))
		var fire_visual := SKILL_FX.visual("skill.fire_sword")
		_spawn_skill_burst(Vector3(display.x, 0.0, display.z), SKILL_FX.BURST_FIRE, radius, 0.58, fire_visual, 0)
		_spawn_ring(Vector3(display.x, 0.0, display.z), Color("#ff9a3c"), 0.6, radius * 2.15, 0.5, true, 0.2)
		var bursts := 2 if low else 3
		for _i in bursts:
			_spawn_sparks(Vector3(display.x, 0.75, display.z))
		if self_cast:
			audio.play("warrior_fire_burst")
			_shake_camera(0.16)
		else:
			audio.play_at("warrior_fire_burst", Vector3(display.x, 1.0, display.z), -4.0)
			feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1
		hud.add_float(display + Vector3.UP * (height + 0.45),
			("烈焰暴击 -%d" if crit else "烈焰引爆 -%d") % amount, Color("#ff8f4a"), true)
	else:
		var arc_life := float(visual.get("life", 0.24))
		var range_m := 1.25
		_spawn_skill_quad(SKILL_FX.MODE_ARC, int(visual.get("style", SKILL_FX.ARC_SWEEP)),
			Vector3(display.x, 0.0, display.z), direction, range_m * 1.1, range_m * 1.1,
			{"range_m": range_m, "half_angle": deg_to_rad(110.0), "inner_ratio": 0.32}, arc_life, 0.0, visual)
		_spawn_sparks(Vector3(display.x, 0.8, display.z))
		var proc_sfx := String(visual.get("proc_sfx", ""))
		if not proc_sfx.is_empty():
			if self_cast:
				audio.play(proc_sfx)
			else:
				audio.play_at(proc_sfx, Vector3(display.x, 1.0, display.z), -5.0)
				feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1
		hud.add_float(display + Vector3.UP * (height + 0.4),
			("攻杀暴击 -%d" if crit else "攻杀 -%d") % amount, Color("#ffb066"), true)
	if source == self_id and monsters.has(target):
		_focus_id = target


func _on_skill_toggle(source: String, skill_id: String, enabled: bool, _point: Vector3) -> void:
	if not players.has(source):
		return
	var skill_def := _character_skill(skill_id)
	var visual := SKILL_FX.visual(skill_id)
	var source_entry: Dictionary = players[source]
	var display := _actor_world(source)
	var source_actor = source_entry["actor"]
	# Stance toggles never interrupt an in-flight Attack Cycle; the aura/HUD/SFX
	# feedback still fires immediately and the stance pose plays when idle.
	if int(source_entry.get("state", {}).get("swing", 0)) == 0 and source_actor.action_lock <= 0.05 \
			and not source_actor.attack_active:
		var toggle_action := SKILL_FX.animation_for(skill_id)
		if toggle_action != ATTACK_CATALOG.BASIC_ACTION and source_actor.has_action(toggle_action):
			source_actor.play_oneshot(toggle_action, 1.0, 0.5)
	var pos := Vector3(display.x, 0.0, display.z)
	if enabled:
		_spawn_skill_burst(pos, SKILL_FX.BURST_WARD, float(visual.get("burst_radius", 1.4)), 0.55, visual, 0)
		_spawn_ring(pos, Color("#ff9a5c"), 0.9, 3.4, 0.55, true, 0.18)
		for _i in (1 if low else 2):
			_spawn_sparks(Vector3(display.x, 0.9, display.z))
	else:
		_spawn_ring(pos, Color("#8ee6d1"), 2.6, 0.6, 0.32, false, 0.0)
	var self_cast := source == self_id
	if self_cast:
		audio.play("warrior_trance", 0.0 if enabled else -3.0)
	else:
		audio.play_at("warrior_trance", Vector3(display.x, 1.0, display.z), -4.0 if enabled else -7.0)
		feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1
	var skill_name := String(skill_def.get("display_name", skill_id))
	var text := "%s · %s" % [skill_name, "开启" if enabled else "解除"]
	if self_cast:
		hud.add_float(display + Vector3.UP * 2.3, text, Color("#ffbe7a") if enabled else Color("#c8b79b"), enabled)
		if hud.bag_open():
			hud.notify_bag(text, Color("#ffbe7a") if enabled else Color("#c8b79b"))
	else:
		var height := float(players[source]["actor"].height_m)
		hud.add_float(display + Vector3.UP * (height + 0.5), text, Color("#ffbe7a") if enabled else Color("#c8b79b"))


func _on_break_event(source: String, target: String, point: Vector3, reason: String, _duration_ticks: int) -> void:
	if reason != "broken":
		return
	if monsters.has(target) and BOSS_SPELL.TINT.has(monsters[target].template):
		var entry: Dictionary = monsters[target]
		if is_instance_valid(entry.get("spell")):
			entry.spell.queue_free()
			entry.erase("spell")
		entry.actor.play_oneshot("hit")
	var display := Vector3(point.x, 0.0, point.z)
	if monsters.has(target) or players.has(target):
		display = _actor_world(target)
	if display != Vector3.INF:
		hud.add_float(display + Vector3.UP * 2.1, "失衡 · 破绽", Color("#ffd27a"), true)
	if target == self_id:
		_shake_camera(0.08)
		hud.add_float(_actor_world(self_id) + Vector3.UP * 2.45, "被破势击溃", Color("#ffb45c"))
	if source == self_id or target == self_id:
		audio.play("warrior_stun", -4.0)
	else:
		audio.play_at("warrior_stun", Vector3(point.x, 1.0, point.z), -7.0)


func _on_moonlight_event(source: String, spent: int, point: Vector3) -> void:
	var display := _actor_world(source) if players.has(source) else Vector3(point.x, 0.0, point.z)
	if display != Vector3.INF:
		hud.add_float(display + Vector3.UP * 2.6, "月辉解放 · %d" % spent, Color("#c9b4ff"), true)
	if source == self_id:
		hud.add_banner("月辉解放", Color("#c9b4ff"), 1.2)
		_shake_camera(0.06)
	audio.play("enhance", -2.0)


func _on_stun_event(source: String, target: String, _point: Vector3, _skill_id: String, duration_ticks: int) -> void:
	if not monsters.has(target) and not players.has(target):
		return
	var display := _actor_world(target)
	var height := 1.2
	var target_actor: Node3D = null
	if monsters.has(target):
		target_actor = monsters[target]["actor"]
		height = float(target_actor.height_m)
	elif players.has(target):
		target_actor = players[target]["actor"]
		height = float(target_actor.height_m)
		if target_actor != null and duration_ticks > 0:
			target_actor.play_oneshot("stun", 1.0, 0.72)
			if target == self_id:
				_shake_camera(0.10)
				_hitstop_request(0.03)
	var stun_visual := {"tint_a": Color("#ffe08a"), "tint_b": Color("#ffffff"), "accent": Color("#d99a2b")}
	_spawn_skill_burst(Vector3(display.x, 0.0, display.z), SKILL_FX.BURST_WARD, 1.05, 0.4, stun_visual, 0)
	_spawn_ring(Vector3(display.x, 0.0, display.z), Color("#ffe08a"), 0.5, 2.2, 0.34, true, 0.15)
	hud.add_float(display + Vector3.UP * (height + 0.5), "眩晕" if duration_ticks > 0 else "打断", Color("#ffe08a"), true)
	if source == self_id or target == self_id:
		audio.play("warrior_stun", 0.0 if source == self_id else -3.0)
	else:
		audio.play_at("warrior_stun", Vector3(display.x, 1.0, display.z), -5.0)
		feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1


func _spawn_skill_quad(mode: int, style: int, center: Vector3, dir: Vector2, half_w: float, half_len: float,
		params: Dictionary, life: float, delay: float, visual: Dictionary) -> void:
	if not vfx_enabled or _skill_fx_mesh == null:
		return
	var node := MeshInstance3D.new()
	node.mesh = _skill_fx_mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = SKILL_FX_SHADER
	var seed_value := float(_fx_counter % 97) * 0.37 + 0.13
	_fx_counter += 1
	material.set_shader_parameter("mode", mode)
	material.set_shader_parameter("style", style)
	material.set_shader_parameter("age", 0.0)
	material.set_shader_parameter("time", _elapsed)
	material.set_shader_parameter("seed", seed_value)
	material.set_shader_parameter("low_quality", 1.0 if low else 0.0)
	var skill_intensity := 1.0
	if _fx_crowded():
		var self_pos := _actor_world(self_id)
		if Vector2(center.x - self_pos.x, center.z - self_pos.z).length() > 8.0:
			skill_intensity = 0.62
	material.set_shader_parameter("intensity", skill_intensity)
	material.set_shader_parameter("tint_a", visual.get("tint_a", Color("#ffb066")))
	material.set_shader_parameter("tint_b", visual.get("tint_b", Color("#fff0c8")))
	material.set_shader_parameter("accent", visual.get("accent", Color("#b8451c")))
	for key: Variant in params.keys():
		if String(key) == "life":
			continue
		material.set_shader_parameter(String(key), params[key])
	node.material_override = material
	var d := dir.normalized() if dir.length_squared() > 0.001 else Vector2(1.0, 0.0)
	var basis := Basis()
	basis.x = Vector3(-d.y, 0.0, d.x) * half_w
	basis.y = Vector3(d.x, 0.0, d.y) * half_len
	basis.z = Vector3(0.0, 1.0, 0.0)
	var height := 0.075 + 0.006 * float(_skill_fx.size() % 4)
	node.transform = Transform3D(basis, Vector3(center.x, center.y + height, center.z))
	node.visible = delay <= 0.0001
	add_child(node)
	_evict_oldest_fx(_skill_fx, _effect_cap(36, 18))
	_skill_fx.append({
		"node": node, "mat": material, "age": 0.0, "life": maxf(0.05, life),
		"delay": maxf(0.0, delay), "seed": seed_value, "mode": mode,
	})


func _spawn_skill_burst(center: Vector3, style: int, radius: float, life: float, visual: Dictionary, sparks: int) -> void:
	var safe_radius := maxf(0.2, radius)
	_spawn_skill_quad(SKILL_FX.MODE_BURST, style, Vector3(center.x, 0.0, center.z), Vector2(1.0, 0.0),
		safe_radius * 1.16, safe_radius * 1.16, {"radius_m": safe_radius, "inner_ratio": 0.2}, life, 0.0, visual)
	if sparks > 0:
		var bursts := clampi(int(ceil(float(sparks) / 7.0)), 1, 2)
		for _i in bursts:
			_spawn_sparks(Vector3(center.x, center.y + 0.75, center.z))


func _spawn_fx_sparks_along(origin: Vector3, dir: Vector2, distance: float, count: int) -> void:
	var bursts := clampi(int(ceil(float(count) / 6.0)), 1, 3)
	for index in bursts:
		var t := (float(index) + 0.5) / float(bursts)
		var point := origin + Vector3(dir.x, 0.0, dir.y) * distance * t + Vector3.UP * 0.75
		_spawn_sparks(point)


func _make_aura_node(style: int, radius: float, visual: Dictionary) -> Dictionary:
	if _skill_fx_mesh == null:
		return {}
	var node := MeshInstance3D.new()
	node.mesh = _skill_fx_mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = SKILL_FX_SHADER
	var seed_value := float(_fx_counter % 97) * 0.37 + 0.21
	_fx_counter += 1
	material.set_shader_parameter("mode", SKILL_FX.MODE_AURA)
	material.set_shader_parameter("style", style)
	material.set_shader_parameter("age", 0.0)
	material.set_shader_parameter("time", _elapsed)
	material.set_shader_parameter("seed", seed_value)
	material.set_shader_parameter("low_quality", 1.0 if low else 0.0)
	material.set_shader_parameter("radius_m", radius)
	material.set_shader_parameter("intensity", 1.0)
	material.set_shader_parameter("tint_a", visual.get("tint_a", Color("#ff8a2a")))
	material.set_shader_parameter("tint_b", visual.get("tint_b", Color("#fff0b0")))
	material.set_shader_parameter("accent", visual.get("accent", Color("#c9310d")))
	if style == SKILL_FX.AURA_TRANCE:
		material.set_shader_parameter("tint_a", Color("#ff5f3a"))
		material.set_shader_parameter("tint_b", Color("#ffd27a"))
		material.set_shader_parameter("accent", Color("#701c0e"))
	node.material_override = material
	var extent := radius * 1.18
	var basis := Basis()
	basis.x = Vector3(0.0, 0.0, 1.0) * extent
	basis.y = Vector3(1.0, 0.0, 0.0) * extent
	basis.z = Vector3(0.0, 1.0, 0.0)
	node.transform = Transform3D(basis, Vector3(0.0, 0.078, 0.0))
	node.visible = false
	add_child(node)
	return {"node": node, "mat": material, "seed": seed_value}


func _sync_self_auras(state: Dictionary) -> void:
	var desired: Dictionary = {}
	if not state.is_empty() and bool(state.get("alive", false)):
		var buffs: Variant = state.get("buffs", [])
		if buffs is Array:
			for buff in buffs:
				if buff is Dictionary and String((buff as Dictionary).get("id", "")) == "buff.fire_blade":
					desired["buff.fire_blade"] = true
		var growth: Variant = state.get("growth", {})
		if growth is Dictionary:
			var toggles: Variant = (growth as Dictionary).get("toggles", {})
			if toggles is Dictionary and bool((toggles as Dictionary).get("skill.battle_trance", false)):
				desired["skill.battle_trance"] = true
	for key: Variant in desired.keys():
		var id := String(key)
		if _self_auras.has(id):
			continue
		var style := SKILL_FX.AURA_FIRE if id == "buff.fire_blade" else SKILL_FX.AURA_TRANCE
		var radius := 0.95 if id == "buff.fire_blade" else 1.25
		var visual := SKILL_FX.visual("skill.fire_sword" if id == "buff.fire_blade" else "skill.battle_trance")
		var entry := _make_aura_node(style, radius, visual)
		if not entry.is_empty():
			_self_auras[id] = entry
	for key: Variant in _self_auras.keys():
		var id := String(key)
		var aura: Dictionary = _self_auras[id]
		var node: MeshInstance3D = aura["node"]
		if is_instance_valid(node):
			node.visible = desired.has(id)


func _update_auras() -> void:
	if _self_auras.is_empty():
		return
	var self_pos := _actor_world(self_id)
	for key: Variant in _self_auras.keys():
		var aura: Dictionary = _self_auras[key]
		var node: MeshInstance3D = aura["node"]
		if not is_instance_valid(node) or not node.visible:
			continue
		node.position = Vector3(self_pos.x, 0.078, self_pos.z)
		var material: ShaderMaterial = aura["mat"]
		material.set_shader_parameter("time", _elapsed + float(aura["seed"]))
		material.set_shader_parameter("intensity", 0.86 + 0.14 * sin(_elapsed * 4.2 + float(aura["seed"])))


func _animate_skill_fx(delta: float) -> void:
	var kept_pending: Array[Dictionary] = []
	for pending in _pending_fx:
		pending["delay"] = float(pending.get("delay", 0.0)) - delta
		if float(pending["delay"]) <= 0.0:
			_launch_skill_impact(pending)
		else:
			kept_pending.append(pending)
	_pending_fx = kept_pending
	var kept: Array[Dictionary] = []
	for entry in _skill_fx:
		var delay := float(entry.get("delay", 0.0))
		var node: MeshInstance3D = entry["node"]
		if delay > 0.0:
			delay = maxf(0.0, delay - delta)
			entry["delay"] = delay
			if delay > 0.0:
				kept.append(entry)
				continue
			if is_instance_valid(node):
				node.visible = true
		var age := float(entry["age"]) + delta / float(entry["life"])
		entry["age"] = age
		if age >= 1.0:
			if is_instance_valid(node):
				node.queue_free()
			continue
		var material: ShaderMaterial = entry["mat"]
		material.set_shader_parameter("age", clampf(age, 0.0, 1.0))
		material.set_shader_parameter("time", _elapsed + float(entry.get("seed", 0.0)))
		kept.append(entry)
	_skill_fx = kept


func _clear_skill_fx() -> void:
	_pending_fx.clear()
	for entry in _skill_fx:
		var node: MeshInstance3D = entry["node"]
		if is_instance_valid(node):
			node.queue_free()
	_skill_fx.clear()
	for key: Variant in _self_auras.keys():
		var aura: Dictionary = _self_auras[key]
		var node: MeshInstance3D = aura["node"]
		if is_instance_valid(node):
			node.queue_free()
	_self_auras.clear()


func _loot_grade(item_id: String, definition: Dictionary) -> int:
	var offer: Dictionary = growth_def.get("exchanges", {}).get(item_id, {})
	if offer.get("rank", "") in ["exclusive", "perfect"]:
		return 4
	if not offer.is_empty() or definition.has("unique_effect"):
		return 3
	match definition.get("rarity", ""):
		"epic": return 2
		"rare": return 1
	return 0


func _relic_reveal_data(item_id: String, definition: Dictionary, offer: Dictionary,
		fight: Dictionary) -> Dictionary:
	var unique: Dictionary = definition.get("unique_effect", {})
	var rank := String(offer.get("rank", ""))
	var quality := "首领专属" if rank == "exclusive" or definition.has("unique_effect") else "极境"
	return {
		"item_id": item_id,
		"name": String(definition.get("display_name", "稀有装备")),
		"quality": quality,
		"boss_name": String(fight.get("name", offer.get("name", "余烬月首领"))),
		"epithet": String(fight.get("epithet", offer.get("location", "余烬月 · 秘境"))),
		"effect_name": String(unique.get("display_name", "极境铭刻")),
		"effect_description": String(unique.get("description", "来自第一大陆首领的专属力量。")),
		"tint": fight.get("tint", HUD.LOOT_COLORS[4]),
		"hot": fight.get("hot", Color("#fff3cf")),
		"tier": int(definition.get("tier", 0)),
	}


func _spawn_relic_rite(point: Vector3, tint: Color, seconds: float) -> void:
	if not vfx_enabled:
		return
	var kept: Array[Node3D] = []
	for rite in _relic_rites:
		if is_instance_valid(rite):
			kept.append(rite)
	_relic_rites = kept
	while _relic_rites.size() >= 4:
		var oldest: Node3D = _relic_rites.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	var rite := BOSS_PRESENTATION.new()
	rite.name = "RelicRite"
	add_child(rite)
	rite.attach_relic(point, tint, low, seconds)
	_relic_rites.append(rite)


func _on_loot(point: Vector3, item_id: String) -> void:
	var definition := _item_def(item_id)
	var grade := _loot_grade(item_id, definition)
	var now := Time.get_ticks_msec()
	var is_relic := grade == 4
	var chained_relic := is_relic and now < _relic_burst_until
	# Common/rare bursts remain rate-limited, but a grade-4 relic can never be
	# swallowed by a preceding lower-grade pickup or by another relic in the
	# same boss death burst.
	if not is_relic and now < _loot_cue_until and grade <= _loot_cue_grade:
		return
	_loot_cue_grade = grade
	_loot_cue_until = now + [130, 220, 380, 650, 950][grade]
	if is_relic:
		_relic_burst_until = now + 1200
	var offer: Dictionary = growth_def.get("exchanges", {}).get(item_id, {})
	var fight := _boss_fight(String(offer.get("boss", "")))
	var boss_tint: Color = fight.get("tint", HUD.LOOT_COLORS[grade])
	var hot: Color = fight.get("hot", Color("#fff3cf"))
	if grade >= 3:
		audio.play("relic", (0.0 if not chained_relic else -2.0) if grade == 4 else -3.5)
	else:
		audio.play("loot", -5.0 if grade < 2 else -1.0)
	if grade == 0:
		return
	var tint: Color = HUD.LOOT_COLORS[grade]
	if is_relic:
		tint = boss_tint
	_spawn_ring(point, tint, 0.24, 1.1 + 0.4 * grade, 0.38, true, 0.14)
	if grade >= 2:
		_spawn_sparks(point + Vector3.UP * 0.18)
	if grade == 4:
		_spawn_ring(point, hot, 1.55, 0.26, 0.72, false, 0.12)
		_spawn_ring(point, tint, 0.48, 2.35, 0.82, true, 0.26)
		_spawn_sparks(point + Vector3.UP * 0.55)
		_spawn_relic_rite(point, tint, 1.7 if chained_relic else 2.75)
		var quality := "首领专属" if definition.has("unique_effect") else "极境"
		if chained_relic:
			hud.add_banner(quality + "  ·  " + String(definition.display_name), tint, 1.45)
		elif hud.has_method("show_relic_reveal"):
			hud.show_relic_reveal(_relic_reveal_data(item_id, definition, offer, fight), 3.35)
		else:
			hud.add_banner(quality + "  ·  " + String(definition.display_name), tint, 1.65)


func _monster_title(config: Dictionary, state: Dictionary) -> String:
	var title := String(config.get("display_name", "魔物"))
	match state.get("rank", ""):
		"rare": return "稀有·" + title
		"elite": return "精英·" + title
	return title


func _item_tint(rarity: String) -> Color:
	if rarity == "epic":
		return EPIC
	return RARE if rarity == "rare" else Color("#f3cd7c")


func _on_pickup(point: Vector3, item_id: String, _drop_id: String, reason: String) -> void:
	var definition := _item_def(item_id)
	var rarity := String(definition.get("rarity", "common"))
	var tint := _item_tint(rarity)
	var name := String(definition.get("display_name", "武器"))
	var self_display := _actor_world(self_id)
	if reason == "duplicate":
		hud.add_float(self_display + Vector3.UP * 2.25, "行囊已确认 · %s" % name, Color("#c8b79b"))
		audio.play("tap")
		return
	hud.add_float(self_display + Vector3.UP * 2.25, "获得 · %s" % name, tint)
	audio.play("pickup")
	_spawn_ring(Vector3(point.x, 0.0, point.z), tint, 1.35, 0.3, 0.36, false, 0.4)
	_spawn_sparks(Vector3(point.x, 0.85, point.z))


func _on_equip(source: String, item_id: String) -> void:
	var definition := _item_def(item_id)
	var rarity := String(definition.get("rarity", "common"))
	var tint := _item_tint(rarity)
	var name := String(definition.get("display_name", "武器"))
	if source == self_id:
		var self_display := _actor_world(self_id)
		hud.add_float(self_display + Vector3.UP * 2.25, "已穿戴 · %s" % name, tint)
		_spawn_ring(Vector3(self_display.x, 0.0, self_display.z), tint, 0.8, 1.9, 0.4, true)
		audio.play("ready", -3.0)
	elif players.has(source):
		var display: Vector3 = players[source]["display"]
		var height: float = players[source]["actor"].height_m
		hud.add_float(display + Vector3.UP * (height + 0.45), "换装", Color("#8ee6d1"))


func _on_unequip(source: String, item_id: String, _slot: String) -> void:
	var definition := _item_def(item_id)
	var name := String(definition.get("display_name", "装备"))
	if source == self_id:
		var self_display := _actor_world(self_id)
		hud.add_float(self_display + Vector3.UP * 2.25, "已卸下 · %s" % name, Color("#c8b79b"))
		audio.play("cancel", -4.0)
	elif players.has(source):
		var display: Vector3 = players[source]["display"]
		var height: float = players[source]["actor"].height_m
		hud.add_float(display + Vector3.UP * (height + 0.45), "换装", Color("#8ee6d1"))


func _on_levelup(source: String, level: int) -> void:
	if source == self_id:
		var self_display := _actor_world(self_id)
		hud.add_float(self_display + Vector3.UP * 2.3, "升级！Lv.%d" % level, Color("#f3cd7c"), true)
		hud.add_banner("等级提升 · Lv.%d" % level, Color("#f3cd7c"), 2.2)
		_spawn_ring(Vector3(self_display.x, 0.0, self_display.z), Color("#f3cd7c"), 1.4, 7.5, 0.85, true, 0.35)
		_spawn_sparks(self_display + Vector3.UP * 1.1)
		audio.play("levelup")
	elif players.has(source):
		var display: Vector3 = players[source]["display"]
		var height: float = players[source]["actor"].height_m
		hud.add_float(display + Vector3.UP * (height + 0.55), "升级", Color("#f3cd7c"))


func _actor_world(id: String) -> Vector3:
	if players.has(id):
		return players[id]["display"]
	if monsters.has(id):
		return monsters[id]["display"]
	return Vector3.ZERO


func _on_swing(source: String, target: String, _point: Vector3, aim: Vector2) -> void:
	if not players.has(source):
		return
	if source == self_id and not target.is_empty() and monsters.has(target):
		_focus_id = target
	var entry: Dictionary = players[source]
	var display: Vector3 = entry["display"]
	var dir := aim
	if dir.length_squared() < 0.01 and players.has(source):
		dir = entry.get("facing", Vector2(1, 0))
	if dir.length_squared() > 0.01:
		dir = dir.normalized()
		if not entry.has("locked_facing"):
			entry["locked_facing"] = dir
		entry["facing"] = entry["locked_facing"]
	else:
		dir = Vector2(1, 0)
	# VFX only: the Attack Cycle itself was started from the snapshot transition
	# (_update_player_transition -> actor.begin_attack_cycle), so events can never
	# restart or double-play the swing animation.
	var profile: Dictionary = entry.get("attack_profile", {})
	if profile.is_empty() or String(profile.get("skill_id", "")) != "":
		var state: Dictionary = entry.get("state", {})
		var rules: Dictionary = combat_def.get("player", {})
		profile = ATTACK_CATALOG.profile_for("", {}, int(rules.get("swing_ticks", 18)),
			int(rules.get("impact_ticks", 4)), 0, int(state.get("swing_total", 0)), int(state.get("swing_impact", 0)))
	var weapon := _weapon_profile_for(source)
	var colors := [weapon.get("tint_a", Color("#ffb066")), weapon.get("tint_b", Color("#fff2cc")),
		weapon.get("accent", Color("#b8451c"))]
	# Fire-blade imbue recolours the next basic swing and adds fire spark feedback.
	var burning_blade := _has_fire_blade(entry)
	entry["burning_swing"] = burning_blade
	if burning_blade:
		colors = [Color("#ff8a2e"), Color("#ffe6a0"), Color("#b2330f")]
	var impact_delay := float(profile.get("impact_s", 0.2))
	var window := ATTACK_CATALOG.blade_trail_window(profile, weapon)
	var trailed := _player_blade_trail(entry, colors, float(window["duration_s"]),
		float(window["intensity"]), float(window["life_s"]), impact_delay, float(window["start_s"]))
	if not trailed:
		_schedule_trail({
			"kind": "arc", "origin": Vector3(display.x, 0.0, display.z), "dir": dir,
			"half_angle": float(weapon.get("trail_half_angle", 1.16)),
			"range": float(weapon.get("trail_range", 1.95)),
			"width": float(weapon.get("trail_width", 0.52)),
			"life": float(weapon.get("trail_life", 0.26)),
			"tilt": float(weapon.get("trail_tilt", 0.22)),
			"flip": 0.0, "colors": colors, "intensity": 1.0,
			"delay": float(window["start_s"]), "height": 1.08,
		})
	var origin := Vector3(display.x, 1.05, display.z)
	if source == self_id:
		audio.play("swing")
	else:
		audio.play_at("swing", origin, -4.0)
		feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1


func _has_fire_blade(entry: Dictionary) -> bool:
	var state: Dictionary = entry.get("state", {})
	var buffs: Variant = state.get("buffs", [])
	if buffs is Array:
		for buff: Variant in buffs:
			if buff is Dictionary and String((buff as Dictionary).get("id", "")) == "buff.fire_blade":
				return true
	return false


func _on_hit(source: String, target: String, amount: int, point: Vector3, crit := false,
		skill_id := "", reason := "") -> void:
	var display := point
	var height := 1.2
	var source_entry: Dictionary = players.get(source, {})
	var weapon := _weapon_profile_for(source)
	var burning_hit := reason == "fire_blade" or (skill_id.is_empty() and bool(source_entry.get("burning_swing", false)))
	var pursuit_hit := reason == "crit_pursuit"
	var retort_hit := reason == "night_retort"
	var school_finisher := pursuit_hit or retort_hit
	if skill_id.is_empty() and reason in ["", "formation", "front_guard"]:
		source_entry["burning_swing"] = false
	var feedback := FEEL.hit_feedback(skill_id, crit or school_finisher, weapon)
	var recoil_amount := float(feedback.recoil)
	if burning_hit:
		recoil_amount *= 1.18
	if pursuit_hit:
		recoil_amount *= 1.34
	elif retort_hit:
		recoil_amount *= 1.25
	if skill_id == "skill.sky_cleave":
		recoil_amount *= 1.45
	elif skill_id == "skill.sun_chase":
		recoil_amount *= 1.28
	elif skill_id == "skill.half_moon":
		recoil_amount *= 1.12
	elif reason == "splash":
		recoil_amount *= 0.5
	if monsters.has(target):
		var entry: Dictionary = monsters[target]
		display = entry["display"]
		height = float(entry["actor"].height_m)
		var monster_actor = entry["actor"]
		monster_actor.kick_recoil(recoil_amount)
		var monster_state := String((entry.get("state", {}) as Dictionary).get("state", ""))
		if not monster_actor.dead and monster_state != "windup" and float(monster_actor.action_lock) <= 0.05:
			monster_actor.play_oneshot("hit", 1.0, 0.22)
	elif players.has(target):
		var target_entry: Dictionary = players[target]
		display = target_entry["display"]
		height = float(target_entry["actor"].height_m)
		target_entry["actor"].kick_recoil(recoil_amount)
	else:
		display = _actor_world(target)
	var tint := Color("#ffb45c") if crit else Color("#f3cd7c")
	if pursuit_hit:
		tint = Color("#ffd166")
	elif retort_hit:
		tint = Color("#a8e8ff")
	if burning_hit or skill_id in ["skill.fire_sword", "skill.sun_chase", "skill.flame_wheel"]:
		tint = Color("#ff9b54")
	elif skill_id == "skill.moon_cleave":
		tint = Color("#cdb8ff")
	elif skill_id == "skill.sky_cleave":
		tint = Color("#ffe6a8")
	var hit_text := "-%d" % amount
	if pursuit_hit:
		hit_text = "赤潮追击 -%d" % amount
	elif retort_hit:
		hit_text = "守誓反击 -%d" % amount
	elif crit:
		hit_text = "暴击 -%d" % amount
	elif reason == "splash":
		hit_text = "溅射 -%d" % amount
	if source == self_id and reason in ["formation", "front_guard"]:
		hit_text = ("护阵 " if reason == "formation" else "格挡 ") + hit_text
		tint = Color("#adcce2")
	var suppress_noise := _fx_crowded() and source != self_id and target != _focus_id \
		and players.has(source) and monsters.has(target) and not crit and skill_id.is_empty() and reason in ["", "formation", "front_guard"]
	if not suppress_noise:
		hud.add_float(display + Vector3.UP * (height + 0.35), hit_text, tint, crit or school_finisher)
	var colors := _skill_trail_colors(skill_id) if not skill_id.is_empty() else [
		weapon.get("tint_a", Color("#ffb066")), weapon.get("tint_b", Color("#fff2cc")),
		weapon.get("accent", Color("#b8451c"))]
	if burning_hit:
		colors = [Color("#ff8a2e"), Color("#ffe6a0"), Color("#b2330f")]
	var impact_point := Vector3(display.x, height * 0.62, display.z)
	_spawn_impact_flash(impact_point, colors, 0.62 + 0.46 * float(feedback.flash),
		0.31 if school_finisher else (0.27 if crit else 0.22),
		1.22 if school_finisher else (1.0 + (0.18 if crit else 0.0)),
		_elapsed * 5.3 + float(_debug_events.size()))
	var direction := Vector2(1, 0)
	if players.has(source):
		var source_pos := _actor_world(source)
		var delta := Vector2(display.x - source_pos.x, display.z - source_pos.z)
		if delta.length_squared() > 0.0001:
			direction = delta.normalized()
	if source == self_id:
		_hitstop_request(float(feedback.hitstop))
		if players.has(source):
			var attacker: Variant = players[source].get("actor")
			if attacker != null and is_instance_valid(attacker) and attacker.has_method("freeze_animation_at_impact"):
				attacker.freeze_animation_at_impact(float(feedback.hitstop))
			elif attacker != null and is_instance_valid(attacker) and attacker.has_method("freeze_animation"):
				attacker.freeze_animation(float(feedback.hitstop))
		_kick_camera(direction, minf(0.13 if school_finisher else 0.1, float(feedback.shake) * (1.12 if school_finisher else 1.0)),
			float(feedback.zoom) * (1.12 if school_finisher else 1.0))
		audio.play("hit", (1.0 if crit else 0.0) + (1.5 if school_finisher else 0.0) + (-4.0 if reason == "splash" else 0.0))
	elif players.has(source):
		audio.play_at("hit", impact_point, -3.0 + (1.0 if crit else 0.0) + (1.5 if school_finisher else 0.0) + (-4.0 if reason == "splash" else 0.0))
		feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1
	else:
		audio.play("hit", (1.0 if crit else 0.0) + (1.5 if school_finisher else 0.0)
			+ (-4.0 if reason == "splash" else 0.0))
	var spark_waves := 1 + (1 if crit else 0)
	if school_finisher:
		spark_waves += 1
	if burning_hit:
		spark_waves += 1
	if skill_id in ["skill.sky_cleave", "skill.sun_chase", "skill.wild_charge", "skill.half_moon"]:
		spark_waves += 1
	if low:
		spark_waves = maxi(1, spark_waves - 1)
	for _wave in spark_waves:
		_spawn_sparks(display + Vector3.UP * height * 0.55)
	if source == self_id and monsters.has(target):
		_focus_id = target


func _on_hurt(target: String, amount: int) -> void:
	if players.has(target):
		var entry: Dictionary = players[target]
		var display: Vector3 = entry["display"]
		var actor = entry["actor"]
		var height: float = actor.height_m
		var can_flinch: bool = float(actor.action_lock) <= 0.05 and int(entry.get("state", {}).get("swing", 0)) == 0
		entry["hurt_at"] = _elapsed
		entry["combat_until"] = _elapsed + 2.5
		var max_hp := maxi(1, int(entry.get("state", {}).get("max_hp", 120)))
		var heavy: bool = amount * 100 >= max_hp * 15 and actor.has_action("knockback")
		var flinch_action := "knockback" if heavy else "hit"
		var flinch_hold := 0.34 if heavy else 0.26
		if target == self_id:
			hud.note_hurt()
			_shake_camera(0.12 if not heavy else 0.18)
			_hitstop_request(0.036 if not heavy else 0.05)
			_kick_camera(Vector2.ZERO, 0.0, 0.035)
			audio.play("hurt")
			if can_flinch:
				actor.play_oneshot(flinch_action, 1.0, flinch_hold)
				actor.freeze_animation(0.05)
		else:
			actor.kick_recoil(0.85)
			if can_flinch:
				actor.play_oneshot(flinch_action, 1.0, flinch_hold)
				actor.freeze_animation(0.05)
			audio.play_at("hurt", display + Vector3.UP * height * 0.7, -2.0)
			feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1
		hud.add_float(display + Vector3.UP * (height + 0.5), "-%d" % amount, Color("#ff6f5c"), true)


func _on_death(source: String, _target: String) -> void:
	if monsters.has(source):
		var entry: Dictionary = monsters[source]
		if not _boss_fight(String(entry.get("template", ""))).is_empty() \
				and entry.get("actor") != null and entry.actor.has_method("start_boss_death"):
			_begin_boss_death(entry, true)
			return
		var display: Vector3 = entry["display"]
		audio.play_at("death", display + Vector3.UP * 0.6, 0.0)
		feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1
		var rank := String(entry.state.get("rank", ""))
		var result := "稀有猎杀" if rank == "rare" else ("精英击破" if rank == "elite" else "击倒")
		hud.add_float(display + Vector3.UP * 1.5, result, Color("#f3cd7c"), true)
	elif players.has(source):
		if source == self_id:
			audio.play("death")
			_focus_id = ""
		else:
			var display: Vector3 = players[source]["display"]
			audio.play_at("death", display + Vector3.UP * 0.7, -2.0)
			feel_stats["spatial_audio"] = int(feel_stats["spatial_audio"]) + 1


func _on_respawn(source: String) -> void:
	if source == self_id:
		audio.play("clear", -4.0)
		hud.add_banner("重返营地 · 余烬未熄", Color("#f3cd7c"), 1.8)
		audio.reset_footsteps()
		_focus_id = ""
	elif not monsters.has(source) and players.has(source):
		hud.add_banner("同行者已重返营地", Color("#8ee6d1"), 1.6)


func _spawn_slash(position_xz: Vector3, direction: Vector2, scale_value := 1.95, colors: Array = []) -> void:
	if not vfx_enabled:
		return
	var node := MeshInstance3D.new()
	node.mesh = _slash_mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = SLASH_SHADER
	material.set_shader_parameter("age", 0.0)
	if colors.size() >= 3:
		material.set_shader_parameter("tint_a", colors[0])
		material.set_shader_parameter("tint_b", colors[1])
		material.set_shader_parameter("accent", colors[2])
	node.material_override = material
	node.position = Vector3(position_xz.x, 0.085, position_xz.z)
	node.rotation = Vector3(-PI / 2.0, atan2(direction.x, direction.y), 0.0)
	node.scale = Vector3(scale_value, scale_value, scale_value)
	add_child(node)
	_evict_oldest_fx(_slashes, _effect_cap(20, 10))
	_slashes.append({"node": node, "material": material, "age": 0.0})


func _spawn_sparks(point: Vector3) -> void:
	if not vfx_enabled:
		return
	var spawned := 0
	var limit := 4 if _fx_crowded() else 7
	for entry in _sparks:
		if spawned >= limit:
			break
		if bool(entry["active"]):
			continue
		_fx_counter += 1
		var angle := float(_fx_counter) * 2.39996
		var vertical := 0.4 + float(_fx_counter % 5) * 0.18
		entry["velocity"] = Vector3(cos(angle) * (1.4 + float(_fx_counter % 3) * 0.3), vertical, sin(angle) * (1.4 + float(_fx_counter % 4) * 0.25))
		entry["age"] = 0.0
		entry["life"] = 0.26
		entry["position"] = point
		entry["rotation"] = Vector3(0.4 * float(_fx_counter % 5), angle, 0.5 * float(_fx_counter % 3))
		entry["scale"] = 1.0
		entry["active"] = true
		spawned += 1


func _shake_camera(amount: float) -> void:
	if not hud.screen_shake or camera_rig == null:
		return
	camera_rig.add_shake(amount)


func _process(delta: float) -> void:
	if not _configured:
		return
	_elapsed += delta
	_drive_input()
	# Hit-stop slows only the local presentation layer for a few frames; the
	# network/input pumps and camera feedback continue on real time.
	var motion_delta := delta
	if _hitstop > 0.0:
		_hitstop = maxf(0.0, _hitstop - delta)
		motion_delta = delta * 0.05
	_animate_entities(motion_delta)
	_animate_portals()
	_animate_waypoints()
	_animate_fx(motion_delta)
	_animate_feel_fx(delta, motion_delta)
	_update_camera(delta)
	_update_hud(delta)


func _drive_input() -> void:
	if not online:
		connection.move_intent = Vector2.ZERO
		connection.attack_held = false
		_last_attack_press = hud.attack_press_count
		return
	if (hud.input_blocked() and not hud.side_window_open()) or hud.dialogue_visible:
		connection.move_intent = Vector2.ZERO
		connection.attack_held = false
		_last_attack_press = hud.attack_press_count
		return
	if hud.attack_press_count != _last_attack_press:
		_last_attack_press = hud.attack_press_count
		connection.request_attack()
	var move: Vector2 = hud.move_vector()
	if move.length_squared() < 0.0001 and not hud.input_blocked():
		move = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if move.length_squared() > 1.0:
		move = move.normalized()
	var cos_az := cos(_azimuth)
	var sin_az := sin(_azimuth)
	var world_move := Vector2(cos_az * move.x + sin_az * move.y, -sin_az * move.x + cos_az * move.y)
	var self_alive := true
	if players.has(self_id):
		self_alive = bool(players[self_id]["state"].get("alive", true))
	connection.move_intent = world_move if self_alive else Vector2.ZERO
	connection.attack_held = hud.attack_down and self_alive and not hud.input_blocked()


func _animate_entities(delta: float) -> void:
	var blend := 1.0 - exp(-18.0 * delta)
	for id: String in players:
		var entry: Dictionary = players[id]
		var actor = entry["actor"]
		var target_xz: Vector2 = entry["target"]
		var goal := Vector3(target_xz.x, 0.0, target_xz.y)
		var display: Vector3 = entry["display"]
		var previous: Vector3 = entry["prev_display"]
		if display.distance_to(goal) > 1.5:
			display = goal
		else:
			display = display.lerp(goal, blend)
		var moved := display.distance_to(previous)
		entry["prev_display"] = display
		entry["display"] = display
		actor.position = display
		var state: Dictionary = entry["state"]
		var alive: bool = bool(state.get("alive", true))
		var swing := int(state.get("swing", 0))
		if alive and not actor.dead:
			if swing > 0:
				# Facing is snapped once at cast start (locked_facing) and held for
				# the whole Wind-up/Strike/Recovery cycle; snapshot aim cannot twist
				# an in-flight cut mid-swing.
				if not entry.has("locked_facing"):
					var aim := Vector2(float(state.get("aim_x", 0.0)), float(state.get("aim_z", 0.0)))
					entry["locked_facing"] = aim.normalized() if aim.length_squared() > 0.01 else entry.get("facing", Vector2(1, 0))
				entry["facing"] = entry["locked_facing"]
				actor.snap_facing(entry["facing"])
				if String(state.get("skill", "")) == "skill.wild_charge":
					var ghost_timer := float(entry.get("dash_ghost_timer", 0.0)) - delta
					if ghost_timer <= 0.0:
						ghost_timer = 0.085
						_spawn_afterimage(id, Color("#ffd39a"), 0.26)
					entry["dash_ghost_timer"] = ghost_timer
				else:
					entry["dash_ghost_timer"] = 0.0
			else:
				entry["dash_ghost_timer"] = 0.0
				entry.erase("locked_facing")
				if moved > 0.004:
					var velocity := Vector2(display.x - previous.x, display.z - previous.z)
					if velocity.length_squared() > 1e-8:
						entry["facing"] = velocity.normalized()
						actor.face(entry["facing"], delta, 16.0)
					var move_time := float(entry.get("move_time", 0.0)) + delta
					entry["move_time"] = move_time
					var move_action := "run" if move_time >= 0.22 and actor.has_action("run") else "move"
					if not actor.has_action(move_action):
						move_action = "move"
					actor.play_loop(move_action, 1.0)
				else:
					entry["move_time"] = 0.0
					var combat_window := float(entry.get("combat_until", -99.0))
					var in_combat := _elapsed <= combat_window or not String(state.get("target", "")).is_empty()
					var idle_action := "combat_idle" if in_combat and actor.has_action("combat_idle") else "idle"
					# A large aim change while planted plays the short pivot clip.
					var aim := Vector2(float(state.get("aim_x", 0.0)), float(state.get("aim_z", 0.0)))
					if actor.action_lock <= 0.0 and not actor.attack_active and aim.length_squared() > 0.01 and actor.has_action("turn"):
						var aim_dir := aim.normalized()
						if entry["facing"].angle_to(aim_dir) > 1.15:
							entry["facing"] = aim_dir
							actor.snap_facing(aim_dir)
							actor.play_oneshot("turn", 1.2, 0.18)
					actor.play_loop(idle_action, 1.0)
		var offset := 0.0 if id == self_id else -6.0
		audio.track(id, display, alive, offset)
	for id: String in monsters:
		var entry: Dictionary = monsters[id]
		var actor = entry["actor"]
		var target_xz: Vector2 = entry["target"]
		var goal := Vector3(target_xz.x, 0.0, target_xz.y)
		var display: Vector3 = entry["display"]
		var previous: Vector3 = entry["prev_display"]
		if display.distance_to(goal) > 1.5:
			display = goal
		else:
			display = display.lerp(goal, blend)
		var moved := display.distance_to(previous)
		entry["prev_display"] = display
		entry["display"] = display
		actor.position = display
		var state: Dictionary = entry["state"]
		var monster_state := String(state.get("state", "idle"))
		if monster_state != "dead" and not actor.dead:
			if monster_state == "windup":
				var aim := Vector2(float(state.get("aim_x", 1.0)), float(state.get("aim_z", 0.0)))
				if aim.length_squared() > 0.01:
					entry["facing"] = aim.normalized()
					actor.face(entry["facing"], delta, 18.0)
			elif moved > 0.003:
				var velocity := Vector2(display.x - previous.x, display.z - previous.z)
				if velocity.length_squared() > 1e-8:
					entry["facing"] = velocity.normalized()
					actor.face(entry["facing"], delta, 12.0)
				actor.play_loop("move", 1.15)
			else:
				actor.play_loop("idle", 1.0)
		var indicator: MeshInstance3D = entry["telegraph"]
		var ring_indicator: MeshInstance3D = entry["telegraph_ring"]
		var warning := int(state.get("warning", 0))
		var show: bool = monster_state == "windup" and warning > 0 and not bool(actor.dead)
		indicator.visible = false
		ring_indicator.visible = false
		if show:
			var total := float(state.get("warning_total", 0))
			if total <= 0.0:
				total = float(entry["telegraph_ticks"])
			var progress := 1.0 - clampf(float(warning) / total, 0.0, 1.0)
			var telegraph_data: Dictionary = entry["config"].get("telegraph", {})
			var shape := String(state.get("shape", "cone"))
			var radius := float(state.get("radius_m", 0.0))
			if shape == "ring":
				if radius <= 0.0:
					radius = float(telegraph_data.get("radius_m", 2.4))
				var ring_material: ShaderMaterial = entry["telegraph_ring_mat"]
				ring_material.set_shader_parameter("radius_m", radius)
				ring_material.set_shader_parameter("progress", progress)
				ring_material.set_shader_parameter("opacity", 1.0)
				var direction := Vector2(float(state.get("aim_x", 1.0)), float(state.get("aim_z", 0.0)))
				var center := Vector2(float(state.x), float(state.z)) + direction * float(state.get("offset", 0.0))
				ring_material.set_shader_parameter("attack_aim", direction)
				ring_material.set_shader_parameter("pattern", maxi(0, PATTERNS.find(state.get("pattern", ""))))
				ring_indicator.position = Vector3(center.x, 0.065, center.y)
				ring_indicator.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
				ring_indicator.scale = Vector3(radius, radius, radius)
				ring_indicator.visible = true
			else:
				if radius <= 0.0:
					radius = float(telegraph_data.get("radius_m", 1.6))
				var material: ShaderMaterial = entry["telegraph_mat"]
				material.set_shader_parameter("radius_m", radius)
				material.set_shader_parameter("half_angle_rad", deg_to_rad(float(telegraph_data.get("half_angle_deg", 32.0))))
				material.set_shader_parameter("progress", progress)
				material.set_shader_parameter("opacity", 1.0)
				var aim := Vector2(float(state.get("aim_x", 1.0)), float(state.get("aim_z", 0.0)))
				if aim.length_squared() < 1e-6:
					aim = Vector2(1, 0)
				indicator.position = Vector3(display.x, 0.065, display.z)
				indicator.rotation = Vector3(-PI / 2.0, atan2(aim.x, aim.y), 0.0)
				indicator.scale = Vector3(radius, radius, radius)
				indicator.visible = true


func _animate_fx(delta: float) -> void:
	var visible_sparks := 0
	for entry in _sparks:
		if not bool(entry["active"]):
			continue
		var age := float(entry["age"]) + delta
		entry["age"] = age
		if age >= float(entry["life"]):
			entry["active"] = false
			continue
		var velocity: Vector3 = entry["velocity"]
		velocity.y -= 4.5 * delta
		entry["velocity"] = velocity
		var position: Vector3 = entry["position"] + velocity * delta
		entry["position"] = position
		var scale_value := maxf(0.05, 1.0 - age / float(entry["life"]))
		entry["scale"] = scale_value
		if _spark_multimesh != null:
			var rotation: Vector3 = entry["rotation"]
			var basis := Basis.from_euler(rotation).scaled(Vector3.ONE * scale_value)
			_spark_multimesh.set_instance_transform(visible_sparks, Transform3D(basis, position))
		visible_sparks += 1
	if _spark_multimesh != null:
		_spark_multimesh.visible_instance_count = visible_sparks
	var kept: Array[Dictionary] = []
	for entry in _slashes:
		var age := float(entry["age"]) + delta / SLASH_LIFE
		entry["age"] = age
		var node: MeshInstance3D = entry["node"]
		if age >= 1.0:
			if is_instance_valid(node):
				node.queue_free()
			continue
		var material: ShaderMaterial = entry["material"]
		material.set_shader_parameter("age", age)
		kept.append(entry)
	_slashes = kept
	var kept_rings: Array[Dictionary] = []
	for ring in _rings:
		var age := float(ring["age"]) + delta / float(ring["life"])
		ring["age"] = age
		var node: MeshInstance3D = ring["node"]
		if age >= 1.0:
			if is_instance_valid(node):
				node.queue_free()
			continue
		var t := clampf(age, 0.0, 1.0)
		var eased := 1.0 - pow(1.0 - t, 2.2)
		var scale_value := lerpf(float(ring["start_scale"]), float(ring["end_scale"]), eased)
		if is_instance_valid(node):
			node.scale = Vector3(scale_value, scale_value, scale_value)
		var material: ShaderMaterial = ring["mat"]
		material.set_shader_parameter("pulse", t if bool(ring["pulse"]) else 0.0)
		material.set_shader_parameter("opacity", 1.0 - smoothstep(0.55, 1.0, t))
		kept_rings.append(ring)
	_rings = kept_rings
	if audio != null and _self_prev.size() > 0:
		var active := false
		for entry in monsters.values():
			var state: Dictionary = entry["state"]
			var kind := String(state.get("state", "idle"))
			if int(state.get("hp", 0)) > 0 and kind in ["chase", "windup", "recover", "return"]:
				active = true
				break
		if int(_self_prev.get("swing", 0)) > 0:
			active = true
		if active != _combat_active:
			_combat_active = active
			audio.set_combat(active)
	_animate_skill_fx(delta)
	_update_auras()


func _update_camera(delta: float) -> void:
	if camera == null or camera_rig == null:
		return
	var self_display := _actor_world(self_id)
	var focus := Vector3(self_display.x, 0.0, self_display.z)
	var nearby := 0
	for id: String in players:
		if id == self_id:
			continue
		var p: Vector3 = players[id]["display"]
		if Vector2(p.x - self_display.x, p.z - self_display.z).length() <= 7.0:
			nearby += 1
	for id: String in monsters:
		var entry: Dictionary = monsters[id]
		var state: Dictionary = entry["state"]
		if int(state.get("hp", 0)) <= 0:
			continue
		var m: Vector3 = entry["display"]
		if Vector2(m.x - self_display.x, m.z - self_display.z).length() <= 7.0:
			nearby += 1
	var crowded := nearby >= 2
	var target_point: Variant = Vector2.INF
	if not _focus_id.is_empty():
		if monsters.has(_focus_id):
			var mpos: Vector3 = monsters[_focus_id]["display"]
			target_point = Vector2(mpos.x, mpos.z)
		elif players.has(_focus_id):
			var ppos: Vector3 = players[_focus_id]["display"]
			target_point = Vector2(ppos.x, ppos.z)
	var allow_shake: bool = hud == null or hud.screen_shake
	camera_rig.update_camera(delta, focus, crowded, target_point, _viewport_size(), allow_shake)
	_azimuth = camera_rig.azimuth_rad
	_update_gate_cutaway(delta)
	_update_occlusion_cutaway()
	_update_visibility_budget(delta)


func _update_occlusion_cutaway() -> void:
	if camera_rig == null or _cutaway_materials.is_empty():
		return
	var focus := _actor_world(self_id)
	_cutaway_focus = Vector2(focus.x, focus.z)
	var dir := Vector2(sin(camera_rig.azimuth_rad), cos(camera_rig.azimuth_rad))
	for material in _cutaway_materials:
		material.set_shader_parameter("focus_xz", _cutaway_focus)
		material.set_shader_parameter("camera_dir_xz", dir)
		material.set_shader_parameter("hero_height_m", 1.86)
		material.set_shader_parameter("camera_tan", tan(camera_rig.pitch_rad))
		material.set_shader_parameter("cutout_radius_m", camera_rig.cutaway_radius)
		material.set_shader_parameter("cutout_cone", camera_rig.cutaway_cone)
		material.set_shader_parameter("cutout_reach_m", camera_rig.cutaway_reach)
		material.set_shader_parameter("cutout_strength", camera_rig.cutaway_strength)


func _living_unit_count() -> int:
	var total := players.size() - 1
	for id: String in monsters:
		if int(monsters[id]["state"].get("hp", 0)) > 0:
			total += 1
	return maxi(0, total)


func _update_visibility_budget(delta: float) -> void:
	if camera_rig == null:
		return
	_visibility_timer += delta
	if _visibility_timer < 0.16:
		return
	_visibility_timer = 0.0
	var viewport_height := _viewport_size().y
	var hero_px: float = camera_rig.projected_hero_height_px(viewport_height)
	var far_lod: bool = low or hero_px < float(camera_rig.lod0_min_pixel_height)
	_far_lod_active = far_lod
	_crowd_count = _living_unit_count()
	if hud != null:
		hud.set_crowd_count(_crowd_count)
	var self_display := _actor_world(self_id)
	var shadow_radius := 7.5
	for id: String in players:
		var entry: Dictionary = players[id]
		var actor = entry["actor"]
		if actor == null or not is_instance_valid(actor):
			continue
		var priority := id == self_id or id == _focus_id
		var p: Vector3 = entry["display"]
		var near := Vector2(p.x - self_display.x, p.z - self_display.z).length() <= shadow_radius
		actor.set_crowd_lod(low or (far_lod and not priority), not low and (priority or near))
	for id: String in monsters:
		var entry: Dictionary = monsters[id]
		var actor = entry["actor"]
		if actor == null or not is_instance_valid(actor):
			continue
		var state: Dictionary = entry["state"]
		var warning := int(state.get("warning", 0))
		var priority: bool = id == _focus_id or warning > 0 or entry["config"].has("boss")
		var m: Vector3 = entry["display"]
		var near := Vector2(m.x - self_display.x, m.z - self_display.z).length() <= shadow_radius
		actor.set_crowd_lod(low or (far_lod and not priority), not low and (priority or near))
	for id: String in _npc_nodes:
		var node_entry: Dictionary = _npc_nodes[id]
		var actor = node_entry.get("actor")
		if actor == null or not is_instance_valid(actor):
			continue
		var pos: Vector3 = actor.position
		var near := Vector2(pos.x - self_display.x, pos.z - self_display.z).length() <= shadow_radius
		actor.set_crowd_lod(low, not low and near)


func _update_gate_cutaway(delta: float) -> void:
	if gate_node == null or gate_materials.is_empty():
		return
	var self_display := _actor_world(self_id)
	var relative := _gate_position - Vector2(self_display.x, self_display.z)
	var to_camera := Vector2(sin(_azimuth), cos(_azimuth))
	var screen_right := Vector2(cos(_azimuth), -sin(_azimuth))
	var depth := relative.dot(to_camera)
	var lateral := absf(relative.dot(screen_right))
	var occluded := depth > -0.2 and depth < 4.4 and lateral < 1.9 + maxf(depth, 0.0) * 0.16
	var target_alpha := 0.22 if occluded else 1.0
	if absf(target_alpha - gate_alpha) < 0.01:
		return
	gate_alpha = move_toward(gate_alpha, target_alpha, delta * 6.0)
	var faded := gate_alpha < 0.999
	for material in gate_materials:
		var tint := material.albedo_color
		tint.a = gate_alpha
		material.albedo_color = tint
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if faded else BaseMaterial3D.TRANSPARENCY_DISABLED
	if gate_node != null:
		for child in gate_node.find_children("*", "MeshInstance3D", true, false):
			var instance := child as MeshInstance3D
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if faded else GeometryInstance3D.SHADOW_CASTING_SETTING_ON

func _update_hud(_delta: float) -> void:
	var self_display := _actor_world(self_id)
	var facing := Vector2(1, 0)
	if players.has(self_id):
		facing = players[self_id].get("facing", facing)
	var self_state: Dictionary = connection.combat_players.get(self_id, {})
	var self_xz := Vector2(self_display.x, self_display.z)
	if not self_state.is_empty():
		hud.set_self_state(self_state, _self_swing_max_for(self_state),
			int(combat_def.get("player", {}).get("respawn_ticks", 60)),
			self_xz, facing, _point_in_polygon(self_xz.x, self_xz.y, _safe_polygon))
	var views: Array[Dictionary] = []
	var nearest_id := ""
	var nearest_distance := INF
	for id: String in monsters:
		var entry: Dictionary = monsters[id]
		var state: Dictionary = entry["state"]
		var display: Vector3 = entry["display"]
		var distance := Vector2(display.x - self_display.x, display.z - self_display.z).length()
		if int(state.get("hp", 0)) > 0:
			var config: Dictionary = entry["config"]
			var ecology: Dictionary = config.get("ecology", {}) if config.get("ecology") is Dictionary else {}
			var view := {
				"id": id, "name": _monster_title(config, state), "rank": state.get("rank", ""),
				"hp": int(state.get("hp", 0)), "max_hp": int(state.get("max_hp", 1)),
				"world_pos": display, "height_m": float(entry["actor"].height_m) + (1.12 if config.has("boss") else 0.0),
				"warning": int(state.get("warning", 0)), "telegraph_ticks": maxi(int(state.get("warning_total", 0)), int(entry["telegraph_ticks"])),
				"state": String(state.get("state", "idle")), "boss": config.has("boss"),
				"role": String(ecology.get("role", "")),
				"poise": int(state.get("poise", 0)), "poise_max": int(state.get("poise_max", 0)),
				"broken": int(state.get("broken", 0)),
				"enraged": bool(state.get("enraged", false)),
			}
			views.append(view)
			if distance <= 7.5 and distance < nearest_distance:
				nearest_distance = distance
				nearest_id = id
	var selected := ""
	if not self_state.is_empty() and bool(self_state.get("alive", true)):
		selected = String(self_state.get("target", ""))
	var focus := ""
	if not selected.is_empty() and monsters.has(selected) and int(monsters[selected]["state"].get("hp", 0)) > 0:
		focus = selected
	else:
		focus = _focus_id
		if not monsters.has(focus) or int(monsters[focus]["state"].get("hp", 0)) <= 0 \
				or Vector2(monsters[focus]["display"].x - self_display.x, monsters[focus]["display"].z - self_display.z).length() > 9.5:
			focus = nearest_id
	_focus_id = focus
	var target_view: Dictionary = {}
	var focus_id := ""
	if not focus.is_empty() and monsters.has(focus):
		var state: Dictionary = monsters[focus]["state"]
		var display: Vector3 = monsters[focus]["display"]
		var config: Dictionary = monsters[focus]["config"]
		var ecology: Dictionary = config.get("ecology", {}) if config.get("ecology") is Dictionary else {}
		focus_id = focus
		var monster_drops: Variant = config.get("drops", [])
		target_view = {
			"name": _monster_title(config, state), "rank": state.get("rank", ""),
			"hp": int(state.get("hp", 0)), "max_hp": int(state.get("max_hp", 1)),
			"distance": Vector2(display.x - self_display.x, display.z - self_display.z).length(),
			"warning": int(state.get("warning", 0)),
			"poise": int(state.get("poise", 0)), "poise_max": int(state.get("poise_max", 0)),
			"broken": int(state.get("broken", 0)),
			"selected": selected == focus, "boss": config.has("boss"),
			"role": String(ecology.get("role", "")),
			"enraged": bool(state.get("enraged", false)),
			"dodge_hint": DODGE_HINTS.get(state.get("pattern", ""), "蓄力"),
			"warning_total": int(state.get("warning_total", monsters[focus]["telegraph_ticks"])),
			"asset": String(config.get("asset", "")),
			"drops": monster_drops if monster_drops is Array else [],
		}
	elif not views.is_empty() and players.has(self_id):
		# Prefer the nearest visible monster even before the HUD focus range.
		pass
	var remote_views := _remote_views()
	hud.set_entities(views, remote_views)
	hud.set_target(target_view, focus_id)
	hud.set_quest_state(connection.quest if online else {})
	var npc_views: Array[Dictionary] = []
	var self_alive := bool(self_state.get("alive", true)) if not self_state.is_empty() else false
	for npc_id: String in _npc_nodes:
		var node_entry: Dictionary = _npc_nodes[npc_id]
		var definition: Dictionary = node_entry["definition"]
		var actor: Node3D = node_entry["actor"]
		var npc_point: Array = definition.get("position_xz", [0.0, 0.0])
		var npc_pos := Vector3(float(npc_point[0]), 0.0, float(npc_point[1]))
		var in_range := false
		if online and players.has(self_id) and self_alive:
			var npc_distance := Vector2(npc_pos.x - self_display.x, npc_pos.z - self_display.z).length()
			in_range = npc_distance <= float(definition.get("interaction_radius_m", 2.6)) + 1e-6
		npc_views.append({
			"id": npc_id, "name": String(definition.get("display_name", "守夜人")),
			"title": String(definition.get("title", "")), "world_pos": actor.position,
			"height_m": float(node_entry.get("height_m", 1.6)), "in_range": in_range,
			"marker": hud.quest_marker_for(npc_id) if online else "",
			"service": String(definition.get("service", "")),
		})
	hud.set_npcs(npc_views)
	var portal_views: Array[Dictionary] = []
	for portal_id: String in _portal_defs:
		var portal_def: Dictionary = _portal_defs[portal_id]
		var portal_point: Array = portal_def.get("position_xz", [0.0, 0.0])
		var portal_pos := Vector3(float(portal_point[0]), 0.0, float(portal_point[1]))
		var portal_in_range := false
		if online and players.has(self_id) and self_alive:
			var portal_distance := Vector2(portal_pos.x - self_display.x, portal_pos.z - self_display.z).length()
			portal_in_range = portal_distance <= float(portal_def.get("radius_m", 2.4)) + 1e-6
		portal_views.append({
			"id": portal_id, "kind": "portal", "name": String(portal_def.get("display_name", "传送门")),
			"world_pos": portal_pos, "height_m": 2.4, "in_range": portal_in_range,
		})
	hud.set_portals(portal_views)
	var drop_views: Array[Dictionary] = []
	var pickup_range := float(growth_def.get("pickup_range_m", 1.8))
	var drops: Dictionary = connection.drops if online else {}
	for id: String in drops:
		var entry: Dictionary = drops[id]
		var item_id := String(entry.get("item", ""))
		var definition := _item_def(item_id)
		var drop_x := float(entry.get("x", 0.0))
		var drop_z := float(entry.get("z", 0.0))
		var distance := Vector2(drop_x - self_display.x, drop_z - self_display.z).length()
		var owner := String(entry.get("owner", ""))
		drop_views.append({
			"id": id, "item": item_id,
			"grade": _loot_grade(item_id, definition), "beam": vfx_enabled,
			"name": String(definition.get("display_name", "物品")),
			"rarity": String(definition.get("rarity", "common")),
			"attack_bonus": int(definition.get("attack_bonus", 0)),
			"world_pos": Vector3(drop_x, 0.0, drop_z),
			"owner": owner, "owned_by_self": owner.is_empty() or owner == self_id,
			"in_range": distance <= pickup_range + 1e-6,
			"distance": distance, "starter": bool(definition.get("starter", false)),
		})
	hud.set_drops(drop_views)
	hud.set_pickup_pending(bool(connection.pickup_pending), String(connection.pending_drop_id()))
	var self_growth_raw: Variant = self_state.get("growth", {})
	var self_growth_map: Dictionary = self_growth_raw if self_growth_raw is Dictionary else {}
	var bag_raw: Variant = self_growth_map.get("bag", [])
	var waypoints_raw: Variant = self_growth_map.get("waypoints", [])
	var currencies_raw: Variant = self_growth_map.get("currencies", {})
	var nav_active := false
	var nav_info: Dictionary = {}
	var nav_path_info: Dictionary = {}
	if online and connection != null:
		nav_active = not connection.self_nav.is_empty() or not connection.nav_goal.is_empty() \
			or not connection.nav_path.is_empty()
		if not connection.self_nav.is_empty():
			nav_info = connection.self_nav.duplicate(true)
		elif not connection.nav_path.is_empty():
			nav_info = {
				"target_map": String(connection.nav_path.get("target_map", "")),
				"x": float(connection.nav_path.get("x", 0.0)), "z": float(connection.nav_path.get("z", 0.0)),
			}
		if not connection.nav_path.is_empty():
			nav_path_info = connection.nav_path
	var combat_lock_ms := 0
	if map_data != null and map_data.available():
		combat_lock_ms = int(map_data.combat_lock_seconds() * 1000.0)
	hud.set_map_state({
		"map_id": map_id,
		"x": self_xz.x, "z": self_xz.y, "facing": facing,
		"alive": bool(self_state.get("alive", true)) if not self_state.is_empty() else false,
		"level": int(self_growth_map.get("level", 1)),
		"waypoints": waypoints_raw if waypoints_raw is Array else [],
		"town_bind": String(self_growth_map.get("town_bind", "")),
		"travel_cd": int(self_state.get("travel_cd", 0)),
		"in_combat_lock": combat_lock_ms > 0 and (Time.get_ticks_msec() - _last_combat_ms) < combat_lock_ms,
		"bag": bag_raw if bag_raw is Array else [],
		"currencies": currencies_raw if currencies_raw is Dictionary else {},
		"nav": nav_info,
		"nav_path": nav_path_info,
		"nav_active": nav_active,
		"quest_targets": _compute_quest_targets(),
		"monsters": views,
		"remotes": remote_views,
	})
	if hud != null and hud.has_method("observe_onboarding_context"):
		hud.observe_onboarding_context()


func _remote_views() -> Array[Dictionary]:
	var remotes: Array[Dictionary] = []
	for id: String in players:
		if id == self_id:
			continue
		var entry: Dictionary = players[id]
		var state: Dictionary = entry["state"]
		var display_name := String(connection.player_names.get(id, ""))
		if display_name.is_empty():
			display_name = "同行者 " + id
		var remote_display: Vector3 = entry["display"]
		var brief: Dictionary = {}
		if state.get("growth") is Dictionary and not (state.get("growth") as Dictionary).has("bag"):
			brief = state.get("growth")
		remotes.append({
			"id": id, "name": display_name,
			"hp": int(state.get("hp", 0)), "max_hp": int(state.get("max_hp", 1)),
			"alive": bool(state.get("alive", int(state.get("hp", 0)) > 0)),
			"duel": String(state.get("duel", "")),
			"title": String(brief.get("title", "")), "guild": String(brief.get("guild", "")),
			"pk_mode": String(brief.get("pk_mode", "peace")),
			"in_safe": _point_in_polygon(remote_display.x, remote_display.z, _safe_polygon),
			"world_pos": remote_display, "height_m": float(entry["actor"].height_m),
		})
	return remotes


func actor_position(id: String) -> Vector3:
	if players.has(id):
		return players[id]["display"]
	if monsters.has(id):
		return monsters[id]["display"]
	return Vector3.INF


func monster_display(id: String) -> Vector3:
	if monsters.has(id):
		return monsters[id]["display"]
	return Vector3.INF


func active_events() -> Array[Dictionary]:
	return _debug_events


static func _point_in_polygon(x: float, z: float, polygon: Array) -> bool:
	var inside := false
	var count := polygon.size()
	if count < 3:
		return false
	for index in count:
		var a: Array = polygon[index]
		var b: Array = polygon[(index + 1) % count]
		var ax := float(a[0])
		var az := float(a[1])
		var bx := float(b[0])
		var bz := float(b[1])
		if (az > z) != (bz > z):
			var cross := ax + (z - az) * (bx - ax) / (bz - az)
			if x < cross:
				inside = not inside
	return inside
