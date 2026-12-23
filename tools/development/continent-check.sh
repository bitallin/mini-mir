#!/usr/bin/env bash
set -euo pipefail

# First Continent local gate: reproducible checks that do not require a
# physical device or external network service; see
# docs/reports/FIRST_CONTINENT.md.
if ! command -v rg >/dev/null; then
    echo 'continent-check requires ripgrep (rg) on PATH' >&2
    exit 1
fi
if ! command -v xvfb-run >/dev/null; then
    echo 'continent-check requires xvfb-run on PATH' >&2
    exit 1
fi
mkdir -p build/ci
log=build/ci/continent-check.log
{
    printf 'First Continent local gate: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    timeout 240m make client-check content-test server-check continent-e2e
} 2>&1 | tee "$log"
