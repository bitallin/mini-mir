//go:build integration

package main

import (
	"context"
	"crypto/rand"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

func phase6IntegrationConfig(mapID string) worldConfig {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 7.2, Z: 0}})
	layout.MapID = mapID
	layout.Spawn = [2]float64{5.6, 0}
	layout.InterestRadiusM = 20
	layout.Growth = testGrowthProfile()
	layout.Growth.Map = mapID
	layout.Combat.Skills = map[string]skillRules{"skill.flame_wheel": testFlameWheelRules()}
	layout.NPCs = []npcRules{{
		ID: "npc.test", Map: mapID, PositionXZ: [2]float64{1.2, 0}, FacingXZ: [2]float64{1, 0},
		InteractionRadiusM: 6.0, Quests: []string{"quest.test"},
	}}
	layout.Quests = []questRules{{
		ID: "quest.test", Map: mapID, GiverNPC: "npc.test",
		Objectives: []questObjectiveRules{{Kind: "kill", Monster: "monster.dummy", Count: 1, Label: "击杀木桩"}},
		Reward:     questRewardRules{XP: 100},
	}}
	if err := validateQuestContent(layout, layout.NPCs, layout.Quests); err != nil {
		panic(err)
	}
	return worldConfig{ContentVersion: strings.Repeat("f", 64), Layout: layout}
}

func sendAction(t *testing.T, ctx context.Context, conn *websocket.Conn, message actionMessage) {
	t.Helper()
	if message.Type == "" {
		message.Type = "action"
	}
	if err := writeMessage(ctx, conn, message); err != nil {
		t.Fatal(err)
	}
}

func TestPostgresQuestProgressSurvivesRestartAndAutoIsOnlineOnly(t *testing.T) {
	const mapID = "map.quest_restart_test"
	store := integrationGrowthStore(t, mapID)
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	config := phase6IntegrationConfig(mapID)

	worldCtx1, stopWorld1 := context.WithCancel(ctx)
	world1, err := newWorldEndpoint(worldCtx1, config, store)
	if err != nil {
		t.Fatal(err)
	}
	server1 := httptest.NewServer(http.HandlerFunc(world1.serve))
	token := randomHexToken(t)
	conn, joined := dialPersistent(t, ctx, server1, config.ContentVersion, token, "")
	characterID := joined.SelfID
	defer func() {
		_, _ = store.db.ExecContext(ctx, "DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, characterID)
	}()
	if joined.Baseline.Combat == nil || len(joined.Baseline.Combat.Players) != 1 ||
		joined.Baseline.Combat.Players[0].Quest == nil ||
		joined.Baseline.Combat.Players[0].Quest.Status != questStatusAvailable {
		t.Fatalf("baseline quest missing: %+v", joined.Baseline.Combat)
	}
	npcID := "npc.test"
	sendAction(t, ctx, conn, actionMessage{ActionSeq: 1, Action: "interact", NPCID: &npcID})
	waitSnapshot(t, ctx, conn, func(snap snapshot) bool {
		if snap.Combat == nil {
			return false
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventTalk && event.Reason == "accepted" && event.Quest == "quest.test" {
				return true
			}
		}
		return false
	})
	// Kill the dummy through the authoritative socket; quest progress advances.
	held := true
	sendAction(t, ctx, conn, actionMessage{ActionSeq: 2, Action: "attack", Held: &held})
	waitSnapshot(t, ctx, conn, func(snap snapshot) bool {
		if snap.Combat == nil {
			return false
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventDeath {
				return true
			}
		}
		return false
	})
	held = false
	sendAction(t, ctx, conn, actionMessage{ActionSeq: 3, Action: "attack", Held: &held})
	progressed := waitSnapshot(t, ctx, conn, func(snap snapshot) bool {
		return snap.Combat != nil && len(snap.Combat.Players) == 1 &&
			snap.Combat.Players[0].Quest != nil && snap.Combat.Players[0].Quest.Status == questStatusActive &&
			len(snap.Combat.Players[0].Quest.Progress) == 1 && snap.Combat.Players[0].Quest.Progress[0] == 1
	})
	if progressed.Combat.Players[0].Quest.Progress[0] != 1 {
		t.Fatalf("quest progress not delivered: %+v", progressed.Combat.Players[0].Quest)
	}
	// Enable auto immediately before shutdown; it must not persist offline.
	enabled := true
	sendAction(t, ctx, conn, actionMessage{ActionSeq: 4, Action: "auto", Enabled: &enabled})
	waitSnapshot(t, ctx, conn, func(snap snapshot) bool {
		if snap.Combat == nil {
			return false
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventAuto && event.Reason == "enabled" {
				return true
			}
		}
		return false
	})
	if err := world1.stop(ctx); err != nil {
		t.Fatalf("shutdown flush: %v", err)
	}
	server1.Close()
	conn.CloseNow()
	stopWorld1()
	<-world1.done
	<-world1.workerDone

	saved, err := store.load(ctx, token)
	if err != nil || saved.Quests == nil {
		t.Fatalf("committed quest state missing: %+v err=%v", saved.Quests, err)
	}
	record := saved.Quests.Quests["quest.test"]
	if record.Status != questStatusActive || len(record.Progress) != 1 || record.Progress[0] != 1 {
		t.Fatalf("committed quest progress mismatch: %+v", record)
	}
	var version int
	if err := store.db.QueryRowContext(ctx, "SELECT MAX(version) FROM schema_migrations").Scan(&version); err != nil || version < 6 {
		t.Fatalf("quest migration not applied: version=%d err=%v", version, err)
	}
	var columns int
	if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM information_schema.columns
		WHERE table_name IN ('characters','position_checkpoints') AND column_name='quest_state'`).Scan(&columns); err != nil || columns != 2 {
		t.Fatalf("quest_state columns missing: count=%d err=%v", columns, err)
	}
	var claimSlotColumns int
	if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM information_schema.columns
		WHERE table_name='pickup_claims' AND column_name='instance_slot'`).Scan(&claimSlotColumns); err != nil || claimSlotColumns != 1 {
		t.Fatalf("pickup_claims instance_slot missing: count=%d err=%v", claimSlotColumns, err)
	}
	store.Close()

	store2 := integrationGrowthStore(t, mapID)
	defer func() {
		_, _ = store2.db.ExecContext(ctx, "DELETE FROM world_drop_state WHERE realm_id=$1 AND map_id=$2", testRealm, mapID)
		_, _ = store2.db.ExecContext(ctx, "DELETE FROM world_combat_state WHERE realm_id=$1 AND map_id=$2", testRealm, mapID)
	}()
	worldCtx2, stopWorld2 := context.WithCancel(ctx)
	defer stopWorld2()
	world2, err := newWorldEndpoint(worldCtx2, config, store2)
	if err != nil {
		t.Fatal(err)
	}
	server2 := httptest.NewServer(http.HandlerFunc(world2.serve))
	defer server2.Close()
	conn2, resumed := dialPersistent(t, ctx, server2, config.ContentVersion, "", token)
	defer conn2.CloseNow()
	if resumed.Baseline.Combat == nil || len(resumed.Baseline.Combat.Players) != 1 {
		t.Fatalf("restored baseline missing player: %+v", resumed.Baseline.Combat)
	}
	self := resumed.Baseline.Combat.Players[0]
	if self.Auto {
		t.Fatal("auto hunt persisted across a server restart")
	}
	if self.Quest == nil || self.Quest.Status != questStatusActive || len(self.Quest.Progress) != 1 ||
		self.Quest.Progress[0] != 1 {
		t.Fatalf("quest progress did not survive restart: %+v", self.Quest)
	}
	// Talk to the giver after restart to complete the quest and grant its XP.
	sendAction(t, ctx, conn2, actionMessage{ActionSeq: 1, Action: "interact", NPCID: &npcID})
	completed := waitSnapshot(t, ctx, conn2, func(snap snapshot) bool {
		if snap.Combat == nil {
			return false
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventTalk && event.Reason == "completed" && event.Amount == 100 {
				return true
			}
		}
		return false
	})
	if len(completed.Combat.Players) != 1 || completed.Combat.Players[0].Quest == nil ||
		completed.Combat.Players[0].Quest.Status != questStatusCompleted ||
		completed.Combat.Players[0].Growth == nil || completed.Combat.Players[0].Growth.Level != 2 {
		t.Fatalf("quest turn-in after restart incomplete: %+v", completed.Combat.Players)
	}
	if err := world2.stop(ctx); err != nil {
		t.Fatalf("second shutdown flush: %v", err)
	}
	final, err := store2.load(ctx, token)
	if err != nil || final.Quests == nil || final.Quests.Quests["quest.test"].Status != questStatusCompleted {
		t.Fatalf("completed quest state was not persisted: %+v err=%v", final.Quests, err)
	}
}

// TestPostgresPickupClaimsAreScopedBySlot guards the Phase 6 schema repair:
// each map slot allocates its own "drop.1" sequence, so the pickup claim
// uniqueness must include instance_slot while keeping same-slot claims unique.
func TestPostgresPickupClaimsAreScopedBySlot(t *testing.T) {
	url := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if url == "" {
		t.Fatal("MINI_LEGEND_TEST_DATABASE_URL is required")
	}
	const mapID = "map.pickup_slot_claim_test"
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	store0, err := openPostgresForMapSlot(ctx, url, testRealm, mapID, 0)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(store0.Close)
	store1, err := openPostgresForMapSlot(ctx, url, testRealm, mapID, 1)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(store1.Close)

	token0, token1, token2 := rand.Text(), rand.Text(), rand.Text()
	record0, err := store0.create(ctx, token0, position{X: 6.4, Z: 0})
	if err != nil {
		t.Fatal(err)
	}
	record1, err := store0.create(ctx, token1, position{X: 6.4, Z: 0})
	if err != nil {
		t.Fatal(err)
	}
	record2, err := store0.create(ctx, token2, position{X: 6.4, Z: 0})
	if err != nil {
		t.Fatal(err)
	}
	for _, id := range []string{record0.ID, record1.ID, record2.ID} {
		id := id
		t.Cleanup(func() {
			_, _ = store0.db.ExecContext(context.Background(), "DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, id)
		})
	}
	claim := func(store *postgresStore, record storedPlayer, requestID string) error {
		progress := &playerProgressState{
			Level: 1, Equipped: starterInstanceID,
			Bag:              []ownedItem{{ID: starterInstanceID, Item: "item.moss_iron_spear"}, {ID: "drop.1", Item: "item.lost_moonspine"}},
			FirstDropGranted: true,
			Pickups:          []pickupRecord{{RequestID: requestID, DropID: "drop.1", Item: "item.lost_moonspine"}},
		}
		point := checkpoint{
			token: token0, characterID: record.ID, operationID: rand.Text(), expectedRevision: 0,
			position: position{ID: record.ID, X: 6.4, Z: 0},
			progress: progress, drops: &mapGrowthState{NextDrop: 1}, dropsVersion: 1,
			pickup: &pickupClaim{RequestID: requestID, DropID: "drop.1", Item: "item.lost_moonspine"},
		}
		_, err := store.save(ctx, point)
		return err
	}
	if err := claim(store0, record0, "req-slot-0"); err != nil {
		t.Fatalf("slot 0 pickup claim failed: %v", err)
	}
	if err := claim(store1, record1, "req-slot-1"); err != nil {
		t.Fatalf("slot 1 pickup claim collided with slot 0: %v", err)
	}
	if err := claim(store1, record2, "req-slot-1b"); !errors.Is(err, errPickupClaimed) {
		t.Fatalf("same-slot duplicate drop claim was not refused: %v", err)
	}
	var rows int
	if err := store1.db.QueryRowContext(ctx, `SELECT count(*) FROM pickup_claims
		WHERE realm_id=$1 AND map_id=$2 AND instance_slot IN (0, 1)`, testRealm, mapID).Scan(&rows); err != nil || rows != 2 {
		t.Fatalf("expected one claim per slot, got rows=%d err=%v", rows, err)
	}
}
