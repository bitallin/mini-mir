package main

import (
	"math/rand"
	"testing"
)

// Experimental recipe book. No live RPC, persistence change or free gear.
type legacyPiece struct{ Slot, Item string }
type legacyPlan struct {
	Set  string
	Gear []legacyPiece
}
type legacyRules struct {
	Plans  []legacyPlan
	Routes []struct {
		Level int
		Map   string
	}
	Redeem                  bool
	WaitMinutes, Gold, Moon int
}
type legacyRun struct {
	plan  legacyPlan
	since map[string]int
	rng   *rand.Rand
}

func (r *vpRun) legacySlot(id string) string {
	if r.legacy == nil {
		return ""
	}
	for _, part := range r.legacy.plan.Gear {
		if part.Item == id {
			return part.Slot
		}
	}
	return ""
}

func (r *vpRun) legacyMap(target string) string {
	if r.legacy != nil && r.out.Quests == len(r.quests) {
		for _, route := range r.cfg.Legacy.Routes {
			if r.p.progress.level >= route.Level {
				target = route.Map
			}
		}
	}
	return target
}

// An eligible missing template earns a waiting period, not a free roll.
// Retain the original loot stream, and charge only on successful delivery.
func (r *vpRun) redeem() bool {
	if r.legacy == nil || !r.cfg.Legacy.Redeem {
		return false
	}
	rules, g, pr := r.cfg.Legacy, r.w.growth, r.p.progress
	for _, part := range r.legacy.plan.Gear {
		def := g.profile.Items[part.Item]
		if pr.level < itemLevelReq(def) {
			continue
		}
		if r.ownsTemplate(part.Item) {
			delete(r.legacy.since, part.Item)
			continue
		}
		since, started := r.legacy.since[part.Item]
		if !started {
			r.legacy.since[part.Item] = r.ticks
			continue
		}
		if r.ticks-since < rules.WaitMinutes*60*vpHz {
			continue
		}
		if g.currency(pr, "gold") < rules.Gold || g.currency(pr, "moon_essence") < rules.Moon || !g.canFit(pr, part.Item, 1) {
			return false
		}
		roller := *g
		roller.rng = r.legacy.rng
		aff, perfect := roller.rollItemAffixes(def)
		if err := g.validateOwnedAffixes(def, aff, perfect); err != nil {
			panic(err)
		}
		if !g.addToBagOwned(pr, ownedItem{Item: part.Item, Affixes: aff, Perfect: perfect, New: true}, 1) {
			return false
		}
		g.adjustCurrency(pr, "gold", -rules.Gold)
		g.adjustCurrency(pr, "moon_essence", -rules.Moon)
		owned := pr.bag[len(pr.bag)-1]
		log := r.out.Economy
		id := "exchange/" + owned.ID
		log.origin[owned.ID] = id
		log.Events = append(log.Events, economyEvent{At: r.out.Seconds, Level: pr.level, Map: r.w.mapID, Kind: "exchange", Item: part.Item, Instance: owned.ID, Drop: id, Gold: rules.Gold, Moon: rules.Moon})
		delete(r.legacy.since, part.Item)
		r.out.Inputs["exchange"]++
		return true
	}
	return false
}
func (r *vpRun) ownsTemplate(id string) bool {
	for _, o := range r.p.progress.bag {
		if o.Item == id {
			return true
		}
	}
	return false
}

func TestLegacyExchangeNoFreeRoll(t *testing.T) {
	h := newGrowthHarness(t, []spawnDef{{ID: "actor.test", Monster: "monster.dummy", X: 7}})
	w := h.world
	p := &player{}
	pr := w.growth.ensureProgress(p)
	r := vpRun{p: p, w: w, cfg: &vpConfig{Legacy: &legacyRules{Redeem: true, Gold: 10, Moon: 2, WaitMinutes: 1}}, legacy: &legacyRun{plan: legacyPlan{Gear: []legacyPiece{{"weapon", "item.lost_moonspine"}}}, since: map[string]int{}, rng: rand.New(rand.NewSource(1))}, out: vpOutcome{Inputs: map[string]int{}, Economy: &economyLog{origin: map[string]string{}}}}
	if r.redeem() {
		t.Fatal("no wait")
	}
	r.ticks = 60 * vpHz
	if r.redeem() {
		t.Fatal("no funds")
	}
	w.growth.adjustCurrency(pr, "gold", 10)
	w.growth.adjustCurrency(pr, "moon_essence", 2)
	if !r.redeem() || len(pr.bag) != 2 || w.growth.currency(pr, "gold") != 0 || w.growth.currency(pr, "moon_essence") != 0 {
		t.Fatal("exchange settlement")
	}
	if r.redeem() {
		t.Fatal("duplicate")
	}
}
