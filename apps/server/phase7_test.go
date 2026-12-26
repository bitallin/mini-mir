package main

import (
	"encoding/json"
	"errors"
	"math"
	"strings"
	"testing"
	"time"
)

func nextSeq(counter *uint64) uint64 {
	*counter = *counter + 1
	return *counter
}

func tapSeq(counter *uint64) uint64 {
	base := *counter + 1
	*counter += 2
	return base
}

func phase7Spawns() []spawnDef {
	return []spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}}
}

func phase7PortalLayout() mapLayout {
	layout := testCombatLayout(phase7Spawns())
	layout.Portals = []portalRules{{
		ID: "portal.test", Map: "map.test", PositionXZ: [2]float64{0.5, 0}, RadiusM: 2.4,
		TargetMap: "map.other", TargetSpawnXZ: [2]float64{4, 0}, MinLevel: 1,
	}}
	if err := validatePortalRules(layout); err != nil {
		panic(err)
	}
	return layout
}

func phase7Hub(w *instance, p *player, layout mapLayout) (*realmHub, *worldEndpoint, *worldEndpoint) {
	other := testCombatLayout(phase7Spawns())
	other.MapID = "map.other"
	source := &worldEndpoint{slot: 0, mapID: "map.test", layout: layout}
	target := &worldEndpoint{slot: 0, mapID: "map.other", layout: other}
	hub := newRealmHub([]*worldEndpoint{source, target})
	w.hub = hub
	w.endpoint = source
	if p.hubKey == "" {
		p.hubKey = p.ID
	}
	hub.playerAdded(source.index, p.hubKey)
	return hub, source, target
}

func combatEventsSince(w *instance, start int) []combatEvent {
	if start >= len(w.combat.events) {
		return nil
	}
	return append([]combatEvent(nil), w.combat.events[start:]...)
}

func lastDeniedReason(events []combatEvent) string {
	for i := len(events) - 1; i >= 0; i-- {
		if events[i].Kind == eventDenied {
			return events[i].Reason
		}
	}
	return ""
}

func findAudit(audits []settlementAudit, kind string) (settlementAudit, bool) {
	for i := len(audits) - 1; i >= 0; i-- {
		if audits[i].Kind == kind {
			return audits[i], true
		}
	}
	return settlementAudit{}, false
}

func TestRealmHubRoutesMapsAndMovesTransferReservations(t *testing.T) {
	now := time.Now()
	source := &worldEndpoint{slot: 0, mapID: "map.a", layout: testCombatLayout(phase7Spawns())}
	other := &worldEndpoint{slot: 0, mapID: "map.b", layout: testCombatLayout(phase7Spawns())}
	other2 := &worldEndpoint{slot: 1, mapID: "map.b", layout: testCombatLayout(phase7Spawns())}
	hub := newRealmHub([]*worldEndpoint{source, other, other2})
	if hub.primaryMap != "map.a" {
		t.Fatalf("primary map mismatch: %q", hub.primaryMap)
	}
	// A hub pre-bound to the -map primary keeps it even when -maps lists another map first.
	preset := newRealmHub(nil)
	preset.primaryMap = "map.b"
	preset.addEndpoint(other)
	preset.addEndpoint(source)
	if preset.primaryMap != "map.b" {
		t.Fatalf("preset primary map was overwritten: %q", preset.primaryMap)
	}
	slotA, ok := hub.assignSlotForMap("char-a", "map.a", now)
	if !ok || slotA != 0 {
		t.Fatalf("map.a assignment failed: slot=%d ok=%v", slotA, ok)
	}
	slotB, ok := hub.assignSlotForMap("char-b", "map.b", now)
	if !ok || slotB != 1 {
		t.Fatalf("map.b assignment failed: slot=%d ok=%v", slotB, ok)
	}
	hub.releaseReservation("char-b", 1, now)
	if hub.mapMatches(0, "map.b") || !hub.mapMatches(1, "map.b") || !hub.mapMatches(1, "") {
		t.Fatal("map matching did not distinguish endpoints")
	}
	if _, code := hub.reserveTransfer("char-a", 0, "map.missing", now); code != "portal_unavailable" {
		t.Fatalf("unknown target map was not rejected: %q", code)
	}
	hub.playerAdded(0, "char-a")
	targetSlot, code := hub.reserveTransfer("char-a", 0, "map.b", now)
	if code != "" || targetSlot != 1 {
		t.Fatalf("transfer reservation failed: slot=%d code=%q", targetSlot, code)
	}
	if _, code := hub.reserveTransfer("char-a", 0, "map.b", now); code != "busy" {
		t.Fatalf("duplicate transfer was not rejected: %q", code)
	}
	if !hub.completeTransfer("char-a", now) {
		t.Fatal("completeTransfer did not consume the reservation")
	}
	if hub.loads[0] != 0 || hub.reservations["char-a"].slot != 1 || hub.reservationCounts[1] != 1 {
		t.Fatalf("transfer admission state mismatch: loads=%v reservations=%v counts=%v", hub.loads, hub.reservations, hub.reservationCounts)
	}
	nextSlot, ok := hub.assignSlotForMap("char-a", "map.b", now.Add(time.Second))
	if !ok || nextSlot != 1 {
		t.Fatalf("post-transfer assignment did not reuse destination slot: %d %v", nextSlot, ok)
	}
	if hub.reservationCounts[1] != 1 {
		t.Fatalf("post-transfer assignment double-counted reservation: %v", hub.reservationCounts)
	}
	// Release path keeps admission tidy when the source checkpoint fails.
	if _, code := hub.reserveTransfer("char-c", 0, "map.b", now); code != "" {
		t.Fatalf("second transfer reservation failed: %q", code)
	}
	hub.releaseTransfer("char-c")
	if len(hub.transfers) != 0 || hub.reservationCounts[1] != 1 {
		t.Fatalf("releaseTransfer leaked capacity: transfers=%v counts=%v", hub.transfers, hub.reservationCounts)
	}
	if hub.completeTransfer("char-missing", now) {
		t.Fatal("unknown transfer completed")
	}
}

func TestPortalValidationAndDenials(t *testing.T) {
	h := newCombatHarness(t, phase7Spawns())
	h.world = newInstance(phase7PortalLayout())
	token, peer, _ := h.join()
	p := h.world.players[token]
	portal := h.world.portals["portal.test"]
	h.place(token, 0.5, 0)
	seq := uint64(0)
	act := func(id string) []combatEvent {
		start := len(h.world.combat.events)
		h.world.applyAction(token, peer, actionInput{Seq: nextSeq(&seq), Action: "portal", PortalID: id})
		return combatEventsSince(h.world, start)
	}
	if reason := lastDeniedReason(act("portal.missing")); reason != "unknown_portal" {
		t.Fatalf("unknown portal denial mismatch: %q", reason)
	}
	if reason := lastDeniedReason(act("portal.test")); reason != "portal_unavailable" {
		t.Fatalf("legacy non-ticket portal denial mismatch: %q", reason)
	}
	// Distance, casting, dead and level gates are enforced before reservation.
	h.place(token, 3.5, 0)
	if reason := lastDeniedReason(act("portal.test")); reason != "too_far" {
		t.Fatalf("too_far denial mismatch: %q", reason)
	}
	h.place(token, 0.5, 0)
	p.fighter.swing = 4
	if reason := lastDeniedReason(act("portal.test")); reason != "casting" {
		t.Fatalf("casting denial mismatch: %q", reason)
	}
	p.fighter.swing = 0
	p.fighter.alive = false
	p.fighter.hp = 0
	if reason := lastDeniedReason(act("portal.test")); reason != "dead" {
		t.Fatalf("dead denial mismatch: %q", reason)
	}
	p.fighter.alive = true
	p.fighter.hp = p.fighter.maxHP
	h.world.portals["portal.test"] = portalRules{
		ID: portal.ID, Map: portal.Map, PositionXZ: portal.PositionXZ, RadiusM: portal.RadiusM,
		TargetMap: portal.TargetMap, TargetSpawnXZ: portal.TargetSpawnXZ, MinLevel: 2,
	}
	p.ticketMode = true
	h.world.writes = make(chan checkpoint, 4)
	phase7Hub(h.world, p, h.world.layout)
	if reason := lastDeniedReason(act("portal.test")); reason != "level_too_low" {
		t.Fatalf("level gate denial mismatch: %q", reason)
	}
	h.world.portals["portal.test"] = portal
	// Active duel and in-flight pickup block portal departure.
	h.world.duels.active[p.ID] = "other"
	h.world.duels.active["other"] = p.ID
	if reason := lastDeniedReason(act("portal.test")); reason != "duel_active" {
		t.Fatalf("duel portal denial mismatch: %q", reason)
	}
	delete(h.world.duels.active, p.ID)
	delete(h.world.duels.active, "other")
	p.pickupRequest = &pickupRequest{RequestID: "r", DropID: "d"}
	if reason := lastDeniedReason(act("portal.test")); reason != "busy" {
		t.Fatalf("pickup portal denial mismatch: %q", reason)
	}
	p.pickupRequest = nil
	if _, code := h.world.hub.reserveTransfer(p.hubKey, 0, "map.other", time.Now()); code != "" {
		t.Fatalf("test setup transfer reservation failed: %q", code)
	}
	h.world.hub.releaseTransfer(p.hubKey)
}

func TestPortalTransferCheckpointAuditAndCompletion(t *testing.T) {
	h := newCombatHarness(t, phase7Spawns())
	h.world = newInstance(phase7PortalLayout())
	token, peer, _ := h.join()
	peer.notice = make(chan any, 1)
	p := h.world.players[token]
	p.ticketMode = true
	h.world.writes = make(chan checkpoint, 8)
	hub, _, _ := phase7Hub(h.world, p, h.world.layout)
	h.place(token, 0.5, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "portal", PortalID: "portal.test"})
	if p.transferring == nil {
		t.Fatal("portal action did not create a pending transfer")
	}
	if p.transferring.PortalID != "portal.test" || p.transferring.TargetMapID != "map.other" ||
		p.transferring.X != 4 || p.transferring.Z != 0 || p.transferring.SettlementID == "" {
		t.Fatalf("pending transfer mismatch: %+v", p.transferring)
	}
	if p.autoHunt {
		t.Fatal("transfer did not stop auto hunt")
	}
	h.world.scheduleCheckpoints(h.now, true)
	var point checkpoint
	select {
	case point = <-h.world.writes:
	default:
		t.Fatal("transfer checkpoint was not queued")
	}
	if point.transfer == nil || point.transfer.SettlementID != p.transferring.SettlementID ||
		point.combat != nil || point.token != token {
		t.Fatalf("transfer checkpoint did not carry transfer state cleanly: %+v", point)
	}
	audit, ok := findAudit(point.audits, "transfer")
	if !ok || audit.SettlementID != point.transfer.SettlementID || audit.SubjectID != p.ID ||
		audit.TargetID != "map.other" || audit.Detail["portal"] != "portal.test" ||
		audit.Detail["from_map"] != "map.test" || audit.Detail["to_map"] != "map.other" {
		t.Fatalf("transfer audit mismatch: %+v", point.audits)
	}
	h.world.completeCheckpoint(checkpointResult{checkpoint: point, revision: 2})
	if _, exists := h.world.players[token]; exists {
		t.Fatal("completed transfer did not remove the source observer player")
	}
	if len(h.world.pendingAudits) != 0 {
		t.Fatalf("committed audit was not cleared: %+v", h.world.pendingAudits)
	}
	if hub.loads[0] != 0 || len(hub.transfers) != 0 || hub.reservations[p.hubKey].slot != 1 ||
		hub.assignments[p.hubKey].slot != 1 {
		t.Fatalf("hub admission did not move to destination: loads=%v transfers=%v reservations=%v", hub.loads, hub.transfers, hub.reservations)
	}
	select {
	case raw := <-peer.notice:
		notice, ok := raw.(map[string]any)
		if !ok || notice["type"] != "transfer" || notice["map_id"] != "map.other" || notice["portal"] != "portal.test" {
			t.Fatalf("transfer notice mismatch: %#v", raw)
		}
	default:
		t.Fatal("transfer completion did not send a client notice")
	}
}

func TestPortalTransferCheckpointFailureReleasesReservation(t *testing.T) {
	h := newCombatHarness(t, phase7Spawns())
	h.world = newInstance(phase7PortalLayout())
	token, peer, _ := h.join()
	peer.notice = make(chan any, 1)
	p := h.world.players[token]
	p.ticketMode = true
	h.world.writes = make(chan checkpoint, 8)
	hub, _, _ := phase7Hub(h.world, p, h.world.layout)
	h.place(token, 0.5, 0)
	h.world.applyAction(token, peer, actionInput{Seq: 1, Action: "portal", PortalID: "portal.test"})
	h.world.scheduleCheckpoints(h.now, true)
	var point checkpoint
	select {
	case point = <-h.world.writes:
	default:
		t.Fatal("transfer checkpoint was not queued")
	}
	h.world.completeCheckpoint(checkpointResult{checkpoint: point, err: errors.New("storage unavailable")})
	if p.transferring != nil || !p.saveFailed || len(hub.transfers) != 0 || hub.reservationCounts[1] != 0 {
		t.Fatalf("failed transfer checkpoint did not roll back: transferring=%v saveFailed=%v transfers=%v counts=%v",
			p.transferring, p.saveFailed, hub.transfers, hub.reservationCounts)
	}
	select {
	case raw := <-peer.notice:
		t.Fatalf("failed transfer still sent notice: %#v", raw)
	default:
	}
	if peer.ctx.Err() == nil {
		t.Fatal("failed transfer did not fence the connection")
	}
}

func phase7BossLayout() mapLayout {
	layout := testCombatLayout(phase7Spawns())
	rules := testPassiveRules()
	rules.DisplayName = "烬冠领主"
	rules.Stats.MaxHP = 300
	rules.Stats.AttackDamage = 20
	rules.Boss = &bossRules{
		EnrageHPPercent: 50, EnrageMoveSpeedMultiplier: 1.25,
		EnrageDamageMultiplier: 1.35, CoopRadiusM: 8,
	}
	layout.Combat.Monsters["monster.boss"] = rules
	layout.Combat.Spawns = []spawnDef{{ID: "actor.boss", Monster: "monster.boss", X: 8, Z: 0}}
	if err := validateCombatProfile(layout.Combat); err != nil {
		panic(err)
	}
	profile := testGrowthProfile()
	profile.Items["item.crown_moonspine"] = itemRules{
		ID: "item.crown_moonspine", DisplayName: "烬冠月棘", Asset: "asset.crown_moonspine",
		Slot: "weapon", Rarity: "epic", AttackBonus: 35,
	}
	profile.Monsters["monster.boss"] = monsterReward{
		XP: 100, Drops: []growthDropRule{{Item: "item.crown_moonspine", Weight: 100}},
	}
	if err := validateGrowthProfile(profile); err != nil {
		panic(err)
	}
	layout.Growth = profile
	return layout
}

func bossPlayer(t *testing.T, state snapshot, id string) combatPlayerState {
	t.Helper()
	for _, player := range state.Combat.Players {
		if player.ID == id {
			return player
		}
	}
	t.Fatalf("missing snapshot player %s", id)
	return combatPlayerState{}
}

func bossSwing(h *combatHarness, token string, peer *peer, counter *uint64) []combatEvent {
	h.t.Helper()
	start := len(h.world.combat.events)
	h.tap(token, peer, tapSeq(counter))
	h.step(20)
	return combatEventsSince(h.world, start)
}

func TestBossEnrageCoopRewardsContestedDropAndAudit(t *testing.T) {
	h := newGrowthHarness(t, phase7Spawns())
	h.world = newInstance(phase7BossLayout())
	tokenA, peerA, _ := h.join()
	tokenB, peerB, _ := h.join()
	tokenC, peerC, _ := h.join()
	idA := h.world.players[tokenA].ID
	idB := h.world.players[tokenB].ID
	idC := h.world.players[tokenC].ID
	h.place(tokenA, 6.4, 0)
	h.place(tokenB, 6.4, 0.2)
	h.place(tokenC, 6.4, -0.2)
	var seqA, seqB, seqC uint64

	var enrageEvents int
	for i := 0; i < 3; i++ {
		events := bossSwing(h, tokenA, peerA, &seqA)
		for _, event := range events {
			if event.Kind == eventEnrage && event.Source == "actor.boss" {
				enrageEvents++
			}
		}
		if i < 2 && len(eventsOfKind(events, eventEnrage)) != 0 {
			t.Fatalf("boss enraged before crossing threshold: %+v", events)
		}
	}
	if enrageEvents != 1 {
		t.Fatalf("expected exactly one enrage event, got %d", enrageEvents)
	}
	monster := h.world.combat.monsterByID["actor.boss"]
	if monster.hp != 120 || !monsterEnraged(monster, h.world.combat.profile.Monsters["monster.boss"]) {
		t.Fatalf("boss enrage state mismatch: hp=%d enraged=%v", monster.hp, monsterEnraged(monster, h.world.combat.profile.Monsters["monster.boss"]))
	}
	bossSwing(h, tokenC, peerC, &seqC)
	h.place(tokenC, 17, 0)
	if monster.hp != 60 {
		t.Fatalf("contributor hit did not reduce boss hp: %d", monster.hp)
	}
	killEvents := bossSwing(h, tokenB, peerB, &seqB)
	if monster.hp != 0 || len(eventsOfKind(killEvents, eventDeath)) != 1 {
		t.Fatalf("boss was not killed: hp=%d events=%+v", monster.hp, killEvents)
	}
	playerA := bossPlayer(t, h.snap(tokenA), idA)
	playerB := bossPlayer(t, h.snap(tokenB), idB)
	playerC := bossPlayer(t, h.snap(tokenC), idC)
	if playerA.Growth == nil || playerA.Growth.Level != 2 || playerB.Growth == nil || playerB.Growth.Level != 2 {
		t.Fatalf("cooperating contributors did not receive boss xp: A=%+v B=%+v", playerA.Growth, playerB.Growth)
	}
	if playerC.Growth == nil || playerC.Growth.Level != 1 || playerC.Growth.XP != 0 {
		t.Fatalf("out-of-radius contributor received boss xp: %+v", playerC.Growth)
	}
	drops := h.world.growth.snapshotDrops(h.world, h.world.players[tokenA])
	if len(drops) != 1 || drops[0].Owner != "" || drops[0].Item != "item.crown_moonspine" {
		t.Fatalf("boss drop was not contested epic: %+v", drops)
	}
	drop := drops[0]
	audit, ok := findAudit(h.world.pendingAudits, "boss_kill")
	if !ok || audit.SubjectID != "actor.boss" || audit.TargetID != idB || audit.DropID != drop.ID ||
		audit.ItemID != "item.crown_moonspine" {
		t.Fatalf("boss settlement audit mismatch: %+v", h.world.pendingAudits)
	}
	if audit.Detail["monster"] != "monster.boss" || audit.Detail["killer"] != idB || audit.Detail["map"] != "map.test" {
		t.Fatalf("boss audit detail mismatch: %+v", audit.Detail)
	}
	contributors, ok := audit.Detail["contributors"].(map[string]int)
	if !ok || contributors[idA] != 180 || contributors[idB] != 60 || contributors[idC] != 60 {
		t.Fatalf("boss contributors mismatch: %#v", audit.Detail["contributors"])
	}
	// Any contributor can claim the contested drop; the first atomic pickup wins.
	h.place(tokenB, drop.X, drop.Z)
	h.world.applyAction(tokenB, peerB, actionInput{Seq: nextSeq(&seqB), Action: "pickup", RequestID: "boss-1", DropID: drop.ID})
	h.step(2)
	state := h.snap(tokenB)
	if len(eventsOfKind(state.Combat.Events, eventPickup)) != 1 {
		t.Fatalf("contested pickup was not confirmed for first claimant: %+v", state.Combat.Events)
	}
	if len(h.world.growth.drops) != 0 {
		t.Fatalf("contested drop remained after pickup: %+v", h.world.growth.drops)
	}
	start := len(h.world.combat.events)
	h.place(tokenA, drop.X, drop.Z)
	h.world.applyAction(tokenA, peerA, actionInput{Seq: nextSeq(&seqA), Action: "pickup", RequestID: "boss-2", DropID: drop.ID})
	h.step(2)
	if reason := lastDeniedReason(combatEventsSince(h.world, start)); reason != "drop_gone" {
		t.Fatalf("second contested pickup was not denied: %q", reason)
	}
	h.world.applyAction(tokenB, peerB, actionInput{Seq: nextSeq(&seqB), Action: "equip", ItemID: drop.ID})
	h.step(2)
	playerB = bossPlayer(t, h.snap(tokenB), idB)
	if playerB.Growth == nil || playerB.Growth.Equipped != drop.ID || playerB.Growth.Attack != 103 {
		t.Fatalf("epic boss reward was not equippable: %+v", playerB.Growth)
	}
}

func TestDuelInviteAcceptAttackDeathForfeitAndAudit(t *testing.T) {
	h := newCombatHarness(t, phase7Spawns())
	tokenA, peerA, _ := h.join()
	tokenB, peerB, _ := h.join()
	pA := h.world.players[tokenA]
	pB := h.world.players[tokenB]
	h.place(tokenA, -5, 0)
	h.place(tokenB, -3.6, 0)
	var seqA, seqB uint64
	duel := func(token string, peer *peer, seq uint64, target string) {
		h.world.applyAction(token, peer, actionInput{Seq: seq, Action: "duel", Target: target})
	}
	// Self and missing targets are rejected cleanly.
	start := len(h.world.combat.events)
	duel(tokenA, peerA, nextSeq(&seqA), pA.ID)
	if reason := lastDeniedReason(combatEventsSince(h.world, start)); reason != "invalid_target" {
		t.Fatalf("self-duel denial mismatch: %q", reason)
	}
	start = len(h.world.combat.events)
	duel(tokenA, peerA, nextSeq(&seqA), "player.missing")
	if reason := lastDeniedReason(combatEventsSince(h.world, start)); reason != "invalid_target" {
		t.Fatalf("missing duel target denial mismatch: %q", reason)
	}
	// Invite, then turn auto on before acceptance so acceptance stops it.
	start = len(h.world.combat.events)
	duel(tokenA, peerA, nextSeq(&seqA), pB.ID)
	h.step(2)
	requested, ok := findEvent(combatEventsSince(h.world, start), eventDuel)
	if !ok || requested.Source != pA.ID || requested.Target != pB.ID || requested.Reason != "requested" {
		t.Fatalf("duel request event mismatch: %+v", combatEventsSince(h.world, start))
	}
	if duelOpponent := h.snap(tokenA).Combat.Players; len(duelOpponent) == 0 || duelOpponent[0].Duel != "" {
		t.Fatalf("invite should not expose an active duel: %+v", duelOpponent)
	}
	h.world.applyAction(tokenA, peerA, actionInput{Seq: nextSeq(&seqA), Action: "auto", Enabled: true})
	if !pA.autoHunt {
		t.Fatal("auto did not enable before duel acceptance")
	}
	start = len(h.world.combat.events)
	duel(tokenB, peerB, nextSeq(&seqB), pA.ID)
	h.step(2)
	events := combatEventsSince(h.world, start)
	started, ok := findEvent(events, eventDuel)
	if !ok || started.Source != pB.ID || started.Target != pA.ID || started.Reason != "started" {
		t.Fatalf("duel start event mismatch: %+v", events)
	}
	if pA.autoHunt || h.world.duels.opponent(pA.ID) != pB.ID {
		t.Fatalf("duel start did not stop auto or set state: auto=%v opponent=%q", pA.autoHunt, h.world.duels.opponent(pA.ID))
	}
	if !findAutoReason(events, "disabled") {
		t.Fatalf("duel start missing auto disabled event: %+v", events)
	}
	stateA := h.snap(tokenA)
	stateB := h.snap(tokenB)
	if stateA.Combat == nil || bossPlayer(t, stateA, pA.ID).Duel != pB.ID ||
		stateB.Combat == nil || bossPlayer(t, stateB, pB.ID).Duel != pA.ID {
		t.Fatalf("active duel opponent not exposed in snapshots: A=%+v B=%+v", stateA.Combat, stateB.Combat)
	}
	raw, err := jsonMarshalPlayer(bossPlayer(t, stateA, pA.ID))
	if err != nil || !strings.Contains(raw, `"duel":"`+pB.ID+`"`) {
		t.Fatalf("duel wire field missing: %s %v", raw, err)
	}
	// Auto is denied while dueling.
	start = len(h.world.combat.events)
	h.world.applyAction(tokenB, peerB, actionInput{Seq: nextSeq(&seqB), Action: "auto", Enabled: true})
	h.step(2)
	if reason := lastDeniedReason(combatEventsSince(h.world, start)); reason != "duel" {
		t.Fatalf("auto during duel denial mismatch: %q", reason)
	}
	// A repeated invite request while active is denied.
	start = len(h.world.combat.events)
	duel(tokenA, peerA, nextSeq(&seqA), pB.ID)
	h.step(2)
	if reason := lastDeniedReason(combatEventsSince(h.world, start)); reason != "duel_active" {
		t.Fatalf("duel active denial mismatch: %q", reason)
	}
	// Regular attacks home onto the opponent and settle on death.
	hitEvents := bossSwing(h, tokenA, peerA, &seqA)
	hit, ok := findEvent(hitEvents, eventHit)
	if !ok || hit.Source != pA.ID || hit.Target != pB.ID || hit.Amount != 60 {
		t.Fatalf("duel swing did not damage opponent: %+v", hitEvents)
	}
	if pB.fighter.hp != 60 {
		t.Fatalf("opponent hp mismatch after first duel hit: %d", pB.fighter.hp)
	}
	killEvents := bossSwing(h, tokenA, peerA, &seqA)
	finished, ok := findEvent(killEvents, eventDuel)
	if !ok || finished.Source != pA.ID || finished.Target != pB.ID || finished.Reason != "finished" {
		t.Fatalf("duel death settlement event missing: %+v", killEvents)
	}
	if pB.fighter.alive || h.world.duels.opponent(pB.ID) != "" || h.world.duels.opponent(pA.ID) != "" {
		t.Fatalf("duel death did not clear active state: B alive=%v A duel=%q B duel=%q",
			pB.fighter.alive, h.world.duels.opponent(pA.ID), h.world.duels.opponent(pB.ID))
	}
	audit, ok := findAudit(h.world.pendingAudits, "duel")
	if !ok || audit.WinnerID != pA.ID || audit.LoserID != pB.ID || audit.SubjectID != pB.ID ||
		audit.TargetID != pA.ID || audit.Detail["outcome"] != "death" || audit.Detail["killer"] != pA.ID ||
		audit.Detail["map"] != "map.test" {
		t.Fatalf("duel death audit mismatch: %+v", h.world.pendingAudits)
	}
	// Respawn B, start a second duel and forfeit.
	h.step(62)
	h.place(tokenA, -5, 0)
	h.place(tokenB, -3.6, 0)
	duel(tokenA, peerA, nextSeq(&seqA), pB.ID)
	h.step(2)
	duel(tokenB, peerB, nextSeq(&seqB), pA.ID)
	h.step(2)
	if h.world.duels.opponent(pA.ID) != pB.ID {
		t.Fatalf("second duel did not start: %q", h.world.duels.opponent(pA.ID))
	}
	start = len(h.world.combat.events)
	duel(tokenB, peerB, nextSeq(&seqB), "")
	h.step(2)
	events = combatEventsSince(h.world, start)
	finished, ok = findEvent(events, eventDuel)
	if !ok || finished.Source != pA.ID || finished.Target != pB.ID || finished.Reason != "finished" {
		t.Fatalf("duel forfeit event mismatch: %+v", events)
	}
	if h.world.duels.opponent(pA.ID) != "" || h.world.duels.opponent(pB.ID) != "" {
		t.Fatal("forfeit did not clear active duel state")
	}
	audit, ok = findAudit(h.world.pendingAudits, "duel")
	if !ok || audit.WinnerID != pA.ID || audit.LoserID != pB.ID || audit.Detail["outcome"] != "forfeit" {
		t.Fatalf("duel forfeit audit mismatch: %+v", audit)
	}
}

func jsonMarshalPlayer(player combatPlayerState) (string, error) {
	raw, err := json.Marshal(player)
	return string(raw), err
}

func TestDuelDeclineCancelDisconnectAndSafeZone(t *testing.T) {
	h := newCombatHarness(t, phase7Spawns())
	tokenA, peerA, _ := h.join()
	tokenB, peerB, _ := h.join()
	pA := h.world.players[tokenA]
	pB := h.world.players[tokenB]
	h.place(tokenA, -5, 0)
	h.place(tokenB, -3.6, 0)
	var seqA, seqB uint64
	duel := func(token string, peer *peer, seq uint64, target string) {
		h.world.applyAction(token, peer, actionInput{Seq: seq, Action: "duel", Target: target})
	}
	// Safe zone denies both invitation and acceptance.
	h.place(tokenA, 0, 0)
	start := len(h.world.combat.events)
	duel(tokenA, peerA, nextSeq(&seqA), pB.ID)
	if reason := lastDeniedReason(combatEventsSince(h.world, start)); reason != "safe_zone" {
		t.Fatalf("safe-zone duel denial mismatch: %q", reason)
	}
	h.place(tokenA, -5, 0)
	// Decline.
	duel(tokenA, peerA, nextSeq(&seqA), pB.ID)
	h.step(2)
	start = len(h.world.combat.events)
	duel(tokenB, peerB, nextSeq(&seqB), "")
	h.step(2)
	events := combatEventsSince(h.world, start)
	declined, ok := findEvent(events, eventDuel)
	if !ok || declined.Source != pB.ID || declined.Target != pA.ID || declined.Reason != "declined" {
		t.Fatalf("duel decline event mismatch: %+v", events)
	}
	if h.world.duels.opponent(pA.ID) != "" || h.world.duels.opponent(pB.ID) != "" {
		t.Fatal("declined invitation created active duel")
	}
	// Cancel own invite.
	duel(tokenA, peerA, nextSeq(&seqA), pB.ID)
	h.step(2)
	start = len(h.world.combat.events)
	duel(tokenA, peerA, nextSeq(&seqA), "")
	h.step(2)
	events = combatEventsSince(h.world, start)
	cancelled, ok := findEvent(events, eventDuel)
	if !ok || cancelled.Source != pA.ID || cancelled.Target != pB.ID || cancelled.Reason != "cancelled" {
		t.Fatalf("duel cancel event mismatch: %+v", events)
	}
	// Active duel ends as cancelled when a participant disconnects; no audit.
	duel(tokenA, peerA, nextSeq(&seqA), pB.ID)
	h.step(2)
	duel(tokenB, peerB, nextSeq(&seqB), pA.ID)
	h.step(2)
	if h.world.duels.opponent(pA.ID) != pB.ID {
		t.Fatalf("duel did not start before disconnect: %q", h.world.duels.opponent(pA.ID))
	}
	start = len(h.world.combat.events)
	peerB.cancel()
	h.step(2)
	events = combatEventsSince(h.world, start)
	cancelled, ok = findEvent(events, eventDuel)
	if !ok || cancelled.Target != pB.ID || cancelled.Reason != "cancelled" {
		t.Fatalf("disconnect duel cancellation mismatch: %+v", events)
	}
	if h.world.duels.opponent(pA.ID) != "" || h.world.duels.inDuel(pA.ID) {
		t.Fatal("disconnect left the opponent in an active duel")
	}
	if audit, ok := findAudit(h.world.pendingAudits, "duel"); ok {
		t.Fatalf("disconnect cancellation created a settlement audit: %+v", audit)
	}
}

func TestDuelMultiplierAndEnrageValidation(t *testing.T) {
	h := newGrowthHarness(t, phase7Spawns())
	h.world = newInstance(phase7BossLayout())
	monster := h.world.combat.monsterByID["actor.boss"]
	rules := h.world.combat.profile.Monsters["monster.boss"]
	if monsterEnraged(monster, rules) {
		t.Fatal("full-health boss started enraged")
	}
	monster.hp = 150
	if !monsterEnraged(monster, rules) {
		t.Fatal("boss at threshold was not enraged")
	}
	if math.Abs(rules.Boss.EnrageMoveSpeedMultiplier-1.25) > 1e-9 ||
		math.Abs(rules.Boss.EnrageDamageMultiplier-1.35) > 1e-9 {
		t.Fatalf("boss multipliers not preserved: %+v", rules.Boss)
	}
	invalid := rules
	bad := *rules.Boss
	bad.CoopRadiusM = 1
	invalid.Boss = &bad
	layout := phase7BossLayout()
	layout.Combat.Monsters["monster.boss"] = invalid
	if err := validateCombatProfile(layout.Combat); err == nil {
		t.Fatal("out-of-range boss cooperation radius was accepted")
	}
}

func TestQuestCarryViewOnMapWithoutLocalGiver(t *testing.T) {
	source := phase6Layout(phase7Spawns())
	npcs, quests := phase6QuestFixture()
	source.NPCs, source.Quests = npcs, quests
	source.WorldQuests = map[string]questRules{"quest.test": quests[0]}
	destination := phase7PortalLayout()
	destination.Quests = nil
	destination.NPCs = nil
	destination.WorldQuests = map[string]questRules{"quest.test": quests[0]}
	dest := newInstance(destination)
	if dest.quests == nil {
		t.Fatal("destination map did not keep a world quest catalog")
	}
	p := &player{position: position{ID: "p", X: 0, Z: 0}}
	if err := dest.quests.restore(p, &questProgressState{Quests: map[string]questRecord{
		"quest.test": {Status: questStatusCompleted, Progress: []int{1}},
	}}); err != nil {
		t.Fatalf("carried quest restore failed: %v", err)
	}
	view := dest.quests.view(p)
	if view == nil || view.ID != "quest.test" || view.Status != questStatusCompleted ||
		len(view.Progress) != 1 || view.Progress[0] != 1 {
		t.Fatalf("carried quest view mismatch: %+v", view)
	}
	if view := dest.quests.view(&player{}); view != nil {
		t.Fatalf("destination map invented a quest for a fresh character: %+v", view)
	}
}
