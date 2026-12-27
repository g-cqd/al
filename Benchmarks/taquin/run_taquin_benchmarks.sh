#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

AL="${AL_BIN:-${HOME}/.local/bin/al}"
if [ ! -x "$AL" ]; then
    AL="build/al"
fi
if [ ! -x "$AL" ]; then
    echo "error: al compiler binary not found (set AL_BIN or install ~/.local/bin/al)" >&2
    exit 1
fi
export AL_STD_DIR="${AL_STD_DIR:-$PWD/std}"

echo "=== 1. Lint, FormalSAT Verify & Sanitized Inline Tests on al Taquin modules ==="
"$AL" lint Benchmarks/taquin/taquin_board.al Benchmarks/taquin/taquin_solver.al
"$AL" verify Benchmarks/taquin/taquin_board.al Benchmarks/taquin/taquin_solver.al
"$AL" test --auto --sanitize=all Benchmarks/taquin/taquin_board.al

echo "=== 2. Compiling al (LLVM -O3 -mcpu=native -flto), Rust (-O3 native LTO) & Swift (-O -wmo) ==="
CLANG="clang"
if [ -x "/opt/homebrew/opt/llvm@23/bin/clang" ]; then
    CLANG="/opt/homebrew/opt/llvm@23/bin/clang"
elif [ -x "/opt/homebrew/opt/llvm/bin/clang" ]; then
    CLANG="/opt/homebrew/opt/llvm/bin/clang"
fi
echo "al compiler   : $("$AL" --version)"
echo "al LLVM clang : $("$CLANG" --version | head -n 1)"
"$AL" build --emit=llvm -O3 Benchmarks/taquin/taquin_board.al Benchmarks/taquin/taquin_solver.al -o "$TMP/taquin_al.ll" >/dev/null
"$CLANG" -O3 -mcpu=native -flto -Wno-override-module -c Benchmarks/taquin/bench_al.c -o "$TMP/bench_al.bc"
"$CLANG" -O3 -mcpu=native -flto -Wno-override-module -c "$TMP/taquin_al.ll" -o "$TMP/taquin_al.bc"
"$CLANG" -O3 -mcpu=native -flto "$TMP/bench_al.bc" "$TMP/taquin_al.bc" -o "$TMP/bench_al"
rustc -C opt-level=3 -C target-cpu=native -C lto=fat -C codegen-units=1 Benchmarks/taquin/taquin.rs -o "$TMP/bench_rust"
swiftc -O -whole-module-optimization Benchmarks/taquin/taquin.swift -o "$TMP/bench_swift"

echo "=== 3. Running Median-of-7 Apple Silicon Benchmarks ==="
"$TMP/bench_al" > "$TMP/out_al.txt"
"$TMP/bench_rust" > "$TMP/out_rust.txt"
"$TMP/bench_swift" > "$TMP/out_swift.txt"

cat "$TMP/out_al.txt"
echo "---"
cat "$TMP/out_rust.txt"
echo "---"
cat "$TMP/out_swift.txt"

echo "=== 4. Bit-for-Bit Parity Verification (al == Rust == Swift) ==="
python3 - "$TMP/out_al.txt" "$TMP/out_rust.txt" "$TMP/out_swift.txt" <<'PY'
import sys

def parse(path):
    d = {}
    with open(path) as f:
        for line in f:
            for tok in line.strip().split():
                k, v = tok.split("=")
                d[k] = v
    return d

a, r, s = [parse(p) for p in sys.argv[1:4]]
for key in ["GEN3_CHK", "GEN4_CHK", "SOLVE3_MOVES", "SOLVE3_NODES", "SOLVE4_MOVES", "SOLVE4_NODES"]:
    assert a[key] == r[key] == s[key], f"MISMATCH on {key}: al={a[key]} rust={r[key]} swift={s[key]}"
print(f"PARITY 100% VERIFIED:")
print(f"  3x3 Gen Checksum : 0x{a['GEN3_CHK']} (100,000 solvable boards)")
print(f"  4x4 Gen Checksum : 0x{a['GEN4_CHK']} (100,000 solvable boards)")
print(f"  3x3 IDA* Optimal : {a['SOLVE3_MOVES']} total moves across 2,000 boards ({int(a['SOLVE3_NODES']):,} nodes)")
print(f"  4x4 IDA* Optimal : {a['SOLVE4_MOVES']} total moves across 12 hard 15-puzzles ({int(a['SOLVE4_NODES']):,} nodes)")
print()
print(f"{'Benchmark':<34} | {'al (ms)':>10} | {'Rust (ms)':>10} | {'Swift (ms)':>10} | {'al vs Rust':>10} | {'al vs Swift':>11}")
print("-" * 100)
rows = [
    ("3x3 Gen (100,000 solvable)", "GEN3_MS"),
    ("4x4 Gen (100,000 solvable)", "GEN4_MS"),
    ("3x3 IDA* Solve (2,000 boards)", "SOLVE3_MS"),
    ("4x4 IDA* Solve (12 hard 15-puz)", "SOLVE4_MS"),
]
for label, k in rows:
    va, vr, vs = float(a[k]), float(r[k]), float(s[k])
    print(f"{label:<34} | {va:10.3f} | {vr:10.3f} | {vs:10.3f} | {vr/va:9.2f}x | {vs/va:10.2f}x")
PY
