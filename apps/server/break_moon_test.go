package main

import "testing"

func TestCharacterBreakStaggerVulnerabilityAndDecay(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, _, _ := h.join()
	h.place(token, 6.4, 0)
	p := h.world.players[token]
	f := p.fighter
	m := monsterByID(t, h, "actor.dummy")
	m.hp = 3000
	w := h.world

	if got := w.combat.monsterPoiseMax(m); got != 40 {
		t.Fatalf("normal monster poise max mismatch: %d", got)
	}
	// 9 basic hits (4 each = 36) must not break a 40-point poise bar.
	for i := 0; i < 9; i++ {
		w.combat.addMonsterBreak(w, p, f, m, w.combat.breakForSkill(""))
	}
	if m.poise != 36 || m.broken != 0 {
		t.Fatalf("partial poise accumulation mismatch: poise=%d broken=%d", m.poise, m.broken)
	}
	// The 10th point fills the bar: stagger interrupts and grants moonlight.
	beforeMoon := f.moonlight
	w.combat.addMonsterBreak(w, p, f, m, w.combat.breakForSkill(""))
	if m.poise != 0 || m.broken != 50 {
		t.Fatalf("break did not trigger stagger: poise=%d broken=%d", m.poise, m.broken)
	}
	if f.moonlight != beforeMoon+20 {
		t.Fatalf("break moonlight gain mismatch: before=%d after=%d", beforeMoon, f.moonlight)
	}
	// Broken targets take +20% damage (破绽) and stop accumulating break.
	hpBefore := m.hp
	if killed := w.combat.applyMonsterDamage(w, p, f, m, 100, false); killed {
		t.Fatalf("unexpected kill during vulnerability check")
	}
	if m.hp != hpBefore-120 {
		t.Fatalf("broken vulnerability mismatch: hp %d -> %d", hpBefore, m.hp)
	}
	if m.poise != 0 {
		t.Fatalf("broken monster must not accumulate poise: %d", m.poise)
	}
	// Stagger expires after 50 ticks and emits a recovery event.
	h.step(51)
	if m.broken != 0 {
		t.Fatalf("stagger did not expire: %d", m.broken)
	}
	// Poise decays after the delay window.
	m.poise = 20
	m.poiseDecay = 2
	for i := 0; i < 40; i++ {
		h.step(1)
	}
	if m.poise != 0 {
		t.Fatalf("poise decay did not reach zero: %d", m.poise)
	}
}

func TestCharacterPoiseReducesControlAndPlayerBreak(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	token, _, _ := h.join()
	p := h.world.players[token]
	f := p.fighter
	w := h.world
	progress := w.growth.ensureProgress(p)
	progress.talents["talent.moon_bulwark"] = 1 // 定力 +8%
	if got := w.growth.calculateStats(p).value("poise"); got != 8 {
		t.Fatalf("poise stat mismatch: %d", got)
	}
	// Stun duration 20 ticks is reduced by 定力 8% -> round(18.4) = 18.
	if ok := w.combat.applyBuff(w, p, "debuff.stunned", "src"); !ok {
		t.Fatalf("stun buff not applied")
	}
	if f.buffs["debuff.stunned"] != 18 {
		t.Fatalf("control duration not reduced by poise: %d", f.buffs["debuff.stunned"])
	}
	w.combat.clearBuffs(p, p.ID, "test")
	// Monster hits accumulate break proportional to damage share of max HP:
	// max HP is 120 + 15 (talent) = 135; 27 / 135 = 20 base, reduced by 定力 8%
	// -> round(18.4) = 18 per hit.
	if f.maxHP != 135 {
		t.Fatalf("talent max hp mismatch: %d", f.maxHP)
	}
	for i := 0; i < 5; i++ {
		f.hp = f.maxHP
		w.combat.hurtPlayerPen(w, p, 27, "actor.dummy", 0)
	}
	if f.poise != 90 || f.breakStun != 0 {
		t.Fatalf("partial player break mismatch: poise=%d stun=%d", f.poise, f.breakStun)
	}
	f.hp = f.maxHP
	w.combat.hurtPlayerPen(w, p, 27, "actor.dummy", 0)
	if f.poise != 0 || f.breakStun != 20 || f.poiseImmune != 160 {
		t.Fatalf("player break did not trigger stagger: poise=%d stun=%d immune=%d", f.poise, f.breakStun, f.poiseImmune)
	}
	if !w.combat.isStunned(f) {
		t.Fatalf("stagger must block actions like a stun")
	}
	// Immunity blocks further accumulation while it lasts.
	f.breakStun = 0
	f.hp = f.maxHP
	w.combat.hurtPlayerPen(w, p, 27, "actor.dummy", 0)
	if f.poise != 0 {
		t.Fatalf("break accumulated during immunity: %d", f.poise)
	}
}

func TestCharacterMoonlightBurstGainDecayAndPersistence(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	p := h.world.players[token]
	f := p.fighter
	m := monsterByID(t, h, "actor.dummy")
	m.hp = 3000
	w := h.world

	if got := w.growth.calculateStats(p).value("moonlight_max"); got != 100 {
		t.Fatalf("base moonlight max mismatch: %d", got)
	}
	w.combat.gainMoonlight(w, p, f, 10)
	if f.moonlight != 10 {
		t.Fatalf("moonlight gain mismatch: %d", f.moonlight)
	}
	// Hitting a monster with a basic attack (3) or skill (5) gains moonlight.
	w.combat.gainMoonlight(w, p, f, w.combat.moonlightHitGain(""))
	w.combat.gainMoonlight(w, p, f, w.combat.moonlightHitGain("skill.flame_wheel"))
	if f.moonlight != 18 {
		t.Fatalf("hit moonlight gain mismatch: %d", f.moonlight)
	}
	// Clamp at the capacity.
	f.moonlight = 95
	w.combat.gainMoonlight(w, p, f, 10)
	if f.moonlight != 100 {
		t.Fatalf("moonlight cap mismatch: %d", f.moonlight)
	}
	// Below the minimum cost the burst is denied without spending moonlight.
	f.moonlight = 40
	f.denyTicks = 0
	w.applyAction(token, peer, actionInput{Seq: 1, Action: "moonlight"})
	h.step(2)
	if ev, ok := findEventReason(h.snap(token).Combat.Events, eventDenied, "not_enough_moonlight"); !ok || ev.Reason != "not_enough_moonlight" {
		t.Fatalf("missing not_enough_moonlight denial: %+v", h.snap(token).Combat.Events)
	}
	if f.moonlight != 40 {
		t.Fatalf("denied burst spent moonlight: %d", f.moonlight)
	}
	// A full gauge releases 200% attack as 月辉 damage that ignores defense.
	h.step(12)
	f.moonlight = 100
	hpBefore := m.hp
	w.applyAction(token, peer, actionInput{Seq: 2, Action: "moonlight"})
	h.step(2)
	state := h.snap(token)
	if ev, ok := findEvent(state.Combat.Events, eventMoonlight); !ok || ev.Amount != 100 {
		t.Fatalf("moonlight burst event missing: %+v", state.Combat.Events)
	}
	// Attack 60 * 100/100 * 200% = 120, no crit/增伤/defense layers involved.
	if m.hp != hpBefore-120 {
		t.Fatalf("moonlight burst damage mismatch: hp %d -> %d", hpBefore, m.hp)
	}
	if f.moonlight != 0 {
		t.Fatalf("burst did not consume the gauge: %d", f.moonlight)
	}
	self := state.Combat.Players[0]
	if self.Moonlight != 0 || self.MoonlightMax != 100 {
		t.Fatalf("snapshot moonlight fields mismatch: %+v", self)
	}
	// Out-of-combat decay: -5 every 20 ticks after 8 s of idle.
	f.moonlight = 50
	f.moonlightIdle = 0
	w.combat.tick = 0
	for i := 0; i < 201; i++ {
		w.combat.tick++
		w.combat.tickPlayerBreakAndMoonlight(w, p, f)
	}
	if f.moonlight != 35 {
		t.Fatalf("moonlight decay mismatch: %d", f.moonlight)
	}
	// Restore clamps untrusted moonlight and break fields.
	highMoon := 9999
	w.combat.restorePlayerCombat(p, &playerCombatState{
		HP: 100, Alive: true, Moonlight: &highMoon, MoonlightIdle: 9999,
		Poise: 500, PoiseImmune: 9999, PoiseDecayIdle: 9999,
	})
	if f.moonlight != 100 || f.poise != 99 || f.poiseImmune != 160 || f.breakStun != 0 {
		t.Fatalf("restore clamp mismatch: moon=%d poise=%d immune=%d stun=%d",
			f.moonlight, f.poise, f.poiseImmune, f.breakStun)
	}
	exported := w.combat.exportPlayerCombat(p)
	if exported.Moonlight == nil || *exported.Moonlight != 100 || exported.Poise != 99 || exported.PoiseImmune != 160 {
		t.Fatalf("export moonlight state mismatch: %+v", exported)
	}
}

func TestCharacterMoonlightBurstPvPUsesCoefficientAndReduction(t *testing.T) {
	h := newCharacterHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 15, Z: 0}})
	tokenA, peerA, _ := h.join()
	tokenB, peerB, _ := h.join()
	h.place(tokenA, 5.0, 0)
	h.place(tokenB, 6.4, 0)
	h.step(2)
	pA := h.world.players[tokenA]
	pB := h.world.players[tokenB]
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 1, Action: "pk", Enabled: true})
	h.world.applyAction(tokenB, peerB, actionInput{Seq: 1, Action: "pk", Enabled: true})
	h.step(2)
	pA.fighter.moonlight = 100
	hpBefore := pB.fighter.hp
	h.world.applyAction(tokenA, peerA, actionInput{Seq: 2, Action: "moonlight"})
	h.step(2)
	// 60 attack * 200% = 120, PvP coefficient 60% -> 72; target has no 免伤.
	if pB.fighter.hp != hpBefore-72 {
		t.Fatalf("pvp moonlight damage mismatch: hp %d -> %d", hpBefore, pB.fighter.hp)
	}
	if pA.fighter.moonlight != 0 {
		t.Fatalf("pvp burst did not spend moonlight: %d", pA.fighter.moonlight)
	}
}
