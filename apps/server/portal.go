package main

import (
	"crypto/rand"
	"fmt"
	"math"
	"time"
)

type portalRules struct {
	ID            string     `json:"id"`
	Map           string     `json:"map"`
	PositionXZ    [2]float64 `json:"position_xz"`
	RadiusM       float64    `json:"radius_m"`
	TargetMap     string     `json:"target_map"`
	TargetSpawnXZ [2]float64 `json:"target_spawn_xz"`
	MinLevel      int        `json:"min_level"`
}

func validatePortalRules(layout mapLayout) error {
	if len(layout.Portals) == 0 {
		return nil
	}
	seen := make(map[string]bool, len(layout.Portals))
	for _, portal := range layout.Portals {
		if portal.ID == "" || seen[portal.ID] {
			return fmt.Errorf("portal content has an empty or duplicate portal ID %q", portal.ID)
		}
		seen[portal.ID] = true
		if portal.Map != "" && portal.Map != layout.mapID() {
			return fmt.Errorf("portal %s belongs to map %s, not %s", portal.ID, portal.Map, layout.mapID())
		}
		x, z := portal.PositionXZ[0], portal.PositionXZ[1]
		if !finitePoint(x, z) || math.Abs(x) > layout.Bounds[0]/2 || math.Abs(z) > layout.Bounds[1]/2 {
			return fmt.Errorf("portal %s position is outside map bounds", portal.ID)
		}
		if portal.RadiusM < 1.0 || portal.RadiusM > 4.0 || math.IsNaN(portal.RadiusM) || math.IsInf(portal.RadiusM, 0) {
			return fmt.Errorf("portal %s radius is out of range", portal.ID)
		}
		if portal.TargetMap == "" || portal.TargetMap == layout.mapID() {
			return fmt.Errorf("portal %s must target another map", portal.ID)
		}
		if !finitePoint(portal.TargetSpawnXZ[0], portal.TargetSpawnXZ[1]) {
			return fmt.Errorf("portal %s target spawn is invalid", portal.ID)
		}
		if portal.MinLevel < 1 || portal.MinLevel > 50 {
			return fmt.Errorf("portal %s min level is out of range", portal.ID)
		}
		if layout.Combat != nil && layout.Combat.Navigation != nil {
			sanctuary := layout.mapID() == "map.embermoon_city"
			inside := layout.Combat.Navigation.inSafeZone(x, z)
			if sanctuary && inside {
				return fmt.Errorf("portal %s must be outside the sanctuary", portal.ID)
			}
			needsSafe := layout.kind() == "legacy" || (layout.kind() == "city" && !sanctuary)
			if !layout.Combat.Navigation.canStand(x, z, nil) || (needsSafe && !inside) {
				return fmt.Errorf("portal %s is not on free walkable ground", portal.ID)
			}
		}
	}
	return nil
}

func finitePoint(x, z float64) bool {
	return !math.IsNaN(x) && !math.IsInf(x, 0) && !math.IsNaN(z) && !math.IsInf(z, 0)
}

func (w *instance) applyPortal(token string, p *player, f *fighter, portalID string) {
	if w == nil || w.combat == nil || p == nil || f == nil {
		return
	}
	deny := func(reason string) {
		w.combat.emitDenied(p, reason)
	}
	if !f.alive {
		deny("dead")
		return
	}
	portal, ok := w.portals[portalID]
	if !ok {
		deny("unknown_portal")
		return
	}
	if p.transferring != nil {
		deny("busy")
		return
	}
	if f.swing != 0 {
		deny("casting")
		return
	}
	if math.Hypot(p.X-portal.PositionXZ[0], p.Z-portal.PositionXZ[1]) > portal.RadiusM+1e-9 {
		deny("too_far")
		return
	}
	level := 1
	if w.growth != nil {
		level = w.growth.ensureProgress(p).level
	}
	if level < portal.MinLevel {
		deny("level_too_low")
		return
	}
	if !p.ticketMode || w.writes == nil || w.hub == nil || w.endpoint == nil {
		deny("portal_unavailable")
		return
	}
	if w.duels != nil && w.duels.inDuel(p.ID) {
		deny("duel_active")
		return
	}
	if p.pickupRequest != nil || (w.pendingPickup != nil && w.pendingPickup.token == token) {
		deny("busy")
		return
	}
	targetIndex, code := w.hub.reserveTransfer(p.hubKey, w.hubIndex(), portal.TargetMap, time.Now())
	if code != "" {
		deny(code)
		return
	}
	target := w.hub.endpointAt(targetIndex)
	if target == nil || !finitePoint(portal.TargetSpawnXZ[0], portal.TargetSpawnXZ[1]) ||
		math.Abs(portal.TargetSpawnXZ[0]) >= target.layout.Bounds[0]/2 ||
		math.Abs(portal.TargetSpawnXZ[1]) >= target.layout.Bounds[1]/2 {
		w.hub.releaseTransfer(p.hubKey)
		deny("portal_unavailable")
		return
	}
	if p.autoHunt {
		w.stopAuto(p, "manual")
	}
	p.transferring = &portalTransfer{
		SettlementID: rand.Text(),
		PortalID:     portal.ID,
		TargetMapID:  portal.TargetMap,
		X:            portal.TargetSpawnXZ[0],
		Z:            portal.TargetSpawnXZ[1],
	}
	p.dx, p.dz = 0, 0
	p.lastInputAt = time.Time{}
	f.attackHeld, f.attackPending = false, false
}
