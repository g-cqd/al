---
id: J-010
date: 2026-12-20
title: Wave 4.2 Complete — Effectful E-Graphs, AArch64 Translation Validation & Aemi Dependency Pin Refresh
kind: milestone
phase: W4
status: shipped
commits: f7b1fb2, 38658c7
studies: S-26
summary: Completed all 16 SOTA Waves 1–4 tasks by landing EffectfulEGraph optimization, RUP-certified AArch64TranslationValidator, and refreshing all AemiFormal/Aemi/AemiJSON/AemiHMMML/AemiLSP pins.
---

## Context & Decision
Closed the final Wave 4.2 milestone by building an effect-aware e-graph middle-end (`EffectfulEGraph`, preserving `constant_time` and memory-effect ordering) and an independent RUP-certified `AArch64TranslationValidator` checking emitted ARM64 instructions against LLVM IR semantics without rewriting LLVM from scratch. Alongside it, refreshed the entire AemiFamily dependency floor (`AemiFormal 1.1.20`, `Contracts 0.2.8`, `Aemi 0.1.9`, `AemiJSON 0.2.9`, `AemiHMMML 0.1.3`, `AemiLSP 0.1.2`).

## Evidence & Measurements
- `f7b1fb2`: `Sources/AlIR/EffectfulEGraph.swift`, `Sources/AlVerify/AArch64TranslationValidator.swift`, and `Tests/AlCompilerTests/EGraphAndAArch64ValidationTests.swift`.
- `38658c7`: Repinned all Aemi dependencies + `swift-ci 83acce2`; verified green through `scripts/gate.sh workflows build format swiftlint lint doc pkg`.
- Completes **16/16** SOTA roadmap tasks (`t246`–`t261`) across Waves 1–4; next phase targets first-class tuples (`t244`) and full `proven` stdlib ports.
