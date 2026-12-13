#!/usr/bin/env bash
# Zero-Swift Single-Entrypoint Direct-LLVM Self-Hosting Fixed-Point + Wheeler DDC Verifier (SH10 + SH13):
#   NO hardcoded file list! Pure-al ImportScanner + Kahn topo-sort (`SelfHostGraph.kahn_topo_sort`)
#   automatically discovers all transitive `use` dependencies from `bootstrap/driver/al1_driver.al`.
#
#   PRIMARY (Direct Strongly-Typed LLVM IR, ZERO Swift, ZERO C11):
#     Stage 0->1: al0 (Swift) -> al1
#     Stage 1->2: al1 emit-llvm --auto bootstrap/driver/al1_driver.al -> al2.ll -> clang -O3 -> al2
#     Stage 2->3: al2 emit-llvm --auto bootstrap/driver/al1_driver.al -> al3.ll -> clang -O3 -> al3
#     Assert:     sha256(al2.ll) == sha256(al3.ll)
#   WHEELER DDC CROSS-CHECK (Direct LLVM vs C11):
#     al1 emit-c --auto -> al2_c.c -> clang -O3 -std=c11 -Wall -Wextra -Werror -> al2_c
#     al2_c emit-c --auto -> al3_from_c.c   AND   al3 (LLVM!) emit-c --auto -> al4_from_llvm.c
#     Assert:     sha256(al3_from_c.c) == sha256(al4_from_llvm.c)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

AL0="${AL0:-$ROOT/.build/debug/al}"
LLI="${LLI:-/opt/homebrew/opt/llvm/bin/lli}"
ENTRY="bootstrap/driver/al1_driver.al"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-selfhost-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== [Stage 0 -> 1] al0 (Swift) compiles $ENTRY -> al1 ==="
"$AL0" build "$ENTRY" --target llvm -o "$TMP/al1_gen.ll" >/dev/null
clang -O3 -Wno-override-module -DAL1_STAGE0_LLVM "$TMP/al1_gen.ll" bootstrap/driver/al1_shim.c -o "$TMP/al1"

echo "=== [SH10 Pure-al Import Discovery + Kahn Topo-Sort] al1 resolve $ENTRY ==="
MOD_CNT="$("$TMP/al1" resolve "$ENTRY" | wc -l | tr -d ' ')"
echo "Discovered $MOD_CNT transitive modules in topological order."

echo "=== [PRIMARY Stage 1 -> 2 | ZERO SWIFT, ZERO C11, SINGLE ENTRYPOINT!] al1 emit-llvm --auto -> al2.ll -> al2 ==="
"$TMP/al1" emit-llvm --auto -o "$TMP/al2.ll" "$ENTRY"
clang -O3 -Wno-override-module -DAL1_STAGE0_LLVM "$TMP/al2.ll" bootstrap/driver/al1_shim.c -o "$TMP/al2"

echo "=== [PRIMARY Stage 2 -> 3 | ZERO SWIFT, ZERO C11, SINGLE ENTRYPOINT!] al2 emit-llvm --auto -> al3.ll -> al3 ==="
"$TMP/al2" emit-llvm --auto -o "$TMP/al3.ll" "$ENTRY"
clang -O3 -Wno-override-module -DAL1_STAGE0_LLVM "$TMP/al3.ll" bootstrap/driver/al1_shim.c -o "$TMP/al3"

echo "=== [Direct-LLVM Fixed Point] Comparing SHA-256(al2.ll) == SHA-256(al3.ll) ==="
H2_LL="$(shasum -a 256 "$TMP/al2.ll" | awk '{print $1}')"
H3_LL="$(shasum -a 256 "$TMP/al3.ll" | awk '{print $1}')"
shasum -a 256 "$TMP/al2.ll" "$TMP/al3.ll"
if [[ "$H2_LL" != "$H3_LL" ]]; then
  echo "FAIL: al2.ll and al3.ll differ!" >&2
  diff -u "$TMP/al2.ll" "$TMP/al3.ll" | head -n 40
  exit 1
fi
echo "PASS: single-entrypoint zero-Swift, zero-C11 direct-LLVM fixed-point verified!"

echo ""
echo "=== [Wheeler DDC Cross-Check] Direct-LLVM al3 vs C11-built al2_c (-std=c11 -Wall -Wextra -Werror) ==="
"$TMP/al1"   emit-c --auto -o "$TMP/al2_c.c"         "$ENTRY"
clang -O3 -std=c11 -Wall -Wextra -Werror "$TMP/al2_c.c" bootstrap/driver/al1_shim.c -o "$TMP/al2_c"
"$TMP/al2_c" emit-c --auto -o "$TMP/al3_from_c.c"    "$ENTRY"
"$TMP/al3"   emit-c --auto -o "$TMP/al4_from_llvm.c" "$ENTRY"
H_C="$(shasum -a 256 "$TMP/al3_from_c.c" | awk '{print $1}')"
H_LLVM="$(shasum -a 256 "$TMP/al4_from_llvm.c" | awk '{print $1}')"
shasum -a 256 "$TMP/al3_from_c.c" "$TMP/al4_from_llvm.c"
if [[ "$H_C" != "$H_LLVM" ]]; then
  echo "FAIL: Wheeler DDC mismatch between C11-built al2_c and direct-LLVM-built al3!" >&2
  diff -u "$TMP/al3_from_c.c" "$TMP/al4_from_llvm.c" | head -n 40
  exit 1
fi
echo "PASS: Wheeler Diverse Double-Compiling (DDC) parity verified (direct-LLVM al3 == C11 al2_c)!"

if [[ -x "$LLI" ]]; then
  echo ""
  echo "=== [SH18 Pure-al Self-Hosted Semantic Check & RUP-Certified Verify] al3 check & al3 verify ==="
  "$TMP/al3" check  --auto "$ENTRY"
  "$TMP/al3" verify --auto "$ENTRY"

  echo ""
  echo "=== [SH16/17/19 100% Zero-Text Binary IR -> Direct LLVMBuild* ORC LLJIT] al3 jit-bin ==="
  for f in stdlib/crypto/sha256.al stdlib/crypto/chacha20.al bootstrap/verify/sat_rup.al bootstrap/tests/sh17_structs_enums_throws.al bootstrap/tests/sh19_slices_forin_decomp.al; do
    "$TMP/al3" jit-bin "$f"
  done

  echo ""
  echo "=== [SH20/21 100% Zero-Swift, Zero-C11, Zero-Text, Zero-Clang Native Executables] al3 build (LLVMBuild* + raw ld_prime) ==="
  "$TMP/al3" build -O3 -o "$TMP/sh19_exe" bootstrap/tests/sh19_slices_forin_decomp.al
  "$TMP/sh19_exe"
  "$TMP/al3" build -O3 -o "$TMP/sha256_exe" stdlib/crypto/sha256.al
  "$TMP/sha256_exe"
  "$TMP/al3" build -O3 -o "$TMP/sh21_cli" bootstrap/tests/sh21_pure_al_native_cli.al
  "$TMP/sh21_cli"

  echo ""
  echo "=== [SH22–SH26 100% Pure-al Multi-Core + 128-Bit Cached Zero-Text Compiler (ZERO Swift, ZERO C, ZERO .ll text, ZERO clang!)] ==="
  "$TMP/al3" build --auto -O3 -o "$TMP/al_pure_1" bootstrap/driver/al_pure_cli.al
  PURE_CNT=$("$TMP/al_pure_1" resolve bootstrap/driver/al_pure_cli.al | wc -l | tr -d ' ')
  echo "al_pure_1 resolved $PURE_CNT transitive pure-al compiler modules (zero C shim!)"
  "$TMP/al_pure_1" lint --auto bootstrap/driver/al_pure_cli.al
  "$TMP/al_pure_1" check --auto bootstrap/driver/al_pure_cli.al
  "$TMP/al_pure_1" verify --auto bootstrap/driver/al_pure_cli.al
  "$TMP/al_pure_1" build --auto -O0 -o "$TMP/al_pure_o0" bootstrap/driver/al_pure_cli.al
  "$TMP/al_pure_1" build --auto -O3 --cache "$TMP/obj_cache" -o "$TMP/al_pure_2" bootstrap/driver/al_pure_cli.al
  "$TMP/al_pure_2" build --auto -O3 --cache "$TMP/obj_cache" -o "$TMP/al_pure_3" bootstrap/driver/al_pure_cli.al
  "$TMP/al_pure_2" build-obj --auto -O3 -o "$TMP/al_pure_2.o" bootstrap/driver/al_pure_cli.al
  "$TMP/al_pure_3" build-obj --auto -O3 -o "$TMP/al_pure_3.o" bootstrap/driver/al_pure_cli.al
  H_O2=$(shasum -a 256 "$TMP/al_pure_2.o" | awk '{print $1}')
  H_O3=$(shasum -a 256 "$TMP/al_pure_3.o" | awk '{print $1}')
  echo "SHA-256(al_pure_2.o) = $H_O2"
  echo "SHA-256(al_pure_3.o) = $H_O3"
  if [ "$H_O2" != "$H_O3" ]; then
    echo "FAIL: SH26 pure-al zero-text native ARM64 .o fixed point diverged!" >&2
    exit 1
  fi
  for tf in \
    stdlib/crypto/sha256.al \
    stdlib/crypto/chacha20.al \
    stdlib/io/posix.al \
    stdlib/net/posix.al \
    stdlib/time/clock.al \
    stdlib/testing/assert.al \
    stdlib/gpu/kernels.al \
    stdlib/http/h2.al \
    stdlib/http/quic.al \
    stdlib/http/headers.al \
    stdlib/http/server/deadline_wheel.al \
    bootstrap/verify/sat_rup.al \
    bootstrap/tests/sh17_structs_enums_throws.al \
    bootstrap/tests/sh19_slices_forin_decomp.al; do
    "$TMP/al_pure_3" test "$tf"
  done
  "$TMP/al_pure_3" run bootstrap/tests/sh21_pure_al_native_cli.al
  "$TMP/al_pure_3" build -O3 -o "$TMP/sh21_from_pure" bootstrap/tests/sh21_pure_al_native_cli.al
  "$TMP/sh21_from_pure"
  "$TMP/al_pure_3" bench --auto bootstrap/driver/al_pure_cli.al
  echo "PASS: SH26 100% zero-Swift, zero-C, zero-.ll-text, zero-clang multi-core + 128-bit cached compiler, strict lowerCamelCase linter, ORC JIT run/test & native ARM64 .o fixed point verified ($H_O2)!"

  echo ""
  echo "=== [SH16 100% Zero-Text Binary IR -> Direct LLVMBuild* Native .o] al3 build-obj-bin --auto -O3 -> al4_bin.o ==="
  "$TMP/al3" build-obj-bin --auto -O3 -o "$TMP/al4_bin.o" "$ENTRY"
  clang -O3 -DAL1_STAGE0_LLVM "$TMP/al4_bin.o" bootstrap/driver/al1_shim.c -o "$TMP/al4_zerotext"
  "$TMP/al4_zerotext" emit-llvm --auto -o "$TMP/al4_check.ll" "$ENTRY" >/dev/null
  H4_LL="$(shasum -a 256 "$TMP/al4_check.ll" | awk '{print $1}')"
  if [[ "$H4_LL" != "$H3_LL" ]]; then
    echo "FAIL: zero-text LLVMBuild* binary build al4_zerotext diverged from fixed point!" >&2
    exit 1
  fi
  echo "PASS: 100% zero-text binary LLVMBuild* (-O3) fixed point verified ($H4_LL)!"
fi

echo ""
echo "=== [Benchmark] Zero-Swift Direct-LLVM al3 Single-Entrypoint Throughput (200 passes x $MOD_CNT modules) ==="
"$TMP/al3" bench-bin  --auto 200 "$ENTRY"
"$TMP/al3" bench-llvm --auto 200 "$ENTRY"
"$TMP/al3" bench      --auto 200 "$ENTRY"
