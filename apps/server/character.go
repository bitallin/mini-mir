package main

import (
	"fmt"
	"math"
	"sort"
	"strings"
)

const (
	characterKindActive  = "active"
	characterKindPassive = "passive"

	characterEffectDamage = "damage"
	characterEffectBuff   = "buff"
	characterEffectImbue  = "imbue"
	characterEffectDash   = "dash"
	characterEffectToggle = "toggle"

	characterShapeCone = "cone"
	characterShapeLine = "line"
	characterShapeDash = "dash"

	buffControlStun = "stun"

	sourceBase    = "base"
	sourceLevel   = "level"
	sourceEquip   = "equip"
	sourceEnhance = "enhance"
	sourceAffix   = "affix"
	sourceSet     = "set"
	sourcePassive = "passive"
	sourceTalent  = "talent"
	sourceBuff    = "buff"
	sourceGuild   = "guild"

	pkModePeace = "peace"
	pkModeFree  = "free"

	bodyMale   = "male"
	bodyFemale = "female"

	eventHeal = "heal"
	eventWard = "ward"

	baseCritDamage = 150
	buffMoonBless  = "buff.moon_blessing"

	eventBuff        = "buff"
	eventSkillLearn  = "skill_learn"
	eventSkillUp     = "skill_upgrade"
	eventSkillAssign = "skill_assign"
	eventTitle       = "title"
	eventTalent      = "talent"
	eventFashion     = "fashion"
	eventFashionShow = "fashion_show"
	eventGuild       = "guild"
	eventPK          = "pk"
	eventArtifact    = "artifact"
	eventSkillProc   = "skill_proc"
	eventSkillToggle = "skill_toggle"
	eventStun        = "stun"
)

// characterAdditiveStats are the catalog keys whose values sum from sources and
// may appear in buffs, passives, talents and guilds. defense_reduction and
// effective_hp are derived on read and are never stored as additive stats.
var characterAdditiveStats = []string{
	"max_hp", "max_mp", "attack", "defense",
	"crit_rate", "crit_damage", "attack_speed", "damage_bonus", "break_power",
	"damage_reduction", "poise", "life_steal", "mana_regen",
	"cooldown_reduction", "move_speed", "xp_bonus",
	"fire_damage", "frost_damage", "shadow_damage",
	"fire_resist", "frost_resist", "shadow_resist",
	"moonlight_max", "moonlight_gain", "moonlight_power",
}

// characterDerivedStats are read-only values computed from the additive stats.
var characterDerivedStats = []string{"defense_reduction", "effective_hp"}

var characterStatMinimums = map[string]int{
	"max_hp":     1,
	"max_mp":     0,
	"attack":     1,
	"defense":    0,
	"move_speed": -50,
}

func validBody(body string) bool {
	return body == bodyMale || body == bodyFemale
}

func normalizeBody(body string) string {
	if body == bodyFemale {
		return bodyFemale
	}
	return bodyMale
}

func validCharacterStat(stat string) bool {
	for _, key := range characterAdditiveStats {
		if key == stat {
			return true
		}
	}
	return false
}

type characterRuleValues struct {
	BaseMana             int    `json:"base_mana"`
	ManaPerLevel         int    `json:"mana_per_level"`
	BaseManaRegen        int    `json:"base_mana_regen"`
	SkillPointsInitial   int    `json:"skill_points_initial"`
	SkillPointsPerLevel  int    `json:"skill_points_per_level"`
	TalentPointsPerLevel int    `json:"talent_points_per_level"`
	TalentResetGold      int    `json:"talent_reset_gold"`
	PKKillValue          int    `json:"pk_kill_value"`
	PKDecayTicks         int    `json:"pk_decay_ticks"`
	ArtifactCooldown     int    `json:"artifact_cooldown_ticks"`
	QuickbarSlots        int    `json:"quickbar_slots"`
	StartingSkill        string `json:"starting_skill"`
	StartingTitle        string `json:"starting_title"`
	PvPDamageCoefficient int    `json:"pvp_damage_coefficient"`

	BasicAttackBreak      int `json:"basic_attack_break"`
	BreakVulnerabilityPct int `json:"break_vulnerability_percent"`
	MonsterPoiseNormal    int `json:"monster_poise_normal"`
	MonsterPoiseBoss      int `json:"monster_poise_boss"`
	MonsterStaggerTicks   int `json:"monster_stagger_ticks"`
	BossStaggerTicks      int `json:"boss_stagger_ticks"`
	PlayerPoiseMax        int `json:"player_poise_max"`
	PlayerStaggerTicks    int `json:"player_stagger_ticks"`
	PlayerBreakImmunity   int `json:"player_break_immunity_ticks"`
	BreakDecayDelayTicks  int `json:"break_decay_delay_ticks"`
	BreakDecayStepTicks   int `json:"break_decay_step_ticks"`
	BreakDecayAmount      int `json:"break_decay_amount"`

	BaseMoonlightMax      int     `json:"base_moonlight_max"`
	MoonlightGainAttack   int     `json:"moonlight_gain_attack"`
	MoonlightGainSkill    int     `json:"moonlight_gain_skill"`
	MoonlightGainBreak    int     `json:"moonlight_gain_break"`
	MoonlightGainKill     int     `json:"moonlight_gain_kill"`
	MoonlightGainDodge    int     `json:"moonlight_gain_dodge"`
	MoonlightCostMin      int     `json:"moonlight_cost_min"`
	MoonlightBurstPercent int     `json:"moonlight_burst_percent"`
	MoonlightBurstRadiusM float64 `json:"moonlight_burst_radius_m"`
	MoonlightDecayDelay   int     `json:"moonlight_decay_delay_ticks"`
	MoonlightDecayStep    int     `json:"moonlight_decay_step_ticks"`
	MoonlightDecayAmount  int     `json:"moonlight_decay_amount"`

	Caps map[string]int `json:"caps"`
}

type characterSkillCost struct {
	Points int `json:"points"`
	Gold   int `json:"gold"`
}

type characterSkillProcRules struct {
	Trigger        string `json:"trigger"`
	ChancePercent  int    `json:"chance_percent"`
	ChancePerLevel int    `json:"chance_per_level,omitempty"`
	DamagePercent  int    `json:"damage_percent"`
	DamagePerLevel int    `json:"damage_per_level,omitempty"`
	PityMisses     int    `json:"pity_misses,omitempty"`
	Element        string `json:"element,omitempty"`
}

type characterSkillRules struct {
	ID                      string                   `json:"id"`
	DisplayName             string                   `json:"display_name"`
	Description             string                   `json:"description,omitempty"`
	Icon                    string                   `json:"icon,omitempty"`
	Kind                    string                   `json:"kind"`
	Effect                  string                   `json:"effect,omitempty"`
	Element                 string                   `json:"element,omitempty"`
	LevelReq                int                      `json:"level_req"`
	MaxLevel                int                      `json:"max_level"`
	ManaCost                int                      `json:"mana_cost"`
	LearnCost               characterSkillCost       `json:"learn_cost"`
	UpgradeCosts            []characterSkillCost     `json:"upgrade_costs,omitempty"`
	Shape                   string                   `json:"shape,omitempty"`
	RangeM                  float64                  `json:"range_m,omitempty"`
	HalfAngleDeg            float64                  `json:"half_angle_deg,omitempty"`
	LineWidthM              float64                  `json:"line_width_m,omitempty"`
	MinRangeM               float64                  `json:"min_range_m,omitempty"`
	CastTicks               int                      `json:"cast_ticks,omitempty"`
	ImpactTicks             int                      `json:"impact_ticks,omitempty"`
	CooldownTicks           int                      `json:"cooldown_ticks,omitempty"`
	DamagePercent           int                      `json:"damage_percent,omitempty"`
	DamagePerLevel          int                      `json:"damage_per_level,omitempty"`
	ArmorPenPercent         int                      `json:"armor_pen_percent,omitempty"`
	FarBonusPercent         int                      `json:"far_bonus_percent,omitempty"`
	FarDistanceM            float64                  `json:"far_distance_m,omitempty"`
	ExecuteThresholdPercent int                      `json:"execute_threshold_percent,omitempty"`
	ExecuteBonusPercent     int                      `json:"execute_bonus_percent,omitempty"`
	DashDistanceM           float64                  `json:"dash_distance_m,omitempty"`
	DashHitRadiusM          float64                  `json:"dash_hit_radius_m,omitempty"`
	ImbueBonusPercent       int                      `json:"imbue_bonus_percent,omitempty"`
	ImbueBonusPerLevel      int                      `json:"imbue_bonus_per_level,omitempty"`
	ImbueRadiusM            float64                  `json:"imbue_radius_m,omitempty"`
	ImbueSplashPercent      int                      `json:"imbue_splash_percent,omitempty"`
	BreakValue              int                      `json:"break_value,omitempty"`
	SelfBuff                string                   `json:"self_buff,omitempty"`
	TargetBuff              string                   `json:"target_buff,omitempty"`
	PassiveBonus            map[string]int           `json:"passive_bonus,omitempty"`
	Proc                    *characterSkillProcRules `json:"proc,omitempty"`
}

type characterBuffRules struct {
	Kind          string         `json:"kind"`
	DurationTicks int            `json:"duration_ticks"`
	Control       string         `json:"control,omitempty"`
	Effects       map[string]int `json:"effects"`
}

type characterTitleCondition struct {
	Kind  string `json:"kind"`
	Level int    `json:"level,omitempty"`
	Quest string `json:"quest,omitempty"`
}

type characterTitleRules struct {
	DisplayName string                  `json:"display_name"`
	Condition   characterTitleCondition `json:"condition"`
}

type characterTalentNode struct {
	Branch      string         `json:"branch"`
	DisplayName string         `json:"display_name"`
	Tier        int            `json:"tier"`
	LevelReq    int            `json:"level_req"`
	MaxRank     int            `json:"max_rank"`
	Requires    []string       `json:"requires,omitempty"`
	Bonuses     map[string]int `json:"bonuses"`
}

type characterTalentTree struct {
	Branches []string                       `json:"branches"`
	Nodes    map[string]characterTalentNode `json:"nodes"`
}

type characterGuildRules struct {
	DisplayName string         `json:"display_name"`
	Bonuses     map[string]int `json:"bonuses"`
}

type characterArtifactRules struct {
	DisplayName   string `json:"display_name"`
	Effect        string `json:"effect"`
	UnlockLevel   int    `json:"unlock_level"`
	CooldownTicks int    `json:"cooldown_ticks"`
}

// characterRules is the compiled authoritative character catalog shared by
// every map instance. The public client bundle adds presentation metadata that
// the server intentionally ignores.
type characterRules struct {
	ID        string                            `json:"id"`
	Rules     characterRuleValues               `json:"rules"`
	Skills    map[string]characterSkillRules    `json:"skills"`
	Buffs     map[string]characterBuffRules     `json:"buffs"`
	Titles    map[string]characterTitleRules    `json:"titles"`
	Talents   characterTalentTree               `json:"talents"`
	Guilds    map[string]characterGuildRules    `json:"guilds"`
	Artifacts map[string]characterArtifactRules `json:"artifacts"`
}

func validCharacterBuffID(id string) bool {
	if !strings.HasPrefix(id, "buff.") && !strings.HasPrefix(id, "debuff.") {
		return false
	}
	if len(id) > 70 {
		return false
	}
	for _, char := range id {
		if (char >= 'a' && char <= 'z') || (char >= '0' && char <= '9') || char == '.' || char == '_' {
			continue
		}
		return false
	}
	return true
}

func validCharacterElement(element string) bool {
	switch element {
	case "", "physical", "fire", "frost", "shadow":
		return true
	default:
		return false
	}
}

func validateCharacterRules(c *characterRules) error {
	if c == nil {
		return nil
	}
	if c.ID == "" || c.Rules.QuickbarSlots < 1 || c.Rules.QuickbarSlots > 6 {
		return fmt.Errorf("character rules have an invalid id or quickbar slot count")
	}
	rules := c.Rules
	if rules.BaseMana < 0 || rules.BaseMana > 10000 || rules.ManaPerLevel < 0 || rules.ManaPerLevel > 1000 ||
		rules.BaseManaRegen < 0 || rules.BaseManaRegen > 1000 ||
		rules.SkillPointsInitial < 0 || rules.SkillPointsInitial > 100 ||
		rules.SkillPointsPerLevel < 0 || rules.SkillPointsPerLevel > 100 ||
		rules.TalentPointsPerLevel < 0 || rules.TalentPointsPerLevel > 100 ||
		rules.TalentResetGold < 0 || rules.TalentResetGold > 1000000 ||
		rules.PKKillValue < 0 || rules.PKKillValue > 1000 ||
		rules.PKDecayTicks < 1 || rules.PKDecayTicks > 100000 ||
		rules.ArtifactCooldown < 0 || rules.ArtifactCooldown > 100000 ||
		rules.PvPDamageCoefficient < 1 || rules.PvPDamageCoefficient > 100 ||
		rules.BasicAttackBreak < 0 || rules.BasicAttackBreak > 100 ||
		rules.BreakVulnerabilityPct < 0 || rules.BreakVulnerabilityPct > 200 ||
		rules.MonsterPoiseNormal < 1 || rules.MonsterPoiseNormal > 10000 ||
		rules.MonsterPoiseBoss < 1 || rules.MonsterPoiseBoss > 10000 ||
		rules.MonsterStaggerTicks < 1 || rules.MonsterStaggerTicks > 400 ||
		rules.BossStaggerTicks < 1 || rules.BossStaggerTicks > 400 ||
		rules.PlayerPoiseMax < 1 || rules.PlayerPoiseMax > 10000 ||
		rules.PlayerStaggerTicks < 1 || rules.PlayerStaggerTicks > 400 ||
		rules.PlayerBreakImmunity < 0 || rules.PlayerBreakImmunity > 2400 ||
		rules.BreakDecayDelayTicks < 0 || rules.BreakDecayDelayTicks > 1200 ||
		rules.BreakDecayStepTicks < 1 || rules.BreakDecayStepTicks > 1200 ||
		rules.BreakDecayAmount < 0 || rules.BreakDecayAmount > 1000 ||
		rules.BaseMoonlightMax < 0 || rules.BaseMoonlightMax > 1000 ||
		rules.MoonlightGainAttack < 0 || rules.MoonlightGainAttack > 100 ||
		rules.MoonlightGainSkill < 0 || rules.MoonlightGainSkill > 100 ||
		rules.MoonlightGainBreak < 0 || rules.MoonlightGainBreak > 100 ||
		rules.MoonlightGainKill < 0 || rules.MoonlightGainKill > 100 ||
		rules.MoonlightGainDodge < 0 || rules.MoonlightGainDodge > 100 ||
		rules.MoonlightCostMin < 1 || rules.MoonlightCostMin > 1000 ||
		rules.MoonlightBurstPercent < 0 || rules.MoonlightBurstPercent > 1000 ||
		math.IsNaN(rules.MoonlightBurstRadiusM) || math.IsInf(rules.MoonlightBurstRadiusM, 0) ||
		rules.MoonlightBurstRadiusM < 0.5 || rules.MoonlightBurstRadiusM > 8.0 ||
		rules.MoonlightDecayDelay < 0 || rules.MoonlightDecayDelay > 2400 ||
		rules.MoonlightDecayStep < 1 || rules.MoonlightDecayStep > 1200 ||
		rules.MoonlightDecayAmount < 0 || rules.MoonlightDecayAmount > 100 {
		return fmt.Errorf("character rules %s have out-of-range values", c.ID)
	}
	for key, cap := range rules.Caps {
		if !validCharacterStat(key) || cap < 0 || cap > 10000 {
			return fmt.Errorf("character rules %s have an invalid cap %s", c.ID, key)
		}
	}
	if len(c.Skills) == 0 {
		return fmt.Errorf("character rules %s have no skills", c.ID)
	}
	imbueBuffs := make(map[string]string)
	for id, skill := range c.Skills {
		if id != skill.ID || !validActionID(id) || skill.DisplayName == "" ||
			(skill.Kind != characterKindActive && skill.Kind != characterKindPassive) ||
			skill.LevelReq < 1 || skill.LevelReq > 50 || skill.MaxLevel < 1 || skill.MaxLevel > 20 ||
			skill.ManaCost < 0 || skill.ManaCost > 1000 ||
			skill.LearnCost.Points < 0 || skill.LearnCost.Gold < 0 ||
			len(skill.UpgradeCosts) != skill.MaxLevel-1 || !validCharacterElement(skill.Element) {
			return fmt.Errorf("character rules %s have an invalid skill %s", c.ID, id)
		}
		for _, cost := range skill.UpgradeCosts {
			if cost.Points < 0 || cost.Points > 10 || cost.Gold < 0 || cost.Gold > 1000000 {
				return fmt.Errorf("character rules %s skill %s has an invalid upgrade cost", c.ID, id)
			}
		}
		if skill.LearnCost.Points > 10 || skill.LearnCost.Gold > 1000000 {
			return fmt.Errorf("character rules %s skill %s has an invalid learn cost", c.ID, id)
		}
		if skill.Kind == characterKindPassive {
			if skill.Effect != "" || skill.SelfBuff != "" || skill.TargetBuff != "" ||
				skill.DamagePercent != 0 || skill.DamagePerLevel != 0 || skill.RangeM != 0 ||
				skill.HalfAngleDeg != 0 || skill.LineWidthM != 0 || skill.MinRangeM != 0 ||
				skill.CastTicks != 0 || skill.ImpactTicks != 0 || skill.CooldownTicks != 0 ||
				skill.Shape != "" || skill.ArmorPenPercent != 0 || skill.FarBonusPercent != 0 ||
				skill.FarDistanceM != 0 || skill.ExecuteThresholdPercent != 0 ||
				skill.ExecuteBonusPercent != 0 || skill.DashDistanceM != 0 || skill.DashHitRadiusM != 0 ||
				skill.ImbueBonusPercent != 0 || skill.ImbueBonusPerLevel != 0 ||
				skill.ImbueRadiusM != 0 || skill.ImbueSplashPercent != 0 {
				return fmt.Errorf("character rules %s passive skill %s has active fields", c.ID, id)
			}
			if skill.BreakValue < 0 || skill.BreakValue > 100 {
				return fmt.Errorf("character rules %s passive skill %s has invalid break value", c.ID, id)
			}
			if len(skill.PassiveBonus) == 0 && skill.Proc == nil {
				return fmt.Errorf("character rules %s passive skill %s needs passive_bonus or proc", c.ID, id)
			}
			for stat, value := range skill.PassiveBonus {
				if !validCharacterStat(stat) || value == 0 || value < -5000 || value > 5000 {
					return fmt.Errorf("character rules %s passive skill %s has invalid bonus %s", c.ID, id, stat)
				}
			}
			if skill.Proc != nil {
				proc := skill.Proc
				if proc.Trigger != "basic_attack" || proc.ChancePercent < 1 || proc.ChancePercent > 100 ||
					proc.ChancePerLevel < 0 || proc.ChancePerLevel > 50 ||
					proc.DamagePercent < 10 || proc.DamagePercent > 300 ||
					proc.DamagePerLevel < 0 || proc.DamagePerLevel > 100 ||
					proc.PityMisses < 0 || proc.PityMisses > 20 ||
					!validCharacterElement(proc.Element) {
					return fmt.Errorf("character rules %s passive skill %s has invalid proc", c.ID, id)
				}
			}
			continue
		}
		if len(skill.PassiveBonus) != 0 || skill.Proc != nil {
			return fmt.Errorf("character rules %s active skill %s has passive fields", c.ID, id)
		}
		effect := skill.Effect
		if effect != characterEffectDamage && effect != characterEffectBuff && effect != characterEffectImbue &&
			effect != characterEffectDash && effect != characterEffectToggle {
			return fmt.Errorf("character rules %s active skill %s has invalid effect", c.ID, id)
		}
		if skill.SelfBuff != "" {
			if _, ok := c.Buffs[skill.SelfBuff]; !ok {
				return fmt.Errorf("character rules %s skill %s references unknown buff %s", c.ID, id, skill.SelfBuff)
			}
		}
		if skill.TargetBuff != "" {
			buff, ok := c.Buffs[skill.TargetBuff]
			if !ok || buff.Kind != "debuff" {
				return fmt.Errorf("character rules %s skill %s references invalid target buff %s", c.ID, id, skill.TargetBuff)
			}
		}
		if skill.ArmorPenPercent < 0 || skill.ArmorPenPercent > 100 || skill.BreakValue < 0 || skill.BreakValue > 100 ||
			skill.FarBonusPercent < 0 || skill.FarBonusPercent > 100 ||
			math.IsNaN(skill.FarDistanceM) || math.IsInf(skill.FarDistanceM, 0) ||
			skill.FarDistanceM < 0 || skill.FarDistanceM > 5 ||
			(skill.FarBonusPercent > 0) != (skill.FarDistanceM > 0) ||
			skill.ExecuteThresholdPercent < 0 || skill.ExecuteThresholdPercent > 99 ||
			skill.ExecuteBonusPercent < 0 || skill.ExecuteBonusPercent > 200 ||
			(skill.ExecuteThresholdPercent > 0) != (skill.ExecuteBonusPercent > 0) ||
			math.IsNaN(skill.MinRangeM) || math.IsInf(skill.MinRangeM, 0) ||
			skill.MinRangeM < 0 || skill.MinRangeM > 3 {
			return fmt.Errorf("character rules %s skill %s has invalid modifiers", c.ID, id)
		}
		if effect == characterEffectToggle {
			if skill.SelfBuff == "" {
				return fmt.Errorf("character rules %s toggle skill %s lacks a self buff", c.ID, id)
			}
			if buff, ok := c.Buffs[skill.SelfBuff]; !ok || buff.Kind != "buff" {
				return fmt.Errorf("character rules %s toggle skill %s must reference a buff", c.ID, id)
			}
			if skill.RangeM != 0 || skill.HalfAngleDeg != 0 || skill.LineWidthM != 0 || skill.MinRangeM != 0 ||
				skill.CastTicks != 0 || skill.ImpactTicks != 0 || skill.CooldownTicks != 0 ||
				skill.DamagePercent != 0 || skill.DamagePerLevel != 0 || skill.Shape != "" ||
				skill.ArmorPenPercent != 0 || skill.FarBonusPercent != 0 || skill.FarDistanceM != 0 ||
				skill.ExecuteThresholdPercent != 0 || skill.ExecuteBonusPercent != 0 ||
				skill.DashDistanceM != 0 || skill.DashHitRadiusM != 0 ||
				skill.ImbueBonusPercent != 0 || skill.ImbueBonusPerLevel != 0 ||
				skill.ImbueRadiusM != 0 || skill.ImbueSplashPercent != 0 || skill.TargetBuff != "" || skill.BreakValue != 0 {
				return fmt.Errorf("character rules %s toggle skill %s has active fields", c.ID, id)
			}
			continue
		}
		if skillAttachesToAttack(skill) {
			if skill.CastTicks != 0 || skill.ImpactTicks != 0 {
				return fmt.Errorf("character rules %s attack skill %s must not define cast_ticks or impact_ticks", c.ID, id)
			}
		} else if skill.CastTicks < 6 || skill.CastTicks > 60 ||
			skill.ImpactTicks < 1 || skill.ImpactTicks >= skill.CastTicks {
			return fmt.Errorf("character rules %s skill %s has invalid cast geometry or timings", c.ID, id)
		}
		if skill.CooldownTicks < 20 || skill.CooldownTicks > 1200 ||
			skill.DamagePerLevel < 0 || skill.DamagePerLevel > 200 {
			return fmt.Errorf("character rules %s skill %s has invalid cast geometry or timings", c.ID, id)
		}
		if effect != characterEffectImbue && (math.IsNaN(skill.RangeM) || math.IsInf(skill.RangeM, 0) ||
			skill.RangeM < 1.2 || skill.RangeM > 6.0) {
			return fmt.Errorf("character rules %s skill %s has invalid range", c.ID, id)
		}
		switch effect {
		case characterEffectDamage:
			if skill.DamagePercent < 50 || skill.DamagePercent > 300 {
				return fmt.Errorf("character rules %s damage skill %s has invalid damage rules", c.ID, id)
			}
			shape := skill.Shape
			if shape == "" {
				shape = characterShapeCone
			}
			if shape == characterShapeCone {
				if math.IsNaN(skill.HalfAngleDeg) || math.IsInf(skill.HalfAngleDeg, 0) ||
					skill.HalfAngleDeg < 30 || skill.HalfAngleDeg > 180 {
					return fmt.Errorf("character rules %s skill %s has invalid cone angle", c.ID, id)
				}
			} else if shape == characterShapeLine {
				if math.IsNaN(skill.LineWidthM) || math.IsInf(skill.LineWidthM, 0) ||
					skill.LineWidthM < 0.4 || skill.LineWidthM > 2.5 {
					return fmt.Errorf("character rules %s skill %s has invalid line width", c.ID, id)
				}
				if skill.HalfAngleDeg != 0 && (math.IsNaN(skill.HalfAngleDeg) || skill.HalfAngleDeg < 30 || skill.HalfAngleDeg > 180) {
					return fmt.Errorf("character rules %s skill %s has invalid display angle", c.ID, id)
				}
			} else {
				return fmt.Errorf("character rules %s damage skill %s has invalid shape", c.ID, id)
			}
			if skill.DashDistanceM != 0 || skill.DashHitRadiusM != 0 || skill.ImbueBonusPercent != 0 ||
				skill.ImbueBonusPerLevel != 0 || skill.ImbueRadiusM != 0 || skill.ImbueSplashPercent != 0 {
				return fmt.Errorf("character rules %s damage skill %s has foreign effect fields", c.ID, id)
			}
		case characterEffectBuff:
			if skill.SelfBuff == "" {
				return fmt.Errorf("character rules %s buff skill %s lacks a self buff", c.ID, id)
			}
			if math.IsNaN(skill.HalfAngleDeg) || math.IsInf(skill.HalfAngleDeg, 0) ||
				skill.HalfAngleDeg < 30 || skill.HalfAngleDeg > 180 {
				return fmt.Errorf("character rules %s buff skill %s has invalid angle", c.ID, id)
			}
			if skill.DamagePercent != 0 || skill.DamagePerLevel != 0 || skill.TargetBuff != "" ||
				skill.DashDistanceM != 0 || skill.DashHitRadiusM != 0 || skill.ImbueBonusPercent != 0 ||
				skill.ImbueBonusPerLevel != 0 || skill.ImbueRadiusM != 0 || skill.ImbueSplashPercent != 0 {
				return fmt.Errorf("character rules %s buff skill %s has invalid fields", c.ID, id)
			}
		case characterEffectImbue:
			if skill.SelfBuff == "" {
				return fmt.Errorf("character rules %s imbue skill %s lacks a self buff", c.ID, id)
			}
			if previous, exists := imbueBuffs[skill.SelfBuff]; exists {
				return fmt.Errorf("character rules %s imbue skill %s reuses buff %s from %s", c.ID, id, skill.SelfBuff, previous)
			}
			imbueBuffs[skill.SelfBuff] = id
			if skill.ImbueBonusPercent < 10 || skill.ImbueBonusPercent > 300 ||
				skill.ImbueBonusPerLevel < 0 || skill.ImbueBonusPerLevel > 100 ||
				math.IsNaN(skill.ImbueRadiusM) || math.IsInf(skill.ImbueRadiusM, 0) ||
				skill.ImbueRadiusM < 0.5 || skill.ImbueRadiusM > 4.0 ||
				skill.ImbueSplashPercent < 0 || skill.ImbueSplashPercent > 100 {
				return fmt.Errorf("character rules %s imbue skill %s has invalid imbue rules", c.ID, id)
			}
			if skill.DamagePercent != 0 || skill.DamagePerLevel != 0 || skill.RangeM != 0 ||
				skill.HalfAngleDeg != 0 || skill.LineWidthM != 0 || skill.MinRangeM != 0 || skill.TargetBuff != "" ||
				skill.Shape != "" || skill.DashDistanceM != 0 || skill.DashHitRadiusM != 0 ||
				skill.ArmorPenPercent != 0 || skill.FarBonusPercent != 0 || skill.FarDistanceM != 0 ||
				skill.ExecuteThresholdPercent != 0 || skill.ExecuteBonusPercent != 0 {
				return fmt.Errorf("character rules %s imbue skill %s has foreign fields", c.ID, id)
			}
		case characterEffectDash:
			if skill.Shape != characterShapeDash {
				return fmt.Errorf("character rules %s dash skill %s must use shape dash", c.ID, id)
			}
			if skill.DamagePercent < 50 || skill.DamagePercent > 300 ||
				math.IsNaN(skill.DashDistanceM) || math.IsInf(skill.DashDistanceM, 0) ||
				skill.DashDistanceM < 1.0 || skill.DashDistanceM > 5.0 ||
				math.IsNaN(skill.DashHitRadiusM) || math.IsInf(skill.DashHitRadiusM, 0) ||
				skill.DashHitRadiusM < 0.5 || skill.DashHitRadiusM > 3.0 {
				return fmt.Errorf("character rules %s dash skill %s has invalid dash rules", c.ID, id)
			}
			if skill.SelfBuff != "" || skill.HalfAngleDeg != 0 || skill.LineWidthM != 0 ||
				skill.ImbueBonusPercent != 0 || skill.ImbueBonusPerLevel != 0 ||
				skill.ImbueRadiusM != 0 || skill.ImbueSplashPercent != 0 {
				return fmt.Errorf("character rules %s dash skill %s has foreign fields", c.ID, id)
			}
		}
	}
	if len(c.Buffs) == 0 {
		return fmt.Errorf("character rules %s have no buffs", c.ID)
	}
	for id, buff := range c.Buffs {
		if !validCharacterBuffID(id) || (buff.Kind != "buff" && buff.Kind != "debuff") ||
			(buff.Kind == "buff" && !strings.HasPrefix(id, "buff.")) ||
			(buff.Kind == "debuff" && !strings.HasPrefix(id, "debuff.")) ||
			buff.DurationTicks < 1 || buff.DurationTicks > 100000 || len(buff.Effects) == 0 {
			return fmt.Errorf("character rules %s have an invalid buff %s", c.ID, id)
		}
		if buff.Control != "" && (buff.Control != buffControlStun || buff.Kind != "debuff") {
			return fmt.Errorf("character rules %s buff %s has an invalid control %s", c.ID, id, buff.Control)
		}
		for stat, value := range buff.Effects {
			if !validCharacterStat(stat) || value == 0 || value < -5000 || value > 5000 ||
				(buff.Kind == "debuff" && value > 0) {
				return fmt.Errorf("character rules %s buff %s has an invalid effect %s", c.ID, id, stat)
			}
		}
	}
	for id, title := range c.Titles {
		if !validActionID(id) || title.DisplayName == "" {
			return fmt.Errorf("character rules %s have an invalid title %s", c.ID, id)
		}
		switch title.Condition.Kind {
		case "always":
		case "level":
			if title.Condition.Level < 1 || title.Condition.Level > 50 {
				return fmt.Errorf("character rules %s title %s has an invalid level", c.ID, id)
			}
		case "quest":
			if !validActionID(title.Condition.Quest) {
				return fmt.Errorf("character rules %s title %s has an invalid quest", c.ID, id)
			}
		default:
			return fmt.Errorf("character rules %s title %s has an invalid condition", c.ID, id)
		}
	}
	if _, ok := c.Titles[rules.StartingTitle]; !ok {
		return fmt.Errorf("character rules %s starting title is missing", c.ID)
	}
	if start, ok := c.Titles[rules.StartingTitle]; !ok || start.Condition.Kind != "always" {
		return fmt.Errorf("character rules %s starting title must always be available", c.ID)
	}
	if _, ok := c.Skills[rules.StartingSkill]; !ok {
		return fmt.Errorf("character rules %s starting skill is missing", c.ID)
	}
	if start := c.Skills[rules.StartingSkill]; start.Kind != characterKindActive || start.LevelReq != 1 {
		return fmt.Errorf("character rules %s starting skill must be a level-1 active skill", c.ID)
	}
	branches := make(map[string]bool, len(c.Talents.Branches))
	if len(c.Talents.Branches) != 3 {
		return fmt.Errorf("character rules %s must declare three talent branches", c.ID)
	}
	for _, branch := range c.Talents.Branches {
		if branch == "" || branches[branch] {
			return fmt.Errorf("character rules %s have an invalid talent branch", c.ID)
		}
		branches[branch] = true
	}
	if len(c.Talents.Nodes) == 0 {
		return fmt.Errorf("character rules %s have no talents", c.ID)
	}
	for id, node := range c.Talents.Nodes {
		if !validActionID(id) || node.DisplayName == "" || !branches[node.Branch] ||
			node.Tier < 1 || node.Tier > 5 || node.LevelReq < 1 || node.LevelReq > 50 ||
			node.MaxRank < 1 || node.MaxRank > 10 || len(node.Bonuses) == 0 {
			return fmt.Errorf("character rules %s have an invalid talent %s", c.ID, id)
		}
		for stat, value := range node.Bonuses {
			if !validCharacterStat(stat) || value == 0 || value < -5000 || value > 5000 {
				return fmt.Errorf("character rules %s talent %s has an invalid bonus %s", c.ID, id, stat)
			}
		}
		for _, req := range node.Requires {
			parent, ok := c.Talents.Nodes[req]
			if !ok || req == id || parent.Branch != node.Branch || parent.Tier >= node.Tier {
				return fmt.Errorf("character rules %s talent %s has an invalid prerequisite %s", c.ID, id, req)
			}
		}
	}
	for id, guild := range c.Guilds {
		if !validActionID(id) || guild.DisplayName == "" || len(guild.Bonuses) == 0 {
			return fmt.Errorf("character rules %s have an invalid guild %s", c.ID, id)
		}
		for stat, value := range guild.Bonuses {
			if !validCharacterStat(stat) || value <= 0 || value > 5000 {
				return fmt.Errorf("character rules %s guild %s has an invalid bonus %s", c.ID, id, stat)
			}
		}
	}
	for id, artifact := range c.Artifacts {
		if !validActionID(id) || artifact.DisplayName == "" || artifact.Effect != "lethal_guard" ||
			artifact.UnlockLevel < 1 || artifact.UnlockLevel > 50 ||
			artifact.CooldownTicks < 1 || artifact.CooldownTicks > 100000 {
			return fmt.Errorf("character rules %s have an invalid artifact %s", c.ID, id)
		}
	}
	return nil
}

// characterStats is the single computed result for every stat consumer. Values
// holds clamped final values keyed by catalog key; Breakdown holds the
// pre-clamp contribution per source so the client can explain every number.
type characterStats struct {
	Attack    int
	Defense   int
	MaxHP     int
	MaxMP     int
	Values    map[string]int
	Breakdown map[string]map[string]int
}

func (s characterStats) value(key string) int {
	if s.Values == nil {
		return 0
	}
	return s.Values[key]
}

func damageReductionPercent(defense int) float64 {
	if defense <= 0 {
		return 0
	}
	return 100.0 * float64(defense) / float64(100+defense)
}

func (g *growth) hasCharacter() bool {
	return g != nil && g.profile != nil && g.character != nil
}

func (g *growth) calculateStats(p *player) characterStats {
	if g == nil || g.profile == nil || p == nil {
		return characterStats{Values: map[string]int{}, Breakdown: map[string]map[string]int{}}
	}
	progress := g.ensureProgress(p)
	out := characterStats{Values: make(map[string]int, len(characterAdditiveStats)), Breakdown: make(map[string]map[string]int)}
	add := func(source, stat string, amount int) {
		if amount == 0 || !validCharacterStat(stat) {
			return
		}
		if out.Breakdown[stat] == nil {
			out.Breakdown[stat] = make(map[string]int)
		}
		out.Breakdown[stat][source] += amount
		out.Values[stat] += amount
	}
	baseAttack := g.profile.Player.BaseAttack
	attackPerLevel := g.profile.Player.AttackPerLevel
	baseHP := g.profile.Player.BaseMaxHP
	hpPerLevel := g.profile.Player.MaxHPPerLevel
	add(sourceBase, "attack", baseAttack)
	add(sourceLevel, "attack", (progress.level-1)*attackPerLevel)
	add(sourceBase, "max_hp", baseHP)
	add(sourceLevel, "max_hp", (progress.level-1)*hpPerLevel)
	if g.hasCharacter() {
		rules := g.character.Rules
		add(sourceBase, "max_mp", rules.BaseMana)
		add(sourceLevel, "max_mp", (progress.level-1)*rules.ManaPerLevel)
		add(sourceBase, "mana_regen", rules.BaseManaRegen)
		add(sourceBase, "crit_damage", baseCritDamage)
		add(sourceBase, "moonlight_max", rules.BaseMoonlightMax)
	}
	keys := make([]string, 0, len(progress.equipment))
	for key := range progress.equipment {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	for _, key := range keys {
		instance := progress.equipment[key]
		if instance == "" {
			continue
		}
		owned, ok := g.ownedItemForInstance(progress, instance)
		if !ok {
			continue
		}
		item, ok := g.profile.Items[owned.Item]
		if !ok || itemKindOf(item) != kindEquipment {
			continue
		}
		add(sourceEquip, "attack", item.AttackBonus)
		add(sourceEquip, "defense", item.DefenseBonus)
		add(sourceEquip, "max_hp", item.MaxHPBonus)
		attack, defense, maxHP := g.enhancedBonuses(item, owned.Enhance)
		add(sourceEnhance, "attack", attack-item.AttackBonus)
		add(sourceEnhance, "defense", defense-item.DefenseBonus)
		add(sourceEnhance, "max_hp", maxHP-item.MaxHPBonus)
		for _, affix := range owned.Affixes {
			add(sourceAffix, affix.Stat, affix.Value)
		}
	}
	setStats, _ := g.setBonuses(progress)
	setKeys := make([]string, 0, len(setStats))
	for stat := range setStats {
		setKeys = append(setKeys, stat)
	}
	sort.Strings(setKeys)
	for _, stat := range setKeys {
		add(sourceSet, stat, setStats[stat])
	}
	if g.hasCharacter() {
		skillIDs := make([]string, 0, len(progress.skills))
		for id := range progress.skills {
			skillIDs = append(skillIDs, id)
		}
		sort.Strings(skillIDs)
		for _, id := range skillIDs {
			level := progress.skills[id]
			skill, ok := g.character.Skills[id]
			if !ok || skill.Kind != characterKindPassive || level < 1 {
				continue
			}
			stats := make([]string, 0, len(skill.PassiveBonus))
			for stat := range skill.PassiveBonus {
				stats = append(stats, stat)
			}
			sort.Strings(stats)
			for _, stat := range stats {
				add(sourcePassive, stat, skill.PassiveBonus[stat]*level)
			}
		}
		talentIDs := make([]string, 0, len(progress.talents))
		for id := range progress.talents {
			talentIDs = append(talentIDs, id)
		}
		sort.Strings(talentIDs)
		for _, id := range talentIDs {
			rank := progress.talents[id]
			node, ok := g.character.Talents.Nodes[id]
			if !ok || rank < 1 {
				continue
			}
			stats := make([]string, 0, len(node.Bonuses))
			for stat := range node.Bonuses {
				stats = append(stats, stat)
			}
			sort.Strings(stats)
			for _, stat := range stats {
				add(sourceTalent, stat, node.Bonuses[stat]*rank)
			}
		}
		if p.fighter != nil && len(p.fighter.buffs) > 0 {
			buffIDs := make([]string, 0, len(p.fighter.buffs))
			for id := range p.fighter.buffs {
				buffIDs = append(buffIDs, id)
			}
			sort.Strings(buffIDs)
			for _, id := range buffIDs {
				buff, ok := g.character.Buffs[id]
				if !ok || p.fighter.buffs[id] <= 0 {
					continue
				}
				stats := make([]string, 0, len(buff.Effects))
				for stat := range buff.Effects {
					stats = append(stats, stat)
				}
				sort.Strings(stats)
				for _, stat := range stats {
					add(sourceBuff, stat, buff.Effects[stat])
				}
			}
		}
		if len(progress.toggles) > 0 {
			toggleIDs := make([]string, 0, len(progress.toggles))
			for id, enabled := range progress.toggles {
				if enabled {
					toggleIDs = append(toggleIDs, id)
				}
			}
			sort.Strings(toggleIDs)
			for _, id := range toggleIDs {
				skill, ok := g.character.Skills[id]
				if !ok || skill.Effect != characterEffectToggle || skill.SelfBuff == "" {
					continue
				}
				buff, ok := g.character.Buffs[skill.SelfBuff]
				if !ok {
					continue
				}
				stats := make([]string, 0, len(buff.Effects))
				for stat := range buff.Effects {
					stats = append(stats, stat)
				}
				sort.Strings(stats)
				for _, stat := range stats {
					add(sourceBuff, stat, buff.Effects[stat])
				}
			}
		}
		if progress.guild != "" {
			if guild, ok := g.character.Guilds[progress.guild]; ok {
				stats := make([]string, 0, len(guild.Bonuses))
				for stat := range guild.Bonuses {
					stats = append(stats, stat)
				}
				sort.Strings(stats)
				for _, stat := range stats {
					add(sourceGuild, stat, guild.Bonuses[stat])
				}
			}
		}
	}
	for _, stat := range characterAdditiveStats {
		value := out.Values[stat]
		if g.hasCharacter() {
			if cap, ok := g.character.Rules.Caps[stat]; ok && value > cap {
				value = cap
			}
		}
		if minimum, ok := characterStatMinimums[stat]; ok && value < minimum {
			value = minimum
		}
		if stat != "move_speed" && stat != "crit_damage" && stat != "mana_regen" && value < 0 {
			value = 0
		}
		out.Values[stat] = value
	}
	out.Attack = out.Values["attack"]
	out.Defense = out.Values["defense"]
	out.MaxHP = out.Values["max_hp"]
	out.MaxMP = out.Values["max_mp"]
	out.Values["defense_reduction"] = int(math.Round(damageReductionPercent(out.Defense)))
	out.Values["effective_hp"] = effectiveHP(out.MaxHP, out.Defense, out.Values["damage_reduction"])
	return out
}

// effectiveHP is the derived 有效生命 readout: max HP divided by every layer of
// direct mitigation the character currently has (defense and 免伤).
func effectiveHP(maxHP, defense, reductionPercent int) int {
	if maxHP <= 0 {
		return 0
	}
	keep := 1.0 - damageReductionPercent(defense)/100.0
	if reductionPercent > 0 {
		reduction := min(reductionPercent, 90)
		keep *= 1.0 - float64(reduction)/100.0
	}
	if keep <= 0.01 {
		keep = 0.01
	}
	return int(math.Round(float64(maxHP) / keep))
}

func (g *growth) characterStatsFor(p *player) characterStats {
	return g.calculateStats(p)
}

func (g *growth) stats(p *player) playerStats {
	calculated := g.calculateStats(p)
	return playerStats{Attack: calculated.Attack, Defense: calculated.Defense, MaxHP: calculated.MaxHP, MaxMP: calculated.MaxMP}
}

func (g *growth) maxHP(p *player) int {
	if g == nil || g.profile == nil || p == nil {
		return 0
	}
	return g.calculateStats(p).MaxHP
}

func (g *growth) maxMP(p *player) int {
	if g == nil || g.profile == nil || p == nil {
		return 0
	}
	return g.calculateStats(p).MaxMP
}

func (g *growth) attack(p *player) int {
	if g == nil || g.profile == nil || p == nil {
		return 0
	}
	return g.calculateStats(p).Attack
}

func (g *growth) defense(p *player) int {
	if g == nil || p == nil {
		return 0
	}
	return g.calculateStats(p).Defense
}

func (g *growth) initCharacterProgress(progress *progressState) {
	if g == nil || g.character == nil || progress == nil || progress.characterInitialized {
		return
	}
	rules := g.character.Rules
	progress.characterInitialized = true
	progress.skills = map[string]int{}
	if rules.StartingSkill != "" {
		progress.skills[rules.StartingSkill] = 1
	}
	progress.skillPoints = rules.SkillPointsInitial
	progress.quickbar = make([]string, rules.QuickbarSlots)
	if rules.StartingSkill != "" && rules.QuickbarSlots > 0 {
		progress.quickbar[0] = rules.StartingSkill
	}
	progress.titles = []string{}
	if rules.StartingTitle != "" {
		progress.titles = []string{rules.StartingTitle}
	}
	progress.title = rules.StartingTitle
	progress.talents = map[string]int{}
	progress.fashion = map[string]string{}
	progress.fashionShow = true
	progress.pkMode = pkModePeace
	progress.toggles = map[string]bool{}
}

func copyIntMap(source map[string]int) map[string]int {
	if len(source) == 0 {
		return nil
	}
	out := make(map[string]int, len(source))
	for key, value := range source {
		out[key] = value
	}
	return out
}

func copyBoolMap(source map[string]bool) map[string]bool {
	if len(source) == 0 {
		return nil
	}
	out := make(map[string]bool, len(source))
	for key, value := range source {
		if value {
			out[key] = true
		}
	}
	if len(out) == 0 {
		return nil
	}
	return out
}

func copyStringMap(source map[string]string) map[string]string {
	if len(source) == 0 {
		return nil
	}
	out := make(map[string]string, len(source))
	for key, value := range source {
		out[key] = value
	}
	return out
}

func (g *growth) totalTalentPoints(level int) int {
	if !g.hasCharacter() {
		return 0
	}
	return level * g.character.Rules.TalentPointsPerLevel
}

func (g *growth) spentTalentPoints(talents map[string]int) int {
	total := 0
	for _, rank := range talents {
		total += rank
	}
	return total
}

func (g *growth) talentPointsAvailable(progress *progressState) int {
	available := g.totalTalentPoints(progress.level) - g.spentTalentPoints(progress.talents)
	if available < 0 {
		return 0
	}
	return available
}

func (g *growth) titleConditionMet(p *player, progress *progressState, title characterTitleRules) bool {
	switch title.Condition.Kind {
	case "always":
		return true
	case "level":
		return progress.level >= title.Condition.Level
	case "quest":
		if p == nil || p.questState == nil {
			return false
		}
		record, ok := p.questState[title.Condition.Quest]
		return ok && record.Status == questStatusCompleted
	default:
		return false
	}
}

// reconcileTitles unlocks every condition-met title. Used silently after restore
// and with event emission after level-ups and quest turn-ins.
func (g *growth) reconcileTitles(w *instance, p *player, emit bool) {
	if !g.hasCharacter() || p == nil {
		return
	}
	progress := g.ensureProgress(p)
	has := make(map[string]bool, len(progress.titles))
	for _, id := range progress.titles {
		has[id] = true
	}
	ids := make([]string, 0, len(g.character.Titles))
	for id := range g.character.Titles {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	added := false
	for _, id := range ids {
		if has[id] {
			continue
		}
		title := g.character.Titles[id]
		if !g.titleConditionMet(p, progress, title) {
			continue
		}
		progress.titles = append(progress.titles, id)
		has[id] = true
		added = true
		if emit && w != nil && w.combat != nil {
			w.combat.emitEvent(combatEvent{
				Kind: eventTitle, Source: p.ID, Title: id, Reason: "unlocked", X: p.X, Z: p.Z,
			})
		}
	}
	if added {
		sort.Strings(progress.titles)
		if p.fighter != nil {
			p.fighter.version++
		}
	}
	if progress.title == "" || !has[progress.title] {
		progress.title = g.character.Rules.StartingTitle
		if progress.title == "" && len(progress.titles) > 0 {
			progress.title = progress.titles[0]
		}
		if p.fighter != nil {
			p.fighter.version++
		}
	}
}

// applyAppearance resolves the public exterior per slot, letting an owned
// fashion override the look without changing the equipped item's stats.
func (g *growth) appearanceFor(progress *progressState) map[string]string {
	if progress == nil {
		return nil
	}
	slots := g.slotDefs()
	appearance := make(map[string]string, len(progress.equipment))
	for _, slot := range slots {
		instance := progress.equipment[slot.Key]
		if instance == "" {
			continue
		}
		owned, ok := g.ownedItemForInstance(progress, instance)
		if !ok {
			continue
		}
		itemID := owned.Item
		if progress.fashionShow && progress.fashion != nil {
			if override := progress.fashion[slot.Key]; override != "" {
				if g.ownsItemDefinition(progress, override) {
					itemID = override
				}
			}
		}
		appearance[slot.Key] = itemID
	}
	return appearance
}

func (g *growth) ownsItemDefinition(progress *progressState, itemID string) bool {
	if progress == nil || itemID == "" {
		return false
	}
	for _, owned := range progress.bag {
		if owned.Item == itemID {
			return true
		}
	}
	return false
}

func (g *growth) appearanceMap(progress *progressState) map[string]string {
	if progress == nil || len(progress.equipment) == 0 {
		return nil
	}
	out := g.appearanceFor(progress)
	if len(out) == 0 {
		return nil
	}
	return out
}

// combat integration helpers

func scaledSkillPercent(skill characterSkillRules, level int) int {
	if level < 1 {
		level = 1
	}
	if level > skill.MaxLevel {
		level = skill.MaxLevel
	}
	percent := skill.DamagePercent + (level-1)*skill.DamagePerLevel
	if percent > 600 {
		percent = 600
	}
	if percent < 0 {
		percent = 0
	}
	return percent
}

func (c *combat) characterActive() bool {
	return c != nil && c.character != nil
}

func (c *combat) effectiveCooldown(p *player, base int) int {
	if base <= 0 {
		return base
	}
	if c.growth != nil && c.growth.hasCharacter() {
		stats := c.growth.calculateStats(p)
		if reduction := stats.value("cooldown_reduction"); reduction > 0 {
			if reduction > 90 {
				reduction = 90
			}
			return max(10, int(math.Round(float64(base)*(100-float64(reduction))/100.0)))
		}
	}
	return base
}

func (c *combat) effectiveSwingTicks(p *player, base int) int {
	if base <= 0 {
		return base
	}
	if c.growth != nil && c.growth.hasCharacter() {
		stats := c.growth.calculateStats(p)
		if speed := stats.value("attack_speed"); speed > 0 {
			return max(6, int(math.Round(float64(base)*100.0/float64(100+speed))))
		}
	}
	return base
}

func (c *combat) moveSpeedFor(p *player) float64 {
	if c.growth == nil || !c.growth.hasCharacter() {
		return 1
	}
	stats := c.growth.calculateStats(p)
	bonus := stats.value("move_speed")
	if bonus <= 0 {
		if bonus < -50 {
			bonus = -50
		}
		if bonus == 0 {
			return 1
		}
	}
	return 1.0 + float64(bonus)/100.0
}

func (c *combat) skillLevel(p *player, skillID string) int {
	if c.growth == nil || !c.growth.hasCharacter() || p == nil {
		return 1
	}
	progress := c.growth.ensureProgress(p)
	if level := progress.skills[skillID]; level > 0 {
		return level
	}
	return 0
}

func roundDamage(value float64) int {
	if value < 1 {
		return 1
	}
	return int(math.Round(value))
}

// outgoingMonsterDamage applies critical hits, element bonuses, 增伤 and the
// outgoing damage pipeline for one hit against a monster. 破绽 is applied by
// applyMonsterDamageEvent because it depends on the target's break state.
func (c *combat) outgoingMonsterDamage(p *player, f *fighter, base int, skillID string) (int, bool) {
	if base <= 0 {
		return 0, false
	}
	if c.growth == nil || !c.growth.hasCharacter() || p == nil {
		return base, false
	}
	stats := c.growth.calculateStats(p)
	value := float64(base)
	crit := false
	if chance := stats.value("crit_rate"); chance > 0 {
		roll := 0
		if c.rng != nil {
			roll = c.rng.Intn(100)
		}
		if roll < chance {
			crit = true
			value *= float64(max(1, stats.value("crit_damage"))) / 100.0
		}
	}
	if skillID != "" {
		if skill, ok := c.skills[skillID]; ok && skillAppliesDamageBonuses(skill) {
			if elementBonus := elementDamageBonus(stats, skill.Element); elementBonus > 0 {
				value *= 1.0 + float64(elementBonus)/100.0
			}
		}
	}
	if bonus := stats.value("damage_bonus"); bonus > 0 {
		value *= 1.0 + float64(bonus)/100.0
	}
	return roundDamage(value), crit
}

func skillAppliesDamageBonuses(skill characterSkillRules) bool {
	return skill.Effect == characterEffectDamage || skill.Effect == characterEffectDash ||
		skill.Effect == characterEffectImbue
}

func elementDamageBonus(stats characterStats, element string) int {
	switch element {
	case "fire":
		return stats.value("fire_damage")
	case "frost":
		return stats.value("frost_damage")
	case "shadow":
		return stats.value("shadow_damage")
	default:
		return 0
	}
}

// outgoingPlayerDamage applies the PvP coefficient on top of the regular
// offensive pipeline for one hit against another player.
func (c *combat) outgoingPlayerDamage(p *player, base int, skillID string) (int, bool) {
	final, crit := c.outgoingMonsterDamage(p, p.fighter, base, skillID)
	if final <= 0 {
		return 0, false
	}
	coef := 100
	if c.characterActive() {
		coef = c.character.Rules.PvPDamageCoefficient
	}
	if coef != 100 {
		final = max(1, int(math.Round(float64(final)*float64(coef)/100.0)))
	}
	return final, crit
}

// mitigateIncoming applies defense, element resistance and 免伤 in a fixed
// order. Without character rules only the legacy defense formula runs,
// preserving existing damage numbers exactly.
func (c *combat) mitigateIncoming(target *player, amount int, sourcePlayer bool, sourceElement string) int {
	return c.mitigateIncomingPen(target, amount, sourcePlayer, sourceElement, 0)
}

func (c *combat) mitigateIncomingPen(target *player, amount int, sourcePlayer bool, sourceElement string, armorPenPercent int) int {
	if amount <= 0 {
		return 0
	}
	if c.growth == nil {
		return amount
	}
	if !c.growth.hasCharacter() {
		if defense := c.growth.defense(target); defense > 0 {
			amount = max(1, int(math.Round(float64(amount)*100.0/float64(100+defense))))
		}
		return amount
	}
	stats := c.growth.calculateStats(target)
	defense := stats.Defense
	if armorPenPercent > 0 && defense > 0 {
		if armorPenPercent > 100 {
			armorPenPercent = 100
		}
		defense = int(math.Round(float64(defense) * float64(100-armorPenPercent) / 100.0))
	}
	if defense > 0 {
		amount = max(1, int(math.Round(float64(amount)*100.0/float64(100+defense))))
	}
	if sourceElement != "" {
		resist := 0
		switch sourceElement {
		case "fire":
			resist = stats.value("fire_resist")
		case "frost":
			resist = stats.value("frost_resist")
		case "shadow":
			resist = stats.value("shadow_resist")
		}
		if resist > 0 {
			amount = max(1, int(math.Round(float64(amount)*(100.0-float64(min(resist, 90)))/100.0)))
		}
	}
	if reduction := stats.value("damage_reduction"); reduction > 0 {
		amount = max(1, int(math.Round(float64(amount)*(100.0-float64(min(reduction, 90)))/100.0)))
	}
	return amount
}

// mitigateMoonlight applies only 免伤 to 月辉解放 damage: it ignores defense,
// element resistance, critical hits and generic 增伤/元素 bonuses.
func (c *combat) mitigateMoonlight(target *player, amount int) int {
	if amount <= 0 {
		return 0
	}
	if c.growth == nil || !c.growth.hasCharacter() {
		return amount
	}
	stats := c.growth.calculateStats(target)
	if reduction := stats.value("damage_reduction"); reduction > 0 {
		amount = max(1, int(math.Round(float64(amount)*(100.0-float64(min(reduction, 90)))/100.0)))
	}
	return amount
}

// buff views and state helpers

type buffView struct {
	ID        string `json:"id"`
	Remaining int    `json:"remaining_ticks"`
}

func (c *combat) applyBuff(w *instance, target *player, buffID, source string) bool {
	if c == nil || c.character == nil || target == nil || target.fighter == nil || !target.fighter.alive {
		return false
	}
	buff, ok := c.character.Buffs[buffID]
	if !ok {
		return false
	}
	f := target.fighter
	if buff.Control == buffControlStun && c.hasUniqueEffect(target, uniqueStillNight) && c.growth != nil {
		if poise := c.growth.calculateStats(target).value("poise"); poise >= 30 {
			c.emitDenied(target, "stun_immune")
			return false
		}
	}
	if f.buffs == nil {
		f.buffs = make(map[string]int)
	}
	duration := buff.DurationTicks
	if buff.Control == buffControlStun && c.growth != nil && c.growth.hasCharacter() {
		if poise := c.growth.calculateStats(target).value("poise"); poise > 0 {
			duration = max(1, int(math.Round(float64(buff.DurationTicks)*float64(100-min(poise, 90))/100.0)))
		}
	}
	f.buffs[buffID] = duration
	if buff.Control == buffControlStun {
		f.swing, f.swingTarget, f.swingSkill = 0, "", ""
		f.dashTicks = 0
		f.attackPending = false
		f.attackHeld = false
	}
	if c.growth != nil {
		c.growth.syncMax(target, f)
	}
	f.version++
	c.emitEvent(combatEvent{
		Kind: eventBuff, Source: source, Target: target.ID, Buff: buffID,
		Duration: duration, X: target.X, Z: target.Z,
	})
	return true
}

func (c *combat) clearBuffs(target *player, source, reason string) {
	if c == nil || target == nil || target.fighter == nil || len(target.fighter.buffs) == 0 {
		return
	}
	f := target.fighter
	ids := make([]string, 0, len(f.buffs))
	for id := range f.buffs {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	f.buffs = make(map[string]int)
	for _, id := range ids {
		c.emitEvent(combatEvent{
			Kind: eventBuff, Source: source, Target: target.ID, Buff: id, Reason: reason,
			X: target.X, Z: target.Z,
		})
	}
	if c.growth != nil {
		c.growth.syncMax(target, f)
	}
	f.version++
}

func (c *combat) tickBuffs(w *instance, p *player, f *fighter) {
	if len(f.buffs) == 0 {
		return
	}
	ids := make([]string, 0, len(f.buffs))
	for id := range f.buffs {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	changed := false
	for _, id := range ids {
		remaining := f.buffs[id] - 1
		if remaining > 0 {
			f.buffs[id] = remaining
			changed = true
			continue
		}
		delete(f.buffs, id)
		changed = true
		c.emitEvent(combatEvent{
			Kind: eventBuff, Source: p.ID, Target: p.ID, Buff: id, Reason: "expired",
			X: p.X, Z: p.Z,
		})
		if c.growth != nil {
			c.growth.syncMax(p, f)
		}
	}
	if changed {
		f.version++
	}
}

func (c *combat) buffViews(f *fighter) []buffView {
	if f == nil || len(f.buffs) == 0 {
		return nil
	}
	ids := make([]string, 0, len(f.buffs))
	for id := range f.buffs {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	out := make([]buffView, 0, len(ids))
	for _, id := range ids {
		out = append(out, buffView{ID: id, Remaining: f.buffs[id]})
	}
	return out
}

func (c *combat) skillCooldown(f *fighter, id string) int {
	if f == nil || f.skillCDs == nil {
		return 0
	}
	return f.skillCDs[id]
}

// autoSkillFor chooses the next usable active skill for auto hunting. Learned
// quickbar skills are preferred; remaining learned actives fill in.
func (c *combat) autoSkillFor(p *player, f *fighter, targetDist float64) string {
	if c == nil || f == nil {
		return ""
	}
	usable := func(id string) bool {
		skill, ok := c.skills[id]
		if !ok || skill.Kind != characterKindActive {
			return false
		}
		if f.cooldown(id) > 0 || targetDist > skill.RangeM+1e-9 || f.mp < skill.ManaCost {
			return false
		}
		if c.characterActive() {
			if c.skillLevel(p, id) < 1 {
				return false
			}
			if skill.Effect == characterEffectToggle {
				return false
			}
			if (skill.Effect == characterEffectBuff || skill.Effect == characterEffectImbue) &&
				skill.SelfBuff != "" && f.buffs[skill.SelfBuff] > 0 {
				return false
			}
		}
		return true
	}
	if c.characterActive() && c.growth != nil && p != nil {
		progress := c.growth.ensureProgress(p)
		usableQuickbar := make([]string, 0, len(progress.quickbar))
		for _, id := range progress.quickbar {
			if id != "" && usable(id) {
				usableQuickbar = append(usableQuickbar, id)
			}
		}
		wardUsable := false
		for _, id := range usableQuickbar {
			if id == "skill.iron_vow" {
				wardUsable = true
				break
			}
		}
		lowLife := f.maxHP > 0 && f.hp*2 <= f.maxHP
		// 长夜守誓 reacts earlier: at half health the slotted ward is
		// preserved instead of spending the window purely on damage.
		if f.maxHP > 0 && f.hp*100 <= f.maxHP*55 {
			if _, ok := c.setEffectParams(p, setEffectNightRetort); ok &&
				wardUsable {
				return "skill.iron_vow"
			}
		}
		// 潮汐咏者 keeps the ward available at low health; otherwise the
		// surge window favours the shortest ready cooldown.
		if f.tideTicks > 0 {
			if lowLife && wardUsable {
				return "skill.iron_vow"
			}
			best, bestCD := "", 1<<30
			for _, id := range usableQuickbar {
				if cd := c.skills[id].CooldownTicks; cd < bestCD {
					best, bestCD = id, cd
				}
			}
			if best != "" {
				return best
			}
		}
		// 赤潮 converts an armed crit streak into the strongest ready burst
		// or weapon imbue, preserving quickbar order among equally valid casts.
		if f.critStreak > 0 {
			if _, ok := c.setEffectParams(p, setEffectCritPursuit); ok {
				for _, id := range usableQuickbar {
					skill := c.skills[id]
					if skill.Effect == characterEffectImbue ||
						(skill.Effect == characterEffectDamage && skill.DamagePercent >= 150) {
						return id
					}
				}
			}
		}
		for _, id := range usableQuickbar {
			return id
		}
		// During a surge with an empty quickbar, fast cooldowns still win.
		if f.tideTicks > 0 {
			best, bestCD := "", 1<<30
			for _, id := range c.skillOrder {
				if usable(id) {
					if cd := c.skills[id].CooldownTicks; cd < bestCD {
						best, bestCD = id, cd
					}
				}
			}
			if best != "" {
				return best
			}
		}
	}
	for _, id := range c.skillOrder {
		if usable(id) {
			return id
		}
	}
	return ""
}
