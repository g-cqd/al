---
id: J-052
date: 2026-12-23
title: "Phase 40 — Zero-@derive CaseIterable/RawRepresentable/OptionSet Protocol Synthesis, Nominal IR Computed Properties, std/ Property & Protocol Adoption & Sub-2-Minute Full 14-Step Gate"
kind: milestone
phase: P15
status: shipped
commits: bb497a82
studies: S-01, S-06, S-08, S-10, S-21
summary: "Auto-synthesized CaseIterable/RawRepresentable/OptionSet without @derive, enabled LlvmTy/LlvmOp computed props, adopted auto-Equatable & props across 12 std/ files, and cut devtools 3.9x for a sub-2-minute gate!"
---

## Summary of Phase 40

1. **Full Protocol-Driven Auto-Synthesis Without `@derive` (`compiler/emit/attr_synth.al`, `compiler/driver/al_pure_derive.al`):**
   - Extended `AttrSynth` so Swift-style protocol conformances auto-synthesize directly without `@derive(...)`:
     - `enum E: CaseIterable` -> `caseCount() -> usize` + `caseAt(_ index: usize) -> E`
     - `enum E: RawRepresentable` -> `rawValue() -> u32` + `fromRawValue(_ raw: u32) -> E`
     - `struct F: OptionSet` -> `isEmpty()`, `contains`, `union`, `intersection` (respecting any custom user overrides!)
   - Fixed `ReflectTypes.extractFieldIdent` (`compiler/verify/reflect_types.al`) so `reflect.fieldCount(T)` / `reflect.fieldName(T, i)` inspect stored instance fields only and exclude computed properties (`var x: T { ... }`).

2. **Computed Properties on Nominal IR Types (`compiler/emit/{llvm_lvar,llvm_expr_p1,llvm_ir_ty}.al`):**
   - Resolved `self` receiver types for built-in nominal IR structs (`LlvmTy`/`LlvmOp`/`LlvmVal`) in `LlvmLvar.resolveSelfTypeForOwner` and routed computed property lookups through `LlvmExprP1.nominalIrOwnerPrefix`, enabling live `op.isComparison`, `ty.bitWidth`, `ty.isSpanType`, `ty.isFloatType`, and `ty.isSignedType` alongside `.addOp` / `.icmpEqOp` / `.i32Ty` dot-shorthand.
   - Locked E2E in `compiler/tests/sh50_phase40_proto_synthesis_and_props.al` and DevTools E2E **`#38`**.

3. **`std/` Computed Property, `static let` Dot-Shorthand, Auto-Protocol & `BidirectionalCollection` Adoption (`713422be`):**
   - Migrated 12 `std/` structs (`units`, `date`, `niche_pack`, `proof_opt`, `utf8_decoder`, `input`, `object_pool`, `virtual_window`) to zero-`@derive` auto-synthesized `Equatable`/`Hashable` (zero `@derive(Equatable, Hashable)` left in `std/`!).
   - Added O(1) computed properties and `pub static let` dot-shorthand constants across `BumpArena`, `RegionSlab`, `ObjectHandle`, `BoundedModQ`, `Units`, `CivilDate`, and `VisibleRange`, plus `BidirectionalCollection` (`first()`/`last()`) on `Array<T>` and `Deque<T>`.

4. **Sub-2-Minute Full 14-Step `scripts/gate.sh` (`bcf8b123`):**
   - Parallelized all 38 DevTools E2E checks + exact 1:1 disjoint 95-shard `std/` doctest verification inside `scripts/test_devtools_e2e.sh` (`AL_DEVTOOLS_JOBS=6` default), cutting `devtools` **`3.90×` (`48.38s → 12.42s`)** and pushing the entire 14-step `scripts/gate.sh` (including 3-Compiler Wheeler DDC, 716 `al_tests`, 178 soundness, 38 DevTools, and all `--strict` PCO/CompCert/Blood/Phase31/Diff gates) **under 2 minutes**!
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256` and verified all 14 steps of `scripts/gate.sh`.
