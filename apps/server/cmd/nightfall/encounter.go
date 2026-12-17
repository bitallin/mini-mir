// Package main runs a local Phase 2 encounter.
// The regular world protocol, saves and rewards are deliberately isolated.
package main

import "math"

const (
	eliteX      = 2.14
	eliteZ      = -1.22
	moveStep    = 4.0 / 20
	windup      = 16 // 0.8 s at 20 Hz
	swingPeriod = 18
)

type intent struct {
	Class  string
	Seq    uint64
	DropID string
	ItemID string
	Order  int
	DX, DZ float64
	// Attack can be held. Pickup and retry are explicit one-shot actions.
	Action string
}

type encounter struct {
	Field                                 *hunt `json:",omitempty"`
	Tick, Round                           uint64
	X, Z                                  float64
	HP, EnemyHP                           int
	Upgraded, Loot, Cleared, JustEquipped bool
	InRange                               bool
	Warning, Swing                        int
	AimX, AimZ                            float64
	Result                                string
	lastSeq                               uint64
	dx, dz                                float64
	age, rest                             int
	held                                  bool
}

func newEncounter() encounter {
	return encounter{HP: 120, EnemyHP: 240, X: -1.15, Z: .62, Round: 1}
}

func (s *encounter) step(in intent) {
	fresh := in.Seq > s.lastSeq
	action := s.readIntent(in)
	if f := s.Field; f != nil {
		f.Healed = 0
	}
	if action == "auto" {
		if f := s.Field; f != nil {
			f.Auto = !f.Auto
			f.AutoWait = 0
		}
		s.dx, s.dz, s.held = 0, 0, false
		return
	}
	if s.HP == 0 || s.Cleared {
		if action == "retry" {
			if s.Field != nil {
				s.retryField()
				return
			}
			next := newEncounter()
			next.Round, next.Tick = s.Round+1, s.Tick
			next.Upgraded, next.lastSeq = s.Upgraded, s.lastSeq
			*s = next
		} else if f := s.Field; f != nil && f.Auto && s.Cleared && s.HP > 0 {
			if f.AutoWait == 0 {
				f.AutoWait = autoRetryTicks
			} else {
				f.AutoWait--
				if f.AutoWait == 0 {
					s.retryField()
				}
			}
		} else if f := s.Field; f != nil {
			f.AutoWait = 0
		}
		return
	}
	if f := s.Field; f != nil && f.Auto && fresh && (math.Hypot(in.DX, in.DZ) > 0 ||
		action == "attack" || action == "fire" || action == "pickup" || action == "swap") {
		f.Auto, f.AutoWait = false, 0
	}
	if action != "potion" && s.Field != nil && s.Field.Auto {
		action = s.autoIntent()
	}
	if action == "potion" {
		if s.drinkPotion() {
			return
		}
		action = ""
		if s.Field != nil && s.Field.Auto {
			action = s.autoIntent()
			if action == "potion" {
				action = ""
			}
		}
	}

	s.advance(action)
	if s.Field != nil && s.Field.Pack != nil {
		if action == "fire" {
			s.castFire()
		}
		s.packStep()
		return
	}
	x, z := s.X-eliteX, s.Z-eliteZ
	d := math.Hypot(x, z)
	s.InRange = d <= 1.8
	if s.Loot {
		if action == "pickup" && s.InRange {
			s.markCleared()
			s.setGear(true)
			if s.Field != nil {
				s.Field.HasMoon = true
			}
			s.JustEquipped = true
		}
		return
	}
	s.separateElite(eliteX, eliteZ)
	s.attackElite(action)
	if s.EnemyHP == 0 {
		return
	}
	x, z = s.X-eliteX, s.Z-eliteZ
	d = math.Hypot(x, z)
	if s.Warning > 0 {
		s.Warning--
		if s.Warning == 0 {
			s.resolveSlam(eliteX, eliteZ, s.AimX, s.AimZ)
			s.rest = 28
		}
	} else if s.rest > 0 {
		s.rest--
	} else if d <= eliteSlamRadius {
		s.Warning = windup
		s.AimX, s.AimZ = x/d, z/d
	}
}

func (s *encounter) markCleared() {
	s.Loot, s.Cleared = false, true
	if f := s.Field; f != nil && f.Auto {
		f.AutoWait = autoRetryTicks
	}
}

func (s *encounter) hitElite(damage int) {
	s.EnemyHP = max(0, s.EnemyHP-damage)
	if s.EnemyHP == 0 {
		s.Warning, s.Swing = 0, 0
		owned := s.Upgraded || (s.Field != nil && s.Field.HasMoon)
		if owned {
			s.markCleared()
		} else {
			s.Loot = true
		}
	}
}

func (s *encounter) readIntent(in intent) string {
	s.Tick++
	s.Result = ""
	action := ""
	if in.Seq > s.lastSeq {
		s.lastSeq, s.age = in.Seq, 0
		length := math.Max(1, math.Hypot(in.DX, in.DZ))
		s.dx, s.dz = in.DX/length, in.DZ/length
		action = in.Action
		s.held = action == "attack"
	}
	s.age++
	if s.age > 6 {
		s.dx, s.dz, s.held = 0, 0, false
	}
	return action
}

func (s *encounter) advance(action string) {
	if f := s.Field; f != nil {
		if f.FireCD > 0 {
			f.FireCD--
		}
		if f.PotionCD > 0 {
			f.PotionCD--
		}
		if action == "swap" && f.Bag == nil && f.HasMoon && s.Swing == 0 && !s.Loot {
			s.setGear(!s.Upgraded)
		}
	}

	// Bound the study to the open road. No claim of full map navigation.
	s.X = min(maxFieldX, max(minFieldX, s.X+s.dx*moveStep))
	s.Z = min(maxFieldZ, max(minFieldZ, s.Z+s.dz*moveStep))
}

func (s *encounter) separateElite(cx, cz float64) {
	x, z := s.X-cx, s.Z-cz
	d := math.Hypot(x, z)
	if d < 1.04 {
		// The elite can spawn on top of the player after the second pack.
		if d < 1e-6 {
			x, z, d = -1, 0, 1
		}
		s.X, s.Z = cx+x*1.04/d, cz+z*1.04/d
	}
}

func (s *encounter) attackElite(action string) {
	if s.Field != nil && action == "fire" {
		s.castFire()
		if s.EnemyHP == 0 {
			return
		}
	}
	if s.Swing > 0 {
		s.Swing--
		if s.Swing == swingPeriod-4 {
			if s.InRange {
				damage := 60
				if s.Upgraded {
					damage = 90
				}
				if s.Field != nil {
					damage = s.Field.Attack
				}
				s.hitElite(damage)
				if s.EnemyHP == 0 {
					return
				}
			} else {
				s.Result = "miss"
			}
		}
	}
	if s.Swing == 0 && s.held && s.InRange {
		s.Swing = swingPeriod
	}
}

func (s *encounter) resolveSlam(cx, cz, aimX, aimZ float64) {
	x, z := s.X-cx, s.Z-cz
	d := math.Hypot(x, z)
	// The world-space sector matches telegraph.gdshader, including its fixed facing.
	along := x*aimX + z*aimZ
	across := math.Abs(x*aimZ - z*aimX)
	if d <= eliteSlamRadius && along*.47 >= across*.883 {
		s.hurt(40)
	} else {
		s.Result = "dodge"
	}
}
