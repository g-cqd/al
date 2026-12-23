---
title: "Concurrency & Actors"
summary: "Mailbox-isolated actors, reentrancy-safe await, structured async let, @threadLocal worker counters, and multi-worker TaskGroup fan-out in VeriGate."
order: 12
part: "Concurrency & Systems"
---

Concurrency in `al` is structured and statically data-race free: `actor` types protect mutable gateway state, `async let` forks scoped child work, `@threadLocal` provides lock-free per-thread storage, and `TaskGroup<T>.run(workers: N)` fans out CPU-bound work across OS threads.

## Actors, Reentrancy-Safe `await`, `async let` & `@threadLocal`

An `actor` owns its stored properties exclusively. Synchronous actor methods run atomically with respect to other callers; `async` actor methods can suspend at `await` — always re-check actor state invariants after an `await` because another task may have mutated the actor while suspended:

<!-- al:snippet docs/snippets/verigate_08_concurrency.al#concurrency_actors -->
```al
mod verigate.concurrency

@threadLocal var workerFrames: u64 = 0

pub actor RateLimiter {
    var tokens: u64
    let capacity: u64

    /// Synchronous actor method; external callers invoke it with `await`.
    pub mutating fun tryAcquire(cost: u64) -> bool {
        if self.tokens < cost { return false }
        self.tokens -= cost
        true
    }

    /// Non-isolated pure constant helper callable without `await`.
    pub nonisolated static fun defaultWindowMs() -> u64 {
        1_000
    }
}

pub actor PolicyAuditor {
    pub fun allowBytes(_ bytes: u64) -> bool {
        bytes <= 1_500
    }
}

pub actor FlowGate {
    var quota: u64

    pub async mutating fun admitAfterAudit(bytes: u64, auditor: PolicyAuditor) -> bool {
        if self.quota < bytes { return false }
        let ok: bool = await auditor.allowBytes(bytes)
        // Re-check `self.quota` after `await` because another task may have mutated it.
        if !ok || self.quota < bytes { return false }
        self.quota -= bytes
        true
    }
}

pub fun computeShardCost(_ bytes: u64) -> u64 {
    bytes / 2
}

pub async fun fetchQuota() -> bool {
    var limiter = RateLimiter(tokens: 4, capacity: 4)
    await limiter.tryAcquire(cost: 1)
}

pub async fun parallelCost(_ a: u64, _ b: u64) -> u64 {
    async let left: u64 = computeShardCost(a)
    async let right: u64 = computeShardCost(b)
    (await left) +% (await right)
}

async test "VeriGate actors, async let, and @threadLocal execute cleanly" {
    workerFrames +%= 1
    expect(workerFrames == 1)
    expect(RateLimiter.defaultWindowMs() == 1_000)
    expect(await fetchQuota())
    expect(await parallelCost(20, 40) == 30)
}
```

## Multi-Worker Fan-Out with `TaskGroup` & `Atomic<T>`

For parallel CPU-bound ingress processing across POSIX threads, use `TaskGroup<T>.run(workers: N)` paired with `Atomic<T>` or `Mutex<T>`:

<!-- al:snippet docs/snippets/verigate_08_fanout.al#fan_out_ingress -->
```al
mod verigate.fanout

use al.std.concurrency.atomic
use al.std.concurrency.task

pub fun fanOutIngress() -> u64 {
    var total = Atomic<u64>(0)
    TaskGroup<u64>.run(workers: 4) { wid in
        let _ = total.fetchAdd(((wid as u64) + 1) * 5)
    }
    total.load()
}

test "VeriGate TaskGroup fans out across 4 workers" {
    expect(fanOutIngress() == 50)
}
```

## Structured Concurrency Checklist

- **Default to `actor` for shared mutable state** (`RateLimiter`, `FlowGate`) instead of raw mutexes.
- **Re-validate actor state after every `await`** to stay reentrancy-safe.
- **Mark pure helpers `nonisolated static`** so callers avoid unnecessary actor hops.
- **Use `@threadLocal var`** for lock-free per-worker telemetry counters.
