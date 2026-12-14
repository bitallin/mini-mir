package main

import (
	"crypto/rand"
	"math"
)

const duoEliteHP = 600

// One room owns a single pack and one elite. Seat numbers on the wire start at 1.
type duo struct {
	foe               *foe
	players           [2]encounter
	damage            [2]int
	revive            [2]int
	first, focus      int
	hp, warning, rest int
	aimX, aimZ        float64
	owner             int
	dropID            string
	pending           *weapon
	revision          int64
}

type duoView struct {
	Forge *forgeRules `json:",omitempty"`
	Foe   *foe        `json:",omitempty"`
	*encounter
	Mate                                 *encounter
	Seat, Focus, Owner, Revive, EliteMax int
	Damage                               [2]int
	DropID                               string
	Ground                               *weapon `json:",omitempty"`
	Revision                             int64   `json:",omitempty"`
}

func newDuo() *duo {
	d := &duo{players: [2]encounter{newField(), newField()}}
	d.start()
	return d
}

func (d *duo) start() {
	*d = duo{players: d.players, hp: duoEliteHP, revision: d.revision}
	a, b := &d.players[0], &d.players[1]
	if a.Field.Job != nil {
		d.enableClasses()
	}
	b.Field.Pack = a.Field.Pack
	b.Field.seat = 1
	b.X, b.Z = -1.8, -.63
	a.EnemyHP, b.EnemyHP = d.hp, d.hp
}

// Marshal both views before the next tick. No room-owned pointers cross goroutines.
func (d *duo) view(i int) duoView {
	mate := d.players[1-i]
	f := *mate.Field
	f.Pack = nil
	mate.Field = &f
	var rules *forgeRules
	if d.players[i].Field.Job != nil {
		rules = &forge
	}
	return duoView{Forge: rules, encounter: &d.players[i], Mate: &mate, Seat: i + 1, Focus: d.focus,
		Owner: d.owner, Revive: d.revive[i], EliteMax: d.limit(), Foe: d.foe, Damage: d.damage, DropID: d.dropID, Ground: d.pending, Revision: d.revision}
}

func (d *duo) step(inputs [2]intent) {
	var actions [2]string
	a, b := &d.players[0], &d.players[1]
	for i := range d.players {
		p := &d.players[i]
		actions[i] = p.readIntent(inputs[i])
		p.Field.Healed = 0
		if actions[i] == "class" && p.Field.Job != nil && !p.Field.choose(inputs[i].Class) {
			p.Result = "denied"
		}
		if p.Field.Ward > 0 {
			p.Field.Ward--
		}
		switch actions[i] {
		case "salvage", "enhance", "wear", "remove", "temper", "wear_all":
			if !p.work(inputs[i]) {
				p.Result = "denied"
			}
		}
		if actions[i] == "equip" && p.Field.Bag != nil {
			if p.HP == 0 || p.Swing > 0 || p.Loot || !p.equip(inputs[i].ItemID) {
				p.Result = "denied"
			}
		}
	}
	if a.Cleared || (a.HP == 0 && b.HP == 0) {
		if a.Cleared && d.foe != nil && !d.foe.Boss && (actions[0] == "challenge" || actions[1] == "challenge") {
			d.challenge()
		} else if actions[0] == "retry" || actions[1] == "retry" {
			a.retryField()
			b.retryField()
			d.start()
		}
		return
	}
	for i := range d.players {
		p := &d.players[i]
		if p.HP == 0 {
			actions[i] = ""
			if d.revive[i] == 0 {
				d.revive[i] = 80
			}
			d.revive[i]--
			if d.revive[i] == 0 {
				p.HP = p.Field.MaxHP
				p.X, p.Z = -1.15, .62
				if i == 1 {
					p.X, p.Z = -1.8, -.63
				}
			}
			continue
		}
		p.advance(actions[i])
	}
	if a.Field.Pack != nil {
		for i := range a.Field.Pack {
			h := &a.Field.Pack[i]
			if h.Frozen > 0 {
				h.Frozen--
			}
		}
		d.hunt(actions)
		d.lockClasses()
	} else if d.hp > 0 {
		d.elite(actions)
	} else {
		d.pickup(actions, inputs)
	}
	for i := range d.players {
		p := &d.players[i]
		p.EnemyHP, p.Warning, p.AimX, p.AimZ = d.hp, d.warning, d.aimX, d.aimZ
		if p.HP == 0 {
			p.Swing = 0
		}
	}
}

func (d *duo) hunt(actions [2]string) {
	a, b := &d.players[0], &d.players[1]
	f, g := a.Field, b.Field
	if f.Respawn > 0 {
		f.Respawn--
		g.Respawn = f.Respawn
		if f.Respawn == 0 {
			if f.Wave < waveCount {
				f.spawn()
				g.Wave, g.Pack, g.Target, g.swingTarget = f.Wave, f.Pack, -1, -1
			} else {
				f.Pack, g.Pack = nil, nil
				a.HP, b.HP = f.MaxHP, g.MaxHP
				d.revive = [2]int{}
				d.rest = 15
			}
		}
		return
	}
	for i := range d.players {
		p, other := &d.players[i], &d.players[1-i]
		if p.HP == 0 {
			continue
		}
		if actions[i] == "fire" {
			d.cast(i)
		}
		p.finishSwing()
		// Only the killing hit grants XP. Mirror that one award to the teammate.
		for other.Field.Kills < p.Field.Kills {
			down := other.HP == 0
			other.rewardHound()
			if down {
				other.HP = 0
			}
		}
	}
	for i := range f.Pack {
		h := &f.Pack[i]
		if h.HP == 0 {
			continue
		}
		idx := d.target(h.X, h.Z, h.threat, math.Inf(1))
		if idx < 0 {
			return
		}
		if h.Bite > 0 && h.Focus > 0 {
			if d.players[h.Focus-1].HP > 0 {
				idx = h.Focus - 1
			} else {
				h.Bite = 0
			}
		}
		h.Focus = idx + 1
		h.tick(&d.players[idx], i)
		if h.Mode != "chase" {
			h.Focus = 0
		}
	}
	for i := range d.players {
		p := &d.players[i]
		if p.HP > 0 {
			p.selectTarget()
		}
	}
	f.Respawn = max(f.Respawn, g.Respawn)
	g.Respawn = f.Respawn
	if f.Respawn > 0 {
		a.Swing, b.Swing = 0, 0
	}
}

// Higher confirmed damage takes aggro. Distance breaks ties and dead players are ignored.
func (d *duo) target(x, z float64, threat [2]int, reach float64) int {
	best, nearest := -1, math.Inf(1)
	for i := range d.players {
		p := &d.players[i]
		dist := math.Hypot(p.X-x, p.Z-z)
		if p.HP == 0 || dist > reach {
			continue
		}
		if best < 0 || threat[i] > threat[best] || (threat[i] == threat[best] && dist < nearest) {
			best, nearest = i, dist
		}
	}
	return best
}

func (d *duo) elite(actions [2]string) {
	cx, cz := d.center()
	for i := range d.players {
		p := &d.players[i]
		if p.HP == 0 {
			continue
		}
		p.separateElite(cx, cz)
		p.InRange = math.Hypot(p.X-cx, p.Z-cz) <= p.Field.reach()
		p.EnemyHP = d.hp
		if actions[i] == "fire" {
			d.cast(i)
		}
		if p.EnemyHP > 0 {
			p.attackElite("")
		}
		if p.EnemyHP < d.hp {
			if d.first == 0 {
				d.first = i + 1
			}
			d.damage[i] += d.hp - p.EnemyHP
			d.hp = p.EnemyHP
		}
		if d.hp == 0 {
			d.finish()
			return
		}
	}
	if d.foe != nil {
		d.foeStep()
		return
	}
	if d.warning > 0 {
		d.warning--
		if d.warning == 0 {
			for i := range d.players {
				if p := &d.players[i]; p.HP > 0 {
					p.resolveSlam(cx, cz, d.aimX, d.aimZ)
				}
			}
			d.rest = 28
			d.focus = 0
		}
		return
	}
	if d.rest > 0 {
		d.rest--
		return
	}
	if i := d.target(eliteX, eliteZ, d.damage, 2.66); i >= 0 {
		p := &d.players[i]
		x, z := p.X-eliteX, p.Z-eliteZ
		dist := math.Hypot(x, z)
		d.aimX, d.aimZ = x/dist, z/dist
		d.focus, d.warning = i+1, windup
	}
}

func (d *duo) finish() {
	cx, cz := d.center()
	d.warning, d.focus = 0, 0
	if d.foe != nil {
		d.foe.Skill = ""
	}
	for i := range d.players {
		if d.eligible(i) && d.preferred(i) {
			d.owner = i + 1
		}
	}
	if d.owner != 0 {
		d.dropID = rand.Text()
		if d.players[0].Field.Bag != nil {
			if d.foe != nil && d.foe.Boss {
				d.pending = &weapon{ID: d.dropID, Kind: "crown", Bonus: 40}
			} else {
				item := moon(d.dropID)
				d.pending = &item
			}
			if d.foe != nil {
				d.pending.rollAffixes(randomBelow)
			}
		}
	}
	for i := range d.players {
		p := &d.players[i]
		if d.foe != nil && d.foe.Boss {
			p.Field.unlock("ring")
		} else {
			p.Field.unlock("amulet")
		}
		p.Swing, p.Loot, p.Cleared = 0, d.owner != 0, d.owner == 0
		p.InRange = math.Hypot(p.X-cx, p.Z-cz) <= 1.8
	}
}

func (d *duo) pickup(actions [2]string, inputs [2]intent) {
	cx, cz := d.center()
	for i := range d.players {
		p := &d.players[i]
		p.InRange = math.Hypot(p.X-cx, p.Z-cz) <= 1.8
		if actions[i] != "pickup" || p.HP == 0 {
			continue
		}
		if i+1 != d.owner || inputs[i].DropID != d.dropID || !p.InRange || !d.eligible(i) {
			p.Result = "denied"
			continue
		}
		if p.Field.Bag != nil {
			if d.pending == nil || d.pending.ID != d.dropID || !p.collect(*d.pending) {
				p.Result = "denied"
				continue
			}
			d.pending = nil
		} else {
			p.setGear(true)
			p.JustEquipped, p.Field.HasMoon = true, true
		}
		d.dropID = ""
		for j := range d.players {
			d.players[j].Loot, d.players[j].Cleared = false, true
		}
		return
	}
}
