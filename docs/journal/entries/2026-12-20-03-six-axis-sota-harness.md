---
id: J-008
date: 2026-12-20
title: Generic 6-Axis SOTA Harness (`al-harness`) With Empirical Welch t-Test & Reproducible Builds
kind: milestone
phase: W2
status: shipped
commits: 3b2835e, e7b3de0
studies: S-07, S-19, S-20, S-21
summary: Shipped declarative harness.toml and 6-axis al-harness (JSON/SARIF/Markdown) enforcing BiDi rejection, reproducible builds, RUP+MutDafny, 4 draft probes, CT Welch t-test, and interleaved tail benchmarks.
---

## Context & Decision
To make every language claim continuously falsifiable on every commit without slowing local iteration (`<= 30 s`), we built `AlHarness` + `al-harness` (`scripts/harness.sh --profile=fast|full`) around a declarative `harness.toml` objective manifest and 6 orthogonal `CheckProvider` axes with phase-separated baseline diffing and planted-fault self-tests.

## Evidence & Measurements
- `AlHarnessTests` + `AlHarnessSotaTests`: **12/12 planted-fault tests passed in 1.90 s** (proving every axis `A`–`F` fails closed on injected faults, including an early-exit 16 KiB comparator failing the Welch `t`-test with `|t| > 4.5`).
- Live `./scripts/harness.sh --profile=fast`: **16/16 checks PASS in 8.29 s** (`10/10` RUP, `100%` body + `100%` MutDafny spec kill, `5/5` curated+seeded differential agreement, `4/4` draft safety probes, `0` CT/DMP violations, empirical `|t| = 0.70`, `warm 256 KiB = 17.86 GB/s`, `cold 4 KiB p99 = 234 ns`, `parser 16 KiB = 892.9 MB/s`, `15.2 KLOC/s`, `.o repro = ok`, `fd_delta = 0`).
- Bonus catch during build: surfaced a real `AlEmitC` inner-block variable shadowing miscompilation and `AlParse` deep-brace stack overflow on 512 KiB cooperative threads.
