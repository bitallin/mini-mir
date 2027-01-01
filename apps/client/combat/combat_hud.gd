extends Control

const LOOT_COLORS := [Color("#cec7b7"), Color("#67c7ff"), Color("#d999ff"), Color("#68ffe0"), Color("#ffd377")]

signal change_server_requested
signal target_requested(target_id: String)
signal pickup_requested(drop_id: String)
signal equip_requested(item_id: String)
signal equip_slot_requested(item_id: String, slot: String)
signal unequip_requested(item_id: String, slot: String)
signal discard_requested(item_id: String, count: int)
signal use_requested(item_id: String)
signal lock_requested(item_id: String, locked: bool)
signal split_requested(item_id: String, count: int)
signal sort_requested
signal salvage_requested(item_ids: Array, include_perfect: bool)
signal auto_salvage_requested(enabled: bool, rarities: Array, slots: Array)
signal expand_requested
signal exchange_requested(item_id: String)
signal hunt_target_requested(target_id: String)
signal enhance_requested(item_id: String)
signal seen_requested(item_id: String)
signal skill_requested(skill_id: String)
signal moonlight_requested()
signal auto_requested(enabled: bool)
signal interact_requested(npc_id: String)
signal duel_requested(target_id: String)
signal learn_skill_requested(skill_id: String)
signal upgrade_skill_requested(skill_id: String)
signal assign_skill_requested(slot: String, skill_id: String)
signal assign_consumable_requested(slot: String, item_id: String)
signal select_title_requested(title_id: String)
signal learn_talent_requested(talent_id: String)
signal reset_talent_requested
signal fashion_requested(slot: String, item_id: String)
signal fashion_show_requested(enabled: bool)
signal guild_requested(guild_id: String)
signal pk_requested(enabled: bool)
signal artifact_requested(artifact_id: String)
signal navigate_requested(target_map: String, x: float, z: float)
signal nav_cancel_requested
signal travel_requested(mode: String, waypoint_id: String)
signal zoom_requested(factor: float)

const TOUCH_MOVE = preload("res://world/touch_move.gd")
const FEEDBACK = preload("res://combat/feedback_settings.gd")
const VIGNETTE_SHADER = preload("res://combat/combat_vignette.gdshader")
const UI = preload("res://combat/combat_ui.gd")
const BAG = preload("res://combat/combat_bag.gd")
const MAP_DATA = preload("res://map/map_data.gd")
const MAP_MARKERS = preload("res://map/map_markers.gd")
const MAP_PANEL = preload("res://combat/map_panel.gd")
const ATLAS_PAINTER = preload("res://combat/combat_hud_painter.gd")
const CONSUMABLES = preload("res://combat/combat_consumables.gd")
const ONBOARDING = preload("res://combat/combat_onboarding.gd")

static var _atlas_building := false

const PAPER := Color("#fff1d6")
const GOLD := Color("#f3cd7c")
const BRASS := Color("#a98550")
const ASH := Color("#c8b79b")
const MUTED := Color("#8e8578")
const RED := Color("#b72532")
const RED_LIGHT := Color("#f06a55")
const TEAL := Color("#8ee6d1")
const BLUE := Color("#2864a0")
const XP_TINT := Color("#937245")
const JADE := Color("#20bba7")
const GREEN := Color("#9bd68a")
const DARK := Color("#11161ae8")
const DARK_DEEP := Color("#0c1014f2")
const WARN := Color("#ffb45c")
const OUTLINE := Color("#0b0c0d")

const IGNORE := Control.MOUSE_FILTER_IGNORE
# Nightfall 960x540 baseline geometry (docs/reports/phase-2/nightfall/hud.png).
const SAFE_MARGIN := 12.0
const HEADER_WIDTH := 936.0
const IDENTITY_SIZE := Vector2(246, 69)
const TARGET_SIZE := Vector2(226, 45)
const TARGET_DROP_MAX := 8
const TARGET_DROP_SLOT := 22.0
const TARGET_DROP_GAP := 2.0
const TARGET_DROP_BAR_HEIGHT := 26.0
const TARGET_DROP_MORE := TARGET_DROP_MAX
const TARGET_DROP_KIND_RANK := {"equipment": 0, "material": 1, "title": 2, "consumable": 3, "special": 4}
const TARGET_DROP_RARITY_RANK := {"epic": 0, "rare": 1, "common": 2}
const TARGET_DROP_KIND_LABELS := {
	"equipment": "装备", "material": "材料", "title": "称号", "consumable": "消耗品", "special": "特殊物品",
}
const TARGET_DROP_SLOT_LABELS := {
	"weapon": "武器", "helmet": "头盔", "armor": "衣服", "necklace": "项链",
	"bracelet": "手镯", "ring": "戒指", "belt": "腰带", "boots": "靴子", "medal": "勋章",
}
const MINIMAP_SIZE := Vector2(103, 114)
const NAV_SIZE := Vector2(199, 43)
const BAG_SIZE := Vector2(34, 40)
const ACTIONS_SIZE := Vector2(248, 188)
const PICKUP_SIZE := Vector2(310, 29)
const SKILL_SIZE := Vector2(58, 58)
const SKILL_RADIUS := 29.0
const AUTO_SIZE := Vector2(40, 40)
const DUEL_SIZE := Vector2(124, 36)
const EVENT_SIZE := Vector2(148, 28)
const DUEL_RANGE := 18.0
const QUEST_SIZE := Vector2(184, 128)
const CHAT_SIZE := Vector2(295, 36)
const CONSUMABLES_SIZE := Vector2(256, 50)
const NETWORK_SIZE := Vector2(154, 16)
const INTERACT_SIZE := Vector2(236, 36)
const DIALOGUE_SIZE := Vector2(440, 124)
const STICK_SIZE := 111.0
const STICK_RADIUS := 55.5
const ATTACK_SIZE := 93.0
const ATTACK_RADIUS := 46.5
const EDGE_BANDS := 10
const EDGE_DEPTH := 42.0
const MINIMAP_RANGE_M := 16.0
const AUTO_COMPACT_UNITS := 28
const LABEL_PAD := 2.0
const DROP_ICON_SIZE := 14.0
const DROP_FONT_SIZE := 9
const DROP_TEXT_OVERLAP := 3.0
const MOON = preload("res://combat/moon_hud.gd")
const TOP_ENTRIES := ["活动", "行会", "角色", "背包", "菜单"]
var moon := MOON.new()
var party_tab := false
var party: Array = []
var invite: Dictionary = {}
var messages: Array = []
signal social_requested(action: String, value: String)
const SKILL_SLOTS := [
	[Vector2(125, 67), "flare"], [Vector2(67, 101), "vortex"],
	[Vector2(30, 156), "slash"], [Vector2(98, 156), "ice"],
]

var camera: Camera3D
var reduced_effects := false
var layout: Dictionary = {}
var map_name := "灰烬古道"
var minimap: Texture2D
var safe_area_override := Rect2()
var notch_left := false
var notch_right := false
var reduce_flash := false
var screen_shake := true
var ui_audio: Node
var compact_manual := false
var _compact_dismissed := false
var crowd_count := 0
var _pinch_points: Dictionary = {}
var _pinch_active := false
var _pinch_distance := 0.0
var zoom_step := 1.1
var _drop_label_rects: Dictionary[String, Rect2] = {}
var label_stats: Dictionary = {"shown": 0, "hidden": 0, "by_kind": {}}

var online := false
var status_text := "连接中…"
var has_self := false
var has_map := false
var self_id := ""
var self_name := "守夜人"
var self_hp := 0
var self_max_hp := 1
var self_alive := true
var self_swing := 0
var swing_ticks := 18
var self_respawn := 0
var respawn_ticks := 60
var self_world_xz := Vector2.ZERO
var self_facing := Vector2(1, 0)
var in_safe_zone := false
var select_range_m := 7.5
var target_id := ""
var hurt := 0.0
var target_view: Dictionary = {}
var _target_drops: Array[Dictionary] = []
var _target_drop_hover := -1
var _target_drop_pinned := -1
var monster_views: Array[Dictionary] = []
var remote_views: Array[Dictionary] = []
var drop_views: Array[Dictionary] = []
var floaters: Array[Dictionary] = []

var growth_items: Dictionary = {}
var _icons_by_asset: Dictionary = {}
var pickup_range_m := 1.8
var bag_capacity := 6
var self_growth: Dictionary = {}
var has_growth := false
var self_level := 1
var self_xp := 0
var self_xp_next := 0
var self_attack := 0
var self_defense := 0
var self_equipped := ""
var self_bag_count := 0
var self_bag_capacity := 0
var self_currencies: Dictionary = {}
var self_weapon_name := ""
var self_weapon_rarity := "common"
var pickup_pending := false
var pending_drop_id := ""
var skills: Dictionary = {}
var skill_id := ""
var skill_name := ""
var skill_cooldown_ticks := 100
var self_skill := ""
var self_skill_cd := 0
var self_mp := 0
var self_max_mp := 0
var self_moonlight := 0
var self_moonlight_max := 0
var self_poise := 0
var self_poise_max := 0
var self_break_stun := 0
var self_crit_streak := 0
var self_crit_streak_max := 0
var self_retort_stacks := 0
var self_retort_stacks_max := 0
var self_tide_ticks := 0
var self_tide_ticks_max := 0
var self_tide_haste := 0
var self_vow_ward := 0
var self_vow_ward_max := 0
var self_skill_cds: Dictionary = {}
var self_toggles: Dictionary = {}
var self_buffs: Array = []
var self_artifact_cd := 0
var self_travel_cd := 0
var self_title := ""
var self_guild := ""
var self_pk_mode := "peace"
var character_def: Dictionary = {}
var _skill_icon_cache: Dictionary = {}
var auto_active := false
var quests: Array = []
var npcs: Array = []
var quest_defs: Dictionary = {}
var quest_order: Array[String] = []
var quest_state: Dictionary = {}
var npc_views: Array[Dictionary] = []
var portal_views: Array[Dictionary] = []
var portals: Array = []
var duel_opponent_id := ""
var duel_invite_from := ""
var duel_invite_name := ""
var event_views: Array[Dictionary] = []
var bulletin: Dictionary = {"announcements": [], "events": []}
var _announcement_seen: Dictionary = {}
var _active_event_ids: Dictionary = {}
var dialogue_visible := false
var dialogue_title := ""
var dialogue_text := ""

var attack_down := false
var attack_press_count := 0
var change_server_available := false
var change_server_label := "更换线路"
var _change_server_rect := Rect2()
var _pickup_rect := Rect2()
var _bag: Control
var _map_panel: Control
var _consumables: Control
var map_data: RefCounted
var minimap_state: Dictionary = {}
var _attack_finger := -1
var _stick_finger := -1
var _mouse_attack := false
var _mouse_stick := false
var _stick_vector := Vector2.ZERO
var _fonts: Dictionary = {}
var _styles: Dictionary = {}
var _banners: Array[Dictionary] = []
var _relic_reveals: Array[Dictionary] = []
var _onboarding = ONBOARDING.new()
var _quest_collapsed := false
var _text_queue: Array = []
var _vignette: ColorRect
var _vignette_material: ShaderMaterial


func _ready() -> void:
	mouse_filter = IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_setup_fonts()
	_build_vignette()
	_build_bag()
	_build_map_panel()
	_build_consumables()
	var feedback: Dictionary = FEEDBACK.load_values()
	reduce_flash = bool(feedback.get("reduce_flash", false))
	screen_shake = bool(feedback.get("screen_shake", true))
	var args := OS.get_cmdline_user_args()
	notch_left = "--notch-left" in args
	notch_right = "--notch-right" in args
	resized.connect(queue_redraw)
	resized.connect(_update_vignette)
	set_process(true)
	if DisplayServer.get_name() != "headless":
		_prepare_atlas.call_deferred()


func _prepare_atlas() -> void:
	if _atlas_building or UI.atlas_ready():
		return
	_atlas_building = true
	var job := SubViewport.new()
	job.size = UI.ATLAS_SIZE
	job.transparent_bg = true
	job.disable_3d = true
	job.gui_disable_input = true
	job.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(job)
	var painter: Control = ATLAS_PAINTER.new()
	painter.position = Vector2.ZERO
	painter.size = Vector2(UI.ATLAS_SIZE)
	job.add_child(painter)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not is_instance_valid(job):
		_atlas_building = false
		return
	var image: Image = job.get_texture().get_image()
	job.queue_free()
	_atlas_building = false
	if image != null and not image.is_empty():
		UI.install_atlas(image)
		queue_redraw()


func _build_vignette() -> void:
	_vignette = ColorRect.new()
	_vignette.name = "Vignette"
	_vignette.color = Color.WHITE
	_vignette.mouse_filter = IGNORE
	_vignette.show_behind_parent = true
	_vignette_material = ShaderMaterial.new()
	_vignette_material.shader = VIGNETTE_SHADER
	_vignette.material = _vignette_material
	add_child(_vignette)
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette.offset_left = 0.0
	_vignette.offset_top = 0.0
	_vignette.offset_right = 0.0
	_vignette.offset_bottom = 0.0
	_update_vignette()


func _build_map_panel() -> void:
	_map_panel = MAP_PANEL.new()
	_map_panel.name = "MapPanel"
	add_child(_map_panel)
	_map_panel.closed.connect(func() -> void: queue_redraw())
	_map_panel.sound_requested.connect(func(clip: String) -> void: _play_ui(clip))
	_map_panel.navigate_requested.connect(func(target_map: String, x: float, z: float) -> void:
		_close_map(false)
		navigate_requested.emit(target_map, x, z))
	_map_panel.travel_requested.connect(func(mode: String, waypoint_id: String) -> void:
		_close_map(false)
		travel_requested.emit(mode, waypoint_id))
	_map_panel.nav_cancel_requested.connect(func() -> void: nav_cancel_requested.emit())


func configure_map(data: RefCounted) -> void:
	map_data = data
	if _map_panel != null:
		_map_panel.configure(data)
	queue_redraw()


func set_map_state(new_state: Dictionary) -> void:
	minimap_state = new_state
	if _map_panel != null and _map_panel.is_open():
		_map_panel.set_state(new_state)


func map_open() -> bool:
	return _map_panel != null and _map_panel.is_open()


func notify_map(text: String, tint := PAPER) -> void:
	if _map_panel != null and _map_panel.is_open():
		_map_panel.show_toast(text, tint)


func _build_bag() -> void:
	_bag = BAG.new()
	_bag.name = "CombatBag"
	add_child(_bag)
	_bag.equip_requested.connect(func(item_id: String) -> void: equip_requested.emit(item_id))
	_bag.equip_slot_requested.connect(func(item_id: String, slot: String) -> void:
		equip_slot_requested.emit(item_id, slot))
	_bag.unequip_requested.connect(func(item_id: String, slot: String) -> void:
		unequip_requested.emit(item_id, slot))
	_bag.discard_requested.connect(func(item_id: String, count: int) -> void: discard_requested.emit(item_id, count))
	_bag.use_requested.connect(func(item_id: String) -> void: use_requested.emit(item_id))
	_bag.lock_requested.connect(func(item_id: String, locked: bool) -> void: lock_requested.emit(item_id, locked))
	_bag.split_requested.connect(func(item_id: String, count: int) -> void: split_requested.emit(item_id, count))
	_bag.sort_requested.connect(func() -> void: sort_requested.emit())
	_bag.salvage_requested.connect(func(item_ids: Array, include_perfect: bool) -> void: salvage_requested.emit(item_ids, include_perfect))
	_bag.auto_salvage_requested.connect(func(enabled: bool, rarities: Array, slots: Array) -> void:
		auto_salvage_requested.emit(enabled, rarities, slots))
	_bag.expand_requested.connect(func() -> void: expand_requested.emit())
	_bag.exchange_requested.connect(func(item_id: String) -> void: exchange_requested.emit(item_id))
	_bag.hunt_target_requested.connect(func(target_id: String) -> void: hunt_target_requested.emit(target_id))
	_bag.enhance_requested.connect(func(item_id: String) -> void: enhance_requested.emit(item_id))
	_bag.seen_requested.connect(func(item_id: String) -> void: seen_requested.emit(item_id))
	_bag.learn_skill_requested.connect(func(skill_id: String) -> void: learn_skill_requested.emit(skill_id))
	_bag.upgrade_skill_requested.connect(func(skill_id: String) -> void: upgrade_skill_requested.emit(skill_id))
	_bag.assign_skill_requested.connect(func(slot: String, skill_id: String) -> void: assign_skill_requested.emit(slot, skill_id))
	_bag.toggle_skill_requested.connect(func(skill_id: String) -> void: skill_requested.emit(skill_id))
	_bag.select_title_requested.connect(func(title_id: String) -> void: select_title_requested.emit(title_id))
	_bag.learn_talent_requested.connect(func(talent_id: String) -> void: learn_talent_requested.emit(talent_id))
	_bag.reset_talent_requested.connect(func() -> void: reset_talent_requested.emit())
	_bag.fashion_requested.connect(func(slot: String, item_id: String) -> void: fashion_requested.emit(slot, item_id))
	_bag.fashion_show_requested.connect(func(enabled: bool) -> void: fashion_show_requested.emit(enabled))
	_bag.guild_requested.connect(func(guild_id: String) -> void: guild_requested.emit(guild_id))
	_bag.pk_requested.connect(func(enabled: bool) -> void: pk_requested.emit(enabled))
	_bag.artifact_requested.connect(func(artifact_id: String) -> void: artifact_requested.emit(artifact_id))
	_bag.sound_requested.connect(func(clip: String) -> void:
		if ui_audio != null:
			ui_audio.play(clip)
	)
	_bag.closed.connect(_reset_stick)
	_bag.closed.connect(queue_redraw)


func _build_consumables() -> void:
	_consumables = CONSUMABLES.new()
	_consumables.name = "CombatConsumables"
	_consumables.visible = false
	add_child(_consumables)
	_consumables.use_requested.connect(func(instance_id: String, _item_id: String) -> void:
		use_requested.emit(instance_id))
	_consumables.assign_requested.connect(func(slot: String, item_id: String) -> void:
		assign_consumable_requested.emit(slot, item_id))
	_consumables.sound_requested.connect(func(clip: String) -> void:
		if ui_audio != null:
			ui_audio.play(clip))


func _sync_consumables() -> void:
	if _consumables == null:
		return
	var rects := layout_rects()
	_consumables.call("set_geometry", rects["consumables"], rects["safe"])
	var active := online and has_self and has_growth and self_alive and (not input_blocked() or moon.opened()) and not dialogue_visible
	if _consumables.visible != active:
		_consumables.visible = active
	if not active:
		_consumables.call("reset_interaction")
		return
	var random_allowed := true
	if map_data != null and map_data.call("available"):
		var map_id := String(minimap_state.get("map_id", ""))
		var rule: Variant = map_data.call("travel_rule", "random")
		if rule is Dictionary and not map_id.is_empty():
			var allowed: Variant = (rule as Dictionary).get("allow_categories", [])
			if allowed is Array and not (allowed as Array).is_empty():
				random_allowed = (allowed as Array).has(map_data.call("map_category", map_id))
	_consumables.call("set_data", {
		"online": online, "has_self": has_self, "alive": self_alive, "has_growth": has_growth,
		"growth": self_growth, "hp": self_hp, "max_hp": self_max_hp, "level": self_level,
		"in_safe_zone": in_safe_zone, "travel_cd": self_travel_cd,
		"in_combat_lock": bool(minimap_state.get("in_combat_lock", false)),
		"random_allowed": random_allowed, "reduced_effects": reduced_effects,
	})


func notify_consumable_used(item_id: String) -> void:
	if _consumables != null:
		_consumables.call("notify_used", item_id)


func notify_consumable_denied(reason: String, drop: String = "") -> void:
	if _consumables != null:
		_consumables.call("notify_denied", reason, drop)


func _update_vignette() -> void:
	if _vignette_material == null:
		return
	var low := 0.0
	if has_self and self_alive and self_hp > 0 and self_max_hp > 0:
		low = clampf((0.5 - float(self_hp) / float(self_max_hp)) / 0.5, 0.0, 1.0)
	_vignette_material.set_shader_parameter("low_life", low)
	_vignette_material.set_shader_parameter("hurt", clampf(hurt, 0.0, 1.0))
	_vignette_material.set_shader_parameter("reduce_flash", 1.0 if reduce_flash else 0.0)
	_vignette_material.set_shader_parameter("view_size", view_size())


func _setup_fonts() -> void:
	for weight in [500, 700]:
		var font := SystemFont.new()
		font.font_names = PackedStringArray(["Noto Sans CJK SC", "PingFang SC", "Microsoft YaHei", "WenQuanYi Micro Hei"])
		font.font_weight = weight
		font.allow_system_fallback = true
		_fonts[weight] = font


func configure(layout_data: Dictionary, map_label: String, texture: Texture2D, view_camera: Camera3D) -> void:
	layout = layout_data
	map_name = map_label
	minimap = texture
	camera = view_camera
	has_map = not layout.is_empty()
	queue_redraw()


func configure_growth(growth_def: Dictionary) -> void:
	growth_items = growth_def.get("items", {}) if growth_def.get("items") is Dictionary else {}
	_icons_by_asset.clear()
	for key: String in growth_items:
		var asset := String(growth_items[key].get("asset", ""))
		if not asset.is_empty() and not _icons_by_asset.has(asset) and UI.item_texture(key) != null:
			_icons_by_asset[asset] = key
	_rebuild_target_drops()
	pickup_range_m = float(growth_def.get("pickup_range_m", 1.8))
	bag_capacity = clampi(int(growth_def.get("bag_capacity", 200)), 1, 400)
	if _bag != null:
		var slots: Variant = growth_def.get("slots", [])
		var affixes: Variant = growth_def.get("affixes", {})
		var counts: Variant = growth_def.get("affix_counts", {})
		var rules := {
			"currencies": growth_def.get("currencies", []),
			"bag_expand": growth_def.get("bag_expand", {}),
			"salvage": growth_def.get("salvage", {}),
			"enhance": growth_def.get("enhance", {}),
			"exchanges": growth_def.get("exchanges", {}),
			"sets": growth_def.get("sets", {}),
		}
		_bag.configure(growth_items, bag_capacity,
			slots if slots is Array else [],
			affixes if affixes is Dictionary else {},
			counts if counts is Dictionary else {},
			rules)
	if _consumables != null:
		_consumables.call("configure_items", growth_items)
	queue_redraw()


func configure_assets(asset_entries: Dictionary) -> void:
	if _bag != null:
		_bag.configure_assets(asset_entries)


func configure_skills(combat_def: Dictionary) -> void:
	var raw: Variant = combat_def.get("skills", {})
	skills = raw if raw is Dictionary else {}
	skill_id = ""
	skill_name = ""
	if not skills.is_empty():
		var ids: Array[String] = []
		for id: String in skills:
			ids.append(id)
		ids.sort()
		skill_id = ids[0]
		var definition: Dictionary = skills.get(skill_id, {})
		skill_name = String(definition.get("display_name", skill_id))
		skill_cooldown_ticks = maxi(1, int(definition.get("cooldown_ticks", 100)))
	queue_redraw()


func configure_quest_labels(quest_definitions: Array) -> void:
	if _bag != null:
		_bag.configure_quest_labels(quest_definitions)


func configure_character(character_data: Dictionary) -> void:
	character_def = character_data
	if _bag != null:
		_bag.configure_character(character_def)
	var rules: Dictionary = character_def.get("rules", {}) if character_def.get("rules") is Dictionary else {}
	var starting_skill := String(rules.get("starting_skill", ""))
	var skill_map: Dictionary = character_def.get("skills", {}) if character_def.get("skills") is Dictionary else {}
	if not starting_skill.is_empty() and skill_map.has(starting_skill):
		skill_id = starting_skill
	else:
		var ids: Array[String] = []
		for id: String in skill_map:
			var def: Variant = skill_map[id]
			if def is Dictionary and String((def as Dictionary).get("kind", "active")) == "active":
				ids.append(id)
		ids.sort()
		if not ids.is_empty():
			skill_id = ids[0]
	if not skill_id.is_empty():
		var definition: Dictionary = _skill_definition(skill_id)
		skill_name = String(definition.get("display_name", skill_id))
		skill_cooldown_ticks = maxi(1, int(definition.get("cooldown_ticks", 100)))
	queue_redraw()


func _skill_definition(skill_id_value: String) -> Dictionary:
	if character_def.get("skills") is Dictionary:
		var raw: Variant = (character_def.get("skills") as Dictionary).get(skill_id_value, {})
		if raw is Dictionary:
			return raw
	if skills.get(skill_id_value) is Dictionary:
		return skills[skill_id_value]
	return {}


func _skill_icon_texture(icon_name: String) -> Texture2D:
	if icon_name.is_empty():
		return null
	if _skill_icon_cache.has(icon_name):
		return _skill_icon_cache[icon_name] as Texture2D
	var path := "res://combat/icons/character/%s.svg" % icon_name
	var texture: Texture2D = null
	if ResourceLoader.exists(path):
		var loaded: Resource = load(path)
		if loaded is Texture2D:
			texture = loaded as Texture2D
	_skill_icon_cache[icon_name] = texture
	return texture


func _learned_skill_level(skill_id_value: String) -> int:
	if not has_growth:
		return 1
	var raw_skills: Variant = self_growth.get("skills", {})
	if raw_skills is Dictionary:
		return int((raw_skills as Dictionary).get(skill_id_value, 0))
	return 0


func _quickbar_for_growth() -> Array:
	var result: Array = []
	var raw: Variant = self_growth.get("quickbar", [])
	if character_def.is_empty() and not skill_id.is_empty():
		return [skill_id, "", "", ""]
	if raw is Array:
		for index in 4:
			result.append(String((raw as Array)[index]) if index < (raw as Array).size() else "")
	else:
		result = ["", "", "", ""]
	return result


func _quickbar_skill_id(index: int) -> String:
	var bar := _quickbar_for_growth()
	var candidate := String(bar[index]) if index < bar.size() else ""
	if candidate.is_empty():
		return ""
	var definition := _skill_definition(candidate)
	if not character_def.is_empty():
		if String(definition.get("kind", "active")) != "active":
			return ""
		if has_growth and _learned_skill_level(candidate) < 1:
			return ""
	return candidate


func _skill_cooldown_for(skill_id_value: String) -> int:
	if skill_id_value.is_empty():
		return 0
	if self_skill_cds.has(skill_id_value):
		return maxi(0, int(self_skill_cds[skill_id_value]))
	if skill_id_value == skill_id:
		return maxi(0, self_skill_cd)
	return 0


func _skill_is_toggle(skill_id_value: String) -> bool:
	if skill_id_value.is_empty():
		return false
	return String(_skill_definition(skill_id_value).get("effect", "damage")) == "toggle"


func _skill_toggle_on(skill_id_value: String) -> bool:
	return self_toggles.has(skill_id_value) and bool(self_toggles[skill_id_value])


func _skill_slot_usable(index: int) -> bool:
	if not online or not has_self or not self_alive or input_blocked() or dialogue_visible:
		return false
	var sid := _quickbar_skill_id(index)
	if sid.is_empty():
		return false
	return _skill_cooldown_for(sid) == 0


func character_title_name(title_id: String) -> String:
	if title_id.is_empty():
		return ""
	var raw: Variant = character_def.get("titles", [])
	if raw is Array:
		for entry in raw:
			if entry is Dictionary and String((entry as Dictionary).get("id", "")) == title_id:
				return String((entry as Dictionary).get("display_name", title_id))
	return title_id


func character_guild_name(guild_id: String) -> String:
	if guild_id.is_empty():
		return ""
	var raw: Variant = character_def.get("guilds", {})
	if raw is Dictionary and (raw as Dictionary).get(guild_id) is Dictionary:
		return String(((raw as Dictionary)[guild_id] as Dictionary).get("display_name", guild_id))
	return guild_id


func configure_quests(quest_definitions: Array, npc_definitions: Array) -> void:
	quests = quest_definitions
	npcs = npc_definitions
	if _bag != null:
		_bag.configure_quest_labels(quest_definitions)
	quest_defs.clear()
	quest_order.clear()
	for entry in quests:
		if entry is Dictionary:
			var id := String(entry.get("id", ""))
			if not id.is_empty():
				quest_defs[id] = entry
				quest_order.append(id)
	queue_redraw()


func set_quest_state(view: Dictionary) -> void:
	quest_state = view
	queue_redraw()


func configure_portals(portal_definitions: Array) -> void:
	portals = portal_definitions
	queue_redraw()


func set_portals(views: Array[Dictionary]) -> void:
	portal_views = views
	queue_redraw()


func set_npcs(views: Array[Dictionary]) -> void:
	npc_views = views
	queue_redraw()


func set_duel_invite(source_id: String, source_name: String) -> void:
	if duel_invite_from == source_id and duel_invite_name == source_name:
		return
	duel_invite_from = source_id
	duel_invite_name = source_name
	queue_redraw()


func show_dialogue(title: String, text: String) -> void:
	dialogue_title = title
	dialogue_text = text
	dialogue_visible = true
	_reset_inputs()
	queue_redraw()


func close_dialogue() -> void:
	if dialogue_visible:
		dialogue_visible = false
		dialogue_title = ""
		dialogue_text = ""
		queue_redraw()


func set_self_name(value: String) -> void:
	if not value.is_empty():
		self_name = value
		if _bag != null:
			_bag.set_character_name(value)
		queue_redraw()


func receive_social(note: Dictionary) -> void:
	var kind: String = note.get("action","")
	var prefix: String = {"chat":"附近","party_chat":"队伍"}.get(kind,"系统")
	var sender := String(note.get("name",""))
	if kind == "invite":
		invite = note.duplicate()
		invite.expires = Time.get_ticks_msec()+30000
		add_banner(sender+" 邀请你组队 · 点击队伍查看", JADE, 4.0)
		party_tab = true
	elif kind == "joined":
		party_tab = true
		invite = {}
	moon.history_count = -1
	messages.append("【%s】%s%s" % [prefix, sender+"：" if sender!="" else "", note.get("value","")])
	if messages.size()>60:
		messages.pop_front()
	queue_redraw()


func set_online(value: bool, text := "") -> void:
	if not value:
		invite = {}
		party = []
		party_tab = false
	online = value
	if not text.is_empty():
		status_text = text
	if not online:
		_reset_inputs()
		if _bag != null:
			_bag.close_panel(false)
			_bag.call("reset_upgrade_tracking")
		if _map_panel != null:
			_map_panel.close_panel(false)
		minimap_state = {}
		has_self = false
		self_alive = true
		monster_views.clear()
		remote_views.clear()
		drop_views.clear()
		_drop_label_rects.clear()
		target_view = {}
		_target_drops.clear()
		_target_drop_hover = -1
		_target_drop_pinned = -1
		self_swing = 0
		self_growth = {}
		has_growth = false
		self_defense = 0
		pickup_pending = false
		pending_drop_id = ""
		self_skill = ""
		self_skill_cd = 0
		self_travel_cd = 0
		self_mp = 0
		self_max_mp = 0
		self_moonlight = 0
		self_moonlight_max = 0
		self_poise = 0
		self_poise_max = 0
		self_break_stun = 0
		self_crit_streak = 0
		self_crit_streak_max = 0
		self_retort_stacks = 0
		self_retort_stacks_max = 0
		self_tide_ticks = 0
		self_tide_ticks_max = 0
		self_tide_haste = 0
		self_vow_ward = 0
		self_vow_ward_max = 0
		self_skill_cds = {}
		self_toggles = {}
		self_buffs = []
		self_artifact_cd = 0
		self_title = ""
		self_guild = ""
		self_pk_mode = "peace"
		auto_active = false
		quest_state = {}
		npc_views.clear()
		portal_views.clear()
		duel_opponent_id = ""
		duel_invite_from = ""
		duel_invite_name = ""
		_relic_reveals.clear()
		close_dialogue()
	queue_redraw()


func set_self_state(state: Dictionary, max_swing: int, max_respawn: int,
		world_xz: Vector2, facing: Vector2, safe: bool) -> void:
	swing_ticks = maxi(1, max_swing)
	respawn_ticks = maxi(1, max_respawn)
	if state.is_empty():
		has_self = false
		target_view = {}
		_target_drops.clear()
		_target_drop_hover = -1
		_target_drop_pinned = -1
		self_growth = {}
		has_growth = false
		duel_opponent_id = ""
		self_crit_streak = 0
		self_crit_streak_max = 0
		self_retort_stacks = 0
		self_retort_stacks_max = 0
		self_tide_ticks = 0
		self_tide_ticks_max = 0
		self_tide_haste = 0
		self_vow_ward = 0
		self_vow_ward_max = 0
		if _bag != null:
			_bag.close_panel(false)
			_bag.call("reset_upgrade_tracking")
		if _map_panel != null:
			_map_panel.close_panel(false)
		_reset_inputs()
		queue_redraw()
		return
	has_self = true
	self_id = String(state.get("id", self_id))
	if _onboarding != null:
		_onboarding.configure(self_id)
	self_hp = int(state.get("hp", 0))
	self_max_hp = maxi(1, int(state.get("max_hp", 1)))
	var was_alive := self_alive
	self_alive = bool(state.get("alive", self_hp > 0))
	if not self_alive:
		if _bag != null and _bag.is_open():
			_bag.close_panel(false)
		if _map_panel != null and _map_panel.is_open():
			_map_panel.close_panel(false)
	self_swing = int(state.get("swing", 0))
	self_respawn = int(state.get("respawn", 0))
	self_skill = String(state.get("skill", ""))
	self_skill_cd = maxi(0, int(state.get("skill_cd", 0)))
	self_mp = maxi(0, int(state.get("mp", 0)))
	self_max_mp = maxi(0, int(state.get("max_mp", 0)))
	self_moonlight = maxi(0, int(state.get("moonlight", 0)))
	self_moonlight_max = maxi(0, int(state.get("moonlight_max", 0)))
	self_poise = maxi(0, int(state.get("poise", 0)))
	self_poise_max = maxi(0, int(state.get("poise_max", 0)))
	self_break_stun = maxi(0, int(state.get("break_stun", 0)))
	self_crit_streak = maxi(0, int(state.get("crit_streak", 0)))
	self_crit_streak_max = maxi(0, int(state.get("crit_streak_max", 0)))
	self_retort_stacks = maxi(0, int(state.get("retort_stacks", 0)))
	self_retort_stacks_max = maxi(0, int(state.get("retort_stacks_max", 0)))
	self_tide_ticks = maxi(0, int(state.get("tide_ticks", 0)))
	self_tide_ticks_max = maxi(0, int(state.get("tide_ticks_max", 0)))
	self_tide_haste = maxi(0, int(state.get("tide_haste", 0)))
	self_vow_ward = maxi(0, int(state.get("vow_ward", 0)))
	self_vow_ward_max = maxi(0, int(state.get("vow_ward_max", 0)))
	self_skill_cds = state.get("skill_cds", {}) if state.get("skill_cds") is Dictionary else {}
	self_buffs = state.get("buffs", []) if state.get("buffs") is Array else []
	self_artifact_cd = maxi(0, int(state.get("artifact_cd", 0)))
	self_travel_cd = maxi(0, int(state.get("travel_cd", 0)))
	auto_active = bool(state.get("auto", false))
	duel_opponent_id = String(state.get("duel", ""))
	self_world_xz = world_xz
	if facing.length_squared() > 1e-6:
		self_facing = facing.normalized()
	in_safe_zone = safe
	_apply_growth(state)
	if _bag != null:
		_bag.set_state(state)
	_sync_consumables()
	if not self_alive or not online:
		if attack_down:
			_set_attack(false)
		if _stick_finger != -1 or _mouse_stick:
			_reset_stick()
	elif not was_alive:
		_reset_inputs()
	queue_redraw()


func _apply_growth(state: Dictionary) -> void:
	var raw: Variant = state.get("growth", {})
	if not raw is Dictionary or (raw as Dictionary).is_empty():
		self_growth = {}
		has_growth = false
		self_level = 1
		self_xp = 0
		self_xp_next = 0
		self_attack = 0
		self_defense = 0
		self_equipped = ""
		self_bag_count = 0
		self_bag_capacity = 0
		self_currencies = {}
		self_weapon_name = ""
		self_weapon_rarity = "common"
		self_title = ""
		self_guild = ""
		self_pk_mode = "peace"
		self_toggles = {}
		return
	self_growth = raw
	has_growth = true
	self_level = int(self_growth.get("level", 1))
	self_xp = int(self_growth.get("xp", 0))
	self_xp_next = int(self_growth.get("xp_next", 0))
	self_attack = int(self_growth.get("attack", 0))
	self_defense = int(self_growth.get("defense", 0))
	self_equipped = String(self_growth.get("equipped", ""))
	var bag: Array = self_growth.get("bag", [])
	self_bag_count = bag.size()
	self_bag_capacity = int(self_growth.get("bag_capacity", bag_capacity))
	var raw_currencies: Variant = self_growth.get("currencies", {})
	self_currencies = raw_currencies if raw_currencies is Dictionary else {}
	var equipped_item := ""
	for entry in bag:
		if entry is Dictionary and String(entry.get("id", "")) == self_equipped:
			equipped_item = String(entry.get("item", ""))
			break
	var definition: Dictionary = growth_items.get(equipped_item, {})
	self_weapon_name = String(definition.get("display_name", ""))
	self_weapon_rarity = String(definition.get("rarity", "common"))
	self_title = String(self_growth.get("title", ""))
	self_guild = String(self_growth.get("guild", ""))
	self_pk_mode = String(self_growth.get("pk_mode", "peace"))
	var raw_toggles: Variant = self_growth.get("toggles", {})
	self_toggles = raw_toggles if raw_toggles is Dictionary else {}


func observe_onboarding_event(event: Dictionary) -> void:
	if _onboarding == null or not _onboarding.active():
		return
	var before_step: int = _onboarding.step_index
	var before_dismissed: bool = _onboarding.dismissed
	var before_completed: bool = _onboarding.completed
	_onboarding.observe(event, _onboarding_context())
	if before_step != _onboarding.step_index or before_dismissed != _onboarding.dismissed \
			or before_completed != _onboarding.completed:
		queue_redraw()


func observe_onboarding_context() -> void:
	if _onboarding == null or not _onboarding.active():
		return
	var before_step: int = _onboarding.step_index
	var before_completed: bool = _onboarding.completed
	_onboarding.observe_context(_onboarding_context())
	if before_step != _onboarding.step_index or before_completed != _onboarding.completed:
		queue_redraw()


func restart_onboarding() -> void:
	if _onboarding == null:
		return
	_onboarding.restart()
	queue_redraw()


func onboarding_card_rect(rects: Dictionary = {}) -> Rect2:
	var resolved := rects if not rects.is_empty() else layout_rects()
	var safe: Rect2 = resolved["safe"]
	var width := minf(264.0, maxf(218.0, safe.size.x * 0.28))
	return Rect2(safe.position + Vector2(0.0, 206.0), Vector2(width, 86.0))


func onboarding_dismiss_rect(rects: Dictionary = {}) -> Rect2:
	var card := onboarding_card_rect(rects)
	return Rect2(card.end.x - 43.0, card.position.y + 4.0, 36.0, 19.0)


func _onboarding_visible() -> bool:
	return online and has_self and self_alive and _onboarding != null and _onboarding.active() \
		and not compact_active() and not input_blocked() and not dialogue_visible


func _onboarding_context() -> Dictionary:
	var roles: Array[String] = []
	var seen_roles: Dictionary = {}
	var boss_enraged := bool(target_view.get("enraged", false))
	var views: Array[Dictionary] = monster_views.duplicate()
	if not target_view.is_empty():
		views.append(target_view)
	for view in views:
		var role := String(view.get("role", ""))
		if not role.is_empty() and not seen_roles.has(role):
			seen_roles[role] = true
			roles.append(role)
		if bool(view.get("enraged", false)):
			boss_enraged = true
	var raw_skills: Variant = self_growth.get("skills", {})
	var raw_quickbar: Variant = self_growth.get("quickbar", [])
	return {
		"self_id": self_id,
		"moving": move_vector().length_squared() > 0.01,
		"selected_target": target_id,
		"engaged": not target_id.is_empty() or not target_view.is_empty(),
		"skills": raw_skills if raw_skills is Dictionary else {},
		"quickbar": raw_quickbar if raw_quickbar is Array else [],
		"seen_roles": roles,
		"boss_enraged": boss_enraged,
	}


func school_status_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if self_crit_streak_max > 0:
		var crit_ready := self_crit_streak >= maxi(1, self_crit_streak_max - 1)
		entries.append({
			"id": "redwake",
			"title": "赤潮连击",
			"text": "%d/%d%s" % [self_crit_streak, self_crit_streak_max,
				" · 追击已就绪" if crit_ready else ""],
			"ratio": clampf(float(self_crit_streak) / float(maxi(1, self_crit_streak_max)), 0.0, 1.0),
			"tint": Color("#ff8a66") if crit_ready else Color("#e66e54"),
		})
	if self_retort_stacks_max > 0:
		entries.append({
			"id": "nightguard",
			"title": "长夜守誓",
			"text": "层数 %d/%d · 护盾 %d/%d" % [
				self_retort_stacks, self_retort_stacks_max, self_vow_ward, self_vow_ward_max],
			"ratio": clampf(float(self_retort_stacks) / float(maxi(1, self_retort_stacks_max)), 0.0, 1.0),
			"tint": Color("#91cfea"),
		})
	if self_tide_ticks_max > 0:
		var active := self_tide_ticks > 0
		entries.append({
			"id": "tidecall",
			"title": "潮汐咏者" if not active else "潮汐涌起",
			"text": ("%.1fs · 冷却加速 +%d%%" % [float(self_tide_ticks) * 0.05, self_tide_haste])
				if active else "月辉解放后开启潮涌",
			"ratio": clampf(float(self_tide_ticks) / float(maxi(1, self_tide_ticks_max)), 0.0, 1.0),
			"tint": Color("#7ce3dc"),
		})
	return entries


func _school_state_rects(rects: Dictionary) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if compact_active() or not has_self or (self_crit_streak_max <= 0
			and self_retort_stacks_max <= 0 and self_tide_ticks_max <= 0):
		return out
	var entries := school_status_entries()
	if entries.is_empty():
		return out
	var safe: Rect2 = rects["safe"]
	var target: Rect2 = rects["target"]
	var width := 252.0
	var y := target.end.y + 22.0
	var x := safe.get_center().x - width * 0.5
	for index in entries.size():
		out.append(Rect2(x, y + float(index) * 26.0, width, 23.0))
	return out


func _draw_school_state(rects: Dictionary) -> void:
	var entries := school_status_entries()
	var boxes := _school_state_rects(rects)
	for index in mini(entries.size(), boxes.size()):
		var entry: Dictionary = entries[index]
		var rect: Rect2 = boxes[index]
		var tint: Color = entry.get("tint", GOLD)
		_plate(rect, Color("#0b1118eb"), _src_color(tint, 0.58), 7, 1, false)
		draw_rect(Rect2(rect.position + Vector2(1.5, 5.0), Vector2(2.5, rect.size.y - 10.0)),
			_src_color(tint, 0.88))
		_text(10, Vector2(rect.position.x + 11.0, rect.position.y + 14.5),
			String(entry.get("title", "")), tint, HORIZONTAL_ALIGNMENT_LEFT, 72.0, true, 2)
		_text(9, Vector2(rect.position.x + 83.0, rect.position.y + 14.5),
			String(entry.get("text", "")), PAPER, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 91.0, false, 1)
		var bar := Rect2(rect.position.x + 10.0, rect.end.y - 3.5, rect.size.x - 20.0, 1.5)
		draw_rect(bar, Color("#24303a"))
		var ratio := clampf(float(entry.get("ratio", 0.0)), 0.0, 1.0)
		if ratio > 0.0:
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)),
				_src_color(tint, 0.9))


func set_drops(views: Array[Dictionary]) -> void:
	drop_views = views
	if views.is_empty():
		_drop_label_rects.clear()
	queue_redraw()


func set_pickup_pending(pending: bool, drop_id := "") -> void:
	if pickup_pending == pending and pending_drop_id == drop_id:
		return
	pickup_pending = pending
	pending_drop_id = drop_id
	queue_redraw()


func input_blocked() -> bool:
	return moon.opened() or (_bag != null and _bag.is_open()) or (_map_panel != null and _map_panel.is_open())


func bag_open() -> bool:
	return _bag != null and _bag.is_open()


func _toggle_map() -> void:
	if not online or not has_self or _map_panel == null or map_data == null:
		_play_ui("cancel")
		return
	if _map_panel.is_open():
		_close_map()
		return
	if _bag != null and _bag.is_open():
		_bag.close_panel(false)
	_reset_inputs()
	_map_panel.set_safe_area(_safe_area())
	_map_panel.configure(map_data)
	_map_panel.open_panel(_map_panel_state())
	_play_ui("map_open")
	queue_redraw()


func _close_map(play_sound := true) -> void:
	if _map_panel != null and _map_panel.is_open():
		_map_panel.close_panel(play_sound)
	queue_redraw()


func _map_panel_state() -> Dictionary:
	var state := minimap_state.duplicate(true)
	state["map_id"] = String(state.get("map_id", current_map_id()))
	if not state.has("x"):
		state["x"] = self_world_xz.x
		state["z"] = self_world_xz.y
	if not state.has("facing"):
		state["facing"] = self_facing
	if not state.has("alive"):
		state["alive"] = self_alive
	if not state.has("level"):
		state["level"] = self_level
	if not state.has("waypoints"):
		var growth_waypoints: Variant = self_growth.get("waypoints", [])
		state["waypoints"] = growth_waypoints if growth_waypoints is Array else []
	if not state.has("bag"):
		var bag: Variant = self_growth.get("bag", [])
		state["bag"] = bag if bag is Array else []
	if not state.has("currencies"):
		state["currencies"] = self_currencies
	if not state.has("monsters"):
		state["monsters"] = monster_views
	if not state.has("remotes"):
		state["remotes"] = remote_views
	return state


func current_map_id() -> String:
	return String(minimap_state.get("map_id", ""))


func set_entities(monsters: Array[Dictionary], remotes: Array[Dictionary]) -> void:
	monster_views = monsters
	remote_views = remotes
	queue_redraw()


func set_target(view: Dictionary, focus_id: String) -> void:
	var changed := focus_id != target_id or String(view.get("template", "")) != String(target_view.get("template", ""))
	var previous_drops: Array[String] = []
	for entry in _target_drops:
		previous_drops.append(String(entry["id"]))
	target_view = view
	target_id = focus_id
	_rebuild_target_drops()
	var current_drops: Array[String] = []
	for entry in _target_drops:
		current_drops.append(String(entry["id"]))
	if changed or previous_drops != current_drops:
		_target_drop_hover = -1
		_target_drop_pinned = -1
	queue_redraw()


func _rebuild_target_drops() -> void:
	_target_drops.clear()
	var raw: Variant = target_view.get("drops", [])
	if not raw is Array:
		return
	var order := 0
	for value: Variant in raw:
		var item_id := String(value)
		var definition: Variant = growth_items.get(item_id, {})
		if not definition is Dictionary or (definition as Dictionary).is_empty():
			continue
		var def: Dictionary = definition
		_target_drops.append({
			"id": item_id, "definition": def, "order": order,
			"kind": String(def.get("kind", "equipment")),
			"rarity": String(def.get("rarity", "common")),
		})
		order += 1
	_target_drops.sort_custom(_target_drop_less)


func _target_drop_less(a: Dictionary, b: Dictionary) -> bool:
	var kind_a := int(TARGET_DROP_KIND_RANK.get(String(a["kind"]), 5))
	var kind_b := int(TARGET_DROP_KIND_RANK.get(String(b["kind"]), 5))
	if kind_a != kind_b:
		return kind_a < kind_b
	var rarity_a := int(TARGET_DROP_RARITY_RANK.get(String(a["rarity"]), 3))
	var rarity_b := int(TARGET_DROP_RARITY_RANK.get(String(b["rarity"]), 3))
	if rarity_a != rarity_b:
		return rarity_a < rarity_b
	return int(a["order"]) < int(b["order"])


func target_drop_preview() -> Dictionary:
	var shown: Array[Dictionary] = []
	for index in mini(TARGET_DROP_MAX, _target_drops.size()):
		var entry: Dictionary = _target_drops[index]
		var def: Dictionary = entry["definition"]
		shown.append({
			"id": String(entry["id"]), "name": String(def.get("display_name", entry["id"])),
			"kind": String(entry["kind"]), "rarity": String(entry["rarity"]),
		})
	return {"items": shown, "hidden": maxi(0, _target_drops.size() - TARGET_DROP_MAX)}


func target_drop_active() -> int:
	if _target_drop_pinned >= 0:
		return _target_drop_pinned
	return _target_drop_hover


func note_hurt() -> void:
	hurt = 1.0
	queue_redraw()


func add_float(world_pos: Vector3, text: String, color: Color, big := false) -> void:
	floaters.append({
		"world_pos": world_pos, "text": text, "color": color,
		"age": 0.0, "duration": 0.82, "big": big,
	})
	if floaters.size() > 24:
		floaters.pop_front()


func add_banner(text: String, tint := GOLD, duration := 1.6) -> void:
	_banners.append({"text": text, "color": tint, "age": 0.0, "duration": duration})
	if _banners.size() > 3:
		_banners.pop_front()


func show_relic_reveal(data: Dictionary, duration := 3.35) -> void:
	var entry := data.duplicate(true)
	entry["age"] = 0.0
	entry["duration"] = maxf(1.0, duration)
	_relic_reveals.append(entry)
	if _relic_reveals.size() > 3:
		_relic_reveals.pop_front()
	queue_redraw()


func clear_transients() -> void:
	floaters.clear()
	_banners.clear()
	_relic_reveals.clear()
	hurt = 0.0


func set_bulletin(value: Dictionary, initial := false) -> void:
	var announcements_raw: Variant = value.get("announcements", [])
	var events_raw: Variant = value.get("events", [])
	var announcements: Array = announcements_raw if announcements_raw is Array else []
	var incoming_events: Array[Dictionary] = []
	if events_raw is Array:
		for entry: Variant in events_raw:
			if not entry is Dictionary:
				continue
			var record: Dictionary = entry
			var id := String(record.get("id", ""))
			if id.is_empty():
				continue
			incoming_events.append({
				"id": id,
				"display_name": String(record.get("display_name", "活动")),
				"summary": String(record.get("summary", "")),
				"remaining_s": float(record.get("remaining_s", 0.0)),
				"xp_bonus_percent": int(record.get("xp_bonus_percent", 0)),
			})
	var current_ids: Dictionary = {}
	for entry: Variant in announcements:
		if entry is Dictionary:
			var id := String((entry as Dictionary).get("id", ""))
			if not id.is_empty():
				current_ids[id] = true
	if initial:
		if not announcements.is_empty() and announcements[0] is Dictionary:
			_show_announcement_banner(announcements[0] as Dictionary)
		for id: String in current_ids:
			_announcement_seen[id] = true
	else:
		var unseen: Array[Dictionary] = []
		for entry: Variant in announcements:
			if not entry is Dictionary:
				continue
			var record: Dictionary = entry
			var id := String(record.get("id", ""))
			if id.is_empty() or _announcement_seen.has(id):
				continue
			_announcement_seen[id] = true
			unseen.append(record)
		for index in range(unseen.size() - 1, -1, -1):
			_show_announcement_banner(unseen[index])
		for id: String in _announcement_seen.keys():
			if not current_ids.has(id):
				_announcement_seen.erase(id)
	var next_active: Dictionary = {}
	for entry in incoming_events:
		next_active[String(entry["id"])] = entry
	if not initial:
		for id: String in next_active:
			if _active_event_ids.has(id):
				continue
			var entry: Dictionary = next_active[id]
			add_banner("活动开启 · %s · 经验 +%d%%" % [
				String(entry.get("display_name", "活动")), int(entry.get("xp_bonus_percent", 0))], GOLD, 3.2)
			if ui_audio != null:
				ui_audio.play("ready")
		for id: String in _active_event_ids:
			if next_active.has(id):
				continue
			var old_entry: Dictionary = _active_event_ids[id]
			add_banner("活动结束 · %s" % String(old_entry.get("display_name", "活动")), ASH, 2.8)
	event_views = incoming_events
	_active_event_ids = next_active.duplicate(true)
	bulletin = {"announcements": announcements, "events": incoming_events}
	queue_redraw()


func clear_bulletin() -> void:
	event_views = []
	_active_event_ids = {}
	_announcement_seen = {}
	bulletin = {"announcements": [], "events": []}
	queue_redraw()


func _show_announcement_banner(entry: Dictionary) -> void:
	var urgent := String(entry.get("kind", "normal")) == "urgent"
	var text := ("紧急公告 · " if urgent else "公告 · ") + String(entry.get("text", ""))
	add_banner(text, WARN if urgent else GOLD, 6.0)


func side_window_open() -> bool:
	return bag_open() and _bag._character_panel.main_tab == "equipment"


func move_vector() -> Vector2:
	if not online or (has_self and not self_alive) or (input_blocked() and not side_window_open()):
		return Vector2.ZERO
	return _stick_vector


func view_size() -> Vector2:
	if size.x > 0.5 and size.y > 0.5:
		return size
	return get_viewport_rect().size


func compact_active() -> bool:
	return compact_manual or (crowd_count >= AUTO_COMPACT_UNITS and not _compact_dismissed)


func compact_toggle_rect() -> Rect2:
	var rects := layout_rects()
	var minimap_rect: Rect2 = rects["minimap"]
	return Rect2(minimap_rect.position.x - 58.0, minimap_rect.position.y, 54.0, 20.0)


func toggle_compact() -> void:
	if compact_active():
		compact_manual = false
		_compact_dismissed = crowd_count >= AUTO_COMPACT_UNITS
	else:
		compact_manual = true
		_compact_dismissed = false
	_reset_stick()
	queue_redraw()


func set_compact_mode(enabled: bool) -> void:
	if enabled == compact_active():
		return
	compact_manual = enabled
	_compact_dismissed = not enabled
	_reset_stick()
	queue_redraw()


func set_crowd_count(count: int) -> void:
	var clamped := maxi(0, count)
	if clamped < AUTO_COMPACT_UNITS:
		_compact_dismissed = false
	if crowd_count == clamped:
		return
	var was_compact := compact_active()
	crowd_count = clamped
	if compact_active() != was_compact:
		queue_redraw()


# Central area left clear by persistent HUD chrome. The touch controls still
# overlay its lower corners, so this is a conservative measure for evidence.
func combat_playfield() -> Rect2:
	var rects := layout_rects()
	var safe: Rect2 = rects["safe"]
	var compact := compact_active()
	var left_inset := 12.0 if compact else 168.0
	var right_inset := 12.0 if compact else 260.0
	var top_inset := 10.0 if compact else 110.0
	var bottom_inset := 46.0 if compact else 44.0
	var x0 := safe.position.x + left_inset
	var x1 := safe.end.x - right_inset
	var y0 := safe.position.y + top_inset
	var y1 := safe.end.y - bottom_inset
	if x1 <= x0 or y1 <= y0:
		return Rect2()
	return Rect2(x0, y0, x1 - x0, y1 - y0)


func _safe_area() -> Rect2:
	if safe_area_override.has_area():
		return safe_area_override
	var base := view_size()
	var area := Rect2(Vector2.ZERO, base)
	if OS.has_feature("mobile"):
		var logical := TOUCH_MOVE.logical_safe_area(base,
			Vector2(DisplayServer.window_get_size()), Rect2(DisplayServer.get_display_safe_area()))
		if logical.has_area() and (safe_area_override.has_area() or base.is_equal_approx(get_viewport_rect().size)):
			area = logical
	if notch_left:
		area.position.x += 44.0
		area.size.x -= 44.0
	elif notch_right:
		area.size.x -= 44.0
	return area


func _skill_slot_center(rects: Dictionary, index: int) -> Vector2:
	if index <= 0:
		return rects.get("skill_center", Vector2.ZERO)
	var origin: Vector2 = (rects["actions"] as Rect2).position
	var slot: Array = SKILL_SLOTS[clampi(index, 0, SKILL_SLOTS.size() - 1)]
	return origin + (slot[0] as Vector2)


func layout_rects() -> Dictionary:
	var frame := _safe_area()
	var safe := frame.grow(-SAFE_MARGIN)
	var scale := minf(1.0, safe.size.x / HEADER_WIDTH)
	var origin := safe.position
	var header_w := safe.size.x / scale
	var hr := func(local: Rect2) -> Rect2:
		return Rect2(origin + local.position * scale, local.size * scale)
	var identity: Rect2 = hr.call(Rect2(Vector2.ZERO, IDENTITY_SIZE))
	var target: Rect2 = hr.call(Rect2(Vector2((header_w - TARGET_SIZE.x) * 0.5, 2.0), TARGET_SIZE))
	var drop_layout := _target_drop_local_layout(header_w)
	var target_drop_bar := Rect2()
	var target_drops: Array[Rect2] = []
	var target_drop_more := Rect2()
	if not drop_layout.is_empty():
		target_drop_bar = hr.call(drop_layout["bar"])
		for slot_rect: Rect2 in drop_layout["slots"]:
			target_drops.append(hr.call(slot_rect))
		target_drop_more = hr.call(drop_layout["more"])
	var map_local := Rect2(Vector2(header_w - MINIMAP_SIZE.x, 0.0), MINIMAP_SIZE)
	var minimap_rect: Rect2 = hr.call(map_local)
	var nav_local := Rect2(Vector2(map_local.position.x - NAV_SIZE.x - 1.0, 0.0), NAV_SIZE)
	var nav: Rect2 = hr.call(nav_local)
	var change_local := Rect2(map_local.position + Vector2(0.0, 94.0), Vector2(103.0, 18.0))
	var change_server: Rect2 = hr.call(change_local)
	var event_rect := Rect2(Vector2(change_server.position.x - 6.0 - EVENT_SIZE.x,
		change_server.get_center().y - EVENT_SIZE.y * 0.5), EVENT_SIZE)
	var nav_slots: Array[Rect2] = []
	for index in TOP_ENTRIES.size():
		nav_slots.append(hr.call(Rect2(nav_local.position + Vector2(index * 40.0, 0.0), Vector2(34.0, 40.0))))
	var bag: Rect2 = nav_slots[3] if moon.shortcuts.is_empty() or "背包" not in moon.shortcuts else nav_slots[moon.shortcuts.find("背包")]
	var quest_rect := Rect2(safe.position + Vector2(0.0, 74.0), QUEST_SIZE)
	var quest_heading := Rect2(quest_rect.position, Vector2(QUEST_SIZE.x, 25.0))
	var stick_rect := Rect2(Vector2(safe.position.x + 50.0, safe.end.y - 162.0), Vector2(STICK_SIZE, STICK_SIZE))
	var stick_c := stick_rect.get_center()
	var actions_origin := Vector2(safe.end.x - ACTIONS_SIZE.x, safe.end.y - 222.0)
	var attack_c := actions_origin + Vector2(178.0, 134.0)
	var attack := Rect2(attack_c - Vector2(ATTACK_RADIUS, ATTACK_RADIUS), Vector2(ATTACK_RADIUS * 2.0, ATTACK_RADIUS * 2.0))
	var skill_c := actions_origin + Vector2(125.0, 67.0)
	var skill := Rect2(skill_c - Vector2(SKILL_RADIUS, SKILL_RADIUS), SKILL_SIZE)
	var auto_c := actions_origin + Vector2(225.0, 70.0)
	var auto_rect := Rect2(auto_c - AUTO_SIZE * 0.5, AUTO_SIZE)
	var aim_c := actions_origin + Vector2(171.0, 23.0)
	var aim := Rect2(aim_c - Vector2(20.0, 20.0), Vector2(40.0, 40.0))
	var cycle_c := actions_origin + Vector2(228.0, 174.0)
	var cycle := Rect2(cycle_c - Vector2(14.0, 14.0), Vector2(28.0, 28.0))
	var actions := Rect2(actions_origin, ACTIONS_SIZE)
	var left := stick_rect.end.x + 6.0
	var right := actions.position.x - 4.0
	if moon.opened():
		right = moon.panel(self).position.x - 6
		left = safe.position.x + 112
		stick_rect.position.x = safe.position.x
		stick_c = stick_rect.get_center()
	var width := minf(552.0, right - left)
	var footer := Rect2(Vector2(clampf(safe.get_center().x - width * 0.5, left, right - width),
		safe.end.y - 68.0), Vector2(width, 68))
	var consumables := Rect2(footer.end - Vector2(270, 59), CONSUMABLES_SIZE)
	var chat := Rect2(footer.position - Vector2(0, 40), CHAT_SIZE)
	var pickup := Rect2(Vector2(safe.get_center().x - PICKUP_SIZE.x * 0.5,
		chat.position.y - 4.0 - PICKUP_SIZE.y), PICKUP_SIZE)
	var interact := Rect2(Vector2(safe.get_center().x - INTERACT_SIZE.x * 0.5,
		pickup.position.y - 8.0 - INTERACT_SIZE.y), INTERACT_SIZE)
	var network := Rect2(Vector2(safe.position.x + 6.0, safe.end.y - 18.0), NETWORK_SIZE)
	var duel_rect := Rect2(Vector2(safe.end.x - DUEL_SIZE.x,
		safe.position.y + MINIMAP_SIZE.y * scale + 8.0), DUEL_SIZE)
	var dialogue := Rect2(Vector2(safe.get_center().x - DIALOGUE_SIZE.x * 0.5,
		actions_origin.y - DIALOGUE_SIZE.y - 4.0), DIALOGUE_SIZE)
	return {
		"area": frame, "safe": safe, "header_scale": scale, "header_width": header_w,
		"identity": identity, "target": target, "nav": nav, "minimap": minimap_rect,
		"target_drop_bar": target_drop_bar, "target_drops": target_drops, "target_drop_more": target_drop_more,
		"change_server": change_server, "event": event_rect, "bag": bag,
		"bag_size": BAG_SIZE, "nav_slots": nav_slots,
		"quest": quest_rect, "quest_heading": quest_heading,
		"footer": footer,
		"stick": stick_rect, "stick_center": stick_c,
		"actions": actions, "attack": attack, "attack_center": attack_c,
		"skill": skill, "skill_center": skill_c, "auto": auto_rect,
		"aim": aim, "cycle": cycle, "consumables": consumables,
		"pickup": pickup, "interact": interact, "hint": chat, "chat": chat,
		"network": network, "dialogue": dialogue, "duel": duel_rect,
	}


func _target_drop_local_layout(header_w: float) -> Dictionary:
	if _target_drops.is_empty() or int(target_view.get("warning", 0)) > 0:
		return {}
	var shown: Array[Dictionary] = []
	for index in mini(TARGET_DROP_MAX, _target_drops.size()):
		shown.append(_target_drops[index])
	var count := shown.size() + 1
	var bar := Rect2(Vector2((header_w - TARGET_SIZE.x) * 0.5, 50.0), Vector2(TARGET_SIZE.x, TARGET_DROP_BAR_HEIGHT))
	var pitch := TARGET_DROP_SLOT + TARGET_DROP_GAP
	var total_w := float(count) * TARGET_DROP_SLOT + float(count - 1) * TARGET_DROP_GAP
	var start_x := bar.position.x + (bar.size.x - total_w) * 0.5
	var slot_y := bar.position.y + (bar.size.y - TARGET_DROP_SLOT) * 0.5
	var slots: Array[Rect2] = []
	for index in shown.size():
		slots.append(Rect2(Vector2(start_x + float(index) * pitch, slot_y), Vector2(TARGET_DROP_SLOT, TARGET_DROP_SLOT)))
	var more := Rect2(Vector2(start_x + float(shown.size()) * pitch, slot_y), Vector2(TARGET_DROP_SLOT, TARGET_DROP_SLOT))
	return {
		"bar": bar, "slots": slots, "more": more, "entries": shown,
		"hidden": maxi(0, _target_drops.size() - TARGET_DROP_MAX),
	}


func _target_drop_hit(point: Vector2) -> int:
	if _target_drops.is_empty() or input_blocked() or dialogue_visible:
		return -1
	var rects := layout_rects()
	var more: Rect2 = rects.get("target_drop_more", Rect2())
	if more.has_area() and more.grow(2.0).has_point(point):
		return TARGET_DROP_MORE
	var slots: Array = rects.get("target_drops", [])
	for index in slots.size():
		if (slots[index] as Rect2).grow(1.5).has_point(point):
			return index
	return -1


func _target_drop_lines(entry: Dictionary) -> Dictionary:
	var def: Dictionary = entry["definition"]
	var kind := String(entry["kind"])
	var rarity := String(entry["rarity"])
	var sub_parts: Array[String] = [UI.rarity_label(rarity), String(TARGET_DROP_KIND_LABELS.get(kind, "物品"))]
	if kind == "equipment":
		var slot_label := String(TARGET_DROP_SLOT_LABELS.get(String(def.get("slot", "")), ""))
		if not slot_label.is_empty():
			sub_parts.append(slot_label)
	var lines: Array[String] = []
	if kind == "equipment":
		var stats: Array[String] = []
		var attack := int(def.get("attack_bonus", 0))
		var defense := int(def.get("defense_bonus", 0))
		var max_hp := int(def.get("max_hp_bonus", 0))
		if attack > 0:
			stats.append("攻击 +%d" % attack)
		if defense > 0:
			stats.append("防御 +%d" % defense)
		if max_hp > 0:
			stats.append("生命 +%d" % max_hp)
		lines.append("  ".join(stats) if not stats.is_empty() else "无基础属性")
		lines.append("T%d · 需 Lv.%d" % [maxi(1, int(def.get("tier", 1))), maxi(1, int(def.get("level_req", 1)))])
	elif kind == "material":
		lines.append("强化与制作所需的材料")
	elif kind == "title":
		lines.append("佩戴后展示的称号")
	else:
		lines.append(_target_drop_use_text(def))
	return {"sub": " · ".join(sub_parts), "lines": lines}


func _target_drop_use_text(def: Dictionary) -> String:
	var use: Variant = def.get("use", {})
	if not use is Dictionary:
		return "特殊物品"
	var use_map: Dictionary = use
	if int(use_map.get("heal_hp", 0)) > 0:
		return "使用：回复 %d 生命" % int(use_map.get("heal_hp", 0))
	if int(use_map.get("heal_pct", 0)) > 0:
		return "使用：回复 %d%% 生命" % int(use_map.get("heal_pct", 0))
	if int(use_map.get("xp", 0)) > 0:
		return "使用：获得 %d 经验" % int(use_map.get("xp", 0))
	if String(use_map.get("travel", "")) == "random":
		return "使用：随机传送至安全落点"
	if String(use_map.get("travel", "")) == "town":
		return "使用：传送回城镇"
	return "特殊物品"


func _target_drop_fit(text: String, max_units: int) -> String:
	var units := 0
	for index in text.length():
		var cost := 2 if text.substr(index, 1).unicode_at(0) > 0x2e7f else 1
		if units + cost > max_units:
			return text.substr(0, maxi(0, index - 1)) + "…"
		units += cost
	return text


func _draw_target_drops(header_w: float) -> void:
	var local := _target_drop_local_layout(header_w)
	if local.is_empty():
		return
	var bar: Rect2 = local["bar"]
	_plate(bar, Color("#1e1a16b8"), _src_color(Color("#8c6841"), 0.28), 6, 1)
	var entries: Array = local["entries"]
	var slots: Array = local["slots"]
	var active := target_drop_active()
	for index in slots.size():
		var slot: Rect2 = slots[index]
		var entry: Dictionary = entries[index]
		var rarity := String(entry["rarity"])
		var inner := slot.grow(-1.0)
		_plate(inner, UI.rarity_fill(rarity), _src_color(UI.rarity_color(rarity), 0.85), 4, 1, false)
		var icon_rect := inner.grow(-2.5)
		if not UI.item_icon(self, String(entry["id"]), icon_rect):
			UI.glyph(self, "bag", icon_rect, UI.rarity_color(rarity))
		if active == index:
			_rect_frame(slot.grow(0.6), GOLD, 1.5)
	var more: Rect2 = local["more"]
	_plate(more.grow(-1.0), Color("#272b28"), _src_color(BRASS, 0.85), 4, 1, false)
	_text(12, Vector2(more.position.x, more.position.y + 16.5), "?", GOLD,
		HORIZONTAL_ALIGNMENT_CENTER, more.size.x, true)
	if active == TARGET_DROP_MORE:
		_rect_frame(more.grow(0.6), GOLD, 1.5)
	if active < 0 or (active != TARGET_DROP_MORE and active >= entries.size()):
		return
	var title := ""
	var sub := ""
	var lines: Array[String] = []
	var tint := GOLD
	if active == TARGET_DROP_MORE:
		var hidden := int(local["hidden"])
		title = "掉落预览"
		sub = "可能还有更多掉落"
		if hidden > 0:
			sub = "另有 %d 种掉落未展示" % hidden
		lines.append("仅展示前 %d 种高优先级掉落" % mini(TARGET_DROP_MAX, _target_drops.size()))
	elif active < entries.size():
		var entry: Dictionary = entries[active]
		var def: Dictionary = entry["definition"]
		title = String(def.get("display_name", entry["id"]))
		tint = UI.rarity_color(String(entry["rarity"]))
		var detail := _target_drop_lines(entry)
		sub = String(detail["sub"])
		for line: String in detail["lines"]:
			lines.append(line)
	var card := Rect2(Vector2(bar.position.x, bar.end.y + 4.0), Vector2(TARGET_SIZE.x, 36.0 + float(lines.size()) * 13.0))
	_plate(card, Color("#15130ff2"), _src_color(tint, 0.72), 6, 1)
	_text(12, card.position + Vector2(9.0, 17.0), _target_drop_fit(title, 32), tint, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	_text(9, card.position + Vector2(9.0, 30.0), _target_drop_fit(sub, 44), ASH)
	var line_y := card.position.y + 44.0
	for line in lines:
		_text(10, Vector2(card.position.x + 9.0, line_y), _target_drop_fit(line, 38), PAPER)
		line_y += 13.0


func attack_center() -> Vector2:
	return layout_rects()["attack_center"]


func stick_center() -> Vector2:
	return layout_rects()["stick_center"]


func _upgrade_prompt() -> Dictionary:
	if not online or not has_self or not self_alive or _bag == null or input_blocked():
		return {}
	var value: Variant = _bag.call("active_upgrade_prompt")
	return value if value is Dictionary else {}


func _upgrade_card_rect(rects: Dictionary) -> Rect2:
	var safe: Rect2 = rects["safe"]
	var scale := float(rects["header_scale"])
	var width := 168.0
	var height := 76.0
	return Rect2(safe.end.x - width, safe.position.y + MINIMAP_SIZE.y * scale + 52.0, width, height)


func _upgrade_card_equip_rect(rects: Dictionary) -> Rect2:
	var card := _upgrade_card_rect(rects)
	return Rect2(card.position.x + 8.0, card.position.y + 50.0, card.size.x - 16.0, 20.0)


func _upgrade_card_close_rect(rects: Dictionary) -> Rect2:
	var card := _upgrade_card_rect(rects)
	return Rect2(card.end.x - 24.0, card.position.y + 4.0, 20.0, 20.0)


func _upgrade_summary(delta: Variant) -> String:
	var best_index := -1
	var best_weight := 0
	if delta is Array:
		for index in mini(3, (delta as Array).size()):
			var amount := int((delta as Array)[index])
			if amount <= 0:
				continue
			var weight := amount * int([4, 3, 1][index])
			if weight > best_weight:
				best_weight = weight
				best_index = index
	if best_index < 0:
		return "属性更优"
	return "%s +%d" % [String(["攻击", "防御", "生命"][best_index]),
		int((delta as Array)[best_index])]


func _upgrade_fit(text: String, max_units: int) -> String:
	var units := 0
	for index in text.length():
		var cost := 2 if text.substr(index, 1).unicode_at(0) > 0x2e7f else 1
		if units + cost > max_units:
			return text.substr(0, maxi(0, index - 1)) + "…"
		units += cost
	return text


func _process(delta: float) -> void:
	moon.tick(self, delta)
	if not invite.is_empty() and Time.get_ticks_msec() >= invite.expires:
		invite = {}
	if hurt > 0.0:
		hurt = maxf(0.0, hurt - delta * 2.6)
	if _bag != null and _bag.is_open():
		_bag.set_safe_area(_safe_area())
	if _map_panel != null and _map_panel.is_open():
		_map_panel.set_safe_area(_safe_area())
	_update_vignette()
	var keep: Array[Dictionary] = []
	for entry in floaters:
		entry["age"] = float(entry["age"]) + delta
		if float(entry["age"]) < float(entry["duration"]):
			keep.append(entry)
	floaters = keep
	var kept_banners: Array[Dictionary] = []
	for entry in _banners:
		entry["age"] = float(entry["age"]) + delta
		if float(entry["age"]) < float(entry["duration"]):
			kept_banners.append(entry)
	_banners = kept_banners
	var kept_relics: Array[Dictionary] = []
	for entry in _relic_reveals:
		entry["age"] = float(entry["age"]) + delta
		if float(entry["age"]) < float(entry["duration"]):
			kept_relics.append(entry)
	_relic_reveals = kept_relics
	if not event_views.is_empty():
		var remaining_events: Array[Dictionary] = []
		for entry in event_views:
			entry["remaining_s"] = float(entry.get("remaining_s", 0.0)) - delta
			if float(entry["remaining_s"]) > 0.0:
				remaining_events.append(entry)
		if remaining_events.size() != event_views.size():
			queue_redraw()
		event_views = remaining_events
	if _consumables != null:
		_sync_consumables()
	if visible:
		queue_redraw()


func _can_skill() -> bool:
	return online and has_self and self_alive and not input_blocked() and not dialogue_visible and not skill_id.is_empty()


func _skill_ready() -> bool:
	return _can_skill() and self_skill_cd == 0


func _interact_npc() -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	for view in npc_views:
		if not bool(view.get("in_range", false)) or not bool(view.get("alive", true)):
			continue
		var position: Vector3 = view.get("world_pos", Vector3.ZERO)
		var distance := Vector2(position.x - self_world_xz.x, position.z - self_world_xz.y).length()
		if best.is_empty() or distance < best_distance:
			best = view
			best_distance = distance
	for view in portal_views:
		if not bool(view.get("in_range", false)):
			continue
		var position: Vector3 = view.get("world_pos", Vector3.ZERO)
		var distance := Vector2(position.x - self_world_xz.x, position.z - self_world_xz.y).length()
		if best.is_empty() or distance < best_distance:
			best = view
			best_distance = distance
	return best


func _interact_active() -> bool:
	return online and has_self and self_alive and not input_blocked() and not dialogue_visible and not _interact_npc().is_empty()


func _duel_opponent_view() -> Dictionary:
	for view in remote_views:
		if String(view.get("id", "")) == duel_opponent_id:
			return view
	return {}


func _duel_candidate() -> Dictionary:
	var best: Dictionary = {}
	var best_distance := DUEL_RANGE
	for view in remote_views:
		var id := String(view.get("id", ""))
		if id.is_empty() or id == self_id or id == duel_opponent_id:
			continue
		if int(view.get("hp", 0)) <= 0 or not bool(view.get("alive", true)):
			continue
		if bool(view.get("in_safe", false)):
			continue
		var position: Vector3 = view.get("world_pos", Vector3.ZERO)
		var distance := Vector2(position.x - self_world_xz.x, position.z - self_world_xz.y).length()
		if distance <= best_distance:
			best = view
			best_distance = distance
	return best


func _duel_button_active() -> bool:
	if not online or not has_self or not self_alive or input_blocked() or dialogue_visible:
		return false
	if not duel_opponent_id.is_empty() or not duel_invite_from.is_empty():
		return true
	if in_safe_zone:
		return false
	return not _duel_candidate().is_empty()


func _duel_target_id() -> String:
	if not duel_opponent_id.is_empty():
		return ""
	if not duel_invite_from.is_empty():
		return duel_invite_from
	var candidate := _duel_candidate()
	return String(candidate.get("id", ""))


func _request_duel() -> void:
	if not _duel_button_active():
		if ui_audio != null and online and has_self:
			ui_audio.play("cancel")
		return
	if ui_audio != null:
		ui_audio.play("tap")
	duel_requested.emit(_duel_target_id())


func _request_skill() -> void:
	_request_skill_slot(0)


func _request_moonlight() -> void:
	if not self_alive or input_blocked() or not online:
		return
	moonlight_requested.emit()


func _request_skill_slot(index: int) -> void:
	if not _skill_slot_usable(index):
		if ui_audio != null and online and has_self and self_alive:
			ui_audio.play("cancel")
		return
	var sid := _quickbar_skill_id(index)
	if sid.is_empty():
		return
	if ui_audio != null:
		ui_audio.play("tap")
	skill_requested.emit(sid)


func notify_bag(text: String, tint := PAPER) -> void:
	if _bag != null:
		_bag.show_toast(text, tint)


func _request_auto() -> void:
	if not online or not has_self or input_blocked() or dialogue_visible:
		return
	var next := not auto_active
	if next and not self_alive:
		if ui_audio != null:
			ui_audio.play("cancel")
		return
	if next:
		_reset_inputs()
	if ui_audio != null:
		ui_audio.play("tap")
	auto_requested.emit(next)


func _request_interact() -> void:
	var view := _interact_npc()
	if view.is_empty() or not online or not has_self or not self_alive or input_blocked() or dialogue_visible:
		if ui_audio != null and online and has_self:
			ui_audio.play("cancel")
		return
	if ui_audio != null:
		ui_audio.play("tap")
	interact_requested.emit(String(view.get("id", "")))


func _input(event: InputEvent) -> void:
	if moon.opened():
		moon.input(self, event)
		return
	if not visible or not is_inside_tree():
		return
	var rects := layout_rects()
	_change_server_rect = rects["change_server"]
	_pickup_rect = rects["pickup"]
	if dialogue_visible:
		if event is InputEventKey:
			var dialogue_key := event as InputEventKey
			var dialogue_code := dialogue_key.keycode if dialogue_key.keycode != KEY_NONE else dialogue_key.physical_keycode
			if dialogue_key.pressed and not dialogue_key.echo and dialogue_code in [KEY_ESCAPE, KEY_E, KEY_SPACE, KEY_ENTER]:
				close_dialogue()
				get_viewport().set_input_as_handled()
		elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
			close_dialogue()
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			close_dialogue()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		var key_code := key.keycode if key.keycode != KEY_NONE else key.physical_keycode
		if key_code == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE:
			if key.pressed and not key.echo and not input_blocked() and _consumables != null \
				and bool(_consumables.call("close_popup")):
				_play_ui("cancel")
				get_viewport().set_input_as_handled()
				return
			if key.pressed and not key.echo and input_blocked():
				if _map_panel != null and _map_panel.is_open():
					_close_map()
				else:
					_close_bag()
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_M or key.physical_keycode == KEY_M:
			if key.pressed and not key.echo:
				_toggle_map()
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_B or key.physical_keycode == KEY_B:
			if key.pressed and not key.echo:
				_toggle_bag()
				get_viewport().set_input_as_handled()
			return
		if input_blocked():
			if key.pressed or key_code == KEY_SPACE or key.physical_keycode == KEY_SPACE:
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_H or key.physical_keycode == KEY_H:
			if key.pressed and not key.echo:
				toggle_compact()
				_play_ui("tap")
				get_viewport().set_input_as_handled()
			return
		if key_code in [KEY_EQUAL, KEY_KP_ADD] or key.physical_keycode in [KEY_EQUAL, KEY_KP_ADD]:
			if key.pressed and not key.echo:
				zoom_requested.emit(1.0 / zoom_step)
				get_viewport().set_input_as_handled()
			return
		if key_code in [KEY_MINUS, KEY_KP_SUBTRACT] or key.physical_keycode in [KEY_MINUS, KEY_KP_SUBTRACT]:
			if key.pressed and not key.echo:
				zoom_requested.emit(zoom_step)
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_0 or key.physical_keycode == KEY_0:
			if key.pressed and not key.echo:
				zoom_requested.emit(0.0)
				get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_SPACE or key.physical_keycode == KEY_SPACE:
			if not key.pressed:
				_set_attack(false)
				get_viewport().set_input_as_handled()
			elif not key.echo:
				if _can_attack():
					_set_attack(true)
					get_viewport().set_input_as_handled()
			return
		if key_code == KEY_F or key.physical_keycode == KEY_F:
			if key.pressed and not key.echo:
				_try_pickup_nearest()
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_Q or key.physical_keycode == KEY_Q:
			if key.pressed and not key.echo:
				_request_skill()
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_1 or key.physical_keycode == KEY_1:
			if key.pressed and not key.echo:
				_request_skill_slot(1)
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_2 or key.physical_keycode == KEY_2:
			if key.pressed and not key.echo:
				_request_skill_slot(2)
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_3 or key.physical_keycode == KEY_3:
			if key.pressed and not key.echo:
				_request_skill_slot(3)
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_E or key.physical_keycode == KEY_E:
			if key.pressed and not key.echo:
				_request_interact()
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_G or key.physical_keycode == KEY_G:
			if key.pressed and not key.echo:
				_request_duel()
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_R or key.physical_keycode == KEY_R:
			if key.pressed and not key.echo:
				_request_auto()
				get_viewport().set_input_as_handled()
			return
		if key_code == KEY_V or key.physical_keycode == KEY_V:
			if key.pressed and not key.echo:
				_request_moonlight()
				get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_TAB or key.physical_keycode == KEY_TAB:
			if key.pressed and not key.echo and _can_select():
				_cycle_target()
				get_viewport().set_input_as_handled()
			return
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if not input_blocked() and not dialogue_visible and _handle_pinch_touch(touch):
			get_viewport().set_input_as_handled()
			return
		if touch.canceled:
			if _map_panel != null and _map_panel.is_open():
				_map_panel.cancel_pointer(touch.index)
			else:
				if _consumables != null:
					_consumables.call("cancel_pointer", touch.index)
				_release_pointer(touch.index)
			get_viewport().set_input_as_handled()
			return
		if touch.pressed:
			if _pointer_press(touch.position, touch.index, true):
				get_viewport().set_input_as_handled()
		else:
			if _map_panel != null and _map_panel.is_open():
				_map_panel.handle_release(touch.position, touch.index)
				get_viewport().set_input_as_handled()
				return
			if _consumables != null and _consumables.visible \
				and bool(_consumables.call("handle_release", touch.position, touch.index)):
				get_viewport().set_input_as_handled()
				return
			_release_pointer(touch.index)
			if _attack_finger == -1 and _stick_finger == -1 and not input_blocked():
				return
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _pinch_active and _handle_pinch_drag(drag):
			get_viewport().set_input_as_handled()
			return
		if _map_panel != null and _map_panel.is_open():
			_map_panel.handle_drag(drag.position, drag.index)
			get_viewport().set_input_as_handled()
			return
		if input_blocked():
			if side_window_open() and drag.index == _stick_finger:
				_update_stick(drag.position)
			get_viewport().set_input_as_handled()
			return
		if _consumables != null and _consumables.visible:
			_consumables.call("handle_drag", drag.position, drag.index)
		if drag.index == _stick_finger:
			_update_stick(drag.position)
			get_viewport().set_input_as_handled()
		elif drag.index == _attack_finger and drag.position.distance_to(attack_center()) > ATTACK_RADIUS * 1.45:
			_attack_finger = -1
			_set_attack(false)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if _map_panel != null and _map_panel.is_open():
			if button.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				if button.pressed:
					_map_panel.handle_wheel(button.position, button.button_index)
				get_viewport().set_input_as_handled()
				return
			if button.button_index != MOUSE_BUTTON_LEFT:
				return
			if button.pressed:
				_map_panel.handle_press(button.position, -1)
			else:
				_map_panel.handle_release(button.position, -1)
			get_viewport().set_input_as_handled()
			return
		if button.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and button.pressed:
			if not input_blocked():
				zoom_requested.emit(1.0 / zoom_step if button.button_index == MOUSE_BUTTON_WHEEL_UP else zoom_step)
				get_viewport().set_input_as_handled()
			return
		if button.button_index == MOUSE_BUTTON_RIGHT:
			if button.pressed and not input_blocked() and not dialogue_visible and _consumables != null \
				and _consumables.visible and bool(_consumables.call("handle_secondary", button.position)):
				get_viewport().set_input_as_handled()
			return
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		if button.pressed:
			if _pointer_press(button.position, -1, false):
				get_viewport().set_input_as_handled()
		else:
			if input_blocked():
				if _mouse_stick:
					_reset_stick()
				get_viewport().set_input_as_handled()
				return
			if _consumables != null and _consumables.visible \
				and bool(_consumables.call("handle_release", button.position, -1)):
				get_viewport().set_input_as_handled()
				return
			if _mouse_attack:
				_mouse_attack = false
				_attack_finger = -1
				_set_attack(false)
				get_viewport().set_input_as_handled()
			if _mouse_stick:
				_mouse_stick = false
				_stick_finger = -1
				_reset_stick()
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _map_panel != null and _map_panel.is_open():
			_map_panel.handle_drag(motion.position, -1)
			get_viewport().set_input_as_handled()
			return
		if input_blocked() or dialogue_visible:
			if side_window_open() and _mouse_stick:
				_update_stick(motion.position)
			if _target_drop_hover != -1:
				_target_drop_hover = -1
				queue_redraw()
			return
		if _consumables != null and _consumables.visible:
			_consumables.call("handle_motion", motion.position)
		var hover_hit := _target_drop_hit(motion.position)
		if hover_hit != _target_drop_hover:
			_target_drop_hover = hover_hit
			queue_redraw()
		if _mouse_stick:
			_update_stick(motion.position)


func _pointer_press(point: Vector2, index: int, is_touch: bool) -> bool:
	if moon.opened():
		moon.tap(self, point)
		return true
	if dialogue_visible:
		close_dialogue()
		return true
	if _map_panel != null and _map_panel.is_open():
		_map_panel.handle_press(point, index)
		return true
	if input_blocked():
		if side_window_open() and self_alive and point.distance_to(stick_center()) <= STICK_RADIUS * 1.45:
			if is_touch and _stick_finger == -1:
				_stick_finger = index
			elif not is_touch:
				_mouse_stick = true
			else:
				return true
			_update_stick(point)
			return true
		_bag.handle_tap(point)
		return true
	if _onboarding_visible() and onboarding_dismiss_rect(layout_rects()).has_point(point):
		_onboarding.dismiss()
		_play_ui("cancel")
		queue_redraw()
		return true
	if _consumables != null and _consumables.visible \
			and bool(_consumables.call("handle_press", point, index, is_touch)):
		return true
	var drop_hit := _target_drop_hit(point)
	if drop_hit >= 0:
		_target_drop_pinned = -1 if _target_drop_pinned == drop_hit else drop_hit
		_play_ui("tap")
		queue_redraw()
		return true
	if _target_drop_pinned >= 0:
		_target_drop_pinned = -1
		queue_redraw()
	var upgrade_prompt := _upgrade_prompt()
	if not upgrade_prompt.is_empty():
		var prompt_rects := layout_rects()
		if _upgrade_card_close_rect(prompt_rects).has_point(point):
			_bag.call("dismiss_active_upgrade")
			_play_ui("cancel")
			queue_redraw()
			return true
		if _upgrade_card_equip_rect(prompt_rects).has_point(point):
			_bag.call("accept_active_upgrade")
			queue_redraw()
			return true
	var compact := compact_active()
	if compact and compact_toggle_rect().has_point(point):
		_play_ui("tap")
		toggle_compact()
		return true
	if not compact and change_server_available and _change_server_rect.has_point(point):
		_play_ui("tap")
		change_server_requested.emit()
		return true
	var minimap_rect: Rect2 = layout_rects()["minimap"]
	if online and has_self and minimap_rect.has_point(point):
		_toggle_map()
		return true
	var rects := layout_rects()
	if online and has_self and moon.press(self, point, rects, compact):
		return true
	if online and has_self and not input_blocked():
		if (rects["aim"] as Rect2).has_point(point):
			_toggle_aim()
			return true
		if (rects["cycle"] as Rect2).has_point(point):
			_tap_cycle()
			return true
		if _duel_button_active() and (rects["duel"] as Rect2).has_point(point):
			_request_duel()
			return true
		if (rects["auto"] as Rect2).has_point(point):
			_request_auto()
			return true
		for slot_index in 4:
			var slot_center := _skill_slot_center(rects, slot_index)
			if point.distance_to(slot_center) <= SKILL_RADIUS * 1.15:
				_request_skill_slot(slot_index)
				return true
		if _interact_active() and (rects["interact"] as Rect2).has_point(point):
			_request_interact()
			return true
	if _pickup_button_active() and _pickup_rect.has_point(point):
		_request_nearest_pickup()
		return true
	if _can_select() and _tap_target_card(point, layout_rects()):
		return true
	if _can_attack() and point.distance_to(attack_center()) <= ATTACK_RADIUS * 1.15:
		if is_touch:
			_attack_finger = index
		else:
			_mouse_attack = true
		_set_attack(true)
		return true
	if online and (not has_self or self_alive) and not input_blocked():
		var stick_free := _stick_finger == -1 if is_touch else not _mouse_stick
		if stick_free and point.distance_to(stick_center()) <= STICK_RADIUS * 1.45:
			if is_touch:
				_stick_finger = index
			else:
				_mouse_stick = true
			_update_stick(point)
			return true
	var drop_id := drop_at(point)
	if not drop_id.is_empty():
		_request_pickup(drop_id)
		return true
	if _can_select() and _tap_monster(point):
		return true
	return false


func _toggle_bag(section := "bag") -> void:
	if not online or not has_self or not has_growth or _bag == null:
		if ui_audio != null:
			ui_audio.play("cancel")
		return
	if _map_panel != null and _map_panel.is_open():
		_close_map(false)
	if _bag.is_open():
		_close_bag()
		return
	_reset_inputs()
	_bag.set_safe_area(_safe_area())
	_bag.set_character_name(self_name)
	_bag.open_panel({"alive": self_alive, "hp": self_hp, "max_hp": self_max_hp, "mp": self_mp, "max_mp": self_max_mp, "growth": self_growth}, section)
	if ui_audio != null:
		ui_audio.play("tap")
	queue_redraw()


func _close_bag() -> void:
	if _bag != null and _bag.is_open():
		_bag.close_panel()
	queue_redraw()


func _pickup_target() -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	var fallback: Dictionary = {}
	var fallback_distance := INF
	for view in drop_views:
		if not bool(view.get("in_range", false)):
			continue
		var distance := float(view.get("distance", INF))
		if bool(view.get("owned_by_self", true)):
			if distance < best_distance:
				best = view
				best_distance = distance
		elif distance < fallback_distance:
			fallback = view
			fallback_distance = distance
	if not best.is_empty():
		return best
	return fallback


func _pickup_button_active() -> bool:
	if not online or not has_self or not self_alive or input_blocked():
		return false
	if pickup_pending:
		return true
	return not _pickup_target().is_empty()


func _request_pickup(drop_id: String) -> void:
	if not online or not has_self or not self_alive or pickup_pending or drop_id.is_empty():
		if ui_audio != null and online and has_self:
			ui_audio.play("cancel")
		return
	if ui_audio != null:
		ui_audio.play("tap")
	pickup_requested.emit(drop_id)
	queue_redraw()


func _request_nearest_pickup() -> void:
	if pickup_pending:
		return
	var target := _pickup_target()
	if target.is_empty():
		if ui_audio != null:
			ui_audio.play("cancel")
		return
	_request_pickup(String(target.get("id", "")))


func _try_pickup_nearest() -> void:
	if not online or not has_self or not self_alive or input_blocked() or pickup_pending:
		return
	_request_nearest_pickup()


func drop_anchor(view: Dictionary) -> Vector2:
	var id := String(view.get("id", ""))
	if _drop_label_rects.has(id):
		return _drop_label_rects[id].get_center()
	return _project(view.get("world_pos", Vector3.ZERO))


func drop_at(point: Vector2) -> String:
	if not online or not has_self or camera == null or not is_instance_valid(camera):
		return ""
	var best_id := ""
	var best_screen := INF
	var best_world := INF
	var viewport := Rect2(Vector2.ZERO, view_size())
	for view in drop_views:
		var id := String(view.get("id", ""))
		var anchor := drop_anchor(view)
		if not viewport.has_point(anchor):
			continue
		if _drop_label_rects.has(id) and _drop_label_rects[id].has_point(point):
			return id
		var screen_distance := point.distance_to(anchor)
		if screen_distance > 38.0:
			continue
		var world_distance := float(view.get("distance", INF))
		if screen_distance < best_screen - 0.01 \
				or (absf(screen_distance - best_screen) <= 0.01 and world_distance < best_world):
			best_id = String(view.get("id", ""))
			best_screen = screen_distance
			best_world = world_distance
	return best_id


func _can_select() -> bool:
	return online and has_self and self_alive and not input_blocked()


func _monster_distance(view: Dictionary) -> float:
	var position: Vector3 = view["world_pos"]
	return Vector2(position.x - self_world_xz.x, position.z - self_world_xz.y).length()


func _target_before(a: Dictionary, b: Dictionary) -> bool:
	var da := float(a.get("distance", 0.0))
	var db := float(b.get("distance", 0.0))
	if absf(da - db) > 1e-6:
		return da < db
	return String(a.get("id", "")) < String(b.get("id", ""))


func _selectable_monsters() -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	if not _can_select():
		return candidates
	for view in monster_views:
		if int(view.get("hp", 0)) <= 0:
			continue
		var distance := _monster_distance(view)
		if distance > select_range_m + 1e-6:
			continue
		candidates.append({"id": String(view.get("id", "")), "distance": distance})
	candidates.sort_custom(Callable(self, "_target_before"))
	return candidates


static func _segment_distance(point: Vector2, a: Vector2, b: Vector2) -> float:
	var edge := b - a
	var length_squared := edge.length_squared()
	if length_squared < 1e-6:
		return point.distance_to(a)
	var t := clampf((point - a).dot(edge) / length_squared, 0.0, 1.0)
	return point.distance_to(a + edge * t)


func monster_at(point: Vector2) -> String:
	if not _can_select():
		return ""
	var best_id := ""
	var best_screen := INF
	var best_world := INF
	for view in monster_views:
		if int(view.get("hp", 0)) <= 0:
			continue
		var distance := _monster_distance(view)
		if distance > select_range_m + 1e-6:
			continue
		var base: Vector3 = view["world_pos"]
		var foot := _project(base)
		var head := _project(base + Vector3.UP * (float(view.get("height_m", 1.6)) + 0.25))
		if foot == Vector2.INF or head == Vector2.INF:
			continue
		var screen_distance := _segment_distance(point, foot, head)
		if screen_distance > 34.0:
			continue
		if screen_distance < best_screen - 0.01 \
				or (absf(screen_distance - best_screen) <= 0.01 and distance < best_world):
			best_id = String(view.get("id", ""))
			best_screen = screen_distance
			best_world = distance
	return best_id


func _request_target(target: String) -> void:
	if ui_audio != null:
		ui_audio.play("tap" if not target.is_empty() else "cancel")
	target_requested.emit(target)
	queue_redraw()


func _tap_target_card(point: Vector2, rects: Dictionary) -> bool:
	if target_view.is_empty():
		return false
	var rect: Rect2 = rects["target"]
	if not rect.has_point(point):
		return false
	if bool(target_view.get("selected", false)):
		_request_target("")
	elif not target_id.is_empty():
		_request_target(target_id)
	return true


func _tap_monster(point: Vector2) -> bool:
	var picked := monster_at(point)
	if picked.is_empty():
		return false
	var next := picked
	if picked == target_id and bool(target_view.get("selected", false)):
		next = ""
	_request_target(next)
	return true


func _cycle_target() -> void:
	var candidates := _selectable_monsters()
	if candidates.is_empty():
		return
	var next := String(candidates[0].get("id", ""))
	for index in range(candidates.size()):
		if String(candidates[index].get("id", "")) == target_id:
			next = String(candidates[(index + 1) % candidates.size()].get("id", ""))
			break
	if next == target_id:
		next = ""
	_request_target(next)


func _release_pointer(index: int) -> void:
	if index == _attack_finger:
		_attack_finger = -1
		_set_attack(false)
	if index == _stick_finger:
		_stick_finger = -1
		_reset_stick()


func _play_ui(clip: String) -> void:
	if ui_audio != null:
		ui_audio.play(clip)


func _toggle_aim() -> void:
	if not _can_select() or target_view.is_empty():
		_play_ui("cancel")
		return
	if bool(target_view.get("selected", false)):
		_request_target("")
	elif not target_id.is_empty():
		_request_target(target_id)
	else:
		_play_ui("cancel")


func _tap_cycle() -> void:
	if not _can_select():
		return
	if _selectable_monsters().is_empty():
		_play_ui("cancel")
		return
	_cycle_target()


func _update_stick(point: Vector2) -> void:
	_stick_vector = ((point - stick_center()) / 40.0).limit_length(1.0)
	if _stick_vector.length() < 0.12:
		_stick_vector = Vector2.ZERO


func _reset_stick() -> void:
	_stick_finger = -1
	_mouse_stick = false
	_stick_vector = Vector2.ZERO


func _reset_inputs() -> void:
	_reset_stick()
	_attack_finger = -1
	_mouse_attack = false
	_pinch_points.clear()
	_pinch_active = false
	_target_drop_hover = -1
	_target_drop_pinned = -1
	_set_attack(false)


func _pinch_excluded(point: Vector2) -> bool:
	var rects := layout_rects()
	var controls := [rects["actions"], rects["stick"], rects["attack"], rects["minimap"],
		rects["pickup"], rects["interact"], rects["duel"], rects["event"]]
	if not compact_active():
		controls.append(rects["identity"])
		controls.append(rects["target"])
		controls.append(rects["quest"])
		controls.append(rects["chat"])
		controls.append(rects["nav"])
	if not _upgrade_prompt().is_empty():
		controls.append(_upgrade_card_rect(rects))
	for rect: Rect2 in controls:
		if rect.has_point(point):
			return true
	return false


func _handle_pinch_touch(touch: InputEventScreenTouch) -> bool:
	if touch.pressed:
		if _pinch_points.size() < 2 and not _pinch_excluded(touch.position):
			_pinch_points[touch.index] = touch.position
			if _pinch_points.size() == 2:
				var points: Array = _pinch_points.values()
				_pinch_distance = (points[0] as Vector2).distance_to(points[1] as Vector2)
				_pinch_active = _pinch_distance > 8.0
				if _pinch_active:
					_reset_stick()
					_attack_finger = -1
					_mouse_attack = false
					_set_attack(false)
					return true
				_pinch_points.clear()
		return _pinch_active
	if _pinch_points.has(touch.index):
		var was_active := _pinch_active
		_pinch_points.erase(touch.index)
		if _pinch_active and _pinch_points.size() < 2:
			_pinch_active = false
			_pinch_points.clear()
		return was_active
	return false


func _handle_pinch_drag(drag: InputEventScreenDrag) -> bool:
	if not _pinch_points.has(drag.index):
		return false
	_pinch_points[drag.index] = drag.position
	if _pinch_points.size() < 2:
		return true
	var points: Array = _pinch_points.values()
	var distance := (points[0] as Vector2).distance_to(points[1] as Vector2)
	if distance > 8.0 and _pinch_distance > 8.0:
		var ratio := _pinch_distance / distance
		if absf(ratio - 1.0) > 0.012:
			zoom_requested.emit(ratio)
			_pinch_distance = distance
	return true


func _can_attack() -> bool:
	return online and has_self and self_alive and not input_blocked()


func _set_attack(pressed: bool) -> void:
	if pressed and not _can_attack():
		pressed = false
	if attack_down == pressed:
		return
	attack_down = pressed
	if pressed:
		attack_press_count += 1
	queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT,
			NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_VISIBILITY_CHANGED]:
		if not is_visible_in_tree() or what != NOTIFICATION_VISIBILITY_CHANGED:
			_reset_inputs()


func _style(fill: Color, edge: Color, radius := 7, border := 1, shadow := true) -> StyleBoxFlat:
	if reduced_effects:
		shadow = false
	var key := "%s|%s|%d|%d|%s" % [fill.to_html(), edge.to_html(), radius, border, shadow]
	if _styles.has(key):
		return _styles[key]
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(border)
	style.set_corner_radius_all(radius)
	style.corner_detail = 10
	if shadow:
		style.shadow_color = Color("#04060888")
		style.shadow_size = 3
		style.shadow_offset = Vector2(0, 2)
	_styles[key] = style
	return style


func _plate(rect: Rect2, fill: Color, edge: Color, radius := 7, border := 1, shadow := true) -> void:
	if UI.atlas_ready():
		if shadow and not reduced_effects:
			UI.nine_patch(self, "panel_fill", rect.grow(2.0), Color(0.016, 0.024, 0.03, 0.32))
		if fill.a > 0.0:
			UI.nine_patch(self, "panel_fill", rect, fill)
		if edge.a > 0.0:
			UI.nine_patch(self, "panel_edge", rect, edge)
		return
	draw_style_box(_style(fill, edge, radius, border, shadow), rect)


func _text(font_size: int, pos: Vector2, text: String, tint: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, bold := false, outline := 0) -> void:
	if text.is_empty():
		return
	_text_queue.append({
		"size": font_size, "pos": pos, "text": text, "tint": tint,
		"align": align, "width": width, "bold": bold, "outline": outline,
	})


func _text_key(item: Dictionary) -> int:
	return int(item["size"]) * 10 + (1 if bool(item["bold"]) else 0)


func _text_less(a: Dictionary, b: Dictionary) -> bool:
	var ka := _text_key(a)
	var kb := _text_key(b)
	if ka != kb:
		return ka < kb
	return bool(a["outline"]) and not bool(b["outline"])


func _flush_text() -> void:
	if _text_queue.is_empty():
		return
	var items: Array = _text_queue
	_text_queue = []
	var outlined: Array = []
	var plain: Array = []
	for item in items:
		if int(item["outline"]) > 0:
			outlined.append(item)
		else:
			plain.append(item)
	outlined.sort_custom(_text_less)
	plain.sort_custom(_text_less)
	for item in outlined:
		var font: Font = _fonts[700 if bool(item["bold"]) else 500]
		draw_string_outline(font, item["pos"], String(item["text"]), int(item["align"]),
			float(item["width"]), int(item["size"]), int(item["outline"]), Color(OUTLINE, 0.88))
	for item in plain:
		var font: Font = _fonts[700 if bool(item["bold"]) else 500]
		draw_string(font, item["pos"], String(item["text"]), int(item["align"]),
			float(item["width"]), int(item["size"]), item["tint"])
	for item in outlined:
		var font: Font = _fonts[700 if bool(item["bold"]) else 500]
		draw_string(font, item["pos"], String(item["text"]), int(item["align"]),
			float(item["width"]), int(item["size"]), item["tint"])


func _src_color(base: Color, alpha: float) -> Color:
	return Color(base.r, base.g, base.b, alpha)


func _draw() -> void:
	_text_queue.clear()
	if input_blocked() and not bag_open() and not moon.opened():
		return
	var rects := layout_rects()
	var area: Rect2 = rects["area"]
	if camera != null and is_instance_valid(camera) and has_self:
		_draw_world_badges(area)
		_flush_text()
	_draw_header(rects)
	_flush_text()
	_draw_school_state(rects)
	_flush_text()
	var compact := compact_active()
	if not compact:
		_draw_quest_tracker(rects["quest"], area)
		_flush_text()
	_draw_stick(rects["stick"])
	if bag_open():
		_flush_text()
		return
	moon.footer(self, rects.footer)
	if not moon.opened():
		_draw_actions(rects)
	if not _upgrade_prompt().is_empty():
		_draw_upgrade_prompt(rects)
	_flush_text()
	if _duel_button_active():
		_draw_duel_button(rects["duel"])
	if _interact_active():
		_draw_interact_button(rects["interact"])
	if _pickup_button_active():
		_draw_pickup_button(rects["pickup"])
	if online and has_self and not event_views.is_empty():
		_draw_event_chip(rects["event"])
	_flush_text()
	_draw_onboarding(rects)
	_flush_text()
	if not compact:
		_draw_footer_chat(rects["chat"], area)
		_draw_network(rects["network"], area)
		_flush_text()
	if camera != null and is_instance_valid(camera):
		_draw_floaters(area)
		_flush_text()
	_draw_banners(area)
	_flush_text()
	if not _relic_reveals.is_empty():
		_draw_relic_reveal(area)
		_flush_text()
	if dialogue_visible:
		_draw_dialogue(rects["dialogue"], area)
		_flush_text()
	if moon.opened():
		moon.paint(self)
		_flush_text()
	if has_self and not self_alive:
		_draw_death(area)
	elif not online:
		_draw_offline(area)
	_flush_text()


func _project(world_pos: Vector3) -> Vector2:
	if camera == null or not is_instance_valid(camera):
		return Vector2.INF
	return camera.unproject_position(world_pos)


# Test the visible body, not just the point above its head. The latter can
# already be outside the viewport while the actor is still on screen.
func _body_anchor(view: Dictionary, area: Rect2, gap: float) -> Vector2:
	var base: Vector3 = view["world_pos"]
	var foot := _project(base)
	if foot.x < area.position.x or foot.x >= area.end.x or foot.y < area.position.y:
		return Vector2.INF
	var height := float(view.get("height_m", 1.6))
	var head := _project(base + Vector3.UP * height)
	if head.y >= area.end.y:
		return Vector2.INF
	return head + (head - foot) * (gap / maxf(height, 0.01))


func _draw_world_badges(area: Rect2) -> void:
	var labels := _layout_world_labels(area)
	# Draw behind every health bar, telegraph countdown and pickup target.
	for candidate in labels:
		if candidate.kind == "drop":
			_draw_loot_beacon(candidate.view, candidate.origin)
	for candidate in labels:
		_draw_world_label(candidate)


func _layout_world_labels(area: Rect2) -> Array[Dictionary]:
	_drop_label_rects.clear()
	# A notch only constrains label placement. It must not cull the world.
	var viewport := Rect2(Vector2.ZERO, view_size())
	var obstacles := _hud_obstacle_rects()
	var occupied: Array[Rect2] = obstacles.duplicate()
	var candidates: Array[Dictionary] = []
	var self_xz := self_world_xz
	for view in npc_views:
		var npc_pos := _body_anchor(view, viewport, 0.28)
		if npc_pos == Vector2.INF:
			continue
		var npos: Vector3 = view.get("world_pos", Vector3.ZERO)
		var ndist := Vector2(npos.x - self_xz.x, npos.z - self_xz.y).length()
		var in_range := bool(view.get("in_range", false))
		var npc_marker := String(view.get("marker", ""))
		var npc_name := String(view.get("name", "守夜人"))
		var npc_title := String(view.get("title", ""))
		var name_w: float = UI.fonts()[700].get_string_size(npc_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var plate_w := maxf(74.0, name_w + 18.0)
		var full_plate := in_range or ndist <= 12.0 or not npc_marker.is_empty()
		var top := -37.0 if not npc_marker.is_empty() else -13.0
		var bottom := 9.0 if npc_title.is_empty() else 21.0
		if in_range:
			bottom = 33.0
		elif not full_plate:
			bottom = 4.0
		var rect := Rect2(npc_pos + Vector2(-plate_w * 0.5, top), Vector2(plate_w, bottom - top))
		var priority := 30
		if in_range:
			priority = 84
		elif not npc_marker.is_empty():
			priority = 80
		elif ndist <= 12.0:
			priority = 46
		candidates.append({
			"kind": "npc", "view": view, "origin": npc_pos, "rect": rect,
			"priority": priority, "distance": ndist, "tier": "full" if full_plate else "compact",
			"plate_w": plate_w,
		})
	for view in portal_views:
		var portal_pos := _body_anchor(view, viewport, 0.0)
		if portal_pos == Vector2.INF:
			continue
		var ppos: Vector3 = view.get("world_pos", Vector3.ZERO)
		var pd := Vector2(ppos.x - self_xz.x, ppos.z - self_xz.y).length()
		var portal_in := bool(view.get("in_range", false))
		var portal_name := String(view.get("name", "传送门"))
		var pw := maxf(92.0, UI.fonts()[700].get_string_size(portal_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 22.0)
		var pr := Rect2(portal_pos + Vector2(-pw * 0.5, -35.0), Vector2(pw, 68.0 if portal_in else 46.0))
		candidates.append({
			"kind": "portal", "view": view, "origin": portal_pos, "rect": pr,
			"priority": 76 if portal_in else (44 if pd <= 14.0 else 32), "distance": pd,
			"tier": "full", "plate_w": pw,
		})
	for view in remote_views:
		var rpos: Vector3 = view["world_pos"]
		var rd := Vector2(rpos.x - self_xz.x, rpos.z - self_xz.y).length()
		var position := _body_anchor(view, viewport, 0.2)
		if position == Vector2.INF:
			continue
		var hostile := String(view.get("pk_mode", "peace")) == "free" or not String(view.get("duel", "")).is_empty()
		var crowded := crowd_count >= 18
		var full_range := 4.5 if crowded and not hostile else 9.0
		var compact_range := 10.0 if crowded and not hostile else 15.0
		var rtier := "full" if rd <= full_range else ("compact" if rd <= compact_range else "name")
		var rw := 96.0 if rtier == "full" else 68.0
		var rh := 36.0 if rtier == "full" else 20.0
		var rpriority := 92 if hostile else (76 if rd <= full_range else (62 if rd <= compact_range else 42))
		candidates.append({
			"kind": "remote", "view": view, "origin": position,
			"rect": Rect2(position + Vector2(-rw * 0.5, 8.0 - rh), Vector2(rw, rh)),
			"priority": rpriority, "distance": rd, "tier": rtier,
		})
	for view in monster_views:
		if int(view.get("hp", 0)) <= 0:
			continue
		var mpos: Vector3 = view["world_pos"]
		var md := Vector2(mpos.x - self_xz.x, mpos.z - self_xz.y).length()
		var point := _body_anchor(view, viewport, 0.22)
		if point == Vector2.INF:
			continue
		var monster_id := String(view.get("id", ""))
		var focused := monster_id == target_id
		var warning := int(view.get("warning", 0))
		var boss := bool(view.get("boss", false))
		var injured := int(view.get("hp", 0)) < int(view.get("max_hp", 1))
		var full := warning > 0 or focused or boss or not String(view.get("rank", "")).is_empty()
		var tier := "full" if full else ("bar" if injured else "name_small")
		var priority := 54 if injured else 38
		if full:
			priority = 104 if warning > 0 else (98 if focused else 88)
		var font: Font = UI.fonts()[700]
		var mw := font.get_string_size(String(view.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 11 if full else 10).x
		if full or injured:
			mw = maxf(mw, 60.0 if full else 40.0)
		var top := -20.0 if focused else (-13.0 if full else -10.0)
		var bottom := 14.0 if full else (6.0 if injured else 2.0)
		candidates.append({
			"kind": "monster", "view": view, "origin": point,
			"rect": Rect2(point + Vector2(-mw * 0.5, top), Vector2(mw, bottom - top)),
			"priority": priority, "distance": md, "tier": tier,
			"focused": focused, "warning": warning, "boss": boss,
		})
	for view in drop_views:
		var anchor := _project(view["world_pos"])
		if not viewport.has_point(anchor):
			continue
		var label := String(view.get("name", "物品"))
		var extent := _drop_extent(label)
		# Keep the icon on the projected spot so the name stacks above it.
		var icon_top := extent.y - DROP_ICON_SIZE
		var base := Rect2(anchor - Vector2(extent.x * 0.5, icon_top + DROP_ICON_SIZE * 0.5), extent)
		var priority := 95 if bool(view.get("in_range", false)) else 68
		if view.get("owned_by_self", true):
			priority = maxi(priority, 97 if int(view.get("grade", 0)) >= 3 else 68)
		candidates.append({
			"kind": "drop", "view": view, "origin": anchor,
			"rect": base,
			"priority": priority, "distance": float(view.get("distance", 0.0)),
			"label": label,
		})
	candidates.sort_custom(_label_before)
	var by_kind := {}
	for candidate in candidates:
		_place_world_label(candidate, occupied, obstacles, area)
		var kind := String(candidate["kind"])
		by_kind[kind] = int(by_kind.get(kind, 0)) + 1
		if kind == "drop":
			_drop_label_rects[String(candidate["view"]["id"])] = candidate["rect"]
	label_stats = {"shown": candidates.size(), "hidden": 0, "by_kind": by_kind,
		"candidates": candidates.size()}
	return candidates


func _hud_obstacle_rects() -> Array[Rect2]:
	var rects := layout_rects()
	var compact := compact_active()
	var out: Array[Rect2] = []
	out.append(rects["minimap"])
	out.append(rects["actions"])
	out.append(rects["stick"])
	out.append(rects["attack"])
	out.append(rects["identity"])
	if not target_view.is_empty():
		out.append(rects["target"])
	if not compact:
		if online and has_self:
			out.append(rects["quest"])
		out.append(rects["footer"])
		out.append(rects["nav"])
		out.append(rects["chat"])
		out.append(rects["network"])
	if _consumables != null and _consumables.visible:
		out.append(rects["consumables"])
	if _pickup_button_active():
		out.append(rects["pickup"])
	if _interact_active():
		out.append(rects["interact"])
	if not _upgrade_prompt().is_empty():
		out.append(_upgrade_card_rect(rects))
	if not compact_active():
		out.append_array(_school_state_rects(rects))
	if _onboarding_visible():
		out.append(onboarding_card_rect(rects))
	if compact:
		out.append(compact_toggle_rect())
	return out


static func _label_before(a: Dictionary, b: Dictionary) -> bool:
	var pa := int(a.get("priority", 0))
	var pb := int(b.get("priority", 0))
	if pa != pb:
		return pa > pb
	return float(a.get("distance", 0.0)) < float(b.get("distance", 0.0))


func _place_world_label(candidate: Dictionary, occupied: Array[Rect2], obstacles: Array[Rect2], area: Rect2) -> void:
	var base: Rect2 = candidate["rect"]
	var bounds := area.grow(-LABEL_PAD)
	var start := base.position.clamp(bounds.position, bounds.end - base.size)
	# Slide a label out from under the HUD before stacking it with its neighbours.
	for obstacle in obstacles:
		var blocked := obstacle.grow(LABEL_PAD)
		if not Rect2(start, base.size).intersects(blocked):
			continue
		var nearest := start
		var distance := INF
		for pos: Vector2 in [Vector2(start.x, blocked.position.y - base.size.y),
				Vector2(start.x, blocked.end.y), Vector2(blocked.position.x - base.size.x, start.y),
				Vector2(blocked.end.x, start.y)]:
			if bounds.encloses(Rect2(pos, base.size)) and pos.distance_squared_to(start) < distance:
				distance = pos.distance_squared_to(start)
				nearest = pos
		start = nearest
	var step := base.size + Vector2.ONE * (LABEL_PAD * 2.0)
	var best := Rect2(start, base.size)
	var least_overlap := INF
	# Prefer a short vertical stack. Try adjacent columns for piles and HUD edges.
	# A crowded screen may force overlap, but never discard a name.
	for column in [0, -1, 1]:
		for row in [0, -1, 1, -2, 2, -3, 3]:
			var rect := Rect2(start + Vector2(column, row) * step, base.size)
			if not bounds.encloses(rect):
				continue
			var padded := rect.grow(LABEL_PAD)
			var overlap := 0.0
			for other in occupied:
				if padded.intersects(other):
					overlap += padded.intersection(other).get_area()
					if overlap >= least_overlap:
						break
			if overlap < least_overlap:
				least_overlap = overlap
				best = rect
			if least_overlap == 0.0:
				break
		if least_overlap == 0.0:
			break
	candidate["rect"] = best
	candidate["shift"] = best.position - base.position
	occupied.append(best.grow(LABEL_PAD))


func _draw_world_label(candidate: Dictionary) -> void:
	var view: Dictionary = candidate["view"]
	var origin: Vector2 = (candidate["origin"] as Vector2) + (candidate["shift"] as Vector2)
	var tier := String(candidate.get("tier", ""))
	match String(candidate["kind"]):
		"npc":
			_draw_npc_label(view, origin, tier, float(candidate.get("plate_w", 74.0)))
		"portal":
			_draw_portal_label(view, origin, float(candidate.get("plate_w", 92.0)))
		"remote":
			_draw_remote_label(view, origin, tier)
		"monster":
			_draw_monster_label(view, origin, tier, bool(candidate.get("focused", false)),
				int(candidate.get("warning", 0)), bool(candidate.get("boss", false)))
		"drop":
			_draw_drop_label(view, candidate["rect"], candidate["label"])


func _draw_npc_label(view: Dictionary, origin: Vector2, tier: String, plate_w: float) -> void:
	var name_text := String(view.get("name", "守夜人"))
	var title_text := String(view.get("title", ""))
	var in_range := bool(view.get("in_range", false))
	var marker := String(view.get("marker", ""))
	if tier == "full":
		_plate(Rect2(origin + Vector2(-plate_w * 0.5, -13.0), Vector2(plate_w, 22.0 if title_text.is_empty() else 34.0)),
			Color("#0d1014dc"), _src_color(GOLD if in_range else BRASS, 0.72), 5, 1, false)
		_text(11, origin + Vector2(-90, 3.0), name_text, GOLD, HORIZONTAL_ALIGNMENT_CENTER, 180.0, true, 3)
		if not title_text.is_empty():
			_text(9, origin + Vector2(-90, 16.0), title_text, ASH, HORIZONTAL_ALIGNMENT_CENTER, 180.0, false, 2)
	else:
		_text(10, origin + Vector2(-60, 2.0), name_text, ASH, HORIZONTAL_ALIGNMENT_CENTER, 120.0, true, 2)
	if marker == "available" or marker == "ready":
		UI.skin(self, "marker", Rect2(origin + Vector2(-8, -37), Vector2(16, 16)), GOLD)
		_text(12, origin + Vector2(-8, -25), "!" if marker == "available" else "?", OUTLINE,
			HORIZONTAL_ALIGNMENT_CENTER, 16.0, true)
	elif marker == "active":
		UI.skin(self, "ring", Rect2(origin + Vector2(-6, -35), Vector2(12, 12)), _src_color(BRASS, 0.9))
	if in_range:
		var prompt := "E 交谈"
		match String(view.get("service", "")):
			"heal":
				prompt = "E 治疗"
			"supply":
				prompt = "E 补给"
			"trade":
				prompt = "E 交易"
			"travel":
				prompt = "E 传送"
		_text(9, origin + Vector2(-60, 30.0), prompt, TEAL, HORIZONTAL_ALIGNMENT_CENTER, 120.0, true, 2)


func _draw_portal_label(view: Dictionary, origin: Vector2, plate_w: float) -> void:
	var portal_name := String(view.get("name", "传送门"))
	var portal_in_range := bool(view.get("in_range", false))
	_plate(Rect2(origin + Vector2(-plate_w * 0.5, -13.0), Vector2(plate_w, 24.0)),
		Color("#0d1014dc"), _src_color(GOLD if portal_in_range else TEAL, 0.75), 5, 1, false)
	_text(11, origin + Vector2(-90, 3.0), portal_name, GOLD if portal_in_range else TEAL,
		HORIZONTAL_ALIGNMENT_CENTER, 180.0, true, 3)
	UI.skin(self, "marker", Rect2(origin + Vector2(-8, -35), Vector2(16, 16)),
		GOLD if portal_in_range else TEAL)
	if portal_in_range:
		_text(9, origin + Vector2(-60, 30.0), "E 前往", GOLD, HORIZONTAL_ALIGNMENT_CENTER, 120.0, true, 2)


func _draw_remote_label(view: Dictionary, position: Vector2, tier: String) -> void:
	var ratio := clampf(float(view["hp"]) / maxf(1.0, float(view["max_hp"])), 0.0, 1.0)
	if tier == "full":
		var meta_parts: Array[String] = []
		var title_text := character_title_name(String(view.get("title", "")))
		if not title_text.is_empty():
			meta_parts.append(title_text)
		var guild_text := character_guild_name(String(view.get("guild", "")))
		if not guild_text.is_empty():
			meta_parts.append(guild_text)
		if String(view.get("pk_mode", "peace")) == "free":
			meta_parts.append("纷争")
		if not meta_parts.is_empty():
			_text(9, position + Vector2(-68, -13), " · ".join(meta_parts),
				GOLD if String(view.get("pk_mode", "peace")) != "free" else RED_LIGHT,
				HORIZONTAL_ALIGNMENT_CENTER, 136.0, true, 3)
		_text(10, position + Vector2(-34, 0), String(view["name"]), TEAL, HORIZONTAL_ALIGNMENT_CENTER, 68.0, true, 3)
		var bar := Rect2(position + Vector2(-22, 4), Vector2(44, 4))
		draw_rect(bar.grow(1.0), Color("#0b0d0fe6"))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("#58b9a6"))
	elif tier == "compact":
		_text(10, position + Vector2(-34, 0), String(view["name"]), TEAL, HORIZONTAL_ALIGNMENT_CENTER, 68.0, true, 3)
		var bar := Rect2(position + Vector2(-22, 4), Vector2(44, 3))
		draw_rect(bar.grow(1.0), Color("#0b0d0fe6"))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("#58b9a6"))
	else:
		_text(10, position + Vector2(-34, 0), String(view["name"]), TEAL,
			HORIZONTAL_ALIGNMENT_CENTER, 68.0, true, 3)


func _draw_monster_label(view: Dictionary, point: Vector2, tier: String, focused: bool,
		warning: int, boss: bool) -> void:
	if tier != "full":
		_text(10, point + Vector2(-38, 0), String(view.get("name", "")), PAPER,
			HORIZONTAL_ALIGNMENT_CENTER, 76.0, true, 3)
		if tier == "name_small":
			return
		var ratio := clampf(float(view.get("hp", 0)) / maxf(1.0, float(view.get("max_hp", 1))), 0.0, 1.0)
		var small_bar := Rect2(point + Vector2(-20, 2), Vector2(40, 3))
		draw_rect(small_bar.grow(1.0), Color("#0b0d0fe6"))
		draw_rect(Rect2(small_bar.position, Vector2(small_bar.size.x * ratio, small_bar.size.y)), _src_color(RED, 0.9))
		_draw_poise_bar(view, Rect2(point + Vector2(-20, 6), Vector2(40, 2)), 1.0)
		return
	var rank := String(view.get("rank", ""))
	var tint := GOLD if focused else Color("#d99a5c")
	if rank != "":
		tint = Color("#ffe187") if rank == "rare" else Color("#d198ff")
	var enraged := bool(view.get("enraged", false))
	if enraged:
		tint = RED_LIGHT
	_text(11, point + Vector2(-54, 0), String(view.get("name", "")),
		WARN if warning > 0 else tint, HORIZONTAL_ALIGNMENT_CENTER, 108.0, true, 3)
	var bar := Rect2(point + Vector2(-28, 5), Vector2(56, 5))
	var ratio := clampf(float(view.get("hp", 0)) / maxf(1.0, float(view.get("max_hp", 1))), 0.0, 1.0)
	draw_rect(bar.grow(1.5), Color("#0b0d0ff2"))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)),
		RED_LIGHT if focused or enraged else (Color("#e07b4a") if boss else RED))
	if enraged and boss:
		_rect_frame(bar.grow(2.6), _src_color(GOLD, 0.72 + 0.2 * sin(Time.get_ticks_msec() * 0.006)), 1.0)
	_draw_poise_bar(view, Rect2(point + Vector2(-28, 11.5), Vector2(56, 2.5)), 1.6)
	if warning > 0:
		var total := maxi(1, int(view.get("telegraph_ticks", 1)))
		var remaining := clampf(float(warning) / float(total), 0.0, 1.0)
		_rect_frame(bar.grow(2.5), WARN, 1.5)
		draw_rect(Rect2(bar.position + Vector2(0, 7.5), Vector2(bar.size.x * (1.0 - remaining), 2.0)), WARN)
	if focused:
		UI.skin(self, "marker", Rect2(point + Vector2(-5, -15), Vector2(10, 10)), GOLD)
		if bool(target_view.get("selected", false)):
			UI.skin(self, "ring", Rect2(point + Vector2(-8, -20), Vector2(16, 16)), GOLD)


func _draw_poise_bar(view: Dictionary, bar: Rect2, grow: float) -> void:
	var poise_max := int(view.get("poise_max", 0))
	var broken := int(view.get("broken", 0))
	if poise_max <= 0 and broken <= 0:
		return
	draw_rect(bar.grow(grow), Color("#0b0d0fe6"))
	if broken > 0:
		draw_rect(bar, Color("#ffd27a"))
		_text(9, bar.position + Vector2(-10, -3), "失衡", Color("#ffd27a"), HORIZONTAL_ALIGNMENT_CENTER, 76.0, true, 3)
		return
	var ratio := clampf(float(view.get("poise", 0)) / maxf(1.0, float(poise_max)), 0.0, 1.0)
	if ratio > 0.0:
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("#c9a7ff"))


func _drop_font() -> Font:
	return UI.fonts()[700]


func _drop_extent(label: String) -> Vector2:
	var font := _drop_font()
	var label_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, DROP_FONT_SIZE).x
	var text_height := font.get_ascent(DROP_FONT_SIZE) + font.get_descent(DROP_FONT_SIZE)
	return Vector2(maxf(DROP_ICON_SIZE, label_width),
		text_height + DROP_ICON_SIZE - DROP_TEXT_OVERLAP)


func _draw_loot_beacon(view: Dictionary, anchor: Vector2) -> void:
	var grade := clampi(int(view.get("grade", 0)), 0, 4)
	if grade < 2 or not view.get("owned_by_self", true) or not view.get("beam", false):
		return
	var tint: Color = LOOT_COLORS[grade]
	var clock := Time.get_ticks_msec() * 0.001 + anchor.x * 0.003
	var height := 14.0 + grade * 19.0 + sin(clock * 3.0) * 3.0
	var top := anchor - Vector2(0, height)
	for width: float in [8.0, 1.8]:
		var side := Vector2(width, 0)
		var base := Color(tint, 0.32 if width > 2.0 else 0.94)
		var clear := Color(tint, 0.0)
		draw_polygon(PackedVector2Array([anchor - side, anchor + side, top + side * 1.6, top - side * 1.6]),
			PackedColorArray([base, base, clear, clear]))
	if grade >= 3:
		for i in 3:
			var phase := fposmod(clock * 0.68 + i * 0.33, 1.0)
			var pos := anchor.lerp(top, phase) + Vector2(6.0 * sin(phase * TAU + i * 2.0), 0.0)
			var star := Color(tint, sin(phase * PI))
			draw_line(pos - Vector2(0, 3), pos + Vector2(0, 3), star, 1.3)
			draw_line(pos - Vector2(1.8, 0), pos + Vector2(1.8, 0), star, 1.0)
	if grade == 4:
		# Relic drops get a crown of slow rays and a double ground halo. The
		# effect stays anchored to the actual server drop point and never
		# expands the pickup interaction area.
		var pulse := 0.5 + 0.5 * sin(clock * 3.6)
		draw_arc(anchor, 19.0 + pulse * 2.5, 0.0, TAU, 28, _src_color(tint, 0.62), 1.4, true)
		draw_arc(anchor, 31.0 + pulse * 4.0, -0.6, 2.2, 22, _src_color(GOLD, 0.72), 1.2, true)
		draw_arc(anchor, 31.0 + pulse * 4.0, 2.55, 5.3, 22, _src_color(GOLD, 0.72), 1.2, true)
		for i in 10:
			var angle := clock * 0.22 + float(i) * TAU / 10.0
			var dir := Vector2(cos(angle), sin(angle))
			var inner := anchor + dir * (17.0 + float(i % 3) * 2.0)
			var outer := anchor + dir * (34.0 + float(i % 4) * 5.0 + pulse * 4.0)
			draw_line(inner, outer, _src_color(tint if i % 2 == 0 else GOLD, 0.38 + 0.25 * pulse), 1.1, true)
		var crown := top + Vector2(0.0, -8.0 + pulse * 2.0)
		var glint := _src_color(Color("#fff5d6"), 0.92)
		draw_colored_polygon(PackedVector2Array([
			crown + Vector2(0, -6.0 - pulse * 2.0), crown + Vector2(4.2, 0),
			crown + Vector2(0, 6.0 + pulse * 2.0), crown + Vector2(-4.2, 0),
		]), glint)
		draw_line(crown + Vector2(-11.0, 0), crown + Vector2(11.0, 0), _src_color(GOLD, 0.68), 1.1, true)


func _draw_drop_label(view: Dictionary, rect: Rect2, label: String) -> void:
	var rarity := String(view.get("rarity", "common"))
	var tint := UI.rarity_color(rarity) if rarity != "common" else PAPER
	var grade := clampi(int(view.get("grade", 0)), 0, 4)
	if grade >= 3:
		tint = LOOT_COLORS[grade]
	if not bool(view.get("owned_by_self", true)):
		tint = MUTED
	var pos := rect.position.round()
	var extent := _drop_extent(label)
	var icon := Rect2(pos + Vector2((extent.x - DROP_ICON_SIZE) * 0.5, extent.y - DROP_ICON_SIZE),
		Vector2.ONE * DROP_ICON_SIZE)
	if grade >= 3:
		UI.plate(self, rect.grow(2), Color("#0e1019d8"), Color(tint, 0.68), 4, 1, false)
	if grade == 4:
		_rect_frame(rect.grow(4.5), _src_color(GOLD, 0.82), 1.0)
	var item_id := String(view.get("item", ""))
	var asset := String(growth_items.get(item_id, {}).get("asset", ""))
	if not UI.item_icon(self, item_id, icon) and not UI.item_icon(self, _icons_by_asset.get(asset, item_id), icon):
		UI.glyph(self, "bag", icon, tint)
	# The name rests on the icon's top edge, overlapping it slightly to stay compact.
	_text(DROP_FONT_SIZE, Vector2(pos.x, pos.y + _drop_font().get_ascent(DROP_FONT_SIZE)),
		label, tint, HORIZONTAL_ALIGNMENT_CENTER, extent.x, true, 3)


func _quest_def() -> Dictionary:
	if not quest_state.is_empty():
		var id := String(quest_state.get("id", ""))
		if quest_defs.has(id):
			return quest_defs[id]
	if not quest_order.is_empty():
		return quest_defs.get(quest_order[0], {})
	return {}


func _quest_ready() -> bool:
	if String(quest_state.get("status", "")) != "active":
		return false
	var definition := _quest_def()
	var objectives: Array = definition.get("objectives", [])
	var progress: Array = quest_state.get("progress", [])
	if objectives.is_empty() or progress.size() < objectives.size():
		return false
	for index in objectives.size():
		var objective: Dictionary = objectives[index]
		if int(progress[index]) < int(objective.get("count", 1)):
			return false
	return true


func _quest_marker() -> String:
	var status := String(quest_state.get("status", ""))
	if status == "available":
		return "available"
	if status == "active":
		return "ready" if _quest_ready() else "active"
	return ""


func quest_marker_for(npc_id: String) -> String:
	var definition := _quest_def()
	if definition.is_empty() or String(definition.get("giver_npc", "")) != npc_id:
		return ""
	return _quest_marker()


func _draw_quest_tracker(rect: Rect2, _area: Rect2) -> void:
	if online and has_self:
		moon.tracker(self, rect)


func _giver_label(definition: Dictionary) -> String:
	var giver := String(definition.get("giver_npc", ""))
	for npc in npcs:
		if npc is Dictionary and String((npc as Dictionary).get("id", "")) == giver:
			return String((npc as Dictionary).get("display_name", "守夜人"))
	return "守夜人·赫克"


func _event_bonus_percent() -> int:
	if event_views.is_empty():
		return 0
	return maxi(0, int(event_views[0].get("xp_bonus_percent", 0)))


func _rect_frame(rect: Rect2, color: Color, thickness := 1.0) -> void:
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, thickness)), color)
	draw_rect(Rect2(rect.position + Vector2(0, rect.size.y - thickness), Vector2(rect.size.x, thickness)), color)
	draw_rect(Rect2(rect.position + Vector2(0, thickness), Vector2(thickness, rect.size.y - thickness * 2.0)), color)
	draw_rect(Rect2(rect.position + Vector2(rect.size.x - thickness, thickness),
		Vector2(thickness, rect.size.y - thickness * 2.0)), color)


func _arc_ribbon(center: Vector2, radius: float, width: float, start_angle: float, end_angle: float,
		color: Color, steps := 24) -> void:
	var span := end_angle - start_angle
	if span <= 0.001 or span >= TAU - 0.02:
		return
	var count := maxi(2, int(ceil(float(steps) * span / TAU)))
	var points := PackedVector2Array()
	var inner := radius - width * 0.5
	var outer := radius + width * 0.5
	for index in count + 1:
		var angle := start_angle + span * float(index) / float(count)
		points.append(center + Vector2(cos(angle), sin(angle)) * outer)
	for index in range(count, -1, -1):
		var angle := start_angle + span * float(index) / float(count)
		points.append(center + Vector2(cos(angle), sin(angle)) * inner)
	if points.size() >= 3:
		draw_colored_polygon(points, color)


func _draw_header(rects: Dictionary) -> void:
	var safe: Rect2 = rects["safe"]
	var scale := float(rects["header_scale"])
	var width := float(rects["header_width"])
	draw_set_transform(safe.position, 0.0, Vector2(scale, scale))
	_draw_identity(Rect2(Vector2.ZERO, IDENTITY_SIZE), safe)
	if bag_open() or moon.opened():
		_flush_text()
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	if not target_view.is_empty():
		_draw_target(Rect2(Vector2((width - TARGET_SIZE.x) * 0.5, 2.0), TARGET_SIZE))
	var map_local := Rect2(Vector2(width - MINIMAP_SIZE.x, 0.0), MINIMAP_SIZE)
	if not compact_active():
		_draw_top_nav(Rect2(Vector2(map_local.position.x - NAV_SIZE.x - 1.0, 0.0), NAV_SIZE))
	_draw_minimap(map_local)
	if not target_view.is_empty():
		_draw_target_drops(width)
	if compact_active():
		var chip := compact_toggle_rect()
		_plate(chip, Color("#141a1dec"), _src_color(BRASS, 0.85), 6, 1, false)
		_text(9, Vector2(chip.position.x, chip.position.y + 13.5), "展开", GOLD,
			HORIZONTAL_ALIGNMENT_CENTER, chip.size.x, true, 2)
	_flush_text()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_identity(_rect: Rect2, _area: Rect2) -> void:
	moon.identity(self)


func _draw_top_nav(rect: Rect2) -> void:
	for i in moon.shortcuts.size():
		var pos := rect.position + Vector2(i * 40, 0)
		moon.icon(self, moon.shortcuts[i], Rect2(pos + Vector2(6, 0), Vector2(22, 22)))
		_text(11, pos + Vector2(0, 35), moon.shortcuts[i], PAPER, HORIZONTAL_ALIGNMENT_CENTER, 34)
		if moon.shortcuts[i] == "活动" and not event_views.is_empty():
			draw_circle(pos + Vector2(29, 3), 3, TEAL)


func _draw_target(rect: Rect2) -> void:
	moon.target(self, rect)


func _draw_minimap(rect: Rect2) -> void:
	var radar := Rect2(rect.position + Vector2(4.5, 2.0), Vector2(94, 94))
	var center := radar.get_center()
	UI.skin(self, "map_base", radar)
	var inner_r := 43.0
	var scale_px := inner_r / MINIMAP_RANGE_M
	var map_id := String(minimap_state.get("map_id", ""))
	if minimap != null and has_self and not layout.is_empty():
		var mm: Dictionary = layout.get("minimap", {})
		var origin: Array = mm.get("origin_px", [384.0, 288.0])
		var meters_per_px := float(mm.get("meters_per_px", 0.125))
		var texture_size := Vector2(minimap.get_size())
		var source_center := Vector2(float(origin[0]) + self_world_xz.x / meters_per_px,
			float(origin[1]) + self_world_xz.y / meters_per_px)
		var source_half := MINIMAP_RANGE_M / meters_per_px
		if source_half * 2.0 <= texture_size.x:
			source_center.x = clampf(source_center.x, source_half, texture_size.x - source_half)
		else:
			source_center.x = texture_size.x * 0.5
		if source_half * 2.0 <= texture_size.y:
			source_center.y = clampf(source_center.y, source_half, texture_size.y - source_half)
		else:
			source_center.y = texture_size.y * 0.5
		var points := PackedVector2Array()
		var uvs := PackedVector2Array()
		var colors := PackedColorArray()
		var segments := 44
		points.append(center)
		uvs.append(source_center / texture_size)
		colors.append(Color(0.96, 0.97, 0.96, 0.98))
		for index in segments + 1:
			var angle := TAU * float(index % segments) / float(segments)
			var dir := Vector2(cos(angle), sin(angle))
			points.append(center + dir * inner_r)
			uvs.append((source_center + dir * source_half) / texture_size)
			colors.append(Color(0.96, 0.97, 0.96, 0.98))
		draw_polygon(points, colors, uvs, minimap)
		draw_circle(center, inner_r, Color(0.02, 0.04, 0.06, 0.14))
		_draw_minimap_overlay(center, inner_r, scale_px, map_id)
		draw_arc(center, inner_r, 0.0, TAU, 48, _src_color(Color("#c89653"), 0.55), 1.4, true)
	var n_rect := Rect2(rect.position + Vector2(45, -1), Vector2(13, 13))
	_plate(n_rect, DARK, BRASS, 7, 1, false)
	var bar := Rect2(rect.position + Vector2(0, 94), Vector2(103, 18))
	_plate(bar, Color("#141a1de6"), _src_color(BRASS, 0.9), 6, 1, false)
	UI.glyph(self, "chevron", Rect2(bar.position + Vector2(87, 3), Vector2(13, 13)), GOLD)
	_text(10, Vector2(n_rect.position.x, n_rect.position.y + 10.0), "N", PAPER,
		HORIZONTAL_ALIGNMENT_CENTER, 13.0, true)
	if minimap == null or not has_self or layout.is_empty():
		_text(10, Vector2(radar.position.x, center.y + 4.0), map_name, MUTED,
			HORIZONTAL_ALIGNMENT_CENTER, radar.size.x)
	else:
		_text(9, Vector2(bar.position.x + 4.0, bar.position.y + 13.0), _minimap_fit(map_name, 8), PAPER,
			HORIZONTAL_ALIGNMENT_LEFT, 44.0, true)
		_text(8, Vector2(bar.position.x + 47.0, bar.position.y + 13.0),
			"%d,%d" % [roundi(self_world_xz.x), roundi(self_world_xz.y)], GOLD,
			HORIZONTAL_ALIGNMENT_RIGHT, 37.0, true)


func _minimap_text_units(text: String) -> int:
	var units := 0
	for index in text.length():
		units += 2 if text.substr(index, 1).unicode_at(0) > 0x2e7f else 1
	return units


func _minimap_fit(text: String, max_units: int) -> String:
	var units := 0
	for index in text.length():
		var ch := text.substr(index, 1)
		var cost := 2 if ch.unicode_at(0) > 0x2e7f else 1
		if units + cost > max_units:
			return text.substr(0, maxi(0, index - 1)) + "…"
		units += cost
	return text


func _draw_minimap_diamond(center: Vector2, radius: float, fill: Color, edge: Color, width := 1.2) -> void:
	var pts := PackedVector2Array([
		center + Vector2(0, -radius), center + Vector2(radius, 0),
		center + Vector2(0, radius), center + Vector2(-radius, 0),
	])
	draw_colored_polygon(pts, fill)
	var closed := PackedVector2Array(pts)
	closed.append(pts[0])
	draw_polyline(closed, edge, width, true)


func _draw_minimap_overlay(center: Vector2, inner_r: float, scale_px: float, map_id: String) -> void:
	var now_s := float(Time.get_ticks_msec()) * 0.001
	var pulse := 0.5 + 0.5 * sin(now_s * 6.0)
	_draw_minimap_route(center, inner_r, scale_px, map_id, pulse)
	for view in drop_views:
		var pos_xz: Vector3 = view.get("world_pos", Vector3.ZERO)
		var offset := Vector2(pos_xz.x - self_world_xz.x, pos_xz.z - self_world_xz.y) * scale_px
		if offset.length() > inner_r - 4.0:
			continue
		UI.quality_seal(self, center + offset, 4.6, String(view.get("rarity", "common")))
	for view in portal_views:
		var pos_xz: Vector3 = view.get("world_pos", Vector3.ZERO)
		var offset := Vector2(pos_xz.x - self_world_xz.x, pos_xz.z - self_world_xz.y) * scale_px
		if offset.length() > inner_r - 5.0:
			continue
		var tint := GOLD if bool(view.get("in_range", false)) else TEAL
		UI.skin(self, "marker", Rect2(center + offset - Vector2(4.2, 4.2), Vector2(8.4, 8.4)), tint)
	for view in npc_views:
		var pos_xz: Vector3 = view.get("world_pos", Vector3.ZERO)
		var offset := Vector2(pos_xz.x - self_world_xz.x, pos_xz.z - self_world_xz.y) * scale_px
		if offset.length() > inner_r - 5.0:
			continue
		var point := center + offset
		draw_circle(point, 3.6, Color("#0b0c0d"))
		draw_circle(point, 2.5, GOLD if bool(view.get("in_range", false)) else Color("#d8b26a"))
		var marker := String(view.get("marker", ""))
		if marker in ["available", "ready", "active"]:
			draw_arc(point, 4.6 + pulse * 2.4, 0.0, TAU, 14, Color(1.0, 0.83, 0.48, 0.85 - 0.55 * pulse), 1.2, true)
	if map_data != null and map_data.available() and not map_id.is_empty():
		var waypoint: Dictionary = map_data.waypoint_for_map(map_id)
		if not waypoint.is_empty():
			var wp_pos: Array = waypoint.get("position_xz", [0.0, 0.0])
			var offset := Vector2(float(wp_pos[0]) - self_world_xz.x, float(wp_pos[1]) - self_world_xz.y) * scale_px
			if offset.length() <= inner_r - 6.0:
				var unlocked: bool = map_data.waypoint_is_unlocked(String(waypoint.get("id", "")),
					minimap_state.get("waypoints", []))
				_draw_minimap_diamond(center + offset, 4.4, Color("#7fd4b4") if unlocked else Color("#6a7078"),
					Color("#0b0c0d"), 1.3)
	for view in monster_views:
		var pos_xz: Vector3 = view["world_pos"]
		if int(view.get("hp", 0)) <= 0:
			continue
		var offset := Vector2(pos_xz.x - self_world_xz.x, pos_xz.z - self_world_xz.y) * scale_px
		if offset.length() > inner_r - 5.0:
			continue
		var point := center + offset
		var focused := String(view.get("id", "")) == target_id
		var is_boss := bool(view.get("boss", false))
		var dot_size := 4.8 if focused or is_boss else 3.1
		draw_circle(point, dot_size + 1.2, Color("#0b0c0d"))
		draw_circle(point, dot_size, GOLD if focused else Color("#ff5b46"))
		if is_boss:
			draw_arc(point, dot_size + 2.4, 0.0, TAU, 14, Color(0.95, 0.42, 0.3, 0.85), 1.1, true)
	for view in remote_views:
		var pos_xz: Vector3 = view.get("world_pos", Vector3.ZERO)
		var offset := Vector2(pos_xz.x - self_world_xz.x, pos_xz.z - self_world_xz.y) * scale_px
		if offset.length() > inner_r - 5.0:
			continue
		var point := center + offset
		draw_circle(point, 4.1, Color("#0b0c0d"))
		draw_circle(point, 2.9, Color("#82cdff"))
		draw_arc(point, 4.8, 0.0, TAU, 12, Color(0.51, 0.8, 1.0, 0.55), 1.0, true)
	var raw_targets: Variant = minimap_state.get("quest_targets", [])
	if raw_targets is Array:
		for entry: Variant in raw_targets:
			if not entry is Dictionary:
				continue
			var target: Dictionary = entry
			var offset := Vector2(float(target.get("x", 0.0)) - self_world_xz.x,
				float(target.get("z", 0.0)) - self_world_xz.y) * scale_px
			if offset.length() > inner_r - 7.0:
				continue
			var point := center + offset
			draw_circle(point, 5.6, Color("#0b0c0d"))
			_draw_minimap_diamond(point, 4.0 + pulse * 0.8, Color("#ffd36e"), Color("#0b0c0d"), 1.0)
	for target: Dictionary in _minimap_tracked_targets():
		var offset := Vector2(float(target.get("x", 0.0)) - self_world_xz.x,
			float(target.get("z", 0.0)) - self_world_xz.y) * scale_px
		if offset.length() <= inner_r - 5.0:
			continue
		var dir := offset.normalized()
		var side := Vector2(-dir.y, dir.x)
		var tint: Color = target.get("tint", TEAL)
		var outer := PackedVector2Array([
			center + dir * (inner_r - 0.5), center + dir * (inner_r - 9.5) + side * 4.8,
			center + dir * (inner_r - 9.5) - side * 4.8,
		])
		_draw_mm_triangle(outer, Color("#0b0c0d"))
		var inner := PackedVector2Array([
			center + dir * (inner_r - 3.0), center + dir * (inner_r - 8.6) + side * 3.2,
			center + dir * (inner_r - 8.6) - side * 3.2,
		])
		_draw_mm_triangle(inner, tint)
	var region_text := ""
	if map_data != null and map_data.available() and not map_id.is_empty():
		region_text = map_data.region_name(map_id, self_world_xz.x, self_world_xz.y)
	if not region_text.is_empty():
		var label := _minimap_fit(region_text, 7)
		var pill_width := minf(46.0, 12.0 + float(_minimap_text_units(label)) * 4.4)
		var pill := Rect2(center.x - pill_width * 0.5, center.y + 23.0, pill_width, 13.0)
		_plate(pill, Color("#0c1014dc"), _src_color(BRASS, 0.68), 4, 1, false)
		_text(8, Vector2(pill.position.x, pill.position.y + 9.5), label, PAPER,
			HORIZONTAL_ALIGNMENT_CENTER, pill.size.x, true, 2)
	var dir_self := self_facing.normalized()
	if dir_self.length_squared() < 0.5:
		dir_self = Vector2(0, -1)
	var side_self := Vector2(-dir_self.y, dir_self.x)
	var arrow := PackedVector2Array([
		center + dir_self * 6.2, center - dir_self * 3.6 + side_self * 3.6,
		center - dir_self * 1.4, center - dir_self * 3.6 - side_self * 3.6,
	])
	_draw_mm_triangle(arrow, Color("#0a1114"))
	var arrow_inner := PackedVector2Array([
		center + dir_self * 5.0, center - dir_self * 2.6 + side_self * 2.6,
		center - dir_self * 0.8, center - dir_self * 2.6 - side_self * 2.6,
	])
	_draw_mm_triangle(arrow_inner, TEAL)


func _draw_mm_triangle(points: PackedVector2Array, color: Color) -> void:
	if points.size() < 3:
		return
	draw_colored_polygon(points, color)


func _minimap_clip_segment(a: Vector2, b: Vector2, radius: float) -> Array:
	var d := b - a
	var aa := d.dot(d)
	if aa < 1e-6:
		return [a, b] if a.length() <= radius else []
	var bb := 2.0 * a.dot(d)
	var cc := a.dot(a) - radius * radius
	var disc := bb * bb - 4.0 * aa * cc
	if disc < 0.0:
		return []
	var sq := sqrt(disc)
	var t0 := maxf((-bb - sq) / (2.0 * aa), 0.0)
	var t1 := minf((-bb + sq) / (2.0 * aa), 1.0)
	if t0 >= t1:
		return []
	return [a + d * t0, a + d * t1]


func _draw_minimap_route(center: Vector2, inner_r: float, scale_px: float, map_id: String, pulse: float) -> void:
	if not bool(minimap_state.get("nav_active", false)):
		return
	var raw_info: Variant = minimap_state.get("nav_path", {})
	if not raw_info is Dictionary:
		return
	var path_info: Dictionary = raw_info
	if path_info.is_empty() or String(path_info.get("map_id", "")) != map_id:
		return
	var raw_path: Variant = path_info.get("path", [])
	if not raw_path is Array:
		return
	var points: Array[Vector2] = [Vector2.ZERO]
	for entry: Variant in raw_path:
		if entry is Vector2:
			points.append(((entry as Vector2) - self_world_xz) * scale_px)
	if points.size() < 2:
		return
	var radius := inner_r - 3.0
	var segments: Array = []
	for index in range(points.size() - 1):
		var clipped := _minimap_clip_segment(points[index], points[index + 1], radius)
		if clipped.size() == 2:
			segments.append(clipped)
	for seg: Array in segments:
		draw_line(center + seg[0], center + seg[1], Color("#071013cc"), 3.8, true)
	for seg: Array in segments:
		draw_line(center + seg[0], center + seg[1], Color("#7fe7d4"), 1.8, true)
	if String(path_info.get("target_map", "")) == map_id:
		var target_offset := Vector2(float(path_info.get("x", 0.0)) - self_world_xz.x,
			float(path_info.get("z", 0.0)) - self_world_xz.y) * scale_px
		if target_offset.length() <= inner_r - 5.0:
			var point := center + target_offset
			draw_arc(point, 5.0 + pulse * 2.5, 0.0, TAU, 16, Color(1.0, 0.83, 0.48, 0.85 - 0.5 * pulse), 1.4, true)
			draw_arc(point, 4.0, 0.0, TAU, 16, GOLD, 1.4, true)


func _minimap_tracked_targets() -> Array[Dictionary]:
	var targets: Array[Dictionary] = []
	if map_data == null or not map_data.available():
		return targets
	var map_id := String(minimap_state.get("map_id", ""))
	var raw_path: Variant = minimap_state.get("nav_path", {})
	var path_info: Dictionary = raw_path if raw_path is Dictionary else {}
	var raw_nav: Variant = minimap_state.get("nav", {})
	var nav_info: Dictionary = raw_nav if raw_nav is Dictionary else {}
	var target_map := String(path_info.get("target_map", nav_info.get("target_map", "")))
	if not target_map.is_empty():
		if target_map == map_id:
			targets.append({
				"x": float(path_info.get("x", nav_info.get("x", 0.0))),
				"z": float(path_info.get("z", nav_info.get("z", 0.0))),
				"tint": TEAL,
			})
		else:
			var route: Variant = path_info.get("route", [])
			if route is Array and not (route as Array).is_empty():
				var hop: Dictionary = (route as Array)[0]
				if String(hop.get("map", "")) == map_id:
					var portal: Dictionary = map_data.portal(String(hop.get("portal", "")))
					if not portal.is_empty():
						var pos: Array = portal.get("position_xz", [0.0, 0.0])
						targets.append({"x": float(pos[0]), "z": float(pos[1]), "tint": TEAL})
			else:
				for portal: Dictionary in map_data.portals_for_map(map_id):
					if String(portal.get("target_map", "")) == target_map:
						var pos: Array = portal.get("position_xz", [0.0, 0.0])
						targets.append({"x": float(pos[0]), "z": float(pos[1]), "tint": TEAL})
						break
	var raw_quests: Variant = minimap_state.get("quest_targets", [])
	if raw_quests is Array:
		for entry: Variant in raw_quests:
			if entry is Dictionary:
				targets.append({
					"x": float((entry as Dictionary).get("x", 0.0)),
					"z": float((entry as Dictionary).get("z", 0.0)),
					"tint": Color("#ffd36e"),
				})
	return targets

func _hint_text() -> String:
	if not online:
		return status_text
	if not has_self:
		return "正在读取角色状态"
	if not self_alive:
		return "倒下后将在营地余烬旁重生"
	if auto_active:
		return "自动战斗中 · 移动可手动接管，松开后继续自动"
	if _pickup_button_active():
		return "发现掉落 · 点击光柱或按 F 拾取"
	if in_safe_zone:
		return "穿过断门进入古道，营火旁不会受袭"
	if not target_view.is_empty():
		if bool(target_view.get("selected", false)):
			return "已锁定目标 · 点目标条解除 · 按住普攻"
		return "按住普攻连击 · 点击怪物锁定目标"
	return "沿石路前进，点击怪物或按 Tab 锁定目标"


func _draw_footer_chat(rect: Rect2, _area: Rect2) -> void:
	moon.chat(self, rect)


func _draw_network(rect: Rect2, _area: Rect2) -> void:
	var origin := rect.position
	var status_tint := GREEN if online else RED_LIGHT
	var clock := Time.get_time_string_from_system().substr(0, 5)
	_text(11, origin + Vector2(0, 12), clock, PAPER,HORIZONTAL_ALIGNMENT_LEFT,40,false,2)
	UI.glyph(self, "signal", Rect2(origin + Vector2(40, 0), Vector2(14, 16)), status_tint)
	_text(11, origin + Vector2(58, 12), "在线" if online else "离线", status_tint,HORIZONTAL_ALIGNMENT_LEFT,34,false,2)


func _draw_upgrade_prompt(rects: Dictionary) -> void:
	var prompt := _upgrade_prompt()
	if prompt.is_empty():
		return
	var card := _upgrade_card_rect(rects)
	var rarity := String(prompt.get("rarity", "common"))
	var tint := UI.rarity_color(rarity)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
	_plate(card, Color("#14141cee"), UI.alpha(UI.GOLD, 0.7 + 0.25 * pulse), 7, 1, true)
	draw_rect(Rect2(card.position + Vector2(1.0, 6.0), Vector2(2.0, card.size.y - 12.0)),
		UI.alpha(UI.GOLD, 0.8), true)
	var icon_rect := Rect2(card.position + Vector2(8.0, 8.0), Vector2(38.0, 38.0))
	_plate(icon_rect, UI.rarity_fill(rarity), UI.alpha(tint, 0.85), 5, 1, false)
	var icon_inner := icon_rect.grow(-4.0)
	if not UI.item_icon(self, String(prompt.get("item_id", "")), icon_inner):
		UI.glyph(self, "sword", icon_inner, tint)
	var text_x := card.position.x + 52.0
	var text_w := card.size.x - 80.0
	_text(11, Vector2(text_x, card.position.y + 22.0),
		_upgrade_fit(String(prompt.get("display_name", "")), 16), tint,
		HORIZONTAL_ALIGNMENT_LEFT, text_w, true, 2)
	_text(9, Vector2(text_x, card.position.y + 38.0), _upgrade_summary(prompt.get("delta", [])),
		GREEN, HORIZONTAL_ALIGNMENT_LEFT, text_w, true, 2)
	var equip_rect := _upgrade_card_equip_rect(rects)
	_plate(equip_rect, Color("#73362c"), UI.GOLD, 5, 1, false)
	_text(10, Vector2(equip_rect.position.x, equip_rect.position.y + 14.5), "穿 戴", PAPER,
		HORIZONTAL_ALIGNMENT_CENTER, equip_rect.size.x, true)
	var close_rect := _upgrade_card_close_rect(rects)
	_plate(close_rect, Color("#1b1c22"), UI.alpha(UI.BRASS, 0.75), 4, 1, false)
	_text(11, Vector2(close_rect.position.x, close_rect.position.y + 14.5), "×", ASH,
		HORIZONTAL_ALIGNMENT_CENTER, close_rect.size.x, true)


func _draw_onboarding(rects: Dictionary) -> void:
	if not _onboarding_visible():
		return
	var step: Dictionary = _onboarding.current_step()
	if step.is_empty():
		return
	var card := onboarding_card_rect(rects)
	_plate(card.grow(3.0), Color(0.015, 0.022, 0.028, 0.42), Color.TRANSPARENT, 10, 0, true)
	_plate(card, Color("#0b131be8"), _src_color(Color("#8f7750"), 0.78), 8, 1, true)
	_rect_frame(card.grow(-3.0), _src_color(TEAL, 0.14), 1.0)
	draw_rect(Rect2(card.position + Vector2(1.5, 7.0), Vector2(3.0, card.size.y - 14.0)),
		_src_color(GOLD, 0.86))
	draw_colored_polygon(PackedVector2Array([
		card.position + Vector2(13, 13), card.position + Vector2(17, 9),
		card.position + Vector2(21, 13), card.position + Vector2(17, 17),
	]), GOLD)
	_text(10, card.position + Vector2(26, 16),
		"战斗引导  %s" % _onboarding.progress_label(), GOLD,
		HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 78.0, true, 2)
	var dismiss := onboarding_dismiss_rect(rects)
	_plate(dismiss, Color("#17222b"), _src_color(BRASS, 0.72), 5, 1, false)
	_text(9, Vector2(dismiss.position.x, dismiss.position.y + 13.0), "收起", ASH,
		HORIZONTAL_ALIGNMENT_CENTER, dismiss.size.x, true, 2)
	draw_line(card.position + Vector2(10, 24), card.position + Vector2(card.size.x - 10, 24),
		_src_color(BRASS, 0.42), 1.0)
	_text(12, card.position + Vector2(11, 41), String(step.get("title", "")), PAPER,
		HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 22.0, true, 2)
	var lines := _wrap_dialogue(String(step.get("text", "")), _fonts[500], 9,
		card.size.x - 24.0, 2)
	for index in lines.size():
		_text(9, card.position + Vector2(12, 57 + index * 13), lines[index], ASH,
			HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 24.0, false, 2)


func _draw_actions(rects: Dictionary) -> void:
	var attack_center: Vector2 = rects["attack_center"]
	var auto_center: Vector2 = (rects["auto"] as Rect2).get_center()
	var aim_center: Vector2 = (rects["aim"] as Rect2).get_center()
	var cycle_center: Vector2 = (rects["cycle"] as Rect2).get_center()
	var skill_center: Vector2 = rects["skill_center"]
	var slot_entries: Array[Dictionary] = []
	for index in 4:
		var center := _skill_slot_center(rects, index)
		var sid := _quickbar_skill_id(index)
		var definition := _skill_definition(sid) if not sid.is_empty() else {}
		var cd := _skill_cooldown_for(sid) if not sid.is_empty() else 0
		var base_cd := maxi(1, int(definition.get("cooldown_ticks", skill_cooldown_ticks)))
		var toggle_skill := String(definition.get("effect", "damage")) == "toggle"
		var usable := not sid.is_empty() and online and has_self and self_alive and cd == 0 \
			and not input_blocked() and not dialogue_visible and (toggle_skill or not in_safe_zone)
		slot_entries.append({
			"index": index, "center": center, "id": sid, "def": definition,
			"cd": cd, "base_cd": base_cd, "usable": usable, "toggle": toggle_skill,
			"toggle_on": toggle_skill and _skill_toggle_on(sid),
		})
	# All round-button skins and glyphs share one atlas texture and batch together.
	for entry in slot_entries:
		var center: Vector2 = entry["center"]
		var rect := Rect2(center - Vector2(SKILL_RADIUS, SKILL_RADIUS), SKILL_SIZE)
		if String(entry["id"]).is_empty():
			UI.skin(self, "locked", rect)
		else:
			UI.skin(self, "skill" if bool(entry["usable"]) else "skill_dim", rect)
	UI.skin(self, "round_gold" if not target_view.is_empty() and bool(target_view.get("selected", false))
		else ("round_dim" if _can_select() else "round_off"), rects["aim"])
	UI.skin(self, "round_teal" if auto_active else "round_dim", rects["auto"])
	UI.skin(self, "round_dim" if _can_select() else "round_off", rects["cycle"])
	UI.skin(self, "attack" if _can_attack() else "round_off",
		Rect2(attack_center - Vector2(ATTACK_RADIUS, ATTACK_RADIUS), Vector2(ATTACK_RADIUS * 2.0, ATTACK_RADIUS * 2.0)))
	# Real quickbar skills use their SVG icons; empty slots keep dark glyphs.
	for entry in slot_entries:
		var center: Vector2 = entry["center"]
		var sid := String(entry["id"])
		if sid.is_empty():
			var fallback_glyph := String(SKILL_SLOTS[int(entry["index"])][1])
			UI.glyph(self, fallback_glyph, Rect2(center - Vector2(15, 15), Vector2(30, 30)), _src_color(MUTED, 0.42))
			continue
		var definition: Dictionary = entry["def"]
		var icon_name := String(definition.get("icon", ""))
		var texture := _skill_icon_texture(icon_name)
		var ready_tint := Color.WHITE if online and has_self and self_alive else Color(1, 1, 1, 0.55)
		if texture != null:
			draw_texture_rect(texture, Rect2(center - Vector2(18, 18), Vector2(36, 36)), false, ready_tint)
		else:
			UI.glyph(self, _skill_fallback_glyph(sid, int(entry["index"])),
				Rect2(center - Vector2(15, 15), Vector2(30, 30)),
				Color("#ffd9a0") if bool(entry["usable"]) else _src_color(MUTED, 0.55))
		var key_label := "Q" if int(entry["index"]) == 0 else str(int(entry["index"]))
		_text(8, Vector2(center.x - 25.0, center.y - 11.0), key_label, ASH,
			HORIZONTAL_ALIGNMENT_LEFT, 14.0, true, 2)
		var cd := int(entry["cd"])
		if cd > 0:
			var ratio := clampf(float(cd) / float(int(entry["base_cd"])), 0.0, 1.0)
			_arc_ribbon(center, SKILL_RADIUS - 2.2, 2.4, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - ratio),
				_src_color(TEAL, 0.9), 32)
			_text(10, Vector2(center.x - 20.0, center.y + 4.0), "%.1fs" % (float(cd) * 0.05), PAPER,
				HORIZONTAL_ALIGNMENT_CENTER, 40.0, true, 2)
		elif bool(entry["toggle_on"]):
			_arc_ribbon(center, SKILL_RADIUS - 1.6, 2.6, -PI * 0.5, -PI * 0.5 + TAU,
				_src_color(GOLD, 0.92), 36)
			UI.skin(self, "dot", Rect2(center + Vector2(10, -20), Vector2(9, 9)), TEAL)
			_text(8, Vector2(center.x + 2.0, center.y - 7.0), "开", GOLD,
				HORIZONTAL_ALIGNMENT_CENTER, 18.0, true, 2)
	UI.glyph(self, "aim", Rect2(aim_center - Vector2(10, 10), Vector2(20, 20)),
		GOLD if not target_view.is_empty() and bool(target_view.get("selected", false))
		else (PAPER if _can_select() else MUTED))
	UI.glyph(self, "auto", Rect2(auto_center + Vector2(-9, -14), Vector2(18, 18)),
		TEAL if auto_active else PAPER)
	UI.glyph(self, "cycle", Rect2(cycle_center - Vector2(9, 9), Vector2(18, 18)), PAPER if _can_select() else MUTED)
	UI.glyph(self, "sword", Rect2(attack_center - Vector2(30, 30), Vector2(60, 60)),
		Color("#ffe2b0") if _can_attack() else Color("#77736e"))
	if auto_active:
		UI.skin(self, "dot", Rect2(auto_center + Vector2(9, -17), Vector2(8, 8)), TEAL)
	if attack_down and _can_attack():
		UI.skin(self, "dot", Rect2(attack_center - Vector2(ATTACK_RADIUS - 4.2, ATTACK_RADIUS - 4.2),
			Vector2((ATTACK_RADIUS - 4.2) * 2.0, (ATTACK_RADIUS - 4.2) * 2.0)), Color("#8a3a22"))
	# Swing ribbon, primary caption and key hints.
	var swing_ratio := clampf(float(self_swing) / float(maxi(1, swing_ticks)), 0.0, 1.0)
	if swing_ratio > 0.0 and swing_ratio < 0.999:
		_arc_ribbon(attack_center, ATTACK_RADIUS - 2.0, 2.4, -PI * 0.5, -PI * 0.5 + TAU * swing_ratio,
			_src_color(GOLD, 0.9), 32)
	var primary_id := String(slot_entries[0]["id"])
	var primary_def: Dictionary = slot_entries[0]["def"]
	var primary_cd := int(slot_entries[0]["cd"])
	var caption := skill_name
	if not primary_id.is_empty():
		caption = String(primary_def.get("display_name", primary_id))
	var caption_tint := PAPER
	if not primary_id.is_empty() and primary_cd > 0:
		caption = "%.1fs" % (float(primary_cd) * 0.05)
		caption_tint = TEAL
	elif bool(slot_entries[0]["toggle_on"]):
		caption_tint = GOLD
	elif primary_id.is_empty() and not skill_id.is_empty():
		caption = skill_name
	var plate_rect := Rect2(skill_center + Vector2(-17, 13), Vector2(34, 13))
	_plate(plate_rect, Color("#0b0c0bf2"), _src_color(Color("#ab8956"), 0.6), 6, 1, false)
	_text(9, Vector2(plate_rect.position.x, plate_rect.position.y + 9.5), caption, caption_tint,
		HORIZONTAL_ALIGNMENT_CENTER, plate_rect.size.x, true, 2)
	_text(9, Vector2(auto_center.x - 19.0, auto_center.y + 15.0), "开启" if auto_active else "自动",
		TEAL if auto_active else PAPER, HORIZONTAL_ALIGNMENT_CENTER, 38.0, true, 2)


func _skill_fallback_glyph(skill_value: String, slot_index: int) -> String:
	if skill_value.contains("flame") or skill_value.contains("ember"):
		return "flare"
	if skill_value.contains("moon") or skill_value.contains("shadow"):
		return "vortex"
	if skill_value.contains("iron") or skill_value.contains("vow"):
		return "slash"
	var fallback: Array = ["flare", "vortex", "slash", "ice"]
	return String(fallback[clampi(slot_index, 0, fallback.size() - 1)])


func _draw_interact_button(rect: Rect2) -> void:
	var view := _interact_npc()
	var is_portal := String(view.get("kind", "npc")) == "portal"
	var accent := TEAL if is_portal else GOLD
	_plate(rect, Color("#141d20ec"), _src_color(accent, 0.62), 7, 1)
	draw_rect(Rect2(rect.position + Vector2(0, 6), Vector2(3, rect.size.y - 12)), _src_color(accent, 0.9))
	var verb := "前往" if is_portal else "交谈"
	if not is_portal:
		match String(view.get("service", "")):
			"heal":
				verb = "治疗"
			"supply":
				verb = "补给"
			"trade":
				verb = "交易"
	var label := "%s · %s   [E]" % [verb, String(view.get("name", "守夜人"))]
	_text(11, Vector2(rect.position.x, rect.position.y + rect.size.y * 0.5 + 4.0), label, accent,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true, 2)


func _draw_duel_button(rect: Rect2) -> void:
	var target_id := _duel_target_id()
	var view := _duel_opponent_view() if not duel_opponent_id.is_empty() else {}
	if view.is_empty() and not duel_invite_from.is_empty():
		view = {"name": duel_invite_name}
	if view.is_empty() and not target_id.is_empty():
		for remote in remote_views:
			if String(remote.get("id", "")) == target_id:
				view = remote
				break
	var who := String(view.get("name", "对手"))
	var active := not duel_opponent_id.is_empty()
	var invite := active == false and not duel_invite_from.is_empty()
	var accent := RED_LIGHT if active else (GOLD if invite else WARN)
	_plate(rect, _src_color(Color("#2a1a1a") if active else Color("#1f1a14"), 0.94), _src_color(accent, 0.72), 8, 1)
	var label := ""
	if active:
		label = "认输 · %s [G]" % who
	elif invite:
		label = "应战 · %s [G]" % who
	else:
		label = "决斗 · %s [G]" % who
	_text(10, Vector2(rect.position.x, rect.position.y + rect.size.y * 0.5 + 4.0), label,
		accent, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true, 2)


func _wrap_dialogue(text: String, font: Font, font_size: int, width: float, limit := 3) -> Array[String]:
	var lines: Array[String] = []
	var current := ""
	for index in text.length():
		var next := current + text.substr(index, 1)
		if not current.is_empty() and font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
			lines.append(current)
			current = text.substr(index, 1)
			if lines.size() >= limit:
				return lines
		else:
			current = next
	if not current.is_empty() and lines.size() < limit:
		lines.append(current)
	return lines


func _draw_dialogue(rect: Rect2, _area: Rect2) -> void:
	_plate(rect, Color("#0c1014f6"), _src_color(GOLD, 0.85), 9, 1)
	draw_rect(Rect2(rect.position + Vector2(0, 8), Vector2(3, rect.size.y - 16)), _src_color(GOLD, 0.9))
	UI.crest(self, rect.position + Vector2(26, 26), 14.0)
	_text(13, rect.position + Vector2(48, 25), dialogue_title, GOLD, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 68, true)
	var body_font: Font = _fonts[500]
	var lines := _wrap_dialogue(dialogue_text, body_font, 12, rect.size.x - 48.0)
	for index in lines.size():
		_text(12, rect.position + Vector2(24, 58 + index * 17), lines[index], ASH, HORIZONTAL_ALIGNMENT_LEFT, -1, false)
	_text(9, Vector2(rect.end.x - 150, rect.end.y - 9), "点击继续 · E", MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 136.0, false)


func _draw_stick(rect: Rect2) -> void:
	UI.skin(self, "stick", rect)
	var knob_center := rect.get_center() + _stick_vector * 27.0
	UI.skin(self, "thumb", Rect2(knob_center - Vector2(24.5, 24.5), Vector2(49, 49)))


func _draw_pickup_button(rect: Rect2) -> void:
	var target := _pickup_target()
	var pending := pickup_pending
	var view := target
	if view.is_empty():
		for entry in drop_views:
			if pending and String(entry.get("id", "")) == pending_drop_id:
				view = entry
				break
	var rarity := String(view.get("rarity", "common"))
	var owned := bool(view.get("owned_by_self", true))
	var edge := _src_color(UI.rarity_color(rarity) if rarity != "common" else BRASS, 0.95)
	if pending:
		edge = _src_color(TEAL, 0.9)
	elif not owned:
		edge = _src_color(MUTED, 0.7)
	var fill := UI.rarity_fill(rarity)
	if pending:
		fill = Color("#152424e6")
	_plate(rect, fill, edge, 11, 1)
	var label := ""
	var label_tint := PAPER
	if pending:
		label = "拾取中…"
		label_tint = TEAL
	elif not owned:
		label = "归属他人"
		label_tint = MUTED
	else:
		label = "拾取 · %s  [F]" % String(view.get("name", "武器"))
		label_tint = UI.rarity_color(rarity) if rarity != "common" else PAPER
	_text(11, Vector2(rect.position.x, rect.position.y + 19.0), label, label_tint,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true, 2)


func _draw_floaters(area: Rect2) -> void:
	var allowed := area.grow(120.0)
	var banner_rects := _banner_rects(area)
	var placed: Array[Rect2] = []
	for entry in floaters:
		var progress := clampf(float(entry["age"]) / float(entry["duration"]), 0.0, 1.0)
		var point := _project(entry["world_pos"])
		if point == Vector2.INF or not allowed.has_point(point):
			continue
		point.y -= 30.0 * progress
		# Crit / skill / finisher floaters pop in over the first 0.12 s and then
		# settle, making high-impact numbers legible in busy multi-target fights.
		var pop := 1.0
		if bool(entry["big"]):
			pop = 1.0 + 0.30 * (1.0 - smoothstep(0.0, 0.16, progress))
		var font_size := roundi((22 if bool(entry["big"]) else 16) * pop)
		point = _avoid_banners(point, font_size, banner_rects)
		point = _stack_floater(point, font_size, placed, banner_rects)
		placed.append(_float_rect(point, font_size))
		var alpha := 1.0 - smoothstep(0.62, 1.0, progress)
		var tint: Color = entry["color"]
		tint.a = alpha
		_text(font_size, point + Vector2(-90, 0), String(entry["text"]), tint,
			HORIZONTAL_ALIGNMENT_CENTER, 180.0, true, 4 if bool(entry["big"]) else 3)


func _banner_lines(text: String, width: float) -> Array[String]:
	var lines: Array[String] = []
	var font: Font = _fonts.get(700, null)
	if font == null:
		lines.append(text)
		return lines
	var current := ""
	var index := 0
	while index < text.length():
		var next := current + text.substr(index, 1)
		if not current.is_empty() and font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > width:
			lines.append(current)
			current = text.substr(index, 1)
			if lines.size() == 3:
				var last := lines[2]
				while not last.is_empty() and font.get_string_size(last + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > width:
					last = last.substr(0, last.length() - 1)
				lines[2] = last + "…"
				return lines
		else:
			current = next
		index += 1
	if not current.is_empty() and lines.size() < 3:
		lines.append(current)
	return lines


func _banner_rects(area: Rect2) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var width := 300.0
	var y := area.position.y + 116.0
	for entry in _banners:
		var lines := _banner_lines(String(entry.get("text", "")), width - 24.0)
		var height := maxf(38.0, 14.0 + float(lines.size()) * 16.0)
		rects.append(Rect2(area.get_center().x - width * 0.5, y, width, height))
		y += height + 6.0
	return rects


static func _float_rect(point: Vector2, font_size: int) -> Rect2:
	return Rect2(point.x - 90.0, point.y - float(font_size), 180.0, float(font_size) + 6.0)


static func _avoid_banners(point: Vector2, font_size: int, banner_rects: Array[Rect2]) -> Vector2:
	for banner in banner_rects:
		if _float_rect(point, font_size).intersects(banner.grow(4.0)):
			point.y = banner.end.y + float(font_size) + 8.0
	return point


static func _stack_floater(point: Vector2, font_size: int, placed: Array[Rect2],
		banner_rects: Array[Rect2]) -> Vector2:
	for _attempt in 4:
		var rect := _float_rect(point, font_size)
		var overlaps := false
		for other in placed:
			if rect.grow(2.0).intersects(other):
				overlaps = true
				break
		if not overlaps:
			return point
		var up := point
		up.y -= float(font_size) + 8.0
		var up_rect := _float_rect(up, font_size)
		var up_hits_banner := false
		for banner in banner_rects:
			if up_rect.intersects(banner.grow(4.0)):
				up_hits_banner = true
				break
		if up_hits_banner:
			point.y += float(font_size) + 8.0
		else:
			point = up
	return point


func _relic_reveal_rect(area: Rect2) -> Rect2:
	var safe := _safe_area().grow(-SAFE_MARGIN)
	var width := minf(404.0, maxf(280.0, safe.size.x - 24.0))
	var height := 128.0
	var banner_rects := _banner_rects(area)
	var y := area.position.y + 118.0
	if not banner_rects.is_empty():
		y = (banner_rects[banner_rects.size() - 1] as Rect2).end.y + 8.0
	y = clampf(y, safe.position.y + 76.0, safe.end.y - height - 48.0)
	return Rect2(safe.get_center().x - width * 0.5, y, width, height)


func _draw_relic_reveal(area: Rect2) -> void:
	if _relic_reveals.is_empty():
		return
	var entry: Dictionary = _relic_reveals[0]
	var duration := maxf(1.0, float(entry.get("duration", 3.35)))
	var progress := clampf(float(entry.get("age", 0.0)) / duration, 0.0, 1.0)
	var intro := smoothstep(0.0, 0.11, progress)
	var alpha := smoothstep(0.0, 0.07, progress) * (1.0 - smoothstep(0.84, 1.0, progress))
	if alpha <= 0.002:
		return
	var tint: Color = entry.get("tint", GOLD)
	var hot: Color = entry.get("hot", Color("#fff3cf"))
	var rest := _relic_reveal_rect(area)
	var slide := (1.0 - pow(1.0 - intro, 3.0)) * 18.0
	var card := Rect2(rest.position.x + slide, rest.position.y, rest.size.x, rest.size.y)
	_plate(card.grow(5.0), Color(0.01, 0.015, 0.02, 0.58 * alpha), Color.TRANSPARENT, 13, 0, true)
	_plate(card, Color(0.035, 0.044, 0.055, 0.96 * alpha), _src_color(GOLD, 0.94 * alpha), 10, 1, true)
	_rect_frame(card.grow(-4.0), _src_color(tint, 0.42 * alpha), 1.0)
	_rect_frame(card.grow(-7.0), _src_color(hot, 0.12 * alpha), 1.0)
	draw_rect(Rect2(card.position + Vector2(1.5, 13.0), Vector2(3.0, card.size.y - 26.0)),
		_src_color(tint, 0.9 * alpha))
	draw_rect(Rect2(card.position + Vector2(card.size.x - 4.5, 13.0), Vector2(3.0, card.size.y - 26.0)),
		_src_color(tint, 0.9 * alpha))
	# Cut-corner ornaments keep the card readable over snow, forge glow and dark crypt floors.
	for corner in 4:
		var right := corner % 2 == 1
		var bottom := corner >= 2
		var origin := Vector2(card.end.x if right else card.position.x,
			card.end.y if bottom else card.position.y)
		var sx := -1.0 if right else 1.0
		var sy := -1.0 if bottom else 1.0
		draw_line(origin + Vector2(sx * 3.0, sy * 12.0), origin + Vector2(sx * 12.0, sy * 3.0),
			_src_color(GOLD, 0.9 * alpha), 1.4, true)
		draw_line(origin + Vector2(sx * 12.0, sy * 3.0), origin + Vector2(sx * 23.0, sy * 3.0),
			_src_color(hot, 0.55 * alpha), 1.1, true)
	var icon_rect := Rect2(card.position + Vector2(17.0, 17.0), Vector2(76.0, 76.0))
	var icon_center := icon_rect.get_center()
	var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.006)
	draw_circle(icon_center, 41.0 + pulse * 2.0, _src_color(tint, 0.055 * alpha))
	draw_arc(icon_center, 39.0 + pulse * 2.0, -1.1, 2.1, 24, _src_color(tint, 0.56 * alpha), 1.4, true)
	draw_arc(icon_center, 39.0 + pulse * 2.0, 2.25, 5.3, 24, _src_color(GOLD, 0.48 * alpha), 1.0, true)
	for i in 8:
		var angle := float(i) * TAU / 8.0 + float(Time.get_ticks_msec()) * 0.00018
		var dir := Vector2(cos(angle), sin(angle))
		draw_line(icon_center + dir * 42.0, icon_center + dir * (46.0 + pulse * 3.0),
			_src_color(hot if i % 2 == 0 else tint, 0.44 * alpha), 1.2, true)
	_plate(icon_rect, Color(tint.r, tint.g, tint.b, 0.15 * alpha), _src_color(hot, 0.84 * alpha), 8, 1, false)
	var icon_inner := icon_rect.grow(-7.0)
	var item_id := String(entry.get("item_id", ""))
	if not UI.item_icon(self, item_id, icon_inner):
		UI.glyph(self, "sword", icon_inner, hot)
	var text_x := card.position.x + 108.0
	var text_w := card.size.x - 124.0
	var rank_text := "%s  ·  第一大陆遗物  ·  T%d" % [
		String(entry.get("quality", "首领专属")), int(entry.get("tier", 0))]
	_text(9, Vector2(text_x, card.position.y + 19.0), rank_text, _src_color(tint, alpha),
		HORIZONTAL_ALIGNMENT_LEFT, text_w, true)
	_text(20, Vector2(text_x, card.position.y + 43.0), String(entry.get("name", "稀有装备")),
		_src_color(hot, alpha), HORIZONTAL_ALIGNMENT_LEFT, text_w, true, 3)
	var source := "%s · %s" % [String(entry.get("boss_name", "余烬月首领")),
		String(entry.get("epithet", "秘境守望者"))]
	_text(9, Vector2(text_x, card.position.y + 59.0), _upgrade_fit(source, 46),
		_src_color(ASH, 0.92 * alpha), HORIZONTAL_ALIGNMENT_LEFT, text_w, false, 2)
	draw_line(Vector2(text_x, card.position.y + 68.0),
		Vector2(card.end.x - 16.0, card.position.y + 68.0), _src_color(tint, 0.32 * alpha), 1.0)
	var effect_name := String(entry.get("effect_name", "极境铭刻"))
	_text(10, Vector2(text_x, card.position.y + 84.0), "◆ " + effect_name,
		_src_color(tint, alpha), HORIZONTAL_ALIGNMENT_LEFT, text_w, true, 2)
	var effect_text := String(entry.get("effect_description", "首领专属的唯一力量。"))
	_text(9, Vector2(text_x, card.position.y + 99.0), _upgrade_fit(effect_text, 38),
		_src_color(PAPER, 0.94 * alpha), HORIZONTAL_ALIGNMENT_LEFT, text_w, false, 2)
	_text(8, Vector2(text_x, card.position.y + 117.0), "首领陨落遗物 · 掉落归属与拾取规则保持不变",
		_src_color(MUTED, 0.9 * alpha), HORIZONTAL_ALIGNMENT_LEFT, text_w, false, 1)
	# One reading sweep and a restrained opening glint. Reduced-flash mode keeps
	# only the stable frame and text.
	if not reduce_flash:
		var sweep := smoothstep(0.03, 0.1, progress) * (1.0 - smoothstep(0.24, 0.34, progress))
		if sweep > 0.001:
			var scan_t := clampf((progress - 0.03) / 0.31, 0.0, 1.0)
			var scan_x := lerpf(card.position.x - 24.0, card.end.x + 24.0, scan_t)
			var beam := PackedVector2Array([
				Vector2(scan_x - 24.0, card.position.y + 2.0), Vector2(scan_x, card.position.y + 2.0),
				Vector2(scan_x + 24.0, card.end.y - 2.0), Vector2(scan_x, card.end.y - 2.0),
			])
			draw_polygon(beam, PackedColorArray([
				Color(hot, 0.0), Color(hot, 0.085 * sweep * alpha),
				Color(hot, 0.035 * sweep * alpha), Color(hot, 0.0),
			]))
			draw_line(Vector2(scan_x, card.position.y + 5.0), Vector2(scan_x, card.end.y - 5.0),
				_src_color(hot, 0.56 * sweep * alpha), 1.2, true)
		var flash := (1.0 - smoothstep(0.0, 0.16, progress)) * alpha
		if flash > 0.001:
			_rect_frame(card.grow(3.0 + 5.0 * (1.0 - flash)), _src_color(hot, 0.62 * flash), 1.5)


func _draw_banners(area: Rect2) -> void:
	if _banners.is_empty():
		return
	var rects := _banner_rects(area)
	for index in range(_banners.size()):
		var entry: Dictionary = _banners[index]
		var rect := rects[index]
		var progress := clampf(float(entry["age"]) / float(entry["duration"]), 0.0, 1.0)
		var alpha := 1.0 - smoothstep(0.72, 1.0, progress)
		_plate(rect, Color(0.055, 0.07, 0.08, 0.88 * alpha), _src_color(GOLD, 0.75 * alpha), 8, 1)
		var tint: Color = entry["color"]
		tint.a = alpha
		var lines := _banner_lines(String(entry["text"]), rect.size.x - 24.0)
		var start_y := rect.position.y + (rect.size.y - float(lines.size()) * 16.0) * 0.5 + 13.0
		for line_index in lines.size():
			_text(13, Vector2(rect.position.x, start_y + float(line_index) * 16.0), lines[line_index], tint,
				HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true)


func _draw_event_chip(rect: Rect2) -> void:
	if event_views.is_empty():
		return
	var entry: Dictionary = event_views[0]
	var remaining := maxi(0, int(ceil(float(entry.get("remaining_s", 0.0)))))
	var label := "%s · +%d%% · %02d:%02d" % [
		String(entry.get("display_name", "活动")), int(entry.get("xp_bonus_percent", 0)),
		remaining / 60, remaining % 60]
	var font: Font = _fonts[700]
	var max_width := rect.size.x - 22.0
	if font != null and font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x > max_width:
		var name := String(entry.get("display_name", "活动"))
		var suffix := " · +%d%% · %02d:%02d" % [
			int(entry.get("xp_bonus_percent", 0)), remaining / 60, remaining % 60]
		while name.length() > 1 and font.get_string_size(name + suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x > max_width:
			name = name.substr(0, name.length() - 1)
		label = name + suffix
	_plate(rect, Color("#17130fe6"), _src_color(GOLD, 0.85), 7, 1)
	var pulse := 0.62 + 0.38 * sin(float(Time.get_ticks_msec()) * 0.006)
	draw_circle(rect.position + Vector2(11.0, rect.size.y * 0.5), 3.2, _src_color(WARN, pulse))
	_text(9, Vector2(rect.position.x + 19.0, rect.position.y + rect.size.y * 0.5 + 3.2), label, PAPER,
		HORIZONTAL_ALIGNMENT_LEFT, max_width, true)


func _draw_death(area: Rect2) -> void:
	var size := view_size()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.025, 0.02, 0.025, 0.56))
	var panel := Rect2(area.get_center() - Vector2(170, 64), Vector2(340, 128))
	_plate(panel, DARK_DEEP, _src_color(Color("#b35245"), 0.9), 10, 1)
	var center_x := panel.position.x + panel.size.x * 0.5
	draw_colored_polygon(PackedVector2Array([
		Vector2(center_x, panel.position.y + 15), Vector2(center_x + 8, panel.position.y + 23),
		Vector2(center_x, panel.position.y + 31), Vector2(center_x - 8, panel.position.y + 23),
	]), Color("#d95f50"))
	_text(22, Vector2(panel.position.x, panel.position.y + 60.0), "魂归营地", GOLD,
		HORIZONTAL_ALIGNMENT_CENTER, panel.size.x, true)
	var bar := Rect2(panel.position.x + 48.0, panel.position.y + 77.0, panel.size.x - 96.0, 8.0)
	draw_rect(bar.grow(1.2), Color("#090b0df2"))
	draw_rect(bar, Color("#231417"))
	var progress := 1.0 - clampf(float(self_respawn) / float(maxi(1, respawn_ticks)), 0.0, 1.0)
	if progress > 0.0:
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * progress, bar.size.y)), RED_LIGHT)
	var seconds := float(self_respawn) * 0.05
	var caption := "余烬重燃  %.1f 秒" % seconds if self_respawn > 0 else "正在返回营地…"
	_text(12, Vector2(panel.position.x, panel.position.y + 109.0), caption, PAPER,
		HORIZONTAL_ALIGNMENT_CENTER, panel.size.x, false)


func _draw_offline(area: Rect2) -> void:
	var size := view_size()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.025, 0.03, 0.38))
	var panel := Rect2(area.get_center() - Vector2(140, 30), Vector2(280, 60))
	_plate(panel, DARK_DEEP, _src_color(BRASS, 0.85), 10, 1)
	_text(15, Vector2(panel.position.x, panel.position.y + 36.0), status_text, GOLD,
		HORIZONTAL_ALIGNMENT_CENTER, panel.size.x, true)
