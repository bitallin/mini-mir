package main

import (
	"crypto/rand"
	"math/big"
)

const capacity = 6

type weapon struct {
	ID, Kind            string
	Bonus               int
	Rank                int `json:",omitempty"`
	Edge, Guard, Spirit int `json:",omitempty"`
}

type inventory struct {
	Relics   map[string]relic `json:",omitempty"`
	Items    []weapon
	Equipped string
	Gold     int `json:",omitempty"`
	Orders   int `json:",omitempty"`
}

func starter() *inventory {
	return &inventory{Items: []weapon{{ID: "starter", Kind: "leaf"}}, Equipped: "starter"}
}

func randomBelow(limit int) int {
	roll, err := rand.Int(rand.Reader, big.NewInt(int64(limit)))
	if err != nil {
		panic(err)
	}
	return int(roll.Int64())
}

func moon(id string) weapon {
	return weapon{ID: id, Kind: "moon", Bonus: 31 + randomBelow(10)}
}

func (bag *inventory) find(id string) (weapon, bool) {
	for _, item := range bag.Items {
		if item.ID == id {
			return item, true
		}
	}
	return weapon{}, false
}

func (p *encounter) equip(id string) bool {
	bag := p.Field.Bag
	w, ok := bag.find(id)
	if !ok {
		return false
	}
	bag.Equipped = id
	p.setGear(w.Kind == "moon" || w.Kind == "crown")
	return true
}

// The ground instance becomes the inventory instance, including its original roll.
func (p *encounter) collect(w weapon) bool {
	bag := p.Field.Bag
	old, _ := bag.find(bag.Equipped)
	if _, dup := bag.find(w.ID); dup || len(bag.Items) >= capacity {
		return false
	}
	bag.Items = append(bag.Items, w)
	p.Field.HasMoon = true
	if w.power() > old.power() {
		p.JustEquipped = p.equip(w.ID)
	}
	return true
}

func (d *duo) eligible(i int) bool {
	f := d.players[i].Field
	if f.Bag == nil {
		return !f.HasMoon
	}
	return len(f.Bag.Items) < capacity
}

func (d *duo) preferred(i int) bool {
	if d.owner == 0 {
		return true
	}
	j := d.owner - 1
	a, b := d.players[i].Field.Bag, d.players[j].Field.Bag
	if a != nil && len(a.Items) != len(b.Items) {
		return len(a.Items) < len(b.Items)
	}
	return d.damage[i] > d.damage[j] || (d.damage[i] == d.damage[j] && d.first == i+1)
}
