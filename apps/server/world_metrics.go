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
	Tick         tickSummary `json:"tick"`
	Sessions     int32       `json:"sessions"`
	CommandQueue int         `json:"command_queue"`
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
