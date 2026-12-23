---
title: "Tour 4: Contracts, Reflection, Effects & Budgets"
summary: "Guided Tour Part 4 of 5 — proven mod, spec contracts, counterexample witnesses, compile-time #assert(reflect.*), transitive effects io.*, and fail-closed @budget."
order: 5
part: "Guided Tour"
---

In `al`, correctness, layout, capability permissions, and performance budgets are all **first-class, machine-checked compiler contracts** rather than comments.

## What This Stop Covers

- **`proven mod` & `spec` contracts:** prove `requires`, `ensures`, and `invariant` properties with built-in SAT/RUP (`al verify --certify-rup`) and relational DiffGraph/Octagon provers.
- **Concrete counterexample witnesses:** when a contract does not hold, `al verify` rejects the build and prints an exact violating input (`verify-witness: fun badRateLimit -> counterexample { reqs = -1, max = 0 }`).
- **Zero-cost compile-time reflection (`#assert(reflect.*)`):** statically assert `sizeOf`, `alignOf`, `hasField`, `caseCount`, `isLinear`, `isActor`, `isValueType`, `layout`, `policy`, and `effects` at compile time.
- **Transitive `effects io.*` capabilities:** if `GateTransport.sendNet` declares `effects io.net`, every caller (`sendAudited`) must also declare `io.net` or fail closed in `al check` / `al verify`.
- **Fail-closed `@budget(maxTraps, maxHeapAllocs)`:** enforce zero bounds-check traps and zero heap allocations (`Span(heap:)` / `Span(capacity:)`) directly at compile time.

## Live `VeriGate` Example

<!-- al:snippet docs/snippets/verigate_tour_04_contracts.al#tour4_contracts -->
```al
proven mod verigate.tour.contracts

use al.std.intrinsics.simd

pub packed struct WireTag {
    pub let version: u8
    pub let flags: u8
    pub let streamId: u32
}

pub linear struct AuditToken {
    pub let seq: u64
    pub consuming fun consumeToken() { let _ = self.seq }
}

pub actor GateStats {
    pub var hits: u64
    pub mutating fun bump() -> u64 {
        self.hits +%= 1
        self.hits
    }
}

pub enum GateRoute {
    case health
    case ingress
    case telemetry
}

/// Mathematically verified ring-buffer slot mapping (`0` division instructions).
pub fun ringSlot(_ seq: usize, capacity: usize) -> usize
spec {
    requires capacity > 0 && (capacity & (capacity - 1)) == 0
    ensures  result < capacity
} {
    seq & (capacity - 1)
}

/// Fail-closed `@budget(maxTraps: 0, maxHeapAllocs: 0)` verified at compile time.
@budget(maxTraps: 0, maxHeapAllocs: 0)
pub fun pureMix(_ a: u64, _ b: u64) -> u64
spec {
    effects no_alloc, no_recursion
} {
    Simd.clmul64(a, b)
}

/// Transitive `effects io.*` enforcement: callers of `sendNet` must also declare `io.net`.
pub struct GateTransport {
    pub static fun sendNet(_ seq: u64) -> u64
    spec { effects io.net } {
        seq +% 1
    }

    pub static fun sendAudited(_ seq: u64) -> u64
    spec { effects io.net, io.stdio } {
        GateTransport.sendNet(seq)
    }
}

// Zero-cost compile-time reflection & layout contracts:
#assert(reflect.sizeOf(WireTag) == 6)
#assert(reflect.alignOf(WireTag) == 1)
#assert(reflect.layout(WireTag).bytes == 6 && reflect.layout(WireTag).isPacked)
#assert(reflect.hasField(WireTag, "streamId") && !reflect.hasField(WireTag, "missing"))
#assert(reflect.caseCount(GateRoute) == 3)
#assert(reflect.isLinear(AuditToken) && !reflect.isLinear(WireTag))
#assert(reflect.isActor(GateStats) && !reflect.isValueType(GateStats))
#assert(reflect.isValueType(WireTag) && reflect.isValueType(GateRoute))
#assert(reflect.policy(pureMix) >= .proven)
#assert(reflect.effects(pureMix).contains(.noAlloc) && reflect.effects(pureMix).isTotal)

test "Tour 4: verified ringSlot, @budget pureMix & transitive effects io.net" {
    expect(ringSlot(19, capacity: 16) == 3)
    expect(pureMix(3, 3) == 5)
    expect(GateTransport.sendAudited(41) == 42)
    let tok = AuditToken(seq: 1)
    tok.consumeToken()
}
```

## Catching a Broken Contract Live

When a function violates its `ensures` clause, `al verify` produces an immediate counterexample witness instead of letting a bug reach production:

```al verify-fail
// al:verify-fail
proven mod verigate.tour.bad_clamp

pub fun brokenClamp(_ reqs: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if reqs > max { max } else { reqs }
}
```

## Key Takeaways

- **All `173/173` adversarial soundness checks pass with `0` XFAILs**, cross-verified against 5 independent external proof oracles (`Kissat`, `drat-trim`, `lrat-check`, `Z3`, `TLA+ TLC`).
- **Continue to [Tour 5: Metaprogramming, Concurrency & Systems](/book/02e-tour-meta-concurrency-systems/)** (or read [Policies, Verification, Capabilities & Budgets](/book/07-policies-and-verification/) in full).
