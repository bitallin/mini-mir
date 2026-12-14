package main

import "testing"

func TestRelicUnlockAndCombat(t *testing.T) {
	d := classes()
	a, b := &d.players[0], &d.players[1]
	for i := 1; i <= 6; i++ {
		a.rewardHound()
		if len(a.Field.Bag.Relics) != i/3 {
			t.Fatalf("wave reward at kill %d", i)
		}
	}
	d.hp = 0
	d.damage = [2]int{380, 220}
	d.finish()
	if _, ok := b.Field.Bag.Relics["amulet"]; !ok {
		t.Fatal("second seat did not receive amulet")
	}
	d.challenge()
	d.hp = 0
	d.damage = [2]int{1000, 800}
	d.finish()
	if len(a.Field.Bag.Relics) != 4 || a.Field.Defense != 0 || a.Field.Attack != 68 {
		t.Fatal("unlock or automatic stats")
	}
	if a.work(intent{Action: "wear_all", Order: 1}) {
		t.Fatal("changed gear during loot")
	}
	w := *d.pending
	a.X, a.Z = d.center()
	d.step([2]intent{{Seq: 1, Action: "pickup", DropID: d.dropID}, {}})
	if !a.Cleared {
		t.Fatal("missing crown claim")
	}
	d.step([2]intent{{Seq: 2, Action: "wear_all", Order: 1}, {}})
	f := a.Field
	if f.Attack != 125+w.Edge || f.Defense != 19+w.Guard || f.Power != 822+5*w.Edge+3*w.Guard+w.Spirit || b.Field.Defense != 0 {
		t.Fatal("wrong full gear stats", f)
	}
	a.equip("starter")
	a.hurt(40)
	if a.HP != 108 {
		t.Fatal("40 damage should mitigate to 32", a.HP)
	}
	f.Ward = 10
	a.hurt(64)
	if a.HP != 82 {
		t.Fatal("52 damage before ward", a.HP)
	}
	a.equip(w.ID)
	d.step([2]intent{{Seq: 3, Action: "retry"}, {}})
	if a.Field.Attack != 125+w.Edge || a.Field.Defense != 19+w.Guard || a.Field.Spirit != w.Spirit || a.Field.SetCount != 4 || a.Field.Ward != 0 {
		t.Fatal("rematch lost gear")
	}
	if !a.equip("starter") || a.Field.Attack != 85 || a.Field.Defense != 19 || a.Field.Spirit != 0 {
		t.Fatal("weapon changed relics")
	}
	a.rewardHound()
	a.rewardHound()
	if a.Field.Attack != 93 || a.Field.Defense != 19 || a.Field.Power != 682 {
		t.Fatal("level stats", a.Field)
	}
	a.Field.Pack, b.Field.Pack = nil, nil
	a.X, a.Z = eliteX-1.4, eliteZ
	a.Swing = swingPeriod - 3
	d.step([2]intent{})
	if d.damage[0] != 93 {
		t.Fatal("real melee did not use relic attack", d.damage)
	}
}

func TestRelicOwnershipOrdersAndSnapshots(t *testing.T) {
	d := classes()
	a := &d.players[0]
	bag := a.Field.Bag
	bag.Gold = 200
	cmd := func(action, id string, order int) bool {
		return a.work(intent{Action: action, ItemID: id, Order: order})
	}
	if cmd("wear", "helm", 1) || cmd("wear_all", "", 1) || cmd("temper", "ring", 1) {
		t.Fatal("unowned")
	}
	a.Field.unlock("helm")
	a.Field.Locked = true
	if cmd("wear", "helm", 1) {
		t.Fatal("in combat")
	}
	a.Field.Locked = false
	if !cmd("temper", "helm", 1) || a.Field.Defense != 0 || bag.Gold != 170 {
		t.Fatal("unworn stats")
	}
	if cmd("temper", "helm", 1) || !cmd("wear", "helm", 2) || cmd("wear", "helm", 3) || a.Field.Defense != 8 {
		t.Fatal("replay or wear")
	}
	before := d.snapshot()
	if !cmd("remove", "helm", 3) || a.Field.Defense != 0 || !before.Players[0].Bag.Relics["helm"].Worn {
		t.Fatal("snapshot shared gear")
	}
	a.Field.unlock("helm")
	if !cmd("temper", "helm", 4) || !cmd("temper", "helm", 5) || cmd("temper", "helm", 6) || bag.Gold != 20 {
		t.Fatal("duplicate unlock or cap")
	}
	a.Field.unlock("armor")
	if cmd("temper", "armor", 6) || cmd("salvage", "helm", 6) {
		t.Fatal("insufficient gold or recycled bound item")
	}
	copy := newDuo()
	if err := copy.restore(before); err != nil {
		t.Fatal(err)
	}
	copy.enableClasses()
	if copy.players[0].Field.Defense != 8 || copy.players[0].work(intent{Action: "remove", ItemID: "helm", Order: 2}) {
		t.Fatal("restore or replay")
	}
	copy.players[0].work(intent{Action: "remove", ItemID: "helm", Order: 3})
	if !before.Players[0].Bag.Relics["helm"].Worn {
		t.Fatal("mutated saved equipment")
	}
	for _, bad := range []map[string]relic{{"unknown": {}}, {"ring": {Rank: 4}}, {"helm": {Rank: -1}}} {
		s := before
		s.Players[0].Bag.Relics = bad
		if newDuo().restore(s) == nil {
			t.Fatal("invalid relic accepted")
		}
	}
	old := before
	old.Players[0].Bag.Relics = nil
	legacy := newDuo()
	if err := legacy.restore(old); err != nil || legacy.players[0].Field.Defense != 0 {
		t.Fatal("legacy save", err)
	}
	old.Players[0].Class = ""
	old.Players[0].Bag = *starter()
	old.Players[0].Bag.Relics = map[string]relic{"helm": {Worn: true}}
	if newDuo().restore(old) == nil {
		t.Fatal("classless relic")
	}
}

func TestRelicChangesWithNoWeaponDrop(t *testing.T) {
	d := classes()
	for i := range d.players {
		p := &d.players[i]
		for j := 1; j < capacity; j++ {
			id := string(rune('a' + i*capacity + j))
			p.collect(weapon{ID: id, Kind: "moon", Bonus: 35})
		}
		p.Field.Pack = nil
		p.Field.Locked = true
	}
	d.revision = 7
	c := career{room: d, last: d.snapshot()}
	if c.dirty() {
		t.Fatal("clean state treated as changed")
	}
	d.hp = 0
	d.finish()
	if d.owner != 0 || d.pending != nil || !c.dirty() {
		t.Fatal("full bags suppressed bound reward or save")
	}
	d.challenge()
	d.hp = 0
	d.finish()
	for i := range d.players {
		if len(d.players[i].Field.Bag.Relics) != 2 {
			t.Fatal("missing kill reward", i)
		}
	}
	d.step([2]intent{{Seq: 1, Action: "wear_all", Order: 1}, {Seq: 1, Action: "wear", ItemID: "ring", Order: 1}})
	if d.players[0].Field.Attack != 106 || d.players[1].Field.Attack != 102 {
		t.Fatal("independent loadouts")
	}
	c.last = d.snapshot()
	if c.dirty() {
		t.Fatal("save changed without input")
	}
	d.players[0].Field.Bag.Gold = 30
	d.step([2]intent{{Seq: 2, Action: "temper", ItemID: "ring", Order: 2}, {}})
	if d.players[0].Field.Attack != 108 || c.last.Players[0].Bag.Relics["ring"].Rank != 0 || !c.dirty() {
		t.Fatal("upgrade did not affect equipped ring")
	}
}
