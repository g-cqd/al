---
id: J-058
date: 2026-12-23
title: "Phase 46 — Adversarial Audit Fortress: 15 Soundness Fixes (6 P0, 6 P1, 3 P2), 14 New Negative Fixtures (159..172) & Opposite-Behavior Regression Suite"
kind: milestone
phase: P15
status: shipped
commits: ca0bcab3
studies: S-01, S-06, S-08, S-10, S-21
summary: "Fixed all 15 adversarial audit findings (nested manual Eq/Hash, switch/else-if/defer/for/inferred/Span Sendable, extend-Actor, CT-6 secret Eq, payload RawRep, CaseIterable comments) and locked 14 negative fixtures (197/197 soundness)!"
---

## Summary of Phase 46

Driven by an independent adversarial audit of Phases 40–45 (`thread-13`), fixed all **15 live-reproduced bugs (6 P0, 6 P1, 3 P2)** plus **1 false positive** and locked **14 new negative soundness fixtures (`159..172`, `197/197` soundness `0` XFAIL)** alongside positive opposite-behavior suite `sh56_phase46_adversarial_fortress.al` and DevTools E2E **`#44`**:

1. **P0 Critical Soundness & Correctness Fixes:**
   - **P0-1 (`symbols_proto.al`, `symbols_overload.al`):** Disqualified structs with manual `operator fun ==` or manual `fun hash(into:)` (inline or in `extend S`) from `Wire.symPodEqHashBit()` so outer structs (`OuterCustom`) NEVER bypass inner manual `==`/`hash` via raw bitwise POD XOR/hashing.
   - **P0-2 & P0-3 (`sendable_check.al`, `actor_proto_check.al`):** Closed all 10 `SendableCheck` bypasses: `switch` arms (inside & outside `async let`), `else if` chains, `defer`, `let _ = TaskGroup.run(...)`, `for` range/condition headers, unannotated function-call returns (`let h = makeHandle(x)` / `let p = getPtr(x)`), `.rawPtr` / `as *T` locals, and borrowed `Span<T>` locals captured in `async let` (`reject/159..164`, `172`).
   - **P0-4 (`wire.al`, `symbols_query.al`, `checker.al`, `actor_proto_check.al`):** Stamped `Wire.symActorTypeBit()` (bit `55`) on actors so `extend Actor` methods, actor `init(...)` parameters, and actor non-`private` stored fields all enforce `Sendable` isolation (`reject/165`, `171`).
   - **P0-5 (`symbols_proto.al`):** Made `~Sendable` sticky via bitmask so contradictory `struct Confused: ~Sendable, Sendable` always fails closed (`reject/166`).
   - **P0-6 (`value_derive_synth.al`, `actor_proto_check.al`):** Extended CT-6 firewall to reject explicit `struct SecretKey: Equatable, Hashable { pub let key: secret u64 }` without a manual `constant_time` implementation (`reject/167`).

2. **P1 & P2 Hardening & Precision Fixes:**
   - **P1-1 (`synth_core.al`, `al_pure_derive.al`, `style_linter.al`):** Closed `/* c */ @derive(Equatable)` bypass (`reject/168`) and added `Sendable`/`Identifiable` to `AlStyleLinter` rule `18`.
   - **P1-2 (`parse_protocol.al`):** Rejected retired `: mut T` / `: move T` inside `protocol` requirement signatures (`reject/169`).
   - **P1-3 & P1-4 (`attr_synth.al`, `actor_proto_check.al`):** Made `AttrSynth.collectEnumCases` line-oriented & comment-safe (`/// In case red`) and rejected payload enums conforming to `RawRepresentable`/`CaseIterable` (`reject/170`).
   - **P1-5 (`reflect_traits.al`):** Added bounded recursive field resolution (`depth <= 6`) so `#assert(reflect.isSendable(OuterNoSend))` and `#assert(reflect.isEquatable(OuterPod))` match `SemaProto` recursively.
   - **P1-6 (`sendable_check.al`):** Tracked inner `let`/`var` bindings in `scanClosureTokens` to eliminate false positives on shadowed names inside `TaskGroup.run`.
   - **P2-1..P2-3 (`symbols_proto.al`, `llvm_computed.al`, `attr_synth.al`, `value_derive_synth.al`, `lint_checks.al`):** Disabled opportunistic `t.id()` on `linear struct` (via `Wire.symIdentifiableBit()`), fixed no-space `:Equatable`/`:CaseIterable` pre-scans, and tightened `LintChecks.isAllowedMacroDerive` to exact `b"Observable"` comparison.
