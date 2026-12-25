package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"math/rand"
	"strings"
	"testing"
	"time"
)

func TestAccountValidationAndCredentials(t *testing.T) {
	for _, value := range []string{"keeper", "Keeper_01", "a_b_c"} {
		if !validateUsername(value) {
			t.Fatalf("valid username rejected: %q", value)
		}
	}
	for _, value := range []string{"", "ab", "has space", "用户", strings.Repeat("a", 25)} {
		if validateUsername(value) {
			t.Fatalf("invalid username accepted: %q", value)
		}
	}
	if !validatePassword("nightfall1") || validatePassword("short") || validatePassword(strings.Repeat("x", 129)) ||
		validatePassword("line\nbreak") {
		t.Fatal("password validation mismatch")
	}
	for _, value := range []string{"守夜人", "Kael_01", "月下-行者"} {
		if !validateCharacterName(value) {
			t.Fatalf("valid character name rejected: %q", value)
		}
	}
	for _, value := range []string{"", "a", "has space", strings.Repeat("字", 17), "bad!"} {
		if validateCharacterName(value) {
			t.Fatalf("invalid character name accepted: %q", value)
		}
	}

	salt := bytes.Repeat([]byte{7}, passwordSaltLength)
	first, err := passwordDigest("nightfall1", salt, 1000)
	if err != nil || len(first) != passwordKeyLength {
		t.Fatalf("digest failed: %d %v", len(first), err)
	}
	again, _ := passwordDigest("nightfall1", salt, 1000)
	if !bytes.Equal(first, again) {
		t.Fatal("password digest is not deterministic")
	}
	otherSalt := bytes.Repeat([]byte{8}, passwordSaltLength)
	other, _ := passwordDigest("nightfall1", otherSalt, 1000)
	if bytes.Equal(first, other) {
		t.Fatal("password digest ignored salt")
	}
	if validToken("short") || !validToken(randomToken()) {
		t.Fatal("token validation mismatch")
	}
	sum := sha256.Sum256([]byte("x"))
	if !bytes.Equal(tokenDigest("x"), sum[:]) {
		t.Fatal("token digest is not SHA-256")
	}
	uuid := newUUID()
	if len(uuid) != 36 || uuid[8] != '-' || uuid[13] != '-' || uuid[18] != '-' || uuid[23] != '-' || uuid[14] != '4' {
		t.Fatalf("unexpected UUID v4: %s", uuid)
	}
}

func TestRealmHubFillsSlotsInOrderAndRespectsCapacity(t *testing.T) {
	hub := newRealmHub([]*worldEndpoint{{}, {}, {}})
	now := time.Now()
	assignments := make([]int, 0, maxWorldSessions*len(hub.endpoints))
	for index := 0; index < maxWorldSessions*len(hub.endpoints); index++ {
		id := "char-" + string(rune('a'+index%26)) + string(rune('a'+index/26))
		slot, ok := hub.assignSlot(id, now)
		if !ok {
			t.Fatalf("realm filled early at %d", index)
		}
		expected := index / maxWorldSessions
		if slot != expected {
			t.Fatalf("assignment %d went to slot %d, want %d", index, slot, expected)
		}
		assignments = append(assignments, slot)
	}
	if _, ok := hub.assignSlot("char-extra", now); ok {
		t.Fatal("realm admitted a character beyond total capacity")
	}
	// Releasing a reservation makes room for exactly one more character.
	hub.releaseReservation("char-aa", 0, now)
	if slot, ok := hub.assignSlot("char-replacement", now); !ok || slot != 0 {
		t.Fatalf("released capacity was not reused: slot=%d ok=%v", slot, ok)
	}
}

func TestRealmHubPinsPresentCharactersToTheirSlot(t *testing.T) {
	hub := newRealmHub([]*worldEndpoint{{}, {}})
	now := time.Now()
	slot, ok := hub.assignSlot("keeper", now)
	if !ok || slot != 0 {
		t.Fatal("initial assignment failed")
	}
	hub.playerAdded(0, "keeper")
	// Fill slot 0 around the present character; reconnect must stay in slot 0.
	for index := 0; index < maxWorldSessions-1; index++ {
		id := "fill-" + string(rune('a'+index))
		if _, ok := hub.assignSlot(id, now); !ok {
			t.Fatal("slot 0 could not be filled")
		}
	}
	if again, ok := hub.assignSlot("keeper", now.Add(time.Second)); !ok || again != 0 {
		t.Fatalf("present character moved slots: %d %v", again, ok)
	}
	hub.playerRemoved(0, "keeper")
	if hub.loads[0] != 0 || hub.reservationCounts[0] != maxWorldSessions-1 {
		t.Fatalf("removing a present character did not free its slot: loads=%v reservations=%v", hub.loads, hub.reservationCounts)
	}
	if next, ok := hub.assignSlot("keeper", now.Add(time.Hour)); !ok || next != 0 {
		t.Fatalf("removed character was not reassigned to available capacity: slot=%d ok=%v", next, ok)
	}
}

func TestRealmHubReleasesReservationsAndExpiresStaleTickets(t *testing.T) {
	hub := newRealmHub([]*worldEndpoint{{}, {}})
	now := time.Now()
	slot, ok := hub.assignSlot("keeper", now)
	if !ok || slot != 0 {
		t.Fatal("initial assignment failed")
	}
	if again, ok := hub.assignSlot("keeper", now.Add(time.Second)); !ok || again != slot {
		t.Fatalf("repeat ticket changed slot: %d %v", again, ok)
	}
	if hub.reservationCounts[0] != 1 {
		t.Fatalf("repeat ticket reserved twice: %v", hub.reservationCounts)
	}
	hub.releaseReservation("keeper", slot, now.Add(2*time.Second))
	if hub.reservationCounts[0] != 0 || len(hub.reservations) != 0 {
		t.Fatalf("released reservation remained: %v %v", hub.reservationCounts, hub.reservations)
	}
	for index := 0; index < maxWorldSessions; index++ {
		if _, ok := hub.assignSlot("fill-"+string(rune('a'+index)), now); !ok {
			t.Fatal("slot 0 could not be filled")
		}
	}
	if next, ok := hub.assignSlot("later", now.Add(ticketTTL+3*time.Second)); !ok || next != 0 {
		t.Fatalf("expired reservations kept slot full: slot=%d ok=%v", next, ok)
	}
}

func TestSnapshotBriefsRemoteGrowthAndKeepsSelfDetailed(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Growth = testGrowthProfile()
	world := newInstance(layout)
	world.growth.rng = rand.New(rand.NewSource(7))
	harness := &combatHarness{t: t, world: world, now: time.Now()}
	tokenA, _, joinedA := harness.join()
	tokenB, _, joinedB := harness.join()
	idA, idB := joinedA.SelfID, joinedB.SelfID
	harness.step(2)
	stateA := harness.snap(tokenA)
	var seenA, seenB *combatPlayerState
	for index := range stateA.Combat.Players {
		player := &stateA.Combat.Players[index]
		switch player.ID {
		case idA:
			seenA = player
		case idB:
			seenB = player
		}
	}
	if seenA == nil || seenB == nil {
		t.Fatalf("players missing from snapshot: %+v", stateA.Combat.Players)
	}
	if seenA.Growth == nil || seenA.Brief != nil || len(seenA.Growth.Bag) != 1 || seenA.Growth.Attack != 60 {
		t.Fatalf("self growth was not detailed: %+v", seenA)
	}
	if seenB.Growth != nil || seenB.Brief == nil || seenB.Brief.Level != 1 || seenB.Brief.Item != "item.moss_iron_spear" {
		t.Fatalf("remote growth was not brief: %+v", seenB)
	}

	rawA, err := json.Marshal(stateA)
	if err != nil {
		t.Fatal(err)
	}
	var generic map[string]any
	if err := json.Unmarshal(rawA, &generic); err != nil {
		t.Fatal(err)
	}
	combat := generic["combat"].(map[string]any)
	players := combat["players"].([]any)
	var remote map[string]any
	for _, entry := range players {
		record := entry.(map[string]any)
		if record["id"] == idB {
			remote = record
		}
	}
	growth := remote["growth"].(map[string]any)
	if len(growth) != 4 || growth["level"].(float64) != 1 || growth["item"] != "item.moss_iron_spear" || growth["body"] != "male" {
		t.Fatalf("remote growth leaked private fields or missed body: %+v", growth)
	}
	if gear, ok := growth["gear"].(map[string]any); !ok || len(gear) != 1 || gear["weapon"] != "item.moss_iron_spear" {
		t.Fatalf("remote gear brief mismatch: %+v", growth)
	}
	for _, hidden := range []string{"bag", "xp", "equipment", "attack", "defense", "max_hp"} {
		if _, ok := growth[hidden]; ok {
			t.Fatalf("remote growth leaked %s: %+v", hidden, growth)
		}
	}
	var decoded snapshot
	if err := json.Unmarshal(rawA, &decoded); err != nil {
		t.Fatal(err)
	}
	for _, player := range decoded.Combat.Players {
		if player.ID == idB && (player.Brief == nil || player.Growth != nil) {
			t.Fatalf("decoded remote brief mismatch: %+v", player)
		}
		if player.ID == idA && (player.Growth == nil || player.Brief != nil) {
			t.Fatalf("decoded self growth mismatch: %+v", player)
		}
	}
	// Viewer B sees their own detail and A's brief.
	stateB := harness.snap(tokenB)
	for _, player := range stateB.Combat.Players {
		if player.ID == idA && player.Brief == nil {
			t.Fatalf("viewer B did not get a brief for A: %+v", player)
		}
		if player.ID == idB && player.Growth == nil {
			t.Fatalf("viewer B did not get detailed self growth: %+v", player)
		}
	}
	// Remote position entries expose the character name only when set.
	stateA.Players[1].Name = "月下行者"
	encoded, _ := json.Marshal(stateA.Players[1])
	if !strings.Contains(string(encoded), `"name":"月下行者"`) {
		t.Fatalf("player name was not serialized: %s", encoded)
	}
}

func TestCombatSnapshotDeltaAndCoalescing(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Growth = testGrowthProfile()
	world := newInstance(layout)
	now := time.Now()
	peerA := newTestPeer(t)
	joinedA, code := world.attachWithCreation(peerA, "", true, now)
	if code != "" {
		t.Fatal(code)
	}
	if len(joinedA.Baseline.Combat.Players) != 1 || joinedA.Baseline.Combat.Players[0].ID != joinedA.SelfID {
		t.Fatalf("baseline was not complete: %+v", joinedA.Baseline.Combat.Players)
	}
	peerB := newTestPeer(t)
	joinedB, code := world.attachWithCreation(peerB, "", true, now)
	if code != "" {
		t.Fatal(code)
	}
	now = now.Add(tickPeriod)
	world.step(now)
	now = now.Add(tickPeriod)
	world.step(now)
	var state snapshot
	select {
	case state = <-peerA.state:
	default:
		t.Fatal("no snapshot was delivered to viewer A")
	}
	if len(state.Combat.Players) != 1 || state.Combat.Players[0].ID != joinedB.SelfID {
		t.Fatalf("new visible player was not sent as a delta: %+v", state.Combat.Players)
	}
	if state.Combat.Players[0].Brief == nil || state.Combat.Players[0].Growth != nil {
		t.Fatalf("remote delta was not briefed: %+v", state.Combat.Players[0])
	}

	// A combat change in a snapshot that is replaced before delivery must be
	// folded into the next snapshot by coalescing.
	playerB := world.players[joinedB.ResumeToken]
	playerB.fighter.hp = 70
	now = now.Add(tickPeriod)
	world.step(now)
	now = now.Add(tickPeriod)
	world.step(now)
	now = now.Add(tickPeriod)
	world.step(now)
	now = now.Add(tickPeriod)
	world.step(now)
	state = <-peerA.state
	foundB := false
	for _, entry := range state.Combat.Players {
		if entry.ID == joinedB.SelfID {
			foundB = true
			if entry.HP != 70 {
				t.Fatalf("coalesced delta lost updated hp: %+v", entry)
			}
		}
	}
	if !foundB {
		t.Fatalf("coalesced snapshot dropped an undelivered player update: %+v", state.Combat.Players)
	}

	now = now.Add(tickPeriod)
	world.step(now)
	now = now.Add(tickPeriod)
	world.step(now)
	state = <-peerA.state
	if len(state.Combat.Players) != 0 {
		t.Fatalf("unchanged combat state was resent: %+v", state.Combat.Players)
	}
}
