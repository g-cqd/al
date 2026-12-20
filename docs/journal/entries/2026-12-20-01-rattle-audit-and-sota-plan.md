---
id: J-006
date: 2026-12-20
title: 3-Pass Rattle Audit, 2024–2026 SOTA Survey & Semicolon Removal
kind: research
phase: W1
status: shipped
commits: 37000d8, 79533af, 317cb2b, 65b6850
studies: S-08, S-09, S-10, S-11, S-12
summary: Audited anthropics/rattle across 3 passes, corroborated 28 peer-reviewed 2024–2026 SOTA papers into a 4-wave plan, removed semicolons globally in both parsers, and published living THREAT_MODEL & SOUNDNESS_RECORD ledgers.
---

## Context & Decision
A 3-pass adversarial audit of `anthropics/rattle` (59,151 files) revealed both high-leverage compiler techniques (translation validation, atomic demotion, `--opt-notes`, radical threat-model transparency) and critical pitfalls to avoid (two-language contract mismatches, 17.2k-LOC JIT inside the proof kernel with 4 closed `⊥` bugs, 21/31 cache-induced `⊥` bugs, unsafe `--unproved` mode, and zero constant-time guarantees). Corroborating those findings against 28 2024–2026 papers (`TPDE`, `SplittingSecrets`, `MutDafny`, `ExVerus`, `StarMalloc`, `GenMC`, `RichWasm`, `Faial`, `FloatLib`, `egglog`) established our Wave 1–4 execution roadmap.

## Evidence & Measurements
- `37000d8`: Rejected `;` statement/declaration separators in both Stage-0 (`Sources/AlParse/`) and `bootstrap/ast/parse_stmt.al`, regenerated `CAlBootstrap` seed, and added `SemicolonRejectionTests`.
- `79533af` / `317cb2b`: Persisted Rattle premises synthesis and 28-paper SOTA corroboration (`docs/architecture/sota-2026-corroboration-and-refined-plan.md`).
- `65b6850`: Published living `docs/THREAT_MODEL.md` and `docs/SOUNDNESS_RECORD.md` (SR-01..SR-16 + tracked `OPEN` items).
