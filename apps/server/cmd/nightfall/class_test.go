package main

import "testing"

func classes() *duo {
	d := newDuo()
	for i := range d.players {
		p := &d.players[i]
		p.Field.Bag = starter()
		p.setGear(false)
	}
	d.enableClasses()
	return d
}

func TestClassesLockedAndRestored(t *testing.T) {
	d := classes()
	a := &d.players[0]
	change := func(seq uint64, id string) { d.step([2]intent{{Seq: seq, Action: "class", Class: id}, {}}) }
	change(1, "invalid")
	if a.Result != "denied" || a.Field.Job.ID != "warrior" {
		t.Fatal(a)
	}
	change(2, "mage")
	change(2, "warrior")
	if a.Field.Job.ID != "mage" {
		t.Fatal("sequence replay")
	}
	d.step([2]intent{{Seq: 3, Action: "attack"}, {}})
	if a.Swing != 18 || !a.Field.Locked {
		t.Fatal("ranged attack did not start", a)
	}
	change(4, "taoist")
	if a.Result != "denied" || a.Field.Job.ID != "mage" {
		t.Fatal("changed in combat")
	}
	copy := newDuo()
	if err := copy.restore(d.snapshot()); err != nil || copy.players[0].Field.Job.ID != "mage" || copy.players[1].Field.Job.ID != "taoist" {
		t.Fatal(err)
	}
	a.Cleared = true
	d.step([2]intent{{Seq: 5, Action: "retry"}, {}})
	if a.Field.Job.ID != "mage" || a.Field.Locked || a.Field.FireRadius != 1.65 {
		t.Fatal("rematch")
	}
	s := d.snapshot()
	s.Players[0].Class = "unknown"
	if copy.restore(s) == nil {
		t.Fatal("corrupt save")
	}
}

func TestFrostNova(t *testing.T) {
	d := classes()
	p := &d.players[0]
	f := p.Field
	f.choose("mage")
	p.X, p.Z = 0, 0
	for i, x := range []float64{2.8, 3.4, 4.5} {
		f.Pack[i].X, f.Pack[i].Z = x, 0
	}
	f.Pack[0].Bite = 4
	d.step([2]intent{{Seq: 1, Action: "fire"}, {}})
	h := &f.Pack[0]
	if h.Frozen != 24 || h.HP != 55 || h.Bite != 0 || f.Pack[1].HP != 55 || f.Pack[2].HP != 150 || f.FireX != 2.8 {
		t.Fatal(f)
	}
	for range 23 {
		d.step([2]intent{{Seq: p.Tick + 1, Action: "fire"}, {}})
	}
	if h.X != 2.8 || h.Frozen != 1 || f.Casts != 1 {
		t.Fatal(h)
	}
	d.step([2]intent{})
	if h.Frozen != 0 || h.X == 2.8 {
		t.Fatal(h)
	}
	f.FireCD = 0
	p.X = -2.6
	d.cast(0)
	if f.Casts != 1 || f.FireCD != 0 || p.Result != "far" {
		t.Fatal(f)
	}
}

func TestWardHealingAndPickupRange(t *testing.T) {
	d := classes()
	a, b := &d.players[0], &d.players[1]
	d.cast(1)
	if b.Field.FireCD != 0 {
		t.Fatal("unnecessary heal")
	}
	d.cast(0)
	a.hurt(40)
	b.hurt(40)
	if a.HP != 100 || b.HP != 80 {
		t.Fatal(a, b)
	}
	d.cast(1)
	if a.HP != 120 || b.HP != 120 || b.Field.FireCD != 100 || a.Field.Healed != 20 || b.Field.Healed != 40 {
		t.Fatal("healing")
	}
	a.hurt(40)
	d.cast(1)
	if a.HP != 100 {
		t.Fatal("ignored cooldown")
	}
	for range 40 {
		d.step([2]intent{})
	}
	a.hurt(40)
	if a.HP != 60 {
		t.Fatal("lingering ward")
	}
	b.Field.FireCD = 0
	a.X = 4
	d.cast(1)
	if a.HP != 60 || b.Field.FireCD != 0 {
		t.Fatal("distance")
	}
	a.X, a.HP = b.X, 0
	d.cast(1)
	if a.HP != 0 || b.Field.FireCD != 0 {
		t.Fatal("revival")
	}
	d = arena()
	d.enableClasses()
	p := &d.players[0]
	p.Field.Locked = false
	p.Field.choose("mage")
	p.X = eliteX - 3.5
	d.hp = 80
	d.step([2]intent{{Seq: 1, Action: "fire"}, {}})
	if !p.Loot || p.InRange || d.damage[0] != 80 {
		t.Fatal("ranged loot", p)
	}
}
