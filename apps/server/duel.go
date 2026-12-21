package main

import (
	"crypto/rand"
	"math"
	"sort"
)

const (
	eventDuel     = "duel"
	duelInviteTTL = 300 // 15 seconds at 20 Hz
)

type duelInvite struct {
	from    string
	to      string
	expires uint64
}

type duelSystem struct {
	invites map[string]duelInvite
	active  map[string]string
}

func newDuelSystem() *duelSystem {
	return &duelSystem{invites: make(map[string]duelInvite), active: make(map[string]string)}
}

func (d *duelSystem) inDuel(playerID string) bool {
	if d == nil {
		return false
	}
	_, ok := d.active[playerID]
	return ok
}

func (d *duelSystem) opponent(playerID string) string {
	if d == nil {
		return ""
	}
	return d.active[playerID]
}

func (w *instance) playerByID(id string) *player {
	for _, p := range w.players {
		if p.ID == id {
			return p
		}
	}
	return nil
}

func (w *instance) activePlayerByID(id string) *player {
	p := w.playerByID(id)
	if p == nil || p.connection == nil || p.connection.ctx.Err() != nil {
		return nil
	}
	return p
}

func (d *duelSystem) emit(w *instance, source, target, reason string, x, z float64) {
	if w == nil || w.combat == nil {
		return
	}
	w.combat.emitEvent(combatEvent{
		Kind: eventDuel, Source: source, Target: target, Reason: reason, X: x, Z: z,
	})
}

func (d *duelSystem) clear(w *instance, playerID string) {
	if d == nil {
		return
	}
	p := w.playerByID(playerID)
	x, z := 0.0, 0.0
	if p != nil {
		x, z = p.X, p.Z
	}
	keys := make([]string, 0, len(d.invites))
	for key := range d.invites {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	for _, key := range keys {
		invite := d.invites[key]
		if invite.from != playerID && invite.to != playerID {
			continue
		}
		delete(d.invites, key)
		other := invite.to
		if invite.to == playerID {
			other = invite.from
		}
		d.emit(w, playerID, other, "cancelled", x, z)
	}
	if opponent, ok := d.active[playerID]; ok {
		delete(d.active, playerID)
		delete(d.active, opponent)
		d.emit(w, opponent, playerID, "cancelled", x, z)
	}
}

func (d *duelSystem) disconnect(w *instance, playerID string) {
	d.clear(w, playerID)
}

func (d *duelSystem) step(w *instance) {
	if d == nil || w == nil || w.tick == 0 {
		return
	}
	keys := make([]string, 0, len(d.invites))
	for key, invite := range d.invites {
		if w.tick >= invite.expires {
			keys = append(keys, key)
		}
	}
	sort.Strings(keys)
	for _, key := range keys {
		invite := d.invites[key]
		delete(d.invites, key)
		d.emit(w, invite.from, invite.to, "cancelled", 0, 0)
	}
}

func (d *duelSystem) handleAction(w *instance, token string, p *player, targetID string) {
	if d == nil || w == nil || w.combat == nil || p == nil {
		return
	}
	f := w.combat.ensureFighter(p)
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if targetID == "" {
		if invite, ok := d.invites[p.ID]; ok {
			delete(d.invites, p.ID)
			d.emit(w, p.ID, invite.to, "cancelled", p.X, p.Z)
			return
		}
		inviter := ""
		for key, invite := range d.invites {
			if invite.to == p.ID {
				inviter = key
				break
			}
		}
		if inviter != "" {
			invite := d.invites[inviter]
			delete(d.invites, inviter)
			d.emit(w, p.ID, invite.from, "declined", p.X, p.Z)
			return
		}
		if opponent, ok := d.active[p.ID]; ok {
			d.finishForfeit(w, p, opponent)
		}
		return
	}
	if targetID == p.ID {
		w.combat.emitDenied(p, "invalid_target")
		return
	}
	target := w.activePlayerByID(targetID)
	if target == nil {
		w.combat.emitDenied(p, "invalid_target")
		return
	}
	opponentFighter := w.combat.ensureFighter(target)
	if !opponentFighter.alive {
		w.combat.emitDenied(p, "invalid_target")
		return
	}
	if d.inDuel(p.ID) || d.inDuel(target.ID) {
		w.combat.emitDenied(p, "duel_active")
		return
	}
	if w.combat.nav.inSafeZone(p.X, p.Z) || w.combat.nav.inSafeZone(target.X, target.Z) {
		w.combat.emitDenied(p, "safe_zone")
		return
	}
	if invite, ok := d.invites[target.ID]; ok && invite.to == p.ID {
		if w.tick >= invite.expires {
			delete(d.invites, target.ID)
		} else {
			delete(d.invites, target.ID)
			d.active[p.ID] = target.ID
			d.active[target.ID] = p.ID
			w.stopAuto(p, "disabled")
			w.stopAuto(target, "disabled")
			w.combat.setSelectedTarget(f, "")
			w.combat.setSelectedTarget(opponentFighter, "")
			d.emit(w, p.ID, target.ID, "started", p.X, p.Z)
			return
		}
	}
	if invite, ok := d.invites[p.ID]; ok && invite.to == target.ID {
		invite.expires = w.tick + duelInviteTTL
		d.invites[p.ID] = invite
		return
	}
	if old, ok := d.invites[p.ID]; ok {
		delete(d.invites, p.ID)
		d.emit(w, p.ID, old.to, "cancelled", p.X, p.Z)
	}
	d.invites[p.ID] = duelInvite{from: p.ID, to: target.ID, expires: w.tick + duelInviteTTL}
	d.emit(w, p.ID, target.ID, "requested", p.X, p.Z)
}

func (d *duelSystem) finishForfeit(w *instance, loser *player, winnerID string) {
	delete(d.active, loser.ID)
	delete(d.active, winnerID)
	d.settle(w, winnerID, loser.ID, loser.ID, "forfeit", loser.X, loser.Z)
}

func (d *duelSystem) onDeath(w *instance, loserID, killerID string) {
	if d == nil {
		return
	}
	winnerID, ok := d.active[loserID]
	if !ok {
		return
	}
	delete(d.active, loserID)
	delete(d.active, winnerID)
	loser := w.playerByID(loserID)
	x, z := 0.0, 0.0
	if loser != nil {
		x, z = loser.X, loser.Z
	}
	d.settle(w, winnerID, loserID, killerID, "death", x, z)
}

func (d *duelSystem) settle(w *instance, winnerID, loserID, killerID, outcome string, x, z float64) {
	d.emit(w, winnerID, loserID, "finished", x, z)
	audit := settlementAudit{
		SettlementID: rand.Text(),
		Kind:         "duel",
		SubjectID:    loserID,
		TargetID:     winnerID,
		WinnerID:     winnerID,
		LoserID:      loserID,
		Detail: map[string]any{
			"outcome": outcome, "killer": killerID, "tick": w.tick, "map": w.mapID,
		},
	}
	w.pendingAudits = append(w.pendingAudits, audit)
}

func (d *duelSystem) duelAngle(attacker, target *player) (float64, float64) {
	if attacker == nil || target == nil {
		return 1, 0
	}
	dx, dz := target.X-attacker.X, target.Z-attacker.Z
	dist := math.Hypot(dx, dz)
	if dist < 1e-6 {
		return 1, 0
	}
	return dx / dist, dz / dist
}
