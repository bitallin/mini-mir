package main

import (
	"encoding/json"
	"testing"
)

func arena() *duo {
	d := newDuo()
	for i := range d.players {
		p := &d.players[i]
		p.Field.Pack = nil
		p.X, p.Z = eliteX+float64(i*2-1)*1.5, eliteZ
	}
	return d
}

func TestDuoSharedKillAndWave(t *testing.T) {
	d := newDuo()
	a, b := &d.players[0], &d.players[1]
	a.X, a.Z = 1.9, -.2
	b.X, b.Z = 1.7, -.1
	d.step([2]intent{{Seq: 1, Action: "fire"}, {Seq: 1, Action: "fire"}})
	for _, p := range d.players {
		if p.Field.Kills != 3 || p.Field.XP != 75 || p.Field.Respawn != respawnTicks || p.Field.Casts != 1 {
			t.Fatal(p.Field)
		}
	}
	for range respawnTicks {
		d.step([2]intent{})
	}
	if a.Field.Wave != 2 || b.Field.Wave != 2 || &a.Field.Pack[0] != &b.Field.Pack[0] || b.Field.FireCD != fireCooldown-respawnTicks {
		t.Fatal(a.Field, b.Field)
	}
	h := &a.Field.Pack[0]
	b.hitHound(h, 45)
	d.step([2]intent{})
	if h.Focus != 2 {
		t.Fatal("threat", h)
	}
	a.hitHound(h, 46)
	d.step([2]intent{})
	if h.Focus != 1 {
		t.Fatal("threat did not transfer", h)
	}
}

func TestDuoSectorAndDown(t *testing.T) {
	d := arena()
	a, b := &d.players[0], &d.players[1]
	d.step([2]intent{{}, {Seq: 1, Action: "fire"}})
	if d.focus != 2 || d.hp != 490 || a.EnemyHP != 490 || a.Warning != windup {
		t.Fatal(d)
	}
	b.HP = 40
	for range windup {
		d.step([2]intent{})
	}
	if a.HP != 120 || b.HP != 0 || a.Result != "dodge" {
		t.Fatal(d)
	}
	for range 80 {
		d.step([2]intent{{}, {Seq: b.Tick + 1, Action: "fire"}})
	}
	if b.HP != 120 || b.Field.Casts != 1 {
		t.Fatal(b)
	}
	a.HP, b.HP = 0, 0
	d.step([2]intent{{Seq: 500, Action: "retry"}, {Seq: 500, Action: "retry"}})
	if a.Round != 2 || b.Round != 2 || b.Field.Pack == nil || b.Field.seat != 1 || a.HP != 120 {
		t.Fatal(d)
	}
}

func TestDuoOwnership(t *testing.T) {
	d := arena()
	d.damage = [2]int{200, 350}
	d.hp = 50
	d.step([2]intent{{Seq: 1, Action: "fire"}, {}})
	a, b := &d.players[0], &d.players[1]
	if d.damage != [2]int{250, 350} || d.owner != 2 || d.dropID == "" || !a.Loot || !b.Loot {
		t.Fatal(d)
	}
	id := d.dropID
	claim := func(n uint64, id string) intent { return intent{Seq: n, Action: "pickup", DropID: id} }
	d.step([2]intent{claim(2, id), claim(2, "stale")})
	if a.Result != "denied" || b.Result != "denied" || !a.Loot {
		t.Fatal(d)
	}
	b.X = -1
	d.step([2]intent{{}, claim(3, id)})
	b.X = eliteX
	d.step([2]intent{{}, claim(3, id)})
	if !b.Loot || b.Upgraded {
		t.Fatal("range or replay", b)
	}
	d.step([2]intent{claim(4, id), claim(4, id)})
	d.step([2]intent{claim(5, id), claim(5, id)})
	if !a.Cleared || !b.Cleared || a.Upgraded || !b.Upgraded || d.dropID != "" || b.Field.Attack != 90 {
		t.Fatal(d)
	}
	d.step([2]intent{{Seq: 6, Action: "retry"}, {}})
	if !b.Field.HasMoon || a.Field.HasMoon || d.owner != 0 || d.damage != [2]int{} {
		t.Fatal(d)
	}
	d.damage = [2]int{0, 600}
	d.finish()
	if d.owner != 1 || d.dropID == id {
		t.Fatal("second drop", d)
	}
}

func TestDuoSnapshot(t *testing.T) {
	d := newDuo()
	d.step([2]intent{{Seq: 1, DX: 1}, {Seq: 1, DZ: 1}})
	for i := range d.players {
		data, err := json.Marshal(d.view(i))
		if err != nil {
			t.Fatal(err)
		}
		var wire struct {
			Tick  int
			Seat  int
			Mate  encounter
			Field hunt
		}
		if err = json.Unmarshal(data, &wire); err != nil || wire.Tick != 1 || wire.Seat != i+1 || wire.Mate.X != d.players[1-i].X || len(wire.Field.Pack) != 3 {
			t.Fatal(err, string(data))
		}
	}
}
