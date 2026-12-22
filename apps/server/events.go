package main

import (
	"fmt"
	"math"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

const (
	eventEffectXPBonus      = "xp_bonus"
	maxEventXPBonusPercent  = 200
	maxFeedAnnouncements    = 3
	maxFeedEvents           = 4
	maxAnnouncementRunes    = 60
	maxAnnouncementViewRune = 120
	maxBulletinRemainingS   = 86400
)

// eventRules is the server view of a scheduled realm event compiled from
// content/events. The operating window itself lives in PostgreSQL so it
// survives restarts and is changed only through audited operations.
type eventRules struct {
	ID              string `json:"id"`
	DisplayName     string `json:"display_name"`
	Summary         string `json:"summary"`
	DurationSeconds int    `json:"duration_seconds"`
	XPBonusPercent  int    `json:"xp_bonus_percent"`
}

func validateEventRules(id string, rules eventRules) error {
	if rules.ID != id || id == "" || len(id) > 64 {
		return fmt.Errorf("event definition %q has mismatched id %q", id, rules.ID)
	}
	nameLen := utf8.RuneCountInString(rules.DisplayName)
	summaryLen := utf8.RuneCountInString(rules.Summary)
	if nameLen < 1 || nameLen > 24 || summaryLen < 1 || summaryLen > 120 {
		return fmt.Errorf("event definition %s has invalid display name or summary", id)
	}
	if rules.DurationSeconds < 30 || rules.DurationSeconds > 3600 {
		return fmt.Errorf("event definition %s duration_seconds is out of range", id)
	}
	if rules.XPBonusPercent < 1 || rules.XPBonusPercent > maxEventXPBonusPercent {
		return fmt.Errorf("event definition %s xp_bonus_percent is out of range", id)
	}
	return nil
}

type announcementView struct {
	ID   string `json:"id"`
	Text string `json:"text"`
	Kind string `json:"kind"`
}

type eventView struct {
	ID             string `json:"id"`
	DisplayName    string `json:"display_name"`
	Summary        string `json:"summary"`
	RemainingS     int    `json:"remaining_s"`
	XPBonusPercent int    `json:"xp_bonus_percent"`
}

type bulletinView struct {
	Announcements []announcementView `json:"announcements"`
	Events        []eventView        `json:"events"`
}

type bulletinMessage struct {
	Type          string             `json:"type"`
	Announcements []announcementView `json:"announcements"`
	Events        []eventView        `json:"events"`
}

type announcementRecord struct {
	ID        string
	Text      string
	Kind      string
	ExpiresAt time.Time
}

type eventRecord struct {
	ID     string
	EndsAt time.Time
}

// realmFeed is the latest operational bulletin payload loaded by the
// asynchronous world poller and applied on the instance goroutine.
type realmFeed struct {
	Announcements []announcementRecord
	Events        []eventRecord
}

type activeFeedEvent struct {
	rules  eventRules
	endsAt time.Time
}

func emptyBulletin() bulletinView {
	return bulletinView{Announcements: []announcementView{}, Events: []eventView{}}
}

func normalizeAnnouncementText(value string) (string, bool) {
	if !utf8.ValidString(value) {
		return "", false
	}
	trimmed := strings.TrimSpace(value)
	count := utf8.RuneCountInString(trimmed)
	if count < 1 || count > maxAnnouncementRunes {
		return "", false
	}
	for _, char := range trimmed {
		if unicode.IsControl(char) {
			return "", false
		}
	}
	return trimmed, true
}

func normalizeAnnouncementKind(value string) (string, bool) {
	if value == "" {
		return "normal", true
	}
	if value == "normal" || value == "urgent" {
		return value, true
	}
	return "", false
}

func feedFingerprint(announcements []announcementView, events []activeFeedEvent) string {
	var builder strings.Builder
	for _, announcement := range announcements {
		builder.WriteString("a:")
		builder.WriteString(announcement.ID)
		builder.WriteByte('|')
		builder.WriteString(announcement.Kind)
		builder.WriteByte('|')
		builder.WriteString(announcement.Text)
		builder.WriteByte('\n')
	}
	for _, event := range events {
		builder.WriteString("e:")
		builder.WriteString(event.rules.ID)
		builder.WriteByte('|')
		builder.WriteString(strconv.FormatInt(event.endsAt.UnixNano(), 10))
		builder.WriteByte('\n')
	}
	return builder.String()
}

// applyRealmFeed replaces the instance's active announcements and event
// windows and pushes a bulletin to connected players only when the content
// actually changed. Invalid, expired or unknown records are ignored.
func (w *instance) applyRealmFeed(feed realmFeed, now time.Time) {
	announcements := make([]announcementView, 0, maxFeedAnnouncements)
	seenAnnouncements := make(map[string]bool, len(feed.Announcements))
	for _, record := range feed.Announcements {
		if len(announcements) >= maxFeedAnnouncements {
			break
		}
		if record.ID == "" || len(record.ID) > 64 || seenAnnouncements[record.ID] ||
			!utf8.ValidString(record.Text) || utf8.RuneCountInString(record.Text) > maxAnnouncementViewRune ||
			!record.ExpiresAt.After(now) {
			continue
		}
		kind := record.Kind
		if kind != "urgent" {
			kind = "normal"
		}
		seenAnnouncements[record.ID] = true
		announcements = append(announcements, announcementView{ID: record.ID, Text: record.Text, Kind: kind})
	}

	events := make([]activeFeedEvent, 0, maxFeedEvents)
	seenEvents := make(map[string]bool, len(feed.Events))
	for _, record := range feed.Events {
		if len(events) >= maxFeedEvents || seenEvents[record.ID] || !record.EndsAt.After(now) {
			continue
		}
		rules, ok := w.events[record.ID]
		if !ok {
			continue
		}
		seenEvents[record.ID] = true
		events = append(events, activeFeedEvent{rules: rules, endsAt: record.EndsAt})
	}
	sort.Slice(events, func(i, j int) bool { return events[i].rules.ID < events[j].rules.ID })

	fingerprint := feedFingerprint(announcements, events)
	if fingerprint == w.feedFingerprint {
		return
	}
	w.feedAnnouncements = announcements
	w.feedEvents = events
	w.feedFingerprint = fingerprint
	w.broadcastBulletin(now)
}

// pruneFeed drops event windows that have ended so reward calculations stop at
// the authoritative boundary even before the next database poll arrives.
func (w *instance) pruneFeed(now time.Time) {
	if len(w.feedEvents) == 0 {
		return
	}
	kept := w.feedEvents[:0]
	for _, event := range w.feedEvents {
		if now.Before(event.endsAt) {
			kept = append(kept, event)
		}
	}
	if len(kept) == len(w.feedEvents) {
		return
	}
	w.feedEvents = append([]activeFeedEvent(nil), kept...)
	w.feedFingerprint = feedFingerprint(w.feedAnnouncements, w.feedEvents)
	w.broadcastBulletin(now)
}

func (w *instance) eventBonusPercent() int {
	total := 0
	for _, event := range w.feedEvents {
		total += event.rules.XPBonusPercent
	}
	if total > maxEventXPBonusPercent {
		total = maxEventXPBonusPercent
	}
	return total
}

// eventKillXP applies active event bonuses only to monster kill rewards;
// quest turn-ins keep their authored amount.
func (w *instance) eventKillXP(base int) int {
	if base <= 0 {
		return base
	}
	bonus := w.eventBonusPercent()
	if bonus <= 0 {
		return base
	}
	return base + base*bonus/100
}

func (w *instance) bulletinAt(now time.Time) bulletinView {
	view := emptyBulletin()
	view.Announcements = append(view.Announcements, w.feedAnnouncements...)
	for _, event := range w.feedEvents {
		remaining := int64(math.Ceil(event.endsAt.Sub(now).Seconds()))
		if remaining <= 0 {
			continue
		}
		if remaining > maxBulletinRemainingS {
			remaining = maxBulletinRemainingS
		}
		view.Events = append(view.Events, eventView{
			ID: event.rules.ID, DisplayName: event.rules.DisplayName, Summary: event.rules.Summary,
			RemainingS: int(remaining), XPBonusPercent: event.rules.XPBonusPercent,
		})
	}
	return view
}

func (w *instance) broadcastBulletin(now time.Time) {
	view := w.bulletinAt(now)
	message := bulletinMessage{
		Type: "bulletin", Announcements: view.Announcements, Events: view.Events,
	}
	for _, p := range w.players {
		if p.connection == nil || p.connection.ctx.Err() != nil || p.connection.bulletin == nil {
			continue
		}
		channel := p.connection.bulletin
		select {
		case channel <- message:
		default:
			select {
			case <-channel:
			default:
			}
			select {
			case channel <- message:
			default:
			}
		}
	}
}
