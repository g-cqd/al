---
id: J-007
date: 2026-12-20
title: Wave 1 & Wave 2 — al-audit, ProofCache Hardening, MutDafny, SplittingSecrets DMP & Dual-Body SIMD
kind: milestone
phase: W2
status: shipped
commits: baf3dcc, eb0517a, a9ea7fa, fa26706, 067360d, 9ff9b9d, fb26608, 6c14cd8, 13d9293
studies: S-06, S-08, S-09, S-10, S-11, S-12, S-13, S-21
summary: Landed al-audit, build-stamped ProofCache, deterministic verify --report, MutDafny spec mutation, atomic demotion, Apple Silicon SplittingSecrets DMP, --opt-notes, and QF_BV SIMD equivalence.
---

## Context & Decision
Executed every Wave 1 and Wave 2 item from the SOTA roadmap in vertical slices, directly closing `OPEN-01`, `OPEN-02`, `OPEN-03`, and `OPEN-05` from `SOUNDNESS_RECORD.md`. Notably, `al-audit` enforces zero linkage to `AlParse`, `AlCheck`, `AlEmitLLVM`, or `ProofCache` in `Package.swift`, and `SplittingSecrets` automatically splits 64-bit `secret` memory writes into 32+32-bit volatile halves on `darwinArm64` to defeat Apple Silicon M1–M4 DMP (GoFetch).

## Evidence & Measurements
- `baf3dcc`: `ProofCache` v3 embeds executable SHA-256 `currentBuildStamp`, writes via POSIX `O_CREAT|O_EXCL|O_NOFOLLOW` `0600` + `fsync` + `rename`, and `scripts/gate.sh` passes `--no-proof-cache`.
- `eb0517a`: `AlAuditKernel` + `al-audit` (`verify-smt`, `diff --baseline`, `show`) independently RUP-certifies obligations and catches silent spec weakening (`AlAuditKernelTests`).
- `a9ea7fa` / `fa26706`: `VerificationProfile` deterministic solver step budgets, minimal counterexample models (`ExVerus`), and `MutationAuditor+Specs` (`MutDafny`).
- `067360d` / `9ff9b9d` / `fb26608` / `13d9293`: Single-thread atomic demotion, `SplittingSecrets` DMP lowering, `--opt-notes` decline diagnostics, and `Verifier+SimdEquiv` dual-body `QF_BV` SIMD equivalence with CPUID dispatch.
- `6c14cd8`: Multi-backend differential suite surfaced and verified real `AlEmitC` block-shadowing parity.
