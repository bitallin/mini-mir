extends Control

# Bottom consumable belt: six icon-only medallion slots bound to consumable
# item definitions. Tapping a usable slot uses one; tapping an empty or
# exhausted slot, long-pressing, or right-clicking opens the binding picker.
# Hovering, pressing, or using shows a compact intro card. Only definitions
# with kind=consumable and a use rule can be bound (validated again by the
# server), so future teleport stones and tonics plug in through content.

signal use_requested(instance_id: String, item_id: String)
signal assign_requested(slot: String, item_id: String)
signal sound_requested(clip: String)

const UI := preload("res://combat/combat_ui.gd")

const SLOT_COUNT := 6
const SLOT_SIZE := 44.0
const SLOT_GAP := 8.0
const BAR_PAD_X := 10.0
const BAR_PAD_Y := 6.0
const LONG_PRESS_MS := 460
const INFO_HOLD_MS := 2400
const DENY_HOLD_MS := 1500
const FX_DURATION_MS := 620
const TOOLTIP_WIDTH := 220.0
const PICKER_WIDTH := 224.0
const PICKER_ROW := 40.0
const PICKER_GAP := 2.0
const PICKER_MAX_ROWS := 6

const GOLD := Color("#f3cd7c")
const BRASS := Color("#a98550")
const PAPER := Color("#fff1d6")
const ASH := Color("#c8b79b")
const MUTED := Color("#8e8578")
const WARN := Color("#ffb45c")
const TEAL := Color("#8ee6d1")
const GREEN := Color("#9bd68a")
const RED_LIGHT := Color("#f06a55")

const FAMILY_THEMES := {
	"town": {"accent": Color("#7fe9d6"), "fill": Color("#10262a"), "fallback": "fallback_travel"},
	"random": {"accent": Color("#c59bff"), "fill": Color("#1d1730"), "fallback": "fallback_travel"},
	"travel": {"accent": Color("#8fd0ff"), "fill": Color("#132234"), "fallback": "fallback_travel"},
	"heal": {"accent": Color("#ff8a6a"), "fill": Color("#2a1512"), "fallback": "fallback_potion"},
	"xp": {"accent": Color("#f3cd7c"), "fill": Color("#2a2112"), "fallback": "fallback_consumable"},
	"other": {"accent": Color("#f3cd7c"), "fill": Color("#1c1a16"), "fallback": "fallback_consumable"},
}

static var _icon_cache: Dictionary = {}

var bar_rect := Rect2()
var safe_rect := Rect2()
var items: Dictionary = {}
var data: Dictionary = {}
var bindings: Array = ["", "", "", "", "", ""]
var hover_slot := -1
var reduced_effects := false

var _slot_infos: Array[Dictionary] = []
var _hover_anim: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _press_slot := -1
var _press_finger := -1
var _press_start := Vector2.ZERO
var _press_time := 0
var _press_moved := false
var _long_fired := false
var _fx: Array[Dictionary] = []
var _info_slot := -1
var _info_until := 0
var _deny_slot := -1
var _deny_text := ""
var _deny_until := 0
var _popup_slot := -1
var _popup_page := 0
var _popup_entries: Array[Dictionary] = []
var _popup_rect := Rect2()
var _popup_item_rects: Array[Rect2] = []
var _popup_clear_rect := Rect2()
var _popup_page_rects: Array[Rect2] = []
var _popup_hover := -1
var _popup_hover_clear := false
var _popup_hover_page := -1
var _data_key := ""
var _growth_ref: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(true)


func configure_items(value: Dictionary) -> void:
	items = value if value is Dictionary else {}
	_data_key = ""
	queue_redraw()


func set_geometry(bar: Rect2, safe: Rect2) -> void:
	if bar_rect.is_equal_approx(bar) and safe_rect.is_equal_approx(safe):
		return
	bar_rect = bar
	safe_rect = safe
	if popup_open():
		_rebuild_popup_layout()
	queue_redraw()


func set_data(value: Dictionary) -> void:
	data = value
	reduced_effects = bool(value.get("reduced_effects", false))
	var growth: Dictionary = value.get("growth", {}) if value.get("growth") is Dictionary else {}
	var raw_bar: Variant = growth.get("consumable_bar", [])
	var next: Array = ["", "", "", "", "", ""]
	if raw_bar is Array and (raw_bar as Array).size() == SLOT_COUNT:
		next = []
		for entry: Variant in raw_bar:
			next.append(String(entry))
	var changed := next != bindings
	if changed:
		var now := Time.get_ticks_msec()
		for index in SLOT_COUNT:
			if int(bindings.size()) > index and String(bindings[index]) != String(next[index]):
				_spawn_fx(index, "set", _family_accent(String(next[index])))
		bindings = next
	var growth_changed := not is_same(growth, _growth_ref)
	var key := "%s|%s|%s|%s|%s|%s|%s|%s" % [
		str(bindings), value.get("online", false), value.get("alive", false),
		value.get("hp", 0), value.get("travel_cd", 0), value.get("in_combat_lock", false),
		value.get("in_safe_zone", false), value.get("random_allowed", true),
	]
	if changed or growth_changed or key != _data_key:
		_growth_ref = growth
		_data_key = key
		_rebuild_infos()
		_refresh_popup_entries()
	queue_redraw()


func _process(delta: float) -> void:
	if not visible:
		return
	var now := Time.get_ticks_msec()
	if _press_slot >= 0 and not _long_fired and now - _press_time >= LONG_PRESS_MS:
		_long_fired = true
		_open_picker(_press_slot)
		sound_requested.emit("tap")
	for index in SLOT_COUNT:
		var target := 1.0 if (index == hover_slot or index == _press_slot
			or (popup_open() and index == _popup_slot)) else 0.0
		_hover_anim[index] = move_toward(_hover_anim[index], target, delta * 9.0)
	var kept: Array[Dictionary] = []
	for entry in _fx:
		if now - int(entry["start"]) < FX_DURATION_MS:
			kept.append(entry)
	_fx = kept
	queue_redraw()


func _now() -> int:
	return Time.get_ticks_msec()


# ---------------------------------------------------------------------------
# Public queries


func slot_rect(index: int) -> Rect2:
	return Rect2(bar_rect.position + Vector2(BAR_PAD_X + float(index) * (SLOT_SIZE + SLOT_GAP), BAR_PAD_Y),
		Vector2(SLOT_SIZE, SLOT_SIZE))


func popup_open() -> bool:
	return _popup_slot >= 0


func popup_rect() -> Rect2:
	return _popup_rect


func popup_item_rects() -> Array[Rect2]:
	return _popup_item_rects.duplicate()


func popup_clear_rect() -> Rect2:
	return _popup_clear_rect


func popup_entries() -> Array[Dictionary]:
	return _popup_entries.duplicate(true)


func tooltip_visible() -> bool:
	return _tooltip_slot() >= 0


func tooltip_text() -> Dictionary:
	var slot := _tooltip_slot()
	if slot < 0 or slot >= _slot_infos.size():
		return {}
	var info: Dictionary = _slot_infos[slot]
	var status := String(info.get("status_text", ""))
	if _now() < _deny_until and slot == _deny_slot and not _deny_text.is_empty():
		status = _deny_text
	return {
		"title": String(info.get("name", "")),
		"description": String(info.get("description", "")),
		"status": status,
		"slot": slot,
	}


func close_popup() -> bool:
	if not popup_open():
		return false
	_popup_slot = -1
	_popup_entries.clear()
	_popup_item_rects.clear()
	_popup_clear_rect = Rect2()
	_popup_page_rects.clear()
	_popup_hover = -1
	_popup_hover_clear = false
	_popup_hover_page = -1
	queue_redraw()
	return true


func reset_interaction() -> void:
	_press_slot = -1
	_press_finger = -1
	_press_moved = false
	_long_fired = false
	hover_slot = -1
	_info_slot = -1
	_deny_slot = -1
	_deny_until = 0
	_fx.clear()
	close_popup()


func notify_used(item_id: String) -> void:
	if item_id.is_empty():
		return
	for index in SLOT_COUNT:
		if String(bindings[index]) == item_id:
			_spawn_fx(index, "cast", _family_accent(item_id))
			_info_slot = index
			_info_until = _now() + INFO_HOLD_MS
	queue_redraw()


func notify_denied(reason: String, drop: String = "") -> void:
	# Only denials that name a consumable stack bound to the belt are echoed here;
	# skill, travel-panel or pickup denials belong to other HUD surfaces.
	if not visible or drop.is_empty():
		return
	var slot := -1
	for index in SLOT_COUNT:
		var bound := String(bindings[index])
		if bound.is_empty():
			continue
		if bound == drop or String(_slot_infos[index].get("instance", "")) == drop:
			slot = index
			break
	if slot < 0:
		return
	_deny_slot = slot
	_deny_text = UI.denial_text(reason)
	_deny_until = _now() + DENY_HOLD_MS
	_info_slot = slot
	_info_until = _deny_until
	_spawn_fx(slot, "deny", RED_LIGHT)
	queue_redraw()


# ---------------------------------------------------------------------------
# Input (HUD forwards pointer events in HUD coordinates)


func handle_press(point: Vector2, index: int, is_touch: bool) -> bool:
	if not visible:
		return false
	if popup_open():
		if _popup_rect.has_point(point):
			var hit := _popup_button_at(point)
			if hit == "clear":
				_confirm_popup("")
			elif hit == "prev":
				_popup_page = maxi(0, _popup_page - 1)
				_popup_hover = -1
				_rebuild_popup_layout()
				sound_requested.emit("tap")
			elif hit == "next":
				_popup_page = mini(_popup_page_count() - 1, _popup_page + 1)
				_popup_hover = -1
				_rebuild_popup_layout()
				sound_requested.emit("tap")
			elif hit.begins_with("row:"):
				var row := int(hit.trim_prefix("row:"))
				var entry_index := _popup_page * PICKER_MAX_ROWS + row
				if entry_index >= 0 and entry_index < _popup_entries.size():
					_confirm_popup(String(_popup_entries[entry_index]["item"]))
			return true
		close_popup()
		sound_requested.emit("cancel")
		return true
	var slot := _slot_at(point)
	if slot < 0:
		return false
	_press_slot = slot
	_press_finger = index
	_press_start = point
	_press_time = _now()
	_press_moved = false
	_long_fired = false
	if not is_touch:
		hover_slot = slot
	queue_redraw()
	return true


func handle_secondary(point: Vector2) -> bool:
	if not visible or popup_open():
		return popup_open()
	var slot := _slot_at(point)
	if slot < 0:
		return false
	_open_picker(slot)
	sound_requested.emit("tap")
	return true


func handle_release(point: Vector2, index: int) -> bool:
	if _press_slot < 0 or index != _press_finger:
		return false
	var slot := _press_slot
	var cancelled := _long_fired or _press_moved
	_press_slot = -1
	_press_finger = -1
	_long_fired = false
	_press_moved = false
	queue_redraw()
	if cancelled:
		return true
	_activate_slot(slot)
	return true


func handle_drag(point: Vector2, index: int) -> void:
	if _press_slot >= 0 and index == _press_finger and point.distance_to(_press_start) > 16.0:
		_press_moved = true


func cancel_pointer(index: int) -> void:
	if index == _press_finger:
		_press_slot = -1
		_press_finger = -1
		_press_moved = false
		_long_fired = false


func handle_motion(point: Vector2) -> void:
	if not visible:
		return
	if popup_open():
		var new_hover := -1
		var new_clear := false
		var new_page := -1
		if _popup_rect.has_point(point):
			var hit := _popup_button_at(point)
			if hit == "clear":
				new_clear = true
			elif hit == "prev":
				new_page = 0
			elif hit == "next":
				new_page = 1
			elif hit.begins_with("row:"):
				new_hover = int(hit.trim_prefix("row:"))
		if new_hover != _popup_hover or new_clear != _popup_hover_clear or new_page != _popup_hover_page:
			_popup_hover = new_hover
			_popup_hover_clear = new_clear
			_popup_hover_page = new_page
			queue_redraw()
		return
	if _press_slot >= 0 and _press_finger == -1 and point.distance_to(_press_start) > 16.0:
		_press_moved = true
	var slot := _slot_at(point)
	if slot != hover_slot:
		hover_slot = slot
		queue_redraw()


# ---------------------------------------------------------------------------
# Slot logic


func _slot_at(point: Vector2) -> int:
	for index in SLOT_COUNT:
		if slot_rect(index).grow(2.0).has_point(point):
			return index
	return -1


func _item_family(def: Dictionary) -> String:
	var use: Dictionary = def.get("use", {}) if def.get("use") is Dictionary else {}
	var travel := String(use.get("travel", ""))
	if travel == "town":
		return "town"
	if travel == "random":
		return "random"
	if not travel.is_empty():
		return "travel"
	if float(use.get("heal_hp", 0)) > 0.0 or float(use.get("heal_pct", 0)) > 0.0:
		return "heal"
	if float(use.get("xp", 0)) > 0.0:
		return "xp"
	return "other"


func _theme(family: String) -> Dictionary:
	return FAMILY_THEMES.get(family, FAMILY_THEMES["other"])


func _family_accent(item_id: String) -> Color:
	var def: Dictionary = items.get(item_id, {}) if items.get(item_id) is Dictionary else {}
	if def.is_empty():
		return GOLD
	return _theme(_item_family(def))["accent"] as Color


func _is_consumable(def: Dictionary) -> bool:
	if def.is_empty() or String(def.get("kind", "")) != "consumable":
		return false
	var use: Variant = def.get("use", {})
	return use is Dictionary and not (use as Dictionary).is_empty()


func _icon_for(item_id: String, def: Dictionary, family: String) -> Texture2D:
	var slug := item_id.trim_prefix("item.")
	var key := "cons:" + slug
	if _icon_cache.has(key):
		return _icon_cache[key] as Texture2D
	var candidates: Array[String] = ["res://combat/icons/consumables/%s.png" % slug]
	if _is_consumable(def):
		var fallback := String(_theme(family).get("fallback", "fallback_consumable"))
		candidates.append("res://combat/icons/consumables/%s.png" % fallback)
	candidates.append("res://combat/icons/items/%s.svg" % slug)
	var found: Texture2D = null
	for path in candidates:
		if ResourceLoader.exists(path):
			var loaded: Resource = load(path)
			if loaded is Texture2D:
				found = loaded as Texture2D
				break
	_icon_cache[key] = found
	return found


func _bag_stacks(item_id: String) -> Dictionary:
	var growth: Dictionary = data.get("growth", {}) if data.get("growth") is Dictionary else {}
	var bag: Variant = growth.get("bag", [])
	var instance := ""
	var count := 0
	var locked := false
	var stack_count := 0
	if bag is Array:
		for entry: Variant in bag:
			if not entry is Dictionary:
				continue
			if String((entry as Dictionary).get("item", "")) != item_id:
				continue
			stack_count += 1
			if bool((entry as Dictionary).get("locked", false)):
				locked = true
				continue
			var entry_count := maxi(0, int((entry as Dictionary).get("count", 0)))
			if entry_count > 0 and instance.is_empty():
				instance = String((entry as Dictionary).get("id", ""))
			count += entry_count
	return {"count": count, "locked": locked, "instance": instance, "stacks": stack_count}


func _describe_use(use: Dictionary) -> String:
	var travel := String(use.get("travel", ""))
	if travel == "town":
		return "传送回最近驻留的城镇"
	if travel == "random":
		return "随机传送到本图的安全落点"
	if travel == "waypoint":
		return "传送到已点亮的传送阵"
	if not travel.is_empty():
		return "使用后触发传送"
	var heal_hp := int(use.get("heal_hp", 0))
	var heal_pct := int(use.get("heal_pct", 0))
	if heal_hp > 0 and heal_pct > 0:
		return "恢复 %d 点生命与 %d%% 生命上限" % [heal_hp, heal_pct]
	if heal_pct > 0:
		return "恢复 %d%% 生命上限" % heal_pct
	if heal_hp > 0:
		return "恢复 %d 点生命" % heal_hp
	var xp := int(use.get("xp", 0))
	if xp > 0:
		return "获得 %d 点经验" % xp
	return "可使用"


func _slot_info(index: int) -> Dictionary:
	var bound := String(bindings[index]) if index < bindings.size() else ""
	var def: Dictionary = items.get(bound, {}) if items.get(bound) is Dictionary else {}
	var use: Dictionary = def.get("use", {}) if def.get("use") is Dictionary else {}
	var family := _item_family(def) if not def.is_empty() else "other"
	var theme: Dictionary = _theme(family)
	var info := {
		"slot": index, "bound": bound, "def": def, "family": family,
		"accent": theme["accent"] as Color, "fill": theme["fill"] as Color,
		"icon": null, "name": String(def.get("display_name", "")),
		"description": _describe_use(use) if not use.is_empty() else "",
		"count": 0, "locked": false, "instance": "", "usable": false, "reason": "",
		"cooldown_ticks": 0, "cooldown_seconds": 0, "status_text": "", "state": "empty",
	}
	if bound.is_empty():
		return info
	info["icon"] = _icon_for(bound, def, family)
	if not _is_consumable(def):
		info["state"] = "invalid"
		info["reason"] = "not_consumable"
		info["description"] = "仅可装配消耗品"
		info["status_text"] = "不可装配 · 点击更换"
		return info
	var stacks := _bag_stacks(bound)
	info["count"] = int(stacks["count"])
	info["locked"] = bool(stacks["locked"])
	info["instance"] = String(stacks["instance"])
	info["state"] = "bound"
	var reason := ""
	var online := bool(data.get("online", false))
	var alive := bool(data.get("alive", true))
	var has_growth := bool(data.get("has_growth", false))
	var travel := String(use.get("travel", ""))
	var travel_cd := maxi(0, int(data.get("travel_cd", 0)))
	if not online or not has_growth:
		reason = "offline"
	elif not alive:
		reason = "dead"
	elif int(stacks["count"]) <= 0:
		reason = "locked" if bool(stacks["locked"]) else "none"
	elif not travel.is_empty():
		if travel_cd > 0:
			reason = "travel_cooldown"
		elif bool(data.get("in_combat_lock", false)):
			reason = "in_combat"
		elif travel == "random" and bool(data.get("in_safe_zone", false)):
			reason = "forbid_safe_zone"
		elif travel == "random" and not bool(data.get("random_allowed", true)):
			reason = "mode_forbidden"
	elif int(use.get("heal_hp", 0)) > 0 or int(use.get("heal_pct", 0)) > 0:
		if int(data.get("hp", 0)) >= maxi(1, int(data.get("max_hp", 1))):
			reason = "full_hp"
	info["reason"] = reason
	info["usable"] = reason.is_empty()
	if travel_cd > 0 and not travel.is_empty() and int(stacks["count"]) > 0:
		info["cooldown_ticks"] = travel_cd
		info["cooldown_seconds"] = int(ceil(float(travel_cd) * 0.05))
	match reason:
		"":
			info["status_text"] = "持有 ×%d · 点击使用" % int(stacks["count"])
		"none":
			info["status_text"] = "未持有 · 点击装配"
		"locked":
			info["status_text"] = "行囊中已锁定 · 点击装配"
		"offline":
			info["status_text"] = "未连接"
		"travel_cooldown":
			info["status_text"] = "传送冷却中 %ds" % int(ceil(float(maxi(1, travel_cd)) * 0.05))
		_:
			info["status_text"] = UI.denial_text(reason)
	return info


func _rebuild_infos() -> void:
	_slot_infos = []
	for index in SLOT_COUNT:
		_slot_infos.append(_slot_info(index))


# ---------------------------------------------------------------------------
# Actions


func _activate_slot(slot: int) -> void:
	if slot < 0 or slot >= _slot_infos.size():
		return
	var info: Dictionary = _slot_infos[slot]
	if String(info["state"]) == "empty" or String(info["state"]) == "invalid":
		_open_picker(slot)
		sound_requested.emit("tap")
		return
	var now := _now()
	_info_slot = slot
	_info_until = now + INFO_HOLD_MS
	_deny_slot = -1
	if bool(info["usable"]):
		var instance := String(info["instance"])
		var bound := String(info["bound"])
		if instance.is_empty():
			_open_picker(slot)
			sound_requested.emit("tap")
			return
		_spawn_fx(slot, "cast", info["accent"] as Color)
		sound_requested.emit("tap")
		use_requested.emit(instance, bound)
	elif String(info["reason"]) in ["none", "locked"]:
		_open_picker(slot)
		sound_requested.emit("tap")
	else:
		_deny_slot = slot
		_deny_text = UI.denial_text(String(info["reason"]))
		_deny_until = now + DENY_HOLD_MS
		_spawn_fx(slot, "deny", RED_LIGHT)
		sound_requested.emit("cancel")
	queue_redraw()


func _open_picker(slot: int) -> void:
	_press_slot = -1
	_press_finger = -1
	_popup_slot = clampi(slot, 0, SLOT_COUNT - 1)
	_popup_page = 0
	_popup_hover = -1
	_popup_hover_clear = false
	_popup_hover_page = -1
	_refresh_popup_entries()
	if popup_open():
		_rebuild_popup_layout()


func _refresh_popup_entries() -> void:
	if not popup_open():
		return
	var growth: Dictionary = data.get("growth", {}) if data.get("growth") is Dictionary else {}
	var bag: Variant = growth.get("bag", [])
	var seen: Dictionary = {}
	var entries: Array[Dictionary] = []
	if bag is Array:
		for entry: Variant in bag:
			if not entry is Dictionary:
				continue
			var item_id := String((entry as Dictionary).get("item", ""))
			if item_id.is_empty() or seen.has(item_id):
				continue
			var def: Dictionary = items.get(item_id, {}) if items.get(item_id) is Dictionary else {}
			if not _is_consumable(def):
				continue
			seen[item_id] = true
			var stacks := _bag_stacks(item_id)
			var family := _item_family(def)
			entries.append({
				"item": item_id, "name": String(def.get("display_name", item_id)),
				"description": _describe_use(def.get("use", {}) if def.get("use") is Dictionary else {}),
				"count": int(stacks["count"]), "family": family,
				"accent": _theme(family)["accent"] as Color, "fill": _theme(family)["fill"] as Color,
				"icon": _icon_for(item_id, def, family),
			})
	_popup_entries = entries
	_popup_hover = -1
	_popup_hover_clear = false
	var pages := _popup_page_count()
	_popup_page = clampi(_popup_page, 0, maxi(0, pages - 1))
	_rebuild_popup_layout()


func _popup_page_count() -> int:
	return maxi(1, int(ceil(float(_popup_entries.size()) / float(PICKER_MAX_ROWS))))


func _rebuild_popup_layout() -> void:
	_popup_item_rects.clear()
	_popup_clear_rect = Rect2()
	_popup_page_rects.clear()
	if not popup_open():
		_popup_rect = Rect2()
		return
	var page_count := _popup_page_count()
	var start := _popup_page * PICKER_MAX_ROWS
	var rows := mini(PICKER_MAX_ROWS, maxi(0, _popup_entries.size() - start))
	var bound := String(bindings[_popup_slot]) if _popup_slot < bindings.size() else ""
	var show_clear := not bound.is_empty()
	var list_h := float(rows) * (PICKER_ROW + PICKER_GAP)
	if rows == 0:
		list_h = 26.0
	var paging_h := 26.0 if page_count > 1 else 0.0
	var clear_h := 30.0 if show_clear else 0.0
	var height := 32.0 + list_h + paging_h + clear_h + 10.0
	var slot_center := slot_rect(_popup_slot).get_center()
	var x := clampf(slot_center.x - PICKER_WIDTH * 0.5, safe_rect.position.x + 4.0,
		maxf(safe_rect.position.x + 4.0, safe_rect.end.x - PICKER_WIDTH - 4.0))
	var y := bar_rect.position.y - 10.0 - height
	if y < safe_rect.position.y + 4.0:
		y = safe_rect.position.y + 4.0
	_popup_rect = Rect2(Vector2(x, y), Vector2(PICKER_WIDTH, height))
	var cursor_y := y + 32.0
	for row in rows:
		_popup_item_rects.append(Rect2(x + 6.0, cursor_y, PICKER_WIDTH - 12.0, PICKER_ROW))
		cursor_y += PICKER_ROW + PICKER_GAP
	if page_count > 1:
		var half := (PICKER_WIDTH - 12.0 - 6.0) * 0.5
		_popup_page_rects.append(Rect2(x + 6.0, cursor_y, half, 24.0))
		_popup_page_rects.append(Rect2(x + 12.0 + half, cursor_y, half, 24.0))
	cursor_y += paging_h
	if show_clear:
		_popup_clear_rect = Rect2(x + 6.0, cursor_y + 2.0, PICKER_WIDTH - 12.0, 26.0)


func _popup_button_at(point: Vector2) -> String:
	if not popup_open():
		return ""
	for row in _popup_item_rects.size():
		if (_popup_item_rects[row] as Rect2).has_point(point):
			return "row:%d" % row
	for page_button in _popup_page_rects.size():
		if (_popup_page_rects[page_button] as Rect2).has_point(point):
			return "prev" if page_button == 0 else "next"
	if _popup_clear_rect.has_area() and _popup_clear_rect.has_point(point):
		return "clear"
	return ""


func _confirm_popup(item_id: String) -> void:
	var slot := _popup_slot
	close_popup()
	if slot < 0:
		return
	_spawn_fx(slot, "set", _family_accent(item_id))
	sound_requested.emit("tap" if not item_id.is_empty() else "cancel")
	assign_requested.emit(str(slot), item_id)


func _spawn_fx(slot: int, kind: String, tint: Color) -> void:
	_fx.append({"slot": slot, "kind": kind, "start": _now(), "tint": tint})


# ---------------------------------------------------------------------------
# Drawing


func _arc_ribbon(center: Vector2, radius: float, width: float, start_angle: float, end_angle: float,
		color: Color, segments := 28) -> void:
	if end_angle <= start_angle:
		return
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	for index in segments + 1:
		var angle := start_angle + (end_angle - start_angle) * float(index) / float(segments)
		var direction := Vector2(cos(angle), sin(angle))
		inner.append(center + direction * (radius - width * 0.5))
		outer.append(center + direction * (radius + width * 0.5))
	var points := PackedVector2Array()
	for point in outer:
		points.append(point)
	for index in range(inner.size() - 1, -1, -1):
		points.append(inner[index])
	if points.size() >= 3:
		draw_colored_polygon(points, color)


func _draw() -> void:
	if bar_rect.size.x <= 0.0 or _slot_infos.size() != SLOT_COUNT:
		return
	var now := _now()
	_draw_frame(now)
	for index in SLOT_COUNT:
		_draw_slot(index, now)
	_draw_tooltip(now)
	_draw_picker(now)


func _draw_frame(now: int) -> void:
	if not reduced_effects:
		UI.plate(self, Rect2(bar_rect.position + Vector2(0.0, 3.0), bar_rect.size), Color(0.01, 0.015, 0.02, 0.45), Color(0, 0, 0, 0), 14, 0, false)
	UI.plate(self, bar_rect, Color("#0d1216f4"), UI.alpha(BRASS, 0.82), 13, 1, not reduced_effects)
	UI.plate(self, bar_rect.grow(-1.5), Color("#141a1fb0"), UI.alpha(Color("#6b5636"), 0.45), 12, 1, false)
	# Brushed top highlight and small brass end finials frame the belt.
	var top_y := bar_rect.position.y + 2.0
	draw_line(Vector2(bar_rect.position.x + 14.0, top_y), Vector2(bar_rect.end.x - 14.0, top_y),
		UI.alpha(Color("#f6dfa6"), 0.22), 1.0, true)
	var center := bar_rect.get_center()
	UI.glyph(self, "diamond", Rect2(bar_rect.position.x + 1.5, center.y - 4.5, 9.0, 9.0), UI.alpha(GOLD, 0.75))
	UI.glyph(self, "diamond", Rect2(bar_rect.end.x - 10.5, center.y - 4.5, 9.0, 9.0), UI.alpha(GOLD, 0.75))
	for index in SLOT_COUNT - 1:
		var left := slot_rect(index)
		var right := slot_rect(index + 1)
		var gap_center := Vector2((left.end.x + right.position.x) * 0.5, center.y)
		UI.glyph(self, "diamond", Rect2(gap_center - Vector2(3.0, 3.0), Vector2(6.0, 6.0)),
			UI.alpha(BRASS, 0.75))


func _draw_slot(index: int, now: int) -> void:
	var info: Dictionary = _slot_infos[index]
	var hover: float = _hover_anim[index]
	var rect := slot_rect(index)
	var state := String(info["state"])
	var accent: Color = info["accent"] as Color
	var fill: Color = info["fill"] as Color
	var pulse := 0.5 + 0.5 * sin(float(now) * 0.0042 + float(index) * 0.85)
	var offset := Vector2.ZERO
	var tint_override := Color.WHITE
	var shake := Vector2.ZERO
	for entry in _fx:
		if int(entry["slot"]) != index:
			continue
		var t := clampf(float(now - int(entry["start"])) / float(FX_DURATION_MS), 0.0, 1.0)
		if String(entry["kind"]) == "deny":
			shake = Vector2(sin(t * 46.0) * 4.0 * (1.0 - t), 0.0)
			tint_override = Color(1.0, 0.62, 0.55).lerp(Color.WHITE, t)
	var draw_rect := Rect2(rect.position + Vector2(hover * 1.8, hover * 1.6) + shake,
		rect.size + Vector2(hover * 3.6, hover * 3.6))
	var center := draw_rect.get_center()
	var empty := state == "empty"
	var rim := UI.alpha(BRASS, 0.6) if empty else UI.alpha(accent, 0.55)
	if hover > 0.01:
		rim = UI.alpha(GOLD.lerp(accent, 0.35).lightened(0.15), 0.78 + 0.2 * hover)
	if hover > 0.05:
		UI.plate(self, draw_rect.grow(2.5), Color(0, 0, 0, 0), UI.alpha(GOLD, 0.34 * hover), 13, 1, false)
	# Outer forged bezel + inner family well.
	UI.plate(self, draw_rect, Color("#090c0ff6"), rim * tint_override, 11, 1, false)
	var inner := draw_rect.grow(-2.0)
	if empty:
		UI.plate(self, inner, Color("#11161a"), UI.alpha(Color("#3a3730"), 0.7), 9, 1, false)
		UI.glyph(self, "plus", Rect2(center - Vector2(8.0, 8.0), Vector2(16.0, 16.0)),
			UI.alpha(GOLD if hover > 0.2 else MUTED, 0.42 + 0.4 * hover))
	else:
		var well := fill.lerp(Color("#2a333b"), 0.25 * hover)
		UI.plate(self, inner, well, UI.alpha(accent, 0.2 + 0.35 * hover), 9, 1, false)
		if bool(info["usable"]):
			# Soft powered glow: static on low quality, gently breathing otherwise.
			var glow := 0.9 if reduced_effects else (0.55 + 0.45 * pulse)
			draw_circle(center, inner.size.x * 0.42, UI.alpha(accent, 0.10 * glow))
			draw_circle(center, inner.size.x * 0.30, UI.alpha(accent, 0.12 * glow))
			UI.plate(self, inner.grow(0.6), Color(0, 0, 0, 0), UI.alpha(accent, 0.32 + 0.28 * glow), 9, 1, false)
		var texture: Texture2D = info["icon"] as Texture2D
		var icon_rect := draw_rect.grow(-5.0)
		var modulate := Color.WHITE
		var count := int(info["count"])
		if count <= 0:
			modulate = Color(0.72, 0.74, 0.8, 0.42)
		elif not bool(info["usable"]):
			modulate = Color(0.86, 0.86, 0.9, 0.88)
		modulate *= tint_override
		if texture != null:
			draw_texture_rect(texture, icon_rect, false, modulate)
		else:
			UI.glyph(self, "potion" if String(info["family"]) == "heal" else "gem",
				Rect2(center - Vector2(12.0, 12.0), Vector2(24.0, 24.0)), UI.alpha(accent, modulate.a))
		# Count badge: the only digits on the belt, never a text label.
		_draw_count_badge(draw_rect, count, accent, bool(info["usable"]))
		var cd := int(info["cooldown_ticks"])
		if cd > 0:
			var ratio := clampf(float(cd) / 600.0, 0.0, 1.0)
			UI.plate(self, inner, Color("#06090cb8"), UI.alpha(accent, 0.55), 9, 1, false)
			_arc_ribbon(center, SLOT_SIZE * 0.5 - 0.5, 2.2, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - ratio),
				UI.alpha(accent, 0.95), 30)
			UI.text(self, 10, Vector2(center.x - 20.0, center.y + 3.8), "%ds" % int(info["cooldown_seconds"]),
				PAPER, HORIZONTAL_ALIGNMENT_CENTER, 40.0, true, 2)
	# Tap / use pulse.
	for entry in _fx:
		if int(entry["slot"]) != index or String(entry["kind"]) == "deny":
			continue
		var t := clampf(float(now - int(entry["start"])) / float(FX_DURATION_MS), 0.0, 1.0)
		var tint: Color = entry["tint"] as Color
		var kind := String(entry["kind"])
		if kind == "cast":
			draw_arc(center, 21.0 + 16.0 * t, 0.0, TAU, 32, UI.alpha(tint, (1.0 - t) * 0.9), 2.0 + 1.2 * (1.0 - t), true)
			UI.plate(self, draw_rect.grow(2.0 + 4.0 * t), Color(0, 0, 0, 0), UI.alpha(tint, (1.0 - t) * 0.6), 12, 1, false)
		else:
			UI.plate(self, draw_rect.grow(1.0 + 3.0 * t), Color(0, 0, 0, 0), UI.alpha(GOLD, (1.0 - t) * 0.85), 12, 1, false)


func _draw_count_badge(rect: Rect2, count: int, accent: Color, usable: bool) -> void:
	var text := str(count)
	var width := 15.0 if text.length() <= 1 else 19.0
	var badge := Rect2(rect.end.x - width - 1.5, rect.end.y - 13.5, width, 12.5)
	var edge := UI.alpha(accent, 0.7) if usable else UI.alpha(BRASS, 0.55)
	UI.plate(self, badge, Color("#090b0ef2"), edge, 4, 1, false)
	var tint := PAPER if usable else (ASH if count > 0 else MUTED)
	UI.text(self, 9, Vector2(badge.position.x, badge.position.y + 9.6), text, tint,
		HORIZONTAL_ALIGNMENT_CENTER, badge.size.x, true, 1)


func _tooltip_slot() -> int:
	if popup_open():
		return -1
	var now := _now()
	if hover_slot >= 0:
		return hover_slot
	if now < _deny_until and _deny_slot >= 0:
		return _deny_slot
	if _press_slot >= 0:
		return _press_slot
	if _info_slot >= 0 and now < _info_until:
		return _info_slot
	return -1


func _tooltip_layout(slot: int, now: int) -> Dictionary:
	var info: Dictionary = _slot_infos[slot]
	var denied := now < _deny_until and slot == _deny_slot and not _deny_text.is_empty()
	var title := String(info["name"])
	var description := String(info["description"])
	var status := _deny_text if denied else String(info["status_text"])
	var has_status := not status.is_empty()
	if title.is_empty() and String(info["state"]) == "empty":
		return {"rect": Rect2(), "title": "", "description": "", "status": "", "tint": GOLD, "denied": false}
	var height := 58.0 if has_status else 42.0
	var anchor := slot_rect(slot).get_center()
	var x := clampf(anchor.x - TOOLTIP_WIDTH * 0.5, safe_rect.position.x + 4.0,
		maxf(safe_rect.position.x + 4.0, safe_rect.end.x - TOOLTIP_WIDTH - 4.0))
	var y := bar_rect.position.y - height - 12.0
	if y < safe_rect.position.y + 4.0:
		y = bar_rect.position.y + bar_rect.size.y + 12.0
	var tint: Color = info["accent"] as Color
	if denied:
		tint = WARN
	return {
		"rect": Rect2(x, y, TOOLTIP_WIDTH, height), "title": title, "description": description,
		"status": status, "tint": tint, "denied": denied, "anchor": anchor,
		"status_tint": _status_color(info, denied), "icon": info["icon"],
	}


func _status_color(info: Dictionary, denied: bool) -> Color:
	if denied:
		return WARN
	var reason := String(info["reason"])
	if reason.is_empty():
		return GREEN
	if reason in ["travel_cooldown", "in_combat", "forbid_safe_zone", "mode_forbidden", "full_hp"]:
		return WARN
	return ASH


func _draw_tooltip(now: int) -> void:
	var slot := _tooltip_slot()
	if slot < 0:
		return
	var layout := _tooltip_layout(slot, now)
	if (layout["rect"] as Rect2).size.x <= 0.0:
		return
	var card: Rect2 = layout["rect"]
	var tint: Color = layout["tint"] as Color
	var title := _fit(String(layout["title"]), 24)
	UI.plate(self, card, Color("#12100df6"), UI.alpha(tint, 0.72), 8, 1, not reduced_effects)
	UI.plate(self, card.grow(-1.5), Color("#1a1a19a0"), UI.alpha(tint, 0.2), 7, 1, false)
	var icon: Texture2D = layout["icon"] as Texture2D
	var text_x := card.position.x + 10.0
	if icon != null:
		draw_texture_rect(icon, Rect2(card.position.x + 6.0, card.position.y + 4.0, 20.0, 20.0), false)
		text_x = card.position.x + 30.0
	UI.text(self, 11, Vector2(text_x, card.position.y + 18.0), title, tint.lightened(0.25),
		HORIZONTAL_ALIGNMENT_LEFT, card.end.x - text_x - 6.0, true, 2)
	if not String(layout["description"]).is_empty():
		UI.text(self, 9, Vector2(card.position.x + 10.0, card.position.y + 34.0),
			_fit(String(layout["description"]), 26), ASH, HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 20.0)
	if not String(layout["status"]).is_empty():
		var status_color: Color = layout["status_tint"] as Color
		UI.text(self, 9, Vector2(card.position.x + 10.0, card.position.y + 49.0),
			_fit(String(layout["status"]), 26), status_color, HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 20.0, true)
	# Small pointer diamond straddles the card edge aimed at the hovered slot.
	var anchor: Vector2 = layout.get("anchor", card.get_center())
	var arrow_x := clampf(anchor.x, card.position.x + 14.0, card.end.x - 14.0)
	var pointing_down := card.position.y < bar_rect.position.y
	var arrow_y := card.end.y - 1.0 if pointing_down else card.position.y + 1.0
	UI.glyph(self, "diamond", Rect2(arrow_x - 4.5, arrow_y - 4.5, 9.0, 9.0), UI.alpha(tint.lightened(0.25), 0.95))


func _fit(text: String, max_units: int) -> String:
	var units := 0
	for index in text.length():
		var cost := 2 if text.substr(index, 1).unicode_at(0) > 0x2e7f else 1
		if units + cost > max_units:
			return text.substr(0, maxi(0, index - 1)) + "…"
		units += cost
	return text


func _draw_picker(now: int) -> void:
	if not popup_open():
		return
	var card := _popup_rect
	if card.size.x <= 0.0:
		return
	UI.plate(self, card, Color("#0f1418f7"), UI.alpha(GOLD, 0.62), 10, 1, not reduced_effects)
	UI.plate(self, card.grow(-1.5), Color("#161b20b8"), UI.alpha(BRASS, 0.25), 9, 1, false)
	var page_count := _popup_page_count()
	var header_right := "仅限消耗品"
	if page_count > 1:
		header_right = "第 %d/%d 页" % [_popup_page + 1, page_count]
	UI.text(self, 11, Vector2(card.position.x + 12.0, card.position.y + 20.0), "装配消耗品", GOLD,
		HORIZONTAL_ALIGNMENT_LEFT, 120.0, true, 2)
	UI.text(self, 8, Vector2(card.end.x - 86.0, card.position.y + 19.0), header_right, UI.alpha(ASH, 0.75),
		HORIZONTAL_ALIGNMENT_RIGHT, 74.0)
	draw_line(Vector2(card.position.x + 10.0, card.position.y + 27.0),
		Vector2(card.end.x - 10.0, card.position.y + 27.0), UI.alpha(GOLD, 0.28), 1.0, true)
	var start := _popup_page * PICKER_MAX_ROWS
	if _popup_item_rects.is_empty():
		UI.text(self, 10, Vector2(card.position.x + 12.0, card.position.y + 48.0), "行囊中暂无可用消耗品", MUTED,
			HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 24.0)
	else:
		var bound := String(bindings[_popup_slot]) if _popup_slot < bindings.size() else ""
		for row in _popup_item_rects.size():
			var entry_index := start + row
			if entry_index >= _popup_entries.size():
				break
			var entry: Dictionary = _popup_entries[entry_index]
			var rect: Rect2 = _popup_item_rects[row]
			var hovered := _popup_hover == row
			var selected := String(entry["item"]) == bound
			var accent: Color = entry["accent"] as Color
			var fill: Color = entry["fill"] as Color
			var edge := UI.alpha(GOLD, 0.85) if (hovered or selected) else UI.alpha(accent, 0.4)
			UI.plate(self, rect, Color("#1b2228") if not hovered else Color("#26303a"), edge, 7, 1, false)
			var icon_plate := Rect2(rect.position + Vector2(3.0, 3.0), Vector2(34.0, 34.0))
			UI.plate(self, icon_plate, fill, UI.alpha(accent, 0.5), 6, 1, false)
			var texture: Texture2D = entry["icon"] as Texture2D
			if texture != null:
				draw_texture_rect(texture, icon_plate.grow(-3.0), false)
			else:
				UI.glyph(self, "gem", Rect2(icon_plate.get_center() - Vector2(9.0, 9.0), Vector2(18.0, 18.0)), accent)
			var name_x := rect.position.x + 43.0
			UI.text(self, 10, Vector2(name_x, rect.position.y + 16.0), _fit(String(entry["name"]), 18),
				PAPER if hovered or selected else accent.lightened(0.28), HORIZONTAL_ALIGNMENT_LEFT, 118.0, true)
			UI.text(self, 8, Vector2(name_x, rect.position.y + 30.5), _fit(String(entry["description"]), 22),
				ASH, HORIZONTAL_ALIGNMENT_LEFT, 150.0)
			UI.text(self, 10, Vector2(rect.end.x - 44.0, rect.position.y + 22.0), "×%d" % int(entry["count"]),
				GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 38.0, true, 2)
			if selected:
				UI.text(self, 8, Vector2(rect.end.x - 32.0, rect.position.y + 34.0), "当前", TEAL,
					HORIZONTAL_ALIGNMENT_RIGHT, 26.0)
	if page_count > 1 and _popup_page_rects.size() == 2:
		for page_button in 2:
			var rect: Rect2 = _popup_page_rects[page_button]
			var enabled := page_button == 0 and _popup_page > 0 or page_button == 1 and _popup_page < page_count - 1
			var hovered := _popup_hover_page == page_button and enabled
			UI.plate(self, rect, Color("#1a2127"), UI.alpha(GOLD if hovered else BRASS, 0.6 if enabled else 0.25), 6, 1, false)
			UI.glyph(self, "chevron", Rect2(rect.get_center() - Vector2(7.0, 7.0), Vector2(14.0, 14.0)),
				(GOLD if hovered else PAPER) if enabled else UI.alpha(MUTED, 0.4),
				-PI * 0.5 if page_button == 0 else PI * 0.5)
	if _popup_clear_rect.has_area():
		var rect := _popup_clear_rect
		var hovered := _popup_hover_clear
		UI.plate(self, rect, Color("#241a16") if not hovered else Color("#34231c"),
			UI.alpha(WARN, 0.8 if hovered else 0.45), 6, 1, false)
		UI.text(self, 10, Vector2(rect.position.x, rect.position.y + 17.5), "移除该槽", WARN if hovered else ASH,
			HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, true)
