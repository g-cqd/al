---
title: "Policies and Formal Verification"
summary: "Progressive module policies (draft, safe, proven, sealed), spec contracts, FormalSAT & IC3, ghost parameters, counterexamples, and RUP certificates."
order: 7
part: "Verification & Safety"
---

Most languages force you to choose between fast iteration and formal rigor. `al` lets you **ratchet safety per module** using progressive module policies — and verifies safety properties directly inside the compiler with **FormalSAT** (bit-vector SAT/SMT) and **IC3** (inductive loop verification).

## Module Safety Policies

Place an optional policy keyword before `mod` at the top of any file:

| Policy | Purpose | What the Compiler Enforces |
| --- | --- | --- |
| `draft mod ...` | Rapid prototyping | Type checking and basic safety; verification warnings do not block execution |
| `safe mod ...` *(default)* | Production application code | Strict memory & linear safety, `effects unsafe` isolation, checked arithmetic |
| `proven mod ...` | High-assurance libraries & kernels | Every proof obligation (overflow, div-by-zero, bounds, `requires`/`ensures`/`invariant`) must be proven by FormalSAT/IC3 |
| `sealed mod ...` | Security-critical & cryptographic boundaries | Full `proven` guarantees plus strict audit/export boundaries and constant-time checks |

## Writing `spec` Contracts

Attach a `spec { ... }` block between a function's signature and body:

- **`requires <expr>`** — Precondition callers must satisfy (checked at call sites and assumed inside the callee).
- **`ensures <expr>`** — Postcondition proven to hold on return (`result` names the return value).
- **`invariant <expr>`** — Loop or state invariant verified across iterations.
- **`effects <list>`** — Effect permissions (`total` is implicit; `unsafe`, `io<...>`, `constant_time`, `no_alloc`, `no_recursion`).

```al
proven mod app.bounds

/// Maps `index` into a ring buffer of power-of-two capacity.
pub fun ringIndex(_ index: usize, capacity: usize) -> usize
spec {
    requires capacity > 0 && (capacity & (capacity - 1)) == 0
    ensures  result < capacity
} {
    index & (capacity - 1)
}
```

## Reading FormalSAT Counterexamples

When a proof fails, `al verify` doesn't just say "error" — it prints a **concrete satisfying counterexample** showing the exact inputs that break your invariant:

```al
pub fun badSliceLen(_ start: usize, _ end: usize) -> usize {
    end - start
}
```

```sh
al verify src/bounds.al
# verify failed [badSliceLen]: counterexample found for 'unsigned_sub_no_underflow'
#   start = 1, end = 0
```

Fix it either by adding a `requires start <= end` contract (making callers prove it) or by defending dynamically at runtime:

```al
pub fun safeSliceLen(_ start: usize, _ end: usize) -> usize
spec {
    ensures result <= end
} {
    end >= start ? (end - start) : 0
}
```

## Proof-Only `ghost` Parameters & Constant-Time Crypto

- **`ghost`** parameters and expressions exist solely for formal verification and compile to **zero instructions** at runtime.
- **`effects constant_time`** marks cryptographic routines (such as `al.std.crypto.constant_time`, `aead`, `argon2`, `mlkem`) so `al audit --strict-ct` verifies no secret-dependent branches or secret-indexed table lookups exist.

## RUP Proof Certificates & Audit Exports

For compliance, security audits, or reproducible builds:

```sh
al verify --certify-rup std/math/checked.al      # Verify & check machine-readable RUP proofs
al verify --no-proof-cache src/kernel.al         # Re-prove from scratch without cached receipts
al audit std/crypto/ --strict-ct --json          # Full audit report with constant-time checks
al audit std/core/ --export-smt /tmp/smt-proofs  # Export SMT-LIB2 verification conditions
```

Next: [Concurrency and Actors](/book/08-concurrency-and-actors).
