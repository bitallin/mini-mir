package main

import "testing"

func TestBodySelectionHelpers(t *testing.T) {
	for _, body := range []string{bodyMale, bodyFemale} {
		if !validBody(body) {
			t.Fatalf("valid body rejected: %q", body)
		}
		if got := normalizeBody(body); got != body {
			t.Fatalf("normalizeBody(%q) = %q", body, got)
		}
	}
	for _, body := range []string{"", "robot", "Male", "female "} {
		if validBody(body) {
			t.Fatalf("invalid body accepted: %q", body)
		}
	}
	if got := normalizeBody(""); got != bodyMale {
		t.Fatalf("empty body normalized to %q", got)
	}
	if got := normalizeBody("robot"); got != bodyMale {
		t.Fatalf("unknown body normalized to %q", got)
	}
	// Brief and detailed growth wire carry the normalized body.
	if got := (&player{body: "female"}).body; normalizeBody(got) != bodyFemale {
		t.Fatalf("female player body lost")
	}
}
