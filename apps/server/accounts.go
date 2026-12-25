package main

import (
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"sync/atomic"
	"time"
	"unicode"
)

const (
	sessionTTL              = 30 * 24 * time.Hour
	ticketTTL               = 30 * time.Second
	passwordIterations      = 210_000
	passwordKeyLength       = 32
	passwordSaltLength      = 16
	maxCharactersPerAccount = 4
	maxRequestBodyBytes     = 4096
	realmStatusOpen         = "open"
	realmStatusMaintenance  = "maintenance"
)

type accountAPI struct {
	realmID        string
	realmName      string
	realmStatus    string
	mapID          string
	contentVersion string
	apiBase        string
	mapInstances   int
	layout         mapLayout
	layouts        map[string]mapLayout
	hub            *realmHub
	store          *postgresStore
	nextSpawn      atomic.Uint64
}

type apiError struct {
	Status  int
	Code    string
	Message string
}

func (e apiError) Error() string { return e.Code }

func newUUID() string {
	var raw [16]byte
	if _, err := rand.Read(raw[:]); err != nil {
		panic("crypto/rand unavailable: " + err.Error())
	}
	raw[6] = (raw[6] & 0x0f) | 0x40
	raw[8] = (raw[8] & 0x3f) | 0x80
	return fmt.Sprintf("%x-%x-%x-%x-%x", raw[0:4], raw[4:6], raw[6:8], raw[8:10], raw[10:16])
}

func randomToken() string {
	var raw [32]byte
	if _, err := rand.Read(raw[:]); err != nil {
		panic("crypto/rand unavailable: " + err.Error())
	}
	return hex.EncodeToString(raw[:])
}

func tokenDigest(token string) []byte {
	sum := sha256.Sum256([]byte(token))
	return sum[:]
}

func validToken(value string) bool {
	if len(value) != 64 {
		return false
	}
	_, err := hex.DecodeString(value)
	return err == nil
}

func passwordDigest(password string, salt []byte, iterations int) ([]byte, error) {
	return pbkdf2.Key(sha256.New, password, salt, iterations, passwordKeyLength)
}

func validateUsername(value string) bool {
	if len(value) < 3 || len(value) > 24 {
		return false
	}
	for _, char := range value {
		if (char >= 'a' && char <= 'z') || (char >= 'A' && char <= 'Z') ||
			(char >= '0' && char <= '9') || char == '_' {
			continue
		}
		return false
	}
	return true
}

func validatePassword(value string) bool {
	return len(value) >= 8 && len(value) <= 128 && !strings.ContainsAny(value, "\x00\r\n")
}

func characterNameKey(value string) string {
	return strings.ToLower(value)
}

func validateCharacterName(value string) bool {
	runes := []rune(value)
	if len(runes) < 2 || len(runes) > 16 {
		return false
	}
	for _, char := range runes {
		if unicode.IsLetter(char) || unicode.IsDigit(char) || char == '_' || char == '-' {
			continue
		}
		return false
	}
	return true
}

func registerAccountAPI(mux *http.ServeMux, api *accountAPI) {
	if api == nil {
		return
	}
	if api.realmID == "" {
		api.realmID = testRealm
	}
	if api.realmName == "" {
		api.realmName = "夜色边境"
	}
	if api.realmStatus == "" {
		api.realmStatus = realmStatusOpen
	}
	mux.HandleFunc("GET /api/v1/realms", api.handleRealms)
	mux.HandleFunc("GET /api/v1/realms/{realm}/announcements", api.handleRealmAnnouncements)
	mux.HandleFunc("POST /api/v1/accounts", api.handleRegister)
	mux.HandleFunc("POST /api/v1/auth/login", api.handleLogin)
	mux.HandleFunc("POST /api/v1/auth/logout", api.handleLogout)
	mux.HandleFunc("GET /api/v1/characters", api.handleListCharacters)
	mux.HandleFunc("POST /api/v1/characters", api.handleCreateCharacter)
	mux.HandleFunc("POST /api/v1/characters/{id}/enter", api.handleEnterCharacter)
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func writeAPIError(w http.ResponseWriter, status int, code, message string) {
	writeJSON(w, status, map[string]any{
		"error": map[string]string{"code": code, "message": message},
	})
}

func readJSONBody(w http.ResponseWriter, r *http.Request, out any) bool {
	r.Body = http.MaxBytesReader(w, r.Body, maxRequestBodyBytes)
	data, err := io.ReadAll(r.Body)
	if err != nil || len(data) == 0 || decodeStrict(data, out) != nil {
		writeAPIError(w, http.StatusBadRequest, "invalid_request", "request body must be a single JSON object")
		return false
	}
	return true
}

func (api *accountAPI) requireStore(w http.ResponseWriter) bool {
	if api.store == nil {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "persistent account storage is not configured")
		return false
	}
	return true
}

func (api *accountAPI) bearerToken(r *http.Request) (string, bool) {
	header := r.Header.Get("Authorization")
	const prefix = "Bearer "
	if !strings.HasPrefix(header, prefix) {
		return "", false
	}
	token := strings.TrimSpace(strings.TrimPrefix(header, prefix))
	return token, validToken(token)
}

func (api *accountAPI) authenticate(w http.ResponseWriter, r *http.Request) (accountRecord, bool) {
	token, ok := api.bearerToken(r)
	if !ok {
		writeAPIError(w, http.StatusUnauthorized, "unauthorized", "a valid account session is required")
		return accountRecord{}, false
	}
	account, err := api.store.sessionAccount(r.Context(), tokenDigest(token))
	if err != nil {
		if errors.Is(err, errAccountAbsent) {
			writeAPIError(w, http.StatusUnauthorized, "unauthorized", "account session is missing or expired")
		} else {
			writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "account storage is unavailable")
		}
		return accountRecord{}, false
	}
	return account, true
}

func (api *accountAPI) layoutForMap(mapID string) (mapLayout, bool) {
	if api.layouts != nil {
		layout, ok := api.layouts[mapID]
		return layout, ok
	}
	if mapID == "" || mapID == api.mapID {
		return api.layout, true
	}
	return mapLayout{}, false
}

func (api *accountAPI) effectiveMapInstances() int {
	if api.mapInstances > 0 {
		return api.mapInstances
	}
	if api.hub == nil {
		return 1
	}
	count := 0
	for _, endpoint := range api.hub.endpoints {
		if endpoint != nil && (endpoint.mapID == "" || endpoint.mapID == api.mapID) {
			count++
		}
	}
	if count == 0 {
		count = 1
	}
	return count
}

func (api *accountAPI) localRealmJSON(now time.Time) map[string]any {
	instances := api.effectiveMapInstances()
	online := 0
	if api.hub != nil {
		online = api.hub.onlinePlayers()
	}
	return map[string]any{
		"id": api.realmID, "display_name": api.realmName, "status": api.realmStatus,
		"map_id": api.mapID, "content_version": api.contentVersion,
		"players_online": online, "max_players_per_map": maxWorldSessions,
		"map_instances": instances, "capacity_sessions": instances * maxWorldSessions,
		"api_base": api.apiBase, "max_characters_per_account": maxCharactersPerAccount,
	}
}

func (api *accountAPI) handleRealms(w http.ResponseWriter, r *http.Request) {
	now := time.Now()
	if api.store != nil {
		records, err := api.store.listRealms(r.Context())
		if err != nil {
			writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "realm directory storage is unavailable")
			return
		}
		realms := make([]map[string]any, 0, len(records)+1)
		ownSeen := false
		for _, record := range records {
			entry := realmCatalogJSON(record, now)
			if record.ID == api.realmID {
				ownSeen = true
				online := record.PlayersOnline
				if api.hub != nil {
					online = api.hub.onlinePlayers()
				}
				status := record.Status
				if status != realmStatusMaintenance {
					status = realmStatusOpen
				}
				entry["status"] = status
				entry["players_online"] = online
				entry["api_base"] = record.APIBase
			}
			realms = append(realms, entry)
		}
		if !ownSeen {
			realms = append(realms, api.localRealmJSON(now))
			sort.Slice(realms, func(i, j int) bool {
				return realms[i]["id"].(string) < realms[j]["id"].(string)
			})
		}
		writeJSON(w, http.StatusOK, map[string]any{"realms": realms})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"realms": []map[string]any{api.localRealmJSON(now)}})
}

func (api *accountAPI) handleRealmAnnouncements(w http.ResponseWriter, r *http.Request) {
	realmID := r.PathValue("realm")
	if !validActionID(realmID) || len(realmID) > 64 {
		writeAPIError(w, http.StatusNotFound, "realm_not_found", "realm does not exist")
		return
	}
	if api.store == nil {
		if realmID != api.realmID {
			writeAPIError(w, http.StatusNotFound, "realm_not_found", "realm does not exist")
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"realm_id": realmID, "announcements": []any{}})
		return
	}
	if _, err := api.store.getRealm(r.Context(), realmID); err != nil {
		writeOpsError(w, err)
		return
	}
	now := time.Now()
	records, err := api.store.listActiveAnnouncements(r.Context(), realmID, now)
	if err != nil {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "announcement storage is unavailable")
		return
	}
	announcements := make([]map[string]any, 0, len(records))
	for _, record := range records {
		announcements = append(announcements, map[string]any{
			"id": record.ID, "text": record.Text, "kind": record.Kind,
			"expires_at": record.ExpiresAt.UTC().Format(time.RFC3339),
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{"realm_id": realmID, "announcements": announcements})
}

func (api *accountAPI) sessionResponse(account accountRecord, token string, expiresAt time.Time) map[string]any {
	return map[string]any{
		"account": map[string]any{"id": account.ID, "username": account.Username},
		"session": map[string]any{
			"token": token, "expires_at": expiresAt.UTC().Format(time.RFC3339),
		},
	}
}

func (api *accountAPI) handleRegister(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Username string `json:"username"`
		Password string `json:"password"`
	}
	if !readJSONBody(w, r, &request) || !api.requireStore(w) {
		return
	}
	if !validateUsername(request.Username) {
		writeAPIError(w, http.StatusBadRequest, "invalid_username", "username must be 3-24 letters, digits or underscores")
		return
	}
	if !validatePassword(request.Password) {
		writeAPIError(w, http.StatusBadRequest, "invalid_password", "password must be 8-128 characters without line breaks")
		return
	}
	salt := make([]byte, passwordSaltLength)
	if _, err := rand.Read(salt); err != nil {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "secure random source is unavailable")
		return
	}
	hash, err := passwordDigest(request.Password, salt, passwordIterations)
	if err != nil {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "password derivation failed")
		return
	}
	account, err := api.store.createAccount(r.Context(), request.Username, hash, salt, passwordIterations)
	if err != nil {
		if errors.Is(err, errUsernameTaken) {
			writeAPIError(w, http.StatusConflict, "username_taken", "username is already registered")
		} else {
			writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "account storage is unavailable")
		}
		return
	}
	token := randomToken()
	expiresAt := time.Now().Add(sessionTTL)
	if err := api.store.createAccountSession(r.Context(), account.ID, tokenDigest(token), expiresAt); err != nil {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "account storage is unavailable")
		return
	}
	writeJSON(w, http.StatusCreated, api.sessionResponse(account, token, expiresAt))
}

func (api *accountAPI) handleLogin(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Username string `json:"username"`
		Password string `json:"password"`
	}
	if !readJSONBody(w, r, &request) || !api.requireStore(w) {
		return
	}
	if !validateUsername(request.Username) || !validatePassword(request.Password) {
		writeAPIError(w, http.StatusUnauthorized, "invalid_credentials", "username or password is incorrect")
		return
	}
	account, hash, salt, iterations, err := api.store.accountCredentials(r.Context(), request.Username)
	if err != nil && !errors.Is(err, errAccountAbsent) {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "account storage is unavailable")
		return
	}
	if errors.Is(err, errAccountAbsent) {
		// Perform the same derivation for an unknown username so login timing
		// does not reveal whether an account exists.
		_, _ = passwordDigest(request.Password, make([]byte, passwordSaltLength), passwordIterations)
		writeAPIError(w, http.StatusUnauthorized, "invalid_credentials", "username or password is incorrect")
		return
	}
	if iterations <= 0 || iterations > passwordIterations*4 {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "stored password parameters are invalid")
		return
	}
	candidate, err := passwordDigest(request.Password, salt, iterations)
	if err != nil || subtle.ConstantTimeCompare(candidate, hash) != 1 {
		writeAPIError(w, http.StatusUnauthorized, "invalid_credentials", "username or password is incorrect")
		return
	}
	token := randomToken()
	expiresAt := time.Now().Add(sessionTTL)
	if err := api.store.createAccountSession(r.Context(), account.ID, tokenDigest(token), expiresAt); err != nil {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "account storage is unavailable")
		return
	}
	writeJSON(w, http.StatusOK, api.sessionResponse(account, token, expiresAt))
}

func (api *accountAPI) handleLogout(w http.ResponseWriter, r *http.Request) {
	if !api.requireStore(w) {
		return
	}
	token, ok := api.bearerToken(r)
	if !ok {
		writeAPIError(w, http.StatusUnauthorized, "unauthorized", "a valid account session is required")
		return
	}
	if err := api.store.revokeAccountSession(r.Context(), tokenDigest(token)); err != nil {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "account storage is unavailable")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (api *accountAPI) handleListCharacters(w http.ResponseWriter, r *http.Request) {
	if !api.requireStore(w) {
		return
	}
	account, ok := api.authenticate(w, r)
	if !ok {
		return
	}
	characters, err := api.store.listCharacters(r.Context(), account.ID, api.realmID)
	if err != nil {
		writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "account storage is unavailable")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"realm_id": api.realmID, "account": map[string]any{"id": account.ID, "username": account.Username},
		"characters": characters,
	})
}

func (api *accountAPI) nextSpawnPosition() position {
	offset := float64((api.nextSpawn.Add(1)-1)%5) * 0.9
	return position{X: clamp(api.layout.Spawn[0]+offset, api.layout.Bounds[0]/2), Z: api.layout.Spawn[1]}
}

func (api *accountAPI) handleCreateCharacter(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Name string `json:"name"`
		Body string `json:"body"`
	}
	if !readJSONBody(w, r, &request) || !api.requireStore(w) {
		return
	}
	account, ok := api.authenticate(w, r)
	if !ok {
		return
	}
	if !validateCharacterName(request.Name) {
		writeAPIError(w, http.StatusBadRequest, "invalid_character_name", "name must be 2-16 letters, digits, underscores or hyphens")
		return
	}
	if request.Body == "" {
		request.Body = bodyMale
	}
	if !validBody(request.Body) {
		writeAPIError(w, http.StatusBadRequest, "invalid_body", "body must be male or female")
		return
	}
	record, err := api.store.createCharacter(r.Context(), account.ID, api.realmID, api.mapID,
		request.Name, characterNameKey(request.Name), newUUID(), request.Body, api.nextSpawnPosition())
	if err != nil {
		switch {
		case errors.Is(err, errCharacterName):
			writeAPIError(w, http.StatusConflict, "character_name_taken", "character name is already used in this realm")
		case errors.Is(err, errCharacterLimit):
			writeAPIError(w, http.StatusConflict, "character_limit", "account already has the maximum number of characters")
		default:
			writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "account storage is unavailable")
		}
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{"character": record})
}

func validCharacterID(value string) bool {
	return value != "" && len(value) <= 64 && validActionID(value)
}

func (api *accountAPI) handleEnterCharacter(w http.ResponseWriter, r *http.Request) {
	if !api.requireStore(w) {
		return
	}
	account, ok := api.authenticate(w, r)
	if !ok {
		return
	}
	characterID := r.PathValue("id")
	if !validCharacterID(characterID) {
		writeAPIError(w, http.StatusNotFound, "character_not_found", "character does not belong to this account")
		return
	}
	status := api.realmStatus
	if api.store != nil {
		stored, err := api.store.realmStatus(r.Context(), api.realmID)
		switch {
		case err == nil:
			status = stored
		case errors.Is(err, errRealmNotFound):
		default:
			writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "realm directory storage is unavailable")
			return
		}
	}
	if status != realmStatusOpen {
		writeAPIError(w, http.StatusServiceUnavailable, "realm_closed", "realm is under maintenance")
		return
	}
	character, err := api.store.loadOwnedCharacter(r.Context(), account.ID, api.realmID, characterID)
	if err != nil {
		if errors.Is(err, errCharacterAbsent) {
			writeAPIError(w, http.StatusNotFound, "character_not_found", "character does not belong to this account")
		} else {
			writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "account storage is unavailable")
		}
		return
	}
	mapID := character.MapID
	if mapID == "" {
		mapID = api.mapID
	}
	layout, ok := api.layoutForMap(mapID)
	if !ok {
		writeAPIError(w, http.StatusServiceUnavailable, "realm_unavailable", "character map is not hosted by this realm")
		return
	}
	if math.IsNaN(character.X) || math.IsNaN(character.Z) ||
		math.Abs(character.X) > layout.Bounds[0]/2 || math.Abs(character.Z) > layout.Bounds[1]/2 {
		writeAPIError(w, http.StatusInternalServerError, "invalid_saved_position", "character position is outside the saved map")
		return
	}
	if api.hub == nil {
		writeAPIError(w, http.StatusServiceUnavailable, "realm_unavailable", "the realm has no running map instance")
		return
	}
	now := time.Now()
	endpointIndex, ok := api.hub.assignSlotForMap(characterID, mapID, now)
	if !ok {
		writeAPIError(w, http.StatusServiceUnavailable, "realm_full", "all map instances in the realm are full")
		return
	}
	endpoint := api.hub.endpointAt(endpointIndex)
	if endpoint == nil {
		writeAPIError(w, http.StatusServiceUnavailable, "realm_unavailable", "the realm has no running map instance")
		return
	}
	slot := endpoint.slot
	ticket := randomToken()
	expiresAt := now.Add(ticketTTL)
	if err := api.store.createWorldTicket(r.Context(), tokenDigest(ticket), account.ID, api.realmID,
		mapID, characterID, slot, expiresAt); err != nil {
		api.hub.releaseReservation(characterID, endpointIndex, now)
		if errors.Is(err, errWorldFenced) {
			writeAPIError(w, http.StatusServiceUnavailable, "storage_conflict", "world ownership has changed")
		} else {
			writeAPIError(w, http.StatusServiceUnavailable, "storage_unavailable", "world ticket storage is unavailable")
		}
		return
	}
	wsPath := fmt.Sprintf("/world?slot=%d", slot)
	if mapID != api.mapID {
		wsPath += "&map=" + url.QueryEscape(mapID)
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ticket": ticket, "expires_at": expiresAt.UTC().Format(time.RFC3339),
		"expires_in_s": int(ticketTTL.Seconds()),
		"realm_id":     api.realmID, "map_id": mapID, "instance_slot": slot,
		"ws_path":   wsPath,
		"character": map[string]any{"id": character.ID, "name": character.Name, "body": normalizeBody(character.Body), "level": 1},
	})
}
