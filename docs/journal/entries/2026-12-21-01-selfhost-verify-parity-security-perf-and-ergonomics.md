---
id: J-016
date: 2026-12-21
title: 100% Self-Host Verification Parity, Security Hardening, Perf/Memory Optimization, Repo-Wide Formatting & $prop Ergonomics
kind: milestone
phase: P5
status: shipped
commits: 28d618e, 1d273bb, e2b7724, f6035a4, e8cb1a3
studies: S-01, S-02, S-08, S-10, S-21
summary: "Shipped Slices 9A-9F: 252/252 (100%) Stage-1 al_pure check+verify parity, MacroSandboxVM/@url hardening, ModuleLoader AST cache, std/ zeroization, 385-file al format pass, native $prop & pretty al expand."
---

## Summary of Slices 9A–9F

1. **Slice 9A — Compiler & Macro Security Hardening (`28d618e`):**
   - Preserved `isTrustedStdlib` across all 11 remaining `ModuleFile(...)` reconstruction sites in `AlCheck` so trusted stdlib boundaries never silently downgrade mid-pipeline.
   - Hardened `MacroSandboxVM` against `Int64.min / -1` and `Int64.min % -1` SIGILL traps (`.arithmeticOverflow`), `Int64.max` inclusive range overflow, oversized string OOM (`64 KiB` cap -> `.memoryLimitExceeded`), and unbounded memo growth (compact 128-bit digest keys + `2048`-entry / `4 MiB` byte budget).
   - Added recursive declarative macro depth cap (`32`) and AST node budget (`4096`) in `Checker+MacroHelpers.swift`, hardened `@url(...)` against CRLF/NUL smuggling, control characters, userinfo `@`, backslashes, and `> 2048`-byte literals, and verified cross-module private KeyPath isolation (`MacrosAndDynamicAPIsWave4Tests` Test 9).
2. **Slice 9B — Performance & Memory Efficiency (`1d273bb`):**
   - Added thread-safe stat-keyed (`mtime` + `size`) parsed-AST cache in `ModuleLoader+ParseCache.swift` (`512`-file bound) with immediate invalidation on edit (`PerfAndCacheSlice9BTests` 2/2).
   - Added `O(1)` fast-path skip in `Checker+MacroEngine.swift` for macro-free single-file modules (`!sourceBytes.contains(0x40)`).
   - Eliminated retained `ModuleFile` ASTs from `AlDocIndexer.RawModuleEntry`, added topological dependency waves (`AlDocGraph+Waves.swift`), and capped worker concurrency to `min(4, cores/2)` to prevent solver oversubscription.
3. **Slice 9C — Self-Hosting Depth: 252/252 (100%) `al_pure verify` Parity (`e2b7724`):**
   - Added sound AX-2 interval evaluation (`bootstrap/verify/invariant_eval.al`), bitwise-disjoint & relational step-guard checkers (`bootstrap/verify/invariant_rel.al`), frame-rule predicate verification (`bootstrap/verify/invariant_pred.al`), and freestanding `@Name` / `macro fun` / `@Attr<T>` parsing in `bootstrap/ast/parse_{expr,mod}.al`.
   - Stage-1 `al_pure check` AND Stage-1 `al_pure verify` both pass **252/252 (100.0%)** across all `std/**/*.al` files while all 7 RT-AX-2P1 exploit tests in `bootstrap/verify/invariant_tests.al` and full Wheeler DDC Stage-0→1→2 + OPEN-06 (`bootstrap/selfhost_verify.sh`) stay 100% green.
4. **Slice 9D — Memory Security & Efficiency in `std/` (`f6035a4`):**
   - Upgraded `RegionSlab.reclaim` (`std/core/region_slab.al`) to scrub secret-region buffers with `ConstantTime.wipe` (barrier-protected against dead-store elimination).
   - Added barrier-protected `releaseZeroized()` on linear `Array<T>` and `String`, converted `Array.append` OOM to fail-closed trap (eliminating silent data drop), guarded `String.init(bytes:)` against integer wrap, and added atomic partial-allocation rollback in `MarkupDocument.create`.
5. **Slice 9F — Repo-Wide `al format` & Multiline Readability Pass (`e8cb1a3`):**
   - Expanded crammed single-line control-flow and statement blocks across `std/`, `bootstrap/`, and `examples/` into clean multi-line indented code, formatted all 385 `.al` files via `al format -i`, added `// style:disable:file lint file_length -- multiline formatted` where legitimate, enforced `al format --check std/ bootstrap/ examples/` inside `scripts/gate.sh`, and synced `std/{observation,encoding}/.al-style.toml` doc ratchets.
6. **Slice 9E — Convenience & Ergonomics (`$prop` & Pretty `al expand`):**
   - Added FormalSAT-verified `$ident` projected-value lexing (`0x24` + `isIdentifierStart`) in `bootstrap/lexer/lexer.al` (and regenerated `Sources/CAlBootstrap/` seed) so `c.$score` works natively on generic `@propertyWrapper` fields, composed cleanly with `@Observable` (`@ObservationIgnored` on synthesized `_prop` backing storage).
   - Replaced the one-line stub with a full indented `al` source pretty-printer in `Sources/AlCheck/MacroSandboxVM+PrettyPrint.swift` for `al expand <file.al>` (`MacrosAndDynamicAPIsWave4Tests` 10/10).
