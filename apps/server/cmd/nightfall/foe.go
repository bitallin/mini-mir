package main

import "math"

const crownHP = 1800

type point struct{ X, Z float64 }

// Keep enough clearance to separate either player without leaving the road.
func (p point) bounded() point {
	return point{min(3.36, max(-1.56, p.X)), min(.81, max(-1.76, p.Z))}
}

type foe struct {
	point
	Boss                        bool
	Phase                       int
	Skill                       string
	CastX, CastZ, Radius, Inner float64
	Total                       int
	next                        int
}

func (d *duo) center() (float64, float64) {
	if d.foe != nil {
		return d.foe.X, d.foe.Z
	}
	return eliteX, eliteZ
}

func (d *duo) limit() int {
	if d.foe != nil && d.foe.Boss {
		return crownHP
	}
	return duoEliteHP
}

func (d *duo) challenge() {
	for i := range d.players {
		p := &d.players[i]
		p.retryField()
		p.Round--
		f := p.Field
		f.Pack, f.Locked, f.Kills, f.Wave = nil, true, packSize*waveCount, waveCount
	}
	d.start()
	d.foe.Boss = true
	d.hp, d.rest = crownHP, 12
	for i := range d.players {
		d.players[i].EnemyHP = d.hp
	}
}

// Start a cast from a frozen world-space snapshot. A phase transition never
// changes a warning already on the ground.
func (d *duo) foeStep() {
	e := d.foe
	if e.Boss && d.hp <= crownHP/2 && e.Phase == 1 {
		e.Phase, e.next = 2, 0
	}
	if d.warning > 0 {
		d.warning--
		if d.warning == 0 {
			d.impact()
			d.rest, d.focus = 18, 0
			if e.Phase == 2 {
				d.rest = 10
			}
			e.Skill = ""
		}
		return
	}
	i := d.target(e.X, e.Z, d.damage, math.Inf(1))
	if i < 0 {
		return
	}
	d.focus = i + 1
	p := &d.players[i]
	x, z := p.X-e.X, p.Z-e.Z
	dist := math.Hypot(x, z)
	if d.rest > 0 {
		d.rest--
		if dist > 1.65 {
			step := min(.085, dist-1.65) / dist
			e.point = point{e.X + x*step, e.Z + z*step}.bounded()
			for j := range d.players {
				t := &d.players[j]
				if t.HP > 0 {
					t.separateElite(e.X, e.Z)
					t.InRange = math.Hypot(t.X-e.X, t.Z-e.Z) <= t.Field.reach()
				}
			}
		}
		return
	}
	e.CastX, e.CastZ, e.Inner = e.X, e.Z, 0
	d.aimX, d.aimZ = x/dist, z/dist
	switch {
	case e.Phase == 2 && e.next%3 == 0:
		e.Skill, e.Radius, e.Inner, e.Total = "ring", 3.65, 1.72, 22
	case dist > 2.66 || (e.Boss && e.next%3 == 0):
		e.Skill, e.Radius, e.Total = "meteor", 1.45, 20
		e.CastX, e.CastZ = p.X, p.Z
	default:
		e.Skill, e.Radius, e.Total = "slam", 2.66, windup
	}
	e.next++
	d.warning = e.Total
}

func (d *duo) impact() {
	e := d.foe
	for i := range d.players {
		p := &d.players[i]
		if p.HP == 0 {
			continue
		}
		if e.Skill == "slam" {
			p.resolveSlam(e.X, e.Z, d.aimX, d.aimZ)
			continue
		}
		r := math.Hypot(p.X-e.CastX, p.Z-e.CastZ)
		if r < e.Inner || r > e.Radius {
			p.Result = "dodge"
		} else if e.Skill == "ring" {
			p.hurt(64)
		} else {
			p.hurt(48)
		}
	}
}
