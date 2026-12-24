package main

import (
	"fmt"
	"sort"
)

func (g *growth) exportCharacterState(progress *progressState, state *playerProgressState) {
	if g == nil || g.character == nil || progress == nil || state == nil {
		return
	}
	state.Skills = copyIntMap(progress.skills)
	state.SkillPoints = progress.skillPoints
	state.Quickbar = append([]string(nil), progress.quickbar...)
	state.Titles = append([]string(nil), progress.titles...)
	state.Title = progress.title
	state.Talents = copyIntMap(progress.talents)
	state.Fashion = copyStringMap(progress.fashion)
	show := progress.fashionShow
	state.FashionShow = &show
	state.Guild = progress.guild
	state.PKMode = progress.pkMode
	state.PKValue = progress.pkValue
	state.Artifact = progress.artifact
	state.Toggles = copyBoolMap(progress.toggles)
}

func (g *growth) isLegacySavedProgress(saved *playerProgressState) bool {
	if saved == nil {
		return true
	}
	return saved.Skills == nil && len(saved.Titles) == 0 && saved.Title == "" && saved.Quickbar == nil &&
		saved.Talents == nil && saved.Fashion == nil && saved.Guild == "" && saved.PKMode == "" &&
		saved.PKValue == 0 && saved.Artifact == "" && saved.SkillPoints == 0 && saved.FashionShow == nil
}

// restoreCharacterState validates every new progress field strictly. Older
// saves without character fields are upgraded with starting defaults.
func (g *growth) restoreCharacterState(progress *progressState, saved *playerProgressState, itemsByInstance map[string]itemRules) error {
	if g == nil || g.character == nil {
		return nil
	}
	if g.isLegacySavedProgress(saved) {
		g.initCharacterProgress(progress)
		return nil
	}
	c := g.character
	rules := c.Rules
	if saved.Skills == nil || len(saved.Skills) == 0 {
		return fmt.Errorf("saved character has no learned skills")
	}
	skills := make(map[string]int, len(saved.Skills))
	for id, level := range saved.Skills {
		rule, ok := c.Skills[id]
		if !ok || level < 1 || level > rule.MaxLevel {
			return fmt.Errorf("saved skill %s has an invalid level", id)
		}
		skills[id] = level
	}
	if skills[rules.StartingSkill] < 1 {
		return fmt.Errorf("saved character is missing the starting skill")
	}
	if saved.SkillPoints < 0 || saved.SkillPoints > rules.SkillPointsInitial+(saved.Level-1)*rules.SkillPointsPerLevel {
		return fmt.Errorf("saved skill points %d are out of range", saved.SkillPoints)
	}
	if len(saved.Quickbar) != rules.QuickbarSlots {
		return fmt.Errorf("saved quickbar has an invalid length")
	}
	quickbar := make([]string, rules.QuickbarSlots)
	seenQuickbar := make(map[string]bool, rules.QuickbarSlots)
	for index, id := range saved.Quickbar {
		if id == "" {
			continue
		}
		rule, ok := c.Skills[id]
		if !ok || rule.Kind != characterKindActive || skills[id] < 1 {
			return fmt.Errorf("saved quickbar skill %s is not learned", id)
		}
		if seenQuickbar[id] {
			return fmt.Errorf("saved quickbar repeats skill %s", id)
		}
		seenQuickbar[id] = true
		quickbar[index] = id
	}
	if len(saved.Titles) == 0 {
		return fmt.Errorf("saved character has no unlocked titles")
	}
	titles := make([]string, 0, len(saved.Titles))
	seenTitles := make(map[string]bool, len(saved.Titles))
	for _, id := range saved.Titles {
		title, ok := c.Titles[id]
		if !ok || seenTitles[id] {
			return fmt.Errorf("saved title %s is invalid", id)
		}
		if title.Condition.Kind == "level" && saved.Level < title.Condition.Level {
			return fmt.Errorf("saved title %s requires a higher level", id)
		}
		seenTitles[id] = true
		titles = append(titles, id)
	}
	if !seenTitles[rules.StartingTitle] {
		return fmt.Errorf("saved character is missing the starting title")
	}
	sort.Strings(titles)
	title := saved.Title
	if title == "" {
		title = rules.StartingTitle
	}
	if !seenTitles[title] {
		return fmt.Errorf("saved active title %s is not unlocked", title)
	}
	talents := make(map[string]int, len(saved.Talents))
	spent := 0
	for id, rank := range saved.Talents {
		node, ok := c.Talents.Nodes[id]
		if !ok || rank < 1 || rank > node.MaxRank {
			return fmt.Errorf("saved talent %s has an invalid rank", id)
		}
		if saved.Level < node.LevelReq {
			return fmt.Errorf("saved talent %s requires a higher level", id)
		}
		talents[id] = rank
		spent += rank
	}
	for id := range talents {
		node := c.Talents.Nodes[id]
		for _, req := range node.Requires {
			if talents[req] < 1 {
				return fmt.Errorf("saved talent %s lacks prerequisite %s", id, req)
			}
		}
	}
	if total := saved.Level * rules.TalentPointsPerLevel; spent > total {
		return fmt.Errorf("saved talents spend %d of %d points", spent, total)
	}
	slots := g.slotDefs()
	fashion := make(map[string]string, len(saved.Fashion))
	ownedDefs := make(map[string]bool)
	for _, owned := range progress.bag {
		ownedDefs[owned.Item] = true
	}
	for slot, itemID := range saved.Fashion {
		category, ok := slotCategoryOf(slot, slots)
		if !ok {
			return fmt.Errorf("saved fashion slot %s is invalid", slot)
		}
		item, ok := g.profile.Items[itemID]
		if !ok || itemKindOf(item) != kindEquipment || item.Slot != category {
			return fmt.Errorf("saved fashion %s is invalid for slot %s", itemID, slot)
		}
		if !ownedDefs[itemID] {
			return fmt.Errorf("saved fashion %s is not owned", itemID)
		}
		fashion[slot] = itemID
	}
	fashionShow := true
	if saved.FashionShow != nil {
		fashionShow = *saved.FashionShow
	}
	guild := saved.Guild
	if guild != "" {
		if _, ok := c.Guilds[guild]; !ok {
			return fmt.Errorf("saved guild %s is unknown", guild)
		}
	}
	pkMode := saved.PKMode
	if pkMode == "" {
		pkMode = pkModePeace
	}
	if pkMode != pkModePeace && pkMode != pkModeFree {
		return fmt.Errorf("saved pk mode %s is invalid", pkMode)
	}
	if saved.PKValue < 0 || saved.PKValue > 1000000 {
		return fmt.Errorf("saved pk value %d is out of range", saved.PKValue)
	}
	artifact := saved.Artifact
	if artifact != "" {
		rule, ok := c.Artifacts[artifact]
		if !ok || rule.UnlockLevel > saved.Level {
			return fmt.Errorf("saved artifact %s is invalid", artifact)
		}
	}
	toggles := make(map[string]bool)
	for id, enabled := range saved.Toggles {
		rule, ok := c.Skills[id]
		if !ok || rule.Effect != characterEffectToggle || skills[id] < 1 {
			return fmt.Errorf("saved toggle %s is invalid", id)
		}
		if enabled {
			toggles[id] = true
		}
	}
	progress.characterInitialized = true
	progress.skills = skills
	progress.skillPoints = saved.SkillPoints
	progress.quickbar = quickbar
	progress.titles = titles
	progress.title = title
	progress.talents = talents
	progress.fashion = fashion
	progress.fashionShow = fashionShow
	progress.guild = guild
	progress.pkMode = pkMode
	progress.pkValue = saved.PKValue
	progress.artifact = artifact
	progress.toggles = toggles
	return nil
}
