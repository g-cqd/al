---
id: J-054
date: 2026-12-23
title: "Phase 42 — Opportunistic Inferred Conformances (Equatable, Hashable, Identifiable, Sendable), Branchless POD Equality, Manual Override Precedence & Enforced Protocol-vs-Macro Governance"
kind: milestone
phase: P15
status: shipped
commits: 47253056
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped opportunistic Equatable (branchless xor/or POD IR), Hashable (inline register hashing), Identifiable (0-call .id()), Sendable + reflect.is* with CT-6 firewall, manual overrides, and style rule 18!"
---

## Summary of Phase 42

1. **Opportunistic Compiler-Inferred Conformances & ABI Metadata (`compiler/abi/wire.al`, `compiler/sema/{symbols_proto,symbols_index,symbols_query,symbols}.al`):**
   - Stamped 3 zero-overhead structural trait bits into `SemaTable` word 9 for every struct:
     - `Wire.symPodEqHashBit()` (bit 61): non-`linear`, non-`local`, non-generic, non-`secret`, `1..8` integer/bool/unit-enum POD words.
     - `Wire.symSendableBit()` (bit 62): non-`linear`, non-`local`, free of raw `*T` pointers and borrowed `Span<T>`.
     - `Wire.symIdentifiableBit()` (bit 63): struct declaring a stored `id` field.
   - **Manual conformance ALWAYS wins:** any explicit `operator fun ==`, `fun hash(into:)`, `fun id()`, `: Sendable`, or `~Sendable` takes strict precedence over opportunistic inference.

2. **Real Silicon Optimizations Unlocked by Opportunistic Inference (`compiler/emit/{llvm_computed,llvm_expr_p2,llvm_lower_call}.al`):**
   - **Branchless Word-Wise POD `Equatable`:** When `a == b` / `a != b` is emitted on a POD struct with no custom `operator ==`, the compiler emits inline branchless `(l[0] ^ r[0]) | ... | (l[W-1] ^ r[W-1]) == 0` directly in SSA registers (**0 branches, 0 function calls, 0 stack spills, `memory(none)`**).
   - **Inline Register `Hashable`:** `p.hash(into: &h)` on an eligible POD struct hashes each `i64` word directly from registers via `Hasher.combineU64` (**0 extra generated functions, 0 512B `%al_obj` spills**).
   - **Zero-Call `Identifiable`:** `entity.id()` on a struct with a stored `id` field (and no custom `fun id()`) extracts `entity.id` directly in 1 instruction.
   - **CT-6 Security Firewall:** Any struct with a `secret` field is disqualified from opportunistic `Equatable`/`Hashable` and rejected at compile time unless an explicit `constant_time` implementation is provided.

3. **Compile-Time Reflection & Enforced Protocol-vs-Macro Governance (`compiler/verify/{reflect_traits,reflect_types}.al`, `compiler/lint/{style_directives,style_linter,al_style_io}.al`):**
   - Shipped `proven mod compiler.verify.reflect_traits` adding `#assert(reflect.isSendable(T))`, `#assert(reflect.isEquatable(T))`, `#assert(reflect.isHashable(T))`, and `#assert(reflect.isIdentifiable(T))` across both local and cross-module types (enforcing CT-6 `secret` and `*T`/`Span<T>`/`linear` firewalls).
   - Added enforced `AlStyleLinter` rule code **`18` (`redundant_protocol_derive`)** flagging `@derive(Equatable|Hashable|CaseIterable|RawRepresentable|OptionSet)` while permitting true layout/wire-format/AST macros (`@derive(Codable, Observable)`), with explicit `// style: disable-next-line redundant_protocol_derive -- <reason>` escape hatch for backward-compatibility fixtures.
   - Locked E2E in `compiler/tests/sh52_phase42_opportunistic_conformances.al` and DevTools E2E **`#40`** (including live LLVM IR branchless `xor`/`or` proof, CT-6 negative rejection, and style rule `18`).
