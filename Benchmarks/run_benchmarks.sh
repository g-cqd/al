#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d /tmp/al-bench.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Building release al-0 compiler ==="
(cd "$ROOT" && swift build -c release --product al >/dev/null)
AL_BIN="$(cd "$ROOT" && swift build -c release --show-bin-path)/al"

echo "=== 1. Compiling al kernels directly to Mach-O arm64+NEON .o (Lane 1) ==="
"$AL_BIN" build "$ROOT/Benchmarks/kernels.al" --target macho -o "$TMP/al_kernels.o" >/dev/null

echo "=== 2. Compiling self-hosted al lexer (3 files) via LLVM -O3 (Lane 2) ==="
cat "$ROOT/bootstrap/lexer/token.al" \
    <(tail -n +2 "$ROOT/bootstrap/lexer/scanners.al") \
    <(tail -n +2 "$ROOT/bootstrap/lexer/lexer.al") > "$TMP/al_lex_combined.al"
"$AL_BIN" build "$TMP/al_lex_combined.al" --target llvm -o "$TMP/al_lex.ll" >/dev/null

echo "=== 3. Linking al + C benchmark harness (-O3 -mcpu=native) ==="
clang -O3 -mcpu=native "$ROOT/Benchmarks/bench_al_and_c.c" "$TMP/al_kernels.o" "$TMP/al_lex.ll" -o "$TMP/bench_al_c"

echo "=== 4. Compiling Rust benchmark (rustc -C opt-level=3 -C target-cpu=native) ==="
rustc -C opt-level=3 -C target-cpu=native "$ROOT/Benchmarks/bench_rust.rs" -o "$TMP/bench_rust"

echo ""
echo "=== Running Apple Silicon Throughput Benchmarks (median of 7 runs) ==="
"$TMP/bench_al_c" "$TMP/al_lex_combined.al"
"$TMP/bench_rust"
