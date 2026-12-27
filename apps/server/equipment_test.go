package main

import (
	"math"
	"math/rand"
	"testing"
	"time"
)

func equipmentGrowthProfile() *growthProfile {
	profile := testGrowthProfile()
	profile.Player.BagCapacity = 24
	profile.Player.SupplyKit = []string{
		"item.test_plate", "item.test_ring", "item.test_ring", "item.test_medal",
	}
	profile.Affixes = map[string]affixRules{
		"affix.keen": {ID: "affix.keen", DisplayName: "锋锐", Stat: "attack", Min: 2, Max: 6,
			Slots: []string{"weapon", "ring", "medal"}, Weight: 50},
		"affix.stalwart": {ID: "affix.stalwart", DisplayName: "坚固", Stat: "defense", Min: 2, Max: 6,
			Slots: []string{"armor", "ring", "medal"}, Weight: 50},
		"affix.vital": {ID: "affix.vital", DisplayName: "活力", Stat: "max_hp", Min: 8, Max: 24,
			Slots: []string{"armor", "medal"}, Weight: 50},
	}
	profile.AffixCounts = map[string]int{"common": 0, "rare": 1, "epic": 2}
	profile.Items["item.test_plate"] = itemRules{
		ID: "item.test_plate", DisplayName: "测试胸甲", Asset: "asset.test_plate",
		Slot: "armor", Rarity: "rare", DefenseBonus: 9, MaxHPBonus: 24, Tier: 2, LevelReq: 1,
		AffixPool: []string{"affix.stalwart", "affix.vital"},
	}
	profile.Items["item.test_helm"] = itemRules{
		ID: "item.test_helm", DisplayName: "测试盔", Asset: "asset.test_helm",
		Slot: "helmet", Rarity: "common", DefenseBonus: 2, MaxHPBonus: 8,
	}
	profile.Items["item.test_ring"] = itemRules{
		ID: "item.test_ring", DisplayName: "测试戒", Asset: "asset.test_ring",
		Slot: "ring", Rarity: "rare", AttackBonus: 4, DefenseBonus: 1,
		AffixPool: []string{"affix.keen", "affix.stalwart"},
	}
	profile.Items["item.test_bracelet"] = itemRules{
		ID: "item.test_bracelet", DisplayName: "测试镯", Asset: "asset.test_bracelet",
		Slot: "bracelet", Rarity: "common", AttackBonus: 1, DefenseBonus: 1,
	}
	profile.Items["item.test_medal"] = itemRules{
		ID: "item.test_medal", DisplayName: "测试章", Asset: "asset.test_medal",
		Slot: "medal", Rarity: "epic", AttackBonus: 3, DefenseBonus: 3, LevelReq: 2,
		AffixPool: []string{"affix.keen", "affix.stalwart", "affix.vital"},
	}
	profile.Items["item.test_high_armor"] = itemRules{
		ID: "item.test_high_armor", DisplayName: "高阶胸甲", Asset: "asset.test_high_armor",
		Slot: "armor", Rarity: "rare", DefenseBonus: 30, LevelReq: 5,
	}
	if err := validateGrowthProfile(profile); err != nil {
		panic(err)
	}
	return profile
}

func newEquipmentHarness(t *testing.T, spawns []spawnDef) *combatHarness {
	t.Helper()
	layout := testCombatLayout(spawns)
	layout.Growth = equipmentGrowthProfile()
	world := newInstance(layout)
	world.growth.rng = rand.New(rand.NewSource(11))
	return &combatHarness{t: t, world: world, now: time.Now()}
}

func TestEquipmentSlotsStatsAffixesDefenseAndSupplyKit(t *testing.T) {
	h := newEquipmentHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, joined := h.join()
	baseline := joined.Baseline.Combat.Players[0].Growth
	if baseline.Equipment["weapon"] != starterInstanceID || baseline.Attack != 60 ||
		baseline.Defense != 0 || baseline.MaxHP != 120 {
		t.Fatalf("unexpected starter equipment stats: %+v", baseline)
	}

	p := h.world.players[token]
	f := h.world.combat.ensureFighter(p)
	granted, ok := h.world.growth.grantSupplyKit(p, f)
	if !ok || len(granted) != 4 {
		t.Fatalf("supply kit was not granted: %v %v", granted, ok)
	}
	if again, ok := h.world.growth.grantSupplyKit(p, f); ok || again != nil {
		t.Fatalf("supply kit granted twice: %v", again)
	}
	progress := h.world.growth.ensureProgress(p)
	if len(progress.bag) != 5 || progress.bag[1].ID != "kit.1" || progress.bag[2].ID != "kit.2" ||
		progress.bag[3].ID != "kit.3" || progress.bag[4].ID != "kit.4" {
		t.Fatalf("supply kit bag mismatch: %+v", progress.bag)
	}
	if len(progress.bag[1].Affixes) != 1 || len(progress.bag[2].Affixes) != 1 || len(progress.bag[4].Affixes) != 2 {
		t.Fatalf("supply kit affix counts mismatch: %+v", progress.bag)
	}

	// Equip the rare armor into its category slot; stats and current HP move by the delta.
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "equip", ItemID: "kit.1"})
	h.step(2)
	state := h.snap(token)
	growth := state.Combat.Players[0].Growth
	if growth.Equipment["armor"] != "kit.1" || growth.Equipment["weapon"] != starterInstanceID {
		t.Fatalf("armor did not equip to its slot: %+v", growth.Equipment)
	}
	plate := progress.bag[1]
	expectedDefense, expectedHP := 9, 144
	for _, affix := range plate.Affixes {
		if affix.Stat == "defense" {
			expectedDefense += affix.Value
		} else if affix.Stat == "max_hp" {
			expectedHP += affix.Value
		}
	}
	if growth.Defense != expectedDefense || growth.MaxHP != expectedHP || growth.Attack != 60 {
		t.Fatalf("armor stats mismatch: %+v expected def=%d hp=%d", growth, expectedDefense, expectedHP)
	}
	if state.Combat.Players[0].MaxHP != expectedHP || state.Combat.Players[0].HP != expectedHP {
		t.Fatalf("fighter max/current hp did not follow equipment: %+v", state.Combat.Players[0])
	}

	// Two rings fill ring_1 and ring_2, then unequip removes only the selected slot.
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "equip", ItemID: "kit.2"})
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "equip", ItemID: "kit.3"})
	h.step(2)
	state = h.snap(token)
	growth = state.Combat.Players[0].Growth
	if growth.Equipment["ring_1"] != "kit.2" || growth.Equipment["ring_2"] != "kit.3" {
		t.Fatalf("dual ring slots mismatch: %+v", growth.Equipment)
	}
	if growth.Equipment["armor"] != "kit.1" {
		t.Fatalf("equipping rings disturbed armor: %+v", growth.Equipment)
	}

	// Level requirement denies the epic medal until level 2.
	h.world.applyAction(token, peer, actionInput{Seq: 4, Action: "equip", ItemID: "kit.4"})
	h.step(2)
	state = h.snap(token)
	denied := eventsOfKind(state.Combat.Events, eventDenied)
	if len(denied) != 1 || denied[0].Reason != "level_too_low" {
		t.Fatalf("level requirement was not enforced: %+v", state.Combat.Events)
	}
	h.world.growth.grantXP(h.world, p, 100)
	h.world.applyAction(token, peer, actionInput{Seq: 5, Action: "equip", ItemID: "kit.4"})
	h.step(2)
	state = h.snap(token)
	growth = state.Combat.Players[0].Growth
	if growth.Level != 2 || growth.Equipment["medal"] != "kit.4" || growth.Equipment["weapon"] != starterInstanceID {
		t.Fatalf("medal did not equip after level up: %+v", growth)
	}

	// Explicit wrong slot is rejected.
	h.world.applyAction(token, peer, actionInput{Seq: 6, Action: "equip", ItemID: "kit.1", Slot: "ring_1"})
	h.step(2)
	state = h.snap(token)
	denied = eventsOfKind(state.Combat.Events, eventDenied)
	if len(denied) != 1 || denied[0].Reason != "wrong_slot" {
		t.Fatalf("wrong slot was not rejected: %+v", state.Combat.Events)
	}

	// Unequip armor lowers defense and max HP; current HP follows the delta.
	before := state.Combat.Players[0]
	h.world.applyAction(token, peer, actionInput{Seq: 7, Action: "unequip", ItemID: "kit.1"})
	h.step(2)
	state = h.snap(token)
	after := state.Combat.Players[0]
	unequipped := eventsOfKind(state.Combat.Events, eventUnequip)
	if len(unequipped) != 1 || unequipped[0].Slot != "armor" || unequipped[0].Drop != "kit.1" {
		t.Fatalf("unequip event mismatch: %+v", state.Combat.Events)
	}
	if _, ok := after.Growth.Equipment["armor"]; ok {
		t.Fatalf("armor remained equipped: %+v", after.Growth.Equipment)
	}
	if after.Growth.Defense >= before.Growth.Defense || after.Growth.MaxHP >= before.Growth.MaxHP {
		t.Fatalf("unequip did not lower stats: before=%+v after=%+v", before.Growth, after.Growth)
	}
	if after.HP != before.HP-(before.MaxHP-after.MaxHP) || after.MaxHP != after.Growth.MaxHP {
		t.Fatalf("hp delta mismatch after unequip: before=%+v after=%+v", before, after)
	}

	// Defense mitigates incoming damage with the documented formula.
	h.world.combat.hurtPlayer(h.world, p, 100, "test")
	expectedLoss := max(1, int(math.Round(100.0*100.0/float64(100+after.Growth.Defense))))
	if got := after.HP - h.world.combat.ensureFighter(p).hp; got != expectedLoss {
		t.Fatalf("defense mitigation mismatch: lost %d expected %d (def=%d)", got, expectedLoss, after.Growth.Defense)
	}

	// Equipped and starter items cannot be discarded.
	h.world.applyAction(token, peer, actionInput{Seq: 8, Action: "discard", ItemID: "kit.2"})
	h.world.applyAction(token, peer, actionInput{Seq: 9, Action: "discard", ItemID: starterInstanceID})
	h.step(2)
	state = h.snap(token)
	denied = eventsOfKind(state.Combat.Events, eventDenied)
	if len(denied) != 2 || denied[0].Reason != "equipped" || denied[1].Reason != "protected" {
		t.Fatalf("discard protections mismatch: %+v", state.Combat.Events)
	}

	// Unequipping the weapon leaves the slot empty and the public brief reflects gear.
	h.world.applyAction(token, peer, actionInput{Seq: 10, Action: "unequip", ItemID: starterInstanceID})
	h.step(2)
	state = h.snap(token)
	growth = state.Combat.Players[0].Growth
	if growth.Equipped != "" || growth.Equipment["weapon"] != "" {
		t.Fatalf("weapon unequip did not clear weapon slot: %+v", growth)
	}
	brief := h.world.growth.playerBrief(p)
	if brief.Item != "" || brief.Gear["ring_1"] != "item.test_ring" || brief.Gear["medal"] != "item.test_medal" {
		t.Fatalf("public gear brief mismatch: %+v", brief)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 11, Action: "equip", ItemID: starterInstanceID})
	h.step(2)
	if got := h.snap(token).Combat.Players[0].Growth; got.Equipped != starterInstanceID {
		t.Fatalf("starter weapon did not re-equip: %+v", got)
	}
}

func TestEquipmentAffixPickupRollRestoreAndValidation(t *testing.T) {
	profile := equipmentGrowthProfile()
	profile.FirstDrop = "item.test_ring"
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Growth = profile
	world := newInstance(layout)
	world.growth.rng = rand.New(rand.NewSource(23))
	h := &combatHarness{t: t, world: world, now: time.Now()}
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	h.killDummy(token, peer, 1)
	h.step(2)
	state := h.snap(token)
	loot := eventsOfKind(state.Combat.Events, eventLoot)
	if len(loot) != 1 || loot[0].Item != "item.test_ring" {
		t.Fatalf("first drop mismatch: %+v", loot)
	}
	drop := state.Combat.Drops[0]
	h.place(token, drop.X, drop.Z)
	h.world.applyAction(token, peer, actionInput{Seq: 7, Action: "pickup", RequestID: "ring-1", DropID: drop.ID})
	h.step(2)
	state = h.snap(token)
	bag := state.Combat.Players[0].Growth.Bag
	if len(bag) != 2 || bag[1].Item != "item.test_ring" || len(bag[1].Affixes) != 1 {
		t.Fatalf("picked rare item did not roll one affix: %+v", bag)
	}
	affix := bag[1].Affixes[0]
	rule := profile.Affixes[affix.ID]
	if affix.Stat != rule.Stat || affix.Value < rule.Min || affix.Value > rule.Max {
		t.Fatalf("affix roll out of range: %+v rule=%+v", affix, rule)
	}
	if bag[1].Perfect != (affix.Value == rule.Max) {
		t.Fatalf("perfect flag inconsistent: %+v", bag[1])
	}

	p := world.players[token]
	exported := world.growth.exportProgress(p)
	if exported.Equipment["weapon"] != starterInstanceID || len(exported.Bag) != 2 {
		t.Fatalf("exported progress missing equipment: %+v", exported)
	}
	restored := newEquipmentHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	restored.world.growth.profile = profile
	restoredToken, _, _ := restored.join()
	rp := restored.world.players[restoredToken]
	if err := restored.world.growth.restoreProgress(rp, exported); err != nil {
		t.Fatal(err)
	}
	restored.world.combat.ensureFighter(rp)
	restoredGrowth := restored.world.growth.playerSnapshot(rp)
	if len(restoredGrowth.Bag) != 2 || len(restoredGrowth.Bag[1].Affixes) != 1 ||
		restoredGrowth.Bag[1].Affixes[0] != affix || restoredGrowth.Equipment["weapon"] != starterInstanceID {
		t.Fatalf("restored equipment/affix mismatch: %+v", restoredGrowth)
	}

	// Legacy saves without an equipment map derive the weapon slot from equipped.
	legacy := &playerProgressState{
		Level: 1, XP: 0, Equipped: starterInstanceID,
		Bag: []ownedItem{{ID: starterInstanceID, Item: "item.moss_iron_spear"}},
	}
	if err := restored.world.growth.restoreProgress(rp, legacy); err != nil {
		t.Fatalf("legacy save rejected: %v", err)
	}
	if got := restored.world.growth.ensureProgress(rp).equipment["weapon"]; got != starterInstanceID {
		t.Fatalf("legacy weapon slot not derived: %q", got)
	}

	// Invalid equipment/affix states are rejected without mutating progress.
	badAffix := *exported
	badAffix.Bag = copyOwnedItems(exported.Bag)
	badAffix.Bag[1].Affixes = []ownedAffix{{ID: affix.ID, Stat: affix.Stat, Value: rule.Max + 1}}
	badAffix.Bag[1].Perfect = false
	if err := restored.world.growth.restoreProgress(rp, &badAffix); err == nil {
		t.Fatal("out-of-range affix accepted")
	}
	badPerfect := *exported
	badPerfect.Bag = copyOwnedItems(exported.Bag)
	badPerfect.Bag[1].Perfect = !badPerfect.Bag[1].Perfect
	if err := restored.world.growth.restoreProgress(rp, &badPerfect); err == nil {
		t.Fatal("inconsistent perfect flag accepted")
	}
	badSlot := *exported
	badSlot.Equipment = map[string]string{"weapon": starterInstanceID, "ring_1": "drop.1"}
	badSlot.Bag = append(copyOwnedItems(exported.Bag), ownedItem{ID: "drop.1", Item: "item.test_plate"})
	if err := restored.world.growth.restoreProgress(rp, &badSlot); err == nil {
		t.Fatal("slot/category mismatch accepted")
	}
	badDup := *exported
	badDup.Equipment = map[string]string{"weapon": starterInstanceID, "ring_1": "drop.1", "ring_2": "drop.1"}
	badDup.Bag = append(copyOwnedItems(exported.Bag), ownedItem{ID: "drop.1", Item: "item.test_ring"})
	if err := restored.world.growth.restoreProgress(rp, &badDup); err == nil {
		t.Fatal("duplicate equipped instance accepted")
	}
	badWeapon := *exported
	badWeapon.Equipped = ""
	if err := restored.world.growth.restoreProgress(rp, &badWeapon); err == nil {
		t.Fatal("weapon slot/equipped mismatch accepted")
	}
	// The rejected restores did not replace the valid progress.
	if got := restored.world.growth.ensureProgress(rp); len(got.bag) != 1 || got.equipment["weapon"] != starterInstanceID {
		t.Fatalf("failed restore mutated progress: %+v", got)
	}
}

func TestEquipmentPerfectRollAndProfileValidation(t *testing.T) {
	profile := equipmentGrowthProfile()
	profile.Affixes["affix.exact"] = affixRules{
		ID: "affix.exact", DisplayName: "精准", Stat: "attack", Min: 5, Max: 5,
		Slots: []string{"ring"}, Weight: 1,
	}
	profile.Items["item.test_ring"] = itemRules{
		ID: "item.test_ring", DisplayName: "测试戒", Asset: "asset.test_ring",
		Slot: "ring", Rarity: "rare", AttackBonus: 4, AffixPool: []string{"affix.exact"},
	}
	if err := validateGrowthProfile(profile); err != nil {
		t.Fatal(err)
	}
	g := &growth{profile: profile, rng: rand.New(rand.NewSource(1))}
	affixes, perfect := g.rollItemAffixes(profile.Items["item.test_ring"])
	if len(affixes) != 1 || affixes[0].Value != 5 || !perfect {
		t.Fatalf("perfect roll mismatch: %+v perfect=%v", affixes, perfect)
	}
	if err := g.validateOwnedAffixes(profile.Items["item.test_ring"], affixes, true); err != nil {
		t.Fatal(err)
	}

	badCases := map[string]func(*growthProfile){
		"unknown affix pool": func(p *growthProfile) {
			item := p.Items["item.test_ring"]
			item.AffixPool = []string{"affix.ghost"}
			p.Items["item.test_ring"] = item
		},
		"affix slot mismatch": func(p *growthProfile) {
			item := p.Items["item.test_ring"]
			item.AffixPool = []string{"affix.vital"}
			p.Items["item.test_ring"] = item
		},
		"supply kit overflow": func(p *growthProfile) { p.Player.BagCapacity = 2 },
		"bad slot key": func(p *growthProfile) {
			p.Slots = []slotRules{{Key: "weapon", Category: "weapon", Label: "武器"},
				{Key: "weapon", Category: "armor", Label: "重复"}}
		},
		"bad affix range": func(p *growthProfile) {
			p.Affixes["affix.keen"] = affixRules{ID: "affix.keen", DisplayName: "坏", Stat: "attack",
				Min: 6, Max: 2, Slots: []string{"ring"}, Weight: 10}
		},
		"drop level above max": func(p *growthProfile) {
			item := p.Items["item.test_medal"]
			item.LevelReq = p.Player.MaxLevel + 1
			p.Items["item.test_medal"] = item
			p.Monsters["monster.dummy"] = monsterReward{XP: 1, Drops: []growthDropRule{{Item: "item.test_medal", Weight: 1}}}
		},
	}
	for name, mutate := range badCases {
		clone := equipmentGrowthProfile()
		mutate(clone)
		if err := validateGrowthProfile(clone); err == nil {
			t.Errorf("%s: invalid equipment profile accepted", name)
		}
	}
}

func TestSpecialEquipmentRespectsSlotCategory(t *testing.T) {
	h := newEquipmentHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8}})
	g := h.world.growth
	g.profile.Slots = append(append([]slotRules{}, defaultEquipmentSlots...),
		slotRules{Key: "rune_1", Category: "rune", Label: "古代铭文 1"},
		slotRules{Key: "rune_2", Category: "rune", Label: "古代铭文 2"})
	g.profile.Items["item.test_rune"] = itemRules{
		ID: "item.test_rune", DisplayName: "测试铭文", Asset: "asset.test_rune",
		Slot: "rune", Rarity: "common", AttackBonus: 1,
	}
	g.profile.Player.SupplyKit = []string{"item.test_rune", "item.test_rune"}
	if err := validateGrowthProfile(g.profile); err != nil {
		t.Fatal(err)
	}
	token, _, _ := h.join()
	p := h.world.players[token]
	f := h.world.combat.ensureFighter(p)
	if _, ok := g.grantSupplyKit(p, f); !ok {
		t.Fatal("missing rune kit")
	}
	progress := g.ensureProgress(p)
	g.equip(h.world, p, f, "kit.1", "pendant")
	if progress.equipment["pendant"] != "" {
		t.Fatal("rune accepted in pendant slot")
	}
	g.equip(h.world, p, f, "kit.1", "rune_2")
	g.equip(h.world, p, f, "kit.2", "")
	if progress.equipment["rune_2"] != "kit.1" || progress.equipment["rune_1"] != "kit.2" {
		t.Fatalf("unexpected rune assignment: %v", progress.equipment)
	}
}
