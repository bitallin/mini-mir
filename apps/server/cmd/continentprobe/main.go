package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"time"

	_ "github.com/jackc/pgx/v5/stdlib"
)

func main() {
	scenario := flag.String("scenario", "fresh", "fresh, portals, bosses or resume")
	baseURL := flag.String("url", "", "server base URL")
	contentPath := flag.String("content", "", "compiled server content bundle")
	databaseURL := flag.String("database-url", "", "PostgreSQL URL for fixtures")
	outputPath := flag.String("output", "", "JSON output path (stdout when empty)")
	username := flag.String("username", "", "resume account username")
	password := flag.String("password", "", "resume account password")
	characterID := flag.String("character-id", "", "resume character id")
	limit := flag.Int("limit", 0, "optional limit for portals/bosses (debug)")
	onlyBoss := flag.String("only-boss", "", "optional boss spawn id filter (debug)")
	flag.Parse()
	if *baseURL == "" || *contentPath == "" {
		fmt.Fprintln(os.Stderr, "continentprobe: -url and -content are required")
		os.Exit(2)
	}
	bundle, err := loadBundle(*contentPath)
	if err != nil {
		fmt.Fprintln(os.Stderr, "continentprobe:", err)
		os.Exit(1)
	}
	var receipt map[string]any
	switch *scenario {
	case "resume":
		if *username == "" || *password == "" || *characterID == "" {
			err = errors.New("resume requires -username, -password and -character-id")
		} else {
			receipt, err = runResume(bundle, *baseURL, *username, *password, *characterID)
		}
	case "fresh", "portals", "bosses":
		if *databaseURL == "" {
			err = errors.New("-database-url is required for fixture scenarios")
			break
		}
		var db *sql.DB
		db, err = sql.Open("pgx", *databaseURL)
		if err != nil {
			break
		}
		ctx, cancel := context.WithTimeout(context.Background(), 460*time.Second)
		if err = db.PingContext(ctx); err == nil {
			switch *scenario {
			case "fresh":
				receipt, err = runFresh(bundle, *baseURL, db)
			case "portals":
				receipt, err = runPortals(bundle, *baseURL, db)
			case "bosses":
				receipt, err = runBosses(bundle, *baseURL, db, *limit, *onlyBoss)
			}
		}
		cancel()
		_ = db.Close()
	default:
		err = fmt.Errorf("unknown scenario %q", *scenario)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "continentprobe:", err)
		os.Exit(1)
	}
	raw, err := json.MarshalIndent(receipt, "", "  ")
	if err != nil {
		fmt.Fprintln(os.Stderr, "continentprobe:", err)
		os.Exit(1)
	}
	raw = append(raw, '\n')
	if *outputPath != "" {
		if err := os.WriteFile(*outputPath, raw, 0o644); err != nil {
			fmt.Fprintln(os.Stderr, "continentprobe:", err)
			os.Exit(1)
		}
	} else {
		os.Stdout.Write(raw)
	}
}
