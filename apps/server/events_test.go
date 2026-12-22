package main

import (
	"encoding/json"
	"math/rand"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func testEventRules() map[string]eventRules {
	return map[string]eventRules{
		"event.ash_tide": {
			ID: "event.ash_tide", DisplayName: "灰烬潮汐",
			Summary:         "余烬潮汐漫过古道，击杀怪物获得的经验提升 50%。",
			DurationSeconds: 300, XPBonusPercent: 50,
		},
	}
}

func TestValidateEventRulesAndCompiledBundle(t *testing.T) {
	rules := testEventRules()
	if err := validateEventRules("event.ash_tide", rules["event.ash_tide"]); err != nil {
		t.Fatalf("valid event rejected: %v", err)
	}
	invalid := map[string]eventRules{
		"id mismatch": {
			ID: "event.other", DisplayName: "灰烬潮汐", Summary: "x", DurationSeconds: 300, XPBonusPercent: 50,
		},
		"empty name": {
			ID: "event.ash_tide", DisplayName: "", Summary: "x", DurationSeconds: 300, XPBonusPercent: 50,
		},
		"long summary": {
			ID: "event.ash_tide", DisplayName: "灰烬潮汐", Summary: strings.Repeat("字", 121),
			DurationSeconds: 300, XPBonusPercent: 50,
		},
		"short duration": {
			ID: "event.ash_tide", DisplayName: "灰烬潮汐", Summary: "x", DurationSeconds: 29, XPBonusPercent: 50,
		},
		"long duration": {
			ID: "event.ash_tide", DisplayName: "灰烬潮汐", Summary: "x", DurationSeconds: 3601, XPBonusPercent: 50,
		},
		"zero bonus": {
			ID: "event.ash_tide", DisplayName: "灰烬潮汐", Summary: "x", DurationSeconds: 300, XPBonusPercent: 0,
		},
		"large bonus": {
			ID: "event.ash_tide", DisplayName: "灰烬潮汐", Summary: "x", DurationSeconds: 300, XPBonusPercent: 201,
		},
	}
	for label, candidate := range invalid {
		if err := validateEventRules("event.ash_tide", candidate); err == nil {
			t.Fatalf("invalid event accepted (%s): %+v", label, candidate)
		}
	}

	version := strings.Repeat("a", 64)
	validPath := filepath.Join(t.TempDir(), "maps.json")
	valid := `{"schema_version":1,"content_version":"` + version + `","maps":{"map.test":{"bounds_m":[40,40],"interest_radius_m":8,"spawn_xz_m":[0,0]}},"events":{"event.ash_tide":{"id":"event.ash_tide","display_name":"灰烬潮汐","summary":"余烬潮汐","duration_seconds":300,"xp_bonus_percent":50}}}`
	if err := os.WriteFile(validPath, []byte(valid), 0o600); err != nil {
		t.Fatal(err)
	}
	configs, err := loadWorldConfigs(validPath, []string{"map.test"})
	if err != nil {
		t.Fatalf("valid event bundle rejected: %v", err)
	}
	loaded, ok := configs["map.test"].Layout.Events["event.ash_tide"]
	if !ok || loaded.XPBonusPercent != 50 || loaded.DurationSeconds != 300 || loaded.DisplayName != "灰烬潮汐" {
		t.Fatalf("compiled event rules not loaded: %+v", configs["map.test"].Layout.Events)
	}
	badPath := filepath.Join(t.TempDir(), "maps.json")
	bad := strings.Replace(valid, `"xp_bonus_percent":50`, `"xp_bonus_percent":0`, 1)
	if err := os.WriteFile(badPath, []byte(bad), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := loadWorldConfigs(badPath, []string{"map.test"}); err == nil {
		t.Fatal("bundle with invalid event rules was accepted")
	}
}

func newFeedTestPeer(t *testing.T) *peer {
	t.Helper()
	p := newTestPeer(t)
	p.bulletin = make(chan bulletinMessage, 4)
	return p
}

func TestBulletinWelcomeBroadcastAndEventExpiry(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Events = testEventRules()
	world := newInstance(layout)
	now := time.Now()
	first := newFeedTestPeer(t)
	joined, code := world.attachWithCreation(first, "", true, now)
	if code != "" {
		t.Fatal(code)
	}
	if joined.Bulletin.Announcements == nil || joined.Bulletin.Events == nil ||
		len(joined.Bulletin.Announcements) != 0 || len(joined.Bulletin.Events) != 0 {
		t.Fatalf("fresh welcome bulletin must carry empty arrays: %+v", joined.Bulletin)
	}
	feed := realmFeed{
		Announcements: []announcementRecord{{
			ID: "notice-1", Text: "今夜灰烬潮汐将至", Kind: "normal", ExpiresAt: now.Add(time.Minute),
		}},
		Events: []eventRecord{{ID: "event.ash_tide", EndsAt: now.Add(54 * time.Second)}},
	}
	world.applyRealmFeed(feed, now)
	var message bulletinMessage
	select {
	case message = <-first.bulletin:
	case <-time.After(time.Second):
		t.Fatal("feed change did not broadcast a bulletin")
	}
	if message.Type != "bulletin" || len(message.Announcements) != 1 ||
		message.Announcements[0].ID != "notice-1" || message.Announcements[0].Kind != "normal" {
		t.Fatalf("bulletin announcements mismatch: %+v", message)
	}
	if len(message.Events) != 1 || message.Events[0].ID != "event.ash_tide" ||
		message.Events[0].DisplayName != "灰烬潮汐" || message.Events[0].RemainingS != 54 ||
		message.Events[0].XPBonusPercent != 50 {
		t.Fatalf("bulletin event view mismatch: %+v", message.Events)
	}
	if !strings.Contains(message.Events[0].Summary, "经验") {
		t.Fatalf("bulletin event summary missing: %+v", message.Events[0])
	}
	// Joining while a feed is active receives the same state as a welcome baseline.
	second := newFeedTestPeer(t)
	joinedSecond, code := world.attachWithCreation(second, "", true, now.Add(time.Second))
	if code != "" {
		t.Fatal(code)
	}
	if len(joinedSecond.Bulletin.Announcements) != 1 || len(joinedSecond.Bulletin.Events) != 1 ||
		joinedSecond.Bulletin.Events[0].RemainingS != 53 {
		t.Fatalf("welcome baseline missed active bulletin: %+v", joinedSecond.Bulletin)
	}
	// Reapplying the same feed is silent.
	world.applyRealmFeed(feed, now.Add(2*time.Second))
	select {
	case unexpected := <-first.bulletin:
		t.Fatalf("unchanged feed broadcast a duplicate bulletin: %+v", unexpected)
	default:
	}
	// Expired events stop affecting rewards and broadcast their removal even
	// without waiting for the next database poll.
	afterExpiry := now.Add(55 * time.Second)
	world.step(afterExpiry)
	select {
	case message = <-first.bulletin:
	case <-time.After(time.Second):
		t.Fatal("local event expiry did not broadcast a bulletin")
	}
	if len(message.Events) != 0 || len(message.Announcements) != 1 {
		t.Fatalf("expired event bulletin mismatch: %+v", message)
	}
	if world.eventBonusPercent() != 0 || world.eventKillXP(25) != 25 {
		t.Fatalf("expired event still applied an XP bonus: %d %d", world.eventBonusPercent(), world.eventKillXP(25))
	}
	// Unknown events and expired announcements are ignored.
	unknown := realmFeed{
		Announcements: []announcementRecord{{ID: "expired", Text: "过期", Kind: "urgent", ExpiresAt: now}},
		Events:        []eventRecord{{ID: "event.unknown", EndsAt: afterExpiry.Add(time.Minute)}},
	}
	world.applyRealmFeed(unknown, afterExpiry)
	select {
	case message = <-first.bulletin:
	case <-time.After(time.Second):
		t.Fatal("clearing active announcements did not broadcast")
	}
	if len(message.Announcements) != 0 || len(message.Events) != 0 {
		t.Fatalf("invalid feed records leaked into bulletin: %+v", message)
	}
	// A content event not present in this instance is ignored.
	layoutNoEvents := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	plain := newInstance(layoutNoEvents)
	plain.applyRealmFeed(feed, now)
	if len(plain.feedEvents) != 0 || plain.eventBonusPercent() != 0 {
		t.Fatalf("instance without event definitions applied feed event: %+v", plain.feedEvents)
	}
}

func TestEventXPBonusAppliesToMonsterKills(t *testing.T) {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.Growth = testGrowthProfile()
	layout.Events = testEventRules()
	world := newInstance(layout)
	world.growth.rng = rand.New(rand.NewSource(7))
	harness := &combatHarness{t: t, world: world, now: time.Now()}
	token, peer, _ := harness.join()
	world.applyRealmFeed(realmFeed{
		Events: []eventRecord{{ID: "event.ash_tide", EndsAt: harness.now.Add(time.Minute)}},
	}, harness.now)
	if world.eventBonusPercent() != 50 || world.eventKillXP(25) != 37 || world.eventKillXP(60) != 90 {
		t.Fatalf("event XP rounding mismatch: bonus=%d 25->%d 60->%d",
			world.eventBonusPercent(), world.eventKillXP(25), world.eventKillXP(60))
	}
	harness.place(token, 6.4, 0)
	harness.killDummy(token, peer, 1)
	state := harness.snap(token)
	var xpEvents []combatEvent
	for _, event := range state.Combat.Events {
		if event.Kind == eventXP {
			xpEvents = append(xpEvents, event)
		}
	}
	if len(xpEvents) != 1 || xpEvents[0].Amount != 37 {
		t.Fatalf("event-boosted kill XP mismatch: %+v", xpEvents)
	}
	// Stopping the event restores the authored base reward.
	world.applyRealmFeed(realmFeed{}, harness.now.Add(time.Second))
	if world.eventBonusPercent() != 0 || world.eventKillXP(25) != 25 {
		t.Fatalf("stopped event kept XP bonus: %d", world.eventBonusPercent())
	}
	// Multiple active events stack but stay capped at 200%.
	layout2 := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout2.Events = map[string]eventRules{
		"event.a": {ID: "event.a", DisplayName: "甲", Summary: "x", DurationSeconds: 60, XPBonusPercent: 150},
		"event.b": {ID: "event.b", DisplayName: "乙", Summary: "x", DurationSeconds: 60, XPBonusPercent: 150},
	}
	stacked := newInstance(layout2)
	stackedNow := time.Now()
	stacked.applyRealmFeed(realmFeed{Events: []eventRecord{
		{ID: "event.a", EndsAt: stackedNow.Add(time.Minute)},
		{ID: "event.b", EndsAt: stackedNow.Add(time.Minute)},
	}}, stackedNow)
	if stacked.eventBonusPercent() != 200 || stacked.eventKillXP(100) != 300 {
		t.Fatalf("stacked event bonus was not capped: %d", stacked.eventBonusPercent())
	}
}

func TestBulletinWireShapeUsesSnakeCaseArrayFields(t *testing.T) {
	world := newInstance(testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}}))
	now := time.Now()
	view := world.bulletinAt(now)
	raw, err := json.Marshal(struct {
		Bulletin bulletinView `json:"bulletin"`
	}{Bulletin: view})
	if err != nil {
		t.Fatal(err)
	}
	if string(raw) != `{"bulletin":{"announcements":[],"events":[]}}` {
		t.Fatalf("empty bulletin JSON shape mismatch: %s", raw)
	}
}
