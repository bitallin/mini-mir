package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

func TestConsumableBarDefaultAndAssign(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	growth := inventoryGrowth(t, h.snap(token))
	want := []string{"item.health_potion", "", "", "", "", ""}
	if len(growth.ConsumableBar) != consumableBarSlots {
		t.Fatalf("default consumable bar length mismatch: %v", growth.ConsumableBar)
	}
	for index, id := range want {
		if growth.ConsumableBar[index] != id {
			t.Fatalf("default consumable bar mismatch: %v", growth.ConsumableBar)
		}
	}
	// Binding a consumable fires one event and updates the snapshot.
	state := inventoryAction(h, token, peer, actionInput{Seq: 1, Action: "assign_consumable", Slot: "0", ItemID: "item.greater_potion"})
	growth = inventoryGrowth(t, state)
	if growth.ConsumableBar[0] != "item.greater_potion" {
		t.Fatalf("assign did not update slot 0: %v", growth.ConsumableBar)
	}
	event, ok := findEvent(state.Combat.Events, eventConsumableBind)
	if !ok || event.Slot != "0" || event.Item != "item.greater_potion" || event.Reason != consumableBindAssign {
		t.Fatalf("assign event missing: %+v", state.Combat.Events)
	}
	// Binding the potion elsewhere moves it instead of duplicating.
	state = inventoryAction(h, token, peer, actionInput{Seq: 2, Action: "assign_consumable", Slot: "2", ItemID: "item.health_potion"})
	growth = inventoryGrowth(t, state)
	if growth.ConsumableBar[0] != "item.greater_potion" || growth.ConsumableBar[2] != "item.health_potion" {
		t.Fatalf("move to slot 2 mismatch: %v", growth.ConsumableBar)
	}
	if state.Combat.Players[0].Growth.ConsumableBar[2] != "item.health_potion" {
		t.Fatalf("self snapshot missing consumable bar: %v", state.Combat.Players[0].Growth)
	}
	// Non-consumables are rejected server-side regardless of client UI.
	for index, itemID := range []string{"item.night_tome", "item.ember_dust", "item.test_ring", "item.missing"} {
		state = inventoryAction(h, token, peer, actionInput{
			Seq: uint64(3 + index), Action: "assign_consumable", Slot: "3", ItemID: itemID,
		})
		if _, ok := findEventReason(state.Combat.Events, eventDenied, "not_consumable"); !ok {
			t.Fatalf("binding %s was not denied as not_consumable: %+v", itemID, state.Combat.Events)
		}
		if got := inventoryGrowth(t, state).ConsumableBar[3]; got != "" {
			t.Fatalf("rejected binding %s mutated slot 3: %s", itemID, got)
		}
	}
	// Slot range is validated.
	state = inventoryAction(h, token, peer, actionInput{Seq: 10, Action: "assign_consumable", Slot: "6", ItemID: "item.greater_potion"})
	if _, ok := findEventReason(state.Combat.Events, eventDenied, "invalid_slot"); !ok {
		t.Fatalf("slot 6 was not denied: %+v", state.Combat.Events)
	}
	// Clearing an occupied slot emits cleared; clearing an empty slot is a no-op.
	state = inventoryAction(h, token, peer, actionInput{Seq: 11, Action: "assign_consumable", Slot: "2", ItemID: ""})
	growth = inventoryGrowth(t, state)
	if growth.ConsumableBar[2] != "" {
		t.Fatalf("clear did not empty slot 2: %v", growth.ConsumableBar)
	}
	event, ok = findEvent(state.Combat.Events, eventConsumableBind)
	if !ok || event.Slot != "2" || event.Reason != consumableBindClear || event.Item != "" {
		t.Fatalf("clear event missing: %+v", state.Combat.Events)
	}
	state = inventoryAction(h, token, peer, actionInput{Seq: 12, Action: "assign_consumable", Slot: "2", ItemID: ""})
	if _, ok := findEvent(state.Combat.Events, eventConsumableBind); ok {
		t.Fatalf("no-op clear should not emit consumable_assign: %+v", state.Combat.Events)
	}
	// Dead players cannot rearrange the belt.
	f := h.world.players[token].fighter
	f.alive = false
	state = inventoryAction(h, token, peer, actionInput{Seq: 13, Action: "assign_consumable", Slot: "4", ItemID: "item.health_potion"})
	if _, ok := findEventReason(state.Combat.Events, eventDenied, "dead"); !ok {
		t.Fatalf("dead assign not denied: %+v", state.Combat.Events)
	}
}

func TestConsumableBarActionValidation(t *testing.T) {
	base := actionMessage{Type: "action", ActionSeq: 1, Action: "assign_consumable"}
	with := func(mutate func(*actionMessage)) actionMessage {
		msg := base
		mutate(&msg)
		return msg
	}
	valid := []actionMessage{
		with(func(m *actionMessage) { m.Slot = strPtr("0"); m.ItemID = strPtr("item.health_potion") }),
		with(func(m *actionMessage) { m.Slot = strPtr("5"); m.ItemID = strPtr("") }),
	}
	for _, msg := range valid {
		if !validAction(msg) {
			t.Fatalf("valid assign_consumable rejected: %+v", msg)
		}
	}
	invalid := []actionMessage{
		with(func(m *actionMessage) { m.Slot = strPtr("0") }),
		with(func(m *actionMessage) { m.ItemID = strPtr("item.health_potion") }),
		with(func(m *actionMessage) { m.Slot = strPtr("0"); m.ItemID = strPtr("item.health_potion"); m.SkillID = strPtr("skill.x") }),
		with(func(m *actionMessage) { m.Slot = strPtr("0"); m.ItemID = strPtr("bad id") }),
		with(func(m *actionMessage) { m.Slot = strPtr("0"); m.ItemID = strPtr("item.health_potion"); m.TitleID = strPtr("title.x") }),
		with(func(m *actionMessage) { m.Slot = strPtr("0"); m.ItemID = strPtr("item.health_potion"); m.Count = intPtr(1) }),
	}
	for _, msg := range invalid {
		if validAction(msg) {
			t.Fatalf("invalid assign_consumable accepted: %+v", msg)
		}
	}
}

func TestConsumableBarPersistAndRestore(t *testing.T) {
	h, token, peer := newInventoryHarness(t)
	inventoryAction(h, token, peer, actionInput{Seq: 1, Action: "assign_consumable", Slot: "0", ItemID: "item.greater_potion"})
	inventoryAction(h, token, peer, actionInput{Seq: 2, Action: "assign_consumable", Slot: "3", ItemID: "item.health_potion"})
	p := h.world.players[token]
	exported := h.world.growth.exportProgress(p)
	want := []string{"item.greater_potion", "", "", "item.health_potion", "", ""}
	if len(exported.ConsumableBar) != consumableBarSlots {
		t.Fatalf("exported consumable bar length mismatch: %v", exported.ConsumableBar)
	}
	for index, id := range want {
		if exported.ConsumableBar[index] != id {
			t.Fatalf("exported consumable bar mismatch: %v", exported.ConsumableBar)
		}
	}
	raw, err := json.Marshal(exported)
	if err != nil || !json.Valid(raw) {
		t.Fatalf("exported progress json invalid: %v", err)
	}
	h2, token2, _ := newInventoryHarness(t)
	p2 := h2.world.players[token2]
	if err := h2.world.growth.restoreProgress(p2, exported); err != nil {
		t.Fatalf("restore consumable bar failed: %v", err)
	}
	restored := h2.world.growth.ensureProgress(p2).consumableBar
	for index, id := range want {
		if restored[index] != id {
			t.Fatalf("restored consumable bar mismatch: %v", restored)
		}
	}
	// Legacy saves without the field receive the core defaults.
	legacy := &playerProgressState{
		Level: 1, Bag: copyOwnedItems(exported.Bag), Equipped: starterInstanceID,
		Equipment: map[string]string{slotWeapon: starterInstanceID},
	}
	h3, token3, _ := newInventoryHarness(t)
	p3 := h3.world.players[token3]
	if err := h3.world.growth.restoreProgress(p3, legacy); err != nil {
		t.Fatalf("legacy restore failed: %v", err)
	}
	if got := h3.world.growth.ensureProgress(p3).consumableBar; len(got) != consumableBarSlots || got[0] != "item.health_potion" {
		t.Fatalf("legacy consumable bar defaults mismatch: %v", got)
	}
	// Corrupt saves are rejected strictly.
	cases := []struct {
		name string
		bar  []string
	}{
		{"length", []string{"item.health_potion"}},
		{"non-consumable", []string{"item.test_ring", "", "", "", "", ""}},
		{"special", []string{"item.night_tome", "", "", "", "", ""}},
		{"unknown", []string{"item.missing", "", "", "", "", ""}},
		{"duplicate", []string{"item.health_potion", "item.health_potion", "", "", "", ""}},
	}
	for _, tc := range cases {
		bad := *exported
		bad.ConsumableBar = tc.bar
		h4, token4, _ := newInventoryHarness(t)
		p4 := h4.world.players[token4]
		if err := h4.world.growth.restoreProgress(p4, &bad); err == nil {
			t.Fatalf("corrupt consumable bar (%s) accepted: %v", tc.name, tc.bar)
		}
	}
}


func TestConsumableBarProtocolOverWebSocket(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	version := strings.Repeat("d", 64)
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Growth = inventoryTestProfile()
	world, err := newWorldEndpoint(ctx, worldConfig{version, layout}, nil)
	if err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(world.serve))
	defer server.Close()
	url := "ws" + strings.TrimPrefix(server.URL, "http")
	client, _, err := websocket.Dial(ctx, url, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer client.CloseNow()
	if err := writeMessage(ctx, client, hello{Type: "hello", Protocol: protocolVersion, ContentVersion: version}); err != nil {
		t.Fatal(err)
	}
	var joined welcome
	if err := readMessage(ctx, client, &joined); err != nil {
		t.Fatal(err)
	}
	sawDefault := false
	if joined.Baseline.Combat != nil && len(joined.Baseline.Combat.Players) == 1 {
		growth := joined.Baseline.Combat.Players[0].Growth
		if growth != nil && len(growth.ConsumableBar) == consumableBarSlots && growth.ConsumableBar[0] == "item.health_potion" {
			sawDefault = true
		}
	}
	deadline := time.Now().Add(2 * time.Second)
	for !sawDefault && time.Now().Before(deadline) {
		var snap snapshot
		if err := readMessage(ctx, client, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Combat != nil && len(snap.Combat.Players) == 1 && snap.Combat.Players[0].Growth != nil &&
			snap.Combat.Players[0].Growth.ConsumableBar[0] == "item.health_potion" {
			sawDefault = true
		}
	}
	if !sawDefault {
		t.Fatal("welcome/snapshots did not carry the default consumable bar")
	}
	slot, item := "2", "item.greater_potion"
	if err := writeMessage(ctx, client, actionMessage{
		Type: "action", ActionSeq: 1, Action: "assign_consumable", Slot: &slot, ItemID: &item,
	}); err != nil {
		t.Fatal(err)
	}
	assigned := false
	deadline = time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		var snap snapshot
		if err := readMessage(ctx, client, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Combat == nil || snap.AckActionSeq < 1 {
			continue
		}
		event, ok := findEvent(snap.Combat.Events, eventConsumableBind)
		if !ok || event.Slot != "2" || event.Item != "item.greater_potion" || event.Reason != consumableBindAssign {
			continue
		}
		if len(snap.Combat.Players) != 1 || snap.Combat.Players[0].Growth == nil ||
			snap.Combat.Players[0].Growth.ConsumableBar[2] != "item.greater_potion" {
			t.Fatalf("snapshot after assign lacks updated bar: %+v", snap.Combat.Players)
		}
		assigned = true
		break
	}
	if !assigned {
		t.Fatal("assign_consumable was not acknowledged with an event and snapshot")
	}
	// A non-consumable item is denied without consuming the action slot.
	tome := "item.night_tome"
	if err := writeMessage(ctx, client, actionMessage{
		Type: "action", ActionSeq: 2, Action: "assign_consumable", Slot: &slot, ItemID: &tome,
	}); err != nil {
		t.Fatal(err)
	}
	denied := false
	deadline = time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		var snap snapshot
		if err := readMessage(ctx, client, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Combat != nil {
			if _, ok := findEventReason(snap.Combat.Events, eventDenied, "not_consumable"); ok {
				denied = true
				break
			}
		}
	}
	if !denied {
		t.Fatal("non-consumable assign was not denied over the protocol")
	}
}
