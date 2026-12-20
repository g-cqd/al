---
id: J-001
date: 2026-12-12
title: Bootstrap al-0 Compiler, Direct ARM64/x86-64 Silicon Backends & 4-Stage Self-Host
kind: milestone
phase: P0
status: shipped
commits: 9047f15, a9bfa59, d9b4730, c65f504, 579cbde, 1e6c100
studies: S-01, S-02, S-03
summary: Bootstrapped the al-0 compiler with SWAR lexer, LL(1)+Pratt parser, built-in FormalSAT verifier, direct ARM64/x86-64/LLVM/C11/WASM emitters, and a 4-stage self-hosted pure-al compiler in a single opening sprint.
---

## Context & Decision
Auditing the 45-repository AemiFamily Swift codebase (1.75M LOC) showed that external macro verification (`fcheck`) and 112k LOC of C SIMD shims could not scale cleanly. We initialized `al` with built-in `spec { requires / ensures / invariant }` verification over `AemiFormal`'s pure-Swift `FormalSAT`, a SWAR `u64` keyword lexer, and direct silicon emitters (`AlEmitArm64`, `AlEmitX86`, `AlEmitLLVM`, `AlEmitC`) rather than bolting verification onto an existing compiler.

## Evidence & Measurements
- `9047f15`: Stage-0 SWAR lexer, LL(1)+Pratt parser, `FormalSAT` verifier, C11 & WASM emitters.
- `a9bfa59` / `d9b4730` / `c65f504`: Direct ARM64 + NEON + CSDB emitter with W^X `MAP_JIT` hot reload, x86-64 AVX2/LFENCE emitter, Mach-O/ELF64 `.o` writers, Lane-2 LLVM IR emitter, and capability-sandboxed `AlPackage`.
- `579cbde`: Completed 4-stage self-hosted pure-`al` compiler (`al_lex` + `al_parse` + `al_check` + `al_emit_arm64`).
- `1e6c100`: Added foundational `std` (`testing`, `concurrency`, `io`, `net`, `gpu`) and parallel test runner.
