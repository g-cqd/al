#!/usr/bin/env bash
# Zero-Swift Self-Hosting Bootstrap for `al` (BSOTA-8 P1: Reproducible Link + Optional OS Sandbox + `.bootstrap.alcert`).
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
#     --[deterministic link (-no_uuid / --build-id=none) from stage1b.o]--> build/al (Stage 2, -O3!)
#     --[build/al build-obj -O3]--> stage2.o
#     Verify: SHA-256(stage1.o) == SHA-256(stage1b.o) == SHA-256(stage2.o)
#     Emit:   sidecar `${OUT}.bootstrap.alcert` JSON provenance attestation (never embedded in binary!)
#
# Usage: bash seed/bootstrap.sh [--sandbox] [output_path]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SANDBOX_MODE="${AL_BOOTSTRAP_SANDBOX:-0}"
OUT=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --sandbox)
      SANDBOX_MODE=1
      shift
      ;;
    --no-sandbox)
      SANDBOX_MODE=0
      shift
      ;;
    *)
      OUT="$1"
      shift
      ;;
  esac
done
OUT="${OUT:-$ROOT/build/al}"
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

canon_path() {
  if command -v realpath >/dev/null 2>&1; then
    realpath "$1" 2>/dev/null || echo "$1"
  else
    readlink -f "$1" 2>/dev/null || echo "$1"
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
    "$cc_bin" -Wl,-reproducible -Wl,-dead_strip -Wl,-export_dynamic "$obj" -lm -o "$dst"
  else
    "$cc_bin" -rdynamic -Wl,--gc-sections -Wl,--build-id=none "$obj" -lm -lpthread -ldl -o "$dst"
  fi
}

SBPL_FILE=""
SANDBOX_ENFORCED="false"
if [ "$SANDBOX_MODE" = "1" ] && [ "$(uname -s)" = "Darwin" ] && [ -x /usr/bin/sandbox-exec ]; then
  SBPL_FILE="$TMP/bootstrap.sb"
  cat > "$SBPL_FILE" <<'SBPL'
(version 1)
(deny default)
(import "dyld-support.sb")
(allow sysctl-read process-fork signal file-read-metadata ipc-posix-shm ipc-posix-sem)
(allow file-read* (literal "/dev/null" "/dev/urandom" "/dev/random" "/dev/dtracehelper"))
(allow file-write* (literal "/dev/null" "/dev/dtracehelper"))
(allow file-read* file-map-executable process-exec
  (subpath "/System" "/Library/Apple" "/Library/Developer" "/Applications/Xcode.app" "/opt/homebrew" "/usr/lib" "/usr/bin" "/usr/share"))
(allow file-read* (subpath "/private/var/db/timezone" "/private/var/select" "/private/var/folders"))
(deny mach-lookup (global-name "com.apple.mDNSResponder" "com.apple.SecurityServer" "com.apple.securityd.xpc" "com.apple.pasteboard.1" "com.apple.nsurlsessiond"))
(allow mach-lookup (global-name "com.apple.system.logger" "com.apple.bsd.dirhelper"))
(deny network*)
(allow file-read* file-map-executable (subpath (param "ROOT")))
(allow file-read* file-write* file-map-executable process-exec (subpath (param "TMP") (param "OUTDIR")))
SBPL
  CANON_ROOT="$(canon_path "$ROOT")"
  CANON_TMP="$(canon_path "$TMP")"
  CANON_OUTDIR="$(canon_path "$(dirname "$OUT")")"
  SANDBOX_ENFORCED="true"
fi

run_confined() {
  if [ -n "$SBPL_FILE" ]; then
    /usr/bin/sandbox-exec -f "$SBPL_FILE" -D "ROOT=$CANON_ROOT" -D "TMP=$CANON_TMP" -D "OUTDIR=$CANON_OUTDIR" "$@"
  else
    "$@"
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

compile_seed_c() {
  local cc_bin="$1"
  local src_c="$2"
  local work_dir="$3"
  local out_bin="$4"
  local seed_opt="${AL_SEED_OPT:--O0}"
  local cflags=(-std=c11 -Wpedantic "$seed_opt" -Wall -Wextra -Werror -fstack-protector-strong
    -Wno-unused-function -Wno-unused-parameter -Wno-unused-variable -Wno-sign-compare -Wno-type-limits)
  local ldflags=(-lm)
  if [ "$(uname -s)" = "Linux" ]; then
    ldflags=(-rdynamic -lm -lpthread -ldl)
  fi
  local ncpu
  ncpu="$(detect_ncpu)"
  if [ "${AL_SEED_SPLIT:-1}" != "0" ] && [ "$ncpu" -ge 2 ] && grep -q 'AL_SEED_TU' "$src_c"; then
    mkdir -p "$work_dir"
    local pids=()
    local objs=()
    for tu in 0 1 2 3 4 5 6 7; do
      local obj="$work_dir/seed_${tu}.o"
      objs+=("$obj")
      "$cc_bin" "${cflags[@]}" "-DAL_SEED_TU=${tu}" -c "$src_c" -o "$obj" &
      pids+=("$!")
      if [ "${#pids[@]}" -ge "$ncpu" ]; then
        for pid in "${pids[@]}"; do wait "$pid"; done
        pids=()
      fi
    done
    for pid in "${pids[@]}"; do wait "$pid"; done
    "$cc_bin" "${objs[@]}" "${ldflags[@]}" -o "$out_bin"
  else
    "$cc_bin" "${cflags[@]}" "$src_c" "${ldflags[@]}" -o "$out_bin"
  fi
}

echo "=== [2/4] Compiling Stage-0 seed with ${CC:-cc} (-std=c11 -Wpedantic -O0) ==="
compile_seed_c "${CC:-cc}" "$TMP/al_seed.c" "$TMP/seed_objs" "$TMP/al_seed"

echo "=== [3/4] Stage 0 -> fast Stage 1 (-O0) -> isolated Stage 1 & 1b (-O3 .o) -> Stage 2 ($OUT) ==="
cd "$ROOT"
mkdir -p "$TMP/s1" "$TMP/s1b" "$TMP/s2"
run_confined "$TMP/al_seed" build -O0 --auto compiler/driver/al_cli.al -o "$TMP/al_stage1"

NCPU="$(detect_ncpu)"
MEM_GIB="$(detect_mem_gib)"
if [ "$NCPU" -ge 4 ] && [ "$MEM_GIB" -ge 4 ]; then
  JOBS_PAIR=$(( NCPU / 2 ))
  [ "$JOBS_PAIR" -gt 4 ] && JOBS_PAIR=4
  [ "$JOBS_PAIR" -lt 2 ] && JOBS_PAIR=2
  AL_JOBS="$JOBS_PAIR" run_confined "$TMP/al_seed" build --emit=obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/s1/stage1.o" &
  PID_S1=$!
  AL_JOBS="$JOBS_PAIR" run_confined "$TMP/al_stage1" build --emit=obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/s1b/stage1b.o" &
  PID_S1B=$!
  wait "$PID_S1"
  wait "$PID_S1B"
else
  run_confined "$TMP/al_seed" build --emit=obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/s1/stage1.o"
  run_confined "$TMP/al_stage1" build --emit=obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/s1b/stage1b.o"
fi

if [ "${AL_BOOTSTRAP_LTO:-0}" = "1" ]; then
  run_confined "$TMP/al_stage1" build -O3 --single-thread --auto compiler/driver/al_cli.al -o "$OUT"
else
  link_stage_obj "$TMP/s1b/stage1b.o" "$OUT"
fi

echo "=== [4/4] Verifying 3-way native fixed point (stage1.o == stage1b.o == stage2.o) ==="
run_confined "$OUT" build --emit=obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/s2/stage2.o"
H1="$(sha256_file "$TMP/s1/stage1.o")"
H1B="$(sha256_file "$TMP/s1b/stage1b.o")"
H2="$(sha256_file "$TMP/s2/stage2.o")"
H_BIN="$(sha256_file "$OUT")"
echo "  SHA-256(stage1.o)  [C11 Stage-0]  = $H1"
echo "  SHA-256(stage1b.o) [-O0 Stage-1]  = $H1B"
echo "  SHA-256(stage2.o)  [-O3 Stage-2]  = $H2"
if [ "$H1" != "$H1B" ] || [ "$H1B" != "$H2" ]; then
  echo "FAIL: Stage-0 -> Stage-1 -> Stage-2 fixed point diverged!" >&2
  "$TMP/al_seed" build --emit=llvm --auto compiler/driver/al_cli.al -o "$TMP/s0.ll" || true
  "$OUT" build --emit=llvm --auto compiler/driver/al_cli.al -o "$TMP/s2.ll" || true
  diff -u "$TMP/s0.ll" "$TMP/s2.ll" | head -n 60 || true
  exit 1
fi

PGO_ENABLED="false"
if [ "${AL_BOOTSTRAP_PGO:-0}" = "1" ]; then
  echo "=== [PGO] Deterministic single-threaded PGO (--pgo-gen -> merge -> --pgo-use) + DDC parity (SH-C10) ==="
  LLVM_PROFDATA="${LLVM_PROFDATA:-}"
  if [ -z "$LLVM_PROFDATA" ]; then
    for cand in /opt/homebrew/opt/llvm/bin/llvm-profdata /usr/local/opt/llvm/bin/llvm-profdata /usr/bin/llvm-profdata; do
      if [ -x "$cand" ]; then LLVM_PROFDATA="$cand"; break; fi
    done
  fi
  if [ -z "$LLVM_PROFDATA" ] && command -v llvm-profdata >/dev/null 2>&1; then
    LLVM_PROFDATA="$(command -v llvm-profdata)"
  fi
  if [ -z "$LLVM_PROFDATA" ] && command -v xcrun >/dev/null 2>&1; then
    LLVM_PROFDATA="$(xcrun -f llvm-profdata 2>/dev/null || true)"
  fi
  if [ -z "$LLVM_PROFDATA" ] || [ ! -x "$LLVM_PROFDATA" ]; then
    echo "FAIL: AL_BOOTSTRAP_PGO=1 requires llvm-profdata (set LLVM_PROFDATA)" >&2
    exit 1
  fi
  mkdir -p "$TMP/pgo"
  AL_JOBS=1 run_confined "$TMP/al_stage1" build -O3 --single-thread --pgo-gen="$TMP/pgo/al_pgo.profraw" --auto compiler/driver/al_cli.al -o "$TMP/pgo/al_pgo_gen"
  AL_JOBS=1 run_confined "$TMP/pgo/al_pgo_gen" build --emit=obj -O2 --single-thread --auto compiler/driver/al_cli.al -o "$TMP/pgo/train.o"
  "$LLVM_PROFDATA" merge -o "$TMP/pgo/al_pgo.profdata" "$TMP/pgo/al_pgo.profraw"
  AL_JOBS=1 run_confined "$TMP/al_stage1" build -O3 --single-thread --pgo-use="$TMP/pgo/al_pgo.profdata" --auto compiler/driver/al_cli.al -o "$OUT"
  run_confined "$OUT" build --emit=obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/pgo/stage2_pgo.o"
  H2_PGO="$(sha256_file "$TMP/pgo/stage2_pgo.o")"
  H_BIN="$(sha256_file "$OUT")"
  echo "  SHA-256(stage2_pgo.o) [-O3 PGO]   = $H2_PGO"
  if [ "$H2_PGO" != "$H1" ]; then
    echo "FAIL: PGO Stage-2 diverged from Wheeler DDC Stage-1 fixed point!" >&2
    echo "  expected (stage1.o):     $H1" >&2
    echo "  got      (stage2_pgo.o): $H2_PGO" >&2
    exit 1
  fi
  PGO_ENABLED="true"
  echo "  PGO + Wheeler DDC parity VERIFIED: stage2_pgo.o == stage1.o ($H2_PGO)"
fi

if [ -n "${AL_BOOTSTRAP_HASH_OUT:-}" ]; then
  printf '%s\n' "$H2" > "$AL_BOOTSTRAP_HASH_OUT"
fi

# Emit sidecar bootstrap provenance attestation (`al.bootstrap.alcert.v1`, never embedded in binary!)
CERT_PATH="${AL_BOOTSTRAP_CERT_OUT:-${OUT}.bootstrap.alcert}"
GIT_REV="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo "unknown")"
HOST_TRIPLE="$(uname -m)-$(uname -s | tr '[:upper:]' '[:lower:]')"
cat > "$CERT_PATH" <<EOF
{
  "schema": "al.bootstrap.alcert.v1",
  "git_rev": "$GIT_REV",
  "host_triple": "$HOST_TRIPLE",
  "seed_sha256": "$GOT_SHA",
  "stage0_cc": "${CC:-cc}",
  "stage1_o_sha256": "$H1",
  "stage1b_o_sha256": "$H1B",
  "stage2_o_sha256": "$H2",
  "stage2_bin_sha256": "$H_BIN",
  "sandbox_enforced": $SANDBOX_ENFORCED,
  "pgo_enabled": $PGO_ENABLED,
  "reproducible_link": true
}
EOF
echo "  sidecar provenance written: $CERT_PATH"

echo "PASS: $OUT bootstrapped from zero Swift with bit-identical Stage-0/1/2 fixed point!"
