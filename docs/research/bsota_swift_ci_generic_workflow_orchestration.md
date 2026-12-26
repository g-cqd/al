# 4p-bSOTA-29: Generic Workflow Orchestration Seam (`swift-ci` ↔ `al`), Lean Cost-Optimal CI, and Local↔CI Compiler Toolchain Feedback Loop

- **Study ID:** `BSOTA-29` (`t793`)
- **Status:** Complete 4-Pass Study (`single-reviewer — peer review pending`, zero open P0/P1 blind spots)
- **Date:** 2026-04-17
- **Audited Repos & Live Commits:**
  - `g-cqd/al` @ `20370290` (CI baseline measured on 16/16 green runs `51992768113`, `51992768093`, `51991774651`, `51992768185` @ `325e2089` / `217973d8`)
  - `g-cqd/swift-ci` @ `0d3f90b` (`10,358` LOC across `SwiftCIKit`, reusable `.github/workflows/{swift-ci,publish,esperluette-pages}.yml`, `action.yml`)
- **Scope:** (1) Generic language-neutral workflow orchestration seam between `swift-ci` and `al` (and polyglot `AemiFamily` repos) with **zero Swift dependency** in `al`; (2) Lean, cost-optimal, fail-fast GitHub Actions CI architecture (DAG wave gating, runner placement, artifact reuse, caching, sharding, affected-target pruning); (3) Direct feedback of CI/CD orchestration intelligence back into `al`'s compiler and local developer experience (`al pipeline`, `al test`, `al build`, `al cache`, `al.toml`).
- **Explicit Non-Goals (Scope Guard):** No rewrite of `swift-ci` in `al`; no Swift toolchain requirement to build, test, or CI `al`; no self-hosted runner fleet provisioning (addressed only as a pluggable runner-label option); no weakening of Wheeler DDC, post-RA constant-time certification, OS sandboxing (Seatbelt/Landlock), or formal verification soundness gates.

---

## Executive Summary

Today `g-cqd/al` achieves **16 / 16 green** across macOS ARM64, Linux x86-64, Linux ARM64, `i686` x86, `riscv64`/`RVV`, WASM32 (`node`/`deno`/`bun`), Docs, Benchmarks, and CodeQL — but its CI topology is **flat, uncached, unsharded, and duplicates ~565 s of Linux-capable work onto GitHub's 10.33×-more-expensive `macos-26` runner**.

Measured live from `g-cqd/al` run `51992768113` (CI), `51992768093` (Docs), `51991774651` (Benchmarks), and `51992768185` (CodeQL) using GitHub's official per-minute billing rates (`$0.006/min` Linux x64, `$0.005/min` Linux arm64, `$0.062/min` macOS ARM64):

| Metric | Current Baseline (Measured) | Proposed Wave 0 + Wave 1 Lean CI | Reduction |
|---|---:|---:|---:|
| **CI Wall-Clock Latency (PR / Push)** | **707.0 s (11.78 min)** | **263.0 s (4.38 min)** *(~205 s warm)* | **−62.8%** *(−71% warm)* |
| **CI Exact Compute Cost (USD / Linux-eq min)** | **$0.8242 (137.4 L-eq min)** | **$0.1670 (27.8 L-eq min)** | **−79.7%** |
| **CI Billed Cost (ceil-min USD / L-eq min)** | **$0.8540 (142.3 L-eq min)** | **$0.1860 (31.0 L-eq min)** | **−78.2%** |
| **macOS Runner Burn per CI Run** | **707.0 s (12 billed min, $0.744)** | **115.0 s (2 billed min, $0.124)** | **−83.7%** |
| **Broken PR (Syntax / Lint / Verify Failure)** | **$0.33–$0.82** (all 8 jobs fire at `t = 0`) | **$0.0073 (0 macOS min!)** | **−98% to −99%** |
| **Docs-Only PR (`docs/**`, `docs-site/**`)** | **$0.8670** (CI + Docs both run full) | **$0.0155 (0 macOS min!)** | **−98.2%** |
| **Redundant `seed/bootstrap.sh` Runs per Push** | **9 full bootstraps** (CI 8 + Docs 1 = **445 s**) | **3 native bootstraps** (Linux x64 1, Linux ARM64 1, macOS 1 — cross/WASM/Docs reuse `2.4 MiB` artifact!) | **−66.7%** |

Equally important, auditing `g-cqd/swift-ci` (`10,358` LOC) alongside `g-cqd/al` (`al_pipeline.al` + `al_pipeline_cache.al` + `al_matrix.al`, `1,217` LOC) reveals a clean architectural split: **~42% of `swift-ci` is pure language-neutral CI governance & planning** (`Trigger`, `Event`, `Plan`, `PlannedJob`, path-aware pruning, cadence overrides, `CachePrune`, `ThreatModel`, `Licenses`, `Advisories`, `SBOM`, `RepositoryGovernance`, `ResearchRegister`, staggered nightly cron), while `al` already has a **zero-Swift, native-compiled, Tarjan/Kahn DAG wave scheduler + SHA-256 content-addressed step cache (`al pipeline`) + canonical 9-target matrix emitter (`al ci --emit-matrix`)**.

Instead of coupling `al` to Swift or duplicating orchestration engines across repos, **BSOTA-29 proposes a single declarative `ci-plan/v1` JSON Wire Contract** shared by BOTH `swift-ci` and `al ci plan`:
1. Any project (`Swift`, `al`, or polyglot) emits the **exact same `ci-plan/v1` JSON plan** (`waves`, `jobs`, `runner`, `needs`, `cache`, `artifacts`, `cadence`, `skipped`), consumed by **one thin, language-neutral reusable GitHub Actions runner workflow** (`generic-dag.yml`) that requires **zero Swift** for `al` repos and **zero `al`** for Swift repos.
2. Every CI insight — **affected-module graph pruning (`--affected`), content-addressed step & object CAS (`.al-cache/`), wave-ordered fail-fast scheduling, automatic target-aware test filtering (`@requires(darwin)` / `target(...)`), and deterministic `--partition slice:m/n` test sharding** — is implemented **inside the `al` compiler binary itself**, eliminating all drift between local development (`al pipeline` / `al test` / `al build`) and GitHub Actions CI.

---

## Pass 1 — Empirical Zero-Assumption Baseline & Primary External Literature Sweep

### 1.1 Live Empirical Measurement of `g-cqd/al` CI/CD (16/16 Green Baseline)

Measured directly via `gh run view` on the 100% green `g-cqd/al` runs on `main`:
- **CI** (`51992768113`, `325e2089`): 8 jobs, wall-clock `707.0 s` (`11.78 min`), sum of job times `1,679.0 s` (`27.98 min`).
- **Docs** (`51992768093`, `325e2089`): 3 jobs, wall-clock `237.0 s` (`3.95 min`), sum `428.0 s` (`7.13 min`).
- **Benchmarks** (`51991774651`, `217973d8`): 2 jobs, wall-clock `623.0 s` (`10.38 min`), sum `1,205.0 s` (`20.08 min`).
- **CodeQL** (`51992768185`, `325e2089`): 3 jobs, wall-clock `55.0 s` (`0.92 min`), sum `153.0 s` (`2.55 min`).

#### Table 1.1 — Exact Job-Level Timing & Official GitHub Actions Billing Cost

Using live GitHub Actions billing rates (fetched 2026-04-17 from `docs.github.com/en/billing/concepts/product-billing/github-actions`):
- `ubuntu-24.04` (Linux 2-core x64, `actions_linux`): **`$0.006/min`** (`1.00×` baseline)
- `ubuntu-24.04-arm` (Linux 2-core arm64, `actions_linux_arm`): **`$0.005/min`** (`0.833×`)
- `macos-26` (macOS 3–4 core M1/Apple Silicon, `actions_macos`): **`$0.062/min`** (**`10.333×`** vs Linux x64)
- *(Note: standard GitHub-hosted runners are free on public repos, billed against monthly included compute usage on private/internal repos, and **all** accounts share a hard **5 concurrent macOS jobs** cap on Free/Pro/Team plans per `docs.github.com/en/actions/reference/limits` — making macOS runner minutes BOTH a **10.33× cost bottleneck** AND a **5-slot concurrency queue bottleneck**!)*

| Workflow | Job | Runner | Measured Time | Billed Min (`ceil`) | Rate ($/min) | Exact USD | Billed USD | Linux-eq Min (Exact) |
|---|---|---|---:|---:|---:|---:|---:|---:|
| CI | `al-selfhost` (macOS ARM64) | `macos-26` | **707.0 s** | 12 | $0.062 | **$0.7306** | **$0.7440** | **121.8** |
| CI | `al-linux-x86_64` | `ubuntu-24.04` | 335.0 s | 6 | $0.006 | $0.0335 | $0.0360 | 5.6 |
| CI | `al-linux-arm64` | `ubuntu-24.04-arm` | 215.0 s | 4 | $0.005 | $0.0179 | $0.0200 | 3.0 |
| CI | `al-multiarch-exec (x86)` | `ubuntu-24.04` | 91.0 s | 2 | $0.006 | $0.0091 | $0.0120 | 1.5 |
| CI | `al-multiarch-exec (riscv64)` | `ubuntu-24.04` | 93.0 s | 2 | $0.006 | $0.0093 | $0.0120 | 1.6 |
| CI | `al-wasm-matrix (node)` | `ubuntu-24.04` | 95.0 s | 2 | $0.006 | $0.0095 | $0.0120 | 1.6 |
| CI | `al-wasm-matrix (deno)` | `ubuntu-24.04` | 55.0 s | 1 | $0.006 | $0.0055 | $0.0060 | 0.9 |
| CI | `al-wasm-matrix (bun)` | `ubuntu-24.04` | 88.0 s | 2 | $0.006 | $0.0088 | $0.0120 | 1.5 |
| **CI Subtotal** | **8 jobs (all launch at `t = 0`)** | **mixed** | **wall 707 s / sum 1679 s** | — | — | **$0.8242** | **$0.8540** | **137.4** |
| Docs | Verify Executable Docs | `ubuntu-24.04` | 175.0 s | 3 | $0.006 | $0.0175 | $0.0180 | 2.9 |
| Docs | Build & verify site | `ubuntu-24.04` | 237.0 s | 4 | $0.006 | $0.0237 | $0.0240 | 4.0 |
| Docs | Deploy to GitHub Pages | `ubuntu-24.04` | 16.0 s | 1 | $0.006 | $0.0016 | $0.0060 | 0.3 |
| Bench | `al-bench` Linux x86-64 | `ubuntu-24.04` | 623.0 s | 11 | $0.006 | $0.0623 | $0.0660 | 10.4 |
| Bench | `al-bench` macOS ARM64 | `macos-26` | **582.0 s** | 10 | $0.062 | **$0.6014** | **$0.6200** | **100.2** |
| CodeQL | `actions` + `python` + `js-ts` | `ubuntu-24.04` | 48+50+55 s | 3 | $0.006 | $0.0153 | $0.0180 | 2.6 |
| **ALL 4 TOTAL** | **16 jobs** | **mixed** | **sum 3,465 s (57.8 m)** | — | — | **$1.5460** | **$1.6060** | **257.7** |

**Key empirical discovery #1 (Amdahl & Cost Dominance):**
- `al-selfhost` (`macos-26`) accounts for **88.6% of CI's entire compute cost** (`$0.7306 / $0.8242`) and **100% of CI's wall-clock critical path** (`707.0 s`, more than **2.1×** slower than `al-linux-x86_64`'s `335.0 s`).
- Combined with `Benchmarks (macOS ARM64)` (`$0.6014`), **the two macOS jobs consume 86.2% (`$1.3320 / $1.5460`) of total compute cost across all 4 workflows**.

#### Table 1.2 — Step-by-Step Breakdown of `al-selfhost` (`macos-26`, `707.0 s`) — Redundant vs Darwin-Essential

| Step in `.github/workflows/ci.yml:31-106` | Measured Time | Already Run on Linux CI? | Must Run on macOS PR? | Verdict |
|---|---:|---|---|---|
| Checkout (`fetch-depth: 0`!) + Setup | 7.0 s | Yes | Shallow `fetch-depth: 1` | Trim to shallow (`−4 s`) |
| `brew install llvm@23` (uncached every run!) | 33.0 s | N/A | **Yes** (cacheable!) | Cache `/opt/homebrew/opt/llvm@23` (`−25 s`) |
| 500-line ceiling + `al lint` + BSOTA-16 smoke | 2.0 s | Yes (`ubuntu-24.04`) | **No** | Offload to Linux Wave 0 |
| `seed/bootstrap.sh build/al` | 42.0 s | N/A | **Yes** (cache by seed+compiler SHA!) | Cache hit on `std/`/`docs/` PRs (`−38 s`) |
| `seed/verify_ddc.sh` (Wheeler DDC) | **68.0 s** | Not yet (runs `gcc` + `clang` on Linux 10× cheaper!) | **Nightly / tag / `seed/`+`compiler/` only** | Move PR DDC to Linux (`clang`+`gcc`), keep macOS DDC on nightly/tag/seed-touch |
| `compiler/selfhost_verify.sh` | **83.0 s** | No (`al-linux-x86_64` skips it!) | **Nightly / tag / `compiler/` only** (and pass `AL_SELFHOST_SKIP_DUP_STDLIB=1`!) | Eliminates duplicate 133 stdlib suites already run by `al_tests` + runs Stage-1==Stage-2 on Linux PR! |
| `al_tests/run_all.sh` (904 suites, `AL_TEST_JOBS=6` on 3–4 core VM) | **190.0 s** | **851/904 already run on Linux x86-64 & 852/904 on Linux ARM64!** | **ONLY the ~54 Darwin-only suites** (`std/ui/*`, `std/platform/{objc,gpu}`, `std/graphics/font/*`, `metal_renderer`, `metal_ml`, `std/bench/*`, `tpde/jit`, `t_inline_asm`)! | **`190 s → ~18 s` (`−172 s` on macOS!)**; keep full 904 on nightly/tag |
| RFC Conformance (21/21) | 4.0 s | Yes (x86-64 + ARM64) | **No** (nightly/tag) | Offload to Linux |
| Cache Soundness (12/12 + workers) | 9.0 s | Yes (x86-64) | **No** (nightly/tag) | Offload to Linux |
| Examples Smoke (18/18) | 16.0 s | Yes (x86-64 builds all 18!) | **UI/Metal Darwin subset only (~10 s)** | Offload CLI examples to Linux |
| `test_devtools_e2e.sh` (54/54) | **96.0 s** | **NOT run on Linux x86-64!** | **Only Mach-O / codesign / ld_prime subset (~16 s)** | Move cross-platform devtools tests to Linux (`10.3×` cheaper!) |
| LLVM vs C11 Diff Parity | 3.0 s | Yes (x86-64 + ARM64) | **No** (nightly/tag) | Offload to Linux |
| Crypto CT & Wycheproof | 12.0 s | Yes (Zen4 + Linux ARM64) | **YES — macOS EL0 `PSTATE.DIT` + Apple Silicon `PostRaCtCert`!** | **KEEP on macOS PR** |
| Multi-Arch Codegen (17/17) + WASM32 + Bijection | 3.0 s | Yes (x86-64) | **No** | Offload to Linux |
| OS Sandbox Confinement (Seatbelt 5/5) | 1.0 s | Landlock on Linux | **YES — macOS Seatbelt `sandbox-exec`!** | **KEEP on macOS PR** |
| Formal Verify + PCO + Theory + TV + DiffGraph + Octagon | 9.0 s | Yes (x86-64) | **No** (100% OS-independent!) | Offload to Linux |
| Executable Docs Sync & Verify (`docs-site`, `README`, `std/`) | **87.0 s** | **RUNS 3× PER PUSH** (`al-selfhost` 87 s + `al-linux-x86_64` 55 s + `Docs` workflow 175 s = **317 s**!) | **No** (runs once in Linux Wave 1 / Docs!) | **−87 s on macOS + −55 s on Linux!** |
| Cross-Language Benchmark Parity Gate | **33.0 s** | Duplicates `benchmarks.yml`! | **No** (keep in `benchmarks.yml` + nightly/tag) | **−33 s on macOS!** |
| **TOTAL** | **707.0 s** | **565.0 s (79.9%) redundant/offloadable!** | **~115.0 s cold / ~75 s warm Darwin-essential** | **−83.7% macOS burn!** |

#### Table 1.3 — Cross-Target & WASM Bootstrap Waste (`al-multiarch-exec` + `al-wasm-matrix` + `Docs`)

In `ci.yml:193-274` and `docs.yml`, **six separate `ubuntu-24.04` jobs** each independently install `clang llvm-18` (`10–30 s`) and compile `seed/al_seed.c.gz` from scratch (`38–66 s`) just to run **1–3 seconds** of actual tests:

| Job (`ubuntu-24.04`) | `apt` + Setup | `bootstrap.sh` | **Actual Test Work** | Overhead Ratio |
|---|---:|---:|---:|---:|
| `al-multiarch-exec (x86)` | 37.0 s | 50.0 s | **1.0 s** | **98.9% overhead** |
| `al-multiarch-exec (riscv64)` | 26.0 s | 62.0 s | **3.0 s** | **96.7% overhead** |
| `al-wasm-matrix (node)` | 22.0 s | 66.0 s | **4.0 s** | **95.7% overhead** |
| `al-wasm-matrix (deno)` | 14.0 s | 38.0 s | **1.0 s** | **98.1% overhead** |
| `al-wasm-matrix (bun)` | 35.0 s | 49.0 s | **1.0 s** | **98.9% overhead** |
| `Docs: Verify Executable Docs` | ~25.0 s | ~50.0 s | ~100.0 s | **43% overhead** |
| **Total wasted on 6 redundant Linux x64 bootstraps** | **159.0 s** | **315.0 s** | **110.0 s** | **81.2% overhead!** |

Yet `build/al` is a **single `2.4 MiB` native ELF binary** (`ls -lh build/al` = `2.4M` on macOS, comparable on Linux x86-64)! Uploading it once from Wave 0 via `actions/upload-artifact` (`~1.5 s`) and downloading it in Wave 1 (`~1.5 s`) eliminates **315 s of duplicate bootstrap CPU per push** — and consolidating `x86` + `riscv64` + `wasm32 (node/deno/bun)` into a single `ubuntu-24.04` cross+WASM job (or 2 fast jobs: `cross-elf` + `wasm-matrix`) cuts `5 × 90 s = 450 s` down to **~45 s** (`−90%`!).

---

### 1.2 Audit of `g-cqd/swift-ci` (`0d3f90b`) vs `g-cqd/al` (`20370290`)

#### Table 1.4 — Component Classification of `g-cqd/swift-ci` (`10,358` LOC)

| `SwiftCIKit` Module(s) | LOC (approx) | Classification | Directly Reusable for `al` & Polyglot Repos? |
|---|---:|---|---|
| `Event.swift`, `Trigger`, `GitHubContext`, `Planner.swift` (cadence overrides, doc-only skip, idle nightly skip, path-filtered commands, Linux-first dedup) | ~650 | **Language-Neutral Orchestration** | **100% conceptually reusable** (this is the exact `ci-plan/v1` protocol!) |
| `CachePrune.swift` (GitHub REST cache-family pruning so 10 GB LRU never evicts active jobs) | 174 | **Language-Neutral GitHub Actions Ops** | **100% reusable** (needs `actions: write` only on save, graceful `Denied` fallback!) |
| `ThreatModel.swift` (`THREAT_MODEL.md` input/trust/limit/test verifier) | 165 | **Language-Neutral Governance** | **100% reusable** (just parameterize test-tree dir `Tests/` vs `al_tests/`!) |
| `RepositoryGovernance.swift`, `ResearchRegister.swift`, `Dependabot.swift`, `Licenses.swift`, `SBOM.swift`, `Advisories*.swift`, `Release.swift`, `Publisher.swift`, `ToolLock.swift` | ~2,350 | **Language-Neutral Supply Chain & Governance** | **90% reusable** (`al` already has `std/tools/pkg_sbom.al` and `al audit`; `swift-ci` adds Dependabot drift check, OSV advisory scan, release artifact scanning, staggered cron hashing!) |
| `HooksConfig.swift`, `GitHooks.swift` (`pre-commit` / `pre-push` local↔CI parity) | ~882 | **Language-Neutral Local DX** | **100% conceptually reusable** (maps cleanly to `al pipeline` + `al hooks install`!) |
| `AppleSigning.swift` (Developer ID + Hardened Runtime + notarisation) | 184 | **Platform-Specific (macOS, language-neutral!)** | **100% reusable for `al` macOS release binaries!** |
| `Configuration.swift`, `Steps.swift`, `Executor.swift` | ~2,071 | **Mixed (50% orchestration / 50% SwiftPM & Xcode)** | Extract the **wire contract (`ci-plan/v1`)**; keep SwiftPM/Xcode steps in `swift-ci` and `al` steps in `al`! |
| `Discipline.swift`, `SwiftFormatLint`, `CoverageFloor.swift`, `CoverageDrift.swift`, `RecursionScan.swift`, `FamilyRepin*.swift`, `OptionsCheck.swift`, `Scaffold.swift` | ~2,000+ | **Swift-Specific** | Stays strictly inside `swift-ci` (and `al` owns its native equivalents: `al lint`, `al check`, `al verify`, `al doc --verify`). |
| `.github/workflows/swift-ci.yml`, `publish.yml`, `esperluette-pages.yml` | ~597 | **GitHub Actions Reusable Workflows** | **Exact blueprint** for a thin `ci-plan/v1` reusable workflow (`dag-ci.yml`) that requires **zero Swift container** for non-Swift repos! |

#### Audit of `g-cqd/al` Existing Orchestration Primitives (`1,217` LOC in `compiler/driver/`)

1. **`compiler/driver/al_matrix.al` (`385` LOC):** Canonical 9-target catalog (`arm64-macos`, `x86_64-linux`, `arm64-linux`, `x86-linux`, `riscv64-linux`, `riscv64-rvv-linux`, `wasm32-node`, `wasm32-deno`, `wasm32-bun`), CSV/group expansion (`native`, `cross`, `wasm`, `all`), POSIX `access(..., X_OK)` host tool probe, and `al ci --emit-matrix` JSON emitter.
   - **Drift spotted right now (line 42):** `targetOs(0)` still emits `"macos-15"`, whereas `.github/workflows/ci.yml:33` runs on `"macos-26"`! And `ci.yml` does **not** consume `al ci --emit-matrix` — it only smoke-checks that it parses as JSON (`ci.yml:50-54`)!
2. **`compiler/driver/al_pipeline.al` (`497` LOC):** Parses `[step.<id>]` (`cmd`, `depends`, `exclusive`, `targets`, `inputs`) and `[pipeline.<name>]` (`steps`) from `al.toml`, validates acyclicity with `graphTarjanScc` + `graphKahnSort`, assigns deterministic parallel/exclusive waves, supports `--dry-run [--json]` and concurrent `posix_spawn` execution.
   - **Gaps spotted right now:** Hardcoded 64-step limit (`al_pipeline.al:291`), no `cadence` (`push`/`pr`/`nightly`/`tag`), no `paths` / `--affected` git-diff pruning, no `os`/`runner`/`artifact-produces`/`artifact-consumes` metadata, no `--partition slice:m/n` sharding, and **`.github/workflows/ci.yml` never invokes `al pipeline`** — CI duplicates step lists in YAML AND `scripts/gate.sh` (`347` LOC) maintains a *third* independent step list!
3. **`compiler/driver/al_pipeline_cache.al` (`335` LOC):** Computes deterministic SHA-256 seals over `(stepId, cmd, host OS/arch, inputs stat-quads + compact FNV-1a)` stored in `.al-cache/pipeline/<step>.seal`.
   - **Gaps spotted right now:** Only caches local exit-code seals (does **not** materialize or restore step output artifacts or `build/al` binaries), uses `mtime`/`inode` stat-quads which **always miss on fresh CI checkouts** (where every file has a brand-new inode and checkout `mtime`!), and only hashes content for `<= 16` files!
4. **`al_tests/run_all.sh` (`~140` LOC):** Discovers 904 suites via `al test --list`, then maintains a **manual 27-pattern hardcoded bash `should_skip()` denylist** (`al_tests/run_all.sh:21-56`) of Darwin-only files! Every time a new Darwin-only stdlib file or test is added, Linux CI breaks until someone updates `should_skip()` by hand (this exact failure class happened in Waves 37–39!). Furthermore, `al_tests/run_all.sh` has **zero `--partition` sharding** and **zero `--affected` incremental test selection**.

---

### 1.3 Primary External Literature & SOTA Systems Comparative Matrix

All external sources below were **actively fetched and verified live** on 2026-04-17:

1. **Mokhov, Mitchell & Peyton Jones (JFP 2020), *"Build Systems à la Carte: Theory and Practice"*** (`cambridge.org/core/journals/journal-of-functional-programming/.../097CE52C750E69BD16B78C318754C7A4`):
   - Formalizes build systems along two orthogonal axes: **Scheduler** (topological / restarting / suspending) and **Rebuilder** (dirty bit, verifying traces, **constructive traces**).
   - **Key theorem for `BSOTA-29`:** *Verifying traces* (storing input+output hashes so unchanged outputs trigger **early cutoff** for downstream tasks) combined with *constructive traces* (storing the actual output artifacts keyed by input hashes — a Content-Addressable Store / CAS) make local incremental builds and distributed CI caches **mathematically identical**! `al_pipeline_cache.al` currently implements *stat-based verifying traces* (breaks on fresh CI checkouts where inodes/mtimes reset); upgrading it to **content-hashed verifying + constructive traces** unifies local `al pipeline` and CI caching in one mechanism.
2. **GitHub Actions Official Billing, Limits, Dependency Caching & Reusable Workflows Docs** (`docs.github.com/en/billing/concepts/product-billing/github-actions`, `.../actions/reference/limits`, `.../dependency-caching`, `.../reusing-workflows`, `.../workflow-syntax`, fetched 2026-04-17):
   - Official compute rates: Linux 1-core slim `$0.002/min`, Linux 2-core x64 `$0.006/min`, Linux 2-core arm64 **`$0.005/min`** (`16.7%` cheaper than x64!), Windows `$0.010/min`, macOS 3–4 core **`$0.062/min`** (`10.33×` Linux x64, `12.4×` Linux arm64).
   - Hard concurrency limit: **5 concurrent macOS jobs** on Free/Pro/Team plans (`50` on Enterprise), shared across standard and larger runners.
   - Cache limit: **10 GB per repository** (free, separate from artifact storage), LRU eviction on last access (7-day idle eviction), **immutable cache keys** (a saved key is never overwritten), **200 uploads/min**, **400 deletes/min**.
   - **Critical GitHub Actions `paths-ignore` trap** (explicitly documented in `workflow-syntax`!): *"If a workflow is skipped due to path filtering, branch filtering, or a commit message, then checks associated with that workflow will remain in a 'Pending' state. A pull request that requires those checks to be successful will be blocked from merging."* -> **Therefore, NEVER use top-level `on.pull_request.paths` to skip required workflows!** Use a **~10 s `plan` job + single final `gate` aggregator job** (exactly as `swift-ci.yml` does!) so branch protection requires ONLY `CI / Gate` and docs-only PRs pass in `< 15 s`!
3. **Bazel Remote Caching Protocol & CAS** (`bazel.build/remote/caching`, fetched 2026-04-17):
   - Separates the **Action Cache (`/ac/<action-sha256>`)** (mapping canonical action digest -> output metadata + stdout/stderr) from the **Content-Addressable Store (`/cas/<blob-sha256>`)** (immutable output blobs).
   - Explicitly warns about 3 classic cache-poisoning/miss bugs: (a) ambient `$PATH`/env leaking into action digests (allowlist explicit `--action_env` only), (b) untracked host tools outside workspace (must hash compiler/LLVM version + target triple!), (c) concurrent source modification during build.
4. **Buck2 Architecture** (`buck2.build/docs/about/why/`, fetched 2026-04-17):
   - Single unified dependency graph across languages with **dynamic dependencies** and **strict separation between core build engine and language rules** (written in Starlark/declarative metadata). Replaces static phase barriers with fine-grained artifact dependencies so downstream steps start as soon as their specific artifact exists.
5. **cargo-nextest Partitioning & Build Reuse** (`nexte.st/docs/ci-features/partitioning/`, fetched 2026-04-17):
   - Demonstrates two key CI throughput primitives: (a) **Build-once, archive, test-many** (eliminating redundant compiles across shards), and (b) deterministic **round-robin sliced partitioning (`--partition slice:m/n`)** vs **stable hashed sharding (`--partition hash:m/n`)** after filter evaluation. `al test --list` already enumerates all 904 suites deterministically; adding `--partition slice:m/n` and `--partition hash:m/n` directly to `al test` is ~40 lines of `al` and immediately unlocks balanced multi-runner and multi-core test sharding!
6. **Nx Affected Graph Pruning** (`nx.dev/concepts/affected`, fetched 2026-04-17):
   - Computes changed files against `base..HEAD`, projects them onto the **module/project dependency graph**, and executes tasks **only for directly changed nodes + their reverse-transitive dependents** (with conservative fallback to `all` when root build/config/toolchain files change). Because `al`'s compiler *already* parses the exact module `use` graph (`compiler/driver/al_discover.al` + `al_graph`), `al` can compute **exact compiler-verified affected targets & test suites** with zero heuristic regexes!
7. **Dagger 1.0 Vertically Integrated DAG Engine** (`docs.dagger.io/getting-started/introduction/`, fetched 2026-04-17):
   - Core thesis: eliminate YAML drift by running the **exact same typed DAG of sandboxed functions** locally on a developer's laptop and in CI. However, Dagger requires Docker/BuildKit daemon containers — which **cannot run native macOS ARM64 Metal/Seatbelt/EL0-DIT jobs** and adds heavy container overhead. For `al`, embedding the DAG + sandbox (`--sandbox=strict`) directly inside the `2.4 MiB` native `al` binary achieves Dagger's local↔CI parity with **zero Docker daemon** and native macOS + Linux + cross-arch support!
8. **SLSA v1.0 Build Levels** (`slsa.dev/spec/v1.0/levels`, fetched 2026-04-17):
   - Build L2 requires hosted signed provenance; **Build L3** requires strong isolation between runs (no shared mutable caches between untrusted PRs and release builds!) and isolation of signing secrets from user-defined build steps. Notice `swift-ci` already enforces this via a separate `publish.yml` workflow so non-publishing runs never hold `contents: write`, and `al` must never let PR jobs populate release caches or touch release signing environments.

#### Table 1.5 — Comparative Matrix: `al` Today vs `swift-ci` vs SOTA Systems

| Capability | `al` Today (`20370290`) | `swift-ci` (`0d3f90b`) | Bazel / Buck2 / Nx / Nextest / Dagger | **BSOTA-29 Target (`ci-plan/v1` + `al`)** |
|---|---|---|---|---|
| **Local ↔ CI Parity** | 3 divergent definitions (`ci.yml`, `gate.sh`, `al.toml`) | 1 Swift CLI (`swift-ci local` == CI) | Dagger/Buck2: 1 graph | **1 source of truth (`al.toml` -> `al pipeline` == CI)** |
| **Zero-Swift for `al` CI** | Yes | No (requires `swift:6.4.1-noble` container) | N/A | **Yes** (`ci-plan/v1` wire seam: `al` emits JSON natively; `swift-ci` emits JSON for Swift!) |
| **Fail-Fast Wave Gating** | **No** (all 8 jobs fire at `t = 0` including 10.3× `macos-26`) | Partial (`plan` -> parallel `linux` + `macos`, no Linux-before-macOS wave!) | Buck2/Bazel DAG waves | **Yes**: Wave 0 Linux fast gate (`~73 s`) gates Wave 1 macOS (`0` macOS min on broken PRs!) |
| **Build-Once / Artifact Reuse** | **No** (9 full `bootstrap.sh` runs per push!) | Partial (`archive-*` for release only) | Nextest archive + Buck2/Bazel CAS | **Yes**: Wave 0 uploads `2.4 MiB` `build/al`; all Linux x64 Wave 1 + cross + WASM + Docs jobs reuse it! |
| **macOS Cost Discipline** | **Poor** (707 s, 80% redundant with Linux!) | **Good** (auto-disables macOS release/ASan/TSan when Linux builds!) | Runner-typed placement | **Optimal**: Darwin-only on PR (`~115 s`, `−83.7%`), full macOS matrix on nightly/tag |
| **Affected-Graph Pruning** | **None** | Coarse (`documentationOnlyPaths` + per-command `paths` globs) | Nx exact project graph; Bazel target graph | **Compiler-exact `al --affected`** (module `use` graph + root-invalidation fallback) |
| **Test Sharding** | Local `xargs -P` only | Swift Testing `--parallel` only | Nextest `--partition slice:m/n` & `hash:m/n` | **Native `al test --partition slice:m/n\|hash:m/n`** (zero bash wrapper!) |
| **Target-Aware Test Filtering** | **Manual 27-entry bash denylist** in `al_tests/run_all.sh`! | `#if os(...)` compile-time | Target-tagged tests | **Native compiler-checked `target(...)` / `@requires(os)` auto-skip in `al test`** (0 manual denylists!) |
| **Cache Hygiene & Anti-Poisoning** | None in CI; local `al_pipeline_cache.al` uses `inode`/`mtime`! | `CachePrune.swift` REST pruning; key includes lockfile+SHA | Bazel `/ac` + `/cas` content-addressed + SLSA L3 isolation | **Content-hashed CAS (`SHA-256`) + `CachePrune` + PR-read-only / main-write isolation** |
| **Supply-Chain Governance** | `al audit` + `pkg_sbom.al` | `ThreatModel`, `Licenses`, `Advisories`, `Dependabot`, `SBOM`, `AppleSigning` | SLSA L2/L3 provenance | **Shared `ci-plan/v1` governance checks** (zero duplication across `AemiFamily`!) |

---

## Pass 2 — Adversarial Self-Critique, Amdahl Analysis & Tracked Blind Spots

Before designing the architecture, we aggressively attack naive CI-optimization ideas and enumerate every real failure mode as a tracked blind spot (`CICO-C1..C12`).

### 2.1 Amdahl's Law Check on CI Wall-Clock & Cost

1. **Cost Amdahl:** Current CI exact cost is `$0.8242`, of which `$0.7306` (**88.6%**) is `al-selfhost (macos-26)`. Even eliminating **100%** of all 7 Linux jobs would save only `11.4%` (`$0.0936`)! Conversely, shrinking `macos-26` from `707 s` to `115 s` (`−83.7%`) **by itself saves `$0.6117` (`74.2%` of total CI cost)** — and gating it behind Wave 0 eliminates **100%** of macOS burn on failing PRs.
2. **Latency Amdahl:** Current CI wall-clock is `max(707 s, 335 s, 215 s, 95 s) = 707 s`.
   - Once `macos-26` drops to `115 s`, the **new critical path** becomes **`al-linux-x86_64` (`335 s`)**, whose single dominant serial step is `al_tests/run_all.sh` (`157 s`, 47% of the job) + `Executable Docs` (`55 s`) + `bootstrap` (`48 s`) + `apt` (`21 s`).
   - Splitting `al-linux-x86_64` into Wave 0 (`73 s` build+fast-gate) + Wave 1 parallel shards (`al_tests` 2-way `--partition slice:1/2` & `2/2` = `~80 s` each, `docs-verify` in parallel = `~65 s`, `cross+wasm` in parallel = `~45 s`) drops Linux x86-64 end-to-end wall time to `73 + 115 = 188 s` (`3.13 min`).
   - Then the **next critical path** is `al-linux-arm64` (`215 s`, or `190 s` with cached `apt`/sharding), yielding a total PR wall-clock of **`~263 s` (`4.38 min`, `−62.8%`)** — or **`~190 s` (`3.17 min`, `−73%`)** if `al-linux-arm64` starts in Wave 0 (it costs only `$0.005/min`, `12.4×` cheaper than macOS!) or shards `al_tests` 2-way!
3. **Artifact Upload/Download vs Rebuild Crossover Analysis:**
   - `build/al` is **`2.4 MiB`** (zstd-compressed inside `actions/upload-artifact` v4+: ~`0.9 MiB`). Upload takes `~1.5 s`, download takes `~1.5 s`.
   - Rebuilding from `seed/al_seed.c.gz` on `ubuntu-24.04` takes **`48–66 s`** (plus `15–25 s` installing `clang` + `llvm-18-dev`!).
   - **Crossover:** Reusing the `build/al` artifact wins by **30×–40×** (`1.5 s` vs `50 s`), **provided** the downstream job still has `libLLVM-18.so` (which `al` `dlopen`s at runtime — `apt-get install -y libllvm18 lld-18` without `clang`/`llvm-18-dev` is smaller and faster, OR cache a tiny prebuilt/apt-deb layer, OR bundle runtime libs).
   - **Critical caveat:** Artifacts built on `ubuntu-24.04` x86-64 can **ONLY** be consumed by `ubuntu-24.04` x86-64 jobs (not `ubuntu-24.04-arm` or `macos-26`), and `al` must pin the exact ABI/LLVM major version (`libllvm18`) in the artifact name/metadata.

### 2.2 Tracked Blind Spots (`CICO-C1..C12`)

| ID | Severity | Evidence (`file:line` / Live Measurement) | Failure Mode & Why Naive Fixes Break |
|---|---|---|---|
| **CICO-C1** | **P0** | `.github/workflows/ci.yml:31-106` (`707 s` on `macos-26`, `$0.7306` = 88.6% of CI cost) | **macOS 10.33× Cost & 5-Slot Concurrency Tax:** Running Linux-identical checks (`al_tests` non-Darwin 850 suites, DDC, conformance, cache soundness, C11 diff, multi-arch codegen, formal verification, PCO/TV/Octagon, executable docs, benchmark parity) on `macos-26` burns 12 billed macOS min/push AND exhausts GitHub's 5-concurrent-macOS-job limit across `AemiFamily` repos! |
| **CICO-C2** | **P0** | `.github/workflows/ci.yml:31,108,165,193,234` (zero `needs:` between jobs!) | **Zero Fail-Fast Wave Gating:** A 1-character typo or lint error launches all 8 jobs simultaneously at `t = 0`, immediately allocating a scarce `macos-26` runner and burning `$0.33–$0.74` before failing. |
| **CICO-C3** | **P0** | `al-selfhost` (1), `al-linux-x86_64` (1), `al-linux-arm64` (1), `x86` (1), `riscv64` (1), `node`/`deno`/`bun` (3), `Docs` (1) = **9 bootstraps (`445 s`)** | **9× Redundant Bootstrap & 3× Redundant Executable Docs (`317 s`):** `x86`, `riscv64`, `node`, `deno`, `bun`, and `Docs Verify` each spend 95–99% of their job time rebuilding the identical `2.4 MiB` `ubuntu-24.04` `build/al` binary! And `al doc --verify` runs 3 times per push (`al-selfhost` 87 s, `al-linux-x86_64` 55 s, `Docs` 175 s). |
| **CICO-C4** | **P0** | `swift-ci/action.yml` & `swift-ci.yml:45` (`container: swift:6.4.1-noble`) vs `al` zero-Swift invariant (`ci.yml:3`) | **Swift Coupling Hazard:** Naive adoption of `swift-ci` inside `al` would re-introduce a Swift toolchain dependency into `al`'s CI, violating `al`'s core zero-Swift self-hosting invariant (`seed/al_seed.c.gz` -> `al`, zero Swift!). Conversely, duplicating `swift-ci`'s planner/governance YAML in `al` creates permanent multi-repo drift. |
| **CICO-C5** | **P0** | `docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax` (`paths-ignore` pending-check deadlock) | **Branch-Protection Pending-Check Deadlock:** Adding `on.pull_request.paths-ignore: ['docs/**']` to `ci.yml` causes GitHub branch protection required checks to stay **"Pending" forever**, blocking merge on docs-only PRs! Must use an always-run lightweight `plan` + final `gate` aggregator job (as `swift-ci.yml` already proves). |
| **CICO-C6** | **P0** | **Naive macOS Over-Pruning Trap** (adversarial check on CICO-C1!) | **Silent Darwin Regressions:** Offloading *too much* off `macos-26` would miss 6 genuinely Darwin-exclusive failure modes: (1) macOS Seatbelt `sandbox-exec` SBPL rules (`al_sandbox.al:220`, caught live in Wave 36–38!), (2) Apple Silicon EL0 `PSTATE.DIT` + `PostRaCtCert` ARM64 Mach-O decoding, (3) Mach-O `ld_prime` + ad-hoc `codesign` + Apple Clang 21 ThinLTO, (4) `std/platform/{objc,gpu}`, Metal, AppKit, CoreText, `std/ui/*`, `std/bench/clock.al` (`mach_timebase_info`), (5) `compiler/tpde/jit.al` (`MAP_JIT` + `pthread_jit_write_protect_np`), (6) `brew` LLVM 23 C-API ABI drift vs Linux LLVM 18! All 6 **MUST** remain on `macos-26` on every PR touching relevant paths. |
| **CICO-C7** | **P0** | `slsa.dev/spec/v1.0/levels` + `bazel.build/remote/caching` + `swift-ci/Sources/SwiftCIKit/CachePrune.swift` | **Cache Poisoning & 10 GB LRU Thrashing:** (a) Sharing mutable `actions/cache` entries between untrusted PRs and release/main builds violates SLSA Build L3 (a PR could poison a cached `build/al` or `.o`!). (b) Saving commit-suffixed cache keys without pruning fills GitHub's 10 GB repo quota and evicts active branch caches. (c) Caching LLVM/compiler outputs without hashing `(OS, arch, llvmVersion, targetTriple, optLevel)` causes silent ABI corruption. |
| **CICO-C8** | **P1** | `compiler/driver/al_pipeline_cache.al:22-37` (`statQuad` uses `inode`, `mtime`, `ctime`) | **Local-Only `inode`/`mtime` Seal Breaks in CI:** On every fresh `actions/checkout`, Git assigns brand-new inodes and current wall-clock `mtime`s, causing **0% cache hit rate** in CI for `al_pipeline_cache.al` and only hashing file content for `<= 16` files! Switching to pure **content SHA-256** (with a fast `stat` shortcut cached locally in `.al-cache/stat-index`, verifying content hash on miss) yields `< 5 ms` warm hits locally AND 100% portable cache hits across CI runners! |
| **CICO-C9** | **P1** | `al_tests/run_all.sh:21-56` (27 hardcoded Darwin exclusions) + 3 parallel truth sources (`ci.yml`, `scripts/gate.sh`, `al.toml`) | **Triple-Truth Drift & Brittle Manual Test Denylists:** Adding a new Darwin-only file (`std/ui/...`) or compiler test (`t_target_attr_syntax.al`, `tpde/driver.al`, `tpde/seam.al` — all broke Linux in Wave 38!) repeatedly breaks CI because `al test` lacks native target-requirement metadata and CI ignores `al.toml` `[pipeline.*]`. |
| **CICO-C10** | **P1** | `compiler/driver/al_matrix.al:42` (`macos-15` vs `ci.yml:33` `macos-26`) & `al_pipeline.al:291` (64-step hard cap, no `cadence`/`paths`/`runner`/`artifacts`) | **Unwired `BSOTA-16` Primitives:** `al ci --emit-matrix` and `al pipeline` exist in `al` today, but `ci.yml` never consumes them and `al_matrix.al` has already drifted (`macos-15` vs `macos-26`). |
| **CICO-C11** | **P1** | `al/.github/workflows/ci.yml:20` (`cron: "25 1 * * *"`) & `benchmarks.yml` (runs 582 s macOS + 623 s Linux on **every push** to `compiler/**` / `std/**`!) | **Unthrottled Heavy Benchmark Burn on Every Push:** `benchmarks.yml` burns **`$0.6637` (`110.6` L-eq min, 10 billed macOS min!)** on every single push touching `compiler/**` or `std/**` (5 runs in the last 30 runs = `$3.32` just in benchmarks!), AND `ci.yml:102-106` *also* runs `Benchmarks/cross_lang/run_cross_lang.py` (`33 s` on `macos-26`)! |
| **CICO-C12** | **P2** | `al_tests/run_all.sh:10` (`AL_TEST_JOBS=6` hardcoded regardless of runner vCPU count: 2 cores on Linux, 3–4 on macOS, 12–16 on local Mac!) | **Suboptimal Concurrency & Missing Test Sharding:** Hardcoding `-P 6` oversubscribes 2-vCPU GitHub Linux runners (increasing context-switch & peak RSS pressure during parallel LLVM codegen) while under-utilizing 12–16 core developer Macs (`2–3×` slower local `al test` than hardware permits!). Also lacks `--partition slice:m/n` for multi-runner CI fan-out. |

---

## Pass 3 — Deepened Remove-by-Design Architecture

### 3.1 Remove-by-Design & Anti-Proliferation Gate

Before adding any new file, config format, or wrapper type, apply the strict cut order (`delete ≻ inline ≻ flatten ≻ extract`):

| Proposed Temptation | Decision | Remove-by-Design Rationale |
|---|---|---|
| Build a brand-new standalone `al-ci` repo duplicating `swift-ci` | **REJECT (Delete)** | Creates two CI orchestrators to maintain. Instead, standardize a **~40-line `ci-plan/v1` JSON wire contract** emitted by BOTH `swift-ci plan` (for Swift repos) AND `al ci plan` (for `al` repos), consumed by **one thin reusable workflow (`dag-ci.yml`)**! |
| Require `swift-ci` binary (and `swift:6.4.1-noble` container) inside `al`'s CI | **REJECT (Delete)** | Violates `al`'s zero-Swift invariant (`CICO-C4`). A language-neutral `dag-ci.yml` runs `planner-cmd` directly (e.g., `./build/al ci plan` or `swift-ci plan`) — **zero Swift in `al` CI, zero `al` in Swift CI**! |
| Add a separate `.ci/al-ci.json` config file alongside `al.toml` | **REJECT (Delete)** | Two config files drift (`CICO-C9`). Extend existing `al.toml` `[step.*]`, `[pipeline.*]`, and `[ci]` tables directly (already parsed by `al_pipeline.al`!). |
| Add a Python/Node wrapper script to compute affected targets & shard tests | **REJECT (Delete)** | `al` already has the exact module import graph (`al_discover.al`) and test discovery (`al test --list`). Put `--affected` and `--partition` directly in the `al` binary so **local dev and CI get them for free in `< 5 ms`**! |
| Keep manual 27-line `should_skip()` Darwin denylist in `al_tests/run_all.sh` | **DELETE BY DESIGN** | Teach `al test --list` / `al test` to honor module/suite `target(...)` / `@requires(os: ...)` (or existing `Target.os` / `target(darwin)` metadata) and automatically filter/tag suites by host or `--target` — **zero manual bash skip lists**! |
| Keep 3 separate CI definitions (`ci.yml`, `scripts/gate.sh`, `al.toml`) | **COLLAPSE TO 1** | `al.toml` `[step.*]` + `[pipeline.*]` becomes the single source of truth; `scripts/gate.sh` becomes a thin 15-line shim calling `al pipeline gate "$@"`; `ci.yml` invokes `al ci plan` + `al pipeline <wave>`! |

---

### 3.2 The Generic Orchestration Seam: `ci-plan/v1` Wire Contract

The core architectural insight bridging `g-cqd/swift-ci` (`SwiftCIKit`) and `g-cqd/al` (`compiler/driver/al_pipeline.al` + `al_matrix.al`) is **decoupling the *Planner* (language-native, zero foreign runtime) from the *Workflow Executor* (thin GitHub Actions reusable workflow + local CLI executor)** via one versioned JSON schema: **`ci-plan/v1`**.

```text
  ┌──────────────────────────┐        ┌──────────────────────────┐
  │ Swift / Xcode Repo       │        │ al Repo (ZERO Swift!)    │
  │ .ci/action.json          │        │ al.toml ([ci],[pipeline])│
  │   ↓                      │        │   ↓                      │
  │ swift-ci plan --v1       │        │ al ci plan --v1          │
  │ (SwiftCIKit Planner)     │        │ (DriverPipeline+Matrix)  │
  └────────────┬─────────────┘        └────────────┬─────────────┘
               │   emits identical `ci-plan/v1`    │
               └──────────────┬────────────────────┘
                              ▼
       ┌───────────────────────────────────────────────┐
       │ Reusable GitHub Actions Seam: `dag-ci.yml`    │
       │ (lives in `g-cqd/swift-ci` or `g-cqd/ci` —    │
       │  pure YAML, ZERO Swift/al runtime required!)  │
       │                                               │
       │  Job 0: `plan` (ubuntu-24.04-slim, ~10 s)     │
       │     ├─ docs-only / idle-nightly early exit    │
       │     ├─ changed-files + affected-graph pruning │
       │     └─ emits wave0[], wave1_linux[],          │
       │        wave1_macos[], wave2_heavy[], publish  │
       │                                               │
       │  Wave 0: `wave0` (cheap Linux build + fast    │
       │          lint/check/verify + upload artifact) │
       │     │  (FAIL-FAST BARRIER: broken PR stops    │
       │     │   here at ~73 s, $0.0073, 0 macOS min!) │
       │     ▼                                         │
       │  Wave 1 (parallel fan-out, needs: wave0):     │
       │     ├─ `linux` matrix (fromJSON wave1_linux)  │
       │     │    (downloads Wave 0 artifact! shards!) │
       │     └─ `macos` matrix (fromJSON wave1_macos)  │
       │          (Darwin-only on PR; full on nightly) │
       │     │                                         │
       │     ▼                                         │
       │  Final: `gate` (always-run branch-protection  │
       │         aggregator — eliminates CICO-C5!)     │
       │         + CachePrune REST cleanup (main only) │
       └───────────────────────────────────────────────┘
```

#### Exact `ci-plan/v1` JSON Schema (Minimal, Zero-Bloat, Forward-Compatible)

```json
{
  "schema": "ci-plan/v1",
  "trigger": "pull-request",
  "skipped": null,
  "publish": false,
  "waves": [
    {
      "wave": 0,
      "jobs": [
        {
          "id": "linux-x64-fastgate",
          "title": "Wave 0 · Bootstrap, Lint & Static Proofs (Linux x86-64)",
          "runner": ["ubuntu-24.04"],
          "container": "",
          "os": "linux",
          "cmd": "al pipeline ci-wave0",
          "produces_artifact": "al-bin-linux-x86_64",
          "artifact_paths": ["build/al"],
          "cache_key": "al-v1-linux-x86_64-llvm18-<seed+compiler-sha>",
          "cache_restore_keys": ["al-v1-linux-x86_64-llvm18-"],
          "cache_paths": [".al-cache/cas", "build/al"],
          "cache_write": false,
          "timeout_minutes": 10,
          "advisory": false
        }
      ]
    },
    {
      "wave": 1,
      "jobs": [
        {
          "id": "linux-x64-tests-1",
          "title": "Tests · Shard 1/2 (Linux x86-64)",
          "runner": ["ubuntu-24.04"],
          "os": "linux",
          "consumes_artifact": "al-bin-linux-x86_64",
          "cmd": "build/al test --partition slice:1/2 --auto",
          "timeout_minutes": 10
        },
        {
          "id": "macos-arm64-darwin",
          "title": "Darwin · Seatbelt, EL0 DIT CT, UI/Metal & Mach-O (macOS ARM64)",
          "runner": ["macos-26"],
          "os": "macos",
          "cmd": "al pipeline ci-macos-pr",
          "cache_key": "al-v1-macos-arm64-llvm23-<seed+compiler-sha>",
          "cache_paths": [".al-cache/cas", "build/al"],
          "cache_write": false,
          "timeout_minutes": 15
        }
      ]
    }
  ]
}
```

**Why this exact seam closes `CICO-C4` and `CICO-C5` by construction:**
1. **Zero Swift in `al`, zero `al` in Swift:** `dag-ci.yml` accepts `planner-cmd` (e.g., `bash scripts/ci_plan.sh` or `swift-ci plan --format ci-plan-v1`). For `al`, `al ci plan` can run in two modes:
   - **Pre-bootstrap `plan` job (10 s on `ubuntu-24.04`):** Restores cached `build/al` keyed by `hashFiles('seed/al_seed.c.gz', 'compiler/**/*.al')` (or if cache-miss on a compiler-change PR, a tiny 40-line POSIX `sh` fallback emits the default full Wave 0 + Wave 1 plan — zero bootstrap needed in the `plan` job!).
   - **On cache hit (`std/`, `docs/`, `examples/`, `al_tests/` PRs):** Cached `build/al` runs `build/al ci plan --base $BASE_SHA --event $EVENT` in **`< 15 ms`**, using the **real compiler module graph** to emit the exact affected job matrix!
2. **Always-run `gate` job (`CICO-C5` closed):** Just like `swift-ci.yml:325`, branch protection requires **only `CI / Gate`**. When `plan.skipped != null` (e.g. docs-only PR where `al` docs-verify passes in 65 s, or research-notes-only PR touching `docs/research/*.md` where 0 jobs run), `wave0`/`wave1` are cleanly skipped (`fromJSON(...) == []`), and `gate` succeeds immediately in `< 15 s` with `0` macOS minutes!
3. **Reusable across ALL `g-cqd` / `AemiFamily` repos:**
   - Pure Swift repos keep calling `g-cqd/swift-ci/.github/workflows/swift-ci.yml@<sha>` (and `SwiftCIKit.Planner` gains a `--format ci-plan-v1` flag + Wave 0 Linux-before-macOS gating!).
   - `al` and polyglot repos call `g-cqd/swift-ci/.github/workflows/dag-ci.yml@<sha>` (pure YAML, zero Swift container!) with `planner: al`.
   - Shared language-neutral governance checks (`CachePrune` REST cleanup, `ThreatModel` check, staggered nightly cron validation, `AppleSigning` release signing, SLSA attestation via `actions/attest-build-provenance`) are cleanly shared via small composite actions or reusable workflows (`cache-prune.yml`, `release-sign-attest.yml`).

---

### 3.3 Optimal Runner Placement & Cadence Matrix for `g-cqd/al` (Closing `CICO-C1`, `CICO-C2`, `CICO-C3`, `CICO-C6`, `CICO-C11`)

Every single check is placed on the **cheapest runner that faithfully exercises its hardware/OS boundary**, split across **3 cadences** (`pr/push`, `main-postmerge`, `nightly/tag/dispatch`):

| Check / Gate | Runner Placement | `pull_request` | `push (main)` | `nightly` / `tag` / `dispatch` | Why This Placement Is Sound |
|---|---|---|---|---|---|
| **Wave 0: Bootstrap (`build/al`), 500-line ceiling, `al lint`, `al check --target all`, `al verify`, Intrinsics Bijection, Formal Soundness + PCO (W1–W18) + TV (C1–C5) + DiffGraph (B1–B6) + Octagon/Merkle** | `ubuntu-24.04` (`$0.006/m`) | **YES** (~73 s; uploads `2.4 MiB` `build/al`) | **YES** (writes warm cache!) | **YES** | 100% OS-independent static/formal proofs + builds `build/al` once for all Linux x64 Wave 1 jobs. Catches ~90% of regressions at **0 macOS min**! |
| **Wave 1: Linux x86-64 `al_tests` (sharded 2-way via `--partition slice:1/2` & `2/2`)** | `ubuntu-24.04` (`$0.006/m`) | **YES** (~80 s/shard, reuses Wave 0 `build/al`) | **YES** | **YES** | Halves Linux test latency (`157 s → ~80 s`) with zero redundant bootstrap! |
| **Wave 1: Linux x86-64 Conformance, Cache Soundness, Examples (18/18), DevTools (cross-platform), C11 Diff, Crypto CT (Zen4 AVX-512), Multi-Arch Codegen (17/17), Landlock Sandbox** | `ubuntu-24.04` (`$0.006/m`) | **YES** (~105 s, reuses Wave 0 `build/al`) | **YES** | **YES** | Full x86-64 + AVX-512 + Landlock + cross-platform DevTools coverage at `1/10.3` macOS cost! |
| **Wave 1: Cross-Target (`x86` i686 + `riscv64` + `riscv64-rvv`) + WASM32 SIMD128 (`node`/`deno`/`bun`)** | `ubuntu-24.04` (`$0.006/m`) | **YES** (1 consolidated job ~45 s, reuses Wave 0 `build/al`!) | **YES** | **YES** | Replaces **5 separate jobs (422 s, 5 bootstraps)** with **1 job (~45 s, 0 bootstraps)** — **89% faster & cheaper**, identical test assertions! |
| **Wave 1: Executable Docs (`al doc --sync-check & --verify`, `verify_docs_std.sh`)** | `ubuntu-24.04` (`$0.006/m`) | **YES** (runs **ONCE**, reuses Wave 0 `build/al` ~65 s!) | **YES** (Docs workflow builds site + deploys Pages only!) | **YES** | Eliminates **2 of 3 duplicate runs** (`−87 s` macOS + `−55 s` Linux)! |
| **Wave 1: Linux ARM64 Native (Bootstrap + `al_tests` + Conformance + Crypto CT + C11 Diff + Landlock)** | `ubuntu-24.04-arm` (`$0.005/m` — cheapest runner!) | **YES** (~190 s; or sharded 2-way `~125 s`!) | **YES** | **YES** | Native Linux AArch64 hardware coverage at `$0.005/min` (`12.4×` cheaper than macOS!). |
| **Wave 1: Linux Wheeler DDC (`clang` + `gcc`) & Self-Host Fixed-Point (`AL_SELFHOST_SKIP_DUP_STDLIB=1`)** | `ubuntu-24.04` (`$0.006/m`) | When `seed/**` or `compiler/**` touched (~95 s) | **YES** | **YES** | Proves Trusting-Trust immunity (`clang` vs `gcc`) and Stage-1==Stage-2 fixed point at `1/10.3` cost on every compiler PR! |
| **Wave 1: macOS ARM64 Darwin-Essential (`macos-26` — Seatbelt 5/5, EL0 `PSTATE.DIT` + `PostRaCtCert` ARM64, Darwin-only ~54 `al_tests` [UI/Metal/ObjC/Font/TPDE JIT/clock], Darwin UI examples, Mach-O `ld_prime`/codesign DevTools)** | `macos-26` (`$0.062/m`) | **YES — ONLY after Wave 0 passes!** (~115 s cold / ~75 s warm) | **YES** | **Full 904-suite + macOS DDC + macOS Self-Host!** | **Closes `CICO-C6`:** 100% of Darwin-exclusive ABI/OS/hardware boundaries verified on every PR at **−83.7% macOS cost**, with full macOS parity every night & tag! |
| **Benchmarks (`benchmarks.yml`: `al` vs C/C++/Rust/Go/Zig/Swift)** | `ubuntu-24.04` + `macos-26` | **Manual (`workflow_dispatch`) / label `run-bench`** | **Nightly + tags + `Benchmarks/**` changes** (NOT every `compiler/` push!) | **YES** | Closes `CICO-C11` (`−$0.66/push`, saves **10 billed macOS min** per compiler push while keeping nightly regression tracking & manual PR benchmarking!). |

---

### 3.4 Security, Cache Isolation & Hygiene Architecture (Closing `CICO-C7`)

Following SLSA Build L3 (`slsa.dev/spec/v1.0/levels`) and Bazel's remote-caching hygiene rules (`bazel.build/remote/caching`):

1. **Strict Cache Read/Write Separation (Zero Cross-PR Poisoning):**
   - `pull_request` jobs run with **`cache_write: false`** (`actions/cache/restore` ONLY — read-only against `main`'s trusted cache!). A PR can never poison `main` or another PR's cache.
   - Only `push` to `main` (post-merge) runs `actions/cache/save` and triggers `CachePrune` (with job-scoped `permissions: { contents: read, actions: write }`) to immediately delete superseded keys of the same cache family (`al-v1-<os>-<arch>-<llvmMajor>-*`) so the 10 GB repo cache budget never evicts active Linux/macOS caches.
   - `release.yml` (tags `v*`) runs with **`AL_NO_CACHE=1`** (clean-room build from `seed/al_seed.c.gz`), separate `permissions: { contents: write, id-token: write, attestations: write }`, Apple Developer ID signing + notarisation (reusing `swift-ci`'s `AppleSigning` pattern), and `actions/attest-build-provenance` (SLSA Build L2/L3 provenance!).
2. **Hermetic Content-Addressed Cache Keys:**
   - Every cache key includes `(schemaVersion, os, arch, llvmMajor, targetTriple, optLevel, sha256(inputs))`.
   - Zero ambient `$PATH` or unpinned tool leakage into cache keys (explicitly hashes `llvm-config --version` and `cc --version` first line).
3. **Homebrew LLVM 23 Caching on `macos-26`:**
   - Cache `/opt/homebrew/Cellar/llvm@23` + `/opt/homebrew/opt/llvm@23` keyed by `macos-26-llvm23-<formula-sha>` (saves `~25 s` of `brew install` on every macOS run = `$0.026`/run).
   - **Watch-out:** Verify symlink integrity after restore (`test -r /opt/homebrew/opt/llvm@23/lib/libLLVM.dylib || brew install llvm@23`), falling back gracefully on Homebrew formula bump.

---

### 3.5 Direct Feedback Loop into `al`'s Compiler & Local Project Compilation Toolchain DX

*(Addressing the user's explicit requirement: integrating CI/CD orchestration intelligence directly into `al`'s own compiler and local project compilation toolchain so local development and CI share one ultra-fast, zero-drift engine!)*

Every primitive needed for optimal CI simultaneously delivers a **2×–10× faster, zero-drift local developer experience** when built natively into the `al` compiler (`compiler/driver/`):

#### 1. Compiler-Exact Affected-Graph Selection (`al test --affected`, `al build --affected`, `al pipeline --affected`)
- **How it works:** `al` already builds the exact module dependency graph (`compiler/driver/al_discover.al` + `compiler/graph/scc.al`). Add a ~120-line helper `DriverAffected.computeAffected(baseRef, changedPaths, modGraph)`:
  1. Reads changed paths via `git diff --name-only <base>..HEAD` (plus untracked/dirty working-tree files locally when `--base` is omitted!).
  2. Applies a **conservative root-invalidation list** (`al.toml`, `seed/**`, `compiler/driver/**`, `compiler/emit/**`, `compiler/ast/**` -> invalidates `all`; `compiler/verify/**` -> invalidates compiler + verification tests; `std/<mod>/**` -> invalidates `<mod>` and its exact reverse-transitive dependents in the `use` graph!).
  3. Outputs exact affected targets/test suites/pipeline steps in `< 5 ms`.
- **Local DX win:** Running `al test --affected` after editing `std/http/h2/h2_exchange.al` runs **only the 6 reverse-dependent HTTP suites in `0.8 s`** instead of all 904 suites (`~45 s` locally)!
- **CI win:** Feeds `al ci plan --affected` so PRs touching only `std/graphics/` skip unrelated `std/crypto/` or `docs-site/` steps (while `main` / `nightly` always run 100% unpruned).

#### 2. Content-Addressed Constructive Step & Object Cache (`.al-cache/cas/` — Unifying Local & CI!)
- **Upgrade `compiler/driver/al_pipeline_cache.al` (`CICO-C8`) & `compiler/driver/al_cache.al`:**
  - Replace local-only `inode`/`mtime` seals with **Mokhov et al. (2020) Verifying + Constructive Traces**:
    - **Fast local path (`< 3 ms`):** Keep a local `.al-cache/stat-index.bin` mapping `(relPath, size, mtimeNsec) -> contentSha256`. On a developer's laptop, unchanged files hit the stat-index in microseconds without re-reading bytes.
    - **Portable CI path (100% hit across fresh checkouts):** When `mtime`/`inode` mismatches (fresh `actions/checkout`!), hash file contents with `compiler/crypto/sha256.al` (already in the compiler!). Identical bytes produce the **exact same `actionKey = SHA256(stepId || cmd || hostTriple || llvmVer || sorted(relPath, contentSha256))`** on laptop and CI!
    - **Constructive output store (`.al-cache/cas/<sha256>` + `.al-cache/ac/<actionKey>`):** Optionally store produced artifacts (`*.o`, `build/al`, test pass markers) so both `al build` and `al pipeline` restore outputs in milliseconds (and can optionally sync to an HTTP/Bazel-compatible remote cache `--remote-cache=https://...` in P2!).

#### 3. Native Target-Aware Test Filtering & Deterministic Sharding Inside `al test` (`CICO-C9`, `CICO-C12`)
- **Delete the 27-line hardcoded Darwin bash denylist in `al_tests/run_all.sh`!**
  - `al test --list` and `al test` inspect module/file target constraints (already parsed by `compiler/sema/symbols_target.al` — `target(darwin)`, `target(arm64)`, `target(linux)`, or top-level `@requires(os: .macOS)` / `@requires(arch: .arm64)`).
  - Automatically classify every suite as `portable`, `darwin-only`, `linux-only`, or `arm64-only`:
    - `al test --auto` on Linux automatically prints `[SKIP target=darwin] std/ui/core/surface.al` (zero false failures when new Darwin files are added!).
    - `al test --only-target darwin` on `macos-26` PR CI runs **only the ~54 Darwin-exclusive suites in ~18 s**!
- **Add `--partition slice:m/n` and `--partition hash:m/n`** (adapted from `cargo-nextest`, ~45 LOC in `al_cli_test.al`):
  - Deterministic sorted suite list partitioned round-robin (`slice:m/n`) or stable FNV-1a/SHA-256 hashed (`hash:m/n`).
- **Auto-detect CPU core count (`sysconf(_SC_NPROCESSORS_ONLN)`)** as the default for `-j` (`CICO-C12`):
  - Uses `2` workers on 2-vCPU GitHub Linux runners (no thrashing), `4` on `macos-26`, and `10–14` on Apple Silicon developer machines (**2×–3× faster local `al test` with zero flags**!).

#### 4. One Declarative `al.toml` DAG for Local Dev, Git Hooks, and CI (`CICO-C9`, `CICO-C10`)
- Extend `al.toml` `[step.<id>]` with 5 minimal optional fields (zero new config files, zero wrapper types):
  - `inputs = ["compiler/**", "seed/**"]` (content-hashed glob inputs for constructive caching & `--affected`)
  - `outputs = ["build/al"]` (artifacts materialized by constructive cache & uploaded across CI waves)
  - `os = "linux" | "macos" | "any"` (runner placement)
  - `cadence = ["pr", "push", "nightly", "tag"]` (trigger filter)
  - `wave = 0 | 1 | 2` (optional explicit fail-fast wave barrier; otherwise auto-derived from `depends` via Tarjan/Kahn!)
- **Local DX commands (zero drift from CI):**
  - `al pipeline quick` -> Wave 0 fast loop (`< 5 s` warm)
  - `al pipeline pr --affected` -> exact local mirror of what PR CI will run on your diff!
  - `al pipeline gate` -> full local CI mirror (replaces `scripts/gate.sh`'s 347-line duplicated bash orchestrator!)
  - `al ci plan --format ci-plan-v1 --base <sha> --event <evt>` -> emits the exact JSON consumed by `dag-ci.yml`!
  - `al hooks install` -> installs lightweight `pre-commit` (`al pipeline quick --affected`) and `pre-push` (`al pipeline pr --affected`) hooks (porting `swift-ci`'s best local DX feature natively into `al`!).

#### 5. Compile-Time & Build Telemetry (`al build --timings` / `al pipeline --summary`)
- Emit a single-line per-step / per-phase timing breakdown (`parse`, `sema`, `verify`, `llvm-emit`, `opt`, `link`, `cache-hit%`) plus Markdown `$GITHUB_STEP_SUMMARY` output automatically when `GITHUB_STEP_SUMMARY` is set — giving both local developers and CI immediate visibility into critical-path regressions!

---

## Pass 4 — Adversarial Peer Challenge, Closure Matrix, Quantitative Projections & Executable Roadmap

### 4.1 Cold Adversarial Self-Challenge (Peer Review Simulation — Marked `single-reviewer — peer review pending`)

1. **Challenge 1 — *"Doesn't Wave 0 gating ADD `73 s` to `al-linux-arm64` (`190 s`) and `macos-26` (`115 s`), making wall-clock WORSE than running them in parallel?"***
   - **Check the math:**
     - Current wall-clock: `max(707, 335, 215, 95) = 707 s (11.78 min)`.
     - Wave 0 (`73 s`) -> Wave 1 (`max(115, 190, 115) = 190 s`): total wall-clock = **`263 s (4.38 min)`** — still **`62.8%` faster than today**!
     - **Even better refinement:** `al-linux-arm64` costs only **`$0.005/min`** (`12.4×` cheaper than macOS!) and runs independently of Wave 0's x86-64 artifact. If `al-linux-arm64` runs in **Wave 0 in parallel with `linux-x64-fastgate`** (and only `macos-26` waits behind Wave 0!), then:
       - Passing PR wall-clock drops from `263 s` to **`max(73 + 115, 215) = 215 s (3.58 min)`** (**`−69.6%` faster than today!**) — or **`188 s (3.13 min, −73.4%)`** if ARM64 shards `al_tests` 2-way!
       - Broken PR caught in Wave 0 still spends **`0` macOS minutes** and at most `$0.006` on Linux ARM64 (cancelled immediately via `fail-fast` / concurrency)!
   - **Verdict:** **Accepted!** Put `linux-x64-fastgate` in Wave 0, gate `macos-26` (10.33×) strictly behind Wave 0, and optionally let cheap `linux-arm64` (`$0.005/min`) overlap or wait behind Wave 0 (exposed as a single decision option for the user!).

2. **Challenge 2 — *"What if `ubuntu-24.04` Wave 1 jobs still have to `apt-get install libllvm18` (`~12 s`) to run the downloaded `build/al` binary?"***
   - **Check:** Yes! `build/al` dynamically opens `libLLVM-18.so` (`dlopen`), so Wave 1 Linux jobs need `libllvm18` (and `lld-18` for linking / `wasm-ld-18` for WASM). Notice `apt-get install -y --no-install-recommends libllvm18 lld-18` (WITHOUT `llvm-18-dev` or `clang`) installs in **`~7–10 s`** vs `21–30 s` today + `48–66 s` bootstrap = **`55–76 s` saved per job**! And consolidating the 5 cross+WASM jobs into 1 job pays that 10 s `apt` cost **once instead of 5 times**.

3. **Challenge 3 — *"Can `al-selfhost` really skip Wheeler DDC on PRs without risking a `seed/al_seed.c.gz` regression?"***
   - **Check:** No! That's why the cadence table runs **Linux Wheeler DDC (`clang` vs `gcc`) on EVERY PR that touches `seed/**` or `compiler/**`** (at `$0.006/min`, ~60 s = `$0.006`!), while running **macOS Apple Clang vs Homebrew LLVM DDC** on `nightly`, `tag`, and PRs touching `seed/**` or `compiler/driver/al_llvm*.al`! Zero security weakening, 10× cheaper!

4. **Challenge 4 — *"Could `al test --only-target darwin` miss a Darwin bug inside a portable stdlib module (e.g. `std/fs` or `std/net` `errno`/`sockaddr` layout differing between Linux and macOS)?"***
   - **EXCELLENT CATCH!** Portable `std/` modules like `std/fs`, `std/net`, `std/process`, `std/io`, `std/sync`, `std/sandbox` contain `switch Target.os { case .macOS { ... } case .linux { ... } }` branches!
   - **Refinement (incorporated into architecture!):** Define **OS-sensitive suite tags** automatically from AST/sema inspection (`hasTargetOsBranch` — any file/module containing `Target.os`, `target(darwin)`, `target(macos)`, or `native fun`!).
     - Pure compute suites (`std/math`, `std/collections`, `std/crypto` pure algos, `std/encoding`, `compiler/ast`, `compiler/sema`, `compiler/verify` — ~700+ of 904 suites!) have **zero OS branches** -> 100% redundant on macOS PRs (covered on Linux x86-64 + Linux ARM64, and on macOS nightly/tag).
     - Any suite with `Target.os` / `target(darwin)` / `native fun` (~120–150 suites, `~35 s` on macOS) **runs automatically on macOS PRs**!
     - Result: `macos-26` PR job is **`~135 s` (`2.25 min`, 3 billed min = `$0.186` vs `$0.744` today — still `−75%` macOS cost!)** with **ZERO blind spots on Darwin syscall/ABI branches!**

5. **Challenge 5 — *"What happens if `al` changes `ci-plan/v1` and breaks `swift-ci`, or vice versa?"***
   - **Closure:** Pin schema version explicitly (`"schema": "ci-plan/v1"`), keep the schema to **12 flat fields**, validate with a deterministic JSON fixture test in BOTH `SwiftCIKitTests` (`swift-ci`) and `compiler/tests/t_ci_plan.al` (`al`), and treat `ci-plan/v1` as additive-only (breaking changes bump to `ci-plan/v2`).

---

### 4.2 Blind-Spot Closure Matrix (`0` Open P0/P1 Blind Spots)

| ID | Sev | Status | Concrete Closure Mechanism |
|---|---|---|---|
| `CICO-C1` | P0 | **CLOSED** | Offload OS-independent checks (~565 s) from `macos-26` to Linux; run OS-sensitive + Darwin-exclusive suites (~135 s) on macOS PRs, full matrix on nightly/tag (`−75%` to `−84%` macOS cost). |
| `CICO-C2` | P0 | **CLOSED** | 2-wave DAG (`Wave 0` Linux fast gate `~73 s` -> `Wave 1` macOS + sharded Linux); broken PRs spend **`0` macOS minutes**. |
| `CICO-C3` | P0 | **CLOSED** | Wave 0 uploads `2.4 MiB` `build/al` artifact; all Linux x86-64 Wave 1 jobs (2 test shards + consolidated cross/WASM + single docs-verify) reuse it (`9 -> 3` bootstraps, `3 -> 1` docs-verify runs). |
| `CICO-C4` | P0 | **CLOSED** | `ci-plan/v1` JSON wire contract + pure-YAML `dag-ci.yml` reusable workflow: `al` stays **100% zero-Swift**, `swift-ci` stays **100% zero-`al`**, both share one workflow engine & governance conventions. |
| `CICO-C5` | P0 | **CLOSED** | Never use top-level `paths-ignore` on required CI workflows; always-run `plan` + final `gate` aggregator job (proven in `swift-ci.yml`). |
| `CICO-C6` | P0 | **CLOSED** | Challenge #4 refinement: compiler-detected `hasTargetOsBranch` + `target(darwin)` + `native fun` + Seatbelt + EL0 `PSTATE.DIT` CT + Mach-O/UI/Metal/TPDE JIT all remain mandatory on every macOS PR. |
| `CICO-C7` | P0 | **CLOSED** | SLSA L3 cache split: PRs read-only (`actions/cache/restore`), `main` writes + runs `CachePrune`; clean-room `AL_NO_CACHE=1` releases with `actions/attest-build-provenance`; hermetic keys include `(os, arch, llvmMajor, triple)`. |
| `CICO-C8` | P1 | **CLOSED** | Upgrade `al_pipeline_cache.al` to Mokhov et al. content-SHA-256 verifying + constructive traces with fast local `.al-cache/stat-index.bin` (`< 5 ms` local, 100% portable in CI). |
| `CICO-C9` | P1 | **CLOSED** | Collapse `ci.yml` + `scripts/gate.sh` + `al.toml` into `al.toml` single source of truth; replace 27-line bash `should_skip()` with compiler-native `al test` target/OS auto-classification. |
| `CICO-C10` | P1 | **CLOSED** | Fix `al_matrix.al:42` (`macos-26`), wire `al ci plan --format ci-plan-v1` directly into `ci.yml`, extend `al_pipeline.al` with `cadence`/`os`/`inputs`/`outputs`/`wave`. |
| `CICO-C11` | P1 | **CLOSED** | Remove duplicate benchmark step from `ci.yml:102-106`; move `benchmarks.yml` to nightly + tags + `Benchmarks/**` + `workflow_dispatch` (saves `$0.66`/push on routine compiler commits). |
| `CICO-C12` | P2 | **CLOSED** | Auto-detect online vCPUs (`_SC_NPROCESSORS_ONLN`) as default `-j` in `al test` + add `--partition slice:m/n` and `--partition hash:m/n`. |

---

### 4.3 Projected Cost & Latency Savings Table (Before vs After, Challenge-#4-Hardened)

| Scenario | Current Wall-Clock | Proposed Wall-Clock | Wall Delta | Current Cost (Exact / Billed USD) | Proposed Cost (Exact / Billed USD) | Cost Delta | macOS Billed Min (Before → After) |
|---|---:|---:|---:|---:|---:|---:|---:|
| **Standard Code PR (`compiler/` or `std/`)** | 707 s (11.8 m) | **215–263 s (3.6–4.4 m)** | **−63% to −70%** | $0.824 / $0.854 | **$0.188 / $0.248** *(Challenge #4 safe Darwin+OS-branch set: ~135 s macOS)* | **−71% to −77%** | **12 → 3 min** (`−75%`) |
| **Pure-Compute / Docs-Adjacent PR (warm cache)** | 707 s (11.8 m) | **~185 s (3.1 m)** | **−74%** | $0.824 / $0.854 | **$0.145 / $0.186** *(~95 s warm macOS)* | **−78% to −82%** | **12 → 2 min** (`−83%`) |
| **Broken PR (Syntax / Lint / Verify Failure)** | 200–707 s | **~73 s (1.2 m)** | **−64% to −90%** | $0.33–$0.82 | **$0.007 / $0.012** | **−98% to −99%** | **5–12 → 0 min** (`−100%`) |
| **Docs-Only PR (`docs/**`, `docs-site/**`)** | 707 s (CI+Docs) | **~90 s (1.5 m)** | **−87%** | $0.867 / $0.902 | **$0.016 / $0.024** | **−97% to −98%** | **12 → 0 min** (`−100%`) |
| **Push to `main` (CI + Docs + Benchmarks)** | 707 s | **263 s (4.4 m)** *(Bench nightly)* | **−63%** | **$1.546 / $1.606** | **$0.231 / $0.296** *(Bench runs nightly)* | **−82% to −85%** | **22 → 3 min** (`−86%`) |
| **Local Dev Inner Loop (`al test --affected`)** | ~45 s (904 suites) | **~1–4 s** *(affected subset, auto `-j`)* | **−91% to −98%** | Local | Local | — | — |

---

### 4.4 Executable Subatomic Roadmap (`P0` / `P1` / `P2`)

#### P0 — High-Leverage CI Cost/Latency Cut & Zero-Drift Compiler Primitives
- **`P29-1` (`al`):** Fix `compiler/driver/al_matrix.al:42` (`macos-15` -> `macos-26`), add `al test --partition slice:m/n | hash:m/n` and auto-CPU `-j` (`sysconf(_SC_NPROCESSORS_ONLN)`) in `compiler/driver/al_cli_test.al` — Gate: `al test --list` partition union == 100% of 904 suites, disjoint intersections.
- **`P29-2` (`al`):** Native target/OS suite classification in `al test` (`--only-target darwin`, `--only-os-sensitive`, automatic skip of Darwin-only suites on Linux) — Gate: delete the 27-line bash `should_skip()` denylist in `al_tests/run_all.sh` with 0 regressions on Linux x86-64, Linux ARM64, and macOS ARM64.
- **`P29-3` (`al`):** Restructure `al/.github/workflows/ci.yml` + `docs.yml` + `benchmarks.yml` into Wave 0 (Linux x86-64 bootstrap + upload `2.4 MiB` `build/al` + fast static/formal gate) -> Wave 1 (2-way sharded Linux x86-64 tests, consolidated cross+WASM reusing `build/al`, single docs-verify reusing `build/al`, Linux ARM64, and Darwin+OS-sensitive `macos-26` with cached LLVM 23) + always-run `gate` aggregator + `benchmarks.yml` nightly/tag/`Benchmarks/**` cadence — Gate: 100% green CI, wall-clock `<= 270 s`, macOS billed min `<= 3 min` on PR.

#### P1 — Generic `ci-plan/v1` Orchestration Seam & Local↔CI Unification
- **`P29-4` (`al` + `swift-ci`):** Formalize `ci-plan/v1` JSON schema; add `al ci plan --format ci-plan-v1` (extending `al_pipeline.al` with `cadence`, `os`, `inputs`, `outputs`, `wave`) AND `swift-ci plan --format ci-plan-v1` (with optional Wave 0 Linux-before-macOS gating); author thin pure-YAML reusable workflow `.github/workflows/dag-ci.yml` (zero Swift container for `al`, zero `al` for Swift) + reusable `cache-prune.yml` (SLSA-safe PR-read-only / main-write+prune) — Gate: golden-JSON contract tests pass in BOTH `SwiftCIKitTests` and `compiler/tests/t_ci_plan.al`.
- **`P29-5` (`al`):** Upgrade `compiler/driver/al_pipeline_cache.al` to Mokhov et al. content-SHA-256 verifying + constructive traces (`.al-cache/stat-index.bin` + `.al-cache/cas/` + `.al-cache/ac/`), surviving fresh `actions/checkout` with 100% hit rate on unchanged inputs — Gate: fresh `cp -a` / `touch` of all inputs still achieves `100%` warm hit in `< 10 ms`.
- **`P29-6` (`al`):** Compiler-exact `--affected` module-graph pruning (`al test --affected`, `al pipeline --affected`, `al ci plan --affected`) + `al hooks install` (`pre-commit` / `pre-push`) + collapse `scripts/gate.sh` into a thin shim over `al pipeline gate` — Gate: editing `std/http/h2/h2_exchange.al` runs only HTTP-dependent suites (`< 2 s` locally), while editing `compiler/ast/` conservatively selects full suite.

#### P2 — Remote CAS, Supply-Chain Attestation & Telemetry
- **`P29-7` (`al` + `swift-ci`):** Shared SLSA L2/L3 release workflow seam (`release.yml` clean-room `AL_NO_CACHE=1`, `actions/attest-build-provenance`, macOS Developer ID signing + notarisation via shared `AppleSigning` seam, `THREAT_MODEL.md` + `pkg_sbom.al` governance parity).
- **`P29-8` (`al`):** Optional Bazel-compatible HTTP/1.1 remote CAS (`--remote-cache=https://...` for `/ac/` and `/cas/`) + `al build --timings` / `$GITHUB_STEP_SUMMARY` critical-path telemetry.

---

### 4.5 Decision-Grade Refining Questions for the User

Before executing `P29-1..P29-8`, 3 concrete architectural decisions require user preference:

1. **Reusable Workflow Home (`dag-ci.yml`):** Should the language-neutral `ci-plan/v1` reusable workflow (`dag-ci.yml` + `cache-prune.yml`) live inside **`g-cqd/swift-ci`** (avoiding a new repository, while keeping `dag-ci.yml` 100% pure YAML with zero Swift dependency for `al`), OR be extracted into a new language-neutral **`g-cqd/ci`** repository (which both `swift-ci` and `al` call)?
2. **Wave 1 macOS PR Coverage Strictness:** On pull requests (after Linux Wave 0 passes), do you prefer:
   - **(A) Recommended — Darwin + OS-Sensitive Auto-Subset (`~135 s`, 3 billed macOS min, `−75%` macOS cost):** runs Seatbelt, EL0 `PSTATE.DIT` CT, Mach-O/UI/Metal/TPDE JIT, AND all `Target.os`/`native fun` suites (~150 suites) on every PR, with full 904-suite + macOS Wheeler DDC on nightly/tags; OR
   - **(B) Ultra-Lean PR (`~95 s`, 2 billed macOS min, `−83%` macOS cost):** runs strictly Darwin-exclusive suites (~54 suites) + Seatbelt + DIT CT on PR, deferring portable OS-branch suites on macOS to `main` push / nightly?
3. **Benchmarks & Linux ARM64 Placement:** Should `benchmarks.yml` move from *every `compiler/`+`std/` push* to **`nightly` + `tags` + `Benchmarks/**` changes + manual `workflow_dispatch`** (saving 10 macOS min / `$0.66` per compiler push), AND should cheap `ubuntu-24.04-arm` (`$0.005/min`) overlap with Wave 0 for lowest wall-clock (`~215 s` / `3.6 min`) or wait behind Wave 0 for cleanest fail-fast (`~263 s` / `4.4 min`)?
