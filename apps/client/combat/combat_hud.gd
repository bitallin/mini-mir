extends Control

signal change_server_requested
signal target_requested(target_id: String)
signal pickup_requested(drop_id: String)
signal equip_requested(item_id: String)
signal discard_requested(item_id: String)
signal skill_requested(skill_id: String)
signal auto_requested(enabled: bool)
signal interact_requested(npc_id: String)
signal duel_requested(target_id: String)

const TOUCH_MOVE = preload("res://world/touch_move.gd")
const FEEDBACK = preload("res://combat/feedback_settings.gd")
const VIGNETTE_SHADER = preload("res://combat/combat_vignette.gdshader")
const UI = preload("res://combat/combat_ui.gd")
const BAG = preload("res://combat/combat_bag.gd")

const PAPER := Color("#fff1d6")
const GOLD := Color("#f3cd7c")
const BRASS := Color("#a98550")
const ASH := Color("#c8b79b")
const MUTED := Color("#8e8578")
const RED := Color("#b72532")
const RED_LIGHT := Color("#f06a55")
const TEAL := Color("#8ee6d1")
const DARK := Color("#11161ae8")
const DARK_DEEP := Color("#0c1014f2")
const WARN := Color("#ffb45c")
const OUTLINE := Color("#0b0c0d")

const IGNORE := Control.MOUSE_FILTER_IGNORE
const IDENTITY_SIZE := Vector2(292, 92)
const TARGET_SIZE := Vector2(268, 48)
const MINIMAP_SIZE := Vector2(132, 132)
const BAG_SIZE := Vector2(44, 44)
const PICKUP_SIZE := Vector2(140, 44)
const SKILL_SIZE := Vector2(60, 60)
const SKILL_RADIUS := 30.0
const AUTO_SIZE := Vector2(96, 36)
const DUEL_SIZE := Vector2(124, 36)
const DUEL_RANGE := 18.0
const QUEST_SIZE := Vector2(236, 72)
const INTERACT_SIZE := Vector2(236, 36)
const DIALOGUE_SIZE := Vector2(440, 124)
const STICK_RADIUS := 52.0
const ATTACK_RADIUS := 46.0
const MARGIN := 16.0
const EDGE_BANDS := 10
const EDGE_DEPTH := 42.0
const MINIMAP_PX_PER_M := 8.3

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
var monster_views: Array[Dictionary] = []
var remote_views: Array[Dictionary] = []
var drop_views: Array[Dictionary] = []
var floaters: Array[Dictionary] = []

var growth_items: Dictionary = {}
var pickup_range_m := 1.8
var bag_capacity := 6
var self_growth: Dictionary = {}
var has_growth := false
var self_level := 1
var self_xp := 0
var self_xp_next := 0
var self_attack := 0
var self_equipped := ""
var self_bag_count := 0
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
var dialogue_visible := false
var dialogue_title := ""
var dialogue_text := ""

var attack_down := false
var attack_press_count := 0
var change_server_available := false
var change_server_label := "更换线路"
var _change_server_rect := Rect2()
var _bag_button_rect := Rect2()
var _pickup_rect := Rect2()
var _bag: Control
var _attack_finger := -1
var _stick_finger := -1
var _mouse_attack := false
var _mouse_stick := false
var _stick_vector := Vector2.ZERO
var _fonts: Dictionary = {}
var _styles: Dictionary = {}
var _banners: Array[Dictionary] = []
var _vignette: ColorRect
var _vignette_material: ShaderMaterial


func _ready() -> void:
	mouse_filter = IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_setup_fonts()
	_build_vignette()
	_build_bag()
	var feedback: Dictionary = FEEDBACK.load_values()
	reduce_flash = bool(feedback.get("reduce_flash", false))
	screen_shake = bool(feedback.get("screen_shake", true))
	var args := OS.get_cmdline_user_args()
	notch_left = "--notch-left" in args
	notch_right = "--notch-right" in args
	resized.connect(queue_redraw)
	resized.connect(_update_vignette)
	set_process(true)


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


func _build_bag() -> void:
	_bag = BAG.new()
	_bag.name = "CombatBag"
	add_child(_bag)
	_bag.equip_requested.connect(func(item_id: String) -> void: equip_requested.emit(item_id))
	_bag.discard_requested.connect(func(item_id: String) -> void: discard_requested.emit(item_id))
	_bag.sound_requested.connect(func(clip: String) -> void:
		if ui_audio != null:
			ui_audio.play(clip)
	)
	_bag.closed.connect(queue_redraw)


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
	pickup_range_m = float(growth_def.get("pickup_range_m", 1.8))
	bag_capacity = clampi(int(growth_def.get("bag_capacity", 6)), 1, 6)
	if _bag != null:
		_bag.configure(growth_items, bag_capacity)
	queue_redraw()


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


func configure_quests(quest_definitions: Array, npc_definitions: Array) -> void:
	quests = quest_definitions
	npcs = npc_definitions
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
		queue_redraw()


func set_online(value: bool, text := "") -> void:
	online = value
	if not text.is_empty():
		status_text = text
	if not online:
		_reset_inputs()
		if _bag != null:
			_bag.close_panel(false)
		has_self = false
		self_alive = true
		monster_views.clear()
		remote_views.clear()
		drop_views.clear()
		target_view = {}
		self_swing = 0
		self_growth = {}
		has_growth = false
		pickup_pending = false
		pending_drop_id = ""
		self_skill = ""
		self_skill_cd = 0
		auto_active = false
		quest_state = {}
		npc_views.clear()
		portal_views.clear()
		duel_opponent_id = ""
		duel_invite_from = ""
		duel_invite_name = ""
		close_dialogue()
	queue_redraw()


func set_self_state(state: Dictionary, max_swing: int, max_respawn: int,
		world_xz: Vector2, facing: Vector2, safe: bool) -> void:
	swing_ticks = maxi(1, max_swing)
	respawn_ticks = maxi(1, max_respawn)
	if state.is_empty():
		has_self = false
		target_view = {}
		self_growth = {}
		has_growth = false
		duel_opponent_id = ""
		if _bag != null:
			_bag.close_panel(false)
		_reset_inputs()
		queue_redraw()
		return
	has_self = true
	self_id = String(state.get("id", self_id))
	self_hp = int(state.get("hp", 0))
	self_max_hp = maxi(1, int(state.get("max_hp", 1)))
	var was_alive := self_alive
	self_alive = bool(state.get("alive", self_hp > 0))
	if not self_alive and _bag != null and _bag.is_open():
		_bag.close_panel(false)
	self_swing = int(state.get("swing", 0))
	self_respawn = int(state.get("respawn", 0))
	self_skill = String(state.get("skill", ""))
	self_skill_cd = maxi(0, int(state.get("skill_cd", 0)))
	auto_active = bool(state.get("auto", false))
	duel_opponent_id = String(state.get("duel", ""))
	self_world_xz = world_xz
	if facing.length_squared() > 1e-6:
		self_facing = facing.normalized()
	in_safe_zone = safe
	_apply_growth(state)
	if _bag != null:
		_bag.set_state(state)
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
		self_equipped = ""
		self_bag_count = 0
		self_weapon_name = ""
		self_weapon_rarity = "common"
		return
	self_growth = raw
	has_growth = true
	self_level = int(self_growth.get("level", 1))
	self_xp = int(self_growth.get("xp", 0))
	self_xp_next = int(self_growth.get("xp_next", 0))
	self_attack = int(self_growth.get("attack", 0))
	self_equipped = String(self_growth.get("equipped", ""))
	var bag: Array = self_growth.get("bag", [])
	self_bag_count = bag.size()
	var equipped_item := ""
	for entry in bag:
		if entry is Dictionary and String(entry.get("id", "")) == self_equipped:
			equipped_item = String(entry.get("item", ""))
			break
	var definition: Dictionary = growth_items.get(equipped_item, {})
	self_weapon_name = String(definition.get("display_name", ""))
	self_weapon_rarity = String(definition.get("rarity", "common"))


func set_drops(views: Array[Dictionary]) -> void:
	drop_views = views
	queue_redraw()


func set_pickup_pending(pending: bool, drop_id := "") -> void:
	if pickup_pending == pending and pending_drop_id == drop_id:
		return
	pickup_pending = pending
	pending_drop_id = drop_id
	queue_redraw()


func input_blocked() -> bool:
	return _bag != null and _bag.is_open()


func bag_open() -> bool:
	return _bag != null and _bag.is_open()


func set_entities(monsters: Array[Dictionary], remotes: Array[Dictionary]) -> void:
	monster_views = monsters
	remote_views = remotes
	queue_redraw()


func set_target(view: Dictionary, focus_id: String) -> void:
	target_view = view
	target_id = focus_id
	queue_redraw()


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


func clear_transients() -> void:
	floaters.clear()
	_banners.clear()
	hurt = 0.0


func move_vector() -> Vector2:
	if not online or (has_self and not self_alive) or input_blocked():
		return Vector2.ZERO
	return _stick_vector


func view_size() -> Vector2:
	if size.x > 0.5 and size.y > 0.5:
		return size
	return get_viewport_rect().size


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


func layout_rects() -> Dictionary:
	var area := _safe_area()
	var identity := Rect2(area.position + Vector2(MARGIN, 14.0), IDENTITY_SIZE)
	var minimap_rect := Rect2(Vector2(area.end.x - MARGIN - MINIMAP_SIZE.x, area.position.y + 14.0), MINIMAP_SIZE)
	var target := Rect2(Vector2(area.get_center().x - TARGET_SIZE.x * 0.5, area.position.y + 14.0), TARGET_SIZE)
	var stick_center := Vector2(area.position.x + MARGIN + STICK_RADIUS, area.end.y - MARGIN - STICK_RADIUS)
	var attack_center := Vector2(area.end.x - MARGIN - ATTACK_RADIUS, area.end.y - MARGIN - ATTACK_RADIUS)
	var stick := Rect2(stick_center - Vector2(STICK_RADIUS, STICK_RADIUS), Vector2(STICK_RADIUS * 2.0, STICK_RADIUS * 2.0))
	var attack := Rect2(attack_center - Vector2(ATTACK_RADIUS, ATTACK_RADIUS), Vector2(ATTACK_RADIUS * 2.0, ATTACK_RADIUS * 2.0))
	var hint := Rect2(Vector2(area.position.x + MARGIN, stick.position.y - 52.0), Vector2(268.0, 42.0))
	var change_server := Rect2(Vector2(minimap_rect.end.x - 92.0, minimap_rect.end.y + 8.0), Vector2(92.0, 28.0))
	var bag := Rect2(Vector2(minimap_rect.position.x - 52.0, minimap_rect.position.y + 8.0), BAG_SIZE)
	var pickup := Rect2(Vector2(attack.end.x - PICKUP_SIZE.x, attack.position.y - 10.0 - PICKUP_SIZE.y), PICKUP_SIZE)
	var skill := Rect2(Vector2(attack.position.x - 10.0 - SKILL_SIZE.x,
		attack.position.y + (ATTACK_RADIUS * 2.0 - SKILL_SIZE.y) * 0.5), SKILL_SIZE)
	var auto_rect := Rect2(Vector2(pickup.position.x - 8.0 - AUTO_SIZE.x,
		pickup.position.y + (PICKUP_SIZE.y - AUTO_SIZE.y) * 0.5), AUTO_SIZE)
	var quest_rect := Rect2(Vector2(area.position.x + MARGIN, area.position.y + 114.0), QUEST_SIZE)
	var duel_rect := Rect2(Vector2(pickup.end.x - DUEL_SIZE.x, pickup.position.y - 8.0 - DUEL_SIZE.y), DUEL_SIZE)
	var interact := Rect2(Vector2(area.position.x + MARGIN, quest_rect.position.y + QUEST_SIZE.y + 8.0), INTERACT_SIZE)
	var dialogue := Rect2(Vector2(area.get_center().x - DIALOGUE_SIZE.x * 0.5,
		area.get_center().y - 32.0), DIALOGUE_SIZE)
	return {
		"area": area, "identity": identity, "target": target, "minimap": minimap_rect,
		"stick": stick, "stick_center": stick_center, "attack": attack, "attack_center": attack_center,
		"hint": hint, "change_server": change_server, "bag": bag, "pickup": pickup,
		"skill": skill, "skill_center": skill.get_center(), "auto": auto_rect, "duel": duel_rect,
		"quest": quest_rect, "interact": interact, "dialogue": dialogue,
	}


func attack_center() -> Vector2:
	return layout_rects()["attack_center"]


func stick_center() -> Vector2:
	return layout_rects()["stick_center"]


func _process(delta: float) -> void:
	if hurt > 0.0:
		hurt = maxf(0.0, hurt - delta * 2.6)
	if _bag != null and _bag.is_open():
		_bag.set_safe_area(_safe_area())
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
	if not _skill_ready():
		if ui_audio != null and online and has_self and self_alive:
			ui_audio.play("cancel")
		return
	if ui_audio != null:
		ui_audio.play("tap")
	skill_requested.emit(skill_id)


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
	if not visible or not is_inside_tree():
		return
	var rects := layout_rects()
	_change_server_rect = rects["change_server"]
	_bag_button_rect = rects["bag"]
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
			if key.pressed and not key.echo and input_blocked():
				_close_bag()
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
		if key.keycode == KEY_TAB or key.physical_keycode == KEY_TAB:
			if key.pressed and not key.echo and _can_select():
				_cycle_target()
				get_viewport().set_input_as_handled()
			return
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.canceled:
			_release_pointer(touch.index)
			get_viewport().set_input_as_handled()
			return
		if touch.pressed:
			if _pointer_press(touch.position, touch.index, true):
				get_viewport().set_input_as_handled()
		else:
			_release_pointer(touch.index)
			if _attack_finger == -1 and _stick_finger == -1 and not input_blocked():
				return
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if input_blocked():
			get_viewport().set_input_as_handled()
			return
		if drag.index == _stick_finger:
			_update_stick(drag.position)
			get_viewport().set_input_as_handled()
		elif drag.index == _attack_finger and drag.position.distance_to(attack_center()) > ATTACK_RADIUS * 1.45:
			_attack_finger = -1
			_set_attack(false)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		if button.pressed:
			if _pointer_press(button.position, -1, false):
				get_viewport().set_input_as_handled()
		else:
			if input_blocked():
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
	elif event is InputEventMouseMotion and _mouse_stick and not input_blocked():
		var motion := event as InputEventMouseMotion
		_update_stick(motion.position)


func _pointer_press(point: Vector2, index: int, is_touch: bool) -> bool:
	if dialogue_visible:
		close_dialogue()
		return true
	if input_blocked():
		_bag.handle_tap(point)
		return true
	if _bag_button_rect.has_point(point):
		_toggle_bag()
		return true
	if change_server_available and _change_server_rect.has_point(point):
		if ui_audio != null:
			ui_audio.play("tap")
		change_server_requested.emit()
		return true
	var rects := layout_rects()
	if online and has_self and not input_blocked():
		if _duel_button_active() and (rects["duel"] as Rect2).has_point(point):
			_request_duel()
			return true
		if (rects["auto"] as Rect2).has_point(point):
			_request_auto()
			return true
		if not skill_id.is_empty() and point.distance_to(rects["skill_center"]) <= SKILL_RADIUS * 1.15:
			_request_skill()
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


func _toggle_bag() -> void:
	if not online or not has_self or not has_growth or _bag == null:
		if ui_audio != null:
			ui_audio.play("cancel")
		return
	if _bag.is_open():
		_close_bag()
		return
	_reset_inputs()
	_bag.set_safe_area(_safe_area())
	_bag.open_panel({"alive": self_alive, "growth": self_growth})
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
	var world_pos: Vector3 = view.get("world_pos", Vector3.ZERO)
	return _project(world_pos + Vector3.UP * 1.45)


func drop_at(point: Vector2) -> String:
	if not online or not has_self or camera == null or not is_instance_valid(camera):
		return ""
	var best_id := ""
	var best_screen := INF
	var best_world := INF
	for view in drop_views:
		var anchor := drop_anchor(view)
		if anchor == Vector2.INF:
			continue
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


func _update_stick(point: Vector2) -> void:
	_stick_vector = ((point - stick_center()) / (STICK_RADIUS * 0.58)).limit_length(1.0)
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
	_set_attack(false)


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
	draw_style_box(_style(fill, edge, radius, border, shadow), rect)


func _text(font_size: int, pos: Vector2, text: String, tint: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, bold := false, outline := 0) -> void:
	if text.is_empty():
		return
	var font: Font = _fonts[700 if bold else 500]
	if outline > 0:
		draw_string_outline(font, pos, text, align, width, font_size, outline, Color(OUTLINE, 0.88))
	draw_string(font, pos, text, align, width, font_size, tint)


func _src_color(base: Color, alpha: float) -> Color:
	return Color(base.r, base.g, base.b, alpha)


func _draw() -> void:
	if input_blocked():
		# The bag modal draws its own scrim and panel; gameplay HUD stays hidden.
		return
	var rects := layout_rects()
	var area: Rect2 = rects["area"]
	if camera != null and is_instance_valid(camera) and has_self:
		_draw_world_badges(area)
	_draw_identity(rects["identity"], area)
	_draw_quest_tracker(rects["quest"], area)
	if not target_view.is_empty():
		_draw_target(rects["target"])
	_draw_minimap(rects["minimap"])
	if drop_views.is_empty() and not _pickup_button_active() and not _interact_active() and not _duel_button_active():
		_draw_hint(rects["hint"])
	_draw_stick(rects["stick_center"])
	_draw_attack(rects["attack_center"])
	if not skill_id.is_empty():
		_draw_skill_button(rects["skill_center"])
	if online and has_self:
		_draw_auto_button(rects["auto"])
	if _duel_button_active():
		_draw_duel_button(rects["duel"])
	if _interact_active():
		_draw_interact_button(rects["interact"])
	if _pickup_button_active():
		_draw_pickup_button(rects["pickup"])
	if has_self and has_growth and not input_blocked():
		_draw_bag_button(rects["bag"])
	if change_server_available:
		_draw_change_server(rects["change_server"])
	if camera != null and is_instance_valid(camera):
		_draw_floaters(area)
	_draw_banners(area)
	if dialogue_visible:
		_draw_dialogue(rects["dialogue"], area)
	if has_self and not self_alive:
		_draw_death(area)
	elif not online:
		_draw_offline(area)




func _project(world_pos: Vector3) -> Vector2:
	if camera == null or not is_instance_valid(camera):
		return Vector2.INF
	return camera.unproject_position(world_pos)


func _draw_world_badges(area: Rect2) -> void:
	var allowed := area.grow(56.0)
	for view in npc_views:
		var npc_pos := _project(view["world_pos"] + Vector3.UP * float(view.get("height_m", 1.6)) + Vector3.UP * 0.28)
		if npc_pos == Vector2.INF or not allowed.has_point(npc_pos):
			continue
		var name_text := String(view.get("name", "守夜人"))
		var title_text := String(view.get("title", ""))
		var font: Font = _fonts[700]
		var label_width: float = font.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var plate_width := maxf(74.0, label_width + 18.0)
		UI.plate(self, Rect2(npc_pos + Vector2(-plate_width * 0.5, -13.0), Vector2(plate_width, 22.0 if title_text.is_empty() else 34.0)),
			Color("#0d1014dc"), _src_color(GOLD if bool(view.get("in_range", false)) else BRASS, 0.72), 5, 1, false)
		_text(11, npc_pos + Vector2(-90, 3.0), name_text, GOLD, HORIZONTAL_ALIGNMENT_CENTER, 180.0, true, 3)
		if not title_text.is_empty():
			_text(9, npc_pos + Vector2(-90, 16.0), title_text, ASH, HORIZONTAL_ALIGNMENT_CENTER, 180.0, false, 2)
		var marker := String(view.get("marker", ""))
		if marker == "available" or marker == "ready":
			var diamond := PackedVector2Array([
				npc_pos + Vector2(0, -37), npc_pos + Vector2(8, -29),
				npc_pos + Vector2(0, -21), npc_pos + Vector2(-8, -29),
			])
			draw_colored_polygon(diamond, GOLD)
			_text(12, npc_pos + Vector2(-8, -25), "!" if marker == "available" else "?", OUTLINE,
				HORIZONTAL_ALIGNMENT_CENTER, 16.0, true)
		elif marker == "active":
			draw_arc(npc_pos + Vector2(0, -29), 5.0, 0.0, TAU, 16, _src_color(BRASS, 0.9), 1.6, true)
		if bool(view.get("in_range", false)):
			_text(9, npc_pos + Vector2(-60, 30.0), "E 交谈", TEAL, HORIZONTAL_ALIGNMENT_CENTER, 120.0, true, 2)
	for view in portal_views:
		var portal_pos := _project(view["world_pos"] + Vector3.UP * float(view.get("height_m", 2.4)))
		if portal_pos == Vector2.INF or not allowed.has_point(portal_pos):
			continue
		var portal_name := String(view.get("name", "传送门"))
		var portal_in_range := bool(view.get("in_range", false))
		var portal_width := maxf(92.0, UI.fonts()[700].get_string_size(portal_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 22.0)
		UI.plate(self, Rect2(portal_pos + Vector2(-portal_width * 0.5, -13.0), Vector2(portal_width, 24.0)),
			Color("#0d1014dc"), _src_color(GOLD if portal_in_range else TEAL, 0.75), 5, 1, false)
		_text(11, portal_pos + Vector2(-90, 3.0), portal_name, GOLD if portal_in_range else TEAL,
			HORIZONTAL_ALIGNMENT_CENTER, 180.0, true, 3)
		var diamond := PackedVector2Array([
			portal_pos + Vector2(0, -35), portal_pos + Vector2(7, -27),
			portal_pos + Vector2(0, -19), portal_pos + Vector2(-7, -27),
		])
		draw_colored_polygon(diamond, GOLD if portal_in_range else TEAL)
		draw_polyline(PackedVector2Array([diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]]),
			Color("#101418"), 1.2, true)
		if portal_in_range:
			_text(9, portal_pos + Vector2(-60, 30.0), "E 前往", GOLD, HORIZONTAL_ALIGNMENT_CENTER, 120.0, true, 2)
	for view in remote_views:
		var position := _project(view["world_pos"] + Vector3.UP * float(view["height_m"]) + Vector3.UP * 0.2)
		if position == Vector2.INF or not allowed.has_point(position):
			continue
		var ratio := clampf(float(view["hp"]) / maxf(1.0, float(view["max_hp"])), 0.0, 1.0)
		_text(10, position + Vector2(-34, 0), String(view["name"]), TEAL, HORIZONTAL_ALIGNMENT_CENTER, 68.0, true, 3)
		var bar := Rect2(position + Vector2(-22, 4), Vector2(44, 4))
		draw_rect(bar.grow(1.0), Color("#0b0d0fe6"))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("#58b9a6"))
	for view in monster_views:
		var point := _project(view["world_pos"] + Vector3.UP * float(view["height_m"]) + Vector3.UP * 0.22)
		if point == Vector2.INF or not allowed.has_point(point):
			continue
		var monster_id := String(view.get("id", ""))
		var focused := monster_id == target_id
		var warning := int(view.get("warning", 0))
		if not focused and warning <= 0:
			continue
		if focused:
			_text(11, point + Vector2(-38, 0), String(view.get("name", "")), WARN if warning > 0 else GOLD,
				HORIZONTAL_ALIGNMENT_CENTER, 76.0, true, 3)
		var bar := Rect2(point + Vector2(-28, 5), Vector2(56, 5))
		var ratio := clampf(float(view.get("hp", 0)) / maxf(1.0, float(view.get("max_hp", 1))), 0.0, 1.0)
		draw_rect(bar.grow(1.5), Color("#0b0d0ff2"))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), RED_LIGHT if focused else RED)
		if warning > 0:
			var total := maxi(1, int(view.get("telegraph_ticks", 1)))
			var remaining := clampf(float(warning) / float(total), 0.0, 1.0)
			draw_rect(bar.grow(2.5), WARN, false, 1.5)
			draw_rect(Rect2(bar.position + Vector2(0, 7.5), Vector2(bar.size.x * (1.0 - remaining), 2.0)), WARN)
		if focused:
			var diamond := PackedVector2Array([
				point + Vector2(0, -15), point + Vector2(4.5, -10.5),
				point + Vector2(0, -6), point + Vector2(-4.5, -10.5),
			])
			draw_colored_polygon(diamond, GOLD)
			if bool(target_view.get("selected", false)):
				var ring := PackedVector2Array([
					point + Vector2(0, -20), point + Vector2(7.5, -11.5),
					point + Vector2(0, -3), point + Vector2(-7.5, -11.5),
					point + Vector2(0, -20),
				])
				draw_polyline(ring, GOLD, 1.4, true)
	_draw_drop_badges(area, allowed)


func _draw_drop_badges(_area: Rect2, allowed: Rect2) -> void:
	for view in drop_views:
		var anchor := drop_anchor(view)
		if anchor == Vector2.INF or not allowed.has_point(anchor):
			continue
		var rarity := String(view.get("rarity", "common"))
		var owned := bool(view.get("owned_by_self", true))
		var in_range := bool(view.get("in_range", false))
		var pending := pickup_pending and String(view.get("id", "")) == pending_drop_id
		var seal_center := anchor + Vector2(0, -12)
		UI.quality_seal(self, seal_center, 9.5, rarity)
		var label := String(view.get("name", "武器"))
		var label_tint := UI.rarity_color(rarity) if rarity != "common" else PAPER
		if pending:
			label += " · 拾取中…"
			label_tint = TEAL
		elif not owned:
			label += " · 归属他人"
			label_tint = MUTED
		elif in_range:
			label += " · F 拾取"
			label_tint = GOLD
		else:
			label += " · %.1f m" % float(view.get("distance", 0.0))
			label_tint = ASH
		var label_font: Font = UI.fonts()[700]
		var label_width: float = label_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		UI.plate(self, Rect2(anchor + Vector2(-label_width * 0.5 - 7.0, 1.0), Vector2(label_width + 14.0, 19.0)),
			Color("#0d1014e6"), UI.alpha(UI.rarity_color(rarity) if rarity != "common" else UI.BRASS, 0.65), 5, 1, false)
		_text(11, anchor + Vector2(-90, 14), label, label_tint, HORIZONTAL_ALIGNMENT_CENTER, 180.0, true, 3)


func _quest_def() -> Dictionary:
	if not quest_state.is_empty():
		var id := String(quest_state.get("id", ""))
		if quest_defs.has(id):
			return quest_defs[id]
	if not quest_order.is_empty():
		return quest_defs.get(quest_order[0], {})
	return {}


func _quest_tracker_visible() -> bool:
	return online and has_self and not input_blocked() and not quest_state.is_empty() and not _quest_def().is_empty()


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
	if not _quest_tracker_visible():
		return
	var definition := _quest_def()
	var status := String(quest_state.get("status", "available"))
	var title := String(definition.get("title", "守夜契约"))
	var edge := GOLD if status == "active" or status == "available" else _src_color(BRASS, 0.75)
	_plate(rect, Color("#101518e0"), _src_color(edge, 0.78), 7, 1)
	draw_rect(Rect2(rect.position + Vector2(0, 7), Vector2(3, rect.size.y - 14)), _src_color(GOLD if status != "completed" else TEAL, 0.9))
	_text(12, rect.position + Vector2(12, 18), title, GOLD if status != "completed" else TEAL, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var objectives: Array = definition.get("objectives", [])
	if status == "completed":
		_text(10, rect.position + Vector2(12, 38), "契约已了 · 酬谢已领", TEAL, HORIZONTAL_ALIGNMENT_LEFT, -1, false)
		_text(9, rect.position + Vector2(12, 57), "与守夜人交谈可回顾旧约", MUTED, HORIZONTAL_ALIGNMENT_LEFT, -1, false)
		return
	if status == "available":
		_text(10, rect.position + Vector2(12, 38), "与守夜人交谈，立下契约", ASH, HORIZONTAL_ALIGNMENT_LEFT, -1, false)
		_text(9, rect.position + Vector2(12, 57), "营地 · 守夜人·赫克", MUTED, HORIZONTAL_ALIGNMENT_LEFT, -1, false)
		return
	var raw_progress: Array = quest_state.get("progress", [])
	for index in mini(objectives.size(), 2):
		var objective: Dictionary = objectives[index]
		var current := int(raw_progress[index]) if index < raw_progress.size() else 0
		var count := maxi(1, int(objective.get("count", 1)))
		current = mini(current, count)
		var line := "%s  %d/%d" % [String(objective.get("label", "目标")), current, count]
		var done := current >= count
		_text(10, rect.position + Vector2(12, 38 + index * 18), line, TEAL if done else ASH, HORIZONTAL_ALIGNMENT_LEFT, -1, false)
	if _quest_ready():
		_text(9, Vector2(rect.end.x - 86, rect.position.y + 18), "返回复命", GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 74.0, true)
	if not objectives.is_empty() and status == "active":
		var first: Dictionary = objectives[0]
		var count := maxi(1, int(first.get("count", 1)))
		var current := int(raw_progress[0]) if not raw_progress.is_empty() else 0
		var ratio := clampf(float(mini(current, count)) / float(count), 0.0, 1.0)
		var bar := Rect2(rect.position + Vector2(12, rect.size.y - 10), Vector2(rect.size.x - 24, 3))
		draw_rect(bar, Color("#0b0d0fa8"))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), GOLD if ratio < 1.0 else TEAL)


func _can_skill_draw() -> bool:
	return _can_skill()


func _draw_skill_button(center: Vector2) -> void:
	var definition: Dictionary = skills.get(skill_id, {})
	var available := _can_skill_draw()
	var ready := available and self_skill_cd == 0
	var ratio := clampf(float(self_skill_cd) / float(maxi(1, skill_cooldown_ticks)), 0.0, 1.0)
	draw_circle(center + Vector2(0, 3.0), SKILL_RADIUS + 4.0, Color(0.01, 0.02, 0.025, 0.36))
	draw_circle(center, SKILL_RADIUS, Color("#1b2b3a") if ready else Color("#1a2026"))
	draw_arc(center, SKILL_RADIUS, 0.0, TAU, 44, _src_color(GOLD if ready else MUTED, 0.92), 2.6, true)
	if ratio > 0.0:
		draw_arc(center, SKILL_RADIUS + 4.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - ratio), 36,
			_src_color(TEAL, 0.85), 2.4, true)
	var ink := PAPER if ready else Color("#7e7a72")
	if self_skill_cd > 0:
		_text(11, Vector2(center.x - SKILL_RADIUS, center.y + 4.0), "%.1fs" % (float(self_skill_cd) * 0.05),
			TEAL, HORIZONTAL_ALIGNMENT_CENTER, SKILL_RADIUS * 2.0, true, 2)
	else:
		_text(10, Vector2(center.x - SKILL_RADIUS, center.y + 4.0), String(definition.get("display_name", skill_name)),
			ink, HORIZONTAL_ALIGNMENT_CENTER, SKILL_RADIUS * 2.0, true, 2)
	_text(9, Vector2(center.x - SKILL_RADIUS, center.y - SKILL_RADIUS - 5.0), "Q", ASH,
		HORIZONTAL_ALIGNMENT_CENTER, SKILL_RADIUS * 2.0, true, 2)


func _draw_auto_button(rect: Rect2) -> void:
	var edge := GOLD if auto_active else _src_color(BRASS, 0.9)
	var fill := Color("#17302ff0") if auto_active else Color("#141a1de6")
	_plate(rect, fill, edge, 8, 1)
	var label := "自动战斗中" if auto_active else "自动战斗"
	_text(11, Vector2(rect.position.x, rect.position.y + rect.size.y * 0.5 + 4.0), label,
		TEAL if auto_active else PAPER, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true, 2)
	if auto_active:
		var dot := rect.position + Vector2(rect.size.x - 10.0, 10.0)
		draw_circle(dot, 3.0, TEAL)


func _draw_interact_button(rect: Rect2) -> void:
	var view := _interact_npc()
	var is_portal := String(view.get("kind", "npc")) == "portal"
	var accent := TEAL if is_portal else GOLD
	_plate(rect, Color("#141d20ec"), _src_color(accent, 0.62), 7, 1)
	draw_rect(Rect2(rect.position + Vector2(0, 6), Vector2(3, rect.size.y - 12)), _src_color(accent, 0.9))
	var verb := "前往" if is_portal else "交谈"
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


func _wrap_dialogue(text: String, font: Font, font_size: int, width: float) -> Array[String]:
	var lines: Array[String] = []
	var current := ""
	for index in text.length():
		var next := current + text.substr(index, 1)
		if not current.is_empty() and font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
			lines.append(current)
			current = text.substr(index, 1)
			if lines.size() >= 3:
				return lines
		else:
			current = next
	if not current.is_empty() and lines.size() < 3:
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


func _draw_identity(rect: Rect2, _area: Rect2) -> void:
	_plate(rect, DARK, _src_color(BRASS, 0.9), 8, 1)
	var emblem := rect.position + Vector2(32, 33)
	UI.crest(self, emblem, 23.0)
	var x := rect.position.x + 62.0
	var width := rect.size.x - 62.0 - 12.0
	var top := rect.position.y
	var bar := Rect2(x, top + 27.0, width, 15.0)
	draw_rect(bar.grow(1.5), Color("#090b0df2"))
	draw_rect(bar, Color("#211418"))
	var ratio := 0.0
	if has_self:
		ratio = clampf(float(self_hp) / maxf(1.0, float(self_max_hp)), 0.0, 1.0)
		if ratio > 0.0:
			var fill := Rect2(bar.position + Vector2(1, 1), Vector2((bar.size.x - 2.0) * ratio, bar.size.y - 2.0))
			draw_rect(fill, RED if ratio > 0.3 else Color("#d0443d"))
	var xp_bar := Rect2(x, top + 47.0, width, 5.0)
	var xp_ratio := 0.0
	if has_growth:
		draw_rect(xp_bar.grow(1.0), Color("#090b0df2"))
		draw_rect(xp_bar, Color("#1a2226"))
		xp_ratio = 1.0 if self_xp_next <= 0 else clampf(float(self_xp) / maxf(1.0, float(self_xp_next)), 0.0, 1.0)
		if xp_ratio > 0.0:
			draw_rect(Rect2(xp_bar.position, Vector2(xp_bar.size.x * xp_ratio, xp_bar.size.y)),
				GOLD if self_xp_next <= 0 else TEAL)
	var status := "营地安全区 · 休整"
	var status_tint := Color("#a9d68d")
	if not online:
		status = status_text
		status_tint = WARN
	elif has_self and not self_alive:
		status = "魂归营地 · 等待重生"
		status_tint = RED_LIGHT
	elif has_self and not in_safe_zone:
		status = "%s · 野外警戒" % map_name
		status_tint = GOLD
	# Text runs are grouped by font size/weight to keep 2D batching tight.
	_text(15, Vector2(x, top + 21.0), self_name, PAPER, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	if has_growth:
		_text(11, Vector2(x, top + 20.0), "Lv.%d" % self_level, GOLD, HORIZONTAL_ALIGNMENT_RIGHT, width, true)
		if has_self:
			_text(11, Vector2(bar.position.x, bar.position.y + 11.5), "%d / %d" % [self_hp, self_max_hp],
				PAPER, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, true)
		else:
			_text(11, Vector2(bar.position.x, bar.position.y + 11.5), "— / —",
				MUTED, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, true)
		var weapon_line := "攻击 %d" % self_attack
		if not self_weapon_name.is_empty():
			weapon_line += " · " + self_weapon_name
		_text(11, Vector2(x, top + 81.0), weapon_line,
			UI.rarity_color(self_weapon_rarity) if self_weapon_rarity != "common" else GOLD,
			HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		var xp_label := "经验 %d / %d" % [self_xp, self_xp_next] if self_xp_next > 0 else "已达最高等级"
		_text(9, Vector2(x, top + 63.0), xp_label, ASH)
		_text(9, Vector2(x, top + 63.0), status, status_tint, HORIZONTAL_ALIGNMENT_RIGHT, width)
	else:
		_text(10, Vector2(x + 64.0, top + 20.0), map_name + " · 巡逻", ASH)
		if has_self:
			_text(11, Vector2(bar.position.x, bar.position.y + 11.5), "%d / %d" % [self_hp, self_max_hp],
				PAPER, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, true)
		else:
			_text(11, Vector2(bar.position.x, bar.position.y + 11.5), "— / —",
				MUTED, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, false)
		_text(10, Vector2(x + 12.0, top + 64.0), status, status_tint, HORIZONTAL_ALIGNMENT_LEFT, -1, false)
		_text(10, Vector2(x, top + 82.0), map_name + " · 巡逻", ASH)


func _draw_target(rect: Rect2) -> void:
	_plate(rect, DARK, _src_color(Color("#c57a52"), 0.9), 8, 1)
	var focused_warning := int(target_view.get("warning", 0))
	var crest := rect.position + Vector2(21, 24)
	if bool(target_view.get("selected", false)):
		var halo := PackedVector2Array([
			crest + Vector2(0, -12.5), crest + Vector2(10.5, 0),
			crest + Vector2(0, 12.5), crest + Vector2(-10.5, 0), crest + Vector2(0, -12.5),
		])
		draw_polyline(halo, GOLD, 1.4, true)
	draw_colored_polygon(PackedVector2Array([
		crest + Vector2(0, -10), crest + Vector2(8, 0), crest + Vector2(0, 10), crest + Vector2(-8, 0),
	]), _src_color(WARN if focused_warning > 0 else RED_LIGHT, 0.95))
	draw_colored_polygon(PackedVector2Array([
		crest + Vector2(0, -5), crest + Vector2(4, 0), crest + Vector2(0, 5), crest + Vector2(-4, 0),
	]), Color("#2a1114"))
	var x := rect.position.x + 38.0
	_text(14, Vector2(x, rect.position.y + 19.0), String(target_view.get("name", "敌人")),
		WARN if focused_warning > 0 else PAPER, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var detail := "距离 %.1f m" % float(target_view.get("distance", 0.0))
	var detail_tint := ASH
	if focused_warning > 0:
		detail = "蓄力 %.1fs" % (float(focused_warning) * 0.05)
		detail_tint = WARN
	_text(10, Vector2(rect.position.x, rect.position.y + 18.0), detail, detail_tint,
		HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 12.0, focused_warning > 0)
	var bar := Rect2(x, rect.position.y + 26.0, rect.size.x - x - 12.0 + rect.position.x, 13.0)
	draw_rect(bar.grow(1.2), Color("#090b0df2"))
	draw_rect(bar, Color("#211418"))
	var ratio := clampf(float(target_view.get("hp", 0)) / maxf(1.0, float(target_view.get("max_hp", 1))), 0.0, 1.0)
	if ratio > 0.0:
		var fill := Rect2(bar.position + Vector2(1, 1), Vector2((bar.size.x - 2.0) * ratio, bar.size.y - 2.0))
		draw_rect(fill, RED)
	if focused_warning > 0:
		draw_rect(bar.grow(2.0), WARN, false, 1.5)
	_text(10, Vector2(bar.position.x, bar.position.y + 10.5),
		"%d / %d" % [int(target_view.get("hp", 0)), int(target_view.get("max_hp", 1))],
		PAPER, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, true)


func _draw_minimap(rect: Rect2) -> void:
	_plate(rect, DARK, _src_color(BRASS, 0.95), 10, 1)
	var inner := rect.grow(-5.0)
	draw_style_box(_style(Color("#121b1bd9"), Color("#3d3830"), 7, 1, false), inner)
	if minimap != null and has_self and not layout.is_empty():
		var mm: Dictionary = layout.get("minimap", {})
		var origin: Array = mm.get("origin_px", [384.0, 288.0])
		var meters_per_px := float(mm.get("meters_per_px", 0.125))
		var source_half := Vector2(inner.size.x, inner.size.y) * 0.5 / MINIMAP_PX_PER_M / meters_per_px
		var center_px := Vector2(float(origin[0]) + self_world_xz.x / meters_per_px,
			float(origin[1]) + self_world_xz.y / meters_per_px)
		var src := Rect2(center_px - source_half, source_half * 2.0)
		draw_texture_rect_region(minimap, inner, src, Color(0.92, 0.96, 0.95, 0.92), false, true)
		for view in monster_views:
			var pos_xz: Vector3 = view["world_pos"]
			if int(view.get("hp", 0)) <= 0:
				continue
			var delta := Vector2(pos_xz.x - self_world_xz.x, pos_xz.z - self_world_xz.y) * MINIMAP_PX_PER_M
			var point := inner.get_center() + delta
			if not inner.grow(-3.0).has_point(point):
				continue
			var focused := String(view.get("id", "")) == target_id
			draw_circle(point, 3.2 if focused else 2.6, GOLD if focused else Color("#ff5b46"))
		for view in drop_views:
			var pos_xz: Vector3 = view.get("world_pos", Vector3.ZERO)
			var delta := Vector2(pos_xz.x - self_world_xz.x, pos_xz.z - self_world_xz.y) * MINIMAP_PX_PER_M
			var point := inner.get_center() + delta
			if not inner.grow(-3.0).has_point(point):
				continue
			var rarity := String(view.get("rarity", "common"))
			UI.quality_seal(self, point, 5.0, rarity)
		for view in portal_views:
			var pos_xz: Vector3 = view.get("world_pos", Vector3.ZERO)
			var delta := Vector2(pos_xz.x - self_world_xz.x, pos_xz.z - self_world_xz.y) * MINIMAP_PX_PER_M
			var point := inner.get_center() + delta
			if not inner.grow(-3.0).has_point(point):
				continue
			var portal_tint := GOLD if bool(view.get("in_range", false)) else TEAL
			var marker := PackedVector2Array([
				point + Vector2(0, -4.2), point + Vector2(4.2, 0),
				point + Vector2(0, 4.2), point + Vector2(-4.2, 0),
			])
			draw_colored_polygon(marker, portal_tint)
			draw_polyline(PackedVector2Array([marker[0], marker[1], marker[2], marker[3], marker[0]]),
				Color("#0a1114"), 1.0, true)
		var center := inner.get_center()
		var dir := self_facing.normalized()
		if dir.length_squared() < 0.5:
			dir = Vector2(0, -1)
		var side := Vector2(-dir.y, dir.x)
		var arrow := PackedVector2Array([
			center + dir * 6.2, center - dir * 3.6 + side * 3.6, center - dir * 1.4, center - dir * 3.6 - side * 3.6,
		])
		draw_colored_polygon(arrow, Color("#0a1114"))
		draw_polyline(PackedVector2Array([arrow[0], arrow[1], arrow[2], arrow[3], arrow[0]]), TEAL, 1.6, true)
		_text(9, inner.position + Vector2(6, 14), "北", GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true, 2)
	else:
		_text(10, inner.position + Vector2(0, inner.size.y * 0.5 + 4.0), map_name,
			MUTED, HORIZONTAL_ALIGNMENT_CENTER, inner.size.x)


func _draw_hint(rect: Rect2) -> void:
	_plate(rect, Color("#101518d9"), _src_color(BRASS, 0.55), 7, 1)
	draw_rect(Rect2(rect.position + Vector2(0, 7), Vector2(3, rect.size.y - 14)), _src_color(GOLD, 0.9))
	var hint := "沿石路前进，点击怪物或按 Tab 锁定目标"
	if not online:
		hint = status_text
	elif not has_self:
		hint = "正在读取角色状态"
	elif not self_alive:
		hint = "倒下后将在营地余烬旁重生"
	elif auto_active:
		hint = "自动战斗中 · 移动或普攻可手动接管"
	elif _pickup_button_active():
		hint = "发现掉落 · 点击光柱或按 F 拾取"
	elif in_safe_zone:
		hint = "穿过断门进入古道，营火旁不会受袭"
	elif not target_view.is_empty():
		if bool(target_view.get("selected", false)):
			hint = "已锁定目标 · 点目标条解除 · 按住普攻"
		else:
			hint = "按住普攻连击 · 点击怪物锁定目标"
	_text(12, rect.position + Vector2(12, 17), "%s · 探索与讨伐" % map_name, GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	_text(10, rect.position + Vector2(12, 34), hint, ASH, HORIZONTAL_ALIGNMENT_LEFT, -1, false)


func _draw_stick(center: Vector2) -> void:
	var active := _stick_finger != -1 or _mouse_stick
	draw_circle(center, STICK_RADIUS, Color("#0d1317c8"))
	draw_arc(center, STICK_RADIUS, 0.0, TAU, 48, _src_color(GOLD if active else BRASS, 0.85), 2.2, true)
	var ticks := PackedVector2Array()
	for index in 4:
		var angle := float(index) * PI * 0.5
		var direction := Vector2(cos(angle), sin(angle))
		ticks.append(center + direction * (STICK_RADIUS - 8.0))
		ticks.append(center + direction * (STICK_RADIUS - 3.0))
	draw_multiline(ticks, _src_color(BRASS, 0.65), 2.0, true)
	var knob := center + _stick_vector * (STICK_RADIUS * 0.56)
	draw_circle(knob + Vector2(0, 1.5), 21.0, Color(0.01, 0.02, 0.025, 0.35))
	draw_circle(knob, 20.0, Color("#233033f2") if not active else Color("#304348f7"))
	draw_arc(knob, 20.0, 0.0, TAU, 32, _src_color(GOLD if active else ASH, 0.9), 2.0, true)


func _draw_attack(center: Vector2) -> void:
	var available := _can_attack()
	var ratio := clampf(float(self_swing) / float(maxi(1, swing_ticks)), 0.0, 1.0)
	draw_circle(center + Vector2(0, 3.0), ATTACK_RADIUS + 4.0, Color(0.01, 0.02, 0.025, 0.36))
	var fill := Color("#4e171f") if available else Color("#24282b")
	if attack_down and available:
		fill = Color("#7e252b")
	draw_circle(center, ATTACK_RADIUS, fill)
	draw_arc(center, ATTACK_RADIUS, 0.0, TAU, 48, _src_color(GOLD if available else MUTED, 0.92), 3.0, true)
	if ratio > 0.0:
		draw_arc(center, ATTACK_RADIUS + 4.0, -PI * 0.5, -PI * 0.5 + TAU * ratio, 40,
			_src_color(GOLD, 0.85), 2.6, true)
	# Leaf-spear glyph.
	var ink := PAPER if available else Color("#77736e")
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(15, -24), center + Vector2(21, -16), center + Vector2(2, -1),
		center + Vector2(-5, -6),
	]), ink)
	draw_line(center + Vector2(-6, -5), center + Vector2(-17, 7), ink, 3.0, true)
	_text(15, Vector2(center.x - ATTACK_RADIUS, center.y + 25.0), "普攻",
		ink, HORIZONTAL_ALIGNMENT_CENTER, ATTACK_RADIUS * 2.0, true)
	if ratio > 0.0:
		_text(10, Vector2(center.x, center.y + ATTACK_RADIUS + 18.0),
			"%.1fs" % (float(self_swing) * 0.05), GOLD, HORIZONTAL_ALIGNMENT_CENTER, 0.0, true)


func _draw_change_server(rect: Rect2) -> void:
	_plate(rect, Color("#141a1de6"), _src_color(BRASS, 0.8), 6, 1)
	_text(10, Vector2(rect.position.x, rect.position.y + 19.0), change_server_label, PAPER,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)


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
	_plate(rect, fill, edge, 8, 1)
	var label := ""
	var label_tint := PAPER
	if pending:
		label = "拾取中…"
		label_tint = TEAL
	elif not owned:
		label = "归属他人"
		label_tint = MUTED
	else:
		label = "拾取 · %s" % String(view.get("name", "武器"))
		label_tint = UI.rarity_color(rarity) if rarity != "common" else PAPER
	_text(12, Vector2(rect.position.x, rect.position.y + 27.0), label, label_tint,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true, 2)


func _draw_bag_button(rect: Rect2) -> void:
	var edge := GOLD if bag_open() else _src_color(BRASS, 0.9)
	var fill := Color("#1d2428f0") if bag_open() else Color("#141a1de6")
	_plate(rect, fill, edge, 8, 1)
	var ink := GOLD if bag_open() else PAPER
	UI.bag_glyph(self, Rect2(rect.position + Vector2(rect.size.x * 0.5 - 12.0, 2.0), Vector2(24.0, 24.0)), ink)
	_text(9, Vector2(rect.position.x, rect.position.y + 39.0), "行囊", ink,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true)
	if self_bag_count > 1:
		var badge := rect.position + Vector2(rect.size.x - 4.0, 4.0)
		draw_circle(badge, 8.0, Color("#0b0d0ff2"))
		draw_arc(badge, 8.0, 0.0, TAU, 20, GOLD, 1.2, true)
		_text(9, Vector2(badge.x - 8.0, badge.y + 3.5), str(self_bag_count), GOLD,
			HORIZONTAL_ALIGNMENT_CENTER, 16.0, true)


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
		var font_size := 20 if bool(entry["big"]) else 16
		point = _avoid_banners(point, font_size, banner_rects)
		point = _stack_floater(point, font_size, placed, banner_rects)
		placed.append(_float_rect(point, font_size))
		var alpha := 1.0 - smoothstep(0.62, 1.0, progress)
		var tint: Color = entry["color"]
		tint.a = alpha
		_text(font_size, point + Vector2(-90, 0), String(entry["text"]), tint,
			HORIZONTAL_ALIGNMENT_CENTER, 180.0, true, 4)


func _banner_rects(area: Rect2) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var width := 300.0
	var height := 38.0
	var y := area.position.y + 76.0
	for _entry in _banners:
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
		_text(14, Vector2(rect.position.x, rect.position.y + 24.0), String(entry["text"]), tint,
			HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true)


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
