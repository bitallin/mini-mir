package main

import (
	"math/rand"
	"testing"
	"time"
)

func TestInterestScopesPlayersMonstersDropsAndEvents(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 3.6, Z: 0}})
	layout.InterestRadiusM = 4
	layout.Growth = testGrowthProfile()
	world := newInstance(layout)
	world.growth.rng = rand.New(rand.NewSource(3))
	harness := &combatHarness{t: t, world: world, now: time.Now()}
	tokenA, peerA, joinedA := harness.join()
	tokenB, _, joinedB := harness.join()
	tokenC, peerC, joinedC := harness.join()
	idA, idB, idC := joinedA.SelfID, joinedB.SelfID, joinedC.SelfID
	harness.place(tokenA, 2.4, 0)
	harness.place(tokenB, 2.4, 1.5)
	harness.place(tokenC, 14, 14)
	harness.killDummy(tokenA, peerA, 1)
	harness.step(2)
	if len(eventsOfKind(harness.snap(tokenA).Combat.Events, eventLoot)) == 0 {
		t.Fatal("killer did not receive loot")
	}

	near := harness.snap(tokenB)
	far := harness.snap(tokenC)
	if len(near.Combat.Players) != 2 || len(far.Combat.Players) != 1 || far.Combat.Players[0].ID != idC {
		t.Fatalf("interest did not scope players: near=%+v far=%+v", near.Combat.Players, far.Combat.Players)
	}
	if len(near.Players) != 2 || len(far.Players) != 1 || far.Players[0].ID != idC {
		t.Fatalf("position snapshot leaked far players: near=%+v far=%+v", near.Players, far.Players)
	}
	if len(near.Combat.Drops) != 1 || len(far.Combat.Drops) != 0 {
		t.Fatalf("drop visibility mismatch: near=%+v far=%+v", near.Combat.Drops, far.Combat.Drops)
	}
	if len(far.Combat.Monsters) != 0 {
		t.Fatalf("far viewer saw the encounter: %+v", far.Combat.Monsters)
	}
	if len(eventsOfKind(far.Combat.Events, eventHit)) != 0 || len(eventsOfKind(far.Combat.Events, eventDeath)) != 0 ||
		len(eventsOfKind(far.Combat.Events, eventLoot)) != 0 || len(eventsOfKind(far.Combat.Events, eventXP)) != 0 {
		t.Fatalf("far viewer received nearby combat events: %+v", far.Combat.Events)
	}
	// Baselines never replay old events, even within the interest radius.
	peerC.cancel()
	rejoined, code := world.attachWithCreation(newTestPeer(t), tokenC, false, harness.now.Add(4*tickPeriod))
	if code != "" {
		t.Fatal(code)
	}
	if rejoined.Baseline.Combat == nil || len(rejoined.Baseline.Combat.Events) != 0 {
		t.Fatalf("baseline replayed events: %+v", rejoined.Baseline.Combat)
	}
	if len(rejoined.Baseline.Combat.Players) != 1 || rejoined.Baseline.Combat.Players[0].ID != idC {
		t.Fatalf("baseline ignored interest radius: %+v", rejoined.Baseline.Combat.Players)
	}

	// Denied feedback is private to the player who triggered it.
	harness.world.applyAction(tokenA, peerA, actionInput{Seq: 9, Action: "discard", ItemID: starterInstanceID})
	harness.step(2)
	aEvents := harness.snap(tokenA).Combat.Events
	bEvents := harness.snap(tokenB).Combat.Events
	if len(eventsOfKind(aEvents, eventDenied)) != 1 || len(eventsOfKind(bEvents, eventDenied)) != 0 {
		t.Fatalf("denied event privacy mismatch: a=%+v b=%+v", aEvents, bEvents)
	}
	_ = idA
	_ = idB
}

func TestMapEdgeCameraInterest(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: -17}})
	layout.Bounds = [2]float64{96, 72}
	layout.Growth = testGrowthProfile()
	w := newInstance(layout)
	h := &combatHarness{t: t, world: w, now: time.Now()}
	viewer, _, _ := h.join()
	peer, _, _ := h.join()
	// Two cells apart, 24 m away along the map's inward axis.
	h.place(viewer, -41, 0)
	h.place(peer, -17, 0)
	w.growth.drops = []*groundDrop{{dropState{ID: "item.1", X: -17}}}
	edge := w.snapshotFor(w.players[viewer])
	if len(edge.Players) != 2 || len(edge.Combat.Monsters) != 1 || len(edge.Combat.Drops) != 1 {
		t.Fatalf("edge camera lost a visible target: %+v %+v", edge.Players, edge.Combat)
	}
	h.place(viewer, 7, 0)
	center := w.snapshotFor(w.players[viewer])
	if len(center.Players) != 1 || len(center.Combat.Monsters) != 0 || len(center.Combat.Drops) != 0 {
		t.Fatal("interior camera should retain the map's normal interest radius")
	}
}
