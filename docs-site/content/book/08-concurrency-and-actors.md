---
title: "Concurrency and Actors"
summary: "Actors, global actors, isolated/nonisolated methods, async/await, async let, TaskGroup.run, actor reentrancy across await, and lock-free atomics."
order: 8
part: "Concurrency"
---

`al` delivers data-race-free concurrency by combining **actor isolation**, **structured concurrency (`async let` and `TaskGroup`)**, and **lock-free primitives (`Atomic`, `Mutex`, `Semaphore`)** — enforced statically by the compiler's ownership and isolation checker.

## Actors & Isolation Boundaries

An `actor` encapsulates mutable state and serializes access through a lightweight runtime lock. Only `self`'s state is reachable inside an actor method, and closures do not implicitly capture actor isolation:

<!-- al:snippet docs/snippets/book_08_concurrency.al#rate_limiter -->
```al
pub actor RateLimiter {
    var tokens: u64
    let capacity: u64

    /// Synchronous actor method; callers outside the actor invoke it with `await`.
    pub mutating fun tryAcquire(cost: u64) -> bool {
        if self.tokens < cost { return false }
        self.tokens -= cost
        true
    }

    /// Explicitly opt out of actor isolation for immutable constants or pure helpers.
    pub nonisolated static fun defaultWindowMs() -> u64 {
        1_000
    }
}

pub fun makeLimiter(capacity: u64) -> RateLimiter {
    RateLimiter(tokens: capacity, capacity: capacity)
}
```

Use **`global actor`** to define a singleton isolation domain (such as a UI main-thread actor) and **`isolated(MyActor)`** to annotate functions bound to a specific actor domain.

## `async`, `await`, and Actor Reentrancy

Calling any `async` function or cross-actor method **always requires `await`** — including inside test bodies and `TaskGroup.run` closures:

<!-- al:snippet docs/snippets/book_08_concurrency.al#fetch_quota -->
```al
pub async fun fetchQuota() -> bool {
    var limiter: RateLimiter = makeLimiter(capacity: 4)
    await limiter.tryAcquire(cost: 1)
}
```

### Critical Rule: Actor Locks Release at Every `await`

When an `async` actor method suspends at an `await`, `al` **releases the actor lock** before suspending and re-acquires it on resume (preventing actor deadlocks when two actors call each other).

Because other tasks can interleave while suspended, **never assume actor state remained unchanged across an `await`** — re-read and re-validate actor fields after resuming:

<!-- al:snippet docs/snippets/book_08_concurrency.al#account -->
```al
pub actor Auditor {
    pub fun approve(_ amount: u64) -> bool {
        amount <= 1_000
    }
}

pub actor Account {
    var balance: u64

    pub async mutating fun debitAfterAudit(amount: u64, auditor: Auditor) -> bool {
        if self.balance < amount { return false }
        let approved: bool = await auditor.approve(amount)
        // Re-check `self.balance` after `await` because another task may have mutated it.
        if !approved || self.balance < amount { return false }
        self.balance -= amount
        true
    }
}
```

## Structured Concurrency: `async let` & `TaskGroup`

Spawn concurrent child tasks that are strictly bounded to their lexical scope — no orphaned background threads:

<!-- al:snippet docs/snippets/book_08_concurrency.al#parallel_sum -->
```al
pub fun computeHalf(_ n: u64) -> u64 {
    n / 2
}

pub async fun parallelSum(_ a: u64, _ b: u64) -> u64 {
    async let left: u64 = computeHalf(a)
    async let right: u64 = computeHalf(b)
    (await left) +% (await right)
}
```

For parallel multi-worker fan-out across POSIX threads, use `TaskGroup<T>.run(workers: N)` paired with `Atomic<T>` or `Mutex<T>`:

<!-- al:snippet docs/snippets/book_08_taskgroup.al#fan_out_work -->
```al
use al.std.concurrency.atomic
use al.std.concurrency.task

pub fun fanOutWork() -> u64 {
    var total = Atomic<u64>(0)
    TaskGroup<u64>.run(workers: 4) { wid in
        let _ = total.fetchAdd(((wid as u64) + 1) * 5)
    }
    total.load()
}
```

## Low-Level Synchronization Primitives

For wait-free counters, lock-free queues, and custom runtime schedulers, `al.std.concurrency` provides:

- **`Atomic<T>`** (`std/concurrency/atomic.al`) — acquire/release/seq_cst atomic loads, stores, fetch-add, and CAS.
- **`Mutex`** & **`Semaphore`** (`std/concurrency/sync.al`) — OS-backed mutual exclusion and counting semaphores.
- **`TaskSpy`** (`std/testing/task_spy.al`) — deterministic test double for verifying concurrent execution order without flaky sleeps.

## Testing Concurrent Code

Run concurrency tests directly with `al test --auto`:

```sh
al test --auto std/concurrency/atomic.al
al test --auto std/concurrency/task.al
```

*(Note: dynamic `--sanitize=thread` (TSan) and `--check-leaks` CLI instrumentation flags are tracked in `docs/IMPLEMENTATION_GAPS.md`.)*
