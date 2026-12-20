#!/usr/bin/env bash
set -euo pipefail

# Phase 5 local gate: every reproducible check from Phases 0-5 that does not
# require a physical device or external network service; see
# docs/reports/PHASE_5_ONLINE.md.
if ! command -v rg >/dev/null; then
    echo 'phase5-check requires ripgrep (rg) on PATH' >&2
    exit 1
fi
if ! command -v xvfb-run >/dev/null; then
    echo 'phase5-check requires xvfb-run on PATH' >&2
    exit 1
fi
mkdir -p build/ci
log=build/ci/phase5-check.log
{
    printf 'Phase 5 local gate: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    timeout 120m make client-check content-test server-check multiplayer-check combat-check growth-check persistence-check realm-check
} 2>&1 | tee "$log"
