package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"
)

// This singleton is one private practice party, never a production account.
const careerSQL = `
CREATE TABLE IF NOT EXISTS nightfall_party (
	id smallint PRIMARY KEY CHECK(id=1),
	revision bigint NOT NULL CHECK(revision>0),
	state jsonb NOT NULL
);
CREATE TABLE IF NOT EXISTS nightfall_claim (
	drop_id text PRIMARY KEY,
	seat smallint NOT NULL CHECK(seat IN (1,2)),
	attack smallint NOT NULL CHECK(attack BETWEEN 31 AND 40),
	revision bigint NOT NULL UNIQUE,
	claimed_at timestamptz NOT NULL DEFAULT now()
);`

type profile struct {
	Class     string `json:",omitempty"`
	Level, XP int
	Bag       inventory
}

type partySave struct {
	Version int
	Players [2]profile
	Spot    *point `json:",omitempty"`
	Ground  *weapon
	Owner   int
	Damage  [2]int
}

func (d *duo) snapshot() partySave {
	state := partySave{Version: 1}
	for i, p := range d.players {
		f := p.Field
		state.Players[i] = profile{Level: f.Level, XP: f.XP, Bag: *f.Bag}
		state.Players[i].Bag.Relics = maps.Clone(f.Bag.Relics)
		state.Players[i].Bag.Items = slices.Clone(f.Bag.Items)
		if f.Job != nil {
			state.Players[i].Class = f.Job.ID
		}
	}
	if d.pending != nil {
		if d.foe != nil {
			spot := d.foe.point
			state.Spot = &spot
		}
		state.Ground, state.Owner, state.Damage = d.pending, d.owner, d.damage
	}
	return state
}

func (d *duo) restore(state partySave) error {
	if state.Version != 1 {
		return errors.New("unknown practice save version")
	}
	seen := map[string]bool{}
	valid := func(w weapon) bool {
		if w.Rank < 0 || w.Rank > len(forge.Costs) || (w.Kind != "moon" && !(w.Kind == "crown" && w.Bonus == 40)) || w.ID == "" || w.ID == "starter" || seen[w.ID] || w.Bonus < 31 || w.Bonus > 40 {
			return false
		}
		seen[w.ID] = true
		return true
	}
	for i, pr := range state.Players {
		b := &pr.Bag
		if b.Gold < 0 || b.Gold > 1_000_000_000 || b.Orders < 0 || b.Orders > 1_000_000_000 ||
			(pr.Class == "" && (b.Gold != 0 || b.Orders != 0)) {
			return errors.New("invalid forge balance")
		}
		if pr.Level < 1 || pr.Level > 1000000 || pr.XP < 0 || pr.XP >= 100 || pr.XP%25 != 0 ||
			len(b.Items) < 1 || len(b.Items) > capacity || b.Items[0] != starter().Items[0] {
			return fmt.Errorf("invalid profile in seat %d", i+1)
		}
		spentOrders := 0
		for id, r := range b.Relics {
			if _, ok := relics[id]; !ok || pr.Class == "" || r.Rank < 0 || r.Rank > len(forge.Costs) {
				return errors.New("invalid relic")
			}
			spentOrders += r.Rank
		}
		b.Relics = maps.Clone(b.Relics)
		for _, w := range b.Items[1:] {
			spentOrders += w.Rank
			if !valid(w) || !w.validAffixes(pr.Class != "") {
				return errors.New("invalid or duplicate item")
			}
		}
		if spentOrders > b.Orders {
			return errors.New("missing forge orders")
		}
		b.Items = slices.Clone(b.Items)
		p := &d.players[i]
		f := p.Field
		f.Bag, f.Level, f.XP, f.HasMoon = b, pr.Level, pr.XP, len(b.Items) > 1
		if pr.Class != "" && !f.choose(pr.Class) {
			return errors.New("unknown saved class")
		}
		f.MaxHP = 120 + 20*(f.Level-1)
		p.HP = f.MaxHP
		if !p.equip(b.Equipped) {
			return errors.New("equipped item missing")
		}
	}
	if w := state.Ground; w != nil {
		if state.Spot != nil {
			if state.Spot.bounded() != *state.Spot || state.Players[0].Class == "" || state.Players[1].Class == "" {
				return errors.New("invalid drop location")
			}
			d.foe = &foe{point: *state.Spot, Phase: 1}
			if w.Kind == "crown" {
				d.foe.Boss, d.foe.Phase = true, 2
			}
		} else if w.Kind == "crown" {
			return errors.New("missing crown location")
		}
		if w.Rank != 0 || !valid(*w) || !w.validAffixes(state.Spot != nil) || state.Owner < 1 || state.Owner > 2 || !d.eligible(state.Owner-1) ||
			state.Damage[0] < 0 || state.Damage[1] < 0 || state.Damage[0] > d.limit() || state.Damage[1] != d.limit()-state.Damage[0] {
			return errors.New("invalid pending reward")
		}
		d.hp, d.damage, d.owner, d.pending, d.dropID = 0, state.Damage, state.Owner, w, w.ID
		for i := range d.players {
			p := &d.players[i]
			p.EnemyHP, p.Loot = 0, true
			p.Field.Pack, p.Field.Kills, p.Field.Wave = nil, packSize*waveCount, waveCount
		}
	} else if state.Owner != 0 || state.Spot != nil {
		return errors.New("missing pending item")
	}
	return nil
}

type career struct {
	db   *pgx.Conn
	room *duo
	last partySave
}

func openCareer(parent context.Context, url string) (*career, error) {
	ctx, cancel := context.WithTimeout(parent, 5*time.Second)
	defer cancel()
	db, err := pgx.Connect(ctx, url)
	if err != nil {
		return nil, err
	}
	c := &career{db: db, room: newDuo()}
	if err := c.load(ctx); err != nil {
		db.Close(context.Background())
		return nil, err
	}
	return c, nil
}

func (c *career) load(ctx context.Context) error {
	var acquired bool
	if err := c.db.QueryRow(ctx, "select pg_try_advisory_lock(170221, 1)").Scan(&acquired); err != nil {
		return err
	}
	if !acquired {
		return errors.New("another nightfall room is already using this save")
	}
	if _, err := c.db.Exec(ctx, careerSQL); err != nil {
		return err
	}
	var data []byte
	err := c.db.QueryRow(ctx, "SELECT revision,state FROM nightfall_party WHERE id=1").Scan(&c.room.revision, &data)
	if errors.Is(err, pgx.ErrNoRows) {
		for i := range c.room.players {
			p := &c.room.players[i]
			p.Field.Bag = starter()
			p.setGear(false)
		}
		return c.flush(ctx)
	}
	if err != nil {
		return err
	}
	if err = json.Unmarshal(data, &c.last); err != nil {
		return err
	}
	return c.room.restore(c.last)
}

// Compare the six slots against the last committed copy, including in-place upgrades.
func (c *career) dirty() bool {
	if c.last.Ground != c.room.pending || c.room.revision == 0 {
		return true
	}
	for i, p := range c.room.players {
		f, prior := p.Field, c.last.Players[i]
		if f.Job != nil && f.Job.ID != prior.Class {
			return true
		}
		if f.Level != prior.Level || f.XP != prior.XP || f.Bag.Equipped != prior.Bag.Equipped ||
			f.Bag.Gold != prior.Bag.Gold || f.Bag.Orders != prior.Bag.Orders || !slices.Equal(f.Bag.Items, prior.Bag.Items) || !maps.Equal(f.Bag.Relics, prior.Bag.Relics) {
			return true
		}
	}
	return false
}

// Acknowledge the snapshot only after the revision and its claim have both committed.
// On ambiguous commit failure stop the room. Reopening reads the committed version.
func (c *career) flush(parent context.Context) error {
	if !c.dirty() {
		return nil
	}
	ctx, cancel := context.WithTimeout(parent, 2*time.Second)
	defer cancel()
	state := c.room.snapshot()
	data, err := json.Marshal(state)
	if err != nil {
		return err
	}
	tx, err := c.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	prev := c.room.revision
	if prev == 0 {
		_, err = tx.Exec(ctx, "INSERT INTO nightfall_party VALUES (1,1,$1)", data)
	} else {
		tag, e := tx.Exec(ctx, "UPDATE nightfall_party SET revision=revision+1,state=$1 WHERE id=1 AND revision=$2", data, prev)
		if e != nil {
			return e
		}
		if tag.RowsAffected() != 1 {
			return errors.New("save revision conflict")
		}
	}
	if err != nil {
		return err
	}
	if w := c.last.Ground; w != nil && state.Ground == nil {
		if item, ok := state.Players[c.last.Owner-1].Bag.find(w.ID); !ok || item != *w {
			return errors.New("reward lost during pickup")
		}
		if _, err = tx.Exec(ctx, "INSERT INTO nightfall_claim(drop_id,seat,attack,revision) VALUES ($1,$2,$3,$4)", w.ID, c.last.Owner, w.Bonus, prev+1); err != nil {
			return err
		}
	}
	if err = tx.Commit(ctx); err != nil {
		return err
	}
	c.room.revision++
	c.last = state
	return nil
}
