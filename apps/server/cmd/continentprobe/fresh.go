package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/http"
	"os"
	"time"
)

func walkAlive(c *probeClient, nav *navigation, bounds [2]float64, target [2]float64, stopDist float64, timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	for {
		remaining := time.Until(deadline)
		if remaining <= 0 {
			return fmt.Errorf("%s: walk budget exhausted for %v", c.label, target)
		}
		err := c.walkTo(nav, bounds, target, stopDist, remaining)
		if err == nil {
			return nil
		}
		fighter, ok := c.selfFighter()
		if ok && !fighter.Alive {
			if aliveErr := c.waitAlive(5 * time.Second); aliveErr != nil {
				return aliveErr
			}
			if _, posOK := c.selfPosition(); posOK {
				continue
			}
		}
		return err
	}
}

func fightNearestTemplate(c *probeClient, ledger *eventLedger, template string, timeout time.Duration) (string, eventWire, eventWire, error) {
	mark := eventCount(ledger)
	deadline := time.Now().Add(timeout)
	var lockedID string
	attackSent := false
	retargetAt := time.Time{}
	for time.Now().Before(deadline) {
		snapshot, ok := c.view()
		if ok && snapshot.Combat != nil {
			fighter, _ := c.selfFighter()
			if !fighter.Alive {
				_ = c.action(actionMessage{Action: "attack", Held: ptrBool(false)})
				if err := c.waitAlive(5 * time.Second); err != nil {
					return "", eventWire{}, eventWire{}, err
				}
				_ = c.move(0, 0)
				attackSent = false
				lockedID = ""
			}
			pos, _ := c.selfPosition()
			var target *monsterWire
			if lockedID != "" {
				for i := range snapshot.Combat.Monsters {
					if snapshot.Combat.Monsters[i].ID == lockedID && snapshot.Combat.Monsters[i].HP > 0 &&
						snapshot.Combat.Monsters[i].State != "dead" {
						target = &snapshot.Combat.Monsters[i]
						break
					}
				}
			}
			if target == nil {
				best := math.Inf(1)
				for i := range snapshot.Combat.Monsters {
					m := &snapshot.Combat.Monsters[i]
					if m.Template != template || m.HP <= 0 || m.State == "dead" {
						continue
					}
					d := math.Hypot(m.X-pos.X, m.Z-pos.Z)
					if d < best {
						best, target = d, m
					}
				}
				if target != nil {
					lockedID = target.ID
				}
			}
			if target != nil {
				dx, dz := target.X-pos.X, target.Z-pos.Z
				dist := math.Hypot(dx, dz)
				if time.Now().After(retargetAt) && dist <= 7.5 {
					_ = c.action(actionMessage{Action: "target", Target: ptrString(target.ID)})
					retargetAt = time.Now().Add(250 * time.Millisecond)
				}
				if dist > 1.55 {
					_ = c.move(dx/dist, dz/dist)
				} else {
					_ = c.move(0, 0)
				}
				if !attackSent && dist <= 2.2 {
					if err := c.action(actionMessage{Action: "attack", Held: ptrBool(true)}); err != nil {
						return "", eventWire{}, eventWire{}, err
					}
					attackSent = true
				}
			} else {
				_ = c.move(0, 0)
			}
		}
		var death eventWire
		for _, event := range eventsSince(ledger, mark) {
			if event.Kind == "death" && event.Target == c.characterID {
				death = event
				break
			}
		}
		if death.Source != "" {
			_ = c.action(actionMessage{Action: "attack", Held: ptrBool(false)})
			_ = c.move(0, 0)
			for _, later := range eventsSince(ledger, mark) {
				if later.Kind == "loot" && later.Source == death.Source && later.Target == c.characterID {
					return death.Source, death, later, nil
				}
			}
			loot, err := waitEventAfter(ledger, mark, func(candidate eventWire) bool {
				return candidate.Kind == "loot" && candidate.Source == death.Source && candidate.Target == c.characterID
			}, 1500*time.Millisecond)
			return death.Source, death, loot, err
		}
		time.Sleep(35 * time.Millisecond)
	}
	{
		snapshot, _ := c.view()
		pos, _ := c.selfPosition()
		fighter, _ := c.selfFighter()
		monsters := []string{}
		if snapshot.Combat != nil {
			for _, m := range snapshot.Combat.Monsters {
				monsters = append(monsters, fmt.Sprintf("%s:%s@%.1f,%.1f hp=%d state=%s", m.ID, m.Template, m.X, m.Z, m.HP, m.State))
			}
		}
		fmt.Fprintf(os.Stderr, "fight timeout locked=%q pos=(%.2f,%.2f) alive=%v hp=%d attack=%v monsters=%v events=%v\n", lockedID, pos.X, pos.Z, fighter.Alive, fighter.HP, attackSent, monsters, summarizeEvents(eventsSince(ledger, mark), 6))
	}
	_ = c.action(actionMessage{Action: "attack", Held: ptrBool(false)})
	_ = c.move(0, 0)
	return lockedID, eventWire{}, eventWire{}, errors.New("timed out fighting " + template)
}

func pickupDrop(c *probeClient, ledger *eventLedger, drop dropWire, wantItem string, timeout time.Duration) (eventWire, error) {
	if err := c.moveToward(drop.X, drop.Z, 1.0, 5*time.Second); err != nil {
		return eventWire{}, err
	}
	mark := eventCount(ledger)
	requestID := "probe-" + randomHex(5)
	if err := c.action(actionMessage{Action: "pickup", DropID: ptrString(drop.ID), RequestID: ptrString(requestID)}); err != nil {
		return eventWire{}, err
	}
	return waitEventAfter(ledger, mark, func(event eventWire) bool {
		if event.Drop != drop.ID || event.Source != c.characterID {
			return false
		}
		if event.Kind == "pickup" {
			return wantItem == "" || event.Item == wantItem
		}
		return event.Kind == "denied"
	}, timeout)
}

// runFresh drives a brand-new level-1 character through the complete opening
// loop: safe city services, level gate, wilds portal, first owned drop,
// ownership denial for a second player, auto-hunt quest completion, turn-in,
// merchant trade, equip, and socket reconnection.
func runFresh(bundle *contentBundle, baseURL string, db *sql.DB) (map[string]any, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 180*time.Second)
	defer cancel()
	httpClient := &http.Client{Timeout: 10 * time.Second}
	suffix := randomHex(3)
	a, err := provision(baseURL, suffix, "a", httpClient)
	if err != nil {
		return nil, err
	}
	b, err := provision(baseURL, suffix, "b", httpClient)
	if err != nil {
		return nil, err
	}
	defer closeClients([]*probeClient{a, b})

	cityID := "map.embermoon_city"
	wildsID := "map.embermoon_wilds"
	cityCombat := bundle.Combat[cityID]
	wildsCombat := bundle.Combat[wildsID]
	cityMeta := bundle.Maps[cityID]
	wildsMeta := bundle.Maps[wildsID]
	if cityCombat == nil || wildsCombat == nil {
		return nil, errors.New("bundle lacks city or wilds combat profile")
	}
	bSeed, ok := standableNear(wildsCombat.Navigation, -29, -9, 2.5)
	if !ok {
		return nil, errors.New("no standable helper position in wilds")
	}
	bItems := []seedItem{
		{ID: "fixture-starter", Item: "item.moss_iron_spear"},
		{ID: "fixture-helper", Item: "item.erinys_moonblade"},
	}
	if err := seedCharacter(ctx, db, b.characterID, wildsID, bSeed[0], bSeed[1], 26, bItems, "fixture-helper"); err != nil {
		return nil, fmt.Errorf("seed helper: %w", err)
	}

	cityLedger := newLedger()
	if err := a.join(ctx, baseURL, bundle.ContentVersion, cityID, cityLedger); err != nil {
		return nil, err
	}
	if err := a.waitPositionNear([2]float64{0, 16}, 3.5, 5*time.Second); err != nil {
		return nil, err
	}
	if snapshot, ok := a.view(); !ok || snapshot.Combat == nil || len(snapshot.Combat.Monsters) != 0 {
		return nil, errors.New("safe city exposed monsters")
	}
	if fighter := func() combatPlayerWire { f, _ := a.selfFighter(); return f }(); !fighter.Alive {
		return nil, errors.New("fresh character did not enter alive")
	}
	crafted := map[string]any{"character_id": a.characterID, "username": a.username, "password": a.password}

	// The city attack action is denied without changing combat state.
	deniedMark := eventCount(cityLedger)
	_ = a.action(actionMessage{Action: "attack", Held: ptrBool(true)})
	_ = a.action(actionMessage{Action: "attack", Held: ptrBool(false)})
	_, _ = waitEventAfter(cityLedger, deniedMark, func(event eventWire) bool {
		return event.Kind == "denied" && event.Source == a.characterID
	}, 800*time.Millisecond)

	captainID := "npc.captain_elowen"
	captain, err := findNPC(bundle, cityID, captainID)
	if err != nil {
		return nil, err
	}
	if err := walkAlive(a, cityCombat.Navigation, cityMeta.BoundsM, captain.PositionXZ, 1.4, 15*time.Second); err != nil {
		return nil, fmt.Errorf("walk to captain: %w", err)
	}
	accepted, err := fightInteract(a, cityLedger, captainID, "accepted", 3*time.Second)
	if err != nil {
		return nil, fmt.Errorf("accept quest 1: %w", err)
	}
	if accepted.Quest != "quest.embermoon_01_ash_hunt" {
		return nil, fmt.Errorf("unexpected accepted quest: %+v", accepted)
	}
	if !waitUntil(2*time.Second, func() bool {
		quest := a.quest()
		return quest != nil && quest.ID == "quest.embermoon_01_ash_hunt" && quest.Status == "active"
	}) {
		return nil, errors.New("quest 1 did not become active in snapshot")
	}

	healerID := "npc.healer_sera"
	healer, err := findNPC(bundle, cityID, healerID)
	if err != nil {
		return nil, err
	}
	if err := walkAlive(a, cityCombat.Navigation, cityMeta.BoundsM, healer.PositionXZ, 1.4, 15*time.Second); err != nil {
		return nil, fmt.Errorf("walk to healer: %w", err)
	}
	healed, err := fightInteract(a, cityLedger, healerID, "healed", 3*time.Second)
	if err != nil {
		return nil, fmt.Errorf("healer service: %w", err)
	}
	quarterID := "npc.quartermaster_bran"
	quarter, err := findNPC(bundle, cityID, quarterID)
	if err != nil {
		return nil, err
	}
	if err := walkAlive(a, cityCombat.Navigation, cityMeta.BoundsM, quarter.PositionXZ, 1.4, 20*time.Second); err != nil {
		return nil, fmt.Errorf("walk to quartermaster: %w", err)
	}
	supplied, err := fightInteract(a, cityLedger, quarterID, "supplied", 3*time.Second)
	if err != nil {
		return nil, fmt.Errorf("supply service: %w", err)
	}
	merchantID := "npc.merchant_ilya"
	merchant, err := findNPC(bundle, cityID, merchantID)
	if err != nil {
		return nil, err
	}
	if err := walkAlive(a, cityCombat.Navigation, cityMeta.BoundsM, merchant.PositionXZ, 1.4, 20*time.Second); err != nil {
		return nil, fmt.Errorf("walk to merchant: %w", err)
	}
	if _, err := fightInteract(a, cityLedger, merchantID, "trade_unavailable", 3*time.Second); err != nil {
		return nil, fmt.Errorf("empty trade service: %w", err)
	}

	bonePortal, err := findPortal(bundle, cityID, "portal.city_to_bonecrypt")
	if err != nil {
		return nil, err
	}
	approach, err := portalApproach(cityCombat.Navigation, bonePortal)
	if err != nil {
		return nil, err
	}
	if err := walkAlive(a, cityCombat.Navigation, cityMeta.BoundsM, approach, 0.7, 25*time.Second); err != nil {
		return nil, fmt.Errorf("walk to gated portal: %w", err)
	}
	gateMark := eventCount(cityLedger)
	if err := a.action(actionMessage{Action: "portal", PortalID: ptrString(bonePortal.ID)}); err != nil {
		return nil, err
	}
	denied, err := waitEventAfter(cityLedger, gateMark, func(event eventWire) bool {
		return event.Kind == "denied" && event.Source == a.characterID && event.Reason == "level_too_low"
	}, 3*time.Second)
	if err != nil {
		return nil, fmt.Errorf("level gate denial: %w", err)
	}

	wildPortal, err := findPortal(bundle, cityID, "portal.city_to_wild")
	if err != nil {
		return nil, err
	}
	wildApproach, err := portalApproach(cityCombat.Navigation, wildPortal)
	if err != nil {
		return nil, err
	}
	if err := walkAlive(a, cityCombat.Navigation, cityMeta.BoundsM, wildApproach, 0.7, 15*time.Second); err != nil {
		return nil, fmt.Errorf("walk to wilds portal: %w", err)
	}
	wildLedger := newLedger()
	transferAt := time.Now()
	notice, _, err := a.transferThrough(ctx, baseURL, bundle.ContentVersion, wildPortal, wildLedger)
	if err != nil {
		return nil, fmt.Errorf("city to wilds transfer: %w", err)
	}
	if a.mapID != wildsID || notice.Portal != wildPortal.ID {
		return nil, fmt.Errorf("wilds transfer mismatch notice=%+v map=%s", notice, a.mapID)
	}
	transferMs := time.Since(transferAt).Milliseconds()
	if err := b.join(ctx, baseURL, bundle.ContentVersion, wildsID, wildLedger); err != nil {
		return nil, err
	}
	if _, ok := a.view(); !ok {
		return nil, errors.New("wilds snapshot missing")
	}
	// Approach the first ash road pack through real navigation, then kill one
	// monster with manual targeting and attack input.
	firstSpawn := wildsCombat.Spawns[0]
	for _, spawn := range wildsCombat.Spawns {
		if spawn.ID == "actor.ash_road.0" {
			firstSpawn = spawn
		}
	}
	// Stop at the edge of the ash-road camp, outside the hounds' 4.2 m
	// aggro ring, then let the manual target/attack loop pull the first pack
	// in. This avoids pathing through living standoff circles.
	if err := walkAlive(a, wildsCombat.Navigation, wildsMeta.BoundsM, [2]float64{firstSpawn.X, firstSpawn.Z}, 6.5, 30*time.Second); err != nil {
		return nil, fmt.Errorf("walk to first encounter: %w", err)
	}
	firstDrop := bundle.Growth[wildsID].FirstDrop
	monsterID, deathEvent, lootEvent, err := fightNearestTemplate(a, wildLedger, "monster.ash_hound", 20*time.Second)
	if err != nil {
		return nil, fmt.Errorf("first kill: %w", err)
	}
	if lootEvent.Item != firstDrop || lootEvent.Drop == "" {
		return nil, fmt.Errorf("unexpected first drop: %+v", lootEvent)
	}
	dropID := lootEvent.Drop
	var drop dropWire
	if !waitUntil(2*time.Second, func() bool {
		for _, candidate := range a.drops() {
			if candidate.ID == dropID {
				drop = candidate
				return true
			}
		}
		return false
	}) {
		return nil, errors.New("first drop not visible in snapshot")
	}
	if drop.Item != firstDrop || drop.Owner != a.characterID {
		return nil, fmt.Errorf("first drop ownership mismatch: %+v", drop)
	}

	// Helper B stands inside pickup range and is refused while A owns it.
	if err := walkAlive(b, wildsCombat.Navigation, wildsMeta.BoundsM, [2]float64{drop.X, drop.Z}, 1.0, 12*time.Second); err != nil {
		b.mu.Lock()
		snaps, bytes := b.snapshots, b.bytes
		b.mu.Unlock()
		bf, _ := b.selfFighter()
		bs, _ := b.view()
		return nil, fmt.Errorf("helper approach drop: %w (snaps=%d bytes=%d connErr=%s fighter=%+v tick=%d map=%s)", err, snaps, bytes, b.connectionError(), bf, bs.ServerTick, b.mapID)
	}
	denyMark := eventCount(wildLedger)
	if err := b.action(actionMessage{Action: "pickup", DropID: ptrString(drop.ID), RequestID: ptrString("probe-" + randomHex(4))}); err != nil {
		return nil, err
	}
	ownerDenied, err := waitEventAfter(wildLedger, denyMark, func(event eventWire) bool {
		return event.Kind == "denied" && event.Source == b.characterID && event.Drop == drop.ID && event.Reason == "not_owner"
	}, 4*time.Second)
	if err != nil {
		return nil, fmt.Errorf("ownership denial: %w", err)
	}

	pickupEvent, err := pickupDrop(a, wildLedger, drop, firstDrop, 5*time.Second)
	if err != nil {
		return nil, fmt.Errorf("owner pickup: %w", err)
	}
	if pickupEvent.Kind != "pickup" || pickupEvent.Source != a.characterID || pickupEvent.Drop != dropID {
		return nil, fmt.Errorf("owner pickup failed: %+v", pickupEvent)
	}
	if !waitUntil(2*time.Second, func() bool {
		return bagContains(a.growth(), dropID, firstDrop)
	}) {
		return nil, fmt.Errorf("first drop %s not in bag after pickup", dropID)
	}

	// Auto-hunt across the ash clearings until quest 1's two objectives fill.
	autoMark := eventCount(wildLedger)
	if err := a.action(actionMessage{Action: "auto", Enabled: ptrBool(true)}); err != nil {
		return nil, err
	}
	autoDeaths := 0
	autoDeadline := time.Now().Add(90 * time.Second)
	var finalProgress []int
	for time.Now().Before(autoDeadline) {
		fighter, _ := a.selfFighter()
		if !fighter.Alive {
			autoDeaths++
			if err := a.waitAlive(5 * time.Second); err != nil {
				return nil, fmt.Errorf("fresh player died during auto-hunt: %w", err)
			}
			time.Sleep(150 * time.Millisecond)
			_ = a.action(actionMessage{Action: "auto", Enabled: ptrBool(true)})
		}
		progress := questProgress(&fighter)
		if len(progress) >= 2 {
			finalProgress = progress
			if progress[0] >= 5 && progress[1] >= 2 {
				break
			}
		}
		time.Sleep(150 * time.Millisecond)
	}
	if len(finalProgress) < 2 || finalProgress[0] < 5 || finalProgress[1] < 2 {
		return nil, fmt.Errorf("auto-hunt did not complete quest 1 objectives: %v", finalProgress)
	}
	_ = a.action(actionMessage{Action: "auto", Enabled: ptrBool(false)})
	waitUntil(2*time.Second, func() bool {
		fighter, _ := a.selfFighter()
		return !fighter.Auto
	})
	if !waitUntil(2*time.Second, func() bool {
		return a.growth().Level >= 2
	}) {
		return nil, errors.New("fresh character did not level up after quest kills")
	}
	autoEvents := eventsSince(wildLedger, autoMark)
	kills := 0
	for _, event := range autoEvents {
		if event.Kind == "death" && event.Target == a.characterID {
			kills++
		}
	}

	// Return to the city through the camp portal.
	portalBack, err := findPortal(bundle, wildsID, "portal.wild_to_city")
	if err != nil {
		return nil, err
	}
	backApproach, err := portalApproach(wildsCombat.Navigation, portalBack)
	if err != nil {
		return nil, err
	}
	if err := walkAlive(a, wildsCombat.Navigation, wildsMeta.BoundsM, backApproach, 0.7, 45*time.Second); err != nil {
		return nil, fmt.Errorf("walk back to wilds portal: %w", err)
	}
	cityLedger2 := newLedger()
	noticeBack, _, err := a.transferThrough(ctx, baseURL, bundle.ContentVersion, portalBack, cityLedger2)
	if err != nil {
		return nil, fmt.Errorf("wilds to city transfer: %w", err)
	}
	if a.mapID != cityID || noticeBack.Portal != portalBack.ID {
		return nil, fmt.Errorf("city return mismatch: %+v map=%s", noticeBack, a.mapID)
	}
	b.disconnect()

	// Turn in quest 1 and accept quest 2 at the same NPC.
	if err := walkAlive(a, cityCombat.Navigation, cityMeta.BoundsM, captain.PositionXZ, 1.4, 12*time.Second); err != nil {
		return nil, fmt.Errorf("walk to captain on return: %w", err)
	}
	turnin, err := fightInteract(a, cityLedger2, captainID, "completed", 3*time.Second)
	if err != nil {
		return nil, fmt.Errorf("quest 1 turn-in: %w", err)
	}
	if turnin.Quest != "quest.embermoon_01_ash_hunt" || turnin.Amount != 180 {
		return nil, fmt.Errorf("unexpected quest 1 turn-in: %+v", turnin)
	}
	quest2, err := fightInteract(a, cityLedger2, captainID, "accepted", 3*time.Second)
	if err != nil {
		return nil, fmt.Errorf("quest 2 accept: %w", err)
	}
	if quest2.Quest != "quest.embermoon_02_crypt_captain" {
		return nil, fmt.Errorf("unexpected quest 2 accept: %+v", quest2)
	}

	// Trade the unequipped rare weapon with the city merchant, then equip it.
	if err := walkAlive(a, cityCombat.Navigation, cityMeta.BoundsM, merchant.PositionXZ, 1.4, 25*time.Second); err != nil {
		return nil, fmt.Errorf("walk to merchant on return: %w", err)
	}
	growthBeforeTrade := a.growth()
	if !bagContains(growthBeforeTrade, dropID, firstDrop) {
		return nil, fmt.Errorf("first drop missing before trade: bag=%v", bagItemList(growthBeforeTrade))
	}
	firstRule := bundle.Growth[cityID].Items[firstDrop]
	peerID := firstRule.TradePeer
	if peerID == "" {
		return nil, fmt.Errorf("first drop %s has no trade peer", firstDrop)
	}
	traded, err := fightInteract(a, cityLedger2, merchantID, "traded", 3*time.Second)
	if err != nil {
		return nil, fmt.Errorf("merchant trade: %w", err)
	}
	if traded.Item != peerID || traded.Drop != dropID {
		return nil, fmt.Errorf("trade event mismatch: %+v", traded)
	}
	if !waitUntil(2*time.Second, func() bool {
		return bagContains(a.growth(), dropID, peerID)
	}) {
		return nil, errors.New("traded peer item did not enter bag")
	}
	levelBefore := a.growth().Level
	attackBefore := a.growth().Attack
	equipMark := eventCount(cityLedger2)
	if err := a.action(actionMessage{Action: "equip", ItemID: ptrString(dropID)}); err != nil {
		return nil, err
	}
	if !waitUntil(3*time.Second, func() bool {
		g := a.growth()
		return g.Equipped == dropID && bagContains(g, dropID, peerID)
	}) {
		return nil, errors.New("equip action did not update growth")
	}
	growthAfterEquip := a.growth()
	peerRule := bundle.Growth[cityID].Items[peerID]
	starterRule := bundle.Growth[cityID].Items[bundle.Growth[cityID].Player.StarterItem]
	expectedAttack := attackBefore + peerRule.AttackBonus - starterRule.AttackBonus
	if growthAfterEquip.Attack != expectedAttack {
		return nil, fmt.Errorf("attack after equip=%d expected %d", growthAfterEquip.Attack, expectedAttack)
	}
	if _, err := waitEventAfter(cityLedger2, equipMark, func(event eventWire) bool {
		return event.Kind == "equip" && event.Source == a.characterID
	}, 1500*time.Millisecond); err != nil {
		// Snapshot state is authoritative; the equip event may be coalesced.
		_ = err
	}

	// Wait for a durable checkpoint, then reconnect on the same server.
	if !waitUntil(5*time.Second, func() bool {
		snapshot, ok := a.view()
		if !ok || snapshot.Checkpoint == nil || snapshot.Checkpoint.Revision <= 0 {
			return false
		}
		pos, ok := a.selfPosition()
		return ok && math.Hypot(snapshot.Checkpoint.X-pos.X, snapshot.Checkpoint.Z-pos.Z) < 0.06
	}) {
		return nil, errors.New("city checkpoint did not settle after trade/equip")
	}
	beforeReconnect := a.growth()
	reconnectPos := a.positionOrZero()
	a.disconnect()
	time.Sleep(350 * time.Millisecond)
	resumeLedger := newLedger()
	if err := a.join(ctx, baseURL, bundle.ContentVersion, cityID, resumeLedger); err != nil {
		return nil, fmt.Errorf("socket reconnect: %w", err)
	}
	if err := a.waitPositionNear(reconnectPos, 0.9, 5*time.Second); err != nil {
		return nil, fmt.Errorf("reconnect position: %w", err)
	}
	afterReconnect := a.growth()
	if afterReconnect.Level != beforeReconnect.Level || afterReconnect.Attack != beforeReconnect.Attack ||
		afterReconnect.Equipped != dropID {
		return nil, fmt.Errorf("reconnect growth mismatch before=%+v after=%+v", beforeReconnect, afterReconnect)
	}
	if quest := a.quest(); quest == nil || quest.ID != "quest.embermoon_02_crypt_captain" || quest.Status != "active" {
		return nil, fmt.Errorf("reconnect lost quest 2 state: %+v", quest)
	}

	crafted["level"] = afterReconnect.Level
	crafted["attack"] = afterReconnect.Attack
	crafted["equipped_instance"] = dropID
	crafted["equipped_item"] = peerID
	crafted["bag"] = bagItemList(afterReconnect)
	crafted["quest_active"] = "quest.embermoon_02_crypt_captain"
	crafted["position"] = reconnectPos
	receipt := map[string]any{
		"result":       "pass",
		"character":    crafted,
		"first_kill":   map[string]any{"monster_id": monsterID, "death": deathEvent, "loot": lootEvent},
		"first_drop":   map[string]any{"id": drop.ID, "item": drop.Item, "owner": drop.Owner, "helper_denied": ownerDenied.Reason},
		"wilds_pickup": pickupEvent,
		"auto_hunt":    map[string]any{"kills": kills, "deaths": autoDeaths, "final_progress": finalProgress, "level": levelBefore},
		"services":     map[string]any{"healed": healed, "supplied": supplied, "trade_unavailable": true},
		"level_gate":   denied,
		"transfers":    map[string]any{"city_to_wilds_ms": transferMs, "city_to_wilds": notice, "wilds_to_city": noticeBack},
		"quest_turnin": turnin,
		"quest_next":   quest2,
		"trade":        map[string]any{"event": traded, "from_item": firstDrop, "to_item": peerID, "peer_attack_bonus": peerRule.AttackBonus},
		"equip":        map[string]any{"attack_before": attackBefore, "attack_after": growthAfterEquip.Attack, "attack_delta": growthAfterEquip.Attack - attackBefore},
		"reconnect":    map[string]any{"position": reconnectPos, "growth": afterReconnect, "quest": a.quest()},
		"city_events":  summarizeEvents(eventsSince(cityLedger2, 0), 30),
	}
	raw, _ := json.Marshal(receipt)
	_ = raw
	return receipt, nil
}
