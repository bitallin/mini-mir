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
		"invalid_target":
			return "目标无效"
		"safe_zone":
			return "营地内无法决斗"
		"world_full":
			return "目标地图已满"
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
	canvas.draw_texture_rect(CREST_LEAF, Rect2(center - Vector2(radius, radius), Vector2(radius * 2.0, radius * 2.0)), false)


static func bag_glyph(canvas: CanvasItem, rect: Rect2, tint: Color) -> void:
	canvas.draw_texture_rect(BAG_ICON, rect, false, tint)
