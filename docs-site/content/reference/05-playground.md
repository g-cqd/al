---
title: "WASM Playground"
summary: "Run al's real self-hosted compiler, SAT/RUP verifier, linter, formatter, and arbitrary-code evaluator directly in the browser via WebAssembly (wasm32)."
order: 5
part: "Interactive"
---

The interactive **al Browser Compiler & Verifier Playground** compiles `al`'s real self-hosted compiler front-end, semantic checker, SAT/RUP formal verifier, linter, formatter, zero-LLVM TPDE-WASM backend (`compiler/tpde/wasm32.al` + `wasm32_ext.al` supporting `i64`/`i32`/`f64`/`f32`, `IO.println` host imports, and `__al_test_N` test runners), real-lexer syntax highlighter (`al_playground_hl.al`), and pure-`al` AST fallback evaluator (`al_playground_eval*.al`, `al_playground_wasm.al`) directly into WebAssembly (`docs-site/playground/al_playground.wasm`, `~1.09 MiB`, `157` transitive compiler modules, zero external CDN or POSIX dependencies) via `al build-obj -O2 --target wasm32`.

## Live Capabilities (100% Client-Side, Arbitrary User Code)

- **Compiled WebAssembly JIT Primary Execution (`[WASM JIT]` via `pg_compile_wasm`):** Clicking **Run** first compiles verified modules directly into fresh WebAssembly 1.0 bytecode via `TpdeWasm32Enc` (ZERO LLVM!) and executes `__al_test_N`, `main()`, `f64`/`f32` math (`newtonSqrt`, `f64.sqrt`, casts), and `IO.println` (`env.al_print_{i64,f64,str}`) natively inside the browser's WebAssembly JIT engine, seamlessly falling back to the pure-`al` AST evaluator (`PlaygroundEval`) for higher-level constructs not yet lowered in `TpdeWasm32` (string interpolation `\(...)`, closures, structs, enums).

- **Real-Lexer Syntax Highlighting (`pg_tokenize` + Ampersand `LiveCodeEditor`):** Zero-CDN, CSP-clean live highlighting built natively on Esperluette 0.12.0 (`SiteAsset.wasm` streaming via `WebAssembly.instantiateStreaming`, `StyledPage` typed `AemiCSS`, and Ampersand's `LiveCodeEditor` for Frame-0 highlighting, scroll sync, and Tab indentation). Once `al_playground.wasm` streams in, highlighting upgrades seamlessly to `al`'s own `lexTokenize`, `skipLineComment`, and `skipBlockComment` via packed 8-byte UTF-8 spans `[offset: u32 LE][len: u24 LE | classId: u8]` covering all 20 hard keywords, contextual modifiers (`proven`, `spec`, `requires`, `ensures`, `mutating`, `while`, `guard`, `test`), primitive and `PascalCase` types, function calls/declarations, `.property`/`.case` accesses, `@attributes`, `#macros`, numbers, `//`/`///`/nested `/* */` comments, and strings with live `\(...)` interpolation highlighting, rendered via zero-`innerHTML` `DocumentFragment` nodes with WCAG 2.1 AA light/dark token colors.

- **Run (`pg_run_source`):** Parses, type-checks, verifies, and dynamically executes arbitrary user-written `al` code:
  - First-class value-capturing closures & higher-order functions (`let affine = { [factor, bias] (_ x: i64) -> i64 in x *% factor +% bias }`, `{ x in x +% 1 }`, trailing closures `applyTwice(3) { x in x +% 1 }`, calling closure bindings `f(x)`, and passing closures into higher-order functions like `applyTwice` and `mapSum`),
  - First-class IEEE-754 floating-point (`f64`/`f32`) literals (`3.14159`, `0.5`, `1e-6`, `0.0`), arithmetic (`+`, `-`, `*`, `/`), exact IEEE-754 unary negation (`-0.0` preserves sign bit `0x8000_0000_0000_0000`), `.bitPattern`/`.abs`, comparisons (`<`, `<=`, `>`, `>=`, `==`, `!=`), numeric casts (`as f64`, `as f32`, `as i64`), and formatted decimal/scientific interpolation in `IO.println("sqrt(2) = \(x)")`,
  - Built-in hardware intrinsics: `Math.{sqrt64, abs64, floor64, ceil64, trunc64, round64, fma64, min, max, clamp, f64ToBits, bitsToF64}` (plus short aliases `sqrt`/`abs`/`floor`/`ceil`) and `Bits.{popcount64, leadingZeros64/clz64, trailingZeros64/ctz64, rotateLeft64, rotateRight64, byteSwap64}` (and 32-bit variants),
  - User-defined `struct` constructors (`Point(x: 3, y: 4)`), field reads & nested mutations (`p.x = 6`, `self.x +%= dx`), and instance/`mutating` methods (`self.x`),
  - Local stack `Span<i64>`/`Span<u64>`/`Span<u8>` buffers (`Span<i64>(stack: 8)`, bounds-checked `buf[i]` / `buf[i] = v`, `buf.count`), bounds-checked sub-slicing (`xs[lo..hi]`, `xs[lo...hi]`, `xs[..hi]`, `xs[lo..]`), array literals (`[10, 20, 30]`), and `for x in xs`,
  - Typed raw-value `enum` declarations (`enum Status: u8 { case ok = 1; ... }`), `Status.ok` / `.ok` / `.rawValue`, and multi-pattern/guarded `switch`,
  - `Optional` / `nil` / `??` nil-coalescing, `if let`, `guard let`, and `while let` loops,
  - Top-level `fun` and `struct` `static fun` calls (fuel-bounded recursion), `let`/`var` bindings & compound assignments, full arithmetic/bitwise/boolean/ternary expressions, `IO.println("... \(x) ...")` stdout capture, `main()`, and inline `test "..."` blocks with `expect(...)` / `require(...)`.
- **Compile to WASM (`pg_compile_wasm`):** Zero-LLVM single-pass TPDE WASM32 backend compiled directly inside `al_playground.wasm` — compiles arbitrary user `al` source directly to a fresh executable `.wasm` binary right inside the browser (WASM-compiles-WASM!) with zero server round-trips.
- **Check & Verify (`pg_check_verify`):** Runs `al`'s real `SemaTable`, `SelfHostCheck`, and `SpecVerifier` (SAT/RUP proof engine), reporting verified function/call/range-check/RUP-proof counts and rejecting broken `spec { requires / ensures }` contracts live.
- **Lint (`pg_lint_source`):** Runs `SelfHostLinter` across all 13 default lint rules (`W0001`–`W0213`).
- **Format (`pg_format_source`):** Formats source using `al`'s real `AlFormatter`.

## Building & Verifying Locally

```bash
bash docs-site/playground/build_wasm.sh
```

The build script runs `al lint`, `al check`, `al verify`, and `al test --sanitize=all` across the full transitive compiler + playground graph (`157` files, `131/131` tests), compiles `al_playground.wasm` with `al build-obj -O2 --target wasm32` + `wasm-ld`, and executes a live Node.js V8 test suite covering arbitrary user code (WASM-compiles-WASM native `f64` Newton `sqrt` + `IO.println` host imports + `__al_test_0` JIT execution, real-lexer `pg_tokenize` UTF-8 span verification, zero-LLVM WASM-compiles-WASM via `pg_compile_wasm`, value-capturing closures & higher-order `Span` transforms, built-in `Math.*`/`Bits.*`/`Span` slicing `xs[1..4]`, Newton-Raphson `f64` `sqrt` + `f32`/`i64` casts + exact `-0.0` + decimal printing, recursive factorial + Collatz `while`, user `struct` + `mutating` methods + stack `Span` + array literals, raw-value `enum` + `switch` + `while let`/`if let`/`guard let`/`??`, `IO.println`, verified & failing `spec` contracts, failing `expect`, `W0032` lint detection, and `AlFormatter`).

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
