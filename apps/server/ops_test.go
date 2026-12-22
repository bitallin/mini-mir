package main

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestOpsRoleAndRequestValidation(t *testing.T) {
	if !validOpsRole(opsRoleViewer) || !validOpsRole(opsRoleOperator) || !validOpsRole(opsRoleAdmin) {
		t.Fatal("valid ops role rejected")
	}
	if validOpsRole("owner") || validOpsRole("") || opsRoleRank("owner") != 0 {
		t.Fatal("unknown ops role accepted")
	}
	if !(opsRoleRank(opsRoleViewer) < opsRoleRank(opsRoleOperator) &&
		opsRoleRank(opsRoleOperator) < opsRoleRank(opsRoleAdmin)) {
		t.Fatal("ops role hierarchy out of order")
	}
	scoped := opsOperator{ID: "op1", Role: opsRoleOperator, granted: map[string]bool{"realm.a": true}}
	if !scoped.allowsRealm("realm.a") || scoped.allowsRealm("realm.b") {
		t.Fatal("realm grant scoping failed")
	}
	empty := opsOperator{ID: "op2", Role: opsRoleViewer}
	if empty.allowsRealm("realm.a") {
		t.Fatal("viewer without grant accessed realm")
	}
	admin := opsOperator{ID: "op3", Role: opsRoleAdmin}
	if !admin.allowsRealm("realm.any") {
		t.Fatal("admin grant bypass failed")
	}
	for _, valid := range []string{"req-0001", "ops_release_2026", "abcdefgh", strings.Repeat("a", 64)} {
		if !validOpsRequestID(valid) {
			t.Fatalf("valid request id %q rejected", valid)
		}
	}
	for _, invalid := range []string{"", "short", "../escape", "has space", strings.Repeat("a", 65)} {
		if validOpsRequestID(invalid) {
			t.Fatalf("invalid request id %q accepted", invalid)
		}
	}
	hashA := opsPayloadHash("announcement.publish", "realm.a", "公告", "normal", "3600")
	hashB := opsPayloadHash("announcement.publish", "realm.a", "公告", "normal", "3600")
	hashC := opsPayloadHash("announcement.publish", "realm.a", "公告二", "normal", "3600")
	if len(hashA) != 64 || hashA != hashB || hashA == hashC {
		t.Fatalf("payload hash not deterministic or not sensitive: %q %q %q", hashA, hashB, hashC)
	}
	req := httptest.NewRequest(http.MethodGet, "/api/v1/ops/realms/realm.a/state", nil)
	req.Header.Set("Authorization", "Bearer "+strings.Repeat("b", 64))
	if token, ok := opsBearerToken(req); !ok || token != strings.Repeat("b", 64) {
		t.Fatalf("valid bearer token not parsed: %q %v", token, ok)
	}
	for _, header := range []string{"", "Basic abc", "Bearer short", "Bearer " + strings.Repeat("b", 64) + " extra"} {
		req.Header.Set("Authorization", header)
		if _, ok := opsBearerToken(req); ok {
			t.Fatalf("invalid Authorization %q accepted", header)
		}
	}
}

func TestAnnouncementTextKindAndEventInputs(t *testing.T) {
	text, ok := normalizeAnnouncementText("  紧急维护至 22:00  ")
	if !ok || text != "紧急维护至 22:00" {
		t.Fatalf("valid CJK announcement normalized wrongly: %q %v", text, ok)
	}
	if _, ok := normalizeAnnouncementText("   "); ok {
		t.Fatal("blank announcement accepted")
	}
	if _, ok := normalizeAnnouncementText("第一行\n第二行"); ok {
		t.Fatal("multi-line announcement accepted")
	}
	if _, ok := normalizeAnnouncementText("运维\x00通告"); ok {
		t.Fatal("control character announcement accepted")
	}
	if _, ok := normalizeAnnouncementText(strings.Repeat("潮", 61)); ok {
		t.Fatal("overlong rune announcement accepted")
	}
	if text, ok := normalizeAnnouncementText(strings.Repeat("潮", 60)); !ok || len([]rune(text)) != 60 {
		t.Fatal("60-rune announcement rejected")
	}
	for input, expected := range map[string]string{"": "normal", "normal": "normal", "urgent": "urgent"} {
		kind, ok := normalizeAnnouncementKind(input)
		if !ok || kind != expected {
			t.Fatalf("announcement kind %q normalized to %q %v", input, kind, ok)
		}
	}
	if _, ok := normalizeAnnouncementKind("system"); ok {
		t.Fatal("unknown announcement kind accepted")
	}
	for input, valid := range map[string]bool{
		"http://127.0.0.1:8080":     true,
		"https://realm.example.com": true,
		"http://[::1]:9000":         true,
		"":                          false,
		"ftp://realm.example.com":   false,
		"http://":                   false,
		"http://user@host":          false,
		"http://host/path":          false,
		"http://host/":              false,
		"http://host?query=1":       false,
		"http://host#fragment":      false,
		"http://" + strings.Repeat("a", 260) + ".com": false,
		"not a url": false,
	} {
		if got := validRealmAPIBase(input); got != valid {
			t.Fatalf("validRealmAPIBase(%q)=%v want %v", input, got, valid)
		}
	}
}

func TestOpsQueryLimitAndErrors(t *testing.T) {
	cases := []struct {
		query   string
		limit   int
		wantErr string
	}{
		{query: "", limit: defaultOpsQueryLimit},
		{query: "limit=1", limit: 1},
		{query: "limit=200", limit: 200},
		{query: "limit=0", wantErr: "invalid_limit"},
		{query: "limit=201", wantErr: "invalid_limit"},
		{query: "limit=abc", wantErr: "invalid_limit"},
	}
	for _, tc := range cases {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/ops/realms/realm.a/audit?"+tc.query, nil)
		limit, err := parseOpsLimit(req)
		if tc.wantErr != "" {
			var apiErr apiError
			if !errors.As(err, &apiErr) || apiErr.Code != tc.wantErr || apiErr.Status != http.StatusBadRequest {
				t.Fatalf("query %q: unexpected error %v", tc.query, err)
			}
			continue
		}
		if err != nil || limit != tc.limit {
			t.Fatalf("query %q: limit=%d err=%v", tc.query, limit, err)
		}
	}
	for err, expected := range map[error]int{
		errOpsUnauthorized: http.StatusUnauthorized,
		apiError{Status: http.StatusNotFound, Code: "realm_not_found", Message: "realm does not exist"}: http.StatusNotFound,
		errors.New("connection refused"): http.StatusServiceUnavailable,
	} {
		recorder := httptest.NewRecorder()
		writeOpsError(recorder, err)
		if recorder.Code != expected {
			t.Fatalf("error %v mapped to %d want %d", err, recorder.Code, expected)
		}
	}
}

func TestRealmCatalogDerivesOfflineAndCapacity(t *testing.T) {
	now := time.Now()
	base := realmRecord{
		ID: "realm.a", DisplayName: "晨曦之门", Status: realmStatusOpen,
		APIBase: "http://127.0.0.1:8080", MapID: "map.camp", ContentVersion: "v1",
		MapInstances: 2, MaxPlayersPerMap: 24, PlayersOnline: 5, HeartbeatAt: now.Add(-time.Second),
	}
	view := realmCatalogJSON(base, now)
	if view["status"] != realmStatusOpen || view["capacity_sessions"] != 48 ||
		view["max_players_per_map"] != 24 || view["map_instances"] != 2 ||
		view["api_base"] != "http://127.0.0.1:8080" || view["players_online"] != 5 ||
		view["max_characters_per_account"] != maxCharactersPerAccount {
		t.Fatalf("live realm catalog mismatch: %+v", view)
	}
	stale := base
	stale.HeartbeatAt = now.Add(-realmOfflineAfter - time.Millisecond)
	if got := realmCatalogJSON(stale, now)["status"]; got != realmStatusOffline {
		t.Fatalf("stale heartbeat status = %v want offline", got)
	}
	maintenance := stale
	maintenance.Status = realmStatusMaintenance
	if got := realmCatalogJSON(maintenance, now)["status"]; got != realmStatusMaintenance {
		t.Fatalf("maintenance realm with stale heartbeat = %v want maintenance", got)
	}
	opsView := realmOpsJSON(base)
	if opsView["status"] != realmStatusOpen || opsView["heartbeat_at"] != base.HeartbeatAt.UTC().Format(time.RFC3339) {
		t.Fatalf("ops realm view mismatch: %+v", opsView)
	}
	raw, err := json.Marshal(view)
	if err != nil || !strings.Contains(string(raw), `"api_base":"http://127.0.0.1:8080"`) {
		t.Fatalf("realm catalog JSON shape mismatch: %s %v", raw, err)
	}
}
