package main

import (
	"encoding/json"
	"math"
	"math/rand"
	"os"
	"testing"
	"time"
)

func testCharacterRules() *characterRules {
	rules := &characterRules{
		ID: "character.test",
		Rules: characterRuleValues{
			BaseMana: 60, ManaPerLevel: 10, BaseManaRegen: 2,
			SkillPointsInitial: 1, SkillPointsPerLevel: 1, TalentPointsPerLevel: 1,
			TalentResetGold: 80, PKKillValue: 10, PKDecayTicks: 40, ArtifactCooldown: 60,
			QuickbarSlots: 4, StartingSkill: "skill.flame_wheel", StartingTitle: "title.night_watch",
			PvPDamageCoefficient: 60, BasicAttackBreak: 4, BreakVulnerabilityPct: 20,
			MonsterPoiseNormal: 40, MonsterPoiseBoss: 180, MonsterStaggerTicks: 50, BossStaggerTicks: 40,
			PlayerPoiseMax: 100, PlayerStaggerTicks: 20, PlayerBreakImmunity: 160,
			BreakDecayDelayTicks: 60, BreakDecayStepTicks: 20, BreakDecayAmount: 10,
			BaseMoonlightMax: 100, MoonlightGainAttack: 3, MoonlightGainSkill: 5, MoonlightGainBreak: 20,
			MoonlightGainKill: 10, MoonlightGainDodge: 10, MoonlightCostMin: 50, MoonlightBurstPercent: 200,
			MoonlightBurstRadiusM: 2.2, MoonlightDecayDelay: 160, MoonlightDecayStep: 20, MoonlightDecayAmount: 5,
			Caps: map[string]int{
				"crit_rate": 100, "crit_damage": 400, "attack_speed": 100, "damage_bonus": 100, "break_power": 100,
				"damage_reduction": 75, "poise": 60, "life_steal": 50, "move_speed": 50, "mana_regen": 30,
				"cooldown_reduction": 60, "xp_bonus": 100,
				"fire_damage": 100, "frost_damage": 100, "shadow_damage": 100,
				"fire_resist": 75, "frost_resist": 75, "shadow_resist": 75,
				"moonlight_max": 200, "moonlight_gain": 100, "moonlight_power": 100,
			},
		},
		Skills: map[string]characterSkillRules{
			"skill.flame_wheel": {
				ID: "skill.flame_wheel", DisplayName: "焰轮斩", Kind: characterKindActive,
				Effect: characterEffectDamage, Element: "fire", LevelReq: 1, MaxLevel: 5, ManaCost: 12,
				LearnCost: characterSkillCost{Points: 1, Gold: 20},
				UpgradeCosts: []characterSkillCost{
					{Points: 1, Gold: 30}, {Points: 1, Gold: 50}, {Points: 2, Gold: 80}, {Points: 2, Gold: 120},
				},
				RangeM: 2.4, HalfAngleDeg: 75, CooldownTicks: 100,
				DamagePercent: 150, DamagePerLevel: 15, SelfBuff: "buff.ember_afterglow", BreakValue: 8,
			},
			"skill.moon_cleave": {
				ID: "skill.moon_cleave", DisplayName: "月弧斩", Kind: characterKindActive,
				Effect: characterEffectDamage, Element: "shadow", LevelReq: 2, MaxLevel: 5, ManaCost: 8,
				LearnCost: characterSkillCost{Points: 1, Gold: 30},
				UpgradeCosts: []characterSkillCost{
					{Points: 1, Gold: 30}, {Points: 1, Gold: 50}, {Points: 2, Gold: 80}, {Points: 2, Gold: 120},
				},
				RangeM: 2.0, HalfAngleDeg: 65, CooldownTicks: 60,
				DamagePercent: 115, DamagePerLevel: 12, BreakValue: 8,
			},
			"skill.iron_vow": {
				ID: "skill.iron_vow", DisplayName: "守夜壁垒", Kind: characterKindActive,
				Effect: characterEffectBuff, Element: "physical", LevelReq: 1, MaxLevel: 1, ManaCost: 15,
				LearnCost: characterSkillCost{Points: 1, Gold: 30},
				RangeM: 2.0, HalfAngleDeg: 60, CastTicks: 10, ImpactTicks: 4, CooldownTicks: 300,
				SelfBuff: "buff.iron_vow",
			},
			"skill.ember_heart": {
				ID: "skill.ember_heart", DisplayName: "余烬之心", Kind: characterKindPassive,
				Element: "physical", LevelReq: 1, MaxLevel: 5, ManaCost: 0,
				LearnCost: characterSkillCost{Points: 1, Gold: 20},
				UpgradeCosts: []characterSkillCost{
					{Points: 1, Gold: 30}, {Points: 1, Gold: 50}, {Points: 2, Gold: 80}, {Points: 2, Gold: 120},
				},
				PassiveBonus: map[string]int{"max_hp": 14, "damage_reduction": 1},
			},
			"skill.test_precision": {
				ID: "skill.test_precision", DisplayName: "测试精准", Kind: characterKindPassive,
				Element: "physical", LevelReq: 1, MaxLevel: 1, ManaCost: 0,
				PassiveBonus: map[string]int{
					"crit_rate": 100, "crit_damage": 50, "damage_bonus": 20,
					"fire_damage": 10, "life_steal": 10,
				},
			},
			"skill.night_instinct": {
				ID: "skill.night_instinct", DisplayName: "夜行本能", Kind: characterKindPassive,
				Element: "physical", LevelReq: 1, MaxLevel: 5, ManaCost: 0,
				LearnCost: characterSkillCost{Points: 1, Gold: 20},
				UpgradeCosts: []characterSkillCost{
					{Points: 1, Gold: 30}, {Points: 1, Gold: 50}, {Points: 2, Gold: 80}, {Points: 2, Gold: 120},
				},
				PassiveBonus: map[string]int{"crit_rate": 2, "attack_speed": 1},
			},
		},
		Buffs: map[string]characterBuffRules{
			"buff.ember_afterglow": {Kind: "buff", DurationTicks: 120, Effects: map[string]int{"attack": 6, "fire_damage": 10}},
			"buff.iron_vow":        {Kind: "buff", DurationTicks: 200, Effects: map[string]int{"defense": 12, "damage_reduction": 10}},
			"buff.moon_blessing":   {Kind: "buff", DurationTicks: 600, Effects: map[string]int{"mana_regen": 3, "damage_reduction": 5}},
			"debuff.frostbite":     {Kind: "debuff", DurationTicks: 100, Effects: map[string]int{"defense": -6, "move_speed": -10}},
			"debuff.stunned":       {Kind: "debuff", DurationTicks: 20, Control: buffControlStun, Effects: map[string]int{"move_speed": -50}},
		},
		Titles: map[string]characterTitleRules{
			"title.night_watch":      {DisplayName: "守夜人", Condition: characterTitleCondition{Kind: "always"}},
			"title.ash_road_walker":  {DisplayName: "余烬行者", Condition: characterTitleCondition{Kind: "level", Level: 3}},
			"title.ember_vanguard":   {DisplayName: "灰烬先锋", Condition: characterTitleCondition{Kind: "quest", Quest: "quest.test"}},
			"title.moon_warden":      {DisplayName: "月卫", Condition: characterTitleCondition{Kind: "level", Level: 10}},
		},
		Talents: characterTalentTree{
			Branches: []string{"branch.offense", "branch.defense", "branch.utility"},
			Nodes: map[string]characterTalentNode{
				"talent.keen_edge": {
					Branch: "branch.offense", DisplayName: "锋刃", Tier: 1, LevelReq: 1, MaxRank: 3,
					Bonuses: map[string]int{"attack": 4},
				},
				"talent.flame_mastery": {
					Branch: "branch.offense", DisplayName: "炽焰精通", Tier: 2, LevelReq: 2, MaxRank: 3,
					Requires: []string{"talent.keen_edge"}, Bonuses: map[string]int{"fire_damage": 4, "damage_bonus": 1},
				},
				"talent.duelist": {
					Branch: "branch.offense", DisplayName: "决斗本能", Tier: 3, LevelReq: 3, MaxRank: 2,
					Requires: []string{"talent.flame_mastery"}, Bonuses: map[string]int{"crit_damage": 5, "crit_rate": 2},
				},
				"talent.iron_wall": {
					Branch: "branch.defense", DisplayName: "铁壁", Tier: 1, LevelReq: 1, MaxRank: 3,
					Bonuses: map[string]int{"defense": 3},
				},
				"talent.ember_aegis": {
					Branch: "branch.defense", DisplayName: "余烬护体", Tier: 2, LevelReq: 2, MaxRank: 3,
					Requires: []string{"talent.iron_wall"}, Bonuses: map[string]int{"damage_reduction": 4},
				},
				"talent.moon_bulwark": {
					Branch: "branch.defense", DisplayName: "月盾", Tier: 3, LevelReq: 3, MaxRank: 2,
					Requires: []string{"talent.ember_aegis"}, Bonuses: map[string]int{"poise": 8, "max_hp": 15},
				},
				"talent.swift_step": {
					Branch: "branch.utility", DisplayName: "疾行", Tier: 1, LevelReq: 1, MaxRank: 3,
					Bonuses: map[string]int{"move_speed": 4, "attack_speed": 2},
				},
				"talent.focus": {
					Branch: "branch.utility", DisplayName: "专注", Tier: 2, LevelReq: 2, MaxRank: 3,
					Requires: []string{"talent.swift_step"}, Bonuses: map[string]int{"cooldown_reduction": 4, "mana_regen": 1},
				},
				"talent.siphon": {
					Branch: "branch.utility", DisplayName: "汲取", Tier: 3, LevelReq: 3, MaxRank: 2,
					Requires: []string{"talent.focus"}, Bonuses: map[string]int{"life_steal": 2, "xp_bonus": 3},
				},
			},
		},
		Guilds: map[string]characterGuildRules{
			"guild.nightwatch": {DisplayName: "守夜盟约", Bonuses: map[string]int{"damage_reduction": 5, "frost_resist": 10, "shadow_resist": 10}},
			"guild.emberforge": {DisplayName: "余烬商会", Bonuses: map[string]int{"damage_bonus": 5, "fire_damage": 5, "fire_resist": 10}},
		},
		Artifacts: map[string]characterArtifactRules{
			"artifact.moon_heart": {DisplayName: "月相之心", Effect: "lethal_guard", UnlockLevel: 2, CooldownTicks: 60},
		},
	}
	if err := validateCharacterRules(rules); err != nil {
		panic(err)
	}
	return rules
}

func testCharacterGrowthProfile() *growthProfile {
	profile := equipmentGrowthProfile()
	profile.Currencies = []currencyRules{{ID: "gold", DisplayName: "金币", Icon: "coin"}}
	profile.Player.SupplyKit = append(profile.Player.SupplyKit, "item.test_robe")
	profile.Items["item.test_robe"] = itemRules{
		ID: "item.test_robe", DisplayName: "测试长袍", Asset: "asset.test_robe",
		Slot: "armor", Rarity: "common", DefenseBonus: 1,
	}
	if err := validateGrowthProfile(profile); err != nil {
		panic(err)
	}
	return profile
}

func newCharacterHarness(t *testing.T, spawns []spawnDef) *combatHarness {
	t.Helper()
	layout := testCombatLayout(spawns)
	layout.Combat.Skills = map[string]skillRules{"skill.flame_wheel": testFlameWheelRules()}
	layout.Growth = testCharacterGrowthProfile()
	layout.Character = testCharacterRules()
	world := newInstance(layout)
	world.growth.rng = rand.New(rand.NewSource(7))
	world.combat.rng = rand.New(rand.NewSource(7))
	return &combatHarness{t: t, world: world, now: time.Now()}
}

func grantTestGold(h *combatHarness, token string, amount int) {
	p := h.world.players[token]
	progress := h.world.growth.ensureProgress(p)
	h.world.growth.adjustCurrency(progress, "gold", amount)
}

func findEventReason(events []combatEvent, kind, reason string) (combatEvent, bool) {
	for _, event := range events {
		if event.Kind == kind && event.Reason == reason {
			return event, true
		}
	}
	return combatEvent{}, false
}

func characterGrowth(t *testing.T, state snapshot) *playerGrowthState {
	t.Helper()
	if state.Combat == nil || len(state.Combat.Players) == 0 || state.Combat.Players[0].Growth == nil {
		t.Fatalf("missing self growth in snapshot: %+v", state.Combat)
	}
	return state.Combat.Players[0].Growth
}

func TestRealCompiledCharacterContent(t *testing.T) {
	raw, err := os.ReadFile("../../build/server-content/maps.json")
	if err != nil {
		t.Skipf("compiled server content unavailable: %v", err)
	}
	var bundle struct {
		Character *characterRules           `json:"character"`
		Combat    map[string]*combatProfile `json:"combat"`
	}
	if err := json.Unmarshal(raw, &bundle); err != nil {
		t.Fatal(err)
	}
	if bundle.Character == nil {
		t.Fatal("compiled bundle lacks character rules")
	}
	if err := validateCharacterRules(bundle.Character); err != nil {
		t.Fatalf("real character rules invalid: %v", err)
	}
	c := bundle.Character
	if len(c.Skills) < 5 || len(c.Buffs) < 4 || len(c.Titles) < 6 ||
		len(c.Talents.Branches) != 3 || len(c.Talents.Nodes) < 9 || len(c.Guilds) < 2 || len(c.Artifacts) < 1 {
		t.Fatalf("real character catalog is incomplete: skills=%d buffs=%d titles=%d talents=%d",
			len(c.Skills), len(c.Buffs), len(c.Titles), len(c.Talents.Nodes))
	}
	for mapID, profile := range bundle.Combat {
		if profile == nil {
			continue
		}
		for monsterID, monster := range profile.Monsters {
			if monster.Stats.Element != "" && !validCharacterElement(monster.Stats.Element) {
				t.Fatalf("%s %s has invalid element %s", mapID, monsterID, monster.Stats.Element)
			}
			if monster.OnHitBuff != "" {
				if _, ok := c.Buffs[monster.OnHitBuff]; !ok {
					t.Fatalf("%s %s references unknown on-hit buff %s", mapID, monsterID, monster.OnHitBuff)
				}
			}
		}
	}
}

func TestCharacterStatsBreakdownEquipmentAndPassive(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	p := h.world.players[token]
	calculated := h.world.growth.calculateStats(p)
	if calculated.Attack != 60 || calculated.Defense != 0 || calculated.MaxHP != 120 || calculated.MaxMP != 60 {
		t.Fatalf("unexpected base character stats: %+v", calculated)
	}
	if calculated.value("crit_damage") != 150 || calculated.value("mana_regen") != 2 {
		t.Fatalf("missing derived catalog base values: %+v", calculated.Values)
	}
	for stat, source := range map[string]string{
		"attack": sourceBase, "max_hp": sourceBase, "max_mp": sourceBase,
		"crit_damage": sourceBase, "mana_regen": sourceBase,
	} {
		if got := calculated.Breakdown[stat][source]; got != map[string]int{
			"attack": 60, "max_hp": 120, "max_mp": 60, "crit_damage": 150, "mana_regen": 2,
		}[stat] {
			t.Fatalf("breakdown %s/%s = %d", stat, source, got)
		}
	}
	if math.Abs(damageReductionPercent(50)-33.3333) > 0.01 {
		t.Fatalf("damage reduction formula mismatch: %v", damageReductionPercent(50))
	}
	granted, ok := h.world.growth.grantSupplyKit(p, p.fighter)
	if !ok || len(granted) != 5 {
		t.Fatalf("supply kit grant failed: %v %v", granted, ok)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "equip", ItemID: "kit.1"})
	h.step(2)
	state := h.snap(token)
	growth := characterGrowth(t, state)
	progress := h.world.growth.ensureProgress(p)
	plate := progress.bag[1]
	wantDefense := 9
	wantMaxHP := 144
	for _, affix := range plate.Affixes {
		switch affix.Stat {
		case "defense":
			wantDefense += affix.Value
		case "max_hp":
			wantMaxHP += affix.Value
		}
	}
	if growth.Defense != wantDefense || growth.MaxHP != wantMaxHP || growth.Attack != 60 || growth.MaxMP != 60 {
		t.Fatalf("equipment stats mismatch: %+v want def=%d hp=%d", growth, wantDefense, wantMaxHP)
	}
	calculated = h.world.growth.calculateStats(p)
	if calculated.Breakdown["defense"][sourceEquip] != 9 || calculated.Breakdown["max_hp"][sourceEquip] != 24 ||
		calculated.Breakdown["attack"][sourceBase] != 60 {
		t.Fatalf("equipment breakdown mismatch: %+v", calculated.Breakdown)
	}

	// Learning a passive raises max HP and heals the delta immediately.
	grantTestGold(h, token, 100)
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "learn_skill", SkillID: "skill.ember_heart"})
	h.step(2)
	state = h.snap(token)
	growth = characterGrowth(t, state)
	if growth.Skills["skill.ember_heart"] != 1 || growth.SkillPoints != 0 || growth.Currencies["gold"] != 80 {
		t.Fatalf("passive learn state mismatch: %+v", growth)
	}
	if growth.MaxHP != wantMaxHP+14 || state.Combat.Players[0].HP != wantMaxHP+14 {
		t.Fatalf("passive max hp/heal mismatch: growth=%+v fighter=%+v", growth, state.Combat.Players[0])
	}
	if growth.Stats["damage_reduction"] != 1 || growth.Stats["defense_reduction"] != int(math.Round(damageReductionPercent(wantDefense))) {
		t.Fatalf("passive derived stats mismatch: %+v", growth.Stats)
	}
	if growth.Stats["effective_hp"] != effectiveHP(wantMaxHP+14, wantDefense, growth.Stats["damage_reduction"]) {
		t.Fatalf("effective hp mismatch: %+v", growth.Stats)
	}
	calculated = h.world.growth.calculateStats(p)
	if calculated.Breakdown["max_hp"][sourcePassive] != 14 || calculated.Breakdown["damage_reduction"][sourcePassive] != 1 {
		t.Fatalf("passive breakdown mismatch: %+v", calculated.Breakdown)
	}
}

func TestCharacterSnapshotExcludesMetaExperienceBonus(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8}})
	token, _, _ := h.join()
	p := h.world.players[token]
	progress := h.world.growth.ensureProgress(p)
	progress.talents["talent.siphon"] = 1
	calculated := h.world.growth.calculateStats(p)
	if calculated.Breakdown["xp_bonus"]["talent"] != 3 {
		t.Fatalf("xp_bonus breakdown missing: %+v", calculated.Breakdown)
	}
	snap := h.world.growth.playerSnapshot(p)
	if _, ok := snap.Stats["xp_bonus"]; ok {
		t.Fatalf("xp_bonus leaked into snapshot stats: %+v", snap.Stats)
	}
	if _, ok := snap.Breakdown["xp_bonus"]; ok {
		t.Fatalf("xp_bonus leaked into snapshot breakdown: %+v", snap.Breakdown)
	}
}

func TestCharacterSkillCastManaCooldownScalingAndAuto(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.front", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "skill", SkillID: "skill.flame_wheel"})
	h.step(2)
	state := h.snap(token)
	self := state.Combat.Players[0]
	if self.Skill != "skill.flame_wheel" || self.SkillCD <= 0 || self.Swing == 0 || self.MP != 48 || self.MaxMP != 60 {
		t.Fatalf("skill cast state mismatch: %+v", self)
	}
	if self.SkillCDs["skill.flame_wheel"] <= 0 {
		t.Fatalf("per-skill cooldown missing: %+v", self.SkillCDs)
	}
	if event, ok := findEvent(state.Combat.Events, eventSkillSwing); !ok || event.Skill != "skill.flame_wheel" || event.Amount != 90 {
		t.Fatalf("skill swing event mismatch: %+v", state.Combat.Events)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "skill", SkillID: "skill.flame_wheel"})
	h.step(4)
	state = h.snap(token)
	if event, ok := findEvent(state.Combat.Events, eventDenied); !ok || event.Reason != "cooldown" {
		t.Fatalf("cooldown denial missing: %+v", state.Combat.Events)
	}
	if event, ok := findEvent(state.Combat.Events, eventHit); !ok || event.Amount != 90 || event.Target != "actor.front" {
		t.Fatalf("skill hit mismatch: %+v", state.Combat.Events)
	}
	if event, ok := findEvent(state.Combat.Events, eventBuff); !ok || event.Buff != "buff.ember_afterglow" ||
		event.Duration != 120 || event.Target != state.Combat.Players[0].ID {
		t.Fatalf("flame_wheel lingering buff event missing: %+v", state.Combat.Events)
	}
	if afterCast := state.Combat.Players[0]; len(afterCast.Buffs) != 1 || afterCast.Buffs[0].ID != "buff.ember_afterglow" {
		t.Fatalf("flame_wheel self buff missing in player state: %+v", afterCast)
	}
	for _, monster := range state.Combat.Monsters {
		if monster.ID == "actor.front" && monster.HP != 60 {
			t.Fatalf("monster hp after skill mismatch: %+v", monster)
		}
	}
	beforeMP := state.Combat.Players[0].MP
	h.step(20)
	state = h.snap(token)
	if state.Combat.Players[0].MP <= beforeMP {
		t.Fatalf("mana did not regenerate: before=%d after=%d", beforeMP, state.Combat.Players[0].MP)
	}

	// Upgrade scaling and level-gated learning.
	h2 := newCharacterHarness(t, []spawnDef{{ID: "actor.front", Monster: "monster.dummy", X: 8, Z: 0}})
	token2, peer2, _ := h2.join()
	h2.place(token2, 6.4, 0)
	grantTestGold(h2, token2, 100)
	h2.world.applyAction(token2, peer2, actionInput{Seq: 1, Action: "upgrade_skill", SkillID: "skill.flame_wheel"})
	h2.step(2)
	state = h2.snap(token2)
	growth := characterGrowth(t, state)
	if growth.Skills["skill.flame_wheel"] != 2 || growth.SkillPoints != 0 || growth.Currencies["gold"] != 70 {
		t.Fatalf("skill upgrade state mismatch: %+v", growth)
	}
	h2.world.applyAction(token2, peer2, actionInput{Seq: 2, Action: "learn_skill", SkillID: "skill.moon_cleave"})
	h2.step(2)
	state = h2.snap(token2)
	if event, ok := findEvent(state.Combat.Events, eventDenied); !ok || event.Reason != "level_too_low" {
		t.Fatalf("level gate denial missing: %+v", state.Combat.Events)
	}
	h2.world.applyAction(token2, peer2, actionInput{Seq: 3, Action: "skill", SkillID: "skill.flame_wheel"})
	h2.step(6)
	state = h2.snap(token2)
	if event, ok := findEvent(state.Combat.Events, eventHit); !ok || event.Amount != 99 {
		t.Fatalf("upgraded skill damage mismatch: %+v", state.Combat.Events)
	}

	// Not enough mana rejects before spending cooldown.
	h3 := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token3, peer3, _ := h3.join()
	h3.place(token3, 6, 0)
	p3 := h3.world.players[token3]
	p3.fighter.mp = 0
	h3.world.applyAction(token3, peer3, actionInput{Seq: 1, Action: "skill", SkillID: "skill.flame_wheel"})
	h3.step(2)
	state = h3.snap(token3)
	if event, ok := findEventReason(state.Combat.Events, eventDenied, "not_enough_mana"); !ok {
		t.Fatalf("mana denial missing: %v", event)
	}
	if p3.fighter.skillCDs["skill.flame_wheel"] != 0 || p3.fighter.swing != 0 {
		t.Fatalf("failed cast mutated cooldown or swing: %+v", p3.fighter)
	}
}

func TestCharacterBuffsDebuffAndHealer(t *testing.T) {
	// Iron Vow applies a timed self buff at impact and expires cleanly.
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, -5, 0)
	grantTestGold(h, token, 100)
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "learn_skill", SkillID: "skill.iron_vow"})
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "assign_skill", Slot: "1", SkillID: "skill.iron_vow"})
	h.step(2)
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "skill", SkillID: "skill.iron_vow"})
	h.step(5)
	state := h.snap(token)
	self := state.Combat.Players[0]
	if len(self.Buffs) != 1 || self.Buffs[0].ID != "buff.iron_vow" || self.Buffs[0].Remaining <= 0 {
		t.Fatalf("self buff missing: %+v", self.Buffs)
	}
	if self.MP != 45 {
		t.Fatalf("buff skill mana cost mismatch: %+v", self)
	}
	if self.Growth.Stats["defense"] != 12 || self.Growth.Stats["damage_reduction"] != 10 {
		t.Fatalf("buff stats not applied: %+v", self.Growth.Stats)
	}
	if self.Growth.Breakdown["defense"][sourceBuff] != 12 {
		t.Fatalf("buff breakdown missing: %+v", self.Growth.Breakdown)
	}
	if event, ok := findEvent(state.Combat.Events, eventBuff); !ok || event.Buff != "buff.iron_vow" || event.Duration != 200 {
		t.Fatalf("buff event missing: %+v", state.Combat.Events)
	}
	h.step(200)
	state = h.snap(token)
	if len(state.Combat.Players[0].Buffs) != 0 || state.Combat.Players[0].Growth.Stats["defense"] != 0 {
		t.Fatalf("buff did not expire: %+v", state.Combat.Players[0])
	}
	if event, ok := findEvent(state.Combat.Events, eventBuff); !ok || event.Reason != "expired" {
		t.Fatalf("buff expiry event missing: %+v", state.Combat.Events)
	}

	// Healer restores HP/MP and grants the moon blessing buff.
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	layout.Combat.Skills = map[string]skillRules{"skill.flame_wheel": testFlameWheelRules()}
	layout.Growth = testCharacterGrowthProfile()
	layout.Character = testCharacterRules()
	layout.NPCs = []npcRules{{
		ID: "npc.healer", Map: "map.test", PositionXZ: [2]float64{6, 0}, FacingXZ: [2]float64{1, 0},
		InteractionRadiusM: 2.6, Service: "heal",
	}}
	world := newInstance(layout)
	hh := &combatHarness{t: t, world: world, now: time.Now()}
	token2, peer2, _ := hh.join()
	hh.place(token2, 6, 0)
	p := world.players[token2]
	p.fighter.hp = 10
	p.fighter.mp = 5
	world.applyAction(token2, peer2, actionInput{Seq: 1, Action: "interact", NPCID: "npc.healer"})
	hh.step(2)
	state = hh.snap(token2)
	self = state.Combat.Players[0]
	if self.HP != self.MaxHP || self.MP != self.MaxMP || len(self.Buffs) != 1 ||
		self.Buffs[0].ID != "buff.moon_blessing" {
		t.Fatalf("healer restore/buff mismatch: %+v", self)
	}
	if self.Growth.Breakdown["mana_regen"][sourceBuff] != 3 {
		t.Fatalf("healer buff stats missing: %+v", self.Growth.Breakdown["mana_regen"])
	}

	// Frost raven style on-hit applies a debuff with negative stats and slow.
	layout2 := testCombatLayout([]spawnDef{{ID: "actor.hound", Monster: "monster.hound", X: 6, Z: 0}})
	layout2.Combat.Skills = map[string]skillRules{"skill.flame_wheel": testFlameWheelRules()}
	hound := layout2.Combat.Monsters["monster.hound"]
	hound.Stats.AttackDamage = 20
	hound.Stats.Element = "frost"
	hound.OnHitBuff = "debuff.frostbite"
	layout2.Combat.Monsters["monster.hound"] = hound
	layout2.Growth = testCharacterGrowthProfile()
	layout2.Character = testCharacterRules()
	world2 := newInstance(layout2)
	hdeb := &combatHarness{t: t, world: world2, now: time.Now()}
	token3, _, _ := hdeb.join()
	hdeb.place(token3, 6.6, 0)
	p3 := world2.players[token3]
	// Equip armor first so the -6 defense debuff is visible.
	world2.growth.grantSupplyKit(p3, p3.fighter)
	world2.applyAction(token3, hdeb.client(token3).peer, actionInput{Seq: 1, Action: "equip", ItemID: "kit.1"})
	baseDefense := int(world2.growth.calculateStats(p3).value("defense"))
	hdeb.step(120)
	state = hdeb.snap(token3)
	self = state.Combat.Players[0]
	found := false
	for _, buff := range self.Buffs {
		if buff.ID == "debuff.frostbite" {
			found = true
		}
	}
	if !found {
		t.Fatalf("monster on-hit debuff was not applied: buffs=%+v events=%+v", self.Buffs, state.Combat.Events)
	}
	if after := int(self.Growth.Stats["defense"]); after != max(0, baseDefense-6) {
		t.Fatalf("frostbite defense debuff mismatch: before=%d after=%d", baseDefense, after)
	}
	if speed := world2.combat.moveSpeedFor(p3); math.Abs(speed-0.9) > 1e-9 {
		t.Fatalf("frostbite move speed debuff mismatch: %v", speed)
	}
	if baseDefense == 0 {
		t.Fatalf("test expected equipped defense before debuff")
	}
}

func TestCharacterTitlesTalentsGuildPKArtifactAndFashion(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token, peer, _ := h.join()
	p := h.world.players[token]

	// Titles: level unlock, locked denial, quest unlock and selection.
	h.world.growth.grantXP(h.world, p, 240)
	h.step(2)
	state := h.snap(token)
	growth := characterGrowth(t, state)
	if growth.Level != 3 || growth.SkillPoints != 3 {
		t.Fatalf("level up points mismatch: %+v", growth)
	}
	if len(growth.Titles) != 2 || growth.Titles[0] != "title.ash_road_walker" || growth.Titles[1] != "title.night_watch" {
		t.Fatalf("level titles mismatch: %+v", growth.Titles)
	}
	if event, ok := findEvent(state.Combat.Events, eventTitle); !ok || event.Title != "title.ash_road_walker" || event.Reason != "unlocked" {
		t.Fatalf("title unlock event missing: %+v", state.Combat.Events)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "select_title", TitleID: "title.moon_warden"})
	h.step(2)
	state = h.snap(token)
	if event, ok := findEvent(state.Combat.Events, eventDenied); !ok || event.Reason != "title_locked" {
		t.Fatalf("locked title denial missing: %+v", state.Combat.Events)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "select_title", TitleID: "title.ash_road_walker"})
	h.step(2)
	state = h.snap(token)
	if characterGrowth(t, state).Title != "title.ash_road_walker" {
		t.Fatalf("title selection failed: %+v", characterGrowth(t, state))
	}
	p.questState = map[string]questRecord{"quest.test": {Status: questStatusCompleted}}
	h.world.growth.reconcileTitles(h.world, p, true)
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "select_title", TitleID: "title.ember_vanguard"})
	h.step(2)
	state = h.snap(token)
	if characterGrowth(t, state).Title != "title.ember_vanguard" {
		t.Fatalf("quest title selection failed: %+v", characterGrowth(t, state))
	}
	if event, ok := findEvent(state.Combat.Events, eventTitle); !ok || event.Title != "title.ember_vanguard" {
		t.Fatalf("quest title event missing: %+v", state.Combat.Events)
	}

	// Talents: prerequisite, reset cost, refund and max rank.
	grantTestGold(h, token, 100)
	// Level 3 has 3 talent points; adding one learned talent first uses 1.
	h.world.applyAction(token, peer, actionInput{Seq: 4, Action: "learn_talent", TalentID: "talent.iron_wall"})
	h.step(2)
	state = h.snap(token)
	growth = characterGrowth(t, state)
	if growth.Talents["talent.iron_wall"] != 1 || growth.TalentPoints != 2 || growth.Stats["defense"] != 3 {
		t.Fatalf("talent rank mismatch: %+v", growth)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 5, Action: "learn_talent", TalentID: "talent.moon_bulwark"})
	h.step(2)
	state = h.snap(token)
	if event, ok := findEvent(state.Combat.Events, eventDenied); !ok || event.Reason != "prerequisite" {
		t.Fatalf("talent prerequisite denial missing: %+v", state.Combat.Events)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 6, Action: "reset_talent"})
	h.step(2)
	state = h.snap(token)
	growth = characterGrowth(t, state)
	if len(growth.Talents) != 0 || growth.TalentPoints != 3 || growth.Currencies["gold"] != 20 || growth.Stats["defense"] != 0 {
		t.Fatalf("talent reset mismatch: %+v", growth)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 7, Action: "reset_talent"})
	h.step(2)
	state = h.snap(token)
	if event, ok := findEvent(state.Combat.Events, eventDenied); !ok || event.Reason != "no_talents" {
		t.Fatalf("empty talent reset denial missing: %+v", state.Combat.Events)
	}

	// Guild requires a safe zone and modifies breakdown/guild stats.
	h.place(token, 6, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 8, Action: "guild", GuildID: "guild.nightwatch"})
	h.step(2)
	state = h.snap(token)
	if event, ok := findEvent(state.Combat.Events, eventDenied); !ok || event.Reason != "not_in_safe_zone" {
		t.Fatalf("unsafe guild denial missing: %+v", state.Combat.Events)
	}
	h.place(token, 0, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 9, Action: "guild", GuildID: "guild.nightwatch"})
	h.step(2)
	state = h.snap(token)
	growth = characterGrowth(t, state)
	if growth.Guild != "guild.nightwatch" || growth.Stats["frost_resist"] != 10 || growth.Stats["damage_reduction"] != 5 ||
		growth.Breakdown["frost_resist"][sourceGuild] != 10 {
		t.Fatalf("guild stats mismatch: %+v", growth)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 10, Action: "guild", GuildID: ""})
	h.step(2)
	state = h.snap(token)
	if characterGrowth(t, state).Guild != "" || characterGrowth(t, state).Stats["frost_resist"] != 0 {
		t.Fatalf("guild leave mismatch: %+v", characterGrowth(t, state))
	}

	// Fashion override changes exterior only, not stats.
	granted, ok := h.world.growth.grantSupplyKit(p, p.fighter)
	if !ok || len(granted) != 5 {
		t.Fatalf("supply kit failed: %v", granted)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 11, Action: "equip", ItemID: "kit.1"})
	h.world.applyAction(token, peer, actionInput{Seq: 12, Action: "fashion", Slot: "armor", ItemID: "item.test_robe"})
	h.step(2)
	state = h.snap(token)
	growth = characterGrowth(t, state)
	defenseWithPlate := growth.Defense
	if growth.Appearance["armor"] != "item.test_robe" || growth.Fashion["armor"] != "item.test_robe" {
		t.Fatalf("fashion override missing: %+v %+v", growth.Appearance, growth.Fashion)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 13, Action: "fashion_show", Enabled: false})
	h.step(2)
	state = h.snap(token)
	growth = characterGrowth(t, state)
	if growth.Appearance["armor"] != "item.test_plate" || growth.Defense != defenseWithPlate {
		t.Fatalf("fashion hidden appearance mismatch: %+v", growth)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 14, Action: "fashion_show", Enabled: true})
	h.world.applyAction(token, peer, actionInput{Seq: 15, Action: "fashion", Slot: "armor", ItemID: "item.test_helm"})
	h.step(2)
	state = h.snap(token)
	if event, ok := findEvent(state.Combat.Events, eventDenied); !ok || event.Reason != "wrong_slot" {
		t.Fatalf("fashion wrong slot denial missing: %+v", state.Combat.Events)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 16, Action: "fashion", Slot: "armor", ItemID: ""})
	h.step(2)
	state = h.snap(token)
	if characterGrowth(t, state).Appearance["armor"] != "item.test_plate" {
		t.Fatalf("fashion clear failed: %+v", characterGrowth(t, state).Appearance)
	}

	// Artifact unlock at level 2 and lethal guard cooldown.
	h.world.applyAction(token, peer, actionInput{Seq: 17, Action: "artifact", ArtifactID: "artifact.moon_heart"})
	h.step(2)
	state = h.snap(token)
	if characterGrowth(t, state).Artifact != "artifact.moon_heart" {
		t.Fatalf("artifact equip failed: %+v", characterGrowth(t, state))
	}
	h.place(token, 6, 0)
	p.fighter.hp = 20
	h.world.combat.hurtPlayer(h.world, p, 500, "actor.dummy")
	if p.fighter.hp != 1 || p.fighter.artifactCD != 60 {
		t.Fatalf("lethal guard did not trigger: hp=%d cd=%d", p.fighter.hp, p.fighter.artifactCD)
	}
	if _, ok := findEventReason(h.world.combat.events, eventArtifact, "triggered"); !ok {
		t.Fatalf("artifact trigger event missing: %+v", h.world.combat.events)
	}
	h.world.combat.hurtPlayer(h.world, p, 500, "actor.dummy")
	if p.fighter.alive || p.fighter.hp != 0 {
		t.Fatalf("lethal guard should not bypass cooldown: %+v", p.fighter)
	}
}

func TestCharacterPKFreeModeKillRewardAndDecay(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	tokenA, peerA, joinedA := h.join()
	tokenB, peerB, _ := h.join()
	h.place(tokenA, 6, 0)
	h.place(tokenB, 6.8, 0)
	h.step(2)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 1, Action: "pk", Enabled: true})
	h.world.applyAction(tokenB, peerB, actionInput{Seq: 1, Action: "pk", Enabled: true})
	h.step(2)
	state := h.snap(tokenA)
	if characterGrowth(t, state).PKMode != pkModeFree {
		t.Fatalf("pk mode not toggled: %+v", characterGrowth(t, state))
	}
	pA := h.world.players[tokenA]
	pB := h.world.players[tokenB]
	pB.fighter.hp = 60
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 2, Action: "attack", Held: true})
	h.step(24)
	if pB.fighter.alive {
		t.Fatalf("free PK swing did not damage target: %+v", pB.fighter)
	}
	stateA := h.snap(tokenA)
	if event, ok := findEventReason(stateA.Combat.Events, eventPK, "kill"); !ok || event.PKValue != 10 {
		t.Fatalf("pk kill event missing: %+v", stateA.Combat.Events)
	}
	if characterGrowth(t, stateA).PKValue != 10 {
		t.Fatalf("pk value not awarded: %+v", characterGrowth(t, stateA))
	}
	if pA.fighter.pkDecay <= 0 || pA.fighter.pkDecay >= testCharacterRules().Rules.PKDecayTicks {
		t.Fatalf("pk decay timer out of range: %d", pA.fighter.pkDecay)
	}
	_ = joinedA
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 3, Action: "attack", Held: false})
	// Decay one point after the configured 40 ticks.
	progressA := h.world.growth.ensureProgress(pA)
	progressA.pkValue = 1
	h.step(42)
	if progressA.pkValue != 0 {
		t.Fatalf("pk value did not decay: %d", progressA.pkValue)
	}
	stateA = h.snap(tokenA)
	if _, ok := findEventReason(stateA.Combat.Events, eventPK, "decay"); !ok {
		t.Fatalf("pk decay event missing: %+v", stateA.Combat.Events)
	}
	// Peace mode never targets another free player.
	// Respawn and set only B free while A is peace.
	h.step(70)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 4, Action: "pk", Enabled: false})
	h.place(tokenA, 6, 0)
	h.place(tokenB, 6.8, 0)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 5, Action: "attack", Held: true})
	h.step(24)
	if !pB.fighter.alive || pB.fighter.hp != pB.fighter.maxHP {
		t.Fatalf("peace mode damaged a player: %+v", pB.fighter)
	}
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 6, Action: "attack", Held: false})
}

func TestCharacterPersistenceExportRestoreAndStrictValidation(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token, peer, _ := h.join()
	grantTestGold(h, token, 200)
	p := h.world.players[token]
	world := h.world
	world.applyAction(token, peer, actionInput{Seq: 1, Action: "learn_skill", SkillID: "skill.ember_heart"})
	world.growth.grantXP(world, p, 100)
	world.applyAction(token, peer, actionInput{Seq: 2, Action: "learn_skill", SkillID: "skill.iron_vow"})
	world.applyAction(token, peer, actionInput{Seq: 3, Action: "assign_skill", Slot: "1", SkillID: "skill.iron_vow"})
	world.applyAction(token, peer, actionInput{Seq: 4, Action: "select_title", TitleID: "title.night_watch"})
	world.applyAction(token, peer, actionInput{Seq: 5, Action: "learn_talent", TalentID: "talent.keen_edge"})
	world.growth.grantSupplyKit(p, p.fighter)
	world.applyAction(token, peer, actionInput{Seq: 6, Action: "equip", ItemID: "kit.1"})
	world.applyAction(token, peer, actionInput{Seq: 7, Action: "fashion", Slot: "armor", ItemID: "item.test_robe"})
	world.applyAction(token, peer, actionInput{Seq: 8, Action: "guild", GuildID: "guild.nightwatch"})
	world.applyAction(token, peer, actionInput{Seq: 9, Action: "pk", Enabled: true})
	h.step(2)
	// Level 2 was reached above so the artifact is unlocked.
	world.applyAction(token, peer, actionInput{Seq: 10, Action: "artifact", ArtifactID: "artifact.moon_heart"})
	h.step(2)
	// Cast a skill so cooldown, buff and mana are non-default before export.
	h.place(token, -5, 0)
	p.fighter.buffs["buff.ember_afterglow"] = 77
	p.fighter.mp = 33
	state := h.snap(token)
	growth := characterGrowth(t, state)
	if growth.Level != 2 || len(growth.Skills) != 3 || growth.Skills["skill.flame_wheel"] != 1 ||
		growth.Quickbar[1] != "skill.iron_vow" || growth.Talents["talent.keen_edge"] != 1 ||
		growth.Fashion["armor"] != "item.test_robe" || growth.Guild != "guild.nightwatch" ||
		growth.PKMode != pkModeFree || growth.Artifact != "artifact.moon_heart" {
		t.Fatalf("character state before export incomplete: %+v", growth)
	}

	exported := world.growth.exportProgress(p)
	combatSaved := world.combat.exportPlayerCombat(p)
	rawProgress, err := json.Marshal(exported)
	if err != nil {
		t.Fatal(err)
	}
	if !json.Valid(rawProgress) {
		t.Fatal("exported progress is invalid json")
	}

	h2 := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token2, _, _ := h2.join()
	p2 := h2.world.players[token2]
	if err := h2.world.growth.restoreProgress(p2, exported); err != nil {
		t.Fatalf("restore progress failed: %v", err)
	}
	h2.world.combat.restorePlayerCombat(p2, combatSaved)
	progress2 := h2.world.growth.ensureProgress(p2)
	if progress2.level != 2 || progress2.title != "title.night_watch" || progress2.guild != "guild.nightwatch" ||
		progress2.pkMode != pkModeFree || progress2.artifact != "artifact.moon_heart" ||
		progress2.fashion["armor"] != "item.test_robe" || !progress2.fashionShow ||
		progress2.quickbar[1] != "skill.iron_vow" || progress2.talents["talent.keen_edge"] != 1 ||
		progress2.skills["skill.ember_heart"] != 1 || progress2.skillPoints != exported.SkillPoints {
		t.Fatalf("restored progress mismatch: %+v", progress2)
	}
	if p2.fighter.mp != 33 || p2.fighter.buffs["buff.ember_afterglow"] != 77 || p2.fighter.artifactCD != 0 {
		t.Fatalf("restored combat state mismatch: %+v", p2.fighter)
	}
	stats1 := world.growth.calculateStats(p)
	stats2 := h2.world.growth.calculateStats(p2)
	if stats1.Attack != stats2.Attack || stats1.Defense != stats2.Defense || stats1.MaxHP != stats2.MaxHP ||
		stats1.MaxMP != stats2.MaxMP || stats1.value("crit_rate") != stats2.value("crit_rate") {
		t.Fatalf("restored stats diverged: %+v vs %+v", stats1, stats2)
	}

	// Legacy saves without new fields receive starting defaults.
	legacy := &playerProgressState{
		Level: 1, Bag: copyOwnedItems(exported.Bag), Equipped: starterInstanceID,
		Equipment: map[string]string{slotWeapon: starterInstanceID},
	}
	h3 := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token3, _, _ := h3.join()
	p3 := h3.world.players[token3]
	if err := h3.world.growth.restoreProgress(p3, legacy); err != nil {
		t.Fatalf("legacy restore failed: %v", err)
	}
	progress3 := h3.world.growth.ensureProgress(p3)
	if progress3.skills["skill.flame_wheel"] != 1 || progress3.quickbar[0] != "skill.flame_wheel" ||
		progress3.title != "title.night_watch" || progress3.pkMode != pkModePeace || !progress3.fashionShow {
		t.Fatalf("legacy save defaults mismatch: %+v", progress3)
	}

	// Strict validation rejects corrupted saves.
	baseState := func() *playerProgressState {
		raw, _ := json.Marshal(exported)
		var copyState playerProgressState
		if err := json.Unmarshal(raw, &copyState); err != nil {
			t.Fatal(err)
		}
		return &copyState
	}
	cases := []struct {
		name   string
		mutate func(*playerProgressState)
	}{
		{"unknown skill", func(s *playerProgressState) { s.Skills["skill.hack"] = 1 }},
		{"skill level over max", func(s *playerProgressState) { s.Skills["skill.flame_wheel"] = 99 }},
		{"missing starting skill", func(s *playerProgressState) { delete(s.Skills, "skill.flame_wheel") }},
		{"negative skill points", func(s *playerProgressState) { s.SkillPoints = -1 }},
		{"excess skill points", func(s *playerProgressState) { s.SkillPoints = 99 }},
		{"short quickbar", func(s *playerProgressState) { s.Quickbar = s.Quickbar[:2] }},
		{"unlearned quickbar skill", func(s *playerProgressState) { s.Quickbar[2] = "skill.moon_cleave" }},
		{"duplicate quickbar skill", func(s *playerProgressState) { s.Quickbar[2] = "skill.flame_wheel" }},
		{"unknown title", func(s *playerProgressState) { s.Titles = append(s.Titles, "title.hack") }},
		{"missing starting title", func(s *playerProgressState) { s.Titles = []string{"title.ash_road_walker"} }},
		{"title above level", func(s *playerProgressState) {
			s.Titles = append(s.Titles, "title.moon_warden")
		}},
		{"active title not unlocked", func(s *playerProgressState) { s.Title = "title.ember_vanguard" }},
		{"unknown talent", func(s *playerProgressState) { s.Talents["talent.hack"] = 1 }},
		{"talent rank over max", func(s *playerProgressState) { s.Talents["talent.keen_edge"] = 9 }},
		{"talent spent over budget", func(s *playerProgressState) {
			s.Talents["talent.iron_wall"] = 1
			s.Talents["talent.keen_edge"] = 2
		}},
		{"fashion unknown item", func(s *playerProgressState) { s.Fashion["armor"] = "item.hack" }},
		{"fashion wrong slot", func(s *playerProgressState) { s.Fashion["weapon"] = "item.test_robe" }},
		{"fashion not owned", func(s *playerProgressState) { s.Fashion["armor"] = "item.test_helm" }},
		{"fashion invalid slot key", func(s *playerProgressState) { s.Fashion["tail"] = "item.test_robe" }},
		{"unknown guild", func(s *playerProgressState) { s.Guild = "guild.hack" }},
		{"invalid pk mode", func(s *playerProgressState) { s.PKMode = "chaos" }},
		{"negative pk value", func(s *playerProgressState) { s.PKValue = -5 }},
		{"artifact locked", func(s *playerProgressState) { s.Level = 1; s.Artifact = "artifact.moon_heart" }},
		{"artifact unknown", func(s *playerProgressState) { s.Artifact = "artifact.hack" }},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			saved := baseState()
			tc.mutate(saved)
			h4 := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
			t4, _, _ := h4.join()
			p4 := h4.world.players[t4]
			if err := h4.world.growth.restoreProgress(p4, saved); err == nil {
				t.Fatalf("corrupted save accepted: %+v", saved)
			}
		})
	}

	// Combat restore clamps or ignores untrusted transient fields.
	h5 := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token5, _, _ := h5.join()
	p5 := h5.world.players[token5]
	highMP := 9999
	h5.world.combat.restorePlayerCombat(p5, &playerCombatState{
		HP: 1, MP: &highMP, Alive: true,
		Buffs: map[string]int{"buff.hack": 5, "buff.iron_vow": 99999},
		SkillCDs: map[string]int{"skill.flame_wheel": 99999, "skill.hack": 5},
		ArtifactCD: 99999, PKDecay: 99999,
	})
	if p5.fighter.mp != p5.fighter.maxMP || p5.fighter.buffs["buff.iron_vow"] != 200 ||
		len(p5.fighter.buffs) != 1 || p5.fighter.skillCDs["skill.flame_wheel"] != 100 ||
		len(p5.fighter.skillCDs) != 1 || p5.fighter.artifactCD != 60 || p5.fighter.pkDecay != 39 {
		t.Fatalf("combat restore normalization mismatch: %+v", p5.fighter)
	}
}

func TestCharacterCombatFormulaCapsAndModifiers(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, _, _ := h.join()
	p := h.world.players[token]
	progress := h.world.growth.ensureProgress(p)
	world := h.world
	world.growth.grantSupplyKit(p, p.fighter)
	world.growth.equip(world, p, p.fighter, "kit.1", "armor")
	progress.skills["skill.test_precision"] = 1
	stats := world.growth.calculateStats(p)
	if stats.value("crit_rate") != 100 || stats.value("crit_damage") != 200 || stats.value("damage_bonus") != 20 ||
		stats.value("fire_damage") != 10 || stats.value("life_steal") != 10 {
		t.Fatalf("precision passive stats missing: %+v", stats.Values)
	}
	final, crit := world.combat.outgoingMonsterDamage(p, p.fighter, 100, "skill.flame_wheel")
	// 100 crit(200%) = 200, fire +10% = 220, 增伤 +20% = 264.
	if !crit || final != 264 {
		t.Fatalf("outgoing monster damage mismatch: final=%d crit=%v", final, crit)
	}
	// Life steal heals a fraction of damage dealt without exceeding max HP.
	p.fighter.hp = 50
	world.combat.applyLifeSteal(world, p, p.fighter, 100)
	if p.fighter.hp != 60 {
		t.Fatalf("life steal heal mismatch: %d", p.fighter.hp)
	}
	// Incoming frost damage: defense 9 -> resist guild 10% -> 免伤 6% (guild 5 + passive 1).
	progress.guild = "guild.nightwatch"
	progress.skills = map[string]int{"skill.flame_wheel": 1, "skill.ember_heart": 1}
	stats = world.growth.calculateStats(p)
	if stats.Defense != 9 || stats.value("frost_resist") != 10 || stats.value("damage_reduction") != 6 {
		t.Fatalf("incoming setup stats mismatch: %+v", stats.Values)
	}
	got := world.combat.mitigateIncoming(p, 100, false, "frost")
	// 100 * 100/109 = 92; frost res 10% -> 83; 免伤 6% -> 78.
	if got != 78 {
		t.Fatalf("frost mitigation mismatch: got %d want 78", got)
	}
	if got := world.combat.mitigateIncoming(p, 100, false, "physical"); got != 86 {
		t.Fatalf("physical mitigation mismatch: got %d want 86", got)
	}
	// PvP uses the same defensive layers (defense, element resist, 免伤); the
	// PvP coefficient is applied on the attacker's outgoing side instead.
	progress.talents = map[string]int{"talent.iron_wall": 1, "talent.ember_aegis": 1, "talent.moon_bulwark": 1}
	stats = world.growth.calculateStats(p)
	if stats.Defense != 12 || stats.value("damage_reduction") != 10 || stats.value("poise") != 8 {
		t.Fatalf("pvp defense setup mismatch: %+v", stats.Values)
	}
	// 100 * 100/112 = 89; frost res 10% -> 80; 免伤 10% -> 72.
	if got := world.combat.mitigateIncoming(p, 100, true, "frost"); got != 72 {
		t.Fatalf("pvp mitigation mismatch: got %d want 72", got)
	}
	if final, crit := world.combat.outgoingPlayerDamage(p, 100, ""); crit || final != 60 {
		t.Fatalf("pvp coefficient mismatch: final=%d crit=%v", final, crit)
	}
	// Attack speed, cooldown reduction and move speed from utility talents.
	progress.talents = map[string]int{"talent.swift_step": 3, "talent.focus": 3}
	stats = world.growth.calculateStats(p)
	if stats.value("attack_speed") != 6 || stats.value("cooldown_reduction") != 12 || stats.value("mana_regen") != 5 {
		t.Fatalf("utility talent stats mismatch: %+v", stats.Values)
	}
	if got := world.combat.effectiveCooldown(p, 100); got != 88 {
		t.Fatalf("cooldown reduction mismatch: %d", got)
	}
	if got := world.combat.effectiveSwingTicks(p, 18); got != 17 {
		t.Fatalf("attack speed swing mismatch: %d", got)
	}
	if speed := world.combat.moveSpeedFor(p); math.Abs(speed-1.12) > 1e-9 {
		t.Fatalf("move speed bonus mismatch: %v", speed)
	}
	// XP bonus applies to grantXP, and stat caps clamp final values.
	progress.talents = map[string]int{"talent.swift_step": 1, "talent.focus": 1, "talent.siphon": 1}
	beforeLevel := progress.level
	if beforeLevel != 1 {
		t.Fatalf("unexpected level before xp test: %d", beforeLevel)
	}
	world.growth.grantXP(world, p, 100)
	if progress.level != 2 || progress.xp != 3 {
		t.Fatalf("xp bonus mismatch: level=%d xp=%d", progress.level, progress.xp)
	}
	capped := testCharacterRules()
	capped.Rules.Caps["attack"] = 50
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	layout.Growth = testCharacterGrowthProfile()
	layout.Character = capped
	worldCapped := newInstance(layout)
	hc := &combatHarness{t: t, world: worldCapped, now: time.Now()}
	tokenC, _, _ := hc.join()
	pC := worldCapped.players[tokenC]
	cappedStats := worldCapped.growth.calculateStats(pC)
	if cappedStats.Attack != 50 || cappedStats.Breakdown["attack"][sourceBase] != 60 {
		t.Fatalf("stat cap clamp mismatch: attack=%d breakdown=%+v", cappedStats.Attack, cappedStats.Breakdown["attack"])
	}
}

func TestCharacterActionValidation(t *testing.T) {
	base := actionMessage{Type: "action", ActionSeq: 1}
	with := func(action string, mutate func(*actionMessage)) actionMessage {
		msg := base
		msg.Action = action
		mutate(&msg)
		return msg
	}
	valid := []actionMessage{
		with("learn_skill", func(m *actionMessage) { m.SkillID = strPtr("skill.ember_heart") }),
		with("upgrade_skill", func(m *actionMessage) { m.SkillID = strPtr("skill.flame_wheel") }),
		with("assign_skill", func(m *actionMessage) { m.Slot = strPtr("1"); m.SkillID = strPtr("skill.iron_vow") }),
		with("assign_skill", func(m *actionMessage) { m.Slot = strPtr("1"); m.SkillID = strPtr("") }),
		with("select_title", func(m *actionMessage) { m.TitleID = strPtr("title.night_watch") }),
		with("learn_talent", func(m *actionMessage) { m.TalentID = strPtr("talent.keen_edge") }),
		with("reset_talent", func(m *actionMessage) {}),
		with("fashion", func(m *actionMessage) { m.Slot = strPtr("armor"); m.ItemID = strPtr("item.test_robe") }),
		with("fashion", func(m *actionMessage) { m.Slot = strPtr("armor"); m.ItemID = strPtr("") }),
		with("fashion_show", func(m *actionMessage) { m.Enabled = boolPtr(false) }),
		with("guild", func(m *actionMessage) { m.GuildID = strPtr("guild.nightwatch") }),
		with("guild", func(m *actionMessage) { m.GuildID = strPtr("") }),
		with("pk", func(m *actionMessage) { m.Enabled = boolPtr(true) }),
		with("artifact", func(m *actionMessage) { m.ArtifactID = strPtr("artifact.moon_heart") }),
		with("artifact", func(m *actionMessage) { m.ArtifactID = strPtr("") }),
	}
	for _, msg := range valid {
		if !validAction(msg) {
			t.Fatalf("valid action rejected: %+v", msg)
		}
	}
	invalid := []actionMessage{
		func() actionMessage { m := base; m.Action = "learn_skill"; return m }(),
		with("learn_skill", func(m *actionMessage) { m.SkillID = strPtr("bad id") }),
		with("learn_skill", func(m *actionMessage) { m.SkillID = strPtr("skill.x"); m.TitleID = strPtr("title.x") }),
		with("assign_skill", func(m *actionMessage) { m.Slot = strPtr("1") }),
		with("assign_skill", func(m *actionMessage) { m.SkillID = strPtr("skill.x") }),
		with("assign_skill", func(m *actionMessage) { m.Slot = strPtr("1"); m.SkillID = strPtr("bad id") }),
		with("select_title", func(m *actionMessage) {}),
		with("learn_talent", func(m *actionMessage) { m.SkillID = strPtr("skill.x") }),
		with("reset_talent", func(m *actionMessage) { m.Enabled = boolPtr(true) }),
		with("fashion", func(m *actionMessage) { m.Slot = strPtr("armor") }),
		with("fashion", func(m *actionMessage) { m.ItemID = strPtr("item.test_robe") }),
		with("fashion_show", func(m *actionMessage) {}),
		with("guild", func(m *actionMessage) {}),
		with("guild", func(m *actionMessage) { m.GuildID = strPtr("guild.x"); m.Enabled = boolPtr(true) }),
		with("pk", func(m *actionMessage) {}),
		with("artifact", func(m *actionMessage) {}),
		with("artifact", func(m *actionMessage) { m.ArtifactID = strPtr("bad id") }),
		// Legacy actions reject additive character fields.
		with("sort", func(m *actionMessage) { m.TitleID = strPtr("title.night_watch") }),
		with("skill", func(m *actionMessage) { m.SkillID = strPtr("skill.flame_wheel"); m.TalentID = strPtr("talent.keen_edge") }),
		with("pk", func(m *actionMessage) { m.Enabled = boolPtr(true); m.Count = intPtr(2) }),
	}
	for _, msg := range invalid {
		if validAction(msg) {
			t.Fatalf("invalid action accepted: %+v", msg)
		}
	}
}

