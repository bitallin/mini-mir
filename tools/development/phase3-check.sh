#!/usr/bin/env bash
set -euo pipefail

# Phase 3 local gate. Runs every reproducible check that does not require a
# physical device; see docs/reports/PHASE_3_COMBAT.md.
if ! command -v rg >/dev/null; then
    echo 'phase3-check requires ripgrep (rg) on PATH' >&2
    exit 1
fi
if ! command -v xvfb-run >/dev/null; then
    echo 'phase3-check requires xvfb-run on PATH' >&2
    exit 1
fi
mkdir -p build/ci
log=build/ci/phase3-check.log
{
    printf 'Phase 3 local gate: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    timeout 60m make client-check content-test server-check multiplayer-check combat-check
} 2>&1 | tee "$log"
