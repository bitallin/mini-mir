extends Control

signal equip_requested(item_id: String)
signal discard_requested(item_id: String)
signal sound_requested(clip: String)
signal closed

const UI = preload("res://combat/combat_ui.gd")
const PANEL_SIZE := Vector2(592, 364)
const SLOT_SIZE := Vector2(81, 84)
const SLOT_COLUMNS := 3
const SLOT_ORIGIN := Vector2(22, 98)
const SLOT_STEP := Vector2(89, 93)

var items: Dictionary = {}
var capacity := 6
var safe_area := Rect2()
var self_state: Dictionary = {}
var selected := 0
var confirm_discard := false
var alive := true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	z_index = 20


func configure(catalog: Dictionary, bag_capacity: int) -> void:
	items = catalog
	capacity = clampi(bag_capacity, 1, 6)
	queue_redraw()


func set_safe_area(area: Rect2) -> void:
	if safe_area != area:
		safe_area = area
		queue_redraw()


func set_state(state: Dictionary) -> void:
	var previous_id := _selected_id()
	self_state = state
	var growth: Dictionary = state.get("growth", {})
	alive = bool(state.get("alive", true))
	var bag: Array = growth.get("bag", [])
	if bag.is_empty():
		selected = 0
	else:
		selected = clampi(selected, 0, bag.size() - 1)
	if _selected_id() != previous_id:
		confirm_discard = false
	if visible:
		queue_redraw()


func open_panel(state: Dictionary) -> void:
	self_state = state
	confirm_discard = false
	alive = bool(state.get("alive", true))
	var growth: Dictionary = state.get("growth", {})
	var bag: Array = growth.get("bag", [])
	selected = 0
	for index in bag.size():
		if String(bag[index].get("id", "")) == String(growth.get("equipped", "")):
			selected = index
			break
	visible = true
	queue_redraw()


func close_panel(play_sound := true) -> void:
	if not visible:
		return
	visible = false
	confirm_discard = false
	if play_sound:
		sound_requested.emit("cancel")
	closed.emit()
	queue_redraw()


func is_open() -> bool:
	return visible


func _panel_rect() -> Rect2:
	var area := safe_area if safe_area.has_area() else Rect2(Vector2.ZERO, size)
	var origin := area.position + (area.size - PANEL_SIZE) * 0.5
	return Rect2(origin.floor(), PANEL_SIZE)


func layout_rects() -> Dictionary:
	var panel := _panel_rect()
	var slots: Array[Rect2] = []
	for index in capacity:
		var column := index % SLOT_COLUMNS
		var row := int(index / float(SLOT_COLUMNS))
		slots.append(Rect2(panel.position + SLOT_ORIGIN + Vector2(column * SLOT_STEP.x, row * SLOT_STEP.y), SLOT_SIZE))
	var card := Rect2(panel.position + Vector2(303, 70), Vector2(268, 276))
	return {
		"panel": panel,
		"slots": slots,
		"close": Rect2(panel.position + Vector2(538, 6), Vector2(46, 44)),
		"card": card,
		"equip": Rect2(card.position + Vector2(31, 192), Vector2(206, 40)),
		"discard": Rect2(card.position + Vector2(31, 240), Vector2(206, 32)),
	}


func _selected_entry() -> Dictionary:
	var growth: Dictionary = self_state.get("growth", {})
	var bag: Array = growth.get("bag", [])
	if selected < 0 or selected >= bag.size():
		return {}
	return bag[selected]


func _selected_id() -> String:
	return String(_selected_entry().get("id", ""))


func _item_def(entry: Dictionary) -> Dictionary:
	return items.get(String(entry.get("item", "")), {})


func _equipped_entry() -> Dictionary:
	var growth: Dictionary = self_state.get("growth", {})
	var bag: Array = growth.get("bag", [])
	for entry in bag:
		if String(entry.get("id", "")) == String(growth.get("equipped", "")):
			return entry
	return {}


func can_equip() -> bool:
	var growth: Dictionary = self_state.get("growth", {})
	var entry := _selected_entry()
	return alive and not entry.is_empty() and String(entry.get("id", "")) != String(growth.get("equipped", ""))


func can_discard() -> bool:
	var growth: Dictionary = self_state.get("growth", {})
	var entry := _selected_entry()
	if not alive or entry.is_empty():
		return false
	if String(entry.get("id", "")) == String(growth.get("equipped", "")):
		return false
	var definition := _item_def(entry)
	return not bool(definition.get("starter", false))


func handle_tap(point: Vector2) -> bool:
	if not visible:
		return false
	var rects := layout_rects()
	if (rects["close"] as Rect2).has_point(point):
		close_panel()
		return true
	if (rects["equip"] as Rect2).has_point(point):
		if can_equip():
			confirm_discard = false
			sound_requested.emit("tap")
			equip_requested.emit(String(_selected_entry().get("id", "")))
		else:
			sound_requested.emit("cancel")
		queue_redraw()
		return true
	if (rects["discard"] as Rect2).has_point(point):
		if not can_discard():
			sound_requested.emit("cancel")
			queue_redraw()
			return true
		if not confirm_discard:
			confirm_discard = true
			sound_requested.emit("tap")
		else:
			confirm_discard = false
			sound_requested.emit("tap")
			discard_requested.emit(String(_selected_entry().get("id", "")))
		queue_redraw()
		return true
	var bag: Array = self_state.get("growth", {}).get("bag", [])
	var slots: Array = rects["slots"]
	for index in slots.size():
		if (slots[index] as Rect2).has_point(point):
			if index >= bag.size():
				sound_requested.emit("cancel")
				return true
			if selected != index:
				selected = index
				confirm_discard = false
				sound_requested.emit("tap")
				queue_redraw()
			return true
	return true


func _draw() -> void:
	if not visible:
		return
	var panel := _panel_rect()
	var rects := layout_rects()
	var growth: Dictionary = self_state.get("growth", {})
	var bag: Array = growth.get("bag", [])
	var equipped_id := String(growth.get("equipped", ""))
	var slots: Array = rects["slots"]
	var card: Rect2 = rects["card"]
	var equip_rect: Rect2 = rects["equip"]
	var discard_rect: Rect2 = rects["discard"]
	var entry := _selected_entry()
	var definition := _item_def(entry) if not entry.is_empty() else {}
	var rarity := String(definition.get("rarity", "common"))
	var active := not entry.is_empty() and String(entry.get("id", "")) == equipped_id
	var starter := bool(definition.get("starter", false))
	var equip_enabled := can_equip()
	var discard_enabled := can_discard()
	var active_def := _item_def(_equipped_entry())
	# Shapes first so flat plates and rectangles batch together.
	draw_rect(Rect2(Vector2.ZERO, size), Color("#06060ac4"))
	UI.plate(self, panel, Color("#17151c"), UI.BRASS, 8, 2, false)
	draw_rect(Rect2(panel.position + Vector2(18, 54), Vector2(556, 1)), Color("#725737"))
	UI.plate(self, rects["close"], Color("#1b1c22"), UI.alpha(UI.BRASS, 0.75), 6, 1, false)
	for index in slots.size():
		var slot_rect: Rect2 = slots[index]
		var filled := index < bag.size()
		var slot_entry: Dictionary = bag[index] if filled else {}
		var slot_def := _item_def(slot_entry) if filled else {}
		var slot_rarity := String(slot_def.get("rarity", "common"))
		var tint := UI.rarity_color(slot_rarity)
		var edge := UI.PAPER if index == selected else (UI.alpha(tint, 0.75) if filled else Color("#3d3740"))
		var fill := Color("#20232b")
		if filled and slot_rarity == "epic":
			fill = Color("#231b33")
		elif filled and slot_rarity == "rare":
			fill = Color("#1c2632")
		elif filled:
			fill = Color("#23252a")
		if index == selected:
			fill = Color("#2c2a2f")
		UI.plate(self, slot_rect, fill if filled else Color("#100f16"), edge, 5, 2 if index == selected else 1, false)
	UI.plate(self, card, Color("#100f16"), Color("#55422f"), 6, 1, false)
	UI.plate(self, equip_rect, Color("#73362c") if equip_enabled else Color("#242328"),
		UI.GOLD if equip_enabled else Color("#5a5148"), 6, 1, false)
	var discard_fill := Color("#3b2420") if confirm_discard else (Color("#1f2026") if discard_enabled else Color("#19191e"))
	UI.plate(self, discard_rect, discard_fill,
		UI.RED_LIGHT if confirm_discard else (Color("#6b5a4c") if discard_enabled else Color("#343136")), 6, 1, false)
	# Textures grouped by atlas: crest, common weapons, rare weapons, epic weapons, seals.
	UI.crest(self, panel.position + Vector2(34, 28), 18.0)
	var common_icons: Array[Dictionary] = []
	var rare_icons: Array[Dictionary] = []
	var epic_icons: Array[Dictionary] = []
	var common_seals: Array[Dictionary] = []
	var rare_seals: Array[Dictionary] = []
	var epic_seals: Array[Dictionary] = []
	for index in slots.size():
		if index >= bag.size():
			break
		var slot_rect: Rect2 = slots[index]
		var slot_entry: Dictionary = bag[index]
		var slot_def := _item_def(slot_entry)
		var slot_rarity := String(slot_def.get("rarity", "common"))
		var icon := {"rect": Rect2(slot_rect.position + Vector2(9, 3), Vector2(64, 64)),
			"item": String(slot_entry.get("item", ""))}
		if slot_rarity == "epic":
			epic_icons.append(icon)
			epic_seals.append({"center": slot_rect.position + Vector2(67, 15), "radius": 7.5})
		elif slot_rarity == "rare":
			rare_icons.append(icon)
			rare_seals.append({"center": slot_rect.position + Vector2(67, 15), "radius": 7.5})
		else:
			common_icons.append(icon)
	if not entry.is_empty():
		var detail_icon := {"rect": Rect2(card.position + Vector2(89, 6), Vector2(90, 90)),
			"item": String(entry.get("item", ""))}
		if rarity == "epic":
			epic_icons.append(detail_icon)
			epic_seals.append({"center": card.position + Vector2(206, 28), "radius": 12.0})
		elif rarity == "rare":
			rare_icons.append(detail_icon)
			rare_seals.append({"center": card.position + Vector2(206, 28), "radius": 12.0})
		else:
			common_icons.append(detail_icon)
			common_seals.append({"center": card.position + Vector2(206, 28), "radius": 12.0})
	for icon in common_icons:
		UI.weapon_icon(self, icon["rect"], "common")
	for icon in rare_icons:
		UI.weapon_icon(self, icon["rect"], "rare")
	for icon in epic_icons:
		UI.weapon_icon(self, icon["rect"], "epic")
	for seal in common_seals:
		UI.quality_seal(self, seal["center"], float(seal["radius"]), "common")
	for seal in rare_seals:
		UI.quality_seal(self, seal["center"], float(seal["radius"]), "rare")
	for seal in epic_seals:
		UI.quality_seal(self, seal["center"], float(seal["radius"]), "epic")
	# Text runs grouped by font size/weight to keep batching tight.
	var texts: Array[Dictionary] = []
	_queue_text(texts, 18, panel.position + Vector2(60, 35), "行囊 · 武器   %d/%d" % [bag.size(), capacity],
		UI.PAPER, HORIZONTAL_ALIGNMENT_LEFT, -1.0, true)
	_queue_text(texts, 15, panel.position + Vector2(288, 34),
		"Lv.%d · 攻击 %d" % [int(growth.get("level", 1)), int(growth.get("attack", 0))],
		UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 236.0, true)
	_queue_text(texts, 22, panel.position + Vector2(538, 37), "×", UI.PAPER, HORIZONTAL_ALIGNMENT_CENTER, 46.0)
	for index in slots.size():
		if index >= bag.size():
			break
		var slot_rect: Rect2 = slots[index]
		var slot_entry: Dictionary = bag[index]
		var slot_def := _item_def(slot_entry)
		var slot_rarity := String(slot_def.get("rarity", "common"))
		var tint := UI.rarity_color(slot_rarity)
		if String(slot_entry.get("id", "")) == equipped_id:
			_queue_text(texts, 11, slot_rect.position + Vector2(4, 15), "穿戴", UI.GREEN,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, true, 2)
		_queue_text(texts, 11, slot_rect.position + Vector2(0, 77),
			"攻击 +%d" % int(slot_def.get("attack_bonus", 0)),
			tint if slot_rarity != "common" else UI.PAPER, HORIZONTAL_ALIGNMENT_CENTER, slot_rect.size.x, true)
	_queue_text(texts, 13, panel.position + Vector2(22, 298),
		"穿戴中  %s  ·  攻击 %d" % [String(active_def.get("display_name", "—")), int(growth.get("attack", 0))], UI.PAPER)
	if entry.is_empty():
		_queue_text(texts, 13, card.position + Vector2(0, 150), "行囊为空", UI.MUTED,
			HORIZONTAL_ALIGNMENT_CENTER, card.size.x)
	else:
		_queue_text(texts, 18, card.position + Vector2(0, 118),
			"%s · %s" % [UI.rarity_label(rarity), String(definition.get("display_name", "武器"))],
			UI.rarity_color(rarity), HORIZONTAL_ALIGNMENT_CENTER, card.size.x, true)
		var bonus := int(definition.get("attack_bonus", 0))
		var description := "初始武器" if starter else ("传说武器" if rarity == "epic" else ("稀有武器" if rarity == "rare" else "普通武器"))
		_queue_text(texts, 13, card.position + Vector2(0, 142),
			"攻击 +%d · %s" % [bonus, description], UI.PAPER, HORIZONTAL_ALIGNMENT_CENTER, card.size.x)
		var current_bonus := int(active_def.get("attack_bonus", 0))
		var delta := bonus - current_bonus
		var delta_text := "当前穿戴"
		var delta_tint := UI.ASH
		if not active:
			delta_text = "攻击 %+d  （%d → %d）" % [delta, int(growth.get("attack", 0)), int(growth.get("attack", 0)) + delta]
			delta_tint = UI.GREEN if delta > 0 else (UI.RED_LIGHT if delta < 0 else UI.ASH)
		_queue_text(texts, 13, card.position + Vector2(0, 166), delta_text, delta_tint,
			HORIZONTAL_ALIGNMENT_CENTER, card.size.x, true)
		var equip_label := "穿 戴" if equip_enabled else ("已 穿 戴" if active else "暂不可穿戴")
		_queue_text(texts, 15, equip_rect.position + Vector2(0, 26), equip_label,
			UI.PAPER if equip_enabled else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, 206.0, true)
		var discard_label := "丢 弃"
		if starter:
			discard_label = "初始武器 · 无法丢弃"
		elif active:
			discard_label = "已穿戴 · 无法丢弃"
		elif confirm_discard:
			discard_label = "确认丢弃？再次点击"
		_queue_text(texts, 13, discard_rect.position + Vector2(0, 21), discard_label,
			UI.RED_LIGHT if confirm_discard else (UI.ASH if discard_enabled else UI.MUTED),
			HORIZONTAL_ALIGNMENT_CENTER, 206.0, true)
	texts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a["bold"]) != bool(b["bold"]):
			return not bool(a["bold"]) and bool(b["bold"])
		if int(a["outline"]) != int(b["outline"]):
			return int(a["outline"]) < int(b["outline"])
		return int(a["size"]) < int(b["size"])
	)
	for item in texts:
		UI.text(self, int(item["size"]), item["pos"], String(item["value"]), item["tint"],
			int(item["align"]), float(item["width"]), bool(item["bold"]), int(item["outline"]))


func _queue_text(queue: Array[Dictionary], font_size: int, pos: Vector2, value: String, tint: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, bold := false, outline := 0) -> void:
	if value.is_empty():
		return
	queue.append({
		"size": font_size, "pos": pos, "value": value, "tint": tint, "align": align,
		"width": width, "bold": bold, "outline": outline,
	})
