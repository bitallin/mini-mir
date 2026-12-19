package main

import (
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestHealthEndpoint(t *testing.T) {
	server := httptest.NewServer(routes())
	defer server.Close()

	response, err := server.Client().Get(server.URL + "/healthz")
	if err != nil {
		t.Fatal(err)
	}
	defer response.Body.Close()

	body, err := io.ReadAll(response.Body)
	if err != nil {
		t.Fatal(err)
	}
	if response.StatusCode != http.StatusOK || response.Header.Get("Content-Type") != "application/json" || string(body) != "{\"status\":\"ok\"}\n" {
		t.Fatalf("unexpected health response: %s %s %q", response.Status, response.Header.Get("Content-Type"), body)
	}
}

func TestLoadWorldConfigAcceptsCompiledBundleWithMapSample(t *testing.T) {
	path := filepath.Join(t.TempDir(), "maps.json")
	bundle := `{"schema_version":1,"content_version":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef","maps":{"map.phase0_fixture":{"bounds_m":[12,12],"interest_radius_m":8,"spawn_xz_m":[0,2]},"map.nightfall_ashroad":{"bounds_m":[96,72],"interest_radius_m":8,"spawn_xz_m":[-31.5,19.5]}}}`
	if err := os.WriteFile(path, []byte(bundle), 0o600); err != nil {
		t.Fatal(err)
	}
	config, err := loadWorldConfig(path)
	if err != nil {
		t.Fatal(err)
	}
	if config.Layout.Bounds != [2]float64{12, 12} || config.Layout.Spawn != [2]float64{0, 2} || config.Layout.InterestRadiusM != 8 {
		t.Fatalf("normal entry no longer reads the regressed fixture boundary: %+v", config.Layout)
	}
	if config.ContentVersion != "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef" {
		t.Fatalf("unexpected content version: %s", config.ContentVersion)
	}
}

func TestLoadWorldConfigRejectsInvalidSampleBoundary(t *testing.T) {
	path := filepath.Join(t.TempDir(), "maps.json")
	bundle := `{"schema_version":1,"content_version":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef","maps":{"map.phase0_fixture":{"bounds_m":[96,72],"interest_radius_m":8,"spawn_xz_m":[-48,0]}}}`
	if err := os.WriteFile(path, []byte(bundle), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := loadWorldConfig(path); err == nil {
		t.Fatal("expected invalid spawn on the map boundary to be rejected")
	}
}
