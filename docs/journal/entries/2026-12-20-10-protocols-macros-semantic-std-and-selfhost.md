---
id: J-015
date: 2026-12-20
title: Protocol Foundations, Two-Tier @Name Macro Engine, Semantic std/ Overhaul & Self-Hosting Expansion
kind: milestone
phase: P4
status: shipped
commits: 76967fe, c733404, 97d6501, c97adce, 20795b4, b85f0f2, 9257db5, 7aa5b35
studies: S-01, S-02, S-08, S-10, S-21
summary: "Completed Waves 1-5 and Phases 4-6: primitive extend, protocol extensions, numeric/identity lattice, two-tier @Name macro engine (zero legacy isObservable), semantic std/ umbrellas + std/encoding/, and 243/252 al_pure std/ parity."
---

## Architecture & Execution Summary
Locked in [`docs/architecture/stdlib-protocols-macros-selfhost-adr.md`](../../architecture/stdlib-protocols-macros-selfhost-adr.md) and delivered end-to-end across 8 commits:

1. **Wave 1 — `al_pure` `Optional<T>` / Tuple Parity & Cross-Platform Hardening (`76967fe`):**
   - Lowered `T?`, `nil`, `== nil`/`!= nil`, lazy `??`, `if let`, `guard let`, tuple literals `(a, b)`, `.0`/`.1` access, and `let (a, b) = p` destructuring in `bootstrap/{ast,sema,verify,emit}/`, verified under both Stage-1 AOT and Stage-1 ORC JIT + Wheeler DDC Stage-0→1→2 fixed-point.
   - Added Linux `clang` ELF linking, LLVM 18–23 ORC `ThreadSafeContext` + DataLayout alignment, and `Target.arch == .arm64` SIMD crypto gating in `bootstrap/driver/al_pure_{llvm,par,fs}.al`.
   - Fixed x86-64 LLVM FastISel SLH `-O0`→`-O1` promotion (`AlTestRunner.swift`, `LinkerDriver.swift`) and Darwin-only native extern stubbing on Linux.
2. **Wave 2 — Compiler Protocol Foundations (`3c1c1e1`):**
   - Implemented primitive `extend` (`extend i64: FixedWidthInteger`), protocol extension default methods (`extend Collection { ... }`), transitive protocol inheritance closure, primary associated type enforcement (`protocol Seq<Element>`, `some Seq<i64>`), and SE-0516 borrowing `Span`-backed `for x in linearColl` iteration via `asSpan()` (`ProtocolFoundationsWave2Tests` 5/5).
3. **Wave 3 — Core Protocol Lattice & Noisy-Protocol Pruning (`97d6501`):**
   - Shipped `std/core/numeric.al` (`AdditiveArithmetic`, `Numeric`, `SignedNumeric`, `Strideable`, `BinaryInteger`, `FixedWidthInteger`, `SignedInteger`, `UnsignedInteger`, `FloatingPoint`, `BinaryFloatingPoint` + `u32`/`u64`/`i64` extensions) and `std/core/protocols.al` (`Error`, `Identifiable`, `CustomStringConvertible`, `LosslessStringConvertible`, `RawRepresentable`, `CaseIterable`, `OptionSet`, `Encodable`, `Decodable`, `Codable`), plus multi-conformance `enum` syntax and `ExpressibleBy{Nil,StringInterpolation}Literal`.
   - Unified `Collection<Element>: Sequence`, pruned `Sliceable`, unified `Interpolatable` into `Animatable`, and removed `ExpressibleByIntegerLiteral` misuse on non-value containers (`ByteRing`, `BumpArena`, `AsyncLatch`, `SimulationWorld`).
4. **Wave 4 & Phase 4 — Unified `@Name` Two-Tier Macro Engine & Legacy `isObservable` Deletion (`c97adce`, `24eb523`):**
   - Built unified `@Name` attribute/macro parsing (`Decl+Macros.swift`, `Parser+Macros.swift`, `bootstrap/ast/parse_mod.al`), Tier-0 hygienic macro expansion (`@Observable`, `@Observable(.notifying)`, `@ObservationIgnored`, `@propertyWrapper`, `@Equatable`, `@Hashable`, `@OptionSet`, `@CaseIterable`, `@Codable`, `@resultBuilder`, `@expect`, `@require`, `@url`, `macro name(...) = expr`), Tier-1 fuel-bounded deterministic `MacroSandboxVM` (`macro fun name(...)`), `@dynamicMemberLookup`/`callAsFunction`/`@dynamicCallable`, and `al expand <file.al>` CLI (`MacrosAndDynamicAPIsWave4Tests` 7/7).
   - Migrated all remaining observable tests to `@Observable` and deleted hardcoded `isObservable` special-casing across 23 compiler files.
5. **Wave 5 & Phase 5 — Semantic `std/` Overhaul, Umbrellas & `proven` Expansion (`20795b4`, `9257db5`):**
   - Added directory umbrella module loading (`<dir>/mod.al`) in both `ModuleLoader.swift` and `bootstrap/driver/al_pure_fs.al`.
   - Consolidated formats into `std/encoding/{mod,base64,leb128,csv,toml,yaml,json/*,protobuf/*}`, renamed `std/reactive`→`std/observation`, `std/time/{civil,rfc3339}`→`std/time/{date,iso8601}` (deleting duplicate `std/core/calendar.al`), absorbed `std/mem/region_slab.al`→`std/core/region_slab.al`, retired redundant `std/collections/{vec,owned}.al` and `std/testing/assert.al`, split `std/core/floating_point.al`, promoted `std/core/numeric.al` to `proven`, and added semantic umbrellas (`core`, `collections`, `text`, `time`, `encoding`, `observation`, `crypto`, `http` + `wire`, `net` + `sys`, `testing`) (`StdlibTests` 50/50 + `StdlibSemanticOverhaulWave5Tests` 2/2).
6. **Phase 6 — Self-Hosting `al_pure` Parity Expansion (`7aa5b35`):**
   - Enabled automatic import graph resolution by default for `al_pure check`/`verify`, added `switch` enum-payload pattern bindings in `ownership_stmts.al`, `unsafe { ... }` statement blocks in `parse_stmt.al` + `llvm_ast.al`, and `if` expressions in `parse_expr.al`, bringing Stage-1 `al_pure check` to **243/252 (96.4%)** across all of `std/` while preserving Wheeler DDC Stage-0→1→2 fixed-point (`SelfHostTests` green).
