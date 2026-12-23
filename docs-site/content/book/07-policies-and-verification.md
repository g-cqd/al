---
title: "Policies, Verification, Capabilities & Budgets"
summary: "Progressive module policies (draft, safe, proven, sealed), formal spec contracts, counterexample witnesses, #assert(reflect.*), transitive effects io.*, and @budget in VeriGate."
order: 11
part: "Safety & Correctness"
---

Verification in `al` is **progressive**: prototype quickly in `draft mod`, rely on memory and ownership safety in `safe mod` (the default), prove mathematical invariants in `proven mod`, and enforce cryptographic/security boundaries in `sealed mod`.

## Module Policy Lattice

| Policy | Header | What the Compiler Enforces |
| --- | --- | --- |
| **Draft** | `draft mod ...` | Syntax & type checking for rapid prototyping |
| **Safe** *(default)* | `mod ...` or `safe mod ...` | Linear/local ownership, `unsafe` isolation, typed errors, transitive `effects io.*` |
| **Proven** | `proven mod ...` | All `safe` rules + formal `spec` proofs (`al verify --certify-rup`) |
| **Sealed** | `sealed mod ...` | All `proven` rules + strict cryptographic audit surface (`--cert-ct`, `--strict-ct`) |

## Writing `spec` Contracts

Every function in a `proven mod` can attach a `spec { ... }` block with:
- **`requires <expr>`** — Precondition verified at call sites and assumed inside the callee.
- **`ensures <expr>`** — Postcondition proven for every return path (`result` binds the returned value).
- **`invariant <expr>`** — Inductive loop or state invariant.
- **`effects <list>`** — Effect permissions (`total` is implicit; `unsafe`, `io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`, `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap`, `constant_time`, `no_alloc`, `no_recursion`).

<!-- al:snippet docs/snippets/verigate_07_verify.al#ring_and_clamp -->
```al
proven mod verigate.verify

/// Maps `seq` into a power-of-two VeriGate ring buffer with 0 division instructions.
pub fun ringSlot(_ seq: usize, capacity: usize) -> usize
spec {
    requires capacity > 0 && (capacity & (capacity - 1)) == 0
    ensures  result < capacity
} {
    seq & (capacity - 1)
}

/// Clamps request count into `0...max`; proven for all i64 inputs.
pub fun safeRateLimit(_ reqs: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if reqs < 0 {
        0
    } else if reqs > max {
        max
    } else {
        reqs
    }
}

test "VeriGate ringSlot and safeRateLimit verify and execute" {
    expect(ringSlot(19, capacity: 16) == 3)
    expect(safeRateLimit(-10, max: 100) == 0)
    expect(safeRateLimit(42, max: 100) == 42)
    expect(safeRateLimit(250, max: 100) == 100)
}
```

## Catching a Bug with Concrete Counterexample Witnesses

If `VeriGate`'s rate limiter forgets the negative branch, `al verify` rejects the module at compile time and prints a concrete satisfying counterexample witness:

```al verify-fail
// al:verify-fail
proven mod verigate.bad_clamp

pub fun badRateLimit(_ reqs: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if reqs > max { max } else { reqs }
}
```

```sh
al verify --certify-rup src/bad_clamp.al
#   verify-witness: fun badRateLimit -> counterexample { reqs = -1, max = 0 }
# al-pure-verify: 1 files | 1 funs, 0 calls, 0 range-checks, 0 RUP-certified proofs, 1 errors
```

All implicit safety obligations (`div/0`, narrow & wide wraparound, call-site `requires`, inductive `invariant`, DiffGraph & Octagon bounds elimination, cross-module transitive `effects io.*`, and concrete `verify-witness` counterexamples) are enforced in `al verify` — see `docs/SOUNDNESS_RECORD.md` (`177/177` active adversarial suite PASS, `0` XFAILs).

## `#assert(reflect.*)`, Transitive `effects io.*` & Compile-Time `@budget`

Combine zero-cost compile-time reflection (`#assert(reflect.{policy, effects, layout, typeName})`), **transitively enforced** `effects io.*` capabilities, and fail-closed `@budget(maxTraps, maxHeapAllocs)` contracts in `VeriGate`:

<!-- al:snippet docs/snippets/verigate_07_contracts.al#reflect_caps_budget -->
```al
proven mod verigate.contracts

use al.std.intrinsics.simd

pub packed struct PacketTag {
    pub let version: u8
    pub let streamHash: u64
}

pub struct VeriGateNet {
    /// Declares `effects io.net`; any caller must also declare `io.net` or fail `al check`/`al verify`.
    pub static fun dispatchPacket(_ seq: u64) -> u64
    spec {
        effects io.net
    } {
        seq +% 1
    }

    pub static fun forwardLogged(_ seq: u64) -> u64
    spec {
        effects io.net, io.stdio
    } {
        VeriGateNet.dispatchPacket(seq)
    }
}

/// Compile-time trap and heap-allocation budgets enforced by `al check`/`al verify`/`al build`.
@budget(maxTraps: 0, maxHeapAllocs: 0)
pub fun pureTagMix(_ a: u64, _ b: u64) -> u64
spec {
    effects no_alloc, no_recursion
} {
    Simd.clmul64(a, b)
}

#assert(reflect.policy(pureTagMix) >= .proven)
#assert(!reflect.effects(pureTagMix).contains(.unsafe))
#assert(reflect.effects(pureTagMix).contains(.noAlloc))
#assert(reflect.effects(pureTagMix).isTotal)
#assert(reflect.layout(PacketTag).bytes == 9)
#assert(reflect.layout(PacketTag).bits == 72)
#assert(reflect.layout(PacketTag).fieldCount == 2)
#assert(reflect.layout(PacketTag).isPacked)
#assert(reflect.typeName(PacketTag) == "PacketTag")

test "VeriGate transitive io.*, @budget & reflect contracts hold" {
    expect(VeriGateNet.forwardLogged(41) == 42)
    expect(pureTagMix(3, 3) == 5)
}
```

## Machine-Checked Proof Certificates & Translation Validation

`al` never asks you to blindly trust an opaque solver or optimizer:
- **`al verify --certify-rup`** emits and independently checks RUP UNSAT certificates (cross-verified `25/25` against `Kissat`, `drat-trim`, `lrat-check`, `Z3`, and `TLA+ TLC`).
- **`al cert-ct` / `--cert-ct`** certifies constant-time machine code post-register-allocation.
- **`al cert-llvm` / `al cert-asm` / `al build --cert-llvm` / `--cert-tpde`** run Beat-CompCert `QF_BV` + RUP translation validation on emitted LLVM IR and ARM64 binaries.
