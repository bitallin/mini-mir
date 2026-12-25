extends RefCounted

# Shared, read-only view of the compiled world atlas. Both the minimap and the
# big map read from this single source so markers, regions and travel rules
# never drift between views. World-space coordinates are always (x, z) metres;
# "uv" is normalised within a map, continent or the world art.

const CATEGORY_LABELS := {
	"city": "主城",
	"outpost": "哨站",
	"wild": "野外",
	"dungeon": "秘境",
	"test": "试炼",
}
const CATEGORY_COLORS := {
	"city": Color("#f3cd7c"),
	"outpost": Color("#8fb6cc"),
	"wild": Color("#9bd68a"),
	"dungeon": Color("#f06a55"),
	"test": Color("#8e8578"),
}
const POI_KIND_LABELS := {
	"npc": "NPC",
	"monster": "怪物",
	"boss": "首领",
	"portal": "入口",
	"waypoint": "传送阵",
	"landmark": "地标",
	"pin": "标记",
	"player": "自己",
	"teammate": "同行者",
	"quest": "任务",
}
const POI_KIND_ORDER := ["waypoint", "npc", "portal", "boss", "monster", "landmark"]
const TRAVEL_MODES := ["waypoint", "town", "random"]
const WORLD_ART_SIZE := Vector2(1000, 620)
const CONTINENT_ART_SIZE := Vector2(840, 630)

var bundle: Dictionary = {}
var atlas: Dictionary = {}
var world: Dictionary = {}
var continents: Array[Dictionary] = []
var continent_by_id: Dictionary = {}
var maps_meta: Dictionary = {}
var waypoints: Array[Dictionary] = []
var waypoint_by_id: Dictionary = {}
var waypoint_by_map: Dictionary = {}
var travel: Dictionary = {}
var pois_by_map: Dictionary = {}
var poi_by_id: Dictionary = {}
var portals_by_map: Dictionary = {}
var portal_by_id: Dictionary = {}
var portal_edges: Dictionary = {}
var map_records: Dictionary = {}
var items: Dictionary = {}
var quests_by_map: Dictionary = {}
var _bounds_cache: Dictionary = {}
var _texture_cache: Dictionary = {}


func load_bundle(source: Dictionary) -> bool:
	bundle = source if source is Dictionary else {}
	var raw_atlas: Variant = bundle.get("atlas", {})
	if not raw_atlas is Dictionary or (raw_atlas as Dictionary).is_empty():
		return false
	atlas = raw_atlas
	var raw_world: Variant = atlas.get("world", {})
	world = raw_world if raw_world is Dictionary else {}
	continents.clear()
	continent_by_id.clear()
	var raw_continents: Variant = world.get("continents", [])
	if raw_continents is Array:
		for entry: Variant in raw_continents:
			if entry is Dictionary:
				var continent: Dictionary = (entry as Dictionary).duplicate(true)
				continents.append(continent)
				continent_by_id[String(continent.get("id", ""))] = continent
	continents.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("order", 0)) < int(b.get("order", 0)))
	maps_meta = atlas.get("maps", {}) if atlas.get("maps", {}) is Dictionary else {}
	waypoints.clear()
	waypoint_by_id.clear()
	waypoint_by_map.clear()
	var raw_waypoints: Variant = atlas.get("waypoints", [])
	if raw_waypoints is Array:
		for entry: Variant in raw_waypoints:
			if entry is Dictionary:
				var waypoint: Dictionary = (entry as Dictionary).duplicate(true)
				waypoints.append(waypoint)
				waypoint_by_id[String(waypoint.get("id", ""))] = waypoint
				waypoint_by_map[String(waypoint.get("map", ""))] = waypoint
	waypoints.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("order", 0)) < int(b.get("order", 0)))
	travel = atlas.get("travel", {}) if atlas.get("travel", {}) is Dictionary else {}
	map_records = bundle.get("maps", {}) if bundle.get("maps", {}) is Dictionary else {}
	items.clear()
	var raw_growth: Variant = bundle.get("growth", {})
	if raw_growth is Dictionary:
		for growth_map: Variant in (raw_growth as Dictionary).values():
			if growth_map is Dictionary and (growth_map as Dictionary).get("items", {}) is Dictionary:
				var growth_items: Dictionary = (growth_map as Dictionary)["items"]
				for item_id: Variant in growth_items.keys():
					if not items.has(item_id):
						items[String(item_id)] = growth_items[item_id]
	quests_by_map = bundle.get("quests", {}) if bundle.get("quests", {}) is Dictionary else {}
	_build_pois()
	_build_portals()
	_bounds_cache.clear()
	return not maps_meta.is_empty()


func available() -> bool:
	return not maps_meta.is_empty()


func _build_pois() -> void:
	pois_by_map.clear()
	poi_by_id.clear()
	for map_id: Variant in maps_meta.keys():
		pois_by_map[String(map_id)] = []
	var raw_pois: Variant = atlas.get("pois", {})
	if raw_pois is Dictionary:
		for map_key: Variant in (raw_pois as Dictionary).keys():
			var map_id := String(map_key)
			var entries: Variant = (raw_pois as Dictionary)[map_key]
			if not entries is Array:
				continue
			if not pois_by_map.has(map_id):
				pois_by_map[map_id] = []
			for entry: Variant in entries:
				if entry is Dictionary:
					var poi: Dictionary = (entry as Dictionary).duplicate(true)
					(pois_by_map[map_id] as Array).append(poi)
					poi_by_id[String(poi.get("id", ""))] = poi
					_build_npc_poi(map_id, poi)
	for map_id: Variant in pois_by_map.keys():
		var list: Array = pois_by_map[map_id]
		list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var kind_a := POI_KIND_ORDER.find(String(a.get("kind", "")))
			var kind_b := POI_KIND_ORDER.find(String(b.get("kind", "")))
			if kind_a != kind_b:
				return kind_a < kind_b
			return String(a.get("id", "")) < String(b.get("id", "")))


func _build_npc_poi(map_id: String, poi: Dictionary) -> void:
	if String(poi.get("kind", "")) != "npc":
		return
	var raw_npcs: Variant = bundle.get("npcs", {})
	if not raw_npcs is Dictionary:
		return
	var list: Variant = (raw_npcs as Dictionary).get(map_id, [])
	if not list is Array:
		return
	var npc_id := String((poi.get("details", {}) as Dictionary).get("npc_id", ""))
	for entry: Variant in list:
		if entry is Dictionary and String((entry as Dictionary).get("id", "")) == npc_id:
			if (poi.get("position_xz") as Array).size() != 2:
				poi["position_xz"] = (entry as Dictionary).get("position_xz", [0.0, 0.0])
			if not poi.has("summary"):
				poi["summary"] = String((entry as Dictionary).get("title", ""))
			break


func _build_portals() -> void:
	portals_by_map.clear()
	portal_by_id.clear()
	portal_edges.clear()
	var raw_portals: Variant = bundle.get("portals", {})
	for map_id: Variant in maps_meta.keys():
		portals_by_map[String(map_id)] = []
		portal_edges[String(map_id)] = []
	if raw_portals is Dictionary:
		for map_key: Variant in (raw_portals as Dictionary).keys():
			var map_id := String(map_key)
			var entries: Variant = (raw_portals as Dictionary)[map_key]
			if not entries is Array:
				continue
			for entry: Variant in entries:
				if not entry is Dictionary:
					continue
				var portal: Dictionary = (entry as Dictionary).duplicate(true)
				var poi := _portal_poi_by_id(String(portal.get("id", "")))
				if not poi.is_empty():
					var details: Dictionary = poi.get("details", {}) if poi.get("details", {}) is Dictionary else {}
					portal["target_map"] = String(details.get("target_map", ""))
					portal["target_name"] = String(details.get("target_name", ""))
					portal["min_level"] = int(details.get("min_level", 1))
					portal["target_spawn_xz"] = _target_spawn(details)
					if not portal.has("display_name") or String(portal.get("display_name", "")).is_empty():
						portal["display_name"] = String(poi.get("display_name", portal.get("id", "")))
					if not portal.has("radius_m"):
						portal["radius_m"] = float(details.get("radius_m", 1.8))
				if not portal.has("display_name"):
					portal["display_name"] = String(portal.get("id", "入口"))
				if not portals_by_map.has(map_id):
					portals_by_map[map_id] = []
					portal_edges[map_id] = []
				(portals_by_map[map_id] as Array).append(portal)
				portal_by_id[String(portal.get("id", ""))] = portal
				var target = portal.get("target_map", "")
				if target is String and not String(target).is_empty():
					(portal_edges[map_id] as Array).append(portal)


func _portal_poi_by_id(portal_id: String) -> Dictionary:
	for map_id: Variant in pois_by_map.keys():
		for poi: Variant in pois_by_map[map_id]:
			if poi is Dictionary and String((poi as Dictionary).get("kind", "")) == "portal":
				var details: Variant = (poi as Dictionary).get("details", {})
				if details is Dictionary and String((details as Dictionary).get("portal_id", "")) == portal_id:
					return poi
	return {}


func _target_spawn(details: Dictionary) -> Array:
	# Client navigation targets a map's waypoint (safe ground) or its spawn
	# anchor instead of guessing a coordinate, keeping the destination safe.
	var target_map := String(details.get("target_map", ""))
	if waypoint_by_map.has(target_map):
		return (waypoint_by_map[target_map] as Dictionary).get("position_xz", [0.0, 0.0])
	return map_spawn(target_map)


func map_spawn(map_id: String) -> Array:
	var layout: Dictionary = map_layout(map_id)
	var raw_anchors: Variant = layout.get("anchors", [])
	if raw_anchors is Array:
		for anchor: Variant in raw_anchors:
			if not anchor is Dictionary or String((anchor as Dictionary).get("role", "")) != "spawn":
				continue
			var pos: Variant = (anchor as Dictionary).get("position_xz", [])
			if pos is Array and (pos as Array).size() >= 2:
				return [float((pos as Array)[0]), float((pos as Array)[1])]
	return [0.0, 0.0]


func map_meta(map_id: String) -> Dictionary:
	var meta: Variant = maps_meta.get(map_id, {})
	return meta if meta is Dictionary else {}


func map_exists(map_id: String) -> bool:
	return maps_meta.has(map_id)


func map_is_hidden(map_id: String) -> bool:
	return bool(map_meta(map_id).get("hidden", false))


func map_name(map_id: String) -> String:
	var meta := map_meta(map_id)
	var short_name := String(meta.get("short_name", ""))
	if not short_name.is_empty():
		return short_name
	var record: Variant = map_records.get(map_id, {})
	if record is Dictionary:
		var display := String((record as Dictionary).get("display_name", ""))
		return display.split("·")[0].strip_edges()
	return map_id


func map_full_name(map_id: String) -> String:
	var record: Variant = map_records.get(map_id, {})
	if record is Dictionary and not String((record as Dictionary).get("display_name", "")).is_empty():
		return String((record as Dictionary).get("display_name", ""))
	return map_name(map_id)


func map_category(map_id: String) -> String:
	return String(map_meta(map_id).get("category", "wild"))


func category_label(category: String) -> String:
	return String(CATEGORY_LABELS.get(category, category))


func category_color(category: String) -> Color:
	return CATEGORY_COLORS.get(category, Color("#c8b79b"))


func map_summary(map_id: String) -> String:
	return String(map_meta(map_id).get("summary", ""))


func map_level_range(map_id: String) -> Array:
	var raw: Variant = map_meta(map_id).get("recommended_level", [1, 1])
	return raw if raw is Array and raw.size() == 2 else [1, 1]


func map_continent(map_id: String) -> String:
	return String(map_meta(map_id).get("continent", ""))


func continent(continent_id: String) -> Dictionary:
	var entry: Variant = continent_by_id.get(continent_id, {})
	return entry if entry is Dictionary else {}


func continent_name(continent_id: String) -> String:
	return String(continent(continent_id).get("display_name", continent_id))


func continents_in_order(include_locked := true) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in continents:
		if not include_locked and String(entry.get("status", "open")) != "open":
			continue
		result.append(entry)
	return result


func continent_maps(continent_id: String) -> Array[String]:
	var result: Array[String] = []
	for map_id: Variant in maps_meta.keys():
		var meta: Dictionary = maps_meta[map_id]
		if String(meta.get("continent", "")) != continent_id or bool(meta.get("hidden", false)):
			continue
		result.append(String(map_id))
	result.sort_custom(func(a: String, b: String) -> bool:
		var level_a := int((map_level_range(a)[0] as Variant))
		var level_b := int((map_level_range(b)[0] as Variant))
		if level_a != level_b:
			return level_a < level_b
		return a < b)
	return result


func world_links() -> Array:
	var raw: Variant = world.get("links", [])
	return raw if raw is Array else []


func map_layout(map_id: String) -> Dictionary:
	var record: Variant = map_records.get(map_id, {})
	if record is Dictionary:
		var layout_value: Variant = (record as Dictionary).get("layout", {})
		if layout_value is Dictionary:
			return layout_value
	return {}


func map_bounds(map_id: String) -> Rect2:
	if _bounds_cache.has(map_id):
		return _bounds_cache[map_id]
	var mm: Dictionary = map_layout(map_id).get("minimap", {})
	var bounds := Rect2(-48, -36, 96, 72)
	if not mm.is_empty():
		var mpp := float(mm.get("meters_per_px", 0.125))
		var origin: Array = mm.get("origin_px", [float(mm.get("width_px", 640)) * 0.5, float(mm.get("height_px", 512)) * 0.5])
		var width := float(mm.get("width_px", 640)) * mpp
		var height := float(mm.get("height_px", 512)) * mpp
		bounds = Rect2(-float(origin[0]) * mpp, -float(origin[1]) * mpp, width, height)
	_bounds_cache[map_id] = bounds
	return bounds


func world_to_map_uv(map_id: String, x: float, z: float) -> Vector2:
	var bounds := map_bounds(map_id)
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return Vector2(0.5, 0.5)
	return Vector2((x - bounds.position.x) / bounds.size.x, (z - bounds.position.y) / bounds.size.y)


func map_uv_to_world(map_id: String, uv: Vector2) -> Vector2:
	var bounds := map_bounds(map_id)
	return Vector2(bounds.position.x + uv.x * bounds.size.x, bounds.position.y + uv.y * bounds.size.y)


func map_rect(map_id: String) -> Array:
	var raw: Variant = map_meta(map_id).get("rect", [0.3, 0.3, 0.24, 0.24])
	return raw if raw is Array and raw.size() == 4 else [0.3, 0.3, 0.24, 0.24]


func continent_uv(map_id: String, x: float, z: float) -> Vector2:
	var rect := map_rect(map_id)
	var local := world_to_map_uv(map_id, x, z)
	return Vector2(float(rect[0]) + local.x * float(rect[2]), float(rect[1]) + local.y * float(rect[3]))


func continent_point_uv(continent_id: String, x: float, z: float) -> Vector2:
	var map_id := map_id_for_continent_point(continent_id)
	if map_id.is_empty():
		return Vector2(0.5, 0.5)
	return continent_uv(map_id, x, z)


func map_id_for_continent_point(continent_id: String) -> String:
	if not map_is_hidden(continent_id):
		return continent_id
	return ""


func continent_rect(continent_id: String) -> Array:
	var raw: Variant = continent(continent_id).get("rect", [0.05, 0.2, 0.4, 0.5])
	return raw if raw is Array and raw.size() == 4 else [0.05, 0.2, 0.4, 0.5]


func world_uv_from_continent(continent_id: String, local_uv: Vector2) -> Vector2:
	var rect := continent_rect(continent_id)
	return Vector2(float(rect[0]) + local_uv.x * float(rect[2]), float(rect[1]) + local_uv.y * float(rect[3]))


func map_world_uv(map_id: String, x: float, z: float) -> Vector2:
	var continent_id := map_continent(map_id)
	var rect := continent_rect(continent_id)
	var local := continent_uv(map_id, x, z)
	return Vector2(float(rect[0]) + local.x * float(rect[2]), float(rect[1]) + local.y * float(rect[3]))


func continent_center_uv(continent_id: String) -> Vector2:
	var rect := continent_rect(continent_id)
	return Vector2(float(rect[0]) + float(rect[2]) * 0.5, float(rect[1]) + float(rect[3]) * 0.5)


func waypoint(waypoint_id: String) -> Dictionary:
	var entry: Variant = waypoint_by_id.get(waypoint_id, {})
	return entry if entry is Dictionary else {}


func waypoint_for_map(map_id: String) -> Dictionary:
	var entry: Variant = waypoint_by_map.get(map_id, {})
	return entry if entry is Dictionary else {}


func waypoint_poi(waypoint_id: String) -> Dictionary:
	var poi: Variant = poi_by_id.get("poi.waypoint." + waypoint_id.trim_prefix("waypoint."), {})
	return poi if poi is Dictionary else {}


func waypoint_unlock_hint(waypoint_id: String) -> String:
	var wp := waypoint(waypoint_id)
	var unlock: Dictionary = wp.get("unlock", {}) if wp.get("unlock", {}) is Dictionary else {}
	var level := int(unlock.get("level", 1))
	var visit := bool(unlock.get("visit", true))
	if visit:
		if level > 1:
			return "抵达传送阵并达到 Lv.%d 后点亮" % level
		return "抵达传送阵附近后点亮"
	if level > 1:
		return "达到 Lv.%d 后自动结契" % level
	if bool(unlock.get("initial", false)):
		return "城镇传送阵初始结契"
	return "抵达传送阵附近后点亮"


func waypoint_is_unlocked(waypoint_id: String, unlocked_ids: Array) -> bool:
	for entry in unlocked_ids:
		if String(entry) == waypoint_id:
			return true
	return false


func waypoint_level_ok(waypoint_id: String, level: int) -> bool:
	var wp := waypoint(waypoint_id)
	var unlock: Dictionary = wp.get("unlock", {}) if wp.get("unlock", {}) is Dictionary else {}
	return level >= int(unlock.get("level", 1))


func pois_for_map(map_id: String) -> Array:
	var raw: Variant = pois_by_map.get(map_id, [])
	return raw if raw is Array else []


func poi(poi_id: String) -> Dictionary:
	var entry: Variant = poi_by_id.get(poi_id, {})
	return entry if entry is Dictionary else {}


func portals_for_map(map_id: String) -> Array:
	var raw: Variant = portals_by_map.get(map_id, [])
	return raw if raw is Array else []


func portal(portal_id: String) -> Dictionary:
	var entry: Variant = portal_by_id.get(portal_id, {})
	return entry if entry is Dictionary else {}


func portal_target_map(portal_id: String) -> String:
	return String(portal(portal_id).get("target_map", ""))


func region_at(map_id: String, x: float, z: float) -> Dictionary:
	var regions: Variant = map_meta(map_id).get("regions", [])
	if not regions is Array:
		return {}
	var best: Dictionary = {}
	var best_area := INF
	for entry: Variant in regions:
		if not entry is Dictionary:
			continue
		var polygon: Variant = (entry as Dictionary).get("polygon_xz", [])
		if polygon is Array and (polygon as Array).size() >= 3 and _point_in_polygon(x, z, polygon):
			var area := _polygon_area(polygon)
			if area < best_area:
				best = entry
				best_area = area
	return best


func region_name(map_id: String, x: float, z: float) -> String:
	var region := region_at(map_id, x, z)
	return String(region.get("display_name", ""))


func in_forbid_region(map_id: String, x: float, z: float, mode: String) -> bool:
	var regions: Variant = map_meta(map_id).get("regions", [])
	if not regions is Array:
		return false
	for entry: Variant in regions:
		if not entry is Dictionary:
			continue
		var forbid: Variant = (entry as Dictionary).get("forbid", [])
		if not forbid is Array or not (forbid as Array).has(mode):
			continue
		var polygon: Variant = (entry as Dictionary).get("polygon_xz", [])
		if polygon is Array and _point_in_polygon(x, z, polygon):
			return true
	return false


func travel_rule(mode: String) -> Dictionary:
	var modes: Variant = travel.get("modes", {})
	if modes is Dictionary:
		var raw: Variant = (modes as Dictionary).get(mode, {})
		if raw is Dictionary:
			return raw
	return {}


func combat_lock_seconds() -> float:
	return float(int(travel.get("combat_lock_ticks", 0))) * 0.05


func item_id_for_mode(mode: String) -> String:
	return String(travel_rule(mode).get("item", ""))


func item_name(item_id: String) -> String:
	var raw: Variant = items.get(item_id, {})
	if raw is Dictionary:
		return String((raw as Dictionary).get("display_name", item_id))
	return item_id


func bag_stock(bag: Array, item_id: String) -> int:
	if item_id.is_empty():
		return 0
	var total := 0
	for entry: Variant in bag:
		if not entry is Dictionary:
			continue
		var record: Dictionary = entry
		if String(record.get("item", "")) == item_id and not bool(record.get("locked", false)):
			total += maxi(1, int(record.get("count", 1)))
	return total


func travel_gold(mode: String, cross_continent := false) -> int:
	var rule := travel_rule(mode)
	if mode == "waypoint" and cross_continent:
		return int(rule.get("cross_continent_gold", rule.get("gold", 0)))
	return int(rule.get("gold", 0))


# Mirrors the server's cost preference so the panel can show what will be spent.
func travel_cost_preview(mode: String, cross_continent: bool, bag: Array, currencies: Dictionary) -> Dictionary:
	var rule := travel_rule(mode)
	var item_id := String(rule.get("item", ""))
	var item_count := int(rule.get("item_count", 0))
	var gold := travel_gold(mode, cross_continent)
	var stock := bag_stock(bag, item_id) if not item_id.is_empty() else 0
	if not item_id.is_empty() and stock >= item_count and item_count > 0:
		return {
			"item": item_id, "item_count": item_count, "gold": 0, "has_item": true,
			"text": "%s ×%d" % [item_name(item_id), item_count],
		}
	var gold_have := int(currencies.get("gold", 0))
	var parts: Array[String] = []
	if gold > 0:
		parts.append("金币 ×%d" % gold)
	if not item_id.is_empty() and item_count > 0:
		parts.append("%s ×%d（无卷轴时）" % [item_name(item_id), item_count])
	return {
		"item": "" if gold > 0 else item_id, "item_count": 0 if gold > 0 else item_count,
		"gold": gold, "has_item": false,
		"text": " / ".join(parts), "affordable": gold_have >= gold,
	}


func travel_block_reason(mode: String, cross_continent: bool, bag: Array, currencies: Dictionary,
		travel_cd: int, in_combat_lock: bool, current_map: String, self_x: float, self_z: float) -> String:
	if travel_cd > 0:
		return "travel_cooldown"
	if in_combat_lock:
		return "in_combat"
	if mode == "waypoint":
		if in_forbid_region(current_map, self_x, self_z, mode):
			return "no_teleport_zone"
	elif mode == "town":
		if in_forbid_region(current_map, self_x, self_z, mode):
			return "no_teleport_zone"
	elif mode == "random":
		var rule := travel_rule("random")
		var allow: Variant = rule.get("allow_categories", [])
		if not allow is Array or not (allow as Array).has(map_category(current_map)):
			return "mode_forbidden"
		if in_forbid_region(current_map, self_x, self_z, mode):
			return "no_teleport_zone"
	else:
		return "unknown_travel_mode"
	var cost := travel_cost_preview(mode, cross_continent, bag, currencies)
	if not bool(cost.get("has_item", false)) and not bool(cost.get("affordable", true)):
		return "travel_cost"
	return ""


func travel_rule_preview(mode: String, cross_continent: bool) -> String:
	var rule := travel_rule(mode)
	var parts: Array[String] = []
	if mode == "waypoint":
		parts.append("金币 ×%d" % travel_gold(mode, cross_continent))
	else:
		var item_id := String(rule.get("item", ""))
		if not item_id.is_empty():
			parts.append("%s ×%d" % [item_name(item_id), int(rule.get("item_count", 1))])
		parts.append("无卷轴时消耗金币 ×%d" % int(rule.get("gold", 0)))
	parts.append("冷却 %.0f 秒" % (float(int(rule.get("cooldown_ticks", 0))) * 0.05))
	return " · ".join(parts)


# Breadth-first portal route over the atlas graph. Respects portal level gates
# first; if only higher-level portals connect the maps it reports level_too_low.
func plan_route(from_map: String, to_map: String, level: int) -> Dictionary:
	if from_map == to_map:
		return {"ok": true, "hops": [], "reason": ""}
	if not maps_meta.has(to_map) or not maps_meta.has(from_map):
		return {"ok": false, "hops": [], "reason": "unreachable"}
	var reachable: bool = false
	for map_id: Variant in maps_meta.keys():
		if String(map_id) == to_map:
			reachable = true
			break
	if not reachable:
		return {"ok": false, "hops": [], "reason": "unreachable"}
	var strict := _plan_route_bfs(from_map, to_map, level, true)
	if not strict.is_empty():
		return {"ok": true, "hops": strict, "reason": ""}
	var relaxed := _plan_route_bfs(from_map, to_map, level, false)
	if not relaxed.is_empty():
		return {"ok": false, "hops": relaxed, "reason": "level_too_low"}
	return {"ok": false, "hops": [], "reason": "unreachable"}


func _plan_route_bfs(from_map: String, to_map: String, level: int, respect_level: bool) -> Array:
	var prev: Dictionary = {}
	var visited: Dictionary = {from_map: true}
	var queue: Array[String] = [from_map]
	while not queue.is_empty():
		var current: String = queue.pop_front()
		var edges: Variant = portal_edges.get(current, [])
		if not edges is Array:
			continue
		for entry: Variant in edges:
			if not entry is Dictionary:
				continue
			var portal: Dictionary = entry
			var target := String(portal.get("target_map", ""))
			if target.is_empty() or visited.has(target):
				continue
			if respect_level and level < int(portal.get("min_level", 1)):
				continue
			visited[target] = true
			prev[target] = {"from": current, "portal": portal}
			if target == to_map:
				var hops: Array = []
				var node := to_map
				while node != from_map:
					var step: Dictionary = prev[node]
					var hop_portal: Dictionary = step["portal"]
					hops.append({
						"map": String(step["from"]), "target_map": node,
						"portal": String(hop_portal.get("id", "")),
						"portal_name": String(hop_portal.get("display_name", "")),
						"position_xz": hop_portal.get("position_xz", [0.0, 0.0]),
						"min_level": int(hop_portal.get("min_level", 1)),
					})
					node = String(step["from"])
				hops.reverse()
				return hops
			queue.append(target)
	return []


func world_art_path() -> String:
	var art := String(world.get("art", ""))
	if art.is_empty():
		return ""
	return "res://generated/atlas_art/" + art


func continent_art_path(continent_id: String) -> String:
	var art := String(continent(continent_id).get("art", ""))
	if art.is_empty():
		return ""
	return "res://generated/atlas_art/" + art


func map_texture_path(map_id: String) -> String:
	if map_id.is_empty():
		return ""
	var slug := map_id.get_slice(".", 1)
	return "res://generated/minimap_%s.png" % slug


func texture_for_path(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _texture_cache.has(path):
		return _texture_cache[path] as Texture2D
	if not ResourceLoader.exists(path):
		_texture_cache[path] = null
		return null
	var loaded: Resource = load(path)
	var texture := loaded as Texture2D
	_texture_cache[path] = texture
	return texture


func clear_texture_cache() -> void:
	_texture_cache.clear()


func world_art_size() -> Vector2:
	var texture := texture_for_path(world_art_path())
	return Vector2(texture.get_size()) if texture != null else WORLD_ART_SIZE


func continent_art_size(continent_id: String) -> Vector2:
	var texture := texture_for_path(continent_art_path(continent_id))
	return Vector2(texture.get_size()) if texture != null else CONTINENT_ART_SIZE


func map_art_size(map_id: String) -> Vector2:
	var mm: Dictionary = map_layout(map_id).get("minimap", {})
	if not mm.is_empty():
		return Vector2(float(mm.get("width_px", 640)), float(mm.get("height_px", 512)))
	return Vector2(640, 512)


static func _point_in_polygon(x: float, z: float, polygon: Array) -> bool:
	var inside := false
	var count := polygon.size()
	if count < 3:
		return false
	for index in count:
		var a: Variant = polygon[index]
		var b: Variant = polygon[(index + 1) % count]
		if not a is Array or not b is Array or (a as Array).size() < 2 or (b as Array).size() < 2:
			continue
		var ax := float((a as Array)[0])
		var az := float((a as Array)[1])
		var bx := float((b as Array)[0])
		var bz := float((b as Array)[1])
		if (az > z) != (bz > z):
			var cross := ax + (z - az) * (bx - ax) / (bz - az)
			if x < cross:
				inside = not inside
	return inside


static func _polygon_area(polygon: Array) -> float:
	var total := 0.0
	var count := polygon.size()
	for index in count:
		var a: Variant = polygon[index]
		var b: Variant = polygon[(index + 1) % count]
		if a is Array and b is Array and (a as Array).size() >= 2 and (b as Array).size() >= 2:
			total += float((a as Array)[0]) * float((b as Array)[1]) - float((b as Array)[0]) * float((a as Array)[1])
	return absf(total) * 0.5
