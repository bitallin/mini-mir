package main

import (
	"context"
	"encoding/json"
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

func TestMetricsEndpoint(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	world := newWorldEndpoint(ctx, worldConfig{
		ContentVersion: strings.Repeat("0", 64),
		Layout:         mapLayout{Bounds: [2]float64{12, 12}},
	}, nil)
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
