package main

import (
	"context"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

func testPassiveRules() monsterRules {
	return monsterRules{
		DisplayName: "木桩",
		Stats: monsterStats{
			MaxHP: 150, AttackDamage: 1, MoveSpeedMps: 1, AggroRadiusM: 0.1, LeashRadiusM: 0.5,
			AttackRangeM: 0.5, AttackRadiusM: 0.5, AttackHalfAngleDeg: 30, BodyRadiusM: 0.5, StandoffRadiusM: 0.5,
		},
		Timings: monsterTimings{TelegraphTicks: 10, RecoverTicks: 10, RespawnTicks: 200},
	}
}

func testHoundRules() monsterRules {
	return monsterRules{
		DisplayName: "灰烬猎犬",
		Stats: monsterStats{
			MaxHP: 150, AttackDamage: 14, MoveSpeedMps: 2.25, AggroRadiusM: 4.2, LeashRadiusM: 6.5,
			AttackRangeM: 1.6, AttackRadiusM: 1.9, AttackHalfAngleDeg: 32, BodyRadiusM: 0.55, StandoffRadiusM: 1.2,
		},
		Timings: monsterTimings{TelegraphTicks: 12, RecoverTicks: 14, RespawnTicks: 200},
	}
}

func testCombatLayout(spawns []spawnDef) mapLayout {
	profile := &combatProfile{
		ID: "combat.test",
		Navigation: &navigation{
			CharacterRadiusM: 0.4,
			ReturnXZ:         [2]float64{0, 0},
			SafeZone:         [][2]float64{{-1.5, -1.5}, {1.5, -1.5}, {1.5, 1.5}, {-1.5, 1.5}},
			WalkableAreas:    []navArea{{Kind: "polygon", PointsXZ: [][2]float64{{-20, -20}, {20, -20}, {20, 20}, {-20, 20}}}},
			Blockers: []navBlocker{
				{Kind: "circle", CenterXZ: [2]float64{0, 12}, RadiusM: 1.2},
				{Kind: "box", CenterXZ: [2]float64{-10, -10}, SizeXZ: [2]float64{3, 2}},
			},
		},
		Player: playerRules{
			MaxHP: 120, AttackDamage: 60, AttackRangeM: 1.8, TargetSelectRangeM: 7.5,
			SwingTicks: 18, ImpactTicks: 4, RespawnTicks: 60,
		},
		Monsters: map[string]monsterRules{
			"monster.dummy": testPassiveRules(),
			"monster.hound": testHoundRules(),
		},
		Spawns: spawns,
	}
	if err := validateCombatProfile(profile); err != nil {
		panic(err)
	}
	return mapLayout{
		Bounds: [2]float64{40, 40}, InterestRadiusM: 20, Spawn: [2]float64{0, 0},
		MapID: "map.test", Combat: profile,
	}
}

type combatHarness struct {
	t       *testing.T
	world   *instance
	now     time.Time
	clients []*harnessClient
}

type harnessClient struct {
	token   string
	peer    *peer
	latest  snapshot
	pending []combatEvent
	combat  map[string]combatPlayerState
}

func (c *harnessClient) applyCombat(state snapshot) {
	if state.Combat == nil {
		return
	}
	if c.combat == nil {
		c.combat = map[string]combatPlayerState{}
	}
	for _, player := range state.Combat.Players {
		c.combat[player.ID] = player
	}
	visible := make(map[string]bool, len(state.Players))
	for _, point := range state.Players {
		visible[point.ID] = true
	}
	for id := range c.combat {
		if !visible[id] {
			delete(c.combat, id)
		}
	}
}

func newCombatHarness(t *testing.T, spawns []spawnDef) *combatHarness {
	t.Helper()
	return &combatHarness{t: t, world: newInstance(testCombatLayout(spawns)), now: time.Now()}
}

func (h *combatHarness) join() (string, *peer, welcome) {
	h.t.Helper()
	p := newTestPeer(h.t)
	joined, code := h.world.attachWithCreation(p, "", true, h.now)
	if code != "" {
		h.t.Fatal(code)
	}
	client := &harnessClient{token: joined.ResumeToken, peer: p, latest: joined.Baseline}
	client.applyCombat(joined.Baseline)
	h.clients = append(h.clients, client)
	return joined.ResumeToken, p, joined
}

func (h *combatHarness) resume(token string) *harnessClient {
	h.t.Helper()
	p := newTestPeer(h.t)
	joined, code := h.world.attachWithCreation(p, token, false, h.now)
	if code != "" {
		h.t.Fatal(code)
	}
	kept := h.clients[:0]
	for _, existing := range h.clients {
		if existing.token != token {
			kept = append(kept, existing)
		}
	}
	client := &harnessClient{token: token, peer: p, latest: joined.Baseline}
	client.applyCombat(joined.Baseline)
	h.clients = append(kept, client)
	return client
}

func (h *combatHarness) place(token string, x, z float64) {
	h.t.Helper()
	p := h.world.players[token]
	if p == nil {
		h.t.Fatal("missing player")
	}
	p.X, p.Z = x, z
}

// step advances the authoritative world and drains every connected client's
// newest outbox frame, matching the 10 Hz snapshot delivery seen over the wire.
func (h *combatHarness) step(n int) {
	h.t.Helper()
	for range n {
		h.now = h.now.Add(tickPeriod)
		h.world.step(h.now)
		for _, client := range h.clients {
		drain:
			for {
				select {
				case state := <-client.peer.state:
					client.latest = state
					client.applyCombat(state)
					if state.Combat != nil {
						client.pending = append(client.pending, state.Combat.Events...)
					}
				default:
					break drain
				}
			}
		}
	}
}

// snap returns the latest delivered snapshot with the events received since the
// previous snap call. Callers assert after an even number of ticks.
func (h *combatHarness) snap(token string) snapshot {
	h.t.Helper()
	for _, client := range h.clients {
		if client.token == token {
			state := client.latest
			if state.Combat != nil {
				combat := *state.Combat
				combat.Events = client.pending
				combat.Players = make([]combatPlayerState, 0, len(state.Players))
				for _, point := range state.Players {
					if player, ok := client.combat[point.ID]; ok {
						combat.Players = append(combat.Players, player)
					}
				}
				client.pending = nil
				state.Combat = &combat
			}
			return state
		}
	}
	h.t.Fatalf("missing client for %s", token)
	return snapshot{}
}

func (h *combatHarness) client(token string) *harnessClient {
	for _, client := range h.clients {
		if client.token == token {
			return client
		}
	}
	h.t.Fatalf("missing client for %s", token)
	return nil
}

func (h *combatHarness) tap(token string, p *peer, seq uint64) {
	h.t.Helper()
	h.world.applyAction(token, p, actionInput{Seq: seq, Action: "attack", Held: true})
	h.world.applyAction(token, p, actionInput{Seq: seq + 1, Action: "attack", Held: false})
}

func (h *combatHarness) press(token string, p *peer, seq uint64, held bool) {
	h.t.Helper()
	h.world.applyAction(token, p, actionInput{Seq: seq, Action: "attack", Held: held})
}

func (h *combatHarness) selectTarget(token string, p *peer, seq uint64, target string) {
	h.t.Helper()
	h.world.applyAction(token, p, actionInput{Seq: seq, Action: "target", Target: target})
}

func eventKinds(events []combatEvent) []string {
	kinds := make([]string, 0, len(events))
	for _, event := range events {
		kinds = append(kinds, event.Kind)
	}
	return kinds
}

func findEvent(events []combatEvent, kind string) (combatEvent, bool) {
	for _, event := range events {
		if event.Kind == kind {
			return event, true
		}
	}
	return combatEvent{}, false
}

func TestPlayerAttackLifecycleKillsAndRespawnsMonster(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, joined := h.join()
	if joined.Baseline.Combat == nil || len(joined.Baseline.Combat.Monsters) != 1 || joined.Baseline.Combat.Events != nil {
		t.Fatalf("baseline must carry combat state without replayed events: %+v", joined.Baseline.Combat)
	}
	h.place(token, 6.4, 0) // 1.6 m away, outside the camp safe zone
	h.tap(token, peer, 1)

	h.step(2) // tick 2: swing started on tick 1, impact is at tick 5
	state := h.snap(token)
	if state.Combat.Monsters[0].HP != 150 || state.Combat.Players[0].Swing != 17 {
		t.Fatalf("swing state before impact is wrong: %+v / %+v", state.Combat.Players[0], state.Combat.Monsters[0])
	}
	if events := state.Combat.Events; len(events) != 1 || events[0].Kind != eventSwing || events[0].Target != "actor.dummy" {
		t.Fatalf("expected one swing event: %+v", events)
	}
	h.tap(token, peer, 3) // acknowledged but does not start a second swing
	h.step(4)             // ticks 3..6: impact resolves on tick 5
	state = h.snap(token)
	player := state.Combat.Players[0]
	monster := state.Combat.Monsters[0]
	if state.AckActionSeq != 4 || player.Swing != 13 {
		t.Fatalf("unexpected ack or swing state: %+v ack=%d", player, state.AckActionSeq)
	}
	if monster.HP != 90 || monster.State != combatStateIdle {
		t.Fatalf("impact did not damage the passive target: %+v", monster)
	}
	hit, ok := findEvent(state.Combat.Events, eventHit)
	if !ok || hit.Amount != 60 || hit.Source != player.ID || hit.Target != "actor.dummy" ||
		math.Abs(hit.X-8) > 1e-9 || math.Abs(hit.Z) > 1e-9 {
		t.Fatalf("missing hit event: %+v", state.Combat.Events)
	}
	if len(state.Combat.Events) != 1 {
		t.Fatalf("mid-swing tap produced extra events: %+v", eventKinds(state.Combat.Events))
	}

	// Wait for the 0.9 s cycle, then land the second and third hits.
	h.step(14) // tick 20: swing has finished
	if player = h.snap(token).Combat.Players[0]; player.Swing != 0 {
		t.Fatalf("swing did not finish: %+v", player)
	}
	h.tap(token, peer, 5)
	h.step(6) // ticks 21..26: second hit on tick 25
	if monster = h.snap(token).Combat.Monsters[0]; monster.HP != 30 {
		t.Fatalf("second hit mismatch: %+v", monster)
	}
	h.step(14)
	h.tap(token, peer, 7)
	h.step(6) // ticks 41..46: kill on tick 45
	state = h.snap(token)
	monster = state.Combat.Monsters[0]
	if monster.HP != 0 || monster.State != combatStateDead || monster.Respawn <= 0 {
		t.Fatalf("third hit did not kill the monster: %+v", monster)
	}
	death, ok := findEvent(state.Combat.Events, eventDeath)
	if !ok || death.Source != "actor.dummy" || death.Target != player.ID {
		t.Fatalf("missing monster death event: %+v", state.Combat.Events)
	}
	// Dead monsters leave the viewer's interest set and respawn at home.
	h.place(token, 26, 26)
	h.step(8)
	if monsters := h.snap(token).Combat.Monsters; len(monsters) != 0 {
		t.Fatalf("distant dead monster leaked into the snapshot: %+v", monsters)
	}
	h.step(200)
	if monsters := h.snap(token).Combat.Monsters; len(monsters) != 0 {
		t.Fatalf("monster respawned outside interest range: %+v", monsters)
	}
	h.place(token, 6.4, 0)
	h.step(2)
	monster = h.snap(token).Combat.Monsters[0]
	if monster.HP != 150 || monster.State != combatStateIdle || monster.Respawn != 0 {
		t.Fatalf("monster did not respawn at full health: %+v", monster)
	}
}

func TestAttackOutOfRangeIsMissAndSafeZoneDenies(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	// Spawn is inside the safe zone: attack is denied without starting a swing.
	h.press(token, peer, 1, true)
	h.step(2)
	state := h.snap(token)
	if state.Combat.Players[0].Swing != 0 {
		t.Fatalf("safe zone started a swing: %+v", state.Combat.Players[0])
	}
	if _, ok := findEvent(state.Combat.Events, eventDenied); !ok {
		t.Fatalf("safe zone did not emit a denial: %+v", state.Combat.Events)
	}
	h.press(token, peer, 2, false)

	// Standing 1.85 m away starts a swing but misses at impact.
	h.place(token, 6.15, 0)
	h.tap(token, peer, 3)
	h.step(6) // ticks 3..8: miss resolves on tick 7
	state = h.snap(token)
	if state.Combat.Monsters[0].HP != 150 {
		t.Fatalf("out-of-range attack dealt damage: %+v", state.Combat.Monsters[0])
	}
	miss, ok := findEvent(state.Combat.Events, eventMiss)
	if !ok || miss.Source != state.Combat.Players[0].ID {
		t.Fatalf("missing miss event: %+v", state.Combat.Events)
	}
}

func TestHeldAttackRepeatsAndReleaseStops(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	h.press(token, peer, 1, true)
	h.step(32) // swings at ticks 1 and 19, hits at 5 and 23
	state := h.snap(token)
	swings := 0
	for _, event := range state.Combat.Events {
		if event.Kind == eventSwing {
			swings++
		}
	}
	if swings != 2 {
		t.Fatalf("held attack expected 2 swings in 32 ticks, got %d: %+v", swings, eventKinds(state.Combat.Events))
	}
	if state.Combat.Monsters[0].HP != 30 {
		t.Fatalf("two held swings should deal 120 damage, got %+v", state.Combat.Monsters[0])
	}
	h.press(token, peer, 2, false)
	h.step(10) // next swing window opens on tick 37; release must prevent it
	state = h.snap(token)
	if state.Combat.Players[0].Swing != 0 || len(state.Combat.Events) != 0 {
		t.Fatalf("released attack kept swinging: %+v %+v", state.Combat.Players[0], state.Combat.Events)
	}
	if state.Combat.Monsters[0].HP != 30 {
		t.Fatalf("release changed damage: %+v", state.Combat.Monsters[0])
	}
}

func TestManualTargetSelectionOverridesNearestAndClears(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{
		{ID: "actor.dummy_a", Monster: "monster.dummy", X: 8, Z: 0},
		{ID: "actor.dummy_b", Monster: "monster.dummy", X: 9.2, Z: 0},
	})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	h.selectTarget(token, peer, 1, "actor.dummy_b")
	h.step(2)
	state := h.snap(token)
	if state.AckActionSeq != 1 || state.Combat.Players[0].Target != "actor.dummy_b" {
		t.Fatalf("manual target was not selected: ack=%d %+v", state.AckActionSeq, state.Combat.Players[0])
	}
	// The selected target is 2.8 m away: the swing commits to it and misses
	// instead of falling back to the 1.6 m dummy.
	h.tap(token, peer, 2)
	h.step(6)
	state = h.snap(token)
	swing, ok := findEvent(state.Combat.Events, eventSwing)
	if !ok || swing.Target != "actor.dummy_b" {
		t.Fatalf("swing ignored the manual target: %+v", state.Combat.Events)
	}
	miss, ok := findEvent(state.Combat.Events, eventMiss)
	if !ok || miss.Target != "actor.dummy_b" {
		t.Fatalf("out-of-range manual target did not miss: %+v", state.Combat.Events)
	}
	if state.Combat.Monsters[0].HP != 150 || state.Combat.Monsters[1].HP != 150 {
		t.Fatalf("out-of-range manual swing damaged a monster: %+v", state.Combat.Monsters)
	}
	h.step(14)
	// Both dummies are now in attack range, with A closer than the selected B.
	h.place(token, 7.6, 0)
	h.tap(token, peer, 4)
	h.step(6)
	state = h.snap(token)
	hit, ok := findEvent(state.Combat.Events, eventHit)
	if !ok || hit.Target != "actor.dummy_b" || state.Combat.Monsters[0].HP != 150 || state.Combat.Monsters[1].HP != 90 {
		t.Fatalf("manual swing did not hit the selected dummy: %+v / %+v", state.Combat.Events, state.Combat.Monsters)
	}
	// Two more selected hits kill B and clear the selection.
	for index, seq := range []uint64{6, 8} {
		h.step(14)
		h.tap(token, peer, seq)
		h.step(6)
		if index == 1 {
			state = h.snap(token)
			if state.Combat.Monsters[1].HP != 0 {
				t.Fatalf("selected dummy did not die: %+v", state.Combat.Monsters[1])
			}
			if state.Combat.Players[0].Target != "" {
				t.Fatalf("dead target stayed selected: %+v", state.Combat.Players[0])
			}
		}
	}
	// Invalid selections clear; a monster outside the selection range cannot be locked.
	h.selectTarget(token, peer, 10, "actor.missing")
	h.step(2)
	if got := h.snap(token).Combat.Players[0].Target; got != "" {
		t.Fatalf("unknown target was accepted: %q", got)
	}
	h.selectTarget(token, peer, 11, "actor.dummy_a")
	h.step(2)
	if got := h.snap(token).Combat.Players[0].Target; got != "actor.dummy_a" {
		t.Fatalf("live target was not selected: %q", got)
	}
	h.place(token, 16, 0)
	h.step(2)
	if got := h.snap(token).Combat.Players[0].Target; got != "" {
		t.Fatalf("target outside range stayed selected: %q", got)
	}
	h.selectTarget(token, peer, 12, "actor.dummy_a")
	h.step(2)
	if got := h.snap(token).Combat.Players[0].Target; got != "" {
		t.Fatalf("out-of-range target was accepted: %q", got)
	}
}

func TestCombatSaveRoundTripRestoresFighterAndMonsters(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{
		{ID: "actor.dummy_a", Monster: "monster.dummy", X: 8, Z: 0},
		{ID: "actor.dummy_b", Monster: "monster.dummy", X: 9.2, Z: 0},
	})
	token, peer, _ := h.join()
	h.place(token, 7.6, 0)
	h.selectTarget(token, peer, 1, "actor.dummy_b")
	h.step(2)
	h.tap(token, peer, 2)
	h.step(6)
	p := h.world.players[token]
	playerSave := h.world.combat.exportPlayerCombat(p)
	mapSave := h.world.combat.exportMapCombat()
	if playerSave.Target != "actor.dummy_b" || mapSave.Monsters[1].HP != 90 {
		t.Fatalf("unexpected exported combat state: %+v / %+v", playerSave, mapSave)
	}
	restored := newInstance(h.world.layout)
	restored.combat.restoreMapCombat(mapSave)
	restoredPlayer := &player{position: p.position, saved: p.position}
	restored.combat.restorePlayerCombat(restoredPlayer, playerSave)
	restored.players[token] = restoredPlayer
	if restoredPlayer.fighter.hp != 120 || !restoredPlayer.fighter.alive ||
		restoredPlayer.fighter.selectedTarget != "actor.dummy_b" || restoredPlayer.fighter.version != 0 {
		t.Fatalf("fighter state did not restore: %+v", *restoredPlayer.fighter)
	}
	if restored.combat.monsters[1].hp != 90 || restored.combat.monsterByID["actor.dummy_b"].hp != 90 {
		t.Fatalf("monster state did not restore: %+v", restored.combat.monsters[1])
	}
	// Dead fighters keep their respawn countdown and lose any target lock.
	deadSave := &playerCombatState{HP: 0, Alive: false, Respawn: 17, Target: "actor.dummy_b"}
	restored.combat.restorePlayerCombat(restoredPlayer, deadSave)
	if restoredPlayer.fighter.alive || restoredPlayer.fighter.hp != 0 || restoredPlayer.fighter.respawn != 17 ||
		restoredPlayer.fighter.selectedTarget != "" {
		t.Fatalf("dead fighter state did not restore: %+v", *restoredPlayer.fighter)
	}
}

func TestActionSequenceRejectsReplayAndResetsOnReconnect(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	h.tap(token, peer, 5)
	h.tap(token, peer, 5) // duplicate sequence
	h.tap(token, peer, 3) // stale sequence
	h.step(2)
	state := h.snap(token)
	if state.AckActionSeq != 6 || len(state.Combat.Events) != 1 || state.Combat.Events[0].Kind != eventSwing {
		t.Fatalf("duplicate/stale sequences changed action handling: ack=%d %+v", state.AckActionSeq, state.Combat.Events)
	}
	h.step(24)
	h.snap(token) // discard the hit event from the first swing
	beforeResumeSeq := h.world.combat.eventSeq
	// Disconnect and resume with a new action sequence starting at 1.
	peer.cancel()
	h.step(1)
	resumed := h.resume(token)
	if resumed.latest.Combat == nil || len(resumed.latest.Combat.Events) != 0 {
		t.Fatalf("resume replayed combat events: %+v", resumed.latest.Combat)
	}
	h.place(token, 6.4, 0)
	h.world.applyAction(token, resumed.peer, actionInput{Seq: 1, Action: "attack", Held: true})
	h.world.applyAction(token, resumed.peer, actionInput{Seq: 2, Action: "attack", Held: false})
	h.step(6)
	state = h.snap(token)
	if state.AckActionSeq != 2 {
		t.Fatalf("resumed connection did not reset action sequence: %+v", state)
	}
	if len(state.Combat.Events) != 2 {
		t.Fatalf("resumed connection should receive exactly its new swing and hit: %+v", state.Combat.Events)
	}
	for _, event := range state.Combat.Events {
		if event.Seq <= beforeResumeSeq {
			t.Fatalf("stale event replayed after resume: %+v", state.Combat.Events)
		}
	}
}

func TestMonsterAggroTelegraphHurtAndDodge(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.hound", Monster: "monster.hound", X: 8, Z: 0}})
	token, _, _ := h.join()
	h.place(token, 5.6, 0)
	var start combatEvent
	started := false
	for range 60 {
		h.step(1)
		state := h.snap(token)
		if event, ok := findEvent(state.Combat.Events, eventTelegraph); ok {
			start, started = event, true
			if event.Source != "actor.hound" || math.Abs(event.AimX+1) > 1e-6 || math.Abs(event.AimZ) > 1e-6 {
				t.Fatalf("telegraph did not lock aim at the target: %+v", event)
			}
			monster := state.Combat.Monsters[0]
			if monster.State != combatStateWindup || monster.Warning <= 0 || monster.Warning > 12 {
				t.Fatalf("telegraph did not freeze the monster: %+v", monster)
			}
			// Sidestep outside the 32 degree sector before impact.
			h.place(token, 6.0, 2.2)
			break
		}
	}
	if !started {
		t.Fatal("hound never started a telegraph")
	}
	h.step(12)
	state := h.snap(token)
	player := state.Combat.Players[0]
	if player.HP != 120 {
		t.Fatalf("sidestep still took damage: %+v", player)
	}
	dodge, ok := findEvent(state.Combat.Events, eventDodge)
	if !ok || dodge.Source != "actor.hound" || dodge.Target != player.ID || dodge.Tick < start.Tick+12 {
		t.Fatalf("missing dodge event: %+v", state.Combat.Events)
	}
	if state.Combat.Monsters[0].State != combatStateRecover {
		t.Fatalf("monster did not enter recovery: %+v", state.Combat.Monsters[0])
	}

	// Stand inside the next telegraph and take the hit.
	h.place(token, 6.0, 0)
	hit := false
	for range 120 {
		h.step(1)
		state = h.snap(token)
		if _, ok := findEvent(state.Combat.Events, eventHurt); ok {
			hit = true
			break
		}
	}
	if !hit {
		t.Fatalf("standing in the sector never produced a hurt event: %+v", state.Combat.Events)
	}
	player = state.Combat.Players[0]
	if player.HP != 106 {
		t.Fatalf("hurt damage mismatch: %+v", player)
	}
	hurt, _ := findEvent(state.Combat.Events, eventHurt)
	if hurt.Amount != 14 || hurt.Source != "actor.hound" || hurt.Target != player.ID {
		t.Fatalf("bad hurt event: %+v", hurt)
	}
}

func TestPlayerDeathRespawnAndOfflineReturn(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.hound", Monster: "monster.hound", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.6, 0)
	dead := false
	for range 600 {
		h.step(1)
		state := h.snap(token)
		if state.Combat.Players[0].HP == 0 {
			dead = true
			if state.Combat.Players[0].Alive || state.Combat.Players[0].Respawn <= 0 || state.Combat.Players[0].Respawn > 60 {
				t.Fatalf("death did not start the respawn timer: %+v", state.Combat.Players[0])
			}
			if _, ok := findEvent(state.Combat.Events, eventDeath); !ok {
				t.Fatalf("missing player death event: %+v", state.Combat.Events)
			}
			break
		}
		_ = peer
	}
	if !dead {
		t.Fatal("hound never killed the idle player")
	}
	// Movement and attack input are ignored while dead.
	p := h.world.players[token]
	h.world.applyInput(token, peer, 99, 1, 0, h.now)
	h.world.applyAction(token, peer, actionInput{Seq: 99, Action: "attack", Held: true})
	h.step(5)
	if p.X != 6.6 || p.Z != 0 {
		t.Fatalf("dead player moved: %+v", p.position)
	}
	h.step(56)
	p = h.world.players[token]
	f := p.fighter
	if !f.alive || f.hp != 120 || p.X != 0 || p.Z != 0 {
		t.Fatalf("player did not respawn at camp: %+v %+v", p.position, *f)
	}
	if _, ok := findEvent(h.snap(token).Combat.Events, eventRespawn); !ok {
		t.Fatalf("missing respawn event")
	}
	// The camp is safe: a held attack there is denied.
	h.press(token, peer, 100, true)
	h.step(1)
	if f.swing != 0 {
		t.Fatalf("respawned player attacked inside the safe zone")
	}
}

func TestMonsterLeashesReturnsAndHeals(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.hound", Monster: "monster.hound", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.2, 0)
	h.tap(token, peer, 1)
	h.step(6)
	if state := h.snap(token); state.Combat.Monsters[0].HP != 90 {
		t.Fatalf("setup hit failed: %+v", state.Combat.Monsters[0])
	}
	// Leave the aggro area (but stay in interest range) and let the hound walk back.
	h.place(token, 6, 18)
	sawReturn := false
	for range 300 {
		h.step(1)
		state := h.snap(token)
		if state.Combat.Monsters[0].State == combatStateReturn {
			sawReturn = true
		}
		if state.Combat.Monsters[0].State == combatStateIdle && sawReturn {
			break
		}
	}
	if !sawReturn {
		t.Fatal("hound never entered return state")
	}
	monster := h.snap(token).Combat.Monsters[0]
	if monster.State != combatStateIdle || monster.HP != 150 || math.Abs(monster.X-8) > 1e-9 || math.Abs(monster.Z) > 1e-9 {
		t.Fatalf("hound did not return and heal: %+v", monster)
	}
}

func TestTwoPlayersShareCombatAndMonsterPicksNearest(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.hound", Monster: "monster.hound", X: 8, Z: 0}})
	tokenA, peerA, _ := h.join()
	tokenB, _, _ := h.join()
	h.place(tokenA, 6.0, 0)
	h.place(tokenB, 10.0, 0)
	h.step(2)
	stateA := h.snap(tokenA)
	stateB := h.snap(tokenB)
	if len(stateA.Combat.Players) != 2 || len(stateB.Combat.Players) != 2 {
		t.Fatalf("two nearby players were not both visible: %+v / %+v", stateA.Combat.Players, stateB.Combat.Players)
	}
	if stateA.Combat.Monsters[0].Target != stateB.Combat.Monsters[0].Target {
		t.Fatalf("players saw different monster targets")
	}
	if stateA.Combat.Monsters[0].Target != stateA.Combat.Players[0].ID {
		t.Fatalf("equal-distance tie should choose the lower player ID: %+v", stateA.Combat.Monsters[0])
	}
	hx := stateA.Combat.Monsters[0].X
	// B moves closer; target selection is distance-based before the monster winds up.
	h.place(tokenA, hx-1.79, 0)
	h.place(tokenB, hx-1.70, 0)
	h.step(2)
	stateA = h.snap(tokenA)
	if target := stateA.Combat.Monsters[0].Target; target != stateA.Combat.Players[1].ID {
		t.Fatalf("monster did not switch to the nearest player: %q", target)
	}
	h.tap(tokenA, peerA, 1)
	h.step(6)
	stateB = h.snap(tokenB)
	stateA = h.snap(tokenA)
	hit, ok := findEvent(stateB.Combat.Events, eventHit)
	if !ok || hit.Source != stateA.Combat.Players[0].ID {
		t.Fatalf("second player did not see the hit event: %+v", stateB.Combat.Events)
	}
	// A far-away third player must not receive nearby combat entities or events.
	tokenC, _, _ := h.join()
	h.place(tokenC, -19, -19)
	h.step(2)
	stateC := h.snap(tokenC)
	if len(stateC.Combat.Monsters) != 0 || len(stateC.Combat.Events) != 0 {
		t.Fatalf("interest radius leaked combat state: %+v", stateC.Combat)
	}
}

func TestNavigationCollisionAndSliding(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.a", Monster: "monster.dummy", X: 8, Z: 0}})
	nav := layout.Combat.Navigation
	if nav.inSafeZone(0, 0) != true || nav.inSafeZone(6, 0) {
		t.Fatal("safe zone membership mismatch")
	}
	if nav.canStand(19.8, 0, nil) {
		t.Fatal("body radius did not keep the player off the map edge")
	}
	if nav.canStand(0, 11.2, nil) || nav.canStand(-9.0, -10.0, nil) {
		t.Fatal("circle or box blocker was not enforced")
	}
	x, z := nav.resolveStep(11.0, 0, -0.8, 0.5, nil) // slide along the circle blocker
	if x == 11.0 && z == 0 {
		t.Fatalf("actor stuck instead of sliding around a circle: %v,%v", x, z)
	}
	if !nav.canStand(x, z, nil) {
		t.Fatalf("resolveStep returned blocked ground: %v,%v", x, z)
	}
	// Dynamic actor circles block movement just like static blockers.
	x, z = nav.resolveStep(5, 0, 0.4, 0, []circle{{x: 5.3, z: 0, r: 0.6}})
	if x != 5 {
		t.Fatalf("dynamic actor circle did not block movement: %v,%v", x, z)
	}
	if err := (&navigation{}).validate(); err == nil {
		t.Fatal("empty navigation passed validation")
	}
	bad := *layout.Combat.Navigation
	bad.ReturnXZ = [2]float64{0, 12}
	if err := bad.validate(); err == nil {
		t.Fatal("blocked return point passed validation")
	}
}

func TestPlayerPassesMonstersButIsBlockedByPlayers(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 6, Z: 0}})
	tokenA, _, _ := h.join()
	tokenB, _, _ := h.join()
	h.place(tokenA, 4, 0)
	h.place(tokenB, 16, 0)
	pA, pB := h.world.players[tokenA], h.world.players[tokenB]

	// Monsters never block player movement: walk straight through the standoff.
	pA.dx, pA.dz = 1, 0
	for range 6 {
		h.world.combat.movePlayer(h.world, pA, 0.4)
	}
	if pA.X < 6.4 {
		t.Fatalf("monster blocked player movement: x=%v", pA.X)
	}

	// Another living player blocks: stop before the 2*radius (0.8 m) gap.
	pA.X, pA.Z = 9.5, 0
	pB.X, pB.Z = 10.8, 0
	pA.dx, pA.dz = 1, 0
	for range 5 {
		h.world.combat.movePlayer(h.world, pA, 0.3)
	}
	if gap := math.Hypot(pB.X-pA.X, pB.Z-pA.Z); gap < 0.8-1e-9 || pA.X <= 9.5 {
		t.Fatalf("player body did not block movement: x=%v gap=%v", pA.X, gap)
	}

	// An overlapping body (shared spawn) must not lock the mover in place.
	pA.X, pA.Z = 10.0, 0
	pB.X, pB.Z = 10.2, 0
	pA.dx, pA.dz = -1, 0
	h.world.combat.movePlayer(h.world, pA, 0.4)
	if pA.X >= 10.0 {
		t.Fatalf("overlapping player locked movement: x=%v", pA.X)
	}
}

func TestAutoHuntYieldsToManualMovementThenResumes(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 14, Z: 0}})
	token, peer, _ := h.join()
	p := h.world.players[token]
	h.place(token, 4, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "auto", Enabled: true})
	if !p.autoHunt {
		t.Fatal("auto action did not enable auto hunt")
	}
	h.step(2)
	if p.X <= 4 {
		t.Fatalf("auto hunt did not move toward monster: x=%v", p.X)
	}
	xBeforeManual := p.X

	// Manual movement takes priority while the input is held; auto stays on.
	h.world.applyInput(token, peer, 1, 0, -1, h.now)
	h.step(4)
	if !p.autoHunt {
		t.Fatal("manual movement stopped auto hunt")
	}
	if p.X != xBeforeManual || p.Z >= -0.5 {
		t.Fatalf("manual movement did not override auto hunt: %v,%v (auto stopped at %v)", p.X, p.Z, xBeforeManual)
	}

	// Releasing the stick (zero input) hands control back to auto.
	h.world.applyInput(token, peer, 2, 0, 0, h.now)
	zStopped := p.Z
	h.step(4)
	if p.X <= xBeforeManual || math.Abs(p.Z-zStopped) < 1e-9 {
		t.Fatalf("auto hunt did not resume after manual stop: %v,%v", p.X, p.Z)
	}
}

func TestCombatOutputIsDeterministic(t *testing.T) {
	run := func() []combatEvent {
		h := newCombatHarness(t, []spawnDef{
			{ID: "actor.a", Monster: "monster.hound", X: 8, Z: 0},
			{ID: "actor.b", Monster: "monster.hound", X: 8, Z: 2},
		})
		token, peer, _ := h.join()
		h.place(token, 6.4, 1)
		h.press(token, peer, 1, true)
		h.step(90)
		return h.snap(token).Combat.Events
	}
	first, second := run(), run()
	if len(first) == 0 || len(first) != len(second) {
		t.Fatalf("deterministic runs differ: %d vs %d", len(first), len(second))
	}
	for i := range first {
		if !reflect.DeepEqual(first[i], second[i]) {
			t.Fatalf("event %d differs: %+v vs %+v", i, first[i], second[i])
		}
	}
}

func TestCombatProtocolOverWebSocket(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	version := strings.Repeat("c", 64)
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 3.2, Z: 0}})
	world, err := newWorldEndpoint(ctx, worldConfig{version, layout}, nil)
	if err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(world.serve))
	defer server.Close()
	url := "ws" + strings.TrimPrefix(server.URL, "http")
	client, _, err := websocket.Dial(ctx, url, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer client.CloseNow()
	if err := writeMessage(ctx, client, hello{Type: "hello", Protocol: protocolVersion, ContentVersion: version}); err != nil {
		t.Fatal(err)
	}
	var joined welcome
	if err := readMessage(ctx, client, &joined); err != nil {
		t.Fatal(err)
	}
	if joined.MapID != "map.test" || joined.Baseline.Combat == nil || joined.Baseline.Combat.Players[0].HP != 120 {
		t.Fatalf("unexpected combat welcome: %+v", joined)
	}
	// The fixture spawn is in the safe zone; walk east just past its edge and
	// stop short of the monster (players pass through monsters, so overshooting
	// would leave it behind the attack cone), then attack.
	one, zero := 1.0, 0.0
	for seq := uint64(1); seq <= 6; seq++ {
		if err := writeMessage(ctx, client, move{Type: "move", InputSeq: seq, DX: &one, DZ: &zero}); err != nil {
			t.Fatal(err)
		}
		time.Sleep(60 * time.Millisecond)
	}
	held := true
	if err := writeMessage(ctx, client, actionMessage{Type: "action", ActionSeq: 1, Action: "attack", Held: &held}); err != nil {
		t.Fatal(err)
	}
	held = false
	if err := writeMessage(ctx, client, actionMessage{Type: "action", ActionSeq: 2, Action: "attack", Held: &held}); err != nil {
		t.Fatal(err)
	}
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		var snap snapshot
		if err := readMessage(ctx, client, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Combat == nil || snap.AckActionSeq == 0 {
			continue
		}
		if _, ok := findEvent(snap.Combat.Events, eventHit); ok {
			if len(snap.Combat.Monsters) != 1 || snap.Combat.Monsters[0].HP != 90 {
				t.Fatalf("hit snapshot has wrong monster state: %+v", snap.Combat.Monsters)
			}
			break
		}
	}
	if time.Now().After(deadline) {
		t.Fatal("no combat snapshot with hit event arrived")
	}
	target := "actor.dummy"
	if err := writeMessage(ctx, client, actionMessage{Type: "action", ActionSeq: 3, Action: "target", Target: &target}); err != nil {
		t.Fatal(err)
	}
	deadline = time.Now().Add(2 * time.Second)
	selected := false
	for time.Now().Before(deadline) {
		var snap snapshot
		if err := readMessage(ctx, client, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.AckActionSeq >= 3 && snap.Combat != nil && len(snap.Combat.Players) == 1 &&
			snap.Combat.Players[0].Target == target {
			selected = true
			break
		}
	}
	if !selected {
		t.Fatal("target action was not acknowledged in a snapshot")
	}
	empty := ""
	if err := writeMessage(ctx, client, actionMessage{Type: "action", ActionSeq: 4, Action: "target", Target: &empty}); err != nil {
		t.Fatal(err)
	}
	deadline = time.Now().Add(2 * time.Second)
	cleared := false
	for time.Now().Before(deadline) {
		var snap snapshot
		if err := readMessage(ctx, client, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.AckActionSeq >= 4 && snap.Combat != nil && len(snap.Combat.Players) == 1 &&
			snap.Combat.Players[0].Target == "" {
			cleared = true
			break
		}
	}
	if !cleared {
		t.Fatal("target clear was not acknowledged in a snapshot")
	}

	// A malformed action closes the connection instead of being ignored.
	bad, _, err := websocket.Dial(ctx, url, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer bad.CloseNow()
	if err := writeMessage(ctx, bad, hello{Type: "hello", Protocol: protocolVersion, ContentVersion: version}); err != nil {
		t.Fatal(err)
	}
	var ignored welcome
	if err := readMessage(ctx, bad, &ignored); err != nil {
		t.Fatal(err)
	}
	missingHeld := actionMessage{Type: "action", ActionSeq: 1, Action: "attack"}
	if err := writeMessage(ctx, bad, missingHeld); err != nil {
		t.Fatal(err)
	}
	for {
		var reply snapshot
		if err := readMessage(ctx, bad, &reply); err != nil {
			break
		}
	}
}

func TestCoalescedSnapshotsPreserveUndeliveredEvents(t *testing.T) {
	h := newCombatHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, joined := h.join()
	h.place(token, 6.4, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "attack", Held: true})
	advance := func() {
		h.now = h.now.Add(tickPeriod)
		h.world.step(h.now)
	}
	advance()
	advance() // tick 2 queues the first snapshot carrying the swing event
	advance()
	advance() // tick 4 replaces it before the socket reads the first one
	var latest snapshot
	select {
	case latest = <-peer.state:
	default:
		t.Fatal("no snapshot was queued")
	}
	if latest.Combat == nil {
		t.Fatal("snapshot has no combat")
	}
	swing, ok := findEvent(latest.Combat.Events, eventSwing)
	if !ok || swing.Source != joined.SelfID || swing.Target != "actor.dummy" {
		t.Fatalf("coalesced snapshot lost the swing event: %+v", latest.Combat.Events)
	}
	if len(eventsOfKind(latest.Combat.Events, eventSwing)) != 1 {
		t.Fatalf("swing event was duplicated: %+v", latest.Combat.Events)
	}
	advance()
	advance()
	select {
	case latest = <-peer.state:
	default:
		t.Fatal("no follow-up snapshot was queued")
	}
	if len(eventsOfKind(latest.Combat.Events, eventSwing)) != 0 {
		t.Fatalf("already delivered swing event was replayed: %+v", latest.Combat.Events)
	}
}

func TestLoadWorldConfigReadsCombatProfile(t *testing.T) {
	dir := t.TempDir()
	path := dir + "/maps.json"
	bundle := `{
	  "schema_version":1,
	  "content_version":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
	  "maps":{"map.phase0_fixture":{"bounds_m":[12,12],"interest_radius_m":8,"spawn_xz_m":[0,2]},
	          "map.test":{"bounds_m":[40,40],"interest_radius_m":20,"spawn_xz_m":[0,0]}},
	  "combat":{"map.test":{
	    "id":"combat.test",
	    "navigation":{"character_radius_m":0.4,"return_xz":[0,0],
	      "safe_zone":[[-1.5,-1.5],[1.5,-1.5],[1.5,1.5],[-1.5,1.5]],
	      "walkable_areas":[{"kind":"polygon","points_xz":[[-20,-20],[20,-20],[20,20],[-20,20]]}],
	      "blockers":[{"kind":"circle","center_xz":[0,12],"radius_m":1.2}]},
	    "player":{"max_hp":120,"attack_damage":60,"attack_range_m":1.8,"target_select_range_m":7.5,"swing_ticks":18,"impact_ticks":4,"respawn_ticks":60},
	    "monsters":{"monster.dummy":{"display_name":"木桩","stats":{"max_hp":150,"attack_damage":1,"move_speed_mps":1,"aggro_radius_m":0.1,"leash_radius_m":2,"attack_range_m":0.5,"attack_radius_m":0.5,"attack_half_angle_deg":30,"body_radius_m":0.5,"standoff_radius_m":0.5},"timings":{"telegraph_ticks":10,"recover_ticks":10,"respawn_ticks":200}}},
	    "spawns":[{"id":"actor.a","monster":"monster.dummy","slot":"slot.test","x":8,"z":0}]
	  }}
	}`
	if err := os.WriteFile(path, []byte(bundle), 0o600); err != nil {
		t.Fatal(err)
	}
	config, err := loadWorldConfigForMap(path, "map.test")
	if err != nil {
		t.Fatal(err)
	}
	if config.Layout.mapID() != "map.test" || config.Layout.Combat == nil || config.Layout.Combat.ID != "combat.test" {
		t.Fatalf("combat profile not loaded: %+v", config)
	}
	// The default Phase 1 fixture ignores top-level combat and keeps its boundary.
	fixture, err := loadWorldConfig(path)
	if err != nil || fixture.Layout.Combat != nil || fixture.Layout.mapID() != testMap {
		t.Fatalf("fixture load changed: %+v %v", fixture, err)
	}
	if _, err := loadWorldConfigForMap(path, "map.missing"); err == nil {
		t.Fatal("unknown map accepted")
	}
	// A spawn outside walkable ground must be rejected before the world starts.
	broken := strings.Replace(bundle, `"x":8,"z":0`, `"x":39.9,"z":0`, 1)
	if err := os.WriteFile(path, []byte(broken), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := loadWorldConfigForMap(path, "map.test"); err == nil {
		t.Fatal("blocked spawn accepted")
	}
}
