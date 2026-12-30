package main

import (
	"context"
	"database/sql"
	"fmt"
	"math"
	"net/http"
	"os"
	"sort"
	"sync"
	"time"
)

type bossCase struct {
	MapID  string
	Spawn  spawnDef
	Rules  monsterRules
	Reward monsterReward
}

func collectBosses(bundle *contentBundle) ([]bossCase, error) {
	out := make([]bossCase, 0)
	for mapID, combat := range bundle.Combat {
		if combat == nil || combat.Safe {
			continue
		}
		if meta, ok := bundle.Maps[mapID]; !ok ||
			(meta.LayoutKind != "city" && meta.LayoutKind != "wild" && meta.LayoutKind != "dungeon") {
			continue
		}
		growth := bundle.Growth[mapID]
		if growth == nil {
			continue
		}
		for _, spawn := range combat.Spawns {
			rules, ok := combat.Monsters[spawn.Monster]
			if !ok || rules.Boss == nil {
				continue
			}
			reward, ok := growth.Monsters[spawn.Monster]
			if !ok {
				continue
			}
			out = append(out, bossCase{MapID: mapID, Spawn: spawn, Rules: rules, Reward: reward})
		}
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].MapID != out[j].MapID {
			return out[i].MapID < out[j].MapID
		}
		return out[i].Spawn.ID < out[j].Spawn.ID
	})
	if len(out) != 10 {
		return nil, fmt.Errorf("expected 10 bosses, found %d", len(out))
	}
	return out, nil
}

func bossPartyStarts(nav *navigation, bx, bz float64, count int, avoid [][2]float64) ([][2]float64, error) {
	// Start the party on the side of the boss that is farthest from nearby
	// normal-monster spawns; some field bosses roam next to an add camp.
	// Relax the clearance if geometry leaves too few spots.
	for _, clearance := range []float64{7.5, 6.0, 4.8, 0} {
		starts := make([][2]float64, 0, count)
		clear := func(x, z float64) bool {
			if clearance <= 0 {
				return true
			}
			for _, point := range avoid {
				if math.Hypot(x-point[0], z-point[1]) < clearance {
					return false
				}
			}
			return true
		}
		for step := 0; step < 64 && len(starts) < count; step++ {
			angle := float64(step) * math.Pi * 2 / 16
			radius := 4.6
			x := bx + math.Cos(angle)*radius
			z := bz + math.Sin(angle)*radius
			if !nav.canStand(x, z) || pointInPolygon(x, z, nav.SafeZone) || !clear(x, z) {
				continue
			}
			tooClose := false
			for _, other := range starts {
				if math.Hypot(other[0]-x, other[1]-z) < 1.4 {
					tooClose = true
					break
				}
			}
			if !tooClose {
				starts = append(starts, [2]float64{x, z})
			}
		}
		if len(starts) < count {
			for step := 0; step < 64 && len(starts) < count; step++ {
				angle := float64(step) * math.Pi * 2 / 32
				for _, radius := range []float64{3.8, 5.2} {
					x := bx + math.Cos(angle)*radius
					z := bz + math.Sin(angle)*radius
					if !nav.canStand(x, z) || pointInPolygon(x, z, nav.SafeZone) || !clear(x, z) {
						continue
					}
					tooClose := false
					for _, other := range starts {
						if math.Hypot(other[0]-x, other[1]-z) < 1.2 {
							tooClose = true
							break
						}
					}
					if !tooClose && len(starts) < count {
						starts = append(starts, [2]float64{x, z})
					}
				}
			}
		}
		if len(starts) >= count {
			return starts, nil
		}
	}
	return nil, fmt.Errorf("only found party points near boss (%.1f,%.1f)", bx, bz)
}

func latestBoss(clients []*probeClient, bossID string) (monsterWire, bool) {
	for _, client := range clients {
		if m, ok := client.monster(bossID); ok {
			return m, true
		}
	}
	return monsterWire{}, false
}

func driveDodge(clients []*probeClient, bossID string, attack bool) {
	boss, hasBoss := latestBoss(clients, bossID)
	for _, client := range clients {
		pos, hasPos := client.selfPosition()
		fighter, hasFighter := client.selfFighter()
		if !hasPos || !hasFighter || !fighter.Alive {
			_ = client.move(0, 0)
			continue
		}
		if !hasBoss || boss.State == "dead" || boss.HP <= 0 {
			_ = client.move(0, 0)
			continue
		}
		dx, dz := boss.X-pos.X, boss.Z-pos.Z
		dist := math.Hypot(dx, dz)
		if dist < 1e-6 {
			dx, dz, dist = 1, 0, 1
		}
		// Stay out of every active telegraph near this player, including
		// normal monsters that aggro when a field boss roams next to a camp.
		var vx, vz float64
		threat := false
		for _, m := range client.monsters() {
			if m.State != "windup" {
				continue
			}
			if m.ID != bossID && m.Target != "" && m.Target != client.characterID {
				continue
			}
			radius := m.RadiusM
			if radius <= 0 {
				radius = 3.2
			}
			mx, mz := m.X-pos.X, m.Z-pos.Z
			md := math.Hypot(mx, mz)
			if md < 1e-6 {
				mx, mz, md = 1, 0, 1
			}
			intrusion := radius + 0.45 - md
			if intrusion > 0 {
				threat = true
				vx += (-mx / md) * intrusion
				vz += (-mz / md) * intrusion
			}
		}
		if threat {
			length := math.Hypot(vx, vz)
			if length < 1e-6 {
				_ = client.move(-dx/dist, -dz/dist)
			} else {
				_ = client.move(vx/length, vz/length)
			}
			continue
		}
		if boss.State == "windup" {
			_ = client.move(0, 0)
			continue
		}
		if dist > 14 {
			// A dead player respawns at the map return point; do not auto-run
			// back across the map into respawning monster camps.
			_ = client.move(0, 0)
			continue
		}
		stop := 2.35
		if attack {
			stop = 1.55
		}
		if dist > stop+0.15 {
			_ = client.move(dx/dist, dz/dist)
		} else {
			_ = client.move(0, 0)
		}
	}
}

func sendTargetIfNeeded(client *probeClient, bossID string, lastTarget map[*probeClient]time.Time) {
	pos, ok := client.selfPosition()
	fighter, hasFighter := client.selfFighter()
	if !ok || !hasFighter || !fighter.Alive {
		return
	}
	m, hasBoss := client.monster(bossID)
	if !hasBoss || m.HP <= 0 || m.State == "dead" {
		return
	}
	if math.Hypot(m.X-pos.X, m.Z-pos.Z) > 7.3 {
		return
	}
	if time.Since(lastTarget[client]) < 500*time.Millisecond {
		return
	}
	lastTarget[client] = time.Now()
	_ = client.action(actionMessage{Action: "target", Target: ptrString(bossID)})
}

func observationSpot(nav *navigation, roam [][2]float64, index int, aggro float64) ([2]float64, error) {
	point := roam[index]
	bestScore := math.Inf(-1)
	var best [2]float64
	found := false
	for step := 0; step < 128; step++ {
		angle := float64(step) * math.Pi * 2 / 128
		for _, radius := range []float64{7.55, 7.4, 7.7, 7.65} {
			x := point[0] + math.Cos(angle)*radius
			z := point[1] + math.Sin(angle)*radius
			if !nav.canStand(x, z) {
				continue
			}
			minOther := math.Inf(1)
			isolated := true
			for j, other := range roam {
				if j == index {
					continue
				}
				d := math.Hypot(x-other[0], z-other[1])
				minOther = min(minOther, d)
				if d <= aggro+0.45 {
					isolated = false
					break
				}
			}
			if !isolated {
				continue
			}
			if minOther > bestScore {
				bestScore = minOther
				best = [2]float64{x, z}
				found = true
			}
		}
	}
	if !found {
		return [2]float64{}, fmt.Errorf("no isolated observation spot near roam point (%.1f,%.1f)", point[0], point[1])
	}
	return best, nil
}

func runBosses(bundle *contentBundle, baseURL string, db *sql.DB, limit int, onlyBoss string) (map[string]any, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 440*time.Second)
	defer cancel()
	httpClient := &http.Client{Timeout: 10 * time.Second}
	cases, err := collectBosses(bundle)
	if err != nil {
		return nil, err
	}
	if onlyBoss != "" {
		filtered := make([]bossCase, 0, len(cases))
		for _, bc := range cases {
			if bc.Spawn.ID == onlyBoss || bc.Spawn.Monster == onlyBoss {
				filtered = append(filtered, bc)
			}
		}
		if len(filtered) == 0 {
			return nil, fmt.Errorf("no boss matches %q", onlyBoss)
		}
		cases = filtered
	}
	if limit > 0 && limit < len(cases) {
		cases = cases[:limit]
	}
	suffix := randomHex(3)
	allReceipts := make([]map[string]any, 0, len(cases))
	for bossIndex, bc := range cases {
		started := time.Now()
		combat := bundle.Combat[bc.MapID]
		meta := bundle.Maps[bc.MapID]
		growth := bundle.Growth[bc.MapID]
		partySize := 6
		if _, ok := growth.Items["item.erinys_moonblade"]; !ok {
			return nil, fmt.Errorf("%s: fixture weapon missing from growth profile", bc.Spawn.ID)
		}
		items := []seedItem{
			{ID: "fixture-starter", Item: "item.moss_iron_spear"},
			{ID: "fixture-weapon", Item: "item.erinys_moonblade"},
		}
		bossID := bc.Spawn.ID
		homeX, homeZ := bc.Spawn.X, bc.Spawn.Z
		if combat.RandomSpawn {
			// The compiled slot is only a population template, not a live position.
			err := db.QueryRowContext(ctx, `SELECT (m->>'x')::float8, (m->>'z')::float8
                FROM world_combat_state w, jsonb_array_elements(w.state::jsonb->'monsters') m
                WHERE w.map_id=$1 AND w.instance_slot=0 AND m->>'id'=$2 ORDER BY w.updated_at DESC LIMIT 1`,
				bc.MapID, bossID).Scan(&homeX, &homeZ)
			if err != nil {
				return nil, fmt.Errorf("locate %s: %w", bossID, err)
			}
		}
		if len(bc.Spawn.RoamPointsXZ) > 1 {
			// The server places roaming field bosses on a random roam point at
			// world start. Three temporary scouts observe from outside aggro
			// range (7.5 m) but inside the 8 m interest radius to learn the
			// real home before the fight party is seeded around it.
			roam := bc.Spawn.RoamPointsXZ
			scouts := make([]*probeClient, 0, len(roam))
			scoutSpots := make([][2]float64, 0, len(roam))
			for i := range roam {
				spot, spotErr := observationSpot(combat.Navigation, roam, i, bc.Rules.Stats.AggroRadiusM)
				if spotErr != nil {
					closeClients(scouts)
					return nil, fmt.Errorf("%s: %w", bossID, spotErr)
				}
				label := fmt.Sprintf("b%02dl%d", bossIndex, i)
				client, err := provision(baseURL, suffix, label, httpClient)
				if err != nil {
					closeClients(scouts)
					return nil, err
				}
				if err := seedCharacter(ctx, db, client.characterID, bc.MapID, spot[0], spot[1], 26, items, "fixture-weapon"); err != nil {
					closeClients(append(scouts, client))
					return nil, fmt.Errorf("seed scout %s: %w", bossID, err)
				}
				scouts = append(scouts, client)
				scoutSpots = append(scoutSpots, spot)
			}
			locateLedger := newLedger()
			for i, client := range scouts {
				if err := client.join(ctx, baseURL, bundle.ContentVersion, bc.MapID, locateLedger); err != nil {
					closeClients(scouts)
					return nil, fmt.Errorf("%s locate join: %w", bossID, err)
				}
				if err := client.waitPositionNear(scoutSpots[i], 0.9, 5*time.Second); err != nil {
					closeClients(scouts)
					return nil, err
				}
			}
			var spotted monsterWire
			if !waitUntil(4*time.Second, func() bool {
				for _, client := range scouts {
					if m, ok := client.monster(bossID); ok {
						spotted = m
						return true
					}
				}
				return false
			}) {
				closeClients(scouts)
				return nil, fmt.Errorf("%s not visible from roam-point observation positions", bossID)
			}
			nearest := math.Inf(1)
			for _, point := range roam {
				if d := math.Hypot(spotted.X-point[0], spotted.Z-point[1]); d < nearest {
					nearest = d
					homeX, homeZ = point[0], point[1]
				}
			}
			closeClients(scouts)
			if nearest > 0.75 {
				return nil, fmt.Errorf("%s located at %.2f,%.2f, %.2f m from nearest roam point", bossID, spotted.X, spotted.Z, nearest)
			}
		}
		avoid := make([][2]float64, 0, 8)
		for _, spawn := range combat.Spawns {
			rules, ok := bundle.Combat[bc.MapID].Monsters[spawn.Monster]
			if !ok || rules.Boss != nil {
				continue
			}
			if math.Hypot(spawn.X-homeX, spawn.Z-homeZ) <= 18 {
				avoid = append(avoid, [2]float64{spawn.X, spawn.Z})
			}
		}
		starts, err := bossPartyStarts(combat.Navigation, homeX, homeZ, partySize, avoid)
		if err != nil {
			return nil, fmt.Errorf("%s: %w", bc.Spawn.ID, err)
		}
		clients := make([]*probeClient, 0, partySize)
		for i := 0; i < partySize; i++ {
			label := fmt.Sprintf("b%02dc%d", bossIndex, i)
			client, err := provision(baseURL, suffix, label, httpClient)
			if err != nil {
				closeClients(clients)
				return nil, err
			}
			if err := seedCharacter(ctx, db, client.characterID, bc.MapID, starts[i][0], starts[i][1], 26, items, "fixture-weapon"); err != nil {
				closeClients(append(clients, client))
				return nil, fmt.Errorf("seed %s: %w", bc.Spawn.ID, err)
			}
			clients = append(clients, client)
		}
		ledger := newLedger()
		for i, client := range clients {
			if err := client.join(ctx, baseURL, bundle.ContentVersion, bc.MapID, ledger); err != nil {
				closeClients(clients)
				return nil, fmt.Errorf("%s party join: %w", bc.Spawn.ID, err)
			}
			if err := client.waitPositionNear(starts[i], 1.0, 5*time.Second); err != nil {
				closeClients(clients)
				return nil, err
			}
		}
		var initial monsterWire
		if !waitUntil(5*time.Second, func() bool {
			m, ok := latestBoss(clients, bossID)
			if ok {
				initial = m
				return true
			}
			return false
		}) {
			closeClients(clients)
			return nil, fmt.Errorf("%s did not appear in snapshot", bossID)
		}
		if initial.MaxHP != bc.Rules.Stats.MaxHP {
			closeClients(clients)
			return nil, fmt.Errorf("%s max hp=%d expected %d", bossID, initial.MaxHP, bc.Rules.Stats.MaxHP)
		}
		baseShape := bc.Rules.Stats.Shape
		if baseShape == "" {
			baseShape = "cone"
		}
		novaEvery := 0
		novaRadius := 0.0
		if bc.Rules.Boss != nil {
			novaEvery = bc.Rules.Boss.NovaEveryAttacks
			novaRadius = bc.Rules.Boss.NovaRadiusM
		}
		baseSeen, novaSeen := false, false
		telemetryStarted := time.Now()
		telemetry := make([]map[string]any, 0, 8)
		seenSignatures := make(map[string]bool)
		waitDeadline := time.Now().Add(28 * time.Second)
		for time.Now().Before(waitDeadline) && !(baseSeen && (novaEvery == 0 || novaSeen)) {
			boss, ok := latestBoss(clients, bossID)
			if ok {
				if boss.State == "windup" {
					shape := boss.Shape
					if shape == "" {
						shape = "cone"
					}
					sig := fmt.Sprintf("%s:%.2f:%d", shape, boss.RadiusM, boss.AttackCount)
					if !seenSignatures[sig] {
						seenSignatures[sig] = true
						telemetry = append(telemetry, map[string]any{
							"shape": shape, "radius_m": boss.RadiusM, "attack_count": boss.AttackCount,
							"warning_total": boss.WarningTotal, "warning": boss.Warning,
						})
					}
					if shape == baseShape && math.Abs(boss.RadiusM-bc.Rules.Stats.AttackRadiusM) < 0.16 {
						baseSeen = true
					}
					if novaEvery > 0 && shape == "ring" && math.Abs(boss.RadiusM-novaRadius) < 0.16 && boss.AttackCount >= 1 &&
						(boss.AttackCount%novaEvery == 0 || boss.AttackCount > 1) {
						novaSeen = true
					}
				}
			}
			driveDodge(clients, bossID, false)
			time.Sleep(50 * time.Millisecond)
		}
		if !baseSeen {
			bossNow, _ := latestBoss(clients, bossID)
			states := []string{}
			for _, client := range clients {
				f, _ := client.selfFighter()
				pos, _ := client.selfPosition()
				states = append(states, fmt.Sprintf("%s hp=%d alive=%v at %.1f,%.1f err=%s snaps=%d", client.label, f.HP, f.Alive, pos.X, pos.Z, client.connectionError(), client.snapshots))
			}
			closeClients(clients)
			return nil, fmt.Errorf("%s never produced base %s telegraph radius %.2f; boss state=%s hp=%d attacks=%d telemetry=%v players=%v", bossID, baseShape, bc.Rules.Stats.AttackRadiusM, bossNow.State, bossNow.HP, bossNow.AttackCount, telemetry, states)
		}
		if novaEvery > 0 && !novaSeen {
			closeClients(clients)
			return nil, fmt.Errorf("%s never produced nova ring radius %.2f (every %d attacks); telemetry=%v", bossID, novaRadius, novaEvery, telemetry)
		}

		fmt.Fprintf(os.Stderr, "[bosses] %s telemetry %.1fs sigs=%d\n", bossID, time.Since(telemetryStarted).Seconds(), len(telemetry))
		// Burst the boss while continuing to dodge every telegraph.
		fightStarted := time.Now()
		attackMark := eventCount(ledger)
		lastTarget := make(map[*probeClient]time.Time)
		attackHeld := make(map[*probeClient]bool)
		var deathEvent eventWire
		fightDeadline := time.Now().Add(80 * time.Second)
		deaths := 0
		for time.Now().Before(fightDeadline) {
			for _, event := range eventsSince(ledger, attackMark) {
				if event.Kind == "death" && event.Source == bossID {
					deathEvent = event
				}
				if event.Kind == "death" && event.Target == "" && false {
					deaths++
				}
			}
			if deathEvent.Source == bossID {
				break
			}
			for _, client := range clients {
				fighter, _ := client.selfFighter()
				if !fighter.Alive && attackHeld[client] {
					_ = client.action(actionMessage{Action: "attack", Held: ptrBool(false)})
					attackHeld[client] = false
				}
			}
			driveDodge(clients, bossID, true)
			for _, client := range clients {
				sendTargetIfNeeded(client, bossID, lastTarget)
				fighter, _ := client.selfFighter()
				pos, hasPos := client.selfPosition()
				boss, hasBoss := client.monster(bossID)
				if !fighter.Alive || !hasPos || !hasBoss || boss.HP <= 0 || boss.State == "dead" {
					continue
				}
				dist := math.Hypot(boss.X-pos.X, boss.Z-pos.Z)
				inReach := boss.State != "windup" && dist <= 1.84
				if inReach && !attackHeld[client] {
					_ = client.action(actionMessage{Action: "attack", Held: ptrBool(true)})
					attackHeld[client] = true
				} else if attackHeld[client] && (boss.State == "windup" || dist > 2.3) {
					_ = client.action(actionMessage{Action: "attack", Held: ptrBool(false)})
					attackHeld[client] = false
				}
			}
			time.Sleep(50 * time.Millisecond)
		}
		for _, client := range clients {
			_ = client.action(actionMessage{Action: "attack", Held: ptrBool(false)})
			_ = client.move(0, 0)
		}
		if deathEvent.Source != bossID {
			bossNow, _ := latestBoss(clients, bossID)
			states := []string{}
			for _, client := range clients {
				f, _ := client.selfFighter()
				pos, _ := client.selfPosition()
				states = append(states, fmt.Sprintf("%s hp=%d alive=%v at %.1f,%.1f", client.label, f.HP, f.Alive, pos.X, pos.Z))
			}
			evs := summarizeEvents(eventsSince(ledger, attackMark), 8)
			closeClients(clients)
			return nil, fmt.Errorf("%s did not die within fight budget: boss hp=%d state=%s players=%v events=%v", bossID, bossNow.HP, bossNow.State, states, evs)
		}
		partyIDs := make(map[string]bool, len(clients))
		for _, client := range clients {
			partyIDs[client.characterID] = true
		}
		contributors := make(map[string]bool, len(clients))
		for _, event := range eventsSince(ledger, attackMark) {
			if event.Kind == "death" && partyIDs[event.Source] {
				deaths++
			}
			if event.Kind == "hit" && event.Target == bossID && partyIDs[event.Source] {
				contributors[event.Source] = true
			}
		}
		fmt.Fprintf(os.Stderr, "[bosses] %s fight %.1fs deaths=%d contributors=%d\n", bossID, time.Since(fightStarted).Seconds(), deaths, len(contributors))
		enrage := eventWire{}
		for _, event := range eventsSince(ledger, attackMark) {
			if event.Kind == "enrage" && event.Source == bossID {
				enrage = event
				break
			}
		}
		expectedItems := make(map[string]bool)
		for _, drop := range bc.Reward.Drops {
			expectedItems[drop.Item] = true
		}
		var bossDrop dropWire
		if !waitUntil(4*time.Second, func() bool {
			for _, client := range clients {
				for _, candidate := range client.drops() {
					if expectedItems[candidate.Item] {
						bossDrop = candidate
						return true
					}
				}
			}
			return false
		}) {
			closeClients(clients)
			return nil, fmt.Errorf("%s did not produce an expected boss drop (%v)", bossID, expectedItems)
		}
		if bossDrop.Owner != "" {
			closeClients(clients)
			return nil, fmt.Errorf("%s boss drop is not contested: %+v", bossID, bossDrop)
		}

		// Two contributors race for the contested drop; the first atomic claim
		// wins and the other receives a drop_gone denial.
		alive := make([]*probeClient, 0, partySize)
		for _, client := range clients {
			if err := client.waitAlive(6 * time.Second); err != nil {
				closeClients(clients)
				return nil, fmt.Errorf("%s: %w", bossID, err)
			}
			alive = append(alive, client)
		}
		// A player killed during the fight respawns at the map return point.
		// Prefer the two alive players nearest the drop so the contested race
		// is between contributors that can physically reach it.
		ranked := append([]*probeClient(nil), alive...)
		sort.SliceStable(ranked, func(i, j int) bool {
			ci := contributors[ranked[i].characterID]
			cj := contributors[ranked[j].characterID]
			if ci != cj {
				return ci
			}
			pi, _ := ranked[i].selfPosition()
			pj, _ := ranked[j].selfPosition()
			di := math.Hypot(pi.X-bossDrop.X, pi.Z-bossDrop.Z)
			dj := math.Hypot(pj.X-bossDrop.X, pj.Z-bossDrop.Z)
			return di < dj
		})
		racers := ranked[:2]
		for _, racer := range racers {
			pos, _ := racer.selfPosition()
			distance := math.Hypot(pos.X-bossDrop.X, pos.Z-bossDrop.Z)
			budget := time.Duration((distance/3.0+12)*float64(time.Second)) + 5*time.Second
			if budget < 15*time.Second {
				budget = 15 * time.Second
			}
			if budget > 65*time.Second {
				budget = 65 * time.Second
			}
			if err := walkAlive(racer, combat.Navigation, meta.BoundsM, [2]float64{bossDrop.X, bossDrop.Z}, 1.0, budget); err != nil {
				closeClients(clients)
				return nil, fmt.Errorf("%s racer approach: %w", bossID, err)
			}
		}
		pickMark := eventCount(ledger)
		requestIDs := []string{"race-" + randomHex(5) + "-a", "race-" + randomHex(5) + "-b"}
		var wg sync.WaitGroup
		pickupErrs := make(chan error, 2)
		for i, racer := range racers {
			wg.Add(1)
			go func(c *probeClient, requestID string) {
				defer wg.Done()
				if err := c.action(actionMessage{Action: "pickup", DropID: ptrString(bossDrop.ID), RequestID: ptrString(requestID)}); err != nil {
					pickupErrs <- err
				}
			}(racer, requestIDs[i])
		}
		wg.Wait()
		close(pickupErrs)
		for err := range pickupErrs {
			closeClients(clients)
			return nil, err
		}
		pickupEvent, err := waitEventAfter(ledger, pickMark, func(event eventWire) bool {
			return event.Kind == "pickup" && event.Drop == bossDrop.ID
		}, 6*time.Second)
		if err != nil {
			states := []string{}
			for _, racer := range racers {
				pos, _ := racer.selfPosition()
				f, _ := racer.selfFighter()
				states = append(states, fmt.Sprintf("%s at %.2f,%.2f alive=%v hp=%d connErr=%s", racer.label, pos.X, pos.Z, f.Alive, f.HP, racer.connectionError()))
			}
			evs := summarizeEvents(eventsSince(ledger, pickMark), 10)
			closeClients(clients)
			return nil, fmt.Errorf("%s contested pickup: %w drop=%+v racers=%v events=%v", bossID, err, bossDrop, states, evs)
		}
		var winner, loser *probeClient
		for _, racer := range racers {
			if racer.characterID == pickupEvent.Source {
				winner = racer
			} else {
				loser = racer
			}
		}
		if winner == nil || loser == nil {
			closeClients(clients)
			return nil, fmt.Errorf("%s pickup source did not match racers: %+v", bossID, pickupEvent)
		}
		deniedEvent, err := waitEventAfter(ledger, pickMark, func(event eventWire) bool {
			return event.Kind == "denied" && event.Source == loser.characterID && event.Drop == bossDrop.ID
		}, 5*time.Second)
		if err != nil {
			closeClients(clients)
			return nil, fmt.Errorf("%s losing pickup denial: %w", bossID, err)
		}
		if !waitUntil(3*time.Second, func() bool {
			return bagContains(winner.growth(), bossDrop.ID, bossDrop.Item)
		}) {
			closeClients(clients)
			return nil, fmt.Errorf("%s winner bag missing %s", bossID, bossDrop.Item)
		}
		if bagContains(loser.growth(), bossDrop.ID, "") {
			closeClients(clients)
			return nil, fmt.Errorf("%s loser received the contested drop", bossID)
		}

		respawnInfo := map[string]any{"checked": false}
		if bc.Spawn.Monster == "monster.ash_hound_alpha" {
			// The client only receives monster events inside the map interest
			// radius (8 m). The roaming boss respawns at one of three points
			// spread across the hollow, so keep two observers parked at safe
			// spots that together see every roam point.
			observerSpots := [][2]float64{{-14.0, -28.0}, {-30.0, -16.5}}
			for i, spot := range observerSpots {
				if i >= len(alive) {
					break
				}
				if err := walkAlive(alive[i], combat.Navigation, meta.BoundsM, spot, 1.0, 18*time.Second); err != nil {
					closeClients(clients)
					return nil, fmt.Errorf("%s respawn observer walk: %w", bossID, err)
				}
			}
			for _, extra := range clients[len(observerSpots)+1:] {
				extra.disconnect()
			}
			respawnEvent, err := waitEventAfter(ledger, pickMark, func(event eventWire) bool {
				return event.Kind == "respawn" && event.Source == bossID
			}, 60*time.Second)
			if err != nil {
				closeClients(clients)
				return nil, fmt.Errorf("%s respawn wait: %w", bossID, err)
			}
			matched := false
			changed := false
			for _, point := range bc.Spawn.RoamPointsXZ {
				if math.Abs(point[0]-respawnEvent.X) < 0.2 && math.Abs(point[1]-respawnEvent.Z) < 0.2 {
					matched = true
				}
			}
			if math.Hypot(respawnEvent.X-homeX, respawnEvent.Z-homeZ) > 0.5 {
				changed = true
			}
			respawnInfo = map[string]any{
				"checked": true, "event": respawnEvent, "roam_matched": matched, "moved": changed,
				"initial_home": []float64{homeX, homeZ},
				"ticks":        respawnEvent.Tick - deathEvent.Tick, "respawn_ticks": bc.Rules.Timings.RespawnTicks,
			}
			if !matched || !changed {
				closeClients(clients)
				return nil, fmt.Errorf("%s respawn not at a different roam point: %+v", bossID, respawnInfo)
			}
		}
		receipt := map[string]any{
			"id": bossID, "template": bc.Spawn.Monster, "map": bc.MapID,
			"max_hp": bc.Rules.Stats.MaxHP, "party": partySize, "deaths": deaths,
			"base_shape": baseShape, "base_radius": bc.Rules.Stats.AttackRadiusM,
			"nova_every": novaEvery, "nova_radius": novaRadius,
			"telemetry": telemetry, "enrage": enrage, "death": deathEvent,
			"drop": bossDrop, "winner": winner.characterID, "loser": loser.characterID,
			"pickup": pickupEvent, "denied": deniedEvent, "respawn": respawnInfo,
			"seconds": math.Round(time.Since(started).Seconds()*10) / 10,
		}
		allReceipts = append(allReceipts, receipt)
		fmt.Fprintf(os.Stderr, "[bosses] %s %s hp=%d in %.1fs drop=%s\n", bossID, bc.Spawn.Monster, bc.Rules.Stats.MaxHP, time.Since(started).Seconds(), bossDrop.Item)
		closeClients(clients)
		time.Sleep(150 * time.Millisecond)
	}
	return map[string]any{"result": "pass", "count": len(allReceipts), "bosses": allReceipts}, nil
}
