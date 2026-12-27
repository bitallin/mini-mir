package main

import (
	"fmt"
	"strconv"
)

// The HUD consumable belt holds six item-definition shortcuts. Only usable
// consumables (kind=consumable with a use rule) may be bound, so future
// teleport stones or potions become bindable by content alone.
const (
	consumableBarSlots   = 6
	eventConsumableBind  = "consumable_assign"
	consumableBindAssign = "assigned"
	consumableBindClear  = "cleared"
)

// defaultConsumableBarItems seeds new and legacy characters with the core
// consumables in a reading order; missing items in a profile are skipped.
var defaultConsumableBarItems = []string{"item.health_potion", "item.return_scroll", "item.random_scroll"}

func consumableBarItem(item itemRules) bool {
	return itemKindOf(item) == kindConsumable && item.Use != nil && validUseRules(*item.Use)
}

func (g *growth) defaultConsumableBar() []string {
	bar := make([]string, consumableBarSlots)
	next := 0
	for _, id := range defaultConsumableBarItems {
		item, ok := g.profile.Items[id]
		if !ok || !consumableBarItem(item) || next >= consumableBarSlots {
			continue
		}
		bar[next] = id
		next++
	}
	return bar
}

func (g *growth) ensureConsumableBar(progress *progressState) []string {
	if progress == nil {
		return make([]string, consumableBarSlots)
	}
	if len(progress.consumableBar) != consumableBarSlots {
		progress.consumableBar = g.defaultConsumableBar()
	}
	return progress.consumableBar
}

func (g *growth) consumableBarFor(progress *progressState) []string {
	return append([]string(nil), g.ensureConsumableBar(progress)...)
}

func (g *growth) restoreConsumableBar(progress *progressState, saved *playerProgressState) error {
	if progress == nil || saved == nil {
		return nil
	}
	if len(saved.ConsumableBar) == 0 {
		progress.consumableBar = g.defaultConsumableBar()
		return nil
	}
	if len(saved.ConsumableBar) != consumableBarSlots {
		return fmt.Errorf("saved consumable bar has an invalid length")
	}
	bar := make([]string, consumableBarSlots)
	seen := make(map[string]bool, consumableBarSlots)
	for index, id := range saved.ConsumableBar {
		if id == "" {
			continue
		}
		item, ok := g.profile.Items[id]
		if !ok || !consumableBarItem(item) {
			return fmt.Errorf("saved consumable bar item %s is not consumable", id)
		}
		if seen[id] {
			return fmt.Errorf("saved consumable bar repeats %s", id)
		}
		seen[id] = true
		bar[index] = id
	}
	progress.consumableBar = bar
	return nil
}

// assignConsumable binds a consumable definition to one of the six belt slots
// or clears it. Binding the same item elsewhere moves it, mirroring the skill
// quickbar so an item never occupies two slots.
func (w *instance) assignConsumable(p *player, f *fighter, slotStr, itemID string) {
	if p == nil || f == nil || w == nil || w.combat == nil || w.growth == nil {
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	slot, err := strconv.Atoi(slotStr)
	if err != nil || slot < 0 || slot >= consumableBarSlots {
		w.combat.emitDenied(p, "invalid_slot")
		return
	}
	if itemID != "" {
		item, ok := w.growth.profile.Items[itemID]
		if !ok || !consumableBarItem(item) {
			w.combat.emitDenied(p, "not_consumable")
			return
		}
	}
	progress := w.growth.ensureProgress(p)
	bar := w.growth.ensureConsumableBar(progress)
	if itemID != "" {
		for index, assigned := range bar {
			if assigned == itemID && index != slot {
				bar[index] = ""
			}
		}
	}
	if bar[slot] == itemID {
		return
	}
	bar[slot] = itemID
	f.version++
	reason := consumableBindAssign
	if itemID == "" {
		reason = consumableBindClear
	}
	w.combat.emitEvent(combatEvent{
		Kind: eventConsumableBind, Source: p.ID, Slot: strconv.Itoa(slot), Item: itemID, Reason: reason,
	})
}
