package main

import (
	"math"
	"testing"
)

func (s *encounter) input(action string) {
	s.step(intent{Seq: s.Tick + 1, Action: action})
}

func TestHoundPatrolChaseLeashAndBite(t *testing.T) {
	s := newField()
	h := &s.Field.Pack[0]
	start := h.Z
	s.input("")
	if h.Mode != "patrol" || start == h.Z {
		t.Fatal(h)
	}
	s.X, s.Z = h.X+.55, h.Z+1.85
	for range 20 {
		s.input("")
		if h.Bite > 0 {
			break
		}
	}
	if h.Mode != "chase" || h.Bite != 9 || s.HP != 120 {
		t.Fatal(h, s.HP)
	}
	s.X, s.Z = -2.6, 1.85
	s.input("")
	if h.Mode != "return" || h.Bite != 0 {
		t.Fatal(h)
	}
	for range 30 {
		s.input("")
	}
	if h.Mode != "patrol" || s.HP != 120 {
		t.Fatal(h, s.HP)
	}
	s.X, s.Z = h.X+.37, h.Z+1
	for range 10 {
		s.input("")
	}
	if s.HP != 113 {
		t.Fatal("expected one confirmed bite", s.HP)
	}
}

func TestFireRangeCooldownAndRewards(t *testing.T) {
	s := newField()
	f := s.Field
	s.X, s.Z = 0, 0
	for i, x := range []float64{1, f.FireRadius, f.FireRadius + .01} {
		f.Pack[i].X, f.Pack[i].Z = x, 0
	}
	s.input("fire")
	if f.Pack[0].HP != 40 || f.Pack[1].HP != 40 || f.Pack[2].HP != 150 {
		t.Fatal(f.Pack)
	}
	for range fireCooldown - 1 {
		s.input("fire")
	}
	if f.Casts != 1 || f.FireCD != 1 {
		t.Fatal(f)
	}
	s.input("fire")
	if f.Casts != 2 || f.Kills != 2 || f.XP != 50 {
		t.Fatal(f)
	}
	s.hitHound(&f.Pack[0], 100)
	if f.Kills != 2 || f.XP != 50 {
		t.Fatal("duplicate reward", f)
	}
}

func TestFieldProgression(t *testing.T) {
	s := newField()
	f := s.Field
	for wave := 1; wave <= waveCount; wave++ {
		for i := range f.Pack {
			s.hitHound(&f.Pack[i], 150)
		}
		s.input("")
		if f.Respawn != respawnTicks {
			t.Fatal(f)
		}
		for range respawnTicks - 1 {
			s.input("fire")
		}
		if f.Wave != wave || f.Casts != 0 {
			t.Fatal("premature spawn or wasted cast", f)
		}
		s.input("")
	}
	if f.Level != 2 || f.MaxHP != 140 || s.HP != 140 || f.XP != 50 || f.Attack != 68 || f.Pack != nil {
		t.Fatal(f)
	}
	s.X, s.Z = eliteX, eliteZ
	s.input("fire")
	if math.IsNaN(s.X) || math.IsNaN(s.Z) || s.EnemyHP != 122 {
		t.Fatal(s)
	}
	s.input("swap")
	if s.Upgraded {
		t.Fatal("unowned gear")
	}
	s.hitElite(200)
	s.input("pickup")
	if f.Attack != 98 || !f.HasMoon || !s.Upgraded || !s.Cleared {
		t.Fatal(s)
	}
	s.input("retry")
	s.input("swap")
	if s.Upgraded || s.Field.Attack != 68 || !s.Field.HasMoon || s.Field.Level != 2 || s.Field.XP != 50 {
		t.Fatal(s)
	}
	s.input("swap")
	if !s.Upgraded || s.Field.Attack != 98 {
		t.Fatal(s)
	}
	s.HP = 0
	s.input("fire")
	if s.Field.Casts != 0 {
		t.Fatal("dead player cast")
	}
	s.input("retry")
	if s.HP != 140 || !s.Upgraded || s.Field.Kills != 0 {
		t.Fatal(s)
	}
}

func TestFieldTargetLock(t *testing.T) {
	s := newField()
	f := s.Field
	s.X, s.Z = 0, 0
	f.Pack[0].X, f.Pack[0].Z = 1, 0
	s.input("attack")
	if f.Target != 0 || s.Swing == 0 {
		t.Fatal(f)
	}
	f.Pack[0].X = 3
	f.Pack[1].X, f.Pack[1].Z = .5, 0
	for range 4 {
		s.input("")
	}
	if f.Pack[1].HP != houndHP || s.Result != "miss" {
		t.Fatal("windup was redirected", f)
	}
}

func TestAutoFieldClearsWavesEliteAndLoot(t *testing.T) {
	s := newField()
	s.input("auto")
	if !s.Field.Auto {
		t.Fatal("auto toggle did not enable")
	}
	ticks := 0
	for ; ticks < 1200 && !s.Cleared; ticks++ {
		s.step(intent{})
	}
	f := s.Field
	if !s.Cleared || !f.HasMoon || !s.Upgraded || f.Kills != 6 || f.Level != 2 || f.XP != 50 ||
		f.Attack != 98 || f.Casts == 0 || s.HP == 0 {
		t.Fatalf("auto field did not clear in %d ticks: hp=%d %+v", ticks, s.HP, f)
	}
	t.Logf("auto cleared in %d ticks, hp=%d, casts=%d", ticks, s.HP, f.Casts)
	clearTick := s.Tick
	for range 30 {
		s.step(intent{})
	}
	if s.Tick != clearTick+30 || f.Kills != 6 || f.Attack != 98 {
		t.Fatalf("auto changed cleared state: %+v", f)
	}
}

func TestAutoFieldDodgesEliteSlam(t *testing.T) {
	cases := []struct {
		name string
		x, z float64
	}{
		{"open", eliteX + 1.6, eliteZ},
		{"wall", maxFieldX, eliteZ},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			s := newField()
			f := s.Field
			f.Auto = true
			f.Pack = nil
			f.Wave = waveCount
			f.HasMoon = true
			s.Upgraded = true
			s.setGear(true)
			s.HP = f.MaxHP
			s.X, s.Z = tc.x, tc.z
			dx, dz := s.X-eliteX, s.Z-eliteZ
			d := math.Hypot(dx, dz)
			s.Warning = windup
			s.AimX, s.AimZ = dx/d, dz/d
			startHP, startEnemy := s.HP, s.EnemyHP
			for range windup {
				s.step(intent{})
			}
			if s.Result != "dodge" || s.HP != startHP || s.EnemyHP != startEnemy {
				t.Fatalf("auto did not evade slam: hp=%d->%d enemy=%d->%d result=%q pos=(%.2f,%.2f)",
					startHP, s.HP, startEnemy, s.EnemyHP, s.Result, s.X, s.Z)
			}
		})
	}
}

func TestAutoToggleOffStopsAndRetryKeepsToggle(t *testing.T) {
	s := newField()
	s.input("auto")
	for range 20 {
		s.step(intent{})
	}
	s.input("auto")
	if s.Field.Auto {
		t.Fatal("auto toggle did not disable")
	}
	x, z, kills, casts := s.X, s.Z, s.Field.Kills, s.Field.Casts
	for range 80 {
		s.step(intent{})
	}
	if s.X != x || s.Z != z || s.Field.Kills != kills || s.Field.Casts != casts {
		t.Fatalf("manual idle moved or attacked after auto off: %v %v %+v", x, z, s.Field)
	}
	s.input("auto")
	s.Field.Wave = waveCount
	s.Field.Pack = nil
	s.Cleared = true
	s.input("retry")
	if !s.Field.Auto || s.Field.Kills != 0 || s.Field.Pack == nil || s.Cleared {
		t.Fatalf("retry did not keep auto armed: %+v", s.Field)
	}
}

func TestFieldPotionHealCooldownAndLimit(t *testing.T) {
	s := newField()
	f := s.Field
	if f.Potions != potionCharges {
		t.Fatal("initial potions", f.Potions)
	}
	f.Pack = nil
	s.X, s.Z = -2.6, 1.85
	s.HP = 40
	s.input("potion")
	if s.HP != 90 || f.Potions != potionCharges-1 || f.PotionCD != potionCooldown || f.Healed != potionHeal {
		t.Fatalf("potion heal: hp=%d %+v", s.HP, f)
	}
	s.input("potion")
	if s.HP != 90 || f.Potions != potionCharges-1 || f.Healed != 0 || f.PotionCD != potionCooldown-1 {
		t.Fatalf("cooldown did not block: hp=%d %+v", s.HP, f)
	}
	for range potionCooldown {
		s.input("")
	}
	if f.PotionCD != 0 {
		t.Fatal("cooldown did not expire", f.PotionCD)
	}
	s.input("potion")
	if s.HP != 120 || f.Potions != 1 || f.Healed != 30 {
		t.Fatalf("potion cap: hp=%d %+v", s.HP, f)
	}
	for range potionCooldown {
		s.input("")
	}
	s.input("potion")
	if s.HP != 120 || f.Potions != 1 || f.Healed != 0 {
		t.Fatalf("full life consumed potion: hp=%d %+v", s.HP, f)
	}
	s.HP = 30
	f.Potions = 0
	f.PotionCD = 0
	s.input("potion")
	if s.HP != 30 || f.Potions != 0 {
		t.Fatalf("empty potion healed: hp=%d %+v", s.HP, f)
	}
	s.Cleared = true
	s.input("retry")
	if s.Field.Potions != potionCharges || s.Field.PotionCD != 0 || s.Field.Healed != 0 || s.HP != s.Field.MaxHP {
		t.Fatalf("retry did not refill potions: hp=%d %+v", s.HP, s.Field)
	}
}

func TestAutoFieldUsesPotionAtLowLife(t *testing.T) {
	s := newField()
	f := s.Field
	f.Pack = nil
	s.X, s.Z = -2.6, 1.85
	s.HP = 70
	s.input("auto")
	if !f.Auto {
		t.Fatal("auto toggle did not enable")
	}
	s.step(intent{})
	if s.HP != 70 || f.Potions != potionCharges || f.PotionCD != 0 {
		t.Fatalf("auto drank above half life: hp=%d %+v", s.HP, f)
	}
	s.X, s.Z = -2.6, 1.85
	s.HP = 50
	s.step(intent{})
	if s.HP != 100 || f.Potions != potionCharges-1 || f.PotionCD != potionCooldown || f.Healed != potionHeal {
		t.Fatalf("auto did not drink at low life: hp=%d %+v", s.HP, f)
	}
	s.X, s.Z = -2.6, 1.85
	s.HP = 50
	s.step(intent{})
	if s.HP != 50 || f.Potions != potionCharges-1 || f.PotionCD != potionCooldown-1 {
		t.Fatalf("auto drank during cooldown: hp=%d %+v", s.HP, f)
	}
	for f.PotionCD > 0 {
		s.X, s.Z = -2.6, 1.85
		s.step(intent{})
	}
	if f.PotionCD != 0 || s.HP != 50 || f.Potions != potionCharges-1 {
		t.Fatalf("auto waited incorrectly: hp=%d %+v", s.HP, f)
	}
	s.step(intent{})
	if s.HP != 100 || f.Potions != potionCharges-2 || f.Healed != potionHeal || !f.Auto {
		t.Fatalf("auto did not drink after cooldown: hp=%d %+v", s.HP, f)
	}
}

func TestAutoFieldRetriesClearedRound(t *testing.T) {
	s := newField()
	s.input("auto")
	for ticks := 0; ticks < 1200 && !s.Cleared; ticks++ {
		s.step(intent{})
	}
	f := s.Field
	if !s.Cleared || !f.Auto || f.AutoWait != autoRetryTicks {
		t.Fatalf("auto clear did not start retry countdown: round=%d hp=%d %+v", s.Round, s.HP, f)
	}
	clearTick := s.Tick
	for range autoRetryTicks - 1 {
		s.step(intent{})
	}
	if s.Round != 1 || !s.Cleared || f.AutoWait != 1 {
		t.Fatalf("retried before countdown ended: round=%d tick=%d %+v", s.Round, s.Tick, f)
	}
	s.step(intent{})
	f = s.Field
	if s.Round != 2 || s.Cleared || s.Tick != clearTick+autoRetryTicks || f == nil ||
		f.AutoWait != 0 || !f.Auto || f.Pack == nil || f.Level != 2 || f.XP != 50 ||
		f.Attack != 98 || !f.HasMoon || !s.Upgraded || s.HP != 140 || f.MaxHP != 140 ||
		f.Potions != potionCharges || f.PotionCD != 0 {
		t.Fatalf("auto retry state invalid: round=%d tick=%d hp=%d %+v", s.Round, s.Tick, s.HP, f)
	}
}

func TestAutoRetryCancelsAndIgnoresDeath(t *testing.T) {
	s := newField()
	f := s.Field
	s.input("auto")
	s.Cleared = true
	f.AutoWait = autoRetryTicks
	s.HP = f.MaxHP
	for range autoRetryTicks - 1 {
		s.step(intent{})
	}
	if !s.Cleared || s.Round != 1 || f.AutoWait != 1 {
		t.Fatalf("countdown state: round=%d %+v", s.Round, f)
	}
	s.input("auto")
	if f.Auto || f.AutoWait != 0 {
		t.Fatalf("toggle off did not cancel retry: %+v", f)
	}
	for range autoRetryTicks + 5 {
		s.step(intent{})
	}
	if !s.Cleared || s.Round != 1 {
		t.Fatalf("retry ran with auto off: round=%d %+v", s.Round, f)
	}
	s.input("auto")
	if !f.Auto || !s.Cleared || f.AutoWait != 0 {
		t.Fatalf("toggle on cleared auto: %+v", f)
	}
	s.step(intent{})
	if f.AutoWait != autoRetryTicks {
		t.Fatalf("re-enabled auto did not start countdown: %+v", f)
	}
	s.input("retry")
	if s.Round != 2 || s.Cleared || !s.Field.Auto || s.Field.AutoWait != 0 || s.Field.Pack == nil {
		t.Fatalf("manual retry failed during auto countdown: round=%d %+v", s.Round, s.Field)
	}
	d := newField()
	d.HP = 0
	d.input("auto")
	for range autoRetryTicks + 5 {
		d.step(intent{})
	}
	if d.Round != 1 || d.HP != 0 || !d.Field.Auto || d.Field.AutoWait != 0 {
		t.Fatalf("auto retried while dead: round=%d hp=%d %+v", d.Round, d.HP, d.Field)
	}
}

func TestAutoStopsOnManualInput(t *testing.T) {
	s := newField()
	f := s.Field
	s.input("auto")
	startX := s.X
	s.step(intent{Seq: s.Tick + 1, DX: 1})
	if f.Auto || s.X <= startX {
		t.Fatalf("manual movement did not cancel auto: x=%v %+v", s.X, f)
	}
	for range 8 {
		s.step(intent{})
	}
	x, z, casts, kills := s.X, s.Z, f.Casts, f.Kills
	for range 20 {
		s.step(intent{})
	}
	if f.Auto || s.X != x || s.Z != z || f.Casts != casts || f.Kills != kills {
		t.Fatalf("auto resumed after manual movement: x=%v z=%v %+v", s.X, s.Z, f)
	}
	a := newField()
	a.input("auto")
	a.X, a.Z = 0, 0
	a.Field.Pack[0].X, a.Field.Pack[0].Z = 1, 0
	a.step(intent{Seq: a.Tick + 1, Action: "attack"})
	if a.Field.Auto || a.Field.Target != 0 || a.Swing == 0 {
		t.Fatalf("manual attack did not cancel auto: %+v", a)
	}
	b := newField()
	b.input("auto")
	b.X, b.Z = 0, 0
	for i, x := range []float64{1, b.Field.FireRadius, b.Field.FireRadius + .01} {
		b.Field.Pack[i].X, b.Field.Pack[i].Z = x, 0
	}
	b.step(intent{Seq: b.Tick + 1, Action: "fire"})
	if b.Field.Auto || b.Field.Casts != 1 || b.Field.Pack[0].HP != 40 || b.Field.Pack[1].HP != 40 || b.Field.Pack[2].HP != 150 {
		t.Fatalf("manual fire did not cancel auto: %+v", b.Field)
	}
	c := newField()
	c.input("auto")
	c.Field.HasMoon = true
	c.step(intent{Seq: c.Tick + 1, Action: "swap"})
	if c.Field.Auto || !c.Upgraded || c.Field.Attack != 90 {
		t.Fatalf("manual swap did not cancel auto: %+v", c)
	}
	p := newField()
	p.input("auto")
	p.Field.Pack = nil
	p.X, p.Z = -2.6, 1.85
	p.HP = 40
	p.input("potion")
	if !p.Field.Auto || p.HP != 90 || p.Field.Potions != potionCharges-1 {
		t.Fatalf("potion canceled auto: hp=%d %+v", p.HP, p.Field)
	}
}

func TestPackConvergesOnSeparateSides(t *testing.T) {
	s := newField()
	s.X, s.Z = 1.65, -.2
	for range 28 {
		s.input("")
	}
	for i, h := range s.Field.Pack {
		if h.Mode != "chase" || math.Hypot(h.X-s.X, h.Z-s.Z) > 1.14 {
			t.Fatal("not in bite range", h)
		}
		for _, other := range s.Field.Pack[:i] {
			if math.Hypot(h.X-other.X, h.Z-other.Z) < 1.5 {
				t.Fatal("hound overlap", h, other)
			}
		}
	}
}
