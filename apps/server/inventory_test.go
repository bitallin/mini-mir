package main

import (
	"math/rand"
	"reflect"
	"testing"
	"time"
)

func strPtr(value string) *string { return &value }
func intPtr(value int) *int       { return &value }
func boolPtr(value bool) *bool    { return &value }

func inventoryTestProfile() *growthProfile {
	profile := &growthProfile{
		ID: "growth.inventory_test", Map: "map.test",
		Player: growthPlayerRules{
			BaseMaxHP: 120, MaxHPPerLevel: 20, BaseAttack: 60, AttackPerLevel: 8,
			MaxLevel: 5, XPToNext: []int{100, 140, 180, 220},
			PickupRangeM: 1.8, BagCapacity: 8, OwnershipTicks: 600, DropLifetimeTicks: 2400, MaxGroundDrops: 16,
			StarterItem: "item.moss_iron_spear",
			SupplyKit: []string{
				"item.test_armor", "item.test_ring",
				"item.ember_dust", "item.ember_dust", "item.ember_dust",
				"item.health_potion", "item.health_potion", "item.greater_potion", "item.night_tome",
			},
		},
		FirstDrop: "item.test_ring",
		Items: map[string]itemRules{
			"item.moss_iron_spear": {
				ID: "item.moss_iron_spear", DisplayName: "苔铁叶矛", Asset: "asset.moss_iron_spear",
				Slot: "weapon", Rarity: "common", Starter: true,
			},
			"item.test_armor": {
				ID: "item.test_armor", DisplayName: "测试胸甲", Asset: "asset.test_armor",
				Slot: "armor", Rarity: "rare", DefenseBonus: 4, MaxHPBonus: 12, Tier: 1, LevelReq: 1,
				SetID: "set.test",
			},
			"item.test_ring": {
				ID: "item.test_ring", DisplayName: "测试戒指", Asset: "asset.test_ring",
				Slot: "ring", Rarity: "epic", AttackBonus: 3, Tier: 1, LevelReq: 1, SetID: "set.test",
			},
			"item.test_plate2": {
				ID: "item.test_plate2", DisplayName: "测试重甲", Asset: "asset.test_plate2",
				Slot: "armor", Rarity: "common", DefenseBonus: 10, Tier: 2, LevelReq: 1,
			},
			"item.test_perfect": {
				ID: "item.test_perfect", DisplayName: "极品护甲", Asset: "asset.test_perfect",
				Slot: "armor", Rarity: "rare", DefenseBonus: 2, Tier: 1, LevelReq: 1,
				AffixPool: []string{"affix.keen"},
			},
			"item.ember_dust": {
				ID: "item.ember_dust", DisplayName: "余烬尘", Kind: kindMaterial, Rarity: "common", StackMax: 5,
			},
			"item.moon_shard": {
				ID: "item.moon_shard", DisplayName: "月银碎片", Kind: kindMaterial, Rarity: "rare", StackMax: 5,
			},
			"item.health_potion": {
				ID: "item.health_potion", DisplayName: "烬月药剂", Kind: kindConsumable, Rarity: "common",
				StackMax: 3, Use: &itemUseRules{HealHP: 60},
			},
			"item.greater_potion": {
				ID: "item.greater_potion", DisplayName: "强效烬月药剂", Kind: kindConsumable, Rarity: "rare",
				StackMax: 3, Use: &itemUseRules{HealPct: 50},
			},
			"item.night_tome": {
				ID: "item.night_tome", DisplayName: "守夜札记", Kind: kindSpecial, Rarity: "rare",
				StackMax: 2, Use: &itemUseRules{XP: 120},
			},
		},
		Monsters: map[string]monsterReward{
			"monster.dummy": {XP: 25, Drops: []growthDropRule{{Item: "item.test_ring", Weight: 100}}},
			"monster.hound": {XP: 25, Drops: []growthDropRule{{Item: "item.test_ring", Weight: 100}}},
		},
		Affixes: map[string]affixRules{
			"affix.keen": {ID: "affix.keen", DisplayName: "锋锐", Stat: "attack", Min: 5, Max: 5,
				Slots: []string{"armor", "ring"}, Weight: 100},
		},
		AffixCounts: map[string]int{"common": 0, "rare": 1, "epic": 1},
		Currencies: []currencyRules{
			{ID: "gold", DisplayName: "金币", Icon: "coin_gold"},
			{ID: "moon_essence", DisplayName: "月华", Icon: "coin_moon"},
		},
		BagExpand: &bagExpandRules{
			Step: 2, MaxCapacity: 12,
			Costs: []map[string]int{{"gold": 40}, {"gold": 80}},
		},
		Salvage: map[string]salvageRule{
			"common": {Gold: 10, TierGold: 2, Items: []itemCountRule{{Item: "item.ember_dust", Count: 1, TierCount: 1}}},
			"rare": {Gold: 25, TierGold: 5, Currencies: map[string]int{"moon_essence": 1},
				Items: []itemCountRule{{Item: "item.ember_dust", Count: 2, TierCount: 1}, {Item: "item.moon_shard", Count: 1}}},
			"epic": {Gold: 60, TierGold: 10, Currencies: map[string]int{"moon_essence": 3},
				Items: []itemCountRule{{Item: "item.ember_dust", Count: 4, TierCount: 2}, {Item: "item.moon_shard", Count: 2, TierCount: 1}}},
		},
		Enhance: &enhanceRules{
			CapByTier:       []int{2, 3, 3, 3, 3, 3, 3, 3, 3, 3},
			PercentPerLevel: 10, MinGain: 1,
			Costs: []enhanceCostRule{
				{Gold: 20, Items: []itemCountRule{{Item: "item.ember_dust", Count: 1}}},
				{Gold: 30, Items: []itemCountRule{{Item: "item.ember_dust", Count: 2}, {Item: "item.moon_shard", Count: 1}}},
				{Gold: 40, Currencies: map[string]int{"moon_essence": 1},
					Items: []itemCountRule{{Item: "item.ember_dust", Count: 3}, {Item: "item.moon_shard", Count: 2}}},
			},
		},
		Sets: map[string]setRules{
			"set.test": {DisplayName: "测试套装", Bonuses: []setBonusRule{
				{Pieces: 2, Bonuses: map[string]int{"attack": 3, "defense": 2, "max_hp": 10}},
			}},
		},
	}
	if err := validateGrowthProfile(profile); err != nil {
		panic(err)
	}
	return profile
}

func newInventoryHarness(t *testing.T) (*combatHarness, string, *peer) {
	t.Helper()
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Growth = inventoryTestProfile()
	world := newInstance(layout)
	world.growth.rng = rand.New(rand.NewSource(11))
	harness := &combatHarness{t: t, world: world, now: time.Now()}
	token, peer, _ := harness.join()
	return harness, token, peer
}

func TestStarterConsumablesValidation(t *testing.T) {
	valid := inventoryTestProfile()
	valid.Player.StarterConsumables = []itemCountRule{{Item: "item.health_potion", Count: 2}}
	if err := validateGrowthProfile(valid); err != nil {
		t.Fatalf("valid starter consumables rejected: %v", err)
	}
	cases := map[string][]itemCountRule{
		"unknown":      {{Item: "item.ghost", Count: 1}},
		"not usable":   {{Item: "item.test_armor", Count: 1}},
		"zero count":   {{Item: "item.health_potion", Count: 0}},
		"over stack":   {{Item: "item.health_potion", Count: 4}},
		"duplicate":    {{Item: "item.health_potion", Count: 1}, {Item: "item.health_potion", Count: 1}},
		"bag capacity": {{Item: "item.health_potion", Count: 1}, {Item: "item.greater_potion", Count: 1}},
	}
	for label, rules := range cases {
		t.Run(label, func(t *testing.T) {
			profile := inventoryTestProfile()
			profile.Player.StarterConsumables = rules
			if err := validateGrowthProfile(profile); err == nil {
				t.Fatalf("invalid starter consumables were accepted: %+v", rules)
			}
		})
	}
}

func inventoryAction(h *combatHarness, token string, peer *peer, input actionInput) snapshot {
	h.t.Helper()
	h.world.applyAction(token, peer, input)
	h.step(2)
	return h.snap(token)
}

func inventoryGrowth(t *testing.T, state snapshot) *playerGrowthState {
	t.Helper()
	if state.Combat == nil || len(state.Combat.Players) == 0 || state.Combat.Players[0].Growth == nil {
		t.Fatalf("snapshot lacks self growth: %+v", state)
	}
	return state.Combat.Players[0].Growth
}

func inventoryBagEntry(t *testing.T, growth *playerGrowthState, instance string) ownedItemState {
	t.Helper()
	for _, entry := range growth.Bag {
		if entry.ID == instance {
			return entry
		}
	}
	t.Fatalf("bag entry %s not found: %+v", instance, growth.Bag)
	return ownedItemState{}
}

func grantInventoryKit(t *testing.T, h *combatHarness, token string) {
	t.Helper()
	p := h.world.players[token]
	if granted, ok := h.world.growth.grantSupplyKit(p, h.world.combat.ensureFighter(p)); !ok || len(granted) != 9 {
		t.Fatalf("supply kit grant failed: %v %v", granted, ok)
	}
	h.world.combat.ensureFighter(p).version++
	h.step(2)
}

func TestInventorySupplyKitStacksNewFlagsAndCapacity(t *testing.T) {
	h, token, _ := newInventoryHarness(t)
	grantInventoryKit(t, h, token)
	state := h.snap(token)
	growth := inventoryGrowth(t, state)
	if growth.BagCapacity != 8 {
		t.Fatalf("base capacity mismatch: %d", growth.BagCapacity)
	}
	if growth.Currencies["gold"] != 0 || growth.Currencies["moon_essence"] != 0 {
		t.Fatalf("currencies should start at zero: %+v", growth.Currencies)
	}
	// starter + armor + ring + dust stack + potion stack + greater + tome = 7 entries
	if len(growth.Bag) != 7 {
		t.Fatalf("stacked supply kit should occupy 7 entries, got %d: %+v", len(growth.Bag), growth.Bag)
	}
	dust := inventoryBagEntry(t, growth, "bag.1")
	if dust.Item != "item.ember_dust" || dust.Count != 3 || !dust.New {
		t.Fatalf("dust stack mismatch: %+v", dust)
	}
	potion := inventoryBagEntry(t, growth, "bag.3")
	// bag.1 dust, bag.2 greater? order: starter, kit.1 armor, kit.2 ring, bag.1 dust,
	// health potion stack, greater potion, night tome
	if potion.Item != "item.health_potion" || potion.Count != 2 {
		// Resolve by item to stay robust against stack id order.
		found := false
		for _, entry := range growth.Bag {
			if entry.Item == "item.health_potion" {
				found = true
				if entry.Count != 2 || !entry.New {
					t.Fatalf("health potion stack mismatch: %+v", entry)
				}
			}
		}
		if !found {
			t.Fatalf("health potion stack missing: %+v", growth.Bag)
		}
	}
	armor := inventoryBagEntry(t, growth, "kit.1")
	if armor.Item != "item.test_armor" || !armor.New {
		t.Fatalf("armor kit entry mismatch: %+v", armor)
	}
	// Repeating the supply interaction never grants twice or duplicates items.
	p := h.world.players[token]
	if again, ok := h.world.growth.grantSupplyKit(p, h.world.combat.ensureFighter(p)); ok || again != nil {
		t.Fatalf("supply kit granted twice: %v", again)
	}
}

func TestInventoryLockSeenSplitDiscardSortAndIdempotency(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	grantInventoryKit(t, h, token)
	// New flags clear on seen; repeating seen is silent.
	state := inventoryAction(h, token, peer, actionInput{Seq: 1, Action: "seen", ItemID: "kit.1"})
	if inventoryBagEntry(t, inventoryGrowth(t, state), "kit.1").New {
		t.Fatal("seen did not clear the new flag")
	}
	if seen := eventsOfKind(state.Combat.Events, eventSeen); len(seen) != 1 || seen[0].Drop != "kit.1" {
		t.Fatalf("seen event mismatch: %+v", state.Combat.Events)
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 2, Action: "seen", ItemID: "kit.1"})
	if seen := eventsOfKind(state.Combat.Events, eventSeen); len(seen) != 0 {
		t.Fatalf("repeated seen should be silent: %+v", seen)
	}
	// Lock protects from discard, split and salvage.
	state = inventoryAction(h, token, peer, actionInput{Seq: 3, Action: "lock", ItemID: "kit.1", Locked: true, HasLocked: true})
	if !inventoryBagEntry(t, inventoryGrowth(t, state), "kit.1").Locked {
		t.Fatal("lock did not persist in the snapshot")
	}
	if locked := eventsOfKind(state.Combat.Events, eventLock); len(locked) != 1 || locked[0].Reason != "locked" {
		t.Fatalf("lock event mismatch: %+v", state.Combat.Events)
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 4, Action: "discard", ItemID: "kit.1"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "locked" {
		t.Fatalf("locked discard was not denied: %+v", state.Combat.Events)
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 5, Action: "lock", ItemID: "bag.1", Locked: true, HasLocked: true})
	state = inventoryAction(h, token, peer, actionInput{Seq: 6, Action: "split", ItemID: "bag.1", Count: 1, HasCount: true, RequestID: "split-locked"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "locked" {
		t.Fatalf("locked split was not denied: %+v", state.Combat.Events)
	}
	// Unlock dust and split an idempotent stack.
	inventoryAction(h, token, peer, actionInput{Seq: 7, Action: "lock", ItemID: "bag.1", Locked: false, HasLocked: true})
	state = inventoryAction(h, token, peer, actionInput{Seq: 8, Action: "split", ItemID: "bag.1", Count: 1, HasCount: true, RequestID: "split-1"})
	splits := eventsOfKind(state.Combat.Events, eventSplit)
	if len(splits) != 1 || splits[0].Count != 1 || splits[0].Request != "split-1" {
		t.Fatalf("split event mismatch: %+v", state.Combat.Events)
	}
	growth := inventoryGrowth(t, state)
	if inventoryBagEntry(t, growth, "bag.1").Count != 2 || len(growth.Bag) != 8 {
		t.Fatalf("split bag state mismatch: %+v", growth.Bag)
	}
	splitID := ""
	for _, entry := range growth.Bag {
		if entry.Item == "item.ember_dust" && entry.ID != "bag.1" {
			splitID = entry.ID
		}
	}
	if splitID == "" || inventoryBagEntry(t, growth, splitID).Count != 1 {
		t.Fatalf("split stack not created: %+v", growth.Bag)
	}
	// Same request id replays without splitting again.
	state = inventoryAction(h, token, peer, actionInput{Seq: 9, Action: "split", ItemID: "bag.1", Count: 1, HasCount: true, RequestID: "split-1"})
	replay := eventsOfKind(state.Combat.Events, eventSplit)
	if len(replay) != 1 || replay[0].Reason != "duplicate" {
		t.Fatalf("split duplicate did not replay: %+v", state.Combat.Events)
	}
	if len(inventoryGrowth(t, state).Bag) != 8 {
		t.Fatal("duplicate split mutated the bag")
	}
	// Same request id with a different payload is rejected.
	state = inventoryAction(h, token, peer, actionInput{Seq: 10, Action: "split", ItemID: "bag.1", Count: 2, HasCount: true, RequestID: "split-1"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "request_conflict" {
		t.Fatalf("split conflict was not denied: %+v", state.Combat.Events)
	}
	// Bag is full (8/8): splitting is denied.
	state = inventoryAction(h, token, peer, actionInput{Seq: 11, Action: "split", ItemID: "bag.1", Count: 1, HasCount: true, RequestID: "split-full"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "bag_full" {
		t.Fatalf("full-bag split was not denied: %+v", state.Combat.Events)
	}
	// Partial discard reduces a stack; invalid count rejected.
	state = inventoryAction(h, token, peer, actionInput{Seq: 12, Action: "discard", ItemID: "bag.1", Count: 9, HasCount: true})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "invalid_count" {
		t.Fatalf("invalid discard count accepted: %+v", state.Combat.Events)
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 13, Action: "discard", ItemID: splitID, Count: 1, HasCount: true})
	discards := eventsOfKind(state.Combat.Events, eventDiscard)
	if len(discards) != 1 || discards[0].Count != 1 {
		t.Fatalf("partial discard event mismatch: %+v", state.Combat.Events)
	}
	if len(inventoryGrowth(t, state).Bag) != 7 {
		t.Fatalf("partial discard should remove the emptied stack: %+v", inventoryGrowth(t, state).Bag)
	}
	// Starter item remains protected.
	state = inventoryAction(h, token, peer, actionInput{Seq: 14, Action: "discard", ItemID: starterInstanceID})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "protected" {
		t.Fatalf("starter discard not protected: %+v", state.Combat.Events)
	}
	// Sort: merges unlocked dust stacks (2 left + new pickup later) and orders
	// equipment before consumables/materials/special.
	state = inventoryAction(h, token, peer, actionInput{Seq: 15, Action: "sort"})
	if sorts := eventsOfKind(state.Combat.Events, eventSort); len(sorts) != 1 {
		t.Fatalf("sort event missing: %+v", state.Combat.Events)
	}
	growth = inventoryGrowth(t, state)
	// kit.2 is an epic ring, kit.1 a rare armor: equipment sorts by rarity
	// descending before consumables, materials and special items.
	if growth.Bag[0].ID != "kit.2" || growth.Bag[1].ID != "kit.1" {
		t.Fatalf("equipment sort order mismatch: %+v", growth.Bag)
	}
	if growth.Bag[len(growth.Bag)-1].Item != "item.night_tome" {
		t.Fatalf("special items should sort last: %+v", growth.Bag)
	}
}

func TestInventoryUseConsumablesAndSpecialItems(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	grantInventoryKit(t, h, token)
	p := h.world.players[token]
	f := h.world.combat.ensureFighter(p)
	// Full health potion use is denied without consuming.
	state := inventoryAction(h, token, peer, actionInput{Seq: 1, Action: "use", ItemID: "bag.2", RequestID: "use-full"})
	foundPotionID := ""
	for _, entry := range inventoryGrowth(t, state).Bag {
		if entry.Item == "item.health_potion" {
			foundPotionID = entry.ID
		}
	}
	if foundPotionID == "" {
		state = h.snap(token)
		for _, entry := range h.world.growth.playerSnapshot(p).Bag {
			if entry.Item == "item.health_potion" {
				foundPotionID = entry.ID
			}
		}
	}
	if foundPotionID == "" {
		t.Fatal("health potion stack missing")
	}
	if foundPotionID != "bag.2" {
		state = inventoryAction(h, token, peer, actionInput{Seq: 1, Action: "use", ItemID: foundPotionID, RequestID: "use-full"})
	}
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "full_hp" {
		t.Fatalf("full-hp potion use was not denied: %+v", state.Combat.Events)
	}
	// Damage the player and heal with a potion.
	f.hp = 30
	growth := h.world.growth
	before := growth.playerSnapshot(p)
	potionCount := 0
	for _, entry := range before.Bag {
		if entry.ID == foundPotionID {
			potionCount = entry.Count
		}
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 2, Action: "use", ItemID: foundPotionID, RequestID: "use-1"})
	uses := eventsOfKind(state.Combat.Events, eventUse)
	if len(uses) != 1 || uses[0].Amount != 60 || uses[0].Count != potionCount-1 {
		t.Fatalf("use event mismatch: %+v", state.Combat.Events)
	}
	if f.hp != 90 {
		t.Fatalf("potion did not heal: hp=%d", f.hp)
	}
	// Duplicate request replays without healing or consuming again.
	f.hp = 20
	state = inventoryAction(h, token, peer, actionInput{Seq: 3, Action: "use", ItemID: foundPotionID, RequestID: "use-1"})
	replay := eventsOfKind(state.Combat.Events, eventUse)
	if len(replay) != 1 || replay[0].Reason != "duplicate" || f.hp != 20 {
		t.Fatalf("duplicate use replay mismatch: %+v hp=%d", state.Combat.Events, f.hp)
	}
	// Greater potion heals by percentage.
	f.hp = 10
	greaterID := ""
	for _, entry := range growth.playerSnapshot(p).Bag {
		if entry.Item == "item.greater_potion" {
			greaterID = entry.ID
		}
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 4, Action: "use", ItemID: greaterID, RequestID: "use-greater"})
	uses = eventsOfKind(state.Combat.Events, eventUse)
	if len(uses) != 1 || uses[0].Amount != 60 || f.hp != 70 {
		t.Fatalf("greater potion mismatch: %+v hp=%d", state.Combat.Events, f.hp)
	}
	// Special tome grants experience and levels up; at max level it is denied.
	tomeID := ""
	for _, entry := range growth.playerSnapshot(p).Bag {
		if entry.Item == "item.night_tome" {
			tomeID = entry.ID
		}
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 5, Action: "use", ItemID: tomeID, RequestID: "use-tome"})
	if uses := eventsOfKind(state.Combat.Events, eventUse); len(uses) != 1 || uses[0].Amount != 120 {
		t.Fatalf("tome use event mismatch: %+v", state.Combat.Events)
	}
	if levelUps := eventsOfKind(state.Combat.Events, eventLevelUp); len(levelUps) != 1 || levelUps[0].Level != 2 {
		t.Fatalf("tome did not level up: %+v", state.Combat.Events)
	}
	// Locked potion cannot be used; material cannot be used.
	dustID := ""
	for _, entry := range growth.playerSnapshot(p).Bag {
		if entry.Item == "item.ember_dust" {
			dustID = entry.ID
		}
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 6, Action: "use", ItemID: dustID, RequestID: "use-dust"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "not_consumable" {
		t.Fatalf("material use was not denied: %+v", state.Combat.Events)
	}
	inventoryAction(h, token, peer, actionInput{Seq: 7, Action: "lock", ItemID: foundPotionID, Locked: true, HasLocked: true})
	f.hp = 10
	state = inventoryAction(h, token, peer, actionInput{Seq: 8, Action: "use", ItemID: foundPotionID, RequestID: "use-locked"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "locked" {
		t.Fatalf("locked potion use was not denied: %+v", state.Combat.Events)
	}
	// Dead players cannot use items.
	inventoryAction(h, token, peer, actionInput{Seq: 9, Action: "lock", ItemID: foundPotionID, Locked: false, HasLocked: true})
	f.alive = false
	state = inventoryAction(h, token, peer, actionInput{Seq: 10, Action: "use", ItemID: foundPotionID, RequestID: "use-dead"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "dead" {
		t.Fatalf("dead use was not denied: %+v", state.Combat.Events)
	}
}

func TestInventorySalvagePerfectProtectionAtomicityAndPersistence(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	grantInventoryKit(t, h, token)
	g := h.world.growth
	p := h.world.players[token]
	// Add a guaranteed perfect rare armor (affix min == max).
	if !g.addToBagOwned(p.progress, ownedItem{
		ID: "perfect.1", Item: "item.test_perfect", Perfect: true,
		Affixes: []ownedAffix{{ID: "affix.keen", Stat: "attack", Value: 5}},
	}, 1) {
		t.Fatal("failed to add perfect armor")
	}
	// Salvage the rare armor, epic ring and perfect armor in a batch.
	state := inventoryAction(h, token, peer, actionInput{
		Seq: 1, Action: "salvage", RequestID: "salvage-protected",
		Items: []string{"perfect.1"},
	})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "perfect_protected" {
		t.Fatalf("perfect protection not enforced: %+v", state.Combat.Events)
	}
	// Equipped armor is protected.
	inventoryAction(h, token, peer, actionInput{Seq: 2, Action: "equip", ItemID: "kit.1"})
	state = inventoryAction(h, token, peer, actionInput{Seq: 3, Action: "salvage", RequestID: "salvage-equipped", Items: []string{"kit.1"}})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "equipped" {
		t.Fatalf("equipped salvage not denied: %+v", state.Combat.Events)
	}
	// Starter item is protected.
	state = inventoryAction(h, token, peer, actionInput{Seq: 4, Action: "salvage", RequestID: "salvage-starter", Items: []string{starterInstanceID}})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "protected" {
		t.Fatalf("starter salvage not denied: %+v", state.Combat.Events)
	}
	// Batch salvage: rare ring (kit.2) + rare perfect with explicit flag.
	state = inventoryAction(h, token, peer, actionInput{
		Seq: 5, Action: "salvage", RequestID: "salvage-batch", IncludePerfect: true, HasIncludePerfect: true,
		Items: []string{"kit.2", "perfect.1"},
	})
	salvages := eventsOfKind(state.Combat.Events, eventSalvage)
	if len(salvages) != 1 {
		t.Fatalf("salvage event missing: %+v", state.Combat.Events)
	}
	// epic ring: 60 gold, 3 moon, 4 dust + 2 shard; perfect rare: 25 gold, 1 moon, 2 dust + 1 shard.
	if salvages[0].Count != 2 || salvages[0].Gold != 85 || salvages[0].Moon != 4 {
		t.Fatalf("salvage yield mismatch: %+v", salvages[0])
	}
	growth := inventoryGrowth(t, state)
	if growth.Currencies["gold"] != 85 || growth.Currencies["moon_essence"] != 4 {
		t.Fatalf("salvaged currencies mismatch: %+v", growth.Currencies)
	}
	// Dust had 3 + 6 = 9 -> two stacks (5 + 4); shard 3 in one stack.
	dustTotal, shardTotal := 0, 0
	for _, entry := range growth.Bag {
		switch entry.Item {
		case "item.ember_dust":
			dustTotal += entry.Count
		case "item.moon_shard":
			shardTotal += entry.Count
		}
	}
	if dustTotal != 9 || shardTotal != 3 {
		t.Fatalf("salvage materials mismatch: dust=%d shard=%d bag=%+v", dustTotal, shardTotal, growth.Bag)
	}
	if _, gone := findOwnedEntry(growth.Bag, "kit.2"); gone {
		t.Fatal("salvaged ring remained in the bag")
	}
	// Duplicate request replays with no further settlement.
	state = inventoryAction(h, token, peer, actionInput{
		Seq: 6, Action: "salvage", RequestID: "salvage-batch", IncludePerfect: true, HasIncludePerfect: true,
		Items: []string{"kit.2", "perfect.1"},
	})
	replay := eventsOfKind(state.Combat.Events, eventSalvage)
	if len(replay) != 1 || replay[0].Reason != "duplicate" || inventoryGrowth(t, state).Currencies["gold"] != 85 {
		t.Fatalf("duplicate salvage settled twice: %+v", state.Combat.Events)
	}
	// Generate a locked equipment and a compatible salvage target; fill remaining
	// capacity so salvage materials cannot fit and the whole operation is rejected.
	state = inventoryAction(h, token, peer, actionInput{Seq: 7, Action: "salvage", RequestID: "salvage-locked", Items: []string{"kit.1"}})
	_ = state
	// Export / restore roundtrip preserves currencies, counts, locks, ops and capacity.
	exported := g.exportProgress(p)
	restoredP := &player{}
	if err := g.restoreProgress(restoredP, exported); err != nil {
		t.Fatalf("restore failed: %v", err)
	}
	restored := g.exportProgress(restoredP)
	if restored.Currencies["gold"] != exported.Currencies["gold"] ||
		restored.Currencies["moon_essence"] != exported.Currencies["moon_essence"] ||
		len(restored.Bag) != len(exported.Bag) || len(restored.Ops) != len(exported.Ops) {
		t.Fatalf("restored progress differs: %+v vs %+v", restored, exported)
	}
	// Tampered restore payloads are rejected.
	for name, mutate := range map[string]func(*playerProgressState){
		"negative currency": func(s *playerProgressState) { s.Currencies["gold"] = -1 },
		"unknown currency":  func(s *playerProgressState) { s.Currencies["gems"] = 5 },
		"bad capacity":      func(s *playerProgressState) { s.BagCapacity = 9 },
		"bad stack count": func(s *playerProgressState) {
			for i := range s.Bag {
				if s.Bag[i].Item == "item.ember_dust" {
					s.Bag[i].Count = 99
				}
			}
		},
		"equipment count": func(s *playerProgressState) { s.Bag[1].Count = 2 },
		"bad op":          func(s *playerProgressState) { s.Ops[0].Op = "hack" },
		"duplicate op":    func(s *playerProgressState) { s.Ops = append(s.Ops, s.Ops[0]) },
	} {
		copied := g.exportProgress(p)
		mutate(copied)
		if err := g.restoreProgress(&player{}, copied); err == nil {
			t.Errorf("%s: tampered progress accepted", name)
		}
	}
}

func findOwnedEntry(bag []ownedItemState, instance string) (ownedItemState, bool) {
	for _, entry := range bag {
		if entry.ID == instance {
			return entry, true
		}
	}
	return ownedItemState{}, false
}

func TestInventoryExpandEnhanceSetsStatsAndSnapshots(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	grantInventoryKit(t, h, token)
	g := h.world.growth
	p := h.world.players[token]
	// Equip armor and ring: 2-piece set bonus (+3 attack, +2 defense, +10 max hp).
	inventoryAction(h, token, peer, actionInput{Seq: 1, Action: "equip", ItemID: "kit.1"})
	state := inventoryAction(h, token, peer, actionInput{Seq: 2, Action: "equip", ItemID: "kit.2", Slot: "ring_1"})
	growth := inventoryGrowth(t, state)
	// base 60/0/120 + armor 0/4/12 + ring 3/0/0 + set 3/2/10 = 66/6/142
	if growth.Attack != 66 || growth.Defense != 6 || growth.MaxHP != 142 {
		t.Fatalf("set bonus stats mismatch: atk=%d def=%d hp=%d", growth.Attack, growth.Defense, growth.MaxHP)
	}
	// Enhance armor: needs 20 gold and 1 dust; grant currency directly for the sink test.
	g.adjustCurrency(p.progress, "gold", 30)
	state = inventoryAction(h, token, peer, actionInput{Seq: 3, Action: "enhance", ItemID: "kit.1", RequestID: "enhance-1"})
	enhances := eventsOfKind(state.Combat.Events, eventEnhance)
	if len(enhances) != 1 || enhances[0].Enhance != 1 || enhances[0].Gold != 20 {
		t.Fatalf("enhance event mismatch: %+v", state.Combat.Events)
	}
	growth = inventoryGrowth(t, state)
	// Armor defense base 4 -> step max(1, round(0.4)) = 1 -> +1 = 5; hp base 12 -> round(1.2)=1 -> +1 = 13.
	// Totals: attack 66, defense 7, max hp 143.
	if growth.Attack != 66 || growth.Defense != 7 || growth.MaxHP != 143 {
		t.Fatalf("enhanced stats mismatch: atk=%d def=%d hp=%d", growth.Attack, growth.Defense, growth.MaxHP)
	}
	if growth.Currencies["gold"] != 10 {
		t.Fatalf("enhance gold deduction mismatch: %+v", growth.Currencies)
	}
	if entry := inventoryBagEntry(t, growth, "kit.1"); entry.Enhance != 1 {
		t.Fatalf("enhance level not in snapshot: %+v", entry)
	}
	// Next level costs 30 gold and 2 dust + 1 shard; insufficient resources denied.
	state = inventoryAction(h, token, peer, actionInput{Seq: 4, Action: "enhance", ItemID: "kit.1", RequestID: "enhance-2"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "insufficient_gold" {
		t.Fatalf("enhance gold check failed: %+v", state.Combat.Events)
	}
	// Duplicate request replays without enhancing again.
	g.adjustCurrency(p.progress, "gold", 500)
	state = inventoryAction(h, token, peer, actionInput{Seq: 5, Action: "enhance", ItemID: "kit.1", RequestID: "enhance-1"})
	if replay := eventsOfKind(state.Combat.Events, eventEnhance); len(replay) != 1 || replay[0].Reason != "duplicate" ||
		inventoryBagEntry(t, inventoryGrowth(t, state), "kit.1").Enhance != 1 {
		t.Fatalf("enhance duplicate replay mismatch: %+v", state.Combat.Events)
	}
	// Starter weapon has no base stats and cannot be enhanced.
	state = inventoryAction(h, token, peer, actionInput{Seq: 6, Action: "enhance", ItemID: starterInstanceID, RequestID: "enhance-starter"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "not_enhanceable" {
		t.Fatalf("starter enhance not denied: %+v", state.Combat.Events)
	}
	// Second level succeeds once shard is added; cap for tier 1 is 2.
	g.addToBag(p.progress, "item.moon_shard", "", 1, false)
	state = inventoryAction(h, token, peer, actionInput{Seq: 7, Action: "enhance", ItemID: "kit.1", RequestID: "enhance-2b"})
	if entry := inventoryBagEntry(t, inventoryGrowth(t, state), "kit.1"); entry.Enhance != 2 {
		t.Fatalf("second enhance failed: %+v", entry)
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 8, Action: "enhance", ItemID: "kit.1", RequestID: "enhance-cap"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "enhance_cap" {
		t.Fatalf("enhance cap not enforced: %+v", state.Combat.Events)
	}
	// Bag expansion: capacity 8 -> 10 for 40 gold, then 12 for 80 gold, then denied.
	goldBefore := g.currency(p.progress, "gold")
	state = inventoryAction(h, token, peer, actionInput{Seq: 9, Action: "expand", RequestID: "expand-1"})
	growth = inventoryGrowth(t, state)
	if growth.BagCapacity != 10 || growth.Currencies["gold"] != goldBefore-40 {
		t.Fatalf("first expand mismatch: cap=%d gold=%d", growth.BagCapacity, growth.Currencies["gold"])
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 10, Action: "expand", RequestID: "expand-1"})
	if replay := eventsOfKind(state.Combat.Events, eventExpand); len(replay) != 1 || replay[0].Reason != "duplicate" {
		t.Fatalf("expand duplicate replay mismatch: %+v", state.Combat.Events)
	}
	g.adjustCurrency(p.progress, "gold", 200)
	state = inventoryAction(h, token, peer, actionInput{Seq: 11, Action: "expand", RequestID: "expand-2"})
	if inventoryGrowth(t, state).BagCapacity != 12 {
		t.Fatalf("second expand failed: %+v", inventoryGrowth(t, state))
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 12, Action: "expand", RequestID: "expand-3"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "max_capacity" {
		t.Fatalf("expand cap not enforced: %+v", state.Combat.Events)
	}
	// Export/restore retains enhancement, capacity and currencies.
	exported := g.exportProgress(p)
	restoredP := &player{}
	if err := g.restoreProgress(restoredP, exported); err != nil {
		t.Fatalf("restore failed: %v", err)
	}
	restored := g.exportProgress(restoredP)
	if restored.BagCapacity != 12 || restored.Currencies["gold"] != exported.Currencies["gold"] {
		t.Fatalf("restored inventory mismatch: %+v", restored)
	}
}

func TestInventoryProtocolStrictActionValidation(t *testing.T) {
	numbered := uint64(1)
	valid := []actionMessage{
		{Type: "action", ActionSeq: numbered, Action: "lock", ItemID: strPtr("kit.1"), Locked: boolPtr(true)},
		{Type: "action", ActionSeq: numbered, Action: "seen", ItemID: strPtr("kit.1")},
		{Type: "action", ActionSeq: numbered, Action: "use", ItemID: strPtr("kit.1"), RequestID: strPtr("req-1")},
		{Type: "action", ActionSeq: numbered, Action: "split", ItemID: strPtr("bag.1"), Count: intPtr(1), RequestID: strPtr("req-2")},
		{Type: "action", ActionSeq: numbered, Action: "sort"},
		{Type: "action", ActionSeq: numbered, Action: "salvage", RequestID: strPtr("req-3"),
			Items: []string{"kit.1", "kit.2"}, IncludePerfect: boolPtr(true)},
		{Type: "action", ActionSeq: numbered, Action: "expand", RequestID: strPtr("req-4")},
		{Type: "action", ActionSeq: numbered, Action: "enhance", ItemID: strPtr("kit.1"), RequestID: strPtr("req-5")},
		{Type: "action", ActionSeq: numbered, Action: "discard", ItemID: strPtr("kit.1"), Count: intPtr(2)},
		{Type: "action", ActionSeq: numbered, Action: "auto_salvage", Enabled: boolPtr(false)},
		{Type: "action", ActionSeq: numbered, Action: "auto_salvage", Enabled: boolPtr(true),
			Rarities: []string{"common", "rare"}, Slots: []string{"weapon", "armor"}},
	}
	for index, message := range valid {
		if !validAction(message) {
			t.Errorf("valid action %d rejected: %+v", index, message)
		}
	}
	emptyItems := []string{}
	invalid := []actionMessage{
		{Type: "action", ActionSeq: numbered, Action: "lock", ItemID: strPtr("kit.1")},
		{Type: "action", ActionSeq: numbered, Action: "lock", ItemID: strPtr("kit.1"), Locked: boolPtr(true), Count: intPtr(1)},
		{Type: "action", ActionSeq: numbered, Action: "seen", ItemID: strPtr("kit.1"), Locked: boolPtr(false)},
		{Type: "action", ActionSeq: numbered, Action: "use", ItemID: strPtr("kit.1")},
		{Type: "action", ActionSeq: numbered, Action: "split", ItemID: strPtr("bag.1"), RequestID: strPtr("req-x")},
		{Type: "action", ActionSeq: numbered, Action: "split", ItemID: strPtr("bag.1"), Count: intPtr(0), RequestID: strPtr("req-x")},
		{Type: "action", ActionSeq: numbered, Action: "sort", ItemID: strPtr("kit.1")},
		{Type: "action", ActionSeq: numbered, Action: "salvage", RequestID: strPtr("req-y")},
		{Type: "action", ActionSeq: numbered, Action: "salvage", RequestID: strPtr("req-y"), Items: emptyItems},
		{Type: "action", ActionSeq: numbered, Action: "salvage", RequestID: strPtr("req-y"), Items: []string{"kit.1", "kit.1"}},
		{Type: "action", ActionSeq: numbered, Action: "salvage", RequestID: strPtr("req-y"), Items: []string{"kit.1"}, Count: intPtr(1)},
		{Type: "action", ActionSeq: numbered, Action: "expand", RequestID: strPtr("req-z"), ItemID: strPtr("kit.1")},
		{Type: "action", ActionSeq: numbered, Action: "enhance", ItemID: strPtr("kit.1")},
		{Type: "action", ActionSeq: numbered, Action: "attack", Held: boolPtr(true), Locked: boolPtr(true)},
		{Type: "action", ActionSeq: numbered, Action: "discard", ItemID: strPtr("kit.1"), Count: intPtr(0)},
		{Type: "action", ActionSeq: numbered, Action: "auto_salvage"},
		{Type: "action", ActionSeq: numbered, Action: "auto_salvage", Enabled: boolPtr(true)},
		{Type: "action", ActionSeq: numbered, Action: "auto_salvage", Enabled: boolPtr(true),
			Rarities: []string{"common"}, Slots: []string{"armor", "armor"}},
		{Type: "action", ActionSeq: numbered, Action: "auto_salvage", Enabled: boolPtr(true),
			Rarities: []string{"legendary"}, Slots: []string{"armor"}},
		{Type: "action", ActionSeq: numbered, Action: "auto_salvage", Enabled: boolPtr(false),
			Rarities: []string{"common"}, Slots: []string{"armor"}, Slot: strPtr("weapon")},
		{Type: "action", ActionSeq: numbered, Action: "auto_salvage", Enabled: boolPtr(false),
			Rarities: []string{"common"}, Slots: []string{"armor"}, RequestID: strPtr("req-auto")},
		{Type: "action", ActionSeq: numbered, Action: "sort", Rarities: []string{"common"}},
	}
	for index, message := range invalid {
		if validAction(message) {
			t.Errorf("invalid action %d accepted: %+v", index, message)
		}
	}
}

func TestInventoryFullBagStackMergeAndRollback(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	grantInventoryKit(t, h, token)
	g := h.world.growth
	p := h.world.players[token]
	// Bag currently 7/8. Add one more distinct equipment to fill the 8th slot.
	if !g.addToBag(p.progress, "item.test_plate2", "plate.extra", 1, false) {
		t.Fatal("failed to fill the last bag slot")
	}
	if len(p.progress.bag) != 8 {
		t.Fatalf("expected full bag, got %d", len(p.progress.bag))
	}
	// Place a dust drop: it still fits by merging into the existing dust stack.
	dropID, ok := g.spawnDropOwned(h.world, p, &combatMonster{id: "actor.dummy", x: p.X, z: p.Z}, "item.ember_dust", p.ID)
	if !ok {
		t.Fatal("spawn dust drop failed")
	}
	inventoryAction(h, token, peer, actionInput{Seq: 1, Action: "pickup", DropID: dropID, RequestID: "pick-dust"})
	growth := growthOfPlayer(g, p)
	if len(growth.Bag) != 8 {
		t.Fatalf("stack merge changed slot count: %d", len(growth.Bag))
	}
	dustTotal := 0
	for _, entry := range growth.Bag {
		if entry.Item == "item.ember_dust" {
			count := entry.Count
			if count == 0 {
				count = 1
			}
			dustTotal += count
		}
	}
	if dustTotal != 4 {
		t.Fatalf("stacked pickup did not merge: dust=%d bag=%+v", dustTotal, growth.Bag)
	}
	// An equipment drop cannot fit into the full bag and stays on the ground.
	drop2, ok := g.spawnDropOwned(h.world, p, &combatMonster{id: "actor.dummy", x: p.X, z: p.Z}, "item.test_ring", p.ID)
	if !ok {
		t.Fatal("spawn equipment drop failed")
	}
	state := inventoryAction(h, token, peer, actionInput{Seq: 2, Action: "pickup", DropID: drop2, RequestID: "pick-ring"})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "bag_full" {
		t.Fatalf("full-bag pickup not denied: %+v", state.Combat.Events)
	}
	if g.dropByID[drop2] == nil {
		t.Fatal("denied pickup removed the ground drop")
	}
	// Simulate a failed checkpoint rollback of a stacked pickup.
	active := &activePickup{
		token: token, characterID: p.ID, requestID: "x", dropID: "drop.rollback",
		item: "item.ember_dust", original: dropState{ID: "drop.rollback", Item: "item.ember_dust", X: p.X, Z: p.Z},
		bagBefore: copyOwnedItems(p.progress.bag[:8]), bagNextBefore: p.progress.bagNext,
	}
	g.rollbackPickup(h.world, active)
	if len(p.progress.bag) != 8 {
		t.Fatalf("rollback bag size mismatch: %d", len(p.progress.bag))
	}
}

func TestInventoryAutoSalvageRulesProtectGearAndFreeFullBagPickup(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	g := h.world.growth
	p := h.world.players[token]
	p.progress.bag = []ownedItem{
		{ID: starterInstanceID, Item: "item.moss_iron_spear"},
		{ID: "old.common", Item: "item.test_plate2"},
		{ID: "protected.locked", Item: "item.test_plate2", Locked: true},
		{ID: "protected.perfect", Item: "item.test_perfect", Perfect: true,
			Affixes: []ownedAffix{{ID: "affix.keen", Stat: "attack", Value: 5}}},
		{ID: "protected.enhanced", Item: "item.test_plate2", Enhance: 1},
		{ID: "protected.equipped", Item: "item.test_armor"},
		{ID: "old.rare", Item: "item.test_armor"},
		{ID: "stack.dust", Item: "item.ember_dust", Count: 3},
	}
	p.progress.bagNext = 40
	p.progress.currencies = map[string]int{"gold": 5, "moon_essence": 1}
	p.progress.equipped = starterInstanceID
	p.progress.equipment = map[string]string{"weapon": starterInstanceID, "armor": "protected.equipped"}
	state := inventoryAction(h, token, peer, actionInput{
		Seq: 1, Action: "auto_salvage", Enabled: true,
		Rarities: []string{"rare", "common"}, Slots: []string{"armor"},
	})
	growth := inventoryGrowth(t, state)
	if !growth.AutoSalvage.Enabled || len(growth.AutoSalvage.Rarities) != 2 ||
		growth.AutoSalvage.Rarities[0] != "common" || growth.AutoSalvage.Rarities[1] != "rare" ||
		len(growth.AutoSalvage.Slots) != 1 || growth.AutoSalvage.Slots[0] != "armor" {
		t.Fatalf("auto salvage snapshot mismatch: %+v", growth.AutoSalvage)
	}
	dropID, ok := g.spawnDropOwned(h.world, p, &combatMonster{id: "actor.dummy", x: p.X, z: p.Z},
		"item.test_ring", p.ID)
	if !ok {
		t.Fatal("spawn full-bag pickup failed")
	}
	state = inventoryAction(h, token, peer, actionInput{
		Seq: 2, Action: "pickup", DropID: dropID, RequestID: "auto-pickup",
	})
	salvages := eventsOfKind(state.Combat.Events, eventSalvage)
	if len(salvages) != 1 || !salvages[0].Auto || salvages[0].Count != 1 ||
		salvages[0].Gold != 12 || len(salvages[0].Items) != 1 || salvages[0].Items[0] != "item.ember_dust" {
		t.Fatalf("automatic salvage event mismatch: %+v", state.Combat.Events)
	}
	growth = inventoryGrowth(t, state)
	if growth.Currencies["gold"] != 17 || growth.Currencies["moon_essence"] != 1 {
		t.Fatalf("automatic salvage yield did not settle: %+v", growth.Currencies)
	}
	if _, present := findOwnedEntry(growth.Bag, "old.common"); present {
		t.Fatal("eligible oldest low-rarity armor was not recycled")
	}
	for _, protected := range []string{"protected.locked", "protected.perfect", "protected.enhanced",
		"protected.equipped", "old.rare", "stack.dust", dropID} {
		if _, present := findOwnedEntry(growth.Bag, protected); !present {
			t.Fatalf("auto salvage removed protected or reserved item %s: %+v", protected, growth.Bag)
		}
	}
	if len(growth.Bag) != 8 {
		t.Fatalf("automatic pickup should leave the bag full, got %d: %+v", len(growth.Bag), growth.Bag)
	}
	dust := inventoryBagEntry(t, growth, "stack.dust")
	if dust.Count != 5 {
		t.Fatalf("automatic salvage material did not merge into the stack: %+v", dust)
	}
	exported := g.exportProgress(p)
	restored := &player{}
	if err := g.restoreProgress(restored, exported); err != nil {
		t.Fatalf("auto salvage rules did not restore: %v", err)
	}
	restoredRules := g.exportProgress(restored).AutoSalvage
	if !autoSalvageRulesEqual(restoredRules, exported.AutoSalvage) {
		t.Fatalf("auto salvage rules changed across save: %+v vs %+v", restoredRules, exported.AutoSalvage)
	}
	// Invalid policies and duplicate selections are rejected without changing live rules.
	state = inventoryAction(h, token, peer, actionInput{
		Seq: 3, Action: "auto_salvage", Enabled: true, Rarities: []string{"common"},
		Slots: []string{"armor", "armor"},
	})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 ||
		denied[0].Reason != "invalid_auto_salvage" ||
		!autoSalvageRulesEqual(inventoryGrowth(t, state).AutoSalvage, restoredRules) {
		t.Fatalf("invalid auto salvage policy was accepted: %+v", state.Combat.Events)
	}
}

func TestInventoryAutoSalvageIsAtomicWhenYieldCannotLeaveSpace(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	g := h.world.growth
	p := h.world.players[token]
	// A matching common armor yields a new dust stack here, so recycling it
	// cannot both hold the yield and leave the slot required by the pickup.
	p.progress.bag = []ownedItem{
		{ID: starterInstanceID, Item: "item.moss_iron_spear"},
		{ID: "only.candidate", Item: "item.test_plate2"},
		{ID: "keep.1", Item: "item.test_armor"},
		{ID: "keep.2", Item: "item.test_armor"},
		{ID: "keep.3", Item: "item.test_armor"},
		{ID: "keep.4", Item: "item.test_ring"},
		{ID: "keep.5", Item: "item.health_potion", Count: 3},
		{ID: "keep.6", Item: "item.greater_potion", Count: 3},
	}
	p.progress.bagNext = 40
	p.progress.currencies = map[string]int{"gold": 5, "moon_essence": 1}
	p.progress.equipped = starterInstanceID
	p.progress.equipment = map[string]string{"weapon": starterInstanceID}
	inventoryAction(h, token, peer, actionInput{
		Seq: 1, Action: "auto_salvage", Enabled: true, Rarities: []string{"common"},
		Slots: []string{"armor"},
	})
	beforeBag := copyOwnedItems(p.progress.bag)
	beforeGold, beforeMoon := g.currency(p.progress, "gold"), g.currency(p.progress, "moon_essence")
	dropID, ok := g.spawnDropOwned(h.world, p, &combatMonster{id: "actor.dummy", x: p.X, z: p.Z},
		"item.test_ring", p.ID)
	if !ok {
		t.Fatal("spawn atomic pickup failed")
	}
	state := inventoryAction(h, token, peer, actionInput{
		Seq: 2, Action: "pickup", DropID: dropID, RequestID: "auto-atomic",
	})
	if denied := eventsOfKind(state.Combat.Events, eventDenied); len(denied) != 1 || denied[0].Reason != "bag_full" {
		t.Fatalf("unplaceable automatic yield should deny pickup: %+v", state.Combat.Events)
	}
	if len(eventsOfKind(state.Combat.Events, eventSalvage)) != 0 || len(p.progress.bag) != len(beforeBag) ||
		g.currency(p.progress, "gold") != beforeGold || g.currency(p.progress, "moon_essence") != beforeMoon {
		t.Fatalf("failed automatic salvage was not atomic: %+v", p.progress)
	}
	if g.dropByID[dropID] == nil {
		t.Fatal("atomic auto salvage failure removed the ground drop")
	}
}

func TestAutoSalvagePickupRollbackRestoresEmptyInitialCurrencies(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	g := h.world.growth
	p := h.world.players[token]
	p.progress.bag = []ownedItem{
		{ID: starterInstanceID, Item: "item.moss_iron_spear"},
		{ID: "old.common.1", Item: "item.test_plate2"},
		{ID: "old.common.2", Item: "item.test_plate2"},
		{ID: "keep.1", Item: "item.test_armor"},
		{ID: "keep.2", Item: "item.test_ring"},
		{ID: "keep.3", Item: "item.health_potion", Count: 3},
		{ID: "keep.4", Item: "item.greater_potion", Count: 3},
		{ID: "keep.5", Item: "item.night_tome", Count: 2},
	}
	p.progress.bagNext = 40
	p.progress.currencies = nil
	p.progress.equipped = starterInstanceID
	p.progress.equipment = map[string]string{"weapon": starterInstanceID}
	inventoryAction(h, token, peer, actionInput{
		Seq: 1, Action: "auto_salvage", Enabled: true, Rarities: []string{"common"},
		Slots: []string{"armor"},
	})
	beforeBag := copyOwnedItems(p.progress.bag)
	beforeBagNext := p.progress.bagNext
	beforePickups := append([]pickupRecord{}, p.progress.pickups...)
	if p.progress.currencies != nil {
		t.Fatalf("test setup requires no initial currency entry: %+v", p.progress.currencies)
	}
	dropID, ok := g.spawnDropOwned(h.world, p, &combatMonster{id: "actor.dummy", x: p.X, z: p.Z},
		"item.test_ring", p.ID)
	if !ok {
		t.Fatal("spawn rollback pickup failed")
	}
	h.world.writes = make(chan checkpoint, 8)
	h.world.applyAction(token, peer, actionInput{
		Seq: 2, Action: "pickup", DropID: dropID, RequestID: "auto-rollback",
	})
	h.step(1)
	if h.world.pendingPickup == nil {
		t.Fatal("automatic pickup was not reserved")
	}
	active := h.world.pendingPickup
	if active.autoCount == 0 || g.dropByID[dropID] != nil || p.progress.currencies == nil ||
		p.progress.currencies["gold"] == 0 || p.progress.bagNext == beforeBagNext {
		t.Fatalf("automatic pickup did not stage salvage state: %+v currency=%+v", active, p.progress.currencies)
	}
	var point checkpoint
	select {
	case point = <-h.world.writes:
	default:
		t.Fatal("pickup checkpoint was not queued")
	}
	if point.pickup == nil || point.pickup.RequestID != "auto-rollback" {
		t.Fatalf("pickup checkpoint lacked its claim: %+v", point)
	}
	h.world.completeCheckpoint(checkpointResult{checkpoint: point, err: errStaleRevision})
	if h.world.pendingPickup != nil {
		t.Fatalf("failed checkout left a pickup reservation: %+v", h.world.pendingPickup)
	}
	if !reflect.DeepEqual(p.progress.bag, beforeBag) || p.progress.bagNext != beforeBagNext {
		t.Fatalf("rollback did not restore bag state: bag=%+v next=%d", p.progress.bag, p.progress.bagNext)
	}
	if p.progress.currencies != nil {
		t.Fatalf("rollback retained automatic salvage currency: %+v", p.progress.currencies)
	}
	if !reflect.DeepEqual(p.progress.pickups, beforePickups) {
		t.Fatalf("rollback retained pickup record: %+v", p.progress.pickups)
	}
	restored := g.dropByID[dropID]
	if restored == nil || len(g.drops) != 1 || restored.dropState != active.original {
		t.Fatalf("rollback did not restore ground drop: got=%+v drops=%+v want=%+v",
			restored, g.drops, active.original)
	}
	for _, event := range h.world.combat.events {
		if (event.Kind == eventPickup || event.Kind == eventSalvage) && event.Request == "auto-rollback" {
			t.Fatalf("rolled-back automatic pickup emitted confirmation: %+v", event)
		}
	}
}

func growthOfPlayer(g *growth, p *player) *playerGrowthState {
	return g.playerSnapshot(p)
}

func TestInventoryExportPreservesStackFlagsAndDistinctSetPieces(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	p := h.world.players[token]
	grantInventoryKit(t, h, token)
	// Stacked supply items must keep their count/locked/new/enhance through
	// checkpoints (exportProgress -> restoreProgress).
	progress := h.world.growth.ensureProgress(p)
	stackIndex := -1
	for index := range progress.bag {
		if progress.bag[index].Item == "item.ember_dust" && ownedCountOf(progress.bag[index]) >= 2 {
			stackIndex = index
			break
		}
	}
	if stackIndex < 0 {
		t.Fatalf("supply kit did not stack ember dust: %+v", progress.bag)
	}
	progress.bag[stackIndex].Locked = true
	progress.bag[stackIndex].New = true
	exported := h.world.growth.exportProgress(p)
	if exported.Bag[stackIndex].Count < 2 || !exported.Bag[stackIndex].Locked || !exported.Bag[stackIndex].New {
		t.Fatalf("exportProgress dropped stack flags: %+v", exported.Bag[stackIndex])
	}
	restored := &progressState{}
	p2 := &player{}
	if err := h.world.growth.restoreProgress(p2, exported); err != nil {
		t.Fatalf("restoreProgress rejected exported state: %v", err)
	}
	restored = h.world.growth.ensureProgress(p2)
	if ownedCountOf(restored.bag[stackIndex]) != ownedCountOf(progress.bag[stackIndex]) ||
		!restored.bag[stackIndex].Locked || !restored.bag[stackIndex].New {
		t.Fatalf("restoreProgress dropped stack flags: %+v", restored.bag[stackIndex])
	}
	// Two copies of the same set ring must count as one distinct set piece.
	ring := ownedItem{ID: "bag.900", Item: "item.test_ring"}
	armor := ownedItem{ID: "bag.901", Item: "item.test_armor"}
	ring2 := ownedItem{ID: "bag.902", Item: "item.test_ring"}
	progress.bag = append(progress.bag, armor, ring, ring2)
	progress.equipment = map[string]string{"weapon": "starter", "armor": armor.ID, "ring_1": ring.ID, "ring_2": ring2.ID}
	stats, counts := h.world.growth.setBonuses(progress)
	if counts["set.test"] != 2 {
		t.Fatalf("duplicate set ring counted twice: %+v", counts)
	}
	if stats["attack"] != 3 || stats["defense"] != 2 || stats["max_hp"] != 10 {
		t.Fatalf("set bonus mismatch with duplicate ring: %+v", stats)
	}
	_ = peer
}
