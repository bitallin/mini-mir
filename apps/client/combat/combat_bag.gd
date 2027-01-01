extends Control

# Shared inventory state and authoritative actions for the two independent windows.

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
signal learn_skill_requested(skill_id: String)
signal upgrade_skill_requested(skill_id: String)
signal assign_skill_requested(slot: String, skill_id: String)
signal toggle_skill_requested(skill_id: String)
signal select_title_requested(title_id: String)
signal learn_talent_requested(talent_id: String)
signal reset_talent_requested
signal fashion_requested(slot: String, item_id: String)
signal fashion_show_requested(enabled: bool)
signal guild_requested(guild_id: String)
signal pk_requested(enabled: bool)
signal artifact_requested(artifact_id: String)
signal sound_requested(clip: String)
signal closed

const UI = preload("res://combat/combat_ui.gd")
const ACTOR = preload("res://combat/combat_actor.gd")
const CHAR_PANEL = preload("res://combat/character_panel.gd")
const PANEL_DESIGN := Vector2(936, 516)
const MOON = preload("res://combat/moon_window.gd")
const PAGE_SIZE := 24
var window := MOON.new()

const MAX_CAPACITY := 400
const CONFIRM_MS := 3000
const TOAST_MS := 2400

const SLOT_ORDER := [
	"weapon", "helmet", "armor", "necklace", "bracelet_1", "bracelet_2",
	"ring_1", "ring_2", "belt", "boots", "medal", "pendant",
]
const SLOT_CATEGORY := {
	"weapon": "weapon", "helmet": "helmet", "armor": "armor", "necklace": "necklace",
	"bracelet_1": "bracelet", "bracelet_2": "bracelet", "ring_1": "ring", "ring_2": "ring",
	"belt": "belt", "boots": "boots", "medal": "medal", "pendant": "pendant",
}
const SLOT_LABELS := {
	"weapon": "武器", "helmet": "头盔", "armor": "衣服", "necklace": "项链",
	"bracelet_1": "手镯·左", "bracelet_2": "手镯·右", "ring_1": "戒指·左", "ring_2": "戒指·右",
	"belt": "腰带", "boots": "靴子", "medal": "勋章", "pendant": "玉佩",
}
const CATEGORY_LABELS := {
	"weapon": "武器", "helmet": "头盔", "armor": "衣服", "necklace": "项链",
	"bracelet": "手镯", "ring": "戒指", "belt": "腰带", "boots": "靴子", "medal": "勋章", "pendant": "玉佩",
}
const KIND_LABELS := {
	"equipment": "装备", "consumable": "消耗品", "material": "材料", "special": "特殊物品",
}
const KIND_TABS := [
	["all", "全部"], ["equipment", "装备"], ["material", "材料"],
	["consumable", "消耗"], ["special", "特殊"],
]
const QUALITY_FILTERS := [
	["all", "品质"], ["common", "普通"], ["rare", "稀有"], ["epic", "史诗"],
]
const AUTO_RARITIES := [["common", "普通"], ["rare", "稀有"], ["epic", "史诗"]]
const AUTO_SLOTS := [
	["weapon", "武器"], ["helmet", "头盔"], ["armor", "衣服"], ["belt", "腰带"], ["boots", "靴子"],
	["necklace", "项链"], ["bracelet", "手镯"], ["ring", "戒指"], ["medal", "勋章"], ["pendant", "玉佩"],
]
const SLOT_FILTERS := [
	["all", "部位"], ["weapon", "武器"], ["helmet", "头盔"], ["armor", "衣服"],
	["necklace", "项链"], ["bracelet", "手镯"], ["ring", "戒指"],
	["belt", "腰带"], ["boots", "靴子"], ["medal", "勋章"], ["pendant", "玉佩"],
]
const LEVEL_FILTERS := [
	["all", "等级"], ["low", "≤5"], ["mid", "6–14"], ["high", "≥15"],
]
const SORT_OPTIONS := [
	["quality", "品质"], ["level", "等级"], ["slot", "部位"], ["recent", "获得"], ["name", "名称"],
]
const STAT_LABELS := {
	"attack": "攻击", "defense": "防御", "max_hp": "生命", "max_mp": "魔法",
	"crit_rate": "暴击率", "crit_damage": "暴击伤害", "attack_speed": "攻速", "damage_bonus": "增伤",
	"break_power": "破势", "damage_reduction": "免伤", "poise": "定力", "life_steal": "吸血",
	"mana_regen": "回魔", "cooldown_reduction": "冷却缩减", "move_speed": "移速",
	"fire_damage": "火焰伤害", "frost_damage": "冰霜伤害", "shadow_damage": "暗影伤害",
	"fire_resist": "火焰抗性", "frost_resist": "冰霜抗性", "shadow_resist": "暗影抗性",
	"moonlight_max": "月辉上限", "moonlight_gain": "月辉获取", "moonlight_power": "月辉增伤",
}
const STAT_SUFFIX := {
	"crit_rate": "%", "crit_damage": "%", "attack_speed": "%", "damage_bonus": "%",
	"break_power": "%", "damage_reduction": "%", "poise": "%", "life_steal": "%",
	"mana_regen": "%", "cooldown_reduction": "%", "move_speed": "%",
	"fire_damage": "%", "frost_damage": "%", "shadow_damage": "%",
	"fire_resist": "%", "frost_resist": "%", "shadow_resist": "%",
	"moonlight_gain": "%", "moonlight_power": "%",
}
const SET_EFFECT_TEXT := {
	"ember_echo": "余烬回响：对灼烧或日灼目标造成伤害时，月辉获取 +%d%%",
	"moon_resonance": "月相共鸣：月辉解放后返还 %d%% 已消耗月辉",
}
const RARITY_RANK := {"common": 0, "rare": 1, "epic": 2}
const KIND_RANK := {"equipment": 0, "consumable": 1, "material": 2, "special": 3}
# Relative worth of attack / defense / max_hp when judging an equipment swap.
const UPGRADE_WEIGHTS := [4, 3, 1]
const UPGRADE_STAT_LABELS := ["攻击", "防御", "生命"]
const DEFAULT_CURRENCIES := [
	{"id": "gold", "display_name": "金币", "icon": "coin_gold"},
	{"id": "moon_essence", "display_name": "月华", "icon": "coin_moon"},
]

var items: Dictionary = {}
var catalog_capacity := 20
var capacity := 20
var safe_area := Rect2()
var self_state: Dictionary = {}
var selected_id := ""
var selected := -1
var selected_slot := ""
var confirm_discard := false
var split_mode := false
var split_count := 1
var alive := true
var character_name := "守夜人"
var slot_defs: Array = []
var categories := SLOT_CATEGORY.duplicate()
var slot_labels: Dictionary = {}
var affix_defs: Dictionary = {}
var affix_counts: Dictionary = {}
var entries: Dictionary = {}

var rules_currencies: Array = []
var rules_bag_expand: Dictionary = {}
var rules_salvage: Dictionary = {}
var rules_enhance: Dictionary = {}
var exchanges: Dictionary = {}
var rules_sets: Dictionary = {}
var character_catalog: Dictionary = {}
var quest_labels: Dictionary = {}
var _character_panel: RefCounted

var filter_kind := "all"
var filter_quality := "all"
var filter_slot := "all"
var filter_level := "all"
var sort_key := "quality"
var page := 0
var salvage_mode := false
var salvage_selection: Dictionary = {}
var review_page := 0
var bag_context: Dictionary = {}
var salvage_confirm_armed := false
var salvage_rules_open := false
var auto_salvage_rules := {
	"enabled": false, "rarities": [], "slots": [],
}
var auto_salvage_draft: Dictionary = {}

var _layout_scale := 1.0
var _layout_origin := Vector2.ZERO
var _preview_container: SubViewportContainer
var _preview_viewport: SubViewport
var _preview_actor: Node3D
var _preview_built := false
var _preview_signature := ""
var _preview_materials: Dictionary = {}
var _set_totals: Dictionary = {}
var _view_cache: Array[Dictionary] = []
var _state_signature := ""
var _confirm_deadline_ms := 0
var _toast_text := ""
var _toast_tint := UI.PAPER
var _toast_until_ms := 0
var _anim_time := 0.0
var _pulse_until_ms := 0
var _seen_sent: Dictionary = {}
var _salvage_pending: Array[String] = []
var _upgrade_map: Dictionary = {}
var _known_bag_ids: Dictionary = {}
var _tracking_initialized := false
var _pending_upgrades: Array[String] = []
var _dismissed_upgrades: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	z_index = 20
	set_process(true)
	if _character_panel == null:
		_character_panel = CHAR_PANEL.new()


func configure_quest_labels(quest_defs: Array) -> void:
	quest_labels.clear()
	for entry in quest_defs:
		if not entry is Dictionary:
			continue
		var quest_id := String((entry as Dictionary).get("id", ""))
		if quest_id.is_empty():
			continue
		var label := String((entry as Dictionary).get("title", (entry as Dictionary).get("display_name", "")))
		if not label.is_empty():
			quest_labels[quest_id] = label
	_refresh_view()
	queue_redraw()


func configure_character(character_data: Dictionary) -> void:
	character_catalog = character_data.duplicate(true)
	if _character_panel == null:
		_character_panel = CHAR_PANEL.new()
	_refresh_view()
	queue_redraw()


func configure(catalog: Dictionary, bag_capacity: int, slots: Array = [],
		affixes: Dictionary = {}, counts: Dictionary = {}, rules: Dictionary = {}) -> void:
	items = catalog
	catalog_capacity = clampi(bag_capacity, 1, MAX_CAPACITY)
	slot_defs = slots.duplicate(true) if not slots.is_empty() else []
	categories = SLOT_CATEGORY.duplicate()
	slot_labels.clear()
	for slot_def in slot_defs:
		if slot_def is Dictionary:
			var key := String(slot_def.get("key", ""))
			if not key.is_empty():
				categories[key] = String(slot_def.get("category", key))
				slot_labels[key] = String(slot_def.get("label", SLOT_LABELS.get(key, key)))
	if slot_labels.is_empty():
		slot_labels = SLOT_LABELS.duplicate()
	affix_defs = affixes.duplicate(true)
	affix_counts = counts.duplicate(true)
	_configure_rules(rules)
	_rebuild_catalog_caches()
	_preview_signature = ""
	_refresh_view()
	queue_redraw()


func _configure_rules(rules: Dictionary) -> void:
	var raw_currencies: Variant = rules.get("currencies", [])
	rules_currencies = raw_currencies if raw_currencies is Array else []
	if rules_currencies.is_empty():
		rules_currencies = DEFAULT_CURRENCIES.duplicate(true)
	var raw_expand: Variant = rules.get("bag_expand", {})
	rules_bag_expand = raw_expand if raw_expand is Dictionary else {}
	var raw_salvage: Variant = rules.get("salvage", {})
	rules_salvage = raw_salvage if raw_salvage is Dictionary else {}
	var raw_enhance: Variant = rules.get("enhance", {})
	rules_enhance = raw_enhance if raw_enhance is Dictionary else {}
	var raw_sets: Variant = rules.get("sets", {})
	rules_sets = raw_sets if raw_sets is Dictionary else {}
	exchanges = rules.get("exchanges", {})


func _sync_auto_salvage_rules() -> void:
	var next := {"enabled": false, "rarities": [], "slots": []}
	var raw: Variant = _growth().get("auto_salvage", {})
	if raw is Dictionary:
		var view: Dictionary = raw
		next["enabled"] = bool(view.get("enabled", false))
		var rarities: Array = []
		var raw_rarities: Variant = view.get("rarities", [])
		if raw_rarities is Array:
			for value: Variant in raw_rarities:
				var key := String(value)
				if key in ["common", "rare", "epic"] and not rarities.has(key):
					rarities.append(key)
		var slots: Array = []
		var raw_slots: Variant = view.get("slots", [])
		if raw_slots is Array:
			for value: Variant in raw_slots:
				var key := String(value)
				if AUTO_SLOTS.any(func(pair: Array) -> bool: return String(pair[0]) == key) \
						and not slots.has(key):
					slots.append(key)
		next["rarities"] = rarities
		next["slots"] = slots
	auto_salvage_rules = next


func _rebuild_catalog_caches() -> void:
	_set_totals.clear()
	for item_id: Variant in items.keys():
		var def: Variant = items[item_id]
		if not def is Dictionary:
			continue
		var set_id := String((def as Dictionary).get("set_id", ""))
		if not set_id.is_empty() and exchanges.get(item_id, {}).get("rank", "base") == "base":
			_set_totals[set_id] = int(_set_totals.get(set_id, 0)) + 1


func configure_assets(asset_entries: Dictionary) -> void:
	entries = asset_entries
	_preview_signature = ""
	if _preview_container == null:
		_preview_built = false
	if visible:
		_ensure_preview()
		_layout_preview()
		_sync_preview(true)
	queue_redraw()


func set_character_name(value: String) -> void:
	if not value.is_empty() and value != character_name:
		character_name = value
		if visible:
			queue_redraw()


func set_safe_area(area: Rect2) -> void:
	if safe_area != area:
		safe_area = area
		_layout_preview()
		queue_redraw()


func set_state(state: Dictionary) -> void:
	var previous_id := selected_id
	self_state = state
	_sync_auto_salvage_rules()
	alive = bool(state.get("alive", true))
	capacity = _effective_capacity()
	if not selected_id.is_empty() and _bag_index_of(selected_id) < 0:
		selected_id = ""
	if selected_id.is_empty():
		_sync_selected_index()
	if not selected_slot.is_empty() and not categories.has(selected_slot):
		selected_slot = ""
	if selected_id != previous_id:
		confirm_discard = false
		split_mode = false
	if not _can_discard_selected():
		confirm_discard = false
	if split_mode and not _can_split_selected():
		split_mode = false
	if not _salvage_pending.is_empty():
		var remaining := false
		for id in _salvage_pending:
			if _bag_index_of(id) >= 0:
				remaining = true
				break
		if not remaining:
			_salvage_pending.clear()
			salvage_mode = false
			salvage_rules_open = false
			auto_salvage_draft.clear()
			_restore_bag_context()
			salvage_confirm_armed = false
			salvage_selection.clear()
			_toast("回收完成", UI.GOLD)
	var signature := _compute_state_signature()
	if not _state_signature.is_empty() and signature != _state_signature:
		confirm_discard = false
		salvage_confirm_armed = false
		if split_mode and not _can_split_selected():
			split_mode = false
	_state_signature = signature
	_refresh_view()
	_update_upgrade_tracking()
	if visible:
		_layout_preview()
		_ensure_preview()
		_sync_preview()
		queue_redraw()


func open_panel(state: Dictionary, section := "bag") -> void:
	self_state = state
	if _character_panel == null:
		_character_panel = CHAR_PANEL.new()
	_character_panel.reset()
	bag_context.clear()
	window.reset(section)
	if section == "status":
		_character_panel.main_tab = "status"
	confirm_discard = false
	salvage_confirm_armed = false
	split_mode = false
	selected_slot = ""
	filter_kind = "all"
	filter_quality = "all"
	filter_slot = "all"
	filter_level = "all"
	sort_key = "quality"
	page = 0
	salvage_mode = false
	salvage_rules_open = false
	auto_salvage_draft.clear()
	_sync_auto_salvage_rules()
	salvage_selection.clear()
	_salvage_pending.clear()
	_seen_sent.clear()
	toast_clear()
	alive = bool(state.get("alive", true))
	capacity = _effective_capacity()
	_state_signature = _compute_state_signature()
	selected_id = ""
	_refresh_view()
	if not _view_cache.is_empty():
		selected_id = String(_view_cache[0].get("id", ""))
	_sync_selected_index()
	_ensure_selected_visible()
	visible = true
	_layout_preview()
	_sync_preview(true)
	queue_redraw()


func close_panel(play_sound := true) -> void:
	if not visible:
		return
	visible = false
	confirm_discard = false
	salvage_confirm_armed = false
	split_mode = false
	salvage_mode = false
	salvage_rules_open = false
	auto_salvage_draft.clear()
	salvage_selection.clear()
	toast_clear()
	if _preview_viewport != null:
		_preview_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if play_sound:
		sound_requested.emit("cancel")
	closed.emit()
	queue_redraw()


func is_open() -> bool:
	return visible


func _process(delta: float) -> void:
	if not visible:
		return
	var now := Time.get_ticks_msec()
	var needs_redraw := false
	if _character_panel != null and _character_panel.tick(now):
		needs_redraw = true
	if (window.section == "bag" and not salvage_rules_open and not _upgrade_map.is_empty()) or _pulse_until_ms > now \
			or _toast_until_ms > now or _confirm_deadline_ms > now:
		_anim_time = fmod(_anim_time + delta, 1000.0)
		needs_redraw = true
	if _confirm_deadline_ms > 0 and now >= _confirm_deadline_ms:
		_confirm_deadline_ms = 0
		confirm_discard = false
		salvage_confirm_armed = false
		needs_redraw = true
	if _toast_until_ms > 0 and now >= _toast_until_ms:
		_toast_until_ms = 0
		_toast_text = ""
		needs_redraw = true
	if needs_redraw:
		queue_redraw()


# --- layout ------------------------------------------------------------------

func _layout_metrics() -> Dictionary:
	var area := safe_area
	if area.size.x <= 1.0 or area.size.y <= 1.0:
		area = Rect2(Vector2.ZERO, size)
	if area.size.x <= 1.0 or area.size.y <= 1.0:
		area = Rect2(Vector2.ZERO, Vector2(960, 540))
	var scale := minf(1.0, minf(area.size.x / 948.0, area.size.y / 528.0))
	if scale <= 0.05:
		scale = 1.0
	var origin := area.position + (area.size - PANEL_DESIGN * scale) * 0.5
	return {"scale": scale, "origin": origin.floor()}


func _pager_count() -> int:
	return maxi(1, int(ceil(float(_view_cache.size()) / float(PAGE_SIZE))))


func layout_rects() -> Dictionary:
	var metrics := _layout_metrics()
	_layout_scale = float(metrics["scale"])
	_layout_origin = metrics["origin"]
	var scale := _layout_scale
	var origin := _layout_origin
	var local := func(x: float, y: float, width: float, height: float) -> Rect2:
		return Rect2(origin + Vector2(x, y) * scale, Vector2(width, height) * scale)
	if _character_panel.main_tab != "equipment":
		var pages := {"preview_inner":local.call(18,54,240,156), "panel": local.call(0, 0, 936, 516), "close": local.call(886, 8, 38, 30)}
		_character_panel.extend_layout(self, pages)
		return pages
	var area := safe_area if safe_area.has_area() else Rect2(Vector2.ZERO, size if size.x>1 and size.y>1 else Vector2(960,540))
	if window.section == "bag":
		scale = minf(area.size.x / 930.0, area.size.y / 552.0)
	else:
		scale = minf(area.size.x * 0.435 / 444.0, area.size.y * 0.864 / 534.0)
	_layout_scale = scale
	_layout_origin = area.position + Vector2(area.size.x - 468 * scale, (area.size.y - 534 * scale) / 2)
	var result := window.layout(self, _layout_origin, scale)
	if not window.expanded and not salvage_mode and not split_mode:
		return result
	if salvage_mode:
		return result
	origin = _layout_origin
	local = func(x: float, y: float, width: float, height: float) -> Rect2:
		return Rect2(origin + Vector2(x - 492, y + 17) * scale, Vector2(width, height) * scale)
	result.merge({
		"card": local.call(504, 201, 420, 303),
		"detail_icon": local.call(514, 209, 46, 46),
		"equip": local.call(510.0, 454.0, 90.0, 40.0),
		"action_primary": local.call(510.0, 454.0, 90.0, 40.0),
		"action_enhance": local.call(606.0, 454.0, 54.0, 40.0),
		"action_lock": local.call(666.0, 454.0, 54.0, 40.0),
		"action_salvage": local.call(726.0, 454.0, 54.0, 40.0),
		"action_split": local.call(786.0, 454.0, 54.0, 40.0),
		"discard": local.call(846.0, 454.0, 72.0, 40.0),
		"action_discard": local.call(846.0, 454.0, 72.0, 40.0),
		"split_minus": local.call(510.0, 454.0, 44.0, 40.0),
		"split_value": local.call(558.0, 454.0, 70.0, 40.0),
		"split_plus": local.call(632.0, 454.0, 44.0, 40.0),
		"split_confirm": local.call(682.0, 454.0, 128.0, 40.0),
		"split_cancel": local.call(816.0, 454.0, 102.0, 40.0),
	}, true)
	return result


func _pt(x: float, y: float) -> Vector2:
	return _layout_origin + Vector2(x, y) * _layout_scale


func _fs(value: int) -> int:
	return maxi(8, int(round(float(value) * _layout_scale)))


# --- state helpers -----------------------------------------------------------

func _growth() -> Dictionary:
	var raw: Variant = self_state.get("growth", {})
	return raw if raw is Dictionary else {}


func _bag() -> Array:
	var raw: Variant = _growth().get("bag", [])
	return raw if raw is Array else []


# Owned items actually carried in the bag (equipped gear lives on its slot only).
func _bag_item_count() -> int:
	var count := 0
	for value: Variant in _bag():
		if value is Dictionary and not _is_equipped(String((value as Dictionary).get("id", ""))):
			count += 1
	return count


func _effective_capacity() -> int:
	var raw: Variant = _growth().get("bag_capacity", 0)
	var value := int(raw) if raw is int or raw is float else 0
	if value <= 0:
		value = catalog_capacity
	return clampi(value, 1, MAX_CAPACITY)


func _currencies() -> Dictionary:
	var raw: Variant = _growth().get("currencies", {})
	return raw if raw is Dictionary else {}


func _currency(id: String) -> int:
	var value: Variant = _currencies().get(id, 0)
	return int(value) if value is int or value is float else 0


func _equipment_map() -> Dictionary:
	var growth := _growth()
	var equipment: Dictionary = {}
	var raw: Variant = growth.get("equipment", {})
	if raw is Dictionary:
		for key: Variant in (raw as Dictionary).keys():
			var slot := String(key)
			var instance := String((raw as Dictionary).get(key, ""))
			if not instance.is_empty():
				equipment[slot] = instance
	if equipment.is_empty():
		var equipped := String(growth.get("equipped", ""))
		if not equipped.is_empty():
			equipment["weapon"] = equipped
	return equipment


func _entry_by_id(instance_id: String) -> Dictionary:
	if instance_id.is_empty():
		return {}
	for entry: Variant in _bag():
		if entry is Dictionary and String((entry as Dictionary).get("id", "")) == instance_id:
			return entry
	return {}


func _bag_index_of(instance_id: String) -> int:
	if instance_id.is_empty():
		return -1
	var bag := _bag()
	for index in bag.size():
		if bag[index] is Dictionary and String((bag[index] as Dictionary).get("id", "")) == instance_id:
			return index
	return -1


func _sync_selected_index() -> void:
	selected = _bag_index_of(selected_id) if not selected_id.is_empty() else -1


func _selected_entry() -> Dictionary:
	return _entry_by_id(selected_id)


func _item_def(entry: Dictionary) -> Dictionary:
	if entry.is_empty():
		return {}
	var definition: Variant = items.get(String(entry.get("item", "")), {})
	return definition if definition is Dictionary else {}


func _def_by_id(item_id: String) -> Dictionary:
	var definition: Variant = items.get(item_id, {})
	return definition if definition is Dictionary else {}


func _item_kind(def: Dictionary) -> String:
	return String(def.get("kind", "equipment"))


func _is_equipment(def: Dictionary) -> bool:
	return _item_kind(def) == "equipment"


func _entry_count(entry: Dictionary) -> int:
	var value: Variant = entry.get("count", 1)
	if value is int or value is float:
		return maxi(1, int(value))
	return 1


func _entry_enhance(entry: Dictionary) -> int:
	var value: Variant = entry.get("enhance", 0)
	if value is int or value is float:
		return maxi(0, int(value))
	return 0


func _entry_locked(entry: Dictionary) -> bool:
	return bool(entry.get("locked", false))


func _entry_new(entry: Dictionary) -> bool:
	return bool(entry.get("new", false))


func _equipped_entry(slot: String) -> Dictionary:
	var instance := String(_equipment_map().get(slot, ""))
	if instance.is_empty():
		return {}
	return _entry_by_id(instance)


func _equipped_slot_of(instance_id: String) -> String:
	if instance_id.is_empty():
		return ""
	var equipment := _equipment_map()
	for slot in categories:
		if String(equipment.get(slot, "")) == instance_id:
			return slot
	return ""


func _is_equipped(instance_id: String) -> bool:
	return not _equipped_slot_of(instance_id).is_empty()


func _default_slot_for(def: Dictionary) -> String:
	return _category_target_slot(String(def.get("slot", "")))


# Empty compatible slot first; otherwise the weakest equipped slot of the
# category so a swap always replaces the piece the new item beats.
func _category_target_slot(category: String) -> String:
	if category.is_empty():
		return ""
	var slots: Array[String] = []
	for slot in categories:
		if String(categories.get(slot, "")) == category:
			slots.append(slot)
	if slots.is_empty():
		return ""
	var empty_slot := ""
	var weakest_slot := ""
	var weakest_power := 0x7fffffff
	for slot in slots:
		var equipped := _equipped_entry(slot)
		if equipped.is_empty():
			if empty_slot.is_empty():
				empty_slot = slot
			continue
		var power := _entry_power(equipped)
		if power < weakest_power:
			weakest_power = power
			weakest_slot = slot
	return empty_slot if not empty_slot.is_empty() else weakest_slot


func _entry_power(entry: Dictionary) -> int:
	var totals := _entry_totals(entry)
	var power := 0
	for index in 3:
		power += totals[index] * int(UPGRADE_WEIGHTS[index])
	return power


# Automatic upgrade verdict for an unequipped bag entry. Empty when the item
# cannot be worn, has no stats, or is not stronger than the piece it replaces.
func _compute_upgrade_info(entry: Dictionary) -> Dictionary:
	if entry.is_empty():
		return {}
	var def := _item_def(entry)
	if not _is_equipment(def):
		return {}
	var instance := String(entry.get("id", ""))
	if instance.is_empty() or _is_equipped(instance):
		return {}
	var level_req := int(def.get("level_req", 1))
	if int(_growth().get("level", 1)) < level_req:
		return {}
	var target_slot := _target_slot_for(entry) if exchanges.has(entry.get("item", "")) else _default_slot_for(def)
	if target_slot.is_empty():
		return {}
	var old_entry := _equipped_entry(target_slot)
	var new_power := _entry_power(entry)
	var old_power := 0 if old_entry.is_empty() else _entry_power(old_entry)
	if new_power <= old_power or new_power <= 0:
		return {}
	var new_totals := _entry_totals(entry)
	var old_totals: Array[int] = [0, 0, 0]
	if not old_entry.is_empty():
		old_totals = _entry_totals(old_entry)
	var delta: Array[int] = [
		new_totals[0] - old_totals[0], new_totals[1] - old_totals[1],
		new_totals[2] - old_totals[2],
	]
	return {
		"instance_id": instance, "item_id": String(entry.get("item", "")),
		"def": def, "target_slot": target_slot, "old_entry": old_entry,
		"old_slot": _equipped_slot_of(String(old_entry.get("id", ""))),
		"delta": delta, "gain": new_power - old_power,
	}


func _rebuild_upgrade_map() -> void:
	_upgrade_map.clear()
	for value: Variant in _bag():
		if not value is Dictionary:
			continue
		var entry: Dictionary = value
		var info := _compute_upgrade_info(entry)
		if not info.is_empty():
			_upgrade_map[String(entry.get("id", ""))] = info


func _update_upgrade_tracking() -> void:
	var raw_growth: Variant = self_state.get("growth", {})
	if not raw_growth is Dictionary or (raw_growth as Dictionary).is_empty():
		reset_upgrade_tracking()
		return
	var current_ids: Dictionary = {}
	var new_ids: Array[String] = []
	var first := not _tracking_initialized
	for value: Variant in _bag():
		if not value is Dictionary:
			continue
		var entry: Dictionary = value
		var instance := String(entry.get("id", ""))
		if instance.is_empty():
			continue
		current_ids[instance] = true
		if _known_bag_ids.has(instance):
			continue
		# On the first snapshot only server-flagged new items are "just picked
		# up"; later snapshots treat any unseen instance as a fresh acquisition.
		if not first or _entry_new(entry):
			new_ids.append(instance)
	for instance in new_ids:
		if not _upgrade_map.has(instance) or _dismissed_upgrades.has(instance) \
				or _pending_upgrades.has(instance):
			continue
		if first:
			_pending_upgrades.append(instance)
		else:
			_pending_upgrades.push_front(instance)
	_known_bag_ids = current_ids
	_tracking_initialized = true
	for id_value: Variant in _dismissed_upgrades.keys():
		if not current_ids.has(String(id_value)):
			_dismissed_upgrades.erase(id_value)
	var kept: Array[String] = []
	for id in _pending_upgrades:
		if current_ids.has(id) and _upgrade_map.has(id) \
				and not _dismissed_upgrades.has(id) and not kept.has(id):
			kept.append(id)
	if first:
		kept.sort_custom(func(a: String, b: String) -> bool:
			return int((_upgrade_map.get(a, {}) as Dictionary).get("gain", 0)) \
				> int((_upgrade_map.get(b, {}) as Dictionary).get("gain", 0)))
	_pending_upgrades = kept


func reset_upgrade_tracking() -> void:
	_upgrade_map.clear()
	_known_bag_ids.clear()
	_pending_upgrades.clear()
	_dismissed_upgrades.clear()
	_tracking_initialized = false


func is_upgrade_entry(entry: Dictionary) -> bool:
	return _upgrade_map.has(String(entry.get("id", "")))


func active_upgrade_prompt() -> Dictionary:
	if not alive or not _tracking_initialized:
		return {}
	for id in _pending_upgrades:
		var info: Dictionary = _upgrade_map.get(id, {})
		if info.is_empty():
			continue
		var def: Dictionary = info.get("def", {})
		var target_slot := String(info.get("target_slot", ""))
		return {
			"id": id, "item_id": String(info.get("item_id", "")),
			"display_name": String(def.get("display_name", "")),
			"rarity": String(def.get("rarity", "common")),
			"slot": target_slot, "slot_label": _slot_label(target_slot),
			"delta": info.get("delta", [0, 0, 0]), "gain": int(info.get("gain", 0)),
			"old_entry": info.get("old_entry", {}),
		}
	return {}


func dismiss_active_upgrade() -> bool:
	var prompt := active_upgrade_prompt()
	if prompt.is_empty():
		return false
	var id := String(prompt.get("id", ""))
	_dismissed_upgrades[id] = true
	_pending_upgrades.erase(id)
	return true


func accept_active_upgrade() -> bool:
	var prompt := active_upgrade_prompt()
	if prompt.is_empty():
		return false
	var id := String(prompt.get("id", ""))
	var entry := _entry_by_id(id)
	var def := _item_def(entry)
	var target_slot := String(prompt.get("slot", ""))
	if entry.is_empty() or not _is_equipment(def) or target_slot.is_empty():
		return false
	if int(_growth().get("level", 1)) < int(def.get("level_req", 1)):
		return false
	sound_requested.emit("ready")
	equip_slot_requested.emit(id, target_slot)
	return true


func _target_slot_for(entry: Dictionary) -> String:
	var instance := String(entry.get("id", ""))
	var equipped_slot := _equipped_slot_of(instance)
	if not equipped_slot.is_empty():
		return equipped_slot
	var def := _item_def(entry)
	if not _is_equipment(def):
		return ""
	if exchanges.has(entry.get("item", "")):
		for key in categories:
			if _slot_compatible(entry, key):
				return String(key)
	if not selected_slot.is_empty() and String(categories.get(selected_slot, "")) == String(def.get("slot", "")):
		return selected_slot
	return _default_slot_for(def)


func _slot_compatible(entry: Dictionary, slot: String) -> bool:
	if slot.ends_with("_2") and exchanges.has(entry.get("item", "")):
		return false
	var def := _item_def(entry)
	return _is_equipment(def) and not slot.is_empty() and String(categories.get(slot, "")) == String(def.get("slot", ""))


func _slot_label(slot: String) -> String:
	return String(slot_labels.get(slot, SLOT_LABELS.get(slot, slot)))


func _category_label(category: String) -> String:
	for group in MOON.SPECIAL:
		if category == group[1]:
			return group[0]
	return String(CATEGORY_LABELS.get(category, category))


func _compute_state_signature() -> String:
	var parts: Array[String] = []
	var bag := _bag()
	for entry: Variant in bag:
		if not entry is Dictionary:
			continue
		var record: Dictionary = entry
		parts.append("%s:%s:%d:%s:%d:%s" % [
			String(record.get("id", "")), String(record.get("item", "")), _entry_count(record),
			"1" if _entry_locked(record) else "0", _entry_enhance(record),
			"1" if bool(record.get("perfect", false)) else "0",
		])
	parts.append("cap=%d" % capacity)
	var equipment := _equipment_map()
	var slots: Array[String] = []
	for slot in categories:
		if equipment.has(slot):
			slots.append("%s=%s" % [slot, String(equipment[slot])])
	parts.append("eq=" + ",".join(slots))
	var currencies := _currencies()
	var currency_parts: Array[String] = []
	for key: Variant in currencies.keys():
		currency_parts.append("%s=%d" % [String(key), int(currencies[key])])
	currency_parts.sort()
	parts.append("cur=" + ",".join(currency_parts))
	return "|".join(parts)


func _toast(text: String, tint := UI.PAPER) -> void:
	_toast_text = text
	_toast_tint = tint
	_toast_until_ms = Time.get_ticks_msec() + TOAST_MS
	queue_redraw()


func toast_clear() -> void:
	_toast_text = ""
	_toast_until_ms = 0


func _arm_confirm() -> void:
	_confirm_deadline_ms = Time.get_ticks_msec() + CONFIRM_MS


func _disarm_confirms() -> void:
	confirm_discard = false
	salvage_confirm_armed = false
	_confirm_deadline_ms = 0


# --- rules computation -------------------------------------------------------

func _rarity_rank(rarity: String) -> int:
	return int(RARITY_RANK.get(rarity, 0))


func _kind_rank(kind: String) -> int:
	return int(KIND_RANK.get(kind, 4))


func _slot_category_rank(category: String) -> int:
	var rank := 0
	for slot_def in slot_defs:
		if slot_def is Dictionary:
			if String((slot_def as Dictionary).get("category", "")) == category:
				return rank
			rank += 1
	for slot in categories:
		if String(categories.get(slot, "")) == category:
			return rank
		rank += 1
	return 99


func _enhance_gain(base: int) -> int:
	if base <= 0 or rules_enhance.is_empty():
		return 0
	var percent := int(rules_enhance.get("percent_per_level", 8))
	var min_gain := int(rules_enhance.get("min_gain", 1))
	var step := int(floor(float(base * percent) / 100.0 + 0.5))
	if step < min_gain:
		step = min_gain
	return step


func _enhanced_stats(def: Dictionary, enhance: int) -> Array[int]:
	var base := [
		int(def.get("attack_bonus", 0)), int(def.get("defense_bonus", 0)),
		int(def.get("max_hp_bonus", 0)),
	]
	var out: Array[int] = [base[0], base[1], base[2]]
	if enhance > 0:
		for index in 3:
			if base[index] > 0:
				out[index] = base[index] + _enhance_gain(base[index]) * enhance
	return out


func _entry_totals(entry: Dictionary) -> Array[int]:
	var def := _item_def(entry)
	var stats := _enhanced_stats(def, _entry_enhance(entry))
	var raw_affixes: Variant = entry.get("affixes", [])
	if raw_affixes is Array:
		for affix_value: Variant in raw_affixes:
			if not affix_value is Dictionary:
				continue
			var affix: Dictionary = affix_value
			var value := int(affix.get("value", 0))
			match String(affix.get("stat", "")):
				"attack":
					stats[0] += value
				"defense":
					stats[1] += value
				"max_hp":
					stats[2] += value
	return stats


func _enhance_cap(def: Dictionary) -> int:
	var caps: Variant = rules_enhance.get("cap_by_tier", [])
	if not caps is Array or (caps as Array).is_empty():
		return 0
	var tier := clampi(int(def.get("tier", 1)), 1, (caps as Array).size())
	return int((caps as Array)[tier - 1])


func _has_base_stats(def: Dictionary) -> bool:
	return int(def.get("attack_bonus", 0)) > 0 or int(def.get("defense_bonus", 0)) > 0 \
		or int(def.get("max_hp_bonus", 0)) > 0


func _enhance_cost(def: Dictionary, current_level: int) -> Dictionary:
	if rules_enhance.is_empty():
		return {}
	var costs: Variant = rules_enhance.get("costs", [])
	if not costs is Array or current_level < 0 or current_level >= (costs as Array).size():
		return {}
	var cost: Variant = (costs as Array)[current_level]
	return cost if cost is Dictionary else {}


func _available_material(item_id: String) -> int:
	var total := 0
	for entry: Variant in _bag():
		if entry is Dictionary and String((entry as Dictionary).get("item", "")) == item_id \
				and not _entry_locked(entry as Dictionary):
			total += _entry_count(entry as Dictionary)
	return total


func _can_pay_cost(cost: Dictionary) -> bool:
	if cost.is_empty():
		return false
	var gold := int(cost.get("gold", 0))
	if gold > 0 and _currency("gold") < gold:
		return false
	var raw_currencies: Variant = cost.get("currencies", {})
	if raw_currencies is Dictionary:
		for key: Variant in (raw_currencies as Dictionary).keys():
			if _currency(String(key)) < int((raw_currencies as Dictionary).get(key, 0)):
				return false
	var raw_items: Variant = cost.get("items", [])
	if raw_items is Array:
		for value: Variant in raw_items:
			if value is Dictionary:
				var needed := int((value as Dictionary).get("count", 0))
				if _available_material(String((value as Dictionary).get("item", ""))) < needed:
					return false
	return true


func _enhance_status(entry: Dictionary) -> Dictionary:
	var def := _item_def(entry)
	if not _is_equipment(def):
		return {"ok": false, "reason": "", "label": ""}
	if not _has_base_stats(def):
		return {"ok": false, "reason": "not_enhanceable", "label": "不可强化"}
	var level := _entry_enhance(entry)
	var cap := _enhance_cap(def)
	if cap <= 0:
		return {"ok": false, "reason": "enhance_cap", "label": "不可强化"}
	if level >= cap:
		return {"ok": false, "reason": "enhance_cap", "label": "已满级 +%d" % cap, "cap": cap}
	var cost := _enhance_cost(def, level)
	if cost.is_empty():
		return {"ok": false, "reason": "enhance_cap", "label": "不可强化"}
	if not _can_pay_cost(cost):
		if int(cost.get("gold", 0)) > 0 and _currency("gold") < int(cost.get("gold", 0)):
			return {"ok": false, "reason": "insufficient_gold", "label": "金币不足", "cost": cost}
		return {"ok": false, "reason": "insufficient_items", "label": "材料不足", "cost": cost}
	return {"ok": true, "reason": "", "label": "", "cost": cost, "cap": cap}


func _salvage_yield(def: Dictionary) -> Dictionary:
	var rarity := String(def.get("rarity", "common"))
	var rule: Variant = rules_salvage.get(rarity, {})
	var result := {"gold": 0, "currencies": {}, "items": {}}
	if not rule is Dictionary:
		return result
	var tier := maxi(1, int(def.get("tier", 1)))
	var gold := int((rule as Dictionary).get("gold", 0)) + int((rule as Dictionary).get("tier_gold", 0)) * (tier - 1)
	result["gold"] = maxi(0, gold)
	var currencies: Dictionary = {}
	var raw_currencies: Variant = (rule as Dictionary).get("currencies", {})
	if raw_currencies is Dictionary:
		for key: Variant in (raw_currencies as Dictionary).keys():
			currencies[String(key)] = int((raw_currencies as Dictionary).get(key, 0))
	result["currencies"] = currencies
	var yields: Dictionary = {}
	var raw_items: Variant = (rule as Dictionary).get("items", [])
	if raw_items is Array:
		for value: Variant in raw_items:
			if value is Dictionary:
				var item_id := String((value as Dictionary).get("item", ""))
				var count := int((value as Dictionary).get("count", 0)) + int((value as Dictionary).get("tier_count", 0)) * (tier - 1)
				if not item_id.is_empty() and count > 0:
					yields[item_id] = int(yields.get(item_id, 0)) + count
	result["items"] = yields
	return result


func _yield_parts(yields: Dictionary) -> Array[String]:
	var parts: Array[String] = []
	if int(yields.get("gold", 0)) > 0:
		parts.append("金币 +%d" % int(yields.get("gold", 0)))
	var currencies: Dictionary = yields.get("currencies", {})
	for key: Variant in currencies.keys():
		var amount := int(currencies[key])
		if amount > 0:
			parts.append("%s +%d" % [_currency_name(String(key)), amount])
	var raw_items: Dictionary = yields.get("items", {})
	for item_id: Variant in raw_items.keys():
		var amount := int(raw_items[item_id])
		if amount > 0:
			var def := _def_by_id(String(item_id))
			parts.append("%s ×%d" % [String(def.get("display_name", String(item_id))), amount])
	return parts


func _currency_name(id: String) -> String:
	for entry in rules_currencies:
		if entry is Dictionary and String((entry as Dictionary).get("id", "")) == id:
			return String((entry as Dictionary).get("display_name", id))
	if id == "gold":
		return "金币"
	if id == "moon_essence":
		return "月华"
	return id


func _set_equipped_count(set_id: String) -> int:
	if set_id.is_empty():
		return 0
	var seen: Dictionary = {}
	var equipment := _equipment_map()
	for slot in categories:
		var instance := String(equipment.get(slot, ""))
		if instance.is_empty():
			continue
		var equipped_entry := _entry_by_id(instance)
		var def := _item_def(equipped_entry)
		if String(def.get("set_id", "")) == set_id:
			seen[String(equipped_entry.get("item", ""))] = true
	return seen.size()


func _set_bonus_summary(set_id: String, count: int) -> String:
	var rule: Variant = rules_sets.get(set_id, {})
	if not rule is Dictionary:
		return ""
	var parts: Array[String] = []
	var raw_bonuses: Variant = (rule as Dictionary).get("bonuses", [])
	if raw_bonuses is Array:
		for bonus_value: Variant in raw_bonuses:
			if not bonus_value is Dictionary:
				continue
			var bonus: Dictionary = bonus_value
			var pieces := int(bonus.get("pieces", 0))
			if count < pieces:
				continue
			var stat_parts: Array[String] = []
			var raw_stats: Variant = bonus.get("bonuses", {})
			if raw_stats is Dictionary:
				for stat_key: Variant in (raw_stats as Dictionary).keys():
					var stat := String(stat_key)
					var amount := int((raw_stats as Dictionary)[stat_key])
					if amount != 0:
						stat_parts.append("%s+%d%s" % [
							String(STAT_LABELS.get(stat, stat)), amount, String(STAT_SUFFIX.get(stat, ""))])
			var effect := String(bonus.get("effect", ""))
			if not effect.is_empty():
				var effect_params: Variant = bonus.get("effect_params", {})
				var params: Dictionary = effect_params if effect_params is Dictionary else {}
				var template := String(SET_EFFECT_TEXT.get(effect, ""))
				if effect == "crit_pursuit":
					stat_parts.append("%.1f秒内%d次暴击，追击%d%%攻击" % [params.window_ticks / 20.0, params.crits, params.percent])
				elif effect == "night_retort":
					stat_parts.append("受击%d次反击%d%%并回复%d%%生命" % [params.hits, params.percent, params.heal_percent])
				elif effect == "tide_surge":
					stat_parts.append("返还%d%%月辉，%.1f秒内冷却恢复+%d%%" % [params.refund_percent, params.window_ticks / 20.0, params.haste_percent])
				elif not template.is_empty():
					var amount := 0
					if effect == "ember_echo":
						amount = int(params.get("moonlight_gain_percent", 0))
					elif effect == "moon_resonance":
						amount = int(params.get("refund_percent", 0))
					stat_parts.append(template % amount if template.contains("%d") else template)
				else:
					stat_parts.append(effect)
			if not stat_parts.is_empty():
				parts.append("%d件 %s" % [pieces, " ".join(stat_parts)])
	return " / ".join(parts)


func _projected_set_count(entry: Dictionary, target_slot: String) -> int:
	var def := _item_def(entry)
	var set_id := String(def.get("set_id", ""))
	if set_id.is_empty() or target_slot.is_empty():
		return 0
	var seen: Dictionary = {}
	var equipment := _equipment_map()
	for slot in categories:
		var piece_id := ""
		var slot_def: Dictionary = {}
		if slot == target_slot:
			piece_id = String(entry.get("item", ""))
			slot_def = def
		else:
			var instance := String(equipment.get(slot, ""))
			if instance.is_empty():
				continue
			var slot_entry := _entry_by_id(instance)
			piece_id = String(slot_entry.get("item", ""))
			slot_def = _item_def(slot_entry)
		if String(slot_def.get("set_id", "")) == set_id:
			seen[piece_id] = true
	return seen.size()


func _compare_info(entry: Dictionary, def: Dictionary) -> Dictionary:
	var info := {
		"equipped_slot": "", "old_entry": {}, "old_def": {}, "delta": [0, 0, 0],
		"target_slot": "", "level_ok": true, "level_req": 1, "set_id": String(def.get("set_id", "")),
		"set_before": 0, "set_after": 0, "set_rule": {},
	}
	if not _is_equipment(def):
		return info
	var equipped_slot := _equipped_slot_of(String(entry.get("id", "")))
	var target_slot := _target_slot_for(entry)
	info["equipped_slot"] = equipped_slot
	info["target_slot"] = target_slot
	var level := int(_growth().get("level", 1))
	var level_req := int(def.get("level_req", 1))
	info["level_req"] = level_req
	info["level_ok"] = level >= level_req
	if not equipped_slot.is_empty():
		info["old_entry"] = entry
		info["old_def"] = def
	else:
		var old_entry: Dictionary = {}
		if not target_slot.is_empty():
			old_entry = _equipped_entry(target_slot)
		info["old_entry"] = old_entry
		info["old_def"] = _item_def(old_entry)
	var selected_totals := _entry_totals(entry)
	var old_totals := [0, 0, 0]
	if not (info["old_entry"] as Dictionary).is_empty():
		old_totals = _entry_totals(info["old_entry"])
	var delta: Array[int] = [0, 0, 0]
	for index in 3:
		delta[index] = selected_totals[index] - int(old_totals[index])
	info["delta"] = delta
	var set_id := String(def.get("set_id", ""))
	if not set_id.is_empty():
		var rule: Variant = rules_sets.get(set_id, {})
		info["set_rule"] = rule if rule is Dictionary else {}
		info["set_before"] = _set_equipped_count(set_id)
		if equipped_slot.is_empty():
			info["set_after"] = _projected_set_count(entry, target_slot)
		else:
			info["set_after"] = int(info["set_before"])
	return info


# --- view / filtering / sorting ---------------------------------------------

func _level_range(key: String) -> Vector2i:
	match key:
		"low":
			return Vector2i(1, 5)
		"mid":
			return Vector2i(6, 14)
		"high":
			return Vector2i(15, 99)
		_:
			return Vector2i(0, 9999)


func _entry_passes_filters(entry: Dictionary) -> bool:
	var def := _item_def(entry)
	if def.is_empty():
		return false
	if _is_equipped(String(entry.get("id", ""))):
		return false
	var kind := _item_kind(def)
	if salvage_mode:
		if kind != "equipment":
			return false
	elif filter_kind != "all" and kind != filter_kind:
		return false
	if filter_quality != "all" and String(def.get("rarity", "common")) != filter_quality:
		return false
	if filter_slot != "all":
		if kind != "equipment" or String(def.get("slot", "")) != filter_slot:
			return false
	if filter_level != "all":
		if kind != "equipment":
			return false
		var level_req := int(def.get("level_req", 1))
		var bounds := _level_range(filter_level)
		if level_req < bounds.x or level_req > bounds.y:
			return false
	return true


func _sort_key_quality(a: Dictionary, b: Dictionary) -> int:
	var def_a := _item_def(a)
	var def_b := _item_def(b)
	var kind_a := _kind_rank(_item_kind(def_a))
	var kind_b := _kind_rank(_item_kind(def_b))
	if kind_a != kind_b:
		return -1 if kind_a < kind_b else 1
	var rarity_a := _rarity_rank(String(def_a.get("rarity", "common")))
	var rarity_b := _rarity_rank(String(def_b.get("rarity", "common")))
	if rarity_a != rarity_b:
		return -1 if rarity_a > rarity_b else 1
	if kind_a == 0:
		var tier_a := maxi(1, int(def_a.get("tier", 1)))
		var tier_b := maxi(1, int(def_b.get("tier", 1)))
		if tier_a != tier_b:
			return -1 if tier_a > tier_b else 1
		var slot_a := _slot_category_rank(String(def_a.get("slot", "")))
		var slot_b := _slot_category_rank(String(def_b.get("slot", "")))
		if slot_a != slot_b:
			return -1 if slot_a < slot_b else 1
		var enhance_a := _entry_enhance(a)
		var enhance_b := _entry_enhance(b)
		if enhance_a != enhance_b:
			return -1 if enhance_a > enhance_b else 1
	else:
		var count_a := _entry_count(a)
		var count_b := _entry_count(b)
		if count_a != count_b:
			return -1 if count_a > count_b else 1
	var item_a := String(a.get("item", ""))
	var item_b := String(b.get("item", ""))
	if item_a != item_b:
		return -1 if item_a < item_b else 1
	return 0


func _slot_sort_rank(def: Dictionary) -> int:
	if _item_kind(def) == "equipment":
		var index := SLOT_ORDER.find(String(def.get("slot", "")))
		return index if index >= 0 else 99
	return 100 + _kind_rank(_item_kind(def))


func _sort_views(list: Array[Dictionary]) -> void:
	var indexed: Array = []
	for index in list.size():
		indexed.append({"entry": list[index], "index": index, "def": _item_def(list[index])})
	match sort_key:
		"level":
			indexed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var la := int((a["def"] as Dictionary).get("level_req", 1))
				var lb := int((b["def"] as Dictionary).get("level_req", 1))
				if la != lb:
					return la > lb
				var order := _sort_key_quality(a["entry"], b["entry"])
				if order != 0:
					return order < 0
				return int(a["index"]) < int(b["index"]))
		"slot":
			indexed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var sa := _slot_sort_rank(a["def"] as Dictionary)
				var sb := _slot_sort_rank(b["def"] as Dictionary)
				if sa != sb:
					return sa < sb
				var order := _sort_key_quality(a["entry"], b["entry"])
				if order != 0:
					return order < 0
				return int(a["index"]) < int(b["index"]))
		"recent":
			indexed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var na := _entry_new(a["entry"])
				var nb := _entry_new(b["entry"])
				if na != nb:
					return na
				return int(a["index"]) > int(b["index"]))
		"name":
			indexed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var name_a := String((a["def"] as Dictionary).get("display_name", ""))
				var name_b := String((b["def"] as Dictionary).get("display_name", ""))
				if name_a != name_b:
					return name_a < name_b
				return _sort_key_quality(a["entry"], b["entry"]) < 0)
		_:
			indexed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var order := _sort_key_quality(a["entry"], b["entry"])
				if order != 0:
					return order < 0
				return int(a["index"]) < int(b["index"]))
	for index in indexed.size():
		list[index] = indexed[index]["entry"]


func _refresh_view() -> void:
	var list: Array[Dictionary] = []
	for entry: Variant in _bag():
		if not entry is Dictionary:
			continue
		var record: Dictionary = entry
		if _entry_passes_filters(record):
			list.append(record)
	_sort_views(list)
	_view_cache = list
	if salvage_mode:
		var visible_ids: Dictionary = {}
		for entry: Dictionary in _view_cache:
			var id := String(entry.get("id", ""))
			if salvage_selection.has(id) and _can_batch_select(entry):
				visible_ids[id] = true
		for id: Variant in salvage_selection.keys():
			if not visible_ids.has(String(id)):
				salvage_selection.erase(id)
				salvage_confirm_armed = false
	_rebuild_upgrade_map()
	var pages := _pager_count()
	if page >= pages:
		page = pages - 1
	if page < 0:
		page = 0


func _entry_at_cell(cell_index: int) -> Dictionary:
	var absolute := page * PAGE_SIZE + cell_index
	if absolute < 0 or absolute >= _view_cache.size():
		return {}
	return _view_cache[absolute]


func _cell_of_entry(instance_id: String) -> int:
	for index in _view_cache.size():
		if String(_view_cache[index].get("id", "")) == instance_id:
			var cell := index - page * PAGE_SIZE
			if cell >= 0 and cell < PAGE_SIZE:
				return cell
			return -1
	return -1


func _reveal_instance(instance_id: String) -> void:
	for index in _view_cache.size():
		if String(_view_cache[index].get("id", "")) == instance_id:
			page = int(index / float(PAGE_SIZE))
			return


func _ensure_selected_visible() -> void:
	if not selected_id.is_empty():
		var visible := false
		for value: Variant in _view_cache:
			if value is Dictionary and String((value as Dictionary).get("id", "")) == selected_id:
				visible = true
				break
		if not visible:
			selected_id = ""
			_sync_selected_index()
			confirm_discard = false
			split_mode = false
			_confirm_deadline_ms = 0
	if selected_id.is_empty():
		page = clampi(page, 0, _pager_count() - 1)
		return
	_reveal_instance(selected_id)
	page = clampi(page, 0, _pager_count() - 1)


# --- action capability -------------------------------------------------------

func can_equip() -> bool:
	var entry := _selected_entry()
	var def := _item_def(entry)
	if not alive or entry.is_empty() or not _is_equipment(def):
		return false
	if _is_equipped(String(entry.get("id", ""))):
		return false
	if int(_growth().get("level", 1)) < int(def.get("level_req", 1)):
		return false
	if not selected_slot.is_empty() and not _slot_compatible(entry, selected_slot):
		return false
	return true


func _can_discard_selected() -> bool:
	var entry := _selected_entry()
	var def := _item_def(entry)
	if not alive or entry.is_empty() or def.is_empty():
		return false
	if _entry_locked(entry):
		return false
	if _is_equipped(String(entry.get("id", ""))):
		return false
	if bool(def.get("starter", false)):
		return false
	return true


func _can_use_selected() -> bool:
	var entry := _selected_entry()
	var def := _item_def(entry)
	if not alive or entry.is_empty() or def.is_empty():
		return false
	var kind := _item_kind(def)
	if kind != "consumable" and kind != "special":
		return false
	if _entry_locked(entry):
		return false
	var use: Variant = def.get("use", {})
	if not use is Dictionary:
		return false
	if (int((use as Dictionary).get("heal_hp", 0)) > 0 or int((use as Dictionary).get("heal_pct", 0)) > 0) \
			and int(_growth().get("max_hp", self_state.get("max_hp", 0))) > 0:
		var max_hp := int(_growth().get("max_hp", self_state.get("max_hp", 0)))
		var hp := int(self_state.get("hp", max_hp))
		if hp >= max_hp:
			return false
	return true


func _primary_action() -> String:
	var entry := _selected_entry()
	var def := _item_def(entry)
	if entry.is_empty() or def.is_empty():
		return "disabled"
	if not alive:
		return "disabled"
	if _is_equipped(String(entry.get("id", ""))):
		return "unequip"
	var kind := _item_kind(def)
	if kind == "equipment":
		return "equip" if can_equip() else "disabled"
	if kind == "consumable" or kind == "special":
		return "use" if _can_use_selected() else "disabled"
	return "disabled"


func _can_split_selected() -> bool:
	var entry := _selected_entry()
	var def := _item_def(entry)
	if not alive or entry.is_empty() or def.is_empty():
		return false
	if _is_equipment(def) or _entry_locked(entry):
		return false
	return _entry_count(entry) > 1


func _stack_max(def: Dictionary) -> int:
	var value: Variant = def.get("stack_max", 1)
	var stack_max := int(value) if value is int or value is float else 1
	return maxi(1, stack_max)


func _can_single_salvage(entry: Dictionary) -> bool:
	var def := _item_def(entry)
	if not alive or entry.is_empty() or not _is_equipment(def):
		return false
	if bool(def.get("starter", false)) or _is_equipped(String(entry.get("id", ""))) or _entry_locked(entry):
		return false
	return not rules_salvage.is_empty()


func _salvage_block_reason(entry: Dictionary) -> String:
	var def := _item_def(entry)
	if entry.is_empty():
		return "未选中物品"
	if not _is_equipment(def):
		return "仅装备可回收"
	if bool(def.get("starter", false)):
		return "初始装备无法回收"
	if _is_equipped(String(entry.get("id", ""))):
		return "已穿戴 · 请先卸下"
	if _entry_locked(entry):
		return "物品已锁定"
	if rules_salvage.is_empty():
		return "当前区域不支持回收"
	return ""


func _can_batch_select(entry: Dictionary) -> bool:
	return _can_single_salvage(entry)


func _expand_cost() -> Dictionary:
	if rules_bag_expand.is_empty():
		return {}
	var step := int(rules_bag_expand.get("step", 0))
	if step <= 0:
		return {}
	var costs: Variant = rules_bag_expand.get("costs", [])
	if not costs is Array:
		return {}
	var index := int((capacity - catalog_capacity) / step)
	if index < 0 or index >= (costs as Array).size():
		return {}
	var cost: Variant = (costs as Array)[index]
	return cost if cost is Dictionary else {}


func _salvage_protected_counts() -> Dictionary:
	var counts := {"locked": 0, "equipped": 0, "starter": 0}
	for entry: Variant in _bag():
		if not entry is Dictionary:
			continue
		var record: Dictionary = entry
		var def := _item_def(record)
		if not _is_equipment(def):
			continue
		if bool(def.get("starter", false)):
			counts["starter"] = int(counts["starter"]) + 1
		elif _is_equipped(String(record.get("id", ""))):
			counts["equipped"] = int(counts["equipped"]) + 1
		elif _entry_locked(record):
			counts["locked"] = int(counts["locked"]) + 1
	return counts


func _salvage_preview(entries: Dictionary) -> Dictionary:
	var total := {"gold": 0, "currencies": {}, "items": {}, "count": 0}
	for id: Variant in salvage_selection.keys():
		if not bool(salvage_selection[id]):
			continue
		var one := _salvage_yield(_item_def(entries[id]))
		total["count"] = int(total["count"]) + 1
		total["gold"] = int(total["gold"]) + int(one.get("gold", 0))
		var currencies: Dictionary = total["currencies"]
		var one_currencies: Dictionary = one.get("currencies", {})
		for key: Variant in one_currencies.keys():
			currencies[key] = int(currencies.get(key, 0)) + int(one_currencies[key])
		var yields: Dictionary = total["items"]
		var one_items: Dictionary = one.get("items", {})
		for key: Variant in one_items.keys():
			yields[key] = int(yields.get(key, 0)) + int(one_items[key])
	return total


# --- interaction -------------------------------------------------------------

func _select_instance(instance_id: String) -> void:
	if instance_id == selected_id:
		return
	toast_clear()
	confirm_discard = false
	split_mode = false
	_confirm_deadline_ms = 0
	selected_id = instance_id
	_sync_selected_index()
	_pulse_until_ms = Time.get_ticks_msec() + 260
	var entry := _selected_entry()
	if not entry.is_empty():
		var def := _item_def(entry)
		var slot := String(def.get("slot", ""))
		if not selected_slot.is_empty() and (not _is_equipment(def) or String(categories.get(selected_slot, "")) != slot):
			selected_slot = ""
		if _entry_new(entry) and not _seen_sent.has(instance_id):
			_seen_sent[instance_id] = true
			seen_requested.emit(instance_id)


func _select_bag_index(index: int) -> void:
	if index < 0 or index >= PAGE_SIZE:
		return
	var entry := _entry_at_cell(index)
	if entry.is_empty():
		sound_requested.emit("cancel")
		return
	_select_instance(String(entry.get("id", "")))


func _toggle_salvage_cell(entry: Dictionary) -> void:
	var instance := String(entry.get("id", ""))
	if salvage_selection.has(instance):
		salvage_selection.erase(instance)
		salvage_confirm_armed = false
		sound_requested.emit("tap")
		return
	if not _is_equipment(_item_def(entry)):
		sound_requested.emit("cancel")
		_toast("仅装备可回收", UI.WARN)
		return
	if not _can_batch_select(entry):
		sound_requested.emit("cancel")
		_toast(_salvage_block_reason(entry), UI.WARN)
		return
	salvage_selection[instance] = true
	salvage_confirm_armed = false
	sound_requested.emit("tap")


func _salvage_warnings(entry: Dictionary) -> String:
	var tags: Array[String] = []
	if entry.get("perfect", false):
		tags.append("极品")
	if _entry_enhance(entry) > 0:
		tags.append("+%d" % _entry_enhance(entry))
	if is_upgrade_entry(entry):
		tags.append("可提升")
	if _item_def(entry).get("rarity") == "epic":
		tags.append("史诗")
	return " ".join(tags)


func _salvage_select_filtered(ordinary_only := false) -> void:
	review_page = 0
	if ordinary_only:
		salvage_selection.clear()
		salvage_confirm_armed = false
	toast_clear()
	var matching: Array[Dictionary] = []
	for entry: Dictionary in _view_cache:
		if ordinary_only and (_item_def(entry).get("rarity") != "common" or not _salvage_warnings(entry).is_empty()):
			continue
		if _can_batch_select(entry):
			matching.append(entry)
	if matching.is_empty():
		sound_requested.emit("cancel")
		_toast("没有符合条件的可回收装备", UI.WARN)
		return
	for entry in matching:
		salvage_selection[String(entry.get("id", ""))] = true
	salvage_confirm_armed = false
	sound_requested.emit("tap")


func _salvage_clear_selection() -> void:
	toast_clear()
	salvage_selection.clear()
	salvage_confirm_armed = false
	sound_requested.emit("tap")


func _handle_primary() -> void:
	var entry := _selected_entry()
	if entry.is_empty():
		sound_requested.emit("cancel")
		return
	var instance := String(entry.get("id", ""))
	var def := _item_def(entry)
	if not alive:
		sound_requested.emit("cancel")
		_toast("无法操作", UI.MUTED)
		return
	var equipped_slot := _equipped_slot_of(instance)
	if not equipped_slot.is_empty():
		sound_requested.emit("tap")
		unequip_requested.emit(instance, equipped_slot)
		return
	var kind := _item_kind(def)
	if kind == "equipment":
		if can_equip():
			sound_requested.emit("ready")
			if not selected_slot.is_empty():
				equip_slot_requested.emit(instance, selected_slot)
			else:
				equip_requested.emit(instance)
		else:
			sound_requested.emit("cancel")
			var level_req := int(def.get("level_req", 1))
			if int(_growth().get("level", 1)) < level_req:
				_toast("等级不足 · 需 Lv.%d" % level_req, UI.WARN)
			elif not selected_slot.is_empty():
				_toast("目标槽位不匹配", UI.WARN)
			else:
				_toast("暂不可穿戴", UI.WARN)
		return
	if kind == "consumable" or kind == "special":
		if _can_use_selected():
			sound_requested.emit("use")
			use_requested.emit(instance)
		else:
			sound_requested.emit("cancel")
			if _entry_locked(entry):
				_toast("物品已锁定", UI.WARN)
			elif not alive:
				_toast("无法操作", UI.MUTED)
			else:
				_toast("生命已满" if _use_has_heal(def) else "无法使用", UI.WARN)
		return
	sound_requested.emit("cancel")
	_toast("材料无法直接使用", UI.MUTED)


func _use_has_heal(def: Dictionary) -> bool:
	var use: Variant = def.get("use", {})
	return use is Dictionary and (int((use as Dictionary).get("heal_hp", 0)) > 0 or int((use as Dictionary).get("heal_pct", 0)) > 0)


func _handle_enhance() -> void:
	var entry := _selected_entry()
	if entry.is_empty():
		sound_requested.emit("cancel")
		return
	var status := _enhance_status(entry)
	if not bool(status.get("ok", false)):
		sound_requested.emit("cancel")
		_toast(String(status.get("label", "不可强化")), UI.WARN)
		return
	sound_requested.emit("enhance")
	enhance_requested.emit(String(entry.get("id", "")))


func _handle_lock() -> void:
	var entry := _selected_entry()
	if entry.is_empty():
		sound_requested.emit("cancel")
		return
	var next_locked := not _entry_locked(entry)
	sound_requested.emit("lock")
	lock_requested.emit(String(entry.get("id", "")), next_locked)
	_toast("已锁定" if next_locked else "已解锁", UI.GOLD if next_locked else UI.ASH)


func _handle_salvage() -> void:
	var entry := _selected_entry()
	if not alive or rules_salvage.is_empty():
		sound_requested.emit("cancel")
		_toast(_salvage_block_reason(entry), UI.WARN)
		return
	_open_salvage_box(String(entry.get("id", "")) if not entry.is_empty() else "")


func _open_salvage_box(instance_id := "") -> void:
	bag_context = {"kind": filter_kind, "quality": filter_quality, "slot": filter_slot,
		"level": filter_level, "sort": sort_key, "page": page, "expanded": window.expanded}
	review_page = 0
	window.reset("bag")
	salvage_mode = true
	salvage_rules_open = false
	auto_salvage_draft.clear()
	filter_kind = "equipment"
	filter_quality = "all"
	filter_slot = "all"
	filter_level = "all"
	sort_key = "quality"
	page = 0
	salvage_selection.clear()
	salvage_confirm_armed = false
	_disarm_confirms()
	split_mode = false
	toast_clear()
	_refresh_view()
	if not instance_id.is_empty():
		var entry := _entry_by_id(instance_id)
		if not entry.is_empty() and _can_batch_select(entry):
			salvage_selection[instance_id] = true
			_reveal_instance(instance_id)
	sound_requested.emit("tap")
	queue_redraw()


func _restore_bag_context() -> void:
	if bag_context.is_empty():
		return
	filter_kind = bag_context.kind
	filter_quality = bag_context.quality
	filter_slot = bag_context.slot
	filter_level = bag_context.level
	sort_key = bag_context.sort
	page = bag_context.page
	window.expanded = bag_context.expanded
	bag_context.clear()


func _close_salvage_box() -> void:
	salvage_mode = false
	salvage_rules_open = false
	auto_salvage_draft.clear()
	salvage_selection.clear()
	salvage_confirm_armed = false
	_restore_bag_context()
	_disarm_confirms()
	toast_clear()
	_refresh_view()
	_ensure_selected_visible()
	sound_requested.emit("cancel")
	queue_redraw()


func _begin_auto_salvage_edit() -> void:
	salvage_rules_open = true
	auto_salvage_draft = auto_salvage_rules.duplicate(true)
	salvage_confirm_armed = false
	toast_clear()
	sound_requested.emit("tap")


func _cancel_auto_salvage_edit() -> void:
	salvage_rules_open = false
	auto_salvage_draft.clear()
	toast_clear()
	sound_requested.emit("cancel")


func _draft_values(key: String) -> Array:
	var values: Variant = auto_salvage_draft.get(key, [])
	return values if values is Array else []


func _draft_has(key: String, value: String) -> bool:
	return _draft_values(key).has(value)


func _toggle_draft_value(key: String, value: String) -> void:
	var values := _draft_values(key).duplicate()
	if values.has(value):
		values.erase(value)
	else:
		values.append(value)
	auto_salvage_draft[key] = values
	salvage_confirm_armed = false
	sound_requested.emit("tap")


func _save_auto_salvage_edit() -> void:
	var enabled := bool(auto_salvage_draft.get("enabled", false))
	var rarities := _draft_values("rarities")
	var slots := _draft_values("slots")
	if enabled and (rarities.is_empty() or slots.is_empty()):
		sound_requested.emit("cancel")
		_toast("请至少选择一种品质和一个装备类型", UI.WARN)
		return
	var cleaned_rarities: Array = []
	for pair: Array in AUTO_RARITIES:
		if rarities.has(String(pair[0])):
			cleaned_rarities.append(String(pair[0]))
	var cleaned_slots: Array = []
	for pair: Array in AUTO_SLOTS:
		if slots.has(String(pair[0])):
			cleaned_slots.append(String(pair[0]))
	auto_salvage_rules = {
		"enabled": enabled, "rarities": cleaned_rarities, "slots": cleaned_slots,
	}
	salvage_rules_open = false
	auto_salvage_draft.clear()
	sound_requested.emit("ready")
	auto_salvage_requested.emit(enabled, cleaned_rarities.duplicate(), cleaned_slots.duplicate())
	_toast("自动回收规则已保存" if enabled else "自动回收已关闭", UI.GOLD if enabled else UI.ASH)


func _cycle_salvage_filter(key: String) -> void:
	var options: Array = []
	var current := ""
	match key:
		"slot":
			options = SLOT_FILTERS
			current = filter_slot
		"quality":
			options = QUALITY_FILTERS
			current = filter_quality
		"level":
			options = LEVEL_FILTERS
			current = filter_level
		_:
			return
	var index := 0
	for i in options.size():
		if String(options[i][0]) == current:
			index = i
			break
	var next := String(options[(index + 1) % options.size()][0])
	match key:
		"slot":
			filter_slot = next
		"quality":
			filter_quality = next
		"level":
			filter_level = next
	page = 0
	salvage_confirm_armed = false
	_refresh_view()
	sound_requested.emit("tap")


func _handle_salvage_tap(point: Vector2, rects: Dictionary) -> bool:
	if not visible or not salvage_mode:
		return false
	if not (rects["panel"] as Rect2).has_point(point):
		return true
	if salvage_rules_open:
		if (rects["rules_cancel"] as Rect2).has_point(point):
			_cancel_auto_salvage_edit()
			queue_redraw()
			return true
		if (rects["rules_save"] as Rect2).has_point(point):
			_save_auto_salvage_edit()
			queue_redraw()
			return true
		if (rects["rules_toggle"] as Rect2).has_point(point):
			auto_salvage_draft["enabled"] = not bool(auto_salvage_draft.get("enabled", false))
			sound_requested.emit("tap")
			queue_redraw()
			return true
		var rarity_rects: Array = rects.get("auto_rarity_chips", [])
		for index in mini(rarity_rects.size(), AUTO_RARITIES.size()):
			if (rarity_rects[index] as Rect2).has_point(point):
				_toggle_draft_value("rarities", String(AUTO_RARITIES[index][0]))
				queue_redraw()
				return true
		var slot_rects: Array = rects.get("auto_slot_chips", [])
		for index in mini(slot_rects.size(), AUTO_SLOTS.size()):
			if (slot_rects[index] as Rect2).has_point(point):
				_toggle_draft_value("slots", String(AUTO_SLOTS[index][0]))
				queue_redraw()
				return true
		return true
	if (rects["salvage_toggle"] as Rect2).has_point(point):
		_close_salvage_box()
		return true
	if (rects["salvage_type"] as Rect2).has_point(point):
		_cycle_salvage_filter("slot")
		queue_redraw()
		return true
	if (rects["salvage_quality"] as Rect2).has_point(point):
		_cycle_salvage_filter("quality")
		queue_redraw()
		return true
	if (rects["salvage_level"] as Rect2).has_point(point):
		_cycle_salvage_filter("level")
		queue_redraw()
		return true
	if (rects["salvage_sort"] as Rect2).has_point(point):
		var sort_index := 0
		for i in SORT_OPTIONS.size():
			if String(SORT_OPTIONS[i][0]) == sort_key:
				sort_index = i
				break
		sort_key = String(SORT_OPTIONS[(sort_index + 1) % SORT_OPTIONS.size()][0])
		page = 0
		salvage_confirm_armed = false
		_refresh_view()
		sound_requested.emit("tap")
		queue_redraw()
		return true
	if (rects["salvage_prev"] as Rect2).has_point(point):
		if page > 0:
			page -= 1
			salvage_confirm_armed = false
			sound_requested.emit("tap")
		else:
			sound_requested.emit("cancel")
		queue_redraw()
		return true
	if (rects["salvage_next"] as Rect2).has_point(point):
		if page + 1 < _pager_count():
			page += 1
			salvage_confirm_armed = false
			sound_requested.emit("tap")
		else:
			sound_requested.emit("cancel")
		queue_redraw()
		return true
	var rows: Array = rects.review_rows
	if rects.review_prev.has_point(point) or rects.review_next.has_point(point):
		review_page = clampi(review_page + (1 if rects.review_next.has_point(point) else -1),
			0, maxi(0, ceili(float(salvage_selection.size()) / rows.size()) - 1))
		salvage_confirm_armed = false
		queue_redraw()
		return true
	for i in rows.size():
		if rows[i].has_point(point):
			var index := review_page * rows.size() + i
			if index < salvage_selection.size():
				_toggle_salvage_cell(_entry_by_id(salvage_selection.keys()[index]))
				queue_redraw()
			return true
	if rects.salvage_safe.has_point(point):
		_salvage_select_filtered(true)
		queue_redraw()
		return true
	if (rects["salvage_all"] as Rect2).has_point(point):
		_salvage_select_filtered()
		queue_redraw()
		return true
	if (rects["salvage_clear"] as Rect2).has_point(point):
		_salvage_clear_selection()
		queue_redraw()
		return true
	if (rects["salvage_auto"] as Rect2).has_point(point):
		_begin_auto_salvage_edit()
		queue_redraw()
		return true
	if (rects["salvage_confirm"] as Rect2).has_point(point):
		_handle_batch_confirm()
		queue_redraw()
		return true
	var slots: Array = rects["slots"]
	for index in slots.size():
		if (slots[index] as Rect2).has_point(point):
			var entry := _entry_at_cell(index)
			if not entry.is_empty():
				_toggle_salvage_cell(entry)
			else:
				sound_requested.emit("cancel")
			queue_redraw()
			return true
	return true


func _handle_split() -> void:
	var entry := _selected_entry()
	if entry.is_empty() or not _can_split_selected():
		sound_requested.emit("cancel")
		var def := _item_def(entry)
		if not entry.is_empty() and _entry_locked(entry):
			_toast("物品已锁定", UI.WARN)
		elif not entry.is_empty() and _is_equipment(def):
			_toast("装备无法拆分", UI.MUTED)
		elif not entry.is_empty():
			_toast("数量不足，无法拆分", UI.MUTED)
		return
	confirm_discard = false
	split_mode = true
	var total := _entry_count(entry)
	split_count = clampi(int(total / 2), 1, total - 1)
	sound_requested.emit("tap")


func _split_adjust(delta: int) -> void:
	var entry := _selected_entry()
	if entry.is_empty():
		return
	var total := _entry_count(entry)
	var next := clampi(split_count + delta, 1, maxi(1, total - 1))
	if next != split_count:
		split_count = next
		sound_requested.emit("tap")
	else:
		sound_requested.emit("cancel")


func _handle_split_confirm() -> void:
	var entry := _selected_entry()
	if entry.is_empty() or not _can_split_selected() or split_count < 1 or split_count >= _entry_count(entry):
		split_mode = false
		sound_requested.emit("cancel")
		return
	split_mode = false
	sound_requested.emit("split")
	split_requested.emit(String(entry.get("id", "")), split_count)


func _handle_discard() -> void:
	var entry := _selected_entry()
	if not _can_discard_selected():
		confirm_discard = false
		sound_requested.emit("cancel")
		var def := _item_def(entry)
		if bool(def.get("starter", false)):
			_toast("初始装备无法丢弃", UI.WARN)
		elif _entry_locked(entry):
			_toast("物品已锁定", UI.WARN)
		elif _is_equipped(String(entry.get("id", ""))):
			_toast("已穿戴 · 请先卸下", UI.WARN)
		return
	if not confirm_discard:
		confirm_discard = true
		split_mode = false
		_arm_confirm()
		_toast("再次点击确认丢弃（3秒内有效）", UI.WARN)
		sound_requested.emit("tap")
		return
	confirm_discard = false
	_confirm_deadline_ms = 0
	sound_requested.emit("tap")
	discard_requested.emit(String(entry.get("id", "")), 0)


func _handle_expand() -> void:
	if not alive:
		sound_requested.emit("cancel")
		return
	var expand_max := int(rules_bag_expand.get("max_capacity", catalog_capacity))
	if capacity >= expand_max:
		sound_requested.emit("cancel")
		_toast("行囊已达最大容量", UI.MUTED)
		return
	var cost := _expand_cost()
	if cost.is_empty():
		sound_requested.emit("cancel")
		return
	if not _can_pay_cost(cost):
		sound_requested.emit("cancel")
		_toast("金币不足", UI.WARN)
		return
	sound_requested.emit("ready")
	expand_requested.emit()


func _handle_sort_all() -> void:
	if not alive:
		sound_requested.emit("cancel")
		return
	_disarm_confirms()
	split_mode = false
	sound_requested.emit("tap")
	sort_requested.emit()
	_toast("已整理行囊", UI.GOLD)


func _handle_batch_confirm() -> void:
	if salvage_selection.is_empty():
		sound_requested.emit("cancel")
		_toast("请先选择要回收的装备", UI.WARN)
		return
	if not salvage_confirm_armed or Time.get_ticks_msec() >= _confirm_deadline_ms:
		salvage_confirm_armed = true
		_arm_confirm()
		toast_clear()
		sound_requested.emit("tap")
		return
	salvage_confirm_armed = false
	_confirm_deadline_ms = 0
	var ids: Array[String] = []
	var include_perfect := false
	for key: Variant in salvage_selection.keys():
		if bool(salvage_selection[key]):
			ids.append(String(key))
			if bool(_entry_by_id(String(key)).get("perfect", false)):
				include_perfect = true
	ids.sort()
	_salvage_pending = ids.duplicate()
	sound_requested.emit("salvage")
	salvage_requested.emit(ids, include_perfect)
	_pulse_until_ms = Time.get_ticks_msec() + 450


func handle_tap(point: Vector2) -> bool:
	if not visible:
		return false
	var rects := layout_rects()
	if _character_panel.main_tab == "equipment" and window.tap(self, point, rects):
		queue_redraw()
		return true
	if (rects["close"] as Rect2).has_point(point):
		close_panel()
		return true
	if _character_panel.main_tab != "equipment" and _character_panel.handle_tap(self, point, rects):
		if _character_panel.main_tab == "equipment":
			window.reset("basic")
			_layout_preview()
			_sync_preview(true)
		queue_redraw()
		return true
	if _character_panel != null and _character_panel.main_tab != "equipment":
		return true
	if (rects["expand"] as Rect2).has_point(point):
		_handle_expand()
		queue_redraw()
		return true
	var tabs: Array = rects["tabs"]
	for index in tabs.size():
		if (tabs[index] as Rect2).has_point(point):
			var next_kind := String(KIND_TABS[index][0])
			if next_kind != filter_kind:
				filter_kind = next_kind
				page = 0
				_refresh_view()
				_ensure_selected_visible()
				_disarm_confirms()
				sound_requested.emit("tap")
			else:
				sound_requested.emit("tap")
			queue_redraw()
			return true
	if (rects["salvage_toggle"] as Rect2).has_point(point):
		_open_salvage_box()
		return true
	var quality_chips: Array = rects["quality_chips"]
	for index in quality_chips.size():
		if (quality_chips[index] as Rect2).has_point(point):
			var next_quality := String(QUALITY_FILTERS[index][0])
			if next_quality != filter_quality:
				filter_quality = next_quality
				page = 0
				_refresh_view()
				_ensure_selected_visible()
				_disarm_confirms()
			sound_requested.emit("tap")
			queue_redraw()
			return true
	if (rects["slot_filter"] as Rect2).has_point(point):
		var index := 0
		for i in SLOT_FILTERS.size():
			if String(SLOT_FILTERS[i][0]) == filter_slot:
				index = i
		filter_slot = String(SLOT_FILTERS[(index + 1) % SLOT_FILTERS.size()][0])
		page = 0
		_refresh_view()
		_ensure_selected_visible()
		_disarm_confirms()
		sound_requested.emit("tap")
		queue_redraw()
		return true
	if (rects["level_filter"] as Rect2).has_point(point):
		var index := 0
		for i in LEVEL_FILTERS.size():
			if String(LEVEL_FILTERS[i][0]) == filter_level:
				index = i
		filter_level = String(LEVEL_FILTERS[(index + 1) % LEVEL_FILTERS.size()][0])
		page = 0
		_refresh_view()
		_ensure_selected_visible()
		_disarm_confirms()
		sound_requested.emit("tap")
		queue_redraw()
		return true
	if (rects["sort_button"] as Rect2).has_point(point):
		var index := 0
		for i in SORT_OPTIONS.size():
			if String(SORT_OPTIONS[i][0]) == sort_key:
				index = i
		sort_key = String(SORT_OPTIONS[(index + 1) % SORT_OPTIONS.size()][0])
		page = 0
		_refresh_view()
		_ensure_selected_visible()
		sound_requested.emit("tap")
		queue_redraw()
		return true
	if (rects["pager_prev"] as Rect2).has_point(point):
		if page > 0:
			page -= 1
			_select_instance(String(_entry_at_cell(0).get("id","")))
			_disarm_confirms()
			sound_requested.emit("tap")
			queue_redraw()
		else:
			sound_requested.emit("cancel")
		return true
	if (rects["pager_next"] as Rect2).has_point(point):
		if page + 1 < _pager_count():
			page += 1
			_select_instance(String(_entry_at_cell(0).get("id","")))
			_disarm_confirms()
			sound_requested.emit("tap")
			queue_redraw()
		else:
			sound_requested.emit("cancel")
		return true
	if (rects["sort_all"] as Rect2).has_point(point):
		_handle_sort_all()
		queue_redraw()
		return true
	var card: Rect2 = rects["card"]
	if card.has_point(point):
		if split_mode:
			if (rects["split_minus"] as Rect2).has_point(point):
				_split_adjust(-1)
				queue_redraw()
				return true
			if (rects["split_plus"] as Rect2).has_point(point):
				_split_adjust(1)
				queue_redraw()
				return true
			if (rects["split_confirm"] as Rect2).has_point(point):
				_handle_split_confirm()
				queue_redraw()
				return true
			if (rects["split_cancel"] as Rect2).has_point(point):
				split_mode = false
				sound_requested.emit("cancel")
				queue_redraw()
				return true
		else:
			if (rects["action_primary"] as Rect2).has_point(point):
				_handle_primary()
				queue_redraw()
				return true
			if (rects["action_enhance"] as Rect2).has_point(point):
				_handle_enhance()
				queue_redraw()
				return true
			if (rects["action_lock"] as Rect2).has_point(point):
				_handle_lock()
				queue_redraw()
				return true
			if (rects["action_salvage"] as Rect2).has_point(point):
				_handle_salvage()
				queue_redraw()
				return true
			if (rects["action_split"] as Rect2).has_point(point):
				_handle_split()
				queue_redraw()
				return true
			if (rects["action_discard"] as Rect2).has_point(point):
				_handle_discard()
				queue_redraw()
				return true
		return true
	var slots: Array = rects["slots"]
	for index in slots.size():
		if (slots[index] as Rect2).has_point(point):
			var entry := _entry_at_cell(index)
			if entry.is_empty():
				sound_requested.emit("cancel")
				return true
			_select_bag_index(index)
			sound_requested.emit("tap")
			_sync_preview(true)
			queue_redraw()
			return true
	return true


# --- 3D exterior preview -----------------------------------------------------

func _preview_asset() -> String:
	var body := "male"
	var growth := _growth()
	if growth.get("body") is String:
		body = String(growth.get("body"))
	if body == "female" and entries.has("asset.waywatcher_female"):
		return "asset.waywatcher_female"
	return "asset.waywatcher"


func _ensure_preview() -> void:
	if (_character_panel.main_tab == "equipment" and not window.has_preview()) or _preview_built or _preview_container != null:
		return
	if entries.is_empty() or not entries.has("asset.waywatcher"):
		return
	_preview_built = true
	_preview_container = SubViewportContainer.new()
	_preview_container.name = "PreviewContainer"
	_preview_container.stretch = true
	_preview_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_preview_container)
	_preview_viewport = SubViewport.new()
	_preview_viewport.name = "PreviewViewport"
	_preview_viewport.own_world_3d = true
	_preview_viewport.transparent_bg = true
	_preview_viewport.msaa_3d = Viewport.MSAA_2X
	_preview_viewport.gui_disable_input = true
	_preview_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_preview_container.add_child(_preview_viewport)
	var root := Node3D.new()
	root.name = "PreviewRig"
	_preview_viewport.add_child(root)
	var world_env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.background_color = Color(0, 0, 0, 0)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#c7b49a")
	environment.ambient_light_energy = 0.7
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world_env.environment = environment
	root.add_child(world_env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-38.0, -34.0, 0.0)
	key.light_color = Color("#ffe2b8")
	key.light_energy = 1.25
	key.shadow_enabled = false
	root.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18.0, 142.0, 0.0)
	rim.light_color = Color("#8fb6ff")
	rim.light_energy = 0.55
	rim.shadow_enabled = false
	root.add_child(rim)
	var camera := Camera3D.new()
	# Keep long blades in frame as the raised tip swings toward the viewer.
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.78
	camera.near = 0.05
	camera.far = 20.0
	root.add_child(camera)
	camera.position = Vector3(0.6, 2.15, 4.65)
	camera.look_at(Vector3(-0.22, 1.26, 0.0), Vector3.UP)
	camera.current = true
	var actor := ACTOR.new()
	actor.name = "PreviewActor"
	if not actor.build(entries, _preview_asset(), false, _preview_materials, null, Vector2(0.9, 0.8)):
		actor.queue_free()
		return
	root.add_child(actor)
	actor.rotation.y = PI
	actor.play_loop("idle")
	_preview_actor = actor


func _layout_preview() -> void:
	var compact: bool = _character_panel.main_tab == "equipment"
	var show_actor: bool = visible and (window.has_preview() if compact else _character_panel.preview_visible())
	if show_actor:
		_ensure_preview()
	if _preview_container == null:
		return
	_preview_container.visible = show_actor
	_preview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if show_actor else SubViewport.UPDATE_DISABLED
	if show_actor:
		var rects := layout_rects()
		var target: Rect2 = rects.preview_inner if compact else _character_panel.preview_rect(self, rects)
		_preview_container.position = target.position
		_preview_container.size = target.size * 2
		_preview_container.scale = Vector2(0.5,0.5)


func _character_panel_changed() -> void:
	_layout_preview()
	queue_redraw()


func show_toast(text: String, tint := UI.PAPER) -> void:
	_toast(text, tint)


func _weapon_fit(asset: String) -> Dictionary:
	var template: Dictionary = entries.get(_preview_asset(), entries.get("asset.waywatcher", {}))
	for fit in template.get("attachments", []):
		if fit is Dictionary and String(fit.get("asset", "")) == asset:
			return fit
	return {"socket": "weapon_r", "position_m": [0, 0, 0], "rotation_deg": [0, 0, 0], "scale": [1, 1, 1]}


func _base_equipped_def(slot: String) -> Dictionary:
	var instance := String(_equipment_map().get(slot, ""))
	if instance.is_empty():
		return {}
	var entry := _entry_by_id(instance)
	if entry.is_empty():
		return {}
	return _item_def(entry)


func _preview_loadout() -> Dictionary:
	var slot_items: Dictionary = {}
	var growth := _growth()
	var raw_appearance: Variant = growth.get("appearance", {})
	var has_appearance := raw_appearance is Dictionary and not (raw_appearance as Dictionary).is_empty()
	for slot in SLOT_ORDER:
		var definition := _def_by_id(String(raw_appearance.get(slot, ""))) if has_appearance else _base_equipped_def(slot)
		if not definition.is_empty():
			slot_items[slot] = definition
	if window.section == "fashion" or (_character_panel.main_tab == "growth" and _character_panel.growth_subtab == "fashion"):
		var slot: String = _character_panel.fashion_slot
		if _character_panel.fashion_choice_set:
			if String(_character_panel.fashion_choice).is_empty():
				var base_def := _base_equipped_def(slot)
				if base_def.is_empty():
					slot_items.erase(slot)
				else:
					slot_items[slot] = base_def
			else:
				var choice_def := _def_by_id(String(_character_panel.fashion_choice))
				if not choice_def.is_empty():
					slot_items[slot] = choice_def
	var weapon_asset := ""
	var gear_assets: Array[String] = []
	for slot in SLOT_ORDER:
		if not slot_items.has(slot):
			continue
		var definition: Dictionary = slot_items[slot]
		var asset := String(definition.get("asset", ""))
		if asset.is_empty():
			continue
		if slot == "weapon":
			weapon_asset = asset
			continue
		var entry: Variant = entries.get(asset, {})
		if entry is Dictionary and String((entry as Dictionary).get("category", "")) == "gear":
			if not gear_assets.has(asset):
				gear_assets.append(asset)
	return {"weapon": weapon_asset, "gear": gear_assets}


func _sync_preview(force := false) -> void:
	if _preview_actor == null or not is_instance_valid(_preview_actor):
		return
	var loadout := _preview_loadout()
	var weapon_asset := String(loadout.get("weapon", ""))
	var gear_assets: Array = loadout.get("gear", [])
	var signature_parts: Array[String] = [weapon_asset]
	for asset in gear_assets:
		signature_parts.append(String(asset))
	var signature := "|".join(signature_parts)
	if not force and signature == _preview_signature:
		return
	_preview_signature = signature
	_preview_actor.set_weapon(entries, weapon_asset, _weapon_fit(weapon_asset), false, _preview_materials)
	_preview_actor.set_gear_assets(entries, gear_assets, false, _preview_materials)


# --- drawing -----------------------------------------------------------------

func _wrap_width(text: String, max_units: int) -> Array[String]:
	var lines: Array[String] = []
	var current := ""
	var units := 0
	for index in text.length():
		var ch := text.substr(index, 1)
		var wide := ch.unicode_at(0) > 0x2e7f
		var cost := 2 if wide else 1
		if units + cost > max_units and not current.is_empty():
			lines.append(current)
			current = ""
			units = 0
		current += ch
		units += cost
	lines.append(current)
	return lines


func _draw() -> void:
	if not visible:
		return
	var rects := layout_rects()
	var scale := _layout_scale
	var panel: Rect2 = rects["panel"]
	var now := Time.get_ticks_msec()
	if _character_panel != null and _character_panel.main_tab != "equipment":
		draw_rect(Rect2(Vector2.ZERO, size), Color("#06060ad4"))
		UI.plate(self, panel, Color("#17151c"), UI.BRASS, 10, 2, false)
		_character_panel.draw_page(self, rects, scale, now)
		_draw_toast(scale, now)
		return
	window.paint(self, rects)
	if window.hunting:
		_draw_toast(scale, now)
		return
	if salvage_mode:
		if salvage_rules_open:
			_draw_salvage_rules(rects)
		else:
			_draw_salvage_card(rects, scale, now)
		_draw_toast(scale, now)
		return
	if window.expanded or split_mode:
		var entry := _selected_entry()
		var definition := _item_def(entry)
		UI.plate(self, rects.card, Color("#091527"), UI.BRASS, 6, 1)
		if not split_mode:
			for key in ["action_primary", "action_enhance", "action_lock", "action_salvage", "action_split", "action_discard"]:
				UI.plate(self, rects[key], Color("#192839"), UI.BRASS, 5, 1, false)
			if not entry.is_empty():
				window.item(self, rects.detail_icon, entry)
		_draw_detail(rects.card, entry, definition, not entry.is_empty(), scale, now)
	_draw_toast(scale, now)


func _draw_cell_badges(entry: Dictionary, def: Dictionary, rect: Rect2, scale: float) -> void:
	var instance := String(entry.get("id", ""))
	var perfect := bool(entry.get("perfect", false))
	var locked := _entry_locked(entry)
	var rarity := String(def.get("rarity", "common"))
	var salvaged := salvage_mode and salvage_selection.has(instance)
	var badge_x := rect.position.x + 3.0 * scale
	var cursor_y := rect.position.y + 11.0 * scale
	if salvaged:
		var center := rect.position + Vector2(10, 10) * scale
		draw_circle(center, 9 * scale, Color("#dfad5d"))
		draw_polyline(PackedVector2Array([center + Vector2(-5, 0) * scale,
			center + Vector2(-1, 4) * scale, center + Vector2(5, -4) * scale]), Color("#16131a"), 2.3 * scale, true)
	else:
		if _upgrade_map.has(instance):
			# Bobbing, glowing up-arrow marks gear that beats what is equipped.
			var phase := _anim_time * TAU / 1000.0
			var pulse_amount := 0.5 + 0.5 * sin(phase * 2.0)
			var bob := sin(phase) * 1.6 * scale
			var arrow_size := 14.0 * scale
			var arrow_rect := Rect2(rect.position + Vector2(1.5 * scale, 1.0 * scale + bob),
				Vector2(arrow_size, arrow_size))
			draw_circle(arrow_rect.get_center(), 8.5 * scale,
				UI.alpha(UI.GOLD, 0.14 + 0.2 * pulse_amount))
			if not UI.item_icon(self, "badge_upgrade", arrow_rect,
					Color(1.0, 1.0, 1.0, 0.78 + 0.22 * pulse_amount)):
				UI.glyph(self, "chevron", arrow_rect.grow(-2.0 * scale),
					UI.GOLD, -PI * 0.5)
			cursor_y += 10.0 * scale
		if perfect:
			UI.text(self, _fs(9), Vector2(badge_x, cursor_y), "极", UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true, 2)
	if rarity != "common":
		var seal_center := rect.position + Vector2(rect.size.x - (18.0 if locked else 8.0) * scale, 8.0 * scale)
		UI.quality_seal(self, seal_center, 5.0 * scale, rarity)
	if locked:
		UI.item_icon(self, "badge_lock", Rect2(rect.position + Vector2(rect.size.x - 13.0 * scale, 2.0 * scale), Vector2(11.0, 11.0) * scale), UI.GOLD)
	var enhance := _entry_enhance(entry)
	if enhance > 0:
		UI.text(self, _fs(9), Vector2(rect.position.x + 2.0 * scale, rect.end.y - 3.0 * scale), "+%d" % enhance, UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 4.0 * scale, true, 2)
	else:
		var count := _entry_count(entry)
		if count > 1:
			UI.text(self, _fs(9), Vector2(rect.position.x + 2.0 * scale, rect.end.y - 3.0 * scale), "×%d" % count, UI.PAPER, HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 4.0 * scale, true, 2)


func _draw_detail(card: Rect2, entry: Dictionary, definition: Dictionary, has_entry: bool, scale: float, now: int) -> void:
	if not has_entry:
		_draw_empty_card(card, scale)
		return
	if split_mode:
		_draw_split_card(card, entry, definition, scale)
		return
	var rarity := String(definition.get("rarity", "common"))
	var rarity_tint := UI.rarity_color(rarity)
	var kind := _item_kind(definition)
	var enhance := _entry_enhance(entry)
	var title := String(definition.get("display_name", ""))
	if enhance > 0:
		title += " +%d" % enhance
	UI.text(self, _fs(17), card.position + Vector2(64.0, 23.0) * scale, _fit_text(title, 21), rarity_tint, HORIZONTAL_ALIGNMENT_LEFT, 240.0 * scale, true)
	var sub_text := ""
	var sub_tint := UI.ASH
	if kind == "equipment":
		var level_req := int(definition.get("level_req", 1))
		var level := int(_growth().get("level", 1))
		sub_text = "%s · %s · T%d · 需 Lv.%d" % [UI.rarity_label(rarity), _category_label(String(definition.get("slot", ""))), maxi(1, int(definition.get("tier", 1))), level_req]
		if level < level_req:
			sub_text += "（等级不足）"
			sub_tint = UI.WARN
	else:
		sub_text = "%s · 堆叠上限 %d" % [String(KIND_LABELS.get(kind, "物品")), _stack_max(definition)]
	UI.text(self, _fs(13), card.position + Vector2(64.0, 46.0) * scale, _fit_text(sub_text, 29), sub_tint)
	var status_parts: Array[String] = []
	if _is_equipped(String(entry.get("id", ""))):
		status_parts.append("已穿戴")
	if _entry_locked(entry):
		status_parts.append("已锁定")
	if bool(entry.get("perfect", false)):
		status_parts.append("极品")
	if _upgrade_map.has(String(entry.get("id", ""))):
		status_parts.append("更优推荐")
	if not status_parts.is_empty():
		var status_tint := UI.GOLD
		if status_parts.size() == 1 and status_parts[0] == "已穿戴":
			status_tint = UI.GREEN
		UI.text(self, _fs(13), card.position + Vector2(0.0, 23.0) * scale, " · ".join(status_parts), status_tint, HORIZONTAL_ALIGNMENT_RIGHT, card.size.x - 14.0 * scale, true)
	var lines: Array[Dictionary] = []
	if kind == "equipment":
		var totals := _entry_totals(entry)
		var stat_parts: Array[String] = []
		if totals[0] > 0:
			stat_parts.append("攻击 %d" % totals[0])
		if totals[1] > 0:
			stat_parts.append("防御 %d" % totals[1])
		if totals[2] > 0:
			stat_parts.append("生命 %d" % totals[2])
		if stat_parts.is_empty():
			stat_parts.append("无基础属性")
		lines.append({"text": "  ".join(stat_parts), "tint": UI.PAPER, "size": 11, "bold": true})
		var affix_parts: Array[String] = []
		var raw_affixes: Variant = entry.get("affixes", [])
		if raw_affixes is Array:
			for affix_value: Variant in raw_affixes:
				if affix_value is Dictionary:
					affix_parts.append(_affix_text(affix_value as Dictionary))
		if affix_parts.is_empty():
			lines.append({"text": "词条：无", "tint": UI.MUTED, "size": 10, "bold": false})
		else:
			var affix_tint := UI.GOLD if bool(entry.get("perfect", false)) else UI.ASH
			var wrapped := _wrap_width("词条：" + " · ".join(affix_parts), 27)
			for index in mini(2, wrapped.size()):
				lines.append({"text": wrapped[index], "tint": affix_tint, "size": 10, "bold": false})
		var set_id := String(definition.get("set_id", ""))
		if not set_id.is_empty():
			var rule: Variant = rules_sets.get(set_id, {})
			var set_name := set_id
			if rule is Dictionary:
				set_name = String((rule as Dictionary).get("display_name", set_id))
			var count := _set_equipped_count(set_id)
			var total := int(_set_totals.get(set_id, 0))
			var set_text := "套装·%s %d/%d" % [set_name, count, total]
			var info := _compare_info(entry, definition)
			if _equipped_slot_of(String(entry.get("id", ""))).is_empty() and int(info.get("set_after", 0)) > count:
				set_text += " → %d" % int(info.get("set_after", 0))
			lines.append({"text": set_text, "tint": UI.GOLD if count > 0 else UI.ASH, "size": 10, "bold": false})
		var unique_effect: Variant = definition.get("unique_effect", {})
		if unique_effect is Dictionary and not (unique_effect as Dictionary).is_empty():
			var effect: Dictionary = unique_effect
			var effect_text := "传世·%s：%s" % [
				String(effect.get("display_name", "")), String(effect.get("description", ""))]
			var wrapped_effect := _wrap_width(effect_text, 27)
			for index in mini(2, wrapped_effect.size()):
				lines.append({"text": wrapped_effect[index], "tint": UI.GOLD, "size": 10, "bold": true})
		if _has_base_stats(definition):
			var cap := _enhance_cap(definition)
			var level := _entry_enhance(entry)
			if cap <= 0:
				lines.append({"text": "强化：不可强化", "tint": UI.MUTED, "size": 9, "bold": false})
			elif level >= cap:
				lines.append({"text": "强化 +%d 已满级" % cap, "tint": UI.GOLD, "size": 9, "bold": false})
			else:
				var cost := _enhance_cost(definition, level)
				var status := _enhance_status(entry)
				lines.append({"text": "强化 +%d→+%d：%s" % [level, level + 1, _format_cost(cost)], "tint": UI.GOLD if bool(status.get("ok", false)) else UI.WARN, "size": 9, "bold": false})
		if bool(definition.get("starter", false)):
			lines.append({"text": "初始装备 · 不可回收", "tint": UI.MUTED, "size": 9, "bold": false})
		elif _is_equipped(String(entry.get("id", ""))):
			lines.append({"text": "已穿戴 · 卸下后可回收", "tint": UI.MUTED, "size": 9, "bold": false})
		elif _entry_locked(entry):
			lines.append({"text": "已锁定 · 解锁后可回收", "tint": UI.MUTED, "size": 9, "bold": false})
		elif not rules_salvage.is_empty():
			var yield_wrapped := _wrap_parts("回收 ", _yield_parts(_salvage_yield(definition)), 27)
			for yield_index in yield_wrapped.size():
				lines.append({"text": yield_wrapped[yield_index], "tint": UI.ASH, "size": 9, "bold": false})
	else:
		lines.append({"text": _use_effect_text(definition), "tint": UI.PAPER, "size": 11, "bold": true})
		lines.append({"text": "当前数量 %d / %d" % [_entry_count(entry), _stack_max(definition)], "tint": UI.ASH, "size": 10, "bold": false})
		if _entry_locked(entry):
			lines.append({"text": "已锁定 · 解锁后可使用或拆分", "tint": UI.MUTED, "size": 9, "bold": false})
		else:
			lines.append({"text": "使用后数量 -1 · 不占装备栏", "tint": UI.MUTED, "size": 9, "bold": false})
		if _entry_count(entry) > 1:
			lines.append({"text": "可拆分为两堆独立堆叠", "tint": UI.MUTED, "size": 9, "bold": false})
	var line_y := card.position.y + 69.0 * scale
	var drawn := 0
	for line in lines:
		if drawn >= 8:
			break
		var size_px := _fs(int(line["size"]) + 3)
		line_y += float(size_px)
		UI.text(self, size_px, Vector2(card.position.x + 10.0 * scale, line_y), _fit_text(String(line["text"]), 27), line["tint"] as Color, HORIZONTAL_ALIGNMENT_LEFT, -1, bool(line["bold"]))
		line_y += 6.0 * scale
		drawn += 1
	var right_x := card.position.x + 208.0 * scale
	var right_w := card.size.x - 218.0 * scale
	if kind == "equipment":
		_draw_compare_column(entry, definition, right_x, card.position.y + 69.0 * scale, right_w, scale)
	else:
		_draw_info_column(definition, right_x, card.position.y + 69.0 * scale, right_w, scale)
	_draw_action_labels(entry, definition, has_entry, scale, now)


func _draw_compare_column(entry: Dictionary, definition: Dictionary, x: float, y: float, width: float, scale: float) -> void:
	var info := _compare_info(entry, definition)
	var equipped_slot := String(info.get("equipped_slot", ""))
	var old_entry: Dictionary = {}
	if info.get("old_entry") is Dictionary:
		old_entry = info["old_entry"]
	var old_def: Dictionary = {}
	if info.get("old_def") is Dictionary:
		old_def = info["old_def"]
	var header := "对比 · 空槽"
	if not equipped_slot.is_empty():
		header = "对比 · 当前已穿戴"
	elif not old_entry.is_empty():
		var old_name := String(old_def.get("display_name", ""))
		var old_enhance := _entry_enhance(old_entry)
		if old_enhance > 0:
			old_name += " +%d" % old_enhance
		header = "对比 · 已穿 %s" % old_name
	UI.text(self, _fs(13), Vector2(x, y + 9.0 * scale), _fit_text(header, 29), UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var col_label := x
	var col_selected := x + 62.0 * scale
	var col_old := x + 114.0 * scale
	var col_delta := x + width - 40.0 * scale
	var head_y := y + 36.0 * scale
	UI.text(self, _fs(12), Vector2(col_label, head_y), "属性", UI.MUTED)
	UI.text(self, _fs(12), Vector2(col_selected, head_y), "选中", UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 40.0 * scale)
	UI.text(self, _fs(12), Vector2(col_old, head_y), "已穿", UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 40.0 * scale)
	UI.text(self, _fs(12), Vector2(col_delta, head_y), "差值", UI.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 40.0 * scale)
	var selected_totals := _entry_totals(entry)
	var old_totals := [0, 0, 0]
	if not old_entry.is_empty():
		old_totals = _entry_totals(old_entry)
	var delta: Array = [0, 0, 0]
	if info.get("delta") is Array:
		delta = info["delta"]
	var labels := ["攻击", "防御", "生命"]
	for index in 3:
		var row_y := y + (62.0 + index * 23.0) * scale
		UI.text(self, _fs(13), Vector2(col_label, row_y), labels[index], UI.ASH)
		UI.text(self, _fs(14), Vector2(col_selected, row_y), str(selected_totals[index]), UI.PAPER, HORIZONTAL_ALIGNMENT_RIGHT, 40.0 * scale, true)
		UI.text(self, _fs(14), Vector2(col_old, row_y), str(old_totals[index]), UI.ASH, HORIZONTAL_ALIGNMENT_RIGHT, 40.0 * scale)
		var diff := int(delta[index])
		var diff_tint := UI.MUTED
		var diff_text := "0"
		if diff > 0:
			diff_tint = UI.GREEN
			diff_text = "+%d" % diff
		elif diff < 0:
			diff_tint = UI.RED_LIGHT
			diff_text = str(diff)
		UI.text(self, _fs(14), Vector2(col_delta, row_y), diff_text, diff_tint, HORIZONTAL_ALIGNMENT_RIGHT, 40.0 * scale, true)
	var set_id := String(definition.get("set_id", ""))
	var set_y := y + 136.0 * scale
	if not set_id.is_empty():
		var rule: Variant = rules_sets.get(set_id, {})
		var set_name := set_id
		if rule is Dictionary:
			set_name = String((rule as Dictionary).get("display_name", set_id))
		var before := int(info.get("set_before", 0))
		var after := int(info.get("set_after", 0))
		var total := int(_set_totals.get(set_id, 0))
		var set_text := "套装·%s %d/%d" % [set_name, before, total]
		var set_tint := UI.ASH
		if after > before:
			set_text += " → %d/%d" % [after, total]
			set_tint = UI.GOLD
		elif before > 0:
			set_tint = UI.GOLD
		var summary := _set_bonus_summary(set_id, after)
		if after > before and not summary.is_empty():
			set_text += " 激活 " + summary
		UI.text(self, _fs(13), Vector2(x, set_y), _fit_text(set_text, 29), set_tint)
	else:
		UI.text(self, _fs(13), Vector2(x, set_y), "无套装效果", UI.MUTED)
	var level_req := int(info.get("level_req", 1))
	var level := int(_growth().get("level", 1))
	var req_y := y + 162.0 * scale
	if bool(info.get("level_ok", true)):
		UI.text(self, _fs(13), Vector2(x, req_y), "等级满足 · 需 Lv.%d" % level_req, UI.MUTED)
	else:
		UI.text(self, _fs(13), Vector2(x, req_y), "等级不足 · 需 Lv.%d（当前 %d）" % [level_req, level], UI.WARN, HORIZONTAL_ALIGNMENT_LEFT, -1, true)


func _draw_info_column(definition: Dictionary, x: float, y: float, width: float, scale: float) -> void:
	var kind := _item_kind(definition)
	UI.text(self, _fs(13), Vector2(x, y + 9.0 * scale), "物品说明", UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var lines: Array[String] = []
	match kind:
		"consumable":
			lines.append(_use_effect_text(definition))
			lines.append("使用后数量 -1")
			lines.append("不占用装备栏位")
			lines.append("战斗内外均可使用")
		"material":
			lines.append("强化与制作所需的材料")
			lines.append("可通过回收装备获得")
			lines.append("不占用装备栏位")
			lines.append("可堆叠存放 · 支持拆分")
		"special":
			lines.append(_use_effect_text(definition))
			lines.append("使用后数量 -1")
			lines.append("不占用装备栏位")
			lines.append("稀有成长道具")
		_:
			lines.append("物品")
	var line_y := y + 36.0 * scale
	for line in lines:
		UI.text(self, _fs(13), Vector2(x, line_y), _fit_text(line, 29), UI.ASH)
		line_y += 24.0 * scale


func _draw_empty_card(card: Rect2, scale: float) -> void:
	var center_x := card.position.x
	var center_y := card.position.y + 78.0 * scale
	UI.text(self, _fs(12), Vector2(center_x, center_y), "选择物品查看详情", UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, card.size.x, true)
	UI.text(self, _fs(9), Vector2(center_x, center_y + 18.0 * scale), "点击网格物品查看属性、对比与操作", UI.alpha(UI.MUTED, 0.85), HORIZONTAL_ALIGNMENT_CENTER, card.size.x)
	var counts := {"equipment": 0, "material": 0, "consumable": 0, "special": 0}
	for entry_value: Variant in _bag():
		if entry_value is Dictionary:
			var kind := _item_kind(_item_def(entry_value as Dictionary))
			if counts.has(kind):
				counts[kind] = int(counts[kind]) + 1
	var summary := "装备 %d · 材料 %d · 消耗 %d · 特殊 %d" % [int(counts["equipment"]), int(counts["material"]), int(counts["consumable"]), int(counts["special"])]
	UI.text(self, _fs(9), Vector2(center_x, center_y + 38.0 * scale), summary, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, card.size.x)


func _draw_salvage_card(rects: Dictionary, scale: float, now: int) -> void:
	window.button(self, rects.salvage_toggle, "‹ 背包", 0, 15)
	window.button(self, rects.salvage_type, "全部部位" if filter_slot == "all" else _category_label(filter_slot), 2 if filter_slot != "all" else 0, 15)
	window.button(self, rects.salvage_quality, "全部品质" if filter_quality == "all" else window.option(QUALITY_FILTERS, filter_quality), 2 if filter_quality != "all" else 0, 15)
	window.button(self, rects.salvage_level, "全部等级" if filter_level == "all" else window.option(LEVEL_FILTERS, filter_level), 2 if filter_level != "all" else 0, 15)
	window.button(self, rects.salvage_sort, "按" + window.option(SORT_OPTIONS, sort_key) + "排序", 0, 14)
	for i in (rects["slots"] as Array).size():
		var cell: Rect2 = rects["slots"][i]
		var entry := _entry_at_cell(i)
		if entry.is_empty():
			UI.plate(self, cell, Color("#0e1b2c"), Color("#455164"), 5, 1, false)
			continue
		window.item(self, cell, entry, salvage_selection.has(String(entry.get("id", ""))))
		_draw_cell_badges(entry, _item_def(entry), cell, scale)
		if not _can_batch_select(entry):
			draw_rect(cell.grow(-1.0 * scale), Color("#08101bb8"))
			window.label(self, cell, "保护", 14, UI.alpha(UI.GOLD, 0.82))
	window.label(self, rects.capacity, "筛选结果  %d 件" % _view_cache.size(), 16, UI.ASH)
	window.pager(self, rects.salvage_prev, rects.salvage_next, page, _pager_count())
	window.button(self, rects.salvage_safe, "只选普通无提升", 1, 15)
	window.button(self, rects.salvage_all, "全选所有页", 0, 15)
	window.button(self, rects.salvage_clear, "清空", 0, 15)
	var protected := _salvage_protected_counts()
	window.label(self, window.box(16, 434, 412, 36), "已保护   锁定 %d   ·   穿戴 %d   ·   初始 %d" % [
		protected.locked, protected.equipped, protected.starter], 14, UI.ASH)
	var selected_count := salvage_selection.size()
	var rows: Array = rects.review_rows
	var pages := maxi(1, ceili(float(selected_count) / rows.size()))
	review_page = mini(review_page, pages - 1)
	window.label(self, window.box(-434, 3, 222, 43), "回收清单  ·  %d 件" % selected_count, 21, UI.GOLD)
	window.pager(self, rects.review_prev, rects.review_next, review_page, pages)
	var entries := {}
	for entry in _view_cache:
		entries[String(entry.get("id", ""))] = entry
	var warnings := 0
	var ids := salvage_selection.keys()
	for i in ids.size():
		var entry: Dictionary = entries[ids[i]]
		var warning := _salvage_warnings(entry)
		if not warning.is_empty():
			warnings += 1
		var index := i - review_page * rows.size()
		if index < 0 or index >= rows.size():
			continue
		var row: Rect2 = rows[index]
		var y := 56 + index * 52
		var def := _item_def(entry)
		UI.plate(self, row, Color("#101e30"), Color("#425063"), 4, 1, false)
		window.item(self, window.box(-430, y + 3, 43, 43), entry)
		window.label(self, window.box(-378, y, 168, 49), def.display_name, 16, UI.rarity_color(def.rarity), HORIZONTAL_ALIGNMENT_LEFT)
		window.label(self, window.box(-208, y, 132, 49), warning if warning else UI.rarity_label(def.rarity), 14, UI.GOLD if warning else UI.ASH)
		window.label(self, window.box(-72, y, 46, 49), "−", 23, UI.RED_LIGHT)
	if ids.is_empty():
		window.label(self, window.box(-434, 157, 410, 40), "从右侧选择装备", 21, UI.GOLD)
		window.label(self, window.box(-434, 202, 410, 36), "普通快选会跳过极品、强化和可提升装备", 15, UI.ASH)
	UI.plate(self, window.box(-434, 373, 410, 88), Color("#091421"), UI.BRASS, 6, 1, false)
	var notice := "预计收益" if warnings == 0 else "预计收益  ·  含 %d 件珍贵装备，请核对" % warnings
	window.label(self, window.box(-426, 376, 394, 34), notice, 16, UI.RED_LIGHT if warnings else UI.ASH)
	var rewards := _yield_parts(_salvage_preview(entries))
	if rewards.size() <= 3:
		window.label(self, window.box(-422, 410, 386, 42), " · ".join(rewards) if selected_count else "—", 17, UI.GOLD)
	else:
		window.label(self, window.box(-422, 406, 386, 24), " · ".join(rewards.slice(0, 2)), 15, UI.GOLD)
		window.label(self, window.box(-422, 430, 386, 24), " · ".join(rewards.slice(2)), 15, UI.GOLD)
	var auto_text := "满包自动回收 · 未开启"
	if bool(auto_salvage_rules.get("enabled", false)):
		var rarity_names: Array[String] = []
		for pair: Array in AUTO_RARITIES:
			if _draft_has_in(auto_salvage_rules, "rarities", String(pair[0])):
				rarity_names.append(String(pair[1]))
		var slot_count := _draft_array_in(auto_salvage_rules, "slots").size()
		auto_text = "已开启 · %s · %s  ›" % [
			"/".join(rarity_names), "全部类型" if slot_count >= AUTO_SLOTS.size() else "%d 类装备" % slot_count]
	else:
		auto_text += " · 设置规则 ›"
	window.button(self, rects["salvage_auto"] as Rect2, auto_text, 2 if bool(auto_salvage_rules.get("enabled", false)) else 0, 15)
	var confirm_rect: Rect2 = rects["salvage_confirm"]
	var confirm_label := "回收选中 %d 件" % selected_count
	if salvage_confirm_armed:
		var remain := maxi(1, int(ceil(float(_confirm_deadline_ms - now) / 1000.0)))
		confirm_label = "不可撤销 · 确认回收 %d 件 · %ds" % [selected_count, remain]
	elif selected_count == 0:
		confirm_label = "请选择要回收的装备"
	window.button(
		self, confirm_rect, confirm_label,
		2 if salvage_confirm_armed else (1 if selected_count > 0 else 0), 17
	)


func _draft_array_in(source: Dictionary, key: String) -> Array:
	var values: Variant = source.get(key, [])
	return values if values is Array else []


func _draft_has_in(source: Dictionary, key: String, value: String) -> bool:
	return _draft_array_in(source, key).has(value)


func _draw_salvage_rules(rects: Dictionary) -> void:
	window.label(self, window.box(18, 52, 408, 34), "背包满时，仅回收腾出所需空位的旧装备", 16, UI.ASH)
	var enabled := bool(auto_salvage_draft.get("enabled", false))
	window.button(
		self, rects["rules_toggle"] as Rect2,
		"自动回收已开启" if enabled else "自动回收已关闭",
		2 if enabled else 0, 14
	)
	window.label(self, window.box(24, 140, 396, 30), "装备品质", 15, UI.GOLD)
	for i in AUTO_RARITIES.size():
		var rarity := String(AUTO_RARITIES[i][0])
		var selected := _draft_has("rarities", rarity)
		window.button(
			self, rects["auto_rarity_chips"][i] as Rect2,
			("✓ " if selected else "") + String(AUTO_RARITIES[i][1]), 2 if selected else 0, 15
		)
	window.label(self, window.box(24, 206, 396, 30), "装备部位", 15, UI.GOLD)
	for i in AUTO_SLOTS.size():
		var slot := String(AUTO_SLOTS[i][0])
		var selected := _draft_has("slots", slot)
		window.button(
			self, rects["auto_slot_chips"][i] as Rect2,
			("✓ " if selected else "") + String(AUTO_SLOTS[i][1]), 2 if selected else 0, 15
		)
	UI.plate(self, window.box(24, 326, 396, 136), Color("#0b1625"), UI.BRASS, 6, 1, false)
	var matches := 0
	var upgrades := 0
	for entry in _bag():
		var def := _item_def(entry)
		if not _can_batch_select(entry) or entry.get("perfect", false) or _entry_enhance(entry) > 0:
			continue
		if _draft_has("rarities", def.rarity) and _draft_has("slots", def.slot):
			matches += 1
			if is_upgrade_entry(entry):
				upgrades += 1
	window.label(self, window.box(32, 329, 380, 34), "当前符合规则 %d 件 · 可提升 %d 件" % [matches, upgrades], 16, UI.GOLD)
	window.label(self, window.box(32, 366, 380, 26), "优先低品质、低等阶、较早获得的装备", 14, UI.ASH)
	window.label(self, window.box(32, 394, 380, 26), "跳过初始、穿戴、锁定、极品和强化装备", 14, UI.PAPER)
	window.label(self, window.box(32, 422, 380, 30), "回收不可撤销，请先锁定想保留的装备", 14, UI.WARN)
	window.button(self, rects["rules_cancel"] as Rect2, "取消", 0, 14)
	window.button(
		self, rects["rules_save"] as Rect2,
		"保存并开启" if enabled else "保存规则", 2 if enabled else 1, 14
	)


func _draw_split_card(card: Rect2, entry: Dictionary, definition: Dictionary, scale: float) -> void:
	var rects := layout_rects()
	var rarity := String(definition.get("rarity", "common"))
	var total := _entry_count(entry)
	var name := String(definition.get("display_name", ""))
	window.label(self, Rect2(card.position + Vector2(12, 18) * scale, Vector2(396, 44) * scale),
		name + " · 拆分堆叠", 20, UI.rarity_color(rarity))
	for i in 2:
		var block := Rect2(card.position + Vector2(16 + i * 198, 76) * scale, Vector2(190, 100) * scale)
		UI.plate(self, block, Color("#0e1b2c"), UI.BRASS, 6, 1, false)
		window.label(self, block, ("保留  %d" % (total - split_count)) if i == 0 else "拆出  %d" % split_count, 22, UI.GOLD)
	window.label(self, Rect2(card.position + Vector2(12, 185) * scale, Vector2(396, 44) * scale),
		"共 %d 件 · 拆分需要 1 个空格" % total, 16, UI.ASH)
	window.button(self, rects.split_minus, "−")
	window.label(self, rects.split_value, str(split_count), 18, UI.GOLD)
	window.button(self, rects.split_plus, "+")
	window.button(self, rects.split_confirm, "确认拆分", 1)
	window.button(self, rects.split_cancel, "取消")


func _draw_action_labels(entry: Dictionary, definition: Dictionary, has_entry: bool, scale: float, now: int) -> void:
	var rects := layout_rects()
	var primary_rect: Rect2 = rects["action_primary"]
	var primary := _primary_action()
	var primary_label := "—"
	var primary_tint := UI.MUTED
	if has_entry:
		match primary:
			"equip":
				primary_label = "穿 戴"
				primary_tint = UI.PAPER
			"unequip":
				primary_label = "卸 下"
				primary_tint = UI.PAPER
			"use":
				primary_label = "使 用"
				primary_tint = UI.PAPER
			_:
				if not alive:
					primary_label = "无法操作"
				elif _item_kind(definition) == "equipment":
					if int(_growth().get("level", 1)) < int(definition.get("level_req", 1)):
						primary_label = "等级不足"
					else:
						primary_label = "不可穿戴"
				elif _item_kind(definition) == "material":
					primary_label = "材 料"
				elif _entry_locked(entry):
					primary_label = "已锁定"
				elif _use_has_heal(definition):
					primary_label = "生命已满"
				else:
					primary_label = "不可用"
	UI.text(self, _fs(14), primary_rect.position + Vector2(0.0, 25.0) * scale, primary_label, primary_tint, HORIZONTAL_ALIGNMENT_CENTER, primary_rect.size.x, true)
	var enhance_rect: Rect2 = rects["action_enhance"]
	var enhance_ok := has_entry and bool(_enhance_status(entry).get("ok", false))
	UI.text(self, _fs(14), enhance_rect.position + Vector2(0.0, 25.0) * scale, "强 化", UI.GOLD if enhance_ok else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, enhance_rect.size.x, true)
	var lock_rect: Rect2 = rects["action_lock"]
	var locked_now := has_entry and _entry_locked(entry)
	var lock_enabled := has_entry and alive
	UI.text(self, _fs(14), lock_rect.position + Vector2(0.0, 25.0) * scale, "解 锁" if locked_now else "锁 定", UI.GOLD if locked_now else (UI.PAPER if lock_enabled else UI.MUTED), HORIZONTAL_ALIGNMENT_CENTER, lock_rect.size.x, true)
	var salvage_rect: Rect2 = rects["action_salvage"]
	var salvage_ok := has_entry and _can_single_salvage(entry)
	UI.text(self, _fs(14), salvage_rect.position + Vector2(0.0, 25.0) * scale, "回 收", UI.PAPER if salvage_ok else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, salvage_rect.size.x, true)
	var split_rect: Rect2 = rects["action_split"]
	var split_ok := _can_split_selected()
	UI.text(self, _fs(14), split_rect.position + Vector2(0.0, 25.0) * scale, "拆 分", UI.PAPER if split_ok else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, split_rect.size.x, true)
	var discard_rect: Rect2 = rects["action_discard"]
	var discard_ok := _can_discard_selected()
	var discard_label := "丢 弃"
	if confirm_discard:
		var remain := maxi(1, int(ceil(float(_confirm_deadline_ms - now) / 1000.0)))
		discard_label = "确认 %ds" % remain
	UI.text(self, _fs(14), discard_rect.position + Vector2(0.0, 25.0) * scale, discard_label, UI.PAPER if (discard_ok or confirm_discard) else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, discard_rect.size.x, true)


func _draw_toast(scale: float, now: int) -> void:
	if _toast_text.is_empty() or now >= _toast_until_ms:
		return
	var remain := _toast_until_ms - now
	var alpha := clampf(float(remain) / 300.0, 0.0, 1.0)
	var rect := Rect2(_pt(48.0 if _character_panel.main_tab == "equipment" else 294.0, 38.0), Vector2(348.0, 24.0) * scale)
	UI.plate(self, rect, Color(0.05, 0.05, 0.07, 0.94 * alpha), UI.alpha(_toast_tint, 0.85 * alpha), 5, 1, false)
	UI.text(self, _fs(10), rect.position + Vector2(0.0, 16.0) * scale, _toast_text, UI.alpha(_toast_tint, alpha), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true)


func _fallback_glyph(def: Dictionary) -> String:
	var kind := _item_kind(def)
	if kind == "consumable":
		return "potion"
	if kind == "material":
		return "gem"
	if kind == "special":
		return "book"
	var category := String(def.get("slot", ""))
	match category:
		"weapon":
			return "sword"
		"helmet":
			return "helm"
		"armor":
			return "shield"
		"necklace":
			return "gem"
		"bracelet":
			return "cycle"
		"ring":
			return "diamond"
		"belt":
			return "grid"
		"boots":
			return "boot"
		"medal":
			return "badge"
	return "bag"


func _affix_text(affix: Dictionary) -> String:
	var affix_id := String(affix.get("id", ""))
	var affix_def: Variant = affix_defs.get(affix_id, {})
	var name := affix_id
	var stat := String(affix.get("stat", ""))
	if affix_def is Dictionary:
		var affix_map: Dictionary = affix_def
		name = String(affix_map.get("display_name", affix_id))
		if stat.is_empty():
			stat = String(affix_map.get("stat", ""))
	var value := int(affix.get("value", 0))
	var stat_label := String(STAT_LABELS.get(stat, stat))
	var suffix := String(STAT_SUFFIX.get(stat, ""))
	return "%s +%d%s%s" % [name, value, suffix, stat_label]


func _format_cost(cost: Dictionary) -> String:
	if cost.is_empty():
		return "—"
	var parts: Array[String] = []
	var gold := int(cost.get("gold", 0))
	if gold > 0:
		parts.append("%d%s" % [gold, _currency_name("gold")])
	var raw_currencies: Variant = cost.get("currencies", {})
	if raw_currencies is Dictionary:
		for key: Variant in (raw_currencies as Dictionary).keys():
			var amount := int((raw_currencies as Dictionary)[key])
			if amount > 0:
				parts.append("%d%s" % [amount, _currency_name(String(key))])
	var raw_items: Variant = cost.get("items", [])
	if raw_items is Array:
		for value: Variant in raw_items:
			if value is Dictionary:
				var item_id := String((value as Dictionary).get("item", ""))
				var count := int((value as Dictionary).get("count", 0))
				if count > 0:
					var item_def := _def_by_id(item_id)
					parts.append("%s×%d" % [String(item_def.get("display_name", item_id)), count])
	return " ".join(parts)


func _use_effect_text(def: Dictionary) -> String:
	if _item_kind(def) == "material":
		return "强化与制作材料"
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
	return "特殊物品"


func _text_units(text: String) -> int:
	var units := 0
	for index in text.length():
		units += 2 if text.substr(index, 1).unicode_at(0) > 0x2e7f else 1
	return units


func _wrap_parts(prefix: String, parts: Array[String], max_units: int) -> Array[String]:
	var lines: Array[String] = []
	var current := prefix
	for part in parts:
		if current == prefix:
			current += part
			continue
		if _text_units(current + " · " + part) > max_units:
			lines.append(current)
			current = part
		else:
			current += " · " + part
	if not current.is_empty():
		lines.append(current)
	return lines


func _fit_text(text: String, max_units: int) -> String:
	var units := 0
	for index in text.length():
		var ch := text.substr(index, 1)
		var cost := 2 if ch.unicode_at(0) > 0x2e7f else 1
		if units + cost > max_units:
			return text.substr(0, maxi(0, index - 1)) + "…"
		units += cost
	return text
