extends SceneTree

const CONNECTION = preload("res://networking/world_connection.gd")

var errors: Array[String] = []


func _initialize() -> void:
	await process_frame
	_check_valid_snapshot()
	_check_malformed_growth()
	_check_malformed_drops_and_events()
	_check_sparse_combat_delta()
	_check_legacy_snapshot()
	_check_phase6_protocol()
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


func _check_sparse_combat_delta() -> void:
	var link = _new_link()
	var baseline := _snapshot(1)
	baseline["players"].append({"id": "2", "x": 3.0, "z": 4.0})
	baseline["combat"]["players"].append({
		"id": "2", "hp": 120, "max_hp": 120, "alive": true, "target": "",
		"growth": {"level": 1, "item": "item.moss_iron_spear"},
	})
	if not bool(link.call("_accept_snapshot", baseline, 0)):
		_fail("two-player baseline was rejected")
		link.free()
		return
	if link.combat_players.size() != 2:
		_fail("baseline did not keep both player states")
	# Unchanged combat entries may be omitted while positions continue to move.
	var quiet := _snapshot(2)
	quiet["players"].append({"id": "2", "x": 3.5, "z": 4.0})
	quiet["combat"]["players"] = []
	quiet["combat"]["drops"] = []
	quiet["combat"]["events"] = []
	if not bool(link.call("_accept_snapshot", quiet, 0)):
		_fail("sparse combat snapshot was rejected")
	elif link.combat_players.size() != 2 or not link.combat_players["2"].has("growth"):
		_fail("sparse snapshot did not preserve existing combat state")
	elif String(link.combat_players["1"]["growth"]["equipped"]) != "starter":
		_fail("sparse snapshot lost self growth")
	# A changed remote entry merges over its previous state.
	var hurt := _snapshot(3)
	hurt["players"].append({"id": "2", "x": 3.5, "z": 4.0})
	hurt["combat"]["players"] = [{
		"id": "2", "hp": 75, "max_hp": 120, "alive": true, "target": "",
		"growth": {"level": 1, "item": "item.moss_iron_spear"},
	}]
	hurt["combat"]["drops"] = []
	hurt["combat"]["events"] = []
	if not bool(link.call("_accept_snapshot", hurt, 0)):
		_fail("remote combat update was rejected")
	elif int(link.combat_players["2"]["hp"]) != 75 or not link.combat_players.has("1"):
		_fail("sparse remote update was not merged")
	# Leaving interest removes the cached remote state.
	var alone := _snapshot(4)
	alone["combat"]["players"] = []
	alone["combat"]["drops"] = []
	alone["combat"]["events"] = []
	if not bool(link.call("_accept_snapshot", alone, 0)):
		_fail("snapshot after peer left interest was rejected")
	elif link.combat_players.size() != 1 or link.combat_players.has("2"):
		_fail("peer that left interest kept a stale combat state")
	# A newly visible peer without an entry cannot be reconstructed.
	var newcomer := _snapshot(5)
	newcomer["players"].append({"id": "3", "x": 5.0, "z": 6.0})
	newcomer["combat"]["players"] = []
	newcomer["combat"]["drops"] = []
	newcomer["combat"]["events"] = []
	if bool(link.call("_accept_snapshot", newcomer, 0)):
		_fail("new visible player without combat state was accepted")
	elif link.server_tick != 4:
		_fail("rejected sparse newcomer mutated state")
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

func _check_phase6_protocol() -> void:
	var link = _new_link()
	var baseline := _snapshot(1)
	baseline["combat"]["players"][0]["skill_cd"] = 12
	baseline["combat"]["players"][0]["auto"] = true
	baseline["combat"]["players"][0]["quest"] = {"id": "quest.test", "status": "active", "progress": [1]}
	baseline["combat"]["events"] = [
		{"seq": 1, "tick": 1, "kind": "talk", "source": "1", "target": "npc.test",
			"x": 1.0, "z": 2.0, "quest": "quest.test", "reason": "accepted"},
		{"seq": 2, "tick": 1, "kind": "skill_swing", "source": "1", "target": "",
			"x": 1.0, "z": 2.0, "aim_x": 1.0, "aim_z": 0.0, "skill": "skill.flame_wheel", "amount": 90},
		{"seq": 3, "tick": 1, "kind": "auto", "source": "1", "x": 1.0, "z": 2.0, "reason": "enabled"},
	]
	if not bool(link.call("_accept_snapshot", baseline, 0)):
		_fail("valid Phase 6 snapshot was rejected")
		link.free()
		return
	if not bool(link.auto_active) or link.self_skill_cd != 12:
		_fail("self auto/skill state not parsed")
	if String(link.quest.get("id", "")) != "quest.test" or String(link.quest.get("status", "")) != "active":
		_fail("self quest view not parsed")
	if link.events.size() != 3 or String(link.events[0]["quest"]) != "quest.test" or \
			String(link.events[1]["skill"]) != "skill.flame_wheel":
		_fail("Phase 6 event fields not parsed: %s" % [link.events])
	# Max-level growth boundary and completed quest parsing remain valid.
	var completed := _snapshot(2)
	completed["combat"]["players"][0]["auto"] = false
	completed["combat"]["players"][0]["quest"] = {
		"id": "quest.test", "status": "completed", "progress": [3],
	}
	completed["combat"]["events"] = []
	if not bool(link.call("_accept_snapshot", completed, 0)):
		_fail("completed quest snapshot was rejected")
	elif bool(link.auto_active) or String(link.quest.get("status", "")) != "completed":
		_fail("completed snapshot did not update quest/auto state")
	link.free()
	var cases: Array[Dictionary] = [
		{"label": "negative skill cooldown", "field": "skill_cd", "value": -1},
		{"label": "non-integer skill cooldown", "field": "skill_cd", "value": "4"},
		{"label": "non-string skill id", "field": "skill", "value": 7},
		{"label": "overlong skill id", "field": "skill", "value": "s".repeat(65)},
		{"label": "non-boolean auto", "field": "auto", "value": 1},
		{"label": "unknown quest status", "field": "quest", "value": {"id": "quest.test", "status": "paused"}},
		{"label": "active quest missing progress", "field": "quest", "value": {"id": "quest.test", "status": "active"}},
		{"label": "completed quest empty progress", "field": "quest", "value": {"id": "quest.test", "status": "completed", "progress": []}},
		{"label": "quest progress wrong type", "field": "quest", "value": {"id": "quest.test", "status": "active", "progress": ["1"]}},
		{"label": "quest id too long", "field": "quest", "value": {"id": "q".repeat(65), "status": "available"}},
	]
	for entry in cases:
		var bad_link = _new_link()
		var good := _snapshot(1)
		good["combat"]["players"][0]["auto"] = true
		if not bool(bad_link.call("_accept_snapshot", good, 0)):
			_fail("Phase 6 baseline rejected before case " + String(entry["label"]))
			bad_link.free()
			continue
		var bad := _snapshot(2)
		bad["combat"]["players"][0][String(entry["field"])] = entry["value"]
		if bool(bad_link.call("_accept_snapshot", bad, 0)):
			_fail("malformed Phase 6 snapshot accepted: " + String(entry["label"]))
		elif bad_link.server_tick != 1 or not bad_link.auto_active:
			_fail("malformed Phase 6 snapshot mutated state: " + String(entry["label"]))
		bad_link.free()
	var event_link = _new_link()
	event_link.call("_accept_snapshot", _snapshot(1), 0)
	var long_event := _snapshot(2)
	long_event["combat"]["events"][0]["kind"] = "talk"
	long_event["combat"]["events"][0]["quest"] = "q".repeat(65)
	if bool(event_link.call("_accept_snapshot", long_event, 0)):
		_fail("overlong quest event field was accepted")
	elif event_link.server_tick != 1:
		_fail("rejected quest event mutated state")
	var no_combat_link = _new_link()
	if not bool(no_combat_link.call("_accept_snapshot", {
		"type": "snapshot", "instance_id": "inst", "server_tick": 1,
		"players": [{"id": "1", "x": 1.0, "z": 2.0}],
	}, 0)):
		_fail("combatless snapshot with Phase 6 defaults was rejected")
	elif bool(no_combat_link.auto_active) or not no_combat_link.quest.is_empty():
		_fail("combatless snapshot leaked Phase 6 state")
	no_combat_link.free()
	event_link.free()
