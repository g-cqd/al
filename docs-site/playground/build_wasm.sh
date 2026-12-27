#!/usr/bin/env bash
# Reproducible build & Node.js V8 dynamic verification for the REAL al Compiler-in-WASM Playground (`t752`).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DIR="$ROOT/docs-site/playground"
AL="${AL_BIN:-$HOME/.local/bin/al}"
WASM_LD="${WASM_LD:-$(command -v wasm-ld || echo /Users/gc/.swiftly/bin/wasm-ld)}"

"$AL" lint "$DIR/al_playground_hl.al" "$DIR/al_playground_eval_fp.al" "$DIR/al_playground_eval_ops.al" "$DIR/al_playground_eval_cls.al" "$DIR/al_playground_eval.al" "$DIR/al_playground_wasm.al"

# Resolve transitive compiler modules for al_playground_wasm.al (lexer, parser, sema, checker/verifier, linter, formatter)
# and append al_playground_hl.al + al_playground_eval_{fp,ops,cls}.al + al_playground_eval.al + al_playground_wasm.al so all compile as one unit.
DEPS=()
while IFS= read -r f; do
  if [ "$f" != "docs-site/playground/al_playground_wasm.al" ] && [ "$f" != "$DIR/al_playground_wasm.al" ]; then
    DEPS+=("$f")
  fi
done < <("$AL" resolve --auto "$DIR/al_playground_wasm.al")
DEPS+=("$DIR/al_playground_hl.al" "$DIR/al_playground_eval_fp.al" "$DIR/al_playground_eval_ops.al" "$DIR/al_playground_eval_cls.al" "$DIR/al_playground_eval.al" "$DIR/al_playground_wasm.al")

"$AL" check "${DEPS[@]}"
"$AL" verify "${DEPS[@]}"
"$AL" test --sanitize=all "${DEPS[@]}"

"$AL" build-obj -O2 --target wasm32 "${DEPS[@]}" -o "$DIR/al_playground.o"
"$WASM_LD" --no-entry --initial-memory=8388608 --max-memory=33554432 \
  -z stack-size=2097152 --allow-undefined \
  --export=__heap_base \
  --export=pg_check_verify \
  --export=pg_lint_source \
  --export=pg_format_source \
  --export=pg_run_source \
  --export=pg_compile_wasm \
  --export=pg_tokenize \
  -o "$DIR/al_playground.wasm" "$DIR/al_playground.o"
rm -f "$DIR/al_playground.o"
base64 < "$DIR/al_playground.wasm" | tr -d '\n' > "$DIR/al_playground.wasm.b64"

ls -lh "$DIR/al_playground.wasm" "$DIR/al_playground.wasm.b64"

node - "$DIR/al_playground.wasm" <<'NODE'
const fs = require("fs");
const wasmPath = process.argv[2];
const bytes = fs.readFileSync(wasmPath);

(async () => {
  const mod = new WebAssembly.Module(bytes);
  let witnessLog = "";
  let memRef = null;
  const enc = new TextEncoder();
  const dec = new TextDecoder();

  let bumpPtr = 0;
  const instance = await WebAssembly.instantiate(mod, {
    env: {
      write(_fd, ptr, len) {
        if (memRef) {
          const n = Number(len);
          witnessLog += dec.decode(new Uint8Array(memRef.buffer, ptr, n));
          return BigInt(n);
        }
        return 0n;
      },
      calloc(nmemb, size) {
        if (!memRef) return 0;
        const need = Number(nmemb) * Number(size);
        const ptr = (bumpPtr + 15) & ~15;
        const end = ptr + need;
        const curBytes = memRef.buffer.byteLength;
        if (end > curBytes) {
          memRef.grow(Math.ceil((end - curBytes) / 65536));
        }
        new Uint8Array(memRef.buffer, ptr, need).fill(0);
        bumpPtr = end;
        return ptr;
      },
      free(_ptr) {}
    }
  });

  const { memory, __heap_base, pg_check_verify, pg_lint_source, pg_format_source, pg_run_source, pg_compile_wasm, pg_tokenize } = instance.exports;
  memRef = memory;
  const base = typeof __heap_base === "number" ? __heap_base : __heap_base.value;
  const srcOff = (base + 15) & ~15;
  const outOff = srcOff + 32768;
  const workOff = (outOff + 32768 + 15) & ~15;
  const outLenOff = (workOff + 40960 * 8 + 15) & ~15;
  const workLenOff = outLenOff + 16;
  bumpPtr = (workLenOff + 64 + 15) & ~15;

  function callTokenize(code) {
    const mem = new Uint8Array(memory.buffer);
    const s = enc.encode(code);
    mem.set(s, srcOff);
    const nBytes = pg_tokenize(srcOff, s.length, outOff, 32768, outLenOff) >>> 0;
    const u32 = new Uint32Array(memory.buffer, outOff, nBytes >>> 2);
    const spans = [];
    for (let i = 0; i < u32.length; i += 2) {
      const off = u32[i];
      const w1 = u32[i + 1];
      const len = w1 >>> 8;
      const cls = w1 & 0xFF;
      spans.push({ off, len, cls, text: dec.decode(s.subarray(off, off + len)) });
    }
    return spans;
  }

  function callCompileWasm(code) {
    const savedBump = bumpPtr;
    const mem = new Uint8Array(memory.buffer);
    const s = enc.encode(code);
    mem.set(s, srcOff);
    const n = pg_compile_wasm(srcOff, s.length, outOff, 32768, outLenOff, workOff, 40960, workLenOff) >>> 0;
    const out = new Uint8Array(memory.buffer, outOff, n).slice();
    bumpPtr = savedBump;
    return out;
  }

  function callCheckVerify(code) {
    witnessLog = "";
    const mem = new Uint8Array(memory.buffer);
    const s = enc.encode(code);
    mem.set(s, srcOff);
    const packed = pg_check_verify(srcOff, s.length, outOff, 32768, outLenOff, workOff, 40960, workLenOff) >>> 0;
    const errs = packed >>> 16;
    const n = packed & 0xFFFF;
    return { errs, text: dec.decode(mem.subarray(outOff, outOff + n)), witness: witnessLog.trim() };
  }

  function callLint(code) {
    const mem = new Uint8Array(memory.buffer);
    const s = enc.encode(code);
    mem.set(s, srcOff);
    const packed = pg_lint_source(srcOff, s.length, outOff, 32768, outLenOff) >>> 0;
    return { violations: packed >>> 16, text: dec.decode(mem.subarray(outOff, outOff + (packed & 0xFFFF))) };
  }

  function callFormat(code) {
    const mem = new Uint8Array(memory.buffer);
    const s = enc.encode(code);
    mem.set(s, srcOff);
    const n = pg_format_source(srcOff, s.length, outOff, 32768, outLenOff) >>> 0;
    return dec.decode(mem.subarray(outOff, outOff + n));
  }

  function callRun(code) {
    witnessLog = "";
    const mem = new Uint8Array(memory.buffer);
    const s = enc.encode(code);
    mem.set(s, srcOff);
    const packed = pg_run_source(srcOff, s.length, outOff, 32768, outLenOff, workOff, 40960, workLenOff) >>> 0;
    const fails = packed >>> 16;
    const n = packed & 0xFFFF;
    return { fails, text: dec.decode(mem.subarray(outOff, outOff + n)), witness: witnessLog.trim() };
  }

  // 1. Arbitrary brand-new program NEVER hardcoded in WASM: recursive factorial + Collatz while-loop + struct static fun + IO.println + tests!
  const dynamicProg = `proven mod user_custom_app

pub struct MathBox {
    pub static fun collatzSteps(_ start: i64) -> i64 {
        var n: i64 = start
        var steps: i64 = 0
        while n > 1 limit 256 {
            if n % 2 == 0 {
                n = n / 2
            } else {
                n = n *% 3 +% 1
            }
            steps +%= 1
        }
        steps
    }
}

pub fun fact(_ n: i64) -> i64 {
    if n <= 1 { 1 } else { n *% fact(n -% 1) }
}

pub fun clampScore(_ v: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures result >= 0 && result <= max
} {
    if v < 0 { 0 } else if v > max { max } else { v }
}

pub fun main() -> i32 {
    let f7: i64 = fact(7)
    let c27: i64 = MathBox.collatzSteps(27)
    IO.println("fact(7)=\\(f7) collatz(27)=\\(c27)")
    0
}

test "brand new arbitrary code runs dynamically in WASM" {
    expect(fact(7) == 5040)
    expect(MathBox.collatzSteps(27) == 111)
    expect(clampScore(-9, max: 100) == 0 && clampScore(140, max: 100) == 100)
}
`;

  const cv = callCheckVerify(dynamicProg);
  if (cv.errs !== 0 || !cv.text.includes("al verify: PASS") || !cv.text.includes("RUP-certified proofs")) {
    throw new Error("Dynamic verify failed: " + JSON.stringify(cv));
  }
  const runOk = callRun(dynamicProg);
  if (runOk.fails !== 0 || !runOk.text.includes("[PASS] test #0") || !runOk.text.includes("fact(7)=5040 collatz(27)=111") || !runOk.text.includes("main() -> 0")) {
    throw new Error("Dynamic execution failed: " + JSON.stringify(runOk));
  }

  // 2. Broken `spec` contract MUST be rejected by REAL SAT/RUP verifier in WASM!
  const liarProg = `proven mod liar
pub fun badClamp(_ v: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures result >= 0 && result <= max
} {
    v
}
`;
  const cvBad = callCheckVerify(liarProg);
  if (cvBad.errs === 0 || !cvBad.text.includes("al verify: FAIL")) {
    throw new Error("Expected real verifier to reject broken spec: " + JSON.stringify(cvBad));
  }

  // 3. Failing `expect(false)` test MUST report [FAIL] dynamically!
  const failTestProg = `proven mod failing
test "intentionally failing assertion" {
    expect(2 +% 2 == 5)
}
`;
  const runFail = callRun(failTestProg);
  if (runFail.fails !== 1 || !runFail.text.includes("[FAIL] test #0")) {
    throw new Error("Expected dynamic [FAIL] on bad expect: " + JSON.stringify(runFail));
  }

  // 4. Real linter catches snake_case naming violation (W0032)!
  const badLint = callLint(`proven mod lint_bad\npub fun bad_snake_name(_ x: i64) -> i64 { x }\n`);
  if (badLint.violations === 0 || !badLint.text.includes("W0032")) {
    throw new Error("Expected real linter W0032 violation: " + JSON.stringify(badLint));
  }

  // 5. Real formatter normalizes messy indentation!
  const messy = `proven mod f\npub fun sq(_ x: i64) -> i64 {\nx *% x\n}\n`;
  const formatted = callFormat(messy);
  if (!formatted.includes("    x *% x\n")) {
    throw new Error("Real formatter failed: " + JSON.stringify(formatted));
  }

  // 6. Brand-new arbitrary user program using custom struct + mutating method + Span<i64>(stack: 8) + array literal [10, 20, 30]!
  const structSpanProg = `proven mod user_structs_spans

pub struct Point {
    pub var x: i64
    pub var y: i64

    pub fun distSq() -> i64 {
        (self.x *% self.x) +% (self.y *% self.y)
    }

    pub mutating fun moveBy(dx: i64, dy: i64) {
        self.x +%= dx
        self.y +%= dy
    }
}

pub fun sumSquares8() -> i64 {
    var buf = Span<i64>(stack: 8)
    for i in 0..8 {
        buf[i] = ((i as i64) +% 1) *% ((i as i64) +% 1)
    }
    var acc: i64 = 0
    for i in 0..buf.count {
        acc +%= buf[i]
    }
    acc
}

pub fun main() -> i32 {
    var p = Point(x: 3, y: 4)
    p.moveBy(dx: 2, dy: 8)
    let d: i64 = p.distSq()
    let sq: i64 = sumSquares8()
    IO.println("p.distSq=\\(d) sumSq8=\\(sq)")
    0
}

test "user structs, mutating methods, stack Span<i64>, and array literals run dynamically in WASM" {
    var p = Point(x: 3, y: 4)
    expect(p.x == 3 && p.y == 4 && p.distSq() == 25)
    p.x = 6
    p.moveBy(dx: 0, dy: 4)
    expect(p.x == 6 && p.y == 8 && p.distSq() == 100)
    expect(sumSquares8() == 204)
    let xs: Span<i64> = [10, 20, 30]
    var tot: i64 = 0
    for i in 0..xs.count {
        tot +%= xs[i]
    }
    expect(xs.count == 3 && tot == 60)
}
`;
  const ssRun = callRun(structSpanProg);
  if (ssRun.fails !== 0 || !ssRun.text.includes("[PASS] test #0") || !ssRun.text.includes("p.distSq=169 sumSq8=204") || !ssRun.text.includes("main() -> 0")) {
    throw new Error("Dynamic struct/Span execution failed: " + JSON.stringify(ssRun));
  }

  // 7. Brand-new arbitrary user program using raw-value enum, switch, Optional/nil/??, if let, guard let, and while let!
  const enumWhileLetProg = `proven mod user_enum_opt

pub enum Status: u8 {
    case ok = 1
    case warn = 2
    case err = 3
}

pub fun scoreStatus(_ s: Status) -> i64 {
    switch s {
        case .ok { 100 }
        case .warn, .err { 10 }
        default { 0 }
    }
}

pub fun nextStep(_ n: i64) -> i64? {
    if n <= 0 { return nil }
    n
}

pub fun sumCountdown(_ start: i64) -> i64 {
    var cur: i64 = start
    var acc: i64 = 0
    while let v = nextStep(cur) limit 32 {
        acc +%= v
        cur -%= 1
    }
    acc
}

pub fun unwrapOrBonus(_ opt: i64?) -> i64 {
    guard let x = opt else { return -1 }
    x +% 5
}

pub fun main() -> i32 {
    let sc: i64 = scoreStatus(Status.ok) +% scoreStatus(.err)
    let sum: i64 = sumCountdown(5)
    IO.println("statusScore=\\(sc) countdown5=\\(sum)")
    0
}

test "raw enums, switch, Optional/nil, if let, guard let, and while let run dynamically in WASM" {
    expect(Status.ok.rawValue == 1 && Status.err.rawValue == 3)
    expect(scoreStatus(Status.ok) == 100 && scoreStatus(.warn) == 10 && scoreStatus(.err) == 10)
    expect(sumCountdown(5) == 15)
    expect(unwrapOrBonus(nextStep(7)) == 12 && unwrapOrBonus(nextStep(0)) == -1)
    let fallback: i64 = nextStep(0) ?? 99
    var hit: i64 = 0
    if let v = nextStep(4) { hit = v } else { hit = -1 }
    expect(fallback == 99 && hit == 4)
}
`;
  const ewRun = callRun(enumWhileLetProg);
  if (ewRun.fails !== 0 || !ewRun.text.includes("[PASS] test #0") || !ewRun.text.includes("statusScore=110 countdown5=15") || !ewRun.text.includes("main() -> 0")) {
    throw new Error("Dynamic enum/switch/while-let execution failed: " + JSON.stringify(ewRun));
  }

  // 8. Brand-new arbitrary floating-point program: Newton-Raphson f64 sqrt, circle area, f32/f64/i64 casts, exact -0.0 sign bit, and formatted IO.println!
  const floatMathProg = `proven mod user_float_math

pub fun newtonSqrt(_ x: f64) -> f64 {
    if x <= 0.0 { return 0.0 }
    var g: f64 = x > 1.0 ? x * 0.5 : 1.0
    for _i in 0..16 {
        g = 0.5 * (g + x / g)
    }
    g
}

pub fun circleArea(_ r: f64) -> f64 {
    3.141592653589793 * r * r
}

pub fun main() -> i32 {
    let s2: f64 = newtonSqrt(2.0)
    let a2: f64 = circleArea(2.0)
    let nz: f64 = -0.0
    IO.println("sqrt(2)=\\(s2) area(2)=\\(a2) neg0=\\(nz)")
    0
}

test "f64/f32 Newton sqrt, casts, comparisons, and exact -0.0 run dynamically in WASM" {
    let s2: f64 = newtonSqrt(2.0)
    expect((s2 * s2 - 2.0).abs < 1e-12)
    expect(s2 > 1.414213 && s2 < 1.414214)
    let s9: f64 = newtonSqrt(9.0)
    expect((s9 as i64) == 3)
    let f32x: f32 = 3.5 as f32
    expect((f32x as f64) == 3.5)
    let n: i64 = 7
    expect((n as f64) * 0.5 == 3.5)
    let nz: f64 = -0.0
    expect(nz == 0.0 && nz.bitPattern == 0x8000_0000_0000_0000)
    expect((circleArea(2.0) - 12.566370614359172).abs < 1e-9)
}
`;
  const fpRun = callRun(floatMathProg);
  if (fpRun.fails !== 0 || !fpRun.text.includes("[PASS] test #0") || !fpRun.text.includes("sqrt(2)=1.414214 area(2)=12.566371 neg0=-0.0") || !fpRun.text.includes("main() -> 0")) {
    throw new Error("Dynamic float execution failed: " + JSON.stringify(fpRun));
  }

  // 9. Brand-new arbitrary program calling built-in Math.*, Bits.*, and Span sub-slicing xs[1..4] dynamically in WASM!
  const intrinsicsSliceProg = `proven mod user_intrinsics_slice

pub fun sumSlice(_ xs: Span<i64>) -> i64 {
    var acc: i64 = 0
    for i in 0..xs.count {
        acc +%= xs[i]
    }
    acc
}

pub fun main() -> i32 {
    let s: f64 = Math.sqrt64(2.0)
    let pc: u64 = Bits.popcount64(0xF0F0_0F0F)
    let xs: Span<i64> = [10, 20, 30, 40, 50]
    let ss: i64 = sumSlice(xs[1..4])
    IO.println("sqrt=\\(s) pop=\\(pc) sliceSum=\\(ss)")
    0
}

test "Math.*, Bits.*, and Span sub-slicing xs[1..4] execute dynamically in WASM" {
    expect((Math.sqrt64(9.0) - 3.0).abs < 1e-12)
    expect(Math.abs64(-3.5) == 3.5 && Math.floor64(3.9) == 3.0 && Math.ceil64(3.1) == 4.0)
    expect(Math.fma64(2.0, 3.0, 1.5) == 7.5)
    expect(Bits.popcount64(0xF0F0_0F0F) == 16)
    expect(Bits.leadingZeros64(1) == 63 && Bits.trailingZeros64(16) == 4)
    expect(Bits.rotateLeft64(1, 4) == 16 && Bits.rotateRight64(16, 4) == 1)
    expect(Bits.byteSwap64(0x0102_0304_0506_0708) == 0x0807_0605_0403_0201)
    let xs: Span<i64> = [10, 20, 30, 40, 50]
    let mid: Span<i64> = xs[1..4]
    expect(mid.count == 3 && mid[0] == 20 && mid[2] == 40)
    expect(sumSlice(mid) == 90 && sumSlice(xs[..3]) == 60 && sumSlice(xs[3..]) == 90)
}
`;
  const isRun = callRun(intrinsicsSliceProg);
  if (isRun.fails !== 0 || !isRun.text.includes("[PASS] test #0") || !isRun.text.includes("sqrt=1.414214 pop=16 sliceSum=90") || !isRun.text.includes("main() -> 0")) {
    throw new Error("Dynamic Math/Bits/Slice execution failed: " + JSON.stringify(isRun));
  }

  // 10. Brand-new arbitrary program using value-capturing closures & higher-order Span transform dynamically in WASM!
  const closuresProg = `proven mod user_closures_hof

pub fun applyTwice(_ x: i64, fn: (i64) -> i64) -> i64 {
    fn(fn(x))
}

pub fun mapSum(_ xs: Span<i64>, fn: (i64) -> i64) -> i64 {
    var acc: i64 = 0
    for i in 0..xs.count {
        acc +%= fn(xs[i])
    }
    acc
}

pub fun main() -> i32 {
    let factor: i64 = 3
    let bias: i64 = 1
    let affine = { [factor, bias] (_ x: i64) -> i64 in x *% factor +% bias }
    let t: i64 = applyTwice(2, fn: affine)
    let xs: Span<i64> = [1, 2, 3, 4]
    let ms: i64 = mapSum(xs, fn: { [factor] (_ x: i64) -> i64 in x *% factor })
    let tr: i64 = applyTwice(3) { x in x +% 1 }
    IO.println("twice=\\(t) mapSum=\\(ms) trail=\\(tr)")
    0
}

test "capturing closures & higher-order Span transforms run dynamically in WASM" {
    let factor: i64 = 3
    let bias: i64 = 1
    let affine = { [factor, bias] (_ x: i64) -> i64 in x *% factor +% bias }
    expect(affine(5) == 16)
    expect(applyTwice(2, fn: affine) == 22)
    let xs: Span<i64> = [1, 2, 3, 4]
    expect(mapSum(xs, fn: { [factor] (_ x: i64) -> i64 in x *% factor }) == 30)
    expect(applyTwice(3) { x in x +% 1 } == 5)
}
`;
  const clsRun = callRun(closuresProg);
  if (clsRun.fails !== 0 || !clsRun.text.includes("[PASS] test #0") || !clsRun.text.includes("twice=22 mapSum=30 trail=5") || !clsRun.text.includes("main() -> 0")) {
    throw new Error("Dynamic closures execution failed: " + JSON.stringify(clsRun));
  }

  // 11. REAL WASM-COMPILES-WASM (t828): al_playground.wasm compiles raw user `al` source text directly into
  //     a fresh WebAssembly 1.0 `.wasm` binary (ZERO LLVM!) and Node.js V8 instantiates & JIT-executes it live!
  const wasmInWasmProg = `proven mod user_jit_wasm

pub fun fact(_ n: i64) -> i64 {
    if n <= 1 { 1 } else { n *% fact(n -% 1) }
}

pub fun fib(_ n: i64) -> i64 {
    var a: i64 = 0
    var b: i64 = 1
    var i: i64 = 0
    for i < n limit 1000 {
        let next: i64 = a +% b
        a = b
        b = next
        i +%= 1
    }
    a
}

pub fun gcd(_ a0: i64, _ b0: i64) -> i64 {
    var a: i64 = a0
    var b: i64 = b0
    for b != 0 limit 1000 {
        let t: i64 = a % b
        a = b
        b = t
    }
    a
}

pub fun fibPlusFact(_ n: i64) -> i64 {
    fib(n) +% fact(n)
}
`;
  const freshWasm = callCompileWasm(wasmInWasmProg);
  if (freshWasm.length < 150 || !WebAssembly.validate(freshWasm)) {
    throw new Error("WASM-in-WASM pg_compile_wasm produced invalid binary: len=" + freshWasm.length);
  }
  const { instance: freshInst } = await WebAssembly.instantiate(freshWasm);
  const { fact: wFact, fib: wFib, gcd: wGcd, fibPlusFact: wBoth } = freshInst.exports;
  if (wFact(7n) !== 5040n || wFib(30n) !== 832040n || wGcd(1071n, 462n) !== 21n || wBoth(10n) !== 3628855n) {
    throw new Error("WASM-in-WASM execution mismatch!");
  }

  // 12. Real-lexer syntax highlighting tokenizer (`pg_tokenize`, `t831`) verifies comments (incl. UTF-8 em-dash & nested /* */),
  //     @attributes, #macros, keywords, types, functions, properties, numbers, and interpolated strings!
  const hlSample = `/// Verified — UTF-8 doc comment
/* nested /* block */ comment */
@export("score")
proven fun score(_ x: i64) -> f64
spec {
    requires x >= 0
    ensures result >= 0.0
} {
    #assert(true)
    IO.println("v=\\(x + 42)")
    let s = Status.ok
    (x as f64) + 1.5
}
`;
  const spans = callTokenize(hlSample);
  let lastEnd = 0;
  for (const sp of spans) {
    if (sp.off < lastEnd || sp.len <= 0 || sp.cls < 1 || sp.cls > 8) {
      throw new Error("Invalid/overlapping highlight span: " + JSON.stringify(sp));
    }
    lastEnd = sp.off + sp.len;
  }
  const hasSpan = (cls, text) => spans.some(sp => sp.cls === cls && sp.text === text);
  const requiredSpans = [
    [8, "/// Verified — UTF-8 doc comment"],
    [8, "/* nested /* block */ comment */"],
    [7, "@export"],
    [7, "#assert"],
    [1, "proven"],
    [1, "fun"],
    [1, "spec"],
    [1, "requires"],
    [1, "ensures"],
    [1, "result"],
    [1, "true"],
    [2, "i64"],
    [2, "f64"],
    [2, "IO"],
    [2, "Status"],
    [3, "score"],
    [3, "println"],
    [4, "ok"],
    [5, "\"v="],
    [6, "42"],
    [6, "1.5"]
  ];
  for (const [cls, text] of requiredSpans) {
    if (!hasSpan(cls, text)) {
      throw new Error(`Missing expected pg_tokenize span cls=${cls} text=${JSON.stringify(text)}; got=${JSON.stringify(spans)}`);
    }
  }

  // 13. Wave 52 (`t846`): WASM-compiles-WASM native `f64` Newton sqrt, `IO.println` host imports, & `__al_test_N` JIT execution!
  const wasmFullSrc = `proven mod wasm_f64_io
pub fun newtonSqrt(_ x: f64) -> f64 {
    if x <= 0.0 { return 0.0 }
    var g: f64 = x > 1.0 ? x * 0.5 : 1.0
    for _i in 0..16 {
        g = 0.5 * (g + x / g)
    }
    g
}
pub fun truncSqrt(_ x: f64) -> i64 {
    newtonSqrt(x) as i64
}
pub fun main() -> i32 {
    IO.println("wasm jit ready")
    IO.println(truncSqrt(9.0))
    IO.println(newtonSqrt(4.0))
    0
}
test "newtonSqrt & truncSqrt pass natively in compiled WASM" {
    expect(truncSqrt(9.0) == 3)
    expect(newtonSqrt(4.0) == 2.0)
}
`;
  const fullWasm = callCompileWasm(wasmFullSrc);
  if (fullWasm.length < 120 || !WebAssembly.validate(fullWasm)) {
    throw new Error("Wave 52 pg_compile_wasm f64+IO+test emitted invalid .wasm: len=" + fullWasm.length);
  }
  const printed = [];
  let fullMem = null;
  const { instance: fullInst } = await WebAssembly.instantiate(fullWasm, {
    env: {
      al_print_i64(v) { printed.push(String(v)); },
      al_print_f64(v) { printed.push(String(v)); },
      al_print_str(ptr, len) { printed.push(dec.decode(new Uint8Array(fullMem.buffer, ptr, len))); }
    }
  });
  fullMem = fullInst.exports.memory;
  const ns2 = fullInst.exports.newtonSqrt(2.0);
  const t0rc = fullInst.exports.__al_test_0();
  const mainRc = fullInst.exports.main();
  if (Math.abs(ns2 * ns2 - 2.0) > 1e-12 || t0rc !== 1 || mainRc !== 0 || printed.join("|") !== "wasm jit ready|3|2") {
    throw new Error("Wave 52 WASM JIT f64+IO+test mismatch: " + JSON.stringify({ ns2, t0rc, mainRc, printed }));
  }

  console.log("REAL_COMPILER_IN_WASM_NODE_V8_PASS:", JSON.stringify({
    wasmBytes: bytes.length,
    verifyLine: cv.text.split("\n")[0],
    runOut: runOk.text.trim().split("\n"),
    structSpanOut: ssRun.text.trim().split("\n"),
    enumWhileLetOut: ewRun.text.trim().split("\n"),
    floatMathOut: fpRun.text.trim().split("\n"),
    intrinsicsSliceOut: isRun.text.trim().split("\n"),
    closuresOut: clsRun.text.trim().split("\n"),
    wasmInWasm: { freshWasmBytes: freshWasm.length, fact7: wFact(7n).toString(), fib30: wFib(30n).toString(), gcd: wGcd(1071n, 462n).toString(), fibPlusFact10: wBoth(10n).toString() },
    wasmJitFull: { fullWasmBytes: fullWasm.length, sqrt2: ns2, test0: t0rc, printed },
    tokenizeSpans: spans.length
  }));
})();
NODE
