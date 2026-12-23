---
id: J-046
date: 2026-12-23
title: "Phase 34 — Raw-String Formatter Fix, Extended Compile-Time Reflection (reflect.*), Tightened @budget & Non-Class Object Types (Box<T>, ObjectPool<T>)"
kind: milestone
phase: P15
status: shipped
commits: 4685a84e
studies: S-01, S-06, S-08, S-10, S-21
summary: "Fixed raw-string formatter, added reflect.{sizeOf,alignOf,hasField,caseCount,isLinear,isActor,isValueType}, caught Span(capacity:) in @budget, and shipped proven Box<T> & ObjectPool<T>."
---

## Summary of Phase 34A

1. **Raw-String Formatter Preservation (`compiler/lint/format_helpers.al`):**
   - Added `hasRawCloseAt` and `scanRawStringInline` to `FormatHelpers.scanNonCodeAt`, ensuring `al format -i` skips `#"..."#` / `##"..."##` raw string literals verbatim without injecting spaces after internal commas or mangling embedded JSON quotes.

2. **Extended Compile-Time Reflection (`compiler/verify/reflect_types.al` + `compiler/verify/comptime_reflect.al`):**
   - Added `proven mod compiler.verify.reflect_types` (`229`L, `0` lint, `1/1` PASS) and wired 7 new zero-cost compile-time `#assert(reflect.*)` predicates into `ComptimeReflect`:
     - `reflect.sizeOf(T)` and `reflect.alignOf(T)` (scalars, pointers `*T`, `Str`, `Span<T>`, and user `struct`/`packed struct` layouts),
     - `reflect.hasField(T, "name")` (structural field-presence verification),
     - `reflect.caseCount(E)` (compile-time enum variant count),
     - `reflect.isLinear(T)`, `reflect.isActor(T)`, and `reflect.isValueType(T)` (object-model classification).
   - Fixed paren-depth tracking in `ComptimeReflect.findCmpOp` so `<` / `>` inside generic arguments (such as `reflect.sizeOf(Span<u8>) == 16`) are never mistaken for comparison operators.

3. **Tightened `@budget(maxHeapAllocs)` (`compiler/verify/effect_caps.al`):**
   - Added `(capacity:` to `EffectCaps.isHeapAllocSite` so `@budget(maxHeapAllocs: 0)` catches `Span<T>(capacity: N)` heap allocations in addition to `(heap:`, `.allocate(`, and `.alloc(`.

4. **Deterministic Non-Class Object Types (`std/core/box.al`, `std/core/object_pool.al`, `std/core/mod.al`):**
   - **`proven mod al.std.core.box`** (`91`L, `0` lint, `1/1` test, `1/1` doctest, `0` leaks): single-owner linear heap `Box<T>: Releasable` with RAII `take()` / `release()` and zero GC.
   - **`proven mod al.std.core.object_pool`** (`193`L, `0` lint, `1/1` test, `1/1` doctest, `0` leaks): compact 64-bit `ObjectHandle` (`index` + `generation`) and linear generational `ObjectPool<T>: Releasable` for ABA-safe shared object identities and cyclic graphs without `class` or GC.
   - Added & registered `compiler/tests/sh46_phase34_fmt_reflect_objects.al`, `compiler/verify/reflect_types.al`, `std/core/box.al`, and `std/core/object_pool.al` in `al_tests/run_all.sh`.

5. **Coordinated Architecture, API Consistency & Audit Milestones:**
   - `std/` API consistency polish across 7 modules (`73c42d0a`), Object Model & Metaprogramming ADR + `std/meta/` canonical `#macro(...)` alignment (`763d9acd`), and full 26-domain `std/` + `compiler/` API & feature dogfooding audit (`799079d0`).
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, verified 3-Compiler Wheeler DDC and all 14 steps of `scripts/gate.sh`.
