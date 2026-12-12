#!/usr/bin/env bash
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
TMP="/tmp/al-log-bench-$$"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

AL_BIN="${AL_BIN:-$HOME/.local/bin/al}"
"$AL_BIN" build "$DIR/log_indexer.al" --target llvm -o "$TMP/log_indexer.ll"
clang -O3 -mcpu=native "$DIR/bench_al.c" "$TMP/log_indexer.ll" -o "$TMP/bench_al"

echo "=== 64 MiB Log Newline Scan Benchmark (median of 7) ==="
"$TMP/bench_al"
if command -v rustc >/dev/null 2>&1; then
    rustc -C opt-level=3 -C target-cpu=native "$DIR/log_indexer.rs" -o "$TMP/bench_rs"
    "$TMP/bench_rs"
fi
if command -v swiftc >/dev/null 2>&1; then
    swiftc -O "$DIR/log_indexer.swift" -o "$TMP/bench_swift"
    "$TMP/bench_swift"
fi
