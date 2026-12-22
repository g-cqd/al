---
id: J-024
date: 2026-12-23
title: Phase 13–14 — Codegen V3/V4, Integrated --cert-ct, Semantic al lsp 1.2, 60.8% Compiler Tests (434/434 PASS) & DevTools CI Gate
kind: milestone
phase: P13
status: shipped
commits: ec55532, 2485af0, 5835b1e, c9ecb28, 7527db1, eeb9ae3
studies: S-01, S-06, S-08, S-10, S-21
summary: "Delivered Codegen V3/V4 (hoisted requires guards + tiny-helper alwaysinline, Sudoku -20.1% size & +18% count_sol vs Swift), --cert-ct build flag, al lsp 1.2 (definition/formatting/hover/symbols/parse diags), and 434/434 PASS tests."
---

## Summary of Phases 13–14 (`t343`–`t349`)

1. **Codegen V3 & V4 (`2485af0`, `c9ecb28`, `t347`):**
   - Added `proven mod` `compiler/emit/llvm_spec_guard.al` emitting cold `alwaysinline noreturn` `@UnsafeRawBuffer__trap()` entry guards (`0xFFFF_FF95`) for pure `requires` predicates (strictly public `.count` predicates in `effects constant_time` functions), ordered after `emitCtPrologue` so nested-DIT elision preserves **`1,965 MB/s` `SHA256.hashSimd`** and **`1,865 MB/s` `ChaCha20.xorStreamSimd`**.
   - Added `alwaysinline` for tiny internal helpers (`<= 20` insts, with `PureLlvmOpt.pinCtBoundaries` stripping `alwaysinline` before `noinline` to prevent LLVM verifier conflicts), widened `inlinehint` to `<= 160` insts, and enabled `wasm-ld --strip-all` on `Sudoku` and `Taquin`.
   - **WASM results vs legacy Swift Stage-0:** `Sudoku` **`32,111 B` (`10,592 B` gz, `-20.1%` raw / `-11.3%` gz)**, `count_sol` **`4.00 ms` (`+18.2%` faster)**, `hard_solve` **`222 ms`** (parity); `Taquin` **`36,818 B` (`12,191 B` gz)**, **`wd_init` `0.98 ms` (`+8%` faster than Swift `1.06 ms`)**.

2. **Integrated Post-RA CT Certification & Semantic LSP 1.2 (`c9ecb28`, `t348`):**
   - Wired **`--cert-ct`** directly into `al build` and `al build-obj` (`compiler/driver/{al_pure_cli,al_pure_cli_aux,al_pure_tools}.al`) invoking `PostRaCtCert` automatically on emitted Mach-O/ELF64 ARM64 binaries (`0.02 ms`).
   - Upgraded **`al lsp` to v1.2** (`compiler/driver/{al_pure_lsp,al_pure_lsp_ext}.al`): `textDocument/documentSymbol`, symbol-aware `textDocument/hover` (`signature` + `///` docs), `textDocument/definition` (go-to-definition), `textDocument/formatting` (`AlFormatter`), and severity-1 `syntax/parse error` diagnostics alongside `AlStyleLinter`.
   - Wired **`scripts/test_devtools_e2e.sh` (`9/9 PASS`)** into both `scripts/gate.sh` and `.github/workflows/ci.yml` (`ec55532`, `7527db1`).

3. **Verification & Coverage Milestones (`5835b1e`, `eeb9ae3`):**
   - Expanded `std/` to **`245 / 321` (`76.3%`) `proven mod`** and **`35` RUP-certified `std/` struct invariants**.
   - Added **`+28` compiler unit test suites** (`compiler/` test-bearing coverage `45.8% -> 60.8%` = `110 / 181` modules) -> **`434 / 434` test suites PASS (`12s`)**.
   - **Full 10-step `scripts/gate.sh` 100% green:** 3-Compiler Wheeler DDC bit-identical SHA-256 `84ae84388b3a5b5f6d4ccc000277555ff0702bec5b7969857364020854c5d93d`, **`555 / 555`** files `0` lint violations (`<= 500` lines), `434/434` tests, `11/11` cache, `12/12` examples, `9/9` devtools.
