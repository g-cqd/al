---
id: J-005
date: 2026-12-17
title: Family 1 Swift-6-Native Syntax Cutover (485 Files, 341/341 Identical IR) & ABI Contracts
kind: decision
phase: P2
status: shipped
commits: 9ae9dc1, ec27f23, c476f7b, 7cba4a6, bb96b03, fde21cb, ae06460
studies: S-03, S-25
summary: Migrated the entire 485-file corpus (19,790 edits) to Family 1 syntax (static/mutating/consuming/inout/computed var) with 341/341 byte-identical LLVM IR SHA-256, cut over both parsers, and pinned cross-platform ABI snapshots.
---

## Context & Decision
To align `al`'s ergonomics with Swift 6's Mutable Value Semantics while keeping zero ARC and zero `<'a>` lifetimes, we executed a compiler-driven cutover (`al migrate family1`) to `static fun`/`let`/`var`, `mutating`/`consuming fun`, implicit `self`, post-colon `inout`/`consuming`/`borrowing` parameters, and computed `var` properties — verifying semantic preservation via per-file LLVM IR SHA-256 fingerprinting before removing legacy spellings from both Stage-0 and `bootstrap/`.

## Evidence & Measurements
- `7cba4a6` / `bb96b03` / `ae06460`: Migrated **485 files (19,790 edits)** with **341/341 byte-identical LLVM IR SHA-256** (`scripts/migrate/fingerprint.sh`), closed red-team rounds RT-62..RT-71, and deleted the temporary migration tool.
- `fde21cb`: Centralized every shared compiler stage wire-layout constant in `bootstrap/abi/wire.al` and added 12 `ABISnapshotTests` fixtures on `linuxX86_64`.
- `scripts/gate.sh`: All **12/12** CI mirror steps green (`std` 313/313, Wheeler DDC Stage-1 == Stage-2 == C11, `scripts/linux.sh build` clean on `swift:6.4.1-noble`).
