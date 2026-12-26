#!/usr/bin/env bash
set -euo pipefail

# Pipefail preserves failures from make as well as tee. Keep logs on failure.
mkdir -p build/ci
timeout 25m make -j2 check 2>&1 | tee build/ci/check.log
timeout 5m make art-prepare art-check 2>&1 | tee build/ci/art-check.log
timeout 3m make postgres-check 2>&1 | tee build/ci/postgres-check.log
