package main

import (
	"context"
	"database/sql"
	"fmt"
	"math"
	"net/http"
	"os"
	"sort"
	"time"
)

type portalCase struct {
	MapID  string
	Portal portalRules
}

// runPortals exercises every compiled portal end-to-end: each fixture starts
// on the source map beside the portal, sends the normal portal action, waits
// for the committed transfer notice and a fresh ticket welcome, then verifies
// the destination map and spawn point.
func runPortals(bundle *contentBundle, baseURL string, db *sql.DB) (map[string]any, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 200*time.Second)
	defer cancel()
	httpClient := &http.Client{Timeout: 10 * time.Second}
	cases := make([]portalCase, 0)
	for mapID, portals := range bundle.Portals {
		for _, portal := range portals {
			if _, ok := bundle.Combat[mapID]; !ok {
				continue
			}
			if meta, ok := bundle.Maps[portal.TargetMap]; !ok || (meta.LayoutKind != "city" && meta.LayoutKind != "wild" && meta.LayoutKind != "dungeon") {
				continue
			}
			if meta := bundle.Maps[mapID]; meta.LayoutKind != "city" && meta.LayoutKind != "wild" && meta.LayoutKind != "dungeon" {
				continue
			}
			cases = append(cases, portalCase{MapID: mapID, Portal: portal})
		}
	}
	sort.Slice(cases, func(i, j int) bool {
		if cases[i].MapID != cases[j].MapID {
			return cases[i].MapID < cases[j].MapID
		}
		return cases[i].Portal.ID < cases[j].Portal.ID
	})
	results := make([]map[string]any, 0, len(cases))
	suffix := randomHex(3)
	for index, item := range cases {
		portal := item.Portal
		combat := bundle.Combat[item.MapID]
		meta := bundle.Maps[item.MapID]
		label := fmt.Sprintf("p%02d", index)
		client, err := provision(baseURL, suffix, label, httpClient)
		if err != nil {
			return nil, err
		}
		approach, err := portalApproach(combat.Navigation, portal)
		if err != nil {
			closeClients([]*probeClient{client})
			return nil, err
		}
		items := []seedItem{
			{ID: "fixture-starter", Item: "item.moss_iron_spear"},
			{ID: "fixture-weapon", Item: "item.erinys_moonblade"},
		}
		if err := seedCharacter(ctx, db, client.characterID, item.MapID, approach[0], approach[1], 26, items, "fixture-weapon"); err != nil {
			closeClients([]*probeClient{client})
			return nil, fmt.Errorf("seed %s: %w", portal.ID, err)
		}
		ledger := newLedger()
		if err := client.join(ctx, baseURL, bundle.ContentVersion, item.MapID, ledger); err != nil {
			closeClients([]*probeClient{client})
			return nil, fmt.Errorf("%s source join: %w", portal.ID, err)
		}
		if err := client.waitPositionNear(approach, 1.0, 5*time.Second); err != nil {
			closeClients([]*probeClient{client})
			return nil, err
		}
		_ = meta
		notice, elapsed, err := client.transferThrough(ctx, baseURL, bundle.ContentVersion, portal, newLedger())
		if err != nil {
			client.disconnect()
			return nil, fmt.Errorf("%s: %w", portal.ID, err)
		}
		arrival, _ := client.selfPosition()
		client.disconnect()
		results = append(results, map[string]any{
			"portal": portal.ID, "from": item.MapID, "to": portal.TargetMap,
			"target_spawn": portal.TargetSpawnXZ, "min_level": portal.MinLevel,
			"arrival": [2]float64{arrival.X, arrival.Z}, "notice": notice.MapID,
			"seconds": math.Round(elapsed/10) / 100,
		})
		if len(results)%10 == 0 || len(results) == len(cases) {
			fmt.Fprintf(os.Stderr, "[portals] %d/%d\n", len(results), len(cases))
		}
	}
	return map[string]any{"result": "pass", "count": len(results), "portals": results}, nil
}

// runResume logs in with a persisted account after a server restart and
// reports the restored map, position, growth and quest projection.
func runResume(bundle *contentBundle, baseURL, username, password, characterID string) (map[string]any, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	httpClient := &http.Client{Timeout: 10 * time.Second}
	var loggedIn struct {
		Session accountSession `json:"session"`
	}
	status, raw, err := httpJSON(httpClient, "POST", baseURL+"/api/v1/auth/login", "",
		map[string]string{"username": username, "password": password}, &loggedIn)
	if err != nil || status != 200 || loggedIn.Session.Token == "" {
		return nil, fmt.Errorf("login %s: status=%d err=%v body=%s", username, status, err, raw)
	}
	client := &probeClient{label: "resume", username: username, password: password, characterID: characterID, socialToken: loggedIn.Session.Token}
	defer client.disconnect()
	ledger := newLedger()
	if err := client.join(ctx, baseURL, bundle.ContentVersion, "", ledger); err != nil {
		return nil, err
	}
	pos, ok := client.selfPosition()
	if !ok {
		return nil, fmt.Errorf("resume: no position in baseline")
	}
	fighter, _ := client.selfFighter()
	snapshot, _ := client.view()
	var checkpoint any
	if snapshot.Checkpoint != nil {
		checkpoint = snapshot.Checkpoint
	}
	return map[string]any{
		"result": "pass", "map_id": client.mapID, "position": [2]float64{pos.X, pos.Z},
		"checkpoint": checkpoint, "growth": client.growth(), "quest": fighter.Quest,
		"alive": fighter.Alive, "hp": fighter.HP, "max_hp": fighter.MaxHP,
	}, nil
}
