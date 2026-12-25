package main

import (
	"fmt"
	"math"
	"sort"
)

const (
	questStatusAvailable = "available"
	questStatusActive    = "active"
	questStatusCompleted = "completed"

	eventTalk = "talk"
)

type npcRules struct {
	ID                 string     `json:"id"`
	Map                string     `json:"map"`
	PositionXZ         [2]float64 `json:"position_xz"`
	FacingXZ           [2]float64 `json:"facing_xz"`
	InteractionRadiusM float64    `json:"interaction_radius_m"`
	Quests             []string   `json:"quests"`
	Service            string     `json:"service,omitempty"`
}

type questObjectiveRules struct {
	Kind    string `json:"kind"`
	Monster string `json:"monster"`
	Count   int    `json:"count"`
	Label   string `json:"label,omitempty"`
}

type questRewardRules struct {
	XP int `json:"xp"`
}

type questRules struct {
	ID         string                `json:"id"`
	Map        string                `json:"map"`
	GiverNPC   string                `json:"giver_npc"`
	Objectives []questObjectiveRules `json:"objectives"`
	Reward     questRewardRules      `json:"reward"`
}

type questRecord struct {
	Status   string `json:"status"`
	Progress []int  `json:"progress"`
}

type questProgressState struct {
	Quests map[string]questRecord `json:"quests,omitempty"`
}

type questView struct {
	ID       string `json:"id"`
	Status   string `json:"status"`
	Progress []int  `json:"progress,omitempty"`
}

type questSystem struct {
	npcs        map[string]npcRules
	quests      map[string]questRules
	worldQuests map[string]questRules
	questOrder  []string
}

func validateQuestContent(layout mapLayout, npcs []npcRules, quests []questRules) error {
	if len(npcs) == 0 && len(quests) == 0 {
		return nil
	}
	if layout.Combat == nil || layout.Combat.Navigation == nil {
		return fmt.Errorf("npc and quest content requires combat navigation")
	}
	nav := layout.Combat.Navigation
	mapID := layout.mapID()
	npcByID := make(map[string]npcRules, len(npcs))
	for _, npc := range npcs {
		if npc.ID == "" || npcByID[npc.ID].ID != "" {
			return fmt.Errorf("npc content has an empty or duplicate NPC ID %q", npc.ID)
		}
		if npc.Map != "" && npc.Map != mapID {
			return fmt.Errorf("npc %s belongs to map %s, not %s", npc.ID, npc.Map, mapID)
		}
		x, z := npc.PositionXZ[0], npc.PositionXZ[1]
		if math.IsNaN(x) || math.IsInf(x, 0) || math.IsNaN(z) || math.IsInf(z, 0) ||
			math.Abs(x) > layout.Bounds[0]/2 || math.Abs(z) > layout.Bounds[1]/2 {
			return fmt.Errorf("npc %s position is outside map bounds", npc.ID)
		}
		if !nav.canStand(x, z, nil) || !nav.inSafeZone(x, z) {
			return fmt.Errorf("npc %s is not on free walkable safe ground", npc.ID)
		}
		fx, fz := npc.FacingXZ[0], npc.FacingXZ[1]
		if math.IsNaN(fx) || math.IsInf(fx, 0) || math.IsNaN(fz) || math.IsInf(fz, 0) || math.Hypot(fx, fz) <= 0.1 {
			return fmt.Errorf("npc %s facing is invalid", npc.ID)
		}
		if npc.InteractionRadiusM < 0.8 || npc.InteractionRadiusM > 6 || math.IsNaN(npc.InteractionRadiusM) {
			return fmt.Errorf("npc %s interaction radius is out of range", npc.ID)
		}
		if npc.Service != "" && npc.Service != "heal" && npc.Service != "supply" && npc.Service != "trade" && npc.Service != "travel" {
			return fmt.Errorf("npc %s has an unknown service %q", npc.ID, npc.Service)
		}
		if len(npc.Quests) > 0 && npc.Service != "" {
			return fmt.Errorf("npc %s cannot combine quests with service %q", npc.ID, npc.Service)
		}
		seen := make(map[string]bool, len(npc.Quests))
		for _, questID := range npc.Quests {
			if questID == "" || seen[questID] {
				return fmt.Errorf("npc %s has a duplicate or empty quest reference", npc.ID)
			}
			seen[questID] = true
		}
		npcByID[npc.ID] = npc
	}
	questByID := make(map[string]questRules, len(quests))
	order := make([]string, 0, len(quests))
	for _, quest := range quests {
		if quest.ID == "" || questByID[quest.ID].ID != "" {
			return fmt.Errorf("quest content has an empty or duplicate quest ID %q", quest.ID)
		}
		if quest.Map != "" && quest.Map != mapID {
			return fmt.Errorf("quest %s belongs to map %s, not %s", quest.ID, quest.Map, mapID)
		}
		giver, ok := npcByID[quest.GiverNPC]
		if !ok {
			return fmt.Errorf("quest %s references unknown giver NPC %s", quest.ID, quest.GiverNPC)
		}
		if len(quest.Objectives) == 0 || len(quest.Objectives) > 4 {
			return fmt.Errorf("quest %s must have 1-4 objectives", quest.ID)
		}
		for _, objective := range quest.Objectives {
			if objective.Kind != "kill" || objective.Monster == "" || objective.Count < 1 || objective.Count > 99 {
				return fmt.Errorf("quest %s has an invalid objective", quest.ID)
			}
			_, localMonster := layout.Combat.Monsters[objective.Monster]
			if !localMonster && !layout.WorldMonsters[objective.Monster] {
				return fmt.Errorf("quest %s references unknown monster %s", quest.ID, objective.Monster)
			}
		}
		if quest.Reward.XP < 1 || quest.Reward.XP > 100000 {
			return fmt.Errorf("quest %s has an invalid xp reward", quest.ID)
		}
		listed := false
		for _, questID := range giver.Quests {
			if questID == quest.ID {
				listed = true
				break
			}
		}
		if !listed {
			return fmt.Errorf("quest %s is not listed by giver NPC %s", quest.ID, giver.ID)
		}
		questByID[quest.ID] = quest
		order = append(order, quest.ID)
	}
	referenced := make(map[string]bool, len(quests))
	for _, npc := range npcs {
		for _, questID := range npc.Quests {
			quest, ok := questByID[questID]
			if !ok {
				return fmt.Errorf("npc %s references unknown quest %s", npc.ID, questID)
			}
			if quest.GiverNPC != npc.ID {
				return fmt.Errorf("npc %s lists quest %s whose giver is %s", npc.ID, questID, quest.GiverNPC)
			}
			if referenced[questID] {
				return fmt.Errorf("quest %s is listed by more than one NPC slot", questID)
			}
			referenced[questID] = true
		}
	}
	return nil
}

func newQuestSystem(layout mapLayout) *questSystem {
	if len(layout.NPCs) == 0 && len(layout.Quests) == 0 && len(layout.WorldQuests) == 0 {
		return nil
	}
	system := &questSystem{
		npcs:        make(map[string]npcRules, len(layout.NPCs)),
		quests:      make(map[string]questRules, len(layout.Quests)),
		worldQuests: make(map[string]questRules, len(layout.WorldQuests)),
	}
	for id, quest := range layout.WorldQuests {
		system.worldQuests[id] = quest
	}
	for _, npc := range layout.NPCs {
		system.npcs[npc.ID] = npc
	}
	for _, quest := range layout.Quests {
		system.quests[quest.ID] = quest
		system.questOrder = append(system.questOrder, quest.ID)
	}
	// Preserve giver listing order for chained quests when the bundle order is
	// not already the same; the compiler emits it in that order.
	ordered := make([]string, 0, len(system.questOrder))
	seen := make(map[string]bool, len(system.questOrder))
	for _, npc := range layout.NPCs {
		for _, questID := range npc.Quests {
			if _, ok := system.quests[questID]; ok && !seen[questID] {
				seen[questID] = true
				ordered = append(ordered, questID)
			}
		}
	}
	for _, questID := range system.questOrder {
		if !seen[questID] {
			ordered = append(ordered, questID)
		}
	}
	system.questOrder = ordered
	return system
}

func (q *questSystem) view(p *player) *questView {
	if q == nil || p == nil {
		return nil
	}
	if len(q.questOrder) == 0 {
		// A map without its own giver still carries progress for quests known
		// elsewhere in the realm; show that carried state without inventing an
		// available quest for the destination map.
		ids := make([]string, 0, len(p.questState))
		for id := range p.questState {
			if _, ok := q.worldQuests[id]; ok {
				ids = append(ids, id)
			}
		}
		sort.Strings(ids)
		for _, id := range ids {
			if p.questState[id].Status == questStatusActive {
				return q.viewRecord(id, p.questState[id])
			}
		}
		if len(ids) > 0 {
			return q.viewRecord(ids[0], p.questState[ids[0]])
		}
		return nil
	}
	for _, questID := range q.questOrder {
		record, ok := p.questState[questID]
		if ok && record.Status == questStatusActive {
			return q.viewRecord(questID, record)
		}
	}
	carried := make([]string, 0)
	for id, record := range p.questState {
		if record.Status == questStatusActive {
			if _, known := q.worldQuests[id]; known && q.quests[id].ID == "" {
				carried = append(carried, id)
			}
		}
	}
	if len(carried) > 0 {
		sort.Strings(carried)
		return q.viewRecord(carried[0], p.questState[carried[0]])
	}
	for _, questID := range q.questOrder {
		if _, ok := p.questState[questID]; !ok {
			return &questView{ID: questID, Status: questStatusAvailable}
		}
	}
	lastID := q.questOrder[len(q.questOrder)-1]
	return q.viewRecord(lastID, p.questState[lastID])
}

func (q *questSystem) viewRecord(questID string, record questRecord) *questView {
	view := &questView{ID: questID, Status: record.Status}
	if len(record.Progress) > 0 {
		view.Progress = append([]int(nil), record.Progress...)
	}
	return view
}

func (q *questSystem) export(p *player) *questProgressState {
	if q == nil || p == nil || len(p.questState) == 0 {
		return nil
	}
	state := &questProgressState{Quests: make(map[string]questRecord, len(p.questState))}
	for id, record := range p.questState {
		state.Quests[id] = questRecord{
			Status:   record.Status,
			Progress: append([]int(nil), record.Progress...),
		}
	}
	return state
}

func (q *questSystem) restore(p *player, saved *questProgressState) error {
	if saved == nil || len(saved.Quests) == 0 {
		p.questState = nil
		return nil
	}
	restored := make(map[string]questRecord, len(saved.Quests))
	for id, record := range saved.Quests {
		rules, ok := q.quests[id]
		if !ok {
			rules, ok = q.worldQuests[id]
		}
		if !ok {
			return fmt.Errorf("saved quest state references unknown quest %s", id)
		}
		if record.Status != questStatusActive && record.Status != questStatusCompleted {
			return fmt.Errorf("saved quest %s has invalid status %q", id, record.Status)
		}
		if len(record.Progress) != len(rules.Objectives) {
			return fmt.Errorf("saved quest %s has invalid objective progress", id)
		}
		for index, value := range record.Progress {
			count := rules.Objectives[index].Count
			if value < 0 || value > count {
				return fmt.Errorf("saved quest %s progress is out of range", id)
			}
			if record.Status == questStatusCompleted && value != count {
				return fmt.Errorf("saved completed quest %s has incomplete progress", id)
			}
		}
		restored[id] = questRecord{
			Status:   record.Status,
			Progress: append([]int(nil), record.Progress...),
		}
	}
	p.questState = restored
	return nil
}

func (q *questSystem) onKill(w *instance, p *player, monster string) {
	if q == nil || p == nil || p.questState == nil || w.combat == nil {
		return
	}
	changed := false
	ids := make([]string, 0, len(p.questState))
	for questID := range p.questState {
		ids = append(ids, questID)
	}
	sort.Strings(ids)
	for _, questID := range ids {
		record := p.questState[questID]
		if record.Status != questStatusActive {
			continue
		}
		rules, ok := q.quests[questID]
		if !ok {
			rules, ok = q.worldQuests[questID]
		}
		if !ok {
			continue
		}
		updated := record
		updated.Progress = append([]int(nil), record.Progress...)
		for index, objective := range rules.Objectives {
			if objective.Kind != "kill" || objective.Monster != monster || index >= len(updated.Progress) {
				continue
			}
			if updated.Progress[index] < objective.Count {
				updated.Progress[index]++
				changed = true
			}
		}
		p.questState[questID] = updated
	}
	if changed {
		p.questVersion++
	}
}

func (q *questSystem) serve(w *instance, p *player, f *fighter, npc npcRules) {
	reason := "healed"
	if npc.Service == "heal" {
		before := f.hp
		f.hp = f.maxHP
		if f.mp < f.maxMP {
			f.mp = f.maxMP
		}
		f.version++
		if w.combat != nil && w.combat.characterActive() && p.fighter != nil {
			if _, ok := w.combat.character.Buffs[buffMoonBless]; ok {
				w.combat.applyBuff(w, p, buffMoonBless, npc.ID)
			}
		}
		w.combat.emitEvent(combatEvent{
			Kind: eventTalk, Source: p.ID, Target: npc.ID, Reason: reason,
			Amount: f.hp - before, X: p.X, Z: p.Z,
		})
		return
	}
	if npc.Service == "supply" {
		before := f.hp
		f.hp = f.maxHP
		if f.mp < f.maxMP {
			f.mp = f.maxMP
		}
		f.version++
		var items []string
		if w.growth != nil {
			items, _ = w.growth.grantSupplyKit(p, f)
		}
		w.combat.emitEvent(combatEvent{
			Kind: eventTalk, Source: p.ID, Target: npc.ID, Reason: "supplied",
			Amount: f.hp - before, Items: items, X: p.X, Z: p.Z,
		})
		return
	}
	if npc.Service == "trade" && w.growth != nil {
		w.growth.trade(w, p, f, npc.ID)
		return
	}
	if npc.Service == "travel" && w.growth != nil {
		w.serveWayfinder(p, f, npc)
		return
	}
	w.combat.emitDenied(p, "unknown_npc")
}

func (q *questSystem) interact(w *instance, p *player, npcID string) {
	if w.combat == nil || p == nil {
		return
	}
	f := w.combat.ensureFighter(p)
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if q == nil {
		w.combat.emitDenied(p, "unknown_npc")
		return
	}
	npc, ok := q.npcs[npcID]
	if !ok {
		w.combat.emitDenied(p, "unknown_npc")
		return
	}
	if math.Hypot(p.X-npc.PositionXZ[0], p.Z-npc.PositionXZ[1]) > npc.InteractionRadiusM+1e-9 {
		w.combat.emitDenied(p, "too_far")
		return
	}
	if npc.Service != "" && len(npc.Quests) == 0 {
		q.serve(w, p, f, npc)
		return
	}
	if len(npc.Quests) == 0 {
		w.combat.emitDenied(p, "unknown_npc")
		return
	}
	for _, questID := range npc.Quests {
		rules, ok := q.quests[questID]
		if !ok {
			continue
		}
		record, started := p.questState[questID]
		if !started {
			if p.questState == nil {
				p.questState = make(map[string]questRecord)
			}
			progress := make([]int, len(rules.Objectives))
			p.questState[questID] = questRecord{Status: questStatusActive, Progress: progress}
			p.questVersion++
			w.combat.emitEvent(combatEvent{
				Kind: eventTalk, Source: p.ID, Target: npcID, Quest: questID, Reason: "accepted", X: p.X, Z: p.Z,
			})
			return
		}
		if record.Status == questStatusCompleted {
			continue
		}
		ready := true
		for index, objective := range rules.Objectives {
			if index >= len(record.Progress) || record.Progress[index] < objective.Count {
				ready = false
				break
			}
		}
		if !ready {
			w.combat.emitEvent(combatEvent{
				Kind: eventTalk, Source: p.ID, Target: npcID, Quest: questID, Reason: "progress", X: p.X, Z: p.Z,
			})
			return
		}
		progress := make([]int, len(rules.Objectives))
		for index, objective := range rules.Objectives {
			progress[index] = objective.Count
		}
		p.questState[questID] = questRecord{Status: questStatusCompleted, Progress: progress}
		p.questVersion++
		if w.growth != nil && rules.Reward.XP > 0 {
			w.growth.grantXP(w, p, rules.Reward.XP)
		}
		if w.growth != nil {
			w.growth.reconcileTitles(w, p, true)
		}
		w.combat.emitEvent(combatEvent{
			Kind: eventTalk, Source: p.ID, Target: npcID, Quest: questID, Reason: "completed",
			Amount: rules.Reward.XP, X: p.X, Z: p.Z,
		})
		return
	}
	lastID := npc.Quests[len(npc.Quests)-1]
	w.combat.emitEvent(combatEvent{
		Kind: eventTalk, Source: p.ID, Target: npcID, Quest: lastID, Reason: "done", X: p.X, Z: p.Z,
	})
}
