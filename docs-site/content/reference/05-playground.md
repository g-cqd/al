---
title: "WASM Playground"
summary: "Run al's real self-hosted compiler, SAT/RUP verifier, linter, formatter, and arbitrary-code evaluator directly in the browser via WebAssembly (wasm32)."
order: 5
part: "Interactive"
---

The interactive **al Browser Compiler & Verifier Playground** compiles `al`'s real self-hosted compiler front-end, semantic checker, SAT/RUP formal verifier, linter, formatter, and pure-`al` AST evaluator (`compiler/lexer/`, `compiler/ast/`, `compiler/sema/`, `compiler/verify/`, `compiler/lint/`, `docs-site/playground/al_playground_eval.al`, `docs-site/playground/al_playground_wasm.al`) directly into WebAssembly (`docs-site/playground/al_playground.wasm`) via `al build-obj -O2 --target wasm32`.

## Live Capabilities (100% Client-Side, Arbitrary User Code)

- **Run (`pg_run_source`):** Parses, type-checks, verifies, and dynamically executes arbitrary user-written `al` code — top-level `fun` and `struct` `static fun` definitions (including fuel-bounded recursion), `let`/`var` bindings and compound assignments, full arithmetic/bitwise/boolean/ternary expressions, `if`/`else`, `for`/`while`/`switch`, `IO.println("... \(x) ...")` stdout capture, `main()`, and inline `test "..."` blocks with `expect(...)` / `require(...)`.
- **Check & Verify (`pg_check_verify`):** Runs `al`'s real `SemaTable`, `SelfHostCheck`, and `SpecVerifier` (SAT/RUP proof engine), reporting verified function/call/range-check/RUP-proof counts and rejecting broken `spec { requires / ensures }` contracts live.
- **Lint (`pg_lint_source`):** Runs `SelfHostLinter` across all 13 default lint rules (`W0001`–`W0213`).
- **Format (`pg_format_source`):** Formats source using `al`'s real `AlFormatter`.

## Building & Verifying Locally

```bash
bash docs-site/playground/build_wasm.sh
```

The build script runs `al lint`, `al check`, `al verify`, and `al test --sanitize=all` across the full transitive compiler + playground graph (`109` files, `100/100` tests), compiles `al_playground.wasm` with `al build-obj -O2 --target wasm32` + `wasm-ld`, and executes a live Node.js V8 test suite covering arbitrary user code (recursive factorial, Collatz `while` loop, `IO.println`, verified `spec` contracts, failing `spec` contracts, failing `expect`, `W0032` lint detection, and `AlFormatter`).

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
