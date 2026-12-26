#!/usr/bin/env bash
# Zero-Swift Self-Hosting Bootstrap for `al` (BSOTA-8 Optimized, 100% Fixed-Point Parity).
#
# Builds the production `al` Stage-2 compiler binary from the pinned, auditable C11
# seed (`seed/al_seed.c.gz`) using ONLY a standard C11 compiler (`cc`) and `libLLVM`:
#
#   seed/al_seed.c.gz (SHA-256 verified, -std=c11 -Wpedantic -Werror)
#     --[cc -O0]--> al_seed (Stage 0)
#     --[al_seed build -O0]--> al_stage1 (fast throwaway Stage 1, ~600 ms)
#     --[bounded-parallel isolated dirs, zero --cache]:
#         al_seed   build-obj -O3 --> stage1.o
#         al_stage1 build-obj -O3 --> stage1b.o
#     --[direct link from verified stage1b.o]--> build/al (Stage 2, -O3!)
#     --[build/al build-obj -O3]--> stage2.o
#     Verify: SHA-256(stage1.o) == SHA-256(stage1b.o) == SHA-256(stage2.o)
#
# Usage: bash seed/bootstrap.sh [output_path]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/build/al}"
mkdir -p "$(dirname "$OUT")"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-bootstrap-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

sha256_file() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    sha256sum "$1" | awk '{print $1}'
  fi
}

detect_ncpu() {
  if command -v nproc >/dev/null 2>&1; then
    nproc
  elif command -v sysctl >/dev/null 2>&1; then
    sysctl -n hw.ncpu 2>/dev/null || echo 4
  else
    echo 4
  fi
}

detect_mem_gib() {
  if command -v sysctl >/dev/null 2>&1 && sysctl -n hw.memsize >/dev/null 2>&1; then
    echo $(( $(sysctl -n hw.memsize) / 1073741824 ))
  elif [ -r /proc/meminfo ]; then
    awk '/MemTotal:/ { printf "%d\n", $2 / 1048576 }' /proc/meminfo
  else
    echo 8
  fi
}

link_stage_obj() {
  local obj="$1"
  local dst="$2"
  local cc_bin="${CC:-cc}"
  if [ "$(uname -s)" = "Darwin" ]; then
    "$cc_bin" -Wl,-dead_strip -Wl,-export_dynamic "$obj" -lm -o "$dst"
  else
    "$cc_bin" -rdynamic -Wl,--gc-sections "$obj" -lm -lpthread -ldl -o "$dst"
  fi
}

echo "=== [1/4] Decompressing & verifying reproducible C11 seed (ZERO Swift!) ==="
gzip -dc "$ROOT/seed/al_seed.c.gz" > "$TMP/al_seed.c"
GOT_SHA="$(sha256_file "$TMP/al_seed.c")"
EXP_SHA="$(awk '{print $1}' "$ROOT/seed/al_seed.sha256")"
if [ "$GOT_SHA" != "$EXP_SHA" ]; then
  echo "FAIL: seed/al_seed.c SHA-256 mismatch!" >&2
  echo "  expected: $EXP_SHA" >&2
  echo "  got:      $GOT_SHA" >&2
  exit 1
fi
echo "  seed/al_seed.c SHA-256 verified: $GOT_SHA"

echo "=== [2/4] Compiling Stage-0 seed with ${CC:-cc} (-std=c11 -Wpedantic -O0) ==="
SEED_OPT="${AL_SEED_OPT:--O0}"
"${CC:-cc}" -std=c11 -Wpedantic "$SEED_OPT" -Wall -Wextra -Werror -fstack-protector-strong \
  -Wno-unused-function -Wno-unused-parameter -Wno-unused-variable -Wno-sign-compare -Wno-type-limits \
  "$TMP/al_seed.c" -lm -o "$TMP/al_seed"

echo "=== [3/4] Stage 0 -> fast Stage 1 (-O0) -> isolated Stage 1 & 1b (-O3 .o) -> Stage 2 ($OUT) ==="
cd "$ROOT"
mkdir -p "$TMP/s1" "$TMP/s1b" "$TMP/s2"
"$TMP/al_seed" build -O0 --auto compiler/driver/al_cli.al -o "$TMP/al_stage1"

NCPU="$(detect_ncpu)"
MEM_GIB="$(detect_mem_gib)"
if [ "$NCPU" -ge 4 ] && [ "$MEM_GIB" -ge 4 ]; then
  JOBS_PAIR=$(( NCPU / 2 ))
  [ "$JOBS_PAIR" -gt 4 ] && JOBS_PAIR=4
  [ "$JOBS_PAIR" -lt 2 ] && JOBS_PAIR=2
  AL_JOBS="$JOBS_PAIR" "$TMP/al_seed" build-obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/s1/stage1.o" &
  PID_S1=$!
  AL_JOBS="$JOBS_PAIR" "$TMP/al_stage1" build-obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/s1b/stage1b.o" &
  PID_S1B=$!
  wait "$PID_S1"
  wait "$PID_S1B"
else
  "$TMP/al_seed" build-obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/s1/stage1.o"
  "$TMP/al_stage1" build-obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/s1b/stage1b.o"
fi

if [ "${AL_BOOTSTRAP_LTO:-0}" = "1" ]; then
  "$TMP/al_stage1" build -O3 --single-thread --auto compiler/driver/al_cli.al -o "$OUT"
else
  link_stage_obj "$TMP/s1b/stage1b.o" "$OUT"
fi

echo "=== [4/4] Verifying 3-way native fixed point (stage1.o == stage1b.o == stage2.o) ==="
"$OUT" build-obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/s2/stage2.o"
H1="$(sha256_file "$TMP/s1/stage1.o")"
H1B="$(sha256_file "$TMP/s1b/stage1b.o")"
H2="$(sha256_file "$TMP/s2/stage2.o")"
echo "  SHA-256(stage1.o)  [C11 Stage-0]  = $H1"
echo "  SHA-256(stage1b.o) [-O0 Stage-1]  = $H1B"
echo "  SHA-256(stage2.o)  [-O3 Stage-2]  = $H2"
if [ "$H1" != "$H1B" ] || [ "$H1B" != "$H2" ]; then
  echo "FAIL: Stage-0 -> Stage-1 -> Stage-2 fixed point diverged!" >&2
  "$TMP/al_seed" emit-llvm --auto compiler/driver/al_cli.al -o "$TMP/s0.ll" || true
  "$OUT" emit-llvm --auto compiler/driver/al_cli.al -o "$TMP/s2.ll" || true
  diff -u "$TMP/s0.ll" "$TMP/s2.ll" | head -n 60 || true
  exit 1
fi

if [ -n "${AL_BOOTSTRAP_HASH_OUT:-}" ]; then
  printf '%s\n' "$H2" > "$AL_BOOTSTRAP_HASH_OUT"
fi

echo "PASS: $OUT bootstrapped from zero Swift with bit-identical Stage-0/1/2 fixed point!"
