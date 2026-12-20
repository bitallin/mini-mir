extends SceneTree

const CONNECTION = preload("res://networking/world_connection.gd")

var errors: Array[String] = []


func _initialize() -> void:
	await process_frame
	_check_valid_snapshot()
	_check_malformed_growth()
	_check_malformed_drops_and_events()
	_check_legacy_snapshot()
	if errors.is_empty():
		print("PASS world connection validation")
		quit(0)
	else:
		for message in errors:
			push_error(message)
		quit(1)


func _fail(message: String) -> void:
	errors.append(message)


func _new_link() -> Variant:
	var link = CONNECTION.new()
	link.instance_id = "inst"
	link.self_id = "1"
	link.server_tick = 0
	return link


func _snapshot(tick: int) -> Dictionary:
	return {
		"type": "snapshot", "instance_id": "inst", "server_tick": tick,
		"players": [{"id": "1", "x": 1.0, "z": 2.0}],
		"combat": {
			"players": [{
				"id": "1", "hp": 120, "max_hp": 120, "alive": true, "target": "",
				"growth": {
					"level": 1, "xp": 0, "xp_next": 100, "attack": 60,
					"equipped": "starter",
					"bag": [{"id": "starter", "item": "item.moss_iron_spear"}],
				},
			}],
			"monsters": [],
			"drops": [{
				"id": "drop.1", "item": "item.lost_moonspine", "x": 1.0, "z": 2.0, "owner": "1",
			}],
			"events": [{
				"seq": 1, "tick": 1, "kind": "loot", "source": "monster.1", "target": "1",
				"x": 1.0, "z": 2.0, "item": "item.lost_moonspine", "drop": "drop.1",
			}],
		},
	}


func _check_valid_snapshot() -> void:
	var link = _new_link()
	if not bool(link.call("_accept_snapshot", _snapshot(1), 0)):
		_fail("valid growth snapshot was rejected")
		link.free()
		return
	if not bool(link.has_growth) or link.server_tick != 1:
		_fail("valid growth snapshot did not set growth state")
	if not link.drops.has("drop.1") or link.events.size() != 1:
		_fail("valid drops/events were not parsed")
	if String(link.combat_players["1"]["growth"]["equipped"]) != "starter":
		_fail("valid growth fields were not parsed")
	if bool(link.call("_accept_snapshot", _snapshot(1), 0)):
		_fail("stale server_tick was accepted")
	var wrong_instance := _snapshot(2)
	wrong_instance["instance_id"] = "other"
	if bool(link.call("_accept_snapshot", wrong_instance, 0)):
		_fail("snapshot from another instance was accepted")
	if link.server_tick != 1 or link.drops.size() != 1:
		_fail("rejected snapshot mutated existing state")
	link.free()


func _reject_growth(label: String, mutate: Callable) -> void:
	var link = _new_link()
	if not bool(link.call("_accept_snapshot", _snapshot(1), 0)):
		_fail("baseline snapshot rejected before growth case " + label)
		link.free()
		return
	var packet := _snapshot(2)
	mutate.call(packet)
	if bool(link.call("_accept_snapshot", packet, 0)):
		_fail("malformed growth snapshot accepted: " + label)
	elif link.server_tick != 1 or link.drops.size() != 1 or not bool(link.has_growth):
		_fail("malformed growth snapshot mutated state: " + label)
	link.free()


func _check_malformed_growth() -> void:
	_reject_growth("duplicate bag ids", func(p: Dictionary) -> void:
		var bag: Array = p["combat"]["players"][0]["growth"]["bag"]
		bag.append({"id": "starter", "item": "item.lost_moonspine"})
	)
	_reject_growth("equipped missing from bag", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["equipped"] = "drop.missing"
	)
	_reject_growth("empty bag", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["bag"] = []
	)
	_reject_growth("zero level", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["level"] = 0
	)
	_reject_growth("zero attack", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["attack"] = 0
	)
	_reject_growth("non-dictionary growth", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"] = []
	)
	_reject_growth("xp at next threshold", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["xp"] = 100
	)
	_reject_growth("xp without a next threshold", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["xp_next"] = 0
		p["combat"]["players"][0]["growth"]["xp"] = 5
	)
	_reject_growth("dead state with positive hp", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["alive"] = false
	)
	_reject_growth("non-boolean alive flag", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["alive"] = "true"
	)
	_reject_growth("mixed growth players", func(p: Dictionary) -> void:
		p["players"].append({"id": "2", "x": 3.0, "z": 4.0})
		p["combat"]["players"].append({"id": "2", "hp": 120, "max_hp": 120, "alive": true, "target": ""})
	)


func _check_malformed_drops_and_events() -> void:
	var link = _new_link()
	link.call("_accept_snapshot", _snapshot(1), 0)
	var cases: Array[Dictionary] = []
	var no_growth := _snapshot(2)
	no_growth["combat"]["players"][0].erase("growth")
	cases.append({"label": "drops without growth", "packet": no_growth})
	var duplicate_drop := _snapshot(2)
	duplicate_drop["combat"]["drops"].append({
		"id": "drop.1", "item": "item.lost_moonspine", "x": 1.0, "z": 2.0, "owner": "1",
	})
	cases.append({"label": "duplicate drop id", "packet": duplicate_drop})
	var nan_drop := _snapshot(2)
	nan_drop["combat"]["drops"][0]["x"] = NAN
	cases.append({"label": "non-finite drop position", "packet": nan_drop})
	var bad_owner := _snapshot(2)
	bad_owner["combat"]["drops"][0]["owner"] = 7
	cases.append({"label": "non-string drop owner", "packet": bad_owner})
	var unknown_event := _snapshot(2)
	unknown_event["combat"]["events"][0]["kind"] = "teleport"
	cases.append({"label": "unknown event kind", "packet": unknown_event})
	var long_request := _snapshot(2)
	long_request["combat"]["events"][0]["request"] = "r".repeat(65)
	cases.append({"label": "overlong event request", "packet": long_request})
	var bad_event_coord := _snapshot(2)
	bad_event_coord["combat"]["events"][0]["x"] = INF
	cases.append({"label": "non-finite event position", "packet": bad_event_coord})
	for entry in cases:
		if bool(link.call("_accept_snapshot", entry["packet"], 0)):
			_fail("malformed snapshot accepted: " + String(entry["label"]))
		elif link.server_tick != 1 or link.drops.size() != 1 or link.events.size() != 1:
			_fail("malformed snapshot mutated state: " + String(entry["label"]))
	link.free()


func _check_legacy_snapshot() -> void:
	var link = _new_link()
	var packet := {
		"type": "snapshot", "instance_id": "inst", "server_tick": 1,
		"players": [{"id": "1", "x": 1.0, "z": 2.0}],
		"combat": {
			"players": [{"id": "1", "hp": 120, "max_hp": 120, "alive": true, "target": ""}],
			"monsters": [],
			"events": [],
		},
	}
	if not bool(link.call("_accept_snapshot", packet, 0)):
		_fail("legacy combat snapshot without growth was rejected")
	elif bool(link.has_growth) or not bool(link.has_combat):
		_fail("legacy snapshot misclassified growth state")
	link.free()
