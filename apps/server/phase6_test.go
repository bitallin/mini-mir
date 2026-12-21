package main

import (
	"encoding/json"
	"math"
	"math/rand"
	"strings"
	"testing"
	"time"
)

func testFlameWheelRules() skillRules {
	return skillRules{
		RangeM: 2.4, HalfAngleDeg: 75, CastTicks: 22, ImpactTicks: 6,
		CooldownTicks: 100, DamagePercent: 150,
	}
}

func phase6Layout(spawns []spawnDef) mapLayout {
	layout := testCombatLayout(spawns)
	layout.Combat.Skills = map[string]skillRules{"skill.flame_wheel": testFlameWheelRules()}
	return layout
}

func phase6QuestFixture() ([]npcRules, []questRules) {
	npcs := []npcRules{{
		ID: "npc.test", Map: "map.test", PositionXZ: [2]float64{0, 0}, FacingXZ: [2]float64{1, 0},
		InteractionRadiusM: 2.6, Quests: []string{"quest.test"},
	}}
	quests := []questRules{{
		ID: "quest.test", Map: "map.test", GiverNPC: "npc.test",
		Objectives: []questObjectiveRules{{Kind: "kill", Monster: "monster.dummy", Count: 1, Label: "击杀木桩"}},
		Reward:     questRewardRules{XP: 100},
	}}
	return npcs, quests
}

func newPhase6Harness(t *testing.T, layout mapLayout) *combatHarness {
	t.Helper()
	world := newInstance(layout)
	if world.growth != nil {
		world.growth.rng = rand.New(rand.NewSource(7))
	}
	return &combatHarness{t: t, world: world, now: time.Now()}
}

func findAutoReason(events []combatEvent, reason string) bool {
	for _, event := range events {
		if event.Kind == eventAuto && event.Reason == reason {
			return true
		}
	}
	return false
}

func TestSkillConeCooldownAndEventWire(t *testing.T) {
	layout := phase6Layout([]spawnDef{
		{ID: "actor.front", Monster: "monster.dummy", X: 8, Z: 0},
		{ID: "actor.side", Monster: "monster.dummy", X: 7.3, Z: 0.8},
		{ID: "actor.back", Monster: "monster.dummy", X: 5.0, Z: 0},
	})
	h := newPhase6Harness(t, layout)
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "skill", SkillID: "skill.flame_wheel"})
	h.step(2)
	state := h.snap(token)
	if len(state.Combat.Events) != 1 || state.Combat.Events[0].Kind != eventSkillSwing ||
		state.Combat.Events[0].Skill != "skill.flame_wheel" || state.Combat.Events[0].Amount != 90 {
		t.Fatalf("missing skill swing event: %+v", state.Combat.Events)
	}
	self := state.Combat.Players[0]
	if self.Skill != "skill.flame_wheel" || self.SkillCD <= 0 || self.Swing == 0 {
		t.Fatalf("skill cast state not exposed: %+v", self)
	}
	raw, err := json.Marshal(self)
	if err != nil || !strings.Contains(string(raw), `"skill":"skill.flame_wheel"`) ||
		!strings.Contains(string(raw), `"skill_cd"`) {
		t.Fatalf("skill wire fields missing: %s %v", raw, err)
	}
	var decoded combatPlayerState
	if err := json.Unmarshal(raw, &decoded); err != nil || decoded.Skill != "skill.flame_wheel" || decoded.SkillCD <= 0 {
		t.Fatalf("skill wire did not round trip: %+v %v", decoded, err)
	}
	// Immediate recast is denied by the running cooldown.
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "skill", SkillID: "skill.flame_wheel"})
	h.step(5) // impact arrives on the sixth tick after the cast starts
	state = h.snap(token)
	if ev, ok := findEvent(state.Combat.Events, eventDenied); !ok || ev.Reason != "cooldown" {
		t.Fatalf("cooldown denial missing: %+v", state.Combat.Events)
	}
	monsters := map[string]monsterState{}
	for _, monster := range state.Combat.Monsters {
		monsters[monster.ID] = monster
	}
	if monsters["actor.front"].HP != 60 || monsters["actor.side"].HP != 60 {
		t.Fatalf("cone did not hit both front targets: %+v", monsters)
	}
	if monsters["actor.back"].HP != 150 {
		t.Fatalf("cone hit a target behind the caster: %+v", monsters["actor.back"])
	}
	hits := 0
	for _, event := range state.Combat.Events {
		if event.Kind == eventHit && event.Amount == 90 {
			hits++
		}
	}
	if hits != 2 {
		t.Fatalf("expected two skill hits, got %d: %+v", hits, state.Combat.Events)
	}
	h.step(20)
	state = h.snap(token)
	self = state.Combat.Players[0]
	if self.Skill != "" || self.Swing != 0 || self.SkillCD <= 0 {
		t.Fatalf("skill swing did not finish cleanly: %+v", self)
	}
	// Unknown IDs are rejected without starting a swing.
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "skill", SkillID: "skill.unknown"})
	h.step(2)
	state = h.snap(token)
	if ev, ok := findEvent(state.Combat.Events, eventDenied); !ok || ev.Reason != "unknown_skill" {
		t.Fatalf("unknown skill denial missing: %+v", state.Combat.Events)
	}
}

func TestQuestAcceptKillTurnInRewardAndRestore(t *testing.T) {
	npcs, quests := phase6QuestFixture()
	layout := phase6Layout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Growth = testGrowthProfile()
	layout.NPCs, layout.Quests = npcs, quests
	if err := validateQuestContent(layout, npcs, quests); err != nil {
		t.Fatal(err)
	}
	h := newPhase6Harness(t, layout)
	token, peer, joined := h.join()
	if joined.Baseline.Combat.Players[0].Quest == nil ||
		joined.Baseline.Combat.Players[0].Quest.Status != questStatusAvailable ||
		joined.Baseline.Combat.Players[0].Quest.ID != "quest.test" {
		t.Fatalf("baseline quest view missing: %+v", joined.Baseline.Combat.Players[0])
	}
	// Out-of-range and unknown NPC interactions are denied cleanly.
	h.place(token, 5, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "interact", NPCID: "npc.test"})
	h.step(2)
	state := h.snap(token)
	if ev, ok := findEvent(state.Combat.Events, eventDenied); !ok || ev.Reason != "too_far" {
		t.Fatalf("distant interaction was not denied: %+v", state.Combat.Events)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "interact", NPCID: "npc.missing"})
	h.step(2)
	state = h.snap(token)
	if ev, ok := findEvent(state.Combat.Events, eventDenied); !ok || ev.Reason != "unknown_npc" {
		t.Fatalf("unknown NPC denial missing: %+v", state.Combat.Events)
	}
	h.place(token, 0, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "interact", NPCID: "npc.test"})
	h.step(2)
	state = h.snap(token)
	if ev, ok := findEvent(state.Combat.Events, eventTalk); !ok || ev.Reason != "accepted" ||
		ev.Quest != "quest.test" || ev.Target != "npc.test" {
		t.Fatalf("accept talk event missing: %+v", state.Combat.Events)
	}
	self := state.Combat.Players[0]
	if self.Quest == nil || self.Quest.Status != questStatusActive || len(self.Quest.Progress) != 1 ||
		self.Quest.Progress[0] != 0 {
		t.Fatalf("active quest state mismatch: %+v", self.Quest)
	}
	// Talking again before the objective is complete keeps one active contract.
	h.world.applyAction(token, peer, actionInput{Seq: 4, Action: "interact", NPCID: "npc.test"})
	h.step(2)
	state = h.snap(token)
	if ev, ok := findEvent(state.Combat.Events, eventTalk); !ok || ev.Reason != "progress" {
		t.Fatalf("progress talk missing: %+v", state.Combat.Events)
	}
	// Kill the dummy outside the safe zone and verify objective progress.
	h.place(token, 6.4, 0)
	h.killDummy(token, peer, 10)
	state = h.snap(token)
	self = state.Combat.Players[0]
	if self.Quest == nil || self.Quest.Status != questStatusActive || self.Quest.Progress[0] != 1 {
		t.Fatalf("kill did not advance quest: %+v", self.Quest)
	}
	live := h.world.players[token]
	if live.questVersion == 0 {
		t.Fatal("quest mutation did not mark checkpoint dirty")
	}
	saved := h.world.quests.export(live)
	if saved == nil || saved.Quests["quest.test"].Status != questStatusActive {
		t.Fatalf("quest export mismatch: %+v", saved)
	}
	// Return to the giver and turn in: XP reward levels the character up.
	h.place(token, 0, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 20, Action: "interact", NPCID: "npc.test"})
	h.step(2)
	state = h.snap(token)
	if ev, ok := findEvent(state.Combat.Events, eventTalk); !ok || ev.Reason != "completed" ||
		ev.Amount != 100 || ev.Quest != "quest.test" {
		t.Fatalf("completion talk missing: %+v", state.Combat.Events)
	}
	if _, ok := findEvent(state.Combat.Events, eventLevelUp); !ok {
		t.Fatalf("quest reward did not emit level up: %+v", state.Combat.Events)
	}
	self = state.Combat.Players[0]
	if self.Quest == nil || self.Quest.Status != questStatusCompleted || self.Quest.Progress[0] != 1 {
		t.Fatalf("completed quest view mismatch: %+v", self.Quest)
	}
	if self.Growth == nil || self.Growth.Level != 2 || self.Growth.XP != 25 {
		t.Fatalf("quest reward growth mismatch: %+v", self.Growth)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 21, Action: "interact", NPCID: "npc.test"})
	h.step(2)
	state = h.snap(token)
	if ev, ok := findEvent(state.Combat.Events, eventTalk); !ok || ev.Reason != "done" {
		t.Fatalf("completed-repeat talk missing: %+v", state.Combat.Events)
	}
	if state.Combat.Players[0].Quest.Status != questStatusCompleted {
		t.Fatalf("repeat talk mutated completed quest: %+v", state.Combat.Players[0].Quest)
	}

	// Restore validates saved state and rejects corrupt records.
	restored := &player{}
	if err := h.world.quests.restore(restored, saved); err != nil {
		t.Fatalf("restore active quest: %v", err)
	}
	if view := h.world.quests.view(restored); view == nil || view.Status != questStatusActive || view.Progress[0] != 1 {
		t.Fatalf("restored quest view mismatch: %+v", view)
	}
	badStatus := &questProgressState{Quests: map[string]questRecord{
		"quest.test": {Status: "paused", Progress: []int{0}},
	}}
	if err := h.world.quests.restore(&player{}, badStatus); err == nil {
		t.Fatal("invalid quest status restored")
	}
	badProgress := &questProgressState{Quests: map[string]questRecord{
		"quest.test": {Status: questStatusCompleted, Progress: []int{0}},
	}}
	if err := h.world.quests.restore(&player{}, badProgress); err == nil {
		t.Fatal("incomplete completed quest restored")
	}
	unknown := &questProgressState{Quests: map[string]questRecord{
		"quest.other": {Status: questStatusActive, Progress: []int{0}},
	}}
	if err := h.world.quests.restore(&player{}, unknown); err == nil {
		t.Fatal("unknown quest restored")
	}
}

func TestQuestValidationRejectsBadContent(t *testing.T) {
	npcs, quests := phase6QuestFixture()
	layout := phase6Layout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.NPCs, layout.Quests = npcs, quests
	if err := validateQuestContent(layout, npcs, quests); err != nil {
		t.Fatal(err)
	}
	cases := []struct {
		name   string
		mutate func([]npcRules, []questRules) ([]npcRules, []questRules)
	}{
		{"npc unsafe", func(n []npcRules, q []questRules) ([]npcRules, []questRules) {
			n[0].PositionXZ = [2]float64{8, 0}
			return n, q
		}},
		{"npc blocked", func(n []npcRules, q []questRules) ([]npcRules, []questRules) {
			n[0].PositionXZ = [2]float64{0, 12}
			return n, q
		}},
		{"bad facing", func(n []npcRules, q []questRules) ([]npcRules, []questRules) {
			n[0].FacingXZ = [2]float64{0, 0}
			return n, q
		}},
		{"unknown giver", func(n []npcRules, q []questRules) ([]npcRules, []questRules) {
			q[0].GiverNPC = "npc.none"
			return n, q
		}},
		{"unknown monster", func(n []npcRules, q []questRules) ([]npcRules, []questRules) {
			q[0].Objectives[0].Monster = "monster.none"
			return n, q
		}},
		{"reward zero", func(n []npcRules, q []questRules) ([]npcRules, []questRules) {
			q[0].Reward.XP = 0
			return n, q
		}},
		{"quest not listed", func(n []npcRules, q []questRules) ([]npcRules, []questRules) {
			n[0].Quests = nil
			return n, q
		}},
		{"npc lists missing quest", func(n []npcRules, q []questRules) ([]npcRules, []questRules) {
			n[0].Quests = []string{"quest.missing"}
			return n, q
		}},
		{"duplicate quest", func(n []npcRules, q []questRules) ([]npcRules, []questRules) {
			n[0].Quests = []string{"quest.test", "quest.test"}
			return n, q
		}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			npcsCopy := append([]npcRules(nil), npcs...)
			questsCopy := append([]questRules(nil), quests...)
			n, q := tc.mutate(npcsCopy, questsCopy)
			if err := validateQuestContent(layout, n, q); err == nil {
				t.Fatalf("invalid quest content accepted: %s", tc.name)
			}
		})
	}
}

func TestAutoHuntFindsTargetsCastsPicksAndStops(t *testing.T) {
	layout := phase6Layout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Growth = testGrowthProfile()
	h := newPhase6Harness(t, layout)
	token, peer, _ := h.join()
	player := h.world.players[token]
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "auto", Enabled: true})
	if !player.autoHunt {
		t.Fatal("auto action did not enable auto hunt")
	}
	h.step(160)
	state := h.snap(token)
	events := state.Combat.Events
	for _, kind := range []string{eventAuto, eventSkillSwing, eventHit, eventDeath, eventLoot, eventPickup} {
		if _, ok := findEvent(events, kind); !ok {
			t.Fatalf("auto hunt did not emit %s: %+v", kind, eventKinds(events))
		}
	}
	ev, _ := findEvent(events, eventAuto)
	if ev.Reason != "enabled" || ev.Source != player.ID {
		t.Fatalf("unexpected auto event: %+v", ev)
	}
	self := state.Combat.Players[0]
	if !self.Auto || self.Growth == nil || len(self.Growth.Bag) != 2 {
		t.Fatalf("auto hunt did not keep hunting and pick the owned drop: %+v", self)
	}
	if len(h.world.growth.drops) != 0 {
		t.Fatalf("auto pickup left owned drops on the ground: %+v", h.world.growth.drops)
	}
	if math.Hypot(player.X-8, player.Z) > 4 {
		t.Fatalf("auto hunt did not approach the target: %.2f, %.2f", player.X, player.Z)
	}

	// A fresh manual move takes control back and emits the manual stop event.
	h.world.applyInput(token, peer, 1, 1, 0, h.now)
	if player.autoHunt {
		t.Fatal("manual movement did not stop auto hunt")
	}
	h.step(2)
	state = h.snap(token)
	if ev, ok := findEvent(state.Combat.Events, eventAuto); !ok || ev.Reason != "manual" {
		t.Fatalf("manual takeover event missing: %+v", state.Combat.Events)
	}
	// A manual attack also takes over, and stale release input cannot re-enable it.
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "auto", Enabled: true})
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "attack", Held: true})
	if player.autoHunt || !player.fighter.attackHeld {
		t.Fatalf("manual attack did not take over: auto=%v held=%v", player.autoHunt, player.fighter.attackHeld)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 4, Action: "attack", Held: false})
	h.step(2)
	state = h.snap(token)
	if !findAutoReason(state.Combat.Events, "manual") {
		t.Fatalf("manual attack takeover event missing: %+v", state.Combat.Events)
	}
	// Death stops automation with an explicit reason.
	h.world.applyAction(token, peer, actionInput{Seq: 5, Action: "auto", Enabled: true})
	h.world.combat.hurtPlayer(h.world, player, 999, "monster.test")
	if player.autoHunt {
		t.Fatal("death did not stop auto hunt")
	}
	h.step(2)
	state = h.snap(token)
	if !findAutoReason(state.Combat.Events, "dead") {
		t.Fatalf("death auto stop event missing: %+v", state.Combat.Events)
	}
	// Manual pickup/equip/discard and target selection are takeover actions too.
	for _, input := range []actionInput{
		{Action: "skill", SkillID: "skill.flame_wheel"},
		{Action: "pickup", DropID: "drop.1", RequestID: "req.1"},
		{Action: "equip", ItemID: "starter"},
		{Action: "discard", ItemID: "starter"},
		{Action: "target", Target: "actor.dummy"},
	} {
		if !manualTakeoverAction(input) {
			t.Fatalf("manual action did not count as takeover: %+v", input)
		}
	}
	if manualTakeoverAction(actionInput{Action: "attack", Held: false}) ||
		manualTakeoverAction(actionInput{Action: "target", Target: ""}) {
		t.Fatal("stale release or clear-target input should not count as takeover")
	}
}

func TestAutoHuntDisconnectAndReconnectReset(t *testing.T) {
	layout := phase6Layout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Growth = testGrowthProfile()
	h := newPhase6Harness(t, layout)
	token, peer, _ := h.join()
	player := h.world.players[token]
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "auto", Enabled: true})
	h.step(2)
	peer.cancel()
	h.step(2)
	if player.autoHunt || player.autoWantAttack || player.autoWantSkill != "" {
		t.Fatalf("disconnect did not clear auto state: %+v", player)
	}
	h.resume(token)
	state := h.snap(token)
	if len(state.Combat.Players) == 0 || state.Combat.Players[0].Auto {
		t.Fatalf("reconnected baseline reported auto on: %+v", state.Combat.Players)
	}
}

func TestAutomationPathfindsAroundBlockers(t *testing.T) {
	layout := phase6Layout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	world := newInstance(layout)
	nav := world.combat.nav
	if lineClear(nav, 0, 8, 0, 16) {
		t.Fatal("test blocker did not obstruct the straight line")
	}
	if !lineClear(nav, 0, 6, 0, 9) {
		t.Fatal("clear short line was rejected")
	}
	grid := buildNavGrid(world)
	if grid == nil {
		t.Fatal("navigation grid was not built")
	}
	var pathfinder pathfinder
	path := pathfinder.findPath(grid, nav, 0, 8, 0, 16)
	if len(path) < 2 {
		t.Fatalf("no detour path around blocker: %+v", path)
	}
	detour := false
	for _, point := range path {
		if !nav.canStand(point.x, point.z, nil) {
			t.Fatalf("path point is not walkable: %+v", point)
		}
		if math.Abs(point.x) > 0.5 {
			detour = true
		}
	}
	if !detour {
		t.Fatalf("path did not detour around the blocker: %+v", path)
	}
	last := path[len(path)-1]
	if math.Hypot(last.x-0, last.z-16) > 1e-6 {
		t.Fatalf("path does not end at the goal: %+v", last)
	}
}

func TestPhase6ActionValidation(t *testing.T) {
	boolPtr := func(v bool) *bool { return &v }
	strPtr := func(v string) *string { return &v }
	valid := []actionMessage{
		{Type: "action", ActionSeq: 1, Action: "auto", Enabled: boolPtr(true)},
		{Type: "action", ActionSeq: 2, Action: "auto", Enabled: boolPtr(false)},
		{Type: "action", ActionSeq: 3, Action: "skill", SkillID: strPtr("skill.flame_wheel")},
		{Type: "action", ActionSeq: 4, Action: "interact", NPCID: strPtr("npc.waywatcher")},
	}
	for _, message := range valid {
		if !validAction(message) {
			t.Fatalf("valid action rejected: %+v", message)
		}
	}
	invalid := []actionMessage{
		{Type: "action", ActionSeq: 0, Action: "auto", Enabled: boolPtr(true)},
		{Type: "action", ActionSeq: 1, Action: "auto"},
		{Type: "action", ActionSeq: 1, Action: "auto", Enabled: boolPtr(true), Target: strPtr("x")},
		{Type: "action", ActionSeq: 1, Action: "skill"},
		{Type: "action", ActionSeq: 1, Action: "skill", SkillID: strPtr("bad id")},
		{Type: "action", ActionSeq: 1, Action: "skill", SkillID: strPtr("skill.flame_wheel"), Held: boolPtr(true)},
		{Type: "action", ActionSeq: 1, Action: "interact"},
		{Type: "action", ActionSeq: 1, Action: "interact", NPCID: strPtr("npc.waywatcher"), Enabled: boolPtr(true)},
		{Type: "action", ActionSeq: 1, Action: "attack", Held: boolPtr(true), NPCID: strPtr("npc.waywatcher")},
		{Type: "action", ActionSeq: 1, Action: "pickup", DropID: strPtr("drop.1"), RequestID: strPtr("req.1"), SkillID: strPtr("skill.flame_wheel")},
	}
	for _, message := range invalid {
		if validAction(message) {
			t.Fatalf("invalid action accepted: %+v", message)
		}
	}
}
