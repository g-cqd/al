---
title: "WASM Playground"
summary: "Run al's real self-hosted compiler, SAT/RUP verifier, linter, formatter, and zero-LLVM TPDE-WASM JIT directly in the browser via Esperluette 0.12.3 & Ampersand."
order: 5
part: "Interactive"
---

The interactive **al Browser Compiler & Verifier Playground** (`/playground/`) is built 100% natively on **Esperluette 0.12.3** (`StyledPage`, `SiteAsset.wasm`, `MarkdownView`, `HighlightedPreView`, zero `rawHTML(...)`, zero standalone `.html` files) and **Ampersand** (`LiveCodeEditor`). It compiles `al`'s real self-hosted compiler front-end, semantic checker, SAT/RUP formal verifier, linter, formatter, real-lexer syntax highlighter (`al_playground_hl.al`), and zero-LLVM TPDE-WASM backend (`compiler/tpde/wasm32{,_ext,_wrap,_agg}.al`) directly into WebAssembly (`docs-site/playground/al_playground.wasm`, **ZERO parallel AST interpreter**) via `al build --emit=obj -O2 --target wasm32`.

## Live Capabilities (100% Client-Side, 100% Compiled `[WASM JIT]`)

- **Compiled WebAssembly JIT Execution (`pg_compile_wasm`, 8/8 Presets, ZERO Interpreter!):** Clicking **Run** verifies contracts and compiles arbitrary user-written `al` code directly into fresh WebAssembly 1.0 bytecode via `TpdeWasm32Enc` (ZERO LLVM!) and executes `__al_test_N` and `main()` natively inside the browser's WebAssembly JIT engine:
  - First-class value-capturing closures (`let affine = { [factor, bias] (_ x: i64) -> i64 in x *% factor +% bias }`) and higher-order functions (`applyTwice`, `mapSum`) lowered to WebAssembly 1.0 `Table` (`funcref`) + `Element` + `call_indirect`,
  - First-class IEEE-754 floating-point (`f64`/`f32`) literals, arithmetic, exact `-0.0` sign bit (`0x8000_0000_0000_0000`), `.bitPattern`/`.abs`, numeric casts (`as f64`, `as f32`, `as i64`), and formatted decimal output,
  - Built-in hardware intrinsics: `Math.{sqrt64, abs64, floor64, ceil64, trunc64, round64, fma64}` and `Bits.{popcount64, leadingZeros64, trailingZeros64, rotateLeft64, rotateRight64, byteSwap64}`,
  - User-defined `struct` constructors, field reads/writes, `static` and `mutating` methods, local stack `Span<T>` buffers (`Span<i64>(stack: 8)`), array literals (`[10, 20, 30]`), and bounds-checked sub-slicing (`xs[1..4]`),
  - Typed raw-value `enum` declarations + `switch`, `Optional` / `nil` / `??`, `if let`, `guard let`, and `while let` loops,
  - Segmented `IO.println("... \(x) ...")` interpolation streaming directly to `env.al_print_{str,i64,f64}`, `main()`, and inline `test "..."` blocks (`__al_test_N`).
- **Real-Lexer Syntax Highlighting (`pg_tokenize` + Ampersand `LiveCodeEditor`):** Zero-CDN, CSP-clean live highlighting built natively on Esperluette 0.12.3 (`SiteAsset.wasm` streaming via `WebAssembly.instantiateStreaming`, `StyledPage` typed `AemiCSS`, and Ampersand's `LiveCodeEditor` for Frame-0 highlighting, scroll sync, and 4-space Tab indentation). Once `al_playground.wasm` finishes streaming, highlighting upgrades seamlessly to `al`'s own `lexTokenize`, `skipLineComment`, and `skipBlockComment` via packed 8-byte UTF-8 spans `[offset: u32 LE][len: u24 LE | classId: u8]` rendered with zero-`innerHTML` `DocumentFragment` nodes and WCAG 2.1 AA light/dark token colors.
- **Check & Verify (`pg_check_verify`):** Runs `al`'s real `SemaTable`, `SelfHostCheck`, and `SpecVerifier` (SAT/RUP proof engine), reporting verified function/call/range-check/RUP-proof counts and rejecting broken `spec { requires / ensures }` contracts live.
- **Lint (`pg_lint_source`):** Runs `SelfHostLinter` across all 13 default lint rules (`W0001`–`W0213`).
- **Format (`pg_format_source`):** Formats source using `al`'s real `AlFormatter`.

## Building & Verifying Locally

```bash
bash docs-site/playground/build_wasm.sh
```

The build script runs `al lint`, `al check`, `al verify`, and `al test --sanitize=all` across the full transitive compiler + playground graph (`156` files, `131/131` tests), compiles `al_playground.wasm` with `al build --emit=obj -O2 --target wasm32` + `wasm-ld`, and executes a live Node.js V8 test suite over all 8 shared starter presets (`docs-site/playground/presets.json`), `Math.*`/`Bits.*`/Span slicing, failing `expect(...)`, `W0032` lint detection, `AlFormatter`, and real-lexer `pg_tokenize`.

## Verified Executable Example

```al
proven mod wasm_playground_doc

/// Clamps `value` to `0...max`, proven by `al verify` both natively and in WASM32.
pub fun clampScore(_ value: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures result >= 0 && result <= max
} {
    if value < 0 { 0 } else if value > max { max } else { value }
}

test "clampScore enforces bounds" {
    expect(clampScore(-5, max: 100) == 0)
    expect(clampScore(42, max: 100) == 42)
    expect(clampScore(150, max: 100) == 100)
}
```
