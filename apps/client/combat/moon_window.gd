extends RefCounted

# Layout and paint use the same safe-area transform. Inventory data and all
# mutation requests stay in CombatBag and the server-authoritative HUD.
const UI = preload("res://combat/combat_ui.gd")
const PASS = preload("res://combat/moon/pass.webp")
const ARMS = preload("res://combat/moon/arms.webp")
const ARM_IDS := [
	"bogfang_cleaver",
	"bogmaw_greatclub",
	"cinderpick_maul",
	"crown_moonspine",
	"cryptbone_blade",
	"eclipse_shardblade",
	"eclipse_warblade",
	"emberbrand_sword",
	"erinys_moonblade",
	"frostfeather_saber",
	"frostroc_talon",
	"glacier_greatsword",
	"gravewarden_axe",
	"karon_forgehammer",
	"kaz_fangblade",
	"lily_reaper",
	"lost_moonspine",
	"magma_heart_axe",
	"morgen_moonscythe",
	"moss_iron_spear",
	"serla_tidescepter",
	"voidfang_glaive",
	"yselin_frostscythe",
	"embertear_pendant",
	"return_scroll"
]
const GEAR = preload("res://combat/moon/gear.webp")
const TRIM = preload("res://combat/moon/trim.webp")
const PLUM = preload("res://combat/moon/plum.webp")
const TABS := ["basic", "special", "fashion", "attributes"]
const LABELS := ["基础", "特殊", "外观", "属性"]
const DOLL := [
	"helmet",
	"armor",
	"bracelet_1",
	"ring_1",
	"belt",
	"boots",
	"necklace",
	"pendant",
	"bracelet_2",
	"ring_2",
	"medal",
	"weapon"
]
const SPECIAL := [
	["异戒", "special_ring", 12, 2, 18, 77, 64],
	["神兵传承", "legacy", 14, 1, 167, 77, 64],
	["神器", "artifact", 15, 1, 257, 77, 64],
	["世界印章", "seal", 16, 1, 348, 77, 64],
	["魂骨", "soul_bone", 17, 6, 29, 176, 66],
	["命兽", "beast", 23, 3, 28, 271, 65],
	["文明遗器", "relic", 26, 3, 238, 271, 65],
	["古代铭文", "rune", 29, 4, 56, 372, 76],
]
const INK := Color("#091529")
const LINE := Color("#9f8a68")
const WHITE := Color("#fff0d1")
const GOODS := {
	"health_potion": 37,
	"greater_potion": 43,
	"night_tome": 50,
	"moon_shard": 49,
	"ember_dust": 44,
	"random_scroll": 56,
	"emberforged_plate": 52,
	"emberforged_helm": 41,
	"embersignet_ring": 36
}
const HUNT_TABS := ["赤潮", "长夜守誓", "潮汐咏者", "首领专属"]
const HUNT_SETS := ["set.redwake", "set.nightguard", "set.tidecall", ""]
const HUNT_RANKS := ["base", "t9", "t10", "perfect"]
const HUNT_LABELS := ["初铸", "蚀刻", "星铸", "极境"]
var hunting := false
var hunt_details := false
var hunt_tab := 0
var hunt_rank := 0
var hunt_piece := 0
var hunt_confirm := ""
var hunt_until := 0
var section := "bag"
var expanded := false
var return_page := ""
var fashion_page := 0
var stat_page := 0
var unfolded := {"base": true}
var origin := Vector2.ZERO
var s := 1.0
var font := SystemFont.new()


func _init() -> void:
	font.font_names = PackedStringArray(["Noto Serif CJK SC", "Songti SC", "SimSun", "Microsoft YaHei"])
	font.font_weight = 650


func reset(target: String) -> void:
	hunting = false
	hunt_details = false
	hunt_confirm = ""
	return_page = ""
	section = "basic" if target == "status" else target
	expanded = false
	fashion_page = 0
	stat_page = 0
	unfolded = {"base": true}


func has_preview() -> bool:
	return section in ["basic", "fashion"]


func box(x: float, y: float, w: float, h: float) -> Rect2:
	return Rect2(origin + Vector2(x, y) * s, Vector2(w, h) * s)


func row(x: float, y: float, w: float, h: float, count: int, gap := 0.0) -> Array[Rect2]:
	var result: Array[Rect2] = []
	for i in count:
		result.append(box(x + i * (w + gap), y, w, h))
	return result


func layout(b, start: Vector2, factor: float) -> Dictionary:
	origin = start
	s = factor
	var r := {"panel": box(0, 0, 444, 534), "close": box(392, 4, 46, 44)}
	if section != "bag":
		r.main_tabs = row(10, 468, 106, 53, 4)
		r.preview_inner = box(84, 86, 276, 320) if section == "basic" else box(91, 51, 262, 240)
		r.slot_rows = []
		for slot in b.SLOT_ORDER:
			var i := DOLL.find(slot)
			r.slot_rows.append(box(30 if i < 6 else 358, 60 + i % 6 * 66, 56, 56))
		r.special = []
		for group in SPECIAL:
			for i in group[3]:
				var offset := 48 if group[1] == "rune" and i >= 2 else 0
				r.special.append(box(group[4] + i * group[6] + offset, group[5] + 16, 55, 55))
		r.categories = row(12, 295, 105, 36, 4)
		r.fashion_items = row(24, 336, 72, 76, 5, 9)
		r.prev = box(45, 415, 44, 40)
		r.next = box(151, 415, 44, 40)
		r.apply = box(249, 417, 149, 34)
		r.show = box(17, 54, 68, 32)
		r.stats = []
		for i in 10:
			r.stats.append(box(24, 58 + i * 35, 396, 35))
		return r
	var full: bool = expanded or b.salvage_mode or b.split_mode
	if b.salvage_mode:
		salvage_layout(r)
		if not b.salvage_rules_open:
			r.panel = box(-450, 0, 894, 534)
		return r
	r.back = box(135, 4, 167, 42)
	var x := -450 if full else 0
	if full:
		r.panel = box(-450, 0, 894, 534)
	r.tabs = row(x + 12, 49, 84, 42, 5)
	r.slots = []
	for i in 24:
		r.slots.append(box(x + 18 + i % 6 * 69, 96 + floori(i / 6.0) * 62, 60, 60))
	r.capacity = box(x + 16, 346, 140, 38)
	r.target = box(17, 166, 250, 40)
	r.pager_prev = box(x + 158, 346, 44, 38)
	r.pager_next = box(x + 258, 346, 44, 38)
	r.sort_all = box(x + 321, 346, 107, 36)
	r.card = box(16, 388, 412, 78)
	r.detail_icon = box(25, 396, 62, 62)
	r.action_primary = box(18, 474, 116, 40)
	r.equip = r.action_primary
	r.action_enhance = box(143, 474, 98, 40)
	r.action_salvage = box(250, 474, 101, 40)
	r.more = box(360, 474, 66, 40)
	r.expand = Rect2()
	r.salvage_toggle = Rect2()
	r.quality_chips = []
	for key in ["slot_filter", "level_filter", "sort_button", "action_lock", "action_split", "action_discard"]:
		r[key] = Rect2()
	if full:
		r.salvage_toggle = box(14, 8, 90, 32)
		r.more = box(312, 7, 78, 34)
		r.quality_chips = row(17, 64, 98, 40, 4, 6)
		r.slot_filter = box(17, 114, 126, 40)
		r.level_filter = box(151, 114, 126, 40)
		r.sort_button = box(285, 114, 139, 40)
		r.expand = box(-420, 453, 382, 44)
		r.reset_filters = box(275, 166, 149, 40)
	return r


func salvage_layout(r: Dictionary) -> void:
	r.salvage_toggle = box(12, 6, 92, 36)
	r.salvage_type = box(14, 57, 110, 38)
	r.salvage_quality = box(130, 57, 94, 38)
	r.salvage_level = box(230, 57, 90, 38)
	r.salvage_sort = box(326, 57, 104, 38)
	r.slots = []
	for i in 24:
		r.slots.append(box(18 + i % 6 * 69, 104 + floori(i / 6.0) * 60, 57, 57))
	r.capacity = box(16, 346, 211, 38)
	r.salvage_prev = box(260, 346, 46, 38)
	r.salvage_next = box(382, 346, 46, 38)
	r.salvage_safe = box(16, 391, 164, 42)
	r.salvage_all = box(188, 391, 146, 42)
	r.salvage_clear = box(342, 391, 86, 42)
	r.salvage_auto = box(16, 473, 412, 43)
	r.salvage_confirm = box(-434, 471, 410, 45)
	r.review_prev = box(-193, 6, 46, 36)
	r.review_next = box(-73, 6, 46, 36)
	r.review_rows = []
	for i in 6:
		r.review_rows.append(box(-434, 56 + i * 52, 410, 49))
	r.rules_toggle = box(24, 96, 396, 42)
	r.auto_rarity_chips = []
	for i in 3:
		r.auto_rarity_chips.append(box(24 + i * 136, 170, 124, 34))
	r.auto_slot_chips = []
	for i in 10:
		r.auto_slot_chips.append(box(24 + i % 5 * 80, 238 + floori(i / 5.0) * 40, 70, 34))
	r.rules_cancel = box(24, 480, 156, 40)
	r.rules_save = box(190, 480, 230, 40)


func label(
	b, rect: Rect2, value: String, px := 16, tint := WHITE, align := HORIZONTAL_ALIGNMENT_CENTER
) -> void:
	var size := maxi(9, roundi(px * s))
	if font.get_string_size(value, align, -1, size).x > rect.size.x:
		size = maxi(9, floori(size * rect.size.x / font.get_string_size(value, align, -1, size).x))
	var baseline := (
		rect.position + Vector2(0, (rect.size.y - font.get_height(size)) * 0.5 + font.get_ascent(size))
	)
	b.draw_string_outline(font, baseline, value, align, rect.size.x, size, 1, Color(tint, 0.57))
	b.draw_string(font, baseline, value, align, rect.size.x, size, tint)


func button(b, rect: Rect2, value: String, style := 0, px := 16) -> void:
	# Keep the sculpted corners at their original aspect; stretch only the centre.
	var y: int = [188, 128, 68][style]
	var w := minf(rect.size.x * 0.46, rect.size.y * 0.7)
	var pad := rect.size.y * 0.06
	var dest := rect.grow_individual(pad, pad, pad, pad)
	var left := Rect2(dest.position, Vector2(w, dest.size.y))
	var right := Rect2(dest.position + Vector2(dest.size.x - w, 0), left.size)
	b.draw_texture_rect_region(TRIM, left, Rect2(0, y, 38, 55))
	b.draw_texture_rect_region(TRIM, right, Rect2(41, y, 38, 55))
	b.draw_texture_rect_region(
		TRIM,
		Rect2(left.end.x - 0.4, dest.position.y, right.position.x - left.end.x + 0.8, dest.size.y),
		Rect2(33, y, 4, 55)
	)
	label(b, rect, value, px)


func rule(b, y: float) -> void:
	b.draw_line(box(13, y, 0, 0).position, box(431, y, 0, 0).position, Color("#c6ad7a88"), s)


func paint(b, r: Dictionary) -> void:
	UI.plate(b, r.panel, INK, LINE, 18, 1)
	UI.plate(b, r.panel.grow(-3 * s), Color.TRANSPARENT, Color("#897451"), 16, 1, false)
	if hunting:
		paint_hunt(b)
		return
	if r.panel.size.x > 445 * s:
		b.draw_line(box(-4, 10, 0, 0).position, box(-4, 524, 0, 0).position, LINE, s)
		b.draw_line(box(-436, 48, 0, 0).position, box(-18, 48, 0, 0).position, LINE, s)
	var title := "背包" if section == "bag" else "角色"
	if section == "bag" and b.salvage_mode:
		title = "自动回收" if b.salvage_rules_open else "装备回收"
	elif section == "bag" and expanded:
		title = "筛选与详情"
	elif not return_page.is_empty():
		title = "‹ 角色"
	label(b, box(152, 3, 140, 45), title, 25)
	for side in [-1, 1]:
		if expanded or b.split_mode or b.salvage_mode:
			break
		var center := box(222 + side * 87, 26, 0, 0).position
		b.draw_line(center - Vector2(28, 0) * s, center + Vector2(28, 0) * s, LINE, s)
		b.draw_polyline(
			PackedVector2Array(
				[
					center + Vector2(-8, 0) * s,
					center - Vector2(0, 4) * s,
					center + Vector2(8, 0) * s,
					center + Vector2(0, 4) * s,
					center + Vector2(-8, 0) * s
				]
			),
			UI.GOLD,
			s,
			true
		)
	if not (expanded or b.salvage_mode or b.split_mode):
		if section != "bag" or b.exchanges.is_empty():
			b.draw_texture_rect_region(TRIM, box(4, 4, 81, 43), Rect2(1, 1, 120, 63))
		if section != "bag":
			b.draw_texture_rect_region(TRIM, box(5, 507, 54, 23), Rect2(129, 26, 69, 30))
	b.draw_texture_rect_region(TRIM, box(395, 5, 44, 43), Rect2(147, 81, 67, 64))
	rule(b, 48)
	if section == "bag":
		paint_bag(b, r)
		return
	var image := box(6, 49, 432, 244 if section == "fashion" else 412)
	if section == "fashion":
		# Preserve the moon's aspect in the wider wardrobe preview.
		b.draw_texture_rect_region(PASS, box(6, 49, 144, 244), Rect2(0, 0, 242, 790))
		b.draw_texture_rect_region(PASS, box(150, 49, 124, 244), Rect2(242, 0, 402, 790))
		b.draw_texture_rect_region(PASS, box(274, 49, 164, 244), Rect2(644, 0, 252, 790))
	else:
		b.draw_texture_rect_region(PASS, image, Rect2(0, 0, 896, 822))
	if has_preview():
		b.draw_set_transform(
			box(236, 397 if section == "basic" else 279, 0, 0).position, 0, Vector2(1, 0.17) * s
		)
		for i in 8:
			b.draw_circle(Vector2.ZERO, 62 - i * 5, Color("#040b1830"))
		b.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if section in ["special", "attributes"]:
		b.draw_rect(image, Color("#051225d6"))
	match section:
		"basic":
			for i in b.SLOT_ORDER.size():
				var slot: String = b.SLOT_ORDER[i]
				var entry: Dictionary = b._equipped_entry(slot)
				if entry.is_empty():
					icon(b, r.slot_rows[i], DOLL.find(slot), LINE, false, true)
				else:
					item(b, r.slot_rows[i], entry)
		"special":
			paint_special(b, r)
		"fashion":
			paint_fashion(b, r)
		"attributes":
			paint_stats(b, r)
	rule(b, 462)
	for i in 4:
		var rect: Rect2 = r.main_tabs[i]
		if section == TABS[i]:
			button(b, rect.grow(-6 * s), LABELS[i], 2, 19)
		else:
			label(b, rect, LABELS[i], 19)


func icon(b, rect: Rect2, index: int, edge: Color, active := false, empty := false) -> void:
	if active:
		UI.plate(b, rect.grow(3 * s), Color("#ed9b423b"), Color("#efac4b88"), 7, 1, false)
	UI.plate(b, rect, INK, Color("#ffe29e") if active else edge, 6, 2 if active else 1, false)
	if index >= 64:
		var id := index - 64
		var tile := Rect2(1 + 128 * (id % 5), 1 + 128 * floori(id / 5.0), 126, 126)
		b.draw_texture_rect_region(ARMS, rect.grow(-4 * s), tile)
		return
	var source := Rect2(2 + 96 * (index % 8), 2 + 96 * floori(index / 8.0), 92, 92)
	b.draw_texture_rect_region(
		GEAR, rect.grow(-3 * s), source, Color(0.78, 0.84, 0.94, 0.64) if empty else Color.WHITE
	)


func item(b, rect: Rect2, entry: Dictionary, active := false) -> void:
	var d: Dictionary = b._item_def(entry)
	var slug := String(entry.get("item", "")).trim_prefix("item.")
	var slot := String(d.get("slot", ""))
	var index := DOLL.find(slot)
	if slot == "ring":
		index = 9 if slug.contains("moon") else 3
	if slot == "bracelet":
		index = 2
	if slot == "weapon":
		index = 33 if slug.contains("axe") else (40 if slug.contains("sword") else 39)
	if GOODS.has(slug):
		index = GOODS[slug]
	if ARM_IDS.has(slug):
		index = 64 + ARM_IDS.find(slug)
	for group in SPECIAL:
		if slot == group[1]:
			index = group[2]
	var edge := UI.rarity_color(d.get("rarity", "common"))
	if index >= 0:
		icon(b, rect, index, edge, active)
	else:
		UI.plate(b, rect, INK, UI.GOLD if active else edge, 6, 2 if active else 1, false)
		if not UI.item_icon(b, "item." + slug, rect.grow(-4 * s)):
			UI.glyph(b, b._fallback_glyph(d), rect.grow(-7 * s), edge)


func paint_special(b, r: Dictionary) -> void:
	for y in [155, 253, 349]:
		rule(b, y)
	for group in SPECIAL:
		var x: float = group[4]
		var width: float = (group[3] - 1) * group[6] + 55
		if group[1] == "rune":
			width += 48
		label(b, box(x + width / 2 - 55, group[5] - 14, 110, 28), group[0], 15, WHITE)
	for i in 21:
		var rect: Rect2 = r.special[i]
		if i in [17, 19]:
			b.draw_line(rect.get_center(), r.special[i + 1].get_center(), UI.GOLD, 2 * s)
		var slot := special_slot(i)
		var owned: bool = (
			not String(b._growth().get("artifact", "")).is_empty()
			if slot == "artifact"
			else not b._equipped_entry(slot).is_empty()
		)
		icon(b, rect, i + 12, LINE, owned, not owned)


func special_slot(index: int) -> String:
	for group in SPECIAL:
		var offset: int = index + 12 - group[2]
		if offset >= 0 and offset < group[3]:
			return "artifact" if group[1] == "artifact" else "%s_%d" % [group[1], offset + 1]
	return ""


func inspect_slot(b, slot: String) -> void:
	var entry: Dictionary = b._equipped_entry(slot)
	var category: String = b.categories.get(slot, "")
	if entry.is_empty():
		var has_candidate := false
		for candidate in b._bag():
			if b._slot_compatible(candidate, slot) and not b._is_equipped(candidate.id):
				has_candidate = true
				break
		if not has_candidate:
			b.show_toast(b._slot_label(slot) + " · 暂无可穿戴物品")
			return
		b.filter_slot = category
		b.selected_id = ""
		b._sync_selected_index()
		b._refresh_view()
		b._ensure_selected_visible()
	else:
		b._select_instance(entry.id)
	b.selected_slot = slot
	return_page = section
	section = "bag"
	expanded = not entry.is_empty()
	b._layout_preview()


const STYLES := ["armor", "weapon", "helmet", "boots"]


func collection(b) -> Array:
	var cp = b._character_panel
	var values: Array = cp._fashion_items(b, cp.fashion_slot)
	values.push_front({"id": ""})
	fashion_page = clampi(fashion_page, 0, ceili(values.size() / 5.0) - 1)
	return values


func paint_fashion(b, r: Dictionary) -> void:
	var cp = b._character_panel
	var values := collection(b)
	button(b, r.show, "隐藏" if b._growth().get("fashion_show", true) else "显示", 0, 14)
	for i in 4:
		var text: String = b._slot_label(STYLES[i])
		if STYLES[i] == cp.fashion_slot:
			button(b, r.categories[i].grow(-3 * s), text, 1, 15)
		else:
			label(b, r.categories[i], text)
	for i in 5:
		var at := i + fashion_page * 5
		if at >= values.size():
			break
		var id: String = values[at].id
		var chosen: bool = cp.fashion_choice_set and cp.fashion_choice == id
		if id.is_empty():
			UI.plate(b, r.fashion_items[i], INK, UI.GOLD if chosen else LINE, 6, 2 if chosen else 1, false)
			label(b, r.fashion_items[i], "默认")
		else:
			item(b, r.fashion_items[i], {"item": id}, chosen)
	pager(b, r.prev, r.next, fashion_page, ceili(values.size() / 5.0))
	button(b, r.apply, "应用外观", 1)


func stats(b) -> Array:
	var cp = b._character_panel
	var result := []
	for g in cp._groups(b):
		var defs: Array = cp._group_stats(b, g.key)
		if defs.is_empty() and g.key == "base":
			for key in ["max_hp", "max_mp", "attack", "defense"]:
				defs.append(
					{
						"key": key,
						"label": {"max_hp": "生命", "max_mp": "法力", "attack": "攻击", "defense": "防御"}[key]
					}
				)
		if defs.is_empty():
			continue
		result.append({"group": g.key, "label": g.label})
		if unfolded.has(g.key):
			for d in defs:
				result.append({"stat": d, "label": d.label})
	stat_page = clampi(stat_page, 0, maxi(0, ceili(result.size() / 10.0) - 1))
	return result


func paint_stats(b, r: Dictionary) -> void:
	var entries := stats(b)
	var cp = b._character_panel
	for i in 10:
		var at := i + stat_page * 10
		if at >= entries.size():
			break
		var line: Dictionary = entries[at]
		var rect: Rect2 = r.stats[i]
		if line.has("group"):
			b.draw_rect(rect, Color("#081225aa"))
			label(b, rect, " ◇  " + line.label, 17, UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
			label(
				b, rect, "−  " if unfolded.has(line.group) else "+  ", 18, UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT
			)
		else:
			var value: String = cp._format_stat(line.stat, cp._stat_value(b, line.stat.key))
			if line.stat.key == "max_hp":
				value = str(b.self_state.get("hp", 0)) + "/" + str(b.self_state.get("max_hp", value))
			if line.stat.key == "max_mp" and b.self_state.has("mp"):
				value = str(b.self_state.mp) + "/" + str(b.self_state.get("max_mp", value))
			var symbol: String = (
				{"max_hp": "plus", "max_mp": "potion", "attack": "sword", "defense": "shield"}
				. get(line.stat.key, "diamond")
			)
			UI.glyph(b, symbol, Rect2(rect.position + Vector2(15, 9) * s, Vector2(16, 16) * s), UI.GOLD)
			label(b, rect, "       " + line.label, 15, WHITE, HORIZONTAL_ALIGNMENT_LEFT)
			label(b, rect, value + "   ", 15, WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
		b.draw_line(Vector2(rect.position.x, rect.end.y), rect.end, Color("#bca68055"), s)
	pager(b, r.prev, r.next, stat_page, ceili(entries.size() / 10.0))
	button(b, r.apply, "属性来源", 0, 15)


func pager(b, left: Rect2, right: Rect2, page: int, total: int) -> void:
	label(b, left, "‹", 24, WHITE if page > 0 else LINE)
	label(b, right, "›", 24, WHITE if page + 1 < total else LINE)
	label(
		b,
		Rect2(Vector2(left.end.x, left.position.y), Vector2(right.position.x - left.end.x, left.size.y)),
		"%d/%d" % [page + 1, total],
		14
	)


func option(options: Array, key: String) -> String:
	for pair in options:
		if pair[0] == key:
			return pair[1]
	return ""


func paint_bag(b, r: Dictionary) -> void:
	if b.salvage_mode:
		return
	if not b.exchanges.is_empty() and not (expanded or b.split_mode):
		button(b, box(12, 6, 88, 36), "猎铸", 1, 16)
	if expanded or b.split_mode:
		label(b, box(-426, 2, 400, 45), "背包", 24)
		UI.plate(b, box(-434, 396, 410, 116), Color("#091422"), LINE, 6, 1, false)
		label(b, box(-420, 403, 188, 40), "金币  %d" % b._currency("gold"), 17, UI.GOLD)
		label(b, box(-224, 403, 188, 40), "月华  %d" % b._currency("moon_essence"), 17, WHITE)
	for i in 5:
		var tab: Rect2 = r.tabs[i]
		var active: bool = b.KIND_TABS[i][0] == b.filter_kind
		if active:
			b.draw_rect(tab, Color("#d6ae6030"))
		label(b, tab, b.KIND_TABS[i][1], 17, UI.GOLD if active else WHITE)
		if active:
			b.draw_line(tab.end - Vector2(tab.size.x - 7 * s, 0), tab.end - Vector2(7 * s, 0), UI.GOLD, 2 * s)
	for i in r.slots.size():
		var rect: Rect2 = r.slots[i]
		var entry: Dictionary = b._entry_at_cell(i)
		if entry.is_empty():
			UI.plate(b, rect, Color("#0e1b2c"), Color("#455164"), 5, 1, false)
			if i + b.page * b.PAGE_SIZE >= b.capacity:
				label(b, rect, "未扩容", 12, UI.MUTED)
		else:
			item(
				b,
				rect,
				entry,
				b.selected_id == entry.id
			)
			b._draw_cell_badges(entry, b._item_def(entry), rect, s)
			if b._entry_new(entry) and not b.is_upgrade_entry(entry):
				b.draw_circle(rect.position + Vector2(5, 5) * s, 3 * s, UI.RED_LIGHT)
	var used: int = b._bag_item_count()
	label(b, r.capacity, "容量  %d/%d" % [used, b.capacity], 15, UI.RED_LIGHT if used >= b.capacity else WHITE)
	var bar := Rect2(r.capacity.position + Vector2(6, 34) * s, Vector2(128, 3) * s)
	b.draw_rect(bar, LINE)
	bar.size.x *= clampf(float(used) / maxi(1, b.capacity), 0, 1)
	b.draw_rect(bar, UI.RED_LIGHT if used >= b.capacity else UI.GOLD)
	pager(b, r.pager_prev, r.pager_next, b.page, b._pager_count())
	button(b, r.sort_all, "整理", 1, 15)
	if expanded or b.split_mode:
		button(b, r.more, "收起", 0, 14)
		button(b, r.salvage_toggle, "批量回收", 0, 14)
		if not r.quality_chips.is_empty():
			for i in 4:
				button(
					b,
					r.quality_chips[i],
					"全部品质" if i == 0 else b.QUALITY_FILTERS[i][1],
					2 if b.filter_quality == b.QUALITY_FILTERS[i][0] else 0,
					13
				)
			button(
				b, r.slot_filter, "部位" if b.filter_slot == "all" else b._category_label(b.filter_slot), 0, 13
			)
			button(b, r.level_filter, option(b.LEVEL_FILTERS, b.filter_level), 0, 13)
			button(b, r.sort_button, "排序 · " + option(b.SORT_OPTIONS, b.sort_key), 0, 14)
			var cost: Dictionary = b._expand_cost()
			var step: int = b.rules_bag_expand.get("step", 0)
			button(
				b, r.expand, "扩容 +%d   " % step + b._format_cost(cost) if not cost.is_empty() else "已达扩容上限", 0, 14
			)
			button(b, r.reset_filters, "重置筛选", 0, 15)
			var targets := compatible(b)
			if targets.size() > 1 and not b._is_equipped(b.selected_id):
				button(
					b,
					r.target,
					"穿戴部位  ·  " + b._slot_label(b._target_slot_for(b._selected_entry())) + "   ›",
					0,
					15
				)
			else:
				label(b, r.target, "筛选结果  %d 件" % b._view_cache.size(), 15)
		return
	var e: Dictionary = b._selected_entry()
	var d: Dictionary = b._item_def(e)
	UI.plate(b, r.card, Color("#0d192a"), LINE, 6, 1, false)
	for i in 24:
		b.draw_texture_rect_region(
			PLUM,
			box(297 + i * 5, 391, 5.1, 71),
			Rect2(i * 7.625, 0, 7.625, 93),
			Color(1, 1, 1, minf(1, i / 9.0))
		)
	if e.is_empty():
		label(b, r.card, "暂无物品" if b._view_cache.is_empty() else "选择物品查看详情", 15)
	else:
		item(b, r.detail_icon, e)
		var rarity: String = d.get("rarity", "common")
		var kind: String = b._item_kind(d)
		label(
			b,
			box(97, 390, 300, 26),
			d.get("display_name", ""),
			18,
			UI.rarity_color(rarity),
			HORIZONTAL_ALIGNMENT_LEFT
		)
		var desc: String = b.KIND_LABELS.get(kind, "物品")
		var info: String = b._use_effect_text(d) if kind == "consumable" else "数量  %d" % b._entry_count(e)
		if kind == "equipment":
			desc += " · T%d · Lv.%d" % [d.get("tier", 1), d.get("level_req", 1)]
			var totals: Array = b._entry_totals(e)
			var i := totals.find(totals.max())
			var delta: int = b._compare_info(e, d).delta[i]
			info = "%s  %d" % [b.UPGRADE_STAT_LABELS[i], totals[i]]
			if delta != 0:
				label(
					b,
					box(194, 434, 110, 27),
					("↑" if delta > 0 else "↓") + str(absi(delta)),
					17,
					UI.GREEN if delta > 0 else UI.RED_LIGHT,
					HORIZONTAL_ALIGNMENT_LEFT
				)
		label(
			b,
			box(97, 415, 220, 19),
			UI.rarity_label(rarity) + " · " + desc,
			13,
			UI.ASH,
			HORIZONTAL_ALIGNMENT_LEFT
		)
		label(b, box(97, 434, 210, 27), info, 16, WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	var action: String = b._primary_action()
	button(b, r.action_primary, {"equip": "穿戴", "unequip": "卸下", "use": "使用"}.get(action, "详情"), 1, 18)
	button(b, r.action_enhance, "强化" if b._is_equipment(d) else "详情")
	button(b, r.action_salvage, "回收")
	button(b, r.more, "筛选", 2 if b.filter_quality != "all" or b.filter_slot != "all" or b.filter_level != "all" else 0, 15)


func compatible(b) -> Array:
	var targets := []
	var entry: Dictionary = b._selected_entry()
	for key in b.categories:
		if b._slot_compatible(entry, key):
			targets.append(key)
	return targets


func tap(b, point: Vector2, r: Dictionary) -> bool:
	var cp = b._character_panel
	if not r.panel.has_point(point):
		return true
	if section == "bag" and b.salvage_mode:
		if r.close.has_point(point):
			return false
		return b._handle_salvage_tap(point, r)
	if hunting:
		hunt_tap(b, point)
		return true
	if section == "bag" and not b.exchanges.is_empty() and not (expanded or b.salvage_mode or b.split_mode) and box(12, 6, 88, 36).has_point(point):
		hunting = true
		hunt_confirm = ""
		return true
	if r.close.has_point(point):
		return false
	if section == "bag":
		if not return_page.is_empty() and r.back.has_point(point):
			b.open_panel(b.self_state, return_page)
			return true
		if (
			r.more.has_point(point)
			or (
				not expanded
				and not b.salvage_mode
				and not b.split_mode
				and (
					r.card.has_point(point)
					or (r.action_primary.has_point(point) and b._primary_action() == "disabled")
				)
			)
		):
			expanded = not (expanded or b.salvage_mode or b.split_mode)
			b.salvage_mode = false
			b.salvage_selection.clear()
			b.split_mode = false
			b._disarm_confirms()
			b.sound_requested.emit("tap")
			return true
		if expanded and r.reset_filters.has_point(point):
			b.filter_kind = "all"
			b.filter_quality = "all"
			b.filter_slot = "all"
			b.filter_level = "all"
			b.page = 0
			b._disarm_confirms()
			b._refresh_view()
			b._ensure_selected_visible()
			b.sound_requested.emit("tap")
			return true
		if expanded and not b.split_mode and r.target.has_point(point):
			var targets := compatible(b)
			if targets.size() > 1 and not b._is_equipped(b.selected_id):
				var at := targets.find(b._target_slot_for(b._selected_entry()))
				b.selected_slot = targets[(at + 1) % targets.size()]
				b._disarm_confirms()
				b.sound_requested.emit("tap")
			return true
		if r.salvage_toggle.has_point(point):
			return false
		if not expanded and not b.salvage_mode and not b.split_mode:
			if r.action_primary.has_point(point):
				b._handle_primary()
			elif r.action_salvage.has_point(point):
				b._handle_salvage()
			elif r.action_enhance.has_point(point):
				if b._is_equipment(b._item_def(b._selected_entry())):
					b._handle_enhance()
				else:
					expanded = true
			else:
				return false
			return true
		return false
	for i in 4:
		if r.main_tabs[i].has_point(point):
			section = TABS[i]
			b.sound_requested.emit("tap")
			b.toast_clear()
			b._layout_preview()
			b._sync_preview(true)
			return true
	match section:
		"basic":
			for i in r.slot_rows.size():
				if not r.slot_rows[i].has_point(point):
					continue
				inspect_slot(b, b.SLOT_ORDER[i])
				break
		"special":
			for i in 21:
				if not r.special[i].has_point(point):
					continue
				if i == 3:
					cp.main_tab = "growth"
					cp.growth_subtab = "artifact"
					b._layout_preview()
				else:
					inspect_slot(b, special_slot(i))
		"fashion":
			var values := collection(b)
			if r.show.has_point(point):
				b.fashion_show_requested.emit(not b._growth().get("fashion_show", true))
			if r.prev.has_point(point):
				fashion_page = maxi(0, fashion_page - 1)
			if r.next.has_point(point):
				fashion_page = mini(ceili(values.size() / 5.0) - 1, fashion_page + 1)
			for i in 4:
				if r.categories[i].has_point(point):
					cp.fashion_slot = STYLES[i]
					cp.fashion_choice_set = false
					fashion_page = 0
			for i in 5:
				var at := fashion_page * 5 + i
				if r.fashion_items[i].has_point(point) and at < values.size():
					cp.fashion_choice = values[at].id
					cp.fashion_choice_set = true
			if r.apply.has_point(point):
				if cp.fashion_choice_set:
					b.fashion_requested.emit(cp.fashion_slot, cp.fashion_choice)
				else:
					b.show_toast("请先选择外观")
			b._sync_preview(true)
		"attributes":
			var entries := stats(b)
			for i in 10:
				var at := stat_page * 10 + i
				if at >= entries.size() or not r.stats[i].has_point(point):
					continue
				var line: Dictionary = entries[at]
				if line.has("group"):
					if unfolded.has(line.group):
						unfolded.erase(line.group)
					else:
						unfolded[line.group] = true
				else:
					b.show_toast(cp._source_summary(b, line.stat.key))
			if r.prev.has_point(point):
				stat_page = maxi(0, stat_page - 1)
			if r.next.has_point(point):
				stat_page = mini(ceili(entries.size() / 10.0) - 1, stat_page + 1)
			if r.apply.has_point(point):
				cp.main_tab = "stats"
				b._layout_preview()
	return true


func hunt_choices(b) -> Array[String]:
	var result: Array[String] = []
	var rank: String = "exclusive" if hunt_tab == 3 else HUNT_RANKS[hunt_rank]
	for id: String in b.exchanges:
		if b.exchanges[id].rank == rank and b.items[id].get("set_id", "") == HUNT_SETS[hunt_tab]:
			result.append(id)
	result.sort_custom(func(a: String, other: String) -> bool:
		if hunt_tab == 3:
			return b.exchanges[a].map < b.exchanges[other].map
		return b.items[a].level_req < b.items[other].level_req)
	return result


func hunt_cell(index: int) -> Rect2:
	return box(15 + (index % 3) * 140, 151 + floori(index / 3.0) * 42, 134, 38)


func hunt_track_button() -> Rect2:
	return box(300, 365, 129, 30)


func hunt_track_label(b, id: String) -> String:
	var hunt: Dictionary = b._growth().get("hunt", {}) if b._growth().get("hunt") is Dictionary else {}
	if hunt.is_empty():
		return "追踪此目标"
	var current := String(hunt.get("target", ""))
	var automatic := bool(hunt.get("auto", true))
	if current == id:
		return "锁定此目标" if automatic else "恢复自动追踪"
	return "追踪此目标"


func hunt_route_text(hunt: Dictionary) -> String:
	var labels: Array[String] = []
	var chain: Variant = hunt.get("chain", [])
	if chain is Array:
		for step: Variant in chain:
			if step is Dictionary:
				labels.append(String((step as Dictionary).get("rank_label", "")))
	return " → ".join(labels)


func hunt_block(b, id: String) -> String:
	var r: Dictionary = b.exchanges[id]
	if not b.alive:
		return "倒地时无法铸造"
	if b._growth().get("level", 1) < b.items[id].level_req:
		return "需要等级 %d" % b.items[id].level_req
	if r.previous != "":
		var old: Dictionary = b._equipped_entry(r.slot)
		if old.get("item", "") != r.previous:
			return "需先穿戴 · " + String(b.items[r.previous].display_name)
		if old.get("locked", false):
			return "请先解锁当前装备"
	elif b._bag().size() >= b.capacity:
		return "背包已满"
	if b._currency(r.seal) < r.marks:
		return "还需 %d 枚印记" % (r.marks - b._currency(r.seal))
	if b._currency("gold") < r.gold or b._currency("moon_essence") < r.moon:
		return "金币或月华不足"
	return ""


func paint_hunt(b) -> void:
	button(b, box(12, 6, 88, 36), "‹ 背包", 0, 15)
	label(b, box(108, 4, 228, 40), "烬月 · 猎铸", 22, UI.GOLD)
	if hunt_tab != 3:
		button(b, box(344, 6, 88, 36), "选部位" if hunt_details else "套装效果", 0, 14)
	for i in 4:
		button(b, box(15 + i * 105, 52, 99, 40), HUNT_TABS[i], 2 if i == hunt_tab else 0, 16)
		if hunt_tab != 3:
			button(b, box(15 + i * 105, 100, 99, 38), HUNT_LABELS[i], 1 if i == hunt_rank else 0, 15)
	if hunt_tab == 3:
		label(b, box(15, 98, 414, 44), "满级后击杀首领额外掉落 · 固定词缀 · 仅限主槽", 15, UI.GOLD)
	var choices := hunt_choices(b)
	if hunt_details and hunt_tab != 3:
		var family: String = HUNT_SETS[hunt_tab]
		var lines: PackedStringArray = b._set_bonus_summary(family, 8).split(" / ")
		for i in lines.size():
			label(b, box(18, 149 + i * 40, 408, 38), lines[i], 16, UI.GOLD if i == 2 else WHITE)
	else:
		paint_hunt_cells(b, choices)
	if choices.is_empty():
		return
	var id := choices[hunt_piece]
	var r: Dictionary = b.exchanges[id]
	var gear: Dictionary = b.items[id]
	rule(b, 279)
	item(b, box(23, 285, 50, 50), {"item": id})
	label(b, box(79, 283, 346, 30), "%s   T%d · Lv.%d" % [gear.display_name, gear.tier, gear.level_req], 19, UI.GOLD)
	label(b, box(79, 313, 346, 24), "攻击 +%d     防御 +%d     生命 +%d" % [gear.attack_bonus, gear.defense_bonus, gear.max_hp_bonus], 15)
	var hint := ""
	match r.rank:
		"exclusive": hint = gear.unique_effect.description
		"base":
			hint = String(r.source) + "掉落"
		"perfect": hint = "原位升阶 · 保留强化，原词缀提升至上限"
		_: hint = "原位升阶 · 保留强化，重新随机词缀"
	label(b, box(15, 338, 414, 26), hint, 15)
	var hunt: Dictionary = b._growth().get("hunt", {}) if b._growth().get("hunt") is Dictionary else {}
	var tracked := String(hunt.get("target", "")) == id
	if tracked:
		if r.rank == "base":
			hint = "当前猎约 · 印记可兑换保底；初铸仅由普通掉落产出"
		elif bool(hunt.get("direct_drop", false)):
			hint = "当前猎约 · 已开启本升阶独立直掉判定（非必出）"
		else:
			hint = "当前猎约 · 完成前置后开启本升阶独立直掉（非必出）"
		label(b, box(15, 338, 414, 26), hint, 15, UI.GOLD)
	label(b, box(15, 368, 278, 28), "%s · %s" % [r.location, r.name], 15, UI.GOLD)
	button(b, hunt_track_button(), hunt_track_label(b, id), 1 if tracked else 0, 13)
	var track := box(26, 400, 392, 4)
	b.draw_rect(track, LINE)
	track.size.x *= minf(1.0, float(b._currency(r.seal)) / r.marks)
	b.draw_rect(track, UI.GOLD)
	label(b, box(15, 413, 414, 28), "金币 %d / %d     月华 %d / %d" % [b._currency("gold"), r.gold, b._currency("moon_essence"), r.moon], 15)
	var blocked := hunt_block(b, id)
	var armed := hunt_confirm == id and Time.get_ticks_msec() < hunt_until
	var action := "确认消耗并铸造" if armed else "铸造 · " + String(gear.display_name)
	button(b, box(36, 450, 372, 47), action if blocked.is_empty() else blocked, 1 if blocked.is_empty() else 0, 17)
	var footer_note := "参与击杀并存活在首领附近，每次获得一枚对应印记"
	if tracked:
		var route := hunt_route_text(hunt)
		var kills := int(hunt.get("kills_left", maxi(0, r.marks - b._currency(r.seal))))
		if bool(hunt.get("complete", false)):
			var next_name := String(hunt.get("next_name", ""))
			footer_note = ("本阶已成 · " + route) if next_name.is_empty() \
				else ("本阶已成 · 下一步：" + next_name)
		else:
			footer_note = "%s · 距印记兑换 %d 次" % [route, kills]
	label(b, box(14, 498, 416, 28), footer_note, 13)


func paint_hunt_cells(b, choices: Array[String]) -> void:
	var hunt: Dictionary = b._growth().get("hunt", {}) if b._growth().get("hunt") is Dictionary else {}
	var tracked := String(hunt.get("target", ""))
	for i in choices.size():
		var gear: Dictionary = b.items[choices[i]]
		var title: String = gear.display_name if hunt_tab == 3 else b._slot_label(b.exchanges[choices[i]].slot)
		button(b, hunt_cell(i), title, 2 if hunt_piece == i else (1 if choices[i] == tracked else 0), 15)


func hunt_tap(b, point: Vector2) -> void:
	if box(0, 0, 108, 49).has_point(point):
		hunt_details = false
		hunting = false
		return
	if hunt_tab != 3 and box(344, 6, 88, 36).has_point(point):
		hunt_details = not hunt_details
		hunt_confirm = ""
		return
	var choices := hunt_choices(b)
	if not choices.is_empty() and hunt_track_button().has_point(point):
		var id := choices[hunt_piece]
		if b.alive:
			var hunt: Dictionary = b._growth().get("hunt", {}) if b._growth().get("hunt") is Dictionary else {}
			var current := String(hunt.get("target", ""))
			var automatic := bool(hunt.get("auto", true))
			b.hunt_target_requested.emit("" if current == id and not automatic else id)
		hunt_confirm = ""
		return
	if box(36, 450, 372, 47).has_point(point) and not choices.is_empty():
		var id := choices[hunt_piece]
		if not hunt_block(b, id).is_empty():
			return
		if hunt_confirm == id and Time.get_ticks_msec() < hunt_until:
			hunt_confirm = ""
			b.exchange_requested.emit(id)
		else:
			hunt_confirm = id
			hunt_until = Time.get_ticks_msec() + 5000
		return
	hunt_confirm = ""
	for i in 4:
		if box(15 + i * 105, 52, 99, 40).has_point(point):
			hunt_details = false
			hunt_tab = i
			hunt_piece = 0
			return
		if hunt_tab != 3 and box(15 + i * 105, 100, 99, 38).has_point(point):
			hunt_rank = i
			return
	if hunt_details:
		return
	for i in choices.size():
		if hunt_cell(i).has_point(point):
			hunt_piece = i
			return
