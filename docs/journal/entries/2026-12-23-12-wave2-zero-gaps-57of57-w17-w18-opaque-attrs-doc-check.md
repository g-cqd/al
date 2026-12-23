---
id: J-033
date: 2026-12-23
title: "Phase 23 — ALL 20/20 Wave-2 Red-Team Soundness Gaps Closed (57/57 Total, 0 XFAIL), 18/18 PCO+Theory Waves (W17 Hensel + W18 ASCII Bitset), Opaque Returns, @CaseIterable/@OptionSet & al doc --check"
kind: milestone
phase: P15
status: shipped
commits: fd98ca77
studies: S-01, S-06, S-08, S-10, S-21
summary: "Closed ALL 20/20 Wave-2 soundness gaps (57/57 total, 0 XFAIL) incl. T4c/T2a miscompiles, shipped W17 Hensel & W18 ASCII bitset (18/18 GREEN), -> some Protocol, @CaseIterable/@OptionSet & al doc --check."
---

## Summary of Phase 23

1. **ALL `20 / 20` Wave-2 Adversarial Soundness Gaps Closed (`57 / 57` Total Discovered Gaps Closed, `0` XFAIL):**
   - **P0 Live Miscompilations (`#38` T4c pow2 & `#39` T2a Galois):** Added constant-expression boolean predicate evaluation (`SpecSafetyExt.evalConstBoolPred` handling `&&`, `&`, `-%`, `*`, `<`, `<=`, `>`, `>=`, `==`, `!=`) at call-site `requires` verification AND emitted mandatory runtime trap guards in `LlvmSpecGuard.emitOneAtom` whenever `T4c`, `T2a`, or `U5` algebraic preconditions are assumed.
   - **P0 Security, Effect & Ownership Bypasses (`#40`, `#41`, `#53`–`#56`):**
     - `#40`: Audited Phase 22 `switch` `case` `if`-guard expressions in `SemAstAudit.auditSwitchIfc` for `secret` taint.
     - `#41`: Extended `UnsafeEffectAudit` to reject raw-memory `UnsafeRawBuffer.loadU8/storeU8/loadU64/storeU64` inside `unsafe { ... }` blocks (including macro-expanded ones) when `spec { effects ... }` omits `unsafe`.
     - `#53` & `#54`: Parsed leading `consuming` parameter mode (`consuming _ h: Handle`) into `Wire.paramOwnedFlag()` in `AstModFn.parseOneParameter`, activating both linear double-consume via `defer` and linear leak on `throw` detection.
     - `#55`: Recorded `enum` associated-value payload type token in `AstModMembers.parseEnumCase` and rejected `local struct` payloads in `OwnershipLinear.checkEnumLocalPayloads`.
     - `#56`: Walked `AstKind.deferStatement()` (`case 23`) in `SelfHostCheckWalk.checkStatementWalk` so `Span<T>(heap: ...)` inside `defer` is rejected under `effects no_alloc`.
   - **P1 Arithmetic, Poison, Bounds, Aliasing & Comptime (`#42`–`#52`, `#57`):**
     - Added pure `proven mod compiler.verify.spec_safety_ext` (`405`L, `0` lint, `1/1` PASS) + narrow integer wrap widening (`u16`, `i8`, `u32`, `i16`, `i32` in `SpecEnv.evalWrapOverflow` / `SpecEval.tryWrapOrMask`), signed `i64.min / -1` overflow rejection, shift-amount `>= 64` and negative signed-to-unsigned cast poison detection (`op == 90 || op == 91`), unbounded checked `+`/`-`/`*` rejection, dynamic unbounded `xs[i]` rejection, inverted constant slice `xs[hi..lo]` rejection, overlapping mutable sub-span `inout` alias detection, and comptime zero-divisor rejection (`ConstCheck.isConstZeroDiv`).
   - Also fixed `OwnershipStmts` to bind `defer { err in ... }` inside `proven mod` scopes.

2. **All `18 / 18` PCO + Phase-2 Theory Waves Now `[GREEN-DONE]` (`W17` Hensel + `W18` 128-bit ASCII Bitset):**
   - **W17 (Theorem `U5` — Hensel 2-Adic Odd Divisibility):** Records `requires (d & 1) == 1` in `LlvmSpecGuard`, hoists the 5-step Newton-Hensel modular inverse `dInv` and `qMax = u64.max / d` to function entry, and lowers `(x % d) == 0` / `!= 0` to `(x *% dInv) <= qMax` (`0` `urem`).
   - **W18 (Theorem `T3` — 128-Bit ASCII Bitset Predicate):** Lowers pure `||` chains of `>= 4` ASCII literal equality checks (`b == c0 || b == c1 || ...`) into a 2-word branchless `(maskLo, maskHi)` bitset lookup (`2` `icmp` ops, `LlvmPcoMonoid.tryLowerAsciiBitsetFromLvar`).

3. **Language Parity & Ecosystem CLI (`compiler/emit/attr_synth.al`, `compiler/tests/sh36_opaque_caseiterable_optionset.al`):**
   - **Opaque Return Types (`-> some Protocol`):** Infers concrete return struct type in `SemaProto.inferOpaqueReturnToken` / `SemaOverload.stampRetOwnerTok` / `LlvmObjOps.compactReturnTyForFn` / `LlvmAstAssign.resolveFnCallRetOwner`, statically dispatching protocol methods (`p.score()`).
   - **`@CaseIterable` & `@OptionSet` Auto-Synthesis (`proven mod compiler.emit.attr_synth`, `228`L, `0` lint, `1/1` PASS):** Synthesizes `caseCount()`/`caseAt(_:)` for `@CaseIterable` enums and `isEmpty()`/`contains`/`union`/`intersection` for `@OptionSet` structs.
   - **CLI & Doc Link Verification:** Implemented `al doc --check` validating `[[Symbol]]` cross-references (`rc=4` on broken links) plus `--debug`/`-g`, `--min-os`, `--no-proof-cache`, `--all-targets`, and `--sanitize`.

4. **Full 14-Step `scripts/gate.sh` Verified (`0` failures):**
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256` (`82643a35eea2...`), passed 3-Compiler Wheeler `ddc` bit-identical (`e45d34e04ef7...` across `/usr/bin/clang`, Homebrew `clang`, `gcc-16`, and Stage-2 `al`), `lint` (`682/682` files `0` violations, all `<= 500`L), `selfhost` (`171` modules, `338` RUP proofs, `0` errors), `tests` (`584/584`), `conformance` (`21/21`), `cache` (`11/11`), `examples` (`16/16`), `devtools` (`20/20`), `soundness` (`150/150` + **20/20 Wave-2 XPASS-FIXED, 0 XFAIL**), `pco` (`30/30` mandatory, `14/14` locked GREEN `--strict`), and `theory` (`6/6` mandatory, **4/4 GREEN-DONE** `W15–W18`).
