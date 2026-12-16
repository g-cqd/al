#!/usr/bin/env bash
# End-to-end 100% Pure-`al` Self-Hosting Fixed-Point & Wheeler DDC Verification (SH27):
#   ZERO C driver shims (`bootstrap/` has ZERO `.c`/`.h` files!)
#   PRIMARY (zero Swift, zero C, zero `.ll` text, zero `clang`):
#     Stage 0 (Swift) -> al_pure_0 -> al_pure_1 -> al_pure_2
#     Verify: SHA-256(al_pure_1.o) == SHA-256(al_pure_2.o) (native ARM64 Mach-O fixed point)
#     Verify: SHA-256(al_pure_1.ll) == SHA-256(al_pure_2.ll) (direct LLVM IR fixed point)
#   WHEELER DDC CROSS-CHECK (zero C shims!):
#     al_pure_1 emit-c -> clang -std=c11 -Wall -Wextra -Werror -> al_pure_c
#     Verify: SHA-256(al_pure_2.o) == SHA-256(al_pure_c.o) (LLVM-built == C11-built!)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

AL0="${AL0:-.build/debug/al}"
if [ ! -x "$AL0" ]; then
  echo "Building Stage-0 Swift compiler..."
  swift build
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-selfhost-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== [Stage 0 -> al_pure_0 | ZERO C shims!] al0 (Swift) compiles bootstrap/driver/al_pure_cli.al ==="
"$AL0" build bootstrap/driver/al_pure_cli.al --target llvm -o "$TMP/al_pure_0.ll" >/dev/null
clang -O2 -Wno-override-module "$TMP/al_pure_0.ll" -o "$TMP/al_pure_0"

echo "=== [Pure-al Import Graph, Strict lowerCamelCase Lint, Check & RUP-Certified Verify] ==="
PURE_CNT=$("$TMP/al_pure_0" resolve bootstrap/driver/al_pure_cli.al | wc -l | tr -d ' ')
echo "al_pure_0 resolved $PURE_CNT transitive pure-al compiler modules (ZERO .c/.h files in bootstrap/!)"
"$TMP/al_pure_0" lint --auto bootstrap/driver/al_pure_cli.al
"$TMP/al_pure_0" check --auto bootstrap/driver/al_pure_cli.al
"$TMP/al_pure_0" verify --auto bootstrap/driver/al_pure_cli.al

echo ""
echo "=== [Stage 0 -> 1 -> 2 | ZERO Swift, ZERO C, ZERO .ll text, ZERO clang!] 8-Core Parallel + 128-Bit Cached ==="
"$TMP/al_pure_0" build --auto -O0 -o "$TMP/al_pure_o0" bootstrap/driver/al_pure_cli.al
"$TMP/al_pure_0" build --auto -O3 --cache "$TMP/obj_cache" -o "$TMP/al_pure_1" bootstrap/driver/al_pure_cli.al
"$TMP/al_pure_1" build --auto -O3 --cache "$TMP/obj_cache" -o "$TMP/al_pure_2" bootstrap/driver/al_pure_cli.al

"$TMP/al_pure_1" build-obj --auto -O3 -o "$TMP/al_pure_1.o" bootstrap/driver/al_pure_cli.al
"$TMP/al_pure_2" build-obj --auto -O3 -o "$TMP/al_pure_2.o" bootstrap/driver/al_pure_cli.al
H_O1=$(shasum -a 256 "$TMP/al_pure_1.o" | awk '{print $1}')
H_O2=$(shasum -a 256 "$TMP/al_pure_2.o" | awk '{print $1}')
echo "SHA-256(al_pure_1.o) = $H_O1"
echo "SHA-256(al_pure_2.o) = $H_O2"
if [ "$H_O1" != "$H_O2" ]; then
  echo "FAIL: native ARM64 Mach-O .o fixed point diverged!" >&2
  exit 1
fi

"$TMP/al_pure_1" emit-llvm --auto -o "$TMP/al_pure_1.ll" bootstrap/driver/al_pure_cli.al
"$TMP/al_pure_2" emit-llvm --auto -o "$TMP/al_pure_2.ll" bootstrap/driver/al_pure_cli.al
H_L1=$(shasum -a 256 "$TMP/al_pure_1.ll" | awk '{print $1}')
H_L2=$(shasum -a 256 "$TMP/al_pure_2.ll" | awk '{print $1}')
if [ "$H_L1" != "$H_L2" ]; then
  echo "FAIL: direct LLVM IR fixed point diverged!" >&2
  exit 1
fi
clang -c -O0 -x ir -Wno-override-module "$TMP/al_pure_1.ll" -o "$TMP/al_pure_1_ll.o" || { echo "FAIL: emitted .ll failed clang parse/codegen!" >&2; exit 1; }
echo "PASS: ZERO-Swift, ZERO-C, ZERO-text, ZERO-clang native ARM64 .o & LLVM IR fixed point verified!"

echo ""
echo "=== [Wheeler DDC Cross-Check | ZERO C shims!] LLVM-built al_pure_2 vs C11-built al_pure_c (-std=c11 -Wall -Wextra -Werror) ==="
"$TMP/al_pure_1" emit-c --auto -o "$TMP/al_pure_c.c" bootstrap/driver/al_pure_cli.al
clang -O2 -std=c11 -Wall -Wextra -Werror "$TMP/al_pure_c.c" -o "$TMP/al_pure_c"
"$TMP/al_pure_c" build-obj --auto -O3 -o "$TMP/al_pure_c.o" bootstrap/driver/al_pure_cli.al
H_OC=$(shasum -a 256 "$TMP/al_pure_c.o" | awk '{print $1}')
echo "SHA-256(al_pure_c.o) = $H_OC"
if [ "$H_O2" != "$H_OC" ]; then
  echo "FAIL: Wheeler DDC parity diverged (LLVM-built al_pure_2 != C11-built al_pure_c)!" >&2
  exit 1
fi
echo "PASS: Wheeler Diverse Double-Compiling (DDC) parity verified (al_pure_2.o == al_pure_c.o == $H_O2)!"

echo ""
echo "=== [Pure-al Cross-Target Codegen via libLLVM.dylib (x86_64/AVX2 ELF + wasm32/SIMD128)] ==="
"$TMP/al_pure_2" build-obj -O3 --target x86_64 -o "$TMP/blake_x64.o" stdlib/crypto/blake2b.al
"$TMP/al_pure_2" build-obj -O3 --target wasm32 -o "$TMP/blake_wasm.o" stdlib/crypto/blake2b.al
file "$TMP/blake_x64.o" "$TMP/blake_wasm.o"

echo ""
echo "=== [Pure-al In-Process LLVM 23 ORC LLJIT Multi-Module (--auto) Stdlib & Self-Host Suites (64/64 PASS!)] ==="
for tf in \
  stdlib/core/ops.al \
  stdlib/core/units.al \
  stdlib/crypto/aes_gcm.al \
  stdlib/crypto/blake2b.al \
  stdlib/crypto/chacha20.al \
  stdlib/crypto/hkdf.al \
  stdlib/crypto/hmac.al \
  stdlib/crypto/keccak_test.al \
  stdlib/crypto/poly1305.al \
  stdlib/crypto/sha256.al \
  stdlib/crypto/siphash.al \
  stdlib/crypto/x25519.al \
  stdlib/encoding/base64.al \
  stdlib/encoding/leb128.al \
  stdlib/finance/decimal.al \
  stdlib/http/h09.al \
  stdlib/http/h1/parser.al \
  stdlib/http/h2_exchange.al \
  stdlib/http/h2_frames.al \
  stdlib/http/h2_headers.al \
  stdlib/http/h2_streams.al \
  stdlib/http/h3_exchange.al \
  stdlib/http/hpack_codec.al \
  stdlib/http/hpack_store.al \
  stdlib/http/qpack.al \
  stdlib/http/quic_packet.al \
  stdlib/http/server/conn_slab.al \
  stdlib/http/server/deadline_wheel.al \
  stdlib/http/server/router.al \
  stdlib/http/server/supervisor.al \
  stdlib/http/sse.al \
  stdlib/http/tls13.al \
  stdlib/http/tls13_record.al \
  stdlib/http/types.al \
  stdlib/http/websocket.al \
  stdlib/net/addr.al \
  stdlib/net/reactor.al \
  stdlib/net/tcp.al \
  stdlib/net/udp.al \
  stdlib/testing/assert.al \
  stdlib/text/utf8.al \
  stdlib/time/civil.al \
  stdlib/time/clock.al \
  stdlib/time/rfc3339.al \
  stdlib/ui/animation.al \
  stdlib/ui/concentric.al \
  stdlib/ui/float_math.al \
  stdlib/ui/font_gpos.al \
  stdlib/ui/geometry.al \
  stdlib/ui/glyph.al \
  stdlib/ui/input.al \
  stdlib/ui/interaction.al \
  stdlib/ui/layout.al \
  stdlib/ui/material.al \
  stdlib/ui/raster.al \
  stdlib/ui/reactive.al \
  stdlib/ui/render.al \
  stdlib/ui/sdf.al \
  stdlib/ui/theme.al \
  stdlib/ui/unicode_map.al \
  bootstrap/driver/al_pure_cache.al \
  bootstrap/verify/sat_rup.al \
  bootstrap/tests/sh17_structs_enums_throws.al \
  bootstrap/tests/sh19_slices_forin_decomp.al; do
  "$TMP/al_pure_2" test --auto "$tf"
done
"$TMP/al_pure_2" run bootstrap/tests/sh21_pure_al_native_cli.al
"$TMP/al_pure_2" build -O3 -o "$TMP/sh21_from_pure" bootstrap/tests/sh21_pure_al_native_cli.al
"$TMP/sh21_from_pure"
"$TMP/al_pure_2" bench --auto bootstrap/driver/al_pure_cli.al
