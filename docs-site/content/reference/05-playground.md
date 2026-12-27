---
title: "WASM Playground"
summary: "Run al's real self-hosted compiler, typed HIR inspector, SAT/RUP verifier, linter, formatter, and zero-LLVM TPDE-WASM JIT directly in the browser via Esperluette 0.12.4 & Ampersand."
order: 5
part: "Interactive"
---

The interactive **al Browser Compiler & Verifier Playground** (`/playground/`) is built 100% natively on **Esperluette 0.12.4** (`StyledPage`, `SiteAsset.wasm`, `MarkdownView`, `HighlightedPreView`, zero `rawHTML(...)`, zero standalone `.html` files) and **Ampersand** (`LiveCodeEditor`). Its browser entry point (`docs-site/playground/al_playground_wasm.al`) is a **64-line zero-drift shim** over the exact same pure zero-POSIX **`DriverFrontend` single-source-of-truth** (`compiler/driver/al_frontend.al`) used by CLI `al` and `DriverTpde`, bundled with a read-only virtual stdlib (`AlVfs`), real-lexer highlighter (`al_playground_hl.al`), and the **`70/70` `LlvmOp`-complete uncapped `TpdeWasm32`** WebAssembly 1.0 backend (`compiler/tpde/wasm32{,_ext,_wrap,_agg}.al`) compiled directly to `docs-site/playground/al_playground.wasm` (ZERO parallel AST interpreter, CI freshness-gated via `build_wasm.sh --check-fresh`).

## Live Capabilities (100% Client-Side, 100% Compiled `[WASM JIT]`)

- **Compiled WebAssembly JIT Execution (`pg_compile_wasm`, 8/8 Presets + `70/70` `LlvmOp`, ZERO Interpreter):** Clicking **Run** runs the full 15-synthesizer `DriverFrontend.expandAll` chain, verifies contracts, compiles arbitrary `al` code directly into WebAssembly 1.0 bytecode via `TpdeWasm32Enc` (ZERO LLVM!), and executes `__al_test_N` and `main()` natively inside the browser's WebAssembly JIT engine:
  - Full Wave 58–63 language ergonomics via shared `DriverFrontend` (`192` compiled modules, `444` RUP proofs in the browser bundle): value-capturing & implicit stack-only closures, single trailing closures (`{ $0 *% 2 }`), bare operators as fn args (`+`, `<`, `!`), custom `infix`/`prefix` operators, `for (i, x) in xs.enumerated()`, `a?.b?.c`, `??`, `try?`, SE-0345 `if let x` / `guard let x else` / `while let x`, `if case`, `switch` ranges, labeled loops, macros, and `@derive`,
  - First-class IEEE-754 floating-point (`f64`/`f32`) including `frem` (`%`), exact `-0.0` sign bit (`0x8000_0000_0000_0000`), `Math.{f64ToBits,bitsToF64,f32ToBits,bitsToF32}`, `.bitPattern`/`.abs`, numeric casts, and `\(v, fixed: N)` formatting,
  - Built-in hardware intrinsics: `Math.{sqrt64, abs64, floor64, ceil64, trunc64, round64, fma64, f64ToBits, bitsToF64}` and `Bits.{popcount64, leadingZeros64, trailingZeros64, rotateLeft64, rotateRight64, byteSwap64}`,
  - Uncapped shadow-stack `struct` constructors, field reads/writes, `static` and `mutating` methods, local stack `Span<T>` buffers, array literals, and bounds-trapped sub-slicing (`xs[1..4]`),
  - Read-only virtual stdlib (`AlVfs`) supporting pure zero-OS `use al.std.*` modules directly in the browser,
  - Segmented `IO.println("... \(x) ...")` interpolation streaming to `env.al_print_{str,i64,f64,f64_fixed}`, `main()`, and inline `test "..."` blocks (`__al_test_N`).
- **Real-Lexer Syntax Highlighting (`pg_tokenize` + Ampersand `LiveCodeEditor`):** Zero-CDN, CSP-clean live highlighting built natively on Esperluette 0.12.4 (`SiteAsset.wasm` streaming via `WebAssembly.instantiateStreaming`, `StyledPage` typed `AemiCSS`, and Ampersand's `LiveCodeEditor`). Highlighting upgrades seamlessly to `al`'s own `lexTokenize`, `skipLineComment`, and `skipBlockComment` via dynamic `> 6.5 KB` packed 8-byte UTF-8 spans rendered with zero-`innerHTML` `DocumentFragment` nodes (zero `env.write` imports in `al_playground.wasm`).
- **Check & Verify (`pg_check_verify`):** Runs `DriverFrontend.checkVerifyReport` (`SemaTable`, `SelfHostCheck`, and `SpecVerifier` SAT/RUP proof engine) with structured `DiagCodes` + `DiagFmt` snippets and `= help:` fix-its.
- **Typed HIR & Virtual Stdlib (`pg_expand_hir`, `pg_vfs_lookup`):** Exported via `--export=pg_expand_hir` / `--export=pg_vfs_lookup`, running Batch-C typed HIR lowering + `HirPretty` (matching CLI `al inspect expand --hir`) and live `AlVfs` module lookup directly inside the browser WASM bundle.
- **Lint (`pg_lint_source`):** Runs `DriverFrontend.lintAndFormatSummary` across all **14 active default lint rules (`ruleMask = 16383`, `W0001`–`W0214`)** including `W0214` (`insecure_prng_in_crypto_context`).
- **Format (`pg_format_source`):** Formats source via `DriverFrontend.formatCanonical` (`AlFormatter`).

## Building & Verifying Locally

```bash
bash docs-site/playground/build_wasm.sh
bash docs-site/playground/build_wasm.sh --check-fresh
```

The build script compiles `al_playground.wasm` with `al build --emit=obj -O2 --target wasm32` + `wasm-ld`, records its source-closure SHA-256 sidecar (`al_playground.sha256`), and runs the live Node.js V8 verification harness over all presets, `Math.*`/`Bits.*`/Span slicing, failing `expect(...)`, `W0032`/`W0214` lint rules, `AlFormatter`, and real-lexer `pg_tokenize`. `--check-fresh` is enforced in `scripts/gate.sh` and CI so the browser playground never drifts from the CLI compiler.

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
