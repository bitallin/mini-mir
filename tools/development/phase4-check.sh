#!/usr/bin/env bash
set -euo pipefail

# Phase 4 local gate. Runs every reproducible check that does not require a
# physical device; see docs/reports/PHASE_4_GROWTH.md.
if ! command -v rg >/dev/null; then
    echo 'phase4-check requires ripgrep (rg) on PATH' >&2
    exit 1
fi
if ! command -v xvfb-run >/dev/null; then
    echo 'phase4-check requires xvfb-run on PATH' >&2
    exit 1
fi
mkdir -p build/ci
log=build/ci/phase4-check.log
{
    printf 'Phase 4 local gate: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    timeout 90m make client-check content-test server-check multiplayer-check combat-check growth-check persistence-check
} 2>&1 | tee "$log"
