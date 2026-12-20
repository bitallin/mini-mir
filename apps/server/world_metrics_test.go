package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestTickStatsSummary(t *testing.T) {
	stats := newTickStats()
	for i := 1; i <= 100; i++ {
		stats.observe(time.Duration(i) * time.Millisecond)
	}
	summary := stats.summary()
	if summary.Count != 100 || summary.Window != 100 || summary.Overruns != 50 {
		t.Fatalf("unexpected counts: %+v", summary)
	}
	if summary.P50Ms != 50 || summary.P95Ms != 95 || summary.P99Ms != 99 || summary.MaxMs != 100 {
		t.Fatalf("unexpected percentiles: %+v", summary)
	}
}

func TestTickStatsRingKeepsLatest(t *testing.T) {
	stats := newTickStats()
	for i := 1; i <= tickSampleLimit+10; i++ {
		stats.observe(time.Duration(i) * time.Millisecond)
	}
	summary := stats.summary()
	if summary.Count != tickSampleLimit+10 || summary.Window != tickSampleLimit || summary.MaxMs != tickSampleLimit+10 {
		t.Fatalf("ring did not keep the latest samples: %+v", summary)
	}
}

func TestCheckpointMetrics(t *testing.T) {
	metrics := newCheckpointMetrics()
	start := time.Now().Add(-20 * time.Millisecond)
	metrics.queuedAt("ok", start)
	metrics.queuedAt("retry", start)
	metrics.queuedAt("discarded", start)
	metrics.discard("discarded")
	span := metrics.begin("ok")
	metrics.observeSave(3 * time.Millisecond)
	metrics.finish(span, nil)
	span = metrics.begin("retry")
	metrics.observeSave(2 * time.Millisecond)
	metrics.observeRetry()
	metrics.observeSave(4 * time.Millisecond)
	metrics.finish(span, errors.New("stale"))
	summary := metrics.summary(2)
	if summary.Queued != 2 || summary.Completed != 1 || summary.Failed != 1 || summary.Retries != 1 || summary.Pending != 0 || summary.PendingPeak != 2 || summary.QueueLength != 2 {
		t.Fatalf("unexpected checkpoint counters: %+v", summary)
	}
	if summary.QueueWaitMs.Count != 2 || summary.SaveMs.Count != 3 || summary.TotalMs.Count != 2 || summary.SaveMs.P50Ms != 3 {
		t.Fatalf("unexpected checkpoint latency summaries: %+v", summary)
	}
	untracked := metrics.begin("direct")
	metrics.finish(untracked, nil)
	metrics.discard("missing")
	if summary := metrics.summary(0); summary.Completed != 1 || summary.Queued != 2 {
		t.Fatalf("untracked checkpoint changed counters: %+v", summary)
	}
}

func TestMetricsEndpoint(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	world, err := newWorldEndpoint(ctx, worldConfig{
		ContentVersion: strings.Repeat("0", 64),
		Layout:         mapLayout{Bounds: [2]float64{12, 12}},
	}, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		cancel()
		select {
		case <-world.done:
		case <-time.After(2 * time.Second):
			t.Error("world did not stop")
		}
		<-world.workerDone
	})
	deadline := time.Now().Add(2 * time.Second)
	for world.stats.summary().Count < 2 && time.Now().Before(deadline) {
		time.Sleep(10 * time.Millisecond)
	}
	recorder := httptest.NewRecorder()
	world.metrics(recorder, httptest.NewRequest("GET", "/metrics", nil))
	if recorder.Code != 200 || recorder.Header().Get("Content-Type") != "application/json" {
		t.Fatalf("unexpected response: %d %q", recorder.Code, recorder.Header().Get("Content-Type"))
	}
	var metrics worldMetrics
	if err := json.Unmarshal(recorder.Body.Bytes(), &metrics); err != nil {
		t.Fatal(err)
	}
	if metrics.Tick.Count < 2 || metrics.Tick.Window < 2 || metrics.Tick.P99Ms <= 0 ||
		metrics.Tick.Overruns != 0 || metrics.Sessions != 0 || metrics.CommandQueue != 0 {
		t.Fatalf("unexpected metrics: %+v", metrics)
	}
}
