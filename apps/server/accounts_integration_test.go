//go:build integration

package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

type wsRejection struct {
	Type string `json:"type"`
	Code string `json:"code"`
}

type apiReply struct {
	Status int
	Body   map[string]any
	Raw    []byte
}

func callAPI(t *testing.T, client *http.Client, method, url, token string, body any) apiReply {
	t.Helper()
	var reader *bytes.Reader
	if body == nil {
		reader = bytes.NewReader(nil)
	} else {
		raw, err := json.Marshal(body)
		if err != nil {
			t.Fatal(err)
		}
		reader = bytes.NewReader(raw)
	}
	request, err := http.NewRequest(method, url, reader)
	if err != nil {
		t.Fatal(err)
	}
	if body != nil {
		request.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		request.Header.Set("Authorization", "Bearer "+token)
	}
	response, err := client.Do(request)
	if err != nil {
		t.Fatal(err)
	}
	defer response.Body.Close()
	var raw bytes.Buffer
	_, _ = raw.ReadFrom(response.Body)
	reply := apiReply{Status: response.StatusCode, Raw: raw.Bytes()}
	if len(reply.Raw) > 0 {
		_ = json.Unmarshal(reply.Raw, &reply.Body)
	}
	return reply
}

func errorCode(reply apiReply) string {
	if errorValue, ok := reply.Body["error"].(map[string]any); ok {
		code, _ := errorValue["code"].(string)
		return code
	}
	return ""
}

func randomSuffix(t *testing.T) string {
	t.Helper()
	raw := make([]byte, 6)
	if _, err := rand.Read(raw); err != nil {
		t.Fatal(err)
	}
	return hex.EncodeToString(raw)
}

func TestAccountRealmAPITicketsAndReconnect(t *testing.T) {
	url := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if url == "" {
		t.Fatal("MINI_LEGEND_TEST_DATABASE_URL is required")
	}
	const mapID = "map.account_flow_test"
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	store, err := openPostgresForMapSlot(ctx, url, testRealm, mapID, 0)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(store.Close)

	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.MapID = mapID
	layout.Spawn = [2]float64{6.4, 0}
	layout.Growth = testGrowthProfile()
	layout.Growth.Map = mapID
	config := worldConfig{ContentVersion: strings.Repeat("e", 64), Layout: layout}
	worldCtx, stopWorld := context.WithCancel(context.Background())
	hub := newRealmHub(nil)
	endpoint, err := newWorldEndpointWithHub(worldCtx, config, store, hub, testRealm, 0)
	if err != nil {
		stopWorld()
		t.Fatal(err)
	}
	hub.addEndpoint(endpoint)
	mux := http.NewServeMux()
	registerAccountAPI(mux, &accountAPI{
		realmID: testRealm, realmName: "夜色边境", realmStatus: realmStatusOpen,
		mapID: mapID, contentVersion: config.ContentVersion, layout: layout, hub: hub, store: store,
	})
	mux.HandleFunc("GET /world", hub.serveWorld)
	server := httptest.NewServer(mux)
	t.Cleanup(func() {
		server.Close()
		stopWorld()
		<-endpoint.done
		<-endpoint.workerDone
	})

	suffix := randomSuffix(t)
	username := "keeper_" + suffix
	otherName := "other_" + suffix
	t.Cleanup(func() {
		_, _ = store.db.Exec("DELETE FROM accounts WHERE username IN ($1, $2)", username, otherName)
	})
	client := server.Client()

	realms := callAPI(t, client, "GET", server.URL+"/api/v1/realms", "", nil)
	if realms.Status != http.StatusOK || errorCode(realms) != "" {
		t.Fatalf("realm catalog failed: %d %s", realms.Status, realms.Raw)
	}
	realmList := realms.Body["realms"].([]any)
	realm := realmList[0].(map[string]any)
	if realm["id"] != testRealm || realm["map_id"] != mapID || realm["status"] != "open" ||
		realm["max_players_per_map"].(float64) != maxWorldSessions || realm["map_instances"].(float64) != 1 {
		t.Fatalf("unexpected realm catalog: %+v", realm)
	}

	// Validation and public error paths.
	bad := callAPI(t, client, "POST", server.URL+"/api/v1/accounts", "", map[string]string{"username": "a b", "password": "nightfall1"})
	if bad.Status != http.StatusBadRequest || errorCode(bad) != "invalid_username" {
		t.Fatalf("invalid username accepted: %d %s", bad.Status, bad.Raw)
	}
	bad = callAPI(t, client, "POST", server.URL+"/api/v1/accounts", "", map[string]string{"username": username, "password": "short"})
	if bad.Status != http.StatusBadRequest || errorCode(bad) != "invalid_password" {
		t.Fatalf("short password accepted: %d %s", bad.Status, bad.Raw)
	}
	registered := callAPI(t, client, "POST", server.URL+"/api/v1/accounts", "",
		map[string]string{"username": username, "password": "nightfall1"})
	if registered.Status != http.StatusCreated {
		t.Fatalf("registration failed: %d %s", registered.Status, registered.Raw)
	}
	session := registered.Body["session"].(map[string]any)
	token := session["token"].(string)
	account := registered.Body["account"].(map[string]any)
	accountID := account["id"].(string)
	if len(accountID) != 36 || len(token) != 64 {
		t.Fatalf("unexpected account/session shape: %s %d", accountID, len(token))
	}
	duplicate := callAPI(t, client, "POST", server.URL+"/api/v1/accounts", "",
		map[string]string{"username": strings.ToUpper(username), "password": "nightfall2"})
	if duplicate.Status != http.StatusConflict || errorCode(duplicate) != "username_taken" {
		t.Fatalf("duplicate username was not rejected: %d %s", duplicate.Status, duplicate.Raw)
	}
	wrong := callAPI(t, client, "POST", server.URL+"/api/v1/auth/login", "",
		map[string]string{"username": username, "password": "wrong-pass"})
	if wrong.Status != http.StatusUnauthorized || errorCode(wrong) != "invalid_credentials" {
		t.Fatalf("wrong password not rejected uniformly: %d %s", wrong.Status, wrong.Raw)
	}
	missing := callAPI(t, client, "POST", server.URL+"/api/v1/auth/login", "",
		map[string]string{"username": "missing_" + suffix, "password": "nightfall1"})
	if missing.Status != http.StatusUnauthorized || errorCode(missing) != "invalid_credentials" {
		t.Fatalf("unknown account not rejected uniformly: %d %s", missing.Status, missing.Raw)
	}
	login := callAPI(t, client, "POST", server.URL+"/api/v1/auth/login", "",
		map[string]string{"username": username, "password": "nightfall1"})
	if login.Status != http.StatusOK || login.Body["session"].(map[string]any)["token"].(string) == token {
		t.Fatalf("login did not issue a new session token: %d %s", login.Status, login.Raw)
	}

	// Character ownership and validation.
	if unauthorized := callAPI(t, client, "GET", server.URL+"/api/v1/characters", "", nil); unauthorized.Status != http.StatusUnauthorized {
		t.Fatalf("character list without a session succeeded: %d", unauthorized.Status)
	}
	badBody := callAPI(t, client, "POST", server.URL+"/api/v1/characters", token,
		map[string]string{"name": "错体角色", "body": "robot"})
	if badBody.Status != http.StatusBadRequest || errorCode(badBody) != "invalid_body" {
		t.Fatalf("invalid body accepted: %d %s", badBody.Status, badBody.Raw)
	}
	created := callAPI(t, client, "POST", server.URL+"/api/v1/characters", token, map[string]string{"name": "守夜人甲"})
	if created.Status != http.StatusCreated {
		t.Fatalf("character creation failed: %d %s", created.Status, created.Raw)
	}
	character := created.Body["character"].(map[string]any)
	characterID := character["id"].(string)
	if len(characterID) != 36 || character["name"] != "守夜人甲" || character["body"] != "male" || character["level"].(float64) != 1 || character["map_id"] != mapID {
		t.Fatalf("unexpected character record: %+v", character)
	}
	duplicateName := callAPI(t, client, "POST", server.URL+"/api/v1/characters", token, map[string]string{"name": "守夜人甲"})
	if duplicateName.Status != http.StatusConflict || errorCode(duplicateName) != "character_name_taken" {
		t.Fatalf("duplicate character name not rejected: %d %s", duplicateName.Status, duplicateName.Raw)
	}
	for index, name := range []string{"角色乙", "角色丙", "角色丁"} {
		payload := map[string]string{"name": name}
		if index == 0 {
			payload["body"] = "female"
		}
		reply := callAPI(t, client, "POST", server.URL+"/api/v1/characters", token, payload)
		if reply.Status != http.StatusCreated {
			t.Fatalf("character %d creation failed: %d %s", index, reply.Status, reply.Raw)
		}
	}
	limit := callAPI(t, client, "POST", server.URL+"/api/v1/characters", token, map[string]string{"name": "角色戊"})
	if limit.Status != http.StatusConflict || errorCode(limit) != "character_limit" {
		t.Fatalf("character limit was not enforced: %d %s", limit.Status, limit.Raw)
	}
	listed := callAPI(t, client, "GET", server.URL+"/api/v1/characters", token, nil)
	if listed.Status != http.StatusOK {
		t.Fatalf("character list failed: %d %s", listed.Status, listed.Raw)
	}
	characters := listed.Body["characters"].([]any)
	if len(characters) != maxCharactersPerAccount || listed.Body["realm_id"] != testRealm {
		t.Fatalf("unexpected character list: %s", listed.Raw)
	}
	if characters[0].(map[string]any)["body"] != "male" || characters[1].(map[string]any)["body"] != "female" {
		t.Fatalf("character list body mismatch: %s", listed.Raw)
	}

	// Another account cannot enter someone else's character.
	other := callAPI(t, client, "POST", server.URL+"/api/v1/accounts", "",
		map[string]string{"username": otherName, "password": "nightfall1"})
	if other.Status != http.StatusCreated {
		t.Fatalf("second registration failed: %d %s", other.Status, other.Raw)
	}
	otherToken := other.Body["session"].(map[string]any)["token"].(string)
	stolen := callAPI(t, client, "POST", server.URL+"/api/v1/characters/"+characterID+"/enter", otherToken, nil)
	if stolen.Status != http.StatusNotFound || errorCode(stolen) != "character_not_found" {
		t.Fatalf("cross-account enter succeeded: %d %s", stolen.Status, stolen.Raw)
	}

	issued := callAPI(t, client, "POST", server.URL+"/api/v1/characters/"+characterID+"/enter", token, nil)
	if issued.Status != http.StatusOK {
		t.Fatalf("ticket issue failed: %d %s", issued.Status, issued.Raw)
	}
	ticket := issued.Body["ticket"].(string)
	wsPath := issued.Body["ws_path"].(string)
	if len(ticket) != 64 || wsPath != "/world?slot=0" || issued.Body["instance_slot"].(float64) != 0 ||
		issued.Body["character"].(map[string]any)["body"] != "male" {
		t.Fatalf("unexpected ticket response: %s", issued.Raw)
	}

	wsURL := "ws" + strings.TrimPrefix(server.URL, "http") + wsPath
	dial := func(ticketValue string) (*websocket.Conn, any) {
		t.Helper()
		conn, _, err := websocket.Dial(ctx, wsURL, nil)
		if err != nil {
			t.Fatal(err)
		}
		if err := writeMessage(ctx, conn, hello{
			Type: "hello", Protocol: protocolVersion, ContentVersion: config.ContentVersion, Ticket: ticketValue,
		}); err != nil {
			t.Fatal(err)
		}
		var raw json.RawMessage
		if err := readMessage(ctx, conn, &raw); err != nil {
			t.Fatal(err)
		}
		var head struct {
			Type string `json:"type"`
		}
		if err := json.Unmarshal(raw, &head); err != nil {
			t.Fatal(err)
		}
		if head.Type == "welcome" {
			var joined welcome
			if err := json.Unmarshal(raw, &joined); err != nil {
				t.Fatal(err)
			}
			return conn, joined
		}
		var rejected wsRejection
		_ = json.Unmarshal(raw, &rejected)
		return conn, rejected
	}

	first, firstReply := dial(ticket)
	joined, ok := firstReply.(welcome)
	if !ok {
		t.Fatalf("ticket join failed: %+v", firstReply)
	}
	if joined.Protocol != protocolVersion || joined.RealmID != testRealm || joined.MapID != mapID ||
		joined.SelfID != characterID || joined.CharacterName != "守夜人甲" || joined.Body != bodyMale || joined.ResumeToken != "" ||
		joined.Generation != 1 || len(joined.Baseline.Players) != 1 || joined.Baseline.Players[0].Name != "守夜人甲" {
		t.Fatalf("unexpected ticket welcome: %+v", joined)
	}
	if joined.Baseline.Combat == nil || joined.Baseline.Combat.Players[0].Growth == nil ||
		joined.Baseline.Combat.Players[0].Growth.Equipped != starterInstanceID {
		t.Fatalf("account character did not receive starter growth: %+v", joined.Baseline.Combat)
	}
	// A second live connection for the same character is fenced with a clear refusal.
	second, secondReply := dial(ticket)
	rejected, ok := secondReply.(wsRejection)
	if !ok || rejected.Type != "rejected" || rejected.Code != "session_active" {
		t.Fatalf("second live connection was not fenced: %+v", secondReply)
	}
	second.CloseNow()

	// Move, wait for a committed checkpoint, then exercise reconnect with the
	// same short-lived ticket after the old connection closes.
	one, zero := 1.0, 0.0
	if err := writeMessage(ctx, first, move{Type: "move", InputSeq: 1, DX: &one, DZ: &zero}); err != nil {
		t.Fatal(err)
	}
	saved := waitSnapshot(t, ctx, first, func(state snapshot) bool {
		return state.Checkpoint != nil && state.Checkpoint.Revision > 0 && state.Checkpoint.X > 6.4
	})
	if saved.Checkpoint.X <= 6.4 || saved.Players[0].Name != "守夜人甲" {
		t.Fatalf("account character movement was not checkpointed: %+v", saved)
	}
	first.CloseNow()
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		follower, reply := dial(ticket)
		if resumed, ok := reply.(welcome); ok {
			if resumed.SelfID != characterID || resumed.CharacterName != "守夜人甲" || resumed.Generation != 2 {
				t.Fatalf("unexpected resumed welcome: %+v", resumed)
			}
			follower.CloseNow()
			break
		}
		follower.CloseNow()
		if code, ok := reply.(wsRejection); ok && code.Code != "session_active" {
			t.Fatalf("ticket reconnect failed: %+v", code)
		}
		time.Sleep(20 * time.Millisecond)
	}

	// Expired tickets are rejected; requesting a fresh ticket recovers.
	if _, err := store.db.ExecContext(ctx, `UPDATE world_tickets SET expires_at = now() - interval '1 second' WHERE character_id = $1`, characterID); err != nil {
		t.Fatal(err)
	}
	expired, expiredReply := dial(ticket)
	expiredCode, ok := expiredReply.(wsRejection)
	if !ok || expiredCode.Code != "ticket_invalid" {
		t.Fatalf("expired ticket was accepted: %+v", expiredReply)
	}
	expired.CloseNow()
	fresh := callAPI(t, client, "POST", server.URL+"/api/v1/characters/"+characterID+"/enter", token, nil)
	if fresh.Status != http.StatusOK || fresh.Body["ticket"].(string) == ticket {
		t.Fatalf("fresh ticket was not issued: %d %s", fresh.Status, fresh.Raw)
	}

	// Logout revokes the session token.
	logout := callAPI(t, client, "POST", server.URL+"/api/v1/auth/logout", token, nil)
	if logout.Status != http.StatusNoContent {
		t.Fatalf("logout failed: %d %s", logout.Status, logout.Raw)
	}
	revoked := callAPI(t, client, "GET", server.URL+"/api/v1/characters", token, nil)
	if revoked.Status != http.StatusUnauthorized {
		t.Fatalf("revoked session still worked: %d %s", revoked.Status, revoked.Raw)
	}
}

func TestAccountCharacterSurvivesWorldStoreRestart(t *testing.T) {
	url := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if url == "" {
		t.Fatal("MINI_LEGEND_TEST_DATABASE_URL is required")
	}
	const mapID = "map.account_restart_test"
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	store, err := openPostgresForMapSlot(ctx, url, testRealm, mapID, 0)
	if err != nil {
		t.Fatal(err)
	}
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.MapID = mapID
	layout.Spawn = [2]float64{6.4, 0}
	layout.Growth = testGrowthProfile()
	layout.Growth.Map = mapID
	config := worldConfig{ContentVersion: strings.Repeat("a", 64), Layout: layout}
	worldCtx, stopWorld := context.WithCancel(context.Background())
	endpoint, err := newWorldEndpointWithHub(worldCtx, config, store, nil, testRealm, 0)
	if err != nil {
		stopWorld()
		t.Fatal(err)
	}
	suffix := randomSuffix(t)
	username := "restart_" + suffix
	salt := []byte("0123456789abcdef")
	hash, err := passwordDigest("nightfall1", salt, 1000)
	if err != nil {
		t.Fatal(err)
	}
	account, err := store.createAccount(ctx, username, hash, salt, 1000)
	if err != nil {
		t.Fatal(err)
	}
	characterID := newUUID()
	spawn := position{X: 6.4, Z: 0}
	if _, err := store.createCharacter(ctx, account.ID, testRealm, mapID, "重启行者", characterNameKey("重启行者"), characterID, bodyMale, spawn); err != nil {
		t.Fatal(err)
	}
	// Seed durable account-owned progression so the ticket load path is checked
	// against real progress/equipment data as well as position.
	seedProgress := &playerProgressState{
		Level: 2, XP: 0, Equipped: "drop.1", FirstDropGranted: true,
		Bag: []ownedItem{{ID: starterInstanceID, Item: "item.moss_iron_spear"}, {ID: "drop.1", Item: "item.lost_moonspine"}},
	}
	if revision, err := store.save(ctx, checkpoint{
		token: "account:" + characterID, characterID: characterID, operationID: rand.Text(),
		expectedRevision: 0, position: spawn, progress: seedProgress,
	}); err != nil || revision != 1 {
		t.Fatalf("seed account progress: revision=%d err=%v", revision, err)
	}
	sessionToken := randomToken()
	if err := store.createAccountSession(ctx, account.ID, tokenDigest(sessionToken), time.Now().Add(time.Hour)); err != nil {
		t.Fatal(err)
	}
	ticket := randomToken()
	if err := store.createWorldTicket(ctx, tokenDigest(ticket), account.ID, testRealm, mapID, characterID, 0, time.Now().Add(time.Minute)); err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		endpoint.serve(w, r)
	}))
	wsURL := "ws" + strings.TrimPrefix(server.URL, "http") + "/world"
	conn, _, err := websocket.Dial(ctx, wsURL, nil)
	if err != nil {
		t.Fatal(err)
	}
	if err := writeMessage(ctx, conn, hello{
		Type: "hello", Protocol: protocolVersion, ContentVersion: config.ContentVersion, Ticket: ticket,
	}); err != nil {
		t.Fatal(err)
	}
	var joined welcome
	if err := readMessage(ctx, conn, &joined); err != nil {
		t.Fatal(err)
	}
	if joined.SelfID != characterID || joined.CharacterName != "重启行者" {
		t.Fatalf("unexpected join: %+v", joined)
	}
	if joined.Baseline.Combat == nil || len(joined.Baseline.Combat.Players) != 1 || joined.Baseline.Combat.Players[0].Growth == nil {
		t.Fatalf("account character did not restore seeded growth: %+v", joined.Baseline.Combat)
	}
	restoredGrowth := joined.Baseline.Combat.Players[0].Growth
	if restoredGrowth.Level != 2 || restoredGrowth.Attack != 88 || restoredGrowth.Equipped != "drop.1" || len(restoredGrowth.Bag) != 2 {
		t.Fatalf("account character restored wrong growth: %+v", restoredGrowth)
	}
	// Move through the normal input path so the character checkpoints.
	one, zero := 1.0, 0.0
	if err := writeMessage(ctx, conn, move{Type: "move", InputSeq: 1, DX: &one, DZ: &zero}); err != nil {
		t.Fatal(err)
	}
	time.Sleep(350 * time.Millisecond)
	conn.CloseNow()
	// Wait for the world to prune and flush the final checkpoint.
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		var saved int64
		if err := store.db.QueryRowContext(ctx, `SELECT revision FROM characters WHERE realm_id=$1 AND character_id=$2`, testRealm, characterID).Scan(&saved); err == nil && saved > 0 {
			break
		}
		time.Sleep(30 * time.Millisecond)
	}
	server.Close()
	stopWorld()
	<-endpoint.done
	<-endpoint.workerDone
	store.Close()

	// Restart the world against the same database and load the character through
	// a fresh ticket, mirroring a new server process.
	reopened, err := openPostgresForMapSlot(ctx, url, testRealm, mapID, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer reopened.Close()
	restartCtx, stopRestart := context.WithCancel(context.Background())
	defer stopRestart()
	restarted, err := newWorldEndpointWithHub(restartCtx, config, reopened, nil, testRealm, 0)
	if err != nil {
		t.Fatal(err)
	}
	restartServer := httptest.NewServer(http.HandlerFunc(restarted.serve))
	defer func() {
		restartServer.Close()
		stopRestart()
		<-restarted.done
		<-restarted.workerDone
	}()
	newTicket := randomToken()
	if err := reopened.createWorldTicket(ctx, tokenDigest(newTicket), account.ID, testRealm, mapID, characterID, 0, time.Now().Add(time.Minute)); err != nil {
		t.Fatal(err)
	}
	resumedConn, _, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(restartServer.URL, "http"), nil)
	if err != nil {
		t.Fatal(err)
	}
	defer resumedConn.CloseNow()
	if err := writeMessage(ctx, resumedConn, hello{
		Type: "hello", Protocol: protocolVersion, ContentVersion: config.ContentVersion, Ticket: newTicket,
	}); err != nil {
		t.Fatal(err)
	}
	var resumed welcome
	if err := readMessage(ctx, resumedConn, &resumed); err != nil {
		t.Fatal(err)
	}
	if resumed.SelfID != characterID || resumed.CharacterName != "重启行者" || resumed.Generation != 1 {
		t.Fatalf("restarted account character mismatch: %+v", resumed)
	}
	if resumed.Baseline.Combat == nil || len(resumed.Baseline.Combat.Players) != 1 || resumed.Baseline.Combat.Players[0].Growth == nil {
		t.Fatalf("restarted character lost growth: %+v", resumed.Baseline.Combat)
	}
	growth := resumed.Baseline.Combat.Players[0].Growth
	if growth.Level != 2 || growth.Attack != 88 || growth.Equipped != "drop.1" || len(growth.Bag) != 2 {
		t.Fatalf("restarted character did not restore progression: %+v", growth)
	}
	characters, err := reopened.listCharacters(ctx, account.ID, testRealm)
	if err != nil || len(characters) != 1 || characters[0].Level != 2 {
		t.Fatalf("character list did not reflect restored level: %+v err=%v", characters, err)
	}
	if resumed.Baseline.Players[0].X <= 6.4 {
		t.Fatalf("restarted character did not restore the committed position: %+v", resumed.Baseline.Players)
	}
	// Session lookup still resolves after restart.
	loaded, err := reopened.sessionAccount(ctx, tokenDigest(sessionToken))
	if err != nil || loaded.ID != account.ID {
		t.Fatalf("account session lost across restart: %+v %v", loaded, err)
	}
	var count int
	if err := reopened.db.QueryRowContext(ctx, `SELECT count(*) FROM world_tickets WHERE character_id = $1`, characterID).Scan(&count); err != nil || count < 1 {
		t.Fatalf("world tickets missing: %d %v", count, err)
	}
	_, _ = reopened.db.ExecContext(ctx, "DELETE FROM accounts WHERE username = $1", username)
}
