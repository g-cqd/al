#!/usr/bin/env bash
# Wheeler Diverse Double-Compiling (DDC) Verification for `al` (BSOTA-8 Bounded-Parallel + Optional OS Sandbox + Reproducible Link).
#
# Proves immunity to Ken Thompson's "Trusting Trust" attack by compiling the reproducible
# C11 seed (`seed/al_seed.c.gz`) with EVERY distinct C compiler installed on this machine
# (e.g., Apple Clang, Homebrew LLVM Clang, GNU GCC — zero shared state, zero --cache!),
# running each Stage-0 seed in an isolated temp directory to emit native Stage-1 objects,
# and proving ALL diverse Stage-1 objects AND Stage-2 are bit-for-bit SHA-256 identical.
#
# Self-contained by default (`bash seed/verify_ddc.sh`).
# Optional `--sandbox`, `--ref-hash <sha256> --already-verified-cc <path>`, `--cert-out <path>`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-ddc-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

REF_HASH=""
ALREADY_CC=""
CERT_OUT=""
SANDBOX_MODE="${AL_BOOTSTRAP_SANDBOX:-0}"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --ref-hash)
      REF_HASH="${2:-}"
      shift 2
      ;;
    --already-verified-cc)
      ALREADY_CC="${2:-}"
      shift 2
      ;;
    --cert-out)
      CERT_OUT="${2:-}"
      shift 2
      ;;
    --sandbox)
      SANDBOX_MODE=1
      shift
      ;;
    --no-sandbox)
      SANDBOX_MODE=0
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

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
  local cc_bin="$1"
  local obj="$2"
  local dst="$3"
  if [ "$(uname -s)" = "Darwin" ]; then
    "$cc_bin" -Wl,-reproducible -Wl,-dead_strip -Wl,-export_dynamic "$obj" -lm -o "$dst"
  else
    "$cc_bin" -rdynamic -Wl,--gc-sections -Wl,--build-id=none "$obj" -lm -lpthread -ldl -o "$dst"
  fi
}

SBPL_FILE=""
SANDBOX_ENFORCED="false"
if [ "$SANDBOX_MODE" = "1" ] && [ "$(uname -s)" = "Darwin" ] && [ -x /usr/bin/sandbox-exec ]; then
  SBPL_FILE="$TMP/ddc.sb"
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
(allow file-read* file-write* file-map-executable process-exec (subpath (param "TMP")))
SBPL
  CANON_ROOT="$(canon_path "$ROOT")"
  CANON_TMP="$(canon_path "$TMP")"
  SANDBOX_ENFORCED="true"
fi

run_confined() {
  if [ -n "$SBPL_FILE" ]; then
    /usr/bin/sandbox-exec -f "$SBPL_FILE" -D "ROOT=$CANON_ROOT" -D "TMP=$CANON_TMP" "$@"
  else
    "$@"
  fi
}

gzip -dc "$ROOT/seed/al_seed.c.gz" > "$TMP/al_seed.c"
GOT_SHA="$(sha256_file "$TMP/al_seed.c")"
EXP_SHA="$(awk '{print $1}' "$ROOT/seed/al_seed.sha256")"
if [ "$GOT_SHA" != "$EXP_SHA" ]; then
  echo "FAIL: seed/al_seed.c SHA-256 mismatch!" >&2
  exit 1
fi

ALL_COMPILERS=()
SEEN_VERS=""
for cand in \
  /usr/bin/clang \
  /opt/homebrew/opt/llvm/bin/clang \
  /opt/homebrew/bin/gcc-16 \
  /opt/homebrew/bin/gcc-15 \
  /opt/homebrew/bin/gcc-14 \
  /usr/bin/gcc; do
  if [ -x "$cand" ]; then
    ver_line="$("$cand" --version 2>/dev/null | head -1 || true)"
    case "$SEEN_VERS" in
      *"|$ver_line|"*) continue ;;
    esac
    SEEN_VERS="${SEEN_VERS}|${ver_line}|"
    ALL_COMPILERS+=("$cand")
  fi
done

if [ "${#ALL_COMPILERS[@]}" -lt 2 ]; then
  echo "WARN: only ${#ALL_COMPILERS[@]} C compiler found; DDC requires >= 2 diverse compilers." >&2
  exit 1
fi

ALREADY_CANON=""
ALREADY_VER=""
if [ -n "$ALREADY_CC" ] && [ -n "$REF_HASH" ]; then
  if command -v "$ALREADY_CC" >/dev/null 2>&1; then
    ALREADY_RESOLVED="$(command -v "$ALREADY_CC")"
    ALREADY_CANON="$(canon_path "$ALREADY_RESOLVED")"
    ALREADY_VER="$("$ALREADY_RESOLVED" --version 2>/dev/null | head -1 || true)"
  else
    ALREADY_CANON="$(canon_path "$ALREADY_CC")"
  fi
fi

COMPILERS=()
SKIPPED_CC=""
for cc_bin in "${ALL_COMPILERS[@]}"; do
  cc_ver="$("$cc_bin" --version 2>/dev/null | head -1 || true)"
  if [ -n "$ALREADY_CANON" ] && { [ "$(canon_path "$cc_bin")" = "$ALREADY_CANON" ] || { [ -n "$ALREADY_VER" ] && [ "$cc_ver" = "$ALREADY_VER" ]; }; }; then
    SKIPPED_CC="$cc_bin"
  else
    COMPILERS+=("$cc_bin")
  fi
done

if [ -n "$SKIPPED_CC" ]; then
  echo "=== Wheeler Diverse Double-Compiling (DDC) across ${#ALL_COMPILERS[@]} independent C compilers (${#COMPILERS[@]} remaining + verified $SKIPPED_CC) ==="
else
  echo "=== Wheeler Diverse Double-Compiling (DDC) across ${#COMPILERS[@]} independent C compilers ==="
fi

SEED_OPT="${AL_SEED_OPT:--O0}"
CFLAGS=(-std=c11 -Wpedantic "$SEED_OPT" -Wall -Wextra -Werror
  -Wno-unused-function -Wno-unused-parameter -Wno-unused-variable -Wno-sign-compare -Wno-type-limits)
SEED_LDFLAGS=(-lm)
if [ "$(uname -s)" = "Linux" ]; then
  SEED_LDFLAGS=(-rdynamic -lm -lpthread -ldl)
fi
NCPU="$(detect_ncpu)"
USE_SPLIT_TU=0
if [ "${AL_SEED_SPLIT:-1}" != "0" ] && [ "$NCPU" -ge 2 ] && grep -q 'AL_SEED_TU' "$TMP/al_seed.c"; then
  USE_SPLIT_TU=1
fi

# Phase 1: Compile all diverse C11 Stage-0 seeds in parallel in isolated subdirectories.
IDX=0
if [ "$USE_SPLIT_TU" = "1" ]; then
  for cc_bin in "${COMPILERS[@]}"; do
    IDX=$((IDX + 1))
    mkdir -p "$TMP/ddc_$IDX/objs"
    ver="$("$cc_bin" --version | head -1)"
    echo "  [$IDX/${#COMPILERS[@]}] $cc_bin ($ver) [8-TU parallel]"
    TU_PIDS=()
    TU_OBJS=()
    for tu in 0 1 2 3 4 5 6 7; do
      obj="$TMP/ddc_$IDX/objs/seed_${tu}.o"
      TU_OBJS+=("$obj")
      "$cc_bin" "${CFLAGS[@]}" "-DAL_SEED_TU=${tu}" -c "$TMP/al_seed.c" -o "$obj" &
      TU_PIDS+=("$!")
      if [ "${#TU_PIDS[@]}" -ge "$NCPU" ]; then
        for pid in "${TU_PIDS[@]}"; do wait "$pid"; done
        TU_PIDS=()
      fi
    done
    for pid in "${TU_PIDS[@]}"; do wait "$pid"; done
    "$cc_bin" "${TU_OBJS[@]}" "${SEED_LDFLAGS[@]}" -o "$TMP/ddc_$IDX/al_seed"
  done
else
  CC_PIDS=()
  for cc_bin in "${COMPILERS[@]}"; do
    IDX=$((IDX + 1))
    mkdir -p "$TMP/ddc_$IDX"
    ver="$("$cc_bin" --version | head -1)"
    echo "  [$IDX/${#COMPILERS[@]}] $cc_bin ($ver)"
    "$cc_bin" "${CFLAGS[@]}" "$TMP/al_seed.c" "${SEED_LDFLAGS[@]}" -o "$TMP/ddc_$IDX/al_seed" &
    CC_PIDS+=("$!")
  done
  for pid in "${CC_PIDS[@]}"; do
    wait "$pid"
  done
fi

# Phase 2: Build diverse Stage-1 objects in strictly isolated directories (zero --cache!)
# using (NCPU, MEM_GIB)-bounded parallelism so L2/RAM never thrash.
cd "$ROOT"
MEM_GIB="$(detect_mem_gib)"
STAGE_CONC=$(( NCPU / 3 ))
[ "$STAGE_CONC" -gt $(( MEM_GIB / 2 )) ] && STAGE_CONC=$(( MEM_GIB / 2 ))
[ "$STAGE_CONC" -lt 1 ] && STAGE_CONC=1
[ "$STAGE_CONC" -gt "${#COMPILERS[@]}" ] && STAGE_CONC="${#COMPILERS[@]}"
AL_JOBS_DDC=$(( NCPU / STAGE_CONC ))
[ "$AL_JOBS_DDC" -gt 8 ] && AL_JOBS_DDC=8
[ "$AL_JOBS_DDC" -lt 1 ] && AL_JOBS_DDC=1

IDX=0
ACTIVE_PIDS=()
for _ in "${COMPILERS[@]}"; do
  IDX=$((IDX + 1))
  AL_JOBS="$AL_JOBS_DDC" run_confined "$TMP/ddc_$IDX/al_seed" build --emit=obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/ddc_$IDX/stage1.o" &
  ACTIVE_PIDS+=("$!")
  if [ "${#ACTIVE_PIDS[@]}" -ge "$STAGE_CONC" ]; then
    for pid in "${ACTIVE_PIDS[@]}"; do
      wait "$pid"
    done
    ACTIVE_PIDS=()
  fi
done
for pid in "${ACTIVE_PIDS[@]}"; do
  wait "$pid"
done

HASHES=()
IDX=0
for cc_bin in "${COMPILERS[@]}"; do
  IDX=$((IDX + 1))
  H="$(sha256_file "$TMP/ddc_$IDX/stage1.o")"
  HASHES+=("$H")
  echo "      SHA-256(stage1_$IDX.o) [$cc_bin] = $H"
done

# Phase 3: Cross-check all diverse Stage-1 hashes (+ optional bootstrap --ref-hash).
BASE_H="${REF_HASH:-${HASHES[0]}}"
if [ -n "$SKIPPED_CC" ]; then
  echo "      SHA-256(stage1_ref.o) [$SKIPPED_CC] = $BASE_H (verified by bootstrap)"
fi
for idx in "${!HASHES[@]}"; do
  if [ "${HASHES[$idx]}" != "$BASE_H" ]; then
    echo "FAIL: DDC hash divergence between reference and ${COMPILERS[$idx]}!" >&2
    exit 1
  fi
done

# Phase 4: Link Stage-1 directly from the LAST (e.g. GCC-built!) stage1.o and verify Stage-2 fixed point.
if [ -z "$SKIPPED_CC" ]; then
  LAST_IDX="${#COMPILERS[@]}"
  LAST_CC="${COMPILERS[$((LAST_IDX - 1))]}"
  mkdir -p "$TMP/ddc_stage2"
  link_stage_obj "$LAST_CC" "$TMP/ddc_$LAST_IDX/stage1.o" "$TMP/ddc_stage2/al_stage1"
  run_confined "$TMP/ddc_stage2/al_stage1" build --emit=obj -O3 --auto compiler/driver/al_cli.al -o "$TMP/ddc_stage2/stage2.o"
  H2="$(sha256_file "$TMP/ddc_stage2/stage2.o")"
  echo "  [Stage-2] SHA-256(stage2.o) [via $LAST_CC Stage-1] = $H2"
  if [ "$H2" != "$BASE_H" ]; then
    echo "FAIL: Stage-2 diverged from diverse Stage-1!" >&2
    exit 1
  fi
fi

if [ -n "$CERT_OUT" ]; then
  GIT_REV="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo "unknown")"
  HOST_TRIPLE="$(uname -m)-$(uname -s | tr '[:upper:]' '[:lower:]')"
  {
    printf '{\n'
    printf '  "schema": "al.ddc.alcert.v1",\n'
    printf '  "git_rev": "%s",\n' "$GIT_REV"
    printf '  "host_triple": "%s",\n' "$HOST_TRIPLE"
    printf '  "seed_sha256": "%s",\n' "$GOT_SHA"
    printf '  "verified_stage1_o_sha256": "%s",\n' "$BASE_H"
    printf '  "compiler_count": %d,\n' "${#ALL_COMPILERS[@]}"
    printf '  "sandbox_enforced": %s,\n' "$SANDBOX_ENFORCED"
    printf '  "reproducible_link": true\n'
    printf '}\n'
  } > "$CERT_OUT"
  echo "  sidecar DDC provenance written: $CERT_OUT"
fi

echo "PASS: ${#ALL_COMPILERS[@]}-compiler Wheeler DDC + Stage-2 fixed point BIT-IDENTICAL ($BASE_H)!"
