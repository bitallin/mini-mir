package main

import (
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

type slotAssignment struct {
	slot    int
	expires time.Time
}

type transferReservation struct {
	from    int
	to      int
	expires time.Time
}

// realmHub routes ticket-bearing characters to map slots and keeps the
// admission state for a realm in one process. Slots fill in order per map so
// early players share the same world; overflow instances open only when a map
// slot is full. Each endpoint owns one map and one instance slot.
type realmHub struct {
	mu                sync.Mutex
	endpoints         []*worldEndpoint
	loads             []int
	present           map[string]int
	assignments       map[string]slotAssignment
	reservations      map[string]slotAssignment
	reservationCounts []int
	transfers         map[string]transferReservation
	primaryMap        string
}

func newRealmHub(endpoints []*worldEndpoint) *realmHub {
	hub := &realmHub{
		present: make(map[string]int), assignments: make(map[string]slotAssignment),
		reservations: make(map[string]slotAssignment), transfers: make(map[string]transferReservation),
	}
	for _, endpoint := range endpoints {
		hub.addEndpoint(endpoint)
	}
	return hub
}

func (h *realmHub) addEndpoint(endpoint *worldEndpoint) {
	if endpoint == nil {
		return
	}
	endpoint.index = len(h.endpoints)
	h.endpoints = append(h.endpoints, endpoint)
	h.loads = append(h.loads, 0)
	h.reservationCounts = append(h.reservationCounts, 0)
	endpoint.hub = h
	if h.primaryMap == "" && endpoint.mapID != "" {
		h.primaryMap = endpoint.mapID
	}
}

func (h *realmHub) endpoint(mapID string, slot int) *worldEndpoint {
	for _, endpoint := range h.endpoints {
		if endpoint.slot == slot && endpoint.mapID == mapID {
			return endpoint
		}
	}
	return nil
}

func (h *realmHub) endpointAt(index int) *worldEndpoint {
	if index < 0 || index >= len(h.endpoints) {
		return nil
	}
	return h.endpoints[index]
}

func (h *realmHub) mapMatches(index int, mapID string) bool {
	if mapID == "" {
		return true
	}
	if index < 0 || index >= len(h.endpoints) {
		return false
	}
	endpoint := h.endpoints[index]
	return endpoint.mapID == "" || endpoint.mapID == mapID
}

func (h *realmHub) cleanupLocked(now time.Time) {
	for id, reservation := range h.reservations {
		if now.Before(reservation.expires) {
			continue
		}
		delete(h.reservations, id)
		h.decrementReservation(reservation.slot)
	}
	for id, transfer := range h.transfers {
		if now.Before(transfer.expires) {
			continue
		}
		delete(h.transfers, id)
		h.decrementReservation(transfer.to)
	}
	for id, assignment := range h.assignments {
		if _, present := h.present[id]; present {
			continue
		}
		if !now.Before(assignment.expires) {
			delete(h.assignments, id)
		}
	}
}

func (h *realmHub) decrementReservation(slot int) {
	if slot >= 0 && slot < len(h.reservationCounts) && h.reservationCounts[slot] > 0 {
		h.reservationCounts[slot]--
	}
}

func (h *realmHub) assignSlot(characterID string, now time.Time) (int, bool) {
	return h.assignSlotForMap(characterID, "", now)
}

func (h *realmHub) assignSlotForMap(characterID, mapID string, now time.Time) (int, bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.cleanupLocked(now)
	if slot, ok := h.present[characterID]; ok && h.mapMatches(slot, mapID) {
		return slot, true
	}
	expires := now.Add(ticketTTL + 2*time.Second)
	if assignment, ok := h.assignments[characterID]; ok && now.Before(assignment.expires) && h.mapMatches(assignment.slot, mapID) {
		h.assignments[characterID] = slotAssignment{slot: assignment.slot, expires: expires}
		if reservation, ok := h.reservations[characterID]; ok && reservation.slot == assignment.slot {
			reservation.expires = expires
			h.reservations[characterID] = reservation
		} else if h.mapMatches(assignment.slot, mapID) && assignment.slot >= 0 && assignment.slot < len(h.endpoints) &&
			h.loads[assignment.slot]+h.reservationCounts[assignment.slot] < maxWorldSessions {
			h.reservations[characterID] = slotAssignment{slot: assignment.slot, expires: expires}
			h.reservationCounts[assignment.slot]++
		}
		return assignment.slot, true
	}
	for slot := range h.endpoints {
		if !h.mapMatches(slot, mapID) {
			continue
		}
		if h.loads[slot]+h.reservationCounts[slot] >= maxWorldSessions {
			continue
		}
		h.assignments[characterID] = slotAssignment{slot: slot, expires: expires}
		h.reservations[characterID] = slotAssignment{slot: slot, expires: expires}
		h.reservationCounts[slot]++
		return slot, true
	}
	return 0, false
}

// releaseReservation returns capacity when ticket creation fails after a slot
// was reserved, without disturbing a character that is already attached.
func (h *realmHub) releaseReservation(characterID string, slot int, now time.Time) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.cleanupLocked(now)
	if _, present := h.present[characterID]; present {
		return
	}
	if reservation, ok := h.reservations[characterID]; ok && reservation.slot == slot {
		delete(h.reservations, characterID)
		h.decrementReservation(slot)
	}
	if assignment, ok := h.assignments[characterID]; ok && assignment.slot == slot {
		delete(h.assignments, characterID)
	}
}

func (h *realmHub) playerAdded(slot int, characterID string) {
	if h == nil {
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	if slot < 0 || slot >= len(h.endpoints) {
		return
	}
	if _, exists := h.present[characterID]; exists {
		return
	}
	h.loads[slot]++
	h.present[characterID] = slot
	h.assignments[characterID] = slotAssignment{slot: slot, expires: time.Time{}}
	if reservation, ok := h.reservations[characterID]; ok && reservation.slot == slot {
		delete(h.reservations, characterID)
		h.decrementReservation(slot)
	}
}

func (h *realmHub) playerRemoved(slot int, characterID string) {
	if h == nil {
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	if slot < 0 || slot >= len(h.endpoints) {
		return
	}
	if current, ok := h.present[characterID]; ok {
		delete(h.present, characterID)
		if current == slot && h.loads[slot] > 0 {
			h.loads[slot]--
		}
	}
	if assignment, ok := h.assignments[characterID]; ok && assignment.slot == slot {
		delete(h.assignments, characterID)
	}
}

// reserveTransfer reserves a destination endpoint before the source commits
// the map-changing checkpoint. The reservation is carried into the reconnect
// ticket and released if the transaction fails or expires.
func (h *realmHub) reserveTransfer(characterID string, from int, targetMap string, now time.Time) (int, string) {
	if h == nil || characterID == "" || targetMap == "" {
		return 0, "portal_unavailable"
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	h.cleanupLocked(now)
	if _, exists := h.transfers[characterID]; exists {
		return 0, "busy"
	}
	foundMap := false
	for slot, endpoint := range h.endpoints {
		if endpoint.mapID != targetMap {
			continue
		}
		foundMap = true
		if h.loads[slot]+h.reservationCounts[slot] >= maxWorldSessions {
			continue
		}
		h.reservationCounts[slot]++
		h.transfers[characterID] = transferReservation{from: from, to: slot, expires: now.Add(ticketTTL + 2*time.Second)}
		return slot, ""
	}
	if foundMap {
		return 0, "world_full"
	}
	return 0, "portal_unavailable"
}

func (h *realmHub) releaseTransfer(characterID string) {
	if h == nil {
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	if transfer, ok := h.transfers[characterID]; ok {
		delete(h.transfers, characterID)
		h.decrementReservation(transfer.to)
	}
}

// completeTransfer moves admission state from the source endpoint to the
// destination reservation after the database checkpoint commits. The
// destination reservation stays counted until the client attaches there.
func (h *realmHub) completeTransfer(characterID string, now time.Time) bool {
	if h == nil {
		return false
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	transfer, ok := h.transfers[characterID]
	if !ok {
		return false
	}
	delete(h.transfers, characterID)
	if current, present := h.present[characterID]; present {
		delete(h.present, characterID)
		if current >= 0 && current < len(h.loads) && h.loads[current] > 0 {
			h.loads[current]--
		}
	}
	expires := now.Add(ticketTTL + 2*time.Second)
	h.assignments[characterID] = slotAssignment{slot: transfer.to, expires: expires}
	h.reservations[characterID] = slotAssignment{slot: transfer.to, expires: expires}
	return true
}

func (h *realmHub) onlinePlayers() int {
	if h == nil {
		return 0
	}
	total := 0
	for _, endpoint := range h.endpoints {
		total += int(endpoint.sessions.Load())
	}
	return total
}

func (h *realmHub) serveWorld(w http.ResponseWriter, r *http.Request) {
	if h == nil || len(h.endpoints) == 0 {
		http.Error(w, "world is not running", http.StatusServiceUnavailable)
		return
	}
	slot := 0
	if raw := r.URL.Query().Get("slot"); raw != "" {
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 0 {
			http.Error(w, "unknown map instance", http.StatusNotFound)
			return
		}
		slot = parsed
	}
	mapID := strings.TrimSpace(r.URL.Query().Get("map"))
	if mapID == "" {
		mapID = h.primaryMap
		if mapID == "" && len(h.endpoints) > 0 {
			mapID = h.endpoints[0].mapID
		}
	}
	endpoint := h.endpoint(mapID, slot)
	if endpoint == nil {
		http.Error(w, "unknown map instance", http.StatusNotFound)
		return
	}
	endpoint.serve(w, r)
}

func (h *realmHub) metricsHandler(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, h.metrics())
}

type realmMetrics struct {
	worldMetrics
	Instances []instanceMetrics `json:"instances,omitempty"`
}

type instanceMetrics struct {
	Slot  int    `json:"slot"`
	MapID string `json:"map_id,omitempty"`
	worldMetrics
}

func (h *realmHub) metrics() realmMetrics {
	if h == nil || len(h.endpoints) == 0 {
		return realmMetrics{}
	}
	combined := realmMetrics{}
	parts := make([]worldMetrics, 0, len(h.endpoints))
	ticks := make([]*tickStats, 0, len(h.endpoints))
	checkpoints := make([]*checkpointMetrics, 0, len(h.endpoints))
	for _, endpoint := range h.endpoints {
		panel := endpoint.metricsSnapshot()
		parts = append(parts, panel)
		combined.Instances = append(combined.Instances, instanceMetrics{Slot: endpoint.slot, MapID: endpoint.mapID, worldMetrics: panel})
		if endpoint.stats != nil {
			ticks = append(ticks, endpoint.stats)
		}
		if endpoint.checkpoints != nil {
			checkpoints = append(checkpoints, endpoint.checkpoints)
		}
	}
	combined.Tick = mergeTickSummaries(ticks)
	queueLength := 0
	for _, endpoint := range h.endpoints {
		queueLength += len(endpoint.writes)
	}
	combined.Checkpoints = mergeCheckpointSummaries(checkpoints, queueLength)
	for _, part := range parts {
		combined.Sessions += part.Sessions
		combined.CommandQueue += part.CommandQueue
	}
	return combined
}
