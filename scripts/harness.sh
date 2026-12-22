#!/usr/bin/env bash
# Pure-al 6-axis quality, safety, security, correctness & performance harness runner (ZERO Swift).
#
# Axes:
#   A = Language / Lint / Reproducible DDC
#   B = Formal Proofs (RUP verify + MutDafny spec/body mutation)
#   C = Safety / Correctness (pure-al DudectStats + Cache Soundness + Full Suite in --profile=full)
#   D = Security / Post-RA CT+DMP / Soundness / DevTools (16/16 E2E)
#   E = Performance (compiler & runtime benchmarks in --profile=full)
#   F = Examples Build Smoke (12/12) + Bit-for-Bit Reproducible Object Check
#
# Usage:
#   scripts/harness.sh --profile=fast               # local pre-push scorecard
#   scripts/harness.sh --profile=full               # full CI / nightly release gate
#   scripts/harness.sh --profile=fast --axis A,B,D  # run selected axes only
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
PROFILE="fast"
AXES="A,B,C,D,F"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile=*) PROFILE="${1#*=}" ;;
    --profile)   PROFILE="${2:?missing profile}"; shift ;;
    --axis=*)    AXES="${1#*=}" ;;
    --axis)      AXES="${2:?missing axis list}"; shift ;;
    -h|--help)
      sed -n '2,15p' "$0"
      exit 0
      ;;
    *)
      echo "harness.sh: unknown argument '$1'" >&2
      exit 2
      ;;
  esac
  shift
done

if [[ "$PROFILE" == "full" && "$AXES" == "A,B,C,D,F" ]]; then
  AXES="A,B,C,D,E,F"
fi

[[ -x "$AL_BIN" ]] || { echo "harness.sh: compiler binary missing at $AL_BIN (run bash seed/bootstrap.sh build/al)" >&2; exit 2; }

has_axis() { [[ ",$AXES," == *",$1,"* ]]; }

PASS=0
FAIL=0
run_step() {
  local label="$1"; shift
  local t0 t1 dt
  t0="$(date +%s)"
  if (cd "$ROOT" && "$@"); then
    t1="$(date +%s)"
    dt=$((t1 - t0))
    printf '  [PASS] %-56s (%ds)\n' "$label" "$dt"
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s\n' "$label" >&2
    FAIL=$((FAIL + 1))
  fi
}

echo "=== al Pure-al 6-Axis SOTA Harness (profile=$PROFILE, axes=$AXES) ==="
echo "Binary : $AL_BIN"

if has_axis A; then
  run_step "Axis A: al lint (all compiler + std + examples .al)" bash -c '
    find compiler std examples -name "*.al" -print0 | xargs -0 "'"$AL_BIN"'" lint
  '
  if [[ "$PROFILE" == "full" ]]; then
    run_step "Axis A: 3-Compiler Wheeler DDC" bash scripts/gate.sh ddc
  fi
fi

if has_axis B; then
  run_step "Axis B: RUP formal verify (core proven kernels)" bash -c '
    for f in examples/clamp.al std/encoding/leb128.al std/collections/ring.al std/time/date.al; do
      "'"$AL_BIN"'" verify --auto "$f"
    done
  '
  run_step "Axis B: MutDafny spec/body mutation census (clamp.al)" \
    "$AL_BIN" mutate --auto examples/clamp.al
fi

if has_axis C; then
  run_step "Axis C: pure-al DudectStats Welch t-test (harness.al)" \
    "$AL_BIN" test --auto std/tools/harness.al
  run_step "Axis C: Incremental Cache Soundness (11/11)" \
    bash scripts/test_inc_cache_soundness.sh
  if [[ "$PROFILE" == "full" ]]; then
    run_step "Axis C: Full test suite (al_tests/run_all.sh)" bash al_tests/run_all.sh
  fi
fi

if has_axis D; then
  run_step "Axis D: DevTools, Post-RA CT+DMP & Soundness E2E (16/16)" \
    env AL_BIN="$AL_BIN" bash scripts/test_devtools_e2e.sh
fi

if has_axis E; then
  run_step "Axis E: Compiler Speed & Incremental Benchmarks" bash scripts/bench_compiler.sh
  if [[ "$PROFILE" == "full" ]]; then
    run_step "Axis E: Runtime -O3 Throughput Benchmarks" bash scripts/bench_runtime.sh
  fi
fi

if has_axis F; then
  run_step "Axis F: Executable Examples Build Smoke (12/12)" \
    env AL_BIN="$AL_BIN" bash scripts/test_examples_build.sh
  run_step "Axis F: Bit-for-Bit Reproducible Object Check (clamp.al)" bash -c '
    tmp="$(mktemp -d /tmp/al-repro.XXXXXX)"
    trap "rm -rf \"$tmp\"" EXIT
    "'"$AL_BIN"'" build-obj -O2 --auto examples/clamp.al -o "$tmp/a.o" >/dev/null
    "'"$AL_BIN"'" build-obj -O2 --auto examples/clamp.al -o "$tmp/b.o" >/dev/null
    cmp -s "$tmp/a.o" "$tmp/b.o"
  '
fi

echo ""
echo "Harness summary: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
