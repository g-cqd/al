---
id: J-028
date: 2026-12-23
title: "Phase 18 — Zero Compiler/Crypto style:disable, 21 Soundness Gaps Closed, Span<Struct>[i].field Fix & 541/541 PASS"
kind: milestone
phase: P15
status: shipped
commits: a72e780d, 96ca0049, 086d40b8, aebd8a9b, 34c1f000, fbd36513, ee6a290b, 0d5e7785
studies: S-01, S-06, S-08, S-10, S-21
summary: "Cleared all compiler/ & std/crypto/ style:disable directives, promoted 12 modules to proven mod, closed 21/34 soundness gaps, fixed Span<Struct>[i].field codegen, and passed all 12 gate steps (541/541 tests, 117/117 soundness)."
---

## Summary of Phase 18 (`t390`–`t393`)

1. **Literal Zero (`0`) `style:disable` Directives in `compiler/` and `std/crypto/`:**
   - Removed every remaining `style:disable` in `compiler/` (`compiler/crypto/sha256.al`, `compiler/emit/llvm_render.al`, `compiler/emit/llvm_render_names.al`, `compiler/emit/llvm_lower_expr.al`) and `std/crypto/` (`std/crypto/sha256.al`, `std/crypto/chacha20.al`) via cohesive helper extraction (`expandSchedule`, `renderCastOrSelect`, `renderPhi`, `lowerAtom`/`lowerIndexExpr`/`lowerSliceExpr`/`lowerTupleExpr`, `doubleRoundSimd`, `xorBlockOutSimd`, `xorTailSimd`).
   - Decomposed `Benchmarks/twelve-dollar/src/app/api.al` (`extractPostBody`, `trimAndCountPostBody`, `authenticate`, `handlePostSubroute`, `handlePostsRoute`) to drop its `function_length` and `cyclomatic_complexity` suppressions, and fixed a latent `no_alloc` violation (`Span<u8>(capacity: 256)` -> `Span<u8>(stack: 256)`) in `Benchmarks/twelve-dollar/src/server/slab.al`.

2. **12 Additional Compiler & Test Modules Promoted to `proven mod`:**
   - Replaced remaining `unsafe { UnsafeRawBuffer.stringByte(...) }` FNV-1a loops with safe `b"..."` byte spans via `LlvmSynthTok.hashSuffixBytes`, promoting `al_pure_lsp_ext.al`, `llvm_expr_p2.al`, `parse_expr.al`, `llvm_collections.al`, `llvm_proto.al`, `llvm_str_ops.al`, `llvm_str_ops2.al`, `string_decode.al`, `symbols_defaults.al`, and `sh32..sh34` to `proven mod`.

3. **21 of 34 Adversarial Verifier & Toolchain Soundness Gaps Closed (`117 / 117` PASS):**
   - Extracted `proven mod compiler.verify.spec_verify_env` (`SpecEnv`, `310`L, with inline unit test) from `SpecEval`.
   - Closed 21 gaps across the full verification stack: `SpecVerifier` (`<<` shift intervals, exact pow2-1 bitwise `&` masks, exact independent-variable sums, ternary joins, `||` uncovered-gap refutation, unary `!` negation, relational `result > x`, unsigned `-%` underflow, `as u8` truncation, signed-to-`u64` negative wrap, `switch` arm evaluation), `InvariantScan` (unsigned `-%=` underflow), `SemEffectCheck`/`SemAstAudit`/`SemPipeline` (`effects no_recursion` cycle reachability + owner-aware transitive `no_alloc` on `Span<T>(capacity:|mapped:)`), `SemAstAudit` IFC (secret `/` & `%` + call-argument taint propagation across unannotated helpers), `SemaOverload` (`static let secret` rejection), `OwnershipLinear` (discarded linear call results + `SR-03` `defer { return }` rejection), `AstParseExt`/`CodableSynth` (out-of-range `@field(0)` / `@field(256)` rejection via bit 5), and `PureCliTools` (`--whole-program` atomic demotion suppressed when `extern` FFI declarations exist).

4. **Critical Codegen Bug Fixed (`Span<Struct>[idx].field`):**
   - Fixed owner-token propagation for `Span<Struct>` parameters (`LlvmLvar.parameterOwnerToken`), locals (`LlvmAstAssign.resolveLocalOwner`), and `index`/`sliceExpression` chains (`LlvmExprP1.inferExprOwnerPrefix` + `lowerObjectField`) so direct `nodes[i].field` resolves the exact struct field index instead of falling back to word 0; added regression assertions to `compiler/tests/sh33_struct_span_and_init.al`.

5. **Full 12-Step `scripts/gate.sh` GREEN & Seed Regeneration:**
   - Regenerated `seed/al_seed.c.gz` (`63016c0c6e98...`), verified **3-Compiler Wheeler DDC** (`/usr/bin/clang`, Homebrew LLVM `clang`, Homebrew `gcc-16`, and pure-`al` Stage-2 all bit-identical at `f65315944ef5...`), **`634 / 634` `.al` files at `0` lint violations**, **`162` compiler modules (`3,187` funs, `327` RUP-certified proofs, `0` errors)**, **`541 / 541` tests PASS**, **`21 / 21` conformance**, **`11 / 11` cache**, **`12 / 12` examples**, **`16 / 16` devtools**, and **`117 / 117` adversarial soundness checks PASS** (`13` tracked XFAIL gaps remaining).
