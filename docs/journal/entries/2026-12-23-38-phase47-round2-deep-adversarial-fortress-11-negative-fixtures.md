---
id: J-059
date: 2026-12-23
title: "Phase 47 — Round-2 Deep Adversarial Fortress: Transitive Sendable, Return-Edge Escape, Mutable Var Race, Transitive POD Clear, Nested CT-6 & Hash/Eq Contract (11 Negative Fixtures 173..183)"
kind: milestone
phase: P15
status: shipped
commits: 4fe99aef
studies: S-01, S-06, S-08, S-10, S-21
summary: "Closed Round-2 adversarial findings: transitive Sendable, async let return escape & var races, nested concurrency & test checks, decl-order POD clear, nested CT-6 & manual-==/Hashable contract (208/208 soundness)!"
---

## Summary of Phase 47

Driven by Round-2 deep adversarial auditing (`thread-13`), hardened `al` against second-order concurrency, ABI, CT-6, and synthesis attacks — locking **11 new negative soundness fixtures (`reject/173..183`, `208/208` soundness `0` XFAIL)** plus `sh57_phase47_round2_fortress.al` and DevTools E2E **`#45`**:

1. **Second-Order `Sendable` Concurrency Hardening (`compiler/verify/{actor_proto_check,sendable_scan,sendable_check,checker}.al`):**
   - **Transitive binding propagation (`reject/173..175`):** Unannotated aliasing (`let a = ns`), ternaries (`cond ? ns1 : ns2`), struct field extraction (`let c = h.cursor`), `Span<T>`-returning calls (`SemaTable.isSpanSemaTy`), instance methods (`let ns = fac.make()`), and `Span<NoSend>` subscripts propagate non-`Sendable` status transitively.
   - **Return-edge escape & mutable `var` write races (`reject/176`, `181`):** `async let` rejects non-`Sendable` return types (`LocalTok`, `*T`, `Span<T>`) and rejects assigning to captured outer `var` bindings across thread boundaries.
   - **Nested concurrency, `test` blocks & RHS-before-shadow (`reject/177..180`):** Wired `SendableCheck.checkTest` into `SelfHostCheck`, scanned `TaskGroup.run` inside `async let`, scanned nested `async let` inside `TaskGroup.run`, and fixed `let ns = ns.x` in `TaskGroup.run` to check the RHS before shadowing `ns`.

2. **Transitive Declaration-Order POD Clear, Nested `id()`, Nested CT-6 & Hash/Eq Contract (`compiler/abi/wire.al`, `compiler/sema/symbols_traits.al`, `compiler/emit/{llvm_expr_p1,llvm_ast_assign,attr_synth}.al`, `compiler/verify/reflect_traits.al`):**
   - **Transitive POD invalidation (`symbols_traits.al`):** Registering a manual `operator fun ==` or `fun hash(into:)` in `extend CustomInner` transitively clears `Wire.symPodEqHashBit()` on any already-indexed outer struct (`OuterEarly`), eliminating stale declaration-order POD fast-path bugs.
   - **Nested `id()` field-owner propagation (`llvm_expr_p1.al`, `llvm_ast_assign.al`):** `let k = rec.id()` and `rec.id().lo` preserve nested struct `Key`'s owner prefix and exact field offsets.
   - **Recursive CT-6 `Wire.symHasSecretBit()` (bit `56`) & manual-`==`/auto-`Hashable` contract (`reject/182`, `183`):** Nested `secret` structs fail CT-6 on explicit `: Equatable`/`: Hashable`; manual `operator fun ==` with auto `: Hashable` (no manual `fun hash(into:)`) is rejected.
   - **Block-comment & explicit raw-value `AttrSynth` + single-line `ReflectTraits` (`sh57`):** Skips `/* ... */` multi-line block comments, honors explicit `case ok = 200` / `case notFound = 404` enum raw values, and clamps single-line struct types at `}`.
