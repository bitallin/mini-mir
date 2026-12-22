package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
)

const (
	realmStatusOffline       = "offline"
	realmHeartbeatInterval   = 500 * time.Millisecond
	realmOfflineAfter        = 2500 * time.Millisecond
	realmFeedInterval        = 500 * time.Millisecond
	maxOpsQueryLimit         = 200
	defaultOpsQueryLimit     = 50
	maxActiveAnnouncements   = 3
	maxAnnouncementTTL       = 86400 * time.Second
	minAnnouncementTTL       = 30 * time.Second
	maxEventWindow           = 3600 * time.Second
	minEventWindow           = 30 * time.Second
	defaultAnnouncementTTL   = 3600 * time.Second
	opsLoginIterationCeiling = passwordIterations * 4
)

type realmRecord struct {
	ID               string
	DisplayName      string
	Status           string
	APIBase          string
	MapID            string
	ContentVersion   string
	MapInstances     int
	MaxPlayersPerMap int
	PlayersOnline    int
	HeartbeatAt      time.Time
	UpdatedAt        time.Time
}

type realmRegistration struct {
	RealmID          string
	DisplayName      string
	Status           string
	ApplyStatus      bool
	APIBase          string
	MapID            string
	ContentVersion   string
	MapInstances     int
	MaxPlayersPerMap int
}

type opsOperator struct {
	ID       string   `json:"id"`
	Username string   `json:"username"`
	Role     string   `json:"role"`
	Realms   []string `json:"realms"`
	granted  map[string]bool
}

func (op opsOperator) allowsRealm(realmID string) bool {
	if op.Role == opsRoleAdmin {
		return true
	}
	return op.granted[realmID]
}

func (s *postgresStore) registerRealm(ctx context.Context, reg realmRegistration) error {
	_, err := s.db.ExecContext(ctx, `INSERT INTO realms
		(realm_id, display_name, status, api_base, map_id, content_version, map_instances,
		 max_players_per_map, players_online, heartbeat_at, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 0, now(), now(), now())
		ON CONFLICT (realm_id) DO UPDATE SET
			display_name = EXCLUDED.display_name,
			status = CASE WHEN $9 THEN EXCLUDED.status ELSE realms.status END,
			api_base = EXCLUDED.api_base,
			map_id = EXCLUDED.map_id,
			content_version = EXCLUDED.content_version,
			map_instances = EXCLUDED.map_instances,
			max_players_per_map = EXCLUDED.max_players_per_map,
			heartbeat_at = now(),
			updated_at = CASE WHEN $9 THEN now() ELSE realms.updated_at END`,
		reg.RealmID, reg.DisplayName, reg.Status, reg.APIBase, reg.MapID, reg.ContentVersion,
		reg.MapInstances, reg.MaxPlayersPerMap, reg.ApplyStatus)
	return err
}

func (s *postgresStore) heartbeatRealm(ctx context.Context, realmID string, online int) error {
	_, err := s.db.ExecContext(ctx, `UPDATE realms SET players_online = $2, heartbeat_at = now()
		WHERE realm_id = $1`, realmID, online)
	return err
}

func scanRealm(row interface{ Scan(...any) error }) (realmRecord, error) {
	var record realmRecord
	err := row.Scan(&record.ID, &record.DisplayName, &record.Status, &record.APIBase, &record.MapID,
		&record.ContentVersion, &record.MapInstances, &record.MaxPlayersPerMap, &record.PlayersOnline,
		&record.HeartbeatAt, &record.UpdatedAt)
	return record, err
}

const realmColumns = `realm_id, display_name, status, api_base, map_id, content_version,
	map_instances, max_players_per_map, players_online, heartbeat_at, updated_at`

func (s *postgresStore) listRealms(ctx context.Context) ([]realmRecord, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT `+realmColumns+` FROM realms ORDER BY realm_id`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	records := make([]realmRecord, 0, 4)
	for rows.Next() {
		record, err := scanRealm(rows)
		if err != nil {
			return nil, err
		}
		records = append(records, record)
	}
	return records, rows.Err()
}

func (s *postgresStore) getRealm(ctx context.Context, realmID string) (realmRecord, error) {
	record, err := scanRealm(s.db.QueryRowContext(ctx,
		`SELECT `+realmColumns+` FROM realms WHERE realm_id = $1`, realmID))
	if errors.Is(err, sql.ErrNoRows) {
		return realmRecord{}, apiError{Status: 404, Code: "realm_not_found", Message: "realm does not exist"}
	}
	return record, err
}

func (s *postgresStore) realmStatus(ctx context.Context, realmID string) (string, error) {
	var status string
	err := s.db.QueryRowContext(ctx, `SELECT status FROM realms WHERE realm_id = $1`, realmID).Scan(&status)
	if errors.Is(err, sql.ErrNoRows) {
		return "", errRealmNotFound
	}
	return status, err
}

func (s *postgresStore) listActiveAnnouncements(ctx context.Context, realmID string, now time.Time) ([]announcementRecord, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT announcement_id::text, text, kind, expires_at
		FROM announcements
		WHERE realm_id = $1 AND status = 'active' AND expires_at > $2
		ORDER BY created_at DESC, announcement_id DESC LIMIT $3`,
		realmID, now, maxFeedAnnouncements)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	records := make([]announcementRecord, 0, maxFeedAnnouncements)
	for rows.Next() {
		var record announcementRecord
		if err := rows.Scan(&record.ID, &record.Text, &record.Kind, &record.ExpiresAt); err != nil {
			return nil, err
		}
		records = append(records, record)
	}
	return records, rows.Err()
}

func (s *postgresStore) loadRealmFeed(ctx context.Context) (realmFeed, error) {
	announcements, err := s.listActiveAnnouncements(ctx, s.realmID, time.Now())
	if err != nil {
		return realmFeed{}, err
	}
	rows, err := s.db.QueryContext(ctx, `SELECT event_id, ends_at FROM realm_events
		WHERE realm_id = $1 AND status = 'active' AND starts_at <= now() AND ends_at > now()
		ORDER BY event_id LIMIT $2`, s.realmID, maxFeedEvents*4)
	if err != nil {
		return realmFeed{}, err
	}
	defer rows.Close()
	events := make([]eventRecord, 0, maxFeedEvents)
	for rows.Next() {
		var record eventRecord
		if err := rows.Scan(&record.ID, &record.EndsAt); err != nil {
			return realmFeed{}, err
		}
		events = append(events, record)
	}
	if err := rows.Err(); err != nil {
		return realmFeed{}, err
	}
	return realmFeed{Announcements: announcements, Events: events}, nil
}

func (s *postgresStore) createOpsOperator(ctx context.Context, username string, hash, salt []byte,
	iterations int, role string, realms []string) (opsOperator, error) {
	if role != opsRoleViewer && role != opsRoleOperator && role != opsRoleAdmin {
		return opsOperator{}, fmt.Errorf("invalid operator role %q", role)
	}
	id := newUUID()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return opsOperator{}, err
	}
	defer tx.Rollback()
	if _, err := tx.ExecContext(ctx, `INSERT INTO ops_accounts
		(operator_id, username, username_key, password_hash, password_salt, password_iterations, role)
		VALUES ($1, $2, $3, $4, $5, $6, $7)`,
		id, username, strings.ToLower(username), hash, salt, iterations, role); err != nil {
		return opsOperator{}, err
	}
	granted := make([]string, 0, len(realms))
	if role != opsRoleAdmin {
		seen := make(map[string]bool, len(realms))
		for _, realmID := range realms {
			if !validActionID(realmID) {
				return opsOperator{}, fmt.Errorf("invalid realm id %q", realmID)
			}
			if seen[realmID] {
				continue
			}
			seen[realmID] = true
			if _, err := tx.ExecContext(ctx, `INSERT INTO ops_realm_grants (operator_id, realm_id)
				SELECT $1, $2 WHERE EXISTS (SELECT 1 FROM realms WHERE realm_id = $2)`, id, realmID); err != nil {
				return opsOperator{}, err
			}
			var inserted int
			if err := tx.QueryRowContext(ctx, `SELECT count(*) FROM ops_realm_grants
				WHERE operator_id = $1 AND realm_id = $2`, id, realmID).Scan(&inserted); err != nil {
				return opsOperator{}, err
			}
			if inserted == 0 {
				return opsOperator{}, apiError{Status: 404, Code: "realm_not_found", Message: "realm does not exist"}
			}
			granted = append(granted, realmID)
		}
	}
	if err := tx.Commit(); err != nil {
		return opsOperator{}, err
	}
	op := opsOperator{ID: id, Username: username, Role: role, Realms: granted, granted: make(map[string]bool)}
	for _, realmID := range granted {
		op.granted[realmID] = true
	}
	return op, nil
}

func (s *postgresStore) opsOperatorGrants(ctx context.Context, operatorID string) ([]string, map[string]bool, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT realm_id FROM ops_realm_grants
		WHERE operator_id = $1 ORDER BY realm_id`, operatorID)
	if err != nil {
		return nil, nil, err
	}
	defer rows.Close()
	realms := make([]string, 0, 4)
	granted := make(map[string]bool, 4)
	for rows.Next() {
		var realmID string
		if err := rows.Scan(&realmID); err != nil {
			return nil, nil, err
		}
		realms = append(realms, realmID)
		granted[realmID] = true
	}
	return realms, granted, rows.Err()
}

func (s *postgresStore) opsCredentials(ctx context.Context, username string) (opsOperator, []byte, []byte, int, error) {
	var op opsOperator
	var hash, salt []byte
	var iterations int
	err := s.db.QueryRowContext(ctx, `SELECT operator_id::text, username, role, password_hash, password_salt, password_iterations
		FROM ops_accounts WHERE username_key = $1`, strings.ToLower(username)).
		Scan(&op.ID, &op.Username, &op.Role, &hash, &salt, &iterations)
	if errors.Is(err, sql.ErrNoRows) {
		return opsOperator{}, nil, nil, 0, errAccountAbsent
	}
	if err != nil {
		return opsOperator{}, nil, nil, 0, err
	}
	realms, granted, err := s.opsOperatorGrants(ctx, op.ID)
	if err != nil {
		return opsOperator{}, nil, nil, 0, err
	}
	op.Realms, op.granted = realms, granted
	return op, hash, salt, iterations, nil
}

func (s *postgresStore) createOpsSession(ctx context.Context, tokenHash []byte, operatorID string, expiresAt time.Time) error {
	_, err := s.db.ExecContext(ctx, `INSERT INTO ops_sessions (token_hash, operator_id, expires_at)
		VALUES ($1, $2, $3)`, tokenHash, operatorID, expiresAt)
	return err
}

func (s *postgresStore) opsSession(ctx context.Context, tokenHash []byte) (opsOperator, error) {
	var op opsOperator
	err := s.db.QueryRowContext(ctx, `SELECT a.operator_id::text, a.username, a.role
		FROM ops_sessions s JOIN ops_accounts a ON a.operator_id = s.operator_id
		WHERE s.token_hash = $1 AND s.expires_at > now()`, tokenHash).
		Scan(&op.ID, &op.Username, &op.Role)
	if errors.Is(err, sql.ErrNoRows) {
		return opsOperator{}, errOpsUnauthorized
	}
	if err != nil {
		return opsOperator{}, err
	}
	realms, granted, err := s.opsOperatorGrants(ctx, op.ID)
	if err != nil {
		return opsOperator{}, err
	}
	op.Realms, op.granted = realms, granted
	return op, nil
}

func (s *postgresStore) revokeOpsSession(ctx context.Context, tokenHash []byte) error {
	_, err := s.db.ExecContext(ctx, `DELETE FROM ops_sessions WHERE token_hash = $1`, tokenHash)
	return err
}

func (s *postgresStore) opsAvailableRealms(ctx context.Context, op opsOperator) ([]realmRecord, error) {
	all, err := s.listRealms(ctx)
	if err != nil {
		return nil, err
	}
	if op.Role == opsRoleAdmin {
		return all, nil
	}
	filtered := make([]realmRecord, 0, len(op.Realms))
	for _, record := range all {
		if op.granted[record.ID] {
			filtered = append(filtered, record)
		}
	}
	return filtered, nil
}

type opsAnnouncementRecord struct {
	ID        string    `json:"id"`
	RealmID   string    `json:"realm_id"`
	Text      string    `json:"text"`
	Kind      string    `json:"kind"`
	Status    string    `json:"status"`
	CreatedAt time.Time `json:"created_at"`
	ExpiresAt time.Time `json:"expires_at"`
}

func (s *postgresStore) opsAnnouncements(ctx context.Context, realmID string, now time.Time) ([]opsAnnouncementRecord, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT announcement_id::text, realm_id, text, kind, status, created_at, expires_at
		FROM announcements WHERE realm_id = $1 AND status = 'active' AND expires_at > $2
		ORDER BY created_at DESC, announcement_id DESC LIMIT 10`, realmID, now)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	records := make([]opsAnnouncementRecord, 0, 4)
	for rows.Next() {
		var record opsAnnouncementRecord
		if err := rows.Scan(&record.ID, &record.RealmID, &record.Text, &record.Kind, &record.Status,
			&record.CreatedAt, &record.ExpiresAt); err != nil {
			return nil, err
		}
		records = append(records, record)
	}
	return records, rows.Err()
}

type opsEventRecord struct {
	EventID  string    `json:"event_id"`
	RealmID  string    `json:"realm_id"`
	Status   string    `json:"status"`
	StartsAt time.Time `json:"starts_at"`
	EndsAt   time.Time `json:"ends_at"`
	Revision int64     `json:"revision"`
	Active   bool      `json:"active"`
}

func (s *postgresStore) opsRealmEvents(ctx context.Context, realmID string, now time.Time) ([]opsEventRecord, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT event_id, realm_id, status, starts_at, ends_at, revision
		FROM realm_events WHERE realm_id = $1 ORDER BY event_id`, realmID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	records := make([]opsEventRecord, 0, 4)
	for rows.Next() {
		var record opsEventRecord
		if err := rows.Scan(&record.EventID, &record.RealmID, &record.Status, &record.StartsAt,
			&record.EndsAt, &record.Revision); err != nil {
			return nil, err
		}
		record.Active = record.Status == "active" && record.EndsAt.After(now)
		records = append(records, record)
	}
	return records, rows.Err()
}

type opsAuditRecord struct {
	ID               int64           `json:"id"`
	OperatorID       string          `json:"operator_id"`
	OperatorUsername string          `json:"operator_username"`
	Action           string          `json:"action"`
	TargetID         string          `json:"target_id"`
	RequestID        string          `json:"request_id"`
	Detail           json.RawMessage `json:"detail,omitempty"`
	CreatedAt        time.Time       `json:"created_at"`
}

func (s *postgresStore) listOpsAudit(ctx context.Context, realmID string, limit int) ([]opsAuditRecord, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT audit_id, operator_id::text, operator_username, action, target_id,
		request_id, detail, created_at FROM ops_audit WHERE realm_id = $1
		ORDER BY created_at DESC, audit_id DESC LIMIT $2`, realmID, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	records := make([]opsAuditRecord, 0, limit)
	for rows.Next() {
		var record opsAuditRecord
		var detail []byte
		if err := rows.Scan(&record.ID, &record.OperatorID, &record.OperatorUsername, &record.Action,
			&record.TargetID, &record.RequestID, &detail, &record.CreatedAt); err != nil {
			return nil, err
		}
		if len(detail) > 0 {
			record.Detail = append(json.RawMessage(nil), detail...)
		}
		records = append(records, record)
	}
	return records, rows.Err()
}

type opsSettlementRecord struct {
	SettlementID string          `json:"settlement_id"`
	MapID        string          `json:"map_id"`
	InstanceSlot int             `json:"instance_slot"`
	Kind         string          `json:"kind"`
	SubjectID    string          `json:"subject_id"`
	TargetID     string          `json:"target_id"`
	WinnerID     string          `json:"winner_id"`
	LoserID      string          `json:"loser_id"`
	DropID       string          `json:"drop_id"`
	ItemID       string          `json:"item_id"`
	Detail       json.RawMessage `json:"detail,omitempty"`
	CreatedAt    time.Time       `json:"created_at"`
}

func (s *postgresStore) listSettlements(ctx context.Context, realmID, kind string, limit int) ([]opsSettlementRecord, error) {
	query := `SELECT settlement_id, map_id, instance_slot, kind, subject_id, target_id, winner_id,
		loser_id, drop_id, item_id, detail, created_at FROM settlement_audit WHERE realm_id = $1`
	args := []any{realmID}
	if kind != "" {
		query += ` AND kind = $2`
		args = append(args, kind)
	}
	query += fmt.Sprintf(` ORDER BY created_at DESC, settlement_id DESC LIMIT $%d`, len(args)+1)
	args = append(args, limit)
	rows, err := s.db.QueryContext(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	records := make([]opsSettlementRecord, 0, limit)
	for rows.Next() {
		var record opsSettlementRecord
		var detail []byte
		if err := rows.Scan(&record.SettlementID, &record.MapID, &record.InstanceSlot, &record.Kind,
			&record.SubjectID, &record.TargetID, &record.WinnerID, &record.LoserID, &record.DropID,
			&record.ItemID, &detail, &record.CreatedAt); err != nil {
			return nil, err
		}
		if len(detail) > 0 {
			record.Detail = append(json.RawMessage(nil), detail...)
		}
		records = append(records, record)
	}
	return records, rows.Err()
}

func getRealmForOpsTx(ctx context.Context, tx *sql.Tx, realmID string) (realmRecord, error) {
	record, err := scanRealm(tx.QueryRowContext(ctx,
		`SELECT `+realmColumns+` FROM realms WHERE realm_id = $1 FOR UPDATE`, realmID))
	if errors.Is(err, sql.ErrNoRows) {
		return realmRecord{}, apiError{Status: 404, Code: "realm_not_found", Message: "realm does not exist"}
	}
	return record, err
}

func insertOpsAuditTx(ctx context.Context, tx *sql.Tx, op opsOperator, realmID, action, targetID, requestID string, detail any) error {
	detailArg, err := jsonParameter(detail)
	if err != nil {
		return err
	}
	_, err = tx.ExecContext(ctx, `INSERT INTO ops_audit
		(realm_id, operator_id, operator_username, action, target_id, request_id, detail)
		VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb)`,
		realmID, op.ID, op.Username, action, targetID, requestID, detailArg)
	return err
}

// applyOpsRequest runs one audited operations mutation inside a transaction
// holding the realm row lock. The request key is recorded atomically with the
// mutation and its audit row so retries after a lost response or rolled back
// failure either replay the committed result or execute exactly once.
func (s *postgresStore) applyOpsRequest(ctx context.Context, op opsOperator, realmID, requestID, action,
	payloadHash string, mutate func(tx *sql.Tx, realm realmRecord) (map[string]any, error)) (map[string]any, bool, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return nil, false, err
	}
	defer tx.Rollback()
	realm, err := getRealmForOpsTx(ctx, tx, realmID)
	if err != nil {
		return nil, false, err
	}
	result, err := tx.ExecContext(ctx, `INSERT INTO ops_requests
		(operator_id, request_id, realm_id, action, payload_hash, result)
		VALUES ($1, $2, $3, $4, $5, '{}'::jsonb)
		ON CONFLICT (operator_id, request_id) DO NOTHING`,
		op.ID, requestID, realmID, action, payloadHash)
	if err != nil {
		return nil, false, err
	}
	inserted, err := result.RowsAffected()
	if err != nil {
		return nil, false, err
	}
	if inserted == 0 {
		var storedHash string
		var raw []byte
		if err := tx.QueryRowContext(ctx, `SELECT payload_hash, result FROM ops_requests
			WHERE operator_id = $1 AND request_id = $2`, op.ID, requestID).Scan(&storedHash, &raw); err != nil {
			return nil, false, err
		}
		if storedHash != payloadHash {
			return nil, false, apiError{Status: 409, Code: "request_reused",
				Message: "request_id was already used for a different operation"}
		}
		var replayed map[string]any
		if err := json.Unmarshal(raw, &replayed); err != nil {
			return nil, false, err
		}
		if replayed == nil {
			replayed = map[string]any{}
		}
		replayed["replayed"] = true
		if err := tx.Commit(); err != nil {
			return nil, false, err
		}
		return replayed, true, nil
	}
	stored, err := mutate(tx, realm)
	if err != nil {
		return nil, false, err
	}
	stored["replayed"] = false
	raw, err := json.Marshal(stored)
	if err != nil {
		return nil, false, err
	}
	if _, err := tx.ExecContext(ctx, `UPDATE ops_requests SET result = $3::jsonb
		WHERE operator_id = $1 AND request_id = $2`, op.ID, requestID, string(raw)); err != nil {
		return nil, false, err
	}
	if err := tx.Commit(); err != nil {
		return nil, false, err
	}
	return stored, false, nil
}

func formatOpsTime(value time.Time) string {
	return value.UTC().Format(time.RFC3339Nano)
}

func (s *postgresStore) publishAnnouncement(ctx context.Context, op opsOperator, realmID, requestID, payloadHash,
	text, kind string, durationSeconds int) (map[string]any, bool, error) {
	return s.applyOpsRequest(ctx, op, realmID, requestID, "announcement.publish", payloadHash,
		func(tx *sql.Tx, _ realmRecord) (map[string]any, error) {
			var active int
			if err := tx.QueryRowContext(ctx, `SELECT count(*) FROM announcements
				WHERE realm_id = $1 AND status = 'active' AND expires_at > now()`, realmID).Scan(&active); err != nil {
				return nil, err
			}
			if active >= maxActiveAnnouncements {
				return nil, apiError{Status: 409, Code: "announcement_limit",
					Message: "realm already has the maximum number of active announcements"}
			}
			id := newUUID()
			now := time.Now().UTC()
			expiresAt := now.Add(time.Duration(durationSeconds) * time.Second)
			if _, err := tx.ExecContext(ctx, `INSERT INTO announcements
				(realm_id, announcement_id, text, kind, status, created_by, created_at, expires_at)
				VALUES ($1, $2, $3, $4, 'active', $5, $6, $7)`,
				realmID, id, text, kind, op.ID, now, expiresAt); err != nil {
				return nil, err
			}
			if err := insertOpsAuditTx(ctx, tx, op, realmID, "announcement.publish", id, requestID,
				map[string]any{"text": text, "kind": kind, "expires_at": formatOpsTime(expiresAt)}); err != nil {
				return nil, err
			}
			return map[string]any{"announcement": opsAnnouncementRecord{
				ID: id, RealmID: realmID, Text: text, Kind: kind, Status: "active",
				CreatedAt: now, ExpiresAt: expiresAt,
			}}, nil
		})
}

func (s *postgresStore) revokeAnnouncement(ctx context.Context, op opsOperator, realmID, announcementID, requestID,
	payloadHash string) (map[string]any, bool, error) {
	return s.applyOpsRequest(ctx, op, realmID, requestID, "announcement.revoke", payloadHash,
		func(tx *sql.Tx, _ realmRecord) (map[string]any, error) {
			var text, kind, status string
			var createdAt, expiresAt time.Time
			err := tx.QueryRowContext(ctx, `SELECT text, kind, status, created_at, expires_at FROM announcements
				WHERE realm_id = $1 AND announcement_id = $2 FOR UPDATE`, realmID, announcementID).
				Scan(&text, &kind, &status, &createdAt, &expiresAt)
			if errors.Is(err, sql.ErrNoRows) {
				return nil, apiError{Status: 404, Code: "announcement_not_found", Message: "announcement does not exist"}
			}
			if err != nil {
				return nil, err
			}
			if status != "active" {
				return nil, apiError{Status: 409, Code: "announcement_revoked", Message: "announcement is already revoked"}
			}
			now := time.Now().UTC()
			if _, err := tx.ExecContext(ctx, `UPDATE announcements
				SET status = 'revoked', revoked_at = $3, revoked_by = $4
				WHERE realm_id = $1 AND announcement_id = $2`, realmID, announcementID, now, op.ID); err != nil {
				return nil, err
			}
			if err := insertOpsAuditTx(ctx, tx, op, realmID, "announcement.revoke", announcementID, requestID,
				map[string]any{"text": text, "kind": kind}); err != nil {
				return nil, err
			}
			return map[string]any{"announcement": map[string]any{
				"id": announcementID, "realm_id": realmID, "text": text, "kind": kind,
				"status": "revoked", "created_at": formatOpsTime(createdAt),
				"expires_at": formatOpsTime(expiresAt), "revoked_at": formatOpsTime(now),
			}}, nil
		})
}

func (s *postgresStore) startRealmEvent(ctx context.Context, op opsOperator, realmID, eventID, requestID,
	payloadHash string, rules eventRules, durationSeconds int) (map[string]any, bool, error) {
	return s.applyOpsRequest(ctx, op, realmID, requestID, "event.start", payloadHash,
		func(tx *sql.Tx, _ realmRecord) (map[string]any, error) {
			now := time.Now().UTC()
			endsAt := now.Add(time.Duration(durationSeconds) * time.Second)
			var status string
			var existingEnds time.Time
			var revision int64
			err := tx.QueryRowContext(ctx, `SELECT status, ends_at, revision FROM realm_events
				WHERE realm_id = $1 AND event_id = $2 FOR UPDATE`, realmID, eventID).
				Scan(&status, &existingEnds, &revision)
			switch {
			case errors.Is(err, sql.ErrNoRows):
				revision = 1
				_, err = tx.ExecContext(ctx, `INSERT INTO realm_events
					(realm_id, event_id, status, starts_at, ends_at, updated_by, updated_at, revision)
					VALUES ($1, $2, 'active', $3, $4, $5, $3, 1)`,
					realmID, eventID, now, endsAt, op.ID)
			case err != nil:
				return nil, err
			case status == "active" && existingEnds.After(now):
				return nil, apiError{Status: 409, Code: "event_active", Message: "event is already active in this realm"}
			default:
				revision++
				_, err = tx.ExecContext(ctx, `UPDATE realm_events
					SET status = 'active', starts_at = $3, ends_at = $4, updated_by = $5, updated_at = $3,
					    revision = revision + 1
					WHERE realm_id = $1 AND event_id = $2`, realmID, eventID, now, endsAt, op.ID)
			}
			if err != nil {
				return nil, err
			}
			if err := insertOpsAuditTx(ctx, tx, op, realmID, "event.start", eventID, requestID, map[string]any{
				"display_name": rules.DisplayName, "duration_s": durationSeconds,
				"starts_at": formatOpsTime(now), "ends_at": formatOpsTime(endsAt),
			}); err != nil {
				return nil, err
			}
			return map[string]any{"event": map[string]any{
				"id": eventID, "realm_id": realmID, "display_name": rules.DisplayName,
				"status": "active", "starts_at": formatOpsTime(now), "ends_at": formatOpsTime(endsAt),
				"duration_s": durationSeconds, "revision": revision,
			}}, nil
		})
}

func (s *postgresStore) stopRealmEvent(ctx context.Context, op opsOperator, realmID, eventID, requestID,
	payloadHash string, rules eventRules) (map[string]any, bool, error) {
	return s.applyOpsRequest(ctx, op, realmID, requestID, "event.stop", payloadHash,
		func(tx *sql.Tx, _ realmRecord) (map[string]any, error) {
			now := time.Now().UTC()
			var status string
			var startsAt, endsAt time.Time
			var revision int64
			err := tx.QueryRowContext(ctx, `SELECT status, starts_at, ends_at, revision FROM realm_events
				WHERE realm_id = $1 AND event_id = $2 FOR UPDATE`, realmID, eventID).
				Scan(&status, &startsAt, &endsAt, &revision)
			if errors.Is(err, sql.ErrNoRows) {
				return nil, apiError{Status: 409, Code: "event_inactive", Message: "event is not active in this realm"}
			}
			if err != nil {
				return nil, err
			}
			if status != "active" || !endsAt.After(now) {
				return nil, apiError{Status: 409, Code: "event_inactive", Message: "event is not active in this realm"}
			}
			revision++
			if _, err := tx.ExecContext(ctx, `UPDATE realm_events
				SET status = 'stopped', updated_by = $3, updated_at = $4, revision = revision + 1
				WHERE realm_id = $1 AND event_id = $2`, realmID, eventID, op.ID, now); err != nil {
				return nil, err
			}
			if err := insertOpsAuditTx(ctx, tx, op, realmID, "event.stop", eventID, requestID, map[string]any{
				"display_name": rules.DisplayName, "starts_at": formatOpsTime(startsAt), "ends_at": formatOpsTime(endsAt),
			}); err != nil {
				return nil, err
			}
			return map[string]any{"event": map[string]any{
				"id": eventID, "realm_id": realmID, "display_name": rules.DisplayName,
				"status": "stopped", "starts_at": formatOpsTime(startsAt), "ends_at": formatOpsTime(endsAt),
				"revision": revision, "stopped_at": formatOpsTime(now),
			}}, nil
		})
}

func (s *postgresStore) setRealmStatus(ctx context.Context, op opsOperator, realmID, status, requestID,
	payloadHash string) (map[string]any, bool, error) {
	return s.applyOpsRequest(ctx, op, realmID, requestID, "realm.status", payloadHash,
		func(tx *sql.Tx, realm realmRecord) (map[string]any, error) {
			if _, err := tx.ExecContext(ctx, `UPDATE realms SET status = $2, updated_at = now()
				WHERE realm_id = $1`, realmID, status); err != nil {
				return nil, err
			}
			if err := insertOpsAuditTx(ctx, tx, op, realmID, "realm.status", realmID, requestID,
				map[string]any{"from": realm.Status, "to": status}); err != nil {
				return nil, err
			}
			return map[string]any{
				"realm":           map[string]any{"id": realmID, "status": status},
				"previous_status": realm.Status,
			}, nil
		})
}

// watchRealmFeed polls announcements and event windows off the world tick and
// applies them to every map instance in the hub command queue.
func (h *realmHub) watchRealmFeed(ctx context.Context, store *postgresStore) <-chan struct{} {
	done := make(chan struct{})
	if h == nil || store == nil {
		close(done)
		return done
	}
	go func() {
		defer close(done)
		ticker := time.NewTicker(realmFeedInterval)
		defer ticker.Stop()
		var lastLog time.Time
		poll := func() {
			if ctx.Err() != nil {
				return
			}
			fetchCtx, cancel := context.WithTimeout(ctx, 2*time.Second)
			feed, err := store.loadRealmFeed(fetchCtx)
			cancel()
			if err != nil {
				if ctx.Err() == nil && time.Since(lastLog) > 5*time.Second {
					lastLog = time.Now()
					fmt.Printf("realm feed poll failed: %v\n", err)
				}
				return
			}
			for _, endpoint := range h.endpoints {
				if endpoint == nil {
					continue
				}
				apply := func(state *instance) {
					state.applyRealmFeed(feed, time.Now())
				}
				select {
				case endpoint.commands <- apply:
				default:
				}
			}
		}
		poll()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				poll()
			}
		}
	}()
	return done
}
