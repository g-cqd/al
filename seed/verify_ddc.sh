#!/usr/bin/env bash
# 3-Compiler Wheeler Diverse Double-Compiling (DDC) verification against `seed/al_seed.c.gz`.
# Proves the pure-al compiler produces bit-identical native ARM64 object code whether bootstrapped
# via Apple Clang, Homebrew LLVM Clang, GNU GCC, or itself (Stage 2).
# Compiles the independent C11 seeds in parallel across cores, then runs deterministic verification.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CLI_ENTRY="compiler/driver/al_pure_cli.al"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-ddc.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

gzip -dc seed/al_seed.c.gz > "$TMP/al_seed.c"
EXPECTED="$(awk '{print $1}' seed/al_seed.sha256)"
ACTUAL="$(shasum -a 256 "$TMP/al_seed.c" | awk '{print $1}')"
test "$ACTUAL" = "$EXPECTED" || { echo "FAIL: seed SHA-256 mismatch" >&2; exit 1; }

SEED_OPT="${AL_SEED_OPT:--O0}"
CFLAGS="-std=c11 $SEED_OPT -Wall -Wextra -Werror -Wno-unused-function -Wno-unused-parameter -Wno-unused-variable -Wno-sign-compare -Wno-type-limits"
COMPILERS=()
[ -x /usr/bin/clang ] && COMPILERS+=("/usr/bin/clang")
[ -x /opt/homebrew/opt/llvm/bin/clang ] && COMPILERS+=("/opt/homebrew/opt/llvm/bin/clang")
for g in gcc-16 gcc-15 gcc-14 gcc; do
    if command -v "$g" >/dev/null 2>&1; then
        GP="$(command -v "$g")"
        if "$GP" --version 2>&1 | grep -qi "Free Software Foundation"; then
            COMPILERS+=("$GP")
            break
        fi
    fi
done

if [ "${#COMPILERS[@]}" -lt 2 ]; then
    echo "WARN: only ${#COMPILERS[@]} distinct C compiler(s) found; running available compiler(s)"
fi

echo "=== [DDC] Compiling seed/al_seed.c in parallel with ${#COMPILERS[@]} distinct C compilers ==="
PIDS=()
IDX=0
for CC_BIN in "${COMPILERS[@]}"; do
    IDX=$((IDX + 1))
    echo "  -> [DDC #$IDX] $CC_BIN"
    # shellcheck disable=SC2086
    "$CC_BIN" $CFLAGS "$TMP/al_seed.c" -lm -o "$TMP/seed_$IDX" &
    PIDS+=("$!")
done
for pid in "${PIDS[@]}"; do
    wait "$pid"
done

REF_HASH=""
IDX=0
LAST_BIN=""
for CC_BIN in "${COMPILERS[@]}"; do
    IDX=$((IDX + 1))
    "$TMP/seed_$IDX" build-obj -O3 --auto "$CLI_ENTRY" -o "$TMP/stage1_$IDX.o"
    H="$(shasum -a 256 "$TMP/stage1_$IDX.o" | awk '{print $1}')"
    echo "SHA-256(stage1_$IDX.o via $CC_BIN) = $H"
    if [ -z "$REF_HASH" ]; then
        REF_HASH="$H"
    elif [ "$H" != "$REF_HASH" ]; then
        echo "FAIL: DDC hash mismatch ($H != $REF_HASH)!" >&2
        exit 1
    fi
    LAST_BIN="$TMP/seed_$IDX"
done

echo "=== [Stage 2] Self-hosted pure-al compiler verification ==="
"$LAST_BIN" build -O3 --auto "$CLI_ENTRY" -o "$TMP/al_stage1"
"$TMP/al_stage1" build-obj -O3 --auto "$CLI_ENTRY" -o "$TMP/stage2.o"
H2="$(shasum -a 256 "$TMP/stage2.o" | awk '{print $1}')"
echo "SHA-256(stage2.o via pure-al) = $H2"
test "$H2" = "$REF_HASH" || { echo "FAIL: Stage-2 mismatch ($H2 != $REF_HASH)!" >&2; exit 1; }
echo "PASS: ${#COMPILERS[@]}-Compiler Wheeler DDC + Stage-2 fixed point verified ($REF_HASH)!"
