package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"math"
	"net/http"
	"sync/atomic"
	"time"

	"github.com/coder/websocket"
)

const (
	handshakeTimeout = 3 * time.Second
	writeTimeout     = time.Second
	readTimeout      = 5 * time.Second
)

type worldEndpoint struct {
	ctx            context.Context
	contentVersion string
	realmID        string
	mapID          string
	slot           int
	index          int
	hub            *realmHub
	commands       chan func(*instance)
	connections    chan struct{}
	store          *postgresStore
	writes         chan checkpoint
	results        chan checkpointResult
	spawnCounter   atomic.Uint64
	sessions       atomic.Int32
	stats          *tickStats
	checkpoints    *checkpointMetrics
	layout         mapLayout
	shutdown       chan chan error
	done           chan struct{}
	workerDone     chan struct{}
}

func newWorldEndpoint(ctx context.Context, config worldConfig, store *postgresStore) (*worldEndpoint, error) {
	return newWorldEndpointWithHub(ctx, config, store, nil, testRealm, 0)
}

func newWorldEndpointWithHub(ctx context.Context, config worldConfig, store *postgresStore, hub *realmHub, realmID string, slot int) (*worldEndpoint, error) {
	if store != nil {
		realmID = store.realmID
		slot = store.slot
	}
	if realmID == "" {
		realmID = testRealm
	}
	world := &worldEndpoint{
		ctx: ctx, contentVersion: config.ContentVersion, realmID: realmID, mapID: config.Layout.mapID(), slot: slot, hub: hub, stats: newTickStats(),
		commands: make(chan func(*instance), 128), connections: make(chan struct{}, 64), store: store, layout: config.Layout,
		shutdown: make(chan chan error), done: make(chan struct{}), workerDone: make(chan struct{}),
	}
	state := newInstance(config.Layout)
	state.realmID = realmID
	state.slot = slot
	state.hub = hub
	state.endpoint = world
	if store != nil {
		saved, err := store.loadMapCombat(ctx)
		if err != nil {
			return nil, fmt.Errorf("load map combat state: %w", err)
		}
		if state.combat != nil {
			state.combat.restoreMapCombat(saved)
		}
		if state.growth != nil {
			savedDrops, err := store.loadMapDrops(ctx)
			if err != nil {
				return nil, fmt.Errorf("load map drop state: %w", err)
			}
			if err := state.growth.restoreMapState(savedDrops); err != nil {
				return nil, fmt.Errorf("restore map drop state: %w", err)
			}
		}
		world.writes = make(chan checkpoint, 128)
		world.results = make(chan checkpointResult, 128)
		world.checkpoints = newCheckpointMetrics()
		state.writes = world.writes
		state.checkpoints = world.checkpoints
		go func() { defer close(world.workerDone); world.saveCheckpoints(store.save) }()
	} else {
		close(world.workerDone)
	}
	go world.run(state)
	return world, nil
}

func (h *worldEndpoint) run(state *instance) {
	ticker := time.NewTicker(tickPeriod)
	defer ticker.Stop()
	defer close(h.done)
	for {
		select {
		case <-h.ctx.Done():
			return
		case reply := <-h.shutdown:
			reply <- h.flushCheckpoints(state)
			return
		case <-ticker.C:
			now := time.Now()
			state.step(now)
			h.stats.observe(time.Since(now))
			h.sessions.Store(int32(state.connected()))
		case command := <-h.commands:
			command(state)
			h.sessions.Store(int32(state.connected()))
		case result := <-h.results:
			state.completeCheckpoint(result)
		}
	}
}

func (h *worldEndpoint) metricsSnapshot() worldMetrics {
	payload := worldMetrics{
		Tick: h.stats.summary(), Sessions: h.sessions.Load(), CommandQueue: len(h.commands),
	}
	if h.checkpoints != nil {
		payload.Checkpoints = h.checkpoints.summary(len(h.writes))
	}
	return payload
}

func (h *worldEndpoint) metrics(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, h.metricsSnapshot())
}

// flushCheckpoints freezes the world and catches up positions changed during an
// earlier in-flight write. It runs on the world goroutine until all writes finish.
func (h *worldEndpoint) flushCheckpoints(state *instance) error {
	for _, p := range state.players {
		if p.connection != nil {
			p.connection.cancel()
			p.connection = nil
		}
	}
	for {
		state.scheduleCheckpoints(time.Now(), true)
		pending := false
		for _, p := range state.players {
			if p.saveFailed {
				return fmt.Errorf("checkpoint failed for character %s", p.ID)
			}
			if state.writes != nil && (p.pendingSave || p.position != p.saved || p.transferring != nil ||
				state.combatDirty(p) || state.mapCombatDirty() || state.mapGrowthDirty() ||
				state.pendingPickup != nil || state.questDirty(p)) {
				pending = true
			}
		}
		if state.writes != nil && len(state.pendingAudits) > 0 {
			pending = true
		}
		if !pending {
			return nil
		}
		select {
		case result := <-h.results:
			state.completeCheckpoint(result)
		case <-h.ctx.Done():
			return h.ctx.Err()
		}
	}
}

func (h *worldEndpoint) stop(ctx context.Context) error {
	reply := make(chan error, 1)
	select {
	case h.shutdown <- reply:
	case <-h.done:
		return errors.New("world stopped before shutdown")
	case <-ctx.Done():
		return ctx.Err()
	}
	select {
	case err := <-reply:
		return err
	case <-ctx.Done():
		return ctx.Err()
	}
}

func (h *worldEndpoint) saveCheckpoints(save func(context.Context, checkpoint) (int64, error)) {
	for {
		select {
		case <-h.ctx.Done():
			return
		case point := <-h.writes:
			var span checkpointSpan
			if h.checkpoints != nil {
				span = h.checkpoints.begin(point.operationID)
			}
			for {
				attempt := time.Now()
				ctx, cancel := context.WithTimeout(h.ctx, 2*time.Second)
				revision, err := save(ctx, point)
				cancel()
				if h.checkpoints != nil {
					h.checkpoints.observeSave(time.Since(attempt))
				}
				if err == nil || errors.Is(err, errStaleRevision) || errors.Is(err, errOperationReuse) ||
					errors.Is(err, errWorldFenced) || errors.Is(err, errPickupClaimed) || errors.Is(err, sql.ErrNoRows) {
					if err != nil {
						log.Printf("checkpoint refused for character %s: %v", point.characterID, err)
					}
					select {
					case h.results <- checkpointResult{point, revision, err}:
						if h.checkpoints != nil {
							h.checkpoints.finish(span, err)
						}
					case <-h.ctx.Done():
						if h.checkpoints != nil {
							h.checkpoints.finish(span, h.ctx.Err())
						}
						return
					}
					break
				}
				if h.ctx.Err() != nil {
					if h.checkpoints != nil {
						h.checkpoints.finish(span, h.ctx.Err())
					}
					return
				}
				if h.checkpoints != nil {
					h.checkpoints.observeRetry()
				}
				log.Printf("checkpoint retry for character %s: %v", point.characterID, err)
				select {
				case <-time.After(250 * time.Millisecond):
				case <-h.ctx.Done():
					if h.checkpoints != nil {
						h.checkpoints.finish(span, h.ctx.Err())
					}
					return
				}
			}
		}
	}
}

type hello struct {
	Type           string `json:"type"`
	Protocol       int    `json:"protocol"`
	ContentVersion string `json:"content_version"`
	Ticket         string `json:"ticket,omitempty"`
	ResumeToken    string `json:"resume_token,omitempty"`
	CreationToken  string `json:"creation_token,omitempty"`
}

type move struct {
	Type     string   `json:"type"`
	InputSeq uint64   `json:"input_seq"`
	DX       *float64 `json:"dx"`
	DZ       *float64 `json:"dz"`
}

type actionMessage struct {
	Type           string   `json:"type"`
	ActionSeq      uint64   `json:"action_seq"`
	Action         string   `json:"action"`
	Held           *bool    `json:"held,omitempty"`
	Target         *string  `json:"target,omitempty"`
	ItemID         *string  `json:"item_id,omitempty"`
	DropID         *string  `json:"drop_id,omitempty"`
	RequestID      *string  `json:"request_id,omitempty"`
	SkillID        *string  `json:"skill_id,omitempty"`
	NPCID          *string  `json:"npc_id,omitempty"`
	PortalID       *string  `json:"portal_id,omitempty"`
	TitleID        *string  `json:"title_id,omitempty"`
	TalentID       *string  `json:"talent_id,omitempty"`
	GuildID        *string  `json:"guild_id,omitempty"`
	ArtifactID     *string  `json:"artifact_id,omitempty"`
	Enabled        *bool    `json:"enabled,omitempty"`
	Slot           *string  `json:"slot,omitempty"`
	Count          *int     `json:"count,omitempty"`
	Locked         *bool    `json:"locked,omitempty"`
	IncludePerfect *bool    `json:"include_perfect,omitempty"`
	Items          []string `json:"items,omitempty"`
	Rarities       []string `json:"rarities,omitempty"`
	Slots          []string `json:"slots,omitempty"`
	Mode           *string  `json:"mode,omitempty"`
	TargetMap      *string  `json:"target_map,omitempty"`
	WaypointID     *string  `json:"waypoint_id,omitempty"`
	X              *float64 `json:"x,omitempty"`
	Z              *float64 `json:"z,omitempty"`
}

type joinResult struct {
	welcome welcome
	code    string
	key     string
}

func (h *worldEndpoint) serve(w http.ResponseWriter, r *http.Request) {
	select {
	case h.connections <- struct{}{}:
		defer func() { <-h.connections }()
	default:
		http.Error(w, "world connection capacity reached", http.StatusServiceUnavailable)
		return
	}
	conn, err := websocket.Accept(w, r, nil)
	if err != nil {
		return
	}
	defer conn.CloseNow()
	conn.SetReadLimit(1024)

	ctx, cancel := context.WithCancel(h.ctx)
	defer cancel()
	p := &peer{ctx: ctx, cancel: cancel, state: make(chan snapshot, 1), notice: make(chan any, 1),
		social: make(chan any, 16), route: make(chan any, 8), bulletin: make(chan bulletinMessage, 1)}
	reply, code, sessionKey := h.join(conn, p)
	if code != "" {
		if writeMessage(ctx, conn, map[string]string{"type": "rejected", "code": code}) == nil {
			status := websocket.StatusPolicyViolation
			if code == "session_active" || code == "world_busy" || code == "world_timeout" || code == "world_full" || code == "storage_unavailable" {
				status = websocket.StatusTryAgainLater
			}
			conn.Close(status, code)
		}
		return
	}
	if writeMessage(ctx, conn, reply) != nil {
		return
	}
	go h.readInputs(conn, p, sessionKey)
	for {
		select {
		case <-ctx.Done():
			return
		case notice := <-p.notice:
			if writeMessage(ctx, conn, notice) == nil {
				// Give the client one poll interval to read the transfer metadata
				// before the close frame; a WebSocketPeer that observes the close
				// and the text frame in the same poll can drop the text frame.
				select {
				case <-time.After(35 * time.Millisecond):
				case <-ctx.Done():
				}
				_ = conn.Close(websocket.StatusNormalClosure, "transfer")
			}
			return
		case note := <-p.social:
			if writeMessage(ctx, conn, note) != nil {
				return
			}
		case route := <-p.route:
			if writeMessage(ctx, conn, route) != nil {
				return
			}
		case bulletin := <-p.bulletin:
			if writeMessage(ctx, conn, bulletin) != nil {
				return
			}
		case state := <-p.state:
			if writeMessage(ctx, conn, state) != nil {
				return
			}
		}
	}
}

func (h *worldEndpoint) join(conn *websocket.Conn, p *peer) (welcome, string, string) {
	ctx, cancel := context.WithTimeout(p.ctx, handshakeTimeout)
	defer cancel()
	var request hello
	if readMessage(ctx, conn, &request) != nil || request.Type != "hello" {
		return welcome{}, "invalid_hello", ""
	}
	if request.Protocol != protocolVersion {
		return welcome{}, "protocol_mismatch", ""
	}
	if request.ContentVersion != h.contentVersion {
		return welcome{}, "content_mismatch", ""
	}

	if request.Ticket != "" {
		if request.ResumeToken != "" || request.CreationToken != "" || !validToken(request.Ticket) {
			return welcome{}, "invalid_hello", ""
		}
		if h.store == nil {
			return welcome{}, "accounts_unavailable", ""
		}
		ticket, err := h.store.worldTicket(ctx, tokenDigest(request.Ticket), h.realmID, h.mapID, h.slot)
		if errors.Is(err, errTicketInvalid) {
			return welcome{}, "ticket_invalid", ""
		}
		if err != nil {
			log.Printf("world join ticket store unavailable: %v", err)
			return welcome{}, "storage_unavailable", ""
		}
		record, err := h.store.loadCharacterByID(ctx, h.realmID, h.mapID, ticket.CharacterID)
		if errors.Is(err, errCharacterAbsent) {
			return welcome{}, "ticket_invalid", ""
		}
		if err != nil {
			log.Printf("world join character store unavailable: %v", err)
			return welcome{}, "storage_unavailable", ""
		}
		layout := h.layout
		if math.IsNaN(record.X) || math.IsNaN(record.Z) || math.Abs(record.X) > layout.Bounds[0]/2 ||
			math.Abs(record.Z) > layout.Bounds[1]/2 {
			return welcome{}, "invalid_saved_position", ""
		}
		sessionKey := "account:" + ticket.CharacterID
		result := make(chan joinResult, 1)
		command := func(state *instance) {
			if ctx.Err() == nil {
				reply, code := state.attachTicket(p, sessionKey, ticket, record, time.Now())
				result <- joinResult{reply, code, sessionKey}
			}
		}
		select {
		case h.commands <- command:
		case <-ctx.Done():
			return welcome{}, "world_timeout", ""
		default:
			return welcome{}, "world_busy", ""
		}
		select {
		case outcome := <-result:
			return outcome.welcome, outcome.code, outcome.key
		case <-ctx.Done():
			return welcome{}, "world_timeout", ""
		}
	}

	creating := request.ResumeToken == ""
	if request.CreationToken != "" {
		key, err := hex.DecodeString(request.CreationToken)
		if !creating || err != nil || len(key) != 32 {
			return welcome{}, "invalid_hello", ""
		}
		request.ResumeToken = request.CreationToken
	}
	var record storedPlayer
	if h.store != nil {
		var err error
		if creating {
			if request.ResumeToken == "" {
				request.ResumeToken = rand.Text()
			}
			offset := float64((h.spawnCounter.Add(1)-1)%5) * 0.9
			spawn := position{X: clamp(h.layout.Spawn[0]+offset, h.layout.Bounds[0]/2), Z: h.layout.Spawn[1]}
			record, err = h.store.create(ctx, request.ResumeToken, spawn)
		} else {
			record, err = h.store.load(ctx, request.ResumeToken)
		}
		if errors.Is(err, errExpiredSession) {
			return welcome{}, "resume_expired", ""
		}
		if errors.Is(err, errWorldFenced) {
			return welcome{}, "storage_conflict", ""
		}
		if err != nil {
			log.Printf("world join database unavailable: %v", err)
			return welcome{}, "storage_unavailable", ""
		}
		layout := h.layout
		if math.IsNaN(record.X) || math.IsNaN(record.Z) || math.Abs(record.X) > layout.Bounds[0]/2 ||
			math.Abs(record.Z) > layout.Bounds[1]/2 {
			return welcome{}, "invalid_saved_position", ""
		}
	}
	result := make(chan joinResult, 1)
	command := func(state *instance) {
		if ctx.Err() == nil {
			var reply welcome
			var code string
			if h.store != nil {
				reply, code = state.attachStored(p, request.ResumeToken, record, time.Now())
			} else {
				reply, code = state.attachWithCreation(p, request.ResumeToken, creating, time.Now())
			}
			key := reply.ResumeToken
			if key == "" {
				key = request.ResumeToken
			}
			result <- joinResult{reply, code, key}
		}
	}
	select {
	case h.commands <- command:
	case <-ctx.Done():
		return welcome{}, "world_timeout", ""
	default:
		return welcome{}, "world_busy", ""
	}
	select {
	case outcome := <-result:
		return outcome.welcome, outcome.code, outcome.key
	case <-ctx.Done():
		return welcome{}, "world_timeout", ""
	}
}

func (h *worldEndpoint) readInputs(conn *websocket.Conn, p *peer, token string) {
	defer p.cancel()
	windowStart, count := time.Now(), 0
	for {
		readCtx, cancel := context.WithTimeout(p.ctx, readTimeout)
		kind, data, err := conn.Read(readCtx)
		cancel()
		if err != nil || kind != websocket.MessageText || len(data) > 1024 {
			return
		}
		now := time.Now()
		if now.Sub(windowStart) >= time.Second {
			windowStart, count = now, 0
		}
		count++
		if count > 40 {
			return
		}
		var head struct {
			Type string `json:"type"`
		}
		if json.Unmarshal(data, &head) != nil {
			return
		}
		switch head.Type {
		case "move":
			var request move
			if decodeStrict(data, &request) != nil || !validMove(request) {
				return
			}
			select {
			case <-p.ctx.Done():
				return
			case h.commands <- func(state *instance) {
				state.applyInput(token, p, request.InputSeq, *request.DX, *request.DZ, now)
			}:
			default:
				return
			}
		case "social":
			var request socialRequest
			if decodeStrict(data, &request) != nil {
				return
			}
			select {
			case <-p.ctx.Done():
				return
			case h.commands <- func(state *instance) {
				state.social(token, p, request, now)
			}:
			default:
				return
			}
		case "action":
			var request actionMessage
			if decodeStrict(data, &request) != nil || !validAction(request) {
				return
			}
			input := actionInput{Seq: request.ActionSeq, Action: request.Action}
			if request.Held != nil {
				input.Held = *request.Held
			}
			if request.Target != nil {
				input.Target = *request.Target
			}
			if request.ItemID != nil {
				input.ItemID = *request.ItemID
			}
			if request.DropID != nil {
				input.DropID = *request.DropID
			}
			if request.RequestID != nil {
				input.RequestID = *request.RequestID
			}
			if request.SkillID != nil {
				input.SkillID = *request.SkillID
			}
			if request.NPCID != nil {
				input.NPCID = *request.NPCID
			}
			if request.PortalID != nil {
				input.PortalID = *request.PortalID
			}
			if request.TitleID != nil {
				input.TitleID = *request.TitleID
			}
			if request.TalentID != nil {
				input.TalentID = *request.TalentID
			}
			if request.GuildID != nil {
				input.GuildID = *request.GuildID
			}
			if request.ArtifactID != nil {
				input.ArtifactID = *request.ArtifactID
			}
			if request.Enabled != nil {
				input.Enabled = *request.Enabled
			}
			if request.Slot != nil {
				input.Slot = *request.Slot
			}
			if request.Count != nil {
				input.Count = *request.Count
				input.HasCount = true
			}
			if request.Locked != nil {
				input.Locked = *request.Locked
				input.HasLocked = true
			}
			if request.IncludePerfect != nil {
				input.IncludePerfect = *request.IncludePerfect
				input.HasIncludePerfect = true
			}
			if request.Mode != nil {
				input.Mode = *request.Mode
			}
			if request.TargetMap != nil {
				input.TargetMap = *request.TargetMap
			}
			if request.WaypointID != nil {
				input.WaypointID = *request.WaypointID
			}
			if request.X != nil {
				input.NavX = *request.X
			}
			if request.Z != nil {
				input.NavZ = *request.Z
			}
			input.Items = append([]string(nil), request.Items...)
			input.Rarities = append([]string(nil), request.Rarities...)
			input.Slots = append([]string(nil), request.Slots...)
			select {
			case <-p.ctx.Done():
				return
			case h.commands <- func(state *instance) {
				state.applyAction(token, p, input)
			}:
			default:
				return
			}
		default:
			return
		}
	}
}

func validAction(a actionMessage) bool {
	if a.Type != "action" || a.ActionSeq == 0 {
		return false
	}
	noItems := len(a.Items) == 0
	if a.Action != "auto_salvage" && (len(a.Rarities) != 0 || len(a.Slots) != 0) {
		return false
	}
	if !validLegacyActionFields(a) {
		return false
	}
	navFieldsClear := a.Mode == nil && a.TargetMap == nil && a.WaypointID == nil && a.X == nil && a.Z == nil
	if a.Action != "navigate" && a.Action != "travel" && !navFieldsClear {
		return false
	}
	noCharacterFields := a.TitleID == nil && a.TalentID == nil && a.GuildID == nil && a.ArtifactID == nil
	onlyBase := func(allowSkill, allowSlot, allowItem, allowEnabled bool) bool {
		if a.Held != nil || a.Target != nil || a.DropID != nil || a.RequestID != nil || a.NPCID != nil ||
			a.PortalID != nil || a.Count != nil || a.Locked != nil || a.IncludePerfect != nil || !noItems ||
			(!allowSkill && a.SkillID != nil) || (!allowSlot && a.Slot != nil) ||
			(!allowItem && a.ItemID != nil) || (!allowEnabled && a.Enabled != nil) || !noCharacterFields {
			return false
		}
		return true
	}
	switch a.Action {
	case "navigate":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.TitleID == nil && a.TalentID == nil &&
			a.GuildID == nil && a.ArtifactID == nil && a.Enabled == nil && a.Slot == nil && a.Count == nil &&
			a.Locked == nil && a.IncludePerfect == nil && noItems && a.Mode == nil && a.WaypointID == nil &&
			a.X != nil && a.Z != nil && validCoord(*a.X) && validCoord(*a.Z) &&
			(a.TargetMap == nil || validActionID(*a.TargetMap))
	case "nav_cancel":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.TitleID == nil && a.TalentID == nil &&
			a.GuildID == nil && a.ArtifactID == nil && a.Enabled == nil && a.Slot == nil && a.Count == nil &&
			a.Locked == nil && a.IncludePerfect == nil && noItems && navFieldsClear
	case "travel":
		if a.Held != nil || a.Target != nil || a.ItemID != nil || a.DropID != nil || a.RequestID != nil ||
			a.SkillID != nil || a.NPCID != nil || a.PortalID != nil || a.TitleID != nil || a.TalentID != nil ||
			a.GuildID != nil || a.ArtifactID != nil || a.Enabled != nil || a.Slot != nil || a.Count != nil ||
			a.Locked != nil || a.IncludePerfect != nil || !noItems || a.X != nil || a.Z != nil ||
			a.TargetMap != nil || a.Mode == nil {
			return false
		}
		mode := *a.Mode
		if mode != travelModeWaypoint && mode != travelModeTown && mode != travelModeRandom {
			return false
		}
		if mode == travelModeWaypoint {
			return a.WaypointID != nil && validActionID(*a.WaypointID)
		}
		return a.WaypointID == nil
	case "learn_skill", "upgrade_skill":
		return onlyBase(true, false, false, false) && a.SkillID != nil && validActionID(*a.SkillID)
	case "assign_skill":
		return onlyBase(true, true, false, false) && a.SkillID != nil && (*a.SkillID == "" || validActionID(*a.SkillID)) &&
			a.Slot != nil && validActionID(*a.Slot)
	case "assign_consumable":
		return onlyBase(false, true, true, false) && a.ItemID != nil && (*a.ItemID == "" || validActionID(*a.ItemID)) &&
			a.Slot != nil && validActionID(*a.Slot)
	case "select_title":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled == nil && a.Slot == nil &&
			a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems &&
			a.TalentID == nil && a.GuildID == nil && a.ArtifactID == nil &&
			a.TitleID != nil && validActionID(*a.TitleID)
	case "hunt_target":
		return a.Held == nil && a.Target != nil && (*a.Target == "" || validActionID(*a.Target)) &&
			a.ItemID == nil && a.DropID == nil && a.RequestID == nil && a.SkillID == nil && a.NPCID == nil &&
			a.PortalID == nil && a.Enabled == nil && a.Slot == nil && a.Count == nil && a.Locked == nil &&
			a.IncludePerfect == nil && noItems && navFieldsClear && noCharacterFields
	case "learn_talent":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled == nil && a.Slot == nil &&
			a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems &&
			a.TitleID == nil && a.GuildID == nil && a.ArtifactID == nil &&
			a.TalentID != nil && validActionID(*a.TalentID)
	case "reset_talent":
		return onlyBase(false, false, false, false)
	case "fashion":
		return onlyBase(false, true, true, false) && a.Slot != nil && validActionID(*a.Slot) &&
			a.ItemID != nil && (*a.ItemID == "" || validActionID(*a.ItemID))
	case "fashion_show":
		return onlyBase(false, false, false, true) && a.Enabled != nil
	case "guild":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled == nil && a.Slot == nil &&
			a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems &&
			a.TitleID == nil && a.TalentID == nil && a.ArtifactID == nil &&
			a.GuildID != nil && (*a.GuildID == "" || validActionID(*a.GuildID))
	case "pk":
		return onlyBase(false, false, false, true) && a.Enabled != nil
	case "artifact":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled == nil && a.Slot == nil &&
			a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems &&
			a.TitleID == nil && a.TalentID == nil && a.GuildID == nil &&
			a.ArtifactID != nil && (*a.ArtifactID == "" || validActionID(*a.ArtifactID))
	case "attack":
		return a.Held != nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled == nil && a.Slot == nil &&
			a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems
	case "target":
		return a.Held == nil && a.Target != nil && len(*a.Target) <= 64 &&
			a.ItemID == nil && a.DropID == nil && a.RequestID == nil && a.SkillID == nil && a.NPCID == nil &&
			a.PortalID == nil && a.Enabled == nil && a.Slot == nil && a.Count == nil && a.Locked == nil &&
			a.IncludePerfect == nil && noItems
	case "equip", "unequip":
		return a.Held == nil && a.Target == nil && a.ItemID != nil && validActionID(*a.ItemID) &&
			(a.Slot == nil || validActionID(*a.Slot)) && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled == nil &&
			a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems
	case "discard":
		return a.Held == nil && a.Target == nil && a.ItemID != nil && validActionID(*a.ItemID) &&
			a.DropID == nil && a.RequestID == nil && a.Slot == nil && a.SkillID == nil && a.NPCID == nil &&
			a.PortalID == nil && a.Enabled == nil && a.Locked == nil && a.IncludePerfect == nil && noItems &&
			(a.Count == nil || (*a.Count >= 1 && *a.Count <= 999))
	case "pickup":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID != nil && a.RequestID != nil &&
			validActionID(*a.DropID) && validActionID(*a.RequestID) && a.Slot == nil && a.SkillID == nil &&
			a.NPCID == nil && a.PortalID == nil && a.Enabled == nil && a.Count == nil && a.Locked == nil &&
			a.IncludePerfect == nil && noItems
	case "skill":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID != nil && validActionID(*a.SkillID) && a.NPCID == nil && a.PortalID == nil &&
			a.Enabled == nil && a.Slot == nil && a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems
	case "interact":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID != nil && validActionID(*a.NPCID) && a.PortalID == nil &&
			a.Enabled == nil && a.Slot == nil && a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems
	case "portal":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID == nil && a.PortalID != nil && validActionID(*a.PortalID) &&
			a.Enabled == nil && a.Slot == nil && a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems
	case "duel":
		return a.Held == nil && a.Target != nil && len(*a.Target) <= 64 &&
			(*a.Target == "" || validActionID(*a.Target)) && a.ItemID == nil && a.DropID == nil &&
			a.RequestID == nil && a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled == nil &&
			a.Slot == nil && a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems
	case "auto":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled != nil && a.Slot == nil &&
			a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems
	case "lock":
		return a.Held == nil && a.Target == nil && a.ItemID != nil && validActionID(*a.ItemID) &&
			a.Locked != nil && a.DropID == nil && a.RequestID == nil && a.Slot == nil && a.SkillID == nil &&
			a.NPCID == nil && a.PortalID == nil && a.Enabled == nil && a.Count == nil &&
			a.IncludePerfect == nil && noItems
	case "seen":
		return a.Held == nil && a.Target == nil && a.ItemID != nil && validActionID(*a.ItemID) &&
			a.Locked == nil && a.DropID == nil && a.RequestID == nil && a.Slot == nil && a.SkillID == nil &&
			a.NPCID == nil && a.PortalID == nil && a.Enabled == nil && a.Count == nil &&
			a.IncludePerfect == nil && noItems
	case "use":
		return a.Held == nil && a.Target == nil && a.ItemID != nil && validActionID(*a.ItemID) &&
			a.RequestID != nil && validActionID(*a.RequestID) && a.Locked == nil && a.DropID == nil &&
			a.Slot == nil && a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled == nil &&
			a.Count == nil && a.IncludePerfect == nil && noItems
	case "split":
		return a.Held == nil && a.Target == nil && a.ItemID != nil && validActionID(*a.ItemID) &&
			a.RequestID != nil && validActionID(*a.RequestID) && a.Count != nil && *a.Count >= 1 &&
			*a.Count <= 999 && a.Locked == nil && a.DropID == nil && a.Slot == nil && a.SkillID == nil &&
			a.NPCID == nil && a.PortalID == nil && a.Enabled == nil && a.IncludePerfect == nil && noItems
	case "sort":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID == nil &&
			a.Slot == nil && a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled == nil &&
			a.Count == nil && a.Locked == nil && a.IncludePerfect == nil && noItems
	case "salvage":
		if a.Held != nil || a.Target != nil || a.ItemID != nil || a.DropID != nil || a.SkillID != nil ||
			a.NPCID != nil || a.PortalID != nil || a.Enabled != nil || a.Slot != nil || a.Count != nil ||
			a.Locked != nil || a.RequestID == nil || !validActionID(*a.RequestID) {
			return false
		}
		if len(a.Items) == 0 || len(a.Items) > 200 {
			return false
		}
		seen := make(map[string]bool, len(a.Items))
		for _, id := range a.Items {
			if !validActionID(id) || seen[id] {
				return false
			}
			seen[id] = true
		}
		return true
	case "auto_salvage":
		if a.Held != nil || a.Target != nil || a.ItemID != nil || a.DropID != nil || a.RequestID != nil ||
			a.SkillID != nil || a.NPCID != nil || a.PortalID != nil || a.Enabled == nil || a.Slot != nil ||
			a.Count != nil || a.Locked != nil || a.IncludePerfect != nil || !noItems || !noCharacterFields {
			return false
		}
		if len(a.Rarities) > 3 || len(a.Slots) > 16 {
			return false
		}
		seenRarity := make(map[string]bool, len(a.Rarities))
		for _, rarity := range a.Rarities {
			if seenRarity[rarity] || (rarity != growthRarityCommon && rarity != growthRarityRare && rarity != growthRarityEpic) {
				return false
			}
			seenRarity[rarity] = true
		}
		seenSlot := make(map[string]bool, len(a.Slots))
		for _, slot := range a.Slots {
			if !validActionID(slot) || seenSlot[slot] {
				return false
			}
			seenSlot[slot] = true
		}
		return !*a.Enabled || (len(a.Rarities) > 0 && len(a.Slots) > 0)
	case "expand":
		return a.Held == nil && a.Target == nil && a.ItemID == nil && a.DropID == nil && a.RequestID != nil &&
			validActionID(*a.RequestID) && a.Slot == nil && a.SkillID == nil && a.NPCID == nil &&
			a.PortalID == nil && a.Enabled == nil && a.Count == nil && a.Locked == nil &&
			a.IncludePerfect == nil && noItems
	case "enhance", eventExchange:
		return a.Held == nil && a.Target == nil && a.ItemID != nil && validActionID(*a.ItemID) &&
			a.RequestID != nil && validActionID(*a.RequestID) && a.Locked == nil && a.DropID == nil &&
			a.Slot == nil && a.SkillID == nil && a.NPCID == nil && a.PortalID == nil && a.Enabled == nil &&
			a.Count == nil && a.IncludePerfect == nil && noItems
	default:
		return false
	}
}

// Old actions must remain closed over the additive character action fields.
func validLegacyActionFields(a actionMessage) bool {
	for _, action := range []string{"attack", "target", "hunt_target", "equip", "unequip", "discard", "pickup", "skill",
		"interact", "portal", "duel", "auto", "lock", "seen", "use", "split", "sort", "salvage", "expand", "enhance", eventExchange} {
		if a.Action == action {
			return a.TitleID == nil && a.TalentID == nil && a.GuildID == nil && a.ArtifactID == nil
		}
	}
	return true
}

func validActionID(value string) bool {
	if value == "" || len(value) > 64 {
		return false
	}
	for _, char := range value {
		if (char >= 'a' && char <= 'z') || (char >= 'A' && char <= 'Z') || (char >= '0' && char <= '9') ||
			char == '.' || char == '_' || char == '-' || char == ':' {
			continue
		}
		return false
	}
	return true
}

func validCoord(value float64) bool {
	return !math.IsNaN(value) && !math.IsInf(value, 0) && value >= -1000 && value <= 1000
}

func validMove(m move) bool {
	return m.Type == "move" && m.InputSeq > 0 && m.DX != nil && m.DZ != nil &&
		*m.DX >= -1 && *m.DX <= 1 && *m.DZ >= -1 && *m.DZ <= 1
}

func readMessage(ctx context.Context, conn *websocket.Conn, out any) error {
	kind, data, err := conn.Read(ctx)
	if err != nil {
		return err
	}
	if kind != websocket.MessageText {
		return errors.New("expected JSON text")
	}
	return decodeStrict(data, out)
}

func decodeStrict(data []byte, out any) error {
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(out); err != nil {
		return err
	}
	if err := decoder.Decode(new(any)); err != io.EOF {
		return errors.New("expected a single JSON message")
	}
	return nil
}

func writeMessage(ctx context.Context, conn *websocket.Conn, message any) error {
	ctx, cancel := context.WithTimeout(ctx, writeTimeout)
	defer cancel()
	data, err := json.Marshal(message)
	if err != nil {
		return err
	}
	return conn.Write(ctx, websocket.MessageText, data)
}
