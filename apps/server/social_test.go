package main

import (
	"context"
	"testing"
	"time"
)

func socialTestPlayer(id, name string, x float64) *player {
	return &player{position: position{ID: id, Name: name, X: x}, fighter: &fighter{hp: 80, maxHP: 100},
		connection: &peer{ctx: context.Background(), social: make(chan any, 16)}}
}
func socialNotes(t *testing.T, p *peer) []map[string]string {
	t.Helper()
	notes := []map[string]string{}
	for len(p.social) > 0 {
		notes = append(notes, (<-p.social).(map[string]string))
	}
	return notes
}
func TestSocialPartyAndChat(t *testing.T) {
	w := &instance{}
	a, b, c := socialTestPlayer("a", "洛青", 0), socialTestPlayer("b", "听雨", 2), socialTestPlayer("c", "远客", 40)
	w.players = map[string]*player{"a": a, "b": b, "c": c}
	now := time.Now()
	w.social("a", a.connection, socialRequest{Action: "invite", Value: "b"}, now)
	invite := socialNotes(t, b.connection)
	if len(invite) != 1 || invite[0]["action"] != "invite" || invite[0]["name"] != "洛青" {
		t.Fatalf("unexpected invite: %v", invite)
	}
	w.social("b", b.connection, socialRequest{Action: "accept", Value: "a"}, now.Add(time.Second))
	if len(a.partyView()) != 2 || b.party != a.party || a.partyView()[1].Name != "听雨" {
		t.Fatalf("party did not form: %v", a.partyView())
	}
	socialNotes(t, a.connection)
	socialNotes(t, b.connection)
	w.social("a", a.connection, socialRequest{Action: "party_chat", Value: "桥头集合"}, now.Add(2*time.Second))
	for _, p := range []*player{a, b} {
		notes := socialNotes(t, p.connection)
		if len(notes) != 1 || notes[0]["value"] != "桥头集合" {
			t.Fatalf("party chat missing for %s: %v", p.Name, notes)
		}
	}
	w.social("a", a.connection, socialRequest{Action: "chat", Value: "附近集合"}, now.Add(3*time.Second))
	if notes := socialNotes(t, b.connection); len(notes) != 1 {
		t.Fatalf("nearby chat missing: %v", notes)
	}
	if notes := socialNotes(t, c.connection); len(notes) != 0 {
		t.Fatalf("chat reached outside range: %v", notes)
	}
	w.social("b", b.connection, socialRequest{Action: "leave"}, now.Add(2*time.Second))
	if a.party != nil || b.party != nil {
		t.Fatal("party not cleared after both members left")
	}
}
func TestSocialInviteExpiresAndRejectsBadText(t *testing.T) {
	w := &instance{}
	a, b := socialTestPlayer("a", "洛青", 0), socialTestPlayer("b", "听雨", 1)
	w.players = map[string]*player{"a": a, "b": b}
	now := time.Now()
	w.social("a", a.connection, socialRequest{Action: "invite", Value: "b"}, now)
	socialNotes(t, b.connection)
	w.social("b", b.connection, socialRequest{Action: "accept", Value: "a"}, now.Add(31*time.Second))
	if a.party != nil || b.party != nil {
		t.Fatal("expired invite formed party")
	}
	socialNotes(t, b.connection)
	w.social("b", b.connection, socialRequest{Action: "chat", Value: "bad\nline"}, now.Add(40*time.Second))
	if notes := socialNotes(t, b.connection); len(notes) != 0 {
		t.Fatalf("control characters reached chat: %v", notes)
	}
}
