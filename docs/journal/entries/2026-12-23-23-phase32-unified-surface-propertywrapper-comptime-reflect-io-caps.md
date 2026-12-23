---
id: J-044
date: 2026-12-23
title: "Phase 32 — Unified Surface Grammar (@derive(6), @ignored, @threadLocal, Fail-Closed @attr Registry, Real @propertyWrapper, #macro, #assert(reflect.*), al expand & Unified io.* Capabilities)"
kind: milestone
phase: P15
status: shipped
commits: d3769382
studies: S-01, S-06, S-08, S-10, S-21
summary: "Unified @derive(6), @ignored, @threadLocal, fail-closed @attr validation, real @propertyWrapper ($projectedValue), #macro sigil, compile-time #assert(reflect.*), full al expand & io.* capabilities."
---

## Summary of Phase 32

1. **Unified Lean Surface Grammar & Fail-Closed Attribute Registry (`t442`):**
   - **`proven mod compiler.emit.synth_core`** (`315`L, `0` lint, `1/1` PASS): shared string/comment-aware scanner & emission primitives plus fail-closed `validateAttributes` enforcing `al`'s 11 canonical `lowerCamelCase` compiler attributes (`@derive`, `@field`, `@ignored`, `@threadLocal`, `@export`, `@propertyWrapper`, `@resultBuilder`, `@dynamicMemberLookup`, `@dynamicCallable`, `@budget`, `@inline` + in-module `@propertyWrapper`/`@resultBuilder` names) and 6 canonical `@derive(...)` traits (`Equatable`, `Hashable`, `Codable`, `Observable`, `CaseIterable`, `OptionSet`). Unknown attributes (e.g., `@dervie(Codable)`) and unknown traits (e.g., `@derive(Equtable)`) now fail closed with exact line numbers.
   - Unified `compiler/emit/attr_synth.al` (`200`L) under `@derive(CaseIterable, OptionSet)`, canonicalized `@ignored` in `compiler/ast/parse_ext.al`, canonicalized `@threadLocal var` in `compiler/emit/tls_synth.al` & `parse_ext.al`, and upgraded `al expand <file.al>` (`compiler/driver/al_pure_tools.al`, `al_pure_derive.al`) to emit the complete post-macro / post-wrapper / post-derive `.al` source.

2. **Real Pure-`al` `@propertyWrapper` & Unified `#macro(...)` Sigil (`t443`):**
   - **`proven mod compiler.emit.property_wrapper_synth`** (`351`L, `0` lint, `1/1` PASS): closes the doc/implementation gap on `@propertyWrapper`, lowering `@Wrapper(args...) var prop: T = init` (both local variables and struct fields) into `_prop` backing storage with `wrappedValue` and `$prop` `projectedValue` rewriting, plus automatic `@ignored` tagging for `@derive(Observable)` composition.
   - Unified declarative (`macro sq(x) = x *% x`) and procedural (`macro makeFn(name, k) -> Code { ... }`) macros (`compiler/emit/macro_expand.al`, `proc_macro_synth.al`) to drop the redundant `fun` keyword and require `#name(...)` at every freestanding macro call site, with native AST support in `parse_expr.al` (`#`) and `parse_stmt.al` (`@Attr var`).

3. **Zero-Cost Compile-Time `#assert(...)` & `reflect.*` (`t444`):**
   - **`proven mod compiler.verify.comptime_reflect`** (`429`L, `0` lint, `1/1` PASS): evaluates compile-time `#assert(...)` gates with `reflect.policy(...)` (`.draft < .safe < .proven < .sealed`), `reflect.effects(...)` (`.contains(.unsafe/.noAlloc/.noRecursion/.constantTime/.io)`, `.isTotal`), `reflect.layout(T)` (`.bytes`, `.bits`, `.fieldCount`, `.isPacked`), `reflect.typeName(T)`, and `Target.*` facts during `al check`/`verify`/`build`/`test` — failing closed on violations and stripping passing gates with zero runtime code emitted.

4. **Unified `io.*` Capability Taxonomy & `IO` Facade (`t445`–`t446`):**
   - Aligned `compiler/verify/manifest_caps.al` (`al audit --caps al.toml`) with canonical `io.*` capability names (`io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`, `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap`, `ffi`, `unsafe`), enforcing `spec { effects io.<cap> }` directly against `al.toml` `[capabilities]`, paired with the repo-wide `Console` -> `IO` migration (`d7c27c48`, `d3769382`) and deletion of the 828 stale Dec-12 frozen HTML dump files in `docs/` (`aeff91e8`).
   - Added `compiler/tests/sh44_phase32_unified_surface.al`, migrated `sh35..sh38`, `t_ast_parsers_suite`, `t_quad_derive_suite`, `t_sugar_and_auto_derive`, `std/http/h2/h2_exchange.al`, and `scripts/test_devtools_e2e.sh`, regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, and verified all 14 steps of `scripts/gate.sh` + 3-Compiler Wheeler DDC.
