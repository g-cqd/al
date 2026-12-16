---
title: "Concurrency and Actors"
summary: "Actors, global actors, isolated/nonisolated methods, async/await, async let, TaskGroup.run, actor reentrancy across await, atomics, and ThreadSanitizer."
order: 8
part: "Concurrency"
---

`al` delivers data-race-free concurrency by combining **actor isolation**, **structured concurrency (`async let` and `TaskGroup`)**, and **lock-free primitives (`Atomic`, `Mutex`, `Semaphore`)** — verified statically by the checker and dynamically with ThreadSanitizer (`--sanitize=thread`).

## Actors & Isolation Boundaries

An `actor` encapsulates mutable state and serializes access through a lightweight runtime lock. Only `self`'s state is reachable inside an actor method, and closures do not implicitly capture actor isolation:

```al
pub actor RateLimiter {
    var tokens: u64
    let capacity: u64

    pub init(capacity: u64) {
        Self(tokens: capacity, capacity: capacity)
    }

    /// Synchronous actor method; callers outside the actor invoke it with `await`.
    pub fun tryAcquire(mut self, cost: u64) -> bool {
        if self.tokens < cost { return false }
        self.tokens -= cost
        true
    }

    /// Explicitly opt out of actor isolation for immutable constants or pure helpers.
    pub nonisolated fun defaultWindowMs() -> u64 {
        1_000
    }
}
```

Use **`global actor`** to define a singleton isolation domain (such as a UI main-thread actor) and **`isolated(MyActor)`** to annotate functions bound to a specific actor domain.

## `async`, `await`, and Actor Reentrancy

Calling any `async` function or cross-actor method **always requires `await`** — including inside test bodies and `TaskGroup.run` closures:

```al
pub async fun fetchQuota(_ limiter: RateLimiter) -> bool {
    await limiter.tryAcquire(cost: 1)
}
```

### Critical Rule: Actor Locks Release at Every `await`

When an `async` actor method suspends at an `await`, `al` **releases the actor lock** before suspending and re-acquires it on resume (preventing actor deadlocks when two actors call each other).

Because other tasks can interleave while suspended, **never assume actor state remained unchanged across an `await`** — re-read and re-validate actor fields after resuming:

```al
pub actor Account {
    var balance: u64

    pub init(balance: u64) {
        Self(balance: balance)
    }

    pub async fun debitAfterAudit(mut self, amount: u64, auditor: Auditor) -> bool {
        if self.balance < amount { return false }
        let approved: bool = await auditor.approve(amount)
        // Re-check `self.balance` after `await` because another task may have mutated it!
        if !approved || self.balance < amount { return false }
        self.balance -= amount
        true
    }
}
```

## Structured Concurrency: `async let` & `TaskGroup`

Spawn concurrent child tasks that are strictly bounded to their lexical scope — no orphaned background threads:

```al
pub async fun parallelSum(_ a: u64, _ b: u64) -> u64 {
    async let left: u64 = computeHalf(a)
    async let right: u64 = computeHalf(b)
    (await left) +% (await right)
}
```

For dynamic fan-out, use `TaskGroup.run`:
- Pure compute groups run synchronously (`TaskGroup.run { ... }`).
- Groups whose child tasks use `await` or `async let` are awaited (`await TaskGroup.run { ... }`).

```al
use al.std.concurrency.task

pub async fun fanOutWork() -> u64 {
    await TaskGroup.run { group in
        group.spawn { computeHalf(10) }
        group.spawn { computeHalf(20) }
    }
}
```

## Low-Level Synchronization Primitives

For wait-free counters, lock-free queues, and custom runtime schedulers, `al.std.concurrency` provides:

- **`Atomic<T>`** (`std/concurrency/atomic.al`) — acquire/release/seq_cst atomic loads, stores, fetch-add, and CAS.
- **`Mutex`** & **`Semaphore`** (`std/concurrency/sync.al`) — OS-backed mutual exclusion and counting semaphores.
- **`TaskSpy`** (`std/testing/task_spy.al`) — deterministic test double for verifying concurrent execution order without flaky sleeps.

## Dynamic Verification with ThreadSanitizer

Run any test suite under Clang's ThreadSanitizer directly from the `al` CLI:

```sh
al test --sanitize=thread std/concurrency/
al test --sanitize=thread --check-leaks src/server.al
```

Next: [Systems, SIMD & Multi-Target](/book/09-systems-simd-and-targets).
