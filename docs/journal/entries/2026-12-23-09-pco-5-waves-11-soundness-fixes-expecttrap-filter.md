---
id: J-030
date: 2026-12-23
title: "Phase 20 — 5 PCO Optimization Waves (W1/W2/W3/W6/W8), 11 Verifier Soundness Fixes, expectTrap & al test --filter (568/568 PASS)"
kind: milestone
phase: P15
status: shipped
commits: 4314783a
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped 5 PCO waves (W1 nuw, W2 memory/willreturn, W3 high-water bounds, W6 preserve_most+dead_strip, W8 Barrett div), closed 11 verifier soundness gaps, added expectTrap & --filter, and passed all 13 gates + 3-Compiler Wheeler DDC."
---

## Summary of Phase 20

1. **5 of 9 Proof-Carrying Optimization Waves (`[GREEN-DONE]` in `scripts/test_pco_redtdd.sh`, `10/10` mandatory gates PASS):**
   - Added pure `proven mod compiler.emit.llvm_pco` (`370` lines, `0` lint, `1/1` test PASS) shared by both the `LLVMBuild*` C-API backend and `LlvmRender` textual IR serializer.
   - **W1 (`add nuw` + `CT-6` Firewall):** Emits `LLVMBuildNUWAdd` / `add nuw` on proven non-wrapping unsigned `+` (`LlvmBuilder.binopNuw`, `LlvmExprEmit2.tryEmitPcoBinOp`, `LlvmRender.renderBinaryOrCmp`) while strictly refusing `nuw`/`nsw` inside `effects constant_time` (`bst[81] != 0`) and on wrapping `+%`.
   - **W2 (`willreturn` + `nosync` + `memory(none)` / `memory(read)`):** Fixed a pre-existing `Wire.funDivFlag()` bit-9 collision (`512` collided with `hasSpec = 512`, moving `funDivFlag` to bit 11 = `2048`), classified function memory effects (`LlvmPco.analyzeFnMemClass` / `analyzeBinMemClass`), and emitted `willreturn nosync memory(none)` for pure scalar functions and `memory(read)` (`0x555`, LLVM 18–23 portable) + `readonly`/`captures(none)`/`nocapture` for pointer parameters.
   - **W3 (Intra-Block High-Water Bounds Coalescing):** Coalesces repeated constant-index `Span` accesses sharing an SSA length origin within a straight-line basic-block segment into a single hoisted `K_max < len` trap guard (`pcoHighWaterRead5`: `5` checks -> `1` `cmp x1, #0x17; b.lo brk`), verified live with `expectTrap`.
   - **W6 (`preserve_mostcc` Cold Outlining + Dead-Code Stripping):** Tagged `@UnsafeRawBuffer__trap` and its calls with `preserve_mostcc` (`CallConv 14`, non-WASM targets only), added `-dead_strip` on macOS `/usr/bin/ld` and `-Wl,--gc-sections` on Linux `clang`.
   - **W8 (Self-Certified Narrow-Domain Barrett Division):** Recorded `requires param <= K` upper bounds (`K <= 1024`) in `LlvmSpecGuard` (`bst[200..208]`) and lowered proven unsigned `x / d` via exhaustively self-certified `(x * m) >> s` (`pcoSudokuRow`: `[0, 80] / 9` -> `mov w8, #57; mul; lsr #9`, `0` `udiv`).

2. **11 of 14 Verifier Soundness Gaps Closed (`compiler/verify/spec_safety.al`, `[XPASS-FIXED]`):**
   - Added pure `proven mod compiler.verify.spec_safety` (`447` lines, `0` lint, `1/1` test PASS) alongside type-width & wraparound tracking in `SpecEnv` and `SpecEval`, closing gaps `#01`, `#02`, `#04`, `#13`, `#14`, `#16`, `#22`, `#23`, `#24`, `#28`, and `#33` (`u8`/`u64`/`i64` wraparound, `i64.min` abs overflow, 1-level interprocedural callee return summary, unguarded div-by-zero, loop unroll cap `16 -> 64`, call-site `requires`, `for ... invariant` parsing and entry check, constant `Span<T>(stack: N)` OOB, and unguarded `usize` subtraction).
   - Zero regressions across all `165` compiler modules (`3,290` funs, `332` RUP-certified proofs, `0` errors), `std/`, and `examples/`.

3. **First-Class `expectTrap { ... }` & `al test --filter <pat>`:**
   - Implemented `expectTrap { ... }` in `AstStmtParser`, `LlvmStmtCf`, `LlvmAstStmt`, `PureCapiSynth`, and `PureCapiRt` via isolated `fork()` + `_exit(0)` + `waitpid()` child execution (`0xFFFF_FF9B..9D`), verified on OOB `Span` traps and explicit traps (with regression test in `compiler/tests/sh22_test_assertions.al`).
   - Wired pure zero-unsafe `al test --filter <pat>` (`PureDevTools.packFilterWords` + `LlvmBinPack.testMatchesFilter`) and registered `10` new test modules (`spec_safety`, `llvm_pco`, `proof_opt`, `pco_lower`, `proof_abi`, `batch_lookup`, `eytzinger`, `niche_pack`, `log_scan`, `dev_watch`) in `al_tests/run_all.sh`.

4. **Full 13-Step `scripts/gate.sh` Verified (`0` failures):**
   - `bootstrap` & 3-Compiler Wheeler `ddc` (`/usr/bin/clang`, Homebrew `clang`, `gcc-16`, Stage-2 `al` all bit-identical SHA-256 `ab020392fce0...`), regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256` (`654034f40cd8...`), `lint` (`666 / 666` files at `0` violations), `tests` (`568 / 568` PASS), `conformance` (`21 / 21`), `cache` (`11 / 11`), `examples` (`16 / 16`), `devtools` (`17 / 17`), `soundness` (`124 / 124` PASS + `11` XPASS-FIXED), and `pco` (`10 / 10` mandatory PASS, `5 / 9` waves GREEN-DONE).
