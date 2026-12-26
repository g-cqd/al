---
title: "WASM Playground"
summary: "Run al's zero-import WebAssembly (`wasm32`) checker, formatter, early-cutoff hasher, and verified demo kernels right in the browser."
order: 5
part: "Interactive"
---

The interactive **al Browser WASM Playground** compiles a pure, zero-`unsafe`, `proven mod` engine (`docs-site/playground/al_playground_wasm.al`) directly to standalone WebAssembly using `al build-obj -O3 --target wasm32` and `wasm-ld`.

## Live Capabilities

- **Zero-import `wasm32` binary (~10 KiB):** runs completely client-side in any modern browser or Node.js V8 with zero server round-trips.
- **Lexical & structural diagnostics (`pg_check_source`):** tokenizes `al` source, detects unbalanced delimiters and unterminated literals, tallies `fun` / `struct` / `spec` / `test` declarations, and reports JSON diagnostics.
- **Span-free `H_iface` / `H_body` early-cutoff hashing:** computes whitespace- and comment-independent interface and body digests so you can observe zero-invalidation early-cutoff live as you edit.
- **Canonical 4-space formatter (`pg_format_source`):** normalizes indentation and blank lines directly in WebAssembly linear memory.
- **Verified `wasm32` kernels (`pg_demo_eval`):** executes overflow-free midpoint, Euclidean GCD, FNV-1a, and iterative Fibonacci directly in WebAssembly.

## Building & Verifying Locally

```bash
bash docs-site/playground/build_wasm.sh
```

The script verifies `al lint`, `al verify`, and `al test --auto --sanitize=all`, compiles `al_playground_wasm.al` with `al build-obj -O3 --target wasm32`, links `docs-site/playground/al_playground.wasm`, and runs a live Node.js V8 integration test.

## Verified `wasm32`-Portable Kernel Example

Every kernel exported by the playground uses 32-bit-safe, `no_alloc`, `no_recursion` arithmetic:

```al
proven mod wasm_playground_doc

/// Overflow-free unsigned midpoint portable across `wasm32` and `arm64`.
pub fun midpoint(_ a: u32, _ b: u32) -> u32
spec { effects no_alloc, no_recursion } {
    (a & b) +% ((a ^ b) >> 1)
}

test "midpoint never overflows near u32 max" {
    expect(midpoint(0xFFFF_FFF0, 0xFFFF_FFFE) == 0xFFFF_FFF7)
    expect(midpoint(10, 20) == 15)
}
```
