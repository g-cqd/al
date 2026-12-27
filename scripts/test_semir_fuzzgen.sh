#!/usr/bin/env bash
# Wave 64 (t947 — BSOTA-47 W64-D): 4-Way `SemIR v2` Mid-End Differential Fuzzing Gate
# Builds `tools/al_semir_fuzz.al` and verifies N random `SemIrVerifier`-certified `SemIR v2` CFGs across:
#   1. `SemIrEval` (unoptimized reference interpreter)
#   2. `AegraphOpt` + `SemIrVerifier` + `SemIrEval` (TV-certified e-graph equivalence!)
#   3. `SemC11Emit` -> `cc -std=c11 -O2 -Wpedantic -Wall -Wextra -Werror` -> native execution
#   4. `SemToLlvm` -> `clang -O2` -> native execution
#   5. `SemTpdeEmit.emitWasm32` -> Node.js V8 WebAssembly 1.0 execution
#
# Usage:
#   AL_BIN=~/.local/bin/al bash scripts/test_semir_fuzzgen.sh [--seeds 100] [--start-seed 0]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AL_BIN="${AL_BIN:-$(command -v al || true)}"
SEEDS=100
START_SEED=0

while [ $# -gt 0 ]; do
    case "$1" in
        --seeds) SEEDS="$2"; shift 2 ;;
        --start-seed) START_SEED="$2"; shift 2 ;;
        *) echo "usage: $0 [--seeds N] [--start-seed S]" >&2; exit 2 ;;
    esac
done

if [ -z "$AL_BIN" ] || [ ! -x "$AL_BIN" ]; then
    echo "FAIL: AL_BIN not found or not executable ($AL_BIN)" >&2
    exit 1
fi
for req in cc clang node; do
    if ! command -v "$req" >/dev/null 2>&1; then
        echo "FAIL: required tool '$req' not found" >&2
        exit 1
    fi
done

TMP="$(mktemp -d /tmp/al-semir-fuzzgen.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

now_ms() {
    node -e 'process.stdout.write(String(Date.now()))'
}

T_START="$(now_ms)"
"$AL_BIN" build -O2 --auto "$ROOT/tools/al_semir_fuzz.al" -o "$TMP/al_semir_fuzz" >/dev/null
"$TMP/al_semir_fuzz" "$SEEDS" "$START_SEED"
T_END="$(now_ms)"
ELAPSED_S="$(node -e "process.stdout.write(((Number(process.argv[1]) - Number(process.argv[2])) / 1000).toFixed(2))" "$T_END" "$T_START")"
echo "scripts/test_semir_fuzzgen.sh: ${SEEDS}/${SEEDS} seeds 4-way + AegraphOpt PASS (${ELAPSED_S}s)"
