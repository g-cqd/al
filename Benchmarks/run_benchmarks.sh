#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-bench.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

AL_BIN="${AL_BIN:-$ROOT/build/al}"
if [[ ! -x "$AL_BIN" ]]; then
    echo "=== Bootstrapping al compiler -> $AL_BIN (ZERO Swift!) ==="
    bash "$ROOT/seed/bootstrap.sh" "$AL_BIN"
fi
echo "=== Using AL_BIN=$AL_BIN ==="

echo "=== 1. Compiling al kernels via al build --emit=llvm (-O3 arm64+NEON) ==="
"$AL_BIN" build --emit=llvm --auto "$ROOT/Benchmarks/kernels.al" -o "$TMP/al_kernels.ll" >/dev/null

echo "=== 2. Compiling self-hosted al lexer (compiler/lexer/lexer.al) ==="
"$AL_BIN" build --emit=llvm --auto "$ROOT/compiler/lexer/lexer.al" -o "$TMP/al_lex.ll" >/dev/null

echo "=== 3. Linking al + C ABAB CPU-time benchmark harness (-O3 -mcpu=native) ==="
clang -O3 -mcpu=native -Wno-override-module "$ROOT/Benchmarks/bench_al_and_c.c" "$TMP/al_kernels.ll" "$TMP/al_lex.ll" -o "$TMP/bench_al_c"

echo "=== 4. Compiling Rust benchmark (rustc -C opt-level=3 -C target-cpu=native) ==="
if command -v rustc >/dev/null 2>&1; then
    rustc -C opt-level=3 -C target-cpu=native "$ROOT/Benchmarks/bench_rust.rs" -o "$TMP/bench_rust"
fi

echo ""
echo "=== Running Apple Silicon Throughput Benchmarks (warmup + interleaved ABAB CPU-time median of 7) ==="
uptime
cat "$ROOT/compiler/lexer/token.al" "$ROOT/compiler/lexer/scanners.al" "$ROOT/compiler/lexer/lexer.al" > "$TMP/corpus.al"
"$TMP/bench_al_c" "$TMP/corpus.al"
if [[ -x "$TMP/bench_rust" ]]; then
    "$TMP/bench_rust"
fi
