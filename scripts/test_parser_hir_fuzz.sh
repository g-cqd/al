#!/usr/bin/env bash
# Wave 63 (t941 — BSOTA-47 W64-B): Grammar & Byte-Mutation Parser/HIR Fuzzer Gate
# Builds `tools/al_parse_fuzz.al` with `--sanitize=asan,ubsan` and drives N adversarial
# mutated seeds (default 1000) through `lexTokenize` -> `AstModParser` -> `AstToHir` -> `HirVerifier`.
#
# Usage:
#   AL_BIN=~/.local/bin/al bash scripts/test_parser_hir_fuzz.sh [--seeds 1000] [--start-seed 0]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AL_BIN="${AL_BIN:-$(command -v al || true)}"
SEEDS=1000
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

TMP="$(mktemp -d /tmp/al-parse-fuzz.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

export AL_STD_DIR="$ROOT/std"
BIN="$TMP/al_parse_fuzz"

t0="$(python3 -c 'import time; print(time.monotonic())')"
(cd "$ROOT" && "$AL_BIN" build --auto --sanitize=asan,ubsan tools/al_parse_fuzz.al -o "$BIN")
t1="$(python3 -c 'import time; print(time.monotonic())')"

"$BIN" --seeds "$SEEDS" --start-seed "$START_SEED"
t2="$(python3 -c 'import time; print(time.monotonic())')"

python3 - "$t0" "$t1" "$t2" "$SEEDS" <<'PY'
import sys
t0, t1, t2, seeds = float(sys.argv[1]), float(sys.argv[2]), float(sys.argv[3]), int(sys.argv[4])
print(f"PASS: parser/HIR fuzz gate ({seeds}/{seeds} seeds, build={t1-t0:.2f}s, fuzz={t2-t1:.2f}s, total={t2-t0:.2f}s)")
PY
