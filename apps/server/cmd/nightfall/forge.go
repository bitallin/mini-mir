package main

import "slices"

// The class trial sends the same prices it uses for settlement.
type forgeRules struct {
	Relics                  map[string]relicRule
	Costs                   []int
	Attack, HoundGold       int
	PairDefense, FullAttack int
	Salvage                 map[string]int
}

var forge = forgeRules{
	Relics: relics, PairDefense: 3, FullAttack: 6,
	Costs: []int{30, 60, 90}, Attack: 3, HoundGold: 5,
	Salvage: map[string]int{"moon": 30, "crown": 60},
}

func (w weapon) attack() int { return w.Bonus + w.Edge + w.Rank*forge.Attack }

// Order belongs to one seat and survives reconnects. Seq alone is connection-local.
// The item, wallet and order advance together in the party revision.
func (p *encounter) work(in intent) bool {
	f := p.Field
	bag := f.Bag
	if f.Job == nil || bag == nil || p.HP == 0 || p.Swing > 0 || p.Loot || (f.Locked && !p.Cleared) || in.Order != bag.Orders+1 {
		return false
	}
	if in.Action != "enhance" && in.Action != "salvage" {
		if !bag.changeRelic(in) {
			return false
		}
		bag.Orders++
		p.setGear(p.Upgraded)
		return true
	}
	for i, w := range bag.Items {
		if w.ID != in.ItemID || w.Kind == "leaf" {
			continue
		}
		switch in.Action {
		case "enhance":
			if w.Rank >= len(forge.Costs) || bag.Gold < forge.Costs[w.Rank] {
				return false
			}
			bag.Gold -= forge.Costs[w.Rank]
			bag.Items[i].Rank++
			if w.ID == bag.Equipped {
				p.setGear(true)
			}
		case "salvage":
			if w.ID == bag.Equipped {
				return false
			}
			bag.Gold += forge.Salvage[w.Kind]
			bag.Items = slices.Delete(bag.Items, i, i+1)
			f.HasMoon = len(bag.Items) > 1
		default:
			return false
		}
		bag.Orders++
		return true
	}
	return false
}
