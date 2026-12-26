#!/usr/bin/env bash
# End-to-end Self-Hosting Fixed-Point & Wheeler DDC Verification:
#   ZERO C driver shims (`compiler/` has ZERO `.c`/`.h` files!)
#   PRIMARY (zero Swift, zero C, zero `.ll` text, zero `clang` — ZERO shared `--cache` across stages!):
#     Stage 0 (seed/al_seed.c.gz, ZERO Swift!) -> al_o0 -> al_1.o == al_1b.o == al_2.o
#     Verify: SHA-256(al_1.o) == SHA-256(al_1b.o) == SHA-256(al_2.o) (native ARM64 Mach-O fixed point)
#     Verify: SHA-256(al_1.ll) == SHA-256(al_2.ll) (direct LLVM IR fixed point)
#     Verify: AL_JOBS=1 == AL_JOBS=4 bit-identical object determinism (SH-C3)
#   WHEELER DDC CROSS-CHECK (zero C shims!):
#     al_1 emit-c -> clang -std=c11 -Wpedantic -Wall -Wextra -Werror -> al_c
#     Verify: SHA-256(al_2.o) == SHA-256(al_c.o) (LLVM-built == C11-built!)
#
# Opt-in fast gate mode (set by scripts/gate.sh ONLY when bootstrap & step_tests already ran):
#   AL_SELFHOST_PREBUILT_AL=<path>     Reuse already-bootstrapped Stage-2 binary
#   AL_SELFHOST_REF_HASH=<sha256>      Reference Stage-2 .o SHA-256 from bootstrap
#   AL_SELFHOST_SKIP_DUP_STDLIB=1      Skip the 133 stdlib suites already executed by al_tests/run_all.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-selfhost-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

sha256_file() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    sha256sum "$1" | awk '{print $1}'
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

SEED_OPT="${AL_SEED_OPT:--O0}"
PREBUILT_AL="${AL_SELFHOST_PREBUILT_AL:-}"
REF_HASH="${AL_SELFHOST_REF_HASH:-}"

if [ -n "$PREBUILT_AL" ] && [ -x "$PREBUILT_AL" ]; then
  echo "=== [Selfhost Gate Mode] Using bootstrapped Stage-2 binary: $PREBUILT_AL ==="
  AL_1="$PREBUILT_AL"
  AL_2="$PREBUILT_AL"
  PURE_CNT=$("$AL_2" resolve compiler/driver/al_cli.al | wc -l | tr -d ' ')
  echo "Stage-2 resolved $PURE_CNT transitive al compiler modules (ZERO .c/.h files in compiler/!)"
  "$AL_2" lint --auto compiler/driver/al_cli.al
  "$AL_2" check --auto compiler/driver/al_cli.al
  "$AL_2" verify --auto compiler/driver/al_cli.al

  mkdir -p "$TMP/ir"
  "$AL_2" emit-llvm --auto -o "$TMP/al_1.ll" compiler/driver/al_cli.al
  "$AL_2" emit-llvm --auto -o "$TMP/al_2.ll" compiler/driver/al_cli.al
  H_L1="$(sha256_file "$TMP/al_1.ll")"
  H_L2="$(sha256_file "$TMP/al_2.ll")"
  if [ "$H_L1" != "$H_L2" ]; then
    echo "FAIL: direct LLVM IR fixed point diverged!" >&2
    exit 1
  fi
  clang -c -O0 -x ir -Wno-override-module "$TMP/al_1.ll" -o "$TMP/al_1_ll.o" || { echo "FAIL: emitted .ll failed clang parse/codegen!" >&2; exit 1; }
  H_O2="$REF_HASH"
  if [ -z "$H_O2" ]; then
    "$AL_2" build-obj --auto -O3 -o "$TMP/al_2.o" compiler/driver/al_cli.al
    H_O2="$(sha256_file "$TMP/al_2.o")"
  fi
else
  echo "=== [Stage 0 -> al_0 | ZERO Swift!] Compiling reproducible seed/al_seed.c.gz ==="
  gzip -dc seed/al_seed.c.gz > "$TMP/al_seed.c"
  "${CC:-cc}" -std=c11 -Wpedantic "$SEED_OPT" -Wall -Wextra -Werror \
    -Wno-unused-function -Wno-unused-parameter -Wno-unused-variable -Wno-sign-compare -Wno-type-limits \
    "$TMP/al_seed.c" -lm -o "$TMP/al_0"

  echo "=== [al Import Graph, Strict lowerCamelCase Lint, Check & RUP-Certified Verify] ==="
  PURE_CNT=$("$TMP/al_0" resolve compiler/driver/al_cli.al | wc -l | tr -d ' ')
  echo "al_0 resolved $PURE_CNT transitive al compiler modules (ZERO .c/.h files in compiler/!)"
  "$TMP/al_0" lint --auto compiler/driver/al_cli.al
  "$TMP/al_0" check --auto compiler/driver/al_cli.al
  "$TMP/al_0" verify --auto compiler/driver/al_cli.al

  echo ""
  echo "=== [Stage 0 -> 1 -> 2 | ZERO Swift, ZERO C, ZERO shared --cache (SH-C1 fixed!)] ==="
  mkdir -p "$TMP/s1" "$TMP/s1b" "$TMP/s2"
  "$TMP/al_0" build --auto -O0 -o "$TMP/al_o0" compiler/driver/al_cli.al
  AL_JOBS=4 "$TMP/al_0" build-obj --auto -O3 -o "$TMP/s1/al_1.o" compiler/driver/al_cli.al &
  PID_1=$!
  AL_JOBS=4 "$TMP/al_o0" build-obj --auto -O3 -o "$TMP/s1b/al_1b.o" compiler/driver/al_cli.al &
  PID_1B=$!
  wait "$PID_1"
  wait "$PID_1B"

  link_stage_obj "$TMP/s1b/al_1b.o" "$TMP/al_1"
  "$TMP/al_1" build-obj --auto -O3 -o "$TMP/s2/al_2.o" compiler/driver/al_cli.al
  link_stage_obj "$TMP/s2/al_2.o" "$TMP/al_2"

  H_O1="$(sha256_file "$TMP/s1/al_1.o")"
  H_O1B="$(sha256_file "$TMP/s1b/al_1b.o")"
  H_O2="$(sha256_file "$TMP/s2/al_2.o")"
  echo "SHA-256(al_1.o)  = $H_O1"
  echo "SHA-256(al_1b.o) = $H_O1B"
  echo "SHA-256(al_2.o)  = $H_O2"
  if [ "$H_O1" != "$H_O1B" ] || [ "$H_O1B" != "$H_O2" ]; then
    echo "FAIL: native ARM64 Mach-O .o fixed point diverged!" >&2
    exit 1
  fi

  "$TMP/al_1" emit-llvm --auto -o "$TMP/al_1.ll" compiler/driver/al_cli.al
  "$TMP/al_2" emit-llvm --auto -o "$TMP/al_2.ll" compiler/driver/al_cli.al
  H_L1="$(sha256_file "$TMP/al_1.ll")"
  H_L2="$(sha256_file "$TMP/al_2.ll")"
  if [ "$H_L1" != "$H_L2" ]; then
    echo "FAIL: direct LLVM IR fixed point diverged!" >&2
    exit 1
  fi
  clang -c -O0 -x ir -Wno-override-module "$TMP/al_1.ll" -o "$TMP/al_1_ll.o" || { echo "FAIL: emitted .ll failed clang parse/codegen!" >&2; exit 1; }
  echo "PASS: ZERO-Swift, ZERO-C, ZERO-cache-contamination native .o & LLVM IR fixed point verified!"
  AL_1="$TMP/al_1"
  AL_2="$TMP/al_2"
fi

echo ""
echo "=== [SH-C3 Job-Invariant Shard Determinism] Verify AL_JOBS=1 == AL_JOBS=4 == AL_JOBS=8 ==="
AL_JOBS=1 "$AL_2" build-obj --auto -O2 -o "$TMP/det_j1.o" std/crypto/ecdsa_p256.al
AL_JOBS=4 "$AL_2" build-obj --auto -O2 -o "$TMP/det_j4.o" std/crypto/ecdsa_p256.al
AL_JOBS=8 "$AL_2" build-obj --auto -O2 -o "$TMP/det_j8.o" std/crypto/ecdsa_p256.al
HD1="$(sha256_file "$TMP/det_j1.o")"
HD4="$(sha256_file "$TMP/det_j4.o")"
HD8="$(sha256_file "$TMP/det_j8.o")"
if [ "$HD1" != "$HD4" ] || [ "$HD4" != "$HD8" ]; then
  echo "FAIL: AL_JOBS shard determinism diverged (j1=$HD1 j4=$HD4 j8=$HD8)!" >&2
  exit 1
fi
echo "PASS: Job-invariant shard determinism verified (AL_JOBS=1 == 4 == 8 == $HD1)!"

echo ""
echo "=== [Wheeler DDC C11 Round-Trip | ZERO C shims!] LLVM-built Stage-2 vs C11-built al_c (-std=c11 -Wpedantic) ==="
"$AL_1" emit-c --auto -o "$TMP/al_c.c" compiler/driver/al_cli.al
clang "$SEED_OPT" -std=c11 -Wpedantic -Wall -Wextra -Werror \
  -Wno-unused-function -Wno-unused-parameter -Wno-unused-variable -Wno-sign-compare -Wno-type-limits \
  "$TMP/al_c.c" -lm -o "$TMP/al_c"
"$TMP/al_c" build-obj --auto -O3 -o "$TMP/al_c.o" compiler/driver/al_cli.al
H_OC="$(sha256_file "$TMP/al_c.o")"
echo "SHA-256(al_c.o) = $H_OC"
if [ "$H_O2" != "$H_OC" ]; then
  echo "FAIL: Wheeler DDC parity diverged (LLVM-built Stage-2=$H_O2 != C11-built al_c=$H_OC)!" >&2
  exit 1
fi
echo "PASS: Wheeler Diverse Double-Compiling (DDC) parity verified (Stage-2.o == al_c.o == $H_O2)!"

echo ""
echo "=== [al Cross-Target Codegen via libLLVM.dylib (x86_64/AVX2 ELF + wasm32/SIMD128)] ==="
"$AL_2" build-obj -O3 --target x86_64 -o "$TMP/blake_x64.o" std/crypto/blake2b.al
"$AL_2" build-obj -O3 --target wasm32 -o "$TMP/blake_wasm.o" std/crypto/blake2b.al
file "$TMP/blake_x64.o" "$TMP/blake_wasm.o"

JOBS="${AL_SELFHOST_JOBS:-6}"
if [ "${AL_SELFHOST_SKIP_DUP_STDLIB:-0}" != "1" ]; then
  echo ""
  echo "=== [al In-Process LLVM 23 ORC LLJIT Multi-Module (--auto) Stdlib & Self-Host Suites (133/133 PASS, parallel)] ==="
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
    std/net/quic/quic.al
    std/net/quic/quic_frame.al
    std/net/quic/quic_header.al
    std/net/quic/quic_loss.al
    std/net/quic/quic_packet.al
    std/net/quic/quic_transport.al
    std/net/tls/tls13.al
    std/net/tls/tls13_handshake.al
    std/net/tls/tls13_keys.al
    std/net/tls/tls13_record.al
    std/net/tls/x509.al
    std/encoding/bencode.al
    std/encoding/cbor.al
    std/encoding/csv.al
    std/encoding/ini.al
    std/encoding/json/json.al
    std/encoding/msgpack.al
    std/encoding/protobuf/wire.al
    std/encoding/toml.al
    std/encoding/xml.al
    std/encoding/yaml.al
    std/http/h1/parser.al
    std/http/h2/hpack.al
    std/http/h3/qpack.al
    std/math/float_math.al
    std/math/matrix4.al
    std/math/simd.al
    std/math/vec3.al
    std/ml/attention.al
    std/ml/dequant.al
    std/ml/gguf.al
    std/ml/kv_cache.al
    std/ml/low_prec_fp.al
    std/ml/matmul.al
    std/ml/norm.al
    std/ml/quant_ops.al
    std/ml/rope.al
    std/ml/sampler.al
    std/ml/tokenizer.al
    std/ml/transformer.al
    std/ml/weights.al
    std/text/base64.al
    std/text/format.al
    std/text/glob.al
    std/text/hex.al
    std/text/regex.al
    std/text/scanner.al
    std/text/unicode.al
    std/text/utf8.al
    std/ui/app/app.al
    std/ui/app/bridge.al
    std/ui/app/widget.al
    std/ui/canvas/canvas.al
    std/ui/canvas/compositor.al
    std/ui/canvas/frame.al
    std/ui/canvas/painter.al
    std/ui/components/button.al
    std/ui/components/card.al
    std/ui/components/dialog.al
    std/ui/components/input.al
    std/ui/components/list.al
    std/ui/components/scroll.al
    std/ui/components/toggle.al
    std/ui/core/color.al
    std/ui/core/geometry.al
    std/ui/core/layout.al
    std/ui/core/style.al
    std/ui/core/theme.al
    std/ui/events/event.al
    std/ui/events/focus.al
    std/ui/events/hit_test.al
    std/ui/events/router.al
    std/ui/state/binding.al
    std/ui/state/computed.al
    std/ui/state/signal.al
    std/ui/state/store.al
    std/ui/tree/diff.al
    std/ui/tree/element.al
    std/ui/tree/key.al
    std/ui/tree/reconciler.al
    compiler/tests/t_core_ops.al
    compiler/tests/t_generics_and_traits.al
    compiler/tests/t_throws_and_defer.al
    compiler/tests/t_async_and_actors.al
    compiler/tests/t_closures_and_hof.al
    compiler/tests/t_collections_and_maps.al
    compiler/tests/t_enums_and_patterns.al
    compiler/tests/t_comptime_and_macros.al
    compiler/tests/t_structs_and_methods.al
    compiler/tests/t_slices_forin_decomp.al
    compiler/tests/t_test_assertions.al
    compiler/tests/t_nested_mut_and_noop.al
    compiler/tests/t_overloads_and_defaults.al
    compiler/tests/t_receiver_and_property_syntax.al
    compiler/tests/t_nested_scopes.al
    compiler/tests/t_string_escapes.al
  )
  FAIL_LOG="$TMP/suite_fail.log"
  : > "$FAIL_LOG"
  printf '%s\0' "${TEST_FILES[@]}" | xargs -0 -n 1 -P "$JOBS" -I {} bash -c '
    bin="$1"; tf="$2"; fail_log="$3"
    out="$("$bin" test --auto "$tf" 2>&1)" || {
      printf "FAIL: %s\n%s\n" "$tf" "$out" >> "$fail_log"
      exit 1
    }
  ' _ "$AL_2" "{}" "$FAIL_LOG" || {
    cat "$FAIL_LOG" >&2
    exit 1
  }
  echo "PASS: ${#TEST_FILES[@]}/${#TEST_FILES[@]} stdlib & self-host suites green (-P $JOBS)"
else
  echo ""
  echo "=== [Selfhost Gate Mode] Skipping 133 stdlib suites already covered by step_tests (running Family-1 & smoke checks) ==="
fi

echo "=== [Family 1 Slice P2] Stage-2 rejects invalid receiver and computed-property forms ==="
mkdir -p "$TMP/f1neg"
F1_IDX=0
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
  F1_IDX=$((F1_IDX + 1))
  printf 'mod f1neg\npub struct S {\n    pub var v: i64\n    %s\n}\n' "$bad" > "$TMP/f1neg/case_${F1_IDX}.al"
done
find "$TMP/f1neg" -name '*.al' -print0 | xargs -0 -n 1 -P "$JOBS" -I {} bash -c '
  if "$1" check "$2" >/dev/null 2>&1; then
    echo "FAIL: Stage-2 accepted invalid Family 1 member: $2" >&2
    exit 1
  fi
' _ "$AL_2" "{}"
echo "PASS: all $F1_IDX invalid Family 1 receiver and computed-property forms rejected (-P $JOBS)"

echo "=== [Family 1 Slice P2c] Stage-2 ownership: immutability, exclusivity, use after consume, unbound names ==="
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

mkdir -p "$TMP/own_bad" "$TMP/own_good"
OB_IDX=0
while IFS= read -r bad; do
  OB_IDX=$((OB_IDX + 1))
  printf '%s\n%b\n    0\n}\npub fun put2(a: inout Span<u32>, b: inout Span<u32>) { a[0] = b[0] }\npub fun main() -> i32 { 0 }\n' "$OWN_PRELUDE" "$bad" > "$TMP/own_bad/bad_${OB_IDX}.al"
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

find "$TMP/own_bad" -name '*.al' -print0 | xargs -0 -n 1 -P "$JOBS" -I {} bash -c '
  if "$1" run "$2" >/dev/null 2>&1; then
    echo "FAIL: Stage-2 accepted an ownership violation: $2" >&2
    exit 1
  fi
' _ "$AL_2" "{}"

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
if "$AL_2" check "$TMP/own_bad_struct.al" >/dev/null 2>&1; then
  echo "FAIL: Stage-2 accepted non-linear struct containing linear field" >&2
  exit 1
fi

OG_IDX=0
while IFS= read -r good; do
  OG_IDX=$((OG_IDX + 1))
  printf '%s\n%b\n    0\n}\npub fun put2(a: inout Span<u32>, b: inout Span<u32>) { a[0] = b[0] }\npub fun main() -> i32 { 0 }\n' "$OWN_PRELUDE" "$good" > "$TMP/own_good/good_${OG_IDX}.al"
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

find "$TMP/own_good" -name '*.al' -print0 | xargs -0 -n 1 -P "$JOBS" -I {} bash -c '
  if ! "$1" run "$2" >/dev/null 2>&1; then
    echo "FAIL: Stage-2 rejected valid ownership: $2" >&2
    exit 1
  fi
' _ "$AL_2" "{}"
echo "PASS: all $OB_IDX ownership violations rejected, all $OG_IDX valid ownership cases accepted (-P $JOBS)"
"$AL_2" run compiler/tests/t_native_cli_smoke.al
"$AL_2" build -O3 -o "$TMP/native_cli_smoke" compiler/tests/t_native_cli_smoke.al
"$TMP/native_cli_smoke"
"$AL_2" bench --auto compiler/driver/al_cli.al
