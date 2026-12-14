package main

import (
	"reflect"
	"testing"
)

func TestForgeProtectionAndCapacity(t *testing.T) {
	d := classes()
	p := &d.players[0]
	f := p.Field
	bag := f.Bag
	send := func(action, id string, order int) {
		d.step([2]intent{{Seq: p.Tick + 1, Action: action, ItemID: id, Order: order}, {}})
	}
	p.collect(weapon{ID: "a", Kind: "crown", Bonus: 40})
	for _, id := range []string{"b", "c", "d", "e"} {
		p.collect(weapon{ID: id, Kind: "moon", Bonus: 34})
	}
	d.players[1].collect(weapon{ID: "foreign", Kind: "moon", Bonus: 37})
	before := d.snapshot()
	for _, id := range []string{"starter", "a", "foreign"} {
		send("salvage", id, 1)
	}
	send("enhance", "a", 1)
	send("salvage", "b", 2)
	if d.eligible(0) || !reflect.DeepEqual(before, d.snapshot()) {
		t.Fatal("changed protected gear, overdrew gold or skipped order")
	}
	f.Locked = true
	send("salvage", "b", 1)
	f.Locked = false
	p.Loot = true
	send("salvage", "b", 1)
	p.Loot = false
	if !reflect.DeepEqual(before, d.snapshot()) {
		t.Fatal("salvage while locked")
	}
	send("salvage", "b", 1)
	if !d.eligible(0) || bag.Gold != 30 || bag.Orders != 1 || len(bag.Items) != 5 || bag.Items[2].ID != "c" {
		t.Fatal("slot not released", bag)
	}
	if before.Players[0].Bag.Items[2].ID != "b" {
		t.Fatal("mutated committed snapshot")
	}
	send("salvage", "b", 2)
	send("enhance", "a", 1)
	if bag.Gold != 30 || bag.Orders != 1 {
		t.Fatal("replayed order")
	}
	send("enhance", "a", 2)
	if bag.Gold != 0 || f.Attack != 103 || f.Power != 635 || bag.Items[1].Bonus != 40 {
		t.Fatal("enhanced stats", f)
	}
	if !p.collect(weapon{ID: "replacement", Kind: "crown", Bonus: 40}) || bag.Equipped != "a" {
		t.Fatal("failed pickup or ignored rank")
	}
	send("salvage", "replacement", 3)
	if bag.Gold != 60 {
		t.Fatal("crown proceeds")
	}
}

func TestForgeOrdersSurviveRestart(t *testing.T) {
	d := classes()
	for i, id := range []string{"left", "right"} {
		p := &d.players[i]
		p.collect(weapon{ID: id, Kind: "moon", Bonus: 38})
		p.Field.Bag.Gold = 300
	}
	for seq := 1; seq <= 4; seq++ {
		d.step([2]intent{{Seq: uint64(seq), Action: "enhance", ItemID: "left", Order: seq}, {Seq: uint64(seq), Action: "enhance", ItemID: "right", Order: seq}})
	}
	state := d.snapshot()
	resumed := newDuo()
	if err := resumed.restore(state); err != nil {
		t.Fatal(err)
	}
	resumed.enableClasses()
	for i := range resumed.players {
		f := resumed.players[i].Field
		if f.Attack != 107 || f.Bag.Gold != 120 || f.Bag.Orders != 3 || f.Bag.Items[1].Rank != 3 {
			t.Fatal("rank cap, stats or balance", f)
		}
	}
	p := &resumed.players[0]
	p.equip("starter")
	p.collect(weapon{ID: "spare", Kind: "moon", Bonus: 31})
	p.equip("starter")
	resumed.step([2]intent{{Seq: 1, Action: "enhance", ItemID: "spare", Order: 3}, {}})
	if p.Field.Bag.Gold != 120 {
		t.Fatal("accepted stale order after restart")
	}
	resumed.step([2]intent{{Seq: 2, Action: "enhance", ItemID: "spare", Order: 4}, {}})
	if p.Field.Attack != 60 || p.Field.Bag.Gold != 90 || !p.equip("spare") || p.Field.Attack != 94 {
		t.Fatal("unequipped stats")
	}
	if state.Players[0].Bag.Items[1].Rank != 3 {
		t.Fatal("snapshot changed")
	}
	for _, bad := range []func(*inventory){
		func(b *inventory) { b.Gold = -1 },
		func(b *inventory) { b.Orders = 1 },
		func(b *inventory) { b.Items[1].Rank = -1 },
		func(b *inventory) { b.Items[1].Rank = 4 },
		func(b *inventory) { b.Items[0].Rank = 1 },
	} {
		s := d.snapshot()
		bad(&s.Players[0].Bag)
		if newDuo().restore(s) == nil {
			t.Fatal("accepted corrupt forge data")
		}
	}
}

func TestForgeInitialAndClassless(t *testing.T) {
	d := classes()
	p := &d.players[0]
	p.collect(weapon{ID: "a", Kind: "moon", Bonus: 32})
	p.equip("starter")
	d.step([2]intent{{Seq: 1, Action: "salvage", ItemID: "a", Order: 1}, {}})
	d.step([2]intent{{Seq: 2, Action: "enhance", ItemID: "starter", Order: 2}, {}})
	if p.Field.HasMoon || p.Field.Bag.Gold != 30 || p.Field.Bag.Orders != 1 {
		t.Fatal("last weapon salvage")
	}
	plain := newDuo()
	q := &plain.players[0]
	q.Field.Bag = starter()
	q.collect(weapon{ID: "rare", Kind: "moon", Bonus: 33})
	q.equip("starter")
	q.rewardHound()
	plain.step([2]intent{{Seq: 1, Action: "salvage", ItemID: "rare", Order: 1}, {}})
	if plain.view(0).Forge != nil || q.Field.Bag.Gold != 0 || len(q.Field.Bag.Items) != 2 {
		t.Fatal("changed classless game")
	}
}

func TestFullBagsSalvageBeforeBoss(t *testing.T) {
	d := classes()
	for i := range d.players {
		p := &d.players[i]
		p.Field.Pack = nil
		p.Field.Locked = true
		for j := 0; j < capacity-1; j++ {
			id := string(rune('a' + i*capacity + j))
			p.collect(weapon{ID: id, Kind: "moon", Bonus: 32})
		}
	}
	d.hp = 0
	d.finish()
	if d.pending != nil || d.owner != 0 {
		t.Fatal("unclaimable reward")
	}
	d.step([2]intent{{Seq: 1, Action: "salvage", ItemID: "e"}, {}})
	if d.eligible(0) {
		t.Fatal("missing order accepted")
	}
	d.step([2]intent{{Seq: 2, Action: "salvage", ItemID: "e", Order: 1}, {}})
	d.step([2]intent{{Seq: 3, Action: "challenge"}, {}})
	d.hp, d.damage = 0, [2]int{500, 1300}
	d.finish()
	if d.owner != 1 || d.pending == nil || d.pending.Kind != "crown" {
		t.Fatal("freed slot not used")
	}
	p := &d.players[0]
	p.X, p.Z = d.center()
	id := d.dropID
	d.step([2]intent{{Seq: 4, Action: "pickup", DropID: id}, {}})
	bag := p.Field.Bag
	if len(bag.Items) != capacity || bag.Equipped != id || bag.Gold != 30 || !p.Cleared {
		t.Fatal("claim after salvage", bag)
	}
}
