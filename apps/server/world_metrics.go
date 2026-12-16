package main

import (
	"math"
	"sort"
	"sync"
	"time"
)

const tickSampleLimit = 4096

type tickStats struct {
	mu       sync.Mutex
	samples  []time.Duration
	next     int
	total    uint64
	overruns uint64
}

func newTickStats() *tickStats {
	return &tickStats{samples: make([]time.Duration, tickSampleLimit)}
}

func (s *tickStats) observe(duration time.Duration) {
	s.mu.Lock()
	s.samples[s.next] = duration
	s.next = (s.next + 1) % len(s.samples)
	s.total++
	if duration > tickPeriod {
		s.overruns++
	}
	s.mu.Unlock()
}

type tickSummary struct {
	Count    uint64  `json:"count"`
	Window   int     `json:"window"`
	Overruns uint64  `json:"overruns"`
	P50Ms    float64 `json:"p50_ms"`
	P95Ms    float64 `json:"p95_ms"`
	P99Ms    float64 `json:"p99_ms"`
	MaxMs    float64 `json:"max_ms"`
}

type worldMetrics struct {
	Tick         tickSummary        `json:"tick"`
	Sessions     int32              `json:"sessions"`
	CommandQueue int                `json:"command_queue"`
	Checkpoints  *checkpointSummary `json:"checkpoints,omitempty"`
}

type latencySummary struct {
	Count  uint64  `json:"count"`
	Window int     `json:"window"`
	P50Ms  float64 `json:"p50_ms"`
	P95Ms  float64 `json:"p95_ms"`
	P99Ms  float64 `json:"p99_ms"`
	MaxMs  float64 `json:"max_ms"`
}

type durationRing struct {
	samples []time.Duration
	next    int
	total   uint64
}

func newDurationRing() *durationRing {
	return &durationRing{samples: make([]time.Duration, tickSampleLimit)}
}

func (r *durationRing) observe(duration time.Duration) {
	r.samples[r.next] = duration
	r.next = (r.next + 1) % len(r.samples)
	r.total++
}

func (r *durationRing) summaryLocked() latencySummary {
	window := min(int(r.total), len(r.samples))
	recent := append([]time.Duration(nil), r.samples[:window]...)
	sort.Slice(recent, func(i, j int) bool { return recent[i] < recent[j] })
	millis := func(d time.Duration) float64 {
		return math.Round(float64(d)/float64(time.Microsecond)) / 1000
	}
	percentile := func(percent int) float64 {
		if window == 0 {
			return 0
		}
		rank := (percent*window + 99) / 100
		rank = min(max(rank, 1), window)
		return millis(recent[rank-1])
	}
	var longest time.Duration
	if window > 0 {
		longest = recent[window-1]
	}
	return latencySummary{
		Count: r.total, Window: window,
		P50Ms: percentile(50), P95Ms: percentile(95), P99Ms: percentile(99), MaxMs: millis(longest),
	}
}

type checkpointSummary struct {
	Queued      uint64         `json:"queued"`
	Completed   uint64         `json:"completed"`
	Failed      uint64         `json:"failed"`
	Retries     uint64         `json:"retries"`
	Pending     int            `json:"pending"`
	PendingPeak int            `json:"pending_peak"`
	QueueLength int            `json:"queue_length"`
	QueueWaitMs latencySummary `json:"queue_wait_ms"`
	SaveMs      latencySummary `json:"save_ms"`
	TotalMs     latencySummary `json:"total_ms"`
}

type checkpointSpan struct {
	id      string
	at      time.Time
	tracked bool
}

type checkpointMetrics struct {
	mu          sync.Mutex
	started     map[string]time.Time
	queued      uint64
	completed   uint64
	failed      uint64
	retries     uint64
	pendingPeak int
	queueWait   *durationRing
	save        *durationRing
	total       *durationRing
}

func newCheckpointMetrics() *checkpointMetrics {
	return &checkpointMetrics{
		started: make(map[string]time.Time), queueWait: newDurationRing(),
		save: newDurationRing(), total: newDurationRing(),
	}
}

func (m *checkpointMetrics) queuedAt(operationID string, at time.Time) {
	m.mu.Lock()
	m.started[operationID] = at
	m.queued++
	m.mu.Unlock()
}

func (m *checkpointMetrics) discard(operationID string) {
	m.mu.Lock()
	if _, ok := m.started[operationID]; ok {
		delete(m.started, operationID)
		m.queued--
	}
	m.mu.Unlock()
}

func (m *checkpointMetrics) begin(operationID string) checkpointSpan {
	m.mu.Lock()
	defer m.mu.Unlock()
	at, ok := m.started[operationID]
	if !ok {
		return checkpointSpan{id: operationID, at: time.Now()}
	}
	if len(m.started) > m.pendingPeak {
		m.pendingPeak = len(m.started)
	}
	m.queueWait.observe(time.Since(at))
	return checkpointSpan{id: operationID, at: at, tracked: true}
}

func (m *checkpointMetrics) observeSave(duration time.Duration) {
	m.mu.Lock()
	m.save.observe(duration)
	m.mu.Unlock()
}

func (m *checkpointMetrics) observeRetry() {
	m.mu.Lock()
	m.retries++
	m.mu.Unlock()
}

func (m *checkpointMetrics) finish(span checkpointSpan, err error) {
	if !span.tracked {
		return
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, ok := m.started[span.id]; !ok {
		return
	}
	delete(m.started, span.id)
	m.total.observe(time.Since(span.at))
	if err == nil {
		m.completed++
	} else {
		m.failed++
	}
}

func (m *checkpointMetrics) summary(queueLength int) *checkpointSummary {
	m.mu.Lock()
	defer m.mu.Unlock()
	return &checkpointSummary{
		Queued: m.queued, Completed: m.completed, Failed: m.failed, Retries: m.retries,
		Pending: len(m.started), PendingPeak: m.pendingPeak, QueueLength: queueLength,
		QueueWaitMs: m.queueWait.summaryLocked(), SaveMs: m.save.summaryLocked(), TotalMs: m.total.summaryLocked(),
	}
}

func (s *tickStats) summary() tickSummary {
	s.mu.Lock()
	window := min(int(s.total), len(s.samples))
	recent := append([]time.Duration(nil), s.samples[:window]...)
	total, overruns := s.total, s.overruns
	s.mu.Unlock()
	sort.Slice(recent, func(i, j int) bool { return recent[i] < recent[j] })
	millis := func(d time.Duration) float64 {
		return math.Round(float64(d)/float64(time.Microsecond)) / 1000
	}
	percentile := func(percent int) float64 {
		if window == 0 {
			return 0
		}
		rank := (percent*window + 99) / 100
		rank = min(max(rank, 1), window)
		return millis(recent[rank-1])
	}
	var longest time.Duration
	if window > 0 {
		longest = recent[window-1]
	}
	return tickSummary{
		Count: total, Window: window, Overruns: overruns,
		P50Ms: percentile(50), P95Ms: percentile(95), P99Ms: percentile(99), MaxMs: millis(longest),
	}
}
