package main

import (
	"context"
	"os"
	"testing"

	"github.com/jackc/pgx/v5"
)

func TestBagAndSave(t *testing.T) {
	d := newDuo()
	for i := range d.players {
		p := &d.players[i]
		p.Field.Bag = starter()
		p.setGear(false)
	}
	p := &d.players[0]
	if p.equip("fake") || p.Field.Power != 420 {
		t.Fatal(p)
	}
	w := weapon{ID: "one", Kind: "moon", Bonus: 36}
	if !p.collect(w) || p.collect(w) || p.Field.Attack != 96 || !p.Upgraded {
		t.Fatal(p)
	}
	if !p.collect(weapon{ID: "two", Kind: "moon", Bonus: 32}) || p.Field.Bag.Equipped != "one" {
		t.Fatal("weaker autoequip")
	}
	d.step([2]intent{{Seq: 1, Action: "equip", ItemID: "starter"}, {}})
	d.step([2]intent{{Seq: 1, Action: "equip", ItemID: "one"}, {}})
	if p.Upgraded || p.Field.Attack != 60 {
		t.Fatal("replayed equip")
	}
	p.Swing = 2
	d.step([2]intent{{Seq: 2, Action: "equip", ItemID: "one"}, {}})
	if p.Upgraded || p.Result != "denied" {
		t.Fatal("equip during attack")
	}
	for _, id := range []string{"three", "four", "five"} {
		p.collect(weapon{ID: id, Kind: "moon", Bonus: 32})
	}
	if p.collect(weapon{ID: "six", Kind: "moon", Bonus: 40}) || d.eligible(0) {
		t.Fatal("bag overflow")
	}
	s := d.snapshot()
	s.Players[0].Bag.Equipped = "missing"
	if newDuo().restore(s) == nil {
		t.Fatal("corrupted save accepted")
	}
}

// Use a unique test schema. The launcher never supplies the player's saved database.
func TestCareerPostgres(t *testing.T) {
	url := os.Getenv("NIGHTFALL_TEST_PG")
	if url == "" {
		t.Skip("run make career-check with disposable PostgreSQL")
	}
	ctx := t.Context()
	admin, err := pgx.Connect(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer admin.Close(context.Background())
	if _, err = admin.Exec(ctx, "CREATE SCHEMA claim_test"); err != nil {
		t.Fatal(err)
	}
	url += "&search_path=claim_test"
	open := func() *career {
		c, e := openCareer(ctx, url)
		if e != nil {
			t.Fatal(e)
		}
		return c
	}
	c := open()
	if extra, e := openCareer(ctx, url); e == nil {
		extra.db.Close(ctx)
		t.Fatal("concurrent writer")
	}
	d := c.room
	for i := range d.players {
		for range 6 {
			d.players[i].rewardHound()
		}
	}
	d.damage = [2]int{350, 250}
	d.hp = 0
	d.finish()
	if err = c.flush(ctx); err != nil {
		t.Fatal(err)
	}
	drop := *d.pending
	c.db.Close(ctx)
	c = open()
	if *c.room.pending != drop || c.room.players[0].Field.XP != 50 {
		t.Fatal("rolled on resume")
	}
	claim := func(c *career) error {
		c.room.players[0].X, c.room.players[0].Z = eliteX, eliteZ
		c.room.step([2]intent{{Seq: 1, Action: "pickup", DropID: drop.ID}, {}})
		return c.flush(ctx)
	}
	if _, err = admin.Exec(ctx, "INSERT INTO claim_test.nightfall_claim VALUES ($1,1,32,10)", drop.ID); err != nil {
		t.Fatal(err)
	}
	if claim(c) == nil {
		t.Fatal("duplicate claim should roll back")
	}
	c.db.Close(ctx)
	c = open()
	if c.room.revision != 2 || c.room.pending == nil || c.room.players[0].Field.HasMoon {
		t.Fatal("partial commit")
	}
	if _, err = admin.Exec(ctx, "DELETE FROM claim_test.nightfall_claim WHERE drop_id=$1", drop.ID); err != nil {
		t.Fatal(err)
	}
	if err = claim(c); err != nil {
		t.Fatal(err)
	}
	// Simulate losing the confirmation and starting a fresh process.
	c.db.Close(ctx)
	c = open()
	defer c.db.Close(ctx)
	c.room.step([2]intent{{Seq: 1, Action: "pickup", DropID: drop.ID}, {}})
	f := c.room.players[0].Field
	if len(f.Bag.Items) != 2 || f.Bag.Items[1] != drop || f.Attack != 68+drop.Bonus || c.room.pending != nil || c.dirty() {
		t.Fatal(f)
	}
	if _, err = admin.Exec(ctx, "UPDATE claim_test.nightfall_party SET revision=revision+1"); err != nil {
		t.Fatal(err)
	}
	c.room.players[0].equip("starter")
	if c.flush(ctx) == nil {
		t.Fatal("stale writer")
	}
}

func TestForgePostgresConflict(t *testing.T) {
	url := os.Getenv("NIGHTFALL_TEST_PG")
	if url == "" {
		t.Skip("requires disposable PostgreSQL")
	}
	ctx := t.Context()
	admin, err := pgx.Connect(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer admin.Close(context.Background())
	if _, err = admin.Exec(ctx, "CREATE SCHEMA forge_test"); err != nil {
		t.Fatal(err)
	}
	url += "&search_path=forge_test"
	open := func() *career {
		c, e := openCareer(ctx, url)
		if e != nil {
			t.Fatal(e)
		}
		c.room.enableClasses()
		return c
	}
	c := open()
	p := &c.room.players[0]
	p.collect(weapon{ID: "rare", Kind: "moon", Bonus: 33})
	p.collect(weapon{ID: "spare", Kind: "moon", Bonus: 32})
	p.Field.Bag.Gold = 60
	if err = c.flush(ctx); err != nil {
		t.Fatal(err)
	}
	in := [2]intent{{Seq: 1, Order: 1, ItemID: "rare", Action: "enhance"}, {}}
	c.room.step(in)
	if err = c.flush(ctx); err != nil {
		t.Fatal(err)
	}
	if p.Field.Bag.Gold != 30 || p.Field.Attack != 96 {
		t.Fatal("upgrade missing")
	}
	if _, err = admin.Exec(ctx, "UPDATE forge_test.nightfall_party SET revision=revision+1"); err != nil {
		t.Fatal(err)
	}
	c.room.step([2]intent{{Seq: 2, Order: 2, ItemID: "spare", Action: "salvage"}, {}})
	if !c.dirty() || c.flush(ctx) == nil {
		t.Fatal("stale salvage should fail")
	}
	c.db.Close(ctx)
	c = open()
	defer c.db.Close(ctx)
	c.room.step(in)
	loaded := c.room.players[0].Field
	if c.dirty() || loaded.Bag.Gold != 30 || len(loaded.Bag.Items) != 3 || loaded.Attack != 96 || loaded.Bag.Orders != 1 {
		t.Fatal("partial salvage or duplicate enhancement", loaded.Bag)
	}
}
