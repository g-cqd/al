#!/usr/bin/env bash
# Zero-Swift reproducible bootstrap of the pure-`al` compiler from `seed/al_seed.c.gz`.
# Requires ONLY a POSIX C11 compiler (`cc` / `clang` / `gcc`), `gzip`, and `libLLVM`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CC="${CC:-cc}"
OUT="${1:-$ROOT/build/al}"
CLI_ENTRY="compiler/driver/al_pure_cli.al"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-seed-boot.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1/4] Verifying seed/al_seed.c.gz SHA-256 ==="
gzip -dc seed/al_seed.c.gz > "$TMP/al_seed.c"
EXPECTED="$(awk '{print $1}' seed/al_seed.sha256)"
ACTUAL="$(shasum -a 256 "$TMP/al_seed.c" | awk '{print $1}')"
if [ "$ACTUAL" != "$EXPECTED" ]; then
    echo "FAIL: seed/al_seed.c SHA-256 mismatch (expected $EXPECTED, got $ACTUAL)" >&2
    exit 1
fi
echo "OK: seed/al_seed.c SHA-256 = $ACTUAL"

echo "=== [2/4] Compiling Stage-0 seed with $CC -std=c11 -O0 ==="
# Stage-0 runs only twice (building Stage-1 and stage1.o), where >95% of wall time is inside
# libLLVM.dylib C++ codegen — `-O0` cuts C11 seed compile time ~10x while keeping strict
# `-Wall -Wextra -Werror` and bit-identical Stage-1 == Stage-2 output.
SEED_OPT="${AL_SEED_OPT:--O0}"
EXTRA_LIBS="-lm"
if [ "$(uname -s)" = "Linux" ]; then
    EXTRA_LIBS="-rdynamic -lm -ldl -lpthread"
fi
# shellcheck disable=SC2086
"$CC" -std=c11 "$SEED_OPT" -Wall -Wextra -Werror \
    -Wno-unused-function -Wno-unused-parameter -Wno-unused-variable -Wno-sign-compare -Wno-type-limits \
    "$TMP/al_seed.c" $EXTRA_LIBS -o "$TMP/al_seed"

echo "=== [3/4] Stage-0 seed compiles pure-al Stage-1 -> Stage-2 ==="
mkdir -p "$(dirname "$OUT")"
"$TMP/al_seed" build -O3 --auto "$CLI_ENTRY" -o "$TMP/al_stage1"
# Default to 8-shard parallel `-O3` (~2s, bit-identical output, identical build-obj speed);
# pass `AL_BOOTSTRAP_LTO=1` for `--single-thread` whole-program binary size/latency tuning.
if [ "${AL_BOOTSTRAP_LTO:-0}" = "1" ]; then
    "$TMP/al_stage1" build -O3 --single-thread --auto "$CLI_ENTRY" -o "$OUT"
else
    "$TMP/al_stage1" build -O3 --auto "$CLI_ENTRY" -o "$OUT"
fi

echo "=== [4/4] Checking Stage-1 == Stage-2 bit-identical object fixed point ==="
"$TMP/al_seed" build-obj -O3 --auto "$CLI_ENTRY" -o "$TMP/stage1.o"
"$TMP/al_stage1" build-obj -O3 --auto "$CLI_ENTRY" -o "$TMP/stage1b.o"
"$OUT" build-obj -O3 --auto "$CLI_ENTRY" -o "$TMP/stage2.o"
H1="$(shasum -a 256 "$TMP/stage1.o" | awk '{print $1}')"
H1B="$(shasum -a 256 "$TMP/stage1b.o" | awk '{print $1}')"
H2="$(shasum -a 256 "$TMP/stage2.o" | awk '{print $1}')"
echo "SHA-256(stage1.o  via al_seed)   = $H1"
echo "SHA-256(stage1b.o via al_stage1) = $H1B"
echo "SHA-256(stage2.o  via Stage-2)   = $H2"
if [ "$H1" != "$H2" ] || [ "$H1B" != "$H2" ]; then
    echo "FAIL: Stage-1 != Stage-2 fixed point mismatch!" >&2
    "$TMP/al_seed" emit-llvm --auto "$CLI_ENTRY" -o "$TMP/s0.ll" || true
    "$OUT" emit-llvm --auto "$CLI_ENTRY" -o "$TMP/s2.ll" || true
    diff -u "$TMP/s0.ll" "$TMP/s2.ll" | head -n 60 || true
    exit 1
fi
echo "PASS: Bootstrapped pure-al compiler -> $OUT (ZERO Swift, bit-identical SHA-256 $H2)"
