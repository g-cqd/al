#!/usr/bin/env bash
# Reproducible build & Node.js V8 smoke verification for the al Browser WASM Playground.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DIR="$ROOT/docs-site/playground"
AL="${AL_BIN:-$HOME/.local/bin/al}"
WASM_LD="${WASM_LD:-$(command -v wasm-ld || echo /Users/gc/.swiftly/bin/wasm-ld)}"

"$AL" lint "$DIR/al_playground_wasm.al"
"$AL" verify "$DIR/al_playground_wasm.al"
"$AL" test --auto --sanitize=all "$DIR/al_playground_wasm.al"
"$AL" build-obj -O3 --target wasm32 "$DIR/al_playground_wasm.al" -o "$DIR/al_playground.o"
"$WASM_LD" --no-entry --initial-memory=131072 \
  --export=__heap_base \
  --export=pg_check_source \
  --export=pg_format_source \
  --export=pg_demo_eval \
  -o "$DIR/al_playground.wasm" "$DIR/al_playground.o"
rm -f "$DIR/al_playground.o"
base64 < "$DIR/al_playground.wasm" | tr -d '\n' > "$DIR/al_playground.wasm.b64"

ls -lh "$DIR/al_playground.wasm" "$DIR/al_playground.wasm.b64"

node - "$DIR/al_playground.wasm" <<'NODE'
const fs = require("fs");
const wasmPath = process.argv[2];
const bytes = fs.readFileSync(wasmPath);

(async () => {
  const { instance } = await WebAssembly.instantiate(bytes);
  const { memory, __heap_base, pg_check_source, pg_format_source, pg_demo_eval } = instance.exports;
  const heapBase = typeof __heap_base === "number" ? __heap_base : __heap_base.value;
  const srcOff = (heapBase + 15) & ~15;
  const outOff = srcOff + 16384;
  const outLenOff = outOff + 16384;
  const mem = new Uint8Array(memory.buffer);
  const view = new DataView(memory.buffer);
  const enc = new TextEncoder();
  const dec = new TextDecoder();

  function runCheck(code) {
    const src = enc.encode(code);
    mem.set(src, srcOff);
    view.setBigUint64(outLenOff, 0n, true);
    const n = pg_check_source(srcOff, BigInt(src.length), outOff, 16384n, outLenOff);
    const outCount = view.getBigUint64(outLenOff, true);
    if (outCount !== 16384n) throw new Error("Unexpected out span count: " + outCount);
    return JSON.parse(dec.decode(mem.subarray(outOff, outOff + n)));
  }

  function runFormat(code) {
    const src = enc.encode(code);
    mem.set(src, srcOff);
    view.setBigUint64(outLenOff, 0n, true);
    const n = pg_format_source(srcOff, BigInt(src.length), outOff, 16384n, outLenOff);
    const outCount = view.getBigUint64(outLenOff, true);
    if (outCount !== 16384n) throw new Error("Unexpected format out span count: " + outCount);
    return dec.decode(mem.subarray(outOff, outOff + n));
  }

  const baseSrc = `proven mod clamp\npub fun mid(_ a: u32, _ b: u32) -> u32\nspec { effects no_alloc, no_recursion }\n{\n(a & b) +% ((a ^ b) >> 1)\n}\n`;
  const triviaSrc = `\n// blank + comment edit\n` + baseSrc + `\n/* trailing */\n`;
  const r1 = runCheck(baseSrc);
  const r2 = runCheck(triviaSrc);
  if (!r1.ok || r1.errors !== 0 || !r1.proven || r1.funs !== 1 || r1.specs !== 1) {
    throw new Error("Unexpected check result: " + JSON.stringify(r1));
  }
  if (r1.hIface !== r2.hIface || r1.hBody !== r2.hBody) {
    throw new Error("Span-free early-cutoff hash mismatch!");
  }

  const bad = runCheck(`mod broken\npub fun f( -> i32 { "unterminated\n`);
  if (bad.ok || bad.errors < 2) {
    throw new Error("Expected syntax errors on broken input: " + JSON.stringify(bad));
  }

  const formatted = runFormat(baseSrc);
  if (!formatted.includes("    (a & b) +% ((a ^ b) >> 1)\n")) {
    throw new Error("Formatter did not indent body: " + JSON.stringify(formatted));
  }

  const mid = pg_demo_eval(0, 0xfffffff0, 0xfffffffe) >>> 0;
  const gcd = pg_demo_eval(1, 84, 36) >>> 0;
  const fib = pg_demo_eval(3, 10, 0) >>> 0;
  if (mid !== 0xfffffff7 || gcd !== 12 || fib !== 55) {
    throw new Error(`Kernel mismatch: mid=${mid} gcd=${gcd} fib=${fib}`);
  }
  console.log("WASM32_PLAYGROUND_NODE_V8_PASS:", JSON.stringify({ bytes: bytes.length, check: r1, mid, gcd, fib }));
})();
NODE
