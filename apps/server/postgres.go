package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"reflect"
	"strings"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	_ "github.com/jackc/pgx/v5/stdlib"
)

//go:embed migrations/001_characters.sql
var initialSchema string

//go:embed migrations/002_combat.sql
var combatSchema string

//go:embed migrations/003_growth.sql
var growthSchema string

//go:embed migrations/004_accounts.sql
var accountsSchema string

//go:embed migrations/005_quests.sql
var questSchema string

//go:embed migrations/006_pickup_claims_slot.sql
var pickupSlotSchema string

//go:embed migrations/007_maps_audit.sql
var mapsAuditSchema string

//go:embed migrations/008_realms_ops.sql
var realmsOpsSchema string

//go:embed migrations/009_bodies.sql
var bodiesSchema string

const databaseSchemaVersion = 9

var (
	errExpiredSession = errors.New("unknown resume token")
	errStaleRevision  = errors.New("stale checkpoint revision")
	errOperationReuse = errors.New("checkpoint operation ID reused with different data")
	errWorldFenced    = errors.New("world ownership has changed")
	errPickupClaimed  = errors.New("drop was already claimed or request reused")
)

type storedPlayer struct {
	position
	revision int64
	Name     string
	Body     string
	MapID    string
	Combat   *playerCombatState
	Progress *playerProgressState
	Quests   *questProgressState
}

type pickupClaim struct {
	RequestID string `json:"request_id"`
	DropID    string `json:"drop_id"`
	Item      string `json:"item"`
}

type settlementAudit struct {
	SettlementID string         `json:"settlement_id"`
	Kind         string         `json:"kind"`
	SubjectID    string         `json:"subject_id"`
	TargetID     string         `json:"target_id,omitempty"`
	WinnerID     string         `json:"winner_id,omitempty"`
	LoserID      string         `json:"loser_id,omitempty"`
	DropID       string         `json:"drop_id,omitempty"`
	ItemID       string         `json:"item_id,omitempty"`
	Detail       map[string]any `json:"detail,omitempty"`
}

type portalTransfer struct {
	SettlementID string
	PortalID     string
	TargetMapID  string
	X            float64
	Z            float64
	Mode         string
	WaypointID   string
}

type checkpoint struct {
	token            string
	characterID      string
	operationID      string
	expectedRevision int64
	position         position
	fighterVersion   uint64
	combat           *playerCombatState
	progress         *playerProgressState
	quests           *questProgressState
	questsVersion    uint64
	dropsVersion     uint64
	drops            *mapGrowthState
	pickup           *pickupClaim
	mapVersion       uint64
	mapCombat        *mapCombatState
	transfer         *portalTransfer
	audits           []settlementAudit
}

type checkpointResult struct {
	checkpoint
	revision int64
	err      error
}

type postgresStore struct {
	db      *sql.DB
	lock    *sql.Conn
	epoch   int64
	realmID string
	mapID   string
	slot    int
}

func openPostgres(ctx context.Context, url string) (*postgresStore, error) {
	return openPostgresForMap(ctx, url, testMap)
}

func openPostgresForMap(ctx context.Context, url, mapID string) (*postgresStore, error) {
	return openPostgresForMapSlot(ctx, url, testRealm, mapID, 0)
}

func openPostgresForMapSlot(ctx context.Context, url, realmID, mapID string, slot int) (*postgresStore, error) {
	if realmID == "" {
		realmID = testRealm
	}
	if slot < 0 {
		return nil, fmt.Errorf("invalid instance slot %d", slot)
	}
	db, err := sql.Open("pgx", url)
	if err != nil {
		return nil, err
	}
	store := &postgresStore{db: db, realmID: realmID, mapID: mapID, slot: slot}
	ok := false
	defer func() {
		if !ok {
			store.Close()
		}
	}()

	db.SetMaxOpenConns(6)
	if err := db.PingContext(ctx); err != nil {
		return nil, fmt.Errorf("connect PostgreSQL: %w", err)
	}
	store.lock, err = db.Conn(ctx)
	if err != nil {
		return nil, err
	}
	var acquired bool
	if err := store.lock.QueryRowContext(ctx,
		"SELECT pg_try_advisory_lock(hashtextextended($1, 0))",
		store.lockName()).Scan(&acquired); err != nil {
		return nil, fmt.Errorf("acquire world lock: %w", err)
	}
	if !acquired {
		return nil, errors.New("another server owns the realm and map")
	}
	if err := store.migrate(ctx); err != nil {
		return nil, fmt.Errorf("migrate PostgreSQL: %w", err)
	}
	if err := db.QueryRowContext(ctx, `INSERT INTO world_ownership(realm_id, map_id, instance_slot, epoch)
		VALUES ($1, $2, $3, 1)
		ON CONFLICT (realm_id, map_id, instance_slot) DO UPDATE SET epoch = world_ownership.epoch + 1
		RETURNING epoch`, realmID, mapID, slot).Scan(&store.epoch); err != nil {
		return nil, fmt.Errorf("establish world ownership: %w", err)
	}
	ok = true
	return store, nil
}

func (s *postgresStore) Close() {
	if s.lock != nil {
		ctx, cancel := context.WithTimeout(context.Background(), time.Second)
		_, _ = s.lock.ExecContext(ctx, "SELECT pg_advisory_unlock(hashtextextended($1, 0))", s.lockName())
		cancel()
		s.lock.Close()
	}
	s.db.Close()
}

func (s *postgresStore) lockName() string {
	return fmt.Sprintf("mini-legend:%s:%s:%d", s.realmID, s.mapID, s.slot)
}

func (s *postgresStore) migrate(ctx context.Context) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if _, err := tx.ExecContext(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", "mini-legend:schema"); err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, `CREATE TABLE IF NOT EXISTS schema_migrations
		(version INTEGER PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT now())`); err != nil {
		return err
	}
	var latest int
	if err := tx.QueryRowContext(ctx, "SELECT COALESCE(MAX(version), 0) FROM schema_migrations").Scan(&latest); err != nil {
		return err
	}
	if latest > databaseSchemaVersion {
		return fmt.Errorf("database schema version %d is newer than this server", latest)
	}
	migrations := []struct {
		version int
		schema  string
	}{{1, initialSchema}, {2, combatSchema}, {3, growthSchema}, {4, accountsSchema}, {5, questSchema}, {6, pickupSlotSchema}, {7, mapsAuditSchema}, {8, realmsOpsSchema}, {9, bodiesSchema}}
	for _, migration := range migrations {
		if latest >= migration.version {
			continue
		}
		if _, err := tx.ExecContext(ctx, migration.schema); err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, "INSERT INTO schema_migrations(version) VALUES ($1)", migration.version); err != nil {
			return err
		}
		latest = migration.version
	}
	return tx.Commit()
}

func (s *postgresStore) create(ctx context.Context, token string, spawn position) (storedPlayer, error) {
	digest := sha256.Sum256([]byte(token))
	spawn.ID = rand.Text()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return storedPlayer{}, err
	}
	defer tx.Rollback()
	if err := s.checkOwnership(ctx, tx); err != nil {
		return storedPlayer{}, err
	}
	var result storedPlayer
	err = tx.QueryRowContext(ctx, `INSERT INTO characters
		(realm_id, character_id, resume_token_hash, map_id, position_x, position_z, body)
		VALUES ($1, $2, $3, $4, $5, $6, 'male')
		ON CONFLICT (resume_token_hash) DO NOTHING
		RETURNING character_id, position_x, position_z, revision, body`,
		s.realmID, spawn.ID, digest[:], s.mapID, spawn.X, spawn.Z).
		Scan(&result.ID, &result.X, &result.Z, &result.revision, &result.Body)
	if errors.Is(err, sql.ErrNoRows) {
		err = tx.QueryRowContext(ctx, `SELECT character_id, position_x, position_z, revision, body
			FROM characters WHERE realm_id = $1 AND map_id = $2 AND resume_token_hash = $3`,
			s.realmID, s.mapID, digest[:]).Scan(&result.ID, &result.X, &result.Z, &result.revision, &result.Body)
	}
	if err != nil {
		return storedPlayer{}, err
	}
	if err := tx.Commit(); err != nil {
		return storedPlayer{}, err
	}
	return result, nil
}

func (s *postgresStore) load(ctx context.Context, token string) (storedPlayer, error) {
	digest := sha256.Sum256([]byte(token))
	var player storedPlayer
	var rawCombat, rawProgress, rawQuest []byte
	err := s.db.QueryRowContext(ctx, `SELECT character_id, position_x, position_z, revision, combat_state, progress_state, quest_state, COALESCE(body, 'male')
		FROM characters WHERE realm_id = $1 AND map_id = $2 AND resume_token_hash = $3`,
		s.realmID, s.mapID, digest[:]).Scan(&player.ID, &player.X, &player.Z, &player.revision, &rawCombat, &rawProgress, &rawQuest, &player.Body)
	if errors.Is(err, sql.ErrNoRows) {
		return storedPlayer{}, errExpiredSession
	}
	if err != nil {
		return storedPlayer{}, err
	}
	if err := decodeStoredPlayerState(&player, rawCombat, rawProgress, rawQuest); err != nil {
		return storedPlayer{}, err
	}
	return player, nil
}

func (s *postgresStore) loadMapDrops(ctx context.Context) (*mapGrowthState, error) {
	var raw []byte
	err := s.db.QueryRowContext(ctx, `SELECT state FROM world_drop_state
		WHERE realm_id = $1 AND map_id = $2 AND instance_slot = $3`, s.realmID, s.mapID, s.slot).Scan(&raw)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var state mapGrowthState
	present, err := decodeJSONColumn(raw, &state)
	if err != nil {
		return nil, fmt.Errorf("decode world drop state: %w", err)
	}
	if !present {
		return nil, nil
	}
	return &state, nil
}

func (s *postgresStore) loadMapCombat(ctx context.Context) (*mapCombatState, error) {
	var raw []byte
	err := s.db.QueryRowContext(ctx, `SELECT state FROM world_combat_state
		WHERE realm_id = $1 AND map_id = $2 AND instance_slot = $3`, s.realmID, s.mapID, s.slot).Scan(&raw)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var state mapCombatState
	present, err := decodeJSONColumn(raw, &state)
	if err != nil {
		return nil, fmt.Errorf("decode world combat state: %w", err)
	}
	if !present {
		return nil, nil
	}
	return &state, nil
}

func jsonParameter(value any) (any, error) {
	if value == nil {
		return nil, nil
	}
	// A typed nil pointer still implements any; marshal would turn it into the
	// JSON literal null instead of SQL NULL and later decode as a zero struct.
	if reflected := reflect.ValueOf(value); reflected.Kind() == reflect.Pointer && reflected.IsNil() {
		return nil, nil
	}
	raw, err := json.Marshal(value)
	if err != nil {
		return nil, err
	}
	return string(raw), nil
}

func decodeJSONColumn(raw []byte, out any) (bool, error) {
	trimmed := strings.TrimSpace(string(raw))
	if trimmed == "" || trimmed == "null" {
		return false, nil
	}
	if err := json.Unmarshal(raw, out); err != nil {
		return false, err
	}
	return true, nil
}

// save applies a checkpoint, its idempotency record, the shared map state and
// any pickup claim in one fenced transaction.
func (s *postgresStore) save(ctx context.Context, point checkpoint) (int64, error) {
	combatArg, err := jsonParameter(point.combat)
	if err != nil {
		return 0, err
	}
	progressArg, err := jsonParameter(point.progress)
	if err != nil {
		return 0, err
	}
	mapArg, err := jsonParameter(point.mapCombat)
	if err != nil {
		return 0, err
	}
	dropsArg, err := jsonParameter(point.drops)
	if err != nil {
		return 0, err
	}
	questArg, err := jsonParameter(point.quests)
	if err != nil {
		return 0, err
	}
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return 0, err
	}
	defer tx.Rollback()
	if err := s.checkOwnership(ctx, tx); err != nil {
		return 0, err
	}
	var current int64
	var currentMap string
	if err := tx.QueryRowContext(ctx, `SELECT revision, map_id FROM characters
		WHERE realm_id = $1 AND character_id = $2 FOR UPDATE`,
		s.realmID, point.characterID).Scan(&current, &currentMap); err != nil {
		return 0, err
	}
	checkpointMap := s.mapID
	positionX, positionZ := point.position.X, point.position.Z
	if point.transfer != nil {
		checkpointMap = point.transfer.TargetMapID
		positionX, positionZ = point.transfer.X, point.transfer.Z
	}

	var expected, committed int64
	var x, z float64
	var sameCombat, sameProgress, sameQuests, sameMap bool
	err = tx.QueryRowContext(ctx, `SELECT expected_revision, position_x, position_z, committed_revision,
		(combat_state IS NOT DISTINCT FROM $4::jsonb), (progress_state IS NOT DISTINCT FROM $5::jsonb),
		(quest_state IS NOT DISTINCT FROM $6::jsonb), (map_id IS NOT DISTINCT FROM $7)
		FROM position_checkpoints WHERE realm_id = $1 AND character_id = $2 AND operation_id = $3`,
		s.realmID, point.characterID, point.operationID, combatArg, progressArg, questArg, checkpointMap).
		Scan(&expected, &x, &z, &committed, &sameCombat, &sameProgress, &sameQuests, &sameMap)
	if err == nil {
		if expected != point.expectedRevision || x != positionX || z != positionZ ||
			!sameCombat || !sameProgress || !sameQuests || !sameMap {
			return 0, errOperationReuse
		}
		return committed, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return 0, err
	}
	if currentMap != s.mapID {
		return 0, errWorldFenced
	}
	if current != point.expectedRevision {
		return 0, errStaleRevision
	}
	committed = current + 1
	if point.pickup != nil {
		if _, err := tx.ExecContext(ctx, `INSERT INTO pickup_claims
			(realm_id, instance_slot, map_id, character_id, request_id, drop_id, item_id, committed_revision)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
			s.realmID, s.slot, s.mapID, point.characterID, point.pickup.RequestID, point.pickup.DropID,
			point.pickup.Item, committed); err != nil {
			var pgErr *pgconn.PgError
			if errors.As(err, &pgErr) && pgErr.Code == "23505" {
				return 0, errPickupClaimed
			}
			return 0, err
		}
	}
	if _, err := tx.ExecContext(ctx, `UPDATE characters
		SET map_id = $9, position_x = $3, position_z = $4, combat_state = $5::jsonb, progress_state = $6::jsonb,
		    quest_state = $7::jsonb, revision = $8, updated_at = now()
		WHERE realm_id = $1 AND character_id = $2`,
		s.realmID, point.characterID, positionX, positionZ, combatArg, progressArg, questArg, committed, checkpointMap); err != nil {
		return 0, err
	}
	if _, err := tx.ExecContext(ctx, `INSERT INTO position_checkpoints
		(realm_id, character_id, operation_id, expected_revision, map_id, position_x, position_z, committed_revision,
		 combat_state, progress_state, quest_state)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9::jsonb, $10::jsonb, $11::jsonb)`,
		s.realmID, point.characterID, point.operationID, point.expectedRevision, checkpointMap,
		positionX, positionZ, committed, combatArg, progressArg, questArg); err != nil {
		return 0, err
	}
	for _, audit := range point.audits {
		if audit.SettlementID == "" || audit.Kind == "" || audit.SubjectID == "" {
			return 0, fmt.Errorf("invalid settlement audit %q", audit.SettlementID)
		}
		detailArg, err := jsonParameter(audit.Detail)
		if err != nil {
			return 0, err
		}
		if _, err := tx.ExecContext(ctx, `INSERT INTO settlement_audit
			(realm_id, settlement_id, map_id, instance_slot, kind, subject_id, target_id, winner_id, loser_id, drop_id, item_id, detail)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12::jsonb)
			ON CONFLICT (realm_id, settlement_id) DO NOTHING`,
			s.realmID, audit.SettlementID, s.mapID, s.slot, audit.Kind, audit.SubjectID,
			audit.TargetID, audit.WinnerID, audit.LoserID, audit.DropID, audit.ItemID, detailArg); err != nil {
			return 0, err
		}
	}
	if mapArg != nil {
		if _, err := tx.ExecContext(ctx, `INSERT INTO world_combat_state(realm_id, map_id, instance_slot, state, updated_at)
			VALUES ($1, $2, $3, $4::jsonb, now())
			ON CONFLICT (realm_id, map_id, instance_slot) DO UPDATE SET state = EXCLUDED.state, updated_at = now()`,
			s.realmID, s.mapID, s.slot, mapArg); err != nil {
			return 0, err
		}
	}
	if dropsArg != nil {
		if _, err := tx.ExecContext(ctx, `INSERT INTO world_drop_state(realm_id, map_id, instance_slot, state, updated_at)
			VALUES ($1, $2, $3, $4::jsonb, now())
			ON CONFLICT (realm_id, map_id, instance_slot) DO UPDATE SET state = EXCLUDED.state, updated_at = now()`,
			s.realmID, s.mapID, s.slot, dropsArg); err != nil {
			return 0, err
		}
	}
	if err := tx.Commit(); err != nil {
		return 0, err
	}
	return committed, nil
}

func (s *postgresStore) checkOwnership(ctx context.Context, tx *sql.Tx) error {
	var epoch int64
	if err := tx.QueryRowContext(ctx, `SELECT epoch FROM world_ownership
		WHERE realm_id = $1 AND map_id = $2 AND instance_slot = $3 FOR SHARE`, s.realmID, s.mapID, s.slot).Scan(&epoch); err != nil {
		return err
	}
	if epoch != s.epoch {
		return errWorldFenced
	}
	return nil
}

func (s *postgresStore) watchLock(ctx context.Context, cancel context.CancelFunc) {
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			ping, stop := context.WithTimeout(ctx, 2*time.Second)
			err := s.lock.PingContext(ping)
			stop()
			if err != nil && ctx.Err() == nil {
				log.Printf("world database lock connection lost: %v", err)
				cancel()
				return
			}
		}
	}
}
