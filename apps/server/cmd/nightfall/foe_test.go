package main

import "testing"

func TestPursuitAndLockedMeteor(t *testing.T) {
	d := arena()
	d.enableClasses()
	a, b := &d.players[0], &d.players[1]
	a.X, a.Z = -1.4, eliteZ
	d.damage[0] = 20
	d.rest = 2
	d.step([2]intent{})
	if d.foe.X >= eliteX || d.focus != 1 {
		t.Fatal("ignored distant threat")
	}
	d.step([2]intent{})
	d.step([2]intent{})
	e := d.foe
	if e.Skill != "meteor" || e.CastX != a.X || d.warning != 20 {
		t.Fatal(e)
	}
	origin := e.point
	b.X, b.Z = a.X, a.Z
	for range 20 {
		d.step([2]intent{{Seq: a.Tick + 1, DZ: 1}, {}})
	}
	if e.point != origin || a.HP != 120 || a.Result != "dodge" || b.HP != 72 {
		t.Fatal("moved telegraph or shared result", a, b)
	}
	a.HP = 0
	d.step([2]intent{})
	if d.focus != 2 {
		t.Fatal("chased a dead player")
	}
}

func TestCrownPhaseAndRing(t *testing.T) {
	d := classes()
	d.challenge()
	a, b := &d.players[0], &d.players[1]
	d.rest = 0
	d.step([2]intent{})
	d.hp = crownHP / 2
	d.step([2]intent{})
	if d.foe.Phase != 2 || d.foe.Skill != "meteor" || d.warning != 19 {
		t.Fatal("phase interrupted a cast")
	}
	for d.warning > 0 {
		d.step([2]intent{})
	}
	d.rest = 0
	d.step([2]intent{})
	e := d.foe
	if e.Skill != "ring" || d.warning != 22 || e.CastX != e.X || e.CastZ != e.Z {
		t.Fatal(e)
	}
	a.HP, b.HP = 120, 120
	e.CastX, e.CastZ = 0, 0
	a.X, a.Z, b.X, b.Z = e.Inner-.01, 0, e.Radius+.01, 0
	d.impact()
	if a.HP != 120 || b.HP != 120 {
		t.Fatal("unsafe gap")
	}
	a.Field.Ward = 3
	a.X, b.X = e.Inner, e.Radius
	d.impact()
	if a.HP != 88 || b.HP != 56 {
		t.Fatal("ring edge or ward", a, b)
	}
}

func TestBossGateClaimAndRestart(t *testing.T) {
	d := classes()
	a, b := &d.players[0], &d.players[1]
	challenge := func(seq uint64) { d.step([2]intent{{Seq: seq, Action: "challenge"}, {}}) }
	challenge(1)
	if d.foe.Boss {
		t.Fatal("skipped hunt")
	}
	a.Field.Pack, b.Field.Pack = nil, nil
	d.hp, d.damage = 0, [2]int{400, 200}
	d.finish()
	challenge(2)
	if d.foe.Boss || d.pending == nil {
		t.Fatal("skipped drop")
	}
	a.X, a.Z = eliteX, eliteZ
	d.step([2]intent{{Seq: 3, Action: "pickup", DropID: d.dropID}, {}})
	challenge(2)
	if d.foe.Boss {
		t.Fatal("replayed challenge")
	}
	challenge(4)
	if !d.foe.Boss || a.EnemyHP != crownHP || a.HP != 120 || !a.Field.Locked || !a.Upgraded || d.damage != [2]int{} {
		t.Fatal("bad encounter reset")
	}
	d.hp, d.damage = 20, [2]int{1000, 780}
	d.foe.point = point{-1, .1}
	d.warning, d.foe.Skill = 1, "meteor"
	a.X, a.Z, d.foe.CastX, d.foe.CastZ = .2, .1, .2, .1
	d.step([2]intent{{Seq: 5, Action: "fire"}, {}})
	if a.HP != 120 || d.warning != 0 || d.owner != 2 || d.pending == nil || d.pending.Kind != "crown" {
		t.Fatal("killing hit or claim priority")
	}
	state := d.snapshot()
	restored := newDuo()
	if err := restored.restore(state); err != nil {
		t.Fatal(err)
	}
	restored.enableClasses()
	if restored.foe.point != d.foe.point || !restored.foe.Boss || restored.view(0).EliteMax != crownHP {
		t.Fatal("lost ground position or encounter")
	}
	id := restored.dropID
	claim := intent{Seq: 1, Action: "pickup", DropID: id}
	restored.step([2]intent{claim, claim})
	p := &restored.players[1]
	if !p.Cleared || !p.Upgraded || p.Field.Bag.Equipped != id || p.Field.Attack != 100+d.pending.Edge || p.Field.Bag.Items[1] != *d.pending || len(restored.players[0].Field.Bag.Items) != 2 {
		t.Fatal("bad pickup")
	}
	restored.step([2]intent{{Seq: 2, Action: "challenge"}, {}})
	if !p.Cleared {
		t.Fatal("farmed same boss twice")
	}
	restored.step([2]intent{{Seq: 3, Action: "retry"}, {}})
	if p.Round != 2 || restored.foe.Boss || p.Field.Pack == nil || p.Field.Bag.Equipped != id {
		t.Fatal("bad rematch")
	}
	if err := newDuo().restore(restored.snapshot()); err != nil {
		t.Fatal(err)
	}
	for _, bad := range []func(*partySave){
		func(s *partySave) { s.Spot = nil },
		func(s *partySave) { s.Spot = &point{X: 400} },
		func(s *partySave) { s.Damage[0]-- },
		func(s *partySave) { s.Ground = &weapon{Kind: "crown", ID: id, Bonus: 39} },
	} {
		s := state
		bad(&s)
		if newDuo().restore(s) == nil {
			t.Fatal("invalid pending crown accepted")
		}
	}
}

// Class saves made before pursuit used a fixed drop point and no Spot field.
func TestLegacyClassDropAndFullBags(t *testing.T) {
	d := classes()
	old := d.snapshot()
	old.Ground = &weapon{ID: "before", Kind: "moon", Bonus: 33}
	old.Damage = [2]int{400, 200}
	old.Owner = 1
	loaded := newDuo()
	if err := loaded.restore(old); err != nil {
		t.Fatal(err)
	}
	loaded.enableClasses()
	if loaded.foe.point != (point{eliteX, eliteZ}) || !loaded.players[0].Loot || loaded.foe.Boss {
		t.Fatal("legacy placement")
	}
	loaded.players[0].X, loaded.players[0].Z = eliteX, eliteZ
	loaded.step([2]intent{{Seq: 1, Action: "pickup", DropID: "before"}, {}})
	if !loaded.players[0].Cleared || loaded.players[0].Field.Attack != 93 {
		t.Fatal("legacy claim")
	}
	loaded.challenge()
	for i := range loaded.players {
		p := &loaded.players[i]
		for len(p.Field.Bag.Items) < capacity {
			tag := string(rune('a' + i*capacity + len(p.Field.Bag.Items)))
			if !p.collect(weapon{ID: tag, Kind: "moon", Bonus: 34}) {
				t.Fatal("fill bag")
			}
		}
	}
	loaded.hp = 0
	loaded.finish()
	if !loaded.players[0].Cleared || loaded.pending != nil || loaded.owner != 0 {
		t.Fatal("unclaimable drop")
	}
}
