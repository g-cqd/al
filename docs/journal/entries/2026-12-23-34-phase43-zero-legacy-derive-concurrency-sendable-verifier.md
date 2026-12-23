---
id: J-055
date: 2026-12-23
title: "Phase 43 — Zero Legacy @derive & --allow-legacy-naming Eradication, Hard al lint Rule 128, ~Sendable Parser & Concurrency Sendable Verifier"
kind: milestone
phase: P15
status: shipped
commits: f887ea85
studies: S-01, S-06, S-08, S-10, S-21
summary: "Removed all legacy protocol @derive & --allow-legacy-naming, enforced macro-only @derive(Codable, Observable) in SynthCore & al lint rule 128, and shipped real Sendable/~Sendable concurrency verification!"
---

## Summary of Phase 43

1. **Complete Eradication of Legacy Protocol `@derive(...)` & `--allow-legacy-naming`:**
   - Restricted `SynthCore.isKnownDeriveTrait` (`compiler/emit/synth_core.al`) strictly to layout/wire-format/AST macros **`Codable` and `Observable` ONLY** — attempting `@derive(Equatable|Hashable|CaseIterable|RawRepresentable|OptionSet)` is now a hard compile-time error across `al build`/`check`/`verify`/`test`/`expand`.
   - Deleted all dead legacy `@derive(Equatable|Hashable|CaseIterable|OptionSet)` parsing and synthesis paths from `compiler/ast/parse_ext.al`, `compiler/emit/attr_synth.al`, `compiler/emit/value_derive_synth.al`, and `compiler/driver/al_pure_derive.al`.
   - Removed the dead `--allow-legacy-naming` CLI flag from `compiler/driver/al_pure_cli_aux.al` & `compiler/driver/al_pure_cli.al`.
   - Wired **`redundant_protocol_derive` (bit `128`)** directly into `SelfHostLinter` (`compiler/lint/{lint_checks,linter}.al` + `compiler/driver/al_pure_lint_dir.al`) so `al lint` itself enforces the Protocol-vs-Macro governance law repo-wide.
   - Migrated every remaining legacy `@derive` site across `compiler/tests/` (`sh36`, `sh44`, `t_quad_derive_suite`), `examples/verigate/src/main.al`, `docs/snippets/` (`verigate_05_model`, `verigate_tour_05_meta_systems`, `phase32_unified_surface`), and `scripts/test_devtools_e2e.sh` (`#15`, `#21`) — locked at **0 legacy `@derive` hits repo-wide** in DevTools E2E **`#41`**.

2. **Real Concurrency `Sendable` / `~Sendable` Boundary Verification (`compiler/ast/parse_protocol.al`, `compiler/sema/{symbols_proto,symbols_index,symbols_query,symbols}.al`, `compiler/verify/{sendable_check,checker}.al`):**
   - Added negative conformance parsing (`~Sendable` -> `conformanceDeclaration(aux: 2)`) in `AstProtocolParser.parseConformances` and honored both explicit `: Sendable` overrides and explicit `~Sendable` opt-outs in `SemaProto.stampStructTraitBits`.
   - Shipped `proven mod compiler.verify.sendable_check` integrated into `SelfHostCheck.checkOneFunction`: pure value structs pass `async let` and `TaskGroup.run` captures with zero `: Sendable` boilerplate, while capturing raw `*T` pointers or non-`Sendable` / `~Sendable` structs across OS threads is rejected at compile time.
   - Locked with negative soundness fixtures `154_sendable_capture_non_sendable.al` & `155_sendable_optout_capture.al` (`180/180` soundness, `0` XFAIL) and `compiler/tests/sh53_phase43_sendable_and_zero_legacy.al`.
