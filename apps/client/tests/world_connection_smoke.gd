extends SceneTree

const CONNECTION = preload("res://networking/world_connection.gd")

var errors: Array[String] = []


func _initialize() -> void:
	await process_frame
	_check_valid_snapshot()
	_check_malformed_growth()
	_check_recycle_protocol()
	_check_malformed_drops_and_events()
	_check_sparse_combat_delta()
	_check_legacy_snapshot()
	_check_name_retention()
	_check_phase6_protocol()
	_check_phase7_protocol()
	_check_phase8_bulletin()
	_check_character_protocol()
	_check_warrior_protocol()
	_check_swing_window_protocol()
	_check_consumable_protocol()
	_check_embermoon_protocol()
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
	if String(link.combat_players["1"]["growth"].get("body", "")) != "male":
		_fail("default body was not parsed as male")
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
	_reject_growth("invalid body", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["body"] = "robot"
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


func _check_recycle_protocol() -> void:
	var link = _new_link()
	var packet := _snapshot(1)
	packet["combat"]["players"][0]["growth"]["auto_salvage"] = {
		"enabled": true, "rarities": ["common", "rare"], "slots": ["weapon", "armor"],
	}
	if not bool(link.call("_accept_snapshot", packet, 0)):
		_fail("valid auto recycle policy was rejected")
		link.free()
		return
	var parsed: Dictionary = link.combat_players["1"]["growth"].get("auto_salvage", {})
	if parsed != {"enabled": true, "rarities": ["common", "rare"], "slots": ["weapon", "armor"]}:
		_fail("auto recycle policy was not parsed: " + str(parsed))
	link.free()
	var default_link = _new_link()
	if not bool(default_link.call("_accept_snapshot", _snapshot(1), 0)) \
			or default_link.combat_players["1"]["growth"].get("auto_salvage", {}) \
				!= {"enabled": false, "rarities": [], "slots": []}:
		_fail("missing auto recycle policy did not default to disabled and empty")
	default_link.free()
	_reject_growth("non-dictionary auto recycle policy", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["auto_salvage"] = [])
	_reject_growth("non-boolean auto recycle enabled", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["auto_salvage"] = {
			"enabled": "true", "rarities": ["common"], "slots": ["weapon"]})
	_reject_growth("enabled auto recycle without rarities", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["auto_salvage"] = {
			"enabled": true, "rarities": [], "slots": ["weapon"]})
	_reject_growth("enabled auto recycle without slots", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["auto_salvage"] = {
			"enabled": true, "rarities": ["common"], "slots": []})
	_reject_growth("duplicate auto recycle rarity", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["auto_salvage"] = {
			"enabled": false, "rarities": ["common", "common"], "slots": ["weapon"]})
	_reject_growth("unknown auto recycle rarity", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["auto_salvage"] = {
			"enabled": false, "rarities": ["legendary"], "slots": ["weapon"]})
	_reject_growth("non-array auto recycle rarities", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["auto_salvage"] = {
			"enabled": false, "rarities": {}, "slots": ["weapon"]})
	_reject_growth("duplicate auto recycle slot", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["auto_salvage"] = {
			"enabled": false, "rarities": ["common"], "slots": ["weapon", "weapon"]})
	_reject_growth("non-string auto recycle slot", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["auto_salvage"] = {
			"enabled": false, "rarities": ["common"], "slots": [7]})
	_reject_growth("overlong auto recycle slot", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["auto_salvage"] = {
			"enabled": false, "rarities": ["common"], "slots": ["s".repeat(33)]})
	var valid_event = _new_link()
	var event_packet := _snapshot(2)
	event_packet["combat"]["events"] = [{
		"seq": 2, "tick": 2, "kind": "salvage", "source": "1", "count": 1,
		"gold": 12, "items": ["item.ember_dust"], "auto": true, "x": 1.0, "z": 2.0,
	}]
	if not bool(valid_event.call("_accept_snapshot", event_packet, 0)) \
			or not bool((valid_event.events[0] as Dictionary).get("auto", false)):
		_fail("automatic recycle event was not parsed")
	valid_event.free()
	_reject_growth("non-boolean auto recycle event flag", func(p: Dictionary) -> void:
		p["combat"]["events"][0]["auto"] = "yes")
	var action_link = _new_link()
	action_link.call("_set_state", WorldConnection.State.ONLINE)
	if not bool(action_link.request_auto_salvage(true, ["common", "rare"], ["weapon", "armor"])) \
			or not bool(action_link.request_auto_salvage(false, [], [])):
		_fail("valid auto recycle request was rejected locally")
	if bool(action_link.request_auto_salvage(true, [], ["weapon"])) \
			or bool(action_link.request_auto_salvage(true, ["common"], [])) \
			or bool(action_link.request_auto_salvage(true, ["legendary"], ["weapon"])) \
			or bool(action_link.request_auto_salvage(true, ["common", "common"], ["weapon"])) \
			or bool(action_link.request_auto_salvage(true, ["common"], ["weapon", "weapon"])) \
			or bool(action_link.request_auto_salvage(true, [7], ["weapon"])) \
			or bool(action_link.request_auto_salvage(true, ["common"], [7])) \
			or bool(action_link.request_auto_salvage(true, ["common"], ["s".repeat(33)])):
		_fail("invalid auto recycle request was accepted locally")
	action_link.free()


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
		"growth": {"level": 1, "item": "item.moss_iron_spear", "body": "female"},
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
	elif String(link.combat_players["2"]["growth"].get("body", "")) != "female":
		_fail("remote brief body was not parsed")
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

func _check_name_retention() -> void:
	var link = _new_link()
	var packet := {
		"type": "snapshot", "instance_id": "inst", "server_tick": 1,
		"players": [
			{"id": "1", "x": 1.0, "z": 2.0},
			{"id": "2", "name": "守夜人乙", "x": 3.0, "z": 4.0},
		],
		"combat": {
			"players": [
				{"id": "1", "hp": 120, "max_hp": 120, "alive": true, "target": ""},
				{"id": "2", "hp": 110, "max_hp": 120, "alive": true, "target": ""},
			],
			"monsters": [], "events": [],
		},
	}
	if not bool(link.call("_accept_snapshot", packet, 0)):
		_fail("named snapshot rejected")
	elif String(link.player_names.get("2", "")) != "守夜人乙":
		_fail("first-sight remote name missing")
	var repeated := packet.duplicate(true)
	repeated["server_tick"] = 2
	repeated["players"][1]["x"] = 3.5
	repeated["players"][1].erase("name")
	if not bool(link.call("_accept_snapshot", repeated, 0)):
		_fail("repeat snapshot without remote name rejected")
	elif String(link.player_names.get("2", "")) != "守夜人乙":
		_fail("remote name was not retained across compact snapshots")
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



func _check_phase8_bulletin() -> void:
	var link = _new_link()
	link.ticket_mode = true
	link.call("_set_state", WorldConnection.State.JOINING)
	var received := [0]
	link.bulletin_received.connect(func() -> void: received[0] += 1)
	var welcome := {
		"type": "welcome", "protocol": 2, "self_id": "1", "generation": 1,
		"map_id": "map.test", "bounds_m": [40, 40], "realm_id": "realm.test",
		"character_name": "行者", "instance_slot": 0,
		"bulletin": {
			"announcements": [{"id": "notice-1", "text": "今夜灰烬潮汐将至", "kind": "normal"}],
			"events": [{
				"id": "event.ash_tide", "display_name": "灰烬潮汐", "summary": "击杀经验提升",
				"remaining_s": 120, "xp_bonus_percent": 50,
			}],
		},
		"baseline": _snapshot(1),
	}
	link.call("_handle_message", welcome, 1000)
	if link.state != WorldConnection.State.ONLINE or received[0] != 1:
		_fail("welcome with bulletin did not go online or emit bulletin_received")
	var announcements: Array = link.bulletin.get("announcements", [])
	var events: Array = link.bulletin.get("events", [])
	if announcements.size() != 1 or String(announcements[0].get("text", "")) != "今夜灰烬潮汐将至":
		_fail("welcome bulletin announcements not parsed: %s" % [link.bulletin])
	if events.size() != 1 or String(events[0].get("id", "")) != "event.ash_tide" or \
			int(events[0].get("remaining_s", 0)) != 120 or int(events[0].get("xp_bonus_percent", 0)) != 50:
		_fail("welcome bulletin events not parsed: %s" % [link.bulletin])
	# An incremental bulletin replaces the active set without touching server_tick.
	var update := {
		"type": "bulletin",
		"announcements": [{"id": "notice-2", "text": "营地补给已送达", "kind": "urgent"}],
		"events": [],
	}
	link.call("_handle_message", update, 2000)
	if received[0] != 2 or not (link.bulletin.get("events", []) as Array).is_empty():
		_fail("bulletin update did not replace state and emit")
	if String(link.bulletin["announcements"][0].get("kind", "")) != "urgent" or link.server_tick != 1:
		_fail("bulletin update mutated snapshot state or lost kind")
	# Malformed bulletin messages reject the connection instead of partially applying.
	var reject_link = _new_link()
	reject_link.ticket_mode = true
	reject_link.call("_set_state", WorldConnection.State.JOINING)
	reject_link.call("_handle_message", welcome, 1000)
	if reject_link.state != WorldConnection.State.ONLINE:
		_fail("valid bulletin welcome was rejected")
	reject_link.call("_handle_message", {
		"type": "bulletin", "announcements": [], "events": [{
			"id": "event.ash_tide", "display_name": "灰烬潮汐", "summary": "x",
			"remaining_s": -1, "xp_bonus_percent": 50,
		}],
	}, 2000)
	if reject_link.state != WorldConnection.State.REJECTED or reject_link.rejection_code != "invalid_bulletin":
		_fail("negative bulletin remaining_s was not rejected")
	var cases: Array[Dictionary] = [
		{"label": "non-dictionary bulletin", "value": []},
		{"label": "missing arrays", "value": {"announcements": [], "events": {}}},
		{"label": "too many announcements", "value": {
			"announcements": [
				{"id": "a", "text": "1", "kind": "normal"}, {"id": "b", "text": "2", "kind": "normal"},
				{"id": "c", "text": "3", "kind": "normal"}, {"id": "d", "text": "4", "kind": "normal"},
			], "events": [],
		}},
		{"label": "duplicate announcement id", "value": {
			"announcements": [
				{"id": "a", "text": "1", "kind": "normal"}, {"id": "a", "text": "2", "kind": "normal"},
			], "events": [],
		}},
		{"label": "empty announcement text", "value": {
			"announcements": [{"id": "a", "text": "", "kind": "normal"}], "events": [],
		}},
		{"label": "overlong announcement text", "value": {
			"announcements": [{"id": "a", "text": "字".repeat(121), "kind": "normal"}], "events": [],
		}},
		{"label": "unknown announcement kind", "value": {
			"announcements": [{"id": "a", "text": "x", "kind": "hint"}], "events": [],
		}},
		{"label": "non-string summary", "value": {
			"announcements": [], "events": [{
				"id": "event.ash_tide", "display_name": "灰烬潮汐", "summary": 7,
				"remaining_s": 30, "xp_bonus_percent": 50,
			}],
		}},
		{"label": "zero xp bonus", "value": {
			"announcements": [], "events": [{
				"id": "event.ash_tide", "display_name": "灰烬潮汐", "summary": "x",
				"remaining_s": 30, "xp_bonus_percent": 0,
			}],
		}},
		{"label": "non-numeric remaining", "value": {
			"announcements": [], "events": [{
				"id": "event.ash_tide", "display_name": "灰烬潮汐", "summary": "x",
				"remaining_s": "30", "xp_bonus_percent": 50,
			}],
		}},
		{"label": "duplicate event id", "value": {
			"announcements": [], "events": [
				{"id": "event.ash_tide", "display_name": "甲", "summary": "x", "remaining_s": 30, "xp_bonus_percent": 50},
				{"id": "event.ash_tide", "display_name": "乙", "summary": "y", "remaining_s": 30, "xp_bonus_percent": 50},
			],
		}},
	]
	for entry in cases:
		if not reject_link.call("_parse_bulletin", entry["value"]).is_empty():
			_fail("malformed bulletin accepted: " + String(entry["label"]))
	reject_link.free()
	# A legacy welcome without a bulletin stays accepted with an empty bulletin.
	var legacy = _new_link()
	legacy.ticket_mode = true
	legacy.call("_set_state", WorldConnection.State.JOINING)
	var legacy_welcome := welcome.duplicate(true)
	legacy_welcome.erase("bulletin")
	legacy.call("_handle_message", legacy_welcome, 1000)
	if legacy.state != WorldConnection.State.ONLINE or not (legacy.bulletin.get("events", []) as Array).is_empty():
		_fail("welcome without bulletin was rejected or leaked bulletin state")
	legacy.free()
	link.free()


func _check_phase7_protocol() -> void:
	var link = _new_link()
	var baseline := _snapshot(1)
	baseline["combat"]["players"][0]["duel"] = "2"
	baseline["combat"]["events"] = [
		{"seq": 1, "tick": 1, "kind": "enrage", "source": "monster.boss", "target": "",
			"x": 2.0, "z": 3.0},
		{"seq": 2, "tick": 1, "kind": "duel", "source": "1", "target": "2",
			"x": 1.0, "z": 2.0, "reason": "requested"},
	]
	if not bool(link.call("_accept_snapshot", baseline, 0)):
		_fail("Phase 7 snapshot with duel/enrage/duel event was rejected")
	else:
		if String(link.combat_players["1"].get("duel", "")) != "2":
			_fail("self duel opponent was not parsed")
		if link.events.size() != 2 or String(link.events[0]["kind"]) != "enrage" \
				or String(link.events[1]["kind"]) != "duel" or String(link.events[1]["reason"]) != "requested":
			_fail("Phase 7 event kinds/fields were not parsed: %s" % [link.events])
	link.free()
	var reject_link = _new_link()
	reject_link.call("_accept_snapshot", _snapshot(1), 0)
	var bad_duel := _snapshot(2)
	bad_duel["combat"]["players"][0]["duel"] = 7
	if bool(reject_link.call("_accept_snapshot", bad_duel, 0)) or reject_link.server_tick != 1:
		_fail("malformed duel snapshot was accepted or mutated state")
	var long_duel := _snapshot(2)
	long_duel["combat"]["players"][0]["duel"] = "p".repeat(65)
	if bool(reject_link.call("_accept_snapshot", long_duel, 0)) or reject_link.server_tick != 1:
		_fail("overlong duel opponent was accepted")
	reject_link.free()
	var action_link = _new_link()
	action_link.call("_set_state", WorldConnection.State.ONLINE)
	if not bool(action_link.request_portal("portal.test")):
		_fail("online portal request was rejected locally")
	if bool(action_link.request_portal("")) or bool(action_link.request_portal("p".repeat(65))):
		_fail("invalid portal id was accepted locally")
	if not bool(action_link.request_duel("")) or not bool(action_link.request_duel("2")):
		_fail("online duel request (including forfeit) was rejected locally")
	if bool(action_link.request_duel("p".repeat(65))):
		_fail("overlong duel target was accepted locally")
	action_link.free()
	# A transfer notice drops the ticket connection and asks the account flow
	# for a fresh ticket so the server can route the character to the new map.
	var transfer_link = _new_link()
	transfer_link.ticket_mode = true
	transfer_link.call("_set_state", WorldConnection.State.ONLINE)
	var requested := [0]
	transfer_link.ticket_required.connect(func() -> void: requested[0] += 1)
	transfer_link.call("_handle_message", {
		"type": "transfer", "map_id": "map.crown_sanctum", "portal": "portal.ashroad_sanctum",
	}, 100)
	if requested[0] != 1 or transfer_link.state != WorldConnection.State.WAITING_TICKET:
		_fail("transfer notice did not request a fresh ticket")
	if not bool(transfer_link.transfer_pending) or transfer_link.transfer_map_id != "map.crown_sanctum":
		_fail("transfer state was not recorded")
	if not bool(transfer_link.get("_ticket_waiting")):
		_fail("transfer did not mark ticket request in flight")
	transfer_link.free()
	var bad_transfer = _new_link()
	bad_transfer.ticket_mode = true
	bad_transfer.call("_set_state", WorldConnection.State.ONLINE)
	bad_transfer.call("_handle_message", {"type": "transfer", "map_id": "", "portal": "p"}, 100)
	if bad_transfer.state != WorldConnection.State.REJECTED or bad_transfer.rejection_code != "invalid_transfer":
		_fail("malformed transfer notice was not rejected")
	bad_transfer.free()


func _character_snapshot(tick: int) -> Dictionary:
	var packet := _snapshot(tick)
	packet["combat"]["events"] = [
		{"seq": 1, "tick": 1, "kind": "loot", "source": "monster.1", "target": "1",
			"x": 1.0, "z": 2.0, "item": "item.lost_moonspine", "drop": "drop.1"},
		{"seq": 2, "tick": 1, "kind": "buff", "source": "1", "target": "1",
			"x": 1.0, "z": 2.0, "buff": "buff.iron_vow", "duration_ticks": 200},
		{"seq": 3, "tick": 1, "kind": "skill_learn", "source": "1", "x": 1.0, "z": 2.0,
			"skill": "skill.flame_wheel", "level": 2, "points": 1, "gold": 30, "reason": "learned"},
		{"seq": 4, "tick": 1, "kind": "skill_upgrade", "source": "1", "x": 1.0, "z": 2.0,
			"skill": "skill.iron_vow", "level": 2, "points": 0, "gold": 30},
		{"seq": 5, "tick": 1, "kind": "skill_assign", "source": "1", "x": 1.0, "z": 2.0,
			"skill": "skill.iron_vow", "slot": "1", "reason": "assigned"},
		{"seq": 6, "tick": 1, "kind": "title", "source": "1", "x": 1.0, "z": 2.0,
			"title": "title.night_watch", "reason": "selected"},
		{"seq": 7, "tick": 1, "kind": "talent", "source": "1", "x": 1.0, "z": 2.0,
			"talent": "talent.keen_edge", "rank": 1, "points": 2, "reason": "learned"},
		{"seq": 8, "tick": 1, "kind": "fashion", "source": "1", "x": 1.0, "z": 2.0,
			"slot": "armor", "item": "item.ashhide_vest", "reason": "applied"},
		{"seq": 9, "tick": 1, "kind": "fashion_show", "source": "1", "x": 1.0, "z": 2.0,
			"enabled": true, "reason": "shown"},
		{"seq": 10, "tick": 1, "kind": "guild", "source": "1", "x": 1.0, "z": 2.0,
			"guild": "guild.nightwatch", "reason": "joined"},
		{"seq": 11, "tick": 1, "kind": "pk", "source": "1", "x": 1.0, "z": 2.0,
			"mode": "free", "pk_value": 10, "reason": "free"},
		{"seq": 12, "tick": 1, "kind": "artifact", "source": "1", "x": 1.0, "z": 2.0,
			"artifact": "artifact.moon_heart", "reason": "equipped"},
		{"seq": 13, "tick": 1, "kind": "hit", "source": "1", "target": "monster.1",
			"x": 1.0, "z": 2.0, "amount": 10, "crit": true},
		{"seq": 14, "tick": 1, "kind": "heal", "source": "1", "target": "1",
			"x": 1.0, "z": 2.0, "amount": 10},
		{"seq": 15, "tick": 1, "kind": "moonlight", "source": "1",
			"x": 1.0, "z": 2.0, "amount": 100, "reason": "burst"},
		{"seq": 16, "tick": 1, "kind": "break", "source": "1", "target": "monster.1",
			"x": 1.0, "z": 2.0, "reason": "broken", "duration_ticks": 50},
	]
	var player: Dictionary = packet["combat"]["players"][0]
	player["mp"] = 55
	player["max_mp"] = 70
	player["skill_cds"] = {"skill.flame_wheel": 40}
	player["buffs"] = [{"id": "buff.iron_vow", "remaining_ticks": 200}]
	player["artifact_cd"] = 30
	player["moonlight"] = 60
	player["moonlight_max"] = 100
	player["poise"] = 20
	player["poise_max"] = 100
	var growth: Dictionary = player["growth"]
	growth["max_mp"] = 70
	growth["bag"] = [
		{"id": "starter", "item": "item.moss_iron_spear"},
		{"id": "ring.1", "item": "item.moonoath_ring",
			"affixes": [{"id": "affix.precise", "stat": "crit_rate", "value": 2}], "perfect": false},
	]
	growth["equipment"] = {"weapon": "starter"}
	growth["appearance"] = {"weapon": "item.moss_iron_spear"}
	growth["stats"] = {"attack": 60, "defense": 4, "max_hp": 120, "max_mp": 70,
		"crit_damage": 150, "damage_reduction": 4, "mana_regen": 2}
	growth["breakdown"] = {"attack": {"base": 60}, "max_hp": {"base": 120},
		"max_mp": {"base": 60}, "defense": {"equip": 4}}
	growth["skills"] = {"skill.flame_wheel": 2}
	growth["skill_points"] = 1
	growth["quickbar"] = ["skill.flame_wheel", "skill.iron_vow", "", ""]
	growth["titles"] = ["title.night_watch"]
	growth["title"] = "title.night_watch"
	growth["talents"] = {"talent.keen_edge": 1}
	growth["talent_points"] = 0
	growth["talent_points_total"] = 1
	growth["fashion"] = {"armor": "item.ashhide_vest"}
	growth["fashion_show"] = true
	growth["guild"] = "guild.nightwatch"
	growth["pk_mode"] = "free"
	growth["pk_value"] = 10
	growth["artifact"] = "artifact.moon_heart"
	growth["body"] = "female"
	return packet


func _check_character_protocol() -> void:
	var link = _new_link()
	if not bool(link.call("_accept_snapshot", _character_snapshot(1), 0)):
		_fail("valid character snapshot was rejected")
		link.free()
		return
	var self_state: Dictionary = link.combat_players["1"]
	if int(self_state.get("mp", -1)) != 55 or int(self_state.get("max_mp", -1)) != 70:
		_fail("character mp/max_mp were not parsed: " + str(self_state))
	if int((self_state.get("skill_cds", {}) as Dictionary).get("skill.flame_wheel", 0)) != 40:
		_fail("character skill_cds were not parsed")
	if (self_state.get("buffs", []) as Array).size() != 1 \
			or String(((self_state["buffs"] as Array)[0] as Dictionary).get("id", "")) != "buff.iron_vow":
		_fail("character buffs were not parsed")
	if int(self_state.get("artifact_cd", -1)) != 30:
		_fail("character artifact_cd was not parsed")
	if int(self_state.get("moonlight", -1)) != 60 or int(self_state.get("moonlight_max", -1)) != 100 \
			or int(self_state.get("poise", -1)) != 20 or int(self_state.get("poise_max", -1)) != 100:
		_fail("character moonlight/poise fields were not parsed: " + str(self_state))
	var growth: Dictionary = self_state.get("growth", {})
	if (growth.get("skills", {}) as Dictionary) != {"skill.flame_wheel": 2} \
			or int(growth.get("skill_points", -1)) != 1 \
			or (growth.get("quickbar", []) as Array) != ["skill.flame_wheel", "skill.iron_vow", "", ""]:
		_fail("character skill progress was not parsed: " + str(growth))
	if (growth.get("titles", []) as Array) != ["title.night_watch"] \
			or String(growth.get("title", "")) != "title.night_watch":
		_fail("character titles were not parsed")
	if (growth.get("talents", {}) as Dictionary) != {"talent.keen_edge": 1} \
			or int(growth.get("talent_points", -1)) != 0 or int(growth.get("talent_points_total", -1)) != 1:
		_fail("character talents were not parsed")
	if (growth.get("fashion", {}) as Dictionary) != {"armor": "item.ashhide_vest"} \
			or not bool(growth.get("fashion_show", false)) \
			or (growth.get("appearance", {}) as Dictionary) != {"weapon": "item.moss_iron_spear"}:
		_fail("character fashion/appearance was not parsed: " + str(growth))
	if String(growth.get("guild", "")) != "guild.nightwatch" \
			or String(growth.get("pk_mode", "")) != "free" or int(growth.get("pk_value", -1)) != 10 \
			or String(growth.get("artifact", "")) != "artifact.moon_heart":
		_fail("character guild/PK/artifact were not parsed")
	if String(growth.get("body", "")) != "female":
		_fail("character body was not parsed: " + str(growth))
	if int((growth.get("stats", {}) as Dictionary).get("max_mp", 0)) != 70 \
			or int((growth.get("breakdown", {}) as Dictionary).get("attack", {}).get("base", 0)) != 60:
		_fail("character stats/breakdown were not parsed")
	var parsed_bag: Array = growth.get("bag", [])
	if parsed_bag.size() != 2 \
			or String(((parsed_bag[1] as Dictionary).get("affixes", []) as Array)[0].get("stat", "")) != "crit_rate":
		_fail("new affix stat was not parsed: " + str(parsed_bag))
	var events: Array = link.events
	if events.size() != 16:
		_fail("character events count mismatch: %d" % events.size())
	if String((events[14] as Dictionary).get("kind", "")) != "moonlight" \
			or int((events[14] as Dictionary).get("amount", 0)) != 100 \
			or String((events[15] as Dictionary).get("kind", "")) != "break" \
			or int((events[15] as Dictionary).get("duration_ticks", 0)) != 50:
		_fail("moonlight/break events were not parsed: " + str(events))
	if String((events[1] as Dictionary).get("buff", "")) != "buff.iron_vow" \
			or not bool((events[8] as Dictionary).get("enabled", false)) \
			or String((events[10] as Dictionary).get("mode", "")) != "free" \
			or int((events[10] as Dictionary).get("pk_value", 0)) != 10 \
			or not bool((events[12] as Dictionary).get("crit", false)):
		_fail("character event fields were not parsed: " + str(events))
	link.free()
	var bad_cases: Array[Dictionary] = []
	var add_case := func(label: String, mutate: Callable) -> void:
		var packet := _character_snapshot(2)
		mutate.call(packet)
		bad_cases.append({"label": label, "packet": packet})
	add_case.call("mp exceeds max_mp", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["mp"] = 71)
	add_case.call("max_mp string", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["max_mp"] = "70")
	add_case.call("mp without max_mp", func(p: Dictionary) -> void:
		p["combat"]["players"][0].erase("max_mp"))
	add_case.call("skill_cds not dictionary", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["skill_cds"] = [])
	add_case.call("skill_cd not numeric", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["skill_cds"] = {"skill.flame_wheel": "40"})
	add_case.call("skill_cd negative", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["skill_cds"] = {"skill.flame_wheel": -1})
	add_case.call("too many skill cds", func(p: Dictionary) -> void:
		var cds := {}
		for index in 17:
			cds["skill.%d" % index] = 1
		p["combat"]["players"][0]["skill_cds"] = cds)
	add_case.call("buff remaining zero", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["buffs"] = [{"id": "buff.iron_vow", "remaining_ticks": 0}])
	add_case.call("buff id overlong", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["buffs"] = [{"id": "b".repeat(71), "remaining_ticks": 5}])
	add_case.call("buffs not array", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["buffs"] = {})
	add_case.call("stats unknown key", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["stats"]["luck"] = 3)
	add_case.call("stats non-integer", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["stats"]["attack"] = "60")
	add_case.call("breakdown unknown source", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["breakdown"]["attack"] = {"hack": 5})
	add_case.call("breakdown unknown stat", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["breakdown"]["luck"] = {"base": 5})
	add_case.call("breakdown meta stat", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["breakdown"]["xp_bonus"] = {"talent": 3})
	add_case.call("appearance invalid slot", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["appearance"] = {"tail": "item.x"})
	add_case.call("appearance empty value", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["appearance"] = {"weapon": ""})
	add_case.call("skill level zero", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["skills"] = {"skill.flame_wheel": 0})
	add_case.call("quickbar non-string", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["quickbar"] = [1, "", "", ""])
	add_case.call("quickbar overlong entry", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["quickbar"] = ["s".repeat(65), "", "", ""])
	add_case.call("titles non-string", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["titles"] = [5])
	add_case.call("talent rank zero", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["talents"] = {"talent.keen_edge": 0})
	add_case.call("fashion invalid slot", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["fashion"] = {"tail": "item.x"})
	add_case.call("fashion_show non-bool", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["fashion_show"] = "yes")
	add_case.call("pk_mode invalid", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["pk_mode"] = "duel")
	add_case.call("pk_value negative", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["pk_value"] = -1)
	add_case.call("artifact non-string", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["artifact"] = 7)
	add_case.call("skill_points negative", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["skill_points"] = -1)
	add_case.call("talent_points negative", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["talent_points"] = -1)
	add_case.call("growth max_mp zero", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["max_mp"] = 0)
	add_case.call("event buff non-string", func(p: Dictionary) -> void:
		p["combat"]["events"][1]["buff"] = 5)
	add_case.call("event duration negative", func(p: Dictionary) -> void:
		p["combat"]["events"][1]["duration_ticks"] = -1)
	add_case.call("event title non-string", func(p: Dictionary) -> void:
		p["combat"]["events"][5]["title"] = 5)
	add_case.call("event talent rank too high", func(p: Dictionary) -> void:
		p["combat"]["events"][6]["rank"] = 101)
	add_case.call("event enabled non-bool", func(p: Dictionary) -> void:
		p["combat"]["events"][8]["enabled"] = "true")
	add_case.call("event pk_value negative", func(p: Dictionary) -> void:
		p["combat"]["events"][10]["pk_value"] = -2)
	add_case.call("event mode overlong", func(p: Dictionary) -> void:
		p["combat"]["events"][10]["mode"] = "m".repeat(17))
	add_case.call("event crit non-bool", func(p: Dictionary) -> void:
		p["combat"]["events"][12]["crit"] = "yes")
	add_case.call("event guild overlong", func(p: Dictionary) -> void:
		p["combat"]["events"][9]["guild"] = "g".repeat(65))
	var reject_link = _new_link()
	reject_link.call("_accept_snapshot", _character_snapshot(1), 0)
	for entry in bad_cases:
		if bool(reject_link.call("_accept_snapshot", entry["packet"], 0)):
			_fail("malformed character snapshot accepted: " + String(entry["label"]))
		elif reject_link.server_tick != 1 or int((reject_link.combat_players["1"] as Dictionary).get("mp", 0)) != 55:
			_fail("malformed character snapshot mutated state: " + String(entry["label"]))
	reject_link.free()
	# Local character action queue validation.
	var action_link = _new_link()
	action_link.call("_set_state", WorldConnection.State.ONLINE)
	if not bool(action_link.request_learn_skill("skill.iron_vow")):
		_fail("valid learn_skill request was rejected locally")
	if bool(action_link.request_learn_skill("")) or bool(action_link.request_learn_skill("s".repeat(65))):
		_fail("invalid learn_skill request was accepted locally")
	if not bool(action_link.request_assign_skill("1", "skill.iron_vow")):
		_fail("valid assign_skill request was rejected locally")
	if bool(action_link.request_assign_skill("", "skill.iron_vow")) \
			or bool(action_link.request_assign_skill("1", "s".repeat(65))):
		_fail("invalid assign_skill request was accepted locally")
	if not bool(action_link.request_fashion("armor", "")) or not bool(action_link.request_guild("")):
		_fail("valid clear fashion/guild requests were rejected locally")
	if bool(action_link.request_fashion("", "item.ashhide_vest")) \
			or bool(action_link.request_guild("g".repeat(65))) \
			or bool(action_link.request_artifact("a".repeat(65))):
		_fail("invalid character action request was accepted locally")
	action_link.free()

func _warrior_snapshot(tick: int) -> Dictionary:
	var packet := _character_snapshot(tick)
	packet["combat"]["events"] = [
		{"seq": 1, "tick": 1, "kind": "skill_toggle", "source": "1", "x": 1.0, "z": 2.0,
			"skill": "skill.battle_trance", "enabled": true, "reason": "on"},
		{"seq": 2, "tick": 1, "kind": "skill_proc", "source": "1", "target": "monster.1",
			"x": 1.0, "z": 2.0, "amount": 21, "crit": false,
			"skill": "skill.slaughter_sword", "reason": "proc"},
		{"seq": 3, "tick": 1, "kind": "stun", "source": "1", "target": "monster.1",
			"x": 1.0, "z": 2.0, "skill": "skill.wild_charge", "duration_ticks": 20},
	]
	packet["combat"]["players"][0]["growth"]["toggles"] = {"skill.battle_trance": true}
	return packet


func _check_warrior_protocol() -> void:
	var link = _new_link()
	if not bool(link.call("_accept_snapshot", _warrior_snapshot(1), 0)):
		_fail("valid warrior snapshot was rejected")
		link.free()
		return
	var growth: Dictionary = link.combat_players["1"]["growth"]
	if (growth.get("toggles", {}) as Dictionary) != {"skill.battle_trance": true}:
		_fail("warrior toggles were not parsed: " + str(growth.get("toggles")))
	var events: Array = link.events
	if events.size() != 3:
		_fail("warrior events count mismatch: %d" % events.size())
	elif String((events[0] as Dictionary).get("kind", "")) != "skill_toggle" \
			or not bool((events[0] as Dictionary).get("enabled", false)) \
			or String((events[0] as Dictionary).get("skill", "")) != "skill.battle_trance" \
			or String((events[1] as Dictionary).get("kind", "")) != "skill_proc" \
			or int((events[1] as Dictionary).get("amount", 0)) != 21 \
			or String((events[1] as Dictionary).get("reason", "")) != "proc" \
			or String((events[2] as Dictionary).get("kind", "")) != "stun" \
			or int((events[2] as Dictionary).get("duration_ticks", 0)) != 20:
		_fail("warrior event fields were not parsed: " + str(events))
	link.free()
	var bad_cases: Array[Dictionary] = []
	var add_case := func(label: String, mutate: Callable) -> void:
		var packet := _warrior_snapshot(2)
		mutate.call(packet)
		bad_cases.append({"label": label, "packet": packet})
	add_case.call("toggles not dictionary", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["toggles"] = [])
	add_case.call("toggle value non-bool", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["toggles"] = {"skill.battle_trance": "on"})
	add_case.call("toggle key non-string", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["toggles"] = {1: true})
	add_case.call("toggle key empty", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["toggles"] = {"": true})
	add_case.call("toggle key overlong", func(p: Dictionary) -> void:
		p["combat"]["players"][0]["growth"]["toggles"] = {"t".repeat(65): true})
	add_case.call("too many toggles", func(p: Dictionary) -> void:
		var toggles := {}
		for index in 17:
			toggles["skill.toggle_%d" % index] = true
		p["combat"]["players"][0]["growth"]["toggles"] = toggles)
	var reject_link = _new_link()
	reject_link.call("_accept_snapshot", _warrior_snapshot(1), 0)
	for entry in bad_cases:
		if bool(reject_link.call("_accept_snapshot", entry["packet"], 0)):
			_fail("malformed warrior snapshot accepted: " + String(entry["label"]))
		elif reject_link.server_tick != 1:
			_fail("malformed warrior snapshot mutated state: " + String(entry["label"]))
	reject_link.free()


func _check_swing_window_protocol() -> void:
	# Additive swing_total / swing_impact drive the Attack Cycle under
	# attack-speed buffs; absent fields fall back to zero (client default).
	var link = _new_link()
	var plain := _snapshot(1)
	if not bool(link.call("_accept_snapshot", plain, 0)):
		_fail("baseline snapshot without swing fields rejected")
	else:
		var base: Dictionary = link.combat_players["1"]
		if int(base.get("swing_total", -1)) != 0 or int(base.get("swing_impact", -1)) != 0:
			_fail("absent swing fields should parse as 0: %s" % str(base))
	var with_window := _snapshot(2)
	with_window["combat"]["players"][0]["swing"] = 6
	with_window["combat"]["players"][0]["swing_total"] = 9
	with_window["combat"]["players"][0]["swing_impact"] = 4
	if not bool(link.call("_accept_snapshot", with_window, 0)):
		_fail("snapshot with valid swing window rejected")
	else:
		var player: Dictionary = link.combat_players["1"]
		if int(player.get("swing_total", 0)) != 9 or int(player.get("swing_impact", 0)) != 4:
			_fail("swing window fields were not parsed: %s" % str(player))
	link.free()
	for label in ["impact_eq_total", "impact_gt_total", "swing_gt_total", "zero_total", "huge_total"]:
		var bad_link = _new_link()
		var bad := _snapshot(1)
		var record: Dictionary = bad["combat"]["players"][0]
		record["swing"] = 6
		record["swing_total"] = 9
		record["swing_impact"] = 4
		match label:
			"impact_eq_total":
				record["swing_impact"] = 9
			"impact_gt_total":
				record["swing_impact"] = 11
			"swing_gt_total":
				record["swing"] = 10
			"zero_total":
				record["swing_total"] = 0
			"huge_total":
				record["swing_total"] = 999
		if bool(bad_link.call("_accept_snapshot", bad, 0)):
			_fail("malformed swing window accepted: " + label)
		bad_link.free()


func _check_consumable_protocol() -> void:
	var link = _new_link()
	var packet := _snapshot(1)
	packet["combat"]["players"][0]["growth"]["consumable_bar"] = [
		"item.health_potion", "item.return_scroll", "", "", "", "item.random_scroll",
	]
	(packet["combat"]["events"] as Array).append({
		"seq": 2, "tick": 1, "kind": "consumable_assign", "source": "1", "x": 1.0, "z": 2.0,
		"item": "item.return_scroll", "slot": "1", "reason": "assigned",
	})
	if not bool(link.call("_accept_snapshot", packet, 0)):
		_fail("valid consumable_bar snapshot was rejected")
		link.free()
		return
	var parsed: Array = link.combat_players["1"]["growth"].get("consumable_bar", [])
	if parsed != ["item.health_potion", "item.return_scroll", "", "", "", "item.random_scroll"]:
		_fail("consumable_bar was not parsed: %s" % [parsed])
	var assign_events := 0
	for event: Dictionary in link.events:
		if String(event.get("kind", "")) == "consumable_assign":
			assign_events += 1
			if String(event.get("slot", "")) != "1" or String(event.get("item", "")) != "item.return_scroll":
				_fail("consumable_assign event fields were lost: %s" % [event])
	if assign_events != 1:
		_fail("consumable_assign event was not accepted: %s" % [link.events])
	link.free()
	var bad_cases := [
		["short bar", ["item.health_potion"]],
		["duplicate bar", ["item.health_potion", "item.health_potion", "", "", "", ""]],
		["bad prefix", ["potion.health", "", "", "", "", ""]],
		["non-string", ["item.health_potion", 3, "", "", "", ""]],
	]
	for entry in bad_cases:
		var bad_link = _new_link()
		var bad_packet := _snapshot(1)
		bad_packet["combat"]["players"][0]["growth"]["consumable_bar"] = entry[1]
		if bool(bad_link.call("_accept_snapshot", bad_packet, 0)):
			_fail("malformed consumable_bar accepted: " + String(entry[0]))
		bad_link.free()


func _embermoon_hunt() -> Dictionary:
	var step := {
		"id": "item.redwake_belt", "name": "赤潮腰带", "rank": "base", "rank_label": "初铸",
		"slot": "belt", "slot_label": "腰带", "level_req": 18,
		"marks_need": 3, "marks_have": 1, "kills_left": 2, "gold": 120, "moon": 12, "chance": 0,
		"owned": false, "equipped": false, "locked": false, "unlocked": true,
		"can_exchange": false, "drop_eligible": false, "current": true,
	}
	return {
		"target": "item.redwake_belt", "auto": false,
		"name": "赤潮腰带", "set_id": "set.redwake", "set_name": "赤潮",
		"boss": "monster.mire_matriarch", "boss_name": "腐潮主母",
		"map": "map.drowned_mire_4", "location": "沉没祭坛", "source": "",
		"seal": "seal.redwake", "seal_name": "赤潮印记", "marks": 1, "need": 3, "kills_left": 2,
		"rank": "base", "rank_label": "初铸", "slot": "belt", "slot_label": "腰带", "level_req": 18,
		"unlocked": true, "complete": false, "can_exchange": false,
		"drop_eligible": false, "direct_drop": false,
		"next": "item.redwake_belt_t9", "next_name": "赤潮腰带·蚀刻",
		"prerequisite": "", "prerequisite_name": "", "chain": [step],
	}


func _embermoon_snapshot(tick: int) -> Dictionary:
	var packet := _snapshot(tick)
	var player: Dictionary = packet["combat"]["players"][0]
	player["crit_streak"] = 10
	player["crit_streak_max"] = 10
	player["retort_stacks"] = 10
	player["retort_stacks_max"] = 10
	player["tide_ticks"] = 400
	player["tide_ticks_max"] = 400
	player["tide_haste"] = 300
	player["vow_ward"] = 100000
	player["vow_ward_max"] = 100000
	player["growth"]["hunt"] = _embermoon_hunt()
	packet["combat"]["monsters"] = [
		{"id": "monster.boss_a", "template": "monster.forge_tyrant", "x": 2.0, "z": 2.0,
			"hp": 700, "max_hp": 1000, "state": "windup", "enraged": true},
		{"id": "monster.boss_b", "template": "monster.forge_tyrant", "x": 3.0, "z": 2.0,
			"hp": 1000, "max_hp": 1000, "state": "chase", "enraged": false},
		{"id": "monster.boss_c", "template": "monster.mire_matriarch", "x": 4.0, "z": 2.0,
			"hp": 1000, "max_hp": 1000, "state": "idle"},
	]
	packet["combat"]["events"] = [
		{"seq": 1, "tick": 1, "kind": "hunt_target", "source": "1",
			"target": "item.redwake_belt", "reason": "selected", "x": 1.0, "z": 2.0},
		{"seq": 2, "tick": 1, "kind": "ward", "source": "1",
			"target": "monster.boss_a", "amount": 37, "reason": "absorbed", "x": 1.0, "z": 2.0},
	]
	return packet


func _check_embermoon_protocol() -> void:
	var link = _new_link()
	if not bool(link.call("_accept_snapshot", _embermoon_snapshot(1), 0)):
		_fail("valid embermoon hunt snapshot was rejected")
		link.free()
		return
	var growth: Dictionary = link.combat_players["1"]["growth"]
	var hunt: Dictionary = growth.get("hunt", {})
	if String(hunt.get("target", "")) != "item.redwake_belt" \
			or bool(hunt.get("auto", true)) or int(hunt.get("marks", 0)) != 1 \
			or int(hunt.get("need", 0)) != 3 or int(hunt.get("kills_left", 0)) != 2 \
			or String(hunt.get("next", "")) != "item.redwake_belt_t9" \
			or (hunt.get("chain", []) as Array).size() != 1:
		_fail("growth.hunt fields were not parsed: %s" % str(hunt))
	elif String((hunt["chain"][0] as Dictionary).get("id", "")) != "item.redwake_belt" \
			or not bool((hunt["chain"][0] as Dictionary).get("current", false)):
		_fail("growth.hunt chain was not parsed: %s" % str(hunt.get("chain", [])))
	var player: Dictionary = link.combat_players["1"]
	if int(player.get("crit_streak", 0)) != 10 or int(player.get("retort_stacks", 0)) != 10 \
			or int(player.get("tide_ticks", 0)) != 400 or int(player.get("tide_haste", 0)) != 300 \
			or int(player.get("vow_ward", 0)) != 100000:
		_fail("school transient boundary values were not preserved: %s" % str(player))
	if not bool((link.monsters["monster.boss_a"] as Dictionary).get("enraged", false)) \
			or bool((link.monsters["monster.boss_b"] as Dictionary).get("enraged", true)) \
			or bool((link.monsters["monster.boss_c"] as Dictionary).get("enraged", true)):
		_fail("monster enraged flags were not parsed with false default: %s" % str(link.monsters))
	if link.events.size() != 2 \
			or String((link.events[0] as Dictionary).get("kind", "")) != "hunt_target" \
			or String((link.events[0] as Dictionary).get("target", "")) != "item.redwake_belt" \
			or String((link.events[0] as Dictionary).get("reason", "")) != "selected" \
			or String((link.events[1] as Dictionary).get("kind", "")) != "ward" \
			or int((link.events[1] as Dictionary).get("amount", 0)) != 37 \
			or String((link.events[1] as Dictionary).get("reason", "")) != "absorbed":
		_fail("hunt_target/ward events were not parsed: %s" % str(link.events))
	link.free()

	var hunt_bad_cases: Array[Dictionary] = []
	var add_hunt_case := func(label: String, mutate: Callable) -> void:
		var packet := _embermoon_snapshot(2)
		var value: Dictionary = packet["combat"]["players"][0]["growth"]["hunt"]
		mutate.call(value)
		hunt_bad_cases.append({"label": label, "packet": packet})
	add_hunt_case.call("missing target", func(h: Dictionary) -> void: h.erase("target"))
	add_hunt_case.call("missing name", func(h: Dictionary) -> void: h.erase("name"))
	add_hunt_case.call("invalid target identifier", func(h: Dictionary) -> void: h["target"] = "bad target")
	add_hunt_case.call("invalid next identifier", func(h: Dictionary) -> void: h["next"] = "bad next")
	add_hunt_case.call("invalid prerequisite identifier", func(h: Dictionary) -> void: h["prerequisite"] = "bad pre")
	add_hunt_case.call("empty chain", func(h: Dictionary) -> void: h["chain"] = [])
	add_hunt_case.call("duplicate chain node", func(h: Dictionary) -> void:
		var chain: Array = h["chain"]
		chain.append((chain[0] as Dictionary).duplicate(true)))
	add_hunt_case.call("overlong chain", func(h: Dictionary) -> void:
		var template: Dictionary = (h["chain"] as Array)[0]
		var chain: Array = []
		for index in 9:
			var step: Dictionary = template.duplicate(true)
			step["id"] = "item.chain_%d" % index
			step["current"] = index == 0
			chain.append(step)
		h["chain"] = chain)
	add_hunt_case.call("negative marks", func(h: Dictionary) -> void: h["marks"] = -1)
	add_hunt_case.call("zero need", func(h: Dictionary) -> void: h["need"] = 0)
	add_hunt_case.call("zero level requirement", func(h: Dictionary) -> void: h["level_req"] = 0)
	add_hunt_case.call("non-bool auto", func(h: Dictionary) -> void: h["auto"] = "false")
	add_hunt_case.call("non-bool direct_drop", func(h: Dictionary) -> void: h["direct_drop"] = 0)
	var reject_link = _new_link()
	if not bool(reject_link.call("_accept_snapshot", _embermoon_snapshot(1), 0)):
		_fail("baseline embermoon snapshot rejected before care cases")
		reject_link.free()
		return
	for entry in hunt_bad_cases:
		if bool(reject_link.call("_accept_snapshot", entry["packet"], 0)):
			_fail("malformed growth.hunt snapshot accepted: " + String(entry["label"]))
		elif reject_link.server_tick != 1 \
				or String((reject_link.combat_players["1"]["growth"]["hunt"] as Dictionary).get("target", "")) != "item.redwake_belt":
			_fail("malformed growth.hunt snapshot mutated state: " + String(entry["label"]))

	var transient_bad_cases: Array[Dictionary] = []
	for spec in [
		["crit_streak", "crit_streak_max", 10],
		["retort_stacks", "retort_stacks_max", 10],
		["tide_ticks", "tide_ticks_max", 400],
		["vow_ward", "vow_ward_max", 100000],
	]:
		var key := String(spec[0])
		var max_key := String(spec[1])
		var limit := int(spec[2])
		for kind in ["negative", "over maximum", "string", "current above maximum"]:
			var packet := _embermoon_snapshot(2)
			var record: Dictionary = packet["combat"]["players"][0]
			match kind:
				"negative":
					record[key] = -1
				"over maximum":
					record[key] = limit + 1
				"string":
					record[key] = "1"
				"current above maximum":
					record[key] = 5
					record[max_key] = 4
			transient_bad_cases.append({"label": "%s %s" % [key, kind], "packet": packet})
	for kind in ["negative", "over maximum", "string"]:
		var packet := _embermoon_snapshot(2)
		var record: Dictionary = packet["combat"]["players"][0]
		match kind:
			"negative":
				record["tide_haste"] = -1
			"over maximum":
				record["tide_haste"] = 301
			"string":
				record["tide_haste"] = "60"
		transient_bad_cases.append({"label": "tide_haste " + kind, "packet": packet})
	for entry in transient_bad_cases:
		if bool(reject_link.call("_accept_snapshot", entry["packet"], 0)):
			_fail("malformed school transient accepted: " + String(entry["label"]))
		elif reject_link.server_tick != 1 \
				or int((reject_link.combat_players["1"] as Dictionary).get("crit_streak", -1)) != 10:
			_fail("malformed school transient mutated state: " + String(entry["label"]))

	for bad_value in ["true", 1, null]:
		var packet := _embermoon_snapshot(2)
		packet["combat"]["monsters"][0]["enraged"] = bad_value
		if bool(reject_link.call("_accept_snapshot", packet, 0)):
			_fail("non-boolean monster enraged accepted: %s" % str(bad_value))
		elif reject_link.server_tick != 1:
			_fail("non-boolean monster enraged mutated state: %s" % str(bad_value))
	reject_link.free()

	var action_link = _new_link()
	action_link.call("_set_state", WorldConnection.State.ONLINE)
	if not bool(action_link.request_hunt_target("item.redwake_belt_t9")):
		_fail("valid hunt_target request was rejected locally")
	if not bool(action_link.request_hunt_target("")):
		_fail("empty hunt_target request (restore auto) was rejected locally")
	if bool(action_link.request_hunt_target("bad target")) \
			or bool(action_link.request_hunt_target("h".repeat(65))):
		_fail("invalid hunt_target request was accepted locally")
	action_link.free()
