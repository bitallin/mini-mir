// Command phase7probe drives two real account tickets through the Phase 7
// duel and cooperative Crown Lord encounter against a running server and
// PostgreSQL database. It seeds only the map/level fixture, then uses only
// protocol 2 WebSocket messages and records receipts for the check script.
package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"math"
	"net/http"
	"os"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/coder/websocket"
	_ "github.com/jackc/pgx/v5/stdlib"
)

const (
	sourceMapID = "map.nightfall_ashroad"
	targetMapID = "map.crown_sanctum"
)

type hello struct {
	Type           string `json:"type"`
	Protocol       int    `json:"protocol"`
	ContentVersion string `json:"content_version"`
	Ticket         string `json:"ticket,omitempty"`
}

type moveMessage struct {
	Type     string  `json:"type"`
	InputSeq uint64  `json:"input_seq"`
	DX       float64 `json:"dx"`
	DZ       float64 `json:"dz"`
}

type actionMessage struct {
	Type      string  `json:"type"`
	ActionSeq uint64  `json:"action_seq"`
	Action    string  `json:"action"`
	Held      *bool   `json:"held,omitempty"`
	Target    *string `json:"target,omitempty"`
	ItemID    *string `json:"item_id,omitempty"`
	DropID    *string `json:"drop_id,omitempty"`
	RequestID *string `json:"request_id,omitempty"`
	SkillID   *string `json:"skill_id,omitempty"`
	PortalID  *string `json:"portal_id,omitempty"`
}

type positionWire struct {
	ID string  `json:"id"`
	X  float64 `json:"x"`
	Z  float64 `json:"z"`
}

type checkpointWire struct {
	X        float64 `json:"x"`
	Z        float64 `json:"z"`
	Revision int64   `json:"revision"`
}

type combatPlayerWire struct {
	ID     string          `json:"id"`
	HP     int             `json:"hp"`
	MaxHP  int             `json:"max_hp"`
	Alive  bool            `json:"alive"`
	Target string          `json:"target"`
	Duel   string          `json:"duel"`
	Growth json.RawMessage `json:"growth"`
}

type growthWire struct {
	Level int `json:"level"`
	Bag   []struct {
		ID   string `json:"id"`
		Item string `json:"item"`
	} `json:"bag"`
}

type monsterWire struct {
	ID       string  `json:"id"`
	Template string  `json:"template"`
	X        float64 `json:"x"`
	Z        float64 `json:"z"`
	HP       int     `json:"hp"`
	MaxHP    int     `json:"max_hp"`
	State    string  `json:"state"`
	Target   string  `json:"target"`
}

type dropWire struct {
	ID    string  `json:"id"`
	Item  string  `json:"item"`
	X     float64 `json:"x"`
	Z     float64 `json:"z"`
	Owner string  `json:"owner"`
}

type eventWire struct {
	Seq     uint64 `json:"seq"`
	Tick    uint64 `json:"tick"`
	Kind    string `json:"kind"`
	Source  string `json:"source"`
	Target  string `json:"target"`
	Amount  int    `json:"amount"`
	Item    string `json:"item"`
	Drop    string `json:"drop"`
	Request string `json:"request"`
	Reason  string `json:"reason"`
	Level   int    `json:"level"`
}

type combatWire struct {
	Players  []combatPlayerWire `json:"players"`
	Monsters []monsterWire      `json:"monsters"`
	Drops    []dropWire         `json:"drops"`
	Events   []eventWire        `json:"events"`
}

type snapshotWire struct {
	Type       string          `json:"type"`
	ServerTick uint64          `json:"server_tick"`
	Players    []positionWire  `json:"players"`
	Checkpoint *checkpointWire `json:"checkpoint"`
	Combat     *combatWire     `json:"combat"`
}

type welcomeWire struct {
	Type     string       `json:"type"`
	Protocol int          `json:"protocol"`
	MapID    string       `json:"map_id"`
	SelfID   string       `json:"self_id"`
	Baseline snapshotWire `json:"baseline"`
}

type accountSession struct {
	Token string
}

type probeClient struct {
	label        string
	username     string
	characterID  string
	socialToken  string
	ticket       string
	wsPath       string
	conn         *websocket.Conn
	ctx          context.Context
	cancel       context.CancelFunc
	writeMu      sync.Mutex
	mu           sync.Mutex
	latest       snapshotWire
	combatPlayer map[string]combatPlayerWire
	hasLatest    bool
	inputSeq     uint64
	actionSeq    uint64
	lastSent     time.Time
	bytes        int64
	snapshots    int
	readErr      error
}

type eventLedger struct {
	mu     sync.Mutex
	seen   map[uint64]eventWire
	events []eventWire
}

func (l *eventLedger) add(events []eventWire) {
	l.mu.Lock()
	defer l.mu.Unlock()
	for _, event := range events {
		if event.Seq == 0 {
			continue
		}
		if _, ok := l.seen[event.Seq]; ok {
			continue
		}
		l.seen[event.Seq] = event
		l.events = append(l.events, event)
	}
}

func (l *eventLedger) list() []eventWire {
	l.mu.Lock()
	defer l.mu.Unlock()
	return append([]eventWire(nil), l.events...)
}

func (l *eventLedger) matching(pred func(eventWire) bool) []eventWire {
	out := []eventWire{}
	for _, event := range l.list() {
		if pred(event) {
			out = append(out, event)
		}
	}
	return out
}

func (l *eventLedger) wait(pred func(eventWire) bool, timeout time.Duration) (eventWire, error) {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		for _, event := range l.list() {
			if pred(event) {
				return event, nil
			}
		}
		time.Sleep(20 * time.Millisecond)
	}
	return eventWire{}, errors.New("timed out waiting for event")
}

func (c *probeClient) send(value any) error {
	c.writeMu.Lock()
	defer c.writeMu.Unlock()
	ctx, cancel := context.WithTimeout(c.ctx, 2*time.Second)
	defer cancel()
	raw, err := json.Marshal(value)
	if err != nil {
		return err
	}
	if err := c.conn.Write(ctx, websocket.MessageText, raw); err != nil {
		return err
	}
	c.mu.Lock()
	c.lastSent = time.Now()
	c.mu.Unlock()
	return nil
}

func (c *probeClient) keepAlive() {
	ticker := time.NewTicker(500 * time.Millisecond)
	defer ticker.Stop()
	for {
		select {
		case <-c.ctx.Done():
			return
		case <-ticker.C:
			c.mu.Lock()
			idle := time.Since(c.lastSent)
			c.mu.Unlock()
			if idle >= 700*time.Millisecond {
				_ = c.move(0, 0)
			}
		}
	}
}

func (c *probeClient) move(dx, dz float64) error {
	c.mu.Lock()
	c.inputSeq++
	seq := c.inputSeq
	c.mu.Unlock()
	return c.send(moveMessage{Type: "move", InputSeq: seq, DX: dx, DZ: dz})
}

func (c *probeClient) action(message actionMessage) error {
	c.mu.Lock()
	c.actionSeq++
	message.Type = "action"
	message.ActionSeq = c.actionSeq
	c.mu.Unlock()
	return c.send(message)
}

func (c *probeClient) view() (snapshotWire, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.latest, c.hasLatest
}

func (c *probeClient) readLoop(ledger *eventLedger) {
	for {
		_, data, err := c.conn.Read(c.ctx)
		if err != nil {
			c.mu.Lock()
			c.readErr = err
			c.mu.Unlock()
			return
		}
		var header struct {
			Type string `json:"type"`
		}
		if json.Unmarshal(data, &header) != nil || header.Type != "snapshot" {
			continue
		}
		var snapshot snapshotWire
		if json.Unmarshal(data, &snapshot) != nil {
			continue
		}
		c.mu.Lock()
		if snapshot.Combat != nil {
			if c.combatPlayer == nil {
				c.combatPlayer = make(map[string]combatPlayerWire)
			}
			for _, player := range snapshot.Combat.Players {
				c.combatPlayer[player.ID] = player
			}
			merged := make([]combatPlayerWire, 0, len(c.combatPlayer))
			for _, player := range c.combatPlayer {
				merged = append(merged, player)
			}
			snapshot.Combat.Players = merged
		}
		c.latest = snapshot
		c.hasLatest = true
		c.bytes += int64(len(data))
		c.snapshots++
		c.mu.Unlock()
		if snapshot.Combat != nil {
			ledger.add(snapshot.Combat.Events)
		}
	}
}

func (c *probeClient) selfState() (positionWire, combatPlayerWire, bool) {
	snapshot, ok := c.view()
	if !ok {
		return positionWire{}, combatPlayerWire{}, false
	}
	var self positionWire
	for _, player := range snapshot.Players {
		if player.ID == c.characterID {
			self = player
			break
		}
	}
	var fighter combatPlayerWire
	if snapshot.Combat != nil {
		for _, player := range snapshot.Combat.Players {
			if player.ID == c.characterID {
				fighter = player
				break
			}
		}
	}
	return self, fighter, true
}

func (c *probeClient) selfPosition() (positionWire, bool) {
	self, _, ok := c.selfState()
	if !ok || self.ID == "" {
		return positionWire{}, false
	}
	return self, true
}

func (c *probeClient) selfFighter() (combatPlayerWire, bool) {
	_, fighter, ok := c.selfState()
	if !ok || fighter.ID == "" {
		return combatPlayerWire{}, false
	}
	return fighter, true
}

func (c *probeClient) growth() growthWire {
	fighter, ok := c.selfFighter()
	if !ok || len(fighter.Growth) == 0 {
		return growthWire{}
	}
	var growth growthWire
	_ = json.Unmarshal(fighter.Growth, &growth)
	return growth
}

func (c *probeClient) waitPosition(timeout time.Duration) (positionWire, error) {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if pos, ok := c.selfPosition(); ok {
			return pos, nil
		}
		time.Sleep(20 * time.Millisecond)
	}
	return positionWire{}, fmt.Errorf("%s: no snapshot position", c.label)
}

func (c *probeClient) waitAlive(timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if fighter, ok := c.selfFighter(); ok && fighter.Alive && fighter.HP > 0 {
			return nil
		}
		time.Sleep(30 * time.Millisecond)
	}
	fighter, ok := c.selfFighter()
	snapshot, has := c.view()
	c.mu.Lock()
	readErr := c.readErr
	c.mu.Unlock()
	return fmt.Errorf("%s: did not respawn alive (fighter=%+v ok=%v has=%v tick=%d players=%d readErr=%v)",
		c.label, fighter, ok, has, snapshot.ServerTick, len(snapshot.Players), readErr)
}

func (c *probeClient) moveTo(target [2]float64, timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	ticker := time.NewTicker(50 * time.Millisecond)
	defer ticker.Stop()
	for {
		pos, ok := c.selfPosition()
		if ok {
			dx, dz := target[0]-pos.X, target[1]-pos.Z
			dist := math.Hypot(dx, dz)
			if dist <= 0.30 {
				_ = c.move(0, 0)
				return nil
			}
			_ = c.move(dx/dist, dz/dist)
		}
		if time.Now().After(deadline) {
			pos, _ := c.selfPosition()
			_ = c.move(0, 0)
			return fmt.Errorf("%s: timed out moving to %v from (%.2f,%.2f)", c.label, target, pos.X, pos.Z)
		}
		<-ticker.C
	}
}

func (c *probeClient) route(points [][2]float64, timeout time.Duration) error {
	for _, point := range points {
		if err := c.moveTo(point, timeout); err != nil {
			return err
		}
	}
	return nil
}

func (c *probeClient) moveTowardPoint(x, z, stopDistance float64, timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	ticker := time.NewTicker(50 * time.Millisecond)
	defer ticker.Stop()
	for {
		pos, ok := c.selfPosition()
		if ok {
			dx, dz := x-pos.X, z-pos.Z
			dist := math.Hypot(dx, dz)
			if dist <= stopDistance {
				_ = c.move(0, 0)
				return nil
			}
			_ = c.move(dx/dist, dz/dist)
		}
		if time.Now().After(deadline) {
			_ = c.move(0, 0)
			pos, _ := c.selfPosition()
			fighter, _ := c.selfFighter()
			snapshot, _ := c.view()
			c.mu.Lock()
			readErr := c.readErr
			c.mu.Unlock()
			return fmt.Errorf("%s: timed out approaching (%.2f,%.2f) from (%.2f,%.2f) alive=%v hp=%d tick=%d readErr=%v",
				c.label, x, z, pos.X, pos.Z, fighter.Alive, fighter.HP, snapshot.ServerTick, readErr)
		}
		<-ticker.C
	}
}

func ptrBool(value bool) *bool       { return &value }
func ptrString(value string) *string { return &value }

func httpJSON(client *http.Client, method, url, token string, body any, out any) (int, []byte, error) {
	var reader io.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		if err != nil {
			return 0, nil, err
		}
		reader = bytes.NewReader(raw)
	}
	request, err := http.NewRequest(method, url, reader)
	if err != nil {
		return 0, nil, err
	}
	if body != nil {
		request.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		request.Header.Set("Authorization", "Bearer "+token)
	}
	response, err := client.Do(request)
	if err != nil {
		return 0, nil, err
	}
	defer response.Body.Close()
	raw, _ := io.ReadAll(response.Body)
	if out != nil && len(raw) > 0 {
		if err := json.Unmarshal(raw, out); err != nil {
			return response.StatusCode, raw, err
		}
	}
	return response.StatusCode, raw, nil
}

func randomHex(n int) string {
	raw := make([]byte, n)
	if _, err := rand.Read(raw); err != nil {
		panic(err)
	}
	return hex.EncodeToString(raw)
}

func provision(baseURL, suffix string, index int, client *http.Client) (*probeClient, error) {
	label := "ab"[index : index+1]
	username := fmt.Sprintf("arena_%s_%s", suffix, label)
	var registered struct {
		Session accountSession `json:"session"`
	}
	status, raw, err := httpJSON(client, "POST", baseURL+"/api/v1/accounts", "",
		map[string]string{"username": username, "password": "nightfall1"}, &registered)
	if err != nil || status != http.StatusCreated || registered.Session.Token == "" {
		return nil, fmt.Errorf("register %s: status=%d err=%v body=%s", username, status, err, raw)
	}
	name := "斗士" + strings.ToUpper(label) + suffix[len(suffix)-3:]
	var created struct {
		Character struct {
			ID string `json:"id"`
		} `json:"character"`
	}
	status, raw, err = httpJSON(client, "POST", baseURL+"/api/v1/characters", registered.Session.Token,
		map[string]string{"name": name}, &created)
	if err != nil || status != http.StatusCreated || created.Character.ID == "" {
		return nil, fmt.Errorf("create character %s: status=%d err=%v body=%s", username, status, err, raw)
	}
	return &probeClient{
		label: label, username: username, characterID: created.Character.ID,
		socialToken: registered.Session.Token,
	}, nil
}

func seedFixture(ctx context.Context, db *sql.DB, characterID string, level int, x, z float64) error {
	progress, err := json.Marshal(map[string]any{
		"level": level, "xp": 0,
		"bag":      []map[string]string{{"id": "starter", "item": "item.moss_iron_spear"}},
		"equipped": "starter",
	})
	if err != nil {
		return err
	}
	result, err := db.ExecContext(ctx, `UPDATE characters
		SET map_id=$1, position_x=$2, position_z=$3, progress_state=$4::jsonb,
			combat_state=NULL, quest_state=NULL
		WHERE character_id=$5`, targetMapID, x, z, string(progress), characterID)
	if err != nil {
		return err
	}
	affected, err := result.RowsAffected()
	if err != nil || affected != 1 {
		return fmt.Errorf("fixture update affected %d rows (err=%v)", affected, err)
	}
	return nil
}

func enterCharacter(baseURL string, client *http.Client, session *probeClient) error {
	var entered struct {
		Ticket string `json:"ticket"`
		WSPath string `json:"ws_path"`
		MapID  string `json:"map_id"`
	}
	status, raw, err := httpJSON(client, "POST", baseURL+"/api/v1/characters/"+session.characterID+"/enter",
		session.socialToken, nil, &entered)
	if err != nil || status != http.StatusOK || entered.Ticket == "" || entered.WSPath == "" {
		return fmt.Errorf("enter %s: status=%d err=%v body=%s", session.label, status, err, raw)
	}
	if entered.MapID != targetMapID || !strings.Contains(entered.WSPath, "map="+targetMapID) {
		return fmt.Errorf("enter %s: unexpected map ticket %+v", session.label, entered)
	}
	session.ticket = entered.Ticket
	session.wsPath = entered.WSPath
	return nil
}

func joinWorld(ctx context.Context, baseURL, contentVersion string, session *probeClient, ledger *eventLedger) error {
	wsURL := "ws" + strings.TrimPrefix(baseURL, "http") + session.wsPath
	conn, _, err := websocket.Dial(ctx, wsURL, nil)
	if err != nil {
		return fmt.Errorf("%s dial: %w", session.label, err)
	}
	conn.SetReadLimit(1 << 20)
	session.conn = conn
	session.ctx, session.cancel = context.WithCancel(ctx)
	if err := session.send(hello{
		Type: "hello", Protocol: 2, ContentVersion: contentVersion, Ticket: session.ticket,
	}); err != nil {
		return fmt.Errorf("%s hello: %w", session.label, err)
	}
	// Wait for welcome before starting the snapshot loop.
	deadline := time.Now().Add(5 * time.Second)
	for {
		if time.Now().After(deadline) {
			return fmt.Errorf("%s: welcome timed out", session.label)
		}
		readCtx, cancel := context.WithDeadline(session.ctx, deadline)
		_, data, err := conn.Read(readCtx)
		cancel()
		if err != nil {
			return fmt.Errorf("%s welcome read: %w", session.label, err)
		}
		var header struct {
			Type string `json:"type"`
			Code string `json:"code"`
		}
		_ = json.Unmarshal(data, &header)
		if header.Type == "rejected" {
			return fmt.Errorf("%s: join rejected: %s", session.label, header.Code)
		}
		if header.Type != "welcome" {
			continue
		}
		var welcome welcomeWire
		if err := json.Unmarshal(data, &welcome); err != nil {
			return fmt.Errorf("%s welcome decode: %w", session.label, err)
		}
		if welcome.MapID != targetMapID || welcome.SelfID != session.characterID {
			return fmt.Errorf("%s: welcome mismatch map=%s self=%s", session.label, welcome.MapID, welcome.SelfID)
		}
		session.mu.Lock()
		session.latest = welcome.Baseline
		if welcome.Baseline.Combat != nil {
			session.combatPlayer = make(map[string]combatPlayerWire, len(welcome.Baseline.Combat.Players))
			for _, player := range welcome.Baseline.Combat.Players {
				session.combatPlayer[player.ID] = player
			}
		}
		session.hasLatest = true
		session.mu.Unlock()
		if welcome.Baseline.Combat != nil {
			ledger.add(welcome.Baseline.Combat.Events)
		}
		break
	}
	go session.readLoop(ledger)
	go session.keepAlive()
	return nil
}

func closeClients(sessions []*probeClient) {
	for _, session := range sessions {
		if session.cancel != nil {
			session.cancel()
		}
		if session.conn != nil {
			_ = session.conn.Close(websocket.StatusNormalClosure, "")
		}
	}
}

func waitUntil(timeout time.Duration, predicate func() bool) bool {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if predicate() {
			return true
		}
		time.Sleep(20 * time.Millisecond)
	}
	return false
}

func run(args []string) (map[string]any, error) {
	flags := flag.NewFlagSet("phase7probe", flag.ContinueOnError)
	baseURL := flags.String("url", "", "server base URL")
	contentPath := flags.String("content", "", "compiled server content bundle")
	databaseURL := flags.String("database-url", "", "PostgreSQL URL for fixture setup")
	outputPath := flags.String("output", "", "JSON output path (stdout when empty)")
	level := flags.Int("fixture-level", 10, "seeded character level for the encounter fixture")
	if err := flags.Parse(args); err != nil {
		return nil, err
	}
	if *baseURL == "" || *contentPath == "" || *databaseURL == "" {
		return nil, errors.New("-url, -content and -database-url are required")
	}
	if *level < 2 || *level > 10 {
		return nil, errors.New("-fixture-level must be 2..10")
	}
	contentRaw, err := os.ReadFile(*contentPath)
	if err != nil {
		return nil, err
	}
	var bundle struct {
		ContentVersion string `json:"content_version"`
	}
	if err := json.Unmarshal(contentRaw, &bundle); err != nil || bundle.ContentVersion == "" {
		return nil, errors.New("invalid content bundle")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 110*time.Second)
	defer cancel()
	db, err := sql.Open("pgx", *databaseURL)
	if err != nil {
		return nil, err
	}
	defer db.Close()
	httpClient := &http.Client{Timeout: 10 * time.Second}
	suffix := randomHex(3)
	var sessions []*probeClient
	for index := 0; index < 2; index++ {
		session, err := provision(*baseURL, suffix, index, httpClient)
		if err != nil {
			return nil, err
		}
		sessions = append(sessions, session)
	}
	defer closeClients(sessions)
	for _, session := range sessions {
		if err := seedFixture(ctx, db, session.characterID, *level, -23, -1); err != nil {
			return nil, fmt.Errorf("seed %s: %w", session.label, err)
		}
	}
	for _, session := range sessions {
		if err := enterCharacter(*baseURL, httpClient, session); err != nil {
			return nil, err
		}
	}
	ledger := &eventLedger{seen: make(map[uint64]eventWire)}
	for _, session := range sessions {
		if err := joinWorld(ctx, *baseURL, bundle.ContentVersion, session, ledger); err != nil {
			return nil, err
		}
	}
	a, b := sessions[0], sessions[1]
	for _, session := range sessions {
		if _, err := session.waitPosition(5 * time.Second); err != nil {
			return nil, err
		}
	}

	// Walk from the outpost spawn to the road outside the safe zone.
	roadPoints := [][2]float64{{-18, 0}, {-16, 0}}
	for _, session := range sessions {
		if err := session.route(roadPoints, 10*time.Second); err != nil {
			return nil, err
		}
	}

	// Duel 1: A invites B, B accepts, A attacks B until death.
	if err := a.action(actionMessage{Action: "duel", Target: ptrString(b.characterID)}); err != nil {
		return nil, err
	}
	if _, err := ledger.wait(func(event eventWire) bool {
		return event.Kind == "duel" && event.Reason == "requested" && event.Source == a.characterID && event.Target == b.characterID
	}, 3*time.Second); err != nil {
		return nil, fmt.Errorf("duel 1 invite: %w", err)
	}
	if err := b.action(actionMessage{Action: "duel", Target: ptrString(a.characterID)}); err != nil {
		return nil, err
	}
	if _, err := ledger.wait(func(event eventWire) bool {
		return event.Kind == "duel" && event.Reason == "started" && event.Source == b.characterID && event.Target == a.characterID
	}, 3*time.Second); err != nil {
		return nil, fmt.Errorf("duel 1 start: %w", err)
	}
	if !waitUntil(2*time.Second, func() bool {
		fa, oka := a.selfFighter()
		fb, okb := b.selfFighter()
		return oka && okb && fa.Duel == b.characterID && fb.Duel == a.characterID
	}) {
		return nil, errors.New("duel 1 snapshot did not expose the opponent")
	}
	if err := a.action(actionMessage{Action: "attack", Held: ptrBool(true)}); err != nil {
		return nil, err
	}
	finishedDeath, err := ledger.wait(func(event eventWire) bool {
		return event.Kind == "duel" && event.Reason == "finished" && event.Source == a.characterID && event.Target == b.characterID
	}, 12*time.Second)
	if err != nil {
		return nil, fmt.Errorf("duel 1 finish: %w", err)
	}
	_ = a.action(actionMessage{Action: "attack", Held: ptrBool(false)})
	if err := b.waitAlive(8 * time.Second); err != nil {
		return nil, fmt.Errorf("duel 1 respawn: %w", err)
	}
	if err := b.route([][2]float64{{-25, 0}, {-18, 0}, {-16, 0}}, 10*time.Second); err != nil {
		return nil, fmt.Errorf("duel 1 return: %w", err)
	}
	// Let the server process the respawn and settled duel cleanly before the next invite.
	if !waitUntil(3*time.Second, func() bool {
		fa, oka := a.selfFighter()
		fb, okb := b.selfFighter()
		return oka && okb && fa.Duel == "" && fb.Duel == "" && fb.Alive
	}) {
		return nil, errors.New("duel 1 did not clear after death")
	}

	// Duel 2: B invites A, A accepts and immediately forfeits.
	if err := b.action(actionMessage{Action: "duel", Target: ptrString(a.characterID)}); err != nil {
		return nil, err
	}
	if _, err := ledger.wait(func(event eventWire) bool {
		return event.Kind == "duel" && event.Reason == "requested" && event.Source == b.characterID && event.Target == a.characterID && event.Tick > finishedDeath.Tick
	}, 3*time.Second); err != nil {
		return nil, fmt.Errorf("duel 2 invite: %w", err)
	}
	if err := a.action(actionMessage{Action: "duel", Target: ptrString(b.characterID)}); err != nil {
		return nil, err
	}
	startedForfeit, err := ledger.wait(func(event eventWire) bool {
		return event.Kind == "duel" && event.Reason == "started" && event.Source == a.characterID && event.Target == b.characterID
	}, 3*time.Second)
	if err != nil {
		return nil, fmt.Errorf("duel 2 start: %w", err)
	}
	if err := a.action(actionMessage{Action: "duel", Target: ptrString("")}); err != nil {
		return nil, err
	}
	finishedForfeit, err := ledger.wait(func(event eventWire) bool {
		return event.Kind == "duel" && event.Reason == "finished" && event.Source == b.characterID &&
			event.Target == a.characterID && event.Tick >= startedForfeit.Tick
	}, 3*time.Second)
	if err != nil {
		return nil, fmt.Errorf("duel 2 forfeit: %w", err)
	}

	// Walk both players to the boss arena staging point.
	bossRoute := [][2]float64{
		{-14, 0}, {-8, 0}, {-2, 0}, {-1.8, -3.8}, {1, -4.4}, {4.5, -4.4},
		{6.5, -4}, {10, -4.5}, {13, -5.6}, {13.5, -6.5},
	}
	for _, session := range sessions {
		if err := session.route(bossRoute, 12*time.Second); err != nil {
			return nil, err
		}
	}
	// Wait for the boss to appear and approach within attack range.
	var bossID, bossTemplate string
	var bossMaxHP int
	if !waitUntil(8*time.Second, func() bool {
		for _, session := range sessions {
			snapshot, ok := session.view()
			if !ok || snapshot.Combat == nil {
				continue
			}
			for _, monster := range snapshot.Combat.Monsters {
				if monster.Template == "monster.crown_lord" {
					bossID, bossTemplate, bossMaxHP = monster.ID, monster.Template, monster.MaxHP
					return true
				}
			}
		}
		return false
	}) {
		return nil, errors.New("Crown Lord was not present in sanctum snapshots")
	}
	if bossID == "" || bossTemplate != "monster.crown_lord" || bossMaxHP != 2400 {
		return nil, fmt.Errorf("Crown Lord snapshot mismatch: id=%q template=%q max=%d", bossID, bossTemplate, bossMaxHP)
	}
	bossPos := func() (float64, float64, bool) {
		for _, session := range sessions {
			snapshot, ok := session.view()
			if !ok || snapshot.Combat == nil {
				continue
			}
			for _, monster := range snapshot.Combat.Monsters {
				if monster.ID == bossID {
					return monster.X, monster.Z, true
				}
			}
		}
		return 0, 0, false
	}
	closeDeadline := time.Now().Add(15 * time.Second)
	for {
		bx, bz, ok := bossPos()
		if !ok {
			return nil, errors.New("Crown Lord disappeared before closing")
		}
		allClose := true
		for _, session := range sessions {
			pos, ok := session.selfPosition()
			if !ok {
				continue
			}
			dx, dz := bx-pos.X, bz-pos.Z
			dist := math.Hypot(dx, dz)
			if dist > 1.85 {
				allClose = false
				if dist > 1e-6 {
					_ = session.move(dx/dist, dz/dist)
				}
			} else {
				_ = session.move(0, 0)
			}
		}
		if allClose {
			break
		}
		if time.Now().After(closeDeadline) {
			return nil, errors.New("players could not close to boss attack range")
		}
		time.Sleep(50 * time.Millisecond)
	}
	for _, session := range sessions {
		if err := session.action(actionMessage{Action: "target", Target: ptrString(bossID)}); err != nil {
			return nil, err
		}
		if err := session.action(actionMessage{Action: "attack", Held: ptrBool(true)}); err != nil {
			return nil, err
		}
	}
	enrageEvent, err := ledger.wait(func(event eventWire) bool {
		return event.Kind == "enrage" && event.Source == bossID
	}, 25*time.Second)
	if err != nil {
		return nil, fmt.Errorf("boss enrage: %w", err)
	}
	deathEvent, err := ledger.wait(func(event eventWire) bool {
		return event.Kind == "death" && event.Source == bossID
	}, 20*time.Second)
	if err != nil {
		return nil, fmt.Errorf("boss death: %w", err)
	}
	for _, session := range sessions {
		_ = session.action(actionMessage{Action: "attack", Held: ptrBool(false)})
	}
	for _, session := range sessions {
		if fighter, ok := session.selfFighter(); !ok || !fighter.Alive {
			return nil, fmt.Errorf("%s did not survive the cooperative boss fight", session.label)
		}
	}
	var drop dropWire
	if !waitUntil(4*time.Second, func() bool {
		for _, session := range sessions {
			snapshot, ok := session.view()
			if !ok || snapshot.Combat == nil {
				continue
			}
			for _, candidate := range snapshot.Combat.Drops {
				if candidate.Item == "item.crown_moonspine" {
					drop = candidate
					return true
				}
			}
		}
		return false
	}) {
		return nil, errors.New("contested epic drop did not appear")
	}
	if drop.ID == "" || drop.Owner != "" {
		return nil, fmt.Errorf("epic drop is not contested: %+v", drop)
	}
	for _, session := range sessions {
		if err := session.moveTowardPoint(drop.X, drop.Z, 1.1, 5*time.Second); err != nil {
			return nil, err
		}
	}
	requestA, requestB := "probe-"+randomHex(5)+"-a", "probe-"+randomHex(5)+"-b"
	var pickupWG sync.WaitGroup
	pickupErrs := make(chan error, 2)
	for index, session := range sessions {
		request := requestA
		if index == 1 {
			request = requestB
		}
		pickupWG.Add(1)
		go func(s *probeClient, requestID string) {
			defer pickupWG.Done()
			if err := s.action(actionMessage{Action: "pickup", DropID: ptrString(drop.ID), RequestID: ptrString(requestID)}); err != nil {
				pickupErrs <- err
			}
		}(session, request)
	}
	pickupWG.Wait()
	close(pickupErrs)
	for err := range pickupErrs {
		return nil, err
	}
	pickupEvent, err := ledger.wait(func(event eventWire) bool {
		return event.Kind == "pickup" && event.Drop == drop.ID
	}, 6*time.Second)
	if err != nil {
		return nil, fmt.Errorf("epic pickup confirmation: %w", err)
	}
	if pickupEvent.Item != "item.crown_moonspine" {
		return nil, fmt.Errorf("epic pickup item mismatch: %+v", pickupEvent)
	}
	var winner, loser *probeClient
	for _, session := range sessions {
		if session.characterID == pickupEvent.Source {
			winner = session
		} else {
			loser = session
		}
	}
	if winner == nil || loser == nil {
		return nil, fmt.Errorf("pickup source did not match either probe client: %+v", pickupEvent)
	}
	deniedEvent, err := ledger.wait(func(event eventWire) bool {
		return event.Kind == "denied" && event.Source == loser.characterID && event.Reason == "drop_gone" && event.Drop == drop.ID
	}, 5*time.Second)
	if err != nil {
		return nil, fmt.Errorf("losing contested pickup denial: %w", err)
	}
	// Wait for the contested pickup and queued audits to checkpoint.
	waitUntil(4*time.Second, func() bool {
		for _, session := range sessions {
			snapshot, ok := session.view()
			if !ok || snapshot.Checkpoint == nil || snapshot.Checkpoint.Revision < 4 {
				return false
			}
		}
		return true
	})
	time.Sleep(500 * time.Millisecond)

	type playerReceipt struct {
		Label       string   `json:"label"`
		Username    string   `json:"username"`
		CharacterID string   `json:"character_id"`
		Level       int      `json:"level"`
		BagItems    []string `json:"bag_items"`
		Alive       bool     `json:"alive"`
		HP          int      `json:"hp"`
		MaxHP       int      `json:"max_hp"`
		Revision    int64    `json:"checkpoint_revision"`
	}
	players := make([]playerReceipt, 0, len(sessions))
	for _, session := range sessions {
		fighter, _ := session.selfFighter()
		growth := session.growth()
		bag := make([]string, 0, len(growth.Bag))
		for _, item := range growth.Bag {
			bag = append(bag, item.Item)
		}
		sort.Strings(bag)
		snapshot, _ := session.view()
		var revision int64
		if snapshot.Checkpoint != nil {
			revision = snapshot.Checkpoint.Revision
		}
		players = append(players, playerReceipt{
			Label: session.label, Username: session.username, CharacterID: session.characterID,
			Level: growth.Level, BagItems: bag, Alive: fighter.Alive, HP: fighter.HP, MaxHP: fighter.MaxHP,
			Revision: revision,
		})
	}
	duelEvents := []map[string]any{}
	for _, event := range ledger.matching(func(event eventWire) bool { return event.Kind == "duel" }) {
		duelEvents = append(duelEvents, map[string]any{
			"tick": event.Tick, "source": event.Source, "target": event.Target, "reason": event.Reason,
		})
	}
	enrageCount := len(ledger.matching(func(event eventWire) bool { return event.Kind == "enrage" && event.Source == bossID }))
	// Wait for server metrics after the encounter; failures are non-fatal for the probe.
	var metrics json.RawMessage
	if status, raw, err := httpJSON(httpClient, "GET", *baseURL+"/metrics", "", nil, &metrics); err != nil || status != http.StatusOK {
		metrics = json.RawMessage(`{}`)
		_ = raw
	}
	receipts := make([]map[string]any, 0, len(sessions))
	for _, session := range sessions {
		receipts = append(receipts, map[string]any{
			"label": session.label, "username": session.username, "character_id": session.characterID,
			"snapshots": session.snapshots, "snapshot_bytes": session.bytes,
			"read_error": func() string {
				session.mu.Lock()
				defer session.mu.Unlock()
				if session.readErr != nil {
					return session.readErr.Error()
				}
				return ""
			}(),
		})
	}
	result := map[string]any{
		"result":          "pass",
		"content_version": bundle.ContentVersion,
		"players":         players,
		"duels": []map[string]any{
			{
				"outcome": "death", "winner": a.characterID, "loser": b.characterID,
				"finished_tick": finishedDeath.Tick,
			},
			{
				"outcome": "forfeit", "winner": b.characterID, "loser": a.characterID,
				"finished_tick": finishedForfeit.Tick,
			},
		},
		"duel_events": duelEvents,
		"boss": map[string]any{
			"monster_id": bossID, "monster": bossTemplate, "max_hp": bossMaxHP,
			"enrage":         map[string]any{"seen": true, "tick": enrageEvent.Tick, "count": enrageCount},
			"death":          map[string]any{"seen": true, "tick": deathEvent.Tick, "killer": deathEvent.Target},
			"epic_drop":      map[string]any{"drop_id": drop.ID, "item": drop.Item, "owner": drop.Owner},
			"pickup_winner":  pickupEvent.Source,
			"pickup_loser":   loser.characterID,
			"pickup_denied":  deniedEvent.Reason,
			"pickup_request": pickupEvent.Request,
			"finished_tick":  deathEvent.Tick,
		},
		"clients":    receipts,
		"metrics":    metrics,
		"fixture":    map[string]any{"level": *level, "map_id": targetMapID, "spawn": []float64{-23, -1}},
		"source_map": sourceMapID,
	}
	if *outputPath != "" {
		raw, err := json.MarshalIndent(result, "", "  ")
		if err != nil {
			return nil, err
		}
		if err := os.WriteFile(*outputPath, append(raw, '\n'), 0o644); err != nil {
			return nil, err
		}
		return nil, nil
	}
	return result, nil
}

func main() {
	result, err := run(os.Args[1:])
	if err != nil {
		fmt.Fprintln(os.Stderr, "phase7probe:", err)
		os.Exit(1)
	}
	if result == nil {
		return
	}
	raw, err := json.MarshalIndent(result, "", "  ")
	if err != nil {
		fmt.Fprintln(os.Stderr, "phase7probe:", err)
		os.Exit(1)
	}
	os.Stdout.Write(append(raw, '\n'))
}
