extends SceneTree

# 第一大陆地图套件：校验发布清单、贴图导入、20 张地图样式引用与旧地图回退。
const MANIFEST := "res://generated/map_kits.json"
const MAPS := "res://generated/maps.json"
const KIT_ID := "embermoon"
const THEMES := ["city", "wild", "crypt", "chasm", "mire", "forge", "frost", "eclipse"]
const GROUND_LAYERS := ["earth", "road", "paving"]
const SURFACES := ["paving", "road", "stone", "stone_light", "dark_stone", "deep_stone", "rock", "wood", "roof", "bark"]
const CONTINENT_MAPS := 20
const LEGACY_MAPS := ["nightfall_ashroad", "crown_sanctum", "frostfall_outpost"]


func _initialize() -> void:
	await process_frame
	var ok := _check_kits() and _check_styles()
	if ok:
		print("PASS Embermoon map kit manifest, textures, themes and map style references")
	quit(0 if ok else 1)


func _check_kits() -> bool:
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	if not manifest is Dictionary or manifest.get("schema_version") != 1:
		return _fail("map kit manifest is missing or invalid")
	var kits: Dictionary = manifest.get("kits", {})
	if not kits.has(KIT_ID):
		return _fail("manifest lacks kit " + KIT_ID)
	var kit: Dictionary = kits[KIT_ID]
	var textures: Dictionary = kit.get("textures", {})
	if textures.size() < 10:
		return _fail("kit textures incomplete")
	for tex_id: String in textures:
		for kind in ["diffuse", "normal", "arm"]:
			var resource := String(textures[tex_id].get(kind, ""))
			if not resource.begins_with("res://assets/generated/map_kit/") or not ResourceLoader.exists(resource, "Texture2D"):
				return _fail("kit texture not imported: %s %s" % [tex_id, kind])
	var themes: Dictionary = kit.get("themes", {})
	for theme: String in THEMES:
		if not themes.has(theme):
			return _fail("kit lacks theme " + theme)
		var surfaces: Dictionary = themes[theme].get("surfaces", {})
		var ground: Dictionary = surfaces.get("ground", {})
		for layer: String in GROUND_LAYERS:
			if not textures.has(String(ground.get(layer, {}).get("tex", ""))):
				return _fail("%s ground.%s uses an unknown texture" % [theme, layer])
		for key: String in SURFACES:
			var def: Dictionary = surfaces.get(key, {})
			if not textures.has(String(def.get("tex", ""))):
				return _fail("%s surface %s uses an unknown texture" % [theme, key])
			var expected_projection := 0 if key in ["paving", "road"] else 1
			if int(def.get("projection", 0)) != expected_projection:
				return _fail("%s surface %s has wrong projection" % [theme, key])
		var inlay: Dictionary = themes[theme].get("inlay", {})
		if not int(inlay.get("mode", -1)) in [0, 1, 2, 3]:
			return _fail("%s has invalid inlay mode" % theme)
	var city_inlay: Dictionary = themes["city"].get("inlay", {})
	if int(city_inlay.get("mode", 0)) != 1 or city_inlay.get("color") != "d8a55e":
		return _fail("city inlay does not match the selected 余火巡夜 direction")
	return true


func _check_styles() -> bool:
	var bundle: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAPS))
	if not bundle is Dictionary:
		return _fail("map bundle is missing")
	var maps: Dictionary = bundle.get("maps", {})
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	var themes: Dictionary = manifest["kits"][KIT_ID]["themes"]
	var checked := 0
	for map_id: String in maps:
		var slug := map_id.get_slice(".", 1)
		var style_text := FileAccess.get_file_as_string("res://generated/map_style_%s.json" % slug)
		if style_text.is_empty():
			continue
		var style: Variant = JSON.parse_string(style_text)
		if not style is Dictionary:
			return _fail("invalid style for " + slug)
		if slug in LEGACY_MAPS:
			if style.has("kit"):
				return _fail("legacy map should stay on flat palette materials: " + slug)
			continue
		var kit: Variant = style.get("kit")
		if not kit is Dictionary or kit.get("id") != KIT_ID:
			return _fail("first-continent map style lacks kit reference: " + slug)
		if not themes.has(String(kit.get("theme", ""))):
			return _fail("style theme is unknown: " + slug)
		if String(kit["theme"]) != String(style.get("biome", "")):
			return _fail("style theme does not match biome: " + slug)
		checked += 1
	if checked != CONTINENT_MAPS:
		return _fail("expected %d first-continent styles, found %d" % [CONTINENT_MAPS, checked])
	return true


func _fail(message: String) -> bool:
	push_error(message)
	return false
