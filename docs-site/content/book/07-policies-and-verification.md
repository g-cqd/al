---
title: "Policies and Formal Verification"
summary: "Progressive module policies (draft, safe, proven, sealed), spec contracts, SAT/RUP proof certificates, ghost parameters, and post-RA constant-time certification."
order: 7
part: "Verification & Safety"
---

Most languages force you to choose between fast iteration and formal rigor. `al` lets you **ratchet safety per module** using progressive module policies — and verifies `spec` contracts directly inside the pure-`al` compiler with built-in SAT/RUP proof checking (`compiler/verify/`).

## Module Safety Policies

Place an optional policy keyword before `mod` at the top of any file:

| Policy | Purpose | What the Compiler Enforces |
| --- | --- | --- |
| `draft mod ...` | Rapid prototyping | Type checking and basic safety; verification warnings do not block execution |
| `safe mod ...` *(default)* | Production application code | Static memory & linear safety, `effects unsafe` isolation, explicit `spec` verification |
| `proven mod ...` | High-assurance libraries & kernels | Explicit `requires`/`ensures` contracts, bounded invariants, and protocol axioms verified with RUP proofs |
| `sealed mod ...` | Security-critical & cryptographic boundaries | Full `proven` proofs + strict audit boundaries (`--certify-rup`, `--cert-ct`) |

## Writing `spec` Contracts

Attach a `spec { ... }` block between a function's signature and body:

- **`requires <expr>`** — Precondition assumed inside the callee.
- **`ensures <expr>`** — Postcondition verified to hold on return (`result` names the return value).
- **`invariant <expr>`** — Loop or state invariant annotation.
- **`effects <list>`** — Effect permissions (`total` is implicit; `unsafe`, `io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`, `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap`, `constant_time`, `no_alloc`, `no_recursion`).

<!-- al:snippet docs/snippets/book_07_policies.al#ring_index -->
```al
/// Maps `index` into a ring buffer of power-of-two capacity.
pub fun ringIndex(_ index: usize, capacity: usize) -> usize
spec {
    requires capacity > 0 && (capacity & (capacity - 1)) == 0
    ensures  result < capacity
} {
    index & (capacity - 1)
}
```

## Catching Broken `ensures` Contracts

When a function's implementation violates an `ensures` postcondition, `al verify` rejects the file at compile time (`rc=4`):

```al verify-fail
// al:verify-fail
proven mod app.clamp

pub fun badClamp(_ value: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if value > max { max } else { value }
}
```

```sh
al verify --certify-rup src/clamp.al
#   verify-witness: fun badClamp -> counterexample { value = -1, max = 0 }
# al-pure-verify: 1 files | 1 funs, 0 calls, 0 range-checks, 0 RUP-certified proofs, 1 errors
```

Fix it by handling the negative branch so the postcondition holds across all inputs:

<!-- al:snippet docs/snippets/book_07_policies.al#safe_clamp -->
```al
pub fun safeClamp(_ value: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if value < 0 {
        0
    } else if value > max {
        max
    } else {
        value
    }
}
```

All implicit safety obligations (`div/0`, narrow & wide wraparound, call-site `requires`, inductive `invariant`, and concrete `verify-witness` counterexamples) are enforced in `al verify` — see `docs/SOUNDNESS_RECORD.md` for the full `170/170` adversarial suite record.

## Compile-Time `#assert(...)` & `reflect.*` Contracts

Verify module policies, effect sets, and exact packed/aligned memory layouts at compile time with zero runtime overhead using `#assert(...)` and `reflect.{policy, effects, layout, typeName}`:

<!-- al:snippet docs/snippets/phase32_reflect.al#reflect_asserts -->
```al
proven mod docs.snippets.phase32_reflect

pub packed struct WireHeader {
    pub let tag: u8
    pub let payload: u64
}

@budget(maxTraps: 0)
pub fun pureKernel(_ a: i64) -> i64
spec {
    effects no_alloc, no_recursion
} {
    a *% a
}

#assert(reflect.policy(pureKernel) >= .proven)
#assert(!reflect.effects(pureKernel).contains(.unsafe))
#assert(reflect.effects(pureKernel).contains(.noAlloc))
#assert(reflect.effects(pureKernel).isTotal)
#assert(reflect.layout(WireHeader).bytes == 9)
#assert(reflect.layout(WireHeader).bits == 72)
#assert(reflect.layout(WireHeader).fieldCount == 2)
#assert(reflect.layout(WireHeader).isPacked)
#assert(reflect.typeName(WireHeader) == "WireHeader")
```

## Transitive `effects io.*` Capabilities & Compile-Time `@budget`

Both `al check` and `al verify` enforce `effects io.*` **transitively** (calling an `io.net` or `io.fs` function without declaring that capability fails closed) and enforce `@budget(maxTraps: N, maxHeapAllocs: M)` at compile time:

<!-- al:snippet docs/snippets/phase33_caps_budget.al#caps_and_budget -->
```al
proven mod docs.snippets.phase33_caps_budget

use al.std.intrinsics.simd

pub struct NetService {
    /// Declares `effects io.net`; any caller must also declare `io.net` or fail `al check`/`al verify`.
    pub static fun sendRaw(_ n: u64) -> u64
    spec {
        effects io.net
    } {
        n +% 1
    }

    pub static fun sendChecked(_ n: u64) -> u64
    spec {
        effects io.net, io.stdio
    } {
        NetService.sendRaw(n)
    }

    /// Compile-time trap and heap-allocation budgets enforced by `al check`/`al verify`/`al build`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun zeroBudgetPure(_ a: u64, _ b: u64) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        Simd.clmul64(a, b)
    }
}

test "Phase 33 transitive effects io.*, @budget & proven Simd.clmul64" {
    expect(NetService.sendChecked(41) == 42)
    expect(NetService.zeroBudgetPure(3, 3) == 5)
}
```

## Proof-Only `ghost` Parameters & Constant-Time Crypto

- **`ghost`** parameters exist for formal verification and compile away with zero runtime overhead.
- **`effects constant_time`** marks cryptographic routines (such as `al.std.crypto.constant_time`, `aead`, `argon2`, `mlkem`) so `al build --cert-ct` and `al cert-ct <obj.o>` verify the emitted post-RA ARM64/x86-64 machine code has zero secret-dependent branches or variable-latency divides.

## RUP Proof Certificates & Audits

For compliance, security audits, or reproducible builds:

```sh
al verify --auto --certify-rup std/math/checked.al   # Verify & check machine-readable RUP proofs
al build -O3 --cert-ct --split-secrets-dmp app.al -o app  # Build with post-RA CT + DMP protection
al cert-ct build/crypto.o                            # Certify compiled object directly
al audit --auto std/crypto/                          # Security & trust-boundary audit
al sarif --auto std/crypto/ -o audit.sarif           # Export SARIF report
```
