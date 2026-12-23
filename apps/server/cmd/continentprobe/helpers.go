package main

import (
	"errors"
	"math"
	"time"
)

func newLedger() *eventLedger {
	return &eventLedger{seen: make(map[uint64]bool)}
}

func eventCount(l *eventLedger) int {
	l.mu.Lock()
	defer l.mu.Unlock()
	return len(l.events)
}

func waitEventAfter(l *eventLedger, after int, pred func(eventWire) bool, timeout time.Duration) (eventWire, error) {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		l.mu.Lock()
		for i := after; i < len(l.events); i++ {
			if pred(l.events[i]) {
				event := l.events[i]
				l.mu.Unlock()
				return event, nil
			}
		}
		l.mu.Unlock()
		time.Sleep(15 * time.Millisecond)
	}
	return eventWire{}, errors.New("timed out waiting for matching event")
}

func eventsSince(l *eventLedger, after int) []eventWire {
	l.mu.Lock()
	defer l.mu.Unlock()
	if after >= len(l.events) {
		return []eventWire{}
	}
	return append([]eventWire(nil), l.events[after:]...)
}

func summarizeEvents(events []eventWire, limit int) []map[string]any {
	if len(events) > limit {
		events = events[len(events)-limit:]
	}
	out := make([]map[string]any, 0, len(events))
	for _, event := range events {
		out = append(out, map[string]any{
			"seq": event.Seq, "tick": event.Tick, "kind": event.Kind, "source": event.Source,
			"target": event.Target, "amount": event.Amount, "item": event.Item, "drop": event.Drop,
			"reason": event.Reason, "level": event.Level, "quest": event.Quest, "skill": event.Skill,
		})
	}
	return out
}

func findPortal(bundle *contentBundle, mapID, portalID string) (portalRules, error) {
	for _, portal := range bundle.Portals[mapID] {
		if portal.ID == portalID {
			return portal, nil
		}
	}
	return portalRules{}, errors.New("unknown portal " + portalID + " on " + mapID)
}

func findNPC(bundle *contentBundle, mapID, npcID string) (npcRules, error) {
	for _, npc := range bundle.NPCs[mapID] {
		if npc.ID == npcID {
			return npc, nil
		}
	}
	return npcRules{}, errors.New("unknown npc " + npcID + " on " + mapID)
}

func standableNear(nav *navigation, x, z, maxRadius float64) ([2]float64, bool) {
	if nav.canStand(x, z) {
		return [2]float64{x, z}, true
	}
	for radius := 0.25; radius <= maxRadius+1e-9; radius += 0.25 {
		for step := 0; step < 16; step++ {
			angle := float64(step) * math.Pi / 8
			cx, cz := x+math.Cos(angle)*radius, z+math.Sin(angle)*radius
			if nav.canStand(cx, cz) {
				return [2]float64{cx, cz}, true
			}
		}
	}
	return [2]float64{}, false
}

func portalApproach(nav *navigation, portal portalRules) ([2]float64, error) {
	// The portal itself owns a decorative ring; stand at its edge inside the
	// interaction radius without walking through the visual centre.
	for _, offset := range [][2]float64{{0, 0}, {0.65, 0}, {-0.65, 0}, {0, 0.65}, {0, -0.65}, {0.45, 0.45}, {-0.45, 0.45}} {
		x, z := portal.PositionXZ[0]+offset[0], portal.PositionXZ[1]+offset[1]
		if nav.canStand(x, z) && math.Hypot(offset[0], offset[1]) <= portal.RadiusM-0.25 {
			return [2]float64{x, z}, nil
		}
	}
	// Otherwise pick any standable point within the portal interaction circle.
	for step := 0; step < 32; step++ {
		angle := float64(step) * math.Pi / 16
		x := portal.PositionXZ[0] + math.Cos(angle)*(portal.RadiusM-0.4)
		z := portal.PositionXZ[1] + math.Sin(angle)*(portal.RadiusM-0.4)
		if nav.canStand(x, z) {
			return [2]float64{x, z}, nil
		}
	}
	return [2]float64{}, errors.New("no standable approach for portal " + portal.ID)
}

func bagContains(g growthWire, instanceID, itemID string) bool {
	for _, entry := range g.Bag {
		if entry.ID == instanceID && (itemID == "" || entry.Item == itemID) {
			return true
		}
	}
	return false
}

func bagItemList(g growthWire) []string {
	out := make([]string, 0, len(g.Bag))
	for _, entry := range g.Bag {
		out = append(out, entry.Item)
	}
	return out
}

func questProgress(f *combatPlayerWire) []int {
	if f == nil || f.Quest == nil {
		return nil
	}
	return append([]int(nil), f.Quest.Progress...)
}

func fightInteract(c *probeClient, ledger *eventLedger, npcID, reason string, timeout time.Duration) (eventWire, error) {
	mark := eventCount(ledger)
	if err := c.action(actionMessage{Action: "interact", NPCID: ptrString(npcID)}); err != nil {
		return eventWire{}, err
	}
	return waitEventAfter(ledger, mark, func(event eventWire) bool {
		return event.Kind == "talk" && event.Source == c.characterID && event.Target == npcID && event.Reason == reason
	}, timeout)
}
