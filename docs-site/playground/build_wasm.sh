#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DIR="$ROOT/docs-site/playground"
AL="${AL:-$HOME/.local/bin/al}"
WASM_LD="${WASM_LD:-$(command -v wasm-ld || echo /opt/homebrew/opt/lld/bin/wasm-ld)}"
STAMP_FILE="$DIR/al_playground.sha256"
export AL_STD_DIR="$ROOT/std"

MODE="build"
if [ "${1:-}" = "--check-fresh" ]; then
  MODE="check-fresh"
elif [ "${1:-}" = "--write-stamp" ]; then
  MODE="write-stamp"
elif [ -n "${1:-}" ]; then
  echo "usage: $0 [--check-fresh | --write-stamp]" >&2
  exit 2
fi

if [ ! -x "$AL" ]; then
  echo "error: al compiler not found at $AL" >&2
  exit 1
fi

sha256_stdin() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | awk '{print $1}'
  else
    shasum -a 256 | awk '{print $1}'
  fi
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

resolve_closure() {
  DEPS=()
  while IFS= read -r f; do
    if [ "$f" != "docs-site/playground/al_playground_wasm.al" ] && [ "$f" != "$DIR/al_playground_wasm.al" ]; then
      DEPS+=("$f")
    fi
  done < <("$AL" resolve --auto "$DIR/al_playground_wasm.al")
  DEPS+=("$DIR/al_playground_hl.al" "$DIR/al_vfs.al" "$DIR/al_playground_wasm.al")
}

compute_sources_sha() {
  local inputs=()
  local f rel
  for f in "${DEPS[@]}"; do
    rel="${f#"$ROOT"/}"
    inputs+=("$rel")
  done
  inputs+=("docs-site/playground/al_vfs.al" "docs-site/playground/presets.json")
  {
    printf '%s\n' "${inputs[@]}" | LC_ALL=C sort -u | while IFS= read -r rel; do
      printf 'FILE %s\n' "$rel"
      cat "$ROOT/$rel"
      printf '\n'
    done
  } | sha256_stdin
}

run_node_v8_checks() {
  # Live Node.js V8 end-to-end verification of the REAL compiler-in-WASM binary (`8/8` presets + dynamic tests via `[WASM JIT]`!):
  node - "$DIR/al_playground.wasm" "$DIR/presets.json" <<'EOF'
const fs = require("fs");
const bytes = fs.readFileSync(process.argv[2]);
const PRESETS = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));
const enc = new TextEncoder();
const dec = new TextDecoder();

(async () => {
  let memRef = null;
  let bumpPtr = 0;
  let witnessLog = "";
  const mod = await WebAssembly.compile(bytes);
  const modImports = WebAssembly.Module.imports(mod).map(i => `${i.module}.${i.name}`);
  if (modImports.includes("env.write")) {
    throw new Error("F-10 regression: al_playground.wasm must NOT import POSIX env.write! got: " + JSON.stringify(modImports));
  }
  const instance = await WebAssembly.instantiate(mod, {
    env: {
      calloc(nmemb, size) {
        if (!memRef) return 0;
        const need = Number(nmemb) * Number(size);
        const ptr = (bumpPtr + 15) & ~15;
        const end = ptr + need;
        if (end > memRef.buffer.byteLength) {
          memRef.grow(Math.ceil((end - memRef.buffer.byteLength) / 65536));
        }
        new Uint8Array(memRef.buffer, ptr, need).fill(0);
        bumpPtr = end;
        return ptr;
      },
      free(_ptr) {}
    }
  });
  const { memory, __heap_base, pg_check_verify, pg_lint_source, pg_format_source, pg_compile_wasm, pg_expand_hir, pg_vfs_lookup, pg_tokenize } = instance.exports;
  if (typeof pg_expand_hir !== "function" || typeof pg_vfs_lookup !== "function") {
    throw new Error("F-09 regression: missing pg_expand_hir or pg_vfs_lookup export!");
  }
  memRef = memory;
  const base = typeof __heap_base === "number" ? __heap_base : __heap_base.value;
  const srcOff = (base + 15) & ~15;
  const outOff = srcOff + 32768;
  const workOff = (outOff + 32768 + 15) & ~15;
  const outLenOff = (workOff + 40960 * 8 + 15) & ~15;
  const workLenOff = outLenOff + 16;
  const baseBump = (workLenOff + 64 + 15) & ~15;
  bumpPtr = baseBump;

  function callVerify(code) {
    witnessLog = "";
    bumpPtr = baseBump;
    const mem = new Uint8Array(memory.buffer);
    const s = enc.encode(code);
    mem.set(s, srcOff);
    const packed = pg_check_verify(srcOff, s.length, outOff, 32768, outLenOff, workOff, 40960, workLenOff) >>> 0;
    const fails = packed >>> 16;
    const n = packed & 0xFFFF;
    return { fails, text: dec.decode(new Uint8Array(memory.buffer, outOff, n)), witness: witnessLog.trim() };
  }

  function callLint(code) {
    const mem = new Uint8Array(memory.buffer);
    const s = enc.encode(code);
    mem.set(s, srcOff);
    const packed = pg_lint_source(srcOff, s.length, outOff, 32768, outLenOff) >>> 0;
    return { fails: packed >>> 16, text: dec.decode(new Uint8Array(memory.buffer, outOff, packed & 0xFFFF)) };
  }

  function callFormat(code) {
    const mem = new Uint8Array(memory.buffer);
    const s = enc.encode(code);
    mem.set(s, srcOff);
    const n = pg_format_source(srcOff, s.length, outOff, 32768, outLenOff) >>> 0;
    return dec.decode(new Uint8Array(memory.buffer, outOff, n));
  }

  function callCompileWasm(code) {
    bumpPtr = baseBump;
    const mem = new Uint8Array(memory.buffer);
    const s = enc.encode(code);
    mem.set(s, srcOff);
    const n = pg_compile_wasm(srcOff, s.length, outOff, 32768, outLenOff, workOff, 40960, workLenOff) >>> 0;
    return new Uint8Array(memory.buffer, outOff, n).slice();
  }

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

  async function runCompiledWasm(code) {
    const wasm = callCompileWasm(code);
    if (wasm.length < 40 || !WebAssembly.validate(wasm)) {
      throw new Error("pg_compile_wasm failed/invalid: len=" + wasm.length);
    }
    let mem = null, cur = "", lines = [];
    const { instance: inst } = await WebAssembly.instantiate(wasm, {
      env: {
        al_print_i64(v) { cur += String(v); },
        al_print_f64(v) { cur += Object.is(v, -0) ? "-0.0" : String(v); },
        al_print_str(ptr, len) {
          if (ptr === 0 && len === 0) { lines.push(cur); cur = ""; }
          else if (mem) { cur += dec.decode(new Uint8Array(mem.buffer, ptr, len)); }
        }
      }
    });
    mem = inst.exports.memory || null;
    const exp = inst.exports;
    const testNames = Object.keys(exp).filter(k => k.startsWith("__al_test_") && typeof exp[k] === "function").sort();
    let passed = 0, failed = 0;
    for (const tn of testNames) {
      try {
        if (exp[tn]() === 1) passed += 1; else failed += 1;
      } catch (_e) { failed += 1; }
    }
    const mainRc = typeof exp.main === "function" ? exp.main() : null;
    if (cur.length > 0) lines.push(cur);
    return { wasmBytes: wasm.length, passed, failed, testCount: testNames.length, mainRc, lines, exports: exp };
  }

  // 1. ALL 8/8 Browser Playground Presets MUST compile via pg_compile_wasm & pass natively in V8!
  const presetReport = {};
  const expectedSubstr = {
    contracts: "clamped score = 100",
    float: "sqrt(2) = 1.414213562373095, area(2) = 12.566370614359172, negZero = -0.0",
    closures: "affine=16 applyTwice=5 mapSum=30",
    structs: "distSq=169 sumSquares8=204",
    enums: "statusScore=110 countdown5=15",
    collatz: "fact(7)=5040 collatz(27)=111"
  };
  for (const [name, src] of Object.entries(PRESETS)) {
    const ver = callVerify(src);
    if (name === "liar") {
      if (ver.fails === 0) throw new Error("liar preset MUST fail SAT/RUP verification!");
      const wasm = callCompileWasm(src);
      if (wasm.length === 0 || !WebAssembly.validate(wasm)) throw new Error("liar preset invalid wasm");
      presetReport[name] = { verifyFails: ver.fails, wasmBytes: wasm.length };
      continue;
    }
    if (ver.fails !== 0) throw new Error(`Preset ${name} failed verify: ` + JSON.stringify(ver));
    const jit = await runCompiledWasm(src);
    if (jit.failed !== 0 || (jit.mainRc !== null && jit.mainRc !== 0)) {
      throw new Error(`Preset ${name} WASM JIT failed: ` + JSON.stringify(jit));
    }
    if (expectedSubstr[name] && !jit.lines.join("\n").includes(expectedSubstr[name])) {
      throw new Error(`Preset ${name} stdout mismatch: got ${JSON.stringify(jit.lines)}, want ${expectedSubstr[name]}`);
    }
    presetReport[name] = { wasmBytes: jit.wasmBytes, tests: `${jit.passed}/${jit.testCount}`, out: jit.lines };
  }

  // 2. Built-in Math.*, Bits.*, and Span sub-slicing xs[1..4] compiled directly to WASM JIT!
  const intrProg = `proven mod user_intrinsics_slice
pub fun sumSlice(_ xs: Span<i64>) -> i64 {
    var acc: i64 = 0
    for i in 0..xs.count { acc +%= xs[i] }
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
test "Math.*, Bits.*, and Span sub-slicing xs[1..4] execute natively in WASM JIT" {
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
  const intrJit = await runCompiledWasm(intrProg);
  if (intrJit.failed !== 0 || intrJit.passed !== 1 || intrJit.mainRc !== 0 || !intrJit.lines[0].includes("pop=16 sliceSum=90")) {
    throw new Error("Intrinsics/slice WASM JIT failed: " + JSON.stringify(intrJit));
  }

  // 3. Failing `expect(...)` MUST fail inside compiled WASM JIT!
  const failTestProg = `proven mod fail_demo\ntest "broken assertion" { expect(2 +% 2 == 5) }\n`;
  const failJit = await runCompiledWasm(failTestProg);
  if (failJit.failed !== 1) throw new Error("Expected failing WASM JIT test to fail: " + JSON.stringify(failJit));

  // 4. Linter & Formatter
  const ln = callLint(PRESETS.lint);
  if (ln.fails === 0 || !ln.text.includes("W0032")) throw new Error("Expected W0032 lint violation: " + JSON.stringify(ln));
  const fm = callFormat("proven mod f\npub fun x(_ a: i64) -> i64 {\na +% 1\n}\n");
  if (!fm.includes("    a +% 1")) throw new Error("Formatter did not indent: " + JSON.stringify(fm));

  // 5. Real-lexer syntax highlighting tokenizer (`pg_tokenize`)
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
  for (const [cls, text] of [
    [8, "/// Verified — UTF-8 doc comment"], [8, "/* nested /* block */ comment */"],
    [7, "@export"], [7, "#assert"], [1, "proven"], [1, "spec"], [1, "requires"],
    [1, "ensures"], [2, "i64"], [2, "f64"], [3, "score"], [4, "ok"], [5, "\"v="], [6, "42"], [6, "1.5"]
  ]) {
    if (!hasSpan(cls, text)) throw new Error(`Missing pg_tokenize span cls=${cls} text=${JSON.stringify(text)}`);
  }

  // 6. BSOTA-48C F-09 / F-10 / F-11: pg_expand_hir, pg_vfs_lookup, AlVfs stats/result, trailing closure `$0`, >6KB source!
  {
    const sHir = enc.encode("proven mod h\npub fun add(_ a: i64, _ b: i64) -> i64 { a +% b }\n");
    new Uint8Array(memory.buffer).set(sHir, srcOff);
    const hLen = pg_expand_hir(srcOff, sHir.length, outOff, 32768, outLenOff) >>> 0;
    if (hLen < 20) throw new Error("F-09 regression: pg_expand_hir returned len=" + hLen);
    const sVfs = enc.encode("al.std.math.stats");
    new Uint8Array(memory.buffer).set(sVfs, srcOff);
    const vLen = pg_vfs_lookup(srcOff, sVfs.length, outOff, 32768, outLenOff) >>> 0;
    if (vLen < 40 || !dec.decode(new Uint8Array(memory.buffer, outOff, vLen)).includes("struct Stats")) {
      throw new Error("F-09 regression: pg_vfs_lookup failed len=" + vLen);
    }
    const vfsCode = "proven mod vfs_live\nuse al.std.math.stats\nuse al.std.core.result\npub fun main() -> i64 {\n  let o: OutcomeI64 = OutcomeI64.ok(42)\n  Stats.isFinite(3.14) ? o.unwrapOr(0) : 0\n}\n";
    const vVer = callVerify(vfsCode);
    if (vVer.fails !== 0) throw new Error("F-09 regression: AlVfs stats/result failed verify: " + JSON.stringify(vVer));
    const vJit = await runCompiledWasm(vfsCode);
    if (vJit.mainRc !== 42n) throw new Error("F-09 regression: AlVfs WASM JIT mainRc=" + vJit.mainRc);

    const trCode = "proven mod tr_live\npub fun apply(_ x: i64, _ f: (i64) -> i64) -> i64 { f(x) }\npub fun main() -> i64 { apply(5) { $0 *% 2 } }\n";
    const trVer = callVerify(trCode);
    if (trVer.fails !== 0) throw new Error("F-11 regression: trailing closure failed verify: " + JSON.stringify(trVer));
    const trJit = await runCompiledWasm(trCode);
    if (trJit.mainRc !== 10n) throw new Error("F-11 regression: trailing closure WASM JIT mainRc=" + trJit.mainRc);

    let bigLines = ["proven mod big_live"];
    for (let k = 0; k < 220; k++) bigLines.push(`pub fun f${k}(_ x: i64) -> i64 { x +% ${k} }`);
    bigLines.push("pub fun main() -> i64 { f219(1) }");
    const bigCode = bigLines.join("\n") + "\n";
    if (bigCode.length < 6500) throw new Error("Expected >6.5KB source");
    const bigVer = callVerify(bigCode);
    if (bigVer.fails !== 0) throw new Error("F-10 regression: >6.5KB source failed verify: " + JSON.stringify(bigVer));
    const bigJit = await runCompiledWasm(bigCode);
    if (bigJit.mainRc !== 220n) throw new Error("F-10 regression: >6.5KB WASM JIT mainRc=" + bigJit.mainRc);
  }

  console.log("ALL_8_OF_8_WASM_JIT_NODE_V8_PASS:", JSON.stringify({
    compilerWasmBytes: bytes.length,
    presets: presetReport,
    intrinsicsSlice: { wasmBytes: intrJit.wasmBytes, out: intrJit.lines },
    tokenizeSpans: spans.length
  }));
})();
EOF
}

write_stamp() {
  local src_sha wasm_sha
  src_sha="$(compute_sources_sha)"
  wasm_sha="$(sha256_file "$DIR/al_playground.wasm")"
  printf 'sources=%s\nwasm=%s\n' "$src_sha" "$wasm_sha" > "$STAMP_FILE"
  echo "Wrote freshness stamp -> $STAMP_FILE (sources=${src_sha:0:12} wasm=${wasm_sha:0:12})"
}

resolve_closure

if [ "$MODE" = "check-fresh" ]; then
  if [ ! -f "$DIR/al_playground.wasm" ] || [ ! -f "$STAMP_FILE" ]; then
    echo "error: missing al_playground.wasm or al_playground.sha256 — run: bash docs-site/playground/build_wasm.sh" >&2
    exit 1
  fi
  cur_src_sha="$(compute_sources_sha)"
  cur_wasm_sha="$(sha256_file "$DIR/al_playground.wasm")"
  want_src_sha="$(awk -F= '$1=="sources"{print $2}' "$STAMP_FILE")"
  want_wasm_sha="$(awk -F= '$1=="wasm"{print $2}' "$STAMP_FILE")"
  if [ "$cur_src_sha" != "$want_src_sha" ] || [ "$cur_wasm_sha" != "$want_wasm_sha" ]; then
    echo "error: docs-site/playground/al_playground.wasm is STALE!" >&2
    echo "  sources: current=$cur_src_sha expected=$want_src_sha" >&2
    echo "  wasm:    current=$cur_wasm_sha expected=$want_wasm_sha" >&2
    echo "  fix:     bash docs-site/playground/build_wasm.sh" >&2
    exit 1
  fi
  run_node_v8_checks
  echo "PLAYGROUND_WASM_FRESH_PASS: sources=${cur_src_sha:0:12} wasm=${cur_wasm_sha:0:12}"
  exit 0
fi

if [ "$MODE" = "write-stamp" ]; then
  run_node_v8_checks
  write_stamp
  exit 0
fi

if [ ! -x "$WASM_LD" ]; then
  echo "error: wasm-ld not found (brew install lld)" >&2
  exit 1
fi

"$AL" lint "$DIR/al_playground_hl.al" "$DIR/al_vfs.al" "$DIR/al_playground_wasm.al"

"$AL" check "${DEPS[@]}"
"$AL" verify "${DEPS[@]}"
"$AL" test --sanitize=all "${DEPS[@]}"

# Pure-al wasm32 no-op `@write` stub eliminates stray POSIX `env.write` import (`BSOTA-48C F-10`).
printf 'proven mod wasm_write_stub\npub fun write(_ fd: i32, _ buf: Str, _ count: u64) -> i64 { count as i64 }\n' > "$DIR/.al_write_stub.al"
if ! "$AL" build --emit=obj -O2 --target wasm32 "${DEPS[@]}" -o "$DIR/al_playground.o" 2>/dev/null; then
  "$AL" build-obj -O2 --target wasm32 "${DEPS[@]}" -o "$DIR/al_playground.o"
fi
if ! "$AL" build --emit=obj -O2 --target wasm32 "$DIR/.al_write_stub.al" -o "$DIR/al_write_stub.o" 2>/dev/null; then
  "$AL" build-obj -O2 --target wasm32 "$DIR/.al_write_stub.al" -o "$DIR/al_write_stub.o"
fi
"$WASM_LD" --no-entry --initial-memory=8388608 --max-memory=33554432 \
  -z stack-size=2097152 --allow-undefined \
  --export=__heap_base \
  --export=pg_check_verify \
  --export=pg_lint_source \
  --export=pg_format_source \
  --export=pg_compile_wasm \
  --export=pg_expand_hir \
  --export=pg_vfs_lookup \
  --export=pg_tokenize \
  -o "$DIR/al_playground.wasm" "$DIR/al_playground.o" "$DIR/al_write_stub.o"
rm -f "$DIR/al_playground.o" "$DIR/al_write_stub.o" "$DIR/.al_write_stub.al"
base64 < "$DIR/al_playground.wasm" | tr -d '\n' > "$DIR/al_playground.wasm.b64"
ls -lh "$DIR/al_playground.wasm"

run_node_v8_checks
write_stamp
