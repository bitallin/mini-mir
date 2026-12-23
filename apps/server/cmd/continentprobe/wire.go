// Command continentprobe drives real protocol-2 WebSocket clients and
// PostgreSQL fixtures through the First Continent acceptance routes: the fresh
// city/wilds loop, every portal, all ten bosses, and post-restart persistence.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"sync"
	"time"

	"github.com/coder/websocket"
)

const protocolVersion = 2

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
	NPCID     *string `json:"npc_id,omitempty"`
	PortalID  *string `json:"portal_id,omitempty"`
	Enabled   *bool   `json:"enabled,omitempty"`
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

type questWire struct {
	ID       string `json:"id"`
	Status   string `json:"status"`
	Progress []int  `json:"progress"`
}

type combatPlayerWire struct {
	ID      string          `json:"id"`
	HP      int             `json:"hp"`
	MaxHP   int             `json:"max_hp"`
	Alive   bool            `json:"alive"`
	Target  string          `json:"target"`
	Swing   int             `json:"swing"`
	Respawn int             `json:"respawn"`
	Auto    bool            `json:"auto"`
	Duel    string          `json:"duel"`
	Quest   *questWire      `json:"quest"`
	Growth  json.RawMessage `json:"growth"`
}

type growthWire struct {
	Level    int    `json:"level"`
	XP       int    `json:"xp"`
	XPNext   int    `json:"xp_next"`
	Attack   int    `json:"attack"`
	Equipped string `json:"equipped"`
	Bag      []struct {
		ID   string `json:"id"`
		Item string `json:"item"`
	} `json:"bag"`
}

type monsterWire struct {
	ID           string  `json:"id"`
	Template     string  `json:"template"`
	X            float64 `json:"x"`
	Z            float64 `json:"z"`
	HP           int     `json:"hp"`
	MaxHP        int     `json:"max_hp"`
	State        string  `json:"state"`
	Target       string  `json:"target"`
	Warning      int     `json:"warning"`
	WarningTotal int     `json:"warning_total"`
	Recover      int     `json:"recover"`
	AimX         float64 `json:"aim_x"`
	AimZ         float64 `json:"aim_z"`
	Respawn      int     `json:"respawn"`
	Shape        string  `json:"shape"`
	RadiusM      float64 `json:"radius_m"`
	AttackCount  int     `json:"attack_count"`
}

type dropWire struct {
	ID    string  `json:"id"`
	Item  string  `json:"item"`
	X     float64 `json:"x"`
	Z     float64 `json:"z"`
	Owner string  `json:"owner"`
}

type eventWire struct {
	Seq     uint64  `json:"seq"`
	Tick    uint64  `json:"tick"`
	Kind    string  `json:"kind"`
	Source  string  `json:"source"`
	Target  string  `json:"target"`
	Amount  int     `json:"amount"`
	Item    string  `json:"item"`
	Drop    string  `json:"drop"`
	Request string  `json:"request"`
	Reason  string  `json:"reason"`
	Level   int     `json:"level"`
	Quest   string  `json:"quest"`
	Skill   string  `json:"skill"`
	X       float64 `json:"x"`
	Z       float64 `json:"z"`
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

type transferNotice struct {
	MapID  string
	Portal string
}

type accountSession struct {
	Token string `json:"token"`
}

type eventLedger struct {
	mu     sync.Mutex
	seen   map[uint64]bool
	events []eventWire
}

func (l *eventLedger) add(events []eventWire) {
	l.mu.Lock()
	defer l.mu.Unlock()
	for _, event := range events {
		if event.Seq == 0 {
			continue
		}
		if l.seen[event.Seq] {
			continue
		}
		l.seen[event.Seq] = true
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
		time.Sleep(15 * time.Millisecond)
	}
	return eventWire{}, errors.New("timed out waiting for event")
}

type probeClient struct {
	label         string
	username      string
	password      string
	characterID   string
	characterName string
	socialToken   string
	ticket        string
	wsPath        string
	conn          *websocket.Conn
	ctx           context.Context
	cancel        context.CancelFunc
	writeMu       sync.Mutex
	mu            sync.Mutex
	latest        snapshotWire
	hasLatest     bool
	combatPlayers map[string]combatPlayerWire
	inputSeq      uint64
	actionSeq     uint64
	lastSent      time.Time
	bytes         int64
	snapshots     int
	readErr       error
	mapID         string
	transferCh    chan transferNotice
}

func (c *probeClient) send(value any) error {
	c.writeMu.Lock()
	defer c.writeMu.Unlock()
	if c.conn == nil || c.ctx == nil || c.ctx.Err() != nil {
		return fmt.Errorf("%s: connection closed", c.label)
	}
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

func (c *probeClient) keepAlive(conn *websocket.Conn, ctx context.Context) {
	ticker := time.NewTicker(300 * time.Millisecond)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			c.mu.Lock()
			idle := time.Since(c.lastSent) > 900*time.Millisecond
			c.mu.Unlock()
			if idle {
				// The server closes a WebSocket that sends no text frame for
				// five seconds; a zero move intent doubles as a safe heartbeat.
				_ = c.move(0, 0)
				continue
			}
			c.writeMu.Lock()
			if c.conn == conn && c.ctx == ctx && c.ctx.Err() == nil {
				pingCtx, cancel := context.WithTimeout(ctx, time.Second)
				_ = c.conn.Ping(pingCtx)
				cancel()
			}
			c.writeMu.Unlock()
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
	seq := c.actionSeq
	c.mu.Unlock()
	message.Type = "action"
	message.ActionSeq = seq
	return c.send(message)
}

func (c *probeClient) view() (snapshotWire, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if !c.hasLatest {
		return snapshotWire{}, false
	}
	return c.latest, true
}

func (c *probeClient) readLoop(conn *websocket.Conn, ctx context.Context, ledger *eventLedger) {
	defer func() {
		if c.transferCh != nil {
			select {
			case c.transferCh <- transferNotice{}:
			default:
			}
		}
	}()
	for {
		_, data, err := conn.Read(ctx)
		if err != nil {
			c.mu.Lock()
			c.readErr = err
			c.mu.Unlock()
			return
		}
		var header struct {
			Type   string `json:"type"`
			MapID  string `json:"map_id"`
			Portal string `json:"portal"`
		}
		if json.Unmarshal(data, &header) != nil {
			continue
		}
		switch header.Type {
		case "snapshot":
			var snapshot snapshotWire
			if json.Unmarshal(data, &snapshot) != nil {
				continue
			}
			c.mu.Lock()
			if snapshot.Combat != nil {
				visible := make(map[string]bool, len(snapshot.Players))
				for _, point := range snapshot.Players {
					visible[point.ID] = true
				}
				merged := make(map[string]combatPlayerWire, len(snapshot.Players))
				for id, player := range c.combatPlayers {
					if visible[id] {
						merged[id] = player
					}
				}
				for _, player := range snapshot.Combat.Players {
					if visible[player.ID] {
						merged[player.ID] = player
					}
				}
				players := make([]combatPlayerWire, 0, len(merged))
				ids := make([]string, 0, len(merged))
				for id := range merged {
					ids = append(ids, id)
				}
				sort.Strings(ids)
				for _, id := range ids {
					players = append(players, merged[id])
				}
				snapshot.Combat.Players = players
				c.combatPlayers = merged
			}
			c.latest = snapshot
			c.hasLatest = true
			c.bytes += int64(len(data))
			c.snapshots++
			c.mu.Unlock()
			if snapshot.Combat != nil {
				ledger.add(snapshot.Combat.Events)
			}
		case "transfer":
			if c.transferCh != nil {
				select {
				case c.transferCh <- transferNotice{MapID: header.MapID, Portal: header.Portal}:
				default:
				}
			}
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
	if json.Unmarshal(fighter.Growth, &growth) != nil {
		return growthWire{}
	}
	return growth
}

func (c *probeClient) quest() *questWire {
	fighter, ok := c.selfFighter()
	if !ok {
		return nil
	}
	return fighter.Quest
}

func (c *probeClient) monster(id string) (monsterWire, bool) {
	snapshot, ok := c.view()
	if !ok || snapshot.Combat == nil {
		return monsterWire{}, false
	}
	for _, monster := range snapshot.Combat.Monsters {
		if monster.ID == id {
			return monster, true
		}
	}
	return monsterWire{}, false
}

func (c *probeClient) monsters() []monsterWire {
	snapshot, ok := c.view()
	if !ok || snapshot.Combat == nil {
		return nil
	}
	return snapshot.Combat.Monsters
}

func (c *probeClient) drops() []dropWire {
	snapshot, ok := c.view()
	if !ok || snapshot.Combat == nil {
		return nil
	}
	return snapshot.Combat.Drops
}
