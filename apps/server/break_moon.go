package main

import "math"

// break_moon.go owns the two signature 势 mechanics of the attribute system:
// 破势 (break meter → 失衡/破绽) and 月辉 (moonlight gauge → 月辉解放).
// character.go keeps the catalog and final stat values; combat.go keeps the
// 20 Hz state machine and calls into these helpers from its hit/tick hooks.

const (
	eventBreak     = "break"
	eventMoonlight = "moonlight"
)

// breakForSkill returns the break pressure a hit with skillID applies. An
// empty skill id is a basic attack.
func (c *combat) breakForSkill(skillID string) int {
	if c == nil || c.character == nil {
		return 0
	}
	if skillID == "" {
		return c.character.Rules.BasicAttackBreak
	}
	if skill, ok := c.skills[skillID]; ok {
		return skill.BreakValue
	}
	return 0
}

func (c *combat) monsterPoiseMax(m *combatMonster) int {
	if m == nil || c == nil || c.profile == nil {
		return 1
	}
	rules := c.profile.Monsters[m.template]
	if rules.PoiseMax > 0 {
		return rules.PoiseMax
	}
	if rules.Boss != nil && c.character != nil {
		return max(1, c.character.Rules.MonsterPoiseBoss)
	}
	if c.character != nil {
		return max(1, c.character.Rules.MonsterPoiseNormal)
	}
	return 40
}

func (c *combat) monsterStaggerTicks(m *combatMonster) int {
	if c == nil || c.character == nil {
		return 1
	}
	if rules, ok := c.profile.Monsters[m.template]; ok && rules.Boss != nil {
		return max(1, c.character.Rules.BossStaggerTicks)
	}
	return max(1, c.character.Rules.MonsterStaggerTicks)
}

func (c *combat) playerPoiseMax() int {
	if c == nil || c.character == nil {
		return 100
	}
	return max(1, c.character.Rules.PlayerPoiseMax)
}

// addMonsterBreak accumulates break pressure on a monster. Filling the meter
// interrupts its current action and enters 失衡 for a short window during which
// the monster takes bonus damage (破绽).
func (c *combat) addMonsterBreak(w *instance, p *player, f *fighter, m *combatMonster, base int) {
	if !c.characterActive() || m == nil || m.hp <= 0 || m.state == combatStateDead || base <= 0 || m.broken > 0 {
		return
	}
	power := 0
	if c.growth != nil && p != nil {
		power = c.growth.calculateStats(p).value("break_power")
	}
	amount := max(1, int(math.Round(float64(base)*float64(100+power)/100.0)))
	m.poise += amount
	m.poiseDecay = max(0, c.character.Rules.BreakDecayDelayTicks)
	if m.poise < c.monsterPoiseMax(m) {
		return
	}
	m.poise = 0
	m.poiseDecay = 0
	m.broken = c.monsterStaggerTicks(m)
	if m.state == combatStateWindup || m.state == combatStateRecover || m.state == combatStateChase {
		m.state = combatStateIdle
	}
	m.warning, m.warningTotal, m.recover, m.target = 0, 0, 0, ""
	m.windupShape, m.windupRadius, m.windupNova = "", 0, false
	m.aimX, m.aimZ = 0, 0
	source := ""
	if p != nil {
		source = p.ID
	}
	c.emitEvent(combatEvent{
		Kind: eventBreak, Source: source, Target: m.id, Amount: amount, Duration: m.broken,
		Reason: "broken", X: m.x, Z: m.z,
	})
	if p != nil && f != nil && f.alive {
		c.gainMoonlight(w, p, f, c.character.Rules.MoonlightGainBreak)
		c.triggerDawnSigil(w, p, f)
	}
}

// applyBreakToPlayer accumulates break pressure on a player from either a
// monster hit (attacker nil) or a PvP hit. 定力 reduces both the accumulation
// and the resulting stagger length; after a stagger the victim is immune for a
// short window to prevent chain control.
func (c *combat) applyBreakToPlayer(w *instance, attacker, target *player, base int, source string) {
	if !c.characterActive() || target == nil || target.fighter == nil || !target.fighter.alive || base <= 0 {
		return
	}
	f := target.fighter
	if f.poiseImmune > 0 || f.breakStun > 0 {
		return
	}
	power := 0
	if attacker != nil && attacker.fighter != nil && c.growth != nil {
		power = c.growth.calculateStats(attacker).value("break_power")
	}
	poise := 0
	if c.growth != nil {
		poise = min(c.growth.calculateStats(target).value("poise"), 90)
	}
	amount := max(1, int(math.Round(float64(base)*float64(100+power)/100.0*float64(100-poise)/100.0)))
	f.poise += amount
	f.poiseIdle = max(0, c.character.Rules.BreakDecayDelayTicks)
	f.version++
	if f.poise < c.playerPoiseMax() {
		return
	}
	f.poise = 0
	f.poiseIdle = 0
	f.poiseImmune = max(0, c.character.Rules.PlayerBreakImmunity)
	f.breakStun = max(1, c.character.Rules.PlayerStaggerTicks)
	f.swing, f.swingTotal, f.swingImpact = 0, 0, 0
	f.swingTarget, f.swingSkill, f.swingHit = "", "", false
	f.bufferedSkill, f.dashTicks = "", 0
	f.attackHeld, f.attackPending = false, false
	c.emitEvent(combatEvent{
		Kind: eventBreak, Source: source, Target: target.ID, Amount: amount, Duration: f.breakStun,
		Reason: "broken", X: target.X, Z: target.Z,
	})
	if attacker != nil && attacker.fighter != nil && attacker.fighter.alive {
		c.gainMoonlight(w, attacker, attacker.fighter, c.character.Rules.MoonlightGainBreak)
		c.triggerDawnSigil(w, attacker, attacker.fighter)
	}
}

// tickPlayerBreakAndMoonlight advances timers that are not tied to a buff:
// stagger stun, break immunity, break decay and out-of-combat moon decay.
func (c *combat) tickPlayerBreakAndMoonlight(w *instance, p *player, f *fighter) {
	if f == nil || !c.characterActive() {
		return
	}
	rules := c.character.Rules
	if f.breakStun > 0 {
		f.breakStun--
		f.version++
	}
	if f.poiseImmune > 0 {
		f.poiseImmune--
		f.version++
	}
	if f.poise > 0 {
		if f.poiseIdle > 0 {
			f.poiseIdle--
		} else if step := max(1, rules.BreakDecayStepTicks); c.tick%uint64(step) == 0 {
			f.poise = max(0, f.poise-rules.BreakDecayAmount)
			f.version++
		}
	} else if f.poiseIdle != 0 {
		f.poiseIdle = 0
	}
	f.moonlightIdle++
	if f.moonlight > 0 && f.moonlightIdle >= rules.MoonlightDecayDelay && rules.MoonlightDecayAmount > 0 {
		if step := max(1, rules.MoonlightDecayStep); c.tick%uint64(step) == 0 {
			f.moonlight = max(0, f.moonlight-rules.MoonlightDecayAmount)
			f.version++
		}
	}
}

// moonlightHitGain returns the base moonlight gained per landed hit: basic
// attacks use the attack value, any active skill or proc uses the skill value.
func (c *combat) moonlightHitGain(skillID string) int {
	if c == nil || c.character == nil {
		return 0
	}
	if skillID == "" {
		return c.character.Rules.MoonlightGainAttack
	}
	return c.character.Rules.MoonlightGainSkill
}

// gainMoonlight adds moonlight scaled by 月辉获取 and clamps it to 月辉上限.
func (c *combat) gainMoonlight(w *instance, p *player, f *fighter, base int) {
	if !c.characterActive() || p == nil || f == nil || !f.alive || base <= 0 || c.growth == nil {
		return
	}
	stats := c.growth.calculateStats(p)
	limit := max(1, stats.value("moonlight_max"))
	if f.moonlight >= limit {
		return
	}
	gain := max(1, int(math.Round(float64(base)*float64(100+stats.value("moonlight_gain"))/100.0)))
	before := f.moonlight
	f.moonlight = min(limit, f.moonlight+gain)
	f.moonlightIdle = 0
	if f.moonlight != before {
		f.version++
	}
}

// startMoonlightBurst spends the whole moonlight gauge (at least the minimum)
// to release an area burst that ignores defense, resistances, critical hits and
// generic damage bonuses; only 月辉增伤, 免伤 and the PvP coefficient apply.
func (c *combat) startMoonlightBurst(w *instance, p *player, f *fighter) {
	if !c.characterActive() || p == nil || f == nil || !f.alive || c.growth == nil {
		return
	}
	if c.isStunned(f) {
		c.denySkill(p, f, "stunned")
		return
	}
	rules := c.character.Rules
	if c.nav.inSafeZone(p.X, p.Z) {
		if f.denyTicks == 0 {
			c.emit(eventDenied, p.ID, "", 0, p.X, p.Z, 0, 0)
			f.denyTicks = 10
		}
		return
	}
	if f.moonlight < rules.MoonlightCostMin {
		c.denySkill(p, f, "not_enough_moonlight")
		return
	}
	spent := f.moonlight
	f.moonlight = 0
	f.moonlightIdle = 0
	f.version++
	stats := c.growth.calculateStats(p)
	if params, ok := c.setEffectParams(p, setEffectMoonResonance); ok {
		if refund := spent * params["refund_percent"] / 100; refund > 0 {
			f.moonlight = min(max(1, stats.value("moonlight_max")), refund)
			f.moonlightIdle = 0
			f.version++
		}
	}
	if c.hasUniqueEffect(p, uniqueMoonHaste) {
		c.applyBuff(w, p, buffMoonHaste, p.ID)
	}
	if c.hasUniqueEffect(p, uniqueMoonStride) {
		c.applyBuff(w, p, buffMoonStride, p.ID)
	}
	raw := float64(stats.Attack) * (float64(spent) / 100.0) * (float64(rules.MoonlightBurstPercent) / 100.0) *
		(1.0 + float64(stats.value("moonlight_power"))/100.0)
	base := max(1, int(math.Round(raw)))
	radius := rules.MoonlightBurstRadiusM
	c.noteCombat(p)
	c.emitEvent(combatEvent{
		Kind: eventMoonlight, Source: p.ID, Target: "", Amount: spent, Duration: spent,
		Reason: "burst", X: p.X, Z: p.Z, AimX: f.lastX, AimZ: f.lastZ,
	})
	for _, m := range c.monsters {
		if m.hp <= 0 || m.state == combatStateDead {
			continue
		}
		if math.Hypot(m.x-p.X, m.z-p.Z) > radius+1e-9 {
			continue
		}
		c.applyMoonlightMonsterDamage(w, p, f, m, base)
	}
	for _, candidate := range c.sortedPlayers(w) {
		if candidate == p || candidate.fighter == nil || !candidate.fighter.alive {
			continue
		}
		if math.Hypot(candidate.X-p.X, candidate.Z-p.Z) > radius+1e-9 {
			continue
		}
		if !c.canHitPlayerPvP(w, p, candidate) {
			continue
		}
		scaled := max(1, int(math.Round(float64(base)*float64(rules.PvPDamageCoefficient)/100.0)))
		final := c.mitigateMoonlight(candidate, scaled)
		c.emitEvent(combatEvent{
			Kind: eventHit, Source: p.ID, Target: candidate.ID, Amount: final, Reason: "moonlight",
			X: candidate.X, Z: candidate.Z,
		})
		c.hurtPlayerMoonlight(w, candidate, final, p.ID)
	}
}

// applyMoonlightMonsterDamage deals 月辉 burst damage to a monster: it skips
// monster vulnerability and break accumulation and simply applies 免伤 (if the
// monster ever gains one) before running the shared death bookkeeping.
func (c *combat) applyMoonlightMonsterDamage(w *instance, p *player, f *fighter, m *combatMonster, damage int) bool {
	if m == nil || m.hp <= 0 || damage <= 0 {
		return false
	}
	c.noteCombat(p)
	before := m.hp
	m.hp = max(0, m.hp-damage)
	rules := c.profile.Monsters[m.template]
	if rules.Boss != nil {
		if m.damageBy == nil {
			m.damageBy = make(map[string]int)
		}
		m.damageBy[p.ID] += damage
	}
	c.emitEvent(combatEvent{
		Kind: eventHit, Source: p.ID, Target: m.id, Amount: damage, Reason: "moonlight",
		X: m.x, Z: m.z,
	})
	if rules.Boss != nil && m.hp > 0 && before*100 > rules.Stats.MaxHP*rules.Boss.EnrageHPPercent &&
		m.hp*100 <= rules.Stats.MaxHP*rules.Boss.EnrageHPPercent {
		c.emit(eventEnrage, m.id, "", 0, m.x, m.z, 0, 0)
	}
	if m.hp == 0 {
		c.monsterKilled(w, p, f, m, rules)
		return true
	}
	if m.state == combatStateIdle || m.state == combatStateReturn {
		m.state = combatStateChase
		m.target = p.ID
	}
	return false
}
