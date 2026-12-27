#!/usr/bin/env bash
# Stage-0 C11 Seed ASan + UBSan + -Wpedantic Gate (BSOTA-8 SH-P0-1 / SH-C5).
#
# Verifies seed/al_seed.c.gz SHA-256, compiles al_seed.c with strict ISO C11
# `-Wpedantic -Wall -Wextra -Werror -fsanitize=address,undefined -fno-sanitize-recover=all`,
# and exercises lint, check, verify, and emit-c across all transitive compiler modules
# asserting ZERO ASan errors, ZERO UBSan findings, and ZERO -Wpedantic warnings.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-stage0-san-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== [Stage-0 ASan+UBSan] Verify & decompress seed/al_seed.c.gz ==="
gzip -dc seed/al_seed.c.gz > "$TMP/al_seed.c"
if command -v shasum >/dev/null 2>&1; then
  GOT_SHA="$(shasum -a 256 "$TMP/al_seed.c" | awk '{print $1}')"
else
  GOT_SHA="$(sha256sum "$TMP/al_seed.c" | awk '{print $1}')"
fi
EXP_SHA="$(awk '{print $1}' seed/al_seed.sha256)"
if [ "$GOT_SHA" != "$EXP_SHA" ]; then
  echo "FAIL: seed/al_seed.c SHA-256 mismatch (got=$GOT_SHA expected=$EXP_SHA)" >&2
  exit 1
fi

CC_BIN="${AL_SAN_CC:-clang}"
if ! command -v "$CC_BIN" >/dev/null 2>&1; then
  CC_BIN="${CC:-cc}"
fi

echo "=== [Stage-0 ASan+UBSan] Compiling al_seed.c with $CC_BIN -std=c11 -Wpedantic -O0 -fsanitize=address,undefined ==="
"$CC_BIN" -std=c11 -Wpedantic -Wall -Wextra -Werror \
  -Wno-unused-function -Wno-unused-parameter -Wno-unused-variable -Wno-sign-compare -Wno-type-limits \
  -O0 -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer \
  "$TMP/al_seed.c" -lm -o "$TMP/al_seed_san"

export ASAN_OPTIONS="detect_leaks=0:abort_on_error=1"
export UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1"

echo "=== [Stage-0 ASan+UBSan] Running lint / check / verify / emit-c across full compiler ==="
"$TMP/al_seed_san" lint --auto compiler/driver/al_cli.al
"$TMP/al_seed_san" check --auto compiler/driver/al_cli.al
"$TMP/al_seed_san" verify --auto compiler/driver/al_cli.al
"$TMP/al_seed_san" build --emit=c --auto compiler/driver/al_cli.al -o "$TMP/out.c"

if [ ! -s "$TMP/out.c" ]; then
  echo "FAIL: Stage-0 ASan+UBSan emit-c produced empty output" >&2
  exit 1
fi

echo "PASS: Stage-0 C11 seed ASan+UBSan+-Wpedantic clean (0 findings across lint/check/verify/emit-c!)"
