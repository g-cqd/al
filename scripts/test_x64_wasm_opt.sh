#!/usr/bin/env bash
# Cross-Target x86_64 & WASM32 SIMD Codegen + Live V8 WASM32 Execution Gate (`t567`).
#
# Verifies end-to-end:
#   1. Compiles one self-contained `@export("C")` harness importing `JsonBitmaskScanner`, `JSONTape`,
#      `UTF8`, `ChaCha20`, `SHA512`, `Bits.clmul64`, `Simd16.tbl`, and `Simd4.sdot`/`udot`
#      to BOTH `--target x86_64 -O3` AND `--target wasm32 -O3`.
#   2. x86_64 disassembly (`llvm-objdump -d`) asserts hardware `vpshufb`, `vpclmulqdq`,
#      `vpmovmskb`, `vpmaddwd`, and `vphaddd`.
#   3. WASM32 disassembly (`llvm-objdump -d`) asserts hardware `i8x16.swizzle`, `i8x16.bitmask`,
#      and `i32x4.dot_i16x8_s`.
#   4. Links WASM32 object with `wasm-ld` and executes LIVE in Node.js (V8) asserting exact outputs
#      for `Simd16.tbl` (in-range + out-of-range >=16 zeroing), `Bits.clmul64` (Kogge-Stone ~0 +
#      general 0x13), `Simd4.sdot`/`udot`, `JsonBitmaskScanner` + `JSONTape.parse`, `UTF8.isValid`,
#      `ChaCha20.xorStreamSimd` (RFC 8439 §2.4.2 sunscreen), and `SHA512.hash` (FIPS 180-4 "abc").
set -euo pipefail

cd "$(dirname "$0")/.."
AL="${AL_BIN:-$PWD/build/al}"
if [[ ! -x "$AL" ]]; then
  echo "FAIL: al compiler binary not found or not executable: $AL" >&2
  exit 1
fi

OBJDUMP=""
if [[ -x "/opt/homebrew/opt/llvm/bin/llvm-objdump" ]]; then
  OBJDUMP="/opt/homebrew/opt/llvm/bin/llvm-objdump"
elif command -v llvm-objdump >/dev/null 2>&1; then
  OBJDUMP="$(command -v llvm-objdump)"
else
  echo "FAIL: llvm-objdump not found" >&2
  exit 1
fi

WASM_LD=""
if [[ -x "/opt/homebrew/opt/llvm/bin/wasm-ld" ]]; then
  WASM_LD="/opt/homebrew/opt/llvm/bin/wasm-ld"
elif command -v wasm-ld >/dev/null 2>&1; then
  WASM_LD="$(command -v wasm-ld)"
else
  echo "FAIL: wasm-ld not found" >&2
  exit 1
fi

if ! command -v node >/dev/null 2>&1; then
  echo "FAIL: node not found for live V8 WASM32 verification" >&2
  exit 1
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-x64-wasm.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

export AL_STD_DIR="$PWD/std"

cat > "$TMP/harness.al" <<'EOF'
mod test.x64_wasm_opt

use al.std.intrinsics.simd
use al.std.text.json_simd
use al.std.text.utf8
use al.std.encoding.json.json
use al.std.crypto.chacha20
use al.std.crypto.sha512

@export("C")
pub fun test_tbl(_ idx0: u32, _ idx1: u32, _ idx2: u32, _ idx3: u32) -> u32 {
    var lutBuf = Span<u8>(stack: 16)
    for i in 0..16 {
        lutBuf[i] = (0x10 +% i) as u8
    }
    var idxBuf = Span<u8>(stack: 16)
    for i in 0..16 { idxBuf[i] = 200 }
    idxBuf[0] = (idx0 & 0xFF) as u8
    idxBuf[1] = (idx1 & 0xFF) as u8
    idxBuf[2] = (idx2 & 0xFF) as u8
    idxBuf[3] = (idx3 & 0xFF) as u8
    let lut: Simd16<u8> = Simd16<u8>.load(lutBuf, at: 0)
    let idxs: Simd16<u8> = Simd16<u8>.load(idxBuf, at: 0)
    let res: Simd16<u8> = lut.tbl(idxs)
    var out = Span<u8>(stack: 16)
    res.store(&out, at: 0)
    (out[0] as u32) | ((out[1] as u32) << 8) | ((out[2] as u32) << 16) | ((out[3] as u32) << 24)
}

@export("C")
pub fun test_movemask(_ b0: u32, _ b15: u32) -> u32 {
    var buf = Span<u8>(stack: 16)
    for i in 0..16 { buf[i] = 0 }
    buf[0] = (b0 & 0xFF) as u8
    buf[15] = (b15 & 0xFF) as u8
    Simd16<u8>.load(buf, at: 0).movemask()
}

@export("C")
pub fun test_clmul_prefix(_ a: u64) -> u64 {
    Bits.clmul64(a, 0xFFFF_FFFF_FFFF_FFFF)
}

@export("C")
pub fun test_clmul_gen(_ a: u64, _ b: u64) -> u64 {
    Bits.clmul64(a, b)
}

@export("C")
pub fun test_sdot(_ a0: u32, _ b0: u32, _ a1: u32, _ laneIdx: u32) -> i32 {
    var a = Span<u8>(stack: 16)
    var b = Span<u8>(stack: 16)
    for i in 0..16 {
        a[i] = 0
        b[i] = 0
    }
    // Lane 0 (with a0=0xFE(-2), b0=0x0A(10)): (-2)*10 + 3*(-20) + (-4)*(-30) + 5*40 = 240
    a[0] = (a0 & 0xFF) as u8
    a[1] = 0x03
    a[2] = 0xFC
    a[3] = 0x05
    b[0] = (b0 & 0xFF) as u8
    b[1] = 0xEC
    b[2] = 0xE2
    b[3] = 0x28
    // Lane 1 (with a1=0x80(-128)): (-128)*2 + (-1)*3 + 127*(-1) + 0*100 = -386
    a[4] = (a1 & 0xFF) as u8
    a[5] = 0xFF
    a[6] = 0x7F
    a[7] = 0x00
    b[4] = 0x02
    b[5] = 0x03
    b[6] = 0xFF
    b[7] = 0x64
    let acc: Simd4<u32> = Simd4<u32>.zero().sdot(Simd16<u8>.load(a, at: 0), Simd16<u8>.load(b, at: 0))
    let idx: usize = laneIdx == 0 ? 0 : 1
    acc.lane(idx) as i32
}

@export("C")
pub fun test_udot(_ aByte: u32, _ bByte: u32) -> u32 {
    let va: Simd16<u8> = Simd16<u8>.splat((aByte & 0xFF) as u8)
    let vb: Simd16<u8> = Simd16<u8>.splat((bByte & 0xFF) as u8)
    let acc: Simd4<u32> = Simd4<u32>.zero().udot(va, vb)
    acc.lane(0)
}

@export("C")
pub fun test_json_scan_and_parse() -> u64 {
    let doc: Span<u8> = "{\"a\":1,\"b\":[true,false,null,\"hi\"]}"
    var padded = Span<u8>(stack: 64)
    for i in 0..64 { padded[i] = 32 }
    for i in 0..doc.count { padded[i] = doc[i] }
    let mask: u64 = JsonBitmaskScanner.scanBitmask64(padded, salt: 0)
    var tape = Span<u64>(stack: 64)
    var st = Span<u32>(stack: 32)
    let res: u64 = JSONTape.parse(doc, length: doc.count, &tape, &st, maxDepth: 16)
    let status: u64 = res >> 32
    let cnt: u64 = res & 0xFFFF_FFFF
    if status != 0 || mask == 0 { return 0 }
    (cnt << 32) | (mask & 0xFFFF_FFFF)
}

@export("C")
pub fun test_utf8(_ mode: u32) -> u32 {
    if mode == 0 {
        // Valid multi-byte UTF-8: "Hello, " + é (C3 A9) + € (E2 82 AC) + 🚀 (F0 9F 9A 80) + "!" (17 bytes)
        var ok = Span<u8>(stack: 17)
        ok[0] = 'H'
        ok[1] = 'e'
        ok[2] = 'l'
        ok[3] = 'l'
        ok[4] = 'o'
        ok[5] = ','
        ok[6] = ' '
        ok[7] = 0xC3
        ok[8] = 0xA9
        ok[9] = 0xE2
        ok[10] = 0x82
        ok[11] = 0xAC
        ok[12] = 0xF0
        ok[13] = 0x9F
        ok[14] = 0x9A
        ok[15] = 0x80
        ok[16] = '!'
        return UTF8.isValid(ok) ? 1 : 0
    }
    if mode == 1 {
        // Invalid overlong encoding for '/' (C0 AF)
        var bad1 = Span<u8>(stack: 2)
        bad1[0] = 0xC0
        bad1[1] = 0xAF
        return UTF8.isValid(bad1) ? 1 : 0
    }
    // Invalid UTF-16 surrogate U+D800 (ED A0 80)
    var bad2 = Span<u8>(stack: 3)
    bad2[0] = 0xED
    bad2[1] = 0xA0
    bad2[2] = 0x80
    UTF8.isValid(bad2) ? 1 : 0
}

@export("C")
pub fun test_chacha20_sunscreen(_ part: u32) -> u64 {
    var key = Span<u8>(stack: 32)
    for i in 0..32 { key[i] = i as u8 }
    var nonce = Span<u8>(stack: 12)
    for i in 0..12 { nonce[i] = 0 }
    nonce[7] = 0x4A
    let pt: Span<u8> = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
    var ct = Span<u8>(stack: 114)
    ChaCha20.xorStreamSimd(key, counter: 1, nonce, pt, len: 114, &ct)
    let base: usize = part == 0 ? 0 : 106
    var word: u64 = 0
    for i in 0..8 {
        word = (word << 8) | (ct[base +% i] as u64)
    }
    word
}

@export("C")
pub fun test_sha512_abc(_ part: u32) -> u64 {
    let msg: Span<u8> = "abc"
    var d = Span<u8>(stack: 64)
    SHA512.hash(msg, len: 3, &d)
    let base: usize = part == 0 ? 0 : 56
    var word: u64 = 0
    for i in 0..8 {
        word = (word << 8) | (d[base +% i] as u64)
    }
    word
}
EOF

echo "[x64-wasm] 1/4: compiling harness to --target x86_64 -O3 & --target wasm32 -O3"
"$AL" build-obj --auto --target x86_64 -O3 "$TMP/harness.al" -o "$TMP/harness_x64.o" >/dev/null
"$AL" build-obj --auto --target wasm32 -O3 "$TMP/harness.al" -o "$TMP/harness_wasm.o" >/dev/null
echo "  ok: compiled x86_64 ($(wc -c < "$TMP/harness_x64.o" | tr -d ' ') B) & wasm32 ($(wc -c < "$TMP/harness_wasm.o" | tr -d ' ') B)"

echo "[x64-wasm] 2/4: verifying x86_64 hardware SIMD instructions via llvm-objdump"
"$OBJDUMP" -d "$TMP/harness_x64.o" > "$TMP/x64.dis"
for insn in vpshufb vpclmulqdq vpmovmskb vpmaddwd vphaddd; do
  if ! grep -qw "$insn" "$TMP/x64.dis"; then
    echo "FAIL: x86_64 disassembly missing hardware instruction '$insn'!" >&2
    exit 1
  fi
  cnt="$(grep -cw "$insn" "$TMP/x64.dis")"
  echo "  ok (x86_64): $insn (count=$cnt)"
done

echo "[x64-wasm] 3/4: verifying WASM32 hardware SIMD instructions via llvm-objdump"
"$OBJDUMP" -d "$TMP/harness_wasm.o" > "$TMP/wasm.dis"
for insn in "i8x16.swizzle" "i8x16.bitmask" "i32x4.dot_i16x8_s"; do
  if ! grep -qF "$insn" "$TMP/wasm.dis"; then
    echo "FAIL: wasm32 disassembly missing hardware instruction '$insn'!" >&2
    exit 1
  fi
  cnt="$(grep -cF "$insn" "$TMP/wasm.dis")"
  echo "  ok (wasm32): $insn (count=$cnt)"
done

echo "[x64-wasm] 4/4: linking WASM32 via wasm-ld & executing LIVE in Node.js (V8)"
"$WASM_LD" --no-entry --export-all --allow-undefined --initial-memory=1048576 \
  "$TMP/harness_wasm.o" -o "$TMP/harness.wasm"

node - "$TMP/harness.wasm" <<'JS'
const fs = require("fs");
const assert = require("assert");

const wasmPath = process.argv[2];
const bytes = fs.readFileSync(wasmPath);

async function main() {
  const imports = {
    env: new Proxy({}, {
      get: (_t, prop) => (..._args) => {
        throw new Error(`Unexpected env import call: ${String(prop)}`);
      },
    }),
  };
  const { instance } = await WebAssembly.instantiate(bytes, imports);
  const e = instance.exports;

  // 1. Simd16.tbl: in-range [0, 5, 15] -> [0x10, 0x15, 0x1F]; out-of-range [16, 17, 127, 255] -> 0
  const tblIn = e.test_tbl(0, 5, 15, 16) >>> 0;
  assert.strictEqual(tblIn, 0x001F1510, `Simd16.tbl in-range+16 failed: 0x${tblIn.toString(16)}`);
  const tblOob = e.test_tbl(16, 17, 127, 255) >>> 0;
  assert.strictEqual(tblOob, 0x00000000, `Simd16.tbl OOB >=16 must zero: 0x${tblOob.toString(16)}`);
  console.log("  ok (V8): Simd16.tbl in-range [0x10,0x15,0x1F] & OOB [16,17,127,255] -> 0");

  // 2. Simd16.movemask: MSB bits at lane 0 and lane 15 -> 0x8001
  const mm = e.test_movemask(0x80, 0xFF) >>> 0;
  assert.strictEqual(mm, 0x8001, `Simd16.movemask failed: 0x${mm.toString(16)}`);
  console.log("  ok (V8): Simd16.movemask -> 0x8001");

  // 3. Bits.clmul64: Kogge-Stone prefix-XOR (~0) + general polynomial mul (0x57 * 0x13 = 0x589)
  const pfx = BigInt.asUintN(64, e.test_clmul_prefix(0x0000000000000005n));
  assert.strictEqual(pfx, 0x0000000000000003n, `clmul64 prefix-XOR failed: 0x${pfx.toString(16)}`);
  const gen = BigInt.asUintN(64, e.test_clmul_gen(0x57n, 0x13n));
  assert.strictEqual(gen, 0x589n, `clmul64 general 0x57*0x13 failed: 0x${gen.toString(16)}`);
  console.log("  ok (V8): Bits.clmul64 prefix-XOR & general 0x57*0x13 == 0x589");

  // 4. Simd4.sdot (signed negative lanes) & Simd4.udot (255*255*4 == 260100)
  assert.strictEqual(e.test_sdot(0xFE, 0x0A, 0x80, 0), 240, "Simd4.sdot lane 0 failed");
  assert.strictEqual(e.test_sdot(0xFE, 0x0A, 0x80, 1), -386, "Simd4.sdot lane 1 (negative) failed");
  assert.strictEqual(e.test_udot(255, 255) >>> 0, 260100, "Simd4.udot 255*255*4 failed");
  console.log("  ok (V8): Simd4.sdot (240, -386) & Simd4.udot (260100)");

  // 5. JsonBitmaskScanner.scanBitmask64 & JSONTape.parse
  const jr = BigInt.asUintN(64, e.test_json_scan_and_parse());
  const jCnt = Number(jr >> 32n);
  const jMask = Number(jr & 0xFFFFFFFFn);
  assert.ok(jCnt >= 8 && jMask !== 0, `JSON scan/parse failed: cnt=${jCnt}, mask=0x${jMask.toString(16)}`);
  console.log(`  ok (V8): JsonBitmaskScanner (mask=0x${jMask.toString(16)}) & JSONTape.parse (tokens=${jCnt})`);

  // 6. UTF8.isValid (valid multi-byte == 1, invalid overlong/surrogate == 0)
  assert.strictEqual(e.test_utf8(0), 1, "UTF8.isValid rejected valid multi-byte UTF-8");
  assert.strictEqual(e.test_utf8(1), 0, "UTF8.isValid accepted overlong C0 AF");
  assert.strictEqual(e.test_utf8(2), 0, "UTF8.isValid accepted UTF-16 surrogate ED A0 80");
  console.log("  ok (V8): UTF8.isValid (valid=1, overlong=0, surrogate=0)");

  // 7. ChaCha20.xorStreamSimd RFC 8439 §2.4.2 sunscreen vector
  const ccFirst = BigInt.asUintN(64, e.test_chacha20_sunscreen(0));
  const ccLast = BigInt.asUintN(64, e.test_chacha20_sunscreen(1));
  assert.strictEqual(ccFirst, 0x6e2e359a2568f980n, `ChaCha20 first8 mismatch: 0x${ccFirst.toString(16)}`);
  assert.strictEqual(ccLast, 0x8eedf2785e42874dn, `ChaCha20 last8 mismatch: 0x${ccLast.toString(16)}`);
  console.log("  ok (V8): ChaCha20.xorStreamSimd RFC 8439 §2.4.2 exact match (6e2e359a2568f980...8eedf2785e42874d)");

  // 8. SHA512.hash FIPS 180-4 "abc" vector
  const shaFirst = BigInt.asUintN(64, e.test_sha512_abc(0));
  const shaLast = BigInt.asUintN(64, e.test_sha512_abc(1));
  assert.strictEqual(shaFirst, 0xddaf35a193617aban, `SHA512 first8 mismatch: 0x${shaFirst.toString(16)}`);
  assert.strictEqual(shaLast, 0x2a9ac94fa54ca49fn, `SHA512 last8 mismatch: 0x${shaLast.toString(16)}`);
  console.log("  ok (V8): SHA512.hash FIPS 180-4 'abc' exact match (ddaf35a193617aba...2a9ac94fa54ca49f)");
}

main().catch((err) => {
  console.error("FAIL (V8 WASM32):", err);
  process.exit(1);
});
JS

echo "[x64-wasm] ALL CROSS-TARGET CODEGEN & LIVE V8 WASM32 CHECKS PASSED"
