package main

import "math"

// Only the ID is persisted. Combat constants and cooldowns come from the room.
type profession struct {
	ID            string
	Reach, Radius float64
	Cooldown      int
}

var professions = map[string]*profession{
	"warrior": {ID: "warrior", Reach: 1.8, Radius: 2.45, Cooldown: 60},
	"mage":    {ID: "mage", Reach: 3.6, Radius: 1.65, Cooldown: 80},
	"taoist":  {ID: "taoist", Reach: 2.9, Radius: 3.2, Cooldown: 100},
}

func (d *duo) enableClasses() {
	if d.foe == nil {
		d.foe = &foe{point: point{eliteX, eliteZ}, Phase: 1}
	}
	for i := range d.players {
		f := d.players[i].Field
		if f.Job == nil {
			f.choose([2]string{"warrior", "taoist"}[i])
		}
		f.Locked = f.Pack == nil
	}
}

func (f *hunt) choose(id string) bool {
	job, ok := professions[id]
	if !ok || f.Locked {
		return false
	}
	f.Job = job
	f.FireRadius = job.Radius
	return true
}

func (f *hunt) reach() float64 {
	if f.Job == nil {
		return 1.8
	}
	return f.Job.Reach
}

func (p *encounter) hurt(amount int) {
	// Armor mitigates first, rounded to the nearest HP. Ward halves the remainder.
	if p.Field != nil && amount > 0 {
		amount = max(1, (amount*(100-p.Field.Defense)+50)/100)
	}
	if p.Field != nil && p.Field.Ward > 0 {
		amount = (amount + 1) / 2
	}
	p.HP = max(0, p.HP-amount)
	if p.HP == 0 {
		p.Swing = 0
	}
}

func (d *duo) lockClasses() {
	if d.players[0].Field.Job == nil || d.players[0].Field.Locked {
		return
	}
	for _, p := range d.players {
		if p.Field.Casts > 0 || p.Swing > 0 || p.Field.Kills > 0 || p.HP < p.Field.MaxHP {
			d.players[0].Field.Locked, d.players[1].Field.Locked = true, true
			return
		}
	}
	for _, h := range d.players[0].Field.Pack {
		if h.Mode != "patrol" {
			d.players[0].Field.Locked, d.players[1].Field.Locked = true, true
			return
		}
	}
}

func (d *duo) cast(i int) {
	p := &d.players[i]
	f := p.Field
	if f.Job == nil {
		p.castFire()
		return
	}
	if f.FireCD > 0 || f.Respawn > 0 || p.Loot || p.HP == 0 || p.Cleared {
		return
	}
	x, z := p.X, p.Z
	damage := f.Attack + 50 + f.Spirit
	switch f.Job.ID {
	case "warrior":
		f.Ward = 40
	case "mage":
		x, z = d.center()
		if f.Pack != nil {
			best := math.Inf(1)
			for _, h := range f.Pack {
				if dist := math.Hypot(h.X-p.X, h.Z-p.Z); h.HP > 0 && dist < best {
					best, x, z = dist, h.X, h.Z
				}
			}
			if math.IsInf(best, 1) {
				return
			}
		}
		if math.Hypot(x-p.X, z-p.Z) > f.Job.Reach {
			p.Result = "far"
			return
		}
		damage = f.Attack + 35 + f.Spirit
	case "taoist":
		total := 0
		for n := range d.players {
			t := &d.players[n]
			if t.HP == 0 || math.Hypot(t.X-x, t.Z-z) > f.Job.Radius {
				continue
			}
			heal := min(t.Field.MaxHP-t.HP, 42+f.Attack/5+f.Spirit)
			t.HP += heal
			t.Field.Healed += heal
			total += heal
		}
		if total == 0 {
			p.Result = "healthy"
			return
		}
		damage = 0
	}
	f.Casts++
	f.FireCD, f.FireX, f.FireZ = f.Job.Cooldown, x, z
	if damage == 0 {
		return
	}
	if f.Pack == nil {
		cx, cz := d.center()
		if math.Hypot(x-cx, z-cz) <= f.FireRadius {
			p.hitElite(damage)
		}
		return
	}
	for j := range f.Pack {
		h := &f.Pack[j]
		if h.HP > 0 && math.Hypot(x-h.X, z-h.Z) <= f.FireRadius {
			p.hitHound(h, damage)
			if h.HP > 0 && f.Job.ID == "mage" {
				h.Frozen, h.Bite = 24, 0
			}
		}
	}
}
