---
id: J-035
date: 2026-12-23
title: "Phase 25 — Beat-CompCert CLI (4/4 --strict: al cert-llvm, --cert-llvm, al cert-asm, --cert-tpde), Procedural macro fun, --target metal-air & >=512 Array Literal Fix"
kind: milestone
phase: P15
status: shipped
commits: 301e3660
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped ALL 4/4 Beat-CompCert CLI gates (al cert-llvm, --cert-llvm, al cert-asm, --cert-tpde --strict GREEN), P1#2 sandboxed procedural macro fun, P2#5 --target metal-air & >=512 array literal fix."
---

## Summary of Phase 25

1. **Beat-CompCert Certified Compilation Pipeline — ALL `4 / 4` CLI Gates `[GREEN-DONE]` (`scripts/test_cert_compcert.sh --strict`, `0` RED-TODO):**
   - **`proven mod compiler.verify.cert_tv`** (`434`L, `0` lint, `1/1` PASS): Pure-`al` LLVM IR SSA evaluator and translation validator with exact `W`-bit unsigned/signed semantics, `nuw` poison checks, concrete counterexample reporting (`p0`, `src`, `tgt`), and independent RUP proof checking (`BvVerify.proveXorInvolutionCertified`).
   - **`proven mod compiler.verify.cert_arm64`** (`223`L, `0` lint, `1/1` PASS): Pure-`al` Post-RA ARM64 machine-code symbolic validator extracting real `.text` sections from Mach-O 64 / ELF64 binaries via `PostRaCtCert`, decoding `MOVZ`, `ADD`/`SUB`/`CMP`/`B.cond`, `MUL`, `UDIV`, `AND`/`ORR`/`EOR`, `UBFM`/`LSR`/`LSL`, `RET`, and `BRK`, and certifying ARM64 binary refinement against LLVM IR + independent RUP certificate.
   - **`compiler/driver/al_pure_cert.al`** (`174`L, `0` lint, `1/1` PASS) + `al_pure_llvm_opt.al` / `al_pure_tools.al` / `al_pure_cli.al`:
     - **`C3a` (`al cert-llvm <pre.ll> <post.ll>`):** standalone RUP-certified LLVM IR translation validation CLI (certifies sound Barrett `W8` / Pow2 `W15`, refutes buggy Barrett shift `lshr 8` with concrete counterexample).
     - **`C3b` (`al build --cert-llvm`):** live pre-opt vs post-`LLVMRunPasses` IR snapshot capture via `LLVMPrintModuleToString` + RUP validation inside the native compiler pipeline.
     - **`C4b` (`al cert-asm <opt.ll> <obj.o>`):** standalone Post-RA ARM64 binary translation validation certifying real `-O3` Mach-O `.o` output (`mov #57` + `mul` + `lsr #9` + `ret`).
     - **`C5` (`al build --cert-tpde`):** zero-LLVM-optimizer single-pass TPDE build with automatic binary `.text` + RUP certification.

2. **Closed Final Remaining P1 & P2 Implementation Gaps (`docs/IMPLEMENTATION_GAPS.md` — 100% P0, 100% P1, 100% P2 CLOSED):**
   - **P1#2 — Sandboxed Procedural `macro fun` (`proven mod compiler.emit.proc_macro_synth`, `412`L, `0` lint, `1/1` PASS):** evaluates pure compile-time `macro fun name(...) -> Code` (`Code.quote`, `Code.repeat`) in a deterministic sandbox with zero IO/FS/network/clock access and expands `#name(...)` invocations cleanly prior to parsing.
   - **P2#5 — `--target metal-air` CLI Dispatch (`al_pure_pkg.al`, `llvm_rt_hdr.al`):** emits Metal AIR 2.6 IR (`target triple = "air64-apple-macosx14.0.0"`, `!air.version = !{!0}`, `!0 = !{i32 2, i32 6, i32 0}`).
   - **Fixed `>= 512`-Element Array Literal `chk_ok511` Bug (`llvm_builder.al`, `llvm_expr_init.al`, `parse_expr.al`, `llvm_bin.al`, `llvm_ast.al`):** added `LlvmBuilder.storeSpanUnchecked` for compile-time-in-bounds stack `Span` literal initialization (eliminating O(N) bounds-check basic blocks), raised array literal parse cap from `512` to `2048`, and raised per-function IR buffer from `4096` to `16_384` words.
   - Added standalone E2E suite `compiler/tests/sh38_phase25_features.al` (`0` lint, `2/2` PASS) verifying procedural `macro fun` (`Code.quote` & `Code.repeat`) and `600`-element `Span<u32>` literals.

3. **Full 14-Step Gate, Seed Regen & 3-Compiler Wheeler DDC (`0` failures):**
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, verified Stage-2 == Stage-3 and 3-Compiler Wheeler DDC bit-identical across `/usr/bin/clang`, Homebrew `clang`, `gcc-16`, and Stage-2 `al`, `0` lint across all files, `181` selfhost modules / `348` RUP proofs / `0` errors, `170/170` soundness, `18/18` PCO+Theory `--strict`, `4/4` Beat-CompCert CLI `--strict`, and `19/19` external `drat-trim`/`lrat-check`/`Z3` differential oracle checks.
