#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-bench.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

if [[ -n "${AL_BIN:-}" && -x "$AL_BIN" ]]; then
    echo "=== Using AL_BIN=$AL_BIN ==="
else
    echo "=== Building release al compiler (--scratch-path .build-release) ==="
    (cd "$ROOT" && swift build -c release --scratch-path .build-release --product al >/dev/null)
    AL_BIN="$ROOT/.build-release/release/al"
fi

echo "=== 1. Compiling al kernels via LLVM -O3 (arm64+NEON) ==="
"$AL_BIN" build "$ROOT/Benchmarks/kernels.al" --target llvm -o "$TMP/al_kernels.ll" >/dev/null

echo "=== 2. Compiling self-hosted al lexer (3 files) via LLVM -O3 ==="
"$AL_BIN" build "$ROOT/bootstrap/lexer/lexer.al" --target llvm -o "$TMP/al_lex.ll" >/dev/null

echo "=== 3. Linking al + C ABAB CPU-time benchmark harness (-O3 -mcpu=native) ==="
clang -O3 -mcpu=native -Wno-override-module "$ROOT/Benchmarks/bench_al_and_c.c" "$TMP/al_kernels.ll" "$TMP/al_lex.ll" -o "$TMP/bench_al_c"

echo "=== 4. Compiling Rust benchmark (rustc -C opt-level=3 -C target-cpu=native) ==="
rustc -C opt-level=3 -C target-cpu=native "$ROOT/Benchmarks/bench_rust.rs" -o "$TMP/bench_rust"

echo ""
echo "=== Running Apple Silicon Throughput Benchmarks (warmup + interleaved ABAB CPU-time median of 7) ==="
uptime
cat "$ROOT/bootstrap/lexer/token.al" "$ROOT/bootstrap/lexer/scanners.al" "$ROOT/bootstrap/lexer/lexer.al" > "$TMP/corpus.al"
"$TMP/bench_al_c" "$TMP/corpus.al"
"$TMP/bench_rust"
