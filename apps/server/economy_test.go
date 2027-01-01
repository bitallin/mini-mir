package main

import (
	"strings"
	"testing"
)

// Observation and counterfactual fights only. Never touch the live run's RNG.
type economyConfig struct {
	ExtraMinutes, Trials, Seconds int
	Prices                        map[string]float64
	Stages                        []labStage
	arenas                        map[int][]vpMap
}
type economyLog struct {
	CompletedAt             float64
	Events                  []economyEvent
	level                   int
	origin                  map[string]string
	beforeEquip, afterEquip *playerProgressState
	salvage                 []string
}
type economyEvent struct {
	At            float64
	Level         int
	Map, Kind     string
	Monster       string         `json:",omitempty"`
	Item          string         `json:",omitempty"`
	Instance      string         `json:",omitempty"`
	Drop          string         `json:",omitempty"`
	Slot          string         `json:",omitempty"`
	Gold          int            `json:",omitempty"`
	Moon          int            `json:",omitempty"`
	Items         []string       `json:",omitempty"`
	Budget        float64        `json:",omitempty"`
	Fights        []economyFight `json:",omitempty"`
	before, after *playerProgressState
}
type economyFight struct {
	Encounter     string
	Seed          int64
	Before, After labResult
}

func (cfg *economyConfig) prepare(configs map[string]worldConfig) {
	cfg.arenas = map[int][]vpMap{}
	for _, s := range cfg.Stages {
		for _, ids := range [][]string{s.Pack, {s.Boss}} {
			cfg.arenas[s.Level] = append(cfg.arenas[s.Level], labArena(configs[s.Map].Layout, ids, cfg.Seconds*vpHz))
		}
	}
}
func (l *economyLog) before(r *vpRun, a actionInput) {
	switch a.Action {
	case "salvage":
		l.salvage = a.Items
	case "equip":
		l.beforeEquip = nil
		if l.origin[a.ItemID] != "" {
			l.beforeEquip = r.w.growth.exportProgress(r.p)
		}
	}
}

func (l *economyLog) record(r *vpRun, e combatEvent) {
	w, p := r.w, r.p
	g := w.growth
	v := economyEvent{At: r.out.Seconds, Level: l.level, Map: w.mapID, Kind: e.Kind}
	switch e.Kind {
	case eventDeath:
		m := w.combat.monsterByID[e.Source]
		if m == nil || e.Target != p.ID {
			return
		}
		v.Kind = "kill"
		v.Monster = m.template
	case eventLoot, eventPickup:
		if e.Reason == "duplicate" || g.profile.Items[e.Item].Slot == "" {
			return
		}
		v.Item, v.Drop = e.Item, w.mapID+"/"+e.Drop
		if e.Kind == eventLoot {
			v.Monster = w.combat.monsterByID[e.Source].template
		} else {
			// The single-player world commits at most one pickup per tick. The server
			// appends gear and may replace a colliding map-local drop ID with a bag ID.
			item := p.progress.bag[len(p.progress.bag)-1]
			if item.Item != e.Item {
				panic("equipment pickup does not match inventory")
			}
			v.Instance = item.ID
			l.origin[item.ID] = v.Drop
			in := labInput{Prices: r.cfg.Economy.Prices}
			v.Budget = in.cost(g, item)
		}
	case eventTalk:
		if e.Reason != "supplied" {
			return
		}
		v.Kind = "kit"
		for _, item := range p.progress.bag {
			if strings.HasPrefix(item.ID, "kit.") {
				v.Items = append(v.Items, item.ID, item.Item)
			}
		}
	case eventEquip:
		v.Slot, v.Instance, v.Item, v.Drop = e.Slot, e.Drop, e.Item, l.origin[e.Drop]
		if v.Drop != "" {
			v.before, v.after = l.beforeEquip, l.afterEquip
			l.beforeEquip, l.afterEquip = nil, nil
		}
	case eventEnhance:
		v.Gold, v.Moon, v.Instance, v.Item = e.Gold, e.Moon, e.Drop, e.Item
	case eventSalvage:
		v.Items, v.Gold, v.Moon = l.salvage, e.Gold, e.Moon
		for _, id := range l.salvage {
			delete(l.origin, id)
		}
	case eventLevelUp:
		l.level = e.Level
		v.Level = e.Level
	case eventDenied:
		if e.Reason != "bag_full" {
			return
		}
		v.Kind = "bag_full"
	default:
		return
	}
	l.Events = append(l.Events, v)
}

func (cfg *economyConfig) replay(t *testing.T, profile vpProfile, o vpOutcome) {
	in := labInput{Seconds: cfg.Seconds, Prices: cfg.Prices}
	for i := range o.Economy.Events {
		e := &o.Economy.Events[i]
		if e.before == nil {
			continue
		}
		stage := cfg.Stages[0].Level
		for _, s := range cfg.Stages {
			if s.Level <= e.Level {
				stage = s.Level
			}
		}
		for k, arena := range cfg.arenas[stage] {
			for j := 0; j < cfg.Trials; j++ {
				seed := o.Seed + int64(stage)*1009 + int64(j)*10000019
				run := func(state *playerProgressState) labResult {
					return in.duel(t, arena, labCheckpoint{State: state}, profile, seed, labVariant{})
				}
				f := economyFight{[]string{"pack", "boss"}[k], seed, run(e.before), run(e.after)}
				e.Fights = append(e.Fights, f)
			}
		}
		e.before, e.after = nil, nil
	}
}
