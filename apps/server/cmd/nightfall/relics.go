package main

// A character owns at most one of each bound relic. Save only ownership,
// rank and worn state. All modifiers are derived from the server catalog.
type relic struct {
	Rank int
	Worn bool
}

type relicRule struct {
	Attack, Defense, AttackStep, DefenseStep int
}

var relics = map[string]relicRule{
	"helm":   {Defense: 6, DefenseStep: 2},
	"armor":  {Defense: 10, DefenseStep: 2},
	"amulet": {Attack: 4, AttackStep: 2},
	"ring":   {Attack: 7, AttackStep: 2},
}

func (f *hunt) unlock(id string) {
	if f.Job == nil || f.Bag == nil {
		return
	}
	if f.Bag.Relics == nil {
		f.Bag.Relics = make(map[string]relic)
	}
	if _, owned := f.Bag.Relics[id]; !owned {
		f.Bag.Relics[id] = relic{}
	}
}

func (f *hunt) applyRelics() {
	f.Defense, f.SetCount = 0, 0
	for id, item := range f.Bag.Relics {
		if !item.Worn {
			continue
		}
		f.SetCount++
		r := relics[id]
		f.Attack += r.Attack + item.Rank*r.AttackStep
		f.Defense += r.Defense + item.Rank*r.DefenseStep
	}
	if f.SetCount >= 2 {
		f.Defense += forge.PairDefense
	}
	if f.SetCount >= 4 {
		f.Attack += forge.FullAttack
	}
}

// Called only after the same safety and durable order checks as weapon forging.
func (bag *inventory) changeRelic(in intent) bool {
	if in.Action == "wear_all" {
		changed := false
		for id, r := range bag.Relics {
			if !r.Worn {
				changed = true
				r.Worn = true
				bag.Relics[id] = r
			}
		}
		return changed
	}
	r, owned := bag.Relics[in.ItemID]
	if !owned {
		return false
	}
	switch in.Action {
	case "wear", "remove":
		worn := in.Action == "wear"
		if r.Worn == worn {
			return false
		}
		r.Worn = worn
	case "temper":
		if r.Rank >= len(forge.Costs) || bag.Gold < forge.Costs[r.Rank] {
			return false
		}
		bag.Gold -= forge.Costs[r.Rank]
		r.Rank++
	default:
		return false
	}
	bag.Relics[in.ItemID] = r
	return true
}
