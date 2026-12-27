extends RefCounted

# Shared palette, typography and vector marks for the formal combat HUD and bag.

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
const RARE := Color("#82cdff")
const EPIC := Color("#d7a1ff")
const GREEN := Color("#9bd68a")

const ICON_COMMON := preload("res://combat/icons/weapon_common.svg")
const ICON_RARE := preload("res://combat/icons/weapon_rare.svg")
const ICON_EPIC := preload("res://combat/icons/weapon_epic.svg")
const SEAL_COMMON := preload("res://combat/icons/seal_common.svg")
const SEAL_RARE := preload("res://combat/icons/seal_rare.svg")
const SEAL_EPIC := preload("res://combat/icons/seal_epic.svg")
const CREST_LEAF := preload("res://combat/icons/crest_leaf.svg")
const BAG_ICON := preload("res://combat/icons/bag_icon.svg")

static var _fonts: Dictionary = {}
static var _boxes: Dictionary = {}
static var _item_icons: Dictionary = {}


static func item_texture(item_id: String) -> Texture2D:
	var slug := item_id.trim_prefix("item.")
	if not _item_icons.has(slug):
		# Rendered 3D icons take precedence over the flat vector fallbacks.
		var texture: Texture2D = null
		for path in ["res://combat/icons/consumables/" + slug + ".png", "res://combat/icons/items/" + slug + ".svg"]:
			if ResourceLoader.exists(path):
				var loaded: Resource = load(path)
				if loaded is Texture2D:
					texture = loaded as Texture2D
					break
		_item_icons[slug] = texture
	return _item_icons[slug] as Texture2D


static func item_icon(canvas: CanvasItem, item_id: String, rect: Rect2, tint := Color.WHITE) -> bool:
	var texture := item_texture(item_id)
	if texture == null:
		return false
	canvas.draw_texture_rect(texture, rect, false, tint)
	return true


static func fonts() -> Dictionary:
	if _fonts.is_empty():
		for weight in [500, 700]:
			var font := SystemFont.new()
			font.font_names = PackedStringArray(["Noto Sans CJK SC", "PingFang SC", "Microsoft YaHei", "WenQuanYi Micro Hei"])
			font.font_weight = weight
			font.allow_system_fallback = true
			_fonts[weight] = font
	return _fonts


static func box(fill: Color, edge: Color, radius := 7, border := 1, shadow := true) -> StyleBoxFlat:
	var key := "%s|%s|%d|%d|%s" % [fill.to_html(), edge.to_html(), radius, border, shadow]
	if _boxes.has(key):
		return _boxes[key]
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
	_boxes[key] = style
	return style


static func plate(canvas: CanvasItem, rect: Rect2, fill: Color, edge: Color, radius := 7, border := 1, shadow := true) -> void:
	canvas.draw_style_box(box(fill, edge, radius, border, shadow), rect)


static func text(canvas: CanvasItem, font_size: int, pos: Vector2, value: String, tint: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, bold := false, outline := 0) -> void:
	if value.is_empty():
		return
	var font: Font = fonts()[700 if bold else 500]
	if outline > 0:
		canvas.draw_string_outline(font, pos, value, align, width, font_size, outline, Color(OUTLINE, 0.88))
	canvas.draw_string(font, pos, value, align, width, font_size, tint)


static func alpha(base: Color, value: float) -> Color:
	return Color(base.r, base.g, base.b, value)


static func rarity_color(rarity: String) -> Color:
	if rarity == "epic":
		return EPIC
	return RARE if rarity == "rare" else ASH


static func rarity_label(rarity: String) -> String:
	if rarity == "epic":
		return "史诗"
	return "稀有" if rarity == "rare" else "普通"


static func rarity_fill(rarity: String) -> Color:
	if rarity == "epic":
		return Color("#1e1830")
	return Color("#17202b") if rarity == "rare" else Color("#141a1de6")


static func denial_text(reason: String) -> String:
	match reason:
		"":
			return "营地内无法战斗"
		"too_far":
			return "距离过远"
		"not_owner":
			return "归属他人"
		"bag_full":
			return "行囊已满"
		"drop_gone":
			return "已被拾取"
		"not_owned":
			return "未持有该武器"
		"protected":
			return "初始武器无法丢弃"
		"equipped":
			return "已穿戴武器无法丢弃"
		"wrong_slot":
			return "装备部位不符"
		"not_equipped":
			return "该装备未穿戴"
		"dead":
			return "倒地时无法操作"
		"busy":
			return "正在拾取中"
		"request_conflict":
			return "请求冲突"
		"cooldown":
			return "战技冷却中"
		"casting":
			return "正在行动"
		"unknown_skill":
			return "尚未掌握该战技"
		"unknown_npc":
			return "此处无人回应"
		"unknown_portal":
			return "此处没有传送门"
		"level_too_low":
			return "等级不足"
		"portal_unavailable":
			return "传送门暂不可用"
		"duel_active":
			return "决斗进行中"
		"auto_active":
			return "自动战斗中，请先停止自动"
		"invalid_target":
			return "目标无效"
		"safe_zone":
			return "营地内无法决斗"
		"world_full":
			return "目标地图已满"
		"full_hp":
			return "生命已满"
		"locked":
			return "物品已锁定"
		"not_equipment":
			return "该物品不是装备"
		"not_stackable":
			return "该物品无法堆叠"
		"invalid_count":
			return "数量无效"
		"invalid_items":
			return "回收列表无效"
		"invalid_request":
			return "请求无效"
		"perfect_protected":
			return "极品装备受保护"
		"not_enhanceable":
			return "该装备无法强化"
		"enhance_cap":
			return "强化已达上限"
		"insufficient_gold":
			return "金币不足"
		"insufficient_currency":
			return "货币不足"
		"insufficient_items":
			return "材料不足"
		"max_capacity":
			return "行囊已达最大容量"
		"max_level":
			return "已达最大等级"
		"salvage_unavailable":
			return "当前区域无法回收"
		"not_consumable":
			return "该物品无法使用"
		"not_learned":
			return "尚未学习该技能"
		"passive_skill":
			return "被动技能无法主动施放"
		"not_enough_mana":
			return "法力不足"
		"already_learned":
			return "已学会该技能"
		"insufficient_points":
			return "可用点数不足"
		"invalid_slot":
			return "快捷栏位无效"
		"unknown_title":
			return "未知称号"
		"title_locked":
			return "称号尚未解锁"
		"unknown_talent":
			return "未知天赋"
		"prerequisite":
			return "前置天赋未解锁"
		"no_talents":
			return "尚未投入天赋"
		"unknown_guild":
			return "未知行会"
		"not_in_safe_zone":
			return "仅限营地内操作"
		"unknown_artifact":
			return "未知神器"
		"unknown_action":
			return "无法执行"
		"unreachable":
			return "无法抵达该处"
		"no_teleport_zone":
			return "禁传区域无法传送"
		"in_combat":
			return "战斗中无法传送"
		"travel_cooldown":
			return "传送冷却中"
		"travel_cost":
			return "金币不足"
		"missing_item":
			return "缺少传送卷轴"
		"waypoint_locked":
			return "传送阵尚未点亮"
		"unknown_waypoint":
			return "未知传送阵"
		"unknown_travel_mode":
			return "未知传送方式"
		"travel_unavailable":
			return "传送暂不可用"
		"mode_forbidden":
			return "此处无法使用该传送"
		"forbid_safe_zone":
			return "安全区内无法随机传送"
		"no_landing":
			return "附近没有安全落点"
		"stunned":
			return "受控中无法行动"
		_:
			return "无法执行"


# Draws the six-sided quality seal used for drops, bag slots and labels. The
# inner mark differs by rarity so colour is never the only cue.
static func quality_seal(canvas: CanvasItem, center: Vector2, radius: float, rarity: String, filled := true) -> void:
	var texture: Texture2D = SEAL_EPIC if rarity == "epic" else (SEAL_RARE if rarity == "rare" else SEAL_COMMON)
	var tint := Color.WHITE if filled else Color(1, 1, 1, 0.55)
	canvas.draw_texture_rect(texture, Rect2(center - Vector2(radius, radius), Vector2(radius * 2.0, radius * 2.0)), false, tint)


# Procedural weapon icon shared by bag slots, the identity crest and the detail card.
# Both silhouettes are imported SVG textures so each icon is one batched quad.
static func weapon_icon(canvas: CanvasItem, rect: Rect2, rarity: String) -> void:
	var texture: Texture2D = ICON_EPIC if rarity == "epic" else (ICON_RARE if rarity == "rare" else ICON_COMMON)
	var side := minf(rect.size.x, rect.size.y)
	var target := Rect2(rect.get_center() - Vector2(side, side) * 0.5, Vector2(side, side))
	canvas.draw_texture_rect(texture, target, false)


static func crest(canvas: CanvasItem, center: Vector2, radius: float) -> void:
	var target := Rect2(center - Vector2(radius, radius), Vector2(radius * 2.0, radius * 2.0))
	if _atlas != null and _skin_cells().has("crest"):
		canvas.draw_texture_rect_region(_atlas, target, _skin_cells()["crest"], Color.WHITE)
		return
	canvas.draw_texture_rect(CREST_LEAF, target, false)


static func bag_glyph(canvas: CanvasItem, rect: Rect2, tint: Color) -> void:
	canvas.draw_texture_rect(BAG_ICON, rect, false, tint)


const BLUE := Color("#2864a0")
const XP_TINT := Color("#937245")
const JADE := Color("#20bba7")


# Renders the Nightfall HUD vector marks (ported from the Phase 2 baseline) in
# a 40-unit design box. Every primitive is transformed manually so the caller
# can wrap several marks in a scaled/translated draw transform.
static func _glyph_direct(canvas: CanvasItem, symbol: String, rect: Rect2, tint := GOLD, rotation := 0.0) -> void:
	var scale := minf(rect.size.x, rect.size.y) / 40.0
	if scale <= 0.0:
		return
	var center := rect.get_center()
	var gold := tint
	var light := tint.lightened(0.48)
	var shadow := tint.darkened(0.55)
	var ink := Color("#221a13")
	var xf := func(local: Vector2) -> Vector2:
		return center + local.rotated(rotation) * scale
	var poly := func(points: Array, color: Color) -> void:
		var packed := PackedVector2Array()
		for point: Vector2 in points:
			packed.append(xf.call(point))
		canvas.draw_colored_polygon(packed, color)
	var line := func(points: Array, color: Color, width: float) -> void:
		var packed := PackedVector2Array()
		for point: Vector2 in points:
			packed.append(xf.call(point))
		canvas.draw_polyline(packed, color, maxf(1.0, width * scale), true)
	var outline := func(points: Array, color: Color, width: float) -> void:
		var packed := PackedVector2Array()
		for point: Vector2 in points:
			packed.append(xf.call(point))
		packed.append(packed[0])
		canvas.draw_polyline(packed, color, maxf(1.0, width * scale), true)
	var box := func(bounds: Rect2, color: Color) -> void:
		var x0 := bounds.position.x
		var y0 := bounds.position.y
		var x1 := bounds.end.x
		var y1 := bounds.end.y
		poly.call([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)], color)
	var circle := func(at: Vector2, radius: float, color: Color) -> void:
		canvas.draw_circle(xf.call(at), maxf(0.5, radius * scale), color)
	var arc := func(at: Vector2, radius: float, start: float, end: float, color: Color, width: float) -> void:
		canvas.draw_arc(xf.call(at), maxf(0.5, radius * scale), start + rotation, end + rotation, 32,
			color, maxf(1.0, width * scale), true)
	var star := func(at: Vector2, radius: float, color: Color, rays := 5, depth := 0.52) -> void:
		var points: Array = []
		for index in rays * 2:
			var length := radius if index % 2 == 0 else radius * depth
			points.append(at + Vector2.from_angle(index * PI / rays - PI / 2) * length)
		poly.call(points, color)
	match symbol:
		"sword", "auto":
			poly.call([Vector2(-6, 6), Vector2(8, -13), Vector2(17, -17), Vector2(14, -6),
				Vector2(-2, 9)], shadow)
			poly.call([Vector2(-5, 4), Vector2(9, -13), Vector2(16, -16), Vector2(12, -7),
				Vector2(-1, 7)], light)
			line.call([Vector2(-10, 1), Vector2(2, 12)], gold, 3.5)
			line.call([Vector2(-5, 7), Vector2(-13, 15)], gold, 4.0)
			if symbol == "auto":
				line.call([Vector2(-13, -12), Vector2(12, 14)], gold, 3.5)
				line.call([Vector2(3, 12), Vector2(12, 3)], light, 2.6)
		"shield", "badge":
			var vertices := [Vector2(-15, -11), Vector2(0, -17), Vector2(15, -11), Vector2(12, 5),
				Vector2(0, 17), Vector2(-12, 5)]
			poly.call(vertices, shadow)
			outline.call(vertices, light, 2.6)
			line.call([Vector2(-10, -8), Vector2(0, -12), Vector2(10, -8)], gold, 1.4)
			if symbol == "badge":
				star.call(Vector2(0, -1), 8.0, light)
			else:
				poly.call([Vector2(-9, -7), Vector2(0, -11), Vector2(9, -7), Vector2(7, 3),
					Vector2(0, 12), Vector2(-7, 3)], gold)
				line.call([Vector2(0, -10), Vector2(0, 10)], light, 1.5)
		"elite":
			var crest := [Vector2(0, -17), Vector2(17, 0), Vector2(0, 17), Vector2(-17, 0)]
			poly.call(crest, ink)
			outline.call(crest, gold, 1.35)
			line.call([Vector2(-7, -1), Vector2(-12, -8), Vector2(-13, -13)], light, 2.7)
			line.call([Vector2(7, -1), Vector2(12, -8), Vector2(13, -13)], light, 2.7)
			poly.call([Vector2(-9, -4), Vector2(0, -9), Vector2(9, -4), Vector2(9, 4),
				Vector2(4, 7), Vector2(3, 11), Vector2(-3, 11), Vector2(-4, 7), Vector2(-9, 4)], light)
			poly.call([Vector2(-7, -1), Vector2(-2, 1), Vector2(-4, 4)], ink)
			poly.call([Vector2(7, -1), Vector2(2, 1), Vector2(4, 4)], ink)
			poly.call([Vector2(0, 4), Vector2(2, 7), Vector2(-2, 7)], shadow)
		"gift":
			box.call(Rect2(-15, -7, 30, 7), light)
			box.call(Rect2(-12, 1, 24, 13), gold)
			box.call(Rect2(-2, -7, 4, 22), shadow)
			line.call([Vector2(0, -9), Vector2(-10, -15), Vector2(-14, -11), Vector2(-4, -8),
				Vector2(11, -15), Vector2(14, -11), Vector2(0, -8)], light, 2.6)
		"banner", "flag":
			poly.call([Vector2(-11, -13), Vector2(11, -13), Vector2(11, 13), Vector2(0, 8),
				Vector2(-11, 13)], shadow)
			line.call([Vector2(-11, 12), Vector2(-11, -14), Vector2(11, -14), Vector2(11, 12)], gold, 2.4)
			line.call([Vector2(-16, -14), Vector2(16, -14)], light, 2.8)
			star.call(Vector2(0, -3), 7.0, light)
		"helm":
			poly.call([Vector2(-14, 9), Vector2(-14, -4), Vector2(-10, -13), Vector2(0, -18),
				Vector2(9, -14), Vector2(14, -5), Vector2(14, 9), Vector2(7, 16),
				Vector2(4, 7), Vector2(4, -2), Vector2(-4, -2), Vector2(-4, 7), Vector2(-7, 16)], gold)
			line.call([Vector2(0, -16), Vector2(0, 1)], light, 2.0)
			line.call([Vector2(-12, -2), Vector2(-4, 3), Vector2(4, 3), Vector2(12, -2)], ink, 2.4)
		"shop":
			box.call(Rect2(-12, -2, 24, 16), shadow)
			poly.call([Vector2(-12, -13), Vector2(12, -13), Vector2(17, -3), Vector2(13, 1),
				Vector2(8, -1), Vector2(4, 1), Vector2(0, -1), Vector2(-4, 1), Vector2(-8, -1),
				Vector2(-13, 1), Vector2(-17, -3)], light)
			box.call(Rect2(-12, 10, 24, 4), gold)
			box.call(Rect2(-4, 4, 8, 6), ink)
		"bag":
			arc.call(Vector2(0, -11), 5.0, PI, TAU, light, 2.5)
			poly.call([Vector2(-8, -10), Vector2(8, -10), Vector2(14, -3), Vector2(14, 10),
				Vector2(8, 15), Vector2(-8, 15), Vector2(-14, 10), Vector2(-14, -3)], gold)
			line.call([Vector2(-11, -2), Vector2(0, 3), Vector2(11, -2)], shadow, 2.1)
			box.call(Rect2(-3, 1, 6, 5), light)
		"grid":
			for y in [-12.0, 2.0]:
				for x in [-12.0, 2.0]:
					box.call(Rect2(x, y, 10, 10), gold)
					box.call(Rect2(x, y, 10, 2), light)
		"book":
			for side in [-1.0, 1.0]:
				poly.call([Vector2.ZERO, Vector2(side * 5, -11), Vector2(side * 15, -12),
					Vector2(side * 15, 11), Vector2(side * 5, 12), Vector2(0, 15)], gold)
				for y in [-5.0, 0.0, 5.0]:
					line.call([Vector2(side * 5, y + 1), Vector2(side * 11, y - 1)], shadow, 1.7)
			line.call([Vector2(0, -4), Vector2(0, 14)], ink, 2.0)
		"horn":
			poly.call([Vector2(-17, 2), Vector2(-5, 1), Vector2(8, -11), Vector2(17, 5),
				Vector2(0, 9), Vector2(-5, 15), Vector2(-9, 12), Vector2(-7, 7), Vector2(-17, 8)], gold)
			line.call([Vector2(8, -11), Vector2(17, 5)], light, 3.0)
		"people":
			for side in [-1.0, 1.0]:
				circle.call(Vector2(side * 11, -5), 4.0, gold)
				circle.call(Vector2(side * 11, 7), 6.0, gold)
			circle.call(Vector2(0, -9), 5.4, light)
			circle.call(Vector2(0, 7), 7.5, light)
		"mail":
			box.call(Rect2(-15, -10, 30, 20), gold)
			line.call([Vector2(-15, -10), Vector2(0, 1), Vector2(15, -10)], ink, 1.5)
		"gear":
			star.call(Vector2.ZERO, 17.0, gold, 8, 0.77)
			circle.call(Vector2.ZERO, 6.2, ink)
		"plus":
			box.call(Rect2(-4, -14, 8, 28), light)
			box.call(Rect2(-14, -4, 28, 8), light)
		"boot":
			poly.call([Vector2(3, -15), Vector2(13, -13), Vector2(8, 2), Vector2(6, 10),
				Vector2(-4, 16), Vector2(-15, 13), Vector2(-11, 6), Vector2(-2, 3)], light)
			line.call([Vector2(-13, -4), Vector2(-6, -4)], gold, 1.8)
			line.call([Vector2(-11, -9), Vector2(-4, -9)], gold, 1.8)
		"crit":
			star.call(Vector2.ZERO, 16.0, light)
		"gem":
			poly.call([Vector2(0, -17), Vector2(10, -6), Vector2(12, 7), Vector2(0, 15),
				Vector2(-11, 7), Vector2(-9, -6)], tint)
			poly.call([Vector2(0, -17), Vector2(2, 3), Vector2(-11, 7), Vector2(-9, -6)], light)
			poly.call([Vector2(2, 3), Vector2(10, -6), Vector2(12, 7), Vector2(0, 15)], shadow)
		"aim":
			arc.call(Vector2.ZERO, 11.0, 0.0, TAU, light, 1.9)
			circle.call(Vector2.ZERO, 2.8, light)
			for index in 4:
				var axis := Vector2.from_angle(PI * index / 2.0)
				line.call([axis * 10.0, axis * 17.0], gold, 2.0)
		"potion":
			var bottle := [Vector2(-5, -15), Vector2(5, -15), Vector2(5, -5), Vector2(12, 1),
				Vector2(14, 8), Vector2(8, 15), Vector2(-8, 15), Vector2(-14, 8), Vector2(-12, 1),
				Vector2(-5, -5)]
			poly.call(bottle, Color("#54241f"))
			poly.call([Vector2(-12, 2), Vector2(12, 2), Vector2(12, 8), Vector2(7, 13),
				Vector2(-7, 13), Vector2(-12, 8)], Color("#dc3728"))
			outline.call(bottle, Color("#ffe5c7"), 1.6)
			box.call(Rect2(-6, -18, 12, 4), gold)
			line.call([Vector2(-8, 3), Vector2(-8, 8), Vector2(-4, 10)], Color("#ffba98"), 1.6)
		"cycle":
			for direction in [0.0, PI]:
				arc.call(Vector2.ZERO, 12.0, direction - 1.6, direction + 0.35, gold, 2.2)
				var tip := Vector2.from_angle(direction + 0.4)
				poly.call([tip * 13.0 + tip.orthogonal() * 4.0, tip * 17.0 - tip.orthogonal() * 2.0,
					tip * 8.0 - tip.orthogonal() * 2.0], light)
		"chat":
			circle.call(Vector2(0, -2), 13.0, gold)
			poly.call([Vector2(-10, 4), Vector2(-12, 15), Vector2(2, 7)], gold)
			for x in [-6.0, 0.0, 6.0]:
				circle.call(Vector2(x, -1), 1.9, ink)
		"mic":
			circle.call(Vector2(0, -7), 6.0, light)
			box.call(Rect2(-6, -7, 12, 8), light)
			circle.call(Vector2(0, 1), 6.0, gold)
			arc.call(Vector2(0, 1), 9.0, 0.0, PI, gold, 2.0)
			line.call([Vector2(0, 10), Vector2(0, 16)], gold, 2.4)
			line.call([Vector2(-6, 16), Vector2(6, 16)], gold, 2.4)
		"signal":
			for index in 4:
				box.call(Rect2(-14.0 + 8.0 * index, 10.0 - 6.0 * (index + 1), 4.0, 6.0 * (index + 1)), gold)
		"wifi":
			for radius in [8.0, 15.0]:
				arc.call(Vector2(0, 8), radius, -2.4, -0.74, gold, 2.6)
			circle.call(Vector2(0, 8), 2.0, gold)
		"battery":
			outline.call([Vector2(-16, -8), Vector2(13, -8), Vector2(13, 8), Vector2(-16, 8)], light, 2.0)
			box.call(Rect2(-13, -5, 21, 10), gold)
			box.call(Rect2(14, -4, 3, 8), light)
		"chevron":
			line.call([Vector2(-10, -4), Vector2(0, 6), Vector2(10, -4)], gold, 3.0)
		"diamond":
			poly.call([Vector2(0, -13), Vector2(13, 0), Vector2(0, 13), Vector2(-13, 0)], gold)
		"stick":
			circle.call(Vector2.ZERO, 19.5, Color("#15171390"))
			arc.call(Vector2.ZERO, 19.5, 0.0, TAU, Color("#d2aa62cb"), 0.36)
			arc.call(Vector2.ZERO, 19.5, -2.75, -0.43, Color("#ffdfa3"), 0.36)
			for index in 4:
				var axis := Vector2.from_angle(PI * index / 2.0)
				poly.call([axis * 17.3, axis * 14.8 + axis.orthogonal() * 2.1,
					axis * 14.8 - axis.orthogonal() * 2.1], Color("#d8ac67bf"))
		"thumb":
			for index in 8:
				var blend := float(index) / 7.0
				circle.call(Vector2.ZERO, 19.0 - 3.5 * blend,
					Color("#b78749").lerp(Color("#292825"), blend))
			arc.call(Vector2.ZERO, 18.7, -2.9, -0.2, Color("#ffe3aa"), 1.2)
			arc.call(Vector2.ZERO, 16.4, 0.3, 2.6, Color("#d1a46b"), 0.65)
		"slash":
			poly.call([Vector2(-14, 10), Vector2(-4, -12), Vector2(12, -14), Vector2(15, -4),
				Vector2(2, 4), Vector2(-8, 13)], light)
			poly.call([Vector2(-6, 3), Vector2(1, -8), Vector2(10, -9), Vector2(7, 0),
				Vector2(-1, 6)], shadow)
			line.call([Vector2(-13, 11), Vector2(8, 5)], gold, 2.4)
		"vortex":
			arc.call(Vector2.ZERO, 13.0, -2.8, -0.4, light, 2.6)
			arc.call(Vector2.ZERO, 9.0, 0.4, 2.6, gold, 2.4)
			arc.call(Vector2.ZERO, 5.0, -2.6, -0.9, light, 2.2)
			circle.call(Vector2.ZERO, 2.4, light)
		"flare":
			poly.call([Vector2(0, -17), Vector2(8, -7), Vector2(6, 1), Vector2(11, 7),
				Vector2(7, 14), Vector2(0, 17), Vector2(-7, 14), Vector2(-11, 7), Vector2(-6, 1),
				Vector2(-8, -7)], gold)
			poly.call([Vector2(0, -9), Vector2(4, -2), Vector2(2, 5), Vector2(5, 10),
				Vector2(0, 13), Vector2(-5, 10), Vector2(-2, 5), Vector2(-4, -2)], light)
			poly.call([Vector2(0, -2), Vector2(2, 3), Vector2(0, 9), Vector2(-2, 3)], ink)
		"ice":
			for index in 6:
				var axis := Vector2.from_angle(index * PI / 3.0)
				line.call([Vector2.ZERO, axis * 15.0], light, 2.2)
				var side_axis := axis.orthogonal()
				line.call([axis * 8.0 + side_axis * 4.0, axis * 11.0, axis * 8.0 - side_axis * 4.0], light, 1.8)
			star.call(Vector2.ZERO, 5.0, light, 6, 0.45)


const ATLAS_SIZE := Vector2i(512, 768)
const GLYPH_CELL := 64
const GLYPH_COLUMNS := 8
const GLYPH_SYMBOLS := [
	"sword", "auto", "shield", "badge", "elite", "gift", "banner", "helm",
	"shop", "bag", "grid", "book", "horn", "people", "mail", "gear",
	"plus", "boot", "crit", "gem", "aim", "potion", "cycle", "chat",
	"mic", "signal", "wifi", "battery", "chevron", "diamond", "stick", "thumb",
	"slash", "vortex", "flare", "ice",
]
const ROTATED_GLYPHS := [["chevron", -90], ["chevron", 180]]
const SKIN_RECTS := {
	"attack": Rect2(0, 320, 128, 128),
	"skill": Rect2(128, 320, 96, 96),
	"skill_dim": Rect2(224, 320, 96, 96),
	"locked": Rect2(320, 320, 96, 96),
	"round_gold": Rect2(416, 320, 96, 96),
	"round_dim": Rect2(0, 448, 96, 96),
	"round_off": Rect2(96, 448, 96, 96),
	"round_teal": Rect2(192, 448, 96, 96),
	"map_base": Rect2(288, 448, 128, 128),
	"portrait": Rect2(416, 448, 96, 96),
	"stick": Rect2(0, 576, 160, 160),
	"thumb": Rect2(160, 576, 72, 72),
	"dot": Rect2(264, 576, 16, 16),
	"marker": Rect2(280, 576, 24, 24),
	"crest": Rect2(304, 576, 96, 96),
	"panel_fill": Rect2(400, 576, 32, 32),
	"panel_edge": Rect2(432, 576, 32, 32),
	"ring": Rect2(464, 576, 32, 32),
}

static var _atlas: Texture2D
static var _glyph_rects: Dictionary = {}
static var _skin_rects: Dictionary = {}


static func atlas_ready() -> bool:
	return _atlas != null


static func install_atlas(image: Image) -> void:
	if image == null or image.is_empty():
		return
	_atlas = ImageTexture.create_from_image(image)
	_glyph_rects = _build_glyph_cells()
	_skin_rects = SKIN_RECTS.duplicate()


static func _skin_cells() -> Dictionary:
	return _skin_rects if not _skin_rects.is_empty() else SKIN_RECTS


static func _build_glyph_cells() -> Dictionary:
	var cells: Dictionary = {}
	var index := 0
	for symbol in GLYPH_SYMBOLS:
		var column := index % GLYPH_COLUMNS
		var row := index / GLYPH_COLUMNS
		cells[symbol] = Rect2(column * GLYPH_CELL, row * GLYPH_CELL, GLYPH_CELL, GLYPH_CELL)
		index += 1
	var extra_column := GLYPH_SYMBOLS.size() % GLYPH_COLUMNS
	for entry in ROTATED_GLYPHS:
		cells["%s@%d" % [String(entry[0]), int(entry[1])]] = Rect2(
			extra_column * GLYPH_CELL, 4 * GLYPH_CELL, GLYPH_CELL, GLYPH_CELL)
		extra_column += 1
	return cells


static func paint_atlas(canvas: CanvasItem) -> void:
	var cells := _build_glyph_cells()
	for key: String in cells:
		var cell: Rect2 = cells[key]
		var symbol := key
		var rotation := 0.0
		if key.contains("@"):
			var parts := key.split("@")
			symbol = parts[0]
			rotation = deg_to_rad(float(parts[1]))
		_glyph_direct(canvas, symbol, cell.grow(-4.0), Color.WHITE, rotation)
	for name: String in SKIN_RECTS:
		_skin_direct(canvas, name, SKIN_RECTS[name])


static func glyph(canvas: CanvasItem, symbol: String, rect: Rect2, tint := GOLD, rotation := 0.0) -> void:
	if _atlas != null:
		var key := symbol
		if absf(rotation) > 0.0001:
			key = "%s@%d" % [symbol, int(round(rad_to_deg(rotation)))]
		var cell: Variant = _glyph_rects.get(key, null)
		if cell != null:
			canvas.draw_texture_rect_region(_atlas, rect, cell, tint)
			return
	_glyph_direct(canvas, symbol, rect, tint, rotation)


static func skin(canvas: CanvasItem, name: String, rect: Rect2, tint := Color.WHITE) -> void:
	if _atlas != null and _skin_rects.has(name):
		canvas.draw_texture_rect_region(_atlas, rect, _skin_rects[name], tint)
		return
	_skin_direct(canvas, name, rect)


static func nine_patch(canvas: CanvasItem, name: String, rect: Rect2, tint: Color) -> void:
	if _atlas == null or not _skin_rects.has(name) or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var src: Rect2 = _skin_rects[name]
	var corner_src := 8.0
	var corner := minf(corner_src, minf(rect.size.x, rect.size.y) * 0.5)
	var dx := [rect.position.x, rect.position.x + corner, rect.end.x - corner, rect.end.x]
	var dy := [rect.position.y, rect.position.y + corner, rect.end.y - corner, rect.end.y]
	var sx := [src.position.x, src.position.x + corner_src, src.end.x - corner_src, src.end.x]
	var sy := [src.position.y, src.position.y + corner_src, src.end.y - corner_src, src.end.y]
	for row in 3:
		for column in 3:
			var width: float = dx[column + 1] - dx[column]
			var height: float = dy[row + 1] - dy[row]
			if width <= 0.0 or height <= 0.0:
				continue
			canvas.draw_texture_rect_region(_atlas,
				Rect2(dx[column], dy[row], width, height),
				Rect2(sx[column], sy[row], sx[column + 1] - sx[column], sy[row + 1] - sy[row]), tint)


static func _round_base_direct(canvas: CanvasItem, center: Vector2, radius: float,
		fill: Color, edge: Color, shadow := true) -> void:
	if shadow:
		canvas.draw_circle(center + Vector2(0, radius * 0.045), radius * 1.02, Color(0.01, 0.02, 0.025, 0.42))
	canvas.draw_circle(center, radius, Color("#1d1812"))
	canvas.draw_circle(center, radius * 0.965, edge)
	canvas.draw_circle(center, radius * 0.90, Color("#14110d"))
	canvas.draw_circle(center, radius * 0.865, fill)
	canvas.draw_arc(center, maxf(2.0, radius * 0.94), -PI * 0.52, PI * 0.44, 40,
		edge.lightened(0.32), maxf(1.0, radius * 0.024), true)
	canvas.draw_arc(center, maxf(2.0, radius * 0.94), PI * 0.48, PI * 0.86, 24,
		edge.darkened(0.15), maxf(1.0, radius * 0.02), true)


static func _skin_direct(canvas: CanvasItem, name: String, rect: Rect2) -> void:
	var center := rect.get_center()
	var radius := minf(rect.size.x, rect.size.y) * 0.5
	match name:
		"attack":
			_round_base_direct(canvas, center, radius, Color("#2a1a12"), GOLD, true)
			canvas.draw_circle(center, radius * 0.82, Color("#3d2414").lerp(Color("#7a3b1c"), 0.3))
			canvas.draw_circle(center, radius * 0.66, Color("#3d2414").lerp(Color("#7a3b1c"), 0.55))
		"skill":
			_round_base_direct(canvas, center, radius, Color("#1c2a3a"), GOLD, true)
		"skill_dim":
			_round_base_direct(canvas, center, radius, Color("#1a2026"), alpha(BRASS, 0.85), true)
		"locked":
			_round_base_direct(canvas, center, radius, Color("#151a1dd0"), alpha(BRASS, 0.42), true)
		"round_gold":
			_round_base_direct(canvas, center, radius, Color("#1d241f"), GOLD, false)
		"round_dim":
			_round_base_direct(canvas, center, radius, Color("#191c18"), alpha(BRASS, 0.85), false)
		"round_off":
			_round_base_direct(canvas, center, radius, Color("#1a1a18"), alpha(BRASS, 0.55), true)
		"round_teal":
			_round_base_direct(canvas, center, radius, Color("#17302f"), TEAL, false)
		"map_base":
			canvas.draw_circle(center + Vector2(0, radius * 0.032), radius, Color(0.02, 0.025, 0.025, 0.5))
			canvas.draw_circle(center, radius, Color("#131916"))
			canvas.draw_arc(center, radius * 0.983, 0.0, TAU, 72, Color("#deb779"), radius * 0.034, true)
			canvas.draw_arc(center, radius * 0.915, -2.8, -0.45, 60, Color("#fff1b889"), radius * 0.019, true)
			canvas.draw_arc(center, radius * 0.915, 0.5, 2.2, 40, Color("#a9855066"), radius * 0.019, true)
		"portrait":
			canvas.draw_circle(center + Vector2(0, 1.5), radius, Color(0.02, 0.022, 0.02, 0.8))
			canvas.draw_circle(center, radius, Color("#a3814d"))
			canvas.draw_circle(center, radius * 0.923, Color("#231c13"))
			canvas.draw_circle(center, radius * 0.877, Color("#141a1b"))
			# Stylised hooded Watcher bust (the server carries no portrait asset).
			var u := radius * 0.877 / 22.0
			var pt := func(x: float, y: float) -> Vector2:
				return center + Vector2(x, y) * u
			var bust := func(points: Array, color: Color) -> void:
				var packed := PackedVector2Array()
				for point: Vector2 in points:
					packed.append(center + point * u)
				canvas.draw_colored_polygon(packed, color)
			bust.call([Vector2(-17, 17), Vector2(-16, 6), Vector2(-12, -8), Vector2(-4, -17),
				Vector2(6, -17), Vector2(13, -10), Vector2(16, 4), Vector2(16, 17)], Color("#b8b3a6"))
			bust.call([Vector2(-12, 14), Vector2(-11, 2), Vector2(-7, -10), Vector2(0, -14),
				Vector2(7, -10), Vector2(10, 2), Vector2(10, 14)], Color("#2b3138"))
			bust.call([Vector2(-8, 13), Vector2(-7, 1), Vector2(-4, -7), Vector2(4, -7),
				Vector2(8, 0), Vector2(8, 13), Vector2(3, 10), Vector2(-3, 10)], Color("#d6cdb9"))
			bust.call([Vector2(-8, 0), Vector2(-1, -4), Vector2(8, 0), Vector2(8, 3),
				Vector2(-1, -1), Vector2(-8, 3)], Color("#e6be6d"))
			bust.call([Vector2(-6, 2), Vector2(-2, 1), Vector2(-2, 3), Vector2(-6, 4)], Color("#20252a"))
			bust.call([Vector2(2, 1), Vector2(6, 2), Vector2(6, 4), Vector2(2, 3)], Color("#20252a"))
			bust.call([Vector2(-10, 12), Vector2(0, 8), Vector2(10, 12), Vector2(12, 17),
				Vector2(-12, 17)], Color("#7e2b2b"))
			bust.call([Vector2(-3, 9), Vector2(0, 15), Vector2(3, 9), Vector2(0, 7)], Color("#e6be6d"))
			canvas.draw_arc(center, radius * 0.966, -PI * 0.52, PI * 0.44, 32, Color("#ffe3aa"), 1.15, true)
			canvas.draw_arc(center, radius * 0.966, PI * 0.46, PI * 0.78, 16, Color("#c9974f"), 0.9, true)
			canvas.draw_arc(center, radius * 0.898, 0.0, TAU, 48, Color("#3a2c1c"), 1.4, true)
		"stick":
			_glyph_direct(canvas, "stick", rect, Color.WHITE)
		"thumb":
			_glyph_direct(canvas, "thumb", rect, Color.WHITE)
		"dot":
			canvas.draw_circle(center, radius, Color.WHITE)
		"marker":
			var s := radius
			canvas.draw_colored_polygon(PackedVector2Array([
				center + Vector2(0, -s), center + Vector2(s, 0),
				center + Vector2(0, s), center + Vector2(-s, 0),
			]), Color.WHITE)
		"crest":
			canvas.draw_texture_rect(CREST_LEAF, rect, false)
		"panel_fill":
			var fill_style := StyleBoxFlat.new()
			fill_style.bg_color = Color.WHITE
			fill_style.set_corner_radius_all(7)
			fill_style.corner_detail = 8
			canvas.draw_style_box(fill_style, rect.grow(-1.0))
		"panel_edge":
			var edge_style := StyleBoxFlat.new()
			edge_style.bg_color = Color.TRANSPARENT
			edge_style.border_color = Color.WHITE
			edge_style.set_border_width_all(1)
			edge_style.set_corner_radius_all(6)
			edge_style.corner_detail = 8
			canvas.draw_style_box(edge_style, rect.grow(-1.0))
		"ring":
			canvas.draw_arc(center, radius * 0.72, 0.0, TAU, 32, Color.WHITE, maxf(1.2, radius * 0.22), true)
