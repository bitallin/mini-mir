// Command opsadmin provisions Phase 8 operations accounts out of band against
// the server PostgreSQL database. Passwords are derived with the same
// PBKDF2-HMAC-SHA256 parameters as player accounts and never stored in plain
// text. Realm grants must name realms already registered by a running server.
package main

import (
	"bufio"
	"context"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"strings"
	"time"
	"unicode"

	_ "github.com/jackc/pgx/v5/stdlib"
)

const (
	passwordIterations = 210_000
	passwordKeyLength  = 32
	passwordSaltLength = 16
)

func fail(format string, args ...any) {
	fmt.Fprintf(os.Stderr, "opsadmin: "+format+"\n", args...)
	os.Exit(1)
}

func validUsername(value string) bool {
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

func validPassword(value string) bool {
	return len(value) >= 8 && len(value) <= 128 && !strings.ContainsAny(value, "\x00\r\n")
}

func validRealmID(value string) bool {
	if value == "" || len(value) > 64 {
		return false
	}
	for _, char := range value {
		if (char >= 'a' && char <= 'z') || (char >= 'A' && char <= 'Z') ||
			(char >= '0' && char <= '9') || char == '.' || char == '_' || char == '-' || char == ':' {
			continue
		}
		return false
	}
	return true
}

func validRole(value string) bool {
	return value == "viewer" || value == "operator" || value == "admin"
}

func newUUID() string {
	var raw [16]byte
	if _, err := rand.Read(raw[:]); err != nil {
		panic(err)
	}
	raw[6] = (raw[6] & 0x0f) | 0x40
	raw[8] = (raw[8] & 0x3f) | 0x80
	return fmt.Sprintf("%x-%x-%x-%x-%x", raw[0:4], raw[4:6], raw[6:8], raw[8:10], raw[10:16])
}

func closedControl(value string) bool {
	for _, char := range value {
		if unicode.IsControl(char) {
			return true
		}
	}
	return false
}

func main() {
	databaseURL := flag.String("database-url", os.Getenv("DATABASE_URL"), "PostgreSQL URL")
	username := flag.String("username", "", "operator username")
	role := flag.String("role", "operator", "role: viewer, operator or admin")
	realmsFlag := flag.String("realms", "", "comma-separated realm IDs for viewer/operator grants")
	passwordEnv := flag.String("password-env", "MINI_LEGEND_OPS_PASSWORD", "environment variable holding the password")
	passwordStdin := flag.Bool("password-stdin", false, "read the password from the first line of stdin")
	flag.Parse()

	if *databaseURL == "" {
		fail("-database-url or DATABASE_URL is required")
	}
	if !validUsername(*username) {
		fail("username must be 3-24 letters, digits or underscores")
	}
	if !validRole(*role) {
		fail("role must be viewer, operator or admin")
	}
	password := os.Getenv(*passwordEnv)
	if *passwordStdin || password == "" {
		line, err := bufio.NewReader(os.Stdin).ReadString('\n')
		if err != nil && line == "" {
			fail("password is required via %s or stdin", *passwordEnv)
		}
		password = strings.TrimRight(line, "\r\n")
	}
	if !validPassword(password) || closedControl(password) {
		fail("password must be 8-128 characters without line breaks")
	}
	realms := make([]string, 0, 4)
	seen := map[string]bool{}
	if *role != "admin" {
		for _, part := range strings.Split(*realmsFlag, ",") {
			value := strings.TrimSpace(part)
			if value == "" {
				continue
			}
			if !validRealmID(value) {
				fail("invalid realm id %q", value)
			}
			if seen[value] {
				continue
			}
			seen[value] = true
			realms = append(realms, value)
		}
		if len(realms) == 0 {
			fail("viewer/operator accounts require at least one -realms grant")
		}
	}

	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	db, err := sql.Open("pgx", *databaseURL)
	if err != nil {
		fail("open database: %v", err)
	}
	defer db.Close()
	if err := db.PingContext(ctx); err != nil {
		fail("connect database: %v", err)
	}
	salt := make([]byte, passwordSaltLength)
	if _, err := rand.Read(salt); err != nil {
		fail("secure random source unavailable: %v", err)
	}
	hash, err := pbkdf2.Key(sha256.New, password, salt, passwordIterations, passwordKeyLength)
	if err != nil {
		fail("derive password: %v", err)
	}
	operatorID := newUUID()
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		fail("begin transaction: %v", err)
	}
	defer tx.Rollback()
	if _, err := tx.ExecContext(ctx, `INSERT INTO ops_accounts
		(operator_id, username, username_key, password_hash, password_salt, password_iterations, role)
		VALUES ($1, $2, $3, $4, $5, $6, $7)`,
		operatorID, *username, strings.ToLower(*username), hash, salt, passwordIterations, *role); err != nil {
		var pgErr interface{ SQLState() string }
		if errors.As(err, &pgErr) && pgErr.SQLState() == "23505" {
			fail("operator username %q already exists", *username)
		}
		fail("insert operator: %v", err)
	}
	for _, realmID := range realms {
		result, err := tx.ExecContext(ctx, `INSERT INTO ops_realm_grants (operator_id, realm_id)
			SELECT $1, $2 WHERE EXISTS (SELECT 1 FROM realms WHERE realm_id = $2)`, operatorID, realmID)
		if err != nil {
			fail("grant realm: %v", err)
		}
		affected, _ := result.RowsAffected()
		if affected == 0 {
			fail("realm %q is not registered", realmID)
		}
	}
	if err := tx.Commit(); err != nil {
		fail("commit operator: %v", err)
	}
	output, err := json.MarshalIndent(map[string]any{
		"operator": map[string]any{
			"id": operatorID, "username": *username, "role": *role, "realms": realms,
		},
	}, "", "  ")
	if err != nil {
		fail("encode output: %v", err)
	}
	fmt.Println(string(output))
}
