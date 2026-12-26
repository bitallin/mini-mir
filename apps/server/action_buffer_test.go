package main

import "testing"

// Warrior action-combat input rules: attack-attached skills can be queued at
// any point during the current swing and start in the two-tick recovery-cancel
// window after impact; dedicated casts only buffer near the end and discard
// queued inputs on interrupts.
func TestWarriorSkillBufferCancelsRecoveryAfterImpact(t *testing.T) {
	h := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	learnWarriorSkill(h, token, "skill.half_moon", 1)
	learnWarriorSkill(h, token, "skill.pierce_thrust", 1)
	h.selectTarget(token, peer, 1, "actor.dummy")
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "skill", SkillID: "skill.half_moon"})
	p := h.world.players[token]
	if p.fighter.swing != 18 || p.fighter.swingSkill != "skill.half_moon" {
		t.Fatalf("half_moon did not start: %+v", p.fighter)
	}
	h.step(12) // impact already resolved at tick 4 (base attack window); swing 18 -> 6
	swing, _ := findEvent(h.client(token).pending, eventSkillSwing)
	if p.fighter.swing != 6 || !p.fighter.swingHit {
		t.Fatalf("expected impact resolved mid-swing, swing=%d hit=%v", p.fighter.swing, p.fighter.swingHit)
	}
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "skill", SkillID: "skill.pierce_thrust"})
	if p.fighter.bufferedSkill != "skill.pierce_thrust" {
		t.Fatalf("attack-attached skill was not buffered during the swing: %+v", p.fighter)
	}
	if _, denied := findEventReason(h.client(token).pending, eventDenied, "casting"); denied {
		t.Fatalf("buffered press should not emit casting denial: %+v", h.client(token).pending)
	}
	h.step(4) // ticks 13-15 continue, tick 16 (2 ticks left) cancels recovery and starts pierce
	state := h.snap(token)
	self := state.Combat.Players[0]
	if p.fighter.swingSkill != "skill.pierce_thrust" || p.fighter.bufferedSkill != "" {
		t.Fatalf("buffered skill did not start in the recovery-cancel window: %+v", p.fighter)
	}
	if self.MP != 60-8-9 || self.SkillCDs["skill.half_moon"] <= 0 || self.SkillCDs["skill.pierce_thrust"] <= 0 {
		t.Fatalf("buffered skill resource/cooldown mismatch: %+v", self)
	}
	hit, ok := findEvent(state.Combat.Events, eventHit)
	if !ok || hit.Skill != "skill.half_moon" || hit.Amount != 66 {
		t.Fatalf("half_moon impact missing after buffered follow-up: %+v", state.Combat.Events)
	}
	var nextSwing combatEvent
	foundNext := false
	for _, event := range state.Combat.Events {
		if event.Kind == eventSkillSwing && event.Skill == "skill.pierce_thrust" {
			nextSwing, foundNext = event, true
			break
		}
	}
	// hit on tick 4, swing end tick 18, recovery cancel 2 ticks early -> tick 16.
	if !foundNext || nextSwing.Tick != hit.Tick+12 {
		t.Fatalf("expected pierce swing at the 2-tick recovery cancel: hit=%+v swing=%+v all=%+v",
			hit, nextSwing, state.Combat.Events)
	}
	if swing.Skill != "skill.half_moon" {
		t.Fatalf("first swing event mismatch: %+v", swing)
	}
	if monsterByID(t, h, "actor.dummy").hp != 150-66 {
		t.Fatalf("buffered follow-up resolved too early: hp=%d", monsterByID(t, h, "actor.dummy").hp)
	}
	// The pierce resolves on its own normal timing after starting (allow the
	// next 10 Hz snapshot to flush its impact event).
	h.step(10)
	state = h.snap(token)
	pierce, ok := findEvent(state.Combat.Events, eventHit)
	if !ok || pierce.Skill != "skill.pierce_thrust" || pierce.Amount != 81 {
		t.Fatalf("pierce impact mismatch after buffered start: %+v", state.Combat.Events)
	}
}

func TestWarriorSkillBufferRejectsEarlyPressAndInterrupt(t *testing.T) {
	// Dedicated casts (dash/buff) keep the strict 6-tick buffer window.
	h := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token, peer, _ := h.join()
	h.place(token, 6.4, 0)
	learnWarriorSkill(h, token, "skill.half_moon", 1)
	learnWarriorSkill(h, token, "skill.wild_charge", 1)
	h.selectTarget(token, peer, 1, "actor.dummy")
	h.world.applyAction(token, peer, actionInput{Seq: 2, Action: "skill", SkillID: "skill.wild_charge"})
	h.step(2) // wild_charge cast 14 -> swing 12: outside the 6-tick buffer window
	h.world.applyAction(token, peer, actionInput{Seq: 3, Action: "skill", SkillID: "skill.half_moon"})
	p := h.world.players[token]
	if p.fighter.bufferedSkill != "" {
		t.Fatalf("early press during a dedicated cast was buffered: %+v", p.fighter)
	}
	h.step(2) // flush the denial through the next snapshot
	state := h.snap(token)
	if _, ok := findEventReason(state.Combat.Events, eventDenied, "casting"); !ok {
		t.Fatalf("early press did not emit casting denial: %+v", state.Combat.Events)
	}
	h.step(30)
	state = h.snap(token)
	for _, event := range state.Combat.Events {
		if event.Kind == eventSkillSwing && event.Skill == "skill.half_moon" {
			t.Fatalf("early rejected press still executed: %+v", state.Combat.Events)
		}
	}
	if p.fighter.skillCDs["skill.half_moon"] != 0 {
		t.Fatalf("rejected early press spent skill cooldown: %+v", p.fighter.skillCDs)
	}

	// A buffered follow-up survives until impact, then is cleared by a stun
	// interrupt instead of starting after the stun expires.
	fresh := newWarriorHarness(t, []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	token2, peer2, _ := fresh.join()
	fresh.place(token2, 6.4, 0)
	learnWarriorSkill(fresh, token2, "skill.half_moon", 1)
	learnWarriorSkill(fresh, token2, "skill.pierce_thrust", 1)
	fresh.selectTarget(token2, peer2, 1, "actor.dummy")
	fresh.world.applyAction(token2, peer2, actionInput{Seq: 2, Action: "skill", SkillID: "skill.half_moon"})
	fresh.step(12)
	fresh.world.applyAction(token2, peer2, actionInput{Seq: 3, Action: "skill", SkillID: "skill.pierce_thrust"})
	p2 := fresh.world.players[token2]
	if p2.fighter.bufferedSkill != "skill.pierce_thrust" {
		t.Fatalf("setup failed to buffer pierce: %+v", p2.fighter)
	}
	if p2.fighter.buffs == nil {
		p2.fighter.buffs = make(map[string]int)
	}
	p2.fighter.buffs["debuff.stunned"] = 6
	fresh.step(16)
	state = fresh.snap(token2)
	for _, event := range state.Combat.Events {
		if event.Kind == eventSkillSwing && event.Skill == "skill.pierce_thrust" {
			t.Fatalf("interrupted buffer still executed: %+v", state.Combat.Events)
		}
	}
	if p2.fighter.bufferedSkill != "" || p2.fighter.mp != 60-8+2 {
		t.Fatalf("stun interrupt did not clear buffered action: %+v", p2.fighter)
	}
}
