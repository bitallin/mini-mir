package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"math"
	"sort"
	"strings"
)

func itemKindOf(item itemRules) string {
	if item.Kind == "" {
		return kindEquipment
	}
	return item.Kind
}

func itemStackMaxOf(item itemRules) int {
	if itemKindOf(item) == kindEquipment {
		return 1
	}
	if item.StackMax > 0 {
		return item.StackMax
	}
	return 1
}

func ownedCountOf(owned ownedItem) int {
	if owned.Count > 0 {
		return owned.Count
	}
	return 1
}

func validUseRules(use itemUseRules) bool {
	if use.HealHP < 0 || use.HealHP > 2000 || use.HealPct < 0 || use.HealPct > 100 ||
		use.XP < 0 || use.XP > 100000 {
		return false
	}
	if use.Travel != "" {
		if use.Travel != travelModeTown && use.Travel != travelModeRandom {
			return false
		}
		return use.HealHP == 0 && use.HealPct == 0 && use.XP == 0
	}
	return use.HealHP > 0 || use.HealPct > 0 || use.XP > 0
}

func supplyKitSlots(profile *growthProfile, kit []string) int {
	slots := 1 // the starter item always occupies one slot
	stacks := make(map[string]int)
	for _, itemID := range kit {
		item, ok := profile.Items[itemID]
		if !ok {
			continue
		}
		if itemKindOf(item) == kindEquipment {
			slots++
			continue
		}
		stacks[itemID]++
	}
	for itemID, count := range stacks {
		stackMax := itemStackMaxOf(profile.Items[itemID])
		slots += (count + stackMax - 1) / stackMax
	}
	return slots
}

func validateInventoryRules(profile *growthProfile) error {
	currencies := make(map[string]bool, len(profile.Currencies))
	if len(profile.Currencies) > 7 {
		return fmt.Errorf("growth profile %s has too many currencies", profile.ID)
	}
	for _, currency := range profile.Currencies {
		if currency.ID == "" || currency.DisplayName == "" || currency.Icon == "" || currencies[currency.ID] {
			return fmt.Errorf("growth profile %s has an invalid currency", profile.ID)
		}
		currencies[currency.ID] = true
	}
	if len(profile.Currencies) > 0 && !currencies["gold"] {
		return fmt.Errorf("growth profile %s currencies must include gold", profile.ID)
	}
	needsGold := profile.BagExpand != nil
	for _, rule := range profile.Salvage {
		if rule.Gold > 0 || rule.TierGold > 0 || rule.Currencies["gold"] > 0 {
			needsGold = true
		}
	}
	if profile.Enhance != nil {
		for _, cost := range profile.Enhance.Costs {
			if cost.Gold > 0 || cost.Currencies["gold"] > 0 {
				needsGold = true
			}
		}
	}
	if needsGold && !currencies["gold"] {
		return fmt.Errorf("growth profile %s uses gold without defining it", profile.ID)
	}
	if profile.BagExpand != nil {
		expand := profile.BagExpand
		base := profile.Player.BagCapacity
		if expand.Step < 1 || expand.MaxCapacity < base || expand.MaxCapacity > maxBagCapacity ||
			(expand.MaxCapacity-base)%expand.Step != 0 ||
			len(expand.Costs) != (expand.MaxCapacity-base)/expand.Step {
			return fmt.Errorf("growth profile %s has invalid bag_expand", profile.ID)
		}
		for _, cost := range expand.Costs {
			total := 0
			for id, value := range cost {
				if !currencies[id] || value < 0 {
					return fmt.Errorf("growth profile %s has invalid bag_expand cost", profile.ID)
				}
				total += value
			}
			if total <= 0 {
				return fmt.Errorf("growth profile %s has empty bag_expand cost", profile.ID)
			}
		}
	}
	if len(profile.Salvage) > 0 {
		for _, rarity := range []string{growthRarityCommon, growthRarityRare, growthRarityEpic} {
			if _, ok := profile.Salvage[rarity]; !ok {
				return fmt.Errorf("growth profile %s salvage rules are missing %s", profile.ID, rarity)
			}
		}
	}
	for rarity, rule := range profile.Salvage {
		if rarity != growthRarityCommon && rarity != growthRarityRare && rarity != growthRarityEpic {
			return fmt.Errorf("growth profile %s has unknown salvage rarity %s", profile.ID, rarity)
		}
		if rule.Gold < 0 || rule.TierGold < 0 {
			return fmt.Errorf("growth profile %s has invalid salvage rule %s", profile.ID, rarity)
		}
		for id, value := range rule.Currencies {
			if !currencies[id] || value < 0 {
				return fmt.Errorf("growth profile %s salvage %s has invalid currency", profile.ID, rarity)
			}
		}
		for _, entry := range rule.Items {
			item, ok := profile.Items[entry.Item]
			if !ok || itemKindOf(item) != kindMaterial || entry.Count < 1 || entry.TierCount < 0 {
				return fmt.Errorf("growth profile %s salvage %s has invalid item %s", profile.ID, rarity, entry.Item)
			}
		}
	}
	if profile.Enhance != nil {
		enhance := profile.Enhance
		if len(enhance.CapByTier) != 10 || enhance.PercentPerLevel < 0 || enhance.PercentPerLevel > 100 ||
			enhance.MinGain < 0 || enhance.MinGain > 100 {
			return fmt.Errorf("growth profile %s has invalid enhance rules", profile.ID)
		}
		maxCap := 0
		for index, cap := range enhance.CapByTier {
			if cap < 0 || cap > 20 || (index > 0 && cap < enhance.CapByTier[index-1]) {
				return fmt.Errorf("growth profile %s has invalid enhance cap_by_tier", profile.ID)
			}
			if cap > maxCap {
				maxCap = cap
			}
		}
		if len(enhance.Costs) < maxCap {
			return fmt.Errorf("growth profile %s enhance costs do not cover tier caps", profile.ID)
		}
		for index, cost := range enhance.Costs {
			if cost.Gold < 0 {
				return fmt.Errorf("growth profile %s enhance cost %d is invalid", profile.ID, index+1)
			}
			for id, value := range cost.Currencies {
				if !currencies[id] || value < 0 {
					return fmt.Errorf("growth profile %s enhance cost %d has invalid currency", profile.ID, index+1)
				}
			}
			for _, entry := range cost.Items {
				item, ok := profile.Items[entry.Item]
				if !ok || itemKindOf(item) != kindMaterial || entry.Count < 1 || entry.TierCount != 0 {
					return fmt.Errorf("growth profile %s enhance cost %d has invalid item %s", profile.ID, index+1, entry.Item)
				}
			}
		}
	}
	assigned := make(map[string]int)
	for _, item := range profile.Items {
		if item.SetID == "" {
			continue
		}
		if itemKindOf(item) != kindEquipment {
			return fmt.Errorf("growth profile %s non-equipment item %s has a set", profile.ID, item.ID)
		}
		if _, ok := profile.Sets[item.SetID]; !ok {
			return fmt.Errorf("growth profile %s item %s references unknown set %s", profile.ID, item.ID, item.SetID)
		}
		assigned[item.SetID]++
	}
	for setID, rule := range profile.Sets {
		if setID == "" || rule.DisplayName == "" || len(rule.Bonuses) == 0 || assigned[setID] == 0 {
			return fmt.Errorf("growth profile %s has invalid set %s", profile.ID, setID)
		}
		previous := 0
		for _, bonus := range rule.Bonuses {
			if bonus.Pieces < 1 || bonus.Pieces > 11 || bonus.Pieces <= previous {
				return fmt.Errorf("growth profile %s set %s has invalid bonuses", profile.ID, setID)
			}
			if len(bonus.Bonuses) == 0 && bonus.Effect == "" {
				return fmt.Errorf("growth profile %s set %s bonus has no effect", profile.ID, setID)
			}
			if len(bonus.Bonuses) > 4 {
				return fmt.Errorf("growth profile %s set %s bonus has too many stats", profile.ID, setID)
			}
			for stat, value := range bonus.Bonuses {
				if !gearStats[stat] || value < 0 || value > 5000 {
					return fmt.Errorf("growth profile %s set %s has invalid stat %s", profile.ID, setID, stat)
				}
			}
			switch bonus.Effect {
			case "":
				if len(bonus.EffectParams) != 0 {
					return fmt.Errorf("growth profile %s set %s has stray effect params", profile.ID, setID)
				}
			case "ember_echo":
				if len(bonus.Bonuses) != 0 || len(bonus.EffectParams) != 1 ||
					bonus.EffectParams["moonlight_gain_percent"] < 1 || bonus.EffectParams["moonlight_gain_percent"] > 100 {
					return fmt.Errorf("growth profile %s set %s has invalid ember_echo", profile.ID, setID)
				}
			case "moon_resonance":
				if len(bonus.Bonuses) != 0 || len(bonus.EffectParams) != 1 ||
					bonus.EffectParams["refund_percent"] < 1 || bonus.EffectParams["refund_percent"] > 100 {
					return fmt.Errorf("growth profile %s set %s has invalid moon_resonance", profile.ID, setID)
				}
			case "crit_pursuit":
				// The mechanic may share a threshold with ordinary stat bonuses.
				if len(bonus.EffectParams) != 3 ||
					bonus.EffectParams["crits"] < 2 || bonus.EffectParams["crits"] > 10 ||
					bonus.EffectParams["window_ticks"] < 10 || bonus.EffectParams["window_ticks"] > 400 ||
					bonus.EffectParams["percent"] < 10 || bonus.EffectParams["percent"] > 300 {
					return fmt.Errorf("growth profile %s set %s has invalid crit_pursuit", profile.ID, setID)
				}
			case "night_retort":
				// The mechanic may share a threshold with ordinary stat bonuses.
				if len(bonus.EffectParams) != 3 ||
					bonus.EffectParams["hits"] < 2 || bonus.EffectParams["hits"] > 10 ||
					bonus.EffectParams["percent"] < 20 || bonus.EffectParams["percent"] > 300 ||
					bonus.EffectParams["heal_percent"] < 1 || bonus.EffectParams["heal_percent"] > 20 {
					return fmt.Errorf("growth profile %s set %s has invalid night_retort", profile.ID, setID)
				}
			case "tide_surge":
				if len(bonus.EffectParams) != 3 ||
					bonus.EffectParams["window_ticks"] < 20 || bonus.EffectParams["window_ticks"] > 400 ||
					bonus.EffectParams["haste_percent"] < 10 || bonus.EffectParams["haste_percent"] > 200 ||
					bonus.EffectParams["refund_percent"] < 1 || bonus.EffectParams["refund_percent"] > 100 {
					return fmt.Errorf("growth profile %s set %s has invalid tide_surge", profile.ID, setID)
				}
			default:
				return fmt.Errorf("growth profile %s set %s has unknown effect %s", profile.ID, setID, bonus.Effect)
			}
			previous = bonus.Pieces
		}
		if previous > assigned[setID] {
			return fmt.Errorf("growth profile %s set %s needs %d pieces but has %d", profile.ID, setID, previous, assigned[setID])
		}
	}
	return nil
}

func (g *growth) baseCapacity() int {
	if g != nil && g.profile != nil && g.profile.Player.BagCapacity > 0 {
		return g.profile.Player.BagCapacity
	}
	return defaultBagCap
}

func (g *growth) maxCapacity() int {
	base := g.baseCapacity()
	if g != nil && g.profile != nil && g.profile.BagExpand != nil &&
		g.profile.BagExpand.MaxCapacity >= base && g.profile.BagExpand.MaxCapacity <= maxBagCapacity {
		return g.profile.BagExpand.MaxCapacity
	}
	return base
}

func (g *growth) capacity(progress *progressState) int {
	base := g.baseCapacity()
	if progress == nil || progress.bagCapacity <= 0 {
		return base
	}
	if progress.bagCapacity < base || progress.bagCapacity > g.maxCapacity() {
		return base
	}
	return progress.bagCapacity
}

func (g *growth) currencyIDs() []string {
	if g == nil || g.profile == nil {
		return nil
	}
	ids := make([]string, 0, len(g.profile.Currencies))
	for _, currency := range g.profile.Currencies {
		ids = append(ids, currency.ID)
	}
	return ids
}

func (g *growth) currency(progress *progressState, id string) int {
	if progress == nil || progress.currencies == nil {
		return 0
	}
	return progress.currencies[id]
}

func (g *growth) adjustCurrency(progress *progressState, id string, delta int) {
	if progress.currencies == nil {
		progress.currencies = make(map[string]int)
	}
	progress.currencies[id] += delta
	if progress.currencies[id] < 0 {
		progress.currencies[id] = 0
	}
}

func copyCurrencies(source map[string]int) map[string]int {
	if len(source) == 0 {
		return nil
	}
	out := make(map[string]int, len(source))
	for key, value := range source {
		out[key] = value
	}
	return out
}

func (g *growth) normalizeAutoSalvage(rules autoSalvageRules) autoSalvageRules {
	normalized := autoSalvageRules{Enabled: rules.Enabled}
	for _, rarity := range []string{growthRarityCommon, growthRarityRare, growthRarityEpic} {
		for _, selected := range rules.Rarities {
			if selected == rarity {
				normalized.Rarities = append(normalized.Rarities, rarity)
				break
			}
		}
	}
	seenSlots := make(map[string]bool)
	for _, slot := range g.slotDefs() {
		if seenSlots[slot.Category] {
			continue
		}
		seenSlots[slot.Category] = true
		for _, selected := range rules.Slots {
			if selected == slot.Category {
				normalized.Slots = append(normalized.Slots, selected)
				break
			}
		}
	}
	return normalized
}

func (g *growth) validateAutoSalvage(rules autoSalvageRules) bool {
	if len(rules.Rarities) > 3 || len(rules.Slots) > len(g.slotDefs()) {
		return false
	}
	seen := make(map[string]bool, len(rules.Rarities))
	for _, rarity := range rules.Rarities {
		if seen[rarity] || (rarity != growthRarityCommon && rarity != growthRarityRare && rarity != growthRarityEpic) {
			return false
		}
		seen[rarity] = true
	}
	seenSlots := make(map[string]bool, len(rules.Slots))
	validSlots := make(map[string]bool)
	for _, slot := range g.slotDefs() {
		validSlots[slot.Category] = true
	}
	for _, slot := range rules.Slots {
		if seenSlots[slot] || !validSlots[slot] {
			return false
		}
		seenSlots[slot] = true
	}
	return !rules.Enabled || (len(rules.Rarities) > 0 && len(rules.Slots) > 0)
}

func autoSalvageRulesEqual(left, right autoSalvageRules) bool {
	if left.Enabled != right.Enabled || len(left.Rarities) != len(right.Rarities) ||
		len(left.Slots) != len(right.Slots) {
		return false
	}
	for index := range left.Rarities {
		if left.Rarities[index] != right.Rarities[index] {
			return false
		}
	}
	for index := range left.Slots {
		if left.Slots[index] != right.Slots[index] {
			return false
		}
	}
	return true
}

func copyAutoSalvage(rules autoSalvageRules) autoSalvageRules {
	return autoSalvageRules{
		Enabled:  rules.Enabled,
		Rarities: append([]string(nil), rules.Rarities...),
		Slots:    append([]string(nil), rules.Slots...),
	}
}

func (g *growth) setAutoSalvage(p *player, f *fighter, enabled bool, rarities, slots []string) {
	if !f.alive {
		g.deny(p, "dead", "", "")
		return
	}
	raw := autoSalvageRules{Enabled: enabled, Rarities: rarities, Slots: slots}
	if !g.validateAutoSalvage(raw) {
		g.deny(p, "invalid_auto_salvage", "", "")
		return
	}
	next := g.normalizeAutoSalvage(raw)
	progress := g.ensureProgress(p)
	if autoSalvageRulesEqual(progress.autoSalvage, next) {
		return
	}
	progress.autoSalvage = next
	f.version++
}

func copyInventoryOps(source []inventoryOp) []inventoryOp {
	if len(source) == 0 {
		return nil
	}
	out := make([]inventoryOp, 0, len(source))
	for _, entry := range source {
		entry.Items = append([]string(nil), entry.Items...)
		out = append(out, entry)
	}
	return out
}

func (g *growth) bagIndex(progress *progressState, instance string) int {
	for index, owned := range progress.bag {
		if owned.ID == instance {
			return index
		}
	}
	return -1
}

func (g *growth) bagSlotsNeeded(bag []ownedItem, item itemRules, count int) int {
	if count <= 0 {
		return 0
	}
	if itemKindOf(item) != kindEquipment {
		stackMax := itemStackMaxOf(item)
		remaining := count
		for _, owned := range bag {
			if owned.Item != item.ID || owned.Locked {
				continue
			}
			room := stackMax - ownedCountOf(owned)
			if room <= 0 {
				continue
			}
			take := min(room, remaining)
			remaining -= take
			if remaining == 0 {
				return 0
			}
		}
		return (remaining + stackMax - 1) / stackMax
	}
	return count
}

func (g *growth) canFit(progress *progressState, itemID string, count int) bool {
	item, ok := g.profile.Items[itemID]
	if !ok || count <= 0 {
		return false
	}
	return len(progress.bag)+g.bagSlotsNeeded(progress.bag, item, count) <= g.capacity(progress)
}

func (g *growth) ensureBagNext(progress *progressState) {
	for index := range progress.bag {
		id := progress.bag[index].ID
		if !strings.HasPrefix(id, "bag.") {
			continue
		}
		var sequence uint64
		if _, err := fmt.Sscanf(id, "bag.%d", &sequence); err == nil && sequence > progress.bagNext {
			progress.bagNext = sequence
		}
	}
}

func (g *growth) nextBagID(progress *progressState) string {
	g.ensureBagNext(progress)
	for {
		progress.bagNext++
		id := fmt.Sprintf("bag.%d", progress.bagNext)
		if g.bagIndex(progress, id) < 0 {
			return id
		}
	}
}

// addToBag merges stackable items into unlocked stacks first and otherwise
// occupies new slots. It returns false without mutating when space is short.
func (g *growth) addToBag(progress *progressState, itemID, instanceID string, count int, markNew bool) bool {
	item, ok := g.profile.Items[itemID]
	if !ok || count <= 0 {
		return false
	}
	if !g.canFit(progress, itemID, count) {
		return false
	}
	if itemKindOf(item) != kindEquipment {
		stackMax := itemStackMaxOf(item)
		remaining := count
		for index := range progress.bag {
			owned := &progress.bag[index]
			if owned.Item != itemID || owned.Locked {
				continue
			}
			have := ownedCountOf(*owned)
			room := stackMax - have
			if room <= 0 {
				continue
			}
			take := min(room, remaining)
			owned.Count = have + take
			if markNew {
				owned.New = true
			}
			remaining -= take
			if remaining == 0 {
				return true
			}
		}
		for remaining > 0 {
			take := min(stackMax, remaining)
			id := instanceID
			if id == "" || g.bagIndex(progress, id) >= 0 {
				id = g.nextBagID(progress)
			}
			owned := ownedItem{ID: id, Item: itemID, Count: take}
			if markNew {
				owned.New = true
			}
			progress.bag = append(progress.bag, owned)
			instanceID = ""
			remaining -= take
		}
		return true
	}
	id := instanceID
	if id == "" || g.bagIndex(progress, id) >= 0 {
		id = g.nextBagID(progress)
	}
	owned := ownedItem{ID: id, Item: itemID}
	if markNew {
		owned.New = true
	}
	progress.bag = append(progress.bag, owned)
	return true
}

func (g *growth) addToBagOwned(progress *progressState, owned ownedItem, count int) bool {
	item, ok := g.profile.Items[owned.Item]
	if !ok || count <= 0 {
		return false
	}
	if itemKindOf(item) != kindEquipment {
		return g.addToBag(progress, owned.Item, owned.ID, count, owned.New)
	}
	if !g.canFit(progress, owned.Item, 1) {
		return false
	}
	id := owned.ID
	if id == "" || g.bagIndex(progress, id) >= 0 {
		id = g.nextBagID(progress)
	}
	owned.ID = id
	owned.Count = 0
	progress.bag = append(progress.bag, owned)
	return true
}

func (g *growth) availableItemCount(progress *progressState, itemID string) int {
	total := 0
	for _, owned := range progress.bag {
		if owned.Item == itemID && !owned.Locked {
			total += ownedCountOf(owned)
		}
	}
	return total
}

func (g *growth) consumeItems(progress *progressState, itemID string, count int) bool {
	if count <= 0 {
		return true
	}
	if g.availableItemCount(progress, itemID) < count {
		return false
	}
	remaining := count
	kept := make([]ownedItem, 0, len(progress.bag))
	for _, owned := range progress.bag {
		if remaining > 0 && owned.Item == itemID && !owned.Locked {
			have := ownedCountOf(owned)
			take := min(have, remaining)
			remaining -= take
			if have-take <= 0 {
				continue
			}
			owned.Count = have - take
		}
		kept = append(kept, owned)
	}
	if remaining != 0 {
		return false
	}
	progress.bag = kept
	return true
}

func (g *growth) enhancedBonuses(item itemRules, enhance int) (int, int, int) {
	if enhance <= 0 {
		return item.AttackBonus, item.DefenseBonus, item.MaxHPBonus
	}
	percent, minGain := 8, 1
	if g != nil && g.profile != nil && g.profile.Enhance != nil {
		percent = g.profile.Enhance.PercentPerLevel
		minGain = g.profile.Enhance.MinGain
	}
	gain := func(base int) int {
		if base <= 0 {
			return 0
		}
		step := (base*percent + 50) / 100
		if step < minGain {
			step = minGain
		}
		return base + step*enhance
	}
	return gain(item.AttackBonus), gain(item.DefenseBonus), gain(item.MaxHPBonus)
}

func (g *growth) enhanceCap(item itemRules) int {
	if g == nil || g.profile == nil || g.profile.Enhance == nil || len(g.profile.Enhance.CapByTier) == 0 {
		return 0
	}
	tier := itemTier(item)
	if tier < 1 {
		tier = 1
	}
	if tier > len(g.profile.Enhance.CapByTier) {
		tier = len(g.profile.Enhance.CapByTier)
	}
	return g.profile.Enhance.CapByTier[tier-1]
}

// setPieceCounts counts distinct equipped set pieces per set id.
func (g *growth) setPieceCounts(progress *progressState) map[string]int {
	counts := make(map[string]int)
	if g == nil || g.profile == nil || len(g.profile.Sets) == 0 || progress == nil {
		return counts
	}
	seenPieces := make(map[string]map[string]bool)
	for _, instance := range progress.equipment {
		owned, ok := g.ownedItemForInstance(progress, instance)
		if !ok {
			continue
		}
		item, ok := g.profile.Items[owned.Item]
		if !ok || item.SetID == "" {
			continue
		}
		pieces := seenPieces[item.SetID]
		if pieces == nil {
			pieces = make(map[string]bool)
			seenPieces[item.SetID] = pieces
		}
		piece := item.ID
		if rule, ok := g.profile.Exchanges[item.ID]; ok {
			piece = rule.Slot
		}
		if pieces[piece] {
			continue
		}
		pieces[piece] = true
		counts[item.SetID]++
	}
	return counts
}

// setBonuses sums the generic stat bonuses of every active 2/4/6 threshold
// across the equipped sets and returns them with the per-set piece counts.
func (g *growth) setBonuses(progress *progressState) (map[string]int, map[string]int) {
	stats := make(map[string]int)
	counts := g.setPieceCounts(progress)
	if g == nil || g.profile == nil || len(counts) == 0 {
		return stats, counts
	}
	setIDs := make([]string, 0, len(counts))
	for setID := range counts {
		setIDs = append(setIDs, setID)
	}
	sort.Strings(setIDs)
	for _, setID := range setIDs {
		rule, ok := g.profile.Sets[setID]
		if !ok {
			continue
		}
		for _, bonus := range rule.Bonuses {
			if counts[setID] < bonus.Pieces {
				continue
			}
			for stat, value := range bonus.Bonuses {
				stats[stat] += value
			}
		}
	}
	return stats, counts
}

// activeSetEffect returns the params of an active threshold rule effect, such
// as ember_echo or moon_resonance.
func (g *growth) activeSetEffect(progress *progressState, effect string) (map[string]int, bool) {
	if g == nil || g.profile == nil || progress == nil || effect == "" {
		return nil, false
	}
	counts := g.setPieceCounts(progress)
	if len(counts) == 0 {
		return nil, false
	}
	setIDs := make([]string, 0, len(counts))
	for setID := range counts {
		setIDs = append(setIDs, setID)
	}
	sort.Strings(setIDs)
	for _, setID := range setIDs {
		rule, ok := g.profile.Sets[setID]
		if !ok {
			continue
		}
		for _, bonus := range rule.Bonuses {
			if bonus.Effect != effect || counts[setID] < bonus.Pieces {
				continue
			}
			params := make(map[string]int, len(bonus.EffectParams))
			for key, value := range bonus.EffectParams {
				params[key] = value
			}
			return params, true
		}
	}
	return nil, false
}

// hasEquippedEffect reports whether any equipped item carries a 传世 rule
// effect. Effects never stack: presence is a boolean.
func (g *growth) hasEquippedEffect(progress *progressState, effectID string) bool {
	if g == nil || g.profile == nil || progress == nil || effectID == "" {
		return false
	}
	for _, instance := range progress.equipment {
		owned, ok := g.ownedItemForInstance(progress, instance)
		if !ok {
			continue
		}
		item, ok := g.profile.Items[owned.Item]
		if !ok || item.UniqueEffect == nil {
			continue
		}
		if item.UniqueEffect.ID == effectID {
			return true
		}
	}
	return false
}

func (g *growth) findInventoryOp(progress *progressState, requestID, op, payload string) (*inventoryOp, bool) {
	for index := range progress.ops {
		entry := &progress.ops[index]
		if entry.RequestID != requestID {
			continue
		}
		if entry.Op == op && entry.Payload == payload {
			return entry, false
		}
		return nil, true
	}
	return nil, false
}

func (g *growth) recordInventoryOp(progress *progressState, entry inventoryOp) {
	progress.ops = append(progress.ops, entry)
	if len(progress.ops) > inventoryOpLogLimit {
		progress.ops = append([]inventoryOp(nil), progress.ops[len(progress.ops)-inventoryOpLogLimit:]...)
	}
}

func (g *growth) replayInventoryOp(p *player, entry *inventoryOp) {
	g.combat.emitEvent(combatEvent{
		Kind: entry.Op, Source: p.ID, Item: entry.Item, Drop: entry.Drop, Count: entry.Count,
		Gold: entry.Gold, Moon: entry.Moon, Capacity: entry.Capacity, Enhance: entry.Enhance,
		Items: append([]string(nil), entry.Items...), Request: entry.RequestID,
		Reason: "duplicate", X: p.X, Z: p.Z,
	})
}

func inventoryPayload(parts ...string) string {
	sum := sha256.Sum256([]byte(strings.Join(parts, "|")))
	return hex.EncodeToString(sum[:16])
}

func (g *growth) lockItem(w *instance, p *player, f *fighter, itemID string, locked bool) {
	if !f.alive {
		g.deny(p, "dead", itemID, "")
		return
	}
	progress := g.ensureProgress(p)
	index := g.bagIndex(progress, itemID)
	if index < 0 {
		g.deny(p, "not_owned", itemID, "")
		return
	}
	if progress.bag[index].Locked == locked {
		return
	}
	progress.bag[index].Locked = locked
	f.version++
	reason := "unlocked"
	if locked {
		reason = "locked"
	}
	g.combat.emitEvent(combatEvent{
		Kind: eventLock, Source: p.ID, Item: progress.bag[index].Item, Drop: itemID,
		Reason: reason, X: p.X, Z: p.Z,
	})
}

func (g *growth) markSeen(w *instance, p *player, f *fighter, itemID string) {
	if !f.alive {
		g.deny(p, "dead", itemID, "")
		return
	}
	progress := g.ensureProgress(p)
	index := g.bagIndex(progress, itemID)
	if index < 0 {
		g.deny(p, "not_owned", itemID, "")
		return
	}
	if !progress.bag[index].New {
		return
	}
	progress.bag[index].New = false
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventSeen, Source: p.ID, Item: progress.bag[index].Item, Drop: itemID, X: p.X, Z: p.Z,
	})
}

func (g *growth) useItem(w *instance, p *player, f *fighter, itemID, requestID string) {
	if requestID == "" {
		g.deny(p, "invalid_request", itemID, "")
		return
	}
	progress := g.ensureProgress(p)
	if existing, conflict := g.findInventoryOp(progress, requestID, eventUse, inventoryPayload(itemID)); conflict {
		g.deny(p, "request_conflict", itemID, requestID)
		return
	} else if existing != nil {
		g.replayInventoryOp(p, existing)
		return
	}
	if !f.alive {
		g.deny(p, "dead", itemID, requestID)
		return
	}
	index := g.bagIndex(progress, itemID)
	if index < 0 {
		g.deny(p, "not_owned", itemID, requestID)
		return
	}
	owned := progress.bag[index]
	item, ok := g.profile.Items[owned.Item]
	if !ok || itemKindOf(item) == kindMaterial || itemKindOf(item) == kindEquipment || item.Use == nil {
		g.deny(p, "not_consumable", itemID, requestID)
		return
	}
	if owned.Locked {
		g.deny(p, "locked", itemID, requestID)
		return
	}
	use := item.Use
	if use.Travel != "" {
		plan, reason := w.checkTravel(p, f, use.Travel, "", true)
		if reason != "" {
			g.deny(p, reason, itemID, requestID)
			return
		}
		remaining := ownedCountOf(owned) - 1
		if remaining <= 0 {
			progress.bag = append(progress.bag[:index], progress.bag[index+1:]...)
		} else {
			progress.bag[index].Count = remaining
		}
		entry := inventoryOp{
			RequestID: requestID, Op: eventUse, Payload: inventoryPayload(itemID), Item: item.ID,
			Drop: itemID, Count: remaining,
		}
		g.recordInventoryOp(progress, entry)
		f.version++
		g.combat.emitEvent(combatEvent{
			Kind: eventUse, Source: p.ID, Item: item.ID, Drop: itemID, Count: remaining,
			Request: requestID, X: p.X, Z: p.Z,
		})
		w.executeTravelPlan(p, f, plan, true)
		return
	}
	amount := 0
	if use.HealHP > 0 || use.HealPct > 0 {
		if f.hp >= f.maxHP {
			g.deny(p, "full_hp", itemID, requestID)
			return
		}
		heal := use.HealHP
		if use.HealPct > 0 {
			heal += int(math.Round(float64(f.maxHP*use.HealPct) / 100.0))
		}
		if heal <= 0 {
			g.deny(p, "not_consumable", itemID, requestID)
			return
		}
		applied := min(heal, f.maxHP-f.hp)
		f.hp += applied
		amount = applied
	}
	if use.XP > 0 {
		if progress.level >= g.profile.Player.MaxLevel {
			g.deny(p, "max_level", itemID, requestID)
			return
		}
		amount = use.XP
	}
	remaining := ownedCountOf(owned) - 1
	if remaining <= 0 {
		progress.bag = append(progress.bag[:index], progress.bag[index+1:]...)
	} else {
		progress.bag[index].Count = remaining
	}
	entry := inventoryOp{
		RequestID: requestID, Op: eventUse, Payload: inventoryPayload(itemID), Item: item.ID,
		Drop: itemID, Count: remaining,
	}
	g.recordInventoryOp(progress, entry)
	if use.XP > 0 {
		g.grantXP(w, p, use.XP)
	}
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventUse, Source: p.ID, Item: item.ID, Drop: itemID, Amount: amount, Count: remaining,
		Request: requestID, X: p.X, Z: p.Z,
	})
}

func (g *growth) splitStack(w *instance, p *player, f *fighter, itemID string, count int, requestID string) {
	if requestID == "" {
		g.deny(p, "invalid_request", itemID, "")
		return
	}
	progress := g.ensureProgress(p)
	payload := inventoryPayload(itemID, fmt.Sprintf("%d", count))
	if existing, conflict := g.findInventoryOp(progress, requestID, eventSplit, payload); conflict {
		g.deny(p, "request_conflict", itemID, requestID)
		return
	} else if existing != nil {
		g.replayInventoryOp(p, existing)
		return
	}
	if !f.alive {
		g.deny(p, "dead", itemID, requestID)
		return
	}
	index := g.bagIndex(progress, itemID)
	if index < 0 {
		g.deny(p, "not_owned", itemID, requestID)
		return
	}
	owned := progress.bag[index]
	item, ok := g.profile.Items[owned.Item]
	if !ok || itemKindOf(item) == kindEquipment || itemStackMaxOf(item) <= 1 {
		g.deny(p, "not_stackable", itemID, requestID)
		return
	}
	if owned.Locked {
		g.deny(p, "locked", itemID, requestID)
		return
	}
	total := ownedCountOf(owned)
	if count < 1 || count >= total {
		g.deny(p, "invalid_count", itemID, requestID)
		return
	}
	if len(progress.bag)+1 > g.capacity(progress) {
		g.deny(p, "bag_full", itemID, requestID)
		return
	}
	newID := g.nextBagID(progress)
	progress.bag[index].Count = total - count
	progress.bag = append(progress.bag, ownedItem{ID: newID, Item: item.ID, Count: count})
	g.recordInventoryOp(progress, inventoryOp{
		RequestID: requestID, Op: eventSplit, Payload: payload, Item: item.ID, Drop: itemID, Count: count,
	})
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventSplit, Source: p.ID, Item: item.ID, Drop: itemID, Count: count,
		Request: requestID, X: p.X, Z: p.Z,
	})
}

func rarityRank(rarity string) int {
	switch rarity {
	case growthRarityEpic:
		return 2
	case growthRarityRare:
		return 1
	default:
		return 0
	}
}

func kindRank(kind string) int {
	switch kind {
	case kindEquipment:
		return 0
	case kindConsumable:
		return 1
	case kindMaterial:
		return 2
	case kindSpecial:
		return 3
	default:
		return 4
	}
}

type salvageGain struct {
	Gold       int
	Moon       int
	Currencies map[string]int
	Materials  map[string]int
}

func addSalvageGain(total *salvageGain, gain salvageGain) {
	total.Gold += gain.Gold
	total.Moon += gain.Moon
	for currency, value := range gain.Currencies {
		total.Currencies[currency] += value
	}
	for item, count := range gain.Materials {
		total.Materials[item] += count
	}
}

func (g *growth) salvageGainOf(owned ownedItem) (salvageGain, bool) {
	gain := salvageGain{Currencies: make(map[string]int), Materials: make(map[string]int)}
	item, ok := g.profile.Items[owned.Item]
	if !ok || itemKindOf(item) != kindEquipment {
		return gain, false
	}
	rule, ok := g.profile.Salvage[item.Rarity]
	if !ok {
		return gain, false
	}
	tier := itemTier(item)
	gain.Gold = rule.Gold + rule.TierGold*(tier-1)
	for currency, value := range rule.Currencies {
		if currency == "gold" {
			gain.Gold += value
			continue
		}
		gain.Currencies[currency] += value
		if currency == "moon_essence" {
			gain.Moon += value
		}
	}
	for _, entry := range rule.Items {
		gain.Materials[entry.Item] += entry.Count + entry.TierCount*(tier-1)
	}
	return gain, true
}

type autoSalvageReceipt struct {
	Count int
	Gold  int
	Moon  int
	Items []string
}

// autoSalvageForSpace frees enough bag slots for an incoming pickup. It only
// considers older equipment selected by the saved rules, never the incoming
// drop, and commits only after the complete salvage yield fits atomically.
func (g *growth) autoSalvageForSpace(progress *progressState, reserve int) (autoSalvageReceipt, bool) {
	var receipt autoSalvageReceipt
	rules := progress.autoSalvage
	if !rules.Enabled || reserve < 1 {
		return receipt, false
	}
	selectedRarity := make(map[string]bool, len(rules.Rarities))
	for _, rarity := range rules.Rarities {
		selectedRarity[rarity] = true
	}
	selectedSlot := make(map[string]bool, len(rules.Slots))
	for _, slot := range rules.Slots {
		selectedSlot[slot] = true
	}
	type candidate struct {
		index int
		owned ownedItem
		item  itemRules
	}
	var candidates []candidate
	for index, owned := range progress.bag {
		item, ok := g.profile.Items[owned.Item]
		if !ok || itemKindOf(item) != kindEquipment || item.Starter || owned.Locked ||
			owned.Perfect || owned.Enhance > 0 || g.isEquipped(progress, owned.ID) {
			continue
		}
		if !selectedRarity[item.Rarity] || !selectedSlot[item.Slot] {
			continue
		}
		if _, ok := g.profile.Salvage[item.Rarity]; !ok {
			continue
		}
		candidates = append(candidates, candidate{index: index, owned: owned, item: item})
	}
	sort.SliceStable(candidates, func(i, j int) bool {
		if rarityRank(candidates[i].item.Rarity) != rarityRank(candidates[j].item.Rarity) {
			return rarityRank(candidates[i].item.Rarity) < rarityRank(candidates[j].item.Rarity)
		}
		if itemTier(candidates[i].item) != itemTier(candidates[j].item) {
			return itemTier(candidates[i].item) < itemTier(candidates[j].item)
		}
		return candidates[i].index < candidates[j].index
	})
	removed := make(map[string]bool)
	total := salvageGain{Currencies: make(map[string]int), Materials: make(map[string]int)}
	for _, pick := range candidates {
		removed[pick.owned.ID] = true
		gain, ok := g.salvageGainOf(pick.owned)
		if !ok {
			continue
		}
		addSalvageGain(&total, gain)
		sim := &progressState{
			bag: make([]ownedItem, 0, len(progress.bag)), currencies: copyCurrencies(progress.currencies),
			bagCapacity: progress.bagCapacity, bagNext: progress.bagNext,
		}
		for _, owned := range progress.bag {
			if !removed[owned.ID] {
				sim.bag = append(sim.bag, owned)
			}
		}
		items := make([]string, 0, len(total.Materials))
		for material, count := range total.Materials {
			if count > 0 {
				items = append(items, material)
			}
		}
		sort.Strings(items)
		fits := true
		for _, material := range items {
			if !g.addToBag(sim, material, "", total.Materials[material], true) {
				fits = false
				break
			}
		}
		if !fits || len(sim.bag)+reserve > g.capacity(progress) {
			continue
		}
		progress.bag = sim.bag
		progress.bagNext = sim.bagNext
		g.adjustCurrency(progress, "gold", total.Gold)
		for currency, value := range total.Currencies {
			g.adjustCurrency(progress, currency, value)
		}
		return autoSalvageReceipt{
			Count: len(removed), Gold: total.Gold, Moon: total.Moon, Items: items,
		}, true
	}
	return receipt, false
}

func (g *growth) sortBag(w *instance, p *player, f *fighter) {
	if !f.alive {
		g.deny(p, "dead", "", "")
		return
	}
	progress := g.ensureProgress(p)
	// Merge unlocked stacks of the same item into the earliest stack.
	merged := make([]ownedItem, 0, len(progress.bag))
	firstStack := make(map[string]int)
	for _, owned := range progress.bag {
		item, ok := g.profile.Items[owned.Item]
		if ok && itemKindOf(item) != kindEquipment && !owned.Locked {
			stackMax := itemStackMaxOf(item)
			if target, exists := firstStack[owned.Item]; exists {
				have := ownedCountOf(merged[target])
				room := stackMax - have
				take := min(room, ownedCountOf(owned))
				if take > 0 {
					merged[target].Count = have + take
					if owned.New {
						merged[target].New = true
					}
					if ownedCountOf(owned)-take <= 0 {
						continue
					}
					owned.Count = ownedCountOf(owned) - take
				}
			}
			if _, exists := firstStack[owned.Item]; !exists {
				firstStack[owned.Item] = len(merged)
			}
		}
		merged = append(merged, owned)
	}
	slotOrder := make(map[string]int)
	for index, slot := range g.slotDefs() {
		if _, exists := slotOrder[slot.Category]; !exists {
			slotOrder[slot.Category] = index
		}
	}
	keyOf := func(owned ownedItem) (int, itemRules) {
		item, _ := g.profile.Items[owned.Item]
		return kindRank(itemKindOf(item)), item
	}
	sort.SliceStable(merged, func(i, j int) bool {
		rankI, itemI := keyOf(merged[i])
		rankJ, itemJ := keyOf(merged[j])
		if rankI != rankJ {
			return rankI < rankJ
		}
		if rarityRank(itemI.Rarity) != rarityRank(itemJ.Rarity) {
			return rarityRank(itemI.Rarity) > rarityRank(itemJ.Rarity)
		}
		if rankI == 0 {
			if itemTier(itemI) != itemTier(itemJ) {
				return itemTier(itemI) > itemTier(itemJ)
			}
			slotI, slotJ := slotOrder[itemI.Slot], slotOrder[itemJ.Slot]
			if slotI != slotJ {
				return slotI < slotJ
			}
			if merged[i].Enhance != merged[j].Enhance {
				return merged[i].Enhance > merged[j].Enhance
			}
			if merged[i].Item != merged[j].Item {
				return merged[i].Item < merged[j].Item
			}
			return merged[i].ID < merged[j].ID
		}
		if merged[i].Item != merged[j].Item {
			return merged[i].Item < merged[j].Item
		}
		if ownedCountOf(merged[i]) != ownedCountOf(merged[j]) {
			return ownedCountOf(merged[i]) > ownedCountOf(merged[j])
		}
		return merged[i].ID < merged[j].ID
	})
	changed := len(merged) != len(progress.bag)
	if !changed {
		for index := range merged {
			if !ownedItemEqual(merged[index], progress.bag[index]) {
				changed = true
				break
			}
		}
	}
	progress.bag = merged
	if changed {
		f.version++
	}
	g.combat.emitEvent(combatEvent{Kind: eventSort, Source: p.ID, X: p.X, Z: p.Z})
}

func (g *growth) salvageItems(w *instance, p *player, f *fighter, itemIDs []string, includePerfect bool, requestID string) {
	if requestID == "" {
		g.deny(p, "invalid_request", "", "")
		return
	}
	progress := g.ensureProgress(p)
	sortedIDs := append([]string(nil), itemIDs...)
	sort.Strings(sortedIDs)
	payload := inventoryPayload(append([]string{fmt.Sprintf("perfect=%t", includePerfect)}, sortedIDs...)...)
	if existing, conflict := g.findInventoryOp(progress, requestID, eventSalvage, payload); conflict {
		g.deny(p, "request_conflict", "", requestID)
		return
	} else if existing != nil {
		g.replayInventoryOp(p, existing)
		return
	}
	if !f.alive {
		g.deny(p, "dead", "", requestID)
		return
	}
	if len(itemIDs) == 0 || len(itemIDs) > 200 {
		g.deny(p, "invalid_items", "", requestID)
		return
	}
	seenIDs := make(map[string]bool, len(itemIDs))
	selected := make(map[string]bool, len(itemIDs))
	totalGold := 0
	totalMoon := 0
	currencyGain := make(map[string]int)
	materialGain := make(map[string]int)
	for _, id := range itemIDs {
		if seenIDs[id] {
			g.deny(p, "invalid_items", id, requestID)
			return
		}
		seenIDs[id] = true
		index := g.bagIndex(progress, id)
		if index < 0 {
			g.deny(p, "not_owned", id, requestID)
			return
		}
		owned := progress.bag[index]
		item, ok := g.profile.Items[owned.Item]
		if !ok || itemKindOf(item) != kindEquipment {
			g.deny(p, "not_equipment", id, requestID)
			return
		}
		if item.Starter {
			g.deny(p, "protected", id, requestID)
			return
		}
		if g.isEquipped(progress, id) {
			g.deny(p, "equipped", id, requestID)
			return
		}
		if owned.Locked {
			g.deny(p, "locked", id, requestID)
			return
		}
		if owned.Perfect && !includePerfect {
			g.deny(p, "perfect_protected", id, requestID)
			return
		}
		rule, ok := g.profile.Salvage[item.Rarity]
		if !ok {
			g.deny(p, "salvage_unavailable", id, requestID)
			return
		}
		tier := itemTier(item)
		totalGold += rule.Gold + rule.TierGold*(tier-1)
		for currency, value := range rule.Currencies {
			currencyGain[currency] += value
			if currency == "moon_essence" {
				totalMoon += value
			}
		}
		for _, entry := range rule.Items {
			materialGain[entry.Item] += entry.Count + entry.TierCount*(tier-1)
		}
		selected[id] = true
	}
	materialIDs := make([]string, 0, len(materialGain))
	for id, count := range materialGain {
		if count > 0 {
			materialIDs = append(materialIDs, id)
		} else {
			delete(materialGain, id)
		}
	}
	sort.Strings(materialIDs)
	// Simulate removal and material insertion before touching live state.
	sim := &progressState{
		bag: make([]ownedItem, 0, len(progress.bag)), currencies: copyCurrencies(progress.currencies),
		bagCapacity: progress.bagCapacity, bagNext: progress.bagNext,
	}
	for _, owned := range progress.bag {
		if !selected[owned.ID] {
			sim.bag = append(sim.bag, owned)
		}
	}
	for _, materialID := range materialIDs {
		if !g.addToBag(sim, materialID, "", materialGain[materialID], true) {
			g.deny(p, "bag_full", "", requestID)
			return
		}
	}
	// Commit the simulated bag change as one atomic state update.
	progress.bag = sim.bag
	progress.bagNext = sim.bagNext
	g.adjustCurrency(progress, "gold", totalGold)
	for currency, value := range currencyGain {
		if currency != "gold" {
			g.adjustCurrency(progress, currency, value)
		}
	}
	g.recordInventoryOp(progress, inventoryOp{
		RequestID: requestID, Op: eventSalvage, Payload: payload, Count: len(itemIDs),
		Gold: totalGold, Moon: totalMoon, Items: materialIDs,
	})
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventSalvage, Source: p.ID, Count: len(itemIDs), Gold: totalGold, Moon: totalMoon,
		Items: materialIDs, Request: requestID, X: p.X, Z: p.Z,
	})
}

func (g *growth) expandBag(w *instance, p *player, f *fighter, requestID string) {
	if requestID == "" {
		g.deny(p, "invalid_request", "", "")
		return
	}
	progress := g.ensureProgress(p)
	if existing, conflict := g.findInventoryOp(progress, requestID, eventExpand, "expand"); conflict {
		g.deny(p, "request_conflict", "", requestID)
		return
	} else if existing != nil {
		g.replayInventoryOp(p, existing)
		return
	}
	if !f.alive {
		g.deny(p, "dead", "", requestID)
		return
	}
	base := g.baseCapacity()
	maxCapacity := g.maxCapacity()
	current := g.capacity(progress)
	expand := g.profile.BagExpand
	if expand == nil || current >= maxCapacity || expand.Step <= 0 {
		g.deny(p, "max_capacity", "", requestID)
		return
	}
	stepIndex := (current - base) / expand.Step
	if stepIndex < 0 || stepIndex >= len(expand.Costs) {
		g.deny(p, "max_capacity", "", requestID)
		return
	}
	cost := expand.Costs[stepIndex]
	costIDs := make([]string, 0, len(cost))
	for id := range cost {
		costIDs = append(costIDs, id)
	}
	sort.Strings(costIDs)
	for _, id := range costIDs {
		if g.currency(progress, id) < cost[id] {
			if id == "gold" {
				g.deny(p, "insufficient_gold", "", requestID)
			} else {
				g.deny(p, "insufficient_currency", "", requestID)
			}
			return
		}
	}
	for _, id := range costIDs {
		g.adjustCurrency(progress, id, -cost[id])
	}
	newCapacity := current + expand.Step
	if newCapacity > maxCapacity {
		newCapacity = maxCapacity
	}
	progress.bagCapacity = newCapacity
	g.recordInventoryOp(progress, inventoryOp{
		RequestID: requestID, Op: eventExpand, Payload: "expand", Capacity: newCapacity,
		Gold: cost["gold"], Moon: cost["moon_essence"],
	})
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventExpand, Source: p.ID, Capacity: newCapacity, Gold: cost["gold"],
		Moon: cost["moon_essence"], Request: requestID, X: p.X, Z: p.Z,
	})
}

func (g *growth) enhanceItem(w *instance, p *player, f *fighter, itemID, requestID string) {
	if requestID == "" {
		g.deny(p, "invalid_request", itemID, "")
		return
	}
	progress := g.ensureProgress(p)
	if existing, conflict := g.findInventoryOp(progress, requestID, eventEnhance, itemID); conflict {
		g.deny(p, "request_conflict", itemID, requestID)
		return
	} else if existing != nil {
		g.replayInventoryOp(p, existing)
		return
	}
	if !f.alive {
		g.deny(p, "dead", itemID, requestID)
		return
	}
	index := g.bagIndex(progress, itemID)
	if index < 0 {
		g.deny(p, "not_owned", itemID, requestID)
		return
	}
	owned := progress.bag[index]
	item, ok := g.profile.Items[owned.Item]
	if !ok || itemKindOf(item) != kindEquipment {
		g.deny(p, "not_equipment", itemID, requestID)
		return
	}
	if item.AttackBonus <= 0 && item.DefenseBonus <= 0 && item.MaxHPBonus <= 0 {
		g.deny(p, "not_enhanceable", itemID, requestID)
		return
	}
	capLevel := g.enhanceCap(item)
	if capLevel <= 0 || owned.Enhance >= capLevel || g.profile.Enhance == nil ||
		owned.Enhance >= len(g.profile.Enhance.Costs) {
		g.deny(p, "enhance_cap", itemID, requestID)
		return
	}
	cost := g.profile.Enhance.Costs[owned.Enhance]
	costIDs := make([]string, 0, len(cost.Currencies))
	for id := range cost.Currencies {
		costIDs = append(costIDs, id)
	}
	sort.Strings(costIDs)
	if cost.Gold > 0 && g.currency(progress, "gold") < cost.Gold {
		g.deny(p, "insufficient_gold", itemID, requestID)
		return
	}
	if cost.Gold > 0 && !g.profileHasCurrency("gold") {
		g.deny(p, "insufficient_gold", itemID, requestID)
		return
	}
	for _, id := range costIDs {
		if g.currency(progress, id) < cost.Currencies[id] {
			if id == "gold" {
				g.deny(p, "insufficient_gold", itemID, requestID)
			} else {
				g.deny(p, "insufficient_currency", itemID, requestID)
			}
			return
		}
	}
	for _, material := range cost.Items {
		if g.availableItemCount(progress, material.Item) < material.Count {
			g.deny(p, "insufficient_items", itemID, requestID)
			return
		}
	}
	oldMax := g.maxHP(p)
	for _, material := range cost.Items {
		if !g.consumeItems(progress, material.Item, material.Count) {
			g.deny(p, "insufficient_items", itemID, requestID)
			return
		}
	}
	if cost.Gold > 0 {
		g.adjustCurrency(progress, "gold", -cost.Gold)
	}
	moonSpent := 0
	for _, id := range costIDs {
		g.adjustCurrency(progress, id, -cost.Currencies[id])
		if id == "moon_essence" {
			moonSpent += cost.Currencies[id]
		}
	}
	// Material consumption may have shifted indices for stackables; equipment
	// entries themselves are never consumed, so re-resolve the target index.
	index = g.bagIndex(progress, itemID)
	if index < 0 {
		g.deny(p, "not_owned", itemID, requestID)
		return
	}
	progress.bag[index].Enhance++
	newLevel := progress.bag[index].Enhance
	g.adjustMaxHP(p, f, oldMax)
	g.recordInventoryOp(progress, inventoryOp{
		RequestID: requestID, Op: eventEnhance, Payload: itemID, Item: item.ID, Drop: itemID,
		Enhance: newLevel, Gold: cost.Gold, Moon: moonSpent,
	})
	f.version++
	g.combat.emitEvent(combatEvent{
		Kind: eventEnhance, Source: p.ID, Item: item.ID, Drop: itemID, Enhance: newLevel,
		Gold: cost.Gold, Moon: moonSpent, Request: requestID, X: p.X, Z: p.Z,
	})
}

func ownedItemEqual(a, b ownedItem) bool {
	if a.ID != b.ID || a.Item != b.Item || a.Count != b.Count || a.Perfect != b.Perfect ||
		a.Locked != b.Locked || a.New != b.New || a.Enhance != b.Enhance || len(a.Affixes) != len(b.Affixes) {
		return false
	}
	for index := range a.Affixes {
		if a.Affixes[index] != b.Affixes[index] {
			return false
		}
	}
	return true
}

func (g *growth) profileHasCurrency(id string) bool {
	if g == nil || g.profile == nil {
		return false
	}
	for _, currency := range g.profile.Currencies {
		if currency.ID == id {
			return true
		}
	}
	return false
}
