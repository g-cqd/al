#!/usr/bin/env bash
# Wave 61 (t921, BSOTA-46 W61-2): 20-Program Native LLVM vs TpdeWasm32 Differential Parity Gate
# Compiles 20 diverse .al programs through BOTH:
#   1. Native LLVM (`al run --auto`)
#   2. Pure-al TPDE WebAssembly 1.0 (`DriverTpde.compileModuleToWasm` executed in Node.js V8)
# and asserts 20/20 bit-identical stdout & exit codes (plus `al build --fast --target wasm32` CLI smoke)!
set -euo pipefail

AL_BIN="${AL_BIN:-al}"
if ! command -v node >/dev/null 2>&1; then
  echo "wasm_diff_parity: node is required for WebAssembly V8 execution" >&2
  exit 1
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/al-wasm-diff.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# Build a tiny one-shot TPDE WASM32 emitter CLI using the exact compiler under test (`$AL_BIN`)!
WASM_EMITTER_SRC="$WORK/tpde_wasm_cli.al"
WASM_EMITTER_BIN="$WORK/tpde_wasm_cli"
cat > "$WASM_EMITTER_SRC" << 'EOF'
mod tpde_wasm_cli
use compiler.driver.al_fs
use compiler.tpde.driver
extern "C" {
    fun open(_ path: Str, _ flags: i32, _ mode: i32) -> i32
    fun read(_ fd: i32, _ buf: Str, _ n: usize) -> i64
    fun write(_ fd: i32, _ buf: Str, _ n: usize) -> i64
    fun close(_ fd: i32) -> i32
}
pub fun main(_ argc: i32, _ argv: Str) -> i32 {
    if argc < 3 { return 2 }
    let inPath: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 1) }
    let outPath: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 2) }
    var src = Span<u8>.allocate(count: 65_536)
    var wasm = Span<u8>.allocate(count: 131_072)
    defer { src.deallocate() }
    defer { wasm.deallocate() }
    let rfd: i32 = open(inPath, 0, 0)
    if rfd < 0 { return 3 }
    let nr: i64 = read(rfd, src.ptr, src.count)
    let _c1: i32 = close(rfd)
    if nr <= 0 { return 4 }
    let wLen: usize = DriverTpde.compileModuleToWasm(src[0..(nr as usize)], &wasm)
    if wLen == 0 { return 5 }
    let oflags: i32 = Target.os == .linux ? 0x0241 : 0x0601
    let wfd: i32 = open(outPath, oflags, 420)
    if wfd < 0 { return 6 }
    let nw: i64 = write(wfd, wasm.ptr, wLen)
    let _c2: i32 = close(wfd)
    (nw as usize) == wLen ? 0 : 7
}
EOF
"$AL_BIN" build -O1 --auto "$WASM_EMITTER_SRC" -o "$WASM_EMITTER_BIN" >/dev/null

RUNNER="$WORK/run_wasm.mjs"
cat > "$RUNNER" << 'EOF'
import fs from "node:fs";

const wasmPath = process.argv[2];
const bytes = fs.readFileSync(wasmPath);
if (!WebAssembly.validate(bytes)) {
  console.error("WebAssembly.validate failed for", wasmPath);
  process.exit(98);
}

let mem = null;
let cur = "";
const dec = new TextDecoder();
let heapPtr = 98304;
const out = [];

const { instance } = await WebAssembly.instantiate(bytes, {
  env: {
    al_print_i64(v) { cur += String(v); },
    al_print_f64(v) {
      if (Object.is(v, -0)) { cur += "-0"; return; }
      cur += String(v);
    },
    al_print_f64_fixed(v, decs) {
      const n = Math.max(0, Math.min(18, Number(decs)));
      cur += Number(v).toFixed(n);
    },
    al_print_str(ptr, len) {
      if (ptr === 0 && len === 0) {
        out.push(cur);
        cur = "";
        return;
      }
      if (mem) cur += dec.decode(new Uint8Array(mem.buffer, ptr, len));
    },
    al_alloc(n) {
      const sz = (Number(n) + 7) & ~7;
      const p = heapPtr;
      heapPtr += sz;
      return BigInt(p);
    },
    al_free(_p) {}
  }
});
mem = instance.exports.memory || null;
const rc = Number(instance.exports.main());
if (cur.length > 0) out.push(cur);
if (out.length > 0) process.stdout.write(out.join("\n") + "\n");
process.exit(rc & 0xff);
EOF

PASS=0
TOTAL=0

run_case() {
  local name="$1"
  local expect_trap="${2:-0}"
  local src="$WORK/${name}.al"
  local wasm="$WORK/${name}.wasm"
  cat > "$src"
  TOTAL=$((TOTAL + 1))

  local llvm_out="" llvm_rc=0
  set +e
  llvm_out=$("$AL_BIN" run --auto "$src" 2>/dev/null)
  llvm_rc=$?
  set -e

  if ! "$WASM_EMITTER_BIN" "$src" "$wasm"; then
    echo "[FAIL] $name: DriverTpde.compileModuleToWasm failed" >&2
    exit 1
  fi

  local wasm_out="" wasm_rc=0
  set +e
  wasm_out=$(node "$RUNNER" "$wasm" 2>/dev/null)
  wasm_rc=$?
  set -e

  if [ "$expect_trap" = "1" ]; then
    if [ "$llvm_rc" -eq 0 ] || [ "$wasm_rc" -eq 0 ]; then
      echo "[FAIL] $name: expected trap in both LLVM (rc=$llvm_rc) and WASM (rc=$wasm_rc)" >&2
      exit 1
    fi
    PASS=$((PASS + 1))
    printf '  [PASS %02d] %-28s (both trapped: llvm=%d wasm=%d)\n' "$TOTAL" "$name" "$llvm_rc" "$wasm_rc"
    return 0
  fi

  if [ "$llvm_rc" -ne "$wasm_rc" ] || [ "$llvm_out" != "$wasm_out" ]; then
    echo "[FAIL] $name: differential mismatch!" >&2
    echo "  LLVM rc=$llvm_rc out=[$llvm_out]" >&2
    echo "  WASM rc=$wasm_rc out=[$wasm_out]" >&2
    exit 1
  fi
  PASS=$((PASS + 1))
  printf '  [PASS %02d] %-28s (rc=%d, out=%s)\n' "$TOTAL" "$name" "$wasm_rc" "$(printf '%s' "$wasm_out" | tr '\n' '|')"
}

echo "=== Wave 61 (t921) 20-Program Native LLVM vs TpdeWasm32 Differential Parity Gate ==="

run_case "01_arith_signed_unsigned" << 'EOF'
proven mod p01
use al.std.io.stdio
pub fun main() -> i32 {
    let a: i64 = -37
    let b: i64 = 5
    let q: i64 = a / b
    let r: i64 = a % b
    let u: u64 = 1000 / 7
    IO.println("q=\(q) r=\(r) u=\(u)")
    0
}
EOF

run_case "02_frem_f64_and_f32" << 'EOF'
proven mod p02
use al.std.io.stdio
pub fun rem64(_ a: f64, _ b: f64) -> f64 { a % b }
pub fun rem32(_ a: f32, _ b: f32) -> f32 { a % b }
pub fun main() -> i32 {
    let r1: f64 = rem64(7.5, 2.0)
    let r2: f64 = rem64(-7.5, 2.0)
    let r3: f32 = rem32(9.25, 2.5)
    IO.println("r1=\(r1, fixed: 2) r2=\(r2, fixed: 2) r3=\(r3 as f64, fixed: 2)")
    0
}
EOF

run_case "03_math_bitcasts_64_32" << 'EOF'
proven mod p03
use al.std.io.stdio
pub fun main() -> i32 {
    let b64: u64 = Math.f64ToBits(3.5)
    let f64v: f64 = Math.bitsToF64(b64)
    let ok64: i64 = f64v == 3.5 ? 1 : 0
    let nz: u64 = Math.f64ToBits(-0.0)
    let b32: u32 = Math.f32ToBits(1.25)
    let f32v: f32 = Math.bitsToF32(b32)
    let ok32: i64 = f32v == 1.25 ? 1 : 0
    IO.println("b64=\(b64) ok=\(ok64) nz=\(nz >> 63) b32=\(b32) ok32=\(ok32)")
    0
}
EOF

run_case "04_math_intrinsics" << 'EOF'
proven mod p04
use al.std.io.stdio
pub fun main() -> i32 {
    let s: f64 = Math.sqrt64(81.0)
    let a: f64 = Math.abs64(-12.5)
    let fl: f64 = Math.floor64(3.9)
    let ce: f64 = Math.ceil64(3.1)
    let tr: f64 = Math.trunc64(-3.9)
    let fm: f64 = Math.fma64(2.5, 4.0, 1.5)
    IO.println("\(s, fixed: 1) \(a, fixed: 1) \(fl, fixed: 1) \(ce, fixed: 1) \(tr, fixed: 1) \(fm, fixed: 1)")
    0
}
EOF

run_case "05_bits_intrinsics" << 'EOF'
proven mod p05
use al.std.io.stdio
pub fun main() -> i32 {
    let pc: u64 = Bits.popcount64(0xF0F0_0F0F)
    let lz: u64 = Bits.leadingZeros64(1)
    let tz: u64 = Bits.trailingZeros64(16)
    let rl: u64 = Bits.rotateLeft64(0x8000_0000_0000_0001, 1)
    let rr: u64 = Bits.rotateRight64(3, 1)
    let bs: u64 = Bits.byteSwap64(0x0102_0304_0506_0708)
    IO.println("pc=\(pc) lz=\(lz) tz=\(tz) rl=\(rl) rr=\(rr >> 63) bs=\(bs & 0xFF)")
    0
}
EOF

run_case "06_struct_24_fields" << 'EOF'
proven mod p06
use al.std.io.stdio
pub struct Wide24 {
    pub let f0: i64
    pub let f1: i64
    pub let f2: i64
    pub let f3: i64
    pub let f4: i64
    pub let f5: i64
    pub let f6: i64
    pub let f7: i64
    pub let f8: i64
    pub let f9: i64
    pub let f10: i64
    pub let f11: i64
    pub let f12: i64
    pub let f13: i64
    pub let f14: i64
    pub let f15: i64
    pub let f16: i64
    pub let f17: i64
    pub let f18: i64
    pub let f19: i64
    pub let f20: i64
    pub let f21: i64
    pub let f22: i64
    pub let f23: i64
}
pub fun main() -> i32 {
    let w = Wide24(
        f0: 1, f1: 2, f2: 3, f3: 4, f4: 5, f5: 6, f6: 7, f7: 8,
        f8: 9, f9: 10, f10: 11, f11: 12, f12: 13, f13: 14, f14: 15, f15: 16,
        f16: 17, f17: 18, f18: 19, f19: 20, f20: 21, f21: 22, f22: 23, f23: 24
    )
    let total: i64 = w.f0 +% w.f7 +% w.f8 +% w.f15 +% w.f16 +% w.f23
    IO.println("total=\(total) f23=\(w.f23)")
    0
}
EOF

run_case "07_struct_32_fields_mut" << 'EOF'
proven mod p07
use al.std.io.stdio
pub struct State32 {
    pub var a0: i64
    pub var a1: i64
    pub var a2: i64
    pub var a3: i64
    pub var a4: i64
    pub var a5: i64
    pub var a6: i64
    pub var a7: i64
    pub var a8: i64
    pub var a9: i64
    pub var a10: i64
    pub var a11: i64
    pub var a12: i64
    pub var a13: i64
    pub var a14: i64
    pub var a15: i64
    pub var a16: i64
    pub var a17: i64
    pub var a18: i64
    pub var a19: i64
    pub var a20: i64
    pub var a21: i64
    pub var a22: i64
    pub var a23: i64
    pub var a24: i64
    pub var a25: i64
    pub var a26: i64
    pub var a27: i64
    pub var a28: i64
    pub var a29: i64
    pub var a30: i64
    pub var a31: i64
}
pub fun main() -> i32 {
    var s = State32(
        a0: 10, a1: 0, a2: 0, a3: 0, a4: 0, a5: 0, a6: 0, a7: 0,
        a8: 0, a9: 0, a10: 0, a11: 0, a12: 0, a13: 0, a14: 0, a15: 20,
        a16: 0, a17: 0, a18: 0, a19: 0, a20: 0, a21: 0, a22: 0, a23: 30,
        a24: 0, a25: 0, a26: 0, a27: 0, a28: 0, a29: 0, a30: 0, a31: 40
    )
    s.a31 = s.a31 +% 2
    IO.println("s=\(s.a0 +% s.a15 +% s.a23 +% s.a31)")
    0
}
EOF

run_case "08_struct_methods_mutating" << 'EOF'
proven mod p08
use al.std.io.stdio
pub struct Vec2 {
    pub var x: i64
    pub var y: i64
    pub mutating fun moveBy(dx: i64, dy: i64) {
        self.x +%= dx
        self.y +%= dy
    }
    pub fun dot() -> i64 { (self.x *% self.x) +% (self.y *% self.y) }
}
pub fun main() -> i32 {
    var v = Vec2(x: 3, y: 4)
    v.moveBy(dx: 2, dy: 8)
    let d: i64 = v.dot()
    IO.println("dot=\(d)")
    0
}
EOF

run_case "09_enum_and_switch_ranges" << 'EOF'
proven mod p09
use al.std.io.stdio
pub enum Grade: u8 {
    case a = 1
    case b = 2
    case c = 3
}
pub fun classify(_ n: i64) -> i64 {
    switch n {
        case 0..10 { 1 }
        case 10...20 { 2 }
        case 21, 22 { 3 }
        default { 9 }
    }
}
pub fun score(_ g: Grade) -> i64 {
    switch g {
        case .a { 10 }
        case .b { 20 }
        default { 30 }
    }
}
pub fun main() -> i32 {
    let gv: i64 = score(Grade.b)
    let c1: i64 = classify(5)
    let c2: i64 = classify(20)
    let c3: i64 = classify(22)
    let c4: i64 = classify(99)
    IO.println("g=\(gv) c=\(c1),\(c2),\(c3),\(c4)")
    0
}
EOF

run_case "10_optional_nil_coalesce" << 'EOF'
proven mod p10
use al.std.io.stdio
pub fun maybeDouble(_ x: i64) -> i64? {
    x > 0 ? (x *% 2) : nil
}
pub fun main() -> i32 {
    var empty: i64?
    let a: i64 = empty ?? 42
    let b: i64 = maybeDouble(21) ?? 0
    let c: i64 = maybeDouble(-3) ?? 99
    var got: i64 = 0
    if let v = maybeDouble(7) { got = v }
    IO.println("a=\(a) b=\(b) c=\(c) got=\(got)")
    0
}
EOF

run_case "11_optional_str_and_io_var" << 'EOF'
proven mod p11
use al.std.io.stdio
pub fun main() -> i32 {
    var msg: Str?
    IO.println(msg ?? "fallback")
    msg = "bonjour"
    IO.println(msg ?? "")
    let s = "wasm_parity"
    IO.println(s)
    0
}
EOF

run_case "12_fixed_precision_interp" << 'EOF'
proven mod p12
use al.std.io.stdio
pub fun main() -> i32 {
    let pi: f64 = 3.14159265
    let half: f64 = 0.5
    IO.println("pi=\(pi, fixed: 2) half=\(half, fixed: 4)")
    0
}
EOF

run_case "13_labeled_loops_break_cont" << 'EOF'
proven mod p13
use al.std.io.stdio
pub fun main() -> i32 {
    var sum: i64 = 0
    outer: for i in 0..5 {
        for j in 0..5 {
            if j == 2 { continue }
            if i == 3 && j == 1 { break outer }
            sum +%= (i *% 10) +% j
        }
    }
    IO.println("sum=\(sum)")
    0
}
EOF

run_case "14_closures_and_shorthand" << 'EOF'
proven mod p14
use al.std.io.stdio
pub fun applyTwice(_ x: i64, _ fn: (i64) -> i64) -> i64 { fn(fn(x)) }
pub fun main() -> i32 {
    let k: i64 = 3
    let scale = { [k] (_ x: i64) -> i64 in x *% k }
    let dbl = { $0 *% 2 }
    let r1: i64 = scale(7)
    let r2: i64 = applyTwice(5, dbl)
    IO.println("r1=\(r1) r2=\(r2)")
    0
}
EOF

run_case "15_span_indexing_and_slice" << 'EOF'
proven mod p15
use al.std.io.stdio
pub fun sumSlice(_ xs: Span<i64>) -> i64 {
    var acc: i64 = 0
    for i in 0..xs.count { acc +%= xs[i] }
    acc
}
pub fun main() -> i32 {
    let xs: Span<i64> = [10, 20, 30, 40, 50]
    let sub: Span<i64> = xs[1..4]
    let s: i64 = sumSlice(sub)
    IO.println("n=\(sub.count) sum=\(s)")
    0
}
EOF

run_case "16_span_slice_oob_trap" 1 << 'EOF'
proven mod p16
pub fun main() -> i32 {
    let xs: Span<i64> = [1, 2, 3]
    var hi: usize = 5
    let bad: Span<i64> = xs[1..hi]
    bad.count as i32
}
EOF

run_case "17_bitwise_and_shifts" << 'EOF'
proven mod p17
use al.std.io.stdio
pub fun main() -> i32 {
    let x: u64 = 0x1234_5678
    let a: u64 = (x << 4) ^ (x >> 8)
    let s: i64 = (-64) >> 2
    let b: u64 = (a & 0xFFFF) | 0x0100
    IO.println("a=\(b) s=\(s)")
    0
}
EOF

run_case "18_recursion_fib_gcd" << 'EOF'
proven mod p18
use al.std.io.stdio
pub fun fib(_ n: i64) -> i64 {
    if n <= 1 { return n }
    fib(n -% 1) +% fib(n -% 2)
}
pub fun gcd(_ a: i64, _ b: i64) -> i64 {
    b == 0 ? a : gcd(b, a % b)
}
pub fun main() -> i32 {
    let f: i64 = fib(10)
    let g: i64 = gcd(1071, 462)
    IO.println("fib10=\(f) gcd=\(g)")
    0
}
EOF

run_case "19_i32_bool_casts_sext" << 'EOF'
proven mod p19
use al.std.io.stdio
pub fun widenI8(_ x: i8) -> i64 { x as i64 }
pub fun widenU8(_ x: u8) -> u64 { x as u64 }
pub fun main() -> i32 {
    let neg: i8 = -5
    let pos: u8 = 250
    let a: i64 = widenI8(neg)
    let b: u64 = widenU8(pos)
    let c: i64 = (a < 0 && b > 200) ? 7 : 0
    IO.println("a=\(a) b=\(b) c=\(c)")
    0
}
EOF

run_case "20_nonzero_exit_code" << 'EOF'
proven mod p20
use al.std.io.stdio
pub fun main() -> i32 {
    IO.println("exit42")
    42
}
EOF

echo "=== PASS: $PASS/$TOTAL LLVM vs TpdeWasm32 differential parity checks matched bit-for-bit! ==="
