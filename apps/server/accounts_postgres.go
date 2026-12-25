package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
)

var (
	errUsernameTaken   = errors.New("username is already registered")
	errCharacterName   = errors.New("character name is already used in this realm")
	errCharacterLimit  = errors.New("account has reached the character limit")
	errCharacterAbsent = errors.New("character not found")
	errAccountAbsent   = errors.New("account not found")
	errTicketInvalid   = errors.New("world ticket is invalid or expired")
)

type accountRecord struct {
	ID       string
	Username string
}

type characterRecord struct {
	ID        string    `json:"id"`
	Name      string    `json:"name"`
	Body      string    `json:"body"`
	MapID     string    `json:"map_id"`
	Level     int       `json:"level"`
	CreatedAt time.Time `json:"created_at"`
}

type ticketInfo struct {
	AccountID     string
	CharacterID   string
	CharacterName string
}

func (s *postgresStore) createAccount(ctx context.Context, username string, hash, salt []byte, iterations int) (accountRecord, error) {
	id := newUUID()
	_, err := s.db.ExecContext(ctx, `INSERT INTO accounts
		(account_id, username, password_hash, password_salt, password_iterations)
		VALUES ($1, $2, $3, $4, $5)`, id, username, hash, salt, iterations)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			return accountRecord{}, errUsernameTaken
		}
		return accountRecord{}, err
	}
	return accountRecord{ID: id, Username: username}, nil
}

func (s *postgresStore) accountCredentials(ctx context.Context, username string) (accountRecord, []byte, []byte, int, error) {
	var account accountRecord
	var hash, salt []byte
	var iterations int
	err := s.db.QueryRowContext(ctx, `SELECT account_id, username, password_hash, password_salt, password_iterations
		FROM accounts WHERE lower(username) = lower($1)`, username).
		Scan(&account.ID, &account.Username, &hash, &salt, &iterations)
	if errors.Is(err, sql.ErrNoRows) {
		return accountRecord{}, nil, nil, 0, errAccountAbsent
	}
	if err != nil {
		return accountRecord{}, nil, nil, 0, err
	}
	return account, hash, salt, iterations, nil
}

func (s *postgresStore) createAccountSession(ctx context.Context, accountID string, tokenHash []byte, expiresAt time.Time) error {
	_, err := s.db.ExecContext(ctx, `INSERT INTO account_sessions (token_hash, account_id, expires_at)
		VALUES ($1, $2, $3)`, tokenHash, accountID, expiresAt)
	return err
}

func (s *postgresStore) sessionAccount(ctx context.Context, tokenHash []byte) (accountRecord, error) {
	var account accountRecord
	err := s.db.QueryRowContext(ctx, `SELECT a.account_id, a.username
		FROM account_sessions s JOIN accounts a ON a.account_id = s.account_id
		WHERE s.token_hash = $1 AND s.expires_at > now()`, tokenHash).
		Scan(&account.ID, &account.Username)
	if errors.Is(err, sql.ErrNoRows) {
		return accountRecord{}, errAccountAbsent
	}
	return account, err
}

func (s *postgresStore) revokeAccountSession(ctx context.Context, tokenHash []byte) error {
	_, err := s.db.ExecContext(ctx, `DELETE FROM account_sessions WHERE token_hash = $1`, tokenHash)
	return err
}

func (s *postgresStore) createCharacter(ctx context.Context, accountID, realmID, mapID, name, nameKey, characterID, body string, spawn position) (characterRecord, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return characterRecord{}, err
	}
	defer tx.Rollback()
	var locked string
	if err := tx.QueryRowContext(ctx, `SELECT account_id FROM accounts WHERE account_id = $1 FOR UPDATE`, accountID).Scan(&locked); err != nil {
		return characterRecord{}, err
	}
	var count int
	if err := tx.QueryRowContext(ctx, `SELECT count(*) FROM characters WHERE account_id = $1 AND realm_id = $2`,
		accountID, realmID).Scan(&count); err != nil {
		return characterRecord{}, err
	}
	if count >= maxCharactersPerAccount {
		return characterRecord{}, errCharacterLimit
	}
	body = normalizeBody(body)
	var createdAt time.Time
	err = tx.QueryRowContext(ctx, `INSERT INTO characters
		(realm_id, character_id, map_id, position_x, position_z, account_id, name, name_key, body)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING created_at`,
		realmID, characterID, mapID, spawn.X, spawn.Z, accountID, name, nameKey, body).Scan(&createdAt)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			if strings.Contains(pgErr.ConstraintName, "characters_realm_name") {
				return characterRecord{}, errCharacterName
			}
		}
		return characterRecord{}, err
	}
	if err := tx.Commit(); err != nil {
		return characterRecord{}, err
	}
	return characterRecord{ID: characterID, Name: name, Body: body, MapID: mapID, Level: 1, CreatedAt: createdAt.UTC()}, nil
}

func (s *postgresStore) listCharacters(ctx context.Context, accountID, realmID string) ([]characterRecord, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT character_id, COALESCE(name, ''), COALESCE(body, 'male'), map_id,
		COALESCE((progress_state->>'level')::int, 1), created_at
		FROM characters WHERE account_id = $1 AND realm_id = $2
		ORDER BY created_at, character_id`, accountID, realmID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	characters := make([]characterRecord, 0, 4)
	for rows.Next() {
		var item characterRecord
		if err := rows.Scan(&item.ID, &item.Name, &item.Body, &item.MapID, &item.Level, &item.CreatedAt); err != nil {
			return nil, err
		}
		characters = append(characters, item)
	}
	return characters, rows.Err()
}

func (s *postgresStore) createWorldTicket(ctx context.Context, ticketHash []byte, accountID, realmID, mapID, characterID string, slot int, expiresAt time.Time) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if err := s.checkOwnership(ctx, tx); err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, `DELETE FROM world_tickets WHERE expires_at < now() - interval '5 minutes'`); err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, `INSERT INTO world_tickets
		(ticket_hash, realm_id, map_id, instance_slot, account_id, character_id, expires_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7)`,
		ticketHash, realmID, mapID, slot, accountID, characterID, expiresAt); err != nil {
		return err
	}
	return tx.Commit()
}

// worldTicket checks a ticket against the realm/map/slot it was issued for.
// Tickets are short-lived bearer credentials and stay reusable for reconnect
// retries until expiry; the world still enforces one live connection per character.
func (s *postgresStore) worldTicket(ctx context.Context, ticketHash []byte, realmID, mapID string, slot int) (ticketInfo, error) {
	var info ticketInfo
	err := s.db.QueryRowContext(ctx, `SELECT t.account_id, t.character_id, COALESCE(c.name, '')
		FROM world_tickets t JOIN characters c
			ON c.realm_id = t.realm_id AND c.character_id = t.character_id
		WHERE t.ticket_hash = $1 AND t.realm_id = $2 AND t.map_id = $3 AND t.instance_slot = $4
			AND t.expires_at > now() AND c.map_id = t.map_id AND c.account_id = t.account_id`,
		ticketHash, realmID, mapID, slot).
		Scan(&info.AccountID, &info.CharacterID, &info.CharacterName)
	if errors.Is(err, sql.ErrNoRows) {
		return ticketInfo{}, errTicketInvalid
	}
	return info, err
}

func (s *postgresStore) loadOwnedCharacter(ctx context.Context, accountID, realmID, characterID string) (storedPlayer, error) {
	var player storedPlayer
	var rawCombat, rawProgress, rawQuest []byte
	err := s.db.QueryRowContext(ctx, `SELECT character_id, map_id, position_x, position_z, revision, combat_state, progress_state, quest_state, COALESCE(name, ''), COALESCE(body, 'male')
		FROM characters WHERE account_id = $1 AND realm_id = $2 AND character_id = $3`,
		accountID, realmID, characterID).
		Scan(&player.ID, &player.MapID, &player.X, &player.Z, &player.revision, &rawCombat, &rawProgress, &rawQuest, &player.Name, &player.Body)
	if errors.Is(err, sql.ErrNoRows) {
		return storedPlayer{}, errCharacterAbsent
	}
	if err != nil {
		return storedPlayer{}, err
	}
	if err := decodeStoredPlayerState(&player, rawCombat, rawProgress, rawQuest); err != nil {
		return storedPlayer{}, err
	}
	return player, nil
}

func (s *postgresStore) loadCharacterByID(ctx context.Context, realmID, mapID, characterID string) (storedPlayer, error) {
	var player storedPlayer
	var rawCombat, rawProgress, rawQuest []byte
	err := s.db.QueryRowContext(ctx, `SELECT character_id, position_x, position_z, revision, combat_state, progress_state, quest_state, COALESCE(name, ''), COALESCE(body, 'male')
		FROM characters WHERE realm_id = $1 AND map_id = $2 AND character_id = $3`,
		realmID, mapID, characterID).
		Scan(&player.ID, &player.X, &player.Z, &player.revision, &rawCombat, &rawProgress, &rawQuest, &player.Name, &player.Body)
	if errors.Is(err, sql.ErrNoRows) {
		return storedPlayer{}, errCharacterAbsent
	}
	if err != nil {
		return storedPlayer{}, err
	}
	if err := decodeStoredPlayerState(&player, rawCombat, rawProgress, rawQuest); err != nil {
		return storedPlayer{}, err
	}
	return player, nil
}

func decodeStoredPlayerState(player *storedPlayer, rawCombat, rawProgress, rawQuest []byte) error {
	var combat playerCombatState
	if present, err := decodeJSONColumn(rawCombat, &combat); err != nil {
		return fmt.Errorf("decode player combat state: %w", err)
	} else if present {
		player.Combat = &combat
	}
	var progress playerProgressState
	if present, err := decodeJSONColumn(rawProgress, &progress); err != nil {
		return fmt.Errorf("decode player progress state: %w", err)
	} else if present {
		player.Progress = &progress
	}
	var quests questProgressState
	if present, err := decodeJSONColumn(rawQuest, &quests); err != nil {
		return fmt.Errorf("decode player quest state: %w", err)
	} else if present {
		player.Quests = &quests
	}
	return nil
}
