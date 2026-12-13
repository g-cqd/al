#!/usr/bin/env bash
# Zero-Swift Fixed-Point Self-Hosting Gate (al0 -> al1 -> al2 == al3) + Iterative Benchmark
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

AL0="${AL0:-$ROOT/.build/debug/al}"
if [ ! -x "$AL0" ]; then
  AL0="${HOME}/.local/bin/al"
fi

STAGE1_FILES=(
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

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-selfhost-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== [Stage 0 -> 1] al0 (Swift) compiles 13 pure-al Stage-1 modules -> al1 ==="
"$AL0" build bootstrap/driver/al1_driver.al --target llvm -o "$TMP/al1_gen.ll" >/dev/null
clang -O3 -Wno-override-module -DAL1_STAGE0_LLVM "$TMP/al1_gen.ll" bootstrap/driver/al1_shim.c -o "$TMP/al1"

echo "=== [Stage 1 -> 2] al1 (ZERO Swift!) compiles all 13 Stage-1 modules -> al2.c -> al2 ==="
"$TMP/al1" emit-c -o "$TMP/al2.c" "${STAGE1_FILES[@]}"
clang -O3 -std=c11 -Wall -Wextra -Werror "$TMP/al2.c" bootstrap/driver/al1_shim.c -o "$TMP/al2"

echo "=== [Stage 2 -> 3] al2 (ZERO Swift!) compiles all 13 Stage-1 modules -> al3.c -> al3 ==="
"$TMP/al2" emit-c -o "$TMP/al3.c" "${STAGE1_FILES[@]}"
clang -O3 -std=c11 -Wall -Wextra -Werror "$TMP/al3.c" bootstrap/driver/al1_shim.c -o "$TMP/al3"

echo "=== [Fixed Point] Comparing SHA-256(al2.c) == SHA-256(al3.c) ==="
shasum -a 256 "$TMP/al2.c" "$TMP/al3.c"
cmp "$TMP/al2.c" "$TMP/al3.c"
echo "PASS: bit-identical zero-Swift fixed-point self-hosting verified!"

echo ""
echo "=== [Benchmark] Pure-al Stage-1/2/3 throughput (400 passes, single-threaded) ==="
"$TMP/al2" bench 400 "${STAGE1_FILES[@]}"
"$TMP/al3" bench 400 "${STAGE1_FILES[@]}"
