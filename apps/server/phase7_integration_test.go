//go:build integration

package main

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

func TestPostgresTransferCheckpointSettlementAuditAndMapFence(t *testing.T) {
	const sourceMap = "map.phase7_source"
	const targetMap = "map.phase7_dest"
	store := integrationGrowthStore(t, sourceMap)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()

	record, err := store.create(ctx, randomHexToken(t), position{X: 5, Z: 1})
	if err != nil {
		t.Fatal(err)
	}
	defer func() {
		_, _ = store.db.ExecContext(ctx, "DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, record.ID)
	}()
	transferID := randID()
	bossID := randID()
	duelID := randID()
	defer func() {
		_, _ = store.db.ExecContext(ctx, `DELETE FROM settlement_audit
			WHERE realm_id=$1 AND settlement_id IN ($2,$3,$4)`, testRealm, transferID, bossID, duelID)
	}()
	var version int
	if err := store.db.QueryRowContext(ctx, "SELECT MAX(version) FROM schema_migrations").Scan(&version); err != nil {
		t.Fatal(err)
	}
	if version < 7 {
		t.Fatalf("schema version %d is older than maps/audit migration", version)
	}
	var columns int
	if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM information_schema.columns
		WHERE table_name='position_checkpoints' AND column_name='map_id'`).Scan(&columns); err != nil || columns != 1 {
		t.Fatalf("position_checkpoints.map_id missing: count=%d err=%v", columns, err)
	}
	operation := randID()
	point := checkpoint{
		token: "unused", characterID: record.ID, operationID: operation,
		expectedRevision: record.revision, position: position{X: 5, Z: 1},
		transfer: &portalTransfer{
			SettlementID: transferID, PortalID: "portal.test", TargetMapID: targetMap, X: 3.5, Z: -2.5,
		},
		audits: []settlementAudit{
			{
				SettlementID: transferID, Kind: "transfer", SubjectID: record.ID, TargetID: targetMap,
				Detail: map[string]any{"portal": "portal.test", "from_map": sourceMap, "to_map": targetMap},
			},
			{
				SettlementID: bossID, Kind: "boss_kill", SubjectID: "actor.boss", TargetID: record.ID,
				DropID: "drop.1", ItemID: "item.crown_moonspine",
				Detail: map[string]any{"monster": "monster.crown_lord", "contributors": map[string]int{record.ID: 180}},
			},
			{
				SettlementID: duelID, Kind: "duel", SubjectID: record.ID, TargetID: "winner", WinnerID: "winner",
				LoserID: record.ID, Detail: map[string]any{"outcome": "death", "map": sourceMap},
			},
		},
	}
	revision, err := store.save(ctx, point)
	if err != nil {
		t.Fatalf("transfer save failed: %v", err)
	}
	var mapID string
	var x, z float64
	var combatNull bool
	if err := store.db.QueryRowContext(ctx, `SELECT map_id, position_x, position_z, combat_state IS NULL
		FROM characters WHERE realm_id=$1 AND character_id=$2`, testRealm, record.ID).Scan(&mapID, &x, &z, &combatNull); err != nil {
		t.Fatal(err)
	}
	if mapID != targetMap || x != 3.5 || z != -2.5 || !combatNull {
		t.Fatalf("transferred character state mismatch: map=%q x=%v z=%v combatNull=%v", mapID, x, z, combatNull)
	}
	var checkpointMap string
	var checkpointX, checkpointZ float64
	if err := store.db.QueryRowContext(ctx, `SELECT map_id, position_x, position_z FROM position_checkpoints
		WHERE realm_id=$1 AND character_id=$2 AND operation_id=$3`, testRealm, record.ID, operation).
		Scan(&checkpointMap, &checkpointX, &checkpointZ); err != nil {
		t.Fatal(err)
	}
	if checkpointMap != targetMap || checkpointX != 3.5 || checkpointZ != -2.5 {
		t.Fatalf("transfer checkpoint row mismatch: map=%q x=%v z=%v", checkpointMap, checkpointX, checkpointZ)
	}
	var kinds int
	if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM settlement_audit
		WHERE realm_id=$1 AND settlement_id IN ($2,$3,$4)`, testRealm, transferID, bossID, duelID).Scan(&kinds); err != nil || kinds != 3 {
		t.Fatalf("settlement audits missing: count=%d err=%v", kinds, err)
	}
	var portal, contributor, outcome string
	if err := store.db.QueryRowContext(ctx, `SELECT detail->>'portal' FROM settlement_audit
		WHERE realm_id=$1 AND settlement_id=$2`, testRealm, transferID).Scan(&portal); err != nil || portal != "portal.test" {
		t.Fatalf("transfer audit detail mismatch: %q %v", portal, err)
	}
	if err := store.db.QueryRowContext(ctx, `SELECT detail->'contributors'->>$3 FROM settlement_audit
		WHERE realm_id=$1 AND settlement_id=$2`, testRealm, bossID, record.ID).Scan(&contributor); err != nil || contributor != "180" {
		t.Fatalf("boss audit contributors mismatch: %q %v", contributor, err)
	}
	var winner, loser string
	if err := store.db.QueryRowContext(ctx, `SELECT winner_id, loser_id, detail->>'outcome' FROM settlement_audit
		WHERE realm_id=$1 AND settlement_id=$2`, testRealm, duelID).Scan(&winner, &loser, &outcome); err != nil ||
		winner != "winner" || loser != record.ID || outcome != "death" {
		t.Fatalf("duel audit mismatch: winner=%q loser=%q outcome=%q err=%v", winner, loser, outcome, err)
	}
	// Replaying the same checkpoint is idempotent and does not duplicate audits.
	replayedRevision, err := store.save(ctx, point)
	if err != nil || replayedRevision != revision {
		t.Fatalf("idempotent transfer replay mismatch: revision=%d err=%v", replayedRevision, err)
	}
	if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM settlement_audit
		WHERE realm_id=$1 AND settlement_id IN ($2,$3,$4)`, testRealm, transferID, bossID, duelID).Scan(&kinds); err != nil || kinds != 3 {
		t.Fatalf("replayed transfer duplicated audits: count=%d err=%v", kinds, err)
	}
	// A source-map store may no longer update the character after transfer.
	next := checkpoint{
		token: "unused", characterID: record.ID, operationID: randID(),
		expectedRevision: revision, position: position{X: 6, Z: 1},
	}
	if _, err := store.save(ctx, next); !errors.Is(err, errWorldFenced) {
		t.Fatalf("source map save was not fenced after transfer: %v", err)
	}
}

func randID() string {
	return rand.Text()
}

func TestPostgresPortalTransferTicketAndMapReentry(t *testing.T) {
	url := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if url == "" {
		t.Fatal("MINI_LEGEND_TEST_DATABASE_URL is required")
	}
	suffix := randomSuffix(t)
	sourceMap := "map.phase7_portal_src_" + suffix
	destMap := "map.phase7_portal_dst_" + suffix
	ctx, cancel := context.WithTimeout(context.Background(), 35*time.Second)
	defer cancel()
	sourceStore, err := openPostgresForMapSlot(ctx, url, testRealm, sourceMap, 0)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(sourceStore.Close)
	destStore, err := openPostgresForMapSlot(ctx, url, testRealm, destMap, 0)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(destStore.Close)

	version := strings.Repeat("d", 64)
	sourceLayout := testCombatLayout(phase7Spawns())
	sourceLayout.MapID = sourceMap
	sourceLayout.Spawn = [2]float64{0, 0}
	profile := testGrowthProfile()
	profile.Map = sourceMap
	sourceLayout.Growth = profile
	sourceLayout.Portals = []portalRules{{
		ID: "portal.phase7", Map: sourceMap, PositionXZ: [2]float64{0.5, 0}, RadiusM: 2.4,
		TargetMap: destMap, TargetSpawnXZ: [2]float64{4, 0}, MinLevel: 1,
	}}
	if err := validatePortalRules(sourceLayout); err != nil {
		t.Fatal(err)
	}
	destLayout := testCombatLayout(phase7Spawns())
	destLayout.MapID = destMap
	destLayout.Spawn = [2]float64{4, 0}
	destProfile := testGrowthProfile()
	destProfile.Map = destMap
	destLayout.Growth = destProfile
	worldCtx, stopWorld := context.WithCancel(context.Background())
	defer stopWorld()
	hub := newRealmHub(nil)
	sourceEndpoint, err := newWorldEndpointWithHub(worldCtx,
		worldConfig{ContentVersion: version, Layout: sourceLayout}, sourceStore, hub, testRealm, 0)
	if err != nil {
		t.Fatal(err)
	}
	hub.addEndpoint(sourceEndpoint)
	destEndpoint, err := newWorldEndpointWithHub(worldCtx,
		worldConfig{ContentVersion: version, Layout: destLayout}, destStore, hub, testRealm, 0)
	if err != nil {
		t.Fatal(err)
	}
	hub.addEndpoint(destEndpoint)
	t.Cleanup(func() {
		stopWorld()
		<-sourceEndpoint.done
		<-sourceEndpoint.workerDone
		<-destEndpoint.done
		<-destEndpoint.workerDone
	})
	mux := http.NewServeMux()
	registerAccountAPI(mux, &accountAPI{
		realmID: testRealm, realmName: "夜色边境", realmStatus: realmStatusOpen,
		mapID: sourceMap, contentVersion: version, layout: sourceLayout,
		layouts: map[string]mapLayout{sourceMap: sourceLayout, destMap: destLayout},
		hub:     hub, store: sourceStore,
	})
	mux.HandleFunc("GET /world", hub.serveWorld)
	server := httptest.NewServer(mux)
	t.Cleanup(server.Close)
	client := server.Client()
	username := "portal_" + suffix
	t.Cleanup(func() {
		_, _ = sourceStore.db.Exec("DELETE FROM accounts WHERE username = $1", username)
	})
	registered := callAPI(t, client, "POST", server.URL+"/api/v1/accounts", "",
		map[string]string{"username": username, "password": "nightfall1"})
	if registered.Status != http.StatusCreated {
		t.Fatalf("registration failed: %d %s", registered.Status, registered.Raw)
	}
	sessionToken := registered.Body["session"].(map[string]any)["token"].(string)
	created := callAPI(t, client, "POST", server.URL+"/api/v1/characters", sessionToken,
		map[string]string{"name": "传送甲"})
	if created.Status != http.StatusCreated {
		t.Fatalf("character creation failed: %d %s", created.Status, created.Raw)
	}
	characterID := created.Body["character"].(map[string]any)["id"].(string)
	t.Cleanup(func() {
		_, _ = sourceStore.db.Exec("DELETE FROM characters WHERE realm_id = $1 AND character_id = $2", testRealm, characterID)
		_, _ = sourceStore.db.Exec("DELETE FROM settlement_audit WHERE realm_id = $1 AND subject_id = $2", testRealm, characterID)
	})
	issued := callAPI(t, client, "POST", server.URL+"/api/v1/characters/"+characterID+"/enter", sessionToken, nil)
	if issued.Status != http.StatusOK || issued.Body["map_id"] != sourceMap ||
		issued.Body["ws_path"] != "/world?slot=0" {
		t.Fatalf("source ticket response mismatch: %d %s", issued.Status, issued.Raw)
	}
	dial := func(wsPath, ticketValue string) (*websocket.Conn, welcome) {
		t.Helper()
		wsURL := "ws" + strings.TrimPrefix(server.URL, "http") + wsPath
		conn, _, err := websocket.Dial(ctx, wsURL, nil)
		if err != nil {
			t.Fatal(err)
		}
		if err := writeMessage(ctx, conn, hello{
			Type: "hello", Protocol: protocolVersion, ContentVersion: version, Ticket: ticketValue,
		}); err != nil {
			t.Fatal(err)
		}
		var joined welcome
		if err := readMessage(ctx, conn, &joined); err != nil {
			t.Fatal(err)
		}
		if joined.Type != "welcome" {
			t.Fatalf("expected welcome, got %+v", joined)
		}
		return conn, joined
	}
	conn, joined := dial("/world?slot=0", issued.Body["ticket"].(string))
	if joined.MapID != sourceMap || joined.SelfID != characterID {
		t.Fatalf("source welcome mismatch: %+v", joined)
	}
	portalID := "portal.phase7"
	sendAction(t, ctx, conn, actionMessage{ActionSeq: 1, Action: "portal", PortalID: &portalID})
	noticeDeadline := time.Now().Add(8 * time.Second)
	var notice struct {
		Type   string `json:"type"`
		MapID  string `json:"map_id"`
		Portal string `json:"portal"`
	}
	for {
		if time.Now().After(noticeDeadline) {
			t.Fatal("transfer notice did not arrive")
		}
		var raw json.RawMessage
		if err := readMessage(ctx, conn, &raw); err != nil {
			t.Fatalf("reading transfer notice: %v", err)
		}
		var header struct {
			Type   string `json:"type"`
			MapID  string `json:"map_id"`
			Portal string `json:"portal"`
		}
		if err := json.Unmarshal(raw, &header); err != nil {
			t.Fatalf("decoding server message: %v", err)
		}
		if header.Type == "transfer" {
			notice.MapID, notice.Portal = header.MapID, header.Portal
			break
		}
	}
	if notice.MapID != destMap || notice.Portal != portalID {
		t.Fatalf("transfer notice mismatch: %+v", notice)
	}
	_ = conn.Close(websocket.StatusNormalClosure, "")
	reissued := callAPI(t, client, "POST", server.URL+"/api/v1/characters/"+characterID+"/enter", sessionToken, nil)
	if reissued.Status != http.StatusOK || reissued.Body["map_id"] != destMap {
		t.Fatalf("destination ticket response mismatch: %d %s", reissued.Status, reissued.Raw)
	}
	wsPath := reissued.Body["ws_path"].(string)
	if !strings.Contains(wsPath, "map="+destMap) {
		t.Fatalf("destination ws path did not select map: %q", wsPath)
	}
	destConn, destWelcome := dial(wsPath, reissued.Body["ticket"].(string))
	defer destConn.Close(websocket.StatusNormalClosure, "")
	if destWelcome.MapID != destMap || destWelcome.SelfID != characterID {
		t.Fatalf("destination welcome mismatch: %+v", destWelcome)
	}
	var placed bool
	for _, point := range destWelcome.Baseline.Players {
		if point.ID == characterID && point.X == 4 && point.Z == 0 {
			placed = true
		}
	}
	if !placed {
		t.Fatalf("destination baseline did not place character at portal spawn: %+v", destWelcome.Baseline.Players)
	}
	var persistedMap string
	if err := sourceStore.db.QueryRowContext(ctx, "SELECT map_id FROM characters WHERE realm_id=$1 AND character_id=$2",
		testRealm, characterID).Scan(&persistedMap); err != nil || persistedMap != destMap {
		t.Fatalf("persisted character map mismatch: %q %v", persistedMap, err)
	}
	var auditCount int
	if err := sourceStore.db.QueryRowContext(ctx, `SELECT count(*) FROM settlement_audit
		WHERE realm_id=$1 AND kind='transfer' AND subject_id=$2 AND target_id=$3`,
		testRealm, characterID, destMap).Scan(&auditCount); err != nil || auditCount != 1 {
		t.Fatalf("transfer settlement audit mismatch: count=%d err=%v", auditCount, err)
	}
}
