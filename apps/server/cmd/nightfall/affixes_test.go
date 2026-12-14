package main

import "testing"

func TestAffixTables(t *testing.T) {
	// Exhaust every probability ticket at both ends of every stat range.
	for kind, want := range map[string][4]int{"moon": {0, 70, 25, 5}, "crown": {0, 0, 65, 35}} {
		for _, high := range []bool{false, true} {
			var got [4]int
			for ticket := range 100 {
				w := weapon{Kind: kind}
				w.rollAffixes(func(limit int) int {
					if limit == 100 {
						return ticket
					}
					if high {
						return limit - 1
					}
					return 0
				})
				lines := 0
				for value, bounds := range []affixRange{edgeRange, guardRange, spiritRange} {
					v := [...]int{w.Edge, w.Guard, w.Spirit}[value]
					if v == 0 {
						continue
					}
					if high && v != bounds.high || !high && v != bounds.low {
						t.Fatal("bad endpoint", w)
					}
					lines++
				}
				got[lines]++
				if !w.validAffixes(true) || w.validAffixes(false) {
					t.Fatal("invalid roll", w)
				}
			}
			if got != want {
				t.Fatal(kind, got)
			}
		}
	}
}

func TestAffixCombat(t *testing.T) {
	for _, job := range []string{"warrior", "mage", "taoist"} {
		d := classes()
		a, b := &d.players[0], &d.players[1]
		f := a.Field
		f.choose(job)
		f.Pack = nil
		a.X, a.Z = d.center()
		b.X, b.Z = a.X, a.Z
		w := weapon{ID: "new", Kind: "crown", Bonus: 40, Edge: 5, Guard: 4, Spirit: 12}
		a.collect(w)
		if f.Attack != 105 || f.Power != 669 || f.Defense != 4 || f.Spirit != 12 {
			t.Fatal("wrong roll stats", f)
		}
		a.hurt(100)
		b.hurt(100)
		if a.HP != 24 || b.HP != 20 {
			t.Fatal("guard did not mitigate only wearer")
		}
		hp := a.EnemyHP
		d.cast(0)
		want := map[string]int{"warrior": 167, "mage": 152, "taoist": 0}[job]
		if hp-a.EnemyHP != want {
			t.Fatal(job, "damage", hp-a.EnemyHP)
		}
		if job == "taoist" && (a.HP != 99 || b.HP != 95) {
			t.Fatal("spirit healing", a.HP, b.HP)
		}
	}
}

func TestAffixSwapAndEnhance(t *testing.T) {
	d := classes()
	a := &d.players[0]
	f := a.Field
	a.collect(weapon{ID: "old", Kind: "moon", Bonus: 40})
	w := weapon{ID: "new", Kind: "moon", Bonus: 37, Guard: 4, Spirit: 10}
	if !a.collect(w) || f.Bag.Equipped != w.ID {
		t.Fatal("ignored secondary stats")
	}
	a.collect(weapon{ID: "equal", Kind: "moon", Bonus: 39, Spirit: 12})
	if f.Bag.Equipped != w.ID {
		t.Fatal("replaced equal power")
	}
	f.Bag.Gold = 30
	a.equip("starter")
	if !a.work(intent{Action: "enhance", ItemID: w.ID, Order: 1}) || f.Power != 420 || f.Spirit != 0 || f.Defense != 0 {
		t.Fatal("inactive stats")
	}
	w.Rank = 1
	copy := newDuo()
	if err := copy.restore(d.snapshot()); err != nil {
		t.Fatal(err)
	}
	p := &copy.players[0]
	if p.Field.Bag.Items[2] != w || !p.equip(w.ID) || p.Field.Power != 642 {
		t.Fatal("reroll on upgrade or reload", p.Field)
	}
}

func TestAffixSaveValidation(t *testing.T) {
	d := classes()
	d.damage = [2]int{350, 250}
	d.finish()
	if d.pending.Edge+d.pending.Guard+d.pending.Spirit == 0 {
		t.Fatal("unrolled guardian reward")
	}
	for _, w := range []weapon{
		{Kind: "moon", Edge: 1}, {Kind: "moon", Edge: 6}, {Kind: "moon", Guard: -1},
		{Kind: "moon", Guard: 5}, {Kind: "moon", Spirit: 5}, {Kind: "moon", Spirit: 13},
		{Kind: "crown", Edge: 3},
	} {
		w.ID, w.Bonus = "corrupt", 40
		s := d.snapshot()
		s.Ground = &w
		if w.Kind == "crown" {
			s.Damage = [2]int{900, 900}
		}
		if newDuo().restore(s) == nil {
			t.Fatal("ground", w)
		}
		s = classes().snapshot()
		s.Players[0].Bag.Items = append(s.Players[0].Bag.Items, w)
		if newDuo().restore(s) == nil {
			t.Fatal("bag", w)
		}
	}
	legacy := classes().snapshot()
	legacy.Players[0].Bag.Items = append(legacy.Players[0].Bag.Items, weapon{ID: "legacy", Kind: "crown", Bonus: 40})
	if err := newDuo().restore(legacy); err != nil {
		t.Fatal(err)
	}
	legacy.Players[0].Class = ""
	legacy.Players[0].Bag.Items[1] = weapon{ID: "foreign", Kind: "moon", Bonus: 40, Edge: 3}
	if newDuo().restore(legacy) == nil {
		t.Fatal("classless weapon")
	}
}

func TestSetThresholds(t *testing.T) {
	d := classes()
	p := &d.players[0]
	f := p.Field
	ids := []string{"helm", "ring", "amulet", "armor"}
	expected := [...][2]int{{60, 0}, {60, 6}, {67, 9}, {71, 9}, {77, 19}}
	check := func(count int) {
		t.Helper()
		if f.SetCount != count || [2]int{f.Attack, f.Defense} != expected[count] {
			t.Fatal("wrong worn set", count, f)
		}
	}
	for i, id := range ids {
		f.unlock(id)
		check(i)
		if !p.work(intent{Action: "wear", ItemID: id, Order: i + 1}) {
			t.Fatal(id)
		}
		check(i + 1)
	}
	for i := 3; i >= 0; i-- {
		if !p.work(intent{Action: "remove", ItemID: ids[i], Order: 8 - i}) {
			t.Fatal(ids[i])
		}
		check(i)
	}
}
