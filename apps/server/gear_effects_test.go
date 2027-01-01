package main

import (
	"math"
	"math/rand"
	"testing"
	"time"
)

func testAffixGrowthCurves() map[string][]int {
	return map[string][]int{
		"flat":    {100, 122, 149, 182, 222, 271, 330, 402, 490, 598},
		"percent": {100, 115, 132, 152, 175, 201, 232, 267, 307, 350},
		"rate":    {100, 108, 117, 126, 136, 147, 159, 171, 184, 200},
	}
}

func newGearHarness(t *testing.T, mutate func(profile *growthProfile, rules *characterRules)) *combatHarness {
	t.Helper()
	return newGearHarnessSpawns(t, mutate, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
}

func newGearHarnessSpawns(t *testing.T, mutate func(profile *growthProfile, rules *characterRules), spawns []spawnDef) *combatHarness {
	t.Helper()
	profile := equipmentGrowthProfile()
	profile.AffixGrowth = testAffixGrowthCurves()
	rules := testCharacterRules()
	rules.Buffs["buff.moon_haste"] = characterBuffRules{
		Kind: "buff", DurationTicks: 120, Effects: map[string]int{"attack_speed": 15},
	}
	rules.Buffs["buff.moon_stride"] = characterBuffRules{
		Kind: "buff", DurationTicks: 60, Effects: map[string]int{"move_speed": 25},
	}
	if mutate != nil {
		mutate(profile, rules)
	}
	if err := validateGrowthProfile(profile); err != nil {
		t.Fatal(err)
	}
	layout := testCombatLayout(spawns)
	layout.Combat.Skills = map[string]skillRules{"skill.flame_wheel": testFlameWheelRules()}
	layout.Growth = profile
	layout.Character = rules
	world := newInstance(layout)
	world.growth.rng = rand.New(rand.NewSource(11))
	world.combat.rng = rand.New(rand.NewSource(11))
	return &combatHarness{t: t, world: world, now: time.Now()}
}

// equipGearInstance rolls an item's affixes (fixed for uniques), adds it to the
// bag and equips it into the given slot key.
func equipGearInstance(t *testing.T, h *combatHarness, p *player, instanceID, itemID, slotKey string) ownedItem {
	t.Helper()
	g := h.world.growth
	progress := g.ensureProgress(p)
	item, ok := g.profile.Items[itemID]
	if !ok {
		t.Fatalf("unknown gear item %s", itemID)
	}
	affixes, perfect := g.rollItemAffixes(item)
	owned := ownedItem{ID: instanceID, Item: itemID, Affixes: affixes, Perfect: perfect}
	progress.bag = append(progress.bag, owned)
	progress.equipment[slotKey] = instanceID
	if slotKey == slotWeapon {
		progress.equipped = instanceID
	}
	g.syncMax(p, p.fighter)
	p.fighter.version++
	return owned
}

func unequipGearInstance(p *player, slotKey string) {
	progress := p.progress
	delete(progress.equipment, slotKey)
}

func setGearItems(profile *growthProfile, setID, prefix, rarity string, slots ...string) []string {
	ids := make([]string, 0, len(slots))
	for _, slot := range slots {
		id := "item." + prefix + "_" + slot
		profile.Items[id] = itemRules{
			ID: id, DisplayName: prefix + slot, Asset: "asset.test_gear",
			Slot: slot, Rarity: rarity, DefenseBonus: 1, SetID: setID,
		}
		ids = append(ids, id)
	}
	return ids
}

func TestEquipmentAffixTierGrowthUnlockAndDistinctStats(t *testing.T) {
	profile := equipmentGrowthProfile()
	profile.AffixGrowth = testAffixGrowthCurves()
	profile.Affixes["affix.keen"] = affixRules{
		ID: "affix.keen", DisplayName: "锋锐", Stat: "attack", Growth: "flat", MinTier: 1,
		Min: 2, Max: 5, Slots: []string{"weapon", "ring", "medal"}, Weight: 50,
	}
	profile.Affixes["affix.butcher"] = affixRules{
		ID: "affix.butcher", DisplayName: "屠戮", Stat: "attack", Growth: "flat", MinTier: 1,
		Min: 4, Max: 8, Slots: []string{"weapon", "ring"}, Weight: 50,
	}
	profile.Affixes["affix.breaker"] = affixRules{
		ID: "affix.breaker", DisplayName: "破军", Stat: "break_power", Growth: "percent", MinTier: 2,
		Min: 1, Max: 3, Slots: []string{"ring"}, Weight: 30,
	}
	profile.Affixes["affix.precise"] = affixRules{
		ID: "affix.precise", DisplayName: "精准", Stat: "crit_rate", Growth: "rate", MinTier: 1,
		Min: 1, Max: 2, Slots: []string{"ring", "weapon"}, Weight: 20,
	}
	profile.AffixCounts = map[string]int{"common": 0, "rare": 1, "epic": 2}
	profile.Items["item.test_tier_ring"] = itemRules{
		ID: "item.test_tier_ring", DisplayName: "等阶戒", Asset: "asset.test_ring",
		Slot: "ring", Rarity: "epic", AttackBonus: 4, Tier: 10, LevelReq: 1,
		AffixPool: []string{"affix.keen", "affix.butcher", "affix.breaker", "affix.precise"},
	}
	if err := validateGrowthProfile(profile); err != nil {
		t.Fatal(err)
	}
	g := &growth{profile: profile, rng: rand.New(rand.NewSource(5))}

	cases := []struct {
		id       string
		tier     int
		min, max int
	}{
		{"affix.keen", 1, 2, 5},
		{"affix.keen", 10, 12, 30},
		{"affix.breaker", 2, 1, 3},
		{"affix.breaker", 10, 4, 11},
		{"affix.precise", 1, 1, 2},
		{"affix.precise", 10, 2, 4},
	}
	for _, tc := range cases {
		min, max := g.affixRange(profile.Affixes[tc.id], tc.tier)
		if min != tc.min || max != tc.max {
			t.Errorf("%s tier %d range = %d..%d, want %d..%d", tc.id, tc.tier, min, max, tc.min, tc.max)
		}
	}

	item := profile.Items["item.test_tier_ring"]
	for i := 0; i < 300; i++ {
		affixes, perfect := g.rollItemAffixes(item)
		if len(affixes) != 2 {
			t.Fatalf("epic roll expected 2 affixes, got %+v", affixes)
		}
		stats := map[string]bool{}
		allMax := true
		for _, affix := range affixes {
			if stats[affix.Stat] {
				t.Fatalf("roll repeated stat %s: %+v", affix.Stat, affixes)
			}
			stats[affix.Stat] = true
			rule := profile.Affixes[affix.ID]
			min, max := g.affixRange(rule, 10)
			if affix.Value < min || affix.Value > max || affix.Stat != rule.Stat {
				t.Fatalf("roll outside tier range: %+v rule=%+v range=%d..%d", affix, rule, min, max)
			}
			if affix.Value != max {
				allMax = false
			}
		}
		if perfect != allMax {
			t.Fatalf("perfect flag inconsistent: %+v perfect=%v", affixes, perfect)
		}
		if err := g.validateOwnedAffixes(item, affixes, perfect); err != nil {
			t.Fatalf("rolled affixes rejected: %v", err)
		}
	}

	tooTall := []ownedAffix{
		{ID: "affix.keen", Stat: "attack", Value: 31},
		{ID: "affix.breaker", Stat: "break_power", Value: 4},
	}
	if err := g.validateOwnedAffixes(item, tooTall, false); err == nil {
		t.Fatal("affix above tier-scaled max accepted")
	}
	tooShort := []ownedAffix{
		{ID: "affix.keen", Stat: "attack", Value: 11},
		{ID: "affix.breaker", Stat: "break_power", Value: 4},
	}
	if err := g.validateOwnedAffixes(item, tooShort, false); err == nil {
		t.Fatal("affix below tier-scaled min accepted")
	}
	duplicateStat := []ownedAffix{
		{ID: "affix.keen", Stat: "attack", Value: 20},
		{ID: "affix.butcher", Stat: "attack", Value: 30},
	}
	if err := g.validateOwnedAffixes(item, duplicateStat, false); err == nil {
		t.Fatal("duplicate stat on one item accepted")
	}

	// min_tier 2 affix cannot be listed on a tier-1 item.
	lowTier := equipmentGrowthProfile()
	lowTier.AffixGrowth = testAffixGrowthCurves()
	lowTier.Affixes = profile.Affixes
	lowTier.Items["item.test_tier_ring"] = itemRules{
		ID: "item.test_tier_ring", DisplayName: "等阶戒", Asset: "asset.test_ring",
		Slot: "ring", Rarity: "epic", AttackBonus: 4, Tier: 1, LevelReq: 1,
		AffixPool: []string{"affix.keen", "affix.breaker"},
	}
	if err := validateGrowthProfile(lowTier); err == nil {
		t.Fatal("affix above item tier accepted")
	}
	// Two affixes of the same stat cannot fill a 2-affix epic pool.
	sameStat := equipmentGrowthProfile()
	sameStat.AffixGrowth = testAffixGrowthCurves()
	sameStat.Affixes = profile.Affixes
	sameStat.Items["item.test_tier_ring"] = itemRules{
		ID: "item.test_tier_ring", DisplayName: "等阶戒", Asset: "asset.test_ring",
		Slot: "ring", Rarity: "epic", AttackBonus: 4, Tier: 2, LevelReq: 1,
		AffixPool: []string{"affix.keen", "affix.butcher"},
	}
	if err := validateGrowthProfile(sameStat); err == nil {
		t.Fatal("affix pool with too few distinct stats accepted")
	}
}

func TestEquipmentUniqueFixedAffixesValidation(t *testing.T) {
	profile := equipmentGrowthProfile()
	profile.AffixGrowth = testAffixGrowthCurves()
	profile.Affixes["affix.butcher"] = affixRules{
		ID: "affix.butcher", DisplayName: "屠戮", Stat: "attack", Growth: "flat", MinTier: 1,
		Min: 4, Max: 8, Slots: []string{"weapon"}, Weight: 16,
	}
	profile.Affixes["affix.moonwrath"] = affixRules{
		ID: "affix.moonwrath", DisplayName: "月怒", Stat: "moonlight_power", Growth: "percent", MinTier: 3,
		Min: 2, Max: 5, Slots: []string{"weapon"}, Weight: 8,
	}
	profile.Affixes["affix.keen"] = affixRules{
		ID: "affix.keen", DisplayName: "锋锐", Stat: "attack", Growth: "flat", MinTier: 1,
		Min: 2, Max: 5, Slots: []string{"weapon", "ring", "medal"}, Weight: 30,
	}
	profile.AffixCounts = map[string]int{"common": 0, "rare": 1, "epic": 2}
	unique := itemRules{
		ID: "item.test_unique", DisplayName: "传世长夜", Asset: "asset.test_ring",
		Slot: "weapon", Rarity: "epic", AttackBonus: 84, Tier: 3, LevelReq: 1,
		FixedAffixes: []string{"affix.butcher", "affix.moonwrath"},
		UniqueEffect: &itemUniqueEffect{ID: "effect.moon_haste", DisplayName: "烬月余韵", Description: "月辉解放后攻速提升。"},
	}
	profile.Items["item.test_unique"] = unique
	if err := validateGrowthProfile(profile); err != nil {
		t.Fatal(err)
	}
	g := &growth{profile: profile, rng: rand.New(rand.NewSource(9))}
	affixes, perfect := g.rollItemAffixes(unique)
	if len(affixes) != 2 || perfect {
		t.Fatalf("unique roll mismatch: %+v perfect=%v", affixes, perfect)
	}
	// T3 flat x1.49: 8*1.49=11.92 -> 12; T3 percent x1.32: 5*1.32=6.6 -> 7.
	if affixes[0] != (ownedAffix{ID: "affix.butcher", Stat: "attack", Value: 12}) ||
		affixes[1] != (ownedAffix{ID: "affix.moonwrath", Stat: "moonlight_power", Value: 7}) {
		t.Fatalf("unique fixed affix values mismatch: %+v", affixes)
	}
	if err := g.validateOwnedAffixes(unique, affixes, false); err != nil {
		t.Fatal(err)
	}
	if err := g.validateOwnedAffixes(unique, affixes, true); err == nil {
		t.Fatal("unique fixed affixes accepted as perfect")
	}
	badValue := []ownedAffix{
		{ID: "affix.butcher", Stat: "attack", Value: 11},
		{ID: "affix.moonwrath", Stat: "moonlight_power", Value: 7},
	}
	if err := g.validateOwnedAffixes(unique, badValue, false); err == nil {
		t.Fatal("unique affix below fixed max accepted")
	}

	badCases := map[string]func(*growthProfile){
		"unknown effect id": func(p *growthProfile) {
			item := p.Items["item.test_unique"]
			effect := *item.UniqueEffect
			effect.ID = "effect.ghost"
			item.UniqueEffect = &effect
			p.Items["item.test_unique"] = item
		},
		"fixed affix with pool": func(p *growthProfile) {
			item := p.Items["item.test_unique"]
			item.AffixPool = []string{"affix.keen"}
			p.Items["item.test_unique"] = item
		},
		"fixed affix duplicate stat": func(p *growthProfile) {
			item := p.Items["item.test_unique"]
			item.FixedAffixes = []string{"affix.butcher", "affix.keen"}
			p.Items["item.test_unique"] = item
		},
		"fixed affix locked tier": func(p *growthProfile) {
			item := p.Items["item.test_unique"]
			item.Tier = 2
			p.Items["item.test_unique"] = item
		},
		"unique without fixed affixes": func(p *growthProfile) {
			item := p.Items["item.test_unique"]
			item.FixedAffixes = nil
			p.Items["item.test_unique"] = item
		},
		"unique with affix_growth bad curve": func(p *growthProfile) {
			p.AffixGrowth["flat"] = []int{100, 110}
		},
	}
	for name, mutate := range badCases {
		clone := equipmentGrowthProfile()
		clone.AffixGrowth = testAffixGrowthCurves()
		clone.Affixes["affix.butcher"] = profile.Affixes["affix.butcher"]
		clone.Affixes["affix.moonwrath"] = profile.Affixes["affix.moonwrath"]
		clone.Affixes["affix.keen"] = profile.Affixes["affix.keen"]
		clone.AffixCounts = map[string]int{"common": 0, "rare": 1, "epic": 2}
		clone.Items["item.test_unique"] = unique
		mutate(clone)
		if err := validateGrowthProfile(clone); err == nil {
			t.Errorf("%s: invalid unique profile accepted", name)
		}
	}
}

func TestEquipmentSetThresholdsAndEmberEcho(t *testing.T) {
	profile := equipmentGrowthProfile()
	profile.AffixGrowth = testAffixGrowthCurves()
	emberItems := setGearItems(profile, "set.emberforge", "ember", "common",
		"armor", "helmet", "boots", "belt", "ring", "medal")
	moonItems := setGearItems(profile, "set.moonward", "moon", "common",
		"armor", "helmet", "boots", "belt", "ring", "medal")
	profile.Sets = map[string]setRules{
		"set.emberforge": {DisplayName: "余烬锻军", Bonuses: []setBonusRule{
			{Pieces: 2, Bonuses: map[string]int{"fire_damage": 6}},
			{Pieces: 4, Bonuses: map[string]int{"break_power": 6}},
			{Pieces: 6, Effect: "ember_echo", EffectParams: map[string]int{"moonlight_gain_percent": 20}},
		}},
		"set.moonward": {DisplayName: "月卫誓约", Bonuses: []setBonusRule{
			{Pieces: 2, Bonuses: map[string]int{"moonlight_max": 15}},
			{Pieces: 4, Bonuses: map[string]int{"poise": 8}},
			{Pieces: 6, Effect: "moon_resonance", EffectParams: map[string]int{"refund_percent": 20}},
		}},
	}
	badSet := equipmentGrowthProfile()
	badSet.Sets = map[string]setRules{
		"set.short": {DisplayName: "缺件", Bonuses: []setBonusRule{
			{Pieces: 3, Bonuses: map[string]int{"max_hp": 10}},
		}},
	}
	setGearItems(badSet, "set.short", "short", "common", "armor", "helmet")
	if err := validateGrowthProfile(badSet); err == nil {
		t.Fatal("set needing more pieces than assigned accepted")
	}
	badEffect := equipmentGrowthProfile()
	setGearItems(badEffect, "set.bad", "bad", "common", "armor", "helmet")
	badEffect.Sets = map[string]setRules{
		"set.bad": {DisplayName: "坏效果", Bonuses: []setBonusRule{
			{Pieces: 2, Effect: "ember_echo", EffectParams: map[string]int{"moonlight_gain_percent": 0}},
		}},
	}
	if err := validateGrowthProfile(badEffect); err == nil {
		t.Fatal("set with zero effect params accepted")
	}

	h := newGearHarness(t, func(p *growthProfile, _ *characterRules) {
		p.Sets = profile.Sets
		for _, itemID := range append(append([]string{}, emberItems...), moonItems...) {
			p.Items[itemID] = profile.Items[itemID]
		}
	})
	token, _, _ := h.join()
	h.place(token, 6.4, 0)
	p := h.world.players[token]
	f := p.fighter
	m := monsterByID(t, h, "actor.dummy")
	m.hp = 3000
	w := h.world
	g := w.growth

	equip := func(prefix string, items []string) {
		for _, itemID := range items {
			slot := profile.Items[itemID].Slot
			key := slot
			if slot == "ring" {
				key = "ring_1"
			}
			equipGearInstance(t, h, p, "set."+prefix+"."+slot, itemID, key)
		}
	}

	equip("ember", emberItems[:2])
	stats := g.calculateStats(p)
	if stats.value("fire_damage") != 6 || stats.value("break_power") != 0 {
		t.Fatalf("2-piece emberforge bonus mismatch: fire=%d break=%d", stats.value("fire_damage"), stats.value("break_power"))
	}
	equip("ember", emberItems[2:4])
	stats = g.calculateStats(p)
	if stats.value("break_power") != 6 {
		t.Fatalf("4-piece emberforge bonus mismatch: break=%d", stats.value("break_power"))
	}
	if _, ok := g.activeSetEffect(p.progress, setEffectEmberEcho); ok {
		t.Fatal("ember_echo active before 6 pieces")
	}
	equip("ember", emberItems[4:6])
	if params, ok := g.activeSetEffect(p.progress, setEffectEmberEcho); !ok || params["moonlight_gain_percent"] != 20 {
		t.Fatalf("6-piece ember_echo mismatch: %+v ok=%v", params, ok)
	}

	// 余烬回响: +20% moonlight against a debuffed monster, regular gain otherwise.
	m.buffs = map[string]int{"debuff.frostbite": 100}
	f.moonlight = 0
	w.combat.applyMonsterDamageEvent(w, p, f, m, 1, false, "", "", "hit")
	if f.moonlight != 4 {
		t.Fatalf("ember_echo moonlight gain mismatch: %d", f.moonlight)
	}
	m.buffs = nil
	f.moonlight = 0
	w.combat.applyMonsterDamageEvent(w, p, f, m, 1, false, "", "", "hit")
	if f.moonlight != 3 {
		t.Fatalf("plain moonlight gain mismatch: %d", f.moonlight)
	}

	// Swap to the moonward pieces and verify thresholds plus 月相共鸣 refund.
	// Use a fresh player for the second set to keep slot state clean.
	h2 := newGearHarness(t, func(pf *growthProfile, _ *characterRules) {
		pf.Sets = profile.Sets
		for _, itemID := range append(append([]string{}, emberItems...), moonItems...) {
			pf.Items[itemID] = profile.Items[itemID]
		}
	})
	tokenB, _, _ := h2.join()
	h2.place(tokenB, 6.4, 0)
	pB := h2.world.players[tokenB]
	for _, itemID := range moonItems {
		slot := profile.Items[itemID].Slot
		key := slot
		if slot == "ring" {
			key = "ring_1"
		}
		equipGearInstance(t, h2, pB, "set.moonward."+slot, itemID, key)
	}
	statsB := h2.world.growth.calculateStats(pB)
	if statsB.value("moonlight_max") != 115 || statsB.value("poise") != 8 {
		t.Fatalf("moonward stat bonuses mismatch: max=%d poise=%d",
			statsB.value("moonlight_max"), statsB.value("poise"))
	}
	h2.world.growth.syncMax(pB, pB.fighter)
	pB.fighter.moonlight = 80
	h2.world.combat.startMoonlightBurst(h2.world, pB, pB.fighter)
	if pB.fighter.moonlight != 16 {
		t.Fatalf("moon_resonance refund mismatch: %d", pB.fighter.moonlight)
	}
	h2.step(2)
	bursts := eventsOfKind(h2.snap(tokenB).Combat.Events, eventMoonlight)
	if len(bursts) != 1 || bursts[0].Amount != 80 {
		t.Fatalf("moonlight burst event mismatch: %+v", bursts)
	}
}

func TestCritPursuitSetEffect(t *testing.T) {
	profile := equipmentGrowthProfile()
	profile.AffixGrowth = testAffixGrowthCurves()
	items := setGearItems(profile, "set.redwake", "red", "common",
		"armor", "helmet", "boots", "belt", "ring", "medal", "necklace", "bracelet")
	profile.Sets = map[string]setRules{
		"set.redwake": {DisplayName: "赤潮", Bonuses: []setBonusRule{
			{Pieces: 2, Bonuses: map[string]int{"max_hp": 90}},
			{Pieces: 4, Bonuses: map[string]int{"crit_damage": 8, "attack_speed": 6}},
			{Pieces: 6, Effect: "crit_pursuit", EffectParams: map[string]int{"crits": 2, "window_ticks": 30, "percent": 150}},
			{Pieces: 8, Bonuses: map[string]int{"fire_damage": 12}},
		}},
	}
	for name, rule := range map[string]setBonusRule{
		"crits below two":  {Pieces: 6, Effect: "crit_pursuit", EffectParams: map[string]int{"crits": 1, "window_ticks": 30, "percent": 150}},
		"percent over cap": {Pieces: 6, Effect: "crit_pursuit", EffectParams: map[string]int{"crits": 2, "window_ticks": 30, "percent": 301}},
		"missing window":   {Pieces: 6, Effect: "crit_pursuit", EffectParams: map[string]int{"crits": 2, "percent": 150}},
	} {
		bad := equipmentGrowthProfile()
		setGearItems(bad, "set.redwake", "red", "common", "armor", "helmet", "boots", "belt", "ring", "medal")
		bad.Sets = map[string]setRules{"set.redwake": {DisplayName: "赤潮", Bonuses: []setBonusRule{rule}}}
		if err := validateGrowthProfile(bad); err == nil {
			t.Fatalf("invalid crit_pursuit accepted: %s", name)
		}
	}

	h := newGearHarnessSpawns(t, func(p *growthProfile, _ *characterRules) {
		p.Sets = profile.Sets
		for _, id := range items {
			p.Items[id] = profile.Items[id]
		}
	}, []spawnDef{
		{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0},
		{ID: "actor.other", Monster: "monster.dummy", X: 8, Z: 1.5},
		{ID: "actor.far", Monster: "monster.dummy", X: 8, Z: 19},
	})
	token, _, _ := h.join()
	h.place(token, 6.4, 0)
	p := h.world.players[token]
	f := p.fighter
	m := monsterByID(t, h, "actor.dummy")
	near := monsterByID(t, h, "actor.other")
	far := monsterByID(t, h, "actor.far")
	m.hp = 1_000_000
	g := h.world.growth
	equip := func(list []string) {
		for _, itemID := range list {
			slot := profile.Items[itemID].Slot
			key := slot
			if slot == "ring" {
				key = "ring_1"
			}
			equipGearInstance(t, h, p, "set.redwake."+slot, itemID, key)
		}
	}
	equip(items[:5])
	if _, ok := g.activeSetEffect(p.progress, setEffectCritPursuit); ok {
		t.Fatal("crit_pursuit active before 6 pieces")
	}
	equip(items[5:6])
	if params, ok := g.activeSetEffect(p.progress, setEffectCritPursuit); !ok ||
		params["crits"] != 2 || params["window_ticks"] != 30 || params["percent"] != 150 {
		t.Fatalf("6-piece crit_pursuit mismatch: %+v ok=%v", params, ok)
	}
	stats := g.calculateStats(p)
	if stats.value("crit_rate") != 0 || stats.value("damage_bonus") != 0 {
		t.Fatalf("unexpected offense stats: crit=%d bonus=%d", stats.value("crit_rate"), stats.value("damage_bonus"))
	}
	pursuit := max(1, int(math.Round(float64(stats.Attack)*150/100)))
	hit := func(damage int, crit bool) int {
		m.poise = -1_000_000
		before := m.hp
		h.world.combat.applyMonsterDamageEvent(h.world, p, f, m, damage, crit, eventHit, "", "")
		return before - m.hp
	}
	if got := hit(100, false); got != 100 {
		t.Fatalf("plain hit delta = %d", got)
	}
	if got := hit(100, true); got != 100 {
		t.Fatalf("first crit triggered pursuit: delta=%d", got)
	}
	if got := hit(100, false); got != 100 || f.critStreak != 0 {
		t.Fatalf("non-crit must reset the streak: delta=%d streak=%d", got, f.critStreak)
	}
	if got := hit(100, true); got != 100 {
		t.Fatalf("crit delta=%d", got)
	}
	if got := hit(100, true); got != 100+pursuit {
		t.Fatalf("second consecutive crit delta=%d, want %d", got, 100+pursuit)
	}
	if f.critStreak != 0 {
		t.Fatal("streak not consumed by pursuit")
	}
	// A gap longer than window_ticks restarts the streak.
	hit(100, true)
	h.world.combat.tick += 31
	if got := hit(100, true); got != 100 {
		t.Fatalf("crit outside window triggered pursuit: delta=%d", got)
	}
	if got := hit(100, true); got != 100+pursuit {
		t.Fatalf("consecutive crit after window delta=%d, want %d", got, 100+pursuit)
	}
	// Lethal crits still feed the streak. When the armed strike has no living
	// original target it redirects to the nearest living enemy in target range.
	near.hp, near.state, far.hp, far.state = 500_000, combatStateIdle, 500_000, combatStateIdle
	hitOn := func(target *combatMonster, damage int, crit bool) int {
		target.poise = -1_000_000
		before := target.hp
		h.world.combat.applyMonsterDamageEvent(h.world, p, f, target, damage, crit, eventHit, "", "")
		return before - target.hp
	}
	if got := hitOn(near, 100, true); got != 100 || f.critStreak != 1 {
		t.Fatalf("arming crit delta=%d streak=%d", got, f.critStreak)
	}
	m.hp, m.state = 50, combatStateIdle
	nearBefore := near.hp
	if got := hitOn(m, 100, true); got != 50 || m.hp != 0 || m.state != combatStateDead {
		t.Fatalf("lethal crit delta=%d hp=%d state=%q", got, m.hp, m.state)
	}
	if got := nearBefore - near.hp; got != pursuit || f.critStreak != 0 {
		t.Fatalf("redirect pursuit delta=%d, want %d, streak=%d", got, pursuit, f.critStreak)
	}
	if far.hp != 500_000 {
		t.Fatalf("far monster hit: %d", far.hp)
	}
	// A lethal chain with no living enemy in range is consumed without a strike.
	if got := hitOn(near, 100, true); got != 100 || f.critStreak != 1 {
		t.Fatalf("arming crit delta=%d streak=%d", got, f.critStreak)
	}
	near.hp = 50
	if got := hitOn(near, 100, true); got != 50 || near.hp != 0 || f.critStreak != 0 {
		t.Fatalf("lethal chain delta=%d hp=%d streak=%d", got, near.hp, f.critStreak)
	}
	if got := hitOn(far, 100, true); got != 100 || f.critStreak != 1 {
		t.Fatalf("chain leaked into out-of-range target: delta=%d streak=%d", got, f.critStreak)
	}
	// Without six pieces the effect is off: no streak is kept and no pursuit fires.
	unequipGearInstance(p, "medal")
	hitOn(far, 100, true)
	if f.critStreak != 0 {
		t.Fatal("streak kept while effect inactive")
	}
	if got := hitOn(far, 100, true); got != 100 {
		t.Fatalf("inactive crit_pursuit triggered: delta=%d", got)
	}
}

func TestNightRetortSetEffect(t *testing.T) {
	profile := equipmentGrowthProfile()
	profile.AffixGrowth = testAffixGrowthCurves()
	items := setGearItems(profile, "set.night", "night", "common", "armor", "helmet", "boots", "belt")
	profile.Sets = map[string]setRules{
		"set.night": {DisplayName: "长夜", Bonuses: []setBonusRule{
			{Pieces: 4, Effect: "night_retort", EffectParams: map[string]int{"hits": 4, "percent": 100, "heal_percent": 10}},
		}},
	}
	for name, params := range map[string]map[string]int{
		"hits below two":  {"hits": 1, "percent": 100, "heal_percent": 10},
		"hits above ten":  {"hits": 11, "percent": 100, "heal_percent": 10},
		"percent too low": {"hits": 4, "percent": 19, "heal_percent": 10},
		"heal over cap":   {"hits": 4, "percent": 100, "heal_percent": 21},
		"missing hits":    {"percent": 100, "heal_percent": 10},
	} {
		bad := equipmentGrowthProfile()
		setGearItems(bad, "set.night", "night", "common", "armor", "helmet", "boots", "belt")
		bad.Sets = map[string]setRules{"set.night": {DisplayName: "长夜", Bonuses: []setBonusRule{
			{Pieces: 4, Effect: "night_retort", EffectParams: params},
		}}}
		if err := validateGrowthProfile(bad); err == nil {
			t.Fatalf("invalid night_retort accepted: %s", name)
		}
	}

	mutate := func(p *growthProfile, _ *characterRules) {
		p.Sets = profile.Sets
		for _, id := range items {
			p.Items[id] = profile.Items[id]
		}
	}
	equipAll := func(h *combatHarness, p *player) {
		for i, itemID := range items {
			slot := profile.Items[itemID].Slot
			equipGearInstance(t, h, p, "set.night."+slot, itemID, slot)
			if i < 3 {
				if _, ok := h.world.growth.activeSetEffect(p.progress, setEffectNightRetort); ok {
					t.Fatal("night_retort active before 4 pieces")
				}
			}
		}
	}
	h := newGearHarness(t, mutate)
	token, _, _ := h.join()
	h.place(token, 6.4, 0)
	p := h.world.players[token]
	f := p.fighter
	m := monsterByID(t, h, "actor.dummy")
	m.hp = 1_000_000
	g := h.world.growth
	equipAll(h, p)
	if params, ok := g.activeSetEffect(p.progress, setEffectNightRetort); !ok || params["hits"] != 4 {
		t.Fatalf("4-piece night_retort mismatch: %+v ok=%v", params, ok)
	}
	stats := g.calculateStats(p)
	if stats.value("damage_bonus") != 0 || stats.value("crit_rate") != 0 {
		t.Fatalf("unexpected offense stats: crit=%d bonus=%d", stats.value("crit_rate"), stats.value("damage_bonus"))
	}
	counter := max(1, int(math.Round(float64(stats.Attack))))
	f.maxHP, f.hp = 400, 300
	w := h.world
	hurt := func(amount int) { w.combat.applyPlayerDamage(w, p, amount, "actor.dummy") }
	hpBefore := m.hp
	for i := 0; i < 3; i++ {
		hurt(10)
	}
	if f.hp != 270 || f.retortStacks != 3 || m.hp != hpBefore {
		t.Fatalf("below-threshold hits: hp=%d stacks=%d monster=%d", f.hp, f.retortStacks, hpBefore-m.hp)
	}
	hurt(20)
	if m.hp != hpBefore-counter || f.hp != 290 || f.retortStacks != 0 {
		t.Fatalf("retort hit: monsterDelta=%d hp=%d stacks=%d want=%d/290/0", hpBefore-m.hp, f.hp, f.retortStacks, counter)
	}
	// The heal clamps at max HP.
	f.hp, f.retortStacks = 395, 3
	hpBefore = m.hp
	hurt(5)
	if m.hp != hpBefore-counter || f.hp != 400 || f.retortStacks != 0 {
		t.Fatalf("clamped retort: monsterDelta=%d hp=%d stacks=%d", hpBefore-m.hp, f.hp, f.retortStacks)
	}
	// Inactive below four pieces: stacks are dropped and no retort fires.
	unequipGearInstance(p, "belt")
	f.hp, f.retortStacks = 300, 3
	hpBefore = m.hp
	hurt(10)
	if m.hp != hpBefore || f.retortStacks != 0 || f.hp != 290 {
		t.Fatalf("inactive retort: monsterDelta=%d hp=%d stacks=%d", hpBefore-m.hp, f.hp, f.retortStacks)
	}

	// A full stack waits when no living monster is in target range.
	hf := newGearHarnessSpawns(t, mutate, []spawnDef{{ID: "actor.far", Monster: "monster.dummy", X: 8, Z: 19}})
	tokenF, _, _ := hf.join()
	hf.place(tokenF, 6.4, 0)
	pf := hf.world.players[tokenF]
	ff := pf.fighter
	far := monsterByID(t, hf, "actor.far")
	far.hp = 1_000_000
	equipAll(hf, pf)
	ff.maxHP, ff.hp = 400, 300
	wf := hf.world
	hpBefore = far.hp
	for i := 0; i < 4; i++ {
		wf.combat.applyPlayerDamage(wf, pf, 5, "actor.far")
	}
	if far.hp != hpBefore || ff.hp != 280 || ff.retortStacks != 4 {
		t.Fatalf("out-of-range retort: monsterDelta=%d hp=%d stacks=%d", hpBefore-far.hp, ff.hp, ff.retortStacks)
	}
	far.x, far.z = 7, 0
	wf.combat.applyPlayerDamage(wf, pf, 1, "actor.far")
	if far.hp != hpBefore-counter || ff.hp != 319 || ff.retortStacks != 0 {
		t.Fatalf("deferred retort: monsterDelta=%d hp=%d stacks=%d", hpBefore-far.hp, ff.hp, ff.retortStacks)
	}
}

func TestNightRetortOverflowWardLifecycle(t *testing.T) {
	profile := equipmentGrowthProfile()
	profile.AffixGrowth = testAffixGrowthCurves()
	items := setGearItems(profile, "set.night", "night", "common", "armor", "helmet", "boots", "belt")
	profile.Sets = map[string]setRules{
		"set.night": {DisplayName: "长夜", Bonuses: []setBonusRule{
			{Pieces: 4, Effect: "night_retort", EffectParams: map[string]int{"hits": 4, "percent": 100, "heal_percent": 10}},
		}},
	}
	h := newGearHarness(t, func(p *growthProfile, _ *characterRules) {
		p.Sets = profile.Sets
		for _, id := range items {
			p.Items[id] = profile.Items[id]
		}
	})
	token, _, _ := h.join()
	h.place(token, 6.4, 0)
	p := h.world.players[token]
	f := p.fighter
	g := h.world.growth
	c := h.world.combat
	m := monsterByID(t, h, "actor.dummy")
	m.hp = 1_000_000
	for _, itemID := range items {
		slot := profile.Items[itemID].Slot
		equipGearInstance(t, h, p, "ward."+slot, itemID, slot)
	}
	if _, ok := g.activeSetEffect(p.progress, setEffectNightRetort); !ok {
		t.Fatal("night_retort did not activate after equipping the four-piece set")
	}
	const heal = 40 // 10% of 400 max HP
	wardEvents := func(start int) []combatEvent {
		var out []combatEvent
		if start < 0 || start > len(c.events) {
			start = 0
		}
		for _, event := range c.events[start:] {
			if event.Kind == eventWard {
				out = append(out, event)
			}
		}
		return out
	}
	f.maxHP, f.hp = 400, 400
	f.retortStacks, f.vowWard = 3, 1
	hpBefore := m.hp
	start := len(c.events)
	c.applyPlayerDamage(h.world, p, 1, "actor.dummy")
	if f.hp != 400 || f.vowWard != heal || f.retortStacks != 0 || m.hp >= hpBefore {
		t.Fatalf("full-health retort: hp=%d ward=%d stacks=%d monsterDelta=%d",
			f.hp, f.vowWard, f.retortStacks, hpBefore-m.hp)
	}
	events := wardEvents(start)
	if len(events) != 2 || events[0].Reason != "absorbed" || events[0].Amount != 1 ||
		events[1].Reason != "overflow" || events[1].Amount != heal {
		t.Fatalf("full-health ward events mismatch: %+v", events)
	}
	// Partial absorption consumes the ward first, then applies the remainder
	// and still counts the monster hit toward the next retort.
	f.maxHP, f.hp, f.retortStacks, f.vowWard = 400, 390, 0, 15
	start = len(c.events)
	c.applyPlayerDamage(h.world, p, 25, "actor.dummy")
	if f.hp != 380 || f.vowWard != 0 || f.retortStacks != 1 {
		t.Fatalf("partial ward absorption: hp=%d ward=%d stacks=%d", f.hp, f.vowWard, f.retortStacks)
	}
	events = wardEvents(start)
	if len(events) != 1 || events[0].Reason != "absorbed" || events[0].Amount != 15 {
		t.Fatalf("partial ward events mismatch: %+v", events)
	}
	// Fully absorbed hits never reach the hurt event, but each one advances the
	// vow counter exactly once.
	f.maxHP, f.hp, f.retortStacks, f.vowWard = 400, 400, 0, heal
	for expected := 1; expected <= 3; expected++ {
		hpBefore = m.hp
		c.applyPlayerDamage(h.world, p, 5, "actor.dummy")
		if f.hp != 400 || m.hp != hpBefore || f.retortStacks != expected || f.vowWard != heal-expected*5 {
			t.Fatalf("full absorption %d: hp=%d monsterDelta=%d stacks=%d ward=%d",
				expected, f.hp, hpBefore-m.hp, f.retortStacks, f.vowWard)
		}
	}
	// Overflow from a retort is capped at one heal's worth, even when earlier
	// ward remains after the triggering hit's absorption.
	f.hp, f.retortStacks, f.vowWard = 400, 3, 35
	hpBefore = m.hp
	start = len(c.events)
	c.applyPlayerDamage(h.world, p, 1, "actor.dummy")
	if f.vowWard != heal || f.retortStacks != 0 || m.hp >= hpBefore {
		t.Fatalf("ward cap mismatch: ward=%d stacks=%d monsterDelta=%d", f.vowWard, f.retortStacks, hpBefore-m.hp)
	}
	events = wardEvents(start)
	if len(events) != 2 || events[0].Amount != 1 || events[1].Reason != "overflow" || events[1].Amount != heal-34 {
		t.Fatalf("capped overflow events mismatch: %+v", events)
	}
	// Unequipping immediately clears both stacks and ward; equipping the set
	// again starts clean instead of restoring stale state.
	f.retortStacks, f.vowWard = 3, heal
	versionBefore := f.version
	g.unequip(h.world, p, f, "ward.belt", "belt")
	if f.retortStacks != 0 || f.vowWard != 0 || f.version <= versionBefore {
		t.Fatalf("unequip left night state: stacks=%d ward=%d version=%d/%d",
			f.retortStacks, f.vowWard, f.version, versionBefore)
	}
	g.equip(h.world, p, f, "ward.belt", "belt")
	if f.retortStacks != 0 || f.vowWard != 0 {
		t.Fatalf("re-equipping restored stale night state: stacks=%d ward=%d", f.retortStacks, f.vowWard)
	}
	// Death clears the same transient state.
	f.alive, f.respawn = true, 0
	f.maxHP, f.hp, f.retortStacks, f.vowWard = 400, 10, 2, heal
	c.applyPlayerDamage(h.world, p, 100, "actor.dummy")
	if f.alive || f.retortStacks != 0 || f.vowWard != 0 || f.respawn <= 0 {
		t.Fatalf("death left night state: alive=%v stacks=%d ward=%d respawn=%d",
			f.alive, f.retortStacks, f.vowWard, f.respawn)
	}
	// The respawn transition also clears any state carried into the death
	// timer, independent of the death cleanup path.
	f.retortStacks, f.vowWard, f.respawn = 3, 25, 1
	h.step(1)
	if !f.alive || f.retortStacks != 0 || f.vowWard != 0 {
		t.Fatalf("respawn left night state: alive=%v stacks=%d ward=%d", f.alive, f.retortStacks, f.vowWard)
	}
}

func TestTideSurgeSetEffect(t *testing.T) {
	profile := equipmentGrowthProfile()
	profile.AffixGrowth = testAffixGrowthCurves()
	items := setGearItems(profile, "set.tide", "tide", "common", "armor", "helmet")
	profile.Sets = map[string]setRules{
		"set.tide": {DisplayName: "潮汐", Bonuses: []setBonusRule{
			{Pieces: 2, Effect: "tide_surge", EffectParams: map[string]int{"window_ticks": 40, "haste_percent": 100, "refund_percent": 30}},
		}},
	}
	for name, params := range map[string]map[string]int{
		"short window":  {"window_ticks": 19, "haste_percent": 100, "refund_percent": 30},
		"haste low":     {"window_ticks": 40, "haste_percent": 9, "refund_percent": 30},
		"haste high":    {"window_ticks": 40, "haste_percent": 201, "refund_percent": 30},
		"refund zero":   {"window_ticks": 40, "haste_percent": 100, "refund_percent": 0},
		"missing haste": {"window_ticks": 40, "refund_percent": 30},
	} {
		bad := equipmentGrowthProfile()
		setGearItems(bad, "set.tide", "tide", "common", "armor", "helmet")
		bad.Sets = map[string]setRules{"set.tide": {DisplayName: "潮汐", Bonuses: []setBonusRule{
			{Pieces: 2, Effect: "tide_surge", EffectParams: params},
		}}}
		if err := validateGrowthProfile(bad); err == nil {
			t.Fatalf("invalid tide_surge accepted: %s", name)
		}
	}

	h := newGearHarness(t, func(p *growthProfile, _ *characterRules) {
		p.Sets = profile.Sets
		for _, id := range items {
			p.Items[id] = profile.Items[id]
		}
	})
	token, _, _ := h.join()
	h.place(token, 6.4, 0)
	p := h.world.players[token]
	f := p.fighter
	g := h.world.growth
	monsterByID(t, h, "actor.dummy").hp = 1_000_000
	equipGearInstance(t, h, p, "set.tide."+profile.Items[items[0]].Slot, items[0], "armor")
	if _, ok := g.activeSetEffect(p.progress, setEffectTideSurge); ok {
		t.Fatal("tide_surge active before 2 pieces")
	}
	equipGearInstance(t, h, p, "set.tide."+profile.Items[items[1]].Slot, items[1], "helmet")
	if params, ok := g.activeSetEffect(p.progress, setEffectTideSurge); !ok || params["window_ticks"] != 40 {
		t.Fatalf("2-piece tide_surge mismatch: %+v ok=%v", params, ok)
	}
	w := h.world
	c := w.combat
	f.moonlight = 80
	c.startMoonlightBurst(w, p, f)
	if f.moonlight != 24 || f.tideTicks != 40 || f.tideHaste != 100 || f.tideCredit != 0 {
		t.Fatalf("tide surge start: moon=%d ticks=%d haste=%d credit=%d", f.moonlight, f.tideTicks, f.tideHaste, f.tideCredit)
	}
	// 100% haste halves remaining cooldowns for ten ticks.
	f.skillCDs = map[string]int{"skill.a": 100, "skill.b": 40}
	h.step(10)
	if f.skillCDs["skill.a"] != 80 || f.skillCDs["skill.b"] != 20 || f.tideTicks != 30 {
		t.Fatalf("tide haste 100%%: a=%d b=%d ticks=%d", f.skillCDs["skill.a"], f.skillCDs["skill.b"], f.tideTicks)
	}
	// Fractional haste accumulates one extra tick every two ticks.
	f.skillCDs = map[string]int{"skill.a": 50}
	f.tideTicks, f.tideHaste, f.tideCredit = 10, 50, 0
	h.step(2)
	if f.skillCDs["skill.a"] != 47 || f.tideTicks != 8 || f.tideCredit != 0 {
		t.Fatalf("tide haste 50%%: cd=%d ticks=%d credit=%d", f.skillCDs["skill.a"], f.tideTicks, f.tideCredit)
	}
	// The window expires and clears its accumulated credit.
	f.skillCDs = map[string]int{"skill.a": 50}
	f.tideTicks, f.tideHaste, f.tideCredit = 2, 100, 0
	h.step(3)
	if f.skillCDs["skill.a"] != 45 || f.tideTicks != 0 || f.tideHaste != 0 || f.tideCredit != 0 {
		t.Fatalf("tide expiry: cd=%d ticks=%d haste=%d credit=%d", f.skillCDs["skill.a"], f.tideTicks, f.tideHaste, f.tideCredit)
	}
	// Without both pieces the burst neither refunds nor opens a window.
	unequipGearInstance(p, "helmet")
	f.moonlight = 80
	c.startMoonlightBurst(w, p, f)
	if f.moonlight != 0 || f.tideTicks != 0 {
		t.Fatalf("inactive tide_surge: moon=%d ticks=%d", f.moonlight, f.tideTicks)
	}
}

func TestEquipmentUniqueRuleEffectsInCombat(t *testing.T) {
	affix := func(id, stat, growth string, minTier, min, max int, slots ...string) affixRules {
		return affixRules{ID: id, DisplayName: id, Stat: stat, Growth: growth, MinTier: minTier,
			Min: min, Max: max, Slots: slots, Weight: 10}
	}
	uniqueItem := func(id, slot string, fixed []string, effect string) itemRules {
		return itemRules{
			ID: id, DisplayName: id, Asset: "asset.test_ring", Slot: slot, Rarity: "epic",
			Tier: 3, LevelReq: 1, FixedAffixes: fixed,
			UniqueEffect: &itemUniqueEffect{ID: effect, DisplayName: effect, Description: "测试传世效果。"},
		}
	}
	mutate := func(profile *growthProfile, rules *characterRules) {
		profile.Affixes["affix.t_butcher"] = affix("affix.t_butcher", "attack", "flat", 1, 4, 8, "weapon")
		profile.Affixes["affix.t_moonwrath"] = affix("affix.t_moonwrath", "moonlight_power", "percent", 3, 2, 5, "weapon")
		profile.Affixes["affix.t_poise"] = affix("affix.t_poise", "poise", "percent", 1, 30, 30, "helmet")
		profile.Affixes["affix.t_frostbrand"] = affix("affix.t_frostbrand", "frost_damage", "percent", 1, 2, 4, "necklace")
		profile.Affixes["affix.t_vital"] = affix("affix.t_vital", "max_hp", "flat", 1, 8, 20, "ring")
		profile.Affixes["affix.t_authority"] = affix("affix.t_authority", "damage_bonus", "percent", 1, 1, 2, "medal")
		profile.Affixes["affix.t_lightfoot"] = affix("affix.t_lightfoot", "move_speed", "rate", 1, 1, 2, "boots")
		profile.Items["item.t_blade"] = uniqueItem("item.t_blade", "weapon", []string{"affix.t_butcher", "affix.t_moonwrath"}, uniqueMoonHaste)
		profile.Items["item.t_crown"] = uniqueItem("item.t_crown", "helmet", []string{"affix.t_poise"}, uniqueStillNight)
		profile.Items["item.t_amulet"] = uniqueItem("item.t_amulet", "necklace", []string{"affix.t_frostbrand"}, uniqueFrostVow)
		profile.Items["item.t_seal"] = uniqueItem("item.t_seal", "ring", []string{"affix.t_vital"}, uniqueVigilSeal)
		profile.Items["item.t_badge"] = uniqueItem("item.t_badge", "medal", []string{"affix.t_authority"}, uniqueDawnSigil)
		profile.Items["item.t_boots"] = uniqueItem("item.t_boots", "boots", []string{"affix.t_lightfoot"}, uniqueMoonStride)
		crown := profile.Items["item.t_crown"]
		crown.Tier = 1
		profile.Items["item.t_crown"] = crown
	}

	t.Run("moon haste and stride after burst", func(t *testing.T) {
		h := newGearHarness(t, mutate)
		token, _, _ := h.join()
		h.place(token, 6.4, 0)
		p := h.world.players[token]
		f := p.fighter
		equipGearInstance(t, h, p, "u.blade", "item.t_blade", "weapon")
		equipGearInstance(t, h, p, "u.boots", "item.t_boots", "boots")
		f.moonlight = 80
		h.world.combat.startMoonlightBurst(h.world, p, f)
		if f.buffs[buffMoonHaste] != 120 || f.buffs[buffMoonStride] != 60 {
			t.Fatalf("unique burst buffs mismatch: %+v", f.buffs)
		}
		stats := h.world.growth.calculateStats(p)
		if stats.value("attack_speed") != 15 || stats.value("move_speed") != 27 {
			t.Fatalf("unique buff stats mismatch: atk_spd=%d move=%d", stats.value("attack_speed"), stats.value("move_speed"))
		}
	})

	t.Run("still night stun immunity at 30 poise", func(t *testing.T) {
		h := newGearHarness(t, mutate)
		token, _, _ := h.join()
		p := h.world.players[token]
		f := p.fighter
		equipGearInstance(t, h, p, "u.crown", "item.t_crown", "helmet")
		if got := h.world.growth.calculateStats(p).value("poise"); got != 30 {
			t.Fatalf("unique crown poise mismatch: %d", got)
		}
		if ok := h.world.combat.applyBuff(h.world, p, "debuff.stunned", "actor.dummy"); ok {
			t.Fatal("stun applied despite 静夜之心 immunity")
		}
		if h.world.combat.isStunned(f) {
			t.Fatal("player stunned despite immunity")
		}
		h.step(2)
		denied := eventsOfKind(h.snap(token).Combat.Events, eventDenied)
		if len(denied) != 1 || denied[0].Reason != "stun_immune" {
			t.Fatalf("stun immunity denial mismatch: %+v", denied)
		}
		unequipGearInstance(p, "helmet")
		if ok := h.world.combat.applyBuff(h.world, p, "debuff.stunned", "actor.dummy"); !ok {
			t.Fatal("stun not applied after removing unique helmet")
		}
	})

	t.Run("frost vow bonus against broken targets", func(t *testing.T) {
		h := newGearHarness(t, mutate)
		token, _, _ := h.join()
		h.place(token, 6.4, 0)
		p := h.world.players[token]
		f := p.fighter
		m := monsterByID(t, h, "actor.dummy")
		m.hp = 3000
		equipGearInstance(t, h, p, "u.amulet", "item.t_amulet", "necklace")
		m.broken = 20
		h.world.combat.applyMonsterDamage(h.world, p, f, m, 100, false)
		// 破绽 +20% = 120, then 霜誓 +12% = round(134.4) = 134.
		if m.hp != 3000-134 {
			t.Fatalf("frost_vow damage mismatch: hp=%d", m.hp)
		}
	})

	t.Run("vigil seal under 30 percent hp", func(t *testing.T) {
		h := newGearHarness(t, mutate)
		token, _, _ := h.join()
		p := h.world.players[token]
		f := p.fighter
		equipGearInstance(t, h, p, "u.seal", "item.t_seal", "ring_1")
		f.hp = 30
		h.world.combat.applyPlayerDamage(h.world, p, 20, "actor.dummy")
		if f.hp != 12 {
			t.Fatalf("vigil_seal damage reduction mismatch: hp=%d", f.hp)
		}
		f.hp = 60
		h.world.combat.applyPlayerDamage(h.world, p, 20, "actor.dummy")
		if f.hp != 40 {
			t.Fatalf("vigil_seal applied above threshold: hp=%d", f.hp)
		}
	})

	t.Run("dawn sigil heals on break", func(t *testing.T) {
		h := newGearHarness(t, mutate)
		token, _, _ := h.join()
		h.place(token, 6.4, 0)
		p := h.world.players[token]
		f := p.fighter
		m := monsterByID(t, h, "actor.dummy")
		m.hp = 3000
		equipGearInstance(t, h, p, "u.badge", "item.t_badge", "medal")
		f.hp = f.maxHP - 50
		before := f.hp
		h.world.combat.addMonsterBreak(h.world, p, f, m, h.world.combat.monsterPoiseMax(m))
		if m.broken == 0 {
			t.Fatal("break did not trigger")
		}
		if f.hp != before+9 {
			t.Fatalf("dawn_sigil heal mismatch: before=%d after=%d", before, f.hp)
		}
		h.step(2)
		heals := eventsOfKind(h.snap(token).Combat.Events, eventHeal)
		if len(heals) != 1 || heals[0].Reason != "dawn_sigil" || heals[0].Amount != 9 {
			t.Fatalf("dawn_sigil heal event mismatch: %+v", heals)
		}
	})
}
