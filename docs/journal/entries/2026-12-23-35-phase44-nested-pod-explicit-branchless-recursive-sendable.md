---
id: J-056
date: 2026-12-23
title: "Phase 44 — Recursive Nested POD Branchless Eq/Hash, Explicit : Equatable POD 0-Call Fast Path, Recursive Sendable & Legacy CPUBlur Removal"
kind: milestone
phase: P15
status: shipped
commits: 43149273
studies: S-01, S-06, S-08, S-10, S-21
summary: "Extended branchless POD Eq/Hash & Sendable recursively to nested structs, gave explicit : Equatable/: Hashable POD structs the 0-call branchless fast path while preserving manual overrides, and removed legacy u64 CPUBlur wrappers!"
---

## Summary of Phase 44

1. **Recursive Nested POD & Recursive `Sendable` Propagation (`compiler/sema/{symbols_proto,symbols_index}.al`):**
   - Extended `SemaProto.updateFieldTraitFlags` to inspect nested user-struct fields (`fty == SemaTy.typeUser()`) via `SemaTable` word 9 (`Wire.symPodEqHashBit()` and `Wire.symSendableBit()`).
   - Nested POD structs (`Box2D { origin: Vec2, extent: Vec2 }`, up to 8 flattened `i64` words) automatically earn `Wire.symPodEqHashBit()`, compiling `b1 == b2` to **0-call branchless `xor`/`or`/`icmp eq` IR** and `b1.hash(into: &h)` to **inline register `Hasher.combineU64`**.
   - Structs wrapping a non-`Sendable` inner struct (`OuterFrame { cursor: InnerCursor }` where `InnerCursor` holds `*u8`) automatically become non-`Sendable` and are rejected across `async let` / `TaskGroup.run` boundaries (`fixtures/verify/reject/156_sendable_nested_non_sendable.al`, **`181/181` soundness, `0` XFAIL**).

2. **Zero-Call Branchless Fast Path for Explicit `: Equatable, Hashable` POD Structs (`compiler/abi/wire.al`, `compiler/emit/{value_derive_synth,llvm_computed}.al`, `compiler/sema/{symbols_proto,symbols_overload,symbols_query,symbols}.al`):**
   - Stamped `Wire.symSynthEqBit()` (bit `53`) and `Wire.symSynthHashBit()` (bit `54`) on `ValueDeriveSynth`-generated `operator ==` and `hash(into:)` methods.
   - `LlvmComputedOps.tryEmitOpportunisticPodEq` and `classifyOpportunisticCall` now fire the 0-call branchless `xor`/`or` and inline register `Hasher.combineU64` fast paths on BOTH opportunistic POD structs AND explicit `: Equatable, Hashable` POD structs, while strictly preserving manual `operator fun ==` / `fun hash(into:)` overrides!
   - Locked E2E in `compiler/tests/sh54_phase44_nested_pod_and_explicit_branchless.al` and DevTools E2E **`#42`** (live LLVM IR proof of 0 calls + `xor i64` on both nested `Box2D` and explicit `ExplicitPod`).

3. **Legacy `std/graphics/render/cpu_blur.al` `u64` Wrapper Eradication:**
   - Upgraded `std/graphics/render/cpu_backdrop.al` to call `CPUBlur.{boxBlurHPixels,boxBlurVPixels,preShadePixels}` directly with typed `*u32` / `inout *u32` pointers and deleted the 3 legacy `u64` handle wrappers (`boxBlurH`, `boxBlurV`, `preShade`) from `cpu_blur.al`.
