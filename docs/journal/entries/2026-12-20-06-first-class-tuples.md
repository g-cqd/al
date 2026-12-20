---
id: J-011
date: 2026-12-20
title: First-Class Tuples With Mandatory Public Labels, Nested Indexing & End-to-End Verification
kind: milestone
phase: P3
status: shipped
commits: 9f8c637
studies: S-01, S-02
summary: Added first-class tuple types, literals, .0/.label and nested .0.0 indexing, destructuring, generic/optional tuple specialization, and mandatory labels on public signatures across AlParse, AlCheck, AlEmitLLVM, AlEmitC, and AlVerify.
---

## Context & Decision
`al` previously supported destructuring syntax `let (a, b) = expr` on nominal structs, without real tuple types `(T, U)` or tuple literals `(a, b)`. To balance ergonomics with self-documenting public APIs:
- **Public signatures** (`pub fun`, `pub struct`, `pub enum`, `pub actor`, `pub protocol`, `pub type`) **require labels** on every tuple element (`tuple-label-required`) and forbid duplicate labels (`tuple-duplicate-label`).
- **Private/local tuples** allow positional elements `(T, U)` with `.0`/`.1` and nested `.0.0` (split cleanly from float-token lexing `0.0` in `Parser+Expr.swift`) as well as `let (a, b) = pair` destructuring.
- **Canonical nominal lowering (`Checker+Tuples*.swift`)** desugars each concrete tuple shape into a deterministic nominal struct (`__al_tuple_<N>__...`) after generic specialization and before optional normalization, automatically propagating `isLinear`, working inside `Option<(lo: u64, hi: u64)>` and generic functions (`swap<A, B>`), and compiling identically through `AlVerify`, `AlEmitLLVM`, and `AlEmitC` with zero new backend ABI complexity.

## Evidence & Measurements
- Implementation: `Sources/AlParse/{TypeExpr,Expr,ExprRewriter,Parser+Type,Parser+Expr,Parser+Pratt}.swift`, `Sources/AlCheck/{Checker+Tuples,Checker+TuplesRewrite,Checker+TuplesExpr,Checker+GenericInference,Checker+GenericFns,Checker+NormalizePipeline}.swift`, `Sources/AlEmitC/{CEmitter,CEmitter+Stmt}.swift`.
- `TupleTests` (3/3 tests passing): proves `divMod` / `makeLocalPair` / `runAll` with `FormalSAT` (`Verifier.verify`), verifies identical runtime output (`62`) across `LLVM -O2` and `C11 -O2 -Werror`, verifies generic + optional tuples, and locks diagnostics `tuple-label-required`, `tuple-duplicate-label`, and `tuple-label-mismatch`.
- `MultiBackendDifferentialTests` (4-way LLVM `-O0`/`-O3`/whole-program vs C11 `-O2`) + `scripts/gate.sh format swiftlint` passed with 0 violations.
