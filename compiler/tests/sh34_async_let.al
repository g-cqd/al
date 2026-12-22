/// Regression suite for structured concurrency (`async let` / `await` via POSIX `pthread_create` + `pthread_join`):
/// verifies concurrent execution, capture of scalars/spans/atomics, idempotent repeated `await`, and RAII scope-exit join on early return.
proven mod compiler.tests.sh34_async_let

use al.std.concurrency.atomic

fun earlyReturnBeforeAwait(_ counter: inout Atomic<u64>) -> i64 {
    async let bg: i64 = {
        let _p: u64 = counter.fetchAdd(10)
        99
    }
    if true {
        return 7
    }
    await bg
}

suite "SH34 — Structured Concurrency (async let / await + RAII Scope-Exit Join)" {
    async test "async let computes concurrently, supports idempotent repeated await, and joins on early return" {
        let factor: i64 = 6
        var shared = Atomic<u64>(5)
        async let workerA: i64 = {
            let _old: u64 = shared.fetchAdd(3)
            factor *% 7
        }
        async let workerB: i64 = {
            let _old: u64 = shared.fetchAdd(2)
            factor *% 11
        }
        // Idempotent repeated `await` on the same `async let` handle must NOT double-join or UAF.
        let a1: i64 = await workerA
        let a2: i64 = await workerA
        let b1: i64 = await workerB
        let b2: i64 = await workerB
        expect(a1 == 42 && a2 == 42)
        expect(b1 == 66 && b2 == 66)
        expect(shared.load() == 10)

        // Structured-concurrency RAII join on early return before `await`!
        let r: i64 = earlyReturnBeforeAwait(&shared)
        expect(r == 7)
        expect(shared.load() == 20)
    }
}
