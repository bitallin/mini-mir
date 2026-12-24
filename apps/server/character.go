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

	eventHeal = "heal"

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
)

// characterAdditiveStats are the catalog keys whose values sum from sources and
// may appear in buffs, passives, talents and guilds. damage_reduction is
// derived from defense on read and is never stored as an additive stat.
var characterAdditiveStats = []string{
	"max_hp", "max_mp", "attack", "defense",
	"crit_rate", "crit_damage", "attack_speed", "skill_damage",
	"life_steal", "move_speed", "mana_regen",
	"cooldown_reduction", "xp_bonus",
	"fire_damage", "frost_damage", "shadow_damage",
	"fire_resist", "frost_resist", "shadow_resist",
	"pve_damage", "pve_reduction", "pvp_damage", "pvp_reduction",
}

var characterStatMinimums = map[string]int{
	"max_hp":     1,
	"max_mp":     0,
	"attack":     1,
	"defense":    0,
	"move_speed": -50,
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
	BaseMana            int            `json:"base_mana"`
	ManaPerLevel        int            `json:"mana_per_level"`
	BaseManaRegen       int            `json:"base_mana_regen"`
	SkillPointsInitial  int            `json:"skill_points_initial"`
	SkillPointsPerLevel int            `json:"skill_points_per_level"`
	TalentPointsPerLevel int           `json:"talent_points_per_level"`
	TalentResetGold     int            `json:"talent_reset_gold"`
	PKKillValue         int            `json:"pk_kill_value"`
	PKDecayTicks        int            `json:"pk_decay_ticks"`
	ArtifactCooldown    int            `json:"artifact_cooldown_ticks"`
	QuickbarSlots       int            `json:"quickbar_slots"`
	StartingSkill       string         `json:"starting_skill"`
	StartingTitle       string         `json:"starting_title"`
	Caps                map[string]int `json:"caps"`
}

type characterSkillCost struct {
	Points int `json:"points"`
	Gold   int `json:"gold"`
}

type characterSkillRules struct {
	ID              string               `json:"id"`
	DisplayName     string               `json:"display_name"`
	Description     string               `json:"description,omitempty"`
	Icon            string               `json:"icon,omitempty"`
	Kind            string               `json:"kind"`
	Effect          string               `json:"effect,omitempty"`
	Element         string               `json:"element,omitempty"`
	LevelReq        int                  `json:"level_req"`
	MaxLevel        int                  `json:"max_level"`
	ManaCost        int                  `json:"mana_cost"`
	LearnCost       characterSkillCost   `json:"learn_cost"`
	UpgradeCosts    []characterSkillCost `json:"upgrade_costs,omitempty"`
	RangeM          float64              `json:"range_m,omitempty"`
	HalfAngleDeg    float64              `json:"half_angle_deg,omitempty"`
	CastTicks       int                  `json:"cast_ticks,omitempty"`
	ImpactTicks     int                  `json:"impact_ticks,omitempty"`
	CooldownTicks   int                  `json:"cooldown_ticks,omitempty"`
	DamagePercent   int                  `json:"damage_percent,omitempty"`
	DamagePerLevel  int                  `json:"damage_per_level,omitempty"`
	SelfBuff        string               `json:"self_buff,omitempty"`
	PassiveBonus    map[string]int       `json:"passive_bonus,omitempty"`
}

type characterBuffRules struct {
	Kind          string         `json:"kind"`
	DurationTicks int            `json:"duration_ticks"`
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
		rules.ArtifactCooldown < 0 || rules.ArtifactCooldown > 100000 {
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
			if skill.Effect != "" || len(skill.PassiveBonus) == 0 || skill.SelfBuff != "" || skill.DamagePercent != 0 {
				return fmt.Errorf("character rules %s passive skill %s has active fields", c.ID, id)
			}
			for stat, value := range skill.PassiveBonus {
				if !validCharacterStat(stat) || value == 0 || value < -5000 || value > 5000 {
					return fmt.Errorf("character rules %s passive skill %s has invalid bonus %s", c.ID, id, stat)
				}
			}
			continue
		}
		if len(skill.PassiveBonus) != 0 ||
			(skill.Effect != characterEffectDamage && skill.Effect != characterEffectBuff) {
			return fmt.Errorf("character rules %s active skill %s has invalid effect", c.ID, id)
		}
		if math.IsNaN(skill.RangeM) || math.IsInf(skill.RangeM, 0) || skill.RangeM < 1.2 || skill.RangeM > 4.0 ||
			math.IsNaN(skill.HalfAngleDeg) || math.IsInf(skill.HalfAngleDeg, 0) ||
			skill.HalfAngleDeg < 30 || skill.HalfAngleDeg > 180 ||
			skill.CastTicks < 6 || skill.CastTicks > 60 ||
			skill.ImpactTicks < 1 || skill.ImpactTicks >= skill.CastTicks ||
			skill.CooldownTicks < 20 || skill.CooldownTicks > 1200 ||
			skill.DamagePerLevel < 0 || skill.DamagePerLevel > 200 {
			return fmt.Errorf("character rules %s skill %s has invalid cast geometry or timings", c.ID, id)
		}
		if skill.Effect == characterEffectDamage {
			if skill.DamagePercent < 100 || skill.DamagePercent > 300 {
				return fmt.Errorf("character rules %s damage skill %s has invalid damage rules", c.ID, id)
			}
		} else if skill.DamagePercent != 0 || skill.DamagePerLevel != 0 {
			return fmt.Errorf("character rules %s buff skill %s must not deal damage", c.ID, id)
		}
		if skill.SelfBuff != "" {
			if _, ok := c.Buffs[skill.SelfBuff]; !ok {
				return fmt.Errorf("character rules %s skill %s references unknown buff %s", c.ID, id, skill.SelfBuff)
			}
		}
		if skill.Effect == characterEffectBuff && skill.SelfBuff == "" {
			return fmt.Errorf("character rules %s buff skill %s lacks a self buff", c.ID, id)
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
	setAttack, setDefense, setMaxHP, _ := g.setBonuses(progress)
	add(sourceSet, "attack", setAttack)
	add(sourceSet, "defense", setDefense)
	add(sourceSet, "max_hp", setMaxHP)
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
	return out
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

// outgoingMonsterDamage applies critical hits, skill damage, element damage and
// PvE bonuses for one hit against a monster.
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
		if skill, ok := c.skills[skillID]; ok && skill.Effect == characterEffectDamage {
			if bonus := stats.value("skill_damage"); bonus > 0 {
				value *= 1.0 + float64(bonus)/100.0
			}
			if elementBonus := elementDamageBonus(stats, skill.Element); elementBonus > 0 {
				value *= 1.0 + float64(elementBonus)/100.0
			}
		}
	}
	if bonus := stats.value("pve_damage"); bonus > 0 {
		value *= 1.0 + float64(bonus)/100.0
	}
	return roundDamage(value), crit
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

// outgoingPlayerDamage applies PvP offense for one hit against another player.
func (c *combat) outgoingPlayerDamage(p *player, base int, skillID string) (int, bool) {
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
		if skill, ok := c.skills[skillID]; ok && skill.Effect == characterEffectDamage {
			if bonus := stats.value("skill_damage"); bonus > 0 {
				value *= 1.0 + float64(bonus)/100.0
			}
			if elementBonus := elementDamageBonus(stats, skill.Element); elementBonus > 0 {
				value *= 1.0 + float64(elementBonus)/100.0
			}
		}
	}
	if bonus := stats.value("pvp_damage"); bonus > 0 {
		value *= 1.0 + float64(bonus)/100.0
	}
	return roundDamage(value), crit
}

// mitigateIncoming applies defense, element resistance and PvE/PvP reduction in
// a fixed order. Without character rules only the legacy defense formula runs,
// preserving existing damage numbers exactly.
func (c *combat) mitigateIncoming(target *player, amount int, sourcePlayer bool, sourceElement string) int {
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
	if defense := stats.Defense; defense > 0 {
		amount = max(1, int(math.Round(float64(amount)*100.0/float64(100+defense))))
	}
	if sourcePlayer {
		if reduction := stats.value("pvp_reduction"); reduction > 0 {
			amount = max(1, int(math.Round(float64(amount)*(100.0-float64(min(reduction, 90)))/100.0)))
		}
		return amount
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
	if reduction := stats.value("pve_reduction"); reduction > 0 {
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
	if f.buffs == nil {
		f.buffs = make(map[string]int)
	}
	f.buffs[buffID] = buff.DurationTicks
	if c.growth != nil {
		c.growth.syncMax(target, f)
	}
	f.version++
	c.emitEvent(combatEvent{
		Kind: eventBuff, Source: source, Target: target.ID, Buff: buffID,
		Duration: buff.DurationTicks, X: target.X, Z: target.Z,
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
			if skill.Effect == characterEffectBuff && skill.SelfBuff != "" && f.buffs[skill.SelfBuff] > 0 {
				return false
			}
		}
		return true
	}
	if c.characterActive() && c.growth != nil && p != nil {
		progress := c.growth.ensureProgress(p)
		for _, id := range progress.quickbar {
			if id != "" && usable(id) {
				return id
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
