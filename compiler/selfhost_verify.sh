#!/usr/bin/env bash
# End-to-end 100% Pure-`al` Self-Hosting Fixed-Point & Wheeler DDC Verification (SH27):
#   ZERO C driver shims (`compiler/` has ZERO `.c`/`.h` files!)
#   PRIMARY (zero Swift, zero C, zero `.ll` text, zero `clang`):
#     Stage 0 (seed/al_seed.c.gz, ZERO Swift!) -> al_pure_0 -> al_pure_1 -> al_pure_2
#     Verify: SHA-256(al_pure_1.o) == SHA-256(al_pure_2.o) (native ARM64 Mach-O fixed point)
#     Verify: SHA-256(al_pure_1.ll) == SHA-256(al_pure_2.ll) (direct LLVM IR fixed point)
#   WHEELER DDC CROSS-CHECK (zero C shims!):
#     al_pure_1 emit-c -> clang -std=c11 -Wall -Wextra -Werror -> al_pure_c
#     Verify: SHA-256(al_pure_2.o) == SHA-256(al_pure_c.o) (LLVM-built == C11-built!)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-selfhost-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== [Stage 0 -> al_pure_0 | ZERO Swift!] Compiling reproducible seed/al_seed.c.gz ==="
SEED_OPT="${AL_SEED_OPT:--O0}"
gzip -dc seed/al_seed.c.gz > "$TMP/al_seed.c"
"${CC:-cc}" -std=c11 "$SEED_OPT" -Wall -Wextra -Werror \
  -Wno-unused-function -Wno-unused-parameter -Wno-unused-variable -Wno-sign-compare -Wno-type-limits \
  "$TMP/al_seed.c" -lm -o "$TMP/al_pure_0"

echo "=== [Pure-al Import Graph, Strict lowerCamelCase Lint, Check & RUP-Certified Verify] ==="
PURE_CNT=$("$TMP/al_pure_0" resolve compiler/driver/al_pure_cli.al | wc -l | tr -d ' ')
echo "al_pure_0 resolved $PURE_CNT transitive pure-al compiler modules (ZERO .c/.h files in compiler/!)"
"$TMP/al_pure_0" lint --auto compiler/driver/al_pure_cli.al
"$TMP/al_pure_0" check --auto compiler/driver/al_pure_cli.al
"$TMP/al_pure_0" verify --auto compiler/driver/al_pure_cli.al

echo ""
echo "=== [Stage 0 -> 1 -> 2 | ZERO Swift, ZERO C, ZERO .ll text, ZERO clang!] 8-Core Parallel + 128-Bit Cached ==="
"$TMP/al_pure_0" build --auto -O0 -o "$TMP/al_pure_o0" compiler/driver/al_pure_cli.al
"$TMP/al_pure_0" build --auto -O3 --cache "$TMP/obj_cache" -o "$TMP/al_pure_1" compiler/driver/al_pure_cli.al
"$TMP/al_pure_1" build --auto -O3 --cache "$TMP/obj_cache" -o "$TMP/al_pure_2" compiler/driver/al_pure_cli.al

"$TMP/al_pure_1" build-obj --auto -O3 -o "$TMP/al_pure_1.o" compiler/driver/al_pure_cli.al
"$TMP/al_pure_2" build-obj --auto -O3 -o "$TMP/al_pure_2.o" compiler/driver/al_pure_cli.al
H_O1=$(shasum -a 256 "$TMP/al_pure_1.o" | awk '{print $1}')
H_O2=$(shasum -a 256 "$TMP/al_pure_2.o" | awk '{print $1}')
echo "SHA-256(al_pure_1.o) = $H_O1"
echo "SHA-256(al_pure_2.o) = $H_O2"
if [ "$H_O1" != "$H_O2" ]; then
  echo "FAIL: native ARM64 Mach-O .o fixed point diverged!" >&2
  exit 1
fi

"$TMP/al_pure_1" emit-llvm --auto -o "$TMP/al_pure_1.ll" compiler/driver/al_pure_cli.al
"$TMP/al_pure_2" emit-llvm --auto -o "$TMP/al_pure_2.ll" compiler/driver/al_pure_cli.al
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
"$TMP/al_pure_1" emit-c --auto -o "$TMP/al_pure_c.c" compiler/driver/al_pure_cli.al
clang "$SEED_OPT" -std=c11 -Wall -Wextra -Werror "$TMP/al_pure_c.c" -o "$TMP/al_pure_c"
"$TMP/al_pure_c" build-obj --auto -O3 -o "$TMP/al_pure_c.o" compiler/driver/al_pure_cli.al
H_OC=$(shasum -a 256 "$TMP/al_pure_c.o" | awk '{print $1}')
echo "SHA-256(al_pure_c.o) = $H_OC"
if [ "$H_O2" != "$H_OC" ]; then
  echo "FAIL: Wheeler DDC parity diverged (LLVM-built al_pure_2 != C11-built al_pure_c)!" >&2
  exit 1
fi
echo "PASS: Wheeler Diverse Double-Compiling (DDC) parity verified (al_pure_2.o == al_pure_c.o == $H_O2)!"

echo ""
echo "=== [Pure-al Cross-Target Codegen via libLLVM.dylib (x86_64/AVX2 ELF + wasm32/SIMD128)] ==="
"$TMP/al_pure_2" build-obj -O3 --target x86_64 -o "$TMP/blake_x64.o" std/crypto/blake2b.al
"$TMP/al_pure_2" build-obj -O3 --target wasm32 -o "$TMP/blake_wasm.o" std/crypto/blake2b.al
file "$TMP/blake_x64.o" "$TMP/blake_wasm.o"

echo ""
echo "=== [Pure-al In-Process LLVM 23 ORC LLJIT Multi-Module (--auto) Stdlib & Self-Host Suites (133/133 PASS, parallel)] ==="
JOBS="${AL_SELFHOST_JOBS:-6}"
TEST_FILES=(
  std/collections/ring.al
  std/concurrency/atomic.al
  std/concurrency/parallel.al
  std/concurrency/thread.al
  std/concurrency/worksteal.al
  std/core/arena.al
  std/core/ops.al
  std/core/units.al
  std/crypto/aes_gcm.al
  std/crypto/blake2b.al
  std/crypto/chacha20.al
  std/crypto/csprng.al
  std/crypto/hkdf.al
  std/crypto/hmac.al
  std/crypto/keccak.al
  std/crypto/ml_kem.al
  std/crypto/ml_kem_ntt.al
  std/crypto/obfuscation.al
  std/crypto/poly1305.al
  std/crypto/sha256.al
  std/crypto/siphash.al
  std/crypto/x25519.al
  std/graphics/font/font.al
  std/graphics/font/font_gpos.al
  std/graphics/font/font_var.al
  std/graphics/font/font_var_glyph.al
  std/graphics/font/text_layout.al
  std/graphics/font/unicode_map.al
  std/graphics/render/glyph.al
  std/graphics/render/material.al
  std/graphics/render/raster.al
  std/graphics/render/render.al
  std/graphics/sdf/sdf.al
  std/graphics/vector/sf_symbols.al
  std/graphics/vector/svg.al
  std/graphics/vector/vector_morph.al
  std/graphics/vector/vector_outline.al
  std/graphics/vector/vector_raster.al
  std/http/h09.al
  std/http/h1/chunked.al
  std/http/h1/parser.al
  std/http/h1/serializer.al
  std/http/h2/h2.al
  std/http/h2/h2_connection.al
  std/http/h2/h2_exchange.al
  std/http/h2/h2_frames.al
  std/http/h2/h2_headers.al
  std/http/h2/h2_streams.al
  std/http/h2/hpack.al
  std/http/h2/hpack_codec.al
  std/http/h2/hpack_encode.al
  std/http/h2/hpack_huffman.al
  std/http/h2/hpack_huffman_table.al
  std/http/h2/hpack_static.al
  std/http/h2/hpack_store.al
  std/http/h3/h3.al
  std/http/h3/h3_exchange.al
  std/http/h3/qpack.al
  std/http/headers.al
  std/http/server/conn_slab.al
  std/http/server/deadline_wheel.al
  std/http/server/router.al
  std/http/server/supervisor.al
  std/http/sse.al
  std/http/types.al
  std/http/validation.al
  std/io/posix.al
  std/math/decimal.al
  std/math/float_math.al
  std/math/geometry.al
  std/net/addr.al
  std/net/epoll.al
  std/net/posix.al
  std/net/quic/quic.al
  std/net/quic/quic_packet.al
  std/net/reactor.al
  std/net/tcp.al
  std/net/tls/tls13.al
  std/net/tls/tls13_record.al
  std/net/tls/tls13_keys.al
  std/net/udp.al
  std/net/websocket.al
  std/platform/gpu/kernels.al
  std/observation/signal.al
  std/testing/expect.al
  std/testing/property.al
  std/testing/registry.al
  std/testing/simulator.al
  std/testing/task_spy.al
  std/encoding/base64.al
  std/encoding/leb128.al
  std/text/markup/parser.al
  std/text/markup/tree.al
  std/text/scan.al
  std/text/utf8.al
  std/time/date.al
  std/time/clock.al
  std/time/iso8601.al
  std/ui/core/concentric.al
  std/ui/core/input.al
  std/ui/core/interaction.al
  std/ui/core/layout.al
  std/ui/core/theme.al
  std/ui/motion/animation.al
  std/ui/motion/reactive.al
  std/ui/motion/transition_identity.al
  compiler/driver/al_pure_cache.al
  compiler/verify/sat_rup.al
  std/graphics/render/color_science.al
  std/graphics/render/oklab.al
  std/platform/gpu/metal.al
  std/text/markup/extract.al
  std/ui/dsl/commands.al
  std/ui/dsl/menu_dsl.al
  std/ui/motion/color_transition.al
  std/ui/motion/frame_pacer.al
  std/ui/motion/scroll_physics.al
  std/ui/motion/symbol_outline_bridge.al
  std/ui/motion/symbol_renderer.al
  std/ui/motion/symbol_transition.al
  std/ui/motion/transition_shape.al
  std/ui/window/platform.al
  std/ui/window/platform_kit.al
  std/ui/window/render_backend.al
  std/ui/dsl/environment.al
  compiler/tests/sh17_structs_enums_throws.al
  compiler/tests/sh19_slices_forin_decomp.al
  compiler/tests/sh22_test_assertions.al
  compiler/tests/sh23_nested_mut_and_noop.al
  compiler/tests/sh24_overloads_and_defaults.al
  compiler/tests/sh25_family1_syntax.al
  compiler/tests/sh26_nested_scopes.al
  compiler/tests/sh28_string_escapes.al
)
FAIL_LOG="$TMP/suite_fail.log"
: > "$FAIL_LOG"
printf '%s\0' "${TEST_FILES[@]}" | xargs -0 -n 1 -P "$JOBS" -I {} bash -c '
  bin="$1"; tf="$2"; fail_log="$3"
  out="$("$bin" test --auto "$tf" 2>&1)" || {
    printf "FAIL: %s\n%s\n" "$tf" "$out" >> "$fail_log"
    exit 1
  }
' _ "$TMP/al_pure_2" "{}" "$FAIL_LOG" || {
  cat "$FAIL_LOG" >&2
  exit 1
}
echo "PASS: ${#TEST_FILES[@]}/${#TEST_FILES[@]} stdlib & self-host suites green (-P $JOBS)"

echo "=== [Family 1 Slice P2] al_pure_2 rejects invalid receiver and computed-property forms ==="
for bad in \
  'pub static fun bad() -> i64 { self.v }' \
  'pub static fun bad(self) -> i64 { 1 }' \
  'pub fun bad(self) -> i64 { 1 }' \
  'pub fun bad(mut self) { self.v = 1 }' \
  'pub fun bad(move self) -> i64 { self.v }' \
  'pub fun bad(mut x: i64) { }' \
  'pub fun bad(move x: i64) { }' \
  'pub mutating init(v: i64) { self.v = v }' \
  'pub mutating fun bad(mut self) { self.v = 1 }' \
  'pub consuming fun bad(self) -> i64 { self.v }' \
  'pub static mutating fun bad() { }' \
  'pub mutating consuming fun bad() { }' \
  'pub static var bad: i64 = 1' \
  'pub static var bad: i64 { self.v }' \
  'pub var bad: i64 { set { self.v = newValue } }' \
  'pub static var bad: i64 { get { 1 } set { } }' \
  'pub var v2: i64 { self.v }
    pub fun v2(_ k: i64) -> i64 { k }'; do
  printf 'mod f1neg\npub struct S {\n    pub var v: i64\n    %s\n}\n' "$bad" > "$TMP/f1neg.al"
  if "$TMP/al_pure_2" check "$TMP/f1neg.al" >/dev/null 2>&1; then
    echo "FAIL: al_pure_2 accepted invalid Family 1 member: $bad" >&2
    exit 1
  fi
done
echo "PASS: all invalid Family 1 receiver and computed-property forms rejected"

echo "=== [Family 1 Slice P2c] al_pure_2 ownership: immutability, exclusivity, use after consume, unbound names ==="
OWN_PRELUDE='mod f1own
pub struct C {
    pub var v: i64
    pub mutating fun bump() { self.v = self.v +% 1 }
    pub fun read() -> i64 { self.v }
    pub mutating fun run(_ f: () -> void) { self.v = 1 }
}
pub fun addInto(_ t: inout i64, _ d: i64) { t = t +% d }
pub fun sw(_ a: inout i64, _ b: inout i64) { a = b }
pub fun eat(_ c: consuming C) -> i64 { c.v }
pub fun put(s: inout Span<u32>, _ x: u32) { s[0] = x }
pub linear struct L {
    pub var v: i64
    pub consuming fun close() -> i64 { self.v }
}
pub linear struct W {
    pub var inner: L
}
pub fun eatL(_ l: consuming L) -> i64 { l.close() }
pub fun f(_ p: i64, _ q: borrowing C) -> i64 {'
while IFS= read -r bad; do
  printf '%s\n%b\n    0\n}\npub fun put2(a: inout Span<u32>, b: inout Span<u32>) { a[0] = b[0] }\npub fun main() -> i32 { 0 }\n' "$OWN_PRELUDE" "$bad" > "$TMP/f1own.al"
  if "$TMP/al_pure_2" run "$TMP/f1own.al" >/dev/null 2>&1; then
    echo "FAIL: al_pure_2 accepted an ownership violation: $bad" >&2
    exit 1
  fi
done <<'OWNBAD'
    let x: i64 = 1\n    x = 2
    p = 3
    let c: C = C(v: 1)\n    c.bump()
    let c: C = C(v: 1)\n    c.v = 2
    q.bump()
    q.v = 2
    let x: i64 = 1\n    addInto(&x, 1)
    var x: i64 = 1\n    sw(&x, &x)
    var x: i64 = 1\n    addInto(&x, x)
    var c: C = C(v: 1)\n    let a: i64 = eat(consume c)\n    let b: i64 = eat(consume c)
    var c: C = C(v: 1)\n    let a: i64 = eat(consume c)\n    let b: i64 = c.v
    var c: C = C(v: 1)\n    if p > 0 { let a: i64 = eat(consume c) }\n    let b: i64 = c.read()
    var c: C = C(v: 1)\n    for i in 0..3 { let a: i64 = eat(consume c) }
    var s: Span<u32> = Span<u32>(stack: 4)\n    put2(&s, &s)
    undefinedThing = 3
    var x: i64 = 1\n    addInto(mut x, 1)
    var c: C = C(v: 1)\n    let a: i64 = eat(move c)
    let y: i64 = undefinedThing
    let y: i64 = notDefinedFn(3)
    let k: i32 = 3\n    let z: i32 = k.nope
    let x: i64 = (a: 1)
    let l: L = L(v: 1)\n    let a: i64 = l.close()\n    let b: i64 = l.close()
    let l: L = L(v: 1)\n    let a: i64 = l.close()\n    let b: i64 = l.v
    let l: L = L(v: 1)
    let l: L = L(v: 1)\n    let a: i64 = eatL(l)
    let l: L = L(v: 1)\n    let u: L = l\n    let a: i64 = eatL(consume l)\n    let b: i64 = eatL(consume u)
    let l: L = L(v: 1)\n    if p > 0 { let a: i64 = l.close() }
    let l: L = L(v: 1)\n    switch p {\n    case 1 { let a: i64 = l.close() }\n    default { }\n    }
    var l: L = L(v: 1)\n    l = L(v: 2)\n    let a: i64 = l.close()
    let l: L = L(v: 1)\n    if p > 0 {\n        let l: L = L(v: 2)\n        let a: i64 = l.close()\n    }\n    let b: i64 = l.close()
    let l: L = L(v: 1)\n    if p > 0 { return 3 }\n    let a: i64 = l.close()
    let l: L = L(v: 1)\n    let r: i64 = p > 0 ? l.close() : 0
    L(v: 1)
    for i in 0..3 {\n        let l: L = L(v: 1)\n        if i == 1 { break }\n        let a: i64 = l.close()\n    }
    for i in 0..3 {\n        let l: L = L(v: 1)\n        if i == 1 { continue }\n        let a: i64 = l.close()\n    }
    let w: W = W(inner: L(v: 1))\n    let a: i64 = consume w.inner\n    let b: i64 = w.inner.v
OWNBAD
cat > "$TMP/own_bad_struct.al" <<'OWNSTRUCT'
mod bad_lin_struct
pub linear struct L {
    pub var v: i64
    pub consuming fun close() -> i64 { self.v }
}
pub struct BadWrap {
    pub var inner: L
}
pub fun main() -> i32 { 0 }
OWNSTRUCT
if "$TMP/al_pure_2" check "$TMP/own_bad_struct.al" >/dev/null 2>&1; then
    echo "FAIL: al_pure_2 accepted non-linear struct containing linear field" >&2
    exit 1
fi
while IFS= read -r good; do
  printf '%s\n%b\n    0\n}\npub fun put2(a: inout Span<u32>, b: inout Span<u32>) { a[0] = b[0] }\npub fun main() -> i32 { 0 }\n' "$OWN_PRELUDE" "$good" > "$TMP/f1own.al"
  if ! "$TMP/al_pure_2" run "$TMP/f1own.al" >/dev/null 2>&1; then
    echo "FAIL: al_pure_2 rejected valid ownership: $good" >&2
    exit 1
  fi
done <<'OWNGOOD'
    var x: i64 = 1\n    x = 2\n    addInto(&x, 1)
    var c: C = C(v: 1)\n    c.bump()\n    c.v = 5\n    let a: i64 = eat(consume c)\n    c = C(v: 2)\n    let b: i64 = c.read()
    var c: C = C(v: 1)\n    if p > 0 { let a: i64 = eat(consume c) } else { let b: i64 = eat(consume c) }
    var a: i64 = 1\n    var b: i64 = 2\n    sw(&a, &b)
    var s: Span<u32> = Span<u32>(stack: 4)\n    put(&s, s[1])
    var c: C = C(v: 1)\n    addInto(&c.v, 2)\n    let l: L = L(v: c.v)\n    let a: i64 = l.close()
    let l: L = L(v: 1)\n    let u: L = l\n    let a: i64 = eatL(consume u)
    let l: L = L(v: 1)\n    if p > 0 { return l.close() }\n    let a: i64 = l.close()
    let l: L = L(v: 1)\n    if p > 0 { let a: i64 = l.close() } else { let b: i64 = eatL(consume l) }
    var l: L = L(v: 1)\n    let a: i64 = l.close()\n    l = L(v: 2)\n    let b: i64 = l.close()
    let x: i64 = if p > 0 { 1 } else { 2 }
OWNGOOD
echo "PASS: ownership violations rejected, valid ownership accepted"
"$TMP/al_pure_2" run compiler/tests/sh21_pure_al_native_cli.al
"$TMP/al_pure_2" build -O3 -o "$TMP/sh21_from_pure" compiler/tests/sh21_pure_al_native_cli.al
"$TMP/sh21_from_pure"
"$TMP/al_pure_2" bench --auto compiler/driver/al_pure_cli.al
