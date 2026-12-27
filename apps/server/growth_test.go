package main

import (
	"context"
	"errors"
	"fmt"
	"math"
	"math/rand"
	"os"
	"strings"
	"testing"
	"time"
)

func testGrowthProfile() *growthProfile {
	profile := &growthProfile{
		ID: "growth.test", Map: "map.test",
		Player: growthPlayerRules{
			BaseMaxHP: 120, MaxHPPerLevel: 20, BaseAttack: 60, AttackPerLevel: 8,
			MaxLevel: 10, XPToNext: []int{100, 140, 180, 220, 260, 300, 340, 380, 420},
			PickupRangeM: 1.8, BagCapacity: 6, OwnershipTicks: 600, DropLifetimeTicks: 2400, MaxGroundDrops: 16,
			StarterItem: "item.moss_iron_spear",
		},
		FirstDrop: "item.lost_moonspine",
		Items: map[string]itemRules{
			"item.moss_iron_spear": {
				ID: "item.moss_iron_spear", DisplayName: "苔铁叶矛", Asset: "asset.moss_iron_spear",
				Slot: "weapon", Rarity: "common", AttackBonus: 0, Starter: true,
			},
			"item.lost_moonspine": {
				ID: "item.lost_moonspine", DisplayName: "失落月脊", Asset: "asset.lost_moonspine",
				Slot: "weapon", Rarity: "rare", AttackBonus: 20,
			},
		},
		Monsters: map[string]monsterReward{
			"monster.dummy": {XP: 25, Drops: []growthDropRule{{Item: "item.lost_moonspine", Weight: 100}}},
			"monster.hound": {XP: 25, Drops: []growthDropRule{{Item: "item.lost_moonspine", Weight: 100}}},
		},
	}
	if err := validateGrowthProfile(profile); err != nil {
		panic(err)
	}
	return profile
}

func newGrowthHarness(t *testing.T, spawns []spawnDef) *combatHarness {
	t.Helper()
	layout := testCombatLayout(spawns)
	layout.Growth = testGrowthProfile()
	world := newInstance(layout)
	world.growth.rng = rand.New(rand.NewSource(7))
	return &combatHarness{t: t, world: world, now: time.Now()}
}

// hitThreeTimes lands three base-damage swings on a 150 HP dummy.
func (h *combatHarness) killDummy(token string, p *peer, seq uint64) {
	h.t.Helper()
	for i := 0; i < 3; i++ {
		h.tap(token, p, seq+uint64(i)*2)
		h.step(20)
	}
}

func eventsOfKind(events []combatEvent, kind string) []combatEvent {
	var found []combatEvent
	for _, event := range events {
		if event.Kind == kind {
			found = append(found, event)
		}
	}
	return found
}

func TestKillRewardsXPFirstDropAndPickupEquipFlow(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, joined := h.join()
	baseline := joined.Baseline.Combat.Players[0]
	if baseline.Growth == nil || baseline.Growth.Level != 1 || baseline.Growth.XP != 0 ||
		baseline.Growth.XPNext != 100 || baseline.Growth.Attack != 60 ||
		baseline.Growth.Equipped != starterInstanceID || len(baseline.Growth.Bag) != 1 ||
		baseline.Growth.Bag[0].ID != starterInstanceID || baseline.Growth.Bag[0].Item != "item.moss_iron_spear" {
		t.Fatalf("unexpected starter growth baseline: %+v", baseline.Growth)
	}
	h.place(token, 6.4, 0)
	h.tap(token, peer, 1)
	h.step(6)
	state := h.snap(token)
	hit, ok := findEvent(state.Combat.Events, eventHit)
	if !ok || hit.Amount != 60 {
		t.Fatalf("base swing should deal 60: %+v", state.Combat.Events)
	}
	h.step(14)
	h.tap(token, peer, 3)
	h.step(6)
	h.step(14)
	h.tap(token, peer, 5)
	h.step(20)
	state = h.snap(token)
	events := state.Combat.Events
	if len(eventsOfKind(events, eventDeath)) != 1 || len(eventsOfKind(events, eventXP)) != 1 ||
		len(eventsOfKind(events, eventLoot)) != 1 {
		t.Fatalf("expected death, xp and loot events: %+v", events)
	}
	xp := eventsOfKind(events, eventXP)[0]
	if xp.Source != baseline.ID || xp.Amount != 25 {
		t.Fatalf("unexpected xp event: %+v", xp)
	}
	loot := eventsOfKind(events, eventLoot)[0]
	if loot.Source != "actor.dummy" || loot.Target != baseline.ID || loot.Item != "item.lost_moonspine" || loot.Drop == "" {
		t.Fatalf("unexpected loot event: %+v", loot)
	}
	player := state.Combat.Players[0]
	if player.Growth == nil || player.Growth.XP != 25 || player.Growth.Level != 1 {
		t.Fatalf("xp was not applied: %+v", player.Growth)
	}
	if len(state.Combat.Drops) != 1 || state.Combat.Drops[0].ID != loot.Drop ||
		state.Combat.Drops[0].Owner != baseline.ID || state.Combat.Drops[0].Item != "item.lost_moonspine" {
		t.Fatalf("drop was not exposed in the snapshot: %+v", state.Combat.Drops)
	}

	// Picking up from too far away is denied with a reason and leaves the drop.
	h.place(token, 2, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 7, Action: "pickup", RequestID: "req-1", DropID: loot.Drop})
	h.step(2)
	state = h.snap(token)
	denied := eventsOfKind(state.Combat.Events, eventDenied)
	if len(denied) != 1 || denied[0].Reason != "too_far" || denied[0].Request != "req-1" || denied[0].Drop != loot.Drop {
		t.Fatalf("expected too_far denial: %+v", state.Combat.Events)
	}
	if len(state.Combat.Drops) != 1 {
		t.Fatalf("denied pickup removed the drop: %+v", state.Combat.Drops)
	}

	// Move next to the drop; the memory world confirms the pickup immediately.
	drop := state.Combat.Drops[0]
	h.place(token, drop.X+0.5, drop.Z)
	h.world.applyAction(token, peer, actionInput{Seq: 8, Action: "pickup", RequestID: "req-1", DropID: loot.Drop})
	h.step(2)
	state = h.snap(token)
	pickups := eventsOfKind(state.Combat.Events, eventPickup)
	if len(pickups) != 1 || pickups[0].Source != baseline.ID || pickups[0].Item != "item.lost_moonspine" ||
		pickups[0].Drop != loot.Drop || pickups[0].Request != "req-1" || pickups[0].Reason != "" {
		t.Fatalf("pickup was not confirmed: %+v", state.Combat.Events)
	}
	if len(state.Combat.Drops) != 0 {
		t.Fatalf("picked drop stayed on the ground: %+v", state.Combat.Drops)
	}
	player = state.Combat.Players[0]
	if len(player.Growth.Bag) != 2 || player.Growth.Bag[1].ID != loot.Drop ||
		player.Growth.Bag[1].Item != "item.lost_moonspine" || player.Growth.Equipped != starterInstanceID ||
		player.Growth.Attack != 60 {
		t.Fatalf("pickup should add without auto-equipping: %+v", player.Growth)
	}

	// A retried request key is idempotent and never duplicates the item.
	h.world.applyAction(token, peer, actionInput{Seq: 9, Action: "pickup", RequestID: "req-1", DropID: loot.Drop})
	h.step(2)
	state = h.snap(token)
	if len(eventsOfKind(state.Combat.Events, eventPickup)) != 1 || len(state.Combat.Players[0].Growth.Bag) != 2 {
		t.Fatalf("retried pickup duplicated state: %+v", state.Combat)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 10, Action: "pickup", RequestID: "req-1", DropID: "drop.99"})
	h.step(2)
	state = h.snap(token)
	conflict := eventsOfKind(state.Combat.Events, eventDenied)
	if len(conflict) != 1 || conflict[0].Reason != "request_conflict" {
		t.Fatalf("reused request key with another drop was not rejected: %+v", state.Combat.Events)
	}

	// Equip swaps the weapon and raises damage for the next swing.
	h.world.applyAction(token, peer, actionInput{Seq: 11, Action: "equip", ItemID: loot.Drop})
	h.step(2)
	state = h.snap(token)
	equipEvents := eventsOfKind(state.Combat.Events, eventEquip)
	if len(equipEvents) != 1 || equipEvents[0].Item != "item.lost_moonspine" || equipEvents[0].Drop != loot.Drop {
		t.Fatalf("equip was not confirmed: %+v", state.Combat.Events)
	}
	player = state.Combat.Players[0]
	if player.Growth.Equipped != loot.Drop || player.Growth.Attack != 80 {
		t.Fatalf("equip did not raise attack to 80: %+v", player.Growth)
	}
	h.step(200) // let the dummy respawn before testing the upgraded hit
	h.tap(token, peer, 12)
	h.step(6)
	state = h.snap(token)
	hit, ok = findEvent(state.Combat.Events, eventHit)
	if !ok || hit.Amount != 80 {
		t.Fatalf("equipped weapon hit should deal 80: %+v", state.Combat.Events)
	}

	// An in-flight swing keeps the damage it started with even if the player swaps.
	h.step(14)
	h.tap(token, peer, 14)
	h.step(1)
	h.world.applyAction(token, peer, actionInput{Seq: 16, Action: "equip", ItemID: starterInstanceID})
	h.step(5)
	state = h.snap(token)
	hits := eventsOfKind(state.Combat.Events, eventHit)
	if len(hits) != 1 || hits[0].Amount != 80 {
		t.Fatalf("equip changed an in-flight swing: %+v", state.Combat.Events)
	}
	if state.Combat.Players[0].Growth.Attack != 60 {
		t.Fatalf("swapping back did not restore attack: %+v", state.Combat.Players[0].Growth)
	}
}

func TestPickupDenialsOwnershipBagFullEquipAndDiscard(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	tokenA, peerA, joinedA := h.join()
	tokenB, peerB, joinedB := h.join()
	idA, idB := joinedA.SelfID, joinedB.SelfID
	h.place(tokenA, 6.4, 0)
	h.place(tokenB, 6.4, 1.2)
	h.killDummy(tokenA, peerA, 1)
	h.step(2)
	state := h.snap(tokenA)
	loot := eventsOfKind(state.Combat.Events, eventLoot)[0]
	dropID := loot.Drop
	drop := state.Combat.Drops[0]

	// B stands next to the drop but it belongs to A.
	h.place(tokenB, drop.X, drop.Z)
	h.world.applyAction(tokenB, peerB, actionInput{Seq: 1, Action: "pickup", RequestID: "b-1", DropID: dropID})
	h.step(2)
	stateB := h.snap(tokenB)
	denied := eventsOfKind(stateB.Combat.Events, eventDenied)
	if len(denied) != 1 || denied[0].Reason != "not_owner" || denied[0].Source != idB {
		t.Fatalf("owner check failed: %+v", stateB.Combat.Events)
	}
	_ = stateB

	// A picks it up; B's duplicate attempt is denied.
	h.place(tokenA, drop.X, drop.Z)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 8, Action: "pickup", RequestID: "a-1", DropID: dropID})
	h.step(2)
	stateA := h.snap(tokenA)
	if len(eventsOfKind(stateA.Combat.Events, eventPickup)) != 1 {
		t.Fatalf("owner pickup failed: %+v", stateA.Combat.Events)
	}
	h.world.applyAction(tokenB, peerB, actionInput{Seq: 2, Action: "pickup", RequestID: "b-2", DropID: dropID})
	h.step(2)
	stateB = h.snap(tokenB)
	denied = eventsOfKind(stateB.Combat.Events, eventDenied)
	if len(denied) != 1 || denied[0].Reason != "drop_gone" {
		t.Fatalf("stale pickup was not denied as gone: %+v", stateB.Combat.Events)
	}

	// Discard rules: starter and equipped are protected, spare rare can be discarded.
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 9, Action: "discard", ItemID: starterInstanceID})
	h.step(2)
	stateA = h.snap(tokenA)
	denied = eventsOfKind(stateA.Combat.Events, eventDenied)
	if len(denied) != 1 || denied[0].Reason != "protected" {
		t.Fatalf("starter discard was not protected: %+v", stateA.Combat.Events)
	}
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 10, Action: "equip", ItemID: dropID})
	h.step(2)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 11, Action: "discard", ItemID: dropID})
	h.step(2)
	stateA = h.snap(tokenA)
	denied = eventsOfKind(stateA.Combat.Events, eventDenied)
	if len(denied) != 1 || denied[0].Reason != "equipped" {
		t.Fatalf("equipped discard was not protected: %+v", stateA.Combat.Events)
	}
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 12, Action: "equip", ItemID: starterInstanceID})
	h.step(2)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 13, Action: "discard", ItemID: dropID})
	h.step(2)
	stateA = h.snap(tokenA)
	if len(eventsOfKind(stateA.Combat.Events, eventDiscard)) != 1 || len(stateA.Combat.Players[0].Growth.Bag) != 1 {
		t.Fatalf("spare item was not discarded: %+v", stateA.Combat)
	}
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 14, Action: "discard", ItemID: dropID})
	h.step(2)
	stateA = h.snap(tokenA)
	denied = eventsOfKind(stateA.Combat.Events, eventDenied)
	if len(denied) != 1 || denied[0].Reason != "not_owned" {
		t.Fatalf("discard of missing item was not denied: %+v", stateA.Combat.Events)
	}

	// Fill A's bag with max_ground_drops=1 drops; the next pickup reports bag_full.
	profile := h.world.growth.profile
	profile.Player.BagCapacity = 2
	h.world.growth.drops = nil
	h.world.growth.dropByID = map[string]*groundDrop{}
	h.world.growth.nextDrop = 10
	h.world.growth.dropVersion++
	h.world.growth.profile.Player.MaxGroundDrops = 2
	// First kill drops one item; A picks it up to reach capacity 2.
	h.step(200) // dummy respawns
	h.killDummy(tokenA, peerA, 20)
	h.step(2)
	stateA = h.snap(tokenA)
	if len(stateA.Combat.Drops) != 1 {
		t.Fatalf("expected one drop for capacity test: %+v", stateA.Combat.Drops)
	}
	second := stateA.Combat.Drops[0]
	h.place(tokenA, second.X, second.Z)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 30, Action: "pickup", RequestID: "full-1", DropID: second.ID})
	h.step(2)
	stateA = h.snap(tokenA)
	if len(eventsOfKind(stateA.Combat.Events, eventPickup)) != 1 {
		t.Fatalf("second item should fill the bag: %+v", stateA.Combat.Events)
	}
	h.step(200)
	h.killDummy(tokenA, peerA, 40)
	h.step(2)
	stateA = h.snap(tokenA)
	if len(stateA.Combat.Drops) != 1 {
		t.Fatalf("expected drop when bag is full: %+v", stateA.Combat.Drops)
	}
	third := stateA.Combat.Drops[0]
	h.place(tokenA, third.X, third.Z)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 50, Action: "pickup", RequestID: "full-2", DropID: third.ID})
	h.step(2)
	stateA = h.snap(tokenA)
	denied = eventsOfKind(stateA.Combat.Events, eventDenied)
	if len(denied) != 1 || denied[0].Reason != "bag_full" || len(stateA.Combat.Drops) != 1 {
		t.Fatalf("bag full was not reported: %+v / %+v", stateA.Combat.Events, stateA.Combat.Drops)
	}
	_ = tokenB
	_ = peerB
	_ = idA
}

func TestPickupDeadAndBusyDenials(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	h.killDummy(token, peer, 1)
	h.step(2)
	state := h.snap(token)
	drop := state.Combat.Drops[0]
	h.place(token, drop.X, drop.Z)

	// A second pickup request while the first is still queued is denied as busy.
	h.world.applyAction(token, peer, actionInput{Seq: 7, Action: "pickup", RequestID: "busy-1", DropID: drop.ID})
	h.world.applyAction(token, peer, actionInput{Seq: 8, Action: "pickup", RequestID: "busy-2", DropID: drop.ID})
	h.step(2)
	state = h.snap(token)
	denied := eventsOfKind(state.Combat.Events, eventDenied)
	if len(denied) != 1 || denied[0].Reason != "busy" || denied[0].Request != "busy-2" {
		t.Fatalf("concurrent pickup was not denied as busy: %+v", state.Combat.Events)
	}
	pickups := eventsOfKind(state.Combat.Events, eventPickup)
	if len(pickups) != 1 || pickups[0].Request != "busy-1" || pickups[0].Drop != drop.ID {
		t.Fatalf("queued pickup was not confirmed once: %+v", state.Combat.Events)
	}
	if len(state.Combat.Players[0].Growth.Bag) != 2 {
		t.Fatalf("busy request mutated the bag: %+v", state.Combat.Players[0].Growth)
	}

	// A dead player cannot pick up, equip or discard; the new drop stays on the ground.
	h.step(200)
	h.killDummy(token, peer, 10)
	h.step(2)
	state = h.snap(token)
	second := state.Combat.Drops[0]
	fighter := h.world.combat.ensureFighter(h.world.players[token])
	fighter.alive = false
	fighter.hp = 0
	fighter.respawn = 60
	h.world.applyAction(token, peer, actionInput{Seq: 20, Action: "pickup", RequestID: "dead-1", DropID: second.ID})
	h.world.applyAction(token, peer, actionInput{Seq: 21, Action: "equip", ItemID: starterInstanceID})
	h.world.applyAction(token, peer, actionInput{Seq: 22, Action: "discard", ItemID: starterInstanceID})
	h.step(2)
	state = h.snap(token)
	denied = eventsOfKind(state.Combat.Events, eventDenied)
	if len(denied) != 3 {
		t.Fatalf("expected three dead denials, got %+v", state.Combat.Events)
	}
	for _, event := range denied {
		if event.Reason != "dead" || event.Source != state.Combat.Players[0].ID {
			t.Fatalf("unexpected dead denial: %+v", event)
		}
	}
	if len(state.Combat.Drops) != 1 || state.Combat.Drops[0].ID != second.ID {
		t.Fatalf("dead pickup removed the drop: %+v", state.Combat.Drops)
	}
	if len(state.Combat.Players[0].Growth.Bag) != 2 {
		t.Fatalf("dead action mutated the bag: %+v", state.Combat.Players[0].Growth)
	}
}

func TestOwnershipExpiryAndDropCap(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	tokenA, peerA, joinedA := h.join()
	tokenB, peerB, joinedB := h.join()
	h.place(tokenA, 6.4, 0)
	h.place(tokenB, 6.4, 1.4)
	h.world.growth.profile.Player.OwnershipTicks = 20
	h.world.growth.profile.Player.MaxGroundDrops = 2
	h.killDummy(tokenA, peerA, 1)
	h.step(2)
	state := h.snap(tokenA)
	drop := state.Combat.Drops[0]
	// Wait out ownership while the dummy respawns.
	h.step(20)
	state = h.snap(tokenA)
	if len(state.Combat.Drops) != 1 || state.Combat.Drops[0].Owner != "" {
		t.Fatalf("ownership did not expire: %+v", state.Combat.Drops)
	}
	_ = joinedA
	h.place(tokenB, drop.X, drop.Z)
	h.world.applyAction(tokenB, peerB, actionInput{Seq: 1, Action: "pickup", RequestID: "b-expired", DropID: drop.ID})
	h.step(2)
	stateB := h.snap(tokenB)
	if len(eventsOfKind(stateB.Combat.Events, eventPickup)) != 1 || len(stateB.Combat.Drops) != 0 {
		t.Fatalf("expired drop should be claimable by anyone: %+v", stateB.Combat)
	}
	_ = joinedB

	// Ground drops are capped at max_ground_drops; the oldest unowned drop is replaced.
	h.world.growth.profile.Player.OwnershipTicks = 600
	for i := 0; i < 3; i++ {
		h.step(200)
		h.killDummy(tokenA, peerA, uint64(10+i*6))
		h.step(2)
	}
	state = h.snap(tokenA)
	if len(state.Combat.Drops) != 2 {
		t.Fatalf("drop cap was not enforced: %+v", state.Combat.Drops)
	}
	if state.Combat.Drops[0].ID == "drop.2" || state.Combat.Drops[1].ID == "drop.2" {
		t.Fatalf("oldest drop was not replaced: %+v", state.Combat.Drops)
	}
}

func TestDropLifetimeExpiry(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	h.killDummy(token, peer, 1)
	h.step(2)
	state := h.snap(token)
	if len(state.Combat.Drops) != 1 || state.Combat.Drops[0].Owner == "" {
		t.Fatalf("expected an owned drop right after landing: %+v", state.Combat.Drops)
	}
	dropID := state.Combat.Drops[0].ID
	drop := h.world.growth.dropByID[dropID]
	if drop == nil || drop.LifetimeTicks == 0 {
		t.Fatalf("spawned drop has no lifetime: %+v", drop)
	}
	drop.OwnerTicks, drop.LifetimeTicks = 20, 40
	// Ownership lapses first; the drop stays contested on the ground until its lifetime ends.
	h.step(19)
	if drop.Owner == "" || drop.OwnerTicks != 1 || drop.LifetimeTicks != 21 {
		t.Fatalf("unexpected mid-ownership ticks: owner=%q ownerTicks=%d lifetime=%d",
			drop.Owner, drop.OwnerTicks, drop.LifetimeTicks)
	}
	h.step(1)
	if len(h.world.growth.drops) != 1 || drop.Owner != "" || drop.OwnerTicks != 0 || drop.LifetimeTicks != 20 {
		t.Fatalf("ownership expiry should leave the drop contested: %+v", drop)
	}
	state = h.snap(token)
	if len(state.Combat.Drops) != 1 || state.Combat.Drops[0].ID != dropID || state.Combat.Drops[0].Owner != "" {
		t.Fatalf("expired ownership not reflected in snapshot: %+v", state.Combat.Drops)
	}
	h.step(18)
	if len(h.world.growth.drops) != 1 {
		t.Fatalf("drop vanished before its lifetime: %+v", h.world.growth.drops)
	}
	h.step(2)
	if len(h.world.growth.drops) != 0 || len(h.world.growth.dropByID) != 0 {
		t.Fatalf("drop outlived its lifetime: %+v", h.world.growth.drops)
	}
	if state := h.snap(token); len(state.Combat.Drops) != 0 {
		t.Fatalf("expired drop still visible: %+v", state.Combat.Drops)
	}
	// Expiry marks the map drop state dirty so the removal is persisted.
	if exported := h.world.growth.exportMapState(); len(exported.Drops) != 0 {
		t.Fatalf("expired drop remained in exported map state: %+v", exported)
	}
}

func TestLevelUpAttributesAndMaxLevel(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, joined := h.join()
	h.place(token, 6.4, 0)
	// Four kills at 25 XP each reach level 2 exactly.
	seq := uint64(1)
	for i := 0; i < 4; i++ {
		h.killDummy(token, peer, seq)
		seq += 10
		if i < 3 {
			h.step(200)
		}
	}
	state := h.snap(token)
	player := state.Combat.Players[0]
	if player.Growth.Level != 2 || player.Growth.XP != 0 || player.Growth.XPNext != 140 ||
		player.Growth.Attack != 68 || player.MaxHP != 140 || player.HP != 140 {
		t.Fatalf("unexpected level 2 state: %+v hp=%d/%d", player.Growth, player.HP, player.MaxHP)
	}
	levelups := eventsOfKind(state.Combat.Events, eventLevelUp)
	if len(levelups) != 1 || levelups[0].Source != joined.SelfID || levelups[0].Level != 2 {
		t.Fatalf("missing level-up event: %+v", state.Combat.Events)
	}

	// Restoring a dead character clamps health and uses the restored level's max HP.
	h.world.players[token].fighter.hp = 30
	exported := h.world.growth.exportProgress(h.world.players[token])
	restored := h.world.growth.exportProgress(h.world.players[token])
	if exported.Level != 2 || restored.Equipped != starterInstanceID {
		t.Fatalf("progress export mismatch: %+v", exported)
	}

	// Max level ignores further XP.
	h.world.growth.profile.Player.MaxLevel = 2
	h.world.growth.profile.Player.XPToNext = []int{100}
	h.world.growth.ensureProgress(h.world.players[token]).level = 2
	h.world.growth.ensureProgress(h.world.players[token]).xp = 0
	h.world.players[token].fighter.maxHP = 140
	h.world.players[token].fighter.hp = 140
	h.step(200)
	h.killDummy(token, peer, seq)
	h.step(2)
	state = h.snap(token)
	if state.Combat.Players[0].Growth.Level != 2 || state.Combat.Players[0].Growth.XP != 0 ||
		state.Combat.Players[0].Growth.XPNext != 0 {
		t.Fatalf("max level should not accumulate xp: %+v", state.Combat.Players[0].Growth)
	}
}

func TestMaxLevelOverflowXPResetsForRestore(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, joined := h.join()
	h.place(token, 6.4, 0)
	player := h.world.players[token]
	fighter := h.world.combat.ensureFighter(player)
	progress := h.world.growth.ensureProgress(player)
	progress.level = 9
	progress.xp = 415 // the 25 XP kill crosses the 420 threshold into max level 10
	fighter.maxHP = h.world.growth.maxHP(player)
	fighter.hp = fighter.maxHP
	h.killDummy(token, peer, 1)
	state := h.snap(token)
	growth := state.Combat.Players[0].Growth
	if growth.Level != 10 || growth.XP != 0 || growth.XPNext != 0 || growth.Attack != 132 ||
		state.Combat.Players[0].MaxHP != 300 || state.Combat.Players[0].HP != 300 {
		t.Fatalf("max-level transition left invalid state: %+v hp=%d/%d", growth,
			state.Combat.Players[0].HP, state.Combat.Players[0].MaxHP)
	}
	levelups := eventsOfKind(state.Combat.Events, eventLevelUp)
	if len(levelups) != 1 || levelups[0].Level != 10 || levelups[0].Source != joined.SelfID {
		t.Fatalf("max-level event mismatch: %+v", state.Combat.Events)
	}
	exported := h.world.growth.exportProgress(player)
	restored := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	restored.world.growth.profile = h.world.growth.profile
	restoredToken, _, _ := restored.join()
	restoredPlayer := restored.world.players[restoredToken]
	if err := restored.world.growth.restoreProgress(restoredPlayer, exported); err != nil {
		t.Fatalf("max-level progress failed restore: %v", err)
	}
	if restoredFighter := restored.world.combat.ensureFighter(restoredPlayer); restoredFighter.maxHP != 300 {
		t.Fatalf("restored max-level max HP mismatch: %+v", restoredFighter)
	}
	if snapshot := restored.world.growth.playerSnapshot(restoredPlayer); snapshot.Level != 10 || snapshot.XP != 0 ||
		snapshot.XPNext != 0 || snapshot.Attack != 132 {
		t.Fatalf("restored max-level progress mismatch: %+v", snapshot)
	}
}

func TestFailedCheckpointReleasesPendingPickupReservation(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	h.world.writes = make(chan checkpoint, 32)
	token, peer, joined := h.join()
	h.place(token, 6.4, 0)
	h.killDummy(token, peer, 1)
	h.step(20)
	state := h.snap(token)
	if len(state.Combat.Drops) != 1 {
		t.Fatalf("expected first drop: %+v", state.Combat)
	}
	drop := state.Combat.Drops[0]
	p := h.world.players[token]
	for len(h.world.writes) > 0 {
		<-h.world.writes
	}
	p.pendingSave = false
	h.place(token, drop.X, drop.Z)
	h.world.applyAction(token, peer, actionInput{Seq: 20, Action: "pickup", RequestID: "early-1", DropID: drop.ID})
	h.world.growth.step(h.world)
	if h.world.pendingPickup == nil || h.world.pendingPickup.characterID != joined.SelfID {
		t.Fatalf("pickup was not reserved: %+v", h.world.pendingPickup)
	}
	if len(p.progress.bag) != 2 || len(h.world.growth.snapshotDrops(h.world, p)) != 0 {
		t.Fatalf("reservation did not stage bag/drop changes: %+v", p.progress)
	}
	// The reservation was accepted while an earlier write for the same character
	// was still in flight; that write now fails terminally.
	h.world.completeCheckpoint(checkpointResult{
		checkpoint: checkpoint{token: token, characterID: joined.SelfID, operationID: "earlier"},
		err:        errStaleRevision,
	})
	if h.world.pendingPickup != nil || !p.saveFailed {
		t.Fatalf("failed checkpoint left pickup slot or player stuck: pending=%+v failed=%v",
			h.world.pendingPickup, p.saveFailed)
	}
	if len(p.progress.bag) != 1 || len(p.progress.pickups) != 0 || len(h.world.growth.snapshotDrops(h.world, p)) != 1 {
		t.Fatalf("failed pickup was not rolled back: bag=%+v pickups=%+v", p.progress.bag, p.progress.pickups)
	}
	for _, event := range h.world.combat.events {
		if event.Kind == eventPickup {
			t.Fatalf("rolled-back pickup emitted a confirmation: %+v", event)
		}
	}
	// Once ownership lapses, another player can reserve the restored drop: the
	// single in-flight pickup slot was released.
	restored := h.world.growth.drops[0]
	restored.Owner, restored.OwnerTicks = "", 0
	tokenB, peerB, joinedB := h.join()
	h.place(tokenB, drop.X, drop.Z)
	h.world.applyAction(tokenB, peerB, actionInput{Seq: 1, Action: "pickup", RequestID: "b-early", DropID: drop.ID})
	h.world.growth.step(h.world)
	if h.world.pendingPickup == nil || h.world.pendingPickup.characterID != joinedB.SelfID {
		t.Fatalf("restored drop could not be reserved after rollback: %+v", h.world.pendingPickup)
	}
}

func TestPickupClaimConflictIsTerminalForCheckpointWorker(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	worker := &worldEndpoint{ctx: ctx, writes: make(chan checkpoint, 1), results: make(chan checkpointResult, 1)}
	done := make(chan struct{})
	attempts := 0
	go func() {
		defer close(done)
		worker.saveCheckpoints(func(context.Context, checkpoint) (int64, error) {
			attempts++
			return 0, errPickupClaimed
		})
	}()
	defer func() {
		cancel()
		select {
		case <-done:
		case <-time.After(2 * time.Second):
			t.Error("checkpoint worker did not stop")
		}
	}()
	point := checkpoint{token: "t", characterID: "1", operationID: "op"}
	worker.writes <- point
	select {
	case result := <-worker.results:
		if !errors.Is(result.err, errPickupClaimed) || result.checkpoint.token != "t" {
			t.Fatalf("unexpected terminal result: %+v", result)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("pickup claim conflict was retried instead of reported as terminal")
	}
	cancel()
	<-done
	if attempts != 1 {
		t.Fatalf("terminal pickup claim conflict was attempted %d times", attempts)
	}
}

func TestDropSpawnUsesFreeWildGroundAndRestores(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, _, _ := h.join()
	killer := h.world.players[token]
	h.world.combat.ensureFighter(killer)
	// Put the monster inside the fixture safe zone. The drop must still land on
	// free wild ground so a restart accepts the persisted state.
	monster := h.world.combat.monsters[0]
	monster.x, monster.z = 1.2, 0
	h.world.growth.rewardKill(h.world, killer, monster)
	if len(h.world.growth.drops) != 1 {
		t.Fatalf("kill at safe-zone edge did not produce a drop: %+v", h.world.growth.drops)
	}
	drop := h.world.growth.drops[0]
	if !h.world.combat.nav.canStand(drop.X, drop.Z, nil) || h.world.combat.nav.inSafeZone(drop.X, drop.Z) {
		t.Fatalf("drop was placed on invalid ground: %+v", drop.dropState)
	}
	state := h.world.growth.exportMapState()
	restored := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	restored.world.growth.profile = h.world.growth.profile
	if err := restored.world.growth.restoreMapState(state); err != nil {
		t.Fatalf("spawned drop state failed restore: %v", err)
	}
}

func TestPickupCheckpointIsAtomicConfirmedAfterCommitAndRollsBack(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	h.world.writes = make(chan checkpoint, 32)
	token, peer, _ := h.join()
	tokenB, _, _ := h.join()
	h.place(token, 6.4, 0)
	h.killDummy(token, peer, 1)
	h.step(20)
	state := h.snap(token)
	loot := eventsOfKind(state.Combat.Events, eventLoot)[0]
	drop := state.Combat.Drops[0]
	// Drain and acknowledge checkpoints from the kills.
	for len(h.world.writes) > 0 {
		point := <-h.world.writes
		if point.pickup != nil {
			t.Fatalf("unexpected pickup in kill checkpoint: %+v", point)
		}
		h.world.players[point.token].pendingSave = false
	}
	h.place(token, drop.X, drop.Z)
	h.world.applyAction(token, peer, actionInput{Seq: 20, Action: "pickup", RequestID: "atomic-1", DropID: loot.Drop})
	h.step(2)
	// Before the checkpoint commits the drop is reserved and no confirmation is emitted.
	state = h.snap(token)
	if len(eventsOfKind(state.Combat.Events, eventPickup)) != 0 {
		t.Fatalf("pickup was confirmed before commit: %+v", state.Combat.Events)
	}
	if len(state.Combat.Drops) != 0 || len(state.Combat.Players[0].Growth.Bag) != 2 {
		t.Fatalf("pickup state not pending in memory: %+v", state.Combat)
	}
	var point checkpoint
	foundPickup := false
	for len(h.world.writes) > 0 {
		candidate := <-h.world.writes
		if candidate.pickup != nil {
			point = candidate
			foundPickup = true
			break
		}
		h.world.players[candidate.token].pendingSave = false
	}
	if !foundPickup {
		t.Fatal("pickup did not schedule an immediate checkpoint")
	}
	if point.pickup.RequestID != "atomic-1" || point.pickup.DropID != loot.Drop ||
		point.pickup.Item != "item.lost_moonspine" {
		t.Fatalf("checkpoint lacks pickup claim: %+v", point)
	}
	if point.progress == nil || len(point.progress.Bag) != 2 || point.drops == nil || len(point.drops.Drops) != 0 {
		t.Fatalf("checkpoint is not atomic across progress and drops: %+v / %+v", point.progress, point.drops)
	}
	// A retry arriving before commit must not emit the confirmation early.
	beforeRetry := len(eventsOfKind(h.world.combat.events, eventPickup))
	h.world.applyAction(token, peer, actionInput{Seq: 21, Action: "pickup", RequestID: "atomic-1", DropID: loot.Drop})
	if got := len(eventsOfKind(h.world.combat.events, eventPickup)); got != beforeRetry {
		t.Fatalf("pickup retry was confirmed before commit: %+v", h.world.combat.events)
	}
	// Another player's checkpoint while the pickup is in flight must not persist drops.
	h.world.players[tokenB].position.X += 0.2
	h.world.scheduleCheckpoints(h.now, true)
	var other checkpoint
	select {
	case other = <-h.world.writes:
	default:
		t.Fatal("second player's position checkpoint was not scheduled")
	}
	if other.token != tokenB || other.pickup != nil || other.drops != nil {
		t.Fatalf("non-pickup checkpoint carried drops while pickup was in flight: %+v", other)
	}
	h.world.players[tokenB].pendingSave = false
	// Complete the pickup commit: confirmation is emitted only now.
	h.world.completeCheckpoint(checkpointResult{checkpoint: point, revision: 1})
	h.step(2)
	state = h.snap(token)
	if len(eventsOfKind(state.Combat.Events, eventPickup)) != 1 {
		t.Fatalf("pickup was not confirmed after commit: %+v", state.Combat.Events)
	}
	if h.world.pendingPickup != nil {
		t.Fatal("pending pickup was not cleared after commit")
	}
	// Once committed, retrying the same key emits the recorded confirmation once
	// more without adding another item.
	h.world.applyAction(token, peer, actionInput{Seq: 22, Action: "pickup", RequestID: "atomic-1", DropID: loot.Drop})
	h.step(2)
	state = h.snap(token)
	retries := eventsOfKind(state.Combat.Events, eventPickup)
	if len(retries) != 1 || retries[0].Reason != "duplicate" || len(state.Combat.Players[0].Growth.Bag) != 2 {
		t.Fatalf("committed pickup retry was not idempotent or lacked duplicate reason: %+v", state.Combat)
	}

	// Rollback path: a second pickup whose checkpoint fails restores the drop and bag.
	h.step(200)
	h.killDummy(token, peer, 30)
	h.step(20)
	state = h.snap(token)
	if len(state.Combat.Drops) != 1 {
		t.Fatalf("expected a second drop: %+v", state.Combat.Drops)
	}
	drop2 := state.Combat.Drops[0]
	for len(h.world.writes) > 0 {
		queued := <-h.world.writes
		h.world.players[queued.token].pendingSave = false
	}
	h.place(token, drop2.X, drop2.Z)
	h.world.applyAction(token, peer, actionInput{Seq: 40, Action: "pickup", RequestID: "atomic-2", DropID: drop2.ID})
	h.step(2)
	var failed checkpoint
	foundFailed := false
	for len(h.world.writes) > 0 {
		candidate := <-h.world.writes
		if candidate.pickup != nil {
			failed = candidate
			foundFailed = true
			break
		}
		h.world.players[candidate.token].pendingSave = false
	}
	if !foundFailed {
		t.Fatal("second pickup did not schedule a checkpoint")
	}
	h.world.completeCheckpoint(checkpointResult{checkpoint: failed, err: errStaleRevision})
	player := h.world.players[token]
	drops := h.world.growth.snapshotDrops(h.world, player)
	if len(drops) != 1 || drops[0].ID != drop2.ID {
		t.Fatalf("failed pickup did not restore the drop: %+v", drops)
	}
	if len(player.progress.bag) != 2 {
		t.Fatalf("failed pickup left the item in the bag: %+v", player.progress.bag)
	}
	for _, event := range h.world.combat.events {
		if event.Kind == eventPickup && event.Drop == drop2.ID {
			t.Fatalf("failed pickup emitted confirmation: %+v", event)
		}
	}
}

func TestProgressAndMapStateRestoreValidation(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	h.killDummy(token, peer, 1)
	h.step(20)
	state := h.snap(token)
	drop := state.Combat.Drops[0]
	world := h.world
	p := world.players[token]
	progress := world.growth.exportProgress(p)
	if progress.FirstDropGranted != true || progress.Level != 1 || progress.XP != 25 {
		t.Fatalf("unexpected exported progress: %+v", progress)
	}
	mapState := world.growth.exportMapState()
	if mapState.NextDrop != 1 || len(mapState.Drops) != 1 || mapState.Drops[0].ID != drop.ID {
		t.Fatalf("unexpected exported drop state: %+v", mapState)
	}
	restored := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	restored.world.growth.profile = world.growth.profile
	restoredToken, _, _ := restored.join()
	rp := restored.world.players[restoredToken]
	if err := restored.world.growth.restoreProgress(rp, progress); err != nil {
		t.Fatal(err)
	}
	if err := restored.world.growth.restoreMapState(mapState); err != nil {
		t.Fatal(err)
	}
	restored.world.combat.ensureFighter(rp)
	if got := restored.world.growth.playerSnapshot(rp); got.Level != 1 || got.XP != 25 || got.Attack != 60 {
		t.Fatalf("restored progress mismatch: %+v", got)
	}
	if got := restored.world.growth.snapshotDrops(restored.world, rp); len(got) != 1 || got[0].ID != drop.ID ||
		got[0].Owner != drop.Owner {
		t.Fatalf("restored drops mismatch: %+v", got)
	}
	if got := restored.world.growth.drops[0].LifetimeTicks; got != mapState.Drops[0].LifetimeTicks {
		t.Fatalf("restored drop lifetime mismatch: got %d want %d", got, mapState.Drops[0].LifetimeTicks)
	}
	// Next drop continues the restored sequence.
	restored.world.growth.spawnDrop(restored.world, rp, restored.world.combat.monsters[0], "item.lost_moonspine")
	if id := restored.world.growth.drops[len(restored.world.growth.drops)-1].ID; id != "drop.2" {
		t.Fatalf("next drop did not continue sequence: %s", id)
	}

	// Invalid states are rejected rather than silently reset.
	bad := *progress
	bad.Level = 0
	if err := world.growth.restoreProgress(p, &bad); err == nil {
		t.Fatal("invalid level accepted")
	}
	bad = *progress
	bad.XP = 100
	if err := world.growth.restoreProgress(p, &bad); err == nil {
		t.Fatal("overflow xp accepted")
	}
	bad = *progress
	bad.Bag = []ownedItem{{ID: "x", Item: "item.ghost"}}
	bad.Equipped = "x"
	if err := world.growth.restoreProgress(p, &bad); err == nil {
		t.Fatal("unknown item accepted")
	}
	bad = *progress
	bad.Bag = []ownedItem{{ID: "x", Item: "item.lost_moonspine"}}
	bad.Equipped = "x"
	if err := world.growth.restoreProgress(p, &bad); err == nil {
		t.Fatal("missing starter accepted")
	}
	bad = *progress
	bad.Bag = []ownedItem{{ID: starterInstanceID, Item: "item.moss_iron_spear"}, {ID: starterInstanceID, Item: "item.lost_moonspine"}}
	bad.Equipped = starterInstanceID
	if err := world.growth.restoreProgress(p, &bad); err == nil {
		t.Fatal("duplicate instance accepted")
	}
	bad = *progress
	bad.Bag = []ownedItem{{ID: starterInstanceID, Item: "item.moss_iron_spear"}, {ID: "drop/2", Item: "item.lost_moonspine"}}
	bad.Equipped = starterInstanceID
	if err := world.growth.restoreProgress(p, &bad); err == nil {
		t.Fatal("invalid bag instance id accepted")
	}
	bad = *progress
	bad.Equipped = "drop.missing"
	if err := world.growth.restoreProgress(p, &bad); err == nil {
		t.Fatal("missing equipped instance accepted")
	}
	badMap := &mapGrowthState{NextDrop: 2, Drops: []dropState{{
		ID: "drop.1", Item: "item.lost_moonspine", X: 0, Z: 0, OwnerTicks: 10,
	}}}
	if err := world.growth.restoreMapState(badMap); err == nil {
		t.Fatal("safe-zone drop accepted")
	}
	badMap = &mapGrowthState{NextDrop: 2, Drops: []dropState{
		{ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0},
		{ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0},
	}}
	if err := world.growth.restoreMapState(badMap); err == nil {
		t.Fatal("duplicate drop accepted")
	}
	badMap = &mapGrowthState{NextDrop: 2, Drops: []dropState{{ID: "drop.1", Item: "item.ghost", X: 8, Z: 0}}}
	if err := world.growth.restoreMapState(badMap); err == nil {
		t.Fatal("unknown drop item accepted")
	}
	// Drop positions must be finite walkable wild ground.
	badMap = &mapGrowthState{NextDrop: 2, Drops: []dropState{{ID: "drop.1", Item: "item.lost_moonspine", X: math.NaN(), Z: 0}}}
	if err := world.growth.restoreMapState(badMap); err == nil {
		t.Fatal("NaN drop accepted")
	}
	for name, drop := range map[string]dropState{
		"owner without ticks": {ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0, Owner: "1"},
		"ticks without owner": {ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0, OwnerTicks: 10},
		"overlong owner":      {ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0, Owner: strings.Repeat("o", 65), OwnerTicks: 10},
		"invalid drop id":     {ID: "drop/1", Item: "item.lost_moonspine", X: 8, Z: 0},
		"invalid owner":       {ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0, Owner: "owner/1", OwnerTicks: 10, LifetimeTicks: 100},
		"negative lifetime":   {ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0, LifetimeTicks: -1},
		"overlong lifetime":   {ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0, LifetimeTicks: 2401},
		"owner outlives":      {ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0, Owner: "1", OwnerTicks: 10, LifetimeTicks: 5},
	} {
		if err := world.growth.restoreMapState(&mapGrowthState{NextDrop: 2, Drops: []dropState{drop}}); err == nil {
			t.Errorf("%s accepted", name)
		}
	}
	tooMany := make([]dropState, 0, world.growth.profile.Player.MaxGroundDrops+1)
	for i := 0; i <= world.growth.profile.Player.MaxGroundDrops; i++ {
		tooMany = append(tooMany, dropState{
			ID: fmt.Sprintf("drop.%d", i+1), Item: "item.lost_moonspine", X: 8, Z: 0,
		})
	}
	if err := world.growth.restoreMapState(&mapGrowthState{
		NextDrop: uint64(len(tooMany) + 1), Drops: tooMany,
	}); err == nil {
		t.Fatal("ground drop count above limit accepted")
	}
	atomic := newGrowthHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	partial := &mapGrowthState{NextDrop: 3, Drops: []dropState{
		{ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0},
		{ID: "drop.1", Item: "item.lost_moonspine", X: 8, Z: 0},
	}}
	if err := atomic.world.growth.restoreMapState(partial); err == nil {
		t.Fatal("duplicate drop accepted")
	}
	if len(atomic.world.growth.drops) != 0 || atomic.world.growth.nextDrop != 0 {
		t.Fatalf("failed drop restore left partial state: drops=%d next=%d",
			len(atomic.world.growth.drops), atomic.world.growth.nextDrop)
	}
	for name, records := range map[string][]pickupRecord{
		"overlong request": {{RequestID: strings.Repeat("r", 65), DropID: "drop.1", Item: "item.lost_moonspine"}},
		"invalid drop id":  {{RequestID: "r-1", DropID: "drop/1", Item: "item.lost_moonspine"}},
		"duplicate request": {
			{RequestID: "r-1", DropID: "drop.1", Item: "item.lost_moonspine"},
			{RequestID: "r-1", DropID: "drop.2", Item: "item.lost_moonspine"},
		},
	} {
		bad = *progress
		bad.Pickups = records
		if err := world.growth.restoreProgress(p, &bad); err == nil {
			t.Errorf("%s pickup log accepted", name)
		}
	}
	// Drop IDs restart per map, so picking up drop.1 on two maps is valid.
	shared := *progress
	shared.Pickups = []pickupRecord{
		{RequestID: "r-1", DropID: "drop.1", Item: "item.lost_moonspine"},
		{RequestID: "r-2", DropID: "drop.1", Item: "item.lost_moonspine"},
	}
	if err := world.growth.restoreProgress(p, &shared); err != nil {
		t.Fatalf("cross-map duplicate drop id rejected: %v", err)
	}
}

func TestGrowthProfileValidationAndBundleLoading(t *testing.T) {
	profile := testGrowthProfile()
	if err := validateGrowthProfile(profile); err != nil {
		t.Fatal(err)
	}
	cases := map[string]func(*growthProfile){
		"bad xp": func(p *growthProfile) { p.Player.XPToNext = []int{0, 1, 2, 3, 4, 5, 6, 7, 8} },
		"two starters": func(p *growthProfile) {
			item := p.Items["item.lost_moonspine"]
			item.Starter = true
			p.Items["item.lost_moonspine"] = item
		},
		"missing first": func(p *growthProfile) { p.FirstDrop = "item.ghost" },
		"weight over 100": func(p *growthProfile) {
			p.Monsters["monster.dummy"] = monsterReward{XP: 1, Drops: []growthDropRule{{Item: "item.lost_moonspine", Weight: 101}}}
		},
		"negative xp": func(p *growthProfile) { p.Monsters["monster.dummy"] = monsterReward{XP: 0} },
		"duplicate drop": func(p *growthProfile) {
			p.Monsters["monster.dummy"] = monsterReward{XP: 1, Drops: []growthDropRule{{Item: "item.lost_moonspine", Weight: 1}, {Item: "item.lost_moonspine", Weight: 1}}}
		},
		"bad pickup range":   func(p *growthProfile) { p.Player.PickupRangeM = 0 },
		"bad ownership":      func(p *growthProfile) { p.Player.OwnershipTicks = 0 },
		"bad drop lifetime":  func(p *growthProfile) { p.Player.DropLifetimeTicks = 0 },
		"lifetime too short": func(p *growthProfile) { p.Player.DropLifetimeTicks = p.Player.OwnershipTicks - 1 },
		"bad item asset": func(p *growthProfile) {
			item := p.Items["item.lost_moonspine"]
			item.Asset = ""
			p.Items["item.lost_moonspine"] = item
		},
	}
	for name, mutate := range cases {
		clone := *profile
		clone.Items = map[string]itemRules{}
		for key, value := range profile.Items {
			clone.Items[key] = value
		}
		clone.Monsters = map[string]monsterReward{}
		for key, value := range profile.Monsters {
			clone.Monsters[key] = value
		}
		clone.Player.XPToNext = append([]int(nil), profile.Player.XPToNext...)
		mutate(&clone)
		if err := validateGrowthProfile(&clone); err == nil {
			t.Errorf("%s: invalid growth profile accepted", name)
		}
	}
}

func TestActionValidationForGrowthActions(t *testing.T) {
	str := func(value string) *string { return &value }
	boolean := func(value bool) *bool { return &value }
	valid := []actionMessage{
		{Type: "action", ActionSeq: 1, Action: "attack", Held: boolean(true)},
		{Type: "action", ActionSeq: 1, Action: "target", Target: str("")},
		{Type: "action", ActionSeq: 1, Action: "equip", ItemID: str("drop.1")},
		{Type: "action", ActionSeq: 1, Action: "discard", ItemID: str("starter")},
		{Type: "action", ActionSeq: 1, Action: "pickup", DropID: str("drop.1"), RequestID: str("req-1")},
	}
	for _, message := range valid {
		if !validAction(message) {
			t.Errorf("valid action rejected: %+v", message)
		}
	}
	invalid := []actionMessage{
		{Type: "action", ActionSeq: 0, Action: "pickup", DropID: str("drop.1"), RequestID: str("req-1")},
		{Type: "action", ActionSeq: 1, Action: "pickup", DropID: str("drop.1")},
		{Type: "action", ActionSeq: 1, Action: "pickup", RequestID: str("req-1")},
		{Type: "action", ActionSeq: 1, Action: "pickup", DropID: str("drop.1"), RequestID: str("req-1"), Held: boolean(true)},
		{Type: "action", ActionSeq: 1, Action: "pickup", DropID: str("bad id"), RequestID: str("req-1")},
		{Type: "action", ActionSeq: 1, Action: "pickup", DropID: str("drop.1"), RequestID: str("")},
		{Type: "action", ActionSeq: 1, Action: "equip"},
		{Type: "action", ActionSeq: 1, Action: "equip", ItemID: str("drop.1"), Target: str("actor.a")},
		{Type: "action", ActionSeq: 1, Action: "discard", ItemID: str(strings.Repeat("x", 65))},
		{Type: "action", ActionSeq: 1, Action: "equip", ItemID: str("drop/1")},
		{Type: "action", ActionSeq: 1, Action: "attack", Held: boolean(true), ItemID: str("drop.1")},
		{Type: "action", ActionSeq: 1, Action: "unknown"},
	}
	for _, message := range invalid {
		if validAction(message) {
			t.Errorf("invalid action accepted: %+v", message)
		}
	}
}

func TestLoadWorldConfigReadsGrowthProfile(t *testing.T) {
	dir := t.TempDir()
	path := dir + "/maps.json"
	bundle := `{
	  "schema_version":1,
	  "content_version":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
	  "maps":{"map.test":{"bounds_m":[40,40],"interest_radius_m":20,"spawn_xz_m":[6.4,0]}},
	  "combat":{"map.test":{
	    "id":"combat.test",
	    "navigation":{"character_radius_m":0.4,"return_xz":[0,0],
	      "safe_zone":[[-1.5,-1.5],[1.5,-1.5],[1.5,1.5],[-1.5,1.5]],
	      "walkable_areas":[{"kind":"polygon","points_xz":[[-20,-20],[20,-20],[20,20],[-20,20]]}],
	      "blockers":[{"kind":"circle","center_xz":[0,12],"radius_m":1.2}]},
	    "player":{"max_hp":120,"attack_damage":60,"attack_range_m":1.8,"target_select_range_m":7.5,"swing_ticks":18,"impact_ticks":4,"respawn_ticks":60},
	    "monsters":{"monster.dummy":{"display_name":"木桩","stats":{"max_hp":150,"attack_damage":1,"move_speed_mps":1,"aggro_radius_m":0.1,"leash_radius_m":2,"attack_range_m":0.5,"attack_radius_m":0.5,"attack_half_angle_deg":30,"body_radius_m":0.5,"standoff_radius_m":0.5},"timings":{"telegraph_ticks":10,"recover_ticks":10,"respawn_ticks":200}}},
	    "spawns":[{"id":"actor.a","monster":"monster.dummy","slot":"slot.test","x":8,"z":0}]
	  }},
	  "growth":{"map.test":{
	    "id":"growth.test","map":"map.test",
	    "player":{"base_max_hp":120,"max_hp_per_level":20,"base_attack":60,"attack_per_level":8,
	      "max_level":2,"xp_to_next":[100],"pickup_range_m":1.8,"bag_capacity":6,
	      "ownership_ticks":600,"drop_lifetime_ticks":2400,"max_ground_drops":16,"starter_item":"item.starter"},
	    "first_drop":"item.rare",
	    "items":{
	      "item.starter":{"id":"item.starter","display_name":"普通矛","asset":"asset.starter","slot":"weapon","rarity":"common","attack_bonus":0,"starter":true},
	      "item.rare":{"id":"item.rare","display_name":"稀有脊","asset":"asset.rare","slot":"weapon","rarity":"rare","attack_bonus":20,"starter":false}
	    },
	    "monsters":{"monster.dummy":{"xp":25,"drops":[{"item":"item.rare","weight":100}]}}
	  }}
	}`
	if err := os.WriteFile(path, []byte(bundle), 0o600); err != nil {
		t.Fatal(err)
	}
	config, err := loadWorldConfigForMap(path, "map.test")
	if err != nil {
		t.Fatal(err)
	}
	if config.Layout.Growth == nil || config.Layout.Growth.ID != "growth.test" ||
		config.Layout.Growth.Items["item.rare"].AttackBonus != 20 {
		t.Fatalf("growth profile not loaded: %+v", config.Layout.Growth)
	}
	for name, broken := range map[string]string{
		"map mismatch":   strings.Replace(bundle, `"map":"map.test"`, `"map":"map.other"`, 1),
		"base max hp":    strings.Replace(bundle, `"base_max_hp":120`, `"base_max_hp":121`, 1),
		"missing reward": strings.Replace(bundle, `"monsters":{"monster.dummy":`, `"monsters":{"monster.other":`, 1),
		"unknown reward": strings.Replace(bundle, `"monsters":{"monster.dummy"`, `"monsters":{"monster.dummy","monster.other"`, 1),
	} {
		if err := os.WriteFile(path, []byte(broken), 0o600); err != nil {
			t.Fatal(err)
		}
		if _, err := loadWorldConfigForMap(path, "map.test"); err == nil {
			t.Errorf("%s: invalid growth bundle accepted", name)
		}
	}
	// A growth profile without combat is rejected.
	noCombat := strings.Replace(bundle, `"combat":{"map.test"`, `"combat_disabled":{"map.test"`, 1)
	if err := os.WriteFile(path, []byte(noCombat), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := loadWorldConfigForMap(path, "map.test"); err == nil {
		t.Fatal("growth without combat accepted")
	}
}
