extends SceneTree

const HUD := preload("res://combat/combat_hud.gd")
const UI := preload("res://combat/combat_ui.gd")
const ONBOARDING := preload("res://combat/combat_onboarding.gd")
const MAPS := "res://generated/maps.json"
const MINIMAP := "res://generated/minimap_nightfall_ashroad.png"
const MAP_ID := "map.nightfall_ashroad"
const ONBOARDING_SAVE_PATH := "user://combat_hud_onboarding_smoke.cfg"

var hud: Control
var canvas: CanvasLayer
var size := Vector2(960, 540)
var notch := "none"
var errors: Array[String] = []


func _initialize() -> void:
	await process_frame
	ONBOARDING.save_path_override = ONBOARDING_SAVE_PATH
	_remove_onboarding_save()
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--hud-size="):
			var parts := option.trim_prefix("--hud-size=").split("x")
			if parts.size() == 2:
				size = Vector2(float(parts[0]), float(parts[1]))
		elif option == "--notch-left":
			notch = "left"
		elif option == "--notch-right":
			notch = "right"
	# The headless display driver can keep a square viewport despite --resolution.
	root.size = Vector2i(size)
	await process_frame
	var bundle: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MAPS))
	var record: Dictionary = bundle["maps"][MAP_ID]
	canvas = CanvasLayer.new()
	root.add_child(canvas)
	hud = HUD.new()
	canvas.add_child(hud)
	hud.set_anchors_preset(Control.PRESET_TOP_LEFT)
	hud.size = size
	hud.notch_left = notch == "left"
	hud.notch_right = notch == "right"
	hud.configure(record["layout"], "灰烬古道", load(MINIMAP) as Texture2D, _make_camera())
	hud.configure_growth(bundle.get("growth", {}).get(MAP_ID, {}))
	hud.configure_skills(bundle.get("combat", {}).get(MAP_ID, {}))
	hud.configure_quests(bundle.get("quests", {}).get(MAP_ID, []), bundle.get("npcs", {}).get(MAP_ID, []))
	hud.configure_portals(bundle.get("portals", {}).get(MAP_ID, []))
	await process_frame
	_check_layout()
	await _check_interaction()
	_check_world_labels()
	await _check_targeting()
	await _check_target_drops()
	await _check_growth_interaction()
	await _check_equipment_panel_extras()
	await _check_inventory_panel()
	await _check_consumables()
	await _check_upgrade_prompt()
	await _check_phase6_controls()
	await _check_phase7_controls()
	await _check_phase8_bulletin()
	await _check_moon_hud()
	await _check_hunt_hud()
	await _check_school_and_onboarding()
	await _check_visual_states()
	_remove_onboarding_save()
	ONBOARDING.save_path_override = ""
	if errors.is_empty():
		print("PASS combat HUD %dx%d notch=%s" % [int(size.x), int(size.y), notch])
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


func _remove_onboarding_save() -> void:
	var absolute := ProjectSettings.globalize_path(ONBOARDING_SAVE_PATH)
	if FileAccess.file_exists(ONBOARDING_SAVE_PATH) or FileAccess.file_exists(absolute):
		DirAccess.remove_absolute(absolute)


func _make_camera() -> Camera3D:
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = 7.0
	camera.position = Vector3(-30.0, 20.0, 35.0)
	root.add_child(camera)
	camera.look_at(Vector3(-30.0, 0.5, 19.0), Vector3.UP)
	camera.current = true
	return camera


func _fail(message: String) -> void:
	errors.append(message)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_fail(message)


func _rect_inside(inner: Rect2, outer: Rect2) -> bool:
	return outer.grow(0.5).encloses(inner)


func _overlaps(a: Rect2, b: Rect2) -> bool:
	return a.grow(-1.0).intersects(b.grow(-1.0))


func _check_layout() -> void:
	var rects: Dictionary = hud.layout_rects()
	var area: Rect2 = rects["area"]
	var expected := Rect2(Vector2.ZERO, size)
	if notch == "left":
		expected = Rect2(Vector2(44, 0), Vector2(size.x - 44, size.y))
	elif notch == "right":
		expected = Rect2(Vector2.ZERO, Vector2(size.x - 44, size.y))
	if not area.is_equal_approx(expected):
		_fail("safe area %s differs from expected %s" % [area, expected])
	var safe: Rect2 = rects["safe"]
	if not safe.is_equal_approx(area.grow(-12.0)):
		_fail("safe frame %s is not the 12px-inset design frame %s" % [safe, area.grow(-12.0)])
	var scale := float(rects["header_scale"])
	var identity: Rect2 = rects["identity"]
	var target: Rect2 = rects["target"]
	var nav: Rect2 = rects["nav"]
	var minimap: Rect2 = rects["minimap"]
	var stick: Rect2 = rects["stick"]
	var attack: Rect2 = rects["attack"]
	var chat: Rect2 = rects["chat"]
	var change: Rect2 = rects["change_server"]
	var bag: Rect2 = rects["bag"]
	var pickup: Rect2 = rects["pickup"]
	var skill: Rect2 = rects["skill"]
	var auto_rect: Rect2 = rects["auto"]
	var duel: Rect2 = rects["duel"]
	var event_rect: Rect2 = rects["event"]
	var quest: Rect2 = rects["quest"]
	var quest_heading: Rect2 = rects["quest_heading"]
	var footer: Rect2 = rects["footer"]
	var interact: Rect2 = rects["interact"]
	var dialogue: Rect2 = rects["dialogue"]
	var network: Rect2 = rects["network"]
	var actions: Rect2 = rects["actions"]
	var aim: Rect2 = rects["aim"]
	var cycle: Rect2 = rects["cycle"]
	var consumables_rect: Rect2 = rects["consumables"]
	var named := {
		"identity": identity, "target": target, "nav": nav, "minimap": minimap,
		"stick": stick, "attack": attack, "chat": chat, "change_server": change,
		"bag": bag, "pickup": pickup, "skill": skill, "auto": auto_rect, "duel": duel,
		"event": event_rect, "quest": quest, "quest_heading": quest_heading,
		"footer": footer, "interact": interact, "dialogue": dialogue, "network": network,
		"actions": actions, "aim": aim, "cycle": cycle, "consumables": consumables_rect,
	}
	for name: String in named:
		var rect: Rect2 = named[name]
		if not _rect_inside(rect, safe):
			_fail("%s %s leaves safe frame %s" % [name, rect, safe])
	if not _rect_inside(bag, nav):
		_fail("bag button is not a top-nav shortcut")
	if not _rect_inside(change, minimap):
		_fail("map line control is not inside the minimap group")
	if not _rect_inside(quest_heading, quest):
		_fail("quest heading is not the journal header")
	if (rects["nav_slots"] as Array).size() != 5:
		_fail("top nav should contain 5 shortcuts")
	if absf(identity.position.x - safe.position.x) > 1.0 or absf(identity.position.y - safe.position.y) > 1.0:
		_fail("identity is not anchored to the top-left safe corner")
	if absf(minimap.end.x - safe.end.x) > 1.0 or absf(minimap.position.y - safe.position.y) > 1.0:
		_fail("minimap is not anchored to the top-right safe corner")
	if absf(nav.end.x + scale - minimap.position.x) > 1.0:
		_fail("nav row is not docked left of the minimap")
	if absf(change.end.x - minimap.end.x) > 1.0 or absf(change.position.x - minimap.position.x) > 1.0:
		_fail("map line control is not right-aligned under the minimap")
	if absf(target.get_center().x - safe.get_center().x) > 1.0:
		_fail("target card is not centred in the safe frame")
	if absf(target.position.y - safe.position.y - 2.0 * scale) > 1.5:
		_fail("target card does not sit at the header's 2px offset")
	if absf(stick.size.x - 111.0) > 0.5:
		_fail("joystick diameter is not the designed 111px")
	if absf(attack.size.x - 93.0) > 0.5:
		_fail("attack diameter is not the designed 93px")
	if absf(skill.size.x - 58.0) > 0.5:
		_fail("skill diameter is not the designed 58px")
	var stick_center: Vector2 = rects["stick_center"]
	var attack_center: Vector2 = rects["attack_center"]
	if attack_center.distance_to(safe.end - Vector2(70.0, 88.0)) > 1.0:
		_fail("attack button drifts from the baseline bottom-right anchor")
	if stick_center.distance_to(safe.position + Vector2(105.5, safe.size.y - 106.5)) > 1.0:
		_fail("joystick drifts from the baseline bottom-left anchor")
	if not _rect_inside(consumables_rect, footer) or footer.end.y != safe.end.y:
		_fail("consumables must be within the bottom status strip")
	if chat.end.y > footer.position.y or chat.position.x != footer.position.x:
		_fail("chat should align above the status strip")
	if pickup.end.y > chat.position.y:
		_fail("pickup overlaps chat")
	if absf(network.position.x - safe.position.x - 6.0) > 1.0 or absf(network.end.y - (safe.end.y - 2.0)) > 1.0:
		_fail("network/status row is not anchored to the bottom-left safe edge")
	if absf(interact.get_center().x - safe.get_center().x) > 1.0 or interact.end.y > pickup.position.y:
		_fail("interact prompt is not centred above the pickup bar")
	var groups := {
		"identity": identity, "target": target, "nav": nav, "minimap": minimap,
		"event": event_rect, "quest": quest, "footer": footer, "stick": stick,
		"actions": actions, "duel": duel, "interact": interact, "pickup": pickup,
		"chat": chat, "network": network, "dialogue": dialogue,
	}
	var names: Array = groups.keys()
	for first in names.size():
		for second in range(first + 1, names.size()):
			var a_name: String = names[first]
			var b_name: String = names[second]
			if _overlaps(groups[a_name], groups[b_name]):
				_fail("%s overlaps %s" % [a_name, b_name])
	var circles := [
		["attack", attack_center, 46.5], ["skill", skill.get_center(), 29.0],
		["auto", auto_rect.get_center(), 20.0], ["aim", aim.get_center(), 20.0],
		["cycle", cycle.get_center(), 14.0],
	]
	for pair in [[0, 1], [0, 2], [0, 3], [0, 4], [1, 2], [1, 3], [2, 3], [2, 4]]:
		var a: Array = circles[pair[0]]
		var b: Array = circles[pair[1]]
		if (a[1] as Vector2).distance_to(b[1]) < float(a[2]) + float(b[2]) - 0.5:
			_fail("%s circle overlaps %s circle" % [a[0], b[0]])


func _push_touch(index: int, pressed: bool, point: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	event.position = point
	root.push_input(event, true)


func _push_drag(index: int, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = point
	root.push_input(event, true)


func _check_interaction() -> void:
	var rects: Dictionary = hud.layout_rects()
	var stick: Vector2 = rects["stick_center"]
	var attack: Vector2 = rects["attack_center"]
	if hud.move_vector() != Vector2.ZERO or hud.attack_down:
		_fail("HUD accepts input while offline")
	_push_touch(1, true, attack)
	await process_frame
	if hud.attack_down:
		_fail("attack button responds while offline")
	_push_touch(1, false, attack)
	hud.set_online(true)
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
	}, 18, 60, Vector2(-20, 20), Vector2(1, 0), false)
	await process_frame
	# Joystick holds an independent finger and clamps beyond its radius.
	_push_touch(2, true, stick)
	_push_drag(2, stick + Vector2(40, 0))
	await process_frame
	if hud.move_vector().x < 0.99 or absf(hud.move_vector().y) > 0.01:
		_fail("joystick drag did not map to a unit right vector: %s" % hud.move_vector())
	_push_drag(2, stick + Vector2(300, 0))
	await process_frame
	if hud.move_vector().length() > 1.001 or hud.move_vector().x < 0.99:
		_fail("joystick does not clamp to the unit circle")
	# Attack tap latches a press and drag-away cancels the hold.
	_push_touch(3, true, attack)
	await process_frame
	if not hud.attack_down or hud.attack_press_count != 1:
		_fail("attack press did not register exactly once")
	_push_drag(3, attack + Vector2(-100, 0))
	await process_frame
	if hud.attack_down:
		_fail("dragging off the attack button did not cancel the hold")
	_push_touch(3, false, attack + Vector2(-100, 0))
	# Releasing the attack finger must not reset the joystick finger.
	if hud.move_vector().x < 0.99:
		_fail("attack release disturbed the joystick finger")
	_push_touch(2, false, stick)
	await process_frame
	if hud.move_vector() != Vector2.ZERO:
		_fail("joystick release did not zero movement")
	# Space mirrors the attack hold and clears on release.
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	root.push_input(key, true)
	await process_frame
	if not hud.attack_down or hud.attack_press_count != 2:
		_fail("space press did not register an attack")
	var release := InputEventKey.new()
	release.keycode = KEY_SPACE
	release.pressed = false
	root.push_input(release, true)
	await process_frame
	if hud.attack_down:
		_fail("space release did not stop attacking")
	# Changing servers is only clickable when the platform enables it.
	hud.change_server_available = true
	var changed := [false]
	hud.change_server_requested.connect(func() -> void: changed[0] = true)
	var change_rect: Rect2 = rects["change_server"]
	_push_touch(4, true, change_rect.get_center())
	_push_touch(4, false, change_rect.get_center())
	await process_frame
	if not changed[0]:
		_fail("change-server control did not emit its signal")
	hud.change_server_available = false
	# Death cancels attack and joystick input even if a finger remains down.
	hud.set_self_state({
		"id": "self", "hp": 0, "max_hp": 120, "alive": false, "swing": 0, "respawn": 42,
	}, 18, 60, Vector2(-20, 20), Vector2(1, 0), false)
	await process_frame
	if hud.attack_down:
		_fail("death left the attack button held")
	if hud.move_vector() != Vector2.ZERO:
		_fail("death left the joystick active")
	_push_touch(5, true, attack)
	await process_frame
	if hud.attack_down:
		_fail("dead player can press attack")
	_push_touch(5, false, attack)
	# Reconnect reset leaves fresh state and blocks stale input.
	hud.set_online(false, "重新连接中…")
	await process_frame
	if hud.attack_down or hud.move_vector() != Vector2.ZERO or hud.online:
		_fail("offline transition did not reset HUD inputs")
	if hud.status_text != "重新连接中…":
		_fail("offline status text was not retained")


func _check_world_labels() -> void:
	hud.set_online(true)
	hud.set_crowd_count(32)
	hud.set_self_state({"id": "self", "hp": 120, "max_hp": 120, "alive": true},
		18, 60, Vector2(0, 19), Vector2.RIGHT, false)
	# Frame a group 30 m from the player, beyond every old label cutoff.
	var center := Vector3(-30, 0, 19)
	var actor := {"world_pos": center, "height_m": 1.6, "hp": 100, "max_hp": 100, "name": "守夜人"}
	var actors: Array[Dictionary] = [actor]
	var monsters: Array[Dictionary] = [actor, {"world_pos": center, "hp": 0},
		{"world_pos": Vector3(100, 0, 19), "hp": 100}]
	hud.set_npcs(actors)
	hud.set_portals(actors)
	hud.set_entities(monsters, actors)
	var drops: Array[Dictionary] = []
	for i in 8:
		drops.append({"id": str(i), "name": "失落月脊", "item": "item.lost_moonspine",
			"world_pos": center, "distance": 30.0, "owned_by_self": i % 2 == 0})
	drops.append({"id": "offscreen", "world_pos": Vector3(100, 0, 19)})
	hud.set_drops(drops)
	var area: Rect2 = hud.layout_rects()["area"]
	var labels: Array = hud.call("_layout_world_labels", area)
	_check(hud.label_stats["by_kind"] == {"npc": 1, "portal": 1, "remote": 1, "monster": 1, "drop": 8},
		"on-screen names were lost, or off-screen/dead targets included: %s" % [hud.label_stats])
	for entry: Dictionary in labels:
		var rect: Rect2 = entry["rect"]
		_check(area.encloses(rect), "label escaped safe area")
		if entry["kind"] == "drop":
			_check(entry["label"] == "失落月脊" and rect.size.x <= 40.0 and rect.size.y <= 26.0,
				"expected a compact name above a small icon: %s" % [rect.size])
			_check(hud.drop_at(rect.get_center()) == entry["view"]["id"], "stacked labels lost their own tap targets")
	_check(not hud.call("_pickup_button_active"), "distant visible loot became pickup-ready")
	if notch != "none":
		var edge := Vector2(2 if notch == "left" else size.x - 2, 280)
		drops[0]["world_pos"] = hud.camera.project_position(edge, 25.0)
		hud.call("_layout_world_labels", area)
		_check(area.has_point(hud.drop_anchor(drops[0])), "screen-edge loot should shift inside the safe area")
	# The head may leave the screen a few frames before the body.
	actor["world_pos"] = hud.camera.project_position(Vector2(area.get_center().x, 3), 25.0)
	_check(hud.call("_body_anchor", actor, area, 0.2) != Vector2.INF, "partly visible actor lost its label")
	hud.set_crowd_count(0)
	var empty: Array[Dictionary] = []
	hud.set_npcs(empty)
	hud.set_portals(empty)
	hud.set_entities(empty, empty)
	hud.set_drops(empty)


func _check_targeting() -> void:
	var requested: Array[String] = []
	var on_target := func(target_id: String) -> void:
		requested.append(target_id)
	hud.target_requested.connect(on_target)
	hud.set_online(true)
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
	}, 18, 60, Vector2(-30.0, 19.0), Vector2(1, 0), false)
	var monsters: Array[Dictionary] = [
		{
			"id": "monster.near", "name": "灰烬猎犬", "hp": 120, "max_hp": 150,
			"world_pos": Vector3(-28.5, 0, 19.0), "height_m": 1.5, "warning": 0,
			"telegraph_ticks": 12, "state": "chase",
		},
		{
			"id": "monster.far", "name": "灰烬猎犬", "hp": 150, "max_hp": 150,
			"world_pos": Vector3(-28.0, 0, 20.5), "height_m": 1.5, "warning": 0,
			"telegraph_ticks": 12, "state": "idle",
		},
		{
			"id": "monster.out", "name": "蚀骨守林兽", "hp": 300, "max_hp": 300,
			"world_pos": Vector3(-20.0, 0, 19.0), "height_m": 1.9, "warning": 0,
			"telegraph_ticks": 18, "state": "idle",
		},
	]
	var remotes: Array[Dictionary] = []
	hud.set_entities(monsters, remotes)
	hud.set_target({
		"name": "灰烬猎犬", "hp": 120, "max_hp": 150, "distance": 1.5, "warning": 0, "selected": false,
	}, "monster.near")
	await process_frame
	var near_point: Vector2 = hud.call("_project", Vector3(-28.5, 0.8, 19.0))
	var out_point: Vector2 = hud.call("_project", Vector3(-20.0, 0.8, 19.0))
	if near_point == Vector2.INF:
		_fail("camera did not project the near monster")
		hud.target_requested.disconnect(on_target)
		return
	if hud.monster_at(near_point) != "monster.near":
		_fail("monster hit test missed the near monster body: %s" % str(hud.monster_at(near_point)))
	if hud.monster_at(out_point) != "":
		_fail("monster outside the selection range was hit-testable")
	_push_touch(31, true, near_point)
	_push_touch(31, false, near_point)
	await process_frame
	if requested.size() != 1 or requested[0] != "monster.near":
		_fail("tapping a monster did not request target selection: %s" % [requested])
	requested.clear()
	hud.set_target({
		"name": "灰烬猎犬", "hp": 120, "max_hp": 150, "distance": 1.5, "warning": 0, "selected": true,
	}, "monster.near")
	await process_frame
	var target_rect: Rect2 = hud.layout_rects()["target"]
	_push_touch(32, true, target_rect.get_center())
	_push_touch(32, false, target_rect.get_center())
	await process_frame
	if requested.size() != 1 or requested[0] != "":
		_fail("tapping the locked target card did not release the target: %s" % [requested])
	requested.clear()
	_push_touch(33, true, near_point)
	_push_touch(33, false, near_point)
	await process_frame
	if requested.size() != 1 or requested[0] != "":
		_fail("tapping the locked monster did not toggle the target off: %s" % [requested])
	requested.clear()
	hud.set_target({
		"name": "灰烬猎犬", "hp": 120, "max_hp": 150, "distance": 1.5, "warning": 0, "selected": false,
	}, "monster.near")
	await process_frame
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	root.push_input(tab, true)
	await process_frame
	if requested.size() != 1 or requested[0] != "monster.far":
		_fail("Tab did not cycle to the next in-range monster: %s" % [requested])
	requested.clear()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = near_point
	root.push_input(click, true)
	await process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = near_point
	root.push_input(release, true)
	await process_frame
	if requested.size() != 1 or requested[0] != "monster.near":
		_fail("mouse click on a monster did not request target selection: %s" % [requested])
	hud.target_requested.disconnect(on_target)
	hud.set_target({}, "")
	var no_monsters: Array[Dictionary] = []
	hud.set_entities(no_monsters, remotes)


func _check_target_drops() -> void:
	hud.set_online(true)
	var drops := [
		"item.ember_dust", "item.health_potion", "item.crown_moonspine", "item.ashbead_amulet",
		"item.moon_shard", "item.greater_potion", "item.night_tome", "item.eclipse_shardblade",
		"item.lost_moonspine", "item.random_scroll", "item.return_scroll",
	]
	hud.set_target({
		"name": "灰烬猎犬", "hp": 120, "max_hp": 150, "distance": 1.5, "warning": 0,
		"selected": true, "drops": drops,
	}, "monster.near")
	await process_frame
	var preview: Dictionary = hud.target_drop_preview()
	var items: Array = preview["items"]
	var ids: Array[String] = []
	for item in items:
		ids.append(String(item["id"]))
	var expected := [
		"item.crown_moonspine", "item.eclipse_shardblade", "item.lost_moonspine",
		"item.ashbead_amulet", "item.moon_shard", "item.ember_dust",
		"item.greater_potion", "item.health_potion",
	]
	_check(ids == expected, "drop preview order mismatch: %s" % [ids])
	_check(int(preview["hidden"]) == 3, "drop preview hidden count mismatch: %s" % [str(preview)])
	var rects: Dictionary = hud.layout_rects()
	var slots: Array = rects["target_drops"]
	var more: Rect2 = rects["target_drop_more"]
	var bar: Rect2 = rects["target_drop_bar"]
	var target_rect: Rect2 = rects["target"]
	_check(slots.size() == 8, "drop preview did not cap at 8 icons: %d" % slots.size())
	_check(more.has_area(), "drop preview question-mark affordance missing")
	_check(bar.position.y >= target_rect.end.y - 0.5, "drop preview bar overlaps the target card")
	_check(_rect_inside(bar, rects["safe"]), "drop preview bar leaves the safe frame")
	for index in slots.size():
		_check(_rect_inside(slots[index], bar), "drop icon %d is outside the drop bar" % index)
		_check(not _overlaps(slots[index], target_rect), "drop icon %d overlaps the target card" % index)
	_check(_rect_inside(more, bar), "question-mark slot is outside the drop bar")
	# Tap toggles a pinned detail card; tapping elsewhere dismisses it.
	_tap((slots[0] as Rect2).get_center(), 52)
	await process_frame
	_check(hud.target_drop_active() == 0, "tapping a drop icon did not open its detail card")
	_tap((slots[0] as Rect2).get_center(), 53)
	await process_frame
	_check(hud.target_drop_active() == -1, "tapping the active drop icon did not close its detail card")
	_tap((slots[1] as Rect2).get_center(), 54)
	await process_frame
	_check(hud.target_drop_active() == 1, "tapping a second drop icon did not switch the detail card")
	var padding := Rect2(bar.position, Vector2(4.0, bar.size.y))
	_tap(padding.get_center(), 55)
	await process_frame
	_check(hud.target_drop_active() == -1, "tapping outside drop icons did not dismiss the detail card")
	# Hover previews a drop icon and clears when the pointer leaves.
	var motion := InputEventMouseMotion.new()
	motion.position = (slots[3] as Rect2).get_center()
	root.push_input(motion, true)
	await process_frame
	_check(hud.target_drop_active() == 3, "hovering a drop icon did not show its detail card")
	motion = InputEventMouseMotion.new()
	motion.position = padding.get_center()
	root.push_input(motion, true)
	await process_frame
	_check(hud.target_drop_active() == -1, "leaving drop icons did not hide the hover detail card")
	_tap(more.get_center(), 56)
	await process_frame
	_check(hud.target_drop_active() == HUD.TARGET_DROP_MORE,
		"tapping the question mark did not show the extra-drop hint")
	# Fewer than 8 drops never show a hidden count and switching targets closes the card.
	hud.set_target({
		"name": "蚀骨守林兽", "hp": 200, "max_hp": 300, "distance": 2.0, "warning": 0,
		"selected": false, "drops": ["item.ember_dust", "item.health_potion", "item.boss_missing"],
	}, "monster.far")
	await process_frame
	preview = hud.target_drop_preview()
	_check((preview["items"] as Array).size() == 2 and int(preview["hidden"]) == 0,
		"unknown or small drop lists were not handled: %s" % [str(preview)])
	rects = hud.layout_rects()
	_check((rects["target_drops"] as Array).size() == 2, "few drops did not lay out exactly")
	_check((rects["target_drop_more"] as Rect2).has_area(), "question-mark icon missing for small drop lists")
	_check(hud.target_drop_active() == -1, "switching target did not close the drop detail card")
	var detail: Dictionary = hud.call("_target_drop_lines",
		(hud.get("_target_drops") as Array)[0] as Dictionary)
	_check(String(detail.get("sub", "")).contains("材料"), "material detail subtitle missing: %s" % [str(detail)])
	hud.set_target({}, "")
	hud.set_online(false)
	await process_frame


func _key(code: int, pressed := true) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	root.push_input(event, true)


func _tap(point: Vector2, index := 70) -> void:
	_push_touch(index, true, point)
	_push_touch(index, false, point)


func _growth_state(equipped: String, attack: int, bag: Array) -> Dictionary:
	return {
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"growth": {
			"level": 6, "xp": 25, "xp_next": 100, "attack": attack,
			"equipped": equipped, "bag": bag,
		},
	}


func _check_growth_interaction() -> void:
	hud.set_online(true)
	var starter: Dictionary = {"id": "starter", "item": "item.moss_iron_spear"}
	var drop_one: Dictionary = {"id": "drop.1", "item": "item.lost_moonspine"}
	var drop_two: Dictionary = {"id": "drop.2", "item": "item.lost_moonspine"}
	hud.set_self_state(_growth_state("starter", 60, [starter]), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	if not hud.has_growth or hud.self_level != 6 or hud.self_attack != 60 or hud.self_weapon_name != "苔铁叶矛":
		_fail("growth identity did not parse the starter state")
	# Bag button opens the modal and blocks movement/attack input.
	var bag_rect: Rect2 = hud.layout_rects()["bag"]
	_tap(bag_rect.get_center(), 41)
	await process_frame
	if not hud.bag_open():
		_fail("bag button did not open the bag")
	if hud.move_vector() != Vector2.ZERO or hud.attack_down:
		_fail("open bag did not block movement/attack")
	_key(KEY_ESCAPE)
	await process_frame
	if hud.bag_open():
		_fail("Escape did not close the bag")
	# The top-nav character entry opens an independent character window.
	var nav_slots: Array = hud.layout_rects()["nav_slots"]
	_tap((nav_slots[2] as Rect2).get_center(), 40)
	await process_frame
	if not hud.bag_open():
		_fail("character nav button did not open the panel")
	_key(KEY_ESCAPE)
	await process_frame
	if hud.bag_open():
		_fail("Escape did not close the panel after nav open")
	_key(KEY_B)
	await process_frame
	if not hud.bag_open():
		_fail("B key did not open the bag")
	var equipped_requests: Array[String] = []
	var discard_requests: Array[String] = []
	hud.equip_requested.connect(func(item_id: String) -> void: equipped_requests.append(item_id))
	hud.discard_requested.connect(func(item_id: String, _count: int) -> void: discard_requests.append(item_id))
	hud.set_self_state(_growth_state("starter", 60, [starter, drop_one, drop_two]), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	var bag: Control = hud.get("_bag")
	if bag == null or not bag.is_open():
		_fail("bag node missing or closed on state update")
		return
	var bag_rects: Dictionary = bag.layout_rects()
	_check_panel_layout(bag_rects)
	var slots: Array = bag_rects["slots"]
	_tap((slots[_cell_for(bag, "drop.1")] as Rect2).get_center(), 42)
	await process_frame
	if String(bag.selected_id) != "drop.1":
		_fail("tapping a bag slot did not select it")
	_tap((slots[20] as Rect2).get_center(), 41)
	await process_frame
	if String(bag.selected_id) != "drop.1":
		_fail("tapping an empty bag slot changed selection")
	_tap((bag_rects["equip"] as Rect2).get_center(), 43)
	await process_frame
	if equipped_requests != ["drop.1"]:
		_fail("equip button did not emit equip_requested: %s" % [equipped_requests])
	equipped_requests.clear()
	hud.set_self_state(_growth_state("drop.1", 80, [starter, drop_one, drop_two]), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	if hud.self_attack != 80 or hud.self_weapon_name != "失落月脊" or hud.self_weapon_rarity != "rare":
		_fail("identity did not follow equipped rare weapon and attack")
	# Equipped item cannot be discarded.
	_tap(bag_rects.more.get_center(), 70)
	var details: Dictionary = bag.layout_rects()
	_tap((details["discard"] as Rect2).get_center(), 44)
	await process_frame
	if not discard_requests.is_empty() or bool(bag.confirm_discard):
		_fail("equipped item discard was accepted")
	# Starter item cannot be discarded.
	_tap(details.more.get_center(), 71)
	_tap((slots[_cell_for(bag, "starter")] as Rect2).get_center(), 45)
	_tap(bag_rects.more.get_center(), 72)
	await process_frame
	_tap((details["discard"] as Rect2).get_center(), 46)
	await process_frame
	if not discard_requests.is_empty() or bool(bag.confirm_discard):
		_fail("starter item discard was accepted")
	# Unequipped rare item needs a second tap to confirm.
	_tap(details.more.get_center(), 71)
	_tap((slots[_cell_for(bag, "drop.2")] as Rect2).get_center(), 47)
	_tap(bag_rects.more.get_center(), 72)
	await process_frame
	_tap((details["discard"] as Rect2).get_center(), 48)
	await process_frame
	if not discard_requests.is_empty() or not bool(bag.confirm_discard):
		_fail("first discard tap did not arm confirmation")
	_tap((details["discard"] as Rect2).get_center(), 49)
	await process_frame
	if discard_requests != ["drop.2"]:
		_fail("second discard tap did not emit discard_requested: %s" % [discard_requests])
	discard_requests.clear()
	# A snapshot that changes the selected slot disarms an armed discard confirmation.
	_tap((details["discard"] as Rect2).get_center(), 54)
	await process_frame
	if not bool(bag.confirm_discard):
		_fail("discard confirmation was not armed before the state change")
	hud.set_self_state(_growth_state("drop.1", 80, [starter, drop_one]), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	if bool(bag.confirm_discard):
		_fail("bag state change left discard confirmation armed")
	# Close via close control.
	_tap((bag_rects["close"] as Rect2).get_center(), 50)
	await process_frame
	if hud.bag_open():
		_fail("bag close control did not close the bag")
	# Drop badge, pickup button, F key and pending lock.
	var pickup_requests: Array[String] = []
	hud.pickup_requested.connect(func(drop_id: String) -> void: pickup_requests.append(drop_id))
	hud.set_self_state(_growth_state("starter", 60, [starter]), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	var drop_view := {
		"id": "drop.1", "item": "item.lost_moonspine", "name": "失落月脊", "rarity": "rare",
		"attack_bonus": 20, "world_pos": Vector3(-30, 0, 19), "owner": "self",
		"owned_by_self": true, "in_range": true, "distance": 1.2, "starter": false,
	}
	var drop_views: Array[Dictionary] = [drop_view]
	hud.set_drops(drop_views)
	await process_frame
	if not bool(hud.call("_pickup_button_active")):
		_fail("pickup button inactive for an in-range drop")
	var pickup_rect: Rect2 = hud.layout_rects()["pickup"]
	_tap(pickup_rect.get_center(), 51)
	await process_frame
	if pickup_requests != ["drop.1"]:
		_fail("pickup button did not emit pickup_requested: %s" % [pickup_requests])
	pickup_requests.clear()
	_key(KEY_F)
	await process_frame
	if pickup_requests != ["drop.1"]:
		_fail("F key did not emit pickup_requested: %s" % [pickup_requests])
	pickup_requests.clear()
	var anchor: Vector2 = hud.drop_anchor(drop_view)
	if anchor == Vector2.INF:
		_fail("drop anchor did not project")
	elif hud.drop_at(anchor) != "drop.1":
		_fail("drop hit test missed the badge: %s" % hud.drop_at(anchor))
	else:
		_tap(anchor, 52)
		await process_frame
		if pickup_requests != ["drop.1"]:
			_fail("tapping drop badge did not emit pickup_requested: %s" % [pickup_requests])
	pickup_requests.clear()
	# Dead players cannot request pickups by tapping a drop badge.
	var dead_drop_state := _growth_state("starter", 60, [starter])
	dead_drop_state["hp"] = 0
	dead_drop_state["alive"] = false
	dead_drop_state["respawn"] = 60
	hud.set_self_state(dead_drop_state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_tap(anchor, 56)
	await process_frame
	if not pickup_requests.is_empty():
		_fail("dead player emitted a pickup request from the drop badge")
	hud.set_self_state(_growth_state("starter", 60, [starter]), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	# Fixed attack control takes priority over a drop badge projected under it.
	var attack_center: Vector2 = hud.attack_center()
	var projected: Vector3 = hud.camera.project_position(attack_center, 5.0)
	var button_drop := drop_view.duplicate(true)
	button_drop["id"] = "drop.9"
	button_drop["world_pos"] = projected
	var button_views: Array[Dictionary] = [button_drop]
	hud.set_drops(button_views)
	await process_frame
	var shifted_drop: Vector2 = hud.drop_anchor(button_drop)
	_check(hud.drop_at(shifted_drop) == "drop.9" and not hud.layout_rects()["attack"].has_point(shifted_drop),
		"drop badge must move out from under the attack button and remain tappable")
	var presses: int = int(hud.attack_press_count)
	_tap(attack_center, 57)
	await process_frame
	if int(hud.attack_press_count) != presses + 1 or not pickup_requests.is_empty():
		_fail("attack button lost priority to an overlapping drop badge")
	hud.set_drops(drop_views)
	await process_frame
	hud.set_pickup_pending(true, "drop.1")
	await process_frame
	_tap(pickup_rect.get_center(), 53)
	await process_frame
	if not pickup_requests.is_empty():
		_fail("pending pickup accepted a duplicate request")
	hud.set_pickup_pending(false, "")
	var far_view := drop_view.duplicate(true)
	far_view["in_range"] = false
	far_view["distance"] = 3.5
	far_view["world_pos"] = Vector3(-27.5, 0, 19)
	var far_views: Array[Dictionary] = [far_view]
	hud.set_drops(far_views)
	await process_frame
	if bool(hud.call("_pickup_button_active")):
		_fail("pickup button active for an out-of-range drop")
	var other_view := far_view.duplicate(true)
	other_view["in_range"] = true
	other_view["distance"] = 1.0
	other_view["owned_by_self"] = false
	other_view["owner"] = "other"
	var other_views: Array[Dictionary] = [other_view]
	hud.set_drops(other_views)
	await process_frame
	if not bool(hud.call("_pickup_button_active")):
		_fail("pickup button inactive for another player's in-range drop")
	for pair in [
		["", "营地内无法战斗"], ["too_far", "距离过远"], ["not_owner", "归属他人"],
		["bag_full", "行囊已满"], ["drop_gone", "已被拾取"], ["not_owned", "未持有该武器"],
		["protected", "初始武器无法丢弃"], ["equipped", "已穿戴武器无法丢弃"],
		["dead", "倒地时无法操作"], ["busy", "正在拾取中"], ["request_conflict", "请求冲突"],
	]:
		if UI.denial_text(pair[0]) != pair[1]:
			_fail("denial copy mismatch for %s: %s" % [pair[0], UI.denial_text(pair[0])])
	# Floating combat text shifts below an active banner instead of hiding behind it.
	hud.clear_transients()
	hud.add_banner("月脉回响 · 稀有掉落", Color("#82cdff"), 1.8)
	var area: Rect2 = hud.layout_rects()["area"]
	var banner_rects: Array[Rect2] = hud.call("_banner_rects", area)
	if banner_rects.size() != 1:
		_fail("banner rect helper did not return the active banner")
	else:
		var banner: Rect2 = banner_rects[0]
		var covered := Vector2(area.get_center().x, banner.position.y + 20.0)
		var shifted: Vector2 = hud.call("_avoid_banners", covered, 16, banner_rects)
		if shifted.y < banner.end.y + 16.0:
			_fail("float under the banner was not shifted below it")
		var clear_point := Vector2(area.get_center().x, banner.end.y + 70.0)
		var unchanged: Vector2 = hud.call("_avoid_banners", clear_point, 16, banner_rects)
		if not unchanged.is_equal_approx(clear_point):
			_fail("float clear of the banner was moved")
		var first_point := Vector2(area.get_center().x, area.end.y - 120.0)
		var placed: Array[Rect2] = [hud.call("_float_rect", first_point, 16)]
		var stacked: Vector2 = hud.call("_stack_floater", first_point + Vector2(0, 6), 16, placed, banner_rects)
		if stacked.y >= first_point.y - 16.0:
			_fail("overlapping floater was not shifted upward")
		var clear_float := Vector2(area.get_center().x + 220.0, first_point.y)
		var clear_stacked: Vector2 = hud.call("_stack_floater", clear_float, 16, placed, banner_rects)
		if not clear_stacked.is_equal_approx(clear_float):
			_fail("non-overlapping floater was moved")
		var below_banner := Vector2(area.get_center().x, banner.end.y + 20.0)
		var near_placed: Array[Rect2] = [hud.call("_float_rect", below_banner, 16)]
		var lowered: Vector2 = hud.call("_stack_floater", below_banner + Vector2(0, 6), 16, near_placed, banner_rects)
		if lowered.y <= below_banner.y:
			_fail("floater blocked by a banner did not shift downward")
	hud.clear_transients()
	# Death while the bag is open closes the modal so the death overlay is visible.
	_key(KEY_B)
	await process_frame
	if not hud.bag_open():
		_fail("B did not reopen the bag before the death check")
		return
	var dead_state := _growth_state("starter", 60, [starter])
	dead_state["hp"] = 0
	dead_state["alive"] = false
	dead_state["respawn"] = 60
	hud.set_self_state(dead_state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	if hud.bag_open():
		_fail("death while the bag was open did not close the bag")
		return
	hud.set_self_state(_growth_state("starter", 60, [starter]), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	# Losing the connection closes the bag and clears drops/growth.
	_key(KEY_B)
	await process_frame
	hud.set_online(false, "连接已断开")
	await process_frame
	if hud.bag_open() or not hud.drop_views.is_empty() or hud.has_growth:
		_fail("offline transition did not clear bag/drops/growth")


func _cell_for(bag: Control, instance_id: String) -> int:
	var cell := int(bag.call("_cell_of_entry", instance_id))
	if cell < 0:
		_fail("instance %s is not visible on the current bag page" % instance_id)
		return 0
	return cell


func _check_panel_layout(bag_rects: Dictionary) -> void:
	var area: Rect2 = hud.layout_rects()["area"]
	var panel: Rect2 = bag_rects["panel"]
	if not _rect_inside(panel, area):
		_fail("equipment panel is outside the safe area: %s vs %s" % [panel, area])
	_check(panel.size.x < area.size.x * 0.5, "bag exceeds half screen")
	_check(not bag_rects.has("slot_rows") and not bag_rects.has("main_tabs"), "character controls in inventory")
	var controls: Array = []
	for key in ["close","card","equip","capacity","pager_prev","pager_next","sort_all","action_enhance","action_salvage","more"]:
		controls.append(bag_rects[key])
	_check(bag_rects.tabs.size()==5 and bag_rects.slots.size()==24,"inventory grid mismatch")
	controls.append_array(bag_rects.tabs)
	controls.append_array(bag_rects.slots)
	for i in controls.size():
		_check(_rect_inside(controls[i],panel),"inventory control outside safe panel")
		for j in i:
			_check(not _overlaps(controls[i],controls[j]),"inventory controls overlap")


func _check_equipment_panel_extras() -> void:
	hud.set_online(true)
	var items: Dictionary = hud.get("growth_items")
	var epic_def := {
		"id": "item.test_epic_ring", "display_name": "测试月戒", "asset": "asset.gear_moon_ring",
		"slot": "ring", "rarity": "epic", "attack_bonus": 5, "defense_bonus": 2,
		"max_hp_bonus": 8, "tier": 3, "level_req": 1, "starter": false,
		"affix_pool": ["affix.keen", "affix.vital"],
		"unique_effect": {"id": "effect.moon_haste", "display_name": "烬月余韵",
			"description": "月辉解放后 6 秒内攻击速度 +15%。"},
	}
	var rare_def := {
		"id": "item.test_rare_ring", "display_name": "测试铜戒", "asset": "asset.gear_ash_ring",
		"slot": "ring", "rarity": "rare", "attack_bonus": 2, "defense_bonus": 0,
		"max_hp_bonus": 0, "tier": 1, "level_req": 1, "starter": false,
		"affix_pool": ["affix.keen"],
	}
	items["item.test_epic_ring"] = epic_def
	items["item.test_rare_ring"] = rare_def
	var starter: Dictionary = {"id": "starter", "item": "item.moss_iron_spear"}
	var epic_entry := {
		"id": "drop.epic", "item": "item.test_epic_ring",
		"affixes": [
			{"id": "affix.keen", "stat": "attack", "value": 6},
			{"id": "affix.vital", "stat": "max_hp", "value": 20},
		],
		"perfect": true,
	}
	var rare_entry := {
		"id": "drop.ring", "item": "item.test_rare_ring",
		"affixes": [{"id": "affix.keen", "stat": "attack", "value": 3}], "perfect": false,
	}
	var state := _growth_state("starter", 60, [starter, epic_entry, rare_entry])
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_key(KEY_B)
	await process_frame
	var bag: Control = hud.get("_bag")
	if bag == null or not bag.is_open():
		_fail("panel did not open for epic two-affix state")
		return
	var bag_rects: Dictionary = bag.layout_rects()
	var precise_text := String(bag.call("_affix_text", {"id": "affix.precise", "stat": "crit_rate", "value": 2}))
	_check(precise_text.contains("暴击率") and precise_text.contains("%"), "new affix stat label: %s" % precise_text)
	var ember_summary := String(bag.call("_set_bonus_summary", "set.emberforge", 6))
	_check(ember_summary.contains("余烬回响") and ember_summary.contains("+20%"),
		"emberforge set summary: %s" % ember_summary)
	var ash_summary := String(bag.call("_set_bonus_summary", "set.ashhide", 6))
	_check(ash_summary.contains("生命+15") and ash_summary.contains("免伤+2%") and ash_summary.contains("定力+5%"),
		"ashhide set summary: %s" % ash_summary)
	var moon_summary := String(bag.call("_set_bonus_summary", "set.moonward", 6))
	_check(moon_summary.contains("月相共鸣") and moon_summary.contains("20%"),
		"moonward set summary: %s" % moon_summary)
	_key(KEY_ESCAPE)
	await process_frame
	_tap(hud.layout_rects().nav_slots[2].get_center(), 61)
	await process_frame
	var character:Dictionary=bag.layout_rects()
	_check(character.slot_rows.size()==12 and not character.has("slots"), "paper doll layout")
	_tap(character.slot_rows[6].get_center(),63)
	await process_frame
	var slots: Array = bag.layout_rects().slots
	_tap((slots[_cell_for(bag, "drop.epic")] as Rect2).get_center(), 64)
	await process_frame
	if String(bag.get("selected_id")) != "drop.epic" or String(bag.get("selected_slot")) != "ring_1":
		_fail("epic ring selection lost the targeted slot")
	if not bool(bag.can_equip()):
		_fail("two-affix epic ring should be equippable")
	var slot_equips: Array = []
	var unequips: Array = []
	var legacy_equips: Array = []
	hud.equip_slot_requested.connect(func(item_id: String, slot: String) -> void:
		slot_equips.append([item_id, slot]))
	hud.unequip_requested.connect(func(item_id: String, slot: String) -> void:
		unequips.append([item_id, slot]))
	hud.equip_requested.connect(func(item_id: String) -> void: legacy_equips.append(item_id))
	_tap((bag_rects["equip"] as Rect2).get_center(), 65)
	await process_frame
	if slot_equips != [["drop.epic", "ring_1"]] or not legacy_equips.is_empty():
		_fail("slot-targeted equip did not emit equip_slot_requested: %s %s" % [slot_equips, legacy_equips])
	var equipped := _growth_state("starter", 77, [starter, epic_entry, rare_entry])
	equipped["growth"]["equipment"] = {"weapon": "starter", "ring_1": "drop.epic"}
	equipped["growth"]["defense"] = 2
	equipped["growth"]["max_hp"] = 148
	hud.set_self_state(equipped, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	if String(bag.get("selected_id")) != "drop.epic":
		_fail("state update lost the selected epic ring")
	_tap((bag_rects["equip"] as Rect2).get_center(), 66)
	await process_frame
	if unequips != [["drop.epic", "ring_1"]]:
		_fail("equipped item primary button did not emit unequip_requested: %s" % [unequips])
	_key(KEY_ESCAPE)
	await process_frame
	if hud.bag_open():
		_fail("panel did not close after epic two-affix check")



func _inventory_test_state() -> Dictionary:
	var bag_entries: Array = [
		{"id": "starter", "item": "item.moss_iron_spear"},
		{"id": "eq.armor", "item": "item.ashhide_vest", "enhance": 1},
		{"id": "eq.helm", "item": "item.ashhide_helm", "new": true},
		{"id": "rare.bracer", "item": "item.emberforged_bracer",
			"affixes": [{"id": "affix.keen", "stat": "attack", "value": 4}], "new": true},
		{"id": "epic.ring", "item": "item.moonoath_ring", "perfect": true, "new": true},
		{"id": "locked.plate", "item": "item.emberforged_plate", "locked": true},
		{"id": "perfect.vest", "item": "item.ashhide_vest", "perfect": true},
		{"id": "common.helm", "item": "item.ashhide_helm"},
		{"id": "potion.1", "item": "item.health_potion", "count": 3, "new": true},
		{"id": "potion.2", "item": "item.greater_potion", "count": 2},
		{"id": "potion.locked", "item": "item.health_potion", "count": 2, "locked": true},
		{"id": "mat.dust", "item": "item.ember_dust", "count": 5, "new": true},
		{"id": "mat.shard", "item": "item.moon_shard", "count": 2},
		{"id": "special.tome", "item": "item.night_tome", "count": 2},
	]
	for index in 26:
		bag_entries.append({"id": "fill.%d" % index, "item": "item.cryptbone_blade", "new": index < 3})
	return {
		"id": "self", "hp": 40, "max_hp": 180, "alive": true, "swing": 0, "respawn": 0,
		"growth": {
			"level": 5, "xp": 20, "xp_next": 260, "attack": 88, "defense": 12, "max_hp": 180,
			"equipped": "starter", "equipment": {"weapon": "starter", "armor": "eq.armor"},
			"currencies": {"gold": 500, "moon_essence": 20}, "bag_capacity": 200,
			"bag": bag_entries,
		},
	}


func _set_bag_entry_fields(state: Dictionary, instance_id: String, fields: Dictionary) -> void:
	var growth: Dictionary = state["growth"]
	for entry_item in growth.get("bag", []):
		if entry_item is Dictionary and String((entry_item as Dictionary).get("id", "")) == instance_id:
			for key in fields.keys():
				(entry_item as Dictionary)[key] = fields[key]
			return


func _reset_bag_view(bag: Control) -> void:
	bag.set("filter_kind", "all")
	bag.set("filter_quality", "all")
	bag.set("filter_slot", "all")
	bag.set("filter_level", "all")
	bag.set("sort_key", "quality")
	bag.set("page", 0)
	bag.call("_refresh_view")


func _select_panel_entry(bag: Control, instance_id: String) -> bool:
	var cell := int(bag.call("_cell_of_entry", instance_id))
	if cell < 0:
		bag.call("_reveal_instance", instance_id)
		cell = int(bag.call("_cell_of_entry", instance_id))
	if cell < 0:
		return false
	if bag.window.expanded:
		_tap(bag.layout_rects().more.get_center(), 299)
	var slots: Array = bag.layout_rects()["slots"]
	_tap((slots[cell] as Rect2).get_center(), 300)
	_tap(bag.layout_rects().more.get_center(), 299)
	await process_frame
	return String(bag.get("selected_id")) == instance_id


func _check_inventory_panel() -> void:
	hud.set_online(true)
	hud.set_self_state(_inventory_test_state(), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_key(KEY_B)
	await process_frame
	var bag: Control = hud.get("_bag")
	if bag == null or not bag.is_open():
		_fail("inventory panel did not open for the synthetic inventory state")
		return
	var rects: Dictionary = bag.layout_rects()
	_check(int(bag.get("capacity")) == 200, "bag capacity rule not applied: %d" % int(bag.get("capacity")))
	_check(int((bag.get("_view_cache") as Array).size()) == 38,
		"all tab view size mismatch: %d" % int((bag.get("_view_cache") as Array).size()))
	_check(int(bag.call("_pager_count")) == 2, "pagination should have 2 pages for 38 items")
	# Pagination.
	_tap((rects["pager_next"] as Rect2).get_center(), 301)
	await process_frame
	_check(int(bag.get("page")) == 1, "pager next did not move to page 2")
	_check(not (bag.call("_entry_at_cell", 0) as Dictionary).is_empty(), "page 2 first cell is empty")
	_check((bag.call("_entry_at_cell", 14) as Dictionary).is_empty(), "page 2 should hold 14 items")
	_tap((rects["pager_prev"] as Rect2).get_center(), 302)
	await process_frame
	_check(int(bag.get("page")) == 0, "pager prev did not return to page 1")
	# Category tabs.
	var tabs: Array = rects["tabs"]
	_tap((tabs[2] as Rect2).get_center(), 303)
	await process_frame
	_check(String(bag.get("filter_kind")) == "material" and int((bag.get("_view_cache") as Array).size()) == 2,
		"material tab filter mismatch")
	_check(int(bag.get("page")) == 0, "tab change did not reset page")
	_tap((tabs[3] as Rect2).get_center(), 304)
	await process_frame
	_check(int((bag.get("_view_cache") as Array).size()) == 3, "consumable tab filter mismatch")
	_tap((tabs[4] as Rect2).get_center(), 305)
	await process_frame
	_check(int((bag.get("_view_cache") as Array).size()) == 1, "special tab filter mismatch")
	_tap((tabs[1] as Rect2).get_center(), 306)
	await process_frame
	_check(int((bag.get("_view_cache") as Array).size()) == 32, "equipment tab filter mismatch: %d" % int((bag.get("_view_cache") as Array).size()))
	_tap((tabs[0] as Rect2).get_center(), 307)
	await process_frame
	_check(int((bag.get("_view_cache") as Array).size()) == 38, "all tab did not restore view")
	# Quality / slot / level filters.
	_tap(rects.more.get_center(), 307)
	rects=bag.layout_rects()
	var quality_chips: Array = rects["quality_chips"]
	_tap((quality_chips[3] as Rect2).get_center(), 308)
	await process_frame
	_check(String(bag.get("filter_quality")) == "epic", "epic quality filter not applied")
	var cache: Array = bag.get("_view_cache")
	_check(cache.size() == 1 and String((cache[0] as Dictionary).get("id", "")) == "epic.ring",
		"epic quality filter mismatch: %s" % str(cache))
	_tap((quality_chips[1] as Rect2).get_center(), 309)
	await process_frame
	_check(String(bag.get("filter_quality")) == "common", "common quality filter not applied")
	_tap((quality_chips[0] as Rect2).get_center(), 310)
	await process_frame
	_check(String(bag.get("filter_quality")) == "all", "quality filter reset failed")
	for tap_index in 3:
		_tap((rects["slot_filter"] as Rect2).get_center(), 311 + tap_index)
	await process_frame
	_check(String(bag.get("filter_slot")) == "armor", "slot filter did not reach armor: %s" % String(bag.get("filter_slot")))
	cache = bag.get("_view_cache")
	_check(cache.size() == 2, "armor filter should show 2 carried vests: %d" % cache.size())
	for tap_index in 8:
		_tap((rects["slot_filter"] as Rect2).get_center(), 320 + tap_index)
	await process_frame
	_check(String(bag.get("filter_slot")) == "all", "slot filter did not cycle back to all")
	_tap((rects["level_filter"] as Rect2).get_center(), 330)
	await process_frame
	_check(String(bag.get("filter_level")) == "low", "level filter low not applied")
	_tap((rects["level_filter"] as Rect2).get_center(), 331)
	await process_frame
	cache = bag.get("_view_cache")
	_check(cache.size() == 1 and String((cache[0] as Dictionary).get("id", "")) == "epic.ring",
		"mid level filter should keep only the level 10 ring: %s" % str(cache))
	_tap((rects["level_filter"] as Rect2).get_center(), 332)
	await process_frame
	_check(int((bag.get("_view_cache") as Array).size()) == 0, "high level filter should be empty")
	_tap((rects["level_filter"] as Rect2).get_center(), 333)
	await process_frame
	_check(String(bag.get("filter_level")) == "all" and int((bag.get("_view_cache") as Array).size()) == 38,
		"level filter reset failed")
	# Sorting.
	var sort_button_rect: Rect2 = rects["sort_button"]
	_tap(sort_button_rect.get_center(), 340)
	await process_frame
	_check(String(bag.get("sort_key")) == "level", "sort key did not cycle to level")
	_tap(sort_button_rect.get_center(), 341)
	await process_frame
	_check(String(bag.get("sort_key")) == "slot", "sort key did not cycle to slot")
	cache = bag.get("_view_cache")
	var previous_slot_rank := -1
	for entry_item in cache:
		var slot_rank := int(bag.call("_slot_sort_rank", bag.call("_item_def", entry_item)))
		if slot_rank < previous_slot_rank:
			_fail("slot sort broke order at rank %d after %d" % [slot_rank, previous_slot_rank])
			break
		previous_slot_rank = slot_rank
	_tap(sort_button_rect.get_center(), 342)
	await process_frame
	_check(String(bag.get("sort_key")) == "recent", "sort key did not cycle to recent")
	cache = bag.get("_view_cache")
	_check(bool((cache[0] as Dictionary).get("new", false)), "recent sort should lead with new items")
	_tap(sort_button_rect.get_center(), 343)
	await process_frame
	_check(String(bag.get("sort_key")) == "name", "sort key did not cycle to name")
	cache = bag.get("_view_cache")
	var previous_name := ""
	for entry_item in cache:
		var display_name := String((bag.call("_item_def", entry_item) as Dictionary).get("display_name", ""))
		if display_name < previous_name:
			_fail("name sort is not ascending: %s before %s" % [previous_name, display_name])
			break
		previous_name = display_name
	_tap(sort_button_rect.get_center(), 344)
	await process_frame
	_check(String(bag.get("sort_key")) == "quality", "sort did not cycle back to quality")

	# Hooks for actions.
	var seen_requests: Array[String] = []
	var lock_requests: Array = []
	var enhance_requests: Array[String] = []
	var use_requests: Array[String] = []
	var split_requests: Array = []
	var salvage_requests: Array = []
	var auto_salvage_requests: Array = []
	var expand_requests: Array[String] = []
	var sort_requests: Array[String] = []
	var sound_clips: Array[String] = []
	var equip_requests: Array[String] = []
	hud.seen_requested.connect(func(item_id: String) -> void: seen_requests.append(item_id))
	hud.lock_requested.connect(func(item_id: String, locked: bool) -> void: lock_requests.append([item_id, locked]))
	hud.enhance_requested.connect(func(item_id: String) -> void: enhance_requests.append(item_id))
	hud.use_requested.connect(func(item_id: String) -> void: use_requests.append(item_id))
	hud.split_requested.connect(func(item_id: String, count: int) -> void: split_requests.append([item_id, count]))
	hud.salvage_requested.connect(func(ids: Array, perfect: bool) -> void: salvage_requests.append([ids.duplicate(), perfect]))
	hud.auto_salvage_requested.connect(func(enabled: bool, rarities: Array, slots: Array) -> void:
		auto_salvage_requests.append([enabled, rarities.duplicate(), slots.duplicate()]))
	hud.expand_requested.connect(func() -> void: expand_requests.append("expand"))
	hud.sort_requested.connect(func() -> void: sort_requests.append("sort"))
	hud.equip_requested.connect(func(item_id: String) -> void: equip_requests.append(item_id))
	bag.sound_requested.connect(func(clip: String) -> void: sound_clips.append(clip))

	# Selection, seen markers, compare, set projection and level gate.
	_reset_bag_view(bag)
	await process_frame
	if not await _select_panel_entry(bag, "rare.bracer"):
		_fail("rare bracer selection failed")
		return
	_check(seen_requests == ["rare.bracer"], "selecting unread item did not emit seen_requested: %s" % [seen_requests])
	if not await _select_panel_entry(bag, "eq.helm"):
		_fail("helm selection failed")
	_check(await _select_panel_entry(bag, "rare.bracer"), "bracer reselection failed")
	_check(seen_requests == ["rare.bracer", "eq.helm"], "seen request repeated: %s" % [seen_requests])
	var bracer_entry: Dictionary = bag.call("_entry_by_id", "rare.bracer")
	var bracer_def: Dictionary = bag.call("_item_def", bracer_entry)
	var compare: Dictionary = bag.call("_compare_info", bracer_entry, bracer_def)
	var delta: Array = compare.get("delta", [0, 0, 0])
	_check(int(delta[0]) == 7 and int(delta[1]) == 2 and int(compare.get("set_after", 0)) == 1 \
		and int(compare.get("set_before", 0)) == 0 and String(compare.get("target_slot", "")) == "bracelet_1",
		"bracer compare/set projection mismatch: %s" % str(compare))
	_check(String(bag.call("_primary_action")) == "equip", "bracer primary action should be equip")
	if not await _select_panel_entry(bag, "epic.ring"):
		_fail("epic ring selection failed")
	_check(not bool(bag.can_equip()) and String(bag.call("_primary_action")) == "disabled",
		"level-gated epic ring should be blocked in UI")
	_tap((rects["action_primary"] as Rect2).get_center(), 350)
	await process_frame
	_check(equip_requests.is_empty(), "disabled epic ring emitted an equip request")
	var ring_compare: Dictionary = bag.call("_compare_info", bag.call("_entry_by_id", "epic.ring"), \
		bag.call("_item_def", bag.call("_entry_by_id", "epic.ring")))
	_check(int(ring_compare.get("set_after", 0)) == 1 and not bool(ring_compare.get("level_ok", true)),
		"epic ring compare mismatch: %s" % str(ring_compare))

	# Lock / unlock.
	if not await _select_panel_entry(bag, "rare.bracer"):
		_fail("bracer selection failed for lock")
	_tap((rects["action_lock"] as Rect2).get_center(), 351)
	await process_frame
	_check(lock_requests == [["rare.bracer", true]], "lock button did not request lock: %s" % [lock_requests])
	var locked_state := _inventory_test_state()
	_set_bag_entry_fields(locked_state, "rare.bracer", {"locked": true})
	hud.set_self_state(locked_state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_check(bool((bag.call("_selected_entry") as Dictionary).get("locked", false)), "locked state did not keep selection")
	_tap((rects["action_lock"] as Rect2).get_center(), 352)
	await process_frame
	_check(lock_requests.size() == 2 and lock_requests[1] == ["rare.bracer", false],
		"unlock button did not request unlock: %s" % [lock_requests])
	hud.set_self_state(_inventory_test_state(), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame

	# Enhance availability and request.
	if not await _select_panel_entry(bag, "rare.bracer"):
		_fail("bracer selection failed for enhance")
	_tap((rects["action_enhance"] as Rect2).get_center(), 353)
	await process_frame
	_check(enhance_requests == ["rare.bracer"], "enhance button did not request enhance: %s" % [enhance_requests])
	var poor_state := _inventory_test_state()
	poor_state["growth"]["currencies"] = {"gold": 0, "moon_essence": 20}
	hud.set_self_state(poor_state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	var poor_status: Dictionary = bag.call("_enhance_status", bag.call("_selected_entry"))
	_check(not bool(poor_status.get("ok", true)) and String(poor_status.get("reason", "")) == "insufficient_gold",
		"enhance status should report insufficient_gold: %s" % str(poor_status))
	_tap((rects["action_enhance"] as Rect2).get_center(), 354)
	await process_frame
	_check(enhance_requests.size() == 1, "unaffordable enhance emitted a request")
	var no_dust_state := _inventory_test_state()
	no_dust_state["growth"]["bag"] = (no_dust_state["growth"]["bag"] as Array).filter(
		func(entry_item: Variant) -> bool: return entry_item is Dictionary and String((entry_item as Dictionary).get("id", "")) != "mat.dust")
	hud.set_self_state(no_dust_state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	var no_dust_status: Dictionary = bag.call("_enhance_status", bag.call("_selected_entry"))
	_check(String(no_dust_status.get("reason", "")) == "insufficient_items",
		"enhance status should report insufficient_items: %s" % str(no_dust_status))
	hud.set_self_state(_inventory_test_state(), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame

	# Use path: potion when hurt, blocked when full or locked, special item at full hp.
	if not await _select_panel_entry(bag, "potion.1"):
		_fail("health potion selection failed")
	_check(String(bag.call("_primary_action")) == "use", "health potion should be usable while hurt")
	_tap((rects["action_primary"] as Rect2).get_center(), 355)
	await process_frame
	_check(use_requests == ["potion.1"], "health potion use did not emit use_requested: %s" % [use_requests])
	if not await _select_panel_entry(bag, "potion.locked"):
		_fail("locked potion selection failed")
	_check(String(bag.call("_primary_action")) == "disabled", "locked potion primary should be disabled")
	_tap((rects["action_primary"] as Rect2).get_center(), 356)
	await process_frame
	_check(use_requests == ["potion.1"], "locked potion emitted a use request")
	var full_state := _inventory_test_state()
	full_state["hp"] = 180
	hud.set_self_state(full_state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	if not await _select_panel_entry(bag, "potion.2"):
		_fail("greater potion selection failed")
	_check(String(bag.call("_primary_action")) == "disabled", "healing potion should be disabled at full hp")
	_tap((rects["action_primary"] as Rect2).get_center(), 357)
	await process_frame
	_check(use_requests == ["potion.1"], "full-hp potion emitted a use request")
	if not await _select_panel_entry(bag, "special.tome"):
		_fail("night tome selection failed")
	_check(String(bag.call("_primary_action")) == "use", "special xp tome should be usable at full hp")
	_tap((rects["action_primary"] as Rect2).get_center(), 358)
	await process_frame
	_check(use_requests == ["potion.1", "special.tome"], "special item use did not emit request: %s" % [use_requests])
	if not await _select_panel_entry(bag, "mat.dust"):
		_fail("material selection failed")
	_check(String(bag.call("_primary_action")) == "disabled", "material primary action should be disabled")
	hud.set_self_state(_inventory_test_state(), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame

	# Split stepper.
	if not await _select_panel_entry(bag, "potion.1"):
		_fail("potion selection failed for split")
	_tap((rects["action_split"] as Rect2).get_center(), 360)
	await process_frame
	_check(bool(bag.get("split_mode")) and int(bag.get("split_count")) == 1,
		"split mode did not open with default count: %s/%s" % [str(bag.get("split_mode")), str(bag.get("split_count"))])
	_tap((rects["split_plus"] as Rect2).get_center(), 361)
	await process_frame
	_check(int(bag.get("split_count")) == 2, "split plus did not advance to 2")
	_tap((rects["split_plus"] as Rect2).get_center(), 362)
	await process_frame
	_check(int(bag.get("split_count")) == 2, "split plus exceeded count-1")
	_tap((rects["split_minus"] as Rect2).get_center(), 363)
	await process_frame
	_check(int(bag.get("split_count")) == 1, "split minus did not step down")
	_tap((rects["split_confirm"] as Rect2).get_center(), 364)
	await process_frame
	_check(split_requests == [["potion.1", 1]] and not bool(bag.get("split_mode")),
		"split confirm mismatch: %s mode=%s" % [str(split_requests), str(bag.get("split_mode"))])
	if not await _select_panel_entry(bag, "potion.locked"):
		_fail("locked potion selection failed for split")
	_tap((rects["action_split"] as Rect2).get_center(), 365)
	await process_frame
	_check(not bool(bag.get("split_mode")), "locked stack entered split mode")
	if not await _select_panel_entry(bag, "rare.bracer"):
		_fail("bracer selection failed for split")
	_tap((rects["action_split"] as Rect2).get_center(), 366)
	await process_frame
	_check(not bool(bag.get("split_mode")), "equipment entered split mode")

	# Recycle box: a selected recyclable gear opens the dedicated sheet.
	if not await _select_panel_entry(bag, "rare.bracer"):
		_fail("bracer selection failed for recycle box")
		return
	var box: Dictionary = bag.layout_rects()
	_tap((box["action_salvage"] as Rect2).get_center(), 370)
	await process_frame
	_check(bool(bag.get("salvage_mode")) and (bag.get("salvage_selection") as Dictionary).has("rare.bracer"),
		"recycle action did not open the box with recyclable gear preselected")
	box = bag.layout_rects()
	_check(box.has("salvage_type") and box.has("salvage_auto"), "recycle box filters or auto rules are missing")
	# Equipped gear stays on its paper-doll slot and is never batch selectable.
	_check(int(bag.call("_cell_of_entry", "eq.armor")) < 0 and int(bag.call("_cell_of_entry", "starter")) < 0,
		"equipped gear is still listed in the bag grid")
	for protected_id in ["eq.armor", "starter", "locked.plate"]:
		_check(not bool(bag.call("_can_batch_select", bag.call("_entry_by_id", protected_id))),
			"protected gear became batch selectable: %s" % protected_id)
	_tap((box["salvage_clear"] as Rect2).get_center(), 371)
	await process_frame
	_check((bag.get("salvage_selection") as Dictionary).is_empty(), "clear did not empty recycle selection")
	var slots: Array = box["slots"]
	bag.call("_reveal_instance", "locked.plate")
	_tap((slots[_cell_for(bag, "locked.plate")] as Rect2).get_center(), 372)
	await process_frame
	_check((bag.get("salvage_selection") as Dictionary).is_empty(), "locked gear entered recycle selection")
	bag.call("_reveal_instance", "perfect.vest")
	_tap((slots[_cell_for(bag, "perfect.vest")] as Rect2).get_center(), 373)
	await process_frame
	_check((bag.get("salvage_selection") as Dictionary).has("perfect.vest"),
		"perfect gear could not be explicitly selected")
	_tap((box["salvage_clear"] as Rect2).get_center(), 374)
	await process_frame
	# Type/quality filters cycle in place and drop selections hidden by the new filter.
	_tap((box["salvage_quality"] as Rect2).get_center(), 375)
	await process_frame
	_tap((box["salvage_quality"] as Rect2).get_center(), 376)
	await process_frame
	_check(String(bag.get("filter_quality")) == "rare", "recycle quality filter did not reach rare")
	var rare_expected: Dictionary = {}
	for entry: Dictionary in bag.get("_view_cache"):
		var view_def: Dictionary = bag.call("_item_def", entry)
		_check(String(view_def.get("rarity", "")) == "rare", "rare filter leaked another rarity")
		if bool(bag.call("_can_batch_select", entry)):
			rare_expected[String(entry.get("id", ""))] = true
	_check(rare_expected.has("rare.bracer"), "rare filter omitted the bracer")
	_tap((box["salvage_all"] as Rect2).get_center(), 377)
	await process_frame
	var selection: Dictionary = bag.get("salvage_selection")
	_check(selection.size() == rare_expected.size(), "select-filtered count mismatch: %s" % str(selection))
	for rare_id: Variant in rare_expected.keys():
		_check(selection.has(rare_id), "select-filtered omitted %s" % String(rare_id))
	_check(not selection.has("locked.plate"), "select-filtered included locked gear")
	_tap((box["salvage_quality"] as Rect2).get_center(), 378)
	await process_frame
	_check(String(bag.get("filter_quality")) == "epic" and (bag.get("salvage_selection") as Dictionary).is_empty(),
		"changing recycle filter kept hidden selections")
	_tap((box["salvage_quality"] as Rect2).get_center(), 379)
	await process_frame
	_tap((box["salvage_quality"] as Rect2).get_center(), 380)
	await process_frame
	_check(String(bag.get("filter_quality")) == "common", "recycle quality filter did not reach common")
	var common_expected: Dictionary = {}
	for entry: Dictionary in bag.get("_view_cache"):
		if bool(bag.call("_can_batch_select", entry)):
			common_expected[String(entry.get("id", ""))] = true
	_check(common_expected.has("perfect.vest"), "common filter omitted the perfect vest")
	_tap((box["salvage_all"] as Rect2).get_center(), 381)
	await process_frame
	selection = bag.get("salvage_selection")
	_check(selection.size() == common_expected.size() and selection.has("perfect.vest"),
		"common select-filtered mismatch: %s" % str(selection))
	var expected_batch: Array = common_expected.keys()
	expected_batch.sort()
	var batch_from := salvage_requests.size()
	_tap((box["salvage_confirm"] as Rect2).get_center(), 382)
	await process_frame
	_check(salvage_requests.size() == batch_from and bool(bag.get("salvage_confirm_armed")),
		"recycle confirm did not arm the first step")
	_tap((box["salvage_confirm"] as Rect2).get_center(), 383)
	await process_frame
	_check(salvage_requests.size() == batch_from + 1 and salvage_requests[batch_from][0] == expected_batch \
		and bool(salvage_requests[batch_from][1]),
		"recycle confirm did not emit selection with the perfect flag: %s" % str(salvage_requests))
	# The authoritative snapshot removes every submitted item and closes the settled box.
	var after_salvage := _inventory_test_state()
	after_salvage["growth"]["bag"] = (after_salvage["growth"]["bag"] as Array).filter(
		func(entry_item: Variant) -> bool: return entry_item is Dictionary \
			and not common_expected.has(String((entry_item as Dictionary).get("id", ""))))
	hud.set_self_state(after_salvage, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_check(not bool(bag.get("salvage_mode")) and (bag.get("salvage_selection") as Dictionary).is_empty(),
		"recycle box did not exit after the submitted batch settled")
	hud.set_self_state(_inventory_test_state(), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	_reset_bag_view(bag)
	await process_frame
	# Auto rules are edited in the same sheet and reach the HUD request signal.
	if not await _select_panel_entry(bag, "rare.bracer"):
		_fail("bracer selection failed for auto recycle rules")
		return
	box = bag.layout_rects()
	_tap((box["action_salvage"] as Rect2).get_center(), 384)
	await process_frame
	box = bag.layout_rects()
	_tap((box["salvage_auto"] as Rect2).get_center(), 385)
	await process_frame
	box = bag.layout_rects()
	_check(bool(bag.get("salvage_rules_open")), "auto recycle settings did not open")
	_tap((box["rules_toggle"] as Rect2).get_center(), 386)
	_tap((box["auto_rarity_chips"][1] as Rect2).get_center(), 387)
	_tap((box["auto_slot_chips"][0] as Rect2).get_center(), 388)
	_tap((box["rules_save"] as Rect2).get_center(), 389)
	await process_frame
	_check(auto_salvage_requests.size() == 1 and bool(auto_salvage_requests[0][0]) \
		and auto_salvage_requests[0][1] == ["rare"] and auto_salvage_requests[0][2] == ["weapon"],
		"auto recycle rule save did not emit the policy: %s" % str(auto_salvage_requests))
	box = bag.layout_rects()
	_tap((box["salvage_toggle"] as Rect2).get_center(), 390)
	await process_frame
	_check(not bool(bag.get("salvage_mode")), "recycle box back action did not return to the bag")
	hud.set_self_state(_inventory_test_state(), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame

	# Expand and sort all.
	_tap(bag.layout_rects().more.get_center(), 389)
	rects=bag.layout_rects()
	_tap((rects["expand"] as Rect2).get_center(), 390)
	await process_frame
	_check(expand_requests.size() == 1, "expand button did not emit expand_requested")
	var poor_expand := _inventory_test_state()
	poor_expand["growth"]["currencies"] = {"gold": 0, "moon_essence": 20}
	hud.set_self_state(poor_expand, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_tap((rects["expand"] as Rect2).get_center(), 391)
	await process_frame
	_check(expand_requests.size() == 1, "expand with insufficient gold emitted a request")
	var max_expand := _inventory_test_state()
	max_expand["growth"]["bag_capacity"] = 300
	max_expand["growth"]["currencies"] = {"gold": 5000, "moon_essence": 20}
	hud.set_self_state(max_expand, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_tap((rects["expand"] as Rect2).get_center(), 392)
	await process_frame
	_check(expand_requests.size() == 1, "expand at max capacity emitted a request")
	hud.set_self_state(_inventory_test_state(), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_tap((rects["sort_all"] as Rect2).get_center(), 393)
	await process_frame
	_check(sort_requests.size() == 1, "sort all button did not emit sort_requested")
	for clip in ["use", "lock", "split", "salvage", "enhance", "ready", "tap"]:
		if not sound_clips.has(clip):
			_fail("inventory sound cue not requested: %s (%s)" % [clip, str(sound_clips)])
	_key(KEY_ESCAPE)
	await process_frame
	_check(not hud.bag_open(), "inventory panel did not close after checks")

func _upgrade_state(bag: Array, equipment: Dictionary, level := 5) -> Dictionary:
	var equipped_id := String(equipment.get("weapon", "starter"))
	return {
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"growth": {
			"level": level, "xp": 25, "xp_next": 100, "attack": 60,
			"equipped": equipped_id, "equipment": equipment, "bag": bag,
		},
	}


func _check_upgrade_prompt() -> void:
	hud.set_online(true)
	var starter: Dictionary = {"id": "starter", "item": "item.moss_iron_spear"}
	var bag: Control = hud.get("_bag")
	var equip_requests: Array = []
	var connected := func(item_id: String, slot: String) -> void:
		equip_requests.append([item_id, slot])
	hud.equip_slot_requested.connect(connected)
	# Seed tracking with the existing bag; nothing new means no prompt.
	hud.set_self_state(_upgrade_state([starter], {"weapon": "starter"}), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_check((bag.call("active_upgrade_prompt") as Dictionary).is_empty(), "empty upgrade prompt expected before pickup")
	# Picking up a stronger armor triggers the prompt, card layout and bag badge.
	var plate: Dictionary = {"id": "drop.plate", "item": "item.emberforged_plate", "count": 1, "new": true}
	hud.set_self_state(_upgrade_state([starter, plate], {"weapon": "starter"}), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	var prompt: Dictionary = bag.call("active_upgrade_prompt")
	_check(String(prompt.get("id", "")) == "drop.plate" and String(prompt.get("slot", "")) == "armor" \
		and String(prompt.get("display_name", "")) == "余烬锻甲",
		"picked-up armor did not raise the upgrade prompt: %s" % str(prompt))
	_check(bool(bag.call("is_upgrade_entry", plate)), "better armor missing from bag upgrade markers")
	var rects: Dictionary = hud.layout_rects()
	var card: Rect2 = hud.call("_upgrade_card_rect", rects)
	_check(_rect_inside(card, rects["area"]), "upgrade card is outside the safe area: %s" % str(card))
	for key in ["minimap", "duel", "actions", "attack", "stick", "identity"]:
		_check(not _overlaps(card, rects[key]), "upgrade card overlaps HUD control %s" % key)
	var equip_rect: Rect2 = hud.call("_upgrade_card_equip_rect", rects)
	_tap(equip_rect.get_center(), 400)
	await process_frame
	_check(equip_requests == [["drop.plate", "armor"]],
		"upgrade card equip tap did not request the target slot: %s" % str(equip_requests))
	equip_requests.clear()
	# Server confirms the swap; the prompt and marker clear.
	hud.set_self_state(_upgrade_state([starter, plate], {"weapon": "starter", "armor": "drop.plate"}),
		18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_check((bag.call("active_upgrade_prompt") as Dictionary).is_empty(), "equipped upgrade prompt did not clear")
	_check(not bool(bag.call("is_upgrade_entry", plate)), "equipped armor kept its upgrade marker")
	# A weaker pickup and a level-gated pickup are ignored.
	var vest: Dictionary = {"id": "drop.vest", "item": "item.ashhide_vest", "count": 1, "new": true}
	var gated: Dictionary = {"id": "drop.moon", "item": "item.moonward_cuirass", "count": 1, "new": true}
	hud.set_self_state(_upgrade_state([starter, plate, vest, gated], {"weapon": "starter", "armor": "drop.plate"}),
		18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_check((bag.call("active_upgrade_prompt") as Dictionary).is_empty(), "weaker or level-gated pickup raised a prompt")
	_check(not bool(bag.call("is_upgrade_entry", vest)) and not bool(bag.call("is_upgrade_entry", gated)),
		"weaker or level-gated pickup was marked as an upgrade")
	# Two fresh upgrades queue up; the latest shows first and X dismisses it.
	var helm: Dictionary = {"id": "drop.helm", "item": "item.emberforged_helm", "count": 1, "new": true}
	var boots: Dictionary = {"id": "drop.boots", "item": "item.emberforged_boots", "count": 1, "new": true}
	hud.set_self_state(_upgrade_state([starter, plate, helm], {"weapon": "starter", "armor": "drop.plate"}),
		18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	hud.set_self_state(_upgrade_state([starter, plate, helm, boots], {"weapon": "starter", "armor": "drop.plate"}),
		18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_check(String((bag.call("active_upgrade_prompt") as Dictionary).get("id", "")) == "drop.boots",
		"latest pickup should lead the upgrade queue")
	var close_rect: Rect2 = hud.call("_upgrade_card_close_rect", rects)
	_tap(close_rect.get_center(), 401)
	await process_frame
	_check(String((bag.call("active_upgrade_prompt") as Dictionary).get("id", "")) == "drop.helm",
		"closing one prompt did not surface the next queued upgrade")
	_tap(close_rect.get_center(), 402)
	await process_frame
	_check((bag.call("active_upgrade_prompt") as Dictionary).is_empty(), "closing all prompts left one active")
	_check(bool(bag.call("is_upgrade_entry", boots)), "dismissed upgrade lost its bag marker")
	# Paired slots swap the weakest equipped piece.
	var ring_weak: Dictionary = {"id": "ring.weak", "item": "item.ashcopper_ring", "count": 1}
	var ring_strong: Dictionary = {"id": "ring.strong", "item": "item.embersignet_ring", "count": 1}
	var ring_new: Dictionary = {"id": "drop.ring", "item": "item.embersignet_ring", "count": 1, "new": true}
	hud.set_self_state(_upgrade_state([starter, ring_weak, ring_strong],
		{"weapon": "starter", "ring_1": "ring.weak", "ring_2": "ring.strong"}), 18, 60,
		Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	hud.set_self_state(_upgrade_state([starter, ring_weak, ring_strong, ring_new],
		{"weapon": "starter", "ring_1": "ring.weak", "ring_2": "ring.strong"}), 18, 60,
		Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	prompt = bag.call("active_upgrade_prompt")
	_check(String(prompt.get("id", "")) == "drop.ring" and String(prompt.get("slot", "")) == "ring_1",
		"paired-slot upgrade did not target the weakest ring: %s" % str(prompt))
	hud.equip_slot_requested.disconnect(connected)
	hud.set_self_state(_growth_state("starter", 60, [starter]), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame


func _check_phase6_controls() -> void:
	hud.set_online(true)
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"skill": "", "skill_cd": 0, "auto": false,
		"growth": {
			"level": 1, "xp": 0, "xp_next": 100, "attack": 60,
			"equipped": "starter", "bag": [{"id": "starter", "item": "item.moss_iron_spear"}],
		},
	}, 18, 60, Vector2(-31.5, 19.5), Vector2(1, 0), true)
	var npc_defs: Array = hud.npcs
	if npc_defs.is_empty() or hud.skill_id.is_empty():
		_fail("skill or NPC definitions were not configured from the content bundle")
		return
	var skills_requested: Array[String] = []
	var auto_requests: Array[bool] = []
	var interact_requests: Array[String] = []
	hud.skill_requested.connect(func(skill_id: String) -> void: skills_requested.append(skill_id))
	hud.auto_requested.connect(func(enabled: bool) -> void: auto_requests.append(enabled))
	hud.interact_requested.connect(func(npc_id: String) -> void: interact_requests.append(npc_id))
	var rects: Dictionary = hud.layout_rects()
	_tap((rects["skill"] as Rect2).get_center(), 81)
	await process_frame
	if skills_requested.size() != 1 or skills_requested[0] != hud.skill_id:
		_fail("skill button did not emit skill_requested: %s" % [skills_requested])
	skills_requested.clear()
	_key(KEY_Q)
	await process_frame
	if skills_requested.size() != 1 or skills_requested[0] != hud.skill_id:
		_fail("Q key did not emit skill_requested: %s" % [skills_requested])
	skills_requested.clear()
	# Cooldown state blocks local skill requests and updates the label state.
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"skill": "", "skill_cd": 40, "auto": false,
	}, 18, 60, Vector2(-31.5, 19.5), Vector2(1, 0), true)
	await process_frame
	_tap((rects["skill"] as Rect2).get_center(), 82)
	_key(KEY_Q)
	await process_frame
	if not skills_requested.is_empty() or hud.self_skill_cd != 40:
		_fail("skill cooldown state did not block requests: %s" % [skills_requested])
	# Auto button toggles based on the authoritative snapshot flag.
	_tap((rects["auto"] as Rect2).get_center(), 83)
	await process_frame
	if auto_requests != [true]:
		_fail("auto button did not request enabling: %s" % [auto_requests])
	auto_requests.clear()
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"skill": "", "skill_cd": 0, "auto": true,
	}, 18, 60, Vector2(-31.5, 19.5), Vector2(1, 0), true)
	await process_frame
	if not hud.auto_active:
		_fail("auto snapshot flag was not parsed")
	_tap((rects["auto"] as Rect2).get_center(), 84)
	await process_frame
	if auto_requests != [false]:
		_fail("active auto button did not request disabling: %s" % [auto_requests])
	auto_requests.clear()
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"skill": "", "skill_cd": 0, "auto": false,
	}, 18, 60, Vector2(-31.5, 19.5), Vector2(1, 0), true)
	await process_frame
	_key(KEY_R)
	await process_frame
	if auto_requests != [true]:
		_fail("R key did not toggle auto from the inactive state: %s" % [auto_requests])
	auto_requests.clear()
	# NPC interaction button/E, quest tracker states and dialogue dismissal.
	var quest_def: Dictionary = hud.quests[0] if not hud.quests.is_empty() else {}
	var npc_def: Dictionary = npc_defs[0]
	var npc_view := {
		"id": String(npc_def.get("id", "")), "name": String(npc_def.get("display_name", "守夜人")),
		"title": String(npc_def.get("title", "")), "world_pos": Vector3(-31.5, 0, 19.5),
		"height_m": 1.66, "in_range": true, "marker": "available",
	}
	var npc_views: Array[Dictionary] = [npc_view]
	hud.set_npcs(npc_views)
	hud.set_quest_state({"id": String(quest_def.get("id", "")), "status": "available"})
	await process_frame
	if not bool(hud.call("_interact_active")):
		_fail("interact button inactive near NPC")
	else:
		_tap((rects["interact"] as Rect2).get_center(), 85)
		await process_frame
		if interact_requests != [String(npc_def.get("id", ""))]:
			_fail("interact button did not emit interact_requested: %s" % [interact_requests])
	interact_requests.clear()
	_key(KEY_E)
	await process_frame
	if interact_requests != [String(npc_def.get("id", ""))]:
		_fail("E key did not emit interact_requested: %s" % [interact_requests])
	interact_requests.clear()
	hud.show_dialogue("守夜人·赫克 · 边境守望", "断门外的猎犬嗅到了营火。")
	await process_frame
	if not hud.dialogue_visible or bool(hud.call("_interact_active")):
		_fail("dialogue did not open or interact button stayed active")
	# While dialogue is open, gameplay clicks only dismiss it.
	var attack_before: int = int(hud.attack_press_count)
	_tap((rects["dialogue"] as Rect2).get_center(), 86)
	await process_frame
	if hud.dialogue_visible or int(hud.attack_press_count) != attack_before:
		_fail("clicking dialogue did not dismiss it cleanly")
	hud.show_dialogue("守夜人·赫克", "再会。")
	_key(KEY_E)
	await process_frame
	if hud.dialogue_visible:
		_fail("E did not dismiss the dialogue")
	# Quest marker transitions follow authoritative progress and objective counts.
	var quest_id := String(quest_def.get("id", ""))
	hud.set_quest_state({"id": quest_id, "status": "active", "progress": [0]})
	await process_frame
	if hud.quest_marker_for(String(npc_def.get("id", ""))) != "active":
		_fail("active quest marker mismatch")
	var objective_count := 1
	var objectives: Array = quest_def.get("objectives", [])
	if not objectives.is_empty():
		objective_count = maxi(1, int((objectives[0] as Dictionary).get("count", 1)))
	hud.set_quest_state({"id": quest_id, "status": "active", "progress": [objective_count]})
	await process_frame
	if hud.quest_marker_for(String(npc_def.get("id", ""))) != "ready":
		_fail("ready quest marker mismatch")
	hud.set_quest_state({"id": quest_id, "status": "completed", "progress": [objective_count]})
	await process_frame
	if hud.quest_marker_for(String(npc_def.get("id", ""))) != "":
		_fail("completed quest kept a marker")
	var other_marker: String = hud.quest_marker_for("npc.other")
	if other_marker != "":
		_fail("unrelated NPC received the quest marker")
	# New denial copy is explicit.
	for pair in [["cooldown", "战技冷却中"], ["casting", "正在行动"], ["unknown_skill", "尚未掌握该战技"],
			["unknown_npc", "此处无人回应"]]:
		if UI.denial_text(pair[0]) != pair[1]:
			_fail("Phase 6 denial copy mismatch for %s: %s" % [pair[0], UI.denial_text(pair[0])])
	hud.set_online(false, "连接已断开")
	await process_frame


func _check_phase7_controls() -> void:
	hud.set_online(true)
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"skill": "", "skill_cd": 0, "auto": false, "duel": "",
	}, 18, 60, Vector2(-4, 18), Vector2(1, 0), false)
	var no_npcs: Array[Dictionary] = []
	var no_portals: Array[Dictionary] = []
	hud.set_npcs(no_npcs)
	hud.set_portals(no_portals)
	var remotes: Array[Dictionary] = [{
		"id": "2", "name": "同行者 2", "hp": 120, "max_hp": 120, "alive": true,
		"in_safe": false, "duel": "", "world_pos": Vector3(-2.0, 0, 18.0), "height_m": 1.66,
	}]
	var no_monsters: Array[Dictionary] = []
	hud.set_entities(no_monsters, remotes)
	hud.set_quest_state({})
	await process_frame
	var duel_requests: Array[String] = []
	var interact_requests: Array[String] = []
	hud.duel_requested.connect(func(target_id: String) -> void:
		if not duel_requests.has(target_id):
			duel_requests.append(target_id)
	)
	hud.interact_requested.connect(func(target_id: String) -> void: interact_requests.append(target_id))
	var rects: Dictionary = hud.layout_rects()
	if not bool(hud.call("_duel_button_active")):
		_fail("duel button inactive near an arena-side peer")
	else:
		_tap((rects["duel"] as Rect2).get_center(), 91)
		await process_frame
		if duel_requests != ["2"]:
			_fail("duel button did not request a duel: %s" % [duel_requests])
	duel_requests.clear()
	_key(KEY_G)
	await process_frame
	if duel_requests != ["2"]:
		_fail("G key did not request a duel: %s" % [duel_requests])
	duel_requests.clear()
	# Authoritative duel state turns the control into a forfeit action.
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"skill": "", "skill_cd": 0, "auto": false, "duel": "2",
	}, 18, 60, Vector2(-4, 18), Vector2(1, 0), false)
	await process_frame
	if hud.duel_opponent_id != "2" or not bool(hud.call("_duel_button_active")):
		_fail("active duel state was not parsed into the HUD")
	_tap((rects["duel"] as Rect2).get_center(), 92)
	await process_frame
	if duel_requests != [""]:
		_fail("active duel button did not request forfeit: %s" % [duel_requests])
	duel_requests.clear()
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"skill": "", "skill_cd": 0, "auto": false, "duel": "",
	}, 18, 60, Vector2(-4, 18), Vector2(1, 0), false)
	hud.set_duel_invite("2", "同行者 2")
	await process_frame
	if String(hud.call("_duel_target_id")) != "2":
		_fail("duel invite target was not exposed by the HUD")
	_key(KEY_G)
	await process_frame
	if duel_requests != ["2"]:
		_fail("duel invite acceptance did not request the inviter: %s" % [duel_requests])
	duel_requests.clear()
	hud.set_duel_invite("", "")
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"skill": "", "skill_cd": 0, "auto": false, "duel": "",
	}, 18, 60, Vector2(-4, 18), Vector2(1, 0), true)
	await process_frame
	if bool(hud.call("_duel_button_active")):
		_fail("duel button stayed active inside the safe zone")
	# Safe-zone portal interaction reuses E/tap with a portal label.
	hud.configure_portals([{"id": "portal.test", "display_name": "烬冠圣所", "position_xz": [-4.0, 18.0], "radius_m": 2.4}])
	var portal_views: Array[Dictionary] = [{
		"id": "portal.test", "kind": "portal", "name": "烬冠圣所",
		"world_pos": Vector3(-4.0, 0, 18.0), "height_m": 2.4, "in_range": true,
	}]
	hud.set_portals(portal_views)
	await process_frame
	if String(hud.call("_interact_npc").get("kind", "")) != "portal":
		_fail("in-range portal was not offered as the interact target")
	_tap((rects["interact"] as Rect2).get_center(), 93)
	await process_frame
	if interact_requests != ["portal.test"]:
		_fail("portal interact button did not emit the portal id: %s" % [interact_requests])
	interact_requests.clear()
	_key(KEY_E)
	await process_frame
	if interact_requests != ["portal.test"]:
		_fail("E did not emit the portal id: %s" % [interact_requests])
	interact_requests.clear()
	var cleared_portals: Array[Dictionary] = []
	hud.set_portals(cleared_portals)
	# Epic rarity and Phase 7 denial copy.
	if UI.rarity_label("epic") != "史诗" or UI.rarity_color("epic") != UI.EPIC:
		_fail("epic rarity presentation constants mismatch")
	if UI.ICON_EPIC == null or UI.SEAL_EPIC == null:
		_fail("epic rarity icons were not loaded")
	for pair in [["unknown_portal", "此处没有传送门"], ["level_too_low", "等级不足"],
			["portal_unavailable", "传送门暂不可用"], ["duel_active", "决斗进行中"],
			["invalid_target", "目标无效"], ["safe_zone", "营地内无法决斗"], ["world_full", "目标地图已满"]]:
		if UI.denial_text(pair[0]) != pair[1]:
			_fail("Phase 7 denial copy mismatch for %s: %s" % [pair[0], UI.denial_text(pair[0])])
	hud.set_online(false, "连接已断开")
	await process_frame



func _banner_texts() -> Array[String]:
	var texts: Array[String] = []
	var banners: Variant = hud.get("_banners")
	if banners is Array:
		for entry: Variant in banners:
			if entry is Dictionary:
				texts.append(String((entry as Dictionary).get("text", "")))
	return texts


func _check_phase8_bulletin() -> void:
	hud.set_online(true)
	hud.set_self_state({
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"skill": "", "skill_cd": 0, "auto": false, "duel": "",
	}, 18, 60, Vector2(-4, 18), Vector2(1, 0), false)
	hud.clear_bulletin()
	hud.clear_transients()
	var bulletin := {
		"announcements": [{"id": "notice-1", "text": "今夜灰烬潮汐将至，守夜人已燃起营火", "kind": "normal"}],
		"events": [{
			"id": "event.ash_tide", "display_name": "灰烬潮汐", "summary": "击杀经验提升",
			"remaining_s": 125, "xp_bonus_percent": 50,
		}],
	}
	hud.set_bulletin(bulletin, true)
	await process_frame
	var views: Array = hud.get("event_views")
	if views.size() != 1 or String((views[0] as Dictionary).get("id", "")) != "event.ash_tide":
		_fail("initial event bulletin did not populate the event chip: %s" % [views])
	var texts := _banner_texts()
	var saw_announcement := false
	for text in texts:
		if text.contains("公告") and text.contains("灰烬潮汐"):
			saw_announcement = true
	if not saw_announcement:
		_fail("initial announcement banner missing: %s" % [texts])
	# An active event with no update must not replay its start banner.
	hud.clear_transients()
	hud.set_bulletin(bulletin, false)
	await process_frame
	for text in _banner_texts():
		if text.contains("活动开启"):
			_fail("unchanged bulletin replayed event start banner: %s" % [text])
	# Countdown decreases locally and the chip disappears at zero.
	hud._process(5.0)
	await process_frame
	views = hud.get("event_views")
	if views.is_empty() or absf(float((views[0] as Dictionary).get("remaining_s", 0.0)) - 120.0) > 0.2:
		_fail("event chip countdown did not decrease: %s" % [views])
	hud._process(200.0)
	await process_frame
	if not (hud.get("event_views") as Array).is_empty():
		_fail("expired event chip stayed visible")
	# A fresh urgent announcement adds a banner; stopping the event adds an end banner.
	hud.set_bulletin({
		"announcements": [
			{"id": "notice-2", "text": "营地补给已送达，行囊整理后继续守夜", "kind": "urgent"},
			{"id": "notice-1", "text": "今夜灰烬潮汐将至，守夜人已燃起营火", "kind": "normal"},
		],
		"events": [{
			"id": "event.ash_tide", "display_name": "灰烬潮汐", "summary": "击杀经验提升",
			"remaining_s": 90, "xp_bonus_percent": 50,
		}],
	}, false)
	await process_frame
	var saw_urgent := false
	for text in _banner_texts():
		if text.contains("紧急公告") and text.contains("补给"):
			saw_urgent = true
	if not saw_urgent:
		_fail("urgent announcement banner missing: %s" % [_banner_texts()])
	hud.clear_transients()
	hud.set_bulletin({"announcements": [], "events": []}, false)
	await process_frame
	if not (hud.get("event_views") as Array).is_empty():
		_fail("stopped event bulletin kept the event chip")
	var saw_end := false
	for text in _banner_texts():
		if text.contains("活动结束"):
			saw_end = true
	if not saw_end:
		_fail("event end banner missing: %s" % [_banner_texts()])
	hud.clear_bulletin()
	hud.clear_transients()
	await process_frame


func _check_moon_hud() -> void:
	hud.moon.show_page(hud, "")
	hud.set_online(true)
	hud.set_self_state({
		"id": "self", "hp": 90, "max_hp": 120, "mp": 30, "max_mp": 60, "alive": true,
		"swing": 0, "respawn": 0, "skill": "", "skill_cd": 0, "auto": false, "duel": "",
		"growth": {"level": 5, "xp": 42, "xp_next": 225, "attack": 92, "defense": 20,
			"bag_capacity": 200, "bag": [], "equipped": "", "guild": "guild.nightwatch",
			"pk_mode": "peace", "quickbar": ["", "", "", ""]},
	}, 18, 60, Vector2(-4, 18), Vector2(1, 0), false)
	hud.messages.clear()
	hud.invite = {}
	hud.party = []
	await process_frame
	var requests: Array = []
	var on_pk := func(enabled: bool) -> void: requests.append(["pk", enabled])
	var on_social := func(action: String, value: String) -> void: requests.append([action, value])
	hud.pk_requested.connect(on_pk)
	hud.social_requested.connect(on_social)
	var rects: Dictionary = hud.layout_rects()
	var identity: Rect2 = rects["identity"]
	_tap(identity.position + Vector2(identity.size.x - 16.0, 18.0), 91)
	await process_frame
	_check(hud.moon.page == "攻击模式" and hud.input_blocked(), "identity mode chip did not open attack modes")
	var drawer: Rect2 = hud.moon.panel(hud)
	_tap(hud.moon.row(drawer, 1).get_center(), 92)
	await process_frame
	_check(requests == [["pk", true]] and not hud.moon.opened(), "attack mode selection did not emit or close: %s" % [requests])
	requests.clear()
	_tap((rects["nav_slots"] as Array)[4].get_center(), 93)
	await process_frame
	_check(hud.moon.page == "菜单" and hud.input_blocked(), "menu shortcut did not open the function drawer")
	drawer = hud.moon.panel(hud)
	_tap(drawer.position + Vector2(drawer.size.x - 20.0, 25.0), 94)
	await process_frame
	_check(not hud.moon.opened() and not hud.input_blocked(), "closing the drawer did not restore HUD input")
	hud.party = [{"id": "self", "name": "守夜人", "hp": 90, "max_hp": 120}, {"id": "ally", "name": "听雨", "hp": 60, "max_hp": 100}]
	hud.party_tab = true
	hud._quest_collapsed = false
	_tap((rects["quest"] as Rect2).position + Vector2(90.0, 60.0), 95)
	await process_frame
	_check(hud.moon.page == "队伍" and hud.moon.entries(hud).any(func(e: Array) -> bool: return e[1] == "leave"), "party tab did not open party actions")
	hud.receive_social({"action": "invite", "id": "guest", "name": "长风", "value": "邀请你加入队伍"})
	hud.receive_social({"action": "party_chat", "name": "听雨", "value": "桥头集合"})
	_check(hud.invite.get("id", "") == "guest" and hud.messages[-1].contains("桥头集合"), "party invite or chat did not reach the HUD")
	hud.moon.show_page(hud, "聊天")
	hud.moon.editor.text = "城门集合"
	hud.moon.send_chat(hud)
	_check(requests == [["chat", "城门集合"]], "chat composer did not emit the message: %s" % [requests])
	hud.moon.show_page(hud, "")
	hud.invite = {}
	hud.party_tab = false
	hud.pk_requested.disconnect(on_pk)
	hud.social_requested.disconnect(on_social)


func _hunt_state(hunt: Dictionary) -> Dictionary:
	var growth := {
		"level": 26, "xp": 0, "xp_next": 100, "attack": 120, "defense": 30,
		"equipped": "starter", "bag": [{"id": "starter", "item": "item.moss_iron_spear"}],
	}
	if not hunt.is_empty():
		growth["hunt"] = hunt
	return {
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"growth": growth,
	}


func _hunt_view(overrides: Dictionary) -> Dictionary:
	var hunt := {
		"target": "item.redwake_belt", "auto": false, "name": "赤潮腰带",
		"set_id": "set.redwake", "set_name": "赤潮", "boss": "monster.mire_matriarch",
		"boss_name": "腐潮主母", "map": "map.drowned_mire_4", "location": "沉没祭坛",
		"source": "", "seal": "seal.redwake", "seal_name": "赤潮印记",
		"marks": 1, "need": 3, "kills_left": 2, "rank": "base", "rank_label": "初铸",
		"slot": "belt", "slot_label": "腰带", "level_req": 18, "unlocked": true,
		"complete": false, "can_exchange": false, "drop_eligible": false, "direct_drop": false,
		"next": "item.redwake_belt_t9", "next_name": "赤潮腰带·蚀刻",
		"prerequisite": "", "prerequisite_name": "", "chain": [],
	}
	hunt.merge(overrides, true)
	return hunt


func _check_hunt_hud() -> void:
	hud.set_online(true)
	var rects: Dictionary = hud.layout_rects()
	hud.set_self_state(_hunt_state({}), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	_check(hud.moon.hunt_summary(hud).is_empty(), "empty hunt state produced a tracker summary")

	hud.set_self_state(_hunt_state(_hunt_view({})), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	var summary: Dictionary = hud.moon.hunt_summary(hud)
	_check(String(summary.get("title", "")) == "◆ 猎约 · 赤潮腰带 · 1/3",
		"base hunt title mismatch: %s" % str(summary))
	_check(String(summary.get("detail", "")) == "距印记兑换 2 次 · 普通掉落初铸",
		"base hunt copy confused marks with direct drop: %s" % str(summary))
	_check(absf(float(summary.get("ratio", -1.0)) - 1.0 / 3.0) < 0.001, "base hunt progress ratio mismatch")

	var direct := _hunt_view({
		"rank": "t9", "rank_label": "蚀刻", "marks": 2, "kills_left": 1,
		"direct_drop": true, "drop_eligible": true,
	})
	hud.set_self_state(_hunt_state(direct), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	summary = hud.moon.hunt_summary(hud)
	_check(String(summary.get("detail", "")) == "距印记保底 1 次·首领直掉已开启",
		"direct-drop hunt copy mismatch: %s" % str(summary))

	var pity := _hunt_view({
		"rank": "t10", "rank_label": "星铸", "marks": 1, "kills_left": 2,
		"direct_drop": false, "drop_eligible": false,
	})
	hud.set_self_state(_hunt_state(pity), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	summary = hud.moon.hunt_summary(hud)
	_check(String(summary.get("detail", "")) == "距印记保底 2 次",
		"marks-pity hunt copy mismatch: %s" % str(summary))

	var exchange := _hunt_view({
		"rank": "t10", "rank_label": "星铸", "marks": 3, "kills_left": 0, "can_exchange": true,
	})
	hud.set_self_state(_hunt_state(exchange), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	summary = hud.moon.hunt_summary(hud)
	_check(String(summary.get("detail", "")) == "印记已足 · 可返回铸炉铸成",
		"exchange-ready hunt copy mismatch: %s" % str(summary))
	_check(absf(float(summary.get("ratio", 0.0)) - 1.0) < 0.001, "exchange-ready hunt ratio not full")

	var completed := _hunt_view({"marks": 3, "kills_left": 0, "complete": true, "next_name": "赤潮腰带·星铸"})
	hud.set_self_state(_hunt_state(completed), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	summary = hud.moon.hunt_summary(hud)
	_check(String(summary.get("title", "")).contains("已成") and bool(summary.get("complete", false)),
		"completed hunt summary mismatch: %s" % str(summary))
	_check(String(summary.get("detail", "")) == "本阶已成·下一步：赤潮腰带·星铸",
		"completed hunt next-step copy mismatch: %s" % str(summary))

	var exclusive := _hunt_view({
		"rank": "exclusive", "rank_label": "首领专属", "marks": 3, "kills_left": 0,
		"complete": true, "next_name": "",
	})
	hud.set_self_state(_hunt_state(exclusive), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	summary = hud.moon.hunt_summary(hud)
	_check(String(summary.get("detail", "")) == "首领专属已铸成 · 此系圆满",
		"completed exclusive copy mismatch: %s" % str(summary))

	# The tracker grows to 128px only when quest and hunt rows share it; a hunt
	# alone fits in 94px, and the hunt progress bar stays inside both heights.
	hud.set_self_state(_hunt_state(_hunt_view({})), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	_check(not hud.quests.is_empty(), "HUD quest definitions missing before tracker layout check")
	var combined: Dictionary = hud.moon.tracker_metrics(hud, true, true)
	_check(int(combined.get("height", 0)) == 128 and int(combined.get("hunt_y", 0)) == 100,
		"combined quest/hunt tracker metrics mismatch: %s" % str(combined))
	_check(int(combined.get("hunt_bottom", 999)) <= int(combined.get("height", 0)),
		"combined hunt row was clipped: %s" % str(combined))
	var hunt_only: Dictionary = hud.moon.tracker_metrics(hud, true, false)
	_check(int(hunt_only.get("height", 0)) == 94 and int(hunt_only.get("hunt_y", 0)) == 49,
		"hunt-only tracker metrics mismatch: %s" % str(hunt_only))
	_check(int(hunt_only.get("hunt_bottom", 999)) <= int(hunt_only.get("height", 0)),
		"hunt-only row was clipped: %s" % str(hunt_only))

	# The bag keeps the authoritative hunt payload and forwards explicit track
	# actions to the HUD signal consumed by the combat stage.
	var bag: Control = hud.get("_bag")
	var tracked := _hunt_view({"target": "item.redwake_belt_t9", "auto": false})
	hud.set_self_state(_hunt_state(tracked), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	var bag_growth: Dictionary = bag.get("self_state").get("growth", {})
	_check(String((bag_growth.get("hunt", {}) as Dictionary).get("target", "")) == "item.redwake_belt_t9",
		"bag did not receive the current hunt state")
	var forwarded: Array[String] = []
	var on_track := func(target_id: String) -> void: forwarded.append(target_id)
	hud.hunt_target_requested.connect(on_track)
	bag.hunt_target_requested.emit("item.redwake_belt_t9")
	await process_frame
	_check(forwarded == ["item.redwake_belt_t9"], "bag hunt signal did not forward to HUD: %s" % [forwarded])
	hud.hunt_target_requested.disconnect(on_track)
	_check(_rect_inside(hud.onboarding_card_rect(rects), rects["safe"]),
		"onboarding layout helper drifted outside the safe frame")


func _onboarding_hud_state() -> Dictionary:
	return {
		"id": "self", "hp": 60, "max_hp": 120, "mp": 50, "max_mp": 60, "alive": true,
		"swing": 0, "respawn": 0, "skill": "", "skill_cd": 0, "auto": false, "duel": "",
		"crit_streak": 1, "crit_streak_max": 2,
		"growth": {
			"level": 26, "xp": 0, "xp_next": 100, "attack": 92, "defense": 30,
			"equipped": "starter",
			"bag": [
				{"id": "starter", "item": "item.moss_iron_spear"},
				{"id": "potion.smoke", "item": "item.health_potion", "count": 3},
			],
			"quickbar": ["", "", "", ""],
			"consumable_bar": ["item.health_potion", "", "", "", "", ""],
		},
	}


func _assert_hud_controls(label: String, uses: Array[String], skills: Array[String]) -> void:
	uses.clear()
	skills.clear()
	var bar: Control = hud.get("_consumables")
	bar.call("close_popup")
	var rects: Dictionary = hud.layout_rects()
	var stick: Vector2 = rects["stick_center"]
	_push_touch(120, true, stick)
	_push_drag(120, stick + Vector2(40, 0))
	await process_frame
	_check(hud.move_vector().x > 0.95, "joystick unavailable %s: %s" % [label, hud.move_vector()])
	_push_touch(120, false, stick + Vector2(40, 0))
	await process_frame
	var attack_before := int(hud.attack_press_count)
	_tap((rects["attack"] as Rect2).get_center(), 121)
	await process_frame
	_check(int(hud.attack_press_count) == attack_before + 1, "attack unavailable %s" % label)
	_tap((rects["skill"] as Rect2).get_center(), 122)
	await process_frame
	_check(hud.skill_id.is_empty() or skills == [hud.skill_id],
		"skill unavailable %s: %s" % [label, [skills]])
	_tap((bar.call("slot_rect", 0) as Rect2).get_center(), 123)
	await process_frame
	_check(uses == ["potion.smoke"], "potion unavailable %s: %s" % [label, [uses]])


func _set_hud_school_state(fields: Dictionary) -> void:
	var state := {
		"id": "self", "hp": 120, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
		"skill": "", "skill_cd": 0, "auto": false, "duel": "",
		"crit_streak": 0, "crit_streak_max": 0, "retort_stacks": 0, "retort_stacks_max": 0,
		"tide_ticks": 0, "tide_ticks_max": 0, "tide_haste": 0, "vow_ward": 0, "vow_ward_max": 0,
	}
	state.merge(fields, true)
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)


func _check_school_and_onboarding() -> void:
	hud.moon.show_page(hud, "")
	var bag: Control = hud.get("_bag")
	if bag.is_open():
		bag.call("close_panel", false)
	var map_panel: Control = hud.get("_map_panel")
	if map_panel.is_open():
		map_panel.call("close_panel", false)
	var bar: Control = hud.get("_consumables")
	bar.call("close_popup")
	hud.close_dialogue()
	hud.set_online(true)
	hud.party_tab = false
	hud._quest_collapsed = false
	hud.set_quest_state({})
	var no_entities: Array[Dictionary] = []
	hud.set_entities(no_entities, no_entities)
	hud.set_target({}, "")
	hud.set_self_state(_onboarding_hud_state(), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	hud.restart_onboarding()
	await process_frame
	_check(bool(hud.call("_onboarding_visible")), "active onboarding card was not visible")

	var rects: Dictionary = hud.layout_rects()
	var card: Rect2 = hud.onboarding_card_rect(rects)
	_check(_rect_inside(card, rects["safe"]), "onboarding card leaves the safe frame: %s" % card)
	for key in ["identity", "target", "nav", "minimap", "event", "quest", "footer", "stick",
			"actions", "attack", "consumables", "network", "chat"]:
		_check(not _overlaps(card, rects[key]), "onboarding card overlaps HUD %s" % key)
	var school_rects: Array = hud.call("_school_state_rects", rects)
	_check(school_rects.size() == 1, "active redwake status bar missing during onboarding")
	if school_rects.size() == 1:
		_check(_rect_inside(school_rects[0], rects["safe"]), "school status leaves safe frame")
		_check(not _overlaps(card, school_rects[0]), "school status overlaps onboarding card")

	var uses: Array[String] = []
	var skills: Array[String] = []
	var on_use := func(item_id: String) -> void: uses.append(item_id)
	var on_skill := func(skill_id: String) -> void: skills.append(skill_id)
	hud.use_requested.connect(on_use)
	hud.skill_requested.connect(on_skill)
	await _assert_hud_controls("while onboarding visible", uses, skills)
	_check(bool(hud.call("_onboarding_visible")), "HUD controls hid the onboarding card")

	var attack_before := int(hud.attack_press_count)
	var dismiss_rect: Rect2 = hud.onboarding_dismiss_rect(hud.layout_rects())
	_tap(dismiss_rect.get_center(), 124)
	await process_frame
	_check(bool(hud._onboarding.dismissed) and not bool(hud.call("_onboarding_visible")),
		"dismiss click did not hide onboarding")
	_check(int(hud.attack_press_count) == attack_before, "dismiss click leaked through to attack")
	await _assert_hud_controls("after onboarding dismissed", uses, skills)

	# The settings drawer restarts the onboarding without blocking gameplay.
	hud.moon.show_page(hud, "设置")
	await process_frame
	var rows: Array = hud.moon.entries(hud)
	var row_index := -1
	for index in rows.size():
		var row: Array = rows[index]
		if row.size() > 1 and String(row[1]) == "onboarding":
			row_index = index
			break
	_check(row_index >= 0, "settings drawer has no onboarding restart row")
	if row_index >= 0:
		var drawer: Rect2 = hud.moon.panel(hud)
		_tap(hud.moon.row(drawer, row_index).get_center(), 125)
		await process_frame
	_check(hud._onboarding.active() and hud._onboarding.step_index == 0 and not hud._onboarding.dismissed,
		"settings drawer did not restart onboarding")
	_check(bool(hud.call("_onboarding_visible")), "restarted onboarding card is hidden")

	# HUD context wiring gathers all four ecology roles from monster snapshots
	# and advances the final step from the authoritative enraged flag.
	hud._onboarding.step_index = 8
	var monsters: Array[Dictionary] = [
		{"id": "m.guard", "name": "守卫", "role": "guard", "hp": 120, "max_hp": 120,
			"world_pos": Vector3(-6, 0, 20), "height_m": 1.6, "state": "idle"},
		{"id": "m.hunter", "name": "猎手", "role": "hunter", "hp": 90, "max_hp": 90,
			"world_pos": Vector3(-5, 0, 21), "height_m": 1.5, "state": "chase"},
		{"id": "m.caster", "name": "施法者", "role": "caster", "hp": 80, "max_hp": 80,
			"world_pos": Vector3(-4, 0, 20), "height_m": 1.7, "state": "windup"},
	]
	hud.set_entities(monsters, no_entities)
	hud.set_target({
		"name": "队长", "role": "captain", "enraged": false, "hp": 400, "max_hp": 400,
		"distance": 3.0, "warning": 0,
	}, "m.captain")
	var context: Dictionary = hud.call("_onboarding_context")
	var roles: Array = context.get("seen_roles", [])
	_check(roles.has("guard") and roles.has("hunter") and roles.has("caster") and roles.has("captain"),
		"onboarding context lost ecology roles: %s" % [roles])
	_check(not bool(context.get("boss_enraged", true)), "onboarding context reported false enrage")
	hud.observe_onboarding_context()
	_check(int(hud._onboarding.step_index) == 9, "four ecology roles did not advance HUD onboarding")
	hud.set_target({
		"name": "熔炉暴君", "role": "captain", "enraged": true, "hp": 300, "max_hp": 400,
		"distance": 3.0, "warning": 0,
	}, "m.captain")
	_check(bool((hud.call("_onboarding_context") as Dictionary).get("boss_enraged", false)),
		"onboarding context did not read enraged monster flag")
	hud.observe_onboarding_context()
	_check(bool(hud._onboarding.completed) and not bool(hud._onboarding.active()),
		"enraged snapshot context did not complete HUD onboarding")
	hud.use_requested.disconnect(on_use)
	hud.skill_requested.disconnect(on_skill)
	hud.set_target({}, "")
	hud.set_entities(no_entities, no_entities)

	# School status rows follow only the equipped threshold exposed by the server.
	_set_hud_school_state({})
	rects = hud.layout_rects()
	_check(hud.school_status_entries().is_empty(), "school rows exist without an active set")
	_check((hud.call("_school_state_rects", rects) as Array).is_empty(),
		"school bar rects exist without an active set")
	_set_hud_school_state({"crit_streak": 0, "crit_streak_max": 2})
	var entries: Array = hud.school_status_entries()
	_check(entries.size() == 1 and String(entries[0].get("id", "")) == "redwake"
		and String(entries[0].get("text", "")) == "0/2",
		"redwake idle status mismatch: %s" % [entries])
	_set_hud_school_state({"crit_streak": 1, "crit_streak_max": 2})
	entries = hud.school_status_entries()
	_check(entries.size() == 1 and String(entries[0].get("id", "")) == "redwake"
		and String(entries[0].get("text", "")) == "1/2 · 追击已就绪"
		and absf(float(entries[0].get("ratio", 0.0)) - 0.5) < 0.001,
		"redwake ready status mismatch: %s" % [entries])
	_set_hud_school_state({"retort_stacks": 2, "retort_stacks_max": 3,
		"vow_ward": 50, "vow_ward_max": 120})
	entries = hud.school_status_entries()
	_check(entries.size() == 1 and String(entries[0].get("id", "")) == "nightguard"
		and String(entries[0].get("title", "")) == "长夜守誓"
		and String(entries[0].get("text", "")) == "层数 2/3 · 护盾 50/120"
		and absf(float(entries[0].get("ratio", 0.0)) - 2.0 / 3.0) < 0.001,
		"nightguard status mismatch: %s" % [entries])
	_set_hud_school_state({"tide_ticks": 80, "tide_ticks_max": 80, "tide_haste": 60})
	entries = hud.school_status_entries()
	_check(entries.size() == 1 and String(entries[0].get("id", "")) == "tidecall"
		and String(entries[0].get("title", "")) == "潮汐涌起"
		and String(entries[0].get("text", "")) == "4.0s · 冷却加速 +60%"
		and absf(float(entries[0].get("ratio", 0.0)) - 1.0) < 0.001,
		"active tidecall status mismatch: %s" % [entries])
	_set_hud_school_state({"tide_ticks": 0, "tide_ticks_max": 80, "tide_haste": 0})
	entries = hud.school_status_entries()
	_check(entries.size() == 1 and String(entries[0].get("id", "")) == "tidecall"
		and String(entries[0].get("title", "")) == "潮汐咏者"
		and String(entries[0].get("text", "")) == "月辉解放后开启潮涌",
		"idle tidecall status mismatch: %s" % [entries])
	rects = hud.layout_rects()
	var bars: Array = hud.call("_school_state_rects", rects)
	_check(bars.size() == 1, "active school bar rect missing")
	if bars.size() == 1:
		_check(_rect_inside(bars[0], rects["safe"]), "school status leaves safe frame: %s" % bars[0])
		for key in ["target", "quest", "actions", "attack", "stick", "identity", "footer", "consumables"]:
			_check(not _overlaps(bars[0], rects[key]), "school status overlaps HUD %s" % key)


func _check_visual_states() -> void:
	hud.set_online(true)
	hud.set_self_state({
		"id": "self", "hp": 42, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0,
	}, 18, 60, Vector2(-4, 18), Vector2(0.7, 0.7), false)
	await process_frame
	var vignette: ShaderMaterial = hud.get("_vignette_material")
	if vignette == null:
		_fail("single-pass vignette material is missing")
	else:
		if float(vignette.get_shader_parameter("low_life")) < 0.2:
			_fail("vignette did not follow low-life health")
		hud.reduce_flash = true
		hud.note_hurt()
		await process_frame
		if float(vignette.get_shader_parameter("reduce_flash")) != 1.0:
			_fail("vignette did not follow reduce_flash")
		if float(vignette.get_shader_parameter("hurt")) < 0.5:
			_fail("vignette did not follow hurt feedback")
		hud.reduce_flash = false
		hud.clear_transients()
	hud.set_self_state({
		"id": "self", "hp": 42, "max_hp": 120, "alive": true, "swing": 9, "respawn": 0,
	}, 18, 60, Vector2(-4, 18), Vector2(0.7, 0.7), false)
	var monsters: Array[Dictionary] = [
		{
			"id": "actor.wilds_fork.0", "name": "灰烬猎犬", "hp": 90, "max_hp": 150,
			"world_pos": Vector3(-2.5, 0, 17.0), "height_m": 1.5, "warning": 6,
			"telegraph_ticks": 12, "state": "windup",
		},
		{
			"id": "actor.wilds_fork.3", "name": "蚀骨守林兽", "hp": 300, "max_hp": 300,
			"world_pos": Vector3(-1.0, 0, 19.0), "height_m": 1.95, "warning": 0,
			"telegraph_ticks": 18, "state": "chase",
		},
	]
	var remotes: Array[Dictionary] = [{
		"id": "2", "name": "同行者 2", "hp": 120, "max_hp": 120,
		"world_pos": Vector3(-5.0, 0, 16.0), "height_m": 1.66,
	}]
	hud.set_entities(monsters, remotes)
	hud.set_target({
		"name": "灰烬猎犬", "hp": 90, "max_hp": 150, "distance": 2.1, "warning": 6,
	}, "actor.wilds_fork.0")
	hud.note_hurt()
	hud.add_float(Vector3(-4, 0, 18) + Vector3.UP * 2.0, "-60", Color("#f3cd7c"), true)
	hud.add_banner("重返营地 · 余烬未熄", Color("#f3cd7c"), 1.8)
	hud.clear_transients()
	hud.queue_redraw()
	await process_frame
	await process_frame
	# Death overlay path.
	hud.set_self_state({
		"id": "self", "hp": 0, "max_hp": 120, "alive": false, "swing": 0, "respawn": 30,
	}, 18, 60, Vector2(-4, 18), Vector2(0.7, 0.7), false)
	hud.queue_redraw()
	await process_frame
	# Offline overlay path.
	hud.set_online(false, "重新连接中…")
	hud.queue_redraw()
	await process_frame


func _check_consumables() -> void:
	hud.set_online(true)
	var bar: Control = hud.get("_consumables")
	if bar == null:
		_fail("consumable belt node missing")
		return
	var uses: Array[String] = []
	var assigns: Array = []
	var on_use := func(item_id: String) -> void: uses.append(item_id)
	var on_assign := func(slot: String, item_id: String) -> void: assigns.append([slot, item_id])
	hud.use_requested.connect(on_use)
	hud.assign_consumable_requested.connect(on_assign)
	var starter: Dictionary = {"id": "starter", "item": "item.moss_iron_spear"}
	var potions: Dictionary = {"id": "potion.1", "item": "item.health_potion", "count": 3}
	var returns: Dictionary = {"id": "scroll.ret", "item": "item.return_scroll", "count": 2}
	var randoms: Dictionary = {"id": "scroll.rnd", "item": "item.random_scroll", "count": 1}
	var locked_greater: Dictionary = {"id": "potion.locked", "item": "item.greater_potion", "count": 2, "locked": true}
	var state := {
		"id": "self", "hp": 60, "max_hp": 120, "alive": true, "swing": 0, "respawn": 0, "travel_cd": 0,
		"growth": {
			"level": 1, "xp": 25, "xp_next": 100, "attack": 60, "equipped": "starter",
			"bag": [starter, potions, returns, randoms, locked_greater],
			"consumable_bar": ["item.health_potion", "item.return_scroll", "item.random_scroll", "", "", "item.greater_potion"],
		},
	}
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_check(bool(bar.visible), "consumable belt hidden while in-world")
	var rects: Dictionary = hud.layout_rects()
	var belt: Rect2 = rects["consumables"]
	_check(_rect_inside(belt, rects["safe"]), "consumable belt leaves the safe frame")
	var slot_zero: Rect2 = bar.call("slot_rect", 0)
	_check(slot_zero.is_equal_approx(Rect2(belt.position + Vector2(4, 6), Vector2(38, 38))),
		"consumable slot geometry drifted: %s" % slot_zero)
	# Hovering a slot shows the compact intro card; leaving hides it.
	var motion := InputEventMouseMotion.new()
	motion.position = slot_zero.get_center()
	root.push_input(motion, true)
	await process_frame
	var tip: Dictionary = bar.call("tooltip_text")
	_check(bool(bar.call("tooltip_visible")), "hovering a consumable slot did not show its intro")
	_check(String(tip.get("title", "")) == "烬月药剂", "hover intro title mismatch: %s" % [str(tip)])
	_check(String(tip.get("description", "")) == "恢复 60 点生命", "hover intro effect mismatch: %s" % [str(tip)])
	_check(String(tip.get("status", "")).contains("持有 ×3"), "hover intro status mismatch: %s" % [str(tip)])
	_check(not _overlaps(bar.call("_tooltip_layout", 0, Time.get_ticks_msec())["rect"] as Rect2, belt),
		"intro card overlaps its own belt")
	motion = InputEventMouseMotion.new()
	motion.position = belt.get_center() + Vector2(0, 40)
	root.push_input(motion, true)
	await process_frame
	_check(not bool(bar.call("tooltip_visible")), "leaving the belt kept the hover intro pinned")
	# Tap uses one potion from the first unlocked stack and flashes the intro.
	_tap(slot_zero.get_center(), 80)
	await process_frame
	_check(uses == ["potion.1"], "tapping the potion slot did not request use: %s" % [uses])
	_check(bool(bar.call("tooltip_visible")), "tapping a slot did not briefly show its intro")
	uses.clear()
	# Travel cooldown blocks locally with the remaining seconds.
	state["travel_cd"] = 200
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_tap((bar.call("slot_rect", 1) as Rect2).get_center(), 81)
	await process_frame
	_check(uses.is_empty(), "travel scroll was requested during travel cooldown")
	tip = bar.call("tooltip_text")
	_check(String(tip.get("status", "")).contains("传送冷却"), "cooldown intro did not explain the block: %s" % [str(tip)])
	state["travel_cd"] = 0
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_tap((bar.call("slot_rect", 1) as Rect2).get_center(), 82)
	await process_frame
	_check(uses == ["scroll.ret"], "tapping the return scroll slot did not request use: %s" % [uses])
	uses.clear()
	# Full health blocks potions locally; the server denial path paints the same intro.
	state["hp"] = 120
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_tap((bar.call("slot_rect", 0) as Rect2).get_center(), 83)
	await process_frame
	_check(uses.is_empty(), "potion was requested at full health")
	tip = bar.call("tooltip_text")
	_check(String(tip.get("status", "")) == "生命已满", "full-health intro missing: %s" % [str(tip)])
	hud.notify_consumable_denied("travel_cooldown", "scroll.rnd")
	await process_frame
	tip = bar.call("tooltip_text")
	_check(String(tip.get("status", "")) == "传送冷却中", "server denial did not reach the intro: %s" % [str(tip)])
	state["hp"] = 60
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	# Random scroll in a safe zone is explained, not silently ignored.
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), true)
	await process_frame
	_tap((bar.call("slot_rect", 2) as Rect2).get_center(), 84)
	await process_frame
	_check(uses.is_empty(), "random scroll was requested inside the safe zone")
	tip = bar.call("tooltip_text")
	_check(String(tip.get("status", "")) == "安全区内无法随机传送", "safe-zone intro mismatch: %s" % [str(tip)])
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	# Locked-only stacks explain the lock instead of sending a doomed use.
	_tap((bar.call("slot_rect", 5) as Rect2).get_center(), 85)
	await process_frame
	_check(uses.is_empty(), "locked consumable was requested")
	_check(bool(bar.call("popup_open")), "tapping an exhausted slot did not open the picker")
	bar.call("close_popup")
	await process_frame
	# Empty slot opens the picker: only consumables from the bag are listed.
	_tap((bar.call("slot_rect", 3) as Rect2).get_center(), 86)
	await process_frame
	_check(bool(bar.call("popup_open")), "tapping an empty slot did not open the binding picker")
	var entries: Array = bar.call("popup_entries")
	var entry_ids: Array[String] = []
	for entry: Dictionary in entries:
		entry_ids.append(String(entry["item"]))
	_check(entry_ids == ["item.health_potion", "item.return_scroll", "item.random_scroll", "item.greater_potion"],
		"picker listed wrong candidates: %s" % [entry_ids])
	var popup_rect: Rect2 = bar.call("popup_rect")
	_check(_rect_inside(popup_rect, rects["safe"]), "picker leaves the safe frame")
	var row_rects: Array = bar.call("popup_item_rects")
	_check(row_rects.size() == 4, "picker row count mismatch: %d" % row_rects.size())
	# Hover highlights a picker row, then a tap assigns that consumable to the slot.
	motion = InputEventMouseMotion.new()
	motion.position = (row_rects[3] as Rect2).get_center()
	root.push_input(motion, true)
	await process_frame
	_check(int(bar.get("_popup_hover")) == 3, "picker row hover did not track the pointer")
	_tap((row_rects[3] as Rect2).get_center(), 87)
	await process_frame
	_check(not bool(bar.call("popup_open")), "choosing a picker row did not close the picker")
	_check(assigns.size() == 1 and assigns[0] == ["3", "item.greater_potion"],
		"picker choice did not emit assign_consumable_requested: %s" % [assigns])
	assigns.clear()
	# Right-click opens the picker on a bound slot and the clear control unbinds it.
	var right_click := InputEventMouseButton.new()
	right_click.button_index = MOUSE_BUTTON_RIGHT
	right_click.pressed = true
	right_click.position = (bar.call("slot_rect", 1) as Rect2).get_center()
	root.push_input(right_click, true)
	await process_frame
	_check(bool(bar.call("popup_open")), "right click did not open the binding picker")
	var clear_rect: Rect2 = bar.call("popup_clear_rect")
	_check(clear_rect.has_area(), "bound slot picker is missing the clear control")
	_tap(clear_rect.get_center(), 88)
	await process_frame
	_check(assigns.size() == 1 and assigns[0] == ["1", ""], "clear control did not unbind the slot: %s" % [assigns])
	assigns.clear()
	# Long press opens the picker on touch; Escape closes it.
	_push_touch(89, true, (bar.call("slot_rect", 2) as Rect2).get_center())
	await create_timer(0.55).timeout
	await process_frame
	_check(bool(bar.call("popup_open")), "long press did not open the binding picker")
	_push_touch(89, false, (bar.call("slot_rect", 2) as Rect2).get_center())
	await process_frame
	_key(KEY_ESCAPE)
	await process_frame
	_check(not bool(bar.call("popup_open")), "Escape did not close the binding picker")
	# A tampered snapshot cannot place a non-consumable; the slot degrades to unassignable.
	var tampered: Dictionary = state.duplicate(true)
	(tampered["growth"] as Dictionary)["consumable_bar"] = ["item.health_potion", "item.moss_iron_spear", "", "", "", ""]
	hud.set_self_state(tampered, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	motion = InputEventMouseMotion.new()
	motion.position = (bar.call("slot_rect", 1) as Rect2).get_center()
	root.push_input(motion, true)
	await process_frame
	tip = bar.call("tooltip_text")
	_check(String(tip.get("description", "")) == "仅可装配消耗品", "non-consumable slot was not marked invalid: %s" % [str(tip)])
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	# The belt yields to modal panels, death and disconnects.
	_key(KEY_B)
	await process_frame
	_check(not bool(bar.visible), "consumable belt stayed visible under the bag modal")
	_key(KEY_B)
	await process_frame
	_check(bool(bar.visible), "consumable belt did not return after closing the bag")
	var dead: Dictionary = state.duplicate(true)
	dead["hp"] = 0
	dead["alive"] = false
	hud.set_self_state(dead, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_check(not bool(bar.visible), "consumable belt stayed visible while dead")
	hud.set_self_state(state, 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	_check(bool(bar.visible), "consumable belt did not return after reviving")
	hud.set_online(false)
	await process_frame
	_check(not bool(bar.visible), "consumable belt stayed visible while offline")
	hud.use_requested.disconnect(on_use)
	hud.assign_consumable_requested.disconnect(on_assign)
