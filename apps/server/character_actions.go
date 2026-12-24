package main

import (
	"strconv"
)

func (w *instance) characterEvent(p *player, event combatEvent) {
	if w == nil || w.combat == nil || p == nil {
		return
	}
	event.Source = p.ID
	event.X = p.X
	event.Z = p.Z
	w.combat.emitEvent(event)
}

func (w *instance) learnSkill(p *player, f *fighter, skillID string) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "unknown_skill")
		return
	}
	skill, ok := w.combat.character.Skills[skillID]
	if !ok {
		w.combat.emitDenied(p, "unknown_skill")
		return
	}
	progress := w.growth.ensureProgress(p)
	if progress.skills[skillID] >= 1 {
		w.combat.emitDenied(p, "already_learned")
		return
	}
	if progress.level < skill.LevelReq {
		w.combat.emitDenied(p, "level_too_low")
		return
	}
	if progress.skillPoints < skill.LearnCost.Points {
		w.combat.emitDenied(p, "insufficient_points")
		return
	}
	gold := w.growth.currency(progress, "gold")
	if gold < skill.LearnCost.Gold {
		w.combat.emitDenied(p, "insufficient_gold")
		return
	}
	progress.skillPoints -= skill.LearnCost.Points
	w.growth.adjustCurrency(progress, "gold", -skill.LearnCost.Gold)
	progress.skills[skillID] = 1
	if skill.Kind == characterKindPassive {
		w.growth.syncMax(p, f)
	}
	f.version++
	w.characterEvent(p, combatEvent{
		Kind: eventSkillLearn, Skill: skillID, Level: 1,
		Points: progress.skillPoints, Gold: skill.LearnCost.Gold, Reason: "learned",
	})
}

func (w *instance) upgradeSkill(p *player, f *fighter, skillID string) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "unknown_skill")
		return
	}
	skill, ok := w.combat.character.Skills[skillID]
	if !ok {
		w.combat.emitDenied(p, "unknown_skill")
		return
	}
	progress := w.growth.ensureProgress(p)
	level := progress.skills[skillID]
	if level < 1 {
		w.combat.emitDenied(p, "not_learned")
		return
	}
	if level >= skill.MaxLevel || level-1 >= len(skill.UpgradeCosts) {
		w.combat.emitDenied(p, "max_level")
		return
	}
	cost := skill.UpgradeCosts[level-1]
	if progress.skillPoints < cost.Points {
		w.combat.emitDenied(p, "insufficient_points")
		return
	}
	gold := w.growth.currency(progress, "gold")
	if gold < cost.Gold {
		w.combat.emitDenied(p, "insufficient_gold")
		return
	}
	progress.skillPoints -= cost.Points
	w.growth.adjustCurrency(progress, "gold", -cost.Gold)
	progress.skills[skillID] = level + 1
	if skill.Kind == characterKindPassive {
		w.growth.syncMax(p, f)
	}
	f.version++
	w.characterEvent(p, combatEvent{
		Kind: eventSkillUp, Skill: skillID, Level: level + 1,
		Points: progress.skillPoints, Gold: cost.Gold, Reason: "upgraded",
	})
}

func (w *instance) assignSkill(p *player, f *fighter, slotStr, skillID string) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "unknown_skill")
		return
	}
	slot, err := strconv.Atoi(slotStr)
	if err != nil || slot < 0 || slot >= w.combat.character.Rules.QuickbarSlots {
		w.combat.emitDenied(p, "invalid_slot")
		return
	}
	progress := w.growth.ensureProgress(p)
	if skillID != "" {
		skill, ok := w.combat.character.Skills[skillID]
		if !ok {
			w.combat.emitDenied(p, "unknown_skill")
			return
		}
		if skill.Kind != characterKindActive {
			w.combat.emitDenied(p, "passive_skill")
			return
		}
		if progress.skills[skillID] < 1 {
			w.combat.emitDenied(p, "not_learned")
			return
		}
		for index, assigned := range progress.quickbar {
			if assigned == skillID && index != slot {
				progress.quickbar[index] = ""
			}
		}
	}
	if progress.quickbar[slot] == skillID {
		return
	}
	progress.quickbar[slot] = skillID
	f.version++
	reason := "assigned"
	if skillID == "" {
		reason = "cleared"
	}
	w.characterEvent(p, combatEvent{
		Kind: eventSkillAssign, Slot: strconv.Itoa(slot), Skill: skillID, Reason: reason,
	})
}

func (w *instance) selectTitle(p *player, f *fighter, titleID string) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "unknown_title")
		return
	}
	if _, ok := w.combat.character.Titles[titleID]; !ok {
		w.combat.emitDenied(p, "unknown_title")
		return
	}
	progress := w.growth.ensureProgress(p)
	unlocked := false
	for _, id := range progress.titles {
		if id == titleID {
			unlocked = true
			break
		}
	}
	if !unlocked {
		w.combat.emitDenied(p, "title_locked")
		return
	}
	if progress.title == titleID {
		return
	}
	progress.title = titleID
	f.version++
	w.characterEvent(p, combatEvent{
		Kind: eventTitle, Title: titleID, Reason: "selected",
	})
}

func (w *instance) learnTalent(p *player, f *fighter, talentID string) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "unknown_talent")
		return
	}
	node, ok := w.combat.character.Talents.Nodes[talentID]
	if !ok {
		w.combat.emitDenied(p, "unknown_talent")
		return
	}
	progress := w.growth.ensureProgress(p)
	rank := progress.talents[talentID]
	if rank >= node.MaxRank {
		w.combat.emitDenied(p, "max_level")
		return
	}
	if progress.level < node.LevelReq {
		w.combat.emitDenied(p, "level_too_low")
		return
	}
	for _, req := range node.Requires {
		if progress.talents[req] < 1 {
			w.combat.emitDenied(p, "prerequisite")
			return
		}
	}
	if w.growth.talentPointsAvailable(progress) < 1 {
		w.combat.emitDenied(p, "insufficient_points")
		return
	}
	progress.talents[talentID] = rank + 1
	w.growth.syncMax(p, f)
	f.version++
	w.characterEvent(p, combatEvent{
		Kind: eventTalent, Talent: talentID, Rank: rank + 1,
		Points: w.growth.talentPointsAvailable(progress), Reason: "learned",
	})
}

func (w *instance) resetTalents(p *player, f *fighter) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "unknown_talent")
		return
	}
	progress := w.growth.ensureProgress(p)
	if len(progress.talents) == 0 {
		w.combat.emitDenied(p, "no_talents")
		return
	}
	cost := w.combat.character.Rules.TalentResetGold
	gold := w.growth.currency(progress, "gold")
	if gold < cost {
		w.combat.emitDenied(p, "insufficient_gold")
		return
	}
	w.growth.adjustCurrency(progress, "gold", -cost)
	progress.talents = make(map[string]int)
	w.growth.syncMax(p, f)
	f.version++
	w.characterEvent(p, combatEvent{
		Kind: eventTalent, Points: w.growth.talentPointsAvailable(progress), Gold: cost, Reason: "reset",
	})
}

func (w *instance) applyFashion(p *player, f *fighter, slot, itemID string) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "wrong_slot")
		return
	}
	category, ok := slotCategoryOf(slot, w.growth.slotDefs())
	if !ok {
		w.combat.emitDenied(p, "wrong_slot")
		return
	}
	progress := w.growth.ensureProgress(p)
	if itemID == "" {
		delete(progress.fashion, slot)
		f.version++
		w.characterEvent(p, combatEvent{
			Kind: eventFashion, Slot: slot, Reason: "cleared",
		})
		return
	}
	item, ok := w.growth.profile.Items[itemID]
	if !ok || itemKindOf(item) != kindEquipment || item.Slot != category {
		w.combat.emitDenied(p, "wrong_slot")
		return
	}
	if !w.growth.ownsItemDefinition(progress, itemID) {
		w.combat.emitDenied(p, "not_owned")
		return
	}
	progress.fashion[slot] = itemID
	f.version++
	w.characterEvent(p, combatEvent{
		Kind: eventFashion, Slot: slot, Item: itemID, Reason: "applied",
	})
}

func (w *instance) setFashionShow(p *player, f *fighter, enabled bool) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "unknown_action")
		return
	}
	progress := w.growth.ensureProgress(p)
	progress.fashionShow = enabled
	f.version++
	reason := "hidden"
	if enabled {
		reason = "shown"
	}
	w.characterEvent(p, combatEvent{
		Kind: eventFashionShow, Enabled: enabled, Reason: reason,
	})
}

func (w *instance) changeGuild(p *player, f *fighter, guildID string) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "unknown_guild")
		return
	}
	if !w.combat.nav.inSafeZone(p.X, p.Z) {
		w.combat.emitDenied(p, "not_in_safe_zone")
		return
	}
	if guildID != "" {
		if _, ok := w.combat.character.Guilds[guildID]; !ok {
			w.combat.emitDenied(p, "unknown_guild")
			return
		}
	}
	progress := w.growth.ensureProgress(p)
	if progress.guild == guildID {
		return
	}
	old := progress.guild
	progress.guild = guildID
	w.growth.syncMax(p, f)
	f.version++
	reason := "joined"
	if guildID == "" {
		reason = "left"
	}
	w.characterEvent(p, combatEvent{
		Kind: eventGuild, Guild: guildID, Item: old, Reason: reason,
	})
}

func (w *instance) setPKMode(p *player, f *fighter, free bool) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "unknown_action")
		return
	}
	progress := w.growth.ensureProgress(p)
	mode := pkModePeace
	if free {
		mode = pkModeFree
	}
	progress.pkMode = mode
	f.version++
	w.characterEvent(p, combatEvent{
		Kind: eventPK, Mode: mode, PKValue: progress.pkValue, Reason: mode,
	})
}

func (w *instance) setArtifact(p *player, f *fighter, artifactID string) {
	if p == nil || f == nil || w == nil || w.combat == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if !w.combat.characterActive() || w.growth == nil {
		w.combat.emitDenied(p, "unknown_artifact")
		return
	}
	progress := w.growth.ensureProgress(p)
	if artifactID == "" {
		if progress.artifact == "" {
			return
		}
		progress.artifact = ""
		f.version++
		w.characterEvent(p, combatEvent{
			Kind: eventArtifact, Reason: "unequipped",
		})
		return
	}
	artifact, ok := w.combat.character.Artifacts[artifactID]
	if !ok {
		w.combat.emitDenied(p, "unknown_artifact")
		return
	}
	if progress.level < artifact.UnlockLevel {
		w.combat.emitDenied(p, "level_too_low")
		return
	}
	if progress.artifact == artifactID {
		return
	}
	progress.artifact = artifactID
	f.version++
	w.characterEvent(p, combatEvent{
		Kind: eventArtifact, Artifact: artifactID, Reason: "equipped",
	})
}
