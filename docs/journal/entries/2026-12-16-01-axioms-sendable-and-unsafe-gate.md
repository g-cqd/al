---
id: J-004
date: 2026-12-16
title: Axiomatic Programming (AX-1..AX-3), Sendable Isolation & Raw-Primitive Unsafe Gate
kind: decision
phase: P2
status: shipped
commits: 113795f, d37ae02, 787999b, cc55c3e, 02b91bb, abcc356
studies: S-22, S-23
summary: Shipped self-hosted type invariants, protocol algebraic axioms, Sendable isolation checking, and removed the std/bootstrap exemption from the raw-primitive unsafe gate across 79 files.
---

## Context & Decision
From our 4-pass Axiomatic Programming and Concurrency Checking studies, we eliminated implicit trust exemptions: `std/` and `bootstrap/` now obey the exact same `unsafe { }` / `effects unsafe` discipline as user code, `proven` functions feed proven range facts into LLVM-legal `!range` metadata, and protocols enforce fail-closed algebraic laws in both Stage-0 and `al_pure`.

## Evidence & Measurements
- `113795f` / `d37ae02` / `787999b` / `cc55c3e`: Self-hosted `AX-1` proof-opt flags, `AX-2` `invariant { ... }` RUP verifier, and `AX-3` protocol axioms in both Stage-0 and `bootstrap/verify/`.
- `02b91bb` / `013ca1d` / `a7a9699`: `Sendable` / `unsafe Sendable`, `sendable` closure parameters, `T: Sendable` generic bounds, and actor isolation inheritance.
- `abcc356`: Removed `al.std.*` / `bootstrap.*` exemption from `Checker+Effects.swift`; wrapped ~1,100 raw calls across 79 files in explicit `unsafe { ... }` with `StdUnsafeGateTests`.
