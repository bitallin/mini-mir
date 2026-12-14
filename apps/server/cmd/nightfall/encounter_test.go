package main

import (
	"math"
	"testing"
)

func closeEncounter() encounter {
	s := newEncounter()
	s.X, s.Z = eliteX-1.5, eliteZ
	return s
}

func TestMovement(t *testing.T) {
	s := newEncounter()
	start := s
	s.step(intent{Seq: 1, DX: -1, DZ: 1})
	if math.Abs(math.Hypot(s.X-start.X, s.Z-start.Z)-.2) > 1e-8 {
		t.Fatal("diagonal speed", s)
	}
	for range 5 {
		s.step(intent{})
	}
	before := s
	s.step(intent{Seq: 1, DX: 1})
	if s.X != before.X || s.Z != before.Z {
		t.Fatal("stale input", s)
	}
	for n := range 80 {
		s.step(intent{Seq: uint64(n + 2), DX: -1, DZ: 1, Action: "attack"})
	}
	if s.X != -2.6 || s.Z != 1.85 || s.EnemyHP != 240 || s.Swing != 0 {
		t.Fatal(s)
	}
}

func TestTelegraph(t *testing.T) {
	for _, dodge := range []bool{false, true} {
		s := closeEncounter()
		s.step(intent{})
		if s.Warning != 16 || s.AimX != -1 {
			t.Fatal(s)
		}
		for i := range 15 {
			cmd := intent{Seq: uint64(i + 1)}
			if dodge && i < 6 {
				cmd.DZ = 1
			}
			s.step(cmd)
		}
		if s.HP != 120 || s.AimZ != 0 {
			t.Fatal("early damage or changing aim", s)
		}
		s.step(intent{})
		if (dodge && (s.HP != 120 || s.Result != "dodge")) || (!dodge && s.HP != 80) {
			t.Fatal(s)
		}
	}
}

func TestMissAndCooldown(t *testing.T) {
	s := closeEncounter()
	s.step(intent{Seq: 1, Action: "attack"})
	for range 4 {
		s.step(intent{Seq: s.Tick + 1, DX: -1})
	}
	if s.EnemyHP != 240 || s.Result != "miss" {
		t.Fatal(s)
	}
	s = closeEncounter()
	for range 22 {
		s.step(intent{Seq: s.Tick + 1, Action: "attack"})
	}
	if s.EnemyHP != 180 {
		t.Fatal("cooldown", s)
	}
	s.step(intent{})
	if s.EnemyHP != 120 {
		t.Fatal(s)
	}
}

func TestKillPickupRematch(t *testing.T) {
	s := closeEncounter()
	// The killing hit cancels a warning due on the same tick.
	s.EnemyHP, s.Warning, s.AimX = 60, 5, -1
	for range 5 {
		s.step(intent{Seq: s.Tick + 1, Action: "attack"})
	}
	if !s.Loot || s.Warning != 0 || s.HP != 120 || s.Upgraded {
		t.Fatal(s)
	}
	s.step(intent{Seq: 6, DX: -1})
	s.step(intent{Seq: 7, DX: -1, Action: "pickup"})
	if !s.Loot {
		t.Fatal("distant pickup", s)
	}
	s.step(intent{Seq: 8, DX: 1})
	s.step(intent{Seq: 7, Action: "pickup"})
	if !s.Loot {
		t.Fatal("replayed pickup", s)
	}
	s.step(intent{Seq: 9, Action: "pickup"})
	if s.Loot || !s.Upgraded || !s.Cleared {
		t.Fatal(s)
	}
	s.step(intent{Seq: 10, Action: "retry"})
	if s.Round != 2 || !s.Upgraded || s.Cleared {
		t.Fatal(s)
	}
	s.X, s.Z = eliteX-1.5, eliteZ
	for range 41 {
		s.step(intent{Seq: s.Tick + 1, Action: "attack"})
	}
	if !s.Cleared || s.Loot || s.EnemyHP != 0 {
		t.Fatal(s)
	}
}

func TestDeath(t *testing.T) {
	s := closeEncounter()
	for range 115 {
		s.step(intent{})
	}
	if s.HP != 0 {
		t.Fatal(s)
	}
	s.step(intent{Seq: 1, Action: "attack", DX: -1})
	if s.Swing != 0 || s.X != eliteX-1.5 {
		t.Fatal(s)
	}
	s.step(intent{Seq: 2, Action: "retry"})
	if s.HP != 120 || s.Round != 2 || s.Upgraded {
		t.Fatal(s)
	}
}
