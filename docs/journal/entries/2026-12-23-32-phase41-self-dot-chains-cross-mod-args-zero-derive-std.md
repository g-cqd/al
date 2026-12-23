---
id: J-053
date: 2026-12-23
title: "Phase 41 — Self.<static> Receiver Chains, Cross-Module Binary & Call-Arg Dot-Shorthand, Nominal IR ==/!=, Comment-Safe OptionSet & Zero Legacy Value/Enum @derive in std/"
kind: milestone
phase: P15
status: shipped
commits: 089d148a
studies: S-01, S-06, S-08, S-10, S-21
summary: "Unlocked Self.<static> chains, cross-module binary & call-argument dot-shorthand, zero-cost LlvmOp/LlvmTy ==/!=, chained struct computed props, comment-safe OptionSet synthesis, and 0 legacy @derive in std/!"
---

## Summary of Phase 41

1. **`Self.<static>` / `Self(...)` Chains & Chained Struct Computed Properties (`compiler/emit/{llvm_expr_p1,llvm_expr_p2}.al`):**
   - Resolved `Self` via `LlvmExprP1.resolveSelfType` across `inferMemberBasePrefix`, `inferCallOwnerPrefix`, `inferCallOwner`, `resolveEnumCaseRecvOwner`, and `resolveConstRecvOwner`, unlocking `Self.none.isEmpty()`, `Self.tls.isSingleBit`, `Self.tls.union(.audit).contains(.tls)`, and `Self(rawValue: 3) == Self.tls.union(.audit)`.
   - Extended `LlvmExprP1.inferExprOwnerPrefix` (`AstKind.member()`) to also inspect static and instance computed getters (`LlvmComputedOps.getterSymbol`), unlocking chained struct-returning computed properties (`box.spanRange.isEmpty`, `box.spanRange.count`).

2. **Cross-Module Binary Peer & Call-Argument Dot-Shorthand + 64-Bit Prefix Dispatch (`compiler/emit/{llvm_computed,llvm_builder_core,llvm_expr_p1,llvm_expr_p2,llvm_expr_p5,llvm_expr_emit2,llvm_lower_expr}.al`, `compiler/sema/{symbols_defaults,symbols_overload,symbols_proto,symbols}.al`):**
   - Added 64-bit `expectedOwnerPrefix` (`bst[239..240]`) fallback alongside same-file `bst[21]` so cross-module dot-shorthand works uniformly in:
     - Binary comparisons (`==`, `!=`, `<`, `<=`, `>`, `>=`): `Meters.zero == .zero`, `Meters(value: 0) == .zero`, `Meters.zero.toMillimeters() == .zero` (even when `Millimeters` is never named in the caller file!), `PortNumber.http < .https`.
     - Cross-module function calls: `LlvmOp.isCmp(.icmpEqOp)`, `LlvmTy.isFloat(.f64Ty)` (via `SemaTable.paramEnumPrefixKey` packed prefix hash!).
   - Added `SemaTable.opMethodHashFromPrefix` + `LlvmComputedOps.emitHashedStructOp` so struct binary operators dispatch cleanly on cross-module returned structs with zero local type tokens.

3. **Zero-Cost Nominal IR Equality (`LlvmTy` / `LlvmOp`) & Comment-Safe `AttrSynth` (`compiler/emit/{llvm_lvar,llvm_ast_assign,llvm_computed,llvm_ir_ty,attr_synth}.al`):**
   - Bound owner tokens for `LlvmTy`/`LlvmOp`/`LlvmVal` parameters and locals, added `LlvmTy.f64Ty` and `LlvmOp.icmpNeOp`, and lowered `LlvmOp`/`LlvmTy` `==`/`!=` directly to native `extractvalue` + `icmp eq/ne` (`o == .addOp`, `LlvmOp.icmpEqOp != .icmpNeOp`, `ty == .i32Ty`).
   - Fixed `AttrSynth.bodyContainsMethod` to skip `//` line comments and match `fun isEmpty(` / `var isEmpty:` so docstrings mentioning `` `isEmpty` `` never suppress `OptionSet` method synthesis.

4. **Zero Legacy Value/Enum `@derive` Across the Entire `std/` (`de61ca1e`):**
   - Migrated the final 4 `std/` files (`std/encoding/json/schema.al`, `std/http/h2/h2_frames.al`, `std/compiler/proof_opt.al`, `std/process/types.al`) from `@derive(OptionSet)` / `@derive(CaseIterable)` to direct zero-`@derive` protocol conformances (`OptionSet`, `CaseIterable`, `RawRepresentable`, `Equatable`, `Hashable`) and locked the invariant (`0` hits) in DevTools E2E **`#39`** alongside `compiler/tests/sh51_phase41_self_dot_chains_and_ir_eq.al`.
