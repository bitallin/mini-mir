package main

import "math"

// gear_effects.go owns the 传世 (unique equipment) rule effects and the two
// named set mechanisms (余烬回响 / 月相共鸣). Each effect is evaluated from the
// authoritative equipped state, never stored on the item instance, so swapping
// gear immediately switches it off; repeated copies of the same effect never
// stack.

const (
	setEffectEmberEcho     = "ember_echo"
	setEffectMoonResonance = "moon_resonance"
	setEffectCritPursuit   = "crit_pursuit"
	reasonCritPursuit      = "crit_pursuit"

	uniqueMoonHaste  = "effect.moon_haste"
	uniqueStillNight = "effect.still_night"
	uniqueFrostVow   = "effect.frost_vow"
	uniqueVigilSeal  = "effect.vigil_seal"
	uniqueDawnSigil  = "effect.dawn_sigil"
	uniqueMoonStride = "effect.moon_stride"

	buffMoonHaste  = "buff.moon_haste"
	buffMoonStride = "buff.moon_stride"
)

// setEffectParams returns the params of an active set mechanism threshold.
func (c *combat) setEffectParams(p *player, effect string) (map[string]int, bool) {
	if c == nil || p == nil || c.growth == nil || !c.characterActive() {
		return nil, false
	}
	return c.growth.activeSetEffect(c.growth.ensureProgress(p), effect)
}

// hasUniqueEffect reports whether the player currently equips a 传世 item with
// the given rule effect.
func (c *combat) hasUniqueEffect(p *player, effectID string) bool {
	if c == nil || p == nil || c.growth == nil || !c.characterActive() {
		return false
	}
	return c.growth.hasEquippedEffect(c.growth.ensureProgress(p), effectID)
}

// resolveCritPursuit implements the 赤潮 follow-up mechanic: consecutive
// critical hits within window_ticks arm a strike for percent of attack. A
// lethal crit still counts toward the streak; when the armed strike has no
// living original target it redirects to the nearest living enemy in target
// range. The follow-up goes through the normal hit pipeline but never extends
// or breaks the streak itself.
func (c *combat) resolveCritPursuit(w *instance, p *player, f *fighter, m *combatMonster, crit bool, reason string) {
	if c == nil || p == nil || f == nil || m == nil || reason == reasonCritPursuit {
		return
	}
	params, active := c.setEffectParams(p, setEffectCritPursuit)
	if !active {
		f.critStreak = 0
		return
	}
	if !crit {
		f.critStreak = 0
		return
	}
	if f.critStreak > 0 && c.tick-f.critStreakTick > uint64(params["window_ticks"]) {
		f.critStreak = 0
	}
	f.critStreak++
	f.critStreakTick = c.tick
	if f.critStreak < params["crits"] {
		return
	}
	f.critStreak = 0
	target := m
	if target.hp <= 0 || target.state == combatStateDead {
		target = c.pursuitTarget(p)
	}
	if target == nil {
		return
	}
	base := max(1, int(math.Round(float64(c.growth.attack(p))*float64(params["percent"])/100.0)))
	final, crit := c.outgoingMonsterDamage(p, f, base, "")
	c.applyMonsterDamageEvent(w, p, f, target, final, crit, eventHit, "", reasonCritPursuit)
}

// pursuitTarget picks the living monster nearest to the player within target
// select range, breaking ties by id.
func (c *combat) pursuitTarget(p *player) *combatMonster {
	var best *combatMonster
	bestDist := math.Inf(1)
	for _, m := range c.monsters {
		if m == nil || m.hp <= 0 || m.state == combatStateDead {
			continue
		}
		dist := math.Hypot(p.X-m.x, p.Z-m.z)
		if dist > c.rules.TargetSelectRangeM+1e-9 {
			continue
		}
		if dist < bestDist-1e-9 || (math.Abs(dist-bestDist) <= 1e-9 && (best == nil || m.id < best.id)) {
			best, bestDist = m, dist
		}
	}
	return best
}

// monsterHasDebuff reports whether any active buff on a monster is a debuff
// (灼烧/日灼/破甲/霜蚀/眩晕...), used by 余烬回响.
func (c *combat) monsterHasDebuff(m *combatMonster) bool {
	if c == nil || c.character == nil || m == nil {
		return false
	}
	for id, remaining := range m.buffs {
		if remaining <= 0 {
			continue
		}
		if buff, ok := c.character.Buffs[id]; ok && buff.Kind == "debuff" {
			return true
		}
	}
	return false
}

// triggerDawnSigil heals the attacker for 8% of max HP whenever their hit
// causes 失衡 (破晓徽).
func (c *combat) triggerDawnSigil(w *instance, p *player, f *fighter) {
	if p == nil || f == nil || !f.alive || f.maxHP <= 0 || !c.hasUniqueEffect(p, uniqueDawnSigil) {
		return
	}
	heal := max(1, f.maxHP*8/100)
	before := f.hp
	f.hp = min(f.maxHP, f.hp+heal)
	if f.hp == before {
		return
	}
	f.version++
	c.emitEvent(combatEvent{
		Kind: eventHeal, Source: p.ID, Target: p.ID, Amount: f.hp - before, Reason: "dawn_sigil",
		X: p.X, Z: p.Z,
	})
}
