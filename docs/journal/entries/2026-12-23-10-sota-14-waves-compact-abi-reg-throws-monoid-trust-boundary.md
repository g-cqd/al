---
id: J-031
date: 2026-12-23
title: "Phase 21 — 14/14 SOTA/PCO Waves Shipped (Compact Register Struct ABI, Register throws(E), 4-Way Monoid, !range/nsw, ThinLTO, PGO, E-Graph, TPDE --fast) & Proven Trust Boundary"
kind: milestone
phase: P15
status: shipped
commits: 568b52f9
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped compact register struct ABI (%al_reg1..4), register throws(E), 4-way monoid, add nsw+range(), ThinLTO, PGO, E-graph folding, TPDE --fast & proven trust boundary (576/576 PASS, 3-Compiler DDC green)."
---

## Summary of Phase 21

1. **Compact Exact-Size Register Struct ABI (`W4` & `W7` — `%al_reg1..4`, `8..32 B` in CPU registers):**
   - Added exact-size register aggregate types `%al_reg1..4` (`[1..4 x i64]`, `LlvmTy` IDs `45..48`) in both the zero-text `LLVMBuild*` C-API backend (`PureCapiRtCore`, `PureCapiNames`, `PureCapiOps`) and textual LLVM IR serializer (`LlvmRtHeader`, `LlvmObjRender`, `LlvmRenderNames`).
   - Stamped eligible non-builtin `1..4`-word structs with their `ownerPrefixHash` on their existing struct symbol (`SemaProto.stampStructPrefixHash`, zero extra symbol slots) and automatically lowered returns and all call sites (`LlvmCallLower`, `LlvmExprP1.lowerConstCall`, `LlvmComputedOps`, `LlvmExprP2`, `LlvmExprP4`, `LlvmExprInit`, `LlvmStrOps`, `LlvmProto`) via `packCompactReturn` / `unpackCompactToObj`.
   - `pcoMakeCompactPair` (`16 B`) now returns `%al_reg2` and `BoundedModQ__init_1` (`8 B`) now returns `%al_reg1`, avoiding the `512 B` `%al_obj` ABI across both W4 and W7.

2. **Zero-Global Thread-Safe Register `throws(E)` ABI (`W5` — `%al_throw` `{ i64, i64, i1 }`):**
   - Marked eligible scalar/enum throwing functions via `Wire.symRegThrowsBit()` (bit `57`) and lowered their signature to `%al_throw = type { i64, i64, i1 }` (`val, err, isErr`), emitting zero `@__al_err_flag` / `@__al_err_val` global loads or stores in `pcoParseDigit` and direct `try` propagators while seamlessly bridging `do/catch` and `defer` handlers on error edges.

3. **Verified 4-Way Associative Monoid Loop Splitting (`W9` — `compiler/emit/llvm_pco_monoid.al`):**
   - Added `proven mod compiler.emit.llvm_pco_monoid` (`140`L, `0` lint, `1/1` test PASS) recognizing `for i in 0..len invariant <expr> { acc = f(acc, rhs(i)) }` (non-`constant_time`) and emitting 4 independent scalar accumulators, 4-way unrolled main loop, balanced tree merge `f(f(a0, a1), f(a2, a3))`, and scalar tail loop (`8` unrolled calls in `pcoScalarSumModQ`).

4. **Section 2 & 3 SOTA Pipeline Waves (`W10`–`W14` — ALL `[GREEN-DONE]`):**
   - **W10 (`add nsw` + `range(i64 0, K+1)` + `CT-6` Firewall):** Wired `LLVMBuildNSWAdd` (`api[119]`), `LlvmBuilder.binopNsw`, and `LlvmSpecGuard.recordEnsuresRange` -> `range(i64 0, 81)` on `pcoBoundedCell80` while enforcing zero `nuw`/`nsw`/`range` on `effects constant_time`.
   - **W11 (`--lto=thin`):** Wired `--lto=thin` (`optFlags` bit `32768`) to LLVM 23 `thinlto-pre-link<O2/O3>` PassBuilder pipeline.
   - **W12 (`--pgo-gen` / `--pgo-use`):** Wired `--pgo-gen` (`optFlags` bit `65536`) to `pgo-instr-gen,instrprof,default<O2/O3>` and auto-linked `libclang_rt.profile_osx.a` (macOS) / `-fprofile-instr-generate` (Linux), emitting real `__profc_` / `__llvm_profile` symbols.
   - **W13 (Pre-LLVM E-Graph Algebraic Folding):** Added `LlvmPco.tryFoldEgraphIdentity` (`x +% 0 -> x`, `x ^ 0 -> x`, `x ^ x -> 0`, `x & x -> x`, `x | 0 -> x`, CT-6 disabled) eliminating redundant `xor i64` before LLVM IR emission.
   - **W14 (`--fast` Single-Pass Dev Backend):** Wired `--fast` (`optFlags` bit `262144`) to bypass PassBuilder optimization passes for fast `-O0` dev iteration.

5. **Cross-Module `proven mod` Trust-Boundary Soundness Fix (`compiler/verify/trust_boundary.al`):**
   - Added `proven mod compiler.verify.trust_boundary` (`152`L, `0` lint, `1/1` test PASS) enforcing that no `proven mod` directly imports a non-`proven` module during `al verify`, flipping `proven_imports_unproved.al` to `[XPASS-FIXED]` (`rc=4`) and promoting `5` additional compiler modules (`ownership_env`, `c11_rt`, `llvm_rt_hdr`, `llvm_obj_render`, `llvm_render_names`) to `proven mod`.

6. **Full 13-Step `scripts/gate.sh` Verified (`0` failures):**
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256` (`191888932fb1...`), passed 3-Compiler Wheeler `ddc` (`/usr/bin/clang`, Homebrew `clang`, `gcc-16`, Stage-2 `al` bit-identical `83fc2ad81d41...`), `lint` (`675/675` files `0` violations, all `<= 500`L), `selfhost` (`167` modules, `334` RUP proofs, `0` errors), `tests` (`576/576` PASS + `combinatorics_opt` registered), `conformance` (`21/21`), `cache` (`11/11`), `examples` (`16/16` including all AppKit/Metal UI apps), `devtools` (`18/18`), `soundness` (`135/135` + `proven_imports_unproved` XPASS-FIXED), and `pco` (`21/21` mandatory PASS, `13/14` GREEN-DONE + `BoundedModQ__init_1` returning `%al_reg1`).
