---
id: J-048
date: 2026-12-23
title: "Phase 36 — Cross-Module Transitive effects io.* & reflect.*, Shared<T>, Capture-List Closures, Value-Position switch/do & Zero-Vtable any Protocol"
kind: milestone
phase: P15
status: shipped
commits: 196e79be
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped cross-module effects io.* & reflect.*, Shared<T>, capture-list closures, value-position switch/do, zero-vtable any Protocol, 13 std/ OS effects io.* modules, @derive/@propertyWrapper dogfooding, and runnable examples/verigate/."
---

## Summary of Phase 36 (Tracks A, B, C & D)

1. **Track A — Cross-Module Transitive `effects io.*` & Cross-Module `reflect.*` (`compiler/verify/{cross_caps,reflect_types,comptime_reflect}.al`):**
   - Added `proven mod compiler.verify.cross_caps` (`215`L, `0` lint) wired into `al check` and `al verify` (`al_pure_cli.al`), enforcing transitive `effects io.{stdio,fs,net,clock,env,rng,process,window,gpu,mmap}` propagation across `--auto` multi-module graphs (rejecting undeclared cross-module `IO.println` / `Clock.nowNanoseconds` / `NetDep.dial` calls).
   - Extended `ReflectTypes` & `ComptimeReflect` with `evaluateAndStripInUniverse(...)` plus `reflect.fieldCount(T)`, `reflect.fieldName(T, idx)`, and `reflect.caseName(E, idx)`, resolving imported types like `ObjectHandle`, `Box`, `ObjectPool`, and `Shared` across modules.

2. **Track B — Tier-5 `Shared<T>`, Capture-List Closures, Value-Position `switch`/`do` & Zero-Vtable `any Protocol`:**
   - **`proven mod al.std.core.shared`** (`111`L, `0` lint, `1/1` test, `1/1` doctest, `0` leaks): cycle-free immutable atomic reference-counted `Shared<T>: Releasable` without `class` or GC.
   - **`proven mod compiler.emit.expr_sugar_synth`** (`395`L, `0` lint): lowers explicit capture-list closures (`{ [scale, bias] (_ x: i64) -> i64 in ... }`) into zero-GC value structs (`AlClosureN`) and hoists value-position `switch` & `do { try ... } catch` sub-expressions inside function calls.
   - **`proven mod compiler.emit.existential_synth`** (`372`L, `0` lint): lowers explicit `any Protocol` existential types and `any Protocol(Concrete(...))` wrappers into flat tagged value witness structs (`AlAny<P>`) with exhaustive `switch self.tag` dispatch (zero heap, zero vtables, `CT-6` clean).
   - Added E2E suite `compiler/tests/sh47_phase36_cross_caps_reflect_closures_any.al`, soundness reject fixtures `#151` & `#152` (`177/177` PASS, `0` XFAIL), and DevTools E2E `#34` (`34/34` PASS).

3. **Track C & D — `std/` OS `effects io.*`, `@derive`/`@propertyWrapper`, `compiler/driver/` `proven` Promotions & Runnable `examples/verigate/` (`687c3be1`, `dcf98261`, `377cb384`):**
   - Annotated granular `effects io.*` across all 13 `std/` OS boundary modules (`io/{file,atomic_file,mmap,stdio}`, `net/{posix,reactor,tcp,udp}`, `process/{posix,process,pipeline}`, `time/clock`, `crypto/csprng`), plus downstream `string_builder.al`, `metal_renderer.al`, `app_loop.al`, `app.al`, `scene_dsl.al`, and `ui_font_book.al`.
   - Dogfooded `@derive(OptionSet, CaseIterable, Equatable, Hashable)` and `@propertyWrapper ClampedLimit` across `std/`, promoted 3 eligible zero-native `compiler/driver/` modules to `proven mod`, shipped the runnable `examples/verigate/` edge-gateway CLI (`18/18` examples PASS), and synced docs & `IMPLEMENTATION_GAPS.md`.
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256` (`202` pure-`al` compiler modules), verified 3-Compiler Wheeler DDC and all 14 steps of `scripts/gate.sh`.
