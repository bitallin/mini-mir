#!/usr/bin/env bash
set -euo pipefail

# Phase 8 local gate: reproducible checks from Phases 0-8 that do not require
# a physical device or external network service; see
# docs/reports/PHASE_8_REALMS_OPS.md.
if ! command -v rg >/dev/null; then
    echo 'phase8-check requires ripgrep (rg) on PATH' >&2
    exit 1
fi
if ! command -v xvfb-run >/dev/null; then
    echo 'phase8-check requires xvfb-run on PATH' >&2
    exit 1
fi
mkdir -p build/ci
log=build/ci/phase8-check.log
{
    printf 'Phase 8 local gate: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    timeout 240m make client-check content-test server-check multiplayer-check combat-check growth-check persistence-check realm-check phase6-e2e phase7-e2e phase8-e2e
} 2>&1 | tee "$log"
