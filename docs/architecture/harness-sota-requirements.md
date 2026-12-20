# `al-harness` SOTA Scientific Requirements & Six-Axis Exigence Specification

> **Purpose:** Ground every check, metric, and fail-closed threshold enforced by `al-harness` in peer-reviewed systems, security, verification, and performance science (2013–2026), raising the bar from basic smoke checks to publication-grade language and compiler assurance.

---

## 1. Scientific Foundation by Axis

### Axis A — Language, Determinism & Front-End Integrity
- **Reproducible Builds & Deterministic Codegen** — Chris Lamb & Stefano Zacchiroli, *"Reproducible Builds: Increasing the Integrity of Software Supply Chains,"* **IEEE Software 2021** (`10.1109/ms.2021.3073045`).
  - *Exigence:* Emitting LLVM IR twice for the same checked module on both `darwinArm64` and `linuxX86_64` MUST produce **byte-identical SHA-256 digests** (catching hash-map iteration nondeterminism, as documented in Rattle's O3 worker leak).
- **Invisible Source-Code Attacks (Trojan Source)** — Nicholas Boucher & Ross J. Anderson, *"Trojan Source: Invisible Vulnerabilities,"* **USENIX Security 2023** (`10.48550/arxiv.2111.00169`).
  - *Exigence:* Every `.al` source file MUST contain **zero** bidirectional override/isolate Unicode controls (`U+202A..U+202E`, `U+2066..U+2069`, `U+200E`, `U+200F`, `U+061C`).
- **Wheeler Diverse Double-Compiling (DDC) & Strict Policy Floor:**
  - *Exigence:* Zero semicolon/legacy syntax, zero `AlLinter` violations, module policy `>= min_policy`, and in `full` profile byte-identical `Stage-1 == Stage-2 == C11` bootstrap verification (`bootstrap/selfhost_verify.sh`).

### Axis B — Correctness, Proof Quality & Compiler Differential Testing
- **Elaborator-Free Kernel Auditing & Phase-Separated Completeness** — Mario Carneiro, *"Lean4Lean"* (**TYPES 2025**, `10.4230/lipics.types.2025.2`); Anurag Agrawal, *"When Correctness Feedback Erases Evidence: Phase-Separated Completeness Auditing"* (**2026**, `10.20944/preprints202610.1434.v1`).
  - *Exigence:* Clean `--no-proof-cache` verification with zero `deferred` obligations in `proven`/`sealed`; independent RUP verification via `AlAuditKernel.KernelAuditor`; baseline diffing of canonical SMT hashes to reject silent spec weakening or dropped obligations.
- **Specification & Body Mutation Testing** — Inês Amaral, Alexandra Mendes & João Campos, *"MutDafny: A Mutation-Based Approach to Assess Dafny Specifications,"* **ICSE 2026** (`10.1145/3744916.3787816`); Dong Wang et al., *"VerusEval: Evaluating LLM-Generated Verus Specifications Beyond Verifier Acceptance,"* **arXiv 2026** (`10.48550/arxiv.2610.26464`); Tamzid Razzaque et al., *"VerifEval"* (**2026**, `10.5281/zenodo.20043774`).
  - *Exigence:* Enforce **both** body-mutation kill floors (`min_mutation_kill_percent`) **and** specification-clause mutation kill floors (`min_spec_mutation_kill_percent` via `MutationAuditor.auditSpecifications`: `drop-requires`, `negate-ensures`, `tighten-ensures`), plus zero vacuous/contradictory contracts (`Verifier.specContradictions`).
- **Deterministic Step Budgets & Counterexample Diagnostics** — J. Yang et al., *"ExVerus: Verus Proof Repair via Counterexample Reasoning,"* **ICML 2026** (`10.48550/arxiv.2603.25810`); K. Gopinathan et al., *"Accelerating Automated Program Verifiers by Automatic Proof Localization,"* **CAV 2025** (`10.1007/978-3-031-98682-6_9`).
  - *Exigence:* Record deterministic `VerificationProfile` (`solver_steps_used`, `max_fn_solver_steps`, `slice_reduction_percent`), enforce `max_solver_steps_per_fn`, and emit concrete counterexample variable bindings on any failing obligation.
- **Seeded Differential Compiler Testing** — Kavya Chopra, Cong Li, Thodoris Sotiropoulos & Zhendong Su, *"Semantic Reification: A New Paradigm for Random Program Generation,"* **PACMPL 2026** (`10.1145/3808268`); Qiong Feng et al., *"Finding Compiler Bugs through Cross-Language Code Generator and Differential Testing,"* **OOPSLA/PACMPL 2025** (`10.1145/3763152`).
  - *Exigence:* Execute both curated and deterministically seeded generated programs (arithmetic, wrapping/saturating ops, bitops, loops, branches) across `LLVM -O0`, `LLVM -O3`, and `C11`, requiring **0 mismatches**.

### Axis C — Memory Safety, Linearity & Concurrency
- **Safe Non-Proved Mode Invariant** (remediating Rattle's `--unproved` safety cliff) & **Rust-to-Assembly Safety Continuity** — Shai Caspin, Nikhil Pimpalkhare & Amit A. Levy, *"From Rust Till Run: Extending Memory Safety From Rust to Cryptographic Assembly,"* **PLOS 2025** (`10.1145/3764860.3768333`).
  - *Exigence:* Run **4 orthogonal non-proved `draft`-mode safety probes** on every harness invocation proving the compiler unconditionally rejects: (1) unconsumed `linear` leaks, (2) double-consume use-after-move, (3) simultaneous `inout` aliasing, and (4) non-`Sendable` actor isolation violations.
- **Explicit Trust-Boundary Allowlist & Density Budget:**
  - *Exigence:* Enforce `unsafe_allowlist`, `max_unsafe_sites`, `max_native_imports`, and `max_unsafe_per_kloc` via `TrustBoundaryAuditor`, plus runtime `--check-leaks` (and `--sanitize=thread` in `full` profile).

### Axis D — Security & Microarchitectural Side-Channel Hardening
- **Compiler Constant-Time Preservation & Dynamic Binary Timing Verification** — Lukas Gerlach, Robert Pietsch & Michael H. Schwarz, *"Do Compilers Break Constant-Time Guarantees?,"* **LNCS 2026** (`10.1007/978-3-032-07035-7_20`); Nges Brian Njungle et al., *"DALC-CT: Dynamic Analysis of Low-Level Code Traces for Constant-Time Verification,"* **arXiv 2026** (`10.48550/arxiv.2604.16832`); Lesly-Ann Daniel, Sébastien Bardin & Tamara Rezk, *"Binsec/Rel: Symbolic Binary Analyzer for Constant-Time and Secret-Erasure,"* **ACM TOPS 2023** (`10.1145/3563037`).
- **Speculative Constant-Time & Apple Silicon DMP Defense** — R. K. Sharma, D. Grossman & D. Kohlbrenner, *"SplittingSecrets: A Compiler-Based Defense for Preventing Data Memory-Dependent Prefetcher Side-Channels,"* **µASC 2026** (`10.46586/uasc.2026.005`); Jonathan Baumann et al., *"FSLH: Flexible Mechanized Speculative Load Hardening,"* **IEEE CSF 2025** (`10.1109/csf64896.2025.00023`); Santiago Arranz Olmos et al., **POPL 2025** (`10.1145/3704880`).
  - *Exigence:* Audit all `constant_time` / `secret` code with `ConstantTimeIRAuditor` on **both `darwinArm64` (`splitSecretsForDMP: true`) and `linuxX86_64`**, AND run an empirical `-O3` compiled-binary **Welch's `t`-test timing probe** (`dudect`-style fixed-vs-random interleaved classes) verifying `|t| < max_ct_welch_t` (closing the gap where LLVM backend passes break IR-level CT!).
- **Hostile Parser Fuzzing & Supply-Chain Integrity** — Jonathan Metzman et al., *"FuzzBench,"* **ESEC/FSE 2021** (`10.1145/3468264.3473932`).
  - *Exigence:* 16-class hostile lexer/parser corpus (deep nesting bombs, invalid UTF-8 bytes, Trojan Source BiDi, NULs, integer/float boundaries, raw `#` delimiter bombs, interpolation bombs), `DependencyGraph.check` on every package, and `ProofCache` cross-build-stamp / symlink refusal checks.

### Axis E — Performance, Tail Latency & Optimization Transparency
- **Statistically Rigorous Benchmarking & Regression Detection** — Tomáš Kalibera & Richard Jones, *"Rigorous Benchmarking in Reasonable Time,"* **ISMM 2013** (`10.1145/2464157.2464160`); Jiahao Chen & Jarrett Revels, *"Robust Benchmarking in Noisy Environments,"* **arXiv 2016** (`10.48550/arxiv.1608.04295`); David Daly et al., **ICPE 2020** (`10.1145/3358960.3375791`); Matt Fleming et al., *"Hunter,"* **ICPE 2023** (`10.1145/3578244.3583719`); Zongxiong Chen et al., *"Stop When It Matters: Detectability-Guided Microbenchmarking,"* **ASE 2026** (`10.1145/3832783.3834367`).
  - *Exigence:* Never gate on median alone. Report **`p50`, `p95`, `p99`, `p99.9`, `max`, `p99/p50` tail amplification, 95% bootstrap confidence interval, throughput (`MB/s`), `N`, spread, and `vm.loadavg`** across **both** large warm (256 KiB) and tiny cold (4 KiB) scan inputs **plus** a branch/state-machine parser kernel.
- **Structured Compiler Optimization-Decline Auditing:**
  - *Exigence:* Collect structured `LLVMEmitter.collectOptimizationDeclineNotes` (`bounds_and_overflow_elision`, `verified_assumes`, `atomic_demotion`, `splitting_secrets_dmp`) and verify single-thread atomic demotion eligibility (`isProvablySingleThreaded`).

### Axis F — Efficiency (Compile Velocity, Reproducible Code Size, Memory & Energy)
- **Energy, Time & Memory Coupling** — Rui Pereira et al., *"Ranking Programming Languages by Energy Efficiency,"* **Science of Computer Programming 2021** (`10.1016/j.scico.2021.102609`).
  - *Exigence:* Enforce compile-time throughput (`compile_kloc_per_sec >= min_compile_kloc_per_sec`), native `-O3` object size (`object_bytes` and `bytes_per_function`), **byte-identical reproducible `.o` builds** (compiling twice via `InProcessLLVM` yields identical SHA-256), peak RSS (`max_rss_bytes`), and zero file-descriptor leaks (`fd_delta <= 4`).

---

## 2. Default Floor/Ceiling Exigence Matrix

| Axis | Metric / Gate | `fast` Local Pre-Push (≤ 30 s) | `full` CI / Release Gate |
|---|---|---|---|
| **A** | Lint / Parse / BiDi / IR Reproducibility | 0 lint, 0 BiDi, 100% IR SHA-256 match | + Wheeler DDC (`Stage-1 == Stage-2 == C11`) |
| **B** | No-Cache RUP / Body+Spec Mutation / Diff Oracle | 0 `deferred`, 100% RUP, body+spec kill ≥ floor, 6 diff programs (2 curated + 4 seeded) | + 12 seeded diff programs, full mutant cap |
| **C** | 4 Draft Safety Probes / Unsafe Allowlist / Leaks | 4/4 probes rejected, 0 unapproved unsafe, `--check-leaks` | + `--sanitize=thread` (TSan) |
| **D** | Dual-Arch CT+DMP / Welch `t`-Test / 16 Hostile Fuzz | 0 CT/DMP violations (arm64+x86), `\|t\|` recorded, 16/16 fuzz ok | Strict `\|t\| < 4.5` on quiet runner |
| **E** | Interleaved 256K+4K+Parser / `--opt-notes` | 9 rounds, 95% bootstrap CI, `p99/p50` tail ratio, real `--opt-notes` | 25 rounds, baseline regression delta gate |
| **F** | Compile KLOC/s / `.o` Reproducibility / RSS / FDs | `compile_kloc_per_sec`, 100% `.o` SHA-256 match, `maxRSS`, `fd_delta == 0` | Strict size & RSS ceilings vs baseline |
