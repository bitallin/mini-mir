package main

import (
	"net/http"
	"strconv"
	"sync"
	"time"
)

type slotAssignment struct {
	slot    int
	expires time.Time
}

// realmHub routes ticket-bearing characters to map slots and keeps the
// admission state for a realm in one process. Slot 0 fills first so early
// players share the same world; overflow instances open only when it is full.
type realmHub struct {
	mu                sync.Mutex
	endpoints         []*worldEndpoint
	loads             []int
	present           map[string]int
	assignments       map[string]slotAssignment
	reservations      map[string]slotAssignment
	reservationCounts []int
}

func newRealmHub(endpoints []*worldEndpoint) *realmHub {
	hub := &realmHub{
		present: make(map[string]int), assignments: make(map[string]slotAssignment),
		reservations: make(map[string]slotAssignment),
	}
	for _, endpoint := range endpoints {
		hub.addEndpoint(endpoint)
	}
	return hub
}

func (h *realmHub) addEndpoint(endpoint *worldEndpoint) {
	h.endpoints = append(h.endpoints, endpoint)
	h.loads = append(h.loads, 0)
	h.reservationCounts = append(h.reservationCounts, 0)
	slot := len(h.endpoints) - 1
	endpoint.hub = h
	endpoint.slot = slot
}

func (h *realmHub) cleanupLocked(now time.Time) {
	for id, reservation := range h.reservations {
		if now.Before(reservation.expires) {
			continue
		}
		delete(h.reservations, id)
		if reservation.slot >= 0 && reservation.slot < len(h.reservationCounts) && h.reservationCounts[reservation.slot] > 0 {
			h.reservationCounts[reservation.slot]--
		}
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

func (h *realmHub) assignSlot(characterID string, now time.Time) (int, bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.cleanupLocked(now)
	if slot, ok := h.present[characterID]; ok {
		return slot, true
	}
	expires := now.Add(ticketTTL + 2*time.Second)
	if assignment, ok := h.assignments[characterID]; ok && now.Before(assignment.expires) {
		h.assignments[characterID] = slotAssignment{slot: assignment.slot, expires: expires}
		if reservation, ok := h.reservations[characterID]; ok {
			reservation.expires = expires
			h.reservations[characterID] = reservation
		} else if assignment.slot >= 0 && assignment.slot < len(h.endpoints) &&
			h.loads[assignment.slot]+h.reservationCounts[assignment.slot] < maxWorldSessions {
			h.reservations[characterID] = slotAssignment{slot: assignment.slot, expires: expires}
			h.reservationCounts[assignment.slot]++
		}
		return assignment.slot, true
	}
	for slot := range h.endpoints {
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
		if h.reservationCounts[slot] > 0 {
			h.reservationCounts[slot]--
		}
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
		if h.reservationCounts[slot] > 0 {
			h.reservationCounts[slot]--
		}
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
		if err != nil || parsed < 0 || parsed >= len(h.endpoints) {
			http.Error(w, "unknown map instance", http.StatusNotFound)
			return
		}
		slot = parsed
	}
	h.endpoints[slot].serve(w, r)
}

func (h *realmHub) metricsHandler(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, h.metrics())
}

type realmMetrics struct {
	worldMetrics
	Instances []instanceMetrics `json:"instances,omitempty"`
}

type instanceMetrics struct {
	Slot int `json:"slot"`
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
	for slot, endpoint := range h.endpoints {
		panel := endpoint.metricsSnapshot()
		parts = append(parts, panel)
		combined.Instances = append(combined.Instances, instanceMetrics{Slot: slot, worldMetrics: panel})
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
