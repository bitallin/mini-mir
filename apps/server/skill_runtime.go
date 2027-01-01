package main

import (
	"math"
	"sort"
)

// skill_runtime.go owns the data-driven execution layer for warrior skills:
// hit geometry, per-target modifiers, dash movement, control effects, imbue
// detonation and passive procs. combat.go keeps the 20 Hz state machine and
// character.go keeps the rule catalog and stat aggregation.

// skillAttachesToAttack reports whether an active skill is an attack modifier
// rather than an independent cast. Damage and imbue skills ride the normal
// attack swing (attack-speed-scaled window + base impact tick) with no own
// windup; buff, dash and toggle skills keep their dedicated cast windows.
func skillAttachesToAttack(skill characterSkillRules) bool {
	if skill.Kind != characterKindActive {
		return false
	}
	return skill.Effect == characterEffectDamage || skill.Effect == characterEffectImbue
}

func skillShape(skill characterSkillRules) string {
	if skill.Shape != "" {
		return skill.Shape
	}
	if skill.Effect == characterEffectDash {
		return characterShapeDash
	}
	return characterShapeCone
}

func (c *combat) isStunned(f *fighter) bool {
	if f == nil {
		return false
	}
	if f.breakStun > 0 {
		return true
	}
	if len(f.buffs) == 0 || c == nil || c.character == nil {
		return false
	}
	for id, remaining := range f.buffs {
		if remaining <= 0 {
			continue
		}
		if buff, ok := c.character.Buffs[id]; ok && buff.Control == buffControlStun {
			return true
		}
	}
	return false
}

// movePlayerAlong advances a player along a fixed direction. A dash ignores
// other bodies so the charge reaches the target in front; walls and blockers
// still stop it through navigation.
func (c *combat) movePlayerAlong(w *instance, p *player, dx, dz, distance float64) {
	if p == nil || distance <= 0 {
		return
	}
	p.X, p.Z = c.nav.resolveStep(p.X, p.Z, dx*distance, dz*distance, nil)
	if f := p.fighter; f != nil {
		f.lastX, f.lastZ = dx, dz
	}
}

func (c *combat) nearestMonsterInFront(p *player, f *fighter, maxRange, halfAngleDeg float64) *combatMonster {
	if p == nil || f == nil {
		return nil
	}
	half := halfAngleDeg * math.Pi / 180
	cosHalf := math.Cos(half)
	var best *combatMonster
	bestDist := math.Inf(1)
	for _, m := range c.monsters {
		if m.hp <= 0 || m.state == combatStateDead {
			continue
		}
		dx, dz := m.x-p.X, m.z-p.Z
		dist := math.Hypot(dx, dz)
		if dist > maxRange+1e-9 {
			continue
		}
		if dist > 1e-9 && dx*f.aimX+dz*f.aimZ < dist*cosHalf-1e-9 {
			continue
		}
		if dist < bestDist-1e-9 || (math.Abs(dist-bestDist) <= 1e-9 && (best == nil || m.id < best.id)) {
			best, bestDist = m, dist
		}
	}
	return best
}

func lineHits(dx, dz, dist, aimX, aimZ float64, skill characterSkillRules) bool {
	if dist > skill.RangeM+1e-9 {
		return false
	}
	t := dx*aimX + dz*aimZ
	if t < skill.MinRangeM-1e-9 || t > skill.RangeM+1e-9 {
		return false
	}
	perp := math.Abs(dx*aimZ - dz*aimX)
	return perp <= skill.LineWidthM+1e-9
}

func skillSegmentDistance(px, pz, ax, az, bx, bz float64) float64 {
	dx, dz := bx-ax, bz-az
	lengthSq := dx*dx + dz*dz
	if lengthSq <= 1e-12 {
		return math.Hypot(px-ax, pz-az)
	}
	t := ((px-ax)*dx + (pz-az)*dz) / lengthSq
	if t < 0 {
		t = 0
	} else if t > 1 {
		t = 1
	}
	return math.Hypot(px-(ax+dx*t), pz-(az+dz*t))
}

func (c *combat) dashSegmentHits(p *player, f *fighter, x, z float64, skill characterSkillRules) bool {
	if p == nil || f == nil {
		return false
	}
	ax, az := f.dashFromX, f.dashFromZ
	if ax == 0 && az == 0 && p.X == 0 && p.Z == 0 {
		ax, az = p.X, p.Z
	}
	return skillSegmentDistance(x, z, ax, az, p.X, p.Z) <= skill.DashHitRadiusM+1e-9
}

func (c *combat) skillHitsMonster(p *player, f *fighter, m *combatMonster, skill characterSkillRules) (bool, float64) {
	dx, dz := m.x-p.X, m.z-p.Z
	dist := math.Hypot(dx, dz)
	switch skillShape(skill) {
	case characterShapeLine:
		return lineHits(dx, dz, dist, f.aimX, f.aimZ, skill), dist
	case characterShapeDash:
		return c.dashSegmentHits(p, f, m.x, m.z, skill), dist
	default:
		if dist > skill.RangeM+1e-9 {
			return false, dist
		}
		if dist <= 1e-9 {
			return true, dist
		}
		half := skill.HalfAngleDeg * math.Pi / 180
		return dx*f.aimX+dz*f.aimZ >= dist*math.Cos(half)-1e-9, dist
	}
}

func (c *combat) skillHitsPlayer(p *player, f *fighter, target *player, skill characterSkillRules) (bool, float64) {
	dx, dz := target.X-p.X, target.Z-p.Z
	dist := math.Hypot(dx, dz)
	switch skillShape(skill) {
	case characterShapeLine:
		return lineHits(dx, dz, dist, f.aimX, f.aimZ, skill), dist
	case characterShapeDash:
		return c.dashSegmentHits(p, f, target.X, target.Z, skill), dist
	default:
		if dist > skill.RangeM+1e-9 {
			return false, dist
		}
		if dist <= 1e-9 {
			return true, dist
		}
		half := skill.HalfAngleDeg * math.Pi / 180
		return dx*f.aimX+dz*f.aimZ >= dist*math.Cos(half)-1e-9, dist
	}
}

func applySkillModifiers(base int, skill characterSkillRules, dist float64, hp, maxHP int) int {
	if base <= 0 {
		return base
	}
	multiplier := 1.0
	if skill.FarBonusPercent > 0 && dist >= skill.FarDistanceM-1e-9 {
		multiplier *= 1.0 + float64(skill.FarBonusPercent)/100.0
	}
	if skill.ExecuteThresholdPercent > 0 && maxHP > 0 && hp*100 <= maxHP*skill.ExecuteThresholdPercent {
		multiplier *= 1.0 + float64(skill.ExecuteBonusPercent)/100.0
	}
	if multiplier == 1.0 {
		return base
	}
	return roundDamage(float64(base) * multiplier)
}

func scaledImbuePercent(skill characterSkillRules, level int) int {
	if level < 1 {
		level = 1
	}
	if level > skill.MaxLevel {
		level = skill.MaxLevel
	}
	percent := skill.ImbueBonusPercent + (level-1)*skill.ImbueBonusPerLevel
	if percent > 600 {
		percent = 600
	}
	if percent < 0 {
		percent = 0
	}
	return percent
}

func (c *combat) canHitPlayerPvP(w *instance, p, candidate *player) bool {
	if w == nil || p == nil || candidate == nil || candidate == p || candidate.fighter == nil || !candidate.fighter.alive {
		return false
	}
	if c.nav.inSafeZone(p.X, p.Z) || c.nav.inSafeZone(candidate.X, candidate.Z) {
		return false
	}
	if w.duels != nil && w.duels.opponent(p.ID) == candidate.ID {
		return true
	}
	if c.characterActive() && w.growth != nil {
		mine := w.growth.ensureProgress(p)
		theirs := w.growth.ensureProgress(candidate)
		return mine.pkMode == pkModeFree && theirs.pkMode == pkModeFree
	}
	return false
}

func (c *combat) applyTargetBuffToMonster(w *instance, p *player, m *combatMonster, skill characterSkillRules) {
	if skill.TargetBuff == "" || m == nil || m.hp <= 0 || m.state == combatStateDead || c.character == nil {
		return
	}
	buff, ok := c.character.Buffs[skill.TargetBuff]
	if !ok {
		return
	}
	if buff.Control == buffControlStun {
		m.warning = 0
		m.warningTotal = 0
		m.pattern, m.offset = "", 0
		m.windupShape, m.windupRadius, m.windupNova = "", 0, false
		m.recover = max(m.recover, buff.DurationTicks)
		m.state = combatStateRecover
		m.aimX, m.aimZ = 0, 0
		c.emitEvent(combatEvent{
			Kind: eventStun, Source: p.ID, Target: m.id, Skill: skill.ID,
			Duration: buff.DurationTicks, X: m.x, Z: m.z,
		})
		return
	}
	if m.buffs == nil {
		m.buffs = make(map[string]int)
	}
	m.buffs[skill.TargetBuff] = buff.DurationTicks
	c.emitEvent(combatEvent{
		Kind: eventBuff, Source: p.ID, Target: m.id, Buff: skill.TargetBuff,
		Duration: buff.DurationTicks, X: m.x, Z: m.z,
	})
}

// monsterVulnerability translates active debuffs on a monster into incoming
// damage multipliers using the same catalog numbers players see: negative
// defense adds generic vulnerability and negative <element>_resist adds
// vulnerability for that element. Monsters have no defense stat of their own,
// so this keeps 破甲/日灼 meaningful in PvE without shifting baseline damage.
func (c *combat) monsterVulnerability(m *combatMonster, element string) float64 {
	if m == nil || len(m.buffs) == 0 || c == nil || c.character == nil {
		return 1.0
	}
	bonus := 0
	for id, remaining := range m.buffs {
		if remaining <= 0 {
			continue
		}
		buff, ok := c.character.Buffs[id]
		if !ok {
			continue
		}
		if value := -buff.Effects["defense"]; value > 0 {
			bonus += value
		}
		if element != "" {
			if value := -buff.Effects[element+"_resist"]; value > 0 {
				bonus += value
			}
		}
	}
	if bonus <= 0 {
		return 1.0
	}
	if bonus > 200 {
		bonus = 200
	}
	return 1.0 + float64(bonus)/100.0
}

func (c *combat) resolveSkillSwing(w *instance, p *player, f *fighter, skill characterSkillRules) {
	switch skill.Effect {
	case characterEffectBuff:
		if skill.SelfBuff != "" {
			c.applyBuff(w, p, skill.SelfBuff, p.ID)
		}
		return
	case characterEffectImbue:
		// Fire Sword is a normal attack swing carrying the imbue: resolve the
		// weapon hit (and any old imbue/proc), then refresh the fire blade.
		c.resolvePlayerSwing(w, p, f)
		if skill.SelfBuff != "" {
			c.applyBuff(w, p, skill.SelfBuff, p.ID)
		}
		return
	case characterEffectDash:
		c.resolveDashSwing(w, p, f, skill)
		return
	}
	level := 1
	if c.characterActive() {
		level = max(1, c.skillLevel(p, skill.ID))
	}
	damage := f.swingDamage
	if damage <= 0 {
		damage = max(1, c.rules.AttackDamage*scaledSkillPercent(skill, level)/100)
	}
	hit := false
	var primaryMonster *combatMonster
	var primaryPlayer *player
	for _, m := range c.monsters {
		if m.hp <= 0 || m.state == combatStateDead {
			continue
		}
		ok, dist := c.skillHitsMonster(p, f, m, skill)
		if !ok {
			continue
		}
		hit = true
		if primaryMonster == nil {
			primaryMonster = m
		}
		base := applySkillModifiers(damage, skill, dist, m.hp, m.maxHealth(c.profile.Monsters[m.template]))
		final, crit := c.outgoingMonsterDamage(p, f, base, skill.ID)
		c.applyMonsterDamageEvent(w, p, f, m, final, crit, eventHit, skill.ID, "")
		if m.hp > 0 {
			c.applyTargetBuffToMonster(w, p, m, skill)
		}
	}
	hitPlayers := make(map[string]bool)
	hitPlayer := func(opponent *player) {
		if opponent == nil || hitPlayers[opponent.ID] || opponent == p || opponent.fighter == nil || !opponent.fighter.alive ||
			c.nav.inSafeZone(opponent.X, opponent.Z) {
			return
		}
		ok, dist := c.skillHitsPlayer(p, f, opponent, skill)
		if !ok {
			return
		}
		hit = true
		hitPlayers[opponent.ID] = true
		if primaryPlayer == nil {
			primaryPlayer = opponent
		}
		base := applySkillModifiers(damage, skill, dist, opponent.fighter.hp, opponent.fighter.maxHP)
		final, crit := c.outgoingPlayerDamage(p, base, skill.ID)
		c.emitEvent(combatEvent{
			Kind: eventHit, Source: p.ID, Target: opponent.ID, Amount: final, Crit: crit, Skill: skill.ID,
			X: opponent.X, Z: opponent.Z,
		})
		c.hurtPlayerPen(w, opponent, final, p.ID, skill.ArmorPenPercent)
		if c.characterActive() && f.alive {
			c.gainMoonlight(w, p, f, c.moonlightHitGain(skill.ID))
			if opponent.fighter.alive {
				c.applyBreakToPlayer(w, p, opponent, c.breakForSkill(skill.ID), p.ID)
			}
		}
		if opponent.fighter.alive && skill.TargetBuff != "" {
			c.applyBuff(w, opponent, skill.TargetBuff, p.ID)
		}
	}
	if w.duels != nil {
		if opponentID := w.duels.opponent(p.ID); opponentID != "" {
			hitPlayer(w.playerByID(opponentID))
		}
	}
	if c.characterActive() && w.growth != nil && !c.nav.inSafeZone(p.X, p.Z) {
		if mine := w.growth.ensureProgress(p); mine.pkMode == pkModeFree {
			for _, candidate := range c.sortedPlayers(w) {
				if candidate == p || hitPlayers[candidate.ID] || candidate.fighter == nil || !candidate.fighter.alive {
					continue
				}
				theirs := w.growth.ensureProgress(candidate)
				if theirs.pkMode == pkModeFree {
					hitPlayer(candidate)
				}
			}
		}
	}
	if !hit {
		c.emit(eventMiss, p.ID, "", 0, p.X, p.Z, f.aimX, f.aimZ)
	}
	// Damage skills may also leave a timed self buff after the impact.
	if skill.SelfBuff != "" {
		c.applyBuff(w, p, skill.SelfBuff, p.ID)
	}
	if hit {
		c.consumeImbue(w, p, f, primaryMonster, primaryPlayer)
	}
}

func (c *combat) resolveDashSwing(w *instance, p *player, f *fighter, skill characterSkillRules) {
	level := 1
	if c.characterActive() {
		level = max(1, c.skillLevel(p, skill.ID))
	}
	damage := f.swingDamage
	if damage <= 0 {
		damage = max(1, c.rules.AttackDamage*scaledSkillPercent(skill, level)/100)
	}
	hit := false
	var primaryMonster *combatMonster
	var primaryPlayer *player
	for _, m := range c.monsters {
		if m.hp <= 0 || m.state == combatStateDead {
			continue
		}
		ok, dist := c.skillHitsMonster(p, f, m, skill)
		if !ok {
			continue
		}
		hit = true
		if primaryMonster == nil {
			primaryMonster = m
		}
		base := applySkillModifiers(damage, skill, dist, m.hp, m.maxHealth(c.profile.Monsters[m.template]))
		final, crit := c.outgoingMonsterDamage(p, f, base, skill.ID)
		c.applyMonsterDamageEvent(w, p, f, m, final, crit, eventHit, skill.ID, "")
		if m.hp > 0 {
			c.applyTargetBuffToMonster(w, p, m, skill)
		}
	}
	hitPlayers := make(map[string]bool)
	hitPlayer := func(opponent *player) {
		if opponent == nil || hitPlayers[opponent.ID] || opponent == p || opponent.fighter == nil || !opponent.fighter.alive ||
			c.nav.inSafeZone(opponent.X, opponent.Z) {
			return
		}
		ok, dist := c.skillHitsPlayer(p, f, opponent, skill)
		if !ok {
			return
		}
		hit = true
		hitPlayers[opponent.ID] = true
		if primaryPlayer == nil {
			primaryPlayer = opponent
		}
		base := applySkillModifiers(damage, skill, dist, opponent.fighter.hp, opponent.fighter.maxHP)
		final, crit := c.outgoingPlayerDamage(p, base, skill.ID)
		c.emitEvent(combatEvent{
			Kind: eventHit, Source: p.ID, Target: opponent.ID, Amount: final, Crit: crit, Skill: skill.ID,
			X: opponent.X, Z: opponent.Z,
		})
		c.hurtPlayerPen(w, opponent, final, p.ID, skill.ArmorPenPercent)
		if c.characterActive() && f.alive {
			c.gainMoonlight(w, p, f, c.moonlightHitGain(skill.ID))
			if opponent.fighter.alive {
				c.applyBreakToPlayer(w, p, opponent, c.breakForSkill(skill.ID), p.ID)
			}
		}
		if opponent.fighter.alive && skill.TargetBuff != "" {
			c.applyBuff(w, opponent, skill.TargetBuff, p.ID)
		}
	}
	if w.duels != nil {
		if opponentID := w.duels.opponent(p.ID); opponentID != "" {
			hitPlayer(w.playerByID(opponentID))
		}
	}
	if c.characterActive() && w.growth != nil && !c.nav.inSafeZone(p.X, p.Z) {
		if mine := w.growth.ensureProgress(p); mine.pkMode == pkModeFree {
			for _, candidate := range c.sortedPlayers(w) {
				if candidate == p || hitPlayers[candidate.ID] || candidate.fighter == nil || !candidate.fighter.alive {
					continue
				}
				theirs := w.growth.ensureProgress(candidate)
				if theirs.pkMode == pkModeFree {
					hitPlayer(candidate)
				}
			}
		}
	}
	if !hit {
		c.emit(eventMiss, p.ID, "", 0, p.X, p.Z, f.aimX, f.aimZ)
	}
	f.dashTicks = 0
	if hit {
		c.consumeImbue(w, p, f, primaryMonster, primaryPlayer)
	}
}

// consumeImbue detonates the active fire-blade buff on the next damaging hit.
func (c *combat) consumeImbue(w *instance, p *player, f *fighter, primaryMonster *combatMonster, primaryPlayer *player) {
	if !c.characterActive() || p == nil || f == nil || !f.alive || len(f.buffs) == 0 {
		return
	}
	buffIDs := make([]string, 0, len(f.buffs))
	for id := range f.buffs {
		buffIDs = append(buffIDs, id)
	}
	sort.Strings(buffIDs)
	var imbueSkill characterSkillRules
	var imbueID string
	found := false
	for _, id := range buffIDs {
		if f.buffs[id] <= 0 {
			continue
		}
		skillID, ok := c.imbueByBuff[id]
		if !ok {
			continue
		}
		skill, ok := c.skills[skillID]
		if !ok {
			continue
		}
		imbueSkill, imbueID, found = skill, id, true
		break
	}
	if !found {
		return
	}
	delete(f.buffs, imbueID)
	f.version++
	c.emitEvent(combatEvent{
		Kind: eventBuff, Source: p.ID, Target: p.ID, Buff: imbueID, Reason: "consumed", X: p.X, Z: p.Z,
	})
	if c.growth != nil {
		c.growth.syncMax(p, f)
	}
	level := max(1, c.skillLevel(p, imbueSkill.ID))
	percent := scaledImbuePercent(imbueSkill, level)
	attack := c.rules.AttackDamage
	if c.growth != nil {
		attack = c.growth.attack(p)
	}
	bonusBase := max(1, attack*percent/100)
	px, pz := p.X, p.Z
	if primaryMonster != nil {
		px, pz = primaryMonster.x, primaryMonster.z
	} else if primaryPlayer != nil {
		px, pz = primaryPlayer.X, primaryPlayer.Z
	}
	if primaryMonster != nil {
		final, crit := c.outgoingMonsterDamage(p, f, bonusBase, imbueSkill.ID)
		if primaryMonster.hp > 0 {
			c.applyMonsterDamageEvent(w, p, f, primaryMonster, final, crit, eventSkillProc, imbueSkill.ID, "fire_blade")
		} else {
			// The triggering hit was lethal: the imbue is still consumed and
			// reports overkill on the primary while splashing living neighbors.
			c.emitEvent(combatEvent{
				Kind: eventSkillProc, Source: p.ID, Target: primaryMonster.id, Amount: final, Crit: crit,
				Skill: imbueSkill.ID, Reason: "fire_blade", X: primaryMonster.x, Z: primaryMonster.z,
			})
		}
	} else if primaryPlayer != nil && primaryPlayer.fighter != nil && primaryPlayer.fighter.alive {
		final, crit := c.outgoingPlayerDamage(p, bonusBase, imbueSkill.ID)
		c.emitEvent(combatEvent{
			Kind: eventSkillProc, Source: p.ID, Target: primaryPlayer.ID, Amount: final, Crit: crit,
			Skill: imbueSkill.ID, Reason: "fire_blade", X: primaryPlayer.X, Z: primaryPlayer.Z,
		})
		c.hurtPlayerPen(w, primaryPlayer, final, p.ID, 0)
		if c.characterActive() && f.alive {
			c.gainMoonlight(w, p, f, c.moonlightHitGain(imbueSkill.ID))
			if primaryPlayer.fighter.alive {
				c.applyBreakToPlayer(w, p, primaryPlayer, c.breakForSkill(imbueSkill.ID), p.ID)
			}
		}
	}
	splashPercent := imbueSkill.ImbueSplashPercent
	if splashPercent <= 0 {
		splashPercent = 60
	}
	splashBase := max(1, bonusBase*splashPercent/100)
	if splashBase <= 0 || imbueSkill.ImbueRadiusM <= 0 {
		return
	}
	for _, m := range c.monsters {
		if m == primaryMonster || m.hp <= 0 || m.state == combatStateDead {
			continue
		}
		if math.Hypot(m.x-px, m.z-pz) > imbueSkill.ImbueRadiusM+1e-9 {
			continue
		}
		final, crit := c.outgoingMonsterDamage(p, f, splashBase, imbueSkill.ID)
		c.applyMonsterDamageEvent(w, p, f, m, final, crit, eventHit, imbueSkill.ID, "splash")
	}
	for _, candidate := range c.sortedPlayers(w) {
		if candidate == p || candidate == primaryPlayer || !c.canHitPlayerPvP(w, p, candidate) {
			continue
		}
		if math.Hypot(candidate.X-px, candidate.Z-pz) > imbueSkill.ImbueRadiusM+1e-9 {
			continue
		}
		final, crit := c.outgoingPlayerDamage(p, splashBase, imbueSkill.ID)
		c.emitEvent(combatEvent{
			Kind: eventHit, Source: p.ID, Target: candidate.ID, Amount: final, Crit: crit,
			Skill: imbueSkill.ID, X: candidate.X, Z: candidate.Z,
		})
		c.hurtPlayerPen(w, candidate, final, p.ID, 0)
		if c.characterActive() && f.alive {
			c.gainMoonlight(w, p, f, c.moonlightHitGain(imbueSkill.ID))
			if candidate.fighter.alive {
				c.applyBreakToPlayer(w, p, candidate, c.breakForSkill(imbueSkill.ID), p.ID)
			}
		}
	}
}

func (c *combat) triggerBasicAttackProcs(w *instance, p *player, f *fighter, m *combatMonster, opponent *player) {
	if !c.characterActive() || c.growth == nil || p == nil || f == nil || !f.alive {
		return
	}
	progress := c.growth.ensureProgress(p)
	ids := make([]string, 0, len(progress.skills))
	for id := range progress.skills {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	for _, id := range ids {
		skill, ok := c.character.Skills[id]
		if !ok || skill.Kind != characterKindPassive || skill.Proc == nil || skill.Proc.Trigger != "basic_attack" {
			continue
		}
		level := progress.skills[id]
		if level < 1 {
			continue
		}
		chance := skill.Proc.ChancePercent + (level-1)*skill.Proc.ChancePerLevel
		if chance <= 0 {
			continue
		}
		if chance > 100 {
			chance = 100
		}
		misses := 0
		if f.procMisses != nil {
			misses = f.procMisses[id]
		}
		triggered := skill.Proc.PityMisses > 0 && misses >= skill.Proc.PityMisses
		if !triggered {
			roll := 0
			if c.rng != nil {
				roll = c.rng.Intn(100)
			}
			triggered = roll < chance
		}
		if !triggered {
			if skill.Proc.PityMisses > 0 {
				if f.procMisses == nil {
					f.procMisses = make(map[string]int)
				}
				f.procMisses[id] = misses + 1
			}
			continue
		}
		if f.procMisses != nil {
			delete(f.procMisses, id)
		}
		percent := skill.Proc.DamagePercent + (level-1)*skill.Proc.DamagePerLevel
		attack := c.rules.AttackDamage
		if c.growth != nil {
			attack = c.growth.attack(p)
		}
		base := max(1, attack*percent/100)
		if m != nil {
			final, crit := c.outgoingMonsterDamage(p, f, base, id)
			if m.hp > 0 {
				c.applyMonsterDamageEvent(w, p, f, m, final, crit, eventSkillProc, id, "proc")
			} else if m.state == combatStateDead {
				// The base swing killed the target; the proc still rolled on the
				// hit and reports overkill so feedback and triggers stay consistent.
				c.emitEvent(combatEvent{
					Kind: eventSkillProc, Source: p.ID, Target: m.id, Amount: final, Crit: crit,
					Skill: id, Reason: "proc", X: m.x, Z: m.z,
				})
			}
		} else if opponent != nil && opponent.fighter != nil && opponent.fighter.alive {
			final, crit := c.outgoingPlayerDamage(p, base, id)
			c.emitEvent(combatEvent{
				Kind: eventSkillProc, Source: p.ID, Target: opponent.ID, Amount: final, Crit: crit,
				Skill: id, Reason: "proc", X: opponent.X, Z: opponent.Z,
			})
			c.hurtPlayerPen(w, opponent, final, p.ID, 0)
			if c.characterActive() && f.alive {
				c.gainMoonlight(w, p, f, c.moonlightHitGain(id))
				if opponent.fighter.alive {
					c.applyBreakToPlayer(w, p, opponent, c.breakForSkill(id), p.ID)
				}
			}
		}
	}
}

func (c *combat) triggerBasicHitEffects(w *instance, p *player, f *fighter, m *combatMonster, opponent *player) {
	if m != nil && m.hp <= 0 && m.state != combatStateDead {
		return
	}
	if opponent != nil && (opponent.fighter == nil || !opponent.fighter.alive) {
		return
	}
	c.consumeImbue(w, p, f, m, opponent)
	c.triggerBasicAttackProcs(w, p, f, m, opponent)
}
