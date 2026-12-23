---
id: J-049
date: 2026-12-23
title: "Phase 37 — Tier-2 Structural reflect.{fields,cases} Macros, Cross-Module any Protocol, SpanOps Combinators, Multi-Hop CrossCaps & effects div Bit-Collision Fix"
kind: milestone
phase: P15
status: shipped
commits: d86cfd8c
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped Tier-2 reflect.{fields,cases} in #macro, cross-module any Protocol, SpanOps combinators, 467/467 std/ multi-hop CrossCaps, Wire.funDivFlag vs funConstFlag fix, Benchmarks/cross_lang/bench.al io.stdio fix, and release packaging."
---

## Summary of Phase 37 (Frontiers 1–5)

1. **Frontier 1 — Tier-2 Structural Reflection Inside `#macro(...)` (`compiler/emit/macro_reflect.al` + `proc_macro_synth.al`):**
   - Added `proven mod compiler.emit.macro_reflect` (`278`L, `0` lint) and wired `Code.repeat(reflect.fields(T), "...")` and `Code.repeat(reflect.cases(E), "...")` (`#field`, `#fieldType`, `#case`, `#i`, `#param`) into `ProcMacroSynth.expandSourceInUniverse(...)`, enabling pure-`al` user-written `@derive`-style codegen over local and imported structs/enums.

2. **Frontiers 2 & 3 — Cross-Module `any Protocol` Existentials & Zero-Alloc `SpanOps` Combinators (`compiler/emit/existential_synth.al` + `std/core/functional.al`):**
   - Upgraded `ExistentialSynth` to `expandSourceInUniverse(...)` with deduplicated cross-module conformer discovery (so protocols declared in `std/` can be implemented in user modules and dispatched via zero-vtable `any Protocol`) and fixed doctest expansion ordering (`DocTestExtract` before `ExistentialSynth` in `al_pure_derive.al`) so `/// ```al` doctests can use `any Protocol`, closures, and `#macro(...)`.
   - Shipped **`proven mod al.std.core.functional`** (`111`L, `0` lint, `1/1` test, `1/1` doctest): `IntTransform`, `IntPredicate`, `AffineTransform`, `ThresholdPredicate`, and zero-alloc `SpanOps.{mapInPlace,mapSum,countWhere,filterInto}`.

3. **Frontier 4 — Multi-Hop Cross-Module `effects io.*` Fixed-Point + 100% `std/` Compliance (`compiler/verify/cross_caps.al`, `95342197`):**
   - Upgraded `CrossCaps` to an iterative fixed-point transitive closure over the entire `--auto` module graph (`A -> B -> C` across arbitrary depth) and locked reject fixture `#153` (`fixtures/verify/reject/153_cross_module_multihop_io.al`).
   - Annotated transitive `effects io.*` across all 18 remaining downstream `std/` modules (`95342197`) and `Benchmarks/cross_lang/bench.al` (`io.stdio`), bringing **every single file in `std/` (`468/468`) to `0` `al verify --auto` errors!**

4. **Critical Bit-Collision Bug Fix (`compiler/abi/wire.al` + `parse_mod_members.al`):**
   - Fixed a latent AST `aux` bit collision where `Wire.funDivFlag()` (`2048` / `0x800`) collided with `ConstCheck`'s `static let` constant bit (`0x800`), moving `Wire.funDivFlag()` to bit 16 (`0x10000`) and naming `Wire.funConstFlag()` (`0x800`) with a compile-time disjointness unit test.
   - Locked E2E in `compiler/tests/sh48_phase37_tier2_meta_closures_xmod_any.al` (`178/178` soundness PASS, `35/35` DevTools E2E PASS), regenerated `seed/al_seed.c.gz` (`203` compiler modules), and verified 3-Compiler Wheeler DDC + all 14 steps of `scripts/gate.sh`.
