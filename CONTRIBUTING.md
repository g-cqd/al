# Contributing to `al`

This document defines the engineering standard and workflow for all contributors to `al`. Style, formatting, naming, and documentation prose rules live in [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md).

## Engineering Contract

```text
Priority:   safety & security & correctness > reliability > maintainability > performance & energy > velocity
Conflicts:  safety/security/correctness > explicit specification > repository convention > generic guidance
Evidence:   every claim requires an executable test, proof, or measurement
Boundaries: treat all external inputs, C FFI arguments, and untrusted bytes as hostile
Simplicity: delete > inline > flatten > extract (promote shared abstractions on >= 3 real callers)
```

---

## 1. Prerequisites & Build Loop

- **macOS (Apple Silicon):** Xcode Command Line Tools (`cc`/`clang`), `gzip`, and LLVM 23 (`brew install llvm@23`).
- **Linux (`x86_64`):** `clang`, `gzip`, `llvm-18`, `llvm-18-dev`, `libllvm18`, `lld-18`.

```sh
# 1. Bootstrap Stage-2 compiler from seed/al_seed.c.gz
bash seed/bootstrap.sh build/al

# 2. Inner edit loop
./build/al format -i path/to/file.al
./build/al lint path/to/file.al
./build/al verify --auto path/to/file.al
./build/al test --auto path/to/file.al

# 3. Full local verification gate before pushing
bash scripts/gate.sh
```

On macOS ARM64, always unlink before installing a freshly built binary (`rm -f ~/.local/bin/al && cp build/al ~/.local/bin/al`) to avoid AMFI code-signature cache invalidation.

---

## 2. Problem Framing, Planning & Design

1. **Verify ground truth first.** Read surrounding implementations, verifier rules, and tests before designing a change. Resolve genuine ambiguities upfront rather than making silent assumptions.
2. **State a concise problem contract** for non-trivial changes: observable goal, invariants that must hold, and explicit non-goals.
3. **Deliver in vertical slices.** Split multi-module work into atomic, independently testable slices (riskiest uncertainty first) rather than horizontal layers.
4. **Make illegal states unrepresentable.** Use sum types (`enum` with payloads), `local struct` for non-escaping stack views (`OutputRawSpan`, `OutputSpan<T>`), `linear` types for mandatory cleanup, and `spec { requires / ensures / invariant }` contracts instead of parallel booleans or unchecked conventions.
5. **Single source of truth & narrow seams.** Compute derived state; keep core logic independent of OS/UI frameworks; inject external effects (`io.fs`, `io.net`, `io.process`, clocks, PRNGs) at module boundaries.
6. **Zero legacy retention.** When replacing deprecated syntax, APIs, or wrappers, migrate all call sites and remove the legacy path cleanly rather than accumulating parallel compatibility layers.

---

## 3. Simplification & Code Review Discipline

Run a simplification pass before coding and before committing:

- **Cut order:** `delete > inline > flatten > extract`.
- Remove speculative abstractions, single-use wrappers, unused parameters, dead imports, and deep nesting (`>= 3` levels; flatten with early returns / `guard`).
- Keep defensive validation at **trust boundaries** (`@export("C")` FFI wrappers, parsers, network/file inputs); remove redundant runtime checks already proved by types or FormalSAT contracts inside trusted cores.
- Every review finding should state severity (`blocking`, `suggestion`, `nit`), `file:line`, root cause, and a concrete fix.
- Never weaken visibility (`private` -> `pub`) solely for tests, and never mix unrelated refactors with behavioral fixes.

---

## 4. Testing, Verification & Debugging

1. **Red -> Green -> Refactor.** Reproduce bugs with a failing test before fixing; write general fixes rather than special-casing test inputs.
2. **Negative soundness fixtures.** Every verifier, ownership, type-system, or security fix must add a negative fixture in `fixtures/verify/reject/` (failing without the fix, rejected with non-zero exit with the fix) and update [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md).
3. **Hostile & boundary testing.** Test empty inputs, length `0/1/block±1`, integer overflow/wraparound, malformed bytes, aliasing (`in == out`), out-of-bounds traps (`expectTrap`), and cross-target codegen (`arm64`, `x86_64`, `wasm32`, `arm64-ios`, `arm64-iossim`).
4. **Deterministic & bounded tests.** Avoid wall-clock assertions, unseeded randomness, or unbounded loops; isolate filesystem tests in temporary directories.
5. **Differential & formal oracles.** For algorithms with universal invariants (SAT/RUP/LRAT checkers, SMT solvers, cryptographic primitives, binary codecs), verify against independent oracles (Z3, Kissat/`lrat-check`, TLA+/TLC, RFC test vectors).
6. **Debugging discipline.** Reproduce deterministically, read the first failure, test one falsifiable hypothesis at a time, and stop after 3 failed attempts to re-examine proven vs. assumed facts.

---

## 5. Performance, Memory & Energy Engineering

Never optimize without a before/after release measurement (`-O3`) on identical inputs using `al-bench`:

- **Priority order:** eliminate unnecessary work > improve algorithm/batching > move off hot path > parallelize > micro-optimize (layout, SIMD/NEON, `@inline(always)`, `@unroll`).
- **Measure all four dimensions:** latency (`median ± 95% MoE`, `p95`, `p99`, `p99.9`, `max`), throughput (`MiB/s` / `ns/op`), memory (`phys_footprint` & peak RSS), and hardware energy (`mJ`, `mW`, `nJ/op`, idle/interrupt wakeups, P-core vs. E-core via `--cluster P|E`).
- **Verify codegen directly:** inspect emitted LLVM IR (`al emit-llvm`) and ARM64 disassembly (`objdump -dr`) to confirm expected vectorization, zero redundant `PSTATE.DIT` flushes, and zero unintended allocations or `bzero` calls.

---

## 6. Security, Memory Safety & Constant-Time Hardening

- **Explicit `unsafe` boundaries:** Confine `UnsafeRawBuffer.*` and `native fun` calls to `unsafe { }` blocks or `effects unsafe`, backed by documented safety invariants and runtime bounds validation at every `@export("C")` entrypoint.
- **No uninitialized reads:** Keep `Span<T>(stack: N)` zero-initialized by default; use `OutputRawSpan` / `OutputSpan<T>` (`std/collections/output_span.al`) for zero-`bzero` variable-length stack buffers where reads are restricted strictly to `0..<count`.
- **Constant-time discipline (CT-6):** Mark cryptographic code `effects constant_time, no_alloc, no_recursion`, keep secret values out of branches, divisions, shifts, and table indices, volatile-zeroize sensitive buffers (`ConstantTime.wipe`), and certify binaries with `al cert-ct` / `--cert-ct`.
- **Process & file hygiene:** Never interpolate untrusted paths into shell strings (pass arguments via `argv` and secrets/settings via `envp`); use PID-scoped or `O_CREAT | O_EXCL | O_NOFOLLOW` temporary files.
- Update [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) and [`SECURITY.md`](SECURITY.md) whenever trust boundaries change.

---

## 7. Bootstrap Seed, Factual Docs & Release Discipline

- **Bootstrap seed parity:** Any change affecting compiler code generation must regenerate `seed/al_seed.c.gz` and `seed/al_seed.sha256` from Stage-2 and pass 3-compiler Wheeler Diverse Double-Compiling (`seed/verify_ddc.sh`) with bit-identical Stage-2 object hashes.
- **Factual-only documentation:** Keep `README.md`, `CHANGELOG.md`, `docs/`, and `docs-site/` strictly aligned with the current implementation. Do not add roadmaps, phase logs, internal process history, or subjective/promotional wording.
- **Verify doc snippets:** Run `al doc --sync-check` and `al doc --verify` whenever editing code examples or reference pages.
- **Full verification:** Run `bash scripts/gate.sh` before pushing.
