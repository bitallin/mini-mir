extends RefCounted

# Shared marker vocabulary for the minimap and the big map. Static content
# markers come from the compiled atlas POIs; dynamic markers (self, nearby
# players, live monsters, quest targets, pins) come from the live state the
# stage already feeds to the HUD.

const MAP_DATA = preload("res://map/map_data.gd")

const ICON_NAMES := {
	"npc": "npc",
	"monster": "monster",
	"boss": "boss",
	"portal": "portal",
	"waypoint": "waypoint",
	"landmark": "landmark",
	"quest": "quest",
	"pin": "pin",
	"player": "player",
	"teammate": "player",
}
const KIND_COLORS := {
	"npc": Color("#f3cd7c"),
	"monster": Color("#f06a55"),
	"boss": Color("#e0443e"),
	"portal": Color("#8ee6d1"),
	"waypoint": Color("#7fd4b4"),
	"landmark": Color("#c8b79b"),
	"quest": Color("#ffd36e"),
	"pin": Color("#82cdff"),
	"player": Color("#8ee6d1"),
	"teammate": Color("#82cdff"),
	"cursor": Color("#fff1d6"),
}
const FILTER_ORDER := ["npc", "boss", "monster", "portal", "waypoint", "landmark"]
const FILTER_LABELS := {
	"npc": "NPC", "boss": "首领", "monster": "怪物",
	"portal": "入口", "waypoint": "传送阵", "landmark": "地标",
}


static func icon_name(kind: String) -> String:
	return String(ICON_NAMES.get(kind, "landmark"))


static func color_for(kind: String) -> Color:
	return KIND_COLORS.get(kind, Color("#c8b79b"))


static func label_for(kind: String, _map_data = null) -> String:
	return String(MAP_DATA.POI_KIND_LABELS.get(kind, kind))


static func default_filters() -> Dictionary:
	var filters: Dictionary = {}
	for kind in FILTER_ORDER:
		filters[kind] = true
	return filters


static func poi_to_marker(poi: Dictionary) -> Dictionary:
	var details: Dictionary = poi.get("details", {}) if poi.get("details", {}) is Dictionary else {}
	var pos: Array = poi.get("position_xz", [0.0, 0.0])
	var marker := {
		"id": String(poi.get("id", "")),
		"kind": String(poi.get("kind", "landmark")),
		"source": "poi",
		"map_id": String(poi.get("map", "")),
		"x": float(pos[0]) if pos.size() >= 2 else 0.0,
		"z": float(pos[1]) if pos.size() >= 2 else 0.0,
		"label": String(poi.get("display_name", "")),
		"subtitle": String(poi.get("subtitle", "")),
		"summary": String(poi.get("summary", "")),
		"details": details,
		"poi_id": String(poi.get("id", "")),
	}
	if String(marker["kind"]) == "waypoint":
		marker["waypoint_id"] = String(details.get("waypoint_id", ""))
	elif String(marker["kind"]) == "portal":
		marker["portal_id"] = String(details.get("portal_id", ""))
	return marker


static func build_markers(map_data: RefCounted, map_id: String, state: Dictionary, filters: Dictionary,
		include_live := true) -> Array[Dictionary]:
	var markers: Array[Dictionary] = []
	if map_data == null or not map_data.available():
		return markers
	for poi: Variant in map_data.pois_for_map(map_id):
		if not poi is Dictionary:
			continue
		var kind := String((poi as Dictionary).get("kind", ""))
		if not bool(filters.get(kind, true)):
			continue
		markers.append(poi_to_marker(poi))
	var current_map := String(state.get("map_id", ""))
	if include_live and current_map == map_id:
		for entry: Variant in state.get("monsters", []):
			if not entry is Dictionary:
				continue
			var monster: Dictionary = entry
			if int(monster.get("hp", 0)) <= 0:
				continue
			var pos: Vector3 = monster.get("world_pos", Vector3.ZERO)
			var kind := "boss" if bool(monster.get("boss", false)) else "monster"
			if not bool(filters.get(kind, true)):
				continue
			markers.append({
				"id": "live:" + String(monster.get("id", "")), "kind": kind, "source": "live",
				"map_id": map_id, "x": pos.x, "z": pos.z,
				"label": String(monster.get("name", "魔物")), "subtitle": "活动目标",
				"summary": "", "details": {}, "live": true,
			})
		for entry: Variant in state.get("remotes", []):
			if not entry is Dictionary:
				continue
			var remote: Dictionary = entry
			var pos: Vector3 = remote.get("world_pos", Vector3.ZERO)
			markers.append({
				"id": "teammate:" + String(remote.get("id", "")), "kind": "teammate", "source": "dynamic",
				"map_id": map_id, "x": pos.x, "z": pos.z,
				"label": String(remote.get("name", "同行者")), "subtitle": "同行者",
				"summary": "", "details": {}, "live": true,
			})
		for entry: Variant in state.get("quest_targets", []):
			if not entry is Dictionary:
				continue
			var target: Dictionary = entry
			markers.append({
				"id": String(target.get("id", "quest")), "kind": "quest", "source": "quest",
				"map_id": map_id, "x": float(target.get("x", 0.0)), "z": float(target.get("z", 0.0)),
				"label": String(target.get("label", "任务目标")), "subtitle": "任务",
				"summary": String(target.get("summary", "")), "details": {}, "live": false,
			})
	for entry: Variant in state.get("pins", []):
		if not entry is Dictionary:
			continue
		var pin: Dictionary = entry
		if String(pin.get("map_id", "")) != map_id:
			continue
		markers.append({
			"id": String(pin.get("id", "")), "kind": "pin", "source": "pin",
			"map_id": map_id, "x": float(pin.get("x", 0.0)), "z": float(pin.get("z", 0.0)),
			"label": String(pin.get("label", "标记")), "subtitle": "地图标记",
			"summary": String(pin.get("summary", "")), "details": {},
		})
	return markers


static func filtered_pois(map_data: RefCounted, map_id: String, filters: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if map_data == null or not map_data.available():
		return result
	for poi: Variant in map_data.pois_for_map(map_id):
		if not poi is Dictionary:
			continue
		if not bool(filters.get(String((poi as Dictionary).get("kind", "")), true)):
			continue
		result.append(poi)
	return result
