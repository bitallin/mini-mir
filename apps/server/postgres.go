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
	"time"

	_ "github.com/jackc/pgx/v5/stdlib"
)

//go:embed migrations/001_characters.sql
var initialSchema string

//go:embed migrations/002_combat.sql
var combatSchema string

const databaseSchemaVersion = 2

var (
	errExpiredSession = errors.New("unknown resume token")
	errStaleRevision  = errors.New("stale checkpoint revision")
	errOperationReuse = errors.New("checkpoint operation ID reused with different data")
	errWorldFenced    = errors.New("world ownership has changed")
)

type storedPlayer struct {
	position
	revision int64
	Combat   *playerCombatState
}

type checkpoint struct {
	token            string
	characterID      string
	operationID      string
	expectedRevision int64
	position         position
	fighterVersion   uint64
	combat           *playerCombatState
	mapVersion       uint64
	mapCombat        *mapCombatState
}

type checkpointResult struct {
	checkpoint
	revision int64
	err      error
}

type postgresStore struct {
	db    *sql.DB
	lock  *sql.Conn
	epoch int64
	mapID string
}

func openPostgres(ctx context.Context, url string) (*postgresStore, error) {
	return openPostgresForMap(ctx, url, testMap)
}

func openPostgresForMap(ctx context.Context, url, mapID string) (*postgresStore, error) {
	db, err := sql.Open("pgx", url)
	if err != nil {
		return nil, err
	}
	store := &postgresStore{db: db, mapID: mapID}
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
		"mini-legend:"+testRealm+":"+mapID).Scan(&acquired); err != nil {
		return nil, fmt.Errorf("acquire world lock: %w", err)
	}
	if !acquired {
		return nil, errors.New("another server owns the realm and map")
	}
	if err := store.migrate(ctx); err != nil {
		return nil, fmt.Errorf("migrate PostgreSQL: %w", err)
	}
	if err := db.QueryRowContext(ctx, `INSERT INTO world_ownership(realm_id, map_id, epoch)
		VALUES ($1, $2, 1)
		ON CONFLICT (realm_id, map_id) DO UPDATE SET epoch = world_ownership.epoch + 1
		RETURNING epoch`, testRealm, mapID).Scan(&store.epoch); err != nil {
		return nil, fmt.Errorf("establish world ownership: %w", err)
	}
	ok = true
	return store, nil
}

func (s *postgresStore) Close() {
	if s.lock != nil {
		ctx, cancel := context.WithTimeout(context.Background(), time.Second)
		_, _ = s.lock.ExecContext(ctx, "SELECT pg_advisory_unlock(hashtextextended($1, 0))", "mini-legend:"+testRealm+":"+s.mapID)
		cancel()
		s.lock.Close()
	}
	s.db.Close()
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
	}{{1, initialSchema}, {2, combatSchema}}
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
		(realm_id, character_id, resume_token_hash, map_id, position_x, position_z)
		VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (resume_token_hash) DO NOTHING
		RETURNING character_id, position_x, position_z, revision`,
		testRealm, spawn.ID, digest[:], s.mapID, spawn.X, spawn.Z).
		Scan(&result.ID, &result.X, &result.Z, &result.revision)
	if errors.Is(err, sql.ErrNoRows) {
		err = tx.QueryRowContext(ctx, `SELECT character_id, position_x, position_z, revision
			FROM characters WHERE realm_id = $1 AND map_id = $2 AND resume_token_hash = $3`,
			testRealm, s.mapID, digest[:]).Scan(&result.ID, &result.X, &result.Z, &result.revision)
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
	var rawCombat []byte
	err := s.db.QueryRowContext(ctx, `SELECT character_id, position_x, position_z, revision, combat_state
		FROM characters WHERE realm_id = $1 AND map_id = $2 AND resume_token_hash = $3`,
		testRealm, s.mapID, digest[:]).Scan(&player.ID, &player.X, &player.Z, &player.revision, &rawCombat)
	if errors.Is(err, sql.ErrNoRows) {
		return storedPlayer{}, errExpiredSession
	}
	if err != nil {
		return storedPlayer{}, err
	}
	if len(rawCombat) > 0 {
		var combat playerCombatState
		if err := json.Unmarshal(rawCombat, &combat); err != nil {
			return storedPlayer{}, fmt.Errorf("decode player combat state: %w", err)
		}
		player.Combat = &combat
	}
	return player, nil
}

func (s *postgresStore) loadMapCombat(ctx context.Context) (*mapCombatState, error) {
	var raw []byte
	err := s.db.QueryRowContext(ctx, `SELECT state FROM world_combat_state
		WHERE realm_id = $1 AND map_id = $2`, testRealm, s.mapID).Scan(&raw)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var state mapCombatState
	if err := json.Unmarshal(raw, &state); err != nil {
		return nil, fmt.Errorf("decode world combat state: %w", err)
	}
	return &state, nil
}

func jsonParameter(value any) (any, error) {
	if value == nil {
		return nil, nil
	}
	raw, err := json.Marshal(value)
	if err != nil {
		return nil, err
	}
	return string(raw), nil
}

// save applies a checkpoint, its idempotency record and the shared map combat
// state in one fenced transaction.
func (s *postgresStore) save(ctx context.Context, point checkpoint) (int64, error) {
	combatArg, err := jsonParameter(point.combat)
	if err != nil {
		return 0, err
	}
	mapArg, err := jsonParameter(point.mapCombat)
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
	if err := tx.QueryRowContext(ctx, `SELECT revision FROM characters
		WHERE realm_id = $1 AND character_id = $2 FOR UPDATE`,
		testRealm, point.characterID).Scan(&current); err != nil {
		return 0, err
	}

	var expected, committed int64
	var x, z float64
	var sameCombat bool
	err = tx.QueryRowContext(ctx, `SELECT expected_revision, position_x, position_z, committed_revision,
		(combat_state IS NOT DISTINCT FROM $4::jsonb)
		FROM position_checkpoints WHERE realm_id = $1 AND character_id = $2 AND operation_id = $3`,
		testRealm, point.characterID, point.operationID, combatArg).Scan(&expected, &x, &z, &committed, &sameCombat)
	if err == nil {
		if expected != point.expectedRevision || x != point.position.X || z != point.position.Z || !sameCombat {
			return 0, errOperationReuse
		}
		return committed, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return 0, err
	}
	if current != point.expectedRevision {
		return 0, errStaleRevision
	}
	committed = current + 1
	if _, err := tx.ExecContext(ctx, `UPDATE characters
		SET position_x = $3, position_z = $4, combat_state = $5::jsonb, revision = $6, updated_at = now()
		WHERE realm_id = $1 AND character_id = $2`,
		testRealm, point.characterID, point.position.X, point.position.Z, combatArg, committed); err != nil {
		return 0, err
	}
	if _, err := tx.ExecContext(ctx, `INSERT INTO position_checkpoints
		(realm_id, character_id, operation_id, expected_revision, position_x, position_z, committed_revision, combat_state)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8::jsonb)`,
		testRealm, point.characterID, point.operationID, point.expectedRevision,
		point.position.X, point.position.Z, committed, combatArg); err != nil {
		return 0, err
	}
	if mapArg != nil {
		if _, err := tx.ExecContext(ctx, `INSERT INTO world_combat_state(realm_id, map_id, state, updated_at)
			VALUES ($1, $2, $3::jsonb, now())
			ON CONFLICT (realm_id, map_id) DO UPDATE SET state = EXCLUDED.state, updated_at = now()`,
			testRealm, s.mapID, mapArg); err != nil {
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
		WHERE realm_id = $1 AND map_id = $2 FOR SHARE`, testRealm, s.mapID).Scan(&epoch); err != nil {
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
