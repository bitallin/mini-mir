package main

import (
	"encoding/json"
	"fmt"
	"math/rand"
	"os"
	"slices"
	"testing"
	"time"
)

type huntContract struct {
	Map, Boss  string
	Slots      []string
	HP, Damage int
	arena      vpMap
	reward     monsterReward
	respawn    float64
}
type huntRecipe struct{ Chance, Pity, Gold, Moon int }
type huntTarget struct {
	Slot  string
	Items []string
}
type huntRules struct {
	PackHP, PackDamage                                                                int
	Hours, PreparationSeconds, TransferSeconds, RecoverySeconds, TrialSeconds, Trials int
	Contracts                                                                         []huntContract
	Ranks                                                                             []huntRecipe
	Perfect                                                                           huntRecipe
}
type huntInput struct {
	Players vpConfig
	Prices  map[string]float64
	Samples []vpOutcome
	Targets map[string][]huntTarget
	Rules   huntRules
}
type huntEvent struct {
	At                     float64
	Boss, Slot, End        string
	Rank                   int
	Drop                   string `json:",omitempty"`
	Salvaged               bool   `json:",omitempty"`
	Exchange               bool   `json:",omitempty"`
	Gold, Moon             int
	IncomeGold, IncomeMoon int
	Item                   *ownedItem     `json:",omitempty"`
	Fights                 []economyFight `json:",omitempty"`
}
type huntResult struct {
	Profile, Family                  string
	Seed                             int64
	Protected                        bool
	Start, End                       float64
	StartGold, StartMoon, Gold, Moon int
	Events                           []huntEvent
	Final                            []labResult
}

// A contract redirects part of the common reward, preserving trophy odds.
func huntTable(reward monsterReward, item string, chance int) monsterReward {
	reward.Drops = slices.Clone(reward.Drops)
	large := 0
	for i, d := range reward.Drops {
		if d.Weight > reward.Drops[large].Weight {
			large = i
		}
	}
	if chance <= 0 || chance > reward.Drops[large].Weight {
		panic("invalid contract probability")
	}
	reward.Drops[large].Weight -= chance
	reward.Drops = append(reward.Drops, growthDropRule{item, chance})
	return reward
}

func huntRank(part huntTarget, o ownedItem) int {
	if o.Item == part.Items[1] || o.Item == part.Items[2] {
		if o.Perfect {
			return 3
		}
		return 2
	}
	if o.Item == part.Items[0] {
		return 1
	}
	return 0
}

// Priorities break ties. A failed boss is deferred until other slots have
// been tried, so one hard encounter cannot starve every other upgrade.
func huntChoose(parts []huntTarget, ranks, blocked map[string]int, attempt int) huntTarget {
	best := parts[0]
	score := func(p huntTarget) int {
		v := ranks[p.Slot]
		if v == 3 {
			return 9
		}
		if blocked[p.Slot] > attempt {
			v += 4
		}
		return v
	}
	for _, p := range parts[1:] {
		if score(p) < score(best) {
			best = p
		}
	}
	return best
}

func (in *huntInput) run(t *testing.T, home mapLayout, sample vpOutcome, profile vpProfile, protected bool, contracts map[string]*huntContract, probes []vpMap) huntResult {
	rules := in.Rules
	cp := sample.Checkpoints[0]
	w := newInstance(home)
	if _, code := w.attachWithCreation(newTestPeer(t), vpToken, true, time.Unix(1700000000, 0)); code != "" {
		t.Fatal(code)
	}
	p, g := w.players[vpToken], w.growth
	if err := g.restoreProgress(p, cp.State); err != nil {
		t.Fatal(err)
	}
	p.fighter = nil
	f := w.combat.ensureFighter(p)
	pr := p.progress
	// Replaced pieces stay in the bag for the whole 60-hour hunt. Use the
	// largest bag the profile allows so a long run cannot fail on a full bag.
	pr.bagCapacity = g.maxCapacity()
	out := huntResult{Profile: sample.Profile, Family: sample.Family, Seed: sample.Seed, Protected: protected, Start: cp.Seconds, End: float64(rules.Hours * 3600), StartGold: g.currency(pr, "gold"), StartMoon: g.currency(pr, "moon_essence")}
	parts := in.Targets[sample.Family]
	lab := labInput{Seconds: rules.TrialSeconds, Prices: in.Prices}
	snapshot := func() labCheckpoint { return labCheckpoint{Threshold: 26, State: g.exportProgress(p)} }
	check := func() []labResult {
		saved := snapshot()
		var results []labResult
		for _, arena := range probes {
			for j := 0; j < rules.Trials; j++ {
				results = append(results, lab.duel(t, arena, saved, profile, sample.Seed+int64(j)*10000019, labVariant{}))
			}
		}
		return results
	}
	last := check()
	// Match each pair across arms but avoid identical drop streams across policies.
	stream := sample.Seed + int64(slices.Index(in.Players.Profiles, profile))*1000000007
	loot := rand.New(rand.NewSource(stream + 450010))
	g.rng = rand.New(rand.NewSource(stream + 450011))
	now, previous := cp.Seconds, ""
	pity, blocked, ranks := map[string]int{}, map[string]int{}, map[string]int{}
	// Reuse only identical loadout, encounter and seed results between kills.
	type key struct {
		boss string
		seed int64
	}
	cache := map[key]labResult{}
	for n := 0; now < out.End; n++ {
		for _, part := range parts {
			old, _ := g.ownedItemForInstance(pr, pr.equipment[part.Slot])
			ranks[part.Slot] = huntRank(part, old)
		}
		part := huntChoose(parts, ranks, blocked, n)
		slot := part.Slot
		c := contracts[slot]
		rank := ranks[slot]
		if rank == 3 {
			break
		} // all nine perfect
		recipe := rules.Perfect
		if rank < 2 {
			recipe = rules.Ranks[rank]
		}
		target := part.Items[min(rank, 1)]
		if previous != c.Map {
			now += float64(rules.TransferSeconds)
		}
		previous = c.Map
		now += float64(rules.PreparationSeconds) + c.respawn
		if now >= out.End {
			break
		}
		seed := sample.Seed + int64(n%rules.Trials)*10000019
		k := key{c.Boss, seed}
		fight, ok := cache[k]
		if !ok {
			fight = lab.duel(t, c.arena, snapshot(), profile, seed, labVariant{})
			cache[k] = fight
		}
		now += fight.Seconds
		if now > out.End {
			break
		}
		e := huntEvent{At: now, Slot: slot, Boss: c.Boss, Rank: rank, End: fight.End}
		if fight.End != "clear" {
			blocked[slot] = n + len(parts)
			now += float64(rules.RecoverySeconds)
			out.Events = append(out.Events, e)
			continue
		}
		pity[slot]++
		table := huntTable(c.reward, target, recipe.Chance)
		e.Drop = table.dropAt(loot.Intn(100))
		old, _ := g.ownedItemForInstance(pr, pr.equipment[slot])
		var next ownedItem
		if e.Drop != "" {
			rolled := labRoll(t, g, e.Drop)
			if e.Drop == target && (rank < 2 || rolled.Perfect || lab.cost(g, rolled) > lab.cost(g, old)) {
				next = rolled
			} else if g.profile.Items[e.Drop].UniqueEffect == nil {
				if !g.addToBagOwned(pr, rolled, 1) {
					t.Fatal("salvage bag full")
				}
				id := pr.bag[len(pr.bag)-1].ID
				gold, moon := g.currency(pr, "gold"), g.currency(pr, "moon_essence")
				g.salvageItems(w, p, f, []string{id}, true, fmt.Sprintf("contract.%d", n))
				if g.bagIndex(pr, id) >= 0 {
					t.Fatal("salvage rejected", id)
				}
				e.IncomeGold = g.currency(pr, "gold") - gold
				e.IncomeMoon = g.currency(pr, "moon_essence") - moon
				e.Salvaged = true
			}
		}
		if protected && pity[slot] >= recipe.Pity && next.Item == "" && g.currency(pr, "gold") >= recipe.Gold && g.currency(pr, "moon_essence") >= recipe.Moon {
			if rank < 2 {
				next = labRoll(t, g, target)
			} else {
				// Keep the chosen stat combination. Do not invent affixes or exceed caps.
				next = ownedItem{Item: target, Affixes: slices.Clone(old.Affixes), Perfect: true}
				for i, a := range next.Affixes {
					_, next.Affixes[i].Value = g.affixRange(g.profile.Affixes[a.ID], 10)
				}
				if err := g.validateOwnedAffixes(g.profile.Items[target], next.Affixes, true); err != nil {
					t.Fatal(err)
				}
			}
			e.Exchange = true
		}
		if next.Item != "" {
			if target == part.Items[1] && next.Perfect {
				next.Item = part.Items[2]
				if err := g.validateOwnedAffixes(g.profile.Items[next.Item], next.Affixes, true); err != nil {
					t.Fatal(err)
				}
			}
			if !g.addToBagOwned(pr, next, 1) {
				t.Fatal("upgrade bag full")
			}
			next = pr.bag[len(pr.bag)-1]
			g.equip(w, p, f, next.ID, slot)
			if pr.equipment[slot] != next.ID {
				t.Fatal("equip rejected", next)
			}
			if e.Exchange {
				e.Gold, e.Moon = recipe.Gold, recipe.Moon
				g.adjustCurrency(pr, "gold", -recipe.Gold)
				g.adjustCurrency(pr, "moon_essence", -recipe.Moon)
			}
			if huntRank(part, next) > rank {
				pity[slot] = 0
			}
			e.Item = &next
			after := check()
			for j, b := range after {
				e.Fights = append(e.Fights, economyFight{[]string{"pack", "boss"}[j/rules.Trials], sample.Seed + int64(j%rules.Trials)*10000019, last[j], b})
			}
			last = after
			clear(cache)
		}
		out.Events = append(out.Events, e)
	}
	out.Final = last
	out.Gold, out.Moon = g.currency(pr, "gold"), g.currency(pr, "moon_essence")
	return out
}

func TestEndgameHunts(t *testing.T) {
	path := os.Getenv("HUNT_WORLD")
	if path == "" {
		t.Skip("run make balance-endgame")
	}
	var in huntInput
	raw, err := os.ReadFile(path + ".cfg")
	if err != nil {
		t.Fatal(err)
	}
	if err = json.Unmarshal(raw, &in); err != nil {
		t.Fatal(err)
	}
	configs, err := loadWorldConfigs(path, in.Players.Maps)
	if err != nil {
		t.Fatal(err)
	}
	contracts := map[string]*huntContract{}
	rules := in.Rules
	for i := range rules.Contracts {
		c := &rules.Contracts[i]
		layout := configs[c.Map].Layout
		c.arena = labArena(layout, []string{c.Boss}, rules.TrialSeconds*vpHz)
		m := c.arena.layout.Combat.Monsters[c.Boss]
		m.Stats.MaxHP, m.Stats.AttackDamage = c.HP, c.Damage
		c.arena.layout.Combat.Monsters[c.Boss] = m
		c.reward = layout.Growth.Monsters[c.Boss]
		c.respawn = float64(layout.Combat.Monsters[c.Boss].Timings.RespawnTicks) / float64(vpHz)
		for _, slot := range c.Slots {
			contracts[slot] = c
		}
	}
	stages := in.Players.Economy.Stages
	final := stages[len(stages)-1]
	probes := []vpMap{labArena(configs[final.Map].Layout, final.Pack, rules.TrialSeconds*vpHz), contracts["weapon"].arena}
	for _, id := range final.Pack {
		m := probes[0].layout.Combat.Monsters[id]
		m.Stats.MaxHP, m.Stats.AttackDamage = rules.PackHP, rules.PackDamage
		probes[0].layout.Combat.Monsters[id] = m
	}
	results := make([]huntResult, 2*len(in.Samples))
	profiles := map[string]vpProfile{}
	for _, p := range in.Players.Profiles {
		profiles[p.Name] = p
	}
	t.Run("campaigns", func(t *testing.T) {
		for i, s := range in.Samples {
			for j := 0; j < 2; j++ {
				t.Run(fmt.Sprintf("%s-%d-%d", s.Profile, i, j), func(t *testing.T) {
					t.Parallel()
					results[2*i+j] = in.run(t, configs[in.Players.Home].Layout, s, profiles[s.Profile], j == 1, contracts, probes)
				})
			}
		}
	})
	if t.Failed() {
		return
	}
	raw, err = json.Marshal(results)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(path+".result", raw, 0600); err != nil {
		t.Fatal(err)
	}
}

func TestHuntContractPreservesExclusiveDrop(t *testing.T) {
	original := monsterReward{Drops: []growthDropRule{{"normal", 84}, {"unique", 4}, {"trophy", 12}}}
	table := huntTable(original, "target", 3)
	counts := map[string]int{}
	for i := range 100 {
		counts[table.dropAt(i)]++
	}
	if counts["normal"] != 81 || counts["unique"] != 4 || counts["trophy"] != 12 || counts["target"] != 3 || original.Drops[0].Weight != 84 {
		t.Fatal(counts, original)
	}
}

func TestHuntSelection(t *testing.T) {
	parts := []huntTarget{{Slot: "weapon"}, {Slot: "ring"}, {Slot: "belt"}}
	ranks := map[string]int{"weapon": 1, "ring": 0, "belt": 3}
	blocked := map[string]int{"ring": 8}
	if p := huntChoose(parts, ranks, blocked, 7); p.Slot != "weapon" {
		t.Fatal(p)
	}
	if p := huntChoose(parts, ranks, blocked, 8); p.Slot != "ring" {
		t.Fatal(p)
	}
	if p := huntChoose(parts, ranks, map[string]int{"ring": 8, "weapon": 8}, 7); p.Slot == "belt" {
		t.Fatal("finished slot selected")
	}
}
