package main

import (
	"encoding/json"
	"fmt"
	"os"
	"testing"
)

type mechMonster struct {
	Monster string
	HP      int
	Damage  int
}
type mechEncounter struct {
	Name     string
	Map      string
	Monsters []mechMonster
}
type mechSample struct {
	Profile, Family string
	Label           string `json:",omitempty"`
	Seed            int64
	State           *playerProgressState
}
type mechInput struct {
	Players    vpConfig
	Samples    []mechSample
	Encounters []mechEncounter
	Prices     map[string]float64
	Trials     int
	Seconds    int
}
type mechFight struct {
	Encounter       string
	Profile, Family string
	Label           string `json:",omitempty"`
	Seed            int64
	Trial           int
	labResult
}

// TestMechanicLab runs paired arena fights on saved character states with a
// traced battle log. tools/balance/mechanics.py compiles two worlds that differ
// only by one set effect and compares the two runs with identical inputs.
func TestMechanicLab(t *testing.T) {
	path := os.Getenv("MECH_WORLD")
	if path == "" {
		t.Skip("run make balance-mechanic")
	}
	var in mechInput
	raw, err := os.ReadFile(path + ".cfg")
	if err != nil {
		t.Fatal(err)
	}
	if err = json.Unmarshal(raw, &in); err != nil {
		t.Fatal(err)
	}
	if in.Trials < 1 || in.Seconds < 1 || in.Seconds > 600 || len(in.Encounters) == 0 || len(in.Samples) == 0 {
		t.Fatal("invalid mechanic lab input")
	}
	configs, err := loadWorldConfigs(path, in.Players.Maps)
	if err != nil {
		t.Fatal(err)
	}
	arenas := make([]vpMap, len(in.Encounters))
	for i, e := range in.Encounters {
		if e.Name == "" || e.Map == "" || len(e.Monsters) == 0 || len(e.Monsters) > 3 {
			t.Fatal("invalid encounter", i)
		}
		if _, ok := configs[e.Map]; !ok {
			t.Fatal("unknown encounter map", e.Map)
		}
		ids := make([]string, len(e.Monsters))
		for j, m := range e.Monsters {
			if m.HP <= 0 || m.Damage <= 0 {
				t.Fatal("invalid encounter monster", e.Name, m.Monster)
			}
			ids[j] = m.Monster
		}
		arena := labArena(configs[e.Map].Layout, ids, in.Seconds*vpHz)
		for j, m := range e.Monsters {
			rules := arena.layout.Combat.Monsters[ids[j]]
			rules.Stats.MaxHP, rules.Stats.AttackDamage = m.HP, m.Damage
			arena.layout.Combat.Monsters[ids[j]] = rules
		}
		arenas[i] = arena
	}
	profiles := map[string]vpProfile{}
	for _, p := range in.Players.Profiles {
		profiles[p.Name] = p
	}
	lab := labInput{Seconds: in.Seconds, Prices: in.Prices, Trace: true}
	out := make([]mechFight, len(in.Samples)*len(arenas)*in.Trials)
	t.Run("fights", func(t *testing.T) {
		for si, s := range in.Samples {
			profile, ok := profiles[s.Profile]
			if !ok {
				t.Fatal("unknown profile", s.Profile)
			}
			for ei, arena := range arenas {
				t.Run(fmt.Sprintf("%d-%d", si, ei), func(t *testing.T) {
					t.Parallel()
					for trial := 0; trial < in.Trials; trial++ {
						cp := labCheckpoint{Threshold: 26, State: s.State}
						seed := s.Seed + int64(trial)*10000019
						res := lab.duel(t, arena, cp, profile, seed, labVariant{})
						index := (si*len(arenas)+ei)*in.Trials + trial
						out[index] = mechFight{Encounter: in.Encounters[ei].Name, Profile: s.Profile,
							Family: s.Family, Label: s.Label, Seed: s.Seed, Trial: trial, labResult: res}
					}
				})
			}
		}
	})
	if t.Failed() {
		return
	}
	raw, err = json.Marshal(out)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(path+".result", raw, 0600); err != nil {
		t.Fatal(err)
	}
}
