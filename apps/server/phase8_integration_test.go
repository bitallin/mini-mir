//go:build integration

package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func phase8Password(t *testing.T, password string) ([]byte, []byte) {
	t.Helper()
	salt := make([]byte, passwordSaltLength)
	if _, err := rand.Read(salt); err != nil {
		t.Fatal(err)
	}
	hash, err := passwordDigest(password, salt, 1000)
	if err != nil {
		t.Fatal(err)
	}
	return hash, salt
}

func phase8OpenStore(t *testing.T, realmID, mapID string) *postgresStore {
	t.Helper()
	url := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if url == "" {
		t.Fatal("MINI_LEGEND_TEST_DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	store, err := openPostgresForMapSlot(ctx, url, realmID, mapID, 0)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(store.Close)
	return store
}

func phase8Cleanup(t *testing.T, store *postgresStore, realms, usernames []string) {
	t.Helper()
	t.Cleanup(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		db := store.db
		for _, realmID := range realms {
			_, _ = db.ExecContext(ctx, `DELETE FROM world_ownership WHERE realm_id = $1`, realmID)
			_, _ = db.ExecContext(ctx, `DELETE FROM ops_audit WHERE realm_id = $1`, realmID)
			_, _ = db.ExecContext(ctx, `DELETE FROM ops_requests WHERE realm_id = $1`, realmID)
			_, _ = db.ExecContext(ctx, `DELETE FROM realm_events WHERE realm_id = $1`, realmID)
			_, _ = db.ExecContext(ctx, `DELETE FROM announcements WHERE realm_id = $1`, realmID)
			_, _ = db.ExecContext(ctx, `DELETE FROM ops_realm_grants WHERE realm_id = $1`, realmID)
			_, _ = db.ExecContext(ctx, `DELETE FROM world_tickets WHERE realm_id = $1`, realmID)
			_, _ = db.ExecContext(ctx, `DELETE FROM characters WHERE realm_id = $1`, realmID)
			_, _ = db.ExecContext(ctx, `DELETE FROM settlement_audit WHERE realm_id = $1`, realmID)
		}
		for _, username := range usernames {
			_, _ = db.ExecContext(ctx, `DELETE FROM ops_sessions WHERE operator_id IN
				(SELECT operator_id FROM ops_accounts WHERE username_key = lower($1))`, username)
			_, _ = db.ExecContext(ctx, `DELETE FROM ops_requests WHERE operator_id IN
				(SELECT operator_id FROM ops_accounts WHERE username_key = lower($1))`, username)
			_, _ = db.ExecContext(ctx, `DELETE FROM ops_accounts WHERE username_key = lower($1)`, username)
			_, _ = db.ExecContext(ctx, `DELETE FROM account_sessions WHERE account_id IN
				(SELECT account_id FROM accounts WHERE lower(username) = lower($1))`, username)
			_, _ = db.ExecContext(ctx, `DELETE FROM accounts WHERE lower(username) = lower($1)`, username)
		}
		for _, realmID := range realms {
			_, _ = db.ExecContext(ctx, `DELETE FROM realms WHERE realm_id = $1`, realmID)
		}
	})
}

func phase8CreateSession(t *testing.T, store *postgresStore, username string) (accountRecord, string) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	hash, salt := phase8Password(t, "nightfall-pass")
	account, err := store.createAccount(ctx, username, hash, salt, 1000)
	if err != nil {
		t.Fatal(err)
	}
	token := randomToken()
	if err := store.createAccountSession(ctx, account.ID, tokenDigest(token), time.Now().Add(time.Hour)); err != nil {
		t.Fatal(err)
	}
	return account, token
}

func phase8CreateOperator(t *testing.T, store *postgresStore, username, role string, realms ...string) opsOperator {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	hash, salt := phase8Password(t, "nightfall-op")
	op, err := store.createOpsOperator(ctx, username, hash, salt, 1000, role, realms)
	if err != nil {
		t.Fatal(err)
	}
	return op
}

func TestPostgresRealmDirectoryIsolationAndMaintenance(t *testing.T) {
	suffix := randomSuffix(t)
	realmA := "realm.p8a." + suffix
	realmB := "realm.p8b." + suffix
	mapA := "map.p8a_" + suffix
	mapB := "map.p8b_" + suffix
	username := "p8u_" + suffix
	operatorName := "p8o_" + suffix
	storeA := phase8OpenStore(t, realmA, mapA)
	storeB := phase8OpenStore(t, realmB, mapB)
	phase8Cleanup(t, storeA, []string{realmA, realmB}, []string{username, operatorName})

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	version := strings.Repeat("a", 64)
	for _, realm := range []struct {
		store *postgresStore
		id    string
		name  string
		api   string
		mapID string
	}{
		{storeA, realmA, "晨曦之门", "http://127.0.0.1:18101", mapA},
		{storeB, realmB, "暮色港湾", "http://127.0.0.1:18102", mapB},
	} {
		if err := realm.store.registerRealm(ctx, realmRegistration{
			RealmID: realm.id, DisplayName: realm.name, Status: realmStatusOpen, ApplyStatus: true,
			APIBase: realm.api, MapID: realm.mapID, ContentVersion: version,
			MapInstances: 2, MaxPlayersPerMap: maxWorldSessions,
		}); err != nil {
			t.Fatal(err)
		}
	}

	layoutA := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layoutA.MapID = mapA
	layoutB := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layoutB.MapID = mapB
	hubA := newRealmHub(nil)
	hubA.addEndpoint(&worldEndpoint{slot: 0, mapID: mapA})
	hubB := newRealmHub(nil)
	hubB.addEndpoint(&worldEndpoint{slot: 0, mapID: mapB})
	apiA := &accountAPI{
		realmID: realmA, realmName: "晨曦之门", mapID: mapA, apiBase: "http://127.0.0.1:18101",
		mapInstances: 2, layout: layoutA, layouts: map[string]mapLayout{mapA: layoutA, mapB: layoutB},
		hub: hubA, store: storeA, contentVersion: version,
	}
	apiB := &accountAPI{
		realmID: realmB, realmName: "暮色港湾", mapID: mapB, apiBase: "http://127.0.0.1:18102",
		mapInstances: 2, layout: layoutB, layouts: map[string]mapLayout{mapA: layoutA, mapB: layoutB},
		hub: hubB, store: storeB, contentVersion: version,
	}
	muxA := http.NewServeMux()
	registerAccountAPI(muxA, apiA)
	serverA := httptest.NewServer(muxA)
	t.Cleanup(serverA.Close)
	muxB := http.NewServeMux()
	registerAccountAPI(muxB, apiB)
	serverB := httptest.NewServer(muxB)
	t.Cleanup(serverB.Close)
	client := serverA.Client()

	_, _ = phase8CreateSession(t, storeA, username)
	// Login via the API to exercise real credentials against the global account.
	login := callAPI(t, client, http.MethodPost, serverA.URL+"/api/v1/auth/login", "", map[string]string{
		"username": username, "password": "nightfall-pass",
	})
	if login.Status != http.StatusOK {
		t.Fatalf("account login failed: %d %s", login.Status, login.Raw)
	}
	token := login.Body["session"].(map[string]any)["token"].(string)

	// Realm directory is shared across realms; each realm reports the other
	// realm's heartbeat/presence while overriding its own from the live hub.
	if err := storeA.heartbeatRealm(ctx, realmA, 5); err != nil {
		t.Fatal(err)
	}
	if err := storeB.heartbeatRealm(ctx, realmB, 7); err != nil {
		t.Fatal(err)
	}
	catalog := callAPI(t, client, http.MethodGet, serverA.URL+"/api/v1/realms", "", nil)
	if catalog.Status != http.StatusOK {
		t.Fatalf("realm catalog failed: %d %s", catalog.Status, catalog.Raw)
	}
	rawRealms, _ := catalog.Body["realms"].([]any)
	ownEntries := make([]map[string]any, 0, 2)
	byID := map[string]map[string]any{}
	for _, entry := range rawRealms {
		value := entry.(map[string]any)
		id, _ := value["id"].(string)
		byID[id] = value
		if id == realmA || id == realmB {
			ownEntries = append(ownEntries, value)
		}
	}
	if len(ownEntries) != 2 || ownEntries[0]["id"] != realmA || ownEntries[1]["id"] != realmB {
		t.Fatalf("catalog missing own realms in sorted order: %s", catalog.Raw)
	}
	if _, ok := byID[realmA]; !ok {
		t.Fatalf("catalog missing realm A: %s", catalog.Raw)
	}
	if byID[realmA]["display_name"] != "晨曦之门" || byID[realmA]["api_base"] != "http://127.0.0.1:18101" ||
		byID[realmA]["players_online"].(float64) != 0 || byID[realmA]["capacity_sessions"].(float64) != 48 ||
		byID[realmA]["map_instances"].(float64) != 2 ||
		byID[realmA]["max_characters_per_account"].(float64) != maxCharactersPerAccount {
		t.Fatalf("realm A catalog entry mismatch: %+v", byID[realmA])
	}
	if byID[realmB]["display_name"] != "暮色港湾" || byID[realmB]["api_base"] != "http://127.0.0.1:18102" ||
		byID[realmB]["players_online"].(float64) != 7 || byID[realmB]["status"] != realmStatusOpen {
		t.Fatalf("realm B catalog entry mismatch: %+v", byID[realmB])
	}
	// Heartbeat timeout marks another realm offline, without overriding an
	// operator's explicit maintenance state.
	if _, err := storeA.db.ExecContext(ctx, `UPDATE realms SET heartbeat_at = now() - interval '4 seconds'
		WHERE realm_id = $1`, realmB); err != nil {
		t.Fatal(err)
	}
	catalog = callAPI(t, client, http.MethodGet, serverA.URL+"/api/v1/realms", "", nil)
	byID = map[string]map[string]any{}
	for _, entry := range catalog.Body["realms"].([]any) {
		value := entry.(map[string]any)
		byID[value["id"].(string)] = value
	}
	if byID[realmB]["status"] != realmStatusOffline {
		t.Fatalf("stale realm B heartbeat was not derived offline: %+v", byID[realmB])
	}
	if _, err := storeB.db.ExecContext(ctx, `UPDATE realms SET status = 'maintenance' WHERE realm_id = $1`, realmB); err != nil {
		t.Fatal(err)
	}
	catalog = callAPI(t, client, http.MethodGet, serverA.URL+"/api/v1/realms", "", nil)
	for _, entry := range catalog.Body["realms"].([]any) {
		value := entry.(map[string]any)
		if value["id"] == realmB && value["status"] != realmStatusMaintenance {
			t.Fatalf("maintenance realm with stale heartbeat was misreported: %+v", value)
		}
	}
	if err := storeB.registerRealm(ctx, realmRegistration{
		RealmID: realmB, DisplayName: "暮色港湾", Status: realmStatusOpen, ApplyStatus: true,
		APIBase: "http://127.0.0.1:18102", MapID: mapB, ContentVersion: version,
		MapInstances: 2, MaxPlayersPerMap: maxWorldSessions,
	}); err != nil {
		t.Fatal(err)
	}

	// Characters are realm-scoped even though accounts and sessions are global.
	createA := callAPI(t, client, http.MethodPost, serverA.URL+"/api/v1/characters", token,
		map[string]string{"name": "晨卫" + suffix[:4]})
	if createA.Status != http.StatusCreated {
		t.Fatalf("create character on realm A failed: %d %s", createA.Status, createA.Raw)
	}
	charA := createA.Body["character"].(map[string]any)["id"].(string)
	charNameA := createA.Body["character"].(map[string]any)["name"].(string)
	listA := callAPI(t, client, http.MethodGet, serverA.URL+"/api/v1/characters", token, nil)
	listB := callAPI(t, client, http.MethodGet, serverB.URL+"/api/v1/characters", token, nil)
	if listA.Status != http.StatusOK || len(listA.Body["characters"].([]any)) != 1 {
		t.Fatalf("realm A character list mismatch: %d %s", listA.Status, listA.Raw)
	}
	if listB.Status != http.StatusOK || listB.Body["realm_id"] != realmB || len(listB.Body["characters"].([]any)) != 0 {
		t.Fatalf("realm B leaked realm A characters: %d %s", listB.Status, listB.Raw)
	}
	createB := callAPI(t, client, http.MethodPost, serverB.URL+"/api/v1/characters", token,
		map[string]string{"name": charNameA})
	if createB.Status != http.StatusCreated {
		t.Fatalf("same character name on realm B was not independent: %d %s", createB.Status, createB.Raw)
	}
	for _, name := range []string{"甲" + suffix[:5], "乙" + suffix[:5], "丙" + suffix[:5]} {
		reply := callAPI(t, client, http.MethodPost, serverA.URL+"/api/v1/characters", token, map[string]string{"name": name})
		if reply.Status != http.StatusCreated {
			t.Fatalf("filling realm A slots failed: %d %s", reply.Status, reply.Raw)
		}
	}
	overLimit := callAPI(t, client, http.MethodPost, serverA.URL+"/api/v1/characters", token, map[string]string{"name": "丁" + suffix[:5]})
	if overLimit.Status != http.StatusConflict || errorCode(overLimit) != "character_limit" {
		t.Fatalf("realm A character limit not enforced: %d %s", overLimit.Status, overLimit.Raw)
	}
	otherRealm := callAPI(t, client, http.MethodPost, serverB.URL+"/api/v1/characters", token,
		map[string]string{"name": "湾" + suffix[:5]})
	if otherRealm.Status != http.StatusCreated {
		t.Fatalf("realm B slot was blocked by realm A limit: %d %s", otherRealm.Status, otherRealm.Raw)
	}

	// Cross-realm enters are rejected and tickets are bound to their realm.
	crossEnter := callAPI(t, client, http.MethodPost, serverB.URL+"/api/v1/characters/"+charA+"/enter", token, nil)
	if crossEnter.Status != http.StatusNotFound || errorCode(crossEnter) != "character_not_found" {
		t.Fatalf("cross-realm enter was not rejected: %d %s", crossEnter.Status, crossEnter.Raw)
	}
	enterA := callAPI(t, client, http.MethodPost, serverA.URL+"/api/v1/characters/"+charA+"/enter", token, nil)
	if enterA.Status != http.StatusOK || enterA.Body["realm_id"] != realmA || enterA.Body["map_id"] != mapA {
		t.Fatalf("valid realm A enter failed: %d %s", enterA.Status, enterA.Raw)
	}
	ticket := enterA.Body["ticket"].(string)
	if info, err := storeA.worldTicket(ctx, tokenDigest(ticket), realmA, mapA, 0); err != nil || info.CharacterID != charA {
		t.Fatalf("ticket not valid on issuing realm: %+v err=%v", info, err)
	}
	if _, err := storeB.worldTicket(ctx, tokenDigest(ticket), realmB, mapA, 0); !errors.Is(err, errTicketInvalid) {
		t.Fatalf("ticket accepted under another realm id: %v", err)
	}
	if _, err := storeB.worldTicket(ctx, tokenDigest(ticket), realmB, mapB, 0); !errors.Is(err, errTicketInvalid) {
		t.Fatalf("ticket accepted on another realm map: %v", err)
	}

	if _, err := storeA.db.ExecContext(ctx, `UPDATE realms SET status = 'maintenance' WHERE realm_id = $1`, realmA); err != nil {
		t.Fatal(err)
	}
	closed := callAPI(t, client, http.MethodPost, serverA.URL+"/api/v1/characters/"+charA+"/enter", token, nil)
	if closed.Status != http.StatusServiceUnavailable || errorCode(closed) != "realm_closed" {
		t.Fatalf("maintenance enter was not rejected: %d %s", closed.Status, closed.Raw)
	}
	if _, err := storeA.db.ExecContext(ctx, `UPDATE realms SET status = 'open' WHERE realm_id = $1`, realmA); err != nil {
		t.Fatal(err)
	}
	reenter := callAPI(t, client, http.MethodPost, serverA.URL+"/api/v1/characters/"+charA+"/enter", token, nil)
	if reenter.Status != http.StatusOK {
		t.Fatalf("enter after maintenance failed: %d %s", reenter.Status, reenter.Raw)
	}

	// Public announcements are scoped by realm and list only unexpired active rows.
	operator := phase8CreateOperator(t, storeA, operatorName, opsRoleOperator, realmA)
	if _, _, err := storeA.publishAnnouncement(ctx, operator, realmA, "realm-ann-"+suffix, strings.Repeat("a", 64),
		"今晚维护古道", "urgent", 3600); err != nil {
		t.Fatal(err)
	}
	annA := callAPI(t, client, http.MethodGet, serverA.URL+"/api/v1/realms/"+realmA+"/announcements", "", nil)
	if annA.Status != http.StatusOK || len(annA.Body["announcements"].([]any)) != 1 ||
		annA.Body["announcements"].([]any)[0].(map[string]any)["text"] != "今晚维护古道" {
		t.Fatalf("realm A announcements mismatch: %d %s", annA.Status, annA.Raw)
	}
	annB := callAPI(t, client, http.MethodGet, serverA.URL+"/api/v1/realms/"+realmB+"/announcements", "", nil)
	if annB.Status != http.StatusOK || len(annB.Body["announcements"].([]any)) != 0 {
		t.Fatalf("realm B saw realm A announcements: %d %s", annB.Status, annB.Raw)
	}
	missing := callAPI(t, client, http.MethodGet, serverA.URL+"/api/v1/realms/realm.missing/announcements", "", nil)
	if missing.Status != http.StatusNotFound || errorCode(missing) != "realm_not_found" {
		t.Fatalf("unknown realm announcements not 404: %d %s", missing.Status, missing.Raw)
	}
}

func TestPostgresOpsPermissionsIdempotencyAuditAndRollback(t *testing.T) {
	suffix := randomSuffix(t)
	realmA := "realm.op." + suffix
	realmB := "realm.opb." + suffix
	mapID := "map.op_" + suffix
	viewerName := "p8v_" + suffix
	operatorName := "p8op_" + suffix
	adminName := "p8a_" + suffix
	viewerBName := "p8vb_" + suffix
	store := phase8OpenStore(t, realmA, mapID)
	phase8Cleanup(t, store, []string{realmA, realmB},
		[]string{viewerName, operatorName, adminName, viewerBName})

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	version := strings.Repeat("b", 64)
	for _, realm := range []struct {
		id  string
		api string
	}{
		{realmA, "http://127.0.0.1:18201"},
		{realmB, "http://127.0.0.1:18202"},
	} {
		if err := store.registerRealm(ctx, realmRegistration{
			RealmID: realm.id, DisplayName: "试炼场 " + realm.id[len(realm.id)-4:], Status: realmStatusOpen,
			ApplyStatus: true, APIBase: realm.api, MapID: mapID, ContentVersion: version,
			MapInstances: 1, MaxPlayersPerMap: maxWorldSessions,
		}); err != nil {
			t.Fatal(err)
		}
	}
	viewer := phase8CreateOperator(t, store, viewerName, opsRoleViewer, realmA)
	_ = phase8CreateOperator(t, store, operatorName, opsRoleOperator, realmA)
	_ = phase8CreateOperator(t, store, adminName, opsRoleAdmin)
	viewerB := phase8CreateOperator(t, store, viewerBName, opsRoleViewer, realmB)
	_ = viewer
	_ = viewerB

	mux := http.NewServeMux()
	registerOpsAPI(mux, &opsAPI{store: store, events: testEventRules()})
	server := httptest.NewServer(mux)
	t.Cleanup(server.Close)
	client := server.Client()

	login := func(username, password string) apiReply {
		return callAPI(t, client, http.MethodPost, server.URL+"/api/v1/ops/auth/login", "", map[string]string{
			"username": username, "password": password,
		})
	}
	if reply := login(viewerName, "wrong-password"); reply.Status != http.StatusUnauthorized || errorCode(reply) != "invalid_credentials" {
		t.Fatalf("wrong operator password accepted: %d %s", reply.Status, reply.Raw)
	}
	if reply := login("p8_missing", "nightfall-op"); reply.Status != http.StatusUnauthorized || errorCode(reply) != "invalid_credentials" {
		t.Fatalf("unknown operator accepted: %d %s", reply.Status, reply.Raw)
	}
	if reply := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms", "", nil); reply.Status != http.StatusUnauthorized {
		t.Fatalf("anonymous ops request accepted: %d %s", reply.Status, reply.Raw)
	}
	if reply := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms", strings.Repeat("0", 64), nil); reply.Status != http.StatusUnauthorized {
		t.Fatalf("bogus ops token accepted: %d %s", reply.Status, reply.Raw)
	}
	playerToken := randomToken()
	store.createAccountSession(ctx, viewer.ID, tokenDigest(playerToken), time.Now().Add(time.Hour))
	if reply := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms", playerToken, nil); reply.Status != http.StatusUnauthorized {
		t.Fatalf("player session accepted as ops token: %d %s", reply.Status, reply.Raw)
	}

	loginToken := func(username string) string {
		reply := login(username, "nightfall-op")
		if reply.Status != http.StatusOK {
			t.Fatalf("operator %s login failed: %d %s", username, reply.Status, reply.Raw)
		}
		session := reply.Body["session"].(map[string]any)
		return session["token"].(string)
	}
	viewerToken := loginToken(viewerName)
	operatorToken := loginToken(operatorName)
	adminToken := loginToken(adminName)
	viewerBToken := loginToken(viewerBName)

	// Directory visibility follows grants; admins see every realm.
	viewerRealms := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms", viewerToken, nil)
	if viewerRealms.Status != http.StatusOK || len(viewerRealms.Body["realms"].([]any)) != 1 ||
		viewerRealms.Body["realms"].([]any)[0].(map[string]any)["id"] != realmA {
		t.Fatalf("viewer realm directory mismatch: %d %s", viewerRealms.Status, viewerRealms.Raw)
	}
	adminRealms := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms", adminToken, nil)
	seen := map[string]bool{}
	for _, entry := range adminRealms.Body["realms"].([]any) {
		seen[entry.(map[string]any)["id"].(string)] = true
	}
	if adminRealms.Status != http.StatusOK || !seen[realmA] || !seen[realmB] {
		t.Fatalf("admin realm directory missing realms: %d %s", adminRealms.Status, adminRealms.Raw)
	}
	if reply := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms/realm.missing/state", adminToken, nil); reply.Status != http.StatusNotFound || errorCode(reply) != "realm_not_found" {
		t.Fatalf("missing realm state not 404: %d %s", reply.Status, reply.Raw)
	}
	if reply := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms/"+realmB+"/state", viewerToken, nil); reply.Status != http.StatusForbidden || errorCode(reply) != "forbidden_realm" {
		t.Fatalf("viewer accessed ungranted realm: %d %s", reply.Status, reply.Raw)
	}

	announcementURL := server.URL + "/api/v1/ops/realms/" + realmA + "/announcements"
	publishBody := func(requestID, text, kind string, duration int) map[string]any {
		return map[string]any{
			"request_id": requestID, "text": text, "kind": kind, "duration_s": duration,
		}
	}
	if reply := callAPI(t, client, http.MethodPost, announcementURL, viewerToken,
		publishBody("view-deny-"+suffix, "只读账号", "normal", 3600)); reply.Status != http.StatusForbidden || errorCode(reply) != "forbidden" {
		t.Fatalf("viewer publish not forbidden: %d %s", reply.Status, reply.Raw)
	}
	if reply := callAPI(t, client, http.MethodPost,
		server.URL+"/api/v1/ops/realms/"+realmB+"/announcements", operatorToken,
		publishBody("realm-deny-"+suffix, "越权区服", "normal", 3600)); reply.Status != http.StatusForbidden || errorCode(reply) != "forbidden_realm" {
		t.Fatalf("operator published outside grant: %d %s", reply.Status, reply.Raw)
	}
	if reply := callAPI(t, client, http.MethodPost, server.URL+"/api/v1/ops/realms/"+realmA+"/status", operatorToken,
		map[string]any{"request_id": "stat-deny-" + suffix, "status": "maintenance"}); reply.Status != http.StatusForbidden || errorCode(reply) != "forbidden" {
		t.Fatalf("operator changed realm status: %d %s", reply.Status, reply.Raw)
	}

	// Admin-only realm status change with idempotent replay and previous status.
	statusURL := server.URL + "/api/v1/ops/realms/" + realmB + "/status"
	statusReq := map[string]any{"request_id": "stat-b-" + suffix, "status": "maintenance"}
	statusReply := callAPI(t, client, http.MethodPost, statusURL, adminToken, statusReq)
	if statusReply.Status != http.StatusOK || statusReply.Body["replayed"] != false ||
		statusReply.Body["previous_status"] != realmStatusOpen ||
		statusReply.Body["realm"].(map[string]any)["status"] != realmStatusMaintenance {
		t.Fatalf("admin realm status change failed: %d %s", statusReply.Status, statusReply.Raw)
	}
	replayedStatus := callAPI(t, client, http.MethodPost, statusURL, adminToken, statusReq)
	if replayedStatus.Status != http.StatusOK || replayedStatus.Body["replayed"] != true ||
		replayedStatus.Body["previous_status"] != realmStatusOpen {
		t.Fatalf("realm status replay mismatch: %d %s", replayedStatus.Status, replayedStatus.Raw)
	}
	if stored, err := store.realmStatus(ctx, realmB); err != nil || stored != realmStatusMaintenance {
		t.Fatalf("stored realm B status = %q err=%v", stored, err)
	}
	restoreReply := callAPI(t, client, http.MethodPost, statusURL, adminToken,
		map[string]any{"request_id": "stat-b2-" + suffix, "status": "open"})
	if restoreReply.Status != http.StatusOK || restoreReply.Body["previous_status"] != realmStatusMaintenance {
		t.Fatalf("realm status restore failed: %d %s", restoreReply.Status, restoreReply.Raw)
	}
	if reply := callAPI(t, client, http.MethodPost, statusURL, adminToken,
		map[string]any{"request_id": "stat-bad-" + suffix, "status": "closed"}); reply.Status != http.StatusBadRequest || errorCode(reply) != "invalid_status" {
		t.Fatalf("invalid realm status accepted: %d %s", reply.Status, reply.Raw)
	}

	// Announcement validation failures leave no request or audit rows.
	invalidBodies := []struct {
		body map[string]any
		code string
	}{
		{map[string]any{"request_id": "short", "text": "x", "kind": "normal"}, "invalid_request_id"},
		{map[string]any{"request_id": "ann-bad1-" + suffix, "text": "  ", "kind": "normal"}, "invalid_text"},
		{map[string]any{"request_id": "ann-bad2-" + suffix, "text": "第一行\n第二行", "kind": "normal"}, "invalid_text"},
		{map[string]any{"request_id": "ann-bad3-" + suffix, "text": strings.Repeat("潮", 61), "kind": "normal"}, "invalid_text"},
		{map[string]any{"request_id": "ann-bad4-" + suffix, "text": "公告", "kind": "system"}, "invalid_kind"},
		{map[string]any{"request_id": "ann-bad5-" + suffix, "text": "公告", "kind": "normal", "duration_s": 29}, "invalid_duration"},
		{map[string]any{"request_id": "ann-bad6-" + suffix, "text": "公告", "kind": "normal", "duration_s": 86401}, "invalid_duration"},
	}
	for _, testCase := range invalidBodies {
		reply := callAPI(t, client, http.MethodPost, announcementURL, operatorToken, testCase.body)
		if reply.Status != http.StatusBadRequest || errorCode(reply) != testCase.code {
			t.Fatalf("invalid announcement %+v: %d %s", testCase.body, reply.Status, reply.Raw)
		}
	}
	if count := phase8CountRows(t, store, `SELECT count(*) FROM ops_requests WHERE realm_id = $1`, realmA); count != 0 {
		t.Fatalf("failed validation left %d request rows", count)
	}

	firstReq := publishBody("ann-one-"+suffix, "古道将于 22:00 维护", "urgent", 3600)
	first := callAPI(t, client, http.MethodPost, announcementURL, operatorToken, firstReq)
	if first.Status != http.StatusCreated || first.Body["replayed"] != false {
		t.Fatalf("first announcement publish failed: %d %s", first.Status, first.Raw)
	}
	firstID := first.Body["announcement"].(map[string]any)["id"].(string)
	firstReplay := callAPI(t, client, http.MethodPost, announcementURL, operatorToken, firstReq)
	if firstReplay.Status != http.StatusOK || firstReplay.Body["replayed"] != true ||
		firstReplay.Body["announcement"].(map[string]any)["id"] != firstID {
		t.Fatalf("announcement replay mismatch: %d %s", firstReplay.Status, firstReplay.Raw)
	}
	reused := callAPI(t, client, http.MethodPost, announcementURL, operatorToken,
		publishBody("ann-one-"+suffix, "篡改内容", "urgent", 3600))
	if reused.Status != http.StatusConflict || errorCode(reused) != "request_reused" {
		t.Fatalf("request id reuse with changed payload not rejected: %d %s", reused.Status, reused.Raw)
	}
	if count := phase8CountRows(t, store, `SELECT count(*) FROM announcements WHERE realm_id = $1`, realmA); count != 1 {
		t.Fatalf("replayed publish created %d announcements", count)
	}
	if count := phase8CountRows(t, store, `SELECT count(*) FROM ops_audit WHERE realm_id = $1 AND action = 'announcement.publish'`, realmA); count != 1 {
		t.Fatalf("replayed publish created %d audit rows", count)
	}

	second := callAPI(t, client, http.MethodPost, announcementURL, operatorToken,
		publishBody("ann-two-"+suffix, "灰烬潮汐即将到来", "normal", 600))
	third := callAPI(t, client, http.MethodPost, announcementURL, operatorToken,
		publishBody("ann-three-"+suffix, "活动期间击杀怪物经验提升", "normal", 600))
	if second.Status != http.StatusCreated || third.Status != http.StatusCreated {
		t.Fatalf("filling announcements failed: %d %s / %d %s", second.Status, second.Raw, third.Status, third.Raw)
	}
	secondID := second.Body["announcement"].(map[string]any)["id"].(string)
	limitReq := publishBody("ann-four-"+suffix, "超出上限的公告", "normal", 600)
	limited := callAPI(t, client, http.MethodPost, announcementURL, operatorToken, limitReq)
	if limited.Status != http.StatusConflict || errorCode(limited) != "announcement_limit" {
		t.Fatalf("active announcement limit not enforced: %d %s", limited.Status, limited.Raw)
	}
	if count := phase8CountRows(t, store, `SELECT count(*) FROM ops_requests WHERE realm_id = $1 AND request_id = $2`,
		realmA, "ann-four-"+suffix); count != 0 {
		t.Fatal("failed announcement limit request left an idempotency row")
	}
	if count := phase8CountRows(t, store, `SELECT count(*) FROM ops_audit WHERE realm_id = $1`, realmA); count != 3 {
		t.Fatalf("audit rows after three publishes = %d", count)
	}

	revokeURL := announcementURL + "/" + secondID + "/revoke"
	revokeReq := map[string]any{"request_id": "rev-" + suffix}
	revoked := callAPI(t, client, http.MethodPost, revokeURL, operatorToken, revokeReq)
	if revoked.Status != http.StatusOK || revoked.Body["replayed"] != false {
		t.Fatalf("announcement revoke failed: %d %s", revoked.Status, revoked.Raw)
	}
	revokedReplay := callAPI(t, client, http.MethodPost, revokeURL, operatorToken, revokeReq)
	if revokedReplay.Status != http.StatusOK || revokedReplay.Body["replayed"] != true {
		t.Fatalf("announcement revoke replay mismatch: %d %s", revokedReplay.Status, revokedReplay.Raw)
	}
	if again := callAPI(t, client, http.MethodPost, revokeURL, operatorToken,
		map[string]any{"request_id": "rev2-" + suffix}); again.Status != http.StatusConflict || errorCode(again) != "announcement_revoked" {
		t.Fatalf("double revoke not rejected: %d %s", again.Status, again.Raw)
	}
	if missing := callAPI(t, client, http.MethodPost, announcementURL+"/00000000-0000-0000-0000-000000000000/revoke",
		operatorToken, map[string]any{"request_id": "rev3-" + suffix}); missing.Status != http.StatusNotFound || errorCode(missing) != "announcement_not_found" {
		t.Fatalf("missing announcement revoke mismatch: %d %s", missing.Status, missing.Raw)
	}
	// The failed over-limit request id can be retried once capacity is freed.
	fourth := callAPI(t, client, http.MethodPost, announcementURL, operatorToken, limitReq)
	if fourth.Status != http.StatusCreated {
		t.Fatalf("publish retry after revoke failed: %d %s", fourth.Status, fourth.Raw)
	}

	eventURL := server.URL + "/api/v1/ops/realms/" + realmA + "/events/event.ash_tide"
	if unknown := callAPI(t, client, http.MethodPost, server.URL+"/api/v1/ops/realms/"+realmA+"/events/event.missing/start",
		operatorToken, map[string]any{"request_id": "evt-unknown-" + suffix}); unknown.Status != http.StatusNotFound || errorCode(unknown) != "unknown_event" {
		t.Fatalf("unknown event start not 404: %d %s", unknown.Status, unknown.Raw)
	}
	if badDur := callAPI(t, client, http.MethodPost, eventURL+"/start", operatorToken,
		map[string]any{"request_id": "evt-bad-" + suffix, "duration_s": 10}); badDur.Status != http.StatusBadRequest || errorCode(badDur) != "invalid_duration" {
		t.Fatalf("invalid event duration accepted: %d %s", badDur.Status, badDur.Raw)
	}
	startReq := map[string]any{"request_id": "evt-start-" + suffix}
	started := callAPI(t, client, http.MethodPost, eventURL+"/start", operatorToken, startReq)
	if started.Status != http.StatusOK || started.Body["replayed"] != false ||
		started.Body["event"].(map[string]any)["status"] != "active" ||
		started.Body["event"].(map[string]any)["revision"].(float64) != 1 {
		t.Fatalf("event start failed: %d %s", started.Status, started.Raw)
	}
	startedReplay := callAPI(t, client, http.MethodPost, eventURL+"/start", operatorToken, startReq)
	if startedReplay.Status != http.StatusOK || startedReplay.Body["replayed"] != true ||
		startedReplay.Body["event"].(map[string]any)["revision"].(float64) != 1 {
		t.Fatalf("event start replay mismatch: %d %s", startedReplay.Status, startedReplay.Raw)
	}
	if active := callAPI(t, client, http.MethodPost, eventURL+"/start", operatorToken,
		map[string]any{"request_id": "evt-again-" + suffix}); active.Status != http.StatusConflict || errorCode(active) != "event_active" {
		t.Fatalf("starting active event again not rejected: %d %s", active.Status, active.Raw)
	}
	state := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms/"+realmA+"/state", viewerToken, nil)
	if state.Status != http.StatusOK {
		t.Fatalf("realm state failed: %d %s", state.Status, state.Raw)
	}
	if len(state.Body["announcements"].([]any)) != 3 || len(state.Body["events"].([]any)) != 1 ||
		state.Body["events"].([]any)[0].(map[string]any)["active"] != true ||
		len(state.Body["definitions"].([]any)) != 1 {
		t.Fatalf("realm state snapshot mismatch: %s", state.Raw)
	}

	feedA, err := store.loadRealmFeed(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if len(feedA.Announcements) != 3 || len(feedA.Events) != 1 || feedA.Events[0].ID != "event.ash_tide" ||
		feedA.Announcements[0].Text != "超出上限的公告" {
		t.Fatalf("realm A feed mismatch: %+v", feedA)
	}
	storeB2, err := openPostgresForMapSlot(ctx, os.Getenv("MINI_LEGEND_TEST_DATABASE_URL"), realmB, mapID, 0)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(storeB2.Close)
	feedB, err := storeB2.loadRealmFeed(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if len(feedB.Announcements) != 0 || len(feedB.Events) != 0 {
		t.Fatalf("realm B feed leaked realm A records: %+v", feedB)
	}

	stopReq := map[string]any{"request_id": "evt-stop-" + suffix}
	stopped := callAPI(t, client, http.MethodPost, eventURL+"/stop", operatorToken, stopReq)
	if stopped.Status != http.StatusOK || stopped.Body["replayed"] != false ||
		stopped.Body["event"].(map[string]any)["status"] != "stopped" ||
		stopped.Body["event"].(map[string]any)["revision"].(float64) != 2 {
		t.Fatalf("event stop failed: %d %s", stopped.Status, stopped.Raw)
	}
	stoppedReplay := callAPI(t, client, http.MethodPost, eventURL+"/stop", operatorToken, stopReq)
	if stoppedReplay.Status != http.StatusOK || stoppedReplay.Body["replayed"] != true {
		t.Fatalf("event stop replay mismatch: %d %s", stoppedReplay.Status, stoppedReplay.Raw)
	}
	if inactive := callAPI(t, client, http.MethodPost, eventURL+"/stop", operatorToken,
		map[string]any{"request_id": "evt-stop2-" + suffix}); inactive.Status != http.StatusConflict || errorCode(inactive) != "event_inactive" {
		t.Fatalf("stopping inactive event not rejected: %d %s", inactive.Status, inactive.Raw)
	}
	restarted := callAPI(t, client, http.MethodPost, eventURL+"/start", operatorToken,
		map[string]any{"request_id": "evt-restart-" + suffix, "duration_s": 120})
	if restarted.Status != http.StatusOK || restarted.Body["event"].(map[string]any)["revision"].(float64) != 3 {
		t.Fatalf("event restart revision mismatch: %d %s", restarted.Status, restarted.Raw)
	}

	// Audit history is newest-first, filterable by limit and scoped to grants.
	audit := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms/"+realmA+"/audit?limit=2", viewerToken, nil)
	if audit.Status != http.StatusOK || len(audit.Body["audit"].([]any)) != 2 {
		t.Fatalf("audit limit mismatch: %d %s", audit.Status, audit.Raw)
	}
	auditAll := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms/"+realmA+"/audit?limit=50", viewerToken, nil)
	entries := auditAll.Body["audit"].([]any)
	if auditAll.Status != http.StatusOK || len(entries) != 8 {
		t.Fatalf("audit entry count = %d want 8: %s", len(entries), auditAll.Raw)
	}
	if entries[0].(map[string]any)["action"] != "event.start" ||
		entries[0].(map[string]any)["request_id"] != "evt-restart-"+suffix {
		t.Fatalf("latest audit entry mismatch: %+v", entries[0])
	}
	for i := 1; i < len(entries); i++ {
		prev := entries[i-1].(map[string]any)["id"].(float64)
		next := entries[i].(map[string]any)["id"].(float64)
		if prev <= next {
			t.Fatalf("audit rows not newest-first: %f then %f", prev, next)
		}
	}
	if badLimit := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms/"+realmA+"/audit?limit=0", viewerToken, nil); badLimit.Status != http.StatusBadRequest || errorCode(badLimit) != "invalid_limit" {
		t.Fatalf("invalid audit limit accepted: %d %s", badLimit.Status, badLimit.Raw)
	}
	if reply := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms/"+realmB+"/state", viewerBToken, nil); reply.Status != http.StatusOK {
		t.Fatalf("viewer with realm B grant could not read state: %d %s", reply.Status, reply.Raw)
	}
	if forbiddenAudit := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms/"+realmB+"/audit", viewerToken, nil); forbiddenAudit.Status != http.StatusForbidden || errorCode(forbiddenAudit) != "forbidden_realm" {
		t.Fatalf("cross-realm audit read not rejected: %d %s", forbiddenAudit.Status, forbiddenAudit.Raw)
	}
	if _, err := store.db.ExecContext(ctx, `INSERT INTO settlement_audit
		(realm_id, settlement_id, map_id, instance_slot, kind, subject_id, item_id)
		VALUES ($1, $2, $3, 0, 'low_health_retreat', 'char-1', '')`,
		realmA, "settle-"+suffix, mapID); err != nil {
		t.Fatal(err)
	}
	settlements := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms/"+realmA+"/settlements?kind=low_health_retreat", viewerToken, nil)
	if settlements.Status != http.StatusOK || len(settlements.Body["settlements"].([]any)) != 1 ||
		settlements.Body["settlements"].([]any)[0].(map[string]any)["subject_id"] != "char-1" {
		t.Fatalf("settlement query mismatch: %d %s", settlements.Status, settlements.Raw)
	}
	if emptySettlements := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms/"+realmA+"/settlements?kind=other", viewerToken, nil); emptySettlements.Status != http.StatusOK || len(emptySettlements.Body["settlements"].([]any)) != 0 {
		t.Fatalf("settlement kind filter mismatch: %d %s", emptySettlements.Status, emptySettlements.Raw)
	}

	// Logout revokes the session token.
	if reply := callAPI(t, client, http.MethodPost, server.URL+"/api/v1/ops/auth/logout", viewerToken, nil); reply.Status != http.StatusNoContent {
		t.Fatalf("ops logout status = %d", reply.Status)
	}
	if afterLogout := callAPI(t, client, http.MethodGet, server.URL+"/api/v1/ops/realms", viewerToken, nil); afterLogout.Status != http.StatusUnauthorized {
		t.Fatalf("ops token remained valid after logout: %d", afterLogout.Status)
	}

	// Free one active announcement slot so the blocked publish below would
	// otherwise be allowed once the table lock is released.
	if reply := callAPI(t, client, http.MethodPost, announcementURL+"/"+firstID+"/revoke", operatorToken,
		map[string]any{"request_id": "rev-lock-" + suffix}); reply.Status != http.StatusOK {
		t.Fatalf("pre-lock revoke failed: %d %s", reply.Status, reply.Raw)
	}

	// A blocked transaction must roll back the mutation, idempotency key and
	// audit row together when the caller gives up; retrying then succeeds once.
	lockConn, err := store.db.Conn(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer lockConn.Close()
	if _, err := lockConn.ExecContext(ctx, "BEGIN"); err != nil {
		t.Fatal(err)
	}
	if _, err := lockConn.ExecContext(ctx, "LOCK TABLE announcements IN ACCESS EXCLUSIVE MODE"); err != nil {
		t.Fatal(err)
	}
	rollbackReqID := "ann-lock-" + suffix
	rollbackCtx, cancelRollback := context.WithCancel(ctx)
	rawBody, _ := json.Marshal(publishBody(rollbackReqID, "锁冲突后重试", "normal", 600))
	req, err := http.NewRequestWithContext(rollbackCtx, http.MethodPost, announcementURL, bytes.NewReader(rawBody))
	if err != nil {
		t.Fatal(err)
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+operatorToken)
	type outcome struct {
		status int
		raw    []byte
		err    error
	}
	done := make(chan outcome, 1)
	go func() {
		resp, err := server.Client().Do(req)
		if err != nil {
			done <- outcome{err: err}
			return
		}
		defer resp.Body.Close()
		body, _ := io.ReadAll(resp.Body)
		done <- outcome{status: resp.StatusCode, raw: body}
	}()
	waiting := false
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		var count int
		if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM pg_locks
			WHERE NOT granted AND relation = 'announcements'::regclass`).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count > 0 {
			waiting = true
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if !waiting {
		t.Fatal("blocked ops request never waited on announcements lock")
	}
	cancelRollback()
	result := <-done
	if result.err == nil && result.status < 500 {
		t.Fatalf("blocked request unexpectedly succeeded: %d %s", result.status, result.raw)
	}
	deadline = time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		var count int
		if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM pg_locks
			WHERE NOT granted AND relation = 'announcements'::regclass`).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count == 0 {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if _, err := lockConn.ExecContext(ctx, "ROLLBACK"); err != nil {
		t.Fatal(err)
	}
	if count := phase8CountRows(t, store, `SELECT count(*) FROM ops_requests WHERE realm_id = $1 AND request_id = $2`,
		realmA, rollbackReqID); count != 0 {
		t.Fatal("rolled-back ops request left an idempotency row")
	}
	if count := phase8CountRows(t, store, `SELECT count(*) FROM ops_audit WHERE realm_id = $1 AND request_id = $2`,
		realmA, rollbackReqID); count != 0 {
		t.Fatal("rolled-back ops request left an audit row")
	}
	if count := phase8CountRows(t, store, `SELECT count(*) FROM announcements WHERE realm_id = $1 AND text = $2`,
		realmA, "锁冲突后重试"); count != 0 {
		t.Fatal("rolled-back ops request left an announcement")
	}
	retry := callAPI(t, client, http.MethodPost, announcementURL, operatorToken,
		publishBody(rollbackReqID, "锁冲突后重试", "normal", 600))
	if retry.Status != http.StatusCreated || retry.Body["replayed"] != false {
		t.Fatalf("retry after rollback failed: %d %s", retry.Status, retry.Raw)
	}
	retryReplay := callAPI(t, client, http.MethodPost, announcementURL, operatorToken,
		publishBody(rollbackReqID, "锁冲突后重试", "normal", 600))
	if retryReplay.Status != http.StatusOK || retryReplay.Body["replayed"] != true {
		t.Fatalf("retry replay mismatch: %d %s", retryReplay.Status, retryReplay.Raw)
	}
	if count := phase8CountRows(t, store, `SELECT count(*) FROM announcements WHERE realm_id = $1 AND text = $2`,
		realmA, "锁冲突后重试"); count != 1 {
		t.Fatalf("retry created %d announcements", count)
	}
}

func phase8CountRows(t *testing.T, store *postgresStore, query string, args ...any) int {
	t.Helper()
	var count int
	if err := store.db.QueryRow(query, args...).Scan(&count); err != nil {
		t.Fatalf("count query failed: %v", err)
	}
	return count
}
