#!/usr/bin/env bash
# Measure Wave-over-Wave M2 Pro / Linux x86-64 optimization progress against Studies 29–31 targets.
# Runs `al-bench cmd` paired 95% CIs on `Benchmarks/cross_lang/bench.al` + `build/al verify`
# and reports ARM64 disassembly trap counts (`brk`, `b.hs`) and `__text` sizes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

AL_BIN="${1:-$ROOT/build/al}"
AL_BENCH="${2:-$ROOT/build/al-bench}"
ROUNDS="${PCO_BENCH_ROUNDS:-3}"

if [[ ! -x "$AL_BIN" ]]; then
    echo "error: al binary not found at $AL_BIN" >&2
    exit 1
fi
if [[ ! -x "$AL_BENCH" ]]; then
    echo "==> Building standalone al-bench..."
    "$AL_BIN" build --auto -O3 -o "$AL_BENCH" std/bench/cli.al >/dev/null
fi

TMP="$(mktemp -d /tmp/al-pco-scorecard.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Build Benchmarks/cross_lang/bench.al (-O3) & inspect disassembly ==="
"$AL_BIN" verify --auto Benchmarks/cross_lang/bench.al
"$AL_BIN" build -O3 --auto Benchmarks/cross_lang/bench.al -o "$TMP/bench_al" >/dev/null
"$TMP/bench_al"

if command -v objdump >/dev/null 2>&1; then
    objdump -d "$TMP/bench_al" > "$TMP/bench_al.dis"
    for fn in queryTimestamps scanLogs fillLogs _runBenchTs _runBenchLogs; do
        sym="$fn"
        [[ "$sym" != _* ]] && sym="_$sym"
        awk -v f="$sym" '$0 ~ "<" f ">:" {p=1} p {print; if (/^$/) exit}' "$TMP/bench_al.dis" \
            | awk -v name="$fn" '/brk|ud2/{b++} /b\.hs/{bh++} END{if (NR > 0) printf "  %-16s : insns=%-4d traps=%-2d b.hs=%-2d\n", name, NR, b+0, bh+0}'
    done
fi

echo ""
echo "=== 2. Binary __text sizes (build/al & build/al-bench) ==="
if command -v size >/dev/null 2>&1; then
    printf "  build/al       : %s\n" "$(size -m "$AL_BIN" 2>/dev/null | grep 'Section __text' | head -n 1 || size "$AL_BIN" | tail -n 1)"
    printf "  build/al-bench : %s\n" "$(size -m "$AL_BENCH" 2>/dev/null | grep 'Section __text' | head -n 1 || size "$AL_BENCH" | tail -n 1)"
fi

echo ""
echo "=== 2b. Compile-Latency Baseline (W11 ThinLTO / W14 TPDE -O0 fast dev) ==="
t0=$(python3 -c 'import time; print(int(time.time()*1000))')
"$AL_BIN" build -O0 --auto Benchmarks/cross_lang/bench.al -o "$TMP/bench_o0" >/dev/null
t1=$(python3 -c 'import time; print(int(time.time()*1000))')
echo "  bench.al (-O0, 3 files) : $((t1 - t0)) ms"

echo ""
echo "=== 3. Cross-language parity + paired al-bench cmd (95% Bootstrap CI) ==="
python3 Benchmarks/cross_lang/run_cross_lang.py \
    --al-bin "$AL_BIN" \
    --al-bench "$AL_BENCH" \
    --al-bench-rounds "$ROUNDS"
