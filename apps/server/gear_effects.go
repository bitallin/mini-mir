package main

import "math"

// gear_effects.go owns the 传世 (unique equipment) rule effects and the named
// set mechanisms (余烬回响 / 月相共鸣 / 连击追击 / 承伤反击 / 潮涌). Each effect
// is evaluated from the authoritative equipped state, never stored on the item
// instance, so swapping gear immediately switches it off; repeated copies of
// the same effect never stack.

const (
	setEffectEmberEcho     = "ember_echo"
	setEffectMoonResonance = "moon_resonance"
	setEffectCritPursuit   = "crit_pursuit"
	reasonCritPursuit      = "crit_pursuit"
	setEffectNightRetort   = "night_retort"
	reasonNightRetort      = "night_retort"
	setEffectTideSurge     = "tide_surge"

	uniqueMoonHaste  = "effect.moon_haste"
	uniqueStillNight = "effect.still_night"
	uniqueFrostVow   = "effect.frost_vow"
	uniqueVigilSeal  = "effect.vigil_seal"
	uniqueDawnSigil  = "effect.dawn_sigil"
	uniqueMoonStride = "effect.moon_stride"

	buffMoonHaste  = "buff.moon_haste"
	buffMoonStride = "buff.moon_stride"
)

// clearInactiveSetEffects removes transient school state as soon as the set
// threshold that granted it is no longer equipped. Every field is derived from
// authoritative equipment, so re-equipping later starts from a clean slate.
func (g *growth) clearInactiveSetEffects(p *player, f *fighter) {
	if g == nil || p == nil || f == nil {
		return
	}
	progress := g.ensureProgress(p)
	changed := false
	if _, active := g.activeSetEffect(progress, setEffectCritPursuit); !active {
		if f.critStreak != 0 || f.critStreakTick != 0 {
			f.critStreak, f.critStreakTick = 0, 0
			changed = true
		}
	}
	if _, active := g.activeSetEffect(progress, setEffectNightRetort); !active {
		if f.retortStacks != 0 || f.vowWard != 0 {
			f.retortStacks, f.vowWard = 0, 0
			changed = true
		}
	}
	if _, active := g.activeSetEffect(progress, setEffectTideSurge); !active {
		if f.tideTicks != 0 || f.tideHaste != 0 || f.tideCredit != 0 {
			f.tideTicks, f.tideHaste, f.tideCredit = 0, 0, 0
			changed = true
		}
	}
	if changed {
		f.version++
	}
}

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

// resolveNightRetort implements the 长夜守誓 retort mechanic: each monster hit
// taken adds one vow stack, and reaching hits stacks releases a counter strike
// on the nearest living monster in target range for percent of attack while
// healing heal_percent of max HP. When no target is in range the full stack
// waits for the next hit.
func (c *combat) resolveNightRetort(w *instance, p *player, f *fighter) {
	if c == nil || w == nil || p == nil || f == nil {
		return
	}
	params, active := c.setEffectParams(p, setEffectNightRetort)
	if !active {
		f.retortStacks = 0
		return
	}
	f.retortStacks++
	if f.retortStacks < params["hits"] {
		return
	}
	target := c.pursuitTarget(p)
	if target == nil {
		f.retortStacks = params["hits"]
		return
	}
	f.retortStacks = 0
	base := max(1, int(math.Round(float64(c.growth.attack(p))*float64(params["percent"])/100.0)))
	final, crit := c.outgoingMonsterDamage(p, f, base, "")
	c.applyMonsterDamageEvent(w, p, f, target, final, crit, eventHit, "", reasonNightRetort)
	if !f.alive || params["heal_percent"] <= 0 {
		return
	}
	heal := max(1, f.maxHP*params["heal_percent"]/100)
	before := f.hp
	f.hp = min(f.maxHP, f.hp+heal)
	restored := f.hp - before
	if f.hp != before {
		f.version++
		c.emitEvent(combatEvent{
			Kind: eventHeal, Source: p.ID, Target: p.ID, Amount: restored, Reason: reasonNightRetort,
			X: p.X, Z: p.Z,
		})
	}
	overflow := heal - restored
	if overflow > 0 {
		beforeWard := f.vowWard
		f.vowWard = min(heal, f.vowWard+overflow)
		if f.vowWard != beforeWard {
			f.version++
			c.emitEvent(combatEvent{
				Kind: eventWard, Source: p.ID, Target: p.ID, Amount: f.vowWard - beforeWard,
				Reason: "overflow", X: p.X, Z: p.Z,
			})
		}
	}
}

// grantMoonlightBurstRefund applies the 月相共鸣 / 潮涌 post-burst rules: both
// return refund_percent of the spent moonlight, and 潮涌 also opens a timed
// window in which skill cooldowns recover faster (resolved in stepPlayers).
func (c *combat) grantMoonlightBurstRefund(p *player, f *fighter, spent, limit int) {
	refund := 0
	if params, ok := c.setEffectParams(p, setEffectMoonResonance); ok {
		refund = spent * params["refund_percent"] / 100
	}
	if params, ok := c.setEffectParams(p, setEffectTideSurge); ok {
		refund = max(refund, spent*params["refund_percent"]/100)
		f.tideTicks, f.tideHaste, f.tideCredit = params["window_ticks"], params["haste_percent"], 0
	}
	if refund > 0 {
		f.moonlight = min(max(1, limit), refund)
		f.moonlightIdle = 0
		f.version++
	}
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
