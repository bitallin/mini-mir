#!/usr/bin/env bash
set -euo pipefail

# Phase 2 local gate. Runs every check that can be reproduced without a
# physical device; see docs/reports/PHASE_2_REVIEW.md.
if ! command -v rg >/dev/null; then
    echo 'phase2-check requires ripgrep (rg) on PATH' >&2
    exit 1
fi
mkdir -p build/ci
log=build/ci/phase2-check.log
{
    printf 'Phase 2 local gate: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    timeout 15m make nightfall-assets
    timeout 20m make content-test phase2-asset-test
    timeout 20m make client-check
    timeout 40m make \
        sfx-check hud-check \
        field-check field-auto-check field-potion-check field-loop-check \
        field-takeover-check field-danger-check field-flash-check field-shake-check \
        field-settings-check field-footstep-check \
        trial-check duo-check career-check classes-check server-check
} 2>&1 | tee "$log"
