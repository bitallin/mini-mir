package main

import "math"

// The field is optional. No changes to the single-elite trial's balance or the shared world.
const (
	packSize       = 3
	waveCount      = 2
	houndHP        = 150
	respawnTicks   = 40
	fireCooldown   = 60
	fireRadius     = 2.45
	potionCharges  = 3
	potionHeal     = 50
	potionCooldown = 20 // 1.0 s at 20 Hz
	autoRetryTicks = 60 // 3.0 s at 20 Hz

	minFieldX, maxFieldX = -2.6, 4.4
	minFieldZ, maxFieldZ = -2.8, 1.85
	eliteSlamRadius      = 2.66
)

type hound struct {
	Frozen       int `json:",omitempty"`
	X, Z         float64
	HP, Bite     int
	Focus        int `json:",omitempty"`
	threat       [2]int
	Mode         string
	homeX, homeZ float64
	cooldown     int
}

type hunt struct {
	Spirit, SetCount         int         `json:",omitempty"`
	Defense                  int         `json:",omitempty"`
	Healed                   int         `json:",omitempty"`
	Job                      *profession `json:",omitempty"`
	Locked                   bool        `json:",omitempty"`
	Ward                     int         `json:",omitempty"`
	Bag                      *inventory  `json:",omitempty"`
	Power                    int         `json:",omitempty"`
	Wave, Kills, Respawn     int
	Level, XP, MaxHP, Attack int
	HasMoon                  bool
	Auto                     bool `json:",omitempty"`
	AutoWait                 int  `json:",omitempty"`
	Potions                  int  `json:",omitempty"`
	PotionCD                 int  `json:",omitempty"`
	Pack                     []hound
	Target                   int
	FireCD, Casts            int
	FireX, FireZ             float64
	FireRadius               float64
	swingTarget              int
	seat                     int
}

func newField() encounter {
	s := newEncounter()
	s.Field = &hunt{Level: 1, MaxHP: 120, Attack: 60, FireRadius: fireRadius, Potions: potionCharges}
	s.Field.spawn()
	return s
}

func (f *hunt) spawn() {
	f.Wave++
	f.Target, f.swingTarget = -1, -1
	f.Pack = make([]hound, packSize)
	for i, point := range [packSize][2]float64{{1.06, -1.86}, {2.83, -.68}, {2.09, 1.37}} {
		x, z := point[0], point[1]
		f.Pack[i] = hound{X: x, Z: z, homeX: x, homeZ: z, HP: houndHP, Mode: "patrol"}
	}
}

func (s *encounter) retryField() {
	old := s.Field
	next := newField()
	next.Tick, next.Round, next.lastSeq = s.Tick, s.Round+1, s.lastSeq
	next.Field.HasMoon = old.HasMoon
	next.Field.Level, next.Field.XP = old.Level, old.XP
	next.Field.MaxHP, next.HP = old.MaxHP, old.MaxHP
	next.Field.Auto = old.Auto
	if old.Job != nil {
		next.Field.choose(old.Job.ID)
	}
	next.Field.Bag = old.Bag
	next.setGear(s.Upgraded)
	*s = next
}

func (s *encounter) setGear(upgraded bool) {
	s.Upgraded = upgraded
	if f := s.Field; f != nil {
		f.Attack = 60 + (f.Level-1)*8
		if f.Bag != nil {
			current, _ := f.Bag.find(f.Bag.Equipped)
			f.Attack += current.attack()
			f.applyRelics()
			f.Defense += current.Guard
			f.Spirit = current.Spirit
			f.Power = f.MaxHP + gearPower(f.Attack, f.Defense, f.Spirit)
		} else if upgraded {
			f.Attack += 30
		}
	}
}

func (s *encounter) rewardHound() {
	f := s.Field
	f.Kills++
	if f.Job != nil && f.Bag != nil {
		f.Bag.Gold += forge.HoundGold
		switch f.Kills {
		case packSize:
			f.unlock("helm")
		case packSize * waveCount:
			f.unlock("armor")
		}
	}
	f.XP += 25
	if f.XP >= 100 {
		f.XP -= 100
		f.Level++
		f.MaxHP += 20
		s.HP = f.MaxHP
		s.setGear(s.Upgraded)
	} else {
		s.HP = min(f.MaxHP, s.HP+8)
	}
}

func (h *hound) approach(x, z, speed float64) {
	dx, dz := x-h.X, z-h.Z
	scale := speed / math.Max(speed, math.Hypot(dx, dz))
	h.X += dx * scale
	h.Z += dz * scale
}

// autoIntent drives one tick of the field trial's auto-battle toggle. It chooses
// the nearest living hound (or the elite/loot after both waves), walks into
// range, fires when ready and holds basic attack otherwise.
func (s *encounter) autoIntent() string {
	f := s.Field
	s.dx, s.dz, s.held = 0, 0, false
	if f == nil || s.HP == 0 || s.Cleared {
		return ""
	}
	if s.HP*2 <= f.MaxHP && f.Potions > 0 && f.PotionCD == 0 {
		return "potion"
	}
	if f.Pack != nil {
		target, nearest := -1, math.Inf(1)
		for i := range f.Pack {
			h := &f.Pack[i]
			if h.HP == 0 {
				continue
			}
			if d := math.Hypot(s.X-h.X, s.Z-h.Z); d < nearest {
				target, nearest = i, d
			}
		}
		if target < 0 || f.Respawn > 0 {
			return ""
		}
		h := &f.Pack[target]
		reach := f.reach()
		if nearest > reach-.15 {
			if dx, dz := h.X-s.X, h.Z-s.Z; math.Hypot(dx, dz) > 1e-6 {
				length := math.Hypot(dx, dz)
				s.dx, s.dz = dx/length, dz/length
			}
		}
		if f.FireCD == 0 && nearest <= f.FireRadius {
			return "fire"
		}
		if nearest <= reach {
			s.held = true
			return "attack"
		}
		return ""
	}
	dx, dz := eliteX-s.X, eliteZ-s.Z
	distance := math.Hypot(dx, dz)
	if s.Loot {
		if distance > 1.6 {
			if distance > 1e-6 {
				s.dx, s.dz = dx/distance, dz/distance
			}
			return ""
		}
		return "pickup"
	}
	if s.Warning > 0 {
		// Sidestep the red sector and wait out the telegraph before attacking.
		if s.slamRisk(s.X, s.Z) > 0 {
			s.dodgeSlam()
		}
		return ""
	}
	if distance > 1.65 {
		s.dx, s.dz = dx/distance, dz/distance
		return ""
	}
	if f.FireCD == 0 {
		return "fire"
	}
	s.held = true
	return "attack"
}

// slamRisk measures how far a point is from leaving the elite slam sector and
// outer radius (0 means safe). It mirrors resolveSlam and telegraph.gdshader.
func (s *encounter) slamRisk(x, z float64) float64 {
	dx, dz := x-eliteX, z-eliteZ
	radial := eliteSlamRadius - math.Hypot(dx, dz)
	if radial <= 0 {
		return 0
	}
	along := dx*s.AimX + dz*s.AimZ
	across := math.Abs(dx*s.AimZ - dz*s.AimX)
	side := along*.47 - across*.883
	if along <= 0 || side <= 0 {
		return 0
	}
	return math.Min(radial, side)
}

// dodgeSlam walks one step toward the in-bounds neighboring point with the
// lowest slam risk; ties keep the earlier candidate for deterministic runs.
func (s *encounter) dodgeSlam() {
	bestX, bestZ, best := s.X, s.Z, s.slamRisk(s.X, s.Z)
	for i := range 16 {
		angle := float64(i) * math.Pi / 8
		nx := min(maxFieldX, max(minFieldX, s.X+math.Cos(angle)*moveStep))
		nz := min(maxFieldZ, max(minFieldZ, s.Z+math.Sin(angle)*moveStep))
		if risk := s.slamRisk(nx, nz); risk < best-1e-9 {
			best = risk
			bestX, bestZ = nx, nz
		}
	}
	if dx, dz := bestX-s.X, bestZ-s.Z; math.Hypot(dx, dz) > 1e-9 {
		s.dx, s.dz = dx/moveStep, dz/moveStep
	}
}

// drinkPotion spends one charge for a flat heal. The tick that drinks skips
// movement and combat so the potion has a visible cost.
func (s *encounter) drinkPotion() bool {
	f := s.Field
	if f == nil || s.HP == 0 || s.Cleared || f.Potions <= 0 || f.PotionCD > 0 || s.HP >= f.MaxHP {
		return false
	}
	healed := min(f.MaxHP-s.HP, potionHeal)
	s.HP += healed
	f.Healed = healed
	f.Potions--
	f.PotionCD = potionCooldown
	return true
}

func (h *hound) tick(s *encounter, slot int) {
	if h.HP == 0 {
		return
	}
	if h.Frozen > 0 {
		return
	}
	d := math.Hypot(s.X-h.X, s.Z-h.Z)
	fromHome := math.Hypot(s.X-h.homeX, s.Z-h.homeZ)
	if h.cooldown > 0 {
		h.cooldown--
	}
	if h.Mode == "patrol" {
		if d > 2.55 {
			angle := float64(s.Tick)*.037 + float64(slot)*2.1
			h.approach(h.homeX+.34*math.Sin(angle), h.homeZ+.28*math.Cos(angle), .026)
			return
		}
		h.Mode = "chase"
	}
	if fromHome > 3.7 || h.Mode == "return" {
		h.Mode = "return"
		h.Bite = 0
		h.approach(h.homeX, h.homeZ, .153)
		if h.X == h.homeX && h.Z == h.homeZ {
			h.Mode, h.HP = "patrol", houndHP
			h.threat = [2]int{}
			h.Focus = 0
		}
		return
	}
	if h.Bite > 0 {
		h.Bite--
		if h.Bite == 0 {
			if d <= 1.26 {
				s.hurt(7)
			}
			h.cooldown = 24
		}
		return
	}
	// Approach different sides of the player instead of stacking all three models.
	angle := float64(slot-1)*2*math.Pi/packSize + .22
	x := min(4.4, max(-2.6, s.X+1.08*math.Cos(angle)))
	z := min(1.85, max(-2.8, s.Z+1.08*math.Sin(angle)))
	if d <= 1.14 && h.cooldown == 0 && math.Hypot(h.X-x, h.Z-z) <= .32 {
		h.Bite = 9
	} else {
		h.approach(x, z, .105)
	}
}

func (s *encounter) hitHound(h *hound, amount int) {
	if h.HP == 0 {
		return
	}
	h.threat[s.Field.seat] += min(h.HP, amount)
	h.HP = max(0, h.HP-amount)
	if h.HP == 0 {
		h.Mode, h.Bite = "dead", 0
		s.rewardHound()
	} else if h.Mode == "patrol" {
		h.Mode = "chase"
	}
}

// Resolve skill at its cast position once, independent of how many snapshots are read.
func (s *encounter) castFire() {
	f := s.Field
	if f.FireCD != 0 || f.Respawn > 0 || s.Loot {
		return
	}
	f.Casts++
	f.FireCD, f.FireX, f.FireZ = fireCooldown, s.X, s.Z
	damage := f.Attack + 50
	if f.Pack == nil {
		if math.Hypot(s.X-eliteX, s.Z-eliteZ) <= f.FireRadius {
			s.hitElite(damage)
		}
		return
	}
	for i := range f.Pack {
		h := &f.Pack[i]
		if math.Hypot(s.X-h.X, s.Z-h.Z) <= f.FireRadius {
			s.hitHound(h, damage)
		}
	}
}

func (s *encounter) packStep() {
	f := s.Field
	if f.Respawn > 0 {
		f.Respawn--
		if f.Respawn == 0 {
			if f.Wave < waveCount {
				f.spawn()
			} else {
				f.Pack = nil
				s.HP = f.MaxHP
				s.rest = 15
			}
		}
		return
	}
	s.finishSwing()
	for i := range f.Pack {
		f.Pack[i].tick(s, i)
		if s.HP == 0 {
			s.Swing = 0
			return
		}
	}
	s.selectTarget()
}

func (s *encounter) selectTarget() {
	f := s.Field
	f.Target = -1
	nearest := math.Inf(1)
	for i := range f.Pack {
		h := &f.Pack[i]
		if h.HP == 0 {
			continue
		}
		if d := math.Hypot(s.X-h.X, s.Z-h.Z); d < nearest {
			f.Target, nearest = i, d
		}
	}
	s.InRange = nearest <= f.reach()
	if f.Target < 0 {
		f.Respawn = respawnTicks
		s.Swing = 0
	} else if s.Swing == 0 && s.held && s.InRange {
		s.Swing = swingPeriod
		f.swingTarget = f.Target
	}
	if s.Swing > swingPeriod-4 {
		f.Target = f.swingTarget
	}
}

func (s *encounter) finishSwing() {
	f := s.Field
	if s.Swing > 0 {
		s.Swing--
		if s.Swing == swingPeriod-4 {
			h := &f.Pack[f.swingTarget]
			if h.HP > 0 && math.Hypot(h.X-s.X, h.Z-s.Z) <= f.reach() {
				s.hitHound(h, f.Attack)
			} else {
				s.Result = "miss"
			}
		}
	}
}
