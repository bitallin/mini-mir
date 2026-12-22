package main

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"errors"
	"log"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"time"
)

const (
	opsRoleViewer   = "viewer"
	opsRoleOperator = "operator"
	opsRoleAdmin    = "admin"
	opsSessionTTL   = 12 * time.Hour
)

var (
	errOpsUnauthorized = errors.New("operations session is invalid or expired")
	errRealmNotFound   = errors.New("realm not found")
)

type opsAPI struct {
	store  *postgresStore
	events map[string]eventRules
}

func registerOpsAPI(mux *http.ServeMux, api *opsAPI) {
	if api == nil {
		return
	}
	mux.HandleFunc("POST /api/v1/ops/auth/login", api.handleLogin)
	mux.HandleFunc("POST /api/v1/ops/auth/logout", api.handleLogout)
	mux.HandleFunc("GET /api/v1/ops/realms", api.handleRealms)
	mux.HandleFunc("GET /api/v1/ops/realms/{realm}/state", api.handleState)
	mux.HandleFunc("GET /api/v1/ops/realms/{realm}/audit", api.handleAudit)
	mux.HandleFunc("GET /api/v1/ops/realms/{realm}/settlements", api.handleSettlements)
	mux.HandleFunc("POST /api/v1/ops/realms/{realm}/announcements", api.handlePublishAnnouncement)
	mux.HandleFunc("POST /api/v1/ops/realms/{realm}/announcements/{id}/revoke", api.handleRevokeAnnouncement)
	mux.HandleFunc("POST /api/v1/ops/realms/{realm}/events/{event}/start", api.handleStartEvent)
	mux.HandleFunc("POST /api/v1/ops/realms/{realm}/events/{event}/stop", api.handleStopEvent)
	mux.HandleFunc("POST /api/v1/ops/realms/{realm}/status", api.handleSetStatus)
}

func opsRoleRank(role string) int {
	switch role {
	case opsRoleViewer:
		return 1
	case opsRoleOperator:
		return 2
	case opsRoleAdmin:
		return 3
	default:
		return 0
	}
}

func validOpsRole(role string) bool {
	return role == opsRoleViewer || role == opsRoleOperator || role == opsRoleAdmin
}

func validOpsRequestID(value string) bool {
	return len(value) >= 8 && len(value) <= 64 && validActionID(value)
}

func opsPayloadHash(action, realmID string, parts ...string) string {
	digest := sha256.New()
	digest.Write([]byte(action))
	digest.Write([]byte{'\n'})
	digest.Write([]byte(realmID))
	for _, part := range parts {
		digest.Write([]byte{'\n'})
		digest.Write([]byte(part))
	}
	return hex.EncodeToString(digest.Sum(nil))
}

func opsBearerToken(r *http.Request) (string, bool) {
	header := r.Header.Get("Authorization")
	const prefix = "Bearer "
	if !strings.HasPrefix(header, prefix) {
		return "", false
	}
	token := strings.TrimSpace(strings.TrimPrefix(header, prefix))
	if !validToken(token) {
		return "", false
	}
	return token, true
}

func writeOpsError(w http.ResponseWriter, err error) {
	var apiErr apiError
	if errors.As(err, &apiErr) {
		writeAPIError(w, apiErr.Status, apiErr.Code, apiErr.Message)
		return
	}
	if errors.Is(err, errOpsUnauthorized) {
		writeAPIError(w, http.StatusUnauthorized, "unauthorized", "a valid operations session is required")
		return
	}
	log.Printf("operations request failed: %v", err)
	writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "operations storage is unavailable")
}

func (api *opsAPI) requireStore(w http.ResponseWriter) bool {
	if api.store == nil {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "operations storage is not configured")
		return false
	}
	return true
}

func (api *opsAPI) authenticate(r *http.Request) (opsOperator, error) {
	if api.store == nil {
		return opsOperator{}, apiError{Status: http.StatusServiceUnavailable, Code: "storage_unavailable",
			Message: "operations storage is not configured"}
	}
	token, ok := opsBearerToken(r)
	if !ok {
		return opsOperator{}, errOpsUnauthorized
	}
	op, err := api.store.opsSession(r.Context(), tokenDigest(token))
	if err != nil {
		return opsOperator{}, err
	}
	return op, nil
}

// authorize authenticates the operator, enforces the minimum realm role and
// realm grant, and verifies the target realm exists before any mutation.
func (api *opsAPI) authorize(w http.ResponseWriter, r *http.Request, realmID, minRole string) (opsOperator, bool) {
	if !api.requireStore(w) {
		return opsOperator{}, false
	}
	op, err := api.authenticate(r)
	if err != nil {
		writeOpsError(w, err)
		return opsOperator{}, false
	}
	if !validActionID(realmID) || len(realmID) > 64 {
		writeAPIError(w, http.StatusNotFound, "realm_not_found", "realm does not exist")
		return opsOperator{}, false
	}
	if opsRoleRank(op.Role) < opsRoleRank(minRole) {
		writeAPIError(w, http.StatusForbidden, "forbidden", "operations role does not permit this action")
		return opsOperator{}, false
	}
	if !op.allowsRealm(realmID) {
		writeAPIError(w, http.StatusForbidden, "forbidden_realm", "operator has no grant for this realm")
		return opsOperator{}, false
	}
	if _, err := api.store.getRealm(r.Context(), realmID); err != nil {
		writeOpsError(w, err)
		return opsOperator{}, false
	}
	return op, true
}

func (api *opsAPI) operatorResponse(ctx context.Context, op opsOperator) map[string]any {
	realms := append([]string{}, op.Realms...)
	if op.Role == opsRoleAdmin {
		if records, err := api.store.listRealms(ctx); err == nil {
			realms = make([]string, 0, len(records))
			for _, record := range records {
				realms = append(realms, record.ID)
			}
		}
	}
	if realms == nil {
		realms = []string{}
	}
	return map[string]any{"id": op.ID, "username": op.Username, "role": op.Role, "realms": realms}
}

func (api *opsAPI) handleLogin(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Username string `json:"username"`
		Password string `json:"password"`
	}
	if !readJSONBody(w, r, &request) || !api.requireStore(w) {
		return
	}
	if !validateUsername(request.Username) || !validatePassword(request.Password) {
		writeAPIError(w, http.StatusUnauthorized, "invalid_credentials", "operator username or password is incorrect")
		return
	}
	op, hash, salt, iterations, err := api.store.opsCredentials(r.Context(), request.Username)
	if errors.Is(err, errAccountAbsent) {
		_, _ = passwordDigest(request.Password, make([]byte, passwordSaltLength), passwordIterations)
		writeAPIError(w, http.StatusUnauthorized, "invalid_credentials", "operator username or password is incorrect")
		return
	}
	if err != nil {
		writeOpsError(w, err)
		return
	}
	if iterations <= 0 || iterations > opsLoginIterationCeiling {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "stored password parameters are invalid")
		return
	}
	candidate, err := passwordDigest(request.Password, salt, iterations)
	if err != nil || subtle.ConstantTimeCompare(candidate, hash) != 1 {
		writeAPIError(w, http.StatusUnauthorized, "invalid_credentials", "operator username or password is incorrect")
		return
	}
	token := randomToken()
	expiresAt := time.Now().Add(opsSessionTTL)
	if err := api.store.createOpsSession(r.Context(), tokenDigest(token), op.ID, expiresAt); err != nil {
		writeOpsError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"operator": api.operatorResponse(r.Context(), op),
		"session": map[string]any{
			"token": token, "expires_at": expiresAt.UTC().Format(time.RFC3339),
		},
	})
}

func (api *opsAPI) handleLogout(w http.ResponseWriter, r *http.Request) {
	if !api.requireStore(w) {
		return
	}
	token, ok := opsBearerToken(r)
	if !ok {
		writeAPIError(w, http.StatusUnauthorized, "unauthorized", "a valid operations session is required")
		return
	}
	if err := api.store.revokeOpsSession(r.Context(), tokenDigest(token)); err != nil {
		writeOpsError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (api *opsAPI) handleRealms(w http.ResponseWriter, r *http.Request) {
	if !api.requireStore(w) {
		return
	}
	op, err := api.authenticate(r)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	records, err := api.store.opsAvailableRealms(r.Context(), op)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	now := time.Now()
	realms := make([]map[string]any, 0, len(records))
	for _, record := range records {
		realms = append(realms, realmCatalogJSON(record, now))
	}
	writeJSON(w, http.StatusOK, map[string]any{"realms": realms})
}

func parseOpsLimit(r *http.Request) (int, error) {
	raw := strings.TrimSpace(r.URL.Query().Get("limit"))
	if raw == "" {
		return defaultOpsQueryLimit, nil
	}
	value, err := strconv.Atoi(raw)
	if err != nil || value < 1 || value > maxOpsQueryLimit {
		return 0, apiError{Status: http.StatusBadRequest, Code: "invalid_limit",
			Message: "limit must be an integer from 1 to 200"}
	}
	return value, nil
}

func (api *opsAPI) handleState(w http.ResponseWriter, r *http.Request) {
	realmID := r.PathValue("realm")
	if _, ok := api.authorize(w, r, realmID, opsRoleViewer); !ok {
		return
	}
	ctx := r.Context()
	now := time.Now()
	record, err := api.store.getRealm(ctx, realmID)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	announcements, err := api.store.opsAnnouncements(ctx, realmID, now)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	events, err := api.store.opsRealmEvents(ctx, realmID, now)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	ids := make([]string, 0, len(api.events))
	for id := range api.events {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	definitions := make([]eventRules, 0, len(ids))
	for _, id := range ids {
		definitions = append(definitions, api.events[id])
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"realm":         realmOpsJSON(record),
		"announcements": announcements,
		"events":        events,
		"definitions":   definitions,
		"server_time":   formatOpsTime(now),
	})
}

func (api *opsAPI) handleAudit(w http.ResponseWriter, r *http.Request) {
	realmID := r.PathValue("realm")
	if _, ok := api.authorize(w, r, realmID, opsRoleViewer); !ok {
		return
	}
	limit, err := parseOpsLimit(r)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	records, err := api.store.listOpsAudit(r.Context(), realmID, limit)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"realm_id": realmID, "audit": records})
}

func (api *opsAPI) handleSettlements(w http.ResponseWriter, r *http.Request) {
	realmID := r.PathValue("realm")
	if _, ok := api.authorize(w, r, realmID, opsRoleViewer); !ok {
		return
	}
	limit, err := parseOpsLimit(r)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	kind := strings.TrimSpace(r.URL.Query().Get("kind"))
	if kind != "" && (len(kind) > 40 || !validActionID(kind)) {
		writeAPIError(w, http.StatusBadRequest, "invalid_kind", "settlement kind is invalid")
		return
	}
	records, err := api.store.listSettlements(r.Context(), realmID, kind, limit)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"realm_id": realmID, "settlements": records})
}

func (api *opsAPI) handlePublishAnnouncement(w http.ResponseWriter, r *http.Request) {
	realmID := r.PathValue("realm")
	op, ok := api.authorize(w, r, realmID, opsRoleOperator)
	if !ok {
		return
	}
	var request struct {
		RequestID string `json:"request_id"`
		Text      string `json:"text"`
		Kind      string `json:"kind,omitempty"`
		DurationS *int   `json:"duration_s,omitempty"`
	}
	if !readJSONBody(w, r, &request) {
		return
	}
	if !validOpsRequestID(request.RequestID) {
		writeAPIError(w, http.StatusBadRequest, "invalid_request_id", "request_id must be 8-64 safe characters")
		return
	}
	text, valid := normalizeAnnouncementText(request.Text)
	if !valid {
		writeAPIError(w, http.StatusBadRequest, "invalid_text", "announcement text must be 1-60 single-line characters")
		return
	}
	kind, valid := normalizeAnnouncementKind(request.Kind)
	if !valid {
		writeAPIError(w, http.StatusBadRequest, "invalid_kind", "announcement kind must be normal or urgent")
		return
	}
	duration := defaultAnnouncementTTL
	if request.DurationS != nil {
		if *request.DurationS < int(minAnnouncementTTL/time.Second) ||
			*request.DurationS > int(maxAnnouncementTTL/time.Second) {
			writeAPIError(w, http.StatusBadRequest, "invalid_duration", "duration_s must be from 30 to 86400 seconds")
			return
		}
		duration = time.Duration(*request.DurationS) * time.Second
	}
	hash := opsPayloadHash("announcement.publish", realmID, text, kind, strconv.Itoa(int(duration/time.Second)))
	result, replayed, err := api.store.publishAnnouncement(r.Context(), op, realmID, request.RequestID, hash,
		text, kind, int(duration/time.Second))
	if err != nil {
		writeOpsError(w, err)
		return
	}
	status := http.StatusCreated
	if replayed {
		status = http.StatusOK
	}
	writeJSON(w, status, result)
}

func (api *opsAPI) handleRevokeAnnouncement(w http.ResponseWriter, r *http.Request) {
	realmID := r.PathValue("realm")
	op, ok := api.authorize(w, r, realmID, opsRoleOperator)
	if !ok {
		return
	}
	announcementID := r.PathValue("id")
	if !validActionID(announcementID) || len(announcementID) > 64 {
		writeAPIError(w, http.StatusNotFound, "announcement_not_found", "announcement does not exist")
		return
	}
	var request struct {
		RequestID string `json:"request_id"`
	}
	if !readJSONBody(w, r, &request) {
		return
	}
	if !validOpsRequestID(request.RequestID) {
		writeAPIError(w, http.StatusBadRequest, "invalid_request_id", "request_id must be 8-64 safe characters")
		return
	}
	hash := opsPayloadHash("announcement.revoke", realmID, announcementID)
	result, _, err := api.store.revokeAnnouncement(r.Context(), op, realmID, announcementID, request.RequestID, hash)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, result)
}

func (api *opsAPI) eventDefinition(w http.ResponseWriter, eventID string) (eventRules, bool) {
	if !validActionID(eventID) || len(eventID) > 64 {
		writeAPIError(w, http.StatusNotFound, "unknown_event", "event definition does not exist")
		return eventRules{}, false
	}
	rules, ok := api.events[eventID]
	if !ok {
		writeAPIError(w, http.StatusNotFound, "unknown_event", "event definition does not exist")
		return eventRules{}, false
	}
	return rules, true
}

func (api *opsAPI) handleStartEvent(w http.ResponseWriter, r *http.Request) {
	realmID := r.PathValue("realm")
	op, ok := api.authorize(w, r, realmID, opsRoleOperator)
	if !ok {
		return
	}
	eventID := r.PathValue("event")
	rules, ok := api.eventDefinition(w, eventID)
	if !ok {
		return
	}
	var request struct {
		RequestID string `json:"request_id"`
		DurationS *int   `json:"duration_s,omitempty"`
	}
	if !readJSONBody(w, r, &request) {
		return
	}
	if !validOpsRequestID(request.RequestID) {
		writeAPIError(w, http.StatusBadRequest, "invalid_request_id", "request_id must be 8-64 safe characters")
		return
	}
	durationSeconds := rules.DurationSeconds
	if request.DurationS != nil {
		if *request.DurationS < int(minEventWindow/time.Second) ||
			*request.DurationS > int(maxEventWindow/time.Second) {
			writeAPIError(w, http.StatusBadRequest, "invalid_duration", "duration_s must be from 30 to 3600 seconds")
			return
		}
		durationSeconds = *request.DurationS
	}
	hash := opsPayloadHash("event.start", realmID, eventID, strconv.Itoa(durationSeconds))
	result, _, err := api.store.startRealmEvent(r.Context(), op, realmID, eventID, request.RequestID,
		hash, rules, durationSeconds)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, result)
}

func (api *opsAPI) handleStopEvent(w http.ResponseWriter, r *http.Request) {
	realmID := r.PathValue("realm")
	op, ok := api.authorize(w, r, realmID, opsRoleOperator)
	if !ok {
		return
	}
	eventID := r.PathValue("event")
	rules, ok := api.eventDefinition(w, eventID)
	if !ok {
		return
	}
	var request struct {
		RequestID string `json:"request_id"`
	}
	if !readJSONBody(w, r, &request) {
		return
	}
	if !validOpsRequestID(request.RequestID) {
		writeAPIError(w, http.StatusBadRequest, "invalid_request_id", "request_id must be 8-64 safe characters")
		return
	}
	hash := opsPayloadHash("event.stop", realmID, eventID)
	result, _, err := api.store.stopRealmEvent(r.Context(), op, realmID, eventID, request.RequestID, hash, rules)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, result)
}

func (api *opsAPI) handleSetStatus(w http.ResponseWriter, r *http.Request) {
	realmID := r.PathValue("realm")
	op, ok := api.authorize(w, r, realmID, opsRoleAdmin)
	if !ok {
		return
	}
	var request struct {
		RequestID string `json:"request_id"`
		Status    string `json:"status"`
	}
	if !readJSONBody(w, r, &request) {
		return
	}
	if !validOpsRequestID(request.RequestID) {
		writeAPIError(w, http.StatusBadRequest, "invalid_request_id", "request_id must be 8-64 safe characters")
		return
	}
	if request.Status != realmStatusOpen && request.Status != realmStatusMaintenance {
		writeAPIError(w, http.StatusBadRequest, "invalid_status", "realm status must be open or maintenance")
		return
	}
	hash := opsPayloadHash("realm.status", realmID, request.Status)
	result, _, err := api.store.setRealmStatus(r.Context(), op, realmID, request.Status, request.RequestID, hash)
	if err != nil {
		writeOpsError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, result)
}

func realmCatalogJSON(record realmRecord, now time.Time) map[string]any {
	status := record.Status
	if status != realmStatusMaintenance && now.Sub(record.HeartbeatAt) > realmOfflineAfter {
		status = realmStatusOffline
	}
	online := record.PlayersOnline
	capacity := record.MapInstances * record.MaxPlayersPerMap
	return map[string]any{
		"id": record.ID, "display_name": record.DisplayName, "status": status,
		"map_id": record.MapID, "content_version": record.ContentVersion,
		"players_online": online, "max_players_per_map": record.MaxPlayersPerMap,
		"map_instances": record.MapInstances, "capacity_sessions": capacity,
		"api_base": record.APIBase, "max_characters_per_account": maxCharactersPerAccount,
	}
}

func realmOpsJSON(record realmRecord) map[string]any {
	return map[string]any{
		"id": record.ID, "display_name": record.DisplayName, "status": record.Status,
		"api_base": record.APIBase, "map_id": record.MapID, "content_version": record.ContentVersion,
		"map_instances": record.MapInstances, "max_players_per_map": record.MaxPlayersPerMap,
		"players_online": record.PlayersOnline,
		"heartbeat_at":   record.HeartbeatAt.UTC().Format(time.RFC3339),
		"updated_at":     record.UpdatedAt.UTC().Format(time.RFC3339),
	}
}
