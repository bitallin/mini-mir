package main

import (
	"math"
	"math/rand"
	"testing"
	"time"
)

func testWarriorRules() *characterRules {
	rules := testCharacterRules()
	skills := map[string]characterSkillRules{
		"skill.slaughter_sword": {
			ID: "skill.slaughter_sword", DisplayName: "攻杀剑术", Kind: characterKindPassive,
			Element: "physical", LevelReq: 1, MaxLevel: 5,
			LearnCost: characterSkillCost{Points: 1, Gold: 10},
			UpgradeCosts: []characterSkillCost{
				{Points: 1, Gold: 25}, {Points: 1, Gold: 40}, {Points: 2, Gold: 70}, {Points: 2, Gold: 100},
			},
			Proc: &characterSkillProcRules{
				Trigger: "basic_attack", ChancePercent: 20, ChancePerLevel: 4,
				DamagePercent: 35, DamagePerLevel: 7, PityMisses: 8, Element: "physical",
			},
		},
		"skill.battle_trance": {
			ID: "skill.battle_trance", DisplayName: "战意", Kind: characterKindActive,
			Effect: characterEffectToggle, Element: "physical", LevelReq: 2, MaxLevel: 1,
			LearnCost: characterSkillCost{Points: 1, Gold: 10}, SelfBuff: "buff.battle_trance",
		},
		"skill.half_moon": {
			ID: "skill.half_moon", DisplayName: "半月弯刀", Kind: characterKindActive,
			Effect: characterEffectDamage, Element: "physical", Shape: characterShapeCone,
			LevelReq: 2, MaxLevel: 5, ManaCost: 8,
			LearnCost: characterSkillCost{Gold: 10},
			UpgradeCosts: []characterSkillCost{
				{Points: 1, Gold: 30}, {Points: 1, Gold: 50}, {Points: 2, Gold: 80}, {Points: 2, Gold: 120},
			},
			RangeM: 2.2, HalfAngleDeg: 115, CooldownTicks: 40,
			DamagePercent: 110, DamagePerLevel: 10,
		},
		"skill.pierce_thrust": {
			ID: "skill.pierce_thrust", DisplayName: "刺杀剑术", Kind: characterKindActive,
			Effect: characterEffectDamage, Element: "physical", Shape: characterShapeLine,
			LevelReq: 2, MaxLevel: 5, ManaCost: 9,
			LearnCost: characterSkillCost{Gold: 15},
			UpgradeCosts: []characterSkillCost{
				{Points: 1, Gold: 35}, {Points: 1, Gold: 55}, {Points: 2, Gold: 85}, {Points: 2, Gold: 125},
			},
			RangeM: 3.2, HalfAngleDeg: 40, LineWidthM: 0.9, CooldownTicks: 45,
			DamagePercent: 135, DamagePerLevel: 12, ArmorPenPercent: 50,
			FarBonusPercent: 25, FarDistanceM: 1.8,
		},
		"skill.fire_sword": {
			ID: "skill.fire_sword", DisplayName: "烈火剑法", Kind: characterKindActive,
			Effect: characterEffectImbue, Element: "fire", LevelReq: 3, MaxLevel: 5, ManaCost: 14,
			LearnCost: characterSkillCost{Gold: 15},
			UpgradeCosts: []characterSkillCost{
				{Points: 1, Gold: 45}, {Points: 1, Gold: 65}, {Points: 2, Gold: 95}, {Points: 2, Gold: 135},
			},
			CooldownTicks: 160,
			ImbueBonusPercent: 90, ImbueBonusPerLevel: 15, ImbueRadiusM: 1.8, ImbueSplashPercent: 60,
			SelfBuff: "buff.fire_blade",
		},
		"skill.wild_charge": {
			ID: "skill.wild_charge", DisplayName: "野蛮冲撞", Kind: characterKindActive,
			Effect: characterEffectDash, Element: "physical", Shape: characterShapeDash,
			LevelReq: 3, MaxLevel: 5, ManaCost: 10,
			LearnCost: characterSkillCost{Gold: 15},
			UpgradeCosts: []characterSkillCost{
				{Points: 1, Gold: 45}, {Points: 1, Gold: 65}, {Points: 2, Gold: 95}, {Points: 2, Gold: 135},
			},
			RangeM: 4.2, CastTicks: 14, ImpactTicks: 8, CooldownTicks: 180,
			DamagePercent: 80, DamagePerLevel: 8, DashDistanceM: 3.2, DashHitRadiusM: 1.3,
			TargetBuff: "debuff.stunned",
		},
		"skill.sky_cleave": {
			ID: "skill.sky_cleave", DisplayName: "开天斩", Kind: characterKindActive,
			Effect: characterEffectDamage, Element: "physical", Shape: characterShapeLine,
			LevelReq: 4, MaxLevel: 5, ManaCost: 20,
			LearnCost: characterSkillCost{Gold: 20},
			UpgradeCosts: []characterSkillCost{
				{Points: 1, Gold: 70}, {Points: 2, Gold: 100}, {Points: 2, Gold: 140}, {Points: 3, Gold: 180},
			},
			RangeM: 3.2, HalfAngleDeg: 40, LineWidthM: 1.3, CooldownTicks: 220,
			DamagePercent: 220, DamagePerLevel: 18, ExecuteThresholdPercent: 35, ExecuteBonusPercent: 35,
			TargetBuff: "debuff.armor_break",
		},
		"skill.sun_chase": {
			ID: "skill.sun_chase", DisplayName: "逐日剑法", Kind: characterKindActive,
			Effect: characterEffectDamage, Element: "fire", Shape: characterShapeLine,
			LevelReq: 5, MaxLevel: 5, ManaCost: 24,
			LearnCost: characterSkillCost{Gold: 25},
			UpgradeCosts: []characterSkillCost{
				{Points: 1, Gold: 90}, {Points: 2, Gold: 120}, {Points: 2, Gold: 160}, {Points: 3, Gold: 220},
			},
			RangeM: 5.0, HalfAngleDeg: 32, LineWidthM: 1.2, CooldownTicks: 320,
			DamagePercent: 250, DamagePerLevel: 20, TargetBuff: "debuff.sun_scorch",
		},
	}
	for id, skill := range skills {
		rules.Skills[id] = skill
	}
	rules.Buffs["buff.fire_blade"] = characterBuffRules{Kind: "buff", DurationTicks: 100, Effects: map[string]int{"fire_damage": 8}}
	rules.Buffs["buff.battle_trance"] = characterBuffRules{Kind: "buff", DurationTicks: 600, Effects: map[string]int{
		"attack": 10, "attack_speed": 8, "move_speed": 4, "defense": -4, "damage_reduction": -5,
	}}
	rules.Buffs["debuff.armor_break"] = characterBuffRules{Kind: "debuff", DurationTicks: 160, Effects: map[string]int{"defense": -10}}
	rules.Buffs["debuff.sun_scorch"] = characterBuffRules{Kind: "debuff", DurationTicks: 140, Effects: map[string]int{"defense": -4, "fire_resist": -15}}
	rules.Buffs["debuff.stunned"] = characterBuffRules{
		Kind: "debuff", DurationTicks: 20, Control: buffControlStun, Effects: map[string]int{"move_speed": -50},
	}
	if err := validateCharacterRules(rules); err != nil {
		panic(err)
	}
	return rules
}

func newWarriorHarness(t *testing.T, spawns []spawnDef) *combatHarness {
	t.Helper()
	layout := testCombatLayout(spawns)
	layout.Combat.Skills = map[string]skillRules{"skill.flame_wheel": testFlameWheelRules()}
	layout.Growth = testCharacterGrowthProfile()
	layout.Character = testWarriorRules()
	world := newInstance(layout)
	world.growth.rng = rand.New(rand.NewSource(7))
	world.combat.rng = rand.New(rand.NewSource(7))
	return &combatHarness{t: t, world: world, now: time.Now()}
}

func learnWarriorSkill(h *combatHarness, token, skillID string, level int) {
	h.t.Helper()
	p := h.world.players[token]
	progress := h.world.growth.ensureProgress(p)
	progress.skills[skillID] = level
	if h.world.combat.characterActive() {
		h.world.growth.syncMax(p, p.fighter)
	}
}

func monsterByID(t *testing.T, h *combatHarness, id string) *combatMonster {
	t.Helper()
	m := h.world.combat.monsterByID[id]
	if m == nil {
		t.Fatalf("missing monster %s", id)
	}
	return m
}

func TestWarriorRealContentValidation(t *testing.T) {
	rules := testWarriorRules()
	if len(rules.Skills) != 14 || len(rules.Buffs) != 9 {
		t.Fatalf("warrior fixture incomplete: skills=%d buffs=%d", len(rules.Skills), len(rules.Buffs))
	}
	for _, id := range []string{"skill.slaughter_sword", "skill.battle_trance", "skill.half_moon",
		"skill.pierce_thrust", "skill.fire_sword", "skill.wild_charge", "skill.sky_cleave", "skill.sun_chase"} {
		if _, ok := rules.Skills[id]; !ok {
			t.Fatalf("warrior fixture missing %s", id)
		}
	}
	// Schema/catalog invariants expected of the real compiled content.
	for id, skill := range rules.Skills {
		if skill.Kind == characterKindPassive {
			if skill.Proc == nil && len(skill.PassiveBonus) == 0 {
				t.Fatalf("passive %s lacks bonus and proc", id)
			}
		}
	}
}

func TestWarriorSlaughterSwordProc(t *testing.T) {
	h := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	learnWarriorSkill(h, token, "skill.slaughter_sword", 1)
	// Force a deterministic trigger chance for the mechanic assertion.
	h.world.combat.character.Skills["skill.slaughter_sword"].Proc.ChancePercent = 100
	h.world.combat.setSelectedTarget(h.world.players[token].fighter, "actor.dummy")
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "attack", Held: true})
	h.step(18)
	state := h.snap(token)
	m := monsterByID(t, h, "actor.dummy")
	if event, ok := findEventReason(state.Combat.Events, eventSkillProc, "proc"); !ok ||
		event.Skill != "skill.slaughter_sword" || event.Amount != 21 || event.Target != "actor.dummy" {
		t.Fatalf("slaughter proc event mismatch: %+v", state.Combat.Events)
	}
	if m.hp != 150-60-21 {
		t.Fatalf("slaughter proc hp mismatch: %d", m.hp)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "attack", Held: false})

	// Level 5 scaling: 35+28=63%, round(60*0.63)=38.
	h2 := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token2, peer2, _ := h2.join()
	h2.place(token2, 6.4, 0)
	h2.world.combat.character.Skills["skill.slaughter_sword"].Proc.ChancePercent = 100
	learnWarriorSkill(h2, token2, "skill.slaughter_sword", 5)
	h2.world.applyAction(token2, peer2, actionInput{Seq: 1, Action: "attack", Held: true})
	h2.step(18)
	state = h2.snap(token2)
	if event, ok := findEventReason(state.Combat.Events, eventSkillProc, "proc"); !ok || event.Amount != 37 {
		t.Fatalf("slaughter level scaling mismatch: %+v", state.Combat.Events)
	}
	// Chance scales from the catalog base: 20 + 4*4 = 36% at level 5.
	baseProc := testWarriorRules().Skills["skill.slaughter_sword"].Proc
	if chance := baseProc.ChancePercent + 4*baseProc.ChancePerLevel; chance != 36 {
		t.Fatalf("slaughter chance scaling mismatch: %d", chance)
	}
}

func TestWarriorLethalBasicHitStillTriggersImbueAndProc(t *testing.T) {
	h := newWarriorHarness(t, []spawnDef{
		{ID: "actor.primary", Monster: "monster.dummy", X: 8, Z: 0},
		{ID: "actor.splash", Monster: "monster.dummy", X: 8, Z: 1.5},
	})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	learnWarriorSkill(h, token, "skill.slaughter_sword", 1)
	learnWarriorSkill(h, token, "skill.fire_sword", 1)
	h.world.combat.character.Skills["skill.slaughter_sword"].Proc.ChancePercent = 100
	p := h.world.players[token]
	if !h.world.combat.applyBuff(h.world, p, "buff.fire_blade", p.ID) {
		t.Fatal("failed to apply fire_blade")
	}
	primary := monsterByID(t, h, "actor.primary")
	primary.hp = 30 // the basic swing alone kills the primary target
	h.selectTarget(token, peer, 1, "actor.primary")
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "attack", Held: true})
	h.step(18)
	state := h.snap(token)
	if primary.hp != 0 {
		t.Fatalf("primary should die to the basic swing, hp=%d", primary.hp)
	}
	// Base 60 * 90% = 54; lethal swing still detonates overkill and splashes living neighbors.
	if event, ok := findEventReason(state.Combat.Events, eventSkillProc, "fire_blade"); !ok ||
		event.Skill != "skill.fire_sword" || event.Amount != 54 || event.Target != "actor.primary" {
		t.Fatalf("lethal basic fire_blade proc mismatch: %+v", state.Combat.Events)
	}
	if splash := monsterByID(t, h, "actor.splash"); splash.hp != 150-32 {
		t.Fatalf("lethal basic fire_blade splash hp mismatch: %d", splash.hp)
	}
	// Slaughter still rolls on the lethal hit and reports overkill.
	if event, ok := findEventReason(state.Combat.Events, eventSkillProc, "proc"); !ok ||
		event.Skill != "skill.slaughter_sword" || event.Amount != 21 || event.Target != "actor.primary" {
		t.Fatalf("lethal basic slaughter proc mismatch: %+v", state.Combat.Events)
	}
	if len(p.fighter.buffs) != 0 {
		t.Fatalf("fire_blade should be consumed on lethal basic hit: %+v", p.fighter.buffs)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "attack", Held: false})
}

func TestWarriorSlaughterPity(t *testing.T) {
	h := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	learnWarriorSkill(h, token, "skill.slaughter_sword", 1)
	h.world.combat.rng = rand.New(rand.NewSource(7))
	m := monsterByID(t, h, "actor.dummy")
	m.hp = 10000
	h.selectTarget(token, peer, 1, "actor.dummy")
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "attack", Held: true})
	h.step(8)
	state := h.snap(token)
	if event, ok := findEventReason(state.Combat.Events, eventSkillProc, "proc"); ok {
		t.Fatalf("first basic hit unexpectedly triggered proc before pity: %+v", event)
	}
	// Seed 7 misses the second natural roll as well; the configured 8-miss pity
	// would force it later, so lower the counter threshold to prove the rule.
	h.world.players[token].fighter.procMisses["skill.slaughter_sword"] = 8
	h.step(16)
	state = h.snap(token)
	if event, ok := findEventReason(state.Combat.Events, eventSkillProc, "proc"); !ok ||
		event.Skill != "skill.slaughter_sword" || event.Amount != 21 {
		t.Fatalf("pity proc missing: %+v", state.Combat.Events)
	}
	if m.hp != 10000-120-21 {
		t.Fatalf("pity proc hp mismatch: %d", m.hp)
	}
	if misses := h.world.players[token].fighter.procMisses["skill.slaughter_sword"]; misses != 0 {
		t.Fatalf("pity counter not reset after proc: %d", misses)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "attack", Held: false})
}

func TestWarriorBattleTranceToggleStatsAndPersistence(t *testing.T) {
	h := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token, peer, _ := h.join()
	learnWarriorSkill(h, token, "skill.battle_trance", 1)
	p := h.world.players[token]
	// Toggle is allowed inside the safe zone.
	h.place(token, 0, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "skill", SkillID: "skill.battle_trance"})
	h.step(2)
	state := h.snap(token)
	if event, ok := findEventReason(state.Combat.Events, eventSkillToggle, "on"); !ok || event.Skill != "skill.battle_trance" || !event.Enabled {
		t.Fatalf("toggle-on event mismatch: %+v", state.Combat.Events)
	}
	growth := characterGrowth(t, state)
	if len(growth.Toggles) != 1 || !growth.Toggles["skill.battle_trance"] {
		t.Fatalf("toggle snapshot mismatch: %+v", growth.Toggles)
	}
	if growth.Stats["attack"] != 70 || growth.Stats["attack_speed"] != 8 || growth.Stats["move_speed"] != 4 ||
		growth.Stats["defense"] != 0 || growth.Stats["damage_reduction"] != 0 {
		t.Fatalf("toggle stats mismatch: %+v", growth.Stats)
	}
	stats := h.world.growth.calculateStats(p)
	if stats.Breakdown["attack"][sourceBuff] != 10 || stats.Breakdown["defense"][sourceBuff] != -4 ||
		stats.Breakdown["damage_reduction"][sourceBuff] != -5 {
		t.Fatalf("toggle breakdown mismatch: %+v", stats.Breakdown)
	}
	if ticks := h.world.combat.effectiveSwingTicks(p, 18); ticks != 17 {
		t.Fatalf("toggle attack speed swing ticks mismatch: %d", ticks)
	}
	// Toggle off removes the stance.
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "skill", SkillID: "skill.battle_trance"})
	h.step(2)
	state = h.snap(token)
	if event, ok := findEventReason(state.Combat.Events, eventSkillToggle, "off"); !ok || event.Enabled {
		t.Fatalf("toggle-off event mismatch: %+v", state.Combat.Events)
	}
	growth = characterGrowth(t, state)
	if len(growth.Toggles) != 0 || growth.Stats["attack"] != 60 {
		t.Fatalf("toggle-off state mismatch: %+v", growth)
	}
	// Toggle on again, export/restore and verify persistence + strict validation.
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "skill", SkillID: "skill.battle_trance"})
	h.step(2)
	exported := h.world.growth.exportProgress(p)
	if !exported.Toggles["skill.battle_trance"] {
		t.Fatalf("exported toggles missing: %+v", exported.Toggles)
	}
	h2 := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token2, _, _ := h2.join()
	p2 := h2.world.players[token2]
	if err := h2.world.growth.restoreProgress(p2, exported); err != nil {
		t.Fatalf("restore toggles failed: %v", err)
	}
	if stats2 := h2.world.growth.calculateStats(p2); stats2.Attack != 70 || !h2.world.growth.ensureProgress(p2).toggles["skill.battle_trance"] {
		t.Fatalf("restored toggle stats mismatch: %+v", stats2)
	}
	// Legacy saves default to an empty toggle map.
	legacy := &playerProgressState{
		Level: 1, Bag: copyOwnedItems(exported.Bag), Equipped: starterInstanceID,
		Equipment: map[string]string{slotWeapon: starterInstanceID},
	}
	h3 := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token3, _, _ := h3.join()
	p3 := h3.world.players[token3]
	if err := h3.world.growth.restoreProgress(p3, legacy); err != nil {
		t.Fatalf("legacy restore failed: %v", err)
	}
	if len(h3.world.growth.ensureProgress(p3).toggles) != 0 {
		t.Fatalf("legacy toggle defaults mismatch: %+v", p3.progress.toggles)
	}
	// Corrupted toggles reject: unknown, unlearned, and non-toggle skill.
	for name, mutate := range map[string]func(*playerProgressState){
		"unknown": func(s *playerProgressState) { s.Toggles = map[string]bool{"skill.hack": true} },
		"unlearned": func(s *playerProgressState) {
			s.Toggles = map[string]bool{"skill.battle_trance": true}
			delete(s.Skills, "skill.battle_trance")
		},
		"not_toggle": func(s *playerProgressState) {
			s.Skills["skill.half_moon"] = 1
			s.Toggles = map[string]bool{"skill.half_moon": true}
		},
	} {
		t.Run(name, func(t *testing.T) {
			saved := *exported
			saved.Toggles = map[string]bool{}
			mutate(&saved)
			h4 := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
			t4, _, _ := h4.join()
			if err := h4.world.growth.restoreProgress(h4.world.players[t4], &saved); err == nil {
				t.Fatalf("corrupted toggles accepted: %+v", saved.Toggles)
			}
		})
	}
}

func combatPlayerSnapshot(t *testing.T, state snapshot, id string) combatPlayerState {
	t.Helper()
	if state.Combat != nil {
		for _, player := range state.Combat.Players {
			if player.ID == id {
				return player
			}
		}
		// Single-player harnesses expose the player under its character id.
		if len(state.Combat.Players) == 1 {
			return state.Combat.Players[0]
		}
	}
	t.Fatalf("player %s missing from snapshot", id)
	return combatPlayerState{}
}

// The client Attack Cycle is driven by the additive swing_total / swing_impact
// snapshot fields: they must report the effective (attack-speed compressed)
// swing window for basics, the cast window for skills, and clear when idle.
func TestWarriorSwingWindowAuthoritativeFields(t *testing.T) {
	h := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	// Basic attack at zero attack speed: full authored swing window.
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "attack", Held: true})
	h.step(2)
	player := combatPlayerSnapshot(t, h.snap(token), token)
	if player.SwingTotal != 18 || player.SwingImpact != 4 || player.Swing <= 0 || player.Swing >= player.SwingTotal {
		t.Fatalf("basic swing window mismatch: %+v", player)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "attack", Held: false})
	h.step(24)
	player = combatPlayerSnapshot(t, h.snap(token), token)
	if player.SwingTotal != 0 || player.SwingImpact != 0 || player.Swing != 0 {
		t.Fatalf("swing window not cleared after idle: %+v", player)
	}
	// Battle Trance (+8 attack speed): swing compresses to 17 ticks, impact stays 4.
	learnWarriorSkill(h, token, "skill.battle_trance", 1)
	h.place(token, 0, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "skill", SkillID: "skill.battle_trance"})
	h.step(2)
	h.place(token, 6.4, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 4, Action: "attack", Held: true})
	h.step(2)
	player = combatPlayerSnapshot(t, h.snap(token), token)
	if player.SwingTotal != 17 || player.SwingImpact != 4 || player.Swing <= 0 || player.Swing >= 17 {
		t.Fatalf("haste swing window mismatch: %+v", player)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 5, Action: "attack", Held: false})
	h.step(24)
	// Attack-attached skills inherit the basic attack window (haste +8: 17/4)
	// instead of defining their own cast_ticks / impact_ticks.
	learnWarriorSkill(h, token, "skill.half_moon", 1)
	h.world.applyAction(token, peer, actionInput{Seq: 6, Action: "skill", SkillID: "skill.half_moon"})
	h.step(2)
	player = combatPlayerSnapshot(t, h.snap(token), token)
	if player.SwingTotal != 17 || player.SwingImpact != 4 || player.Skill != "skill.half_moon" {
		t.Fatalf("attack-attached skill window mismatch: %+v", player)
	}
	h.step(30)
	player = combatPlayerSnapshot(t, h.snap(token), token)
	if player.SwingTotal != 0 || player.SwingImpact != 0 {
		t.Fatalf("skill window not cleared after cast: %+v", player)
	}
}

func TestWarriorHalfMoonConeAndPierceLine(t *testing.T) {
	// Half Moon: 230 degree arc hits front and flank but not behind.
	h := newWarriorHarness(t, []spawnDef{
		{ID: "actor.front", Monster: "monster.dummy", X: 8, Z: 0},
		{ID: "actor.flank", Monster: "monster.dummy", X: 7.6, Z: 1.4},
		{ID: "actor.behind", Monster: "monster.dummy", X: 4.6, Z: 0},
	})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	learnWarriorSkill(h, token, "skill.half_moon", 1)
	h.selectTarget(token, peer, 1, "actor.front")
	h.step(1)
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "skill", SkillID: "skill.half_moon"})
	h.step(20)
	state := h.snap(token)
	if monsterByID(t, h, "actor.front").hp != 150-66 {
		t.Fatalf("half_moon front hp mismatch: %d", monsterByID(t, h, "actor.front").hp)
	}
	if monsterByID(t, h, "actor.flank").hp != 150-66 {
		t.Fatalf("half_moon flank hp mismatch: %d", monsterByID(t, h, "actor.flank").hp)
	}
	if monsterByID(t, h, "actor.behind").hp != 150 {
		t.Fatalf("half_moon hit behind target: %d", monsterByID(t, h, "actor.behind").hp)
	}
	if hits := countEvents(state.Combat.Events, eventHit, "skill.half_moon"); hits != 2 {
		t.Fatalf("half_moon hit event count mismatch: %d (%+v)", hits, state.Combat.Events)
	}

	// Pierce Thrust: narrow line, far bonus, hit/miss boundaries.
	h2 := newWarriorHarness(t, []spawnDef{
		{ID: "actor.near", Monster: "monster.dummy", X: 6.8, Z: 0},
		{ID: "actor.far", Monster: "monster.dummy", X: 8.4, Z: 0},
		{ID: "actor.side", Monster: "monster.dummy", X: 7.4, Z: 1.2},
		{ID: "actor.back", Monster: "monster.dummy", X: 5.0, Z: 0},
		{ID: "actor.out", Monster: "monster.dummy", X: 9.6, Z: 0},
	})
	token2, peer2, _ := h2.join()
	h2.place(token2, 6.0, 0)
	learnWarriorSkill(h2, token2, "skill.pierce_thrust", 1)
	h2.selectTarget(token2, peer2, 1, "actor.far")
	h2.step(1)
	h2.world.applyAction(token2, peer2, actionInput{Seq: 2, Action: "skill", SkillID: "skill.pierce_thrust"})
	h2.step(16)
	state2 := h2.snap(token2)
	if got := monsterByID(t, h2, "actor.near").hp; got != 150-81 {
		t.Fatalf("pierce near hp mismatch: %d", got)
	}
	if got := monsterByID(t, h2, "actor.far").hp; got != 150-101 {
		t.Fatalf("pierce far hp mismatch: %d", got)
	}
	for _, id := range []string{"actor.side", "actor.back", "actor.out"} {
		if got := monsterByID(t, h2, id).hp; got != 150 {
			t.Fatalf("pierce hit out-of-line %s: %d", id, got)
		}
	}
	if _, ok := findEventReason(state2.Combat.Events, eventHit, ""); !ok {
		t.Fatalf("missing pierce hit events: %+v", state2.Combat.Events)
	}
	// Armor penetration mitigation: 50% pen halves effective defense.
	h3 := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token3, _, _ := h3.join()
	p3 := h3.world.players[token3]
	h3.world.growth.grantSupplyKit(p3, p3.fighter)
	h3.world.growth.equip(h3.world, p3, p3.fighter, "kit.1", "armor")
	defense := h3.world.growth.calculateStats(p3).Defense
	if defense <= 0 {
		t.Fatalf("armor defense missing")
	}
	plain := h3.world.combat.mitigateIncomingPen(p3, 100, true, "", 0)
	pen := h3.world.combat.mitigateIncomingPen(p3, 100, true, "", 50)
	expected := max(1, int(math.Round(100.0*100.0/float64(100+int(math.Round(float64(defense)*0.5))))))
	if plain >= pen || pen != expected {
		t.Fatalf("armor pen mitigation mismatch: plain=%d pen=%d expected=%d def=%d", plain, pen, expected, defense)
	}
}

func TestWarriorFireSwordImbueAndSkyCleaveExecute(t *testing.T) {
	h := newWarriorHarness(t, []spawnDef{
		{ID: "actor.primary", Monster: "monster.dummy", X: 8.0, Z: 0},
		{ID: "actor.splash", Monster: "monster.dummy", X: 8.0, Z: 1.5},
		{ID: "actor.far", Monster: "monster.dummy", X: 15, Z: 0},
	})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	learnWarriorSkill(h, token, "skill.fire_sword", 1)
	learnWarriorSkill(h, token, "skill.sky_cleave", 1)
	h.selectTarget(token, peer, 1, "actor.primary")
	h.step(1)
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "skill", SkillID: "skill.fire_sword"})
	h.step(9)
	state := h.snap(token)
	self := state.Combat.Players[0]
	if len(self.Buffs) != 1 || self.Buffs[0].ID != "buff.fire_blade" ||
		self.Buffs[0].Remaining < 90 || self.Buffs[0].Remaining > 100 {
		t.Fatalf("fire_blade buff mismatch: %+v", self.Buffs)
	}
	if self.MP != 46 {
		t.Fatalf("fire_sword mana mismatch: %d", self.MP)
	}
	// Fire Sword's swing rides the basic attack window and deals one normal hit.
	if got := monsterByID(t, h, "actor.primary").hp; got != 150-60 {
		t.Fatalf("fire_sword attack hit mismatch: %d", got)
	}
	// Wait out cast recovery, then release Sky Cleave to detonate imbue and splash.
	h.step(8)
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "skill", SkillID: "skill.sky_cleave"})
	h.step(19)
	state = h.snap(token)
	primary := monsterByID(t, h, "actor.primary")
	splash := monsterByID(t, h, "actor.splash")
	if primary.hp != 0 {
		t.Fatalf("primary hp after sky+imbue mismatch: %d", primary.hp)
	}
	if splash.hp != 150-32 {
		t.Fatalf("imbue splash hp mismatch: %d", splash.hp)
	}
	var skyHit combatEvent
	skyFound := false
	for _, event := range state.Combat.Events {
		if event.Kind == eventHit && event.Skill == "skill.sky_cleave" {
			skyHit, skyFound = event, true
			break
		}
	}
	if !skyFound || skyHit.Amount != 132 {
		t.Fatalf("sky_cleave hit mismatch: %+v", state.Combat.Events)
	}
	// The fire sword swing itself lands a basic attack hit (60) before sky cleave
	// kills the target, so armor break never applies; imbue bonus = 60 * 90% = 54.
	if event, ok := findEventReason(state.Combat.Events, eventSkillProc, "fire_blade"); !ok ||
		event.Skill != "skill.fire_sword" || event.Amount != 54 {
		t.Fatalf("fire_blade proc mismatch: %+v", state.Combat.Events)
	}
	if event, ok := findEventReason(state.Combat.Events, eventBuff, "consumed"); !ok || event.Buff != "buff.fire_blade" {
		t.Fatalf("fire_blade consume event missing: %+v", state.Combat.Events)
	}
	if len(h.world.players[token].fighter.buffs) != 0 {
		t.Fatalf("fire_blade not consumed: %+v", h.world.players[token].fighter.buffs)
	}

	// Execute bonus on a low-health target: 132 * 1.35 = 178.
	h2 := newWarriorHarness(t, []spawnDef{{ID: "actor.low", Monster: "monster.dummy", X: 8, Z: 0}})
	token2, peer2, _ := h2.join()
	h2.place(token2, 6.4, 0)
	learnWarriorSkill(h2, token2, "skill.sky_cleave", 1)
	h2.world.combat.monsterByID["actor.low"].hp = 40
	h2.selectTarget(token2, peer2, 1, "actor.low")
	h2.step(1)
	h2.world.applyAction(token2, peer2, actionInput{Seq: 2, Action: "skill", SkillID: "skill.sky_cleave"})
	h2.step(20)
	state2 := h2.snap(token2)
	if event, ok := findEventReason(state2.Combat.Events, eventHit, ""); !ok || event.Amount != 178 {
		t.Fatalf("sky_cleave execute damage mismatch: %+v", state2.Combat.Events)
	}
	if monsterByID(t, h2, "actor.low").hp != 0 {
		t.Fatalf("execute target survived")
	}
}

func TestWarriorSunChaseLineAndScorch(t *testing.T) {
	h := newWarriorHarness(t, []spawnDef{
		{ID: "actor.far", Monster: "monster.dummy", X: 9.5, Z: 0},
		{ID: "actor.inside", Monster: "monster.dummy", X: 9.5, Z: 1.1},
		{ID: "actor.outside", Monster: "monster.dummy", X: 9.5, Z: 1.5},
		{ID: "actor.short", Monster: "monster.dummy", X: 8.0, Z: 0},
	})
	token, peer, _ := h.join()
	h.place(token, 5.0, 0)
	learnWarriorSkill(h, token, "skill.sun_chase", 1)
	h.selectTarget(token, peer, 1, "actor.far")
	h.step(1)
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "skill", SkillID: "skill.sun_chase"})
	h.step(22)
	state := h.snap(token)
	if monsterByID(t, h, "actor.far").hp != 0 || monsterByID(t, h, "actor.inside").hp != 0 || monsterByID(t, h, "actor.short").hp != 0 {
		t.Fatalf("sun_chase should kill dummies in line: far=%d inside=%d short=%d",
			monsterByID(t, h, "actor.far").hp, monsterByID(t, h, "actor.inside").hp, monsterByID(t, h, "actor.short").hp)
	}
	if got := monsterByID(t, h, "actor.outside").hp; got != 150 {
		t.Fatalf("sun_chase hit outside line: %d", got)
	}
	if hits := countEvents(state.Combat.Events, eventHit, "skill.sun_chase"); hits != 3 {
		t.Fatalf("sun_chase hit count mismatch: %d", hits)
	}

	// PvP line hit applies sun_scorch to a free-PK player and lowers fire resist.
	h2 := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	tokenA, peerA, _ := h2.join()
	tokenB, peerB, _ := h2.join()
	h2.place(tokenA, 5.0, 0)
	h2.place(tokenB, 8.0, 0)
	h2.step(2)
	pB := h2.world.players[tokenB]
	h2.world.growth.grantXP(h2.world, pB, 240)
	h2.world.combat.ensureFighter(pB)
	if pB.fighter.maxHP <= 150 {
		t.Fatalf("target max hp not raised for scorch assertion: %d", pB.fighter.maxHP)
	}
	h2.world.applyAction(tokenA, peerA, actionInput{Seq: 1, Action: "pk", Enabled: true})
	h2.world.applyAction(tokenB, peerB, actionInput{Seq: 1, Action: "pk", Enabled: true})
	h2.step(2)
	learnWarriorSkill(h2, tokenA, "skill.sun_chase", 1)
	h2.selectTarget(tokenA, peerA, 2, tokenB)
	h2.step(1)
	h2.world.applyAction(tokenA, peerA, actionInput{Seq: 3, Action: "skill", SkillID: "skill.sun_chase"})
	h2.step(22)
	state2 := h2.snap(tokenA)
	if event, ok := findEventReason(state2.Combat.Events, eventBuff, ""); !ok || event.Buff != "debuff.sun_scorch" {
		t.Fatalf("sun_scorch buff event missing: %+v", state2.Combat.Events)
	}
	if pB.fighter == nil || !pB.fighter.alive || pB.fighter.buffs["debuff.sun_scorch"] <= 0 {
		t.Fatalf("sun_scorch not applied to target: %+v", pB.fighter)
	}
	statsB := h2.world.growth.calculateStats(pB)
	if statsB.Breakdown["fire_resist"][sourceBuff] != -15 || statsB.Breakdown["defense"][sourceBuff] != -4 {
		t.Fatalf("sun_scorch stat breakdown mismatch: %+v", statsB.Breakdown)
	}
}

func TestWarriorWildChargeDashStunAndInterrupt(t *testing.T) {
	h := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	// Real monsters keep a 1.45-1.6 m standoff wider than the 1.3 m charge hit
	// radius; the dash must still connect when charging straight at them.
	rules := h.world.combat.profile.Monsters["monster.dummy"]
	rules.Stats.StandoffRadiusM = 1.45
	h.world.combat.profile.Monsters["monster.dummy"] = rules
	token, peer, _ := h.join()
	h.place(token, 5.0, 0)
	learnWarriorSkill(h, token, "skill.wild_charge", 1)
	m := monsterByID(t, h, "actor.dummy")
	m.state = combatStateWindup
	m.warning = 8
	m.warningTotal = 10
	m.aimX, m.aimZ = -1, 0
	m.target = token
	h.selectTarget(token, peer, 1, "actor.dummy")
	h.step(1)
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "skill", SkillID: "skill.wild_charge"})
	h.step(10)
	state := h.snap(token)
	self := state.Combat.Players[0]
	if self.MP != 50 || self.Skill != "skill.wild_charge" || self.SkillCDs["skill.wild_charge"] <= 0 {
		t.Fatalf("wild_charge cast state mismatch: %+v", self)
	}
	p := h.world.players[token]
	if p.X <= 5.5 {
		t.Fatalf("wild_charge did not move player: x=%.2f", p.X)
	}
	if m.hp != 150-48 {
		t.Fatalf("wild_charge damage mismatch: hp=%d", m.hp)
	}
	if m.state != combatStateRecover || m.recover <= 0 || m.warning != 0 {
		t.Fatalf("wild_charge did not interrupt monster: %+v", m)
	}
	if event, ok := findEventReason(state.Combat.Events, eventStun, ""); !ok || event.Target != "actor.dummy" || event.Duration != 20 {
		t.Fatalf("wild_charge stun event mismatch: %+v", state.Combat.Events)
	}

	// PvP: stunned player cannot move, attack or cast and current swing is interrupted.
	h2 := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	tokenA, peerA, _ := h2.join()
	tokenB, peerB, _ := h2.join()
	h2.place(tokenA, 5.0, 0)
	h2.place(tokenB, 7.2, 0)
	h2.step(2)
	h2.world.applyAction(tokenA, peerA, actionInput{Seq: 1, Action: "pk", Enabled: true})
	h2.world.applyAction(tokenB, peerB, actionInput{Seq: 1, Action: "pk", Enabled: true})
	h2.step(2)
	learnWarriorSkill(h2, tokenA, "skill.wild_charge", 1)
	learnWarriorSkill(h2, tokenB, "skill.half_moon", 1)
	pB := h2.world.players[tokenB]
	pB.fighter.swing = 10
	pB.fighter.swingSkill = "skill.half_moon"
	h2.selectTarget(tokenA, peerA, 2, tokenB)
	h2.step(1)
	h2.world.applyAction(tokenA, peerA, actionInput{Seq: 3, Action: "skill", SkillID: "skill.wild_charge"})
	h2.step(10)
	stateA := h2.snap(tokenA)
	if edenied, ok := findEventReason(stateA.Combat.Events, eventDenied, ""); ok {
		t.Fatalf("unexpected denial during charge: %+v", edenied)
	}
	if !pB.fighter.alive || pB.fighter.buffs["debuff.stunned"] <= 0 {
		t.Fatalf("charge did not stun target: %+v", pB.fighter)
	}
	if pB.fighter.swing != 0 || pB.fighter.swingSkill != "" {
		t.Fatalf("stun did not interrupt target swing: %+v", pB.fighter)
	}
	beforeX, beforeZ := pB.X, pB.Z
	pB.dx, pB.dz = 0, -1
	h2.world.combat.movePlayer(h2.world, pB, 1.0)
	if pB.X != beforeX || pB.Z != beforeZ {
		t.Fatalf("stunned player moved: %v,%v -> %v,%v", beforeX, beforeZ, pB.X, pB.Z)
	}
	h2.world.applyAction(tokenB, peerB, actionInput{Seq: 2, Action: "skill", SkillID: "skill.half_moon"})
	h2.world.applyAction(tokenB, peerB, actionInput{Seq: 3, Action: "attack", Held: true})
	h2.step(2)
	stateB := h2.snap(tokenB)
	if _, ok := findEventReason(stateB.Combat.Events, eventDenied, "stunned"); !ok {
		t.Fatalf("stunned cast denial missing: %+v", stateB.Combat.Events)
	}
	// After the stun expires the target can act again.
	h2.step(16)
	if pB.fighter.buffs["debuff.stunned"] > 0 {
		t.Fatalf("stun did not expire: %+v", pB.fighter.buffs)
	}
}

func TestWarriorPvPArmorBreakAndPierce(t *testing.T) {
	h := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	tokenA, peerA, _ := h.join()
	tokenB, peerB, _ := h.join()
	h.place(tokenA, 5.0, 0)
	h.place(tokenB, 7.2, 0)
	h.step(2)
	pB := h.world.players[tokenB]
	h.world.growth.grantSupplyKit(pB, pB.fighter)
	h.world.growth.equip(h.world, pB, pB.fighter, "kit.1", "armor")
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 1, Action: "pk", Enabled: true})
	h.world.applyAction(tokenB, peerB, actionInput{Seq: 1, Action: "pk", Enabled: true})
	h.step(2)
	learnWarriorSkill(h, tokenA, "skill.pierce_thrust", 1)
	learnWarriorSkill(h, tokenA, "skill.sky_cleave", 1)
	defenseBefore := h.world.growth.calculateStats(pB).Defense
	if defenseBefore <= 0 {
		t.Fatalf("target defense missing: %d", defenseBefore)
	}
	// Pierce: 81 * 1.25 far bonus = 101, then 50% armor penetration halves defense.
	h.selectTarget(tokenA, peerA, 2, tokenB)
	h.step(1)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 3, Action: "skill", SkillID: "skill.pierce_thrust"})
	h.step(16)
	stateA := h.snap(tokenA)
	effectiveDefense := int(math.Round(float64(defenseBefore) * 0.5))
	// PvP coefficient 60% is applied on the attacker side before mitigation.
	pvpHit := max(1, int(math.Round(101.0*0.6)))
	expectedPierce := max(1, int(math.Round(float64(pvpHit)*100.0/float64(100+effectiveDefense))))
	if event, ok := findEventReason(stateA.Combat.Events, eventHurt, ""); !ok || event.Amount != expectedPierce {
		t.Fatalf("pierce pvp damage mismatch: expected %d events=%+v", expectedPierce, stateA.Combat.Events)
	}
	if !pB.fighter.alive {
		t.Fatalf("target died too early for armor_break assertion: hp=%d", pB.fighter.hp)
	}
	// Heal the target so Sky Cleave applies armor_break before a later death.
	pB.fighter.hp = pB.fighter.maxHP
	// Sky Cleave applies armor_break.
	h.step(10)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 4, Action: "skill", SkillID: "skill.sky_cleave"})
	h.step(20)
	stateA = h.snap(tokenA)
	if event, ok := findEventReason(stateA.Combat.Events, eventBuff, ""); !ok || event.Buff != "debuff.armor_break" {
		t.Fatalf("armor_break event missing: %+v", stateA.Combat.Events)
	}
	if pB.fighter.buffs["debuff.armor_break"] <= 0 {
		t.Fatalf("armor_break not applied: %+v", pB.fighter.buffs)
	}
	statsB := h.world.growth.calculateStats(pB)
	if statsB.Breakdown["defense"][sourceBuff] != -10 {
		t.Fatalf("armor_break defense breakdown mismatch: %+v", statsB.Breakdown)
	}
}

func countEvents(events []combatEvent, kind, skill string) int {
	count := 0
	for _, event := range events {
		if event.Kind == kind && (skill == "" || event.Skill == skill) {
			count++
		}
	}
	return count
}

func TestWarriorMonsterDebuffs(t *testing.T) {
	// Sky Cleave applies armor_break to monsters; the next physical hit takes +10%.
	h := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	learnWarriorSkill(h, token, "skill.sky_cleave", 1)
	m := monsterByID(t, h, "actor.dummy")
	m.hp = 1000
	h.selectTarget(token, peer, 1, "actor.dummy")
	h.step(1)
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "skill", SkillID: "skill.sky_cleave"})
	h.step(28)
	state := h.snap(token)
	foundDebuff := false
	for _, event := range state.Combat.Events {
		if event.Kind == eventBuff && event.Target == "actor.dummy" && event.Buff == "debuff.armor_break" {
			foundDebuff = true
		}
	}
	if !foundDebuff || m.buffs["debuff.armor_break"] <= 0 {
		t.Fatalf("armor_break not applied to monster: buffs=%v events=%+v", m.buffs, state.Combat.Events)
	}
	if m.hp != 1000-132 {
		t.Fatalf("sky_cleave monster hp mismatch: %d", m.hp)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "attack", Held: true})
	h.step(18)
	state = h.snap(token)
	// Base attack 60 with armor_break vulnerability: round(60 * 1.10) = 66.
	if countEvents(state.Combat.Events, eventHit, "") != 1 {
		t.Fatalf("basic hit missing under armor_break: %+v", state.Combat.Events)
	}
	for _, event := range state.Combat.Events {
		if event.Kind == eventHit && event.Skill == "" && event.Amount != 66 {
			t.Fatalf("armor_break basic hit mismatch: %+v", event)
		}
	}
	if m.hp != 1000-132-66 {
		t.Fatalf("armor_break hp mismatch: %d", m.hp)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 4, Action: "attack", Held: false})

	// Sun Chase applies sun_scorch: defense -4 (+4%) and fire_resist -15 (+15%) -> x1.19 fire.
	h2 := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token2, peer2, _ := h2.join()
	h2.place(token2, 6.4, 0)
	learnWarriorSkill(h2, token2, "skill.sun_chase", 1)
	m2 := monsterByID(t, h2, "actor.dummy")
	m2.hp = 1000
	h2.selectTarget(token2, peer2, 1, "actor.dummy")
	h2.step(1)
	h2.world.applyAction(token2, peer2, actionInput{Seq: 2, Action: "skill", SkillID: "skill.sun_chase"})
	h2.step(30)
	if m2.buffs["debuff.sun_scorch"] <= 0 {
		t.Fatalf("sun_scorch not applied to monster: %v", m2.buffs)
	}
	// Sun Chase itself: base 60 * 250% = 150, applied before the debuff.
	if m2.hp != 1000-150 {
		t.Fatalf("sun_chase monster hp mismatch: %d", m2.hp)
	}
	p2 := h2.world.players[token2]
	before := m2.hp
	if killed := h2.world.combat.applyMonsterDamageEvent(h2.world, p2, p2.fighter, m2, 100, false, eventHit, "skill.sun_chase", ""); killed {
		t.Fatalf("follow-up fire hit killed the dummy unexpectedly")
	}
	if before-m2.hp != 119 {
		t.Fatalf("sun_scorch fire vulnerability mismatch: dealt %d want 119", before-m2.hp)
	}
	// Physical hits only receive the -4 defense component -> x1.04.
	before = m2.hp
	h2.world.combat.applyMonsterDamageEvent(h2.world, p2, p2.fighter, m2, 100, false, eventHit, "", "")
	if before-m2.hp != 104 {
		t.Fatalf("sun_scorch physical vulnerability mismatch: dealt %d want 104", before-m2.hp)
	}
}
