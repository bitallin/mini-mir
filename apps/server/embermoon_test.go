package main

import (
	"fmt"
	"math/rand"
	"testing"
)

func TestEmbermoonExchange(t *testing.T) {
	configs := travelLoadConfigs(t, "map.embermoon_city", "map.frostfall_outpost")
	h := newTravelHarness(t, configs, "map.embermoon_city")
	p, f, g := h.player(), h.fighter(), h.w.growth
	pr := g.ensureProgress(p)
	if len(g.profile.Exchanges) != 113 {
		t.Fatal("incomplete exchange catalog")
	}
	g.exchange(p, f, "item.redwake_ring", "too-low")
	if len(pr.ops) != 0 {
		t.Fatal("level gate")
	}
	pr.level = 26
	g.exchange(p, f, "item.redwake_ring", "unpaid")
	if len(pr.ops) != 0 {
		t.Fatal("unpaid")
	}
	for _, c := range g.profile.Currencies {
		g.adjustCurrency(pr, c.ID, 10000000)
	}
	for id, recipe := range g.profile.Exchanges {
		if recipe.Rank != "base" && recipe.Rank != "exclusive" {
			continue
		}
		instance := ""
		for _, suffix := range []string{"", "_t9", "_t10", "_t10_perfect"} {
			key := id + suffix
			r := g.profile.Exchanges[key]
			gold, moon, marks := g.currency(pr, "gold"), g.currency(pr, "moon_essence"), g.currency(pr, r.Seal)
			request := "buy." + key
			g.exchange(p, f, key, request)
			g.exchange(p, f, key, request)
			g.exchange(p, f, "item.redwake_armor", request)
			if gold-g.currency(pr, "gold") != r.Gold || moon-g.currency(pr, "moon_essence") != r.Moon || marks-g.currency(pr, r.Seal) != r.Marks {
				t.Fatalf("charge %s", key)
			}
			if suffix == "" {
				instance = pr.bag[len(pr.bag)-1].ID
				category := g.profile.Items[key].Slot
				if _, ok := g.resolveEquipSlot(pr, instance, g.profile.Items[key], category+"_2"); ok {
					t.Fatal("secondary slot accepted")
				}
				g.equip(h.w, p, f, instance, r.Slot)
				if g.equippedSlot(pr, instance) == "" {
					t.Fatalf("equip %s", key)
				}
			}
			owned, ok := g.findOwned(pr, instance)
			if !ok || owned.Item != key || (r.Rank == "perfect" && !owned.Perfect) {
				t.Fatalf("bad award %s", key)
			}
			if recipe.Rank == "exclusive" {
				break
			}
			if suffix == "" {
				i := g.bagIndex(pr, instance)
				pr.bag[i].Locked = true
				g.exchange(p, f, key+"_t9", "locked."+key)
				if pr.bag[i].Item != key {
					t.Fatal("locked upgrade")
				}
				pr.bag[i].Locked = false
			}
		}
	}
	other := newTravelHarness(t, configs, "map.frostfall_outpost")
	if err := other.w.growth.restoreProgress(other.player(), g.exportProgress(p)); err != nil {
		t.Fatal(err)
	}
}

func TestEmbermoonBossHunts(t *testing.T) {
	maps := []string{"map.bonecrypt_4", "map.drowned_mire_4", "map.cinder_forge_4", "map.frostcrow_keep_4", "map.abyssal_moonwell_4"}
	configs := travelLoadConfigs(t, maps...)
	for _, mid := range maps {
		h := newTravelHarness(t, configs, mid)
		p, g := h.player(), h.w.growth
		f := h.fighter()
		pr := g.ensureProgress(p)
		pr.level = 26
		count := 0
		for id, r := range g.profile.Exchanges {
			if r.Map != mid {
				continue
			}
			if r.Rank == "exclusive" || r.Rank == "t9" {
				r.Chance = 100
				g.profile.Exchanges[id] = r
			}
			if r.Rank == "base" && g.profile.Items[id].SetID == "set.redwake" {
				g.adjustCurrency(pr, r.Seal, r.Marks)
				g.adjustCurrency(pr, "moon_essence", r.Moon)
				g.adjustCurrency(pr, "gold", r.Gold)
				g.exchange(p, f, id, fmt.Sprintf("setup%d", count))
				g.equip(h.w, p, f, pr.bag[len(pr.bag)-1].ID, r.Slot)
				count++
			}
		}
		found := false
		for _, m := range h.w.combat.monsters {
			rules := h.w.combat.profile.Monsters[m.template]
			if rules.Boss == nil {
				continue
			}
			p.X, p.Z = m.x, m.z
			g.rewardBossKill(h.w, p, m, rules.Boss)
			ranks := map[string]bool{}
			for _, d := range g.drops {
				if d.Owner != p.ID {
					continue
				}
				r := g.profile.Exchanges[d.Item]
				if g.currency(pr, r.Seal) != 1 || r.Boss != m.template {
					t.Fatal("wrong hunt credit")
				}
				ranks[r.Rank] = true
			}
			if !ranks["exclusive"] || !ranks["t9"] {
				t.Fatalf("%s drops %v", mid, ranks)
			}
			found = true
		}
		if !found {
			t.Fatal("missing boss " + mid)
		}
	}
}

func TestEmbermoonActionAndDefense(t *testing.T) {
	const mid = "map.embermoon_city"
	h := newTravelHarness(t, travelLoadConfigs(t, mid), mid)
	w, p, f := h.w, h.player(), h.fighter()
	g := w.growth
	pr := g.ensureProgress(p)
	pr.level = 26
	id, request := "item.exclusive_fen", "exchange-01"
	r := g.profile.Exchanges[id]
	g.adjustCurrency(pr, r.Seal, r.Marks)
	g.adjustCurrency(pr, "gold", r.Gold)
	g.adjustCurrency(pr, "moon_essence", r.Moon)
	seq := uint64(1)
	msg := actionMessage{Type: "action", Action: eventExchange, ItemID: &id, RequestID: &request, ActionSeq: seq}
	if !validAction(msg) {
		t.Fatal("exchange protocol")
	}
	before := len(pr.bag)
	for len(pr.bag) < g.capacity(pr) {
		pr.bag = append(pr.bag, ownedItem{Item: id})
	}
	apply := func(n uint64) {
		w.applyAction(h.token, h.peer, actionInput{Action: eventExchange, Seq: n, ItemID: id, RequestID: request})
	}
	apply(1)
	if g.currency(pr, "gold") != r.Gold || len(pr.ops) != 0 {
		t.Fatal("full bag charged")
	}
	pr.bag = pr.bag[:before]
	apply(2)
	apply(3)
	if len(pr.bag) != before+1 || g.currency(pr, "gold") != 0 {
		t.Fatal("retry was not atomic")
	}
	g.equip(w, p, f, pr.bag[before].ID, "necklace")
	f.maxHP, f.hp = 1000, 490
	w.combat.applyPlayerDamage(w, p, 100, "monster.test")
	if f.hp != 398 {
		t.Fatalf("reed heart left %d HP", f.hp)
	}
	pr.skills["skill.iron_vow"] = 1
	pr.quickbar[0], pr.quickbar[1] = "skill.flame_wheel", "skill.iron_vow"
	pr.skills["skill.flame_wheel"] = 1
	f.mp = 100
	f.tideTicks = 1
	if w.combat.autoSkillFor(p, f, 1) != "skill.iron_vow" {
		t.Fatal("surge defense priority")
	}
}

func TestEmbermoonHuntRecommendation(t *testing.T) {
	configs := travelLoadConfigs(t, "map.embermoon_city", "map.frostfall_outpost")
	h := newTravelHarness(t, configs, "map.embermoon_city")
	p, g := h.player(), h.w.growth
	pr := g.ensureProgress(p)
	pr.level = 18
	if got := g.autoHuntTarget(pr); got != "item.redwake_belt" {
		t.Fatalf("level 18 recommendation=%q, want first base item", got)
	}
	view := g.huntViewFor(pr)
	if view == nil || view.Location == "" || view.Source == "" || view.BossName == "" {
		t.Fatalf("level 18 hunt view is missing client-facing display fields: %+v", view)
	}
	pr.level = 26
	bases := g.huntBases("set.redwake")
	if len(bases) != 9 {
		t.Fatalf("redwake base count=%d, want 9", len(bases))
	}
	ownedIDs := make(map[string]bool)
	addOwned := func(id string) {
		if ownedIDs[id] {
			return
		}
		pr.bag = append(pr.bag, ownedItem{ID: "hunt.test." + id, Item: id})
		ownedIDs[id] = true
	}
	equipStage := func(rankIndex int) {
		pr.equipment = make(map[string]string)
		pr.equipped = ""
		for _, base := range bases {
			chain := g.huntChain(base)
			if len(chain) != 4 {
				t.Fatalf("hunt chain %s length=%d, want 4", base, len(chain))
			}
			id := chain[rankIndex]
			addOwned(id)
			rule := g.profile.Exchanges[id]
			item := g.profile.Items[id]
			slot := rule.Slot
			if slot == "" {
				slot = item.Slot
			}
			instance := "hunt.test." + id
			pr.equipment[slot] = instance
			if slot == slotWeapon {
				pr.equipped = instance
			}
		}
	}
	for _, base := range bases {
		addOwned(base)
	}
	pr.equipment = make(map[string]string)
	wantEtched := g.huntChain("item.redwake_belt")[1]
	if got := g.autoHuntTarget(pr); got != wantEtched {
		t.Fatalf("complete bases recommendation=%q, want etched %q", got, wantEtched)
	}
	equipStage(1)
	wantStarforged := g.huntChain("item.redwake_belt")[2]
	if got := g.autoHuntTarget(pr); got != wantStarforged {
		t.Fatalf("etched stage recommendation=%q, want starforged %q", got, wantStarforged)
	}
	equipStage(2)
	wantPerfect := g.huntChain("item.redwake_belt")[3]
	if got := g.autoHuntTarget(pr); got != wantPerfect {
		t.Fatalf("starforged stage recommendation=%q, want perfect %q", got, wantPerfect)
	}
}

func TestEmbermoonHuntTargetLifecycle(t *testing.T) {
	configs := travelLoadConfigs(t, "map.embermoon_city", "map.frostfall_outpost")
	h := newTravelHarness(t, configs, "map.embermoon_city")
	p, f, g := h.player(), h.fighter(), h.w.growth
	pr := g.ensureProgress(p)
	pr.level = 26
	target := "item.redwake_belt_t9"
	empty := ""
	badTarget := "bad target"
	if !validAction(actionMessage{Type: "action", ActionSeq: 1, Action: eventHuntTarget, Target: &target}) {
		t.Fatal("valid hunt_target action was rejected by protocol validation")
	}
	if !validAction(actionMessage{Type: "action", ActionSeq: 2, Action: eventHuntTarget, Target: &empty}) {
		t.Fatal("empty hunt_target action (restore auto) was rejected")
	}
	if validAction(actionMessage{Type: "action", ActionSeq: 3, Action: eventHuntTarget}) ||
		validAction(actionMessage{Type: "action", ActionSeq: 4, Action: eventHuntTarget, Target: &badTarget}) {
		t.Fatal("malformed hunt_target action passed protocol validation")
	}
	versionBefore := f.version
	h.action(actionInput{Seq: 1, Action: eventHuntTarget, Target: target})
	if pr.huntTarget != target || f.version <= versionBefore {
		t.Fatalf("locked target=%q version=%d, want %q after %d", pr.huntTarget, f.version, target, versionBefore)
	}
	h.step(2)
	packet := h.drainSnapshot()
	foundEvent := false
	if packet.Combat != nil {
		for _, event := range packet.Combat.Events {
			if event.Kind == eventHuntTarget && event.Source == p.ID && event.Target == target && event.Reason == "selected" {
				foundEvent = true
				break
			}
		}
	}
	if !foundEvent {
		t.Fatalf("hunt_target snapshot event missing: %+v", packet.Combat)
	}
	h.action(actionInput{Seq: 2, Action: eventHuntTarget, Target: "item.not_a_hunt_target"})
	if pr.huntTarget != target {
		t.Fatalf("invalid target replaced lock: %q", pr.huntTarget)
	}
	denied := false
	for index := len(h.w.combat.events) - 1; index >= 0; index-- {
		event := h.w.combat.events[index]
		if event.Kind == eventDenied && event.Source == p.ID {
			denied = event.Reason == "invalid_hunt_target"
			break
		}
	}
	if !denied {
		t.Fatalf("invalid hunt target did not emit invalid_hunt_target: %+v", h.w.combat.events)
	}
	h.action(actionInput{Seq: 3, Action: eventHuntTarget, Target: ""})
	if pr.huntTarget != "" {
		t.Fatalf("empty target did not restore automatic tracking: %q", pr.huntTarget)
	}
	autoView := g.huntViewFor(pr)
	if autoView == nil || !autoView.Auto || autoView.Target == target {
		t.Fatalf("automatic hunt view mismatch after unlock: %+v", autoView)
	}
	h.action(actionInput{Seq: 4, Action: eventHuntTarget, Target: target})
	saved := g.exportProgress(p)
	if saved.HuntTarget != target {
		t.Fatalf("exported hunt target=%q, want %q", saved.HuntTarget, target)
	}
	other := newTravelHarness(t, configs, "map.embermoon_city")
	if err := other.w.growth.restoreProgress(other.player(), saved); err != nil {
		t.Fatalf("restore valid hunt target: %v", err)
	}
	otherProgress := other.w.growth.ensureProgress(other.player())
	restoredView := other.w.growth.huntViewFor(otherProgress)
	if restoredView == nil || restoredView.Target != target || restoredView.Auto {
		t.Fatalf("restored hunt view mismatch: %+v", restoredView)
	}
	invalidSaved := *saved
	invalidSaved.HuntTarget = "item.not_a_hunt_target"
	if err := other.w.growth.restoreProgress(other.player(), &invalidSaved); err == nil {
		t.Fatal("invalid saved hunt target was accepted")
	}
	if other.w.growth.ensureProgress(other.player()).huntTarget != target {
		t.Fatal("failed restore mutated the existing hunt lock")
	}
}

func TestEmbermoonHuntRewardRolls(t *testing.T) {
	configs := travelLoadConfigs(t, "map.cinder_forge_4")
	const bossTemplate = "monster.forge_tyrant"
	newCase := func(seed int64, equipRing bool) (*travelHarness, *growth, *player, *progressState, *combatMonster) {
		h := newTravelHarness(t, configs, "map.cinder_forge_4")
		p, g := h.player(), h.w.growth
		pr := g.ensureProgress(p)
		pr.level = 26
		equipTravelGear := func(instanceID, itemID, slot string) {
			item := g.profile.Items[itemID]
			affixes, perfect := g.rollItemAffixes(item)
			pr.bag = append(pr.bag, ownedItem{ID: instanceID, Item: itemID, Affixes: affixes, Perfect: perfect})
			pr.equipment[slot] = instanceID
			if slot == slotWeapon {
				pr.equipped = instanceID
			}
			g.syncMax(p, p.fighter)
			p.fighter.version++
		}
		equipTravelGear("hunt.test.helmet", "item.redwake_helmet", "helmet")
		if equipRing {
			equipTravelGear("hunt.test.ring", "item.redwake_ring", "ring_1")
		}
		var boss *combatMonster
		for _, monster := range h.w.combat.monsters {
			if monster.template == bossTemplate {
				boss = monster
				break
			}
		}
		if boss == nil {
			t.Fatalf("missing %s on cinder forge boss map", bossTemplate)
		}
		for id, rule := range g.profile.Exchanges {
			if rule.Boss != bossTemplate {
				continue
			}
			switch {
			case rule.Rank == "exclusive":
				rule.Chance = 0
			case id == "item.redwake_helmet_t9" || id == "item.redwake_ring_t9":
				rule.Chance = 100
			default:
				rule.Chance = 0
			}
			g.profile.Exchanges[id] = rule
		}
		g.rng = rand.New(rand.NewSource(seed))
		g.drops = nil
		g.dropByID = make(map[string]*groundDrop)
		g.nextDrop = 0
		return h, g, p, pr, boss
	}
	resetDrops := func(g *growth, seed int64) {
		g.drops = nil
		g.dropByID = make(map[string]*groundDrop)
		g.nextDrop = 0
		g.rng = rand.New(rand.NewSource(seed))
	}
	h, g, p, pr, boss := newCase(17, true)
	g.rewardHunt(h.w, p, boss)
	if len(g.drops) != 1 {
		t.Fatalf("untracked boss reward spawned %d drops, want 1", len(g.drops))
	}
	untrackedItem := g.drops[0].Item
	for _, tc := range []struct {
		target string
		want   string
	}{
		{"item.redwake_ring_t9", "item.redwake_ring_t9"},
		{"item.redwake_helmet_t9", "item.redwake_helmet_t9"},
	} {
		pr.huntTarget = tc.target
		resetDrops(g, 17)
		g.rewardHunt(h.w, p, boss)
		if len(g.drops) != 1 || g.drops[0].Item != tc.want {
			got := ""
			if len(g.drops) == 1 {
				got = g.drops[0].Item
			}
			t.Fatalf("tracked %s spawned %d drops (first=%q), want one %s", tc.target, len(g.drops), got, tc.want)
		}
	}
	pr.huntTarget = "item.redwake_helmet"
	resetDrops(g, 17)
	g.rewardHunt(h.w, p, boss)
	if len(g.drops) != 1 || g.drops[0].Item != untrackedItem {
		got := ""
		if len(g.drops) == 1 {
			got = g.drops[0].Item
		}
		t.Fatalf("base tracking changed random upgrade result: count=%d item=%q want=%q", len(g.drops), got, untrackedItem)
	}
	hOne, gOne, pOne, prOne, bossOne := newCase(23, false)
	prOne.huntTarget = "item.redwake_ring_t9"
	gOne.rewardHunt(hOne.w, pOne, bossOne)
	if len(gOne.drops) != 1 || gOne.drops[0].Item != "item.redwake_helmet_t9" {
		got := ""
		if len(gOne.drops) == 1 {
			got = gOne.drops[0].Item
		}
		t.Fatalf("ineligible tracked ring spawned %d drops (first=%q), want the worn helmet upgrade", len(gOne.drops), got)
	}
}
