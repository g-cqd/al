#!/usr/bin/env bash
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$DIR/../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-log-bench.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

if [[ -n "${AL_BIN:-}" && -x "$AL_BIN" ]]; then
    :
elif [[ -x "$ROOT/.build-release/release/al" ]]; then
    AL_BIN="$ROOT/.build-release/release/al"
elif [[ -x "$ROOT/.build/release/al" ]]; then
    AL_BIN="$ROOT/.build/release/al"
elif command -v al >/dev/null 2>&1; then
    AL_BIN="$(command -v al)"
else
    AL_BIN="$HOME/.local/bin/al"
fi

"$AL_BIN" build "$DIR/log_indexer.al" --target llvm -o "$TMP/log_indexer.ll"
clang -O3 -mcpu=native -Wno-override-module "$DIR/bench_al.c" "$TMP/log_indexer.ll" -o "$TMP/bench_al"

echo "=== 64 MiB Log Newline Scan Benchmark (median of 7) ==="
"$TMP/bench_al"
if command -v rustc >/dev/null 2>&1 && [[ -f "$DIR/log_indexer.rs" ]]; then
    rustc -C opt-level=3 -C target-cpu=native "$DIR/log_indexer.rs" -o "$TMP/bench_rs"
    "$TMP/bench_rs"
fi
if command -v swiftc >/dev/null 2>&1 && [[ -f "$DIR/log_indexer.swift" ]]; then
    swiftc -O "$DIR/log_indexer.swift" -o "$TMP/bench_swift"
    "$TMP/bench_swift"
fi
