package main

import (
	"fmt"
	"slices"
	"strings"
)

const (
	eventExchange   = "exchange"
	eventHuntTarget = "hunt_target"
)

type exchangeRule struct {
	Boss     string `json:"boss"`
	Map      string `json:"map"`
	Name     string `json:"name"`
	Location string `json:"location,omitempty"`
	Source   string `json:"source,omitempty"`
	Seal     string `json:"seal"`
	Slot     string `json:"slot"`
	Previous string `json:"previous"`
	Rank     string `json:"rank"`
	Gold     int    `json:"gold"`
	Moon     int    `json:"moon"`
	Marks    int    `json:"marks"`
	Chance   int    `json:"chance"`
}

type huntStepView struct {
	ID           string `json:"id"`
	Name         string `json:"name"`
	Rank         string `json:"rank"`
	RankLabel    string `json:"rank_label"`
	Slot         string `json:"slot"`
	SlotLabel    string `json:"slot_label"`
	LevelReq     int    `json:"level_req"`
	MarksNeed    int    `json:"marks_need"`
	MarksHave    int    `json:"marks_have"`
	KillsLeft    int    `json:"kills_left"`
	Gold         int    `json:"gold"`
	Moon         int    `json:"moon"`
	Chance       int    `json:"chance"`
	Owned        bool   `json:"owned"`
	Equipped     bool   `json:"equipped"`
	Locked       bool   `json:"locked"`
	Unlocked     bool   `json:"unlocked"`
	CanExchange  bool   `json:"can_exchange"`
	DropEligible bool   `json:"drop_eligible"`
	Current      bool   `json:"current,omitempty"`
}

type huntView struct {
	Target           string         `json:"target"`
	Auto             bool           `json:"auto"`
	Name             string         `json:"name"`
	SetID            string         `json:"set_id"`
	SetName          string         `json:"set_name"`
	Boss             string         `json:"boss"`
	BossName         string         `json:"boss_name"`
	Map              string         `json:"map"`
	Location         string         `json:"location"`
	Source           string         `json:"source,omitempty"`
	Seal             string         `json:"seal"`
	SealName         string         `json:"seal_name"`
	Marks            int            `json:"marks"`
	Need             int            `json:"need"`
	KillsLeft        int            `json:"kills_left"`
	Rank             string         `json:"rank"`
	RankLabel        string         `json:"rank_label"`
	Slot             string         `json:"slot"`
	SlotLabel        string         `json:"slot_label"`
	LevelReq         int            `json:"level_req"`
	Unlocked         bool           `json:"unlocked"`
	Complete         bool           `json:"complete"`
	CanExchange      bool           `json:"can_exchange"`
	DropEligible     bool           `json:"drop_eligible"`
	DirectDrop       bool           `json:"direct_drop"`
	Next             string         `json:"next,omitempty"`
	NextName         string         `json:"next_name,omitempty"`
	Prerequisite     string         `json:"prerequisite,omitempty"`
	PrerequisiteName string         `json:"prerequisite_name,omitempty"`
	Chain            []huntStepView `json:"chain"`
}

func validateExchanges(profile *growthProfile) error {
	for id, r := range profile.Exchanges {
		item, ok := profile.Items[id]
		if !ok || item.Kind != kindEquipment || !validActionID(id) || r.Gold <= 0 || r.Moon <= 0 || r.Marks <= 0 || r.Chance < 0 || r.Chance > 100 || r.Map == "" || r.Location == "" || r.Boss == "" ||
			!slices.ContainsFunc(profile.Currencies, func(c currencyRules) bool { return c.ID == r.Seal }) {
			return fmt.Errorf("invalid hunt price or target %s", id)
		}
		if r.Rank == "exclusive" && item.UniqueEffect != nil && r.Previous == "" {
			continue
		}
		category, valid := slotCategoryOf(r.Slot, profile.Slots)
		if !valid || category != item.Slot || item.SetID == "" {
			return fmt.Errorf("invalid hunt slot %s", id)
		}
		if r.Rank == "base" && r.Previous == "" {
			continue
		}
		prev, ok := profile.Exchanges[r.Previous]
		if !ok || prev.Rank != map[string]string{"t9": "base", "t10": "t9", "perfect": "t10"}[r.Rank] || prev.Slot != r.Slot || prev.Boss != r.Boss || profile.Items[r.Previous].SetID != item.SetID {
			return fmt.Errorf("invalid hunt progression %s", id)
		}
	}
	return nil
}

// Each eligible contributor receives one seal and independent personal rolls.
// Keep the ordinary contested boss reward separate from the equipped upgrade path.
func (g *growth) rewardHunt(w *instance, p *player, m *combatMonster) {
	pr := g.ensureProgress(p)
	var exclusive string
	var targets []string
	for id, r := range g.profile.Exchanges {
		if r.Map != w.mapID || r.Boss != m.template {
			continue
		}
		if r.Rank == "exclusive" {
			exclusive = id
			continue
		}
		if r.Previous == "" || pr.level < itemLevelReq(g.profile.Items[id]) {
			continue
		}
		if old, ok := g.ownedItemForInstance(pr, pr.equipment[r.Slot]); ok && old.Item == r.Previous {
			targets = append(targets, id)
		}
	}
	if exclusive == "" {
		return
	}
	rule := g.profile.Exchanges[exclusive]
	if g.currency(pr, rule.Seal) < 1000000000 {
		g.adjustCurrency(pr, rule.Seal, 1)
		p.fighter.version++
	}
	if pr.level < itemLevelReq(g.profile.Items[exclusive]) {
		return
	}
	if g.rng.Intn(100) < rule.Chance {
		g.spawnDrop(w, p, m, exclusive)
	}
	if len(targets) > 0 {
		slices.Sort(targets)
		id := targets[g.rng.Intn(len(targets))]
		if pr.huntTarget != "" && slices.Contains(targets, pr.huntTarget) {
			id = pr.huntTarget
		}
		if g.rng.Intn(100) < g.profile.Exchanges[id].Chance {
			g.spawnDrop(w, p, m, id)
		}
	}
}

func huntRankLabel(rank string) string {
	switch rank {
	case "base":
		return "初铸"
	case "t9":
		return "蚀刻"
	case "t10":
		return "星铸"
	case "perfect":
		return "极境"
	case "exclusive":
		return "首领专属"
	default:
		return rank
	}
}

func huntRankOrder(rank string) int {
	switch rank {
	case "base":
		return 0
	case "t9":
		return 1
	case "t10":
		return 2
	case "perfect":
		return 3
	default:
		return 0
	}
}

func (g *growth) huntSets() []string {
	seen := make(map[string]bool)
	sets := make([]string, 0, len(g.profile.Sets))
	for _, preferred := range []string{"set.redwake", "set.nightguard", "set.tidecall"} {
		if _, ok := g.profile.Sets[preferred]; ok {
			sets = append(sets, preferred)
			seen[preferred] = true
		}
	}
	var extra []string
	for id := range g.profile.Sets {
		if !seen[id] {
			extra = append(extra, id)
		}
	}
	slices.Sort(extra)
	return append(sets, extra...)
}

func (g *growth) preferredHuntSet(pr *progressState, sets []string) string {
	if len(sets) == 0 {
		return ""
	}
	scores := make(map[string]int, len(sets))
	for _, owned := range pr.bag {
		r, exchange := g.profile.Exchanges[owned.Item]
		if !exchange || r.Rank == "exclusive" {
			continue
		}
		item, ok := g.profile.Items[owned.Item]
		if !ok {
			continue
		}
		scores[item.SetID] += 1 + huntRankOrder(r.Rank)
	}
	for _, instance := range pr.equipment {
		owned, ok := g.ownedItemForInstance(pr, instance)
		if !ok {
			continue
		}
		item, ok := g.profile.Items[owned.Item]
		if !ok {
			continue
		}
		if _, exchange := g.profile.Exchanges[owned.Item]; exchange {
			scores[item.SetID] += 5
		}
	}
	best := sets[0]
	for _, id := range sets[1:] {
		if scores[id] > scores[best] {
			best = id
		}
	}
	return best
}

func (g *growth) huntNext(id string) string {
	best := ""
	for candidate, r := range g.profile.Exchanges {
		if r.Previous != id {
			continue
		}
		if best == "" || candidate < best {
			best = candidate
		}
	}
	return best
}

func (g *growth) huntChain(id string) []string {
	r, ok := g.profile.Exchanges[id]
	if !ok {
		return nil
	}
	if r.Rank == "exclusive" {
		return []string{id}
	}
	seen := map[string]bool{id: true}
	start := id
	for r.Previous != "" {
		if seen[r.Previous] {
			break
		}
		previous, exists := g.profile.Exchanges[r.Previous]
		if !exists {
			break
		}
		seen[r.Previous] = true
		start = r.Previous
		r = previous
	}
	chain := make([]string, 0, 4)
	for current := start; current != "" && len(chain) < 8; {
		seen[current] = true
		chain = append(chain, current)
		next := g.huntNext(current)
		if next == "" || seen[next] {
			break
		}
		current = next
	}
	return chain
}

func (g *growth) huntOwnsItem(pr *progressState, itemID string) bool {
	for _, owned := range pr.bag {
		if owned.Item == itemID {
			return true
		}
	}
	return false
}

func (g *growth) huntWearsItem(pr *progressState, itemID string) (bool, bool) {
	r, ok := g.profile.Exchanges[itemID]
	if !ok {
		return false, false
	}
	slot := r.Slot
	if slot == "" {
		slot = g.profile.Items[itemID].Slot
	}
	instance := pr.equipment[slot]
	if instance == "" {
		return false, false
	}
	owned, ok := g.ownedItemForInstance(pr, instance)
	return ok && owned.Item == itemID, ok
}

func (g *growth) huntSlotLabel(r exchangeRule, item itemRules) string {
	key := r.Slot
	if key == "" {
		key = item.Slot
	}
	for _, slot := range g.profile.Slots {
		if slot.Key == key {
			return slot.Label
		}
	}
	category := key
	if resolved, ok := slotCategoryOf(key, g.profile.Slots); ok {
		category = resolved
	} else if r.Slot != "" {
		if resolved, ok := slotCategoryOf(r.Slot, defaultEquipmentSlots); ok {
			category = resolved
		}
	}
	for _, slot := range defaultEquipmentSlots {
		if slot.Category == category {
			return slot.Label
		}
	}
	return key
}

func (g *growth) huntBases(setID string) []string {
	var bases []string
	for id, r := range g.profile.Exchanges {
		item, ok := g.profile.Items[id]
		if ok && r.Rank == "base" && item.SetID == setID {
			bases = append(bases, id)
		}
	}
	slices.SortFunc(bases, func(a, b string) int {
		left := g.profile.Items[a].LevelReq
		right := g.profile.Items[b].LevelReq
		if left != right {
			return left - right
		}
		return strings.Compare(a, b)
	})
	return bases
}

func (g *growth) autoHuntUpgrade(pr *progressState, sets []string, equippedOnly bool) string {
	type candidate struct {
		id       string
		nextRank int
		unlock   int
		order    int
	}
	var candidates []candidate
	for setOrder, setID := range sets {
		for _, baseID := range g.huntBases(setID) {
			chain := g.huntChain(baseID)
			ownedRank := -1
			for index, id := range chain {
				if g.huntOwnsItem(pr, id) {
					ownedRank = index
				}
			}
			if ownedRank < 0 || ownedRank+1 >= len(chain) {
				continue
			}
			nextID := chain[ownedRank+1]
			nextRule := g.profile.Exchanges[nextID]
			previous := chain[ownedRank]
			equipped, _ := g.huntWearsItem(pr, previous)
			if equippedOnly && !equipped {
				continue
			}
			if pr.level < itemLevelReq(g.profile.Items[nextID]) {
				continue
			}
			candidates = append(candidates, candidate{
				id: nextID, nextRank: huntRankOrder(nextRule.Rank),
				unlock: itemLevelReq(g.profile.Items[baseID]), order: setOrder*100 + len(candidates),
			})
		}
	}
	slices.SortFunc(candidates, func(a, b candidate) int {
		if a.nextRank != b.nextRank {
			return a.nextRank - b.nextRank
		}
		if a.order != b.order {
			return a.order - b.order
		}
		return strings.Compare(a.id, b.id)
	})
	if len(candidates) == 0 {
		return ""
	}
	return candidates[0].id
}

func (g *growth) autoHuntTarget(pr *progressState) string {
	sets := g.huntSets()
	if len(sets) == 0 {
		return ""
	}
	preferred := g.preferredHuntSet(pr, sets)
	ordered := []string{preferred}
	for _, id := range sets {
		if id != preferred {
			ordered = append(ordered, id)
		}
	}
	for _, setID := range ordered {
		for _, id := range g.huntBases(setID) {
			if pr.level < itemLevelReq(g.profile.Items[id]) {
				continue
			}
			owned := false
			for _, chainID := range g.huntChain(id) {
				if g.huntOwnsItem(pr, chainID) {
					owned = true
					break
				}
			}
			if !owned {
				return id
			}
		}
		if pr.level < 26 {
			continue
		}
		if id := g.autoHuntUpgrade(pr, []string{setID}, true); id != "" {
			return id
		}
		if id := g.autoHuntUpgrade(pr, []string{setID}, false); id != "" {
			return id
		}
	}
	return ""
}

func (g *growth) huntStepView(pr *progressState, id, target string, marks int) huntStepView {
	r := g.profile.Exchanges[id]
	item := g.profile.Items[id]
	owned := g.huntOwnsItem(pr, id)
	wears, _ := g.huntWearsItem(pr, id)
	levelReq := itemLevelReq(item)
	unlocked := pr.level >= levelReq
	previousOK := r.Previous == ""
	locked := false
	if r.Previous != "" {
		oldInstance := pr.equipment[r.Slot]
		if old, ok := g.ownedItemForInstance(pr, oldInstance); ok && old.Item == r.Previous {
			previousOK = true
			locked = old.Locked
		}
	}
	canExchange := unlocked && marks >= r.Marks && g.currency(pr, "gold") >= r.Gold &&
		g.currency(pr, "moon_essence") >= r.Moon && previousOK && !locked
	if r.Previous == "" && !g.canFit(pr, id, 1) {
		canExchange = false
	}
	dropEligible := false
	if r.Rank == "exclusive" {
		dropEligible = unlocked
	} else if r.Rank != "base" && r.Previous != "" && unlocked {
		dropEligible, _ = g.huntWearsItem(pr, r.Previous)
	}
	killsLeft := 0
	if !owned && marks < r.Marks {
		killsLeft = r.Marks - marks
	}
	return huntStepView{
		ID: id, Name: item.DisplayName, Rank: r.Rank, RankLabel: huntRankLabel(r.Rank),
		Slot: r.Slot, SlotLabel: g.huntSlotLabel(r, item), LevelReq: levelReq,
		MarksNeed: r.Marks, MarksHave: marks, KillsLeft: killsLeft,
		Gold: r.Gold, Moon: r.Moon, Chance: r.Chance,
		Owned: owned, Equipped: wears, Locked: locked, Unlocked: unlocked,
		CanExchange: canExchange, DropEligible: dropEligible, Current: id == target,
	}
}

// huntViewFor is computed from the same bag, equipment and currency records
// used by exchange(). A tracked target never grants an extra roll: it only
// selects which already-eligible personal upgrade roll is attempted.
func (g *growth) huntViewFor(pr *progressState) *huntView {
	if g == nil || pr == nil || len(g.profile.Exchanges) == 0 {
		return nil
	}
	target := pr.huntTarget
	auto := target == ""
	if _, ok := g.profile.Exchanges[target]; !ok {
		target = g.autoHuntTarget(pr)
		auto = true
	}
	if target == "" {
		return nil
	}
	r := g.profile.Exchanges[target]
	item := g.profile.Items[target]
	chainIDs := g.huntChain(target)
	marks := g.currency(pr, r.Seal)
	steps := make([]huntStepView, 0, len(chainIDs))
	var selected huntStepView
	for _, id := range chainIDs {
		step := g.huntStepView(pr, id, target, marks)
		if id == target {
			selected = step
		}
		steps = append(steps, step)
	}
	if selected.ID == "" {
		selected = g.huntStepView(pr, target, target, marks)
	}
	setName := g.profile.Sets[item.SetID].DisplayName
	sealName := r.Seal
	for _, currency := range g.profile.Currencies {
		if currency.ID == r.Seal {
			sealName = currency.DisplayName
			break
		}
	}
	bossName := r.Name
	if bossName == "" {
		bossName = r.Boss
	}
	next := g.huntNext(target)
	nextName := ""
	if next != "" {
		nextName = g.profile.Items[next].DisplayName
	}
	prerequisite := ""
	if r.Previous != "" {
		if matches, _ := g.huntWearsItem(pr, r.Previous); !matches {
			prerequisite = r.Previous
		}
	}
	prerequisiteName := ""
	if prerequisite != "" {
		prerequisiteName = g.profile.Items[prerequisite].DisplayName
	}
	return &huntView{
		Target: target, Auto: auto, Name: item.DisplayName, SetID: item.SetID, SetName: setName,
		Boss: r.Boss, BossName: bossName, Map: r.Map, Location: r.Location, Source: r.Source,
		Seal: r.Seal, SealName: sealName, Marks: marks, Need: r.Marks,
		KillsLeft: selected.KillsLeft, Rank: r.Rank, RankLabel: huntRankLabel(r.Rank),
		Slot: r.Slot, SlotLabel: selected.SlotLabel, LevelReq: selected.LevelReq,
		Unlocked: selected.Unlocked, Complete: selected.Owned, CanExchange: selected.CanExchange,
		DropEligible: selected.DropEligible, DirectDrop: selected.DropEligible,
		Next: next, NextName: nextName, Prerequisite: prerequisite, PrerequisiteName: prerequisiteName,
		Chain: steps,
	}
}

func (g *growth) selectHuntTarget(p *player, f *fighter, target string) bool {
	if g == nil || p == nil || f == nil {
		return false
	}
	if target != "" {
		if _, ok := g.profile.Exchanges[target]; !ok {
			return false
		}
	}
	pr := g.ensureProgress(p)
	pr.huntTarget = target
	f.version++
	return true
}

func (g *growth) finishHuntItem(owned *ownedItem) {
	if g.profile.Exchanges[owned.Item].Rank != "perfect" {
		return
	}
	for i, a := range owned.Affixes {
		_, owned.Affixes[i].Value = g.affixRange(g.profile.Affixes[a.ID], 10)
	}
	owned.Perfect = true
}

func (g *growth) exchange(p *player, f *fighter, id, request string) {
	deny := func(reason string) { g.deny(p, reason, id, request) }
	if !validActionID(request) {
		deny("invalid_request")
		return
	}
	pr := g.ensureProgress(p)
	if old, conflict := g.findInventoryOp(pr, request, eventExchange, id); conflict {
		deny("request_conflict")
		return
	} else if old != nil {
		g.replayInventoryOp(p, old)
		return
	}
	if !f.alive {
		deny("dead")
		return
	}
	r, ok := g.profile.Exchanges[id]
	if !ok {
		deny("invalid_request")
		return
	}
	item := g.profile.Items[id]
	if pr.level < itemLevelReq(item) {
		deny("level_too_low")
		return
	}
	if g.currency(pr, "gold") < r.Gold || g.currency(pr, "moon_essence") < r.Moon || g.currency(pr, r.Seal) < r.Marks {
		deny("insufficient_currency")
		return
	}
	next := ownedItem{Item: id, New: true}
	index := -1
	if r.Previous != "" {
		index = g.bagIndex(pr, pr.equipment[r.Slot])
		if index < 0 || pr.bag[index].Item != r.Previous {
			deny("not_owned")
			return
		}
		old := pr.bag[index]
		if old.Locked {
			deny("locked")
			return
		}
		next.ID, next.Enhance = old.ID, old.Enhance
		if r.Rank == "perfect" {
			next.Affixes = slices.Clone(old.Affixes)
		}
	} else if !g.canFit(pr, id, 1) {
		deny("bag_full")
		return
	}
	if r.Rank != "perfect" {
		next.Affixes, next.Perfect = g.rollItemAffixes(item)
	}
	g.finishHuntItem(&next)
	if g.validateOwnedAffixes(item, next.Affixes, next.Perfect) != nil || next.Enhance > g.enhanceCap(item) {
		deny("invalid_request")
		return
	}

	// No fallible operations after the first mutation. The bag, costs and
	// idempotency receipt travel together in the character checkpoint.
	if index < 0 {
		next.ID = g.nextBagID(pr)
		pr.bag = append(pr.bag, next)
	} else {
		pr.bag[index] = next
		g.syncMax(p, f)
	}
	g.adjustCurrency(pr, "gold", -r.Gold)
	g.adjustCurrency(pr, "moon_essence", -r.Moon)
	g.adjustCurrency(pr, r.Seal, -r.Marks)
	g.recordInventoryOp(pr, inventoryOp{RequestID: request, Op: eventExchange, Payload: id, Item: id, Drop: next.ID, Gold: r.Gold, Moon: r.Moon})
	f.version++
	g.combat.emitEvent(combatEvent{Kind: eventExchange, Source: p.ID, Item: id, Drop: next.ID, Request: request, Gold: r.Gold, Moon: r.Moon, X: p.X, Z: p.Z})
}
