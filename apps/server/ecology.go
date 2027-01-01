package main

import "math"

type ecologyRules struct {
	Role  string `json:"role"`
	Elite int    `json:"elite,omitempty"`
	Rare  int    `json:"rare,omitempty"`
}

func (m *combatMonster) maxHealth(r monsterRules) int {
	switch m.rank {
	case "elite":
		return r.Stats.MaxHP * 3 / 2
	case "rare":
		return r.Stats.MaxHP * 2
	}
	return r.Stats.MaxHP
}

func (c *combat) rollRank(m *combatMonster, r monsterRules) {
	m.rank = ""
	m.attackCount = 0
	if r.Ecology.Elite+r.Ecology.Rare > 0 && r.Boss == nil && c.rng != nil {
		roll := c.rng.Intn(100)
		if roll < r.Ecology.Rare {
			m.rank = "rare"
		} else if roll < r.Ecology.Rare+r.Ecology.Elite {
			m.rank = "elite"
		}
	}
	m.hp = m.maxHealth(r)
}

// Captains protect nearby followers. Killing or breaking the captain opens
// a damage window. Guards only block frontal strikes during their wind-up.
func (c *combat) formationDamage(m *combatMonster, p *player, damage int) int {
	role := c.profile.Monsters[m.template].Ecology.Role
	if m.broken > 0 || role == "" {
		return damage
	}
	switch role {
	case "guard":
		if p != nil && m.state == combatStateWindup && (p.X-m.x)*m.aimX+(p.Z-m.z)*m.aimZ > 0 {
			return max(1, damage*70/100)
		}
	case "hunter", "caster", "procession":
		protector := "captain"
		if role == "procession" {
			protector = "guard"
		}
		for _, other := range c.monsters {
			if other.hp > 0 && other.broken == 0 && c.profile.Monsters[other.template].Ecology.Role == protector && math.Hypot(other.x-m.x, other.z-m.z) <= 3.5 {
				return max(1, damage*80/100)
			}
		}
	}
	return damage
}

// Commit aim, footprint and offset once. Neither target movement nor a phase
// change during the warning can redirect a pending strike.
func (m *combatMonster) planPattern(r monsterRules, dist float64) {
	m.pattern, m.offset = "", 0
	role := r.Ecology.Role
	if role == "" {
		return
	}
	if r.Boss != nil {
		enraged := monsterEnraged(m, r)
		if !m.windupNova && !enraged {
			return
		}
		switch role {
		case "procession":
			m.pattern = "lane"
			if enraged && m.windupNova {
				m.pattern = "cross"
			}
		case "miasma":
			m.pattern = "pool"
			m.offset = dist
			if enraged && m.windupNova {
				m.pattern = "blight"
			}
		case "foundry":
			m.pattern = "cross"
			if enraged && m.windupNova {
				m.pattern = "star"
			}
		case "ravens":
			m.pattern = "wings"
			if enraged && !m.windupNova {
				m.pattern = "lane"
			}
		case "eclipse":
			m.pattern = "hollow"
			if enraged && m.windupNova {
				m.pattern = "eclipse"
			} else if !m.windupNova {
				m.pattern = "pool"
				m.offset = dist
			}
		}
	} else {
		m.attackCount++
		switch {
		case m.rank == "rare" && m.attackCount%2 == 0:
			m.pattern = "hollow"
			m.windupRadius = math.Max(m.windupRadius, 3.3)
		case m.rank == "elite" && m.attackCount%2 == 0, role == "captain":
			m.pattern = "lane"
			m.windupRadius += 0.8
		case role == "caster":
			m.pattern = "pool"
			m.offset = dist
		}
	}
	if m.pattern != "" {
		m.windupShape = "ring"
		m.warningTotal = max(m.warningTotal, 20)
	}
}

// Resolve once per cast, never per group member. A missed furnace slam
// rewards everyone with a break window; poison only heals from actual hits.
func (c *combat) finishSignature(w *instance, m *combatMonster, r monsterRules, hits int, target *player) {
	if !m.windupNova || m.hp <= 0 || m.broken > 0 || r.Boss == nil {
		return
	}
	switch r.Ecology.Role {
	case "foundry":
		if hits == 0 && target != nil && target.fighter.alive && !c.nav.inSafeZone(target.X, target.Z) {
			c.addMonsterBreak(w, target, target.fighter, m, c.monsterPoiseMax(m))
		}
	case "miasma":
		if hits > 0 {
			amount := min(r.Stats.MaxHP-m.hp, r.Stats.MaxHP/50)
			if amount > 0 {
				m.hp += amount
				c.emitEvent(combatEvent{Kind: eventHeal, Source: m.id, Target: m.id, Amount: amount, X: m.x, Z: m.z, Reason: "miasma"})
			}
		}
	}
}

// Distances are in metres in the locked attack frame. Keep the client
// coverage mask in combat_telegraph_ring.gdshader in sync with this function.
func patternHit(pattern string, side, forward, radius float64) bool {
	d := math.Hypot(side, forward)
	if d > radius+1e-9 {
		return false
	}
	switch pattern {
	case "lane":
		return math.Abs(side) <= 0.85 && forward >= -0.45
	case "cross", "star":
		if math.Abs(side) <= 0.72 || math.Abs(forward) <= 0.72 {
			return true
		}
		return pattern == "star" && math.Abs(math.Abs(side)-math.Abs(forward)) <= 0.7
	case "pool":
		return d <= radius*0.53
	case "blight":
		return d <= radius*0.38 || d >= radius*0.76
	case "wings":
		return d <= 1.65 || math.Abs(side) >= 0.85
	case "hollow":
		return d >= radius*0.49
	case "eclipse":
		return d <= radius*0.32 || d >= radius*0.72
	}
	return true
}

// A bonus roll never replaces a quest drop or the first guaranteed weapon.
// Rare monsters prefer local set pieces, otherwise the highest local tier.
func (g *growth) rewardRank(w *instance, p *player, m *combatMonster) {
	if m.rank == "" {
		return
	}
	if m.rank == "elite" {
		// Reuse the ordinary weights. Reserving the targeted roll for rares
		// avoids flooding the market with one-percent set pieces.
		if g.rng.Intn(100) >= 35 {
			return
		}
		reward := g.profile.Monsters[m.template]
		total := 0
		for _, d := range reward.Drops {
			total += d.Weight
		}
		if total > 0 {
			g.spawnDrop(w, p, m, reward.dropAt(g.rng.Intn(total)))
		}
		return
	}
	best := -1
	var pool []string
	for _, drop := range g.profile.Monsters[m.template].Drops {
		item := g.profile.Items[drop.Item]
		if itemKindOf(item) != kindEquipment || drop.Weight <= 0 {
			continue
		}
		score := item.Tier
		if item.SetID != "" && g.profile.Exchanges[drop.Item].Rank == "base" {
			score = 11
		}
		if score > best {
			best = score
			pool = pool[:0]
		}
		if score == best {
			pool = append(pool, drop.Item)
		}
	}
	if len(pool) > 0 {
		g.spawnDrop(w, p, m, pool[g.rng.Intn(len(pool))])
	}
}
