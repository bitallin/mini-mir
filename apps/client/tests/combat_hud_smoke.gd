extends SceneTree

const HUD := preload("res://combat/combat_hud.gd")
const UI := preload("res://combat/combat_ui.gd")
const MAPS := "res://generated/maps.json"
const MINIMAP := "res://generated/minimap_nightfall_ashroad.png"
const MAP_ID := "map.nightfall_ashroad"

var hud: Control
var canvas: CanvasLayer
var size := Vector2(960, 540)
var notch := "none"
var errors: Array[String] = []


func _initialize() -> void:
	await process_frame
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--hud-size="):
			var parts := option.trim_prefix("--hud-size=").split("x")
			if parts.size() == 2:
				size = Vector2(float(parts[0]), float(parts[1]))
		elif option == "--notch-left":
			notch = "left"
		elif option == "--notch-right":
			notch = "right"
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
	await _check_targeting()
	await _check_growth_interaction()
	await _check_phase6_controls()
	await _check_phase7_controls()
	await _check_visual_states()
	if errors.is_empty():
		print("PASS combat HUD %dx%d notch=%s" % [int(size.x), int(size.y), notch])
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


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
	var identity: Rect2 = rects["identity"]
	var target: Rect2 = rects["target"]
	var minimap: Rect2 = rects["minimap"]
	var stick: Rect2 = rects["stick"]
	var attack: Rect2 = rects["attack"]
	var hint: Rect2 = rects["hint"]
	var change: Rect2 = rects["change_server"]
	var bag: Rect2 = rects["bag"]
	var pickup: Rect2 = rects["pickup"]
	var skill: Rect2 = rects["skill"]
	var auto_rect: Rect2 = rects["auto"]
	var duel: Rect2 = rects["duel"]
	var quest: Rect2 = rects["quest"]
	var interact: Rect2 = rects["interact"]
	var dialogue: Rect2 = rects["dialogue"]
	var named := {
		"identity": identity, "target": target, "minimap": minimap,
		"stick": stick, "attack": attack, "hint": hint, "change_server": change,
		"bag": bag, "pickup": pickup, "skill": skill, "auto": auto_rect, "duel": duel,
		"quest": quest, "interact": interact, "dialogue": dialogue,
	}
	for name: String in named:
		var rect: Rect2 = named[name]
		if not _rect_inside(rect, area):
			_fail("%s %s leaves safe area %s" % [name, rect, area])
	for pair in [["identity", "target"], ["target", "minimap"], ["stick", "attack"], ["identity", "hint"],
			["minimap", "change_server"], ["bag", "minimap"], ["bag", "target"], ["bag", "identity"],
			["pickup", "attack"], ["pickup", "hint"], ["pickup", "stick"], ["pickup", "target"],
			["skill", "attack"], ["skill", "pickup"], ["skill", "hint"], ["skill", "stick"],
			["auto", "pickup"], ["auto", "skill"], ["auto", "target"], ["auto", "minimap"],
			["duel", "pickup"], ["duel", "auto"], ["duel", "minimap"], ["duel", "change_server"],
			["duel", "hint"], ["duel", "quest"], ["duel", "interact"], ["duel", "stick"],
			["duel", "target"], ["duel", "dialogue"],
			["quest", "identity"], ["quest", "interact"], ["quest", "hint"], ["quest", "stick"],
			["interact", "hint"], ["interact", "dialogue"], ["dialogue", "hint"], ["dialogue", "stick"]]:
		if _overlaps(named[pair[0]], named[pair[1]]):
			_fail("%s overlaps %s" % [pair[0], pair[1]])
	if identity.position.y > area.position.y + 20.0 or minimap.position.y > area.position.y + 20.0:
		_fail("top cards do not respect top margin")
	if absf(area.end.x - attack.end.x - 16.0) > 1.0 or absf(area.end.y - attack.end.y - 16.0) > 1.0:
		_fail("attack button drifts away from the bottom-right safe corner")
	if absf(stick.position.x - area.position.x - 16.0) > 1.0 or absf(area.end.y - stick.end.y - 16.0) > 1.0:
		_fail("joystick drifts away from the bottom-left safe corner")
	if hint.end.y > stick.position.y:
		_fail("hint overlaps the joystick column")
	if target.get_center().x < area.get_center().x - 1.0 or target.get_center().x > area.get_center().x + 1.0:
		_fail("target card is not centered in the safe area")
	if absf(change.end.x - minimap.end.x) > 1.0:
		_fail("change-server control is not right-aligned under the minimap")
	if absf(bag.end.x + 8.0 - minimap.position.x) > 1.0:
		_fail("bag button is not docked 8px left of the minimap")
	if absf(pickup.end.x - attack.end.x) > 1.0 or absf(attack.position.y - 10.0 - pickup.end.y) > 1.0:
		_fail("pickup button is not stacked above the attack button")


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
			"level": 1, "xp": 25, "xp_next": 100, "attack": attack,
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
	if not hud.has_growth or hud.self_level != 1 or hud.self_attack != 60 or hud.self_weapon_name != "苔铁叶矛":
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
	_key(KEY_B)
	await process_frame
	if not hud.bag_open():
		_fail("B key did not open the bag")
	var equipped_requests: Array[String] = []
	var discard_requests: Array[String] = []
	hud.equip_requested.connect(func(item_id: String) -> void: equipped_requests.append(item_id))
	hud.discard_requested.connect(func(item_id: String) -> void: discard_requests.append(item_id))
	hud.set_self_state(_growth_state("starter", 60, [starter, drop_one, drop_two]), 18, 60, Vector2(-30, 19), Vector2(1, 0), false)
	await process_frame
	var bag: Control = hud.get("_bag")
	if bag == null or not bag.is_open():
		_fail("bag node missing or closed on state update")
		return
	var bag_rects: Dictionary = bag.layout_rects()
	var slots: Array = bag_rects["slots"]
	_tap((slots[1] as Rect2).get_center(), 42)
	await process_frame
	if int(bag.selected) != 1:
		_fail("tapping a bag slot did not select it")
	_tap((slots[5] as Rect2).get_center(), 41)
	await process_frame
	if int(bag.selected) != 1:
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
	_tap((bag_rects["discard"] as Rect2).get_center(), 44)
	await process_frame
	if not discard_requests.is_empty() or bool(bag.confirm_discard):
		_fail("equipped item discard was accepted")
	# Starter item cannot be discarded.
	_tap((slots[0] as Rect2).get_center(), 45)
	await process_frame
	_tap((bag_rects["discard"] as Rect2).get_center(), 46)
	await process_frame
	if not discard_requests.is_empty() or bool(bag.confirm_discard):
		_fail("starter item discard was accepted")
	# Unequipped rare item needs a second tap to confirm.
	_tap((slots[2] as Rect2).get_center(), 47)
	await process_frame
	_tap((bag_rects["discard"] as Rect2).get_center(), 48)
	await process_frame
	if not discard_requests.is_empty() or not bool(bag.confirm_discard):
		_fail("first discard tap did not arm confirmation")
	_tap((bag_rects["discard"] as Rect2).get_center(), 49)
	await process_frame
	if discard_requests != ["drop.2"]:
		_fail("second discard tap did not emit discard_requested: %s" % [discard_requests])
	discard_requests.clear()
	# A snapshot that changes the selected slot disarms an armed discard confirmation.
	_tap((bag_rects["discard"] as Rect2).get_center(), 54)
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
	button_drop["world_pos"] = projected - Vector3.UP * 1.45
	var button_views: Array[Dictionary] = [button_drop]
	hud.set_drops(button_views)
	await process_frame
	if hud.drop_at(attack_center) != "drop.9":
		_fail("could not place a drop badge over the attack button for the priority check")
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
