---
id: J-012
date: 2026-12-20
title: Tooling, Self-Host Parity, OPEN-04 Security Closure, Stdlib Axioms & Taquin LTO Linking
kind: milestone
phase: P3
status: shipped
commits: d454b1e, 7e6b376, 614c096, f841221, 4fa12d7, dccc56a, 6f2a720
studies: S-03, S-22, S-23, S-25
summary: Updated VS Code v0.4.0, AlSemanticTokens, AlDoc & AemiLexers syntax highlighting to Family 1 + tuples + Wave 1-4; closed OPEN-04 & al_pure linear leaks; verified stdlib Equatable/Comparable axioms; fixed Taquin -O3/-flto linking.
---

## Context & Decision
Synchronized the full developer-experience and highlighting stack (`editors/vscode-al` v0.4.0, `AlSemanticTokens`, `AlDoc`, and `AemiLexers.LanguageSyntax.al` in `Aemi@2e293d3`) with Family 1 + tuples + Wave 1–4 keywords/types, while closing the last Stage-0 `OPEN-04` security finding, key `al_pure` linear ownership leaks, stdlib `Equatable`/`Comparable` axioms, and cross-module `-O3/-flto` linkage for `Benchmarks/taquin`.

## Evidence & Measurements
- `7e6b376` / `614c096`: VS Code TextMate grammar & snippets v0.4.0, positional Family 1 `AlSemanticTokens`, `LspSymbolCollector`, and `AlDoc` signatures.
- `f841221`: Closed `OPEN-04` — narrowed `effects unsafe` mutable-capture check to `unsafe { }` and surfaced `unsafe Sendable` types in `TrustBoundaryAuditor`.
- `4fa12d7`: Closed `al_pure` ternary linear agreement, discarded linear temporary, and `break`/`continue` linear leaks.
- `dccc56a` / `6f2a720`: Added verified `Equatable`/`Comparable` axioms across `std/` and fixed cross-module `weak_odr` emission so `Taquin -O3/-flto` links cleanly.
