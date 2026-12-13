#!/usr/bin/env bash
# Zero-Swift Self-Hosting Fixed-Point + Wheeler Diverse Double-Compiling (DDC) Verifier:
#   PRIMARY (Direct Strongly-Typed LLVM IR, ZERO Swift, ZERO C11):
#     Stage 0->1: al0 (Swift) -> al1
#     Stage 1->2: al1 emit-llvm -> al2.ll -> clang -O3 -> al2
#     Stage 2->3: al2 emit-llvm -> al3.ll -> clang -O3 -> al3
#     Assert:     sha256(al2.ll) == sha256(al3.ll)
#   WHEELER DDC CROSS-CHECK (Direct LLVM vs C11):
#     al1 emit-c -> al2_c.c -> clang -O3 -std=c11 -Wall -Wextra -Werror -> al2_c
#     al2_c emit-c -> al3_from_c.c   AND   al3 (LLVM!) emit-c -> al4_from_llvm.c
#     Assert:     sha256(al3_from_c.c) == sha256(al4_from_llvm.c)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

AL0="${AL0:-$ROOT/.build/debug/al}"
LLI="${LLI:-/opt/homebrew/opt/llvm/bin/lli}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-selfhost-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

STAGE2_FILES=(
  bootstrap/lexer/token.al
  bootstrap/lexer/scanners.al
  bootstrap/lexer/lexer.al
  bootstrap/parser/cursor.al
  bootstrap/ast/arena.al
  bootstrap/ast/parse_expr.al
  bootstrap/ast/parse_stmt.al
  bootstrap/ast/parse_mod.al
  bootstrap/sema/symbols.al
  bootstrap/emit/c11_buf.al
  bootstrap/emit/c11_rt.al
  bootstrap/emit/c11_expr.al
  bootstrap/emit/c11_stmt.al
  bootstrap/emit/c11_ast.al
  bootstrap/emit/llvm_ir_ty.al
  bootstrap/emit/llvm_builder.al
  bootstrap/emit/llvm_render.al
  bootstrap/emit/llvm_lower_expr.al
  bootstrap/emit/llvm_ast.al
  bootstrap/driver/al1_driver.al
)

echo "=== [Stage 0 -> 1] al0 (Swift) compiles 20 pure-al Stage-2 modules -> al1 ==="
"$AL0" build bootstrap/driver/al1_driver.al --target llvm -o "$TMP/al1_gen.ll" >/dev/null
clang -O3 -Wno-override-module -DAL1_STAGE0_LLVM "$TMP/al1_gen.ll" bootstrap/driver/al1_shim.c -o "$TMP/al1"

echo "=== [PRIMARY Stage 1 -> 2 | ZERO SWIFT, ZERO C11!] al1 emit-llvm -> al2.ll -> al2 ==="
"$TMP/al1" emit-llvm -o "$TMP/al2.ll" "${STAGE2_FILES[@]}"
clang -O3 -Wno-override-module -DAL1_STAGE0_LLVM "$TMP/al2.ll" bootstrap/driver/al1_shim.c -o "$TMP/al2"

echo "=== [PRIMARY Stage 2 -> 3 | ZERO SWIFT, ZERO C11!] al2 emit-llvm -> al3.ll -> al3 ==="
"$TMP/al2" emit-llvm -o "$TMP/al3.ll" "${STAGE2_FILES[@]}"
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
echo "PASS: bit-identical zero-Swift, zero-C11 direct-LLVM fixed-point verified!"

echo ""
echo "=== [Wheeler DDC Cross-Check] Direct-LLVM al3 vs C11-built al2_c (-std=c11 -Wall -Wextra -Werror) ==="
"$TMP/al1" emit-c -o "$TMP/al2_c.c" "${STAGE2_FILES[@]}"
clang -O3 -std=c11 -Wall -Wextra -Werror "$TMP/al2_c.c" bootstrap/driver/al1_shim.c -o "$TMP/al2_c"
"$TMP/al2_c" emit-c -o "$TMP/al3_from_c.c" "${STAGE2_FILES[@]}"
"$TMP/al3"   emit-c -o "$TMP/al4_from_llvm.c" "${STAGE2_FILES[@]}"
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
  echo "=== [LLVM 23 ORC JIT Execution] Direct-LLVM al3 compiling & testing real stdlib + SAT/RUP ==="
  for f in stdlib/crypto/sha256.al stdlib/crypto/chacha20.al bootstrap/verify/sat_rup.al; do
    "$TMP/al3" test-llvm -o "$TMP/t.ll" "$f" >/dev/null
    "$LLI" --jit-kind=orc "$TMP/t.ll"
  done
fi

echo ""
echo "=== [Benchmark] Zero-Swift Direct-LLVM al3 Throughput (200 passes x 20 modules, single-threaded) ==="
"$TMP/al3" bench-llvm 200 "${STAGE2_FILES[@]}"
"$TMP/al3" bench      200 "${STAGE2_FILES[@]}"
