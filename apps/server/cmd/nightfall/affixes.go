package main

// New class rewards roll once when the encounter creates the ground item.
// A missing (zero) line is also how pre-affix weapons remain readable.
type affixRange struct{ low, high int }

func (r affixRange) roll(n func(int) int) int { return r.low + n(r.high-r.low+1) }
func (r affixRange) allows(v int) bool        { return v == 0 || v >= r.low && v <= r.high }

var (
	edgeRange   = affixRange{2, 5}
	guardRange  = affixRange{2, 4}
	spiritRange = affixRange{6, 12}
)

func (w *weapon) rollAffixes(n func(int) int) {
	ticket := n(100)
	count := 1
	if w.Kind == "crown" {
		count = 2
		if ticket < 35 {
			count++
		}
	} else if ticket < 5 {
		count = 3
	} else if ticket < 30 {
		count = 2
	}
	pool := [...]struct {
		slot   *int
		bounds affixRange
	}{{&w.Edge, edgeRange}, {&w.Guard, guardRange}, {&w.Spirit, spiritRange}}
	for i := 0; i < count; i++ {
		j := i + n(len(pool)-i)
		pool[i], pool[j] = pool[j], pool[i]
		*pool[i].slot = pool[i].bounds.roll(n)
	}
}

func (w weapon) validAffixes(classed bool) bool {
	lines := 0
	for _, v := range [...]int{w.Edge, w.Guard, w.Spirit} {
		if v != 0 {
			lines++
		}
	}
	if lines == 0 {
		return true
	}
	return classed && (w.Kind == "moon" || w.Kind == "crown" && lines >= 2) &&
		edgeRange.allows(w.Edge) && guardRange.allows(w.Guard) && spiritRange.allows(w.Spirit)
}

func gearPower(attack, defense, spirit int) int { return 5*attack + 3*defense + spirit }
func (w weapon) power() int                     { return gearPower(w.attack(), w.Guard, w.Spirit) }
