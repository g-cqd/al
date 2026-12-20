#!/usr/bin/env bash
# Generic 6-axis quality, safety, security, correctness & performance harness runner for `al`.
#
# Usage:
#   scripts/harness.sh --profile=fast               # <= 30 s local pre-push scorecard
#   scripts/harness.sh --profile=full               # full CI / nightly release gate
#   scripts/harness.sh --profile=fast --axis A,B    # run selected axes only
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH="${HARNESS_SCRATCH:-/tmp/al-harness-build}"
CONFIG="${HARNESS_CONFIG:-debug}"

swift build --scratch-path "$SCRATCH" -c "$CONFIG" --product al-harness >/dev/null
exec "$SCRATCH/$CONFIG/al-harness" run --manifest "$ROOT/harness.toml" --root "$ROOT" "$@"
