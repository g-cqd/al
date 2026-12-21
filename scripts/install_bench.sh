#!/usr/bin/env bash
# Installs `al-bench` (100% pure-al native binary) + optional `libalbench_interpose` into ~/.local/bin & ~/.local/lib.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL="${AL_BIN:-$ROOT/build/al}"
BIN_DIR="${PREFIX_BIN:-$HOME/.local/bin}"
LIB_DIR="${PREFIX_LIB:-$HOME/.local/lib}"

if [ ! -x "$AL" ]; then
    echo "Bootstrapping pure-al compiler at $AL..."
    bash "$ROOT/seed/bootstrap.sh" "$AL"
fi

mkdir -p "$BIN_DIR" "$LIB_DIR"
cd "$ROOT"
"$AL" build --auto -O3 -o "$BIN_DIR/al-bench" std/bench/cli.al
echo "Installed $BIN_DIR/al-bench"

if command -v clang >/dev/null 2>&1; then
    EXT="so"
    if [ "$(uname -s)" = "Darwin" ]; then EXT="dylib"; fi
    clang -O3 -shared -fPIC std/bench/al_bench_interpose.c -o "$LIB_DIR/libalbench_interpose.$EXT"
    echo "Installed $LIB_DIR/libalbench_interpose.$EXT"
fi

"$BIN_DIR/al-bench" --version
